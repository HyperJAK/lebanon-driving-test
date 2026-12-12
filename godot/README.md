# Lebanon Driving Test: Godot version

This is the Godot 4.7 version of the game, with GTA-style vehicle physics and a world built from real Lebanese map data. The browser version in the parent folder stays as the reference for the exam rules and scenarios that still need porting.

## Run

Open this folder in Godot 4.7 and press F5. From a terminal:

```powershell
& "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64.exe" --path .
```

The game opens on the **main menu** (`scenes/main_menu.tscn`):
- car picker with a turntable
- **Final exam** on the circuit, plus the 6 **exam stage** drills
- **Real roads · Dekwaneh**: free drive, traffic lights and turns, STOP-sign hill start, zebra crossing with a 30 zone, ambulance behind you, night drive, highway merge with the 2-second rule, tyre burst
- **Timed tests**: theory exam (30 questions, 15 min), Show Me / Tell Me, sign sprint
- **Exam guide**: the full procedure and every deduction, from the YallaDrive pages
- **Settings**: steering feel, pedals, grip, assist, camera, seat position, mirrors. Also in the pause menu.
- graphics presets

Dev scenes: `scenes/test_drive.tscn` (tuning track) and `scenes/town_drive.tscn` (bare free drive).

Scripted checks: `--path . res://scenes/drive.tscn -- --autotest --scenario lights --car sedan` runs a short autopilot drive. Quizzes answer themselves, telemetry and deductions are printed, and screenshots go to `tools/shots/`. To screenshot the menu, run `-- --autotest` alone.

Controls: W/S gas and brake · A/D turn the steering wheel · 1 2 3 4 for P R N D · Space handbrake · I engine · Q/E indicators · H hazards · L/K lights · B belt · M mirrors · Z/X shoulder checks · C camera · mouse to look around, wheel to zoom, middle click to recentre · Tab cockpit checklist · R reset car · F1 show or hide the key list · Esc pause and settings. A gamepad works too: triggers for pedals, left stick to steer, right stick to look, A for handbrake.

By default A/D turn the steering wheel gradually and it self-centres when you let go, faster at speed, like Truck Simulator. Set the speeds, or switch to "direct" arcade steering, in Settings.

Extra autotest flags: `--cam 1` (driver's seat), `--yaw 1.5` (look sideways), `--at stop|light|zebra` (park in front of that road feature for a screenshot).

## Tests

These drive the game by pressing the same keys as a player, so they check the rules, the traffic and the car together. They never write your settings or best scores. `$G` stands for the Godot console program.

| Check | Command |
|---|---|
| Full exam with every car | `$G --headless --fixed-fps 60 --path . res://tools/tests/exam_bot.tscn -- --cars all` |
| One mistake at a time: do exactly the right marks come off? | the same with `-- --check 1` |
| All road scenarios | `... res://tools/tests/town_bot.tscn -- --car sclass` |
| Traffic: crashes, red lights, STOP, jumps, people hit | `... res://tools/tests/traffic_check.tscn -- --minutes 6 --v 1 --seed 3` |
| Handling, brakes, gearbox of every car | `... res://tools/tests/car_check.tscn` |
| Frame rate on a real drive | `$G --path . --resolution 1920x1080 res://tools/tests/town_bot.tscn -- --scenario night --fps 1 --preset high --cam 1` |
| Switching between scenarios, with memory use | `... res://tools/tests/town_bot.tscn -- --quick 3 --scenario school,ambulance,night,lights` |

Try a few seeds after changing `world/traffic.gd`: rare situations only show up in some of them. `--trace 1` (town bot) and `--trace 165,166` (traffic check, road numbers) print what every car is doing. Check the exit code as well: Godot stops without a message when it crashes (code 139 in Git Bash). Sounds computed while they play must use `Sfx.generator()`, see the note there.

## Exam & scenarios

| Part | File |
|---|---|
| Deduction marks, signs, questions | `data/marks.json`, `data/signs.json`, `data/questions.json` |
| Scorecard (20 minus marks, pass at 10) | `scripts/exam/score.gd` |
| The 7 exam stages, step by step | `scripts/exam/stages.gd` |
| Continuous rules (circuit lines and cones, speeding, red lights, STOP, zebras, wrong side, indicators, give way, night lights, 2-second gap) | `scripts/exam/rules.gd` |
| Scenario list, spawns, routes, events | `scripts/exam/scenarios.gd` |
| Exam circuit layout (all coordinates in `C`) | `world/circuit_world.gd` |
| Traffic lights, STOP signs, zebras and pedestrians, AI cars, routes, speed limits (all derived from the map data) | `world/traffic.gd` |
| HUD, quiz, menus, results | `scripts/ui/*.gd` |

To add a road scenario, copy an entry in `Scenarios.list()`. A `place` function picks the spawn from real map features (`_place_before(s, "light", 110)` and similar), and `steps` builds the instructions. `_route_steps()` turns a turn list into a route with turn-by-turn prompts.

## How it's built

| Part | File | Notes |
|---|---|---|
| Car physics | `scripts/vehicle.gd` | Raycast suspension per wheel, Pacejka-style tyre grip with a friction circle, anti-roll bars, weight transfer, torque curve, automatic gearbox with creep, handbrake drift, synthesized engine sound. Tuning values are in `TUNE`. |
| Car specs | `data/cars.json` | Mass, power, torque, gear ratios, drivetrain, size. |
| Car models | `tools/blender/prepare_car.py` + `cars_blender.json` | Blender (headless) turns raw downloads into `BODY` plus `WHEEL_FL/FR/RL/RR` at real size, with `PAINT`, `GLASS` and `TAIL_LIGHT` materials. |
| Map data | `tools/map/build_map.py` | Takes OpenStreetMap plus elevation tiles and writes `world/maps/<area>/map.json` and `height.bin`. Flattens the terrain under roads and gives untagged buildings Lebanese apartment heights. |
| World builder | `world/osm_world.gd`, `world/building.gdshader` | Builds terrain, roads, markings, kerbed sidewalks, buildings with windows, shopfronts, balconies and water tanks, trees, lamps, and all collisions. |
| Road surfaces | `world/shaders/road.gdshader`, `paint.gdshader`, `kerb.gdshader`, `ground.gdshader`, `world/road_paint.gd` | Worn, patched asphalt with tyre tracks, chipped paint, black-and-white kerbs on main roads, dry ground. STOP lettering, stop bars and zebras are decals, so they lie on slopes. |
| Street life | `world/street_details.gd`, `world/pedestrians.gd`, `tools/blender/prepare_people.py` | Cars parked half on the kerb, overhead cables and poles, olive and pine trees and bushes on open ground, animated people (Quaternius CC0 models, 11 street outfits with random skin tones) walking the sidewalks. Traffic and people are only moved where the player can't see. |
| Cameras and mirrors | `scripts/chase_camera.gd`, `scripts/mirrors.gd` | Mouse-orbit chase cam, driver's head with free look and g-force lean. Each mirror is a real reflection: its camera sits where your eye would be behind the glass. |
| Cabin | `scripts/cabin.gd`, `scripts/instrument_face.gd`, `scripts/sfx.gd` | Steering wheel, gear lever and mirror glass are cut out of the car model and move; the instruments are a live screen; lever, buckle, indicator and horn sounds are made in code. Everything per car is in `data/cars.json` under `cabin`, explained at the top of `cabin.gd`. |
| Lights | `scripts/vehicle.gd` (`_build_lights`) | Dipped beam with a real cut-off, main beam, lamps at the places given in `lamps` (`cars.json`). The strong beams only light the ground layer (`OsmWorld.GROUND_LAYER`), a soft one lights everything else. Lebanese number plates come from `plates`. |
| Light cars | `tools/cars/build_lite.gd`, `world/shaders/car_lite.gdshader` | Traffic and parked cars use baked versions with one material (`assets/cars/lite`). Run the tool again after changing a car model. |
| Repaired cars | `tools/cars/build_cars.gd` | Rebuilds the pickup, taxi and SUV, which the Blender step gets wrong. |
| Traffic | `world/traffic.gd` (`AICar`) | Cars choose their way through the next two junctions, claim that path before they enter, give way to you and to the ambulance, and brake for lines, bends, cars and people on the way. Where two roads run together at a shallow angle they wait further back (`setback`). |
| Look | `scripts/world_setup.gd`, `scripts/settings.gd` | HDRI sky, AgX tonemapping, shadows, SSAO, SSR, glow, fog. Presets run from Low (Intel) to Ultra (RTX). |

### Add another area

This is how the map grows toward a whole-Lebanon open world.

```powershell
curl.exe -o world/source/AREA.osm "https://api.openstreetmap.org/api/0.6/map?bbox=WEST,SOUTH,EAST,NORTH"
```

Download the elevation tiles that cover the area into `world/source/` (see how the Dekwaneh tiles were fetched), then run:

```powershell
python tools/map/build_map.py world/source/AREA.osm world/maps/AREA
```

### Add a car

1. Put the `.glb` in `../assets/cars/`.
2. Optimise it with `python ../tools/optimize_cars.py`.
3. Add an entry to `tools/blender/cars_blender.json`, then run:

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup --python tools/blender/prepare_car.py -- ../assets/cars/game assets/cars CAR_ID
```

4. Add its specs to `data/cars.json`, with `cabin`, `lamps` and `plates` (copy a similar car and adjust).
5. Bake its light version: `--headless --path . --script res://tools/cars/build_lite.gd -- CAR_ID`

## Credits

Map data © OpenStreetMap contributors (ODbL). Elevation from AWS Terrain Tiles. Textures and skies from Poly Haven (CC0). Car models: see `../CREDITS.md`.
