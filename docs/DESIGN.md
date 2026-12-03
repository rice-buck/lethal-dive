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
- HUD-less: air/depth on a wrist dive watch (hold V). No scanner (removed after feedback): loose scrap twinkles,
  glows with a small warm light and shimmers under your lamp; right-click shows name + value of adjacent scrap. Stamina line for sprinting; red screen edges under 25 HP, no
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
  Arch. The Spine was cut. **Random layout per visit** (GameState.reef_seed, rolled in World.travel_to): maze,
dens and landmark placement all come from it; drop-off always west, landing plateau always under the bell. Scrap is weighted by area: the sloop and the
  drop-off ledge use the richer "wreck" pool (risk/reward).
- Shipwreck (medium) — built in Phase 6, rebuilt in 6b as a **Titanic-size liner, generated per visit**
  (GameState.wreck_seed): ~225 m, 26 m beam, F-B decks in the hull + A Deck and the Boat Deck house; ~400 rooms.
  Bow-to-stern watertight compartments (15-20 m): forepeak, 1-2 cargo holds, 3-5 boiler rooms, engine room, 1-2
  holds, aft stores (multi-deck rooms, watertight doors along the bottom); cabin decks above (side corridors,
  outboard cabins, inboard cabins or a public room, stairwell/cargo trunk stacked through every deck with hatches);
  superstructure: Grand Staircase atrium with glass dome, lounges, suites; bridge, officers, wireless, gym.
  Ways in: breaches and gangway doors (mostly bell side), cargo trunks, deck hatches, promenade doors/windows,
  bridge windows, dome. 52 m deep; bell lands 16 m off her starboard side. Name welded on bow and stern. Debris
  field: fallen funnels, lifeboats, chairs, coal, suitcases, shoes. ~85% of scrap inside, weighted by room kind
  and depth. Wreck-only scrap: Brass Porthole, Pocket Watch, Ship's Wheel (2H). ROUTE on the terminal; the helm
  sails there (free until Phase 8 adds costs). You can switch site between dives; remaining dives carry over.
- Depths (very dangerous, dark) — Phase 7.

## Monsters (each has a *different* counter)
- **Three sharks (reef) — built:** one per territory (3 non-overlapping discs, r 40 m, centres 52 m from the bell,
  120° apart, rotated by the seed). They patrol only their territory, only start a hunt if you're inside it,
  follow you at most 10 m past its edge (SHARK_LEASH), and only one shark hunts at a time (a shared "hunter" token).
- **Shark behaviour:** patrol → circling (tightening) → telegraph (stop, face you, tail thrash, sting) → charge
  → bite (30) → retreat. If you flee it chases (5.6 → 6.8 m/s over 8 s) and lunges when it gets within 9 m, so you
  can't simply out-swim it in open water (only a sprint in flippers can). Too big for gaps under ~1.7 m: shelters
  have 1.4 m doors, the bell door is 1.1 m, some arches and overhangs are tight. Gives up after ~9 s unable to reach
  you. Under 70 HP you leave a blood trail and it detects you from 1.6x further away.
- **Giant moray (reef) — built:** lives in a den in the coral wall, never leaves it. Hidden → watching (head out,
  amber eyes, hiss, within 8 m; lingering within 6 m builds anger) → provoked chase (red eyes, comes up to 7 m out
  of the hole for up to 8 s, 20 damage bite) → retract (3 s cooldown). 9 m body; the hidden part runs back into
  the rock and down. Counter: keep your distance.
- **Bell door — built:** hinged, porthole window; shut while travelling, open on deck/seafloor.
- **Haunted divers (wreck) — built, rebuilt in 6b:** three, one per third of the ship (territories; chase
  anywhere aboard, wander home after). Brass Mark V helmet with a skull behind the glass, inflated canvas suit, lead
  boots, bony hands, cut air hose, spear gun. Procedural skeleton (IK arms on the gun, FK legs): plodding walk with
  boot clanks, swims (tipped forward, frog kick, free-arm stroke) when chasing or going through hatches, stands in
  doorways turning his helmet. Moves only along the room graph (never leaves the ship), shoots out of openings.
  Wander → investigate (hears sprinting within 12 m, any swimming within 5 m) → **notice** (freezes 0.7 s, head
  snaps to you, eyes flare, sting) → hunt (sees 24 m / 36 m with your lamp, 140° view; swims 3.5 m/s) → aim (0.95 s,
  red, ratchet click; leads your movement; breaking line of sight cancels) → fire (35 dmg, 18 m/s) → 4.5 s reload,
  during which he charges at 4.2 m/s to club you (25). Searches 15 s after losing you. 3 spear hits banish him for
  60 s. Quiet for the first 20 s of a dive. Counter: break line of sight, change rooms, leave his territory, lamp off.
- **Octopus (depths):** camouflaged in rocks, fast ambush, grab that slowly kills. Counter: **light** — a strong
  headlamp or a flare makes it let go / back off. Solo needs a struggle/escape mechanic.

## Scrap
Rubber Duck, "World's Best Dad" Mug, A Whole Toilet (2H), Porcelain Doll, Ship's Bell (2H), Message in a Bottle
($5–200 random), Gold Tooth, Waterlogged Laptop, Mannequin Head, Captain's Hat, Treasure Chest (2H, depths only),
Brass Porthole, Pocket Watch, Ship's Wheel (2H) (wreck only).

## Later ideas (kept for later phases)
- Decompression sickness (ascending too fast from the depths hurts).
- Sonar pinger that shows scrap but attracts monsters.
- Lift bags for heavy loot.
