# Hekate — rules for working on this project

Hekate is a Godot 4.7 game (repo: github.com/Antimon22/Hekate, folder still named
Shadowfeel) made by two brothers: many separate **worlds** you travel between
through **doors**. It is experimental: each world shows off something different.
Play together over the network (Net autoload, N key).

## After every `git pull`: is the `.godot` folder out of date?

**Check this first, before you start the game or work on anything.**
Godot keeps its imported models in `.godot/` (not in git). When only an import
script changes (`worlds/monster/chunk_import.gd`), Godot does not notice and goes
on showing the old models: old, square stones in the City of Life, and ground at
other heights than the other player has. Pulling alone does not fix that.

Needed state: **`2026-12-17`**. Look for the file `.godot/import_state.txt`.
If it holds exactly this date, all is well. If it is missing or holds another:

1. Close Godot and the game (ask the user to, don't kill their programs).
2. Tell the user in one sentence, then delete the folder `.godot` in the project
   root, the whole folder and nothing else. It only holds files Godot makes again;
   no work is lost. (PowerShell: `Remove-Item -Recurse -Force .godot`)
3. Import anew with the Godot exe: `--headless --path . --import`. Takes a few
   minutes; wait until it ends.
4. Only then write the date above into `.godot/import_state.txt`.
5. Tell the user it is done.

If you change an import script yourself: delete and import the same way here, put
a new date into "Needed state" and into your own `import_state.txt`, and commit.

## The most important rule: every world is self-contained

Each world lives in **its own folder** `worlds/<id>/` and works on its own.
Several people (and several Claude sessions) build different worlds at the
same time, so a world must never break or depend on another one.

- **Everything only one world uses goes in its folder**: scene, scripts,
  shaders, materials, environment, models, textures, sounds, test tools.
  Example: `worlds/shadow/` holds Shadow's terrain, grass, crows, beetles,
  meteor, audio (`worlds/shadow/audio/`), beetle model
  (`worlds/shadow/art/beetle/`) and its test runner (`shadow_tests.gd`).
- **A world never loads files from another world's folder.** No
  `preload("res://worlds/shadow/...")` from `worlds/highsea/`, and the other way
  round. If two worlds need the same thing, *move* it to a shared folder
  (below) or give each world its own copy (as worlds have their own
  environment `.tres`).
- **Worlds only know each other by id** (`"lobby"`, `"shadow"`), through the
  `Worlds` autoload: `Worlds.travel("shadow")`, a door's `target = "shadow"`.
- **No world code in shared code.** Autoloads and `player/` must not reference a
  world's classes or nodes (e.g. no `Terrain`, `CrowFlock` in an autoload).
  Shared code talks to the current world through optional methods that the
  world may implement, always checked with `has_method`:
  `net_event(event, sender, args)`, `make_room(pos)`, and the crow form's
  `crow_*` hooks (below).
- **Test tools belong to their world**: a world adds its own test node in
  `_ready` (see `worlds/shadow/shadow.gd` → `shadow_tests.gd`). Start a world
  directly with `-- --world=<id>`.
- A world may break, be half finished or be deleted without touching the
  others. Deleting `worlds/<id>/` plus its line in `autoload/worlds.gd` must
  leave a working game.

## Folder layout

| Folder | What | Who may use it |
|---|---|---|
| `worlds/<id>/` | one world: `<id>.tscn` (root scene), `<id>.gd`, and all its own files | only that world |
| `worlds/shadow/lobby/` | **the lobby is in Shadow**: the top of the `StoneTower` on the mountain (`tower_lobby.gd`, a child of the tower, built in its space) with the doors to all worlds round its ring of arches, the password door, and a stained glass orb with a wild fire floating over the hole (`lobby_orb*`, `lobby_fire_sound.gd`). `"lobby"` is a *place* in Shadow (`WORLDS.lobby.in = "shadow"`), not a world of its own: the game starts up there; `Worlds.travel("lobby")` loads Shadow on the tower, from inside Shadow it only moves you (`arrive(place, from)`); `Worlds.arrived_at()` = place, `current_id()` = always the world. `-- --world=lobby --lobbyshots=<dir>` = screenshots + rim test, `--doorshots=<dir>` = password door | — |
| `worlds/shadow/` | moonlit meadow: grass, wind, crows on the rocks (`crow_perches.gd` + the `crow_*` hooks), beetles, meteor, fireflies, lake; on the nearest summit of the mountain chain (Horizon cuts it level, `plateau`) the `StoneTower` on a stepped plinth taller than itself (16 storeys growing downwards, slender at the top and flaring out below, the lowest a wide castle courtyard with battlements over almost the whole level top; dark stone outside; the second tower beside it, `twin_angle` 90, so it shows from the field), with its second tower and bridges, turned so the Shadow door faces the field: its top is the lobby (above). Down to the field through the lobby's Shadow door, up again by its door in the grass, the K key, or flying in crow form, which may fly out over the hills (`Horizon.ground_height`) and land on it; high up the fog and haze thin out; `--tower=<dir>` tests it. On foot: a fortified gate at the mountain's foot facing the field (`tower_tunnel.gd`, `TowerTunnel`, a child of the tower: gatehouse, round towers, walls along the slope) and a tunnel, a gallery that rises only under enough rock and a spiral round the axis, up into the hall, then the tower's way (`way`) to the lobby; `Horizon.cut_holes` opens every layer of the country it runs through (the hills go on hidden under the mountain); the lobby's safety net leaves the ramp's ring alone; `--way=<dir>` walks it all headless (add `--fixed-fps 60`, about 3.4 km, must pass) or, with a window, takes pictures along it. The far hills and mountains (`Horizon`) copy the field's fog (`match_fog`: its density and the volumetric part, brighter toward the moon), thinning with height, so no edge shows where field and hills meet and the mountains rise out of the haze; `--haze=<dir>` checks it from the grass, the tower and flying; you can walk on the hills and the mountains (`Horizon` gives them collision, `Ground`; off the far edge you are put back at the start), and close up their surface turns into the meadow's ground: turf of grass, thatch and moss, scree, layered rock with lichen, a relief that catches the moon (`horizon.gdshader`, mode 0 and 2), with scanned rock, scree and turf laid on from three sides (`terrain/textures/`, Poly Haven CC0; its own 3D noise `far_vnoise3`, because `fx_vnoise3` loses its precision kilometres out and drew black bars; `pick` reads every scan at random, blended offsets, so no tile repeats); mist drifts round the mountains: `MistBanks` (soft cards in the hollows, at the foot, round the tower and the high peak) and `mist.gdshaderinc` (the same mist on the ground and the rocks); `--walk=<dir>` walks out onto them; the mountains can be climbed on foot, up to the high peak: gentle enough by `chain_cone`, `crag_*`, `chain_foot`, and out there the player walks up slopes to 57 degrees (`CLIMB_ANGLE` in `shadow.gd`); after changing their shape run `--climb=<dir> --climbto=tower|chain|peak|rim` (rim: the hills come up out of the field, never over your head; headless, `--fixed-fps 60`, `--climbpart=1/4` for a part; must pass; with a window: pictures) and `--way` (`--waypart=1/6` for a part); the hills and the chain roll with the meadow's own knolls and bumps (`knoll_height`, `mid_height`, `bump_height`, built on all cores), and `HorizonRocks` (`rocks/horizon_rocks.gd`) scatters boulders, outcrops and erratics over them (batched, the big ones solid; `rock.gdshader` `custom_ground`) | — |
| `worlds/monster/` | "City of Life": the bound god on a crumbled mountain (look, shaders and open steps: `worlds/monster/PLAN_AAA.md`); reached through the password door in the lobby (right of the start) | — |
| `worlds/highsea/` | open sea and a drifting clinker rowboat: Gerstner waves (`waves.gd`, shared by shader and boat), wind, see-through water (refraction, absorption, shafts, fish), F1 = storm (rain, lightning, synthesized sound), F2 = the leviathan (`leviathan.gd`, a 48 m sea serpent, `assets/leviathan/`): ten ways in random order, each once before any repeats: deep under the boat, beside it, round it, in humps, head up and roaring (shock wave `shockwave.gdshader`, spray), chasing it, leaping over it, ramming it, slapping its tail, lurking with its eyes out; scripted ways are points in time in `WAYS`, what they do to the boat comes through `happened` -> `_leviathan_does`, `boat.kick()`; the body follows the head's path bone by bone, everything from `progress`, so co-op sees the same; `--levshots=<dir>` takes pictures of the four swims (`--levrise` the head, `--levskin` the skin, `--levnew` the scripted ways); co-op shares one sea (wave clock, boat, storm; lowest peer id leads); left door in the lobby | — |
| `shared/` | building blocks for any world: `shared/portal/` (the door, `Portal`), `shared/house_door/` (door in the style of the city houses, optional password, `HouseDoor`), `shared/sky/` (night sky shader), `shared/tower/` (`StoneTower`: round tower, radius 18, built round its origin with the floor at y 0: twelve arches carrying a low wall, coping and a leaded glass roof (`tower_roof*`, the lead casts moon shadows), mossy paving (`tower_floor.gdshader` + `textures/`, Poly Haven CC0), a hole down 21 storeys (`BASEMENTS`) each rim on a ring of arches, a facade of blind arches with torches and cornices (`tower_rock.gdshader`), and `tower_ornament.gd`: four turrets with slate cones, stepped buttresses with gargoyles, statues, urns, optionally a second tower 7 storeys lower with three bridges; exports `twin`, `urn_angles`, `fade_distance`, `twin_angle` (where the second tower stands, its bridges turn with it; built by a second ornament node, torches and flames placed through `build_xf`), `plinth_storeys` + `plinth_growth` + `plinth_upper_radius` + `plinth_curve` + `plinth_radius` (a plinth under the foot in storeys like the facade, blind arches, cornice, torches, each storey `plinth_growth` times as big as the one above; the first almost flush with the tower, the walls widening slowly at the top and ever faster below (exponential in depth, `plinth_curve`), out to `plinth_upper_radius`; the buttresses run down until a terrace takes them; the lowest storey reaches `plinth_radius` with a crenellated wall and eight round towers round its level top; `plinth_depth()`, `plinth_y(r)` = terrace height; the second tower and the pier reach down onto it), `outer_tint` (darker stone outside, the top unchanged), `twin_dist`, `way` + `way_tunnel_r` (a way up inside: the lowest plinth storey hollowed out as a hall with rings of pillars and a slot in its floor where a tunnel may come up (`hall()`, `hall_slot()`), a spiral stair up the hollow second tower out through its roof (`twin_stair()`), the top bridge into the main tower through a real door, a ramp inside the wall round the hole up to an opening in the lobby floor behind the start (`main_ramp()`); `way_points()` to walk it; `tower_way.gd`: spirals with smooth ramp collision under the steps, and CSG baked to mesh + collision out of the tree (`bake_static_mesh` gives nothing there, so the mesh is built from the collision faces))) | all worlds |
| `player/` | the player (camera, animation, profiles' models, hands), its crow form (`player/crow_form/`, key 1) and the spider woman (`player/spider/`, a profile) | all worlds |
| `art/` | assets several worlds use: characters, animations, crow, hands, orc | all worlds |
| `shaders/include/` | shader helpers (`fx_common`, noise, night sky) | all worlds |
| `autoload/` | global services: `FX` (effect bus), `Net` (co-op), `Worlds` (worlds + travel), `Profiles`, `InputSetup`, `DebugOverlay`, `NetMenu` | all worlds |
| `tools/` | generators (Blender scripts, audio synth) | — |

## Adding a new world

1. Make `worlds/<id>/` with `<id>.tscn` whose root script is `<id>.gd`.
   The scene contains a `WorldEnvironment`, lights, and a `Player` instance
   (`res://player/player.tscn`). Build the rest in the folder.
2. Register it in `autoload/worlds.gd`: add to `WORLDS` (title + scene path)
   and **append** the id to `ORDER` (its index goes over the network; never
   reorder or remove entries in the middle).
3. Put a door to it in the lobby (`DOORS` in `worlds/shadow/lobby/tower_lobby.gd`), and a
   door back in the new world: `Portal.new()` with `target = "lobby"`.
4. Place the player in `_ready`: `Worlds.arrived_from()` tells which world you
   came from, to put the player in front of that door, facing away from it.
   Set `FX.moon_light` if the world has a moon (the sky shader reads it).
   Add a `HomeKey` (K = way back to the lobby from anywhere).
5. Optional co-op hooks: `make_room(pos)`, `net_event(...)`.
   Players only see each other in the same world (Net sends the world id).

## Spider woman (`player/spider/`, profile "spider", key P)

A profile with its own body script (`Profile.form`): `SpiderForm` shows and moves
her, `Player` only hands over (`drive`). Left mouse shoots a thread (4 to 45 m),
E climbs onto it, W / S walk along it. Threads hold on `StaticBody3D` and CSG, not
on moving bodies (Highsea's boat). Her state travels in the player's flags (bits 8
to 11), her threads as the event "spider", which `Net` gives to her puppet.
`SpiderFeet` puts her feet on the real ground after the clip (hold, step, draw in at
an edge); test: `-- --world=monster --profile=spider --feettest=<dir>`.
A world may have `ground_is_soft(collider) -> bool` for the sound of her feet.
Test: `-- --world=lobby --profile=spider --spidertest=<dir>`; co-op: add `--host`,
and a second game with `--join=127.0.0.1 --spiderwatch=<dir>`.

## Crow man (`player/crowman/`, profile "crowman", key P)

Main's abilities (key 1, F3) in a body of his own: `Profile.model` is
`crowman.tscn`, whose script builds `art/crowman/crowman.glb` with the feather
shader. The Retarget poses the body; cloak (`FED_M*`) and wing sleeves
(`FED_L*`, `FED_R*`) are chains of bones that a `SpringBoneSimulator3D` swings
afterwards, with wind from his own speed, then `feather_limit.gd` stops them
from folding over. Test with pictures:
`-- --world=monster --profile=crowman --crowmantest=<dir>`.
`CrowmanSound` plays steps when a foot comes down (soft or hard ground, see
`ground_is_soft`), jump, landing, crouching, the cloak in a sprint, his voice; files are
made by `tools/make_crowman_sounds.py`. `CrowmanFace` blinks; **B** winks (event
"wink" in co-op); the lids are drawn by `art/crowman/kopf.gdshader` with `lid.png`.
`CrowVisitor`: every 18 to 50 s one or two wild crows fly in, circle him, may sit down
near him and leave (each game has its own). Test: `--crowmanlife=<dir>`.

## Crow form (`player/crow_form/`, key 1)

Belongs to the character: the Player adds a `CrowForm`, so it works in every
world (if the profile `can_bird`). The player comes apart into crows
(`CrowFlock`: 200 real `Crow`s + 800 GPU birds, `SkyFlock`) and flies on as
a bird (`BirdCam`); slow down over something to land, W A S D walk, Space
takes off, 1 again = back on foot. Flock and bird are put into the world
scene. They know nothing of the world; a world *may* implement:

| Hook | Default without it |
|---|---|
| `crow_ground(x, z) -> float` ground or water height | rays up/down onto the collision |
| `crow_area() -> {center, radius}` where to stay | 300 m round where you turned |
| `crow_can_perch(hit) -> bool` (Shadow: rocks above the grass; then flying low over one lands) | any fairly level surface; you land only braking (S) or sinking (Ctrl) |
| `crow_perch_areas(at, r) -> [{pos, radius}]` where to look for spots | the circle round `at` |
| `crow_perches() -> Array` + `flock.count` resident crows | none |
| `crow_grass_height() -> float` what to keep above | 0 |
| `crow_blocks(hit) -> bool` does this stop the bird | yes (also invisible walls) |
| `crow_flock_ready(flock)`, `crow_form_changed(flying)` | — |

Highsea gives `crow_ground` (the waves). Co-op: Net sends "bird" events and
bird positions to the local player's `CrowForm` (other players' crows).
Test in any world: `-- --world=<id> --crowform=<dir>`. Crow model, calls:
`art/crow/` (`CREDITS.md`, `audio/CREDITS.md`).

## Doors (`shared/portal/portal.gd`, class `Portal`)

A free-standing stone door. Its front faces +Z; you walk through toward -Z.
It opens when a player is near and the doorway glows in the target's colour.
Walking through it calls `Worlds.travel(target)` (fade, load, fade in).
Exports: `target`, `glow`, `sealed` (shut, for worlds still to come), `title`.
Doors can come and go: `rise()`, `sink()`, `vanish_after(seconds)`; `locked` +
`unlock()`. Shadow's arrival door sinks away a few seconds after you step out.

**Way home (`shared/portal/home_key.gd`, class `HomeKey`):** a world adds
`HomeKey.new()` as a child; then **K** makes a glowing key appear, a locked
door to the lobby rises a few steps ahead, the key flies into its lock and
turns, the door opens. Every world except the lobby should add one.
Door and key join the HomeKey's parent, so a HomeKey put on something that
moves (Highsea's boat) gets a door that rides along; if that parent has
`home_door_spot(wanted, player_pos) -> Vector3`, it picks where the door stands.

## Working conventions

- Talk to the user in German.
- Godot exe: `D:\Projects\Godot\Godot_v4.7.2-stable_win64.exe`. After adding a
  script with a new `class_name` run `--headless --path . --import` once.
- Test runs must not disturb the user: `--headless` where possible, otherwise
  `--windowed --position 30000,30000 --resolution 1280x720` (off-screen). Never
  two GPU windows at once (one freezes); for co-op tests use one GPU host plus
  one headless client.
- Headless runs always print harmless beetle/firefly errors (multimesh on
  Nil, get_surface_count, index '7'); ignore them.
- Commit messages end with the co-author line the session instructions give;
  push to `origin main`.
- Huge sources (`art/crow/source/`, `.blend` files) are git-ignored; don't add them.
