# Design decisions (agreed with Rhys)

## Core
- Lethal Company structure, underwater. Horror tone like Subnautica: deeper = darker = scarier.
- **Co-op with proximity chat is the goal**, but the game is built **solo first** with co-op kept in mind (see ARCHITECTURE.md).
- Engine: Godot 4, 3D, first person, desktop. Low-poly / graybox look for now.

## Boat (home base)
- Medium boat, diving bell hanging off the stern on an A-frame.
- Ship computer (terminal) for ordering equipment (Phase 5). Drone landing pad for deliveries (Phase 5).
- The boat travels between dive sites; travel costs money (Phase 8) so you can't jump to dangerous maps early.
- You can choose to stay on easier maps; they just pay less. Harder map = more valuable scrap.

## Diving bell
- The only way down and back. You must be inside when it leaves the bottom or you're left behind (death).
- **Air reserve per dive** (20 min). Drains while the bell is down. Refilling your tank in the bell spends it
  (0.5 reserve-second per tank-second). At 0 the bell surfaces automatically.
- **Volume-based storage** (30 units). Items snap onto racks/floor spots. No physics stacking.
- Loot is unloaded onto the cargo deck when the bell surfaces.

## Quota
- **3 dives per quota.** You only sell when the quota is due (at the shore).
- Money from selling stays with you (spend it in the shop from Phase 5). Overshooting quota is fine.
- Quota grows each cycle: `next = current × 1.3 + 60` (±random), rounded to $5.
- Leave the shore without meeting quota → fired (game over).

## Death (solo)
- Lose everything carried + everything in the bell from that dive. Earlier cargo is safe.
- The dive is used up. Respawn on the boat.

## Player
- Starter tank: 5 min. Shop tanks: 7.5 min, 9.5 min (Phase 5).
- HUD-less: air/depth on a wrist dive watch (hold V), scrap on a forearm radar tablet (hold Q; location only),
  right-click shows name + value of adjacent scrap. Stamina line for sprinting; red screen edges under 25 HP, no
  health bar. Run stats on the retro wheelhouse CRT and the bell's CRT; the terminal is a typed command line.
- Flippers: **+20%** speed — built.
- Headlamp / pro headlamp — built (F toggles; battery recharges on the boat / in the bell). Needed for wreck and depths.
- Spear gun — built: reels in scrap, 40 damage to the shark (100 HP, it retreats when hit), sends morays into hiding,
  spears stuck in rock can be pulled back out. Spare spears shown on the model.
- Gear is worn by left-clicking it; same-kind swaps; **worn gear survives death**, held items don't.

## Shop (Phase 5 — built)
- Typed terminal commands (Lethal Company style): STORE, BUY <item> [qty] + Y/N confirm, DRONE.
- Paid on confirm. A drone delivers a crate to the pad (~6 s prep + ~14 s flight); later orders ride the next trip.
- Prices in `Balance.STORE`.
- **Buoyancy:** carried weight makes you sink and slows you. Heavy items are two-handed.
- 4 inventory slots, scan with right click.

## Flares (built now)
- Red light with a fixed radius, burns forever once lit. Hold it or set it down.
- For tracing your steps or lighting a room without a flashlight.

## Maps
- Coral Reef (shallow, low danger) — built in Phase 4, rebuilt after feedback as a dense Subnautica-style
  coral maze (Voronoi cells → raised blocks/towers, sinkholes and clearings split by ~3.5 m channels, arches,
  divots). Areas: The Landing, Coral Maze, The Sinkholes, Kelp Forest, The Sunken Sloop, The Drop-off, The Great
  Arch. The Spine was cut. Fixed layout for now from one seed; random generation later = a new seed per visit. Scrap is weighted by area: the sloop and the
  drop-off ledge use the richer "wreck" pool (risk/reward).
- Shipwreck (medium) — Phase 6. Depths (very dangerous, dark) — Phase 7.

## Monsters (each has a *different* counter)
- **Shark (reef) — built:** patrol → circling (tightening) → telegraph (stop, face you, tail thrash, sting) → charge
  → bite (30) → retreat. If you flee it chases (5.6 → 6.8 m/s over 8 s) and lunges when it gets within 9 m, so you
  can't simply out-swim it in open water (only a sprint in flippers can). Too big for gaps under ~1.7 m: shelters
  have 1.4 m doors, the bell door is 1.1 m, some arches and overhangs are tight. Gives up after ~9 s unable to reach
  you. Under 70 HP you leave a blood trail and it detects you from 1.6x further away.
- **Giant moray (reef) — built:** lives in a den in the coral wall, never leaves it. Hidden → watching (head out,
  amber eyes, hiss, within 8 m; lingering within 6 m builds anger) → provoked chase (red eyes, surges up to 5 m out
  of the hole, 20 damage bite) → retract (3 s cooldown). Counter: keep your distance.
- **Haunted diver (wreck):** hunts you, spear gun with slow reload, can't leave the wreck. You hear his
  regulator breathing and see his bubbles first. Counter: break line of sight, change rooms, leave his search radius.
- **Octopus (depths):** camouflaged in rocks, fast ambush, grab that slowly kills. Counter: **light** — a strong
  headlamp or a flare makes it let go / back off. Solo needs a struggle/escape mechanic.

## Scrap
Rubber Duck, "World's Best Dad" Mug, A Whole Toilet (2H), Porcelain Doll, Ship's Bell (2H), Message in a Bottle
($5–200 random), Gold Tooth, Waterlogged Laptop, Mannequin Head, Captain's Hat, Treasure Chest (2H, depths only).

## Later ideas (kept for later phases)
- Decompression sickness (ascending too fast from the depths hurts).
- Sonar pinger that shows scrap but attracts monsters.
- Lift bags for heavy loot.
