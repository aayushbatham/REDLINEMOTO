# Redline Moto

Realistic first-person motorcycle riding simulator for Roblox.
Project tracking lives in Notion ("Redline Moto — Development HQ").

## Layout

```
default.project.json   Rojo project: maps src/ into the Roblox place
rokit.toml             pinned toolchain (Rojo 7.7.1)
src/
  shared/   -> ReplicatedStorage.Shared                  (ModuleScripts used by server + client)
  server/   -> ServerScriptService.Server                (init.server.luau = server entry point)
  client/   -> StarterPlayer.StarterPlayerScripts.Client (init.client.luau = client entry point)
tools/blender/
  rlm_roblox_bake.py   Blender -> Roblox bike pipeline (group, decimate, single UV, bake PBR, export)
assets/
  source/   read-only original downloads (git-ignored)
  blender/  working .blend files (git-ignored until Git LFS is set up)
  export/   generated GLB, PNG maps and rig.json (git-ignored, reproducible)
docs/
```

Every service in `default.project.json` sets `$ignoreUnknownInstances`, so syncing never deletes
models or other content built directly in Studio (e.g. the imported bike).

## Script workflow (Rojo)

1. `rokit install` (installs the pinned Rojo)
2. `rojo plugin install` (once; restart Studio)
3. `rojo serve`, then in Studio: Plugins > Rojo > Connect
4. Edit `.luau` files in `src/`; changes sync live into the open place.

File naming: `Name.luau` = ModuleScript, `Name.server.luau` = Script, `Name.client.luau` = LocalScript,
`init.*.luau` makes the folder itself that script.

## Controls

| Action | Keyboard | Gamepad |
|---|---|---|
| Get on / off the bike | F (prompt) | X |
| Throttle / brake (both, front biased) | W / S | RT / LT |
| Rear brake | Space | B |
| Lean | A / D | left stick |
| Gear up / down | E / Q | RB / LB |
| Automatic gearbox, ABS/TC | T, G | D-pad up, down |
| Recover after a crash | R | D-pad left |
| Start / stop the engine (stop only when nearly still) | Shift + I (or I) | Left stick click |
| Exhaust loudness: stock / sport / race | B | D-pad right |
| Zoom (hold) | Right mouse | Right stick click |
| Duck behind the screen (hold, riding) | Shift | A |
| Sprint (hold, on foot) | Shift | Left stick click |
| Third person: swap shoulder | C | |
| Free / lock the mouse | Left Alt or M | |
| Developer menu: time of day, weather, wind, lightning | P | |
| First / third person | V | Select |
| Helmet on / off (only when stopped while riding) | H | Y |

Holding S again once stopped walks the bike backwards.

## Riding code

```
shared/Config/BikeConfig    bike data sheet, rig geometry, camera tuning
shared/Bike/BikeDynamics    pure physics model (SI units, no Instances; testable headless)
shared/Bike/BikeFrame       bike frame maths and joint posing
server/BikeRig              builds the rig from any model tagged "RedlineBike" with the RLM_* parts
server/BikeService          mount / dismount, network ownership, telemetry relay, sanity checks
client/Bike/*               input, simulation loop, world contact, rider pose, camera, readout
```

The rider's client simulates the bike and owns the physics body; other clients animate it from attributes.
`Workspace.RLM_TestTrack` is a temporary straight test road, to be removed when the highway exists.

## Engine audio

`python -I tools/audio/make_engine_sounds.py` writes two audio files and a preview ride to `assets/export/audio`
and regenerates `shared/Config/EngineSoundData` (clip positions). Upload the two files and put their asset ids in
`shared/Config/SoundConfig`. `client/Audio/EngineAudio` mixes them (engine, starter, gear clicks and
speed-dependent wind; exhaust pops are deliberately not played). To re-render without changing which clips the game expects, add `--data <other path>`.

## Graphics

`shared/Config/GraphicsConfig` holds the look: `client/Graphics/{Scenery, Grain}` (lighting, atmosphere,
bloom, colour grade, clouds, ground, film grain by t003z) and `client/Camera/Focus` driving
`client/ThirdParty/RealisticDOF` (catinsurance's depth of field). Grain needs Experience Settings >
Security > Allow Mesh / Image APIs, otherwise a simpler built-in texture is used. The place
uses `Lighting.LightingStyle = Realistic` (saved in the place). Roblox does not support custom shaders.

Speed: `client/Camera/SpeedFeel` (wider view, vibration, head tuck), `client/Graphics/MotionBlur` and
`client/World/Roadside` (visual-only scenery along the test track). All tuned in `GraphicsConfig`.

## Road

`shared/Config/WorldConfig`: street lamps (`client/World/Roadside`) and a 1.4 km tunnel
(`server/TunnelService`, `client/World/Tunnel`). `client/Audio/Acoustics` adds the tunnel echo and reverb.

## Weather

`shared/Config/WeatherConfig`; `server/WeatherService` holds the state, `client/Weather/*` draws it (sky and
wet road, falling rain, visor droplets, rain sound and lightning). Wet roads reduce tyre grip. Wheelies come
from snapping the throttle open in 1st or 2nd (`BikeConfig.spec.wheelie`).

## Bike asset pipeline (Blender)

In Blender with `assets/blender/cbr650r_prep.blend` open:

```python
exec(open(r"F:/Work/Redline Moto/tools/blender/rlm_roblox_bake.py").read())
build_all()   # decimated, single-UV parts in collection RLM_Low (high-poly in RLM_Bike is untouched)
bake_all()    # Color / Normal / Roughness / Metalness PNGs -> assets/export/cbr650r/textures
export_all()  # RedlineBike_CBR650R.glb + rig.json (pivots, steering axis)
```

Roblox limits it targets: 20,000 triangles per mesh, one UV set (0..1), one material per MeshPart.
