# Handoff: the rest of the Zellij spike (chunks 3 to 5)

Written 2026-12-20 by the session that did chunks 1 and 2 ("Zellij spike
measurement"). The brief is still `docs/handoff-zellij-spike.md`: its ground rules and
chunk questions are not repeated here. This note adds where things stand, what was
learned about measuring Zellij, and a plan for what is left.

Read, in order: `CLAUDE.md`, the brief, `## Zellij` in `docs/macos-traps.md`, this note.

## Where it stands

| Chunk | State | Commit |
|---|---|---|
| 1a keys, through `expect` | answered | b0fd97f |
| 1b keys, from the iPad | **open, the user's**: `MANUAL-TEST.md`, Round 4a | boxes added in b0fd97f |
| 2 floating panes | answered | e53d847 |
| 3 status bar | answered; plugins (zjstatus or our own) skipped by the user's choice | with this note |
| 4 CLI, 5 hooks | answered 2026-12-20 | with this note |
| The summary at the top of `## Zellij` | written; says what is unmeasured | with this note |

The plan for chunks 3 to 5 below is done. Only chunk 1b is open: when the user
reports it, write it up and delete both handoff files in that commit.

The commits are on local `main`, not pushed. `cockpit/COORDINATOR.md`, `cockpit/Cargo.*` and `cockpit/src/state.rs`
were also modified in the tree: those belong to the Rust work, not to the spike.

The user's instructions on 2026-12-19 and 20: report each chunk's findings to them, and
commit only when they say so. They also asked for the `ZELLIJ SPIKE REPORT` message to
go to the "rust coordinator" session; it was sent as `paused` after each chunk. That
session's ledger still calls chunk 2 uncommitted.

## What chunks 1 and 2 found

The measurements are in `docs/macos-traps.md`. The parts the remaining chunks lean on:

- All 13 of the cockpit's Alt chords and Alt Space reach Zellij and can be bound. The
  default preset takes many Ctrl keys, Alt Up and Alt Down from the application;
  `default_mode "locked"` gives back every Ctrl letter except `Ctrl g`.
- A floating pane is an ordinary pane: not modal, it outlives its client, and it opens
  with no client attached. fzf runs in one. Closing on the same key is the script's job.
- With a float open, **two panes read `is_focused: true`** in `list-panes --json`.
- Tab names are stored as typed, minus control characters, so `#` must not be doubled.
  A name starting with a dash needs `--` before it.
- Sizes in `config.kdl` must be quoted; bare integers are ignored with no error.

Nothing found so far blocks the switch.

## The open iPad checks

Three unticked boxes in `MANUAL-TEST.md`, Round 4a, for the user only: the control on
the Mac's own keyboard, the same five Option chords over Jump Desktop, and one chord
firing a binding from the iPad. The first was rehearsed through `expect` with four of
the five chords (not `h`), and printed as the box says. When the user reports a result,
it goes under *Keys* in `docs/macos-traps.md`, replacing the *Not measured* line.

## Plan for the remaining chunks

Chunk 4 first is worth considering: 3 and 5 both use the CLI it times.

**3. The status bar.**
- Compare the routes the brief names: the built-in bar, zjstatus, a plugin of our own.
  zjstatus is a third-party download and building a plugin may need a Rust wasm target;
  neither was checked for, and either needs the user's yes first.
- What to find for each: can it show text we push (`zellij pipe`, or a pane or tab
  name) so that nothing polls; how often it redraws; CPU while idle; whether it can read
  `.rendered` or `fleet.json` itself. `zellij action --help` also lists `set-pane-color`
  and attention states, which were not tried.
- A one-row borderless pane running a small program is a fourth route to measure.
- Left over from chunk 2: how a bar **draws** a tab name holding `#[fg=red]`, `{name}`
  or a wide character. Only the stored name was checked.

**4. The CLI as an adapter.**
- The trait sketch is in the plan doc, *The multiplexer interface* (linked at the top of
  `cockpit/COORDINATOR.md`). This session did not open that doc.
- Time `list-panes --json`, `list-tabs`, `current-tab-info`, `dump-screen --pane-id`,
  `rename-tab --tab-id` and `rename-tab-by-id`, with a tmux `list-panes -a` beside them.
  `hyperfine` is not installed: ask, or use a timed loop.
- The only figure so far: two `list-panes --json` calls, each piped to `jq`, took about
  60ms together. That includes `jq`, so it is not the cost of the call.
- `list-panes --json` already carries `id`, `tab_id`, `tab_name`, `pane_cwd`,
  `pane_command`, `terminal_command` and `is_focused`. Check whether `pane_cwd` and
  `pane_command` follow a `cd` and a new program. Nothing like `@claude-role` was seen.
- `zellij events` streams pane, tab and client changes as JSON lines, and `zellij
  subscribe` streams a pane's screen. Either might replace polling; neither was run.
- Check from outside the session (`zellij -s <name> action ...`), from inside it, and
  with several sessions alive.

**5. Hooks.**
- Pass a throwaway settings file to a `claude` started in a spike session, with a hook
  that writes `env` to a file. Record `$ZELLIJ_PANE_ID`, `$ZELLIJ_SESSION_NAME` and
  PATH. In a floating pane the first two were set, the pane id as a bare number.
- See whether `~/.claude/settings.json` hooks also load there. If they do, the live
  cockpit's hooks run on the spike's session and write to its state files.
- From the hook: map its pane id to a `tab_id`, then rename that tab while **another**
  tab is focused.
- Left over from chunk 1: does Claude Code's prompt add a newline on `Shift Enter`?
  Zellij delivers `ESC [ 13 ; 2 u` to a program that asks for the kitty protocol.

**Then** the report the brief asks for, and delete both handoff files in that commit.

## Measuring it: what cost time

- **The user has a session of their own, `splendid-salamander`.** Not the spike's. No
  `kill-all-sessions` or `delete-all-sessions`.
- Put these in every scratch config, or first-run screens may take the keys:
  `show_startup_tips false`, `show_release_notes false`, `show_setup_screen false`,
  `session_serialization false`.
- The shell here is zsh: `$keys` does not split into words. Put rigs in a bash script.
  `sed` is GNU sed, so no `''` after `-i`.
- `expect` with `log_user 0` logs nothing unless `log_file` has `-a`.
- One session per key when testing a preset: a key that changes mode alters what every
  later key does.
- Preflight on 2026-12-19 gave 57 passed, 1 failed: the crate did not compile, because
  of the unfinished work in `cockpit/src/state.rs`. It takes longer than 100 seconds.

The driver used for chunk 2: press keys on a real client and query the same session.
The session's own scripts were in a temporary folder, so this is the copy to keep.
Start a client with `C(["--config", cfg, "-s", "spike-x", "-n", layout])`, wait about
five seconds, and finish with `end("spike-x")`.

```python
import os,pty,subprocess,threading,time,json,fcntl,termios,struct,select,signal
Z=os.path.expanduser("~/.local/bin/zellij"); S=os.path.dirname(os.path.abspath(__file__))
class C:
    """one attached client on its own pty"""
    def __init__(s,args,rows=40,cols=140):
        s.buf=b""; s.pid,s.fd=pty.fork()
        if s.pid==0:
            os.environ["TERM"]="xterm-256color"
            for k in [k for k in os.environ if k.startswith("ZELLIJ")]: del os.environ[k]
            time.sleep(.3); os.execv(Z,[Z]+args)
        fcntl.ioctl(s.fd,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
        threading.Thread(target=s.rd,daemon=True).start()
    def rd(s):
        try:
            while True:
                d=os.read(s.fd,65536)
                if not d: break
                s.buf+=d
        except OSError: pass
    def key(s,b,w=1.0): os.write(s.fd,b); time.sleep(w)
    def kill(s):
        try: os.kill(s.pid,signal.SIGHUP)
        except OSError: pass
        time.sleep(1)
        try: os.close(s.fd)
        except OSError: pass
def act(n,*a,t=5):
    r=subprocess.run(["gtimeout",str(t),Z,"-s",n,"action",*a],capture_output=True,text=True)
    return r.returncode,(r.stdout+r.stderr).rstrip()
def panes(n):
    rc,o=act(n,"list-panes","--json")
    try: return json.loads(o)
    except Exception: return [o]
def brief(n):
    return [{k:p.get(k) for k in ("id","title","is_floating","is_focused","is_suppressed","exited","pane_x","pane_y","pane_rows","pane_columns","pane_content_rows","pane_content_columns") } for p in panes(n) if isinstance(p,dict) and not p.get("is_plugin")] or panes(n)
def end(n):
    for c in ("kill-session","delete-session"): subprocess.run(["gtimeout","5",Z,c,n],capture_output=True)
```
