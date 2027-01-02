# Assistant prompts — additions for the 110+ inventory

Additions to `feed/assistant-prompts.md` (do not edit that file/feed from here; parent merges). Contains every NEW spec plus CORRECTED decorative-parked vehicle prompts that supersede the queue's driveable wording. EXISTING items are omitted — their prompts already live in assistant-prompts.md.

## Workflow (per model)

1. Make/show the reference image first (prompt in `model-inventory-110.md`; hero ranks 5–20 have full reference prompts there). Attach/show it to Studio Assistant before generating.
2. Paste the `/generate_mesh ...` prompt below.
3. Select the generated model (exactly one), type the exact **Adopt as** name in the plugin adopt box, click **ADOPT SELECTED MODEL**.
4. Accept only on TEXTURED verdict + functional aspects visible (cavity/glass/exit point). Blank/partial/wrong-function = reject, regenerate.
5. **Ctrl+S**, Publish to Roblox for online backup. Vehicles are decorative parked — if it comes back driveable-looking with hole windows, reject it.

## PressureWash — 10 additions

### 1. PW_SurfaceCleanerDisc
- Game: PressureWash | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 3.5x1x3.5
- Adopt as: `PW_SurfaceCleanerDisc`
- **REFERENCE IMAGE FIRST:** chunky round pressure-washer surface cleaner disc, teal domed deck, orange skirt rim, silver spinner bar visible under edge, top handle socket — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Flat round deck hovers over driveway, twin spinning jets implied under skirt, handle socket on top, dirty-water splash guard rim
- Animation parts wanted: `deck` (fixed); `spinner_bar` (rotates under deck around center axle); `handle_socket` (tilts on side pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky round pressure-washer surface cleaner disc, teal domed deck, orange skirt rim, silver spinner bar visible under edge, top handle socket, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): deck, spinner_bar, handle_socket, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 2. PW_WasherCartUnit
- Game: PressureWash | Kind: Station | Priority: P0 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `PW_WasherCartUnit`
- **REFERENCE IMAGE FIRST:** chunky mobile pressure washer cart on two big wheels, teal frame, orange engine block, big open hose reel drum with neatly wound thick hose as solid rings, white detergent tank, round gauge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Parked washer machine: open hose reel drum, pull-start engine block, detergent tank with cap, pressure gauge, wand holster clips on side
- Animation parts wanted: `body` (fixed); `hose_reel` (rotates on side axle); `detergent_cap` (twists off); `wand_holster` (fixed clips); `gauge_needle` (sweeps on gauge face) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mobile pressure washer cart on two big wheels, teal frame, orange engine block, big open hose reel drum with neatly wound thick hose as solid rings, white detergent tank, round gauge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, hose_reel, detergent_cap, wand_holster, gauge_needle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 3. PW_FoamCannonBottle
- Game: PressureWash | Kind: Held tool | Priority: P1 | Status: NEW | Target size (studs L×H×W): 2x2.5x2
- Adopt as: `PW_FoamCannonBottle`
- **REFERENCE IMAGE FIRST:** chunky foam cannon attachment, translucent aqua bottle with visible soap level, orange foam head, wide flat fan nozzle mouth, ribbed fill cap — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Translucent bottle under foam head, wide fan nozzle mouth where foam exits, fill cap, measurement stripes in texture
- Animation parts wanted: `bottle` (fixed); `foam_head` (twists on bottle neck); `nozzle_mouth` (fixed fan opening); `fill_cap` (twists) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky foam cannon attachment, translucent aqua bottle with visible soap level, orange foam head, wide flat fan nozzle mouth, ribbed fill cap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bottle, foam_head, nozzle_mouth, fill_cap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 4. PW_DirtyDrivewayPanel
- Game: PressureWash | Kind: Texture panel | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x0.4x12
- Adopt as: `PW_DirtyDrivewayPanel`
- **REFERENCE IMAGE FIRST:** flat square concrete driveway panel seen from above at angle, left half dark grimy stained concrete, right half bright clean concrete, one crisp straight dividing line, expansion joint grooves, corner drain grate — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Flat ground panel, half grimy dark concrete half clean bright concrete with crisp straight clean line, expansion joints, drain grate corner
- Animation parts wanted: `panel` (fixed flat); `clean_half` (separate flat inlay so code can swap dirt state); `grate` (fixed inset) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat square concrete driveway panel seen from above at angle, left half dark grimy stained concrete, right half bright clean concrete, one crisp straight dividing line, expansion joint grooves, corner drain grate, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, clean_half, grate, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 5. PW_DirtySidingWall
- Game: PressureWash | Kind: Texture panel | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x9x0.6
- Adopt as: `PW_DirtySidingWall`
- **REFERENCE IMAGE FIRST:** chunky house siding wall section, cream horizontal planks, dark green-brown grime streaks, one bright clean washed vertical stripe, white trim, one window filled with solid glossy sky-blue glass pane, not a hole — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Vertical house siding wall, horizontal planks, grime streaks under eave line, one clean washed stripe, window with solid glossy glass
- Animation parts wanted: `wall` (fixed); `window_glass` (fixed solid glossy pane); `clean_stripe` (separate inlay panel for state swap); `trim` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky house siding wall section, cream horizontal planks, dark green-brown grime streaks, one bright clean washed vertical stripe, white trim, one window filled with solid glossy sky-blue glass pane, not a hole, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, window_glass, clean_stripe, trim, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 6. PW_BucketFoamSet
- Game: PressureWash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 3x3x3
- Adopt as: `PW_BucketFoamSet`
- **REFERENCE IMAGE FIRST:** chunky wash bucket with open top full of white foam mounds, teal bucket, orange wash mitt draped over rim, brush and yellow sponge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open bucket cavity full of foam mounds, mitt draped on rim, brush handle sticking out, sponge on side ledge
- Animation parts wanted: `bucket` (fixed open cavity); `foam_top` (bobs/scales); `mitt` (drapes over rim, slight sway); `brush` (leans, removable) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wash bucket with open top full of white foam mounds, teal bucket, orange wash mitt draped over rim, brush and yellow sponge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bucket, foam_top, mitt, brush, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 7. PW_HoseReelWallMount
- Game: PressureWash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 4x4x2
- Adopt as: `PW_HoseReelWallMount`
- **REFERENCE IMAGE FIRST:** chunky wall-mounted hose reel, orange drum with thick teal hose wound in neat solid rings, crank handle, one clean hanging hose end with brass connector, no tangles — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Wall bracket, open drum with thick hose wound as solid rings, crank handle, loose hose end with connector hanging in one clean curve
- Animation parts wanted: `bracket` (fixed); `drum` (rotates on wall axle); `crank` (rotates with drum); `hose_end` (sways from drum) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wall-mounted hose reel, orange drum with thick teal hose wound in neat solid rings, crank handle, one clean hanging hose end with brass connector, no tangles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bracket, drum, crank, hose_end, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 8. PW_JobSignAFrame
- Game: PressureWash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 3.5x4.5x2
- Adopt as: `PW_JobSignAFrame`
- **REFERENCE IMAGE FIRST:** chunky A-frame sidewalk sign, teal frame, two blank cream face panels with orange border stripes, no text, hinged at top, rubber feet — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Two hinged boards, blank bright face panels for code-added text/icons, feet flat on ground
- Animation parts wanted: `board_front` (hinges at top); `board_back` (hinges at top); `face_panel` (fixed blank inlay) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky A-frame sidewalk sign, teal frame, two blank cream face panels with orange border stripes, no text, hinged at top, rubber feet, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): board_front, board_back, face_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 9. PW_ConeBarrierSet
- Game: PressureWash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x3x2
- Adopt as: `PW_ConeBarrierSet`
- **REFERENCE IMAGE FIRST:** three chunky orange traffic cones with white reflective bands and one orange-white striped barrier bar resting across their top slots — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Three traffic cones plus striped barrier bar resting in cone slots, marks active wash zone
- Animation parts wanted: `cone_l` (fixed); `cone_m` (fixed); `cone_r` (fixed); `barrier_bar` (lifts out of slots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh three chunky orange traffic cones with white reflective bands and one orange-white striped barrier bar resting across their top slots, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cone_l, cone_m, cone_r, barrier_bar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 10. PW_DeckChairDirtyClean
- Game: PressureWash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 4x4.5x4
- Adopt as: `PW_DeckChairDirtyClean`
- **REFERENCE IMAGE FIRST:** chunky patio deck chair, left half dull grimy grey-green, right half bright clean white and teal, slatted back, armrests, striped cushion — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Patio chair half grimy half clean for before/after gag, slatted back, armrests
- Animation parts wanted: `chair` (fixed); `grime_half` (separate shell overlay code can hide); `cushion` (lifts off seat) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky patio deck chair, left half dull grimy grey-green, right half bright clean white and teal, slatted back, armrests, striped cushion, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): chair, grime_half, cushion, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Painting — 10 additions

### 11. Hero_PaintingVan_v5
- Game: Painting | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 16x8x7
- Adopt as: `Hero_PaintingVan_v5`
- **REFERENCE IMAGE FIRST:** parked chunky house painting crew van, rear three-quarter view, teal and coral body, cream roof, rainbow paint swatch stripes, solid glossy translucent blue glass panes with sky reflection filling every window, absolutely not open holes, closed sliding door and rear double doors with handles, roof ladder with visible rungs on two parallel rails, four wheels in open arches — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: solid glossy glass in every window (not holes, no interior needed), closed sliding/rear doors with seams+handles, roof ladder on two rails+four feet (not a slab), rainbow swatch stripes, wheels straight parked
- Animation parts wanted: `body` (fixed parked); `wheel_fl` (static, axle pivot kept); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `sliding_door` (slides along side rail for visual open); `rear_doors` (swing on outer hinges); `ladder` (lifts off roof rails) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky house painting crew van, rear three-quarter view, teal and coral body, cream roof, rainbow paint swatch stripes, solid glossy translucent blue glass panes with sky reflection filling every window, absolutely not open holes, closed sliding door and rear double doors with handles, roof ladder with visible rungs on two parallel rails, four wheels in open arches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, sliding_door, rear_doors, ladder, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 12. Paint_SprayerRig
- Game: Painting | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 4x4x3
- Adopt as: `Paint_SprayerRig`
- **REFERENCE IMAGE FIRST:** chunky paint sprayer rig on wheels, plum and coral body, open hopper with glossy paint, holstered spray gun with fan tip, big pressure knob, one thick clean hose curve — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Airless sprayer: paint hopper with open top, spray gun in holster with fan tip, pressure knob, thick short hose as one clean curve
- Animation parts wanted: `body` (fixed); `hopper_lid` (hinges); `spray_gun` (lifts from holster); `pressure_knob` (rotates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky paint sprayer rig on wheels, plum and coral body, open hopper with glossy paint, holstered spray gun with fan tip, big pressure knob, one thick clean hose curve, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, hopper_lid, spray_gun, pressure_knob, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 13. Paint_RollerTraySet
- Game: Painting | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 4x2x3
- Adopt as: `Paint_RollerTraySet`
- **REFERENCE IMAGE FIRST:** chunky paint roller tray with glossy coral paint pool, ribbed ramp, fuzzy roller resting across rim, extension pole, teal tray — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open roller tray with paint pool and ribbed ramp, roller resting across rim, extension pole socket
- Animation parts wanted: `tray` (fixed open cavity); `paint_pool` (flat glossy surface, color swap); `roller` (rolls on ramp); `pole` (leans in socket) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky paint roller tray with glossy coral paint pool, ribbed ramp, fuzzy roller resting across rim, extension pole, teal tray, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tray, paint_pool, roller, pole, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 14. Paint_LadderExtension
- Game: Painting | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 3x14x1.5
- Adopt as: `Paint_LadderExtension`
- **REFERENCE IMAGE FIRST:** tall chunky extension ladder, cream rails, coral rungs, two sliding sections, pulley block, rubber feet, small paint shelf hook — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Two sliding ladder sections, chunky rungs, rope pulley block, rubber feet, paint shelf hook at top
- Animation parts wanted: `section_lower` (fixed); `section_upper` (slides up along rails); `pulley_block` (fixed); `shelf_hook` (swings) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh tall chunky extension ladder, cream rails, coral rungs, two sliding sections, pulley block, rubber feet, small paint shelf hook, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): section_lower, section_upper, pulley_block, shelf_hook, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 15. Paint_ScaffoldTower
- Game: Painting | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 10x12x5
- Adopt as: `Paint_ScaffoldTower`
- **REFERENCE IMAGE FIRST:** chunky mobile scaffold tower, teal tube frame, wooden plank platform, chunky guard rails, end ladder, four caster wheels, paint cans on platform — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Mobile scaffold: plank platform with guard rails, ladder end frame, caster wheels with brakes, paint cans on platform
- Animation parts wanted: `frame` (fixed); `platform` (raises/lowers in steps); `caster_fl` (swivels); `caster_fr` (swivels); `guard_rail` (fixed chunky rails) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mobile scaffold tower, teal tube frame, wooden plank platform, chunky guard rails, end ladder, four caster wheels, paint cans on platform, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): frame, platform, caster_fl, caster_fr, guard_rail, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 16. Paint_DropClothPanel
- Game: Painting | Kind: Texture panel | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x0.3x10
- Adopt as: `Paint_DropClothPanel`
- **REFERENCE IMAGE FIRST:** flat canvas drop cloth panel from above, cream canvas with colorful paint splatters and drips, one folded corner, blue painter tape stripe along one edge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Flat drop cloth with paint splatter texture, folded corner, taped edge stripe; protects floor zone visually
- Animation parts wanted: `cloth` (fixed flat); `folded_corner` (lifts); `tape_edge` (fixed stripe) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat canvas drop cloth panel from above, cream canvas with colorful paint splatters and drips, one folded corner, blue painter tape stripe along one edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): cloth, folded_corner, tape_edge, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 17. Paint_SwatchFanDeck
- Game: Painting | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 3x1x3
- Adopt as: `Paint_SwatchFanDeck`
- **REFERENCE IMAGE FIRST:** chunky fanned paint color swatch deck on a metal ring, rainbow cards spread like a hand fan, blank backs, no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Fanned color swatch cards on a ring, each card solid color, blank backs
- Animation parts wanted: `fan_cards` (spread/close around ring pivot); `ring` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fanned paint color swatch deck on a metal ring, rainbow cards spread like a hand fan, blank backs, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 2 separate named parts (Roblox 8-part cap): fan_cards, ring, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 18. Paint_CanStackCrates
- Game: Painting | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x4x4
- Adopt as: `Paint_CanStackCrates`
- **REFERENCE IMAGE FIRST:** chunky wooden crate full of paint cans, lids ajar showing glossy coral teal and lemon paint surfaces, plum crate slats — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Crate with open top holding paint cans, lids ajar showing glossy paint colors, handle cutouts as solid recesses
- Animation parts wanted: `crate` (fixed open top); `can_lids` (hinge ajar); `paint_surfaces` (glossy color-swap discs) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wooden crate full of paint cans, lids ajar showing glossy coral teal and lemon paint surfaces, plum crate slats, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate, can_lids, paint_surfaces, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 19. Paint_WallHalfPainted
- Game: Painting | Kind: Texture panel | Priority: P2 | Status: NEW | Target size (studs L×H×W): 12x9x0.6
- Adopt as: `Paint_WallHalfPainted`
- **REFERENCE IMAGE FIRST:** chunky interior wall section, left half dull beige, right half fresh vibrant teal with crisp straight roller edge, white baseboard, window with solid glossy sky-blue glass, outlet plates — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Interior wall half old dull color half fresh vibrant with crisp roller edge, baseboard, window solid glossy glass, outlet plates
- Animation parts wanted: `wall` (fixed); `fresh_half` (separate inlay for state swap); `window_glass` (solid glossy pane); `baseboard` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky interior wall section, left half dull beige, right half fresh vibrant teal with crisp straight roller edge, white baseboard, window with solid glossy sky-blue glass, outlet plates, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, fresh_half, window_glass, baseboard, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 20. Paint_BrushJarStation
- Game: Painting | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 3x3.5x3
- Adopt as: `Paint_BrushJarStation`
- **REFERENCE IMAGE FIRST:** chunky jar of paint brushes bristles up with coral and teal paint on tips, glass-blue jar, paint drips, draped rag — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open jar cavity with brushes standing bristles-up, paint drips in texture, rag draped on side
- Animation parts wanted: `jar` (fixed open cavity); `brushes` (bob individually); `rag` (drapes, slight sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky jar of paint brushes bristles up with coral and teal paint on tips, glass-blue jar, paint drips, draped rag, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): jar, brushes, rag, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Pizza — 10 additions

### 21. Hero_PizzaScooter_v4
- Game: Pizza | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 7x5x3.5
- Adopt as: `Hero_PizzaScooter_v4`
- **REFERENCE IMAGE FIRST:** parked chunky pizza delivery scooter on kickstand, tomato red and cream body, big rear delivery box with closed lid and basil stripe, solid glossy round headlight lens, mirrors, two wheels, no rider — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED ONLY on kickstand, never driven: solid glossy headlight lens, closed delivery box with lid seam, mirrors, wheels straight
- Animation parts wanted: `body` (fixed parked on kickstand); `wheel_front` (static); `wheel_rear` (static); `handlebars` (slight visual turn); `delivery_box_lid` (hinges open) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky pizza delivery scooter on kickstand, tomato red and cream body, big rear delivery box with closed lid and basil stripe, solid glossy round headlight lens, mirrors, two wheels, no rider, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 5 separate named parts (Roblox 8-part cap): body, wheel_front, wheel_rear, handlebars, delivery_box_lid, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 22. Pizza_PeelAndDoughStation
- Game: Pizza | Kind: Station | Priority: P0 | Status: NEW | Target size (studs L×H×W): 8x4.5x4
- Adopt as: `Pizza_PeelAndDoughStation`
- **REFERENCE IMAGE FIRST:** chunky pizza prep table, flour-dusted top, tray of pale dough balls, long wooden pizza peel resting flat, open flour sack, basil green legs — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Flour-dusted prep table, dough balls in open tray, long pizza peel resting blade-flat, flour sack open top
- Animation parts wanted: `table` (fixed); `dough_tray` (slides out); `peel` (lifts/tilts from rest); `flour_sack` (fixed open top) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pizza prep table, flour-dusted top, tray of pale dough balls, long wooden pizza peel resting flat, open flour sack, basil green legs, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): table, dough_tray, peel, flour_sack, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 23. Pizza_ToppingBar
- Game: Pizza | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 10x4.5x4
- Adopt as: `Pizza_ToppingBar`
- **REFERENCE IMAGE FIRST:** chunky pizza topping bar counter, row of open bins with red sauce, cheese shreds, green peppers, pepperoni discs, solid glossy translucent guard panel on posts, ladles — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Sneeze-guard glass as solid glossy translucent panel, open topping bins with distinct colors, ladle rests
- Animation parts wanted: `body` (fixed); `guard_glass` (fixed solid glossy panel); `bin_lids` (hinge); `ladles` (rest in bins) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pizza topping bar counter, row of open bins with red sauce, cheese shreds, green peppers, pepperoni discs, solid glossy translucent guard panel on posts, ladles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, guard_glass, bin_lids, ladles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 24. Pizza_RawPizzaDisc
- Game: Pizza | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 3.5x0.5x3.5
- Adopt as: `Pizza_RawPizzaDisc`
- **REFERENCE IMAGE FIRST:** chunky raw pizza disc from above, puffy golden crust rim, red sauce ring, pale cheese layer, pepperoni and basil bumps, on round metal pan — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Flat raw pizza on peel-ready disc, sauce ring, cheese and topping bumps, crust rim; topping state swaps
- Animation parts wanted: `crust` (fixed); `sauce_layer` (flat inlay swap); `cheese_layer` (inlay swap); `toppings` (separate bump cluster swap) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky raw pizza disc from above, puffy golden crust rim, red sauce ring, pale cheese layer, pepperoni and basil bumps, on round metal pan, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): crust, sauce_layer, cheese_layer, toppings, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 25. Pizza_BakedPizzaBoxStack
- Game: Pizza | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 4x3x4
- Adopt as: `Pizza_BakedPizzaBoxStack`
- **REFERENCE IMAGE FIRST:** stack of chunky cream pizza boxes with tomato stripes, top lid ajar showing baked cheese pizza, solid white steam curls, no text or logo — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stack of closed pizza boxes, top lid ajar revealing baked pizza, steam curls as solid shapes
- Animation parts wanted: `box_stack` (fixed); `top_lid` (hinges ajar); `pizza_inside` (fixed baked disc); `steam` (rise/fade shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky cream pizza boxes with tomato stripes, top lid ajar showing baked cheese pizza, solid white steam curls, no text or logo, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): box_stack, top_lid, pizza_inside, steam, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 26. Pizza_DoughMixer
- Game: Pizza | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x7x5
- Adopt as: `Pizza_DoughMixer`
- **REFERENCE IMAGE FIRST:** chunky commercial dough mixer, cream and tomato body, open steel bowl with pale dough blob, raised spiral hook arm, speed lever, guard ring — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open mixing bowl cavity with dough blob, spiral hook arm raised, speed lever, bowl guard ring
- Animation parts wanted: `body` (fixed); `mixer_arm` (lowers/raises); `hook` (rotates in bowl); `bowl` (slides out); `lever` (pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky commercial dough mixer, cream and tomato body, open steel bowl with pale dough blob, raised spiral hook arm, speed lever, guard ring, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, mixer_arm, hook, bowl, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 27. Pizza_MenuBoardPanel
- Game: Pizza | Kind: Texture panel | Priority: P2 | Status: NEW | Target size (studs L×H×W): 8x6x0.5
- Adopt as: `Pizza_MenuBoardPanel`
- **REFERENCE IMAGE FIRST:** chunky wall menu board, dark green panels in warm wood frame, blank panels with small pizza slice corner icons, no text no words — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Blank menu board panels in chunky frame for code text/icons, small pizza slice icons in texture corners only, no words
- Animation parts wanted: `board` (fixed); `face_panels` (blank inlays swap); `frame` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wall menu board, dark green panels in warm wood frame, blank panels with small pizza slice corner icons, no text no words, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): board, face_panels, frame, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 28. Pizza_IngredientCrates
- Game: Pizza | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x4x4
- Adopt as: `Pizza_IngredientCrates`
- **REFERENCE IMAGE FIRST:** chunky stacked ingredient crates, open crate of glossy red tomatoes, basil leaves, cheese wheel with cut wedge showing pale interior — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stacked open crates: tomatoes, basil, cheese wheels with wedge cut showing interior
- Animation parts wanted: `crate_stack` (fixed); `tomato_crate` (open top); `cheese_wheel` (wedge separates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stacked ingredient crates, open crate of glossy red tomatoes, basil leaves, cheese wheel with cut wedge showing pale interior, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate_stack, tomato_crate, cheese_wheel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 29. Pizza_CounterRegister
- Game: Pizza | Kind: Station | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x4.5x4
- Adopt as: `Pizza_CounterRegister`
- **REFERENCE IMAGE FIRST:** chunky pizza shop counter with register, glossy blank teal screen, card reader, glass tip jar with gold coins, tomato and cream panels, no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Counter with register, blank screen panel glossy, card reader, tip jar open top with coins
- Animation parts wanted: `counter` (fixed); `register_screen` (tilts, glossy blank); `card_reader` (fixed); `tip_jar` (open top) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pizza shop counter with register, glossy blank teal screen, card reader, glass tip jar with gold coins, tomato and cream panels, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): counter, register_screen, card_reader, tip_jar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 30. Pizza_OutdoorTableSet
- Game: Pizza | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 7x7x7
- Adopt as: `Pizza_OutdoorTableSet`
- **REFERENCE IMAGE FIRST:** chunky outdoor pizza table set, round cream table, tomato and basil striped umbrella canopy, two chairs, pizza pan and cups — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Round table, umbrella canopy, two chairs, pizza pan and cups on top
- Animation parts wanted: `table` (fixed); `umbrella` (opens/closes around pole); `chairs` (fixed); `pan` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky outdoor pizza table set, round cream table, tomato and basil striped umbrella canopy, two chairs, pizza pan and cups, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): table, umbrella, chairs, pan, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Trash — 10 additions

### 31. Hero_TrashTruck_v5
- Game: Trash | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 24x9x7.5
- Adopt as: `Hero_TrashTruck_v5`
- **REFERENCE IMAGE FIRST:** parked long chunky garbage compactor truck rear three-quarter view, rear face is a huge open hollow hopper cavity with ribbed blue compactor plate inside, angled loading sill, thick lime hydraulic cylinders, red tail lights, hi-vis lime cobalt coral body, solid glossy blue glass cab windows not holes, closed cab doors, four wheels, absolutely not a flat closed back — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: rear is huge OPEN hopper cavity with ribbed compactor plate inside, loading sill, thick hydraulic cylinders, solid glossy glass cab windows (not holes), closed cab doors, wheels straight
- Animation parts wanted: `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `compactor_plate` (slides inside hopper cavity); `hopper_door` (swings above opening); `cab_doors` (swing visual only) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked long chunky garbage compactor truck rear three-quarter view, rear face is a huge open hollow hopper cavity with ribbed blue compactor plate inside, angled loading sill, thick lime hydraulic cylinders, red tail lights, hi-vis lime cobalt coral body, solid glossy blue glass cab windows not holes, closed cab doors, four wheels, absolutely not a flat closed back, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, compactor_plate, hopper_door, cab_doors, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 32. Trash_WheelieBinSet
- Game: Trash | Kind: Prop | Priority: P0 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `Trash_WheelieBinSet`
- **REFERENCE IMAGE FIRST:** three chunky wheelie bins in lime cobalt and coral, lids ajar showing dark open cavities, wheels, handle bars, ribbed sides — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Three wheelie bins different colors, lids ajar at different angles, open cavities, wheels and handle bars
- Animation parts wanted: `bin_l` (fixed); `lid_l` (hinges); `bin_m` (fixed); `lid_m` (hinges); `bin_r` (fixed); `lid_r` (hinges) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh three chunky wheelie bins in lime cobalt and coral, lids ajar showing dark open cavities, wheels, handle bars, ribbed sides, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 6 separate named parts (Roblox 8-part cap): bin_l, lid_l, bin_m, lid_m, bin_r, lid_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 33. Trash_BagPileCluster
- Game: Trash | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x4x6
- Adopt as: `Trash_BagPileCluster`
- **REFERENCE IMAGE FIRST:** cluster of chunky tied black and teal trash bags with knot tops, one split bag spilling silver cans and a bottle, glossy plastic — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Tied trash bags with knot tops, one split bag spilling cans, glossy plastic highlights
- Animation parts wanted: `bag_cluster` (fixed); `split_bag` (fixed open tear); `cans` (scatter pieces code can hide) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh cluster of chunky tied black and teal trash bags with knot tops, one split bag spilling silver cans and a bottle, glossy plastic, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bag_cluster, split_bag, cans, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 34. Trash_GrabberTool
- Game: Trash | Kind: Held tool | Priority: P1 | Status: NEW | Target size (studs L×H×W): 1x4.5x1
- Adopt as: `Trash_GrabberTool`
- **REFERENCE IMAGE FIRST:** chunky trash grabber tool, coral handle with trigger, long silver shaft, two orange claw jaws at tip, single object no hand — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Long grabber: squeeze handle, shaft, two claw jaws that open/close at tip where trash is gripped
- Animation parts wanted: `handle` (fixed grip); `trigger` (squeezes); `shaft` (fixed); `jaw_l` (pivots open/close); `jaw_r` (pivots open/close) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky trash grabber tool, coral handle with trigger, long silver shaft, two orange claw jaws at tip, single object no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): handle, trigger, shaft, jaw_l, jaw_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 35. Trash_DumpsterOpen
- Game: Trash | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 10x6x6
- Adopt as: `Trash_DumpsterOpen`
- **REFERENCE IMAGE FIRST:** chunky industrial dumpster, cobalt body, one top lid open showing trash bag pile inside deep cavity, side fork pockets, caster wheels, lime lids — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Big dumpster, two top lids one open showing bag pile inside cavity, side pockets, caster wheels, drain plug
- Animation parts wanted: `body` (fixed open cavity); `lid_l` (hinges open); `lid_r` (hinges); `bag_pile` (inside, code swap); `casters` (swivel) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky industrial dumpster, cobalt body, one top lid open showing trash bag pile inside deep cavity, side fork pockets, caster wheels, lime lids, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, lid_l, lid_r, bag_pile, casters, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 36. Trash_RecyclingStation
- Game: Trash | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 9x6x4
- Adopt as: `Trash_RecyclingStation`
- **REFERENCE IMAGE FIRST:** chunky recycling sorting station, three open chutes with lime cobalt coral rims, bottle can and paper shapes above slots, bin doors below, no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Three open sorting chutes with colored rims, bottle/can/paper shapes above slots, bin doors below
- Animation parts wanted: `body` (fixed); `chute_flaps` (swing inward); `bin_doors` (swing); `sort_icons` (blank colored shapes no text) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky recycling sorting station, three open chutes with lime cobalt coral rims, bottle can and paper shapes above slots, bin doors below, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, chute_flaps, bin_doors, sort_icons, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 37. Trash_StreetSweeperCart
- Game: Trash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x5x4
- Adopt as: `Trash_StreetSweeperCart`
- **REFERENCE IMAGE FIRST:** chunky janitor street cart, lime bin with open top, broom and dustpan clipped on sides, bag roll, caster wheels, coral handle — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Janitor cart: open bin, broom and dustpan clipped on side, bag roll, caster wheels
- Animation parts wanted: `cart` (fixed); `bin_lid` (hinges); `broom` (clips on side, removable); `dustpan` (clips on side) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky janitor street cart, lime bin with open top, broom and dustpan clipped on sides, bag roll, caster wheels, coral handle, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, bin_lid, broom, dustpan, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 38. Trash_CrushedCanCluster
- Game: Trash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 4x2x4
- Adopt as: `Trash_CrushedCanCluster`
- **REFERENCE IMAGE FIRST:** cluster of chunky crushed soda cans and plastic bottles on ground, dented silver coral and teal, glossy, scattered pickup props — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Scattered crushed cans and bottles, dented shapes, pull tabs, glossy metal
- Animation parts wanted: `cluster` (fixed); `can_pieces` (individual code hide on pickup) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh cluster of chunky crushed soda cans and plastic bottles on ground, dented silver coral and teal, glossy, scattered pickup props, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 2 separate named parts (Roblox 8-part cap): cluster, can_pieces, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 39. Trash_TirePile
- Game: Trash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x4x6
- Adopt as: `Trash_TirePile`
- **REFERENCE IMAGE FIRST:** stack of chunky old tires with open dark centers, deep tread, one leaning against stack, silver hubcap on top — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stacked old tires with open centers, one leaning, tread texture, hubcap on top
- Animation parts wanted: `tire_stack` (fixed); `leaning_tire` (rolls visual); `hubcap` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky old tires with open dark centers, deep tread, one leaning against stack, silver hubcap on top, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tire_stack, leaning_tire, hubcap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 40. Trash_ParkBenchLitter
- Game: Trash | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 8x4x3
- Adopt as: `Trash_ParkBenchLitter`
- **REFERENCE IMAGE FIRST:** chunky park bench, teal slats, litter cups wrappers and small trash bag on and under bench, small side bin — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Park bench with litter props on/under it: cups, wrappers, bag; clean state = litter hidden
- Animation parts wanted: `bench` (fixed); `litter_set` (code hide on clean); `bin_side` (fixed small bin) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky park bench, teal slats, litter cups wrappers and small trash bag on and under bench, small side bin, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bench, litter_set, bin_side, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Logging — 10 additions

### 41. Hero_LogLoaderCrane_v5
- Game: Logging | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 14x12x7
- Adopt as: `Hero_LogLoaderCrane_v5`
- **REFERENCE IMAGE FIRST:** parked chunky log loader crane vehicle, forest green and amber, solid glossy blue glass cab windows not holes, closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four wheels — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: solid glossy glass cab (not holes), closed cab door, grapple claw open/closed visual, outrigger feet down, wheels straight
- Animation parts wanted: `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `crane_boom` (pivots at base); `crane_stick` (pivots at boom tip); `grapple` (claw opens/closes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky log loader crane vehicle, forest green and amber, solid glossy blue glass cab windows not holes, closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, crane_boom, crane_stick, grapple, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 42. Logging_ChainsawTool
- Game: Logging | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 3.5x1.5x1.2
- Adopt as: `Logging_ChainsawTool`
- **REFERENCE IMAGE FIRST:** chunky chainsaw, flannel red body, silver guide bar with chain teeth, black wrap handle, rear trigger handle, fuel cap, no hand — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Chainsaw: guide bar with chain teeth in texture, rear handle+trigger, front wrap handle, fuel cap, pull starter
- Animation parts wanted: `body` (fixed); `trigger` (squeezes); `guide_bar` (fixed); `chain` (texture scroll state); `starter_cord` (pulls) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky chainsaw, flannel red body, silver guide bar with chain teeth, black wrap handle, rear trigger handle, fuel cap, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, trigger, guide_bar, chain, starter_cord, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 43. Logging_LogPileStack
- Game: Logging | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 10x6x6
- Adopt as: `Logging_LogPileStack`
- **REFERENCE IMAGE FIRST:** pyramid stack of chunky cut logs, bark brown sides, pale cut ends with growth rings, one loose log in front — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Pyramid log stack, cut ends with growth rings texture, bark sides, one log separate on ground
- Animation parts wanted: `log_stack` (fixed); `loose_log` (rolls visual); `end_caps` (ring texture) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh pyramid stack of chunky cut logs, bark brown sides, pale cut ends with growth rings, one loose log in front, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): log_stack, loose_log, end_caps, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 44. Logging_StumpGrinder
- Game: Logging | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `Logging_StumpGrinder`
- **REFERENCE IMAGE FIRST:** chunky stump grinder machine, amber body, toothed steel cutting wheel at front with guard, handle bars, chip deflector flap, two wheels — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Grinder machine: toothed cutting wheel at front partially guarded, handle bars, chip deflector, wheels
- Animation parts wanted: `body` (fixed); `cutting_wheel` (rotates on axle); `deflector` (tilts); `handle_bars` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stump grinder machine, amber body, toothed steel cutting wheel at front with guard, handle bars, chip deflector flap, two wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, cutting_wheel, deflector, handle_bars, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 45. Logging_SplitterMachine
- Game: Logging | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 8x4.5x4
- Adopt as: `Logging_SplitterMachine`
- **REFERENCE IMAGE FIRST:** chunky log splitter machine, forest green beam, steel wedge, sliding pusher plate, log in cradle, thick hydraulic cylinder, control lever — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Log splitter: horizontal beam, wedge at end, pusher plate slides, log cradle, hydraulic cylinder thick
- Animation parts wanted: `body` (fixed); `pusher_plate` (slides along beam); `wedge` (fixed); `lever` (pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky log splitter machine, forest green beam, steel wedge, sliding pusher plate, log in cradle, thick hydraulic cylinder, control lever, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, pusher_plate, wedge, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 46. Logging_TreeStumpCluster
- Game: Logging | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x3x6
- Adopt as: `Logging_TreeStumpCluster`
- **REFERENCE IMAGE FIRST:** three chunky tree stumps with growth ring tops and roots, axe stuck in tallest stump, wood chips scattered — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Three stumps different heights, ring tops, roots, axe stuck in tallest, wood chips scattered
- Animation parts wanted: `stumps` (fixed); `axe` (rocks in stump); `chips` (code hide) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh three chunky tree stumps with growth ring tops and roots, axe stuck in tallest stump, wood chips scattered, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): stumps, axe, chips, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 47. Logging_PlankStackBundle
- Game: Logging | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 10x4x5
- Adopt as: `Logging_PlankStackBundle`
- **REFERENCE IMAGE FIRST:** chunky bundle of sawn planks on pallet, pale wood with grain, spacer sticks, coral strapping bands, forklift gap underneath — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Strapping-banded plank bundle, end grain, spacer sticks between layers, forklift gap under pallet
- Animation parts wanted: `bundle` (fixed); `straps` (fixed); `top_planks` (lift off layer) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky bundle of sawn planks on pallet, pale wood with grain, spacer sticks, coral strapping bands, forklift gap underneath, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bundle, straps, top_planks, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 48. Logging_SaplingPlanterSet
- Game: Logging | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x4x5
- Adopt as: `Logging_SaplingPlanterSet`
- **REFERENCE IMAGE FIRST:** chunky crate of green saplings in terracotta pots, teal watering can, small shovel in soil mound — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Crate of saplings in pots, watering can, small shovel stuck in soil mound
- Animation parts wanted: `crate` (fixed open top); `saplings` (sway); `watering_can` (tilts); `shovel` (fixed in mound) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky crate of green saplings in terracotta pots, teal watering can, small shovel in soil mound, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): crate, saplings, watering_can, shovel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 49. Logging_CampfireLogRing
- Game: Logging | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x3x6
- Adopt as: `Logging_CampfireLogRing`
- **REFERENCE IMAGE FIRST:** chunky campfire ring of stones, log seats, stacked fire logs with solid orange flame shapes, kettle on tripod — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stone ring, log seats, fire logs with solid flame shapes, kettle tripod
- Animation parts wanted: `stone_ring` (fixed); `flames` (scale/flicker shapes); `log_seats` (fixed); `kettle` (swings on tripod) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky campfire ring of stones, log seats, stacked fire logs with solid orange flame shapes, kettle on tripod, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): stone_ring, flames, log_seats, kettle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 50. Logging_BarkTexturePanel
- Game: Logging | Kind: Texture panel | Priority: P2 | Status: NEW | Target size (studs L×H×W): 8x8x0.5
- Adopt as: `Logging_BarkTexturePanel`
- **REFERENCE IMAGE FIRST:** flat forest floor texture panel from above, brown bark mulch, green moss patches, crossing roots, small red mushrooms in corner — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Bark/moss ground panel texture tile, roots crossing, mushrooms cluster corner
- Animation parts wanted: `panel` (fixed flat); `mushrooms` (fixed cluster); `roots` (raised shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat forest floor texture panel from above, brown bark mulch, green moss patches, crossing roots, small red mushrooms in corner, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, mushrooms, roots, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Snow — 10 additions

### 51. Hero_SnowplowTruck_v5
- Game: Snow | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 17x8.5x8
- Adopt as: `Hero_SnowplowTruck_v5`
- **REFERENCE IMAGE FIRST:** parked chunky snowplow truck rear three-quarter view, cherry red cab with solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacons, four wheels — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: front plow blade on arms angled, open rear salt bed with salt pile+spinner, solid glossy glass cab (not holes), roof beacons, wheels straight
- Animation parts wanted: `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `plow_blade` (angles/lifts on arms); `salt_spreader` (spinner rotates); `cab_doors` (swing visual) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky snowplow truck rear three-quarter view, cherry red cab with solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacons, four wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, plow_blade, salt_spreader, cab_doors, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 52. Snow_ShovelTool
- Game: Snow | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 1.5x5x2
- Adopt as: `Snow_ShovelTool`
- **REFERENCE IMAGE FIRST:** chunky snow shovel, cherry red wide scoop blade holding white snow load, silver shaft, D-handle grip, no hand — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Snow shovel: wide scoop blade with snow load, D-handle grip, shaft, wear strip on blade edge
- Animation parts wanted: `blade` (fixed scoop); `snow_load` (code hide after throw); `shaft` (fixed); `d_handle` (grip) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky snow shovel, cherry red wide scoop blade holding white snow load, silver shaft, D-handle grip, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): blade, snow_load, shaft, d_handle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 53. Snow_SnowblowerMachine
- Game: Snow | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `Snow_SnowblowerMachine`
- **REFERENCE IMAGE FIRST:** chunky walk-behind snowblower, cherry red body, open front housing showing spiral auger, tall angled discharge chute, handle bars, chunky wheels — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Walk-behind snowblower: open auger housing mouth with auger blades, discharge chute angled, handle bars, wheels/tracks
- Animation parts wanted: `body` (fixed); `auger` (rotates in open housing); `chute` (rotates to aim); `deflector` (tilts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky walk-behind snowblower, cherry red body, open front housing showing spiral auger, tall angled discharge chute, handle bars, chunky wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, auger, chute, deflector, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 54. Snow_DrivewayPanel
- Game: Snow | Kind: Texture panel | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x0.4x12
- Adopt as: `Snow_DrivewayPanel`
- **REFERENCE IMAGE FIRST:** flat driveway panel from above, left half white snow with tire tracks, right half cleared dark asphalt, crisp straight shovel line, snow bank along edge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Driveway half snow-covered half cleared dark asphalt, crisp shovel line, snow bank along cleared edge, tire tracks in snow half
- Animation parts wanted: `panel` (fixed); `snow_half` (inlay swap); `cleared_half` (inlay swap); `snow_bank` (raised edge) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat driveway panel from above, left half white snow with tire tracks, right half cleared dark asphalt, crisp straight shovel line, snow bank along edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, snow_half, cleared_half, snow_bank, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 55. Snow_IceMeltBagStack
- Game: Snow | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 5x4x4
- Adopt as: `Snow_IceMeltBagStack`
- **REFERENCE IMAGE FIRST:** stack of chunky ice melt bags in ice blue and white, top bag open with white granules and coral scoop, blank labels no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stacked ice-melt bags, top bag open with scoop and white granules, blank labels no text
- Animation parts wanted: `bag_stack` (fixed); `top_bag` (open mouth); `scoop` (rests in granules) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky ice melt bags in ice blue and white, top bag open with white granules and coral scoop, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bag_stack, top_bag, scoop, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 56. Snow_SnowmanBuildSet
- Game: Snow | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x7x5
- Adopt as: `Snow_SnowmanBuildSet`
- **REFERENCE IMAGE FIRST:** chunky snowman, three stacked snowballs, carrot nose, stick arms, violet scarf, coal buttons and eyes, twig smile — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Three snowballs stacked, carrot nose, stick arms, scarf, coal buttons; head separate for build stages
- Animation parts wanted: `base_ball` (fixed); `mid_ball` (stacks); `head_ball` (stacks, carrot nose); `stick_arms` (pivot wave) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky snowman, three stacked snowballs, carrot nose, stick arms, violet scarf, coal buttons and eyes, twig smile, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): base_ball, mid_ball, head_ball, stick_arms, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 57. Snow_IcicleRoofEdge
- Game: Snow | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 10x4x2
- Adopt as: `Snow_IcicleRoofEdge`
- **REFERENCE IMAGE FIRST:** chunky roof eave section, snow cap on shingles, row of translucent blue icicles, gutter, warm glowing solid glass window below not a hole — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Roof eave section with snow cap and icicle row, gutter, warm window solid glossy glass below
- Animation parts wanted: `eave` (fixed); `snow_cap` (fixed); `icicles` (code hide as they clear); `window_glass` (solid glossy warm pane) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky roof eave section, snow cap on shingles, row of translucent blue icicles, gutter, warm glowing solid glass window below not a hole, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): eave, snow_cap, icicles, window_glass, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 58. Snow_SledSet
- Game: Snow | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x2.5x3
- Adopt as: `Snow_SledSet`
- **REFERENCE IMAGE FIRST:** chunky wooden sled with curved runners, thick rope handle, snow dusting, colorful gift boxes on seat — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Wooden sled with runners, rope handle as one thick curve, snow dusting, gift boxes on seat
- Animation parts wanted: `sled` (fixed); `runners` (fixed); `rope_handle` (thick curve sway); `gift_boxes` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wooden sled with curved runners, thick rope handle, snow dusting, colorful gift boxes on seat, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): sled, runners, rope_handle, gift_boxes, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 59. Snow_HotDrinkStand
- Game: Snow | Kind: Station | Priority: P2 | Status: NEW | Target size (studs L×H×W): 7x7x4
- Adopt as: `Snow_HotDrinkStand`
- **REFERENCE IMAGE FIRST:** chunky winter hot drink stand, violet and cream, striped awning, steel urn with spigot, stack of cups, blank sign panel no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Winter drink stand: counter, urn with spigot, cup stack, striped awning, blank sign panel
- Animation parts wanted: `stand` (fixed); `awning` (fixed); `urn_spigot` (pivots); `cup_stack` (fixed); `sign_panel` (blank inlay) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky winter hot drink stand, violet and cream, striped awning, steel urn with spigot, stack of cups, blank sign panel no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): stand, awning, urn_spigot, cup_stack, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 60. Snow_FrozenPondPanel
- Game: Snow | Kind: Texture panel | Priority: P2 | Status: NEW | Target size (studs L×H×W): 12x0.4x12
- Adopt as: `Snow_FrozenPondPanel`
- **REFERENCE IMAGE FIRST:** flat frozen pond ice panel from above, pale blue ice with white cracks, snow patches, skate swirl marks, reeds at edge, dark fish shape under ice — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Ice panel with cracks texture, snow patches, skate marks, reed cluster at edge, fish silhouette under ice
- Animation parts wanted: `panel` (fixed flat); `crack_inlay` (swap state); `reeds` (sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat frozen pond ice panel from above, pale blue ice with white cracks, snow patches, skate swirl marks, reeds at edge, dark fish shape under ice, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, crack_inlay, reeds, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Leaf — 10 additions

### 61. Hero_LeafVacuumTrailer_v3
- Game: Leaf | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 11x7x6
- Adopt as: `Hero_LeafVacuumTrailer_v3`
- **REFERENCE IMAGE FIRST:** parked chunky leaf vacuum trailer on support leg, tangerine hopper box, leaf green frame, rear dump door, one thick curved intake tube with open round mouth, engine block, tow hitch resting on ground, two wheels, plum accents — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED trailer on support leg, never towed in play: tangerine hopper, rear dump door, thick intake tube with open round mouth, engine block, tow hitch resting
- Animation parts wanted: `body` (fixed parked); `wheel_l` (static); `wheel_r` (static); `intake_hose` (swings at mount, open mouth); `dump_door` (hinges up); `support_leg` (fixed down) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky leaf vacuum trailer on support leg, tangerine hopper box, leaf green frame, rear dump door, one thick curved intake tube with open round mouth, engine block, tow hitch resting on ground, two wheels, plum accents, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 6 separate named parts (Roblox 8-part cap): body, wheel_l, wheel_r, intake_hose, dump_door, support_leg, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 62. Leaf_RakeTool
- Game: Leaf | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 3x5.5x1
- Adopt as: `Leaf_RakeTool`
- **REFERENCE IMAGE FIRST:** chunky leaf rake, wide fan head with thick tines holding orange leaves, long wooden handle, green grip, no hand — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Leaf rake: wide fan head with chunky tines, leaves caught in tines, long handle grip
- Animation parts wanted: `head` (fixed fan); `tines` (chunky fixed); `caught_leaves` (code hide); `handle` (grip) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky leaf rake, wide fan head with thick tines holding orange leaves, long wooden handle, green grip, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): head, tines, caught_leaves, handle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 63. Leaf_PileCluster
- Game: Leaf | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 7x3.5x7
- Adopt as: `Leaf_PileCluster`
- **REFERENCE IMAGE FIRST:** big chunky autumn leaf pile mound, orange red and gold leaf shapes layered on surface, rake groove marks, boot print hollow — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Big leaf pile mound, individual leaf shapes on surface, rake marks, one boot print hollow; size stages swap
- Animation parts wanted: `pile_mound` (scale stages); `surface_leaves` (scatter swap); `boot_hollow` (fixed dent) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh big chunky autumn leaf pile mound, orange red and gold leaf shapes layered on surface, rake groove marks, boot print hollow, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): pile_mound, surface_leaves, boot_hollow, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 64. Leaf_BaggingStation
- Game: Leaf | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x5x5
- Adopt as: `Leaf_BaggingStation`
- **REFERENCE IMAGE FIRST:** chunky leaf bagging station, frame holding open brown paper bag with wide funnel mouth, two filled tied bags beside, leaf green frame — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Bag stand frame holding open paper leaf bag, funnel mouth, filled bags beside, tie string
- Animation parts wanted: `frame` (fixed); `open_bag` (mouth open cavity); `funnel` (lifts off); `filled_bags` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky leaf bagging station, frame holding open brown paper bag with wide funnel mouth, two filled tied bags beside, leaf green frame, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): frame, open_bag, funnel, filled_bags, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 65. Leaf_MulcherMachine
- Game: Leaf | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 7x6x5
- Adopt as: `Leaf_MulcherMachine`
- **REFERENCE IMAGE FIRST:** chunky leaf mulcher machine, leaf green body, wide open top hopper funnel, side discharge chute into bin, engine block, wheels — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Mulcher: open top hopper funnel, discharge chute into bin, engine block, wheels, safety guard
- Animation parts wanted: `body` (fixed); `hopper_funnel` (open mouth); `discharge_chute` (angles); `bin` (slides out) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky leaf mulcher machine, leaf green body, wide open top hopper funnel, side discharge chute into bin, engine block, wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, hopper_funnel, discharge_chute, bin, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 66. Leaf_LawnPanel
- Game: Leaf | Kind: Texture panel | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x0.4x12
- Adopt as: `Leaf_LawnPanel`
- **REFERENCE IMAGE FIRST:** flat lawn panel from above, left half covered orange autumn leaves, right half clean striped green grass, crisp straight rake line, leaf drift along edge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Lawn half leaf-covered half clean green, crisp rake line, leaf drift against fence edge strip
- Animation parts wanted: `panel` (fixed); `leaf_half` (inlay swap); `clean_half` (inlay swap); `drift` (raised edge) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat lawn panel from above, left half covered orange autumn leaves, right half clean striped green grass, crisp straight rake line, leaf drift along edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, leaf_half, clean_half, drift, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 67. Leaf_TarpDragSheet
- Game: Leaf | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 9x1.5x7
- Adopt as: `Leaf_TarpDragSheet`
- **REFERENCE IMAGE FIRST:** chunky green tarp sheet on ground with mound of autumn leaves, corner grommets, two thick drag ropes, folded edge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Tarp sheet with leaf load mound, corner grommets, drag ropes as thick curves, folded edge
- Animation parts wanted: `tarp` (fixed flat); `leaf_load` (mound swap); `ropes` (thick curves sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky green tarp sheet on ground with mound of autumn leaves, corner grommets, two thick drag ropes, folded edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tarp, leaf_load, ropes, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 68. Leaf_TreeAutumnHero
- Game: Leaf | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 9x14x9
- Adopt as: `Leaf_TreeAutumnHero`
- **REFERENCE IMAGE FIRST:** chunky stylized autumn tree, thick brown trunk with roots, layered canopy blobs in orange red and gold, few falling leaf shapes — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Chunky autumn tree, thick trunk, layered canopy blobs orange/red/gold, falling leaf shapes, roots
- Animation parts wanted: `trunk` (fixed); `canopy` (sways); `falling_leaves` (code animated shapes); `roots` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stylized autumn tree, thick brown trunk with roots, layered canopy blobs in orange red and gold, few falling leaf shapes, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): trunk, canopy, falling_leaves, roots, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 69. Leaf_WheelbarrowLeaves
- Game: Leaf | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x3.5x3.5
- Adopt as: `Leaf_WheelbarrowLeaves`
- **REFERENCE IMAGE FIRST:** chunky wheelbarrow heaped with autumn leaves, leaf green tub, single front wheel, wooden handles, pitchfork resting across heap — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Wheelbarrow heaped with leaves, single front wheel, handles, support legs, pitchfork resting
- Animation parts wanted: `barrow` (fixed); `leaf_heap` (mound swap); `wheel_front` (static); `pitchfork` (leans removable) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wheelbarrow heaped with autumn leaves, leaf green tub, single front wheel, wooden handles, pitchfork resting across heap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): barrow, leaf_heap, wheel_front, pitchfork, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 70. Leaf_CompostBinSet
- Game: Leaf | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 7x5x4
- Adopt as: `Leaf_CompostBinSet`
- **REFERENCE IMAGE FIRST:** chunky three-bin compost set, slatted wooden bins, lids ajar, open bin showing leaf and soil layers, round thermometer dial — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Three-bin compost: slatted bins, lids ajar, leaf/soil layers visible in open bin, thermometer dial
- Animation parts wanted: `bins` (fixed); `lids` (hinge ajar); `layer_stack` (visible strata); `dial` (needle sweeps) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky three-bin compost set, slatted wooden bins, lids ajar, open bin showing leaf and soil layers, round thermometer dial, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bins, lids, layer_stack, dial, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Car — 10 additions

### 71. Hero_SportsCoupe_v5
- Game: Car | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 15x4.5x7
- Adopt as: `Hero_SportsCoupe_v5`
- **REFERENCE IMAGE FIRST:** parked chunky sports coupe rear three-quarter view, electric blue with magenta accents, glossy paint, solid glossy translucent blue glass panes filling every window not open holes, closed doors with handles, rear spoiler on two posts, tail lights, exhaust pipes, four wheels in open arches — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE PARKED showroom/finished car, never driven: solid glossy glass all windows (not holes, no interior), closed doors/hood with seams+handles, spoiler, exhausts, wheels straight; job cars stay part-built panels if stages need panels
- Animation parts wanted: `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `door_l` (swing visual); `door_r` (swing visual); `hood` (lifts visual) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky sports coupe rear three-quarter view, electric blue with magenta accents, glossy paint, solid glossy translucent blue glass panes filling every window not open holes, closed doors with handles, rear spoiler on two posts, tail lights, exhaust pipes, four wheels in open arches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, door_l, door_r, hood, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 72. Car_FoamCannonWashArch
- Game: Car | Kind: Station | Priority: P0 | Status: NEW | Target size (studs L×H×W): 12x11x4
- Adopt as: `Car_FoamCannonWashArch`
- **REFERENCE IMAGE FIRST:** chunky car wash foam arch, teal and coral frame, row of nozzles, white foam curtain shapes hanging, two big cylindrical side brushes with foam — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Drive-through style foam arch (decorative, car parked under it): nozzle row on arch, foam curtain shapes, side brushes as chunky cylinders
- Animation parts wanted: `arch` (fixed); `nozzle_row` (fixed); `foam_curtain` (scale/fade shapes); `brush_l` (rotates); `brush_r` (rotates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky car wash foam arch, teal and coral frame, row of nozzles, white foam curtain shapes hanging, two big cylindrical side brushes with foam, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): arch, nozzle_row, foam_curtain, brush_l, brush_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 73. Car_DetailCartTrolley
- Game: Car | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 5x5x3.5
- Adopt as: `Car_DetailCartTrolley`
- **REFERENCE IMAGE FIRST:** chunky detailing trolley cart, three shelves of colorful bottles, bucket on top, towel on rail, caster wheels, plum and teal — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Detailing trolley: shelves with bottles, bucket on top, towel rail, caster wheels, polisher holster
- Animation parts wanted: `cart` (fixed); `bottles` (fixed row); `towel` (drapes sway); `casters` (swivel) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky detailing trolley cart, three shelves of colorful bottles, bucket on top, towel on rail, caster wheels, plum and teal, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, bottles, towel, casters, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 74. Car_TireShineStation
- Game: Car | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 5x4x4
- Adopt as: `Car_TireShineStation`
- **REFERENCE IMAGE FIRST:** stack of chunky car tires, top tire glossy wet black, lower tires dull grey, shine applicator pad and spray bottle beside — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stack of tires, shine applicator pad, spray bottle, glossy wet-look tire top vs dull bottom contrast
- Animation parts wanted: `tire_stack` (fixed); `applicator` (lifts); `spray_bottle` (trigger squeezes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky car tires, top tire glossy wet black, lower tires dull grey, shine applicator pad and spray bottle beside, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tire_stack, applicator, spray_bottle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 75. Car_InteriorVacuumUnit
- Game: Car | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `Car_InteriorVacuumUnit`
- **REFERENCE IMAGE FIRST:** chunky car interior vacuum unit, coral canister with lid ajar showing filter, one thick clean hose curve, crevice nozzle attachments on rack — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Vacuum unit: canister with open lid showing filter, thick hose one clean curve, crevice nozzle attachments rack
- Animation parts wanted: `canister` (fixed); `lid` (hinges open); `hose` (thick curve sway); `nozzles` (rack fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky car interior vacuum unit, coral canister with lid ajar showing filter, one thick clean hose curve, crevice nozzle attachments on rack, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): canister, lid, hose, nozzles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 76. Car_ShowroomTurntable
- Game: Car | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 16x1.5x16
- Adopt as: `Car_ShowroomTurntable`
- **REFERENCE IMAGE FIRST:** chunky round showroom turntable disc, dark glossy top, glowing teal rim light ring, magenta accent stripe, empty top surface — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Round display turntable disc, rim lights, center hub; parked hero car sits on it, slow visual rotate only
- Animation parts wanted: `disc` (rotates slowly visual); `rim_lights` (fixed emissive ring); `hub` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky round showroom turntable disc, dark glossy top, glowing teal rim light ring, magenta accent stripe, empty top surface, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): disc, rim_lights, hub, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 77. Car_WaxTinSet
- Game: Car | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 4x2.5x4
- Adopt as: `Car_WaxTinSet`
- **REFERENCE IMAGE FIRST:** chunky open car wax tin with glossy amber wax surface, round applicator pad, folded teal and coral microfiber towels, blank labels no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open wax tin with glossy wax surface, applicator pad, microfiber towels folded stack, blank labels
- Animation parts wanted: `tin` (fixed open); `wax_surface` (glossy swap); `pad` (lifts); `towels` (fixed stack) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open car wax tin with glossy amber wax surface, round applicator pad, folded teal and coral microfiber towels, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tin, wax_surface, pad, towels, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 78. Car_ClayBarKit
- Game: Car | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 4x2x3
- Adopt as: `Car_ClayBarKit`
- **REFERENCE IMAGE FIRST:** chunky open detailing kit case, clay bars in molded slots, spray bottle, folded towel, teal case with coral latches — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open kit case: clay bars in slots, spray bottle, towel; case lid hinges
- Animation parts wanted: `case_base` (fixed); `case_lid` (hinges); `clay_bars` (fixed slots); `spray_bottle` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open detailing kit case, clay bars in molded slots, spray bottle, folded towel, teal case with coral latches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): case_base, case_lid, clay_bars, spray_bottle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 79. Car_GarageDoorFacade
- Game: Car | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 16x11x2
- Adopt as: `Car_GarageDoorFacade`
- **REFERENCE IMAGE FIRST:** chunky detailing garage facade, sectional door with row of solid glossy blue glass windows not holes, side door, lantern lights, blank sign panel, coral and cream — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Garage facade: sectional door with window row solid glossy glass, side door closed, lantern lights, blank sign panel
- Animation parts wanted: `facade` (fixed); `garage_door` (rolls up in sections visual); `window_glass` (solid glossy panes); `side_door` (swings); `lanterns` (fixed glow) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky detailing garage facade, sectional door with row of solid glossy blue glass windows not holes, side door, lantern lights, blank sign panel, coral and cream, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): facade, garage_door, window_glass, side_door, lanterns, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 80. Car_WheelDisplayRack
- Game: Car | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 9x6x3
- Adopt as: `Car_WheelDisplayRack`
- **REFERENCE IMAGE FIRST:** chunky wheel display rack, four car wheels with different glossy rim styles on stands, blank tag shapes, small spotlights, no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Rack with four display wheels different rim styles, price-tag shapes blank, spotlights
- Animation parts wanted: `rack` (fixed); `wheels` (static display); `spotlights` (pivot aim) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wheel display rack, four car wheels with different glossy rim styles on stands, blank tag shapes, small spotlights, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rack, wheels, spotlights, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Mining — 9 additions

### 81. Mining_PickaxeTool
- Game: Mining | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 3.5x3x0.8
- Adopt as: `Mining_PickaxeTool`
- **REFERENCE IMAGE FIRST:** chunky pickaxe, curved steel double-point head, wooden handle, copper collar, small teal crystal chip on one point, no hand — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Pickaxe: curved double-point head, wooden handle grip, metal collar, crystal chip on one point
- Animation parts wanted: `head` (fixed); `handle` (grip); `collar` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pickaxe, curved steel double-point head, wooden handle, copper collar, small teal crystal chip on one point, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): head, handle, collar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 82. Mining_CrystalClusterSet
- Game: Mining | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 5x5x5
- Adopt as: `Mining_CrystalClusterSet`
- **REFERENCE IMAGE FIRST:** chunky glowing crystal cluster on dark rock base, big teal center crystal, amber and violet shards, faceted glossy surfaces — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Crystal cluster on rock base, big center crystal, smaller shards, glow facets; tier color swaps
- Animation parts wanted: `rock_base` (fixed); `center_crystal` (fixed, color swap); `shards` (fixed cluster) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky glowing crystal cluster on dark rock base, big teal center crystal, amber and violet shards, faceted glossy surfaces, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rock_base, center_crystal, shards, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 83. Mining_TunnelEntrance
- Game: Mining | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x11x4
- Adopt as: `Mining_TunnelEntrance`
- **REFERENCE IMAGE FIRST:** chunky mine tunnel entrance, timber support frame, deep dark open cavity, rail track entering darkness, hanging lanterns, blank sign board no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Mine tunnel mouth: timber frame, dark open cavity, rail track entering, lanterns, warning sign blank
- Animation parts wanted: `frame` (fixed); `cavity` (dark open mouth); `rails` (fixed entering); `lanterns` (sway); `sign_panel` (blank) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine tunnel entrance, timber support frame, deep dark open cavity, rail track entering darkness, hanging lanterns, blank sign board no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): frame, cavity, rails, lanterns, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 84. Mining_RailTrackSegment
- Game: Mining | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 12x1x4
- Adopt as: `Mining_RailTrackSegment`
- **REFERENCE IMAGE FIRST:** chunky mine rail track segment, two steel rails on wooden sleepers, gravel bed, red buffer stop at one end — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Straight rail segment: two steel rails, wooden sleepers, gravel bed, buffer stop at one end
- Animation parts wanted: `rails` (fixed); `sleepers` (fixed); `buffer_stop` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine rail track segment, two steel rails on wooden sleepers, gravel bed, red buffer stop at one end, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rails, sleepers, buffer_stop, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 85. Mining_DrillRig
- Game: Mining | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 8x8x6
- Adopt as: `Mining_DrillRig`
- **REFERENCE IMAGE FIRST:** chunky mining drill rig on tracks, tall mast, spiral drill bit touching rock, control panel with glossy blank screen, copper and slate, dust chute — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Drill rig: mast, rotating drill bit into rock, control panel blank screen glossy, dust chute, tracks base
- Animation parts wanted: `body` (fixed); `mast` (tilts); `drill_bit` (rotates and lowers); `control_panel` (glossy blank screen) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mining drill rig on tracks, tall mast, spiral drill bit touching rock, control panel with glossy blank screen, copper and slate, dust chute, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, mast, drill_bit, control_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 86. Mining_SmelterFurnace
- Game: Mining | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 8x9x7
- Adopt as: `Mining_SmelterFurnace`
- **REFERENCE IMAGE FIRST:** chunky smelter furnace, stone and copper body, arched open mouth with glowing molten shapes, chimney, ingot mold tray, side bellows — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Furnace: arched open mouth with molten glow shapes, chimney, ingot mold tray, bellows side
- Animation parts wanted: `body` (fixed); `furnace_door` (hinges); `molten_glow` (scale/flicker); `mold_tray` (slides out); `bellows` (pumps) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky smelter furnace, stone and copper body, arched open mouth with glowing molten shapes, chimney, ingot mold tray, side bellows, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, furnace_door, molten_glow, mold_tray, bellows, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 87. Mining_IngotStackCrate
- Game: Mining | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 5x3.5x4
- Adopt as: `Mining_IngotStackCrate`
- **REFERENCE IMAGE FIRST:** chunky crate stacked with glossy gold copper and teal metal ingots, one loose ingot in front, blank side panel no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Crate of stacked ingots gold/copper/teal-metal, one ingot separate, blank stencil panel
- Animation parts wanted: `crate` (fixed open top); `ingots` (fixed stack); `loose_ingot` (lifts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky crate stacked with glossy gold copper and teal metal ingots, one loose ingot in front, blank side panel no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate, ingots, loose_ingot, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 88. Mining_HeadlampHelmet
- Game: Mining | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 2.5x2.5x2.5
- Adopt as: `Mining_HeadlampHelmet`
- **REFERENCE IMAGE FIRST:** chunky miner helmet, amber shell, front headlamp with solid glossy glowing lens, chin strap, small crystal emblem shape no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Miner helmet with headlamp lens solid glossy, strap, brim, crystal sticker shape no text
- Animation parts wanted: `helmet` (fixed); `lamp_lens` (solid glossy emissive); `strap` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky miner helmet, amber shell, front headlamp with solid glossy glowing lens, chin strap, small crystal emblem shape no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): helmet, lamp_lens, strap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 89. Mining_RockWallPanel
- Game: Mining | Kind: Texture panel | Priority: P2 | Status: NEW | Target size (studs L×H×W): 12x9x0.8
- Adopt as: `Mining_RockWallPanel`
- **REFERENCE IMAGE FIRST:** chunky mine rock wall section, dark slate rock, glowing teal crystal veins, cracks, one mined hollow pocket, timber support edge — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Rock wall with embedded crystal veins, crack lines, one mined-out hollow pocket, support timber edge
- Animation parts wanted: `wall` (fixed); `crystal_veins` (glow swap); `hollow_pocket` (dark recess); `timber` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine rock wall section, dark slate rock, glowing teal crystal veins, cracks, one mined hollow pocket, timber support edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, crystal_veins, hollow_pocket, timber, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Fishing — 10 additions

### 90. Hero_FishingBoat_v3
- Game: Fishing | Kind: Decorative vehicle (parked) | Priority: P0 | Status: CORRECTED | Target size (studs L×H×W): 18x8x7
- Adopt as: `Hero_FishingBoat_v3`
- **REFERENCE IMAGE FIRST:** moored chunky fishing boat at rest, sea green hull, open deck with benches and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast, round portholes, coiled rope as one solid torus, coral trim — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: DECORATIVE MOORED boat at pier, never driven/sailed in play: open walkable deck, cabin with solid glossy glass windows (not holes), closed cabin door, mast thick no thin rigging, portholes, fish crates
- Animation parts wanted: `hull` (fixed moored, gentle bob visual); `cabin` (fixed); `rudder` (static); `propeller` (static); `mast_sail` (sways slight) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh moored chunky fishing boat at rest, sea green hull, open deck with benches and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast, round portholes, coiled rope as one solid torus, coral trim, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 5 separate named parts (Roblox 8-part cap): hull, cabin, rudder, propeller, mast_sail, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 91. Fishing_RodTool
- Game: Fishing | Kind: Held tool | Priority: P0 | Status: NEW | Target size (studs L×H×W): 1x6x1
- Adopt as: `Fishing_RodTool`
- **REFERENCE IMAGE FIRST:** chunky fishing rod, teal tapered pole, coral reel with crank handle, chunky line guide rings, red white bobber near tip, no thin tangled line, no hand — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Fishing rod: tapered pole, reel with handle, line guides as chunky rings, bobber and hook shape at tip (no thin line tangle)
- Animation parts wanted: `rod` (fixed grip); `reel` (rotates, handle cranks); `bobber` (hangs at tip sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fishing rod, teal tapered pole, coral reel with crank handle, chunky line guide rings, red white bobber near tip, no thin tangled line, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rod, reel, bobber, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 92. Fishing_CatchCrateSet
- Game: Fishing | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 6x3.5x4
- Adopt as: `Fishing_CatchCrateSet`
- **REFERENCE IMAGE FIRST:** chunky open fish crates on ice chunks, glossy silver teal and coral fish shapes, one tail-up, wooden slat crates — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open crates with fish shapes on ice, one fish tail-up, scale texture, ice chunks
- Animation parts wanted: `crates` (fixed open top); `fish_set` (code swap by catch); `ice` (fixed chunks) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open fish crates on ice chunks, glossy silver teal and coral fish shapes, one tail-up, wooden slat crates, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crates, fish_set, ice, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 93. Fishing_PierSegment
- Game: Fishing | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 14x3x6
- Adopt as: `Fishing_PierSegment`
- **REFERENCE IMAGE FIRST:** chunky wooden pier segment, plank deck, thick posts, chunky railing, mooring cleats, lantern post, black tire fenders hanging on side — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Pier deck segment: planks, posts into water, railing chunky, cleats, lantern post, tire fenders hanging
- Animation parts wanted: `deck` (fixed); `posts` (fixed); `railing` (chunky fixed); `lantern` (sways); `fenders` (hang sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wooden pier segment, plank deck, thick posts, chunky railing, mooring cleats, lantern post, black tire fenders hanging on side, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): deck, posts, railing, lantern, fenders, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 94. Fishing_TackleBoxOpen
- Game: Fishing | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 4x2.5x3
- Adopt as: `Fishing_TackleBoxOpen`
- **REFERENCE IMAGE FIRST:** chunky open tackle box, tiered trays with colorful lures bobbers and hook shapes, coral box, handle, lid open — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open tackle box: tiered trays with lures bobbers hooks shapes, lid hinges, handle
- Animation parts wanted: `box_base` (fixed); `lid` (hinges open); `trays` (fan out); `lures` (fixed shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open tackle box, tiered trays with colorful lures bobbers and hook shapes, coral box, handle, lid open, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): box_base, lid, trays, lures, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 95. Fishing_NetAndBuoySet
- Game: Fishing | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `Fishing_NetAndBuoySet`
- **REFERENCE IMAGE FIRST:** chunky fishing net draped on wooden frame, thick mesh texture, red white buoys, coiled rope torus, small anchor leaning — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Fishing net draped on frame with chunky mesh texture, buoys row, coiled rope torus, anchor leaning
- Animation parts wanted: `net_frame` (fixed); `net_drape` (sways); `buoys` (fixed row); `anchor` (leans) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fishing net draped on wooden frame, thick mesh texture, red white buoys, coiled rope torus, small anchor leaning, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): net_frame, net_drape, buoys, anchor, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 96. Fishing_FishDisplayTank
- Game: Fishing | Kind: Station | Priority: P2 | Status: NEW | Target size (studs L×H×W): 8x6x4
- Adopt as: `Fishing_FishDisplayTank`
- **REFERENCE IMAGE FIRST:** chunky fish display tank on stand, solid glossy translucent blue glass front panel not a hole, fish shapes inside blue water, gravel and green plants — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Display tank: solid glossy translucent glass front (not hole), water volume, fish shapes inside, gravel and plant shapes, stand
- Animation parts wanted: `tank_frame` (fixed); `glass_front` (solid glossy translucent panel); `fish_inside` (code swim shapes); `plants` (sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fish display tank on stand, solid glossy translucent blue glass front panel not a hole, fish shapes inside blue water, gravel and green plants, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tank_frame, glass_front, fish_inside, plants, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 97. Fishing_CrabTrapStack
- Game: Fishing | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x5x5
- Adopt as: `Fishing_CrabTrapStack`
- **REFERENCE IMAGE FIRST:** stack of chunky crab traps, cage frames with mesh texture, buoy and rope coil, one coral crab inside top trap — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Stacked crab traps cage frames, buoy attached, rope coil, one crab shape inside top trap
- Animation parts wanted: `trap_stack` (fixed); `top_trap_door` (hinges); `crab` (inside, claw wave); `buoy` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky crab traps, cage frames with mesh texture, buoy and rope coil, one coral crab inside top trap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): trap_stack, top_trap_door, crab, buoy, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 98. Fishing_LighthouseMini
- Game: Fishing | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 7x16x7
- Adopt as: `Fishing_LighthouseMini`
- **REFERENCE IMAGE FIRST:** chunky mini lighthouse, coral and cream stripes, lamp room with solid glossy glowing glass, chunky gallery rail, closed door, rock base — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Mini lighthouse: striped tower, lamp room solid glossy glass, gallery rail chunky, door closed, rocks base
- Animation parts wanted: `tower` (fixed); `lamp_glass` (solid glossy emissive); `light_beam` (rotates visual cone); `door` (swings) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mini lighthouse, coral and cream stripes, lamp room with solid glossy glowing glass, chunky gallery rail, closed door, rock base, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tower, lamp_glass, light_beam, door, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 99. Fishing_WaterPanel
- Game: Fishing | Kind: Texture panel | Priority: P2 | Status: NEW | Target size (studs L×H×W): 12x0.4x12
- Adopt as: `Fishing_WaterPanel`
- **REFERENCE IMAGE FIRST:** flat water surface panel from above, teal waves with white foam edge, lily pads, dark fish shadows under surface, ripple rings — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Water surface panel: wave texture, foam edge strip, lily pads, fish shadow shapes under surface, bobber ripple rings
- Animation parts wanted: `panel` (fixed flat); `ripple_rings` (scale/fade inlay); `lily_pads` (fixed); `fish_shadows` (swap) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat water surface panel from above, teal waves with white foam edge, lily pads, dark fish shadows under surface, ripple rings, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, ripple_rings, lily_pads, fish_shadows, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## Soap — 9 additions

### 100. Soap_MixingVat
- Game: Soap | Kind: Station | Priority: P0 | Status: NEW | Target size (studs L×H×W): 7x7x7
- Adopt as: `Soap_MixingVat`
- **REFERENCE IMAGE FIRST:** chunky soap mixing vat, bubble pink tank, open top with glossy aqua liquid and foam bubbles, stirring paddle arm, pour spout, thermometer dial — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Open vat cavity with glossy soap liquid surface, stirring paddle arm, pour spout, thermometer dial, bubble mounds on rim
- Animation parts wanted: `vat` (fixed open cavity); `liquid_surface` (glossy color swap); `paddle_arm` (rotates in vat); `spout` (tilts pour); `dial` (needle sweeps) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap mixing vat, bubble pink tank, open top with glossy aqua liquid and foam bubbles, stirring paddle arm, pour spout, thermometer dial, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): vat, liquid_surface, paddle_arm, spout, dial, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 101. Soap_MoldTraySet
- Game: Soap | Kind: Prop | Priority: P1 | Status: NEW | Target size (studs L×H×W): 5x2x4
- Adopt as: `Soap_MoldTraySet`
- **REFERENCE IMAGE FIRST:** chunky silicone soap mold trays, grid cavities some filled glossy pastel soap, one finished bar popped out beside, aqua and pink trays — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Silicone mold trays with soap bar cavities, some filled glossy pastel, one bar popped out beside
- Animation parts wanted: `trays` (fixed stack); `filled_bars` (color swap); `popped_bar` (lifts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky silicone soap mold trays, grid cavities some filled glossy pastel soap, one finished bar popped out beside, aqua and pink trays, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): trays, filled_bars, popped_bar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 102. Soap_CuringRack
- Game: Soap | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 9x9x4
- Adopt as: `Soap_CuringRack`
- **REFERENCE IMAGE FIRST:** chunky soap curing rack, wooden shelves rows of pastel soap bars, small fan on top, blank tag shapes no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Curing rack shelves rows of soap bars, fan on top, blank batch tags shapes
- Animation parts wanted: `rack` (fixed); `shelves` (fixed rows); `soap_rows` (color swap); `fan` (rotates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap curing rack, wooden shelves rows of pastel soap bars, small fan on top, blank tag shapes no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): rack, shelves, soap_rows, fan, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 103. Soap_CuttingStation
- Game: Soap | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 7x5x4
- Adopt as: `Soap_CuttingStation`
- **REFERENCE IMAGE FIRST:** chunky soap cutting station, pastel soap loaf on bed, wire cutter frame raised, sliced bars fanned, crinkle cutter, lemon and aqua — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Soap loaf on cutting bed, wire cutter frame lowers, sliced bars fanned, crinkle cutter beside
- Animation parts wanted: `bed` (fixed); `loaf` (fixed, slice swap); `cutter_frame` (lowers on hinges); `slices` (fan out) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap cutting station, pastel soap loaf on bed, wire cutter frame raised, sliced bars fanned, crinkle cutter, lemon and aqua, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bed, loaf, cutter_frame, slices, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 104. Soap_PackagingBench
- Game: Soap | Kind: Station | Priority: P1 | Status: NEW | Target size (studs L×H×W): 9x5x4
- Adopt as: `Soap_PackagingBench`
- **REFERENCE IMAGE FIRST:** chunky soap packaging bench, open pastel boxes, soap bars, ribbon spools, stamp pad, stack of wrapped bars with blank labels no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Packaging bench: open boxes, soap bars, ribbon spools, stamp pad, finished wrapped bars stack blank labels
- Animation parts wanted: `bench` (fixed); `open_boxes` (flaps hinge); `ribbon_spools` (rotate); `wrapped_stack` (fixed blank labels) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap packaging bench, open pastel boxes, soap bars, ribbon spools, stamp pad, stack of wrapped bars with blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bench, open_boxes, ribbon_spools, wrapped_stack, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 105. Soap_BubbleDomeDisplay
- Game: Soap | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x6x6
- Adopt as: `Soap_BubbleDomeDisplay`
- **REFERENCE IMAGE FIRST:** chunky display pedestal with solid glossy translucent bubble dome cover over pyramid of pastel soap bars, floating bubble shapes, pink and aqua — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Display dome solid glossy translucent (not hole) over soap pyramid, pedestal, bubble shapes around
- Animation parts wanted: `pedestal` (fixed); `dome` (solid glossy translucent cover lifts); `soap_pyramid` (fixed); `bubbles` (float shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky display pedestal with solid glossy translucent bubble dome cover over pyramid of pastel soap bars, floating bubble shapes, pink and aqua, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): pedestal, dome, soap_pyramid, bubbles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 106. Soap_IngredientShelf
- Game: Soap | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 9x8x3
- Adopt as: `Soap_IngredientShelf`
- **REFERENCE IMAGE FIRST:** chunky ingredient shelf, glass jars with golden pink and aqua oils, dried flower bundles, honey jar with dipper, blank labels no text — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Shelf jars with colored oils, dried flower bundles, honey dipper jar, blank labels
- Animation parts wanted: `shelf` (fixed); `jars` (fixed row glossy contents); `flower_bundles` (hang sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky ingredient shelf, glass jars with golden pink and aqua oils, dried flower bundles, honey jar with dipper, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): shelf, jars, flower_bundles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 107. Soap_DeliveryCart
- Game: Soap | Kind: Prop | Priority: P2 | Status: NEW | Target size (studs L×H×W): 6x5x4
- Adopt as: `Soap_DeliveryCart`
- **REFERENCE IMAGE FIRST:** parked chunky hand cart stacked with pastel soap crates, coral frame, two wheels, handle, securing strap — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Hand cart stacked soap crates, handle, two wheels, strap; parked decorative cart
- Animation parts wanted: `cart` (fixed parked); `crates` (stack swap); `wheels` (static); `strap` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky hand cart stacked with pastel soap crates, coral frame, two wheels, handle, securing strap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, crates, wheels, strap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

### 108. Soap_ShopCounterDisplay
- Game: Soap | Kind: Station | Priority: P2 | Status: NEW | Target size (studs L×H×W): 10x5x4
- Adopt as: `Soap_ShopCounterDisplay`
- **REFERENCE IMAGE FIRST:** chunky soap shop counter, solid glossy translucent display front with pastel soap rows inside, register with blank glossy screen, blank sign panel no text, pink aqua lemon — single object, 3/4 view, plain light background, no people/text/logo. Show/attach before generating.
- Functional acceptance: Shop counter glass display solid glossy front, soap rows inside, register blank glossy screen, blank sign panel
- Animation parts wanted: `counter` (fixed); `glass_front` (solid glossy translucent); `soap_rows` (inside swap); `register_screen` (tilts blank glossy); `sign_panel` (blank) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap shop counter, solid glossy translucent display front with pastel soap rows inside, register with blank glossy screen, blank sign panel no text, pink aqua lemon, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): counter, glass_front, soap_rows, register_screen, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

Total additions: 108 (100 new + 8 corrected vehicles). Full inventory: 121 specs across 11 games in model-inventory-110.md.
