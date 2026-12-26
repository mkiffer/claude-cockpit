mod state;
use clap::{Parser, Subcommand};

fn main() {
    let cli = Cli::parse();
    match cli.cmd {
        Cmd::Hook {
            hook: HookKind::State { state, .. },
        } => {
            // Payload and Env are built here, not parsed by clap: they come from
            // stdin, the environment and the clock, never from the command line.

            // TODO: from the JSON on stdin (serde, next step)
            let payload = state::Payload {
                session_id: String::new(),
                cwd: String::new(),
            };
            // TODO: $TMUX_PANE, the clock, and markers/label-<sid>
            let env = state::Env {
                pane_id: String::new(),
                time_now: 0,
                label_marker_exists: false,
            };
            let _actions: Vec<state::Action> = state::plan_actions(state, payload, env);
        }
        Cmd::Bar { refresh: _ } => println!("bar"),
    }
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
