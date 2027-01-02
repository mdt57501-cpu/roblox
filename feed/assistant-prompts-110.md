# Assistant generation prompts — merged 121 inventory (plugin generation is blank)

Jan 1, 2027 evidence: plugin TEST GENERATE returns MeshId EMPTY blank placeholders repeatedly; Assistant `/generate_mesh` made a textured model fine. Use this route until plugin generation recovers.

Queue order = priority: all 33 P0 first, then 42 P1, then 46 P2 (11 per game, 121 total). Target size is LxHxW studs = queue size [X length, Y height, Z width], height in the middle. Vehicles are decorative parked only: solid glossy glass panes filling every window, never open holes, no interior; open hopper/cavities stay open where the job needs them.

## Workflow (per model)

1. Reference image first: make/show the reference picture (existing file where listed, otherwise generate one from the reference prompt: single object, 3/4 view, plain light background, whole object in frame, no people/text/logos), attach/show it to Studio Assistant, then paste the `/generate_mesh ...` prompt. Text-only gets functional details wrong (van glass, truck hopper).
2. When it lands, click the generated model in Explorer/Workspace to select it (exactly one).
3. Plugin panel: type the exact **Adopt as** name in the adopt box (or leave blank only if it is the next pending item).
4. Click **ADOPT SELECTED MODEL**. It clones to ServerStorage/MuseModels + Workspace/MuseGenerated preview, harvests texture to ReplicatedStorage/MuseTextures, scale-normalizes to queue stud size, marks done ONLY if TEXTURED verdict passes. Blank/partial quarantines, original untouched, stays pending.
5. Accept only if the functional acceptance line is visibly true (cavity/glass/exit point). **Ctrl+S**, Publish to Roblox for online backup. Skip items already TEXTURED in MuseModels (TEXTURE CHECK shows verdicts).

Queue version: v2027-01-01.inventory121-p0first - 149 items in queue (priority) order.

## 1. Hero_PressureWasherGun_v3
- Game: PressureWash | Priority: P0 | Category: Held tool | Status: EXISTING | Target size (studs LxHxW): 3x1.2x2
- Adopt as: `Hero_PressureWasherGun_v3`
- Reference prompt: chunky pressure washer spray gun, teal body, orange trigger and nozzle tip, black grip, long silver lance wand, brass nozzle, short clean rear hose connector. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Grip in hand, trigger squeezes, lance forward, nozzle tip is exact water-exit point, short hose connector at rear, no tangled hose
- Animation parts wanted (4/8): `body` (fixed grip frame); `trigger` (top hinge squeeze); `lance` (slides/twists in body); `nozzle` (twist at lance tip) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pressure washer spray gun, teal body, orange trigger and nozzle tip, black grip, long silver lance wand, brass nozzle, short clean rear hose connector, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, trigger, lance, nozzle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 2. PW_SurfaceCleanerDisc
- Game: PressureWash | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 3.5x1x3.5
- Adopt as: `PW_SurfaceCleanerDisc`
- Reference prompt: chunky round pressure-washer surface cleaner disc, teal domed deck, orange skirt rim, silver spinner bar visible under edge, top handle socket. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Flat round deck hovers over driveway, twin spinning jets implied under skirt, handle socket on top, dirty-water splash guard rim
- Animation parts wanted (3/8): `deck` (fixed); `spinner_bar` (rotates under deck around center axle); `handle_socket` (tilts on side pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky round pressure-washer surface cleaner disc, teal domed deck, orange skirt rim, silver spinner bar visible under edge, top handle socket, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): deck, spinner_bar, handle_socket, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 3. PW_WasherCartUnit
- Game: PressureWash | Priority: P0 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `PW_WasherCartUnit`
- Reference prompt: chunky mobile pressure washer cart on two big wheels, teal frame, orange engine block, big open hose reel drum with neatly wound thick hose as solid rings, white detergent tank, round gauge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Parked washer machine: open hose reel drum, pull-start engine block, detergent tank with cap, pressure gauge, wand holster clips on side
- Animation parts wanted (5/8): `body` (fixed); `hose_reel` (rotates on side axle); `detergent_cap` (twists off); `wand_holster` (fixed clips); `gauge_needle` (sweeps on gauge face) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mobile pressure washer cart on two big wheels, teal frame, orange engine block, big open hose reel drum with neatly wound thick hose as solid rings, white detergent tank, round gauge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, hose_reel, detergent_cap, wand_holster, gauge_needle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 4. Hero_PaintingVan_v5
- Game: Painting | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 16x8x7
- Adopt as: `Hero_PaintingVan_v5`
- **REFERENCE IMAGE FIRST:** `refs/03-painting-van-ref.png` (feed/refs/) - show/attach it to Assistant before generating.
- Reference prompt: parked chunky house painting crew van, rear three-quarter view, teal and coral body, cream roof, rainbow paint swatch stripes, solid glossy translucent blue glass panes with sky reflection filling every window, absolutely not open holes, closed sliding door and rear double doors with handles, roof ladder with visible rungs on two parallel rails, four wheels in open arches. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: solid glossy glass in every window (not holes, no interior needed), closed sliding/rear doors with seams+handles, roof ladder on two rails+four feet (not a slab), rainbow swatch stripes, wheels straight parked
- Animation parts wanted (8/8): `body` (fixed parked); `wheel_fl` (static, axle pivot kept); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `sliding_door` (slides along side rail for visual open); `rear_doors` (swing on outer hinges); `ladder` (lifts off roof rails) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky house painting crew van, rear three-quarter view, teal and coral body, cream roof, rainbow paint swatch stripes, solid glossy translucent blue glass panes with sky reflection filling every window, absolutely not open holes, closed sliding door and rear double doors with handles, roof ladder with visible rungs on two parallel rails, four wheels in open arches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, sliding_door, rear_doors, ladder, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 5. Hero_PaintMixingStation_v3
- Game: Painting | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 8x5x6
- Adopt as: `Hero_PaintMixingStation_v3`
- Reference prompt: chunky paint mixing station, coral cabinet, open paint can with glossy teal paint surface, mixer paddle above it, rainbow swatch rack, drip tray. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open paint can cavity under mixer paddle, color swatch rack, shelf door, drip tray
- Animation parts wanted (4/8): `body` (fixed); `mixer_paddle` (rotates/lowers into can); `paint_can_lid` (hinges open); `shelf_door` (swings) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky paint mixing station, coral cabinet, open paint can with glossy teal paint surface, mixer paddle above it, rainbow swatch rack, drip tray, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, mixer_paddle, paint_can_lid, shelf_door, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 6. Paint_SprayerRig
- Game: Painting | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 4x4x3
- Adopt as: `Paint_SprayerRig`
- Reference prompt: chunky paint sprayer rig on wheels, plum and coral body, open hopper with glossy paint, holstered spray gun with fan tip, big pressure knob, one thick clean hose curve. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Airless sprayer: paint hopper with open top, spray gun in holster with fan tip, pressure knob, thick short hose as one clean curve
- Animation parts wanted (4/8): `body` (fixed); `hopper_lid` (hinges); `spray_gun` (lifts from holster); `pressure_knob` (rotates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky paint sprayer rig on wheels, plum and coral body, open hopper with glossy paint, holstered spray gun with fan tip, big pressure knob, one thick clean hose curve, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, hopper_lid, spray_gun, pressure_knob, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 7. Hero_PizzaOven_v3
- Game: Pizza | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 9x7.5x8
- Adopt as: `Hero_PizzaOven_v3`
- **REFERENCE IMAGE FIRST:** `refs/02-pizza-oven-ref.png` (feed/refs/) - show/attach it to Assistant before generating.
- Reference prompt: chunky domed brick pizza oven, tomato and golden cream brick, basil green trim, deep open arched mouth with fire and logs, stone hearth shelf, chimney. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Deep open arched mouth cavity, fire/logs inside, hearth shelf level with mouth for peel slide-in, chimney vent
- Animation parts wanted (3/8): `body` (fixed); `oven_door` (bottom hinge); `chimney_cap` (lifts/tilts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky domed brick pizza oven, tomato and golden cream brick, basil green trim, deep open arched mouth with fire and logs, stone hearth shelf, chimney, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): body, oven_door, chimney_cap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 8. Hero_PizzaScooter_v4
- Game: Pizza | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 7x5x3.5
- Adopt as: `Hero_PizzaScooter_v4`
- Reference prompt: parked chunky pizza delivery scooter on kickstand, tomato red and cream body, big rear delivery box with closed lid and basil stripe, solid glossy round headlight lens, mirrors, two wheels, no rider. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED ONLY on kickstand, never driven: solid glossy headlight lens, closed delivery box with lid seam, mirrors, wheels straight
- Animation parts wanted (5/8): `body` (fixed parked on kickstand); `wheel_front` (static); `wheel_rear` (static); `handlebars` (slight visual turn); `delivery_box_lid` (hinges open) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky pizza delivery scooter on kickstand, tomato red and cream body, big rear delivery box with closed lid and basil stripe, solid glossy round headlight lens, mirrors, two wheels, no rider, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 5 separate named parts (Roblox 8-part cap): body, wheel_front, wheel_rear, handlebars, delivery_box_lid, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 9. Pizza_PeelAndDoughStation
- Game: Pizza | Priority: P0 | Category: Station | Status: NEW | Target size (studs LxHxW): 8x4.5x4
- Adopt as: `Pizza_PeelAndDoughStation`
- Reference prompt: chunky pizza prep table, flour-dusted top, tray of pale dough balls, long wooden pizza peel resting flat, open flour sack, basil green legs. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Flour-dusted prep table, dough balls in open tray, long pizza peel resting blade-flat, flour sack open top
- Animation parts wanted (4/8): `table` (fixed); `dough_tray` (slides out); `peel` (lifts/tilts from rest); `flour_sack` (fixed open top) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pizza prep table, flour-dusted top, tray of pale dough balls, long wooden pizza peel resting flat, open flour sack, basil green legs, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): table, dough_tray, peel, flour_sack, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 10. Hero_TrashTruck_v5
- Game: Trash | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 24x9x7.5
- Adopt as: `Hero_TrashTruck_v5`
- **REFERENCE IMAGE FIRST:** `refs/04-trash-compactor-truck-ref.png` (feed/refs/) - show/attach it to Assistant before generating.
- Reference prompt: parked long chunky garbage compactor truck rear three-quarter view, rear face is a huge open hollow hopper cavity with ribbed blue compactor plate inside, angled loading sill, thick lime hydraulic cylinders, red tail lights, hi-vis lime cobalt coral body, solid glossy blue glass cab windows not holes, closed cab doors, four wheels, absolutely not a flat closed back. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: rear is huge OPEN hopper cavity with ribbed compactor plate inside, loading sill, thick hydraulic cylinders, solid glossy glass cab windows (not holes), closed cab doors, wheels straight
- Animation parts wanted (8/8): `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `compactor_plate` (slides inside hopper cavity); `hopper_door` (swings above opening); `cab_doors` (swing visual only) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked long chunky garbage compactor truck rear three-quarter view, rear face is a huge open hollow hopper cavity with ribbed blue compactor plate inside, angled loading sill, thick lime hydraulic cylinders, red tail lights, hi-vis lime cobalt coral body, solid glossy blue glass cab windows not holes, closed cab doors, four wheels, absolutely not a flat closed back, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, compactor_plate, hopper_door, cab_doors, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 11. Hero_SortingCompactor_v3
- Game: Trash | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 9x6x7
- Adopt as: `Hero_SortingCompactor_v3`
- Reference prompt: chunky sorting compactor machine, cobalt and lime body, open hopper mouth, ribbed compactor plate, discharge chute, colored bin slots. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open hopper mouth, compactor plate slides, discharge chute gate, sorted bin slots
- Animation parts wanted (4/8): `body` (fixed); `compactor_plate` (slides); `hopper_door` (hinges); `chute_gate` (slides) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky sorting compactor machine, cobalt and lime body, open hopper mouth, ribbed compactor plate, discharge chute, colored bin slots, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, compactor_plate, hopper_door, chute_gate, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 12. Trash_WheelieBinSet
- Game: Trash | Priority: P0 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `Trash_WheelieBinSet`
- Reference prompt: three chunky wheelie bins in lime cobalt and coral, lids ajar showing dark open cavities, wheels, handle bars, ribbed sides. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Three wheelie bins different colors, lids ajar at different angles, open cavities, wheels and handle bars
- Animation parts wanted (6/8): `bin_l` (fixed); `lid_l` (hinges); `bin_m` (fixed); `lid_m` (hinges); `bin_r` (fixed); `lid_r` (hinges) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh three chunky wheelie bins in lime cobalt and coral, lids ajar showing dark open cavities, wheels, handle bars, ribbed sides, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 6 separate named parts (Roblox 8-part cap): bin_l, lid_l, bin_m, lid_m, bin_r, lid_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 13. Hero_SawmillBench_v3
- Game: Logging | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 12x6x6
- Adopt as: `Hero_SawmillBench_v3`
- Reference prompt: chunky sawmill bench, log roller bed, large circular saw blade in red guard slot, clamp arm, sawdust chute, forest green and amber. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Log bed rollers into circular saw blade exposed through guard slot, clamp arm, sawdust chute
- Animation parts wanted (4/8): `body` (fixed); `saw_blade` (rotates on center axle); `roller_bed` (rollers rotate); `clamp_arm` (swings down) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky sawmill bench, log roller bed, large circular saw blade in red guard slot, clamp arm, sawdust chute, forest green and amber, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, saw_blade, roller_bed, clamp_arm, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 14. Hero_LogLoaderCrane_v5
- Game: Logging | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 14x12x7
- Adopt as: `Hero_LogLoaderCrane_v5`
- Reference prompt: parked chunky log loader crane vehicle, forest green and amber, solid glossy blue glass cab windows not holes, closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: solid glossy glass cab (not holes), closed cab door, grapple claw open/closed visual, outrigger feet down, wheels straight
- Animation parts wanted (8/8): `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `crane_boom` (pivots at base); `crane_stick` (pivots at boom tip); `grapple` (claw opens/closes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky log loader crane vehicle, forest green and amber, solid glossy blue glass cab windows not holes, closed cab door, articulated boom and stick ending in open grapple claw, outrigger feet down, four wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, crane_boom, crane_stick, grapple, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 15. Logging_ChainsawTool
- Game: Logging | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 3.5x1.5x1.2
- Adopt as: `Logging_ChainsawTool`
- Reference prompt: chunky chainsaw, flannel red body, silver guide bar with chain teeth, black wrap handle, rear trigger handle, fuel cap, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Chainsaw: guide bar with chain teeth in texture, rear handle+trigger, front wrap handle, fuel cap, pull starter
- Animation parts wanted (5/8): `body` (fixed); `trigger` (squeezes); `guide_bar` (fixed); `chain` (texture scroll state); `starter_cord` (pulls) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky chainsaw, flannel red body, silver guide bar with chain teeth, black wrap handle, rear trigger handle, fuel cap, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, trigger, guide_bar, chain, starter_cord, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 16. Hero_SnowplowTruck_v5
- Game: Snow | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 17x8.5x8
- Adopt as: `Hero_SnowplowTruck_v5`
- Reference prompt: parked chunky snowplow truck rear three-quarter view, cherry red cab with solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacons, four wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED ONLY, never driven: front plow blade on arms angled, open rear salt bed with salt pile+spinner, solid glossy glass cab (not holes), roof beacons, wheels straight
- Animation parts wanted (8/8): `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `plow_blade` (angles/lifts on arms); `salt_spreader` (spinner rotates); `cab_doors` (swing visual) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky snowplow truck rear three-quarter view, cherry red cab with solid glossy blue glass windows not holes, ice blue body, huge curved violet plow blade on front arms, open rear salt bed with white salt pile and spinner disc, roof beacons, four wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, plow_blade, salt_spreader, cab_doors, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 17. Hero_SaltSpreader_v3
- Game: Snow | Priority: P0 | Category: Prop | Status: EXISTING | Target size (studs LxHxW): 9x5x5
- Adopt as: `Hero_SaltSpreader_v3`
- Reference prompt: parked decorative only, chunky salt spreader trailer parked on support leg, ice blue hopper with white salt pile, rear spinner disc, tow hitch, two wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Hopper with open top salt pile, spinner disc at rear, tow hitch, support leg, lid; DECORATIVE PARKED ONLY, never towed in play, wheels straight/static
- Animation parts wanted (5/8): `body` (fixed); `wheel_l` (static); `wheel_r` (static); `spinner_disc` (rotates); `hopper_lid` (hinges) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky salt spreader trailer parked on support leg, ice blue hopper with white salt pile, rear spinner disc, tow hitch, two wheels, parked decorative only, never towed in play, wheels straight and static, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, wheel_l, wheel_r, spinner_disc, hopper_lid, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 18. Snow_ShovelTool
- Game: Snow | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 1.5x5x2
- Adopt as: `Snow_ShovelTool`
- Reference prompt: chunky snow shovel, cherry red wide scoop blade holding white snow load, silver shaft, D-handle grip, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Snow shovel: wide scoop blade with snow load, D-handle grip, shaft, wear strip on blade edge
- Animation parts wanted (4/8): `blade` (fixed scoop); `snow_load` (code hide after throw); `shaft` (fixed); `d_handle` (grip) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky snow shovel, cherry red wide scoop blade holding white snow load, silver shaft, D-handle grip, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): blade, snow_load, shaft, d_handle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 19. Hero_LeafVacuumTrailer_v3
- Game: Leaf | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 11x7x6
- Adopt as: `Hero_LeafVacuumTrailer_v3`
- Reference prompt: parked chunky leaf vacuum trailer on support leg, tangerine hopper box, leaf green frame, rear dump door, one thick curved intake tube with open round mouth, engine block, tow hitch resting on ground, two wheels, plum accents. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED trailer on support leg, never towed in play: tangerine hopper, rear dump door, thick intake tube with open round mouth, engine block, tow hitch resting
- Animation parts wanted (6/8): `body` (fixed parked); `wheel_l` (static); `wheel_r` (static); `intake_hose` (swings at mount, open mouth); `dump_door` (hinges up); `support_leg` (fixed down) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky leaf vacuum trailer on support leg, tangerine hopper box, leaf green frame, rear dump door, one thick curved intake tube with open round mouth, engine block, tow hitch resting on ground, two wheels, plum accents, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 6 separate named parts (Roblox 8-part cap): body, wheel_l, wheel_r, intake_hose, dump_door, support_leg, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 20. Hero_BackpackBlower_v3
- Game: Leaf | Priority: P0 | Category: Held tool | Status: EXISTING | Target size (studs LxHxW): 3x3.5x2.5
- Adopt as: `Hero_BackpackBlower_v3`
- Reference prompt: chunky backpack leaf blower, tangerine body with straps, long leaf green blower tube with flared nozzle, throttle handle, round intake grill. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Backpack unit with straps, blower tube nozzle where air exits, throttle trigger on handle, intake grill
- Animation parts wanted (4/8): `body` (fixed straps); `blower_nozzle` (aims); `throttle_trigger` (squeezes); `intake_grill` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky backpack leaf blower, tangerine body with straps, long leaf green blower tube with flared nozzle, throttle handle, round intake grill, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, blower_nozzle, throttle_trigger, intake_grill, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 21. Leaf_RakeTool
- Game: Leaf | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 3x5.5x1
- Adopt as: `Leaf_RakeTool`
- Reference prompt: chunky leaf rake, wide fan head with thick tines holding orange leaves, long wooden handle, green grip, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Leaf rake: wide fan head with chunky tines, leaves caught in tines, long handle grip
- Animation parts wanted (4/8): `head` (fixed fan); `tines` (chunky fixed); `caught_leaves` (code hide); `handle` (grip) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky leaf rake, wide fan head with thick tines holding orange leaves, long wooden handle, green grip, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): head, tines, caught_leaves, handle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 22. Hero_SportsCoupe_v5
- Game: Car | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 15x4.5x7
- Adopt as: `Hero_SportsCoupe_v5`
- Reference prompt: parked chunky sports coupe rear three-quarter view, electric blue with magenta accents, glossy paint, solid glossy translucent blue glass panes filling every window not open holes, closed doors with handles, rear spoiler on two posts, tail lights, exhaust pipes, four wheels in open arches. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE PARKED showroom/finished car, never driven: solid glossy glass all windows (not holes, no interior), closed doors/hood with seams+handles, spoiler, exhausts, wheels straight; job cars stay part-built panels if stages need panels
- Animation parts wanted (8/8): `body` (fixed parked); `wheel_fl` (static); `wheel_fr` (static); `wheel_rl` (static); `wheel_rr` (static); `door_l` (swing visual); `door_r` (swing visual); `hood` (lifts visual) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky sports coupe rear three-quarter view, electric blue with magenta accents, glossy paint, solid glossy translucent blue glass panes filling every window not open holes, closed doors with handles, rear spoiler on two posts, tail lights, exhaust pipes, four wheels in open arches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 8 separate named parts (Roblox 8-part cap): body, wheel_fl, wheel_fr, wheel_rl, wheel_rr, door_l, door_r, hood, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 23. Hero_PolisherStation_v3
- Game: Car | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 6x5x4
- Adopt as: `Hero_PolisherStation_v3`
- Reference prompt: chunky car detailing polisher station, coral cabinet, articulated arm with round white polishing pad, foam cannon in holster, product bottles. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Polisher arm with round pad, foam cannon holster, trigger, product bottles shelf
- Animation parts wanted (4/8): `body` (fixed); `polisher_arm` (pivots); `polishing_pad` (rotates on arm); `trigger` (squeezes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky car detailing polisher station, coral cabinet, articulated arm with round white polishing pad, foam cannon in holster, product bottles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, polisher_arm, polishing_pad, trigger, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 24. Car_FoamCannonWashArch
- Game: Car | Priority: P0 | Category: Station | Status: NEW | Target size (studs LxHxW): 12x11x4
- Adopt as: `Car_FoamCannonWashArch`
- Reference prompt: chunky car wash foam arch, teal and coral frame, row of nozzles, white foam curtain shapes hanging, two big cylindrical side brushes with foam. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Drive-through style foam arch (decorative, car parked under it): nozzle row on arch, foam curtain shapes, side brushes as chunky cylinders
- Animation parts wanted (5/8): `arch` (fixed); `nozzle_row` (fixed); `foam_curtain` (scale/fade shapes); `brush_l` (rotates); `brush_r` (rotates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky car wash foam arch, teal and coral frame, row of nozzles, white foam curtain shapes hanging, two big cylindrical side brushes with foam, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): arch, nozzle_row, foam_curtain, brush_l, brush_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 25. Hero_OreCart_v3
- Game: Mining | Priority: P0 | Category: Prop | Status: EXISTING | Target size (studs LxHxW): 6x4.5x4
- Adopt as: `Hero_OreCart_v3`
- Reference prompt: chunky mine ore cart, open bin overflowing glowing teal and amber crystals, riveted copper brown metal, four flanged wheels, dump lever, couplers. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open-top bin cavity with crystal load, flanged wheels for rails, dump lever, couplers
- Animation parts wanted (7/8): `frame` (fixed); `dump_bin` (tilts to dump); `wheel_fl` (rotates on rail); `wheel_fr` (rotates); `wheel_rl` (rotates); `wheel_rr` (rotates); `dump_lever` (pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine ore cart, open bin overflowing glowing teal and amber crystals, riveted copper brown metal, four flanged wheels, dump lever, couplers, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 7 separate named parts (Roblox 8-part cap): frame, dump_bin, wheel_fl, wheel_fr, wheel_rl, wheel_rr, dump_lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 26. Hero_OreCrusher_v3
- Game: Mining | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 10x9x7
- Adopt as: `Hero_OreCrusher_v3`
- Reference prompt: chunky ore crusher machine, copper and slate body, open hopper mouth, toothed crusher rollers, discharge chute, crystal pile below. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open hopper mouth, crusher rollers inside, discharge chute, sorted ore pile below
- Animation parts wanted (4/8): `body` (fixed); `crusher_rollers` (rotate); `hopper_gate` (slides); `discharge_chute` (angles) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky ore crusher machine, copper and slate body, open hopper mouth, toothed crusher rollers, discharge chute, crystal pile below, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, crusher_rollers, hopper_gate, discharge_chute, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 27. Mining_PickaxeTool
- Game: Mining | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 3.5x3x0.8
- Adopt as: `Mining_PickaxeTool`
- Reference prompt: chunky pickaxe, curved steel double-point head, wooden handle, copper collar, small teal crystal chip on one point, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Pickaxe: curved double-point head, wooden handle grip, metal collar, crystal chip on one point
- Animation parts wanted (3/8): `head` (fixed); `handle` (grip); `collar` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pickaxe, curved steel double-point head, wooden handle, copper collar, small teal crystal chip on one point, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): head, handle, collar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 28. Hero_FishingBoat_v3
- Game: Fishing | Priority: P0 | Category: Decorative vehicle (parked) | Status: CORRECTED | Target size (studs LxHxW): 18x8x7
- Adopt as: `Hero_FishingBoat_v3`
- Reference prompt: moored chunky fishing boat at rest, sea green hull, open deck with benches and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast, round portholes, coiled rope as one solid torus, coral trim. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: DECORATIVE MOORED boat at pier, never driven/sailed in play: open walkable deck, cabin with solid glossy glass windows (not holes), closed cabin door, mast thick no thin rigging, portholes, fish crates
- Animation parts wanted (5/8): `hull` (fixed moored, gentle bob visual); `cabin` (fixed); `rudder` (static); `propeller` (static); `mast_sail` (sways slight) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh moored chunky fishing boat at rest, sea green hull, open deck with benches and fish crates, sunny yellow cabin with solid glossy blue glass windows not holes and closed door, thick mast, round portholes, coiled rope as one solid torus, coral trim, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, Decorative parked only, never driven, wheels straight, closed doors, solid glossy glass not holes, no interior. built as exactly 5 separate named parts (Roblox 8-part cap): hull, cabin, rudder, propeller, mast_sail, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 29. Hero_BaitShack_v3
- Game: Fishing | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 12x10x9
- Adopt as: `Hero_BaitShack_v3`
- Reference prompt: chunky bait shack, sea green planks, sunny yellow trim, counter with shutter, door, blank sign board, bait tanks, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Shack with counter shutter, door, blank sign board, bait tanks visible at counter
- Animation parts wanted (4/8): `body` (fixed); `door` (swings); `counter_shutter` (rolls up); `sign_board` (blank inlay) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky bait shack, sea green planks, sunny yellow trim, counter with shutter, door, blank sign board, bait tanks, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, door, counter_shutter, sign_board, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 30. Fishing_RodTool
- Game: Fishing | Priority: P0 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 1x6x1
- Adopt as: `Fishing_RodTool`
- Reference prompt: chunky fishing rod, teal tapered pole, coral reel with crank handle, chunky line guide rings, red white bobber near tip, no thin tangled line, no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Fishing rod: tapered pole, reel with handle, line guides as chunky rings, bobber and hook shape at tip (no thin line tangle)
- Animation parts wanted (3/8): `rod` (fixed grip); `reel` (rotates, handle cranks); `bobber` (hangs at tip sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fishing rod, teal tapered pole, coral reel with crank handle, chunky line guide rings, red white bobber near tip, no thin tangled line, no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rod, reel, bobber, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 31. Hero_SoapPress_v3
- Game: SoapTycoon | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 6x5.5x4.5
- Adopt as: `Hero_SoapPress_v3`
- **REFERENCE IMAGE FIRST:** `refs/01-soap-press-ref.png` (feed/refs/) - show/attach it to Assistant before generating.
- Reference prompt: chunky hand-crank soap press, bubble pink aqua lemon metal, big spoked crank wheel, screw column, raised press plate over open mold tray with pastel soap bars, exit chute, lever, gauge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Crank wheel drives screw column, press plate over open mold tray cavity, soap bars, exit chute, lever, gauge
- Animation parts wanted (5/8): `body` (fixed); `crank_wheel` (rotates on axle); `press_plate` (vertical slide); `mold_tray` (slides); `lever` (base hinge) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky hand-crank soap press, bubble pink aqua lemon metal, big spoked crank wheel, screw column, raised press plate over open mold tray with pastel soap bars, exit chute, lever, gauge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, crank_wheel, press_plate, mold_tray, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 32. Hero_SoapStamper_v3
- Game: SoapTycoon | Priority: P0 | Category: Station | Status: EXISTING | Target size (studs LxHxW): 10x6x6
- Adopt as: `Hero_SoapStamper_v3`
- Reference prompt: chunky automated soap stamper line, aqua and lemon machine, conveyor belt with pastel soap bars, stamper head above belt, exit gate, bubble dome details. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Automated stamper: conveyor belt, stamper head drops, exit gate, soap bars on belt
- Animation parts wanted (4/8): `body` (fixed); `stamper_head` (vertical stamp); `conveyor_belt` (scrolls); `exit_gate` (slides) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky automated soap stamper line, aqua and lemon machine, conveyor belt with pastel soap bars, stamper head above belt, exit gate, bubble dome details, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, stamper_head, conveyor_belt, exit_gate, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 33. Soap_MixingVat
- Game: SoapTycoon | Priority: P0 | Category: Station | Status: NEW | Target size (studs LxHxW): 7x7x7
- Adopt as: `Soap_MixingVat`
- Reference prompt: chunky soap mixing vat, bubble pink tank, open top with glossy aqua liquid and foam bubbles, stirring paddle arm, pour spout, thermometer dial. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open vat cavity with glossy soap liquid surface, stirring paddle arm, pour spout, thermometer dial, bubble mounds on rim
- Animation parts wanted (5/8): `vat` (fixed open cavity); `liquid_surface` (glossy color swap); `paddle_arm` (rotates in vat); `spout` (tilts pour); `dial` (needle sweeps) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap mixing vat, bubble pink tank, open top with glossy aqua liquid and foam bubbles, stirring paddle arm, pour spout, thermometer dial, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): vat, liquid_surface, paddle_arm, spout, dial, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 34. PW_FoamCannonBottle
- Game: PressureWash | Priority: P1 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 2x2.5x2
- Adopt as: `PW_FoamCannonBottle`
- Reference prompt: chunky foam cannon attachment, translucent aqua bottle with visible soap level, orange foam head, wide flat fan nozzle mouth, ribbed fill cap. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Translucent bottle under foam head, wide fan nozzle mouth where foam exits, fill cap, measurement stripes in texture
- Animation parts wanted (4/8): `bottle` (fixed); `foam_head` (twists on bottle neck); `nozzle_mouth` (fixed fan opening); `fill_cap` (twists) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky foam cannon attachment, translucent aqua bottle with visible soap level, orange foam head, wide flat fan nozzle mouth, ribbed fill cap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bottle, foam_head, nozzle_mouth, fill_cap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 35. PW_DirtyDrivewayPanel
- Game: PressureWash | Priority: P1 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x0.4x12
- Adopt as: `PW_DirtyDrivewayPanel`
- Reference prompt: flat square concrete driveway panel seen from above at angle, left half dark grimy stained concrete, right half bright clean concrete, one crisp straight dividing line, expansion joint grooves, corner drain grate. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Flat ground panel, half grimy dark concrete half clean bright concrete with crisp straight clean line, expansion joints, drain grate corner
- Animation parts wanted (3/8): `panel` (fixed flat); `clean_half` (separate flat inlay so code can swap dirt state); `grate` (fixed inset) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat square concrete driveway panel seen from above at angle, left half dark grimy stained concrete, right half bright clean concrete, one crisp straight dividing line, expansion joint grooves, corner drain grate, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, clean_half, grate, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 36. PW_DirtySidingWall
- Game: PressureWash | Priority: P1 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x9x0.6
- Adopt as: `PW_DirtySidingWall`
- Reference prompt: chunky house siding wall section, cream horizontal planks, dark green-brown grime streaks, one bright clean washed vertical stripe, white trim, one window filled with solid glossy sky-blue glass pane, not a hole. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Vertical house siding wall, horizontal planks, grime streaks under eave line, one clean washed stripe, window with solid glossy glass
- Animation parts wanted (4/8): `wall` (fixed); `window_glass` (fixed solid glossy pane); `clean_stripe` (separate inlay panel for state swap); `trim` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky house siding wall section, cream horizontal planks, dark green-brown grime streaks, one bright clean washed vertical stripe, white trim, one window filled with solid glossy sky-blue glass pane, not a hole, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, window_glass, clean_stripe, trim, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 37. Paint_RollerTraySet
- Game: Painting | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x2x3
- Adopt as: `Paint_RollerTraySet`
- Reference prompt: chunky paint roller tray with glossy coral paint pool, ribbed ramp, fuzzy roller resting across rim, extension pole, teal tray. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open roller tray with paint pool and ribbed ramp, roller resting across rim, extension pole socket
- Animation parts wanted (4/8): `tray` (fixed open cavity); `paint_pool` (flat glossy surface, color swap); `roller` (rolls on ramp); `pole` (leans in socket) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky paint roller tray with glossy coral paint pool, ribbed ramp, fuzzy roller resting across rim, extension pole, teal tray, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tray, paint_pool, roller, pole, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 38. Paint_LadderExtension
- Game: Painting | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 3x14x1.5
- Adopt as: `Paint_LadderExtension`
- Reference prompt: tall chunky extension ladder, cream rails, coral rungs, two sliding sections, pulley block, rubber feet, small paint shelf hook. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Two sliding ladder sections, chunky rungs, rope pulley block, rubber feet, paint shelf hook at top
- Animation parts wanted (4/8): `section_lower` (fixed); `section_upper` (slides up along rails); `pulley_block` (fixed); `shelf_hook` (swings) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh tall chunky extension ladder, cream rails, coral rungs, two sliding sections, pulley block, rubber feet, small paint shelf hook, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): section_lower, section_upper, pulley_block, shelf_hook, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 39. Paint_ScaffoldTower
- Game: Painting | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 10x12x5
- Adopt as: `Paint_ScaffoldTower`
- Reference prompt: chunky mobile scaffold tower, teal tube frame, wooden plank platform, chunky guard rails, end ladder, four caster wheels, paint cans on platform. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Mobile scaffold: plank platform with guard rails, ladder end frame, caster wheels with brakes, paint cans on platform
- Animation parts wanted (5/8): `frame` (fixed); `platform` (raises/lowers in steps); `caster_fl` (swivels); `caster_fr` (swivels); `guard_rail` (fixed chunky rails) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mobile scaffold tower, teal tube frame, wooden plank platform, chunky guard rails, end ladder, four caster wheels, paint cans on platform, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): frame, platform, caster_fl, caster_fr, guard_rail, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 40. Paint_DropClothPanel
- Game: Painting | Priority: P1 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x0.3x10
- Adopt as: `Paint_DropClothPanel`
- Reference prompt: flat canvas drop cloth panel from above, cream canvas with colorful paint splatters and drips, one folded corner, blue painter tape stripe along one edge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Flat drop cloth with paint splatter texture, folded corner, taped edge stripe; protects floor zone visually
- Animation parts wanted (3/8): `cloth` (fixed flat); `folded_corner` (lifts); `tape_edge` (fixed stripe) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat canvas drop cloth panel from above, cream canvas with colorful paint splatters and drips, one folded corner, blue painter tape stripe along one edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): cloth, folded_corner, tape_edge, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 41. Pizza_ToppingBar
- Game: Pizza | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 10x4.5x4
- Adopt as: `Pizza_ToppingBar`
- Reference prompt: chunky pizza topping bar counter, row of open bins with red sauce, cheese shreds, green peppers, pepperoni discs, solid glossy translucent guard panel on posts, ladles. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Sneeze-guard glass as solid glossy translucent panel, open topping bins with distinct colors, ladle rests
- Animation parts wanted (4/8): `body` (fixed); `guard_glass` (fixed solid glossy panel); `bin_lids` (hinge); `ladles` (rest in bins) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pizza topping bar counter, row of open bins with red sauce, cheese shreds, green peppers, pepperoni discs, solid glossy translucent guard panel on posts, ladles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, guard_glass, bin_lids, ladles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 42. Pizza_RawPizzaDisc
- Game: Pizza | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 3.5x0.5x3.5
- Adopt as: `Pizza_RawPizzaDisc`
- Reference prompt: chunky raw pizza disc from above, puffy golden crust rim, red sauce ring, pale cheese layer, pepperoni and basil bumps, on round metal pan. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Flat raw pizza on peel-ready disc, sauce ring, cheese and topping bumps, crust rim; topping state swaps
- Animation parts wanted (4/8): `crust` (fixed); `sauce_layer` (flat inlay swap); `cheese_layer` (inlay swap); `toppings` (separate bump cluster swap) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky raw pizza disc from above, puffy golden crust rim, red sauce ring, pale cheese layer, pepperoni and basil bumps, on round metal pan, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): crust, sauce_layer, cheese_layer, toppings, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 43. Pizza_BakedPizzaBoxStack
- Game: Pizza | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x3x4
- Adopt as: `Pizza_BakedPizzaBoxStack`
- Reference prompt: stack of chunky cream pizza boxes with tomato stripes, top lid ajar showing baked cheese pizza, solid white steam curls, no text or logo. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stack of closed pizza boxes, top lid ajar revealing baked pizza, steam curls as solid shapes
- Animation parts wanted (4/8): `box_stack` (fixed); `top_lid` (hinges ajar); `pizza_inside` (fixed baked disc); `steam` (rise/fade shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky cream pizza boxes with tomato stripes, top lid ajar showing baked cheese pizza, solid white steam curls, no text or logo, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): box_stack, top_lid, pizza_inside, steam, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 44. Pizza_DoughMixer
- Game: Pizza | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x7x5
- Adopt as: `Pizza_DoughMixer`
- Reference prompt: chunky commercial dough mixer, cream and tomato body, open steel bowl with pale dough blob, raised spiral hook arm, speed lever, guard ring. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open mixing bowl cavity with dough blob, spiral hook arm raised, speed lever, bowl guard ring
- Animation parts wanted (5/8): `body` (fixed); `mixer_arm` (lowers/raises); `hook` (rotates in bowl); `bowl` (slides out); `lever` (pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky commercial dough mixer, cream and tomato body, open steel bowl with pale dough blob, raised spiral hook arm, speed lever, guard ring, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, mixer_arm, hook, bowl, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 45. Trash_BagPileCluster
- Game: Trash | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x4x6
- Adopt as: `Trash_BagPileCluster`
- Reference prompt: cluster of chunky tied black and teal trash bags with knot tops, one split bag spilling silver cans and a bottle, glossy plastic. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Tied trash bags with knot tops, one split bag spilling cans, glossy plastic highlights
- Animation parts wanted (3/8): `bag_cluster` (fixed); `split_bag` (fixed open tear); `cans` (scatter pieces code can hide) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh cluster of chunky tied black and teal trash bags with knot tops, one split bag spilling silver cans and a bottle, glossy plastic, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bag_cluster, split_bag, cans, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 46. Trash_GrabberTool
- Game: Trash | Priority: P1 | Category: Held tool | Status: NEW | Target size (studs LxHxW): 1x4.5x1
- Adopt as: `Trash_GrabberTool`
- Reference prompt: chunky trash grabber tool, coral handle with trigger, long silver shaft, two orange claw jaws at tip, single object no hand. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Long grabber: squeeze handle, shaft, two claw jaws that open/close at tip where trash is gripped
- Animation parts wanted (5/8): `handle` (fixed grip); `trigger` (squeezes); `shaft` (fixed); `jaw_l` (pivots open/close); `jaw_r` (pivots open/close) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky trash grabber tool, coral handle with trigger, long silver shaft, two orange claw jaws at tip, single object no hand, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): handle, trigger, shaft, jaw_l, jaw_r, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 47. Trash_DumpsterOpen
- Game: Trash | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 10x6x6
- Adopt as: `Trash_DumpsterOpen`
- Reference prompt: chunky industrial dumpster, cobalt body, one top lid open showing trash bag pile inside deep cavity, side fork pockets, caster wheels, lime lids. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Big dumpster, two top lids one open showing bag pile inside cavity, side pockets, caster wheels, drain plug
- Animation parts wanted (5/8): `body` (fixed open cavity); `lid_l` (hinges open); `lid_r` (hinges); `bag_pile` (inside, code swap); `casters` (swivel) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky industrial dumpster, cobalt body, one top lid open showing trash bag pile inside deep cavity, side fork pockets, caster wheels, lime lids, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, lid_l, lid_r, bag_pile, casters, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 48. Trash_RecyclingStation
- Game: Trash | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 9x6x4
- Adopt as: `Trash_RecyclingStation`
- Reference prompt: chunky recycling sorting station, three open chutes with lime cobalt coral rims, bottle can and paper shapes above slots, bin doors below, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Three open sorting chutes with colored rims, bottle/can/paper shapes above slots, bin doors below
- Animation parts wanted (4/8): `body` (fixed); `chute_flaps` (swing inward); `bin_doors` (swing); `sort_icons` (blank colored shapes no text) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky recycling sorting station, three open chutes with lime cobalt coral rims, bottle can and paper shapes above slots, bin doors below, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, chute_flaps, bin_doors, sort_icons, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 49. Logging_LogPileStack
- Game: Logging | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 10x6x6
- Adopt as: `Logging_LogPileStack`
- Reference prompt: pyramid stack of chunky cut logs, bark brown sides, pale cut ends with growth rings, one loose log in front. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Pyramid log stack, cut ends with growth rings texture, bark sides, one log separate on ground
- Animation parts wanted (3/8): `log_stack` (fixed); `loose_log` (rolls visual); `end_caps` (ring texture) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh pyramid stack of chunky cut logs, bark brown sides, pale cut ends with growth rings, one loose log in front, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): log_stack, loose_log, end_caps, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 50. Logging_StumpGrinder
- Game: Logging | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `Logging_StumpGrinder`
- Reference prompt: chunky stump grinder machine, amber body, toothed steel cutting wheel at front with guard, handle bars, chip deflector flap, two wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Grinder machine: toothed cutting wheel at front partially guarded, handle bars, chip deflector, wheels
- Animation parts wanted (4/8): `body` (fixed); `cutting_wheel` (rotates on axle); `deflector` (tilts); `handle_bars` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stump grinder machine, amber body, toothed steel cutting wheel at front with guard, handle bars, chip deflector flap, two wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, cutting_wheel, deflector, handle_bars, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 51. Logging_SplitterMachine
- Game: Logging | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 8x4.5x4
- Adopt as: `Logging_SplitterMachine`
- Reference prompt: chunky log splitter machine, forest green beam, steel wedge, sliding pusher plate, log in cradle, thick hydraulic cylinder, control lever. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Log splitter: horizontal beam, wedge at end, pusher plate slides, log cradle, hydraulic cylinder thick
- Animation parts wanted (4/8): `body` (fixed); `pusher_plate` (slides along beam); `wedge` (fixed); `lever` (pivots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky log splitter machine, forest green beam, steel wedge, sliding pusher plate, log in cradle, thick hydraulic cylinder, control lever, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, pusher_plate, wedge, lever, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 52. Logging_TreeStumpCluster
- Game: Logging | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x3x6
- Adopt as: `Logging_TreeStumpCluster`
- Reference prompt: three chunky tree stumps with growth ring tops and roots, axe stuck in tallest stump, wood chips scattered. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Three stumps different heights, ring tops, roots, axe stuck in tallest, wood chips scattered
- Animation parts wanted (3/8): `stumps` (fixed); `axe` (rocks in stump); `chips` (code hide) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh three chunky tree stumps with growth ring tops and roots, axe stuck in tallest stump, wood chips scattered, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): stumps, axe, chips, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 53. Snow_SnowblowerMachine
- Game: Snow | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `Snow_SnowblowerMachine`
- Reference prompt: chunky walk-behind snowblower, cherry red body, open front housing showing spiral auger, tall angled discharge chute, handle bars, chunky wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Walk-behind snowblower: open auger housing mouth with auger blades, discharge chute angled, handle bars, wheels/tracks
- Animation parts wanted (4/8): `body` (fixed); `auger` (rotates in open housing); `chute` (rotates to aim); `deflector` (tilts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky walk-behind snowblower, cherry red body, open front housing showing spiral auger, tall angled discharge chute, handle bars, chunky wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, auger, chute, deflector, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 54. Snow_DrivewayPanel
- Game: Snow | Priority: P1 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x0.4x12
- Adopt as: `Snow_DrivewayPanel`
- Reference prompt: flat driveway panel from above, left half white snow with tire tracks, right half cleared dark asphalt, crisp straight shovel line, snow bank along edge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Driveway half snow-covered half cleared dark asphalt, crisp shovel line, snow bank along cleared edge, tire tracks in snow half
- Animation parts wanted (4/8): `panel` (fixed); `snow_half` (inlay swap); `cleared_half` (inlay swap); `snow_bank` (raised edge) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat driveway panel from above, left half white snow with tire tracks, right half cleared dark asphalt, crisp straight shovel line, snow bank along edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, snow_half, cleared_half, snow_bank, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 55. Snow_IceMeltBagStack
- Game: Snow | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x4x4
- Adopt as: `Snow_IceMeltBagStack`
- Reference prompt: stack of chunky ice melt bags in ice blue and white, top bag open with white granules and coral scoop, blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stacked ice-melt bags, top bag open with scoop and white granules, blank labels no text
- Animation parts wanted (3/8): `bag_stack` (fixed); `top_bag` (open mouth); `scoop` (rests in granules) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky ice melt bags in ice blue and white, top bag open with white granules and coral scoop, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bag_stack, top_bag, scoop, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 56. Leaf_PileCluster
- Game: Leaf | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 7x3.5x7
- Adopt as: `Leaf_PileCluster`
- Reference prompt: big chunky autumn leaf pile mound, orange red and gold leaf shapes layered on surface, rake groove marks, boot print hollow. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Big leaf pile mound, individual leaf shapes on surface, rake marks, one boot print hollow; size stages swap
- Animation parts wanted (3/8): `pile_mound` (scale stages); `surface_leaves` (scatter swap); `boot_hollow` (fixed dent) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh big chunky autumn leaf pile mound, orange red and gold leaf shapes layered on surface, rake groove marks, boot print hollow, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): pile_mound, surface_leaves, boot_hollow, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 57. Leaf_BaggingStation
- Game: Leaf | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x5x5
- Adopt as: `Leaf_BaggingStation`
- Reference prompt: chunky leaf bagging station, frame holding open brown paper bag with wide funnel mouth, two filled tied bags beside, leaf green frame. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Bag stand frame holding open paper leaf bag, funnel mouth, filled bags beside, tie string
- Animation parts wanted (4/8): `frame` (fixed); `open_bag` (mouth open cavity); `funnel` (lifts off); `filled_bags` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky leaf bagging station, frame holding open brown paper bag with wide funnel mouth, two filled tied bags beside, leaf green frame, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): frame, open_bag, funnel, filled_bags, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 58. Leaf_MulcherMachine
- Game: Leaf | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 7x6x5
- Adopt as: `Leaf_MulcherMachine`
- Reference prompt: chunky leaf mulcher machine, leaf green body, wide open top hopper funnel, side discharge chute into bin, engine block, wheels. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Mulcher: open top hopper funnel, discharge chute into bin, engine block, wheels, safety guard
- Animation parts wanted (4/8): `body` (fixed); `hopper_funnel` (open mouth); `discharge_chute` (angles); `bin` (slides out) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky leaf mulcher machine, leaf green body, wide open top hopper funnel, side discharge chute into bin, engine block, wheels, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, hopper_funnel, discharge_chute, bin, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 59. Leaf_LawnPanel
- Game: Leaf | Priority: P1 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x0.4x12
- Adopt as: `Leaf_LawnPanel`
- Reference prompt: flat lawn panel from above, left half covered orange autumn leaves, right half clean striped green grass, crisp straight rake line, leaf drift along edge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Lawn half leaf-covered half clean green, crisp rake line, leaf drift against fence edge strip
- Animation parts wanted (4/8): `panel` (fixed); `leaf_half` (inlay swap); `clean_half` (inlay swap); `drift` (raised edge) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat lawn panel from above, left half covered orange autumn leaves, right half clean striped green grass, crisp straight rake line, leaf drift along edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, leaf_half, clean_half, drift, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 60. Car_DetailCartTrolley
- Game: Car | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x5x3.5
- Adopt as: `Car_DetailCartTrolley`
- Reference prompt: chunky detailing trolley cart, three shelves of colorful bottles, bucket on top, towel on rail, caster wheels, plum and teal. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Detailing trolley: shelves with bottles, bucket on top, towel rail, caster wheels, polisher holster
- Animation parts wanted (4/8): `cart` (fixed); `bottles` (fixed row); `towel` (drapes sway); `casters` (swivel) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky detailing trolley cart, three shelves of colorful bottles, bucket on top, towel on rail, caster wheels, plum and teal, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, bottles, towel, casters, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 61. Car_TireShineStation
- Game: Car | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x4x4
- Adopt as: `Car_TireShineStation`
- Reference prompt: stack of chunky car tires, top tire glossy wet black, lower tires dull grey, shine applicator pad and spray bottle beside. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stack of tires, shine applicator pad, spray bottle, glossy wet-look tire top vs dull bottom contrast
- Animation parts wanted (3/8): `tire_stack` (fixed); `applicator` (lifts); `spray_bottle` (trigger squeezes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky car tires, top tire glossy wet black, lower tires dull grey, shine applicator pad and spray bottle beside, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tire_stack, applicator, spray_bottle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 62. Car_InteriorVacuumUnit
- Game: Car | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `Car_InteriorVacuumUnit`
- Reference prompt: chunky car interior vacuum unit, coral canister with lid ajar showing filter, one thick clean hose curve, crevice nozzle attachments on rack. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Vacuum unit: canister with open lid showing filter, thick hose one clean curve, crevice nozzle attachments rack
- Animation parts wanted (4/8): `canister` (fixed); `lid` (hinges open); `hose` (thick curve sway); `nozzles` (rack fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky car interior vacuum unit, coral canister with lid ajar showing filter, one thick clean hose curve, crevice nozzle attachments on rack, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): canister, lid, hose, nozzles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 63. Car_ShowroomTurntable
- Game: Car | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 16x1.5x16
- Adopt as: `Car_ShowroomTurntable`
- Reference prompt: chunky round showroom turntable disc, dark glossy top, glowing teal rim light ring, magenta accent stripe, empty top surface. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Round display turntable disc, rim lights, center hub; parked hero car sits on it, slow visual rotate only
- Animation parts wanted (3/8): `disc` (rotates slowly visual); `rim_lights` (fixed emissive ring); `hub` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky round showroom turntable disc, dark glossy top, glowing teal rim light ring, magenta accent stripe, empty top surface, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): disc, rim_lights, hub, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 64. Mining_CrystalClusterSet
- Game: Mining | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x5x5
- Adopt as: `Mining_CrystalClusterSet`
- Reference prompt: chunky glowing crystal cluster on dark rock base, big teal center crystal, amber and violet shards, faceted glossy surfaces. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Crystal cluster on rock base, big center crystal, smaller shards, glow facets; tier color swaps
- Animation parts wanted (3/8): `rock_base` (fixed); `center_crystal` (fixed, color swap); `shards` (fixed cluster) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky glowing crystal cluster on dark rock base, big teal center crystal, amber and violet shards, faceted glossy surfaces, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rock_base, center_crystal, shards, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 65. Mining_TunnelEntrance
- Game: Mining | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 12x11x4
- Adopt as: `Mining_TunnelEntrance`
- Reference prompt: chunky mine tunnel entrance, timber support frame, deep dark open cavity, rail track entering darkness, hanging lanterns, blank sign board no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Mine tunnel mouth: timber frame, dark open cavity, rail track entering, lanterns, warning sign blank
- Animation parts wanted (5/8): `frame` (fixed); `cavity` (dark open mouth); `rails` (fixed entering); `lanterns` (sway); `sign_panel` (blank) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine tunnel entrance, timber support frame, deep dark open cavity, rail track entering darkness, hanging lanterns, blank sign board no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): frame, cavity, rails, lanterns, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 66. Mining_RailTrackSegment
- Game: Mining | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 12x1x4
- Adopt as: `Mining_RailTrackSegment`
- Reference prompt: chunky mine rail track segment, two steel rails on wooden sleepers, gravel bed, red buffer stop at one end. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Straight rail segment: two steel rails, wooden sleepers, gravel bed, buffer stop at one end
- Animation parts wanted (3/8): `rails` (fixed); `sleepers` (fixed); `buffer_stop` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine rail track segment, two steel rails on wooden sleepers, gravel bed, red buffer stop at one end, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rails, sleepers, buffer_stop, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 67. Mining_DrillRig
- Game: Mining | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 8x8x6
- Adopt as: `Mining_DrillRig`
- Reference prompt: chunky mining drill rig on tracks, tall mast, spiral drill bit touching rock, control panel with glossy blank screen, copper and slate, dust chute. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Drill rig: mast, rotating drill bit into rock, control panel blank screen glossy, dust chute, tracks base
- Animation parts wanted (4/8): `body` (fixed); `mast` (tilts); `drill_bit` (rotates and lowers); `control_panel` (glossy blank screen) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mining drill rig on tracks, tall mast, spiral drill bit touching rock, control panel with glossy blank screen, copper and slate, dust chute, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): body, mast, drill_bit, control_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 68. Mining_SmelterFurnace
- Game: Mining | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 8x9x7
- Adopt as: `Mining_SmelterFurnace`
- Reference prompt: chunky smelter furnace, stone and copper body, arched open mouth with glowing molten shapes, chimney, ingot mold tray, side bellows. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Furnace: arched open mouth with molten glow shapes, chimney, ingot mold tray, bellows side
- Animation parts wanted (5/8): `body` (fixed); `furnace_door` (hinges); `molten_glow` (scale/flicker); `mold_tray` (slides out); `bellows` (pumps) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky smelter furnace, stone and copper body, arched open mouth with glowing molten shapes, chimney, ingot mold tray, side bellows, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): body, furnace_door, molten_glow, mold_tray, bellows, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 69. Fishing_CatchCrateSet
- Game: Fishing | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x3.5x4
- Adopt as: `Fishing_CatchCrateSet`
- Reference prompt: chunky open fish crates on ice chunks, glossy silver teal and coral fish shapes, one tail-up, wooden slat crates. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open crates with fish shapes on ice, one fish tail-up, scale texture, ice chunks
- Animation parts wanted (3/8): `crates` (fixed open top); `fish_set` (code swap by catch); `ice` (fixed chunks) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open fish crates on ice chunks, glossy silver teal and coral fish shapes, one tail-up, wooden slat crates, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crates, fish_set, ice, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 70. Fishing_PierSegment
- Game: Fishing | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 14x3x6
- Adopt as: `Fishing_PierSegment`
- Reference prompt: chunky wooden pier segment, plank deck, thick posts, chunky railing, mooring cleats, lantern post, black tire fenders hanging on side. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Pier deck segment: planks, posts into water, railing chunky, cleats, lantern post, tire fenders hanging
- Animation parts wanted (5/8): `deck` (fixed); `posts` (fixed); `railing` (chunky fixed); `lantern` (sways); `fenders` (hang sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wooden pier segment, plank deck, thick posts, chunky railing, mooring cleats, lantern post, black tire fenders hanging on side, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): deck, posts, railing, lantern, fenders, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 71. Fishing_TackleBoxOpen
- Game: Fishing | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x2.5x3
- Adopt as: `Fishing_TackleBoxOpen`
- Reference prompt: chunky open tackle box, tiered trays with colorful lures bobbers and hook shapes, coral box, handle, lid open. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open tackle box: tiered trays with lures bobbers hooks shapes, lid hinges, handle
- Animation parts wanted (4/8): `box_base` (fixed); `lid` (hinges open); `trays` (fan out); `lures` (fixed shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open tackle box, tiered trays with colorful lures bobbers and hook shapes, coral box, handle, lid open, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): box_base, lid, trays, lures, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 72. Soap_MoldTraySet
- Game: SoapTycoon | Priority: P1 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x2x4
- Adopt as: `Soap_MoldTraySet`
- Reference prompt: chunky silicone soap mold trays, grid cavities some filled glossy pastel soap, one finished bar popped out beside, aqua and pink trays. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Silicone mold trays with soap bar cavities, some filled glossy pastel, one bar popped out beside
- Animation parts wanted (3/8): `trays` (fixed stack); `filled_bars` (color swap); `popped_bar` (lifts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky silicone soap mold trays, grid cavities some filled glossy pastel soap, one finished bar popped out beside, aqua and pink trays, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): trays, filled_bars, popped_bar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 73. Soap_CuringRack
- Game: SoapTycoon | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 9x9x4
- Adopt as: `Soap_CuringRack`
- Reference prompt: chunky soap curing rack, wooden shelves rows of pastel soap bars, small fan on top, blank tag shapes no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Curing rack shelves rows of soap bars, fan on top, blank batch tags shapes
- Animation parts wanted (4/8): `rack` (fixed); `shelves` (fixed rows); `soap_rows` (color swap); `fan` (rotates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap curing rack, wooden shelves rows of pastel soap bars, small fan on top, blank tag shapes no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): rack, shelves, soap_rows, fan, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 74. Soap_CuttingStation
- Game: SoapTycoon | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 7x5x4
- Adopt as: `Soap_CuttingStation`
- Reference prompt: chunky soap cutting station, pastel soap loaf on bed, wire cutter frame raised, sliced bars fanned, crinkle cutter, lemon and aqua. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Soap loaf on cutting bed, wire cutter frame lowers, sliced bars fanned, crinkle cutter beside
- Animation parts wanted (4/8): `bed` (fixed); `loaf` (fixed, slice swap); `cutter_frame` (lowers on hinges); `slices` (fan out) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap cutting station, pastel soap loaf on bed, wire cutter frame raised, sliced bars fanned, crinkle cutter, lemon and aqua, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bed, loaf, cutter_frame, slices, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 75. Soap_PackagingBench
- Game: SoapTycoon | Priority: P1 | Category: Station | Status: NEW | Target size (studs LxHxW): 9x5x4
- Adopt as: `Soap_PackagingBench`
- Reference prompt: chunky soap packaging bench, open pastel boxes, soap bars, ribbon spools, stamp pad, stack of wrapped bars with blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Packaging bench: open boxes, soap bars, ribbon spools, stamp pad, finished wrapped bars stack blank labels
- Animation parts wanted (4/8): `bench` (fixed); `open_boxes` (flaps hinge); `ribbon_spools` (rotate); `wrapped_stack` (fixed blank labels) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap packaging bench, open pastel boxes, soap bars, ribbon spools, stamp pad, stack of wrapped bars with blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bench, open_boxes, ribbon_spools, wrapped_stack, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 76. PW_BucketFoamSet
- Game: PressureWash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 3x3x3
- Adopt as: `PW_BucketFoamSet`
- Reference prompt: chunky wash bucket with open top full of white foam mounds, teal bucket, orange wash mitt draped over rim, brush and yellow sponge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open bucket cavity full of foam mounds, mitt draped on rim, brush handle sticking out, sponge on side ledge
- Animation parts wanted (4/8): `bucket` (fixed open cavity); `foam_top` (bobs/scales); `mitt` (drapes over rim, slight sway); `brush` (leans, removable) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wash bucket with open top full of white foam mounds, teal bucket, orange wash mitt draped over rim, brush and yellow sponge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bucket, foam_top, mitt, brush, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 77. PW_HoseReelWallMount
- Game: PressureWash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x4x2
- Adopt as: `PW_HoseReelWallMount`
- Reference prompt: chunky wall-mounted hose reel, orange drum with thick teal hose wound in neat solid rings, crank handle, one clean hanging hose end with brass connector, no tangles. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Wall bracket, open drum with thick hose wound as solid rings, crank handle, loose hose end with connector hanging in one clean curve
- Animation parts wanted (4/8): `bracket` (fixed); `drum` (rotates on wall axle); `crank` (rotates with drum); `hose_end` (sways from drum) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wall-mounted hose reel, orange drum with thick teal hose wound in neat solid rings, crank handle, one clean hanging hose end with brass connector, no tangles, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bracket, drum, crank, hose_end, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 78. PW_JobSignAFrame
- Game: PressureWash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 3.5x4.5x2
- Adopt as: `PW_JobSignAFrame`
- Reference prompt: chunky A-frame sidewalk sign, teal frame, two blank cream face panels with orange border stripes, no text, hinged at top, rubber feet. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Two hinged boards, blank bright face panels for code-added text/icons, feet flat on ground
- Animation parts wanted (3/8): `board_front` (hinges at top); `board_back` (hinges at top); `face_panel` (fixed blank inlay) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky A-frame sidewalk sign, teal frame, two blank cream face panels with orange border stripes, no text, hinged at top, rubber feet, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): board_front, board_back, face_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 79. PW_ConeBarrierSet
- Game: PressureWash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x3x2
- Adopt as: `PW_ConeBarrierSet`
- Reference prompt: three chunky orange traffic cones with white reflective bands and one orange-white striped barrier bar resting across their top slots. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Three traffic cones plus striped barrier bar resting in cone slots, marks active wash zone
- Animation parts wanted (4/8): `cone_l` (fixed); `cone_m` (fixed); `cone_r` (fixed); `barrier_bar` (lifts out of slots) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh three chunky orange traffic cones with white reflective bands and one orange-white striped barrier bar resting across their top slots, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cone_l, cone_m, cone_r, barrier_bar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 80. PW_DeckChairDirtyClean
- Game: PressureWash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x4.5x4
- Adopt as: `PW_DeckChairDirtyClean`
- Reference prompt: chunky patio deck chair, left half dull grimy grey-green, right half bright clean white and teal, slatted back, armrests, striped cushion. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Patio chair half grimy half clean for before/after gag, slatted back, armrests
- Animation parts wanted (3/8): `chair` (fixed); `grime_half` (separate shell overlay code can hide); `cushion` (lifts off frame) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky patio deck chair, left half dull grimy grey-green, right half bright clean white and teal, slatted back, armrests, striped cushion, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): chair, grime_half, cushion, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 81. Paint_SwatchFanDeck
- Game: Painting | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 3x1x3
- Adopt as: `Paint_SwatchFanDeck`
- Reference prompt: chunky fanned paint color swatch deck on a metal ring, rainbow cards spread like a hand fan, blank backs, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Fanned color swatch cards on a ring, each card solid color, blank backs
- Animation parts wanted (2/8): `fan_cards` (spread/close around ring pivot); `ring` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fanned paint color swatch deck on a metal ring, rainbow cards spread like a hand fan, blank backs, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 2 separate named parts (Roblox 8-part cap): fan_cards, ring, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 82. Paint_CanStackCrates
- Game: Painting | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x4x4
- Adopt as: `Paint_CanStackCrates`
- Reference prompt: chunky wooden crate full of paint cans, lids ajar showing glossy coral teal and lemon paint surfaces, plum crate slats. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Crate with open top holding paint cans, lids ajar showing glossy paint colors, handle cutouts as solid recesses
- Animation parts wanted (3/8): `crate` (fixed open top); `can_lids` (hinge ajar); `paint_surfaces` (glossy color-swap discs) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wooden crate full of paint cans, lids ajar showing glossy coral teal and lemon paint surfaces, plum crate slats, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate, can_lids, paint_surfaces, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 83. Paint_WallHalfPainted
- Game: Painting | Priority: P2 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x9x0.6
- Adopt as: `Paint_WallHalfPainted`
- Reference prompt: chunky interior wall section, left half dull beige, right half fresh vibrant teal with crisp straight roller edge, white baseboard, window with solid glossy sky-blue glass, outlet plates. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Interior wall half old dull color half fresh vibrant with crisp roller edge, baseboard, window solid glossy glass, outlet plates
- Animation parts wanted (4/8): `wall` (fixed); `fresh_half` (separate inlay for state swap); `window_glass` (solid glossy pane); `baseboard` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky interior wall section, left half dull beige, right half fresh vibrant teal with crisp straight roller edge, white baseboard, window with solid glossy sky-blue glass, outlet plates, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, fresh_half, window_glass, baseboard, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 84. Paint_BrushJarStation
- Game: Painting | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 3x3.5x3
- Adopt as: `Paint_BrushJarStation`
- Reference prompt: chunky jar of paint brushes bristles up with coral and teal paint on tips, glass-blue jar, paint drips, draped rag. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open jar cavity with brushes standing bristles-up, paint drips in texture, rag draped on side
- Animation parts wanted (3/8): `jar` (fixed open cavity); `brushes` (bob individually); `rag` (drapes, slight sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky jar of paint brushes bristles up with coral and teal paint on tips, glass-blue jar, paint drips, draped rag, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): jar, brushes, rag, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 85. Pizza_MenuBoardPanel
- Game: Pizza | Priority: P2 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 8x6x0.5
- Adopt as: `Pizza_MenuBoardPanel`
- Reference prompt: chunky wall menu board, dark green panels in warm wood frame, blank panels with small pizza slice corner icons, no text no words. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Blank menu board panels in chunky frame for code text/icons, small pizza slice icons in texture corners only, no words
- Animation parts wanted (3/8): `board` (fixed); `face_panels` (blank inlays swap); `frame` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wall menu board, dark green panels in warm wood frame, blank panels with small pizza slice corner icons, no text no words, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): board, face_panels, frame, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 86. Pizza_IngredientCrates
- Game: Pizza | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x4x4
- Adopt as: `Pizza_IngredientCrates`
- Reference prompt: chunky stacked ingredient crates, open crate of glossy red tomatoes, basil leaves, cheese wheel with cut wedge showing pale interior. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stacked open crates: tomatoes, basil, cheese wheels with wedge cut showing interior
- Animation parts wanted (3/8): `crate_stack` (fixed); `tomato_crate` (open top); `cheese_wheel` (wedge separates) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stacked ingredient crates, open crate of glossy red tomatoes, basil leaves, cheese wheel with cut wedge showing pale interior, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate_stack, tomato_crate, cheese_wheel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 87. Pizza_CounterRegister
- Game: Pizza | Priority: P2 | Category: Station | Status: NEW | Target size (studs LxHxW): 6x4.5x4
- Adopt as: `Pizza_CounterRegister`
- Reference prompt: chunky pizza shop counter with register, glossy blank teal screen, card reader, glass tip jar with gold coins, tomato and cream panels, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Counter with register, blank screen panel glossy, card reader, tip jar open top with coins
- Animation parts wanted (4/8): `counter` (fixed); `register_screen` (tilts, glossy blank); `card_reader` (fixed); `tip_jar` (open top) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky pizza shop counter with register, glossy blank teal screen, card reader, glass tip jar with gold coins, tomato and cream panels, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): counter, register_screen, card_reader, tip_jar, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 88. Pizza_OutdoorTableSet
- Game: Pizza | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 7x7x7
- Adopt as: `Pizza_OutdoorTableSet`
- Reference prompt: chunky outdoor pizza table set, round cream table, tomato and basil striped umbrella canopy, two chairs, pizza pan and cups. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Round table, umbrella canopy, two chairs, pizza pan and cups on top
- Animation parts wanted (4/8): `table` (fixed); `umbrella` (opens/closes around pole); `chairs` (fixed); `pan` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky outdoor pizza table set, round cream table, tomato and basil striped umbrella canopy, two chairs, pizza pan and cups, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): table, umbrella, chairs, pan, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 89. Trash_StreetSweeperCart
- Game: Trash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x5x4
- Adopt as: `Trash_StreetSweeperCart`
- Reference prompt: chunky janitor street cart, lime bin with open top, broom and dustpan clipped on sides, bag roll, caster wheels, coral handle. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Janitor cart: open bin, broom and dustpan clipped on side, bag roll, caster wheels
- Animation parts wanted (4/8): `cart` (fixed); `bin_lid` (hinges); `broom` (clips on side, removable); `dustpan` (clips on side) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky janitor street cart, lime bin with open top, broom and dustpan clipped on sides, bag roll, caster wheels, coral handle, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, bin_lid, broom, dustpan, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 90. Trash_CrushedCanCluster
- Game: Trash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x2x4
- Adopt as: `Trash_CrushedCanCluster`
- Reference prompt: cluster of chunky crushed soda cans and plastic bottles on ground, dented silver coral and teal, glossy, scattered pickup props. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Scattered crushed cans and bottles, dented shapes, pull tabs, glossy metal
- Animation parts wanted (2/8): `cluster` (fixed); `can_pieces` (individual code hide on pickup) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh cluster of chunky crushed soda cans and plastic bottles on ground, dented silver coral and teal, glossy, scattered pickup props, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 2 separate named parts (Roblox 8-part cap): cluster, can_pieces, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 91. Trash_TirePile
- Game: Trash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x4x6
- Adopt as: `Trash_TirePile`
- Reference prompt: stack of chunky old tires with open dark centers, deep tread, one leaning against stack, silver hubcap on top. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stacked old tires with open centers, one leaning, tread texture, hubcap on top
- Animation parts wanted (3/8): `tire_stack` (fixed); `leaning_tire` (rolls visual); `hubcap` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky old tires with open dark centers, deep tread, one leaning against stack, silver hubcap on top, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tire_stack, leaning_tire, hubcap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 92. Trash_ParkBenchLitter
- Game: Trash | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 8x4x3
- Adopt as: `Trash_ParkBenchLitter`
- Reference prompt: chunky park bench, teal slats, litter cups wrappers and small trash bag on and under bench, small side bin. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Park bench with litter props on/under it: cups, wrappers, bag; clean state = litter hidden
- Animation parts wanted (3/8): `bench` (fixed); `litter_set` (code hide on clean); `bin_side` (fixed small bin) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky park bench, teal slats, litter cups wrappers and small trash bag on and under bench, small side bin, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bench, litter_set, bin_side, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 93. Logging_PlankStackBundle
- Game: Logging | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 10x4x5
- Adopt as: `Logging_PlankStackBundle`
- Reference prompt: chunky bundle of sawn planks on pallet, pale wood with grain, spacer sticks, coral strapping bands, forklift gap underneath. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Strapping-banded plank bundle, end grain, spacer sticks between layers, forklift gap under pallet
- Animation parts wanted (3/8): `bundle` (fixed); `straps` (fixed); `top_planks` (lift off layer) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky bundle of sawn planks on pallet, pale wood with grain, spacer sticks, coral strapping bands, forklift gap underneath, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): bundle, straps, top_planks, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 94. Logging_SaplingPlanterSet
- Game: Logging | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x4x5
- Adopt as: `Logging_SaplingPlanterSet`
- Reference prompt: chunky crate of green saplings in terracotta pots, teal watering can, small shovel in soil mound. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Crate of saplings in pots, watering can, small shovel stuck in soil mound
- Animation parts wanted (4/8): `crate` (fixed open top); `saplings` (sway); `watering_can` (tilts); `shovel` (fixed in mound) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky crate of green saplings in terracotta pots, teal watering can, small shovel in soil mound, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): crate, saplings, watering_can, shovel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 95. Logging_CampfireLogRing
- Game: Logging | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x3x6
- Adopt as: `Logging_CampfireLogRing`
- Reference prompt: chunky campfire ring of stones, log benches, stacked fire logs with solid orange flame shapes, kettle on tripod. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stone ring, log benches, fire logs with solid flame shapes, kettle tripod
- Animation parts wanted (4/8): `stone_ring` (fixed); `flames` (scale/flicker shapes); `log_benches` (fixed); `kettle` (swings on tripod) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky campfire ring of stones, log benches, stacked fire logs with solid orange flame shapes, kettle on tripod, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): stone_ring, flames, log_benches, kettle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 96. Logging_BarkTexturePanel
- Game: Logging | Priority: P2 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 8x8x0.5
- Adopt as: `Logging_BarkTexturePanel`
- Reference prompt: flat forest floor texture panel from above, brown bark mulch, green moss patches, crossing roots, small red mushrooms in corner. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Bark/moss ground panel texture tile, roots crossing, mushrooms cluster corner
- Animation parts wanted (3/8): `panel` (fixed flat); `mushrooms` (fixed cluster); `roots` (raised shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat forest floor texture panel from above, brown bark mulch, green moss patches, crossing roots, small red mushrooms in corner, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, mushrooms, roots, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 97. Snow_SnowmanBuildSet
- Game: Snow | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x7x5
- Adopt as: `Snow_SnowmanBuildSet`
- Reference prompt: chunky snowman, three stacked snowballs, carrot nose, stick arms, violet scarf, coal buttons and eyes, twig smile. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Three snowballs stacked, carrot nose, stick arms, scarf, coal buttons; head separate for build stages
- Animation parts wanted (4/8): `base_ball` (fixed); `mid_ball` (stacks); `head_ball` (stacks, carrot nose); `stick_arms` (pivot wave) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky snowman, three stacked snowballs, carrot nose, stick arms, violet scarf, coal buttons and eyes, twig smile, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): base_ball, mid_ball, head_ball, stick_arms, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 98. Snow_IcicleRoofEdge
- Game: Snow | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 10x4x2
- Adopt as: `Snow_IcicleRoofEdge`
- Reference prompt: chunky roof eave section, snow cap on shingles, row of translucent blue icicles, gutter, warm glowing solid glass window below not a hole. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Roof eave section with snow cap and icicle row, gutter, warm window solid glossy glass below
- Animation parts wanted (4/8): `eave` (fixed); `snow_cap` (fixed); `icicles` (code hide as they clear); `window_glass` (solid glossy warm pane) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky roof eave section, snow cap on shingles, row of translucent blue icicles, gutter, warm glowing solid glass window below not a hole, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): eave, snow_cap, icicles, window_glass, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 99. Snow_SledSet
- Game: Snow | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x2.5x3
- Adopt as: `Snow_SledSet`
- Reference prompt: chunky wooden sled with curved runners, thick rope handle, snow dusting, colorful gift boxes on deck. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Wooden sled with runners, rope handle as one thick curve, snow dusting, gift boxes on deck
- Animation parts wanted (4/8): `sled` (fixed); `runners` (fixed); `rope_handle` (thick curve sway); `gift_boxes` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wooden sled with curved runners, thick rope handle, snow dusting, colorful gift boxes on deck, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): sled, runners, rope_handle, gift_boxes, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 100. Snow_HotDrinkStand
- Game: Snow | Priority: P2 | Category: Station | Status: NEW | Target size (studs LxHxW): 7x7x4
- Adopt as: `Snow_HotDrinkStand`
- Reference prompt: chunky winter hot drink stand, violet and cream, striped awning, steel urn with spigot, stack of cups, blank sign panel no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Winter drink stand: counter, urn with spigot, cup stack, striped awning, blank sign panel
- Animation parts wanted (5/8): `stand` (fixed); `awning` (fixed); `urn_spigot` (pivots); `cup_stack` (fixed); `sign_panel` (blank inlay) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky winter hot drink stand, violet and cream, striped awning, steel urn with spigot, stack of cups, blank sign panel no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): stand, awning, urn_spigot, cup_stack, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 101. Snow_FrozenPondPanel
- Game: Snow | Priority: P2 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x0.4x12
- Adopt as: `Snow_FrozenPondPanel`
- Reference prompt: flat frozen pond ice panel from above, pale blue ice with white cracks, snow patches, skate swirl marks, reeds at edge, dark fish shape under ice. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Ice panel with cracks texture, snow patches, skate marks, reed cluster at edge, fish silhouette under ice
- Animation parts wanted (3/8): `panel` (fixed flat); `crack_inlay` (swap state); `reeds` (sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat frozen pond ice panel from above, pale blue ice with white cracks, snow patches, skate swirl marks, reeds at edge, dark fish shape under ice, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): panel, crack_inlay, reeds, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 102. Leaf_TarpDragSheet
- Game: Leaf | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 9x1.5x7
- Adopt as: `Leaf_TarpDragSheet`
- Reference prompt: chunky green tarp sheet on ground with mound of autumn leaves, corner grommets, two thick drag ropes, folded edge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Tarp sheet with leaf load mound, corner grommets, drag ropes as thick curves, folded edge
- Animation parts wanted (3/8): `tarp` (fixed flat); `leaf_load` (mound swap); `ropes` (thick curves sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky green tarp sheet on ground with mound of autumn leaves, corner grommets, two thick drag ropes, folded edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): tarp, leaf_load, ropes, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 103. Leaf_TreeAutumnHero
- Game: Leaf | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 9x14x9
- Adopt as: `Leaf_TreeAutumnHero`
- Reference prompt: chunky stylized autumn tree, thick brown trunk with roots, layered canopy blobs in orange red and gold, few falling leaf shapes. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Chunky autumn tree, thick trunk, layered canopy blobs orange/red/gold, falling leaf shapes, roots
- Animation parts wanted (4/8): `trunk` (fixed); `canopy` (sways); `falling_leaves` (code animated shapes); `roots` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stylized autumn tree, thick brown trunk with roots, layered canopy blobs in orange red and gold, few falling leaf shapes, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): trunk, canopy, falling_leaves, roots, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 104. Leaf_WheelbarrowLeaves
- Game: Leaf | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x3.5x3.5
- Adopt as: `Leaf_WheelbarrowLeaves`
- Reference prompt: chunky wheelbarrow heaped with autumn leaves, leaf green tub, single front wheel, wooden handles, pitchfork resting across heap. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Wheelbarrow heaped with leaves, single front wheel, handles, support legs, pitchfork resting
- Animation parts wanted (4/8): `barrow` (fixed); `leaf_heap` (mound swap); `wheel_front` (static); `pitchfork` (leans removable) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wheelbarrow heaped with autumn leaves, leaf green tub, single front wheel, wooden handles, pitchfork resting across heap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): barrow, leaf_heap, wheel_front, pitchfork, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 105. Leaf_CompostBinSet
- Game: Leaf | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 7x5x4
- Adopt as: `Leaf_CompostBinSet`
- Reference prompt: chunky three-bin compost set, slatted wooden bins, lids ajar, open bin showing leaf and soil layers, round thermometer dial. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Three-bin compost: slatted bins, lids ajar, leaf/soil layers visible in open bin, thermometer dial
- Animation parts wanted (4/8): `bins` (fixed); `lids` (hinge ajar); `layer_stack` (visible strata); `dial` (needle sweeps) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky three-bin compost set, slatted wooden bins, lids ajar, open bin showing leaf and soil layers, round thermometer dial, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): bins, lids, layer_stack, dial, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 106. Car_WaxTinSet
- Game: Car | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x2.5x4
- Adopt as: `Car_WaxTinSet`
- Reference prompt: chunky open car wax tin with glossy amber wax surface, round applicator pad, folded teal and coral microfiber towels, blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open wax tin with glossy wax surface, applicator pad, microfiber towels folded stack, blank labels
- Animation parts wanted (4/8): `tin` (fixed open); `wax_surface` (glossy swap); `pad` (lifts); `towels` (fixed stack) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open car wax tin with glossy amber wax surface, round applicator pad, folded teal and coral microfiber towels, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tin, wax_surface, pad, towels, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 107. Car_ClayBarKit
- Game: Car | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 4x2x3
- Adopt as: `Car_ClayBarKit`
- Reference prompt: chunky open detailing kit case, clay bars in molded slots, spray bottle, folded towel, teal case with coral latches. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Open kit case: clay bars in slots, spray bottle, towel; case lid hinges
- Animation parts wanted (4/8): `case_base` (fixed); `case_lid` (hinges); `clay_bars` (fixed slots); `spray_bottle` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky open detailing kit case, clay bars in molded slots, spray bottle, folded towel, teal case with coral latches, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): case_base, case_lid, clay_bars, spray_bottle, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 108. Car_GarageDoorFacade
- Game: Car | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 16x11x2
- Adopt as: `Car_GarageDoorFacade`
- Reference prompt: chunky detailing garage facade, sectional door with row of solid glossy blue glass windows not holes, side door, lantern lights, blank sign panel, coral and cream. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Garage facade: sectional door with window row solid glossy glass, side door closed, lantern lights, blank sign panel
- Animation parts wanted (5/8): `facade` (fixed); `garage_door` (rolls up in sections visual); `window_glass` (solid glossy panes); `side_door` (swings); `lanterns` (fixed glow) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky detailing garage facade, sectional door with row of solid glossy blue glass windows not holes, side door, lantern lights, blank sign panel, coral and cream, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): facade, garage_door, window_glass, side_door, lanterns, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 109. Car_WheelDisplayRack
- Game: Car | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 9x6x3
- Adopt as: `Car_WheelDisplayRack`
- Reference prompt: chunky wheel display rack, four car wheels with different glossy rim styles on stands, blank tag shapes, small spotlights, no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Rack with four display wheels different rim styles, price-tag shapes blank, spotlights
- Animation parts wanted (3/8): `rack` (fixed); `wheels` (static display); `spotlights` (pivot aim) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky wheel display rack, four car wheels with different glossy rim styles on stands, blank tag shapes, small spotlights, no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): rack, wheels, spotlights, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 110. Mining_IngotStackCrate
- Game: Mining | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 5x3.5x4
- Adopt as: `Mining_IngotStackCrate`
- Reference prompt: chunky crate stacked with glossy gold copper and teal metal ingots, one loose ingot in front, blank side panel no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Crate of stacked ingots gold/copper/teal-metal, one ingot separate, blank stencil panel
- Animation parts wanted (3/8): `crate` (fixed open top); `ingots` (fixed stack); `loose_ingot` (lifts) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky crate stacked with glossy gold copper and teal metal ingots, one loose ingot in front, blank side panel no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): crate, ingots, loose_ingot, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 111. Mining_HeadlampHelmet
- Game: Mining | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 2.5x2.5x2.5
- Adopt as: `Mining_HeadlampHelmet`
- Reference prompt: chunky miner helmet, amber shell, front headlamp with solid glossy glowing lens, chin strap, small crystal emblem shape no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Miner helmet with headlamp lens solid glossy, strap, brim, crystal sticker shape no text
- Animation parts wanted (3/8): `helmet` (fixed); `lamp_lens` (solid glossy emissive); `strap` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky miner helmet, amber shell, front headlamp with solid glossy glowing lens, chin strap, small crystal emblem shape no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): helmet, lamp_lens, strap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 112. Mining_RockWallPanel
- Game: Mining | Priority: P2 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x9x0.8
- Adopt as: `Mining_RockWallPanel`
- Reference prompt: chunky mine rock wall section, dark slate rock, glowing teal crystal veins, cracks, one mined hollow pocket, timber support edge. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Rock wall with embedded crystal veins, crack lines, one mined-out hollow pocket, support timber edge
- Animation parts wanted (4/8): `wall` (fixed); `crystal_veins` (glow swap); `hollow_pocket` (dark recess); `timber` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mine rock wall section, dark slate rock, glowing teal crystal veins, cracks, one mined hollow pocket, timber support edge, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): wall, crystal_veins, hollow_pocket, timber, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 113. Fishing_NetAndBuoySet
- Game: Fishing | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `Fishing_NetAndBuoySet`
- Reference prompt: chunky fishing net draped on wooden frame, thick mesh texture, red white buoys, coiled rope torus, small anchor leaning. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Fishing net draped on frame with chunky mesh texture, buoys row, coiled rope torus, anchor leaning
- Animation parts wanted (4/8): `net_frame` (fixed); `net_drape` (sways); `buoys` (fixed row); `anchor` (leans) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fishing net draped on wooden frame, thick mesh texture, red white buoys, coiled rope torus, small anchor leaning, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): net_frame, net_drape, buoys, anchor, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 114. Fishing_FishDisplayTank
- Game: Fishing | Priority: P2 | Category: Station | Status: NEW | Target size (studs LxHxW): 8x6x4
- Adopt as: `Fishing_FishDisplayTank`
- Reference prompt: chunky fish display tank on stand, solid glossy translucent blue glass front panel not a hole, fish shapes inside blue water, gravel and green plants. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Display tank: solid glossy translucent glass front (not hole), water volume, fish shapes inside, gravel and plant shapes, stand
- Animation parts wanted (4/8): `tank_frame` (fixed); `glass_front` (solid glossy translucent panel); `fish_inside` (code swim shapes); `plants` (sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky fish display tank on stand, solid glossy translucent blue glass front panel not a hole, fish shapes inside blue water, gravel and green plants, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tank_frame, glass_front, fish_inside, plants, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 115. Fishing_CrabTrapStack
- Game: Fishing | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x5x5
- Adopt as: `Fishing_CrabTrapStack`
- Reference prompt: stack of chunky crab traps, cage frames with mesh texture, buoy and rope coil, one coral crab inside top trap. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Stacked crab traps cage frames, buoy attached, rope coil, one crab shape inside top trap
- Animation parts wanted (4/8): `trap_stack` (fixed); `top_trap_door` (hinges); `crab` (inside, claw wave); `buoy` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh stack of chunky crab traps, cage frames with mesh texture, buoy and rope coil, one coral crab inside top trap, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): trap_stack, top_trap_door, crab, buoy, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 116. Fishing_LighthouseMini
- Game: Fishing | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 7x16x7
- Adopt as: `Fishing_LighthouseMini`
- Reference prompt: chunky mini lighthouse, coral and cream stripes, lamp room with solid glossy glowing glass, chunky gallery rail, closed door, rock base. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Mini lighthouse: striped tower, lamp room solid glossy glass, gallery rail chunky, door closed, rocks base
- Animation parts wanted (4/8): `tower` (fixed); `lamp_glass` (solid glossy emissive); `light_beam` (rotates visual cone); `door` (swings) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky mini lighthouse, coral and cream stripes, lamp room with solid glossy glowing glass, chunky gallery rail, closed door, rock base, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): tower, lamp_glass, light_beam, door, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 117. Fishing_WaterPanel
- Game: Fishing | Priority: P2 | Category: Texture panel | Status: NEW | Target size (studs LxHxW): 12x0.4x12
- Adopt as: `Fishing_WaterPanel`
- Reference prompt: flat water surface panel from above, teal waves with white foam edge, lily pads, dark fish shadows under surface, ripple rings. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Water surface panel: wave texture, foam edge strip, lily pads, fish shadow shapes under surface, bobber ripple rings
- Animation parts wanted (4/8): `panel` (fixed flat); `ripple_rings` (scale/fade inlay); `lily_pads` (fixed); `fish_shadows` (swap) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh flat water surface panel from above, teal waves with white foam edge, lily pads, dark fish shadows under surface, ripple rings, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): panel, ripple_rings, lily_pads, fish_shadows, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 118. Soap_BubbleDomeDisplay
- Game: SoapTycoon | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x6x6
- Adopt as: `Soap_BubbleDomeDisplay`
- Reference prompt: chunky display pedestal with solid glossy translucent bubble dome cover over pyramid of pastel soap bars, floating bubble shapes, pink and aqua. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Display dome solid glossy translucent (not hole) over soap pyramid, pedestal, bubble shapes around
- Animation parts wanted (4/8): `pedestal` (fixed); `dome` (solid glossy translucent cover lifts); `soap_pyramid` (fixed); `bubbles` (float shapes) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky display pedestal with solid glossy translucent bubble dome cover over pyramid of pastel soap bars, floating bubble shapes, pink and aqua, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): pedestal, dome, soap_pyramid, bubbles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 119. Soap_IngredientShelf
- Game: SoapTycoon | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 9x8x3
- Adopt as: `Soap_IngredientShelf`
- Reference prompt: chunky ingredient shelf, glass jars with golden pink and aqua oils, dried flower bundles, honey jar with dipper, blank labels no text. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Shelf jars with colored oils, dried flower bundles, honey dipper jar, blank labels
- Animation parts wanted (3/8): `shelf` (fixed); `jars` (fixed row glossy contents); `flower_bundles` (hang sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky ingredient shelf, glass jars with golden pink and aqua oils, dried flower bundles, honey jar with dipper, blank labels no text, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 3 separate named parts (Roblox 8-part cap): shelf, jars, flower_bundles, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 120. Soap_DeliveryCart
- Game: SoapTycoon | Priority: P2 | Category: Prop | Status: NEW | Target size (studs LxHxW): 6x5x4
- Adopt as: `Soap_DeliveryCart`
- Reference prompt: parked decorative only chunky hand cart stacked with pastel soap crates, coral frame, two wheels, handle, securing strap. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Hand cart stacked soap crates, handle, two wheels, strap; parked decorative cart; DECORATIVE PARKED ONLY, never towed in play, wheels straight/static
- Animation parts wanted (4/8): `cart` (fixed parked); `crates` (stack swap); `wheels` (static); `strap` (fixed) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh parked chunky hand cart stacked with pastel soap crates, coral frame, two wheels, handle, securing strap, parked decorative only, never towed in play, wheels straight and static, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 4 separate named parts (Roblox 8-part cap): cart, crates, wheels, strap, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 121. Soap_ShopCounterDisplay
- Game: SoapTycoon | Priority: P2 | Category: Station | Status: NEW | Target size (studs LxHxW): 10x5x4
- Adopt as: `Soap_ShopCounterDisplay`
- Reference prompt: chunky soap shop counter, solid glossy translucent display front with pastel soap rows inside, register with blank glossy screen, blank sign panel no text, pink aqua lemon. Single object, 3/4 view, plain light background, no people/text/logo.
- Functional acceptance: Shop counter glass display solid glossy front, soap rows inside, register blank glossy screen, blank sign panel
- Animation parts wanted (5/8): `counter` (fixed); `glass_front` (solid glossy translucent); `soap_rows` (inside swap); `register_screen` (tilts blank glossy); `sign_panel` (blank) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky soap shop counter, solid glossy translucent display front with pastel soap rows inside, register with blank glossy screen, blank sign panel no text, pink aqua lemon, chunky vibrant cartoon game style, rich painted texture detail, single object, no people, no text, no logo, no thin wires or tangled geometry, built as exactly 5 separate named parts (Roblox 8-part cap): counter, glass_front, soap_rows, register_screen, sign_panel, moving parts clearly separated with small gaps at hinges/axles so each can move independently
```

## 122. UI_CoinIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_CoinIcon`
- Functional acceptance: UI currency icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_CoinIcon; PW/Soap/Pizza ImageLabel, drawn coin fallback

```
/generate_mesh flat front-facing game UI icon, shiny gold coin stack, three chunky stacked coins with dollar emblem, thick dark outline, glossy highlight, vibrant cartoon mobile game icon style, design fills the whole front face edge to edge, plain solid deep teal background, no text, no people, single flat object
```

## 123. UI_SoapIcon
- Game: SoapTycoon | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_SoapIcon`
- Functional acceptance: UI soap currency icon; harvested to MuseTextures/UI_SoapIcon; Soap pill ImageLabel, drawn fallback

```
/generate_mesh flat front-facing game UI icon, glossy pastel pink soap bar with white foam bubbles and sparkle, thick dark outline, glossy highlight, vibrant cartoon mobile game icon style, design fills the whole front face edge to edge, plain solid deep teal background, no text, no people, single flat object
```

## 124. UI_PizzaIcon
- Game: Pizza | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_PizzaIcon`
- Functional acceptance: UI pizza icon; harvested to MuseTextures/UI_PizzaIcon; Pizza top bar ImageLabel, drawn fallback

```
/generate_mesh flat front-facing game UI icon, whole pepperoni pizza with melted cheese drip and basil leaves, thick dark outline, glossy highlight, vibrant cartoon mobile game icon style, design fills the whole front face edge to edge, plain solid deep teal background, no text, no people, single flat object
```

## 125. Mat_BrickWall
- Game: Pressure Wash | Priority: P2 | Category: material | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.4
- Adopt as: `Mat_BrickWall`
- Functional acceptance: tileable wall texture harvested to MuseTextures/Mat_BrickWall for Decal/Texture on hub/job walls

```
/generate_mesh flat front-facing seamless tiling material swatch filling the whole front face edge to edge, warm red-orange brick wall with cream mortar, slight color variation per brick, vibrant cartoon game texture, flat orthographic, no objects, no scene, no text, single flat square tile
```

## 126. Mat_WoodPlanks
- Game: Logging | Priority: P2 | Category: material | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.4
- Adopt as: `Mat_WoodPlanks`
- Functional acceptance: tileable wood texture harvested to MuseTextures/Mat_WoodPlanks

```
/generate_mesh flat front-facing seamless tiling material swatch filling the whole front face edge to edge, warm honey wood planks with visible grain and knots, horizontal boards, vibrant cartoon game texture, flat orthographic, no objects, no scene, no text, single flat square tile
```

## 127. Mat_Grass
- Game: Pressure Wash | Priority: P2 | Category: material | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.4
- Adopt as: `Mat_Grass`
- Functional acceptance: tileable grass texture harvested to MuseTextures/Mat_Grass

```
/generate_mesh flat front-facing seamless tiling material swatch filling the whole front face edge to edge, lush vibrant green grass with small clover and tiny flowers, vibrant cartoon game texture, flat orthographic, no objects, no scene, no text, single flat square tile
```

## 128. Hero_NpcWorker_v1
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 2.5x5x2
- Adopt as: `Hero_NpcWorker_v1`
- Functional acceptance: hard prop: NPC worker hero render for dialogue/worker cards; articulated limbs for idle/wave animation
- Animation parts wanted (6/8): `body`; `head` (neck yaw/nod); `arm_l` (shoulder swing); `arm_r` (shoulder swing); `leg_l` (hip swing); `leg_r` (hip swing) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stylized friendly worker character figurine, teal overalls, orange cap, holding pressure washer lance, big head, simple smiling face, chunky vibrant cartoon game style, rich painted texture detail, single character, no text, no logo, built as separate named parts: body, head, arm_l, arm_r, leg_l, leg_r, moving parts clearly separated with small gaps at joints so each can move independently
```

## 129. Hero_PwShopFacade_v1
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 24x16x10
- Adopt as: `Hero_PwShopFacade_v1`
- Functional acceptance: hard prop: enterable shop, clear windows/interior shelves, open doorway, blank sign for code text
- Animation parts wanted (4/8): `body`; `door` (side hinge); `awning` (top hinge flap); `sign_board` (hanging sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stylized pressure washing shop building facade, teal and coral walls, striped scalloped awning over large clear shop windows showing shelves inside, open doorway you can walk through, roof sign board blank, hose reel and foam cannon props by door, stone base, chunky vibrant cartoon game style, rich painted texture detail, single building, no people, no text, no logo, built as separate named parts: body, door, awning, sign_board, moving parts clearly separated with small gaps at hinges so each can move independently
```

## 130. Hero_SoapFactory_v1
- Game: SoapTycoon | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 26x18x12
- Adopt as: `Hero_SoapFactory_v1`
- Functional acceptance: hard prop: enterable factory, clear windows/interior conveyor, open doorway, blank sign
- Animation parts wanted (4/8): `body`; `door` (side hinge); `bubble_dome` (slow rotate); `sign_board` (hanging sway) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh chunky stylized soap factory building, pastel pink aqua and lemon walls, bubble dome roof, large clear windows showing conveyor and soap bars inside, open arched doorway you can walk through, chimney with bubble cluster, striped awning, blank roof sign board, chunky vibrant cartoon game style, rich painted texture detail, single building, no people, no text, no logo, built as separate named parts: body, door, bubble_dome, sign_board, moving parts clearly separated with small gaps at hinges so each can move independently
```

## 131. Char_Worker_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 3x5.6x2
- Adopt as: `Char_Worker_v2`
- Functional acceptance: NPC character (board crew / stall vendor / worker cards): articulated walk/idle/wave, 6 parts; hard hat+face in head, vest+belt in torso, boots merged into leg_l/leg_r, hands merged into arm_l/arm_r
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh friendly pressure-washing crew worker character, warm tan skin, short dark brown hair under a bright orange hard hat with a teal brim, big cheerful smile, large expressive eyes with white highlights, rosy cheeks, teal work shirt with rolled sleeves under a neon yellow hi-vis safety vest with silver reflective stripes and front pockets, brown tool belt with a brass buckle, navy work trousers with knee patches and cuffs, chunky orange-and-black waterproof work boots with thick soles, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 132. Char_HomeownerWoman_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 3x5.6x2
- Adopt as: `Char_HomeownerWoman_v2`
- Functional acceptance: NPC character (dog walker / site homeowner / porch sitter): articulated walk/inspect/wave/celebrate; bun+face in head, dress+cardigan in torso
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh cheerful suburban homeowner woman character, light warm skin, chestnut brown hair in a high bun with loose side strands, friendly smiling face with large eyes, long lashes and rosy cheeks, coral-red sundress with white polka dots and a cream cardigan with buttons, thin gold necklace, sunny yellow waist sash, bare lower legs, teal flat shoes with small bows, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 133. Char_HomeownerMan_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 3x5.6x2
- Adopt as: `Char_HomeownerMan_v2`
- Functional acceptance: NPC character (site homeowner): articulated walk/inspect/arms-crossed/celebrate; beard+hair in head, polo+shorts in torso
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh friendly suburban homeowner man character, medium warm skin, short neat black hair and a trimmed beard, relaxed smiling face with large expressive eyes, sky-blue polo shirt with a white collar, chest pocket and two buttons, khaki shorts with belt loops and a brown belt, bare lower legs with white crew socks, chunky white-and-red sneakers with laces, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 134. Char_Kid_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 2.4x4.0x1.8
- Adopt as: `Char_Kid_v2`
- Functional acceptance: NPC character (bike kid seated pedalling, plaza kids tossing ball): articulated pedal/walk/arm-raise; cap in head, backpack in torso
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh playful kid character about eight years old with child proportions and a proportionally bigger head, warm brown skin, short black hair under a backwards green baseball cap, huge grin with one missing tooth, big sparkling eyes, bright green t-shirt with a white lightning stripe, orange shorts, small purple backpack with straps over both shoulders and a front pocket, chunky red-and-white sneakers with velcro straps, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 135. Char_Jogger_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 3x5.6x2
- Adopt as: `Char_Jogger_v2`
- Functional acceptance: NPC walker (jogger): fast walk-cycle limb swing with bigger arm pump; ponytail+headband in head
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh athletic woman jogger character, light skin, long blonde ponytail with a pink hair tie swinging behind her head, determined cheerful face with large eyes and a pink sweat headband, hot pink racerback running tank top with white trim, black running leggings with a teal side stripe, white ankle socks, chunky coral-orange running shoes with white soles and laces, small fitness watch on the left wrist as part of arm_l, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 136. Char_MailCarrier_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 3x5.6x2
- Adopt as: `Char_MailCarrier_v2`
- Functional acceptance: NPC walker (mail carrier): articulated walk swing; cap in head, satchel+strap part of torso so arms swing free
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh friendly mail carrier character, deep brown skin, short black hair under a navy-blue postal cap with a light blue brim, warm smiling face with large expressive eyes, light blue short-sleeve uniform shirt with navy collar, chest pockets and a blank round badge patch, navy trousers with a light stripe, big tan canvas mail satchel on a wide strap worn diagonally across the torso resting at the hip with white envelopes peeking from the flap, chunky black walking shoes, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 137. Char_Shopkeeper_v2
- Game: Pressure Wash | Priority: P2 | Category: model | Status: LEGACY-EXTRA | Target size (studs LxHxW): 3x5.6x2
- Adopt as: `Char_Shopkeeper_v2`
- Functional acceptance: NPC character (shopkeeper behind counter): idle/wave when player near; glasses+hair in head, apron in torso
- Animation parts wanted (6/8): `head` (neck pivot at base of head: yaw look-around + nod; hair/face/hat are part of head); `torso` (root of body: bob/lean with walk cycle; outfit layers (vest/apron/dress/straps) part of torso); `arm_l` (shoulder pivot at top of arm: swing forward/back opposite leg_l; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_l swing + small lag flop); `arm_r` (shoulder pivot at top of arm: swing forward/back opposite leg_r; wave raise; hand merged into arm (8-part cap): wrist pivot at top of hand: follows arm_r swing + small lag flop); `leg_l` (hip pivot at top of leg: walk swing forward/back; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_l, flattens on ground contact); `leg_r` (hip pivot at top of leg: walk swing opposite leg_l; foot/shoe merged into leg (8-part cap): ankle pivot at top of shoe: follows leg_r, flattens on ground contact) (Assistant may return single mesh; adopt anyway, then SEGMENT EXISTING MODELS).

```
/generate_mesh jolly shopkeeper character, warm medium skin, short black hair with a neat side part, round black glasses, big welcoming smile and rosy cheeks, royal blue button-up shirt with rolled sleeves, long cream shop apron with a front pocket, blue waist ties and a small teal droplet emblem on the chest, charcoal trousers, chunky brown leather shoes, full body visible head to feet, standing upright in a relaxed neutral A-pose, arms hanging slightly away from the body with clear air gaps between arms and torso, legs straight and slightly apart with a clear gap between them, front of the body facing forward toward the viewer, chunky vibrant cartoon game character with big rounded proportions (large head, sturdy torso, thick limbs), rich hand-painted texture detail with fabric folds, seams, stitching and soft shading, glossy stylized finish, single character only, empty hands holding nothing, no props, no text, no logo, built as exactly 6 separate named parts (Roblox 8-part cap): head, torso, arm_l, arm_r, leg_l, leg_r, where head includes hair, face and any hat, torso includes the whole outfit top and hips, each arm is ONE part including sleeve, upper arm, forearm and chunky hand with fingers, each leg is ONE part including thigh, shin and shoe, moving parts clearly separated with small gaps at neck, shoulders and hips so every part can rotate independently for a walk animation
```

## 138. UI_CoinStackIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_CoinStackIcon`
- Functional acceptance: UI currency icon (coins panel; preferred over UI_CoinIcon v1); plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_CoinStackIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh tall stack of five chunky shiny gold coins slightly offset like a leaning tower with one coin standing upright in front showing a raised star emblem and beaded rim, engraved rim ridges on every coin edge, warm amber shading between coins, bright white gloss streaks and two four-point sparkles, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 139. UI_JobsClipboardIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_JobsClipboardIcon`
- Functional acceptance: UI TAKE A JOB button icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_JobsClipboardIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh wooden clipboard with a shiny gold spring clip at the top holding a cream checklist paper, three checklist rows each with a rounded checkbox, two bold green checkmarks and one empty box, short grey handwriting lines beside each box, a chunky teal pencil with a pink eraser tucked diagonally along the right edge, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 140. UI_ShopAwningIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_ShopAwningIcon`
- Functional acceptance: UI SHOP button icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_ShopAwningIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh cute little shop front with a red-and-cream striped scalloped awning across the top, teal shop wall, big glowing golden window divided into four panes showing tiny shelves with bottles, a coral door with a round brass knob and a small hanging price tag with a star on it, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 141. UI_GearIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_GearIcon`
- Functional acceptance: UI SET/settings button icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_GearIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh chunky sky-blue mechanical gear with eight rounded teeth, darker blue shading on the lower teeth, a golden-orange hub ring in the center with a dark navy center hole and four small bolt dots, bright gloss highlight sweeping across the upper-left teeth, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 142. UI_WorkersIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_WorkersIcon`
- Functional acceptance: UI WORKERS rail button icon (hire/manage crew); plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_WorkersIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh two friendly worker busts side by side from the chest up, left worker with light skin wearing an orange hard hat and teal shirt, right worker with deep brown skin wearing a yellow hard hat and coral shirt, both smiling with big eyes and rosy cheeks, hi-vis vest stripes on both chests, a small wrench crossed behind them, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 143. UI_MapPinIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_MapPinIcon`
- Functional acceptance: UI MAP rail button icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_MapPinIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh glossy red map location pin with a white center circle and a tiny teal house silhouette inside it, standing on a folded cream-and-green map with a dashed coral route line curving between two small dots, soft oval shadow under the pin tip, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 144. UI_TalkBubbleIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_TalkBubbleIcon`
- Functional acceptance: UI TALK rail button icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_TalkBubbleIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh round white speech bubble with a chunky tail pointing down-left, three glossy pink dots in a row inside it, a small teal heart floating at the upper-right edge of the bubble, soft pink shading along the bubble bottom, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 145. UI_TrailArrowsIcon
- Game: Pressure Wash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_TrailArrowsIcon`
- Functional acceptance: UI TRAIL rail button icon; plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_TrailArrowsIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh winding dotted golden trail path curving in an S from a small red start flag at the bottom-left up to a big glossy green arrowhead pointing up-right at the top, three chunky chevron arrows along the path in orange, gold and green growing larger toward the top, tiny grass tufts beside the path, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 146. UI_SoapBarIcon
- Game: SoapTycoon | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_SoapBarIcon`
- Functional acceptance: UI soap currency icon (SoapTycoon; detailed successor to UI_SoapIcon v1); plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_SoapBarIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh glossy pastel pink rounded soap bar with a raised bubble emblem stamped in the center, a cluster of iridescent white and aqua foam bubbles piled on top with rainbow sheen highlights, two small bubbles floating beside it, soft pink shading and a bright gloss streak across the bar, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 147. UI_PizzaSliceIcon
- Game: Pizza | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_PizzaSliceIcon`
- Functional acceptance: UI pizza icon (Pizza; detailed successor to UI_PizzaIcon v1); plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_PizzaSliceIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh single triangular pizza slice with a thick golden crust edge, glossy melted mozzarella with long cheese drips stretching from the tip, three round pepperoni discs with curled crispy edges, green basil leaves and tiny herb flecks, warm orange shading under the cheese, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 148. UI_PaintCanIcon
- Game: Painting | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_PaintCanIcon`
- Functional acceptance: UI paint icon (Painting); plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_PaintCanIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh open metal paint can with a silver rim and wire handle, glossy coral-red paint inside with a drip running down the front of the can, a wide paintbrush with a wooden handle and coral-loaded bristles resting diagonally across the top, a rainbow paint swatch stripe label around the can body, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```

## 149. UI_TrashBinIcon
- Game: Trash | Priority: P2 | Category: icon | Status: LEGACY-EXTRA | Target size (studs LxHxW): 4x4x0.6
- Adopt as: `UI_TrashBinIcon`
- Functional acceptance: UI trash icon (Trash); plugin harvests texture ID to ReplicatedStorage/MuseTextures/UI_TrashBinIcon; PW ImageLabel covers drawn art, drawn icon is fallback

```
/generate_mesh chunky teal-green wheeled trash bin with a hinged lid flipped slightly open, vertical ribs down the body, a white recycling-style circular arrows emblem painted on the front, two black wheels at the base, a crumpled white paper ball and a banana peel peeking from under the lid, flat front-facing game UI icon viewed straight on, one single centered design filling about ninety percent of the front face edge to edge, very detailed glossy cartoon mobile-game icon painting with rich shading, soft gradients, bright specular highlights and tiny painted details, thick dark navy outline around every shape, vibrant saturated colors, plain solid deep teal background filling the whole square behind the design, no text, no letters, no numbers, no logo, no watermark, single flat icon object
```
