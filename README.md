# MegaPet

A macOS desktop pet starring Mega the British Shorthair. Mega lives on
your Dock, strolls along its top edge, naps, stretches, and jumps onto
your active windows when you click him. Drag him back to the Dock to
settle him down.

![Mega the cat](build/cartoon_src/all_17.jpg)

## What it does

- **Lives on the Dock** — walks back and forth along the Dock's top edge,
  sits down, sleeps, occasionally yawns or paws at the air.
- **Click to jump** — clicking Mega launches him in a 4-phase animation
  (alert → crouch → arc → land) onto the title bar of your frontmost
  window. He'll wander along it and sometimes hop to other windows.
- **Drag to recall** — drag Mega anywhere with the mouse. Drop him on
  the Dock to send him home; drop him on another window to perch him
  there; drop him in empty space and he'll drift back to the Dock.
- **Settings window** — clicking Mega's Dock icon while the app is
  running opens a small panel for speed, auto-hop, and quit.
- **Real animation, not a moving image** — 17 hand-drawn cartoon
  sprites (4-frame walk cycle, multiple sit variants for blinking and
  flair, sleep + breathing, dedicated jump-crouch/air/land frames,
  yawn, stretch, paw-up, meow, held).

## Quick start

Requires macOS 14+ and the Xcode Command Line Tools (`xcode-select
--install`). Full Xcode is **not** required — the build is plain
`swiftc` + a hand-rolled `.app` bundle.

```sh
./build.sh build    # produces ./MegaPet.app
./build.sh run      # build, then launch
./build.sh test     # build + run the unit tests (74 cases)
./build.sh clean    # remove built artifacts
open MegaPet.app    # launch the built app
```

The first launch may show a Gatekeeper warning since the bundle is
ad-hoc-signed locally. Right-click → Open the first time, then it'll
launch normally afterward.

## Project layout

```
Sources/                    Swift source for the app
  main.swift                NSApplication entry point
  AppDelegate.swift         lifecycle, settings window dispatch
  PetController.swift       state machine + animation loop
  PetView.swift             NSView host that renders the sprite
  PetWindow.swift           transparent always-on-top NSWindow
  CartoonCat.swift          loads sprites, picks frame per pose
  Geometry.swift            pure helpers (Dock area, jump phase, drag drop)
  WindowTracker.swift       enumerates other apps' windows
  SettingsWindowController.swift
Tests/                      MiniTest cases (74 of them)
Resources/                  Bundled assets
  Sprites/                  17 cartoon PNGs of Mega
  AppIcon.icns
  Info.plist
tools/                      Build-time + dev utilities
  extract_sprites.swift     Vision foreground mask → transparent PNG
  split_grid.swift          Splits a multi-cat grid into individual sprites
  generate_icon.swift       Builds an .icns from a single source image
  render_poses.swift        Renders all poses to a grid for QA
  smoke_test.sh             Launches the .app and checks behaviour
build/cartoon_src/          Source cartoon images (canonical art)
build.sh                    The whole build pipeline
```

## How it works

- **Sprite anchoring.** Each pose has a `footprint(for:)` rectangle
  centered at `x = 0` with `y = 0` at Mega's feet. The host window is
  resized and repositioned every frame so the cat's feet sit on the
  Dock's top edge regardless of which pose is current.
- **Dock detection.** On modern macOS the visible Dock bar is *not*
  reliably enumerated by `CGWindowListCopyWindowInfo`. Instead we
  derive the Dock's rect from `NSScreen.visibleFrame` — whichever edge
  is missing from the visible frame is the Dock.
- **Multi-monitor.** Mega is anchored to the menu-bar screen
  (`NSScreen.screens.first(where: { $0.frame.origin == .zero })`),
  *not* `NSScreen.main`, which follows the cursor and would teleport
  the pet between displays.
- **Movement rule.** Only `.dockWalking`, `.onWindow` walking, and
  the arc phase of jumps mutate `feet`. Every other pose — including
  the wake-up sequence, idle flairs, and pre/post-jump phases — holds
  position. Tested.
- **Window tracking.** The pet jumps onto whichever window is
  frontmost (lowest layer in `CGWindowListCopyWindowInfo`); we
  automatically follow if the window moves and re-target if it closes.

## Adding new poses

The art pipeline is image-driven, not procedural. To add a new pose:

1. Draw Mega in the same style on a uniform background (white or
   solid grey both work — Vision keys it out automatically). Same
   character size as existing frames; facing right unless the pose is
   inherently front-facing (sit, sleep, held, meow).
2. Drop the file under `build/cartoon_src/`.
3. Run `swift tools/extract_sprites.swift <path> Resources/Sprites/<name>.png 200 0`
   to lift Mega out and write a transparent PNG.
4. Add a case to `CatPose` in `Sources/CartoonCat.swift`, give it a
   `footprint`, and map it in `sprite(for:)`.
5. Drive the new pose from `PetController` wherever it should appear.
6. Rebuild: `./build.sh build`.

If you have many poses on a single sheet, use
`tools/split_grid.swift` instead — it auto-detects each instance via
Vision's foreground-instance mask and saves them in reading order
under names you supply.

## Tests

74 tests live under `Tests/`, run via `./build.sh test`. They use a
bundled `MiniTest` framework (XCTest doesn't ship with Command Line
Tools). Coverage is concentrated in:

- `Geometry` — the pure helpers (coordinate conversion, Dock area
  derivation, jump-phase classification, drag-drop classification,
  jump arc parametric position).
- `CartoonCat` — footprint invariants for all 12 poses, draw smoke
  test, `CatState` defaults.
- `PetView` — pose acceptance, sprite-size mirroring, hit-test edges.
- `PetController` — construction, settings, window properties, mode
  defaults.

There's also a behavioural smoke test:

```sh
./tools/smoke_test.sh
```

It launches the built bundle, watches it for ~10 seconds, and
verifies it's alive and animating.

## Built with

- Swift 6.x via the macOS Command Line Tools (`swiftc` only — no
  Xcode project, no Package.swift).
- AppKit for windowing, CoreGraphics for drawing, Vision for the
  sprite-extraction pipeline.
- Hand-drawn art of [Mega](build/cartoon_src/all_17.jpg).

## License

No license declared yet. Treat as all-rights-reserved.
