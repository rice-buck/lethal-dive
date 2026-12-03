# Lethal Dive — prototype (Phases 0–5)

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
| Sprint (limited stamina; burns air faster underwater) | Shift |
| Interact: pick up, lever, helm, terminal, merchant | E |
| Drop (inside the bell = stow on the racks) | G |
| Use item (light a flare) | Left click |
| **Dive watch** (depth, air left) | **Hold V** |
| **Scanner tablet** (radar: where scrap is) | **Hold Q** |
| Show name + value of scrap right next to you | Right click |
| Headlamp on/off (once you wear one) | F |
| Put on gear / fire spear gun / load spears / light flare | Left click |
| Inventory slots | 1–4 / mouse wheel |
| Pause | Esc |
| **Dev panel** | **` (backtick)** or F1 |
| God mode / noclip | F2 / F3 (Mac: may need fn) |

## The loop

1. **Boat** at the Coral Reef. Walk to the yellow **diving bell** at the stern and pull its **lever** (E).
2. The bell sinks to the seafloor. The **bell's air reserve** (20 min) starts draining.
3. Swim out, find scrap (hold Q for the radar, right-click next to it for its value), carry it back. **Drop it inside the bell (G)** to stow it.
   The bell holds 30 volume. Heavy items (toilet, ship's bell) are two-handed and make you sink.
4. Standing inside the bell refills your tank, **but that spends bell air**.
5. Pull the lever to surface. Loot is unloaded to the **cargo deck**. If the reserve hits 0,
   the bell surfaces on its own. **If you're not inside, you're left behind and die.**
6. After **3 dives** the quota is due. Use the **helm** (wheelhouse) to sail to shore.
7. Walk off the starboard gangway to **Marlow's Salvage**, sell, then take the helm to head back out.
   Leave without meeting quota and you're fired (game over).

**Death:** you lose everything you were carrying plus everything in the bell from that dive.
Cargo from earlier dives is safe. You respawn on the boat and the dive counts as used.

**What's on screen:** almost nothing, like Lethal Company. A crosshair, prompts, and a thin stamina
line at the bottom that appears when you sprint. There is no health bar: when you're badly hurt (under
25) the edges of the screen go red. Your **air** (5 min tank) and **depth** are on the **dive watch** on
your left wrist (hold V); it beeps when you're low. **Scrap** shows on the **scanner tablet** on your right
forearm (hold Q): a sweep radar that pings and lights up a blip for each piece of scrap within 45 m
(hollow = well above or below you, square = the bell). It never tells you what or how much: right-click
when you're right next to something to see its name and value. Quota, dives, wallet and cargo are on the
big retro screen in the **wheelhouse**; the bell has its own little screen for its air and load. The
**ship terminal** is a typed command line (HELP, STATUS, STORE, BUY, SITES, BESTIARY, EXIT).

## The shop (Phase 5)

Use the **ship terminal** in the wheelhouse and type `STORE` to see the catalogue, then
`BUY <item> [qty]` (e.g. `BUY FLARES 2`, `BUY SPEAR GUN`, `BUY TANK-95`) and answer `Y` to pay.
`DRONE` shows where your delivery is. A **drone** flies in from the horizon (~20 s), lowers a
**supply crate** onto the landing pad on deck and leaves. Walk up to the crate and press **E** to open it.
Orders made while the drone is out go on its next trip. Deliveries arrive even while you're diving.

| Item | Price | What it does |
|---|---|---|
| Flares (x3) | $20 | red light that burns forever |
| Flippers | $60 | +20% swim speed (long blue fins) |
| Headlamp | $45 | white beam, 22 m, about 7 min of battery |
| Pro Headlamp | $110 | wide bright beam with shadows, 40 m, 10 min battery |
| Tank-75 | $140 | 7.5 min of air (starter tank is 5 min) |
| Tank-95 | $260 | 9.5 min of air |
| Spear gun | $180 | see below; comes with 6 spears |
| Spears (x6) | $15 | refill for the spear gun's quiver |

**Wearing gear:** hold flippers, a tank or a headlamp and **left-click** to put it on: it leaves your
hands and stops using a slot. Putting on a second one of the same kind swaps them (the old one goes back
into your hands). **Worn gear is kept when you die**; anything in your hands is lost as usual. Headlamp
batteries recharge on the boat and inside the bell; the dive watch shows the battery (and your tank).

**Spear gun:** left-click fires where you're looking. It reloads itself (about 2 s) from the quiver on its
side: you can see how many spares are left on the model, and on your watch while holding it.
- Hit **scrap**: the line reels it straight back into your hands.
- Hit the **shark**: it's hurt and backs off. Three hits kill it.
- Hit a **moray**: it hides in its den for about 25 s.
- Hit **rock**: the spear sticks. Swim over and press E to pull it back out.
- To load a **spear bundle**, hold it and left-click (the spear gun must be in your inventory).

**Flares:** take them from the red crate on deck (6 to start). Left-click to light; they burn forever.
Hold one for a red light, or drop it to mark your path or light up an area.

## The Coral Reef

A fixed layout for now (everything comes from one seed, `LAYOUT_SEED` in `reef_site.gd`, so it can
become randomly generated per visit later). Most of the reef is a **coral maze**: raised coral
blocks and towers split by narrow sand channels about 3.5 m wide, with swim-through arches, sinkholes,
small sandy clearings and dips in the tops of the blocks.

| Area | Where (from the bell) | What's there |
|---|---|---|
| The Landing | under the boat | sandy plateau, seagrass, rays overhead |
| Coral Maze | everywhere around the landing | channels, arches, overhangs, rock shelters, eel dens, fish schools |
| The Sinkholes | scattered through the maze | deep pits with glowing anemones and plankton |
| Kelp Forest | south | tall swaying kelp with glowing seed pods, sandy dunes, turtles |
| The Sunken Sloop | south-west | a small wreck in a sandy hollow, better scrap |
| The Drop-off | west | coral-covered terraces falling into darkness; best scrap on the ledges, jellyfish |
| The Great Arch | north-east | landmark |

The area name appears on screen when you swim into it.

**The shark** shows up 35 s into your first dive of each quota (20 s on later dives). It cruises,
then notices you and **circles**, getting closer. When it stops, faces you and thrashes its tail
(you'll hear a sting), it's about to **charge**. If you swim away it **chases** you, speeding up the
longer the chase lasts: it catches a swimming diver in a few seconds and a sprinting one in under
20 s, then lunges with a shorter warning. A bite does 30 damage, then it backs off.
**Counter:** get somewhere too tight for it: a rock shelter (teal glow at the door), a narrow arch, a
gap under an overhang, or the bell. If it can't reach you for ~9 s it loses interest. When you're hurt
you leave a blood trail and it notices you from further away. You'll hear your heartbeat when it's
interested in you.

**Giant morays** live in dens in the coral walls (12 of them). When you get within 8 m their head
comes out, their eyes glow amber and they hiss: that's your warning. Hang around inside ~6 m and they
get angrier; come within 3 m and they attack at once. A provoked moray's eyes go red and it surges up
to **5 m** out of the hole after you and bites (20 damage), then pulls back in. They never leave the
den, so the counter is to **keep your distance** and pick another channel.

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
  Teleport to "Eel den" under Zones to look at an eel.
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
scripts/player/diver_rig.gd your visible body: first-person arms (swim strokes, holding) + legs and fins
scripts/world/              World (game flow), Boat, DivingBell, underwater visuals, audio director
scripts/world/locations/    Coral Reef dive site, Shore + merchant
scripts/world/reef/         procedural coral / kelp / rock / fish / shark meshes
scripts/creatures/          Shark and Eel AI, fish schools, ambient life (rays, turtles, crabs, jellyfish, gulls)
scripts/core/mesh_kit.gd    procedural mesh builder used for every model
scripts/core/shaders.gd     all shaders (caustics, water, sway, god rays, underwater screen...)
scripts/core/sfx.gd         every sound effect, synthesized at startup
scripts/ui/                 HUD, dev panel, menus
docs/                       design decisions, roadmap, architecture notes
tests/                      automated checks Claude runs before handing over a build (not part of the game)
```

To tune numbers (oxygen, bell air, quota growth, swim speed, sink rate…), everything is in
`scripts/core/balance.gd`.
