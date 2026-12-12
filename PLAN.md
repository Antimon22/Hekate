# Shadowfeel — Plan: Night Field Prototype

**Goal of this phase:** a moonlit field of tall grass at night, with a character you can play in first or third person who runs and jumps, and grass that reacts. The architecture has to make wilder effects easy to add later.

**Environment:** Godot 4.7.2 (`D:\Projects\Godot\Godot_v4.7.2-stable_win64.exe`), Blender 5.3 (driven through MCP). Hardware: RTX 5070 Ti, Ryzen 7 9800X3D.
**Renderer:** Forward+ (it has volumetric fog, compositor effects and the full shader feature set).
**Target:** 60+ fps at 1440p with the grass dense to the horizon. 120 fps is the stretch goal.

---

## Status (2026-12-09)

- **Done:** M0 skeleton, M1 terrain + player, M2 night sky, M3 grass.
- **Character v2 done:** Quaternius Universal Animation Library mannequin and clips (CC0, `art/animations/ual/`), styled as the shadow figure (`player/shadow_body.gdshader`, `player/character_look.gd`). Player speeds match the clips' measured speeds (jog 5.36, sprint 8.25 m/s), so the feet don't slide. The old procedural character (`tools/blender/make_character.py`, `art/character/shadow_walker.glb`) is kept as a fallback.
- **Crouch, wind, plants done:** hold Ctrl/C to sneak (Crouch_Idle/Crouch_Fwd). Wind strength/direction drift slowly (`autoload/fx.gd`, Wind group). Rush clumps with cattails and four real meadow flower species (oxeye daisy, yarrow, harebell, buttercup) in their own zones of shared meadow drifts (`worlds/shadow/grass/plant_field.gd`, `plant_mesh.gd`, `plants.gdshader`), reusing the grass tile system; grass is shorter inside the meadows. `--shots` also renders a flower close-up (17_macro). Game starts in first person.
- **Grass mix and ground layer done:** grass blades vary in width/tint by patch, with ~14% dead straw blades (more in dry areas). Seed grasses (drooping panicle plumes, timothy spikes) in broad stands; ground cover (clover, plantain, dock leaves, fallen thatch) out to ~18 m; a dense short Undergrowth sward (GrassField profile 1, 0.5 m) fills the base out to ~40 m; dark green floor with thatch fibres and moss. `--shots` adds 19_ground.
- **Anti-aliasing and night look done:** blades never get thinner than ~1 px and get rougher with distance (less shimmer); F7 cycles AA modes (default TAA + MSAA 2x; also MSAA 4x, +SMAA, FSR2, off) and F3 shows the mode. `worlds/shadow/post/night_grade.gdshader` fades colour toward blue-grey in dark areas (rod vision); eye adaptation via CameraAttributesPractical (shadow.gd, "Night look" group); stars wash out near the moon; soft moon sheen along grass blades. GPU about 9.4 ms.
- **Wind waves done:** `fx_wind_wave()` in fx_common: long bands across the wind rolling downwind (3–9 m/s with strength; `wave_speed_*` on FX). Grass leans and turns lighter and more silvery on a crest; flowers ride the same waves. `--shots` adds 20_wave_a/b/c (0.4 s apart). GPU about 11.5 ms with TAA.
- **Trails done (M4):** `worlds/shadow/interaction/trail_map.gd` (FX.trail) keeps a 64 m / 512 px map around the player on the GPU (SubViewport + nested copy of last frame, fixed output texture = `fx_interact_map`). The body parts a 0.8 m strip (0.95 sprint, 0.65 crouch), hard landings flatten a ring (`stamp_ring()` for any effect); everything recovers over 25 s. Grass and flowers lie down along it (`fx_trail()` in fx_common). `--shots` adds 21_trail_a/b and 21_trail_map.png. No measurable GPU cost.
- **Sound done (procedural):** `tools/gen_audio.gd` synthesises all sounds into `worlds/shadow/audio/gen/` (wind body/howl, grass rustle/brush, three field crickets + trill, distant chorus, owl, grass footsteps, landing). `worlds/shadow/audio/night_audio.gd` (added by shadow.gd) drives them live from FX: wind loudness/low-pass/howl follow strength + gust + waves at the listener and pan toward where the wind comes from; four grass sources around the listener follow the wave at their spot; 3D crickets go quiet near the player; owl calls far off with reverb; footsteps (low heel/toe thud) are switched off for now (`footsteps` export) after several versions did not sound right. `--listen=<file.wav>` records a scripted 32 s scene and prints loudness per second. FX has CPU copies `wind_gust_at()` / `wind_wave_at()`.
- **Grass changed from the original design:** camera-following tiles share one MultiMesh per LOD, and the shader derives every blade from its world cell. Measured: 2.3 M blade slots, **3.4 ms GPU per frame** in total at 1080p.
- **Beetles (F2) done:** `tools/blender/make_beetle.py` + `beetle_materials.py` build a rigged, textured 8 cm ground beetle (`worlds/shadow/art/beetle/beetle.glb`, 32 bones; idle/walk/fly/open_shell; baked 2K colour, ORM and normal maps). `worlds/shadow/fx/beetle_swarm.gd` (made by shadow.gd at load) pours 1000 per F2 in front of the player: about 30% open their wings mid-fall and fly off, the rest bounce, some kick on their backs and flip, then scurry into the grass and vanish (20% take off later). Pose meshes are baked once (rest + 6 walk + 4 wing-beat frames, plus auto-LOD copies past 6 m) and drawn as one MultiMesh per pose. About 2.5–4.5 ms CPU per 1000 alive; cap 3000. `-- --beetles=<dir>` takes test shots (40_beetles_*).
- **Fireflies done:** `worlds/shadow/fx/firefly_swarm.gd` (made by shadow.gd) keeps ~22 groups of 8–28 fireflies spread over the whole map (best-candidate placement, ~110 m apart, filled at load with staggered ages; dying groups are replaced every 3–9 s) plus up to 2 groups 7–38 m from the player. Groups live 45–140 s and fade in/out; groups past 70 m simulate at quarter rate; ~0.9 ms CPU for ~450 flies. Bodies are the beetle fly poses (`BeetleSwarm.pose_meshes()`) at 0.24 scale, drawn only within 14 m; each has an additive glow dot on its tail (`firefly_glow.gdshader`, stays ≥ ~1 px far away). Flashes start out of step and slowly sync per group (Kuramoto-style). One shadowless OmniLight per group follows the flashes. no measurable GPU cost. `-- --fireflies=<dir>` takes test shots (45_fireflies_*); add `--nolights` to compare without the group lights.
- **First-person hands done:** `tools/blender/make_hands.py` sculpts realistic hands + forearms as one signed distance field (smooth-blended finger tubes with knuckles and pads, palm, thenar/hypothenar, web, tendons, nail plates; meshed with Blender's bundled OpenVDB), bakes a procedural skin shader (creases, palm lines, veins, fingerprints, nails, pores) onto a ~10.6k-face low mesh (2K colour/ORM/normal), rigs forearm > hand > 3 bones per digit, mirrors for the right hand → `art/hands/hands.glb`. `player/fp_hands.gd` (under the camera) poses the bones procedurally: **F3** (pad X) lifts both hands with their backs to you, then rolls them inward until the palms face you; F3 again lowers them. Skin uses Godot SSS + faint backlight. Debug overlay moved to **F4**. `-- --hands=<dir>` takes test shots (24_hands_*).
- **Next:** M5 polish (hills and horizon, landmarks, ground mist).

## 1. Core design idea: one shared "effect bus"

Every crazy effect we add later will want to know the same things: where the player is, where something disturbed the world, the wind, the time, the moon's direction. If every shader got its own copies, each new effect would mean rewiring old ones.

So the project uses **global shader uniforms**. Godot supports these through `project.godot` and `RenderingServer.global_shader_parameter_set`. One autoload script (`FX`) owns them and updates them every frame:

| Global uniform | Type | Used by |
|---|---|---|
| `fx_time` | float | everything that animates |
| `fx_player_pos` | vec3 | grass, fog, future effects |
| `fx_player_vel` | vec3 | grass push direction, motion trails |
| `fx_wind_dir` / `fx_wind_strength` | vec2 / float | grass, particles, fog |
| `fx_wind_noise` | sampler2D | grass, foliage |
| `fx_moon_dir` / `fx_moon_color` | vec3 / color | sky, grass rim light, water later |
| `fx_interact_map` | sampler2D | grass bending (see §3) |
| `fx_interact_origin` / `fx_interact_size` | vec2 / float | maps world → interaction map |
| `fx_pulse` | vec4 | spare channel for events (shockwaves, reveals) |

A new effect then only means "write a shader that reads the bus." Shared shader code (the wind function, the interaction-map lookup, noise) lives in `.gdshaderinc` include files, so grass, flowers, bushes and particles all react to the world in the same way.

## 2. Terrain

- **Heightfield from noise.** A `FastNoiseLite` heightmap, generated in code. The same height data drives three things, so they always agree:
  1. the visible terrain mesh, split into chunks,
  2. a `HeightMapShape3D` for collision,
  3. grass placement (so blades sit exactly on the ground).
- **Size:** about 512 × 512 m for now, with gentle hills (bigger hills make the moon silhouettes look better).
- **Terrain shader:** dark soil and grass colour blended by slope and noise, plus a darker, "trampled" tint read from the interaction map.
- Later this can become a proper terrain addon (Terrain3D) if we need painting and holes. For now the code version keeps everything in one data source and in our control.

## 3. Grass: the main technical piece

### Rendering: chunked MultiMesh with LOD

Research summary: the usual way to do dense grass in Godot 4 is `MultiMeshInstance3D` with a vertex shader. The common mistakes are one giant MultiMesh (no culling) and full-detail blades all the way to the horizon. Fancier compute-shader setups exist (for example 2Retr0/GodotGrass), but they cost a lot of complexity, and our hardware doesn't need them for this scale. We can still move to compute later without touching the shaders, because placement data is separate from rendering.

- **Chunks** of 16 × 16 m, each its own `MultiMeshInstance3D`, so the camera only draws what it can see (frustum culling per chunk).
- **3 LOD rings** using `visibility_range_begin/end` with fade (Godot crossfades them for us):
  - **Near (0–25 m):** high density, curved blade with 5 segments (11 verts), casts shadows.
  - **Mid (25–80 m):** half density, 3 segments, no shadows.
  - **Far (80 m+):** low density, wide single-triangle blades. Past that, the terrain shader paints in a "grass colour + noise" carpet so the field never visibly ends.
- **Blade meshes generated in code** (`ArrayMesh`). No asset files, and we can tune segment count and curve instantly.
- **Placement:** a jittered grid per chunk plus a clump noise (grass grows in clumps, which looks far more natural than uniform noise). Each instance gets per-instance data through `INSTANCE_CUSTOM`: height, lean, random seed, clump id. The data is generated once, in a background thread, at startup.
- **Tall grass:** blades 0.6–1.4 m with some taller clumps, so the third-person character really wades through it.
- **Budget estimate:** about 1–1.5 M blades visible. An RTX 5070 Ti handles that easily at these vertex counts. We'll measure it with the built-in profiler, not guess.

### Grass shader (vertex)

1. **Shape:** a parabolic bend (blade bends more toward the tip), with lean and twist from the per-instance seed.
2. **Wind:** a world-space scrolling noise texture plus a fast flutter term, both reading the shared `fx_wind_*` values. Gusts appear as visible waves rolling across the field, which looks spectacular under moonlight.
3. **Interaction:** the shader samples `fx_interact_map` at the blade's world position. The map stores a push direction and strength, and the blade bends along it. Because of the next part, trampled grass slowly stands back up.

### Interaction map: grass that remembers

The simple trick is "push blades away from the player's position" (one uniform). That only gives a moving bubble, and grass snaps back the moment you pass.

Better approach: a **trail texture** centred on the player.
- A 512 × 512 texture covering 64 × 64 m around the player. Each frame we "stamp" the player (and later anything else: enemies, explosions, magic) into it, and the whole map fades back toward neutral a bit.
- This gives **trampled paths that slowly recover**, jump landings that flatten a ring, sprinting that leaves a wider wake, and any future effect can push grass for free.
- **Implementation:** Godot 4.7's new `DrawableTexture2D` (I checked the 4.7.2 API: `setup()`, `blit_rect()` with a custom `Material`), so stamping and fading run on the GPU. **Fallback**, if that API turns out awkward (it's brand new and its docs are still empty): a `SubViewport` with a ping-pong shader, which is the proven method.
- The map scrolls with the player (snapped to texels so nothing swims), and the shader handles the world-to-map offset.

### Grass shader (fragment / lighting)

- Colour gradient from root to tip, with per-clump hue variation (silver-blue tips under the moon).
- **Translucency** (`BACKLIGHT`): blades glow when the moon is behind them. This is the single most important "looks amazing at night" feature.
- Specular sheen along the blade and a moon-facing rim light.
- **Normals rounded** across the blade width so a flat strip shades like a curved leaf.
- Ambient occlusion toward the root (darker at the bottom), which gives depth to the dense field.
- Optional **distance-fade to a terrain tint** so the far LOD blends into the ground.

## 4. Night sky, moon and atmosphere

- **Custom sky shader** (`shader_type sky`):
  - a **big moon** (deliberately oversized, about 3–5× real size) with a procedural crater texture, or a texture we bake in Blender, plus a soft limb-darkening edge,
  - a wide **halo / glow** around the moon,
  - a **star field** (hash-based, with twinkle) that fades out near the moon and the horizon,
  - a faint **Milky Way** band from noise,
  - a horizon gradient (deep blue to almost black).
- **Moonlight:** a `DirectionalLight3D` aimed from the moon's direction (it reads `fx_moon_dir`, so sky and light always match). Cool blue-white light, soft shadows.
- **Environment (`WorldEnvironment`):**
  - **Volumetric fog**, low and thin, hugging the ground, lit by the moon. Gives god rays through tree lines later.
  - Low-lying mist via a `FogVolume` with a height falloff in the valleys.
  - **Glow** (bloom) for the moon and emissive effects.
  - **AgX tonemapping**, with exposure set for night. Night scenes look "real" when they're dark but readable.
  - SSAO for contact shadows; SSIL is optional.
- **Fireflies:** `GPUParticles3D` following the player, emissive, drifting on the same wind as the grass. Cheap and very atmospheric.

## 5. Player character

- **`CharacterBody3D`** with a capsule collider, and Jolt physics (Godot's built-in Jolt integration).
- **Movement:** walk / sprint, acceleration and friction curves (no instant snapping), air control.
- **Jump that feels good:** coyote time (~0.12 s), jump buffering (~0.15 s), variable jump height (release early to jump shorter), and stronger gravity on the way down.
- **Camera rig, switchable with a key (V):**
  - **Third person:** `SpringArm3D` (doesn't clip into terrain), mouse orbit, slight camera lag, and a shoulder offset.
  - **First person:** camera at head height, head bob, the same controls.
  - **Juice:** FOV kick when sprinting, a small camera dip on landing.
- **Character model:** a capsule placeholder first. Then a stylized silhouette character modelled in Blender and exported as `.glb`. A rigged, animated character (run / jump / idle) is its own milestone, since rigging is where the work is.
- **Input actions** defined in `project.godot` (WASD, Shift, Space, V, mouse), so a gamepad can be added later.

## 6. Project structure

```
Shadowfeel/
  project.godot
  autoload/
    fx.gd                 # global shader uniforms ("effect bus")
    game_settings.gd      # quality presets (grass density, shadow quality)
  world/
    world.tscn            # main scene
    terrain/terrain.gd, terrain.gdshader
    grass/grass_field.gd, grass_chunk.gd, blade_mesh.gd, grass.gdshader
    interaction/interaction_map.gd, stamp.gdshader, fade.gdshader
    sky/night_sky.gdshader
    environment/night_env.tres
    particles/fireflies.tscn
  player/
    player.tscn, player.gd, camera_rig.gd
  shaders/include/
    fx_common.gdshaderinc # bus uniforms + helpers
    noise.gdshaderinc
    wind.gdshaderinc
  art/                    # Blender exports (.glb) and source .blend files
  tools/                  # headless test and screenshot scripts
```

## 7. How I'll verify each step

- **Script and shader errors:** run Godot headless (`--headless --check-only` and a quick scene load) after every change.
- **Visuals:** a small `tools/screenshot.gd` that loads the scene, places the camera at fixed spots and saves PNGs, so I can see the result myself and you get images along the way.
- **Performance:** a debug overlay (F3) with FPS, draw calls, blade count and GPU frame time, plus a stress spot in the densest area.
- You test the feel (movement, camera), since that's a judgement only you can make.

## 8. Milestones

| # | Milestone | Result |
|---|---|---|
| **M0** | Project skeleton | `project.godot`, folders, input map, `FX` autoload, global uniforms, debug overlay |
| **M1** | Terrain + player | Hills you can run and jump on, with the 1st/3rd person camera. Capsule placeholder. |
| **M2** | Night | Sky shader with big moon and stars, moonlight, fog, tonemapping. The scene already looks moody. |
| **M3** | Grass v1 | Chunked MultiMesh field with LOD, wind waves, translucency. Tune density against fps. |
| **M4** | Interaction | Trail map: grass bends around you, trampled paths recover, landing rings |
| **M5** | Polish | Fireflies, ground mist, camera juice, quality presets |
| **M6** | Character (Blender) | Modelled, rigged and animated character to replace the capsule |

M0–M2 are quick. M3–M4 are where most of the shader work and tuning happens. After M5 the base is ready for "crazy effects". The bus and the interaction map make things like shockwaves rippling through the grass, glowing footprints and moon-reactive plants mostly a matter of writing one more shader.

## 9. Open choices (sensible defaults picked)

- **Default camera:** third person (you see the grass react around the character). V toggles first person.
- **Art style:** stylized-realistic (painterly colours, real lighting), not low-poly. Easy to push either way.
- **Field size:** 512 m, with fog hiding the edge. Infinite streaming can come later if needed.

## Sources

- Godot 4.7 release overview: https://godotengine.org/releases/4.7/
- DrawableTexture introduced in 4.7: https://godotengine.org/article/dev-snapshot-godot-4-7-dev-1/
- Interactive grass, player-position approach: https://godotshaders.com/shader/stylized-multimesh-grass-shader/
- Grass animation and interaction in Godot (hexaquo): https://hexaquo.at/pages/grass-rendering-series-part-3-animating-and-interacting-with-grass-in-godot/
- Dense foliage in Godot: https://leonstansfield.github.io/Posts/rendering_dense_foliage_in_godot/rendering_dense_foliage_in_godot.html
- Compute-based grass reference: https://github.com/2Retr0/GodotGrass

## Realism list 2
- Horizon (done): `worlds/shadow/terrain/horizon.gd` builds three rings of rolling hills out to ~4 km with woods and hedgerow tree lines; its shader uses its own haze instead of the environment fog (which saturates to a pale glow over kilometres). Field rim lowered to 20 m; volumetric fog albedo and fog colour darkened.
- Moon and sky (done): moon radius 3.6 -> 1.38 deg, tighter halo.
- Field enlarged 512 -> 768 m (terrain size_m); hill rings pushed out x1.5 (to ~6 km), camera far 8000.
- Hedgerow ring (Horizon, r 330 m, 3 staggered card layers, 7-15 m) hides where the field meets the hills. Flat cards: fine from a distance, poor if the player walks up to them (item 2 can give it real geometry).
- Hill colour matched to the far field: grey-blue ground, haze 0.0028/m that brightens toward the moon like the moonlit volumetric fog does.

## Meteor (F1)
- Night exposure lowered: shadow.gd exposure_scale 0.16 -> 0.13 (user: whole scene a bit darker).
- `worlds/shadow/fx/meteor.gd` (`Meteor`, launched by `shadow.gd` on the `meteor` action). Cubic Bezier (from, p1, p2, to) that only ever falls and moves onward: appears ~5 km out (~50 deg to the side, ~24 deg up), sweeps broadside across the sky in front of the viewer, then dives into the lowest of 80 sampled points 150-280 m ahead. 16 s, accelerating (s = 0.55u + 0.45u^2): slow-looking high up, fast at the ground. A straight path ending near the viewer comes at them head-on (hangs still, then darts down), hence the curve. Trail lifetime 12 s draws the arc on the sky. Ignition: brightness (core, halo, light, sky glow, roar volume) ramps in as smoothstep(0,0.3,u)^2; the trail is thinned (random skip) rather than coloured, because per-particle emit colour is overridden by the colour ramp. A short-lived white-hot flame tail (`_flame`, 0.9 s) leads the long red train. After impact (researched: real persistent trains glow, then leave dust that hangs for minutes, twisted by upper winds): the glowing train (14 s) fades to dim sodium orange; a dust train (`_dust_train`, 70 s, unshaded pale grey, turbulence + wind drift) lingers; both only form above ~150 m. Sound: `meteor_roar` is a steady 8 s loop whose volume follows inverse distance (grows until impact); `meteor_boom` 12 s, played at +9 dB (master hard limiter). Pressure wave (fx_shockwave): 70 m/s (Meteor.WAVE_SPEED, slowed for the eye) gust front (25 m soft edge), stays pushed ~1-2 s then springs back, reach 1/(1+0.0025d), raises a dust ring along the front (`_wave_dust`) so it crosses the whole field, shows as a bright wind-wave band; boom and hard shake timed to the same speed. Lands 260-340 m away; the player starts on the highest point within 70 m of the centre (shadow.gd `_hill_start`). Crater smoke: 450 particles, 22 s, leaning with the wind, 60 s. Shake 0.7 at impact, 1.6 when the blast arrives; camera_rig shake decay 0.55/s.
- While it burns it drowns out the moon: moon light x0.1, sky (moon, stars) and hill haze dim and turn red via fx_meteor.w. Head light energy scales with distance^0.45 so the field stays strongly lit the whole way.
- Lights: head OmniLight (range 3 km) turns the land red; `fx_meteor` global makes the sky glow around it; impact flash and a cooling ember light.
- Trail particles are placed along the flown path each frame (`_emit_trail`), not emitted at the head. Particle quads need `QuadMesh.material` and `billboard_keep_scale`.
- Burnt patch: global `fx_burn` (xyz centre, w radius 12.5 m, grows over 0.8 s, stays until the next impact); `fx_burnt()` in fx_common removes grass/plants inside a ragged edge and chars a band around it. Crater decal kept flat (3.5 m) with normal_fade 0.8 so its glow doesn't stripe the surrounding blades.
- Impact: soft fireball glow, a glowing shock ring decal racing out with the grass wave, low dark dust, dark sooty smoke (lit red by the embers), glowing crater decal; the trail burns out fast (speed_scale 5). Spark/dirt particles removed (user disliked them), grass shockwave (`fx_shockwave` in fx_common) and camera shake (`FX.shake`). Sounds: `meteor_roar`, `meteor_boom` (delayed by distance / 343 m/s).
- NightGrade quad now draws first in the transparent pass (render_priority -128), otherwise it painted over glows and smoke.
- Test: `--meteor=<dir>` writes timed screenshots. GPU peak ~13.4 ms (normal ~11.3).

Meteor tuning (latest): path p1 = eye + fwd*(dto+1000) - side*1300 + up*900, p2 on the line p1->to (0.4), so the final stretch is straight at ~30 deg and stays in view. Train: drift 0.3-1.5 m/s (puffs stay one band), small-puff `_trail_low` between 45 and 250 m altitude. Smoke/dust use `_puff_tex()` (64 px noise puff, built once). Pressure wave: reach 1/(1+0.001d), blades whip behind the front, and `FX.wind_boost = 1.8` (decays 0.35/s) when the blast reaches the player: grass thrashes and the wind sound swells.
After-wave whip: slow sway 0.95*sin(3.4*since + patch phase)*exp(-0.22*since) plus fast shiver, so the grass keeps whipping ~10 s; wind_boost decays 0.18/s. Impact flash: flash_energy 380, holds full ~0.7 s (slight flicker) then exp(-1.8 t); fireball Color(5, 0.8, 0.22), swells to 110 m in 0.6 s, fades by 2 s.
Ground first: `meteor_quake` (4.5 s sub thud 45->25 Hz + rattling rumble, gen_audio) plays at distance/1500 s after impact with a 1.0 shake; the air blast (boom, hard shake, wind) follows at distance/WAVE_SPEED. Ejecta: 16 glowing chunks (`_ejecta`/`_update_ejecta`), 28-58 m/s at 30-65 deg, gravity + drag, spark trail (`_sparks`), spark burst on landing, then glow and cool over ~1 min (5 carry small OmniLights), freed after 90 s.
Crater: ember 16 (range 60), cooling over 40 s; `_underglow` OmniLight 5 m up (26, range 70) reds the smoke from below; decal emission 5. Crater smoke: near-black soot, `disable_fog` (fog painted it pale blue). Debris cools within ~3 s of landing (exp(-t/2.5)), freed at 15 s. Wave visibility: `fx_blast_front()` band (10 m ahead / 35 m behind) brightens flung-over grass to a pale band (grass.gdshader `v_blast`); wave dust 9000 particles, 0.35/m, rising 2.5-7 m/s, out to 520 m.
Fireball: `_glow_tex()` is now a 256 px half-float gaussian that reaches exactly 0 at the edge (the 8-bit gradient banded into rings with a hard rim), with proximity fade at the ground; plus `_fire_burst()` (70 ragged additive fire puffs, 2.8 s). Debris: chunks 0-2 aimed to land 55-85 % of the way to the viewer; each landing (`_chunk_impact`) plays a pitched-up positional quake thud, shakes the view within 120 m, throws dirt and leaves a small scorch decal that glows ~4 s.

Shooting stars (sky shader `shooting_star()`): two channels of 7 s and 11 s time slots, each slot holds one with chance `shooting_star_chance` (0.25, ~one per 17 s). 0.35-1.1 s, 6-22 deg long, 20-70 deg up, mostly sideways/down along a great circle, sin^2 brightness envelope, tail 45 %, 1 in 5 greenish. Not drawn in the radiance pass. Test: `--stars=<dir>` forces them near the view (`shooting_star_focus`).

## Rocks and boulders
`worlds/shadow/rocks/`: `RockField` (created by shadow.gd after the start point is chosen) scatters ~60 outcrops (a 1.8-4.5 m boulder with 2-6 smaller ones around it, preferring rises) and ~220 loose stones within 315 m, plus two showcase outcrops beside the first view (14 m and 36 m). `RockMesh` builds 10 shapes from a subdivided icosahedron: noise lump, 9-14 soft-clamped plane cuts (rounded facets), squash, fine noise; vertex colour R = cavity. Two LODs (level 4 near, level 2 beyond 45 m; small stones only level 2, culled at 60-230 m). Rocks over 0.4 m are solid (convex hull). Grass/plants stay out of the footprint via the `fx_rock_mask` global (2 px/m, outline from the above-ground mesh points, cleared to ~80 % of it so grass grows right up to the stone). `rock.gdshader`: world-space 3D noise only (no UVs): granite mottling and grains, darker hollows, soil at the foot, small pale and orange crust lichens; moss on tops, the side away from the moon, hollows and the foot, raised up to 4 cm as cushions, velvet RIM + BACKLIGHT, bump only within ~45 m. Cost ~0.1 ms GPU. Test: `--rocks=<dir>`.
