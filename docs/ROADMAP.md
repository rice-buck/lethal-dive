# Roadmap

Each phase ends with something playable for feedback.

| Phase | Content | Status |
|---|---|---|
| 0. Setup | Project, structure, input, balance file, menus, sandbox/dev mode | ✅ built |
| 1. Swimming | Swim/walk controller, underwater fog & light by depth, marine snow, oxygen, drowning, flares | ✅ built |
| 2. Bell loop | Boat graybox, bell lower/raise, bell air reserve, carrying, weight/buoyancy, two-handed items, stowing, unload to cargo | ✅ built |
| 3. Scrap & economy | Item set, reef scrap spawns, scanning, shore + merchant, quota (3 dives), game over, death penalty | ✅ built |
| 4. Coral reef + shark | Designed reef, shark AI, visual overhaul (boat, bell, items, water, caustics, god rays), animation, synthesized audio | ✅ built |
| 4b. Reef feedback | Coral maze rebuild (Spine removed), eels, harder shark (chase + lunge), visible diver body + swimming arms, held items locked to view, floating labels removed | ✅ built |
| 5. Shop & equipment | Terminal store (BUY + confirm), drone delivery + supply crate on the pad, tanks (7.5/9.5 min), flippers (+20%), headlamps (F, battery), spear gun (reel scrap, hurt shark, scare morays), spears + flares for sale | ✅ built |
| 6. Shipwreck + haunted diver | Sunken steamer with 14 rooms on 4 levels (holds, engine room, cabins, galley, mess, captain's cabin, radio room, bridge), doors/hatches/hull breach, debris field, rust shader, 3 wreck-only scrap items; haunted diver (breathing + bubbles, wander/investigate/hunt/aim/search, slow reload, shoots out of openings, never leaves the ship, 3 spears banish him); terminal ROUTE + SITES, helm sails to the chosen site | ✅ built |
| 7. The Blue Hole | Cave map generated per visit (~230 chambers, mostly small, down to ~128 m, squeezes/rifts/crawls/chimneys/the Abyss shaft, loops + dead ends), formations, crystal + glowworm grottos, air bells, old guidelines + skeletons, passage collapses that never cut you off, loose stalactites; olm (blind, hunts by sound, hold breath with Q, too big for tight passages), anglerfish (lure mimics scrap); guideline reel; 5 cave scrap items; scrap now shows drifting motes instead of a glow | ✅ built |
| 8. Co-op | Up to 4 divers, Mac + Windows together: host/join over IP (LAN or port-forwarded) or Steam lobbies (with the GodotSteam add-on); host-authoritative items/bell/monsters/money; every diver visible with name tags; proximity voice chat (ADPCM, open mic or push-to-talk; dead talk to the dead); Lethal Company death rules + spectating; quota/scrap/monster scaling by crew size; late joining while the bell is on deck | ✅ built |
| 9. The depths + octopus | Dark open map, octopus camouflage/ambush/grab, light as the counter | |
| 10. Travel & balance | Map selection at the helm with travel costs, full-run tuning | |
| 11. Horror polish | Audio (most important), real models, menus, saving, underwater-muffled voices | |

| 4c. HUD & gear | Watch (V) + scanner tablet (Q), stamina, no health/air bars, retro ship/bell screens + typed terminal, moray redesign, GPU fish schools, treading-water arms | ✅ built |

| 5b. Feedback round | Random reef per visit, moray comes out 7 m + head fixed to body, turtle direction, terminal keeps focus, unstuck + fewer snag colliders, back-swim animation, bell door with porthole | ✅ built |

| 6b. Wreck feedback | Titanic-size liner generated per visit (~400 rooms, 7 decks, Grand Staircase, boiler/engine rooms, holds), name welded on the hull, 3 divers rebuilt (skeleton + IK, walk/swim animations, notice, lead aiming, gun-butt charge), scanner removed and scrap glints/glows, sharper filter | ✅ built |

## Phase 7b (after Rhys's first look at the caves)
- Rock redesigned: the distance field now carries ridged knobs, blocky cellular facets and limestone bedding
  ledges (squeezes only ever get cut wider); the rock shader adds faceted shading, pitted grain at three scales,
  sparse long fractures, per-bed tones, laminations, iron streaks, manganese, flowstone and silt; floors get
  scree. Formations lost the checker speckle.
- Bug: a shell of rock floated over the blue hole (chunks above the seabed started as solid rock). Fixed.
- Warning sign rebuilt: enamel plate with skull and crossbones, rust and grime, on two posts; lettering fitted
  inside the border; placed clear of the bell.
- Olm got stuck: its path graph is now checked against the real rock (legs too tight are bent round or dropped,
  nodes nudged off walls), it picks roam goals it can actually reach, and a watchdog re-plans or slips it back
  onto the graph; nosing at a gap it can't fit through, it gives up and searches.
- Lines have physics: Verlet rope (Rope) that sags, drapes over rock and drifts in the current; the reel's line
  swings live behind you; old lines sag, some are broken with a frayed end lying on the floor.
- Collapses really block now: the passage is filled with solid rock in the distance field (thick plug whose rim
  is checked buried in rock all round), chunks re-meshed on worker threads; tested with a flood fill. Plugs are
  undone between dives.

## Phase 8: co-op
- Main menu → Co-op: your name, Host (IP), Host on Steam, Join by address, voice mode, mic on/off.
- The host runs the game; clients ask for actions (pick up, drop, use, levers, buy, sell, route) and
  the host carries them out and tells everyone. Each player moves their own diver.
- Items and monsters are rebuilt on every machine from the host's seeds, so they look identical.
- Dive sites are generated locally from the shared seed; the bell waits until every diver has
  finished building the site ("Waiting for X to come aboard").
- Death: drop your carried items where you died, spectate a living crewmate, wake up on deck when
  the bell surfaces. Whole crew dead = bell loot lost. Anyone not in the bell when it surfaces dies.
- Quota +45% per extra diver (set when the cycle starts, follows joins/leaves until the first dive
  or sale); +30% scrap per extra diver; 3+ divers add one olm and one haunted diver.
- Proximity voice: 16 kHz mono, 4:1 ADPCM (~8 kB/s while talking), 40 m range, not muffled yet.
- Steam: lobby + invites + "Join Game", messages over Steam's relay (no ports), test app 480 until
  there's a real Steam page. Needs the GodotSteam add-on; the game runs fine without it.
- Tests: `tests/net_test.tscn` runs a host and a client against each other (reef dive, shop + crate,
  shipwreck dive, death + spectating); `tests/voice_test.tscn` checks the voice codec.

## Feedback wanted after Phase 8
- Does it run on both machines together (Mac + PC on the same Wi-Fi is the easiest first test)?
- Do other divers move smoothly? Any items that end up in different places on two screens?
- Voice: loud enough, quiet enough at a distance, any crackle?
- Quota scaling: does a crew of 2/3/4 feel as tight as solo?
- Steam (if you add the add-on): does hosting/inviting work? This part couldn't be tested here.

## Phase 7c
- Bell lands on a level pad in the Entrance Cavern (no rock or old lines through its floor).
- Bell lever: up when docked; pulled down towards you when diving; stays there.
- Olms: 3 of them, roam faster (2 m/s), and 45% of their roams head roughly for where you are.
- Anglerfish remodelled after Rhys's reference (deep-sea angler, fangs, fins); hovers tail-to-wall;
  most skeletons at the ends of old lines now have one waiting by them.
- Sea mines on the Shipwreck (12) and in the Blue Hole (9): touch = death, spear sets them off,
  chain reactions, olms hear the blast.
- Water seen from above: clear at the reef, murky (opaque past a metre or two) at wreck and caves.
- Healed to full when the bell brings you back up.

## Feedback wanted after Phase 7
- Getting lost: too easy, too hard? Did the old guidelines, glowworm grottos and your reel help? (map size:
  `Cave._gen_layout` target chamber count; reel: `REEL_LENGTH`)
- The olm: can you hear it coming? Does holding your breath feel like a fair escape? (`OLM_*`, `NOISE_*`,
  `BREATH_HOLD_SECONDS`)
- The anglerfish: did it fool you? Too punishing at 80 damage? (`ANGLER_*`)
- Collapses and stalactites: annoying in a good way, or just annoying? (`COLLAPSE_*`, `STALACTITE_*`)
- Scrap motes: easy enough to spot without being a beacon?
- Performance on your Mac: how long does the trip to the Blue Hole take to load, and any stutter inside?

## Feedback wanted after Phase 6b
- The liner: is she too big or too maze-like for one tank of air? Any room you couldn't get into or out of?
- The divers: scary now? Too hard with three? (`WRECK_DIVERS`, `DIVER_HUNT_SPEED`, `DIVER_AIM_TIME`, `DIVER_RELOAD`)
- Without the scanner, can you still find scrap? Too obvious / not obvious enough?
- Filter: still soft? (dev panel resolution slider)

## Feedback wanted after Phase 6
- The diver: too easy / too hard to get away from? (`DIVER_HUNT_SPEED` 3.0, `DIVER_RELOAD` 5.5 s, `DIVER_SIGHT` 22 m, 34 m with your lamp on)
- Can you hear him early enough? Is the green → red helmet warning readable?
- The wreck: too dark, too maze-like, or too small? Any room you got stuck in?
- Is the scrap inside worth the risk compared to the reef?

## Feedback wanted after Phase 5b
- Random reefs: any layouts that feel broken (dead ends, unreachable areas)? Tell me the seed from the dev inspector.
- Moray chase: how far / how long feels right? (`EEL_CHASE_RANGE` 7 m, `EEL_CHASE_TIME` 8 s)
- Still getting stuck anywhere?

## Feedback wanted after Phase 5
- Prices: too cheap / too expensive against the first quotas? (`Balance.STORE`)
- Drone: ~20 s from order to crate. OK, or should it only arrive between dives like Lethal Company?
- Worn gear survives death: keep that, or lose it like held items?
- Spear gun: too strong against the shark (3 hits)? Is reeling scrap in fun or too easy?
- Headlamp battery length (7 / 10 min).

## Feedback wanted after Phase 4c
- Watch/tablet: easy to read? Radar range (45 m) and sweep speed OK?
- Stamina: 6 s of sprint, refills in 5 s. Too stingy / too generous?
- 5 min tank: too tight with the bell refills?
- Morays: scary enough? Do they come out too far / too fast?
- Terminal: do you like typing commands (Lethal Company style) for ordering in Phase 5?

## Feedback wanted after Phase 4b (answered)
- Shark: is the chase the right difficulty now? (`SHARK_CHASE_SPEED`, `SHARK_CHASE_SPEED_MAX`, `SHARK_CHASE_RAMP_TIME`)
- Eels: is the warning (glowing eyes + hiss) readable? Reach (3 m) and bite (20) OK? Too many / too few dens?
- Maze: density, channel width (`CH_HALF`), how lost you get. Is this the version to turn into random generation?
- Body: arm strokes, held item position, what you see when you look down.

## Feedback wanted after Phase 4 (answered)
- Shark: too easy / too scary? Circle time (7–12 s), telegraph (1.1 s), bite (35), spawn delay (45 s / 25 s).
- Can you read the "about to charge" warning in time? Are the tunnels/shelters easy enough to find?
- Map: which areas feel good, which feel empty? Is the drop-off scary enough?
- Look: water colour, fog distance, god rays, caustics: too much or too little?
- Sound: ambience, heartbeat, sting. Anything annoying?
- Boat and bell design: anything you want changed?

## Feedback wanted after Phases 0–3 (answered)
- Does swimming feel good? Too floaty / too fast / too slow? (`SWIM_SPEED`, `SWIM_ACCEL`)
- Is the bell air (20 min) + tank (8 min) a good clock? Too generous?
- Does carrying heavy loot (sinking) feel good or annoying? (`SINK_PER_LB`)
- Is the bell's 30 capacity the right "cram" pressure?
- Is the first quota ($130) too easy for 3 reef dives?
- Underwater look: fog too thick/thin? Reef readable?
- Selling: is the merchant list OK, or do you want to carry items to the counter like Lethal Company?
- The HUD shows distance to the bell. Keep it, or make it an equipment item (more horror)?
