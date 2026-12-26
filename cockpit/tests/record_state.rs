//! Runs the built binary against every record-state fixture: what the bash did, the Rust
//! must do. fixtures/README.md describes the format. Each case gets its own HOME under
//! cargo's temporary directory, so ~/.claude/status is never touched.

use serde_json::Value;
use std::collections::BTreeMap;
use std::io::Write;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};
use std::{env, fs};

/// The hook does nothing for these. The bash still creates its empty directories
/// first; the Rust does not, so only their files are compared.
const NOTHING_TO_DO: [&str; 6] = [
    "no-argument",
    "no-tmux-pane",
    "no-tmux-pane-clear",
    "state-wrong-case",
    "tmux-pane-empty",
    "unknown-state",
];

/// The one deliberate difference: the bash ignores extra arguments, and the Rust treats
/// them as a bad call and does nothing.
const EXTRA_ARGUMENTS: &str = "extra-arguments";

/// Path relative to HOME -> content, or None for a directory (whose path ends in `/`).
type Tree = BTreeMap<String, Option<String>>;

/// What one run of the binary did.
struct Outcome {
    before: Tree,
    after: Tree,
    /// Each stub call: the program, then its arguments.
    calls: Vec<Vec<String>>,
    exit: Option<i32>,
    printed: String,
    seconds: std::ops::RangeInclusive<u64>,
}

#[test]
fn every_fixture_matches_the_bash() {
    for fixture in fixtures() {
        let name = text(&fixture["name"]);
        let outcome = run(&fixture, &format!("live-{name}"), &[]);
        assert_silent_success(&name, &outcome);

        if name == EXTRA_ARGUMENTS {
            assert_eq!(outcome.after, outcome.before, "{name}: files");
            continue;
        }

        let mut after = outcome.after.clone();
        let mut expected = fixture["result"]["after"].clone();
        if NOTHING_TO_DO.contains(&name.as_str()) {
            after.retain(|_, content| content.is_some());
            expected
                .as_object_mut()
                .unwrap()
                .retain(|_, content| !content.is_null());
        }
        // {epoch} is whichever second the run fell in.
        assert!(
            outcome
                .seconds
                .clone()
                .any(|now| after == tree(&expected, *outcome.seconds.start(), now)),
            "{name}: files\n  got  {after:#?}\n  want {expected:#}"
        );
        assert_eq!(outcome.calls, expected_calls(&fixture), "{name}: calls");
    }
}

/// --shadow: the same state file, but under shadow/, and nothing else anywhere.
#[test]
fn shadow_writes_only_the_state_file_under_shadow() {
    const SHADOW: &str = ".claude/status/shadow/";
    for fixture in fixtures() {
        let name = text(&fixture["name"]);
        if name == EXTRA_ARGUMENTS {
            continue; // already carries its own --shadow
        }
        let outcome = run(&fixture, &format!("shadow-{name}"), &["--shadow"]);
        assert_silent_success(&name, &outcome);
        assert_eq!(outcome.calls, Vec::<Vec<String>>::new(), "{name}: calls");

        let files = |tree: &Tree, in_shadow: bool| -> Tree {
            tree.iter()
                .filter(|(path, content)| {
                    content.is_some() && path.starts_with(SHADOW) == in_shadow
                })
                .map(|(path, content)| (path.replace(SHADOW, ".claude/status/"), content.clone()))
                .collect()
        };
        assert_eq!(
            files(&outcome.after, false),
            files(&outcome.before, false),
            "{name}: a real file changed"
        );

        // The one file the bash wrote in this run is the one holding {epoch}.
        let mut written = fixture["result"]["after"].clone();
        written.as_object_mut().unwrap().retain(|_, content| {
            content
                .as_str()
                .is_some_and(|line| line.contains("{epoch}"))
        });
        let shadow = files(&outcome.after, true);
        assert!(
            outcome
                .seconds
                .clone()
                .any(|now| shadow == tree(&written, now, now)),
            "{name}: shadow files\n  got  {shadow:#?}\n  want {written:#}"
        );
    }
}

/// `clear --shadow` removes the shadow's copy and leaves the real one.
#[test]
fn shadow_clear_removes_the_shadow_file() {
    let fixture: Value = serde_json::json!({
        "argv": ["clear"],
        "env": {"TMUX_PANE": "%9"},
        "stdin": r#"{"session_id":"s1"}"#,
        "stubs": {},
        "files": {".claude/status/s1": "done|1|%9|/a\n", ".claude/status/shadow/s1": "done|1|%9|/a\n"},
    });
    let outcome = run(&fixture, "shadow-clear-both", &["--shadow"]);
    assert_silent_success("shadow clear", &outcome);
    assert!(outcome.after.contains_key(".claude/status/s1"));
    assert!(!outcome.after.contains_key(".claude/status/shadow/s1"));
}

/// An action that fails does not stop the ones after it: with no state file to remove,
/// `clear` still takes the marker and the heartbeat. No fixture has this mix.
#[test]
fn a_failed_action_does_not_stop_the_rest() {
    let fixture: Value = serde_json::json!({
        "argv": ["clear"],
        "env": {"TMUX_PANE": "%9"},
        "stdin": r#"{"session_id":"s1"}"#,
        "stubs": {},
        "files": {".claude/status/hb/9": "1\n", ".claude/status/markers/viewed-s1": ""},
    });
    let outcome = run(&fixture, "clear-no-state-file", &[]);
    assert_silent_success("clear without a state file", &outcome);
    assert!(!outcome.after.contains_key(".claude/status/hb/9"));
    assert!(
        !outcome
            .after
            .contains_key(".claude/status/markers/viewed-s1")
    );
}

/// clap exits 2 on a bad argument, which Claude Code reads as "block this prompt".
#[test]
fn a_bad_hook_call_is_silent_and_exits_0() {
    let calls: [&[&str]; 5] = [
        &["hook"],
        &["hook", "nonsense"],
        &["hook", "state"],
        &["hook", "state", "bogus"],
        &["hook", "state", "idle", "--nonsense"],
    ];
    for args in calls {
        let output = cockpit().args(args).output().unwrap();
        assert_eq!(output.status.code(), Some(0), "{args:?}");
        assert!(output.stdout.is_empty(), "{args:?} printed to stdout");
        assert!(output.stderr.is_empty(), "{args:?} printed to stderr");
    }
}

/// The silence is for hooks only: a person still gets clap's answers.
#[test]
fn a_person_still_gets_clap_output() {
    let version = cockpit().arg("--version").output().unwrap();
    assert!(version.status.success());
    assert!(!version.stdout.is_empty());

    let mistake = cockpit().arg("nonsense").output().unwrap();
    assert_eq!(mistake.status.code(), Some(2));
    assert!(!mistake.stderr.is_empty());
}

// --- running a case ---------------------------------------------------------------

fn cockpit() -> Command {
    Command::new(env!("CARGO_BIN_EXE_cockpit"))
}

fn run(fixture: &Value, case: &str, extra_args: &[&str]) -> Outcome {
    let case_dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(case);
    let _ = fs::remove_dir_all(&case_dir);
    let home = case_dir.join("home");
    let call_log = case_dir.join("calls");
    fs::create_dir_all(&home).unwrap();

    let start = now();
    for (path, content) in tree(&fixture["files"], start, start) {
        let path = home.join(path);
        match content {
            Some(content) => {
                fs::create_dir_all(path.parent().unwrap()).unwrap();
                fs::write(path, content).unwrap();
            }
            None => fs::create_dir_all(path).unwrap(),
        }
    }
    for program in ["claude-notify.sh", "claude-tab-label.sh"] {
        install_stub(&home, program, &fixture["stubs"][program], &call_log);
    }

    let before = snapshot(&home);
    let mut child = cockpit()
        .args(["hook", "state"])
        .args(strings(&fixture["argv"]))
        .args(extra_args)
        .env_clear()
        .env("HOME", &home)
        .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
        .envs(
            fixture["env"]
                .as_object()
                .unwrap()
                .iter()
                .map(|(name, value)| (name, text(value))),
        )
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    // A case that exits before reading stdin may close the pipe first; that is fine.
    let _ = child
        .stdin
        .take()
        .unwrap()
        .write_all(text(&fixture["stdin"]).as_bytes());
    let output = child.wait_with_output().unwrap();

    Outcome {
        before,
        after: snapshot(&home),
        calls: read_calls(&call_log),
        exit: output.status.code(),
        printed: String::from_utf8_lossy(&[output.stdout, output.stderr].concat()).into_owned(),
        seconds: start..=now(),
    }
}

/// `how` is the fixture's word for the script: absent (it records its call and exits 0),
/// "missing", "not-executable" or "exit:N".
fn install_stub(home: &Path, program: &str, how: &Value, call_log: &Path) {
    let how = how.as_str().unwrap_or("record");
    if how == "missing" {
        return;
    }
    let exit = how.strip_prefix("exit:").unwrap_or("0");
    let path = home.join(".claude/hooks/sessions").join(program);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    // One call is a run of NUL-ended words, closed by a record separator (octal 036).
    // The echo checks that nothing a script prints can reach the hook's stdout.
    let script = format!(
        "#!/bin/sh\necho noise\n{{ printf '%s\\0' {program} \"$@\"; printf '\\036'; }} >> '{}'\nexit {exit}\n",
        call_log.display()
    );
    fs::write(&path, script).unwrap();
    let mode = if how == "not-executable" {
        0o644
    } else {
        0o755
    };
    fs::set_permissions(&path, fs::Permissions::from_mode(mode)).unwrap();
}

fn read_calls(call_log: &Path) -> Vec<Vec<String>> {
    fs::read_to_string(call_log)
        .unwrap_or_default()
        .split_terminator('\u{1e}')
        .map(|call| call.split_terminator('\0').map(str::to_string).collect())
        .collect()
}

fn assert_silent_success(name: &str, outcome: &Outcome) {
    assert_eq!(outcome.exit, Some(0), "{name}: exit");
    assert_eq!(outcome.printed, "", "{name}: output");
}

// --- reading the fixtures -----------------------------------------------------------

fn fixtures() -> Vec<Value> {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/record-state");
    let mut paths: Vec<PathBuf> = fs::read_dir(dir)
        .unwrap()
        .map(|entry| entry.unwrap().path())
        .collect();
    paths.sort();
    assert!(!paths.is_empty(), "no fixtures found");
    paths
        .iter()
        .map(|path| serde_json::from_str(&fs::read_to_string(path).unwrap()).unwrap())
        .collect()
}

fn text(value: &Value) -> String {
    value.as_str().unwrap().to_string()
}

fn strings(value: &Value) -> Vec<String> {
    value.as_array().unwrap().iter().map(text).collect()
}

fn expected_calls(fixture: &Value) -> Vec<Vec<String>> {
    fixture["result"]["calls"]
        .as_array()
        .unwrap()
        .iter()
        .map(|call| {
            let mut words = vec![text(&call["program"])];
            words.extend(strings(&call["argv"]));
            words
        })
        .collect()
}

/// A fixture's files with the times filled in: {epoch-N} counts back from `start`, when
/// the inputs were written, and {epoch} is `now`, when the hook wrote its line.
fn tree(files: &Value, start: u64, now: u64) -> Tree {
    let expand = |content: &str| {
        let mut content = content.replace("{epoch}", &now.to_string());
        while let Some((head, rest)) = content.split_once("{epoch-") {
            let (seconds, tail) = rest.split_once('}').unwrap();
            let time = start - seconds.parse::<u64>().unwrap();
            content = format!("{head}{time}{tail}");
        }
        content
    };
    files
        .as_object()
        .unwrap()
        .iter()
        .map(|(path, content)| (path.clone(), content.as_str().map(expand)))
        .collect()
}

/// Everything under HOME except the stub scripts, which the fixtures do not list.
fn snapshot(home: &Path) -> Tree {
    fn walk(dir: &Path, prefix: &str, found: &mut Tree) {
        for entry in fs::read_dir(dir).unwrap() {
            let entry = entry.unwrap();
            let path = format!("{prefix}{}", entry.file_name().to_str().unwrap());
            if path == ".claude/hooks" {
                continue;
            }
            if entry.file_type().unwrap().is_dir() {
                walk(&entry.path(), &format!("{path}/"), found);
                found.insert(format!("{path}/"), None);
            } else {
                found.insert(path, Some(fs::read_to_string(entry.path()).unwrap()));
            }
        }
    }
    let mut found = Tree::new();
    walk(home, "", &mut found);
    found
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs()
}
