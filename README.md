# Project AEGIS

A third-person armored-hero action game for Android, built with **Godot 4.4**.
The hero is an **original powered-armor suit, "AEGIS Mk-I"**. The project takes
general inspiration from the flying armored-hero genre, but it is not a copy of
any existing character. See [docs/CHARACTER_DIRECTION.md](docs/CHARACTER_DIRECTION.md).

## Current phase: 1 – Character Foundation

This phase contains only an empty test environment:

* A 2 km × 2 km flat ground. It uses a procedural grid with 1 m and 10 m lines and highlighted axes, and has infinite world-boundary collision.
* A procedural sky, a sun light with shadows, ACES tonemapping, light glow and distance fog.
* A third-person orbit camera with spring-arm collision, over-the-shoulder offset, touch/mouse/gamepad look and pinch/wheel zoom.
* Debug support: an FPS/draw-call/memory overlay with live watch values, a wireframe toggle, rig reset, logging and a headless test suite.
* A camera test rig, which is a 1.90 m scale marker used to drive the camera. It is **not** the character and will be removed when the hero is integrated.

There are no world, buildings, enemies, weapons or missions yet. That is intentional.

## Controls

| Action | Desktop | Touch (Android) |
|---|---|---|
| Move rig | WASD / arrows / left stick | Left joystick |
| Up / down | Space,E / Ctrl,Q | UP / DOWN buttons |
| Fast | Shift | – |
| Look | Mouse (click to capture, Esc to release), RMB drag, right stick | Drag on screen |
| Zoom | Mouse wheel | Pinch |
| Debug overlay | F3 | DBG |
| Wireframe | F4 | – |
| Reset | R | RESET |

## Running

```bash
godot --path .                                     # run the test environment
godot --headless --path . -s res://tests/run_tests.gd   # automated tests
```

## Android build

1. Install the Godot 4.4.1 export templates (Editor → Manage Export Templates).
2. Set the Android SDK path and a debug keystore in Editor Settings → Export → Android (JDK 17).
3. Run `godot --headless --path . --export-debug Android build/android/ProjectAEGIS-debug.apk`.

The app is landscape-only (sensor landscape), uses the Mobile renderer with ETC2/ASTC textures, targets arm64-v8a, and runs in immersive full-screen mode.

## Layout

```
assets/characters/aegis_mk1/{models,textures,materials,animations}  # future hero assets (.glb)
docs/            design & architecture docs
scenes/camera/   reusable third-person camera rig
scenes/test/     empty character test environment (main scene)
scenes/characters/  (future) hero scene
scripts/autoload/   InputSetup (bindings), DebugTools (log/watch/wireframe)
scripts/camera/  ThirdPersonCamera
scripts/debug/   overlay + temporary camera test rig
scripts/environment/  test environment controller
scripts/ui/      touch controls
shaders/         procedural grid ground
tests/           headless test runner
```
