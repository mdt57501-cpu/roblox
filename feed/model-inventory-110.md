# Model / texture inventory — 110+ target (11 games × 11 = 121)

Reassigned from Matthew's Muse (shared folder stale since Jan 1 01:22 UTC: only top-4 refs — soap press, pizza oven, painting van, trash truck; no remaining 16, no ~110 inventory). This file is the full spec inventory. Nothing generated, published, or spent; no game/feed/plugin code edited.

## Rules that apply to every item

- **Reference-first:** generate/make the reference image first (single object, 3/4 view, plain light background, whole object in frame, vibrant saturated, chunky forms, no people/text/logos, no thin tangled geometry), show/attach it to Studio Assistant, *then* paste the `/generate_mesh` prompt. Text-only gets functional details wrong (van glass, truck hopper — proven).
- **Size** is L×H×W in studs, pivot at ground center, front facing +Z unless held tool (grip pivot). Scale-normalize on adopt; a generated model at wrong scale (e.g. 2-stud truck vs 18 target) is a reject, not a resize-and-hope.
- **Animation-ready:** every item lists separate named segments (≤8, Roblox generation cap) with pivot/motion. If Assistant returns a single mesh, adopt anyway then SEGMENT EXISTING MODELS; do not accept a fused moving part as final.
- **Vehicles are decorative parked only** (Bobby, Jan 1): trash truck, painting van, sports coupe, snowplow, log loader, leaf trailer, pizza scooter, fishing boat (moored), salt spreader, delivery cart. Never driven/sailed/towed in play. Visual function only: **solid glossy glass panes filling every window — never open holes, never see-through gaps, no interior/seats/steering needed**; closed doors with seams/handles; wheels straight/static (axle pivots kept only so segmentation stays clean); open cavities where the job needs them (truck hopper, salt bed, dumpster, oven mouth, bins). This supersedes any 'driveable / see-out cab' wording in the older queue prompts.
- **Functional aspects** column is the acceptance test: if the named cavity/opening/exit point/lever isn't visibly there, reject and regenerate — do not wire gameplay to a look-alike.
- **Priority:** P0 = hero/blocker (first-play failures: no models, blocky van, sparse pizza), P1 = core loop station/prop, P2 = dressing/variant/texture. Generate P0s across all games before any P2.
- **Status:** EXISTING = already in the 49-item generation queue with a usable prompt; CORRECTED = in queue but prompt rewritten here for decorative-parked (use this version, not the queue's driveable wording); NEW = no queue item, prompt in `assistant-prompts-110.md`.
- **Counts:** 121 specs = 13 existing + 8 corrected vehicles + 100 new. 11 per game gives one spare per game over the 10+ floor for rejects.

## Counts per game

| Game | Total | P0 | P1 | P2 | Existing | Corrected | New |
|---|---:|---:|---:|---:|---:|---:|---:|
| PressureWash | 11 | 3 | 3 | 5 | 1 | 0 | 10 |
| Painting | 11 | 3 | 4 | 4 | 1 | 1 | 9 |
| Pizza | 11 | 3 | 4 | 4 | 1 | 1 | 9 |
| Trash | 11 | 3 | 4 | 4 | 1 | 1 | 9 |
| Logging | 11 | 3 | 4 | 4 | 1 | 1 | 9 |
| Snow | 11 | 3 | 3 | 5 | 1 | 1 | 9 |
| Leaf | 11 | 3 | 4 | 4 | 1 | 1 | 9 |
| Car | 11 | 3 | 4 | 4 | 1 | 1 | 9 |
| Mining | 11 | 3 | 5 | 3 | 2 | 0 | 9 |
| Fishing | 11 | 3 | 3 | 5 | 1 | 1 | 9 |
| Soap | 11 | 3 | 4 | 4 | 2 | 0 | 9 |
| **Total** | **121** | **33** | **42** | **46** | **13** | **8** | **100** |

## PressureWash — 11 models/textures

### PressureWash 1. `Hero_PressureWasherGun_v3` — P0 · Held tool · EXISTING · 3x1.2x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Grip in hand, trigger squeezes, lance forward, nozzle tip is exact water-exit point, short hose connector at rear, no tangled hose
- **Segments / pivots (4/8):** `body` (fixed grip frame); `trigger` (top hinge squeeze); `lance` (slides/twists in body); `nozzle` (twist at lance tip)
- **Reference first:** make/show a reference image of: chunky pressure washer spray gun, teal body, orange trigger and nozzle tip, black grip, long silver lance wand, brass nozzle, short clean rear hose connector. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky pressure washer spray gun, teal body, orange trigger and nozzle tip, black grip, long silver lance wand, brass nozzle, short clean rear hose connector, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, trigger, lance, nozzle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 2. `PW_SurfaceCleanerDisc` — P0 · Held tool · NEW · 3.5x1x3.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Flat round deck hovers over driveway, twin spinning jets implied under skirt, handle socket on top, dirty-water splash guard rim
- **Segments / pivots (3/8):** `deck` (fixed); `spinner_bar` (rotates under deck around center axle); `handle_socket` (tilts on side pivots)
- **Reference first:** make/show a reference image of: chunky round pressure-washer surface cleaner disc, teal domed deck, orange skirt rim, silver spinner bar visible under edge, top handle socket. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky round pressure-washer surface cleaner disc, teal domed deck, orange skirt rim, silver spinner bar visible under edge, top handle socket, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): deck, spinner_bar, handle_socket, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 3. `PW_WasherCartUnit` — P0 · Station · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Parked washer machine: open hose reel drum, pull-start engine block, detergent tank with cap, pressure gauge, wand holster clips on side
- **Segments / pivots (5/8):** `body` (fixed); `hose_reel` (rotates on side axle); `detergent_cap` (twists off); `wand_holster` (fixed clips); `gauge_needle` (sweeps on gauge face)
- **Reference first:** make/show a reference image of: chunky mobile pressure washer cart on two big wheels, teal frame, orange engine block, big open hose reel drum with neatly wound thick hose as solid rings, white detergent tank, round gauge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mobile pressure washer cart on two big wheels, teal frame, orange engine block, big open hose reel drum with neatly wound thick hose as solid rings, white detergent tank, round gauge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, hose_reel, detergent_cap, wand_holster, gauge_needle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 4. `PW_FoamCannonBottle` — P1 · Held tool · NEW · 2x2.5x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Translucent bottle under foam head, wide fan nozzle mouth where foam exits, fill cap, measurement stripes in texture
- **Segments / pivots (4/8):** `bottle` (fixed); `foam_head` (twists on bottle neck); `nozzle_mouth` (fixed fan opening); `fill_cap` (twists)
- **Reference first:** make/show a reference image of: chunky foam cannon attachment, translucent aqua bottle with visible soap level, orange foam head, wide flat fan nozzle mouth, ribbed fill cap. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky foam cannon attachment, translucent aqua bottle with visible soap level, orange foam head, wide flat fan nozzle mouth, ribbed fill cap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bottle, foam_head, nozzle_mouth, fill_cap, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 5. `PW_DirtyDrivewayPanel` — P1 · Texture panel · NEW · 12x0.4x12 studs (L×H×W)
- **Functional aspects (acceptance test):** Flat ground panel, half grimy dark concrete half clean bright concrete with crisp straight clean line, expansion joints, drain grate corner
- **Segments / pivots (3/8):** `panel` (fixed flat); `clean_half` (separate flat inlay so code can swap dirt state); `grate` (fixed inset)
- **Reference first:** make/show a reference image of: flat square concrete driveway panel seen from above at angle, left half dark grimy stained concrete, right half bright clean concrete, one crisp straight dividing line, expansion joint grooves, corner drain grate. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat square concrete driveway panel seen from above at angle, left half dark grimy stained concrete, right half bright clean concrete, one crisp straight dividing line, expansion joint grooves, corner drain grate, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, clean_half, grate, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 6. `PW_DirtySidingWall` — P1 · Texture panel · NEW · 12x9x0.6 studs (L×H×W)
- **Functional aspects (acceptance test):** Vertical house siding wall, horizontal planks, grime streaks under eave line, one clean washed stripe, window with solid glossy glass
- **Segments / pivots (4/8):** `wall` (fixed); `window_glass` (fixed solid glossy pane); `clean_stripe` (separate inlay panel for state swap); `trim` (fixed)
- **Reference first:** make/show a reference image of: chunky house siding wall section, cream horizontal planks, dark green-brown grime streaks, one bright clean washed vertical stripe, white trim, one window filled with solid glossy sky-blue glass pane, not a hole. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky house siding wall section, cream horizontal planks, dark green-brown grime streaks, one bright clean washed vertical stripe, white trim, one window filled with solid glossy sky-blue glass pane, not a hole, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, window_glass, clean_stripe, trim, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 7. `PW_BucketFoamSet` — P2 · Prop · NEW · 3x3x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Open bucket cavity full of foam mounds, mitt draped on rim, brush handle sticking out, sponge on side ledge
- **Segments / pivots (4/8):** `bucket` (fixed open cavity); `foam_top` (bobs/scales); `mitt` (drapes over rim, slight sway); `brush` (leans, removable)
- **Reference first:** make/show a reference image of: chunky wash bucket with open top full of white foam mounds, teal bucket, orange wash mitt draped over rim, brush and yellow sponge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wash bucket with open top full of white foam mounds, teal bucket, orange wash mitt draped over rim, brush and yellow sponge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bucket, foam_top, mitt, brush, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 8. `PW_HoseReelWallMount` — P2 · Prop · NEW · 4x4x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Wall bracket, open drum with thick hose wound as solid rings, crank handle, loose hose end with connector hanging in one clean curve
- **Segments / pivots (4/8):** `bracket` (fixed); `drum` (rotates on wall axle); `crank` (rotates with drum); `hose_end` (sways from drum)
- **Reference first:** make/show a reference image of: chunky wall-mounted hose reel, orange drum with thick teal hose wound in neat solid rings, crank handle, one clean hanging hose end with brass connector, no tangles. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wall-mounted hose reel, orange drum with thick teal hose wound in neat solid rings, crank handle, one clean hanging hose end with brass connector, no tangles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bracket, drum, crank, hose_end, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 9. `PW_JobSignAFrame` — P2 · Prop · NEW · 3.5x4.5x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Two hinged boards, blank bright face panels for code-added text/icons, feet flat on ground
- **Segments / pivots (3/8):** `board_front` (hinges at top); `board_back` (hinges at top); `face_panel` (fixed blank inlay)
- **Reference first:** make/show a reference image of: chunky A-frame sidewalk sign, teal frame, two blank cream face panels with orange border stripes, no text, hinged at top, rubber feet. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky A-frame sidewalk sign, teal frame, two blank cream face panels with orange border stripes, no text, hinged at top, rubber feet, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): board_front, board_back, face_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 10. `PW_ConeBarrierSet` — P2 · Prop · NEW · 5x3x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Three traffic cones plus striped barrier bar resting in cone slots, marks active wash zone
- **Segments / pivots (4/8):** `cone_l` (fixed); `cone_m` (fixed); `cone_r` (fixed); `barrier_bar` (lifts out of slots)
- **Reference first:** make/show a reference image of: three chunky orange traffic cones with white reflective bands and one orange-white striped barrier bar resting across their top slots. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh three chunky orange traffic cones with white reflective bands and one orange-white striped barrier bar resting across their top slots, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cone_l, cone_m, cone_r, barrier_bar, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### PressureWash 11. `PW_DeckChairDirtyClean` — P2 · Prop · NEW · 4x4.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Patio chair half grimy half clean for before/after gag, slatted back, armrests
- **Segments / pivots (3/8):** `chair` (fixed); `grime_half` (separate shell overlay code can hide); `cushion` (lifts off seat)
- **Reference first:** make/show a reference image of: chunky patio deck chair, left half dull grimy grey-green, right half bright clean white and teal, slatted back, armrests, striped cushion. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky patio deck chair, left half dull grimy grey-green, right half bright clean white and teal, slatted back, armrests, striped cushion, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): chair, grime_half, cushion, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Painting — 11 models/textures

### Painting 1. `Hero_PaintingVan_v5` — P0 · Decorative vehicle (parked) · CORRECTED · 16x8x7 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED ONLY, never driven: solid glossy glass in every window (not holes, no interior needed), closed sliding/rear doors with seams+handles, roof ladder on two rails+four feet (not a slab), rainbow swatch stripes, wheels straight parked
- **Segments / pivots (8/8):** `body` (fixed parked); `wheel_fl` (static, axle pivot kept); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `sliding_door` (slides along side rail for visual open); `rear_doors` (swing on outer hinges); `ladder` (lifts off roof rails)
- **Reference first:** make/show a reference image of: parked chunky house painting crew van, rear three-quarter view, teal and coral body, cream roof, rainbow paint swatch stripes, solid glossy translucent blue glass panes with sky reflection filling every window, absolutely not open holes, closed sliding door and rear double doors with handles, roof ladder with visible rungs on two parallel rails, four wheels in open arches. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky house painting crew van, rear three-quarter view, teal and coral body, cream roof, rainbow paint swatch stripes, solid glossy translucent blue glass panes with sky reflection filling every window, absolutely not open holes, closed sliding door and rear double doors with handles, roof ladder with visible rungs on two parallel rails, four wheels in open arches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, sliding_door, rear_doors, ladder, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 2. `Hero_PaintMixingStation_v3` — P0 · Station · EXISTING · 8x5x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Open paint can cavity under mixer paddle, color swatch rack, shelf door, drip tray
- **Segments / pivots (4/8):** `body` (fixed); `mixer_paddle` (rotates/lowers into can); `paint_can_lid` (hinges open); `shelf_door` (swings)
- **Reference first:** make/show a reference image of: chunky paint mixing station, coral cabinet, open paint can with glossy teal paint surface, mixer paddle above it, rainbow swatch rack, drip tray. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky paint mixing station, coral cabinet, open paint can with glossy teal paint surface, mixer paddle above it, rainbow swatch rack, drip tray, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, mixer_paddle, paint_can_lid, shelf_door, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 3. `Paint_SprayerRig` — P0 · Held tool · NEW · 4x4x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Airless sprayer: paint hopper with open top, spray gun in holster with fan tip, pressure knob, thick short hose as one clean curve
- **Segments / pivots (4/8):** `body` (fixed); `hopper_lid` (hinges); `spray_gun` (lifts from holster); `pressure_knob` (rotates)
- **Reference first:** make/show a reference image of: chunky paint sprayer rig on wheels, plum and coral body, open hopper with glossy paint, holstered spray gun with fan tip, big pressure knob, one thick clean hose curve. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky paint sprayer rig on wheels, plum and coral body, open hopper with glossy paint, holstered spray gun with fan tip, big pressure knob, one thick clean hose curve, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, hopper_lid, spray_gun, pressure_knob, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 4. `Paint_RollerTraySet` — P1 · Prop · NEW · 4x2x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Open roller tray with paint pool and ribbed ramp, roller resting across rim, extension pole socket
- **Segments / pivots (4/8):** `tray` (fixed open cavity); `paint_pool` (flat glossy surface, color swap); `roller` (rolls on ramp); `pole` (leans in socket)
- **Reference first:** make/show a reference image of: chunky paint roller tray with glossy coral paint pool, ribbed ramp, fuzzy roller resting across rim, extension pole, teal tray. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky paint roller tray with glossy coral paint pool, ribbed ramp, fuzzy roller resting across rim, extension pole, teal tray, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tray, paint_pool, roller, pole, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 5. `Paint_LadderExtension` — P1 · Prop · NEW · 3x14x1.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Two sliding ladder sections, chunky rungs, rope pulley block, rubber feet, paint shelf hook at top
- **Segments / pivots (4/8):** `section_lower` (fixed); `section_upper` (slides up along rails); `pulley_block` (fixed); `shelf_hook` (swings)
- **Reference first:** make/show a reference image of: tall chunky extension ladder, cream rails, coral rungs, two sliding sections, pulley block, rubber feet, small paint shelf hook. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh tall chunky extension ladder, cream rails, coral rungs, two sliding sections, pulley block, rubber feet, small paint shelf hook, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): section_lower, section_upper, pulley_block, shelf_hook, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 6. `Paint_ScaffoldTower` — P1 · Station · NEW · 10x12x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Mobile scaffold: plank platform with guard rails, ladder end frame, caster wheels with brakes, paint cans on platform
- **Segments / pivots (5/8):** `frame` (fixed); `platform` (raises/lowers in steps); `caster_fl` (swivels); `caster_fr` (swivels); `guard_rail` (fixed chunky rails)
- **Reference first:** make/show a reference image of: chunky mobile scaffold tower, teal tube frame, wooden plank platform, chunky guard rails, end ladder, four caster wheels, paint cans on platform. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mobile scaffold tower, teal tube frame, wooden plank platform, chunky guard rails, end ladder, four caster wheels, paint cans on platform, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): frame, platform, caster_fl, caster_fr, guard_rail, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 7. `Paint_DropClothPanel` — P1 · Texture panel · NEW · 12x0.3x10 studs (L×H×W)
- **Functional aspects (acceptance test):** Flat drop cloth with paint splatter texture, folded corner, taped edge stripe; protects floor zone visually
- **Segments / pivots (3/8):** `cloth` (fixed flat); `folded_corner` (lifts); `tape_edge` (fixed stripe)
- **Reference first:** make/show a reference image of: flat canvas drop cloth panel from above, cream canvas with colorful paint splatters and drips, one folded corner, blue painter tape stripe along one edge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat canvas drop cloth panel from above, cream canvas with colorful paint splatters and drips, one folded corner, blue painter tape stripe along one edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): cloth, folded_corner, tape_edge, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 8. `Paint_SwatchFanDeck` — P2 · Prop · NEW · 3x1x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Fanned color swatch cards on a ring, each card solid color, blank backs
- **Segments / pivots (2/8):** `fan_cards` (spread/close around ring pivot); `ring` (fixed)
- **Reference first:** make/show a reference image of: chunky fanned paint color swatch deck on a metal ring, rainbow cards spread like a hand fan, blank backs, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky fanned paint color swatch deck on a metal ring, rainbow cards spread like a hand fan, blank backs, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 2 separate named parts (Roblox 8-part cap): fan_cards, ring, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 9. `Paint_CanStackCrates` — P2 · Prop · NEW · 5x4x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Crate with open top holding paint cans, lids ajar showing glossy paint colors, handle cutouts as solid recesses
- **Segments / pivots (3/8):** `crate` (fixed open top); `can_lids` (hinge ajar); `paint_surfaces` (glossy color-swap discs)
- **Reference first:** make/show a reference image of: chunky wooden crate full of paint cans, lids ajar showing glossy coral teal and lemon paint surfaces, plum crate slats. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wooden crate full of paint cans, lids ajar showing glossy coral teal and lemon paint surfaces, plum crate slats, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate, can_lids, paint_surfaces, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 10. `Paint_WallHalfPainted` — P2 · Texture panel · NEW · 12x9x0.6 studs (L×H×W)
- **Functional aspects (acceptance test):** Interior wall half old dull color half fresh vibrant with crisp roller edge, baseboard, window solid glossy glass, outlet plates
- **Segments / pivots (4/8):** `wall` (fixed); `fresh_half` (separate inlay for state swap); `window_glass` (solid glossy pane); `baseboard` (fixed)
- **Reference first:** make/show a reference image of: chunky interior wall section, left half dull beige, right half fresh vibrant teal with crisp straight roller edge, white baseboard, window with solid glossy sky-blue glass, outlet plates. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky interior wall section, left half dull beige, right half fresh vibrant teal with crisp straight roller edge, white baseboard, window with solid glossy sky-blue glass, outlet plates, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, fresh_half, window_glass, baseboard, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Painting 11. `Paint_BrushJarStation` — P2 · Prop · NEW · 3x3.5x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Open jar cavity with brushes standing bristles-up, paint drips in texture, rag draped on side
- **Segments / pivots (3/8):** `jar` (fixed open cavity); `brushes` (bob individually); `rag` (drapes, slight sway)
- **Reference first:** make/show a reference image of: chunky jar of paint brushes bristles up with coral and teal paint on tips, glass-blue jar, paint drips, draped rag. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky jar of paint brushes bristles up with coral and teal paint on tips, glass-blue jar, paint drips, draped rag, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): jar, brushes, rag, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Pizza — 11 models/textures

### Pizza 1. `Hero_PizzaOven_v3` — P0 · Station · EXISTING · 9x7.5x8 studs (L×H×W)
- **Functional aspects (acceptance test):** Deep open arched mouth cavity, fire/logs inside, hearth shelf level with mouth for peel slide-in, chimney vent
- **Segments / pivots (3/8):** `body` (fixed); `oven_door` (bottom hinge); `chimney_cap` (lifts/tilts)
- **Reference first:** make/show a reference image of: chunky domed brick pizza oven, tomato and golden cream brick, basil green trim, deep open arched mouth with fire and logs, stone hearth shelf, chimney. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky domed brick pizza oven, tomato and golden cream brick, basil green trim, deep open arched mouth with fire and logs, stone hearth shelf, chimney, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): body, oven_door, chimney_cap, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 2. `Hero_PizzaScooter_v4` — P0 · Decorative vehicle (parked) · CORRECTED · 7x5x3.5 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED ONLY on kickstand, never driven: solid glossy headlight lens, closed delivery box with lid seam, mirrors, wheels straight
- **Segments / pivots (5/8):** `body` (fixed parked on kickstand); `wheel_front` (static); `wheel_rear` (static); `handlebars` (slight visual turn); `delivery_box_lid` (hinges open)
- **Reference first:** make/show a reference image of: parked chunky pizza delivery scooter on kickstand, tomato red and cream body, big rear delivery box with closed lid and basil stripe, solid glossy round headlight lens, mirrors, two wheels, no rider. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky pizza delivery scooter on kickstand, tomato red and cream body, big rear delivery box with closed lid and basil stripe, solid glossy round headlight lens, mirrors, two wheels, no rider, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 5 separate named parts (Roblox 8-part cap): body, wheel_front, wheel_rear, handlebars, delivery_box_lid, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 3. `Pizza_PeelAndDoughStation` — P0 · Station · NEW · 8x4.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Flour-dusted prep table, dough balls in open tray, long pizza peel resting blade-flat, flour sack open top
- **Segments / pivots (4/8):** `table` (fixed); `dough_tray` (slides out); `peel` (lifts/tilts from rest); `flour_sack` (fixed open top)
- **Reference first:** make/show a reference image of: chunky pizza prep table, flour-dusted top, tray of pale dough balls, long wooden pizza peel resting flat, open flour sack, basil green legs. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky pizza prep table, flour-dusted top, tray of pale dough balls, long wooden pizza peel resting flat, open flour sack, basil green legs, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): table, dough_tray, peel, flour_sack, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 4. `Pizza_ToppingBar` — P1 · Station · NEW · 10x4.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Sneeze-guard glass as solid glossy translucent panel, open topping bins with distinct colors, ladle rests
- **Segments / pivots (4/8):** `body` (fixed); `guard_glass` (fixed solid glossy panel); `bin_lids` (hinge); `ladles` (rest in bins)
- **Reference first:** make/show a reference image of: chunky pizza topping bar counter, row of open bins with red sauce, cheese shreds, green peppers, pepperoni discs, solid glossy translucent guard panel on posts, ladles. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky pizza topping bar counter, row of open bins with red sauce, cheese shreds, green peppers, pepperoni discs, solid glossy translucent guard panel on posts, ladles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, guard_glass, bin_lids, ladles, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 5. `Pizza_RawPizzaDisc` — P1 · Prop · NEW · 3.5x0.5x3.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Flat raw pizza on peel-ready disc, sauce ring, cheese and topping bumps, crust rim; topping state swaps
- **Segments / pivots (4/8):** `crust` (fixed); `sauce_layer` (flat inlay swap); `cheese_layer` (inlay swap); `toppings` (separate bump cluster swap)
- **Reference first:** make/show a reference image of: chunky raw pizza disc from above, puffy golden crust rim, red sauce ring, pale cheese layer, pepperoni and basil bumps, on round metal pan. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky raw pizza disc from above, puffy golden crust rim, red sauce ring, pale cheese layer, pepperoni and basil bumps, on round metal pan, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): crust, sauce_layer, cheese_layer, toppings, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 6. `Pizza_BakedPizzaBoxStack` — P1 · Prop · NEW · 4x3x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Stack of closed pizza boxes, top lid ajar revealing baked pizza, steam curls as solid shapes
- **Segments / pivots (4/8):** `box_stack` (fixed); `top_lid` (hinges ajar); `pizza_inside` (fixed baked disc); `steam` (rise/fade shapes)
- **Reference first:** make/show a reference image of: stack of chunky cream pizza boxes with tomato stripes, top lid ajar showing baked cheese pizza, solid white steam curls, no text or logo. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh stack of chunky cream pizza boxes with tomato stripes, top lid ajar showing baked cheese pizza, solid white steam curls, no text or logo, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): box_stack, top_lid, pizza_inside, steam, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 7. `Pizza_DoughMixer` — P1 · Station · NEW · 6x7x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Open mixing bowl cavity with dough blob, spiral hook arm raised, speed lever, bowl guard ring
- **Segments / pivots (5/8):** `body` (fixed); `mixer_arm` (lowers/raises); `hook` (rotates in bowl); `bowl` (slides out); `lever` (pivots)
- **Reference first:** make/show a reference image of: chunky commercial dough mixer, cream and tomato body, open steel bowl with pale dough blob, raised spiral hook arm, speed lever, guard ring. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky commercial dough mixer, cream and tomato body, open steel bowl with pale dough blob, raised spiral hook arm, speed lever, guard ring, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, mixer_arm, hook, bowl, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 8. `Pizza_MenuBoardPanel` — P2 · Texture panel · NEW · 8x6x0.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Blank menu board panels in chunky frame for code text/icons, small pizza slice icons in texture corners only, no words
- **Segments / pivots (3/8):** `board` (fixed); `face_panels` (blank inlays swap); `frame` (fixed)
- **Reference first:** make/show a reference image of: chunky wall menu board, dark green panels in warm wood frame, blank panels with small pizza slice corner icons, no text no words. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wall menu board, dark green panels in warm wood frame, blank panels with small pizza slice corner icons, no text no words, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): board, face_panels, frame, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 9. `Pizza_IngredientCrates` — P2 · Prop · NEW · 6x4x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Stacked open crates: tomatoes, basil, cheese wheels with wedge cut showing interior
- **Segments / pivots (3/8):** `crate_stack` (fixed); `tomato_crate` (open top); `cheese_wheel` (wedge separates)
- **Reference first:** make/show a reference image of: chunky stacked ingredient crates, open crate of glossy red tomatoes, basil leaves, cheese wheel with cut wedge showing pale interior. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky stacked ingredient crates, open crate of glossy red tomatoes, basil leaves, cheese wheel with cut wedge showing pale interior, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate_stack, tomato_crate, cheese_wheel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 10. `Pizza_CounterRegister` — P2 · Station · NEW · 6x4.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Counter with register, blank screen panel glossy, card reader, tip jar open top with coins
- **Segments / pivots (4/8):** `counter` (fixed); `register_screen` (tilts, glossy blank); `card_reader` (fixed); `tip_jar` (open top)
- **Reference first:** make/show a reference image of: chunky pizza shop counter with register, glossy blank teal screen, card reader, glass tip jar with gold coins, tomato and cream panels, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky pizza shop counter with register, glossy blank teal screen, card reader, glass tip jar with gold coins, tomato and cream panels, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): counter, register_screen, card_reader, tip_jar, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Pizza 11. `Pizza_OutdoorTableSet` — P2 · Prop · NEW · 7x7x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Round table, umbrella canopy, two chairs, pizza pan and cups on top
- **Segments / pivots (4/8):** `table` (fixed); `umbrella` (opens/closes around pole); `chairs` (fixed); `pan` (fixed)
- **Reference first:** make/show a reference image of: chunky outdoor pizza table set, round cream table, tomato and basil striped umbrella canopy, two chairs, pizza pan and cups. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky outdoor pizza table set, round cream table, tomato and basil striped umbrella canopy, two chairs, pizza pan and cups, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): table, umbrella, chairs, pan, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Trash — 11 models/textures

### Trash 1. `Hero_TrashTruck_v5` — P0 · Decorative vehicle (parked) · CORRECTED · 24x9x7.5 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED ONLY, never driven: rear is huge OPEN hopper cavity with ribbed compactor plate inside, loading sill, thick hydraulic cylinders, solid glossy glass cab windows (not holes), closed cab doors, wheels straight
- **Segments / pivots (8/8):** `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `compactor_plate` (slides inside hopper cavity); `hopper_door` (swings above opening); `cab_doors` (swing visual only)
- **Reference first:** make/show a reference image of: parked long chunky garbage compactor truck rear three-quarter view, rear face is a huge open hollow hopper cavity with ribbed blue compactor plate inside, angled loading sill, thick lime hydraulic cylinders, red tail lights, hi-vis lime cobalt coral body, solid glossy blue glass cab windows not holes, closed cab doors, four wheels, absolutely not a flat closed back. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked long chunky garbage compactor truck rear three-quarter view, rear face is a huge open hollow hopper cavity with ribbed blue compactor plate inside, angled loading sill, thick lime hydraulic cylinders, red tail lights, hi-vis lime cobalt coral body, solid glossy blue glass cab windows not holes, closed cab doors, four wheels, absolutely not a flat closed back, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, compactor_plate, hopper_door, cab_doors, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 2. `Hero_SortingCompactor_v3` — P0 · Station · EXISTING · 9x6x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Open hopper mouth, compactor plate slides, discharge chute gate, sorted bin slots
- **Segments / pivots (4/8):** `body` (fixed); `compactor_plate` (slides); `hopper_door` (hinges); `chute_gate` (slides)
- **Reference first:** make/show a reference image of: chunky sorting compactor machine, cobalt and lime body, open hopper mouth, ribbed compactor plate, discharge chute, colored bin slots. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky sorting compactor machine, cobalt and lime body, open hopper mouth, ribbed compactor plate, discharge chute, colored bin slots, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, compactor_plate, hopper_door, chute_gate, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 3. `Trash_WheelieBinSet` — P0 · Prop · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Three wheelie bins different colors, lids ajar at different angles, open cavities, wheels and handle bars
- **Segments / pivots (6/8):** `bin_l` (fixed); `lid_l` (hinges); `bin_m` (fixed); `lid_m` (hinges); `bin_r` (fixed); `lid_r` (hinges)
- **Reference first:** make/show a reference image of: three chunky wheelie bins in lime cobalt and coral, lids ajar showing dark open cavities, wheels, handle bars, ribbed sides. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh three chunky wheelie bins in lime cobalt and coral, lids ajar showing dark open cavities, wheels, handle bars, ribbed sides, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 6 separate named parts (Roblox 8-part cap): bin_l, lid_l, bin_m, lid_m, bin_r, lid_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 4. `Trash_BagPileCluster` — P1 · Prop · NEW · 6x4x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Tied trash bags with knot tops, one split bag spilling cans, glossy plastic highlights
- **Segments / pivots (3/8):** `bag_cluster` (fixed); `split_bag` (fixed open tear); `cans` (scatter pieces code can hide)
- **Reference first:** make/show a reference image of: cluster of chunky tied black and teal trash bags with knot tops, one split bag spilling silver cans and a bottle, glossy plastic. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh cluster of chunky tied black and teal trash bags with knot tops, one split bag spilling silver cans and a bottle, glossy plastic, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bag_cluster, split_bag, cans, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 5. `Trash_GrabberTool` — P1 · Held tool · NEW · 1x4.5x1 studs (L×H×W)
- **Functional aspects (acceptance test):** Long grabber: squeeze handle, shaft, two claw jaws that open/close at tip where trash is gripped
- **Segments / pivots (5/8):** `handle` (fixed grip); `trigger` (squeezes); `shaft` (fixed); `jaw_l` (pivots open/close); `jaw_r` (pivots open/close)
- **Reference first:** make/show a reference image of: chunky trash grabber tool, coral handle with trigger, long silver shaft, two orange claw jaws at tip, single object no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky trash grabber tool, coral handle with trigger, long silver shaft, two orange claw jaws at tip, single object no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): handle, trigger, shaft, jaw_l, jaw_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 6. `Trash_DumpsterOpen` — P1 · Station · NEW · 10x6x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Big dumpster, two top lids one open showing bag pile inside cavity, side pockets, caster wheels, drain plug
- **Segments / pivots (5/8):** `body` (fixed open cavity); `lid_l` (hinges open); `lid_r` (hinges); `bag_pile` (inside, code swap); `casters` (swivel)
- **Reference first:** make/show a reference image of: chunky industrial dumpster, cobalt body, one top lid open showing trash bag pile inside deep cavity, side fork pockets, caster wheels, lime lids. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky industrial dumpster, cobalt body, one top lid open showing trash bag pile inside deep cavity, side fork pockets, caster wheels, lime lids, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, lid_l, lid_r, bag_pile, casters, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 7. `Trash_RecyclingStation` — P1 · Station · NEW · 9x6x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Three open sorting chutes with colored rims, bottle/can/paper shapes above slots, bin doors below
- **Segments / pivots (4/8):** `body` (fixed); `chute_flaps` (swing inward); `bin_doors` (swing); `sort_icons` (blank colored shapes no text)
- **Reference first:** make/show a reference image of: chunky recycling sorting station, three open chutes with lime cobalt coral rims, bottle can and paper shapes above slots, bin doors below, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky recycling sorting station, three open chutes with lime cobalt coral rims, bottle can and paper shapes above slots, bin doors below, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, chute_flaps, bin_doors, sort_icons, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 8. `Trash_StreetSweeperCart` — P2 · Prop · NEW · 5x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Janitor cart: open bin, broom and dustpan clipped on side, bag roll, caster wheels
- **Segments / pivots (4/8):** `cart` (fixed); `bin_lid` (hinges); `broom` (clips on side, removable); `dustpan` (clips on side)
- **Reference first:** make/show a reference image of: chunky janitor street cart, lime bin with open top, broom and dustpan clipped on sides, bag roll, caster wheels, coral handle. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky janitor street cart, lime bin with open top, broom and dustpan clipped on sides, bag roll, caster wheels, coral handle, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, bin_lid, broom, dustpan, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 9. `Trash_CrushedCanCluster` — P2 · Prop · NEW · 4x2x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Scattered crushed cans and bottles, dented shapes, pull tabs, glossy metal
- **Segments / pivots (2/8):** `cluster` (fixed); `can_pieces` (individual code hide on pickup)
- **Reference first:** make/show a reference image of: cluster of chunky crushed soda cans and plastic bottles on ground, dented silver coral and teal, glossy, scattered pickup props. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh cluster of chunky crushed soda cans and plastic bottles on ground, dented silver coral and teal, glossy, scattered pickup props, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 2 separate named parts (Roblox 8-part cap): cluster, can_pieces, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 10. `Trash_TirePile` — P2 · Prop · NEW · 6x4x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Stacked old tires with open centers, one leaning, tread texture, hubcap on top
- **Segments / pivots (3/8):** `tire_stack` (fixed); `leaning_tire` (rolls visual); `hubcap` (fixed)
- **Reference first:** make/show a reference image of: stack of chunky old tires with open dark centers, deep tread, one leaning against stack, silver hubcap on top. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh stack of chunky old tires with open dark centers, deep tread, one leaning against stack, silver hubcap on top, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tire_stack, leaning_tire, hubcap, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Trash 11. `Trash_ParkBenchLitter` — P2 · Prop · NEW · 8x4x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Park bench with litter props on/under it: cups, wrappers, bag; clean state = litter hidden
- **Segments / pivots (3/8):** `bench` (fixed); `litter_set` (code hide on clean); `bin_side` (fixed small bin)
- **Reference first:** make/show a reference image of: chunky park bench, teal slats, litter cups wrappers and small trash bag on and under bench, small side bin. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky park bench, teal slats, litter cups wrappers and small trash bag on and under bench, small side bin, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bench, litter_set, bin_side, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Logging — 11 models/textures

### Logging 1. `Hero_SawmillBench_v3` — P0 · Station · EXISTING · 12x6x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Log bed rollers into circular saw blade exposed through guard slot, clamp arm, sawdust chute
- **Segments / pivots (4/8):** `body` (fixed); `saw_blade` (rotates on center axle); `roller_bed` (rollers rotate); `clamp_arm` (swings down)
- **Reference first:** make/show a reference image of: chunky sawmill bench, log roller bed, large circular saw blade in red guard slot, clamp arm, sawdust chute, forest green and amber. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky sawmill bench, log roller bed, large circular saw blade in red guard slot, clamp arm, sawdust chute, forest green and amber, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, saw_blade, roller_bed, clamp_arm, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 2. `Hero_LogLoaderCrane_v5` — P0 · Decorative vehicle (parked) · CORRECTED · 14x12x7 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED ONLY, never driven: solid glossy glass cab (not holes), closed cab door, grapple claw open/closed visual, outrigger feet down, wheels straight
- **Segments / pivots (8/8):** `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `crane_boom` (pivots at base); `crane_stick` (pivots at boom tip); `grapple` (claw opens/closes)
- **Reference first:** make/show a reference image of: parked chunky log loader crane vehicle, forest green and amber, solid glossy blue glass cab windows not holes, closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky log loader crane vehicle, forest green and amber, solid glossy blue glass cab windows not holes, closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, crane_boom, crane_stick, grapple, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 3. `Logging_ChainsawTool` — P0 · Held tool · NEW · 3.5x1.5x1.2 studs (L×H×W)
- **Functional aspects (acceptance test):** Chainsaw: guide bar with chain teeth in texture, rear handle+trigger, front wrap handle, fuel cap, pull starter
- **Segments / pivots (5/8):** `body` (fixed); `trigger` (squeezes); `guide_bar` (fixed); `chain` (texture scroll state); `starter_cord` (pulls)
- **Reference first:** make/show a reference image of: chunky chainsaw, flannel red body, silver guide bar with chain teeth, black wrap handle, rear trigger handle, fuel cap, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky chainsaw, flannel red body, silver guide bar with chain teeth, black wrap handle, rear trigger handle, fuel cap, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, trigger, guide_bar, chain, starter_cord, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 4. `Logging_LogPileStack` — P1 · Prop · NEW · 10x6x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Pyramid log stack, cut ends with growth rings texture, bark sides, one log separate on ground
- **Segments / pivots (3/8):** `log_stack` (fixed); `loose_log` (rolls visual); `end_caps` (ring texture)
- **Reference first:** make/show a reference image of: pyramid stack of chunky cut logs, bark brown sides, pale cut ends with growth rings, one loose log in front. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh pyramid stack of chunky cut logs, bark brown sides, pale cut ends with growth rings, one loose log in front, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): log_stack, loose_log, end_caps, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 5. `Logging_StumpGrinder` — P1 · Station · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Grinder machine: toothed cutting wheel at front partially guarded, handle bars, chip deflector, wheels
- **Segments / pivots (4/8):** `body` (fixed); `cutting_wheel` (rotates on axle); `deflector` (tilts); `handle_bars` (fixed)
- **Reference first:** make/show a reference image of: chunky stump grinder machine, amber body, toothed steel cutting wheel at front with guard, handle bars, chip deflector flap, two wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky stump grinder machine, amber body, toothed steel cutting wheel at front with guard, handle bars, chip deflector flap, two wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, cutting_wheel, deflector, handle_bars, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 6. `Logging_SplitterMachine` — P1 · Station · NEW · 8x4.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Log splitter: horizontal beam, wedge at end, pusher plate slides, log cradle, hydraulic cylinder thick
- **Segments / pivots (4/8):** `body` (fixed); `pusher_plate` (slides along beam); `wedge` (fixed); `lever` (pivots)
- **Reference first:** make/show a reference image of: chunky log splitter machine, forest green beam, steel wedge, sliding pusher plate, log in cradle, thick hydraulic cylinder, control lever. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky log splitter machine, forest green beam, steel wedge, sliding pusher plate, log in cradle, thick hydraulic cylinder, control lever, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, pusher_plate, wedge, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 7. `Logging_TreeStumpCluster` — P1 · Prop · NEW · 6x3x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Three stumps different heights, ring tops, roots, axe stuck in tallest, wood chips scattered
- **Segments / pivots (3/8):** `stumps` (fixed); `axe` (rocks in stump); `chips` (code hide)
- **Reference first:** make/show a reference image of: three chunky tree stumps with growth ring tops and roots, axe stuck in tallest stump, wood chips scattered. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh three chunky tree stumps with growth ring tops and roots, axe stuck in tallest stump, wood chips scattered, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): stumps, axe, chips, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 8. `Logging_PlankStackBundle` — P2 · Prop · NEW · 10x4x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Strapping-banded plank bundle, end grain, spacer sticks between layers, forklift gap under pallet
- **Segments / pivots (3/8):** `bundle` (fixed); `straps` (fixed); `top_planks` (lift off layer)
- **Reference first:** make/show a reference image of: chunky bundle of sawn planks on pallet, pale wood with grain, spacer sticks, coral strapping bands, forklift gap underneath. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky bundle of sawn planks on pallet, pale wood with grain, spacer sticks, coral strapping bands, forklift gap underneath, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bundle, straps, top_planks, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 9. `Logging_SaplingPlanterSet` — P2 · Prop · NEW · 5x4x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Crate of saplings in pots, watering can, small shovel stuck in soil mound
- **Segments / pivots (4/8):** `crate` (fixed open top); `saplings` (sway); `watering_can` (tilts); `shovel` (fixed in mound)
- **Reference first:** make/show a reference image of: chunky crate of green saplings in terracotta pots, teal watering can, small shovel in soil mound. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky crate of green saplings in terracotta pots, teal watering can, small shovel in soil mound, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): crate, saplings, watering_can, shovel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 10. `Logging_CampfireLogRing` — P2 · Prop · NEW · 6x3x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Stone ring, log seats, fire logs with solid flame shapes, kettle tripod
- **Segments / pivots (4/8):** `stone_ring` (fixed); `flames` (scale/flicker shapes); `log_seats` (fixed); `kettle` (swings on tripod)
- **Reference first:** make/show a reference image of: chunky campfire ring of stones, log seats, stacked fire logs with solid orange flame shapes, kettle on tripod. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky campfire ring of stones, log seats, stacked fire logs with solid orange flame shapes, kettle on tripod, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): stone_ring, flames, log_seats, kettle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Logging 11. `Logging_BarkTexturePanel` — P2 · Texture panel · NEW · 8x8x0.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Bark/moss ground panel texture tile, roots crossing, mushrooms cluster corner
- **Segments / pivots (3/8):** `panel` (fixed flat); `mushrooms` (fixed cluster); `roots` (raised shapes)
- **Reference first:** make/show a reference image of: flat forest floor texture panel from above, brown bark mulch, green moss patches, crossing roots, small red mushrooms in corner. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat forest floor texture panel from above, brown bark mulch, green moss patches, crossing roots, small red mushrooms in corner, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, mushrooms, roots, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Snow — 11 models/textures

### Snow 1. `Hero_SnowplowTruck_v5` — P0 · Decorative vehicle (parked) · CORRECTED · 17x8.5x8 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED ONLY, never driven: front plow blade on arms angled, open rear salt bed with salt pile+spinner, solid glossy glass cab (not holes), roof beacons, wheels straight
- **Segments / pivots (8/8):** `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `plow_blade` (angles/lifts on arms); `salt_spreader` (spinner rotates); `cab_doors` (swing visual)
- **Reference first:** make/show a reference image of: parked chunky snowplow truck rear three-quarter view, cherry red cab with solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacons, four wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky snowplow truck rear three-quarter view, cherry red cab with solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacons, four wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, plow_blade, salt_spreader, cab_doors, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 2. `Hero_SaltSpreader_v3` — P0 · Prop · EXISTING · 9x5x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Hopper with open top salt pile, spinner disc at rear, tow hitch, support leg, lid
- **Segments / pivots (5/8):** `body` (fixed); `wheel_l` (static); `wheel_r` (static); `spinner_disc` (rotates); `hopper_lid` (hinges)
- **Reference first:** make/show a reference image of: chunky salt spreader trailer parked on support leg, ice blue hopper with white salt pile, rear spinner disc, tow hitch, two wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky salt spreader trailer parked on support leg, ice blue hopper with white salt pile, rear spinner disc, tow hitch, two wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, wheel_l, wheel_r, spinner_disc, hopper_lid, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 3. `Snow_ShovelTool` — P0 · Held tool · NEW · 1.5x5x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Snow shovel: wide scoop blade with snow load, D-handle grip, shaft, wear strip on blade edge
- **Segments / pivots (4/8):** `blade` (fixed scoop); `snow_load` (code hide after throw); `shaft` (fixed); `d_handle` (grip)
- **Reference first:** make/show a reference image of: chunky snow shovel, cherry red wide scoop blade holding white snow load, silver shaft, D-handle grip, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky snow shovel, cherry red wide scoop blade holding white snow load, silver shaft, D-handle grip, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): blade, snow_load, shaft, d_handle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 4. `Snow_SnowblowerMachine` — P1 · Station · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Walk-behind snowblower: open auger housing mouth with auger blades, discharge chute angled, handle bars, wheels/tracks
- **Segments / pivots (4/8):** `body` (fixed); `auger` (rotates in open housing); `chute` (rotates to aim); `deflector` (tilts)
- **Reference first:** make/show a reference image of: chunky walk-behind snowblower, cherry red body, open front housing showing spiral auger, tall angled discharge chute, handle bars, chunky wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky walk-behind snowblower, cherry red body, open front housing showing spiral auger, tall angled discharge chute, handle bars, chunky wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, auger, chute, deflector, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 5. `Snow_DrivewayPanel` — P1 · Texture panel · NEW · 12x0.4x12 studs (L×H×W)
- **Functional aspects (acceptance test):** Driveway half snow-covered half cleared dark asphalt, crisp shovel line, snow bank along cleared edge, tire tracks in snow half
- **Segments / pivots (4/8):** `panel` (fixed); `snow_half` (inlay swap); `cleared_half` (inlay swap); `snow_bank` (raised edge)
- **Reference first:** make/show a reference image of: flat driveway panel from above, left half white snow with tire tracks, right half cleared dark asphalt, crisp straight shovel line, snow bank along edge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat driveway panel from above, left half white snow with tire tracks, right half cleared dark asphalt, crisp straight shovel line, snow bank along edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, snow_half, cleared_half, snow_bank, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 6. `Snow_IceMeltBagStack` — P1 · Prop · NEW · 5x4x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Stacked ice-melt bags, top bag open with scoop and white granules, blank labels no text
- **Segments / pivots (3/8):** `bag_stack` (fixed); `top_bag` (open mouth); `scoop` (rests in granules)
- **Reference first:** make/show a reference image of: stack of chunky ice melt bags in ice blue and white, top bag open with white granules and coral scoop, blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh stack of chunky ice melt bags in ice blue and white, top bag open with white granules and coral scoop, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bag_stack, top_bag, scoop, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 7. `Snow_SnowmanBuildSet` — P2 · Prop · NEW · 5x7x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Three snowballs stacked, carrot nose, stick arms, scarf, coal buttons; head separate for build stages
- **Segments / pivots (4/8):** `base_ball` (fixed); `mid_ball` (stacks); `head_ball` (stacks, carrot nose); `stick_arms` (pivot wave)
- **Reference first:** make/show a reference image of: chunky snowman, three stacked snowballs, carrot nose, stick arms, violet scarf, coal buttons and eyes, twig smile. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky snowman, three stacked snowballs, carrot nose, stick arms, violet scarf, coal buttons and eyes, twig smile, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): base_ball, mid_ball, head_ball, stick_arms, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 8. `Snow_IcicleRoofEdge` — P2 · Prop · NEW · 10x4x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Roof eave section with snow cap and icicle row, gutter, warm window solid glossy glass below
- **Segments / pivots (4/8):** `eave` (fixed); `snow_cap` (fixed); `icicles` (code hide as they clear); `window_glass` (solid glossy warm pane)
- **Reference first:** make/show a reference image of: chunky roof eave section, snow cap on shingles, row of translucent blue icicles, gutter, warm glowing solid glass window below not a hole. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky roof eave section, snow cap on shingles, row of translucent blue icicles, gutter, warm glowing solid glass window below not a hole, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): eave, snow_cap, icicles, window_glass, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 9. `Snow_SledSet` — P2 · Prop · NEW · 5x2.5x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Wooden sled with runners, rope handle as one thick curve, snow dusting, gift boxes on seat
- **Segments / pivots (4/8):** `sled` (fixed); `runners` (fixed); `rope_handle` (thick curve sway); `gift_boxes` (fixed)
- **Reference first:** make/show a reference image of: chunky wooden sled with curved runners, thick rope handle, snow dusting, colorful gift boxes on seat. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wooden sled with curved runners, thick rope handle, snow dusting, colorful gift boxes on seat, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): sled, runners, rope_handle, gift_boxes, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 10. `Snow_HotDrinkStand` — P2 · Station · NEW · 7x7x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Winter drink stand: counter, urn with spigot, cup stack, striped awning, blank sign panel
- **Segments / pivots (5/8):** `stand` (fixed); `awning` (fixed); `urn_spigot` (pivots); `cup_stack` (fixed); `sign_panel` (blank inlay)
- **Reference first:** make/show a reference image of: chunky winter hot drink stand, violet and cream, striped awning, steel urn with spigot, stack of cups, blank sign panel no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky winter hot drink stand, violet and cream, striped awning, steel urn with spigot, stack of cups, blank sign panel no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): stand, awning, urn_spigot, cup_stack, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Snow 11. `Snow_FrozenPondPanel` — P2 · Texture panel · NEW · 12x0.4x12 studs (L×H×W)
- **Functional aspects (acceptance test):** Ice panel with cracks texture, snow patches, skate marks, reed cluster at edge, fish silhouette under ice
- **Segments / pivots (3/8):** `panel` (fixed flat); `crack_inlay` (swap state); `reeds` (sway)
- **Reference first:** make/show a reference image of: flat frozen pond ice panel from above, pale blue ice with white cracks, snow patches, skate swirl marks, reeds at edge, dark fish shape under ice. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat frozen pond ice panel from above, pale blue ice with white cracks, snow patches, skate swirl marks, reeds at edge, dark fish shape under ice, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, crack_inlay, reeds, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Leaf — 11 models/textures

### Leaf 1. `Hero_LeafVacuumTrailer_v3` — P0 · Decorative vehicle (parked) · CORRECTED · 11x7x6 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED trailer on support leg, never towed in play: tangerine hopper, rear dump door, thick intake tube with open round mouth, engine block, tow hitch resting
- **Segments / pivots (6/8):** `body` (fixed parked); `wheel_l` (static); `wheel_r` (static); `intake_hose` (swings at mount, open mouth); `dump_door` (hinges up); `support_leg` (fixed down)
- **Reference first:** make/show a reference image of: parked chunky leaf vacuum trailer on support leg, tangerine hopper box, leaf green frame, rear dump door, one thick curved intake tube with open round mouth, engine block, tow hitch resting on ground, two wheels, plum accents. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky leaf vacuum trailer on support leg, tangerine hopper box, leaf green frame, rear dump door, one thick curved intake tube with open round mouth, engine block, tow hitch resting on ground, two wheels, plum accents, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 6 separate named parts (Roblox 8-part cap): body, wheel_l, wheel_r, intake_hose, dump_door, support_leg, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 2. `Hero_BackpackBlower_v3` — P0 · Held tool · EXISTING · 3x3.5x2.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Backpack unit with straps, blower tube nozzle where air exits, throttle trigger on handle, intake grill
- **Segments / pivots (4/8):** `body` (fixed straps); `blower_nozzle` (aims); `throttle_trigger` (squeezes); `intake_grill` (fixed)
- **Reference first:** make/show a reference image of: chunky backpack leaf blower, tangerine body with straps, long leaf green blower tube with flared nozzle, throttle handle, round intake grill. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky backpack leaf blower, tangerine body with straps, long leaf green blower tube with flared nozzle, throttle handle, round intake grill, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, blower_nozzle, throttle_trigger, intake_grill, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 3. `Leaf_RakeTool` — P0 · Held tool · NEW · 3x5.5x1 studs (L×H×W)
- **Functional aspects (acceptance test):** Leaf rake: wide fan head with chunky tines, leaves caught in tines, long handle grip
- **Segments / pivots (4/8):** `head` (fixed fan); `tines` (chunky fixed); `caught_leaves` (code hide); `handle` (grip)
- **Reference first:** make/show a reference image of: chunky leaf rake, wide fan head with thick tines holding orange leaves, long wooden handle, green grip, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky leaf rake, wide fan head with thick tines holding orange leaves, long wooden handle, green grip, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): head, tines, caught_leaves, handle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 4. `Leaf_PileCluster` — P1 · Prop · NEW · 7x3.5x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Big leaf pile mound, individual leaf shapes on surface, rake marks, one boot print hollow; size stages swap
- **Segments / pivots (3/8):** `pile_mound` (scale stages); `surface_leaves` (scatter swap); `boot_hollow` (fixed dent)
- **Reference first:** make/show a reference image of: big chunky autumn leaf pile mound, orange red and gold leaf shapes layered on surface, rake groove marks, boot print hollow. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh big chunky autumn leaf pile mound, orange red and gold leaf shapes layered on surface, rake groove marks, boot print hollow, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): pile_mound, surface_leaves, boot_hollow, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 5. `Leaf_BaggingStation` — P1 · Station · NEW · 6x5x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Bag stand frame holding open paper leaf bag, funnel mouth, filled bags beside, tie string
- **Segments / pivots (4/8):** `frame` (fixed); `open_bag` (mouth open cavity); `funnel` (lifts off); `filled_bags` (fixed)
- **Reference first:** make/show a reference image of: chunky leaf bagging station, frame holding open brown paper bag with wide funnel mouth, two filled tied bags beside, leaf green frame. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky leaf bagging station, frame holding open brown paper bag with wide funnel mouth, two filled tied bags beside, leaf green frame, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): frame, open_bag, funnel, filled_bags, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 6. `Leaf_MulcherMachine` — P1 · Station · NEW · 7x6x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Mulcher: open top hopper funnel, discharge chute into bin, engine block, wheels, safety guard
- **Segments / pivots (4/8):** `body` (fixed); `hopper_funnel` (open mouth); `discharge_chute` (angles); `bin` (slides out)
- **Reference first:** make/show a reference image of: chunky leaf mulcher machine, leaf green body, wide open top hopper funnel, side discharge chute into bin, engine block, wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky leaf mulcher machine, leaf green body, wide open top hopper funnel, side discharge chute into bin, engine block, wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, hopper_funnel, discharge_chute, bin, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 7. `Leaf_LawnPanel` — P1 · Texture panel · NEW · 12x0.4x12 studs (L×H×W)
- **Functional aspects (acceptance test):** Lawn half leaf-covered half clean green, crisp rake line, leaf drift against fence edge strip
- **Segments / pivots (4/8):** `panel` (fixed); `leaf_half` (inlay swap); `clean_half` (inlay swap); `drift` (raised edge)
- **Reference first:** make/show a reference image of: flat lawn panel from above, left half covered orange autumn leaves, right half clean striped green grass, crisp straight rake line, leaf drift along edge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat lawn panel from above, left half covered orange autumn leaves, right half clean striped green grass, crisp straight rake line, leaf drift along edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, leaf_half, clean_half, drift, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 8. `Leaf_TarpDragSheet` — P2 · Prop · NEW · 9x1.5x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Tarp sheet with leaf load mound, corner grommets, drag ropes as thick curves, folded edge
- **Segments / pivots (3/8):** `tarp` (fixed flat); `leaf_load` (mound swap); `ropes` (thick curves sway)
- **Reference first:** make/show a reference image of: chunky green tarp sheet on ground with mound of autumn leaves, corner grommets, two thick drag ropes, folded edge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky green tarp sheet on ground with mound of autumn leaves, corner grommets, two thick drag ropes, folded edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tarp, leaf_load, ropes, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 9. `Leaf_TreeAutumnHero` — P2 · Prop · NEW · 9x14x9 studs (L×H×W)
- **Functional aspects (acceptance test):** Chunky autumn tree, thick trunk, layered canopy blobs orange/red/gold, falling leaf shapes, roots
- **Segments / pivots (4/8):** `trunk` (fixed); `canopy` (sways); `falling_leaves` (code animated shapes); `roots` (fixed)
- **Reference first:** make/show a reference image of: chunky stylized autumn tree, thick brown trunk with roots, layered canopy blobs in orange red and gold, few falling leaf shapes. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky stylized autumn tree, thick brown trunk with roots, layered canopy blobs in orange red and gold, few falling leaf shapes, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): trunk, canopy, falling_leaves, roots, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 10. `Leaf_WheelbarrowLeaves` — P2 · Prop · NEW · 6x3.5x3.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Wheelbarrow heaped with leaves, single front wheel, handles, support legs, pitchfork resting
- **Segments / pivots (4/8):** `barrow` (fixed); `leaf_heap` (mound swap); `wheel_front` (static); `pitchfork` (leans removable)
- **Reference first:** make/show a reference image of: chunky wheelbarrow heaped with autumn leaves, leaf green tub, single front wheel, wooden handles, pitchfork resting across heap. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wheelbarrow heaped with autumn leaves, leaf green tub, single front wheel, wooden handles, pitchfork resting across heap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): barrow, leaf_heap, wheel_front, pitchfork, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Leaf 11. `Leaf_CompostBinSet` — P2 · Prop · NEW · 7x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Three-bin compost: slatted bins, lids ajar, leaf/soil layers visible in open bin, thermometer dial
- **Segments / pivots (4/8):** `bins` (fixed); `lids` (hinge ajar); `layer_stack` (visible strata); `dial` (needle sweeps)
- **Reference first:** make/show a reference image of: chunky three-bin compost set, slatted wooden bins, lids ajar, open bin showing leaf and soil layers, round thermometer dial. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky three-bin compost set, slatted wooden bins, lids ajar, open bin showing leaf and soil layers, round thermometer dial, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bins, lids, layer_stack, dial, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Car — 11 models/textures

### Car 1. `Hero_SportsCoupe_v5` — P0 · Decorative vehicle (parked) · CORRECTED · 15x4.5x7 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE PARKED showroom/finished car, never driven: solid glossy glass all windows (not holes, no interior), closed doors/hood with seams+handles, spoiler, exhausts, wheels straight; job cars stay part-built panels if stages need panels
- **Segments / pivots (8/8):** `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `door_l` (swing visual); `door_r` (swing visual); `hood` (lifts visual)
- **Reference first:** make/show a reference image of: parked chunky sports coupe rear three-quarter view, electric blue with magenta accents, glossy paint, solid glossy translucent blue glass panes filling every window not open holes, closed doors with handles, rear spoiler on two posts, tail lights, exhaust pipes, four wheels in open arches. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky sports coupe rear three-quarter view, electric blue with magenta accents, glossy paint, solid glossy translucent blue glass panes filling every window not open holes, closed doors with handles, rear spoiler on two posts, tail lights, exhaust pipes, four wheels in open arches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, door_l, door_r, hood, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 2. `Hero_PolisherStation_v3` — P0 · Station · EXISTING · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Polisher arm with round pad, foam cannon holster, trigger, product bottles shelf
- **Segments / pivots (4/8):** `body` (fixed); `polisher_arm` (pivots); `polishing_pad` (rotates on arm); `trigger` (squeezes)
- **Reference first:** make/show a reference image of: chunky car detailing polisher station, coral cabinet, articulated arm with round white polishing pad, foam cannon in holster, product bottles. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky car detailing polisher station, coral cabinet, articulated arm with round white polishing pad, foam cannon in holster, product bottles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, polisher_arm, polishing_pad, trigger, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 3. `Car_FoamCannonWashArch` — P0 · Station · NEW · 12x11x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Drive-through style foam arch (decorative, car parked under it): nozzle row on arch, foam curtain shapes, side brushes as chunky cylinders
- **Segments / pivots (5/8):** `arch` (fixed); `nozzle_row` (fixed); `foam_curtain` (scale/fade shapes); `brush_l` (rotates); `brush_r` (rotates)
- **Reference first:** make/show a reference image of: chunky car wash foam arch, teal and coral frame, row of nozzles, white foam curtain shapes hanging, two big cylindrical side brushes with foam. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky car wash foam arch, teal and coral frame, row of nozzles, white foam curtain shapes hanging, two big cylindrical side brushes with foam, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): arch, nozzle_row, foam_curtain, brush_l, brush_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 4. `Car_DetailCartTrolley` — P1 · Prop · NEW · 5x5x3.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Detailing trolley: shelves with bottles, bucket on top, towel rail, caster wheels, polisher holster
- **Segments / pivots (4/8):** `cart` (fixed); `bottles` (fixed row); `towel` (drapes sway); `casters` (swivel)
- **Reference first:** make/show a reference image of: chunky detailing trolley cart, three shelves of colorful bottles, bucket on top, towel on rail, caster wheels, plum and teal. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky detailing trolley cart, three shelves of colorful bottles, bucket on top, towel on rail, caster wheels, plum and teal, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, bottles, towel, casters, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 5. `Car_TireShineStation` — P1 · Prop · NEW · 5x4x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Stack of tires, shine applicator pad, spray bottle, glossy wet-look tire top vs dull bottom contrast
- **Segments / pivots (3/8):** `tire_stack` (fixed); `applicator` (lifts); `spray_bottle` (trigger squeezes)
- **Reference first:** make/show a reference image of: stack of chunky car tires, top tire glossy wet black, lower tires dull grey, shine applicator pad and spray bottle beside. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh stack of chunky car tires, top tire glossy wet black, lower tires dull grey, shine applicator pad and spray bottle beside, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tire_stack, applicator, spray_bottle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 6. `Car_InteriorVacuumUnit` — P1 · Station · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Vacuum unit: canister with open lid showing filter, thick hose one clean curve, crevice nozzle attachments rack
- **Segments / pivots (4/8):** `canister` (fixed); `lid` (hinges open); `hose` (thick curve sway); `nozzles` (rack fixed)
- **Reference first:** make/show a reference image of: chunky car interior vacuum unit, coral canister with lid ajar showing filter, one thick clean hose curve, crevice nozzle attachments on rack. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky car interior vacuum unit, coral canister with lid ajar showing filter, one thick clean hose curve, crevice nozzle attachments on rack, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): canister, lid, hose, nozzles, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 7. `Car_ShowroomTurntable` — P1 · Station · NEW · 16x1.5x16 studs (L×H×W)
- **Functional aspects (acceptance test):** Round display turntable disc, rim lights, center hub; parked hero car sits on it, slow visual rotate only
- **Segments / pivots (3/8):** `disc` (rotates slowly visual); `rim_lights` (fixed emissive ring); `hub` (fixed)
- **Reference first:** make/show a reference image of: chunky round showroom turntable disc, dark glossy top, glowing teal rim light ring, magenta accent stripe, empty top surface. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky round showroom turntable disc, dark glossy top, glowing teal rim light ring, magenta accent stripe, empty top surface, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): disc, rim_lights, hub, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 8. `Car_WaxTinSet` — P2 · Prop · NEW · 4x2.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Open wax tin with glossy wax surface, applicator pad, microfiber towels folded stack, blank labels
- **Segments / pivots (4/8):** `tin` (fixed open); `wax_surface` (glossy swap); `pad` (lifts); `towels` (fixed stack)
- **Reference first:** make/show a reference image of: chunky open car wax tin with glossy amber wax surface, round applicator pad, folded teal and coral microfiber towels, blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky open car wax tin with glossy amber wax surface, round applicator pad, folded teal and coral microfiber towels, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tin, wax_surface, pad, towels, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 9. `Car_ClayBarKit` — P2 · Prop · NEW · 4x2x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Open kit case: clay bars in slots, spray bottle, towel; case lid hinges
- **Segments / pivots (4/8):** `case_base` (fixed); `case_lid` (hinges); `clay_bars` (fixed slots); `spray_bottle` (fixed)
- **Reference first:** make/show a reference image of: chunky open detailing kit case, clay bars in molded slots, spray bottle, folded towel, teal case with coral latches. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky open detailing kit case, clay bars in molded slots, spray bottle, folded towel, teal case with coral latches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): case_base, case_lid, clay_bars, spray_bottle, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 10. `Car_GarageDoorFacade` — P2 · Prop · NEW · 16x11x2 studs (L×H×W)
- **Functional aspects (acceptance test):** Garage facade: sectional door with window row solid glossy glass, side door closed, lantern lights, blank sign panel
- **Segments / pivots (5/8):** `facade` (fixed); `garage_door` (rolls up in sections visual); `window_glass` (solid glossy panes); `side_door` (swings); `lanterns` (fixed glow)
- **Reference first:** make/show a reference image of: chunky detailing garage facade, sectional door with row of solid glossy blue glass windows not holes, side door, lantern lights, blank sign panel, coral and cream. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky detailing garage facade, sectional door with row of solid glossy blue glass windows not holes, side door, lantern lights, blank sign panel, coral and cream, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): facade, garage_door, window_glass, side_door, lanterns, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Car 11. `Car_WheelDisplayRack` — P2 · Prop · NEW · 9x6x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Rack with four display wheels different rim styles, price-tag shapes blank, spotlights
- **Segments / pivots (3/8):** `rack` (fixed); `wheels` (static display); `spotlights` (pivot aim)
- **Reference first:** make/show a reference image of: chunky wheel display rack, four car wheels with different glossy rim styles on stands, blank tag shapes, small spotlights, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wheel display rack, four car wheels with different glossy rim styles on stands, blank tag shapes, small spotlights, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rack, wheels, spotlights, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Mining — 11 models/textures

### Mining 1. `Hero_OreCart_v3` — P0 · Prop · EXISTING · 6x4.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Open-top bin cavity with crystal load, flanged wheels for rails, dump lever, couplers
- **Segments / pivots (7/8):** `frame` (fixed); `dump_bin` (tilts to dump); `wheel_fl` (rotates on rail); `wheel_fr` (rotates); `wheel_rl` (rotates); `wheel_rr` (rotates); `dump_lever` (pivots)
- **Reference first:** make/show a reference image of: chunky mine ore cart, open bin overflowing glowing teal and amber crystals, riveted copper brown metal, four flanged wheels, dump lever, couplers. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mine ore cart, open bin overflowing glowing teal and amber crystals, riveted copper brown metal, four flanged wheels, dump lever, couplers, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 7 separate named parts (Roblox 8-part cap): frame, dump_bin, wheel_fl, wheel_fr, wheel_rl, wheel_rr, dump_lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 2. `Hero_OreCrusher_v3` — P0 · Station · EXISTING · 10x9x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Open hopper mouth, crusher rollers inside, discharge chute, sorted ore pile below
- **Segments / pivots (4/8):** `body` (fixed); `crusher_rollers` (rotate); `hopper_gate` (slides); `discharge_chute` (angles)
- **Reference first:** make/show a reference image of: chunky ore crusher machine, copper and slate body, open hopper mouth, toothed crusher rollers, discharge chute, crystal pile below. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky ore crusher machine, copper and slate body, open hopper mouth, toothed crusher rollers, discharge chute, crystal pile below, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, crusher_rollers, hopper_gate, discharge_chute, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 3. `Mining_PickaxeTool` — P0 · Held tool · NEW · 3.5x3x0.8 studs (L×H×W)
- **Functional aspects (acceptance test):** Pickaxe: curved double-point head, wooden handle grip, metal collar, crystal chip on one point
- **Segments / pivots (3/8):** `head` (fixed); `handle` (grip); `collar` (fixed)
- **Reference first:** make/show a reference image of: chunky pickaxe, curved steel double-point head, wooden handle, copper collar, small teal crystal chip on one point, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky pickaxe, curved steel double-point head, wooden handle, copper collar, small teal crystal chip on one point, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): head, handle, collar, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 4. `Mining_CrystalClusterSet` — P1 · Prop · NEW · 5x5x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Crystal cluster on rock base, big center crystal, smaller shards, glow facets; tier color swaps
- **Segments / pivots (3/8):** `rock_base` (fixed); `center_crystal` (fixed, color swap); `shards` (fixed cluster)
- **Reference first:** make/show a reference image of: chunky glowing crystal cluster on dark rock base, big teal center crystal, amber and violet shards, faceted glossy surfaces. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky glowing crystal cluster on dark rock base, big teal center crystal, amber and violet shards, faceted glossy surfaces, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rock_base, center_crystal, shards, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 5. `Mining_TunnelEntrance` — P1 · Station · NEW · 12x11x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Mine tunnel mouth: timber frame, dark open cavity, rail track entering, lanterns, warning sign blank
- **Segments / pivots (5/8):** `frame` (fixed); `cavity` (dark open mouth); `rails` (fixed entering); `lanterns` (sway); `sign_panel` (blank)
- **Reference first:** make/show a reference image of: chunky mine tunnel entrance, timber support frame, deep dark open cavity, rail track entering darkness, hanging lanterns, blank sign board no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mine tunnel entrance, timber support frame, deep dark open cavity, rail track entering darkness, hanging lanterns, blank sign board no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): frame, cavity, rails, lanterns, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 6. `Mining_RailTrackSegment` — P1 · Prop · NEW · 12x1x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Straight rail segment: two steel rails, wooden sleepers, gravel bed, buffer stop at one end
- **Segments / pivots (3/8):** `rails` (fixed); `sleepers` (fixed); `buffer_stop` (fixed)
- **Reference first:** make/show a reference image of: chunky mine rail track segment, two steel rails on wooden sleepers, gravel bed, red buffer stop at one end. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mine rail track segment, two steel rails on wooden sleepers, gravel bed, red buffer stop at one end, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rails, sleepers, buffer_stop, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 7. `Mining_DrillRig` — P1 · Station · NEW · 8x8x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Drill rig: mast, rotating drill bit into rock, control panel blank screen glossy, dust chute, tracks base
- **Segments / pivots (4/8):** `body` (fixed); `mast` (tilts); `drill_bit` (rotates and lowers); `control_panel` (glossy blank screen)
- **Reference first:** make/show a reference image of: chunky mining drill rig on tracks, tall mast, spiral drill bit touching rock, control panel with glossy blank screen, copper and slate, dust chute. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mining drill rig on tracks, tall mast, spiral drill bit touching rock, control panel with glossy blank screen, copper and slate, dust chute, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, mast, drill_bit, control_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 8. `Mining_SmelterFurnace` — P1 · Station · NEW · 8x9x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Furnace: arched open mouth with molten glow shapes, chimney, ingot mold tray, bellows side
- **Segments / pivots (5/8):** `body` (fixed); `furnace_door` (hinges); `molten_glow` (scale/flicker); `mold_tray` (slides out); `bellows` (pumps)
- **Reference first:** make/show a reference image of: chunky smelter furnace, stone and copper body, arched open mouth with glowing molten shapes, chimney, ingot mold tray, side bellows. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky smelter furnace, stone and copper body, arched open mouth with glowing molten shapes, chimney, ingot mold tray, side bellows, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, furnace_door, molten_glow, mold_tray, bellows, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 9. `Mining_IngotStackCrate` — P2 · Prop · NEW · 5x3.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Crate of stacked ingots gold/copper/teal-metal, one ingot separate, blank stencil panel
- **Segments / pivots (3/8):** `crate` (fixed open top); `ingots` (fixed stack); `loose_ingot` (lifts)
- **Reference first:** make/show a reference image of: chunky crate stacked with glossy gold copper and teal metal ingots, one loose ingot in front, blank side panel no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky crate stacked with glossy gold copper and teal metal ingots, one loose ingot in front, blank side panel no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate, ingots, loose_ingot, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 10. `Mining_HeadlampHelmet` — P2 · Prop · NEW · 2.5x2.5x2.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Miner helmet with headlamp lens solid glossy, strap, brim, crystal sticker shape no text
- **Segments / pivots (3/8):** `helmet` (fixed); `lamp_lens` (solid glossy emissive); `strap` (fixed)
- **Reference first:** make/show a reference image of: chunky miner helmet, amber shell, front headlamp with solid glossy glowing lens, chin strap, small crystal emblem shape no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky miner helmet, amber shell, front headlamp with solid glossy glowing lens, chin strap, small crystal emblem shape no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): helmet, lamp_lens, strap, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Mining 11. `Mining_RockWallPanel` — P2 · Texture panel · NEW · 12x9x0.8 studs (L×H×W)
- **Functional aspects (acceptance test):** Rock wall with embedded crystal veins, crack lines, one mined-out hollow pocket, support timber edge
- **Segments / pivots (4/8):** `wall` (fixed); `crystal_veins` (glow swap); `hollow_pocket` (dark recess); `timber` (fixed)
- **Reference first:** make/show a reference image of: chunky mine rock wall section, dark slate rock, glowing teal crystal veins, cracks, one mined hollow pocket, timber support edge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mine rock wall section, dark slate rock, glowing teal crystal veins, cracks, one mined hollow pocket, timber support edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, crystal_veins, hollow_pocket, timber, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Fishing — 11 models/textures

### Fishing 1. `Hero_FishingBoat_v3` — P0 · Decorative vehicle (parked) · CORRECTED · 18x8x7 studs (L×H×W)
- **Functional aspects (acceptance test):** DECORATIVE MOORED boat at pier, never driven/sailed in play: open walkable deck, cabin with solid glossy glass windows (not holes), closed cabin door, mast thick no thin rigging, portholes, fish crates
- **Segments / pivots (5/8):** `hull` (fixed moored, gentle bob visual); `cabin` (fixed); `rudder` (static); `propeller` (static); `mast_sail` (sways slight)
- **Reference first:** make/show a reference image of: moored chunky fishing boat at rest, sea green hull, open deck with benches and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast, round portholes, coiled rope as one solid torus, coral trim. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh moored chunky fishing boat at rest, sea green hull, open deck with benches and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast, round portholes, coiled rope as one solid torus, coral trim, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 5 separate named parts (Roblox 8-part cap): hull, cabin, rudder, propeller, mast_sail, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 2. `Hero_BaitShack_v3` — P0 · Station · EXISTING · 12x10x9 studs (L×H×W)
- **Functional aspects (acceptance test):** Shack with counter shutter, door, blank sign board, bait tanks visible at counter
- **Segments / pivots (4/8):** `body` (fixed); `door` (swings); `counter_shutter` (rolls up); `sign_board` (blank inlay)
- **Reference first:** make/show a reference image of: chunky bait shack, sea green planks, sunny yellow trim, counter with shutter, door, blank sign board, bait tanks, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky bait shack, sea green planks, sunny yellow trim, counter with shutter, door, blank sign board, bait tanks, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, door, counter_shutter, sign_board, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 3. `Fishing_RodTool` — P0 · Held tool · NEW · 1x6x1 studs (L×H×W)
- **Functional aspects (acceptance test):** Fishing rod: tapered pole, reel with handle, line guides as chunky rings, bobber and hook shape at tip (no thin line tangle)
- **Segments / pivots (3/8):** `rod` (fixed grip); `reel` (rotates, handle cranks); `bobber` (hangs at tip sway)
- **Reference first:** make/show a reference image of: chunky fishing rod, teal tapered pole, coral reel with crank handle, chunky line guide rings, red white bobber near tip, no thin tangled line, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky fishing rod, teal tapered pole, coral reel with crank handle, chunky line guide rings, red white bobber near tip, no thin tangled line, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rod, reel, bobber, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 4. `Fishing_CatchCrateSet` — P1 · Prop · NEW · 6x3.5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Open crates with fish shapes on ice, one fish tail-up, scale texture, ice chunks
- **Segments / pivots (3/8):** `crates` (fixed open top); `fish_set` (code swap by catch); `ice` (fixed chunks)
- **Reference first:** make/show a reference image of: chunky open fish crates on ice chunks, glossy silver teal and coral fish shapes, one tail-up, wooden slat crates. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky open fish crates on ice chunks, glossy silver teal and coral fish shapes, one tail-up, wooden slat crates, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crates, fish_set, ice, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 5. `Fishing_PierSegment` — P1 · Station · NEW · 14x3x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Pier deck segment: planks, posts into water, railing chunky, cleats, lantern post, tire fenders hanging
- **Segments / pivots (5/8):** `deck` (fixed); `posts` (fixed); `railing` (chunky fixed); `lantern` (sways); `fenders` (hang sway)
- **Reference first:** make/show a reference image of: chunky wooden pier segment, plank deck, thick posts, chunky railing, mooring cleats, lantern post, black tire fenders hanging on side. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky wooden pier segment, plank deck, thick posts, chunky railing, mooring cleats, lantern post, black tire fenders hanging on side, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): deck, posts, railing, lantern, fenders, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 6. `Fishing_TackleBoxOpen` — P1 · Prop · NEW · 4x2.5x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Open tackle box: tiered trays with lures bobbers hooks shapes, lid hinges, handle
- **Segments / pivots (4/8):** `box_base` (fixed); `lid` (hinges open); `trays` (fan out); `lures` (fixed shapes)
- **Reference first:** make/show a reference image of: chunky open tackle box, tiered trays with colorful lures bobbers and hook shapes, coral box, handle, lid open. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky open tackle box, tiered trays with colorful lures bobbers and hook shapes, coral box, handle, lid open, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): box_base, lid, trays, lures, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 7. `Fishing_NetAndBuoySet` — P2 · Prop · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Fishing net draped on frame with chunky mesh texture, buoys row, coiled rope torus, anchor leaning
- **Segments / pivots (4/8):** `net_frame` (fixed); `net_drape` (sways); `buoys` (fixed row); `anchor` (leans)
- **Reference first:** make/show a reference image of: chunky fishing net draped on wooden frame, thick mesh texture, red white buoys, coiled rope torus, small anchor leaning. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky fishing net draped on wooden frame, thick mesh texture, red white buoys, coiled rope torus, small anchor leaning, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): net_frame, net_drape, buoys, anchor, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 8. `Fishing_FishDisplayTank` — P2 · Station · NEW · 8x6x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Display tank: solid glossy translucent glass front (not hole), water volume, fish shapes inside, gravel and plant shapes, stand
- **Segments / pivots (4/8):** `tank_frame` (fixed); `glass_front` (solid glossy translucent panel); `fish_inside` (code swim shapes); `plants` (sway)
- **Reference first:** make/show a reference image of: chunky fish display tank on stand, solid glossy translucent blue glass front panel not a hole, fish shapes inside blue water, gravel and green plants. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky fish display tank on stand, solid glossy translucent blue glass front panel not a hole, fish shapes inside blue water, gravel and green plants, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tank_frame, glass_front, fish_inside, plants, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 9. `Fishing_CrabTrapStack` — P2 · Prop · NEW · 6x5x5 studs (L×H×W)
- **Functional aspects (acceptance test):** Stacked crab traps cage frames, buoy attached, rope coil, one crab shape inside top trap
- **Segments / pivots (4/8):** `trap_stack` (fixed); `top_trap_door` (hinges); `crab` (inside, claw wave); `buoy` (fixed)
- **Reference first:** make/show a reference image of: stack of chunky crab traps, cage frames with mesh texture, buoy and rope coil, one coral crab inside top trap. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh stack of chunky crab traps, cage frames with mesh texture, buoy and rope coil, one coral crab inside top trap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): trap_stack, top_trap_door, crab, buoy, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 10. `Fishing_LighthouseMini` — P2 · Prop · NEW · 7x16x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Mini lighthouse: striped tower, lamp room solid glossy glass, gallery rail chunky, door closed, rocks base
- **Segments / pivots (4/8):** `tower` (fixed); `lamp_glass` (solid glossy emissive); `light_beam` (rotates visual cone); `door` (swings)
- **Reference first:** make/show a reference image of: chunky mini lighthouse, coral and cream stripes, lamp room with solid glossy glowing glass, chunky gallery rail, closed door, rock base. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky mini lighthouse, coral and cream stripes, lamp room with solid glossy glowing glass, chunky gallery rail, closed door, rock base, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tower, lamp_glass, light_beam, door, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Fishing 11. `Fishing_WaterPanel` — P2 · Texture panel · NEW · 12x0.4x12 studs (L×H×W)
- **Functional aspects (acceptance test):** Water surface panel: wave texture, foam edge strip, lily pads, fish shadow shapes under surface, bobber ripple rings
- **Segments / pivots (4/8):** `panel` (fixed flat); `ripple_rings` (scale/fade inlay); `lily_pads` (fixed); `fish_shadows` (swap)
- **Reference first:** make/show a reference image of: flat water surface panel from above, teal waves with white foam edge, lily pads, dark fish shadows under surface, ripple rings. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh flat water surface panel from above, teal waves with white foam edge, lily pads, dark fish shadows under surface, ripple rings, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, ripple_rings, lily_pads, fish_shadows, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Soap — 11 models/textures

### Soap 1. `Hero_SoapPress_v3` — P0 · Station · EXISTING · 6x5.5x4.5 studs (L×H×W)
- **Functional aspects (acceptance test):** Crank wheel drives screw column, press plate over open mold tray cavity, soap bars, exit chute, lever, gauge
- **Segments / pivots (5/8):** `body` (fixed); `crank_wheel` (rotates on axle); `press_plate` (vertical slide); `mold_tray` (slides); `lever` (base hinge)
- **Reference first:** make/show a reference image of: chunky hand-crank soap press, bubble pink aqua lemon metal, big spoked crank wheel, screw column, raised press plate over open mold tray with pastel soap bars, exit chute, lever, gauge. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky hand-crank soap press, bubble pink aqua lemon metal, big spoked crank wheel, screw column, raised press plate over open mold tray with pastel soap bars, exit chute, lever, gauge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, crank_wheel, press_plate, mold_tray, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 2. `Hero_SoapStamper_v3` — P0 · Station · EXISTING · 10x6x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Automated stamper: conveyor belt, stamper head drops, exit gate, soap bars on belt
- **Segments / pivots (4/8):** `body` (fixed); `stamper_head` (vertical stamp); `conveyor_belt` (scrolls); `exit_gate` (slides)
- **Reference first:** make/show a reference image of: chunky automated soap stamper line, aqua and lemon machine, conveyor belt with pastel soap bars, stamper head above belt, exit gate, bubble dome details. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky automated soap stamper line, aqua and lemon machine, conveyor belt with pastel soap bars, stamper head above belt, exit gate, bubble dome details, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, stamper_head, conveyor_belt, exit_gate, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 3. `Soap_MixingVat` — P0 · Station · NEW · 7x7x7 studs (L×H×W)
- **Functional aspects (acceptance test):** Open vat cavity with glossy soap liquid surface, stirring paddle arm, pour spout, thermometer dial, bubble mounds on rim
- **Segments / pivots (5/8):** `vat` (fixed open cavity); `liquid_surface` (glossy color swap); `paddle_arm` (rotates in vat); `spout` (tilts pour); `dial` (needle sweeps)
- **Reference first:** make/show a reference image of: chunky soap mixing vat, bubble pink tank, open top with glossy aqua liquid and foam bubbles, stirring paddle arm, pour spout, thermometer dial. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky soap mixing vat, bubble pink tank, open top with glossy aqua liquid and foam bubbles, stirring paddle arm, pour spout, thermometer dial, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): vat, liquid_surface, paddle_arm, spout, dial, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 4. `Soap_MoldTraySet` — P1 · Prop · NEW · 5x2x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Silicone mold trays with soap bar cavities, some filled glossy pastel, one bar popped out beside
- **Segments / pivots (3/8):** `trays` (fixed stack); `filled_bars` (color swap); `popped_bar` (lifts)
- **Reference first:** make/show a reference image of: chunky silicone soap mold trays, grid cavities some filled glossy pastel soap, one finished bar popped out beside, aqua and pink trays. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky silicone soap mold trays, grid cavities some filled glossy pastel soap, one finished bar popped out beside, aqua and pink trays, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): trays, filled_bars, popped_bar, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 5. `Soap_CuringRack` — P1 · Station · NEW · 9x9x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Curing rack shelves rows of soap bars, fan on top, blank batch tags shapes
- **Segments / pivots (4/8):** `rack` (fixed); `shelves` (fixed rows); `soap_rows` (color swap); `fan` (rotates)
- **Reference first:** make/show a reference image of: chunky soap curing rack, wooden shelves rows of pastel soap bars, small fan on top, blank tag shapes no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky soap curing rack, wooden shelves rows of pastel soap bars, small fan on top, blank tag shapes no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): rack, shelves, soap_rows, fan, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 6. `Soap_CuttingStation` — P1 · Station · NEW · 7x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Soap loaf on cutting bed, wire cutter frame lowers, sliced bars fanned, crinkle cutter beside
- **Segments / pivots (4/8):** `bed` (fixed); `loaf` (fixed, slice swap); `cutter_frame` (lowers on hinges); `slices` (fan out)
- **Reference first:** make/show a reference image of: chunky soap cutting station, pastel soap loaf on bed, wire cutter frame raised, sliced bars fanned, crinkle cutter, lemon and aqua. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky soap cutting station, pastel soap loaf on bed, wire cutter frame raised, sliced bars fanned, crinkle cutter, lemon and aqua, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bed, loaf, cutter_frame, slices, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 7. `Soap_PackagingBench` — P1 · Station · NEW · 9x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Packaging bench: open boxes, soap bars, ribbon spools, stamp pad, finished wrapped bars stack blank labels
- **Segments / pivots (4/8):** `bench` (fixed); `open_boxes` (flaps hinge); `ribbon_spools` (rotate); `wrapped_stack` (fixed blank labels)
- **Reference first:** make/show a reference image of: chunky soap packaging bench, open pastel boxes, soap bars, ribbon spools, stamp pad, stack of wrapped bars with blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky soap packaging bench, open pastel boxes, soap bars, ribbon spools, stamp pad, stack of wrapped bars with blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bench, open_boxes, ribbon_spools, wrapped_stack, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 8. `Soap_BubbleDomeDisplay` — P2 · Prop · NEW · 6x6x6 studs (L×H×W)
- **Functional aspects (acceptance test):** Display dome solid glossy translucent (not hole) over soap pyramid, pedestal, bubble shapes around
- **Segments / pivots (4/8):** `pedestal` (fixed); `dome` (solid glossy translucent cover lifts); `soap_pyramid` (fixed); `bubbles` (float shapes)
- **Reference first:** make/show a reference image of: chunky display pedestal with solid glossy translucent bubble dome cover over pyramid of pastel soap bars, floating bubble shapes, pink and aqua. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky display pedestal with solid glossy translucent bubble dome cover over pyramid of pastel soap bars, floating bubble shapes, pink and aqua, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): pedestal, dome, soap_pyramid, bubbles, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 9. `Soap_IngredientShelf` — P2 · Prop · NEW · 9x8x3 studs (L×H×W)
- **Functional aspects (acceptance test):** Shelf jars with colored oils, dried flower bundles, honey dipper jar, blank labels
- **Segments / pivots (3/8):** `shelf` (fixed); `jars` (fixed row glossy contents); `flower_bundles` (hang sway)
- **Reference first:** make/show a reference image of: chunky ingredient shelf, glass jars with golden pink and aqua oils, dried flower bundles, honey jar with dipper, blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky ingredient shelf, glass jars with golden pink and aqua oils, dried flower bundles, honey jar with dipper, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): shelf, jars, flower_bundles, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 10. `Soap_DeliveryCart` — P2 · Prop · NEW · 6x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Hand cart stacked soap crates, handle, two wheels, strap; parked decorative cart
- **Segments / pivots (4/8):** `cart` (fixed parked); `crates` (stack swap); `wheels` (static); `strap` (fixed)
- **Reference first:** make/show a reference image of: parked chunky hand cart stacked with pastel soap crates, coral frame, two wheels, handle, securing strap. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh parked chunky hand cart stacked with pastel soap crates, coral frame, two wheels, handle, securing strap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, crates, wheels, strap, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

### Soap 11. `Soap_ShopCounterDisplay` — P2 · Station · NEW · 10x5x4 studs (L×H×W)
- **Functional aspects (acceptance test):** Shop counter glass display solid glossy front, soap rows inside, register blank glossy screen, blank sign panel
- **Segments / pivots (5/8):** `counter` (fixed); `glass_front` (solid glossy translucent); `soap_rows` (inside swap); `register_screen` (tilts blank glossy); `sign_panel` (blank)
- **Reference first:** make/show a reference image of: chunky soap shop counter, solid glossy translucent display front with pastel soap rows inside, register with blank glossy screen, blank sign panel no text, pink aqua lemon. Single object, 3/4 view, plain light background, no people/text/logo.
- **Prompt:** `/generate_mesh chunky soap shop counter, solid glossy translucent display front with pastel soap rows inside, register with blank glossy screen, blank sign panel no text, pink aqua lemon, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): counter, glass_front, soap_rows, register_screen, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently`

## Remaining 16 hero props — reference-image prompts (ranks 5–20)

Top-4 already exist (`01-soap-press-ref.png`, `02-pizza-oven-ref.png`, `03-painting-van-ref.png`, `04-trash-compactor-truck-ref.png`). The 16 below are the missing remainder of the 20-candidate ranking in `00-hero-prop-pipeline-final.md`. Each prompt is for the reference image itself (1024×1024, single object, 3/4 view, plain solid very light background, whole object in frame, vibrant stylized, chunky, rich painted texture, reads at 25% shrink). Make the image, check it against the functional aspects in the inventory entry above, then feed it reference-first into `/generate_mesh`. Vehicles: parked/moored decorative, solid glossy glass, no interior.

### Rank 5. `Hero_SportsCoupe_v5` — Car · 15x4.5x7 studs (L×H×W)
```
parked sports coupe rear three-quarter view on plain light background, electric blue glossy paint magenta accents, solid glossy translucent blue glass panes with sky reflection filling windshield side and rear windows, absolutely not open holes or empty cutouts, closed doors with handles and seams, rear spoiler on two posts, tail lights, twin exhausts, four chunky wheels in open arches with detailed hubcaps, vibrant stylized game prop, chunky forms, no people no text no logo no interior visible
```

### Rank 6. `Hero_SawmillBench_v3` — Logging · 12x6x6 studs (L×H×W)
```
sawmill bench three-quarter view, flat roller log bed leading into large circular saw blade partly exposed through red safety guard slot, log clamp arm raised, push handle, sawdust chute underneath, forest green frame amber accents wood grain texture, chunky vibrant stylized, plain light background, no people no text, blade teeth as texture not thin geometry
```

### Rank 7. `Hero_FishingBoat_v3` — Fishing · 18x8x7 studs (L×H×W)
```
moored fishing boat three-quarter view, sea green hull, open walkable deck with bench seats and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast with no thin rigging, round portholes, coiled rope as one solid torus, coral trim, chunky vibrant stylized, plain light background, no people no text
```

### Rank 8. `Hero_OreCart_v3` — Mining · 6x4.5x4 studs (L×H×W)
```
mine ore cart three-quarter view, open-top bin cavity overflowing glowing teal and amber crystals, riveted copper brown metal, four separate flanged wheels spaced for rails, side dump lever, coupler hooks front and back, chunky vibrant stylized, plain light background, no people no text
```

### Rank 9. `Hero_SnowplowTruck_v5` — Snow · 17x8.5x8 studs (L×H×W)
```
parked snowplow truck rear three-quarter view, cherry red cab solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacon lights, thick tread tires, chunky vibrant stylized, plain light background, no people no text no logo
```

### Rank 10. `Hero_LeafVacuumTrailer_v3` — Leaf · 11x7x6 studs (L×H×W)
```
parked leaf vacuum trailer on support leg three-quarter view, tangerine hopper box with rear dump door, leaf green frame, tow hitch tongue resting down, one thick curved intake tube with open round mouth, engine block with pull starter, two big wheels, plum accents, chunky vibrant stylized, plain light background, no people no text, no ribbed thin hose
```

### Rank 11. `Hero_SoapStamper_v3` — Soap · 10x6x6 studs (L×H×W)
```
automated soap stamper line segment three-quarter view, conveyor belt with pastel soap bars entering under raised stamper head, exit gate at far end, aqua and lemon painted metal, bubble dome details, chunky vibrant stylized, plain light background, no people no text no logo
```

### Rank 12. `Hero_PizzaScooter_v4` — Pizza · 7x5x3.5 studs (L×H×W)
```
parked pizza delivery scooter on kickstand three-quarter view, tomato red and cream body, big rear delivery box closed lid basil stripe, solid glossy round headlight lens, mirrors on thick stalks, two chunky wheels, chunky vibrant stylized, plain light background, no rider no people no text no logo
```

### Rank 13. `Hero_PaintMixingStation_v3` — Painting · 8x5x6 studs (L×H×W)
```
paint mixing station three-quarter view, coral cabinet, open paint can cavity with glossy teal paint surface under raised mixer paddle, rainbow swatch rack, shelf door ajar, drip tray, chunky vibrant stylized, plain light background, no people no text
```

### Rank 14. `Hero_SortingCompactor_v3` — Trash · 9x6x7 studs (L×H×W)
```
sorting compactor machine three-quarter view, cobalt and lime body, open hopper mouth cavity, ribbed compactor plate visible inside, discharge chute with gate, colored sorted bin slots, thick hydraulic cylinders, chunky vibrant stylized, plain light background, no people no text
```

### Rank 15. `Hero_PolisherStation_v3` — Car · 6x5x4 studs (L×H×W)
```
car polisher and foam cannon station three-quarter view, coral cabinet, articulated arm with round white polishing pad, foam cannon with translucent bottle in holster, product bottles shelf, trigger handle, chunky vibrant stylized, plain light background, no people no text no logo
```

### Rank 16. `Hero_LogLoaderCrane_v5` — Logging · 14x12x7 studs (L×H×W)
```
parked log loader crane vehicle three-quarter view, forest green and amber, solid glossy blue glass cab windows not holes closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four chunky wheels, chunky vibrant stylized, plain light background, no people no text, no thin cables
```

### Rank 17. `Hero_BaitShack_v3` — Fishing · 12x10x9 studs (L×H×W)
```
bait shack three-quarter view, sea green plank walls sunny yellow trim, serving counter with shutter rolled up, bait tanks on counter, closed door, blank sign board with no text, small roof overhang, chunky vibrant stylized, plain light background, no people
```

### Rank 18. `Hero_OreCrusher_v3` — Mining · 10x9x7 studs (L×H×W)
```
ore crusher machine three-quarter view, copper and slate body, open top hopper mouth cavity, toothed crusher rollers visible inside, discharge chute angled down, glowing crystal pile below chute, chunky vibrant stylized, plain light background, no people no text
```

### Rank 19. `Hero_SaltSpreader_v3` — Snow · 9x5x5 studs (L×H×W)
```
parked salt spreader trailer on support leg three-quarter view, ice blue hopper with open top white salt pile, lid ajar, rear spinner disc, tow hitch resting, two wheels, cherry red accents, chunky vibrant stylized, plain light background, no people no text
```

### Rank 20. `Hero_BackpackBlower_v3` — Leaf · 3x3.5x2.5 studs (L×H×W)
```
backpack leaf blower three-quarter view floating as single product, tangerine body with padded straps, long leaf green blower tube with flared nozzle mouth, throttle handle with trigger, round intake grill, chunky vibrant stylized, plain light background, no person wearing it no people no text
```

## Generation order (batched, fewest approvals)

1. All P0 CORRECTED vehicles first (they fix known wrong-function models), reference image shown each time.
2. P0 NEW held tools/stations (surface cleaner, washer cart, sprayer, peel station, wheelie bins, chainsaw, shovel, rake, foam arch, pickaxe, rod, mixing vat).
3. P1 core-loop stations/props game by game; P2 dressing last.
4. After each adopt: TEXTURE CHECK verdict must pass, Ctrl+S, publish backup. Blank/partial = quarantine, stays pending, regenerate — never count it toward the 10+.
