# Lebanon Driving Test Simulator

A browser 3D driving game for practising the Lebanese driving licence test. It includes the exam circuit, road-rule scenarios and timed theory tests. Plain JavaScript and Three.js (r170), with no build step.

## Run it

Browsers block ES modules opened from `file://`, so serve the folder first:

```powershell
python tools/serve.py
```

Then open http://localhost:8080. The game needs internet because Three.js loads from a CDN.

Graphics: **⚙ Graphics** in the menu (or the pause screen) has the Low / Medium / High / Ultra presets plus individual toggles: resolution, anti-aliasing, shadows, ambient occlusion, bloom, textures, sky lighting, real car models, street details, draw distance and an FPS counter. Use Low for Intel integrated graphics, and High or Ultra for a gaming GPU such as an RTX 3050.

## Controls

| Key | Action |
|---|---|
| W / ↑ | Accelerate (the automatic gearbox also creeps in D/R) |
| S / ↓ | Brake |
| A D / ← → | Steer |
| 1 2 3 4 | Gear P R N D |
| Space | Handbrake |
| I | Engine on/off (hold the brake, gear in P) |
| Q / E | Left / right indicator |
| H | Hazards |
| B | Seatbelt |
| L / K | Headlights / high beam |
| M | Mirror check (shows the rear view) |
| Z / X (hold) | Left / right shoulder (blind-spot) check |
| C | Camera: chase / driver / top-down |
| Tab | Cockpit checklist (inspect, seat, mirrors, wheel, belt, dashboard) |
| Esc | Pause |

Change any key in `src/config.js` → `KEYS`.

## What's inside

- **Final exam**: the full circuit from the YallaDrive procedure, in 7 stages, scored out of 20 with the official deduction marks. You pass at 10. Hitting a cone, crossing a line, crossing the pedestrian stop line, a collision, or moving before the examiner's signal ends the exam on the spot.
- **Exam stages 1–6**: practise each stage on its own.
- **Road scenarios**: traffic lights, a STOP-sign hill start, roundabout priority, a school zone with children crossing, an ambulance behind you, a night drive, a highway merge with the 2-second rule, and a tyre burst at speed. Pop-up instructor questions run during the drives.
- **Timed tests**: the theory exam (30 questions, 15 min, pass at 24), a Show Me / Tell Me drill, and a 60-second sign sprint.

## Where to edit things

| Want to change… | File |
|---|---|
| Keys, graphics presets, pass marks | `src/config.js` |
| Rendering, sky, post-effects, textures | `src/gfx.js` |
| Cars (size, power, model file and fixes) | `src/cars.js` → `CARS` |
| Deduction marks and texts | `src/score.js` → `MARKS` |
| Exam stage logic (what each stage checks) | `src/stages.js` |
| Road rules (speeding, red lights, STOP, zebra, wrong side…) | `src/rules.js` |
| Scenarios list, spawn points, routes, events | `src/scenarios.js` |
| Circuit layout (all coordinates in `C`) | `src/maps/circuit.js` |
| Town / highway layouts | `src/maps/town.js`, `src/maps/highway.js` |
| Questions (theory, Show Me / Tell Me) | `src/data/questions.js` |
| Road signs (drawn in code) | `src/signs.js` |
| HUD, menus, quiz screens | `src/hud.js`, `src/ui.js`, `styles.css` |
| Car physics | `src/vehicle.js` |
| AI traffic, traffic lights, pedestrians | `src/traffic.js` |

Coordinates: x = east, z = south, heading 0° = south, 90° = east, 180° = north, 270° = west.

Debugging: `app` is available in the browser console. For example, `app.start('final')` starts a scenario and `app.session.player` is your car.

## Car models

The cars are free Sketchfab models (authors and licences in [CREDITS.md](CREDITS.md)). To add or replace one:

1. Download the model as **glTF Binary (.glb)** into `assets/cars/`.
2. Add it to `MODELS` in `tools/optimize_cars.py`, then run `python tools/optimize_cars.py`. This writes a game-ready copy with smaller textures to `assets/cars/game/<id>.glb` and leaves the original untouched.
3. Add or edit its entry in `CARS` in `src/cars.js`.
4. Open http://localhost:8080/viewer.html?car=<id> to check it. You get a side view and a top view, the yellow physics box, and the wheels it detected.

Options on a `CARS` entry:

| Option | What it does |
|---|---|
| `paint` | Regex for the body-paint material, so AI copies get random colours. `false` keeps the model's own colours. |
| `modelRotY: 180` | Turns a model that faces backwards. |
| `hide` | Regex of part names to remove (showcase extras, alternative bumpers…). |
| `wheelTemplate` | For models that ship a single wheel: copies it to 4 positions. |
| `matColors` | Overrides a material's colour, metalness and roughness. |
| `autoColor` | For untextured models: darkens the window band and the tyres automatically. |
| `lift` | For models without wheels: raises the body onto the game's own wheels. |
| `heavy: true` | Keeps the model out of AI traffic except on the Ultra preset. |

The loader also removes ground or shadow planes and parts placed far from the car, merges parts by material (much faster), stands the car on its tyres, and makes untextured white tyres black.

## Asset credits

See [CREDITS.md](CREDITS.md).

## Notes

The theory questions are original practice questions on general and Lebanese road rules. The Show Me / Tell Me topics and the exam procedure follow yalladriveapp.com. This is a practice tool, not official material.

## Continue on another computer

The playable game is the Godot project in `godot/` (the browser version in this folder is the older prototype).

1. Install the tools:
   ```powershell
   winget install GodotEngine.GodotEngine
   winget install BlenderFoundation.Blender
   ```
   Godot 4.7 is needed. Blender (5.x) is only needed to re-prepare cars or people.
2. Clone and open:
   ```powershell
   git clone https://github.com/HyperJAK/lebanon-driving-test.git
   ```
   Open `lebanon-driving-test/godot` in Godot (Import → `project.godot`) and press F5. The first open takes a few minutes while Godot imports the assets.
3. If the Godot or Blender install path differs, edit `godot/tools/godot_path.sh` (only used by the test scripts).

Not in the repo, to keep it small (re-download only if you need them):
- the original Sketchfab car files (links in `CREDITS.md`). The game already has its optimised copies.
- the Quaternius character packs (`godot/assets/people/`). The game already has its converted people in `godot/assets/peds/`.
