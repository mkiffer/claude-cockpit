#!/opt/homebrew/bin/bash
# Make yabai's scripting addition injectable into the Dock on macOS 15 (README
# decision 19). Run as root, then `sudo yabai --load-sa`:
#     sudo ~/projects/claude-cockpit/yabai/patch-sa-abi.sh && sudo yabai --load-sa
#
# WHY: the osax loader's arm64e slice is built with pointer-auth ABI v1 (caps 0x81)
# and Dock.app is ABI v0 (caps 0x80). The kernel refuses v1 code into a v0 process,
# which is the "could not spawn remote thread: (os/kern) protection failure" in
# /tmp/yabai_mk.err.log. The code is the same under both ABIs, so rewriting the
# header byte to 0x80 and re-signing is enough. Source, with the diagnosis:
#     https://github.com/asmvik/yabai/issues/2686  (Razboy20, 2025-12-20)
#
# `yabai --load-sa` reinstalls the osax when yabai's version changes, so EVERY
# `brew upgrade yabai` undoes this -- re-run it alongside MANUAL-TEST Round 6a
# step 5. Idempotent: an already-patched loader has no 0x81 slice and is left alone.
# Undo: `sudo rm -rf /Library/ScriptingAdditions/yabai.osax && sudo yabai --load-sa`.
set -euo pipefail

loader=/Library/ScriptingAdditions/yabai.osax/Contents/MacOS/loader
[[ -f $loader ]] || { echo "no loader at $loader -- run 'sudo yabai --load-sa' first" >&2; exit 1; }
(( EUID == 0 )) || { echo "run as root (sudo)" >&2; exit 1; }

# Index and file offset of the fat slice whose capabilities are 0x81.
read -r index offset < <(otool -f "$loader" | awk '
    /^architecture/        { i = $2; f = 0 }
    /capabilities 0x81/    { f = 1 }
    f && /offset/          { print i, $2; exit }') || true

if [[ -z ${offset:-} ]]; then
    echo "already patched: no slice of $loader has caps 0x81"
    exit 0
fi

# Fat header is 8 bytes, each fat_arch 20; cpusubtype's top byte is at +4 of the
# big-endian field. In the slice's own Mach-O header, cpusubtype is little-endian at
# +8, so its top byte is at +11.
printf '\x80' | dd of="$loader" bs=1 seek=$(( 8 + index * 20 + 4 )) count=1 conv=notrunc 2>/dev/null
printf '\x80' | dd of="$loader" bs=1 seek=$(( offset + 11 )) count=1 conv=notrunc 2>/dev/null
codesign -f -s - "$loader"

otool -f "$loader" | grep -q 'capabilities 0x81' && { echo "patch did not land" >&2; exit 1; }
echo "patched slice $index of $loader to caps 0x80 and re-signed"
