// YOURS TO WRITE: Phase 1 of the Rust migration plan.
//
// This file is only a guide for now: it has no `fn main`, so it will not compile.
// That is fine until Cargo.toml has a [package] table, which is the point where
// preflight section 8 starts building the crate. Write the program under these
// notes, then thin them out.
//
// ---------------------------------------------------------------------------------
// The goal for Phase 1
// ---------------------------------------------------------------------------------
// A `cockpit` binary that answers `--version` and `--help`, and nothing else yet.
// It is deliberately small. What you learn here is the loop of editing, running
// `cargo build`, reading the compiler's complaint and fixing it. Every later phase
// adds a subcommand to the same skeleton:
//
//     cockpit hook state running     (Phase 2, replaces claude-record-state.sh)
//     cockpit bar                    (Phase 4, replaces claude-fleet-bar.sh)
//     cockpit statusline             (Phase 7)
//
// ---------------------------------------------------------------------------------
// Step 1. Hello, world, through Cargo
// ---------------------------------------------------------------------------------
// Write the smallest `fn main` that prints something, then run `cargo run`. This
// proves the toolchain and the manifest before clap is involved.
//   Book ch. 1.2: https://doc.rust-lang.org/book/ch01-02-hello-world.html
//
// ---------------------------------------------------------------------------------
// Step 2. Describe the command line as a struct
// ---------------------------------------------------------------------------------
// With clap's derive style you write a struct and put attributes on it. clap then
// writes the parser, the --help text and the --version flag for you:
//
//   - `use clap::Parser;` brings in the trait whose `parse()` method you call.
//   - `#[derive(Parser)]` on a struct asks clap to generate that trait's code.
//   - `#[command(version, about)]` turns on --version, which reads the version
//     from Cargo.toml, and --help, which takes its text from the struct's
//     `///` doc comment.
//   - In main, call `Cli::parse()` (or whatever you named the struct). It exits
//     on its own for --help, --version or a bad argument.
//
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
