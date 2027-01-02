//create the rust trait that handles tmux and zellij.

use std::io::Read;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::mpsc::{self, Receiver};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Debug, PartialEq, Clone)]
pub struct PaneId(String);

#[derive(Debug, PartialEq, Clone)]
pub struct WindowId(String);

/// Every way `list_panes` can fail.
#[derive(Debug, PartialEq, Clone)]
pub enum MultiplexerError {
    /// A row with the wrong number of fields. Holds the row, to show what arrived.
    BadRow(String),
    /// The program did not start, such as a wrong path. Holds the system's message.
    CouldNotRun(String),
    /// It ran and reported a failure, such as no server. Holds what it wrote to stderr.
    Failed(String),
    TimedOut,
}

#[derive(Debug, PartialEq, Clone)]
pub struct Pane {
    pub pane_id: PaneId,
    pub window_id: WindowId,
    pub window_name: String,
    pub command: String,
    pub cwd: String,
    pub is_on_screen: bool,
    pub role: Option<String>,
}

pub trait Multiplexer {
    fn current_pane(&self) -> Option<PaneId>;
    fn list_panes(&self) -> Result<Vec<Pane>, MultiplexerError>;
}

pub fn find_current_pane(multiplexer: &dyn Multiplexer) -> Result<Option<Pane>, MultiplexerError> {
    let Some(current_id) = multiplexer.current_pane() else {
        return Ok(None);
    };
    //return error if panes are corrupt
    let panes = multiplexer.list_panes()?;
    //get the pane based on the current panes id
    let current_pane = panes.into_iter().find(|p| p.pane_id == current_id);

    Ok(current_pane)
}

/// By absolute path, because a hook does not reliably inherit a PATH.
const TMUX_PROGRAM: &str = "/opt/homebrew/bin/tmux";

/// A tmux call takes about 7ms, so this only catches one that hangs.
const TMUX_TIMEOUT: Duration = Duration::from_secs(3);

/// The nine fields `parse_row` reads, in its order.
const PANE_FORMAT: &str = "#{pane_id}\t#{window_id}\t#{pane_active}\t#{window_active}\t\
    #{session_attached}\t#{pane_current_command}\t#{window_name}\t#{pane_current_path}\t\
    #{@claude-role}";

pub struct Tmux {
    program: PathBuf,
    timeout: Duration,
    current_pane: Option<PaneId>,
    /// None is the user's own.
    test_socket_name: Option<String>,
}

impl Tmux {
    /// `current_pane` is $TMUX_PANE, read by the caller: this never looks at the
    /// environment, so tests need not change it.
    pub fn new(current_pane: Option<PaneId>) -> Tmux {
        Tmux {
            program: PathBuf::from(TMUX_PROGRAM),
            timeout: TMUX_TIMEOUT,
            current_pane,
            test_socket_name: None,
        }
    }

    fn command(&self) -> Command {
        let mut command = Command::new(&self.program);
        // Without a UTF-8 locale tmux writes every tab as `_` (docs/macos-traps.md).
        command.env("LC_ALL", "C.UTF-8");
        if let Some(name) = &self.test_socket_name {
            // $TMUX also makes tmux assume UTF-8, which would hide the locale trap.
            command.env_remove("TMUX").env_remove("TMUX_PANE");
            command.args(["-L", name, "-f", "/dev/null"]);
        }
        command
    }
}

impl Multiplexer for Tmux {
    fn current_pane(&self) -> Option<PaneId> {
        self.current_pane.clone()
    }

    fn list_panes(&self) -> Result<Vec<Pane>, MultiplexerError> {
        let mut command = self.command();
        command.args(["list-panes", "-a", "-F", PANE_FORMAT]);
        let tmux_output = run_with_timeout(command, self.timeout)?;
        parse_panes(&tmux_output)
    }
}

/// Runs a command and returns what it printed, or kills it at the timeout.
///
/// A program stops when its output pipe is full (64KB here), so waiting for it to finish
/// before reading would hang on a long list. Two threads read while this one waits.
fn run_with_timeout(mut command: Command, timeout: Duration) -> Result<String, MultiplexerError> {
    let could_not_run = |error: std::io::Error| MultiplexerError::CouldNotRun(error.to_string());
    let deadline = Instant::now() + timeout;
    let mut child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(could_not_run)?;
    let stdout = read_in_background(child.stdout.take());
    let stderr = read_in_background(child.stderr.take());

    let status = loop {
        if let Some(status) = child.try_wait().map_err(could_not_run)? {
            break status;
        }
        if Instant::now() >= deadline {
            // Either can fail only if it has just exited, and it is too late regardless.
            let _ = child.kill();
            let _ = child.wait();
            return Err(MultiplexerError::TimedOut);
        }
        thread::sleep(Duration::from_millis(1));
    };

    // Bounded too: something the program started can outlive it and hold the pipe open.
    let text_from = |receiver: Receiver<Vec<u8>>| {
        let time_left = deadline.saturating_duration_since(Instant::now());
        receiver.recv_timeout(time_left)
            .map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
            .map_err(|_| MultiplexerError::TimedOut)
    };
    if status.success() {
        text_from(stdout)
    } else {
        Err(MultiplexerError::Failed(
            text_from(stderr)?.trim().to_string(),
        ))
    }
}

/// Reads a pipe to its end on a thread of its own, then sends everything at once.
fn read_in_background(pipe: Option<impl Read + Send + 'static>) -> Receiver<Vec<u8>> {
    let (sender, receiver) = mpsc::channel();
    thread::spawn(move || {
        let mut bytes = Vec::new();
        if let Some(mut pipe) = pipe {
            // A failed read keeps what arrived so far.
            let _ = pipe.read_to_end(&mut bytes);
        }
        // Fails only when the receiver has given up waiting.
        let _ = sender.send(bytes);
    });
    receiver
}

/// Reads the output of `tmux list-panes -a -F ...`, one pane per line. Not part of the
/// trait: the row format belongs to tmux, and Zellij will need its own parser.
fn parse_panes(output: &str) -> Result<Vec<Pane>, MultiplexerError> {
    // 1. Go through output.lines().
    let rows = output.lines();

    // 2. Turn each line into a Result<Pane, _> with parse_row (map).
    rows.map(parse_row).collect()
    // 3. collect() them. The return type makes it one Result, stopping at the first error.
}

/// One row: nine fields with a tab between them, the role last.
///
///   pane_id  window_id  pane_active  window_active  session_attached
///   command  window_name  cwd  role
fn parse_row(row: &str) -> Result<Pane, MultiplexerError> {
    // 1. Split on '\t' and collect into a Vec<&str>.
    let fields: Vec<&str> = row.split('\t').collect();
    // 2. Name the nine fields, or return BadRow:
    //        let [pane_id, window_id, ...] = fields.as_slice() else { return Err(...) };
    let &[
        pane_id,
        window_id,
        pane_active,
        window_active,
        session_attached,
        command,
        window_name,
        cwd,
        role,
    ] = fields.as_slice()
    else {
        return Err(MultiplexerError::BadRow(row.to_string()));
    };
    // 3. Work out is_on_screen: both flags are "1", and session_attached is above zero.
    //    It counts clients, so it can be 2 or more. Decide what a non-number means.

    let Ok(num_of_sessions) = session_attached.parse::<u32>() else {
        return Err(MultiplexerError::BadRow(row.to_string()));
    };

    let is_on_screen = window_active == "1" && pane_active == "1" && num_of_sessions > 0;

    // 4. Work out role: "" becomes None, anything else Some.

    let role = match role {
        "" => None,
        role => Some(role.to_string()),
    };

    // 5. Build the Pane. The fields are &str and Pane owns Strings, so convert each one.
    Ok(Pane {
        pane_id: PaneId(pane_id.to_string()),
        window_id: WindowId(window_id.to_string()),
        window_name: window_name.to_string(),
        command: command.to_string(),
        cwd: cwd.to_string(),
        is_on_screen,
        role,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_full_row_becomes_a_pane() {
        let output = "%7\t@1\t1\t1\t1\tbash\tclaude-cockpit\t/Users/mk/projects\teditor\n";
        let expected = Pane {
            pane_id: PaneId("%7".to_string()),
            window_id: WindowId("@1".to_string()),
            window_name: "claude-cockpit".to_string(),
            command: "bash".to_string(),
            cwd: "/Users/mk/projects".to_string(),
            is_on_screen: true,
            role: Some("editor".to_string()),
        };
        assert_eq!(parse_panes(output), Ok(vec![expected]));
    }

    #[test]
    fn an_empty_window_name_does_not_move_the_later_fields() {
        let panes = parse_panes("%7\t@1\t1\t1\t1\tbash\t\t/Users/mk\teditor\n").unwrap();
        assert_eq!(panes[0].window_name, "");
        assert_eq!(panes[0].cwd, "/Users/mk");
        assert_eq!(panes[0].role, Some("editor".to_string()));
    }

    #[test]
    fn an_unset_role_is_none() {
        let panes = parse_panes("%7\t@1\t1\t1\t1\tbash\tmain\t/Users/mk\t\n").unwrap();
        assert_eq!(panes[0].role, None);
    }

    #[test]
    fn a_cwd_with_a_space_is_kept_whole() {
        let panes = parse_panes("%7\t@1\t1\t1\t1\tbash\tmain\t/Users/mk/my notes\t\n").unwrap();
        assert_eq!(panes[0].cwd, "/Users/mk/my notes");
    }

    /// Without a UTF-8 locale tmux writes every tab as `_`. The good row before it must
    /// not hide the error.
    #[test]
    fn a_row_spoiled_by_the_locale_is_an_error() {
        let good = row("1", "1", "1");
        let spoiled = "%0_@0_1_0_1_bash_main_/Users/mk_";
        assert_eq!(
            parse_panes(&format!("{good}\n{spoiled}\n")),
            Err(MultiplexerError::BadRow(spoiled.to_string()))
        );
    }

    #[test]
    fn a_client_count_that_is_not_a_number_is_an_error() {
        let bad = row("1", "1", "many");
        assert_eq!(parse_panes(&bad), Err(MultiplexerError::BadRow(bad)));
    }

    #[test]
    fn no_output_is_no_panes() {
        assert_eq!(parse_panes(""), Ok(vec![]));
    }

    #[test]
    fn on_screen_needs_an_active_pane_an_active_window_and_a_client() {
        let is_on_screen = |row: String| parse_panes(&row).unwrap()[0].is_on_screen;
        assert!(is_on_screen(row("1", "1", "1")));
        assert!(is_on_screen(row("1", "1", "2")), "two clients attached");
        assert!(!is_on_screen(row("0", "1", "1")), "another pane is active");
        assert!(
            !is_on_screen(row("1", "0", "1")),
            "another window is active"
        );
        assert!(!is_on_screen(row("1", "1", "0")), "no client attached");
    }

    /// A good row, apart from the three fields that decide is_on_screen.
    fn row(pane_active: &str, window_active: &str, session_attached: &str) -> String {
        format!(
            "%7\t@1\t{pane_active}\t{window_active}\t{session_attached}\tbash\tmain\t/Users/mk\t"
        )
    }

    struct FakeMultiplexer {
        current_pane: Option<PaneId>,
        panes: Result<Vec<Pane>, MultiplexerError>,
    }

    impl Multiplexer for FakeMultiplexer {
        fn current_pane(&self) -> Option<PaneId> {
            self.current_pane.clone()
        }

        fn list_panes(&self) -> Result<Vec<Pane>, MultiplexerError> {
            self.panes.clone()
        }
    }

    /// Inside pane `current`, or in none, with tmux listing `panes`.
    fn fake(current: Option<&str>, panes: Vec<Pane>) -> FakeMultiplexer {
        FakeMultiplexer {
            current_pane: current.map(|id| PaneId(id.to_string())),
            panes: Ok(panes),
        }
    }

    fn pane(id: &str, is_on_screen: bool) -> Pane {
        Pane {
            pane_id: PaneId(id.to_string()),
            window_id: WindowId("@1".to_string()),
            window_name: "main".to_string(),
            command: "claude".to_string(),
            cwd: "/Users/mk".to_string(),
            is_on_screen,
            role: None,
        }
    }

    // In the first two tests another pane comes first, with the opposite is_on_screen, so
    // neither "the first pane" nor "the pane on screen" can pass both.

    #[test]
    fn the_current_pane_is_found_when_it_is_on_screen() {
        let fake = fake(Some("%2"), vec![pane("%1", false), pane("%2", true)]);
        assert_eq!(find_current_pane(&fake), Ok(Some(pane("%2", true))));
    }

    #[test]
    fn the_current_pane_is_found_when_it_is_not_on_screen() {
        let fake = fake(Some("%2"), vec![pane("%1", true), pane("%2", false)]);
        assert_eq!(find_current_pane(&fake), Ok(Some(pane("%2", false))));
    }

    #[test]
    fn outside_any_pane_there_is_no_current_pane() {
        let fake = fake(None, vec![pane("%1", true)]);
        assert_eq!(find_current_pane(&fake), Ok(None));
    }

    #[test]
    fn a_pane_that_has_gone_is_not_found() {
        let fake = fake(Some("%9"), vec![pane("%1", true)]);
        assert_eq!(find_current_pane(&fake), Ok(None));
    }

    #[test]
    fn a_failed_listing_is_passed_on() {
        let error = MultiplexerError::BadRow("spoiled".to_string());
        let fake = FakeMultiplexer {
            current_pane: Some(PaneId("%2".to_string())),
            panes: Err(error.clone()),
        };
        assert_eq!(find_current_pane(&fake), Err(error));
    }

    // The tests below run real programs. Only a private tmux server, never the live one.

    /// A tmux server of its own, killed on drop, so also when a test fails.
    struct PrivateServer {
        tmux: Tmux,
        socket: PathBuf,
    }

    impl PrivateServer {
        /// Starts with one window, running `sleep` in `cwd`.
        fn start(name: &str, cwd: &str) -> PrivateServer {
            let mut server = PrivateServer {
                tmux: Tmux {
                    test_socket_name: Some(format!("cockpit-{name}-{}", std::process::id())),
                    ..Tmux::new(None)
                },
                socket: PathBuf::new(),
            };
            server.run(&["new-session", "-d", "-c", cwd, "sleep", "60"]);
            server.socket = server.run(&["display", "-p", "#{socket_path}"]).into();
            server
        }

        fn run(&self, args: &[&str]) -> String {
            let mut command = self.tmux.command();
            command.args(args);
            let output = run_with_timeout(command, TMUX_TIMEOUT).unwrap();
            output.trim_end().to_string()
        }

        /// The panes, once each one is running `sleep`. For a moment after it starts, a
        /// pane still reports tmux's own name and folder.
        fn settled_panes(&self) -> Vec<Pane> {
            let deadline = Instant::now() + Duration::from_secs(5);
            loop {
                let panes = self.tmux.list_panes().unwrap();
                if panes.iter().all(|pane| pane.command == "sleep") || Instant::now() > deadline {
                    return panes;
                }
                thread::sleep(Duration::from_millis(20));
            }
        }
    }

    impl Drop for PrivateServer {
        fn drop(&mut self) {
            // No unwrap: a panic while a failed test is unwinding would abort the run.
            let mut command = self.tmux.command();
            command.arg("kill-server");
            let _ = run_with_timeout(command, TMUX_TIMEOUT);
            // tmux leaves its socket file behind.
            let _ = std::fs::remove_file(&self.socket);
        }
    }

    /// A folder of its own under the system's temporary one, removed on drop.
    struct ScratchDir(PathBuf);

    impl ScratchDir {
        fn create(name: &str) -> ScratchDir {
            // The real path, because tmux reports that and macOS's /var is a link.
            let temp = std::env::temp_dir().canonicalize().unwrap();
            let dir = temp.join(format!("cockpit {name} {}", std::process::id()));
            std::fs::create_dir_all(&dir).unwrap();
            ScratchDir(dir)
        }
    }

    impl Drop for ScratchDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn tmux_lists_the_panes_of_a_real_server() {
        let dir = ScratchDir::create("with a space");
        let cwd = dir.0.to_str().unwrap();
        let server = PrivateServer::start("list", cwd);
        server.run(&["rename-window", ""]);
        server.run(&["split-window", "-c", cwd, "sleep", "60"]);
        server.run(&["set", "-p", "-t", "%1", "@claude-role", "editor"]);
        // A second session, because the list must cover all of them.
        server.run(&[
            "new-session",
            "-d",
            "-n",
            "second",
            "-c",
            cwd,
            "sleep",
            "60",
        ]);

        // Nobody is attached to this server, so neither pane is on screen.
        let expected = |id: &str, role: Option<&str>| Pane {
            window_id: WindowId("@0".to_string()),
            window_name: String::new(),
            command: "sleep".to_string(),
            cwd: cwd.to_string(),
            role: role.map(str::to_string),
            ..pane(id, false)
        };
        assert_eq!(
            server.settled_panes(),
            vec![
                expected("%0", None),
                expected("%1", Some("editor")),
                Pane {
                    window_id: WindowId("@1".to_string()),
                    window_name: "second".to_string(),
                    ..expected("%2", None)
                }
            ]
        );
    }

    /// Runs the test above again in a process whose locale is C, because a test must not
    /// change the environment it shares with the others.
    #[test]
    fn tmux_lists_panes_under_a_c_locale() {
        let output = Command::new(std::env::current_exe().unwrap())
            .args([
                "--exact",
                "multiplexer::tests::tmux_lists_the_panes_of_a_real_server",
            ])
            .env("LC_ALL", "C")
            .output()
            .unwrap();
        let report = String::from_utf8_lossy(&output.stdout);
        // Counted, because a name that matches no test also succeeds.
        assert!(report.contains("1 passed"), "{report}");
    }

    #[test]
    fn no_tmux_server_is_a_failure_and_not_an_empty_list() {
        let tmux = Tmux {
            test_socket_name: Some(format!("cockpit-none-{}", std::process::id())),
            ..Tmux::new(None)
        };
        let result = tmux.list_panes();
        assert!(
            matches!(&result, Err(MultiplexerError::Failed(message)) if !message.is_empty()),
            "{result:?}"
        );
    }

    #[test]
    fn a_missing_tmux_could_not_run() {
        let tmux = Tmux {
            program: PathBuf::from("/nonexistent/tmux"),
            ..Tmux::new(None)
        };
        let result = tmux.list_panes();
        assert!(
            matches!(result, Err(MultiplexerError::CouldNotRun(_))),
            "{result:?}"
        );
    }

    #[test]
    fn a_tmux_that_hangs_is_killed_at_the_timeout() {
        use std::os::unix::fs::PermissionsExt;
        let dir = ScratchDir::create("hang");
        let program = dir.0.join("tmux");
        let pid_file = dir.0.join("pid");
        let script = format!(
            "#!/bin/sh\necho $$ > '{}'\nexec sleep 10\n",
            pid_file.display()
        );
        std::fs::write(&program, script).unwrap();
        std::fs::set_permissions(&program, std::fs::Permissions::from_mode(0o755)).unwrap();

        let tmux = Tmux {
            program,
            timeout: Duration::from_millis(500),
            ..Tmux::new(None)
        };
        let started = Instant::now();
        assert_eq!(tmux.list_panes(), Err(MultiplexerError::TimedOut));
        assert!(started.elapsed() < Duration::from_secs(5));

        // Signal 0 only asks whether the process exists.
        let pid = std::fs::read_to_string(&pid_file).unwrap();
        let still_running = Command::new("/bin/kill")
            .args(["-0", pid.trim()])
            .stderr(Stdio::null())
            .status()
            .unwrap();
        assert!(!still_running.success(), "{pid} was left running");
    }

    /// `seq` prints about 290KB here, several times what a pipe holds.
    #[test]
    fn output_longer_than_a_pipe_holds_arrives_whole() {
        let mut command = Command::new("/usr/bin/seq");
        command.arg("50000");
        let output = run_with_timeout(command, Duration::from_secs(10)).unwrap();
        assert_eq!(output.lines().count(), 50_000);
    }

    #[test]
    fn a_long_error_message_does_not_block() {
        let mut command = Command::new("/bin/sh");
        command.args(["-c", "/usr/bin/seq 50000 >&2; exit 1"]);
        match run_with_timeout(command, Duration::from_secs(10)) {
            Err(MultiplexerError::Failed(message)) => assert_eq!(message.lines().count(), 50_000),
            other => panic!("{other:?}"),
        }
    }

    /// The shell exits at once, but the `sleep` it leaves behind holds the pipe open.
    #[test]
    fn a_pipe_held_open_by_another_program_times_out() {
        let mut command = Command::new("/bin/sh");
        command.args(["-c", "sleep 10 &"]);
        let started = Instant::now();
        assert_eq!(
            run_with_timeout(command, Duration::from_millis(200)),
            Err(MultiplexerError::TimedOut)
        );
        assert!(started.elapsed() < Duration::from_secs(5));
    }

    #[test]
    fn tmux_returns_the_pane_it_was_given() {
        let id = Some(PaneId("%7".to_string()));
        assert_eq!(Tmux::new(id.clone()).current_pane(), id);
        assert_eq!(Tmux::new(None).current_pane(), None);
    }
}
