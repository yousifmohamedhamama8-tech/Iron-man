# Hero Character Direction — "AEGIS Mk-I" (original design)

> Status: **NOT BUILT.** Phase 1 only got the project ready for the character
> (folders, camera pivot height, scale reference, import settings). No character
> mesh is in the project, and nothing in this repo should be read as a finished character.

## IP note (read first)

The project brief cites Iron Man Mark 85 as inspiration. That suit is a
copyrighted Marvel design, so this project **does not copy it**. Our hero is an
**original powered-armor suit** with its own name, silhouette and colors. We
use the general genre ideas (a full-body armored flying hero with a glowing
power core, palm emitters and boot thrusters), which nobody owns. We **avoid**
the recognizable Marvel traits: the faceplate shape and eye slits, the round
chest reactor, the red-and-gold color split, and Marvel naming and logos.
Concept art and models must be original work or properly licensed assets.

## Design pillars

| Element | AEGIS Mk-I spec |
|---|---|
| Palette | Graphite/gunmetal primary plating, burnt-copper secondary trim, cyan energy emissive (`#29E0FF`) |
| Silhouette | Angular and tactical. Broad layered pauldrons, a tapered waist, and fin-like back stabilizers |
| Helmet | One-piece crested helm with a narrow horizontal **visor band** (no separate faceplate eyes) |
| Chest core | **Hexagonal** power core set into a layered sternum plate |
| Hands | Palm **emitter ports** with segmented finger plates and a glow ring |
| Feet | Boot **thrusters** with vectoring nozzle petals and heat-tinted metal |
| Joints | Exposed actuator pistons at elbows and knees. Overlapping lamellar plates at the abdomen and fingers |
| Scale | 1.90 m tall in armor (matches the test-rig marker and the camera pivot at 1.6 m) |

## Production requirements (AAA-style, mobile-aware)

* **Mesh:** a high-poly sculpt baked down to a game mesh. LOD0 is about 40–60k tris (mobile hero budget), with LOD1 at about 20k and LOD2 at about 8k.
* **Materials:** PBR metal/rough. Separate texture sets for body, helmet and emissives. 2K ASTC on device, with 4K source files kept outside the repo.
* **Rig:** a humanoid skeleton compatible with Godot `SkeletonProfileHumanoid` (for retargeting), plus extra bones for the visor, thruster petals and back fins.
* **Animation:** idle, walk/run, takeoff, hover, flight, landing and palm-emitter pose. Mocap or keyframes, imported as glTF animation libraries.
* **Delivery format:** `.glb` (glTF 2.0) in `assets/characters/aegis_mk1/models/`.

## Realistic production paths

1. **Commission or author in DCC tools** (Blender/ZBrush/Substance). This gives the best quality and needs a 3D artist.
2. **License an original sci-fi armor asset** (for example from a marketplace), then kitbash and recolor it to the spec above. Check that the license allows commercial mobile use.
3. **Procedural blockout (dev only).** An in-engine armored blockout used to test rigging, the camera and materials. It must be labeled as a blockout and is never presented as final.

The AI tooling in this repo cannot sculpt or texture a AAA-quality character
on its own. Final art needs a human artist or a licensed asset.
