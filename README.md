# larp-macos

> [!IMPORTANT]
> **No title files are included.** Bring your own legally obtained copy of the title. Play.app asks for its folder, and it runs from there, read-only.

Runs an Xbox Series title on an Apple Silicon Mac: the official larp compatibility layer with the macOS fixes it needs (in `engine/macos/`), run through CrossOver Preview's D3DMetal and Rosetta 2.

larp, the macOS compatibility patches and the supported game build were tested together and are updated together in this repository. Don't drop a newer larp into `engine/larp/`: the patches will no longer apply correctly.

> [!CAUTION]
> Don't change settings in the F10 debug menu unless you know what you are doing.

> **Performance will be further improved as CNF upstream updates are available.**

## Requirements

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/requirements-dark.svg">
  <img alt="Mac: Apple M3 or newer (enforced), M5 Pro or better recommended. Memory: 24 GB or more; recommended 32 GB for Series S, 48 GB for Series X. macOS: 27 or newer (enforced), tested with 27.2.1. CrossOver: Preview 27.0.0.41428 or newer with D3DMetal 4 or newer (enforced), tested with Preview 27.0.0.41428 and D3DMetal 4.0b4. Title: your own Xbox Series files at the supported build (enforced)." src="docs/requirements-light.svg" width="100%">
</picture>

<details>
<summary>Also needed: python3, and the tools to rebuild</summary>

| | |
|---|---|
| python3 | Apple's Command Line Tools (`xcode-select --install`) or Homebrew's; setup checks and offers it |
| To rebuild only | Homebrew `mingw-w64 llvm lld`, `rustup` with the toolchain in `engine/larp/rust-toolchain.toml` and target `x86_64-pc-windows-gnullvm` |

</details>

`LARP_SKIP_CHECKS=1` (in `config/macos.ini`, or in Terminal for one launch) skips the requirement checks and continues with unmet requirements, untested.

## Quick start

1. Double-click **`Play.app`**. If macOS says it cannot verify it (a downloaded copy is not notarized): System
   Settings › Privacy & Security › Open Anyway, once.
2. The first time, it checks this Mac and CrossOver; under Settings choose the game's folder and the console
   the game sees (Series S, the default, or Series X: more demanding, 48 GB recommended). **Set up** sets up
   the bottle, and the same button then reads **Play**. Its settings also cover the frame-rate cap, the
   picture, the output size and the add-ons you own. The frame-rate cap is the in-game F10 menu's; Play.app
   can override it, which locks it there. `frame_rate` in `config/options.ini` is not used on the Mac.

Mouse and keyboard work as `config/bindings.ini` binds them, and so do Xbox, DualShock 4 and DualSense pads.

The first launch compiles every shader: 15+ minutes at the title screen, once per Mac.

Everything you may edit is in `config/`; everything the game writes is in `user/`: saves and the F10 settings
in `user/data/`, caches in `user/cache/`, the log in `user/logs/play.log`.

From Terminal: `engine/macos/run.sh` plays (any setting of `config/macos.ini` can be given for one launch, as
`LARP_FRAME_RATE=30 engine/macos/run.sh`); `engine/macos/setup.sh` sets up, without questions with
`--game <folder> [--console s|x] [--build] --yes`.

Updating: put the new version in a new folder, then copy by hand, with the game closed, the old folder's `user/`
and `config/` into it (keeps your saves and settings and skips the long first compile). From 1.4 or older, copy its
`data/` to `user/data/` and `cache/` to `user/cache/` instead; `game-dir.txt`, `console.txt` and
`crossover-app.txt` are now lines of `config/macos.ini`.

## Layout

```
Play.app        the launcher: setup the first time, then play
config/         everything you may edit
  macos.ini       the game's folder, the console, the CrossOver app, and every launcher switch (commented out
                  with its default)
  options.ini     larp's options: the output size, the add-ons you own, the stream budget (the frame-rate
                  cap is the in-game F10 menu's)
  bindings.ini    mouse and keyboard: what each key and button does, and the mouse's sensitivity
user/           everything the game writes: data/ (saves, F10 settings), cache/, logs/
engine/         nothing to edit
  larp/           the official larp source, unmodified (the macOS changes are applied at build time)
  bin/            larp's runtime files from its release package (DLSS, FSR, SDL3, D3D12, MSVC); bin/RUNTIME.txt
  macos/          the macOS layer
    patches/        0001–0012, 0014, 0015, 0018–0027 (0013, 0016, 0017 retired): what each fixes and which
                    switch it uses (patches/README.txt: index first)
    run.sh          the launcher script; its top lists every variable, its default and its patch
    setup.sh        what Play.app's Set up runs
    launcher/       Play.app's source and build.sh (Apple's Command Line Tools)
    larp-mac.exe, maskfix*, shader-replace/   prebuilt programs (rebuilt by setup.sh --build)
    src/            build scripts, maskfix sources, find-sites.py
    tools/          dxc (shader compiler), gnullvm-cc.sh (linker wrapper); preload/ Microsoft's d3dcompiler_47
docs/           README images and their generator
```

## Translation path

```
Xbox Series title            x86-64 code, Xbox system APIs, console GPU commands and shaders
   │
larp-mac.exe                 larp with its macOS patches, built as a Windows x86-64 program
   │   • loads the game and patches it in memory
   │   • runs the Xbox system APIs itself (memory, storage, input, saves, audio)
   │   • turns the console's GPU work into Direct3D 12 and its shaders into DXIL
   │
CrossOver Preview (Wine)     runs Windows programs on macOS, in the bottle "CNF Larp"
   │   • D3DMetal: Direct3D 12 → Metal, DXIL → Metal shaders, DLSS → MetalFX
   │
Rosetta 2                    runs all the x86-64 code (game, larp, Wine) on Apple Silicon
   │
macOS · Metal · Apple GPU
```

<details>
<summary><h2>larp</h2></summary>

larp is made by CNF: thanks to them for creating it and doing the heavy lifting; this repository only adds
what macOS needs on top.

`engine/larp/` is the official larp source of its release built from upstream commit 67a25de (pinned
2026-12-09), unchanged; the macOS layer's patches are applied to a copy when it is built. `engine/bin/`,
`config/options.ini` and `config/bindings.ini` come from the same release, without its Windows launcher and
setup scripts. That release's Windows setup downloads DLSS and FSR rather than shipping them; `engine/bin/dlss`
and `engine/bin/fsr` keep the earlier release's copies, the same versions it pins (`engine/bin/RUNTIME.txt`).

</details>

<details>
<summary><h2>Licenses and credits</h2></summary>

larp is GPL-3.0 (`LICENSE`); the patches and scripts here are under the same licence. larp builds on
[VIctory](https://github.com/Marvisak/VIctory) and [XCL](https://github.com/ivall/xcl). `engine/bin/` holds
redistributable runtime files of NVIDIA (DLSS), AMD (FidelityFX), SDL, Microsoft (D3D12 Agility SDK, MSVC
runtime) from larp's release packages; `engine/macos/tools/dxc` is Microsoft's DirectX Shader Compiler and
`engine/macos/preload/d3dcompiler_47.dll` Microsoft's HLSL compiler. The game is not included.

</details>
