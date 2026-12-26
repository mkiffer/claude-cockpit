mod apply;
mod state;

use clap::{Parser, Subcommand};
use std::io::Read;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() {
    // try_parse, not parse: parse exits 2 on a bad argument, and on UserPromptSubmit
    // Claude Code reads 2 as "block this prompt". So a bad hook call does nothing, in
    // silence. A person at a prompt still gets clap's message, --help and --version.
    let cli = match Cli::try_parse() {
        Ok(cli) => cli,
        Err(error) if is_hook_call() && error.use_stderr() => return,
        Err(error) => error.exit(),
    };
    match cli.cmd {
        Cmd::Hook {
            hook: HookKind::State { state, shadow },
        } => run_state_hook(state, shadow),
        // Phase 4.
        Cmd::Bar { refresh: _ } => {}
    }
}

fn is_hook_call() -> bool {
    std::env::args_os().nth(1).is_some_and(|arg| arg == "hook")
}

/// Gathers the facts, plans, then applies. This is where errors stop: nothing is
/// returned or printed, so the hook always exits 0.
fn run_state_hook(state: state::AgentState, shadow: bool) {
    // A session outside tmux has no pane to report on.
    let Some(pane_id) = env_text("TMUX_PANE") else {
        return;
    };
    let Some(home) = env_text("HOME") else {
        return;
    };
    let dirs = apply::Dirs::under_home(Path::new(&home));

    let payload = state::Payload::parse(&read_stdin());
    let env = state::Env {
        pane_id,
        time_now: seconds_since_epoch(),
        label_marker_exists: dirs.label_marker(&payload.session_id).exists(),
    };
    let actions = state::plan_actions(state, payload, env);

    // Shadow mode is the next step. Until then --shadow must not touch the real files.
    if !shadow {
        apply::apply_actions(&actions, &dirs);
    }
}

/// An environment variable's text. Unset and empty both count as missing.
fn env_text(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|text| !text.is_empty())
}

/// Everything on stdin. Bytes that are not UTF-8 are replaced rather than losing the
/// whole payload, which is what jq does too.
fn read_stdin() -> String {
    let mut bytes = Vec::new();
    // A failed read leaves what arrived so far, and parse() copes with anything.
    let _ = std::io::stdin().read_to_end(&mut bytes);
    String::from_utf8_lossy(&bytes).into_owned()
}

fn seconds_since_epoch() -> u64 {
    // The error case is a clock set before 1970.
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |elapsed| elapsed.as_secs())
}

#[derive(Parser)]
#[command(version, about)]
struct Cli {
    #[command(subcommand)]
    cmd: Cmd,
}

#[derive(Subcommand)]
enum Cmd {
    Hook {
        #[command(subcommand)]
        hook: HookKind,
    },

    Bar {
        #[arg(long)]
        refresh: bool,
    },
}

#[derive(Subcommand)]
enum HookKind {
    /// Replaces claude-record-state.sh (Phase 2)
    State {
        state: state::AgentState,
        #[arg(long)]
        shadow: bool,
    },
}

//   Tutorial, chapter 1: https://docs.rs/clap/latest/clap/_derive/_tutorial/index.html
//   Every attribute:     https://docs.rs/clap/latest/clap/_derive/index.html
//   Your exact version:  `cargo doc --open` builds docs for clap as it is in
//                        Cargo.lock, and they work offline.
//
// Concepts this touches, and where the Book covers them:
//   struct          ch. 5   https://doc.rust-lang.org/book/ch05-00-structs.html
//   derive          app. C  https://doc.rust-lang.org/book/appendix-03-derivable-traits.html
//   traits (`use`)  ch. 10  (skim for now; Phase 3 is where you write one)
//
// ---------------------------------------------------------------------------------
// Step 3, a stretch: an empty slot for subcommands
// ---------------------------------------------------------------------------------
// Phase 2 needs `cockpit hook state <idle|running|...>`. In clap that is an `enum`
// whose variants are the subcommands, held in a field marked
// `#[command(subcommand)]`. You then pick the action with `match`. Wire it up with
// one harmless variant, if you like, so Phase 2 starts from a shape you already
// understand. If it fights you, skip it: --version alone passes the gate.
//   enum and match  ch. 6   https://doc.rust-lang.org/book/ch06-00-enums.html
//   clap subcommands, tutorial ch. 3 ("Subcommands")
//
// ---------------------------------------------------------------------------------
// Step 4. One test, so preflight has something to run
// ---------------------------------------------------------------------------------
// clap can check your struct's attributes for mistakes at test time. Its docs call
// this `debug_assert`. Put it in a `#[cfg(test)] mod tests { ... }` block at the
// bottom of this file, then run `cargo test`. Search the clap docs for
// "debug_assert" to see the two lines it takes.
//   Book ch. 11.1: https://doc.rust-lang.org/book/ch11-01-writing-tests.html
//
// ---------------------------------------------------------------------------------
// Rules from this repo that apply even to something this small
// ---------------------------------------------------------------------------------
// - A hook's stdout goes into the conversation. Later subcommands that run as hooks
//   must print nothing on success. --version and --help are run by hand, so they
//   can print.
// - Keep it synchronous: no async and no tokio (the plan's "habits" section).
// - Run `cargo fmt` and `cargo clippy` before asking for a review, so the review is
//   about design rather than style.
//
// When it works, run `bash promote.sh`, then `~/.claude/bin/cockpit --version`. Then
// write a line or two in LEARNING.md.

#[cfg(test)]
mod tests {
    use super::*;
    use clap::CommandFactory;

    #[test]
    fn clap_setup() {
        Cli::command().debug_assert()
    }
}
