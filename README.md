# larp-macos

> [!IMPORTANT]
> **No title files are included.** Bring your own legally obtained copy of the title. Play.app asks for its folder, and it runs from there, read-only.

Translation layer that can run an Xbox Series title on an Apple Silicon Mac. It uses the original larp source with additional macOS fixes to run through CrossOver Preview's D3DMetal and Rosetta 2. [What does this repository add to larp?](#what-does-this-repository-add-to-larp)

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

> [!WARNING]
> Settings under the **Untested** tab in the F10 debug menu can cause graphics issues. I recommend not changing them from what the console uses.

1. Double-click **`Play.app`**. If macOS says it cannot verify it (a downloaded copy is not notarized): System
   Settings › Privacy & Security › Open Anyway, once.
2. Choose the game's folder, press **Set up**, then **Play**. Anything missing shows under Status.

Mouse and keyboard work as `config/bindings.ini` binds them, and so do Xbox, DualShock 4 and DualSense pads.

## Updating

Put the new version in a new folder, then, with the game closed, copy the old folder's `user/` and `config/` into
it: your saves, settings and compiled shaders come along. From 1.4 or older, copy its `data/` to `user/data/` and
`cache/` to `user/cache/` instead; `game-dir.txt`, `console.txt` and `crossover-app.txt` are now lines of
`config/macos.ini`.

<details>
<summary><h2>What does this repository add to larp?</h2></summary>

Larp was developed for Windows, taking the source and running it through CrossOver will result in a broken non-working title and have a ton of quirks that show up, the fixes below aim to make it work as intended and as seamless as it can be:

- **Play.app**
  - Installation, setup and play in one app. Without it, each step is a separate Terminal job: checking the requirements, setting up the CrossOver bottle, building the programs, editing the ini files and launching the game.
  - Runs the game with its folder read-only and no network. Settings are in `config/`; saves, compiled shaders and logs in `user/`.
- **Loading and stability**
  - Live memory views are no longer unmapped to join or cut them (loading crash).
  - Vector stores Rosetta can't run are replaced when the game loads.
  - The game's 30 s watchdog is fed for the whole run, so slow first frames don't end it.
  - A handle missing from the game's table is skipped for a frame instead of searched for forever (freeze).
  - A GPU queue that macOS stops running after GPU errors is replaced, so the picture comes back instead of staying frozen.
- **Shaders and graphics**
  - Shader translation adjusted for Apple's shader converter: vertex attributes, mesh shaders, no doubles, group memory, 64-bit atomics, sample gradients, quad reads.
  - 3-channel 32-bit buffer views split for Metal.
  - Unsigned targets cleared to +inf hold D3D12's value instead of 0 (depth of field patches).
  - Writable texture sizes read at level 0 (blocky shadows).
  - Full barrier after each compute pass on Metal 4.
  - GPU memory budget set by hand, since the Mac's memory is shared.
  - Shader cache keyed by a version name and kept across rebuilds.
  - Presents at vsync, smooth while macOS composites the window.
- **Ray tracing**
  - Acceleration structures in buffers of their own.
  - Ray-list programs loop to the end of the list.
  - Room left in compacted sizes, so structures survive an update that grows them.
  - Replacement shaders for D3DMetal's view heap.
- **Input and audio**
  - Input polling never waits on a blocked game callback or a busy menu.
  - Keyboard input catches up after a stall (F10 reset, pause), and closing the F10 menu can't leave the game without input.
  - A pad connected later is found.
  - Mouse clicks are held while pipelines warm up.
  - Sound on outputs not at 48 kHz (Bluetooth headphones) goes through larp's spatial stream, paced as at 48 kHz.
- **Speed-up (on by default; a switch in Play.app)**
  - The console processor's own instructions run without exceptions, and its waits for the GPU sleep instead of spinning.
- **Cores and audio**
  - larp's stand-ins for the console's hardware (audio decoding, storage, the GPU's front end) run ahead of the game's job workers.
  - The game's threads share the cores at one priority, its real-time audio above, since a Mac can't give them cores of their own as the console does.
  - Opus audio is decoded beside the game's audio thread, as the console's audio unit does.

</details>

---

<details>
<summary><h2>Layout</h2></summary>

```
Play.app        the launcher: setup the first time, then play
config/         everything you may edit
  macos.ini       the game's folder, the console, the CrossOver app, and every launcher switch (commented out
                  with its default)
  options.ini     larp's options: the output size, the add-ons you own, the stream budget (its frame_rate is
                  not used on the Mac: the cap is the in-game F10 menu's)
  bindings.ini    mouse and keyboard: what each key and button does, and the mouse's sensitivity
user/           everything the game writes: data/ (saves, F10 settings), cache/, logs/ (play.log)
engine/         nothing to edit
  larp/           the official larp source, unmodified (the macOS changes are applied at build time)
  bin/            larp's runtime files from its release package (DLSS, FSR, SDL3, D3D12, MSVC); bin/RUNTIME.txt
  macos/          the macOS layer
    patches/        0001–0012, 0014, 0015, 0018–0034 (0013, 0016, 0017 retired): what each fixes and which
                    switch it uses (patches/README.txt: index first)
    run.sh          plays (Play.app runs it, or run it in Terminal); its top lists its options and every
                    variable, with its default and its patch
    setup.sh        what Play.app's Set up runs, or run it in Terminal; its top lists its options
    launcher/       Play.app's source and build.sh (Apple's Command Line Tools)
    larp-mac.exe, maskfix*, shader-replace/   prebuilt programs (rebuilt by setup.sh --build)
    src/            build scripts, maskfix sources, find-sites.py
    tools/          dxc (shader compiler), gnullvm-cc.sh (linker wrapper); preload/ Microsoft's d3dcompiler_47
docs/           README images and their generator
```

</details>

---

<details>
<summary><h2>Translation path</h2></summary>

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

</details>

---

<details>
<summary><h2>Licenses and credits</h2></summary>

larp is made by CNF: thanks to them for creating it and doing the heavy lifting; this repository only adds
what macOS needs on top.

`engine/larp/` is the official larp source of its release built from upstream commit 67a25de (pinned
2026-12-09), unchanged; the macOS layer's patches are applied to a copy when it is built. `engine/bin/`,
`config/options.ini` and `config/bindings.ini` come from the same release, without its Windows launcher and
setup scripts. That release's Windows setup downloads DLSS and FSR rather than shipping them; `engine/bin/dlss`
and `engine/bin/fsr` keep the earlier release's copies, the same versions it pins (`engine/bin/RUNTIME.txt`).

larp is GPL-3.0 (`LICENSE`); the patches and scripts here are under the same licence. larp builds on
[VIctory](https://github.com/Marvisak/VIctory) and [XCL](https://github.com/ivall/xcl). `engine/bin/` holds
redistributable runtime files of NVIDIA (DLSS), AMD (FidelityFX), SDL, Microsoft (D3D12 Agility SDK, MSVC
runtime) from larp's release packages; `engine/macos/tools/dxc` is Microsoft's DirectX Shader Compiler and
`engine/macos/preload/d3dcompiler_47.dll` Microsoft's HLSL compiler. The game is not included.

</details>

---
