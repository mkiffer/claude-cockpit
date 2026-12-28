//! Performs the actions that `state::plan_actions` decided on. Every side effect of the
//! state hook is in this file.

use crate::log;
use crate::state::{Action, AgentState};
use std::ffi::OsStr;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};
use std::{fs, io, thread};

/// The longest the notifier or the labeller may take. Both bound their own slow calls
/// at 3 to 5 seconds each, so this only catches one that hangs.
const SCRIPT_TIMEOUT: Duration = Duration::from_secs(15);

/// Where things live under $HOME. The names match claude/hooks/lib/claude-lib.sh.
pub struct Dirs {
    status: PathBuf,
    /// Still bash: claude-notify.sh and claude-tab-label.sh.
    scripts: PathBuf,
}

impl Dirs {
    pub fn under_home(home: &Path) -> Dirs {
        Dirs {
            status: home.join(".claude/status"),
            scripts: home.join(".claude/hooks/sessions"),
        }
    }

    pub fn label_marker(&self, session_id: &str) -> PathBuf {
        self.markers().join(format!("label-{session_id}"))
    }

    fn markers(&self) -> PathBuf {
        self.status.join("markers")
    }

    fn heartbeats(&self) -> PathBuf {
        self.status.join("hb")
    }

    fn locks(&self) -> PathBuf {
        self.status.join("locks")
    }

    /// Failures, kept for good. The dot keeps it out of every loop over status/*.
    pub fn error_log(&self) -> PathBuf {
        self.status.join(".cockpit.log")
    }

    /// One line per shadow run. Temporary: it goes with shadow mode (section 04).
    pub fn trace_log(&self) -> PathBuf {
        self.shadow().join(".trace.log")
    }

    fn shadow(&self) -> PathBuf {
        self.status.join("shadow")
    }
}

/// Performs every action, in order. One that fails is logged and the rest still run, as
/// in the bash: a stuck marker must not stop the notifier.
pub fn apply_actions(actions: &[Action], dirs: &Dirs, time_now: u64) {
    for dir in [dirs.markers(), dirs.heartbeats(), dirs.locks()] {
        log_failure(fs::create_dir_all(dir), "create a folder", dirs, time_now);
    }
    for action in actions {
        log_failure(apply(action, dirs), describe(action), dirs, time_now);
    }
}

/// Shadow mode: only the state file, and only under status/shadow/. The bash hook is
/// running beside this one and owns every other effect. Returns what was done, for the
/// trace.
pub fn apply_in_shadow(actions: &[Action], dirs: &Dirs, time_now: u64) -> &'static str {
    let shadow = dirs.shadow();
    log_failure(
        fs::create_dir_all(&shadow),
        "create a folder",
        dirs,
        time_now,
    );
    let mut done = "nothing to do";
    for action in actions.iter().filter(|action| is_on_state_file(action)) {
        let result = apply_to_state_file(action, &shadow);
        done = match result {
            Ok(()) => describe(action),
            Err(_) => "failed, see .cockpit.log",
        };
        log_failure(result, describe(action), dirs, time_now);
    }
    done
}

fn is_on_state_file(action: &Action) -> bool {
    matches!(
        action,
        Action::WriteStateFile { .. } | Action::RemoveStateFile { .. }
    )
}

/// This is where an action's error stops: it becomes one line in the error log.
fn log_failure(result: io::Result<()>, attempted: &str, dirs: &Dirs, time_now: u64) {
    if let Err(error) = result {
        let message = format!("could not {attempted}: {error}");
        log::append(&dirs.error_log(), time_now, &message);
    }
}

/// The action in words, to follow "could not". No session id or cwd, so a line is short.
fn describe(action: &Action) -> &'static str {
    match action {
        Action::WriteStateFile { .. } => "write the state file",
        Action::RemoveStateFile { .. } => "remove the state file",
        Action::RemoveNotifyAndViewed { .. } => "remove a marker",
        Action::RemoveHeartbeat { .. } => "remove the heartbeat",
        Action::RunNotifier { .. } => "run claude-notify.sh",
        Action::RunLabeller { .. } => "run claude-tab-label.sh",
    }
}

fn apply(action: &Action, dirs: &Dirs) -> io::Result<()> {
    match action {
        Action::WriteStateFile { .. } | Action::RemoveStateFile { .. } => {
            apply_to_state_file(action, &dirs.status)
        }
        Action::RemoveNotifyAndViewed { session_id } => {
            remove_notify_and_viewed(&dirs.markers(), session_id)
        }
        Action::RemoveHeartbeat { pane_id } => remove_if_present(&dirs.heartbeats().join(pane_id)),
        Action::RunNotifier {
            state,
            session_id,
            cwd,
        } => run_script(
            &dirs.scripts.join("claude-notify.sh"),
            &[state.as_str(), session_id, cwd],
            SCRIPT_TIMEOUT,
        ),
        Action::RunLabeller { session_id, cwd } => run_script(
            &dirs.scripts.join("claude-tab-label.sh"),
            &[session_id, cwd],
            SCRIPT_TIMEOUT,
        ),
    }
}

/// The two actions on the state file itself, in whichever directory holds it. Any
/// other action does nothing here, which is what keeps shadow mode harmless.
fn apply_to_state_file(action: &Action, dir: &Path) -> io::Result<()> {
    match action {
        Action::WriteStateFile {
            state,
            session_id,
            cwd,
            time_now,
            pane_id,
        } => write_state_file(&dir.join(session_id), *state, *time_now, pane_id, cwd),
        Action::RemoveStateFile { session_id } => remove_if_present(&dir.join(session_id)),
        _ => Ok(()),
    }
}

/// Writes a temporary file and renames it, so a reader never sees half a line. The
/// `.tmp-<pid>` ending is what the bash readers skip.
fn write_state_file(
    path: &Path,
    state: AgentState,
    time_now: u64,
    pane_id: &str,
    cwd: &str,
) -> io::Result<()> {
    let temporary = path.with_added_extension(format!("tmp-{}", std::process::id()));
    let line = format!("{}|{time_now}|{pane_id}|{cwd}\n", state.as_str());
    fs::write(&temporary, line)?;
    fs::rename(&temporary, path)
}

/// Nothing to remove is the normal case, so it is not an error. Only a removal gets this:
/// elsewhere NotFound is real, such as a notifier script that is missing.
fn remove_if_present(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        result => result,
    }
}

/// Removes viewed-<sid>, notify-<sid>-<state>, and the bare notify-<sid> that an older
/// build wrote. One that cannot be removed does not stop the others; the first error is
/// the one returned.
fn remove_notify_and_viewed(markers: &Path, session_id: &str) -> io::Result<()> {
    let viewed = format!("viewed-{session_id}");
    let notify = format!("notify-{session_id}");
    let notify_per_state = format!("{notify}-");

    let mut outcome = Ok(());
    for entry in fs::read_dir(markers)?.flatten() {
        let file_name = entry.file_name();
        let name = file_name.to_string_lossy();
        if name == viewed.as_str() || name == notify.as_str() || name.starts_with(&notify_per_state)
        {
            // `and` keeps an earlier error, but the removal runs either way.
            outcome = outcome.and(remove_if_present(&entry.path()));
        }
    }
    outcome
}

/// Runs a script with no input and its output thrown away, because a hook's stdout goes
/// into the conversation. A script that is missing or not executable is an `Err` from
/// `spawn`, so there is no separate check. Its exit status is ignored.
fn run_script<S: AsRef<OsStr>>(script: &Path, args: &[S], timeout: Duration) -> io::Result<()> {
    let mut child = Command::new(script)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()?;

    // std has no wait with a timeout, so this looks every 5ms. It starts no process.
    let deadline = Instant::now() + timeout;
    while child.try_wait()?.is_none() {
        if Instant::now() >= deadline {
            child.kill()?;
            child.wait()?;
            return Err(io::ErrorKind::TimedOut.into());
        }
        thread::sleep(Duration::from_millis(5));
    }
    Ok(())
}

#[cfg(test)]
mod apply_tests {
    use super::*;

    // What each action does to the disk is tested in tests/record_state.rs, which runs
    // the whole binary against every fixture. The timeout is here because the real one
    // is far too long to wait for.

    #[test]
    fn a_script_that_hangs_is_killed() {
        let started = Instant::now();
        let result = run_script(Path::new("/bin/sleep"), &["10"], Duration::from_millis(50));
        assert_eq!(result.unwrap_err().kind(), io::ErrorKind::TimedOut);
        assert!(started.elapsed() < Duration::from_secs(5));
    }
}
