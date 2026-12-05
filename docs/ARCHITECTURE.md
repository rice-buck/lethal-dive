# Architecture notes

Phase 4 added: `MeshKit` (procedural meshes; every model is one draw call with vertex colours),
`Shaders` (all shader code in one place), `Sfx` (all sounds synthesized at startup; swap any for a real
recording later), `AudioDirector`, `ReefFlora` (cached prototype meshes instanced through MultiMesh),
and `creatures/` (Shark, FishSchool, AmbientLife).

Phase 4b added: `DiverRig` (player/diver_rig.gd — view-model arms parented to the camera, body + legs on
the player; held items show only their visual mesh on the hand while the RigidBody stays hidden in the
player, so nothing lags behind the camera), `Eel` (FABRIK chain anchored in a den), and a seed-driven
reef layout (`ReefSite._raw` → height grid → terrain mesh/collision → surface-weighted flora scatter).

Phase 5 added: `Gear` (wearable items; `Player.gear` + `equip()`), `SpearGun` / `Spear` (projectile with
ray steps; morays answer `spear_test()`, monsters implement `on_speared()`), `SpearBundle`, `Delivery`
(drone state machine owned by World) and `SupplyCrate`. Store data lives in `Balance.STORE`.

Phase 4c added: `Retro` (shared look for in-world screens: SubViewport → `Shaders.crt_screen` quad),
`WatchFace` and `RadarScreen` (player gadgets, only redraw while raised), `StatusScreen` (ship/bell/terminal
CRTs), `TerminalUI` (typed command line), GPU fish schools (`FishSchool` + `Shaders.fish_school`: no per-fish
CPU work; diver/shark scatter via two global shader values), and the moray body bent on the GPU
(`Shaders.eel_body` reads 25 chain points per frame).

Phase 6b: `Wreck` became a seeded generator (compartments → lower rooms, cabin decks, superstructure, vertical
links, openings), meshes/collision split per compartment, per-room portal and furniture lists (with door "clear
zones" furniture keeps out of), A* on a binary heap, cut-off nav nodes pruned. `HauntedDiver` is a procedural
skeleton (two-bone IK arms, FK legs) with walk/swim blending. The scanner tablet and `RadarScreen` are gone;
`Item` scrap carries a sparkle billboard (`Shaders.scrap_sparkle`) and a small OmniLight.

Phase 6 added: `Wreck` (world/wreck/wreck.gd: the ship is DATA — a list of room AABBs and portals; each room
face becomes wall slabs with the portal holes cut out by grid decomposition, giving the mesh, the collision and
a nav graph of room / door / lookout nodes with A* in one pass; furniture AABBs in `solids` keep nav edges out of
props), `WreckSite` (silt plain dug out under the hull, debris field, room-weighted scrap), `HauntedDiver`
(CharacterBody on the creatures layer that only moves along the wreck graph or inside his current room, so he
can't leave; perception = ray LOS + FOV + hearing), `DiverSpear`, `Shaders.rust()`, and site routing
(`GameState.next_site`, terminal ROUTE, `Balance.SITES`).

Phase 7 (the Blue Hole): `Cave` (world/cave/cave.gd) is a seeded generator: a chamber/passage GRAPH first
(chambers = clusters of noisy ellipsoids with flattened floors, passages = chains of elliptical capsules), then
a signed distance field (smooth union of those primitives, negative = water; plus the seabed and the hole's
throat) sampled on a sparse 0.75 m grid in 12 m chunks. Chunks are filled and meshed with surface nets on worker
threads (`WorkerThreadPool.add_group_task`, one `CaveChunk` RefCounted per chunk), then committed on the main
thread as one MeshInstance + ConcavePolygonShape each. CSG was tried and is far too slow (~12 ms per primitive).
The same field answers runtime queries: `field`, `gradient`, `trace`, `is_open`, `chamber_at`, `passage_at`,
`connected_without(passage)` (a collapse is only allowed if this stays true), and `big_graph` (the olms' path
graph: chamber centres + bend points of passages ≥ 1.4 m). `CaveDecor` places formations by tracing the field
(solid ones are kept off every passage route so a diver always fits), multimeshes for formations/crystals/
glowworms, old lines, skeletons, angler/trap spots. `CaveSite` owns the dive loop: darkness (`cave_darkness`,
`sun_factor`, read by UnderwaterFX), air bells (`water_level_at` / `air_pocket_at` / `breathe_pocket`: the
player treats a bell's water line as the surface), collapses (`Rubble`), scrap placement, zones.
Hearing: `World.noise_event(pos, radius)` + `Player.noise_radius()`; the olm reads both. `Olm` bends its body
on the GPU like the moray (own ShaderMaterial per olm). `Angler` is in group "fake_scrap" (Player.scan answers
it with ???). `Item.attention_fx()` is the shared mote effect (scrap and lures). `GuideReel` lays a `GuideLine`
(rebuilt MeshKit mesh per tie-off + one live segment), ties off when the straight line would hit `Layers.WORLD`.

Phase 7b: `Cave.plug_spot/apply_plug/clear_plugs` (collapses edit the field: max() with a thick disc + rubbly
noise, back up the original chunk values, re-mesh touched chunks via `WorkerThreadPool`, `_commit_chunk` swaps
each chunk's MeshInstance + CollisionShape). `Cave.clear_line`, `_relax`, validated `big_graph` legs, `big_nearest`
only returns nodes reachable in a straight swim. `Rope` (world/rope.gd): `Rope.hang` (settle a line offline),
`Rope.Live` (per-frame Verlet between two ends), `Rope.Mesher` (twisted tube, COLOR.a = sway weight) +
`Shaders.rope`. `CaveDecor._multi` buckets MultiMesh instances into 24 m cells so they cull.
`CaveDecor.build_warning_sign` + `Shaders.warning_sign`.

Screen filter: `ScreenFilter` (ui/screen_filter.gd, CanvasLayer 2 created by main.gd: BackBufferCopy +
full-screen `Shaders.screen_retro()`; above the 3D view and underwater overlay, below HUD/menus). Settings in
user://settings.cfg.

The project is built almost entirely in code: `scenes/main.tscn` only attaches `scripts/core/main.gd`.
Every node (boat, bell, terrain, UI) is constructed by scripts with the `Geo` helpers.
That keeps everything reviewable as text and lets graybox shapes be swapped for real models later
without touching gameplay logic.

## Flow
```
Main ──> Menus (main / pause / controls / game over)
     ──> Hud (CanvasLayer)            vitals, hotbar, bell panel, toasts, merchant/terminal/confirm panels
     ──> DevPanel (CanvasLayer)       cheats, teleports, spawns, run controls
     ──> World (Node3D, pausable)
           ├─ WorldEnvironment + Sun + WaterSurface
           ├─ Boat ── DivingBell (AnimatableBody3D) + Cargo + LooseItems + interactables
           ├─ Location (ReefSite | WreckSite | ShoreSite)   rebuilt on travel; holds its Items
           ├─ Player (CharacterBody3D)
           └─ UnderwaterFX
```

## Rules of thumb
- **All tuning numbers** live in `scripts/core/balance.gd`.
- **Run progress** (money, quota, dives, location) lives only in the `GameState` autoload.
- **Cheat flags** live only in the `Dev` autoload.
- Items are data-driven: `scripts/data/item_db.gd`. Visuals per `shape` in `scripts/items/item.gd`.
- Anything pressable with E is an `Interactable` (Area3D on physics layer 4) with an action callable and a
  (possibly dynamic) prompt callable.
- Physics layers: 1 world, 2 player, 3 items, 4 interact, 5 creatures (`scripts/core/layers.gd`).
- The boat always sits at the origin; locations are built around it.

## Co-op (Phase 8)
- **`Net` (autoload, `scripts/autoload/net.gd`)**: the connection. ENet for IP play, `SteamPeer`
  (`scripts/net/steam_peer.gd`, a `MultiplayerPeerExtension` over Steam Networking Messages) for Steam,
  created by `SteamLink` (`scripts/net/steam_link.gd`) only when the GodotSteam add-on is present.
  All game messages go through `/root/Net` with a kind string: `send` (reliable to all), `send_to`,
  `to_host` (a request; runs locally on the host), `send_u` (unreliable snapshots). Receivers register
  with `Net.on(kind, callable(sender, args))`. Clients may only originate `hello/ps/req/died/noise/air`.
  Handshake: client `hello(PROTOCOL, name, platform)` → host accepts (`welcome` = full game state) or
  kicks with a reason (version mismatch, full, mid-dive). Bump `Net.PROTOCOL` whenever messages change.
- **`Coop` (one per World, `scripts/world/coop.gd`)**: keeps the copies in step.
  - Players: each machine moves its own diver and sends `ps` 20×/s; others are puppets (`Player` with
    `is_local = false`: no collision, interpolated, third-person body from `DiverRig.make_third_person`).
  - Items: made on the host only (`Item` notifies `Coop.item_new` on entering the tree); clients rebuild
    them with `ItemDB.create_item_seeded` from the item's `vseed`, so value and looks match. Placement
    (`held`/`bell` slot/`cargo` slot/`loose`/`loc` + transform) and item extras (`net_extra`) are sent
    when `net_dirty`; moving loose items stream positions (`imove`). Inventories are host-authoritative
    (`inv` messages); your own selected slot is yours.
  - Requests (`req`): pick, drop, sel, use (with your aim), ia (interactable by `net_key()`), buy, route,
    sell, helm_force, take_flare, loaded.
  - Creatures/hazards: built by the host's location; `World` hooks `creatures_root` and `Coop` sends
    `cspawn(cid, class, net_spawn_args())`; clients call `Location.net_build_creature`. 20×/s snapshot
    `ws` = bell state + every creature's `net_state()`; one-off `cev` events (bites, mines, stalactites).
    Reef morays are built with the reef on every machine and get fixed ids by build order.
  - Monsters pick a target with `CreatureNet.pick_target` (nearest valid diver, sticky); damage to a
    remote diver goes to its owner (`Player.take_hit` → `Coop.send_hit`). Blasts (mines) and falling
    stalactites are checked by each machine against its own diver.
  - Bell: host simulates; clients follow `net_state` smoothly; clients breathing bell air report it.
    At surfacing each diver's own machine says whether it's inside (`Player.in_bell`).
  - Dive sites: seeds are shared, each machine builds the site itself; the host waits for `loaded`
    before the bell can go down. ENet timeouts are relaxed to 3 minutes for slow builds.
- **`Voice` (autoload)**: mic → 16 kHz → IMA ADPCM → `Net.send_voice` (unreliable channel 2) →
  per-speaker `AudioStreamGenerator` on their head. Buses: the real master is renamed `Out`; game audio
  runs through a bus named `Master` (where the underwater low-pass lives); voices use `Voice` → `Out`.
- **`SpectatorCam`**: dead mid-dive, it drives your own camera behind a living diver.
- Offline single player is just "host with no clients": the same code paths run.
