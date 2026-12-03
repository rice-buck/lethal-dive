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

## Co-op readiness (solo now, multiplayer later)
- `GameState` is the single source of truth → becomes host-authoritative, synced to clients.
- `Player` has `peer_id` / `is_local`; only the local player reads input. Vitals and inventory live on the
  player node, so remote players can be driven by synced state.
- Every item has a stable `uid` for network identity; state changes go through `Item` methods
  (`on_picked_up`, `on_dropped`, `stow_into`, `detach`) — these become host RPCs.
- Interactions call `Interactable.interact(player)` — becomes "client asks host to interact".
- World code finds players through the `players` group rather than assuming one player
  (the bell's "who's aboard" check and death rules are the places to extend for multiple players).
- `UnderwaterFX` is per-camera, so each client renders its own depth.
- Death rule in co-op: like Lethal Company, loot is lost only if the whole crew dies.
