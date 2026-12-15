#!/bin/bash
# macOS launcher for larp under CrossOver: does what bin/launch.ps1 does (the bottle has no PowerShell).
# Play.app runs it; it runs on its own from Terminal too (after Play.app's setup, or engine/macos/setup.sh). The patches it switches
# on are listed in engine/macos/patches/README.txt. Folders, from the larp-macos folder:
#   config/   macos.ini (this Mac's choices and switches), options.ini and bindings.ini (larp's own)
#   user/     data/ (saves, F10 settings), cache/ (shader and Metal caches), logs/ (play.log)
#   engine/   larp/ (larp's source), bin/ (its runtime), macos/ (this script, the patches, the programs)
#
#   engine/macos/run.sh [-SeriesX] [-Intro] [-NoExecute] [-- extra larp run options]
#     -SeriesX     the title sees an Xbox Series X, -SeriesS a Series S (default: macos.ini's console;
#                  Series S without one). Series X is more demanding: more CPU and memory (48 GB recommended)
#     -Intro       play the intro (default: skipped, -skipToIIS)
#     -NoExecute   load the title without running it
#
# ============================================================================================================
# REFERENCE: every variable this script reads or sets. Each can be set in config/macos.ini (every one is
# listed there, commented out with its default) or for one launch from Terminal, which wins over macos.ini,
# e.g.  LARP_PRESENT_INTERVAL=0 engine/macos/run.sh   ("patch" = engine/macos/patches/<n>).
# ------------------------------------------------------------------------------------------------------------
# Files it reads (in the larp-macos folder)
#   config/macos.ini        game_dir (the game's folder, a macOS path; its game_scarlett_master.exe is run),
#                           console (series-s or series-x; default series-s), crossover_app, and the switches
#   config/options.ini      stream_budget, resolution, licenses (frame_rate there is ignored: the F10 menu
#                           sets it; so is game_dir: the game's folder is macos.ini's)
#   config/bindings.ini     mouse and keyboard as larp binds them (without it, larp's fixed keyboard table)
#   user/data/ cache/ logs/ saves and F10 settings / shader and Metal caches / play.log (+ 10 older)
#
# Checks (engine/macos/src/require.sh; also in setup.sh)
#   LARP_SKIP_CHECKS        0                   1: run anyway below Apple M3 / macOS 27 / CrossOver Preview
#                                               27.0.0.41428 / D3DMetal 4, or with a game version other
#                                               than 1.0.2.1 (untested)
#   (CrossOver 27.0.0.41428 with D3DMetal 4.0b4 is what was tested; newer ones get a notice at each launch)
#
# CrossOver, Wine, Rosetta
#   CX_APP                  /Applications/CrossOver Preview.app   the CrossOver to run in
#   CX_BOTTLE               CNF Larp            the bottle
#   CX_GRAPHICS_BACKEND     d3dmetal            Direct3D 12 -> Metal
#   WINEMSYNC               1                   Wine's fast thread synchronisation
#   WINEDEBUG               -all                Wine's own logging off
#   ROSETTA_ADVERTISE_AVX   1                   AVX for the title under Rosetta
#
# D3DMetal (Apple's Direct3D -> Metal layer in CrossOver)
#   D3DM_MTL4               0                   1: Metal 4 (works with patch 0011, measured slower)
#   D3DM_ENABLE_METALFX     1                   DLSS upscaling runs on Apple's MetalFX
#
# Launcher choices
#   LARP_STOCK              0                   1: the package's bin/larp.exe instead of engine/macos/larp-mac.exe
#   LARP_FRAME_RATE         (menu)              30|40|60 fixes the frame-rate cap (else the F10 menu's)
#   LARP_NETWORK            0                   1: no network block in the sandbox. larp keeps the game offline
#                                               itself (its net.rs); this blocks the rest (Wine's own, anything
#                                               larp does not see)
#   MASKFIX                 1                   0: no Rosetta store list (patch 0009) and no helper
#   LARP_GAME_ICON          1                   0: the running game shows CrossOver's icon, not the game's logo
#   LARP_GAME_MODE          0                   1: macOS's Game Mode forced on while the game runs; needs
#                                               Xcode (its gamepolicyctl), as macOS does not see
#                                               CrossOver's Wine as a game. Not tested yet
#
# Picture and pacing
#   LARP_PRESENT_INTERVAL   1                   vsync; 0: present at once (choppy when composited)   patch 0014
#   LARP_SCALING            aspect              the 16:9 picture keeps its shape in any window (Alt+Enter
#                                               or macOS full screen): black bars; stretch: fill it  patch 0019
#
# Sound
#   LARP_SPATIAL_STREAM     auto                larp's own spatial audio stream for the game on an output
#                                               not at 48 kHz (most Bluetooth headphones), paced as at
#                                               48 kHz: clean sound, no stop at the start screen; on:
#                                               every output; off: Wine's, as larp does upstream     patch 0020
#   LARP_SPATIAL_CAPTURE    (unset)             a file: records what the game's sound writes, and
#                                               logs its stream's figures every 5 s (diagnosis)      patch 0020
#
# Stability
#   LARP_VIEW_JOIN          0                   the loading-crash fix (memory views never unmapped)  patch 0010
#   LARP_FEED_WATCHDOG      1                   the title's 30 s watchdog fed (slow first frames)    patch 0004
#   LARP_FULL_BARRIER       dispatch            Metal 4 only: barrier after each compute pass        patch 0011
#   LARP_HANDLE_FIX         1                   the frame-stop fix (a handle searched for forever)   patch 0028
#   LARP_QUEUE_RECOVERY     1                   a GPU queue that macOS stopped running replaced by a
#                                               new one, so the picture comes back (0: off)          patch 0035
#   LARP_GPU_TRAIL          1                   a stall's report names the lists the GPU has not run,
#                                               with their pipelines (0: off)                        patch 0035
#
# Speed under Rosetta
#   LARP_TRAP_FREE          1                   the game's console-only instructions replaced before it
#                                               runs: no exception for each (about 1,500 a frame)    patch 0025
#   LARP_FENCE_WAIT         sleep               with 0025: the game's fence waits sleep 50 us a round
#                                               (count: spin and count; spin: as 0025 has them)      patch 0033
#   LARP_WIDE_COPY          0                   1: larp's reads of game memory in 16-byte moves (with it
#                                               the speed-up loaded textures late)                   patch 0026
#   LARP_SSE4A_FREE         1                   the game's 19 SSE4a insertq replaced before it runs: no
#                                               exception for each (230 to 1,600 a second)           patch 0029
#
# Scheduling (the console's cores and units on a Mac's)
#   LARP_HW_FIRST           1                   larp's stand-ins for the console's hardware ahead of
#                                               the game's job workers (0: the default priority)     patch 0031
#   LARP_TITLE_PRIORITY     flat                the game's threads at one priority, time-critical ones
#                                               above (title: as the game asks)                      patch 0032
#   LARP_APU_ASYNC          1                   Opus decoded on a thread of its own, as the console's
#                                               unit does (0: inside the game's call)                patch 0034
#
# Memory
#   LARP_CARD_BUDGET_MB     30% of RAM          GPU-side memory larp keeps (7,372 MB on 24 GB; 14,745
#                                               on 48; 19,660 on 64)                                 patch 0002
#   LARP_ALIAS_SHARE        1                   alias-pool copies share memory as on the console
#   LARP_RT_WHOLE           1                   ray-tracing structures in buffers of their own       patch 0003
#   LARP_RT_COMPACT_ROOM    4096                bytes of room in each compacted size the game is given for
#                                               a ray-tracing structure (D3DMetal's grows by 1,024
#                                               after an update); 0: none                            patch 0027
#
# Shader translation: these are part of the shader cache's key. CHANGING ONE RECOMPILES EVERY SHADER on the
# next launch (15+ minutes at the title screen); bump LARP_CACHE_VERSION when a patch changes translations.
#   LARP_CACHE_VERSION      mac1                the cache's name                                     patch 0001
#   LARP_VERTEX_ATTRIBUTES  derived             \
#   LARP_MESH_FOR_METAL     1                    |
#   LARP_NO_DOUBLES         1                    |  what Apple's shader converter and Metal refuse,
#   LARP_PAIRS_WITH_LDS     1                    |  translated another way                           patch 0006
#   LARP_ATOMIC64_OLD_BY_LOAD 1                  |
#   LARP_SAMPLE_GRADIENTS   1                    |
#   LARP_QUAD_READS_WHERE_MADE 1                /
#   LARP_SPLIT_RGB32        1                   3-channel 32-bit buffer views split                  patch 0005
#   LARP_UAV_SIZE_AT_LEVEL0 1                   the blocky-shadow fix                                patch 0008
#   LARP_RAY_LIST_LOOP_LIMIT 32768              ray tracing's ray lists run to their end             patch 0007
#
# From options.ini and bindings.ini, as bin/launch.ps1 sets them (a value already in the environment wins)
#   LARP_RESOLUTION         options.ini's resolution: default (the game's own), or 3840x2160, 2560x1440,
#                           1920x1080, 1664x936 or 1280x720 (smaller costs the GPU less)
#   LARP_OWNED              options.ini's licenses: the store ids of the add-ons it names (all: both)
#   LARP_MNK_BINDINGS       bindings.ini, where there is one: mouse and keyboard as it binds them
#
# Set by the script itself (paths, not choices)
#   LARP_CACHE_DIR, LARP_DATA_DIR, LARP_DLSS_PATH, LARP_FSR_PATH, LARP_SDL_PATH, LARP_SHADER_REPLACE
#   (engine/macos/shader-replace, built for D3DMetal's view heap), LARP_ROSETTA_STORES (engine/macos/sites/),
#   MASKFIX_LOG
#
# Not set (documented for later)
#   LARP_SUBRENDER_WORKERS  render-recording threads; unset = larp's up to 8 (5 measured slower here)
#   LARP_CORES              thread pinning; macOS allows none
#   LARP_LOG                log filter, e.g. info,larp_hle::modules::gameinput=debug
# ============================================================================================================
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
macos="$root/engine/macos"; bin="$root/engine/bin"; config="$root/config"; user="$root/user"

# ---- config/macos.ini ---------------------------------------------------------------------------------
# key = value lines; a line that starts with ; or # is a comment, and so is what follows " ;" on a line
# (not on game_dir's and crossover_app's: a path is taken as it is, to the end of the line).
# game_dir, console and crossover_app are this Mac's; an upper-case key is a switch (an environment
# variable of the REFERENCE above), set only where the environment has not set it already, so Terminal
# wins. An empty value leaves it unset.
game_dir=""; console=""; crossover_app=""
if [ -f "$config/macos.ini" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    t="$(printf '%s' "$line" | tr -d '\r' | sed -e 's/[[:space:]];.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$t" in ""|";"*|"#"*) continue ;; *=*) ;; *) echo "config/macos.ini: not key = value: $line" >&2; exit 1 ;; esac
    k="$(printf '%s' "${t%%=*}" | sed 's/[[:space:]]*$//')"
    v="$(printf '%s' "${t#*=}" | sed 's/^[[:space:]]*//')"
    case "$k" in game_dir|crossover_app) v="$(printf '%s' "${line#*=}" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')" ;; esac
    case "$k" in
      game_dir) game_dir="$v" ;;
      console) console="$(printf '%s' "$v" | tr 'A-Z' 'a-z')" ;;
      crossover_app) crossover_app="$v" ;;
      LARP_*|CX_*|D3DM_*|WINE*|ROSETTA_*|MASKFIX)
        printf '%s' "$k" | grep -q -E '^[A-Z][A-Z0-9_]*$' || { echo "config/macos.ini: not a switch: $k" >&2; exit 1; }
        if [ -n "$v" ] && [ -z "${!k+set}" ]; then export "$k=$v"; fi ;;
      *) echo "config/macos.ini: not an option: $line" >&2; exit 1 ;;
    esac
  done < "$config/macos.ini"
fi
# The CrossOver: CX_APP in the environment, else macos.ini's crossover_app, else CrossOver Preview.
CX_APP="${CX_APP:-${crossover_app:-/Applications/CrossOver Preview.app}}"
CX_BOTTLE="${CX_BOTTLE:-CNF Larp}"
wine="$CX_APP/Contents/SharedSupport/CrossOver/bin/wine"

# Supported Macs only: Apple M3 or newer, macOS 27 or newer (engine/macos/src/require.sh; LARP_SKIP_CHECKS=1 overrides).
. "$macos/src/require.sh"
larp_require || exit 1
larp_require_crossover "$CX_APP" || exit 1

series_s=1; intro=0; execute=1; extra=()
# The console in macos.ini (series-s or series-x); -SeriesS / -SeriesX override it for one launch.
case "$console" in ""|series-s) ;; series-x) series_s=0 ;; *) echo "config/macos.ini: console is series-s or series-x, not $console" >&2; exit 1 ;; esac
while [ $# -gt 0 ]; do
  case "$1" in
    -SeriesS) series_s=1 ;;
    -SeriesX) series_s=0 ;;
    -Intro) intro=1 ;;
    -NoExecute) execute=0 ;;
    --) shift; extra=("$@"); break ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# ---- The game and options.ini -----------------------------------------------------------------------
# The game's folder: macos.ini's game_dir (a macOS path), as setup or Play.app wrote it.
[ -n "$game_dir" ] || { echo "no game folder: set game_dir in $config/macos.ini (Play.app or engine/macos/setup.sh does)" >&2; exit 1; }
title="$game_dir/game_scarlett_master.exe"
[ -f "$title" ] || { echo "no game at $title" >&2; exit 1; }
# Only the game at version 1.0.2.1, read from its MicrosoftGame.Config (engine/macos/src/require.sh).
larp_require_game "$game_dir" || exit 1

# options.ini, as launch.ps1 reads it: its stream_budget, resolution and licenses. Its frame_rate is not used
# here (the package ships it at 60, which would lock the in-game menu's cap): the cap is the menu's (F10), like
# the other settings there, starting at the title's own 30. LARP_FRAME_RATE=30|40|60 in the environment fixes
# it. Its game_dir is the Windows launcher's: the game's folder here is macos.ini's (a macOS path).
frame_rate=; stream_budget=default; resolution=default; licenses=all
if [ -f "$config/options.ini" ]; then
  while IFS= read -r line; do
    t="$(printf '%s' "$line" | tr -d '\r' | sed -e 's/[;#].*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    [ -n "$t" ] || continue
    k="$(printf '%s' "${t%%=*}" | tr 'A-Z' 'a-z' | sed 's/[[:space:]]*$//')"
    v="$(printf '%s' "${t#*=}" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//')"
    case "$k" in
      frame_rate) frame_rate="$v" ;;
      stream_budget) stream_budget="$v" ;;
      resolution) resolution="$v" ;;
      licenses) licenses="$v" ;;
      game_dir) ;;
      *) echo "options.ini: not an option: $line" >&2; exit 1 ;;
    esac
  done < "$config/options.ini"
fi
case "$resolution" in
  default|3840x2160|2560x1440|1920x1080|1664x936|1280x720) ;;
  *) echo "options.ini: resolution is default, 3840x2160, 2560x1440, 1920x1080, 1664x936 or 1280x720, not $resolution" >&2
     exit 1 ;;
esac
# The add-ons a licenses value names (none, all, or names separated by commas), as the store ids the game asks
# about: ultimate, the Ultimate Edition Upgrade; vcp, the Vice City Pack.
owned=
case "$licenses" in
  none|"") ;;
  all) owned=9PN4LLBR8RCH,9PLVSSH8849X ;;
  *) for name in $(printf '%s' "$licenses" | tr ',' ' '); do
       case "$name" in
         ultimate) id=9PN4LLBR8RCH ;;
         vcp) id=9PLVSSH8849X ;;
         *) echo "options.ini: licenses is none, all, or ultimate and vcp separated by commas, not $licenses" >&2
            exit 1 ;;
       esac
       owned="${owned:+$owned,}$id"
     done ;;
esac
frame_rate="${LARP_FRAME_RATE:-}"
case "$frame_rate" in ""|30|40|60) ;; *) echo "LARP_FRAME_RATE is 30, 40 or 60, not $frame_rate" >&2; exit 1 ;; esac

# ---- Environment: CrossOver, D3DMetal, larp (see REFERENCE above) ----------------------------------
winpath() { printf 'Z:%s' "$1" | tr '/' '\\'; }
# A python3 that runs without asking: Homebrew's, or Apple's once its Command Line Tools are installed (without
# them /usr/bin/python3 only opens an install dialog). For the Rosetta store list (first launch) and the icon.
have_python() {
  local py; py="$(command -v python3 2>/dev/null)" || return 1
  if [ "$py" = /usr/bin/python3 ]; then xcode-select -p >/dev/null 2>&1 || return 1; fi
  python3 -I -c '' >/dev/null 2>&1
}

# (launch.ps1 clears every LARP_ variable first; here they are kept, so each default below can be set
# otherwise in config/macos.ini or the environment, as LARP_FRAME_RATE=60 engine/macos/run.sh)
mkdir -p "$user/cache/pipelines" "$user/data" "$user/logs"
export LARP_CACHE_DIR="$(winpath "$user/cache")"
export LARP_DATA_DIR="$(winpath "$user/data")"
if [ -n "$frame_rate" ]; then export LARP_FRAME_RATE="$frame_rate"; fi
# The output size, the add-ons owned, and mouse and keyboard, from options.ini and bindings.ini as launch.ps1
# sets them (an environment's own LARP_RESOLUTION, LARP_OWNED or LARP_MNK_BINDINGS wins).
if [ "$resolution" != default ]; then export LARP_RESOLUTION="${LARP_RESOLUTION:-$resolution}"; fi
if [ -n "$owned" ]; then export LARP_OWNED="${LARP_OWNED:-$owned}"; fi
if [ -f "$config/bindings.ini" ]; then export LARP_MNK_BINDINGS="${LARP_MNK_BINDINGS:-$(winpath "$config/bindings.ini")}"; fi
export LARP_DLSS_PATH="$(winpath "$bin/dlss")"
export LARP_FSR_PATH="$(winpath "$bin/fsr")"
export CX_GRAPHICS_BACKEND="${CX_GRAPHICS_BACKEND:-d3dmetal}"
export WINEMSYNC="${WINEMSYNC:-1}"
# AVX for the title under Rosetta; D3DMetal's Metal 4 path off by default (it works with
# engine/macos/patches/0011, set below, but measured slower: 9.3 fps against Metal 3's 9.6 in the spawn room;
# without 0011 the world renders white); ray tracing's memory made whole.
export ROSETTA_ADVERTISE_AVX="${ROSETTA_ADVERTISE_AVX:-1}"
# DLSS on Apple's MetalFX: CrossOver's D3DMetal answers larp's DLSS calls (its nvngx.dll in the bottle)
# with the MetalFX upscaler. Frame generation is FSR's: larp's DLSS frame generation goes through NVIDIA
# Streamline, which needs NVIDIA's cards and drivers, so it is not offered here.
export D3DM_ENABLE_METALFX="${D3DM_ENABLE_METALFX:-1}"
# Presents keep to the display's refresh (vsync, engine/macos/patches/0014): at 0 they go out at once, which
# turns choppy when macOS composites the window (an overlay, a screen recording). 0: as larp does upstream.
export LARP_PRESENT_INTERVAL="${LARP_PRESENT_INTERVAL:-1}"
# The game's outputs are 16:9 and the Mac's screen 16:10: with aspect the picture keeps its shape, centred with
# black bars, in full screen by Alt+Enter or by macOS (engine/macos/patches/0019). stretch: as larp does upstream.
export LARP_SCALING="${LARP_SCALING:-aspect}"
# On an output at another rate than 48 kHz (most Bluetooth headphones) the game's spatial audio stream is larp's:
# it signals the game every 10.67 ms, as Wine's does at 48 kHz (engine/macos/patches/0020). Wine's goes by the device
# there: no sound, a stop on the 31st second at the start screen, or choppy sound. on: larp's on every output;
# off: Wine's, as larp does upstream.
export LARP_SPATIAL_STREAM="${LARP_SPATIAL_STREAM:-auto}"
export D3DM_MTL4="${D3DM_MTL4:-0}"
# Metal 4 does not order a compute pass before what follows as Metal 3 does: a full barrier behind each
# (engine/macos/patches/0011). Set only with Metal 4.
if [ "$D3DM_MTL4" = 1 ]; then export LARP_FULL_BARRIER="${LARP_FULL_BARRIER:-dispatch}"; fi
export LARP_RT_WHOLE="${LARP_RT_WHOLE:-1}"
# D3DMetal's compacted size of a structure is at times 1,024 bytes larger after an update than the one the
# game made the compaction's place by: the copy was refused and the structure lost to ray tracing
# (engine/macos/patches/0027). The game is told a size with room.
export LARP_RT_COMPACT_ROOM="${LARP_RT_COMPACT_ROOM:-4096}"
export WINEDEBUG="${WINEDEBUG:--all}"

# ---- Which larp, and the macOS patches' switches --------------------------------------------------
# The program: engine/macos/larp-mac.exe where it is built (the larp source with its patches, see
# engine/macos/src/build-larp.sh), else the package's own. LARP_STOCK=1: the package's own.
exe="$bin/larp.exe"
if [ "${LARP_STOCK:-0}" != 1 ] && [ -f "$macos/larp-mac.exe" ]; then
  exe="$macos/larp-mac.exe"
  export LARP_SDL_PATH="$(winpath "$bin")"
  # The replacement shaders: those built for this host's view heap (engine/macos/src/build-replacements.sh)
  # where they are; the package's have a heap of 1,000,000 views baked in, D3DMetal's holds 2,097,152.
  if [ -d "$macos/shader-replace" ]; then
    export LARP_SHADER_REPLACE="$(winpath "$macos/shader-replace")"
  else
    export LARP_SHADER_REPLACE="$(winpath "$bin/shader-replace")"
  fi
  # The switches of engine/macos/patches (see its README.txt and the REFERENCE above). Each can be set
  # otherwise in config/macos.ini or the environment.
  # What Apple's shader converter and Metal refuse, translated another way:
  export LARP_VERTEX_ATTRIBUTES="${LARP_VERTEX_ATTRIBUTES:-derived}"
  export LARP_MESH_FOR_METAL="${LARP_MESH_FOR_METAL:-1}"
  export LARP_NO_DOUBLES="${LARP_NO_DOUBLES:-1}"
  export LARP_PAIRS_WITH_LDS="${LARP_PAIRS_WITH_LDS:-1}"
  export LARP_ATOMIC64_OLD_BY_LOAD="${LARP_ATOMIC64_OLD_BY_LOAD:-1}"
  export LARP_SPLIT_RGB32="${LARP_SPLIT_RGB32:-1}"
  # Pixel programs where the four pixels of a quad take different branches: Metal gives nothing of a quad
  # pixel that is not at the instruction (measured on an Apple M5: a sample's level is then taken from
  # coordinates of 0, a quad read returns 0). Gradients and quad reads are taken where the value was made.
  export LARP_SAMPLE_GRADIENTS="${LARP_SAMPLE_GRADIENTS:-1}"
  export LARP_QUAD_READS_WHERE_MADE="${LARP_QUAD_READS_WHERE_MADE:-1}"
  # The crash while loading into the world (about half the loads; a null pointer at one of ~16 places):
  # each physical-page mapping stays its own view, so live pages are never unmapped for a moment to
  # join or cut a view (engine/macos/patches/0010). 4 of 4 loads reached the world with it, loading as fast.
  export LARP_VIEW_JOIN="${LARP_VIEW_JOIN:-0}"
  # Ray tracing: the title's ray list programs run their loop to the list's end (16,416 records; the
  # layer's limit for compute programs is 4,096), as in the earlier macOS port's last ray tracing runs.
  export LARP_RAY_LIST_LOOP_LIMIT="${LARP_RAY_LIST_LOOP_LIMIT:-32768}"
  # Blocky shadows: writable texture sizes asked at level 0, which Metal otherwise answers with 0
  # (engine/macos/patches/0008).
  export LARP_UAV_SIZE_AT_LEVEL0="${LARP_UAV_SIZE_AT_LEVEL0:-1}"
  # The Mac's memory is the card's too: D3DMetal offers three quarters of it, beside what this
  # process holds itself. The layer goes by this many MB instead.
  # By this Mac's memory: 30% of it (7,372 MB on 24 GB, ~14.7 GB on 48, ~19.7 GB on 64). On the 24 GB M5
  # Air 10000 was too much: the game held ~24 GB (11 GB of it graphics) and macOS compressed and swapped
  # memory all through play, on the cores the game needs. Lower keeps less on the GPU side (possibly more
  # texture streaming).
  ram_mb=$(( $(sysctl -n hw.memsize) / 1048576 ))
  export LARP_CARD_BUDGET_MB="${LARP_CARD_BUDGET_MB:-$(( ram_mb * 3 / 10 ))}"
  # The alias pool's host copies share memory as the game's resources share pages (larp's poolheap):
  # on by itself under a 10 GiB budget; set here so it does not depend on that.
  export LARP_ALIAS_SHARE="${LARP_ALIAS_SHARE:-1}"
  # Recording threads (CPU-side render work). Unset, larp patches the title from its built-in 5 to up to 8;
  # 5 leaves the title as it is (what the earlier macOS port ran). More threads help where they get performance
  # cores of their own: likely on an M5 Pro, a toss-up on an M5 Air. Not compared yet. Not used yet:
  # export LARP_SUBRENDER_WORKERS="${LARP_SUBRENDER_WORKERS:-5}"
  # LARP_CORES (fast|title) pins the title's threads to cores; macOS allows no such pinning, so either
  # value should run the same here. Left unset.
  # Rosetta has none of the console processor's own instructions: each was an exception, about 1,500 a
  # frame in the world, all through one thread of Rosetta's. They are replaced before the title runs
  # (engine/macos/patches/0025): 12.4 to 16.1 frames a second in one place on an M5. On unless set to 0,
  # with 0031 to 0034, which keep sound and streaming whole when a fanless Mac is throttled (patches/README.txt).
  export LARP_TRAP_FREE="${LARP_TRAP_FREE:-1}"
  # The layer's copies of title memory (48 MB a frame) in 16-byte moves; Rosetta runs `rep movsb` a byte
  # at a time (engine/macos/patches/0026): 3 ms of a 65 ms frame on an M5. Off unless set: with it on, the
  # speed-up loaded textures late.
  export LARP_WIDE_COPY="${LARP_WIDE_COPY:-0}"
  # D3DMetal takes longer over the world's first submissions than the title's 30-second watchdog
  # allows (the title then ends itself with a write to address 0): the layer keeps it fed.
  export LARP_FEED_WATCHDOG="${LARP_FEED_WATCHDOG:-1}"
  # The shader cache is keyed by this text, not by the translator's sources, so a rebuild keeps it.
  # CHANGE THE TEXT whenever a patch changes what a translation comes out as.
  export LARP_CACHE_VERSION="${LARP_CACHE_VERSION:-mac1}"
fi
layer=0; [ "$exe" = "$macos/larp-mac.exe" ] && layer=1
# The game's own icon on the running game (Dock, Cmd-Tab; without one macOS shows CrossOver's): a copy of
# larp-mac.exe with the game folder's xbs_logo_480.png added as its icon (engine/macos/src/set-icon.py), kept per
# Mac in engine/macos/local/ and made again when the program, the logo or set-icon.py is newer. Without the logo (moved,
# renamed) or a python3, the program runs as it is and CrossOver's icon shows. LARP_GAME_ICON=0: never.
if [ $layer = 1 ]; then
  logo="$game_dir/xbs_logo_480.png"; iconed="$macos/local/larp-mac.exe"
  if [ "${LARP_GAME_ICON:-1}" != 0 ] && [ -f "$logo" ] && have_python; then
    if [ ! -f "$iconed" ] || [ "$iconed" -ot "$exe" ] || [ "$iconed" -ot "$logo" ] \
       || [ "$iconed" -ot "$macos/src/set-icon.py" ]; then
      mkdir -p "$macos/local"
      if python3 -I "$macos/src/set-icon.py" "$exe" "$logo" "$iconed" >/dev/null 2>&1; then
        cp -p "$macos"/lib*.dll "$macos/local/" 2>/dev/null || true   # its C++ runtime beside it
      else
        rm -f "$iconed"; echo "icon: the game's logo could not be added; CrossOver's icon shows"
      fi
    fi
    [ -f "$iconed" ] && exe="$iconed"
  else
    rm -f "$iconed"
  fi
fi
echo "program: $exe"

# ---- D3DMetal's shader cache, kept per Metal mode -------------------------------------------------
# The compiled pipelines. D3DMetal gives the layer no cached blob to keep (cache/pipelines has only
# the lists), so what makes the next start warm is D3DMetal's own shader cache, which macOS keeps in
# its per-user cache folder, by the program's name, and may empty. As the earlier macOS port's cache-guard
# did: a copy is kept in user/cache/d3dmetal/, brought up to date before each start and after each run,
# and put back when the live one is gone or clearly smaller (emptied or damaged).
# One copy per Metal path (D3DM_MTL4), since each compiles its own: <program>.mtl4-0 and .mtl4-1.
# When the path changes from the last run, the live cache is first saved to the old path's copy,
# then the new path's copy (if there is one) is put in its place. A copy is never replaced by a
# clearly smaller cache.
d3dm_name="$(basename "$exe")"
d3dm_mode="mtl4-${D3DM_MTL4:-0}"
d3dm_live="$(getconf DARWIN_USER_CACHE_DIR)d3dm/$d3dm_name"
d3dm_keep="$user/cache/d3dmetal/$d3dm_name.$d3dm_mode"
d3dm_mark="$user/cache/d3dmetal/$d3dm_name.live-mode"
kb() { if [ -d "$1" ]; then du -sk "$1" | cut -f1; else echo 0; fi; }
d3dm_save() {  # live -> $1, unless the live one is clearly smaller than what $1 holds
  local l k; l=$(kb "$d3dm_live"); k=$(kb "$1")
  [ "$l" -gt 0 ] && [ $((l * 10)) -ge $((k * 9)) ] && mkdir -p "$1" && rsync -a --delete "$d3dm_live/" "$1/" && return 0
  return 1
}
d3dm_guard() {
  # (by the process's own name, as Wine shows it: Y:\...\larp-mac.exe; a command line that merely
  # mentions the program, such as a shell watching the game, does not count. grep reads the whole list:
  # with -q it can stop early, ps then dies of SIGPIPE, and under pipefail the match reads as none.)
  if ps -Ao comm= | grep -F "\\$d3dm_name" >/dev/null; then echo "d3dmetal cache: left alone, the game is running"; return; fi
  mkdir -p "$user/cache/d3dmetal"
  local was; was="$(cat "$d3dm_mark" 2>/dev/null || true)"
  if [ -n "$was" ] && [ "$was" != "$d3dm_mode" ]; then
    d3dm_save "$user/cache/d3dmetal/$d3dm_name.$was" && echo "d3dmetal cache: the $was cache saved to user/cache/d3dmetal/$d3dm_name.$was"
    if [ -d "$d3dm_keep" ]; then
      mkdir -p "$d3dm_live" && rsync -a --delete "$d3dm_keep/" "$d3dm_live/" && echo "d3dmetal cache: the $d3dm_mode cache put back ($(( $(kb "$d3dm_keep") / 1024 )) MB)"
    else
      echo "d3dmetal cache: first run with $d3dm_mode; it starts from the $was cache, which stays saved"
    fi
  fi
  printf '%s\n' "$d3dm_mode" > "$d3dm_mark"
  # No copy of this path yet: none is made before its first run, only from what that run compiles.
  if [ "${1:-}" = before ] && [ ! -d "$d3dm_keep" ]; then return; fi
  local l k; l=$(kb "$d3dm_live"); k=$(kb "$d3dm_keep")
  if [ $((l * 10)) -lt $((k * 9)) ]; then
    mkdir -p "$d3dm_live" && rsync -a --delete "$d3dm_keep/" "$d3dm_live/" && echo "d3dmetal cache: restored $((k / 1024)) MB of $d3dm_mode (the live one had $((l / 1024)) MB)"
  elif d3dm_save "$d3dm_keep"; then
    echo "d3dmetal cache: $((l / 1024)) MB, copy in user/cache/d3dmetal/$d3dm_name.$d3dm_mode up to date"
  fi
}
d3dm_guard before

# ---- The command line, logs, Rosetta store list -----------------------------------------------------
args=(run "$(winpath "$title")")
[ $execute = 1 ] && args+=(--execute)
[ $series_s = 1 ] && args+=(--console series-s)
[ "$stream_budget" != default ] && args+=(--stream-budget "$stream_budget")
[ ${#extra[@]} -gt 0 ] && args+=("${extra[@]}")
args+=(--)
[ $intro = 1 ] || args+=(-skipToIIS)

log="$user/logs/play.log"
# the last run's log is kept as play-<when it was written>.log (the newest 10 of them). A folder with none
# yet (its first launch) must not end the script here: ls finds nothing, and with -e and pipefail that
# failure would stop it without a word.
if [ -s "$log" ]; then mv "$log" "$user/logs/play-$(date -r "$log" +%Y%m%d-%H%M%S).log"; fi
ls -t "$user"/logs/play-2*.log 2>/dev/null | tail -n +11 | while IFS= read -r old; do rm -f "$old"; done || true

# Rosetta stops on a page fault inside an AVX masked store; maskfix.dll replaces the title's, in
# memory (see engine/macos/src/maskfix.c). The list of them is made once per game executable. MASKFIX=0: off.
prefix=()
if [ "${MASKFIX:-1}" != 0 ] && [ -f "$macos/maskfix.dll" ]; then
  key="$(stat -f '%z-%m' "$title")"
  sites="$macos/sites/$key-v2.txt"
  if [ ! -s "$sites" ]; then
    echo "maskfix: listing the title's vector stores Rosetta cannot resume (once)"
    mkdir -p "$macos/sites"
    have_python || { echo "the first launch needs python3: install Apple's Command Line Tools (xcode-select --install), then start again" >&2; exit 1; }
    (cd "$macos/sites" && python3 -I "$macos/src/find-sites.py" "$title" "$sites.tmp") && mv "$sites.tmp" "$sites"
  fi
  if [ $layer = 1 ]; then
    # larp-mac.exe makes the replacements itself, at the right moment (engine/macos/patches/0009); the
    # helper only rebinds d3dcompiler_47.dll then (from outside, it raced the loader's own writes).
    export LARP_ROSETTA_STORES="$(winpath "$sites")"
  else
    export MASKFIX_SITES="$(winpath "$sites")"
  fi
  export MASKFIX_LOG="$(winpath "$user/logs/maskfix.log")"
  prefix=("$macos/maskfix-run.exe")
fi
echo "game: $title, as an Xbox Series $([ $series_s = 1 ] && echo S || echo X)"
if [ -n "$frame_rate" ]; then fr_said="$frame_rate (LARP_FRAME_RATE)"; else fr_said="the in-game menu's (F10)"; fi
echo "frame rate $fr_said, stream budget $stream_budget, output size $resolution, add-ons $licenses (options.ini)"
echo "mouse and keyboard: $([ -f "$config/bindings.ini" ] && echo "as bindings.ini binds them" || echo "larp's fixed keyboard table")"
echo "log:  $log"
cd "$root"
set +e
# ---- Launch: sandboxed CrossOver, then save the cache ----------------------------------------------
# The game's folder cannot be written to, whatever the layer or the title tries.
# No outbound network either. larp keeps the title offline itself (crates/larp-hle/src/modules/net.rs: Winsock and
# WinHTTP reach loopback only, other network DLLs are refused) and has no switch for it; this blocks what larp does
# not see, Wine's own processes among them. In the earlier macOS port, before that, the title's crash reporter
# posted a minidump (some 600 KB, with this machine's details) to the publisher's collector. LARP_NETWORK=1 lifts
# this block only; the title stays offline either way.
profile='(version 1)(allow default)(deny file-write* (subpath (param "GAME")))'
[ "${LARP_NETWORK:-0}" = 1 ] || profile="$profile"'(deny network-outbound (remote ip "*:*"))'
# Game Mode: macOS turns it on by itself only for an app that declares itself a game, which CrossOver's Wine
# does not. Xcode's gamepolicyctl can force it; the policy is the whole system's, so it goes back to automatic
# when the game ends (also on Ctrl+C). Off unless LARP_GAME_MODE=1; without Xcode nothing is done.
game_mode_tool=""
if [ "${LARP_GAME_MODE:-0}" = 1 ]; then game_mode_tool="$(xcrun -f gamepolicyctl 2>/dev/null || true)"; fi
game_mode_back() { [ -n "$game_mode_tool" ] && "$game_mode_tool" game-mode set auto >/dev/null 2>&1; game_mode_tool=""; }
if [ -n "$game_mode_tool" ]; then
  if "$game_mode_tool" game-mode set on >/dev/null 2>&1; then
    trap game_mode_back EXIT INT TERM
    echo "game mode: forced on for this run (LARP_GAME_MODE=1)"
  else
    game_mode_tool=""
  fi
fi
/usr/bin/sandbox-exec -D "GAME=$game_dir" -p "$profile" \
  "$wine" --bottle "$CX_BOTTLE" "${prefix[@]}" "$exe" "${args[@]}" > "$log" 2>&1
rc=$?
game_mode_back
d3dm_guard after
echo "exit $rc"
exit $rc
