--!nonstrict
--[[
	House Painting Simulator -- SERVER (single Script, ServerScriptService)
	Hub + private per-player job sites (Pressure Wash v8 structure):
	one generous paint-company hub (~520x420: paint shop, plaza,
	plaza, truck yard, park/fountain, streets, reserved lots) and NO
	job properties in it. Taking a job builds that property on demand
	as a private site in a slot thousands of studs away (16 base slots,
	auto-expanding to 32), teleports only the owner there, tears it
	down on finish/leave/quit. Two players on the same job get two
	independent sites/paint. Mixed QUICK (~4-8 min) + BIG whole-house
	(~34-42 min starter) tiers, either removable via CONFIG.EnabledTiers.

	VERB: roller-drag coverage. Hold + drag: paint lays where the
	roller/brush passes (client EditableImage pixel mask, paint ADD,
	crisp edges; soft-disc fallback, never squares). Server owns
	authoritative coverage nodes for percent/pay/save. Customer color
	orders: body color + trim color; wrong color paints visibly but
	does not count -- repaint over it. Roller load depletes (streaks
	when dry), dip in the tray to reload/recolor; dipping a full
	roller overloads it and it drips. Trim wants the brush (roller on
	trim = sloppy, no count). Tape the edges first for a bonus and
	no sloppy marks. Ladders/scaffold reach upper walls.
	No uploaded textures, no external asset IDs: parts/materials/
	SurfaceGuis/procedural EditableImages only. Nothing published.

	Remotes (ReplicatedStorage/Remotes):
	  RollAim(hitPos, holding)  client->server ~12/sec while painting
	  SetTool("roller"|"brush") / SetColor(colorId) / Dip()
	  BuyUpgrade(id) / TakeJob(jobId) / FinishJob() / LeaveJob()
	  StateUpdate(table) server->client; Toast(string)
	  PaintInit{table} / PaintStroke{table} / PaintClear server->owner
  CO-OP (round 4, CONFIG.Coop.Enabled=false default; COOP-DESIGN.md in
  Pressure Wash v9): CoopInvite/CoopRespond client->server,
  PaintStrokeBatch{table} server->site members
  SetSettings({volume,muted,particles}) client->server (round 3, persisted)
  DriveInput(throttle,steer,action?,brake?) client->server (round 5 van)
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	RollMinInterval = 0.06,
	EnabledTiers = { big = true, quick = true }, -- flip one false: tier gone
	-- WAVE4 perf guard: at most this many BIG private sites built at
	-- once (streaming stays OFF -- far sites must load on teleport --
	-- so part count is bounded here instead). Beyond the cap a BIG
	-- take joins a queue and gets a clear toast; QUICK jobs are
	-- never blocked by it. 16 big x ~1.3k parts + hub ~4.1k = ~25k
	-- parts worst case. Server scripts may override live via
	-- Workspace:SetAttribute("MaxConcurrentBigSites", n).
	MaxConcurrentBigSites = 16,
	MaxPointLightsPerScene = 12, -- per hub/site root, see pointLight()
	FinishMinPct = 88,          -- default; per-job finishPct overrides
	AutosaveInterval = 120,
	DataStoreName = "HousePainting_v1",
	SaveSurfaceVersion = 2, -- round 2: window-trim surfaces added; old saves discarded safely
	ProgressSaveMinInterval = 8,
	ShopPos = Vector3.new(-30, 4, 6), ShopBuyRadius = 70, -- Crew D: spawn (0,64) is 65 studs out; 34 made the 300 starter-grant SHOP buy fail at spawn despite READY/next-buy HUD (sites teleport far, so 70 still blocks mid-job buys)
	TapeBonusMult = 1.08,       -- taped before half painted: +8% pay
	SloppyTipLossEach = 0.004,  -- each sloppy/drip mark: -0.4% tip, capped
	SloppyTipLossCap = 0.25,
	-- ROUND 4 CO-OP: same pattern as Pressure Wash v9 (see its
	-- COOP-DESIGN.md). OFF by default = solo path unchanged (immediate
	-- PaintStroke to owner, no log/batch/members). Workspace attribute
	-- CoopEnabled=true also enables. PaySplit "equal"|"contribution".
	Coop = { Enabled = false, MaxMembers = 2, PaySplit = "equal",
		StrokeBatchInterval = 0.12, StrokeBatchMax = 24,
		StrokeLogMax = 600, InviteExpireSeconds = 60, InviteCooldown = 3,
		DeclineCooldown = 30, RosterMax = 12 }, -- round 7 picker
	-- ROUND 6 vehicle/progression/seasonal flags (Bobby asleep: defaults
	-- queued in MORNING-DECISIONS). Van passenger ON; auto-return OFF
	-- (van stays where parked). Workspace attributes VehiclePassenger /
	-- VehicleAutoReturn / SeasonalEnabled override live for playtests.
	Vehicle = { PassengerEnabled = true, AutoReturnEnabled = false,
		AutoReturnSeconds = 90 },
	-- ROUND 7 first season: "Autumn Colors" (leaf garlands, pumpkins,
	-- hay bales, warm tint; autumn free-paint colors below). OFF
	-- default; SeasonalEnabled attribute toggles decor at runtime.
	Seasonal = { Enabled = false, Name = "Autumn Colors",
		ContractRewardMult = 1.25, PartBudget = 300 }, -- capped in contractFor
	-- ROUND 8 second season "Spring Palette" + day/night + weather.
	-- All OFF by default; attributes Seasonal2Enabled /
	-- DayNightEnabled / WeatherEnabled (+ DayNightClock) toggle
	-- live. Visual only: no gameplay/pay/paint/economy effect
	-- (season 2 adds NO contract mult and NO palette colors).
	Seasonal2 = { Enabled = false, Name = "Spring Palette", PartBudget = 300 },
	DayNight = { Enabled = false, CycleSeconds = 720, StartClock = 15.9 },
	Weather = { Enabled = false, Kind = "overcast", Name = "Overcast / drizzle" },
}

-- Customer palette. Order colors come from here; player loads one at
-- a time at the tray. rgb used by server tool sleeve + client masks.
local PALETTE = {
	{ id = "sage",       name = "Sage Green",    rgb = { 128, 152, 120 } },
	{ id = "slate_blue", name = "Slate Blue",    rgb = { 92, 118, 148 } },
	{ id = "cream",      name = "Warm Cream",    rgb = { 238, 226, 196 } },
	{ id = "brick_red",  name = "Brick Red",     rgb = { 160, 66, 54 } },
	{ id = "butter",     name = "Butter Yellow", rgb = { 232, 196, 104 } },
	{ id = "charcoal",   name = "Charcoal",      rgb = { 62, 66, 72 } },
	{ id = "white",      name = "Trim White",    rgb = { 246, 246, 242 } },
	{ id = "teal",       name = "Deep Teal",     rgb = { 44, 110, 112 } },
	{ id = "terracotta", name = "Terracotta",    rgb = { 196, 110, 76 } },
	{ id = "navy",       name = "Navy",          rgb = { 44, 62, 102 } },
}
local PALETTE_BY_ID = {}
for _, c in ipairs(PALETTE) do PALETTE_BY_ID[c.id] = c end
-- ROUND 6 seasonal framework (flag OFF): holiday colors live ONLY in
-- PALETTE_BY_ID + state palette when enabled -- never in PALETTE, so
-- hub builders that index PALETTE[1..10] and job body/trim colors are
-- untouched. Usable on annex bonus walls / free paint; a job wall
-- painted seasonal is simply wrong-color, same as any off-order color.
local SEASONAL_COLORS = {
	{ id = "holiday_holly", name = "Autumn Moss", rgb = { 96, 116, 62 } }, -- id kept: saved colorIds stay valid,
	{ id = "holiday_berry", name = "Autumn Rust", rgb = { 166, 72, 44 } },
	{ id = "holiday_gold", name = "Autumn Gold", rgb = { 212, 164, 52 } },
	{ id = "holiday_frost", name = "Autumn Cream", rgb = { 238, 220, 190 } },
}
for _, c in ipairs(SEASONAL_COLORS) do PALETTE_BY_ID[c.id] = c end
local function seasonalEnabled()
	local o = game:GetService("Workspace"):GetAttribute("SeasonalEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Seasonal.Enabled == true
end
local function color3(id)
	local c = PALETTE_BY_ID[id] or PALETTE[1]
	return Color3.fromRGB(c.rgb[1], c.rgb[2], c.rgb[3])
end

-- Tools/upgrades. Roller width is the coverage verb: wider = faster
-- stripes (visible sleeve grows). Load = sq studs per dip.
local ROLLER_WIDTH = { [0] = 2.45, 2.9, 3.4, 4.0 }   -- studs (round 2: wider starter stripe)
local ROLLER_PRICE = { 400, 1300, 3200 }
local LOAD_MAX = { [0] = 100, 150, 220, 320 }          -- load units
local LOAD_PRICE = { 300, 1000, 2400 }
local BRUSH_WIDTH = { [0] = 0.7, 0.95, 1.25 }          -- trim stripe
local BRUSH_PRICE = { 350, 1100 }
local POLE_REACH = { [0] = 15, 20, 26 }                -- aim reach studs
local POLE_PRICE = { 350, 1000 } -- WAVE3: reach is QoL-only; repriced off the dead zone
local ONE_TIME_PRICE = { scaffold = 1200 }             -- taller scaffold tier (WAVE3 repriced)
-- WAVE3 late-game sink: repeatable Crew Fund x1.6/level. Whole gear shop
-- is ~12.3k vs $9,000 navy jobs -- money died after ~2 late jobs.
local function fundPrice(level) return math.min(1000000000, math.floor(3000 * (1.6 ^ math.min(level or 0, 40)) / 50 + 0.5) * 50) end
-- Node coverage: a node needs COVER_NEED contact-seconds at full load
-- (roller passes lay paint gradually; one fast swipe = thin coat).
local COVER_NEED = 0.46 -- round 2: faster drag, less spongy (was 0.55)
local NODE_PITCH = 1.15
local LOAD_PER_SQ = 0.34   -- load units per sq stud (starter dip ~294 sq; fewer dead-time tray trips)
local DRY_AT = 0.18        -- below 18% load: streaky half-coverage
local OVERLOAD_DIP_AT = 0.75

local function xpForNext(level) return 45 + (level - 1) * 28 end

---------------------------------------------------------------- SERVICES / REMOTES
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
-- SPAWN-FIX (Bobby Studio blocker): streaming must be OFF (hub+sites
-- built at runtime, teleport far). Serialized false in .rbxlx; also
-- attempt runtime + warn loudly if a published place re-enabled it.
pcall(function() Workspace.StreamingEnabled = false end)
if Workspace.StreamingEnabled then warn("[spawn-fix] StreamingEnabled is ON - hub/site parts may not replicate; turn it OFF in Workspace properties") end

local RunService = game:GetService("RunService")

local remotes
do -- STATE-SAFETY v1: singleton Remotes folder. A script re-run / stale place
	-- left duplicate folders and clients bound the wrong one, so no
	-- state ever arrived. Keep the most complete folder (has the
	-- state remote, then most children), destroy the rest, and reuse
	-- its RemoteEvents below instead of duplicating them.
	local best, bestScore = nil, -1
	for _, c in ipairs(ReplicatedStorage:GetChildren()) do
		if c.Name == "Remotes" and c:IsA("Folder") then
			local score = #c:GetChildren()
			if c:FindFirstChild("StateUpdate") then score += 1000 end
			if score > bestScore then
				if best then best:Destroy() end
				best, bestScore = c, score
			else
				c:Destroy()
			end
		end
	end
	remotes = best
	if not remotes then
		remotes = Instance.new("Folder"); remotes.Name = "Remotes"; remotes.Parent = ReplicatedStorage
	end
end
local R = {}
for _, name in ipairs({ "RollAim", "SetTool", "SetColor", "Dip", "BuyUpgrade",
	"TakeJob", "FinishJob", "LeaveJob", "StateUpdate", "Toast",
	"PaintInit", "PaintStroke", "PaintClear", "OpenPanel", "SetSettings", "CoopInvite", "CoopRespond", "CoopLeave", "PaintStrokeBatch", "DriveInput", "WorkerAction" }) do
	local ev = remotes:FindFirstChild(name)
	if ev and not ev:IsA("RemoteEvent") then ev:Destroy(); ev = nil end
	if not ev then
		ev = Instance.new("RemoteEvent"); ev.Name = name; ev.Parent = remotes
	end
	for _, dup in ipairs(remotes:GetChildren()) do
		if dup ~= ev and dup.Name == name then dup:Destroy() end
	end
	R[name] = ev
end

local worldRoot = Instance.new("Folder")
worldRoot.Name = "PaintingWorld"
worldRoot.Parent = Workspace
local world = worldRoot
local HUB_SPAWN = Vector3.new(0, 3.2, 64)
local currentSiteOwner = nil
local playerData = {}
local toast
local broadcastState
local VEH = { list = {}, byPlayer = {} } -- round 5 driveable van registry
local sendStateRef -- assigned below; vehicle step pushes HUD state
local rng = Random.new(20261231)
local partCount = 0

---------------------------------------------------------------- BUILD HELPERS
-- (geometry helpers adapted from Pressure Wash v8: shade-jittered
-- textured materials, wedges, framed signs, detailed house/windows/
-- trees/bushes/fences -- procedural texture-look, zero uploaded assets.
-- OFF = build offset so site builders run in template-local coords.)

local OFF = { x = 0, z = 0 }
local function setOff(x, z) OFF.x, OFF.z = x, z end

local TEXTURED_MATS = {}
for _, m in ipairs({ "Concrete", "Asphalt", "Brick", "Wood", "WoodPlanks", "Grass",
	"Slate", "Ground", "Sand", "Marble", "Fabric", "Metal", "Rubber" }) do
	TEXTURED_MATS[Enum.Material[m]] = true
end

-- opts: name, transp, collide, query, shadow, shape, mesh ("cone"|"cylinder"), refl, noJitter
local function P(parent, size, cf, color, material, opts)
	opts = opts or {}
	if OFF.x ~= 0 or OFF.z ~= 0 then cf = CFrame.new(OFF.x, 0, OFF.z) * cf end
	local p = Instance.new(opts.wedge and "WedgePart"
		or opts.corner and "CornerWedgePart" or "Part")
	p.Name = opts.name or "Part"
	p.Size = size
	p.CFrame = cf
	-- texture pass: deterministic per-part shade jitter on natural
	-- materials so no two parts share a flat single color (procedural
	-- texture-look, zero uploaded assets). Hash from final position.
	if material and not opts.noJitter
		and (TEXTURED_MATS[material] or material == Enum.Material.SmoothPlastic) then
		local pos = cf.Position
		local h = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719) * 43758.5453
		local amp = TEXTURED_MATS[material] and 0.16 or 0.07
		local f = (1 - amp / 2) + (h - math.floor(h)) * amp
		color = Color3.new(math.clamp(color.R * f, 0, 1), math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
	end
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if opts.refl then p.Reflectance = opts.refl end
	p.Anchored = true
	p.CanCollide = opts.collide == true
	p.CanQuery = opts.query ~= false
	p.CanTouch = false
	p.Transparency = opts.transp or 0
	-- shadows default ON for real masses (contact shadows sell
	-- realism); thin overlays/speckle opt out via query=false
	-- WAVE4 shadow audit: tiny decor never casts (its shadow is
	-- invisible at gameplay distance but still costs a shadow-map
	-- draw). Real masses keep contact shadows exactly as before.
	local maxDim = math.max(size.X, size.Y, size.Z)
	local tinyDecor = maxDim < 1.0 or (size.X * size.Y * size.Z) < 0.06
	p.CastShadow = not tinyDecor and (opts.shadow == true or (opts.shadow ~= false
		and opts.query ~= false and (opts.transp or 0) < 0.5
		and maxDim >= 0.5))
	-- WAVE4 client LOD tag: only small, non-colliding, non-queryable
	-- decor (speckle/tufts/flowers/grain/cracks/edging/muntins) may
	-- fade with distance on the client. Gameplay/collision/sign/
	-- canopy/NPC parts are never tagged, so LOD can never hide
	-- anything the player interacts with or navigates by.
	if opts.query == false and opts.collide ~= true and maxDim <= 3.2
		and (opts.name or "Part") ~= "NpcPart" then
		p:SetAttribute("LODDecor", true)
	end
	-- DEEP4: client procedural EditableImage texture (brick/siding/
	-- wood/concrete/shingle/metal/grass/stucco/asphalt) as a decal on
	-- the named faces, distance-culled client-side. No parts, no
	-- asset IDs; part-line texture remains the fallback.
	if opts.tex then
		p:SetAttribute("TexKind", opts.tex)
		p:SetAttribute("TexFaces", opts.texFaces or "Back")
	else
		-- DETAIL R10 auto-tag (pizza parity): every large flat surface
		-- gets the client procedural texture by material, not just the
		-- ~50 hand-tagged call sites (garage volumes, foundations,
		-- chimneys, barn/shop side walls, patios were flat colour).
		-- Zero parts; client picks the big faces ("Auto"), nearest
		-- first under its existing cap. Signs/labels/NPCs excluded;
		-- dirt/paint masks sit proud of the face, so the texture is
		-- the clean surface revealed underneath.
		local kindByMat = {
			[Enum.Material.Brick] = "brick", [Enum.Material.WoodPlanks] = "siding",
			[Enum.Material.Wood] = "wood", [Enum.Material.Concrete] = "concrete",
			[Enum.Material.Asphalt] = "asphalt", [Enum.Material.Grass] = "grass",
			[Enum.Material.Slate] = "shingle", [Enum.Material.Marble] = "marble",
			[Enum.Material.Metal] = "metal", [Enum.Material.Ground] = "stucco",
			[Enum.Material.Granite] = "concrete", [Enum.Material.Sand] = "stucco",
		}
		local kind = kindByMat[material or Enum.Material.SmoothPlastic]
		local dims = { size.X, size.Y, size.Z }
		table.sort(dims)
		local nm = p.Name
		if kind and not opts.noTex and not opts.wedge and not opts.corner
			and not opts.shape and (opts.transp or 0) < 0.05
			and dims[3] >= 7 and dims[2] >= 2.2
			and not string.find(nm, "Sign") and not string.find(nm, "Poster")
			and not string.find(nm, "Label") and not string.find(nm, "Card")
			and not string.find(nm, "Menu") and not string.find(nm, "Npc")
			and not string.find(nm, "NPC") and not string.find(nm, "Board")
			and not string.find(nm, "Screen") then
			p:SetAttribute("TexKind", kind)
			p:SetAttribute("TexFaces", "Auto")
		end
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if opts.shape and not opts.wedge and not opts.corner then p.Shape = opts.shape end
	if opts.mesh then
		local m = Instance.new("SpecialMesh")
		m.MeshType = opts.mesh == "cone" and Enum.MeshType.Wedge --[[no cone member in MeshType; Wedge approximates it]] or Enum.MeshType.Cylinder
		m.Scale = Vector3.new(1, 1, 1)
		m.Parent = p
	end
	p.Parent = parent
	partCount += 1
	return p
end

local function box(parent, x, y, z, sx, sy, sz, color, material, yawDeg, opts)
	local cf = CFrame.new(x, y, z)
	if yawDeg and yawDeg ~= 0 then cf = cf * CFrame.Angles(0, math.rad(yawDeg), 0) end
	return P(parent, Vector3.new(sx, sy, sz), cf, color, material, opts)
end

-- procedural texture overlays: thin speckle/grain parts scattered on a
-- flat surface (template-local coords; OFF applies via box()). Deterministic
-- per seed so sites rebuild identically. Query/collide off, no shadow.
local function speckle(parent, cx, cz, w, d, y, count, colors, material, seed, sMin, sMax)
	local r = Random.new(seed)
	count = math.max(4, math.floor(count * 0.30)) -- wave2 perf: 0.38->0.30, pieces 1.45x bigger (funds shells/dressing)
	for _ = 1, count do
		local sx = r:NextNumber(sMin or 0.25, sMax or 0.8) * 1.45
		box(parent, cx + r:NextNumber(-w / 2, w / 2), y, cz + r:NextNumber(-d / 2, d / 2),
			sx, 0.05, sx * r:NextNumber(0.5, 1.4), colors[r:NextInteger(1, #colors)],
			material, r:NextNumber(0, 180), { name = "TexSpeckle", query = false })
	end
end
-- mow stripes: alternating translucent bands over a lawn rect
local function mowStripes(parent, cx, cz, w, d, y, bandW)
	local n = math.floor(w / bandW)
	for i = 0, n - 1 do
		if i % 2 == 0 then
			box(parent, cx - w / 2 + bandW * (i + 0.5), y, cz, bandW, 0.04, d,
				Color3.fromRGB(120, 190, 92), Enum.Material.Grass,
				0, { name = "MowStripe", query = false, transp = 0.35 })
		end
	end
end
-- wood grain: long thin darker streaks along X over a deck/fence-top rect
local function woodGrain(parent, cx, cz, w, d, y, count, seed)
	local r = Random.new(seed)
	for _ = 1, count do
		box(parent, cx + r:NextNumber(-w / 4, w / 4), y, cz + r:NextNumber(-d / 2, d / 2),
			r:NextNumber(w * 0.3, w * 0.8), 0.04, 0.09,
			Color3.fromRGB(96, 64, 36), Enum.Material.Wood,
			0, { name = "WoodGrain", query = false, transp = 0.25 })
	end
end

-- Part in a building's local space (front = local +Z). rx/ry/rz in degrees.
local function LP(parent, base, lx, ly, lz, sx, sy, sz, color, material, rx, ry, rz, opts)
	local cf = base * CFrame.new(lx, ly, lz)
	if rx or ry or rz then cf = cf * CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0)) end
	return P(parent, Vector3.new(sx, sy, sz), cf, color, material, opts)
end

local function model(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- WAVE4 lighting cap: every PointLight funnels through here. Cap is
-- per scene root (hub folder / one private site folder) so a future
-- dressing pass cannot quietly stack dozens of dynamic lights into
-- one view. Over-cap bulbs stay as emissive-looking glass, unlit.
local lightCounts = {}
local function pointLight(parentPart, color, brightness, range)
	local root = parentPart
	-- scene root = hub folder or one private site folder (direct
	-- child of worldRoot). Round 4 fix: stopping only at Workspace
	-- made hub + every site + JOBSTATS dry-builds share ONE counter,
	-- so after ~12 lights ever, real site lamps silently went unlit.
	while root and root.Parent and root.Parent ~= Workspace
		and root.Parent ~= worldRoot do root = root.Parent end
	local key = root or parentPart
	lightCounts[key] = (lightCounts[key] or 0) + 1
	if lightCounts[key] > (CONFIG.MaxPointLightsPerScene or 12) then return nil end
	local light = Instance.new("PointLight")
	light.Color = color; light.Brightness = brightness; light.Range = range
	light.Parent = parentPart
	return light
end


-- Sign board; yawDeg orients the board so its Front face (-Z local) points at
-- the approach: facing +Z (south) = 180, -Z = 0, +X = -90, -X = 90.
local function sign(parent, x, y, z, w, h, yawDeg, text, sub, bg, fg)
	-- v8 framed sign: dark backer, frame rails, cap rooflet -- not a
	-- floating flat board. Frame pieces share the board yaw.
	local frameC = Color3.fromRGB(52, 44, 38)
	box(parent, x, y, z, w + 0.7, h + 0.7, 0.22, frameC, Enum.Material.Wood, yawDeg,
		{ name = "SignBacker", shadow = true })
	local rad = math.rad(yawDeg or 0)
	local fx, fz = -math.sin(rad), -math.cos(rad) -- local -Z (front) in world
	box(parent, x + fx * 0.05, y + h / 2 + 0.45, z + fz * 0.05, w + 1.1, 0.45, 0.9,
		frameC, Enum.Material.Wood, yawDeg, { name = "SignCap", shadow = true })
	box(parent, x, y - h / 2 - 0.4, z, w + 0.9, 0.4, 0.6,
		frameC, Enum.Material.Wood, yawDeg, { name = "SignRail", shadow = true })
	local board = box(parent, x + fx * 0.14, y, z + fz * 0.14, w, h, 0.35, bg or Color3.fromRGB(24, 52, 84), Enum.Material.SmoothPlastic, yawDeg,
		{ name = "Sign", shadow = true })
	-- WAVE5: back battens so a sign seen from behind reads as a built
	-- board (spawn/sign backs were blank slabs in the eye renders).
	do
		local px, pz = math.cos(rad), -math.sin(rad)
		for _, t in ipairs({ -0.36, 0, 0.36 }) do
			box(parent, x - fx * 0.2 + px * w * t, y, z - fz * 0.2 + pz * w * t,
				0.38, h + 0.3, 0.16, Color3.fromRGB(96, 76, 56), Enum.Material.Wood, yawDeg,
				{ name = "Wave5SignBackBatten", query = false })
		end
		box(parent, x - fx * 0.2, y, z - fz * 0.2, w + 0.3, 0.38, 0.16,
			Color3.fromRGB(96, 76, 56), Enum.Material.Wood, yawDeg,
			{ name = "Wave5SignBackRail", query = false })
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(w * 40, h * 40)
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, sub and 0.68 or 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = fg or Color3.fromRGB(255, 255, 255)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
	if sub then
		local s = label:Clone()
		s.Position = UDim2.fromScale(0, 0.68)
		s.Size = UDim2.fromScale(1, 0.32)
		s.Text = sub
		s.Font = Enum.Font.Gotham
		s.Parent = gui
	end
	return board
end

-- Palette
local C = {
	grass = Color3.fromRGB(88, 136, 68), grassDark = Color3.fromRGB(70, 116, 58),
	asphalt = Color3.fromRGB(52, 54, 60), concrete = Color3.fromRGB(178, 180, 182),
	concreteDark = Color3.fromRGB(140, 142, 146), curb = Color3.fromRGB(200, 200, 200),
	white = Color3.fromRGB(245, 245, 242), trim = Color3.fromRGB(250, 250, 248),
	glass = Color3.fromRGB(92, 126, 148), wood = Color3.fromRGB(146, 104, 64),
	woodDark = Color3.fromRGB(104, 72, 42), trunk = Color3.fromRGB(96, 68, 44),
	leaf = Color3.fromRGB(56, 108, 58), leafDark = Color3.fromRGB(40, 86, 48),
	yellow = Color3.fromRGB(226, 182, 52), red = Color3.fromRGB(178, 52, 46),
	black = Color3.fromRGB(28, 28, 32), metal = Color3.fromRGB(150, 156, 164),
}

---------------------------------------------------------------- SCENERY BUILDERS
local function makeTree(parent, x, z, scale, pine)
	scale = scale or 1
	local t = model(parent, "Tree")
	local trunkH = (pine and 5 or 6) * scale
	local lean = rng:NextNumber(-2.5, 2.5)
	-- tapered trunk: two stacked cylinders, slight lean, root flare
	P(t, Vector3.new(trunkH * 0.62, 1.35 * scale, 1.35 * scale),
		CFrame.new(x, trunkH * 0.31, z) * CFrame.Angles(math.rad(lean), 0, math.rad(90)),
		C.trunk, Enum.Material.Wood, { name = "Trunk", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(t, Vector3.new(trunkH * 0.55, 0.85 * scale, 0.85 * scale),
		CFrame.new(x + lean * 0.06 * scale, trunkH * 0.82, z) * CFrame.Angles(math.rad(lean * 1.6), 0, math.rad(90)),
		C.trunk, Enum.Material.Wood, { name = "TrunkTop", shape = Enum.PartType.Cylinder, shadow = true })
	for i = 0, 3 do
		local a = i * math.pi / 2 + rng:NextNumber(0, 0.6)
		P(t, Vector3.new(1.5 * scale, 0.55 * scale, 0.55 * scale),
			CFrame.new(x + math.cos(a) * 0.8 * scale, 0.28 * scale, z + math.sin(a) * 0.8 * scale)
				* CFrame.Angles(0, -a, math.rad(72)),
			C.trunk, Enum.Material.Wood, { name = "RootFlare", shape = Enum.PartType.Cylinder, query = false })
	end
	-- mulch ring at the base
	P(t, Vector3.new(0.22, 4.6 * scale, 4.6 * scale),
		CFrame.new(x, 0.11, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(74, 54, 36), Enum.Material.Ground,
		{ name = "MulchRing", shape = Enum.PartType.Cylinder, query = false })
	if pine then
		for i = 0, 4 do
			local w = (7.6 - i * 1.45) * scale
			P(t, Vector3.new(w, 4.6 * scale, w),
				CFrame.new(x + rng:NextNumber(-0.3, 0.3) * scale,
					trunkH + 1.4 * scale + i * 2.5 * scale, z + rng:NextNumber(-0.3, 0.3) * scale),
				i % 2 == 0 and C.leafDark or C.leaf, Enum.Material.Grass,
				{ name = "PineTier", mesh = "cone", shadow = true, query = false })
		end
	else
		-- branches reaching into the canopy
		for i = 0, 3 do
			local a = i * math.pi / 2 + rng:NextNumber(0, 0.9)
			P(t, Vector3.new(3.6 * scale, 0.42 * scale, 0.42 * scale),
				CFrame.new(x + math.cos(a) * 1.5 * scale, trunkH + 1.1 * scale, z + math.sin(a) * 1.5 * scale)
					* CFrame.Angles(0, -a, math.rad(48)),
				C.trunk, Enum.Material.Wood, { name = "Branch", shape = Enum.PartType.Cylinder, query = false })
		end
		local greens = { C.leaf, C.leafDark, Color3.fromRGB(72, 124, 62) }
		local blobs = { { 0, 0.6, 0, 7.6 }, { 2.7, 1.7, 1.1, 5.2 }, { -2.7, 1.5, -1, 4.9 },
			{ 0.5, 3.1, -0.5, 4.7 }, { -1.6, 0.2, 2.4, 4.2 }, { 2.2, 0.1, -2.3, 4.0 },
			{ -0.6, 2.2, 2.2, 3.8 }, { 1.4, 2.6, 1.8, 3.5 } }
		for i, b in ipairs(blobs) do
			local jx, jz = rng:NextNumber(-0.4, 0.4), rng:NextNumber(-0.4, 0.4)
			P(t, Vector3.new(b[4] * scale, b[4] * 0.82 * scale, b[4] * scale),
				CFrame.new(x + (b[1] + jx) * scale, trunkH + 2.4 * scale + b[2] * scale, z + (b[3] + jz) * scale),
				greens[(i % 3) + 1], Enum.Material.Grass,
				{ name = "Canopy", shape = Enum.PartType.Ball, shadow = true, query = false })
		end
		-- DEEP4 canopy finish: sunlit highlight blobs + blossom dots
		-- so trees read modeled/vibrant, not flat green masses.
		for i = 1, 2 do
			P(t, Vector3.new(3.1 * scale, 2.4 * scale, 3.1 * scale),
				CFrame.new(x + (i == 1 and -1.7 or 1.9) * scale, trunkH + 5.6 * scale, z + 1.4 * scale),
				Color3.fromRGB(116, 196, 84), Enum.Material.Grass,
				{ name = "CanopyHighlight", shape = Enum.PartType.Ball, query = false })
		end
		for i = 1, 3 do
			local a = rng:NextNumber(0, 6.28)
			P(t, Vector3.new(0.55 * scale, 0.55 * scale, 0.55 * scale),
				CFrame.new(x + math.cos(a) * 3.4 * scale, trunkH + rng:NextNumber(2.6, 5.2) * scale,
					z + math.sin(a) * 3.4 * scale),
				i % 2 == 0 and Color3.fromRGB(255, 170, 200) or Color3.fromRGB(255, 214, 92),
				Enum.Material.SmoothPlastic,
				{ name = "BlossomDot", shape = Enum.PartType.Ball, query = false })
		end
	end
	return t
end

local function makeBush(parent, x, z, s, noFlowers)
	s = s or 1
	P(parent, Vector3.new(0.2, 3.9 * s, 3.9 * s),
		CFrame.new(x, 0.1, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(74, 54, 36), Enum.Material.Ground,
		{ name = "MulchDisc", shape = Enum.PartType.Cylinder, query = false })
	local greens = { C.leaf, C.leafDark, Color3.fromRGB(72, 124, 62) }
	local clumps = { { 0, 1.15, 0, 3.0 }, { 1.1, 0.85, 0.5, 2.2 }, { -1.1, 0.9, -0.4, 2.3 },
		{ 0.3, 1.7, -0.7, 2.0 }, { -0.4, 0.7, 1.0, 1.9 } }
	for i, c in ipairs(clumps) do
		P(parent, Vector3.new(c[4] * s, c[4] * 0.78 * s, c[4] * s),
			CFrame.new(x + c[1] * s, c[2] * s, z + c[3] * s),
			greens[(i % 3) + 1], Enum.Material.Grass,
			{ name = "Bush", shape = Enum.PartType.Ball, shadow = true })
	end
	local flowerCols = { Color3.fromRGB(214, 120, 150), Color3.fromRGB(232, 226, 200) }
	for i = 1, (noFlowers and 0 or 4) do -- wave2 perf: 7->4 flowers, bigger below
		P(parent, Vector3.new(0.42, 0.42, 0.42),
			CFrame.new(x + rng:NextNumber(-1.5, 1.5) * s, rng:NextNumber(1.2, 2.3) * s, z + rng:NextNumber(-1.5, 1.5) * s),
			flowerCols[(i % 2) + 1], Enum.Material.SmoothPlastic,
			{ name = "Flower", shape = Enum.PartType.Ball, query = false })
	end
end

local function makeHydrant(parent, x, z)
	local h = model(parent, "Hydrant")
	P(h, Vector3.new(1.5, 2.4, 1.5), CFrame.new(x, 1.2, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "Body", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(h, Vector3.new(1.1, 1.1, 1.1), CFrame.new(x, 2.7, z), C.yellow, Enum.Material.Metal,
		{ name = "Cap", shape = Enum.PartType.Ball, shadow = true })
	for _, a in ipairs({ 0, 120, 240 }) do
		local rad = math.rad(a)
		P(h, Vector3.new(1.4, 0.7, 0.7),
			CFrame.new(x + math.cos(rad) * 0.8, 1.7, z + math.sin(rad) * 0.8) * CFrame.Angles(0, -rad, 0),
			C.metal, Enum.Material.Metal, { name = "NozzleCap", shape = Enum.PartType.Cylinder })
	end
	box(h, x, 0.2, z, 2.2, 0.4, 2.2, C.concreteDark, Enum.Material.Concrete)
	return h
end

local function makeStreetlight(parent, x, z, armDirZ)
	local s = model(parent, "Streetlight")
	P(s, Vector3.new(0.55, 15, 0.55), CFrame.new(x, 7.5, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "Pole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(s, Vector3.new(3.4, 0.38, 0.38),
		CFrame.new(x, 14.9, z + armDirZ * 1.5) * CFrame.Angles(math.rad(armDirZ * 78), 0, 0),
		C.metal, Enum.Material.Metal, { name = "ArmCurve", shape = Enum.PartType.Cylinder })
	box(s, x, 15.35, z + armDirZ * 3.6, 0.38, 0.38, 2.6, C.metal, Enum.Material.Metal)
	box(s, x, 15.1, z + armDirZ * 4.7, 1.15, 0.5, 2.5, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, 0, { name = "LampHousing", shadow = true })
	box(s, x, 14.82, z + armDirZ * 4.7, 0.95, 0.14, 2.2, Color3.fromRGB(240, 232, 200), Enum.Material.Glass, 0, { name = "LampGlass", query = false })
	box(s, x, 0.5, z, 1.4, 1, 1.4, C.concreteDark, Enum.Material.Concrete)
end

-- Detailed parked car. Local front = +Z, then yawed. Length ~13, width ~6.
local function makeCar(parent, x, z, yawDeg, bodyColor, name)
	local car = model(parent, name or "Car")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	LP(car, base, 0, 1.7, 0, 6, 1.9, 13, bodyColor, Enum.Material.Metal, 0, 0, 0, { name = "Body", collide = true, shadow = true })
	LP(car, base, 0, 2.85, -0.4, 5.4, 0.5, 12.4, bodyColor, Enum.Material.Metal, 0, 0, 0, { name = "Shoulder", shadow = true })
	LP(car, base, 0, 4.0, -0.6, 5.2, 2.0, 6.4, C.glass, Enum.Material.Glass, 0, 0, 0, { name = "CabinGlass", collide = true, shadow = true, refl = 0.55 })
	-- sloped hood + trunk wedges and raked windshield/rear glass
	LP(car, base, 0, 3.15, 4.9, 5.7, 1.15, 3.6, bodyColor, Enum.Material.Metal, 0, 0, 0, { name = "Hood", wedge = true, shadow = true })
	LP(car, base, 0, 3.2, -5.3, 5.7, 1.0, 2.6, bodyColor, Enum.Material.Metal, 0, 180, 0, { name = "TrunkDeck", wedge = true, shadow = true })
	LP(car, base, 0, 4.25, 2.95, 5.0, 0.16, 2.3, C.glass, Enum.Material.Glass, -32, 0, 0, { name = "Windshield", refl = 0.55 })
	LP(car, base, 0, 4.3, -4.05, 5.0, 0.16, 2.0, C.glass, Enum.Material.Glass, 30, 0, 0, { name = "RearGlass", refl = 0.55 })
	for _, sx in ipairs({ -1, 1 }) do -- wheel-arch shadow discs + side skirt
		for _, wz in ipairs({ 4.2, -4.2 }) do
			LP(car, base, sx * 2.98, 1.35, wz, 0.16, 3.1, 3.1, Color3.fromRGB(16, 16, 18),
				Enum.Material.Rubber, 0, 0, 0, { name = "WheelArch", shape = Enum.PartType.Cylinder, query = false })
		end
		LP(car, base, sx * 3.02, 0.95, 0, 0.14, 0.55, 5.6, Color3.fromRGB(30, 30, 34),
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "SideSkirt", query = false })
	end
	LP(car, base, 0, 5.15, -0.6, 5.5, 0.35, 6.8, bodyColor, Enum.Material.Metal, 0, 0, 0, { name = "Roof", shadow = true })
	for _, sx in ipairs({ -1, 1 }) do -- pillars, mirrors, door lines, handles
		LP(car, base, sx * 2.62, 4.0, 2.4, 0.28, 2.0, 0.4, bodyColor, Enum.Material.Metal)
		LP(car, base, sx * 2.62, 4.0, -3.4, 0.28, 2.0, 0.4, bodyColor, Enum.Material.Metal)
		LP(car, base, sx * 3.25, 3.9, 2.2, 0.7, 0.6, 0.25, C.black, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Mirror" })
		LP(car, base, sx * 3.03, 2.1, 0.9, 0.08, 1.7, 0.14, C.black, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(car, base, sx * 3.03, 2.1, -2.2, 0.08, 1.7, 0.14, C.black, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(car, base, sx * 3.06, 2.75, 0.2, 0.1, 0.18, 1.0, C.metal, Enum.Material.Metal, 0, 0, 0, { query = false })
		LP(car, base, sx * 3.06, 2.75, -2.9, 0.1, 0.18, 1.0, C.metal, Enum.Material.Metal, 0, 0, 0, { query = false })
	end
	for _, wx in ipairs({ -2.9, 2.9 }) do
		for _, wz in ipairs({ 4.2, -4.2 }) do
			LP(car, base, wx, 1.25, wz, 0.9, 2.5, 2.5, C.black, Enum.Material.Rubber, 0, 0, 0,
				{ name = "Wheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			LP(car, base, wx * 1.04, 1.25, wz, 0.95, 1.3, 1.3, C.metal, Enum.Material.Metal, 0, 0, 0,
				{ name = "Hubcap", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	LP(car, base, -1.9, 2.0, 6.55, 1.7, 0.65, 0.18, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, 0, 0, 0, { name = "Headlight" })
	LP(car, base, 1.9, 2.0, 6.55, 1.7, 0.65, 0.18, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, 0, 0, 0, { name = "Headlight" })
	LP(car, base, -1.9, 2.1, -6.55, 1.7, 0.55, 0.18, Color3.fromRGB(150, 34, 32), Enum.Material.Glass, 0, 0, 0, { name = "Taillight" })
	LP(car, base, 1.9, 2.1, -6.55, 1.7, 0.55, 0.18, Color3.fromRGB(150, 34, 32), Enum.Material.Glass, 0, 0, 0, { name = "Taillight" })
	LP(car, base, 0, 1.55, 6.55, 3.2, 0.7, 0.18, C.black, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Grille" })
	LP(car, base, 0, 0.85, 6.4, 6.1, 0.6, 0.5, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "BumperF", shadow = true })
	LP(car, base, 0, 0.85, -6.4, 6.1, 0.6, 0.5, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "BumperR", shadow = true })
	LP(car, base, 0, 1.5, -6.62, 2.2, 0.9, 0.1, C.white, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Plate", query = false })
	-- DEEP4 car finish: gloss character stripe, wheel spokes, shark
	-- fin antenna, twin exhaust tips (modeled, not flat panels).
	for _, sx in ipairs({ -1, 1 }) do
		LP(car, base, sx * 3.04, 2.45, 0, 0.08, 0.22, 9.6,
			Color3.new(math.min(1, bodyColor.R * 1.45 + 0.18), math.min(1, bodyColor.G * 1.45 + 0.18),
				math.min(1, bodyColor.B * 1.45 + 0.18)),
			Enum.Material.Metal, 0, 0, 0, { name = "GlossStripe", query = false, refl = 0.35 })
		LP(car, base, sx * 1.7, 0.62, -6.75, 0.42, 0.42, 0.5, C.metal, Enum.Material.Metal,
			0, 0, 0, { name = "Exhaust", shape = Enum.PartType.Cylinder, query = false })
		for _, wz in ipairs({ 4.2, -4.2 }) do
			LP(car, base, sx * 3.42, 1.25, wz, 0.1, 1.9, 0.3, C.metal, Enum.Material.Metal,
				0, 0, 0, { name = "WheelSpoke", query = false })
			LP(car, base, sx * 3.42, 1.25, wz, 0.1, 0.3, 1.9, C.metal, Enum.Material.Metal,
				0, 0, 0, { name = "WheelSpoke", query = false })
		end
	end
	LP(car, base, 0, 5.62, -3.2, 0.16, 0.62, 1.15, bodyColor, Enum.Material.Metal, 0, 0, 0,
		{ name = "SharkFin", wedge = true, query = false })
	return car
end

local function makeMailbox(parent, x, z, yawDeg)
	local m = model(parent, "Mailbox")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	LP(m, base, 0, 1.6, 0, 0.35, 3.2, 0.35, C.woodDark, Enum.Material.Wood, 0, 0, 0, { collide = true })
	LP(m, base, 0, 3.5, 0, 1.3, 1.1, 2.4, Color3.fromRGB(40, 70, 130), Enum.Material.Metal, 0, 0, 0, { name = "Box", shadow = true })
	LP(m, base, 0, 4.15, 0, 1.3, 0.5, 2.4, Color3.fromRGB(40, 70, 130), Enum.Material.Metal, 0, 0, 0,
		{ name = "BoxTop", shape = Enum.PartType.Cylinder, shadow = true })
	LP(m, base, 0.75, 4.1, 0.9, 0.12, 1.1, 0.5, C.red, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Flag" })
end

-- Picket fence run from (x1,z1) to (x2,z2), axis-aligned.
local function makeFence(parent, x1, z1, x2, z2, color)
	local f = model(parent, "Fence")
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	for _, ry in ipairs({ 1.5, 3.4 }) do
		LP(f, base, 0, ry, 0, 0.22, 0.45, len, color or C.white, Enum.Material.Wood, 0, 0, 0, { name = "Rail", collide = true })
	end
	local n = math.floor(len / 2.1)
	for i = 0, n do
		local lz = -len / 2 + i * 2.1
		LP(f, base, 0, 2.2, lz, 0.28, 4.4, 0.85, color or C.white, Enum.Material.Wood, 0, 0, 0,
			{ name = "Picket", collide = true, shadow = true })
		LP(f, base, 0, 4.65, lz, 0.3, 0.55, 0.85, color or C.white, Enum.Material.Wood, 0, 0, 0,
			{ name = "PicketTip", mesh = "cone", query = false })
	end
	return f
end

---------------------------------------------------------------- HOUSE BUILDER
-- opts: w,d,h, wall, roof, style "siding"|"brick", garage bool, porch bool, stories
-- Local space: front faces +Z, garage on local +X side, door near local x=-w/4.
local function makeWindow(parent, base, lx, ly, lz, yawLocal, shutterColor)
	local g = model(parent, "Window")
	local wb = base * CFrame.new(lx, ly, lz) * CFrame.Angles(0, math.rad(yawLocal or 0), 0)
	LP(g, wb, 0, 0, 0, 3.4, 4.6, 0.35, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Frame", shadow = true })
	LP(g, wb, 0, 0, 0.12, 2.8, 4.0, 0.18, C.glass, Enum.Material.Glass, 0, 0, 0, { name = "Glass", transp = 0.18, refl = 0.4 })
	LP(g, wb, 0, 2.55, 0.22, 4.1, 0.5, 0.65, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Header", shadow = true })
	LP(g, wb, -1.5, -2.95, 0.18, 0.4, 0.55, 0.5, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	LP(g, wb, 1.5, -2.95, 0.18, 0.4, 0.55, 0.5, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	LP(g, wb, 0, 0, 0.24, 0.18, 4.0, 0.1, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	LP(g, wb, 0, 0, 0.24, 2.8, 0.18, 0.1, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	LP(g, wb, 0, -2.5, 0.25, 3.9, 0.35, 0.7, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Sill", shadow = true })
	-- DEEP4 modeled window dressing: gathered curtains behind the
	-- glass + a flower box under the sill (every house/deco window).
	do
		local curt = ({ Color3.fromRGB(250, 236, 210), Color3.fromRGB(214, 232, 240),
			Color3.fromRGB(248, 214, 222) })[1 + math.floor(math.abs(lx * 3 + ly * 7)) % 3]
		for _, sx in ipairs({ -1, 1 }) do
			LP(g, wb, sx * 1.08, 0, 0.06, 0.68, 3.9, 0.07, curt, Enum.Material.Fabric, 0, 0, 0,
				{ name = "Curtain", query = false })
		end
		LP(g, wb, 0, -3.08, 0.48, 3.3, 0.55, 0.85, C.woodDark, Enum.Material.Wood, 0, 0, 0,
			{ name = "FlowerBox", shadow = true })
		local blooms = { Color3.fromRGB(238, 90, 130), Color3.fromRGB(255, 196, 40),
			Color3.fromRGB(120, 200, 90) }
		for i = 1, 3 do
			LP(g, wb, -1.1 + (i - 1) * 1.1, -2.68, 0.52, 0.62, 0.55, 0.62, blooms[i],
				Enum.Material.Grass, 0, 0, 0, { name = "WindowBloom", shape = Enum.PartType.Ball, query = false })
		end
	end
	if shutterColor then
		for _, sx in ipairs({ -1, 1 }) do
			LP(g, wb, sx * 2.25, 0, 0.05, 1.0, 4.6, 0.2, shutterColor, Enum.Material.Wood, 0, 0, 0, { name = "Shutter" })
			for i = 0, 4 do -- louver slats
				LP(g, wb, sx * 2.25, -1.8 + i * 0.9, 0.18, 0.86, 0.16, 0.08,
					Color3.new(shutterColor.R * 0.72, shutterColor.G * 0.72, shutterColor.B * 0.72),
					Enum.Material.Wood, 0, 0, 0, { query = false })
			end
		end
	end
	return g
end

local function makeHouse(parent, cx, cz, yawDeg, opts)
	local w, d, h = opts.w or 30, opts.d or 26, opts.h or 13
	local wall, roofC = opts.wall, opts.roof
	local house = model(parent, opts.name or "House")
	local base = CFrame.new(cx, 0, cz) * CFrame.Angles(0, math.rad(yawDeg), 0)

	-- foundation + main volume + corner boards
	LP(house, base, 0, 0.6, 0, w + 1, 1.2, d + 1, C.concreteDark, Enum.Material.Concrete, 0, 0, 0, { name = "Foundation", collide = true })
	LP(house, base, 0, 1.28, 0, w + 1.5, 0.28, d + 1.5, C.concrete, Enum.Material.Concrete, 0, 0, 0, { name = "FoundationCap", shadow = true })
	LP(house, base, 0, h / 2 + 1, 0, w, h, d, wall, opts.style == "brick" and Enum.Material.Brick or Enum.Material.WoodPlanks,
		0, 0, 0, { name = "Walls", collide = true, shadow = true,
			tex = opts.style == "brick" and "brick" or "siding", texFaces = "Back,Front,Left,Right" })
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			LP(house, base, sx * (w / 2 - 0.1), h / 2 + 1, sz * (d / 2 - 0.1), 0.7, h, 0.7, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		end
	end
	-- siding lines / brick courses on front + both sides
	local lineColor = opts.style == "brick" and Color3.fromRGB(196, 178, 164)
		or Color3.new(wall.R * 0.82, wall.G * 0.82, wall.B * 0.82)
	local step = opts.style == "brick" and 1.25 or 1.5 -- denser courses/siding
	for y = 2.2, h, step do
		LP(house, base, 0, y, d / 2 + 0.06, w, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(house, base, -w / 2 - 0.06, y, 0, 0.1, 0.14, d, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(house, base, w / 2 + 0.06, y, 0, 0.1, 0.14, d, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	end
	if opts.style == "brick" then -- staggered vertical mortar ticks on the front
		for row = 0, 5 do
			for i = 0, math.floor(w / 3.2) do
				local lx = -w / 2 + 1.6 + i * 3.2 + (row % 2) * 1.6
				if lx < w / 2 - 0.5 then
					LP(house, base, lx, 2.8 + row * 2.2, d / 2 + 0.06, 0.14, 1.0, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
				end
			end
		end
	end

	-- roof: two slabs + shingle rows + ridge + stepped gables + gutters
	local roofH = opts.roofH or 7
	local slopeLen = math.sqrt((d / 2 + 1.6) ^ 2 + roofH ^ 2)
	local slopeAng = math.deg(math.atan2(roofH, d / 2 + 1.6))
	for _, s in ipairs({ 1, -1 }) do -- s=1 front slope
		local midY, midZ = 1 + h + roofH / 2, s * (d / 4 + 0.4)
		LP(house, base, 0, midY, midZ, w + 3, 0.55, slopeLen, roofC, Enum.Material.Slate, s * slopeAng, 0, 0,
			{ name = "RoofSlab", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
		for r = 1, 7 do -- shingle rows up the slope (denser)
			local t = r / 8
			local ry = 1 + h + roofH * t + 0.32
			local rz = s * ((d / 2 + 1.6) * (1 - t))
			LP(house, base, 0, ry, rz, w + 3, 0.16, 0.9,
				Color3.new(roofC.R * 0.8, roofC.G * 0.8, roofC.B * 0.8), Enum.Material.Slate, s * slopeAng, 0, 0, { query = false })
		end
		LP(house, base, 0, 1 + h + 0.15, s * (d / 2 + 1.55), w + 3, 0.85, 0.28, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Fascia", shadow = true })
		LP(house, base, 0, 1 + h - 0.32, s * (d / 2 + 0.8), w + 3, 0.16, 1.7, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Soffit", query = false })
		P(house, Vector3.new(w + 3, 0.55, 0.55),
			base * CFrame.new(0, 1 + h - 0.25, s * (d / 2 + 1.85)),
			C.trim, Enum.Material.Metal, { name = "Gutter", shape = Enum.PartType.Cylinder, shadow = true })
		for _, sx in ipairs({ -1, 1 }) do -- downspouts with elbow + splash block
			P(house, Vector3.new(h - 0.4, 0.42, 0.42),
				base * CFrame.new(sx * (w / 2 - 0.7), (h + 1) / 2, s * (d / 2 + 1.0)) * CFrame.Angles(0, 0, math.rad(90)),
				C.trim, Enum.Material.Metal, { name = "Downspout", shape = Enum.PartType.Cylinder })
			LP(house, base, sx * (w / 2 - 0.7), 0.35, s * (d / 2 + 1.9), 1.3, 0.5, 2.2,
				C.concrete, Enum.Material.Concrete, s * 8, 0, 0, { name = "SplashBlock", query = false })
		end
	end
	P(house, Vector3.new(w + 3.2, 0.85, 0.85),
		base * CFrame.new(0, 1 + h + roofH + 0.3, 0),
		Color3.new(roofC.R * 0.7, roofC.G * 0.7, roofC.B * 0.7), Enum.Material.Slate,
		{ name = "RidgeRoll", shape = Enum.PartType.Cylinder, shadow = true })
	for _, vx in ipairs({ -w / 4, w / 3 }) do -- roof vents: pipe + cone cap
		local vz = d / 6
		local vy = 1 + h + roofH * (1 - vz / (d / 2 + 1.6)) + 0.6
		P(house, Vector3.new(1.7, 0.55, 0.55),
			base * CFrame.new(vx, vy, vz) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "RoofVent", shape = Enum.PartType.Cylinder })
		LP(house, base, vx, vy + 1.05, vz, 1.15, 0.8, 1.15, C.metal, Enum.Material.Metal, 0, 0, 0,
			{ name = "VentCap", mesh = "cone", query = false })
	end
	for _, sx in ipairs({ -1, 1 }) do -- gable ends: two wedges, no steps
		LP(house, base, sx * (w / 2 - 0.3), 1 + h + roofH / 2, d / 4, 0.6, roofH, d / 2, wall,
			Enum.Material.WoodPlanks, 0, 180, 0, { name = "Gable", wedge = true, collide = true })
		LP(house, base, sx * (w / 2 - 0.3), 1 + h + roofH / 2, -d / 4, 0.6, roofH, d / 2, wall,
			Enum.Material.WoodPlanks, 0, 0, 0, { name = "Gable", wedge = true, collide = true })
		LP(house, base, sx * (w / 2 - 0.3), 1 + h + roofH - 0.7, 0, 0.5, 1.5, 1.5, C.trim,
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "GableVent", shape = Enum.PartType.Cylinder, query = false })
	end
	-- chimney
	LP(house, base, w / 4, 1 + h + roofH - 0.5, -d / 5, 2.4, 6, 2.4, Color3.fromRGB(150, 80, 66), Enum.Material.Brick, 0, 0, 0,
		{ name = "Chimney", collide = true, shadow = true })
	LP(house, base, w / 4, 1 + h + roofH + 2.7, -d / 5, 3.1, 0.5, 3.1, C.concrete, Enum.Material.Concrete, 0, 0, 0, { name = "ChimneyCap", shadow = true })
	P(house, Vector3.new(1.1, 1.15, 1.15),
		base * CFrame.new(w / 4, 1 + h + roofH + 3.4, -d / 5) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(120, 70, 58), Enum.Material.Brick,
		{ name = "Flue", shape = Enum.PartType.Cylinder })
	LP(house, base, w / 4, 1 + h + roofH - 2.6, -d / 5, 3.0, 0.35, 3.6, C.metal, Enum.Material.Metal,
		-slopeAng, 0, 0, { name = "Flashing", query = false })

	-- front door + frame + knob + porch light + steps
	local doorX = -w / 4
	LP(house, base, doorX, 4.6, d / 2 + 0.15, 4.4, 7.4, 0.4, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "DoorFrame" })
	LP(house, base, doorX, 4.5, d / 2 + 0.3, 3.6, 7.0, 0.35, opts.door or Color3.fromRGB(120, 40, 40), Enum.Material.Wood, 0, 0, 0,
		{ name = "Door", collide = true, shadow = true })
	LP(house, base, doorX, 6.6, d / 2 + 0.5, 2.2, 2.2, 0.15, C.glass, Enum.Material.Glass, 0, 0, 0, { transp = 0.3 })
	LP(house, base, doorX + 1.35, 4.4, d / 2 + 0.6, 0.4, 0.4, 0.4, C.yellow, Enum.Material.Metal, 0, 0, 0,
		{ name = "Knob", shape = Enum.PartType.Ball })
	for _, py in ipairs({ 2.6, 5.4 }) do -- recessed door panels
		LP(house, base, doorX, py, d / 2 + 0.52, 2.5, 2.1, 0.12,
			Color3.new((opts.door or C.red).R * 0.8, (opts.door or C.red).G * 0.8, (opts.door or C.red).B * 0.8),
			Enum.Material.Wood, 0, 0, 0, { name = "DoorPanel", query = false })
	end
	LP(house, base, doorX, 1.35, d / 2 + 0.52, 3.4, 0.8, 0.1, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "KickPlate", query = false })
	LP(house, base, doorX - 3.1, 6.4, d / 2 + 0.3, 1.1, 1.5, 0.18, C.black, Enum.Material.Metal, 0, 0, 0, { name = "HouseNumber", query = false })
	LP(house, base, doorX + 3.0, 7.35, d / 2 + 0.35, 0.85, 1.35, 0.55, Color3.fromRGB(40, 42, 46), Enum.Material.Metal, 0, 0, 0, { name = "PorchLightHousing", shadow = true })
	LP(house, base, doorX + 3.0, 7.3, d / 2 + 0.55, 0.6, 1.05, 0.3, Color3.fromRGB(246, 236, 205), Enum.Material.Glass, 0, 0, 0, { name = "PorchLight", transp = 0.25 })
	for i = 0, 2 do
		LP(house, base, doorX, 0.85 - i * 0.32, d / 2 + 1.1 + i * 1.1, 6 - i * 0.0, 0.35, 1.2, C.concrete, Enum.Material.Concrete, 0, 0, 0,
			{ name = "Step", collide = true })
	end

	-- windows: front (skip door slot), sides, upper row if tall
	local shutter = opts.shutter
	local frontXs = { -w / 2 + 4.5, w / 2 - 4.5, doorX + 8 }
	for _, lx in ipairs(frontXs) do
		if math.abs(lx - doorX) > 4 and lx < w / 2 - 2 then
			makeWindow(house, base, lx, 5.6, d / 2 + 0.1, 0, shutter)
		end
	end
	if h >= 16 then
		for _, lx in ipairs({ -w / 2 + 5, 0, w / 2 - 5 }) do
			makeWindow(house, base, lx, h - 3.4, d / 2 + 0.1, 0, shutter)
		end
	end
	for _, sz in ipairs({ -d / 4, d / 4 }) do
		makeWindow(house, base, -w / 2 - 0.1, 5.6, sz, -90, nil)
		if not opts.garage then makeWindow(house, base, w / 2 + 0.1, 5.6, sz, 90, nil) end
	end

	-- porch: deck, posts, flat roof, railing
	if opts.porch then
		local pw = w * 0.62
		LP(house, base, -w / 8, 1.05, d / 2 + 3.2, pw, 0.5, 6.4, C.wood, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "PorchDeck", collide = true, shadow = true, tex = "wood", texFaces = "Top" })
		for _, px in ipairs({ -w / 8 - pw / 2 + 0.6, -w / 8 + pw / 2 - 0.6 }) do
			P(house, Vector3.new(8.4, 0.62, 0.62),
				base * CFrame.new(px, 5.2, d / 2 + 5.9) * CFrame.Angles(0, 0, math.rad(90)),
				C.trim, Enum.Material.Wood,
				{ name = "PorchPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			LP(house, base, px, 1.55, d / 2 + 5.9, 1.15, 0.55, 1.15, C.trim, Enum.Material.Wood, 0, 0, 0, { name = "PostBase" })
			LP(house, base, px, 9.05, d / 2 + 5.9, 1.15, 0.5, 1.15, C.trim, Enum.Material.Wood, 0, 0, 0, { name = "PostCapital" })
		end
		LP(house, base, -w / 8, 0.55, d / 2 + 6.25, pw, 1.1, 0.25, C.woodDark, Enum.Material.WoodPlanks, 0, 0, 0, { name = "DeckSkirt" })
		local balusters = math.floor(pw / 1.25)
		for i = 0, balusters do
			local bx = -w / 8 - pw / 2 + 0.8 + i * 1.25
			if math.abs(bx - doorX) > 2.6 then -- gap at the steps
				P(house, Vector3.new(1.85, 0.16, 0.16),
					base * CFrame.new(bx, 2.15, d / 2 + 6.15) * CFrame.Angles(0, 0, math.rad(90)),
					C.trim, Enum.Material.Wood,
					{ name = "Baluster", shape = Enum.PartType.Cylinder, query = false })
			end
		end
		for gi = 1, 7 do -- plank grain lines on porch deck
			LP(house, base, -w / 8, 1.33, d / 2 + 0.6 + gi * 0.8, pw - 1, 0.05, 0.1,
				C.woodDark, Enum.Material.Wood, 0, 0, 0, { name = "WoodGrain", query = false, transp = 0.3 })
		end
		LP(house, base, -w / 8, 9.6, d / 2 + 3.4, pw + 1.6, 0.5, 7.4, roofC, Enum.Material.Slate, 6, 0, 0,
			{ name = "PorchRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
		LP(house, base, -w / 8 - pw / 2 + 0.3, 2.6, d / 2 + 5.9, 0.3, 0.35, 0.3, C.trim, Enum.Material.Wood)
		LP(house, base, -w / 8, 3.1, d / 2 + 6.15, pw, 0.3, 0.3, C.trim, Enum.Material.Wood, 0, 0, 0, { name = "PorchRail" })
	end

	-- attached garage on local +X: volume, panelled door, small roof
	if opts.garage then
		local gx, gw, gd, gh = w / 2 + 8.5, 17, d - 4, 10
		LP(house, base, gx, gh / 2 + 0.5, 1, gw, gh, gd, wall, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "Garage", collide = true, shadow = true, tex = "siding", texFaces = "Back,Front,Left,Right" })
		for y = 2.2, gh, 2.3 do
			LP(house, base, gx, y, 1 + gd / 2 + 0.06, gw, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		end
		-- pitched garage roof (slab pair + ridge roll + fascia), not a slab
		local gRoofH, gSlope = 3.4, math.deg(math.atan2(3.4, gd / 2 + 1.2))
		local gSlopeLen = math.sqrt((gd / 2 + 1.2) ^ 2 + gRoofH ^ 2)
		for _, gs2 in ipairs({ 1, -1 }) do
			LP(house, base, gx, gh + 0.9 + gRoofH / 2, 1 + gs2 * (gd / 4 + 0.3), gw + 2, 0.5, gSlopeLen,
				roofC, Enum.Material.Slate, gs2 * gSlope, 0, 0,
				{ name = "GarageRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
			LP(house, base, gx, gh + 0.75, 1 + gs2 * (gd / 2 + 1.35), gw + 2, 0.8, 0.26,
				C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "GarageFascia", shadow = true })
		end
		P(house, Vector3.new(gw + 2.2, 0.7, 0.7),
			base * CFrame.new(gx, gh + 0.9 + gRoofH + 0.25, 1),
			Color3.new(roofC.R * 0.7, roofC.G * 0.7, roofC.B * 0.7), Enum.Material.Slate,
			{ name = "GarageRidge", shape = Enum.PartType.Cylinder, shadow = true })
		for _, gsx in ipairs({ -1, 1 }) do -- garage gable wedges
			LP(house, base, gx + gsx * (gw / 2 - 0.3), gh + 0.9 + gRoofH / 2, 1 + gd / 4, 0.6, gRoofH, gd / 2,
				wall, Enum.Material.WoodPlanks, 0, 180, 0, { name = "GarageGable", wedge = true, collide = true })
			LP(house, base, gx + gsx * (gw / 2 - 0.3), gh + 0.9 + gRoofH / 2, 1 - gd / 4, 0.6, gRoofH, gd / 2,
				wall, Enum.Material.WoodPlanks, 0, 0, 0, { name = "GarageGable", wedge = true, collide = true })
		end
		-- garage door with panel grid + window row (dirt job surface for job 4)
		local gz = 1 + gd / 2
		LP(house, base, gx, 4.6, gz + 0.18, 13.4, 8.6, 0.35, Color3.fromRGB(226, 228, 230), Enum.Material.Metal, 0, 0, 0,
			{ name = "GarageDoor", collide = true, shadow = true, tex = "metal", texFaces = "Back" })
		for i = -1, 1 do
			LP(house, base, gx + i * 4.45, 4.6, gz + 0.4, 0.22, 8.6, 0.12, C.concreteDark, Enum.Material.Metal, 0, 0, 0, { query = false })
		end
		for i = 0, 3 do
			LP(house, base, gx, 1.6 + i * 2.15, gz + 0.4, 13.4, 0.22, 0.12, C.concreteDark, Enum.Material.Metal, 0, 0, 0, { query = false })
		end
		for i = -1, 1 do
			LP(house, base, gx + i * 4.45, 7.9, gz + 0.42, 3.2, 1.3, 0.12, C.glass, Enum.Material.Glass, 0, 0, 0, { transp = 0.35 })
		end
		for _, lx2 in ipairs({ gx - 8.2, gx + 8.2 }) do -- carriage lights
			LP(house, base, lx2, 7.6, gz + 0.45, 0.8, 1.3, 0.55, Color3.fromRGB(40, 42, 46), Enum.Material.Metal, 0, 0, 0, { name = "CarriageLight", shadow = true })
			LP(house, base, lx2, 7.55, gz + 0.68, 0.55, 1.0, 0.28, Color3.fromRGB(246, 236, 205), Enum.Material.Glass, 0, 0, 0, { transp = 0.25 })
		end
		LP(house, base, gx, 9.25, gz + 0.3, 14.6, 0.65, 0.5, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "GarageDoorHeader", shadow = true })
		LP(house, base, gx, 0.28, gz + 0.55, 13.8, 0.3, 1.1, C.concreteDark, Enum.Material.Concrete, 0, 0, 0, { name = "Threshold", query = false })
		-- driveway + expansion joints, running to the street (local +Z)
		local driveLen = opts.driveLen or 26
		LP(house, base, gx, 0.16, gz + driveLen / 2, 13, 0.32, driveLen, C.concrete, Enum.Material.Concrete, 0, 0, 0,
			{ name = "Driveway", collide = true })
		for i = 1, 4 do
			LP(house, base, gx, 0.35, gz + i * driveLen / 5, 13, 0.06, 0.35, C.concreteDark, Enum.Material.Concrete, 0, 0, 0, { query = false })
		end
		LP(house, base, gx, 0.35, gz + driveLen / 2, 0.35, 0.06, driveLen, C.concreteDark, Enum.Material.Concrete, 0, 0, 0, { query = false })
		-- v7 concrete texture: aggregate speckle + a couple of cracks
		local dr = Random.new(math.floor(cx * 10 + cz * 7 + 500))
		for _ = 1, 46 do
			LP(house, base, gx + dr:NextNumber(-6, 6), 0.36, gz + dr:NextNumber(0.5, driveLen - 0.5),
				dr:NextNumber(0.25, 0.8), 0.05, dr:NextNumber(0.25, 0.8),
				dr:NextNumber() < 0.5 and Color3.fromRGB(150, 152, 154) or Color3.fromRGB(205, 207, 209),
				Enum.Material.Concrete, 0, dr:NextNumber(0, 180), 0, { name = "TexSpeckle", query = false })
		end
		for _ = 1, 3 do
			LP(house, base, gx + dr:NextNumber(-4, 4), 0.37, gz + dr:NextNumber(3, driveLen - 3),
				0.14, 0.05, dr:NextNumber(3, 7), Color3.fromRGB(105, 107, 110),
				Enum.Material.Concrete, 0, dr:NextNumber(-35, 35), 0, { name = "Crack", query = false })
		end
	end

	-- walkway slabs from door to street
	local walkLen = opts.walkLen or 24
	for i = 0, math.floor(walkLen / 3.4) do
		LP(house, base, doorX, 0.18, d / 2 + 3 + i * 3.4, 4.4, 0.36, 3.0, C.concrete, Enum.Material.Concrete, 0, 0, 0,
			{ name = "WalkwaySlab", collide = true })
	end
	-- front mulch bed: dark soil strip, stone edging, foundation bushes
	LP(house, base, -w / 8, 0.32, d / 2 + 2.1, w * 0.78, 0.5, 3.4,
		Color3.fromRGB(74, 54, 36), Enum.Material.Ground, 0, 0, 0, { name = "MulchBed", query = false })
	local stoneR = Random.new(math.floor(cx * 3 + cz * 11 + 77))
	for i = 0, math.floor(w * 0.78 / 1.7) do
		local sx2 = -w / 8 - w * 0.39 + i * 1.7
		local ss = stoneR:NextNumber(0.75, 1.15)
		LP(house, base, sx2, 0.42, d / 2 + 3.95, ss, ss * 0.62, ss * 0.8,
			Color3.fromRGB(138, 134, 128), Enum.Material.Slate, 0, stoneR:NextNumber(0, 180), 0,
			{ name = "EdgingStone", shape = Enum.PartType.Ball, query = false })
	end
	-- AC unit + hose bib detail on the side
	LP(house, base, -w / 2 - 1.6, 1.5, -d / 4, 3, 3, 3, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "ACUnit", collide = true, shadow = true })
	P(house, Vector3.new(2.2, 0.25, 2.2), base * CFrame.new(-w / 2 - 1.6, 3.1, -d / 4) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "ACFan", shape = Enum.PartType.Cylinder, query = false })
	return house
end

-- v8 blob hedge: opaque core (collide) + overlapping squashed canopy
-- balls along the top/front. Replaces the flat transparent green
-- walls -- the single most blocky offender in v7 renders.
local function hedgeRun(parent, x1, z1, x2, z2, height)
	height = height or 6
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	box(parent, (x1 + x2) / 2, height / 2, (z1 + z2) / 2, 1.6, height, len,
		C.leafDark, Enum.Material.Grass, yaw, { name = "HedgeCore", collide = true })
	local greens = { C.leaf, C.leafDark, Color3.fromRGB(72, 124, 62), Color3.fromRGB(48, 96, 52) }
	local dirX, dirZ = (x2 - x1) / len, (z2 - z1) / len
	local perpX, perpZ = -dirZ, dirX
	local n = math.max(1, math.floor(len / 8.6)) -- wave2 perf: 7.6->8.6, bigger blobs below
	for row = 0, 1 do
		for i = 0, n do
			local t = (i + row * 0.5) / (n + 0.5)
			if t <= 1 then
				local off = (row == 0 and -0.9 or 0.9) + rng:NextNumber(-0.5, 0.5)
				local hx = x1 + (x2 - x1) * t + perpX * off + rng:NextNumber(-0.8, 0.8)
				local hz = z1 + (z2 - z1) * t + perpZ * off + rng:NextNumber(-0.8, 0.8)
				local s = rng:NextNumber(5.9, 9.1)
				P(parent, Vector3.new(s, s * rng:NextNumber(0.62, 0.92), s * rng:NextNumber(0.75, 1.0)),
					CFrame.new(hx, height - 1.1 + rng:NextNumber(-0.9, 1.0), hz),
					greens[rng:NextInteger(1, 4)], Enum.Material.Grass,
					{ name = "HedgeBlob", shape = Enum.PartType.Ball, shadow = true, query = false })
			end
		end
	end
end

-- grass tufts: small cone clusters breaking hard lawn/concrete edges
local function grassTufts(parent, x1, z1, x2, z2, count, seed)
	local r = Random.new(seed or 4242)
	local greens = { Color3.fromRGB(74, 128, 60), Color3.fromRGB(96, 146, 70), Color3.fromRGB(62, 112, 54) }
	for _ = 1, math.max(2, math.floor(count * 0.6)) do -- wave2 perf: 0.7->0.6, taller tufts
		local t = r:NextNumber()
		local x = x1 + (x2 - x1) * t + r:NextNumber(-0.7, 0.7)
		local z = z1 + (z2 - z1) * t + r:NextNumber(-0.7, 0.7)
		local h = r:NextNumber(0.85, 1.6)
		P(parent, Vector3.new(r:NextNumber(0.7, 1.15), h, r:NextNumber(0.7, 1.15)),
			CFrame.new(x, h / 2, z) * CFrame.Angles(r:NextNumber(-0.14, 0.14), r:NextNumber(0, 3.14), r:NextNumber(-0.14, 0.14)),
			greens[r:NextInteger(1, 3)], Enum.Material.Grass,
			{ name = "GrassTuft", mesh = "cone", query = false })
	end
end

---------------------------------------------------------------- INTERACTABLES
-- ProximityPrompt helper. Server validates HRP distance <= 16 on trigger
-- (prompt itself shows at 11). Headless stub note: the mock runtime's
-- Instance proxy has no "Triggered" event, so the connect is guarded --
-- prompts still build headless, handlers just never fire there.


---------------------------------------------------------------- INTERACTABLES
-- Controls standard (Bobby): core verb = Left Mouse hold-drag; every
-- prompt = hold E (tap on mobile). Teleport prompts (climb, leave,
-- shop) hold longer (0.45-0.5s) so a stray tap never moves you.
local function addPrompt(anchor, actionText, objectText, handler, holdSeconds)
	local owner = currentSiteOwner
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = actionText
	pr.ObjectText = objectText
	pr.HoldDuration = holdSeconds or 0.3
	pr.MaxActivationDistance = 11
	pr.RequiresLineOfSight = false
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pcall(function() pr.ClickablePrompt = true end)
	pr.Parent = anchor
	if pr.Triggered then
		pr.Triggered:Connect(function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root and (root.Position - anchor.Position).Magnitude <= 17 then
				-- Van is parked decoration: no seated-driver prompt guard.
				if owner and player ~= owner then
					local pd = playerData[player]
					local shared = pd and pd.instance and pd.instance.members
						and pd.instance.members[player] and pd.instance.members[owner]
					if not shared then
						if toast then toast(player, "This is someone else's private job site.") end
						return
					end
				end
				handler(player)
			end
		end)
	end
	return pr
end

local function promptAnchor(parent, x, y, z, name)
	return P(parent, Vector3.new(1, 1, 1), CFrame.new(x, y, z), C.white,
		Enum.Material.SmoothPlastic, { name = name or "PromptAnchor", transp = 1, query = false })
end

local function teleportPlayer(player, pos, lookPos)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) -- DEEP6 anti-fling
	pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
	if lookPos then
		root.CFrame = CFrame.lookAt(pos, Vector3.new(lookPos.X, pos.Y, lookPos.Z))
	else
		root.CFrame = CFrame.new(pos)
	end
end

---------------------------------------------------------------- PAINT PROPS
-- Open paint can: metal body, rim, glossy paint surface in a color,
-- label band, handle arc (3 thin cylinders), drips down the side.
local function paintCan(parent, x, y, z, colorId, scale)
	scale = scale or 1
	local m = model(parent, "PaintCan")
	local bodyC = Color3.fromRGB(196, 198, 202)
	P(m, Vector3.new(1.5 * scale, 1.5 * scale, 1.5 * scale),
		CFrame.new(x, y + 0.75 * scale, z) * CFrame.Angles(0, 0, math.rad(90)),
		bodyC, Enum.Material.Metal, { name = "CanBody", shape = Enum.PartType.Cylinder, shadow = true })
	P(m, Vector3.new(0.18 * scale, 1.34 * scale, 1.34 * scale),
		CFrame.new(x, y + 1.46 * scale, z) * CFrame.Angles(0, 0, math.rad(90)),
		color3(colorId), Enum.Material.SmoothPlastic,
		{ name = "CanPaint", shape = Enum.PartType.Cylinder, refl = 0.35, query = false })
	P(m, Vector3.new(0.9 * scale, 1.56 * scale, 1.56 * scale),
		CFrame.new(x, y + 0.78 * scale, z) * CFrame.Angles(0, 0, math.rad(90)),
		color3(colorId), Enum.Material.SmoothPlastic,
		{ name = "CanLabel", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 0 do -- wave2 perf: 3 drips->1 (cans were 6 parts each, 121 hub cans)
		local a = i * 2.1 + 0.6
		box(m, x + math.cos(a) * 0.79 * scale, y + (1.05 - i * 0.14) * scale,
			z + math.sin(a) * 0.79 * scale, 0.16 * scale, 0.75 * scale, 0.16 * scale,
			color3(colorId), Enum.Material.SmoothPlastic, 0, { query = false, refl = 0.2 })
	end
	return m
end

-- Roller tray on a drop cloth: sloped ribbed ramp, paint pool, roller
-- resting in it, stir stick, spare cans. Returns tray world pos.
local function paintTrayStation(parent, x, z, yawDeg, bodyColorId, trimColorId, onDip)
	local m = model(parent, "TrayStation")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	-- canvas drop cloth: layered, wrinkled edges, paint splatters
	LP(m, base, 0, 0.09, 0, 11, 0.16, 8, Color3.fromRGB(214, 206, 188), Enum.Material.Fabric,
		0, 0, 0, { name = "DropCloth", collide = true })
	LP(m, base, 0.4, 0.2, 0.3, 9.6, 0.1, 6.8, Color3.fromRGB(224, 216, 198), Enum.Material.Fabric,
		0, 3, 0, { name = "DropClothTop", query = false })
	for i = 1, 14 do
		local r = Random.new(700 + i)
		LP(m, base, r:NextNumber(-4.6, 4.6), 0.27, r:NextNumber(-3.2, 3.2),
			r:NextNumber(0.3, 0.9), 0.05, r:NextNumber(0.3, 0.9),
			color3(i % 3 == 0 and trimColorId or bodyColorId), Enum.Material.SmoothPlastic,
			0, r:NextNumber(0, 180), 0, { name = "Splatter", query = false, refl = 0.25 })
	end
	-- tray: walls, sloped ribbed ramp, paint pool
	local trayC = Color3.fromRGB(58, 62, 68)
	LP(m, base, 0, 0.55, 0, 4.6, 0.9, 6.4, trayC, Enum.Material.Metal, 0, 0, 0,
		{ name = "Tray", collide = true, shadow = true })
	LP(m, base, 0, 0.98, -1.7, 4.0, 0.22, 2.6, color3(bodyColorId), Enum.Material.SmoothPlastic,
		0, 0, 0, { name = "TrayPaint", refl = 0.4, query = false })
	for i = 0, 5 do -- ribs on the ramp
		LP(m, base, 0, 0.82 + i * 0.09, 0.1 + i * 0.48, 4.0, 0.12, 0.2,
			Color3.fromRGB(84, 90, 98), Enum.Material.Metal, -11, 0, 0, { query = false })
	end
	-- resting roller: sleeve in body color, frame arms, handle
	P(m, Vector3.new(2.4, 0.85, 0.85), base * CFrame.new(0, 1.35, -1.7),
		color3(bodyColorId), Enum.Material.Fabric, { name = "RestRoller", shape = Enum.PartType.Cylinder, shadow = true })
	LP(m, base, 1.45, 1.3, -0.4, 0.16, 0.16, 2.8, C.metal, Enum.Material.Metal, 0, 0, 0, { query = false })
	LP(m, base, 0.7, 1.15, 1.6, 0.16, 0.16, 1.8, C.metal, Enum.Material.Metal, 0, 38, 0, { query = false })
	P(m, Vector3.new(1.9, 0.5, 0.5), base * CFrame.new(0, 1.05, 2.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "RollerHandle", shape = Enum.PartType.Cylinder })
	paintCan(m, 3.6, 0.25, -2.2, bodyColorId, 1.15)
	paintCan(m, 3.9, 0.25, 0.6, trimColorId, 0.95)
	paintCan(m, -3.8, 0.25, -1.4, bodyColorId, 0.9)
	-- ROUND 6 verb dressing: drip mat with splatters, can lids, rag
	LP(m, base, 0, 0.09, 0.4, 8.6, 0.1, 6.4, Color3.fromRGB(120, 104, 84),
		Enum.Material.Fabric, 0, 0, 0, { name = "R6DripMat", query = false })
	for i = 0, 5 do
		P(m, Vector3.new(0.75, 0.75, 0.08),
			base * CFrame.new(-3 + i * 1.25, 0.17, 2.2 - (i % 2) * 3.6)
				* CFrame.Angles(math.rad(90), 0, i * 0.9),
			color3(i % 2 == 0 and bodyColorId or trimColorId), Enum.Material.SmoothPlastic,
			{ name = "R6TraySplatter", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
	end
	for _, lp in ipairs({ { 2.6, 1.9, bodyColorId }, { -2.9, -2.6, trimColorId } }) do
		P(m, Vector3.new(1.25, 1.25, 0.16),
			base * CFrame.new(lp[1], 0.2, lp[2]) * CFrame.Angles(math.rad(90), 0, 0),
			C.metal, Enum.Material.Metal,
			{ name = "R6CanLid", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.8, 0.8, 0.1),
			base * CFrame.new(lp[1], 0.3, lp[2]) * CFrame.Angles(math.rad(90), 0, 0),
			color3(lp[3]), Enum.Material.SmoothPlastic,
			{ name = "R6LidPaint", shape = Enum.PartType.Cylinder, query = false })
	end
	LP(m, base, -3.4, 0.32, 2.4, 1.7, 0.32, 1.3, Color3.fromRGB(226, 220, 204),
		Enum.Material.Fabric, 0, 18, 0, { name = "R6Rag", query = false })
	-- stir stick leaning on tray
	LP(m, base, -2.2, 0.8, 1.8, 0.35, 2.6, 0.1, C.wood, Enum.Material.Wood, 24, 0, 12, { query = false })
	local anchor = promptAnchor(m, x, 2.2, z, "TrayAnchor")
	if onDip then addPrompt(anchor, "Dip roller / brush", "Paint tray", onDip) end
	local wp = base.Position + Vector3.new(OFF.x, 0, OFF.z)
	return Vector3.new(wp.X, 1, wp.Z)
end

-- Extension ladder leaning on a wall + climb prompt (teleport up/down).
local function ladder(parent, x, z, yawDeg, height, topPos)
	local m = model(parent, "Ladder")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local lean = 13
	for _, sx in ipairs({ -1, 1 }) do
		LP(m, base, sx * 0.85, height / 2, -math.sin(math.rad(lean)) * height / 2,
			0.28, height + 2, 0.5, Color3.fromRGB(176, 180, 186), Enum.Material.Metal,
			lean, 0, 0, { name = "LadderRail", shadow = true })
	end
	local rungs = math.floor(height / 1.35)
	for i = 1, rungs do
		local t = i / (rungs + 0.5)
		P(m, Vector3.new(1.7, 0.22, 0.22),
			base * CFrame.new(0, height * t, -math.sin(math.rad(lean)) * height * t),
			Color3.fromRGB(150, 154, 160), Enum.Material.Metal,
			{ name = "LadderRung", shape = Enum.PartType.Cylinder, query = false })
	end
	LP(m, base, 0, height - 0.6, -math.sin(math.rad(lean)) * height + 0.4,
		2.2, 0.3, 1.1, C.wood, Enum.Material.Wood, 0, 0, 0, { name = "LadderShelf", query = false })
	paintCan(m, x, height - 0.4, z - math.sin(math.rad(lean)) * height + 0.4, "white", 0.7)
	local anchor = promptAnchor(m, x, 2.4, z, "LadderAnchor")
	local ox, oz = OFF.x, OFF.z
	addPrompt(anchor, "Climb ladder", "Extension ladder", function(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root.Position.Y > height * 0.55 then
			teleportPlayer(player, Vector3.new(x + ox, 3.4, z + oz + 3))
		else
			teleportPlayer(player, Vector3.new(topPos.X + ox, topPos.Y, topPos.Z + oz),
				Vector3.new(x + ox, topPos.Y, z + oz))
		end
		if toast then toast(player, "On the ladder -- upper walls in reach. Hold E again to climb down.") end
	end, 0.45)
	return m
end

-- Rolling scaffold tower: tube frame, X braces, plank deck, casters,
-- guard rails, paint shelf. Deck is walkable (collide).
local function scaffold(parent, x, z, yawDeg, deckH)
	local m = model(parent, "Scaffold")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local tube = Color3.fromRGB(172, 176, 182)
	local W, D = 7.5, 4.2
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			P(m, Vector3.new(deckH + 3.4, 0.34, 0.34),
				base * CFrame.new(sx * W / 2, (deckH + 3.4) / 2, sz * D / 2) * CFrame.Angles(0, 0, math.rad(90)),
				tube, Enum.Material.Metal, { name = "ScaffoldPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			P(m, Vector3.new(0.85, 0.85, 0.5),
				base * CFrame.new(sx * W / 2, 0.45, sz * D / 2),
				C.black, Enum.Material.Rubber, { name = "Caster", shape = Enum.PartType.Cylinder })
		end
	end
	for _, ly in ipairs({ 2.2, deckH * 0.55, deckH - 0.4 }) do
		for _, sz in ipairs({ -1, 1 }) do
			P(m, Vector3.new(W, 0.26, 0.26), base * CFrame.new(0, ly, sz * D / 2),
				tube, Enum.Material.Metal, { name = "ScaffoldBar", shape = Enum.PartType.Cylinder, query = false })
		end
		for _, sx in ipairs({ -1, 1 }) do
			P(m, Vector3.new(0.26, 0.26, D), base * CFrame.new(sx * W / 2, ly, 0),
				tube, Enum.Material.Metal, { name = "ScaffoldBar", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- X braces front/back
	local diag = math.sqrt(W * W + (deckH - 2) ^ 2)
	local ang = math.deg(math.atan2(deckH - 2, W))
	for _, sz in ipairs({ -1, 1 }) do
		for _, s in ipairs({ 1, -1 }) do
			LP(m, base, 0, deckH / 2 + 0.6, sz * D / 2, diag, 0.18, 0.18,
				Color3.fromRGB(140, 146, 152), Enum.Material.Metal, 0, 0, s * ang, { query = false })
		end
	end
	-- plank deck with gaps + toe boards + guard rails
	for i = 0, 3 do
		LP(m, base, 0, deckH, -D / 2 + 0.6 + i * 1.05, W + 0.6, 0.32, 0.95,
			i % 2 == 0 and C.wood or Color3.fromRGB(158, 118, 76), Enum.Material.WoodPlanks,
			0, 0, 0, { name = "ScaffoldDeck", collide = true, shadow = true })
	end
	for _, sz in ipairs({ -1, 1 }) do
		LP(m, base, 0, deckH + 0.55, sz * (D / 2 + 0.1), W + 0.6, 0.8, 0.16, C.wood,
			Enum.Material.Wood, 0, 0, 0, { query = false })
		P(m, Vector3.new(W, 0.22, 0.22), base * CFrame.new(0, deckH + 3.2, sz * D / 2),
			tube, Enum.Material.Metal, { name = "GuardRail", shape = Enum.PartType.Cylinder, query = false })
	end
	local anchor = promptAnchor(m, x, 2.4, z, "ScaffoldAnchor")
	local ox, oz = OFF.x, OFF.z
	addPrompt(anchor, "Climb scaffold", "Rolling scaffold", function(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root.Position.Y > deckH * 0.6 then
			teleportPlayer(player, Vector3.new(x + ox, 3.4, z + oz + D))
		else
			teleportPlayer(player, Vector3.new(x + ox, deckH + 3.6, z + oz))
		end
		if toast then toast(player, "On the scaffold deck. Hold E at the base to climb down.") end
	end, 0.45)
	return m
end

-- Blue painter's tape strips around a rectangle (window/door edge).
-- Returns parts so taping can reveal them.
local function tapeRect(parent, cx, cy, cz, w, h, nx, nz)
	local parts = {}
	local tapeC = Color3.fromRGB(64, 110, 196)
	local function strip(x, y, z, sx, sy, sz)
		local p = box(parent, x, y, z, sx, sy, sz, tapeC, Enum.Material.SmoothPlastic, 0,
			{ name = "TapeStrip", query = false, transp = 1 })
		table.insert(parts, p)
	end
	local ox, oz = nx * 0.32, nz * 0.32
	if nz ~= 0 then
		strip(cx, cy + h / 2, cz + oz, w + 0.5, 0.55, 0.12)
		strip(cx, cy - h / 2, cz + oz, w + 0.5, 0.55, 0.12)
		strip(cx - w / 2, cy, cz + oz, 0.55, h, 0.12)
		strip(cx + w / 2, cy, cz + oz, 0.55, h, 0.12)
	else
		strip(cx + ox, cy + h / 2, cz, 0.12, 0.55, w + 0.5)
		strip(cx + ox, cy - h / 2, cz, 0.12, 0.55, w + 0.5)
		strip(cx + ox, cy, cz - w / 2, 0.12, h, 0.55)
		strip(cx + ox, cy, cz + w / 2, 0.12, h, 0.55)
	end
	return parts
end

-- Siding shadow-lines proud of a paintable wall plane: fresh paint
-- goes UNDER these, so siding relief survives painting (no flat slab).
local function sidingLines(parent, cx, cy, cz, w, h, nx, nz, oldColor)
	local lineC = Color3.new(oldColor.R * 0.78, oldColor.G * 0.78, oldColor.B * 0.78)
	local y = cy - h / 2 + 0.75
	while y < cy + h / 2 - 0.3 do
		if nz ~= 0 then
			box(parent, cx, y, cz + nz * 0.14, w, 0.16, 0.1, lineC, Enum.Material.SmoothPlastic, 0,
				{ name = "SidingLine", query = false })
		else
			box(parent, cx + nx * 0.14, y, cz, 0.1, 0.16, w, lineC, Enum.Material.SmoothPlastic, 0,
				{ name = "SidingLine", query = false })
		end
		y += 1.5
	end
end


---------------------------------------------------------------- JOB DEFS
-- body/trim = customer order colors. oldBody/oldTrim = faded existing
-- paint the new coat covers. Areas tuned in duration_sim.py.
local JOB_DEFS = {
	{ id = "quick_fence", tier = "quick", name = "Backyard Fence", pay = 650, level = 1,
		body = "sage", trim = "white", oldBody = { 168, 158, 142 }, finishPct = 86, estMinutes = 6,
		desc = "Long plank fence + posts. Roller the boards, brush the posts/caps." },
	{ id = "quick_shed", tier = "quick", name = "Garden Shed", pay = 800, level = 1,
		body = "brick_red", trim = "cream", oldBody = { 150, 140, 128 }, finishPct = 86, estMinutes = 6,
		desc = "All four shed walls + door/trim. Ladder for the gable band." },
	{ id = "quick_room", tier = "quick", name = "Living Room Wall", pay = 900, level = 1,
		body = "slate_blue", trim = "white", oldBody = { 206, 198, 182 }, finishPct = 88, estMinutes = 6.5,
		desc = "Interior accent wall, wainscot + window/door trim in white." },
	{ id = "quick_garage", tier = "quick", name = "Garage Door + Front", pay = 1050, level = 1,
		body = "charcoal", trim = "butter", oldBody = { 172, 170, 164 }, finishPct = 86, estMinutes = 6.5,
		desc = "Double garage door panels + front wall, butter frame trim." },
	{ id = "maple_house", tier = "big", name = "Maple Street House", pay = 5200, level = 1,
		body = "sage", trim = "white", oldBody = { 196, 188, 168 }, finishPct = 88, estMinutes = 29,
		desc = "Whole two-story house: every wall + all trim. Scaffold job." },
	{ id = "teal_cottage", tier = "big", name = "Teal Cottage", pay = 6800, level = 3,
		body = "teal", trim = "cream", oldBody = { 188, 176, 160 }, finishPct = 88, estMinutes = 31,
		desc = "Big cottage + attached garage, porch, gables. Two scaffolds." },
	{ id = "navy_farmhouse", tier = "big", name = "Navy Farmhouse", pay = 9000, level = 5,
		body = "navy", trim = "white", oldBody = { 202, 196, 184 }, finishPct = 88, estMinutes = 37,
		desc = "The big one: tall farmhouse, garage wing, wrap porch trim." },
}
local JOB_BY_ID = {}
for _, j in ipairs(JOB_DEFS) do
	if CONFIG.EnabledTiers[j.tier] then JOB_BY_ID[j.id] = j end
end

-- Surface registration: axis-aligned rectangle. nx/nz = outward normal.
local function addSurf(ctx, cx, cy, cz, w, h, nx, nz, zone, colorId, name)
	local s = { cx = cx, cy = cy, cz = cz, w = w, h = h, nx = nx, nz = nz,
		zone = zone, colorId = colorId, name = name or zone }
	table.insert(ctx.surfaces, s)
	return s
end

-- Round 4 BONUS surfaces: paintable interior accent walls that are
-- NOT job surfaces -- no coverage nodes, no percent, no save entry,
-- any loaded color counts as free paint. They ride PaintInit after
-- the real surfaces (flagged bonus) purely so the client builds a
-- mask for them; node indices/%/exact-resume are untouched.
local function addBonusSurf(ctx, cx, cy, cz, w, h, nx, nz, name)
	ctx.bonusSurfaces = ctx.bonusSurfaces or {}
	local s = { cx = cx, cy = cy, cz = cz, w = w, h = h, nx = nx, nz = nz,
		zone = "bonus", colorId = nil, name = name or "Accent wall", bonus = true }
	table.insert(ctx.bonusSurfaces, s)
	return s
end

local function lotGround(parent, w, d, seed)
	local g = model(parent, "Lot")
	-- DEEP4: ground in <=65-stud tiles so the client grass texture
	-- (blades/patches) stays crisp instead of one stretched decal.
	local nx, nz = math.max(1, math.ceil(w / 65)), math.max(1, math.ceil(d / 65))
	for ix = 0, nx - 1 do
		for iz = 0, nz - 1 do
			box(g, -w / 2 + w * (ix + 0.5) / nx, -0.5, -d / 2 + d * (iz + 0.5) / nz,
				w / nx, 1, d / nz, C.grass, Enum.Material.Grass, 0,
				{ name = "Ground", collide = true, shadow = false, tex = "grass", texFaces = "Top" })
		end
	end
	mowStripes(g, 0, 0, w, d, 0.03, 9)
	speckle(g, 0, 0, w - 6, d - 6, 0.05, 130,
		{ Color3.fromRGB(74, 128, 60), Color3.fromRGB(104, 152, 76), Color3.fromRGB(120, 128, 70) },
		Enum.Material.Grass, seed or 11, 0.3, 0.9)
	grassTufts(g, -w / 2 + 3, -d / 2 + 3, w / 2 - 3, -d / 2 + 3, 26, (seed or 11) + 1)
	grassTufts(g, -w / 2 + 3, d / 2 - 3, w / 2 - 3, d / 2 - 3, 26, (seed or 11) + 2)
	return g
end

local function driveway(parent, x, z, w, len)
	local m = model(parent, "Driveway")
	box(m, x, 0.06, z, w, 0.22, len, C.concrete, Enum.Material.Concrete, 0,
		{ name = "DrivewaySlab", collide = true, tex = "concrete", texFaces = "Top" })
	for i = 1, math.floor(len / 9) do
		box(m, x, 0.19, z - len / 2 + i * 9, w, 0.05, 0.28, C.concreteDark,
			Enum.Material.Concrete, 0, { query = false })
	end
	box(m, x, 0.19, z, 0.28, 0.05, len, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	speckle(m, x, z, w - 2, len - 2, 0.2, 40,
		{ Color3.fromRGB(160, 162, 164), Color3.fromRGB(196, 198, 200) },
		Enum.Material.Concrete, 31, 0.3, 0.8)
	return m
end

-- Paintable house walls + trim over a makeHouse volume at (cx,cz) yaw 0.
-- Returns tape rects for front windows/door.
local function housePaintSurfaces(ctx, parent, cx, cz, w, d, h, job, garage)
	local old = Color3.fromRGB(job.oldBody[1], job.oldBody[2], job.oldBody[3])
	local cy = 1 + h / 2
	-- body walls (front/back/left/right), plane just proud of siding
	addSurf(ctx, cx, cy, cz + d / 2 + 0.12, w - 1, h - 0.6, 0, 1, "body", job.body, "Front wall")
	addSurf(ctx, cx, cy, cz - d / 2 - 0.12, w - 1, h - 0.6, 0, -1, "body", job.body, "Back wall")
	addSurf(ctx, cx - w / 2 - 0.12, cy, cz, d - 1, h - 0.6, -1, 0, "body", job.body, "Left wall")
	if not garage then
		addSurf(ctx, cx + w / 2 + 0.12, cy, cz, d - 1, h - 0.6, 1, 0, "body", job.body, "Right wall")
	else
		-- garage wing: front + right + back walls (gh=10, gw=17, gd=d-4)
		local gx, gw, gd, gh = cx + w / 2 + 8.5, 17, d - 4, 10
		addSurf(ctx, gx, 0.5 + gh / 2, cz + 1 + gd / 2 + 0.12, gw - 0.6, gh - 0.4, 0, 1, "body", job.body, "Garage front")
		addSurf(ctx, gx + gw / 2 + 0.12, 0.5 + gh / 2, cz + 1, gd - 0.6, gh - 0.4, 1, 0, "body", job.body, "Garage side")
		addSurf(ctx, gx, 0.5 + gh / 2, cz + 1 - gd / 2 - 0.12, gw - 0.6, gh - 0.4, 0, -1, "body", job.body, "Garage back")
		addSurf(ctx, cx + w / 2 + 0.12, 1 + gh + (h - gh) / 2, cz, d - 1, h - gh - 0.6, 1, 0, "body", job.body, "Right wall upper")
	end
	-- gable bands (rect approx of triangle, brush/roller both ok: body)
	addSurf(ctx, cx - w / 2 - 0.45, 1 + h + 2.2, cz, d * 0.52, 4.4, -1, 0, "body", job.body, "Left gable")
	addSurf(ctx, cx + w / 2 + 0.45, 1 + h + 2.2, cz, d * 0.52, 4.4, 1, 0, "body", job.body, "Right gable")
	-- trim: fascia bands front/back + corner boards + door frame
	addSurf(ctx, cx, 1 + h + 0.15, cz + d / 2 + 1.72, w + 2.6, 0.95, 0, 1, "trim", job.trim, "Front fascia")
	addSurf(ctx, cx, 1 + h + 0.15, cz - d / 2 - 1.72, w + 2.6, 0.95, 0, -1, "trim", job.trim, "Back fascia")
	for _, sx in ipairs({ -1, 1 }) do
		addSurf(ctx, cx + sx * (w / 2 - 0.1), cy, cz + d / 2 + 0.3, 1.1, h - 0.6, 0, 1, "trim", job.trim, "Corner board")
		addSurf(ctx, cx + sx * (w / 2 - 0.1), cy, cz - d / 2 - 0.3, 1.1, h - 0.6, 0, -1, "trim", job.trim, "Corner board")
	end
	addSurf(ctx, cx - w / 4, 4.6, cz + d / 2 + 0.42, 4.6, 7.6, 0, 1, "trim", job.trim, "Door frame")
	-- Round 2: window-frame trim is real brush work on big houses
	-- (was: trim = fascia/corner/door only, brush phase felt thin).
	-- Narrow strips use the roller-preference rule, so rolling the
	-- body past a window does not eat sloppy marks.
	if h >= 14 then
		for _, fz in ipairs({ 1, -1 }) do
			for _, lx in ipairs({ -w / 2 + 4.5, w / 2 - 4.5 }) do
				local wz = cz + fz * (d / 2 + 0.42)
				addSurf(ctx, cx + lx - 2.55, 5.6, wz, 0.7, 5.6, 0, fz, "trim", job.trim, "Window frame")
				addSurf(ctx, cx + lx + 2.55, 5.6, wz, 0.7, 5.6, 0, fz, "trim", job.trim, "Window frame")
				addSurf(ctx, cx + lx, 8.75, wz, 5.8, 0.7, 0, fz, "trim", job.trim, "Window header")
				addSurf(ctx, cx + lx, 2.45, wz, 5.8, 0.7, 0, fz, "trim", job.trim, "Window sill")
			end
		end
	end
	-- siding relief over body planes
	sidingLines(parent, cx, cy, cz + d / 2 + 0.12, w - 1, h - 0.6, 0, 1, old)
	sidingLines(parent, cx, cy, cz - d / 2 - 0.12, w - 1, h - 0.6, 0, -1, old)
	sidingLines(parent, cx - w / 2 - 0.12, cy, cz, d - 1, h - 0.6, -1, 0, old)
	if not garage then sidingLines(parent, cx + w / 2 + 0.12, cy, cz, d - 1, h - 0.6, 1, 0, old) end
	-- tape rects: front windows + door
	local tape = {}
	for _, lx in ipairs({ -w / 2 + 4.5, w / 2 - 4.5 }) do
		for _, p in ipairs(tapeRect(parent, cx + lx, 5.6, cz + d / 2 + 0.35, 4.4, 5.6, 0, 1)) do
			table.insert(tape, p)
		end
	end
	for _, p in ipairs(tapeRect(parent, cx - w / 4, 4.6, cz + d / 2 + 0.55, 4.8, 7.8, 0, 1)) do
		table.insert(tape, p)
	end
	return tape
end

local function siteSignAndTray(ctx, parent, job, signX, signZ, trayX, trayZ, onDip)
	sign(parent, signX, 5.2, signZ, 13, 4.6, 180,
		job.name, "Body: " .. PALETTE_BY_ID[job.body].name .. "  Trim: " .. PALETTE_BY_ID[job.trim].name,
		Color3.fromRGB(38, 58, 74), C.white)
	for _, sx in ipairs({ -1, 1 }) do
		box(parent, signX + sx * 5.4, 1.6, signZ, 0.55, 3.4, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "SignPost", collide = true })
	end
	-- order swatch chips on the sign posts
	box(parent, signX - 5.4, 3.6, signZ + 0.45, 1.5, 1.5, 0.25, color3(job.body),
		Enum.Material.SmoothPlastic, 0, { name = "BodySwatch", query = false, refl = 0.2 })
	box(parent, signX + 5.4, 3.6, signZ + 0.45, 1.5, 1.5, 0.25, color3(job.trim),
		Enum.Material.SmoothPlastic, 0, { name = "TrimSwatch", query = false, refl = 0.2 })
	ctx.trayPos = paintTrayStation(parent, trayX, trayZ, 0, job.body, job.trim, onDip)
	ctx.signPos = Vector3.new(signX + OFF.x, 4, signZ + OFF.z)
end

-- BIG house site builder (parameterized).
local function buildBigHouse(ctx, job, opts, onDip)
	local parent = ctx.folder
	lotGround(parent, 190, 170, opts.seed)
	local w, d, h = opts.w, opts.d, opts.h
	local cx, cz = 0, -14
	makeHouse(parent, cx, cz, 0, { w = w, d = d, h = h,
		wall = Color3.fromRGB(job.oldBody[1], job.oldBody[2], job.oldBody[3]),
		roof = opts.roof, door = color3(job.trim), shutter = opts.shutter,
		porch = true, garage = opts.garage, name = job.name })
	ctx.tapeParts = housePaintSurfaces(ctx, parent, cx, cz, w, d, h, job, opts.garage)
	driveway(parent, opts.garage and w / 2 + 8.5 or w / 2 + 12, cz + d / 2 + 26, 15, 46)
	-- front walk + street + sidewalk + mailbox + lamp
	box(parent, cx - w / 4, 0.12, cz + d / 2 + 22, 5, 0.24, 38, C.concrete, Enum.Material.Concrete, 0,
		{ name = "FrontWalk", collide = true, tex = "concrete", texFaces = "Top" })
	for i = 0, 2 do -- DEEP4 segmented street/sidewalk (crisp tex)
		box(parent, -63.4 + i * 63.4, 0.02, 74, 63.4, 0.18, 16, C.asphalt, Enum.Material.Asphalt, 0,
			{ name = "Street", collide = true, tex = "asphalt", texFaces = "Top" })
		box(parent, -63.4 + i * 63.4, 0.14, 64.5, 63.4, 0.3, 3.4, C.concrete, Enum.Material.Concrete, 0,
			{ name = "Sidewalk", collide = true, tex = "concrete", texFaces = "Top" })
	end
	for i = -4, 4 do
		box(parent, i * 20, 0.14, 74, 7, 0.06, 0.7, Color3.fromRGB(226, 206, 120),
			Enum.Material.SmoothPlastic, 0, { query = false })
	end
	makeMailbox(parent, cx - w / 4 + 6, 62, 180)
	makeStreetlight(parent, -52, 63, 1)
	makeStreetlight(parent, 56, 63, 1)
	makeCar(parent, opts.garage and w / 2 + 8.5 or w / 2 + 12, cz + d / 2 + 34, 0, opts.carColor, "HomeownerCar")
	-- landscaping: trees, bushes, mulch beds, hedge sides, back fence
	makeTree(parent, -w / 2 - 22, cz + 16, 1.25, false)
	makeTree(parent, w / 2 + 30, cz - 20, 1.1, true)
	makeTree(parent, -w / 2 - 13, cz - d / 2 - 27, 1.35, false) -- round 4: clear of annex entry
	for i = 0, 5 do
		makeBush(parent, cx - w / 2 + 5 + i * (w - 10) / 5, cz + d / 2 + 3.4, 1)
	end
	box(parent, cx, 0.16, cz + d / 2 + 3.4, w + 2, 0.32, 3.2, Color3.fromRGB(92, 66, 44),
		Enum.Material.Ground, 0, { name = "MulchBed", query = false })
	hedgeRun(parent, -88, cz - 30, -88, 58, 6)
	hedgeRun(parent, 88, cz - 30, 88, 58, 6)
	makeFence(parent, -88, cz - d / 2 - 34, 88, cz - d / 2 - 34, Color3.fromRGB(150, 128, 100))
	-- work gear: scaffolds both sides, ladder front, spare cans, cone
	scaffold(parent, cx - w / 2 - 4.6, cz, 90, math.min(h - 6, 15))
	scaffold(parent, cx + w / 2 + (opts.garage and 22 or 4.6), cz, 90, math.min(h - 6, 15))
	ladder(parent, cx + w / 4, cz + d / 2 + 4.4, 180, h - 2,
		Vector3.new(cx + w / 4, h - 1.5, cz + d / 2 + 2.6))
	ladder(parent, cx - w / 4 - 8, cz - d / 2 - 4.4, 0, h - 2,
		Vector3.new(cx - w / 4 - 8, h - 1.5, cz - d / 2 - 2.6))
	for i = 1, 3 do
		P(parent, Vector3.new(1.1, 2.2, 1.1), CFrame.new(-30 + i * 7, 1.1, 58),
			Color3.fromRGB(216, 110, 52), Enum.Material.SmoothPlastic,
			{ name = "Cone", mesh = "cone", shadow = true })
	end
	-- DETAIL R2: flower beds + porch planters dress the arrival view
	for i = 0, 5 do
		local fx = cx - w / 2 + 5 + i * (w - 10) / 5
		for k = 0, 3 do
			local cols = { Color3.fromRGB(214, 120, 150), Color3.fromRGB(232, 196, 104),
				Color3.fromRGB(238, 226, 196) }
			P(parent, Vector3.new(0.5, 0.5, 0.5),
				CFrame.new(fx - 1.8 + k * 1.2, 1.15, cz + d / 2 + 3.4 + (k % 2) * 0.6),
				cols[(i + k) % 3 + 1], Enum.Material.SmoothPlastic,
				{ name = "FlowerHead", shape = Enum.PartType.Ball, query = false })
		end
	end
	for _, sx in ipairs({ -1, 1 }) do
		P(parent, Vector3.new(2.4, 3.6, 3.6),
			CFrame.new(cx - w / 4 + sx * 4.6, 1.2, cz + d / 2 + 5.4)
				* CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(154, 96, 76), Enum.Material.Brick,
			{ name = "PorchPlanter", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		makeBush(parent, cx - w / 4 + sx * 4.6, cz + d / 2 + 5.4, 0.95)
	end
	-- drop cloths along the front wall + ladder-side can cluster
	for i = 0, 3 do
		box(parent, cx - w / 2 + 7 + i * (w - 12) / 3, 0.14, cz + d / 2 + 4.6,
			(w - 12) / 3 - 1.5, 0.12, 5.2, Color3.fromRGB(226, 220, 204),
			Enum.Material.Fabric, (i % 2) * 3 - 1.5,
			{ name = "DropCloth", collide = true, query = false })
	end
	paintCan(parent, cx + w / 4 + 3.2, 0.35, cz + d / 2 + 6.5, job.body, 1.15)
	paintCan(parent, cx + w / 4 + 5.0, 0.35, cz + d / 2 + 7.8, job.trim, 1.0)
	-- Round 4 interior: garden annex grown into a real two-room
	-- enterable interior (studio west + sitting/prep room east,
	-- partition with a real door opening). House walls are all paint
	-- surfaces, so the interior stays detached -- but its two accent
	-- walls ARE paintable as BONUS surfaces (addBonusSurf): mask
	-- strokes, load drain, any loaded color, zero nodes/%/save, so
	-- exact-% resume and durations are untouched. Hollowing the main
	-- house itself is prototyped separately (see INTERIOR-DECISION.md).
	do
		local st = model(parent, "GardenStudio")
		local sx, sz = -65, cz - 38 -- footprint 26x18, walls 11 high
		local px = sx + 2 -- partition x: studio west, sitting east
		local wallC2 = Color3.fromRGB(226, 216, 196)
		local innerC = Color3.fromRGB(238, 230, 214)
		-- shell: floor slab + plank floor, four walls (east has the
		-- entry-door opening), pitched roof, gables, ridge
		box(st, sx, 0.3, sz, 27, 0.6, 19, C.concrete, Enum.Material.Concrete, 0,
			{ name = "StudioFloor", collide = true })
		for i = 0, 5 do
			box(st, sx, 0.68, sz - 7.5 + i * 3, 25.4, 0.16, 2.9,
				i % 2 == 0 and Color3.fromRGB(170, 130, 90) or Color3.fromRGB(158, 120, 82),
				Enum.Material.WoodPlanks, 0, { name = "R4AnnexPlank", collide = true })
		end
		box(st, sx, 5.5, sz - 8.7, 26, 11, 0.6, wallC2, Enum.Material.WoodPlanks, 0,
			{ name = "StudioBack", collide = true, shadow = true })
		box(st, sx - 12.7, 5.5, sz, 0.6, 11, 18, wallC2, Enum.Material.WoodPlanks, 0,
			{ name = "StudioSide", collide = true, shadow = true })
		box(st, sx, 5.5, sz + 8.7, 26, 11, 0.6, wallC2, Enum.Material.WoodPlanks, 0,
			{ name = "StudioFront", collide = true, shadow = true })
		box(st, sx + 12.7, 5.5, sz - 5.6, 0.6, 11, 6.8, wallC2, Enum.Material.WoodPlanks, 0,
			{ name = "StudioEast", collide = true, shadow = true })
		box(st, sx + 12.7, 5.5, sz + 5.6, 0.6, 11, 6.8, wallC2, Enum.Material.WoodPlanks, 0,
			{ name = "StudioEast", collide = true, shadow = true })
		box(st, sx + 12.7, 9.6, sz, 0.6, 2.8, 4.4, wallC2, Enum.Material.WoodPlanks, 0,
			{ name = "StudioLintel", collide = true, shadow = true })
		-- entry door swung open into the sitting room + frame + step
		box(st, sx + 12.1, 4.1, sz - 4.3, 0.4, 8.2, 4.2, color3(job.body), Enum.Material.Wood, 0,
			{ name = "StudioDoorOpen", collide = true, shadow = true })
		box(st, sx + 12.1, 6.2, sz - 4.3, 0.46, 2.4, 2.6, C.glass, Enum.Material.Glass, 0,
			{ name = "R4DoorGlass", transp = 0.3, query = false })
		P(st, Vector3.new(0.42, 0.42, 0.42), CFrame.new(sx + 11.8, 4.2, sz - 2.6),
			C.yellow, Enum.Material.Metal, { name = "R4DoorKnob", shape = Enum.PartType.Ball, query = false })
		for _, dz in ipairs({ -2.35, 2.35 }) do
			box(st, sx + 12.7, 4.1, sz + dz, 0.9, 8.2, 0.5, C.trim, Enum.Material.Wood, 0,
				{ name = "R4EntryFrame", query = false })
		end
		box(st, sx + 14.2, 0.35, sz, 2.6, 0.7, 6.4, C.concrete, Enum.Material.Concrete, 0,
			{ name = "R4EntryStep", collide = true })
		for _, sd in ipairs({ 1, -1 }) do
			LP(st, CFrame.new(sx, 0, sz), 0, 13.4, sd * 4.9, 28, 0.5, 12.2,
				Color3.fromRGB(96, 84, 72), Enum.Material.Slate, sd * 28, 0, 0,
				{ name = "StudioRoof", collide = true, shadow = true })
			LP(st, CFrame.new(sx + sd * 12.7, 0, sz), 0, 12.6, 0, 0.6, 3.4, 17,
				wallC2, Enum.Material.WoodPlanks, 0, 0, 0,
				{ name = "StudioGable", collide = true })
		end
		P(st, Vector3.new(28, 0.7, 0.7), CFrame.new(sx, 15.9, sz),
			Color3.fromRGB(80, 70, 60), Enum.Material.Slate, { name = "StudioRidge", shape = Enum.PartType.Cylinder })
		-- corner boards + ceiling beams + crown/baseboard runs
		for _, cx2 in ipairs({ sx - 12.7, sx + 12.7 }) do
			for _, cz2 in ipairs({ sz - 8.7, sz + 8.7 }) do
				box(st, cx2, 5.5, cz2, 0.85, 11, 0.85, C.trim, Enum.Material.Wood, 0,
					{ name = "R4CornerBoard", query = false })
			end
		end
		for i = 0, 3 do
			box(st, sx - 9.5 + i * 6.4, 10.55, sz, 0.7, 0.9, 17.4, C.woodDark, Enum.Material.Wood, 0,
				{ name = "R4CeilingBeam", query = false })
		end
		box(st, sx, 10.35, sz - 8.25, 25.4, 0.55, 0.35, C.trim, Enum.Material.Wood, 0, { query = false })
		box(st, sx, 10.35, sz + 8.25, 25.4, 0.55, 0.35, C.trim, Enum.Material.Wood, 0, { query = false })
		box(st, sx, 1.15, sz - 8.25, 25.4, 0.9, 0.3, C.trim, Enum.Material.Wood, 0, { query = false })
		box(st, sx, 1.15, sz + 8.25, 25.4, 0.9, 0.3, C.trim, Enum.Material.Wood, 0, { query = false })
		box(st, sx - 12.25, 1.15, sz, 0.3, 0.9, 17.4, C.trim, Enum.Material.Wood, 0, { query = false })
		-- partition wall with a real door opening (z sz+0.8..sz+5.2),
		-- wainscot both faces, door open into the studio
		box(st, px, 5.5, sz - 4.1, 0.55, 11, 9.8, innerC, Enum.Material.SmoothPlastic, 0,
			{ name = "R4Partition", collide = true, shadow = true })
		box(st, px, 5.5, sz + 7.1, 0.55, 11, 3.8, innerC, Enum.Material.SmoothPlastic, 0,
			{ name = "R4Partition", collide = true, shadow = true })
		box(st, px, 9.6, sz + 3, 0.55, 2.8, 4.4, innerC, Enum.Material.SmoothPlastic, 0,
			{ name = "R4PartitionLintel", collide = true })
		for _, fx in ipairs({ px - 0.42, px + 0.42 }) do
			box(st, fx, 2.2, sz - 4.1, 0.28, 3.0, 9.8, Color3.fromRGB(214, 204, 184),
				Enum.Material.Wood, 0, { name = "R4Wainscot", query = false })
			box(st, fx, 3.85, sz - 4.1, 0.36, 0.35, 9.8, C.trim, Enum.Material.Wood, 0, { query = false })
		end
		box(st, px - 2.3, 4.1, sz + 5.55, 4.2, 8.2, 0.4, color3(job.trim), Enum.Material.Wood, 0,
			{ name = "R4PartitionDoorOpen", collide = true, shadow = true })
		for _, dz in ipairs({ 0.65, 5.35 }) do
			box(st, px, 4.1, sz + dz, 0.95, 8.2, 0.5, C.trim, Enum.Material.Wood, 0,
				{ name = "R4PartitionFrame", query = false })
		end
		-- windows (glazed panels, framed both faces) + curtains + flower boxes
		for _, wx in ipairs({ sx - 7, sx + 7.5 }) do
			box(st, wx, 6.4, sz + 8.7, 4.6, 4.6, 0.3, C.glass, Enum.Material.Glass, 0,
				{ name = "StudioWindow", transp = 0.25, refl = 0.4, query = false })
			box(st, wx, 6.4, sz + 8.95, 0.3, 4.6, 0.2, C.trim, Enum.Material.Wood, 0, { query = false })
			box(st, wx, 6.4, sz + 8.95, 4.6, 0.3, 0.2, C.trim, Enum.Material.Wood, 0, { query = false })
			box(st, wx, 6.4, sz + 8.3, 5.2, 5.2, 0.25, C.trim, Enum.Material.Wood, 0,
				{ name = "R4WindowTrimIn", query = false })
			box(st, wx, 6.4, sz + 8.18, 4.5, 4.5, 0.2, C.glass, Enum.Material.Glass, 0,
				{ transp = 0.2, refl = 0.35, query = false })
			for _, cs in ipairs({ -1, 1 }) do
				for i = 0, 2 do
					P(st, Vector3.new(5.6, 0.8, 0.8),
						CFrame.new(wx + cs * (2.9 + i * 0.5), 6.6, sz + 7.95) * CFrame.Angles(0, 0, math.rad(90)),
						Color3.fromRGB(196, 178, 158), Enum.Material.Fabric,
						{ name = "R4Curtain", shape = Enum.PartType.Cylinder, query = false })
				end
			end
			box(st, wx, 3.9, sz + 9.4, 5.2, 0.9, 1.1, C.woodDark, Enum.Material.Wood, 0,
				{ name = "FlowerBox", shadow = true })
			for k = 0, 3 do
				P(st, Vector3.new(0.55, 0.55, 0.55),
					CFrame.new(wx - 1.8 + k * 1.2, 4.7, sz + 9.4),
					({ Color3.fromRGB(214, 120, 150), Color3.fromRGB(232, 196, 104) })[k % 2 + 1],
					Enum.Material.SmoothPlastic, { name = "FlowerHead", shape = Enum.PartType.Ball, query = false })
			end
		end
		sign(st, sx + 13.6, 8.6, sz, 9, 2.2, -90, "STUDIO + SITTING ROOM",
			"come in -- accent walls are free paint", color3(job.body), C.white)
		-- BONUS paintable accent walls (free paint, no %/save impact):
		-- studio west wall (normal +X into the room) + sitting-room
		-- back wall (normal +Z). Pale primer panels proud of the wall
		-- so the paintable area reads before you roll it.
		box(st, sx - 12.32, 5.6, sz - 1, 0.18, 8.2, 13.2, Color3.fromRGB(242, 238, 228),
			Enum.Material.SmoothPlastic, 0, { name = "R4AccentPrimer", query = false })
		addBonusSurf(ctx, sx - 12.18, 5.6, sz - 1, 13, 8, 1, 0, "Studio accent wall")
		box(st, sx + 7.5, 5.4, sz - 8.32, 8.7, 7.8, 0.18, Color3.fromRGB(242, 238, 228),
			Enum.Material.SmoothPlastic, 0, { name = "R4AccentPrimer", query = false })
		addBonusSurf(ctx, sx + 7.5, 5.4, sz - 8.18, 8.5, 7.6, 0, 1, "Sitting-room accent wall")
		-- trim borders so the primer panels read as designed paint
		-- panels, not blank slabs (detail pass from annex renders)
		for _, bz in ipairs({ sz - 7.65, sz + 5.65 }) do
			box(st, sx - 12.2, 5.6, bz, 0.3, 8.6, 0.45, C.trim, Enum.Material.Wood, 0, { query = false })
		end
		for _, by in ipairs({ 1.35, 9.85 }) do
			box(st, sx - 12.2, by, sz - 1, 0.3, 0.45, 13.7, C.trim, Enum.Material.Wood, 0, { query = false })
		end
		for _, bx in ipairs({ sx + 3.05, sx + 11.95 }) do
			box(st, bx, 5.4, sz - 8.2, 0.45, 8.2, 0.3, C.trim, Enum.Material.Wood, 0, { query = false })
		end
		for _, by in ipairs({ 1.25, 9.55 }) do
			box(st, sx + 7.5, by, sz - 8.2, 9.3, 0.45, 0.3, C.trim, Enum.Material.Wood, 0, { query = false })
		end
		-- wall art + clock on the partition (sitting face, south end)
		box(st, px + 0.45, 6.8, sz + 7.1, 0.2, 3.2, 2.6, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R4WallArt", query = false })
		box(st, px + 0.6, 6.8, sz + 7.1, 0.14, 2.7, 2.1, color3(job.body), Enum.Material.SmoothPlastic, 0,
			{ query = false })
		box(st, px + 0.68, 7.5, sz + 7.1, 0.1, 1.1, 1.4, color3(job.trim), Enum.Material.SmoothPlastic, 0,
			{ query = false })
		P(st, Vector3.new(0.25, 2.2, 2.2), CFrame.new(px + 0.5, 8.6, sz + 3),
			C.white, Enum.Material.SmoothPlastic, { name = "R4WallClock", shape = Enum.PartType.Cylinder, query = false })
		box(st, px + 0.68, 8.85, sz + 3, 0.1, 0.85, 0.16, C.black, Enum.Material.SmoothPlastic, 0, { query = false })
		box(st, px + 0.68, 8.6, sz + 3.3, 0.1, 0.16, 0.7, C.black, Enum.Material.SmoothPlastic, 0, { query = false })
		-- ===== studio (west): easel, bench, shelves, sink, drying rack
		box(st, sx - 6, 0.85, sz + 1, 12, 0.14, 10, Color3.fromRGB(168, 84, 72), Enum.Material.Fabric, 0,
			{ name = "StudioRug", query = false })
		box(st, sx - 6, 0.94, sz + 1, 10.4, 0.06, 8.4, Color3.fromRGB(188, 110, 92), Enum.Material.Fabric, 0,
			{ name = "R4RugInner", query = false })
		-- drop cloth + splatters under the easel
		box(st, sx - 8.5, 0.98, sz + 4.6, 8.5, 0.1, 5.6, Color3.fromRGB(226, 220, 204), Enum.Material.Fabric, 3,
			{ name = "R4DropCloth", query = false })
		for i = 0, 4 do
			box(st, sx - 11 + i * 1.7, 1.06, sz + 3.6 + (i % 2) * 1.8, 1.1, 0.05, 0.9,
				color3(i % 2 == 0 and job.body or job.trim), Enum.Material.SmoothPlastic, i * 31,
				{ name = "R4ClothSplatter", query = false })
		end
		for _, lx in ipairs({ -1.6, 1.6 }) do
			LP(st, CFrame.new(sx - 8.5, 0, sz + 4.6), lx, 3.4, 0, 0.35, 7.4, 0.35,
				C.woodDark, Enum.Material.Wood, 8, 0, lx * 4, { name = "EaselLeg", collide = true })
		end
		box(st, sx - 8.5, 4.6, sz + 4.1, 5.6, 4.4, 0.3, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "Canvas", shadow = true })
		box(st, sx - 8.5, 4.6, sz + 4.32, 4.8, 3.6, 0.14, color3(job.body), Enum.Material.SmoothPlastic, 0,
			{ name = "CanvasPaint", query = false, refl = 0.1 })
		box(st, sx - 8.5, 5.6, sz + 4.4, 3.4, 1.1, 0.14, color3(job.trim), Enum.Material.SmoothPlastic, 0,
			{ name = "CanvasPaint2", query = false })
		box(st, sx - 3.5, 2.0, sz - 6.6, 11, 0.5, 3.2, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "Workbench", collide = true, shadow = true })
		for _, lx in ipairs({ -4.9, 4.9 }) do
			box(st, sx - 3.5 + lx, 1.0, sz - 6.6, 0.6, 2.0, 2.8, C.woodDark, Enum.Material.Wood, 0,
				{ collide = true })
		end
		paintCan(st, sx - 6.5, 2.3, sz - 6.6, job.body, 0.95)
		paintCan(st, sx - 4.2, 2.3, sz - 7.0, job.trim, 0.85)
		paintCan(st, sx + 0.5, 2.3, sz - 6.4, "butter", 0.9)
		-- pegboard + hanging brushes over the bench
		box(st, sx - 3.5, 6.2, sz - 8.15, 10.4, 4.4, 0.22, Color3.fromRGB(196, 164, 120), Enum.Material.Wood, 0,
			{ name = "R4Pegboard", query = false })
		for i = 0, 5 do
			box(st, sx - 7.8 + i * 1.75, 6.1, sz - 7.9, 0.34, 2.6, 0.3, C.woodDark, Enum.Material.Wood, 0,
				{ name = "R4PegBrush", query = false })
			box(st, sx - 7.8 + i * 1.75, 4.6, sz - 7.9, 0.62, 0.7, 0.34,
				color3(PALETTE[i % #PALETTE + 1].id), Enum.Material.Fabric, 0, { query = false })
		end
		-- shelves on the front wall (west of the studio window)
		for lvl = 0, 1 do
			box(st, sx - 10.6, 3.6 + lvl * 2.7, sz + 7.6, 3.6, 0.3, 1.5, C.wood, Enum.Material.WoodPlanks, 0,
				{ name = "StudioShelf", query = false })
			for i = 0, 2 do
				paintCan(st, sx - 11.7 + i * 1.15, 3.8 + lvl * 2.7, sz + 7.6,
					PALETTE[(i + lvl * 3) % #PALETTE + 1].id, 0.7)
			end
		end
		-- utility sink + counter by the partition (front corner)
		box(st, px - 2.6, 1.7, sz + 6.9, 4.6, 3.4, 2.9, Color3.fromRGB(150, 156, 164), Enum.Material.Metal, 0,
			{ name = "R4SinkCabinet", collide = true, shadow = true })
		box(st, px - 2.6, 3.55, sz + 6.9, 4.2, 0.35, 2.5, Color3.fromRGB(90, 96, 104), Enum.Material.Metal, 0,
			{ name = "R4SinkBasin", query = false })
		P(st, Vector3.new(1.9, 0.32, 0.32), CFrame.new(px - 2.6, 4.6, sz + 7.9) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "R4Faucet", shape = Enum.PartType.Cylinder, query = false })
		box(st, px - 2.6, 5.45, sz + 7.35, 0.32, 0.32, 1.4, C.metal, Enum.Material.Metal, 0, { query = false })
		-- drying rack against the partition (studio face) + canvases
		for _, rz in ipairs({ sz - 6.4, sz - 1.2 }) do
			box(st, px - 1.1, 3.6, rz, 0.35, 7.2, 0.35, C.woodDark, Enum.Material.Wood, 0,
				{ name = "R4DryingRack", collide = true })
		end
		for i = 0, 2 do
			box(st, px - 1.1, 2.2 + i * 2.4, sz - 3.8, 0.3, 0.3, 5.4, C.wood, Enum.Material.Wood, 0,
				{ name = "R4DryingRail", query = false })
			box(st, px - 1.35, 3.1 + i * 2.4, sz - 4.6 + i * 0.9, 0.18, 1.9, 2.4, C.white,
				Enum.Material.SmoothPlastic, 0, { name = "R4DryingCanvas", query = false })
			box(st, px - 1.48, 3.1 + i * 2.4, sz - 4.6 + i * 0.9, 0.1, 1.5, 1.9,
				color3(PALETTE[(i * 3 + 1) % #PALETTE + 1].id), Enum.Material.SmoothPlastic, 0, { query = false })
		end
		P(st, Vector3.new(2.0, 0.5, 2.0), CFrame.new(sx - 5.2, 2.2, sz + 4.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.wood, Enum.Material.Wood, { name = "Stool", shape = Enum.PartType.Cylinder, collide = true })
		P(st, Vector3.new(2.2, 0.35, 0.35), CFrame.new(sx - 5.2, 1.05, sz + 4.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "StoolPost", shape = Enum.PartType.Cylinder })
		-- framed swatches on the partition (studio face, north end)
		for i = 0, 1 do
			box(st, px - 0.45, 8.3, sz - 6.2 + i * 3.6, 0.2, 2.4, 3.0, C.woodDark, Enum.Material.Wood, 0,
				{ name = "Frame", query = false })
			box(st, px - 0.6, 8.3, sz - 6.2 + i * 3.6, 0.14, 1.9, 2.5,
				color3(PALETTE[i * 2 + 1].id), Enum.Material.SmoothPlastic, 0,
				{ name = "FrameSwatch", query = false })
		end
		pointLight(box(st, sx - 6, 9.5, sz, 0.8, 0.8, 0.8, Color3.fromRGB(255, 244, 214),
			Enum.Material.Neon, 0, { name = "StudioLamp", query = false }), Color3.fromRGB(255, 238, 208), 1.0, 26)
		P(st, Vector3.new(0.16, 1.6, 0.16), CFrame.new(sx - 6, 10.5, sz) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { query = false, shape = Enum.PartType.Cylinder })
		-- ===== sitting room (east): sofa, armchair, table, books, lamp
		box(st, sx + 7.5, 0.85, sz + 2.6, 9.6, 0.14, 9.4, Color3.fromRGB(120, 132, 148), Enum.Material.Fabric, 0,
			{ name = "R4SittingRug", query = false })
		box(st, sx + 7.5, 0.94, sz + 2.6, 8.0, 0.06, 7.8, Color3.fromRGB(146, 158, 172), Enum.Material.Fabric, 0,
			{ name = "R4SittingRugInner", query = false })
		local sofaC = Color3.fromRGB(96, 118, 104)
		box(st, sx + 7.5, 1.75, sz + 6.3, 8.6, 1.9, 3.4, sofaC, Enum.Material.Fabric, 0,
			{ name = "R4SofaBase", collide = true, shadow = true })
		box(st, sx + 7.5, 3.6, sz + 7.6, 8.6, 2.6, 1.1, sofaC, Enum.Material.Fabric, 0,
			{ name = "R4SofaBack", collide = true, shadow = true })
		for _, ax in ipairs({ sx + 3.6, sx + 11.4 }) do
			box(st, ax, 2.9, sz + 6.3, 1.1, 2.4, 3.4, sofaC, Enum.Material.Fabric, 0,
				{ name = "R4SofaArm", collide = true, shadow = true })
		end
		for i = 0, 2 do
			box(st, sx + 5.1 + i * 2.4, 2.85, sz + 6.1, 2.2, 0.5, 2.7,
				Color3.fromRGB(110, 134, 118), Enum.Material.Fabric, 0,
				{ name = "R4SofaCushion", query = false })
			box(st, sx + 5.1 + i * 2.4, 3.9, sz + 7.0, 2.2, 1.7, 0.55,
				Color3.fromRGB(110, 134, 118), Enum.Material.Fabric, -10,
				{ name = "R4SofaBackCushion", query = false })
		end
		box(st, sx + 4.6, 3.6, sz + 6.6, 1.5, 1.5, 0.6, color3("butter"), Enum.Material.Fabric, 18,
			{ name = "R4Pillow", query = false })
		box(st, sx + 10.4, 3.6, sz + 6.6, 1.5, 1.5, 0.6, color3(job.body), Enum.Material.Fabric, -14,
			{ name = "R4Pillow", query = false })
		for _, lx in ipairs({ sx + 4.0, sx + 11.0 }) do
			for _, lz in ipairs({ sz + 5.0, sz + 7.6 }) do
				P(st, Vector3.new(0.9, 0.3, 0.3), CFrame.new(lx, 0.45, lz) * CFrame.Angles(0, 0, math.rad(90)),
					C.woodDark, Enum.Material.Wood, { shape = Enum.PartType.Cylinder, query = false })
			end
		end
		-- armchair angled toward the accent wall
		local chairBase = CFrame.new(sx + 10.6, 0, sz - 3.4) * CFrame.Angles(0, math.rad(-24), 0)
		LP(st, chairBase, 0, 1.75, 0, 3.6, 1.9, 3.2, Color3.fromRGB(172, 116, 84), Enum.Material.Fabric, 0, 0, 0,
			{ name = "R4Armchair", collide = true, shadow = true })
		LP(st, chairBase, 0, 3.6, 1.25, 3.6, 2.6, 1.0, Color3.fromRGB(172, 116, 84), Enum.Material.Fabric, 0, 0, 0,
			{ name = "R4ArmchairBack", collide = true, shadow = true })
		for _, ax in ipairs({ -1.65, 1.65 }) do
			LP(st, chairBase, ax, 2.9, 0, 0.9, 2.3, 3.2, Color3.fromRGB(160, 106, 76), Enum.Material.Fabric, 0, 0, 0,
				{ name = "R4ArmchairArm", collide = true })
		end
		LP(st, chairBase, 0, 2.85, -0.2, 2.5, 0.5, 2.5, Color3.fromRGB(188, 132, 98), Enum.Material.Fabric, 0, 0, 0,
			{ query = false })
		-- coffee table + books + mug
		box(st, sx + 7.5, 1.95, sz + 3.0, 4.8, 0.35, 2.6, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "R4CoffeeTable", collide = true, shadow = true })
		for _, lx in ipairs({ sx + 5.5, sx + 9.5 }) do
			for _, lz in ipairs({ sz + 2.0, sz + 4.0 }) do
				box(st, lx, 0.95, lz, 0.35, 1.9, 0.35, C.woodDark, Enum.Material.Wood, 0, { query = false })
			end
		end
		box(st, sx + 6.6, 2.35, sz + 3.0, 1.9, 0.45, 1.4, color3("brick_red"), Enum.Material.SmoothPlastic, 12,
			{ name = "R4Book", query = false })
		box(st, sx + 6.7, 2.72, sz + 3.0, 1.6, 0.35, 1.2, color3("slate_blue"), Enum.Material.SmoothPlastic, -8,
			{ name = "R4Book", query = false })
		P(st, Vector3.new(0.85, 0.75, 0.75), CFrame.new(sx + 8.8, 2.55, sz + 3.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.white, Enum.Material.SmoothPlastic, { name = "R4Mug", shape = Enum.PartType.Cylinder, query = false })
		-- bookshelf on the partition (sitting face) with book spines
		box(st, px + 1.15, 4.4, sz - 4.6, 1.5, 8.8, 6.4, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R4Bookshelf", collide = true, shadow = true })
		for lvl = 0, 2 do
			box(st, px + 1.95, 2.2 + lvl * 2.6, sz - 4.6, 0.25, 0.3, 5.9, C.wood, Enum.Material.Wood, 0,
				{ query = false })
			for i = 0, 5 do
				box(st, px + 1.95, 3.35 + lvl * 2.6, sz - 7.1 + i * 0.95, 0.5,
					1.9 + (i % 3) * 0.22, 0.72,
					color3(PALETTE[(i + lvl * 4) % #PALETTE + 1].id), Enum.Material.SmoothPlastic, 0,
					{ name = "R4BookSpine", query = false })
			end
		end
		-- floor lamp + plant + coat rack by the entry
		P(st, Vector3.new(2.4, 0.4, 2.4), CFrame.new(sx + 11.6, 0.95, sz + 7.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { shape = Enum.PartType.Cylinder, query = false })
		P(st, Vector3.new(6.4, 0.28, 0.28), CFrame.new(sx + 11.6, 4.2, sz + 7.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { shape = Enum.PartType.Cylinder, query = false })
		LP(st, CFrame.new(sx + 11.6, 0, sz + 7.4), 0, 7.9, 0, 2.6, 2.8, 2.6,
			Color3.fromRGB(238, 226, 200), Enum.Material.Fabric, 0, 0, 0,
			{ name = "R4LampShade", mesh = "cone", query = false })
		pointLight(box(st, sx + 11.6, 7.7, sz + 7.4, 0.6, 0.6, 0.6, Color3.fromRGB(255, 244, 214),
			Enum.Material.Neon, 0, { name = "R4LampBulb", query = false }), Color3.fromRGB(255, 238, 208), 0.9, 22)
		P(st, Vector3.new(2.4, 2.4, 2.4), CFrame.new(px + 2.2, 1.9, sz + 7.3),
			Color3.fromRGB(178, 104, 72), Enum.Material.Slate, { name = "R4PlantPot", mesh = "cone", collide = true })
		for i = 0, 4 do
			local a = i * 1.26
			P(st, Vector3.new(3.2, 1.0, 1.0),
				CFrame.new(px + 2.2 + math.cos(a) * 1.3, 4.0 + (i % 3) * 0.7, sz + 7.3 + math.sin(a) * 1.3),
				C.leaf, Enum.Material.Grass, { name = "R4PlantLeaf", shape = Enum.PartType.Ball, query = false })
		end
		P(st, Vector3.new(7.6, 0.4, 0.4), CFrame.new(sx + 11.9, 4.6, sz - 6.9) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "R4CoatRack", shape = Enum.PartType.Cylinder, collide = true })
		for i = 0, 3 do
			local a = i * math.pi / 2 + 0.4
			P(st, Vector3.new(1.5, 0.22, 0.22),
				CFrame.new(sx + 11.9 + math.cos(a) * 0.7, 7.9, sz - 6.9 + math.sin(a) * 0.7)
					* CFrame.Angles(0, -a, math.rad(65)),
				C.woodDark, Enum.Material.Wood, { shape = Enum.PartType.Cylinder, query = false })
		end
		LP(st, CFrame.new(sx + 11.9, 0, sz - 6.9), 0, 8.65, 0, 1.7, 0.5, 1.7,
			color3("butter"), Enum.Material.Fabric, 0, 0, 0, { name = "R4Hat", mesh = "cone", query = false })
		-- entry mat + bench + shoes
		box(st, sx + 10.6, 0.85, sz, 3.8, 0.12, 5.2, Color3.fromRGB(104, 88, 70), Enum.Material.Fabric, 0,
			{ name = "R4EntryMat", query = false })
		box(st, sx + 11.7, 1.85, sz + 4.6, 1.7, 0.4, 4.6, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "R4EntryBench", collide = true, shadow = true })
		for _, bz in ipairs({ sz + 2.8, sz + 6.4 }) do
			box(st, sx + 11.7, 0.9, bz, 1.5, 1.8, 0.4, C.woodDark, Enum.Material.Wood, 0, { query = false })
		end
		for i = 0, 1 do
			box(st, sx + 11.5, 0.95, sz + 3.9 + i * 1.5, 1.5, 0.55, 0.95,
				i == 0 and color3("brick_red") or color3("slate_blue"), Enum.Material.Fabric, i * 14 - 7,
				{ name = "R4Shoe", query = false })
		end
		pointLight(box(st, sx + 7.5, 9.5, sz + 1, 0.8, 0.8, 0.8, Color3.fromRGB(255, 244, 214),
			Enum.Material.Neon, 0, { name = "R4SittingLamp", query = false }), Color3.fromRGB(255, 238, 208), 1.0, 26)
		P(st, Vector3.new(0.16, 1.6, 0.16), CFrame.new(sx + 7.5, 10.5, sz + 1) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { query = false, shape = Enum.PartType.Cylinder })
		-- ROUND 5 detail iter 1 (render critique: sofa/books/window read
		-- as flat slabs): cushion piping + seams, draped throw, rug
		-- fringe + border stripes, book page blocks, window cushions,
		-- sleeping cat, gallery frames. Texture-look, no new lights.
		for i = 0, 2 do
			box(st, sx + 5.1 + i * 2.4, 3.12, sz + 4.85, 2.25, 0.14, 0.14,
				Color3.fromRGB(82, 100, 90), Enum.Material.Fabric, 0,
				{ name = "R5SofaPiping", query = false })
			box(st, sx + 5.1 + i * 2.4, 4.55, sz + 6.78, 2.25, 0.13, 0.13,
				Color3.fromRGB(82, 100, 90), Enum.Material.Fabric, 0,
				{ name = "R5SofaPiping", query = false })
		end
		-- throw blanket draped over sofa arm (3 angled fabric slabs)
		box(st, sx + 3.6, 4.25, sz + 6.1, 1.5, 0.22, 2.9, color3("terracotta"),
			Enum.Material.Fabric, 6, { name = "R5Throw", query = false })
		box(st, sx + 2.95, 3.35, sz + 6.1, 0.2, 1.9, 2.7, color3("terracotta"),
			Enum.Material.Fabric, 0, { name = "R5ThrowFall", query = false })
		box(st, sx + 4.25, 3.5, sz + 6.1, 0.2, 1.6, 2.7,
			Color3.fromRGB(176, 96, 70), Enum.Material.Fabric, 0,
			{ name = "R5ThrowFall", query = false })
		for i = 0, 4 do
			box(st, sx + 2.95, 2.55 - i * 0.02, sz + 4.95 + i * 0.58, 0.22, 0.5, 0.16,
				Color3.fromRGB(238, 226, 196), Enum.Material.Fabric, 0,
				{ name = "R5ThrowFringe", query = false })
		end
		-- rug border stripes + fringe on the short ends
		for _, rz in ipairs({ sz - 1.7, sz + 6.9 }) do
			box(st, sx + 7.5, 0.99, rz, 9.0, 0.05, 0.45, color3("brick_red"),
				Enum.Material.Fabric, 0, { name = "R5RugStripe", query = false })
		end
		for i = 0, 11 do
			for _, rz in ipairs({ sz - 2.35, sz + 7.55 }) do
				box(st, sx + 3.2 + i * 0.78, 0.9, rz, 0.34, 0.05, 0.75,
					Color3.fromRGB(226, 218, 200), Enum.Material.Fabric, 0,
					{ name = "R5RugFringe", query = false })
			end
		end
		-- book page blocks (cream inset on the spine face) + leaning book
		for lvl = 0, 2 do
			for i = 0, 5 do
				box(st, px + 2.22, 3.35 + lvl * 2.6, sz - 7.1 + i * 0.95, 0.1,
					1.55 + (i % 3) * 0.22, 0.52, Color3.fromRGB(240, 234, 218),
					Enum.Material.SmoothPlastic, 0, { name = "R5BookPages", query = false })
			end
		end
		box(st, px + 1.95, 3.3, sz - 1.55, 0.5, 2.0, 0.7, color3("navy"),
			Enum.Material.SmoothPlastic, 0, { name = "R5LeanBook", query = false })
		-- window-seat cushions under sitting window + sill plant
		box(st, sx + 7.5, 1.55, sz + 7.55, 5.4, 1.1, 1.7, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "R5WindowSeat", collide = true })
		for i = 0, 2 do
			box(st, sx + 5.7 + i * 1.8, 2.3, sz + 7.55, 1.65, 0.42, 1.55,
				({ color3("sage"), color3("butter"), color3("terracotta") })[i + 1],
				Enum.Material.Fabric, (i - 1) * 5, { name = "R5SeatCushion", query = false })
		end
		-- sleeping cat on the rug (curled body, head, ear, tail arc)
		P(st, Vector3.new(1.7, 0.85, 1.45), CFrame.new(sx + 9.8, 1.35, sz + 0.6),
			Color3.fromRGB(196, 140, 92), Enum.Material.Fabric,
			{ name = "R5CatBody", shape = Enum.PartType.Ball, query = false })
		P(st, Vector3.new(0.85, 0.75, 0.8), CFrame.new(sx + 10.55, 1.5, sz + 0.25),
			Color3.fromRGB(206, 152, 104), Enum.Material.Fabric,
			{ name = "R5CatHead", shape = Enum.PartType.Ball, query = false })
		for _, ex in ipairs({ -0.22, 0.22 }) do
			LP(st, CFrame.new(sx + 10.55, 0, sz + 0.25), ex, 1.98, 0, 0.3, 0.42, 0.12,
				Color3.fromRGB(196, 140, 92), Enum.Material.Fabric, 0, 0, ex * 40,
				{ name = "R5CatEar", wedge = true, query = false })
		end
		for i = 0, 3 do
			local a = i * 0.55
			P(st, Vector3.new(0.75, 0.3, 0.3),
				CFrame.new(sx + 9.15 - math.sin(a) * 0.55, 1.18,
					sz + 0.6 + math.cos(a) * 0.85) * CFrame.Angles(0, -a, math.rad(90)),
				Color3.fromRGB(176, 122, 78), Enum.Material.Fabric,
				{ name = "R5CatTail", shape = Enum.PartType.Cylinder, query = false })
		end
		-- gallery frames on front wall (sitting side, beside window)
		for i, gc in ipairs({ "sage", "terracotta", "slate_blue" }) do
			box(st, sx + 11.2, 7.6 - (i - 1) * 2.1, sz + 8.32, 2.0, 1.7, 0.18,
				C.woodDark, Enum.Material.Wood, 0, { name = "R5GalleryFrame", query = false })
			box(st, sx + 11.2, 7.6 - (i - 1) * 2.1, sz + 8.2, 1.65, 1.35, 0.12,
				color3(gc), Enum.Material.SmoothPlastic, 0,
				{ name = "R5GalleryArt", query = false, refl = 0.08 })
		end
		-- studio: paint-tube row + jar of brushes on bench, stool cushion
		for i = 0, 4 do
			P(st, Vector3.new(1.15, 0.42, 0.42),
				CFrame.new(sx - 0.6 + i * 0.85, 2.5, sz - 7.35)
					* CFrame.Angles(0, i * 0.3, math.rad(90)),
				color3(PALETTE[(i * 2 + 1) % #PALETTE + 1].id),
				Enum.Material.Metal, { name = "R5PaintTube",
					shape = Enum.PartType.Cylinder, query = false })
		end
		P(st, Vector3.new(1.5, 1.1, 1.1), CFrame.new(sx - 8.3, 2.85, sz - 6.4)
			* CFrame.Angles(0, 0, math.rad(90)), C.glass, Enum.Material.Glass,
			{ name = "R5BrushJar", shape = Enum.PartType.Cylinder,
				transp = 0.35, query = false })
		for i = 0, 3 do
			P(st, Vector3.new(2.3, 0.16, 0.16),
				CFrame.new(sx - 8.55 + i * 0.18, 4.2, sz - 6.4)
					* CFrame.Angles((i - 1.5) * 0.14, 0, math.rad(90)),
				C.woodDark, Enum.Material.Wood,
				{ name = "R5JarBrush", shape = Enum.PartType.Cylinder, query = false })
		end
		-- ROUND 6 detail wave 1 (annex render: window flat blue slab,
		-- sofa blocky, books huge): interior muntin grids, sofa button
		-- tufts + cushion seams, coffee-table book/mug, easel paint blobs.
		for _, wx in ipairs({ sx - 7, sx + 7.5 }) do
			for _, mo in ipairs({ -1.5, 0, 1.5 }) do
				box(st, wx + mo, 6.4, sz + 8.05, 0.16, 4.4, 0.1, C.trim,
					Enum.Material.Wood, 0, { name = "R6Muntin", query = false })
				box(st, wx, 6.4 + mo, sz + 8.05, 4.4, 0.16, 0.1, C.trim,
					Enum.Material.Wood, 0, { name = "R6Muntin", query = false })
			end
			box(st, wx, 4.05, sz + 8.0, 5.0, 0.28, 0.55, C.wood,
				Enum.Material.Wood, 0, { name = "R6Sill", query = false })
		end
		for i = 0, 2 do
			for k = 0, 2 do
				P(st, Vector3.new(0.34, 0.34, 0.16),
					CFrame.new(sx + 4.6 + i * 2.4 + (k - 1) * 0.62, 4.35, sz + 6.62),
					Color3.fromRGB(64, 84, 72), Enum.Material.Fabric,
					{ name = "R6SofaButton", shape = Enum.PartType.Ball, query = false })
			end
		end
		box(st, sx + 7.3, 2.02, sz + 2.2, 2.3, 0.32, 1.6, color3("navy"),
			Enum.Material.SmoothPlastic, 12, { name = "R6CoffeeBook", query = false })
		box(st, sx + 7.3, 2.24, sz + 2.2, 2.05, 0.14, 1.4, Color3.fromRGB(240, 234, 218),
			Enum.Material.SmoothPlastic, 12, { name = "R6CoffeePages", query = false })
		P(st, Vector3.new(0.72, 0.72, 0.72),
			CFrame.new(sx + 8.9, 2.25, sz + 3.1) * CFrame.Angles(0, 0, math.rad(90)),
			color3("terracotta"), Enum.Material.SmoothPlastic,
			{ name = "R6Mug", shape = Enum.PartType.Cylinder, query = false })
		for i = 0, 5 do -- paint blobs on studio easel canvas edge
			P(st, Vector3.new(0.55, 0.55, 0.14),
				CFrame.new(sx - 6.4 + (i % 3) * 1.15, 5.1 + math.floor(i / 3) * 1.5, sz - 4.72),
				color3(PALETTE[(i * 2 + 1) % #PALETTE + 1].id), Enum.Material.SmoothPlastic,
				{ name = "R6EaselBlob", shape = Enum.PartType.Ball, query = false })
		end
		-- ROUND 6 detail wave 2 (studio wall bare, arrival plain):
		-- pegboard tool silhouettes, leaning canvas stack, floor-lamp
		-- shade ribs, rug under easel, window herb pots inside.
		box(st, sx - 8, 6.2, sz - 8.15, 9.5, 5.2, 0.22, Color3.fromRGB(196, 164, 122),
			Enum.Material.WoodPlanks, 0, { name = "R6Pegboard", query = false })
		for i = 0, 4 do
			box(st, sx - 11.4 + i * 1.9, 6.0, sz - 7.95, 0.34, 3.1, 0.16,
				i % 2 == 0 and C.woodDark or C.metal, Enum.Material.Wood, (i - 2) * 4,
				{ name = "R6PegTool", query = false })
			box(st, sx - 11.4 + i * 1.9, 7.85, sz - 7.95, 0.95, 0.55, 0.18,
				color3(PALETTE[(i * 2 + 1) % #PALETTE + 1].id), Enum.Material.Fabric, 0,
				{ name = "R6PegRoller", query = false })
		end
		for i = 0, 2 do
			box(st, sx - 11.6 + i * 0.55, 3.4, sz + 4.5 - i * 0.4, 0.32, 5.4, 4.0,
				i == 1 and color3(job.body) or Color3.fromRGB(240, 234, 218),
				Enum.Material.Fabric, 0, { name = "R6LeanCanvas", query = false })
		end
		box(st, sx - 5.2, 0.82, sz - 4.6, 8.5, 0.1, 6.5, Color3.fromRGB(150, 96, 78),
			Enum.Material.Fabric, 0, { name = "R6StudioRug", query = false })
		box(st, sx - 5.2, 0.9, sz - 4.6, 7.3, 0.06, 5.3, Color3.fromRGB(196, 150, 116),
			Enum.Material.Fabric, 0, { name = "R6StudioRugInner", query = false })
		for _, wx in ipairs({ sx - 7, sx + 7.5 }) do
			for k = -1, 1 do
				P(st, Vector3.new(0.8, 0.8, 0.8),
					CFrame.new(wx + k * 1.5, 4.65, sz + 7.85) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(170, 96, 66), Enum.Material.Brick,
					{ name = "R6HerbPot", shape = Enum.PartType.Cylinder, query = false })
				P(st, Vector3.new(0.95, 0.8, 0.95), CFrame.new(wx + k * 1.5, 5.35, sz + 7.85),
					C.leaf, Enum.Material.Grass,
					{ name = "R6HerbTop", shape = Enum.PartType.Ball, query = false })
			end
		end
		-- stepping path annex door -> house
		for i = 0, 4 do
			P(parent, Vector3.new(0.3, 3.2, 2.4), CFrame.new(sx + 17 + i * 4.6, 0.15, sz + (i % 2) * 1.2 - 0.6)
				* CFrame.Angles(0, 0, math.rad(90)), C.concrete, Enum.Material.Concrete,
				{ name = "SteppingStone", shape = Enum.PartType.Cylinder, collide = true })
		end
	end
	siteSignAndTray(ctx, parent, job, -34, 52, cx - w / 2 + 8, cz + d / 2 + 11, onDip)
	ctx.spawnPos = Vector3.new(-24 + OFF.x, 3.4, 56 + OFF.z)
	ctx.spawnLook = Vector3.new(cx + OFF.x, 6, cz + OFF.z)
end


---------------------------------------------------------------- QUICK SITES
local function buildQuickFence(ctx, job, onDip)
	local parent = ctx.folder
	lotGround(parent, 170, 120, 41)
	local old = Color3.fromRGB(job.oldBody[1], job.oldBody[2], job.oldBody[3])
	-- L-shaped plank fence: long run + return, posts/caps = trim
	local function fenceRun(x1, z1, x2, z2, nx, nz)
		local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
		local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
		local m = model(parent, "PaintFence")
		-- vertical planks with gaps/shade variance (geometry, not flat panel)
		local n = math.floor(len / 1.55)
		for i = 0, n - 1 do
			local t = (i + 0.5) / n
			local px, pz = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
			local r = Random.new(900 + i + math.floor(x1))
			local hh = 8.6 + r:NextNumber(-0.25, 0.25)
			box(m, px, hh / 2, pz, 1.42, hh, 0.32, old, Enum.Material.WoodPlanks, yaw + 90,
				{ name = "FencePlank", collide = i % 6 == 0, shadow = true, tex = "wood", texFaces = "Back,Front" })
			box(m, px, hh + 0.12, pz, 1.42, 0.3, 0.4,
				Color3.new(old.R * 0.85, old.G * 0.85, old.B * 0.85), Enum.Material.Wood, yaw + 90,
				{ query = false })
		end
		-- horizontal rails behind
		for _, ry in ipairs({ 2.2, 6.8 }) do
			box(m, (x1 + x2) / 2 - nx * 0.35, ry, (z1 + z2) / 2 - nz * 0.35,
				len, 0.7, 0.3, C.woodDark, Enum.Material.Wood, yaw + 90, { query = false })
		end
		-- posts with cone caps (trim surfaces on the paint side)
		local posts = math.floor(len / 14)
		for i = 0, posts do
			local t = i / posts
			local px, pz = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
			box(m, px, 4.9, pz, 1.15, 9.8, 1.15, Color3.fromRGB(226, 220, 206),
				Enum.Material.Wood, yaw, { name = "FencePost", collide = true, shadow = true })
			P(m, Vector3.new(1.7, 1.1, 1.7), CFrame.new(px, 10.3, pz),
				Color3.fromRGB(210, 202, 186), Enum.Material.Wood,
				{ name = "PostCap", mesh = "cone", shadow = true })
			addSurf(ctx, px + nx * 0.66, 4.9, pz + nz * 0.66, 1.15, 9.4, nx, nz, "trim", job.trim, "Post")
		end
		addSurf(ctx, (x1 + x2) / 2 + nx * 0.24, 4.35, (z1 + z2) / 2 + nz * 0.24,
			len - 1, 8.5, nx, nz, "body", job.body, "Fence boards")
		-- plank shadow lines proud of paint plane
		for i = 1, n - 1 do
			local t = i / n
			local px, pz = x1 + (x2 - x1) * t + nx * 0.3, z1 + (z2 - z1) * t + nz * 0.3
			box(m, px, 4.35, pz, 0.14, 8.5, 0.1,
				Color3.new(old.R * 0.72, old.G * 0.72, old.B * 0.72),
				Enum.Material.SmoothPlastic, yaw + 90, { query = false })
		end
	end
	fenceRun(-42, -18, 42, -18, 0, 1)
	fenceRun(-42, -18, -42, 10, 1, 0)
	-- garden side dressing: beds, bushes, tree, birdbath, stepping stones
	makeTree(parent, 38, 22, 1.2, false)
	makeTree(parent, -66, 34, 1.0, true)
	for i = 0, 6 do makeBush(parent, -44 + i * 15, -11.5, 0.95) end
	box(parent, 0, 0.16, -11.5, 108, 0.32, 3.4, Color3.fromRGB(92, 66, 44),
		Enum.Material.Ground, 0, { name = "MulchBed", query = false })
	for i = 0, 5 do
		P(parent, Vector3.new(3.4, 0.35, 2.6), CFrame.new(-30 + i * 11, 0.18, 8 + (i % 2) * 3),
			C.concrete, Enum.Material.Concrete, { name = "SteppingStone", shape = Enum.PartType.Cylinder, collide = true })
	end
	-- birdbath: pedestal + basin + water
	P(parent, Vector3.new(4.6, 0.7, 0.7), CFrame.new(24, 2.3, 16) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { shape = Enum.PartType.Cylinder, shadow = true })
	P(parent, Vector3.new(0.7, 4.4, 4.4), CFrame.new(24, 4.9, 16) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { shape = Enum.PartType.Cylinder, shadow = true })
	P(parent, Vector3.new(0.25, 3.8, 3.8), CFrame.new(24, 5.15, 16) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(110, 160, 190), Enum.Material.Glass, { shape = Enum.PartType.Cylinder, transp = 0.25, refl = 0.4, query = false })
	ladder(parent, 30, -12.5, 180, 7, Vector3.new(30, 6.5, -15.5))
	-- DETAIL R1: backyard context -- neighbor house behind the fence,
	-- flower rows + gravel path in the empty foreground lawn
	makeHouse(parent, -6, -62, 0, { w = 42, d = 32, h = 19,
		wall = Color3.fromRGB(214, 198, 170), roof = Color3.fromRGB(96, 76, 64),
		porch = true, shutter = color3("sage"), name = "NeighborHouse" })
	makeTree(parent, 34, -44, 1.3, false)
	for i = 0, 9 do
		local fx = -40 + i * 8.6
		box(parent, fx, 0.3, -6.5, 6.5, 0.6, 2.6, Color3.fromRGB(92, 66, 44),
			Enum.Material.Ground, 0, { name = "FlowerBed", collide = true })
		for k = 0, 4 do
			local cols = { Color3.fromRGB(214, 120, 150), Color3.fromRGB(232, 196, 104),
				Color3.fromRGB(196, 110, 76), Color3.fromRGB(238, 226, 196) }
			P(parent, Vector3.new(0.55, 0.55, 0.55),
				CFrame.new(fx - 2.4 + k * 1.2, 1.05, -6.5 + (k % 2) * 0.7 - 0.35),
				cols[(i + k) % 4 + 1], Enum.Material.SmoothPlastic,
				{ name = "FlowerHead", shape = Enum.PartType.Ball, query = false })
			box(parent, fx - 2.4 + k * 1.2, 0.65, -6.5 + (k % 2) * 0.7 - 0.35,
				0.14, 0.7, 0.14, C.leafDark, Enum.Material.Grass, 0, { query = false })
		end
	end
	for i = 0, 16 do -- gravel path arrival -> tray -> fence (round 2: smaller stones, was huge slabs)
		box(parent, -28 + i * 1.35, 0.12, 40 - i * 2.1, 1.9, 0.16, 1.7,
			Color3.fromRGB(158, 150, 134), Enum.Material.Ground, 18 + (i % 3) * 7,
			{ name = "GravelPath", collide = true })
	end
	speckle(parent, -16, 22, 30, 44, 0.28, 60,
		{ Color3.fromRGB(150, 142, 128), Color3.fromRGB(190, 182, 164) },
		Enum.Material.Ground, 991, 0.3, 0.8)
	ctx.tapeParts = {}
	siteSignAndTray(ctx, parent, job, -40, 40, -18, 2, onDip)
	ctx.spawnPos = Vector3.new(-30 + OFF.x, 3.4, 44 + OFF.z)
	ctx.spawnLook = Vector3.new(0 + OFF.x, 5, -18 + OFF.z)
end

local function buildQuickShed(ctx, job, onDip)
	local parent = ctx.folder
	lotGround(parent, 150, 130, 53)
	local w, d, h = 25, 19, 10.5
	makeHouse(parent, 0, -10, 0, { w = w, d = d, h = h,
		wall = Color3.fromRGB(job.oldBody[1], job.oldBody[2], job.oldBody[3]),
		roof = Color3.fromRGB(96, 84, 74), door = Color3.fromRGB(140, 96, 62),
		shutter = nil, porch = false, garage = false, name = "GardenShed" })
	ctx.tapeParts = housePaintSurfaces(ctx, parent, 0, -10, w, d, h, job, false)
	-- potting bench, pots, tools, wood pile, path
	local bench = model(parent, "PottingBench")
	box(bench, -24, 3.4, 6, 12, 0.4, 3.4, C.wood, Enum.Material.WoodPlanks, 0, { collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		box(bench, -24 + sx * 5.4, 1.7, 6, 0.5, 3.4, 3.0, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	for i = 0, 4 do
		P(bench, Vector3.new(1.5, 1.5, 1.5), CFrame.new(-28 + i * 2.1, 4.35, 6),
			Color3.fromRGB(178, 104, 72), Enum.Material.Slate,
			{ name = "PlantPot", mesh = "cone", shadow = true })
		P(bench, Vector3.new(1.3, 1.1, 1.3), CFrame.new(-28 + i * 2.1, 5.4, 6),
			C.leaf, Enum.Material.Grass, { name = "PotPlant", shape = Enum.PartType.Ball, query = false })
	end
	for i = 0, 7 do -- log pile
		P(parent, Vector3.new(6, 1.15, 1.15),
			CFrame.new(24, 0.6 + math.floor(i / 4) * 1.15, -16 + (i % 4) * 1.3),
			C.trunk, Enum.Material.Wood, { name = "Log", shape = Enum.PartType.Cylinder, shadow = true })
	end
	makeTree(parent, -38, -26, 1.3, false)
	makeTree(parent, 40, 14, 1.05, true)
	for i = 0, 4 do makeBush(parent, -12 + i * 6.5, 5.5, 0.9) end
	box(parent, 0, 0.12, 22, 5, 0.24, 34, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Path", collide = true })
	ladder(parent, 9, 6.5, 180, 11, Vector3.new(9, 10.5, 3.8))
	-- DETAIL R3: shed foreground flower bed + watering can + crates
	for i = 0, 4 do
		local fx = 16 + i * 7
		box(parent, fx, 0.3, 18, 6, 0.6, 2.8, Color3.fromRGB(92, 66, 44),
			Enum.Material.Ground, 0, { name = "FlowerBed", collide = true })
		makeBush(parent, fx, 18, 0.7)
	end
	P(parent, Vector3.new(1.6, 1.6, 1.6), CFrame.new(10, 0.8, 14),
		Color3.fromRGB(84, 140, 72), Enum.Material.Metal,
		{ name = "WateringCan", shape = Enum.PartType.Cylinder, shadow = true })
	for i = 0, 2 do
		box(parent, -30 + i * 3.4, 1.1, 24, 3, 2.2, 3, C.wood,
			Enum.Material.WoodPlanks, i * 9, { name = "Crate", collide = true, shadow = true })
	end
	siteSignAndTray(ctx, parent, job, -30, 38, -14, 12, onDip)
	ctx.spawnPos = Vector3.new(-20 + OFF.x, 3.4, 42 + OFF.z)
	ctx.spawnLook = Vector3.new(0 + OFF.x, 6, -10 + OFF.z)
end

local function buildQuickRoom(ctx, job, onDip)
	local parent = ctx.folder
	-- interior set on a slab: wood floor, accent wall, side returns,
	-- wainscot, window + door frames, covered furniture, lamp, rug
	box(parent, 0, -0.5, 0, 130, 1, 110, Color3.fromRGB(120, 124, 118), Enum.Material.Concrete, 0,
		{ name = "Ground", collide = true, shadow = false })
	local floor = model(parent, "Room")
	for i = 0, 11 do -- floor planks with shade variance + grain
		box(floor, -33 + i * 6, 0.08, 2, 5.9, 0.18, 52,
			i % 2 == 0 and Color3.fromRGB(168, 128, 88) or Color3.fromRGB(156, 118, 80),
			Enum.Material.WoodPlanks, 0, { name = "FloorPlank", collide = true })
	end
	woodGrain(floor, 0, 2, 66, 48, 0.2, 26, 77)
	local old = Color3.fromRGB(job.oldBody[1], job.oldBody[2], job.oldBody[3])
	-- accent wall (paintable body) + wainscot band (trim) + crown (trim)
	box(floor, 0, 9, -24, 72, 18, 1.2, old, Enum.Material.SmoothPlastic, 0,
		{ name = "AccentWall", collide = true, shadow = true })
	addSurf(ctx, 0, 11.4, -23.3, 58, 12.4, 0, 1, "body", job.body, "Accent wall")
	box(floor, 0, 2.5, -23.2, 72, 5, 0.5, Color3.fromRGB(232, 228, 218), Enum.Material.Wood, 0,
		{ name = "Wainscot", shadow = true })
	addSurf(ctx, -6, 1.9, -22.88, 44, 3.4, 0, 1, "trim", job.trim, "Wainscot")
	for i = 0, 8 do -- wainscot stiles proud of paint
		box(floor, -32 + i * 8, 2.5, -22.8, 0.5, 4.7, 0.18, Color3.fromRGB(214, 208, 196),
			Enum.Material.Wood, 0, { query = false })
	end
	box(floor, 0, 5.15, -22.95, 72, 0.55, 0.7, C.trim, Enum.Material.Wood, 0, { name = "ChairRail", shadow = true })
	box(floor, 0, 17.6, -23.1, 72, 0.9, 0.8, C.trim, Enum.Material.Wood, 0, { name = "CrownMolding", shadow = true })
	addSurf(ctx, 0, 17.6, -22.62, 58, 0.9, 0, 1, "trim", job.trim, "Crown molding")
	-- side return walls (not paintable, warm neutral) + baseboards
	for _, sx in ipairs({ -1, 1 }) do
		box(floor, sx * 36, 9, 2, 1.2, 18, 54, Color3.fromRGB(224, 216, 200), Enum.Material.SmoothPlastic, 0,
			{ name = "SideWall", collide = true })
		box(floor, sx * 35.2, 0.7, 2, 0.4, 1.4, 54, C.trim, Enum.Material.Wood, 0, { query = false })
	end
	-- window with muntins + curtains on accent wall (tape target)
	local win = model(floor, "RoomWindow")
	box(win, -18, 11.5, -23.2, 11, 9.5, 0.6, C.trim, Enum.Material.Wood, 0, { name = "WinFrame", shadow = true })
	box(win, -18, 11.5, -23.0, 9.6, 8.1, 0.3, Color3.fromRGB(168, 196, 216), Enum.Material.Glass, 0,
		{ name = "WinGlass", transp = 0.15, refl = 0.45 })
	for i = -1, 1 do
		box(win, -18 + i * 3.2, 11.5, -22.8, 0.28, 8.1, 0.15, C.trim, Enum.Material.Wood, 0, { query = false })
		box(win, -18, 11.5 + i * 2.7, -22.8, 9.6, 0.28, 0.15, C.trim, Enum.Material.Wood, 0, { query = false })
	end
	box(win, -18, 16.9, -22.6, 14, 0.35, 0.35, C.metal, Enum.Material.Metal, 0, { query = false })
	for _, sx in ipairs({ -1, 1 }) do -- curtain folds
		for i = 0, 3 do
			P(win, Vector3.new(7.5, 0.85, 0.85),
				CFrame.new(-18 + sx * (6.2 + i * 0.55), 12.8, -22.5) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(196, 178, 158), Enum.Material.Fabric,
				{ name = "Curtain", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- door on accent wall right (trim frame paintable)
	box(floor, 20, 6.2, -23.15, 7.6, 12.4, 0.55, C.trim, Enum.Material.Wood, 0, { name = "DoorFrame", shadow = true })
	box(floor, 20, 6.0, -22.95, 6.4, 11.6, 0.4, Color3.fromRGB(150, 112, 78), Enum.Material.Wood, 0,
		{ name = "RoomDoor", collide = true })
	for _, py in ipairs({ 3.4, 8.6 }) do
		box(floor, 20, py, -22.7, 4.4, 4.2, 0.15, Color3.fromRGB(132, 98, 66), Enum.Material.Wood, 0, { query = false })
	end
	addSurf(ctx, 16.4, 6.2, -22.8, 1.2, 12.6, 0, 1, "trim", job.trim, "Door frame")
	addSurf(ctx, 23.6, 6.2, -22.8, 1.2, 12.6, 0, 1, "trim", job.trim, "Door frame")
	addSurf(ctx, 20, 12.9, -22.8, 8.4, 1.2, 0, 1, "trim", job.trim, "Door header")
	-- fireplace center-left: brick, mantel, hearth (not paintable)
	local fp = model(floor, "Fireplace")
	box(fp, 2, 5.5, -22.4, 12, 11, 2.2, Color3.fromRGB(154, 92, 74), Enum.Material.Brick, 0,
		{ name = "Fireplace", collide = true, shadow = true })
	box(fp, 2, 3.2, -21.2, 6.4, 5.6, 0.5, Color3.fromRGB(34, 30, 30), Enum.Material.Slate, 0, { name = "Firebox" })
	box(fp, 2, 11.4, -22.2, 13.4, 0.7, 3.0, C.woodDark, Enum.Material.Wood, 0, { name = "Mantel", shadow = true })
	box(fp, 2, 0.25, -20.4, 13, 0.5, 3.6, C.concreteDark, Enum.Material.Concrete, 0, { name = "Hearth", collide = true })
	for i = 0, 2 do
		P(fp, Vector3.new(4.2, 0.9, 0.9), CFrame.new(2, 1.1 + i * 0.7, -21.4),
			C.trunk, Enum.Material.Wood, { name = "FireLog", shape = Enum.PartType.Cylinder, query = false })
	end
	-- furniture under drop cloths (draped blobs + cloth skirts)
	local function covered(x, z, w, d, hgt)
		local m = model(floor, "CoveredFurniture")
		box(m, x, hgt / 2, z, w, hgt, d, Color3.fromRGB(216, 208, 190), Enum.Material.Fabric, 0,
			{ name = "DropClothCover", collide = true, shadow = true })
		P(m, Vector3.new(w * 0.96, hgt * 0.7, d * 0.96), CFrame.new(x, hgt + 0.4, z),
			Color3.fromRGB(226, 218, 200), Enum.Material.Fabric,
			{ name = "ClothDrape", shape = Enum.PartType.Ball, shadow = true })
		for i = 0, 4 do -- cloth fold strips down the front
			box(m, x - w / 2 + (i + 0.5) * w / 5, hgt / 2, z + d / 2 + 0.09, 0.5, hgt * 0.94, 0.16,
				Color3.fromRGB(198, 188, 168), Enum.Material.Fabric, 0, { query = false })
		end
		for i = 1, 6 do
			local r = Random.new(math.floor(x * 10) + i)
			box(m, x + r:NextNumber(-w / 2, w / 2), hgt + r:NextNumber(0.4, 1.1), z + r:NextNumber(-d / 2, d / 2),
				r:NextNumber(0.4, 1), 0.08, r:NextNumber(0.4, 1), color3(job.body),
				Enum.Material.SmoothPlastic, r:NextNumber(0, 180), { query = false })
		end
	end
	covered(-16, 6, 15, 6.5, 4.6)   -- sofa
	covered(14, 10, 8, 8, 3.4)      -- armchair + table
	covered(26, -6, 6, 12, 6.4)     -- bookcase
	-- rug rolled up + floor lamp + ladder
	P(floor, Vector3.new(16, 1.7, 1.7), CFrame.new(-26, 0.95, 16),
		Color3.fromRGB(146, 84, 76), Enum.Material.Fabric,
		{ name = "RolledRug", shape = Enum.PartType.Cylinder, shadow = true })
	P(floor, Vector3.new(9, 0.32, 0.32), CFrame.new(30, 4.5, 14) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { shape = Enum.PartType.Cylinder })
	P(floor, Vector3.new(3.4, 3.8, 3.8), CFrame.new(30, 9.6, 14) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(238, 226, 200), Enum.Material.Fabric, { name = "LampShade", mesh = "cone" })

	-- room dressing: rug, leaning frames, plant, ceiling beams, baseboard
	box(floor, -2, 0.24, 8, 34, 0.14, 22, Color3.fromRGB(150, 92, 82), Enum.Material.Fabric, 0,
		{ name = "Rug", query = false })
	box(floor, -2, 0.33, 8, 30, 0.06, 18, Color3.fromRGB(172, 116, 100), Enum.Material.Fabric, 0, { query = false })
	box(floor, -2, 0.38, 8, 20, 0.06, 11, Color3.fromRGB(196, 158, 128), Enum.Material.Fabric, 0, { query = false })
	for i, fx in ipairs({ -30, -25.5 }) do
		box(floor, fx, 4.4, -20.5, 4.2, 6.4, 0.4, C.woodDark, Enum.Material.Wood, 0,
			{ name = "LeaningFrame", shadow = true })
		box(floor, fx, 4.4, -20.2, 3.4, 5.6, 0.2, i == 1 and color3("sage") or color3("butter"),
			Enum.Material.SmoothPlastic, 0, { query = false })
	end
	P(floor, Vector3.new(2.6, 2.6, 2.6), CFrame.new(31, 1.3, -18),
		Color3.fromRGB(178, 104, 72), Enum.Material.Slate, { name = "PlantPot", mesh = "cone", shadow = true })
	for i = 0, 5 do
		local a = i * 1.05
		P(floor, Vector3.new(3.6, 1.1, 1.1),
			CFrame.new(31 + math.cos(a) * 1.6, 4.6 + (i % 3) * 0.8, -18 + math.sin(a) * 1.6),
			C.leaf, Enum.Material.Grass, { name = "PlantLeaf", shape = Enum.PartType.Ball, query = false })
	end
	for i = 0, 4 do
		box(floor, -28 + i * 14, 18.4, 2, 1.6, 1.4, 54, C.woodDark, Enum.Material.Wood, 0,
			{ name = "CeilingBeam", shadow = true })
	end
	box(floor, 0, 0.7, -22.9, 72, 1.4, 0.35, C.trim, Enum.Material.Wood, 0, { query = false })
	ladder(parent, 10, -16.5, 180, 13, Vector3.new(10, 12.5, -19.4))
	ctx.tapeParts = {}
	for _, p in ipairs(tapeRect(parent, -18, 11.5, -22.9, 11.4, 9.9, 0, 1)) do table.insert(ctx.tapeParts, p) end
	for _, p in ipairs(tapeRect(parent, 0, 5.15, -22.7, 70, 0.9, 0, 1)) do table.insert(ctx.tapeParts, p) end
	siteSignAndTray(ctx, parent, job, -26, 34, 0, -12, onDip)
	ctx.spawnPos = Vector3.new(-16 + OFF.x, 3.4, 38 + OFF.z)
	ctx.spawnLook = Vector3.new(0 + OFF.x, 9, -24 + OFF.z)
end

local function buildQuickGarage(ctx, job, onDip)
	local parent = ctx.folder
	lotGround(parent, 160, 140, 67)
	local old = Color3.fromRGB(job.oldBody[1], job.oldBody[2], job.oldBody[3])
	-- garage block: front wall + double door (body), frame (trim), roof
	local g = model(parent, "GarageBlock")
	box(g, 0, 0.6, -16, 58, 1.2, 34, C.concreteDark, Enum.Material.Concrete, 0,
		{ name = "Foundation", collide = true })
	box(g, 0, 10.5, -16, 56, 19, 32, old, Enum.Material.WoodPlanks, 0,
		{ name = "GarageWalls", collide = true, shadow = true, tex = "siding", texFaces = "Back,Front,Left,Right" })
	sidingLines(g, 0, 10.5, 0.12, 56, 19, 0, 1, old)
	-- pitched roof + fascia + gutters
	local roofC = Color3.fromRGB(88, 82, 80)
	for _, s in ipairs({ 1, -1 }) do
		LP(g, CFrame.new(0, 0, -16), 0, 23.2, s * 8.4, 60, 0.55, 19, roofC, Enum.Material.Slate,
			s * 24, 0, 0, { name = "GarageRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
		for r = 1, 5 do
			LP(g, CFrame.new(0, 0, -16), 0, 20.6 + r * 1.05, s * (16.4 - r * 2.6), 60, 0.16, 1.0,
				Color3.new(roofC.R * 0.8, roofC.G * 0.8, roofC.B * 0.8), Enum.Material.Slate,
				s * 24, 0, 0, { query = false })
		end
	end
	P(g, Vector3.new(60, 0.8, 0.8), CFrame.new(0, 27.2, -16), Color3.fromRGB(70, 66, 64),
		Enum.Material.Slate, { name = "RidgeRoll", shape = Enum.PartType.Cylinder })
	box(g, 0, 20.3, 1.6, 60, 0.9, 0.3, C.trim, Enum.Material.SmoothPlastic, 0, { name = "Fascia", shadow = true })
	addSurf(ctx, 0, 20.3, 1.82, 58, 0.95, 0, 1, "trim", job.trim, "Fascia")
	-- double door: 4 panel rows x 2, recessed panels, windows row, handle
	local doorC = Color3.fromRGB(186, 184, 178)
	box(g, 0, 7.6, 0.35, 34, 14.4, 0.5, doorC, Enum.Material.Metal, 0,
		{ name = "GarageDoor", collide = true, shadow = true, tex = "metal", texFaces = "Back" })
	for row = 0, 3 do
		for col = 0, 3 do
			box(g, -12.75 + col * 8.5, 2.9 + row * 3.55, 0.68, 7.4, 2.7, 0.18,
				Color3.new(doorC.R * 0.88, doorC.G * 0.88, doorC.B * 0.88), Enum.Material.Metal, 0,
				{ name = "DoorPanel", query = false })
		end
		box(g, 0, 1.35 + row * 3.55, 0.72, 34, 0.3, 0.15, C.concreteDark, Enum.Material.Metal, 0, { query = false })
	end
	for col = 0, 3 do -- top windows
		box(g, -12.75 + col * 8.5, 13.6, 0.7, 6.2, 1.7, 0.16, C.glass, Enum.Material.Glass, 0,
			{ name = "DoorWindow", transp = 0.2, refl = 0.4, query = false })
	end
	box(g, 0, 7.6, 0.78, 0.5, 14.4, 0.15, C.concreteDark, Enum.Material.Metal, 0, { query = false })
	P(g, Vector3.new(2.6, 0.4, 0.4), CFrame.new(0, 6.4, 0.95), C.black, Enum.Material.Metal,
		{ name = "DoorHandle", shape = Enum.PartType.Cylinder, query = false })
	addSurf(ctx, 0, 7.6, 0.86, 33.4, 13.8, 0, 1, "body", job.body, "Garage door")
	-- front wall wings beside door (body) + frame trim around door
	addSurf(ctx, -22.5, 10.5, 0.12, 10.6, 18.4, 0, 1, "body", job.body, "Front wall left")
	addSurf(ctx, 22.5, 10.5, 0.12, 10.6, 18.4, 0, 1, "body", job.body, "Front wall right")
	addSurf(ctx, 0, 16.6, 0.3, 36.4, 2.2, 0, 1, "body", job.body, "Header wall")
	addSurf(ctx, -17.9, 7.6, 0.5, 1.6, 15.2, 0, 1, "trim", job.trim, "Door frame")
	addSurf(ctx, 17.9, 7.6, 0.5, 1.6, 15.2, 0, 1, "trim", job.trim, "Door frame")
	addSurf(ctx, 0, 15.5, 0.5, 37.4, 1.4, 0, 1, "trim", job.trim, "Door header trim")
	-- carriage lights + house number + side window
	for _, sx in ipairs({ -1, 1 }) do
		box(g, sx * 20.5, 14.6, 0.7, 0.95, 1.6, 0.6, C.black, Enum.Material.Metal, 0, { shadow = true })
		box(g, sx * 20.5, 14.55, 1.05, 0.65, 1.2, 0.2, Color3.fromRGB(246, 236, 205),
			Enum.Material.Glass, 0, { transp = 0.25, query = false })
	end
	driveway(parent, 0, 26, 38, 50)
	makeCar(parent, -34, 30, 8, Color3.fromRGB(96, 110, 128), "HomeownerCar")
	-- DETAIL R3: basketball hoop + bins + hose coil dress the driveway
	P(parent, Vector3.new(0.55, 13, 0.55), CFrame.new(30, 6.5, 22) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "HoopPole", shape = Enum.PartType.Cylinder, collide = true })
	box(parent, 30, 13.4, 20.2, 5.6, 3.8, 0.3, C.white, Enum.Material.SmoothPlastic, 0,
		{ name = "Backboard", shadow = true })
	box(parent, 30, 13.4, 20.0, 2.2, 1.6, 0.12, Color3.fromRGB(196, 52, 48),
		Enum.Material.SmoothPlastic, 0, { query = false })
	P(parent, Vector3.new(0.22, 1.8, 1.8), CFrame.new(30, 11.6, 18.9),
		Color3.fromRGB(240, 120, 40), Enum.Material.Metal,
		{ name = "Rim", shape = Enum.PartType.Cylinder, query = false })
	for i, col in ipairs({ Color3.fromRGB(70, 110, 70), Color3.fromRGB(60, 64, 72) }) do
		box(parent, 36 + i * 3.4, 2.1, 6, 3, 4.2, 3, col, Enum.Material.SmoothPlastic, 0,
			{ name = "Bin", collide = true, shadow = true })
		box(parent, 36 + i * 3.4, 4.35, 6, 3.3, 0.35, 3.3,
			Color3.new(col.R * 0.8, col.G * 0.8, col.B * 0.8),
			Enum.Material.SmoothPlastic, 0, { name = "BinLid", shadow = true })
	end
	makeTree(parent, 44, 6, 1.2, false)
	makeTree(parent, -48, -30, 1.1, true)
	for i = 0, 4 do makeBush(parent, -24 + i * 12, 3.6, 0.9) end
	for i = 0, 2 do -- DEEP4 segmented street (crisp asphalt tex)
		box(parent, -53.4 + i * 53.4, 0.02, 56, 53.4, 0.18, 15, C.asphalt, Enum.Material.Asphalt, 0,
			{ name = "Street", collide = true, tex = "asphalt", texFaces = "Top" })
	end
	makeMailbox(parent, 26, 47, 180)
	ladder(parent, 24, 5.2, 180, 16, Vector3.new(24, 15.5, 2.4))
	ctx.tapeParts = {}
	for _, p in ipairs(tapeRect(parent, 0, 7.6, 0.95, 35.6, 15.4, 0, 1)) do table.insert(ctx.tapeParts, p) end
	siteSignAndTray(ctx, parent, job, -38, 44, -24, 12, onDip)
	-- WAVE2 quick surroundings: neighbor hedge + chalk hopscotch + bike
	for i = 0, 4 do makeBush(parent, -52, -6 + i * 11, 1.15) end
	for i = 0, 3 do
		box(parent, 12, 0.3, 34 + i * 3.4, 2.5, 0.05, 2.5, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "Wave2Hopscotch", query = false, transp = 0.35 })
	end
	P(parent, Vector3.new(0.22, 2.6, 2.6), CFrame.new(-44, 1.35, 38),
		C.black, Enum.Material.Rubber, { name = "Wave2BikeWheel", shape = Enum.PartType.Cylinder, collide = true })
	P(parent, Vector3.new(0.22, 2.6, 2.6), CFrame.new(-44, 1.35, 43.5),
		C.black, Enum.Material.Rubber, { name = "Wave2BikeWheel", shape = Enum.PartType.Cylinder, collide = true })
	box(parent, -44, 2.3, 40.7, 0.28, 0.28, 5.4, color3("brick_red"), Enum.Material.Metal, 0,
		{ name = "Wave2BikeFrame", shadow = true })
	ctx.spawnPos = Vector3.new(-28 + OFF.x, 3.4, 48 + OFF.z)
	ctx.spawnLook = Vector3.new(0 + OFF.x, 9, 0 + OFF.z)
end

local SITE_BUILDERS = {
	quick_fence = buildQuickFence,
	quick_shed = buildQuickShed,
	quick_room = buildQuickRoom,
	quick_garage = buildQuickGarage,
	maple_house = function(ctx, job, onDip)
		buildBigHouse(ctx, job, { w = 56, d = 44, h = 23, garage = false, seed = 101,
			roof = Color3.fromRGB(104, 88, 78), shutter = Color3.fromRGB(88, 104, 84),
			carColor = Color3.fromRGB(150, 70, 60) }, onDip)
	end,
	teal_cottage = function(ctx, job, onDip)
		buildBigHouse(ctx, job, { w = 56, d = 44, h = 24, garage = true, seed = 202,
			roof = Color3.fromRGB(76, 80, 88), shutter = color3("cream"),
			carColor = Color3.fromRGB(70, 96, 120) }, onDip)
	end,
	navy_farmhouse = function(ctx, job, onDip)
		buildBigHouse(ctx, job, { w = 62, d = 48, h = 27, garage = true, seed = 303,
			roof = Color3.fromRGB(92, 76, 66), shutter = color3("white"),
			carColor = Color3.fromRGB(52, 56, 64) }, onDip)
	end,
}


---------------------------------------------------------------- HUB
local function buildPaintTruck(parent, x, z, yawDeg)
	local m = model(parent, "PaintTruck")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local bodyC = Color3.fromRGB(240, 240, 236)
	local accent = color3("teal")
	-- cab: hood wedge, raked glass, bumper, grille, lamps, mirrors
	LP(m, base, 0, 2.6, 8.6, 6.4, 3.4, 5.2, bodyC, Enum.Material.Metal, 0, 0, 0,
		{ name = "TruckCab", collide = true, shadow = true })
	LP(m, base, 0, 4.9, 7.6, 6.2, 2.6, 4.6, bodyC, Enum.Material.Metal, 0, 0, 0,
		{ name = "TruckCabTop", shadow = true })
	LP(m, base, 0, 4.4, 11.2, 6.0, 1.7, 1.6, bodyC, Enum.Material.Metal, -18, 0, 0,
		{ name = "TruckHood", wedge = true, shadow = true })
	LP(m, base, 0, 5.1, 9.95, 5.6, 2.0, 0.25, C.glass, Enum.Material.Glass, -16, 0, 0,
		{ name = "Windshield", refl = 0.55 })
	LP(m, base, 0, 1.7, 11.9, 6.6, 1.1, 0.7, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "Bumper" })
	LP(m, base, 0, 3.0, 11.35, 4.6, 1.3, 0.3, C.black, Enum.Material.Metal, 0, 0, 0, { query = false })
	for _, sx in ipairs({ -1, 1 }) do
		LP(m, base, sx * 2.5, 3.15, 11.4, 1.15, 0.85, 0.3, Color3.fromRGB(246, 238, 205),
			Enum.Material.Glass, 0, 0, 0, { name = "Headlamp", query = false })
		LP(m, base, sx * 3.5, 5.2, 9.2, 0.25, 1.3, 0.9, C.black, Enum.Material.Metal, 0, 0, 0,
			{ name = "Mirror", query = false })
		LP(m, base, sx * 3.25, 3.9, 2.0, 0.18, 1.5, 17, accent, Enum.Material.Metal, 0, 0, 0,
			{ name = "TruckStripe", query = false })
	end
	-- box body with roll-up door slats + side sign panel
	LP(m, base, 0, 5.4, -3.4, 6.6, 7.6, 15.5, bodyC, Enum.Material.Metal, 0, 0, 0,
		{ name = "TruckBox", collide = true, shadow = true })
	for i = 0, 6 do
		LP(m, base, 0, 2.4 + i * 1.05, -11.25, 5.6, 0.22, 0.18, C.concreteDark,
			Enum.Material.Metal, 0, 0, 0, { query = false })
	end
	-- ladder rack on top: two ladders + planks
	for _, sx in ipairs({ -1.6, 1.6 }) do
		for _, rx in ipairs({ -0.8, 0.8 }) do
			LP(m, base, sx + rx, 9.7, -3.4, 0.24, 0.4, 14.5, Color3.fromRGB(176, 180, 186),
				Enum.Material.Metal, 0, 0, 0, { name = "RackLadder", query = false })
		end
		for i = 0, 9 do
			LP(m, base, sx, 9.7, -10 + i * 1.45, 1.7, 0.2, 0.24, C.metal,
				Enum.Material.Metal, 0, 0, 0, { query = false })
		end
	end
	-- wheels with hubcaps + mudflaps
	for _, wz in ipairs({ 8.2, -6.4, -9.2 }) do
		for _, sx in ipairs({ -1, 1 }) do
			P(m, Vector3.new(1.1, 3.1, 3.1), base * CFrame.new(sx * 3.1, 1.55, wz),
				C.black, Enum.Material.Rubber, { name = "Wheel", shape = Enum.PartType.Cylinder, shadow = true })
			P(m, Vector3.new(0.3, 1.5, 1.5), base * CFrame.new(sx * 3.7, 1.55, wz),
				C.metal, Enum.Material.Metal, { name = "Hubcap", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- DETAIL R10 truck finish: cab sides were blank white slab (no
	-- side glass at all) and the box was a plain white volume.
	-- Solid glossy side glass + door seams/handles/steps, swatch
	-- mural stripes down the box, panel seams, rear-door frame/
	-- hinges/handle, taillights and the mudflaps the comment above
	-- always claimed. Decorative parked only.
	for _, sx in ipairs({ -1, 1 }) do
		LP(m, base, sx * 3.16, 5.25, 7.7, 0.18, 1.9, 3.6, C.glass, Enum.Material.Glass, 0, 0, 0,
			{ name = "SideGlass", refl = 0.55, query = false })
		LP(m, base, sx * 3.22, 5.25, 7.7, 0.1, 2.05, 0.22, C.black, Enum.Material.Metal, 0, 0, 0, { name = "GlassPillar", query = false })
		LP(m, base, sx * 3.24, 3.6, 6.1, 0.1, 3.2, 0.16, C.concreteDark, Enum.Material.Metal, 0, 0, 0, { name = "DoorSeam", query = false })
		LP(m, base, sx * 3.28, 4.15, 6.7, 0.14, 0.28, 1.1, C.black, Enum.Material.Metal, 0, 0, 0, { name = "DoorHandle", query = false })
		LP(m, base, sx * 3.45, 1.15, 7.6, 0.9, 0.28, 3.2, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "CabStep", collide = true })
		-- swatch mural: five paint stripes with drip ends on the box
		for i, cid in ipairs({ "brick_red", "butter", "sage", "teal", "slate_blue" }) do
			local sy = 8.3 - i * 0.95
			LP(m, base, sx * 3.34, sy, -3.4, 0.12, 0.8, 13.5, color3(cid), Enum.Material.SmoothPlastic, 0, 0, 0,
				{ name = "SwatchStripe", query = false, refl = 0.15 })
			LP(m, base, sx * 3.34, sy - 0.75, -9.6 + i * 1.7, 0.12, 0.75, 0.55, color3(cid), Enum.Material.SmoothPlastic, 0, 0, 0,
				{ name = "SwatchDrip", query = false, refl = 0.15 })
		end
		for _, pz in ipairs({ -8.5, -3.4, 1.7 }) do -- box panel seams over mural
			LP(m, base, sx * 3.38, 5.4, pz, 0.08, 7.2, 0.18, C.concreteDark, Enum.Material.Metal, 0, 0, 0, { name = "BoxSeam", query = false })
		end
		LP(m, base, sx * 2.9, 2.2, -11.3, 1.0, 1.5, 0.25, Color3.fromRGB(170, 36, 32), Enum.Material.Glass, 0, 0, 0, { name = "Taillight", query = false })
		for _, wz in ipairs({ -4.6, -7.4, -10.9 }) do
			LP(m, base, sx * 3.1, 0.85, wz, 1.15, 1.7, 0.22, Color3.fromRGB(24, 24, 28), Enum.Material.Rubber, 0, 0, 0, { name = "Mudflap", query = false })
		end
	end
	-- rear roll-up door frame, hinges, pull handle, plate
	LP(m, base, 0, 8.95, -11.28, 6.0, 0.5, 0.3, C.concreteDark, Enum.Material.Metal, 0, 0, 0, { name = "RearDoorHeader", query = false })
	for _, sx in ipairs({ -1, 1 }) do
		LP(m, base, sx * 2.95, 5.4, -11.28, 0.45, 7.4, 0.3, C.concreteDark, Enum.Material.Metal, 0, 0, 0, { name = "RearDoorPost", query = false })
		for _, hy in ipairs({ 3.2, 5.6, 8.0 }) do
			LP(m, base, sx * 2.6, hy, -11.42, 0.55, 0.4, 0.18, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RearHinge", query = false })
		end
	end
	LP(m, base, 0, 2.0, -11.45, 2.4, 0.35, 0.25, C.black, Enum.Material.Metal, 0, 0, 0, { name = "RearPull", query = false })
	LP(m, base, -1.9, 1.35, -11.4, 1.9, 0.95, 0.14, C.white, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Plate", query = false })
	-- paint cans + buckets by the rear doors
	paintCan(m, x + 5.2, 0, z - 12.5, "sage", 1.2)
	paintCan(m, x + 6.8, 0, z - 11.2, "white", 1.0)
	paintCan(m, x - 5.4, 0, z - 12.2, "teal", 1.1)
	return m
end

local function buildShop(parent)
	local m = model(parent, "PaintShop")
	local cx, cz = -70, -78
	local wallC = Color3.fromRGB(216, 206, 188)
	local accent = color3("teal")
	-- Round 3: hollow shell (was one solid box with fake shelves
	-- behind glass). Real enterable interior; exterior look kept.
	box(m, cx, 9, cz - 19.7, 74, 18, 0.6, wallC, Enum.Material.Brick, 0,
		{ name = "ShopBackWall", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front" })
	for _, sx in ipairs({ -1, 1 }) do
		box(m, cx + sx * 36.7, 9, cz, 0.6, 18, 40, wallC, Enum.Material.Brick, 0,
			{ name = "ShopSideWall", collide = true, shadow = true, tex = "brick", texFaces = "Left,Right" })
	end
	-- front: header band + piers; glass bay left, door opening, swatch wing right
	box(m, cx, 14.5, cz + 19.7, 74, 7, 0.6, wallC, Enum.Material.Brick, 0,
		{ name = "ShopHeader", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front" })
	box(m, cx - 35.5, 5.5, cz + 19.7, 3, 11, 0.6, wallC, Enum.Material.Brick, 0,
		{ name = "ShopPier", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front,Left,Right" })
	box(m, cx + 6.5, 5.5, cz + 19.7, 7, 11, 0.6, wallC, Enum.Material.Brick, 0,
		{ name = "ShopPier", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front,Left,Right" })
	box(m, cx + 27, 5.5, cz + 19.7, 20, 11, 0.6, wallC, Enum.Material.Brick, 0,
		{ name = "ShopSwatchWing", collide = true, shadow = true, tex = "brick", texFaces = "Back" })
	box(m, cx, 0.25, cz, 73, 0.5, 39, Color3.fromRGB(198, 194, 186), Enum.Material.Concrete, 0,
		{ name = "ShopFloor", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 17.7, cz, 73, 0.5, 39, C.white, Enum.Material.Concrete, 0, -- WAVE4 texture: was largest flat SmoothPlastic
		{ name = "ShopCeiling", collide = true })
	-- interior paint: warm walls inside (thin liners)
	box(m, cx, 8.5, cz - 19.3, 72, 17, 0.15, Color3.fromRGB(238, 230, 214), Enum.Material.Concrete, 0, -- WAVE4 plaster texture + jitter
		{ name = "ShopInnerWall", query = false, tex = "stucco", texFaces = "Back" })
	-- floor tile seams
	for i = -3, 3 do
		box(m, cx + i * 10, 0.53, cz, 0.18, 0.06, 38, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	-- gondola aisles: shelf units with cans + rollers (walk between)
	for _, gx in ipairs({ cx - 24, cx - 8, cx + 8 }) do
		box(m, gx, 3.4, cz - 2, 3.2, 6.8, 22, C.woodDark, Enum.Material.Wood, 0,
			{ name = "Gondola", collide = true, shadow = true, tex = "wood", texFaces = "Left,Right" })
		for lvl = 0, 2 do
			for _, sx in ipairs({ -1, 1 }) do
				box(m, gx + sx * 2.0, 1.8 + lvl * 2.2, cz - 2, 1.4, 0.25, 21, C.wood, Enum.Material.WoodPlanks, 0,
					{ query = false })
				for i = 0, 3 do
					paintCan(m, gx + sx * 2.0, 1.95 + lvl * 2.2, cz - 8.5 + i * 5.2,
						PALETTE[(i + lvl * 2 + (sx > 0 and 3 or 0)) % #PALETTE + 1].id, 0.8)
				end
			end
		end
		sign(m, gx, 7.9, cz + 9.2, 6.5, 1.7, 180, "PAINT", "every color on the wall", accent, C.white)
	end
	-- counter + register near the door (shopkeeper stands behind it)
	box(m, cx + 22, 2.2, cz + 10, 14, 4.4, 3.4, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "Counter", collide = true, shadow = true, tex = "wood", texFaces = "Back,Top" })
	box(m, cx + 22, 4.6, cz + 10, 14.6, 0.4, 4.0, C.woodDark, Enum.Material.Wood, 0,
		{ name = "CounterTop", shadow = true })
	box(m, cx + 18, 5.6, cz + 10, 2.6, 1.7, 2.2, C.black, Enum.Material.Metal, 0, { name = "Register" })
	box(m, cx + 18, 6.1, cz + 11.2, 2.0, 1.0, 0.2, Color3.fromRGB(140, 230, 170), Enum.Material.Neon, 0,
		{ name = "RegisterScreen", query = false })
	paintCan(m, cx + 25, 4.8, cz + 10, "teal", 0.9)
	paintCan(m, cx + 27.4, 4.8, cz + 10.4, "butter", 0.9)
	-- interior color wall on the back wall (the palette, inside too)
	for i, c in ipairs(PALETTE) do
		local col = (i - 1) % 6
		local row = math.floor((i - 1) / 6)
		box(m, cx - 25 + col * 10, 12.6 - row * 3.4, cz - 19.15, 8.6, 2.8, 0.25,
			color3(c.id), Enum.Material.SmoothPlastic, 0,
			{ name = "InnerSwatch_" .. c.id, refl = 0.15, query = false })
	end
	sign(m, cx, 15.6, cz - 19.1, 30, 2.6, 180, "COLOR WALL", "pick it here, dip it at the site tray", C.black, C.white)
	-- pendant lights + entry rug + plant
	for _, px in ipairs({ cx - 20, cx, cx + 20 }) do
		P(m, Vector3.new(0.18, 3.4, 0.18), CFrame.new(px, 15.8, cz + 2) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { query = false, shape = Enum.PartType.Cylinder })
		P(m, Vector3.new(2.6, 1.8, 2.6), CFrame.new(px, 13.9, cz + 2),
			accent, Enum.Material.Metal, { name = "PendantShade", mesh = "cone", shadow = true })
		pointLight(box(m, px, 13.2, cz + 2, 0.7, 0.7, 0.7, Color3.fromRGB(255, 244, 214),
			Enum.Material.Neon, 0, { name = "PendantBulb", query = false }), Color3.fromRGB(255, 240, 214), 1.1, 34)
	end
	box(m, cx + 14, 0.56, cz + 15, 10, 0.12, 7, accent, Enum.Material.Fabric, 0,
		{ name = "EntryRug", query = false })
	P(m, Vector3.new(2.2, 3.4, 3.4), CFrame.new(cx - 32, 1.7, cz + 15) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(154, 96, 76), Enum.Material.Brick,
		{ name = "ShopPlantPot", shape = Enum.PartType.Cylinder, collide = true })
	makeBush(m, cx - 32, cz + 15, 1.15)
	box(m, cx, 1.6, cz + 20.2, 74, 3.2, 0.6, Color3.fromRGB(154, 96, 76), Enum.Material.Brick, 0,
		{ name = "BrickBase", shadow = true })
	box(m, cx, 18.6, cz, 76, 1.4, 42, accent, Enum.Material.Slate, 0, -- WAVE4 roof-cap texture
		{ name = "Parapet", shadow = true })
	box(m, cx, 17.7, cz + 20.6, 76, 0.7, 1.2, C.trim, Enum.Material.SmoothPlastic, 0,
		{ name = "Cornice", shadow = true })
	-- big fascia sign + striped awning (wedge ends)
	sign(m, cx, 15.2, cz + 20.8, 46, 5.2, 180, "TRUECOAT PAINT SUPPLY",
		"rollers - brushes - scaffold - color matching", accent, C.white)
	for i = 0, 11 do
		box(m, cx - 27.5 + i * 5, 11.3, cz + 23.4, 5, 0.35, 6.4,
			i % 2 == 0 and accent or C.white, Enum.Material.Fabric, 0,
			{ name = "AwningStripe", shadow = true })
	end
	-- storefront glass with mullions, door, interior shelves + cans
	box(m, cx - 16, 5.6, cz + 20.25, 38, 8.6, 0.4, C.glass, Enum.Material.Glass, 0,
		{ name = "ShopGlass", transp = 0.32, refl = 0.4, collide = true })
	for i = 0, 6 do
		box(m, cx - 35 + i * 6.3, 5.6, cz + 20.5, 0.45, 8.6, 0.3, C.black, Enum.Material.Metal, 0, { query = false })
	end
	box(m, cx - 16, 9.9, cz + 20.5, 38, 0.5, 0.3, C.black, Enum.Material.Metal, 0, { query = false })
	box(m, cx - 16, 1.5, cz + 20.5, 38, 0.6, 0.35, C.black, Enum.Material.Metal, 0, { query = false })
	-- window display ledge inside the glass (real interior behind it now)
	box(m, cx - 16, 1.9, cz + 18.2, 36, 0.35, 2.2, C.wood, Enum.Material.Wood, 0,
		{ name = "WindowLedge", collide = true })
	for i = 0, 7 do
		paintCan(m, cx - 31 + i * 4.3, 2.1, cz + 18.2, PALETTE[i % #PALETTE + 1].id, 1.0)
	end
	-- entry door OPEN (round 3: walk in) + steps + planters
	box(m, cx + 10.6, 5.2, cz + 17.2, 0.5, 10.4, 6.4, accent, Enum.Material.Metal, 0,
		{ name = "ShopDoorOpen", collide = true, shadow = true })
	box(m, cx + 10.6, 6.8, cz + 17.2, 0.25, 6.4, 5.0, C.glass, Enum.Material.Glass, 0,
		{ transp = 0.2, refl = 0.4, query = false })
	P(m, Vector3.new(0.4, 0.4, 0.4), CFrame.new(cx + 10.2, 5.0, cz + 14.6), C.yellow,
		Enum.Material.Metal, { shape = Enum.PartType.Ball, query = false })
	sign(m, cx + 14, 12.3, cz + 20.6, 9, 2.0, 180, "OPEN", "come in -- counter inside", accent, C.white)
	box(m, cx + 14, 0.35, cz + 22.6, 11, 0.7, 3.4, C.concrete, Enum.Material.Concrete, 0,
		{ name = "ShopStep", collide = true })
	-- COLOR SWATCH WALL: the palette as big chips with names (right wing)
	box(m, cx + 30, 7.5, cz + 20.3, 13, 13, 0.5, Color3.fromRGB(244, 242, 238),
		Enum.Material.SmoothPlastic, 0, { name = "SwatchWall", shadow = true })
	for i, c in ipairs(PALETTE) do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		box(m, cx + 26.8 + col * 6.4, 12.2 - row * 2.45, cz + 20.75, 5.6, 2.1, 0.3,
			color3(c.id), Enum.Material.SmoothPlastic, 0,
			{ name = "Swatch_" .. c.id, refl = 0.18, query = false })
	end
	sign(m, cx + 30, 15.6, cz + 20.8, 13, 2.4, 180, "COLOR WALL", nil, C.black, C.white)

	-- WAVE2 D1: shop interior second layer -- tint/mixing desk, sample
	-- boards, runner rug, queue rope, ceiling fan. Enterable space no
	-- longer reads as gondolas + counter only.
	box(m, cx + 28, 2.6, cz - 12, 10, 5.2, 4.6, C.metal, Enum.Material.Metal, 0,
		{ name = "Wave2TintMachine", collide = true, shadow = true })
	for i = 0, 4 do
		P(m, Vector3.new(0.7, 2.2, 0.7), CFrame.new(cx + 24.6 + i * 1.7, 6.4, cz - 12) * CFrame.Angles(0, 0, math.rad(90)),
			color3(PALETTE[i + 1].id), Enum.Material.SmoothPlastic,
			{ name = "Wave2TintCanister", shape = Enum.PartType.Cylinder, query = false })
	end
	box(m, cx + 28, 5.45, cz - 12, 9.4, 0.35, 4.0, C.woodDark, Enum.Material.Wood, 0,
		{ name = "Wave2TintDeskTop", shadow = true })
	sign(m, cx + 28, 9.6, cz - 14.2, 11, 2.0, 180, "TINT BAR", "any color, mixed while you wait", accent, C.white)
	for i = 0, 3 do
		box(m, cx - 32 + i * 4.4, 4.6, cz - 18.6, 3.6, 7.6, 0.35, color3(PALETTE[i * 2 + 1].id),
			Enum.Material.WoodPlanks, 0, { name = "Wave2SampleBoard", collide = true, shadow = true })
	end
	box(m, cx + 2, 0.56, cz + 8, 34, 0.1, 6.5, accent, Enum.Material.Fabric, 0,
		{ name = "Wave2RunnerRug", query = false })
	box(m, cx + 2, 0.62, cz + 8, 32, 0.06, 4.8, Color3.fromRGB(226, 232, 228), Enum.Material.Fabric, 0,
		{ name = "Wave2RunnerInner", query = false })
	for i = 0, 2 do
		P(m, Vector3.new(0.35, 3.2, 0.35), CFrame.new(cx + 12 + i * 8, 1.6, cz + 15.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "Wave2QueuePost", shape = Enum.PartType.Cylinder, collide = true })
		if i < 2 then
			box(m, cx + 16 + i * 8, 2.9, cz + 15.5, 8, 0.28, 0.28, color3("brick_red"), Enum.Material.Fabric, 0,
				{ name = "Wave2QueueRope", query = false })
		end
	end
	P(m, Vector3.new(0.4, 3.4, 0.4), CFrame.new(cx - 8, 15.6, cz - 4) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "Wave2FanStem", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 3 do
		local blade = box(m, cx - 8, 14.1, cz - 4, 11, 0.22, 1.7, C.wood, Enum.Material.WoodPlanks, i * 45,
			{ name = "Wave2FanBlade", query = false })
	end
	-- side yard: scaffold demo, ladder rack, pallet of cans, dumpster
	scaffold(m, cx + 52, cz + 14, 0, 11)
	for i = 0, 2 do
		ladder(m, cx - 46 + i * 3.4, cz + 16, 180, 13, Vector3.new(cx - 46 + i * 3.4, 12.5, cz + 18.6))
	end
	box(m, cx + 44, 0.5, cz + 30, 9, 1, 9, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "Pallet", collide = true })
	for i = 0, 5 do
		paintCan(m, cx + 41.4 + (i % 3) * 2.6, 1.0, cz + 27.6 + math.floor(i / 3) * 2.8,
			PALETTE[i + 1].id, 1.25)
	end
	box(m, cx - 52, 3.2, cz + 30, 12, 6.4, 7, Color3.fromRGB(66, 96, 72), Enum.Material.Metal, 0,
		{ name = "Dumpster", collide = true, shadow = true })
	box(m, cx - 52, 6.7, cz + 30, 12.4, 0.5, 7.4, Color3.fromRGB(54, 80, 60), Enum.Material.Metal, 0,
		{ name = "DumpsterLid", shadow = true })
end


-- SPAWN-FIX model density: modeled trees/lamps/fences/houses framing
-- spawn->plaza sightline (was flat lawn + empty horizon). Off walk line.
local function spawnDensity(parent)
	-- TEXTURE PASS: procedural surface detail readable at player distance
	for i = 0, 11 do -- grass variation patches
		box(parent, 0 - 55 + (i * 37) % 110, 0.16, 52 - 30 + (i * 23) % 60, 7 + (i % 3) * 3, 0.1, 5 + (i % 4) * 2,
			i % 2 == 0 and Color3.fromRGB(96, 148, 74) or Color3.fromRGB(74, 128, 62), Enum.Material.Grass, i * 15, { name = "GrassPatch", query = false })
	end
	for i = 0, 9 do -- concrete cracks/stains on plaza
		box(parent, 0 - 30 + (i * 17) % 60, 0.34, 52 + (i * 13) % 36, 3.5, 0.06, 0.28, Color3.fromRGB(92, 90, 86), Enum.Material.Concrete, i * 37, { name = "ConcreteCrack", query = false })
		box(parent, 0 - 26 + (i * 19) % 52, 0.33, 52 + 4 + (i * 11) % 30, 2.6, 0.06, 1.8, Color3.fromRGB(128, 124, 116), Enum.Material.Concrete, i * 21, { name = "ConcreteStain", query = false })
	end
	for r = 0, 5 do -- brick mortar courses + offset joints on facade band
		box(parent, 0, 2.2 + r * 1.35, 30, 64, 0.16, 0.18, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, 0, { name = "BrickMortar", query = false })
		for j = 0, 7 do box(parent, 0 - 28 + j * 8 + (r % 2) * 4, 2.85 + r * 1.35, 30, 0.18, 1.2, 0.18, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, 0, { name = "BrickJoint", query = false }) end
	end
	for i = 0, 7 do -- wood plank walkway boards with grain strips
		box(parent, 0 - 3.5 + (i % 2) * 7, 0.3, 52 + 6 + math.floor(i / 2) * 3.2, 6.4, 0.22, 2.9, i % 2 == 0 and Color3.fromRGB(150, 110, 72) or Color3.fromRGB(134, 96, 62), Enum.Material.WoodPlanks, 0, { name = "WalkPlank", query = false })
		box(parent, 0 - 3.5 + (i % 2) * 7, 0.43, 52 + 6 + math.floor(i / 2) * 3.2, 5.6, 0.05, 0.3, Color3.fromRGB(104, 74, 46), Enum.Material.Wood, 0, { name = "WoodGrain", query = false })
	end
	for r = 0, 3 do -- roof shingle rows on facade awning band
		box(parent, 0, 11.6 + r * 0.85, 30 + 1.2 - r * 0.55, 66, 0.22, 1.7, r % 2 == 0 and Color3.fromRGB(112, 72, 58) or Color3.fromRGB(96, 60, 48), Enum.Material.Slate, 0, { name = "RoofShingle", query = false })
	end
	for i = 0, 9 do -- metal panel seams (side wall / containers)
		box(parent, 0 - 45 + i * 10, 4.5, 30 - 6, 0.22, 9, 0.22, Color3.fromRGB(90, 96, 102), Enum.Material.Metal, 0, { name = "MetalSeam", query = false })
	end

	local g = model(parent, "SpawnDensity")
	local function tree2(x, z, s)
		local m = model(g, "SpawnTree")
		P(m, Vector3.new(7 * s, 1.3 * s, 1.3 * s), CFrame.new(x, 3.5 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(96, 68, 44), Enum.Material.Wood, { name = "Trunk", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		for i = 1, 4 do
			local a = i / 4 * math.pi * 2 + x * 0.1
			local bx, bz = x + math.cos(a) * 2.6 * s, z + math.sin(a) * 2.6 * s
			P(m, Vector3.new(4.6 * s, 0.55 * s, 0.55 * s),
				CFrame.lookAt(Vector3.new(x, 6.4 * s, z), Vector3.new(bx, 9.2 * s, bz)) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(104, 76, 50), Enum.Material.Wood, { name = "Branch", shape = Enum.PartType.Cylinder, query = false })
			box(m, bx, 10.2 * s, bz, 5.4 * s, 4.2 * s, 5.4 * s,
				({ Color3.fromRGB(74, 138, 66), Color3.fromRGB(92, 156, 76), Color3.fromRGB(60, 118, 58) })[i % 3 + 1],
				Enum.Material.Grass, i * 24, { name = "Canopy", shape = Enum.PartType.Ball, query = false, shadow = true })
		end
		box(m, x, 12.4 * s, z, 6.6 * s, 5 * s, 6.6 * s, Color3.fromRGB(82, 146, 70),
			Enum.Material.Grass, 12, { name = "CanopyTop", shape = Enum.PartType.Ball, query = false, shadow = true })
		P(m, Vector3.new(0.3, 5.4 * s, 5.4 * s), CFrame.new(x, 0.16, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(84, 62, 40), Enum.Material.Ground, { name = "Mulch", shape = Enum.PartType.Cylinder, query = false })
	end
	local function lamp2(x, z)
		P(g, Vector3.new(9.5, 0.42, 0.42), CFrame.new(x, 4.75, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(52, 58, 64), Enum.Material.Metal, { name = "LampPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(g, x, 0.5, z, 1.5, 1, 1.5, Color3.fromRGB(120, 122, 126), Enum.Material.Concrete, 0, { name = "LampBase", collide = true })
		box(g, x, 9.9, z, 1.5, 1.1, 1.5, Color3.fromRGB(255, 226, 160), Enum.Material.Glass, 0, { name = "LampHead", query = false })
		box(g, x, 10.65, z, 2, 0.4, 2, Color3.fromRGB(52, 58, 64), Enum.Material.Metal, 0, { name = "LampCap", query = false })
	end
	local function bench2(x, z, yaw)
		for _, s in ipairs({ -2.4, 2.4 }) do
			box(g, x + s * math.cos(math.rad(yaw)), 0.9, z - s * math.sin(math.rad(yaw)), 0.35, 1.8, 1.9,
				Color3.fromRGB(52, 58, 64), Enum.Material.Metal, yaw, { name = "BenchEnd", collide = true })
		end
		for i = 0, 2 do box(g, x, 1.85, z + (i - 1) * 0.55, 6, 0.22, 0.44, Color3.fromRGB(150, 108, 66), Enum.Material.WoodPlanks, yaw, { name = "BenchSeat" }) end
		for i = 0, 1 do box(g, x, 2.8 + i * 0.7, z - 0.95, 6, 0.5, 0.2, Color3.fromRGB(150, 108, 66), Enum.Material.WoodPlanks, yaw, { name = "BenchBack" }) end
	end
	local function house2(x, z, yaw, wall, roof)
		local m = model(g, "HorizonHouse")
		box(m, x, 6, z, 30, 12, 24, wall, Enum.Material.WoodPlanks, yaw, { name = "HouseWall", collide = true, shadow = true })
		box(m, x, 14.5, z - 6, 33, 1, 16, roof, Enum.Material.Slate, yaw, { name = "HouseRoof", shadow = true })
		box(m, x, 14.5, z + 6, 33, 1, 16, roof, Enum.Material.Slate, yaw, { name = "HouseRoof", shadow = true })
		box(m, x + 9, 17, z, 3, 6, 3, Color3.fromRGB(150, 92, 76), Enum.Material.Brick, yaw, { name = "Chimney", shadow = true })
		for i = -1, 1 do
			box(m, x + i * 9, 7, z + 12.3, 4.4, 5, 0.4, Color3.fromRGB(190, 220, 235), Enum.Material.Glass, yaw, { name = "HouseWindow", query = false })
			box(m, x + i * 9, 7, z + 12.55, 4.8, 0.4, 0.3, Color3.fromRGB(245, 242, 235), Enum.Material.Wood, yaw, { name = "WindowTrim", query = false })
		end
		box(m, x, 4, z + 12.3, 4.6, 8, 0.5, Color3.fromRGB(96, 64, 44), Enum.Material.Wood, yaw, { name = "HouseDoor", query = false })
		box(m, x, 1, z + 14.5, 16, 2, 4, Color3.fromRGB(170, 162, 148), Enum.Material.Concrete, yaw, { name = "Porch", collide = true })
	end
	-- gateway arch over spawn->plaza path: first-frame landmark
	for _, s in ipairs({ -1, 1 }) do
		box(g, 12 + s * 7.5, 6, 52 - s * 5.6, 1.1, 12, 1.1, Color3.fromRGB(104, 72, 42), Enum.Material.Wood, 0, { name = "GatewayPost", collide = true, shadow = true })
		box(g, 12 + s * 7.5, 12.4, 52 - s * 5.6, 1.7, 0.8, 1.7, Color3.fromRGB(44, 110, 112), Enum.Material.Wood, 0, { name = "GatewayCap", query = false })
	end
	box(g, 12, 12.2, 52, 19, 1.1, 1.1, Color3.fromRGB(104, 72, 42), Enum.Material.Wood, 37, { name = "GatewayBeam", shadow = true })
	sign(g, 12, 10.2, 52, 15, 3.2, 143, "TRUECOAT PAINT CO", "tap TAKE A JOB to start", Color3.fromRGB(0, 160, 150), C.white)
	tree2(-20, 54, 1.05); tree2(-34, 30, 1.25); tree2(46, 62, 1.1); tree2(58, 34, 1.3); tree2(-52, 58, 0.95)
	lamp2(-10, 58); lamp2(34, 50); lamp2(-26, 40); lamp2(52, 48)
	bench2(-14, 44, 24); bench2(40, 44, -18)
	house2(-82, -8, 10, Color3.fromRGB(214, 196, 168), Color3.fromRGB(110, 74, 60))
	house2(92, -16, -8, Color3.fromRGB(178, 200, 188), Color3.fromRGB(84, 92, 104))
	house2(-38, -52, 4, Color3.fromRGB(222, 208, 186), Color3.fromRGB(128, 84, 66))
	for i = 0, 9 do -- picket fence left, posts+rails+pickets
		local z = 18 + i * 3.6
		box(g, -27, 1.7, z, 0.32, 3.4, 0.9, Color3.fromRGB(238, 234, 224), Enum.Material.Wood, 0, { name = "Picket", collide = i % 3 == 0 })
	end
	box(g, -27, 2.6, 34, 0.22, 0.35, 36, Color3.fromRGB(238, 234, 224), Enum.Material.Wood, 0, { name = "FenceRail", query = false })
	box(g, -27, 1.1, 34, 0.22, 0.35, 36, Color3.fromRGB(238, 234, 224), Enum.Material.Wood, 0, { name = "FenceRail", query = false })
	for i = 0, 6 do -- crate + paint-can stack right foreground
		box(g, 37 + (i % 3) * 2.6, 1.1 + math.floor(i / 3) * 2.2, 57, 2.4, 2.1, 2.4,
			Color3.fromRGB(168, 130, 84), Enum.Material.WoodPlanks, i * 9, { name = "Crate", collide = i < 3, shadow = true })
	end
	for i = 0, 5 do
		P(g, Vector3.new(1.5, 1.15, 1.15), CFrame.new(-9 + (i % 3) * 1.7, 0.8 + math.floor(i / 3) * 1.6, 51) * CFrame.Angles(0, 0, math.rad(90)),
			({ Color3.fromRGB(196, 90, 80), Color3.fromRGB(90, 140, 190), Color3.fromRGB(120, 180, 110) })[i % 3 + 1],
			Enum.Material.Metal, { name = "PaintCan", shape = Enum.PartType.Cylinder, collide = i < 3 })
	end
	for i = 0, 7 do -- hedge row mid-left
		box(g, -44 + i * 4.4, 1.6, 46, 4.6, 3.2, 3.4, Color3.fromRGB(64, 122, 62), Enum.Material.Grass, i * 7,
			{ name = "Hedge", shape = Enum.PartType.Ball, collide = true, shadow = true })
	end
end


-- DEEP3 (2026-12-31 work-mode): spawn read + horizon. Render critique:
-- arch sign blank from spawn, ground clutter chaotic,
-- north horizon thin (grey cube was the harness dummy, not a part).
-- Adds giant roller sculpture, color-wheel bed,
-- swatch stripes under the arch sign, ladder +
-- can pyramid by the plaza, water tower + north house row. Visual only.
-- (2027-01-01: spawn->board chevrons + board-card bars removed with
-- the physical job board -- TAKE A JOB tab only.)
function CONFIG.buildDeep3(parent)
	local m = model(parent, "Deep3")
	local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
		Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
		Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
	for i, c in ipairs(cols) do -- swatch stripes under arch sign (12,52)
		box(m, 5.5 + (i - 1) * 2.6, 8.2, 52, 2.4, 1.5, 0.3, c,
			Enum.Material.SmoothPlastic, 37, { name = "Deep3ArchSwatch", query = false })
	end
	-- giant roller sculpture west of spawn
	box(m, -15.5, 1.2, 60, 7, 2.4, 7, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Deep3RollerBase", collide = true, shadow = true })
	P(m, Vector3.new(9, 3.4, 3.4), CFrame.new(-15.5, 7.5, 60) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(0,180,200), Enum.Material.Fabric,
		{ name = "Deep3Roller", shape = Enum.PartType.Cylinder, shadow = true })
	P(m, Vector3.new(9.4, 1.1, 1.1), CFrame.new(-15.5, 7.5, 60) * CFrame.Angles(0, 0, math.rad(90)),
		C.white, Enum.Material.Fabric, { name = "Deep3RollerStripe", shape = Enum.PartType.Cylinder, query = false })
	box(m, -10.7, 5.2, 60, 0.6, 5.5, 0.6, C.metal, Enum.Material.Metal, 0,
		{ name = "Deep3RollerArm", shadow = true })
	box(m, -10.7, 2.2, 60, 1.1, 2.6, 1.1, Color3.fromRGB(226,52,44), Enum.Material.Wood, 0,
		{ name = "Deep3RollerGrip", shadow = true })
	for i = 0, 4 do -- paint drips off the roller
		P(m, Vector3.new(0.55, 1.6 + (i % 3) * 0.7, 0.55),
			CFrame.new(-18.9 + i * 1.7, 5.2, 60), Color3.fromRGB(0,180,200),
			Enum.Material.SmoothPlastic, { name = "Deep3Drip", shape = Enum.PartType.Ball, query = false, refl = 0.3 })
	end
	sign(m, -15.5, 11.6, 60, 13, 2.4, 180, "TRUECOAT", "roll it smooth", Color3.fromRGB(0,150,140), C.white)
	-- color-wheel flower bed SE of plaza
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		P(m, Vector3.new(0.5, 4.6, 4.6),
			CFrame.new(58 + math.cos(a) * 6.5, 0.35, 66 + math.sin(a) * 6.5) * CFrame.Angles(0, 0, math.rad(90)),
			cols[i % 6 + 1], Enum.Material.Grass,
			{ name = "Deep3ColorWheel", shape = Enum.PartType.Cylinder, query = false })
	end
	makeBush(m, 58, 66, 1.2)
	-- ladder + can pyramid east of plaza
	scaffold(m, 44, 52, 0, 9)
	for i = 0, 5 do paintCan(m, 36 + (i % 3) * 2.4, 0.35 + math.floor(i / 3) * 1.7, 58, PALETTE[i + 1].id, 1.25) end
	-- water tower + north houses (horizon)
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		box(m, 195 + sx * 7, 16, -180 + sz * 7, 1.2, 32, 1.2, C.woodDark,
			Enum.Material.Wood, 0, { name = "Deep3TowerLeg", shadow = true })
	end end
	P(m, Vector3.new(17, 19, 19), CFrame.new(195, 40, -180) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(0,170,160), Enum.Material.Metal,
		{ name = "Deep3TowerTank", shape = Enum.PartType.Cylinder, shadow = true, refl = 0.2 })
	P(m, Vector3.new(13, 13, 13), CFrame.new(195, 52, -180),
		Color3.fromRGB(240,140,40), Enum.Material.Slate, { name = "Deep3TowerRoof", mesh = "cone", shadow = true })
	sign(m, 195, 40, -169.5, 17, 3.4, 180, "TRUECOAT", nil, Color3.fromRGB(0,120,110), C.white)
	for i, hx in ipairs({ -150, -100, 130 }) do
		local wall = ({ Color3.fromRGB(250,220,170), Color3.fromRGB(190,230,205), Color3.fromRGB(245,205,215) })[i]
		box(m, hx, 7, -185, 34, 14, 26, wall, Enum.Material.WoodPlanks, 0,
			{ name = "Deep3House", collide = true, shadow = true })
		for _, s in ipairs({ -1, 1 }) do
			local r = box(m, hx, 16.5, -185 + s * 6.5, 37, 0.7, 16, cols[i + 2],
				Enum.Material.Slate, 0, { name = "Deep3HouseRoof", shadow = true })
			r.CFrame = CFrame.new(hx, 16.5, -185 + s * 6.5) * CFrame.Angles(math.rad(s * 28), 0, 0)
		end
		for w = -1, 1 do
			box(m, hx + w * 10, 8.5, -171.7, 5, 6, 0.3, Color3.fromRGB(170,220,245),
				Enum.Material.Glass, 0, { name = "Deep3HouseWindow", query = false, refl = 0.4 })
		end
		box(m, hx, 4.5, -171.7, 5.5, 9, 0.4, cols[i], Enum.Material.Wood, 0,
			{ name = "Deep3HouseDoor", query = false })
		makeTree(m, hx - 22, -170, 1.15, false)
	end
end


-- DEEP5 detail loop: spawn read. Render critique (deep4 spawn):
-- foreground planters block the path read, arch sign blank teal,
-- no focal gateway. Adds color-wheel spawn medallion, paint-can
-- arch over spawn->plaza path, drips, horizon balloon.
-- Visual only, off-lane collide.
function CONFIG.buildDeep5(parent)
  local m = model(parent, "Deep5")
  local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
    Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
    Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
  -- color-wheel medallion at spawn (0,64), flat walk-over
  for i = 0, 11 do
    local ang = i / 12 * math.pi * 2
    P(m, Vector3.new(0.14, 2.8, 2.8), -- LOOP3 smaller discs
      CFrame.new(7 + math.cos(ang) * 6.8, 0.62, 58 + math.sin(ang) * 6.8)
        * CFrame.Angles(0, 0, math.rad(90)),
      cols[i % 6 + 1], Enum.Material.SmoothPlastic,
      { name = "Deep5Wheel", shape = Enum.PartType.Cylinder, query = false, refl = 0.25 })
  end
  P(m, Vector3.new(0.16, 5.4, 5.4),
    CFrame.new(7, 0.64, 58) * CFrame.Angles(0, 0, math.rad(90)),
    C.white, Enum.Material.SmoothPlastic,
    { name = "Deep5WheelCentre", shape = Enum.PartType.Cylinder, query = false, refl = 0.2 })
  -- paint-can arch over spawn(0,64)->plaza(24,40), midpoint (12,55)
  local pillars = { { 20.8, 57.8 }, { 11.8, 45.8 } } -- LOOP2 down-path
  for pi, pp in ipairs(pillars) do
    local band = pi == 1 and Color3.fromRGB(0,180,200) or Color3.fromRGB(226,52,44)
    P(m, Vector3.new(9.6, 3.6, 3.6),
      CFrame.new(pp[1], 5.4, pp[2]) * CFrame.Angles(0, 0, math.rad(90)),
      C.white, Enum.Material.Metal,
      { name = "Deep5CanBody", shape = Enum.PartType.Cylinder, collide = true, shadow = true, refl = 0.25 })
    P(m, Vector3.new(3.2, 3.85, 3.85),
      CFrame.new(pp[1], 5.6, pp[2]) * CFrame.Angles(0, 0, math.rad(90)),
      band, Enum.Material.SmoothPlastic,
      { name = "Deep5CanBand", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
    box(m, pp[1], 7.4, pp[2] + 1.92, 2.5, 2.0, 0.16, C.white, Enum.Material.SmoothPlastic, 0,
      { name = "Deep5CanLabel", query = false })
    box(m, pp[1], 7.85, pp[2] + 2.02, 2.0, 0.5, 0.16, band, Enum.Material.SmoothPlastic, 0,
      { name = "Deep5CanLabelBar", query = false })
    P(m, Vector3.new(0.7, 4.1, 4.1),
      CFrame.new(pp[1], 10.5, pp[2]) * CFrame.Angles(0, 0, math.rad(90)),
      C.metal, Enum.Material.Metal,
      { name = "Deep5CanLid", shape = Enum.PartType.Cylinder, query = false, refl = 0.35 })
    for i = 1, 4 do -- paint drips down the can
      local ang = i * 1.7 + pi
      P(m, Vector3.new(0.5, 1.8 + (i % 3) * 0.7, 0.5),
        CFrame.new(pp[1] + math.cos(ang) * 1.85, 7.6, pp[2] + math.sin(ang) * 1.85),
        band, Enum.Material.SmoothPlastic,
        { name = "Deep5CanDrip", shape = Enum.PartType.Ball, query = false, refl = 0.3 })
    end
    box(m, pp[1], 0.5, pp[2], 4.6, 1.0, 4.6, C.concrete, Enum.Material.Concrete, 0,
      { name = "Deep5CanBase", collide = true, shadow = true })
  end
  local a = Vector3.new(pillars[1][1], 11.6, pillars[1][2])
  local b = Vector3.new(pillars[2][1], 11.6, pillars[2][2])
  -- brush crossbar: handle + ferrule + bristles
  P(m, Vector3.new(0.85, 0.85, (b - a).Magnitude),
    CFrame.lookAt((a + b) / 2, b), C.woodDark, Enum.Material.Wood,
    { name = "Deep5BrushHandle", shadow = true })
  for i = 0, 6 do
    local t = i / 6
    local pos = a:Lerp(b, t)
    box(m, pos.X, pos.Y - 1.3, pos.Z, 1.15, 1.9, 0.55, cols[i % 6 + 1],
      Enum.Material.Fabric, 37, { name = "Deep5BrushBristle", query = false })
  end
  -- CrewA declutter: TRUECOAT CREW board removed (jobs/shop/
  -- colors are tabs). Paint-drop ornaments hang off the crossbar.
  for i = 0, 4 do
    P(m, Vector3.new(1.05, 1.6, 1.05),
      CFrame.new(12.7 + i * 1.8, 11.95 - math.abs(i - 2) * 0.26, 51.8),
      cols[i % 6 + 1], Enum.Material.SmoothPlastic,
      { name = "CrewAPaintDrop", mesh = "cone", query = false, refl = 0.35 })
  end
  -- horizon balloon with paint-can basket, NE
  local bx, by, bz, br = 165, 64, -155, 13
  for i = 0, 5 do
    local ang = i / 6 * math.pi * 2
    P(m, Vector3.new(br * 1.15, br * 1.7, br * 0.62),
      CFrame.new(bx + math.cos(ang) * br * 0.42, by, bz + math.sin(ang) * br * 0.42)
        * CFrame.Angles(0, -ang, 0),
      cols[i % 6 + 1], Enum.Material.Fabric,
      { name = "Deep5Balloon", shape = Enum.PartType.Ball, query = false })
  end
  P(m, Vector3.new(5.2, 4.6, 4.6),
    CFrame.new(bx, by - br * 1.3, bz) * CFrame.Angles(0, 0, math.rad(90)),
    Color3.fromRGB(240,140,40), Enum.Material.Metal,
    { name = "Deep5BalloonCan", shape = Enum.PartType.Cylinder, query = false, shadow = true })
end


-- DEEP6 detail loop L1: spawn critique (deep5 render) = arch cans
-- read, but the verb itself is nowhere modeled and the left lane is
-- dead space. Adds a COLOR LAB demo wall (primer -> painted split
-- with roller stripe edge), ladder, scaffold, swatch fan, brush
-- rack, paint waterfall, lane dots spawn->plaza. Off-lane masses.
function CONFIG.buildDeep6(parent)
  local m = model(parent, "Deep6")
  local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
    Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
    Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
  local wx, wz = -23, 40 -- LOOP3 -- LOOP2: in spawn FOV (was -34,48 off-frame)
  box(m, wx, 0.5, wz, 22, 1, 3, C.concrete, Enum.Material.Concrete, 0,
    { name = "Deep6DemoBase", collide = true, shadow = true, tex = "concrete" })
  box(m, wx - 5.5, 6.5, wz, 11, 11, 1.2, Color3.fromRGB(196,192,182),
    Enum.Material.Concrete, 0, { name = "Deep6PrimerWall", collide = true, shadow = true, tex = "stucco" })
  box(m, wx + 5.5, 6.5, wz, 11, 11, 1.2, Color3.fromRGB(0,168,178),
    Enum.Material.Concrete, 0, { name = "Deep6PaintedWall", collide = true, shadow = true, tex = "siding" })
  for i = 0, 4 do -- siding shadow lines on painted half
    box(m, wx + 5.5, 3 + i * 2.1, wz + 0.66, 10.6, 0.28, 0.1,
      Color3.fromRGB(0,128,140), Enum.Material.SmoothPlastic, 0,
      { name = "Deep6SidingLine", query = false })
  end
  for i = 0, 6 do -- wet roller stripe at the split, glossy + drips
    box(m, wx + 0.55, 2 + i * 1.55, wz + 0.72, 1.7, 1.6, 0.14,
      Color3.fromRGB(0,196,208), Enum.Material.SmoothPlastic, 0,
      { name = "Deep6WetStripe", query = false, refl = 0.45 })
  end
  for i = 1, 5 do
    P(m, Vector3.new(0.42, 1.5 + (i % 3) * 0.6, 0.42),
      CFrame.new(wx - 0.6 + i * 0.55, 4.4 - (i % 2), wz + 0.85),
      Color3.fromRGB(0,196,208), Enum.Material.SmoothPlastic,
      { name = "Deep6WetDrip", shape = Enum.PartType.Ball, query = false, refl = 0.4 })
  end
  -- modeled roller on the stripe: nap cylinder, frame arm, grip
  P(m, Vector3.new(3.4, 1.15, 1.15), CFrame.new(wx + 0.55, 8.8, wz + 1.55)
      * CFrame.Angles(0, 0, math.rad(90)),
    Color3.fromRGB(0,196,208), Enum.Material.Fabric,
    { name = "Deep6RollerNap", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
  for _, sx in ipairs({ -1, 1 }) do
    P(m, Vector3.new(0.8, 1.35, 1.35), CFrame.new(wx + 0.55 + sx * 1.85, 8.8, wz + 1.55)
        * CFrame.Angles(0, 0, math.rad(90)),
      Color3.fromRGB(255,226,140), Enum.Material.SmoothPlastic,
      { name = "Deep6RollerEdge", shape = Enum.PartType.Cylinder, query = false })
  end
  local grip = Vector3.new(wx + 4.6, 4.6, wz + 6.5)
  local rmid = Vector3.new(wx + 0.55, 8.8, wz + 1.9)
  P(m, Vector3.new(0.3, 0.3, (grip - rmid).Magnitude),
    CFrame.lookAt((grip + rmid) / 2, grip), C.metal, Enum.Material.Metal,
    { name = "Deep6RollerArm", query = false, refl = 0.3 })
  P(m, Vector3.new(0.8, 0.8, 2.4), CFrame.lookAt(grip, rmid),
    Color3.fromRGB(52,54,58), Enum.Material.Rubber,
    { name = "Deep6RollerGrip", shape = Enum.PartType.Cylinder, query = false })
  box(m, grip.X, 2.1, grip.Z, 0.65, 4.2, 0.65, C.woodDark, Enum.Material.Wood, 0,
    { name = "Deep6RollerStand", collide = true })
  for _, sx in ipairs({ -1, 1 }) do
    box(m, wx + sx * 11.4, 7, wz, 0.9, 14, 0.9, Color3.fromRGB(0,140,150),
      Enum.Material.Metal, 0, { name = "Deep6DemoPost", collide = true, shadow = true, refl = 0.2 })
  end
  for i = 0, 9 do
    box(m, wx - 10 + i * 2.2, 13.1, wz + 1.1, 2.2, 0.35, 3.6,
      cols[i % 6 + 1], Enum.Material.Fabric, 0, { name = "Deep6Awning", query = false })
    P(m, Vector3.new(1.05, 1.05, 1.05), CFrame.new(wx - 10 + i * 2.2, 12.75, wz + 2.75),
      cols[i % 6 + 1], Enum.Material.Fabric,
      { name = "Deep6AwningScallop", shape = Enum.PartType.Ball, query = false })
  end
  sign(m, wx, 15.2, wz + 0.8, 19, 2.8, 180, "COLOR LAB",
    "dip - hold LMB - roll the stripe", Color3.fromRGB(0,140,150), C.white)
  -- ladder leaning on the painted half: rails + rungs + feet
  for _, dx in ipairs({ -1.15, 1.15 }) do
    box(m, wx + 8.6 + dx, 6.4, wz + 3.1, 0.42, 13.4, 0.42,
      Color3.fromRGB(240,170,40), Enum.Material.Metal, 0,
      { name = "Deep6LadderRail", collide = true, shadow = true, refl = 0.25 })
  end
  for i = 0, 8 do
    box(m, wx + 8.6, 1.6 + i * 1.42, wz + 3.1, 2.7, 0.3, 0.55,
      C.metal, Enum.Material.Metal, 0, { name = "Deep6LadderRung", query = false })
  end
  -- mini scaffold right of the wall: frame, planks, casters, can
  local sx2, sz2 = wx + 17, wz + 6
  for _, ox in ipairs({ -3.4, 3.4 }) do for _, oz in ipairs({ -1.8, 1.8 }) do
    box(m, sx2 + ox, 4.4, sz2 + oz, 0.45, 8.8, 0.45, C.metal, Enum.Material.Metal, 0,
      { name = "Deep6ScaffoldLeg", collide = true })
    P(m, Vector3.new(0.9, 0.9, 0.9), CFrame.new(sx2 + ox, 0.45, sz2 + oz),
      Color3.fromRGB(52,54,58), Enum.Material.Rubber,
      { name = "Deep6ScaffoldCaster", shape = Enum.PartType.Ball, query = false })
  end end
  for lvl = 0, 1 do
    box(m, sx2, 4.6 + lvl * 4.4, sz2, 8.2, 0.45, 4.6, C.wood, Enum.Material.WoodPlanks, 0,
      { name = "Deep6ScaffoldPlank", collide = true, shadow = true, tex = "wood" })
  end
  paintCan(m, sx2 - 2.2, 9.25, sz2, "teal", 1.15)
  paintCan(m, sx2 + 1.8, 9.25, sz2 + 0.8, "terracotta", 0.95)
  -- swatch fan: fanned color cards on a stand, left of wall
  local fx, fz = wx - 16.5, wz + 8
  box(m, fx, 2.6, fz, 0.7, 5.2, 0.7, C.woodDark, Enum.Material.Wood, 0,
    { name = "Deep6FanPost", collide = true })
  for i = 0, 8 do
    local ang = math.rad(-52 + i * 13)
    box(m, fx + math.sin(ang) * 3.4, 5.4 + math.cos(ang) * 3.4, fz + i * 0.07,
      2.5, 6.4, 0.16, cols[i % 6 + 1], Enum.Material.SmoothPlastic, 0,
      { name = "Deep6SwatchCard", query = false, refl = 0.2 })
  end
  sign(m, fx, 1.6, fz + 0.8, 8.5, 1.7, 180, "SWATCHES", "pick colors at the tray",
    Color3.fromRGB(120,70,180), C.white)
  -- brush rack: shelf + 4 modeled brushes (handle/ferrule/bristles)
  local rx, rz = -12, 55 -- LOOP2: was behind camera
  box(m, rx, 2.2, rz, 11, 0.6, 2.2, C.woodDark, Enum.Material.Wood, -16,
    { name = "Deep6RackShelf", collide = true, shadow = true })
  for _, dx in ipairs({ -4.8, 4.8 }) do
    box(m, rx + dx, 1.1, rz, 0.6, 2.2, 1.8, C.woodDark, Enum.Material.Wood, -16,
      { name = "Deep6RackLeg", collide = true })
  end
  for i, c in ipairs(cols) do
    if i <= 4 then
      local bx = rx - 4.05 + (i - 1) * 2.7
      box(m, bx, 4.3, rz, 0.55, 3.1, 0.55, C.wood, Enum.Material.Wood, 0,
        { name = "Deep6BrushHandle", query = false })
      box(m, bx, 6.05, rz, 1.15, 0.55, 0.7, C.metal, Enum.Material.Metal, 0,
        { name = "Deep6BrushFerrule", query = false, refl = 0.35 })
      box(m, bx, 6.95, rz, 1.3, 1.3, 0.8, c, Enum.Material.Fabric, 0,
        { name = "Deep6BrushBristle", query = false, refl = 0.25 })
      box(m, bx, 1.55, rz + 1.25, 2.1, 0.75, 0.14, c, Enum.Material.SmoothPlastic, -16,
        { name = "Deep6RackLabel", query = false })
    end
  end
  sign(m, rx, 8.6, rz + 0.6, 11, 1.9, 180, "BRUSHES", "1 roller - 2 brush (trim)",
    Color3.fromRGB(0,140,150), C.white)
  -- paint waterfall: tilted giant can pouring a glossy ribbon
  local px, pz = wx - 17, wz - 3
  P(m, Vector3.new(6.4, 4.6, 4.6), CFrame.new(px, 11.5, pz)
      * CFrame.Angles(0, 0, math.rad(118)),
    C.white, Enum.Material.Metal,
    { name = "Deep6PourCan", shape = Enum.PartType.Cylinder, query = false, shadow = true, refl = 0.3 })
  P(m, Vector3.new(2.4, 4.85, 4.85), CFrame.new(px, 11.5, pz)
      * CFrame.Angles(0, 0, math.rad(118)),
    Color3.fromRGB(226,52,44), Enum.Material.SmoothPlastic,
    { name = "Deep6PourBand", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
  for i = 0, 6 do
    P(m, Vector3.new(1.5 - i * 0.1, 2.2, 1.5 - i * 0.1),
      CFrame.new(px + 3.6 + i * 0.32, 9.6 - i * 1.35, pz),
      Color3.fromRGB(226,52,44), Enum.Material.SmoothPlastic,
      { name = "Deep6PourRibbon", shape = Enum.PartType.Ball, query = false, refl = 0.45 })
  end
  P(m, Vector3.new(0.18, 8.5, 8.5), CFrame.new(px + 6, 0.34, pz) * CFrame.Angles(0, 0, math.rad(90)),
    Color3.fromRGB(226,52,44), Enum.Material.SmoothPlastic,
    { name = "Deep6PourPool", shape = Enum.PartType.Cylinder, query = false, refl = 0.5 })
  box(m, px - 2.5, 5.5, pz, 0.8, 11, 0.8, C.woodDark, Enum.Material.Wood, 0,
    { name = "Deep6PourPost", collide = true })
  -- lane dots spawn(0,64) -> plaza edge, south edge
  for i = 0, 8 do
    local t = i / 8
    P(m, Vector3.new(0.14, 1.7, 1.7),
      CFrame.new(1.5 + 21 * t, 0.42, 67.5 - 17 * t) * CFrame.Angles(0, 0, math.rad(90)),
      cols[i % 6 + 1], Enum.Material.SmoothPlastic,
      { name = "Deep6LaneDot", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
  end
  -- drop cloth + splatters under the demo wall
  box(m, wx + 2, 0.3, wz + 6.5, 17, 0.14, 8, Color3.fromRGB(226,220,204),
    Enum.Material.Fabric, 3, { name = "Deep6DropCloth", collide = true, query = false })
  for i = 1, 12 do
    local ang = i * 2.39
    P(m, Vector3.new(0.1, 0.9 + (i % 3) * 0.4, 0.9 + (i % 3) * 0.4),
      CFrame.new(wx + 2 + math.cos(ang) * 6.5, 0.42, wz + 6.5 + math.sin(ang) * 3)
        * CFrame.Angles(0, 0, math.rad(90)),
      cols[i % 6 + 1], Enum.Material.SmoothPlastic,
      { name = "Deep6Splatter", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
  end
end

-- DEEP7 detail: right foreground empty vs COLOR LAB left.
-- PREP STATION hero: tape tower, drop-cloth table, ladder-shelf
-- of cans, brush jar. Off walk lane, masses collide.
function CONFIG.buildDeep7(parent)
  local m = model(parent, "Deep7")
  local cx, cz = 31, 46 -- LOOP3 clear of the entry lane
  local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
    Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
    Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
  box(m, cx, 0.5, cz, 20, 1, 14, C.concrete, Enum.Material.Concrete, 0,
    { name = "Deep7PrepBase", collide = true, shadow = true, tex = "concrete" })
  -- drop-cloth table: cloth drape + splatters + tray + roller rest
  box(m, cx - 4, 3.4, cz + 2, 11, 0.6, 6, C.woodDark, Enum.Material.Wood, 0,
    { name = "Deep7TableTop", collide = true, shadow = true })
  for _, dx in ipairs({ -8.6, 0.6 }) do for _, dz in ipairs({ -0.4, 4.4 }) do
    box(m, cx + dx, 1.7, cz + dz, 0.7, 3.4, 0.7, C.woodDark, Enum.Material.Wood, 0,
      { name = "Deep7TableLeg", collide = true })
  end end
  box(m, cx - 4, 3.85, cz + 2, 11.6, 0.35, 6.6, Color3.fromRGB(246,242,230),
    Enum.Material.Fabric, 0, { name = "Deep7DropCloth", query = false })
  for i = 1, 16 do
    P(m, Vector3.new(1.1, 0.22, 1.1),
      CFrame.new(cx - 9 + (i * 37 % 10), 4.12, cz - 0.6 + (i * 23 % 5)),
      cols[i % 6 + 1], Enum.Material.SmoothPlastic,
      { name = "Deep7Splatter", shape = Enum.PartType.Cylinder, query = false, refl = 0.35 })
  end
  box(m, cx - 7.5, 4.5, cz + 2, 4.6, 0.9, 3.4, Color3.fromRGB(52,54,58),
    Enum.Material.Metal, 0, { name = "Deep7Tray", collide = true })
  box(m, cx - 7.5, 5.05, cz + 2, 4.1, 0.25, 2.9, Color3.fromRGB(0,190,200),
    Enum.Material.SmoothPlastic, 0, { name = "Deep7TrayPaint", query = false, refl = 0.5 })
  -- tape tower: stacked tape rolls on a pole (prep = tape first)
  box(m, cx + 6.5, 6, cz - 3, 0.65, 12, 0.65, C.metal, Enum.Material.Metal, 0,
    { name = "Deep7TapePole", collide = true })
  for i = 0, 5 do
    P(m, Vector3.new(1.5, 4.4 - i * 0.28, 4.4 - i * 0.28),
      CFrame.new(cx + 6.5, 2.2 + i * 1.75, cz - 3) * CFrame.Angles(0, 0, math.rad(90)),
      i % 2 == 0 and Color3.fromRGB(70,160,240) or Color3.fromRGB(246,242,230),
      Enum.Material.SmoothPlastic,
      { name = "Deep7TapeRoll", shape = Enum.PartType.Cylinder, collide = true, refl = 0.3 })
    P(m, Vector3.new(1.65, 1.7, 1.7),
      CFrame.new(cx + 6.5, 2.2 + i * 1.75, cz - 3) * CFrame.Angles(0, 0, math.rad(90)),
      Color3.fromRGB(180,140,96), Enum.Material.Cardboard,
      { name = "Deep7TapeCore", shape = Enum.PartType.Cylinder, query = false })
  end
  -- can shelf: 2 shelves x 4 labeled cans + brush jar
  for _, sy in ipairs({ 5.2, 8.6 }) do
    box(m, cx + 1, sy, cz - 5.4, 12, 0.55, 2.6, C.woodDark, Enum.Material.Wood, 0,
      { name = "Deep7Shelf", collide = true, shadow = true })
    for i = 0, 3 do
      local px = cx - 3.4 + i * 2.95
      P(m, Vector3.new(2.5, 2.1, 2.1), CFrame.new(px, sy + 1.55, cz - 5.4) * CFrame.Angles(0, 0, math.rad(90)),
        cols[(i + (sy > 6 and 2 or 0)) % 6 + 1], Enum.Material.Metal,
        { name = "Deep7ShelfCan", shape = Enum.PartType.Cylinder, collide = true, refl = 0.35 })
      box(m, px, sy + 1.55, cz - 4.28, 1.7, 1.15, 0.14, C.white,
        Enum.Material.SmoothPlastic, 0, { name = "Deep7CanLabel", query = false })
    end
  end
  for _, dx in ipairs({ -5.2, 7.2 }) do
    box(m, cx + dx, 5.4, cz - 5.4, 0.65, 10.8, 0.65, C.woodDark, Enum.Material.Wood, 0,
      { name = "Deep7ShelfPost", collide = true })
  end
  P(m, Vector3.new(2.6, 2.3, 2.3), CFrame.new(cx + 1.5, 5.3, cz + 3.6) * CFrame.Angles(0, 0, math.rad(90)),
    Color3.fromRGB(170,225,255), Enum.Material.Glass,
    { name = "Deep7BrushJar", shape = Enum.PartType.Cylinder, collide = true, transp = 0.4 })
  for i = 0, 4 do
    box(m, cx + 0.7 + i * 0.45, 7.6, cz + 3.6, 0.32, 3.6, 0.32, C.wood,
      Enum.Material.Wood, (i - 2) * 7, { name = "Deep7BrushHandle", query = false })
    box(m, cx + 0.7 + i * 0.45 + (i - 2) * 0.22, 9.6, cz + 3.6, 0.62, 1.0, 0.4,
      cols[i % 6 + 1], Enum.Material.Fabric, (i - 2) * 7,
      { name = "Deep7BrushTip", query = false, refl = 0.3 })
  end
  sign(m, cx, 13.2, cz - 4.6, 18, 2.8, 180, "PREP STATION",
    "tape - cloth - dip - roll", Color3.fromRGB(0,140,150), C.white)
end

local function buildHub()
	local parent = world
	lotGround(parent, 520, 420, 7)
	local _dok, _derr = pcall(spawnDensity, parent); if not _dok then warn("[spawn-fix] density failed, hub continues", _derr) end
	-- streets: cross roads + sidewalks + curbs + crosswalks
	for i = 0, 7 do -- DEEP4 segmented hub streets (crisp asphalt tex)
		box(parent, -227.5 + i * 65, 0.05, 96, 65, 0.2, 20, C.asphalt, Enum.Material.Asphalt, 0,
			{ name = "StreetEW", collide = true, tex = "asphalt", texFaces = "Top" })
	end
	for i = 0, 6 do
		box(parent, 110, 0.05, -180 + i * 60, 20, 0.2, 60, C.asphalt, Enum.Material.Asphalt, 0,
			{ name = "StreetNS", collide = true, tex = "asphalt", texFaces = "Top" })
	end
	for i = -12, 12 do
		box(parent, i * 20, 0.17, 96, 7, 0.06, 0.8, Color3.fromRGB(226, 206, 120),
			Enum.Material.SmoothPlastic, 0, { query = false })
	end
	for _, sz in ipairs({ 84.5, 107.5 }) do
		for i = 0, 7 do -- DEEP4 segmented sidewalks (crisp concrete)
			box(parent, -227.5 + i * 65, 0.16, sz, 65, 0.32, 3.6, C.concrete, Enum.Material.Concrete, 0,
				{ name = "Sidewalk", collide = true, tex = "concrete", texFaces = "Top" })
		end
	end
	for i = 0, 5 do
		box(parent, 96 + i * 0.1, 0.17, 88 + i * 3.2, 9, 0.06, 1.7, C.white,
			Enum.Material.SmoothPlastic, 0, { name = "Crosswalk", query = false })
	end
	buildShop(parent)
	-- plaza: paved circle, benches, planters, fountain (no job
	-- board since 2027-01-01 -- TAKE A JOB tab only)
	local plaza = model(parent, "Plaza")
	P(plaza, Vector3.new(0.35, 64, 64), CFrame.new(24, 0.18, 40) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(196, 188, 172), Enum.Material.Concrete,
		{ name = "PlazaPaving", shape = Enum.PartType.Cylinder, collide = true })
	for i = 0, 7 do
		local a = i * math.pi / 4
		box(plaza, 24 + math.cos(a) * 16, 0.42, 40 + math.sin(a) * 16, 15, 0.12, 0.5,
			C.concreteDark, Enum.Material.Concrete, -math.deg(a), { query = false })
	end
	for i = 0, 15 do -- DETAIL R2: palette tile ring in the plaza paving
		local a = i * math.pi / 8
		box(plaza, 24 + math.cos(a) * 21, 0.42, 40 + math.sin(a) * 21, 4.6, 0.1, 2.2,
			color3(PALETTE[i % #PALETTE + 1].id), Enum.Material.SmoothPlastic,
			-math.deg(a), { name = "PlazaTile", query = false, refl = 0.12 })
	end
	-- former board footprint: open plaza medallion (flat inlay
	-- rings, walk-over) so the centre reads clean from spawn.
	for _, ring in ipairs({ { 15, Color3.fromRGB(212, 172, 84) },
		{ 11.8, Color3.fromRGB(120, 140, 128) }, { 8.6, Color3.fromRGB(196, 188, 172) } }) do
		P(plaza, Vector3.new(0.14, ring[1], ring[1]),
			CFrame.new(24, 0.48, 40) * CFrame.Angles(0, 0, math.rad(90)),
			ring[2], Enum.Material.Concrete,
			{ name = "PlazaMedallion", shape = Enum.PartType.Cylinder, query = false })
	end
	-- CrewA declutter: RANK LADDER board + posts removed (ranks
	-- live in the CAREER tab). Footprint is now modeled ascending
	-- paint-swatch steps, bronze -> gold, no text board.
	for i = 1, 6 do
		local stepH = 0.9 + i * 0.55
		box(plaza, 45.4 + i * 2.2, stepH / 2 + 0.35, 18, 2.0, stepH, 3.4,
			color3(PALETTE[(i * 2) % #PALETTE + 1].id), Enum.Material.SmoothPlastic, 0,
			{ name = "RankStep", collide = true, shadow = true, refl = 0.18 })
		P(plaza, Vector3.new(1.15, 0.5, 1.15),
			CFrame.new(45.4 + i * 2.2, stepH + 0.62, 18),
			i >= 5 and Color3.fromRGB(240, 204, 96)
				or i >= 3 and Color3.fromRGB(198, 204, 212)
				or Color3.fromRGB(196, 138, 82), Enum.Material.Metal,
			{ name = "RankStepCap", shape = Enum.PartType.Cylinder, query = false, refl = 0.45 })
	end
	for i, step in ipairs({ { 47, 1.6, Color3.fromRGB(176, 116, 64) },
		{ 52, 2.6, Color3.fromRGB(240, 200, 80) }, { 57, 1.1, Color3.fromRGB(196, 200, 206) } }) do
		box(plaza, step[1], step[2] / 2 + 0.35, 24, 4.6, step[2], 4.6, step[3],
			Enum.Material.SmoothPlastic, 0, { name = "Podium", collide = true, shadow = true, refl = 0.15 })
		P(plaza, Vector3.new(1.5, 1.7, 1.5), CFrame.new(step[1], step[2] + 1.55, 24),
			step[3], Enum.Material.Metal, { name = "TrophyCup", mesh = "cone", refl = 0.4 })
		P(plaza, Vector3.new(0.5, 0.9, 0.5), CFrame.new(step[1], step[2] + 0.75, 24)
			* CFrame.Angles(0, 0, math.rad(90)), step[3], Enum.Material.Metal,
			{ name = "TrophyStem", shape = Enum.PartType.Cylinder })
	end

	-- WAVE2: one trophy + plaque per career rank by the podium.
	for i, rn in ipairs({ "Rookie", "Painter", "Pro Painter", "Crew Lead", "Master Painter", "Crew Chief" }) do
		local tx = 36 + i * 5.6
		local metal = i >= 5 and Color3.fromRGB(240, 204, 96)
			or i >= 3 and Color3.fromRGB(198, 204, 212) or Color3.fromRGB(196, 138, 82)
		P(plaza, Vector3.new(2.2, 1.4 + i * 0.35, 2.2), CFrame.new(tx, (1.4 + i * 0.35) / 2 + 0.35, 12),
			C.trim, Enum.Material.Marble, { name = "Wave2RankPlinth", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(plaza, Vector3.new(1.1 + i * 0.12, 1.5 + i * 0.22, 1.1 + i * 0.12),
			CFrame.new(tx, 1.75 + i * 0.35 + 0.95 + i * 0.11, 12), metal, Enum.Material.Metal,
			{ name = "Wave2RankTrophy", mesh = "cone", query = false, refl = 0.4 })
		-- CrewA declutter: rank name plaque removed (CAREER tab);
		-- a palette disc on the plinth face carries the color read.
		P(plaza, Vector3.new(0.22, 1.5, 1.5),
			CFrame.new(tx, 1.15, 13.05) * CFrame.Angles(0, 0, math.rad(90)),
			color3(PALETTE[(i * 3) % #PALETTE + 1].id), Enum.Material.SmoothPlastic,
			{ name = "RankDisc", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
	end
	-- fountain: basin ring, column, upper bowl, water discs
	P(plaza, Vector3.new(2.2, 15, 15), CFrame.new(-34, 1.1, 44) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "FountainBasin", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(plaza, Vector3.new(0.4, 13.4, 13.4), CFrame.new(-34, 2.05, 44) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(104, 152, 182), Enum.Material.Glass,
		{ name = "FountainWater", shape = Enum.PartType.Cylinder, transp = 0.22, refl = 0.5, query = false })
	P(plaza, Vector3.new(4.6, 1.6, 1.6), CFrame.new(-34, 4.2, 44) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { shape = Enum.PartType.Cylinder, shadow = true })
	P(plaza, Vector3.new(1.0, 7.5, 7.5), CFrame.new(-34, 6.7, 44) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "FountainBowl", shape = Enum.PartType.Cylinder, shadow = true })
	P(plaza, Vector3.new(0.3, 6.6, 6.6), CFrame.new(-34, 7.05, 44) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(104, 152, 182), Enum.Material.Glass,
		{ shape = Enum.PartType.Cylinder, transp = 0.22, refl = 0.5, query = false })
	for i = 0, 3 do -- benches + planters around plaza
		local a = i * math.pi / 2 + 0.4
		local bx, bz = 24 + math.cos(a) * 25, 40 + math.sin(a) * 25
		box(plaza, bx, 1.5, bz, 8, 0.4, 2.2, C.wood, Enum.Material.WoodPlanks, -math.deg(a) + 90,
			{ name = "Bench", collide = true, shadow = true, tex = "wood", texFaces = "Top,Back" })
		box(plaza, bx, 2.9, bz, 8, 1.6, 0.35, C.wood, Enum.Material.WoodPlanks, -math.deg(a) + 90,
			{ query = false })
		local px, pz = 24 + math.cos(a + 0.78) * 28, 40 + math.sin(a + 0.78) * 28
		P(plaza, Vector3.new(2.6, 6.4, 6.4), CFrame.new(px, 1.3, pz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(154, 96, 76), Enum.Material.Brick,
			{ name = "Planter", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		makeBush(plaza, px, pz, 1.25)
	end
	-- DETAIL R1 (2026-12-31): spawn foreground was flat lawn. Paved entry walk spawn->plaza with edging, flower beds,
	-- lamps, welcome sign facing spawn, swatch-post row, can pyramid.
	do
		local entry = model(parent, "EntryWalk")
		for i = 0, 7 do
			local t = i / 7
			local px, pz = 0 + (20 - 0) * t, 66 + (46 - 66) * t
			box(entry, px, 0.22, pz, 7.5, 0.3, 3.4, Color3.fromRGB(196, 188, 172),
				Enum.Material.Concrete, -45, { name = "EntrySlab", collide = true, tex = "concrete", texFaces = "Top" })
			box(entry, px, 0.4, pz, 7.5, 0.08, 0.5, C.concreteDark,
				Enum.Material.Concrete, -45, { query = false })
		end
		for _, side in ipairs({ -1, 1 }) do
			for i = 0, 5 do
				local t = i / 5
				local px = 0 + 20 * t + side * 6.5
				local pz = 66 - 20 * t + side * 6.5
				box(entry, px, 0.35, pz, 5.5, 0.7, 3.2, Color3.fromRGB(92, 66, 44),
					Enum.Material.Ground, -45, { name = "EntryBed", collide = true })
				-- WAVE5: timber rim + dark soil inset (beds read as troughs)
				box(entry, px, 0.76, pz, 5.9, 0.2, 3.6, C.woodDark, Enum.Material.Wood, -45,
					{ name = "Wave5EntryBedRim", query = false })
				box(entry, px, 0.84, pz, 5.0, 0.12, 2.7, Color3.fromRGB(64, 48, 34), Enum.Material.Ground, -45,
					{ name = "Wave5EntryBedSoil", query = false })
				makeBush(entry, px, pz, 0.7)
				for k = 0, 3 do
					local cols = { Color3.fromRGB(214, 120, 150), Color3.fromRGB(232, 196, 104),
						Color3.fromRGB(196, 110, 76), Color3.fromRGB(238, 226, 196) }
					P(entry, Vector3.new(0.5, 0.5, 0.5),
						CFrame.new(px - 1.6 + k * 1.05, 1.0, pz + (k % 2) * 0.7 - 0.35),
						cols[(i + k) % 4 + 1], Enum.Material.SmoothPlastic,
						{ name = "FlowerHead", shape = Enum.PartType.Ball, query = false })
				end
			end
		end
		makeStreetlight(entry, -8, 58, 1)
		makeStreetlight(entry, 30, 58, 1)
		sign(entry, 2, 6.4, 74, 20, 4.2, 180, "TRUECOAT PAINTING",
			"tap TAKE A JOB to start", Color3.fromRGB(38, 58, 74), C.white)
		for _, sx in ipairs({ -1, 1 }) do
			box(entry, 2 + sx * 8.6, 2.2, 74, 0.7, 4.4, 0.7, C.woodDark,
				Enum.Material.Wood, 0, { collide = true })
		end
		-- color swatch posts lining the plaza edge (the palette, physical)
		for i, c in ipairs(PALETTE) do
			local px = -14 + (i - 1) * 4.2
			box(entry, px, 1.5, 72, 0.4, 3, 0.4, C.woodDark, Enum.Material.Wood, 0,
				{ collide = true })
			box(entry, px, 3.6, 72, 2.6, 2.6, 0.3, color3(c.id),
				Enum.Material.SmoothPlastic, 0, { name = "SwatchPost", shadow = true, refl = 0.15 })
		end
		-- paint-can pyramid by the plaza
		local canIds = { "sage", "brick_red", "butter", "teal", "navy", "cream" }
		for i, id in ipairs(canIds) do
			paintCan(entry, 40 + (i - 1) % 3 * 2.4, 0.35 + math.floor((i - 1) / 3) * 1.8,
				52, id, 1.25)
		end
		box(entry, 42.4, 0.18, 52, 9, 0.36, 4.5, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "CanPallet", collide = true, tex = "wood", texFaces = "Top" })
	end
	-- DETAIL D3 (round 2): spawn midground dressing -- trees framing
	-- the plaza, puddles, a ladder + drop cloth by the plaza edge so
	-- the verb reads before the first job.
	do
		local fg = model(parent, "SpawnForeground")
		makeTree(fg, 44, 24, 1.0, false)
		makeTree(fg, -30, 18, 1.1, false)
		for _, pud in ipairs({ { 6, 36, 6.5 }, { 34, 58, 5 }, { -16, 44, 5.5 } }) do
			P(fg, Vector3.new(0.12, pud[3], pud[3] * 0.72),
				CFrame.new(pud[1], 0.1, pud[2]) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(96, 140, 170), Enum.Material.Glass,
				{ name = "Puddle", shape = Enum.PartType.Cylinder, transp = 0.35, refl = 0.6, query = false })
		end
		box(fg, 48, 0.14, 44, 12, 0.12, 7, Color3.fromRGB(226, 220, 204),
			Enum.Material.Fabric, 6, { name = "DropCloth", collide = true, query = false })
		paintCan(fg, 45, 0.35, 42, "sage", 1.2)
		paintCan(fg, 47.2, 0.35, 45.5, "white", 1.0)
		ladder(fg, 52, 40, 90, 10, Vector3.new(52, 9, 40))
		-- WAVE3 spawn-eye pass: palette pennant string over the entry
		-- walk + paint splatters at the walk edge (verb color in the
		-- first view; beds read as troughs in the part-data render).
		for _, pp in ipairs({ { -2, 54 }, { 24, 38 } }) do
			P(fg, Vector3.new(0.45, 11, 0.45), CFrame.new(pp[1], 5.5, pp[2]),
				C.woodDark, Enum.Material.Wood,
				{ name = "Wave3SpawnPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		end
		for i = 0, 10 do -- string segments
			local t0, t1 = i / 11, (i + 1) / 11
			local ax, az = -2 + 26 * t0, 54 - 16 * t0
			local bx, bz = -2 + 26 * t1, 54 - 16 * t1
			local ay = 10.8 - math.sin(t0 * math.pi) * 1.6
			local by = 10.8 - math.sin(t1 * math.pi) * 1.6
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2 + (by - ay) ^ 2)
			P(fg, Vector3.new(0.07, 0.07, len),
				CFrame.lookAt(Vector3.new((ax + bx) / 2, (ay + by) / 2, (az + bz) / 2),
					Vector3.new(bx, by, bz)),
				C.black, Enum.Material.SmoothPlastic,
				{ name = "Wave3SpawnString", query = false })
		end
		for i = 0, 11 do
			local t = i / 11
			local px, pz = -2 + 26 * t, 54 - 16 * t
			local py = 10.8 - math.sin(t * math.pi) * 1.6
			box(fg, px, py - 0.4, pz, 0.95, 0.75, 0.1, color3(PALETTE[i % #PALETTE + 1].id),
				Enum.Material.Fabric, -36, { name = "Wave3SpawnPennant", query = false })
			-- WAVE5: diamond tip under each flag (rectangles read as cards)
			local tip = box(fg, px, py - 0.95, pz, 0.62, 0.62, 0.09, color3(PALETTE[i % #PALETTE + 1].id),
				Enum.Material.Fabric, -36, { name = "Wave5PennantTip", query = false })
			tip.CFrame = tip.CFrame * CFrame.Angles(0, 0, math.rad(45))
		end
		for i, id in ipairs({ "sage", "brick_red", "butter", "teal", "navy" }) do
			P(fg, Vector3.new(0.1, 2.2 - i * 0.25, 1.7 - i * 0.2),
				CFrame.new(3 + i * 3.4, 0.42, 61 - i * 3.1) * CFrame.Angles(0, 0, math.rad(90)),
				color3(id), Enum.Material.SmoothPlastic,
				{ name = "Wave3SpawnSplatter", shape = Enum.PartType.Cylinder, query = false, refl = 0.2 })
		end
	end
	-- hold-E prompt at the shop door opens the panel (no letter
	-- keys for core actions; TAKE A JOB/SHOP buttons do the same).
	-- No physical job board (Bobby 2027-01-01): TAKE A JOB tab only.
	addPrompt(promptAnchor(parent, CONFIG.ShopPos.X, 3, CONFIG.ShopPos.Z + 14, "ShopPrompt"),
		"Open shop", "TrueCoat Paint Supply", function(player)
			R.OpenPanel:FireClient(player, "shop")
		end, 0.45)
	-- truck yard east of shop
	box(parent, 52, 0.1, -52, 96, 0.24, 74, Color3.fromRGB(168, 170, 172), Enum.Material.Concrete, 0,
		{ name = "TruckYard", collide = true, tex = "concrete", texFaces = "Top" })
	for i = 0, 4 do
		box(parent, 14 + i * 19, 0.26, -52, 0.5, 0.06, 66, C.white, Enum.Material.SmoothPlastic, 0,
			{ query = false })
	end
	buildPaintTruck(parent, 34, -48, 0)
	buildPaintTruck(parent, 72, -56, 180)
	paintTrayStation(parent, -18, 26, 20, "sage", "white", nil) -- round 2: was (-6,62), a grey block in the spawn view
	-- deco houses across the street (south) + east storefront row
	makeHouse(parent, -120, 152, 180, { w = 44, d = 36, h = 20,
		wall = color3("butter"), roof = Color3.fromRGB(104, 88, 78), porch = true,
		shutter = color3("teal"), name = "DecoHouseA" })
	makeHouse(parent, -40, 156, 180, { w = 50, d = 38, h = 23,
		wall = color3("slate_blue"), roof = Color3.fromRGB(76, 80, 88), porch = true, garage = true,
		shutter = color3("white"), name = "DecoHouseB" })
	makeHouse(parent, 170, 150, 180, { w = 46, d = 36, h = 21,
		wall = color3("terracotta"), roof = Color3.fromRGB(92, 76, 66), porch = true,
		shutter = color3("cream"), name = "DecoHouseC" })
	makeHouse(parent, 190, -40, -90, { w = 48, d = 38, h = 22,
		wall = color3("sage"), roof = Color3.fromRGB(88, 82, 80), porch = true, garage = true,
		shutter = color3("white"), name = "DecoHouseD" })

	-- WAVE2 D2: deco-house surroundings (driveways, mailboxes, hedges,
	-- porch planters) so hub houses sit in yards, not on lawn.
	for _, hh in ipairs({ { -120, 152 }, { -40, 156 }, { 170, 150 } }) do
		box(parent, hh[1] + 14, 0.14, hh[2] - 30, 13, 0.24, 26, C.concrete, Enum.Material.Concrete, 0,
			{ name = "Wave2DecoDriveway", collide = true, tex = "concrete", texFaces = "Top" })
		makeMailbox(parent, hh[1] - 16, hh[2] - 42, 180)
		for i = 0, 3 do makeBush(parent, hh[1] - 18 + i * 9, hh[2] - 24, 0.95) end
		paintCan(parent, hh[1] - 8, 0.35, hh[2] - 26, "sage", 1.1)
	end
	box(parent, 158, 0.14, -26, 26, 0.24, 13, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Wave2DecoDriveway", collide = true, tex = "concrete", texFaces = "Top" })
	makeMailbox(parent, 146, -62, 90)
	for i = 0, 3 do makeBush(parent, 164, -58 + i * 9, 0.95) end
	-- reserved future lots (grassed, stakes, lumber, small sign)
	for _, lot in ipairs({ { -190, -60, "FUTURE: APARTMENT BLOCK" }, { -190, 30, "FUTURE: SCHOOL" },
		{ 190, 40, "FUTURE: CHURCH" } }) do
		local lx, lz, label = lot[1], lot[2], lot[3]
		box(parent, lx, 0.12, lz, 84, 0.24, 64, Color3.fromRGB(150, 142, 128), Enum.Material.Ground, 0,
			{ name = "ReservedLot", collide = true })
		speckle(parent, lx, lz, 80, 60, 0.27, 90,
			{ Color3.fromRGB(132, 124, 110), Color3.fromRGB(168, 160, 144) },
			Enum.Material.Ground, math.floor(lx) + 500, 0.4, 1.1)
		box(parent, lx, 0.5, lz - 14, 52, 1, 2, C.concrete, Enum.Material.Concrete, 0, { name = "FoundationOutline", collide = true })
		box(parent, lx, 0.5, lz + 14, 52, 1, 2, C.concrete, Enum.Material.Concrete, 0, { name = "FoundationOutline", collide = true })
		box(parent, lx - 26, 0.5, lz, 2, 1, 30, C.concrete, Enum.Material.Concrete, 0, { name = "FoundationOutline", collide = true })
		box(parent, lx + 26, 0.5, lz, 2, 1, 30, C.concrete, Enum.Material.Concrete, 0, { name = "FoundationOutline", collide = true })
		mowStripes(parent, lx, lz, 84, 64, 0.27, 12)
		for i = 0, 4 do
			box(parent, lx - 24 + i * 2.2, 1.1, lz + 14, 1.9, 2.2, 16, C.wood, Enum.Material.WoodPlanks, 0,
				{ name = "LumberStack", shadow = true })
		end
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				box(parent, lx + sx * 38, 1.6, lz + sz * 28, 0.4, 3.2, 0.4, Color3.fromRGB(216, 110, 52),
					Enum.Material.SmoothPlastic, 0, { name = "SurveyStake", query = false })
			end
		end
		sign(parent, lx, 4.6, lz - 26, 20, 3.6, 180, label, "coming in a later update",
			Color3.fromRGB(70, 74, 80), C.white)
		-- WAVE2 D1: reserved lots get real shells (was flat foundation
		-- outline + sign): framed walls per future building, scaffold,
		-- material stacks. Visual only, no paint surfaces.
		local shellC = Color3.fromRGB(206, 196, 178)
		if string.find(label, "APARTMENT") then
			for lvl = 0, 1 do
				box(parent, lx, 5 + lvl * 9.5, lz - 14, 52, 9, 0.8, shellC, Enum.Material.Brick, 0,
					{ name = "Wave2ShellWall", collide = true, shadow = true })
				box(parent, lx - 26, 5 + lvl * 9.5, lz, 0.8, 9, 28, shellC, Enum.Material.Brick, 0,
					{ name = "Wave2ShellWall", collide = true, shadow = true })
				for i = 0, 4 do
					box(parent, lx - 20 + i * 10, 6 + lvl * 9.5, lz - 13.5, 5.4, 5.6, 0.3, C.glass,
						Enum.Material.Glass, 0, { name = "Wave2ShellWindow", transp = 0.35, query = false })
				end
			end
			box(parent, lx, 19.6, lz - 7, 54, 0.9, 30, Color3.fromRGB(96, 90, 86), Enum.Material.Slate, 0,
				{ name = "Wave2ShellRoofSlab", collide = true, shadow = true })
		elseif string.find(label, "SCHOOL") then
			box(parent, lx, 6.5, lz - 14, 52, 12, 0.8, Color3.fromRGB(188, 120, 92), Enum.Material.Brick, 0,
				{ name = "Wave2ShellWall", collide = true, shadow = true })
			for _, sx in ipairs({ -1, 1 }) do
				box(parent, lx + sx * 26, 6.5, lz, 0.8, 12, 28, Color3.fromRGB(188, 120, 92),
					Enum.Material.Brick, 0, { name = "Wave2ShellWall", collide = true, shadow = true })
			end
			for i = 0, 5 do
				box(parent, lx - 21 + i * 8.4, 8.2, lz - 13.5, 5.6, 6.4, 0.3, C.glass, Enum.Material.Glass, 0,
					{ name = "Wave2ShellWindow", transp = 0.35, query = false })
			end
			box(parent, lx, 13.4, lz - 7, 54, 0.9, 30, Color3.fromRGB(80, 84, 92), Enum.Material.Slate, 0,
				{ name = "Wave2ShellRoofSlab", collide = true, shadow = true })
			sign(parent, lx, 15.6, lz - 13.2, 22, 2.6, 180, "MAPLE SCHOOL", "opening soon", C.black, C.white)
		else -- church: nave walls + steeple frame
			for _, sx in ipairs({ -1, 1 }) do
				box(parent, lx + sx * 15, 7, lz, 0.8, 13, 34, C.white, Enum.Material.WoodPlanks, 0,
					{ name = "Wave2ShellWall", collide = true, shadow = true })
				for i = 0, 2 do
					box(parent, lx + sx * 15.5, 8.4, lz - 10 + i * 10, 0.3, 7.5, 3.2,
						({ color3("teal"), color3("butter"), color3("brick_red") })[i + 1],
						Enum.Material.Glass, 0, { name = "Wave2StainedGlass", transp = 0.25, query = false })
				end
				local roofPart = box(parent, lx + sx * 7.6, 16.4, lz, 17.5, 0.5, 36,
					Color3.fromRGB(88, 82, 80), Enum.Material.Slate, 0,
					{ name = "Wave2ShellRoof", collide = true, shadow = true })
				roofPart.CFrame = CFrame.new(lx + sx * 7.6, 16.4, lz) * CFrame.Angles(0, 0, math.rad(sx * 26))
			end
			box(parent, lx, 11, lz - 17, 7, 22, 7, C.white, Enum.Material.WoodPlanks, 0,
				{ name = "Wave2Steeple", collide = true, shadow = true })
			P(parent, Vector3.new(8.6, 9, 8.6), CFrame.new(lx, 26.5, lz - 17),
				Color3.fromRGB(70, 76, 88), Enum.Material.Slate,
				{ name = "Wave2SteepleCap", mesh = "cone", shadow = true })
		end
		scaffold(parent, lx + 33, lz - 8, 90, 11)
		for i = 0, 2 do
			paintCan(parent, lx - 34 + i * 2.8, 0.35, lz + 20, PALETTE[i + 2].id, 1.3)
		end
	end
	-- park corner NW: trees, path, picnic tables
	for _, t in ipairs({ { -210, -150, 1.4 }, { -170, -168, 1.15 }, { -130, -146, 1.3 },
		{ 210, -160, 1.25 }, { 160, -176, 1.4 }, { -226, 120, 1.2 }, { 226, 130, 1.3 } }) do
		makeTree(parent, t[1], t[2], t[3], false)
	end
	for _, p in ipairs({ { -186, -128 }, { -150, -120 } }) do
		box(parent, p[1], 2.6, p[2], 10, 0.4, 4.4, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "PicnicTable", collide = true, shadow = true })
		for _, sz in ipairs({ -1, 1 }) do
			box(parent, p[1], 1.5, p[2] + sz * 3.4, 10, 0.35, 1.6, C.wood, Enum.Material.WoodPlanks, 0,
				{ name = "PicnicBench", collide = true })
		end
	end
	for _, l in ipairs({ { -90, 84 }, { 60, 84 }, { -160, 84 }, { 170, 84 }, { 98, -40 }, { 98, 30 } }) do
		makeStreetlight(parent, l[1], l[2], 1)
	end
	makeHydrant(parent, 88, 80)
	hedgeRun(parent, -248, -196, 248, -196, 7)
	hedgeRun(parent, -248, 196, 248, 196, 7)
	hedgeRun(parent, -248, -196, -248, 196, 7)
	hedgeRun(parent, 248, -196, 248, 196, 7)
	CONFIG.buildDeep3(parent) -- DEEP3 spawn/horizon wave
	CONFIG.buildDeep5(parent) -- DEEP5 medallion/can-arch/balloon
  CONFIG.buildDeep6(parent) -- DEEP6 color lab/swatch fan/waterfall
  CONFIG.buildDeep7(parent) -- DEEP7 prep station/tape tower/drop-cloth hero
end

local function setupLighting()
	-- muted-realistic afternoon: lower sun models surfaces, ambient
	-- pulled down so shadows read, saturation negative (no cartoon).
	-- Technology itself is serialized in the .rbxlx (Future=4) and is
	-- not scriptable; these are its Unified Lighting successors.
	pcall(function() Lighting.LightingStyle = Enum.LightingStyle.Realistic end)
	pcall(function() Lighting.PrioritizeLightingQuality = true end)
	Lighting.ClockTime = 14.6 -- ref-bar: bright warm afternoon
	pcall(function() Lighting.GeographicLatitude = 41.7 end)
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(168, 150, 128)
	Lighting.OutdoorAmbient = Color3.fromRGB(192, 176, 150)
	pcall(function() Lighting.ExposureCompensation = 0.12 end)
	Lighting.FogColor = Color3.fromRGB(255, 216, 172)
	Lighting.FogStart = 350 -- site/hub reads with depth; slots 1000+ away fogged out
	Lighting.FogEnd = 900
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.18
	Lighting.EnvironmentDiffuseScale = 0.85
	Lighting.EnvironmentSpecularScale = 0.65
	local sky = Instance.new("Sky")
	pcall(function()
		sky.SunAngularSize = 12
		sky.MoonAngularSize = 8
		sky.CelestialBodiesShown = true
	end)
	sky.Parent = Lighting
	local atm = Instance.new("Atmosphere")
	atm.Density = 0.18
	atm.Offset = 0.15
	atm.Color = Color3.fromRGB(255, 224, 186)
	atm.Decay = Color3.fromRGB(214, 150, 110)
	atm.Glare = 0.15
	atm.Haze = 1.2
	atm.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.42 -- ref-bar: vibrant, not muted
	cc.Contrast = 0.12
	cc.Brightness = 0.02
	pcall(function() cc.TintColor = Color3.fromRGB(255, 244, 230) end)
	cc.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.15
	bloom.Size = 18
	bloom.Threshold = 1.2
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	pcall(function() rays.Intensity = 0.06; rays.Spread = 0.7 end)
	rays.Parent = Lighting
end


---------------------------------------------------------------- HUB (v6, generous: Bobby "better too big then too small")
-- ~520x420 company yard at the origin. Shop north-center,
-- plaza south-center, wide main street between them, truck yard west,
-- leaderboard/fountain plaza east, reserved future lots NE/NW,
-- park SW, deco storefronts lining both streets. NO job properties.
local HUB_W, HUB_D = 520, 420

local function reservedLot(parent, cx, cz, name, sub)
	-- grassed-over future lot with stacked materials: intentional, not
	-- an empty slab with a giant sign
	box(parent, cx, 0.24, cz, 86, 0.35, 64, Color3.fromRGB(80, 124, 62), Enum.Material.Grass, 0,
		{ name = "ReservedGrass", collide = true })
	mowStripes(parent, cx, cz, 84, 62, 0.46, 10.5)
	speckle(parent, cx, cz, 80, 58, 0.47, 60,
		{ Color3.fromRGB(96, 110, 70), Color3.fromRGB(120, 116, 92), Color3.fromRGB(70, 116, 58) },
		Enum.Material.Ground, math.floor(cx + cz + 900), 0.8, 2.2)
	box(parent, cx - 26, 0.5, cz + 18, 26, 0.5, 18, Color3.fromRGB(146, 140, 128), Enum.Material.Ground, 0,
		{ name = "GravelPatch", collide = true })
	for i = 0, 4 do -- lumber stack
		box(parent, cx - 26, 1.1 + i * 0.55, cz + 18, 16, 0.5, 2.2, C.wood, Enum.Material.WoodPlanks,
			(i % 2) * 2 - 1, { name = "LumberStack", shadow = true, collide = i == 0 })
	end
	for i = 0, 2 do -- pallets + block stack
		box(parent, cx + 22 + i * 6.5, 0.85, cz + 16, 5.6, 0.5, 5.6, C.woodDark, Enum.Material.WoodPlanks, i * 7,
			{ name = "Pallet", shadow = true })
		box(parent, cx + 22 + i * 6.5, 2.0, cz + 16, 4.6, 1.8, 4.6, C.concrete, Enum.Material.Concrete, i * 7,
			{ name = "BlockStack", shadow = true, collide = true })
	end
	for _, px in ipairs({ cx - 13, cx + 13 }) do
		box(parent, px, 3.2, cz + 33, 0.6, 6.4, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	sign(parent, cx, 7.4, cz + 33, 27, 3.8, 180, name, sub, Color3.fromRGB(90, 96, 110), C.white)
	for i = 0, 5 do -- survey stakes
		box(parent, cx - 38 + i * 15.2, 1.1, cz - 30, 0.35, 2.2, 0.35, Color3.fromRGB(214, 116, 44),
			Enum.Material.Wood, 0, { collide = true })
	end
	makeTree(parent, cx - 44, cz - 34, 1.15, false)
	makeTree(parent, cx + 44, cz - 34, 1.05, true)
end



---------------------------------------------------------------- PLAYER DATA

-- DEEP5 real workers (was: client-only session helpers, wage never
-- charged, no benefit -- a fake HIRE button). Server-authoritative,
-- persisted, bounded passive net (payback ~2h, well under active
-- play); best-role assignment +25%. Same pattern as Pizza/Trash.
CONFIG.WORKER_ROLES = { "Lead Painter", "Trimmer", "Prep Hand", "Color Mixer" } -- DEEP6: braces (was string: ASSIGN errored, rejoin w/ hired crew died in loadData)
CONFIG.WORKERS = {
	{ id = "w1", name = "Theo the Prep Hand", stars = 2, speed = 55, skill = 48, stamina = 70,
		cost = 2500, wage = 20, earn = 30, best = "Prep Hand" },
	{ id = "w2", name = "Ines the Trimmer", stars = 3, speed = 72, skill = 78, stamina = 64,
		cost = 7500, wage = 48, earn = 74, best = "Trimmer" },
	{ id = "w3", name = "Rosa the Lead Painter", stars = 5, speed = 90, skill = 94, stamina = 88,
		cost = 20000, wage = 110, earn = 188, best = "Lead Painter" },
}
function CONFIG.workerNet(def, role)
	local earn = def.earn * (role == def.best and 1.25 or 1)
	return math.floor(earn + 0.5) - def.wage
end
function CONFIG.sanitizeWorkers(raw)
	local out = {}
	if type(raw) == "table" then
		for _, def in ipairs(CONFIG.WORKERS) do
			local w = raw[def.id]
			if type(w) == "table" and w.hired == true then
				local role = def.best
				for _, r in ipairs(CONFIG.WORKER_ROLES) do if w.role == r then role = r end end
				out[def.id] = { hired = true, role = role }
			end
		end
	end
	return out
end
function CONFIG.workerDefsPayload()
	local out = {}
	for _, def in ipairs(CONFIG.WORKERS) do
		out[#out + 1] = { id = def.id, name = def.name, stars = def.stars,
			speed = def.speed, skill = def.skill, stamina = def.stamina,
			cost = def.cost, wage = def.wage, earn = def.earn, best = def.best,
			netBest = CONFIG.workerNet(def, def.best) }
	end
	return out
end

local function defaultData()
	return { coins = 300, level = 1, xp = 0, -- CREW-A first buy: starter grant = Bigger load tier 1
		tiers = { roller = 0, load = 0, brush = 0, pole = 0, scaffold = 0 },
		tool = "roller", colorId = "sage", loadedColor = "sage",
		load = 100, overloadedUntil = 0, savedJob = nil, instance = nil,
		lastAim = nil, lastAimAt = 0, toastAt = {},
		jobsDone = 0, contractDay = 0, contractDone = false, lastTakeAt = -99,
		weeklyWeek = 0, weeklyProgress = 0, weeklyDone = false,
		settings = { volume = 0.8, muted = false, particles = true, shake = true, hints = true, detail = "high",
			textScale = 1, reducedMotion = false, colorblind = false, promptKey = "E" }, -- round 8 a11y
		totalEarned = 0, bestPct = 0, lastBuyAt = -99, lastDipAt = -99,
		rankPoints = 0, fundLevel = 0, goalsDone = {}, workers = {} } -- DEEP5 real crew
end

function toast(player, msg) R.Toast:FireClient(player, msg) end

-- WAVE4 concurrency guard (see CONFIG.MaxConcurrentBigSites).
local bigQueue = {} -- { player, jobId, name } waiting for a BIG spot
local function bigSiteCap()
	local o = Workspace:GetAttribute("MaxConcurrentBigSites")
	if type(o) == "number" and o == o and o >= 1 then
		return math.clamp(math.floor(o), 1, 32)
	end
	return CONFIG.MaxConcurrentBigSites or 16
end
local function activeBigCount()
	local n, seen = 0, {}
	for _, d in pairs(playerData) do
		-- co-op partners share one instance: count the SITE once
		if d.instance and d.instance.job.tier == "big" and not seen[d.instance] then
			seen[d.instance] = true
			n += 1
		end
	end
	return n
end
local function bigQueuePos(player)
	for i, q in ipairs(bigQueue) do if q.player == player then return i end end
	return nil
end
local function notifyBigQueue()
	while #bigQueue > 0 and activeBigCount() < bigSiteCap() do
		local q = table.remove(bigQueue, 1)
		local d = playerData[q.player]
		if d and not d.instance then -- playerData presence = still in server
			toast(q.player, "A BIG PROJECT spot opened -- take " .. q.name
				.. " in TAKE A JOB now and your site will build.")
		end
	end
end
local function toastThrottled(player, key, msg, seconds)
	local d = playerData[player]
	if not d then return end
	local now = os.clock()
	if now - (d.toastAt[key] or -99) < (seconds or 6) then return end
	d.toastAt[key] = now
	toast(player, msg)
end

---------------------------------------------------------------- CO-OP (round 4, flag OFF by default)
-- Same model as Pressure Wash v9: server owns coverage nodes; mask
-- strokes are quantized segment entries, batched to ALL members
-- (sender included, no prediction) so EditableImage masks converge.
-- Late join = checkpoint snapshot (painted node list) + bounded log
-- replay. Bonus-wall free paint has no nodes: it rides the log only,
-- so after a compaction a late joiner may miss old bonus paint
-- (visual only, zero %/pay effect). Helpers on CONFIG (local limit).
function CONFIG.coopEnabled()
	local o = Workspace:GetAttribute("CoopEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Coop.Enabled == true
end
function CONFIG.coopIsMember(inst, player)
	return inst ~= nil and inst.members ~= nil and inst.members[player] == true
end
function CONFIG.coopMemberList(inst)
	local out = {}
	if inst and inst.memberList then
		for _, m in ipairs(inst.memberList) do
			if playerData[m] and inst.members[m] then table.insert(out, m) end
		end
	end
	return out
end
function CONFIG.coopCheckpoint(inst)
	if not inst or not inst.nodes then return end
	local painted = {}
	for i, n in ipairs(inst.nodes) do
		if n.color then table.insert(painted, { i = i, colorId = n.color }) end
	end
	inst.coopSnapshot = { seq = inst.coopSeq or 0, painted = painted }
	inst.coopLog = {}
end
function CONFIG.coopFlush(inst)
	if not inst or not inst.coopPending or #inst.coopPending == 0 then return end
	local batch = inst.coopPending
	inst.coopPending = {}
	for start = 1, #batch, CONFIG.Coop.StrokeBatchMax do
		local slice = {}
		for i = start, math.min(#batch, start + CONFIG.Coop.StrokeBatchMax - 1) do
			table.insert(slice, batch[i])
		end
		for _, member in ipairs(CONFIG.coopMemberList(inst)) do
			R.PaintStrokeBatch:FireClient(member,
				{ jobId = inst.job.id, slot = inst.slot, strokes = slice })
		end
	end
end
-- stroke = {from,to,tool,width,colorId,strength,drip,nx,nz}
-- Returns true when co-op batched it; false = legacy immediate path.
function CONFIG.coopRecordStroke(inst, stroke)
	if not CONFIG.coopEnabled() or not inst then return false end
	inst.coopSeq = (inst.coopSeq or 0) + 1
	local function q(v) return math.floor(v * 20 + 0.5) / 20 end
	local entry = { inst.coopSeq,
		q(stroke.from.X), q(stroke.from.Y), q(stroke.from.Z),
		q(stroke.to.X), q(stroke.to.Y), q(stroke.to.Z),
		stroke.tool, stroke.width, stroke.colorId, stroke.strength,
		stroke.drip and 1 or 0, stroke.nx or 0, stroke.nz or 0 }
	table.insert(inst.coopLog, entry)
	table.insert(inst.coopPending, entry)
	if #inst.coopLog > CONFIG.Coop.StrokeLogMax then
		CONFIG.coopCheckpoint(inst)
		inst.coopCompactions = (inst.coopCompactions or 0) + 1
	end
	if #inst.coopPending >= CONFIG.Coop.StrokeBatchMax then
		CONFIG.coopFlush(inst)
	end
	return true
end
task.spawn(function()
	local tick = 0
	while true do
		task.wait(CONFIG.Coop.StrokeBatchInterval)
		tick += 1
		if tick % 8 == 0 then CONFIG.applySeasonal() CONFIG.pollEnv(0.96) end -- poll: attribute signal is a fast path, not the only path
		if CONFIG.coopEnabled() then
			if tick % 8 == 0 then CONFIG.coopSweep() end
			if tick % 40 == 0 and sendStateRef then
				for pl, pd in pairs(playerData) do
					if pd.coopInvite or (pd.instance and pd.instance.owner == pl) then sendStateRef(pl) end
				end
			end
			local seen = {}
			for _, d in pairs(playerData) do
				if d.instance and not seen[d.instance] then
					seen[d.instance] = true
					CONFIG.coopFlush(d.instance)
				end
			end
		end
	end
end)


-- ROUND 7 invite-picker state (mirror of PW): roster only for a site
-- owner who can still invite. Status: hub|site|pending|cooldown|level.
function CONFIG.coopStateFor(player, d, inst)
	local enabled = CONFIG.coopEnabled()
	local names, crew = {}, {}
	if inst then
		for _, m in ipairs(CONFIG.coopMemberList(inst)) do
			table.insert(names, m.Name)
			table.insert(crew, { name = m.Name, owner = inst.owner == m })
		end
	end
	local inv = d.coopInvite
	local invite = nil
	if enabled and inv and inv.expires > os.clock() and inv.from then
		invite = { from = inv.from.Name, job = inv.inst and inv.inst.job.name or "co-op job",
			expiresIn = math.max(0, math.ceil(inv.expires - os.clock())),
			paySplit = CONFIG.Coop.PaySplit }
	end
	local roster = {}
	local canInvite = enabled and inst ~= nil and inst.owner == player
		and #names < CONFIG.Coop.MaxMembers
	if canInvite then
		local now = os.clock()
		for _, p in ipairs(Players:GetPlayers()) do
			local pd = playerData[p]
			if p ~= player and pd and not CONFIG.coopIsMember(inst, p) then
				local status, note = "hub", nil
				if pd.instance then status = "site"
				elseif pd.coopInvite and pd.coopInvite.expires > now then status = "pending"
				elseif pd.coopDeclined and (pd.coopDeclined[player] or 0) > now then
					status = "cooldown"
					note = math.ceil(pd.coopDeclined[player] - now)
				elseif pd.level < inst.job.level then
					status = "level"
					note = inst.job.level
				end
				table.insert(roster, { name = p.Name, level = pd.level,
					status = status, note = note })
			end
		end
		table.sort(roster, function(a, b)
			local ae, be = a.status == "hub", b.status == "hub"
			if ae ~= be then return ae end
			return a.name < b.name
		end)
		while #roster > CONFIG.Coop.RosterMax do table.remove(roster) end
	end
	return { enabled = enabled, isOwner = inst ~= nil and inst.owner == player,
		members = names, crew = crew, roster = roster, canInvite = canInvite,
		crewFull = #names >= CONFIG.Coop.MaxMembers,
		paySplit = CONFIG.Coop.PaySplit, invite = invite,
		inviteFrom = invite and invite.from or nil }
end
function CONFIG.coopSweep()
	if not CONFIG.coopEnabled() or not sendStateRef then return end
	local now = os.clock()
	for p, pd in pairs(playerData) do
		local inv = pd.coopInvite
		if inv and inv.expires <= now then
			pd.coopInvite = nil
			toast(p, "That co-op invite expired -- ask for a fresh one.")
			if inv.from and playerData[inv.from] then
				toast(inv.from, p.Name .. " let the co-op invite expire.")
				sendStateRef(inv.from)
			end
			sendStateRef(p)
		end
	end
end

---------------------------------------------------------------- ROUND 8 ENV (season 2 / day-night / weather, all OFF)
-- One lighting authority: base afternoon + season tint (season 2
-- wins over season 1) + weather grey/fog + day-night clock/ambient.
-- Everything off restores the exact base values. Work lights
-- (hub + every site) brighten at night / in weather so dirt masks
-- stay readable; readability numbers are computed, not eyeballed.
CONFIG.envClock = CONFIG.DayNight.StartClock
CONFIG.workLights = {} -- { light=PointLight|nil, head=Part }
CONFIG.trophyLamps = {} -- achievement id -> lamp part (trophy hall)
function CONFIG.envAttr(name, fallback)
	local o = Workspace:GetAttribute(name)
	if type(o) == "boolean" then return o end
	return fallback == true
end
function CONFIG.season2Enabled() return CONFIG.envAttr("Seasonal2Enabled", CONFIG.Seasonal2.Enabled) end
function CONFIG.dayNightEnabled() return CONFIG.envAttr("DayNightEnabled", CONFIG.DayNight.Enabled) end
function CONFIG.weatherEnabled() return CONFIG.envAttr("WeatherEnabled", CONFIG.Weather.Enabled) end
function CONFIG.nightFactor(clock)
	-- 0 = full day, 1 = full night (smooth dawn/dusk shoulders)
	local sun = math.sin((clock - 6) / 12 * math.pi) -- 1 at noon, -1 midnight
	return math.clamp(0.5 - sun * 0.85, 0, 1)
end
function CONFIG.npcPhase()
	if not CONFIG.dayNightEnabled() then return "day", 1 end
	local nf = CONFIG.nightFactor(CONFIG.envClock)
	if nf > 0.65 then return "night", 0.35 end
	if nf > 0.25 then return "dusk", 0.7 end
	return "day", 1
end
CONFIG.baseLighting = CONFIG.baseLighting or {
	amb = Color3.fromRGB(168, 150, 128), out = Color3.fromRGB(192, 176, 150),
	fog = Color3.fromRGB(255, 216, 172) }
function CONFIG.applyLighting()
	local amb, out, fog = CONFIG.baseLighting.amb, CONFIG.baseLighting.out, CONFIG.baseLighting.fog
	local bright, fogStart, fogEnd = 2.6, 350, 900
	if seasonalEnabled() then -- Autumn Colors tint (round 7)
		amb, out = Color3.fromRGB(158, 122, 86), Color3.fromRGB(184, 146, 106)
		fog, bright = Color3.fromRGB(234, 208, 180), 2.1
	end
	if CONFIG.season2Enabled() then -- Spring Palette tint wins
		amb, out = Color3.fromRGB(132, 164, 118), Color3.fromRGB(164, 194, 142)
		fog, bright = Color3.fromRGB(210, 236, 214), 2.35
	end
	local nf = 0
	if CONFIG.dayNightEnabled() then
		local override = Workspace:GetAttribute("DayNightClock")
		if type(override) == "number" and override == override then
			CONFIG.envClock = override % 24
		end
		nf = CONFIG.nightFactor(CONFIG.envClock)
		Lighting.ClockTime = CONFIG.envClock
		-- ambient floor stays high enough that dirt vs surface
		-- contrast survives; work lights add the rest on site
		local floor_ = 1 - nf * 0.55
		amb = Color3.new(amb.R * floor_ * 0.82, amb.G * floor_ * 0.88, amb.B * floor_)
		out = Color3.new(out.R * floor_ * 0.82, out.G * floor_ * 0.88, out.B * floor_)
		fog = Color3.new(fog.R * (1 - nf * 0.6), fog.G * (1 - nf * 0.58), fog.B * (1 - nf * 0.5))
		bright = bright * (1 - nf * 0.45)
	else
		Lighting.ClockTime = 14.6
	end
	if CONFIG.weatherEnabled() then
		bright = bright * 0.82
		fogStart, fogEnd = 110, 430
		fog = Color3.new((fog.R + 0.62) / 2, (fog.G + 0.66) / 2, (fog.B + 0.72) / 2)
	end
	Lighting.Ambient, Lighting.OutdoorAmbient = amb, out
	Lighting.FogColor, Lighting.Brightness = fog, bright
	Lighting.FogStart, Lighting.FogEnd = fogStart, fogEnd
	local lampOn = nf > 0.25 or CONFIG.weatherEnabled()
	for i = #CONFIG.workLights, 1, -1 do
		local w = CONFIG.workLights[i]
		local alive = false
		pcall(function() alive = w.head:IsDescendantOf(Workspace) end)
		if not alive then
			table.remove(CONFIG.workLights, i)
		else
			if w.light then w.light.Brightness = lampOn and 3.0 or 0.35 end
			w.head.Material = lampOn and Enum.Material.Neon or Enum.Material.SmoothPlastic
		end
	end
	return nf
end
-- Mask readability model: relative-luminance contrast of each
-- palette color against primer + mid siding, at night ambient
-- floor with work-light boost. Uniform dimming preserves ratio;
-- the absolute luminance gap is what work lights protect.
function CONFIG.readability()
	local function lum(c) return 0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B end
	local nightScale = 0.45 -- ambient floor factor at full night
	local boost = 0.65 -- work-light contribution (lamp Brightness 3.0, Range 58) on site surfaces
	local total = nightScale + boost -- diffuse contrast scales with total light
	local worstRatio, worstGap, worstDist = 99, 99, 99
	for _, dt in ipairs(PALETTE) do
		local pc = Color3.fromRGB(dt.rgb[1], dt.rgb[2], dt.rgb[3])
		for _, surf in ipairs({ 0.72 }) do -- unpainted surface = light primer
			local a = lum(pc) * total
			local b = surf * total
			local hi, lo = math.max(a, b), math.min(a, b)
			worstRatio = math.min(worstRatio, (hi + 0.05) / (lo + 0.05))
			worstGap = math.min(worstGap, hi - lo)
			-- hue distance carries butter/cream on primer (lum-close)
			worstDist = math.min(worstDist, total * math.sqrt(
				(pc.R - surf) ^ 2 + (pc.G - surf) ^ 2 + (pc.B - surf) ^ 2))
		end
	end
	return { minRatio = worstRatio, minGap = worstGap, minColorDist = worstDist,
		workLights = #CONFIG.workLights, night = CONFIG.nightFactor(CONFIG.envClock) }
end
function CONFIG.envState()
	local phase = CONFIG.npcPhase()
	return { season2 = { enabled = CONFIG.season2Enabled(), name = CONFIG.Seasonal2.Name,
			decorParts = CONFIG.seasonalDecor2 and CONFIG.seasonalDecor2.count or 0 },
		dayNight = CONFIG.dayNightEnabled(), weather = CONFIG.weatherEnabled(),
		weatherName = CONFIG.Weather.Name, clock = CONFIG.envClock, phase = phase,
		readability = CONFIG.readability() }
end
-- Tripod work light: 3 splayed legs, crossbar, twin lamp heads.
-- Collide on legs/head (real prop), query off, one PointLight
-- through the per-scene cap. Built at hub + every private site.
function CONFIG.buildWorkLight(parent, x, z, yawDeg)
	local m = model(parent, "WorkLight")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2
		P(m, Vector3.new(0.22, 6.4, 0.22),
			base * CFrame.new(math.cos(a) * 1.15, 3.0, math.sin(a) * 1.15)
				* CFrame.Angles(math.sin(a) * 0.36, 0, -math.cos(a) * 0.36),
			Color3.fromRGB(52, 56, 62), Enum.Material.Metal,
			{ name = "WorkLightLeg", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.9, 0.24, 0.9),
			base * CFrame.new(math.cos(a) * 2.05, 0.14, math.sin(a) * 2.05),
			Color3.fromRGB(40, 42, 48), Enum.Material.Rubber,
			{ name = "WorkLightFoot", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(0.34, 2.2, 0.34), base * CFrame.new(0, 6.6, 0),
		Color3.fromRGB(52, 56, 62), Enum.Material.Metal,
		{ name = "WorkLightMast", shape = Enum.PartType.Cylinder, collide = true })
	box(m, 0, 0, 0, 0.1, 0.1, 0.1, C.black, Enum.Material.Metal, 0, { query = false, transp = 1 })
	local head = P(m, Vector3.new(2.6, 1.15, 0.7), base * CFrame.new(0, 7.9, 0),
		Color3.fromRGB(38, 42, 50), Enum.Material.Metal,
		{ name = "WorkLightHead", collide = true, shadow = true })
	local lampFaces = {}
	for _, sx in ipairs({ -0.68, 0.68 }) do
		lampFaces[#lampFaces + 1] = P(m, Vector3.new(1.05, 0.82, 0.16), base * CFrame.new(sx, 7.9, -0.42),
			Color3.fromRGB(255, 244, 214), Enum.Material.SmoothPlastic,
			{ name = "WorkLightLamp", query = false, refl = 0.3 })
		P(m, Vector3.new(1.2, 0.14, 0.3), base * CFrame.new(sx, 8.42, -0.4),
			Color3.fromRGB(38, 42, 50), Enum.Material.Metal,
			{ name = "WorkLightVisor", query = false })
	end
	-- cable coil at the base
	P(m, Vector3.new(0.5, 1.7, 1.7), base * CFrame.new(1.9, 0.55, 0.8) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(240, 140, 40), Enum.Material.Rubber,
		{ name = "WorkLightCable", shape = Enum.PartType.Cylinder, query = false })
	local light = pointLight(head, Color3.fromRGB(255, 240, 210), 0.35, 58)
	-- both lamp faces register (was: only the second face lit at night)
	for _, face in ipairs(lampFaces) do
		table.insert(CONFIG.workLights, { light = light, head = face })
	end
	return m
end
-- Achievements + collections derived ONLY from existing save fields
-- (display only: no new currency source/sink). Icons are shapes so
-- earned state never reads by color alone; client adds text labels.
function CONFIG.achievementsFor(d)
	local goals = 0
	for _ in pairs(d.goalsDone or {}) do goals += 1 end
	local defs = {
		{ id = "first_job", icon = "*", name = "First Coat", desc = "Finish your first job", cur = d.jobsDone or 0, need = 1 },
		{ id = "ten_jobs", icon = "#", name = "Regular", desc = "Finish 10 jobs", cur = d.jobsDone or 0, need = 10 },
		{ id = "fifty_jobs", icon = "@", name = "Site Veteran", desc = "Finish 50 jobs", cur = d.jobsDone or 0, need = 50 },
		{ id = "near_perfect", icon = "O", name = "Near Perfect", desc = "Finish a job at 98%+", cur = math.floor(d.bestPct or 0), need = 98 },
		{ id = "earn_25k", icon = "$", name = "Earner", desc = "Earn $25,000 lifetime", cur = d.totalEarned or 0, need = 25000 },
		{ id = "earn_150k", icon = "$", name = "Paint Tycoon", desc = "Earn $150,000 lifetime", cur = d.totalEarned or 0, need = 150000 },
		{ id = "rank_chief", icon = "^", name = "Crew Chief", desc = "Reach 40 rank points", cur = d.rankPoints or 0, need = 40 },
		{ id = "goals_all", icon = "+", name = "Goal Getter", desc = "Complete all 7 late-game goals", cur = goals, need = 7 },
		{ id = "fund_10", icon = "%", name = "Crew Patron", desc = "Crew Fund level 10", cur = d.fundLevel or 0, need = 10 },
		{ id = "level_10", icon = "!", name = "Seasoned", desc = "Reach level 10", cur = d.level or 1, need = 10 },
		{ id = "weekly_done", icon = "~", name = "Weekly Contract", desc = "Complete a weekly contract", cur = d.weeklyDone and 3 or (d.weeklyProgress or 0), need = 3 },
		{ id = "scaffold", icon = "A", name = "High Places", desc = "Own the tall scaffold", cur = (d.tiers and d.tiers.scaffold) or 0, need = 1 },
	}
	local out, earned = {}, 0
	for _, a in ipairs(defs) do
		a.earned = a.cur >= a.need
		if a.earned then earned += 1 end
		table.insert(out, a)
	end
	local tiers = d.tiers or {}
	return { list = out, earned = earned, total = #out,
		collections = {
			{ name = "Roller tiers", icon = "=", cur = tiers.roller or 0, need = #ROLLER_PRICE },
			{ name = "Load tiers", icon = "U", cur = tiers.load or 0, need = #LOAD_PRICE },
			{ name = "Brush tiers", icon = "/", cur = tiers.brush or 0, need = #BRUSH_PRICE },
			{ name = "Pole tiers", icon = "|", cur = tiers.pole or 0, need = #POLE_PRICE },
			{ name = "Late-game goals", icon = "+", cur = goals, need = 7 },
			{ name = "Career ranks", icon = "^", cur = math.min(8, 1 + math.floor((d.rankPoints or 0) / 18)), need = 8 },
		} }
end

function CONFIG.pruneWorkLights(folder)
	-- explicit registry cleanup on site teardown (Destroy alone
	-- would orphan entries until the next lighting pass)
	if not folder then return end
	for i = #CONFIG.workLights, 1, -1 do
		local head = CONFIG.workLights[i].head
		local inside = false
		pcall(function() inside = head:IsDescendantOf(folder) end)
		if inside then table.remove(CONFIG.workLights, i) end
	end
end
function CONFIG.trophyDisplay(player)
	local d = playerData[player]
	if not d then return 0 end
	local t = CONFIG.achievementsFor(d)
	for _, a in ipairs(t.list) do
		local lamp = CONFIG.trophyLamps[a.id]
		if lamp and lamp.Parent then
			lamp.Color = a.earned and Color3.fromRGB(255, 205, 70) or Color3.fromRGB(96, 104, 114)
			lamp.Material = a.earned and Enum.Material.Neon or Enum.Material.SmoothPlastic
		end
	end
	CONFIG.trophyViewer = player.Name
	return t.earned
end

---------------------------------------------------------------- SEASONAL (round 7, flag OFF)
-- First season "Autumn Colors": leaf garlands, ribbed pumpkins, hay
-- bales, leaf drifts, wreath, warm lanterns + warm lighting tint.
-- ONE decor folder, built/destroyed whole on toggle (no leaks,
-- partCount reconciled, lighting restored exactly). All decor
-- query/collide OFF. Budget <= CONFIG.Seasonal.PartBudget (300).
CONFIG.seasonalDecor = { folder = nil, count = 0, base = nil }
function CONFIG.seasonalClear()
	local sd = CONFIG.seasonalDecor
	if sd.folder then sd.folder:Destroy() sd.folder = nil end
	partCount -= sd.count
	sd.count = 0
	sd.base = nil
	CONFIG.applyLighting() -- round 8: one lighting authority
end
function CONFIG.seasonalBuild()
	local sd = CONFIG.seasonalDecor
	if sd.folder then return end -- idempotent rapid toggle-on
	local before = partCount
	local f = Instance.new("Folder")
	f.Name = "SeasonalDecor"
	f.Parent = worldRoot
	sd.folder = f
	local leafCols = { Color3.fromRGB(196, 110, 52), Color3.fromRGB(212, 164, 52),
		Color3.fromRGB(166, 72, 44), Color3.fromRGB(150, 96, 48) }
	local goldC = Color3.fromRGB(212, 172, 84)
	local function swag(x0, y0, z0, x1, y1, z1, n, seed)
		for i = 0, n do
			local t = i / n
			local x = x0 + (x1 - x0) * t
			local y = y0 + (y1 - y0) * t - math.sin(t * math.pi) * 1.5
			local z = z0 + (z1 - z0) * t
			P(f, Vector3.new(0.78, 0.78, 0.78), CFrame.new(x, y, z),
				leafCols[(i + seed) % #leafCols + 1], Enum.Material.Grass,
				{ name = "AutumnLeaf", shape = Enum.PartType.Ball, query = false })
			if i % 2 == 0 then
				P(f, Vector3.new(0.55, 0.95, 0.12),
					CFrame.new(x, y - 0.66, z) * CFrame.Angles(math.pi, 0, math.rad(i % 4 == 0 and 10 or -10)),
					i % 4 == 0 and goldC or leafCols[(i + seed + 1) % #leafCols + 1],
					Enum.Material.Fabric, { name = "AutumnRibbon", wedge = true, query = false })
			end
		end
	end
	swag(-14, 10.6, 58, 32, 10.6, 40, 18, 0)   -- spawn -> plaza
	swag(-102, 11.2, -42, -38, 11.2, -42, 18, 1) -- shop approach
	swag(-2, 10.8, 22, 50, 10.8, 22, 16, 2)   -- plaza south
	swag(34, 10.6, -34, 72, 10.6, -34, 14, 3) -- van yard
	-- warm paper lanterns under the spawn swag (emissive, no lights)
	for i = 0, 5 do
		local t = i / 5
		local lx, lz = -8 + t * 34, 55 - t * 13
		local ly = 10.6 - math.sin(t * math.pi) * 1.5
		P(f, Vector3.new(0.08, 0.8, 0.08), CFrame.new(lx, ly - 0.4, lz),
			C.woodDark, Enum.Material.Wood, { name = "LanternCord", query = false })
		P(f, Vector3.new(1.05, 1.25, 1.05), CFrame.new(lx, ly - 1.45, lz),
			i % 2 == 0 and Color3.fromRGB(246, 220, 184) or Color3.fromRGB(238, 196, 150),
			Enum.Material.SmoothPlastic, { name = "AutumnLantern", shape = Enum.PartType.Ball, query = false, refl = 0.1 })
		P(f, Vector3.new(0.5, 0.18, 0.5), CFrame.new(lx, ly - 2.12, lz),
			goldC, Enum.Material.Metal, { name = "LanternCap", shape = Enum.PartType.Cylinder, query = false })
	end
	-- ribbed pumpkins (main ball + side lobes + stem) by plaza/shop/yard
	local function pumpkin(px, pz, scale)
		local col = Color3.fromRGB(206, 116, 44)
		P(f, Vector3.new(2.2 * scale, 1.8 * scale, 2.2 * scale), CFrame.new(px, 0.95 * scale, pz),
			col, Enum.Material.SmoothPlastic, { name = "Pumpkin", shape = Enum.PartType.Ball, query = false, shadow = true })
		for _, sx in ipairs({ -0.85, 0.85 }) do
			P(f, Vector3.new(1.5 * scale, 1.6 * scale, 1.9 * scale),
				CFrame.new(px + sx * scale, 0.9 * scale, pz),
				Color3.fromRGB(196, 104, 40), Enum.Material.SmoothPlastic,
				{ name = "PumpkinLobe", shape = Enum.PartType.Ball, query = false })
		end
		P(f, Vector3.new(0.34 * scale, 0.8 * scale, 0.34 * scale),
			CFrame.new(px, 2.05 * scale, pz) * CFrame.Angles(0, 0, math.rad(14)),
			Color3.fromRGB(96, 116, 62), Enum.Material.Wood,
			{ name = "PumpkinStem", shape = Enum.PartType.Cylinder, query = false })
	end
	for _, pp in ipairs({ { 12, 54, 1 }, { 36, 38, 1.25 }, { -56, -40, 1.1 },
		{ -86, -40, 0.9 }, { 66, -40, 1 }, { 4, 70, 0.85 } }) do
		pumpkin(pp[1], pp[2], pp[3])
	end
	-- hay bales with twine bands along yard/plaza edges (off lanes)
	for _, hb in ipairs({ { 44, 58 }, { 58, -62 }, { -30, 58 } }) do
		P(f, Vector3.new(3.4, 3.4, 3.4), CFrame.new(hb[1], 1.7, hb[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(216, 184, 110), Enum.Material.Grass,
			{ name = "HayBale", shape = Enum.PartType.Cylinder, query = false, shadow = true })
		for _, off in ipairs({ -1.1, 0, 1.1 }) do
			P(f, Vector3.new(0.22, 3.55, 3.55),
				CFrame.new(hb[1] + off, 1.7, hb[2]) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(150, 116, 66), Enum.Material.Fabric,
				{ name = "HayTwine", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- leaf wreath on the gateway arch + leaf drifts (flat, walk-over)
	for k = 0, 11 do
		local a = k / 12 * math.pi * 2
		P(f, Vector3.new(0.7, 0.7, 0.7),
			CFrame.new(12 + math.cos(a) * 2.2, 9.0 + math.sin(a) * 2.2, 52),
			leafCols[k % #leafCols + 1], Enum.Material.Grass,
			{ name = "AutumnWreath", shape = Enum.PartType.Ball, query = false })
	end
	for i = -3, 3 do
		P(f, Vector3.new(6.5, 0.5, 3.6), CFrame.new(i * 11 + 8, 0.32, 72 + (i % 2) * 4),
			leafCols[(i + 4) % #leafCols + 1], Enum.Material.Grass,
			{ name = "LeafDrift", shape = Enum.PartType.Ball, query = false })
		P(f, Vector3.new(4.4, 0.4, 2.8), CFrame.new(i * 13 - 20, 0.3, 30),
			Color3.fromRGB(206, 140, 76), Enum.Material.Grass,
			{ name = "LeafDrift", shape = Enum.PartType.Ball, query = false })
	end
	sign(f, 9, 8.2, 52, 17, 2.6, 180, "AUTUMN COLORS", "seasonal colors in COLORS - annex free paint",
		Color3.fromRGB(120, 70, 40), C.white)
	for _, d in ipairs(f:GetDescendants()) do if d:IsA("BasePart") then d.CanQuery = false end end
	sd.count = partCount - before
	CONFIG.applyLighting() -- round 8: autumn tint via central manager
end
function CONFIG.applySeasonal()
	if seasonalEnabled() then CONFIG.seasonalBuild() else CONFIG.seasonalClear() end
end
pcall(function()
	Workspace:GetAttributeChangedSignal("SeasonalEnabled"):Connect(function()
		CONFIG.applySeasonal()
		if sendStateRef then
			for pl in pairs(playerData) do sendStateRef(pl) end
		end
	end)
end)


---------------------------------------------------------------- SEASON 2 (round 8, flag OFF) "Spring Palette"
-- Blossom garlands, tulip planters, rainbow swatch arch, seedling
-- pots, butterflies, watering cans. ONE folder whole, 0 collide/
-- query, budget <= 300, lighting via applyLighting, visual only
-- (no palette colors, no contract mult -- economy untouched).
CONFIG.seasonalDecor2 = { folder = nil, count = 0 }
function CONFIG.seasonal2Clear()
	local sd = CONFIG.seasonalDecor2
	if sd.folder then sd.folder:Destroy() sd.folder = nil end
	partCount -= sd.count
	sd.count = 0
	CONFIG.applyLighting()
end
function CONFIG.seasonal2Build()
	local sd = CONFIG.seasonalDecor2
	if sd.folder then return end
	local before = partCount
	local f = Instance.new("Folder")
	f.Name = "SeasonalDecor2"
	f.Parent = worldRoot
	sd.folder = f
	local blossom = { Color3.fromRGB(232, 178, 196), Color3.fromRGB(240, 214, 204),
		Color3.fromRGB(196, 214, 168), Color3.fromRGB(244, 230, 200) }
	local leafC = Color3.fromRGB(92, 140, 82)
	local function swag(x0, y0, z0, x1, y1, z1, n, seed)
		for i = 0, n do
			local t = i / n
			local x = x0 + (x1 - x0) * t
			local y = y0 + (y1 - y0) * t - math.sin(t * math.pi) * 1.5
			local z = z0 + (z1 - z0) * t
			P(f, Vector3.new(0.74, 0.74, 0.74), CFrame.new(x, y, z),
				blossom[(i + seed) % #blossom + 1], Enum.Material.Grass,
				{ name = "SpringBlossom", shape = Enum.PartType.Ball, query = false })
			if i % 2 == 0 then
				P(f, Vector3.new(0.55, 0.95, 0.12),
					CFrame.new(x, y - 0.66, z) * CFrame.Angles(math.pi, 0, math.rad(i % 4 == 0 and 9 or -9)),
					i % 4 == 0 and color3("butter") or leafC, Enum.Material.Fabric,
					{ name = "SpringRibbon", wedge = true, query = false })
			end
		end
	end
	swag(-14, 10.6, 58, 32, 10.6, 40, 18, 0)
	swag(-102, 11.2, -42, -38, 11.2, -42, 18, 1)
	swag(-2, 10.8, 22, 50, 10.8, 22, 16, 2)
	-- rainbow swatch arch over the entry walk (palette wedges on arc)
	for k = 0, 11 do
		local a = k / 11 * math.pi
		local ax, ay = 2 + math.cos(a) * 9, 1.2 + math.sin(a) * 10.5
		P(f, Vector3.new(2.1, 3.0, 0.28),
			CFrame.new(ax, ay, 66) * CFrame.Angles(0, 0, a - math.pi / 2),
			color3(PALETTE[k % #PALETTE + 1].id), Enum.Material.Fabric,
			{ name = "SpringSwatchArch", wedge = true, query = false })
	end
	for _, sx in ipairs({ -7, 11 }) do
		P(f, Vector3.new(0.5, 3.2, 0.5), CFrame.new(sx, 1.6, 66),
			C.woodDark, Enum.Material.Wood,
			{ name = "SpringArchPost", shape = Enum.PartType.Cylinder, query = false })
	end
	-- tulip planters (pot, soil, stems, cups, leaves)
	local tulipCols = { Color3.fromRGB(214, 110, 120), Color3.fromRGB(232, 196, 104),
		Color3.fromRGB(240, 226, 208), Color3.fromRGB(196, 140, 180) }
	for _, base in ipairs({ { -8, 70 }, { 14, 72 }, { 38, 54 }, { 8, 36 }, { -44, -34 }, { 62, -30 } }) do
		P(f, Vector3.new(3.2, 1.0, 3.2), CFrame.new(base[1], 0.5, base[2]),
			Color3.fromRGB(150, 92, 66), Enum.Material.Brick,
			{ name = "SpringPlanter", shape = Enum.PartType.Cylinder, query = false, shadow = true })
		P(f, Vector3.new(2.9, 0.3, 2.9), CFrame.new(base[1], 1.05, base[2]) * CFrame.Angles(math.rad(90), 0, 0),
			Color3.fromRGB(74, 56, 40), Enum.Material.Ground,
			{ name = "SpringSoil", shape = Enum.PartType.Cylinder, query = false })
		for k = 0, 4 do
			local a = k * 1.256 + base[1]
			local tx, tz = base[1] + math.cos(a) * 0.85, base[2] + math.sin(a) * 0.85
			P(f, Vector3.new(0.14, 1.5, 0.14), CFrame.new(tx, 1.85, tz),
				leafC, Enum.Material.Grass,
				{ name = "TulipStem", shape = Enum.PartType.Cylinder, query = false })
			P(f, Vector3.new(0.62, 0.8, 0.62), CFrame.new(tx, 2.85, tz),
				tulipCols[(k + math.abs(base[1])) % #tulipCols + 1], Enum.Material.Fabric,
				{ name = "TulipCup", shape = Enum.PartType.Ball, query = false })
			P(f, Vector3.new(0.16, 0.9, 0.4),
				CFrame.new(tx + 0.3, 1.7, tz) * CFrame.Angles(0, a, math.rad(38)),
				leafC, Enum.Material.Grass, { name = "TulipLeaf", wedge = true, query = false })
		end
	end
	-- seedling pots + watering cans by the plaza
	for k = 0, 5 do
		local px, pz = 12 + k * 4.4, 60 + (k % 2) * 3
		P(f, Vector3.new(1.5, 1.1, 1.5), CFrame.new(px, 0.55, pz),
			Color3.fromRGB(170, 120, 84), Enum.Material.Brick,
			{ name = "SpringSeedPot", shape = Enum.PartType.Cylinder, query = false })
		for j = 0, 2 do
			P(f, Vector3.new(0.34, 0.8, 0.12),
				CFrame.new(px + (j - 1) * 0.35, 1.5, pz) * CFrame.Angles(0, j * 2.1, math.rad((j - 1) * 24)),
				leafC, Enum.Material.Grass, { name = "SpringSeedling", wedge = true, query = false })
		end
	end
	for _, wc in ipairs({ { 40, 62 }, { -16, 44 } }) do
		P(f, Vector3.new(2.0, 1.7, 2.0), CFrame.new(wc[1], 0.95, wc[2]),
			color3("teal"), Enum.Material.Metal,
			{ name = "SpringWateringCan", shape = Enum.PartType.Cylinder, query = false, shadow = true })
		P(f, Vector3.new(0.34, 2.4, 0.34),
			CFrame.new(wc[1] + 1.5, 1.3, wc[2]) * CFrame.Angles(0, 0, math.rad(-52)),
			color3("teal"), Enum.Material.Metal,
			{ name = "SpringCanSpout", shape = Enum.PartType.Cylinder, query = false })
		P(f, Vector3.new(0.3, 0.3, 0.3), CFrame.new(wc[1] + 2.45, 2.05, wc[2]),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "SpringCanRose", shape = Enum.PartType.Ball, query = false })
	end
	-- butterflies on garden posts (body + 4 wing wedges)
	for _, bf in ipairs({ { -4, 58, 1 }, { 30, 48, 3 }, { 18, 28, 5 }, { -34, -28, 7 } }) do
		P(f, Vector3.new(0.22, 5.2, 0.22), CFrame.new(bf[1], 2.6, bf[2]),
			C.woodDark, Enum.Material.Wood,
			{ name = "SpringButterflyPost", shape = Enum.PartType.Cylinder, query = false })
		P(f, Vector3.new(0.34, 1.5, 0.34), CFrame.new(bf[1], 5.6, bf[2]) * CFrame.Angles(math.rad(72), 0, 0),
			C.black, Enum.Material.SmoothPlastic,
			{ name = "SpringButterflyBody", shape = Enum.PartType.Cylinder, query = false })
		for _, sx in ipairs({ -1, 1 }) do
			for _, wz in ipairs({ -0.45, 0.5 }) do
				P(f, Vector3.new(1.5, 0.1, 1.1),
					CFrame.new(bf[1] + sx * 0.95, 5.85, bf[2] + wz) * CFrame.Angles(0, 0, math.rad(sx * 26)),
					color3(PALETTE[(bf[3] + (sx > 0 and 2 or 0)) % #PALETTE + 1].id),
					Enum.Material.Fabric,
					{ name = "SpringButterflyWing", wedge = true, query = false })
			end
		end
	end
	-- blossom drifts (flat, walk-over)
	for i = -3, 3 do
		P(f, Vector3.new(6.5, 0.5, 3.6), CFrame.new(i * 11 + 4, 0.32, 76 + (i % 2) * 4),
			Color3.fromRGB(240, 206, 216), Enum.Material.Grass,
			{ name = "BlossomDrift", shape = Enum.PartType.Ball, query = false })
	end
	sign(f, 9, 8.2, 52, 17, 2.6, 180, "SPRING PALETTE", "fresh colors - same honest work",
		Color3.fromRGB(52, 96, 78), C.white)
	for _, d in ipairs(f:GetDescendants()) do if d:IsA("BasePart") then d.CanQuery = false end end
	sd.count = partCount - before
	CONFIG.applyLighting()
end
function CONFIG.applySeasonal2()
	if CONFIG.season2Enabled() then CONFIG.seasonal2Build() else CONFIG.seasonal2Clear() end
end
function CONFIG.pollEnv(seconds)
	CONFIG.applySeasonal2()
	if CONFIG.dayNightEnabled()
		and type(Workspace:GetAttribute("DayNightClock")) ~= "number" then
		CONFIG.envClock = (CONFIG.envClock
			+ seconds * 24 / math.max(60, CONFIG.DayNight.CycleSeconds)) % 24
	end
	CONFIG.applyLighting()
end
for _, attr in ipairs({ "Seasonal2Enabled", "DayNightEnabled", "WeatherEnabled", "DayNightClock" }) do
	pcall(function()
		Workspace:GetAttributeChangedSignal(attr):Connect(function()
			CONFIG.pollEnv(0)
			if sendStateRef then
				for pl in pairs(playerData) do sendStateRef(pl) end
			end
		end)
	end)
end

---------------------------------------------------------------- TROPHY HALL (round 8)
-- Open-front pavilion east of the rank plaza: patterned marble
-- floor, columns, brick back wall, wedge roof, two shelf rows of
-- achievement trophies with plaques + earned lamps (display only,
-- lit per viewer by the hold-E prompt), rope barrier, benches,
-- planters, hanging lanterns, work lights for night reading.
function CONFIG.buildTrophyHall(parent, cx, cz)
	local hall = model(parent, "TrophyHall")
	-- patterned floor: alternating marble/slate tiles + border
	for ix = 0, 7 do
		for iz = 0, 4 do
			box(hall, cx - 21 + ix * 6, 0.32, cz - 12 + iz * 6, 5.9, 0.64, 5.9,
				(ix + iz) % 2 == 0 and Color3.fromRGB(226, 220, 206) or Color3.fromRGB(92, 104, 118),
				(ix + iz) % 2 == 0 and Enum.Material.Marble or Enum.Material.Slate, 0,
				{ name = "TrophyFloorTile", collide = true })
		end
	end
	box(hall, cx, 0.2, cz + 17.5, 30, 0.4, 5, C.concrete, Enum.Material.Concrete, 0,
		{ name = "TrophyStep", collide = true })
	box(hall, cx, 0.55, cz + 14.6, 30, 0.7, 2.4, C.concrete, Enum.Material.Concrete, 0,
		{ name = "TrophyStep2", collide = true })
	-- rug runner down the middle
	box(hall, cx, 0.68, cz + 2, 6.5, 0.08, 26, Color3.fromRGB(120, 44, 52),
		Enum.Material.Fabric, 0, { name = "TrophyRug", query = false })
	box(hall, cx, 0.7, cz + 2, 5.4, 0.06, 24.6, Color3.fromRGB(146, 62, 66),
		Enum.Material.Fabric, 0, { name = "TrophyRugInner", query = false })
	-- back + side walls (brick, wainscot, cornice)
	box(hall, cx, 7.5, cz - 15, 48, 15, 1.2, Color3.fromRGB(150, 92, 70),
		Enum.Material.Brick, 0, { name = "TrophyBackWall", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front" })
	box(hall, cx, 2.2, cz - 14.3, 48, 4.4, 0.35, C.woodDark, Enum.Material.WoodPlanks, 0,
		{ name = "TrophyWainscot", query = false })
	box(hall, cx, 14.6, cz - 14.3, 48, 0.9, 0.5, C.trim, Enum.Material.Marble, 0,
		{ name = "TrophyCornice", query = false })
	for _, sx in ipairs({ -1, 1 }) do
		box(hall, cx + sx * 24, 7.5, cz - 4, 1.2, 15, 23, Color3.fromRGB(150, 92, 70),
			Enum.Material.Brick, 0, { name = "TrophySideWall", collide = true, shadow = true, tex = "brick", texFaces = "Left,Right" })
		-- arched window glow panels on side walls (glass + mullions)
		for k = 0, 1 do
			local wz = cz - 10 + k * 11
			box(hall, cx + sx * 23.3, 9.5, wz, 0.25, 7.5, 4.6, Color3.fromRGB(196, 222, 238),
				Enum.Material.Glass, 0, { name = "TrophyWindow", transp = 0.3, query = false })
			box(hall, cx + sx * 23.2, 9.5, wz, 0.3, 7.5, 0.35, C.woodDark, Enum.Material.Wood, 0,
				{ name = "TrophyMullion", query = false })
			box(hall, cx + sx * 23.2, 9.5, wz, 0.3, 0.35, 4.6, C.woodDark, Enum.Material.Wood, 0,
				{ name = "TrophyMullion", query = false })
		end
	end
	-- front columns + capitals + entablature
	for i = 0, 4 do
		local px = cx - 21 + i * 10.5
		P(hall, Vector3.new(11.5, 1.7, 1.7), CFrame.new(px, 6.4, cz + 13.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.trim, Enum.Material.Marble,
			{ name = "TrophyColumn", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(hall, px, 12.5, cz + 13.5, 2.6, 0.8, 2.6, C.trim, Enum.Material.Marble, 0,
			{ name = "TrophyCapital", query = false })
		box(hall, px, 0.95, cz + 13.5, 2.8, 0.7, 2.8, C.concrete, Enum.Material.Concrete, 0,
			{ name = "TrophyColumnBase", collide = true })
	end
	box(hall, cx, 13.6, cz + 13.5, 50, 1.5, 2.2, C.trim, Enum.Material.Marble, 0,
		{ name = "TrophyEntablature", shadow = true })
	sign(hall, cx, 13.6, cz + 14.9, 30, 2.2, 180, "TROPHY HALL",
		"hold E inside - your earned lamps light up", Color3.fromRGB(52, 44, 38), C.white)
	-- wedge roof + ridge + finials + ceiling beams
	for _, sx in ipairs({ -1, 1 }) do
		P(hall, Vector3.new(27, 0.7, 34),
			CFrame.new(cx + sx * 12.2, 17.6, cz - 1) * CFrame.Angles(0, 0, math.rad(sx * -17)),
			Color3.fromRGB(74, 82, 96), Enum.Material.Slate,
			{ name = "TrophyRoof", collide = true, shadow = true })
	end
	P(hall, Vector3.new(34, 0.9, 0.9), CFrame.new(cx, 20.6, cz - 1) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
		{ name = "TrophyRidge", shape = Enum.PartType.Cylinder, query = false })
	for _, fz in ipairs({ cz - 17, cz + 15 }) do
		P(hall, Vector3.new(1.3, 1.3, 1.3), CFrame.new(cx, 21.3, fz),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "TrophyFinial", shape = Enum.PartType.Ball, query = false, refl = 0.4 })
	end
	for i = 0, 4 do
		box(hall, cx - 20 + i * 10, 14.9, cz, 0.7, 0.9, 28, C.woodDark, Enum.Material.Wood, 0,
			{ name = "TrophyBeam", query = false })
	end
	-- hanging lanterns (emissive glass, no extra point lights)
	for i = 0, 2 do
		local lx = cx - 14 + i * 14
		P(hall, Vector3.new(0.12, 2.4, 0.12), CFrame.new(lx, 13.6, cz + 2),
			C.black, Enum.Material.Metal, { name = "TrophyLanternCord", shape = Enum.PartType.Cylinder, query = false })
		P(hall, Vector3.new(1.5, 1.8, 1.5), CFrame.new(lx, 11.6, cz + 2),
			Color3.fromRGB(255, 238, 200), Enum.Material.Glass,
			{ name = "TrophyLantern", shape = Enum.PartType.Ball, query = false, transp = 0.15 })
		P(hall, Vector3.new(0.8, 0.3, 0.8), CFrame.new(lx, 12.65, cz + 2),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "TrophyLanternCap", shape = Enum.PartType.Cylinder, query = false })
	end
	-- trophy shelves: 2 rows x 6, plinth + cup variant + plaque + lamp
	local defs = CONFIG.achievementsFor({ jobsDone = 0, bestPct = 0, totalEarned = 0,
		rankPoints = 0, fundLevel = 0, level = 1, goalsDone = {}, tiers = {},
		weeklyProgress = 0 }).list
	for row = 0, 1 do
		local sy = 3.4 + row * 4.6
		box(hall, cx, sy - 0.35, cz - 12.6, 44, 0.5, 2.6, C.woodDark, Enum.Material.WoodPlanks, 0,
			{ name = "TrophyShelf", collide = true, shadow = true })
		for bx = -20, 20, 10 do
			P(hall, Vector3.new(0.5, 1.6, 0.5), CFrame.new(cx + bx, sy - 1.3, cz - 12.6) * CFrame.Angles(math.rad(28), 0, 0),
				C.woodDark, Enum.Material.Wood,
				{ name = "TrophyBracket", shape = Enum.PartType.Cylinder, query = false })
		end
		for i = 1, 6 do
			local a = defs[row * 6 + i]
			local tx = cx - 18.75 + (i - 1) * 7.5
			P(hall, Vector3.new(1.5, 2.3, 2.3), CFrame.new(tx, sy + 0.65, cz - 12.6) * CFrame.Angles(0, 0, math.rad(90)),
				C.trim, Enum.Material.Marble,
				{ name = "TrophyPlinth", shape = Enum.PartType.Cylinder, collide = true })
			local metal = row == 1 and Color3.fromRGB(240, 204, 96) or Color3.fromRGB(198, 204, 212)
			if i % 3 == 0 then
				P(hall, Vector3.new(1.7, 1.7, 1.7), CFrame.new(tx, sy + 2.2, cz - 12.6),
					metal, Enum.Material.Metal,
					{ name = "TrophyOrb", shape = Enum.PartType.Ball, query = false, refl = 0.45 })
			elseif i % 3 == 1 then
				P(hall, Vector3.new(1.8, 2.0, 1.8), CFrame.new(tx, sy + 2.3, cz - 12.6),
					metal, Enum.Material.Metal,
					{ name = "TrophyCup", mesh = "cone", query = false, refl = 0.45 })
			else
				P(hall, Vector3.new(0.7, 2.4, 0.7), CFrame.new(tx, sy + 2.4, cz - 12.6) * CFrame.Angles(0, math.rad(45), 0),
					metal, Enum.Material.Metal,
					{ name = "TrophySpire", wedge = true, query = false, refl = 0.45 })
			end
			P(hall, Vector3.new(0.45, 0.9, 0.45), CFrame.new(tx, sy + 1.55, cz - 12.6),
				C.woodDark, Enum.Material.Wood,
				{ name = "TrophyStem", shape = Enum.PartType.Cylinder, query = false })
			sign(hall, tx, sy + 0.55, cz - 10.9, 6.4, 1.35, 180,
				a.icon .. " " .. a.name, a.desc, Color3.fromRGB(30, 40, 56), C.white)
			local lamp = P(hall, Vector3.new(0.62, 0.62, 0.62), CFrame.new(tx + 2.6, sy + 1.5, cz - 11.4),
				Color3.fromRGB(96, 104, 114), Enum.Material.SmoothPlastic,
				{ name = "TrophyLamp", shape = Enum.PartType.Ball, query = false })
			CONFIG.trophyLamps[a.id] = lamp
		end
	end
	-- rope barrier + benches + planters + collection poster boards
	for i = 0, 4 do
		local px = cx - 20 + i * 10
		P(hall, Vector3.new(0.42, 3.4, 0.42), CFrame.new(px, 2.3, cz - 6.5),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "TrophyRopePost", shape = Enum.PartType.Cylinder, collide = true })
		P(hall, Vector3.new(0.8, 0.8, 0.8), CFrame.new(px, 4.25, cz - 6.5),
			Color3.fromRGB(240, 204, 96), Enum.Material.Metal,
			{ name = "TrophyRopeBall", shape = Enum.PartType.Ball, query = false, refl = 0.4 })
		if i < 4 then
			for seg = 0, 2 do
				local t0 = seg / 3
				P(hall, Vector3.new(3.5, 0.3, 0.3),
					CFrame.new(px + 1.7 + seg * 3.3, 3.95 - math.sin((t0 + 0.16) * math.pi) * 0.55, cz - 6.5),
					Color3.fromRGB(120, 44, 52), Enum.Material.Fabric,
					{ name = "TrophyRope", shape = Enum.PartType.Cylinder, query = false })
			end
		end
	end
	for _, bx in ipairs({ cx - 15, cx + 15 }) do
		box(hall, bx, 1.55, cz + 6, 9, 0.45, 2.4, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "TrophyBench", collide = true, shadow = true })
		box(hall, bx, 2.9, cz + 7.3, 9, 1.7, 0.4, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "TrophyBenchBack", query = false })
		for _, lx in ipairs({ -3.6, 3.6 }) do
			box(hall, bx + lx, 0.85, cz + 6, 0.6, 1.4, 2.0, C.black, Enum.Material.Metal, 0,
				{ name = "TrophyBenchLeg", collide = true })
		end
	end
	for _, pp in ipairs({ { cx - 21, cz + 17 }, { cx + 21, cz + 17 } }) do
		P(hall, Vector3.new(3.4, 1.6, 3.4), CFrame.new(pp[1], 0.8, pp[2]),
			Color3.fromRGB(150, 96, 72), Enum.Material.Brick,
			{ name = "TrophyPlanter", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		makeBush(hall, pp[1], pp[2], 0.9, false)
	end
	-- CrewA declutter: COLLECTIONS poster board removed (the
	-- TROPHIES panel owns collections). West wall now carries a
	-- modeled graduated brush + roller display on a marble plinth.
	box(hall, cx - 23.2, 1.1, cz + 8, 2.6, 2.2, 13, C.trim,
		Enum.Material.Marble, 0, { name = "CollectionPlinth", collide = true, shadow = true, tex = "marble" })
	for i = 1, 5 do
		local bz = cz + 3.2 + (i - 1) * 2.4
		local tipC = color3(PALETTE[(i * 2 + 1) % #PALETTE + 1].id)
		P(hall, Vector3.new(0.34, 2.6 + i * 0.35, 0.34),
			CFrame.new(cx - 23.2, 3.4 + i * 0.17, bz), C.woodDark, Enum.Material.Wood,
			{ name = "CollectionBrushHandle", shape = Enum.PartType.Cylinder, query = false })
		box(hall, cx - 23.2, 4.95 + i * 0.35, bz, 0.95, 1.15, 0.55,
			tipC, Enum.Material.Fabric, 0,
			{ name = "CollectionBrushTip", query = false, refl = 0.15 })
		P(hall, Vector3.new(0.42, 1.25, 1.25),
			CFrame.new(cx - 23.2, 2.55, bz) * CFrame.Angles(0, 0, math.rad(90)),
			tipC, Enum.Material.Fabric,
			{ name = "CollectionRoller", shape = Enum.PartType.Cylinder, query = false })
	end
	-- CrewA detail: color-mixing station mirroring the west-wall
	-- collection plinth (east wall, lane clear). Open cans with wet
	-- colored tops + drips, named stir sticks (MixerStick*, anim-
	-- ready), tint bottles, swatch fan. Decor query=false.
	do
		local mx = cx + 23.2
		box(hall, mx, 1.1, cz + 8, 2.6, 2.2, 13, C.trim,
			Enum.Material.Marble, 0, { name = "MixPlinth", collide = true, shadow = true, tex = "marble" })
		for i = 1, 3 do
			local bz = cz + 3.6 + (i - 1) * 3.6
			local wetC = color3(PALETTE[(i * 3 + 2) % #PALETTE + 1].id)
			P(hall, Vector3.new(2.3, 2.5, 2.5),
				CFrame.new(mx, 3.45, bz) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(196, 200, 206), Enum.Material.Metal,
				{ name = "MixCan" .. i, shape = Enum.PartType.Cylinder, query = false, tex = "metal" })
			P(hall, Vector3.new(0.22, 2.15, 2.15),
				CFrame.new(mx, 4.72, bz) * CFrame.Angles(0, 0, math.rad(90)),
				wetC, Enum.Material.SmoothPlastic,
				{ name = "MixCanWetTop" .. i, shape = Enum.PartType.Cylinder, query = false, refl = 0.35 })
			box(hall, mx - 1.18, 3.9, bz + 0.5, 0.14, 1.5, 0.5, wetC,
				Enum.Material.SmoothPlastic, 0, { name = "MixCanDrip" .. i, query = false, refl = 0.3 })
			P(hall, Vector3.new(3.4, 0.24, 0.5),
				CFrame.new(mx - 0.5, 5.6, bz) * CFrame.Angles(0, 0, math.rad(52)),
				C.woodDark, Enum.Material.Wood,
				{ name = "MixerStick" .. i, shape = Enum.PartType.Cylinder, query = false })
			box(hall, mx - 1.45, 4.35, bz, 0.5, 0.9, 0.55, wetC,
				Enum.Material.Fabric, 0, { name = "MixerStickTip" .. i, query = false })
		end
		for i = 1, 5 do -- tint bottles along the plinth back edge
			local bz = cz + 2.6 + (i - 1) * 2.7
			local tintC = color3(PALETTE[(i * 2) % #PALETTE + 1].id)
			P(hall, Vector3.new(1.5, 0.85, 0.85),
				CFrame.new(mx + 0.75, 2.95, bz) * CFrame.Angles(0, 0, math.rad(90)),
				tintC, Enum.Material.Glass,
				{ name = "TintBottle" .. i, shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
			P(hall, Vector3.new(0.55, 0.45, 0.45),
				CFrame.new(mx + 0.75, 3.95, bz) * CFrame.Angles(0, 0, math.rad(90)),
				C.black, Enum.Material.SmoothPlastic,
				{ name = "TintCap" .. i, shape = Enum.PartType.Cylinder, query = false })
		end
		for i = 1, 5 do -- swatch fan leaning at the plinth end
			local fanC = color3(PALETTE[(i + 4) % #PALETTE + 1].id)
			box(hall, mx - 0.4, 2.9, cz + 13.6, 0.16, 2.6, 1.1, fanC,
				Enum.Material.SmoothPlastic, -24 + i * 12,
				{ name = "MixSwatch" .. i, query = false })
		end
	end
	CONFIG.buildWorkLight(hall, cx - 17, cz + 10, 180)
	CONFIG.buildWorkLight(hall, cx + 17, cz + 10, 180)

	-- ROUND 8 detail wave 2 (aerial critique: hall isolated on lawn,
	-- roof slabs flat): paved entry path + lamps + flower beds,
	-- shingle stripes on both roof slopes, pediment medallion,
	-- pennant string between front columns.
	for i = 0, 5 do
		box(hall, cx, 0.18, cz + 22 + i * 4.4, 9, 0.36, 4.2,
			i % 2 == 0 and C.concrete or Color3.fromRGB(196, 188, 172),
			Enum.Material.Concrete, 0, { name = "TrophyPathSlab", collide = true })
		box(hall, cx, 0.38, cz + 22 + i * 4.4, 9.4, 0.06, 0.35, C.concreteDark,
			Enum.Material.Concrete, 0, { name = "TrophyPathJoint", query = false })
	end
	for _, lp in ipairs({ { cx - 7, cz + 24 }, { cx + 7, cz + 24 },
		{ cx - 7, cz + 38 }, { cx + 7, cz + 38 } }) do
		P(hall, Vector3.new(0.34, 6.8, 0.34), CFrame.new(lp[1], 3.4, lp[2]),
			Color3.fromRGB(38, 42, 50), Enum.Material.Metal,
			{ name = "TrophyPathLampPost", shape = Enum.PartType.Cylinder, collide = true })
		P(hall, Vector3.new(1.05, 1.25, 1.05), CFrame.new(lp[1], 7.3, lp[2]),
			Color3.fromRGB(255, 238, 200), Enum.Material.Glass,
			{ name = "TrophyPathLamp", shape = Enum.PartType.Ball, query = false, transp = 0.12 })
		P(hall, Vector3.new(1.5, 0.5, 1.5), CFrame.new(lp[1], 8.15, lp[2]),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "TrophyPathLampCap", mesh = "cone", query = false })
		box(hall, lp[1] * 1.0, 0.5, lp[2] + (lp[2] < cz + 30 and 4.5 or -4.5), 5.5, 1.0, 3.2,
			Color3.fromRGB(150, 96, 72), Enum.Material.Brick, 0,
			{ name = "TrophyFlowerBed", collide = true, shadow = true })
		for k = 0, 3 do
			P(hall, Vector3.new(0.55, 0.55, 0.55),
				CFrame.new(lp[1] - 1.8 + k * 1.2, 1.35, lp[2] + (lp[2] < cz + 30 and 4.5 or -4.5) + (k % 2) * 0.9 - 0.45),
				({ Color3.fromRGB(214, 110, 120), Color3.fromRGB(232, 196, 104),
					Color3.fromRGB(240, 226, 208), Color3.fromRGB(196, 140, 180) })[k + 1],
				Enum.Material.Grass,
				{ name = "TrophyBedBloom", shape = Enum.PartType.Ball, query = false })
		end
	end
	for _, sx in ipairs({ -1, 1 }) do
		for row = 0, 4 do
			local t = row / 4
			P(hall, Vector3.new(1.1, 0.22, 34.4),
				CFrame.new(cx + sx * (2.5 + t * 20), 20.15 - t * 5.9, cz - 1)
					* CFrame.Angles(0, 0, math.rad(sx * -17)),
				row % 2 == 0 and Color3.fromRGB(88, 98, 114) or Color3.fromRGB(64, 72, 86),
				Enum.Material.Slate, { name = "TrophyShingleStripe", query = false })
		end
	end
	-- pediment medallion + trim on the front entablature
	P(hall, Vector3.new(0.5, 4.6, 4.6), CFrame.new(cx, 16.2, cz + 13.5) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
		{ name = "TrophyMedallion", shape = Enum.PartType.Cylinder, query = false, refl = 0.4 })
	P(hall, Vector3.new(0.55, 3.4, 3.4), CFrame.new(cx, 16.2, cz + 13.5) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(120, 44, 52), Enum.Material.Fabric,
		{ name = "TrophyMedallionInner", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 9 do
		local px = cx - 19 + i * 4.2
		P(hall, Vector3.new(1.5, 2.0, 0.14),
			CFrame.new(px, 11.7 - math.sin(i / 9 * math.pi) * 0.8, cz + 13.5)
				* CFrame.Angles(math.pi, 0, math.rad(i % 2 == 0 and 7 or -7)),
			i % 2 == 0 and Color3.fromRGB(212, 172, 84) or Color3.fromRGB(64, 140, 150),
			Enum.Material.Fabric, { name = "TrophyPennant", wedge = true, query = false })
	end
	addPrompt(promptAnchor(hall, cx, 3.2, cz + 2, "TrophyHallPrompt"),
		"View my trophies", "Trophy Hall", function(player)
			local earned = CONFIG.trophyDisplay(player)
			if toast then
				toast(player, string.format(
					"Trophy Hall: %d achievements earned -- gold lamps are yours. Full list in the TROPHIES panel.", earned))
			end
			R.OpenPanel:FireClient(player, "trophies")
		end, 0.4)
	return hall
end

local function loadMax(d) return LOAD_MAX[d.tiers.load] end
local function reachOf(d) return POLE_REACH[d.tiers.pole] + (d.tiers.scaffold > 0 and 3 or 0) end
local function toolWidth(d)
	if d.tool == "brush" then return BRUSH_WIDTH[d.tiers.brush] end
	return ROLLER_WIDTH[d.tiers.roller]
end

local function jobPct(inst)
	if not inst or inst.totalNodes == 0 then return 0 end
	return inst.correctNodes / inst.totalNodes * 100
end
local function zonePct(inst, zone)
	local z = inst and inst.zones[zone]
	if not z or z.total == 0 then return 100 end
	return z.correct / z.total * 100
end

local function nextPrices(d)
	local t = d.tiers
	return {
		roller = ROLLER_PRICE[t.roller + 1], load = LOAD_PRICE[t.load + 1],
		brush = BRUSH_PRICE[t.brush + 1], pole = POLE_PRICE[t.pole + 1],
		scaffold = t.scaffold == 0 and ONE_TIME_PRICE.scaffold or nil,
		fund = fundPrice(d.fundLevel or 0), -- WAVE3 repeatable sink
	}
end

-- Daily crew contract (round 2): rotating goal teaching a different
-- system each day -- quick finish / tape bonus / 95%+ finish.
local function contractFor(d)
	local day = math.floor(os.time() / 86400)
	local kind = day % 3
	local defs = {
		[0] = { text = "Crew contract: finish any QUICK job", reward = 400 },
		[1] = { text = "Crew contract: earn the tape bonus on a job", reward = 400 },
		[2] = { text = "Crew contract: finish a job at 95%+", reward = 600 },
	}
	local c = defs[kind]
	local reward = c.reward
	if seasonalEnabled() then
		reward = math.min(750, math.floor(reward * CONFIG.Seasonal.ContractRewardMult))
	end
	return { text = c.text, reward = reward, kind = kind,
		done = d.contractDay == day and d.contractDone }
end

-- ROUND 6 weekly contract (personal, once/week, economy-capped):
-- rewards 1500-2000 = under a third of a typical navy job; daily
-- stays 400-600 (750 seasonal cap). Progress only on FINISH, so
-- leave/resume/spam can never farm it; co-op members each progress
-- their own contract on the shared finish (same as daily).
local function weeklyFor(d)
	local week = math.floor(os.time() / 604800)
	local kind = week % 3
	local defs = {
		[0] = { text = "Weekly contract: finish 3 jobs", need = 3, reward = 1500 },
		[1] = { text = "Weekly contract: earn the tape bonus twice", need = 2, reward = 1800 },
		[2] = { text = "Weekly contract: finish 2 jobs at 95%+", need = 2, reward = 2000 },
	}
	local c = defs[kind]
	local fresh = d.weeklyWeek == week
	return { text = c.text, need = c.need, reward = c.reward, kind = kind,
		week = week, progress = fresh and math.min(d.weeklyProgress or 0, c.need) or 0,
		done = fresh and d.weeklyDone == true }
end
-- Returns weekly pay (0 unless this finish completes it).
local function weeklyOnFinish(d, inst, pct)
	local w = weeklyFor(d)
	if d.weeklyWeek ~= w.week then
		d.weeklyWeek, d.weeklyProgress, d.weeklyDone = w.week, 0, false
	end
	if d.weeklyDone then return 0 end
	local inc = 0
	if w.kind == 0 then inc = 1
	elseif w.kind == 1 and inst.tapeBonus then inc = 1
	elseif w.kind == 2 and pct >= 95 then inc = 1 end
	d.weeklyProgress = math.min(w.need, (d.weeklyProgress or 0) + inc)
	if d.weeklyProgress >= w.need then
		d.weeklyDone = true
		return w.reward
	end
	return 0
end

-- ROUND 6 prestige (NON-destructive): Crew Chief is not the end.
-- Prestige tiers derive from lifetime rank points; no reset, no pay
-- multiplier (economy untouched) -- title + next target in HUD.
-- A true rebirth/reset is queued for Bobby, never defaulted on.
local PRESTIGE = {
	{ pts = 40, name = "Prestige I - Crew Chief" },
	{ pts = 80, name = "Prestige II - Master Crew" },
	{ pts = 140, name = "Prestige III - TrueCoat Legend" },
	{ pts = 220, name = "Prestige IV - Paint Royalty" },
	{ pts = 340, name = "Prestige V - Living Legend" },
}
local function prestigeFor(d)
	local pts = d.rankPoints or d.jobsDone or 0
	local level, title, nxt = 0, nil, PRESTIGE[1]
	for i, r in ipairs(PRESTIGE) do
		if pts >= r.pts then level, title, nxt = i, r.name, PRESTIGE[i + 1] end
	end
	return { level = level, title = title, rankPoints = pts,
		nextAt = nxt and nxt.pts or nil,
		nextTitle = nxt and nxt.name or nil }
end

-- Round 3 career ranks (mid/late-game goal ladder)
local RANKS = {
	{ jobs = 0, name = "Rookie" }, { jobs = 3, name = "Painter" },
	{ jobs = 8, name = "Pro Painter" }, { jobs = 15, name = "Crew Lead" },
	{ jobs = 25, name = "Master Painter" }, { jobs = 40, name = "Crew Chief" },
}
local function careerFor(d)
	-- WAVE3 rank points (quick=1, big=3), not raw count: 40 quick farms
	-- (~4h) must not outrank 40 whole houses.
	local pts = d.rankPoints or d.jobsDone or 0
	local cur, nxt = RANKS[1], nil
	for i, r in ipairs(RANKS) do
		if pts >= r.jobs then cur, nxt = r, RANKS[i + 1] end
	end
	return { rank = cur.name, nextRank = nxt and nxt.name or nil, rankPoints = pts,
		jobsToNext = nxt and (nxt.jobs - pts) or 0,
		totalEarned = d.totalEarned, bestPct = d.bestPct }
end

-- Round 5 late-game goals (persisted; small rewards, next goal in HUD).
-- Rank ladder + Crew Fund already existed; goals name the next target
-- past Crew Chief so money/progress never dead-ends.
local GOALS = {
	{ id = "job1", label = "Finish your first job", stat = "jobsDone", need = 1, reward = 250 },
	{ id = "job10", label = "Finish 10 jobs", stat = "jobsDone", need = 10, reward = 1200 },
	{ id = "earn25k", label = "Earn $25,000 total", stat = "totalEarned", need = 25000, reward = 2000 },
	{ id = "best98", label = "Finish a job at 98%+", stat = "bestPct", need = 98, reward = 2500 },
	{ id = "rank40", label = "Reach Crew Chief (40 rank pts)", stat = "rankPoints", need = 40, reward = 6000 },
	{ id = "earn150k", label = "Earn $150,000 total", stat = "totalEarned", need = 150000, reward = 10000 },
	{ id = "fund10", label = "Crew Fund level 10", stat = "fundLevel", need = 10, reward = 15000 },
}
local function nextGoal(d)
	for _, g in ipairs(GOALS) do
		if not (d.goalsDone and d.goalsDone[g.id]) then
			return { id = g.id, label = g.label, reward = g.reward,
				progress = math.min(math.floor(d[g.stat] or 0), g.need), need = g.need }
		end
	end
	return nil
end
local function checkGoals(player)
	local d = playerData[player]
	if not d then return end
	d.goalsDone = d.goalsDone or {}
	for _, g in ipairs(GOALS) do
		if not d.goalsDone[g.id] and (d[g.stat] or 0) >= g.need then
			d.goalsDone[g.id] = true
			d.coins += g.reward
			toast(player, string.format("GOAL DONE: %s (+$%d)", g.label, g.reward))
		end
	end
end

local sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = playerData[player]
	if not d then return end
	local jobs = {}
	for _, j in ipairs(JOB_DEFS) do
		if JOB_BY_ID[j.id] then
			local row = { id = j.id, tier = j.tier, name = j.name, pay = j.pay,
				level = j.level, body = j.body, trim = j.trim, desc = j.desc,
				estMinutes = j.estMinutes,
				finishPct = j.finishPct or CONFIG.FinishMinPct }
			if d.savedJob and d.savedJob.jobId == j.id then row.savedPct = d.savedJob.pct end
			table.insert(jobs, row)
		end
	end
	local inst = d.instance
	local state = {
		coins = d.coins, level = d.level, xp = math.floor(d.xp), xpNext = xpForNext(d.level),
		tiers = d.tiers, prices = nextPrices(d), tool = d.tool,
		colorId = d.colorId, loadedColor = d.loadedColor,
		load = math.floor(d.load), loadMax = loadMax(d),
		overloaded = os.clock() < d.overloadedUntil,
		location = inst and "site" or "hub",
		site = inst and { slot = inst.slot, jobId = inst.job.id } or nil,
		hubPos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z },
		shopPos = { x = CONFIG.ShopPos.X, z = CONFIG.ShopPos.Z },
		trayPos = inst and { x = inst.trayPos.X, y = inst.trayPos.Y, z = inst.trayPos.Z } or nil,
		palette = seasonalEnabled() and (function() local t = {} for _, c in ipairs(PALETTE) do table.insert(t, c) end for _, c in ipairs(SEASONAL_COLORS) do table.insert(t, c) end return t end)() or PALETTE, jobs = jobs,
		jobsDone = d.jobsDone, contract = contractFor(d), weekly = weeklyFor(d),
		prestige = prestigeFor(d),
		seasonal = { enabled = seasonalEnabled(), name = CONFIG.Seasonal.Name, decorParts = CONFIG.seasonalDecor.count },
		settings = { volume = d.settings.volume, muted = d.settings.muted,
			particles = d.settings.particles, shake = d.settings.shake,
			hints = d.settings.hints, detail = d.settings.detail or "high",
			textScale = d.settings.textScale or 1,
			reducedMotion = d.settings.reducedMotion == true,
			colorblind = d.settings.colorblind == true, promptKey = d.settings.promptKey or "E" },
		trophies = CONFIG.achievementsFor(d), env = CONFIG.envState(),
		coop = CONFIG.coopStateFor(player, d, inst),
		bigSites = { active = activeBigCount(), cap = bigSiteCap(), queued = #bigQueue },
		fundLevel = d.fundLevel or 0,
		career = careerFor(d), goal = nextGoal(d),
		workers = d.workers or {}, workerDefs = CONFIG.workerDefsPayload(),
		vehicle = VEH.stateFor and VEH.stateFor(player) or nil,
		job = nil,
	}
	if inst then
		state.job = { id = inst.job.id, name = inst.job.name, tier = inst.job.tier,
			pay = inst.job.pay, body = inst.job.body, trim = inst.job.trim,
			finishPct = inst.job.finishPct or CONFIG.FinishMinPct,
			pct = jobPct(inst), bodyPct = zonePct(inst, "body"),
			trimPct = zonePct(inst, "trim"), mess = inst.mess,
			taped = inst.taped, tapeBonus = inst.tapeBonus,
			-- sampled unfinished (not-yet-correct) nodes, world coords:
			-- on-site trail/marker aim at the nearest, never the sign
			remaining = (function() local out = {} local stride = math.max(1, math.floor(#(inst.nodes or {}) / 160)) for i, n in ipairs(inst.nodes or {}) do local s = inst.surfaces[n.s] if i % stride == 0 and s and n.color ~= s.colorId then out[#out + 1] = { x = n.pos.X, y = n.pos.Y, z = n.pos.Z } end end return out end)(),
			pos = { x = inst.signPos.X, z = inst.signPos.Z } }
	end
	R.StateUpdate:FireClient(player, state)
end
	-- STATE-SAFETY v1: pcall the whole state build/send. One bad optional field
	-- (settings/coop/seasonal/workers/vehicle/...) used to error before
	-- FireClient, so the client sat on "Waiting for server" with no
	-- jobs forever. On failure send a minimal jobs/state payload
	-- (unless a full state landed in the last 30s, so a transient
	-- error never clobbers a good HUD); next broadcast self-heals.
	local lastWarnAt, lastOkAt = 0, {}
	return function(player)
		local ok, err = pcall(impl, player)
		if ok then lastOkAt[player] = os.clock(); return end
		if os.clock() - lastWarnAt > 10 then
			lastWarnAt = os.clock()
			warn("[state-safety] Painting sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = (function() local ok, rows = pcall(function() local rows = {} for _, j in ipairs(JOB_DEFS) do rows[#rows+1] = { id = j.id, tier = j.tier, name = j.name, pay = j.pay, level = j.level, body = j.body, trim = j.trim, desc = j.desc, estMinutes = j.estMinutes, finishPct = j.finishPct } end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), shifts = {}, job = nil, location = "hub", jobsDone = 0,
				tiers = {}, prices = {}, owned = {}, upgrades = {}, upgradeDefs = {},
				tools = {}, workers = {}, workerDefs = {}, palette = {},
				settings = {}, sound = {}, soundVol = 0.8, soundMute = false,
				seasonal = { enabled = false, name = "" }, seasonal2 = { enabled = false, name = "" },
				coop = { enabled = false, members = {}, candidates = {}, roster = {}, crew = 0, maxCrew = 0 },
				hubPos = { x = 0, z = 0 }, shopPos = { x = 0, z = 0 },
				bigSites = { active = 0, cap = 0, queued = 0 },
				bigQueue = { pos = 0, waiting = 0, active = 0, cap = 0 },
				bigQueuePos = 0, bigSitesActive = 0, maxConcurrentBigSites = 0,
				queue = {}, capacity = {}, trophies = {}, achievements = {}, env = {}, ambience = {},
				seen = {}, load = 0, loadMax = 1, tank = 0, tankMax = 1, salt = 0, saltMax = 0,
				fresh = false, version = "minimal" })
			end)
		end
	end
end)()

sendStateRef = sendState
local function addXP(player, amount)
	local d = playerData[player]
	if not d or type(amount) ~= "number" or amount ~= amount
		or amount == math.huge or amount < 0 then return end
	d.xp += amount
	local guard = 0 -- WAVE3 corrupt-xp loop guard
	while d.xp >= xpForNext(d.level) and d.level < 99 and guard < 120 do
		guard += 1
		d.xp -= xpForNext(d.level)
		d.level += 1
		toast(player, "Level up! You are now level " .. d.level .. ".")
	end
end

---------------------------------------------------------------- SAVE / LOAD
local store = nil
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)

local function serialize(d)
	return { coins = d.coins, level = d.level, xp = d.xp, tiers = d.tiers,
		jobsDone = d.jobsDone, contractDay = d.contractDay,
		settings = d.settings, totalEarned = d.totalEarned, bestPct = d.bestPct,
		contractDone = d.contractDone, rankPoints = d.rankPoints,
		weeklyWeek = d.weeklyWeek, weeklyProgress = d.weeklyProgress, weeklyDone = d.weeklyDone,
		fundLevel = d.fundLevel, goalsDone = d.goalsDone,
		savedJob = d.savedJob, workers = d.workers or {}, v = CONFIG.SaveSurfaceVersion }
end

local function saveData(player)
	local d = playerData[player]
	if not d or not store then return end
	pcall(function() store:SetAsync("p_" .. player.UserId, serialize(d)) end)
end

local function loadData(player)
	local d = defaultData()
	if store then
		local ok, raw = pcall(function() return store:GetAsync("p_" .. player.UserId) end)
		if ok and type(raw) == "table" then
			-- WAVE3 save fuzz: finite-only + hard caps (NaN/inf/1e308,
			-- wrong types, missing fields). A corrupt tier (99) used to
			-- crash sendState; inf coins granted infinite money.
			local function sane(v, lo, hi, fallback)
				if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
					return fallback
				end
				return math.clamp(v, lo, hi)
			end
			d.coins = math.floor(sane(raw.coins, 0, 10000000, 0))
			d.level = math.floor(sane(raw.level, 1, 99, 1))
			d.xp = sane(raw.xp, 0, 5000, 0)
			d.jobsDone = math.floor(sane(raw.jobsDone, 0, 100000, 0))
			d.rankPoints = math.floor(sane(raw.rankPoints, 0, 300000, d.jobsDone))
			d.fundLevel = math.floor(sane(raw.fundLevel, 0, 999, 0))
			d.goalsDone = {}
			if type(raw.goalsDone) == "table" then
				for _, g in ipairs(GOALS) do
					if raw.goalsDone[g.id] == true then d.goalsDone[g.id] = true end
				end
			end
			d.workers = CONFIG.sanitizeWorkers(raw.workers)
			d.contractDay = math.floor(sane(raw.contractDay, 0, 100000, 0))
			d.contractDone = raw.contractDone == true
			d.weeklyWeek = math.floor(sane(raw.weeklyWeek, 0, 100000, 0))
			d.weeklyProgress = math.floor(sane(raw.weeklyProgress, 0, 3, 0))
			d.weeklyDone = raw.weeklyDone == true
			if type(raw.settings) == "table" then
				local v = tonumber(raw.settings.volume)
				if v and v == v then d.settings.volume = math.clamp(v, 0, 1) end
				d.settings.muted = raw.settings.muted == true
				d.settings.particles = raw.settings.particles ~= false
				d.settings.shake = raw.settings.shake ~= false
				d.settings.hints = raw.settings.hints ~= false
				d.settings.detail = raw.settings.detail == "balanced" and "balanced" or "high"
				local ts = tonumber(raw.settings.textScale)
				d.settings.textScale = (ts and ts == ts) and math.clamp(ts, 0.85, 1.45) or 1
				d.settings.reducedMotion = raw.settings.reducedMotion == true
				d.settings.colorblind = raw.settings.colorblind == true
				d.settings.promptKey = ({ E = true, F = true, Q = true, R = true })[raw.settings.promptKey]
					and raw.settings.promptKey or "E"
			end
			d.totalEarned = math.floor(sane(raw.totalEarned, 0, 100000000, 0))
			d.bestPct = sane(raw.bestPct, 0, 100, 0)
			if type(raw.tiers) == "table" then
				local caps = { roller = #ROLLER_PRICE, load = #LOAD_PRICE,
					brush = #BRUSH_PRICE, pole = #POLE_PRICE, scaffold = 1 }
				for k in pairs(d.tiers) do
					d.tiers[k] = math.floor(sane(raw.tiers[k], 0, caps[k] or 0, 0))
				end
			end
			-- CREW-A first buy: pre-grant saves top up to cheapest gear
			if d.jobsDone == 0 and (d.fundLevel or 0) == 0 then
				local bought = false
				for _, tv in pairs(d.tiers) do if tv > 0 then bought = true end end
				if not bought then d.coins = math.max(d.coins, LOAD_PRICE[1]) end
			end
			if raw.v == CONFIG.SaveSurfaceVersion and type(raw.savedJob) == "table"
				and JOB_BY_ID[raw.savedJob.jobId] then
				-- WAVE3: rebuild, never trust raw (mess="x"/inf crashed or
				-- skewed pay; huge index tables are a memory DoS).
				local sj, clean = raw.savedJob, { jobId = raw.savedJob.jobId,
					correct = {}, wrong = {},
					pct = sane(raw.savedJob.pct, 0, 100, 0),
					mess = math.floor(sane(raw.savedJob.mess, 0, 10000, 0)),
					taped = raw.savedJob.taped == true,
					tapeBonus = raw.savedJob.tapeBonus == true,
					total = math.floor(sane(raw.savedJob.total, 0, 100000, 0)) }
				local seen, scanned = {}, 0
				if type(sj.correct) == "table" then
					for _, i in pairs(sj.correct) do
						scanned += 1
						if scanned > 40000 then break end
						if type(i) == "number" and i == math.floor(i)
							and i >= 1 and i <= 100000 and not seen[i] then
							seen[i] = true table.insert(clean.correct, i)
						end
					end
				end
				scanned = 0
				if type(sj.wrong) == "table" then
					for _, w in pairs(sj.wrong) do
						scanned += 1
						if scanned > 40000 then break end
						if type(w) == "table" and type(w.i) == "number"
							and w.i == math.floor(w.i) and w.i >= 1 and w.i <= 100000
							and PALETTE_BY_ID[w.colorId] and not seen[w.i] then
							seen[w.i] = true
							table.insert(clean.wrong, { i = w.i, colorId = w.colorId })
						end
					end
				end
				d.savedJob = clean
			end
		end
	end
	playerData[player] = d
	return d
end

---------------------------------------------------------------- TOOL VISUAL
local function giveTool(player)
	local d = playerData[player]
	if not d then return end
	local backpack = player:FindFirstChild("Backpack")
	if not backpack then return end
	-- Preserve equipped state: dipping / switching tool used to dump
	-- the tool in the backpack, forcing a re-equip after every dip.
	local char = player.Character
	local wasEquipped = char and char:FindFirstChild("PaintTool") ~= nil
	for _, item in ipairs(backpack:GetChildren()) do
		if item.Name == "PaintTool" then item:Destroy() end
	end
	if char then
		local old = char:FindFirstChild("PaintTool")
		if old then old:Destroy() end
	end
	local tool = Instance.new("Tool")
	tool.Name = "PaintTool"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.45, 0.45, 2.6 + d.tiers.pole * 1.1)
	handle.Color = C.woodDark
	handle.Material = Enum.Material.Wood
	handle.Parent = tool
	local function extra(size, offset, color, material, shape)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = color
		p.Material = material
		if shape then p.Shape = shape end
		p.CanCollide = false
		p.Massless = true
		p.CFrame = handle.CFrame * CFrame.new(offset)
		p.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	if d.tool == "brush" then
		local bw = BRUSH_WIDTH[d.tiers.brush] + 0.5
		extra(Vector3.new(bw, 0.5, 0.9), Vector3.new(0, 0, -1.9), C.metal, Enum.Material.Metal).Name = "BrushFerrule"
		extra(Vector3.new(bw * 0.92, 0.42, 1.1), Vector3.new(0, 0, -2.85), color3(d.loadedColor),
			Enum.Material.Fabric).Name = "BrushBristles"
		for i = -2, 2 do extra(Vector3.new(0.09, 0.46, 0.5), Vector3.new(i * bw * 0.18, 0, -3.55), color3(d.loadedColor), Enum.Material.Fabric) end
	else
		local w = ROLLER_WIDTH[d.tiers.roller]
		extra(Vector3.new(0.18, 0.18, 1.6), Vector3.new(w / 2 + 0.35, 0, -2.0), C.metal, Enum.Material.Metal).Name = "RollerFrameArm"
		extra(Vector3.new(w + 0.9, 0.22, 0.22), Vector3.new(0, 0, -2.8), C.metal, Enum.Material.Metal, Enum.PartType.Cylinder).Name = "RollerAxle"
		for _, sx in ipairs({ -1, 1 }) do extra(Vector3.new(0.24, 1.12, 1.12), Vector3.new(sx * (w / 2 + 0.14), 0, -2.8), C.metal, Enum.Material.Metal, Enum.PartType.Cylinder).Name = "RollerEndCap" end
		extra(Vector3.new(w, 0.95, 0.95), Vector3.new(0, 0, -2.8), color3(d.loadedColor),
			Enum.Material.Fabric, Enum.PartType.Cylinder)
		extra(Vector3.new(w * 0.96, 0.7, 0.7), Vector3.new(0, 0.18, -2.8),
			Color3.new(color3(d.loadedColor).R * 1.12, color3(d.loadedColor).G * 1.12,
				color3(d.loadedColor).B * 1.12), Enum.Material.Fabric, Enum.PartType.Cylinder)
	end
	-- WAVE2 roller/brush cosmetic tiers by career rank: grip rings
	-- climb the handle (1 per rank past Rookie), gold cap at Crew
	-- Chief. Cosmetic only -- no stats, no pay change.
	local rankIdx = 1
	for i, r in ipairs(RANKS) do if (d.rankPoints or 0) >= r.jobs then rankIdx = i end end
	local rankCols = { Color3.fromRGB(150, 156, 164), Color3.fromRGB(196, 138, 82),
		Color3.fromRGB(198, 204, 212), Color3.fromRGB(64, 190, 160),
		Color3.fromRGB(90, 160, 240), Color3.fromRGB(255, 220, 90) }
	for i = 2, rankIdx do
		extra(Vector3.new(0.62, 0.62, 0.34), Vector3.new(0, 0, 0.9 - (i - 2) * 0.5),
			rankCols[i], Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	if rankIdx >= 6 then
		extra(Vector3.new(0.8, 0.8, 0.8), Vector3.new(0, 0, 1.55), rankCols[6],
			Enum.Material.Metal, Enum.PartType.Ball)
	end
	-- tool-fix: grip + named tip origin at roller/brush contact point
	extra(Vector3.new(0.62, 0.62, 1.5), Vector3.new(0, 0, 0.55), Color3.fromRGB(52, 54, 58), Enum.Material.Rubber, Enum.PartType.Cylinder).Name = "Grip"
	local tip = Instance.new("Attachment"); tip.Name = "ToolTip"
	tip.Position = Vector3.new(0, 0, d.tool == "brush" and -3.8 or -2.8); tip.Parent = handle
	tool.Parent = (wasEquipped and char) or backpack
end

---------------------------------------------------------------- INSTANCES
local activeSlots = {}
local function slotCenter(slot)
	local col = (slot - 1) % 8
	local row = math.floor((slot - 1) / 8)
	return 4000 + col * 700, 4000 + row * 700
end
local function allocSlot()
	for slot = 1, 32 do
		if not activeSlots[slot] then activeSlots[slot] = true return slot end
	end
	return nil
end

local buildScaffoldBonus = 0
local function buildNodes(inst)
	inst.nodes = {}
	inst.zones = { body = { total = 0, correct = 0 }, trim = { total = 0, correct = 0 } }
	inst.totalNodes = 0
	inst.correctNodes = 0
	inst.area = 0
	for si, s in ipairs(inst.surfaces) do
		s.cols = math.max(1, math.floor(s.w / NODE_PITCH))
		s.rows = math.max(1, math.floor(s.h / NODE_PITCH))
		s.nodeStart = inst.totalNodes
		inst.area += s.w * s.h
		for r = 0, s.rows - 1 do
			for c = 0, s.cols - 1 do
				local u = -s.w / 2 + (c + 0.5) * (s.w / s.cols)
				local v = -s.h / 2 + (r + 0.5) * (s.h / s.rows)
				local pos
				if s.nz ~= 0 then pos = Vector3.new(s.cx + u, s.cy + v, s.cz)
				else pos = Vector3.new(s.cx, s.cy + v, s.cz + u) end
				table.insert(inst.nodes, { s = si, u = u, v = v, pos = pos,
					cover = 0, pendColor = nil, color = nil })
				inst.totalNodes += 1
				inst.zones[s.zone].total += 1
			end
		end
	end
end

local function sendPaintInit(player, inst)
	local surfs = {}
	for _, s in ipairs(inst.surfaces) do
		table.insert(surfs, { cx = s.cx, cy = s.cy, cz = s.cz, w = s.w, h = s.h,
			nx = s.nx, nz = s.nz, zone = s.zone, colorId = s.colorId, name = s.name })
	end
	for _, s in ipairs(inst.bonusSurfaces or {}) do
		table.insert(surfs, { cx = s.cx, cy = s.cy, cz = s.cz, w = s.w, h = s.h,
			nx = s.nx, nz = s.nz, zone = s.zone, name = s.name, bonus = true })
	end
	if CONFIG.coopEnabled() then
		-- first coop init checkpoints current nodes (resume / flag
		-- switched on mid-job) so nothing painted is lost to a joiner
		if (inst.coopSeq or 0) == 0 and #(inst.coopLog or {}) == 0 then
			CONFIG.coopCheckpoint(inst)
		end
		local snap = inst.coopSnapshot or { seq = 0, painted = {} }
		R.PaintInit:FireClient(player, { jobId = inst.job.id, surfaces = surfs,
			painted = snap.painted,
			coop = { snapshotSeq = snap.seq, seq = inst.coopSeq or 0,
				log = inst.coopLog, compactions = inst.coopCompactions or 0 } })
		return
	end
	local painted = {}
	for i, n in ipairs(inst.nodes) do
		if n.color then table.insert(painted, { i = i, colorId = n.color }) end
	end
	R.PaintInit:FireClient(player, { jobId = inst.job.id, surfaces = surfs, painted = painted })
end

local function snapshotProgress(inst)
	local correct, wrong = {}, {}
	for i, n in ipairs(inst.nodes) do
		if n.color then
			if n.color == inst.surfaces[n.s].colorId then table.insert(correct, i)
			else table.insert(wrong, { i = i, colorId = n.color }) end
		end
	end
	return { jobId = inst.job.id, correct = correct, wrong = wrong,
		pct = jobPct(inst), mess = inst.mess, taped = inst.taped,
		tapeBonus = inst.tapeBonus, total = inst.totalNodes }
end

local function applyProgress(inst, saved)
	if not saved or saved.total ~= inst.totalNodes then return false end
	for _, i in ipairs(type(saved.correct) == "table" and saved.correct or {}) do
		local n = inst.nodes[i]
		if n and not n.color then
			n.color = inst.surfaces[n.s].colorId
			n.cover = 1
			inst.correctNodes += 1
			inst.zones[inst.surfaces[n.s].zone].correct += 1
		end
	end
	for _, w in ipairs(type(saved.wrong) == "table" and saved.wrong or {}) do
		local n = type(w) == "table" and inst.nodes[w.i] or nil
		if n and not n.color then n.color = w.colorId n.cover = 1 end
	end
	inst.mess = (type(saved.mess) == "number" and saved.mess == saved.mess
		and saved.mess ~= math.huge) and math.clamp(math.floor(saved.mess), 0, 10000) or 0
	inst.taped = saved.taped == true
	inst.tapeBonus = saved.tapeBonus == true
	if inst.taped then
		for _, p in ipairs(inst.tapeParts) do p.Transparency = 0.15 end
	end
	return true
end

-- Tear down a whole site instance. Callers clear each member's
-- d.instance first (finish) or pass the solo player (legacy path).
local function teardown(player)
	local d = playerData[player]
	if not d or not d.instance then return end
	local inst = d.instance
	activeSlots[inst.slot] = nil
	CONFIG.pruneWorkLights(inst.folder)
	if inst.folder then inst.folder:Destroy() end
	inst.coopLog, inst.coopPending = {}, {}
	inst.members, inst.memberList = {}, {}
	d.instance = nil
	d.lastAim = nil
	R.PaintClear:FireClient(player)
	notifyBigQueue() -- WAVE4: a BIG spot may have opened
end

local dipHandler -- forward
local spawnHomeowner -- forward (NPC section near boot)
local leaveJobFn -- forward (site sign leave prompt)
local function buildSite(player, job)
	local d = playerData[player]
	-- Build + VERIFY before anyone teleports (fix 2026-12-31: Bobby took
	-- a job and arrived at no house / job "wouldn't load"). A build that
	-- errors, or builds too little, is torn down and retried once in a
	-- fresh slot; only a verified site (surfaces + parts + spawn/tray/
	-- sign all present) ever receives the player. Never silent-empty.
	local slot, ox, oz, folder, ctx
	for attempt = 1, 2 do
		slot = allocSlot()
		if not slot then
			toast(player, "All job sites are busy -- try again in a moment.")
			return nil
		end
		ox, oz = slotCenter(slot)
		folder = Instance.new("Folder")
		folder.Name = "Site_" .. job.id .. "_" .. slot
		folder.Parent = worldRoot
		ctx = { folder = folder, surfaces = {}, tapeParts = {}, bonusSurfaces = {} }
		currentSiteOwner = player
		buildScaffoldBonus = d.tiers.scaffold > 0 and 4 or 0
		local partsBefore = partCount
		setOff(ox, oz)
		local ok, err = pcall(SITE_BUILDERS[job.id], ctx, job, function(p) dipHandler(p) end)
		setOff(0, 0)
		currentSiteOwner = nil
		local builtParts = partCount - partsBefore
		local verified = ok and #ctx.surfaces >= 4 and builtParts >= 100
			and ctx.spawnPos ~= nil and ctx.trayPos ~= nil and ctx.signPos ~= nil
		if verified then
			ctx.builtParts = builtParts
			break
		end
		warn("site build failed", job.id, "attempt", attempt, err,
			"surfaces", #ctx.surfaces, "parts", builtParts)
		folder:Destroy()
		activeSlots[slot] = nil
		folder, ctx = nil, nil
		if attempt == 1 then
			toast(player, "That site hit a snag building -- rebuilding it for you...")
		else
			toast(player, "ERROR: " .. job.name .. " failed to build twice. "
				.. "You are still at the hub -- pick another job or try again.")
			return nil
		end
	end
	local inst = { job = job, slot = slot, folder = folder, surfaces = {},
		tapeParts = ctx.tapeParts or {}, mess = 0, taped = false, tapeBonus = false,
		trayPos = ctx.trayPos, signPos = ctx.signPos,
		spawnPos = ctx.spawnPos, spawnLook = ctx.spawnLook,
		builtParts = ctx.builtParts,
		-- co-op (round 4): owner + members; log only when enabled
		owner = player, members = { [player] = true }, memberList = { player },
		coopSeq = 0, coopLog = {}, coopPending = {},
		coopSnapshot = { seq = 0, painted = {} },
		coopCompactions = 0, coopContrib = {} }
	for _, s in ipairs(ctx.surfaces) do
		table.insert(inst.surfaces, { cx = s.cx + ox, cy = s.cy, cz = s.cz + oz,
			w = s.w, h = s.h, nx = s.nx, nz = s.nz, zone = s.zone,
			colorId = s.colorId, name = s.name })
	end
	inst.bonusSurfaces = {}
	for _, s in ipairs(ctx.bonusSurfaces or {}) do
		table.insert(inst.bonusSurfaces, { cx = s.cx + ox, cy = s.cy, cz = s.cz + oz,
			w = s.w, h = s.h, nx = s.nx, nz = s.nz, zone = "bonus",
			name = s.name, bonus = true })
	end
	buildNodes(inst)
	-- round 8: site work lights flanking arrival (night paint
	-- readability; in the site folder, die on teardown)
	CONFIG.buildWorkLight(folder, inst.spawnPos.X - 9, inst.spawnPos.Z + 5, 180)
	CONFIG.buildWorkLight(folder, inst.spawnPos.X + 9, inst.spawnPos.Z + 5, 180)
	-- tape prompt at the sign
	local anchor = promptAnchor(folder, ctx.signPos.X - ox, 3.2, ctx.signPos.Z - oz, "TapeAnchor")
	-- promptAnchor applies OFF (0 now); move it into the slot explicitly
	anchor.CFrame = CFrame.new(ctx.signPos.X, 3.2, ctx.signPos.Z)
	addPrompt(anchor, "Tape the edges", "Painter's tape", function(p)
		local pd = playerData[p]
		if not pd or pd.instance ~= inst then return end
		if inst.taped then toast(p, "Edges are already taped.") return end
		inst.taped = true
		inst.tapeBonus = jobPct(inst) < 50
		for _, part in ipairs(inst.tapeParts) do part.Transparency = 0.15 end
		toast(p, inst.tapeBonus
			and "Edges taped -- clean lines, +8% pay bonus locked in."
			or "Edges taped. (Tape before half painted for the bonus.)")
		sendState(p)
	end)
	-- hold-E leave prompt at the same sign (teleport prompt standard)
	local leaveAnchor = promptAnchor(folder, ctx.signPos.X - ox, 3.2, ctx.signPos.Z - oz, "LeaveAnchor")
	leaveAnchor.CFrame = CFrame.new(ctx.signPos.X + 7, 3.2, ctx.signPos.Z)
	addPrompt(leaveAnchor, "Return to hub", "Progress saves", function(p)
		if leaveJobFn then leaveJobFn(p) end
	end, 0.5)
	-- arrival pad: a real, visible, collidable landing at the entry so
	-- the first thing under your feet says "the site loaded"
	local pad = model(folder, "ArrivalPad")
	box(pad, ctx.spawnPos.X, 0.16, ctx.spawnPos.Z, 11, 0.32, 11,
		Color3.fromRGB(58, 62, 68), Enum.Material.Concrete, 0,
		{ name = "ArrivalSlab", collide = true, shadow = true })
	box(pad, ctx.spawnPos.X, 0.36, ctx.spawnPos.Z, 9.4, 0.1, 9.4,
		color3(job.body), Enum.Material.Fabric, 0,
		{ name = "ArrivalMat", collide = true, query = false })
	box(pad, ctx.spawnPos.X, 0.44, ctx.spawnPos.Z, 9.4, 0.06, 1.1,
		color3(job.trim), Enum.Material.SmoothPlastic, 0, { query = false })
	box(pad, ctx.spawnPos.X, 0.44, ctx.spawnPos.Z, 1.1, 0.06, 9.4,
		color3(job.trim), Enum.Material.SmoothPlastic, 0, { query = false })
	-- Round 2 arrival dressing: drop cloth, cones, spare cans --
	-- the work zone reads on landing, not just a pad in a lawn.
	box(pad, ctx.spawnPos.X, 0.5, ctx.spawnPos.Z + 8.5, 13, 0.12, 6,
		Color3.fromRGB(226, 220, 204), Enum.Material.Fabric, 4,
		{ name = "DropCloth", collide = true, query = false })
	for i = 0, 5 do
		box(pad, ctx.spawnPos.X - 5 + i * 2.1, 0.58, ctx.spawnPos.Z + 8.5 + (i % 2) * 1.6 - 0.8,
			1.3, 0.06, 1.1, color3(i % 2 == 0 and job.body or job.trim),
			Enum.Material.SmoothPlastic, i * 23, { name = "ClothSplatter", query = false })
	end
	for _, cp in ipairs({ { -7, -7 }, { 7, -7 }, { -7, 7 }, { 7, 7 } }) do
		P(pad, Vector3.new(1.4, 2.1, 1.4),
			CFrame.new(ctx.spawnPos.X + cp[1], 1.05, ctx.spawnPos.Z + cp[2]),
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic,
			{ name = "WorkCone", mesh = "cone", collide = true, shadow = true })
		box(pad, ctx.spawnPos.X + cp[1], 0.12, ctx.spawnPos.Z + cp[2], 1.6, 0.24, 1.6,
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, 0, { query = false })
	end
	paintCan(pad, ctx.spawnPos.X + 6.4, 0.35, ctx.spawnPos.Z + 3.2, job.body, 1.15)
	paintCan(pad, ctx.spawnPos.X + 8.2, 0.35, ctx.spawnPos.Z + 4.6, job.trim, 1.0)
	for _, sx in ipairs({ -1, 1 }) do
		box(pad, ctx.spawnPos.X + sx * 5.2, 2.6, ctx.spawnPos.Z - 5.2, 0.45, 5.2, 0.45,
			C.woodDark, Enum.Material.Wood, 0, { name = "ArrivalPost", collide = true, shadow = true })
		P(pad, Vector3.new(0.85, 0.85, 0.85),
			CFrame.new(ctx.spawnPos.X + sx * 5.2, 5.5, ctx.spawnPos.Z - 5.2),
			Color3.fromRGB(246, 236, 205), Enum.Material.Glass,
			{ name = "ArrivalLamp", shape = Enum.PartType.Ball, transp = 0.15, query = false })
	end
	-- WAVE2 arrival second layer (every site, quick jobs included):
	-- toolbox, cooler, radio, step stool at the pad edge -- the crew
	-- break corner, not just cones on a slab.
	box(pad, ctx.spawnPos.X - 8.6, 1.1, ctx.spawnPos.Z + 2.5, 4.4, 2.2, 2.4,
		color3("brick_red"), Enum.Material.Metal, 12, { name = "Wave2Toolbox", collide = true, shadow = true })
	box(pad, ctx.spawnPos.X - 8.6, 2.45, ctx.spawnPos.Z + 2.5, 3.4, 0.5, 0.7,
		C.black, Enum.Material.Metal, 12, { name = "Wave2ToolboxHandle", query = false })
	box(pad, ctx.spawnPos.X - 8.4, 1.35, ctx.spawnPos.Z + 6.2, 3.6, 2.7, 2.6,
		color3("teal"), Enum.Material.Plastic, -8, { name = "Wave2Cooler", collide = true, shadow = true })
	box(pad, ctx.spawnPos.X - 8.4, 2.85, ctx.spawnPos.Z + 6.2, 3.8, 0.4, 2.8,
		C.white, Enum.Material.Plastic, -8, { name = "Wave2CoolerLid", shadow = true })
	box(pad, ctx.spawnPos.X + 8.8, 1.0, ctx.spawnPos.Z - 2.5, 3.2, 2.0, 1.8,
		C.black, Enum.Material.Plastic, -14, { name = "Wave2Radio", collide = true, shadow = true })
	P(pad, Vector3.new(0.16, 3.6, 0.16), CFrame.new(ctx.spawnPos.X + 9.8, 3.4, ctx.spawnPos.Z - 2.9)
		* CFrame.Angles(math.rad(24), 0, math.rad(-18)), C.metal, Enum.Material.Metal,
		{ name = "Wave2RadioAntenna", shape = Enum.PartType.Cylinder, query = false })
	box(pad, ctx.spawnPos.X + 8.6, 0.9, ctx.spawnPos.Z + 7.8, 3.4, 0.45, 2.6,
		C.wood, Enum.Material.WoodPlanks, 6, { name = "Wave2StepStool", collide = true, shadow = true })
	for _, off in ipairs({ { -1.4, -0.9 }, { 1.4, -0.9 }, { -1.4, 0.9 }, { 1.4, 0.9 } }) do
		box(pad, ctx.spawnPos.X + 8.6 + off[1], 0.4, ctx.spawnPos.Z + 7.8 + off[2], 0.4, 0.8, 0.4,
			C.woodDark, Enum.Material.Wood, 6, { query = false })
	end
	-- WAVE4 arrival-eye detail: first-5-seconds read was flat lawn +
	-- plain walkway slab. Stepping-stone lead from the pad toward
	-- the house, lawn speckle, flanking planters. Flat/query-off/
	-- non-colliding: never blocks walking or the roller ray.
	do
		local ex, ez = ctx.spawnPos.X, ctx.spawnPos.Z
		local dx, dz = ctx.spawnLook.X - ex, ctx.spawnLook.Z - ez
		local len = math.max(math.sqrt(dx * dx + dz * dz), 1)
		dx, dz = dx / len, dz / len
		local yaw = math.deg(math.atan2(dx, dz))
		for i = 1, 7 do
			local dist = 8 + i * 3.6
			local side = (i % 2 == 0) and 1.1 or -1.1
			box(pad, ex + dx * dist - dz * side, 0.08, ez + dz * dist + dx * side,
				3.9, 0.14, 2.9, C.concreteDark, Enum.Material.Slate, yaw,
				{ name = "Wave5ArrivalStoneBorder", query = false })
			box(pad, ex + dx * dist - dz * side, 0.16, ez + dz * dist + dx * side,
				3.3, 0.18, 2.3, C.concrete, Enum.Material.Concrete, yaw,
				{ name = "Wave4ArrivalStone", query = false })
			box(pad, ex + dx * dist - dz * side, 0.27, ez + dz * dist + dx * side,
				2.5, 0.06, 1.6, Color3.fromRGB(196, 198, 196), Enum.Material.Concrete, yaw,
				{ name = "Wave5ArrivalStoneInset", query = false })
			box(pad, ex + dx * dist - dz * (side + 2.2), 0.1, ez + dz * dist + dx * (side + 2.2),
				1.1, 0.14, 1.1, C.concreteDark, Enum.Material.Slate, yaw + 20,
				{ name = "Wave4ArrivalStoneChip", query = false })
		end
		speckle(pad, ex + dx * 22, ez + dz * 22, 34, 34, 0.09, 90,
			{ Color3.fromRGB(70, 116, 58), Color3.fromRGB(104, 152, 78), Color3.fromRGB(150, 170, 96) },
			Enum.Material.Grass, slot * 991 + 3, 0.25, 0.6)
		for _, sx in ipairs({ -1, 1 }) do
			local bx, bz = ex + dx * 11 - dz * sx * 5.5, ez + dz * 11 + dx * sx * 5.5
			box(pad, bx, 0.35, bz, 4.6, 0.7, 3.2, Color3.fromRGB(92, 66, 44),
				Enum.Material.Ground, yaw, { name = "Wave4ArrivalPlanter", collide = true })
			box(pad, bx, 0.78, bz, 5.0, 0.22, 3.6, C.woodDark, Enum.Material.Wood, yaw,
				{ name = "Wave5ArrivalPlanterRim", query = false })
			box(pad, bx, 0.86, bz, 4.2, 0.14, 2.8, Color3.fromRGB(64, 48, 34), Enum.Material.Ground, yaw,
				{ name = "Wave5ArrivalPlanterSoil", query = false })
			makeBush(pad, bx, bz, 0.75)
		end
	end
	-- resume
	local resumed = false
	if d.savedJob and d.savedJob.jobId == job.id then
		resumed = applyProgress(inst, d.savedJob)
	end
	d.instance = inst
	spawnHomeowner(player, inst)
	d.load = loadMax(d)
	d.loadedColor = job.body
	d.colorId = job.body
	d.tool = "roller"
	teleportPlayer(player, ctx.spawnPos, ctx.spawnLook)
	-- arrival check: if physics/respawn dumped them back at the hub,
	-- send them to their (verified) site again instead of stranding
	-- them with an active job and no house in sight
	task.delay(0.8, function()
		if d.instance ~= inst then return end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root and (root.Position - inst.spawnPos).Magnitude > 80 then
			teleportPlayer(player, inst.spawnPos, inst.spawnLook)
			toast(player, "Sending you back to your site -- " .. job.name .. " is built and waiting.")
		end
	end)
	giveTool(player)
	sendPaintInit(player, inst)
	print(string.format("SITESTATS %s slot=%d nodes=%d area=%.0f parts=%d resumed=%s",
		job.id, slot, inst.totalNodes, inst.area, partCount, tostring(resumed)))
	toast(player, (resumed and "Back on " or "New job: ") .. job.name
		.. " -- body " .. PALETTE_BY_ID[job.body].name
		.. ", trim " .. PALETTE_BY_ID[job.trim].name .. ". Tape first for the bonus!")
	sendState(player)
	return inst
end


---------------------------------------------------------------- PAINTING
local function surfaceAt(inst, pos, tool)
	local best, bestDist = nil, 3.4
	for _, s in ipairs(inst.surfaces) do
		local planeDist, u, v
		if s.nz ~= 0 then
			planeDist = math.abs(pos.Z - s.cz)
			u, v = pos.X - s.cx, pos.Y - s.cy
		else
			planeDist = math.abs(pos.X - s.cx)
			u, v = pos.Z - s.cz, pos.Y - s.cy
		end
		if math.abs(u) <= s.w / 2 + 0.8 and math.abs(v) <= s.h / 2 + 0.8 then
			-- tool-aware: roller prefers body, brush prefers trim, so trim
			-- posts in front of boards don't shadow body nodes (and the
			-- roller-on-trim sloppy rule still fires when ONLY trim is hit)
			local score = planeDist
			-- Narrow trim (posts, corner boards: w<1.6) sits in front of
			-- body planes; a 2.2-wide roller rolling the boards must
			-- paint the body behind it, not eat sloppy marks every post.
			-- Wide trim (fascia, wainscot, door frame) with the roller
			-- IS sloppy -- small preference so aiming dead-on registers.
			if tool == "roller" and s.zone == "trim" then
				score += s.w < 1.6 and 1.4 or 0.12
			end
			if tool == "brush" and s.zone == "body" then score += 0.12 end
			if score < bestDist then
				best, bestDist = { s = s, u = u, v = v }, score
			end
		end
	end
	return best
end

-- Bonus accent-wall stroke: side-aware (you must stand in the room,
-- not paint through the wall from outside), drains load, fires the
-- same mask stroke visual, but touches no nodes/percent/mess/save.
local function bonusStroke(player, d, inst, hitPos)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then return false end
	for _, s in ipairs(inst.bonusSurfaces or {}) do
		local planeDist, u, v, side
		if s.nz ~= 0 then
			planeDist = math.abs(hitPos.Z - s.cz)
			u, v = hitPos.X - s.cx, hitPos.Y - s.cy
			side = (root.Position.Z - s.cz) * s.nz
		else
			planeDist = math.abs(hitPos.X - s.cx)
			u, v = hitPos.Z - s.cz, hitPos.Y - s.cy
			side = (root.Position.X - s.cx) * s.nx
		end
		if planeDist < 2.2 and side > 0.5
			and math.abs(u) <= s.w / 2 + 0.6 and math.abs(v) <= s.h / 2 + 0.6 then
			if d.load <= 0 then
				toastThrottled(player, "dry", "Roller is dry -- dip it in the tray (E or DIP button).", 5)
				d.lastAim = hitPos
				return true
			end
			local width = toolWidth(d)
			local from = d.lastAim or hitPos
			if (hitPos - from).Magnitude > 7 then from = hitPos end
			local segLen = (hitPos - from).Magnitude
			local dry = d.load < loadMax(d) * DRY_AT
			d.load = math.max(0, d.load - LOAD_PER_SQ * width * math.max(segLen, width * 0.4) * 0.62)
			if not inst.bonusToasted then
				inst.bonusToasted = true
				toast(player, s.name .. " -- free paint! Test any color here; it doesn't count toward the job %.")
			end
			d.lastAim = hitPos
			local stroke = { from = from, to = hitPos, tool = d.tool,
				width = width, colorId = d.loadedColor, strength = dry and 0.45 or 1,
				nx = s.nz ~= 0 and 0 or s.nx, nz = s.nz }
			if not CONFIG.coopRecordStroke(inst, stroke) then
				R.PaintStroke:FireClient(player, stroke)
			end
			return true
		end
	end
	return false
end

local function paintTick(player, hitPos, holding)
	local d = playerData[player]
	if not d then return end
	if not holding then d.lastAim = nil return end
	local inst = d.instance
	if not inst then return end
	local now = os.clock()
	if now - d.lastAimAt < CONFIG.RollMinInterval then return end
	local dt = math.min(now - d.lastAimAt, 0.25)
	d.lastAimAt = now
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return end
	if typeof(hitPos) ~= "Vector3" then return end
	if hitPos.X ~= hitPos.X or hitPos.Y ~= hitPos.Y or hitPos.Z ~= hitPos.Z then return end -- NaN
	if (hitPos - root.Position).Magnitude > reachOf(d) + 4 then
		toastThrottled(player, "reach", "Out of reach -- move closer, climb, or buy a longer pole.", 5)
		d.lastAim = nil
		return
	end
	local found = surfaceAt(inst, hitPos, d.tool)
	if not found then
		if bonusStroke(player, d, inst, hitPos) then return end
		d.lastAim = hitPos return
	end
	local s = found.s
	if d.load <= 0 then
		toastThrottled(player, "dry", "Roller is dry -- dip it in the tray (E or DIP button).", 5)
		d.lastAim = hitPos
		return
	end
	if d.tool == "roller" and s.zone == "trim" then
		if not inst.taped then
			inst.mess += 1
			toastThrottled(player, "sloppy",
				"Roller on trim is sloppy -- switch to the brush (2). Mess marks cut your tip.", 6)
		else
			toastThrottled(player, "sloppy2", "Tape saved the trim -- but the brush (2) is what paints it.", 6)
		end
		d.lastAim = hitPos
		sendState(player)
		return
	end
	local width = toolWidth(d)
	local radius = width / 2
	local dry = d.load < loadMax(d) * DRY_AT
	local loadFactor = dry and 0.45 or 1
	if dry then
		toastThrottled(player, "streak", "Load is low -- streaky coat. Dip soon for full coverage.", 7)
	end
	if d.loadedColor ~= s.colorId then
		toastThrottled(player, "wrongcolor",
			"Wrong color! This " .. s.zone .. " wants " .. PALETTE_BY_ID[s.colorId].name
			.. " -- you're loaded with " .. PALETTE_BY_ID[d.loadedColor].name .. ".", 6)
	end
	-- segment from last aim (cap length so flicks don't teleport paint)
	local from = d.lastAim or hitPos
	if (hitPos - from).Magnitude > 7 then from = hitPos end
	-- stamp nodes near the segment in surface uv space
	local function toUV(p)
		if s.nz ~= 0 then return p.X - s.cx, p.Y - s.cy end
		return p.Z - s.cz, p.Y - s.cy
	end
	local fu, fv = toUV(from)
	local tu, tv = toUV(hitPos)
	local segLen = math.sqrt((tu - fu) ^ 2 + (tv - fv) ^ 2)
	local steps = math.max(1, math.ceil(segLen / (radius * 0.7)))
	local newlyCorrect = 0
	for step = 0, steps do
		local t = step / steps
		local cu, cv = fu + (tu - fu) * t, fv + (tv - fv) * t
		local c0 = math.max(0, math.floor((cu - radius + s.w / 2) / (s.w / s.cols)))
		local c1 = math.min(s.cols - 1, math.floor((cu + radius + s.w / 2) / (s.w / s.cols)))
		local r0 = math.max(0, math.floor((cv - radius + s.h / 2) / (s.h / s.rows)))
		local r1 = math.min(s.rows - 1, math.floor((cv + radius + s.h / 2) / (s.h / s.rows)))
		for r = r0, r1 do
			for c = c0, c1 do
				local n = inst.nodes[s.nodeStart + r * s.cols + c + 1]
				local du, dv = n.u - cu, n.v - cv
				local dist = math.sqrt(du * du + dv * dv)
				if dist <= radius + 0.35 then
					local fall = dist <= radius * 0.82 and 1
						or math.max(0, 1 - (dist - radius * 0.82) / (radius * 0.53))
					if n.color ~= d.loadedColor then
						if n.pendColor ~= d.loadedColor then
							n.pendColor = d.loadedColor
							n.cover = n.color and 0.25 or 0 -- repaint over old: faster bite
						end
						local before = n.color
						-- round 2: trim phase was the slog (brush 0.24s)
						n.cover += (dt / (d.tool == "brush" and 0.24 or COVER_NEED)) * fall * loadFactor / (steps * 0.55 + 0.45)
						if n.cover >= 1 then
							n.cover = 1
							n.color = d.loadedColor
							if before == s.colorId and n.color ~= s.colorId then
								inst.correctNodes -= 1
								inst.zones[s.zone].correct -= 1
							elseif before ~= s.colorId and n.color == s.colorId then
								inst.correctNodes += 1
								inst.zones[s.zone].correct += 1
								newlyCorrect += 1
							end
						end
					end
				end
			end
		end
	end
	if newlyCorrect > 0 then
		addXP(player, newlyCorrect * 0.02)
		-- milestone toasts (once each per instance; homeowner pose
		-- tracks the same thresholds)
		local pctNow = jobPct(inst)
		inst.milestone = inst.milestone or 0
		for _, mark in ipairs({ 25, 50, 75, 90 }) do
			if inst.milestone < mark and pctNow >= mark then
				inst.milestone = mark
				for _, m in ipairs(CONFIG.coopMemberList(inst)) do toast(m, mark .. "% correct! "
					.. (mark >= 90 and "Nearly there -- FINISH when ready."
						or "Keep rolling.")) end
			end
		end
		if not inst.bodyDoneToast and zonePct(inst, "body") >= 98 then
			inst.bodyDoneToast = true
			toast(player, "Body color done! Brush the trim (BRUSH button, dip the trim color).")
		end
	end
	-- load drain ~ area laid
	local laidSq = width * math.max(segLen, radius * 0.8) * 0.62
	d.load = math.max(0, d.load - LOAD_PER_SQ * laidSq)
	-- drips when overloaded
	local drip = false
	if now < d.overloadedUntil and math.random() < 0.16 then
		drip = true
		inst.mess += 1
		toastThrottled(player, "drip", "Drip! Overloaded roller -- roll it out on the tray ribs next dip.", 6)
	end
	d.lastAim = hitPos
	local stroke = { from = from, to = hitPos, tool = d.tool,
		width = width, colorId = d.loadedColor, strength = loadFactor, drip = drip,
		nx = s.nz ~= 0 and 0 or s.nx, nz = s.nz }
	if not CONFIG.coopRecordStroke(inst, stroke) then
		R.PaintStroke:FireClient(player, stroke)
	end
	if newlyCorrect > 0 then
		inst.coopContrib[player] = (inst.coopContrib[player] or 0) + newlyCorrect
	end
	if newlyCorrect > 0 or drip then
		for _, m in ipairs(CONFIG.coopMemberList(inst)) do sendState(m) end
	end
end

dipHandler = function(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - d.lastDipAt < 0.4 then return end -- dip spam: no tool rebuild loop
	d.lastDipAt = os.clock()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local trayPos = d.instance and d.instance.trayPos or Vector3.new(-18, 1, 26)
	if (root.Position - trayPos).Magnitude > 16 then
		toast(player, "Get to the paint tray to dip.")
		return
	end
	-- overload only when topping up the SAME color: dipping to change
	-- color (the normal body->trim move) must not punish with drips
	local wasFull = d.load > loadMax(d) * OVERLOAD_DIP_AT and d.loadedColor == d.colorId
	d.loadedColor = d.colorId
	d.load = loadMax(d)
	if wasFull then
		d.overloadedUntil = os.clock() + 25
		toast(player, "Dipped a nearly-full roller -- overloaded, it will drip. Roll out the excess!")
	else
		toast(player, "Loaded with " .. PALETTE_BY_ID[d.loadedColor].name .. ".")
	end
	giveTool(player)
	sendState(player)
end

---------------------------------------------------------------- JOB FLOW
local function finishJob(player)
	local d = playerData[player]
	if not d then return end
	-- WAVE2 adversarial: finish/leave spam can't double-pay/teardown.
	if os.clock() - (d.lastFinishAt or -99) < 0.8 then return end
	d.lastFinishAt = os.clock()
	if not d.instance then
		toast(player, "No active job -- take one from TAKE A JOB first.")
		return
	end
	local inst = d.instance
	if inst.finished then return end -- ROUND 6: double-finish can never double-pay
	local members = CONFIG.coopMemberList(inst)
	if #members == 0 then members = { player } end
	if #members > 1 and inst.owner ~= player then
		toast(player, "Only the site owner (" .. inst.owner.Name
			.. ") can finish this co-op job -- keep rolling!")
		return
	end
	local pct = jobPct(inst)
	local need = inst.job.finishPct or CONFIG.FinishMinPct
	if pct < need then
		toast(player, string.format("Not done yet: %.1f%% correct, need %d%%. Wrong-color paint doesn't count.",
			pct, need))
		return
	end
	local base = inst.job.pay * (0.55 + 0.45 * pct / 100)
	local tipMult = pct >= 99 and 0.25 or pct >= 95 and 0.15 or 0.05
	local messLoss = math.min(CONFIG.SloppyTipLossCap, inst.mess * CONFIG.SloppyTipLossEach)
	local jobPay = math.floor(base * (1 + tipMult - messLoss) * (inst.tapeBonus and CONFIG.TapeBonusMult or 1))
	-- co-op split: jobPay shared (equal default / contribution by
	-- newly-correct nodes), contract stays personal, remainder to owner
	local shares, totalContrib, assigned = {}, 0, 0
	for _, m in ipairs(members) do totalContrib += (inst.coopContrib[m] or 0) end
	for _, m in ipairs(members) do
		if #members == 1 then shares[m] = jobPay
		elseif CONFIG.Coop.PaySplit == "contribution" and totalContrib > 0 then
			shares[m] = math.floor(jobPay * (inst.coopContrib[m] or 0) / totalContrib)
		else shares[m] = math.floor(jobPay / #members) end
		assigned += shares[m]
	end
	if #members > 1 then shares[inst.owner] = (shares[inst.owner] or 0) + (jobPay - assigned) end
	inst.finished = true
	CONFIG.coopFlush(inst)
	local name = inst.job.name
	for _, m in ipairs(members) do
		local md = playerData[m]
		if md then
			local contract = contractFor(md)
			local contractPay = 0
			if not contract.done then
				local met = (contract.kind == 0 and inst.job.tier == "quick")
					or (contract.kind == 1 and inst.tapeBonus)
					or (contract.kind == 2 and pct >= 95)
				if met then
					contractPay = contract.reward
					md.contractDay = math.floor(os.time() / 86400)
					md.contractDone = true
				end
			end
			local weeklyPay = weeklyOnFinish(md, inst, pct)
			local rankBefore = careerFor(md).rank
			md.jobsDone += 1
			checkGoals(m)
			md.rankPoints = (md.rankPoints or 0) + (inst.job.tier == "big" and 3 or 1)
			local pay = shares[m] + contractPay + weeklyPay
			md.coins += pay
			md.totalEarned += pay
			if pct > md.bestPct then md.bestPct = pct end
			local rankAfter = careerFor(md).rank
			if rankAfter ~= rankBefore then
				task.delay(2.5, function()
					if m.Parent then toast(m, "Rank up! You are now a " .. rankAfter .. ".") end
				end)
			end
			addXP(m, 30 + inst.job.pay / 120)
			if md.savedJob and md.savedJob.jobId == inst.job.id then md.savedJob = nil end
			md.instance = nil
			md.lastAim = nil
			R.PaintClear:FireClient(m)
			teleportPlayer(m, HUB_SPAWN, Vector3.new(0, 5, 30))
			giveTool(m)
			toast(m, string.format("%s done at %.1f%% -- paid $%d (tip %.1f%%, mess -%.1f%%%s%s%s%s).",
				name, pct, pay, tipMult * 100, messLoss * 100,
				inst.tapeBonus and ", tape bonus +8%" or "",
				#members > 1 and string.format(", co-op split of $%d (%s)", jobPay, CONFIG.Coop.PaySplit) or "",
				contractPay > 0 and (", crew contract +$" .. contractPay) or "",
				weeklyPay > 0 and (", weekly contract +$" .. weeklyPay) or ""))
			saveData(m)
			sendState(m)
		end
	end
	-- whole-site teardown (members already cleared above)
	activeSlots[inst.slot] = nil
	CONFIG.pruneWorkLights(inst.folder)
	if inst.folder then inst.folder:Destroy() end
	inst.coopLog, inst.coopPending = {}, {}
	inst.members, inst.memberList = {}, {}
	notifyBigQueue()
end

-- Co-op detach: partner leaves = site stays; owner leaves =
-- partner promoted (progress becomes theirs to save/finish).
function CONFIG.coopDetach(player)
	local d = playerData[player]
	if not d or not d.instance then return nil end
	local inst = d.instance
	if #CONFIG.coopMemberList(inst) <= 1 or not CONFIG.coopIsMember(inst, player) then
		return nil
	end
	inst.members[player] = nil
	for i = #inst.memberList, 1, -1 do
		if inst.memberList[i] == player then table.remove(inst.memberList, i) end
	end
	if d.savedJob and d.savedJob.jobId == inst.job.id then d.savedJob = nil end
	d.instance = nil
	d.lastAim = nil
	R.PaintClear:FireClient(player)
	for _, m in ipairs(CONFIG.coopMemberList(inst)) do sendState(m) end
	if inst.owner == player then
		local newOwner = CONFIG.coopMemberList(inst)[1]
		inst.owner = newOwner
		for _, m in ipairs(CONFIG.coopMemberList(inst)) do sendState(m) end
		if newOwner then
			toast(newOwner, player.Name .. " left -- you own this site now. "
				.. "Progress saves to you; finish or HUB as usual.")
		end
		return "promoted"
	end
	if inst.owner and playerData[inst.owner] then
		toast(inst.owner, player.Name .. " left the co-op site -- solo from here, progress kept.")
	end
	return "left"
end

local function leaveJob(player, silent)
	local d = playerData[player]
	if not d then return end
	-- WAVE2 adversarial: rapid leave/take/leave; silent (removing)
	-- path exempt so PlayerRemoving always saves.
	if not silent then
		if os.clock() - (d.lastLeaveAt or -99) < 0.8 then return end
		d.lastLeaveAt = os.clock()
	end
	if not d.instance then
		if not silent then toast(player, "You're already at the hub -- TAKE A JOB to pick work.") end
		return
	end
	local inst = d.instance
	local pct = jobPct(inst)
	local detached = CONFIG.coopDetach(player)
	if detached then
		if not silent then
			teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 5, 30))
			giveTool(player)
			toast(player, string.format("Left the co-op site at %.1f%% -- your partner keeps the site and its progress.", pct))
			saveData(player)
			sendState(player)
		end
		return
	end
	d.savedJob = snapshotProgress(inst)
	teardown(player)
	if not silent then
		teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 5, 30))
		giveTool(player)
		toast(player, string.format("Progress saved at %.1f%% -- retake the job to resume exactly there.", pct))
		saveData(player)
		sendState(player)
	end
end

---------------------------------------------------------------- CO-OP INVITES (round 7 picker)
-- Owner picks from StateUpdate.coop.roster; server validates self /
-- on-a-job / pending / decline-cooldown / level / full-crew.

-- DEEP5 worker hire/fire/assign (server-authoritative, persisted)
function CONFIG.workerAction(player, action, id, role) -- CONFIG: 200-local cap
	local d = playerData[player]; if not d then return end
	if os.clock() - (d.lastWorkerAt or 0) < 0.35 then return end
	d.lastWorkerAt = os.clock()
	local def
	for _, w in ipairs(CONFIG.WORKERS) do if w.id == id then def = w end end
	if not def then toast(player, "That worker does not exist."); return end
	d.workers = d.workers or {}
	local cur = d.workers[def.id]
	if action == "hire" then
		if cur and cur.hired then toast(player, def.name .. " already works for you."); return end
		if d.coins < def.cost then
			toast(player, string.format("Hiring %s costs %d - you have %d.", def.name, def.cost, d.coins)); return
		end
		d.coins -= def.cost
		d.workers[def.id] = { hired = true, role = def.best }
		toast(player, string.format("%s hired! Net +%d/min on %s (after wage) while you are on a job.", def.name, CONFIG.workerNet(def, def.best), def.best))
	elseif action == "fire" then
		if not (cur and cur.hired) then toast(player, def.name .. " does not work for you."); return end
		d.workers[def.id] = nil
		toast(player, def.name .. " let go. No refund on the hire fee.")
	elseif action == "assign" then
		if not (cur and cur.hired) then toast(player, "Hire " .. def.name .. " first."); return end
		local ok = false
		for _, r in ipairs(CONFIG.WORKER_ROLES) do if role == r then ok = true end end
		if not ok then toast(player, "Pick a crew role from the card."); return end
		cur.role = role
		toast(player, string.format("%s assigned to %s (net +%d/min on a job).", def.name, role, CONFIG.workerNet(def, role)))
	else return end
	if CONFIG.refreshWorkerRigs then CONFIG.refreshWorkerRigs(player) end
	saveData(player); sendState(player)
end
R.WorkerAction.OnServerEvent:Connect(function(player, action, id, role)
	CONFIG.workerAction(player, tostring(action), tostring(id), tostring(role))
end)
task.spawn(function() -- worker net, 1/min, ONLY while on a job site (PW lesson: no hub AFK farm)
	while true do
		task.wait(60)
		for player, d in pairs(playerData) do
			local total = 0
			for _, def in ipairs(CONFIG.WORKERS) do
				local w = d.workers and d.workers[def.id]
				if w and w.hired and d.instance then total += CONFIG.workerNet(def, w.role) end -- hub = idle, no AFK farm
			end
			if total > 0 then
				d.coins += total
				d.totalEarned = (d.totalEarned or 0) + total
				toast(player, string.format("Crew earned +%d (after wages).", total))
				sendState(player)
			end
		end
	end
end)

R.CoopInvite.OnServerEvent:Connect(function(player, targetName)
	local d = playerData[player]
	if not d then return end
	if not CONFIG.coopEnabled() then
		toastThrottled(player, "coopoff", "Co-op is not enabled on this server yet -- sites are private solo.", 6)
		return
	end
	if os.clock() - (d.lastCoopInviteAt or -99) < CONFIG.Coop.InviteCooldown then
		toastThrottled(player, "coopspam", "Give invites a moment -- one every "
			.. CONFIG.Coop.InviteCooldown .. "s.", 3)
		return
	end
	d.lastCoopInviteAt = os.clock()
	if not d.instance or d.instance.owner ~= player then
		toast(player, "Take a job first -- the site owner invites a partner onto their site.")
		return
	end
	local inst = d.instance
	if #CONFIG.coopMemberList(inst) >= CONFIG.Coop.MaxMembers then
		toast(player, "This site already has a full crew (" .. CONFIG.Coop.MaxMembers .. ").")
		sendState(player)
		return
	end
	if targetName ~= nil and type(targetName) ~= "string" then
		toast(player, "Pick a player from the co-op list.")
		return
	end
	if type(targetName) == "string" and #targetName > 64 then
		toast(player, "That player name is too long -- pick from the co-op list.")
		return
	end
	if targetName == player.Name then
		toast(player, "You can't invite yourself -- pick someone at the hub.")
		return
	end
	local target = nil
	for _, p in ipairs(Players:GetPlayers()) do
		local pd = playerData[p]
		if p ~= player and pd then
			if type(targetName) == "string" and targetName ~= "" then
				if p.Name == targetName then target = p break end
			elseif not pd.instance and not (pd.coopInvite and pd.coopInvite.expires > os.clock())
				and not (pd.coopDeclined and (pd.coopDeclined[player] or 0) > os.clock())
				and pd.level >= inst.job.level then
				target = p break
			end
		end
	end
	if not target then
		toast(player, type(targetName) == "string" and targetName ~= ""
			and (string.sub(targetName, 1, 24) .. " is not in this server.")
			or "No one eligible is waiting at the hub right now.")
		sendState(player)
		return
	end
	local td = playerData[target]
	if td.instance then
		toast(player, target.Name .. " is already on a job -- they need to be at the hub.")
		sendState(player)
		return
	end
	if td.coopInvite and td.coopInvite.expires > os.clock() then
		toast(player, target.Name .. " already has a pending co-op invite.")
		sendState(player)
		return
	end
	if td.coopDeclined and (td.coopDeclined[player] or 0) > os.clock() then
		toast(player, target.Name .. " declined recently -- try again in "
			.. math.ceil(td.coopDeclined[player] - os.clock()) .. "s.")
		sendState(player)
		return
	end
	if td.level < inst.job.level then
		toast(player, target.Name .. " needs level " .. inst.job.level .. " for " .. inst.job.name .. ".")
		sendState(player)
		return
	end
	td.coopInvite = { from = player, inst = inst,
		expires = os.clock() + CONFIG.Coop.InviteExpireSeconds }
	toast(player, "Co-op invite sent to " .. target.Name .. " for " .. inst.job.name .. ".")
	toast(target, player.Name .. " invites you to co-op " .. inst.job.name
		.. " -- ACCEPT or DECLINE in the popup within " .. CONFIG.Coop.InviteExpireSeconds
		.. "s. Pay splits " .. CONFIG.Coop.PaySplit .. ".")
	sendState(target)
	sendState(player)
end)

R.CoopRespond.OnServerEvent:Connect(function(player, accept)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastCoopRespondAt or -99) < 0.8 then return end
	d.lastCoopRespondAt = os.clock()
	local inv = d.coopInvite
	d.coopInvite = nil
	if not CONFIG.coopEnabled() or not inv or inv.expires <= os.clock() then
		toast(player, "That co-op invite expired -- ask for a fresh one.")
		if inv and inv.from and playerData[inv.from] then sendState(inv.from) end
		sendState(player)
		return
	end
	local inst = inv.inst
	if accept ~= true then
		d.coopDeclined = d.coopDeclined or {}
		d.coopDeclined[inv.from] = os.clock() + CONFIG.Coop.DeclineCooldown
		toast(player, "Declined. " .. inv.from.Name .. " can ask again in "
			.. CONFIG.Coop.DeclineCooldown .. "s.")
		if inv.from and playerData[inv.from] then
			toast(inv.from, player.Name .. " declined the co-op invite (ask again in "
				.. CONFIG.Coop.DeclineCooldown .. "s).")
			sendState(inv.from)
		end
		sendState(player)
		return
	end
	if d.instance or not inst.folder or inst.finished
		or inst.owner ~= inv.from or d.level < inst.job.level
		or #CONFIG.coopMemberList(inst) >= CONFIG.Coop.MaxMembers then
		toast(player, "That co-op site is no longer open -- tap TAKE A JOB instead.")
		sendState(player)
		return
	end
	if VEH.byPlayer[player] then VEH.exit(player, false, true) end
	for i = #bigQueue, 1, -1 do
		if bigQueue[i].player == player then table.remove(bigQueue, i) end
	end
	inst.members[player] = true
	table.insert(inst.memberList, player)
	inst.coopContrib[player] = inst.coopContrib[player] or 0
	d.instance = inst
	d.load = loadMax(d)
	d.loadedColor = inst.job.body
	d.colorId = inst.job.body
	d.tool = "roller"
	d.lastAim = nil
	sendPaintInit(player, inst) -- snapshot + stroke-log replay
	teleportPlayer(player, inst.spawnPos + Vector3.new(4, 0, 0), inst.spawnLook)
	giveTool(player)
	toast(player, "Joined " .. inv.from.Name .. "'s site: " .. inst.job.name
		.. " at " .. string.format("%.1f%%", jobPct(inst))
		.. " correct. Paint together -- pay splits " .. CONFIG.Coop.PaySplit .. "!")
	toast(inv.from, player.Name .. " joined your site -- co-op " .. inst.job.name .. "!")
	for _, m in ipairs(CONFIG.coopMemberList(inst)) do sendState(m) end
end)


-- ROUND 7 leave-crew button (detach/promote via leaveJob).
R.CoopLeave.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastCoopLeaveAt or -99) < 0.8 then return end
	d.lastCoopLeaveAt = os.clock()
	if not CONFIG.coopEnabled() or not d.instance
		or #CONFIG.coopMemberList(d.instance) <= 1 then
		toast(player, "You're not in a co-op crew right now.")
		return
	end
	leaveJob(player)
end)

local function buyUpgrade(player, id)
	local d = playerData[player]
	if not d then return end
	if os.clock() - d.lastBuyAt < 0.4 then return end -- double-click must not buy two tiers
	d.lastBuyAt = os.clock()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or (root.Position - CONFIG.ShopPos).Magnitude > CONFIG.ShopBuyRadius then
		toast(player, d.instance and "Shop is back at the hub -- finish or HUB to buy. Progress saves." or "Head to TrueCoat Paint Supply to buy gear.")
		return
	end
	local prices = nextPrices(d)
	if prices[id] == nil and id ~= "roller" and id ~= "load" and id ~= "brush"
		and id ~= "pole" and id ~= "scaffold" and id ~= "fund" then
		toast(player, "That item isn't in the shop catalogue.")
		return
	end
	local price = prices[id]
	if not price then toast(player, "Already maxed that gear.") return end
	if d.coins < price then
		toast(player, string.format("Need $%d -- you have $%d.", price, d.coins))
		return
	end
	d.coins -= price
	if id == "fund" then
		d.fundLevel = (d.fundLevel or 0) + 1
		checkGoals(player)
		toast(player, "Crew Fund level " .. d.fundLevel .. " -- the crew thanks you! Next level $" .. fundPrice(d.fundLevel) .. ".")
	else
		d.tiers[id] += 1
		toast(player, "Bought " .. id .. " tier " .. d.tiers[id] .. " for $" .. price .. ".")
	end
	giveTool(player)
	saveData(player)
	sendState(player)
end

---------------------------------------------------------------- REMOTES
R.RollAim.OnServerEvent:Connect(function(player, hitPos, holding)
	paintTick(player, hitPos, holding == true)
end)
R.SetTool.OnServerEvent:Connect(function(player, tool)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastToolAt or -99) < 0.3 then return end -- DEEP7 giveTool rebuild spam
	d.lastToolAt = os.clock()
	if tool ~= "roller" and tool ~= "brush" then
		toastThrottled(player, "badtool", "Tools are ROLLER (1) and BRUSH (2).", 4)
		return
	end
	if d.tool == tool then sendState(player); return end -- no-op: no rebuild, but refresh state
	d.tool = tool
	giveTool(player)
	sendState(player)
end)
R.SetColor.OnServerEvent:Connect(function(player, colorId)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastColorAt or -99) < 0.3 then return end -- DEEP7 toast/state spam
	d.lastColorAt = os.clock()
	if d.colorId == colorId then sendState(player); return end -- no-op re-pick: refresh state (env/queue stay current)
	if type(colorId) ~= "string" or not PALETTE_BY_ID[colorId] then
		toastThrottled(player, "badcolor", "That color isn't on the color wall -- pick from COLORS.", 4)
		return
	end
	d.colorId = colorId
	toast(player, "Selected " .. PALETTE_BY_ID[colorId].name .. " -- dip at the tray to load it.")
	sendState(player)
end)
R.Dip.OnServerEvent:Connect(function(player) dipHandler(player) end)
R.BuyUpgrade.OnServerEvent:Connect(function(player, id)
	if type(id) == "string" then buyUpgrade(player, id)
	else toastThrottled(player, "badbuy", "That item isn't in the shop catalogue.", 4) end
end)
-- Round 3 persisted settings, validated/clamped, save only on change
R.SetSettings.OnServerEvent:Connect(function(player, incoming)
	local d = playerData[player]
	if not d or type(incoming) ~= "table" then return end
	-- WAVE2 adversarial: settings spam applies at most 4x/sec.
	if os.clock() - (d.lastSettingsAt or -99) < 0.25 then return end
	d.lastSettingsAt = os.clock()
	local changed = false
	local v = tonumber(incoming.volume)
	if v and v == v then
		v = math.clamp(v, 0, 1)
		if math.abs(v - d.settings.volume) > 0.001 then d.settings.volume = v changed = true end
	end
	for _, k in ipairs({ "muted", "particles", "shake", "hints", "reducedMotion", "colorblind" }) do
		if type(incoming[k]) == "boolean" and d.settings[k] ~= incoming[k] then
			d.settings[k] = incoming[k] changed = true
		end
	end
	-- WAVE4 detail LOD mode: only the two known values ever stick
	if (incoming.detail == "high" or incoming.detail == "balanced")
		and d.settings.detail ~= incoming.detail then
		d.settings.detail = incoming.detail changed = true
	end
	local ts = tonumber(incoming.textScale)
	if ts and ts == ts then
		ts = math.clamp(ts, 0.85, 1.45)
		if math.abs(ts - (d.settings.textScale or 1)) > 0.001 then
			d.settings.textScale = ts changed = true
		end
	end
	if ({ E = true, F = true, Q = true, R = true })[incoming.promptKey]
		and d.settings.promptKey ~= incoming.promptKey then
		d.settings.promptKey = incoming.promptKey changed = true
	end
	if changed then saveData(player) sendState(player) end
end)
R.TakeJob.OnServerEvent:Connect(function(player, jobId)
	local d = playerData[player]
	if not d then return end
	if d.instance and os.clock() - d.lastTakeAt < 1.5 then return end -- double-click spam
	if d.instance then
		d.lastTakeAt = os.clock()
		-- never a silent no-op (the old trap: fall/respawn to hub with a
		-- job active, then every Take Job click did nothing)
		toast(player, "You're already on " .. d.instance.job.name
			.. " -- sending you back to your site. HUB button or hold E at the job sign to leave.")
		teleportPlayer(player, d.instance.spawnPos, d.instance.spawnLook)
		sendPaintInit(player, d.instance)
		sendState(player)
		return
	end
	local job = type(jobId) == "string" and JOB_BY_ID[jobId] or nil
	if not job then
		toast(player, "That job isn't listed anymore -- pick another in TAKE A JOB.")
		return
	end
	if d.level < job.level then
		toast(player, job.name .. " needs level " .. job.level .. " -- you're level " .. d.level
			.. ". Finish quick jobs to level up.")
		return
	end
	-- WAVE4 concurrency guard: BIG sites cap + queue; QUICK builds.
	if job.tier == "big" and activeBigCount() >= bigSiteCap() then
		local pos = bigQueuePos(player)
		if pos then bigQueue[pos].jobId, bigQueue[pos].name = job.id, job.name
		else table.insert(bigQueue, { player = player, jobId = job.id, name = job.name }) pos = #bigQueue end
		toast(player, string.format(
			"BIG PROJECT sites are full (%d/%d running) -- you're #%d in line for %s. "
			.. "QUICK jobs are still open, and we'll toast you the moment a BIG spot opens.",
			activeBigCount(), bigSiteCap(), pos, job.name))
		sendState(player)
		return
	end
	toast(player, "Building your private site for " .. job.name .. "...")
	d.lastTakeAt = os.clock()
	buildSite(player, job)
end)
leaveJobFn = leaveJob
R.FinishJob.OnServerEvent:Connect(function(player)
	finishJob(player) -- DEEP7: internal guards already; remote pre-arm broke them
end)
R.LeaveJob.OnServerEvent:Connect(function(player)
	leaveJob(player)
end)

---------------------------------------------------------------- JOIN / LEAVE
-- JOIN-RACE FIX (2026-12-31): PlayerAdded was connected only after the
-- long script/world build, so a player who joined during the build
-- missed it forever ("Waiting for server", no state/jobs). Init is now
-- idempotent (joinedPlayers guard) and, right after connecting, every
-- already-present player is caught up via GetPlayers(). Connect-then-
-- catch-up + guard is race-free, so no early queue/RequestState needed.
do -- scoped: no new chunk-level locals (200-register limit)
local joinedPlayers = {}
local function onPlayerJoined(player)
	if joinedPlayers[player] then return end
	joinedPlayers[player] = true
	local d = loadData(player)
	if CONFIG.refreshWorkerRigs then CONFIG.refreshWorkerRigs(player) end
	local function onCharacterAdded(char)
		if VEH.byPlayer[player] then VEH.exit(player, false, true) end
		char:WaitForChild("HumanoidRootPart", 5)
		-- respawn goes back to the active site, not the hub: dying or
		-- falling must never strand a player away from their house
		if d.instance then
			teleportPlayer(player, d.instance.spawnPos, d.instance.spawnLook)
			sendPaintInit(player, d.instance)
		else
			teleportPlayer(player, HUB_SPAWN, Vector3.new(0, HUB_SPAWN.Y, 30)) -- DEEP6: was raw CFrame (kept fall velocity)
		end
		giveTool(player)
		sendState(player)
	end
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then task.spawn(onCharacterAdded, player.Character) end -- catch-up: character already spawned
	sendState(player)
	if d.savedJob then
		toast(player, "Saved job in progress: " .. (JOB_BY_ID[d.savedJob.jobId].name)
			.. string.format(" at %.1f%%. Retake it in TAKE A JOB to resume.", d.savedJob.pct or 0))
	end
end
Players.PlayerAdded:Connect(onPlayerJoined)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerJoined, player) end
Players.PlayerRemoving:Connect(function(player) joinedPlayers[player] = nil end)
end
Players.PlayerRemoving:Connect(function(player)
	if CONFIG.refreshWorkerRigs and playerData[player] then
		local keep = playerData[player].workers
		playerData[player].workers = {}
		CONFIG.refreshWorkerRigs(player)
		playerData[player].workers = keep
	end
	if VEH.byPlayer[player] then VEH.exit(player, false, true) end
	for i = #bigQueue, 1, -1 do if bigQueue[i].player == player then table.remove(bigQueue, i) end end
	leaveJob(player, true)
	saveData(player)
	playerData[player] = nil
end)

-- DEEP4 fall rescue: falling through / respawning into the void
-- returns you to your site entry (job kept) or the hub spawn --
-- never an endless fall or a silent stranded hub state.
task.spawn(function()
	while true do
		task.wait(0.5)
		for player, d in pairs(playerData) do
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if root and root.Position.Y < -10 then
				if d.instance and d.instance.spawnPos then
					teleportPlayer(player, d.instance.spawnPos, d.instance.spawnLook)
				else
					teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 30))
				end
			end
		end
	end
end)
task.spawn(function()
	while true do
		task.wait(CONFIG.AutosaveInterval)
		for player, d in pairs(playerData) do
			if d.instance and d.instance.owner == player then d.savedJob = snapshotProgress(d.instance) end
			saveData(player)
		end
	end
end)

---------------------------------------------------------------- NPC PEOPLE (round 2)
-- Painting had NO people: sites felt abandoned and the shop was a
-- facade. Compact part-built people (clothing layers, face, hair,
-- segmented arms) with idle sway, wave-near, and homeowner reactions
-- that track job % (arms crossed -> hands on hips -> thumbs up ->
-- celebrate). Anchored, non-colliding, non-queryable.
local npcs = {}
local SKIN_TONES = { Color3.fromRGB(242, 205, 170), Color3.fromRGB(214, 164, 120),
	Color3.fromRGB(160, 108, 72), Color3.fromRGB(110, 72, 48) }
local HAIR_TONES = { Color3.fromRGB(52, 38, 28), Color3.fromRGB(96, 64, 36),
	Color3.fromRGB(180, 150, 96), Color3.fromRGB(40, 40, 44), Color3.fromRGB(150, 70, 40) }

local function makePerson(parent, pos, yawDeg, opts)
	opts = opts or {}
	local m = model(parent, opts.name or "Person")
	local skin = opts.skin or SKIN_TONES[1]
	local hair = opts.hair or HAIR_TONES[1]
	local shirt = opts.shirt or color3("teal")
	local pants = opts.pants or Color3.fromRGB(58, 62, 78)
	local base = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local function part(size, lx, ly, lz, color, material, shape)
		local p = P(m, size, base * CFrame.new(lx, ly, lz), color,
			material or Enum.Material.SmoothPlastic,
			{ name = "NpcPart", shape = shape, query = false, shadow = true })
		p.CanCollide = false
		return p
	end
	-- legs + shoes (round 3: stored for walk cycle; shorts = skin shins)
	local legs = {}
	for _, sx in ipairs({ -1, 1 }) do
		legs[sx] = {
			thigh = part(Vector3.new(0.72, 1.5, 0.78), sx * 0.46, 2.05, 0, pants, Enum.Material.Fabric),
			shin = part(Vector3.new(0.64, 1.5, 0.7), sx * 0.46, 0.85, 0,
				opts.shorts and skin or pants, Enum.Material.Fabric),
			shoe = part(Vector3.new(0.78, 0.42, 1.25), sx * 0.46, 0.21, -0.18,
				opts.shoes or Color3.fromRGB(240, 240, 238), Enum.Material.SmoothPlastic),
		}
	end
	-- torso: shirt + apron/vest layer + collar
	local torso = part(Vector3.new(1.9, 2.5, 0.95), 0, 4.05, 0, shirt, Enum.Material.Fabric)
	if opts.apron then
		part(Vector3.new(1.55, 2.1, 0.16), 0, 3.85, -0.55, opts.apron, Enum.Material.Fabric)
		part(Vector3.new(1.0, 0.7, 0.1), 0, 3.35, -0.66,
			Color3.new(opts.apron.R * 0.85, opts.apron.G * 0.85, opts.apron.B * 0.85),
			Enum.Material.Fabric) -- apron pocket
	end
	if opts.vest then -- hi-vis vest + reflective stripe
		part(Vector3.new(2.0, 2.0, 1.05), 0, 4.1, 0, Color3.fromRGB(232, 150, 40), Enum.Material.Fabric)
		part(Vector3.new(2.04, 0.35, 1.09), 0, 3.9, 0, Color3.fromRGB(220, 226, 230), Enum.Material.SmoothPlastic)
	end
	if opts.scarf then
		part(Vector3.new(1.35, 0.45, 1.2), 0, 5.5, 0, opts.scarf, Enum.Material.Fabric)
		part(Vector3.new(0.55, 1.3, 0.18), 0.35, 4.7, -0.6, opts.scarf, Enum.Material.Fabric)
	end
	part(Vector3.new(1.2, 0.35, 1.0), 0, 5.35, 0,
		Color3.new(shirt.R * 0.8, shirt.G * 0.8, shirt.B * 0.8), Enum.Material.Fabric)
	-- arms: upper (sleeve) + forearm (skin) + hand, posed per tick
	local arms = {}
	for _, sx in ipairs({ -1, 1 }) do
		arms[sx] = {
			upper = part(Vector3.new(0.62, 1.5, 0.66), sx * 1.28, 4.55, 0, shirt, Enum.Material.Fabric),
			fore = part(Vector3.new(0.52, 1.35, 0.56), sx * 1.34, 3.15, 0, skin),
			hand = part(Vector3.new(0.55, 0.6, 0.6), sx * 1.36, 2.3, 0, skin, nil, Enum.PartType.Ball),
		}
	end
	-- head + face + hair
	local head = part(Vector3.new(1.25, 1.3, 1.2), 0, 6.15, 0, skin)
	for _, sx in ipairs({ -1, 1 }) do
		part(Vector3.new(0.16, 0.22, 0.08), sx * 0.3, 6.28, -0.62,
			Color3.fromRGB(30, 28, 30), Enum.Material.SmoothPlastic) -- eyes
	end
	part(Vector3.new(0.42, 0.1, 0.08), 0, 5.92, -0.62,
		Color3.fromRGB(150, 90, 80), Enum.Material.SmoothPlastic) -- mouth
	part(Vector3.new(1.38, 0.55, 1.32), 0, 6.72, 0.04, hair, Enum.Material.Fabric) -- hair cap
	if opts.longHair then
		part(Vector3.new(1.3, 1.7, 0.35), 0, 5.95, 0.62, hair, Enum.Material.Fabric)
	end
	if opts.cap then
		part(Vector3.new(1.45, 0.4, 1.45), 0, 6.95, 0, opts.cap, Enum.Material.Fabric)
		part(Vector3.new(1.3, 0.14, 0.9), 0, 6.8, -1.05, opts.cap, Enum.Material.Fabric) -- brim
	end
	if opts.bun then
		part(Vector3.new(0.75, 0.75, 0.75), 0, 7.15, 0.35, hair, Enum.Material.Fabric, Enum.PartType.Ball)
	end
	for _, sx in ipairs({ -1, 1 }) do -- ears + cheeks
		part(Vector3.new(0.18, 0.4, 0.3), sx * 0.68, 6.15, 0, skin)
		part(Vector3.new(0.3, 0.22, 0.06), sx * 0.42, 6.0, -0.61,
			Color3.fromRGB(232, 160, 140), Enum.Material.SmoothPlastic)
	end
	if opts.glasses then
		part(Vector3.new(1.15, 0.34, 0.08), 0, 6.28, -0.64,
			Color3.fromRGB(40, 44, 52), Enum.Material.Glass, nil)
	end
	-- round 3 speech bubble (billboard, cached text, MaxDistance cull)
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "SpeechBubble"
	bubble.Size = UDim2.fromOffset(190, 44)
	bubble.StudsOffset = Vector3.new(0, 2.6, 0)
	bubble.MaxDistance = 45
	bubble.AlwaysOnTop = false
	bubble.Enabled = false
	bubble.Parent = head
	local bl = Instance.new("TextLabel")
	bl.Name = "BubbleText"
	bl.Size = UDim2.fromScale(1, 1)
	bl.BackgroundColor3 = Color3.fromRGB(252, 252, 250)
	bl.BackgroundTransparency = 0.08
	bl.TextColor3 = Color3.fromRGB(30, 34, 40)
	bl.Font = Enum.Font.GothamBold
	bl.TextSize = 15
	bl.TextWrapped = true
	bl.Text = ""
	bl.Parent = bubble
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = bl
	local npc = { model = m, base = base, homeBase = base, arms = arms, legs = legs,
		head = head, torso = torso, bubble = bubble, bubbleLabel = bl, sayText = nil,
		phase = math.random() * 6.28, pos = pos, inst = opts.inst, owner = opts.owner,
		role = opts.role, path = opts.path, pathT = math.random() * 10, say = opts.say,
		band = 0, inspectUntil = 0, inspectFrom = nil, inspectTo = nil }
	table.insert(npcs, npc)
	return npc
end

local function npcSay(npc, text)
	if npc.sayText == text then return end
	npc.sayText = text
	npc.bubbleLabel.Text = text or ""
	npc.bubble.Enabled = text ~= nil and text ~= ""
end

-- Hired crew are VISIBLE (Trash pattern; was passive-only: ambient
-- CrewPainter/Mixer existed but hires never appeared). One rig per
-- worker id server-wide (first owner); fire/leave frees it. Spots
-- are post-hubcompact coords flanking the demo wall / by the mixer
-- barrel, clear of spawn corridors. Wage/net unchanged.
do
	local workerRigs = {} -- id -> {entry=, owner=}
	local SPOTS = { w1 = { 30, 35.4, 0 }, w2 = { 44, 35.4, 0 },
		w3 = { 47, -23.5, 140 } }
	local LOOKS = { w1 = { 2, 2, Color3.fromRGB(44, 92, 104) },
		w2 = { 3, 5, Color3.fromRGB(164, 52, 42) },
		w3 = { 1, 3, Color3.fromRGB(232, 150, 40) } }
	function CONFIG.refreshWorkerRigs(player)
		local d = playerData[player]; if not d then return end
		for _, def in ipairs(CONFIG.WORKERS) do
			local w = d.workers and d.workers[def.id]
			local hired = w and w.hired
			local rig = workerRigs[def.id]
			if hired and not rig then
				local s, lk = SPOTS[def.id], LOOKS[def.id]
				local e = makePerson(worldRoot,
					Vector3.new(s[1], 0, s[2]), s[3], {
					name = "HiredWorker_" .. def.id,
					skin = SKIN_TONES[lk[1]], hair = HAIR_TONES[lk[2]],
					shirt = lk[3], apron = Color3.fromRGB(238, 226, 196),
					cap = Color3.fromRGB(212, 172, 84), role = "hiredCrew",
					say = def.name .. " -- " .. (w.role or def.best) .. " duty!",
				})
				workerRigs[def.id] = { entry = e, owner = player }
			elseif hired and rig and rig.owner == player and rig.entry then
				rig.entry.say = def.name .. " -- " .. (w.role or def.best) .. " duty!" -- ASSIGN updates bubble
			elseif not hired and rig and rig.owner == player then
				for i, n in ipairs(npcs) do
					if n == rig.entry then table.remove(npcs, i) break end
				end
				if rig.entry.model then rig.entry.model:Destroy() end
				workerRigs[def.id] = nil
				-- rehome: another player still has this hire -- rig must not vanish for them
				for other, od in pairs(playerData) do
					if other ~= player and od.workers and od.workers[def.id]
						and od.workers[def.id].hired then
						CONFIG.refreshWorkerRigs(other) break
					end
				end
			end
		end
	end
end
local function poseNpc(npc, t, pose)
	pose = pose or {}
	local sway = math.sin(t * 1.4 + npc.phase) * 0.03
	local bob = pose.celebrate and math.abs(math.sin(t * 7 + npc.phase)) * 0.32
		or math.sin(t * 1.8 + npc.phase) * 0.04
	local base = npc.base * CFrame.new(0, bob, 0) * CFrame.Angles(0, sway, sway * 0.6)
	npc.torso.CFrame = base * CFrame.new(0, 4.05, 0)
	npc.head.CFrame = base * CFrame.new(0, 6.15, 0)
		* CFrame.Angles(0, math.sin(t * 0.45 + npc.phase) * 0.3, 0)
	for _, sx in ipairs({ -1, 1 }) do
		local arm = npc.arms[sx]
		local angX, angZ = math.sin(t * 1.6 + npc.phase) * 0.08, sx * 0.1
		if pose.celebrate then
			angX, angZ = -2.9, sx * (0.5 + math.sin(t * 7 + npc.phase) * 0.25)
		elseif pose.thumbsUp and sx == 1 then
			angX, angZ = -1.5, 0.25
		elseif pose.handsOnHips then
			angX, angZ = 0.25, sx * 0.85
		elseif pose.armsCrossed then
			angX, angZ = -0.85, -sx * 0.55
		elseif pose.wave and sx == 1 then
			angX, angZ = -2.85, 0.35 + math.sin(t * 9) * 0.4
		elseif pose.work and sx == 1 then -- CREW-A rolling / stirring arm
			angX, angZ = pose.workAng or -1.25, 0.12
		elseif pose.work then -- off hand holds tray / steadies the can
			angX, angZ = -0.85, -0.3
		end
		local shoulder = base * CFrame.new(sx * 1.28, 5.15, 0)
			* CFrame.Angles(angX, 0, angZ)
		arm.upper.CFrame = shoulder * CFrame.new(0, -0.65, 0)
		arm.fore.CFrame = shoulder * CFrame.new(0, -1.95, 0)
			* CFrame.Angles(pose.armsCrossed and -0.5 or -0.18, 0, 0)
		arm.hand.CFrame = shoulder * CFrame.new(0, -2.8, -0.15)
	end
	-- legs: walk swing or planted
	for _, sx in ipairs({ -1, 1 }) do
		local leg = npc.legs[sx]
		if pose.walk then
			local swing = math.sin(t * 7 + npc.phase) * 0.55 * sx
			local hip = base * CFrame.new(sx * 0.46, 2.8, 0) * CFrame.Angles(swing, 0, 0)
			leg.thigh.CFrame = hip * CFrame.new(0, -0.75, 0)
			leg.shin.CFrame = hip * CFrame.new(0, -1.95, 0.1) * CFrame.Angles(math.max(0, -swing) * 0.7, 0, 0)
			leg.shoe.CFrame = hip * CFrame.new(0, -2.62, -0.18)
		else
			leg.thigh.CFrame = base * CFrame.new(sx * 0.46, 2.05, 0)
			leg.shin.CFrame = base * CFrame.new(sx * 0.46, 0.85, 0)
			leg.shoe.CFrame = base * CFrame.new(sx * 0.46, 0.21, -0.18)
		end
	end
end

local HOMEOWNER_LOOKS = {
	{ shirt = Color3.fromRGB(196, 110, 76), longHair = true, scarf = Color3.fromRGB(214, 120, 150) },
	{ shirt = Color3.fromRGB(92, 118, 148), cap = Color3.fromRGB(62, 66, 72), shorts = true },
	{ shirt = Color3.fromRGB(128, 152, 120), glasses = true, bun = true },
	{ shirt = Color3.fromRGB(232, 196, 104), cap = color3("brick_red"), vest = true },
}
-- WAVE2 homeowner personality lines by job type: {near, 30%, 65%, 90%}
local HOMEOWNER_LINES = {
	quick_fence = { "Mind the roses along the fence!", "Boards are waking up...", "That fence glows now.", "Best fence on the street!" },
	quick_shed = { "Tools are inside -- mind the door.", "Shed's looking loved again.", "Garden's jealous of the shed now.", "Prettiest shed in the county!" },
	quick_room = { "Drop cloths down, please!", "Room feels bigger already.", "That wall color sings.", "Magazine-worthy. Truly." },
	quick_garage = { "Car's out -- door's all yours.", "Curb appeal, incoming.", "Neighbors slowed down to look.", "House looks brand new from the street!" },
	maple_house = { "Mind the trim lines, please!", "Maple Street's waking up...", "Oh, it's coming alive!", "That color is perfect!" },
	teal_cottage = { "Cottage charm, handle with care.", "Teal's deepening beautifully.", "Storybook. Just storybook.", "The cottage of my dreams, again!" },
	navy_farmhouse = { "Mind the porch boards.", "Farmhouse pride, returning.", "Navy against the fields -- wow.", "Granddad would be proud." },
}
spawnHomeowner = function(player, inst)
	local look = HOMEOWNER_LOOKS[(#inst.job.id + inst.slot) % #HOMEOWNER_LOOKS + 1]
	local pos = Vector3.new(inst.signPos.X + 6, 0, inst.signPos.Z + 3)
	makePerson(inst.folder, pos, 180, {
		name = "Homeowner", inst = inst, owner = player,
		skin = SKIN_TONES[(inst.slot % #SKIN_TONES) + 1],
		hair = HAIR_TONES[(inst.slot % #HAIR_TONES) + 1],
		shirt = look.shirt, cap = look.cap, glasses = look.glasses,
		longHair = look.longHair, scarf = look.scarf, shorts = look.shorts,
		bun = look.bun, vest = look.vest,
	})
end

task.spawn(function()
	while true do
		task.wait(0.12)
		local t = os.clock()
		for i = #npcs, 1, -1 do
			local npc = npcs[i]
			if not npc.model.Parent then
				table.remove(npcs, i)
			else
				local pose = {}
				local nearDist = 1e9
				for _, p in ipairs(Players:GetPlayers()) do
					local root = p.Character
						and p.Character:FindFirstChild("HumanoidRootPart")
					if root then
						local d = (root.Position - npc.pos).Magnitude
						if d < nearDist then nearDist = d end
					end
				end
			if npc.role == "crewPainter" or npc.role == "crewMixer"
				or npc.role == "hiredCrew" then
				-- CREW-A visible workers doing the verb at the hub
					pose = { work = true, workAng = -1.25 + math.sin(t * 2.2 + npc.phase) * 0.55 }
					npcSay(npc, nearDist < 30 and npc.say or nil)
					if npc.role == "crewPainter" and CONFIG.crewRoller then
						local strokeY = 4.7 + math.sin(t * 2.2 + npc.phase) * 2.0
						CONFIG.crewRoller.sleeve.CFrame = CFrame.new(38.3, strokeY, 33.05)
							* CFrame.Angles(0, 0, math.pi / 2)
						CONFIG.crewRoller.handle.CFrame = CFrame.lookAt(
							Vector3.new(38.3, strokeY - 0.9, 33.7),
							Vector3.new(38.3, strokeY, 33.05)) * CFrame.Angles(math.pi / 2, 0, 0)
						local stripe = CONFIG.crewRoller.stripe
						stripe.Size = Vector3.new(2.45, math.max(strokeY - 0.4, 0.4), 0.12)
						stripe.CFrame = CFrame.new(38.3, 0.5 + math.max(strokeY - 0.4, 0.4) / 2, 32.78)
					elseif npc.role == "crewMixer" and CONFIG.crewStir then
						local a = t * 2.6 + npc.phase
						CONFIG.crewStir.CFrame = CFrame.new(42.8 + math.cos(a) * 0.55, 3.1, -26.6 + math.sin(a) * 0.55)
							* CFrame.Angles(math.cos(a) * 0.35, 0, math.sin(a) * 0.35)
					end
				elseif npc.inst then
				local pct = jobPct(npc.inst)
					if pct >= 90 then pose = { celebrate = true }
					elseif pct >= 65 then pose = { thumbsUp = true }
					elseif pct >= 30 then pose = { handsOnHips = true }
					else pose = { armsCrossed = true } end
					local owner = npc.inst.owner or npc.owner -- co-op promotion retargets
					local root = owner and owner.Character
						and owner.Character:FindFirstChild("HumanoidRootPart")
					local band = pct >= 90 and 3 or pct >= 65 and 2 or pct >= 30 and 1 or 0
					if band > npc.band and root then
						-- inspect walk: out toward the work and back
						npc.inspectFrom = npc.homeBase.Position
						local dir = root.Position - npc.inspectFrom
						dir = Vector3.new(dir.X, 0, dir.Z)
						if dir.Magnitude > 1 then dir = dir.Unit end
						npc.inspectTo = npc.inspectFrom + dir * 7
						npc.inspectUntil = t + 6
					end
					npc.band = band
					if t < npc.inspectUntil and npc.inspectTo then
						local k = 1 - (npc.inspectUntil - t) / 6
						local tri = k < 0.5 and k * 2 or (1 - k) * 2
						local pos = npc.inspectFrom:Lerp(npc.inspectTo, tri)
						local yaw = math.deg(math.atan2(-(npc.inspectTo.X - npc.inspectFrom.X),
							-(npc.inspectTo.Z - npc.inspectFrom.Z))) + (k >= 0.5 and 180 or 0)
						npc.base = CFrame.new(pos) * CFrame.Angles(0, math.rad(yaw), 0)
						npc.pos = pos
						pose = { walk = true, celebrate = band >= 3 and k >= 0.5 }
					elseif npc.base ~= npc.homeBase then
						npc.base = npc.homeBase
						npc.pos = npc.homeBase.Position
					end
					if root and (root.Position - npc.pos).Magnitude < 15 and pct < 30 then
						pose = { wave = true }
					end
					-- WAVE2 personality + reaction timing: line by job
					-- type, held a beat after band change (no flicker).
					local pers = HOMEOWNER_LINES[npc.inst.job.id] or HOMEOWNER_LINES.maple_house
					local lineIdx = pct >= 90 and 4 or pct >= 65 and 3 or pct >= 30 and 2
						or nearDist < 18 and 1 or 0
					if npc.lineIdx ~= lineIdx then npc.lineIdx, npc.lineAt = lineIdx, t + 0.8 end
					if nearDist < 40 and t >= (npc.lineAt or 0) then
						npcSay(npc, lineIdx > 0 and pers[lineIdx] or nil)
					elseif nearDist >= 40 then npcSay(npc, nil) end
				elseif npc.path then
					-- hub walker: ping-pong between two points
					local a, b = npc.path[1], npc.path[2]
					local len = (b - a).Magnitude
				-- round 8 schedule: walkers slow at dusk/night
				npc.pathDist = (npc.pathDist or npc.pathT)
					+ 0.12 * 4.2 * select(2, CONFIG.npcPhase())
				local cycle = npc.pathDist % (len * 2)
					local k = cycle < len and cycle / len or 2 - cycle / len
					local pos = a:Lerp(b, k)
					local dir = cycle < len and (b - a) or (a - b)
					local yaw = math.deg(math.atan2(-dir.X, -dir.Z))
					npc.base = CFrame.new(pos) * CFrame.Angles(0, math.rad(yaw), 0)
					npc.pos = pos
					pose = { walk = true }
					npcSay(npc, nearDist < 14 and npc.say or nil)
				else
					if nearDist < 20 then pose = { wave = true } end
					-- WAVE2 hub pair conversation: shopkeeper + customer
					-- trade lines on a slow cycle when a player is near;
					-- other hub NPCs keep their single greeting.
					if (npc.role == "shopkeeper" or npc.role == "customer") and nearDist < 30 then
						local step = math.floor(t / 4.5) % 4
						local pair = {
							{ "Sage or slate blue today?", "Sage. Definitely sage." },
							{ "Roller or brush for trim?", "Brush. Slow and crisp." },
							{ "Tape bonus is real money.", "Tape first, always." },
							{ "Crew Chief takes forty jobs.", "Forty?! Better get rolling." },
						}
						npcSay(npc, pair[step + 1][npc.role == "customer" and 1 or 2])
					else
						npcSay(npc, nearDist < 22 and npc.say or nil)
					end
				end
				-- perf: far NPCs skip posing entirely
				if nearDist < 90 or npc.path then poseNpc(npc, t, pose) end
			end
		end
	end
end)

---------------------------------------------------------------- DRIVEABLE VAN (round 5)
-- Detailed panel van in the truck yard (the two box trucks stay parked
-- dressing). Cab interior, sliding-door rail, roof ladder rack, paint
-- livery stripes + sign, wheel arches, lights, mirrors, mudflaps.
local function buildPaintVan(parent, x, z, yawDeg)
	local m = model(parent, "PaintVan")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local bodyC = Color3.fromRGB(242, 242, 238)
	local accent = color3("teal")
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, rx, ry, rz, o)
		return LP(m, base, lx, ly, lz, sx, sy, sz, col, mat, rx or 0, ry or 0, rz or 0, o)
	end
	-- cargo box + roof + rear doors with windows/handles/hinges
	lb(0, 4.6, -2.6, 6.6, 6.4, 11.5, bodyC, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanBox", collide = true, shadow = true })
	lb(0, 7.95, -2.6, 6.9, 0.35, 11.9, accent, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanRoof", shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		lb(sx * 1.62, 4.6, -8.42, 3.1, 6.0, 0.22, Color3.fromRGB(232, 232, 228),
			Enum.Material.Metal, 0, 0, 0, { name = "VanRearDoor", query = false })
		lb(sx * 1.62, 6.2, -8.56, 2.2, 1.7, 0.14, C.glass, Enum.Material.Glass,
			0, 0, 0, { name = "VanRearGlass", refl = 0.55, query = false })
		lb(sx * 0.35, 4.4, -8.6, 0.28, 1.1, 0.18, C.black, Enum.Material.Metal,
			0, 0, 0, { query = false })
		lb(sx * 3.32, 3.1, -2.6, 0.14, 1.5, 11.0, accent, Enum.Material.Metal,
			0, 0, 0, { name = "VanStripe", query = false, refl = 0.15 })
		lb(sx * 3.32, 4.15, -2.6, 0.14, 0.35, 11.0, color3("butter"),
			Enum.Material.Metal, 0, 0, 0, { query = false })
		-- sliding door outline + rail (passenger side reads as a door)
		lb(sx * 3.34, 4.3, 1.6, 0.12, 5.4, 3.4, Color3.fromRGB(226, 226, 222),
			Enum.Material.Metal, 0, 0, 0, { name = "VanSlideDoor", query = false })
		lb(sx * 3.36, 5.6, -0.6, 0.1, 0.22, 7.6, C.black, Enum.Material.Metal,
			0, 0, 0, { query = false })
		lb(sx * 3.38, 4.6, 2.9, 0.12, 0.3, 1.1, C.black, Enum.Material.Metal,
			0, 0, 0, { query = false })
	end
	-- side livery sign (moves with the van)
	for _, sx in ipairs({ -1, 1 }) do
		local board = lb(sx * 3.42, 6.1, -3.4, 0.16, 2.0, 6.4, accent,
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "VanSign", query = false })
		local gui = Instance.new("SurfaceGui")
		gui.Face = sx > 0 and Enum.NormalId.Right or Enum.NormalId.Left
		gui.CanvasSize = Vector2.new(320, 100); gui.Parent = board
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 0.62); t.BackgroundTransparency = 1
		t.Text = "TRUECOAT"; t.TextColor3 = C.white
		t.Font = Enum.Font.GothamBold; t.TextScaled = true; t.Parent = gui
		local s2 = t:Clone(); s2.Position = UDim2.fromScale(0, 0.62)
		s2.Size = UDim2.fromScale(1, 0.38); s2.Text = "PAINTING CO."
		s2.Font = Enum.Font.Gotham; s2.Parent = gui
	end
	-- cab: chassis sill, raked solid glass, hood wedge, grille.
	-- CrewA: fabric seats/dash/steering disc behind solid glass
	-- removed (invisible, parked decor); parts reinvested in
	-- exterior functional detail below (wipers/hinges/markers).
	lb(0, 1.5, 5.6, 6.4, 0.5, 5.6, C.black, Enum.Material.Rubber, 0, 0, 0,
		{ name = "VanCabFloor", collide = true })
	lb(0, 5.6, 3.15, 6.5, 5.2, 0.5, bodyC, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanCabBack", collide = true, shadow = true })
	lb(0, 7.6, 5.4, 6.5, 0.4, 5.2, bodyC, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanCabRoof", shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		lb(sx * 3.15, 5.4, 5.5, 0.4, 4.2, 4.6, bodyC, Enum.Material.Metal,
			0, 0, 0, { name = "VanDoor", collide = true, shadow = true })
		lb(sx * 3.38, 6.2, 5.9, 0.14, 2.0, 3.2, C.glass, Enum.Material.Glass,
			0, 0, 0, { name = "VanDoorGlass", refl = 0.55, query = false })
		lb(sx * 3.4, 4.7, 7.2, 0.14, 0.3, 1.1, C.black, Enum.Material.Metal,
			0, 0, 0, { query = false })
		lb(sx * 3.75, 6.3, 7.6, 0.28, 1.5, 0.95, C.black, Enum.Material.Metal,
			0, 0, 0, { name = "VanMirror", query = false })
		lb(sx * 2.45, 3.35, 9.55, 1.35, 0.95, 0.3, Color3.fromRGB(246, 238, 205),
			Enum.Material.Glass, 0, 0, 0, { name = "VanHeadlamp", query = false })
		lb(sx * 2.45, 2.35, 9.55, 1.35, 0.5, 0.3, Color3.fromRGB(232, 150, 40),
			Enum.Material.Glass, 0, 0, 0, { query = false })
		lb(sx * 2.9, 2.2, -8.55, 0.9, 1.3, 0.22, Color3.fromRGB(190, 50, 44),
			Enum.Material.Glass, 0, 0, 0, { name = "VanTailLamp", query = false })
	end
	lb(0, 6.15, 7.95, 5.9, 2.5, 0.25, C.glass, Enum.Material.Glass, -16, 0, 0,
		{ name = "VanWindshield", refl = 0.55, query = false })
	lb(0, 3.6, 8.9, 6.2, 2.2, 2.0, bodyC, Enum.Material.Metal, -14, 0, 0,
		{ name = "VanHood", wedge = true, shadow = true })
	lb(0, 2.7, 9.6, 4.8, 1.2, 0.3, C.black, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanGrille", query = false })
	lb(0, 1.55, 9.75, 6.7, 1.0, 0.7, C.metal, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanBumper", collide = true })
	lb(0, 1.55, -8.7, 6.7, 1.0, 0.6, C.metal, Enum.Material.Metal, 0, 0, 0,
		{ name = "VanRearBumper", collide = true })
	-- roof ladder rack + ladder + paint-can crate visible at rear step
	for _, sx in ipairs({ -1.7, 1.7 }) do
		lb(sx, 8.45, -2.6, 0.28, 0.35, 10.5, C.metal, Enum.Material.Metal,
			0, 0, 0, { query = false })
	end
	for i = 0, 6 do
		lb(0, 8.45, -7.4 + i * 1.6, 3.7, 0.22, 0.28, C.metal,
			Enum.Material.Metal, 0, 0, 0, { query = false })
	end
	-- wheels, hubcaps, arches, mudflaps
	for _, wz in ipairs({ 6.9, -5.9 }) do
		for _, sx in ipairs({ -1, 1 }) do
			P(m, Vector3.new(1.15, 3.2, 3.2),
				base * CFrame.new(sx * 3.05, 1.6, wz),
				C.black, Enum.Material.Rubber,
				{ name = wz > 0 and "VanWheelF" or "VanWheelR",
					shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			P(m, Vector3.new(0.3, 1.55, 1.55),
				base * CFrame.new(sx * 3.68, 1.6, wz),
				C.metal, Enum.Material.Metal,
				{ name = wz > 0 and "VanHubF" or "VanHubR",
					shape = Enum.PartType.Cylinder, query = false })
			lb(sx * 3.3, 3.35, wz, 0.25, 0.7, 4.1, C.black, Enum.Material.Rubber,
				0, 0, 0, { name = "VanArch", query = false })
			lb(sx * 3.05, 1.1, wz - 2.0, 1.05, 2.0, 0.18, C.black,
				Enum.Material.Rubber, 0, 0, 0, { query = false })
		end
	end
	-- ROUND 6 livery wave: rainbow stripe segments + rear
	-- chevrons, exhaust, plate. CrewA exterior reinvestment of
	-- the removed cab interior: wipers on the solid windshield,
	-- door seams/hinges, side markers, rear-door hinges, rear
	-- step treads, roof-rack end caps, fuel cap. All on the
	-- vehicle skin, query=false, no sign/board added.
	for _, sx in ipairs({ -1, 1 }) do
		lb(sx * 1.5, 5.7, 8.28, 0.16, 2.0, 0.12, C.black,
			Enum.Material.Rubber, -16, 0, sx * 16, { name = "ExtWiper", query = false })
		lb(sx * 1.5, 4.85, 8.42, 0.12, 0.7, 0.1, C.metal,
			Enum.Material.Metal, -16, 0, sx * 16, { name = "ExtWiperArm", query = false })
		lb(sx * 3.4, 5.3, 3.35, 0.12, 4.0, 0.18, C.concreteDark,
			Enum.Material.Metal, 0, 0, 0, { name = "ExtDoorSeam", query = false })
		for _, hy in ipairs({ 4.0, 6.8 }) do
			lb(sx * 3.42, hy, 3.55, 0.16, 0.55, 0.34, C.metal,
				Enum.Material.Metal, 0, 0, 0, { name = "ExtDoorHinge", query = false })
			lb(sx * 3.05, hy - 0.8, -8.58, 0.55, 0.5, 0.16, C.metal,
				Enum.Material.Metal, 0, 0, 0, { name = "ExtRearHinge", query = false })
		end
		lb(sx * 3.42, 2.0, 7.9, 0.14, 0.42, 0.8, Color3.fromRGB(232, 150, 40),
			Enum.Material.Glass, 0, 0, 0, { name = "ExtMarkerF", query = false })
		lb(sx * 3.42, 2.0, -8.15, 0.14, 0.42, 0.8, Color3.fromRGB(190, 50, 44),
			Enum.Material.Glass, 0, 0, 0, { name = "ExtMarkerR", query = false })
	end
	for i = -1, 1 do -- cab roof marker lights + rear step treads
		lb(i * 1.6, 7.95, 7.85, 0.55, 0.32, 0.3, Color3.fromRGB(232, 150, 40),
			Enum.Material.Glass, 0, 0, 0, { name = "ExtRoofMarker", query = false })
		lb(i * 2.0, 2.12, -8.7, 1.6, 0.12, 0.55, C.black,
			Enum.Material.Rubber, 0, 0, 0, { name = "ExtStepTread", query = false })
	end
	for _, ez in ipairs({ 2.65, -7.85 }) do
		for _, sx in ipairs({ -1.7, 1.7 }) do
			lb(sx, 8.45, ez, 0.5, 0.5, 0.5, accent,
				Enum.Material.Metal, 0, 0, 0, { name = "ExtRackCap", query = false })
		end
	end
	P(m, Vector3.new(0.18, 0.95, 0.95), base * CFrame.new(-3.42, 5.8, -7.4),
		C.black, Enum.Material.Metal,
		{ name = "ExtFuelCap", shape = Enum.PartType.Cylinder, query = false })
	-- CrewA modeled detail (the one for this crew): paint-can
	-- crate + roller-pole rack on the rear step, clear of the
	-- rear doors' swing and of every walk corridor (on-vehicle).
	for _, cx2 in ipairs({ -2.75, -1.05 }) do -- crate side slats
		for i = 0, 2 do
			lb(cx2, 2.55 + i * 0.55, -8.95, 0.16, 0.38, 1.5, C.woodDark,
				Enum.Material.WoodPlanks, 0, 0, 0, { name = "ExtCrateSlat", query = false })
		end
	end
	for i = 0, 2 do -- crate front slats + base
		lb(-1.9, 2.55 + i * 0.55, -9.72, 1.85, 0.38, 0.16, C.wood,
			Enum.Material.WoodPlanks, 0, 0, 0, { name = "ExtCrateSlat", query = false })
	end
	lb(-1.9, 2.22, -8.95, 1.9, 0.16, 1.6, C.woodDark,
		Enum.Material.WoodPlanks, 0, 0, 0, { name = "ExtCrateBase", query = false })
	for i, cid in ipairs({ "sage", "butter", "brick_red" }) do -- cans in crate
		local canX = -2.45 + (i - 1) * 0.58
		P(m, Vector3.new(0.85, 0.52, 0.52), base * CFrame.new(canX, 3.05, -8.95),
			C.metal, Enum.Material.Metal,
			{ name = "ExtCrateCan", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.12, 0.46, 0.46), base * CFrame.new(canX, 3.52, -8.95),
			color3(cid), Enum.Material.SmoothPlastic,
			{ name = "ExtCrateCanLid", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
	end
	for _, px2 in ipairs({ 1.55, 2.45 }) do -- roller poles racked upright
		P(m, Vector3.new(3.6, 0.2, 0.2), base * CFrame.new(px2, 3.9, -8.95),
			C.metal, Enum.Material.Metal,
			{ name = "ExtRollerPole", shape = Enum.PartType.Cylinder, query = false })
		lb(px2, 5.85, -8.95, 0.95, 0.5, 0.5, Color3.fromRGB(255, 244, 230),
			Enum.Material.Fabric, 0, 0, 0, { name = "ExtRollerHead", query = false })
		lb(px2, 2.3, -8.95, 0.5, 0.35, 0.5, C.black,
			Enum.Material.Rubber, 0, 0, 0, { name = "ExtPoleFoot", query = false })
	end
	lb(2.0, 4.6, -8.95, 1.5, 0.22, 0.3, accent,
		Enum.Material.Metal, 0, 0, 0, { name = "ExtPoleClamp", query = false })
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 5 do -- rainbow livery segments under the sign
			lb(sx * 3.36, 4.62, -6.4 + i * 1.55, 0.12, 0.42, 1.42,
				color3(PALETTE[(i * 2 + (sx > 0 and 1 or 0)) % #PALETTE + 1].id),
				Enum.Material.Metal, 0, 0, 0, { name = "R6LiveryStripe", query = false, refl = 0.12 })
		end
		lb(sx * 1.7, 1.85, -8.78, 2.7, 0.55, 0.12, Color3.fromRGB(232, 150, 40),
			Enum.Material.SmoothPlastic, 0, 0, sx * 24, { name = "R6RearChevron", query = false })
	end
	lb(0, 1.62, -8.92, 2.1, 0.62, 0.1, C.white, Enum.Material.SmoothPlastic,
		0, 0, 0, { name = "R6Plate", query = false })
	P(m, Vector3.new(2.4, 0.5, 0.5),
		base * CFrame.new(2.3, 0.85, -8.9) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal,
		{ name = "R6Exhaust", shape = Enum.PartType.Cylinder, query = false })
	return m
end
local sendState = sendStateRef
-- ROUND 5 driveable vehicle (PW v9 truck pattern): server-authoritative
-- KINEMATIC arcade driving, deliberately not a physics VehicleSeat --
-- every world part is anchored and the hub is flat, so Heartbeat moves
-- the anchored model on a capped-speed bicycle model. No flipping, no
-- falling through slabs, headless-harness verifiable (enter ->
-- DriveInput -> displacement -> exit). Driver HRP anchored in the seat
-- and re-seated every step; exit unanchors beside the vehicle.
-- Collision = overlap query vs collidable scenery (low curbs/pads pass
-- under, cones knock-through, NPCs/players block). Bounds clamp inside
-- the hub so it can never reach a private site or break teleports.
do
	local KNOCK_THROUGH = { WorkCone = true, TrafficCone = true, Cone = true }
	local function originCF(e)
		return CFrame.new(e.pos) * CFrame.Angles(0, e.yaw, 0)
			* CFrame.Angles(e.pitch or 0, 0, e.roll or 0)
	end
	local function applyTransform(e)
		local origin = originCF(e)
		for _, rec in ipairs(e.parts) do
			if rec.part.Parent then rec.part.CFrame = origin * rec.localCF end
		end
		for _, rec in ipairs(e.wheels) do
			if rec.part.Parent then
				rec.part.CFrame = origin * rec.localCF
					* CFrame.Angles(0, rec.front and -(e.steerVis or 0) or 0, 0)
					* CFrame.Angles(e.spin or 0, 0, 0)
			end
		end
		for _, occ in ipairs({ { e.driver, e.seat }, { e.passenger, e.passengerSeat } }) do
			local who, seatPos = occ[1], occ[2]
			local root = who and seatPos and who.Character
				and who.Character:FindFirstChild("HumanoidRootPart")
			if root then
				root.CFrame = origin * CFrame.new(seatPos.X, seatPos.Y, seatPos.Z)
					* CFrame.Angles(0, e.seatYaw, 0)
			end
		end
	end
	VEH.applyTransform = applyTransform
	-- Headless stub returns {} (no physics): harness displacement is
	-- unobstructed and audits the drive corridor geometrically.
	local function blockedAt(e, pos, yaw, sizeOverride)
		local ok, parts = pcall(function()
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local excl = { e.model }
			if e.driver and e.driver.Character then
				table.insert(excl, e.driver.Character)
			end
			if e.passenger and e.passenger.Character then
				table.insert(excl, e.passenger.Character)
			end
			params.FilterDescendantsInstances = excl
			pcall(function() params.RespectCanCollide = true end)
			local cf = CFrame.new(pos.X, 3, pos.Z) * CFrame.Angles(0, yaw, 0)
			return Workspace:GetPartBoundsInBox(cf,
				sizeOverride or Vector3.new(e.halfX * 2, 6, e.halfZ * 2), params)
		end)
		if not ok or type(parts) ~= "table" then return false end
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and not KNOCK_THROUGH[part.Name]
				and (part.Transparency or 0) < 0.55 then
				local top = part.Position.Y + part.Size.Y / 2
				local bottom = part.Position.Y - part.Size.Y / 2
				if top > 1.7 and bottom < 8.4 then
					if part.CanCollide then return true end
					local node, depth = part.Parent, 0
					while node and depth < 4 do
						local nm = node.Name or ""
						if string.sub(nm, 1, 4) == "NPC_" or nm == "NPC"
							or nm == "Person" or nm == "Customer"
							or nm == "Shopkeeper" or nm == "Walker"
							or nm == "Homeowner" then
							return true -- never drive through people
						end
						node, depth = node.Parent, depth + 1
					end
				end
			end
		end
		return false
	end
	VEH.blockedAt = blockedAt
	-- ROUND 6: passenger + auto-return, both flag-gated. Attribute
	-- override wins so a playtest can flip without editing CONFIG.
	local function vehFlag(name, fallback)
		local o = Workspace:GetAttribute(name)
		if type(o) == "boolean" then return o end
		return fallback == true
	end
	local function passengerEnabled(e)
		return vehFlag("VehiclePassenger", e.passengerEnabled)
	end
	local function autoReturnEnabled(e)
		return vehFlag("VehicleAutoReturn", e.autoReturnEnabled)
	end
	local function promptText(e)
		-- Parked decoration: prompts (never created now) would only
		-- ever read as parked, never drive/ride.
		if e.prompt then
			e.prompt.ActionText = "Parked " .. e.kind
			e.prompt.ObjectText = e.label .. " - parked decoration"
		end
		if e.passengerPrompt then
			e.passengerPrompt.ActionText = "Parked " .. e.kind
			e.passengerPrompt.ObjectText = e.label .. " - parked decoration"
		end
	end
	function VEH.register(model, pos, yaw, opts)
		-- Bobby Jan 1: vehicles are decorative parked assets only.
		-- Registration disabled: no seat/prompt/drive path can be created.
		do return nil end -- (dead code below kept for reference)
		opts = opts or {}
		local e = {
			model = model, pos = Vector3.new(pos.X, 0, pos.Z), yaw = yaw,
			homePos = Vector3.new(pos.X, 0, pos.Z), homeYaw = yaw,
			speed = 0, steerVis = 0, spin = 0, pitch = 0, roll = 0,
			throttle = 0, steer = 0, brake = false, driver = nil,
			bounds = opts.bounds, kind = opts.kind or "vehicle",
			label = opts.label or "Vehicle",
			seat = opts.seat or Vector3.new(0, 4, 0),
			seatYaw = opts.seatYaw or math.pi,
			fwdOff = opts.fwdOff or 0,
			halfX = opts.halfX or 3, halfZ = opts.halfZ or 6,
			maxF = opts.maxF or 32, maxR = opts.maxR or 12,
			accel = opts.accel or 24, turn = opts.turn or 1.0,
			wheelNames = opts.wheelNames or {},
			passenger = nil, passengerSeat = opts.passengerSeat,
			passengerEnabled = opts.passengerEnabled,
			autoReturnEnabled = opts.autoReturnEnabled,
			autoReturnSeconds = opts.autoReturnSeconds or 90,
			emptySince = nil,
			canEnter = opts.canEnter, onEnter = opts.onEnter,
			onExit = opts.onExit, onStep = opts.onStep,
			extra = opts.extra,
			parts = {}, wheels = {}, lastInputAt = 0, stateAcc = 0,
			blockedToastAt = 0,
		}
		local inv = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0)):Inverse()
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") then
				local localCF = inv * part.CFrame
				if e.wheelNames[part.Name] then
					table.insert(e.wheels, { part = part, localCF = localCF,
						front = e.wheelNames[part.Name] == "front"
							or (e.wheelNames[part.Name] == true
								and localCF.Position.Z > 0) })
				else
					table.insert(e.parts, { part = part, localCF = localCF })
				end
			end
		end
		local anchorLocal = opts.anchor or Vector3.new(-(e.halfX + 1), 3, 0)
		local anchor = P(model, Vector3.new(1, 1, 1),
			CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
				* CFrame.new(anchorLocal.X, anchorLocal.Y, anchorLocal.Z),
			C.white, Enum.Material.SmoothPlastic,
			{ name = "VehiclePromptAnchor", transp = 1, query = false })
		table.insert(e.parts, { part = anchor, localCF = CFrame.new(
			anchorLocal.X, anchorLocal.Y, anchorLocal.Z) })
		e.anchor = anchor
		e.prompt = addPrompt(anchor, "Parked " .. e.kind,
			e.label .. " - parked decoration",
			function(player) VEH.toggle(player, e) end, 0.45)
		if e.passengerSeat then
			local pLocal = opts.passengerAnchor or Vector3.new(e.halfX + 1, 3, 0)
			local pAnchor = P(model, Vector3.new(1, 1, 1),
				CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
					* CFrame.new(pLocal.X, pLocal.Y, pLocal.Z),
				C.white, Enum.Material.SmoothPlastic,
				{ name = "PassengerPromptAnchor", transp = 1, query = false })
			table.insert(e.parts, { part = pAnchor, localCF = CFrame.new(
				pLocal.X, pLocal.Y, pLocal.Z) })
			e.passengerAnchorPart = pAnchor
			e.passengerPrompt = addPrompt(pAnchor, "Parked " .. e.kind,
				e.label .. " - parked decoration",
				function(player) VEH.togglePassenger(player, e) end, 0.45)
		end
		promptText(e)
		pcall(function() model:SetAttribute("DriveableVehicle", true) end)
		table.insert(VEH.list, e)
		return e
	end
	function VEH.enter(player, e)
		do return false end -- parked decoration only: entry hard-disabled, no seat/prompt/HUD
		if e.dead or not e.model or not e.model.Parent then return false end
		if VEH.byPlayer[player] then
			if toast then toast(player, "Vehicles are parked decoration -- head there on foot.") end
			return false
		end
		if e.driver then
			if toast then toast(player, e.driver.Name .. " is beside that parked " .. e.kind .. ".") end
			return false
		end
		if e.canEnter and not e.canEnter(player, e) then return false end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - e.pos).Magnitude > 20 then
			if toast then toast(player, "The " .. e.kind .. " is parked decoration -- walk on past it.") end
			return false
		end
		if math.abs(e.speed) > 2 then
			if toast then toast(player, "The " .. e.kind .. " is parked decoration.") end
			return false
		end
		e.driver = player
		e.emptySince = nil
		VEH.byPlayer[player] = e
		e.throttle, e.steer, e.brake = 0, 0, false
		e.lastInputAt = os.clock()
		pcall(function() hum:UnequipTools() end)
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			e.diedConn = hum.Died:Connect(function()
				VEH.exit(player, false, true)
			end)
		end
		promptText(e)
		applyTransform(e)
		if toast then
			toast(player, "Parked decoration -- the " .. e.kind .. " stays in its bay. Walk to your job.")
		end
		if e.onEnter then e.onEnter(player, e) end
		if sendState then sendState(player) end
		return true
	end
	function VEH.exit(player, place, force)
		local e = VEH.byPlayer[player]
		if not e then return false end
		if not force and math.abs(e.speed) > 6 then
			if toast then toast(player, "Parked decoration -- stepping out.") end
			return false
		end
		VEH.byPlayer[player] = nil
		if e.driver == player then e.driver = nil end
		if e.passenger == player then e.passenger = nil end
		if not e.driver and not e.passenger then e.emptySince = os.clock() end
		e.throttle, e.steer, e.brake = 0, 0, false
		if e.diedConn then
			pcall(function() e.diedConn:Disconnect() end)
			e.diedConn = nil
		end
		if e.passengerDiedConn and e.passenger == player then
			pcall(function() e.passengerDiedConn:Disconnect() end)
			e.passengerDiedConn = nil
		end
		promptText(e)
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root then root.Anchored = false end
		if hum then
			pcall(function() hum.Sit = false end)
			pcall(function() hum.AutoRotate = true end)
			pcall(function() hum.WalkSpeed = 16 end)
		end
		if place and root and hum and hum.Health > 0 then
			local cy, sy = math.cos(e.yaw), math.sin(e.yaw)
			local dx, dz = e.halfX + 2.2, e.halfZ + 2.2
			for _, off in ipairs({ { -dx, 0 }, { dx, 0 }, { 0, -dz }, { 0, dz } }) do
				local wx = e.pos.X + off[1] * cy + off[2] * sy
				local wz = e.pos.Z - off[1] * sy + off[2] * cy
				local b = e.bounds
				local inBounds = not b or (wx > b[1] + 1.5 and wx < b[3] - 1.5
					and wz > b[2] + 1.5 and wz < b[4] - 1.5)
				if inBounds and not blockedAt(e, Vector3.new(wx, 0, wz),
					e.yaw, Vector3.new(2.4, 5, 2.4)) then
					root.CFrame = CFrame.new(wx, 3.2, wz)
						* CFrame.Angles(0, e.yaw + math.pi, 0)
					pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
					pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
					break
				end
			end
		end
		applyTransform(e)
		if e.onExit then e.onExit(player, e) end
		if sendState then sendState(player) end
		return true
	end
	function VEH.enterPassenger(player, e)
		do return false end -- parked decoration only: passenger entry hard-disabled
		if e.dead or not e.model or not e.model.Parent then return false end
		if not passengerEnabled(e) then
			if toast then toast(player, "Parked decoration -- no passenger seat on this "
				.. e.kind .. " for now (CONFIG.Vehicle.PassengerEnabled).") end
			return false
		end
		if VEH.byPlayer[player] then
			if toast then toast(player, "Vehicles are parked decoration -- head there on foot.") end
			return false
		end
		if e.passenger then
			if toast then toast(player, e.passenger.Name .. " is already beside that parked vehicle.") end
			return false
		end
		if e.canEnter and not e.canEnter(player, e) then return false end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - e.pos).Magnitude > 20 then
			if toast then toast(player, "The " .. e.kind .. " is parked decoration -- walk on past it.") end
			return false
		end
		if math.abs(e.speed) > 2 then
			if toast then toast(player, "The " .. e.kind .. " is parked decoration.") end
			return false
		end
		e.passenger = player
		e.emptySince = nil
		VEH.byPlayer[player] = e
		pcall(function() hum:UnequipTools() end)
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			e.passengerDiedConn = hum.Died:Connect(function()
				VEH.exitPassenger(player, false, true)
			end)
		end
		promptText(e)
		applyTransform(e)
		if toast then
			toast(player, "Parked decoration -- walk to your job.")
		end
		if sendState then sendState(player) end
		if e.driver and sendState then sendState(e.driver) end
		return true
	end
	function VEH.exitPassenger(player, place, force)
		local e = VEH.byPlayer[player]
		if not e or e.passenger ~= player then return false end
		if not force and math.abs(e.speed) > 6 then
			if toast then toast(player, "Parked decoration -- stepping out.") end
			return false
		end
		if e.passengerDiedConn then
			pcall(function() e.passengerDiedConn:Disconnect() end)
			e.passengerDiedConn = nil
		end
		-- reuse driver-exit placement/unanchor, passenger-aware above
		local ok = VEH.exit(player, place, force)
		if ok and e.driver and sendState then sendState(e.driver) end
		return ok
	end
	function VEH.togglePassenger(player, e)
		if e and e.passenger == player then VEH.exit(player, true, true) end
		do return false end -- parked decoration: never enter; exit-cleanup only
		if e.passenger == player then
			VEH.exitPassenger(player, true, false)
		elseif e.driver == player then
			if toast then toast(player, "Parked decoration -- walk to your job.") end
		else
			VEH.enterPassenger(player, e)
		end
	end
	function VEH.toggle(player, e)
		if e and (e.driver == player or e.passenger == player) then VEH.exit(player, true, true) end
		do return false end -- parked decoration: never enter; exit-cleanup only
		if e.driver == player then
			VEH.exit(player, true, false)
		elseif e.driver then
			if toast then toast(player, e.driver.Name .. " is beside that parked " .. e.kind .. ".") end
		else
			VEH.enter(player, e)
		end
	end
	function VEH.stateFor(player)
		do return nil end -- parked decoration: no vehicle state, client drive HUD stays off
		local e = VEH.byPlayer[player] or VEH.list[1]
		if not e then return nil end
		local out = { x = e.pos.X, z = e.pos.Z, kind = e.kind,
			driving = e.driver == player,
			passenger = e.passenger == player,
			passengerName = e.passenger and e.passenger.Name or nil,
			driverName = e.driver and e.driver.Name or nil,
			passengerEnabled = passengerEnabled(e),
			autoReturnEnabled = autoReturnEnabled(e),
			autoReturnSeconds = e.autoReturnSeconds,
			homeX = e.homePos.X, homeZ = e.homePos.Z,
			speed = math.floor(math.abs(e.speed) * 10 + 0.5) / 10,
			yaw = e.yaw + e.fwdOff }
		if e.extra then
			local x = e.extra(player, e)
			if type(x) == "table" then
				for k, v in pairs(x) do out[k] = v end
			end
		end
		return out
	end
	local BRAKE, REV_ACCEL, DRAG = 52, 16, 9
	local function step(e, dt)
		if e.dead then return end
		if e.driver then
			local char = e.driver.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				VEH.exit(e.driver, false, true)
				return
			end
			if os.clock() - e.lastInputAt > 0.7 then
				e.throttle, e.steer, e.brake = 0, 0, false -- input died: coast
			end
		else
			e.throttle, e.steer, e.brake = 0, 0, false
		end
		local prevSpeed = e.speed
		if e.brake then
			local dec = BRAKE * dt
			e.speed = e.speed > 0 and math.max(0, e.speed - dec)
				or math.min(0, e.speed + dec)
		elseif e.throttle > 0 then
			local rate = e.speed < 0 and BRAKE or e.accel
			e.speed = math.min(e.maxF, e.speed + rate * e.throttle * dt)
		elseif e.throttle < 0 then
			if e.speed > 0.5 then
				e.speed = math.max(0, e.speed - BRAKE * -e.throttle * dt)
			else
				e.speed = math.max(-e.maxR,
					e.speed + REV_ACCEL * e.throttle * dt)
			end
		else
			local dec = DRAG * dt
			e.speed = e.speed > 0 and math.max(0, e.speed - dec)
				or math.min(0, e.speed + dec)
			if math.abs(e.speed) < 0.15 then e.speed = 0 end
		end
		local steerTarget = e.steer * 0.52
		e.steerVis += (steerTarget - e.steerVis) * math.clamp(dt * 8, 0, 1)
		if e.speed ~= 0 then
			local effSteer = e.steerVis / 0.52
			local turnFactor = math.clamp(math.abs(e.speed) / 9, 0, 1)
				* (1 - 0.42 * math.clamp(math.abs(e.speed) / e.maxF, 0, 1))
			local yawDelta = -effSteer * e.turn * turnFactor
				* (e.speed >= 0 and 1 or -1) * dt
			local candYaw = e.yaw + yawDelta
			local fa = candYaw + e.fwdOff
			local fwd = Vector3.new(math.sin(fa), 0, math.cos(fa))
			local candPos = e.pos + fwd * (e.speed * dt)
			local b = e.bounds
			if b then
				local hx = math.abs(math.sin(candYaw)) * e.halfZ
					+ math.abs(math.cos(candYaw)) * e.halfX + 0.4
				local hz = math.abs(math.cos(candYaw)) * e.halfZ
					+ math.abs(math.sin(candYaw)) * e.halfX + 0.4
				candPos = Vector3.new(
					math.clamp(candPos.X, b[1] + hx, b[3] - hx), 0,
					math.clamp(candPos.Z, b[2] + hz, b[4] - hz))
			end
			if not blockedAt(e, e.pos, e.yaw) and blockedAt(e, candPos, candYaw) then
				local oa = e.yaw + e.fwdOff
				local fwdOld = Vector3.new(math.sin(oa), 0, math.cos(oa))
				local slidePos = e.pos + fwdOld * (e.speed * dt)
				if b then
					slidePos = Vector3.new(
						math.clamp(slidePos.X, b[1] + 4, b[3] - 4), 0,
						math.clamp(slidePos.Z, b[2] + 4, b[4] - 4))
				end
				if not blockedAt(e, slidePos, e.yaw) then
					candPos, candYaw = slidePos, e.yaw
				elseif not blockedAt(e, e.pos, candYaw) then
					candPos = e.pos
					e.speed *= 0.55
				else
					candPos, candYaw = e.pos, e.yaw
					e.speed = 0
					if e.driver and toast
						and os.clock() - e.blockedToastAt > 4 then
						e.blockedToastAt = os.clock()
						toast(e.driver, "Parked decoration -- walk around it.")
					end
				end
			end
			local moved = (candPos - e.pos).Magnitude
				* (e.speed >= 0 and 1 or -1)
			e.pos, e.yaw = candPos, candYaw
			e.spin += moved / 1.4
		end
		local accel = (e.speed - prevSpeed) / math.max(dt, 0.001)
		local pitchT = math.clamp(-accel * 0.0009, -0.035, 0.035)
		local rollT = math.clamp((e.steerVis / 0.52)
			* math.clamp(math.abs(e.speed) / e.maxF, 0, 1) * 0.045,
			-0.05, 0.05)
		local blend = math.clamp(dt * 6, 0, 1)
		e.pitch += (pitchT - e.pitch) * blend
		e.roll += (rollT - e.roll) * blend
		applyTransform(e)
		if e.onStep then e.onStep(e, dt) end
		if e.passenger then
			local pchar = e.passenger.Character
			local proot = pchar and pchar:FindFirstChild("HumanoidRootPart")
			local phum = pchar and pchar:FindFirstChildOfClass("Humanoid")
			if not proot or not phum or phum.Health <= 0 then
				VEH.exitPassenger(e.passenger, false, true)
			end
		end
		if e.driver or e.passenger then
			e.stateAcc += dt
			if e.stateAcc >= 0.25 then
				e.stateAcc = 0
				if sendState and e.driver then sendState(e.driver) end
				if sendState and e.passenger then sendState(e.passenger) end
			end
		end
	end
	RunService.Heartbeat:Connect(function(dt)
		dt = tonumber(dt) or 0.016
		if dt <= 0 or dt ~= dt then dt = 0.016 end
		if dt > 0.25 then dt = 0.25 end
		local steps = math.max(1, math.ceil(dt / 0.034))
		local sub = dt / steps
		local snapshot = {}
		for _, e in ipairs(VEH.list) do table.insert(snapshot, e) end
		for _, e in ipairs(snapshot) do
			if e.driver or e.passenger or e.speed ~= 0 then
				for _ = 1, steps do step(e, sub) end
			elseif autoReturnEnabled(e) and e.emptySince
				and os.clock() - e.emptySince >= (e.autoReturnSeconds or 90)
				and (e.pos - e.homePos).Magnitude > 3 then
				-- ROUND 6 auto-return (flag OFF default): empty vehicle
				-- left away from home teleports back to its bay. Never
				-- with an occupant, never while rolling.
				e.pos, e.yaw, e.speed = e.homePos, e.homeYaw, 0
				e.throttle, e.steer, e.brake = 0, 0, false
				e.emptySince = nil
				applyTransform(e)
				promptText(e)
				if sendState then
					for pl in pairs(playerData) do sendState(pl) end
				end
			end
		end
	end)
	R.DriveInput.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		-- Parked decoration: drive input ignored; only exit-cleanup
		-- for a legacy seated state can never trap a player.
		if action == "exit" then VEH.exit(player, true, true) end
		do return end
		local e = VEH.byPlayer[player]
		if not e then return end
		if e.passenger == player then
			-- passenger input can only hop out; never steer/throttle
			if action == "exit" then VEH.exitPassenger(player, true, false) end
			return
		end
		if action == "exit" then
			VEH.exit(player, true, false)
			return
		end
		-- spam bound: input state only, capped at ~30/sec
		if os.clock() - (e.lastDriveAt or 0) < 0.03 then return end
		e.lastDriveAt = os.clock()
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not throttle or throttle ~= throttle then throttle = 0 end
		if not steer or steer ~= steer then steer = 0 end
		e.throttle = math.clamp(throttle, -1, 1)
		e.steer = math.clamp(steer, -1, 1)
		e.brake = brake == true
		e.lastInputAt = os.clock()
	end)
end

-- Jan 1 (Bobby): vehicles are parked decoration only, no driving.
-- TASK-C hero hook: a generated Hero_PaintingVan/_PaintVan in
-- ServerStorage/MuseModels replaces the part-built van ONLY if it
-- passes a vivid+textured/mesh verdict (blank/gray never shown);
-- otherwise the detailed part-built van below is the fallback.
-- Either way VEH.register is skipped: no prompts/seats/driving.
do
	local placed = false
	pcall(function()
		local folder = game:GetService("ServerStorage"):FindFirstChild("MuseModels")
		if not folder then return end
		for _, base in ipairs({ "Hero_PaintingVan", "Hero_PaintVan" }) do
			local best, bestVer = nil, -1
			for _, child in ipairs(folder:GetChildren()) do
				local ver = child.Name == base and 0
					or tonumber(string.match(child.Name, "^" .. base .. "_v(%d+)$") or "")
				if ver and ver > bestVer then best, bestVer = child, ver end
			end
			if best and (best:IsA("Model") or best:IsA("BasePart")) then
				local parts, vivid, texMesh = 0, 0, 0
				local function asset(v) return type(v) == "string" and v ~= "" and v ~= "rbxassetid://0" end
				local function visit(d)
					if d:IsA("BasePart") then
						parts += 1
						local c = d.Color
						if math.max(c.R, c.G, c.B) - math.min(c.R, c.G, c.B) >= 0.15 then vivid += 1 end
						if d:IsA("MeshPart") and (asset(d.MeshId) or asset(d.TextureID)) then texMesh += 1 end
					elseif (d:IsA("Decal") or d:IsA("Texture")) and asset(d.Texture) then texMesh += 1
					elseif d:IsA("SurfaceAppearance") and asset(d.ColorMap) then texMesh += 1 end
				end
				visit(best)
				for _, d in ipairs(best:GetDescendants()) do visit(d) end
				if parts >= 3 and vivid >= 2 and texMesh >= 1 then
					best.Archivable = true
					local clone = best:Clone()
					clone.Name = "PaintVanHero"
					for _, d in ipairs(clone:GetDescendants()) do
						if d:IsA("BasePart") then d.Anchored = true end
						if d:IsA("ProximityPrompt") or d:IsA("Seat") or d:IsA("VehicleSeat") then d:Destroy() end
					end
					if clone:IsA("BasePart") then clone.Anchored = true end
					clone.Parent = world
					-- normalize to part-van footprint (~18.5 long, ground at y=0)
					local cf, size = clone:GetBoundingBox()
					local longest = math.max(size.X, size.Z)
					if longest > 0.1 and clone:IsA("Model") then
						pcall(function() clone:ScaleTo(18.5 / longest) end)
						cf, size = clone:GetBoundingBox()
					end
					local target = CFrame.new(52, size.Y / 2, -38)
					if clone:IsA("Model") then clone:PivotTo(target * cf.Rotation)
					else clone.CFrame = target * cf.Rotation end
					placed = true
					print("[Muse Painting] hero van placed: " .. best.Name)
					return
				else
					print("[Muse Painting] hero van " .. best.Name
						.. " rejected (blank/gray) -- part-built fallback")
				end
			end
		end
	end)
	if not placed then buildPaintVan(world, 52, -38, 0) end
end

---------------------------------------------------------------- WORLD BOOT
setupLighting()
local hubStart = partCount
local _hok, _herr = pcall(buildHub)
-- DEEP4 verify: a pcall "success" that built almost nothing is the
-- same empty-hub trap Bobby hit; treat it as failure + fallback.
if _hok and partCount - hubStart < 1500 then
	_hok = false
	_herr = "hub built only " .. (partCount - hubStart) .. " parts"
end
print(string.format("[spawn-fix] hub verify ok=%s hubParts=%d", tostring(_hok), partCount - hubStart))
if not _hok then
	warn("[spawn-fix] buildHub FAILED - building fallback core", _herr)
	pcall(function()
		box(world, 12, -0.5, 52, 160, 1, 160, Color3.fromRGB(96, 170, 84), Enum.Material.Grass, 0,
			{ name = "FallbackGround", collide = true })
		box(world, HUB_SPAWN.X, 0.4, HUB_SPAWN.Z, 10, 0.8, 10, Color3.fromRGB(255, 196, 40),
			Enum.Material.SmoothPlastic, 0, { name = "FallbackSpawnPad", collide = true })
		for _, sx in ipairs({ -1, 1 }) do
			box(world, 24 + sx * 7.5, 2.2, 40, 0.8, 4.6, 0.8,
				C.woodDark, Enum.Material.Wood, 0, { name = "FallbackSignPost", collide = true })
		end
		sign(world, 24, 7.4, 40, 17, 5.6, 180, "TRUECOAT PAINTING", "tap TAKE A JOB to start", Color3.fromRGB(20, 140, 90), C.white)
	end)
end
-- boot extras isolated: a trophy/light error must never kill NPCs/boot
local _tok, _terr = pcall(CONFIG.buildTrophyHall, worldRoot, 122, 44)
if not _tok then warn("[spawn-fix] trophy hall failed, hub continues", _terr) end
pcall(CONFIG.buildWorkLight, worldRoot, 30, 58, 180) -- plaza night light
pcall(CONFIG.buildWorkLight, worldRoot, -44, 18, 180) -- shop approach night light (inside compact rect; was culled at -62,-40)
CONFIG.pollEnv(0) -- round 8 flags OFF = base lighting
makePerson(world, Vector3.new(-48, 0.5, -73.5), 180, { -- behind the counter (round 3 interior)
	name = "Shopkeeper", skin = SKIN_TONES[2], hair = HAIR_TONES[2],
	shirt = color3("teal"), apron = Color3.fromRGB(238, 226, 196), cap = color3("teal"),
	say = "Welcome in! Rollers love a fresh dip.", role = "shopkeeper",
})
makePerson(world, Vector3.new(-78, 0.5, -74), 90, { -- browsing the gondola aisle
	name = "Customer", skin = SKIN_TONES[3], hair = HAIR_TONES[5],
	shirt = Color3.fromRGB(214, 120, 150), longHair = true, bun = true,
	say = "Sage or slate blue... sage or slate blue...", role = "customer",
})
makePerson(world, Vector3.new(-70, 0, -44), 180, { -- sidewalk walker past the shop
	name = "Walker", skin = SKIN_TONES[1], hair = HAIR_TONES[3],
	shirt = Color3.fromRGB(92, 118, 148), shorts = true,
	path = { Vector3.new(-64, 0, 22), Vector3.new(-16, 0, 22) },
	say = "Morning! Nice day for paint.",
})
makePerson(world, Vector3.new(60, 0, 84), 180, { -- plaza-edge walker
	name = "Walker", skin = SKIN_TONES[4], hair = HAIR_TONES[4],
	shirt = Color3.fromRGB(232, 196, 104), vest = true, cap = Color3.fromRGB(62, 66, 72),
	path = { Vector3.new(-40, 0, 80), Vector3.new(70, 0, 80) },
})
makePerson(world, Vector3.new(44, 0, -28), 140, { -- CREW-A mixer stirring a paint barrel by the parked van
	name = "CrewMixer", skin = SKIN_TONES[3], hair = HAIR_TONES[2],
	shirt = Color3.fromRGB(232, 150, 40), vest = true, cap = color3("teal"),
	say = "Stirring sage -- van stays parked, the roller does the work.", role = "crewMixer",
})
do -- mixing barrel + stir stick (animated in the NPC loop)
	P(world, Vector3.new(2.5, 3.2, 2.5), CFrame.new(42.8, 1.6, -26.6),
		color3("teal"), Enum.Material.Metal, { name = "CrewMixBarrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(world, Vector3.new(2.2, 0.18, 2.2), CFrame.new(42.8, 3.22, -26.6),
		color3("sage"), Enum.Material.SmoothPlastic, { name = "CrewMixPaint", shape = Enum.PartType.Cylinder, query = false })
	CONFIG.crewStir = P(world, Vector3.new(0.22, 3.4, 0.22), CFrame.new(42.8, 3.1, -26.6),
		C.woodDark, Enum.Material.Wood, { name = "CrewStirStick", shape = Enum.PartType.Cylinder, query = false })
end
makePerson(world, Vector3.new(62, 0, -30), -60, {
	name = "Walker", skin = SKIN_TONES[1], hair = HAIR_TONES[5], longHair = true,
	shirt = color3("brick_red"),
	path = { Vector3.new(24, 0, -16), Vector3.new(76, 0, -16) },
	say = "Van stays parked in its bay -- mind the paint crates!",
})
makePerson(world, Vector3.new(37, 0, 35.4), 0, { -- CREW-A crew painter rolling the demo wall by the plaza
	name = "CrewPainter", skin = SKIN_TONES[3], hair = HAIR_TONES[2],
	shirt = Color3.fromRGB(44, 92, 104), apron = Color3.fromRGB(238, 226, 196),
	cap = Color3.fromRGB(212, 172, 84),
	say = "Rolling sage -- SHOP Bigger load ($300 starter) first, then TAKE A JOB START HERE!", role = "crewPainter",
})
do -- demo wall detail: framed siding panel (painted half + wet stripe),
	-- drop cloth, tray, labelled cans, ladder.
	box(world, 38, 4.2, 32.4, 11, 8.4, 0.5, Color3.fromRGB(238, 226, 196), Enum.Material.WoodPlanks, 0,
		{ name = "CrewDemoWall", collide = true, shadow = true })
	for i = 0, 5 do
		box(world, 38, 1.1 + i * 1.35, 32.68, 11, 0.14, 0.1, Color3.fromRGB(196, 178, 148),
			Enum.Material.Wood, 0, { name = "CrewDemoSidingLine", query = false })
	end
	box(world, 34.6, 4.2, 32.72, 3.6, 7.8, 0.12, color3("sage"), Enum.Material.SmoothPlastic, 0,
		{ name = "CrewDemoPaintedHalf", query = false })
	for _, fx in ipairs({ 32.3, 43.7 }) do
		box(world, fx, 4.4, 32.55, 0.6, 8.8, 0.6, color3("teal"), Enum.Material.Wood, 0,
			{ name = "CrewDemoFramePost", collide = true, shadow = true })
	end
	box(world, 38, 8.75, 32.55, 12.2, 0.6, 0.6, color3("teal"), Enum.Material.Wood, 0,
		{ name = "CrewDemoFrameRail", shadow = true })
	box(world, 38, 0.34, 34.6, 10.5, 0.1, 4.6, Color3.fromRGB(226, 218, 198), Enum.Material.Fabric, 0,
		{ name = "CrewDropCloth", query = false })
	box(world, 35.2, 0.55, 35.8, 2.6, 0.35, 3.4, Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
		{ name = "CrewTray", collide = true })
	box(world, 35.2, 0.76, 35.2, 2.2, 0.1, 1.6, color3("sage"), Enum.Material.SmoothPlastic, 0,
		{ name = "CrewTrayPaint", query = false })
	for i, cx in ipairs({ 40.8, 42.3 }) do
		P(world, Vector3.new(1.25, 1.5, 1.25), CFrame.new(cx, 1.05, 35.6),
			C.metal, Enum.Material.Metal, { name = "CrewPaintCan", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(world, Vector3.new(1.3, 0.55, 1.3), CFrame.new(cx, 1.1, 35.6),
			i == 1 and color3("sage") or color3("brick_red"), Enum.Material.SmoothPlastic,
			{ name = "CrewPaintCanLabel", shape = Enum.PartType.Cylinder, query = false })
	end
	for _, lx in ipairs({ 41.9, 43.1 }) do -- leaning ladder, clear of the painter
		box(world, lx, 3.6, 34.3, 0.28, 7.6, 0.28, C.woodDark, Enum.Material.Wood, 0,
			{ name = "CrewLadderRail", collide = true })
	end
	for i = 0, 4 do
		box(world, 42.5, 1.1 + i * 1.35, 34.3, 1.4, 0.22, 0.34, C.wood, Enum.Material.Wood, 0,
			{ name = "CrewLadderRung", query = false })
	end
	CONFIG.crewRoller = {
		sleeve = P(world, Vector3.new(0.85, 2.45, 0.85), CFrame.new(38.3, 4.7, 33.05) * CFrame.Angles(0, 0, math.pi / 2),
			color3("sage"), Enum.Material.Fabric, { name = "CrewRollerSleeve", shape = Enum.PartType.Cylinder, query = false }),
		handle = P(world, Vector3.new(0.2, 2.2, 0.2), CFrame.new(38.3, 3.8, 33.7),
			C.woodDark, Enum.Material.Wood, { name = "CrewRollerHandle", shape = Enum.PartType.Cylinder, query = false }),
		stripe = box(world, 38.3, 2.6, 32.78, 2.45, 4.3, 0.12, Color3.fromRGB(142, 172, 134),
			Enum.Material.SmoothPlastic, 0, { name = "CrewWetStripe", query = false, refl = 0.35 }),
	}
end
-- ROUND 5 detail iter 2 (render critique: yard slab flat grey,
-- van bay unmarked, annex window light flat): painted van bay +
-- oil stains + tire arcs on yard, loading crates/barrels by the
-- dock edge (clear of drive lane), grass tufts softening slab edge.
do
	local yel = Color3.fromRGB(240, 196, 72)
	for _, lx in ipairs({ 45.5, 58.5 }) do
		box(world, lx, 0.3, -38, 0.5, 0.08, 24, yel, Enum.Material.SmoothPlastic, 0,
			{ name = "R5VanBay", query = false })
	end
	box(world, 52, 0.3, -50.5, 13.5, 0.08, 0.5, yel, Enum.Material.SmoothPlastic, 0,
		{ name = "R5VanBay", query = false })
	for k = 1, 9 do -- oil stains / tire arcs (flat dark discs via boxes)
		local ox = 22 + (k * 37) % 64
		local oz = -78 + (k * 23) % 52
		box(world, ox, 0.29, oz, 2.6 + (k % 3), 0.06, 1.8 + (k % 2),
			Color3.fromRGB(52, 52, 56), Enum.Material.Asphalt, k * 24,
			{ name = "R5OilStain", query = false, transp = 0.25 })
	end
	for k = 0, 4 do -- loading crates + paint barrels along yard north edge
		local cx = 16 + k * 7
		box(world, cx, 1.1, -84, 3.4, 2.2, 3.4, Color3.fromRGB(168, 128, 84),
			Enum.Material.WoodPlanks, k * 9, { name = "R5Crate", collide = true, shadow = true })
		box(world, cx, 2.32, -84, 3.6, 0.24, 3.6, Color3.fromRGB(140, 104, 66),
			Enum.Material.Wood, k * 9, { name = "R5CrateLid", query = false })
		P(world, Vector3.new(2.2, 3.1, 2.2), CFrame.new(cx + 3.4, 1.55, -84),
			k % 2 == 0 and color3("teal") or color3("brick_red"), Enum.Material.Metal,
			{ name = "R5Barrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	grassTufts(world, 2, -14, 102, -12, 30, 4242)
	grassTufts(world, 2, -92, 102, -90, 30, 5151)
end
-- ROUND 6 detail wave 1 (spawn render: flat lawn/path foreground,
-- planters read as troughs): paint-splatter trail spawn->plaza (flat,
-- query-off, off the walk line), path edge stones, flower-pot pairs
-- with soil + blooms flanking the entry walk, seasonal bunting strand
-- ONLY when the seasonal flag is on (framework proof, default off).
do
	-- ROUND 7 detail wave 1 (spawn read: arrival pad plain, plaza
	-- direction unclear): flat medallion rings at spawn + brass
	-- guide discs toward the plaza. Flat/query-off, walk-over.
	for _, ring in ipairs({ { 11, Color3.fromRGB(196, 188, 172) },
		{ 8.4, Color3.fromRGB(128, 152, 120) }, { 5.6, Color3.fromRGB(212, 172, 84) } }) do
		P(world, Vector3.new(0.14, ring[1], ring[1]),
			CFrame.new(0, 0.3, 64) * CFrame.Angles(0, 0, math.rad(90)),
			ring[2], Enum.Material.Concrete,
			{ name = "SpawnMedallion", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 6 do
		local t = i / 6
		P(world, Vector3.new(0.14, 1.25, 1.25), -- wave 2: discs lost in splatter trail
			CFrame.new(20 * t + 2.4, 0.52, 64 - 18 * t + 1.8) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "GuideDisc", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
	end
	-- ROUND 7 detail wave 2 (render critique: discs lost, plaza
	-- approach flat): bench cushions + side planters on plaza edge.
	-- (Swatch bunting hung on the old board frame -- removed with it.)
	for _, bp in ipairs({ { 8, 34 }, { 40, 34 } }) do
		box(world, bp[1], 1.35, bp[2], 6.4, 0.5, 2.0, Color3.fromRGB(128, 152, 120),
			Enum.Material.Fabric, 0, { name = "R7BenchCushion", query = false })
		box(world, bp[1], 2.2, bp[2] - 1.1, 6.4, 1.5, 0.45, Color3.fromRGB(238, 226, 196),
			Enum.Material.Fabric, 0, { name = "R7BenchBack", query = false })
	end
	for i = 0, 11 do
		local t = i / 11
		local px2 = 2 + t * 19 + ((i % 2) * 2 - 1) * 3.4
		local pz2 = 62 - t * 15 + ((i % 3) - 1) * 1.6
		P(world, Vector3.new(1.15, 1.15, 0.1),
			CFrame.new(px2, 0.34, pz2) * CFrame.Angles(math.rad(90), 0, i * 0.7),
			color3(PALETTE[(i * 3 + 1) % #PALETTE + 1].id), Enum.Material.SmoothPlastic,
			{ name = "R6Splatter", shape = Enum.PartType.Cylinder, query = false, transp = 0.18 })
		for k = 0, 2 do
			P(world, Vector3.new(0.34, 0.34, 0.08),
				CFrame.new(px2 + math.cos(i + k * 2.1) * 0.95, 0.35,
					pz2 + math.sin(i + k * 2.1) * 0.95) * CFrame.Angles(math.rad(90), 0, 0),
				color3(PALETTE[(i * 3 + 1) % #PALETTE + 1].id), Enum.Material.SmoothPlastic,
				{ name = "R6SplatterDrop", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
		end
	end
	for _, side in ipairs({ -1, 1 }) do
		for i = 0, 5, 2 do
			local px2, pz2 = 4 + i * 3.6, 60.5 - i * 2.7 + side * 6.2
			P(world, Vector3.new(1.7, 1.7, 1.7), CFrame.new(px2, 0.85, pz2),
				Color3.fromRGB(166, 96, 70), Enum.Material.Brick,
				{ name = "R6FlowerPot", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			P(world, Vector3.new(1.45, 1.45, 0.35),
				CFrame.new(px2, 1.72, pz2) * CFrame.Angles(math.rad(90), 0, 0),
				Color3.fromRGB(74, 56, 40), Enum.Material.Ground,
				{ name = "R6PotSoil", shape = Enum.PartType.Cylinder, query = false })
			for k = 0, 3 do
				P(world, Vector3.new(0.44, 0.44, 0.44),
					CFrame.new(px2 + math.cos(k * 1.7 + i) * 0.5, 2.15 + (k % 2) * 0.3,
						pz2 + math.sin(k * 1.7 + i) * 0.5),
					k % 2 == 0 and C.leaf or Color3.fromRGB(222, 130, 160),
					Enum.Material.Grass, { name = "R6PotBloom", shape = Enum.PartType.Ball, query = false })
			end
		end
	end
end
CONFIG.applySeasonal() -- round 7: OFF default = no decor
print(string.format("HUBSTATS parts=%d", partCount - hubStart))
-- JOBSTATS: dry-build each template once (far offset, then destroy) so
-- duration_sim.py / harness read real areas + node counts.
for _, job in ipairs(JOB_DEFS) do
	if JOB_BY_ID[job.id] then
		local folder = Instance.new("Folder")
		folder.Name = "StatsTemplate"
		folder.Parent = worldRoot
		local ctx = { folder = folder, surfaces = {}, tapeParts = {}, bonusSurfaces = {} }
		local before = partCount
		setOff(30000, 30000)
		local ok, err = pcall(SITE_BUILDERS[job.id], ctx, job, function() end)
		setOff(0, 0)
		if ok then
			local inst = { surfaces = ctx.surfaces }
			buildNodes(inst)
			local bodyA, trimA = 0, 0
			for _, s in ipairs(ctx.surfaces) do
				if s.zone == "trim" then trimA += s.w * s.h else bodyA += s.w * s.h end
			end
			print(string.format("JOBSTATS %s tier=%s pay=%d nodes=%d area=%.0f bodyArea=%.0f trimArea=%.0f parts=%d",
				job.id, job.tier, job.pay, inst.totalNodes, inst.area, bodyA, trimA, partCount - before))
		else
			warn("JOBSTATS build failed", job.id, err)
		end
		folder:Destroy()
	end
end
print("House Painting server ready. Jobs: " .. tostring(#JOB_DEFS))

-- ===== REF-BAR PASS (2026-12-31, Bobby sand-sim reference) =====
-- Vibrant saturated warm market dressing at spawn: striped-awning
-- stalls, banners, lanterns, crates/sacks/coin stacks, NPC keeper,
-- sell scale, patterned plaza tiles, pennant string. Visual only:
-- no prompts, no PointLights, no collision/query/touch, no economy.
;(function()
	local WS = game:GetService("Workspace")
	if not WS:FindFirstChild("RefBarMarket") then
		local root = Instance.new("Model"); root.Name = "RefBarMarket"; root.Parent = WS
		local CREAM = Color3.fromRGB(255, 240, 214)
		local GOLD = Color3.fromRGB(255, 196, 64)
		local WOOD = Color3.fromRGB(186, 108, 54)
		local WOOD2 = Color3.fromRGB(150, 82, 40)
		local TEAL = Color3.fromRGB(0, 176, 168)
		local CORAL = Color3.fromRGB(255, 92, 72)
		local PINK = Color3.fromRGB(255, 110, 168)
		local GREEN = Color3.fromRGB(64, 200, 92)
		local BLUE = Color3.fromRGB(52, 140, 255)
		local PURPLE = Color3.fromRGB(150, 92, 255)
		local YELLOW = Color3.fromRGB(255, 214, 64)
		local MULTI = { CORAL, YELLOW, TEAL, PINK, GREEN, BLUE, PURPLE }
		local function part(parent, name, size, cf, color, mat, shape)
			local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
			p.Name = name; p.Size = size; p.CFrame = cf; p.Color = color
			p.Material = mat or Enum.Material.SmoothPlastic
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false; p.Parent = parent
			return p
		end
		-- local-space builder: front is +Z, yaw faces the stall at spawn
		local function builder(parent, cx, cz, yaw)
			local cosY, sinY = math.cos(yaw), math.sin(yaw)
			return function(name, size, lx, ly, lz, color, mat, shape, rx, ry, rz)
				local wx = cx + lx * cosY + lz * sinY
				local wz = cz - lx * sinY + lz * cosY
				local cf = CFrame.new(wx, ly, wz) * CFrame.Angles(0, yaw, 0)
					* CFrame.Angles(rx or 0, ry or 0, rz or 0)
				return part(parent, name, size, cf, color, mat, shape)
			end
		end
		local function signLabel(anchor, text, bg)
			local bb = Instance.new("BillboardGui")
			bb.Name = "RefBarSign"; bb.Size = UDim2.fromOffset(300, 84)
			bb.StudsOffset = Vector3.new(0, 3.4, 0); bb.MaxDistance = 260
			bb.AlwaysOnTop = false; bb.Parent = anchor
			local t = Instance.new("TextLabel")
			t.Size = UDim2.new(1, 0, 1, 0); t.BackgroundColor3 = bg
			t.BackgroundTransparency = 0.08; t.BorderSizePixel = 0
			t.Text = text; t.TextColor3 = Color3.fromRGB(255, 252, 240)
			t.Font = Enum.Font.GothamBlack; t.TextScaled = true
			t.TextStrokeTransparency = 0.35; t.Parent = bb
			local uc = Instance.new("UICorner"); uc.CornerRadius = UDim.new(0, 18); uc.Parent = t
			local us = Instance.new("UIStroke"); us.Thickness = 4
			us.Color = Color3.fromRGB(255, 255, 255); us.Parent = t
		end
		local function goods(B, kind)
			-- coin stacks + crates + sacks flank every counter (ref market)
			for i = 0, 2 do
				B("RefBarCoins", Vector3.new(0.22 + i * 0.16, 0.9, 0.9), -4.6 + i * 0.95, 3.35, 1.7, GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			end
			B("RefBarCrate", Vector3.new(1.9, 1.9, 1.9), 5.6, 0.95, 2.6, WOOD, Enum.Material.WoodPlanks)
			B("RefBarCrateSlat", Vector3.new(2.0, 0.32, 0.14), 5.6, 0.95, 3.58, WOOD2, Enum.Material.Wood, nil, 0, 0, 0.7)
			B("RefBarCrateSlat", Vector3.new(2.0, 0.32, 0.14), 5.6, 0.95, 3.58, WOOD2, Enum.Material.Wood, nil, 0, 0, -0.7)
			B("RefBarCrate", Vector3.new(1.5, 1.5, 1.5), 5.5, 2.65, 2.5, Color3.fromRGB(214, 140, 74), Enum.Material.WoodPlanks, nil, 0, 0.4, 0)
			B("RefBarSack", Vector3.new(1.7, 1.5, 1.7), -5.7, 0.72, 2.7, Color3.fromRGB(240, 206, 150), Enum.Material.Fabric, "Ball")
			B("RefBarSack", Vector3.new(1.35, 1.2, 1.35), -5.5, 1.95, 2.6, TEAL, Enum.Material.Fabric, "Ball")
			B("RefBarSackTie", Vector3.new(0.5, 0.5, 0.5), -5.5, 2.62, 2.6, CORAL, Enum.Material.Fabric, "Ball")
			if kind == "paint" then
				local cols = { CORAL, TEAL, YELLOW, PINK, BLUE, GREEN }
				for i = 1, 6 do
					local x = -3.4 + (i - 1) * 1.35
					B("RefBarPaintCan", Vector3.new(1.25, 1.05, 1.05), x, 3.85, 0.6, Color3.fromRGB(245, 248, 250), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
					B("RefBarPaintBand", Vector3.new(0.55, 1.1, 1.1), x, 3.8, 0.6, cols[i], Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
					B("RefBarPaintTop", Vector3.new(0.14, 0.92, 0.92), x, 4.52, 0.6, cols[i], Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				end
				B("RefBarSwatch", Vector3.new(3.6, 2.2, 0.16), 3.9, 4.6, -1.4, YELLOW, Enum.Material.SmoothPlastic)
				B("RefBarSwatch", Vector3.new(3.6, 0.7, 0.18), 3.9, 3.85, -1.38, CORAL, Enum.Material.SmoothPlastic)
			elseif kind == "pizza" then
				for i = 0, 3 do
					B("RefBarPizzaBox", Vector3.new(2.5, 0.34, 2.5), -3.2, 3.45 + i * 0.37, 0.7, CREAM, Enum.Material.Cardboard, nil, 0, i * 0.16, 0)
					B("RefBarPizzaBoxStripe", Vector3.new(2.54, 0.16, 0.7), -3.2, 3.45 + i * 0.37, 0.7, CORAL, Enum.Material.SmoothPlastic, nil, 0, i * 0.16, 0)
				end
				B("RefBarPizza", Vector3.new(0.22, 2.7, 2.7), 1.6, 3.45, 0.7, Color3.fromRGB(238, 178, 96), Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				B("RefBarPizzaCheese", Vector3.new(0.26, 2.3, 2.3), 1.6, 3.48, 0.7, Color3.fromRGB(255, 206, 84), Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				for i = 1, 6 do
					local a = i / 6 * math.pi * 2
					B("RefBarPepperoni", Vector3.new(0.3, 0.42, 0.42), 1.6 + math.cos(a) * 0.72, 3.56, 0.7 + math.sin(a) * 0.72, Color3.fromRGB(196, 52, 44), Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				end
				B("RefBarTomatoes", Vector3.new(1.5, 0.7, 1.5), 4.1, 3.6, 0.7, Color3.fromRGB(226, 56, 44), Enum.Material.SmoothPlastic, "Ball")
				B("RefBarBasil", Vector3.new(0.55, 1.1, 1.1), 4.1, 4.05, 0.7, GREEN, Enum.Material.Grass, "Ball")
			elseif kind == "trash" then
				local cols = { GREEN, BLUE, YELLOW, CORAL }
				for i = 1, 4 do
					local x = -3.6 + (i - 1) * 1.9
					B("RefBarBin", Vector3.new(1.9, 1.35, 1.35), x, 4.15, 0.6, cols[i], Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
					B("RefBarBinRim", Vector3.new(0.28, 1.5, 1.5), x, 5.12, 0.6, CREAM, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				end
				B("RefBarBag", Vector3.new(1.8, 1.7, 1.8), 3.9, 4.05, 0.7, Color3.fromRGB(38, 150, 96), Enum.Material.Fabric, "Ball")
				B("RefBarBagTie", Vector3.new(0.55, 0.6, 0.55), 3.9, 5.05, 0.7, YELLOW, Enum.Material.Fabric, "Ball")
				B("RefBarCan", Vector3.new(0.8, 0.55, 0.55), 2.2, 3.6, 1.5, Color3.fromRGB(210, 220, 228), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			elseif kind == "logging" then
				for i = 0, 2 do
					B("RefBarLog", Vector3.new(3.4, 0.85, 0.85), -2.9, 3.7 + (i == 2 and 0.78 or 0), 0.2 + (i % 2) * 0.95, Color3.fromRGB(146, 92, 52), Enum.Material.Wood, "Cyl")
					B("RefBarLogEnd", Vector3.new(0.14, 0.78, 0.78), -1.15, 3.7 + (i == 2 and 0.78 or 0), 0.2 + (i % 2) * 0.95, Color3.fromRGB(240, 204, 150), Enum.Material.Wood, "Cyl")
				end
				B("RefBarAxeHandle", Vector3.new(0.22, 2.6, 0.22), 2.6, 4.4, 0.7, WOOD, Enum.Material.Wood, nil, 0, 0, 0.5)
				B("RefBarAxeHead", Vector3.new(1.15, 0.75, 0.3), 3.25, 5.45, 0.7, Color3.fromRGB(190, 205, 218), Enum.Material.Metal, "Wedge", 0, 0, -0.5)
				B("RefBarStump", Vector3.new(1.6, 1.1, 1.6), 4.3, 3.75, 0.7, Color3.fromRGB(172, 118, 70), Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
			elseif kind == "snow" then
				for i = 1, 3 do
					local x = -3.4 + (i - 1) * 1.8
					B("RefBarSaltSack", Vector3.new(1.45, 1.6, 1.45), x, 4.0, 0.6, i == 2 and BLUE or CREAM, Enum.Material.Fabric, "Ball")
					B("RefBarSaltBand", Vector3.new(0.4, 1.5, 1.5), x, 4.25, 0.6, CORAL, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				end
				B("RefBarShovelShaft", Vector3.new(0.2, 2.9, 0.2), 2.7, 4.6, 0.7, WOOD, Enum.Material.Wood, nil, 0, 0, 0.45)
				B("RefBarShovelBlade", Vector3.new(1.35, 1.5, 0.22), 3.45, 3.75, 0.7, YELLOW, Enum.Material.Metal, nil, 0, 0, 0.45)
				B("RefBarCocoa", Vector3.new(0.9, 0.7, 0.7), 4.4, 3.65, 1.4, CORAL, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
				B("RefBarCocoaTop", Vector3.new(0.18, 0.62, 0.62), 4.4, 4.16, 1.4, CREAM, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
			end
		end
		local function keeper(B, apron, hat)
			local k = Instance.new("Model"); k.Name = "RefBarKeeper"; k.Parent = root
			-- rebuild through B but parent into keeper model for client bob
			local function K(name, size, lx, ly, lz, color, mat, shape, rx, ry, rz)
				local p = B(name, size, lx, ly, lz, color, mat, shape, rx, ry, rz)
				p.Parent = k; return p
			end
			K("RefBarKeeperLegs", Vector3.new(1.5, 1.7, 0.9), 0, 0.85, -2.3, Color3.fromRGB(52, 84, 160), Enum.Material.Fabric)
			K("RefBarKeeperTorso", Vector3.new(1.9, 2.1, 1.0), 0, 2.75, -2.3, apron, Enum.Material.Fabric)
			K("RefBarKeeperApron", Vector3.new(1.5, 1.7, 0.16), 0, 2.6, -1.74, CREAM, Enum.Material.Fabric)
			K("RefBarKeeperArmL", Vector3.new(0.55, 1.9, 0.55), -1.3, 2.9, -2.05, apron, Enum.Material.Fabric, nil, -0.55, 0, 0.35)
			K("RefBarKeeperArmR", Vector3.new(0.55, 1.9, 0.55), 1.3, 3.15, -2.05, apron, Enum.Material.Fabric, nil, -0.9, 0, -0.55)
			K("RefBarKeeperHandL", Vector3.new(0.62, 0.62, 0.62), -1.75, 2.15, -1.45, Color3.fromRGB(255, 196, 140), Enum.Material.SmoothPlastic, "Ball")
			K("RefBarKeeperHandR", Vector3.new(0.62, 0.62, 0.62), 1.95, 3.6, -1.35, Color3.fromRGB(255, 196, 140), Enum.Material.SmoothPlastic, "Ball")
			K("RefBarKeeperHead", Vector3.new(1.45, 1.45, 1.45), 0, 4.65, -2.3, Color3.fromRGB(255, 205, 150), Enum.Material.SmoothPlastic, "Ball")
			K("RefBarKeeperEyeL", Vector3.new(0.18, 0.24, 0.1), -0.32, 4.78, -1.6, Color3.fromRGB(40, 32, 28), Enum.Material.SmoothPlastic)
			K("RefBarKeeperEyeR", Vector3.new(0.18, 0.24, 0.1), 0.32, 4.78, -1.6, Color3.fromRGB(40, 32, 28), Enum.Material.SmoothPlastic)
			K("RefBarKeeperSmile", Vector3.new(0.55, 0.14, 0.1), 0, 4.38, -1.58, Color3.fromRGB(180, 84, 60), Enum.Material.SmoothPlastic)
			K("RefBarKeeperHatBrim", Vector3.new(0.22, 2.0, 2.0), 0, 5.42, -2.3, hat, Enum.Material.Fabric, "Cyl", 0, 0, math.pi / 2)
			K("RefBarKeeperHatTop", Vector3.new(0.85, 1.35, 1.35), 0, 5.9, -2.3, hat, Enum.Material.Fabric, "Cyl", 0, 0, math.pi / 2)
			K("RefBarKeeperHatBand", Vector3.new(0.3, 1.42, 1.42), 0, 5.62, -2.3, GOLD, Enum.Material.Fabric, "Cyl", 0, 0, math.pi / 2)
		end
		local function stall(cx, cz, yaw, awnA, awnB, backdrop, signText, kind, apron, hat)
			local B = builder(root, cx, cz, yaw)
			for _, sx in ipairs({ -5.2, 5.2 }) do
				B("RefBarPost", Vector3.new(0.62, 9.6, 0.62), sx, 4.8, 2.5, WOOD, Enum.Material.Wood)
				B("RefBarPost", Vector3.new(0.62, 8.4, 0.62), sx, 4.2, -2.6, WOOD, Enum.Material.Wood)
				B("RefBarPostBall", Vector3.new(0.85, 0.85, 0.85), sx, 9.85, 2.5, GOLD, Enum.Material.Metal, "Ball")
			end
			-- backdrop banner with gold diamonds (ref red/gold stall back)
			B("RefBarBackdrop", Vector3.new(11.4, 6.4, 0.35), 0, 4.6, -2.85, backdrop, Enum.Material.Fabric)
			for i = -2, 2 do
				B("RefBarDiamond", Vector3.new(1.25, 1.25, 0.18), i * 2.2, 5.6, -2.62, GOLD, Enum.Material.SmoothPlastic, nil, 0, 0, math.pi / 4)
				B("RefBarDiamond", Vector3.new(0.8, 0.8, 0.18), i * 2.2 + 1.1, 3.9, -2.62, CREAM, Enum.Material.SmoothPlastic, nil, 0, 0, math.pi / 4)
			end
			-- counter + saturated front + gold trim
			B("RefBarCounter", Vector3.new(11.4, 3.1, 2.6), 0, 1.55, 0.9, WOOD, Enum.Material.WoodPlanks)
			B("RefBarCounterFront", Vector3.new(11.5, 2.2, 0.24), 0, 1.45, 2.28, awnA, Enum.Material.SmoothPlastic)
			B("RefBarCounterTrim", Vector3.new(11.6, 0.34, 0.3), 0, 2.72, 2.3, GOLD, Enum.Material.Metal)
			B("RefBarCounterTop", Vector3.new(11.8, 0.34, 3.1), 0, 3.27, 0.9, Color3.fromRGB(226, 156, 88), Enum.Material.WoodPlanks)
			for i = -2, 2 do
				B("RefBarFrontDiamond", Vector3.new(0.95, 0.95, 0.16), i * 2.2, 1.45, 2.46, CREAM, Enum.Material.SmoothPlastic, nil, 0, 0, math.pi / 4)
			end
			-- striped awning, slanted, scalloped front edge
			for i = 0, 6 do
				local x = -5.4 + i * 1.8
				local col = i % 2 == 0 and awnA or awnB
				B("RefBarAwning", Vector3.new(1.82, 0.3, 7.4), x, 9.15, 0.1, col, Enum.Material.Fabric, nil, 0.34, 0, 0)
				B("RefBarScallop", Vector3.new(1.7, 1.05, 0.34), x, 7.85, 3.62, col, Enum.Material.Fabric, "Ball")
			end
			B("RefBarAwningBar", Vector3.new(12.4, 0.42, 0.42), 0, 8.28, 3.55, WOOD2, Enum.Material.Wood)
			-- hanging lanterns (neon, no PointLight)
			for _, sx in ipairs({ -4.4, 0, 4.4 }) do
				B("RefBarLanternString", Vector3.new(0.09, 1.1, 0.09), sx, 7.75, 3.55, WOOD2, Enum.Material.SmoothPlastic)
				B("RefBarLantern", Vector3.new(1.05, 1.3, 1.05), sx, 6.85, 3.55, Color3.fromRGB(255, 214, 92), Enum.Material.Neon, "Ball")
				B("RefBarLanternCap", Vector3.new(0.3, 0.72, 0.72), sx, 7.58, 3.55, CORAL, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			end
			-- bunting across the front
			for i = 0, 8 do
				local x = -4.8 + i * 1.2
				local sag = math.sin(i / 8 * math.pi) * 0.55
				B("RefBarPennant", Vector3.new(0.95, 1.25, 0.12), x, 7.15 - sag, 3.78, MULTI[1 + (i % #MULTI)], Enum.Material.Fabric, "Wedge", math.pi, 0, 0)
			end
			-- top sign board + floating label
			local board = B("RefBarSignBoard", Vector3.new(7.6, 1.9, 0.4), 0, 10.9, 1.4, CREAM, Enum.Material.WoodPlanks, nil, 0.18, 0, 0)
			B("RefBarSignTrim", Vector3.new(7.9, 0.34, 0.46), 0, 11.92, 1.22, awnA, Enum.Material.SmoothPlastic, nil, 0.18, 0, 0)
			signLabel(board, signText, awnA)
			goods(B, kind)
			keeper(B, apron, hat)
		end
		local function sellScale(cx, cz, yaw, kind)
			local B = builder(root, cx, cz, yaw)
			B("RefBarScaleBase", Vector3.new(3.4, 0.7, 2.2), 0, 0.35, 0, WOOD2, Enum.Material.Wood)
			B("RefBarScalePost", Vector3.new(0.5, 6.4, 0.5), 0, 3.6, 0, WOOD, Enum.Material.Wood)
			B("RefBarScaleBeam", Vector3.new(7.6, 0.42, 0.42), 0, 6.85, 0, GOLD, Enum.Material.Metal, nil, 0, 0, 0.06)
			B("RefBarScalePivot", Vector3.new(0.95, 0.95, 0.95), 0, 6.85, 0.1, CORAL, Enum.Material.Metal, "Ball")
			for _, sx in ipairs({ -3.5, 3.5 }) do
				local py = sx < 0 and 5.35 or 4.75
				B("RefBarScaleChain", Vector3.new(0.09, 6.7 - py, 0.09), sx - 0.8, (6.7 + py) / 2, 0, WOOD2, Enum.Material.Metal, nil, 0, 0, 0.5)
				B("RefBarScaleChain", Vector3.new(0.09, 6.7 - py, 0.09), sx + 0.8, (6.7 + py) / 2, 0, WOOD2, Enum.Material.Metal, nil, 0, 0, -0.5)
				B("RefBarScalePan", Vector3.new(0.4, 2.9, 2.9), sx, py, 0, GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			end
			for i = 0, 2 do
				B("RefBarScaleCoins", Vector3.new(0.3 + i * 0.18, 0.95, 0.95), 3.5 + (i - 1) * 0.75, 5.25, (i % 2) * 0.6 - 0.3, GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			end
			B("RefBarScaleGoods", Vector3.new(1.7, 1.4, 1.7), -3.5, 6.25, 0, TEAL, Enum.Material.Fabric, "Ball")
			local anchor = B("RefBarScaleSign", Vector3.new(3.6, 1.5, 0.35), 0, 8.15, 0, CREAM, Enum.Material.WoodPlanks)
			signLabel(anchor, "SELL", GREEN)
		end
		local function plaza(cx, cz, y, cols, rows, tile)
			local cols3 = { Color3.fromRGB(255, 226, 186), Color3.fromRGB(255, 198, 160), Color3.fromRGB(255, 238, 210), Color3.fromRGB(248, 178, 150) }
			for ix = 0, cols - 1 do
				for iz = 0, rows - 1 do
					local x = cx + (ix - (cols - 1) / 2) * tile
					local z = cz + (iz - (rows - 1) / 2) * tile
					local accent = (ix + iz * 3) % 7 == 0
					local col = accent and MULTI[1 + ((ix + iz) % #MULTI)] or cols3[1 + ((ix * 2 + iz) % #cols3)]
					part(root, "RefBarPlazaTile", Vector3.new(tile - 0.22, 0.14, tile - 0.22),
						CFrame.new(x, y, z) * CFrame.Angles(0, ((ix * 7 + iz * 13) % 5 - 2) * 0.012, 0),
						col, Enum.Material.Slate)
					if (ix + iz) % 3 == 0 then
						part(root, "RefBarCrack", Vector3.new(tile * 0.72, 0.17, 0.16),
							CFrame.new(x + 0.3, y + 0.01, z - 0.4) * CFrame.Angles(0, (ix - iz) * 0.35, 0),
							Color3.fromRGB(196, 128, 96), Enum.Material.Slate)
					end
				end
			end
		end
		local function pennantString(x1, z1, x2, z2, h)
			for _, e in ipairs({ { x1, z1 }, { x2, z2 } }) do
				part(root, "RefBarPole", Vector3.new(0.55, h, 0.55), CFrame.new(e[1], h / 2, e[2]), WOOD, Enum.Material.Wood)
				part(root, "RefBarPoleBall", Vector3.new(0.9, 0.9, 0.9), CFrame.new(e[1], h + 0.35, e[2]), GOLD, Enum.Material.Metal, "Ball")
				part(root, "RefBarPoleLantern", Vector3.new(1.0, 1.25, 1.0), CFrame.new(e[1], h - 1.5, e[2]), Color3.fromRGB(255, 214, 92), Enum.Material.Neon, "Ball")
			end
			local n = 13
			for i = 0, n - 1 do
				local t = i / (n - 1)
				local x = x1 + (x2 - x1) * t
				local z = z1 + (z2 - z1) * t
				local y = h - 0.4 - math.sin(t * math.pi) * 1.5
				local yaw = math.atan2(x2 - x1, z2 - z1)
				part(root, "RefBarStringPennant", Vector3.new(1.25, 1.65, 0.12),
					CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(math.pi, 0, 0),
					MULTI[1 + (i % #MULTI)], Enum.Material.Fabric, "Wedge")
			end
		end
		local function lanternPole(x, z)
			part(root, "RefBarLampPost", Vector3.new(0.5, 8.6, 0.5), CFrame.new(x, 4.3, z), WOOD, Enum.Material.Wood)
			part(root, "RefBarLampArm", Vector3.new(2.0, 0.36, 0.36), CFrame.new(x, 8.5, z), WOOD2, Enum.Material.Wood)
			part(root, "RefBarLamp", Vector3.new(1.15, 1.4, 1.15), CFrame.new(x, 7.55, z), Color3.fromRGB(255, 220, 110), Enum.Material.Neon, "Ball")
			part(root, "RefBarLampCap", Vector3.new(0.34, 0.85, 0.85), CFrame.new(x, 8.4, z), CORAL, Enum.Material.Metal, "Cyl")
				.CFrame = CFrame.new(x, 8.4, z) * CFrame.Angles(0, 0, math.pi / 2)
		end
				stall(-10, 46, 0.5071, TEAL, CREAM, CORAL, "COLORS", "paint", TEAL, CORAL)
		stall(38, 62, -1.5182, CORAL, CREAM, TEAL, "GEAR UP", "paint", CORAL, TEAL)
		sellScale(32, 54, -1.2679, "paint")
				plaza(4, 60, 0.1, 6, 4, 3.6)
				pennantString(5.4, 46.2, 18.6, 63.8, 12)
				lanternPole(-2, 52)
		lanternPole(14, 66)
		lanternPole(26, 40)
		lanternPole(8, 44)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("REFBAR market parts=%d", n))
	end
end)()

-- ===== FACADE DETAIL PASS (2026-12-31, Bobby: buildings read 2000s
-- Roblox vs the UI) ===== Spawn-facing main building gets layered
-- trim: cornice dentils, pilaster caps, window frames/mullions/sills,
-- awning scallops, sign dressing, roof crest/shingles, material
-- bands. Perf-aware: ~130 parts, anchored, no collide/query/touch,
-- no shadows on trim, no new lights.
;(function()
	local WS = game:GetService("Workspace")
	if WS:FindFirstChild("FacadePass") then return end
	local root = Instance.new("Model"); root.Name = "FacadePass"; root.Parent = WS
	local n = 0
	local function part(name, size, cf, color, mat, shape)
		local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
		p.Name = name; p.Size = size; p.CFrame = cf; p.Color = color
		p.Material = mat or Enum.Material.SmoothPlastic
		if shape == "Ball" then p.Shape = Enum.PartType.Ball
		elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false; p.Parent = root
		n += 1
		return p
	end
	local function box(name, x, y, z, sx, sy, sz, color, mat, ry)
		return part(name, Vector3.new(sx, sy, sz),
			CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0), color, mat)
	end
	local TEAL = Color3.fromRGB(20, 150, 160)
	local CREAM = Color3.fromRGB(250, 244, 228)
	local WOOD = Color3.fromRGB(150, 105, 70)
	-- shop front z=-58.3, cx=-70, width 74, parapet y~18.6
	box("FacadeCornice2", -70, 17.0, -57.7, 76, 0.55, 1.5, CREAM, Enum.Material.Marble)
	for i = 0, 17 do -- dentil row under cornice
		box("FacadeDentil", -104 + i * 4, 16.45, -57.75, 1.7, 0.6, 1.1, TEAL, Enum.Material.Slate)
	end
	for _, px in ipairs({ -105.5, -63.5, -35 }) do -- pilaster cap + base
		box("PilasterCap", px, 11.2, -57.8, 4.2, 0.8, 1.3, CREAM, Enum.Material.Marble)
		box("PilasterBase", px, 0.9, -57.8, 4.2, 1.8, 1.3, Color3.fromRGB(154, 96, 76), Enum.Material.Brick)
	end
	-- exterior colour-swatch grid on the plain swatch wing (x -53..-33)
	local SW = { Color3.fromRGB(255, 90, 90), Color3.fromRGB(255, 180, 60),
		Color3.fromRGB(255, 230, 90), Color3.fromRGB(90, 220, 130),
		Color3.fromRGB(70, 170, 255), Color3.fromRGB(170, 110, 255) }
	for r = 0, 2 do for c = 0, 5 do
		box("FacadeSwatch", -50 + c * 3.4, 9.2 - r * 3.1, -57.85, 2.9, 2.6, 0.35,
			SW[(c + r * 2) % #SW + 1], Enum.Material.SmoothPlastic)
	end end
	box("SwatchFrame", -41.5, 10.9, -57.9, 23, 0.6, 0.5, WOOD, Enum.Material.Wood)
	-- flower boxes under the glass bay with paint-colour blooms
	for _, fx in ipairs({ -96, -84, -72 }) do
		box("WindowBox", fx, 2.2, -57.4, 10, 1.6, 1.8, WOOD, Enum.Material.WoodPlanks)
		for i = 0, 4 do
			part("WindowBloom", Vector3.new(1.5, 1.5, 1.5),
				CFrame.new(fx - 4 + i * 2, 3.4, -57.4), SW[(i + fx) % #SW + 1],
				Enum.Material.SmoothPlastic, "Ball")
		end
	end
	-- east side wall (faces plaza): three trimmed windows + mini awnings
	for i = 0, 2 do
		local wz = -88 + i * 11
		box("SideWinFrame", -33.1, 9.5, wz, 0.5, 7.4, 6.4, CREAM, Enum.Material.Marble)
		box("SideWinGlass", -32.95, 9.5, wz, 0.35, 6.6, 5.6,
			Color3.fromRGB(170, 220, 240), Enum.Material.Glass)
		box("SideWinMullion", -32.8, 9.5, wz, 0.3, 6.6, 0.45, WOOD, Enum.Material.Wood)
		box("SideWinSill", -32.9, 5.6, wz, 0.9, 0.55, 7.2, CREAM, Enum.Material.Marble)
		box("SideWinAwning", -32.2, 13.6, wz, 2.6, 0.35, 7.4,
			i % 2 == 0 and TEAL or CREAM, Enum.Material.Fabric)
	end
	-- roof: shingle strips on parapet + paint-can finials at corners
	for i = 0, 5 do
		box("RoofShingleStrip", -70, 19.45, -94 + i * 6.4, 76, 0.28, 3.2,
			i % 2 == 0 and Color3.fromRGB(18, 130, 140) or TEAL, Enum.Material.Slate)
	end
	for _, fx in ipairs({ -105, -35 }) do
		part("CanFinial", Vector3.new(3.4, 4.2, 3.4),
			CFrame.new(fx, 21.2, -58) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(240, 242, 245), Enum.Material.Metal, "Cyl")
		part("CanFinialPaint", Vector3.new(3.5, 1.2, 3.5),
			CFrame.new(fx, 23.2, -58) * CFrame.Angles(0, 0, math.pi / 2),
			SW[fx < -70 and 1 or 5], Enum.Material.SmoothPlastic, "Cyl")
	end
	print(string.format("FACADE pass parts=%d", n))
end)()


-- Crew C detail: open paint-can trio + stir sticks in front of the
-- demo wall, between the hired-crew rig spots (37,38.2; rigs at
-- x30/x44 z35.4, spawn corridor x~0 clear). Modeled cans: body,
-- wet paint top, rim, drip, label band; decor only, no sign.
do
	local g = model(worldRoot, "CrewCPaintCans")
	local cols = { Color3.fromRGB(64, 140, 120), Color3.fromRGB(196, 84, 52),
		Color3.fromRGB(240, 196, 84) }
	for i = 0, 2 do
		local cx, cz = 35.9 + i * 1.35, 38.2 + (i % 2) * 0.5
		P(g, Vector3.new(1.5, 1.15, 1.15),
			CFrame.new(cx, 0.75, cz) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(226, 228, 232), Enum.Material.Metal,
			{ name = "PaintCan", query = false, shadow = true, shape = Enum.PartType.Cylinder })
		P(g, Vector3.new(0.1, 1.02, 1.02),
			CFrame.new(cx, 1.52, cz) * CFrame.Angles(0, 0, math.pi / 2),
			cols[i + 1], Enum.Material.SmoothPlastic,
			{ name = "WetPaintTop", query = false, shape = Enum.PartType.Cylinder })
		P(g, Vector3.new(0.55, 1.18, 1.18),
			CFrame.new(cx, 0.8, cz) * CFrame.Angles(0, 0, math.pi / 2),
			cols[i + 1], Enum.Material.SmoothPlastic,
			{ name = "CanLabelBand", query = false, shape = Enum.PartType.Cylinder })
		box(g, cx + 0.45, 1.15, cz + 0.5, 0.16, 0.7, 0.1, cols[i + 1],
			Enum.Material.SmoothPlastic, 0, { name = "PaintDrip", query = false })
		box(g, cx - 0.2, 1.85, cz, 0.14, 1.1, 0.3, Color3.fromRGB(170, 128, 82),
			Enum.Material.Wood, i * 35, { name = "StirStick", query = false })
	end
	box(g, 37.1, 0.06, 38.45, 4.6, 0.1, 2.6, Color3.fromRGB(232, 226, 210),
		Enum.Material.Fabric, 4, { name = "DropCloth", query = false })
end

-- ===== HUB COMPACT + DECLUTTER (2027-01-01, Bobby) =====
-- Hub was a ~520x420 city block: shop/trophies 100-220 studs from
-- spawn, market stalls + duplicate signs crowding spawn, deco
-- buildings/billboards/mini-props everywhere. This pass runs once
-- at boot after every dressing pass: deletes clutter roots, moves
-- shop/trophy/wash-equivalent buildings in close to spawn (model
-- parts + NPC/vehicle homes shift together), culls scatter outside
-- the compact rect, keeps one sign per building/station, clears
-- the walk corridors, and finishes the edge with ground + hedge +
-- paths so the smaller hub reads intentional. Gameplay anchors
-- (shop prompt, buy radius via CONFIG.ShopPos, trophy
-- plaques/prompts) move with their buildings; job sites untouched.
-- closure: main chunk is at the 200-local cap in several games;
-- upvalues (npcs/vehicle registries/refillPoints) still capture.
;(function()
	local WS = game:GetService("Workspace")
	local removed, movedParts = 0, 0
	local function partsOf(inst)
		local t = {}
		if inst:IsA("BasePart") then t[#t + 1] = inst end
		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("BasePart") then t[#t + 1] = d end
		end
		return t
	end
	local function kill(inst)
		if inst and inst.Parent then
			removed += #partsOf(inst)
			inst:Destroy()
		end
	end
	local function findPath(path)
		local cur = WS
		for seg in string.gmatch(path, "[^/]+") do
			cur = cur and cur:FindFirstChild(seg)
			if not cur then return nil end
		end
		return cur
	end
	local function killRoot(name) kill(WS:FindFirstChild(name)) end
	local function killPath(path) kill(findPath(path)) end
	local function killNamed(root, names)
		if not root then return end
		local function walk(inst)
			for _, c in ipairs(inst:GetChildren()) do
				if names[c.Name] then kill(c) else walk(c) end
			end
		end
		walk(root)
	end
	local function moveInst(inst, dx, dz)
		if not inst then return end
		local delta = Vector3.new(dx, 0, dz)
		for _, p in ipairs(partsOf(inst)) do
			p.CFrame = p.CFrame + delta
			movedParts += 1
		end
	end
	local function movePath(path, dx, dz) moveInst(findPath(path), dx, dz) end
	local function inRect(x, z, r) return x >= r[1] and x <= r[3] and z >= r[2] and z <= r[4] end
	local function moveNamed(root, name, dx, dz)
		if not root then return end
		for _, d in ipairs(root:GetDescendants()) do
			if d.Name == name and d:IsA("BasePart") then moveInst(d, dx, dz) end
		end
	end
	local function movePartsInRect(root, rect, dx, dz)
		if not root then return end
		for _, p in ipairs(partsOf(root)) do
			if inRect(p.Position.X, p.Position.Z, rect) then moveInst(p, dx, dz) end
		end
	end
	local function hasNpcAncestor(p)
		local cur = p
		while cur do
			if cur.Name == "NPC" or cur.Name == "NpcPart"
				or string.find(cur.Name, "NPC_", 1, true) then return true end
			cur = cur.Parent
		end
		return false
	end
	-- delete parts outside rect; onlyNames/keepNames filter by part name
	local function cullOutside(root, rect, onlyNames, keepNames)
		if not root then return end
		for _, p in ipairs(partsOf(root)) do
			if p.Parent and (not onlyNames or onlyNames[p.Name])
				and not (keepNames and keepNames[p.Name])
				and not hasNpcAncestor(p) then
				local pos = p.Position
				if not inRect(pos.X, pos.Z, rect) then kill(p) end
			end
		end
	end
	-- deterministic thinning of scatter/mini props: keep 1 in `mod`
	local function thin(root, names, mod)
		if not root then return end
		for _, p in ipairs(partsOf(root)) do
			if p.Parent and names[p.Name] then
				local h = math.floor(p.Position.X * 3 + p.Position.Z * 7) % mod
				if h ~= 0 then kill(p) end
			end
		end
	end
	-- thin whole scatter models (trees/cans/plants): name -> keep 1 in mod
	local function thinModels(root, mods)
		if not root then return end
		local function walk(inst)
			for _, c in ipairs(inst:GetChildren()) do
				local mod = mods[c.Name]
				if mod and not c:IsA("BasePart") then
					local ps = partsOf(c)
					if #ps > 0 then
						local h = math.floor(ps[1].Position.X * 3 + ps[1].Position.Z * 7) % mod
						if h ~= 0 then kill(c) end
					end
				else
					walk(c)
				end
			end
		end
		walk(root)
	end
	-- sign cluster: board part + nearby frame/backer/cap/rail siblings
	local function signSiblings(part)
		local out = { part }
		local parent = part.Parent
		if parent then
			for _, c in ipairs(parent:GetChildren()) do
				if c ~= part and c:IsA("BasePart")
					and (string.find(c.Name, "Sign", 1, true) or string.find(c.Name, "sign", 1, true)) then
					local d = c.Position - part.Position
					if math.abs(d.X) < 2.5 and math.abs(d.Z) < 2.5 and math.abs(d.Y) < 4 then
						out[#out + 1] = c
					end
				end
			end
		end
		return out
	end
	local function signPartsByText(root, texts)
		local found, seen = {}, {}
		if not root then return found end
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("TextLabel") and texts[d.Text] then
				local anc = d.Parent
				while anc and not anc:IsA("BasePart") do anc = anc.Parent end
				if anc and not seen[anc] then
					seen[anc] = true
					found[#found + 1] = anc
				end
			end
		end
		return found
	end
	local function killSignTexts(root, texts)
		for _, part in ipairs(signPartsByText(root, texts)) do
			for _, p in ipairs(signSiblings(part)) do kill(p) end
		end
	end
	local function moveSignTexts(root, texts, dx, dz)
		for _, part in ipairs(signPartsByText(root, texts)) do
			for _, p in ipairs(signSiblings(part)) do moveInst(p, dx, dz) end
		end
	end
	-- duplicate back posters + default-name billboards (bin labels);
	-- NPC speech bubbles are named and stay
	local function killSignClutter(root)
		if not root then return end
		killNamed(root, { SignBackPoster = true })
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("BillboardGui") and d.Name == "BillboardGui" then kill(d) end
		end
	end
	-- clear small collidable props off a walk corridor
	local function clearCorridor(root, ax, az, bx, bz, halfW, keepNames)
		if not root then return end
		local vx, vz = bx - ax, bz - az
		local len2 = vx * vx + vz * vz
		for _, p in ipairs(partsOf(root)) do
			if p.Parent and p.CanCollide and not (keepNames and keepNames[p.Name]) then
				local s = p.Size
				if math.max(s.X, s.Y, s.Z) < 7 and p.Position.Y < 6 and p.Position.Y > 0.4 then
					local t = len2 > 0 and ((p.Position.X - ax) * vx + (p.Position.Z - az) * vz) / len2 or 0
					t = math.clamp(t, 0, 1)
					local dx = p.Position.X - (ax + vx * t)
					local dz = p.Position.Z - (az + vz * t)
					if dx * dx + dz * dz < halfW * halfW then kill(p) end
				end
			end
		end
	end
	-- NPC entries: shift every stored home/pos field with the model
	local function npcHome(e)
		if type(e.x) == "number" and type(e.z) == "number" then return e.x, e.z end
		if e.homePos then return e.homePos.X, e.homePos.Z end
		if e.pos then return e.pos.X, e.pos.Z end
		if e.model then
			local ps = partsOf(e.model)
			if #ps > 0 then
				local sx, sz = 0, 0
				for _, p in ipairs(ps) do sx += p.Position.X sz += p.Position.Z end
				return sx / #ps, sz / #ps
			end
		end
		return nil, nil
	end
	local function shiftNpc(e, dx, dz)
		local delta = Vector3.new(dx, 0, dz)
		if e.pos then e.pos = e.pos + delta end
		if e.homePos then e.homePos = e.homePos + delta end
		if type(e.x) == "number" then e.x += dx end
		if type(e.z) == "number" then e.z += dz end
		if e.headBase then e.headBase = e.headBase + delta end
		if e.base and typeof(e.base) == "CFrame" then e.base = e.base + delta end
		if e.homeBase and typeof(e.homeBase) == "CFrame" then e.homeBase = e.homeBase + delta end
		if e.root and typeof(e.root) == "CFrame" then e.root = e.root + delta end
		if e.path then for i, v in ipairs(e.path) do e.path[i] = v + delta end end
		if e.patrol then
			for _, pt in ipairs(e.patrol) do pt[1] += dx pt[2] += dz end
		end
		if e.headGroup then
			for _, h in ipairs(e.headGroup) do if h.base then h.base = h.base + delta end end
		end
		if e.arms then
			for _, a in ipairs(e.arms) do
				if a.armBase then a.armBase = a.armBase + delta end
				if a.mittenBase then a.mittenBase = a.mittenBase + delta end
			end
		end
		if e.walk and type(e.walk) == "table" then
			if e.walk.ax then e.walk.ax += dx e.walk.bx += dx end
			if e.walk.az then e.walk.az += dz e.walk.bz += dz end
		end
		if e.model then moveInst(e.model, dx, dz) end
	end
	local function isHubNpc(e)
		return not e.inst and not e.siteJob and not e.site and not e.owner
	end
	local function shiftNpcsInRect(list, rect, dx, dz)
		for _, e in ipairs(list) do
			if isHubNpc(e) then
				if e.walk and type(e.walk) == "table" and e.walk.ax then
					e.walk.ax = math.clamp(e.walk.ax, rect[1] + 6, rect[3] - 6)
					e.walk.bx = math.clamp(e.walk.bx, rect[1] + 6, rect[3] - 6)
					e.walk.az = math.clamp(e.walk.az, rect[2] + 6, rect[4] - 6)
					e.walk.bz = math.clamp(e.walk.bz, rect[2] + 6, rect[4] - 6)
				end
				local hx, hz = npcHome(e)
				if hx and inRect(hx, hz, rect) then shiftNpc(e, dx, dz) end
			end
		end
	end
	local function clampNpcs(list, rect)
		for _, e in ipairs(list) do
			if isHubNpc(e) then
				-- clamp walker paths/patrols point by point
				if e.path then
					for i, v in ipairs(e.path) do
						e.path[i] = Vector3.new(
							math.clamp(v.X, rect[1] + 6, rect[3] - 6), v.Y,
							math.clamp(v.Z, rect[2] + 6, rect[4] - 6))
					end
				end
				if e.patrol then
					for _, pt in ipairs(e.patrol) do
						pt[1] = math.clamp(pt[1], rect[1] + 6, rect[3] - 6)
						pt[2] = math.clamp(pt[2], rect[2] + 6, rect[4] - 6)
					end
				end
				if e.walk and type(e.walk) == "table" and e.walk.ax then
					e.walk.ax = math.clamp(e.walk.ax, rect[1] + 6, rect[3] - 6)
					e.walk.bx = math.clamp(e.walk.bx, rect[1] + 6, rect[3] - 6)
					e.walk.az = math.clamp(e.walk.az, rect[2] + 6, rect[4] - 6)
					e.walk.bz = math.clamp(e.walk.bz, rect[2] + 6, rect[4] - 6)
				end
				local hx, hz = npcHome(e)
				if hx and not inRect(hx, hz, rect) then
					local cx = math.clamp(hx, rect[1] + 8, rect[3] - 8)
					local cz = math.clamp(hz, rect[2] + 8, rect[4] - 8)
					shiftNpc(e, cx - hx, cz - hz)
				end
			end
		end
	end
	-- vehicle entries: bounds to the compact rect, home shifts with model
	local function compactVehicles(list, rect, moveName, dx, dz)
		for _, e in ipairs(list) do
			e.bounds = { rect[1] + 4, rect[2] + 4, rect[3] - 4, rect[4] - 4 }
			if moveName and e.model and e.model.Name == moveName then
				local delta = Vector3.new(dx, 0, dz)
				if e.pos then e.pos = e.pos + delta end
				if e.homePos then e.homePos = e.homePos + delta end
			end
		end
	end
	-- giant ground/road slabs centered in the hub extend hundreds
	-- of studs past the rect: resize + recenter them to fit
	local function clampSlabs(root, rect)
		if not root then return end
		local w, d = rect[3] - rect[1], rect[4] - rect[2]
		local cx, cz = (rect[1] + rect[3]) / 2, (rect[2] + rect[4]) / 2
		for _, p in ipairs(partsOf(root)) do
			if p.Parent and p.Position.Y < 2
				and math.abs(p.CFrame.LookVector.X) < 0.1 then
				-- shrink any low slab that pokes past the rect edge
				local sx, sz = p.Size.X, p.Size.Z
				local x0, x1 = p.Position.X - sx / 2, p.Position.X + sx / 2
				local z0, z1 = p.Position.Z - sz / 2, p.Position.Z + sz / 2
				if x0 < rect[1] - 2 or x1 > rect[3] + 2 or z0 < rect[2] - 2 or z1 > rect[4] + 2 then
					x0 = math.max(x0, rect[1] - 2) x1 = math.min(x1, rect[3] + 2)
					z0 = math.max(z0, rect[2] - 2) z1 = math.min(z1, rect[4] + 2)
					if x1 - x0 > 0.5 and z1 - z0 > 0.5 then
						p.Size = Vector3.new(x1 - x0, p.Size.Y, z1 - z0)
						p.CFrame = p.CFrame + Vector3.new(
							(x0 + x1) / 2 - p.Position.X, 0, (z0 + z1) / 2 - p.Position.Z)
					else
						kill(p)
					end
				end
			end
		end
	end
	-- finish: ground slab + hedge edge + readable paths
	local function finishHub(rect, groundColor, hedgeColor, pathColor, paths)
		local g = Instance.new("Model")
		g.Name = "HubCompact"
		g.Parent = WS
		local function slab(name, x, y, z, sx, sy, sz, color, yaw)
			local p = Instance.new("Part")
			p.Name = name
			p.Size = Vector3.new(sx, sy, sz)
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, yaw or 0, 0)
			p.Color = color
			p.Material = Enum.Material.SmoothPlastic
			p.Anchored = true
			p.CanCollide = true
			p.Parent = g
			return p
		end
		local cx, cz = (rect[1] + rect[3]) / 2, (rect[2] + rect[4]) / 2
		local w, d = rect[3] - rect[1], rect[4] - rect[2]
		slab("CompactGround", cx, -0.62, cz, w + 4, 1, d + 4, groundColor)
		slab("HedgeN", cx, 1.1, rect[2], w, 2.2, 2, hedgeColor)
		slab("HedgeS", cx, 1.1, rect[4], w, 2.2, 2, hedgeColor)
		slab("HedgeW", rect[1], 1.1, cz, 2, 2.2, d, hedgeColor)
		slab("HedgeE", rect[3], 1.1, cz, 2, 2.2, d, hedgeColor)
		slab("HedgeTopN", cx, 2.35, rect[2], w, 0.3, 2.4, hedgeColor)
		slab("HedgeTopS", cx, 2.35, rect[4], w, 0.3, 2.4, hedgeColor)
		slab("HedgeTopW", rect[1], 2.35, cz, 2.4, 0.3, d, hedgeColor)
		slab("HedgeTopE", rect[3], 2.35, cz, 2.4, 0.3, d, hedgeColor)
		for _, seg in ipairs(paths) do
			local ax, az, bx, bz = seg[1], seg[2], seg[3], seg[4]
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			if len > 4 then
				local p = slab("CompactPath", (ax + bx) / 2, 0.07, (az + bz) / 2,
					6, 0.14, len, pathColor, math.atan2(bx - ax, bz - az))
				p.CanCollide = false
			end
		end
		return g
	end
	local function report(tag, rect)
		local n = 0
		for _, p in ipairs(partsOf(WS)) do
			if inRect(p.Position.X, p.Position.Z, rect) then n += 1 end
		end
		print(string.format(
			"HUBCOMPACT %s removed=%d movedParts=%d partsInRect=%d rect=[%d,%d..%d,%d]",
			tag, removed, movedParts, n, rect[1], rect[2], rect[3], rect[4]))
	end
	-- PAINTING: spawn (0,64) plaza (24,40); shop was (-70,-60),
	-- trophy hall x99..143. Compact rect 176x116.
	local RECT = { -88, -28, 88, 88 }
	local world = findPath("PaintingWorld")
	killRoot("RefBarMarket") -- stalls/signs crowding spawn
	killRoot("FacadePass") -- facade mini-trim (would strand on move)
	for _, n in ipairs({ "DecoHouseA", "DecoHouseB", "DecoHouseC", "DecoHouseD",
		"Deep3", "Deep5", "Deep6", "Deep7", "PaintVan" }) do
		killPath("PaintingWorld/" .. n) -- city blocks + giant sculptures + extra sign clusters
	end
	killNamed(world, { HorizonHouse = true, Scaffold = true,
		Wave3SpawnString = true, Wave3SpawnPennant = true,
		Wave5PennantTip = true, SwatchPost = true }) -- bunting/posts in spawn sightline -- far scaffolds/horizon houses
	-- shop: move building + its people in close (sign -> (-30,9),
	-- ShopPos/prompt already re-pointed in CONFIG above)
	shiftNpcsInRect(npcs, { -125, -100, -10, -40 }, 40, 66)
	movePath("PaintingWorld/PaintShop", 40, 66)
	-- thin the 88 paint-can shelf props to a readable row
	thinModels(findPath("PaintingWorld/PaintShop"), { PaintCan = 3 })
	killNamed(findPath("PaintingWorld/PaintShop"), { Ladder = true })
	-- trophy hall east of the plaza, entrance facing spawn
	movePath("PaintingWorld/TrophyHall", -64, -4)
	-- paint truck parked north of plaza, clear of corridors
	shiftNpcsInRect(npcs, { 25, -72, 85, -32 }, -6, 58)
	movePath("PaintingWorld/PaintTruck", -6, 58)
	-- one sign per building/station
	killSignClutter(world)
	killSignTexts(world, {
		["PAINT"] = true, ["COLOR WALL"] = true, ["TINT BAR"] = true,
		["OPEN"] = true, ["TRUECOAT PAINT CO"] = true,
		["TRUECOAT PAINTING"] = true,
		["FUTURE: APARTMENT BLOCK"] = true, ["FUTURE: SCHOOL"] = true,
		["MAPLE SCHOOL"] = true, ["FUTURE: CHURCH"] = true,
	})
	-- scatter: cull outside rect, thin mini props inside
	cullOutside(world, RECT)
	thin(world, { TexSpeckle = true, GrassTuft = true, Flower = true,
		FlowerHead = true, Bush = true, R6SplatterDrop = true,
		R6PotBloom = true, MulchDisc = true, HedgeBlob = true,
		Wave5EntryBedRim = true, Wave5EntryBedSoil = true }, 2)
	thinModels(world, { Tree = 2, SpawnTree = 2 })
	clearCorridor(world, 0, 64, 24, 46, 4.5, { NpcPart = true })
	clearCorridor(world, 0, 64, -30, 20, 4.5, { NpcPart = true })
	clearCorridor(world, 0, 64, 54, 52, 4.5, { NpcPart = true })
	clampNpcs(npcs, RECT)
	compactVehicles(VEH.list, RECT)
	clampSlabs(world, RECT)
	finishHub(RECT, Color3.fromRGB(96, 168, 84), Color3.fromRGB(52, 120, 62),
		Color3.fromRGB(232, 220, 196),
		{ { 0, 64, 24, 48 }, { 0, 64, -30, 22 }, { 24, 48, 54, 52 }, { 0, 64, -12, 30 } })
	report("painting", RECT)
end)()

---------------------------------------------------------------- DETAIL WAVE (2027-01-01 crew audit)
-- Rolling scaffold + cut-in station west of spawn (-40,50), clear of
-- the spawn->shop / spawn->plaza corridors: tube frame with X-braces,
-- plank deck with wood texture, caster wheels with brakes, guard rail,
-- paint tray + roller + cut-in brush + taped swatch cards on the deck,
-- ladder rungs up the end frame. One readable hero, no sign/board
-- (SHOP tab owns gear), collide on frame/deck only, rest query=false.
-- Built after hub-compact so the cull cannot eat it.
do
	local m = model(worldRoot, "RollingScaffold")
	local cx, cz = -40, 50
	local tube = Color3.fromRGB(240, 170, 40)
	local steel = Color3.fromRGB(120, 128, 138)
	box(m, cx, 0.16, cz, 12, 0.32, 9, Color3.fromRGB(196, 188, 172),
		Enum.Material.Concrete, 0, { name = "ScaffoldPad", collide = true, tex = "concrete", texFaces = "Top" })
	for _, sx in ipairs({ -4.4, 4.4 }) do
		for _, sz in ipairs({ -2.6, 2.6 }) do
			P(m, Vector3.new(0.5, 9.6, 0.5), CFrame.new(cx + sx, 5.2, cz + sz),
				tube, Enum.Material.Metal, { name = "ScaffoldPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			P(m, Vector3.new(0.5, 1.7, 1.7), CFrame.new(cx + sx, 0.85, cz + sz) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(34, 36, 42), Enum.Material.Rubber,
				{ name = "ScaffoldCaster", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(0.56, 0.65, 0.65), CFrame.new(cx + sx, 0.85, cz + sz) * CFrame.Angles(0, 0, math.rad(90)),
				steel, Enum.Material.Metal, { name = "ScaffoldCasterHub", shape = Enum.PartType.Cylinder, query = false })
			box(m, cx + sx, 1.85, cz + sz + 0.75, 0.8, 0.22, 0.7, Color3.fromRGB(220, 60, 50),
				Enum.Material.SmoothPlastic, 0, { name = "ScaffoldBrake", query = false })
		end
		-- end-frame rungs (the ladder) + top rail
		for i = 0, 3 do
			P(m, Vector3.new(5.2, 0.34, 0.34), CFrame.new(cx + sx, 2.6 + i * 2.1, cz) * CFrame.Angles(0, math.rad(90), 0),
				steel, Enum.Material.Metal, { name = "ScaffoldRung", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- long side rails + X-braces both sides
	for _, sz in ipairs({ -2.6, 2.6 }) do
		for _, ry in ipairs({ 3.4, 9.9 }) do
			P(m, Vector3.new(8.8, 0.4, 0.4), CFrame.new(cx, ry, cz + sz) * CFrame.Angles(0, 0, math.rad(90)),
				tube, Enum.Material.Metal, { name = "ScaffoldRail", shape = Enum.PartType.Cylinder, query = false })
		end
		for _, sgn in ipairs({ 1, -1 }) do
			P(m, Vector3.new(0.3, 10.6, 0.3), CFrame.new(cx, 6.4, cz + sz) * CFrame.Angles(0, 0, math.rad(sgn * 52)),
				steel, Enum.Material.Metal, { name = "ScaffoldBrace", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- plank deck (wood texture) + toe boards
	for i = 0, 3 do
		box(m, cx, 8.35, cz - 2.1 + i * 1.4, 9.6, 0.42, 1.3, Color3.fromRGB(196, 152, 104),
			Enum.Material.WoodPlanks, 0, { name = "ScaffoldPlank", collide = true, shadow = true, tex = "wood", texFaces = "Top" })
	end
	for _, sz in ipairs({ -2.75, 2.75 }) do
		box(m, cx, 8.95, cz + sz, 9.6, 0.8, 0.3, tube, Enum.Material.Metal, 0,
			{ name = "ScaffoldToeBoard", query = false })
	end
	-- on the deck: tray with wet paint, roller, cut-in brush, cans, swatches
	box(m, cx - 2.6, 8.75, cz - 0.8, 3.4, 0.4, 2.4, steel, Enum.Material.Metal, 6,
		{ name = "ScaffoldTray", query = false })
	box(m, cx - 3.3, 8.98, cz - 0.8, 1.7, 0.12, 2.0, Color3.fromRGB(96, 168, 140),
		Enum.Material.SmoothPlastic, 6, { name = "ScaffoldTrayPaint", query = false, refl = 0.35 })
	P(m, Vector3.new(0.55, 2.2, 2.2), CFrame.new(cx - 1.4, 9.25, cz - 0.8) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(96, 168, 140), Enum.Material.Fabric, { name = "ScaffoldRoller", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.3, 2.6, 0.3), CFrame.new(cx - 0.2, 8.95, cz - 0.8) * CFrame.Angles(0, 0, math.rad(78)),
		Color3.fromRGB(140, 96, 60), Enum.Material.Wood, { name = "ScaffoldRollerHandle", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx + 1.6, 8.8, cz + 1.2, 0.5, 0.35, 2.6, Color3.fromRGB(140, 96, 60),
		Enum.Material.Wood, -18, { name = "ScaffoldBrushHandle", query = false })
	box(m, cx + 1.15, 8.82, cz + 2.35, 1.15, 0.3, 0.9, Color3.fromRGB(232, 120, 90),
		Enum.Material.Fabric, -18, { name = "ScaffoldBrushTip", query = false })
	for i, cc in ipairs({ Color3.fromRGB(96, 168, 140), Color3.fromRGB(232, 120, 90), Color3.fromRGB(90, 140, 210) }) do
		P(m, Vector3.new(1.5, 1.7, 1.5), CFrame.new(cx + 3.1, 9.4, cz - 1.7 + (i - 1) * 1.75),
			Color3.fromRGB(210, 214, 220), Enum.Material.Metal, { name = "ScaffoldCan", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.54, 0.85, 1.54), CFrame.new(cx + 3.1, 9.15, cz - 1.7 + (i - 1) * 1.75),
			cc, Enum.Material.SmoothPlastic, { name = "ScaffoldCanLabel", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.3, 0.18, 1.3), CFrame.new(cx + 3.1, 10.3, cz - 1.7 + (i - 1) * 1.75),
			cc, Enum.Material.SmoothPlastic, { name = "ScaffoldCanPaint", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
	end
	for i = 0, 4 do -- taped swatch cards fanned on the toe board
		box(m, cx - 3.6 + i * 1.05, 9.65, cz + 2.78, 0.9, 1.25, 0.08,
			({ Color3.fromRGB(96, 168, 140), Color3.fromRGB(240, 206, 110), Color3.fromRGB(232, 120, 90),
				Color3.fromRGB(90, 140, 210), Color3.fromRGB(196, 140, 180) })[i + 1],
			Enum.Material.SmoothPlastic, (i - 2) * 7, { name = "ScaffoldSwatch", query = false })
		box(m, cx - 3.6 + i * 1.05, 10.32, cz + 2.8, 0.5, 0.28, 0.1, Color3.fromRGB(90, 160, 220),
			Enum.Material.Fabric, (i - 2) * 7, { name = "ScaffoldTape", query = false, transp = 0.25 })
	end
	-- drop cloth with splatters under the scaffold
	box(m, cx, 0.38, cz, 10.5, 0.1, 7.5, Color3.fromRGB(240, 236, 226),
		Enum.Material.Fabric, 3, { name = "ScaffoldDropCloth", query = false })
	for i = 0, 7 do
		local a = i * 2.4
		P(m, Vector3.new(0.08, 0.9 + (i % 3) * 0.4, 0.9 + (i % 3) * 0.4),
			CFrame.new(cx + math.cos(a) * 3.6, 0.46, cz + math.sin(a) * 2.4) * CFrame.Angles(0, 0, math.rad(90)),
			({ Color3.fromRGB(96, 168, 140), Color3.fromRGB(232, 120, 90), Color3.fromRGB(90, 140, 210) })[i % 3 + 1],
			Enum.Material.SmoothPlastic, { name = "ScaffoldSplatter", shape = Enum.PartType.Cylinder, query = false, transp = 0.2 })
	end
end
