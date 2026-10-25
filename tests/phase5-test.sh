#!/opt/homebrew/bin/bash
# Phase 5: the status line, the notifier, and the tab label. Four rigs, because the
# claims are of four kinds.
#
#   A. NO TMUX, A STUB git       what the status line draws, and what it re-spawns
#   B. A RECORDING STUB          what the notifier writes to the client's tty, which
#                                of lsappinfo / afplay it calls, and -- the whole
#                                point -- which it does NOT
#   C. A LIVE tmux SERVER        a real window, really renamed
#   D. THE SEAM                  that claude-status.sh reaches the two new scripts
#
# The stubs are executables that append their argv to a log. VERIFY A STUB IS BEING
# USED before believing any result it produces: a shim that is silently ignored
# reports zero calls, and zero calls is exactly what several of these checks are
# asserting. Rig B's first assertion is therefore that the stub logged ANYTHING.
#
# tests/BROKEN-ON-PURPOSE.md records each of these being made to fail by breaking
# its subject. Two of Phase 4's turned out to be inert on the first attempt, which
# is why that step is not optional.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
BASH5=/opt/homebrew/bin/bash
TM=/opt/homebrew/bin/tmux
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }

TMP=$(mktemp -d)
SOCK="cockpit-phase5-$$"
cleanup() {
    "$TM" -L "$SOCK" kill-server 2>/dev/null
    # A tmux socket FILE outlives the server it belonged to -- kill-server does not
    # unlink it. One per run, forever, in /tmp/tmux-$UID, unless this line runs.
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK"
    rm -rf "$TMP" 2>/dev/null
}
trap cleanup EXIT

# --- the sandbox ------------------------------------------------------------------
#
# THE REPO LAYOUT IS MIRRORED, NOT FLATTENED, and that is load-bearing:
# statusline-command.sh finds its library at ${BASH_SOURCE[0]%/*}/hooks/, so a copy
# that does not sit one level above a hooks/ directory silently takes its own
# no-library fallback branch -- which draws an uncoloured line that passes a naive
# "did it print something" check while testing nothing.
mkdir -p "$TMP/claude/hooks" "$TMP/bin" "$TMP/home/.claude/status/markers" \
         "$TMP/home/.claude/status/hb" "$TMP/home/.claude/status/locks" \
         "$TMP/home/.claude/projects"
cp -R "$REPO"/claude/hooks/. "$TMP/claude/hooks/"
cp "$REPO"/claude/statusline-command.sh "$TMP/claude/"
H="$TMP/claude/hooks"

# Every absolute path the production scripts name is repointed at a stub HERE, in
# the copy. The alternative -- an env-var seam in the shipped script -- puts a test
# hook on the hot path forever, and this repo already chose the perl rewrite for the
# same problem in tests/editor-test.sh.
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}"          "$H/lib/claude-lib.sh"
perl -pi -e "s{^CLAUDE_TIMEOUT=.*}{CLAUDE_TIMEOUT=$TMP/bin/gtimeout}" "$H/lib/claude-lib.sh"
perl -pi -e "s{/usr/bin/afplay}{$TMP/bin/afplay}g"                    "$H/fleet/claude-notify.sh"
# THE FRONTMOST CHECK LIVES IN ITS OWN FILE, so the stub has to be pointed at THAT
# one. It moved there in Phase 5 so claude-fleet-update.sh could share it, and the
# rig rewriting only claude-notify.sh silently fell through to the REAL lsappinfo --
# which answers about whatever app is genuinely in front of the machine running the
# tests. That is a test whose result depends on where the mouse was.
perl -pi -e "s{/usr/bin/lsappinfo}{$TMP/bin/lsappinfo}g"              "$H/fleet/claude-is-foreground.sh"

# A gtimeout that is not gtimeout: the real one is fine, but pointing it at the stub
# dir means `gtimeout 2 git ...` resolves `git` through the stubbed PATH rather than
# through the caller's. Shifting off the duration is the whole job.
cat > "$TMP/bin/gtimeout" <<'EOF'
#!/opt/homebrew/bin/bash
shift
exec "$@"
EOF

cat > "$TMP/bin/afplay" <<EOF
#!/opt/homebrew/bin/bash
printf '%s\n' "\$*" >> "$TMP/afplay.log"
EOF

cat > "$TMP/bin/lsappinfo" <<EOF
#!/opt/homebrew/bin/bash
printf '%s\n' "\$*" >> "$TMP/lsappinfo.log"
if [ "\$1" = front ]; then printf 'ASN:0x0-0xstub:\n'
else printf '"CFBundleIdentifier"="%s"\n' "\$(cat "$TMP/frontmost" 2>/dev/null)"; fi
EOF

cat > "$TMP/bin/git" <<EOF
#!/opt/homebrew/bin/bash
printf '%s\n' "\$*" >> "$TMP/git.log"
cat "$TMP/git.out" 2>/dev/null
EOF
chmod +x "$TMP/bin"/*

SL="$TMP/claude/statusline-command.sh"
# HOME is redirected so the caches and markers these scripts write land in the
# sandbox rather than in the user's live cockpit -- a test that writes a notify
# marker into ~/.claude/status can suppress a real notification hours later.
run_sl() { HOME="$TMP/home" PATH="$TMP/bin:$PATH" "$BASH5" "$SL"; }

payload() {
    printf '{"workspace":{"current_dir":"%s"},"model":{"display_name":"Opus 5"}%s}' "$1" "${2:-}"
}
RL=',"context_window":{"used_percentage":42.7},"rate_limits":{"five_hour":{"used_percentage":13},"seven_day":{"used_percentage":88.2}}}'
RL=${RL%\}}

# --- the git fixtures, WRITTEN BY HAND RATHER THAN BY `git init` ------------------
#
# The branch half of the status line reads `.git/HEAD` with builtins and forks
# nothing, so what is under test is a FILE FORMAT READER and the fixtures are files.
# Calling `git init` here would test git's ability to write those files, which is
# not in doubt, and would put a real `git` in a rig whose whole point is that the
# stubbed one is never reached.
#
# The shapes are real ones, checked against a `git worktree add` and a
# `git submodule add` on 2026-09-12: a worktree's .git file holds an ABSOLUTE
# gitdir, a submodule's holds a RELATIVE one. Both are covered below because the
# relative case resolves against the directory holding the .git file rather than
# against the cwd, and getting that wrong yields no branch rather than an error.
W="$TMP/w"
mkdir -p "$W/repo/.git" "$W/repo/a/b/c" "$W/plain" "$W/wt" "$W/sub/deep" "$W/realsub" \
         "$W/repo/.git/worktrees/wt"
printf 'ref: refs/heads/main\n'              > "$W/repo/.git/HEAD"
printf 'ref: refs/heads/feature\n'           > "$W/repo/.git/worktrees/wt/HEAD"
printf 'gitdir: %s/.git/worktrees/wt\n' "$W/repo" > "$W/wt/.git"
printf 'gitdir: ../realsub\n'                > "$W/sub/.git"
printf 'ref: refs/heads/submain\n'           > "$W/realsub/HEAD"
printf '\n\033[1mA. the status line\033[0m\n'

printf '1 .M N... 100644 100644 100644 x x f\n' > "$TMP/git.out"
: > "$TMP/git.log"

out=$(payload "$W/repo" "$RL" | run_sl)
plain=$(printf '%s' "$out" | perl -pe 's/\e\[[0-9;]*m//g')

# --- 1. every field lands --------------------------------------------------------
# Each piece named separately rather than as one long glob: a single pattern that
# has to match the whole line fails as ONE assertion and tells you nothing about
# which half moved.
miss=""
for want in "@" "  $W/repo main*  " "Opus 5" " ctx:" " 5h:" " 7d:"; do
    case "$plain" in *"$want"*) ;; *) miss="$miss [$want]" ;; esac
done
[ -z "$miss" ] && ok "the line carries host, cwd, dirty branch, model and three bars" \
               || bad "missing from the line:$miss" "$plain"

# --- 2. the bar is eight cells and the fill is rounded, not truncated -------------
# 42.7% of eight is 3.416, and the check is that it is not 4 (a naive ceil) and not
# whatever a float would have produced -- the arithmetic is integer on purpose.
case "$plain" in
    *"ctx:███░░░░░ 42%"*) ok "42.7% fills three of eight and prints as 42%" ;;
    *) bad "unexpected ctx bar" "$plain" ;;
esac

for pair in "0:░░░░░░░░" "100:████████" "50:████░░░░" "6:░░░░░░░░" "7:█░░░░░░░"; do
    pct=${pair%%:*}; want=${pair#*:}
    o=$(payload "$W/repo" ",\"context_window\":{\"used_percentage\":$pct}" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
    case "$o" in *"ctx:$want $pct%"*) ;; *) bad "bar for $pct% is not $want" "$o"; continue ;; esac
done
ok "0, 6, 7, 50 and 100 percent each round to the right number of eighths"

# --- 3. a missing percentage draws NO bar, not an empty one -----------------------
o=$(payload "$W/repo" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *ctx:*|*5h:*|*7d:*) bad "a payload with no percentages still drew a bar" "$o" ;;
    *) ok "no percentage in the payload draws no bar at all" ;;
esac

# --- 4. a payload that is not JSON still draws a line, and exits 0 ----------------
# A status line that dies shows an EMPTY ROW with no error anywhere. Degrading has
# to be visible.
o=$(printf 'not json at all' | run_sl); rc=$?
[ "$rc" -eq 0 ] && [ -n "$o" ] && ok "a non-JSON payload still draws a line and exits 0" \
                              || bad "non-JSON payload: rc=$rc out=[$o]"

o=$(printf '' | run_sl); rc=$?
[ "$rc" -eq 0 ] && ok "an empty payload exits 0" || bad "empty payload rc=$rc"

# --- 5. the dirty cache: ONE spawn, then none inside the TTL ----------------------
# Only the DIRTY half is cached now. The branch is read from HEAD every render, so
# nothing below may assert that a branch survives in a cache -- that would lock in
# the behaviour this section exists to prove is gone.
rm -rf "$TMP/home/.claude/status/statusline-cache"
: > "$TMP/git.log"
payload "$W/repo" "$RL" | run_sl >/dev/null
n1=$(grep -c . "$TMP/git.log")
payload "$W/repo" "$RL" | run_sl >/dev/null
payload "$W/repo" "$RL" | run_sl >/dev/null
n2=$(grep -c . "$TMP/git.log")
[ "$n1" -eq 1 ] && [ "$n2" -eq 1 ] \
  && ok "git runs once cold and not again inside the TTL" \
  || bad "git spawns: $n1 after one render, $n2 after three (want 1 and 1)"

# --- 5b. git is asked for the STATUS ONLY, never for the branch -------------------
# --branch is what made `status` resolve HEAD and the upstream, and it is the flag
# that would come back first if someone folded the two halves together again. The
# check is on the ARGUMENTS rather than on the output, because a git that still
# reports a branch and a status line that ignores it look identical on screen.
case "$(cat "$TMP/git.log")" in
    *--branch*) bad "git was still asked for --branch" "$(cat "$TMP/git.log")" ;;
    *status*--porcelain=v2*) ok "git is asked only for the status, not for the branch" ;;
    *) bad "unexpected git invocation" "$(cat "$TMP/git.log")" ;;
esac

# --- 6. a stale cache DOES respawn ------------------------------------------------
# The other half of the claim, and the one that fails silently: a cache that never
# expires looks identical to a cache that is working until the tree changes.
CW="$W/repo"; ckey="${CW//\//-}"
c="$TMP/home/.claude/status/statusline-cache/dirty${ckey}"
# GUARDED RATHER THAN ASSUMED. A missing cache file used to fall straight into the
# read below, which aborts the whole script -- so a mutation aimed at any LATER
# check in this section never got to run, and the one failure on screen was this
# one. That is the "harness destroyed the subject" mode in CLAUDE.md, and it cost a
# real mutation while this section was being written.
if [ -r "$c" ]; then
    IFS='|' read -r _ d < "$c"
    printf '1|%s\n' "$d" > "$c"
    : > "$TMP/git.log"
    payload "$W/repo" "$RL" | run_sl >/dev/null
    [ "$(grep -c . "$TMP/git.log")" -eq 1 ] && ok "a cache older than the TTL respawns git" \
                                            || bad "stale cache did not respawn git"
else
    bad "no dirty cache file at $c -- nothing cached the dirty marker"
fi

# --- 6b. the OLD three-field cache file is not read -------------------------------
# THE FILE FORMAT CHANGED UNDER A REPO THAT IS THE LIVE MACHINE. The old line was
# `stamp|branch|dirty` and a two-field read of one puts the BRANCH where the dirty
# marker goes -- which draws `mainmain|` on the user's real status line until the
# entry ages out. Six such files were sitting in ~/.claude/status/statusline-cache
# when this was written. The fix is the new `dirty-` name, and this is the check
# that the old name is genuinely not consulted.
printf '%s|zzz|*\n' "$(date +%s)" > "$TMP/home/.claude/status/statusline-cache/git${ckey}"
o=$(payload "$W/repo" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *zzz*) bad "an old-format git- cache file was still read" "$o" ;;
    *main*) ok "an old-format git- cache file is ignored, not misparsed" ;;
    *) bad "no branch at all with an old cache file present" "$o" ;;
esac
rm -f "$TMP/home/.claude/status/statusline-cache/git${ckey}"

# --- 7. a directory that is NOT a repo spawns NO git, EVER ------------------------
# This is the reason the hybrid is worth having. The old shape had to spawn a git to
# discover a non-repo and then cache the MISS to stop doing it every render; the
# walk answers it with stats and no process, so there is nothing to rate-limit. The
# assertion is ZERO, not "one and then no more" -- one would mean the walk is not
# being consulted and the cache is doing the work again.
: > "$TMP/git.out"
rm -rf "$TMP/home/.claude/status/statusline-cache"
: > "$TMP/git.log"
payload "$W/plain" "$RL" | run_sl >/dev/null
payload "$W/plain" "$RL" | run_sl >/dev/null
[ "$(grep -c . "$TMP/git.log")" -eq 0 ] \
  && ok "a directory that is not a repo never forks git at all" \
  || bad "non-repo forked git $(grep -c . "$TMP/git.log") times in two renders"

# --- 7b. ...and writes no cache entry either --------------------------------------
# A cache file for a non-repo would mean the miss is still being stored, which is
# the dead weight the walk removes.
ls "$TMP/home/.claude/status/statusline-cache" 2>/dev/null | grep -q . \
  && bad "a non-repo still wrote a cache entry" "$(ls "$TMP/home/.claude/status/statusline-cache")" \
  || ok "a non-repo writes no cache entry"

# --- 8. the cache is invisible to the four state-file scanners --------------------
# Every one of them globs "$CLAUDE_DIR"/* and filters with [ -f ], so a DIRECTORY
# costs them nothing and needs no new skip pattern in any of them.
printf '1 .M N... 100644 100644 100644 x x f\n' > "$TMP/git.out"
payload "$W/repo" "$RL" | run_sl >/dev/null
found=0
for f in "$TMP/home/.claude/status"/*; do [ -f "$f" ] && found=$((found+1)); done
[ "$found" -eq 0 ] && ok "the cache is a subdirectory, so no state-file scanner sees it" \
                   || bad "$found plain files in the status dir; a scanner would read them"

# --- 9. the branch comes from HEAD, and is NEVER stale ----------------------------
# THE WHOLE POINT OF THE CHANGE, AND THE CHECK THAT CATCHES A REVERT. The branch
# used to ride the same 3s cache as the dirty marker, so a checkout showed the old
# name for up to three seconds. Here the second render happens immediately after the
# first -- well inside the TTL -- and must already say the new name. If someone
# folds the branch back into the cached git, THIS is the check that fails, and
# nothing else in this file would.
rm -rf "$TMP/home/.claude/status/statusline-cache"
o=$(payload "$W/repo" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in *"main"*) ;; *) bad "fixture repo did not read as main" "$o" ;; esac
printf 'ref: refs/heads/switched\n' > "$W/repo/.git/HEAD"
o=$(payload "$W/repo" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *switched*) ok "a branch change shows on the very next render, inside the TTL" ;;
    *main*)     bad "the branch is still cached -- it showed the old name" "$o" ;;
    *) bad "no branch after the HEAD change" "$o" ;;
esac
printf 'ref: refs/heads/main\n' > "$W/repo/.git/HEAD"

# --- 9b. a subdirectory walks up to the repo root ---------------------------------
# A session's cwd is not always a repo root -- MAC-HANDOFF.md makes the same point
# about tab aliases. Without the walk, every session started one directory in would
# show no branch at all.
o=$(payload "$W/repo/a/b/c" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in *"main"*) ok "a cwd below the repo root still finds the branch" ;;
             *) bad "no branch from a subdirectory" "$o" ;; esac

# --- 9c. a worktree's .git FILE is followed (absolute gitdir) ---------------------
# The case MANUAL-TEST.md Round 3 calls the one that read as a lost session on the
# Windows machine. `.git` here is a file, not a directory, so a reader that only
# handles [ -d ] finds nothing and shows no branch.
o=$(payload "$W/wt" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in *"feature"*) ok "a linked worktree's gitdir: file is followed" ;;
             *) bad "no branch from a worktree" "$o" ;; esac

# --- 9d. a RELATIVE gitdir resolves against the .git file, not the cwd ------------
# A submodule's .git holds `gitdir: ../.git/modules/<name>`, and the base it is
# relative to is the directory HOLDING the file, which is not in general the cwd.
#
# IT IS RUN FROM $W/sub/deep, AND THE SUBDIRECTORY IS THE ENTIRE CHECK. Run from
# $W/sub itself this was INERT: there the .git file's directory and the cwd are the
# same string, so `$d/$gitdir` and `$cwd/$gitdir` resolve identically and the
# mutation that swaps one for the other changes nothing observable. It applied, it
# altered real code, and every assertion still passed -- the second failure mode in
# CLAUDE.md, caught here only because the mutation was actually run. One directory
# deeper the two bases differ and the swap resolves to a path that does not exist.
o=$(payload "$W/sub/deep" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in *"submain"*) ok "a relative gitdir: resolves against the .git file's directory" ;;
             *) bad "no branch from a relative gitdir" "$o" ;; esac

# --- 9e. a detached HEAD shows the short sha, not the raw 40 ----------------------
printf 'abc1234def5678901234567890123456789012ab\n' > "$W/repo/.git/HEAD"
rm -rf "$TMP/home/.claude/status/statusline-cache"
o=$(payload "$W/repo" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *abc1234def*) bad "a detached HEAD printed more than seven characters" "$o" ;;
    *abc1234*)    ok "a detached HEAD shows the seven-character short sha" ;;
    *) bad "detached HEAD showed no sha" "$o" ;;
esac

# --- 9f. a .git with an UNREADABLE HEAD still draws a line ------------------------
# The `set -u` shape that killed the old reader was an oid variable assigned only
# inside one arm of a case. That parsing is gone, but the failure MODE is not: this
# file sets -u, a status line that aborts draws an EMPTY ROW with the error going
# somewhere nobody looks, and the branch reader has three names that are assigned
# conditionally. A .git directory with no HEAD in it is the cheapest way to reach
# them all unset.
rm -f "$W/repo/.git/HEAD"
o=$(payload "$W/repo" "$RL" | run_sl 2>"$TMP/sl-err.log"); rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$TMP/sl-err.log" ] && [ -n "$o" ] \
  && ok "a .git with no readable HEAD still draws a line instead of aborting" \
  || bad "rc=$rc err=[$(cat "$TMP/sl-err.log")]"
printf 'ref: refs/heads/main\n' > "$W/repo/.git/HEAD"

# --- 10. a clean tree has no asterisk ---------------------------------------------
: > "$TMP/git.out"
rm -rf "$TMP/home/.claude/status/statusline-cache"
o=$(payload "$W/repo" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *"main*"*) bad "a clean tree printed the dirty marker" "$o" ;;
    *"main"*)  ok "a clean tree prints the branch with no asterisk" ;;
    *) bad "clean tree printed no branch" "$o" ;;
esac

# --- 11. an untracked file alone is dirty -----------------------------------------
# `git diff` cannot see one, which is how a whole added file went missing from the
# review panel on the Windows machine. The status line must not repeat it.
printf '? newfile.txt\n' > "$TMP/git.out"
rm -rf "$TMP/home/.claude/status/statusline-cache"
o=$(payload "$W/repo" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in *"main*"*) ok "an untracked file alone counts as dirty" ;;
             *) bad "an untracked file did not mark the tree dirty" "$o" ;; esac

# --- 12. ~ is substituted only as a PREFIX ----------------------------------------
# Every repo here lives under ~/projects, so a path with the home string deeper
# inside it is the normal case, not a corner one.
: > "$TMP/git.out"
rm -rf "$TMP/home/.claude/status/statusline-cache"
# TWO CASES, AND ONLY THE SECOND ONE HAS ANY TEETH. ${var/pat/rep} replaces the
# FIRST match and ${var/#pat/rep} replaces a match AT THE START, so the two forms
# are identical whenever the home path happens to be at the start -- which it is for
# every ordinary cwd. A check built only on the ordinary case passes with the anchor
# deleted. Caught by mutation, not by reading it.
o=$(payload "$TMP/home/projects/x" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *"~/projects/x"*) ok "~ replaces the home prefix" ;;
    *) bad "the home prefix was not replaced with ~" "$o" ;;
esac
o=$(payload "/elsewhere$TMP/home/x" "$RL" | run_sl | perl -pe 's/\e\[[0-9;]*m//g')
case "$o" in
    *"~"*) bad "the home path was replaced somewhere other than the start" "$o" ;;
    *"/elsewhere$TMP/home/x"*) ok "the home path deeper inside a cwd is left alone" ;;
    *) bad "unexpected non-prefix home handling" "$o" ;;
esac

# --- 13. the colours are the palette's, resolved through claude-theme.sh ----------
# Not "some escape was printed": the exact truecolor SGR for CT_BLUE. A file that
# stopped sourcing the theme would take its fallback branch and print no colour at
# all, which every check above would still pass.
o=$(payload "$W/repo" "$RL" | run_sl)
case "$o" in
    *$'\033'"[38;2;111;158;242m"*) ok "the cwd is drawn in CT_BLUE's exact truecolor SGR" ;;
    *) bad "CT_BLUE not found in the output; is the theme still sourced?" ;;
esac

printf '\n\033[1mB. the notifier\033[0m\n'

NOTIFY="$H/fleet/claude-notify.sh"
# THE BANNER IS A FILE. The notifier writes OSC 9 to a client's tty, found through
# `tmux list-clients`; the stub below names regular files as the ttys, so what
# would have reached iTerm2 is read back byte for byte. $TMP/clients is the client
# list, one `<activity> <tty>` per line.
BANNER="$TMP/tty1"; BANNER2="$TMP/tty2"
osc9() { printf '\033]9;%s\007' "$1"; }
run_notify() {  # <state> <sid> <cwd> [pane]
    : > "$BANNER"; : > "$BANNER2"; : > "$TMP/afplay.log"; : > "$TMP/lsappinfo.log"; : > "$TMP/tmux.log"
    HOME="$TMP/home" TMUX_PANE="${4:-}" "$BASH5" "$NOTIFY" "$1" "$2" "$3" 2>"$TMP/err.log"
    # THE WRITE IS DETACHED ON PURPOSE, so the file fills after the script has
    # already returned. Bounded wait: a fixed sleep is either flaky or slow. The
    # sound is detached separately, so a permission waits for that too.
    local i=0
    while [ "$i" -lt 40 ] && [ ! -s "$BANNER" ] && [ ! -s "$BANNER2" ]; do sleep 0.05; i=$((i+1)); done
    if [ "$1" = permission ]; then
        i=0; while [ "$i" -lt 40 ] && [ ! -s "$TMP/afplay.log" ]; do sleep 0.05; i=$((i+1)); done
    fi
}

# A tmux stub that answers the visibility query. `visible` decides what it says.
cat > "$TMP/bin/tmux" <<EOF
#!/opt/homebrew/bin/bash
printf '%s\n' "\$*" >> "$TMP/tmux.log"
case "\$*" in
  *pane_active*) cat "$TMP/visible" 2>/dev/null ;;
  *window_id*)   printf '@9 %s\n' "\$(cat "$TMP/wname" 2>/dev/null)" ;;
  *list-clients*) cat "$TMP/clients" 2>/dev/null ;;
esac
EOF
chmod +x "$TMP/bin/tmux"
printf '0 0 0\n' > "$TMP/visible"
printf '100 %s\n' "$BANNER" > "$TMP/clients"
printf 'com.googlecode.iterm2\n' > "$TMP/frontmost"

# --- 14. THE STUB IS ACTUALLY BEING USED ------------------------------------------
# First, because every "did NOT happen" check below is worthless if the stub is
# being bypassed -- and a bypassed stub reports exactly the zero this suite reads
# as a pass.
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s1 /w/repo '%1'
[ -s "$BANNER" ] && ok "a banner reached the stub client tty" \
                || bad "no banner reached the stub client tty; every check below is inert"

# --- 15. the notification says which repo and which state -------------------------
[ "$(cat "$BANNER")" = "$(osc9 '✅ repo finished')" ] \
  && ok "a finished turn is one OSC 9 naming the repo, and nothing else" \
  || bad "unexpected notification" "$(cat -v "$BANNER")"

# --- 16. the marker makes it once per work cycle ----------------------------------
run_notify done s1 /w/repo '%1'
[ ! -s "$BANNER" ] && ok "a second call for the same session notifies nothing" \
                             || bad "the marker did not suppress the second notification"

# --- 17. ...and says nothing on stderr while doing it -----------------------------
# `: > file` under noclobber prints "cannot overwrite existing file" unless stderr
# is redirected BEFORE the failing redirect. Claude Code surfaces hook stderr, so
# this is a visible error on the path that is working correctly.
[ ! -s "$TMP/err.log" ] && ok "the deduplicated call writes nothing to stderr" \
                        || bad "stderr on the dedup path" "$(cat "$TMP/err.log")"

# --- 18. permission carries a sound, done does not --------------------------------
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify permission s2 /w/repo '%1'
[ "$(cat "$BANNER")" = "$(osc9 '✋ repo needs permission')" ] && grep -q 'Ping.aiff' "$TMP/afplay.log" \
  && ok "a permission prompt notifies with a sound" \
  || bad "no sound on permission" "banner=[$(cat -v "$BANNER")] afplay=[$(cat "$TMP/afplay.log")]"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s3 /w/repo '%1'
sleep 0.3   # the sound would be detached; give it the time a permission's gets
[ -s "$BANNER" ] && [ ! -s "$TMP/afplay.log" ] \
  && ok "a finished turn is silent" || bad "a finished turn should not make a sound"

# --- 18b. a permission prompt does not swallow the finish that follows it ---------
#
# THE BUG THIS REPLACED: one marker per session meant `permission` consumed it and
# the `done` that followed was suppressed, so you were told it had stopped to ask
# you something and never told it had finished. Approving a permission prompt fires
# no UserPromptSubmit, so nothing cleared the marker in between -- the two really
# did collide, in the ordinary case rather than a corner one.
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify permission s11 /w/repo '%1'
[ -s "$BANNER" ] || bad "the permission prompt did not notify at all"
run_notify done s11 /w/repo '%1'
[ -s "$BANNER" ] \
  && ok "a done after a permission still notifies -- the markers are per state" \
  || bad "the permission marker suppressed the finish"

# --- 18c. ...but the same state twice is still one notification -------------------
run_notify done s11 /w/repo '%1'
[ ! -s "$BANNER" ] \
  && ok "and a second done for the same session is still deduplicated" \
  || bad "per-state markers lost the dedup within a state"

# --- 19. a state that is not ours is a no-op --------------------------------------
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify running s4 /w/repo '%1'
[ ! -s "$BANNER" ] && [ ! -e "$TMP/home/.claude/status/markers/notify-s4" ] \
  && ok "an unrecognised state notifies nothing and writes no marker" \
  || bad "a non-done/permission state was not a no-op"

# --- 20. GATE ORDER: an off-screen pane never costs the lsappinfo round trip ------
# The cheap gate has to be able to answer alone. If lsappinfo runs anyway, the
# expensive check is on every notification rather than on the rare one.
printf '0 0 0\n' > "$TMP/visible"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s5 /w/repo '%1'
[ -s "$BANNER" ] && [ ! -s "$TMP/lsappinfo.log" ] \
  && ok "an off-screen pane notifies without ever asking which app is frontmost" \
  || bad "gate order wrong: lsappinfo=[$(cat "$TMP/lsappinfo.log")]"

# --- 21. on screen AND frontmost: suppressed --------------------------------------
printf '1 1 1\n' > "$TMP/visible"
printf 'com.googlecode.iterm2\n' > "$TMP/frontmost"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s6 /w/repo '%1'
[ ! -s "$BANNER" ] && [ -s "$TMP/lsappinfo.log" ] \
  && ok "a visible pane in a frontmost terminal is not notified about" \
  || bad "a pane the user is looking at still notified"

# --- 22. on screen but the terminal is behind something else: notified ------------
printf 'com.google.Chrome\n' > "$TMP/frontmost"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s7 /w/repo '%1'
[ -s "$BANNER" ] && ok "a visible pane behind another app is still notified about" \
                || bad "a backgrounded terminal suppressed the notification"

# --- 23. an attached-client count of zero is not "visible" ------------------------
# session_attached is a COUNT. A detached session's pane is pane_active and
# window_active and nobody is looking at it at all.
printf '1 1 0\n' > "$TMP/visible"
printf 'com.googlecode.iterm2\n' > "$TMP/frontmost"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s8 /w/repo '%1'
[ -s "$BANNER" ] && ok "a detached session's pane counts as not on screen" \
                || bad "session_attached=0 was treated as visible"

# --- 24. nothing in a repo name can end the OSC 9 early --------------------------
# The repo name is a directory name. A BEL or an ESC in it would close the sequence
# and hand the rest to iTerm2 as an escape of its own -- `ESC ] 1337 ;` is iTerm2's
# file-transfer family. Everything that is not printable becomes `?`, so the only
# ESC is the opening one and the only BEL is the closing one.
printf '0 0 0\n' > "$TMP/visible"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s9 $'/w/ev\ail\e]1337;x'
[ "$(cat "$BANNER")" = "$(osc9 '✅ ev?il?]1337;x finished')" ] \
  && ok "a BEL or ESC in the repo name is replaced, so it cannot end the sequence" \
  || bad "a control character in the repo name reached the tty" "$(cat -v "$BANNER")"

# ...and a C1 string terminator, U+009C, which iTerm2 also reads as the end.
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s12 $'/w/c1\u009cst'
[ "$(cat "$BANNER")" = "$(osc9 '✅ c1?st finished')" ] \
  && ok "a C1 string terminator in the repo name is replaced too" \
  || bad "a C1 control in the repo name reached the tty" "$(cat -v "$BANNER")"

# A quote and a backslash are only text in OSC 9, and must arrive as themselves --
# the AppleScript escaping this replaced would now show up as stray backslashes.
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s10 '/w/we"ird\x'
[ "$(cat "$BANNER")" = "$(osc9 '✅ we"ird\x finished')" ] \
  && ok "a quote and a backslash in the repo name arrive unescaped" \
  || bad "the repo name was altered" "$(cat -v "$BANNER")"

# --- 24a. one banner, on the client used last -------------------------------------
# Every attached client is the same iTerm2; writing to each would stack a banner
# per window. The later activity wins.
printf '100 %s\n200 %s\n' "$BANNER" "$BANNER2" > "$TMP/clients"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s13 /w/repo
[ -s "$BANNER2" ] && [ ! -s "$BANNER" ] \
  && ok "with two clients, only the most recently active one gets the banner" \
  || bad "the banner went to the wrong client, or to both" "tty1=[$(cat -v "$BANNER")] tty2=[$(cat -v "$BANNER2")]"
printf '100 %s\n' "$BANNER" > "$TMP/clients"

# No client attached: no iTerm2 to post it. Nothing is written and nothing fails.
: > "$TMP/clients"
rm -f "$TMP/home/.claude/status/markers"/notify-*
run_notify done s14 /w/repo
[ ! -s "$BANNER" ] && [ ! -s "$TMP/err.log" ] \
  && ok "with no client attached, nothing is written and nothing is said" \
  || bad "no client, yet something happened" "tty1=[$(cat -v "$BANNER")] err=[$(cat "$TMP/err.log")]"
printf '100 %s\n' "$BANNER" > "$TMP/clients"

# --- 24b. the frontmost helper's THREE exit codes ---------------------------------
#
# Two callers read this and they degrade in OPPOSITE directions -- the notifier
# notifies when it cannot tell, the fleet updater declines to mark "viewed" when it
# cannot tell. A boolean would force one of them to be wrong, so "could not tell"
# has to be its own answer and has to be reachable.
FG="$H/fleet/claude-is-foreground.sh"
fg_says() { printf '%s\n' "$1" > "$TMP/frontmost"; HOME="$TMP/home" "$BASH5" "$FG" >/dev/null 2>&1; printf '%s' "$?"; }

[ "$(fg_says com.googlecode.iterm2)" = 0 ] \
  && ok "a known terminal in front exits 0" || bad "iterm2 front did not exit 0"
[ "$(fg_says com.google.Chrome)" = 1 ] \
  && ok "another app in front exits 1" || bad "chrome front did not exit 1"
[ "$(fg_says '')" = 2 ] \
  && ok "an unreadable bundle id exits 2 -- could not tell, distinct from not-ours" \
  || bad "an empty bundle id did not exit 2"
[ "$(fg_says 'not-a-bundle-id')" = 2 ] \
  && ok "an answer with no dot in it is 'could not tell', not 'not ours'" \
  || bad "a malformed bundle id did not exit 2"

printf 'com.apple.Terminal\n' > "$TMP/frontmost"
out=$(HOME="$TMP/home" "$BASH5" "$FG" 2>/dev/null)
[ "$out" = "com.apple.Terminal" ] \
  && ok "it prints which app is in front, for a caller that wants to say" \
  || bad "unexpected stdout [$out]"

# THE OVERRIDE IS THE POINT: tmux can be attached from any terminal, and the default
# list cannot know which. Without this a user on an unlisted terminal is notified
# while looking straight at the pane, forever, with no way to say otherwise.
printf 'org.some.OtherTerm\n' > "$TMP/frontmost"
CLAUDE_NOTIFY_TERMINALS='org.some.OtherTerm' HOME="$TMP/home" "$BASH5" "$FG" >/dev/null 2>&1 \
  && ok "CLAUDE_NOTIFY_TERMINALS adds a terminal the default list does not carry" \
  || bad "the override did not take"
printf 'com.googlecode.iterm2\n' > "$TMP/frontmost"

printf '\n\033[1mC. the tab label, on a live tmux server\033[0m\n'

# The real tmux from here: a rename is the claim, and a stub that records a rename
# proves only that the script called rename-window.
LH="$TMP/live"; mkdir -p "$LH/hooks"
cp -R "$REPO"/claude/hooks/. "$LH/hooks/"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux-live}" "$LH/hooks/lib/claude-lib.sh"
cat > "$TMP/bin/tmux-live" <<EOF
#!/opt/homebrew/bin/bash
exec $TM -L $SOCK "\$@"
EOF
chmod +x "$TMP/bin/tmux-live"

SID=11111111-2222-3333-4444-555555555555
PROJ="$TMP/home/.claude/projects/-w-repo"
mkdir -p "$PROJ"
mk_transcript() { printf '{"type":"user","message":{"content":%s}}\n' "$1" > "$PROJ/$SID.jsonl"; }

"$TM" -L "$SOCK" -f /dev/null new-session -d -s p5 -n myrepo -x 200 -y 50
PANE=$("$TM" -L "$SOCK" list-panes -t p5 -F '#{pane_id}' | head -1)
wname() { "$TM" -L "$SOCK" display -p -t "$PANE" '#{window_name}'; }
run_label() { HOME="$TMP/home" TMUX_PANE="$PANE" "$BASH5" "$LH/hooks/fleet/claude-tab-label.sh" "$SID" /w/repo; }
clear_marker() { rm -f "$TMP/home/.claude/status/markers/label-$SID"; }

# --- 25. the window is renamed to "<alias>: <topic>" ------------------------------
mk_transcript '"wire up the notifier"'
clear_marker; run_label
[ "$(wname)" = "myrepo: wire up the notifier" ] \
  && ok "the window is renamed to alias plus the first user message" || bad "name is [$(wname)]"

# --- 26. the marker is written only after the rename landed -----------------------
[ -e "$TMP/home/.claude/status/markers/label-$SID" ] \
  && ok "a successful rename writes the marker" || bad "no marker after a successful rename"

# --- 27. running again does not accumulate ----------------------------------------
# The alias is taken from the window's own name up to the first colon, so a second
# pass must yield the same string rather than "myrepo: wire up...: wire up...".
clear_marker; run_label
[ "$(wname)" = "myrepo: wire up the notifier" ] \
  && ok "a second pass is idempotent rather than accumulating" || bad "name is [$(wname)]"

# --- 28. the launcher's ~2 disambiguation survives ---------------------------------
# Deriving the alias from the cwd instead would collapse two windows on the same
# repo back to one string, which is the whole thing the suffix prevents.
"$TM" -L "$SOCK" rename-window -t "$PANE" -- 'myrepo~2'
clear_marker; run_label
[ "$(wname)" = "myrepo~2: wire up the notifier" ] \
  && ok "a ~2 suffix from the launcher is preserved in the alias" || bad "name is [$(wname)]"

# --- 29. a long topic is truncated ------------------------------------------------
"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
mk_transcript '"'"$(printf 'x%.0s' $(seq 1 100))"'"'
clear_marker; run_label
got=$(wname)
[ "$got" = "myrepo: $(printf 'x%.0s' $(seq 1 24))" ] \
  && ok "a 100-character first message is cut to the topic budget" || bad "name is [$got]"

# --- 30. array content, not just a string -----------------------------------------
"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
mk_transcript '[{"type":"text","text":"from an array"}]'
clear_marker; run_label
[ "$(wname)" = "myrepo: from an array" ] \
  && ok "content that is an array of text blocks is read too" || bad "name is [$(wname)]"

# --- 31. the <...> strip ----------------------------------------------------------
# Every real first message here arrives wrapped in system-reminder tags.
"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
mk_transcript '"<system-reminder>noise</system-reminder> real text"'
clear_marker; run_label
[ "$(wname)" = "myrepo: noise real text" ] \
  && ok "tags are stripped and the whitespace collapsed" || bad "name is [$(wname)]"

# --- 31b. a topic cannot inject tmux format sequences -----------------------------
#
# `rename-window` FORMAT-EXPANDS its argument -- measured, not assumed: renaming to
# `#{session_name}` stores the session's name. And tmux.conf draws the stored name
# through `#W`, where `#[fg=red]` is applied as STYLE. The topic is the first thing
# typed into a session, so both are reachable from a prompt.
#
# Asserted on the STORED name, which is what `#{window_name}` returns and what `#W`
# later interpolates. `p5` is this rig's session name, so an unescaped
# `#{session_name}` shows up as literally that.
"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
mk_transcript '"x #{session_name} y"'
clear_marker; run_label
got=$(wname)
case "$got" in
    *p5*) bad "a #{...} in the topic was expanded into the window name" "$got" ;;
    *'#{session_name}'*) ok "a #{...} in the topic is escaped, not expanded" ;;
    *) bad "unexpected name for a #{...} topic" "$got" ;;
esac

"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
mk_transcript '"x #[fg=red]y"'
clear_marker; run_label
got=$(wname)
case "$got" in
    *'##[fg=red]'*) ok "a #[...] style sequence in the topic is escaped" ;;
    *) bad "a #[...] in the topic was not escaped" "$got" ;;
esac

# --- 31c. THERE IS NO CHECK ON THE ESCAPE/TRUNCATE ORDER, AND HERE IS WHY ---------
#
# One was written, on the theory that escaping before the cut could split a `##`
# pair and leave a trailing bare `#`. It could not be made to fail, and chasing it
# turned up the reason: **`rename-window` consumes one level of escaping**, so
# `...a##` and `...a#` are STORED AS THE SAME NAME. The two orders are
# indistinguishable in the only place a check can look.
#
# It is also not the hazard it was written up as. The topic is the LAST thing in the
# name, so a trailing bare `#` has nothing after it to escape. The real reason for
# the order is duller: escaping last means the 24-character budget counts characters
# the USER typed rather than characters tmux needs, so a topic with a hash in it is
# not silently shortened. The comment in claude-tab-label.sh says that now, instead
# of claiming a safety property it does not have.
#
# The escaping ITSELF is load-bearing and is checked above -- 31b fails loudly
# without it.

# --- 32. a slash-command session is left alone ------------------------------------
"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
mk_transcript '"Caveat: The messages below were generated by a slash command"'
clear_marker; run_label
[ "$(wname)" = "myrepo" ] && ok "a local-command session does not get a tab label" \
                          || bad "name is [$(wname)]"

# --- 33. NO TRANSCRIPT YET: no rename, and NO MARKER ------------------------------
# This is the retry claim, and it is the one that matters. UserPromptSubmit can fire
# before Claude Code has flushed the message; a marker written up front would make
# the first attempt the only attempt and leave the window unlabelled for the session.
"$TM" -L "$SOCK" rename-window -t "$PANE" -- myrepo
rm -f "$PROJ/$SID.jsonl"
clear_marker; run_label
[ "$(wname)" = "myrepo" ] && [ ! -e "$TMP/home/.claude/status/markers/label-$SID" ] \
  && ok "no transcript leaves the name alone AND writes no marker, so it retries" \
  || bad "name=[$(wname)] marker=[$([ -e "$TMP/home/.claude/status/markers/label-$SID" ] && echo yes || echo no)]"

# --- 34. THERE IS NO automatic-rename CHECK, AND THAT IS DELIBERATE ---------------
# One was written -- "the label survives the next redraw" -- and it could not be
# made to fail: tmux's own rename-window sets automatic-rename off for the window it
# renames, so the assertion held with the script's `set -w` line deleted. The line
# was dead and is gone; see the note in claude-tab-label.sh. A check that cannot
# fail is worse than none, so this is a comment rather than a green tick.

# --- 34. a name beginning with a dash is not read as options ----------------------
# `--` only earns its place when the WHOLE argument starts with a dash, and the
# argument is "<alias>: <topic>" -- so a dash in the topic proves nothing, and the
# first version of this check (topic "--force the thing") passed with the guard
# removed. The alias is the window's own name, and `bind ,` lets the user set that
# to anything, so a window named "-w" is the case that reaches rename-window as an
# option. Caught by mutation.
"$TM" -L "$SOCK" rename-window -t "$PANE" -- '-dashy'
mk_transcript '"the topic"'
clear_marker; run_label
[ "$(wname)" = "-dashy: the topic" ] \
  && ok "a window name starting with a dash still reaches rename-window as a name" \
  || bad "name is [$(wname)]"

printf '\n\033[1mC2. the fleet updater retracts what the notifier wrote\033[0m\n'

# ONE CONTRACT ACROSS TWO SCRIPTS, WHICH IS EXACTLY WHERE A RENAME GOES WRONG.
# claude-notify.sh writes markers/notify-<sid>-<state>; claude-fleet-update.sh finds
# and removes them when you look at the pane. Phase 5 split those markers per state
# and the fleet updater was still testing the old bare notify-<sid> -- so it found
# nothing, forever, and silently stopped retracting. Nothing caught that, because
# the fleet updater's marker logic had no coverage at all.
FU="$H/fleet/claude-fleet-update.sh"
FM="$TMP/home/.claude/status"

# A tmux stub that says: one client attached, one pane, active, and its screen is
# quiet. %7 is the pane; the state file below names it.
cat > "$TMP/bin/tmux" <<EOF
#!/opt/homebrew/bin/bash
case "\$*" in
  *list-clients*)      printf 'ttys000\n' ;;
  *pane_active*window_active*) printf '11 %%7\n' ;;
  *capture-pane*)      printf 'quiet\n' ;;
  *list-panes*)        printf '%%7\tclaude\tmyrepo\t/w/repo\t\n' ;;
esac
EOF
chmod +x "$TMP/bin/tmux"

FSID=fleet-sid-1
fleet_run() {
    rm -f "$FM"/.next-update "$FM"/.rendered
    rm -rf "$FM/locks/fleet"
    printf 'done|%s|%%7|/w/repo\n' "$(date +%s)" > "$FM/$FSID"
    : > "$FM/markers/notify-$FSID-done"
    rm -f "$FM/markers/viewed-$FSID"
    printf '%s\n' "$1" > "$TMP/frontmost"
    HOME="$TMP/home" "$BASH5" "$FU" --refresh >/dev/null 2>&1
}

# --- 40b. looking at it, in a real terminal: retract and mark viewed --------------
fleet_run com.googlecode.iterm2
if [ ! -e "$FM/markers/notify-$FSID-done" ] && [ -e "$FM/markers/viewed-$FSID" ]; then
    ok "looking at a finished pane retracts the per-state marker and marks it viewed"
else
    bad "retraction failed" "notify=$([ -e "$FM/markers/notify-$FSID-done" ] && echo left || echo gone) viewed=$([ -e "$FM/markers/viewed-$FSID" ] && echo yes || echo no)"
fi

# --- 40c. terminal behind something else: leave the ✅ standing -------------------
# The frontmost half of the handoff's "viewed" rule. It was never applied before
# Phase 5, because claude-is-foreground.sh did not exist and the guard read
# `[ ! -x "$fg" ] || ...` -- so a focused pane counted as viewed with the whole
# terminal behind a browser.
fleet_run com.google.Chrome
if [ -e "$FM/markers/notify-$FSID-done" ] && [ ! -e "$FM/markers/viewed-$FSID" ]; then
    ok "a focused pane in a backgrounded terminal is NOT counted as viewed"
else
    bad "viewed was marked with the terminal behind another app"
fi

# --- 40d. could not tell: also leave it standing ----------------------------------
fleet_run ''
[ ! -e "$FM/markers/viewed-$FSID" ] \
  && ok "and a frontmost check that cannot tell leaves the tick standing" \
  || bad "an unreadable frontmost answer was treated as looking at it"

# --- 40e. the marker test carries its own weight ----------------------------------
#
# Every case above is state `done` with no viewed marker, so the FIRST half of the
# retraction condition is already true and the notify-marker test is never reached.
# A `permission` state is the case where only the marker can trigger it -- and it is
# therefore the only case that notices if the marker's SHAPE is wrong. Without this,
# reverting the glob to the bare notify-<sid> passed every check above.
rm -f "$FM/markers/notify-$FSID"* "$FM/markers/viewed-$FSID"
printf 'permission|%s|%%7|/w/repo\n' "$(date +%s)" > "$FM/$FSID"
: > "$FM/markers/notify-$FSID-permission"
printf 'com.googlecode.iterm2\n' > "$TMP/frontmost"
rm -f "$FM"/.next-update "$FM"/.rendered; rm -rf "$FM/locks/fleet"
HOME="$TMP/home" "$BASH5" "$FU" --refresh >/dev/null 2>&1
[ ! -e "$FM/markers/notify-$FSID-permission" ] \
  && ok "a standing permission marker is retracted by looking, on the marker test alone" \
  || bad "the notify-marker test did not match what the notifier writes"

# --- 40f. NO HELPER MEANS DO NOT GUESS --------------------------------------------
#
# This pins the Phase 5 correction itself. For Phases 1-4 the guard read
# `[ ! -x "$fg" ] || "$fg"` and claude-is-foreground.sh did not exist, so a missing
# helper meant "assume they are looking" -- the frontmost half of the rule was
# silently never applied. The guard now requires the helper, and with it gone
# nothing is marked viewed.
rm -f "$FM/markers/notify-$FSID"* "$FM/markers/viewed-$FSID"
printf 'done|%s|%%7|/w/repo\n' "$(date +%s)" > "$FM/$FSID"
: > "$FM/markers/notify-$FSID-done"
chmod -x "$FG"
rm -f "$FM"/.next-update "$FM"/.rendered; rm -rf "$FM/locks/fleet"
HOME="$TMP/home" "$BASH5" "$FU" --refresh >/dev/null 2>&1
chmod +x "$FG"
[ ! -e "$FM/markers/viewed-$FSID" ] \
  && ok "with no frontmost helper at all, nothing is assumed to have been viewed" \
  || bad "a missing helper was treated as 'they are looking at it'"

rm -f "$FM/$FSID" "$FM/markers/notify-$FSID"* "$FM/markers/viewed-$FSID"

printf '\n\033[1mD. the seam in claude-status.sh\033[0m\n'

# claude-status.sh is what reaches both new scripts. Replace each with a recorder and
# drive the hook exactly as Claude Code does -- payload on stdin.
SH="$TMP/seam"; mkdir -p "$SH/hooks"
cp -R "$REPO"/claude/hooks/. "$SH/hooks/"
cat > "$SH/hooks/fleet/claude-notify.sh" <<EOF
#!/opt/homebrew/bin/bash
printf '%s\n' "\$*" >> "$TMP/seam-notify.log"
EOF
cat > "$SH/hooks/fleet/claude-tab-label.sh" <<EOF
#!/opt/homebrew/bin/bash
printf '%s\n' "\$*" >> "$TMP/seam-label.log"
EOF
chmod +x "$SH/hooks/fleet/claude-notify.sh" "$SH/hooks/fleet/claude-tab-label.sh"

SEAM_SID=seam-1
seam() {
    : > "$TMP/seam-notify.log"; : > "$TMP/seam-label.log"
    printf '{"session_id":"%s","cwd":"/w/repo"}' "$SEAM_SID" | \
        HOME="$TMP/home" TMUX_PANE='%1' "$BASH5" "$SH/hooks/fleet/claude-status.sh" "$1"
}

rm -f "$TMP/home/.claude/status/markers"/label-* "$TMP/home/.claude/status/markers"/notify-*

# --- 36. running reaches the labeller ---------------------------------------------
seam running
grep -q "$SEAM_SID /w/repo" "$TMP/seam-label.log" \
  && ok "UserPromptSubmit reaches the tab labeller with the session id and cwd" \
  || bad "the labeller was not called on running"

# --- 37. ...and not once the marker exists ----------------------------------------
: > "$TMP/home/.claude/status/markers/label-$SEAM_SID"
seam running
[ ! -s "$TMP/seam-label.log" ] \
  && ok "a session that is already labelled does not spawn the labeller again" \
  || bad "the labeller ran despite the marker"

# --- 38. done reaches the notifier ------------------------------------------------
seam done
grep -q "done $SEAM_SID /w/repo" "$TMP/seam-notify.log" \
  && ok "Stop reaches the notifier with state, session id and cwd" \
  || bad "the notifier was not called on done"

# --- 39. running does NOT reach the notifier --------------------------------------
seam running
[ ! -s "$TMP/seam-notify.log" ] && ok "a turn starting notifies nothing" \
                                || bad "the notifier ran on running"

# --- 39b. new work sweeps EVERY per-state notify marker ---------------------------
#
# This is what makes the second finish notify. The notifier's markers are
# notify-<sid>-done and notify-<sid>-permission; claude-status.sh clears them when
# work resumes. Miss one and that session is notified once and then never again --
# silently, and only for the state that was missed, which is the shape of bug that
# gets blamed on macOS notification settings.
#
# The bare notify-<sid> is swept too: an older build wrote exactly that name, and a
# marker left behind by a previous version would suppress a notification forever.
M="$TMP/home/.claude/status/markers"
: > "$M/notify-$SEAM_SID"; : > "$M/notify-$SEAM_SID-done"; : > "$M/notify-$SEAM_SID-permission"
: > "$M/viewed-$SEAM_SID"
seam running
left=""
for f in "$M/notify-$SEAM_SID" "$M/notify-$SEAM_SID-done" "$M/notify-$SEAM_SID-permission" "$M/viewed-$SEAM_SID"; do
    [ -e "$f" ] && left="$left ${f##*/}"
done
[ -z "$left" ] && ok "work resuming sweeps every notify marker and the viewed marker" \
               || bad "markers survived a running state:$left"

# --- 40. SessionStart does not reach the labeller ---------------------------------
# There is no first user message yet at SessionStart; a call there can only fail and
# would do so on every single session.
rm -f "$TMP/home/.claude/status/markers"/label-*
seam idle
[ ! -s "$TMP/seam-label.log" ] && ok "SessionStart does not reach the labeller" \
                              || bad "the labeller ran on idle"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
