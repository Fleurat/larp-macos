#!/bin/bash
# Guided setup of larp-macos on a Mac: Play.app runs it (Set up, with --yes), or run it in Terminal.
# Run it again any time: it keeps what is already set up and asks only about what is missing. What it
# chooses is written to config/macos.ini (game_dir, console, crossover_app).
#
#   engine/macos/setup.sh [--game <folder>] [--console s|x] [--build] [--yes]
#     --game <folder>    the folder that holds game_scarlett_master.exe (the game at version 1.0.2.1)
#     --build            rebuild all programs from source (engine/larp/ + engine/macos/patches/), not only
#                        missing ones
#     --console s|x      the console the game sees: Series S (the default) or Series X (more demanding)
#     --yes              no questions: take each default (for scripts)
#
# It never writes to the game's folder.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
macos=engine/macos; ini=config/macos.ini
. "$macos/src/require.sh"
game=""; build=0; yes=0; console=""
while [ $# -gt 0 ]; do
  case "$1" in
    --game) game="${2:-}"; shift ;;
    --build) build=1 ;;
    --yes|-y) yes=1 ;;
    --console) console="${2:-}"; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "setup: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done
[ -t 0 ] || yes=1

if [ -t 1 ]; then B=$'\033[1m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; D=$'\033[2m'; N=$'\033[0m'; else B=; G=; Y=; R=; D=; N=; fi
step=0; steps=6
title() { step=$((step + 1)); printf '\n%s[%d/%d] %s%s\n' "$B" "$step" "$steps" "$1" "$N"; }
ok()    { printf '  %s✓%s %s\n' "$G" "$N" "$*"; }
note()  { printf '  %s!%s %s\n' "$Y" "$N" "$*"; }
info()  { printf '  %s%s%s\n' "$D" "$*" "$N"; }
stop()  { printf '\n  %s✗ %s%s\n\n' "$R" "$*" "$N" >&2; exit 1; }
# ask "question" y|n: true for yes; without a terminal or with --yes, the default
ask() {
  local q="$1" def="$2" a hint="[Y/n]"; [ "$def" = n ] && hint="[y/N]"
  if [ $yes = 1 ]; then [ "$def" = y ]; return; fi
  read -r -p "  $q $hint " a || a=""
  case "$a" in [Yy]*) return 0 ;; [Nn]*) return 1 ;; *) [ "$def" = y ] ;; esac
}
# read a path, with drag-and-drop's quotes, escapes and trailing slash taken off
ask_path() {
  local p; read -r -p "  $1 " p || p=""
  p="${p%"${p##*[![:space:]]}"}"; p="${p%/}"; p="${p#\'}"; p="${p%\'}"; p="${p#\"}"; p="${p%\"}"; p="${p//\\ / }"
  printf '%s' "$p"
}
# config/macos.ini: ini_get <key> prints its value (a line "key = value" not commented out); ini_set <key>
# <value> writes that line in place of the key's own (or adds it), keeping every other line as it is.
ini_get() {
  [ -f "$ini" ] || return 0
  K="$1" awk 'BEGIN { k = ENVIRON["K"] }
    { raw = $0; sub(/\r$/, "", raw); t = raw; sub(/[[:space:]];.*$/, "", t); sub(/^[[:space:]]+/, "", t)
      if (t ~ /^[;#]/ || index(t, "=") == 0) next
      key = substr(t, 1, index(t, "=") - 1); sub(/[[:space:]]+$/, "", key)
      if (key != k) next
      if (k == "game_dir" || k == "crossover_app") t = raw   # a path, to the end of the line
      v = substr(t, index(t, "=") + 1); sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v); print v; exit }' "$ini"
}
ini_set() {
  mkdir -p config; [ -f "$ini" ] || : > "$ini"
  local tmp; tmp="$(mktemp "$ini.XXXXXX")"
  K="$1" V="$2" awk 'BEGIN { k = ENVIRON["K"]; v = ENVIRON["V"] }
    function line() { return v == "" ? k " =" : k " = " v }
    !done && $0 ~ "^[[:space:]]*" k "[[:space:]]*=" { print line(); done = 1; next }
    { print } END { if (!done) print line() }' "$ini" > "$tmp" && mv "$tmp" "$ini"
}
# LARP_SKIP_CHECKS in config/macos.ini, as run.sh reads it (the environment's wins): each failed check is then a
# warning and setup goes on (untested).
if [ -z "${LARP_SKIP_CHECKS+set}" ]; then skip="$(ini_get LARP_SKIP_CHECKS)"; [ -n "$skip" ] && export LARP_SKIP_CHECKS="$skip"; fi

printf '%slarp-macos setup%s\n' "$B" "$N"
info "GTA VI's Xbox Series files on this Mac: your game files + larp (engine/larp/) + the macOS layer (engine/macos/)."
info "Nothing is written to the game's folder. Each step can be run again; finished ones are kept."
info "Your choices go to config/macos.ini; saves, caches and logs to user/."

if pgrep -f 'larp-mac\.exe run' >/dev/null; then stop "the game is running: quit it first (the bottle cannot be set up while it runs)"; fi

# ---- 1. This Mac ------------------------------------------------------------------------------------------
title "This Mac"
chip="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo '?')"
ram=$(( $(sysctl -n hw.memsize) / 1073741824 ))
os="$(sw_vers -productVersion)"
info "$chip, ${ram} GB memory, macOS $os"
if LARP_SKIP_CHECKS=0 larp_require >/dev/null 2>&1; then ok "chip and macOS supported"
else
  larp_require 2>&1 | sed 's/^/  /' || true
  [ "${LARP_SKIP_CHECKS:-0}" = 1 ] || stop "this Mac is not supported (Apple M3 or newer and macOS 27 or newer are needed)"
  note "not supported: going on as LARP_SKIP_CHECKS=1 asks (untested)"
fi
if ! arch -x86_64 /usr/bin/true 2>/dev/null; then
  note "Rosetta 2 (it runs the game's Intel code) is not installed"
  if ask "Install Rosetta 2 now?" y; then softwareupdate --install-rosetta --agree-to-license; else stop "Rosetta 2 is needed"; fi
fi
ok "Rosetta 2"
# python3 for the first launch (the Rosetta store list) and the game's icon: Homebrew's, or Apple's once its
# Command Line Tools are installed (without them /usr/bin/python3 only opens an install dialog).
py="$(command -v python3 2>/dev/null || true)"
if [ -z "$py" ] || { [ "$py" = /usr/bin/python3 ] && ! xcode-select -p >/dev/null 2>&1; } || ! python3 -I -c "" >/dev/null 2>&1; then
  note "python3 is missing: the first launch needs it (Apple's Command Line Tools have it)"
  if ask "Open Apple's installer for the Command Line Tools now?" y; then
    xcode-select --install >/dev/null 2>&1 || true
    stop "finish Apple's installer, then run setup again"
  fi
  stop "python3 is needed: xcode-select --install"
fi
ok "python3 ($py)"
if [ "$ram" -lt 24 ]; then note "${ram} GB is below the 24 GB this was tested with: expect heavy swapping and stutter"
elif [ "$ram" -lt 48 ]; then ok "${ram} GB memory (fine for the Series S profile; the Series X profile wants 48 GB)"
else ok "${ram} GB memory (enough for the Series X profile too)"; fi
info "the GPU-side memory budget follows it at each launch (30%: $(( ram * 1024 * 3 / 10 )) MB)"

# ---- 2. CrossOver -----------------------------------------------------------------------------------------
title "CrossOver"
CX_APP="${CX_APP:-}"
if [ -z "$CX_APP" ]; then CX_APP="$(ini_get crossover_app)"; fi
if [ -z "$CX_APP" ]; then
  for app in "/Applications/CrossOver Preview.app" "$HOME/Applications/CrossOver Preview.app" /Applications/CrossOver*.app "$HOME"/Applications/CrossOver*.app; do
    [ -d "$app" ] || continue
    if larp_require_crossover "$app" >/dev/null 2>&1; then CX_APP="$app"; break; fi
    info "$(basename "$app"): $(larp_require_crossover "$app" 2>&1 | grep -m1 'not supported' | sed 's/^not supported: //' || true)"
  done
fi
if [ -z "$CX_APP" ]; then
  stop "no supported CrossOver found. Needed: CrossOver Preview $LARP_MIN_CROSSOVER or newer (with D3DMetal 4), from codeweavers.com; then run setup again"
fi
larp_require_crossover "$CX_APP" > /tmp/larp-setup-cx.$$ 2>&1 || { sed 's/^/  /' /tmp/larp-setup-cx.$$; rm -f /tmp/larp-setup-cx.$$; stop "CrossOver at $CX_APP is not supported"; }
sed 's/^/  /' /tmp/larp-setup-cx.$$; rm -f /tmp/larp-setup-cx.$$
ok "using $CX_APP"
if [ "$CX_APP" != "/Applications/CrossOver Preview.app" ]; then ini_set crossover_app "$CX_APP"; else ini_set crossover_app ""; fi
cx="$CX_APP/Contents/SharedSupport/CrossOver"

# ---- 3. The game folder -----------------------------------------------------------------------------------
title "The game's folder"
if [ -z "$game" ]; then game="$(ini_get game_dir)"; fi
# A folder is taken when it holds game_scarlett_master.exe and its MicrosoftGame.Config says version
# 1.0.2.1 (engine/macos/src/require.sh; LARP_SKIP_CHECKS=1 takes another version, untested).
gamemsg=""
game_ok() { [ -f "$game/game_scarlett_master.exe" ] && gamemsg="$(larp_require_game "$game" 2>&1)"; }
if [ -n "$game" ] && game_ok; then
  info "set: $game"
  if [ $yes = 0 ] && ! ask "Keep this folder?" y; then game=""; fi
fi
while [ -z "$game" ] || ! game_ok; do
  if [ -n "$game" ] && [ ! -f "$game/game_scarlett_master.exe" ]; then note "no game_scarlett_master.exe in $game"
  elif [ -n "$game" ]; then printf '%s\n' "$gamemsg" | sed 's/^/  /'; fi
  [ $yes = 1 ] && stop "no supported game folder: give it with --game <folder>"
  info "the Xbox Series files' folder: the one with game_scarlett_master.exe (version $LARP_GAME_VERSION)"
  game="$(ask_path "Drag the folder here (or type its path), then Return:")"
done
ini_set game_dir "$game"
ok "game: $game"
printf '%s\n' "$gamemsg" | sed 's/^/  /'
info "kept read-only: larp runs in a sandbox that cannot write there"

# ---- 4. The console the game sees ------------------------------------------------------------------------
title "The console the game sees"
case "$console" in s|S|series-s) console=series-s ;; x|X|series-x) console=series-x ;; "") ;; *) stop "--console is s or x, not $console" ;; esac
if [ -z "$console" ]; then console="$(ini_get console)"; fi
case "$console" in series-s|series-x|"") ;; *) note "config/macos.ini: console $console is not series-s or series-x"; console="" ;; esac
info "Series S (the default) runs fastest here. Series X raises the game's picture target and its settings,"
info "and is more demanding: more CPU work per frame and more memory (48 GB recommended; this Mac has ${ram} GB)."
[ "$ram" -lt 48 ] && info "On this Mac Series X is not recommended: it would swap and stutter."
if [ $yes = 0 ]; then
  cur="${console:-series-s}"; def=S; [ "$cur" = series-x ] && def=X
  read -r -p "  Series S or Series X? [$( [ $def = S ] && echo 'S/x' || echo 's/X' )] " a || a=""
  case "$a" in [Xx]*) console=series-x ;; [Ss]*) console=series-s ;; *) console="$cur" ;; esac
fi
console="${console:-series-s}"
ini_set console "$console"
if [ "$console" = series-x ]; then ok "Series X (more demanding; engine/macos/run.sh -SeriesS plays one launch as Series S)"
else ok "Series S (engine/macos/run.sh -SeriesX plays one launch as Series X)"; fi

# ---- 5. The CrossOver bottle ------------------------------------------------------------------------------
title "The CrossOver bottle"
CX_BOTTLE="${CX_BOTTLE:-$(ini_get CX_BOTTLE)}"; CX_BOTTLE="${CX_BOTTLE:-CNF Larp}"
bottles="$HOME/Library/Application Support/CrossOver/Bottles"
if [ -d "$bottles/$CX_BOTTLE" ]; then
  ok "bottle \"$CX_BOTTLE\" exists"
else
  info "a bottle is CrossOver's Windows environment; this one holds no game files"
  ask "Create the bottle \"$CX_BOTTLE\" (Windows 10, 64-bit)?" y || stop "the game runs in this bottle"
  "$cx/bin/cxbottle" --bottle "$CX_BOTTLE" --create --template win10_64 --description "larp-macos" >/dev/null
  ok "bottle \"$CX_BOTTLE\" created"
fi
sys32="$bottles/$CX_BOTTLE/drive_c/windows/system32"
for dll in nvngx.dll nvapi64.dll; do
  if [ ! -f "$sys32/$dll" ] && [ -f "$larp_d3dmetal/$dll" ]; then mkdir -p "$sys32" && cp "$larp_d3dmetal/$dll" "$sys32/"; fi
done
ok "DLSS → MetalFX hook in the bottle (D3DMetal's nvngx, nvapi64)"

# ---- 6. The programs --------------------------------------------------------------------------------------
title "The macOS layer's programs"
want_larp=0; want_mask=0; want_shaders=0
if [ $build = 1 ] || [ ! -f $macos/larp-mac.exe ]; then want_larp=1; fi
if [ $build = 1 ] || [ ! -f $macos/maskfix.dll ] || [ ! -f $macos/maskfix-run.exe ]; then want_mask=1; fi
if [ $build = 1 ] || [ ! -d $macos/shader-replace ]; then want_shaders=1; fi
if [ $want_larp = 0 ] && [ $want_mask = 0 ] && [ $want_shaders = 0 ]; then
  ok "prebuilt larp-mac.exe, maskfix and replacement shaders are in place"
  info "engine/macos/setup.sh --build rebuilds them from engine/larp/ and engine/macos/patches/ (needs the build tools)"
else
  tc="$(sed -n 's/^channel *= *"\(.*\)"/\1/p' engine/larp/rust-toolchain.toml | head -n1)"
  formulae=()
  if [ $want_larp = 1 ] || [ $want_mask = 1 ]; then
    for f in mingw-w64 llvm lld; do brew list --versions "$f" >/dev/null 2>&1 || formulae+=("$f"); done
  fi
  if [ $want_larp = 1 ] && ! command -v rustup >/dev/null; then formulae+=(rustup); fi
  if [ ${#formulae[@]} -gt 0 ]; then
    command -v brew >/dev/null || stop "building needs Homebrew (brew.sh), then: brew install ${formulae[*]}"
    note "building needs: ${formulae[*]} (Homebrew)"
    ask "Install them now?" y || stop "build tools missing: brew install ${formulae[*]}"
    brew install "${formulae[@]}"
  fi
  if [ $want_larp = 1 ]; then
    sysroot="$(rustup run "$tc" rustc --print sysroot 2>/dev/null || true)"
    if [ -z "$sysroot" ] || [ ! -d "$sysroot/lib/rustlib/x86_64-pc-windows-gnullvm" ]; then
      note "building needs Rust $tc with its Windows target"
      ask "Install them with rustup now?" y || stop "rustup toolchain install $tc && rustup target add x86_64-pc-windows-gnullvm --toolchain $tc"
      rustup toolchain install "$tc" --profile minimal
      rustup target add x86_64-pc-windows-gnullvm --toolchain "$tc"
    fi
  fi
  if [ $want_mask = 1 ]; then info "building maskfix"; bash $macos/src/build.sh; ok "maskfix built"; fi
  if [ $want_larp = 1 ]; then
    info "building larp-mac.exe: engine/larp/ with engine/macos/patches/ (several minutes)"
    LARP_SRC="$root/engine/larp" zsh $macos/src/build-larp.sh > $macos/build-larp.log 2>&1 || { tail -20 $macos/build-larp.log; stop "larp did not build ($macos/build-larp.log)"; }
    ok "larp-mac.exe built"
  fi
  if [ $want_shaders = 1 ]; then
    info "building the replacement shaders for D3DMetal's view heap"
    LARP_SRC="$root/engine/larp" CX_APP="$CX_APP" CX_BOTTLE="$CX_BOTTLE" zsh $macos/src/build-replacements.sh || stop "the replacement shaders did not build"
    ok "replacement shaders built"
  fi
fi
chmod +x $macos/run.sh $macos/setup.sh $macos/src/status.sh 2>/dev/null || true

# ---- Done -------------------------------------------------------------------------------------------------
printf '\n%sReady.%s Play: open Play.app (or run engine/macos/run.sh).\n' "$B" "$N"
info "the first launch translates and compiles every shader: 15+ minutes at the title screen, once per Mac"
if [ -f "$game/xbs_logo_480.png" ]; then info "the running game shows the game's own icon (made from its xbs_logo_480.png at launch)"; fi
info "in the game: F10 larp's settings menu, F9 its performance panel; full screen (Alt+Enter or the green button) keeps the picture's shape with black bars"
if [ $yes = 0 ] && ask "Start the game now?" n; then exec bash $macos/run.sh; fi
