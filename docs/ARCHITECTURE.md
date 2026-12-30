# Architecture & Engine Choice

## Why Godot 4.4 (Mobile renderer)

| Criterion | Godot 4.4 | Unity 6 | Unreal 5 |
|---|---|---|---|
| Android export | Built in, one-click APK/AAB | Yes | Yes, but heavy and high-end focused |
| License / cost | MIT, no fees or royalties | Seat licences | Royalty after a revenue threshold |
| Headless CLI build & test | Yes (`--headless`, `-s` scripts) | Requires licence activation | Very heavy toolchain |
| Mobile 3D quality | Vulkan Mobile renderer, PBR, shadows, glow, GLES3 fallback | Strong | Strongest, but costly on mid-range phones |
| Character pipeline | glTF 2.0 first-class, humanoid retargeting, AnimationTree | FBX/humanoid | FBX/MetaHuman |
| Text-based, diffable project | Yes (`.tscn`/`.gd`) | Partially (YAML) | No (binary `.uasset`) |

Godot gives us a fully reproducible, text-based project that can be built and
tested from the command line (CI-friendly), with no licence gate, and with a
renderer designed for phones. The main trade-off versus Unreal is less
out-of-the-box high-end fidelity. We offset that with good art, baked detail
and LODs, which suits a mobile AAA-style target anyway.

## Runtime structure

```
TestEnvironment (Node3D, test_environment.gd)
├─ WorldEnvironment   procedural sky, ACES tonemap, glow, fog
├─ Sun                DirectionalLight3D + shadows
├─ Ground             StaticBody3D: 2 km grid PlaneMesh + WorldBoundary collision (layer 1)
├─ CameraTestRig      temporary scale marker that drives the camera (to be replaced by the hero)
├─ ThirdPersonCamera  instance of scenes/camera/third_person_camera.tscn
├─ DebugOverlay       CanvasLayer HUD
└─ TouchControls      joystick + buttons (mobile only)
Autoloads: InputSetup (input map), DebugTools (log / watch / wireframe / overlay state)
```

### Integration contract for the hero (next phase)
* The hero scene goes in `scenes/characters/`. It should be a `CharacterBody3D` on physics layer 2 ("player").
* Swap `CameraTestRig` for the hero and assign `ThirdPersonCamera.target = hero`.
* For camera-relative movement, use `ThirdPersonCamera.get_flat_forward()` and `get_flat_right()`.
* The camera's spring arm collides with layers 1 and 3 (world and camera blockers), so it never clips into the hero.

## Physics layers
1 `world` · 2 `player` · 3 `camera_blockers`
