# Lethal Dive — prototype (Phases 0–4)

Lethal Company, but underwater. Dive from your boat in a diving bell, scavenge scrap off the seafloor,
cram it into the bell, get back before the bell's air runs out, and sell at the shore to hit quota.

Phase 4 makes the Coral Reef demo-ready: a designed map with named areas, the shark, a rebuilt boat and
diving bell, new item models, underwater lighting (caustics, god rays, depth fog), animation everywhere,
and synthesized sound. Every model, texture-like effect and sound is generated in code: there are
no asset files to manage.

## How to run

1. Open **Godot 4** (4.4 or newer).
2. Project Manager → **Import** → pick `project.godot` in this folder → **Import & Edit**.
   The first import takes a few seconds.
3. Press **F5** (or the ▶ Play button, top right).
4. Choose **New Game** or **Sandbox Mode**.

If anything goes wrong, open the **Output** / **Debugger** panel at the bottom of the Godot editor
and copy the red error lines into the chat. That's all I need to fix it.

## Controls

| Action | Key |
|---|---|
| Move / look | W A S D + mouse |
| Jump (on foot) / swim up | Space |
| Swim down | C or Ctrl |
| Sprint (burns O₂ faster underwater) | Shift |
| Interact: pick up, lever, helm, terminal, merchant | E |
| Drop (inside the bell = stow on the racks) | G |
| Use item (light a flare) | Left click |
| Scan for scrap | Right click |
| Inventory slots | 1–4 / mouse wheel |
| Pause | Esc |
| **Dev panel** | **` (backtick)** or F1 |
| God mode / noclip | F2 / F3 (Mac: may need fn) |

## The loop

1. **Boat** at the Coral Reef. Walk to the yellow **diving bell** at the stern and pull its **lever** (E).
2. The bell sinks to the seafloor. The **bell's air reserve** (20 min) starts draining.
3. Swim out, find scrap (right-click scans), carry it back. **Drop it inside the bell (G)** to stow it.
   The bell holds 30 volume. Heavy items (toilet, ship's bell) are two-handed and make you sink.
4. Standing inside the bell refills your tank, **but that spends bell air**.
5. Pull the lever to surface. Loot is unloaded to the **cargo deck**. If the reserve hits 0,
   the bell surfaces on its own. **If you're not inside, you're left behind and die.**
6. After **3 dives** the quota is due. Use the **helm** (wheelhouse) to sail to shore.
7. Walk off the starboard gangway to **Marlow's Salvage**, sell, then take the helm to head back out.
   Leave without meeting quota and you're fired (game over).

**Death:** you lose everything you were carrying plus everything in the bell from that dive.
Cargo from earlier dives is safe. You respawn on the boat and the dive counts as used.

**Flares:** take them from the red crate on deck (6 to start). Left-click to light; they burn forever.
Hold one for a red light, or drop it to mark your path or light up an area.

## The Coral Reef (Phase 4)

| Area | Where (from the bell) | What's there |
|---|---|---|
| The Landing | under the boat | sandy plateau, seagrass, rays overhead |
| Coral Gardens | north | dense colourful coral, fish schools, rock shelters |
| The Spine | east | a rock ridge with **narrow tunnels** through it, glowing teal inside |
| Kelp Forest | south | tall swaying kelp, darker, rock shelters |
| The Sunken Sloop | south-west | a small wreck, better scrap |
| The Drop-off | west | the reef falls into darkness; best scrap on the ledge, jellyfish |
| The Great Arch | north-east | landmark |

The area name appears on screen when you swim into it.

**The shark** shows up 45 s into your first dive of each quota (25 s on later dives). It cruises,
then notices you and **circles**, getting closer. When it stops, faces you and thrashes its tail
(you'll hear a sting), it's about to **charge**. A bite does 35 damage, then it backs off.
**Counter:** get somewhere too tight for it: the Spine tunnels, a rock shelter, or the bell. If it
can't reach you for ~6 s it loses interest. When you're hurt you leave a blood trail and it notices
you from much further away. You'll hear your heartbeat when it's interested in you.

## Dev / sandbox mode

**Sandbox Mode** (main menu) starts with god mode and the inspector on, unlimited flares and $9999.
The **dev panel** (` or F1) works in normal games too:

- **Cheats & view:** god mode, noclip, infinite/fast bell, fullbright (no fog), inspector readout,
  scrap markers through walls, time scale, noclip speed.
- **Player:** refill, set low O₂, damage, kill (to test death).
- **Teleport:** deck, inside the bell, seafloor, nearest scrap, merchant.
- **Items:** spawn any item, put it in your hand, reroll scrap, add scrap to cargo, drop all.
- **Bell:** force lower/raise, set its air.
- **Zones:** teleport to any area of the current map.
- **Monsters:** toggle monsters on/off, AI debug labels, spawn a shark in front of you, make it charge, remove it.
- **Run:** money, skip dive, make the quota due, count the quota as met, sail anywhere, trigger game over.

With **Inspector** on, aim at anything (items, bell, levers, terrain) to see its live data.

## Project layout

```
scenes/main.tscn            entry scene (just runs scripts/core/main.gd)
scripts/autoload/           GameState (run progress), Dev (cheat flags)
scripts/core/               main flow, Balance (ALL tuning numbers), input map, physics layers, build helpers
scripts/data/item_db.gd     every item + spawn pools per map
scripts/items/              Item (scrap) and Flare
scripts/player/player.gd    diver controller, oxygen, inventory, scanning
scripts/world/              World (game flow), Boat, DivingBell, underwater visuals, audio director
scripts/world/locations/    Coral Reef dive site, Shore + merchant
scripts/world/reef/         procedural coral / kelp / rock / fish / shark meshes
scripts/creatures/          Shark AI, fish schools, ambient life (rays, jellyfish, gulls)
scripts/core/mesh_kit.gd    procedural mesh builder used for every model
scripts/core/shaders.gd     all shaders (caustics, water, sway, god rays, underwater screen...)
scripts/core/sfx.gd         every sound effect, synthesized at startup
scripts/ui/                 HUD, dev panel, menus
docs/                       design decisions, roadmap, architecture notes
tests/                      automated checks Claude runs before handing over a build (not part of the game)
```

To tune numbers (oxygen, bell air, quota growth, swim speed, sink rate…), everything is in
`scripts/core/balance.gd`.
