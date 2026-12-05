# Lethal Dive — prototype (Phases 0–8)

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

## Co-op (Phase 8)

Up to **4 divers**. Mac and Windows play together. Everyone needs the **same version** of the game
(the same commit from GitHub); a mismatched copy is refused with a message saying so.

**Host:** main menu → **Co-op** → type your name → **Host a game**. You're on the boat right away;
friends join while the bell is on deck (they can't drop in mid-dive). The pause menu shows the
address to give them.

**Join:** main menu → **Co-op** → type the host's address → **Join**.

- **Same Wi-Fi / LAN:** use the address in the host's pause menu (e.g. `192.168.1.20`).
- **Over the internet without Steam:** the host forwards **UDP port 24070** on their router to their
  computer and gives you their public IP. (Or both install a free LAN-over-internet tool such as
  Tailscale and use its address.)
- **Steam:** needs the GodotSteam add-on (see below). Host → **Host a game on Steam**, then pause →
  **Invite Steam friends**, or friends use **Join Game** on your Steam profile. No ports to open.

**Voice chat:** proximity voice is on by default (open mic: it only sends while you're talking).
Switch to push-to-talk (hold **T**) or mute your mic in the Co-op menu. Voices come from each diver,
get quieter with distance, and are *not* muffled underwater yet. Dead divers can talk to each other;
the living can't hear them. On a Mac the first time you host or join, macOS asks to let Godot use the
microphone: say yes.

**Rules:** one shared wallet and quota (it scales with crew size: +45% per extra diver, and there's
+30% scrap per extra diver; from 3 divers there's an extra olm and an extra haunted diver). Whoever is
inside the bell when it surfaces lives. Die on a dive and you drop what you carried (a crewmate can
still bring it back) and watch a living crewmate (left click = next one) until the bell comes home.
If the whole crew dies, the bell's loot is lost.

### Steam setup (optional)
1. In the Godot editor: **AssetLib** tab (top middle) → search **GodotSteam GDExtension 4.4+** →
   **Download** → **Install** (it goes into `addons/godotsteam`). Restart the editor once.
2. Have the Steam app running and logged in. Each player needs their own Steam account.
3. Until Lethal Dive has its own Steam page it uses Valve's free test app (id 480), so Steam shows
   you as playing "Spacewar". That's normal.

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
| Show name + value of scrap right next to you | Right click |
| Headlamp on/off (once you wear one) | F |
| **Hold your breath** (no bubbles, no noise; drains stamina) | **Hold Q** |
| Put on gear / fire spear gun / load spears / light flare / lay guideline | Left click |
| Inventory slots | 1–4 / mouse wheel |
| Push to talk (co-op, if switched on) | Hold T |
| Spectating (dead in co-op): next diver | Left click |
| Pause | Esc |
| **Dev panel** | **` (backtick)** or F1 |
| God mode / noclip | F2 / F3 (Mac: may need fn) |

## The loop

1. **Boat** at the Coral Reef. Walk to the yellow **diving bell** at the stern and pull its **lever** (E).
2. The bell sinks to the seafloor. The **bell's air reserve** (20 min) starts draining.
3. Swim out, find scrap (it glints and glows, right-click next to it for its value), carry it back. **Drop it inside the bell (G)** to stow it.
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
your left wrist (hold V); it beeps when you're low. There's no scanner: **loose scrap gives itself away**:
it twinkles every couple of seconds, glows with a small warm light (you'll spot it in a pitch-dark
room), and shimmers with a band of light when your lamp is on it. It never tells you what or how much:
right-click when you're right next to something to see its name and value. Quota, dives, wallet and cargo are on the
big retro screen in the **wheelhouse**; the bell has its own little screen for its air and load. The
**ship terminal** is a typed command line (HELP, STATUS, STORE, BUY, SITES, ROUTE, BESTIARY, EXIT).

**Retro screen filter:** the game is drawn through a Lethal Company-style filter: low resolution,
dark ink outlines, posterized colours with dithering, then a worn CRT / VHS tape (scanlines, wobbling
lines, a tracking band drifting down, colour bleed, grain, vignette). Getting hit glitches the tape.
Text and menus stay sharp. Turn it on/off from the main menu or the pause menu (remembered between
sessions); the dev panel also has a resolution slider (240–720 lines, default 400).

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

**The bell door:** the bell has a steel door with a round porthole. It swings shut when the bell
leaves the deck and stays shut all the way down (and all the way up), so you can't swim out mid-trip;
it opens on the seafloor and back on deck.

**Swimming:** swimming backwards (S) has its own animation: you stay upright, fin backwards with
your knees up, and push the water forward with your hands. If you ever get wedged between rocks or
coral, keep pushing for a moment: you'll be popped to the nearest open spot.

**Flares:** take them from the red crate on deck (6 to start). Left-click to light; they burn forever.
Hold one for a red light, or drop it to mark your path or light up an area.

## The Coral Reef

**Randomly generated:** every time you sail to the reef (new game, or coming back from selling) you
get a new layout from a fresh seed: a new maze, new spots for the kelp forest, the wreck and the
Great Arch, new moray dens. The three dives of one visit share the same layout. The drop-off is always
on the west side and the bell always lands on the sandy plateau. (Dev panel: "New random reef"; the
seed is shown in the inspector.) Most of the reef is a **coral maze**: raised coral
blocks and towers split by narrow sand channels about 3.5 m wide, with swim-through arches, sinkholes,
small sandy clearings and dips in the tops of the blocks.

| Area | Where (from the bell) | What's there |
|---|---|---|
| The Landing | under the boat | sandy plateau, seagrass, rays overhead |
| Coral Maze | everywhere around the landing | channels, arches, overhangs, rock shelters, eel dens, fish schools |
| The Sinkholes | scattered through the maze | deep pits with glowing anemones and plankton |
| Kelp Forest | north or south | tall swaying kelp with glowing seed pods, sandy dunes, turtles |
| The Sunken Sloop | west | a small wreck in a sandy hollow, better scrap |
| The Drop-off | west | coral-covered terraces falling into darkness; best scrap on the ledges, jellyfish |
| The Great Arch | east, across from the kelp | landmark |

The area name appears on screen when you swim into it.

**Three sharks**, each with its own territory: the reef around the landing is split into three
patches (120° apart, different every visit), and each shark patrols only its own patch. They arrive
one by one (35 s into the first dive of a quota, 20 s on later dives, then 15 s apart). Only one shark
hunts you at a time, so they never gang up, and a shark gives up and swims home if you leave its
territory (it'll follow you about 10 m past the edge, no further). The sandy plateau under the bell
isn't in any territory. (Dev panel → Zones has a teleport to each territory.)

Each shark cruises,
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
up to **7 m** out of its hole after you (for up to ~8 s) and bites (20 damage), then slides back in. They never leave the
den, so the counter is to **keep your distance** and pick another channel.

## The Shipwreck (Phase 6)

**Getting there:** on the ship terminal type `SITES`, then `ROUTE WRECK`, then use the helm. You can
switch between the reef and the wreck between dives (your remaining dives carry over); when the quota is
due you still sail to shore first, and after selling the helm takes you to whichever site you routed.

**The wreck:** an ocean liner the size of the Titanic (about 225 m long, 26 m wide, seven decks),
sitting upright 52 m down, with the bell landing on the seabed about 16 m off her starboard side. **Every
visit is a different ship**: a new name (welded in steel letters on her bow and stern, with her home port),
new compartments, new rooms, new ways in. Bring a headlamp.

| Deck | What's there |
|---|---|
| Boat Deck house | the bridge (blown-out windows), wheelhouse, chart room, officers' and captain's quarters, wireless room, gymnasium; broken funnels and empty davits outside |
| A Deck | the **Grand Staircase** (two decks tall, under a glass dome you can swim down through), lounges, smoking room, reading room, café, parlour suites; the promenade runs outside it |
| B to D Decks | long side corridors with cabins either side, stairwells, and big rooms in the middle: dining saloons, library, swimming bath, Turkish bath, galley, hospital, post office... |
| D to F Decks | the lower ship: forepeak stores, cargo holds (with hatch trunks up to the deck and the odd motor car), 3-5 boiler rooms, the engine room, aft stores; watertight doors link them along the bottom |

**Ways in:** hull breaches and open gangway doors (mostly on the side facing the bell), the cargo hatch
trunks and deck hatches, the promenade doors and broken windows, the bridge windows, and the Grand
Staircase dome. Inside, stairwell hatches go up and down through every deck. Most scrap is inside, with
better odds deeper down and in the grand rooms. Wreck-only scrap: **Brass Porthole**, **Pocket Watch**,
**Ship's Wheel** (two-handed). Outside: a debris field of fallen funnels, lifeboats, deck chairs, coal,
suitcases and shoes.

**The drowned divers.** Three of them, each haunting his own third of the ship. A brass helmet with a
**skull behind the glass**, bony hands, lead boots, a spear gun.
- You'll **hear them first**: slow regulator breathing, and the **clank of lead boots** on the deck plates
  as they walk. Their bubbles rise through the decks. They stop in doorways and slowly turn their helmets,
  looking.
- When one **spots you** he freezes, his head snaps round, his eyes flare and you hear it. Then he comes:
  he **swims** after you (body tipped forward, legs kicking), faster than he walks.
- Helmet and eyes **green** = searching, **orange** = hunting, **red** = aiming (with a ratchet click).
  About a second later he fires, aiming where you're swimming to. Spears hurt (35) but are slow enough to
  dodge.
- He then **reloads for about 4.5 s**, and he'll charge in to club you with the gun butt (25) if you're
  close. That window is your chance to break away.
- He sees you much further with your headlamp on, hears you sprint-kicking within 12 m, and notices you
  swimming right past him.
- **Lose him:** break line of sight, change rooms, get out of his third of the ship. He searches where he
  last saw you for a while, then goes back to wandering. They **never leave the ship**, but will shoot
  through windows, hatches and breaches. Three hits with your spear gun drive one off for a minute.
  (`BESTIARY DIVER` on the terminal.)

## The Blue Hole (Phase 7)

**Getting there:** `ROUTE BLUE HOLE` on the terminal, then the helm. A round blue hole in the seabed
34 m down drops into the **Entrance Cavern** (about 47 m), where the bell lands. **Every visit is a new
cave.** Bring a headlamp, and a **guideline reel** ($40 at the terminal).

**The cave:** about 230 chambers joined by passages, spreading 90-140 m from the hole in every direction
and sinking to about 128 m. That's roughly the footprint of the liner, but with no decks or corridors to
follow, so it's very easy to get lost. Most rooms are small; a few are big halls (The Cathedral, The
Ballroom...) and one is **The Abyss**, at the bottom of a great shaft, ringed by rooms of its own.
Passages come in kinds: tunnels, wide galleries, **low crawls**, tall narrow **rifts**, **squeezes** only
a diver fits through, and **chimneys** going up or down. Loops make it a maze; dead ends are common. Scrap
likes dead ends, deep rooms and the remains of lost divers. Inside: stalactites, stalagmites, columns,
flowstone curtains, fallen boulders, **crystal grottos** and **glowworm grottos** (each glows its own
colour, so they work as landmarks), blind white cave fish and shrimp.
Cave-only scrap: **Geode**, **Ammonite Fossil**, **Gold Nugget**, **Old Dive Light**, **Lost Dive Computer**.

- **Finding your way:** daylight dies within ~20 m of the hole. Earlier divers left **old guidelines**:
  frayed lines tied off along some passages, with line arrows that always point **out**. Some of them
  end at what's left of the diver who laid them. Your own **guideline reel**: click to tie off and start
  laying, click again to stop. It pays out a faintly glowing line behind you, tying off around corners,
  with arrows every 5 m pointing back the way you came. 400 m per dive; it keeps laying while you hold
  something else, and stops if you drop it.
- **Air bells:** a few rooms trap a dome of air in their ceiling. Swim up into one to breathe: you tread
  water with your head in the air, it tops your tank up and recharges your headlamp until that bell's air
  goes stale. Your breath fogs in there.
- **Collapses:** now and then a passage comes down: behind you as you leave it, or in front of you as you
  head for it. It's a redirection, not a trap: a passage only collapses if every room can still be reached
  another way, so there's always another route back. When it comes down it's sealed solid, wall to wall:
  no squeezing past. A few per dive at most, never in the first 40 s; the cave settles between dives.
- **Loose stalactites:** a few of the big ones hang by a thread. Listen for **grit trickling** and
  pebbles ticking, look for the hairline crack at the root. Swim under one and it cracks, shakes for
  a second and drops (40 damage). Move sideways.

**The olm.** Three of them, each roaming its own sector of the cave and often prowling towards
wherever you are,: a blind white salamander seven metres
long with blood-red gills. It has no eyes; it **hunts by sound**. It hears your finning (more when you
sprint), every breath you exhale (your bubbles), your spear gun, scrap you drop, falling rock. Listen for
its **clicking**; it lifts its head and sweeps it side to side when it's listening. When it has you it
comes fast and lunges (45). **Counter:** stop moving and **hold your breath (Q)** until it loses you, or get
somewhere it can't follow: **squeezes, rifts and low crawls are too tight for it.** Spears drive it off
(`BESTIARY OLM`).

**The anglerfish.** Hangs in the dark at the back of quiet side rooms, tail to the wall: a huge
head that's nearly all mouth, long glassy fangs. The lost divers at the end of the old lines mostly
met one, and it's often still there. From
its head a thin rod arches out over the floor, and on the end hangs its lure: a little trinket with
**exactly the same drifting motes as scrap**, and even an "E: Pick up..." prompt. Reach for it, or swim
up to it, and the jaws come out of the dark (80). **Tells:** it floats a hand above the floor and bobs,
a thread runs up from it into the dark, right-click shows **???**, and there's a creak and a twitch just
before it strikes. A spear makes it hide for a while; three kill it (`BESTIARY ANGLER`).

**Sea mines (Shipwreck and Blue Hole).** Old contact mines on chains: around the wreck in the open
water off her sides and ends, and in some of the bigger cave rooms. Never alongside the hull, by the
bell or across the way between a room's entrances. Touch one and it goes off: instant death within
about 4 m, heavy damage to 9 m, and every olm hears it. The chain clinks when you're close. A spear
sets one off from a distance (`BESTIARY MINE`).

## Dev / sandbox mode

**Sandbox Mode** (main menu) starts with god mode and the inspector on, unlimited flares and $9999.
The **dev panel** (` or F1) works in normal games too:

- **Cheats & view:** god mode, noclip, infinite/fast bell, fullbright (no fog), inspector readout,
  scrap markers through walls, time scale, noclip speed.
- **Player:** refill, set low O₂, damage, kill (to test death).
- **Teleport:** deck, inside the bell, seafloor, nearest scrap, merchant.
- **Items:** spawn any item, put it in your hand, reroll scrap, new random reef, sail straight to the
  shipwreck / reef / caves / shore, add scrap to cargo, drop all.
- **Bell:** force lower/raise, set its air.
- **Zones:** teleport to any area of the current map.
- **Monsters:** toggle monsters on/off, AI debug labels, spawn a shark in front of you, make it charge, remove it,
  make the wreck diver hunt you, make the nearest olm hear you, collapse a nearby cave passage, drop the
  nearest loose stalactite.
  Teleport to "Eel den" under Zones to look at an eel.
- **Run:** money, skip dive, make the quota due, count the quota as met, sail anywhere, trigger game over.

With **Inspector** on, aim at anything (items, bell, levers, terrain) to see its live data.

## Project layout

```
scenes/main.tscn            entry scene (just runs scripts/core/main.gd)
scripts/autoload/           GameState (run progress), Dev (cheat flags)
scripts/core/               main flow, Balance (ALL tuning numbers), input map, physics layers, build helpers
scripts/data/item_db.gd     every item + spawn pools per map
scripts/items/              Item (scrap), Flare, gear, spear gun, guideline reel
scripts/player/player.gd    diver controller, oxygen, inventory, scanning
scripts/player/diver_rig.gd your visible body: first-person arms (swim strokes, holding) + legs and fins
scripts/world/              World (game flow), Boat, DivingBell, underwater visuals, audio director
scripts/world/locations/    Coral Reef, Shipwreck and Blue Hole dive sites, Shore + merchant
scripts/world/wreck/        the wreck: rooms, doors, hatches, props, lights, the diver's room graph
scripts/world/cave/         the Blue Hole: generator (distance field + surface nets on worker threads),
                            decoration, collapses (rubble), loose stalactites
scripts/world/reef/         procedural coral / kelp / rock / fish / shark meshes
scripts/creatures/          Shark, Eel, Haunted Diver, Olm and Anglerfish AI, fish schools, ambient life (rays, turtles, crabs, jellyfish, gulls)
scripts/core/mesh_kit.gd    procedural mesh builder used for every model
scripts/core/shaders.gd     all shaders (caustics, water, sway, god rays, underwater screen...)
scripts/core/sfx.gd         every sound effect, synthesized at startup
scripts/ui/                 HUD, dev panel, menus
docs/                       design decisions, roadmap, architecture notes
tests/                      automated checks Claude runs before handing over a build (not part of the game)
```

To tune numbers (oxygen, bell air, quota growth, swim speed, sink rate…), everything is in
`scripts/core/balance.gd`.
