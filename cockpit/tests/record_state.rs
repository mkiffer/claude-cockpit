//! Runs the built binary as Claude Code and a person would.

use std::process::Command;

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

fn cockpit() -> Command {
    Command::new(env!("CARGO_BIN_EXE_cockpit"))
}
