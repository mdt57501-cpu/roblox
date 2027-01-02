-- Lumberjack / Sawmill Simulator (server) -- ServerScriptService, one Script.
-- DETAIL PASS (map kept: fixed-ground layout unchanged): bark-strip trunks,
-- blob-tier canopies, mulch/leaf-speckle forest floor, stump rings, round
-- posts + caged lanterns, mill siding/shingles/sawdust. Verb polish: timed
-- swing at the notch (crit damage), notch wedge + fall-direction arrow on
-- damaged trees (tree falls the way you face on the felling swing),
-- sawmill slice-drag bonus. Procedural texture only, no asset IDs.
-- Ground collision: every ground part collide=true + SafetyFloor + fall
-- rescue (fall-through lesson) -- audited 100% headlessly.
-- FIX (fall-through): ground/path/area parts now pass collide=true. The
-- part() helper defaults CanCollide to false (collide == true), and the
-- v2 ground calls omitted the flag, so only the 10x10 spawn pad was solid
-- and stepping off it dropped the player through the world (the script
-- also deletes the .rbxlx SafetyBaseplate). SafetyFloor + fall rescue
-- added below as belt-and-braces.
-- v2 deep pass: axe tool w/ tiers, detailed species trees + falling-tree
-- animation, sawmill with conveyor/water wheel/smoke, NPC lumberjacks,
-- deer + birds, quests, achievements, wood collection, helper lumberjack,
-- prestige, rotating bonus grove, golden-tree events.
-- Core loop unchanged: stand near a tree to auto-chop, sell at the Sawmill.
-- Round 5: driveable log truck (hold-E, WASD/mobile, per-unlock gate
-- bounds so it can never bypass Oak/Redwood gates; sell-on-pad works
-- while driving, swing/slice/auto-chop do not) + Sawmill Line upgrade
-- (slice cap/window scale; late-game sink). Map/layout unchanged.
-- Round 6: truck passenger seat (gate-clamped to passenger unlock),
-- auto-return (flag OFF), co-op crew alpha (flag OFF, shared forest/
-- mill), daily/weekly contracts, seasonal autumn/redwood framework
-- (flag OFF). Prestige/daily already shipped.
-- Round 7: real crew invite roster/popup (flag OFF), Autumn Festival
-- seasonal decor (flag OFF, cap 300, toggle-cleanup; autumn chosen
-- over winter to match the framework), detail x2, first-5 fixes.
-- Round 8: Winter Timber second-season decor (flag OFF), weather
-- ambience (visual only, flag OFF), golden->dusk cycle + NPC dusk
-- schedule, trophy wall/summary, accessibility settings, detail x2.
-- Ground untouched: all R8 parts non-collidable, audit stays 100%.
-- Jan 1 (Bobby): all vehicles decoration only -- log truck stays parked
-- on the road east of the yard, no Drive prompts, no driving; chopping/
-- slicing/selling on foot unchanged. DriveInput kept for client load.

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

pcall(function() Workspace.StreamingEnabled = false end) -- whole forest/mill must stay loaded; see README perf note

local STORE_NAME = "LumberMillSim_v1"
local SELL_POS = Vector3.new(-118, 3, 0)
local SELL_RADIUS = 15
local CHOP_RADIUS = 11
local CHOP_INTERVAL = 0.85 -- auto-chop fallback; timed manual swings hit harder/faster
local COMBO_WINDOW = 8 -- seconds to keep a felling streak (R5 feel: was 6)
-- Round 5 signature event + retention (uniform protocol, R5-KIT.md).
local GROVE_FIRST, GROVE_EVERY, GROVE_LENGTH = 420, 600, 120
-- Day1 ~ first upgrade (35-40), day7 = first area unlock (Oak 1,800).
local DAILY_REWARDS = { 40, 90, 180, 350, 650, 1100, 1800 }
local MILESTONES = { -- lifetime playSeconds -> coins (daily day2..day7+ scale)
	{ at = 600, reward = 100 }, { at = 1800, reward = 250 },
	{ at = 3600, reward = 500 }, { at = 7200, reward = 1000 },
	{ at = 14400, reward = 2000 }, { at = 28800, reward = 4000 },
}
local CODES = { LAUNCH = 90, TIMBERCREW = 350, TIMBERDAY = 1100 } -- server-only

local AREAS = {
	{ id = "pine", name = "Pine Forest", cx = -50, cz = 0, w = 84, d = 84, cost = 0, hp = 3, logs = 3, logValue = 4,
		treeScale = 1, regrowMin = 15, regrowMax = 24, ground = Color3.fromRGB(62, 128, 58),
		variants = {
			{ name = "Pine", trunk = Color3.fromRGB(96, 63, 39), canopy = Color3.fromRGB(34, 138, 76), style = "pine" },
			{ name = "Spruce", trunk = Color3.fromRGB(84, 56, 36), canopy = Color3.fromRGB(26, 122, 88), style = "pine" },
			{ name = "Fir", trunk = Color3.fromRGB(104, 72, 44), canopy = Color3.fromRGB(56, 160, 80), style = "pine" },
		} },
	{ id = "oak", name = "Oak Grove", cx = 55, cz = 0, w = 84, d = 84, cost = 1800, hp = 11, logs = 5, logValue = 8, -- W3: oak paid LESS/hr than pine at unlock (sim); 6->8
		treeScale = 1.3, regrowMin = 26, regrowMax = 40, ground = Color3.fromRGB(76, 150, 62),
		variants = {
			{ name = "Oak", trunk = Color3.fromRGB(82, 54, 34), canopy = Color3.fromRGB(88, 172, 66), style = "oak" },
			{ name = "Maple", trunk = Color3.fromRGB(96, 62, 40), canopy = Color3.fromRGB(216, 118, 52), style = "oak" },
			{ name = "Birch", trunk = Color3.fromRGB(232, 230, 222), canopy = Color3.fromRGB(140, 210, 100), style = "oak" },
		} },
	{ id = "redwood", name = "Redwood Ridge", cx = 165, cz = 0, w = 90, d = 90, cost = 24000, hp = 30, logs = 12, logValue = 14,
		treeScale = 2.05, regrowMin = 40, regrowMax = 55, ground = Color3.fromRGB(96, 104, 66),
		variants = {
			{ name = "Redwood", trunk = Color3.fromRGB(132, 72, 46), canopy = Color3.fromRGB(42, 128, 72), style = "redwood" },
			{ name = "Sequoia", trunk = Color3.fromRGB(118, 62, 42), canopy = Color3.fromRGB(54, 140, 78), style = "redwood" },
			{ name = "Cedar", trunk = Color3.fromRGB(146, 92, 58), canopy = Color3.fromRGB(76, 154, 84), style = "redwood" },
		} },
}
local AREA_BY_ID = {}
for _, a in ipairs(AREAS) do AREA_BY_ID[a.id] = a end
local WOOD_TOTAL = 9

local UPGRADES = {
	axe = { name = "Axe Power", base = 40, growth = 2.4, max = 12 },
	capacity = { name = "Log Capacity", base = 35, growth = 2.3, max = 12 },
	speed = { name = "Boots (Speed)", base = 50, growth = 2.4, max = 10 },
	value = { name = "Sawmill Value", base = 75, growth = 2.6, max = 12 },
	luck = { name = "Golden Timber", base = 100, growth = 2.5, max = 10 },
	mill = { name = "Sawmill Line", base = 2500, growth = 2.8, max = 8 }, -- R5 late sink: slice cap +3%/lv, window +3s/lv
}
local AXE_TIERS = {
	{ name = "Stone Axe", head = Color3.fromRGB(128, 130, 136), edge = Color3.fromRGB(170, 172, 178), handle = Color3.fromRGB(120, 84, 48), mat = Enum.Material.Slate },
	{ name = "Iron Axe", head = Color3.fromRGB(96, 102, 112), edge = Color3.fromRGB(205, 212, 222), handle = Color3.fromRGB(104, 72, 42), mat = Enum.Material.Metal },
	{ name = "Steel Axe", head = Color3.fromRGB(70, 110, 170), edge = Color3.fromRGB(225, 240, 255), handle = Color3.fromRGB(70, 46, 34), mat = Enum.Material.Metal },
	{ name = "Golden Axe", head = Color3.fromRGB(245, 190, 60), edge = Color3.fromRGB(255, 242, 190), handle = Color3.fromRGB(110, 70, 30), mat = Enum.Material.Metal },
	{ name = "Aurora Axe", head = Color3.fromRGB(130, 255, 220), edge = Color3.fromRGB(230, 170, 255), handle = Color3.fromRGB(50, 30, 90), mat = Enum.Material.Neon },
}
local QUESTS = {
	{ kind = "felled", goal = 5, reward = 50, text = "Fell 5 trees" },
	{ kind = "felled", goal = 20, reward = 120, text = "Fell 20 trees" },
	{ kind = "soldCoins", goal = 500, reward = 150, text = "Sell 500 coins of logs" },
	{ kind = "unlocks", goal = 1, reward = 250, text = "Unlock Oak Grove" },
	{ kind = "oakFelled", goal = 10, reward = 300, text = "Fell 10 Oak Grove trees" },
	{ kind = "helper", goal = 1, reward = 450, text = "Hire a lumberjack helper (Shop)" },
	{ kind = "golden", goal = 3, reward = 600, text = "Fell 3 golden trees" },
	{ kind = "redwoodFelled", goal = 5, reward = 900, text = "Fell 5 Redwood Ridge giants" },
	{ kind = "felled", goal = 250, reward = 1400, text = "Fell 250 trees" },
	{ kind = "species", goal = 6, reward = 1200, text = "Collect 6 wood types" },
	{ kind = "soldCoins", goal = 20000, reward = 3500, text = "Sell 20,000 coins of logs" },
	{ kind = "level", goal = 8, reward = 2000, text = "Reach Level 8" },
	-- round 3 mid/late goals (appended; old questIdx still valid)
	{ kind = "crits", goal = 25, reward = 2500, text = "Land 25 NOTCH CRIT swings" },
	{ kind = "slices", goal = 10, reward = 2500, text = "Slice 10 loads at the sawmill" },
	{ kind = "species", goal = 9, reward = 5000, text = "Collect all 9 wood types" },
	{ kind = "redwoodFelled", goal = 50, reward = 9000, text = "Fell 50 Redwood Ridge giants" },
	{ kind = "soldCoins", goal = 100000, reward = 12000, text = "Sell 100,000 coins of logs" },
	{ kind = "slices", goal = 50, reward = 15000, text = "Slice 50 loads (Sawmill Line pays!)" }, -- R5
}
local ACHIEVEMENTS = {
	{ id = "first_fell", name = "Timber! (first tree)", kind = "felled", goal = 1 },
	{ id = "fell_100", name = "Lumberjack (100 trees)", kind = "felled", goal = 100 },
	{ id = "fell_500", name = "Forest Pro (500 trees)", kind = "felled", goal = 500 },
	{ id = "fell_2000", name = "Legend of the Woods (2,000)", kind = "felled", goal = 2000 },
	{ id = "first_golden", name = "Golden Touch", kind = "golden", goal = 1 },
	{ id = "streak_15", name = "Chop Streak (15 in a row)", kind = "comboBest", goal = 15 },
	{ id = "species_9", name = "Wood Collector (all 9 types)", kind = "species", goal = 9 },
	{ id = "redwood_25", name = "Giant Slayer (25 redwoods)", kind = "redwoodFelled", goal = 25 },
	{ id = "helper_3", name = "Crew Boss (helper Lv3)", kind = "helper", goal = 3 },
	{ id = "prestige_1", name = "Lumber Legend", kind = "prestige", goal = 1 },
	{ id = "lifetime_50k", name = "Timber Tycoon (50K lifetime)", kind = "lifetime", goal = 50000 },
	{ id = "unlocks_2", name = "Whole Forest Open", kind = "unlocks", goal = 2 },
	{ id = "crit_25", name = "Notch Master (25 CRITs)", kind = "crits", goal = 25 },
	{ id = "slice_10", name = "Sawmill Hand (10 slices)", kind = "slices", goal = 10 },
	{ id = "slice_50", name = "Mill Master (50 slices)", kind = "slices", goal = 50 }, -- R5
}
local HELPER_BASE_COST, HELPER_GROWTH, HELPER_MAX = 5000, 3.0, 10
-- W4 concurrency caps + server-size guidance (also in README): ONE helper
-- rig per player (level scales payout, never rig count), 6 authored slots,
-- overflow shares slots ring-offset. Global rig cap bounds NPC anim/replication
-- on big servers: capped players keep helper INCOME (timer-based, rig-
-- independent) and get a rig when one frees (retried in ambient loop).
-- Shared 90-tree forest is the real contention limit, hence 10 players.
local SERVER_GUIDANCE = { recommendedMaxPlayers = 10, maxHelperRigs = 8,
	staticNpcs = 5, helperSlots = 6, staticPointLights = 12 }
local PRESTIGE_LEVEL, PRESTIGE_COINS = 12, 90000 -- gate: level OR earned since last prestige
local function helperCost(level)
	if level >= HELPER_MAX then return nil end
	return math.floor(HELPER_BASE_COST * (HELPER_GROWTH ^ level) + 0.5)
end
local function upCost(id, lvl)
	local u = UPGRADES[id]
	if not u or lvl >= u.max then return nil end
	return math.floor(u.base * (u.growth ^ lvl) + 0.5)
end
local function axeOf(d) return 1 + d.upgrades.axe end
local function capOf(d) return 18 + d.upgrades.capacity * 8 end -- W3: 15 wasted 9/12 logs of the 2nd redwood
local function speedOf(d) return 16 + d.upgrades.speed * 1.5 end
local function valueMult(d) return 1 + d.upgrades.value * 0.15 end
local function xpNeed(lvl) return math.floor(80 * (lvl ^ 1.32)) end
local function axeTierOf(d) return math.clamp(1 + math.floor(d.upgrades.axe / 3), 1, 5) end
local function prestigeMultOf(d) return 1 + 0.25 * (d.prestige or 0) end
local function millCapOf(d) return 0.20 + 0.03 * ((d.upgrades and d.upgrades.mill) or 0) end -- R5
local function millWindowOf(d) return 25 + 3 * ((d.upgrades and d.upgrades.mill) or 0) end

---------------------------------------------------------------- remotes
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
			if c:FindFirstChild("State") then score += 1000 end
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
local function getRemote(n)
	local r = remotes:FindFirstChild(n)
	if r and not r:IsA("RemoteEvent") then r:Destroy(); r = nil end
	if not r then r = Instance.new("RemoteEvent"); r.Name = n; r.Parent = remotes end
	for _, dup in ipairs(remotes:GetChildren()) do
		if dup ~= r and dup.Name == n then dup:Destroy() end
	end
	return r
end
local Action = getRemote("Action")
local State = getRemote("State")
local DriveInput = getRemote("DriveInput") -- round 5 log truck
-- Vehicle registry (one table: local budget). Truck built with the world
-- as parked decoration (Jan 1): no prompts, enter/enterPassenger
-- hard-refuse, so it can never be driven or bypass the gates.
local VEH = { driver = nil, passenger = nil, pos = Vector3.new(-82, 0, 0), yaw = math.rad(90),
	speed = 0, steerVis = 0, throttle = 0, steer = 0, brake = false,
	parts = {}, prompts = {}, lastInputAt = 0, blockedToastAt = -10,
	stateAcc = 0, spin = 0, home = Vector3.new(-82, 0, 0),
	homeYaw = math.rad(90), emptySince = nil }

-- Round 6 CONFIG (defaults queued for Bobby; Workspace attributes
-- CoopEnabled / SeasonalEnabled / AutoReturnEnabled override at runtime
-- for a two-client alpha test without editing code).
local CONFIG = {
	coopEnabled = false, -- alpha OFF: solo unchanged until enabled
	coopCrewCap = 2, coopPaySplit = "equal", coopPartnerMinLevel = 1,
	coopSellShareFrac = 0.10, -- partner share on top of earner's 100%
	passengerEnabled = false, -- Jan 1: truck is decoration only, no seats
	autoReturnEnabled = false, autoReturnSeconds = 180, -- queued default OFF
	seasonalEnabled = false, seasonalId = "autumn-redwood-1",
	seasonalName = "Autumn / Redwood Festival",
	seasonalTiers = { { 5, 120 }, { 15, 350 }, { 30, 800 } },
	-- Economy: pine ~12/tree; daily 15 ~180 gross, reward 45 (25%);
	-- weekly 90 ~1,080 gross, reward 270 (25%). Capped per period.
	coopInviteExpiry = 60, coopInviteCooldown = 8, coopDeclineCooldown = 30,
	seasonalDecorEnabled = false, seasonalDecorCap = 300, -- R7 decor, flag OFF
	seasonalDecor2Enabled = false, seasonalDecor2Cap = 300, -- R8 Winter Timber, flag OFF
	seasonalDecor2Name = "Winter Timber",
	dayNightEnabled = true, dayNightCycleSeconds = 480, -- R8 dusk cycle (DayNightEnabled=false disables)
	weatherEnabled = false, weatherCap = 120, -- R8 mist/light rain, visual only, flag OFF
	contractDailyGoal = 15, contractDailyReward = 45,
	contractWeeklyGoal = 90, contractWeeklyReward = 270,
}
local R6 = { crews = {}, invites = {}, lastInvite = {}, outgoing = {},
	declineUntil = {}, decorCount = 0, decorFolder = nil } -- R7 invite/decor state
local R8 = { decor2Count = 0, weatherCount = 0, dayPhase = "golden" } -- R8, filled after R6 block
CONFIG._heroFallbackLogged = {} -- crewB: orange warn spam -> white info, once per model/session
function CONFIG.heroFallbackInfo(name, why)
	local base = string.gsub(tostring(name or "hero"), "_v%d+$", "")
	if CONFIG._heroFallbackLogged[base] then return end
	CONFIG._heroFallbackLogged[base] = true
	print("[hero] " .. base .. " " .. tostring(why or "unavailable")
		.. " - part-built fallback in use (info only, once per session)")
end

-- Hero clone hook (Crew D): a generated hero model placed in
-- ServerStorage/MuseModels/<name> replaces the part-built prop.
-- Clone is decorative only: scripts/prompts/seats stripped,
-- anchored, non-collide/query/touch (vehicles/boats/carts stay
-- parked props). Returns the clone, or nil = caller builds the
-- detailed part-built fallback (info once, never warn spam).
function CONFIG.tryHeroClone(name, parent, cf)
	local ok, clone = pcall(function()
		local ss = game:GetService("ServerStorage")
		local folder = ss:FindFirstChild("MuseModels") or ss:FindFirstChild("HeroModels")
		local src = folder and folder:FindFirstChild(name)
		if not src then return nil end
		local c = src:Clone()
		local function strip(d)
			if d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt")
				or d:IsA("Seat") or d:IsA("VehicleSeat") then
				d:Destroy()
			elseif d:IsA("BasePart") then
				d.Anchored = true; d.CanCollide = false
				d.CanQuery = false; d.CanTouch = false; d.CastShadow = false
			end
		end
		strip(c)
		for _, d in ipairs(c:GetDescendants()) do strip(d) end
		c.Parent = parent
		if cf then
			if c:IsA("Model") then c:PivotTo(cf)
			elseif c:IsA("BasePart") then c.CFrame = cf end
		end
		return c
	end)
	if ok and clone then return clone end
		CONFIG.heroFallbackInfo(name, "unavailable")
	return nil
end


---------------------------------------------------------------- build helpers
local rng = Random.new(98765)
for _, templateName in ipairs({ "SafetyBaseplate", "Baseplate", "SpawnLocation" }) do
	local template = Workspace:FindFirstChild(templateName)
	while template do template:Destroy() template = Workspace:FindFirstChild(templateName) end
end
local world = Workspace:FindFirstChild("LumberWorld")
if world then world:Destroy() end
world = Instance.new("Folder"); world.Name = "LumberWorld"; world.Parent = Workspace
local oldGates = Workspace:FindFirstChild("Gates")
if oldGates then oldGates:Destroy() end
local gatePrompts = {}
local gatesFolder = Instance.new("Folder"); gatesFolder.Name = "Gates"; gatesFolder.Parent = Workspace
local treesFolder = Instance.new("Folder"); treesFolder.Name = "Trees"; treesFolder.Parent = world
local npcFolder = Instance.new("Folder"); npcFolder.Name = "NPCs"; npcFolder.Parent = Workspace
local anim = { npcs = {}, birds = {}, clouds = {}, deer = {}, flags = {}, butterflies = {} }

local WOOD = Color3.fromRGB(140, 100, 62)
local WOOD_DARK = Color3.fromRGB(102, 72, 44)
local WOOD_LIGHT = Color3.fromRGB(178, 138, 92)
local CREAM = Color3.fromRGB(250, 244, 228)

-- Procedural texture: deterministic shade jitter + contact shadows.
-- VISUAL PASS (Jan 1, Bobby: PW "looks like a game made by a kid" - flat
-- neon / striped lawn / blue rails / blob dirt / translucent sheets).
-- Palette+material only, applied in the part factory so every existing
-- part benefits: cap neon saturation/value by hue family (greens and
-- cyan/blues hardest - lawns, rails, water), Neon only for true light
-- sources (else painted plastic / metal / concrete by name), flat
-- SmoothPlastic named as a natural surface gets that textured material,
-- dirt/mud/puddle read as grime (darker, desaturated), glass is solid
-- glossy (transparency capped), foam/suds/puddles are near-opaque.
-- Gameplay markers (ghost/crack/ring/pillar/spot), smoke/cloud/jelly
-- and fence mesh keep their translucency. No new parts, no systems.
local function NAT_HAS(name, words)
	for _, w in ipairs(words) do if name:find(w, 1, true) then return true end end
	return false
end
local function NATURALIZE(name, color, mat)
	if not color or not color.R or not color.G or not color.B then return color, mat end
	name = name or ""
	local mx = math.max(color.R, color.G, color.B)
	local mn = math.min(color.R, color.G, color.B)
	local d = mx - mn
	local h, s, v = 0, (mx > 0 and d / mx or 0), mx
	if d > 0 then
		if mx == color.R then h = ((color.G - color.B) / d) % 6
		elseif mx == color.G then h = (color.B - color.R) / d + 2
		else h = (color.R - color.G) / d + 4 end
		h = h / 6
	end
	local light = NAT_HAS(name, { "Glow", "Lamp", "Lantern", "Bulb", "Flame",
		"Headlight", "Taillight", "Beacon", "StringLight", "Finial", "Screen",
		"Gem", "Crystal" })
	if mat == Enum.Material.Neon and not light then
		if NAT_HAS(name, { "Rail", "Frame", "Beam", "Post", "Pipe", "Bar", "Trim", "Gate" }) then
			mat = Enum.Material.Metal
		elseif NAT_HAS(name, { "Stripe", "Ring", "Drain", "Line", "Pad", "Zone" }) then
			mat = Enum.Material.Concrete
		else
			mat = Enum.Material.SmoothPlastic
		end
	end
	if mat == Enum.Material.SmoothPlastic then
		if NAT_HAS(name, { "Grass", "Lawn", "Hedge", "Bush", "Leaf", "Foliage", "Moss" }) then
			mat = Enum.Material.Grass
		elseif NAT_HAS(name, { "Dirt", "Soil", "Mud", "Gravel" }) then
			mat = Enum.Material.Ground
		elseif NAT_HAS(name, { "Rock", "Stone", "Cliff", "Boulder" }) then
			mat = Enum.Material.Rock
		elseif NAT_HAS(name, { "Asphalt", "Road", "Parking" }) then
			mat = Enum.Material.Asphalt
		elseif NAT_HAS(name, { "Sidewalk", "Curb", "Pavement", "Plaza", "Concrete" }) then
			mat = Enum.Material.Concrete
		elseif NAT_HAS(name, { "Water", "Pond", "Pool" }) then
			mat = Enum.Material.Glass
		end
	end
	if light then
		s = math.min(s, 0.58); v = math.min(v, 0.98)
	elseif not NAT_HAS(name, { "Ore" }) then
		if s > 0.62 then s = 0.62 + (s - 0.62) * 0.35 end
		if s > 0.5 and v > 0.92 then v = 0.92 end
		if h > 0.2 and h < 0.45 and s > 0.52 then s = 0.52; v = math.min(v, 0.72) end
		if h >= 0.45 and h < 0.66 and s > 0.56 then s = 0.56; v = math.min(v, 0.84) end
		if h >= 0.72 and s > 0.58 then s = 0.58 end
	end
	if NAT_HAS(name, { "Dirt", "Mud", "Puddle", "Grime", "Oil", "Stain", "Sheen" }) then
		s = s * 0.55; v = v * 0.74
	end
	local c2 = v * s
	local x2 = c2 * (1 - math.abs((h * 6) % 2 - 1))
	local m2 = v - c2
	local r2, g2, b2 = 0, 0, 0
	local seg = math.floor(h * 6) % 6
	if seg == 0 then r2, g2 = c2, x2 elseif seg == 1 then r2, g2 = x2, c2
	elseif seg == 2 then g2, b2 = c2, x2 elseif seg == 3 then g2, b2 = x2, c2
	elseif seg == 4 then r2, b2 = x2, c2 else r2, b2 = c2, x2 end
	return Color3.new(r2 + m2, g2 + m2, b2 + m2), mat
end
local function NAT_TRANSP(name, mat, t)
	t = t or 0
	if t <= 0 then return 0 end
	name = name or ""
	if NAT_HAS(name, { "Ghost", "Crack", "Smoke", "Cloud", "Jelly", "Mist",
		"Steam", "Spray", "Pillar", "Ring", "Orb", "Marker", "Spot", "Mesh",
		"Fence", "Net", "Cage", "Zone" }) then return t end
	if mat == Enum.Material.Glass then return math.min(t, 0.22) end
	if NAT_HAS(name, { "Foam", "Suds", "Bubble", "Soap" }) then return math.min(t, 0.12) end
	if NAT_HAS(name, { "Puddle", "Water", "Sheet", "Sheen" }) then return math.min(t, 0.28) end
	return math.min(t, 0.38)
end
local function jitterColor(name, pos, color, material)
	if material == Enum.Material.Neon or not color then return color end
	local h = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719 + #name * 3.7) * 43758.5453
	local f = 0.86 + (h - math.floor(h)) * 0.28
	return Color3.new(math.clamp(color.R * f, 0, 1), math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
end
local function part(parent, name, size, pos, color, mat, shape, collide, transp, rotDeg)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	if rotDeg then
		p.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z))
	else
		p.CFrame = CFrame.new(pos)
	end
	p.Material = mat or Enum.Material.SmoothPlastic
	p.Color, p.Material = NATURALIZE(name, jitterColor(name, pos, color, p.Material), p.Material)
	if shape == Enum.PartType.Ball then
		local mesh = Instance.new("SpecialMesh") -- Ball shape collapses ellipsoids to smallest side
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Scale = Vector3.new(1, 1, 1)
		mesh.Parent = p
	elseif shape then p.Shape = shape end
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CanTouch = false
	p.CastShadow = (transp or 0) <= 0.4 and size.X <= 34 and size.Z <= 34
		and size.Y > 0.7 and size.X * size.Y * size.Z >= 0.9 -- W4 tiny-decor trim
		and math.max(size.X, size.Z) >= 0.55
	p.Transparency = NAT_TRANSP(p.Name, p.Material, transp or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	-- DEEP-H texture auto-tag (see client DEEP-H block): large flat
	-- surfaces only; trunks/logs get bark, signs/NPCs excluded.
	do
		local kindByMat = { Brick = "brick", WoodPlanks = "wood", Wood = "wood",
			Concrete = "concrete", Asphalt = "asphalt", Grass = "grass",
			Slate = "shingle", Marble = "tile", Metal = "metal",
			DiamondPlate = "metal", CorrodedMetal = "metal",
			Granite = "concrete", Pebble = "concrete", Sand = "stucco",
			Ground = "dirt", Fabric = "stucco", Snow = "snow", Ice = "tile",
			Cobblestone = "concrete", LeafyGrass = "leaf" }
		local kind = kindByMat[p.Material and p.Material.Name or ""]
		local nm = name or ""
		if kind == "wood" and (string.find(nm, "Trunk", 1, true)
			or string.find(nm, "Log", 1, true)) then kind = "bark" end
		local dims = { size.X, size.Y, size.Z }; table.sort(dims)
		if kind and not shape and (transp or 0) < 0.05
			and dims[3] >= 8 and dims[2] >= 2.5 and not string.find(nm, "Sign", 1, true) and not string.find(nm, "Poster", 1, true)
			and not string.find(nm, "Label", 1, true) and not string.find(nm, "Card", 1, true)
			and not string.find(nm, "Menu", 1, true) and not string.find(nm, "NPC", 1, true)
			and not string.find(nm, "Npc", 1, true) and not string.find(nm, "Surface", 1, true)
			and not string.find(nm, "Pavement", 1, true) and not string.find(nm, "Dump", 1, true)
			and not string.find(nm, "Prompt", 1, true) and not string.find(nm, "Anchor", 1, true) then
			pcall(function() p:SetAttribute("TexKind", kind) end)
		end
	end
	p.Parent = parent
	return p
end
local function ball(parent, name, size, pos, color, mat, collide, transp)
	return part(parent, name, size, pos, color, mat, Enum.PartType.Ball, collide, transp)
end
local function cyl(parent, name, len, diam, pos, color, mat, collide, rotDeg)
	return part(parent, name, Vector3.new(len, diam, diam), pos, color, mat, Enum.PartType.Cylinder,
		collide, 0, rotDeg or Vector3.new(0, 0, 90))
end
local function wedge(parent, name, size, pos, color, mat, collide, rotDeg, transp)
	local p = Instance.new("WedgePart")
	p.Name = name
	p.Size = size
	if rotDeg then
		p.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z))
	else
		p.CFrame = CFrame.new(pos)
	end
	p.Material = mat or Enum.Material.SmoothPlastic
	p.Color, p.Material = NATURALIZE(name, jitterColor(name, pos, color, p.Material), p.Material)
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CastShadow = (transp or 0) <= 0.4 and size.Y > 0.7 and size.X * size.Y * size.Z >= 0.9 -- W4
	p.Transparency = NAT_TRANSP(p.Name, p.Material, transp or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local function beam(parent, name, a, b, thick, color, mat, collide)
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(thick, thick, len)
	p.CFrame = CFrame.lookAt(mid, b)
	p.Material = mat or Enum.Material.Wood
	p.Color, p.Material = NATURALIZE(name, jitterColor(name, mid, color, p.Material), p.Material)
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CastShadow = thick >= 0.45 -- W4: twigs/ropes cast nothing visible
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local function sign(parentPart, text, face)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face or Enum.NormalId.Front
	gui.Parent = parentPart
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextScaled = true
	l.Font = Enum.Font.GothamBold
	l.TextStrokeTransparency = 0.35
	l.Parent = gui
	return gui
end
local function billboard(parentPart, text, yOff, width)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(math.min(width or 160, 168), 38) -- workb clutter cap
	gui.StudsOffset = Vector3.new(0, yOff or 7, 0)
	gui.MaxDistance = 30 -- workb camp signs read up close only
	gui.Parent = parentPart
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundColor3 = Color3.fromRGB(34, 42, 28)
	l.BackgroundTransparency = 0.22
	l.Text = text
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextScaled = true
	l.Font = Enum.Font.GothamBold
	l.Parent = gui
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 10)
	c.Parent = l
	return l
end
local function boardSign(x, y, z, text, rotY, w)
	w = w or 10
	local g = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(rotY or 0), 0)
	for _, dx in ipairs({ -w / 2 + 1, w / 2 - 1 }) do
		local post = cyl(world, "SignPost", y, 0.68, (g * CFrame.new(dx, y / 2, 0)).Position,
			WOOD_DARK, Enum.Material.Wood, true)
		post.CFrame = g * CFrame.new(dx, y / 2, 0) * CFrame.Angles(0, 0, math.rad(90))
		local wrap = cyl(world, "SignPostWrap", 0.34, 0.84, (g * CFrame.new(dx, y - 0.8, 0)).Position,
			Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		wrap.CFrame = g * CFrame.new(dx, y - 0.8, 0) * CFrame.Angles(0, 0, math.rad(90))
	end
	for i = -1, 1 do -- board plank seams
		local seam = part(world, "SignSeam", Vector3.new(w - 0.3, 0.18, 0.14), (g * CFrame.new(0, y + 1.5 + i * 1.15, 0.3)).Position,
			WOOD_DARK, Enum.Material.Wood)
		seam.CFrame = g * CFrame.new(0, y + 1.5 + i * 1.15, 0.3)
	end
	local board = part(world, "SignBoard", Vector3.new(w, 3.6, 0.5), Vector3.new(x, y + 1.5, z),
		Color3.fromRGB(150, 62, 46), Enum.Material.WoodPlanks, nil, false, 0, Vector3.new(0, rotY or 0, 0))
	local trim = part(world, "SignTrim", Vector3.new(w + 0.6, 0.55, 0.65), Vector3.new(x, y + 3.5, z),
		WOOD_DARK, Enum.Material.Wood, nil, false, 0, Vector3.new(0, rotY or 0, 0))
	trim.CFrame = g * CFrame.new(0, y + 3.5, 0)
	billboard(board, text, 0.4, 320)
	return board
end
local lampCount = 0
local function lamp(x, y, z)
	cyl(world, "LampPost", 5.4, 0.54, Vector3.new(x, y + 2.7, z), WOOD_DARK, Enum.Material.Wood, true)
	cyl(world, "LampBase", 0.9, 1.1, Vector3.new(x, y + 0.45, z), Color3.fromRGB(96, 66, 40), Enum.Material.Wood)
	cyl(world, "LampWrap", 0.3, 0.7, Vector3.new(x, y + 4.5, z), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic)
	cyl(world, "LampCap", 0.85, 1.7, Vector3.new(x, y + 6.2, z), Color3.fromRGB(74, 58, 44), Enum.Material.Metal)
	ball(world, "LampFinial", Vector3.new(0.42, 0.42, 0.42), Vector3.new(x, y + 6.78, z), Color3.fromRGB(196, 156, 84), Enum.Material.Metal)
	for i = 0, 3 do
		local ang = i / 4 * math.pi * 2 + 0.4
		beam(world, "LampCage", Vector3.new(x + math.cos(ang) * 0.64, y + 4.78, z + math.sin(ang) * 0.64),
			Vector3.new(x + math.cos(ang) * 0.52, y + 6.0, z + math.sin(ang) * 0.52), 0.09,
			Color3.fromRGB(64, 52, 42), Enum.Material.Metal)
	end
	cyl(world, "LampCageRing", 0.14, 1.36, Vector3.new(x, y + 4.78, z), Color3.fromRGB(64, 52, 42), Enum.Material.Metal)
	local bulb = ball(world, "LampBulb", Vector3.new(1.05, 1.05, 1.05), Vector3.new(x, y + 5.4, z),
		Color3.fromRGB(255, 218, 140), Enum.Material.Neon)
	if lampCount < 12 then
		lampCount = lampCount + 1
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 210, 145)
		light.Brightness = 1.0
		light.Range = 15 -- W4 range trim (count audit: 12 static, see README)
		light.Parent = bulb
	end
	return bulb
end
local function crate(x, y, z, s, rotY)
	s = s or 2.6
	part(world, "Crate", Vector3.new(s, s * 0.72, s), Vector3.new(x, y, z), WOOD_LIGHT, Enum.Material.WoodPlanks, nil, true, 0, Vector3.new(0, rotY or 0, 0))
	part(world, "CrateBand", Vector3.new(s + 0.12, s * 0.2, s + 0.12), Vector3.new(x, y, z), WOOD_DARK, Enum.Material.Wood, nil, false, 0, Vector3.new(0, rotY or 0, 0))
	local g = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(rotY or 0), 0)
	for _, cx in ipairs({ -1, 1 }) do
		for _, cz in ipairs({ -1, 1 }) do
			local cf = g * CFrame.new(cx * (s / 2 - 0.14), 0, cz * (s / 2 - 0.14))
			local b = part(world, "CrateBatten", Vector3.new(0.34, s * 0.78, 0.34), cf.Position, WOOD_DARK, Enum.Material.Wood)
			b.CFrame = cf
		end
	end
	local diagCf = g * CFrame.new(0, 0, s / 2 + 0.06) * CFrame.Angles(0, 0, math.rad(38))
	local diag = part(world, "CrateBrace", Vector3.new(s * 1.12, 0.34, 0.16), diagCf.Position, WOOD_DARK, Enum.Material.Wood)
	diag.CFrame = diagCf
end
local function barrel(x, y, z, color)
	cyl(world, "Barrel", 3, 2.3, Vector3.new(x, y, z), color or WOOD, Enum.Material.Wood, true)
	cyl(world, "BarrelBelly", 1.5, 2.62, Vector3.new(x, y, z), color or WOOD, Enum.Material.Wood)
	cyl(world, "BarrelBand", 0.35, 2.45, Vector3.new(x, y + 0.95, z), Color3.fromRGB(70, 72, 80), Enum.Material.Metal)
	cyl(world, "BarrelBand", 0.35, 2.45, Vector3.new(x, y - 0.95, z), Color3.fromRGB(70, 72, 80), Enum.Material.Metal)
	cyl(world, "BarrelLid", 0.22, 2.05, Vector3.new(x, y + 1.52, z), WOOD_LIGHT, Enum.Material.WoodPlanks)
	for i = 0, 5 do
		local ang = i / 6 * math.pi * 2
		beam(world, "BarrelStave", Vector3.new(x + math.cos(ang) * 1.18, y - 1.35, z + math.sin(ang) * 1.18),
			Vector3.new(x + math.cos(ang) * 1.18, y + 1.35, z + math.sin(ang) * 1.18), 0.09, WOOD_DARK, Enum.Material.Wood)
	end
end
local function logPile(x, z, rotY, rows)
	local g = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(rotY or 0), 0)
	for row = 0, (rows or 3) - 1 do
		local count = 4 - row
		for i = 1, count do
			local off = Vector3.new(0, 1.05 + row * 1.75, (i - (count + 1) / 2) * 2.05)
			local cf = g * CFrame.new(off)
			local log = cyl(world, "LogPile", 10, 1.95, cf.Position, Color3.fromRGB(122, 82, 50), Enum.Material.Wood, true, Vector3.new(0, 0, 0))
			log.CFrame = cf * CFrame.Angles(0, 0, 0)
			local capCf = g * CFrame.new(off + Vector3.new(5.05, 0, 0))
			local cap = cyl(world, "LogEnd", 0.25, 1.7, capCf.Position, Color3.fromRGB(214, 182, 132), Enum.Material.Wood, false, Vector3.new(0, 0, 0))
			cap.CFrame = capCf
			local ringCf = g * CFrame.new(off + Vector3.new(5.2, 0, 0))
			local ring = cyl(world, "LogRing", 0.12, 0.95, ringCf.Position, Color3.fromRGB(178, 142, 96), Enum.Material.Wood, false, Vector3.new(0, 0, 0))
			ring.CFrame = ringCf
		end
	end
end

-- blocky NPC (same pattern as fishing kit)
local function makeNPC(name, pos, yawDeg, shirt, pants, skin, hatColor, hatStyle)
	local model = Instance.new("Model")
	model.Name = "NPC_" .. name
	model.Parent = npcFolder
	local yaw = math.rad(yawDeg or 0)
	local function localPart(pname, size, off, color, material, shape, rotDeg)
		local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(off)
		if rotDeg then cf = cf * CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z)) end
		local p = part(model, pname, size, cf.Position, color, material or Enum.Material.SmoothPlastic, shape, false)
		p.CFrame = cf
		return p
	end
	local rig = { model = model, pos = pos, yaw = yaw, base = {}, phase = rng:NextNumber(0, 6), extra = {} }
	rig.legL = localPart("LegL", Vector3.new(1.9, 0.82, 0.82), Vector3.new(-0.48, 0.95, 0), pants, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.legR = localPart("LegR", Vector3.new(1.9, 0.82, 0.82), Vector3.new(0.48, 0.95, 0), pants, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	localPart("ShoeL", Vector3.new(0.9, 0.35, 1.25), Vector3.new(-0.48, 0.18, -0.15), Color3.fromRGB(52, 42, 36))
	localPart("ShoeR", Vector3.new(0.9, 0.35, 1.25), Vector3.new(0.48, 0.18, -0.15), Color3.fromRGB(52, 42, 36))
	rig.torso = localPart("Torso", Vector3.new(1.9, 2.1, 1.0), Vector3.new(0, 2.95, 0), shirt)
	-- flannel stripes
	localPart("FlannelStripe", Vector3.new(1.92, 0.4, 1.02), Vector3.new(0, 3.35, 0), Color3.fromRGB(40, 40, 44))
	localPart("FlannelStripe", Vector3.new(0.4, 2.12, 1.02), Vector3.new(0, 2.95, 0), Color3.fromRGB(40, 40, 44))
	rig.armL = localPart("ArmL", Vector3.new(2.0, 0.74, 0.74), Vector3.new(-1.35, 3.0, 0), shirt, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.armR = localPart("ArmR", Vector3.new(2.0, 0.74, 0.74), Vector3.new(1.35, 3.0, 0), shirt, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.handL = localPart("HandL", Vector3.new(0.68, 0.68, 0.68), Vector3.new(-1.35, 1.85, 0), skin, nil, Enum.PartType.Ball)
	rig.handR = localPart("HandR", Vector3.new(0.68, 0.68, 0.68), Vector3.new(1.35, 1.85, 0), skin, nil, Enum.PartType.Ball)
	rig.head = localPart("Head", Vector3.new(1.32, 1.32, 1.32), Vector3.new(0, 4.7, 0), skin, nil, Enum.PartType.Ball)
	localPart("Beard", Vector3.new(1.05, 0.75, 0.3), Vector3.new(0, 4.32, -0.55), Color3.fromRGB(92, 62, 40))
	localPart("EyeL", Vector3.new(0.16, 0.22, 0.1), Vector3.new(-0.3, 4.9, -0.62), Color3.fromRGB(30, 30, 36))
	localPart("EyeR", Vector3.new(0.16, 0.22, 0.1), Vector3.new(0.3, 4.9, -0.62), Color3.fromRGB(30, 30, 36))
	if hatStyle == "beanie" then
		localPart("HatTop", Vector3.new(1.45, 0.65, 1.45), Vector3.new(0, 5.5, 0), hatColor)
		localPart("HatBand", Vector3.new(1.5, 0.35, 1.5), Vector3.new(0, 5.22, 0), hatColor)
	elseif hatStyle == "cap" then
		localPart("HatTop", Vector3.new(1.45, 0.55, 1.45), Vector3.new(0, 5.5, 0), hatColor)
		localPart("HatBrim", Vector3.new(1.45, 0.16, 0.9), Vector3.new(0, 5.28, -1.0), hatColor)
	end
	-- R2 de-block: hair, nose, cheeks, collar, belt, buttons, shoulders
	local hairCols = { Color3.fromRGB(74, 50, 32), Color3.fromRGB(38, 32, 30),
		Color3.fromRGB(150, 110, 62), Color3.fromRGB(190, 188, 182), Color3.fromRGB(110, 58, 36) }
	local hair = hairCols[1 + (#name % #hairCols)]
	localPart("Hair", Vector3.new(1.4, 0.8, 1.4), Vector3.new(0, 5.14, 0.1), hair, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("HairBack", Vector3.new(1.34, 1.05, 0.55), Vector3.new(0, 4.78, 0.48), hair, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("Nose", Vector3.new(0.24, 0.3, 0.24), Vector3.new(0, 4.62, -0.66), skin, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("CheekL", Vector3.new(0.36, 0.24, 0.14), Vector3.new(-0.44, 4.5, -0.5), Color3.fromRGB(246, 176, 164), Enum.Material.SmoothPlastic, Enum.PartType.Ball, Vector3.new(0, 28, 0))
	localPart("CheekR", Vector3.new(0.36, 0.24, 0.14), Vector3.new(0.44, 4.5, -0.5), Color3.fromRGB(246, 176, 164), Enum.Material.SmoothPlastic, Enum.PartType.Ball, Vector3.new(0, -28, 0))
	localPart("BrowL", Vector3.new(0.3, 0.09, 0.1), Vector3.new(-0.3, 5.06, -0.6), hair)
	localPart("BrowR", Vector3.new(0.3, 0.09, 0.1), Vector3.new(0.3, 5.06, -0.6), hair)
	localPart("Collar", Vector3.new(0.34, 1.5, 1.5), Vector3.new(0, 4.02, 0), Color3.fromRGB(250, 244, 228), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	localPart("Belt", Vector3.new(1.96, 0.34, 1.06), Vector3.new(0, 1.98, 0), Color3.fromRGB(70, 50, 34))
	localPart("Buckle", Vector3.new(0.42, 0.26, 0.12), Vector3.new(0, 1.98, -0.56), Color3.fromRGB(240, 200, 90), Enum.Material.Metal)
	localPart("ShoulderL", Vector3.new(0.86, 0.86, 0.86), Vector3.new(-1.3, 3.92, 0), shirt, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("ShoulderR", Vector3.new(0.86, 0.86, 0.86), Vector3.new(1.3, 3.92, 0), shirt, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("ShirtPocket", Vector3.new(0.8, 0.62, 0.1), Vector3.new(0.42, 2.62, -0.56), shirt)
	localPart("BootToeL", Vector3.new(0.88, 0.3, 0.62), Vector3.new(-0.48, 0.16, -0.92), Color3.fromRGB(52, 42, 36), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("BootToeR", Vector3.new(0.88, 0.3, 0.62), Vector3.new(0.48, 0.16, -0.92), Color3.fromRGB(52, 42, 36), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	-- round 3 clothing/face depth (same kit as Fishing, flannel palette):
	-- cuffs, vest panels, buttons, knee patches, ears, smile, hair, eyelids.
	local cuffCol = Color3.fromRGB(240, 226, 196)
	for _, side in ipairs({ -1, 1 }) do
		localPart("SleeveCuff", Vector3.new(0.42, 0.86, 0.86), Vector3.new(side * 1.35, 2.28, 0), cuffCol, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
		localPart("PantCuff", Vector3.new(0.4, 0.94, 0.94), Vector3.new(side * 0.48, 0.42, 0), cuffCol, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
		localPart("KneePatch", Vector3.new(0.62, 0.62, 0.14), Vector3.new(side * 0.48, 1.05, -0.42), Color3.fromRGB(104, 78, 54))
		localPart("Ear", Vector3.new(0.3, 0.42, 0.3), Vector3.new(side * 0.68, 4.7, 0), skin, nil, Enum.PartType.Ball)
		localPart("HairTuft", Vector3.new(0.55, 0.9, 0.55), Vector3.new(side * 0.62, 4.95, 0.28), hair, nil, Enum.PartType.Ball)
		localPart("SmileArc", Vector3.new(0.3, 0.09, 0.08), Vector3.new(side * 0.26, 4.38, -0.62), Color3.fromRGB(120, 70, 54), nil, nil, Vector3.new(0, side * 24, side * -18))
	end
	localPart("VestL", Vector3.new(0.62, 1.7, 0.14), Vector3.new(-0.58, 2.9, -0.53), Color3.fromRGB(84, 70, 52))
	localPart("VestR", Vector3.new(0.62, 1.7, 0.14), Vector3.new(0.58, 2.9, -0.53), Color3.fromRGB(84, 70, 52))
	for i = 0, 2 do
		localPart("Button", Vector3.new(0.16, 0.16, 0.1), Vector3.new(0, 3.45 - i * 0.5, -0.58), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, Enum.PartType.Ball)
	end
	if #name % 3 == 0 then
		localPart("HairBun", Vector3.new(0.72, 0.72, 0.72), Vector3.new(0, 5.55, 0.42), hair, nil, Enum.PartType.Ball)
	end
	rig.eyelids = {
		localPart("EyelidL", Vector3.new(0.24, 0.26, 0.08), Vector3.new(-0.3, 4.9, -0.64), skin),
		localPart("EyelidR", Vector3.new(0.24, 0.26, 0.08), Vector3.new(0.3, 4.9, -0.64), skin),
	}
	for _, lid in ipairs(rig.eyelids) do lid.Transparency = 1 end
	rig.reactUntil, rig.reactKind, rig.nearDist = 0, nil, 999
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("BasePart") then rig.base[p] = p.CFrame end
	end
	rig.shoulderR = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(1.35, 3.95, 0)).Position
	rig.shoulderL = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(-1.35, 3.95, 0)).Position
	rig.baseName = name
	rig.nameLabel = billboard(rig.head, name, 2.5, 200)
	return rig
end
-- axe prop in NPC right hand; parts rotate with the chop swing
local function npcAxe(rig)
	local fwd = Vector3.new(-math.sin(rig.yaw), 0, -math.cos(rig.yaw))
	local hand = rig.handR.Position
	local top = hand + fwd * 1.7 + Vector3.new(0, 1.9, 0)
	local bottom = hand - fwd * 0.5 - Vector3.new(0, 0.7, 0)
	local handle = beam(rig.model, "NpcAxeHandle", bottom, top, 0.24, Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
	local headCf = CFrame.lookAt(top, top + fwd) * CFrame.new(0, 0.15, -0.35)
	local head = wedge(rig.model, "NpcAxeHead", Vector3.new(0.34, 1.25, 1.5), headCf.Position,
		Color3.fromRGB(150, 156, 166), Enum.Material.Metal, false)
	head.CFrame = headCf
	rig.base[handle] = handle.CFrame
	rig.base[head] = head.CFrame
	table.insert(rig.extra, handle)
	table.insert(rig.extra, head)
end

---------------------------------------------------------------- lighting
pcall(function() Lighting.Technology = Enum.Technology.Future end) -- no Compatibility popup; per-pixel shadows
Lighting.ClockTime = 15.5 -- ref-bar: brighter warm afternoon
Lighting.Ambient = Color3.fromRGB(150, 138, 118) -- warm, not orange-washed
Lighting.OutdoorAmbient = Color3.fromRGB(164, 152, 132)
Lighting.FogColor = Color3.fromRGB(214, 200, 172)
Lighting.FogStart = 150
Lighting.FogEnd = 520
Lighting.Brightness = 2.25
Lighting.GlobalShadows = true
Lighting.ShadowSoftness = 0.35
Lighting.EnvironmentDiffuseScale = 0.65
Lighting.EnvironmentSpecularScale = 0.4
do
	local lightingFx = { Atmosphere = true, BloomEffect = true, SunRaysEffect = true, ColorCorrectionEffect = true }
	for _, child in ipairs(Lighting:GetChildren()) do
		if lightingFx[child.ClassName] then child:Destroy() end
	end
	local atmo = Instance.new("Atmosphere")
	atmo.Density = 0.20
	atmo.Haze = 1.9
	atmo.Color = Color3.fromRGB(255, 214, 170)
	atmo.Decay = Color3.fromRGB(96, 128, 110)
	atmo.Glare = 0.35
	atmo.Offset = 0.25
	atmo.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.24
	bloom.Size = 22
	bloom.Threshold = 0.94
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.1
	rays.Spread = 0.65
	rays.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.14 -- visual pass: was +0.45, neon over saturated palette
	cc.Contrast = 0.07
	cc.TintColor = Color3.fromRGB(255, 238, 218)
	cc.Parent = Lighting
end

---------------------------------------------------------------- ground / scenery
part(world, "Baseplate", Vector3.new(580, 2, 450), Vector3.new(32, -1.05, 0),
	Color3.fromRGB(54, 112, 52), Enum.Material.Grass, nil, true)
-- invisible catch floor under the whole map: nothing can fall forever
local safetyFloor = part(world, "SafetyFloor", Vector3.new(900, 2, 700), Vector3.new(32, -8, 0),
	Color3.fromRGB(66, 118, 56), Enum.Material.Grass, nil, true, 1)
safetyFloor.CanQuery = false
-- dirt path west-east with edge stones + wheel ruts
part(world, "Path", Vector3.new(372, 0.32, 10.5), Vector3.new(30, 0.16, 0),
	Color3.fromRGB(200, 172, 128), Enum.Material.Cobblestone, nil, true)
for _, rz in ipairs({ -2.6, 2.6 }) do
	part(world, "PathRut", Vector3.new(372, 0.36, 1.15), Vector3.new(30, 0.18, rz),
		Color3.fromRGB(150, 118, 82), Enum.Material.Cobblestone, nil, true)
end
for x = -150, 208, 15 do
	for _, side in ipairs({ -1, 1 }) do
		ball(world, "PathStone", Vector3.new(rng:NextNumber(1.1, 1.9), 0.85, rng:NextNumber(1.1, 1.7)),
			Vector3.new(x + rng:NextNumber(-1.2, 1.2), 0.3, side * 5.9),
			Color3.fromRGB(138, 136, 130), Enum.Material.Rock)
	end
end
-- branch paths: spawn->mill, mill->stream bridge
part(world, "PathBranch", Vector3.new(8, 0.32, 30), Vector3.new(-118, 0.16, 12),
	Color3.fromRGB(196, 168, 124), Enum.Material.Cobblestone, nil, true)
-- VISIBLE TRANSFORM: pale gravel path (was mid-brown), plank boardwalk strips
-- across the spawn->forest run, log edging, flower drifts, entrance arch with
-- string lanterns + pennants over the path east of spawn. Layout unchanged.
for x = -148, 206, 6 do
	part(world, "PathPlank", Vector3.new(1.1, 0.18, 9.6), Vector3.new(x, 0.42, 0),
		(x % 12 == 0) and Color3.fromRGB(186, 142, 92) or Color3.fromRGB(206, 164, 110), Enum.Material.WoodPlanks, nil, true)
end
for _, ez in ipairs({ -5.6, 5.6 }) do
	beam(world, "PathEdgeLog", Vector3.new(-150, 0.55, ez), Vector3.new(208, 0.55, ez), 0.85, WOOD_DARK, Enum.Material.Wood, true)
end
for i = 1, 46 do -- flower drifts (W2 trim 60->46) (clusters, not single dots)
	local fx = rng:NextNumber(-148, 208); local fz = rng:NextNumber(-66, 66)
	if math.abs(fz) > 8 then
		local fc = ({ Color3.fromRGB(255, 110, 150), Color3.fromRGB(255, 214, 80), Color3.fromRGB(200, 150, 255), Color3.fromRGB(255, 250, 240) })[1 + (i % 4)]
		for b = 1, 3 do
			ball(world, "FlowerDrift", Vector3.new(0.85, 0.7, 0.85),
				Vector3.new(fx + rng:NextNumber(-1.4, 1.4), 0.95, fz + rng:NextNumber(-1.4, 1.4)), fc, Enum.Material.SmoothPlastic, false)
		end
		ball(world, "FlowerDriftLeaf", Vector3.new(2.6, 0.8, 2.6), Vector3.new(fx, 0.55, fz), Color3.fromRGB(58, 138, 64), Enum.Material.Grass, false)
	end
end
do -- entrance arch over main path (visible from spawn, east)
	for _, az in ipairs({ -7.5, 7.5 }) do
		cyl(world, "ArchPost", 13, 1.5, Vector3.new(-94, 6.5, az), WOOD_DARK, Enum.Material.Wood, true)
		cyl(world, "ArchWrap", 0.6, 1.75, Vector3.new(-94, 11.4, az), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		ball(world, "ArchLantern", Vector3.new(1.3, 1.5, 1.3), Vector3.new(-94, 10.2, az * 0.82), Color3.fromRGB(255, 196, 90), Enum.Material.Neon, false)
	end
	beam(world, "ArchBeam", Vector3.new(-94, 12.6, -8.2), Vector3.new(-94, 12.6, 8.2), 1.1, WOOD_DARK, Enum.Material.Wood, false)
	beam(world, "ArchBeam2", Vector3.new(-94, 11.2, -8.2), Vector3.new(-94, 11.2, 8.2), 0.6, WOOD, Enum.Material.Wood, false)
	for i = 0, 8 do
		local az = -6.4 + i * 1.6
		local sag = 11.0 - math.sin(i / 8 * math.pi) * 1.1
		ball(world, "StringBulb", Vector3.new(0.62, 0.78, 0.62), Vector3.new(-94, sag, az), Color3.fromRGB(255, 214, 120), Enum.Material.Neon, false)
		wedge(world, "Pennant", Vector3.new(0.16, 1.7, 1.25), Vector3.new(-94.7, sag - 0.7, az + 0.8),
			({ Color3.fromRGB(226, 72, 64), Color3.fromRGB(250, 190, 70), Color3.fromRGB(70, 170, 190), Color3.fromRGB(120, 200, 110) })[1 + (i % 4)],
			Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 180))
	end
end
-- grass colour patches
for i = 1, 48 do -- R3 trim 64->48
	local gx, gz = rng:NextNumber(-148, 208), rng:NextNumber(-72, 72)
	if gx > -134 and gx < -102 and gz > -36 and gz < -13 then gz = -44 end -- keep mill interior clear
	local p = cyl(world, "GrassTint", 0.16, rng:NextNumber(6, 15),
		Vector3.new(gx, 0.06, gz),
		({ Color3.fromRGB(96, 160, 66), Color3.fromRGB(58, 132, 62), Color3.fromRGB(128, 170, 74), Color3.fromRGB(72, 146, 84) })[1 + (i % 4)],
		Enum.Material.Grass, false)
	p.CanQuery = false; p.CastShadow = false
end
-- distant pine mountains: pushed well past the hedges, low + dark pine-teal
-- so fog (190-560) blends them into a treeline silhouette, not pale blocks
local MOUNTAIN_TONES = {
	Color3.fromRGB(46, 84, 74), Color3.fromRGB(38, 74, 70),
	Color3.fromRGB(58, 96, 78), Color3.fromRGB(66, 104, 88),
}
local function mountain(x, z, w, h, tone)
	local m = ball(world, "Mountain", Vector3.new(w, h, w * 0.62), Vector3.new(x, h / 2 - 9, z),
		tone, Enum.Material.Grass, false)
	m.CanQuery = false
	-- small dim snow patch only on the taller peaks
	if h > 30 then
		local cap = ball(world, "SnowCap", Vector3.new(w * 0.3, h * 0.22, w * 0.22),
			Vector3.new(x, h - 10.5, z), Color3.fromRGB(232, 242, 248), Enum.Material.SmoothPlastic, false)
		cap.CanQuery = false
	end
	-- pine speckle on the playfield-facing slope: dark cones, no trunks
	local face = (z > 0) and -1 or 1
	for i = 1, 4 do
		local fx = rng:NextNumber(-0.38, 0.38)
		local fy = rng:NextNumber(0.12, 0.55)
		local px = x + fx * w
		local py = h * fy - 6
		local pz = z + face * (w * 0.31) * math.sqrt(math.max(0.05, 1 - (fx * 2) ^ 2 - (fy * 1.4) ^ 2))
		local pine = ball(world, "HillPine", Vector3.new(4.4, 7.2, 4.4), Vector3.new(px, py, pz),
			Color3.fromRGB(34, 78, 50), Enum.Material.Grass, false)
		pine.CanQuery = false
	end
end
for i, mx in ipairs({ -150, -78, -6, 66, 138, 205 }) do
	-- tall enough to clear the hedge line from ground level (round-3 audit:
	-- h15-26 tops sat below the hedge sightline and read as pale blocks)
	mountain(mx, -152 - (i % 3) * 16, rng:NextNumber(58, 78), rng:NextNumber(40, 56), MOUNTAIN_TONES[1 + (i % 4)])
	mountain(mx + 34, 156 + (i % 2) * 18, rng:NextNumber(56, 76), rng:NextNumber(38, 52), MOUNTAIN_TONES[1 + ((i + 2) % 4)])
end
mountain(264, 6, 76, 56, MOUNTAIN_TONES[2])
mountain(-214, -6, 72, 50, MOUNTAIN_TONES[3])
-- clouds drifting
for i = 1, 8 do
	local cx, cy, cz = rng:NextNumber(-170, 230), rng:NextNumber(90, 110), rng:NextNumber(-100, 100)
	local cloud = { parts = {}, x = cx, y = cy, z = cz, speed = rng:NextNumber(0.6, 1.2) }
	for j = 1, 4 do
		local p = ball(world, "Cloud", Vector3.new(rng:NextNumber(10, 17), rng:NextNumber(3.4, 5.2), rng:NextNumber(7, 10)),
			Vector3.new(cx + (j - 2) * 8, cy + rng:NextNumber(-1, 1.4), cz + rng:NextNumber(-3, 3)),
			Color3.fromRGB(250, 252, 255), Enum.Material.SmoothPlastic, false, 0.52)
		p.CanQuery = false
		table.insert(cloud.parts, { p = p, off = p.Position - Vector3.new(cx, cy, cz) })
	end
	table.insert(anim.clouds, cloud)
end
-- birds circling the forest
for i = 1, 6 do
	local bird = { cx = rng:NextNumber(-110, 190), cz = rng:NextNumber(-46, 46), r = rng:NextNumber(16, 34),
		h = rng:NextNumber(26, 40), speed = rng:NextNumber(0.2, 0.36) * ((i % 2 == 0) and 1 or -1),
		ph = rng:NextNumber(0, 6) }
	local col = ({ Color3.fromRGB(90, 140, 220), Color3.fromRGB(240, 150, 80), Color3.fromRGB(240, 240, 245) })[1 + (i % 3)]
	bird.body = part(world, "BirdBody", Vector3.new(0.55, 0.5, 1.45), Vector3.new(0, 32, 0), col, Enum.Material.SmoothPlastic)
	bird.head = ball(world, "BirdHead", Vector3.new(0.55, 0.55, 0.55), Vector3.new(0, 32, -0.9), col, Enum.Material.SmoothPlastic)
	bird.wingL = part(world, "BirdWing", Vector3.new(2.2, 0.13, 0.85), Vector3.new(-1.2, 32, 0), col, Enum.Material.SmoothPlastic)
	bird.wingR = part(world, "BirdWing", Vector3.new(2.2, 0.13, 0.85), Vector3.new(1.2, 32, 0), col, Enum.Material.SmoothPlastic)
	for _, p in ipairs({ bird.body, bird.head, bird.wingL, bird.wingR }) do p.CanQuery = false end
	table.insert(anim.birds, bird)
end
-- hedge rows + invisible bounds (north/south/west/east)
for x = -152, 214, 14.5 do
	for _, side in ipairs({ -1, 1 }) do
		ball(world, "Hedge", Vector3.new(rng:NextNumber(10, 13), rng:NextNumber(6.5, 9), 8),
			Vector3.new(x + rng:NextNumber(-1.5, 1.5), 2.6, side * 76),
			Color3.fromRGB(38, 102, 58), Enum.Material.Grass, true)
		ball(world, "HedgeTop", Vector3.new(7, 3.2, 5.5), Vector3.new(x, 6.4, side * 76),
			Color3.fromRGB(96, 168, 82), Enum.Material.Grass, false)
	end
end
for z = -70, 70, 14.5 do
	ball(world, "Hedge", Vector3.new(8, rng:NextNumber(6.5, 9), rng:NextNumber(10, 13)),
		Vector3.new(-156, 2.6, z), Color3.fromRGB(52, 112, 58), Enum.Material.Grass, true)
	ball(world, "Hedge", Vector3.new(8, rng:NextNumber(6.5, 9), rng:NextNumber(10, 13)),
		Vector3.new(218, 2.6, z), Color3.fromRGB(52, 112, 58), Enum.Material.Grass, true)
end
local function boundWall(size, pos)
	local w = part(world, "Bound", size, pos, Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, nil, true, 1)
	w.CanQuery = false
end
boundWall(Vector3.new(400, 26, 2), Vector3.new(30, 13, 80))
boundWall(Vector3.new(400, 26, 2), Vector3.new(30, 13, -80))
boundWall(Vector3.new(2, 26, 164), Vector3.new(-158, 13, 0))
boundWall(Vector3.new(2, 26, 164), Vector3.new(220, 13, 0))

local spawn = Instance.new("SpawnLocation")
spawn.Name = "Spawn"
spawn.Size = Vector3.new(10, 1, 10)
spawn.CFrame = CFrame.lookAt(Vector3.new(-118, 0.5, 24), Vector3.new(-84, 0.5, 16)) -- face the pines
spawn.Color = Color3.fromRGB(150, 110, 70)
spawn.Material = Enum.Material.WoodPlanks
spawn.Anchored = true
spawn.CanCollide = true
spawn.CanQuery = true
spawn.Neutral = true
spawn.Duration = 0
spawn.Parent = world
-- declutter: floor text removed (mirrored from approach)
-- spawn plaza: round plank deck + ring + flower beds + stump seats so the
-- first thing seen is a dressed camp, not flat grass (layout unchanged)
do
	local plaza = cyl(world, "SpawnPlaza", 0.5, 21, Vector3.new(-118, 0.42, 24), Color3.fromRGB(190, 148, 98), Enum.Material.WoodPlanks, true)
	plaza.CanQuery = false
	local ring = cyl(world, "SpawnPlazaRing", 0.62, 22.4, Vector3.new(-118, 0.3, 24), WOOD_DARK, Enum.Material.Wood, true)
	ring.CanQuery = false
	for i = 0, 11 do
		local ang = i / 12 * math.pi * 2
		ball(world, "PlazaFlower", Vector3.new(0.72, 0.6, 0.72), -- W3 spawn-eye: was stray bright cubes in foreground
			Vector3.new(-118 + math.cos(ang) * 11.8, 0.8, 24 + math.sin(ang) * 11.8),
			({ Color3.fromRGB(255, 110, 150), Color3.fromRGB(255, 214, 80), Color3.fromRGB(255, 250, 240) })[1 + (i % 3)], Enum.Material.SmoothPlastic, false)
		ball(world, "PlazaLeaf", Vector3.new(2.2, 0.9, 2.2),
			Vector3.new(-118 + math.cos(ang + 0.26) * 11.8, 0.6, 24 + math.sin(ang + 0.26) * 11.8),
			Color3.fromRGB(58, 138, 64), Enum.Material.Grass, false)
	end
	for _, sp in ipairs({ { -126, 30 }, { -110, 31 }, { -124, 15 } }) do
		cyl(world, "StumpSeat", 1.9, 3.0, Vector3.new(sp[1], 0.95, sp[2]), Color3.fromRGB(172, 134, 90), Enum.Material.Wood, true)
		cyl(world, "StumpSeatTop", 0.3, 2.6, Vector3.new(sp[1], 2.0, sp[2]), Color3.fromRGB(226, 196, 148), Enum.Material.Wood, false)
	end
	-- string lights spawn sign -> lamp
	for i = 0, 7 do
		local t = i / 7
		ball(world, "CampBulb", Vector3.new(0.55, 0.7, 0.55),
			Vector3.new(-126 + t * 16, 7.6 - math.sin(t * math.pi) * 1.2, 17 + t * 3),
			Color3.fromRGB(255, 214, 120), Enum.Material.Neon, false)
	end
end

-- Bobby Jan 1: NO physical START/job board (clutter next to the
-- START / TAKE A JOB tabs). Modeled density framing the spawn
-- corridor stays; objective/trail already aim at pine/sawmill.
do
	-- TEXTURE PASS: ground variation, dirt path, plank grain, bark strips
	for i = 0, 13 do
		part(world, "GrassTint", Vector3.new(8 + (i % 3) * 3, 0.12, 6), Vector3.new(-128 + (i * 29) % 90, 0.14, -6 + (i * 17) % 62),
			i % 2 == 0 and Color3.fromRGB(88, 140, 70) or Color3.fromRGB(70, 120, 58), Enum.Material.Grass, nil, false)
		part(world, "DirtPatch", Vector3.new(5, 0.12, 3.4), Vector3.new(-122 + (i * 23) % 70, 0.16, 8 + (i * 13) % 40),
			Color3.fromRGB(122, 96, 66), Enum.Material.Ground, nil, false)
	end
	for i = 0, 7 do
		part(world, "WalkPlank", Vector3.new(6.4, 0.24, 2.9), Vector3.new(-112 + (i % 2) * 7, 0.3, 14 + math.floor(i / 2) * 3.4),
			i % 2 == 0 and Color3.fromRGB(150, 110, 72) or Color3.fromRGB(134, 96, 62), Enum.Material.WoodPlanks, nil, false)
		part(world, "WoodGrain", Vector3.new(5.6, 0.06, 0.3), Vector3.new(-112 + (i % 2) * 7, 0.45, 14 + math.floor(i / 2) * 3.4),
			Color3.fromRGB(104, 74, 46), Enum.Material.Wood, nil, false)
	end
	-- flat log-end inlay where the board stood: ankle-height
	-- procedural detail, walk-over, corridor stays open
	for i, r in ipairs({ 5.2, 3.9, 2.6 }) do
		cyl(world, "PlazaLogInlay", 0.1, r * 2, Vector3.new(-106, 0.5 + i * 0.02, 20),
			i % 2 == 0 and Color3.fromRGB(226, 196, 148) or Color3.fromRGB(172, 134, 90),
			Enum.Material.Wood, false)
	end
	-- flat wood-chip edge strips flanking the spawn->sawmill lane:
	-- procedural ground detail, ankle height, lane stays clear
	for i = 0, 5 do
		for _, sx in ipairs({ -124.5, -111.5 }) do
			part(world, "LaneChipEdge", Vector3.new(1.6, 0.1, 3.4),
				Vector3.new(sx, 0.42, 18 - i * 4.2),
				i % 2 == 0 and Color3.fromRGB(150, 104, 62) or Color3.fromRGB(120, 82, 48),
				Enum.Material.Ground, nil, false)
		end
	end
	local function pine2(x, z, s)
		cyl(world, "SpawnPineTrunk", 7 * s, 1.25 * s, Vector3.new(x, 3.5 * s, z),
			Color3.fromRGB(96, 68, 44), Enum.Material.Wood, true)
		for i = 0, 4 do -- workb modeled tiers: drooping wedge fronds, not balls
			local w = (9.5 - i * 1.6) * s
			local cy = (5.4 + i * 2.6) * s
			ball(world, "SpawnPineCore", Vector3.new(w * 0.55, 2.2 * s, w * 0.55), Vector3.new(x, cy + 0.4 * s, z),
				({ Color3.fromRGB(52, 140, 76), Color3.fromRGB(66, 160, 86) })[i % 2 + 1], Enum.Material.Grass, false)
			for k = 0, 3 do
				local ang = k * math.pi / 2 + i * 0.7
				wedge(world, "SpawnPineFrond", Vector3.new(w * 0.46, 1.15 * s, w * 0.66),
					Vector3.new(x + math.cos(ang) * w * 0.3, cy - 0.3 * s, z + math.sin(ang) * w * 0.3),
					({ Color3.fromRGB(46, 132, 72), Color3.fromRGB(60, 154, 84) })[(i + k) % 2 + 1],
					Enum.Material.Grass, false, Vector3.new(0, -math.deg(ang) + 270, 0))
			end
		end
		for i = 1, 3 do
			local a = i / 3 * math.pi * 2 + x * 0.05
			beam(world, "SpawnPineBranch", Vector3.new(x, 6.2 * s, z),
				Vector3.new(x + math.cos(a) * 3.2 * s, 8.6 * s, z + math.sin(a) * 3.2 * s),
				0.4 * s, Color3.fromRGB(104, 76, 50), Enum.Material.Wood, false)
		end
	end
	pine2(-104, 40, 1.1); pine2(-88, 44, 1.25); pine2(-126, 42, 1.0); pine2(-72, 38, 1.15); pine2(-92, -9, 1.05) -- workb out of yard lane
	-- log stack + crates south of corridor (mill side, off walk line)
	for r = 0, 2 do for i = 0, 3 - r do
		cyl(world, "SpawnLogStack", 9, 1.7, Vector3.new(-102, 0.95 + r * 1.55, 9.5 + i * 1.85 + r * 0.9),
			Color3.fromRGB(150, 108, 66), Enum.Material.Wood, r == 0, Vector3.new(0, 90, 0))
	end end
	for i = 0, 5 do
		part(world, "SpawnCrate", Vector3.new(2.5, 2.2, 2.5),
			Vector3.new(-112 + (i % 3) * 2.8, 1.1 + math.floor(i / 3) * 2.3, 34),
			Color3.fromRGB(168, 130, 84), Enum.Material.WoodPlanks, nil, i < 3, 0, Vector3.new(0, i * 9, 0))
	end
	for i = 0, 8 do -- split-rail fence north of corridor
		local x = -128 + i * 6
		part(world, "SpawnFencePost", Vector3.new(0.55, 3.8, 0.55), Vector3.new(x, 1.9, 36),
			Color3.fromRGB(120, 88, 56), Enum.Material.Wood, nil, i % 3 == 0)
	end
	part(world, "SpawnFenceRail", Vector3.new(52, 0.4, 0.3), Vector3.new(-104, 3.1, 36),
		Color3.fromRGB(140, 104, 66), Enum.Material.Wood)
	part(world, "SpawnFenceRail", Vector3.new(52, 0.4, 0.3), Vector3.new(-104, 1.6, 36),
		Color3.fromRGB(140, 104, 66), Enum.Material.Wood)
	-- horizon cabin + ridge north-east
	part(world, "HorizonCabin", Vector3.new(30, 13, 24), Vector3.new(-58, 6.5, 58),
		Color3.fromRGB(150, 108, 72), Enum.Material.WoodPlanks, nil, true)
	wedge(world, "CabinRoof", Vector3.new(33, 7, 15), Vector3.new(-58, 16.5, 51),
		Color3.fromRGB(110, 74, 60), Enum.Material.Slate, false, Vector3.new(0, 180, 0))
	wedge(world, "CabinRoof", Vector3.new(33, 7, 15), Vector3.new(-58, 16.5, 65),
		Color3.fromRGB(110, 74, 60), Enum.Material.Slate, false)
	part(world, "CabinChimney", Vector3.new(3, 6, 3), Vector3.new(-48, 19, 58),
		Color3.fromRGB(150, 92, 76), Enum.Material.Brick, nil, false)
	for i = -1, 1 do
		part(world, "CabinWindow", Vector3.new(4.4, 5, 0.4), Vector3.new(-58 + i * 9, 7.5, 45.8),
			Color3.fromRGB(255, 226, 170), Enum.Material.Glass, nil, false)
	end
	for i = 0, 4 do
		ball(world, "HorizonRidge", Vector3.new(46 - i * 5, 17 - i * 2, 30),
			Vector3.new(-30 + i * 34, 4, 84 - i * 6), Color3.fromRGB(86, 132, 84), Enum.Material.Grass, false)
	end
	-- crewB detail: chopping stump with axe buried + split halves by
	-- the start board (verb prop, modelled - not a block pile)
	cyl(world, "ChopStump", 1.9, 2.7, Vector3.new(-98, 0.95, 24), Color3.fromRGB(120, 86, 54), Enum.Material.Wood, true)
	cyl(world, "ChopStumpTop", 0.24, 2.45, Vector3.new(-98, 1.98, 24), Color3.fromRGB(228, 198, 150), Enum.Material.Wood, false)
	beam(world, "StumpAxeHandle", Vector3.new(-98, 2.1, 24), Vector3.new(-96.9, 4.6, 24.7), 0.3, Color3.fromRGB(150, 104, 58), Enum.Material.Wood, false)
	wedge(world, "StumpAxeHead", Vector3.new(1.15, 0.85, 0.28), Vector3.new(-98.15, 2.45, 24), Color3.fromRGB(96, 102, 112), Enum.Material.Metal, false, Vector3.new(0, 90, 0))
	for i, off in ipairs({ { -95.8, 22.6, 24 }, { -100.2, 25.6, -30 } }) do
		cyl(world, "SplitHalf", 2.6, 1.15, Vector3.new(off[1], 0.6, off[2]), Color3.fromRGB(214, 178, 128), Enum.Material.Wood, false, Vector3.new(0, off[3], 90))
	end
	lamp(-100, 0, 32); lamp(-84, 0, 30)
end

lamp(-126, 0, 17); lamp(-110, 0, 17)

---------------------------------------------------------------- sawmill
local sellPad = part(world, "SawmillPad", Vector3.new(22, 1, 22), Vector3.new(SELL_POS.X, 0.5, SELL_POS.Z),
	Color3.fromRGB(212, 172, 92), Enum.Material.WoodPlanks, nil, true, 0.08)
-- declutter: floor text removed, billboard above pad remains
billboard(sellPad, "SAWMILL\nSell logs here", 10, 300)
for i = -2, 2 do
	part(world, "PadPlankLine", Vector3.new(21.6, 0.14, 0.5), Vector3.new(SELL_POS.X, 1.04, SELL_POS.Z + i * 4.2),
		WOOD_DARK, Enum.Material.Wood)
end
-- Sell-pad inlay: giant log-slice medallion (rings texture) + chevrons
-- pointing at the mill door + sawdust mounds + corner bollards. Flat /
-- non-collide / non-query: reads as the sell spot with NO new sign.
do
	local med = cyl(world, "SellMedallion", 0.22, 13.5, Vector3.new(SELL_POS.X, 1.12, SELL_POS.Z),
		Color3.fromRGB(232, 198, 148), Enum.Material.Wood, false)
	med.CanQuery = false; med.CastShadow = false
	pcall(function() med:SetAttribute("TexKind", "rings") end)
	local rim = cyl(world, "SellMedallionRim", 0.3, 14.6, Vector3.new(SELL_POS.X, 1.06, SELL_POS.Z),
		Color3.fromRGB(122, 82, 46), Enum.Material.Wood, false)
	rim.CanQuery = false; rim.CastShadow = false
	for _, cz in ipairs({ -8.9, 8.9 }) do -- chevrons toward mill door (-Z) + entry edge, gold inlay
		for _, sgn in ipairs({ -1, 1 }) do
			local ch = part(world, "SellChevron", Vector3.new(3.4, 0.18, 0.85),
				Vector3.new(SELL_POS.X + sgn * 1.45, 1.16, SELL_POS.Z + cz),
				Color3.fromRGB(255, 190, 60), Enum.Material.Neon, nil, false, 0.15,
				Vector3.new(0, sgn * 38, 0))
			ch.CanQuery = false; ch.CastShadow = false
		end
	end
	for _, c in ipairs({ { -9.6, -9.6 }, { 9.6, -9.6 }, { -9.6, 9.6 }, { 9.6, 9.6 } }) do
		local bol = cyl(world, "SellBollard", 2.5, 1.15, Vector3.new(SELL_POS.X + c[1], 1.25, SELL_POS.Z + c[2]),
			Color3.fromRGB(52, 92, 56), Enum.Material.Metal, false, Vector3.new(0, 0, 90))
		bol.CanQuery = false
		local cap = ball(world, "SellBollardCap", Vector3.new(1.25, 1.25, 1.25),
			Vector3.new(SELL_POS.X + c[1], 2.65, SELL_POS.Z + c[2]),
			Color3.fromRGB(255, 190, 60), Enum.Material.Neon, false)
		cap.CanQuery = false; cap.CastShadow = false
		local dust = ball(world, "SawdustMound", Vector3.new(3.6, 1.15, 3.6),
			Vector3.new(SELL_POS.X + c[1] * 1.22, 0.45, SELL_POS.Z + c[2] * 1.22),
			Color3.fromRGB(238, 210, 160), Enum.Material.Sand, false)
		dust.CanQuery = false; dust.CastShadow = false
	end
end
local millSmoke, millSawdust, bladeParts, wheelParts, conveyorLogs
do
	local mx, mz = -118, -25
	-- walls with plank strips, corner posts, glowing windows, open door
	part(world, "MillBack", Vector3.new(27, 12, 0.9), Vector3.new(mx, 6, mz - 8.6), Color3.fromRGB(156, 64, 48), Enum.Material.WoodPlanks, nil, true)
	part(world, "MillSideL", Vector3.new(0.9, 12, 18), Vector3.new(mx - 13.1, 6, mz), Color3.fromRGB(144, 58, 44), Enum.Material.WoodPlanks, nil, true)
	part(world, "MillSideR", Vector3.new(0.9, 12, 18), Vector3.new(mx + 13.1, 6, mz), Color3.fromRGB(144, 58, 44), Enum.Material.WoodPlanks, nil, true)
	part(world, "MillFrontL", Vector3.new(9.5, 12, 0.9), Vector3.new(mx - 8.8, 6, mz + 8.6), Color3.fromRGB(156, 64, 48), Enum.Material.WoodPlanks, nil, true)
	part(world, "MillFrontR", Vector3.new(9.5, 12, 0.9), Vector3.new(mx + 8.8, 6, mz + 8.6), Color3.fromRGB(156, 64, 48), Enum.Material.WoodPlanks, nil, true)
	part(world, "MillLintel", Vector3.new(8.4, 4.2, 0.9), Vector3.new(mx, 9.9, mz + 8.6), Color3.fromRGB(156, 64, 48), Enum.Material.WoodPlanks, nil, true)
	-- round 3: doorway OPEN (was a solid dark slab); worn threshold only
	part(world, "MillThreshold", Vector3.new(8.2, 0.5, 2.2), Vector3.new(mx, 0.55, mz + 8.4), WOOD_DARK, Enum.Material.WoodPlanks, nil, true)
	part(world, "MillDoorL", Vector3.new(3.9, 7.6, 0.35), Vector3.new(mx - 5.6, 3.8, mz + 9.6), WOOD_DARK, Enum.Material.WoodPlanks, nil, false, 0, Vector3.new(0, 42, 0))
	part(world, "MillDoorR", Vector3.new(3.9, 7.6, 0.35), Vector3.new(mx + 5.6, 3.8, mz + 9.6), WOOD_DARK, Enum.Material.WoodPlanks, nil, false, 0, Vector3.new(0, -42, 0))
	for i = -6, 6 do
		if math.abs(i) <= 1 then -- R3: keep the doorway clear, strip above lintel only
			part(world, "MillPlankStrip", Vector3.new(0.5, 4.2, 0.25), Vector3.new(mx + i * 2.05, 9.9, mz + 9.12), WOOD_DARK, Enum.Material.Wood)
		else
			part(world, "MillPlankStrip", Vector3.new(0.5, 12, 0.25), Vector3.new(mx + i * 2.05, 6, mz + 9.12), WOOD_DARK, Enum.Material.Wood)
		end
	end
	for _, wx in ipairs({ mx - 8.8, mx + 8.8 }) do
		part(world, "MillWindow", Vector3.new(3.8, 3.4, 0.3), Vector3.new(wx, 7.4, mz + 9.15),
			Color3.fromRGB(255, 226, 155), Enum.Material.Neon, false, 0.15)
		part(world, "MillWindowFrame", Vector3.new(4.3, 0.45, 0.45), Vector3.new(wx, 9.3, mz + 9.15), WOOD_DARK, Enum.Material.Wood)
		part(world, "MillWindowFrame", Vector3.new(4.3, 0.45, 0.45), Vector3.new(wx, 5.5, mz + 9.15), WOOD_DARK, Enum.Material.Wood)
		part(world, "MillWindowCross", Vector3.new(0.35, 3.4, 0.4), Vector3.new(wx, 7.4, mz + 9.2), WOOD_DARK, Enum.Material.Wood)
	end
	-- gable roof + ridge + chimney with smoke
	wedge(world, "MillRoof", Vector3.new(30, 6.4, 11.4), Vector3.new(mx, 15.2, mz - 5.2),
		Color3.fromRGB(74, 56, 50), Enum.Material.WoodPlanks, true, Vector3.new(0, 0, 0)) -- tall edge +Z toward ridge
	wedge(world, "MillRoof", Vector3.new(30, 6.4, 11.4), Vector3.new(mx, 15.2, mz + 5.2),
		Color3.fromRGB(84, 62, 54), Enum.Material.WoodPlanks, true, Vector3.new(0, 180, 0))
	part(world, "MillRidge", Vector3.new(30.6, 0.7, 1.3), Vector3.new(mx, 18.6, mz), WOOD_DARK, Enum.Material.Wood)
	part(world, "MillChimney", Vector3.new(2.6, 6.5, 2.6), Vector3.new(mx + 8.5, 17.5, mz - 3.5),
		Color3.fromRGB(156, 98, 86), Enum.Material.Brick, nil, true)
	part(world, "MillChimneyCap", Vector3.new(3.3, 0.6, 3.3), Vector3.new(mx + 8.5, 20.9, mz - 3.5),
		Color3.fromRGB(120, 80, 70), Enum.Material.Brick)
	local smokeAnchor = part(world, "SmokeAnchor", Vector3.new(0.5, 0.5, 0.5), Vector3.new(mx + 8.5, 21.4, mz - 3.5),
		Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, nil, false, 1)
	smokeAnchor.CanQuery = false
	local smokeAtt = Instance.new("Attachment")
	smokeAtt.Parent = smokeAnchor
	millSmoke = Instance.new("ParticleEmitter")
	millSmoke.Color = ColorSequence.new(Color3.fromRGB(225, 228, 232))
	millSmoke.Size = NumberSequence.new(1.6)
	millSmoke.Transparency = NumberSequence.new(0.45)
	millSmoke.Lifetime = NumberRange.new(2.2, 3.6)
	millSmoke.Rate = 5
	millSmoke.Speed = NumberRange.new(2.6, 4)
	millSmoke.SpreadAngle = Vector2.new(14, 14)
	millSmoke.Acceleration = Vector3.new(1.6, 1.2, 0)
	millSmoke.Parent = smokeAtt
	boardSign(mx, 12.6, mz + 10.4, "TROY'S SAWMILL", 0, 13)
	lamp(mx - 12, 0, mz + 11.5); lamp(mx + 12, 0, mz + 11.5)
	-- stream + water wheel on the west wall
	part(world, "Stream", Vector3.new(52, 0.4, 8), Vector3.new(mx - 16, 0.08, mz),
		Color3.fromRGB(74, 128, 138), Enum.Material.Glass, nil, true, 0.3) -- declutter muted stream, was bright blue strip
	for i = 1, 4 do -- R3: foam stops at mill west wall
		local f = part(world, "StreamFoam", Vector3.new(rng:NextNumber(2.5, 5), 0.14, 0.9),
			Vector3.new(mx - 38 + i * 5.2, 0.34, mz + rng:NextNumber(-2.6, 2.6)),
			Color3.fromRGB(240, 250, 255), Enum.Material.SmoothPlastic, nil, false, 0.4)
		f.CanQuery = false
	end
	part(world, "StreamBank", Vector3.new(29, 1.1, 1.6), Vector3.new(mx - 27.5, 0.4, mz - 4.7), -- R3: ends at mill west wall, not through interior
		Color3.fromRGB(120, 118, 112), Enum.Material.Rock, nil, true)
	part(world, "StreamBank", Vector3.new(29, 1.1, 1.6), Vector3.new(mx - 27.5, 0.4, mz + 4.7),
		Color3.fromRGB(120, 118, 112), Enum.Material.Rock, nil, true)
	wheelParts = { center = Vector3.new(mx - 15.4, 5.6, mz), parts = {}, angle = 0 }
	for i = 0, 7 do
		local paddle = part(world, "WheelPaddle", Vector3.new(0.55, 3.4, 2.6), wheelParts.center,
			WOOD, Enum.Material.WoodPlanks)
		table.insert(wheelParts.parts, { p = paddle, kind = "paddle", i = i })
		local spoke = part(world, "WheelSpoke", Vector3.new(0.4, 9.6, 0.4), wheelParts.center,
			WOOD_DARK, Enum.Material.Wood)
		table.insert(wheelParts.parts, { p = spoke, kind = "spoke", i = i })
	end
	local hub = cyl(world, "WheelHub", 2.6, 1.7, wheelParts.center, WOOD_DARK, Enum.Material.Wood, false, Vector3.new(0, 0, 0))
	-- hub axis X (wheel spins in YZ plane): no rotation
	beam(world, "WheelSupport", Vector3.new(mx - 15.4, 0, mz - 3.4), wheelParts.center, 0.7, WOOD_DARK, Enum.Material.Wood, true)
	beam(world, "WheelSupport", Vector3.new(mx - 15.4, 0, mz + 3.4), wheelParts.center, 0.7, WOOD_DARK, Enum.Material.Wood, true)
	-- spinning saw blade with teeth + guard + sawdust
	bladeParts = { center = Vector3.new(-102.5, 5.2, -13), parts = {}, angle = 0 }
	local blade = cyl(world, "SawBlade", 0.55, 9.4, bladeParts.center, Color3.fromRGB(204, 210, 220),
		Enum.Material.Metal, false, Vector3.new(0, 0, 0))
	table.insert(bladeParts.parts, { p = blade, kind = "disc" })
	for i = 0, 11 do
		local tooth = part(world, "BladeTooth", Vector3.new(0.6, 1.15, 0.85), bladeParts.center,
			Color3.fromRGB(228, 234, 244), Enum.Material.Metal)
		table.insert(bladeParts.parts, { p = tooth, kind = "tooth", i = i })
	end
	local bladeHub = cyl(world, "BladeHub", 1.5, 1.9, bladeParts.center, Color3.fromRGB(90, 94, 104),
		Enum.Material.Metal, false, Vector3.new(0, 0, 0))
	-- blade hub axis X, same plane as the disc
	part(world, "BladeStand", Vector3.new(2.4, 4.6, 2.4), Vector3.new(-102.5, 2.3, -13),
		Color3.fromRGB(92, 96, 106), Enum.Material.Metal, nil, true)
	part(world, "BladeTable", Vector3.new(7.5, 0.55, 5.4), Vector3.new(-102.5, 4.15, -13),
		WOOD_LIGHT, Enum.Material.WoodPlanks, nil, true)
	local guard = cyl(world, "BladeGuard", 0.9, 10.4, bladeParts.center + Vector3.new(0, 0.4, 0),
		Color3.fromRGB(220, 120, 50), Enum.Material.Metal, false, Vector3.new(0, 0, 0))
	guard.Transparency = 0.72
	guard.CanQuery = false
	local dustAnchor = part(world, "DustAnchor", Vector3.new(0.5, 0.5, 0.5), bladeParts.center + Vector3.new(0, -1.6, 0),
		Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, nil, false, 1)
	dustAnchor.CanQuery = false
	local dustAtt = Instance.new("Attachment")
	dustAtt.Parent = dustAnchor
	millSawdust = Instance.new("ParticleEmitter")
	millSawdust.Color = ColorSequence.new(Color3.fromRGB(232, 204, 150))
	millSawdust.Size = NumberSequence.new(0.4)
	millSawdust.Lifetime = NumberRange.new(0.5, 1.1)
	millSawdust.Rate = 0
	millSawdust.Speed = NumberRange.new(5, 10)
	millSawdust.SpreadAngle = Vector2.new(55, 55)
	millSawdust.Acceleration = Vector3.new(0, -18, 0)
	millSawdust.Parent = dustAtt
	-- log conveyor feeding the blade (logs loop along it)
	local convA = Vector3.new(-90, 2.7, -13)
	local convB = Vector3.new(-100.5, 4.5, -13)
	beam(world, "ConveyorRail", convA + Vector3.new(0, 0, -1.7), convB + Vector3.new(0, 0, -1.7), 0.45, Color3.fromRGB(92, 96, 106), Enum.Material.Metal, true)
	beam(world, "ConveyorRail", convA + Vector3.new(0, 0, 1.7), convB + Vector3.new(0, 0, 1.7), 0.45, Color3.fromRGB(92, 96, 106), Enum.Material.Metal, true)
	for i = 0, 6 do
		local t = i / 6
		local rp = convA:Lerp(convB, t)
		local roller = cyl(world, "ConveyorRoller", 3.6, 0.62, rp, Color3.fromRGB(150, 156, 166),
			Enum.Material.Metal, false, Vector3.new(90, 0, 0))
		roller.CFrame = CFrame.new(rp) * CFrame.Angles(0, math.rad(90), 0) -- axis Z, across conveyor
		if i % 3 == 0 then
			part(world, "ConveyorLeg", Vector3.new(0.5, rp.Y, 0.5), Vector3.new(rp.X, rp.Y / 2, rp.Z - 1.7),
				Color3.fromRGB(92, 96, 106), Enum.Material.Metal, nil, true)
			part(world, "ConveyorLeg", Vector3.new(0.5, rp.Y, 0.5), Vector3.new(rp.X, rp.Y / 2, rp.Z + 1.7),
				Color3.fromRGB(92, 96, 106), Enum.Material.Metal, nil, true)
		end
	end
	conveyorLogs = { a = convA + Vector3.new(0, 1.15, 0), b = convB + Vector3.new(0, 1.15, 0), logs = {} }
	for i = 1, 3 do
		local log = cyl(world, "ConveyorLog", 5.6, 1.9, convA, Color3.fromRGB(122, 82, 50),
			Enum.Material.Wood, false, Vector3.new(90, 0, 0))
		table.insert(conveyorLogs.logs, { p = log, t = (i - 1) / 3 })
	end
	-- plank stacks, log piles, barrels, crates, workbench, axe stump
	local function plankStack(x, z, rotY)
		local g = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(rotY), 0)
		for layer = 0, 4 do
			for i = -1, 1 do
				local cf = g * CFrame.new(0, 0.55 + layer * 0.92, i * 1.85)
				local plank = part(world, "PlankStack", Vector3.new(11, 0.62, 1.65), cf.Position,
					layer % 2 == 0 and WOOD_LIGHT or Color3.fromRGB(196, 158, 108), Enum.Material.WoodPlanks, nil, true)
				plank.CFrame = cf
			end
			if layer < 4 then
				for _, sx in ipairs({ -4.2, 4.2 }) do
					local cf = g * CFrame.new(sx, 1.0 + layer * 0.92, 0)
					local spacer = part(world, "PlankSpacer", Vector3.new(0.7, 0.34, 5.6), cf.Position,
						WOOD_DARK, Enum.Material.Wood)
					spacer.CFrame = cf
				end
			end
		end
	end
	plankStack(-131, 12, 8)
	plankStack(-104, 14, -6)
	logPile(-134, -6, 0, 3)
	logPile(-100, -26, 90, 3)
	barrel(-128, 1.5, 3); barrel(-108, 1.5, 4, Color3.fromRGB(90, 140, 100))
	crate(-130, 0.95, 7, 2.7, 14); crate(-106, 0.95, 8, 2.7, -10); crate(-107.5, 2.8, 8.4, 2.4, 28)
	-- workbench + tools
	part(world, "Workbench", Vector3.new(7, 0.55, 2.8), Vector3.new(-126, 2.9, -13), WOOD_LIGHT, Enum.Material.WoodPlanks, nil, true)
	for _, dx in ipairs({ -3.1, 3.1 }) do
		part(world, "BenchLeg", Vector3.new(0.55, 2.9, 2.4), Vector3.new(-126 + dx, 1.45, -13), WOOD_DARK, Enum.Material.Wood, nil, true)
	end
	beam(world, "BenchAxe", Vector3.new(-128.4, 3.35, -13.4), Vector3.new(-126.6, 3.5, -12.6), 0.22,
		Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
	wedge(world, "BenchAxeHead", Vector3.new(0.3, 1.0, 1.25), Vector3.new(-126.4, 3.55, -12.5),
		Color3.fromRGB(160, 166, 176), Enum.Material.Metal, false, Vector3.new(0, -40, 0))
	-- chopping stump with axe stuck in it
	cyl(world, "ChopStump", 2.1, 3.1, Vector3.new(-112, 1.05, 11), Color3.fromRGB(170, 132, 88), Enum.Material.Wood, true)
	cyl(world, "ChopStumpTop", 0.3, 2.7, Vector3.new(-112, 2.2, 11), Color3.fromRGB(216, 186, 136), Enum.Material.Wood)
	beam(world, "StuckAxe", Vector3.new(-112, 2.3, 11), Vector3.new(-110.9, 5.1, 10.2), 0.26,
		Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
	wedge(world, "StuckAxeHead", Vector3.new(0.34, 1.3, 1.55), Vector3.new(-112.15, 2.75, 11.15),
		Color3.fromRGB(160, 166, 176), Enum.Material.Metal, false, Vector3.new(0, 24, 0))
	for i = 1, 5 do
		local split = cyl(world, "SplitLog", 2.6, 1.05, Vector3.new(-112 + rng:NextNumber(-3.4, 3.4), 0.55, 11 + rng:NextNumber(-3, 3.4)),
			Color3.fromRGB(190, 150, 100), Enum.Material.Wood, true, Vector3.new(90, rng:NextNumber(0, 180), 0))
	end
	-- fence around the mill yard (gap at path + pad)
	for fx = -142, -94, 4 do
		if math.abs(fx + 118) > 12 then
			cyl(world, "YardFencePost", 2.5, 0.5, Vector3.new(fx, 1.25, 16.5), WOOD, Enum.Material.Wood, true)
			ball(world, "YardFenceCap", Vector3.new(0.58, 0.5, 0.58), Vector3.new(fx, 2.62, 16.5), WOOD_DARK, Enum.Material.Wood)
		end
	end
	part(world, "YardFenceRail", Vector3.new(22, 0.34, 0.3), Vector3.new(-133, 2.0, 16.5), WOOD, Enum.Material.Wood)
	part(world, "YardFenceRail", Vector3.new(22, 0.34, 0.3), Vector3.new(-103, 2.0, 16.5), WOOD, Enum.Material.Wood)
end

---------------------------------------------------------------- sawmill detail
do
	for i = 0, 9 do -- mill horizontal siding front (R3: split around doorway)
		local sy = 1.2 + i * 1.12
		if sy < 7.8 then
			for _, segX in ipairs({ -126.6, -109.4 }) do
				part(world, "MillSiding", Vector3.new(9.9, 0.24, 0.18), Vector3.new(segX, sy, -16.28),
					Color3.fromRGB(240, 222, 192), Enum.Material.Wood)
			end
		else
			part(world, "MillSiding", Vector3.new(27.15, 0.24, 0.18), Vector3.new(-118, sy, -16.28),
				Color3.fromRGB(240, 222, 192), Enum.Material.Wood)
		end
	end
	for i = 0, 4 do -- shingle rows up both roof slopes
		local t = i / 4
		part(world, "MillShingle", Vector3.new(30.1, 0.22, 0.6),
			Vector3.new(-118, 12.6 + t * 5.6, -14.6 - t * 4.6), Color3.fromRGB(104, 54, 36), Enum.Material.Wood)
		part(world, "MillShingle", Vector3.new(30.1, 0.22, 0.6),
			Vector3.new(-118, 12.6 + t * 5.6, -35.4 + t * 4.6), Color3.fromRGB(98, 50, 34), Enum.Material.Wood)
	end
	-- sawdust piles + fresh log slices by the blade
	for _, sp in ipairs({ { -99, -8.5, 3.6 }, { -106, -18.5, 2.8 }, { -95, -16, 2.2 } }) do
		ball(world, "SawdustPile", Vector3.new(sp[3], sp[3] * 0.42, sp[3]), Vector3.new(sp[1], 0.55, sp[2]),
			Color3.fromRGB(232, 204, 150), Enum.Material.Sand, true)
	end
	for i = 1, 5 do
		local lx2, lz2 = -98.5 + rng:NextNumber(-1.5, 1.5), -10.5 + i * 0.4
		cyl(world, "LogSlice", 0.42, 1.85, Vector3.new(lx2, 0.62 + i * 0.4, lz2),
			Color3.fromRGB(220, 190, 140), Enum.Material.Wood, true, Vector3.new(rng:NextNumber(-8, 8), 0, 90))
		cyl(world, "LogSliceRing", 0.46, 1.05, Vector3.new(lx2, 0.62 + i * 0.4, lz2),
			Color3.fromRGB(186, 150, 100), Enum.Material.Wood, false, Vector3.new(0, 0, 90))
	end
	-- chop-stump rings
	for i, rd in ipairs({ 2.2, 1.55, 0.9 }) do
		cyl(world, "StumpRing", 0.34, rd, Vector3.new(-112, 2.36, 11),
			i % 2 == 0 and Color3.fromRGB(196, 160, 108) or Color3.fromRGB(226, 196, 146), Enum.Material.Wood)
	end
	-- path cobble speckle along the main track
	for i = 1, 38 do -- W2 trim 54->38 path cobbles
		local px = rng:NextNumber(-148, 208)
		local pz = rng:NextNumber(-4.6, 4.6)
		local cob = ball(world, "PathCobble", Vector3.new(rng:NextNumber(0.8, 1.6), 0.3, rng:NextNumber(0.8, 1.5)),
			Vector3.new(px, 0.36, pz), Color3.fromRGB(150, 138, 120), Enum.Material.Cobblestone, false)
		cob.CanQuery = false
	end
end


---------------------------------------------------------------- mill interior
-- Round 3 ENTERABLE mill (map kept): centre aisle x -121..-115 clear from
-- door (z -16.4) to back wall; office partitioned west with its own doorway;
-- sawmill floor east (carriage rails, plank stacks, tool wall, spare blades).
-- Collidable furniture only where it should block; decor non-collidable.
do
	local mx, mz = -118, -25
	-- plank floor + worn aisle runner + sawdust drifts inside
	for i = 0, 8 do
		part(world, "MillFloorPlank", Vector3.new(25.4, 0.35, 1.92), Vector3.new(mx, 0.42, mz - 7.4 + i * 1.85),
			i % 2 == 0 and WOOD_LIGHT or Color3.fromRGB(164, 122, 80), Enum.Material.WoodPlanks, nil, true)
	end
	part(world, "MillRunner", Vector3.new(5.6, 0.16, 15.5), Vector3.new(mx, 0.68, mz + 0.4), Color3.fromRGB(150, 64, 52), Enum.Material.SmoothPlastic)
	part(world, "MillRunnerStripe", Vector3.new(4.4, 0.18, 15.5), Vector3.new(mx, 0.7, mz + 0.4), Color3.fromRGB(226, 196, 150), Enum.Material.SmoothPlastic)
	for _, dp in ipairs({ { -109, -19, 3.2 }, { -127, -31, 2.6 }, { -111, -30.5, 2.2 } }) do
		ball(world, "MillDustPile", Vector3.new(dp[3], dp[3] * 0.4, dp[3]), Vector3.new(dp[1], 0.85, dp[2]), Color3.fromRGB(232, 204, 150), Enum.Material.Sand, true)
	end
	-- ceiling beams + hanging lanterns (2 point lights max: perf cap)
	for i = -1, 1 do
		part(world, "MillBeam", Vector3.new(26.4, 0.8, 0.9), Vector3.new(mx, 10.6, mz + i * 5.4), WOOD_DARK, Enum.Material.Wood)
	end
	for _, lz in ipairs({ mz - 3.4, mz + 3.8 }) do
		beam(world, "MillLanternCord", Vector3.new(mx, 10.4, lz), Vector3.new(mx, 8.9, lz), 0.1, WOOD_DARK, Enum.Material.Wood)
		local lampBall = ball(world, "MillLantern", Vector3.new(0.95, 1.15, 0.95), Vector3.new(mx, 8.25, lz), Color3.fromRGB(255, 214, 130), Enum.Material.Neon)
		lampBall.CanQuery = false
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 205, 140); pl.Brightness = 1.25; pl.Range = 16 -- W4 range trim
		pl.Parent = lampBall
	end
	-- window light shafts (very faint; painter renders skip trans > 0.9)
	for _, wx in ipairs({ mx - 8.8, mx + 8.8 }) do
		local shaft = wedge(world, "MillShaft", Vector3.new(3.4, 8, 6), Vector3.new(wx, 4.6, mz + 5.2),
			Color3.fromRGB(255, 226, 170), Enum.Material.SmoothPlastic, false, Vector3.new(26, 0, 0), 0.93)
		shaft.CanQuery = false; shaft.CastShadow = false
	end
	-- OFFICE (west): partition wall x=-123.5 with doorway gap z -27.5..-23.5
	part(world, "OfficeWallA", Vector3.new(0.7, 9.5, 6.1), Vector3.new(mx - 5.5, 5.3, mz - 5.55), Color3.fromRGB(196, 164, 120), Enum.Material.WoodPlanks, nil, true)
	part(world, "OfficeWallB", Vector3.new(0.7, 9.5, 5.1), Vector3.new(mx - 5.5, 5.3, mz + 6.05), Color3.fromRGB(196, 164, 120), Enum.Material.WoodPlanks, nil, true)
	part(world, "OfficeLintel", Vector3.new(0.7, 3.6, 4.2), Vector3.new(mx - 5.5, 8.25, mz + 1.5), Color3.fromRGB(196, 164, 120), Enum.Material.WoodPlanks, nil, true)
	part(world, "OfficeDoor", Vector3.new(0.32, 5.9, 3.6), Vector3.new(mx - 4.6, 3.55, mz + 3.9), WOOD_DARK, Enum.Material.WoodPlanks, nil, false, 0, Vector3.new(0, 48, 0))
	local rug = cyl(world, "OfficeRug", 0.14, 6.4, Vector3.new(mx - 9.6, 0.72, mz + 1.2), Color3.fromRGB(96, 120, 96), Enum.Material.SmoothPlastic)
	rug.Size = Vector3.new(0.14, 6.4, 8.6)
	-- desk + ledger + lamp + chair + safe + shelves + map board + clock
	part(world, "OfficeDesk", Vector3.new(6.4, 0.4, 3), Vector3.new(mx - 9.4, 3.15, mz - 4.6), WOOD_LIGHT, Enum.Material.WoodPlanks, nil, true)
	for _, dx in ipairs({ -2.8, 2.8 }) do
		part(world, "DeskSide", Vector3.new(0.5, 2.9, 2.7), Vector3.new(mx - 9.4 + dx, 1.65, mz - 4.6), WOOD_DARK, Enum.Material.Wood, nil, true)
	end
	part(world, "Ledger", Vector3.new(1.9, 0.22, 1.4), Vector3.new(mx - 10.2, 3.48, mz - 4.6), CREAM, Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, 18, 0))
	part(world, "LedgerCover", Vector3.new(2.05, 0.14, 1.55), Vector3.new(mx - 10.2, 3.38, mz - 4.6), Color3.fromRGB(120, 52, 44), Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, 18, 0))
	cyl(world, "DeskLampBase", 0.3, 0.95, Vector3.new(mx - 7.2, 3.5, mz - 5.3), Color3.fromRGB(58, 68, 80), Enum.Material.Metal)
	beam(world, "DeskLampArm", Vector3.new(mx - 7.2, 3.6, mz - 5.3), Vector3.new(mx - 8.1, 5.15, mz - 4.9), 0.16, Color3.fromRGB(58, 68, 80), Enum.Material.Metal)
	ball(world, "DeskLampShade", Vector3.new(1.05, 0.85, 1.05), Vector3.new(mx - 8.25, 5.3, mz - 4.85), Color3.fromRGB(70, 160, 110), Enum.Material.Metal)
	part(world, "OfficeChairSeat", Vector3.new(1.9, 0.35, 1.9), Vector3.new(mx - 9.4, 2.15, mz - 1.9), WOOD, Enum.Material.Wood, nil, true)
	part(world, "OfficeChairBack", Vector3.new(1.9, 2.3, 0.32), Vector3.new(mx - 9.4, 3.6, mz - 1.05), WOOD, Enum.Material.Wood, nil, true)
	for _, cx in ipairs({ -0.75, 0.75 }) do
		for _, cz in ipairs({ -0.75, 0.75 }) do
			cyl(world, "ChairLeg", 2.0, 0.34, Vector3.new(mx - 9.4 + cx, 1.15, mz - 1.9 + cz), WOOD_DARK, Enum.Material.Wood, true)
		end
	end
	part(world, "OfficeSafe", Vector3.new(2.5, 3.1, 2.3), Vector3.new(mx - 11.6, 2.15, mz + 5.9), Color3.fromRGB(52, 60, 70), Enum.Material.Metal, nil, true)
	cyl(world, "SafeDial", 0.3, 0.85, Vector3.new(mx - 10.3, 2.7, mz + 5.9), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false, Vector3.new(0, 0, 0))
	for lvl = 0, 2 do
		local sy = 3.6 + lvl * 1.85
		part(world, "OfficeShelf", Vector3.new(0.9, 0.3, 7.5), Vector3.new(mx - 12.35, sy, mz + 0.8), WOOD_DARK, Enum.Material.Wood, nil, true)
		for i = 0, 5 do
			part(world, "OfficeBook", Vector3.new(0.62, 1.25, 0.78), Vector3.new(mx - 12.35, sy + 0.8, mz - 2.2 + i * 1.15),
				({ Color3.fromRGB(180, 70, 60), Color3.fromRGB(70, 120, 180), Color3.fromRGB(90, 160, 100), Color3.fromRGB(220, 170, 80) })[1 + ((i + lvl) % 4)],
				Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new((i % 3 - 1) * 5, 0, 0))
		end
	end
	part(world, "MapBoard", Vector3.new(6.8, 4.2, 0.3), Vector3.new(mx - 9.4, 6.6, mz - 8.0), Color3.fromRGB(232, 220, 190), Enum.Material.SmoothPlastic)
	for i, mp in ipairs({ { -2.2, 7.4, 70, 140, 90 }, { 0, 6.4, 90, 170, 80 }, { 2.2, 7.6, 60, 110, 70 } }) do
		ball(world, "MapBlob", Vector3.new(1.9, 1.5, 0.2), Vector3.new(mx - 9.4 + mp[1], mp[2], mz - 7.8),
			Color3.fromRGB(mp[3], mp[4], mp[5]), Enum.Material.SmoothPlastic)
	end
	local clockFace = cyl(world, "OfficeClock", 0.3, 2.1, Vector3.new(mx - 5.95, 8.2, mz - 4.5), CREAM, Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 0))
	beam(world, "ClockHandH", Vector3.new(mx - 6.15, 8.2, mz - 4.5), Vector3.new(mx - 6.15, 8.75, mz - 4.5), 0.11, Color3.fromRGB(40, 40, 46), Enum.Material.Metal)
	beam(world, "ClockHandM", Vector3.new(mx - 6.15, 8.2, mz - 4.5), Vector3.new(mx - 6.15, 7.95, mz - 3.85), 0.09, Color3.fromRGB(40, 40, 46), Enum.Material.Metal)
	-- SAWMILL FLOOR (east): carriage rails + log carriage, plank stacks,
	-- tool wall, spare blades, barrels/crates, coat hooks with hats
	for _, rx in ipairs({ mx + 7.6, mx + 10.6 }) do
		beam(world, "CarriageRail", Vector3.new(rx, 0.95, mz - 6.8), Vector3.new(rx, 0.95, mz + 6.8), 0.42, Color3.fromRGB(92, 96, 106), Enum.Material.Metal, true)
	end
	for i = 0, 6 do
		part(world, "RailTie", Vector3.new(4.6, 0.3, 0.8), Vector3.new(mx + 9.1, 0.72, mz - 6 + i * 2), WOOD_DARK, Enum.Material.Wood, nil, true)
	end
	part(world, "CarriageBed", Vector3.new(4.2, 0.55, 6.4), Vector3.new(mx + 9.1, 1.55, mz - 1.5), WOOD, Enum.Material.WoodPlanks, nil, true)
	local carriageLog = cyl(world, "CarriageLog", 6.8, 2.15, Vector3.new(mx + 9.1, 2.95, mz - 1.5), Color3.fromRGB(122, 82, 50), Enum.Material.Wood, true, Vector3.new(0, 90, 0))
	cyl(world, "CarriageLogEnd", 0.3, 1.8, Vector3.new(mx + 9.1, 2.95, mz + 1.95), Color3.fromRGB(220, 190, 140), Enum.Material.Wood, false, Vector3.new(0, 90, 0))
	cyl(world, "CarriageLogRing", 0.34, 1.05, Vector3.new(mx + 9.1, 2.95, mz + 1.95), Color3.fromRGB(186, 150, 100), Enum.Material.Wood, false, Vector3.new(0, 90, 0))
	for layer = 0, 3 do
		for i = -1, 1 do
			part(world, "MillPlankStack", Vector3.new(8.6, 0.58, 1.55), Vector3.new(mx + 8.6, 0.95 + layer * 0.86, mz + 5.6 + i * 1.72),
				layer % 2 == 0 and WOOD_LIGHT or Color3.fromRGB(196, 158, 108), Enum.Material.WoodPlanks, nil, true)
		end
	end
	beam(world, "ToolWallBar", Vector3.new(mx + 12.45, 6.6, mz - 6.4), Vector3.new(mx + 12.45, 6.6, mz + 1.4), 0.3, WOOD_DARK, Enum.Material.Wood, true)
	for i = 0, 4 do
		local tz = mz - 5.8 + i * 1.65
		beam(world, "WallTool", Vector3.new(mx + 12.4, 6.6, tz), Vector3.new(mx + 12.4, 4.7, tz), 0.17, Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
		wedge(world, "WallToolHead", Vector3.new(0.28, 0.95, 1.15), Vector3.new(mx + 12.4, 4.45, tz), Color3.fromRGB(160, 166, 176), Enum.Material.Metal, false, Vector3.new(0, 90, 0))
	end
	for i, bz in ipairs({ mz + 3.4, mz + 5.6 }) do -- spare saw blades leaning on east wall
		local spare = cyl(world, "SpareBlade", 0.32, 3.6 - i * 0.5, Vector3.new(mx + 12.3, 2.2, bz), Color3.fromRGB(204, 210, 220), Enum.Material.Metal, true, Vector3.new(0, 0, 0))
		cyl(world, "SpareBladeHub", 0.5, 0.8, Vector3.new(mx + 12.15, 2.2, bz), Color3.fromRGB(90, 94, 104), Enum.Material.Metal, false, Vector3.new(0, 0, 0))
	end
	barrel(mx + 4.9, 2.05, mz + 7.2, Color3.fromRGB(90, 140, 100))
	crate(mx + 4.7, 1.75, mz - 7.0, 2.5, -14)
	for i = 0, 2 do -- coat hooks + hats by the door (east front wall)
		local hx = mx + 6.4 + i * 2.1
		ball(world, "CoatHook", Vector3.new(0.42, 0.42, 0.42), Vector3.new(hx, 6.1, mz + 8.05), WOOD_DARK, Enum.Material.Wood)
		cyl(world, "HookHatBrim", 0.18, 1.85, Vector3.new(hx, 5.75, mz + 7.95),
			({ Color3.fromRGB(196, 62, 54), Color3.fromRGB(70, 140, 90), Color3.fromRGB(240, 190, 70) })[i + 1], Enum.Material.SmoothPlastic)
		ball(world, "HookHatTop", Vector3.new(1.15, 0.75, 1.15), Vector3.new(hx, 6.05, mz + 7.95),
			({ Color3.fromRGB(196, 62, 54), Color3.fromRGB(70, 140, 90), Color3.fromRGB(240, 190, 70) })[i + 1], Enum.Material.SmoothPlastic)
	end
	-- back-wall wood chart: 9 species swatches (collection tie-in)
	part(world, "WoodChart", Vector3.new(7.6, 4.4, 0.3), Vector3.new(mx, 6.7, mz - 8.25), Color3.fromRGB(232, 220, 190), Enum.Material.SmoothPlastic)
	part(world, "WoodChartFrame", Vector3.new(8.1, 0.45, 0.4), Vector3.new(mx, 9.05, mz - 8.25), WOOD_DARK, Enum.Material.Wood)
	for i = 0, 8 do
		local col = ({ Color3.fromRGB(196, 160, 104), Color3.fromRGB(170, 140, 92), Color3.fromRGB(150, 116, 78),
			Color3.fromRGB(128, 96, 62), Color3.fromRGB(112, 82, 54), Color3.fromRGB(96, 70, 48),
			Color3.fromRGB(140, 88, 58), Color3.fromRGB(120, 72, 50), Color3.fromRGB(168, 92, 60) })[i + 1]
		part(world, "WoodSwatch", Vector3.new(1.15, 1.5, 0.22),
			Vector3.new(mx - 3 + (i % 3) * 3, 7.9 - math.floor(i / 3) * 1.55, mz - 8.05), col, Enum.Material.Wood)
	end
	-- millwright by the carriage (push-pull "saw" role; reacts to fells/slices)
	local mo = makeNPC("Millwright Mo", Vector3.new(mx + 5.9, 0.6, mz - 1.5), -90,
		Color3.fromRGB(90, 120, 180), Color3.fromRGB(70, 62, 54), Color3.fromRGB(150, 102, 72),
		Color3.fromRGB(196, 62, 54), "beanie")
	mo.role = "saw"
	mo.phrase = "Mo: Mind the carriage - slice before you sell!"
	table.insert(anim.npcs, mo)
end

-- Wave 2 interior layer 2: office depth + lumber-yard dressing east of
-- the sell pad (drying racks, sorting tags, wheelbarrow, firewood wall).
-- Map kept; office doorway lane + yard lane path-audited in audit_ground.
do
	local mx, mz = -118, -25
	-- OFFICE depth: filing cabinet, certificates, coat stand, desk clutter,
	-- floor lamp (no extra PointLight: perf cap), plant, rug border.
	part(world, "FilingCabinet", Vector3.new(1.8, 4.6, 2.6), Vector3.new(mx - 6.8, 2.9, mz + 5.5), Color3.fromRGB(96, 110, 96), Enum.Material.Metal, nil, true)
	for i = 0, 2 do
		part(world, "FilingDrawer", Vector3.new(0.16, 1.15, 2.2), Vector3.new(mx - 7.78, 1.7 + i * 1.45, mz + 5.5), Color3.fromRGB(120, 134, 120), Enum.Material.Metal)
		beam(world, "FilingHandle", Vector3.new(mx - 7.95, 1.7 + i * 1.45, mz + 5.0), Vector3.new(mx - 7.95, 1.7 + i * 1.45, mz + 6.0), 0.14, Color3.fromRGB(60, 66, 60), Enum.Material.Metal)
	end
	for i, cz in ipairs({ mz + 3.6, mz + 6.2 }) do -- framed certificates on partition
		part(world, "Certificate", Vector3.new(0.16, 1.7, 2.1), Vector3.new(mx - 5.95, 6.9, cz), CREAM, Enum.Material.SmoothPlastic)
		part(world, "CertificateFrame", Vector3.new(0.12, 1.95, 2.35), Vector3.new(mx - 5.9, 6.9, cz), WOOD_DARK, Enum.Material.Wood)
		ball(world, "CertificateSeal", Vector3.new(0.14, 0.5, 0.5), Vector3.new(mx - 6.08, 6.45, cz + 0.6), Color3.fromRGB(196, 62, 54), Enum.Material.SmoothPlastic)
	end
	cyl(world, "CoatStand", 6.2, 0.42, Vector3.new(mx - 11.8, 3.7, mz + 6.6), WOOD_DARK, Enum.Material.Wood, true)
	for i = 0, 3 do
		local ang = i / 4 * math.pi * 2 + 0.4
		beam(world, "CoatHookArm", Vector3.new(mx - 11.8, 6.5, mz + 6.6),
			Vector3.new(mx - 11.8 + math.cos(ang) * 1.1, 6.95, mz + 6.6 + math.sin(ang) * 1.1), 0.16, WOOD_DARK, Enum.Material.Wood)
	end
	cyl(world, "CoatHatBrim", 0.18, 1.9, Vector3.new(mx - 10.9, 6.55, mz + 6.9), Color3.fromRGB(70, 140, 90), Enum.Material.SmoothPlastic)
	ball(world, "CoatHatTop", Vector3.new(1.15, 0.75, 1.15), Vector3.new(mx - 10.9, 6.85, mz + 6.9), Color3.fromRGB(70, 140, 90), Enum.Material.SmoothPlastic)
	-- desk clutter: paper stack, mug, pencil, stacked ledgers
	part(world, "DeskPapers", Vector3.new(1.7, 0.32, 1.25), Vector3.new(mx - 7.6, 3.55, mz - 3.9), CREAM, Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, -12, 0))
	cyl(world, "DeskMug", 0.75, 0.72, Vector3.new(mx - 11.2, 3.75, mz - 5.4), Color3.fromRGB(196, 62, 54), Enum.Material.SmoothPlastic)
	beam(world, "DeskPencil", Vector3.new(mx - 8.6, 3.5, mz - 4.9), Vector3.new(mx - 7.9, 3.5, mz - 4.4), 0.11, Color3.fromRGB(250, 190, 70), Enum.Material.Wood)
	for i = 0, 1 do
		part(world, "LedgerStack", Vector3.new(1.8, 0.42, 1.35), Vector3.new(mx - 11.4, 3.6 + i * 0.45, mz - 3.8),
			i == 0 and Color3.fromRGB(70, 120, 90) or Color3.fromRGB(120, 52, 44), Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, i * 14 - 6, 0))
	end
	cyl(world, "FloorLampPost", 5.6, 0.36, Vector3.new(mx - 12.1, 3.4, mz - 7.3), Color3.fromRGB(58, 68, 80), Enum.Material.Metal, true)
	ball(world, "FloorLampShade", Vector3.new(1.5, 1.15, 1.5), Vector3.new(mx - 12.1, 6.5, mz - 7.3), Color3.fromRGB(255, 214, 130), Enum.Material.Neon)
	cyl(world, "OfficePlantPot", 1.5, 1.55, Vector3.new(mx - 6.7, 1.35, mz - 6.8), Color3.fromRGB(196, 96, 66), Enum.Material.SmoothPlastic, true)
	for i = 0, 4 do
		local ang = i / 5 * math.pi * 2
		beam(world, "OfficePlantLeaf", Vector3.new(mx - 6.7, 2.1, mz - 6.8),
			Vector3.new(mx - 6.7 + math.cos(ang) * 1.4, 3.8, mz - 6.8 + math.sin(ang) * 1.4), 0.32, Color3.fromRGB(64, 168, 88), Enum.Material.Grass)
	end
	local rugBorder = cyl(world, "OfficeRugBorder", 0.12, 7.1, Vector3.new(mx - 9.6, 0.7, mz + 1.2), Color3.fromRGB(150, 64, 52), Enum.Material.SmoothPlastic)
	rugBorder.Size = Vector3.new(0.12, 7.1, 9.3)
	-- LUMBER YARD (east of sell pad): A-frame drying racks with leaning
	-- planks + species tags, painted yard lines, wheelbarrow, firewood wall.
	for _, rack in ipairs({ { -94, 4.6, 1 }, { -94, -4.6, -1 } }) do
		local rx, rz, lean = rack[1], rack[2], rack[3]
		for _, dx in ipairs({ -4.6, 4.6 }) do
			beam(world, "DryingRackLeg", Vector3.new(rx + dx, 0.3, rz - lean * 1.7), Vector3.new(rx + dx, 4.6, rz), 0.42, WOOD_DARK, Enum.Material.Wood, true)
			beam(world, "DryingRackLeg", Vector3.new(rx + dx, 0.3, rz + lean * 1.7), Vector3.new(rx + dx, 4.6, rz), 0.42, WOOD_DARK, Enum.Material.Wood, true)
		end
		beam(world, "DryingRackBar", Vector3.new(rx - 5.2, 4.6, rz), Vector3.new(rx + 5.2, 4.6, rz), 0.4, WOOD_DARK, Enum.Material.Wood, true)
		for i = 0, 5 do
			local plank = part(world, "DryingPlank", Vector3.new(1.35, 5.4, 0.32),
				Vector3.new(rx - 4 + i * 1.6, 2.45, rz + lean * 0.85),
				i % 2 == 0 and WOOD_LIGHT or Color3.fromRGB(196, 158, 108), Enum.Material.WoodPlanks, nil, true, 0,
				Vector3.new(lean * 19, 0, 0))
			plank.CanQuery = false
		end
		local tag = part(world, "YardTag", Vector3.new(2.6, 1.1, 0.22), Vector3.new(rx, 5.35, rz), WOOD_DARK, Enum.Material.Wood)
		billboard(tag, lean > 0 and "PINE - DRYING" or "OAK - DRYING", 0.1, 150)
	end
	for i = 0, 3 do -- painted yard guide lines (flat, non-collidable)
		local line = part(world, "YardLine", Vector3.new(16, 0.1, 0.55), Vector3.new(-97, 0.48, -7.6 + i * 5.1),
			Color3.fromRGB(250, 220, 120), Enum.Material.SmoothPlastic, nil, false, 0.25)
		line.CanQuery = false
	end
	-- wheelbarrow with sawdust
	part(world, "BarrowTray", Vector3.new(3.6, 1.1, 2.4), Vector3.new(-99, 1.75, -7.4), Color3.fromRGB(70, 140, 90), Enum.Material.Metal, nil, true, 0, Vector3.new(0, 18, 0))
	ball(world, "BarrowDust", Vector3.new(3.0, 1.0, 1.9), Vector3.new(-99, 2.35, -7.4), Color3.fromRGB(232, 204, 150), Enum.Material.Sand)
	cyl(world, "BarrowWheel", 0.4, 1.5, Vector3.new(-100.7, 0.95, -8.2), Color3.fromRGB(44, 46, 54), Enum.Material.SmoothPlastic, true, Vector3.new(0, 18, 0))
	beam(world, "BarrowHandle", Vector3.new(-97.6, 1.6, -8.1), Vector3.new(-95.9, 1.9, -8.7), 0.2, WOOD_DARK, Enum.Material.Wood)
	beam(world, "BarrowHandle", Vector3.new(-97.9, 1.6, -6.6), Vector3.new(-96.2, 1.9, -6.0), 0.2, WOOD_DARK, Enum.Material.Wood)
	-- firewood wall (stacked split logs with end rings, simple build)
	for row = 0, 2 do
		for i = 0, 5 do
			local fx = -91.5 + i * 1.45 + (row % 2) * 0.7
			cyl(world, "Firewood", 3.4, 1.3, Vector3.new(fx, 1.0 + row * 1.28, 9.6), Color3.fromRGB(150, 108, 66), Enum.Material.Wood, true, Vector3.new(90, 0, 0))
			cyl(world, "FirewoodEnd", 0.2, 1.05, Vector3.new(fx, 1.0 + row * 1.28, 7.85), Color3.fromRGB(226, 196, 146), Enum.Material.Wood, false, Vector3.new(90, 0, 0))
		end
	end
	local yardSign = part(world, "YardSign", Vector3.new(4.6, 1.4, 0.3), Vector3.new(-97, 3.4, 7.6), WOOD_DARK, Enum.Material.Wood)
	cyl(world, "YardSignPost", 3.4, 0.45, Vector3.new(-97, 1.7, 7.6), WOOD_DARK, Enum.Material.Wood, true)
	billboard(yardSign, "LUMBER YARD", 0.1, 170)
	-- yard hand (pair-chatter partner for Fred; wave role)
	local yara = makeNPC("Yard Hand Yara", Vector3.new(-99, 0.4, 11.2), 90,
		Color3.fromRGB(90, 170, 120), Color3.fromRGB(84, 70, 58), Color3.fromRGB(196, 140, 105),
		Color3.fromRGB(240, 190, 70), "cap")
	yara.role = "wave"
	yara.phrase = "Yara: Drying racks are full today!"
	table.insert(anim.npcs, yara)
end

---------------------------------------------------------------- trees
local trees = {}
local function shade(color, f)
	return Color3.new(math.clamp(color.R * f, 0, 1), math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
end
local function makeTree(area, x, z)
	local variant = area.variants[rng:NextInteger(1, #area.variants)]
	local s = area.treeScale * rng:NextNumber(0.9, 1.14)
	local model = Instance.new("Model")
	model.Name = "Tree_" .. variant.name
	model.Parent = treesFolder
	local parts = {} -- animated together (shake / fall)
	local canopies = {}
	local function tp(name, size, pos, color, mat, shape, collide, rotDeg)
		local p = part(model, name, size, pos, color, mat, shape, collide, 0, rotDeg)
		table.insert(parts, p)
		return p
	end
	local trunkH
	if variant.style == "pine" then
		trunkH = 9.5 * s
		local trunk = tp("Trunk", Vector3.new(trunkH, 2.1 * s, 2.1 * s), Vector3.new(x, trunkH / 2, z),
			variant.trunk, Enum.Material.Wood, Enum.PartType.Cylinder, true, Vector3.new(0, 0, 90))
		-- bark rings
		for i = 1, 1 do
			tp("BarkRing", Vector3.new(0.5, 2.3 * s, 2.3 * s), Vector3.new(x, trunkH * 0.42, z),
				shade(variant.trunk, 0.78), Enum.Material.Wood, Enum.PartType.Cylinder, false, Vector3.new(0, 0, 90))
		end
		-- workb modeled conifer: each tier is a drooping wedge skirt
		-- (6 sloped fronds) over a small core, not a flat disc plate.
		local layers = { { 11.2, 0.5 }, { 9.0, 0.66 }, { 6.6, 0.82 }, { 4.2, 0.98 } }
		for i, layer in ipairs(layers) do
			local d = layer[1] * s
			local cy = trunkH * layer[2] + 2.2 * s
			local c = tp("Canopy", Vector3.new(1.7 * s, d * 0.62, d * 0.62), Vector3.new(x, cy + 0.5 * s, z),
				shade(variant.canopy, 0.9 + i * 0.09), Enum.Material.Grass, Enum.PartType.Cylinder, false, Vector3.new(0, 0, 90))
			table.insert(canopies, c)
			for k = 0, 5 do
				local ang = k / 6 * math.pi * 2 + i * 0.52 + rng:NextNumber(-0.14, 0.14)
				local frond = wedge(model, "CanopyFrond",
					Vector3.new(d * 0.42, 1.15 * s, d * 0.62),
					Vector3.new(x + math.cos(ang) * d * 0.3, cy - 0.35 * s, z + math.sin(ang) * d * 0.3),
					shade(variant.canopy, 0.84 + i * 0.09 + (k % 2) * 0.07), Enum.Material.Grass, false,
					Vector3.new(0, -math.deg(ang) + 270, 0))
				table.insert(parts, frond)
				table.insert(canopies, frond)
			end
		end
		local spike = wedge(model, "CanopyTop", Vector3.new(2.9 * s, 5.6 * s, 2.9 * s),
			Vector3.new(x, trunkH + 4.6 * s, z), shade(variant.canopy, 1.18), Enum.Material.Grass, false,
			Vector3.new(0, 45, 0))
		table.insert(parts, spike)
		table.insert(canopies, spike)
		-- pine cones
		for i = 1, 2 do
			local ang = rng:NextNumber(0, 6.28)
			tp("PineCone", Vector3.new(0.55 * s, 0.85 * s, 0.55 * s),
				Vector3.new(x + math.cos(ang) * 3.6 * s, trunkH * 0.62, z + math.sin(ang) * 3.6 * s),
				Color3.fromRGB(110, 76, 44), Enum.Material.Wood, Enum.PartType.Ball, false)
		end
	elseif variant.style == "oak" then
		trunkH = 8.6 * s
		tp("Trunk", Vector3.new(trunkH, 2.7 * s, 2.7 * s), Vector3.new(x, trunkH / 2, z),
			variant.trunk, Enum.Material.Wood, Enum.PartType.Cylinder, true, Vector3.new(0, 0, 90))
		if variant.name == "Birch" then
			for i = 1, 4 do
				tp("BirchMark", Vector3.new(0.42, 2.85 * s, 2.85 * s), Vector3.new(x, trunkH * (0.18 + i * 0.18), z),
					Color3.fromRGB(52, 50, 54), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, false, Vector3.new(0, 0, 90))
			end
		end
		-- root flares
		for i = 0, 1 do
			local ang = i / 2 * math.pi * 2 + rng:NextNumber(0, 1)
			local root = wedge(model, "Root", Vector3.new(1.1 * s, 2.2 * s, 2.6 * s),
				Vector3.new(x + math.cos(ang) * 1.5 * s, 0.9 * s, z + math.sin(ang) * 1.5 * s),
				shade(variant.trunk, 0.85), Enum.Material.Wood, false, Vector3.new(0, -math.deg(ang) + 270, 0)) -- tall edge at trunk, slope down outward
			table.insert(parts, root)
		end
		-- branches into the canopy
		for i = 1, 3 do
			local ang = i / 3 * math.pi * 2 + rng:NextNumber(0, 1.2)
			local b = beam(model, "Branch", Vector3.new(x, trunkH * 0.82, z),
				Vector3.new(x + math.cos(ang) * 3.6 * s, trunkH + 2.4 * s, z + math.sin(ang) * 3.6 * s),
				0.85 * s, shade(variant.trunk, 0.9), Enum.Material.Wood)
			table.insert(parts, b)
		end
		local blobs = { -- workb: clustered puffs, no single giant blob
			{ 0, 4.0, 0, 7.4 }, { 3.4, 2.4, 1.9, 5.6 }, { -3.4, 2.7, -1.5, 5.4 },
			{ 1.4, 5.8, -2.4, 5.0 }, { -1.8, 5.4, 2.6, 4.8 }, { 0.4, 7.4, 0.6, 4.4 },
			{ -4.2, 4.2, 3.0, 4.2 }, { 4.3, 4.4, -2.8, 4.3 }, { 2.6, 3.2, 3.6, 3.8 },
			{ -2.8, 3.4, -3.4, 3.7 }, { 0.2, 2.2, -4.2, 3.9 }, { -0.4, 2.4, 4.4, 3.8 },
		}
		for i, b in ipairs(blobs) do
			local c = tp("Canopy", Vector3.new(b[4] * s, b[4] * 0.82 * s, b[4] * s),
				Vector3.new(x + b[1] * s, trunkH + b[2] * s, z + b[3] * s),
				shade(variant.canopy, 0.92 + i * 0.06), Enum.Material.Grass, Enum.PartType.Ball, false)
			table.insert(canopies, c)
		end
		if variant.name == "Oak" then
			for i = 1, 2 do
				local ang = rng:NextNumber(0, 6.28)
				tp("Acorn", Vector3.new(0.5 * s, 0.65 * s, 0.5 * s),
					Vector3.new(x + math.cos(ang) * 4.4 * s, trunkH + 1.2 * s, z + math.sin(ang) * 4.4 * s),
					Color3.fromRGB(196, 150, 84), Enum.Material.SmoothPlastic, Enum.PartType.Ball, false)
			end
		end
	else -- redwood giant
		trunkH = 15 * s
		tp("Trunk", Vector3.new(trunkH, 4.4 * s, 4.4 * s), Vector3.new(x, trunkH / 2, z),
			variant.trunk, Enum.Material.Wood, Enum.PartType.Cylinder, true, Vector3.new(0, 0, 90))
		for i = 1, 2 do
			tp("BarkRing", Vector3.new(0.7, 4.65 * s, 4.65 * s), Vector3.new(x, trunkH * (0.2 + i * 0.24), z),
				shade(variant.trunk, 0.76), Enum.Material.Wood, Enum.PartType.Cylinder, false, Vector3.new(0, 0, 90))
		end
		for i = 0, 2 do
			local ang = i / 3 * math.pi * 2 + 0.4
			local root = wedge(model, "Root", Vector3.new(1.9 * s, 4.2 * s, 4.6 * s),
				Vector3.new(x + math.cos(ang) * 2.6 * s, 1.7 * s, z + math.sin(ang) * 2.6 * s),
				shade(variant.trunk, 0.82), Enum.Material.Wood, false, Vector3.new(0, -math.deg(ang) + 270, 0)) -- tall edge at trunk, slope down outward
			table.insert(parts, root)
		end
		local blobs = { -- workb clustered crown
			{ 0, 4.6, 0, 9.6 }, { 4.6, 2.6, 2.6, 7.0 }, { -4.6, 3.0, -2.2, 6.8 },
			{ 0, 8.4, 0, 7.4 }, { 2.8, 6.4, -3.4, 5.6 }, { -3.0, 6.8, 3.2, 5.4 },
			{ 5.2, 4.8, -1.8, 5.0 }, { -5.4, 5.2, 1.6, 4.9 },
		}
		for i, b in ipairs(blobs) do
			local c = tp("Canopy", Vector3.new(b[4] * s, b[4] * 0.8 * s, b[4] * s),
				Vector3.new(x + b[1] * s, trunkH + b[2] * s, z + b[3] * s),
				shade(variant.canopy, 0.92 + i * 0.06), Enum.Material.Grass, Enum.PartType.Ball, false)
			table.insert(canopies, c)
		end
		-- hanging moss strands
		for i = 1, 3 do
			local ang = rng:NextNumber(0, 6.28)
			tp("Moss", Vector3.new(0.5 * s, 4.6 * s, 0.5 * s),
				Vector3.new(x + math.cos(ang) * 5.2 * s, trunkH + 0.6 * s, z + math.sin(ang) * 5.2 * s),
				Color3.fromRGB(96, 156, 96), Enum.Material.Grass, Enum.PartType.Cylinder, false, Vector3.new(0, 0, 90))
		end
	end
	-- bark texture: vertical dark strips hugging the trunk + root flares
	-- for every style; canopy edge blobs so tiers/blobs read as foliage mass
	local trunkR = (variant.style == "redwood" and 2.2 or variant.style == "oak" and 1.35 or 1.05) * s
	for i = 0, 3 do
		local ang = i / 4 * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local bx, bz = x + math.cos(ang) * trunkR * 0.96, z + math.sin(ang) * trunkR * 0.96
		local strip = beam(model, "BarkStrip", Vector3.new(bx, 0.4, bz),
			Vector3.new(bx * 0.995 + x * 0.005, trunkH * rng:NextNumber(0.55, 0.85), bz * 0.995 + z * 0.005),
			0.3 * s, shade(variant.trunk, 0.68), Enum.Material.Wood)
		table.insert(parts, strip)
	end
	for i = 0, 3 do
		local ang = i / 4 * math.pi * 2 + rng:NextNumber(0, 1.2)
		local root = wedge(model, "RootFlare", Vector3.new(0.95 * s, 1.9 * s, 2.4 * s),
			Vector3.new(x + math.cos(ang) * trunkR * 1.25, 0.75 * s, z + math.sin(ang) * trunkR * 1.25),
			shade(variant.trunk, 0.84), Enum.Material.Wood, false, Vector3.new(0, -math.deg(ang) + 270, 0))
		table.insert(parts, root)
	end
	local canopySnapshot = {}
	for _, c in ipairs(canopies) do table.insert(canopySnapshot, c) end
	for ci, c in ipairs(canopySnapshot) do
		if ci <= 3 then -- R2 perf: 9 edge blobs/tree (was 16), reinvested in NPC/mill detail
			for b = 0, 2 do
				local ang = rng:NextNumber(0, 6.28)
				local rad = c.Size.Y * rng:NextNumber(0.34, 0.46)
				local blob = tp("CanopyBlob",
					Vector3.new(c.Size.Y * 0.34, c.Size.Y * 0.28, c.Size.Y * 0.34),
					Vector3.new(c.Position.X + math.cos(ang) * rad,
						c.Position.Y + rng:NextNumber(-0.8, 0.8) * s,
						c.Position.Z + math.sin(ang) * rad),
					shade(variant.canopy, rng:NextNumber(0.85, 1.16)), Enum.Material.Grass, Enum.PartType.Ball, false)
				table.insert(canopies, blob)
			end
		end
	end
	-- TAPER: stacked trunk segments (wide flare -> narrow top) so trunks
	-- silhouette as trees, not poles; sunlit rim blobs on the west face.
	for seg = 0, 2 do
		local segH = trunkH * 0.36
		local diam = trunkR * 2 * (1.28 - seg * 0.24) * (variant.name == "Birch" and 0.8 or 1)
		tp("TrunkTaper", Vector3.new(segH, diam, diam), Vector3.new(x, segH / 2 + seg * segH * 0.92, z),
			shade(variant.trunk, 0.9 + seg * 0.1), Enum.Material.Wood, Enum.PartType.Cylinder, false, Vector3.new(0, 0, 90))
	end
	for i = 1, 3 do
		local ang = math.pi + rng:NextNumber(-1.1, 1.1) -- west / sun side
		local rr = trunkR * rng:NextNumber(2.6, 4.2)
		local rim = tp("SunRim", Vector3.new(rng:NextNumber(2.2, 3.6) * s, rng:NextNumber(1.8, 2.8) * s, rng:NextNumber(2.2, 3.6) * s),
			Vector3.new(x + math.cos(ang) * rr, trunkH * rng:NextNumber(0.72, 1.18), z + math.sin(ang) * rr),
			Color3.new(math.clamp(variant.canopy.R * 1.45 + 0.1, 0, 1), math.clamp(variant.canopy.G * 1.22 + 0.08, 0, 1), variant.canopy.B * 0.8),
			Enum.Material.Grass, Enum.PartType.Ball, false)
		table.insert(canopies, rim)
	end
	for i = 1, 3 do -- visible branch beams trunk->canopy (all species)
		local ang = i / 4 * math.pi * 2 + rng:NextNumber(-0.4, 0.4)
		local br = beam(model, "BranchBeam", Vector3.new(x, trunkH * 0.78, z),
			Vector3.new(x + math.cos(ang) * trunkR * 3.4, trunkH * 1.02, z + math.sin(ang) * trunkR * 3.4),
			0.55 * s, shade(variant.trunk, 0.88), Enum.Material.Wood)
		table.insert(parts, br)
	end
	-- mulch ring at the base (forest-floor grounding, collidable ground)
	local mulch = cyl(model, "MulchRing", 0.34, trunkR * 4.6, Vector3.new(x, 0.5, z),
		Color3.fromRGB(104, 80, 52), Enum.Material.Ground, true)
	mulch.CanQuery = false
	local shadeDisc = cyl(model, "CanopyShade", 0.1, trunkR * 8.0, Vector3.new(x + 1.2, 0.46, z + 0.8),
		Color3.fromRGB(38, 72, 40), Enum.Material.SmoothPlastic, false)
	shadeDisc.Transparency = 0.68
	shadeDisc.CanQuery = false
	if variant.style == "pine" then
		for i = 0, 5 do -- drooping branch wedges under the lowest tier
			local ang = i / 6 * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
			local br = wedge(model, "PineBranch", Vector3.new(1.5 * s, 0.55 * s, 4.6 * s),
				Vector3.new(x + math.cos(ang) * 3.4 * s, trunkH * 0.52 + 1.5 * s, z + math.sin(ang) * 3.4 * s),
				shade(variant.canopy, 0.82), Enum.Material.Grass, false,
				Vector3.new(0, -math.deg(ang) + 270, 0))
			table.insert(parts, br)
			table.insert(canopies, br)
		end
	end
	local stump = part(model, "Stump", Vector3.new(1.7, 3.0 * s, 3.0 * s), Vector3.new(x, 0.85, z),
		Color3.fromRGB(172, 134, 90), Enum.Material.Wood, Enum.PartType.Cylinder, false, 1, Vector3.new(0, 0, 90))
	local stumpTop = part(model, "StumpTop", Vector3.new(0.3, 2.6 * s, 2.6 * s), Vector3.new(x, 1.78, z),
		Color3.fromRGB(218, 188, 138), Enum.Material.Wood, Enum.PartType.Cylinder, false, 1, Vector3.new(0, 0, 90))
	-- stump growth rings (shown when felled)
	local stumpRings = {}
	for i, rd in ipairs({ 2.05, 1.45, 0.85 }) do
		local ring = part(model, "StumpRing", Vector3.new(0.34, rd * s, rd * s), Vector3.new(x, 1.8, z),
			i % 2 == 0 and Color3.fromRGB(196, 160, 108) or Color3.fromRGB(228, 198, 148),
			Enum.Material.Wood, Enum.PartType.Cylinder, false, 1, Vector3.new(0, 0, 90))
		ring.CanQuery = false
		table.insert(stumpRings, ring)
	end
	-- notch wedge + fall-direction arrow (shown while damaged; verb polish)
	local notch = wedge(model, "Notch", Vector3.new(1.5 * s, 1.15 * s, 1.7 * s), Vector3.new(x, 2.6, z),
		Color3.fromRGB(238, 206, 150), Enum.Material.Wood, false, nil, 1)
	notch.CanQuery = false
	local arrow = wedge(model, "FallArrow", Vector3.new(2.4, 0.34, 5.2), Vector3.new(x, 0.72, z + 5),
		Color3.fromRGB(255, 190, 70), Enum.Material.Neon, false, nil, 1)
	arrow.CanQuery = false
	-- wood-chip particles on the trunk
	local att = Instance.new("Attachment")
	att.Position = Vector3.new(0, 0, 0)
	att.Parent = parts[1]
	local chips = Instance.new("ParticleEmitter")
	chips.Name = "Chips"
	chips.Color = ColorSequence.new(Color3.fromRGB(196, 152, 92))
	chips.Size = NumberSequence.new(0.38)
	chips.Lifetime = NumberRange.new(0.4, 0.85)
	chips.Rate = 0
	chips.Speed = NumberRange.new(6, 11)
	chips.SpreadAngle = Vector2.new(65, 65)
	chips.Acceleration = Vector3.new(0, -26, 0)
	chips.Parent = att
	-- leaf burst when felled / regrown
	local leafAtt = Instance.new("Attachment")
	leafAtt.Parent = canopies[1]
	local leaves = Instance.new("ParticleEmitter")
	leaves.Name = "Leaves"
	leaves.Color = ColorSequence.new(variant.canopy)
	leaves.Size = NumberSequence.new(0.55)
	leaves.Lifetime = NumberRange.new(0.7, 1.4)
	leaves.Rate = 0
	leaves.Speed = NumberRange.new(4, 9)
	leaves.SpreadAngle = Vector2.new(80, 80)
	leaves.Acceleration = Vector3.new(0, -12, 0)
	leaves.Parent = leafAtt
	-- HP billboard (shown while damaged)
	-- HP chip: bark-dark rounded plate + log-ring dot + fill bar that
	-- drains green->amber->red (was a bare text rectangle; core-verb
	-- feedback on every chop). Near-only, damaged-only: no clutter.
	local hpGui = Instance.new("BillboardGui")
	hpGui.Name = "HpGui"
	hpGui.Size = UDim2.fromOffset(136, 40)
	hpGui.StudsOffset = Vector3.new(0, trunkH * 0.62 + 2.5, 0)
	hpGui.MaxDistance = 30 -- near-only: 90 labels must not clutter/perf-hit
	hpGui.Enabled = false
	hpGui.Parent = parts[1]
	local hpPlate = Instance.new("Frame")
	hpPlate.Size = UDim2.fromScale(1, 1)
	hpPlate.BackgroundColor3 = Color3.fromRGB(38, 30, 20)
	hpPlate.BackgroundTransparency = 0.12
	hpPlate.BorderSizePixel = 0
	hpPlate.Parent = hpGui
	local hpCorner = Instance.new("UICorner"); hpCorner.CornerRadius = UDim.new(0, 12); hpCorner.Parent = hpPlate
	local hpStroke = Instance.new("UIStroke")
	hpStroke.Color = Color3.fromRGB(214, 170, 96); hpStroke.Thickness = 2; hpStroke.Parent = hpPlate
	local hpRing = Instance.new("Frame") -- log-end ring icon
	hpRing.Size = UDim2.fromOffset(22, 22); hpRing.Position = UDim2.fromOffset(7, 5)
	hpRing.BackgroundColor3 = Color3.fromRGB(232, 198, 148); hpRing.BorderSizePixel = 0; hpRing.Parent = hpPlate
	local hpRingC = Instance.new("UICorner"); hpRingC.CornerRadius = UDim.new(0.5, 0); hpRingC.Parent = hpRing
	local hpRingIn = Instance.new("Frame")
	hpRingIn.Size = UDim2.fromOffset(12, 12); hpRingIn.Position = UDim2.fromOffset(5, 5)
	hpRingIn.BackgroundColor3 = Color3.fromRGB(196, 152, 96); hpRingIn.BorderSizePixel = 0; hpRingIn.Parent = hpRing
	local hpRingInC = Instance.new("UICorner"); hpRingInC.CornerRadius = UDim.new(0.5, 0); hpRingInC.Parent = hpRingIn
	local hpLabel = Instance.new("TextLabel")
	hpLabel.Size = UDim2.new(1, -40, 0, 20); hpLabel.Position = UDim2.fromOffset(34, 3)
	hpLabel.BackgroundTransparency = 1
	hpLabel.Text = variant.name
	hpLabel.TextColor3 = Color3.fromRGB(255, 244, 214)
	hpLabel.TextSize = 15; hpLabel.TextXAlignment = Enum.TextXAlignment.Left
	hpLabel.Font = Enum.Font.GothamBlack
	hpLabel.Parent = hpPlate
	local hpBarBg = Instance.new("Frame")
	hpBarBg.Size = UDim2.new(1, -16, 0, 8); hpBarBg.Position = UDim2.fromOffset(8, 27)
	hpBarBg.BackgroundColor3 = Color3.fromRGB(18, 14, 10); hpBarBg.BorderSizePixel = 0; hpBarBg.Parent = hpPlate
	local hpBarBgC = Instance.new("UICorner"); hpBarBgC.CornerRadius = UDim.new(0.5, 0); hpBarBgC.Parent = hpBarBg
	local hpFill = Instance.new("Frame")
	hpFill.Name = "HpFill"; hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = Color3.fromRGB(72, 205, 96); hpFill.BorderSizePixel = 0; hpFill.Parent = hpBarBg
	local hpFillC = Instance.new("UICorner"); hpFillC.CornerRadius = UDim.new(0.5, 0); hpFillC.Parent = hpFill
	local baseCFs, baseColors, canopySizes = {}, {}, {}
	for _, p in ipairs(parts) do
		baseCFs[p] = p.CFrame
		baseColors[p] = p.Color
	end
	for _, c in ipairs(canopies) do canopySizes[c] = c.Size end
	table.insert(trees, {
		model = model, parts = parts, canopies = canopies, stump = stump, stumpTop = stumpTop,
		stumpRings = stumpRings, notch = notch, arrow = arrow, trunkR = trunkR,
		chips = chips, leaves = leaves, hpGui = hpGui, hpLabel = hpLabel, hpFill = hpFill,
		area = area, variant = variant, hp = area.hp, maxHp = area.hp, alive = true,
		respawnAt = 0, pos = Vector3.new(x, 0, z), baseCFs = baseCFs, baseColors = baseColors,
		canopySizes = canopySizes, golden = false, falling = false, trunkH = trunkH, scale = s,
	})
end

local TREES_PER_AREA = { pine = 36, oak = 30, redwood = 24 }
for ai, area in ipairs(AREAS) do
	part(world, "Ground_" .. area.id, Vector3.new(area.w, 0.42, area.d), Vector3.new(area.cx, 0.21, area.cz),
		area.ground, Enum.Material.Grass, nil, true)
	-- forest floor variation: leaf-litter discs
	for i = 1, 13 do
		local p = cyl(world, "LeafTint", 0.15, rng:NextNumber(5, 11),
			Vector3.new(area.cx + rng:NextNumber(-area.w / 2 + 4, area.w / 2 - 4), 0.48,
				rng:NextNumber(-area.d / 2 + 4, area.d / 2 - 4)),
			ai == 3 and Color3.fromRGB(126, 100, 72) or Color3.fromRGB(96, 128, 62), Enum.Material.Grass, false)
		p.CanQuery = false; p.CastShadow = false
	end
	boardSign(area.cx - area.w / 2 + 9, 6.2, -area.d / 2 + 7,
		area.name .. (area.cost > 0 and ("\nUnlock: " .. area.cost .. " coins") or "\nFree to chop")
		.. "\n" .. area.logs .. " logs x " .. area.logValue .. " coins", 0, 15)
	-- jittered-grid placement: guaranteed count, path (|z|<9) kept clear
	local cells = {}
	local cols, rows = 8, 8
	for cxI = 1, cols do
		for czI = 1, rows do
			local x = area.cx - area.w / 2 + (cxI - 0.5) * (area.w / cols)
			local z = -area.d / 2 + (czI - 0.5) * (area.d / rows)
			if math.abs(z) > 10 then table.insert(cells, { x = x, z = z }) end
		end
	end
	for i = #cells, 2, -1 do
		local j = rng:NextInteger(1, i)
		cells[i], cells[j] = cells[j], cells[i]
	end
	local placed = 0
	for _, minDist2 in ipairs({ 72, 42, 20 }) do
		for _, cell in ipairs(cells) do
			if placed >= TREES_PER_AREA[area.id] then break end
			local x = cell.x + rng:NextNumber(-2.6, 2.6)
			local z = cell.z + rng:NextNumber(-2.6, 2.6)
			local ok = true
			for _, t in ipairs(trees) do
				local dx, dz = t.pos.X - x, t.pos.Z - z
				if dx * dx + dz * dz < minDist2 then ok = false break end
			end
			if ok then
				makeTree(area, x, z)
				placed = placed + 1
			end
		end
		if placed >= TREES_PER_AREA[area.id] then break end
	end
	-- decor: bushes, rocks, mushrooms, flowers, grass tufts, fallen logs, stumps
	for i = 1, 10 do
		local bx = area.cx + rng:NextNumber(-area.w / 2 + 3, area.w / 2 - 3)
		local bz = rng:NextNumber(-area.d / 2 + 3, area.d / 2 - 3)
		if math.abs(bz) > 7.5 then
			ball(world, "Bush", Vector3.new(rng:NextNumber(2.6, 4.2), rng:NextNumber(2.0, 3.0), rng:NextNumber(2.6, 4.2)),
				Vector3.new(bx, 1.1, bz), Color3.fromRGB(62, 130, 62), Enum.Material.Grass, true)
			ball(world, "BushTop", Vector3.new(2.2, 1.7, 2.2), Vector3.new(bx + 1.1, 2.1, bz + 0.6),
				Color3.fromRGB(76, 148, 70), Enum.Material.Grass)
			for b = 1, 2 do
				ball(world, "Berry", Vector3.new(0.42, 0.42, 0.42),
					Vector3.new(bx + rng:NextNumber(-1.6, 1.6), rng:NextNumber(1.4, 2.6), bz + rng:NextNumber(-1.6, 1.6)),
					Color3.fromRGB(226, 70, 90), Enum.Material.SmoothPlastic)
			end
		end
	end
	for i = 1, 8 do
		local rx = area.cx + rng:NextNumber(-area.w / 2 + 3, area.w / 2 - 3)
		local rz = rng:NextNumber(-area.d / 2 + 3, area.d / 2 - 3)
		if math.abs(rz) > 7.5 then
			ball(world, "Rock", Vector3.new(rng:NextNumber(2.2, 4.4), rng:NextNumber(1.6, 3.2), rng:NextNumber(2.2, 4.2)),
				Vector3.new(rx, 0.9, rz), Color3.fromRGB(132, 132, 138), Enum.Material.Rock, true)
			ball(world, "RockMoss", Vector3.new(2.0, 0.9, 2.0), Vector3.new(rx + 0.6, 2.2, rz),
				Color3.fromRGB(84, 146, 76), Enum.Material.Grass)
		end
	end
	for i = 1, 9 do
		local mx2 = area.cx + rng:NextNumber(-area.w / 2 + 4, area.w / 2 - 4)
		local mz2 = rng:NextNumber(-area.d / 2 + 4, area.d / 2 - 4)
		if math.abs(mz2) > 7 then
			cyl(world, "MushroomStem", 0.85, 0.55, Vector3.new(mx2, 0.85, mz2), CREAM, Enum.Material.SmoothPlastic)
			ball(world, "MushroomCap", Vector3.new(1.35, 0.85, 1.35), Vector3.new(mx2, 1.45, mz2),
				(i % 2 == 0) and Color3.fromRGB(222, 74, 62) or Color3.fromRGB(240, 170, 80), Enum.Material.SmoothPlastic)
		end
	end
	for i = 1, 10 do
		local fx = area.cx + rng:NextNumber(-area.w / 2 + 3, area.w / 2 - 3)
		local fz = rng:NextNumber(-area.d / 2 + 3, area.d / 2 - 3)
		if math.abs(fz) > 6.5 then
			ball(world, "Flower", Vector3.new(0.55, 0.55, 0.55), Vector3.new(fx, 0.95, fz),
				({ Color3.fromRGB(250, 120, 150), Color3.fromRGB(255, 220, 90), Color3.fromRGB(190, 140, 255), CREAM })[1 + (i % 4)],
				Enum.Material.SmoothPlastic)
			cyl(world, "FlowerStem", 0.85, 0.14, Vector3.new(fx, 0.5, fz), Color3.fromRGB(64, 140, 66), Enum.Material.Grass)
		end
	end
	for i = 1, 17 do
		local gx = area.cx + rng:NextNumber(-area.w / 2 + 2, area.w / 2 - 2)
		local gz = rng:NextNumber(-area.d / 2 + 2, area.d / 2 - 2)
		if math.abs(gz) > 6 then
			wedge(world, "GrassTuft", Vector3.new(1.15, rng:NextNumber(1.0, 1.7), 1.15),
				Vector3.new(gx, 0.85, gz), Color3.fromRGB(76, 152, 70), Enum.Material.Grass, false,
				Vector3.new(0, rng:NextNumber(0, 180), 0))
		end
	end
	for i = 1, 3 do
		local lx = area.cx + rng:NextNumber(-area.w / 2 + 8, area.w / 2 - 8)
		local lz = rng:NextNumber(14, area.d / 2 - 6) * ((i % 2 == 0) and 1 or -1)
		local fallen = cyl(world, "FallenLog", rng:NextNumber(8, 12), 1.9, Vector3.new(lx, 1.0, lz),
			Color3.fromRGB(118, 84, 54), Enum.Material.Wood, true, Vector3.new(0, rng:NextNumber(0, 180), 0))
		ball(world, "FallenLogMoss", Vector3.new(3.4, 1.1, 2.2), Vector3.new(lx + 1.4, 1.9, lz),
			Color3.fromRGB(84, 146, 76), Enum.Material.Grass)
	end
	for i = 1, 4 do
		local sx = area.cx + rng:NextNumber(-area.w / 2 + 5, area.w / 2 - 5)
		local sz = rng:NextNumber(12, area.d / 2 - 5) * ((i % 2 == 0) and 1 or -1)
		cyl(world, "DecorStump", 1.8, 2.7, Vector3.new(sx, 0.9, sz), Color3.fromRGB(172, 134, 90), Enum.Material.Wood, true)
		cyl(world, "DecorStumpTop", 0.28, 2.35, Vector3.new(sx, 1.9, sz), Color3.fromRGB(218, 188, 138), Enum.Material.Wood)
	end
	-- undergrowth ferns so oak/redwood floors are not bare between giants
	if ai >= 2 then
		for i = 1, 16 do
			local fx2 = area.cx + rng:NextNumber(-area.w / 2 + 4, area.w / 2 - 4)
			local fz2 = rng:NextNumber(-area.d / 2 + 4, area.d / 2 - 4)
			if math.abs(fz2) > 8 then
				wedge(world, "Fern", Vector3.new(2.6, rng:NextNumber(1.6, 2.6), 2.6),
					Vector3.new(fx2, 1.0, fz2),
					ai == 3 and Color3.fromRGB(62, 128, 72) or Color3.fromRGB(78, 150, 74),
					Enum.Material.Grass, false, Vector3.new(0, rng:NextNumber(0, 180), 0))
				ball(world, "FernTop", Vector3.new(1.7, 1.1, 1.7), Vector3.new(fx2, 2.0, fz2),
					Color3.fromRGB(92, 164, 82), Enum.Material.Grass, false)
			end
		end
	end
	-- forest-floor detail: leaf speckle, twigs, fern cones, path-edge tufts
	for i = 1, 58 do -- W2 trim 80->58 leaf speckle
		local sx3 = area.cx + rng:NextNumber(-area.w / 2 + 2, area.w / 2 - 2)
		local sz3 = rng:NextNumber(-area.d / 2 + 2, area.d / 2 - 2)
		if math.abs(sz3) > 6 then
			local sp = ball(world, "LeafSpeckle", Vector3.new(rng:NextNumber(0.7, 1.5), 0.22, rng:NextNumber(0.7, 1.4)),
				Vector3.new(sx3, 0.52, sz3),
				({ Color3.fromRGB(104, 142, 66), Color3.fromRGB(150, 118, 66), Color3.fromRGB(86, 128, 60), Color3.fromRGB(172, 132, 74) })[1 + (i % 4)],
				Enum.Material.Grass, false)
			sp.CanQuery = false
		end
	end
	for i = 1, 15 do -- W2 trim 22->15 twigs
		local tx3 = area.cx + rng:NextNumber(-area.w / 2 + 3, area.w / 2 - 3)
		local tz3 = rng:NextNumber(-area.d / 2 + 3, area.d / 2 - 3)
		if math.abs(tz3) > 6.5 then
			local ang = rng:NextNumber(0, 6.28)
			beam(world, "Twig", Vector3.new(tx3, 0.58, tz3),
				Vector3.new(tx3 + math.cos(ang) * rng:NextNumber(1.4, 2.6), 0.62, tz3 + math.sin(ang) * rng:NextNumber(1.4, 2.6)),
				0.16, Color3.fromRGB(104, 76, 48), Enum.Material.Wood)
		end
	end
	for i = 1, 18 do -- W2 trim 26->18 grass blade cones (3-blade tufts read soft, not wedges)
		local gx3 = area.cx + rng:NextNumber(-area.w / 2 + 2, area.w / 2 - 2)
		local gz3 = rng:NextNumber(-area.d / 2 + 2, area.d / 2 - 2)
		if math.abs(gz3) > 6 then
			for b = 0, 2 do
				local blade = cyl(world, "GrassBlade", rng:NextNumber(1.0, 1.7), 0.3,
					Vector3.new(gx3 + math.cos(b * 2.1) * 0.34, 0.95, gz3 + math.sin(b * 2.1) * 0.34),
					Color3.fromRGB(82, 158, 72), Enum.Material.Grass, false,
					Vector3.new(rng:NextNumber(-16, 16), 0, 90 + rng:NextNumber(-16, 16)))
				blade.CanQuery = false
			end
		end
	end
	-- gate to the next area: arch + plank barrier + hedge fillers
	if ai < #AREAS then
		local nxt = AREAS[ai + 1]
		local gx = (area.cx + area.w / 2 + nxt.cx - nxt.w / 2) / 2
		for _, side in ipairs({ -1, 1 }) do
			cyl(world, "GatePost", 12, 1.4, Vector3.new(gx, 6, side * 8.6), WOOD_DARK, Enum.Material.Wood, true)
			cyl(world, "GatePostWrap", 0.55, 1.62, Vector3.new(gx, 9.8, side * 8.6), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic)
			cyl(world, "GatePostWrap", 0.55, 1.62, Vector3.new(gx, 2.2, side * 8.6), Color3.fromRGB(186, 158, 110), Enum.Material.SmoothPlastic)
			ball(world, "GatePostCap", Vector3.new(1.6, 1.6, 1.6), Vector3.new(gx, 12.6, side * 8.6),
				Color3.fromRGB(255, 205, 95), Enum.Material.Neon)
			local filler = part(world, "GateWall", Vector3.new(2, 11, 62), Vector3.new(gx, 5.5, side * 40),
				Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, nil, true, 1)
			filler.CanQuery = false
			for hz = 13, 68, 10.5 do
				ball(world, "GateHedge", Vector3.new(7.5, rng:NextNumber(7, 10), 11),
					Vector3.new(gx, 3.0, side * hz), Color3.fromRGB(54, 116, 60), Enum.Material.Grass, true)
			end
		end
		part(world, "GateBeam", Vector3.new(1.3, 1.3, 19.4), Vector3.new(gx, 11.6, 0), WOOD_DARK, Enum.Material.Wood)
		local gate = part(gatesFolder, "Gate_" .. nxt.id, Vector3.new(1.6, 10, 16.4), Vector3.new(gx, 5, 0),
			Color3.fromRGB(122, 86, 52), Enum.Material.WoodPlanks, nil, true, 0.22)
		sign(gate, nxt.name .. "\n" .. nxt.cost .. " coins\nUnlock in Shop", Enum.NormalId.Left)
		sign(gate, nxt.name .. "\n" .. nxt.cost .. " coins", Enum.NormalId.Right)
		billboard(gate, nxt.name .. " - " .. nxt.cost .. " coins", 8.6, 320)
		local gp = Instance.new("ProximityPrompt")
		gp.Name = "UnlockPrompt"; gp.ActionText = "Unlock " .. nxt.name; gp.ObjectText = nxt.cost .. " coins"
		gp.KeyboardKeyCode = Enum.KeyCode.E; gp.HoldDuration = 0.6; gp.MaxActivationDistance = 13
		gp.RequiresLineOfSight = false; gp.Parent = gate
		table.insert(gatePrompts, { prompt = gp, area = nxt })
		lamp(gx - 3.4, 0, -10.5)
		lamp(gx - 3.4, 0, 10.5)
		-- W4 zone-arrival dressing (eye critique: flat dark path centre past
		-- the gate): warm stepping stones + lantern posts (neon only, NO new
		-- PointLight) + fern/mushroom clusters, all off the walk lane.
		for i = 0, 5 do
			cyl(world, "ArrivalStone", 0.32, 3.4 - (i % 2) * 0.7,
				Vector3.new(gx + 4 + i * 3.4, 0.62, (i % 2 == 0) and -0.9 or 0.9),
				Color3.fromRGB(196, 176, 148), Enum.Material.Slate, false)
		end
		for _, side in ipairs({ -1, 1 }) do
			for _, dx in ipairs({ 5, 15 }) do
				cyl(world, "ArrivalLanternPost", 4.4, 0.44,
					Vector3.new(gx + dx, 2.4, side * 6.4), WOOD_DARK, Enum.Material.Wood, false)
				ball(world, "ArrivalLantern", Vector3.new(0.95, 1.15, 0.95),
					Vector3.new(gx + dx, 5.1, side * 6.4),
					(nxt.id == "redwood") and Color3.fromRGB(255, 170, 110)
					or Color3.fromRGB(255, 214, 130), Enum.Material.Neon, false, 0.1)
			end
			wedge(world, "ArrivalFern", Vector3.new(3.0, 2.4, 3.0),
				Vector3.new(gx + 9, 1.2, side * 8.6), Color3.fromRGB(62, 140, 76),
				Enum.Material.Grass, false, Vector3.new(0, side * 30, 0))
			ball(world, "ArrivalFernTop", Vector3.new(2.0, 1.3, 2.0),
				Vector3.new(gx + 9, 2.5, side * 8.6), Color3.fromRGB(84, 162, 88),
				Enum.Material.Grass, false)
			cyl(world, "ArrivalMushroomStem", 1.1, 0.55,
				Vector3.new(gx + 12.5, 0.95, side * 7.4), CREAM, Enum.Material.SmoothPlastic, false)
			ball(world, "ArrivalMushroomCap", Vector3.new(1.7, 0.95, 1.7),
				Vector3.new(gx + 12.5, 1.75, side * 7.4),
				(nxt.id == "redwood") and Color3.fromRGB(196, 84, 60)
				or Color3.fromRGB(214, 140, 70), Enum.Material.SmoothPlastic, false)
		end
	end
end


-- WAVE 5 final detail (eye critique: flat grass foreground from spawn,
-- flat red mill back wall, flat trunk walls at redwood arrival):
-- stump seats with log-end rings flanking the spawn branch path,
-- interior plank strips + hanging saw blades + sawdust piles in the
-- mill, fallen logs + fern balls flanking the redwood path.
-- All non-collidable decor, off walk lanes / office doorway.
do
	for _, sx in ipairs({ -126.5, -109.5 }) do
		for _, zz in ipairs({ 13, 19.5, 26 }) do
			cyl(world, "StumpSeat", 1.7, 2.3, Vector3.new(sx, 0.85, zz),
				Color3.fromRGB(116, 82, 52), Enum.Material.Wood, false)
			cyl(world, "StumpTop", 0.22, 2.05, Vector3.new(sx, 1.78, zz),
				Color3.fromRGB(222, 192, 146), Enum.Material.WoodPlanks, false)
			cyl(world, "StumpRing", 0.26, 1.15, Vector3.new(sx, 1.8, zz),
				Color3.fromRGB(178, 140, 92), Enum.Material.Wood, false)
		end
	end
	-- Round 4 iter2: mill side walls were flat red in the inside eye;
	-- vertical plank strips on both interior side walls.
	for _, sx in ipairs({ -130.55, -105.45 }) do
		for i = 0, 5 do
			part(world, "MillSideStrip", Vector3.new(0.2, 11.4, 0.55),
				Vector3.new(sx, 6, -31.5 + i * 2.9), WOOD_DARK,
				Enum.Material.Wood, nil, false)
		end
	end
	for i = -4, 4 do -- mill interior back-wall plank strips (mx=-118, mz=-25)
		part(world, "MillWallStrip", Vector3.new(0.55, 11.4, 0.2),
			Vector3.new(-118 + i * 2.9, 6, -33.02), WOOD_DARK,
			Enum.Material.Wood, nil, false)
	end
	for _, bx in ipairs({ -124.5, -118, -111.5 }) do
		cyl(world, "HangingSawBlade", 0.22, 3.1, Vector3.new(bx, 8.6, -32.85),
			Color3.fromRGB(196, 202, 210), Enum.Material.Metal, false,
			Vector3.new(0, 90, 0))
		cyl(world, "SawBladeHub", 0.4, 0.8, Vector3.new(bx, 8.6, -32.8),
			Color3.fromRGB(90, 70, 48), Enum.Material.Wood, false,
			Vector3.new(0, 90, 0))
	end
	for _, px in ipairs({ -123, -113 }) do
		ball(world, "SawdustPile", Vector3.new(4.2, 1.15, 3.4),
			Vector3.new(px, 0.55, -21.5), Color3.fromRGB(232, 206, 156),
			Enum.Material.Sand, false)
	end
	-- Round 4: spawn branch path read as flat grass with stumps; stone
	-- edging + worn dirt centre strip give the path a surface.
	for i = 0, 7 do
		for _, sx in ipairs({ -122.3, -113.7 }) do
			ball(world, "SpawnPathStone", Vector3.new(1.15, 0.62, 1.5),
				Vector3.new(sx + (i % 2) * 0.35, 0.32, 7 + i * 3.1),
				i % 2 == 0 and Color3.fromRGB(146, 140, 130) or Color3.fromRGB(122, 116, 106),
				Enum.Material.Slate, false)
		end
		part(world, "SpawnPathWorn", Vector3.new(5.6, 0.1, 2.7),
			Vector3.new(-118, 0.14, 7 + i * 3.1),
			i % 2 == 0 and Color3.fromRGB(150, 122, 88) or Color3.fromRGB(138, 112, 80),
			Enum.Material.Ground, nil, false)
	end
	for _, sz in ipairs({ -7.6, 7.6 }) do -- redwood arrival fallen logs
		cyl(world, "FallenLog", 10.5, 1.7, Vector3.new(124, 0.9, sz),
			Color3.fromRGB(128, 78, 50), Enum.Material.Wood, false,
			Vector3.new(0, 0, 0))
		for _, ex in ipairs({ 118.9, 129.1 }) do
			cyl(world, "FallenLogEnd", 0.3, 1.5, Vector3.new(ex, 0.9, sz),
				Color3.fromRGB(224, 194, 148), Enum.Material.WoodPlanks, false,
				Vector3.new(0, 0, 0))
		end
		for i = 0, 2 do
			ball(world, "ArrivalFernBall", Vector3.new(2.3, 1.5, 2.3),
				Vector3.new(119 + i * 5.5, 0.8, sz + (sz < 0 and -1.8 or 1.8)),
				Color3.fromRGB(58, 136, 72), Enum.Material.Grass, false)
		end
	end
end

-- bonus grove marker (moved by server; x2 log value in that area)
local bonusRing = cyl(world, "BonusRing", 0.4, 17, Vector3.new(-50, 0.75, 20),
	Color3.fromRGB(255, 215, 70), Enum.Material.Neon)
bonusRing.Transparency = 0.45
bonusRing.CanQuery = false
local bonusBeam = cyl(world, "BonusBeam", 48, 2.2, Vector3.new(-50, 24, 20),
	Color3.fromRGB(255, 225, 120), Enum.Material.Neon)
bonusBeam.Transparency = 0.85
bonusBeam.CanQuery = false
local bonusLabel = billboard(bonusRing, "BONUS x2 AREA\nPine Forest", 10, 320)

---------------------------------------------------------------- NPC lumberjacks + deer
local function propTree(x, z, scale)
	local s = scale or 1
	local model = Instance.new("Model")
	model.Name = "PropTree"
	model.Parent = world
	cyl(model, "PropTrunk", 10 * s, 2.3 * s, Vector3.new(x, 5 * s, z), Color3.fromRGB(96, 63, 39), Enum.Material.Wood, true)
	for i, layer in ipairs({ { 10.5, 6.2 }, { 8.4, 8.6 }, { 6.0, 10.9 } }) do
		cyl(model, "PropCanopy", 3.0 * s, layer[1] * s, Vector3.new(x, layer[2] * s, z),
			shade(Color3.fromRGB(46, 112, 56), 0.92 + i * 0.09), Enum.Material.Grass)
	end
	return model
end
local jack1 = makeNPC("Big Bruno", Vector3.new(-72, 0.4, 17.5), -90,
	Color3.fromRGB(196, 62, 54), Color3.fromRGB(70, 80, 104), Color3.fromRGB(232, 186, 150),
	Color3.fromRGB(60, 64, 74), "beanie")
jack1.role = "chop"
jack1.phrase = "Bruno: Gold centre, every time!"
propTree(-75.5, 17.5, 0.95)
npcAxe(jack1)
table.insert(anim.npcs, jack1)
local jack2 = makeNPC("Oakwood Olga", Vector3.new(34, 0.4, -19.5), 90,
	Color3.fromRGB(70, 140, 90), Color3.fromRGB(96, 74, 52), Color3.fromRGB(196, 140, 105),
	Color3.fromRGB(240, 190, 70), "cap")
jack2.role = "chop"
jack2.phrase = "Olga: Slice before you sell, +20%"
propTree(30.5, -19.5, 1.15)
npcAxe(jack2)
table.insert(anim.npcs, jack2)
local foreman = makeNPC("Foreman Fred", Vector3.new(-108, 0.4, 8.5), 180,
	Color3.fromRGB(240, 170, 60), Color3.fromRGB(60, 66, 84), Color3.fromRGB(238, 196, 160),
	Color3.fromRGB(250, 220, 90), "cap")
foreman.role = "wave"
foreman.phrase = "Fred: Sell on the pad, slice first!"
table.insert(anim.npcs, foreman)

-- Wave 2 NPC layer 2: personality lines rotate near players; pair chatter
-- alternates on a shared clock (Fred/Yara in the yard, Bruno/Olga by radio
-- call across the groves - they shout, it's a lumber camp).
do
	local byName = {}
	for _, rig in ipairs(anim.npcs) do byName[rig.baseName] = rig end
	local lines = {
		["Millwright Mo"] = { "Mo: Mind the carriage - slice before you sell!", "Mo: Office ledger's never wrong. I am, sometimes.", "Mo: Blade sings when the slice is straight" },
		["Big Bruno"] = { "Bruno: Gold centre, every time!", "Bruno: Pine fears me. Oak respects me.", "Bruno: Streaks make the needle faster, eh?" },
		["Oakwood Olga"] = { "Olga: Slice before you sell, +20%", "Olga: Olga counts rings. Olga knows.", "Olga: Redwood next, if your axe is ready" },
		["Foreman Fred"] = { "Fred: Sell on the pad, slice first!", "Fred: Yard's east, racks are labelled", "Fred: Full carry? Sell, don't hoard", "Fred: Log truck's parked on the road - decoration, not for driving" },
		["Yard Hand Yara"] = { "Yara: Drying racks are full today!", "Yara: Pine left, oak right - mind the tags", "Yara: Firewood wall's my masterpiece" },
	}
	for name, phrases in pairs(lines) do
		if byName[name] then byName[name].phrases = phrases end
	end
	local function pairChatter(aName, bName, script)
		local a, b = byName[aName], byName[bName]
		if a and b then
			a.chatter, a.chatterSide = script, 0
			b.chatter, b.chatterSide = script, 1
		end
	end
	pairChatter("Foreman Fred", "Yard Hand Yara", {
		"Fred: Yara, pine rack ready?", "Yara: Drying since dawn, Fred!",
		"Fred: And the firewood?", "Yara: Stacked and counted!" })
	pairChatter("Big Bruno", "Oakwood Olga", {
		"Bruno: Olga! Crit streak, five!", "Olga: Olga had six yesterday.",
		"Bruno: ...The needle got faster!", "Olga: It does that. Keep up." })
end

local function makeDeer(x, z, home)
	local model = Instance.new("Model")
	model.Name = "Deer"
	model.Parent = npcFolder
	local brown = Color3.fromRGB(168, 118, 78)
	local light = Color3.fromRGB(214, 178, 138)
	local deer = { model = model, pos = Vector3.new(x, 0, z), home = home, yaw = rng:NextNumber(0, 6.28),
		target = nil, waitUntil = 0, parts = {}, legs = {} }
	local function dp(name, size, off, color, shape)
		local p = part(model, name, size, Vector3.new(x, 0, z) + off, color, Enum.Material.SmoothPlastic, shape, false)
		deer.parts[p] = off
		return p
	end
	deer.body = dp("DeerBody", Vector3.new(1.55, 1.7, 3.3), Vector3.new(0, 2.85, 0), brown, Enum.PartType.Ball)
	dp("DeerBelly", Vector3.new(1.35, 1.3, 2.9), Vector3.new(0, 2.55, 0), light, Enum.PartType.Ball)
	for i = 1, 5 do
		dp("DeerSpot", Vector3.new(0.4, 0.3, 0.4),
			Vector3.new(rng:NextNumber(-0.6, 0.6), 3.55, rng:NextNumber(-1.2, 1.2)), CREAM, Enum.PartType.Ball)
	end
	deer.neck = dp("DeerNeck", Vector3.new(0.85, 1.9, 0.95), Vector3.new(0, 4.0, -1.75), brown)
	deer.head = dp("DeerHead", Vector3.new(0.95, 1.0, 1.5), Vector3.new(0, 5.0, -2.35), brown)
	dp("DeerSnout", Vector3.new(0.62, 0.62, 0.8), Vector3.new(0, 4.8, -3.25), light)
	dp("DeerNose", Vector3.new(0.4, 0.36, 0.3), Vector3.new(0, 4.92, -3.7), Color3.fromRGB(44, 36, 34), Enum.PartType.Ball)
	dp("DeerEarL", Vector3.new(0.28, 0.85, 0.5), Vector3.new(-0.68, 5.55, -2.1), brown)
	dp("DeerEarR", Vector3.new(0.28, 0.85, 0.5), Vector3.new(0.68, 5.55, -2.1), brown)
	for _, side in ipairs({ -1, 1 }) do
		local antler = beam(model, "DeerAntler", Vector3.new(x + side * 0.4, 5.5, z - 2.0),
			Vector3.new(x + side * 0.95, 7.0, z - 1.55), 0.17, Color3.fromRGB(196, 170, 132), Enum.Material.Wood)
		deer.parts[antler] = "antler" .. side
		local tine = beam(model, "DeerAntlerTine", Vector3.new(x + side * 0.72, 6.35, z - 1.75),
			Vector3.new(x + side * 1.25, 7.15, z - 2.15), 0.13, Color3.fromRGB(196, 170, 132), Enum.Material.Wood)
		deer.parts[tine] = "tine" .. side
	end
	dp("DeerTail", Vector3.new(0.5, 0.95, 0.5), Vector3.new(0, 3.5, 1.8), light)
	for _, legDef in ipairs({ { -0.52, -1.15 }, { 0.52, -1.15 }, { -0.52, 1.2 }, { 0.52, 1.2 } }) do
		local leg = dp("DeerLeg", Vector3.new(0.48, 2.3, 0.52), Vector3.new(legDef[1], 1.15, legDef[2]), brown)
		table.insert(deer.legs, leg)
	end
	table.insert(anim.deer, deer)
	return deer
end
do -- hero first-tree base (spruce nearest the tutorial marker): sign, lantern,
	-- mushroom ring, carved notch board. Static base dressing: tree can fall
	-- and regrow without leaving floating props.
	local hx, hz = -75.3, 16.7
	boardSign(hx - 3.4, 4.4, hz + 3.2, "FIRST TREE\nGold centre = CRIT", -38, 8)
	lamp(hx + 3.6, 0.4, hz + 2.8)
	for i = 0, 7 do
		local ang = i / 8 * math.pi * 2 + 0.4
		local mx2, mz2 = hx + math.cos(ang) * 3.1, hz + math.sin(ang) * 3.1
		cyl(world, "HeroMushroomStem", 0.55, 0.34, Vector3.new(mx2, 0.72, mz2),
			Color3.fromRGB(240, 232, 214), Enum.Material.SmoothPlastic, false)
		ball(world, "HeroMushroomCap", Vector3.new(0.95, 0.55, 0.95), Vector3.new(mx2, 1.08, mz2),
			i % 2 == 0 and Color3.fromRGB(214, 84, 62) or Color3.fromRGB(232, 170, 80),
			Enum.Material.SmoothPlastic, false)
	end
	for i = 1, 4 do -- fresh chips scattered where the tutorial swing lands
		part(world, "HeroChip", Vector3.new(0.9, 0.16, 0.4),
			Vector3.new(hx - 2.2 + i * 0.7, 0.62, hz - 2.4 + (i % 2) * 0.8),
			Color3.fromRGB(226, 196, 146), Enum.Material.Wood, nil, false, 0, Vector3.new(0, i * 37, 0))
	end
end
do -- mill yard richness: plank-end grain on stacks, hanging tools, log arch
	for _, sx in ipairs({ -131, -104 }) do
		for layer = 0, 4 do
			part(world, "PlankEndGrain", Vector3.new(0.3, 0.5, 5.2),
				Vector3.new(sx + 5.6, 0.55 + layer * 0.92, sx == -131 and 12 or 14),
				Color3.fromRGB(226, 196, 146), Enum.Material.Wood, nil, false)
		end
	end
	beam(world, "ToolRackBar", Vector3.new(-129.5, 5.6, -11.2), Vector3.new(-122.5, 5.6, -11.2), 0.3,
		WOOD_DARK, Enum.Material.Wood, true)
	for i = 0, 3 do
		local tx = -128.6 + i * 1.9
		beam(world, "HangingTool", Vector3.new(tx, 5.6, -11.2), Vector3.new(tx, 3.9, -11.2), 0.18,
			Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
		wedge(world, "HangingToolHead", Vector3.new(0.28, 0.95, 1.15), Vector3.new(tx, 3.65, -11.2),
			Color3.fromRGB(160, 166, 176), Enum.Material.Metal, false, Vector3.new(0, 90, 0))
	end
	for _, side in ipairs({ -1, 1 }) do -- log arch over the sell pad approach
		cyl(world, "MillArchPost", 11, 1.35, Vector3.new(-118 + side * 12.5, 5.5, 12.5),
			Color3.fromRGB(110, 76, 46), Enum.Material.Wood, true)
		cyl(world, "MillArchWrap", 0.5, 1.58, Vector3.new(-118 + side * 12.5, 9.6, 12.5),
			Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic)
	end
	beam(world, "MillArchBeam", Vector3.new(-131, 11.2, 12.5), Vector3.new(-105, 11.2, 12.5), 1.05,
		Color3.fromRGB(110, 76, 46), Enum.Material.Wood)
	for i = 0, 8 do
		ball(world, "MillArchBulb", Vector3.new(0.55, 0.7, 0.55),
			Vector3.new(-128.5 + i * 2.6, 10.35 - math.sin(i / 8 * math.pi) * 0.8, 12.5),
			Color3.fromRGB(255, 214, 120), Enum.Material.Neon)
	end
end
makeDeer(-38, 30, Vector3.new(-38, 0, 30))
makeDeer(72, -32, Vector3.new(72, 0, -32))


-- butterflies over the flower patches
for i = 1, 7 do
	local bf = { cx = rng:NextNumber(-90, 190), cz = rng:NextNumber(-40, 40),
		ph = rng:NextNumber(0, 6), speed = rng:NextNumber(0.5, 0.9) }
	local col = ({ Color3.fromRGB(250, 150, 200), Color3.fromRGB(140, 190, 255),
		Color3.fromRGB(255, 210, 90), Color3.fromRGB(190, 150, 255) })[1 + (i % 4)]
	bf.body = part(world, "ButterflyBody", Vector3.new(0.22, 0.22, 0.85), Vector3.new(bf.cx, 3, bf.cz),
		Color3.fromRGB(52, 44, 40), Enum.Material.SmoothPlastic)
	bf.wingL = part(world, "ButterflyWing", Vector3.new(1.05, 0.08, 0.8), Vector3.new(bf.cx - 0.6, 3, bf.cz),
		col, Enum.Material.SmoothPlastic, nil, false, 0.18)
	bf.wingR = part(world, "ButterflyWing", Vector3.new(1.05, 0.08, 0.8), Vector3.new(bf.cx + 0.6, 3, bf.cz),
		col, Enum.Material.SmoothPlastic, nil, false, 0.18)
	for _, p in ipairs({ bf.body, bf.wingL, bf.wingR }) do p.CanQuery = false end
	table.insert(anim.butterflies, bf)
end
-- log cart parked by the sawmill pad
do
	local cx, cz, yaw = -104, 6.5, -18
	local g = CFrame.new(cx, 0, cz) * CFrame.Angles(0, math.rad(yaw), 0)
	local function cp(name, size, off, color, mat, shape, rot)
		local cf = g * CFrame.new(off) * (rot or CFrame.new())
		local p = part(world, name, size, cf.Position, color, mat or Enum.Material.Wood, shape, true)
		p.CFrame = cf
		return p
	end
	cp("CartBed", Vector3.new(7.5, 0.55, 4.4), Vector3.new(0, 2.2, 0), WOOD_LIGHT, Enum.Material.WoodPlanks)
	cp("CartSideL", Vector3.new(7.5, 1.7, 0.4), Vector3.new(0, 3.2, -2.05), WOOD)
	cp("CartSideR", Vector3.new(7.5, 1.7, 0.4), Vector3.new(0, 3.2, 2.05), WOOD)
	cp("CartEnd", Vector3.new(0.4, 1.7, 4.4), Vector3.new(-3.6, 3.2, 0), WOOD)
	for _, wx in ipairs({ -2.7, 2.7 }) do
		for _, wz in ipairs({ -2.35, 2.35 }) do
			cp("CartWheel", Vector3.new(0.5, 2.7, 2.7), Vector3.new(wx, 1.35, wz),
				Color3.fromRGB(92, 64, 40), Enum.Material.Wood, Enum.PartType.Cylinder, CFrame.Angles(0, math.rad(90), 0))
			cp("CartHub", Vector3.new(0.7, 0.9, 0.9), Vector3.new(wx, 1.35, wz),
				Color3.fromRGB(70, 72, 80), Enum.Material.Metal, Enum.PartType.Cylinder, CFrame.Angles(0, math.rad(90), 0))
		end
	end
	local handleA = (g * CFrame.new(3.7, 2.4, -1.5)).Position
	local handleB = (g * CFrame.new(7.6, 0.7, -1.9)).Position
	beam(world, "CartHandle", handleA, handleB, 0.34, WOOD_DARK, Enum.Material.Wood, true)
	local handleC = (g * CFrame.new(3.7, 2.4, 1.5)).Position
	local handleD = (g * CFrame.new(7.6, 0.7, 1.9)).Position
	beam(world, "CartHandle", handleC, handleD, 0.34, WOOD_DARK, Enum.Material.Wood, true)
	for i = 1, 4 do
		cp("CartLog", Vector3.new(6.6, 1.55, 1.55), Vector3.new(0, 3.35 + (i > 2 and 1.35 or 0), -1.15 + (i % 2) * 2.3),
			Color3.fromRGB(122, 82, 50), Enum.Material.Wood, Enum.PartType.Cylinder) -- axis X along cart
	end
end

-- Round 5 log truck (Jan 1: parked decoration only), on the main road
-- east of the yard (visible from spawn). Local front = +Z, home yaw
-- faces east. Anchored parts; no prompts, never driveable.
do
	local model = Instance.new("Model")
	model.Name = "LogTruck"
	model.Parent = world
	VEH.model = model
	local origin = CFrame.new(VEH.pos) * CFrame.Angles(0, VEH.yaw, 0)
	local CAB = Color3.fromRGB(178, 74, 44) -- sawmill rust-red
	local CAB_D = Color3.fromRGB(140, 54, 34)
	local STEEL = Color3.fromRGB(96, 102, 112)
	local DARK = Color3.fromRGB(38, 40, 46)
	local GLASS = Color3.fromRGB(150, 205, 225)
	local function tp(name, size, off, color, mat, shape, kind, center, transp, rot)
		local cf = origin * CFrame.new(off) * (rot or CFrame.new())
		local q = part(model, name, size, cf.Position, color, mat or Enum.Material.SmoothPlastic,
			shape, false, transp or 0)
		q.CFrame = cf
		q.CanQuery = false
		if mat == Enum.Material.Glass then q.Reflectance = 0.55 end -- solid glossy glass (Bobby)
		table.insert(VEH.parts, { p = q, localCF = CFrame.new(off) * (rot or CFrame.new()),
			kind = kind, center = center })
		return q
	end
	-- chassis + flatbed
	tp("TruckChassis", Vector3.new(5.6, 0.9, 15.6), Vector3.new(0, 1.85, -0.4), DARK, Enum.Material.Metal)
	tp("TruckBed", Vector3.new(6.4, 0.55, 9.6), Vector3.new(0, 2.55, -3.6), WOOD_LIGHT, Enum.Material.WoodPlanks)
	for i = 0, 5 do
		tp("TruckBedPlank", Vector3.new(0.95, 0.16, 9.6), Vector3.new(-2.65 + i * 1.06, 2.9, -3.6),
			i % 2 == 0 and WOOD_LIGHT or WOOD, Enum.Material.WoodPlanks)
	end
	-- stake sides + rear gate
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 4 do
			tp("TruckStake", Vector3.new(0.34, 3.1, 0.34), Vector3.new(sx * 3.05, 4.3, -7.9 + i * 2.15), WOOD_DARK, Enum.Material.Wood)
		end
		tp("TruckStakeRail", Vector3.new(0.3, 0.42, 9.4), Vector3.new(sx * 3.05, 5.75, -3.6), WOOD_DARK, Enum.Material.Wood)
		tp("TruckStakeRail", Vector3.new(0.3, 0.36, 9.4), Vector3.new(sx * 3.05, 4.35, -3.6), WOOD, Enum.Material.Wood)
		-- side sign board
		local board = tp("TruckSign", Vector3.new(0.24, 1.7, 6.4), Vector3.new(sx * 3.28, 3.6, -3.6),
			Color3.fromRGB(150, 62, 46), Enum.Material.WoodPlanks)
		sign(board, "TROY'S SAWMILL\nHauling logs daily", sx < 0 and Enum.NormalId.Left or Enum.NormalId.Right)
	end
	tp("TruckRearGate", Vector3.new(6.2, 0.42, 0.3), Vector3.new(0, 5.75, -8.35), WOOD_DARK, Enum.Material.Wood)
	tp("TruckRearGate", Vector3.new(6.2, 0.36, 0.3), Vector3.new(0, 4.35, -8.35), WOOD, Enum.Material.Wood)
	-- log load: two rows + top log, end rings, bark strips, straps
	local logRows = { { -1.7, 3.95 }, { 0, 3.95 }, { 1.7, 3.95 }, { -0.85, 5.35 }, { 0.85, 5.35 } }
	for li, lr in ipairs(logRows) do
		tp("TruckLog", Vector3.new(1.62, 1.62, 8.9), Vector3.new(lr[1], lr[2], -3.7),
			Color3.fromRGB(122, 82, 50), Enum.Material.Wood, Enum.PartType.Cylinder, nil, nil, nil,
			CFrame.Angles(0, math.rad(90), 0))
		for _, ez in ipairs({ -8.18, 0.78 }) do
			tp("TruckLogEnd", Vector3.new(1.45, 1.45, 0.16), Vector3.new(lr[1], lr[2], ez),
				Color3.fromRGB(222, 192, 148), Enum.Material.Wood, Enum.PartType.Cylinder, nil, nil, nil,
				CFrame.Angles(0, math.rad(90), 0))
			tp("TruckLogRing", Vector3.new(0.9, 0.9, 0.2), Vector3.new(lr[1], lr[2], ez),
				Color3.fromRGB(196, 158, 110), Enum.Material.Wood, Enum.PartType.Cylinder, nil, nil, nil,
				CFrame.Angles(0, math.rad(90), 0))
		end
		tp("TruckLogBark", Vector3.new(0.5, 0.24, 8.9), Vector3.new(lr[1], lr[2] + 0.78, -3.7),
			Color3.fromRGB(96, 64, 40), Enum.Material.Wood)
	end
	for _, sz in ipairs({ -6.8, -0.6 }) do
		tp("TruckStrap", Vector3.new(6.7, 0.22, 0.5), Vector3.new(0, 6.28, sz), DARK, Enum.Material.Fabric)
		for _, sx in ipairs({ -1, 1 }) do
			tp("TruckStrapSide", Vector3.new(0.22, 3.6, 0.5), Vector3.new(sx * 3.3, 4.5, sz), DARK, Enum.Material.Fabric)
		end
	end
	-- cab
	tp("TruckCabLower", Vector3.new(6.2, 2.5, 4.6), Vector3.new(0, 3.55, 4.3), CAB, Enum.Material.Metal)
	tp("TruckCabUpper", Vector3.new(5.9, 2.5, 4.0), Vector3.new(0, 6.0, 4.0), CAB, Enum.Material.Metal)
	tp("TruckRoof", Vector3.new(6.3, 0.5, 4.4), Vector3.new(0, 7.45, 4.0), CAB_D, Enum.Material.Metal)
	tp("TruckHood", Vector3.new(5.7, 1.7, 2.6), Vector3.new(0, 4.15, 7.6), CAB, Enum.Material.Metal)
	tp("TruckHoodTop", Vector3.new(4.6, 0.4, 2.3), Vector3.new(0, 5.15, 7.6), CAB_D, Enum.Material.Metal)
	tp("TruckGrille", Vector3.new(4.4, 1.9, 0.35), Vector3.new(0, 3.7, 8.95), STEEL, Enum.Material.Metal)
	for i = 0, 4 do
		tp("TruckGrilleBar", Vector3.new(0.34, 1.7, 0.2), Vector3.new(-1.6 + i * 0.8, 3.7, 9.16), DARK, Enum.Material.Metal)
	end
	tp("TruckBumperF", Vector3.new(6.5, 0.85, 0.6), Vector3.new(0, 2.2, 9.1), STEEL, Enum.Material.Metal)
	tp("TruckBumperR", Vector3.new(6.5, 0.85, 0.6), Vector3.new(0, 2.2, -8.6), STEEL, Enum.Material.Metal)
	for _, sx in ipairs({ -1, 1 }) do
		tp("TruckHeadlight", Vector3.new(1.05, 1.05, 0.4), Vector3.new(sx * 2.45, 4.35, 8.95),
			Color3.fromRGB(255, 240, 180), Enum.Material.Neon, Enum.PartType.Cylinder, nil, nil, nil,
			CFrame.Angles(0, math.rad(90), 0))
		tp("TruckTailLight", Vector3.new(0.8, 0.8, 0.35), Vector3.new(sx * 2.6, 3.1, -8.55),
			Color3.fromRGB(230, 60, 50), Enum.Material.Neon)
		tp("TruckFender", Vector3.new(1.15, 0.55, 4.1), Vector3.new(sx * 3.0, 3.6, 6.1), CAB_D, Enum.Material.Metal)
		tp("TruckFenderR", Vector3.new(1.15, 0.55, 4.3), Vector3.new(sx * 3.0, 3.6, -5.4), CAB_D, Enum.Material.Metal)
		tp("TruckMirrorArm", Vector3.new(1.15, 0.18, 0.18), Vector3.new(sx * 3.45, 6.7, 5.9), DARK, Enum.Material.Metal)
		tp("TruckMirror", Vector3.new(0.22, 1.25, 0.85), Vector3.new(sx * 4.0, 6.45, 5.9),
			Color3.fromRGB(200, 225, 240), Enum.Material.Metal)
		tp("TruckDoorLine", Vector3.new(0.14, 4.3, 0.18), Vector3.new(sx * 3.12, 5.1, 5.95), CAB_D, Enum.Material.Metal)
		tp("TruckDoorHandle", Vector3.new(0.2, 0.24, 0.95), Vector3.new(sx * 3.18, 5.35, 3.1), STEEL, Enum.Material.Metal)
		tp("TruckStep", Vector3.new(1.0, 0.32, 2.6), Vector3.new(sx * 3.45, 1.55, 4.2), STEEL, Enum.Material.Metal)
		tp("TruckStep", Vector3.new(1.0, 0.32, 2.6), Vector3.new(sx * 3.3, 2.35, 4.2), STEEL, Enum.Material.Metal)
		tp("TruckMudflap", Vector3.new(1.25, 1.7, 0.22), Vector3.new(sx * 2.95, 1.15, -7.35), DARK, Enum.Material.Fabric)
	end
	-- glass + interior (driver seat local -X = north side at home yaw)
	tp("TruckWindshield", Vector3.new(5.3, 2.15, 0.28), Vector3.new(0, 6.15, 6.05), GLASS, Enum.Material.Glass, nil, nil, nil, 0.16,
		CFrame.Angles(math.rad(-10), 0, 0))
	tp("TruckRearGlass", Vector3.new(4.6, 1.7, 0.25), Vector3.new(0, 6.25, 1.95), GLASS, Enum.Material.Glass, nil, nil, nil, 0.16)
	for _, sx in ipairs({ -1, 1 }) do
		tp("TruckSideGlass", Vector3.new(0.25, 1.9, 3.3), Vector3.new(sx * 2.97, 6.2, 4.1), GLASS, Enum.Material.Glass, nil, nil, nil, 0.16)
		tp("TruckSeat", Vector3.new(2.1, 0.7, 2.1), Vector3.new(sx * 1.45, 4.35, 3.2),
			Color3.fromRGB(84, 96, 70), Enum.Material.Fabric)
		tp("TruckSeatBack", Vector3.new(2.1, 2.5, 0.6), Vector3.new(sx * 1.45, 5.7, 2.25),
			Color3.fromRGB(84, 96, 70), Enum.Material.Fabric)
	end
	tp("TruckDash", Vector3.new(5.4, 0.9, 1.1), Vector3.new(0, 5.15, 5.45), DARK, Enum.Material.SmoothPlastic)
	for i = 0, 2 do
		tp("TruckGauge", Vector3.new(0.62, 0.62, 0.2), Vector3.new(-2.0 + i * 0.95, 5.35, 4.85),
			Color3.fromRGB(240, 246, 250), Enum.Material.Neon, Enum.PartType.Cylinder, nil, nil, nil,
			CFrame.Angles(0, math.rad(90), 0))
	end
	-- steering wheel (spins with steer)
	local wheelC = Vector3.new(-1.45, 5.55, 4.75)
	tp("TruckWheelRim", Vector3.new(0.22, 1.85, 1.85), wheelC, DARK, Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder, "swheel", wheelC, nil, CFrame.Angles(0, math.rad(90), 0))
	tp("TruckWheelSpoke", Vector3.new(0.18, 1.7, 0.3), wheelC, STEEL, Enum.Material.Metal, nil, "swheel", wheelC)
	tp("TruckWheelSpoke", Vector3.new(0.18, 0.3, 1.7), wheelC, STEEL, Enum.Material.Metal, nil, "swheel", wheelC)
	tp("TruckWheelHub", Vector3.new(0.4, 0.55, 0.55), wheelC, CAB_D, Enum.Material.Metal,
		Enum.PartType.Cylinder, "swheel", wheelC, nil, CFrame.Angles(0, math.rad(90), 0))
	tp("TruckColumn", Vector3.new(0.32, 0.32, 1.3), Vector3.new(-1.45, 5.25, 5.25), DARK, Enum.Material.Metal)
	-- exhaust stack + beacon + fuel tank + plate
	tp("TruckStack", Vector3.new(0.62, 5.6, 0.62), Vector3.new(3.05, 6.4, 1.7), STEEL, Enum.Material.Metal,
		Enum.PartType.Cylinder, nil, nil, nil, CFrame.Angles(0, 0, math.rad(90)))
	tp("TruckStackCap", Vector3.new(0.85, 0.4, 0.85), Vector3.new(3.05, 9.3, 1.7), DARK, Enum.Material.Metal,
		Enum.PartType.Cylinder, nil, nil, nil, CFrame.Angles(0, 0, math.rad(90)))
	tp("TruckBeaconBase", Vector3.new(0.95, 0.35, 0.95), Vector3.new(0, 7.85, 4.0), DARK, Enum.Material.Metal)
	tp("TruckBeacon", Vector3.new(0.8, 0.75, 0.8), Vector3.new(0, 8.35, 4.0),
		Color3.fromRGB(255, 170, 40), Enum.Material.Neon, Enum.PartType.Ball, "beacon")
	tp("TruckTank", Vector3.new(1.7, 1.7, 4.6), Vector3.new(-3.0, 2.0, 0.4), STEEL, Enum.Material.Metal,
		Enum.PartType.Cylinder, nil, nil, nil, CFrame.Angles(0, math.rad(90), 0))
	local plate = tp("TruckPlate", Vector3.new(2.2, 0.85, 0.18), Vector3.new(0, 2.25, -8.95),
		CREAM, Enum.Material.SmoothPlastic)
	sign(plate, "LOG-1", Enum.NormalId.Back)
	-- wheels (spin + front steer): cylinder axis X
	for _, w in ipairs({ { -2.95, 6.1, true }, { 2.95, 6.1, true },
		{ -2.95, -4.3, false }, { 2.95, -4.3, false },
		{ -2.95, -6.6, false }, { 2.95, -6.6, false } }) do
		local c = Vector3.new(w[1], 1.62, w[2])
		local kind = w[3] and "fwheel" or "rwheel"
		tp("TruckTire", Vector3.new(1.15, 3.25, 3.25), c, DARK, Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder, kind, c)
		tp("TruckHub", Vector3.new(1.3, 1.5, 1.5), c, STEEL, Enum.Material.Metal,
			Enum.PartType.Cylinder, kind, c)
		for i = 0, 4 do
			local a = i / 5 * math.pi * 2
			tp("TruckLug", Vector3.new(1.36, 0.34, 0.34),
				c + Vector3.new(0, math.sin(a) * 0.52, math.cos(a) * 0.52),
				DARK, Enum.Material.Metal, nil, kind, c)
		end
		tp("TruckTread", Vector3.new(1.22, 0.5, 1.1), c + Vector3.new(0, 1.55, 0),
			Color3.fromRGB(52, 54, 60), Enum.Material.SmoothPlastic, nil, kind, c)
	end
	-- Round 6 cab interior + livery wave: passenger cushion/headrest,
	-- dash radio/vents, sun visors, door cards, gear lever, livery
	-- band + roof marker strip (all ride VEH.parts, non-collidable).
	for _, sx in ipairs({ -1, 1 }) do
		tp("TruckSeatCushion", Vector3.new(2.0, 0.34, 2.0), Vector3.new(sx * 1.45, 4.85, 3.2),
			sx < 0 and Color3.fromRGB(96, 110, 80) or Color3.fromRGB(150, 90, 50), Enum.Material.Fabric)
		tp("TruckHeadrest", Vector3.new(1.25, 0.95, 0.42), Vector3.new(sx * 1.45, 7.05, 2.2),
			Color3.fromRGB(84, 96, 70), Enum.Material.Fabric)
		tp("TruckSunVisor", Vector3.new(2.2, 0.16, 1.05), Vector3.new(sx * 1.45, 7.05, 5.55),
			CREAM, Enum.Material.Fabric, nil, nil, nil, nil, CFrame.Angles(math.rad(-24), 0, 0))
		tp("TruckDoorCard", Vector3.new(0.16, 1.9, 3.4), Vector3.new(sx * 2.82, 4.9, 4.1),
			Color3.fromRGB(110, 78, 52), Enum.Material.Fabric)
		tp("TruckLiveryBand", Vector3.new(0.16, 0.4, 4.6), Vector3.new(sx * 3.14, 4.72, 4.3),
			Color3.fromRGB(240, 170, 60), Enum.Material.Metal)
	end
	tp("TruckRadio", Vector3.new(1.5, 0.85, 0.4), Vector3.new(0.55, 5.3, 4.82), DARK, Enum.Material.SmoothPlastic)
	tp("TruckRadioDial", Vector3.new(0.36, 0.36, 0.36), Vector3.new(0.2, 5.3, 4.58), STEEL, Enum.Material.Metal, Enum.PartType.Ball)
	tp("TruckRadioLight", Vector3.new(0.2, 0.2, 0.2), Vector3.new(0.95, 5.48, 4.58),
		Color3.fromRGB(120, 255, 170), Enum.Material.Neon, Enum.PartType.Ball)
	for i = 0, 2 do
		tp("TruckDashVent", Vector3.new(0.85, 0.2, 0.18), Vector3.new(-1.9 + i * 1.9, 5.72, 4.86), STEEL, Enum.Material.Metal)
	end
	tp("TruckGearLever", Vector3.new(0.2, 1.35, 0.2), Vector3.new(0, 4.55, 3.9), STEEL, Enum.Material.Metal,
		nil, nil, nil, nil, CFrame.Angles(math.rad(-18), 0, 0))
	tp("TruckGearKnob", Vector3.new(0.46, 0.46, 0.46), Vector3.new(0, 5.28, 3.68),
		Color3.fromRGB(140, 54, 34), Enum.Material.Wood, Enum.PartType.Ball)
	for i = 0, 4 do
		tp("TruckRoofMarker", Vector3.new(0.42, 0.3, 0.3), Vector3.new(-2.2 + i * 1.1, 7.82, 6.05),
			Color3.fromRGB(255, 170, 60), Enum.Material.Neon, Enum.PartType.Ball)
	end
	-- Jan 1: no cab-door Drive prompts -- parked decoration only.
	-- detail iter2 (render critique: slab windshield, flat cab sides)
	for _, sx in ipairs({ -1, 0, 1 }) do
		tp("TruckShieldPost", Vector3.new(0.34, 2.3, 0.34), Vector3.new(sx * 2.62, 6.15, 6.08), CAB_D, Enum.Material.Metal, nil, nil, nil, nil, CFrame.Angles(math.rad(-10), 0, 0))
	end
	for _, sx in ipairs({ -1, 1 }) do
		tp("TruckCabStripe", Vector3.new(0.16, 0.62, 4.6), Vector3.new(sx * 3.12, 4.15, 4.3), CREAM, Enum.Material.Metal)
		tp("TruckMudStrip", Vector3.new(0.16, 0.85, 4.6), Vector3.new(sx * 3.12, 2.75, 4.3), Color3.fromRGB(92, 70, 48), Enum.Material.SmoothPlastic)
		tp("TruckToolbox", Vector3.new(0.9, 1.5, 3.4), Vector3.new(sx * 3.15, 2.6, -1.2), STEEL, Enum.Material.Metal)
	end
	for i = 0, 4 do
		tp("TruckRoofMarker", Vector3.new(0.5, 0.34, 0.34), Vector3.new(-1.9 + i * 0.95, 7.82, 5.9), Color3.fromRGB(255, 170, 40), Enum.Material.Neon)
	end
	for i = 0, 3 do
		tp("TruckLadderRung", Vector3.new(1.7, 0.22, 0.22), Vector3.new(-2.2, 2.6 + i * 0.95, -8.72), STEEL, Enum.Material.Metal)
	end
	for _, sx in ipairs({ -1, 1 }) do
		tp("TruckLadderRail", Vector3.new(0.22, 3.6, 0.22), Vector3.new(-2.2 + sx * 0.85, 4.0, -8.72), STEEL, Enum.Material.Metal)
	end
	tp("TruckSpare", Vector3.new(2.9, 2.9, 1.0), Vector3.new(1.9, 2.9, -8.55), DARK, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, nil, nil, nil, CFrame.Angles(0, math.rad(90), 0))
	tp("TruckSpareHub", Vector3.new(1.3, 1.3, 1.15), Vector3.new(1.9, 2.9, -8.55), STEEL, Enum.Material.Metal, Enum.PartType.Cylinder, nil, nil, nil, CFrame.Angles(0, math.rad(90), 0))
	-- road dressing at the home spot: cones + sign (off the road surface)
	for _, cpos in ipairs({ { -93, 6.4 }, { -71, 6.4 }, { -93, -6.4 }, { -71, -6.4 } }) do
		local cone = part(world, "TruckCone", Vector3.new(1.15, 1.9, 1.15), Vector3.new(cpos[1], 1.15, cpos[2]),
			Color3.fromRGB(240, 120, 40), Enum.Material.SmoothPlastic, nil, false)
		cone.CanQuery = false
		local band = part(world, "TruckConeBand", Vector3.new(0.92, 0.42, 0.92), Vector3.new(cpos[1], 1.25, cpos[2]),
			CREAM, Enum.Material.SmoothPlastic, nil, false)
		band.CanQuery = false
		local base = part(world, "TruckConeBase", Vector3.new(1.6, 0.24, 1.6), Vector3.new(cpos[1], 0.32, cpos[2]),
			Color3.fromRGB(200, 96, 32), Enum.Material.SmoothPlastic, nil, false)
		base.CanQuery = false
	end
	-- log-truck sign removed: parked truck + cones read on their own
	for i, bx in ipairs({ -103.5, -101.8 }) do
		cyl(world, "FuelBarrel", 2.7, 1.85, Vector3.new(bx, 1.55, 12.5),
			i == 1 and Color3.fromRGB(150, 62, 46) or Color3.fromRGB(70, 110, 150), Enum.Material.Metal, true)
		cyl(world, "FuelBarrelBand", 0.35, 1.95, Vector3.new(bx, 2.2, 12.5), DARK, Enum.Material.Metal, false)
	end
	for i = 0, 2 do
		cyl(world, "TireStack", 0.95, 2.7, Vector3.new(-91.5, 0.75 + i * 0.98, 12.8), DARK, Enum.Material.SmoothPlastic, true)
	end
end
-- beehive hanging in Oak Grove + owl watching Pine Forest
local owlHead, owlBaseHead
do
	local hx, hz = 44, 24
	beam(world, "HiveBranch", Vector3.new(hx - 4.5, 10.5, hz), Vector3.new(hx + 3.5, 11.6, hz), 0.75,
		Color3.fromRGB(82, 54, 34), Enum.Material.Wood, true)
	beam(world, "HiveCord", Vector3.new(hx, 11.2, hz), Vector3.new(hx, 9.4, hz), 0.14,
		Color3.fromRGB(70, 58, 44), Enum.Material.SmoothPlastic)
	for i = 0, 3 do
		cyl(world, "Beehive", 1.05, 2.7 - math.abs(i - 1.5) * 0.55, Vector3.new(hx, 8.9 - i * 0.95, hz),
			i % 2 == 0 and Color3.fromRGB(240, 190, 80) or Color3.fromRGB(222, 168, 62), Enum.Material.SmoothPlastic)
	end
	ball(world, "HiveHole", Vector3.new(0.7, 0.7, 0.4), Vector3.new(hx, 6.6, hz - 1.05),
		Color3.fromRGB(70, 52, 30), Enum.Material.SmoothPlastic)
	local beeAnchor = part(world, "BeeAnchor", Vector3.new(0.4, 0.4, 0.4), Vector3.new(hx, 7.4, hz),
		Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, nil, false, 1)
	beeAnchor.CanQuery = false
	local beeAtt = Instance.new("Attachment")
	beeAtt.Parent = beeAnchor
	local bees = Instance.new("ParticleEmitter")
	bees.Color = ColorSequence.new(Color3.fromRGB(250, 205, 80))
	bees.Size = NumberSequence.new(0.3)
	bees.Lifetime = NumberRange.new(1.6, 2.8)
	bees.Rate = 4
	bees.Speed = NumberRange.new(2.2, 4.2)
	bees.SpreadAngle = Vector2.new(180, 180)
	bees.Parent = beeAtt

	local ox, oz = -60, -26
	beam(world, "OwlBranch", Vector3.new(ox - 5, 9.2, oz), Vector3.new(ox + 5, 10.1, oz), 0.8,
		Color3.fromRGB(96, 63, 39), Enum.Material.Wood, true)
	ball(world, "OwlBody", Vector3.new(1.65, 2.15, 1.45), Vector3.new(ox, 11.15, oz),
		Color3.fromRGB(140, 108, 78), Enum.Material.SmoothPlastic)
	ball(world, "OwlBelly", Vector3.new(1.25, 1.65, 0.7), Vector3.new(ox, 10.95, oz - 0.62),
		Color3.fromRGB(226, 208, 182), Enum.Material.SmoothPlastic)
	owlHead = ball(world, "OwlHead", Vector3.new(1.55, 1.3, 1.35), Vector3.new(ox, 12.85, oz),
		Color3.fromRGB(152, 120, 88), Enum.Material.SmoothPlastic)
	owlBaseHead = owlHead.CFrame
	for _, side in ipairs({ -1, 1 }) do
		ball(world, "OwlEyeWhite", Vector3.new(0.52, 0.52, 0.3), Vector3.new(ox + side * 0.38, 12.95, oz - 0.62),
			CREAM, Enum.Material.SmoothPlastic)
		ball(world, "OwlEye", Vector3.new(0.26, 0.26, 0.2), Vector3.new(ox + side * 0.38, 12.95, oz - 0.8),
			Color3.fromRGB(36, 32, 30), Enum.Material.SmoothPlastic)
		wedge(world, "OwlEar", Vector3.new(0.34, 0.85, 0.34), Vector3.new(ox + side * 0.58, 13.75, oz),
			Color3.fromRGB(120, 92, 64), Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, side * -16))
	end
	wedge(world, "OwlBeak", Vector3.new(0.42, 0.42, 0.55), Vector3.new(ox, 12.55, oz - 0.78),
		Color3.fromRGB(240, 170, 70), Enum.Material.SmoothPlastic, false, Vector3.new(0, 180, 0))
end


-- campfire rest spot by the mill (flickering flame + smoke + log seats)
local campFlames = {}
do
	local cx, cz = -96, 22
	cyl(world, "CampfirePit", 0.5, 4.6, Vector3.new(cx, 0.55, cz), Color3.fromRGB(96, 88, 82), Enum.Material.Slate, true)
	for i = 0, 7 do
		local ang = i / 8 * math.pi * 2
		ball(world, "CampfireStone", Vector3.new(1.15, 0.9, 1.15),
			Vector3.new(cx + math.cos(ang) * 2.35, 0.75, cz + math.sin(ang) * 2.35),
			Color3.fromRGB(128, 122, 116), Enum.Material.Slate, true)
	end
	for i = 0, 2 do
		local ang = i / 3 * math.pi * 2 + 0.5
		local log = cyl(world, "CampfireLog", 3.4, 0.85,
			Vector3.new(cx + math.cos(ang) * 0.7, 0.95, cz + math.sin(ang) * 0.7),
			Color3.fromRGB(74, 50, 32), Enum.Material.Wood, true)
		log.CFrame = CFrame.new(log.Position) * CFrame.Angles(math.rad(62), ang, 0)
	end
	for i, spec in ipairs({ { 1.7, 2.6, Color3.fromRGB(255, 120, 40) }, { 1.15, 1.9, Color3.fromRGB(255, 176, 60) },
		{ 0.65, 1.25, Color3.fromRGB(255, 226, 130) } }) do
		local flame = ball(world, "CampfireFlame", Vector3.new(spec[1], spec[2], spec[1]),
			Vector3.new(cx, 1.5 + spec[2] * 0.32, cz), spec[3], Enum.Material.Neon, false, 0.22)
		flame.CanQuery = false
		table.insert(campFlames, { part = flame, base = flame.CFrame, size = flame.Size, ph = i * 1.7 })
	end
	local fireLight = Instance.new("PointLight")
	fireLight.Color = Color3.fromRGB(255, 160, 80)
	fireLight.Brightness = 1.6
	fireLight.Range = 14 -- W4 range trim
	fireLight.Parent = campFlames[1].part
	local smokeAnchor = part(world, "CampSmokeAnchor", Vector3.new(0.4, 0.4, 0.4), Vector3.new(cx, 3.6, cz),
		Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, nil, false, 1)
	smokeAnchor.CanQuery = false
	local smokeAtt = Instance.new("Attachment")
	smokeAtt.Parent = smokeAnchor
	local smoke = Instance.new("ParticleEmitter")
	smoke.Color = ColorSequence.new(Color3.fromRGB(196, 196, 202))
	smoke.Transparency = NumberSequence.new(0.55)
	smoke.Size = NumberSequence.new(1.5)
	smoke.Lifetime = NumberRange.new(2.2, 3.6)
	smoke.Rate = 5
	smoke.Speed = NumberRange.new(2.4, 3.6)
	smoke.SpreadAngle = Vector2.new(14, 14)
	smoke.Parent = smokeAtt
	for i, ang in ipairs({ 0.6, 2.7, 4.8 }) do
		local seat = cyl(world, "CampSeatLog", 5.2, 1.5,
			Vector3.new(cx + math.cos(ang) * 5.6, 0.95, cz + math.sin(ang) * 5.6),
			Color3.fromRGB(122, 82, 50), Enum.Material.Wood, true)
		seat.CFrame = CFrame.lookAt(seat.Position, seat.Position + Vector3.new(-math.sin(ang), 0, math.cos(ang))) * CFrame.Angles(0, math.rad(90), 0)
	end
	-- canvas tent
	local tx, tz = -100, 46 -- spawn-fix: was -103,31 blocking spawn corridor view
	wedge(world, "TentSideL", Vector3.new(9, 5.4, 5.2), Vector3.new(tx, 2.7, tz - 2.45),
		Color3.fromRGB(96, 128, 84), Enum.Material.Fabric, true, Vector3.new(0, 0, 0))
	wedge(world, "TentSideR", Vector3.new(9, 5.4, 5.2), Vector3.new(tx, 2.7, tz + 2.45),
		Color3.fromRGB(86, 116, 76), Enum.Material.Fabric, true, Vector3.new(0, 180, 0))
	beam(world, "TentRidge", Vector3.new(tx - 4.8, 5.55, tz), Vector3.new(tx + 4.8, 5.55, tz), 0.4, WOOD_DARK, Enum.Material.Wood, true)
	part(world, "TentDoor", Vector3.new(0.35, 3.9, 3.1), Vector3.new(tx - 4.45, 1.95, tz),
		Color3.fromRGB(52, 68, 48), Enum.Material.Fabric, nil, true)
end

---------------------------------------------------------------- round 6 detail
-- Spawn/mill dressing (non-collidable, off lanes): festival + contract
-- board, bunting string over the spawn plaza edge, log-slice seats.
do
	-- duplicate festival board removed (Bobby: no duplicate boards; QUESTS tab owns contracts/crew)
	for i = 0, 12 do
		local bx = -128 + i * 2.1
		local sag = math.sin(i / 12 * math.pi) * 1.3
		ball(world, "PlazaBunting", Vector3.new(0.66, 0.9, 0.32), Vector3.new(bx, 9.4 - sag, 33),
			i % 3 == 0 and Color3.fromRGB(216, 118, 52) or (i % 3 == 1 and CREAM or Color3.fromRGB(140, 54, 34)),
			Enum.Material.Fabric, false)
	end
	for _, sx in ipairs({ -1, 1 }) do
		cyl(world, "BuntingPole", 9.6, 0.55, Vector3.new(-118 + sx * 13.5, 4.8, 33), WOOD_DARK, Enum.Material.Wood, false)
		ball(world, "BuntingFinial", Vector3.new(0.85, 0.85, 0.85), Vector3.new(-118 + sx * 13.5, 9.85, 33),
			Color3.fromRGB(240, 170, 60), Enum.Material.Wood, false)
		cyl(world, "LogSliceSeat", 1.15, 2.5, Vector3.new(-118 + sx * 7.5, 0.85, 30.5),
			Color3.fromRGB(222, 192, 148), Enum.Material.Wood, false)
		cyl(world, "LogSliceRing", 0.24, 1.55, Vector3.new(-118 + sx * 7.5, 1.5, 30.5),
			Color3.fromRGB(196, 158, 110), Enum.Material.Wood, false)
	end
end


---------------------------------------------------------------- round 7 detail
-- Two logged waves, map kept, all non-collidable + off lanes/doorways.
-- Wave 1: spawn plaza + mill office + Mo/Fred props. Wave 2: hero-tree
-- verb dressing + yard tags/saw guard stripes.
do
	-- W1 spawn: plaza runner stripes + notice board by Fred's lane edge
	for i = 0, 4 do
		part(world, "R7RunnerStripe", Vector3.new(2.4, 0.14, 0.55),
			Vector3.new(-112.5 + i * 0.0, 0.78, 18.5 + i * 2.9),
			i % 2 == 0 and Color3.fromRGB(196, 96, 52) or CREAM,
			Enum.Material.Fabric, nil, false)
	end
	for i = 0, 3 do
		ball(world, "R7PlazaPebble", Vector3.new(0.7, 0.42, 0.7),
			Vector3.new(-126 + i * 5.3, 0.82, 34.8),
			Color3.fromRGB(168, 162, 150), Enum.Material.Rock, false)
	end
	-- duplicate notice board removed (crew roster lives in QUESTS panel)
	-- W1 mill office (mx=-118, mz=-25): ledger stack, mug, calendar,
	-- coat hooks -- office lane/doorway untouched
	for i = 0, 2 do
		part(world, "R7LedgerStack", Vector3.new(1.8, 0.24, 1.3),
			Vector3.new(-129.3, 3.5 + i * 0.27, -30.3),
			({ Color3.fromRGB(120, 52, 44), Color3.fromRGB(70, 110, 90),
				Color3.fromRGB(90, 90, 140) })[i + 1],
			Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, i * 9 - 8, 0))
	end
	cyl(world, "R7OfficeMug", 0.8, 0.68, Vector3.new(-125.6, 3.75, -28.6),
		Color3.fromRGB(196, 96, 52), Enum.Material.SmoothPlastic, false)
	beam(world, "R7OfficeMugHandle", Vector3.new(-125.25, 3.95, -28.6),
		Vector3.new(-125.25, 3.55, -28.6), 0.1,
		Color3.fromRGB(196, 96, 52), Enum.Material.SmoothPlastic, false)
	part(world, "R7Calendar", Vector3.new(0.12, 2.6, 2.0),
		Vector3.new(-123.85, 6.6, -29.5), CREAM, Enum.Material.SmoothPlastic, nil, false)
	part(world, "R7CalendarHead", Vector3.new(0.14, 0.62, 2.0),
		Vector3.new(-123.85, 7.65, -29.5), Color3.fromRGB(172, 74, 48),
		Enum.Material.SmoothPlastic, nil, false)
	for i = 0, 2 do
		beam(world, "R7CoatHook", Vector3.new(-123.9, 6.2, -21.5 + i * 1.3),
			Vector3.new(-123.25, 6.55, -21.5 + i * 1.3), 0.13,
			Color3.fromRGB(92, 96, 106), Enum.Material.Metal, false)
	end
	ball(world, "R7CoatHat", Vector3.new(1.15, 0.55, 1.15),
		Vector3.new(-123.2, 6.75, -20.2), Color3.fromRGB(150, 104, 58),
		Enum.Material.Fabric, false)
	-- W1 Mo prop: wrench + oil can on the sawmill floor edge
	beam(world, "R7Wrench", Vector3.new(-110.5, 0.95, -29.5),
		Vector3.new(-109.4, 0.95, -28.7), 0.2,
		Color3.fromRGB(150, 156, 166), Enum.Material.Metal, false)
	cyl(world, "R7WrenchHead", 0.24, 0.62, Vector3.new(-109.3, 0.95, -28.6),
		Color3.fromRGB(150, 156, 166), Enum.Material.Metal, false)
	cyl(world, "R7OilCan", 1.25, 0.85, Vector3.new(-110.8, 1.35, -27.8),
		Color3.fromRGB(90, 130, 90), Enum.Material.Metal, false)
	beam(world, "R7OilSpout", Vector3.new(-110.8, 1.95, -27.8),
		Vector3.new(-110.35, 2.5, -27.8), 0.13,
		Color3.fromRGB(92, 96, 106), Enum.Material.Metal, false)
	-- W2 hero-tree verb dressing (near tutorial pine): measuring tape
	-- stripes, chip pile, split-log wedges on a chopping stump
	for i = 0, 4 do
		part(world, "R7TapeStripe", Vector3.new(0.5, 0.16, 1.15),
			Vector3.new(-88.5 + i * 1.35, 0.62, 12.2),
			i % 2 == 0 and Color3.fromRGB(232, 184, 96) or CREAM,
			Enum.Material.Fabric, nil, false)
	end
	for i = 0, 5 do
		ball(world, "R7ChipPile", Vector3.new(0.85, 0.5, 0.85),
			Vector3.new(-86.5 + (i % 3) * 0.95, 0.68, 19.8 + math.floor(i / 3) * 0.95),
			Color3.fromRGB(222, 192, 148), Enum.Material.Wood, false)
	end
	cyl(world, "R7ChopStump", 1.7, 2.6, Vector3.new(-90.5, 0.95, 20.5),
		Color3.fromRGB(172, 134, 90), Enum.Material.Wood, false)
	cyl(world, "R7ChopStumpTop", 0.26, 2.25, Vector3.new(-90.5, 1.92, 20.5),
		Color3.fromRGB(226, 196, 148), Enum.Material.Wood, false)
	for _, sx in ipairs({ -1, 1 }) do
		wedge(world, "R7SplitLog", Vector3.new(1.5, 0.95, 1.05),
			Vector3.new(-90.5 + sx * 0.55, 2.5, 20.5),
			Color3.fromRGB(206, 168, 116), Enum.Material.Wood, false,
			Vector3.new(0, sx * 22, sx * 16))
	end
	-- W2 yard: rack tags + saw-guard hazard stripes (muted amber)
	for i = 0, 3 do
		part(world, "R7RackTag", Vector3.new(1.05, 0.7, 0.1),
			Vector3.new(-100.5, 2.6, 6.5 + i * 3.1), CREAM,
			Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, 90, 0))
	end
	for i = 0, 4 do
		part(world, "R7GuardStripe", Vector3.new(0.62, 0.5, 0.14),
			Vector3.new(-113.5 + i * 1.05, 2.2, -13.4),
			i % 2 == 0 and Color3.fromRGB(226, 158, 70) or Color3.fromRGB(64, 62, 58),
			Enum.Material.SmoothPlastic, nil, false)
	end
end

---------------------------------------------------------------- player data
local store = nil
pcall(function() store = DataStoreService:GetDataStore(STORE_NAME) end)
local dataByPlayer = {}
local bonusArea = "pine"
local nextBonusAt = os.clock() + 300
local goldenTree = nil
local goldenUntil = 0
local nextGoldenAt = os.clock() + 150
local grove = { active = false, nextAt = os.clock() + GROVE_FIRST, endsAt = 0 }

local function defaults()
	return {
		coins = 40, level = 1, xp = 0, carry = 0, carryValue = 0, total = 0, -- crewB starter coins: Axe Power (40) / Log Capacity (35) buyable in first minute
		upgrades = { axe = 0, capacity = 0, speed = 0, value = 0, luck = 0, mill = 0 },
		unlocked = { pine = true },
		lifetime = 0, prestige = 0, prestigeBase = 0, helper = 0, questIdx = 1,
		achievements = {}, collection = {},
		counters = { felled = 0, golden = 0, oakFelled = 0, redwoodFelled = 0,
			soldCoins = 0, unlocks = 0, comboBest = 0, crits = 0, slices = 0 },
		soundVolume = 70, soundMuted = false, -- round 3 sound hooks
		-- W3 accessibility/settings parity (persisted, whitelist-sanitized)
		settings = { particles = true, popups = true, combo = true,
			reducedFlash = false, bigText = false, detail = "High",
			-- R8 accessibility (persisted, whitelist-sanitized)
			reducedMotion = false, colorblindIcons = true,
			textScale = "Normal", promptKey = "E" }, -- W4 LOD detail (persisted)
		hints = {}, -- W3 once-only contextual hints already shown
		lastChop = 0, combo = 0, comboAt = 0, workingUntil = 0, workPos = nil,
		helperNpc = nil, helperTimer = 0, helperPayouts = 0,
		saveOk = true, lastSaveAt = 0, lastActionAt = 0, lastWorkAt = -1000,
		noSave = false, lockBlocked = false,
		-- Round 5 retention (persisted; prestige keeps all of it)
		dailyStreak = 0, dailyLastDay = 0, playSeconds = 0,
		playMilestones = {}, redeemedCodes = {},
		playFloat = 0, playTickAt = nil, codeLastAt = -100, codeFails = 0,
		-- round 6 contracts + seasonal (persisted; prestige keeps both)
		trackedJob = "open", -- Crew D: TAKE A JOB pick (daily/weekly/open), persisted
		contracts = { day = 0, daily = 0, dailyDone = false,
			week = 0, weekly = 0, weeklyDone = false },
		seasonal = { id = "", points = 0, claimed = {} },
	}
end
local function sanitize(raw)
	local d = defaults()
	if type(raw) ~= "table" then return d end
	local function num(v, lo, hi)
		if type(v) ~= "number" or v ~= v then return lo end
		return math.clamp(math.floor(v), lo, hi)
	end
	d.coins = num(raw.coins, 0, 1000000000)
	d.level = math.max(1, num(raw.level, 1, 40))
	d.xp = math.min(num(raw.xp, 0, 1000000000), xpNeed(d.level) - 1)
	d.total = num(raw.total, 0, 1000000000)
	d.lifetime = num(raw.lifetime, 0, 1000000000)
	d.prestige = num(raw.prestige, 0, 50) -- W3 fuzz cap
	d.prestigeBase = num(raw.prestigeBase, 0, 1000000000)
	if type(raw.prestigeBase) ~= "number" and d.prestige > 0 then
		d.prestigeBase = d.lifetime -- migrate pre-round-4 saves
	end
	if d.prestigeBase > d.lifetime then d.prestigeBase = d.lifetime end
	d.helper = num(raw.helper, 0, HELPER_MAX)
	d.helperRole = (raw.helperRole == "oak" or raw.helperRole == "redwood") and raw.helperRole or "pine"
	d.trackedJob = (raw.trackedJob == "daily" or raw.trackedJob == "weekly") and raw.trackedJob or "open"
	d.questIdx = math.clamp(num(raw.questIdx, 1, #QUESTS + 1), 1, #QUESTS + 1)
	if type(raw.upgrades) == "table" then
		for id, u in pairs(UPGRADES) do d.upgrades[id] = num(raw.upgrades[id], 0, u.max) end
	end
	-- Crew D: carried logs persist (was silently lost on leave/rejoin)
	d.carry = num(raw.carry, 0, capOf(d))
	d.carryValue = d.carry > 0 and num(raw.carryValue, 0, 100000000) or 0
	if type(raw.unlocked) == "table" then
		for _, a in ipairs(AREAS) do
			if raw.unlocked[a.id] then d.unlocked[a.id] = true end
		end
	end
	d.unlocked.pine = true
	if d.unlocked.redwood then d.unlocked.oak = true end
	if type(raw.achievements) == "table" then
		for _, def in ipairs(ACHIEVEMENTS) do
			if raw.achievements[def.id] == true then d.achievements[def.id] = true end
		end
	end
	if type(raw.collection) == "table" then
		for _, area in ipairs(AREAS) do
			for _, variant in ipairs(area.variants) do
				local c = num(raw.collection[variant.name], 0, 1000000)
				if c > 0 then d.collection[variant.name] = c end
			end
		end
	end
	if type(raw.counters) == "table" then
		for k in pairs(d.counters) do d.counters[k] = num(raw.counters[k], 0, 1000000000) end
	end
	-- Round 5 retention: type-check + clamp every field independently;
	-- a corrupt retention field must not wipe or error the save.
	d.dailyStreak = num(raw.dailyStreak, 0, 100000)
	d.dailyLastDay = num(raw.dailyLastDay, 0, 1000000)
	d.playSeconds = num(raw.playSeconds, 0, 100000000)
	d.playFloat = d.playSeconds
	if type(raw.playMilestones) == "table" then
		for _, m in ipairs(MILESTONES) do
			if raw.playMilestones[tostring(m.at)] == true then
				d.playMilestones[tostring(m.at)] = true
			end
		end
	end
	if type(raw.redeemedCodes) == "table" then
		for code in pairs(CODES) do
			if raw.redeemedCodes[code] == true then d.redeemedCodes[code] = true end
		end
	end
	-- round 6: whitelist + clamp; junk fields default, never wipe
	if type(raw.contracts) == "table" then
		d.contracts.day = num(raw.contracts.day, 0, 200000)
		d.contracts.daily = num(raw.contracts.daily, 0, 100000)
		d.contracts.dailyDone = raw.contracts.dailyDone == true
		d.contracts.week = num(raw.contracts.week, 0, 100000)
		d.contracts.weekly = num(raw.contracts.weekly, 0, 1000000)
		d.contracts.weeklyDone = raw.contracts.weeklyDone == true
	end
	if type(raw.seasonal) == "table" then
		if type(raw.seasonal.id) == "string" and #raw.seasonal.id <= 40 then
			d.seasonal.id = raw.seasonal.id
		end
		d.seasonal.points = num(raw.seasonal.points, 0, 9999)
		if type(raw.seasonal.claimed) == "table" then
			for _, tier in ipairs(CONFIG.seasonalTiers) do
				local key = tostring(tier[1])
				if raw.seasonal.claimed[key] == true then
					d.seasonal.claimed[key] = true
				end
			end
		end
	end
	if d.counters.unlocks == 0 then
		d.counters.unlocks = (d.unlocked.oak and 1 or 0) + (d.unlocked.redwood and 1 or 0)
	end
	d.soundVolume = num(raw.soundVolume, 0, 100)
	if type(raw.soundVolume) ~= "number" or raw.soundVolume ~= raw.soundVolume then d.soundVolume = 70 end -- NaN too (W3 fuzz)
	d.soundMuted = raw.soundMuted == true
	if type(raw.settings) == "table" then
		for k in pairs(d.settings) do
			if type(raw.settings[k]) == "boolean" then d.settings[k] = raw.settings[k] end
		end
		local dv = raw.settings.detail -- W4: enum-whitelist, junk -> High
		d.settings.detail = (dv == "Balanced" or dv == "Low") and dv or "High"
		-- R8 enum-whitelists: junk -> safe defaults, never wipe the save
		local tv = raw.settings.textScale
		d.settings.textScale = (tv == "Large" or tv == "XLarge") and tv or "Normal"
		local pv = raw.settings.promptKey
		d.settings.promptKey = (pv == "F" or pv == "G") and pv or "E"
	end
	if type(raw.hints) == "table" then
		for _, k in ipairs({ "slice", "sold" }) do
			if raw.hints[k] == true then d.hints[k] = true end
		end
	end
	return d
end
local toast -- forward declaration (defined below save)
-- Session locking: claim the save with UpdateAsync so two servers never
-- write the same player. Transforms never yield.
local function claimSave(player, sessionId)
	local outcome, claimed = "error", nil
	local now = os.time()
	local ok, err = pcall(function()
		store:UpdateAsync("u_" .. player.UserId, function(old)
			if old == nil then
				claimed = { _v = 0, _ts = now, _lock = { id = sessionId, ts = now } }
				outcome = "claimed"
				return claimed
			end
			if type(old) ~= "table" then outcome = "corrupt" return nil end
			local lock = old._lock
			if type(lock) == "table" and type(lock.id) == "string" and lock.id ~= sessionId
				and type(lock.ts) == "number" and now - lock.ts <= 300 then
				outcome = "locked" -- fresh lock held by another server
				return nil
			end
			local copy = {}
			for k, v in pairs(old) do copy[k] = v end
			copy._v = type(old._v) == "number" and old._v or 0
			copy._ts = now
			copy._lock = { id = sessionId, ts = now }
			claimed = copy
			outcome = "claimed"
			return copy
		end)
	end)
	if not ok then warn("[LumberMill] Save claim failed for", player.Name, err) end
	return outcome, claimed
end
local function releaseClaim(player, d)
	if not store or not d or not d._sessionId or not d._lockClaimed then return end
	local sessionId = d._sessionId
	d._lockClaimed = false
	local now = os.time()
	local ok, err = pcall(function()
		store:UpdateAsync("u_" .. player.UserId, function(old)
			if type(old) ~= "table" then return nil end
			local lock = old._lock
			if type(lock) ~= "table" or lock.id ~= sessionId then return nil end
			local copy = {}
			for k, v in pairs(old) do copy[k] = v end
			copy._v = type(old._v) == "number" and old._v or 0
			copy._ts = now
			copy._lock = nil
			return copy
		end)
	end)
	if not ok then warn("[LumberMill] Lock release failed for", player.Name, err) end
end
local function save(player, force, releaseLock)
	local d = dataByPlayer[player]
	if not d or not store or not d.saveOk or d.noSave then return end
	if d.saving then
		if force then d.saveAgain = true end -- leave save queues, never drops
		if releaseLock then d.releaseAgain = true end
		return
	end
	if not force and os.clock() - (d.lastSaveAt or 0) < 20 then return end
	d.saving = true
	repeat
		d.saveAgain = false
		local release = releaseLock or d.releaseAgain
		releaseLock = false
		d.releaseAgain = false
		d.lastSaveAt = os.clock()
		local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end
		local snapshot = {
			coins = d.coins, level = d.level, xp = d.xp, total = d.total,
			carry = d.carry, carryValue = d.carryValue,
			upgrades = copy(d.upgrades), unlocked = copy(d.unlocked), lifetime = d.lifetime,
			prestige = d.prestige, prestigeBase = d.prestigeBase, helper = d.helper, helperRole = d.helperRole, questIdx = d.questIdx,
			achievements = copy(d.achievements), collection = copy(d.collection), counters = copy(d.counters),
			dailyStreak = d.dailyStreak, dailyLastDay = d.dailyLastDay,
			playSeconds = math.floor(d.playFloat or d.playSeconds or 0),
			playMilestones = copy(d.playMilestones or {}),
			redeemedCodes = copy(d.redeemedCodes or {}),
			soundVolume = d.soundVolume, soundMuted = d.soundMuted,
			settings = copy(d.settings), hints = copy(d.hints),
			contracts = copy(d.contracts), trackedJob = d.trackedJob,
			seasonal = { id = d.seasonal.id, points = d.seasonal.points,
				claimed = copy(d.seasonal.claimed) },
		}
		local sessionId = d._sessionId
		local now = os.time()
		local outcome = "error"
		local ok, err = pcall(function()
			store:UpdateAsync("u_" .. player.UserId, function(old)
				if old ~= nil and type(old) ~= "table" then
					outcome = "corrupt" -- never overwrite a corrupt payload
					return nil
				end
				local lock = old and old._lock
				if sessionId and type(lock) == "table" and type(lock.id) == "string"
					and lock.id ~= sessionId and type(lock.ts) == "number"
					and now - lock.ts <= 300 then
					outcome = "superseded" -- another server owns this save now
					return nil
				end
				snapshot._v = ((old and type(old._v) == "number") and old._v or 0) + 1
				snapshot._ts = now
				if sessionId then
					if release then snapshot._lock = nil else snapshot._lock = { id = sessionId, ts = now } end -- not `release and nil or ...` (and-or trap: never released)
				else -- Studio (locking skipped): preserve any existing lock
					snapshot._lock = old and old._lock or nil
				end
				outcome = "saved"
				return snapshot
			end)
		end)
		if not ok then
			warn("[LumberMill] Save failed for", player.Name, err)
		elseif outcome == "superseded" or outcome == "corrupt" then
			d.noSave = true -- stop saving this session
			warn("[LumberMill] Save aborted (" .. outcome .. ") for", player.Name)
			if not d.supersededToasted then
				d.supersededToasted = true
				toast(player, "Your save is active in another server - progress won't save this session. Rejoin in a few minutes.")
			end
		elseif release then
			d._lockClaimed = false
		end
	until not d.saveAgain or d.noSave
	d.saving = false
end
toast = function(player, text) State:FireClient(player, { kind = "toast", text = text }) end
local function banner(player, text, sub) State:FireClient(player, { kind = "banner", text = text, sub = sub }) end
local function fx(player, kind, amount, pos)
	State:FireClient(player, { kind = "fx", fx = kind, amount = amount,
		x = pos and pos.X or 0, y = pos and pos.Y or 0, z = pos and pos.Z or 0 })
end
-- Round 3 NPC reactions: nearest rig within 36 studs cheers/claps briefly.
local function npcReact(pos, kind, big)
	if not pos then return end
	-- W2 timing: nearest reacts after a beat; big moments pull a second
	-- rig in a half-second later (staggered, not robotic unison).
	local sorted = {}
	for _, rig in ipairs(anim.npcs) do
		local dist = (rig.pos - pos).Magnitude
		if dist < 36 then table.insert(sorted, { rig = rig, dist = dist }) end
	end
	table.sort(sorted, function(a, b) return a.dist < b.dist end)
	local now = os.clock()
	if sorted[1] then
		sorted[1].rig.reactAt = now + 0.22
		sorted[1].rig.reactUntil = now + 1.95
		sorted[1].rig.reactKind = kind
	end
	if big and sorted[2] then
		sorted[2].rig.reactAt = now + 0.55
		sorted[2].rig.reactUntil = now + 2.1
		sorted[2].rig.reactKind = kind
	end
end
local function speciesCount(d)
	local n = 0
	for _ in pairs(d.collection) do n = n + 1 end
	return n
end
local function counterOf(d, kind)
	if kind == "helper" then return d.helper
	elseif kind == "prestige" then return d.prestige
	elseif kind == "lifetime" then return d.lifetime
	elseif kind == "species" then return speciesCount(d)
	elseif kind == "level" then return d.level
	else return d.counters[kind] or 0 end
end
local function comboMultOf(d) return 1 + math.min(d.combo or 0, 50) * 0.02 end
local function hrpOf(player)
	local ch = player.Character
	if not ch then return nil end
	return ch:FindFirstChild("HumanoidRootPart")
end
local function nearestTreePos(player, d, areaId)
	-- marker on a real standing tree (nearest unlocked), not the area centre
	local root = hrpOf(player)
	local from = root and root.Position or Vector3.new(-118, 3, 24)
	local bestPos, bestDist = nil, math.huge
	for _, tree in ipairs(trees) do
		if tree.alive and not tree.falling and d.unlocked[tree.area.id]
			and (areaId == nil or tree.area.id == areaId) then
			local dx, dz = tree.pos.X - from.X, tree.pos.Z - from.Z
			local dist = dx * dx + dz * dz
			if dist < bestDist then bestDist, bestPos = dist, tree.pos + Vector3.new(0, 2, 0) end
		end
	end
	return bestPos, math.sqrt(bestDist)
end
local function objectiveOf(player, d)
	if d.carry >= capOf(d) then
		return "Full of logs! Drag the LOG slice at the Sawmill, then sell", SELL_POS
	end
	-- crewB first-buy: starter coins cover Axe/Capacity before tree 1
	if d.counters.felled == 0 and d.coins >= 35
		and d.upgrades.axe + d.upgrades.capacity + d.upgrades.speed + d.upgrades.value + d.upgrades.luck == 0 then
		local root = hrpOf(player) -- shop is a panel: no trail to sawmill
		return "Starter coins! Open SHOP (right) - Axe Power 40 or Log Capacity 35, then chop", root and root.Position or Vector3.new(-118, 3, 24)
	end
	-- first-5-minutes chain: fell -> slice+sell -> first upgrade
	if d.counters.felled == 0 then
		local pos = nearestTreePos(player, d, "pine")
		return "Stand by a pine - Left Mouse swing, gold centre = CRIT", pos or Vector3.new(-84, 2, 16)
	end
	if goldenTree and goldenTree.alive and d.unlocked[goldenTree.area.id] and d.carry < capOf(d) then
		return "GOLDEN TREE in " .. goldenTree.area.name .. " - fell it for 10x!", goldenTree.pos + Vector3.new(0, 2, 0)
	end
	if d.counters.soldCoins == 0 and d.carry < 9 and d.counters.felled > 0 then
		-- R7 first-5: 1-8 logs taught nothing before the slice lesson
		return "Fell " .. (9 - d.carry) .. " more logs, then slice + sell at the Sawmill",
			nearestTreePos(player, d, "pine") or Vector3.new(-84, 2, 16)
	end
	if d.counters.soldCoins == 0 and d.carry >= 9 then
		return "Head west: drag the LOG slice at the Sawmill (+" .. math.floor(millCapOf(d) * 100 + 0.5) .. "%), then sell", SELL_POS
	end
	local upgradeSum = d.upgrades.axe + d.upgrades.capacity + d.upgrades.speed + d.upgrades.value + d.upgrades.luck
	if d.counters.soldCoins > 0 and upgradeSum == 0 and d.coins >= 35 then
		local root = hrpOf(player)
		return "Open SHOP (right) - buy Axe Power or Log Capacity", root and root.Position or SELL_POS
	end
	if d.counters.soldCoins > 0 and upgradeSum == 0 then -- R7: sold, still short
		return "Sell a few more logs - first upgrade is 35 coins",
			nearestTreePos(player, d, "pine") or SELL_POS
	end
	if not d.unlocked.oak and d.coins >= AREA_BY_ID.oak.cost then
		return "Oak Grove affordable! Hold E at its gate (or SHOP)", Vector3.new(2.5, 2, 0)
	end
	if d.unlocked.oak and not d.unlocked.redwood and d.coins >= AREA_BY_ID.redwood.cost then
		return "Redwood Ridge affordable! Hold E at its gate (or SHOP)", Vector3.new(108.5, 2, 0)
	end
	if d.carry > 0 and d.carry >= capOf(d) * 0.75 then
		return "Nearly full - slice + sell at the Sawmill soon", SELL_POS
	end
	local best = d.unlocked.redwood and "redwood" or (d.unlocked.oak and "oak" or "pine")
	if bonusArea ~= best and d.unlocked[bonusArea] then
		local a = AREA_BY_ID[bonusArea]
		local pos = nearestTreePos(player, d, bonusArea)
		return "Bonus x2 in " .. a.name .. " - chop there!", pos or Vector3.new(a.cx, 2, 20)
	end
	local a = AREA_BY_ID[best]
	local pos = nearestTreePos(player, d, best)
	return "Chop in " .. a.name, pos or Vector3.new(a.cx, 2, 20)
end
-- Round 5 retention helpers (server-authoritative; codes never sent out)
local function todayIndex() return math.floor(os.time() / 86400) end
local function dailyInfo(d)
	local today = todayIndex()
	local canClaim = d.dailyLastDay ~= today
	local streak = d.dailyStreak
	if canClaim then
		streak = (d.dailyLastDay == today - 1) and (d.dailyStreak + 1) or 1
	end
	if streak < 1 then streak = 1 end
	return canClaim, streak, DAILY_REWARDS[((streak - 1) % 7) + 1]
end
local function nextMilestone(d)
	for _, m in ipairs(MILESTONES) do
		if not d.playMilestones[tostring(m.at)] then return m.at, m.reward end
	end
	return nil, nil
end
local function bannerAll(text, sub)
	for player in pairs(dataByPlayer) do banner(player, text, sub) end
end

local sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = dataByPlayer[player]
	if not d then return end
	local unlockedList = {}
	for id in pairs(d.unlocked) do table.insert(unlockedList, id) end
	local quest = QUESTS[d.questIdx]
	local objective, objectivePos = objectiveOf(player, d)
	-- Crew D: tracked TAKE A JOB contract rides the objective line
	-- (trail still aims at nearest unfinished tree/sell/gate).
	if d.trackedJob == "daily" and not d.contracts.dailyDone and d.counters.felled > 0 then
		objective = "DAILY JOB " .. d.contracts.daily .. "/" .. CONFIG.contractDailyGoal
			.. " trees (+45) - " .. objective
	elseif d.trackedJob == "weekly" and not d.contracts.weeklyDone and d.counters.felled > 0 then
		objective = "WEEKLY JOB " .. d.contracts.weekly .. "/" .. CONFIG.contractWeeklyGoal
			.. " trees (+270) - " .. objective
	end
	do local hrp = hrpOf(player)
		if hrp and objectivePos then
			local dd = math.sqrt((objectivePos.X - hrp.Position.X) ^ 2 + (objectivePos.Z - hrp.Position.Z) ^ 2)
			if dd > 14 then objective = objective .. string.format("  (%d studs - green arrows)", math.floor(dd)) end
		end
	end
	local achList = {}
	for id in pairs(d.achievements) do table.insert(achList, id) end
	local comboFrac = 0
	if d.combo > 0 then
		comboFrac = math.clamp(1 - (os.clock() - d.comboAt) / COMBO_WINDOW, 0, 1)
	end
	State:FireClient(player, { kind = "state", data = {
		coins = d.coins, carry = d.carry, cap = capOf(d), capacity = capOf(d),
		carryValue = d.carryValue, level = d.level, xp = d.xp, xpNeed = xpNeed(d.level),
		xpNext = xpNeed(d.level), upgrades = d.upgrades, unlocked = unlockedList,
		total = d.total, axe = axeOf(d),
		working = os.clock() < d.workingUntil,
		workPos = d.workPos and { x = d.workPos.X, y = d.workPos.Y, z = d.workPos.Z } or nil,
		combo = d.combo, comboMult = comboMultOf(d), comboFrac = comboFrac,
		toolTier = axeTierOf(d), toolName = AXE_TIERS[axeTierOf(d)].name,
		quest = quest and { text = quest.text, prog = math.min(counterOf(d, quest.kind), quest.goal),
			goal = quest.goal, reward = quest.reward, idx = d.questIdx } or nil,
		achievements = achList, achievementCount = #achList,
		helper = d.helper, helperCost = helperCost(d.helper), helperRole = d.helperRole or "pine",
		trackedJob = d.trackedJob or "open",
		prestige = d.prestige, prestigeLevel = d.prestige, prestigeMult = prestigeMultOf(d),
		prestigeNeed = PRESTIGE_COINS, prestigeProgress = math.max(0, d.lifetime - (d.prestigeBase or 0)),
		bonusArea = bonusArea, bonusMult = 2,
		eventActive = grove.active, eventName = "Golden Grove Hour",
		dailyCanClaim = select(1, dailyInfo(d)),
		dailyStreak = select(2, dailyInfo(d)),
		dailyReward = select(3, dailyInfo(d)),
		playSeconds = math.floor(d.playFloat or d.playSeconds or 0),
		nextMilestoneAt = nextMilestone(d),
		nextMilestoneReward = select(2, nextMilestone(d)),
		objective = objective,
		objectivePos = { x = objectivePos.X, y = objectivePos.Y, z = objectivePos.Z },
		nearTree = select(2, nearestTreePos(player, d, nil)) <= 13,
		swingStreak = d.swingStreak or 0,
		lifetime = d.lifetime, collection = d.collection, collectionTotal = speciesCount(d),
		soundVolume = d.soundVolume, soundMuted = d.soundMuted, settings = d.settings,
		vehicle = VEH.stateFor and VEH.stateFor(player) or nil, -- round 5 truck
		r6 = R6.stateFor and R6.stateFor(player) or nil, -- round 6 crew/contracts/season
		r8 = R8.stateFor and R8.stateFor(player) or nil, -- round 8 trophy summary
	} })
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		local c = ls:FindFirstChild("Coins")
		if c then c.Value = math.clamp(d.coins, 0, 2000000000) end
		local l = ls:FindFirstChild("Level")
		if l then l.Value = math.clamp(d.level, 0, 2000000000) end
	end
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
			warn("[state-safety] Logging sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				State:FireClient(player, { kind = "state", _minimal = true, data = { _minimal = true,
				coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				carry = 0, cap = 0, capacity = 0, carryValue = 0, total = 0,
				upgrades = {}, unlocked = {}, achievements = {}, achievementCount = 0,
				combo = 0, comboMult = 1, comboFrac = 0, working = false,
				toolTier = 0, toolName = "", quest = nil, objective = nil,
				prestige = 0, prestigeMult = 1, prestigeLevel = 0, prestigeNeed = 0,
				prestigeProgress = 0, helper = 0, helperCost = 0,
				settings = {}, soundVolume = 0.8, soundMuted = false,
				lifetime = 0, collection = {}, collectionTotal = 0, playSeconds = 0,
				dailyStreak = 0, dailyCanClaim = false, eventActive = false, eventName = "" } })
			end)
		end
	end
end)()
local function checkProgress(player)
	local d = dataByPlayer[player]
	if not d then return end
	while QUESTS[d.questIdx] and counterOf(d, QUESTS[d.questIdx].kind) >= QUESTS[d.questIdx].goal do
		local q = QUESTS[d.questIdx]
		d.questIdx = d.questIdx + 1
		d.coins = d.coins + q.reward
		d.lifetime = d.lifetime + q.reward
		banner(player, "QUEST COMPLETE!", q.text .. "  +" .. q.reward .. " coins")
		toast(player, "Quest complete: " .. q.text .. " (+" .. q.reward .. ")")
		local root = hrpOf(player)
		if root then fx(player, "complete", q.reward, root.Position + Vector3.new(0, 3, 0)) end
	end
	for _, def in ipairs(ACHIEVEMENTS) do
		if not d.achievements[def.id] and counterOf(d, def.kind) >= def.goal then
			d.achievements[def.id] = true
			State:FireClient(player, { kind = "achievement", text = def.name })
			banner(player, "ACHIEVEMENT!", def.name) -- banner+burst; no duplicate toast
		end
	end
end
local function applySpeed(player)
	local d = dataByPlayer[player]
	local char = player.Character
	if not d or not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then hum.WalkSpeed = speedOf(d) end
end
local function addXp(player, amount)
	local d = dataByPlayer[player]
	if not d then return end
	d.xp = d.xp + amount
	while d.xp >= xpNeed(d.level) do
		d.xp = d.xp - xpNeed(d.level)
		d.level = d.level + 1
		local bonus = 25 * d.level
		d.coins = d.coins + bonus
		d.lifetime = d.lifetime + bonus
		State:FireClient(player, { kind = "levelup", level = d.level })
		banner(player, "LEVEL " .. d.level .. "!", "Bonus +" .. bonus .. " coins")
		toast(player, "Level " .. d.level .. "! +" .. bonus .. " coins")
		local root = hrpOf(player)
		if root then fx(player, "levelup", bonus, root.Position + Vector3.new(0, 3, 0)) end
	end
end


---------------------------------------------------------------- round 6
-- Co-op alpha (shared-world crew, NOT job instances: this map is already
-- one shared forest/mill, so instancing would fight the kept layout),
-- daily/weekly contracts, seasonal framework. Crew state is runtime-only
-- (never persisted: no save corruption, leave = clean detach). Contracts
-- + seasonal points ARE persisted (whitelist-sanitized, prestige keeps).
do
	local function dataOf(player) return dataByPlayer[player] end
	local function coopOn()
		return CONFIG.coopEnabled
			or Workspace:GetAttribute("CoopEnabled") == true
	end
	local function seasonalOn()
		return CONFIG.seasonalEnabled
			or Workspace:GetAttribute("SeasonalEnabled") == true
	end
	R6.coopOn, R6.seasonalOn = coopOn, seasonalOn
	local function pay(player, amount, label)
		local d = dataOf(player)
		if not d or amount <= 0 then return 0 end
		amount = math.floor(amount)
		d.coins = d.coins + amount
		d.lifetime = d.lifetime + amount
		checkProgress(player)
		
		if label then toast(player, label .. " +" .. amount .. " coins") end
		sendState(player)
		return amount
	end
	R6.pay = pay
	local function partnerOf(player)
		if not coopOn() then return nil end
		local p = R6.crews[player]
		if p and dataOf(p) and R6.crews[p] == player then return p end
		return nil
	end
	R6.partnerOf = partnerOf
	-- Sell share: earner keeps 100% (solo pay untouched); partner gets a
	-- crew share on top. No double-pay: carry is zeroed before this runs,
	-- and a zero sale pays zero.
	function R6.sellShare(player, earned)
		local partner = partnerOf(player)
		if not partner or earned <= 0 then return end
		pay(partner, math.floor(earned * CONFIG.coopSellShareFrac),
			"Crew share from " .. player.Name .. "'s sale:")
	end
	-- Shared rare event: bonus pool split EQUAL (CONFIG.coopPaySplit),
	-- remainder to the earner so pool total is exact, never duplicated.
	function R6.sharedEvent(player, label, pool)
		local partner = partnerOf(player)
		if not partner or pool <= 0 then return end
		pool = math.floor(pool)
		local partnerShare = math.floor(pool / 2)
		pay(player, pool - partnerShare, "Crew bonus (" .. label .. "):")
		pay(partner, partnerShare, "Crew bonus (" .. label .. "):")
		banner(partner, "CREW " .. string.upper(label) .. "!",
			player.Name .. " landed it - bonus split equal")
	end
	local function rollover(d)
		local day = todayIndex()
		local week = math.floor(day / 7)
		local c = d.contracts
		if c.day ~= day then c.day, c.daily, c.dailyDone = day, 0, false end
		if c.week ~= week then c.week, c.weekly, c.weeklyDone = week, 0, false end
		if d.seasonal.id ~= CONFIG.seasonalId then
			d.seasonal = { id = CONFIG.seasonalId, points = 0, claimed = {} }
		end
	end
	local function progressOne(player, amount, seasonPoints)
		local d = dataOf(player)
		if not d then return end
		rollover(d)
		local c = d.contracts
		c.daily = math.min(CONFIG.contractDailyGoal, c.daily + amount)
		c.weekly = math.min(CONFIG.contractWeeklyGoal, c.weekly + amount)
		if c.daily >= CONFIG.contractDailyGoal and not c.dailyDone then
			c.dailyDone = true
			banner(player, "DAILY CONTRACT!", "Fell" .. " " .. CONFIG.contractDailyGoal
				.. " done")
			pay(player, CONFIG.contractDailyReward, "Daily contract:")
		end
		if c.weekly >= CONFIG.contractWeeklyGoal and not c.weeklyDone then
			c.weeklyDone = true
			banner(player, "WEEKLY CONTRACT!", "Fell" .. " " .. CONFIG.contractWeeklyGoal
				.. " done")
			pay(player, CONFIG.contractWeeklyReward, "Weekly contract:")
		end
		if seasonalOn() and seasonPoints and seasonPoints > 0 then
			d.seasonal.points = math.min(9999, d.seasonal.points + seasonPoints)
			for _, tier in ipairs(CONFIG.seasonalTiers) do
				local key = tostring(tier[1])
				if d.seasonal.points >= tier[1] and not d.seasonal.claimed[key] then
					d.seasonal.claimed[key] = true
					banner(player, string.upper(CONFIG.seasonalName) .. "!",
						tier[1] .. " points reached")
					pay(player, tier[2], CONFIG.seasonalName .. " tier:")
				end
			end
		end
	end
	-- Verb progress; a crewed partner shares contract/season progress
	-- (that is the co-op point; each claim still pays once per period).
	function R6.progress(player, amount, seasonPoints)
		progressOne(player, amount, seasonPoints)
		local partner = partnerOf(player)
		if partner then progressOne(partner, amount, seasonPoints); sendState(partner) end
	end
	function R6.stateFor(player)
		local d = dataOf(player)
		if not d then return nil end
		rollover(d)
		if R6.syncDecor then R6.syncDecor() end -- R7 attribute toggle poll (signal is primary)
		local now = os.clock()
		local partner = partnerOf(player)
		local invite = R6.invites[player]
		if invite and now > invite.expires then
			R6.invites[player] = nil
			if R6.outgoing[invite.from] == player then R6.outgoing[invite.from] = nil end
			invite = nil
		end
		local outgoing = R6.outgoing[player]
		if outgoing then
			local pending = R6.invites[outgoing]
			if not pending or pending.from ~= player or now > pending.expires then
				R6.outgoing[player] = nil; outgoing = nil
			end
		end
		-- R7 real roster for the invite picker. Flag OFF = empty roster:
		-- solo state carries no player list and no invite surface.
		local roster = {}
		if coopOn() then
			for _, other in ipairs(Players:GetPlayers()) do
				local od = dataOf(other)
				if other ~= player and od and #roster < 12 then
					local status = "available"
					if R6.crews[other] then status = "crewed"
					elseif outgoing == other then status = "invited"
					elseif R6.invites[other] then status = "busy"
					elseif od.level < CONFIG.coopPartnerMinLevel then status = "lowlevel" end
					table.insert(roster, { name = other.Name, level = od.level, status = status })
				end
			end
			table.sort(roster, function(a, b) return a.name < b.name end)
		end
		return {
			coopEnabled = coopOn(), partner = partner and partner.Name or nil,
			crewCap = CONFIG.coopCrewCap, roster = roster,
			inviteFrom = invite and invite.from.Name or nil,
			inviteExpiresIn = invite and math.max(0, math.ceil(invite.expires - now)) or nil,
			outgoingTo = outgoing and outgoing.Name or nil,
			outgoingExpiresIn = outgoing and R6.invites[outgoing]
				and math.max(0, math.ceil(R6.invites[outgoing].expires - now)) or nil,
			dailyProg = d.contracts.daily, dailyGoal = CONFIG.contractDailyGoal,
			dailyReward = CONFIG.contractDailyReward, dailyDone = d.contracts.dailyDone,
			weeklyProg = d.contracts.weekly, weeklyGoal = CONFIG.contractWeeklyGoal,
			weeklyReward = CONFIG.contractWeeklyReward, weeklyDone = d.contracts.weeklyDone,
			seasonalEnabled = seasonalOn(), seasonalName = CONFIG.seasonalName,
			seasonalPoints = d.seasonal.points,
			seasonalDecorEnabled = R6.decorOn and R6.decorOn() or false,
			seasonalDecorCount = R6.decorCount or 0,
			-- R8 second season / weather / day-night (flags in CONFIG)
			seasonalDecor2Enabled = R8.decor2On and R8.decor2On() or false,
			seasonalDecor2Count = R8.decor2Count or 0,
			seasonalDecor2Name = CONFIG.seasonalDecor2Name,
			weatherEnabled = R8.weatherOn and R8.weatherOn() or false,
			weatherCount = R8.weatherCount or 0,
			dayNightEnabled = R8.dayNightOn and R8.dayNightOn() or false,
			dayPhase = R8.dayPhase or "golden",
		}
	end
	local function clearCrew(player, notify)
		local partner = R6.crews[player]
		R6.crews[player] = nil
		-- R7: also drop any pending invite touching this player, either way
		local incoming = R6.invites[player]
		R6.invites[player] = nil
		if incoming and R6.outgoing[incoming.from] == player then
			R6.outgoing[incoming.from] = nil
			if notify and dataOf(incoming.from) then sendState(incoming.from) end
		end
		local outgoing = R6.outgoing[player]
		R6.outgoing[player] = nil
		if outgoing and R6.invites[outgoing] and R6.invites[outgoing].from == player then
			R6.invites[outgoing] = nil
			if notify and dataOf(outgoing) then sendState(outgoing) end
		end
		R6.lastInvite[player] = nil
		if partner then
			if R6.crews[partner] == player then R6.crews[partner] = nil end
			if notify and dataOf(partner) then
				toast(partner, player.Name .. " left your crew.")
				sendState(partner)
			end
		end
	end
	R6.onLeave = function(player) clearCrew(player, true) end
	-- R7 crew actions: real named invites only (no placeholder picker).
	-- Server-validated: self / full / busy / low-level / spam / expiry /
	-- decline-cooldown all rejected here; the client UI is only a view.
	function R6.action(player, action, arg)
		if action ~= "coopInvite" and action ~= "coopAccept"
			and action ~= "coopDecline" and action ~= "coopLeave" then
			return false
		end
		if not coopOn() then
			toast(player, "Co-op alpha is OFF (Workspace CoopEnabled to try it). Solo play unchanged.")
			return true
		end
		local d = dataOf(player)
		if not d then return true end
		local now = os.clock()
		if action == "coopLeave" then
			if R6.crews[player] then
				clearCrew(player, true)
				toast(player, "You left the crew.")
			else toast(player, "You are not in a crew.") end
			sendState(player)
			return true
		end
		if action == "coopDecline" then
			local invite = R6.invites[player]
			if not invite or now > invite.expires then
				R6.invites[player] = nil
				toast(player, "No crew invite waiting (it may have expired).")
				sendState(player)
				return true
			end
			local from = invite.from
			R6.invites[player] = nil
			if R6.outgoing[from] == player then R6.outgoing[from] = nil end
			R6.declineUntil[player] = { from = from, untilAt = now + CONFIG.coopDeclineCooldown }
			toast(player, "Crew invite declined.")
			if dataOf(from) then
				toast(from, player.Name .. " declined your crew invite.")
				sendState(from)
			end
			sendState(player)
			return true
		end
		if action == "coopAccept" then
			local invite = R6.invites[player]
			R6.invites[player] = nil
			if not invite or now > invite.expires then
				if invite and R6.outgoing[invite.from] == player then R6.outgoing[invite.from] = nil end
				toast(player, "No crew invite waiting (it may have expired).")
				sendState(player)
				return true
			end
			local from = invite.from
			if R6.outgoing[from] == player then R6.outgoing[from] = nil end
			if not dataOf(from) or R6.crews[from] or R6.crews[player]
				or dataOf(from).level < CONFIG.coopPartnerMinLevel
				or d.level < CONFIG.coopPartnerMinLevel then
				toast(player, "That crew spot is gone.")
				sendState(player)
				return true
			end
			R6.crews[player] = from
			R6.crews[from] = player
			toast(player, "Crewed up with " .. from.Name .. "! Shared rare bonuses, equal split.")
			toast(from, player.Name .. " joined your crew! Shared rare bonuses, equal split.")
			sendState(player); sendState(from)
			return true
		end
		-- coopInvite: arg MUST be the exact name picked in the roster UI
		if type(arg) ~= "string" or arg == "" or #arg > 32 then
			toast(player, "Pick a player from the crew roster (QUESTS panel).")
			return true
		end
		if arg == player.Name then
			toast(player, "You cannot invite yourself.")
			return true
		end
		if R6.crews[player] then
			toast(player, "Your crew is full (cap " .. CONFIG.coopCrewCap .. ") - leave first.")
			return true
		end
		if d.level < CONFIG.coopPartnerMinLevel then
			toast(player, "Crew needs level " .. CONFIG.coopPartnerMinLevel .. "+.")
			return true
		end
		local outgoing = R6.outgoing[player]
		if outgoing then
			local pending = R6.invites[outgoing]
			if pending and pending.from == player and now <= pending.expires then
				toast(player, "Invite to " .. outgoing.Name .. " still pending ("
					.. math.ceil(pending.expires - now) .. "s).")
				return true
			end
			R6.outgoing[player] = nil
		end
		if now - (R6.lastInvite[player] or -100) < CONFIG.coopInviteCooldown then
			toast(player, "Slow down between crew invites.")
			return true
		end
		local target = nil
		for _, other in ipairs(Players:GetPlayers()) do
			if other.Name == arg then target = other break end
		end
		if not target or not dataOf(target) then
			toast(player, "No player named " .. string.sub(arg, 1, 24) .. " online.")
			return true
		end
		if R6.crews[target] then
			toast(player, target.Name .. " is already crewed (full).")
			return true
		end
		local existing = R6.invites[target]
		if existing and now <= existing.expires then
			toast(player, target.Name .. " already has a pending invite.")
			return true
		end
		if dataOf(target).level < CONFIG.coopPartnerMinLevel then
			toast(player, target.Name .. " needs level " .. CONFIG.coopPartnerMinLevel .. "+ to crew.")
			return true
		end
		local declined = R6.declineUntil[target]
		if declined and declined.from == player and now < declined.untilAt then
			toast(player, target.Name .. " declined recently - give it "
				.. math.ceil(declined.untilAt - now) .. "s.")
			return true
		end
		R6.lastInvite[player] = now
		R6.invites[target] = { from = player, expires = now + CONFIG.coopInviteExpiry }
		R6.outgoing[player] = target
		toast(player, "Crew invite sent to " .. target.Name
			.. " (" .. CONFIG.coopInviteExpiry .. "s).")
		toast(target, player.Name .. " invited you to crew up!")
		sendState(player); sendState(target)
		return true
	end

	-- R7 first-season decor (flag OFF default): Workspace attribute
	-- SeasonalDecorEnabled=true builds ONE folder; false destroys it.
	-- Hard cap CONFIG.seasonalDecorCap parts, all non-collidable, no new
	-- PointLights, CastShadow off (perf). Signal + state poll both sync.
	local decorFolder = nil
	local function decorOn()
		return CONFIG.seasonalDecorEnabled
			or Workspace:GetAttribute("SeasonalDecorEnabled") == true
	end
	R6.decorOn = decorOn
	local function clearDecor()
		if decorFolder then decorFolder:Destroy(); decorFolder = nil end
		R6.decorFolder = nil
		R6.decorCount = 0
	end
	R6.clearDecor = clearDecor

	local function buildDecor()
		clearDecor()
		local folder = Instance.new("Folder")
		folder.Name = "SeasonalDecor"
		folder.Parent = world
		decorFolder = folder
		R6.decorFolder = folder
		local n = 0
		local function room()
			n = n + 1
			return n <= CONFIG.seasonalDecorCap
		end
		local function P(name, size, pos, color, mat, rot)
			if not room() then return nil end
			local p = part(folder, name, size, pos, color, mat, nil, false, 0, rot)
			p.CastShadow = false
			return p
		end
		local function B(name, size, pos, color, mat)
			if not room() then return nil end
			local p = ball(folder, name, size, pos, color, mat, false)
			p.CastShadow = false
			return p
		end
		local function C(name, len, diam, pos, color, mat, rot)
			if not room() then return nil end
			local p = cyl(folder, name, len, diam, pos, color, mat, false, rot)
			p.CastShadow = false
			return p
		end
		local function W(name, size, pos, color, mat, rot)
			if not room() then return nil end
			local p = wedge(folder, name, size, pos, color, mat, false, rot)
			p.CastShadow = false
			return p
		end
		local function BM(name, a, b, thick, color, mat)
			if not room() then return nil end
			local p = beam(folder, name, a, b, thick, color, mat, false)
			p.CastShadow = false
			return p
		end
		-- Autumn Festival palette (recorded; chosen over winter to match
		-- the autumn/redwood seasonal framework): rust / amber / cream /
		-- pine, muted against the teal pines + barn-red mill.
		local RUST = Color3.fromRGB(196, 96, 52)
		local AMBER = Color3.fromRGB(226, 158, 70)
		local PINE = Color3.fromRGB(74, 128, 82)
		local LEAFRED = Color3.fromRGB(172, 74, 48)
		local palette = { RUST, CREAM, AMBER, LEAFRED }
		local board = P("SeasonSignBoard", Vector3.new(9.5, 3.1, 0.45),
			Vector3.new(-118, 5.4, 38.5), Color3.fromRGB(96, 66, 40),
			Enum.Material.WoodPlanks, Vector3.new(0, 180, 0))
		if board then billboard(board, "AUTUMN FESTIVAL\nContracts + crew: QUESTS", 0.4, 300) end
		for _, sx in ipairs({ -1, 1 }) do
			C("SeasonSignPost", 4.6, 0.55, Vector3.new(-118 + sx * 3.4, 2.3, 38.8),
				WOOD_DARK, Enum.Material.Wood)
		end
		-- four festival poles around the spawn plaza
		for _, pp in ipairs({ { -131, 14 }, { -105, 14 }, { -131, 34 }, { -105, 34 } }) do
			C("SeasonPole", 9.6, 0.55, Vector3.new(pp[1], 4.8, pp[2]), WOOD_DARK, Enum.Material.Wood)
			C("SeasonPoleBase", 0.8, 1.35, Vector3.new(pp[1], 0.4, pp[2]),
				Color3.fromRGB(120, 84, 52), Enum.Material.Wood)
			C("SeasonPoleWrap", 0.4, 0.8, Vector3.new(pp[1], 8.0, pp[2]),
				Color3.fromRGB(206, 182, 132), Enum.Material.Fabric)
			B("SeasonPoleFinial", Vector3.new(0.85, 0.85, 0.85),
				Vector3.new(pp[1], 9.95, pp[2]), AMBER, Enum.Material.Wood)
		end
		-- leaf-garland strings across the plaza
		local function stringAcross(z)
			local prev = nil
			for i = 0, 10 do
				local x = -131 + i * 2.6
				local y = 9.4 - math.sin(i / 10 * math.pi) * 1.35
				if prev then
					BM("SeasonString", prev, Vector3.new(x, y, z), 0.09,
						Color3.fromRGB(90, 70, 50), Enum.Material.Fabric)
				end
				prev = Vector3.new(x, y, z)
				if i > 0 and i < 10 then
					W("SeasonLeafPennant", Vector3.new(1.0, 1.35, 0.14),
						Vector3.new(x, y - 0.75, z), palette[1 + (i % 4)],
						Enum.Material.Fabric, Vector3.new(0, 0, 180))
				end
				if i % 2 == 1 then
					B("SeasonLantern", Vector3.new(0.95, 1.15, 0.95),
						Vector3.new(x, y - 1.05, z), i % 4 == 1 and AMBER or CREAM,
						Enum.Material.Fabric)
					C("SeasonLanternCap", 0.22, 0.55, Vector3.new(x, y - 0.42, z),
						WOOD_DARK, Enum.Material.Wood)
				end
			end
		end
		stringAcross(14); stringAcross(24); stringAcross(34)
		-- hay bales with twine bands + straw caps
		for _, hp in ipairs({ { -129, 19 }, { -107, 29 }, { -108, 8 }, { -128, 31 } }) do
			C("SeasonHayBale", 3.4, 2.7, Vector3.new(hp[1], 1.45, hp[2]),
				Color3.fromRGB(216, 178, 96), Enum.Material.Grass, Vector3.new(0, 0, 0))
			for _, off in ipairs({ -1.05, 1.05 }) do
				C("SeasonHayBand", 0.32, 2.82, Vector3.new(hp[1] + off, 1.45, hp[2]),
					Color3.fromRGB(150, 104, 58), Enum.Material.Fabric, Vector3.new(0, 0, 0))
			end
			B("SeasonHayStraw", Vector3.new(2.6, 0.7, 2.2), Vector3.new(hp[1], 2.95, hp[2]),
				Color3.fromRGB(232, 198, 120), Enum.Material.Grass)
		end
		-- pumpkins: squashed ribbed body, stem, leaf
		for _, pp in ipairs({ { -126, 15.5 }, { -124.6, 16.4 }, { -110, 32.5 },
			{ -111.5, 31.6 }, { -104, 18 }, { -132, 28 } }) do
			B("SeasonPumpkin", Vector3.new(1.7, 1.35, 1.7), Vector3.new(pp[1], 0.85, pp[2]),
				RUST, Enum.Material.SmoothPlastic)
			B("SeasonPumpkinRib", Vector3.new(1.45, 1.2, 1.9), Vector3.new(pp[1], 0.85, pp[2]),
				AMBER, Enum.Material.SmoothPlastic)
			C("SeasonPumpkinStem", 0.65, 0.34, Vector3.new(pp[1], 1.75, pp[2]),
				PINE, Enum.Material.Wood, Vector3.new(0, 0, 18))
			W("SeasonPumpkinLeaf", Vector3.new(0.85, 0.18, 0.6),
				Vector3.new(pp[1] + 0.55, 1.62, pp[2]), PINE, Enum.Material.Grass,
				Vector3.new(0, 30, -14))
		end
		-- leaf piles with scattered leaf wedges
		for _, lp in ipairs({ { -122, 13 }, { -114, 35 }, { -106, 22 }, { -130, 24 },
			{ -112, 11 }, { -124, 36 }, { -104, 30 }, { -133, 18 } }) do
			B("SeasonLeafPile", Vector3.new(3.4, 0.85, 3.0), Vector3.new(lp[1], 0.45, lp[2]),
				LEAFRED, Enum.Material.Grass)
			for i = 0, 2 do
				W("SeasonLeafScatter", Vector3.new(0.8, 0.16, 0.55),
					Vector3.new(lp[1] - 1.1 + i * 1.1, 0.95, lp[2] + ((i % 2) * 1.2 - 0.6)),
					palette[1 + (i % 4)], Enum.Material.Grass, Vector3.new(0, i * 47, 0))
			end
		end
		-- garland across the mill front + wreath over the door
		local prev = nil
		for i = 0, 8 do
			local x = -130 + i * 3
			local y = 10.6 - math.sin(i / 8 * math.pi) * 0.9
			if prev then
				BM("SeasonMillGarland", prev, Vector3.new(x, y, -16.1), 0.1,
					PINE, Enum.Material.Grass)
			end
			prev = Vector3.new(x, y, -16.1)
			B("SeasonMillLeaf", Vector3.new(0.8, 0.95, 0.4), Vector3.new(x, y - 0.55, -16.1),
				palette[1 + (i % 4)], Enum.Material.Grass)
		end
		for i = 0, 7 do
			local ang = i / 8 * math.pi * 2
			B("SeasonWreathLeaf", Vector3.new(0.72, 0.72, 0.4),
				Vector3.new(-118 + math.cos(ang) * 1.35, 8.9 + math.sin(ang) * 1.35, -16.15),
				i % 2 == 0 and PINE or LEAFRED, Enum.Material.Grass)
		end
		W("SeasonWreathBow", Vector3.new(0.9, 0.55, 0.3), Vector3.new(-118.5, 7.45, -16.15),
			RUST, Enum.Material.Fabric, Vector3.new(0, 0, 24))
		W("SeasonWreathBow", Vector3.new(0.9, 0.55, 0.3), Vector3.new(-117.5, 7.45, -16.15),
			RUST, Enum.Material.Fabric, Vector3.new(0, 0, -24))
		-- cider stall east of the plaza
		local cx, cz = -101.5, 24
		P("SeasonStallCounter", Vector3.new(2.4, 2.2, 5.2), Vector3.new(cx, 1.35, cz),
			WOOD_LIGHT, Enum.Material.WoodPlanks)
		P("SeasonStallStripe", Vector3.new(2.55, 0.55, 5.35), Vector3.new(cx, 2.15, cz),
			RUST, Enum.Material.Fabric)
		for _, dx in ipairs({ -1.05, 1.05 }) do
			for _, dz in ipairs({ -2.4, 2.4 }) do
				C("SeasonStallPost", 5.6, 0.42, Vector3.new(cx + dx, 2.8, cz + dz),
					WOOD_DARK, Enum.Material.Wood)
			end
		end
		for i = 0, 3 do
			W("SeasonStallCanopy", Vector3.new(3.6, 1.5, 1.55),
				Vector3.new(cx, 6.15, cz - 2.35 + i * 1.57),
				i % 2 == 0 and CREAM or RUST, Enum.Material.Fabric,
				Vector3.new(i % 2 == 0 and 8 or -8, 0, 0))
		end
		for i = 0, 2 do
			C("SeasonCiderMug", 0.85, 0.72, Vector3.new(cx, 2.85, cz - 1.6 + i * 1.6),
				AMBER, Enum.Material.Wood)
			B("SeasonCiderApple", Vector3.new(0.62, 0.62, 0.62),
				Vector3.new(cx + 0.75, 2.75, cz - 0.8 + i * 1.6),
				LEAFRED, Enum.Material.SmoothPlastic)
		end
		R6.decorCount = math.min(n, CONFIG.seasonalDecorCap)
	end
	local decorSyncing = false
	function R6.syncDecor()
		if decorSyncing then return end
		local want = decorOn()
		if want and not decorFolder then
			decorSyncing = true
			local ok = pcall(buildDecor)
			decorSyncing = false
			if not ok then clearDecor() end
		elseif not want and decorFolder then
			clearDecor()
		end
	end
	pcall(function()
		Workspace:GetAttributeChangedSignal("SeasonalDecorEnabled"):Connect(function()
			R6.syncDecor()
		end)
	end)
	R6.syncDecor()
end

---------------------------------------------------------------- round 8
-- Second-season decor (Winter Timber, flag OFF), weather ambience
-- (visual only, flag OFF), day/night golden->dusk cycle + NPC dusk
-- schedule (CONFIG, attribute can disable), trophy summary for the
-- QUESTS panel, detail waves x2 + trophy-wall frame. Map kept and
-- ground untouched: every R8 part is non-collidable, no new
-- PointLights, caps enforced (ground audit must stay 100%).
do
	local function attrBool(name, fallback)
		local v = Workspace:GetAttribute(name)
		if v == true then return true end
		if v == false then return false end
		return fallback
	end
	local function decor2On()
		return CONFIG.seasonalDecor2Enabled
			or Workspace:GetAttribute("SeasonalDecor2Enabled") == true
	end
	local function weatherOn()
		return attrBool("WeatherEnabled", CONFIG.weatherEnabled)
	end
	local function dayNightOn()
		return attrBool("DayNightEnabled", CONFIG.dayNightEnabled)
	end
	R8.decor2On, R8.weatherOn, R8.dayNightOn = decor2On, weatherOn, dayNightOn

	-- generic capped builder for R8 folders (non-collide, no shadow).
	-- Logging part() signature differs from Fishing: shape before collide.
	local function makeKit(folder, cap)
		local n = 0
		local kit = {}
		local function room() n = n + 1 return n <= cap end
		function kit.count() return math.min(n, cap) end
		function kit.P(name, size, pos, color, mat, rot, transp)
			if not room() then return nil end
			local p = part(folder, name, size, pos, color, mat, nil, false, transp or 0, rot)
			p.CastShadow = false
			return p
		end
		function kit.B(name, size, pos, color, mat, transp)
			if not room() then return nil end
			local p = ball(folder, name, size, pos, color, mat, false, transp or 0)
			p.CastShadow = false
			return p
		end
		function kit.C(name, len, diam, pos, color, mat, rot, transp)
			if not room() then return nil end
			local p = cyl(folder, name, len, diam, pos, color, mat, false, rot)
			p.CastShadow = false
			if transp then p.Transparency = transp end
			return p
		end
		function kit.W(name, size, pos, color, mat, rot)
			if not room() then return nil end
			local p = wedge(folder, name, size, pos, color, mat, false, rot)
			p.CastShadow = false
			return p
		end
		function kit.BM(name, a, b, thick, color, mat)
			if not room() then return nil end
			local p = beam(folder, name, a, b, thick, color, mat, false)
			p.CastShadow = false
			return p
		end
		return kit
	end

	-- Winter Timber palette: snow / ice blue / pine / cranberry / gold,
	-- muted against teal pines + barn-red mill (recorded in README).
	local SNOW = Color3.fromRGB(240, 246, 252)
	local ICE = Color3.fromRGB(168, 214, 238)
	local PINE8 = Color3.fromRGB(52, 110, 72)
	local BERRY = Color3.fromRGB(176, 62, 72)
	local GOLD8 = Color3.fromRGB(232, 184, 96)
	local winterPal = { ICE, CREAM, BERRY, GOLD8 }

	local decor2Folder = nil
	local function clearDecor2()
		if decor2Folder then decor2Folder:Destroy(); decor2Folder = nil end
		R8.decor2Folder, R8.decor2Count = nil, 0
	end
	local function buildDecor2()
		clearDecor2()
		local folder = Instance.new("Folder")
		folder.Name = "SeasonalDecor2"
		folder.Parent = world
		decor2Folder = folder
		R8.decor2Folder = folder
		local k = makeKit(folder, CONFIG.seasonalDecor2Cap)
		local board = k.P("Season2SignBoard", Vector3.new(10, 3.4, 0.5),
			Vector3.new(-106, 6.6, 27), Color3.fromRGB(70, 88, 110),
			Enum.Material.WoodPlanks, Vector3.new(0, -16, 0))
		if board then billboard(board, "WINTER TIMBER\nFrost lanterns + snowman at the plaza", 0.4, 300) end
		for _, sx in ipairs({ -1, 1 }) do
			k.C("Season2SignPost", 5.2, 0.6, Vector3.new(-106 + sx * 3.6, 2.6, 27.3),
				WOOD_DARK, Enum.Material.Wood)
			k.B("Season2SignSnow", Vector3.new(1.2, 0.55, 1.2),
				Vector3.new(-106 + sx * 3.6, 5.4, 27.3), SNOW, Enum.Material.Snow)
		end
		-- frost poles around the plaza + icicle/lantern strings
		local polePts = { { -126, 16 }, { -110, 16 }, { -126, 32 }, { -110, 32 } }
		for _, pp in ipairs(polePts) do
			k.C("Season2Pole", 9, 0.55, Vector3.new(pp[1], 4.5, pp[2]), WOOD_DARK, Enum.Material.Wood)
			k.C("Season2PoleBase", 0.8, 1.3, Vector3.new(pp[1], 0.4, pp[2]),
				Color3.fromRGB(96, 110, 128), Enum.Material.Slate)
			k.B("Season2PoleSnow", Vector3.new(1.5, 0.55, 1.5),
				Vector3.new(pp[1], 9.15, pp[2]), SNOW, Enum.Material.Snow)
			k.B("Season2PoleFinial", Vector3.new(0.7, 0.7, 0.7),
				Vector3.new(pp[1], 9.7, pp[2]), ICE, Enum.Material.Glass)
			for i = 0, 7 do -- wreath: pine ring + berries + bow
				local ang = i / 8 * math.pi * 2
				k.B("Season2Wreath", Vector3.new(0.62, 0.62, 0.5),
					Vector3.new(pp[1] + math.cos(ang) * 0.85, 6.4 + math.sin(ang) * 0.85, pp[2] + 0.45),
					PINE8, Enum.Material.Grass)
				if i % 2 == 0 then
					k.B("Season2Berry", Vector3.new(0.3, 0.3, 0.3),
						Vector3.new(pp[1] + math.cos(ang) * 0.85, 6.4 + math.sin(ang) * 0.85, pp[2] + 0.78),
						BERRY, Enum.Material.SmoothPlastic)
				end
			end
			k.W("Season2Bow", Vector3.new(0.9, 0.55, 0.2),
				Vector3.new(pp[1], 5.35, pp[2] + 0.55), BERRY, Enum.Material.Fabric,
				Vector3.new(0, 0, 180))
		end
		local function frostString(a, b)
			local prev = nil
			for i = 0, 8 do
				local t = i / 8
				local pos = Vector3.new(a.X + (b.X - a.X) * t,
					8.8 - math.sin(t * math.pi) * 1.2, a.Z + (b.Z - a.Z) * t)
				if prev then k.BM("Season2String", prev, pos, 0.09, PINE8, Enum.Material.Grass) end
				prev = pos
				if i > 0 and i < 8 then
					k.W("Season2Icicle", Vector3.new(0.34, 1.15, 0.34),
						pos + Vector3.new(0, -0.62, 0), ICE, Enum.Material.Glass,
						Vector3.new(0, 0, 180))
				end
				if i % 2 == 1 then
					k.B("Season2Lantern", Vector3.new(0.95, 1.15, 0.95),
						pos + Vector3.new(0, -1.05, 0), winterPal[1 + ((i + 1) % 4)],
						Enum.Material.Fabric)
					k.C("Season2LanternCap", 0.22, 0.55, pos + Vector3.new(0, -0.42, 0),
						WOOD_DARK, Enum.Material.Wood)
					k.B("Season2LanternSnow", Vector3.new(0.8, 0.3, 0.8),
						pos + Vector3.new(0, -0.32, 0), SNOW, Enum.Material.Snow)
				end
			end
		end
		frostString(Vector3.new(-126, 0, 16), Vector3.new(-110, 0, 16))
		frostString(Vector3.new(-126, 0, 32), Vector3.new(-110, 0, 32))
		frostString(Vector3.new(-126, 0, 16), Vector3.new(-126, 0, 32))
		frostString(Vector3.new(-110, 0, 16), Vector3.new(-110, 0, 32))
		-- snow drifts + gift log piles at plaza/mill edges (off the lanes)
		for _, dp in ipairs({ { -129, 24 }, { -107, 24 }, { -118, 35.5 },
			{ -129, -6 }, { -107, -6 }, { -118, -13.5 } }) do
			k.B("Season2Drift", Vector3.new(3.6, 1.2, 2.4),
				Vector3.new(dp[1], 0.55, dp[2]), SNOW, Enum.Material.Snow)
			k.B("Season2DriftTop", Vector3.new(2.2, 0.85, 1.6),
				Vector3.new(dp[1] + 0.5, 1.1, dp[2]), SNOW, Enum.Material.Snow)
		end
		for i, gp in ipairs({ { -131, 31 }, { -105, 31 }, { -131, -11 } }) do
			local col = winterPal[1 + (i % 4)]
			k.P("Season2Gift", Vector3.new(1.8, 1.5, 1.8),
				Vector3.new(gp[1], 1.05, gp[2]), col, Enum.Material.Fabric,
				Vector3.new(0, i * 17, 0))
			k.P("Season2GiftRibbon", Vector3.new(1.88, 0.34, 0.42),
				Vector3.new(gp[1], 1.82, gp[2]), CREAM, Enum.Material.Fabric,
				Vector3.new(0, i * 17, 0))
			k.B("Season2GiftBow", Vector3.new(0.55, 0.4, 0.55),
				Vector3.new(gp[1], 2.05, gp[2]), GOLD8, Enum.Material.Fabric)
		end
		-- snowman lumberjack at the plaza: scarf, carrot, axe, log seat
		local mx, mz = -121.5, 30.5
		k.B("Season2SnowmanBase", Vector3.new(3.0, 2.4, 3.0), Vector3.new(mx, 1.1, mz), SNOW, Enum.Material.Snow)
		k.B("Season2SnowmanMid", Vector3.new(2.2, 1.9, 2.2), Vector3.new(mx, 3.0, mz), SNOW, Enum.Material.Snow)
		k.B("Season2SnowmanHead", Vector3.new(1.5, 1.4, 1.5), Vector3.new(mx, 4.55, mz), SNOW, Enum.Material.Snow)
		k.W("Season2Carrot", Vector3.new(0.34, 0.34, 1.1), Vector3.new(mx + 0.95, 4.5, mz),
			Color3.fromRGB(240, 130, 50), Enum.Material.SmoothPlastic, Vector3.new(0, -90, 0))
		for _, sz in ipairs({ -1, 1 }) do
			k.B("Season2CoalEye", Vector3.new(0.2, 0.2, 0.2),
				Vector3.new(mx + 0.68, 4.85, mz + sz * 0.32),
				Color3.fromRGB(30, 30, 36), Enum.Material.Slate)
			k.BM("Season2StickArm", Vector3.new(mx, 3.3, mz + sz * 1.0),
				Vector3.new(mx + 0.3, 4.3, mz + sz * 2.6), 0.16,
				Color3.fromRGB(96, 70, 44), Enum.Material.Wood)
		end
		k.C("Season2Scarf", 0.55, 1.75, Vector3.new(mx, 3.95, mz), BERRY, Enum.Material.Fabric)
		k.P("Season2ScarfTail", Vector3.new(0.18, 1.3, 0.55), Vector3.new(mx + 0.85, 3.2, mz + 0.7),
			BERRY, Enum.Material.Fabric, Vector3.new(0, 0, 10))
		k.C("Season2HatBrim", 0.18, 2.0, Vector3.new(mx, 5.3, mz),
			Color3.fromRGB(150, 62, 46), Enum.Material.Fabric)
		k.C("Season2HatTop", 1.1, 1.35, Vector3.new(mx, 5.9, mz),
			Color3.fromRGB(150, 62, 46), Enum.Material.Fabric)
		k.BM("Season2SnowAxeHandle", Vector3.new(mx + 0.3, 4.2, mz + 2.5),
			Vector3.new(mx + 1.8, 2.2, mz + 3.6), 0.18,
			Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
		k.W("Season2SnowAxeHead", Vector3.new(0.35, 1.0, 1.3),
			Vector3.new(mx + 1.95, 2.5, mz + 3.75),
			Color3.fromRGB(150, 158, 170), Enum.Material.Metal, Vector3.new(0, 35, 0))
		-- mill garland + wreath + icicles along the front eave
		local prev = nil
		for i = 0, 10 do
			local x = -129 + i * 2.2
			local y = 11.6 - math.sin(i / 10 * math.pi) * 0.8
			local pos = Vector3.new(x, y, -15.9)
			if prev then k.BM("Season2MillGarland", prev, pos, 0.16, PINE8, Enum.Material.Grass) end
			prev = pos
			if i % 2 == 0 then
				k.B("Season2MillBerry", Vector3.new(0.42, 0.42, 0.42),
					pos + Vector3.new(0, -0.35, 0.25), BERRY, Enum.Material.SmoothPlastic)
			end
			k.W("Season2MillIcicle", Vector3.new(0.3, 1.0, 0.3),
				Vector3.new(x + 1.1, y - 0.65, -15.9), ICE, Enum.Material.Glass,
				Vector3.new(0, 0, 180))
		end
		for i = 0, 9 do -- big wreath over the mill door
			local ang = i / 10 * math.pi * 2
			k.B("Season2MillWreath", Vector3.new(0.85, 0.85, 0.6),
				Vector3.new(-118 + math.cos(ang) * 1.7, 9.6 + math.sin(ang) * 1.7, -15.7),
				PINE8, Enum.Material.Grass)
			if i % 2 == 0 then
				k.B("Season2MillWreathBerry", Vector3.new(0.36, 0.36, 0.36),
					Vector3.new(-118 + math.cos(ang) * 1.7, 9.6 + math.sin(ang) * 1.7, -15.3),
					BERRY, Enum.Material.SmoothPlastic)
			end
		end
		R8.decor2Count = k.count()
	end
	local decor2Syncing = false
	function R8.syncDecor2()
		if decor2Syncing then return end
		local want = decor2On()
		if want and not decor2Folder then
			decor2Syncing = true
			local ok = pcall(buildDecor2)
			decor2Syncing = false
			if not ok then clearDecor2() end
		elseif not want and decor2Folder then
			clearDecor2()
		end
	end

	-- Weather ambience (visual only, flag OFF): mist banks + light rain
	-- streaks + puddle rings on the plaza/mill paths. No gameplay
	-- effect, no lights, capped, 1Hz anim.
	local weatherFolder, weatherParts = nil, {}
	local function clearWeather()
		if weatherFolder then weatherFolder:Destroy(); weatherFolder = nil end
		weatherParts = {}
		R8.weatherFolder, R8.weatherCount = nil, 0
	end
	local function buildWeather()
		clearWeather()
		local folder = Instance.new("Folder")
		folder.Name = "WeatherFX"
		folder.Parent = world
		weatherFolder = folder
		R8.weatherFolder = folder
		local k = makeKit(folder, CONFIG.weatherCap)
		for i = 1, 16 do -- mist banks over plaza, mill yard, pine edge
			local x = -140 + (i * 17.3) % 110
			local z = -34 + (i * 13.7) % 74
			local mist = k.B("WeatherMist", Vector3.new(15, 3.0, 8),
				Vector3.new(x, 1.1, z), Color3.fromRGB(226, 236, 244),
				Enum.Material.SmoothPlastic, 0.74)
			if mist then
				table.insert(weatherParts,
					{ p = mist, kind = "mist", ph = i * 0.61, x = x, z = z })
			end
		end
		for i = 1, 28 do -- puddle rings on paths (above ground, non-collide)
			local x = -132 + (i * 9.1) % 62
			local z = -18 + (i * 11.3) % 56
			local ring = k.C("WeatherPuddleRing", 0.1, 2.0, Vector3.new(x, 0.78, z),
				Color3.fromRGB(190, 220, 240), Enum.Material.Glass, nil, 0.5)
			if ring then
				table.insert(weatherParts,
					{ p = ring, kind = "ring", ph = i * 0.41, x = x, z = z })
			end
		end
		for i = 1, 26 do -- fine rain streaks, static slant
			local x = -136 + (i * 7.7) % 72
			local z = -24 + (i * 9.3) % 62
			local drop = k.BM("WeatherRainStreak", Vector3.new(x, 10.5, z),
				Vector3.new(x - 0.8, 7.6, z), 0.05,
				Color3.fromRGB(190, 220, 240), Enum.Material.Glass)
			if drop then drop.Transparency = 0.55 end
		end
		R8.weatherCount = k.count()
	end
	local weatherSyncing = false
	function R8.syncWeather()
		if weatherSyncing then return end
		local want = weatherOn()
		if want and not weatherFolder then
			weatherSyncing = true
			local ok = pcall(buildWeather)
			weatherSyncing = false
			if not ok then clearWeather() end
		elseif not want and weatherFolder then
			clearWeather()
		end
	end
	for _, attr in ipairs({ "SeasonalDecor2Enabled", "WeatherEnabled", "DayNightEnabled" }) do
		pcall(function()
			Workspace:GetAttributeChangedSignal(attr):Connect(function()
				R8.syncDecor2(); R8.syncWeather()
			end)
		end)
	end
	R8.syncDecor2(); R8.syncWeather()

	-- Detail waves x2 + trophy-wall frame (always on, non-collidable;
	-- ground parts untouched). W1 plaza/mill: trophy frame on the mill
	-- front (client mounts your wood discs/cups inside it), firewood
	-- stack, bench, saw-blade display. W2 yard/hero: area signposts
	-- with arrows, log-end ring stack, lantern garland plaza->mill.
	do
		local k = makeKit(world, 400)
		for _, px in ipairs({ -113.5, -100.5 }) do
			k.C("R8TrophyPost", 8.6, 0.62, Vector3.new(px, 4.3, -15.1), WOOD_DARK, Enum.Material.Wood)
			k.B("R8TrophyFinial", Vector3.new(0.8, 0.8, 0.8), Vector3.new(px, 8.95, -15.1),
				GOLD8, Enum.Material.Metal)
		end
		k.BM("R8TrophyBeam", Vector3.new(-113.5, 8.5, -15.1), Vector3.new(-100.5, 8.5, -15.1),
			0.55, WOOD_DARK, Enum.Material.Wood)
		for i = 0, 6 do
			k.B("R8TrophyBulb", Vector3.new(0.5, 0.62, 0.5),
				Vector3.new(-112.5 + i * 1.85, 7.95 - math.sin(i / 6 * math.pi) * 0.3, -15.1),
				Color3.fromRGB(255, 214, 130), Enum.Material.Neon)
		end
		local tboard = k.P("R8TrophySign", Vector3.new(8.5, 1.7, 0.4),
			Vector3.new(-107, 9.7, -15.1), Color3.fromRGB(96, 66, 40),
			Enum.Material.WoodPlanks)
		if tboard then billboard(tboard, "TROPHY WALL\nyour wood types + achievements mount here", 0.3, 300) end
		-- firewood stack by the mill side: log rows with end rings
		for row = 0, 2 do
			for i = 0, 4 - row do
				local lx = -134.5 + i * 1.25 + row * 0.62
				k.C("R8FirewoodLog", 3.4, 1.05, Vector3.new(lx, 0.85 + row * 1.0, -20),
					Color3.fromRGB(122, 88, 56), Enum.Material.Wood,
					Vector3.new(90, 0, 0))
				k.C("R8FirewoodRing", 0.18, 0.72, Vector3.new(lx, 0.85 + row * 1.0, -18.25),
					Color3.fromRGB(226, 196, 146), Enum.Material.Wood,
					Vector3.new(90, 0, 0))
			end
		end
		-- plaza bench + axe stump + saw-blade display
		k.P("R8BenchSeat", Vector3.new(5.4, 0.4, 1.7), Vector3.new(-118, 1.6, 33.5),
			WOOD_LIGHT, Enum.Material.WoodPlanks)
		k.P("R8BenchBack", Vector3.new(5.4, 1.5, 0.32), Vector3.new(-118, 2.7, 34.3),
			WOOD, Enum.Material.WoodPlanks, Vector3.new(10, 0, 0))
		for _, sx in ipairs({ -1, 1 }) do
			k.P("R8BenchLeg", Vector3.new(0.45, 1.45, 1.45), Vector3.new(-118 + sx * 2.3, 0.78, 33.5),
				WOOD_DARK, Enum.Material.Wood)
		end
		k.C("R8AxeStump", 1.9, 2.6, Vector3.new(-112, 0.95, 30),
			Color3.fromRGB(172, 134, 90), Enum.Material.Wood)
		k.C("R8AxeStumpRing", 0.2, 1.9, Vector3.new(-112, 1.95, 30),
			Color3.fromRGB(226, 196, 146), Enum.Material.Wood)
		k.BM("R8StumpAxeHandle", Vector3.new(-112, 2.0, 30), Vector3.new(-110.9, 4.1, 30.6),
			0.2, Color3.fromRGB(120, 84, 48), Enum.Material.Wood)
		k.W("R8StumpAxeHead", Vector3.new(0.35, 1.05, 1.35), Vector3.new(-111.85, 2.35, 30.1),
			Color3.fromRGB(150, 158, 170), Enum.Material.Metal, Vector3.new(0, 20, 0))
		k.C("R8SawBlade", 0.22, 3.6, Vector3.new(-101, 3.4, -9),
			Color3.fromRGB(178, 186, 198), Enum.Material.Metal, Vector3.new(0, 0, 0))
		k.C("R8SawBladeHub", 0.4, 0.9, Vector3.new(-101, 3.4, -9),
			GOLD8, Enum.Material.Metal, Vector3.new(0, 0, 0))
		for i = 0, 11 do
			local ang = i / 12 * math.pi * 2
			k.W("R8SawTooth", Vector3.new(0.2, 0.55, 0.5),
				Vector3.new(-101, 3.4 + math.sin(ang) * 1.95, -9 + math.cos(ang) * 1.95),
				Color3.fromRGB(150, 158, 170), Enum.Material.Metal,
				Vector3.new(math.deg(ang), 0, 0))
		end
		k.C("R8SawStand", 2.2, 0.45, Vector3.new(-101, 1.1, -9), WOOD_DARK, Enum.Material.Wood)
		-- W2: area signposts with arrow wedges (text + shape, not colour)
		for _, sp in ipairs({ { -96, 8, "PINE FOREST ->" }, { -96, 14, "OAK GROVE -> (unlock)" },
			{ -96, 20, "REDWOOD RIDGE -> (unlock)" } }) do
			k.C("R8SignpostPost", 4.6, 0.5, Vector3.new(sp[1], 2.3, sp[2]), WOOD_DARK, Enum.Material.Wood)
			local b = k.P("R8SignpostBoard", Vector3.new(6.4, 1.25, 0.35),
				Vector3.new(sp[1] + 1.6, 4.3, sp[2]), Color3.fromRGB(120, 88, 56),
				Enum.Material.WoodPlanks)
			if b then billboard(b, sp[3], 0.2, 260) end
			k.W("R8SignpostArrow", Vector3.new(1.5, 1.25, 0.35),
				Vector3.new(sp[1] + 5.4, 4.3, sp[2]), GOLD8, Enum.Material.Wood,
				Vector3.new(0, -90, 0))
		end
		-- log-end ring stack in the yard (collection preview, decorative)
		for i = 0, 8 do
			local lx = -128 + (i % 3) * 2.3
			local ly = 1.15 + math.floor(i / 3) * 2.1
			k.C("R8LogStackDisc", 0.5, 2.0, Vector3.new(lx, ly, 6),
				Color3.fromRGB(150 + i * 8, 112 + i * 5, 72), Enum.Material.Wood,
				Vector3.new(90, 0, 0))
			k.C("R8LogStackRing", 0.56, 1.25, Vector3.new(lx, ly, 6),
				Color3.fromRGB(226, 196, 146), Enum.Material.Wood,
				Vector3.new(90, 0, 0))
		end
		-- lantern garland plaza -> mill path (neon bulbs, no new lights)
		local prev = nil
		for i = 0, 10 do
			local t = i / 10
			local pos = Vector3.new(-124 + t * 4, 8.2 - math.sin(t * math.pi) * 1.1, 14 - t * 24)
			if prev then k.BM("R8GarlandString", prev, pos, 0.08, PINE8, Enum.Material.Grass) end
			prev = pos
			k.B("R8GarlandBulb", Vector3.new(0.52, 0.66, 0.52),
				pos + Vector3.new(0, -0.45, 0), Color3.fromRGB(255, 214, 130),
				Enum.Material.Neon)
		end
		R8.detailCount = k.count()
	end

	-- Trophy summary from save data (economy-safe: read-only counts).
	function R8.stateFor(player)
		local d = dataByPlayer[player]
		if not d then return nil end
		local types, ach = 0, 0
		for _ in pairs(d.collection) do types = types + 1 end
		for _ in pairs(d.achievements) do ach = ach + 1 end
		return {
			trophySpecies = types, trophySpeciesTotal = WOOD_TOTAL,
			trophyAch = ach, trophyAchTotal = #ACHIEVEMENTS,
			trophyGolden = d.counters.golden or 0,
			trophyRedwood = d.counters.redwoodFelled or 0,
			trophySlices = d.counters.slices or 0,
			trophyPrestige = d.prestige or 0, trophyTotal = d.total or 0,
			dayPhase = R8.dayPhase or "golden",
		}
	end

	-- Day/night: slow golden-hour -> dusk -> golden cycle around the
	-- shipped look. Readability floor: ambient/brightness never drop
	-- to true night; existing lamps brighten instead (no new
	-- PointLights). Golden Grove Hour owns lighting while live.
	local BASE = { clock = 15.5, amb = Color3.fromRGB(150, 138, 118),
		out = Color3.fromRGB(164, 152, 132), fog = Color3.fromRGB(214, 200, 172),
		bright = 2.25, lamp = 1.0 }
	local DUSK = { amb = Color3.fromRGB(158, 128, 118),
		out = Color3.fromRGB(176, 146, 132), fog = Color3.fromRGB(248, 190, 152),
		bright = 2.3, lamp = 1.8 }
	local lamps = {}
	for _, obj in ipairs(world:GetDescendants()) do
		if obj:IsA("PointLight") then table.insert(lamps, obj) end
	end
	R8.lampCount = #lamps
	local function lerpCol(a, b, t)
		return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t,
			a.B + (b.B - a.B) * t)
	end
	-- NPC dusk schedule: small authored shifts toward lamps/plaza/mill.
	local DUSK_SHIFT = {
		["Millwright Mo"] = Vector3.new(0, 0, 1.8),
		["Yard Hand Yara"] = Vector3.new(-1.6, 0, 0),
		["Big Bruno"] = Vector3.new(0, 0, -1.8),
		["Oakwood Olga"] = Vector3.new(0, 0, 1.8),
		["Foreman Fred"] = Vector3.new(1.8, 0, 0),
	}
	local scheduleApplied = false
	local function applySchedule(dusk)
		if dusk == scheduleApplied then return end
		scheduleApplied = dusk
		for _, rig in ipairs(anim.npcs) do
			local shift = rig.baseName and DUSK_SHIFT[rig.baseName]
			if shift and not rig.isHelper then
				local delta = dusk and shift or -shift
				for p, cf in pairs(rig.base) do rig.base[p] = cf + delta end
				if rig.rodBase then
					for p, cf in pairs(rig.rodBase) do rig.rodBase[p] = cf + delta end
				end
				rig.pos = rig.pos + delta
				if rig.shoulderR then rig.shoulderR = rig.shoulderR + delta end
				if rig.shoulderL then rig.shoulderL = rig.shoulderL + delta end
			end
		end
		R8.scheduleDusk = dusk
	end
	local lightingRestored = false
	local function applyLighting(now)
		if not dayNightOn() then
			if not lightingRestored then
				lightingRestored = true
				Lighting.ClockTime = BASE.clock
				Lighting.Ambient, Lighting.OutdoorAmbient = BASE.amb, BASE.out
				Lighting.FogColor, Lighting.Brightness = BASE.fog, BASE.bright
				for _, l in ipairs(lamps) do l.Brightness = BASE.lamp end
				applySchedule(false)
				R8.dayPhase = "golden"
			end
			return
		end
		lightingRestored = false
		local cycle = math.max(60, CONFIG.dayNightCycleSeconds or 480)
		local t = (now % cycle) / cycle
		local k = (math.sin(t * math.pi * 2 - math.pi / 2) + 1) / 2 -- 0 golden, 1 dusk
		R8.dayK = k
		R8.dayPhase = k < 0.35 and "golden" or k < 0.75 and "dusk" or "night"
		applySchedule(k >= 0.35)
		if grove.active then return end -- event owns the sky
		Lighting.ClockTime = 15.2 + k * 1.6
		Lighting.Ambient = lerpCol(BASE.amb, DUSK.amb, k)
		Lighting.OutdoorAmbient = lerpCol(BASE.out, DUSK.out, k)
		Lighting.FogColor = lerpCol(BASE.fog, DUSK.fog, k)
		Lighting.Brightness = BASE.bright + (DUSK.bright - BASE.bright) * k
		for _, l in ipairs(lamps) do
			l.Brightness = BASE.lamp + (DUSK.lamp - BASE.lamp) * k
		end
	end
	R8.applyLighting = applyLighting
	task.spawn(function()
		local tick = 0
		while true do
			task.wait(0.5)
			tick = tick + 1
			local now = os.clock()
			applyLighting(now)
			if tick % 4 == 0 then R8.syncDecor2(); R8.syncWeather() end
			if weatherFolder and tick % 2 == 0 then -- 1Hz weather anim, capped parts
				for _, e in ipairs(weatherParts) do
					if e.p.Parent then
						if e.kind == "ring" then
							local ph = (now * 0.45 + e.ph) % 1
							local d = 1.1 + ph * 3.0
							e.p.Size = Vector3.new(0.1, d, d)
							e.p.Transparency = 0.3 + ph * 0.55
						else
							e.p.CFrame = CFrame.new(
								e.x + math.sin(now * 0.11 + e.ph) * 3.2, 1.1, e.z)
						end
					end
				end
			end
		end
	end)
end

---------------------------------------------------------------- axe tool
local function buildAxe(player)
	local d = dataByPlayer[player]
	if not d then return end
	local tier = axeTierOf(d)
	local def = AXE_TIERS[tier]
	for _, container in ipairs({ player:FindFirstChild("Backpack"), player.Character }) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and child.Name == "Axe" then child:Destroy() end
			end
		end
	end
	local tool = Instance.new("Tool")
	tool.Name = "Axe"
	tool.ToolTip = def.name
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	-- Grip is what orients the tool in the hand (built CFrames are only
	-- relative to Handle): pitch the shaft up-forward, hand at lower third
	tool.Grip = CFrame.Angles(math.rad(38), 0, 0) * CFrame.new(0, 0, -0.68)
	-- handle along a forward/up diagonal; head at the top end
	local bottom = Vector3.new(0, -0.85, 0.55)
	local top = Vector3.new(0, 1.85, -1.55)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.34, 0.34, 3.5)
	handle.CFrame = CFrame.lookAt((bottom + top) / 2, top)
	handle.Color = def.handle
	handle.Material = Enum.Material.Wood
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Parent = tool
	local function toolPart(name, size, cf, color, material, shape, isWedge)
		local p
		if isWedge then
			p = Instance.new("WedgePart")
		else
			p = Instance.new("Part")
		end
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
		if shape and not isWedge then p.Shape = shape end
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Anchored = false
		p.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	-- grip wrap rings
	for i = 1, 3 do
		local p = bottom:Lerp(top, 0.14 + i * 0.11)
		toolPart("GripWrap", Vector3.new(0.44, 0.44, 0.34), CFrame.lookAt(p, top),
			Color3.fromRGB(64, 44, 30), Enum.Material.SmoothPlastic)
	end
	toolPart("Pommel", Vector3.new(0.52, 0.52, 0.52), CFrame.new(bottom), def.head, def.mat, Enum.PartType.Ball)
	-- collar where head meets handle
	toolPart("Collar", Vector3.new(0.56, 0.56, 0.8), CFrame.lookAt(bottom:Lerp(top, 0.9), top), def.head, def.mat)
	-- axe head: poll (back block) + blade wedge + bright edge
	local headBase = CFrame.lookAt(top, top + Vector3.new(0, 0.35, -1))
	local blade = toolPart("Blade", Vector3.new(0.3, 1.7, 1.9),
		headBase * CFrame.new(0, 0.1, -0.75), def.head, def.mat, nil, true)
	local bladeEdge = toolPart("BladeEdge", Vector3.new(0.34, 1.78, 0.34),
		headBase * CFrame.new(0, 0.1, -1.72), def.edge, Enum.Material.Neon)
	toolPart("Poll", Vector3.new(0.62, 0.95, 0.95),
		headBase * CFrame.new(0, 0.1, 0.55), def.head, def.mat)
	for _, sx in ipairs({ -1, 1 }) do
		toolPart("BladeCheek", Vector3.new(0.14, 1.25, 1.35), headBase * CFrame.new(sx * 0.24, 0.1, -0.62), def.head, def.mat)
	end
	local tip = Instance.new("Attachment"); tip.Name = "ToolTip"; tip.Position = Vector3.new(0, 0, -0.2); tip.Parent = bladeEdge
	toolPart("EyeWedge", Vector3.new(0.7, 0.4, 0.7),
		headBase * CFrame.new(0, 0.62, 0), def.edge, Enum.Material.Metal)
	if tier >= 4 then
		local light = Instance.new("PointLight")
		light.Color = tier >= 5 and Color3.fromRGB(150, 255, 225) or Color3.fromRGB(255, 215, 120)
		light.Brightness = tier >= 5 and 0.9 or 0.55
		light.Range = 8
		light.Parent = blade
	end
	local backpack = player:FindFirstChild("Backpack")
	d.currentTool = tool
	tool.Unequipped:Connect(function() -- never let the axe stay unequipped
		task.defer(function()
			if d.currentTool ~= tool or not tool.Parent then return end
			local c = player.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then h:EquipTool(tool) end
		end)
	end)
	if backpack then tool.Parent = backpack end
	local character = player.Character
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local ok = pcall(function() humanoid:EquipTool(tool) end)
			if not ok and backpack then tool.Parent = backpack end
		end
	end
end

---------------------------------------------------------------- helper NPC
local helperSlots = {
	Vector3.new(-96, 0.4, 8), Vector3.new(-140, 0.4, 8), Vector3.new(-84, 0.4, -18),
	Vector3.new(-146, 0.4, -14), Vector3.new(-92, 0.4, 26), Vector3.new(-144, 0.4, 26),
}
local helperSlotUsed = {}
local helperOverflow = 0
local helperRigCount = 0 -- W4 global cap counter (SERVER_GUIDANCE.maxHelperRigs)
local function destroyHelperNpc(d)
	if not d.helperNpc then return end
	if d.helperNpc.slot then helperSlotUsed[d.helperNpc.slot] = nil end
	for i, rig in ipairs(anim.npcs) do
		if rig == d.helperNpc then table.remove(anim.npcs, i) break end
	end
	if d.helperNpc.propModel then d.helperNpc.propModel:Destroy() end
	d.helperNpc.model:Destroy()
	d.helperNpc = nil
	helperRigCount = math.max(0, helperRigCount - 1)
end
local function refreshHelperNpc(player)
	local d = dataByPlayer[player]
	if not d then return end
	if d.helper <= 0 then
		destroyHelperNpc(d)
		return
	end
	if d.helperNpc then
		if d.helperNpc.nameLabel then
			d.helperNpc.nameLabel.Text = "Helper Lv" .. d.helper
		end
		return
	end
	if helperRigCount >= SERVER_GUIDANCE.maxHelperRigs then
		d.helperRigCapped = true -- income continues; ambient loop retries
		return
	end
	d.helperRigCapped = nil
	local slotIdx = nil
	for i = 1, #helperSlots do
		if not helperSlotUsed[i] then slotIdx = i break end
	end
	local shared = false
	if not slotIdx then
		helperOverflow = helperOverflow + 1
		slotIdx = 1 + (helperOverflow % #helperSlots) -- all slots busy: share round-robin
		shared = true -- W2: shared rigs don't own/free the slot
	end
	if not shared then helperSlotUsed[slotIdx] = true end
	local slot = helperSlots[slotIdx]
	if shared then -- W3: overflow rigs ring-offset, never stacked in one spot
		slot = slot + Vector3.new(((helperOverflow % 3) - 1) * 2.4, 0, (math.floor(helperOverflow / 3) % 2) * 2.4 - 1.2)
	end
	local rig = makeNPC("Helper Lv" .. d.helper, slot, 90,
		Color3.fromRGB(70, 170, 130), Color3.fromRGB(64, 74, 96), Color3.fromRGB(232, 186, 150),
		Color3.fromRGB(250, 220, 120), "beanie")
	rig.role = "chop"
	rig.isHelper = true
	rig.slot = (not shared) and slotIdx or nil
	rig.propModel = propTree(slot.X - 3.6, slot.Z, 0.8)
	rig.chips = {} -- crewB: wood chips burst on each helper strike
	for ci = 1, 4 do
		local chip = Instance.new("Part"); chip.Name = "HelperChip"
		chip.Size = Vector3.new(0.34, 0.14, 0.5); chip.Color = Color3.fromRGB(196, 150, 96)
		chip.Material = Enum.Material.Wood; chip.Anchored = true
		chip.CanCollide = false; chip.CanQuery = false; chip.CanTouch = false
		chip.CastShadow = false; chip.Transparency = 1
		chip.Position = slot + Vector3.new(-3.4, 2.2, 0); chip.Parent = rig.model
		rig.chips[ci] = chip
	end
	rig.chipBase = slot + Vector3.new(-3.4, 2.2, 0)
	npcAxe(rig)
	d.helperNpc = rig
	helperRigCount = helperRigCount + 1
	table.insert(anim.npcs, rig)
end

---------------------------------------------------------------- tree state / fall
local function setTreeGolden(tree, golden)
	tree.golden = golden
	for _, c in ipairs(tree.canopies) do
		if golden then
			c.Color = Color3.fromRGB(255, 205, 70)
			c.Material = Enum.Material.Neon
		else
			c.Color = tree.baseColors[c]
			c.Material = Enum.Material.Grass
		end
	end
end
local function setTreeAlive(tree, alive)
	tree.alive = alive
	tree.falling = false
	tree.hp = tree.maxHp
	if tree.golden then setTreeGolden(tree, false) end
	for _, p in ipairs(tree.parts) do
		p.Transparency = alive and 0 or 1
		p.CanQuery = alive
		if alive then
			p.CFrame = tree.baseCFs[p]
			if tree.canopySizes[p] then p.Size = tree.canopySizes[p] end
		end
	end
	-- trunk collision only while alive (parts[1] is the trunk)
	tree.parts[1].CanCollide = alive
	tree.stump.Transparency = alive and 1 or 0
	tree.stump.CanCollide = not alive
	tree.stumpTop.Transparency = alive and 1 or 0
	if tree.stumpRings then
		for _, ring in ipairs(tree.stumpRings) do ring.Transparency = alive and 1 or 0 end
	end
	if tree.notch then tree.notch.Transparency = 1 end
	if tree.arrow then tree.arrow.Transparency = 1 end
	tree.fallDir = nil
	tree.hpGui.Enabled = false
	if alive and tree.leaves then tree.leaves:Emit(16) end
end
local function shakeTree(tree)
	local tilt = CFrame.Angles(math.rad(rng:NextNumber(-2.4, 2.4)), 0, math.rad(rng:NextNumber(-2.4, 2.4)))
	local pivot = tree.pos
	for _, p in ipairs(tree.parts) do
		p.CFrame = CFrame.new(pivot) * tilt * CFrame.new(-pivot) * tree.baseCFs[p]
	end
	task.spawn(function()
		task.wait(0.13)
		if tree.alive and not tree.falling then
			for _, p in ipairs(tree.parts) do p.CFrame = tree.baseCFs[p] end
		end
	end)
	if tree.chips then tree.chips:Emit(12) end
	local frac = math.clamp(tree.hp / tree.maxHp, 0.38, 1)
	for _, c in ipairs(tree.canopies) do
		c.Size = tree.canopySizes[c] * (0.55 + 0.45 * frac)
	end
	tree.hpGui.Enabled = tree.hp < tree.maxHp
	tree.hpLabel.Text = tree.variant.name .. "  " .. math.max(tree.hp, 0) .. "/" .. tree.maxHp
	if tree.hpFill then
		local hf = math.clamp(tree.hp / tree.maxHp, 0, 1)
		tree.hpFill.Size = UDim2.fromScale(math.max(hf, 0.04), 1)
		tree.hpFill.BackgroundColor3 = hf > 0.55 and Color3.fromRGB(72, 205, 96)
			or hf > 0.28 and Color3.fromRGB(255, 190, 60) or Color3.fromRGB(255, 92, 72)
	end
end
local function fellTreeVisual(tree, awayFrom, fallDir)
	tree.falling = true
	if tree.notch then tree.notch.Transparency = 1 end
	if tree.arrow then tree.arrow.Transparency = 1 end
	-- anchored tween must never shove players: trunk collision off at once
	tree.parts[1].CanCollide = false
	tree.parts[1].CanQuery = false
	if tree.leaves then tree.leaves:Emit(30) end
	if tree.chips then tree.chips:Emit(18) end
	local dir
	if fallDir and Vector3.new(fallDir.X, 0, fallDir.Z).Magnitude > 0.1 then
		dir = Vector3.new(fallDir.X, 0, fallDir.Z) -- aimed notch: falls your way
	else
		dir = tree.pos - (awayFrom or (tree.pos + Vector3.new(0, 0, 1)))
		dir = Vector3.new(dir.X, 0, dir.Z)
	end
	if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
	dir = dir.Unit
	-- fall axis: horizontal, perpendicular to fall direction
	local yaw = math.atan2(dir.X, dir.Z)
	task.spawn(function()
		local start = os.clock()
		local dur = 0.85 + tree.scale * 0.35 -- giants fall slower/heavier
		while os.clock() - start < dur do
			local t = (os.clock() - start) / dur
			local ease = t * t * (3 - 2 * t)
			local tilt = ease * math.rad(86)
			local bounce = (t > 0.82) and math.sin((t - 0.82) / 0.18 * math.pi) * math.rad(3.5) or 0
			local rot = CFrame.Angles(0, yaw, 0) * CFrame.Angles(tilt - bounce, 0, 0) * CFrame.Angles(0, -yaw, 0)
			for _, p in ipairs(tree.parts) do
				p.CFrame = CFrame.new(tree.pos) * rot * CFrame.new(-tree.pos) * tree.baseCFs[p]
				if t > 0.72 then p.Transparency = (t - 0.72) / 0.28 end
			end
			task.wait(0.03)
		end
		setTreeAlive(tree, false)
	end)
end

-- One chop hit (auto-chop fallback + timed manual swing share felling,
-- rewards, combo). dmgMult: 1 auto, 1.5 good swing, 2.2 notch crit.
-- fallDir: manual swings aim the fall with player facing.
local function updateNotch(tree, fromPos, fallDir)
	if not tree.notch then return end
	local dir = fallDir
	if not dir or Vector3.new(dir.X, 0, dir.Z).Magnitude < 0.1 then
		dir = tree.pos - fromPos
		dir = Vector3.new(dir.X, 0, dir.Z)
		if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
	end
	dir = dir.Unit
	tree.fallDir = dir
	local frac = 1 - math.clamp(tree.hp / tree.maxHp, 0, 1)
	local depth = 0.45 + frac * 0.85
	tree.notch.Transparency = tree.hp > 0 and 0 or 1
	tree.notch.Size = Vector3.new(1.5 * tree.scale, 1.15 * tree.scale, 1.7 * tree.scale * depth)
	local notchPos = tree.pos - dir * (tree.trunkR * 0.82) + Vector3.new(0, 2.6, 0)
	tree.notch.CFrame = CFrame.lookAt(notchPos, notchPos + dir) * CFrame.Angles(0, math.rad(180), 0)
	tree.arrow.Transparency = tree.hp > 0 and 0.18 or 1
	local arrowPos = tree.pos + dir * (tree.trunkR + 3.4) + Vector3.new(0, 0.72, 0)
	tree.arrow.CFrame = CFrame.lookAt(arrowPos, arrowPos + dir) * CFrame.Angles(0, math.rad(180), 0)
end
local function chopHit(player, d, best, pos, now, dmgMult, fallDir, critLabel)
	d.lastChop = now
	d.lastWorkAt = now
	d.workingUntil = now + 0.85
	d.workPos = best.pos + Vector3.new(0, 3.2, 0)
	best.hp = best.hp - math.max(0.5, axeOf(d) * dmgMult) -- float hp: crit > clean at every axe level
	shakeTree(best)
	updateNotch(best, pos, fallDir)
	if critLabel then
		toast(player, critLabel)
		if string.find(critLabel, "CRIT") then d.counters.crits = (d.counters.crits or 0) + 1 end
	end
	fx(player, (critLabel and string.find(critLabel, "CRIT")) and "golden" or "work", 0, best.pos + Vector3.new(0, 3.2, 0))
	if best.hp <= 0 then
		local room = capOf(d) - d.carry
		local gained = math.min(best.area.logs, room)
		local wasGoldenTree = best.golden
		local golden = wasGoldenTree or (rng:NextNumber() < d.upgrades.luck * 0.01)
		d.combo = d.combo + 1
		d.comboAt = now
		if d.combo > d.counters.comboBest then d.counters.comboBest = d.combo end
		local isBonus = best.area.id == bonusArea
		local eventMult = (grove.active and not golden) and 1.5 or 1
		local val = math.floor(gained * best.area.logValue
			* (1 + 0.04 * d.upgrades.axe) -- W3: clean cuts; axe damage plateaus at ceil(hp/dmg), value doesn't
			* (golden and 10 or 1) * eventMult * comboMultOf(d)
			* prestigeMultOf(d) * (isBonus and 2 or 1) + 0.5)
		d.carry = d.carry + gained
		d.carryValue = d.carryValue + val
		d.counters.felled = d.counters.felled + 1
		if best.area.id == "oak" then d.counters.oakFelled = d.counters.oakFelled + 1 end
		if best.area.id == "redwood" then d.counters.redwoodFelled = d.counters.redwoodFelled + 1 end
		if golden then d.counters.golden = d.counters.golden + 1 end
		local isNewWood = not d.collection[best.variant.name]
		d.collection[best.variant.name] = (d.collection[best.variant.name] or 0) + 1
		addXp(player, gained * 2)
		if wasGoldenTree and goldenTree == best then goldenTree = nil end
		fellTreeVisual(best, pos, fallDir or best.fallDir)
		best.alive = false
		best.respawnAt = now + rng:NextNumber(best.area.regrowMin, best.area.regrowMax)
		fx(player, golden and "golden" or "work", val, best.pos + Vector3.new(0, 4.5, 0))
		if golden then
			banner(player, "GOLDEN TIMBER!", "+" .. gained .. " " .. best.variant.name
				.. " logs (10x value)")
			toast(player, "Golden timber! +" .. gained .. " logs (10x value)")
		elseif isBonus or d.combo >= 5 or d.carry >= capOf(d) then
			-- popup already shows +N every tree; toast only milestones
			toast(player, "+" .. gained .. " " .. best.variant.name .. " logs"
				.. (isBonus and " (BONUS x2)" or "")
				.. (d.combo >= 5 and (" · streak " .. d.combo) or ""))
		end
		if isNewWood then
			toast(player, "New wood collected: " .. best.variant.name
				.. " (" .. speciesCount(d) .. "/" .. WOOD_TOTAL .. ")")
		end
		if gained < best.area.logs then
			toast(player, "Only " .. gained .. " of " .. best.area.logs
				.. " logs fit - upgrade Log Capacity!")
		end
		if d.combo == 10 or d.combo == 25 or d.combo == 50 then
			banner(player, d.combo .. " TREE STREAK!",
				"Combo value x" .. string.format("%.1f", comboMultOf(d)))
		end
		if d.carry >= capOf(d) then
			toast(player, "Full of logs! Sell at the Sawmill (west).")
		end
		npcReact(pos, golden and "cheer" or "clap", golden)
		-- round 6: contract + seasonal (golden 3 / redwood 2 / oak 1 /
		-- pine 1 festival point) + shared golden-tree crew bonus
		R6.progress(player, 1, golden and 3
			or (best.area.id == "redwood" and 2 or 1))
		if golden then
			R6.sharedEvent(player, "golden timber", math.floor(val * 0.5))
		end
		checkProgress(player)
		sendState(player)
	else
		if best.hp <= axeOf(d) * 1.5 and not critLabel then
			toast(player, "One more hit - it falls the way you're facing (gold arrow)")
		end
		sendState(player)
	end
end

---------------------------------------------------------------- actions
-- Round 5 retention actions. Prestige never touches any of this state.
local function payRetention(player, d, amount)
	d.coins = d.coins + amount
	d.lifetime = d.lifetime + amount
	checkProgress(player)
end
local function tryClaimDaily(player)
	local d = dataByPlayer[player]
	if not d then return end
	local today = todayIndex()
	if d.dailyLastDay == today then
		toast(player, "Daily reward already claimed - come back tomorrow!")
		sendState(player)
		return
	end
	local _, streak, reward = dailyInfo(d)
	d.dailyStreak = streak
	d.dailyLastDay = today
	payRetention(player, d, reward)
	banner(player, "DAILY REWARD!", "Day " .. streak .. " streak: +" .. reward .. " coins")
	toast(player, "Daily reward claimed: +" .. reward .. " coins (streak " .. streak .. ")")
	sendState(player)
	save(player, true) -- save soon: a claimed day must not be re-claimable
end
local function tryRedeemCode(player, arg)
	local d = dataByPlayer[player]
	if not d then return end
	if type(arg) ~= "string" then
		toast(player, "Enter a code first!")
		return
	end
	local now = os.clock()
	if (d.codeFails or 0) > 10 then return end -- session lockout, silent
	if now - (d.codeLastAt or -100) < 2 then
		toast(player, "Slow down - wait a moment between codes.")
		return
	end
	d.codeLastAt = now
	local code = string.upper(string.match(arg, "^%s*(.-)%s*$") or "")
	if #code < 3 or #code > 24 then
		d.codeFails = (d.codeFails or 0) + 1
		toast(player, "That code doesn't look right.")
		return
	end
	if d.redeemedCodes[code] then
		toast(player, "You already redeemed that code!")
		return
	end
	local reward = CODES[code]
	if not reward then
		d.codeFails = (d.codeFails or 0) + 1
		toast(player, "Unknown code.")
		return
	end
	d.redeemedCodes[code] = true
	payRetention(player, d, reward)
	banner(player, "CODE REDEEMED!", "+" .. reward .. " coins")
	toast(player, "Code redeemed: +" .. reward .. " coins")
	sendState(player)
	save(player, true)
end
local function checkMilestones(player, d)
	local secs = math.floor(d.playFloat or 0)
	for _, m in ipairs(MILESTONES) do
		local key = tostring(m.at)
		if secs >= m.at and not d.playMilestones[key] then
			d.playMilestones[key] = true
			payRetention(player, d, m.reward)
			banner(player, "PLAYTIME REWARD!",
				math.floor(m.at / 60) .. " minutes played: +" .. m.reward .. " coins")
			toast(player, "Playtime milestone: +" .. m.reward .. " coins")
			sendState(player)
		end
	end
end

-- Hold-E gate unlock prompts (Bobby standard: hold-type = hold E).
for _, gp in ipairs(gatePrompts) do
	if gp.prompt.Triggered then gp.prompt.Triggered:Connect(function(player)
		local d = dataByPlayer[player]; if not d then return end
		-- W2 gate spam guard: one gate toast per 2.5s (hold-E mashing)
		if os.clock() - (d.lastGateToastAt or -10) < 2.5 then return end
		d.lastGateToastAt = os.clock()
		local area = gp.area
		if d.unlocked[area.id] then toast(player, area.name .. " already unlocked - walk through!"); return end
		if area.id == "redwood" and not d.unlocked.oak then toast(player, "Unlock Oak Grove first"); return end
		if d.coins < area.cost then toast(player, "Need " .. area.cost .. " coins to unlock " .. area.name .. " (you have " .. d.coins .. ")"); return end
		d.coins = d.coins - area.cost; d.unlocked[area.id] = true
		d.counters.unlocks = d.counters.unlocks + 1 -- R3 fix: gate path skipped this
		banner(player, "UNLOCKED!", area.name .. " is open - bigger trees, bigger pay")
		toast(player, area.name .. " unlocked!"); checkProgress(player); sendState(player)
	end) end
end

-- No generic throttle: buys/unlocks/hire/prestige are coin- and state-
-- validated server-side; failure paths toast so players learn why.

---------------------------------------------------------------- driveable truck logic (round 5)
-- Kinematic arcade driving (PW pattern). Bounds x[-148, gateLimit] by
-- driver unlock (Pine 0 / Oak 106 / Redwood 212) so the truck can never
-- bypass a gate; z[-68,68] inside the hedges. Overlap query stops on
-- trees/mill/hedges/gates/NPCs/deer; ground/path/planks pass under.
-- Sell-on-pad works while driving; swing/slice/auto-chop do not.
do
	local MAX_F, MAX_R = 34, 13 -- studs/s (~23 mph: the redwood run is the point)
	local ACCEL, BRAKE, REV_ACCEL, DRAG, TURN = 20, 34, 12, 7, 1.05
	local function gateLimitOf(d)
		if d and d.unlocked and d.unlocked.redwood then return 212 end
		if d and d.unlocked and d.unlocked.oak then return 106 end
		return 0
	end
	VEH.gateLimitOf = gateLimitOf
	local function applyTransform()
		local origin = CFrame.new(VEH.pos) * CFrame.Angles(0, VEH.yaw, 0)
		for _, rec in ipairs(VEH.parts) do
			if rec.p.Parent then
				if rec.kind == "fwheel" or rec.kind == "rwheel" then
					rec.p.CFrame = origin * CFrame.new(rec.center)
						* CFrame.Angles(0, rec.kind == "fwheel" and VEH.steerVis or 0, 0)
						* CFrame.Angles(VEH.spin, 0, 0)
						* CFrame.new(-rec.center) * rec.localCF
				elseif rec.kind == "swheel" then
					rec.p.CFrame = origin * CFrame.new(rec.center)
						* CFrame.Angles(0, 0, -VEH.steerVis * 2.2)
						* CFrame.new(-rec.center) * rec.localCF
				else
					rec.p.CFrame = origin * rec.localCF
				end
				if rec.kind == "beacon" then
					rec.p.Transparency = VEH.driver
						and (math.sin(os.clock() * 7) > 0 and 0.05 or 0.55) or 0.35
				end
			end
		end
		local driver = VEH.driver
		local root = driver and hrpOf(driver)
		if root then
			root.CFrame = origin * CFrame.new(-1.45, 5.9, 3.2) * CFrame.Angles(0, math.pi, 0)
		end
		-- round 6 passenger seat (right cab seat, facing forward)
		local proot = VEH.passenger and hrpOf(VEH.passenger)
		if proot then
			proot.CFrame = origin * CFrame.new(1.45, 5.9, 3.2) * CFrame.Angles(0, math.pi, 0)
		end
	end
	VEH.applyTransform = applyTransform
	local function blockedAt(pos, yaw, sizeOverride)
		local ok, parts = pcall(function()
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local excl = { VEH.model }
			if VEH.driver and VEH.driver.Character then
				table.insert(excl, VEH.driver.Character)
			end
			if VEH.passenger and VEH.passenger.Character then
				table.insert(excl, VEH.passenger.Character)
			end
			params.FilterDescendantsInstances = excl
			pcall(function() params.RespectCanCollide = true end)
			local cf = CFrame.new(pos.X, 3.2, pos.Z) * CFrame.Angles(0, yaw, 0)
			return Workspace:GetPartBoundsInBox(cf,
				sizeOverride or Vector3.new(7.0, 6.5, 17.4), params)
		end)
		if not ok or type(parts) ~= "table" then return false end
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and (part.Transparency or 0) < 0.55 then
				local top = part.Position.Y + part.Size.Y / 2
				local bottom = part.Position.Y - part.Size.Y / 2
				if top > 1.7 and bottom < 8.4 then
					if part.CanCollide then return true end
					local node, depth = part.Parent, 0
					while node and depth < 4 do
						local nm = node.Name or ""
						if string.sub(nm, 1, 4) == "NPC_" or nm == "Deer" then return true end
						node, depth = node.Parent, depth + 1
					end
				end
			end
		end
		return false
	end
	VEH.blockedAt = blockedAt
	local function promptText()
		for _, gp in ipairs(VEH.prompts) do
			gp.ActionText = "Sell on foot"
			gp.ObjectText = "Log truck - parked decoration, not driveable"
		end
	end
	function VEH.stateFor(player)
		return { x = VEH.pos.X, z = VEH.pos.Z, kind = "truck",
			driving = false, riding = false, -- Jan 1: parked decoration
			driverName = nil, passengerName = nil, speed = 0 }
	end
	function VEH.enter(player)
		do return false end -- Jan 1: log truck is parked decoration, never driveable
		if VEH.driver == player or VEH.passenger == player then return false end
		if VEH.driver then return VEH.enterPassenger(player) end
		local d = dataByPlayer[player]
		local root = hrpOf(player)
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not d or not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - VEH.pos).Magnitude > 17 then
			toast(player, "Get to the log truck on the road first.")
			return false
		end
		if VEH.pos.X > gateLimitOf(d) + 1 then
			toast(player, "The truck is past a gate you haven't unlocked yet.")
			return false
		end
		if math.abs(VEH.speed) > 2 then
			toast(player, "Let the truck settle first.")
			return false
		end
		VEH.driver = player
		VEH.emptySince = nil
		VEH.throttle, VEH.steer, VEH.brake = 0, 0, false
		VEH.lastInputAt = os.clock()
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			VEH.diedConn = hum.Died:Connect(function() VEH.exit(player, false, true) end)
		end
		promptText()
		applyTransform()
		toast(player, "Driving! W/S gas + reverse, A/D steer, Space brake. "
			.. "Drive onto the sell pad to sell. Hold E / EXIT to get out.")
		sendState(player)
		return true
	end
	function VEH.exit(player, place, force)
		if VEH.driver ~= player then return false end
		if not force and math.abs(VEH.speed) > 5 then
			toast(player, "Brake to a stop first (S / Space), then get out.")
			return false
		end
		local d = dataByPlayer[player]
		local root = hrpOf(player)
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local spot = nil
		if place and root and hum and hum.Health > 0 then
			local limit = gateLimitOf(d)
			local fwd = Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw))
			local side = Vector3.new(fwd.Z, 0, -fwd.X)
			local cands = {
				VEH.pos + side * 6.2 + fwd * 3.5,
				VEH.pos - side * 6.2 + fwd * 3.5,
				VEH.pos + side * 6.2 - fwd * 3.5,
				VEH.pos - side * 6.2 - fwd * 3.5,
				VEH.pos - fwd * 11,
				VEH.pos + fwd * 11.5,
			}
			for _, c in ipairs(cands) do
				if c.X >= -150 and c.X <= limit + 2 and c.Z >= -70 and c.Z <= 70
					and not blockedAt(Vector3.new(c.X, 0, c.Z), 0, Vector3.new(2.6, 6.5, 2.6)) then
					spot = Vector3.new(c.X, 3.2, c.Z)
					break
				end
			end
			if not spot and not force then
				toast(player, "No room to get out here - roll somewhere clearer.")
				return false
			end
		end
		VEH.driver = nil
		if not VEH.passenger then VEH.emptySince = os.clock() end
		VEH.throttle, VEH.steer, VEH.brake = 0, 0, false
		if VEH.diedConn then
			pcall(function() VEH.diedConn:Disconnect() end)
			VEH.diedConn = nil
		end
		promptText()
		if root then root.Anchored = false end
		if hum then
			pcall(function() hum.Sit = false end)
			pcall(function() hum.AutoRotate = true end)
		end
		applySpeed(player)
		if spot and root then
			root.CFrame = CFrame.lookAt(spot, spot + Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw)))
			pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
			pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		end
		applyTransform()
		sendState(player)
		return true
	end
	-- Round 6 passenger seat. Gate rule: passenger must have unlocked
	-- wherever the truck is, and step() clamps to the LOWER of driver/
	-- passenger unlock, so riding can never bypass a gate.
	function VEH.enterPassenger(player)
		do return false end -- Jan 1: no passenger seat, decoration only
		if not CONFIG.passengerEnabled then
			toast(player, VEH.driver and (VEH.driver.Name .. " is driving the log truck.")
				or "Passenger seat is off.")
			return false
		end
		if VEH.passenger then
			toast(player, "Passenger seat taken by " .. VEH.passenger.Name .. ".")
			return false
		end
		local d = dataByPlayer[player]
		local root = hrpOf(player)
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not d or not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - VEH.pos).Magnitude > 17 then
			toast(player, "Get to the log truck on the road first.")
			return false
		end
		if VEH.pos.X > gateLimitOf(d) + 1 then
			toast(player, "The truck is past a gate you haven't unlocked yet.")
			return false
		end
		if math.abs(VEH.speed) > 2 then
			toast(player, "Let the truck settle first.")
			return false
		end
		VEH.passenger = player
		VEH.emptySince = nil
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		if hum.Died then
			VEH.passDiedConn = hum.Died:Connect(function()
				VEH.exitPassenger(player, false, true)
			end)
		end
		promptText(); applyTransform()
		toast(player, "Riding shotgun! Sell pad sells your logs too. Hold E / EXIT to get out.")
		if VEH.driver then toast(VEH.driver, player.Name .. " hopped in.") end
		sendState(player)
		return true
	end
	function VEH.exitPassenger(player, place, force)
		if VEH.passenger ~= player then return false end
		if not force and math.abs(VEH.speed) > 5 then
			toast(player, "Brake to a stop first, then get out.")
			return false
		end
		local d = dataByPlayer[player]
		local root = hrpOf(player)
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local spot = nil
		if place and root and hum and hum.Health > 0 then
			local limit = gateLimitOf(d)
			local fwd = Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw))
			local side = Vector3.new(fwd.Z, 0, -fwd.X)
			for _, c in ipairs({
				VEH.pos + side * 6.2 + fwd * 3.5, VEH.pos - side * 6.2 + fwd * 3.5,
				VEH.pos + side * 6.2 - fwd * 3.5, VEH.pos - side * 6.2 - fwd * 3.5,
				VEH.pos - fwd * 11, VEH.pos + fwd * 11.5,
			}) do
				if c.X >= -150 and c.X <= limit + 2 and c.Z >= -70 and c.Z <= 70
					and not blockedAt(Vector3.new(c.X, 0, c.Z), 0, Vector3.new(2.6, 6.5, 2.6)) then
					spot = Vector3.new(c.X, 3.2, c.Z); break
				end
			end
			if not spot and not force then
				toast(player, "No room to get out here - roll somewhere clearer.")
				return false
			end
		end
		VEH.passenger = nil
		if not VEH.driver then VEH.emptySince = os.clock() end
		if VEH.passDiedConn then
			pcall(function() VEH.passDiedConn:Disconnect() end)
			VEH.passDiedConn = nil
		end
		promptText()
		if root then root.Anchored = false end
		if hum then
			pcall(function() hum.Sit = false end)
			pcall(function() hum.AutoRotate = true end)
		end
		applySpeed(player)
		if spot and root then
			root.CFrame = CFrame.lookAt(spot, spot + Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw)))
			pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		end
		applyTransform(); sendState(player)
		return true
	end
	function VEH.toggle(player)
		do return end -- Jan 1: log truck never driveable
		if VEH.driver == player then VEH.exit(player, true, false)
		elseif VEH.passenger == player then VEH.exitPassenger(player, true, false)
		else VEH.enter(player) end
	end
	for _, gp in ipairs(VEH.prompts) do
		if gp.Triggered then gp.Triggered:Connect(function(player) VEH.toggle(player) end) end
	end
	local function step(dt)
		-- round 6: passenger validity + auto-return (flag OFF default;
		-- never with anyone aboard)
		if VEH.passenger then
			local phum = VEH.passenger.Character
				and VEH.passenger.Character:FindFirstChildOfClass("Humanoid")
			if not phum or phum.Health <= 0 then
				VEH.exitPassenger(VEH.passenger, false, true)
			end
		end
		if not VEH.driver and not VEH.passenger and VEH.emptySince
			and (CONFIG.autoReturnEnabled
				or Workspace:GetAttribute("AutoReturnEnabled") == true) then
			local secs = tonumber(Workspace:GetAttribute("AutoReturnSeconds"))
				or CONFIG.autoReturnSeconds
			secs = math.clamp(secs, 1, 3600)
			if os.clock() - VEH.emptySince >= secs
				and (VEH.pos - VEH.home).Magnitude > 2 then
				VEH.pos, VEH.yaw, VEH.speed = VEH.home, VEH.homeYaw, 0
				VEH.emptySince = nil
				promptText(); applyTransform()
			end
		end
		if VEH.driver then
			local root = hrpOf(VEH.driver)
			local hum = VEH.driver.Character
				and VEH.driver.Character:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				VEH.exit(VEH.driver, false, true)
				return
			end
			if os.clock() - VEH.lastInputAt > 0.7 then
				VEH.throttle, VEH.steer, VEH.brake = 0, 0, false -- input died: coast
			end
		else
			VEH.throttle, VEH.steer, VEH.brake = 0, 0, false
		end
		if VEH.brake then
			local dec = BRAKE * dt
			VEH.speed = VEH.speed > 0 and math.max(0, VEH.speed - dec)
				or math.min(0, VEH.speed + dec)
		elseif VEH.throttle > 0 then
			local rate = VEH.speed < 0 and BRAKE or ACCEL
			VEH.speed = math.min(MAX_F, VEH.speed + rate * VEH.throttle * dt)
		elseif VEH.throttle < 0 then
			if VEH.speed > 0.5 then
				VEH.speed = math.max(0, VEH.speed - BRAKE * -VEH.throttle * dt)
			else
				VEH.speed = math.max(-MAX_R, VEH.speed + REV_ACCEL * VEH.throttle * dt)
			end
		else
			local dec = DRAG * dt
			VEH.speed = VEH.speed > 0 and math.max(0, VEH.speed - dec)
				or math.min(0, VEH.speed + dec)
			if math.abs(VEH.speed) < 0.15 then VEH.speed = 0 end
		end
		local steerTarget = VEH.steer * 0.55
		VEH.steerVis = VEH.steerVis + (steerTarget - VEH.steerVis) * math.clamp(dt * 7, 0, 1)
		if VEH.speed ~= 0 then
			local limit = VEH.driver and gateLimitOf(dataByPlayer[VEH.driver]) or 212
			if VEH.passenger then -- passenger unlock clamps too (no gate bypass)
				limit = math.min(limit, gateLimitOf(dataByPlayer[VEH.passenger]))
			end
			local effSteer = VEH.steerVis / 0.55
			local turnFactor = math.clamp(math.abs(VEH.speed) / 14, 0, 1)
				* (1 - 0.3 * math.clamp(math.abs(VEH.speed) / MAX_F, 0, 1))
			local yawDelta = -effSteer * TURN * turnFactor
				* (VEH.speed >= 0 and 1 or -1) * dt
			local candYaw = VEH.yaw + yawDelta
			local fwd = Vector3.new(math.sin(candYaw), 0, math.cos(candYaw))
			local candPos = VEH.pos + fwd * (VEH.speed * dt)
			local hx = math.abs(math.sin(candYaw)) * 8.8 + math.abs(math.cos(candYaw)) * 3.8
			local hz = math.abs(math.cos(candYaw)) * 8.8 + math.abs(math.sin(candYaw)) * 3.8
			candPos = Vector3.new(
				math.clamp(candPos.X, -148 + hx, limit - hx), 0,
				math.clamp(candPos.Z, -68 + hz, 68 - hz))
			if not blockedAt(VEH.pos, VEH.yaw) and blockedAt(candPos, candYaw) then
				local fwdOld = Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw))
				local slidePos = VEH.pos + fwdOld * (VEH.speed * dt)
				slidePos = Vector3.new(
					math.clamp(slidePos.X, -144, limit - 4), 0,
					math.clamp(slidePos.Z, -64, 64))
				if not blockedAt(slidePos, VEH.yaw) then
					candPos, candYaw = slidePos, VEH.yaw
				elseif not blockedAt(VEH.pos, candYaw) then
					candPos = VEH.pos
					VEH.speed = VEH.speed * 0.55
				else
					candPos, candYaw = VEH.pos, VEH.yaw
					VEH.speed = 0
					if VEH.driver and os.clock() - VEH.blockedToastAt > 4 then
						VEH.blockedToastAt = os.clock()
						toast(VEH.driver, "Blocked! Reverse (S) and steer clear.")
					end
				end
			end
			VEH.pos, VEH.yaw = candPos, candYaw
		end
		VEH.spin = VEH.spin + VEH.speed * dt / 1.62
		if VEH.driver or VEH.speed ~= 0 then applyTransform() end
		if VEH.driver or VEH.passenger then
			VEH.stateAcc = VEH.stateAcc + dt
			if VEH.stateAcc >= 0.5 then
				VEH.stateAcc = 0
				if VEH.driver then sendState(VEH.driver) end
				if VEH.passenger then sendState(VEH.passenger) end
			end
		end
	end
	local RunService = game:GetService("RunService")
	RunService.Heartbeat:Connect(function(dt)
		dt = tonumber(dt) or 0.016
		if dt <= 0 then dt = 0.016 end
		if dt > 0.25 then dt = 0.25 end
		local steps = math.max(1, math.ceil(dt / 0.034)) -- no tunnelling on lag spikes
		local sub = dt / steps
		for _ = 1, steps do step(sub) end
	end)
	DriveInput.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		do return end -- Jan 1: no driving input, ever (remote kept for client load)
		if VEH.passenger == player then -- passenger: EXIT only, no hijack
			if action == "exit" then VEH.exitPassenger(player, true, false) end
			return
		end
		if VEH.driver ~= player then return end
		if action == "exit" then VEH.exit(player, true, false) return end
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not throttle or throttle ~= throttle then throttle = 0 end
		if not steer or steer ~= steer then steer = 0 end
		VEH.throttle = math.clamp(throttle, -1, 1)
		VEH.steer = math.clamp(steer, -1, 1)
		VEH.brake = brake == true
		VEH.lastInputAt = os.clock()
	end)
	applyTransform()
end

Action.OnServerEvent:Connect(function(player, action, arg)
	local d = dataByPlayer[player]
	if not d then -- self-heal a missed join (client retries claimQuest)
		if action == "claimQuest" and R6.onPlayerAdded then task.spawn(R6.onPlayerAdded, player) end
		return
	end
	if type(action) ~= "string" then return end
	-- remote spam guard: legit clicks are never this fast; silent drop
	if os.clock() - (d.lastActionAt or 0) < 0.12 then return end
	d.lastActionAt = os.clock()
	if action == "settings" then -- W3/W4/R8 persisted toggles + enums (whitelist)
		if type(arg) == "table" and arg.key == "textScale"
			and (arg.value == "Normal" or arg.value == "Large" or arg.value == "XLarge") then
			d.settings.textScale = arg.value
			sendState(player)
		elseif type(arg) == "table" and arg.key == "promptKey"
			and (arg.value == "E" or arg.value == "F" or arg.value == "G") then
			d.settings.promptKey = arg.value
			sendState(player)
		elseif type(arg) == "table" and arg.key == "detail"
			and (arg.value == "High" or arg.value == "Balanced" or arg.value == "Low") then
			d.settings.detail = arg.value
			sendState(player)
		elseif type(arg) == "table" and type(arg.value) == "boolean"
			and type(arg.key) == "string" and arg.key ~= "detail"
			and arg.key ~= "textScale" and arg.key ~= "promptKey"
			and d.settings[arg.key] ~= nil then -- Round 4: settings[NaN] throws
			d.settings[arg.key] = arg.value
			sendState(player)
		end
		return
	end
	if action == "soundSettings" then
		if type(arg) == "table" then
			if type(arg.volume) == "number" and arg.volume == arg.volume then
				d.soundVolume = math.clamp(math.floor(arg.volume), 0, 100)
			end
			if type(arg.muted) == "boolean" then d.soundMuted = arg.muted end
			sendState(player)
		end
		return
	end
	if action == "claimQuest" then
		checkProgress(player)
		sendState(player)
		return
	end
	if R6.action(player, action, arg) then return end -- round 6 crew alpha
	if action == "swing" then
		if VEH.driver == player or VEH.passenger == player then toast(player, "Park and get out to swing (hold E)") return end
		-- timed swing at the notch: client needle 0..1, centre = crit.
		-- Server validates range/cooldown/unlock; fall follows facing.
		local nowS = os.clock()
		if nowS - (d.lastSwingAt or 0) < math.max(0.30, 0.42 - 0.012 * d.upgrades.axe) then return end -- W3: every axe level pays (damage plateaus at ceil)
		local root = hrpOf(player)
		if not root then return end
		local humS = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not humS or humS.Health <= 0 then return end
		if d.carry >= capOf(d) then
			if nowS - (d.lastFullToastAt or -10) >= 2.5 then
				d.lastFullToastAt = nowS
				toast(player, "Full of logs! Sell at the Sawmill (west).")
			end
			return
		end
		local pos = root.Position
		if pos.Y > 14 then return end
		local best, bestDist = nil, (CHOP_RADIUS + 2) * (CHOP_RADIUS + 2)
		for _, tree in ipairs(trees) do
			if tree.alive and not tree.falling and d.unlocked[tree.area.id] then
				local tdx, tdz = tree.pos.X - pos.X, tree.pos.Z - pos.Z
				local dist = tdx * tdx + tdz * tdz
				if dist < bestDist then bestDist = dist; best = tree end
			end
		end
		if not best then
			if nowS - (d.lastSwingToastAt or -10) >= 2.5 then
				d.lastSwingToastAt = nowS
				toast(player, "Stand by a tree and swing at the notch!")
			end
			return
		end
		d.lastSwingAt = nowS
		local timing = (type(arg) == "number" and arg == arg) and math.clamp(arg, 0, 1) or 0
		local distC = math.abs(timing - 0.5)
		local mult, label = 1, nil
		-- W2 swing-zone escalation: clean/crit streaks speed the client
		-- needle (state.swingStreak); a plain swing resets the streak.
		if distC <= 0.17 then
			d.swingStreak = (d.swingStreak or 0) + 1
		else
			if (d.swingStreak or 0) >= 4 then
				toast(player, "Swing streak ended at " .. d.swingStreak)
			end
			d.swingStreak = 0
		end
		if distC <= 0.07 then mult, label = 2.2, "NOTCH CRIT! x2.2 damage"
			.. ((d.swingStreak or 0) >= 3 and (" · streak x" .. d.swingStreak) or "")
		elseif distC <= 0.17 then mult, label = 1.5, "Clean swing! x1.5 damage"
			.. ((d.swingStreak or 0) >= 3 and (" · streak x" .. d.swingStreak) or "") end
		local look = root.CFrame.LookVector
		local fallDir = Vector3.new(look.X, 0, look.Z)
		if fallDir.Magnitude < 0.1 then fallDir = nil else fallDir = fallDir.Unit end
		chopHit(player, d, best, pos, nowS, mult, fallDir, label)
	elseif action == "slice" then
		if VEH.driver == player or VEH.passenger == player then VEH.driver, VEH.passenger = nil, nil end -- Jan 1: truck parked, slice/sell on foot
		-- sawmill slicing drag: quality 0..1 -> up to mill cap on the next sell.: quality 0..1 -> up to +20% on the next sell.
		local nowS = os.clock()
		if nowS - (d.lastSliceAt or 0) < 3 then
			if nowS - (d.lastSliceToastAt or -10) >= 2.5 then
				d.lastSliceToastAt = nowS
				toast(player, "Blade is resetting - one moment")
			end
			return
		end
		local root = hrpOf(player)
		if not root then return end
		local humL = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not humL or humL.Health <= 0 then return end
		if d.carry <= 0 then toast(player, "Chop some logs first, then slice them here") return end
		local dx, dz = root.Position.X - SELL_POS.X, root.Position.Z - SELL_POS.Z
		if dx * dx + dz * dz > 34 * 34 then
			toast(player, "Slice at the sawmill blade for a bonus!")
			return
		end
		d.lastSliceAt = nowS
		local quality = (type(arg) == "number" and arg == arg) and math.clamp(arg, 0, 1) or 0
		d.sliceBonus = quality * millCapOf(d) -- R5 Sawmill Line scales cap
		d.sliceBonusAt = nowS
		d.counters.slices = (d.counters.slices or 0) + 1
		if millSawdust then millSawdust:Emit(36) end
		fx(player, quality > 0.8 and "golden" or "work", 0, Vector3.new(-102.5, 6.5, -13))
		npcReact(root.Position, quality > 0.8 and "cheer" or "clap", quality > 0.92)
		checkProgress(player)
		if not d.hints.slice then d.hints.slice = true
			toast(player, string.format("Slicing adds up to +%.1f%% - now step on the sell pad", millCapOf(d) * 100)) end -- W3 once-only
		toast(player, string.format(quality > 0.8 and "Perfect slice! +%.1f%% on this sell"
			or "Sliced! +%.1f%% on this sell", d.sliceBonus * 100))
		sendState(player)
	elseif action == "takeJob" then -- Crew D: real TAKE A JOB entry (no physical board)
		if arg ~= "daily" and arg ~= "weekly" and arg ~= "open" then
			toast(player, "Pick Daily, Weekly or Open Chop in TAKE A JOB."); return
		end
		d.trackedJob = arg
		if arg == "daily" then
			toast(player, d.contracts.dailyDone and "Daily job already done - bonus paid! Weekly or Open Chop next."
				or ("Daily job tracked: fell " .. CONFIG.contractDailyGoal .. " trees for +"
					.. CONFIG.contractDailyReward .. " coins. Follow the green arrows."))
		elseif arg == "weekly" then
			toast(player, d.contracts.weeklyDone and "Weekly job already done - bonus paid! Daily or Open Chop next."
				or ("Weekly job tracked: fell " .. CONFIG.contractWeeklyGoal .. " trees for +"
					.. CONFIG.contractWeeklyReward .. " coins. Follow the green arrows."))
		else
			toast(player, "Open Chop: no contract tracked - chop, slice, sell. Contracts still count in GOALS.")
		end
		sendState(player)
	elseif action == "claimDaily" then
		tryClaimDaily(player)
	elseif action == "redeemCode" then
		tryRedeemCode(player, arg)
	elseif action == "buy" then
		if type(arg) ~= "string" or not UPGRADES[arg] then
			toast(player, "Unknown upgrade")
			return
		end
		local lvl = d.upgrades[arg]
		local cost = upCost(arg, lvl)
		if not cost then toast(player, UPGRADES[arg].name .. " is maxed"); return end
		if d.coins < cost then toast(player, "Need " .. cost .. " coins for " .. UPGRADES[arg].name); return end
		d.coins = d.coins - cost
		d.upgrades[arg] = lvl + 1
		applySpeed(player)
		if arg == "axe" then
			buildAxe(player)
			toast(player, UPGRADES[arg].name .. " Lv" .. (lvl + 1) .. " (" .. AXE_TIERS[axeTierOf(d)].name .. ")")
		else
			toast(player, UPGRADES[arg].name .. " Lv" .. (lvl + 1))
		end
		local root = hrpOf(player)
		if root then fx(player, "complete", 0, root.Position + Vector3.new(0, 3, 0)) end
		sendState(player)
	elseif action == "unlock" then
		if type(arg) ~= "string" or not AREA_BY_ID[arg] then
			toast(player, "Unknown area")
			return
		end
		local area = AREA_BY_ID[arg]
		if d.unlocked[arg] then toast(player, area.name .. " already unlocked"); return end
		if arg == "redwood" and not d.unlocked.oak then toast(player, "Unlock Oak Grove first"); return end
		if d.coins < area.cost then toast(player, "Need " .. area.cost .. " coins to unlock " .. area.name); return end
		d.coins = d.coins - area.cost
		d.unlocked[arg] = true
		d.counters.unlocks = d.counters.unlocks + 1
		banner(player, "UNLOCKED!", area.name .. " is open - bigger trees, bigger pay")
		toast(player, "Unlocked " .. area.name .. "!")
		checkProgress(player)
		sendState(player)
	elseif action == "hire" then
		local cost = helperCost(d.helper)
		if not cost then toast(player, "Helper is max level (" .. HELPER_MAX .. ")"); return end
		if d.coins < cost then
			toast(player, "Need " .. cost .. " coins to hire a lumberjack (Lv" .. (d.helper + 1) .. ")")
			return
		end
		d.coins = d.coins - cost
		d.helper = d.helper + 1
		refreshHelperNpc(player)
		banner(player, "HELPER HIRED!", "Lv" .. d.helper .. " - chops and sells while you chop")
		toast(player, "Lumberjack helper Lv" .. d.helper .. " hired!")
		checkProgress(player)
		sendState(player)
	elseif action == "fireHelper" then -- workb worker card FIRE
		if d.helper <= 0 then toast(player, "No helper to let go."); return end
		d.helper = 0
		refreshHelperNpc(player)
		toast(player, "Helper let go. No refund on hire fees.")
		sendState(player)
	elseif action == "helperRole" then -- workb worker card ASSIGN focus
		local role = tostring(arg or "")
		if role ~= "pine" and role ~= "oak" and role ~= "redwood" then
			toast(player, "Pick Pine, Oak or Redwood focus."); return
		end
		if not d.unlocked[role] then
			toast(player, "Unlock that forest first - helper keeps his current focus."); return
		end
		d.helperRole = role
		toast(player, "Helper assigned to " .. role .. " focus.")
		sendState(player)
	elseif action == "prestige" then
		local progress = math.max(0, d.lifetime - (d.prestigeBase or 0))
		if d.level < PRESTIGE_LEVEL and progress < PRESTIGE_COINS then
			toast(player, "Prestige needs Lv " .. PRESTIGE_LEVEL .. " or " .. PRESTIGE_COINS
				.. " earned since last prestige (you: Lv" .. d.level
				.. ", " .. progress .. " earned)")
			return
		end
		if VEH.driver == player then VEH.exit(player, false, true) end
		if VEH.passenger == player and VEH.exitPassenger then VEH.exitPassenger(player, false, true) end
		d.prestige = d.prestige + 1
		d.prestigeBase = d.lifetime
		d.coins = 0
		d.level = 1
		d.xp = 0
		d.carry = 0
		d.carryValue = 0
		d.combo = 0
		-- helper, quests, achievements, collection, lifetime, stats, settings kept
		d.upgrades = { axe = 0, capacity = 0, speed = 0, value = 0, luck = 0, mill = 0 }
		d.unlocked = { pine = true }
		d.counters.unlocks = 0
		refreshHelperNpc(player)
		applySpeed(player)
		buildAxe(player)
		local root = hrpOf(player)
		if root then
			-- authored spawn facing (toward the pines), not identity
			root.CFrame = CFrame.lookAt(Vector3.new(-118, 3, 24), Vector3.new(-84, 3, 16))
			fx(player, "golden", 0, root.Position + Vector3.new(0, 3, 0))
		end
		banner(player, "LUMBER LEGEND x" .. d.prestige .. "!",
			"Permanent +" .. (d.prestige * 25) .. "% log value. Helper + collection kept!")
		toast(player, "Prestiged! Logs now worth x" .. string.format("%.2f", prestigeMultOf(d))
			.. " Helper, quests, achievements, collection and rewards kept.")
		checkProgress(player)
		sendState(player)
		save(player, true) -- prestige saves immediately
	end
end)

---------------------------------------------------------------- main tick
local HELPER_PAY = { pine = 9, oak = 20, redwood = 34 } -- per 20s at Lv1, x1.9/level
local function reachableAreas()
	local set = { pine = true }
	for _, d in pairs(dataByPlayer) do
		for id in pairs(d.unlocked) do set[id] = true end
	end
	return set
end
task.spawn(function()
	local tickCount = 0
	while true do
		task.wait(0.2)
		tickCount = tickCount + 1
		local now = os.clock()
		-- rotating bonus grove
		if now >= nextBonusAt then
			nextBonusAt = now + 300
			-- only rotate into an area somebody online has unlocked, so the
			-- bonus is never dead behind a gate for the whole server
			local reachable = reachableAreas()
			local options = {}
			for _, a in ipairs(AREAS) do
				if reachable[a.id] then table.insert(options, a.id) end
			end
			local pick = options[rng:NextInteger(1, #options)]
			if pick == bonusArea and #options > 1 then
				for i, id in ipairs(options) do
					if id == pick then pick = options[1 + (i % #options)] break end
				end
			end
			bonusArea = pick
			local a = AREA_BY_ID[bonusArea]
			bonusRing.CFrame = CFrame.new(a.cx, 0.75, 20) * CFrame.Angles(0, 0, math.rad(90))
			bonusBeam.CFrame = CFrame.new(a.cx, 24, 20) * CFrame.Angles(0, 0, math.rad(90))
			bonusLabel.Text = "BONUS x2 AREA\n" .. a.name
			for player in pairs(dataByPlayer) do
				banner(player, "BONUS AREA MOVED!", a.name .. " logs are worth x2 for 5 minutes")
				sendState(player)
			end
		end
		local pulse = 17 + math.sin(now * 2.2) * 1.8
		bonusRing.Size = Vector3.new(0.4, pulse, pulse)
		-- GOLDEN GROVE HOUR (signature event): +50% fell value, golden
		-- sparkle on trees, warm light. Bonus-grove x2 may multiply it;
		-- a golden (10x) tree never also gets the event multiplier.
		if not grove.active and now >= grove.nextAt then
			grove.active = true
			grove.endsAt = now + GROVE_LENGTH
			Lighting.ClockTime = 17.4
			Lighting.Ambient = Color3.fromRGB(175, 150, 110)
			Lighting.FogColor = Color3.fromRGB(245, 210, 150)
			for _, tree in ipairs(trees) do
				if tree.leaves then
					tree.leaves.Color = ColorSequence.new(Color3.fromRGB(255, 210, 80))
				end
			end
			bannerAll("GOLDEN GROVE HOUR!", "Every tree pays +50% for 2 minutes!")
			for player in pairs(dataByPlayer) do sendState(player) end
		elseif grove.active and now >= grove.endsAt then
			grove.active = false
			grove.nextAt = now + GROVE_EVERY
			Lighting.ClockTime = 15.5
			Lighting.Ambient = Color3.fromRGB(150, 138, 118) -- warm, not orange-washed
			Lighting.FogColor = Color3.fromRGB(214, 200, 172)
			for _, tree in ipairs(trees) do
				if tree.leaves then
					tree.leaves.Color = ColorSequence.new(tree.variant.canopy)
				end
			end
			bannerAll("Golden Grove Hour over", "Back to regular timber rates")
			for player in pairs(dataByPlayer) do sendState(player) end
		end
		if grove.active and tickCount % 5 == 0 then -- sparkle, a few trees at a time
			for _ = 1, 6 do
				local tree = trees[rng:NextInteger(1, #trees)]
				if tree and tree.alive and tree.leaves then tree.leaves:Emit(4) end
			end
		end
		-- lifetime playtime (retention milestones); clamp hitch gaps
		for player, d in pairs(dataByPlayer) do
			if d.playTickAt then
				d.playFloat = (d.playFloat or 0)
					+ math.clamp(now - d.playTickAt, 0, 5)
				d.playSeconds = math.floor(d.playFloat)
				if tickCount % 5 == 0 then checkMilestones(player, d) end
			end
			d.playTickAt = now
		end
		-- golden tree event (never spawns during Golden Grove Hour)
		if grove.active and now >= nextGoldenAt and not goldenTree then
			nextGoldenAt = now + 30
		end
		if now >= nextGoldenAt and not goldenTree then
			local alive = {}
			local reachable = reachableAreas()
			for _, tree in ipairs(trees) do
				-- golden tree only where somebody online can actually reach it
				if tree.alive and not tree.falling and tree.area.id ~= "redwood" and reachable[tree.area.id] then
					table.insert(alive, tree)
				end
			end
			if #alive > 0 then
				goldenTree = alive[rng:NextInteger(1, #alive)]
				goldenUntil = now + 75
				nextGoldenAt = now + rng:NextNumber(170, 260)
				setTreeGolden(goldenTree, true)
				for player in pairs(dataByPlayer) do
					banner(player, "GOLDEN TREE!", "A " .. goldenTree.variant.name .. " in "
						.. goldenTree.area.name .. " turned to gold - fell it for 10x!")
					toast(player, "Golden tree in " .. goldenTree.area.name .. " (75 seconds)!")
				end
			end
		elseif goldenTree and now >= goldenUntil then
			if goldenTree.alive then setTreeGolden(goldenTree, false) end
			goldenTree = nil
		end
		-- tree regrow
		for _, tree in ipairs(trees) do
			if not tree.alive and not tree.falling and now >= tree.respawnAt then
				setTreeAlive(tree, true)
			end
		end
		for _, player in ipairs(Players:GetPlayers()) do
			local d = dataByPlayer[player]
			local hrp = hrpOf(player)
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if d and hrp and hum and hum.Health > 0 then
				local pos = hrp.Position
				-- sell at the sawmill
				local dx, dz = pos.X - SELL_POS.X, pos.Z - SELL_POS.Z
				if d.carry > 0 and (dx * dx + dz * dz) <= SELL_RADIUS * SELL_RADIUS and math.abs(pos.Y - 3) <= 8 then
					local sliceMult = 1
					if d.sliceBonus and os.clock() - (d.sliceBonusAt or 0) < millWindowOf(d) then -- R5 window scales
						sliceMult = 1 + d.sliceBonus
					end
					d.sliceBonus = nil
					local coins = math.floor(d.carryValue * valueMult(d) * sliceMult + 0.5)
					local count = d.carry
					d.coins = d.coins + coins
					d.lifetime = d.lifetime + coins
					d.counters.soldCoins = d.counters.soldCoins + coins
					d.total = d.total + count
					d.carry = 0
					d.carryValue = 0
					toast(player, "Sold " .. count .. " logs for +" .. coins .. " coins!"
						.. (sliceMult > 1 and string.format(" (slice bonus +%.1f%%)", (sliceMult - 1) * 100) or ""))
					if not d.hints.sold then d.hints.sold = true -- W3 once-only
						toast(player, "Coins spend in the SHOP (right) - Capacity and Speed pay back fastest") end
					R6.sellShare(player, coins) -- round 6 crew share (no-op solo/off)
					fx(player, "sell", coins, SELL_POS + Vector3.new(0, 5, 0))
					if millSawdust then millSawdust:Emit(30) end
					checkProgress(player)
					sendState(player)
				end
				-- auto-chop nearest alive unlocked tree
				if VEH.driver ~= player and VEH.passenger ~= player and d.carry < capOf(d) and pos.Y <= 14 and now - d.lastChop >= math.max(0.55, CHOP_INTERVAL - 0.03 * d.upgrades.axe) then
					local best, bestDist = nil, CHOP_RADIUS * CHOP_RADIUS
					for _, tree in ipairs(trees) do
						if tree.alive and not tree.falling and d.unlocked[tree.area.id] then
							local tdx, tdz = tree.pos.X - pos.X, tree.pos.Z - pos.Z
							local dist = tdx * tdx + tdz * tdz
							if dist < bestDist then bestDist = dist; best = tree end
						end
					end
					if best then
						chopHit(player, d, best, pos, now, 1, nil, nil)
					end
				end
				-- combo decay
				if d.combo > 0 and now - d.comboAt > COMBO_WINDOW then
					if d.combo >= 5 then toast(player, "Chop streak ended at " .. d.combo) end
					d.combo = 0
					sendState(player)
				end
				-- helper trickle, only while the player is active (no banked payout)
				if d.helper > 0 then
					d.helperTimer = d.helperTimer + 0.2
					if d.helperTimer >= 20 then
						d.helperTimer = 0
						if now - (d.lastWorkAt or -1000) <= 60 then
						local bestId = (d.helperRole and d.unlocked[d.helperRole]) and d.helperRole
							or (d.unlocked.redwood and "redwood" or (d.unlocked.oak and "oak" or "pine")) -- workb assign focus
						local pay = math.floor(HELPER_PAY[bestId] * (1.9 ^ (d.helper - 1)) * prestigeMultOf(d) + 0.5)
						d.coins = d.coins + pay
						d.lifetime = d.lifetime + pay
						d.helperPayouts = d.helperPayouts + 1
						local npcPos = d.helperNpc and d.helperNpc.pos or SELL_POS
						fx(player, "sell", pay, npcPos + Vector3.new(0, 5.5, 0))
						if d.helperPayouts % 3 == 1 then
							toast(player, "Your helper sold his logs: +" .. pay .. " coins")
						end
						checkProgress(player)
						sendState(player)
						end
					end
				end
				if tickCount % 5 == 0 then sendState(player) end
			end
		end
	end
end)

---------------------------------------------------------------- ambient animation
task.spawn(function()
	local ambientTick = 0
	while true do
		task.wait(0.1)
		ambientTick = ambientTick + 1
		local halfRate = ambientTick % 2 == 0
		local now = os.clock()
		-- saw blade spin
		bladeParts.angle = bladeParts.angle + 0.85
		for _, item in ipairs(bladeParts.parts) do
			if item.kind == "disc" then
				item.p.CFrame = CFrame.new(bladeParts.center) * CFrame.Angles(bladeParts.angle, 0, 0) -- spin about disc axis X
			else
				local a = bladeParts.angle + item.i / 12 * math.pi * 2
				local pos = bladeParts.center + Vector3.new(0, math.cos(a) * 4.85, math.sin(a) * 4.85)
				item.p.CFrame = CFrame.new(pos) * CFrame.Angles(a, 0, 0)
			end
		end
		-- water wheel turn
		wheelParts.angle = wheelParts.angle + 0.045
		for _, item in ipairs(wheelParts.parts) do
			local a = wheelParts.angle + item.i / 8 * math.pi * 2
			if item.kind == "paddle" then
				local pos = wheelParts.center + Vector3.new(0, math.cos(a) * 4.6, math.sin(a) * 4.6)
				item.p.CFrame = CFrame.new(pos) * CFrame.Angles(a, 0, 0)
			else
				item.p.CFrame = CFrame.new(wheelParts.center) * CFrame.Angles(a, 0, 0)
			end
		end
		-- conveyor logs loop
		for _, log in ipairs(conveyorLogs.logs) do
			log.t = log.t + 0.011
			if log.t > 1 then log.t = 0 end
			local pos = conveyorLogs.a:Lerp(conveyorLogs.b, log.t)
			log.p.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(90), 0) -- log across conveyor
		end
		for _, bird in ipairs(halfRate and anim.birds or {}) do
			local ang = now * bird.speed + bird.ph
			local pos = Vector3.new(bird.cx + math.cos(ang) * bird.r,
				bird.h + math.sin(now * 0.9 + bird.ph) * 1.8,
				bird.cz + math.sin(ang) * bird.r)
			local dirSign = bird.speed >= 0 and 1 or -1
			local yaw = math.atan2(-(-math.sin(ang) * dirSign), -(math.cos(ang) * dirSign))
			local flap = math.sin(now * 8 + bird.ph) * 0.6
			local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0.16 * dirSign)
			bird.body.CFrame = cf
			bird.head.CFrame = cf * CFrame.new(0, 0.24, -0.9)
			bird.wingL.CFrame = cf * CFrame.new(-1.15, 0.14, 0) * CFrame.Angles(0, 0, flap)
			bird.wingR.CFrame = cf * CFrame.new(1.15, 0.14, 0) * CFrame.Angles(0, 0, -flap)
		end
		for _, cloud in ipairs(halfRate and anim.clouds or {}) do
			cloud.x = cloud.x + cloud.speed * 0.2
			if cloud.x > 270 then cloud.x = -210 end
			for _, item in ipairs(cloud.parts) do
				item.p.CFrame = CFrame.new(Vector3.new(cloud.x, cloud.y, cloud.z) + item.off)
			end
		end
		if ambientTick % 40 == 0 then -- W4: capped helpers claim freed rig slots
			for plr, dd in pairs(dataByPlayer) do
				if dd.helperRigCapped and dd.helper > 0 and not dd.helperNpc then
					refreshHelperNpc(plr)
				end
			end
		end
		-- NPCs: chop swing / wave / idle bob
		for _, rig in ipairs(anim.npcs) do
			if rig.model and rig.model.Parent then
				if ambientTick % 5 == 0 then -- phrase range + anim distance cull
					local best = 999
					for plr in pairs(dataByPlayer) do
						local r = hrpOf(plr)
						if r then best = math.min(best, (r.Position - rig.pos).Magnitude) end
					end
					rig.nearDist = best
					if rig.nameLabel then
						if best >= 17 then
							rig.nameLabel.Text = rig.baseName
						elseif rig.chatter then
							local slot = math.floor(now / 4.5)
							local lineIdx = 1 + (slot % #rig.chatter)
							rig.nameLabel.Text = ((lineIdx - 1) % 2 == rig.chatterSide)
								and rig.chatter[lineIdx] or rig.baseName
						elseif rig.phrases then
							local idx = 1 + (math.floor(now / 7 + rig.phase) % #rig.phrases)
							rig.nameLabel.Text = rig.phrases[idx]
						elseif rig.phrase then
							rig.nameLabel.Text = rig.phrase
						end
					end
				end
				local helperHalfRate = rig.isHelper and (rig.nearDist or 999) > 35
					and ambientTick % 2 == 1 and now >= (rig.reactUntil or 0)
				if ((rig.nearDist or 999) > 120 and now >= (rig.reactUntil or 0)) or helperHalfRate then
					-- perf cap: far rigs (and far helpers at half rate) skip
				else
				local reacting = now >= (rig.reactAt or 0) and now < (rig.reactUntil or 0)
				local bob = math.sin(now * (reacting and 9 or 1.7) + rig.phase) * (reacting and 0.22 or 0.06)
				if rig.eyelids then
					local blink = ((now + rig.phase) % 3.7) < 0.13
					for _, lid in ipairs(rig.eyelids) do lid.Transparency = blink and 0 or 1 end
				end
				for p, baseCf in pairs(rig.base) do
					if p.Parent then p.CFrame = baseCf + Vector3.new(0, bob, 0) end
				end
				local function rotateAroundShoulder(p, angles)
					local shoulder = rig.shoulderR + Vector3.new(0, bob, 0)
					p.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
						* angles * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulder) * (rig.base[p] + Vector3.new(0, bob, 0))
				end
				if rig.role == "chop" then
					-- overhead chop cycle: raise slow, strike fast, pause
					local cycle = (now * 0.85 + rig.phase) % 1
					local swing
					if cycle < 0.55 then
						local t = cycle / 0.55
						swing = -0.35 - t * t * 1.85
					elseif cycle < 0.72 then
						local t = (cycle - 0.55) / 0.17
						swing = -2.2 + t * t * 1.95
					else
						swing = -0.25 + math.sin((cycle - 0.72) / 0.28 * math.pi) * -0.1
					end
					rotateAroundShoulder(rig.armR, CFrame.Angles(swing, 0, 0))
					rotateAroundShoulder(rig.handR, CFrame.Angles(swing, 0, 0))
					if rig.chips and rig.chipBase then -- chips fly at strike (cycle .72)
						local ct = (cycle - 0.72) / 0.28
						for ci, chip in ipairs(rig.chips) do
							if ct >= 0 and ct < 1 and chip.Parent then
								chip.Transparency = ct * 0.9
								chip.CFrame = CFrame.new(rig.chipBase + Vector3.new(
									math.sin(ci * 2.4 + rig.phase) * ct * 2.2,
									ct * 1.6 - ct * ct * 2.4,
									math.cos(ci * 2.4 + rig.phase) * ct * 2.2))
									* CFrame.Angles(ct * 5 + ci, ci * 1.7, 0)
							elseif chip.Parent then chip.Transparency = 1 end
						end
					end
					for _, p in ipairs(rig.extra) do
						rotateAroundShoulder(p, CFrame.Angles(swing, 0, 0))
					end
					-- left arm follows at half strength
					local shoulderL = rig.shoulderL + Vector3.new(0, bob, 0)
					rig.armL.CFrame = CFrame.new(shoulderL) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(swing * 0.55, 0, 0) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulderL) * (rig.base[rig.armL] + Vector3.new(0, bob, 0))
				elseif rig.role == "wave" then
					local wave = -2.5 + math.sin(now * 5.2) * 0.45
					rotateAroundShoulder(rig.armR, CFrame.Angles(0, 0, wave))
					rotateAroundShoulder(rig.handR, CFrame.Angles(0, 0, wave))
				elseif rig.role == "saw" then
					-- push-pull carriage work: both arms drive forward/back
					local push = 0.85 + math.sin(now * 2.4 + rig.phase) * 0.55
					rotateAroundShoulder(rig.armR, CFrame.Angles(push, 0, 0))
					rotateAroundShoulder(rig.handR, CFrame.Angles(push, 0, 0))
					local shoulderL = rig.shoulderL + Vector3.new(0, bob, 0)
					rig.armL.CFrame = CFrame.new(shoulderL) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(push * 0.92, 0, 0) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulderL) * (rig.base[rig.armL] + Vector3.new(0, bob, 0))
					rig.handL.CFrame = CFrame.new(shoulderL) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(push * 0.92, 0, 0) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulderL) * (rig.base[rig.handL] + Vector3.new(0, bob, 0))
				end
				if reacting then
					local lift = rig.reactKind == "cheer" and -2.45
						or (-1.15 - math.sin(now * 13 + rig.phase) * 0.4)
					rotateAroundShoulder(rig.armR, CFrame.Angles(0, 0, lift))
					rotateAroundShoulder(rig.handR, CFrame.Angles(0, 0, lift))
					for _, p in ipairs(rig.extra or {}) do
						rotateAroundShoulder(p, CFrame.Angles(0, 0, lift * 0.6))
					end
					local shoulderL = rig.shoulderL + Vector3.new(0, bob, 0)
					rig.armL.CFrame = CFrame.new(shoulderL) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(0, 0, -lift) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulderL) * (rig.base[rig.armL] + Vector3.new(0, bob, 0))
					rig.handL.CFrame = CFrame.new(shoulderL) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(0, 0, -lift) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulderL) * (rig.base[rig.handL] + Vector3.new(0, bob, 0))
				end
			end
			end
		end
		for _, flame in ipairs(campFlames) do
			local flick = 1 + math.sin(now * 9 + flame.ph) * 0.16 + math.sin(now * 23 + flame.ph) * 0.07
			flame.part.Size = Vector3.new(flame.size.X * (2 - flick) * 0.92, flame.size.Y * flick, flame.size.Z * (2 - flick) * 0.92)
			flame.part.CFrame = flame.base * CFrame.Angles(0, now * 1.4 + flame.ph, math.sin(now * 7 + flame.ph) * 0.09)
		end
		for _, bf in ipairs(halfRate and anim.butterflies or {}) do
			local pos = Vector3.new(
				bf.cx + math.sin(now * bf.speed + bf.ph) * 7,
				2.6 + math.sin(now * 1.7 + bf.ph) * 1.1,
				bf.cz + math.cos(now * bf.speed * 0.8 + bf.ph) * 6)
			local yaw = math.atan2(-math.cos(now * bf.speed + bf.ph), math.sin(now * bf.speed * 0.8 + bf.ph))
			local flap = math.sin(now * 16 + bf.ph) * 0.95
			local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
			bf.body.CFrame = cf
			bf.wingL.CFrame = cf * CFrame.new(-0.62, 0.1, 0) * CFrame.Angles(0, 0, flap)
			bf.wingR.CFrame = cf * CFrame.new(0.62, 0.1, 0) * CFrame.Angles(0, 0, -flap)
		end
		if owlHead then
			owlHead.CFrame = owlBaseHead * CFrame.Angles(0, math.sin(now * 0.5) * 0.85, math.sin(now * 0.9) * 0.12)
		end
		-- deer wander + graze
		for _, deer in ipairs(anim.deer) do
			local moving = false
			if now >= deer.waitUntil then
				if not deer.target then
					deer.target = deer.home + Vector3.new(rng:NextNumber(-26, 26), 0, rng:NextNumber(-20, 20))
					deer.target = Vector3.new(deer.target.X, 0, math.clamp(deer.target.Z, -62, 62))
					if math.abs(deer.target.Z) < 13 then
					deer.target = Vector3.new(deer.target.X, 0, (deer.target.Z >= 0) and 15 or -15)
				end
				end
				local to = deer.target - deer.pos
				to = Vector3.new(to.X, 0, to.Z)
				if to.Magnitude < 1.6 then
					deer.target = nil
					deer.waitUntil = now + rng:NextNumber(2.5, 6)
				else
					moving = true
					local dir = to.Unit
					deer.yaw = math.atan2(-dir.X, -dir.Z)
					deer.pos = deer.pos + dir * 0.34
				end
			end
			local graze = (not moving) and (math.sin(now * 0.55 + deer.home.X) * 0.5 + 0.5) or 0
			local bobY = moving and math.abs(math.sin(now * 7)) * 0.22 or 0
			local baseCf = CFrame.new(deer.pos + Vector3.new(0, bobY, 0)) * CFrame.Angles(0, deer.yaw, 0)
			for p, off in pairs(deer.parts) do
				if typeof(off) == "Vector3" or (type(off) == "table" and off.X) then
					local extra = CFrame.new()
					if p == deer.head or p == deer.neck then
						extra = CFrame.Angles(graze * 0.75, 0, 0)
					end
					p.CFrame = baseCf * CFrame.new(off) * extra
				elseif type(off) == "string" then
					-- antlers: rebuild from head offset each frame
					local side = off:sub(-1) == "1" and 1 or -1
					if off:sub(1, 6) == "antler" then
						local a = baseCf * CFrame.new(side * 0.4, 5.5 - graze * 1.1, -2.0 - graze * 0.7)
						local b = baseCf * CFrame.new(side * 0.95, 7.0 - graze * 1.5, -1.55 - graze * 0.9)
						p.Size = Vector3.new(0.17, 0.17, (b.Position - a.Position).Magnitude)
						p.CFrame = CFrame.lookAt((a.Position + b.Position) / 2, b.Position)
					else
						local a = baseCf * CFrame.new(side * 0.72, 6.35 - graze * 1.35, -1.75 - graze * 0.8)
						local b = baseCf * CFrame.new(side * 1.25, 7.15 - graze * 1.6, -2.15 - graze * 0.95)
						p.Size = Vector3.new(0.13, 0.13, (b.Position - a.Position).Magnitude)
						p.CFrame = CFrame.lookAt((a.Position + b.Position) / 2, b.Position)
					end
				end
			end
			if moving then
				for i, leg in ipairs(deer.legs) do
					local off = deer.parts[leg]
					local swing = math.sin(now * 7 + (i % 2) * math.pi) * 0.5
					leg.CFrame = baseCf * CFrame.new(off + Vector3.new(0, 1.1, 0))
						* CFrame.Angles(swing, 0, 0) * CFrame.new(0, -1.1, 0)
				end
			end
		end
	end
end)

---------------------------------------------------------------- join / leave
local loadingPlayers = {}
local function onPlayerAdded(player)
	if dataByPlayer[player] or loadingPlayers[player] then return end
	loadingPlayers[player] = true
	local d = defaults()
	if store then
		if game.JobId == "" or game.JobId == nil then -- Studio: skip session locking
			local ok, raw = pcall(function() return store:GetAsync("u_" .. player.UserId) end)
			if ok and (raw == nil or type(raw) == "table") then
				d = sanitize(raw)
			else
				-- load failed/corrupt shape: play on defaults, NEVER save over the real save
				d.saveOk = false
			end
		else
			local sessionId = game.JobId .. "-" .. player.UserId .. "-" .. os.time()
				.. "-" .. math.random(1000000000)
			local claimedData = nil
			for attempt = 0, 4 do
				local outcome, data = claimSave(player, sessionId)
				if outcome == "claimed" then
					claimedData = data
					break
				elseif outcome == "locked" then
					if attempt < 4 then task.wait(5) end
				else -- corrupt non-table or claim error: never overwrite
					break
				end
				if attempt == 4 then
					-- session-only: another server holds the save (or it is corrupt)
					d.saveOk = false
					d.lockBlocked = true
				end
			end
			if claimedData then
				d = sanitize(claimedData)
				d._sessionId = sessionId
				d._lockClaimed = true
			elseif not d.lockBlocked then
				d.saveOk = false
			end
		end
	end
	loadingPlayers[player] = nil
	local stillHere = false
	for _, p in ipairs(Players:GetPlayers()) do
		if p == player then stillHere = true break end
	end
	if not stillHere then releaseClaim(player, d) return end -- left while loading: no leaked session/lock
	dataByPlayer[player] = d
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	ls.Parent = player
	local c = Instance.new("IntValue"); c.Name = "Coins"; c.Value = math.clamp(d.coins, 0, 2000000000); c.Parent = ls
	local l = Instance.new("IntValue"); l.Name = "Level"; l.Value = math.clamp(d.level, 0, 2000000000); l.Parent = ls
	player.CharacterAdded:Connect(function()
		if VEH.driver == player then VEH.exit(player, false, true) end
		task.wait(0.2)
		applySpeed(player)
		buildAxe(player)
		if d.spawnedOnce and d.carry > 0 then
			toast(player, "Back on your feet - your " .. d.carry .. " logs are safe")
		end
		d.spawnedOnce = true
		sendState(player)
	end)
	task.spawn(function()
		task.wait(0.6)
		applySpeed(player)
		buildAxe(player)
		refreshHelperNpc(player)
		checkProgress(player)
		sendState(player)
		if d.counters.felled == 0 then toast(player, "Welcome! Starter coins in SHOP (right), then follow the gold marker to a pine.")
		elseif not d.lockBlocked then -- W3 resume clarity
			toast(player, "Welcome back! Lv" .. d.level .. " - " .. d.coins .. " coins - "
				.. d.counters.felled .. " trees felled. Gold marker = your next goal.")
		end
		if d.lockBlocked then
			toast(player, "Your save is active in another server - progress won't save this session. Rejoin in a few minutes.")
		elseif not d.saveOk then
			toast(player, "Save data could not load - progress this session will not be saved.")
		end
		if d.prestige > 0 then
			toast(player, "Lumber Legend x" .. d.prestige .. " - logs worth x" .. string.format("%.2f", prestigeMultOf(d)))
		end
	end)
end
R6.onPlayerAdded = onPlayerAdded -- claimQuest self-heal hook (above)
Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in ipairs(Players:GetPlayers()) do task.spawn(onPlayerAdded, p) end
Players.PlayerRemoving:Connect(function(p)
	if VEH.driver == p then VEH.exit(p, false, true) end
	if VEH.passenger == p and VEH.exitPassenger then VEH.exitPassenger(p, false, true) end
	R6.onLeave(p) -- round 6 crew detach (partner notified)
	local d = dataByPlayer[p]
	if d then destroyHelperNpc(d) end
	save(p, true, true)
	dataByPlayer[p] = nil
end)
game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		save(p, true, true) -- final save releases the session lock
		local d = dataByPlayer[p]
		local waited = 0
		while d and d.saving and waited < 25 do
			task.wait(0.25)
			waited = waited + 0.25
		end
	end
end)
task.spawn(function()
	while true do
		task.wait(120)
		for _, p in ipairs(Players:GetPlayers()) do save(p) end
	end
end)
-- fall rescue: if anything ever gets below the world, put it back at spawn
task.spawn(function()
	while true do
		task.wait(0.5)
		for _, plr in ipairs(Players:GetPlayers()) do
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and VEH.driver ~= plr and VEH.passenger ~= plr and hrp.Position.Y < -4 then
				-- authored spawn facing (toward the pines) + say why you moved
				hrp.CFrame = CFrame.lookAt(Vector3.new(-118, 4, 24), Vector3.new(-84, 4, 16))
				hrp.AssemblyLinearVelocity = Vector3.zero
				local d = dataByPlayer[plr]
				if d and os.clock() - (d.lastRescueToastAt or -10) >= 5 then
					d.lastRescueToastAt = os.clock()
					toast(plr, "You slipped below the world - back at camp, logs safe")
				end
			end
		end
	end
end)
print("[LumberMill] v2 world built: " .. #trees .. " trees, " .. #AREAS .. " zones, " .. #anim.npcs .. " NPCs")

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
			p.Name = name; p.Size = size; p.CFrame = cf; p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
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
			bb.Name = "RefBarSign"; bb.Size = UDim2.fromOffset(196, 56) -- workb clutter cap
			bb.StudsOffset = Vector3.new(0, 3.4, 0); bb.MaxDistance = 64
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
				plaza(-116, 34, 0.74, 3, 2, 3.2); plaza(-116, 10, 0.74, 3, 2, 3.2) -- workb side strips
-- hub-compact: pennant string OFF
				lanternPole(-114, 38)
		lanternPole(-114, 6)
		lanternPole(-98, 14)
		lanternPole(-126, 32)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("REFBAR market parts=%d", n))
	end
end)()

-- ============================================================
-- WORKB detail loops (visual-only, non-collide/query/touch):
-- 1) camp archway + string lights (spawn corridor frame, clear path)
-- 2) woodpiles / chopping stump+axe / barrels / sawmill awning
-- 3) horizon cabin + modeled ridge pines (wedge tiers, not blobs)
-- ============================================================
do
	local WS = workspace
	if not WS:FindFirstChild("WorkBDressing") then
		local root = Instance.new("Model"); root.Name = "WorkBDressing"; root.Parent = WS
		local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz)
			local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
			p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.CastShadow = false; p.Parent = root
			return p
		end
		local ORANGE = Color3.fromRGB(255, 140, 32)
		local CREAM = Color3.fromRGB(255, 240, 214)
		local GOLD = Color3.fromRGB(255, 196, 64)
		local GREEN = Color3.fromRGB(46, 160, 80)
		local WOOD = Color3.fromRGB(140, 96, 58)
		local WOOD2 = Color3.fromRGB(104, 70, 42)
		local LOGEND = Color3.fromRGB(232, 198, 148)
		-- 1) log archway over spawn->board path (posts off-lane, beam high)
		for _, pz in ipairs({ 7, 33 }) do
			B("ArchPost", Vector3.new(11, 1.25, 1.25), -110, 5.5, pz, WOOD2, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
			B("ArchPostCap", Vector3.new(1.15, 1.15, 1.15), -110, 11.3, pz, GOLD, Enum.Material.Metal, "Ball")
		end
		B("ArchBeam", Vector3.new(1.3, 1.3, 28), -110, 10.6, 20, WOOD, Enum.Material.Wood, "Cyl", math.pi / 2, 0, 0)
		for i = 1, 7 do
			local t = i / 8
			B("ArchLight", Vector3.new(0.72, 0.72, 0.72), -110,
				9.9 - math.sin(t * math.pi) * 1.1, 8 + t * 24,
				i % 2 == 0 and GOLD or ORANGE, Enum.Material.Neon, "Ball")
		end
		-- 2) woodpiles (log ends read as texture), stump + axe, barrels
		local function woodpile(cx, cz, yaw)
			local c, s = math.cos(yaw), math.sin(yaw)
			for row = 0, 2 do
				for i = 0, 4 - row do
					local lx, lz = (i - (4 - row) / 2) * 1.65, 0
					local wx, wz = cx + lx * c, cz - lx * s
					B("PileLog", Vector3.new(6.4, 1.5, 1.5), wx, 1.25 + row * 1.35, wz,
						row % 2 == 0 and WOOD or WOOD2, Enum.Material.Wood, "Cyl", 0, yaw + math.pi / 2, 0)
					B("PileLogEnd", Vector3.new(0.3, 1.34, 1.34),
						wx + math.sin(yaw) * 3.25, 1.25 + row * 1.35, wz + math.cos(yaw) * 3.25,
						LOGEND, Enum.Material.Wood, "Cyl", 0, yaw + math.pi / 2, 0)
				end
			end
		end
		woodpile(-131, 27, 0.5)
		woodpile(-122, 38, -0.4)
		B("ChopStump", Vector3.new(2.2, 3.4, 3.4), -101, 1.4, 17, LOGEND, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
		B("ChopLog", Vector3.new(2.6, 1.6, 1.6), -101, 3.9, 17, WOOD, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
		B("AxeHandle", Vector3.new(4.4, 0.42, 0.42), -100.2, 6.0, 17, WOOD, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2 - 0.62)
		B("AxeHead", Vector3.new(1.7, 1.15, 0.5), -101.1, 4.9, 17, Color3.fromRGB(170, 180, 190), Enum.Material.Metal, "Wedge", 0, 0, -0.62)
		for i = 0, 3 do
			B("Barrel", Vector3.new(3.6, 2.6, 2.6), -126 + (i % 2) * 3.2, 2.0, 14 + math.floor(i / 2) * 3.2,
				({ ORANGE, GREEN, WOOD, GOLD })[i + 1], Enum.Material.WoodPlanks, "Cyl", 0, 0, math.pi / 2)
			B("BarrelBand", Vector3.new(0.42, 2.78, 2.78), -126 + (i % 2) * 3.2, 2.8, 14 + math.floor(i / 2) * 3.2,
				WOOD2, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		-- striped awning over SAWMILL sell pad (south of spawn)
		for i = 0, 9 do
			B("MillAwning", Vector3.new(2.6, 0.32, 7.5), -129.5 + i * 2.6, 12.6, 8.5,
				i % 2 == 0 and ORANGE or CREAM, Enum.Material.Fabric, nil, 0.34, 0, 0)
			B("MillScallop", Vector3.new(2.3, 1.25, 0.5), -129.5 + i * 2.6, 11.6, 11.9,
				i % 2 == 0 and CREAM or ORANGE, Enum.Material.Fabric, "Ball")
		end
		for _, px in ipairs({ -131, -105 }) do
			B("MillAwningPost", Vector3.new(12, 0.65, 0.65), px, 6.2, 11.5, WOOD2, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
		end
		-- coin stack + sack cluster by sell pad corner
		for i = 0, 4 do
			B("CoinStack", Vector3.new(0.42, 1.7 - i * 0.12, 1.7 - i * 0.12), -106, 1.1 + i * 0.45, 6,
				GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		for i = 0, 2 do
			B("Sack", Vector3.new(2.3, 2.7, 2.3), -108.5 + i * 2.2, 1.6, 3.5,
				Color3.fromRGB(196, 168, 120), Enum.Material.Fabric, "Ball")
		end
		-- 3) horizon cabin (east ridge) + modeled pines (wedge tiers)
		local hx, hz = 58, -96
		B("CabinBody", Vector3.new(20, 11, 15), hx, 5.5, hz, WOOD, Enum.Material.WoodPlanks)
		for i = 0, 4 do
			B("CabinLogLine", Vector3.new(20.3, 0.5, 15.3), hx, 1.8 + i * 2.1, hz, WOOD2, Enum.Material.Wood)
		end
		B("CabinRoof", Vector3.new(23, 7, 18), hx, 14.5, hz, Color3.fromRGB(164, 74, 52), Enum.Material.Slate, "Wedge", 0, 0, 0)
		B("CabinChimney", Vector3.new(2.6, 7, 2.6), hx + 6, 17, hz, Color3.fromRGB(150, 96, 78), Enum.Material.Brick)
		B("CabinWindow", Vector3.new(4.2, 4.2, 0.4), hx - 5, 6, hz + 7.7, Color3.fromRGB(255, 226, 160), Enum.Material.Neon)
		B("CabinWindow", Vector3.new(4.2, 4.2, 0.4), hx + 5, 6, hz + 7.7, Color3.fromRGB(255, 226, 160), Enum.Material.Neon)
		B("CabinDoor", Vector3.new(4, 7.5, 0.4), hx, 3.9, hz + 7.7, WOOD2, Enum.Material.Wood)
		local function ridgePine(px, pz, sc)
			B("RidgeTrunk", Vector3.new(9 * sc, 1.6 * sc, 1.6 * sc), px, 4.5 * sc, pz, WOOD2, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
			for tier = 0, 3 do
				local d = (11 - tier * 2.3) * sc
				local cy = (7.5 + tier * 3.1) * sc
				for k = 0, 3 do
					local ang = k * math.pi / 2 + tier * 0.6
					B("RidgeFrond", Vector3.new(d * 0.46, 1.2 * sc, d * 0.66),
						px + math.cos(ang) * d * 0.3, cy, pz + math.sin(ang) * d * 0.3,
						tier % 2 == 0 and Color3.fromRGB(42, 140, 78) or Color3.fromRGB(56, 162, 88),
						Enum.Material.Grass, "Wedge", 0, -ang + math.pi / 2, 0)
				end
			end
		end
		ridgePine(38, -88, 1.25); ridgePine(80, -90, 1.45); ridgePine(-150, -70, 1.6)
		ridgePine(-168, -30, 1.3); ridgePine(96, 60, 1.5); ridgePine(-160, 72, 1.4)
		-- fireflies / pollen sparkle around camp (neon dots, no lights)
		for i = 0, 13 do
			local ang = i * 2.4
			B("Firefly", Vector3.new(0.42, 0.42, 0.42),
				-112 + math.cos(ang) * (10 + i % 5 * 3), 3.2 + (i % 4) * 1.1, 22 + math.sin(ang) * (9 + i % 4 * 3),
				Color3.fromRGB(255, 236, 150), Enum.Material.Neon, "Ball")
		end
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKB logging dressing parts=%d", n))
	end
end

-- WORKB frat-reference street/interior texture detail (visual only)
do
	local WS = workspace
	local parent = WS
	if not parent:FindFirstChild("WorkBFratDressing") then
		local root = Instance.new("Model"); root.Name = "WorkBFratDressing"; root.Parent = parent
		local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz)
			local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
			p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.CastShadow = false; p.Parent = root
			return p
		end
		local BRICK = Color3.fromRGB(176, 92, 72)
		local BRICK2 = Color3.fromRGB(196, 110, 84)
		local CREAM = Color3.fromRGB(255, 244, 224)
		local TUFT = Color3.fromRGB(84, 196, 84)
		local function brickWalk(cx, cz, len, yaw)
			local c, s = math.cos(yaw), math.sin(yaw)
			for i = 0, math.floor(len / 2.2) do
				for j = -1, 1 do
					local lx, lz = -len / 2 + i * 2.2 + (j % 2) * 0.7, j * 1.55
					B("BrickWalk", Vector3.new(2.0, 0.22, 1.4),
						cx + lx * c + lz * s, 0.52, cz - lx * s + lz * c,
						(i + j) % 2 == 0 and BRICK or BRICK2, Enum.Material.Brick, nil, 0, yaw, 0)
				end
			end
		end
		local function pickets(cx, cz, len, yaw)
			local c, s = math.cos(yaw), math.sin(yaw)
			for i = 0, math.floor(len / 1.7) do
				local lx = -len / 2 + i * 1.7
				B("Picket", Vector3.new(0.55, 3.1, 0.22),
					cx + lx * c, 1.95, cz - lx * s, CREAM, Enum.Material.WoodPlanks, nil, 0, yaw, 0)
				B("PicketTip", Vector3.new(0.55, 0.7, 0.22),
					cx + lx * c, 3.8, cz - lx * s, CREAM, Enum.Material.WoodPlanks, "Wedge", 0, yaw, 0)
			end
			for _, ry in ipairs({ 1.5, 2.9 }) do
				B("PicketRail", Vector3.new(len, 0.42, 0.18), cx, ry, cz,
					CREAM, Enum.Material.WoodPlanks, nil, 0, yaw, 0)
			end
		end
		local function tufts(cx, cz, n, spread)
			for i = 1, n do
				local a = i * 2.399
				local r = spread * (0.3 + (i % 7) / 9)
				B("GrassTuft", Vector3.new(0.5, 1.5, 1.1),
					cx + math.cos(a) * r, 1.0, cz + math.sin(a) * r,
					i % 2 == 0 and TUFT or Color3.fromRGB(64, 172, 76),
					Enum.Material.Grass, "Wedge", 0, a, 0.18)
			end
		end

		brickWalk(-110, 20, 24, math.pi / 2)
		pickets(-122, 44, 24, 0); pickets(-98, 44, 20, 0)
		tufts(-112, 30, 16, 10); tufts(-104, 12, 14, 9); tufts(-124, 18, 12, 8)
		-- camp mailbox + notice barrel
		B("MailboxPost", Vector3.new(3.2, 0.5, 0.5), -116, 2.1, 34, Color3.fromRGB(90, 64, 44), Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
		B("Mailbox", Vector3.new(3.4, 2.0, 2.0), -116, 4.4, 34, Color3.fromRGB(255, 140, 32), Enum.Material.Metal)
		B("MailboxTop", Vector3.new(3.4, 1.0, 2.0), -116, 5.7, 34, Color3.fromRGB(255, 160, 64), Enum.Material.Metal, "Ball")

		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKB frat dressing parts=%d", n))
	end
end

-- DEEP-DETAIL logging (2026-12-31 work-mode): DECLUTTER spawn corridor +
-- modeled trees/ground variation/horizon/mill interior. Visual-only new
-- parts (non-collide/query/touch, DeepTint names never counted as ground);
-- declutter only MOVES visual-only clutter out of the corridor.
;(function()
local WS = game:GetService("Workspace")
-- declutter: shift non-collide dressing/signage out of spawn corridor
-- (spawn -118,24; keep board/NPCs/ground/deep). Billboard signs raised+shrunk.
local moved, signs = 0, 0
for _, d in ipairs(WS:GetDescendants()) do
  if d:IsA("BillboardGui") then
    local ok, ad = pcall(function() return d.Adornee end)
    if ok and ad and ad:IsA("BasePart") then
      local p = ad.Position
      if p.X > -140 and p.X < -96 and p.Z > 6 and p.Z < 44 then
        pcall(function() d.MaxDistance = math.min(d.MaxDistance or 60, 46); d.StudsOffset = d.StudsOffset + Vector3.new(0, 3.5, 0) end)
        signs += 1
      end
    end
  elseif d:IsA("BasePart") and not d.CanCollide then
    local nm = d.Name or ""
    local clutter = nm:find("^RefBar") or nm:find("^Sign") or nm:find("^Bunting") or nm:find("^Arch")
      or nm:find("^Mailbox") or nm:find("^R7Runner") or nm:find("^R8Bench") or nm:find("^StumpSeat")
      or nm:find("^LogSliceSeat") or nm:find("^FlowerDrift") or nm:find("^YardFence")
    local keep = not clutter or nm:find("Deep") or nm:find("Board") or nm:find("START") or nm:find("Spawn")
      or nm:find("NPC") or nm:find("Helper") or nm:find("Gus") or nm:find("Cedar")
      or nm:find("Ground") or nm:find("Path") or nm:find("Tint") or nm:find("Trail")
    local par = d.Parent and d.Parent.Name or ""
    if par:find("NPC") or par:find("Helper") then keep = true end
    if not keep then
      local p = d.Position
      if p.X > -134 and p.X < -102 and p.Z > 13 and p.Z < 35 and p.Y < 10 and (d.Size.X > 2.2 or d.Size.Z > 2.2) then
        local dir = (p.Z >= 24) and 17 or -17
        pcall(function() d.CFrame = d.CFrame + Vector3.new(0, 0, dir) end)
        moved += 1
      end
    end
  end
end
print(string.format("DEEP logging declutter moved=%d signs=%d", moved, signs))

local WS = game:GetService("Workspace")
if not WS:FindFirstChild("DeepDetail") then
local root = Instance.new("Model"); root.Name = "DeepDetail"; root.Parent = WS
local function P(name, size, cf, col, mat, shape, transp)
  local p = Instance.new("Part"); p.Name = name; p.Size = size; p.CFrame = cf
  p.Color, p.Material = NATURALIZE(p.Name, col, mat or Enum.Material.SmoothPlastic)
  if shape == "Ball" then p.Shape = Enum.PartType.Ball
  elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder
  elseif shape == "Wedge" then p.Shape = Enum.PartType.Wedge end
  p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
  p.CastShadow = false; p.Transparency = NAT_TRANSP(p.Name, p.Material, transp or 0)
  if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
  p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
  p.Parent = root; return p
end
local function C(r,g,b) return Color3.fromRGB(r,g,b) end
local function box(name,x,y,z,sx,sy,sz,col,mat,ry,shape,tr)
  return P(name, Vector3.new(sx,sy,sz), CFrame.new(x,y,z)*CFrame.Angles(0,ry or 0,0), col, mat, shape, tr)
end
local function grain(x,y,z,len,ry,col) -- wood-grain texture strips
  for i=-2,2 do box("DeepGrain",x+math.sin(ry or 0)*i*0.55,y,z+math.cos(ry or 0)*i*0.55,len,0.09,0.16,col,Enum.Material.Wood,ry) end
end
local function shingles(x,y,z,w,ry,col)
  for r=0,3 do box("DeepShingle",x,y+r*0.85,z-r*0.7,w,0.22,1.5,col,Enum.Material.Slate,ry) end
end

local CORAL,TEAL,GOLD,WOOD,DARK,CREAM,GRASS,MOSS,DIRT = C(255,110,60),C(20,184,166),C(255,196,64),C(150,98,58),C(52,38,30),C(255,244,214),C(92,178,84),C(64,150,84),C(150,110,72)
-- modeled pine (wedge fronds, not discs/blobs) + oak (clustered puffs)
local function pine(x,z,s)
  P("DeepPineTrunk",Vector3.new(1.15*s,5*s,1.15*s),CFrame.new(x,2.5*s,z)*CFrame.Angles(0,0,math.pi/2),C(122,78,48),Enum.Material.Wood,"Cyl")
  for i=0,3 do P("DeepBarkStrip",Vector3.new(0.22*s,4.6*s,0.22*s),CFrame.new(x+math.cos(i*1.57)*0.58*s,2.5*s,z+math.sin(i*1.57)*0.58*s),C(92,56,34),Enum.Material.Wood) end
  for t=0,2 do local w=(9-t*2.3)*s; local cy=(6+t*2.9)*s
    P("DeepPineCore",Vector3.new(w*0.52,2.5*s,w*0.52),CFrame.new(x,cy,z),C(26,150,92),Enum.Material.Grass,"Ball")
    for i=0,5 do local a=i*math.pi/3+t*0.5
      P("DeepPineFrond",Vector3.new(w*0.52,1.2*s,w*0.7),CFrame.new(x+math.cos(a)*w*0.31,cy-0.55*s,z+math.sin(a)*w*0.31)*CFrame.Angles(math.sin(a)*0.58,-a,-math.cos(a)*0.58),t%2==0 and C(20,138,84) or C(44,172,104),Enum.Material.Grass,"Wedge") end
  end
  for i=1,5 do P("DeepPinecone",Vector3.new(0.55,0.85,0.55),CFrame.new(x+math.cos(i*2.4)*2.6*s,(5.4+i*0.8)*s,z+math.sin(i*2.4)*2.6*s),C(140,92,52),Enum.Material.Wood,"Ball") end
end
local function oak(x,z,s)
  P("DeepOakTrunk",Vector3.new(1.7*s,6*s,1.7*s),CFrame.new(x,3*s,z)*CFrame.Angles(0,0,math.pi/2),C(110,72,44),Enum.Material.Wood,"Cyl")
  for i=0,3 do local a=i*1.57+0.4
    P("DeepOakBranch",Vector3.new(0.6*s,4.8*s,0.6*s),CFrame.new(x+math.cos(a)*1.9*s,7.4*s,z+math.sin(a)*1.9*s)*CFrame.Angles(math.sin(a)*0.75,0,-math.cos(a)*0.75),C(110,72,44),Enum.Material.Wood,"Cyl") end
  for i=1,12 do local a=i*2.399; local r=(i%4)*1.7*s
    P("DeepOakPuff",Vector3.new((5-(i%3)*0.7)*s,(3.8-(i%3)*0.5)*s,(5-(i%3)*0.7)*s),CFrame.new(x+math.cos(a)*r,(10.6+(i%3)*1.6)*s,z+math.sin(a)*r),({C(52,178,92),C(84,198,96),C(36,158,84),C(120,210,100)})[1+i%4],Enum.Material.Grass,"Ball") end
  for i=1,6 do P("DeepAcorn",Vector3.new(0.5,0.7,0.5),CFrame.new(x+math.cos(i*2.1)*3.4*s,8.2*s,z+math.sin(i*2.1)*3.4*s),GOLD,Enum.Material.Wood,"Ball") end
end
-- hub edges only: clear of spawn corridor, yard lane (z~-0) and office lane
pine(-146,44,1.2); pine(-88,48,1.1); oak(-150,-22,1.15); oak(-84,-34,1.05); pine(-70,58,1.25); oak(-158,58,1.0)
-- ground variation: tint patches (DeepTint, never ground), dirt, moss, stones, ferns, mushrooms
for i=1,56 do local a=i*2.399; local gx=-118+math.cos(a)*(30+(i*13)%64); local gz=10+math.sin(a)*(26+(i*17)%52)
  if not (gx>-136 and gx<-100 and gz>12 and gz<36) then
    P("DeepTint",Vector3.new(5+(i%4)*2,0.14,4+(i%3)*1.6),CFrame.new(gx,0.16,gz)*CFrame.Angles(0,a,0),({GRASS,MOSS,DIRT,C(120,196,96)})[1+i%4],Enum.Material.Grass,"Ball",0.18) end end
for i=1,30 do local a=i*1.93; local gx=-118+math.cos(a)*(34+(i*11)%58); local gz=8+math.sin(a)*(28+(i*7)%48)
  for j=0,2 do P("DeepFern",Vector3.new(0.34,1.7,0.85),CFrame.new(gx+j*0.5,0.85,gz)*CFrame.Angles(0.35-j*0.35,a,0),j%2==0 and MOSS or GRASS,Enum.Material.Grass,"Wedge") end end
for i=1,22 do local a=i*2.7; P("DeepStone",Vector3.new(1.4+(i%3)*0.7,0.9,1.2+(i%2)*0.6),CFrame.new(-118+math.cos(a)*(32+(i*17)%60),0.45,10+math.sin(a)*(30+(i*13)%46))*CFrame.Angles(0,a,0),C(168,172,178),Enum.Material.Slate,"Ball") end
for i=1,14 do local a=i*3.1; local gx=-118+math.cos(a)*(36+(i*19)%50); local gz=6+math.sin(a)*(32+(i*11)%42)
  P("DeepMushStem",Vector3.new(0.55,0.9,0.55),CFrame.new(gx,0.45,gz)*CFrame.Angles(0,0,math.pi/2),CREAM,Enum.Material.SmoothPlastic,"Cyl")
  P("DeepMushCap",Vector3.new(1.5,0.8,1.5),CFrame.new(gx,1.05,gz),i%2==0 and CORAL or GOLD,Enum.Material.SmoothPlastic,"Ball") end
-- fallen logs with end rings + stumps with axe (edges)
local function fallenLog(x,z,ry)
  P("DeepFallenLog",Vector3.new(11,2.1,2.1),CFrame.new(x,1.05,z)*CFrame.Angles(0,ry,0),C(132,88,52),Enum.Material.Wood,"Cyl")
  for _,s in ipairs({-1,1}) do local ex=x+math.cos(ry)*5.55*s; local ez=z-math.sin(ry)*5.55*s
    P("DeepLogEnd",Vector3.new(0.3,1.95,1.95),CFrame.new(ex,1.05,ez)*CFrame.Angles(0,ry,0),C(240,204,150),Enum.Material.Wood,"Cyl")
    P("DeepLogRing",Vector3.new(0.34,1.15,1.15),CFrame.new(ex,1.05,ez)*CFrame.Angles(0,ry,0),C(196,150,96),Enum.Material.Wood,"Cyl") end
  for i=1,5 do P("DeepMossPatch",Vector3.new(1.6,0.5,1.4),CFrame.new(x-4+i*1.9,2.05,z+(i%2)*0.7-0.35),MOSS,Enum.Material.Grass,"Ball") end
end
fallenLog(-152,18,0.5); fallenLog(-76,-18,-0.4); fallenLog(-96,64,1.1)
for _,st in ipairs({{-142,-34},{-80,36}}) do
  P("DeepStump",Vector3.new(2.6,2.0,2.6),CFrame.new(st[1],1.0,st[2])*CFrame.Angles(0,0,math.pi/2),C(172,118,70),Enum.Material.Wood,"Cyl")
  P("DeepStumpTop",Vector3.new(2.45,0.25,2.45),CFrame.new(st[1],2.05,st[2])*CFrame.Angles(0,0,math.pi/2),C(240,204,150),Enum.Material.Wood,"Cyl")
  box("DeepAxeHandle",st[1]+0.5,3.4,st[2],0.28,3.2,0.28,WOOD,Enum.Material.Wood,0)
  P("DeepAxeHead",Vector3.new(1.5,1.0,0.35),CFrame.new(st[1]-0.15,2.35,st[2]),C(190,205,218),Enum.Material.Metal,"Wedge")
end
-- open mill-shed interior south: conveyor rollers, saw blade teeth, plank stacks w/ grain
local ix,iz=-118,-52
box("DeepMillFloor",ix,0.35,iz,28,0.7,18,C(176,124,78),Enum.Material.WoodPlanks); grain(ix,0.75,iz,26,0,C(130,86,50))
box("DeepMillBack",ix,7,iz-9,28,14,0.8,C(196,140,92),Enum.Material.WoodPlanks)
for i=-6,6 do box("DeepPlankSeam",ix+i*2.2,7,iz-8.5,0.18,13.6,0.15,C(150,100,60),Enum.Material.Wood) end
for _,s in ipairs({-1,1}) do box("DeepMillSide",ix+s*14,7,iz,0.8,14,18,C(182,128,84),Enum.Material.WoodPlanks) end
P("DeepMillRoof",Vector3.new(30,6.5,20),CFrame.new(ix,17.2,iz)*CFrame.Angles(0,math.pi/2,0),C(150,70,50),Enum.Material.Slate,"Wedge")
shingles(ix,15.4,iz+8,28,0,C(118,52,38))
for i=0,7 do P("DeepRoller",Vector3.new(0.9,5.6,5.6),CFrame.new(ix-10.5+i*3,2.2,iz+1)*CFrame.Angles(0,0,math.pi/2),C(120,130,145),Enum.Material.Metal,"Cyl") end
P("DeepConveyorLog",Vector3.new(16,2.3,2.3),CFrame.new(ix,4.1,iz+1),C(146,96,56),Enum.Material.Wood,"Cyl")
P("DeepSawBlade",Vector3.new(0.35,7.6,7.6),CFrame.new(ix+2,6.4,iz+1)*CFrame.Angles(0,0,math.pi/2),C(210,222,235),Enum.Material.Metal,"Cyl")
for i=0,15 do local a=i*math.pi/8; box("DeepSawTooth",ix+2,6.4+math.sin(a)*3.95,iz+1+math.cos(a)*3.95,0.4,0.75,0.75,C(180,195,212),Enum.Material.Metal) end
box("DeepSawGuard",ix+2,10.6,iz+1,1.6,1.6,8.6,CORAL,Enum.Material.Metal)
for s2=0,2 do for i=0,3 do box("DeepPlankStack",ix-9+s2*1.2,1.4+i*0.85,iz+6.4,11,0.7,2.6,C(232,190,130),Enum.Material.WoodPlanks) end
  grain(ix-9+s2*1.2,4.85,iz+6.4,10.4,0,C(190,150,96)) end
for i=1,6 do P("DeepSawdust",Vector3.new(2.6,1.1,2.6),CFrame.new(ix-8+i*3.4,0.9,iz-4.5+(i%2)*2),C(250,226,170),Enum.Material.Sand,"Ball") end
-- horizon ridge + cabins + modeled tree line (south/west/east, behind mill)
for i=0,6 do local mx=-230+i*62; P("DeepRidge",Vector3.new(72,34+(i%3)*10,42),CFrame.new(mx,14,-150-(i%2)*24)*CFrame.Angles(0,math.pi/2,0),C(74,140,92),Enum.Material.Grass,"Wedge") end
local function cabin(x,z,wall,roof)
  box("DeepCabinWall",x,5.5,z,19,11,14,wall,Enum.Material.WoodPlanks)
  P("DeepCabinRoof",Vector3.new(21,6,16),CFrame.new(x,14,z)*CFrame.Angles(0,math.pi/2,0),roof,Enum.Material.Slate,"Wedge")
  shingles(x,12.2,z+7,19,0,roof)
  for _,wx in ipairs({-5.5,5.5}) do box("DeepCabinWindow",x+wx,6.4,z+7.1,3.4,4,0.3,C(255,220,130),Enum.Material.Neon)
    box("DeepWindowCrossV",x+wx,6.4,z+7.3,0.28,4,0.16,CREAM,Enum.Material.Wood) end
  box("DeepCabinDoor",x,3.4,z+7.1,3.6,6.8,0.3,DARK,Enum.Material.Wood)
end
cabin(-196,-104,C(214,132,84),C(150,52,52)); cabin(-40,-112,C(150,200,170),C(70,90,140)); cabin(60,92,C(250,206,110),C(60,150,100))
for i=0,9 do if i%2==0 then pine(-215+i*46,-128-(i%2)*16,2.2+(i%3)*0.4) else oak(-215+i*46,-128-(i%2)*16,1.9+(i%3)*0.35) end end
local n=0; for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
print(string.format("DEEP logging detail parts=%d",n))
end
end)()

-- ============================================================
-- DETAIL WAVE F (deep round 2, visual-only, non-collide/query/touch,
-- CastShadow off): modeled wildlife + zone identity. Clear of spawn
-- corridor (x~-118,z 7..33), yard lane (z~0,x -107..-90), mill aisle
-- (x -120.8..-115.2,z -32..-15), office lane. No ground-named parts,
-- so the 14,852/14,852 ground audit is untouched.
-- F1 deer pair + fox + owl + rabbits at forest edges.
-- F2 waterwheel by the mill shed, drying racks, axe-throw target,
--    campfire ring, beehives, birdhouses, resin taps.
-- F3 carved totem at the redwood approach + mushroom fairy ring.
-- ============================================================
;(function()
local WS = game:GetService("Workspace")
if true then return end -- hub-compact: DeepDetailF mini props OFF
if WS:FindFirstChild("DeepDetailF") then return end
local root = Instance.new("Model"); root.Name = "DeepDetailF"; root.Parent = WS
local function P(name, size, cf, col, mat, shape, transp)
  local p = Instance.new("Part"); p.Name = name; p.Size = size; p.CFrame = cf
  p.Color, p.Material = NATURALIZE(p.Name, col, mat or Enum.Material.SmoothPlastic)
  if shape == "Ball" then p.Shape = Enum.PartType.Ball
  elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder
  elseif shape == "Wedge" then p.Shape = Enum.PartType.Wedge end
  p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
  p.CastShadow = false; p.Transparency = NAT_TRANSP(p.Name, p.Material, transp or 0)
  if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
  p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
  p.Parent = root; return p
end
local function C(r,g,b) return Color3.fromRGB(r,g,b) end
local function box(name,x,y,z,sx,sy,sz,col,mat,ry,shape,tr)
  return P(name, Vector3.new(sx,sy,sz), CFrame.new(x,y,z)*CFrame.Angles(0,ry or 0,0), col, mat, shape, tr)
end
local function beam(name, ax,ay,az, bx,by,bz, thick, col, mat)
  local a, b = Vector3.new(ax,ay,az), Vector3.new(bx,by,bz)
  return P(name, Vector3.new(thick,thick,(b-a).Magnitude),
    CFrame.lookAt((a+b)/2, b), col, mat or Enum.Material.Wood)
end
local CREAM, GOLD, CORAL, TEAL = C(255,244,214), C(255,196,64), C(255,110,60), C(20,184,166)
local WOOD, WOOD2, INK = C(150,98,58), C(104,70,42), C(36,28,22)

-- F1 deer: body/neck/head/ears/antlers/legs/tail/spots (doe + fawn)
local function deer(x, z, yaw, s, antlers)
  local c, sn = math.cos(yaw), math.sin(yaw)
  local function at(dx, dy, dz) return x + (dx*c + dz*sn)*s, dy*s, z + (-dx*sn + dz*c)*s end
  local coat, belly = C(196,138,88), C(244,226,196)
  local bx, by, bz = at(0, 3.1, 0)
  P("FDeerBody", Vector3.new(1.7*s,1.8*s,3.4*s), CFrame.new(bx,by,bz)*CFrame.Angles(0,yaw,0), coat, Enum.Material.SmoothPlastic, "Ball")
  local ux, uy, uz = at(0, 2.55, 0.15)
  P("FDeerBelly", Vector3.new(1.45*s,1.2*s,2.9*s), CFrame.new(ux,uy,uz)*CFrame.Angles(0,yaw,0), belly, Enum.Material.SmoothPlastic, "Ball")
  for i = 0, 5 do
    local px, py, pz = at((i%2==0 and -0.82 or 0.82), 3.45 - (i%3)*0.32, -0.9 + math.floor(i/2)*0.85)
    P("FDeerSpot", Vector3.new(0.16*s,0.42*s,0.55*s), CFrame.new(px,py,pz)*CFrame.Angles(0,yaw,0), CREAM, Enum.Material.SmoothPlastic, "Ball")
  end
  for _, lx in ipairs({-0.55, 0.55}) do for _, lz in ipairs({-1.25, 1.25}) do
    local ax, ay, az = at(lx, 2.5, lz); local hx, hy, hz = at(lx, 0.15, lz)
    beam("FDeerLeg", ax,ay,az, hx,hy,hz, 0.34*s, coat, Enum.Material.SmoothPlastic)
    local fx, fy, fz = at(lx, 0.18, lz + 0.18)
    box("FDeerHoof", fx,fy,fz, 0.4*s,0.3*s,0.62*s, INK, Enum.Material.SmoothPlastic, yaw)
  end end
  local nx, ny, nz = at(0, 3.7, 1.55); local hx, hy, hz = at(0, 5.15, 2.25)
  beam("FDeerNeck", nx,ny,nz, hx,hy,hz, 0.72*s, coat, Enum.Material.SmoothPlastic)
  P("FDeerHead", Vector3.new(0.95*s,1.0*s,1.55*s), CFrame.new(hx,hy+0.25*s,hz)*CFrame.Angles(0,yaw,0), coat, Enum.Material.SmoothPlastic, "Ball")
  local mx, my, mz = at(0, 5.2, 3.15)
  P("FDeerMuzzle", Vector3.new(0.62*s,0.6*s,0.85*s), CFrame.new(mx,my,mz)*CFrame.Angles(0,yaw,0), belly, Enum.Material.SmoothPlastic, "Ball")
  local ox, oy, oz = at(0, 5.32, 3.62)
  P("FDeerNose", Vector3.new(0.34*s,0.3*s,0.3*s), CFrame.new(ox,oy,oz), INK, Enum.Material.SmoothPlastic, "Ball")
  for _, sd in ipairs({-1, 1}) do
    local ex, ey, ez = at(sd*0.48, 5.62, 2.55)
    P("FDeerEye", Vector3.new(0.2*s,0.24*s,0.2*s), CFrame.new(ex,ey,ez), INK, Enum.Material.SmoothPlastic, "Ball")
    local rx, ry, rz = at(sd*0.72, 5.95, 2.05)
    P("FDeerEar", Vector3.new(0.85*s,0.5*s,0.18*s), CFrame.new(rx,ry,rz)*CFrame.Angles(0,yaw,sd*0.5), coat, Enum.Material.SmoothPlastic, "Wedge")
    if antlers then
      local ax2, ay2, az2 = at(sd*0.32, 6.05, 2.1)
      local bx2, by2, bz2 = at(sd*1.05, 7.6, 1.55)
      beam("FDeerAntler", ax2,ay2,az2, bx2,by2,bz2, 0.2*s, C(226,204,168), Enum.Material.Wood)
      for t = 1, 3 do
        local tx, ty, tz = at(sd*(0.32 + t*0.24), 6.05 + t*0.5, 2.1 - t*0.18)
        local ux2, uy2, uz2 = at(sd*(0.5 + t*0.24), 6.85 + t*0.5, 2.35 - t*0.18)
        beam("FDeerTine", tx,ty,tz, ux2,uy2,uz2, 0.13*s, C(226,204,168), Enum.Material.Wood)
      end
    end
  end
  local tx, ty, tz = at(0, 3.75, -1.85)
  P("FDeerTail", Vector3.new(0.5*s,1.0*s,0.4*s), CFrame.new(tx,ty,tz)*CFrame.Angles(0.5,yaw,0), belly, Enum.Material.SmoothPlastic, "Ball")
end
deer(-81, 59, 0.7, 1.0, true)
deer(-76.5, 53, 0.95, 0.62, false)
deer(33, -29, -0.8, 0.95, true)

-- F1 fox: orange coat, white chest/tail tip, pointed ears + snout
do
  local x, z, yaw = -88, -38, 0.5
  local c, sn = math.cos(yaw), math.sin(yaw)
  local function at(dx, dy, dz) return x + dx*c + dz*sn, dy, z - dx*sn + dz*c end
  local coat = C(240,128,52)
  local bx, by, bz = at(0, 1.55, 0)
  P("FFoxBody", Vector3.new(1.15,1.25,2.5), CFrame.new(bx,by,bz)*CFrame.Angles(0,yaw,0), coat, Enum.Material.SmoothPlastic, "Ball")
  local cx2, cy2, cz2 = at(0, 1.35, 0.85)
  P("FFoxChest", Vector3.new(0.95,1.05,1.1), CFrame.new(cx2,cy2,cz2)*CFrame.Angles(0,yaw,0), CREAM, Enum.Material.SmoothPlastic, "Ball")
  for _, lx in ipairs({-0.38, 0.38}) do for _, lz in ipairs({-0.85, 0.85}) do
    local ax, ay, az = at(lx, 1.25, lz); local hx, hy, hz = at(lx, 0.12, lz)
    beam("FFoxLeg", ax,ay,az, hx,hy,hz, 0.3, C(90,58,40), Enum.Material.SmoothPlastic)
  end end
  local hx, hy, hz = at(0, 2.35, 1.55)
  P("FFoxHead", Vector3.new(1.05,0.95,1.15), CFrame.new(hx,hy,hz)*CFrame.Angles(0,yaw,0), coat, Enum.Material.SmoothPlastic, "Ball")
  local mx, my, mz = at(0, 2.18, 2.45)
  P("FFoxSnout", Vector3.new(0.55,0.5,1.0), CFrame.new(mx,my,mz)*CFrame.Angles(0,yaw,0), CREAM, Enum.Material.SmoothPlastic, "Wedge")
  for _, sd in ipairs({-1, 1}) do
    local ex, ey, ez = at(sd*0.42, 3.15, 1.35)
    P("FFoxEar", Vector3.new(0.5,0.95,0.2), CFrame.new(ex,ey,ez)*CFrame.Angles(0,yaw,sd*0.22), coat, Enum.Material.SmoothPlastic, "Wedge")
    local yx, yy, yz = at(sd*0.36, 2.5, 2.05)
    P("FFoxEye", Vector3.new(0.17,0.2,0.17), CFrame.new(yx,yy,yz), INK, Enum.Material.SmoothPlastic, "Ball")
  end
  local tx, ty, tz = at(0, 1.8, -1.9)
  P("FFoxTail", Vector3.new(0.95,1.05,2.0), CFrame.new(tx,ty,tz)*CFrame.Angles(-0.45,yaw,0), coat, Enum.Material.SmoothPlastic, "Ball")
  local wx, wy, wz = at(0, 2.35, -2.75)
  P("FFoxTailTip", Vector3.new(0.8,0.85,0.9), CFrame.new(wx,wy,wz)*CFrame.Angles(-0.45,yaw,0), CREAM, Enum.Material.SmoothPlastic, "Ball")
end

-- F1 owl on a branch post + rabbits by the oak edge
do
  local x, z = -96, 58
  P("FOwlPost", Vector3.new(0.85,7.5,0.85), CFrame.new(x,3.75,z)*CFrame.Angles(0,0,math.pi/2), WOOD2, Enum.Material.Wood, "Cyl")
  beam("FOwlBranch", x-2.6,7.3,z, x+2.6,7.7,z+0.4, 0.5, WOOD, Enum.Material.Wood)
  P("FOwlBody", Vector3.new(1.7,2.3,1.5), CFrame.new(x,8.9,z+0.2), C(150,104,72), Enum.Material.SmoothPlastic, "Ball")
  P("FOwlBelly", Vector3.new(1.25,1.7,0.7), CFrame.new(x,8.65,z+0.85), CREAM, Enum.Material.SmoothPlastic, "Ball")
  for _, sd in ipairs({-1, 1}) do
    P("FOwlWing", Vector3.new(0.35,1.9,1.25), CFrame.new(x+sd*0.9,8.85,z+0.1)*CFrame.Angles(0,0,sd*0.18), C(118,80,54), Enum.Material.SmoothPlastic, "Wedge")
    P("FOwlEyeDisc", Vector3.new(0.72,0.72,0.24), CFrame.new(x+sd*0.42,9.85,z+0.78), CREAM, Enum.Material.SmoothPlastic, "Ball")
    P("FOwlEye", Vector3.new(0.3,0.3,0.2), CFrame.new(x+sd*0.42,9.85,z+0.95), INK, Enum.Material.SmoothPlastic, "Ball")
    P("FOwlTuft", Vector3.new(0.34,0.85,0.2), CFrame.new(x+sd*0.62,10.55,z+0.25)*CFrame.Angles(0,0,sd*-0.35), C(118,80,54), Enum.Material.SmoothPlastic, "Wedge")
    beam("FOwlFoot", x+sd*0.42,7.95,z+0.35, x+sd*0.42,7.45,z+0.45, 0.22, GOLD, Enum.Material.SmoothPlastic)
  end
  P("FOwlBeak", Vector3.new(0.42,0.5,0.55), CFrame.new(x,9.42,z+0.95)*CFrame.Angles(math.pi,0,0), GOLD, Enum.Material.SmoothPlastic, "Wedge")
end
local function rabbit(x, z, yaw)
  local c, sn = math.cos(yaw), math.sin(yaw)
  local function at(dx, dy, dz) return x + dx*c + dz*sn, dy, z - dx*sn + dz*c end
  local bx, by, bz = at(0, 0.85, 0)
  P("FRabbitBody", Vector3.new(1.15,1.15,1.7), CFrame.new(bx,by,bz)*CFrame.Angles(0,yaw,0), C(214,206,198), Enum.Material.SmoothPlastic, "Ball")
  local hx, hy, hz = at(0, 1.55, 0.95)
  P("FRabbitHead", Vector3.new(0.95,0.9,0.95), CFrame.new(hx,hy,hz), C(226,218,210), Enum.Material.SmoothPlastic, "Ball")
  for _, sd in ipairs({-1, 1}) do
    local ex, ey, ez = at(sd*0.3, 2.75, 0.8)
    P("FRabbitEar", Vector3.new(0.34,1.7,0.16), CFrame.new(ex,ey,ez)*CFrame.Angles(-0.18,yaw,sd*0.16), C(214,206,198), Enum.Material.SmoothPlastic, "Ball")
    local ix, iy, iz = at(sd*0.3, 2.7, 0.92)
    P("FRabbitEarPink", Vector3.new(0.18,1.25,0.1), CFrame.new(ix,iy,iz)*CFrame.Angles(-0.18,yaw,sd*0.16), C(255,170,190), Enum.Material.SmoothPlastic, "Ball")
    local yx, yy, yz = at(sd*0.34, 1.7, 1.35)
    P("FRabbitEye", Vector3.new(0.16,0.18,0.16), CFrame.new(yx,yy,yz), INK, Enum.Material.SmoothPlastic, "Ball")
  end
  local tx, ty, tz = at(0, 1.0, -0.95)
  P("FRabbitTail", Vector3.new(0.62,0.62,0.62), CFrame.new(tx,ty,tz), CREAM, Enum.Material.SmoothPlastic, "Ball")
end
rabbit(25, 35, -0.6); rabbit(28.5, 31.5, 0.4); rabbit(-60, -44, 1.1)

-- F2 waterwheel beside the open mill shed (rim/spokes/paddles/hub)
do
  local x, y, z, r = -135.5, 6.2, -52, 5.6
  for i = 0, 15 do
    local a = i / 16 * math.pi * 2
    box("FWheelRim", x, y + math.sin(a)*r, z + math.cos(a)*r, 0.85, 1.15, 2.35, WOOD2, Enum.Material.Wood, 0)
    box("FWheelPaddle", x, y + math.sin(a)*(r+0.55), z + math.cos(a)*(r+0.55), 1.7, 0.32, 1.9, WOOD, Enum.Material.WoodPlanks, 0)
    if i % 2 == 0 then
      beam("FWheelSpoke", x, y, z, x, y + math.sin(a)*(r-0.4), z + math.cos(a)*(r-0.4), 0.42, WOOD, Enum.Material.Wood)
    end
  end
  P("FWheelHub", Vector3.new(2.4,1.7,1.7), CFrame.new(x,y,z), C(120,84,50), Enum.Material.Wood, "Cyl")
  beam("FWheelAxle", x+0.8,y,z, x+4.2,y,z, 0.55, C(90,96,110), Enum.Material.Metal)
  for _, sd in ipairs({-1, 1}) do
    beam("FWheelLeg", x-0.9,0.2,z+sd*3.4, x-0.9,y-0.4,z, 0.6, WOOD2, Enum.Material.Wood)
  end
  for i = 0, 5 do
    P("FWheelFoam", Vector3.new(2.2,0.4,1.3), CFrame.new(x-0.4+(i%3)*0.9, 0.42, z-3.6+i*1.45), CREAM, Enum.Material.SmoothPlastic, "Ball", 0.15)
  end
end

-- F2 lumber drying racks (sticker strips between plank layers)
for _, rack in ipairs({{-86,-18,0.12},{-74,-20,-0.08},{60,14,0.3}}) do
  local x, z, ry = rack[1], rack[2], rack[3]
  for layer = 0, 3 do
    for i = 0, 3 do
      box("FRackPlank", x, 0.85 + layer*0.95, z - 2.4 + i*1.6, 13, 0.55, 1.35,
        layer % 2 == 0 and C(232,190,130) or C(218,172,112), Enum.Material.WoodPlanks, ry)
    end
    for _, sx in ipairs({-5, 0, 5}) do
      box("FRackSticker", x + sx, 1.32 + layer*0.95, z, 0.5, 0.42, 6.4, WOOD2, Enum.Material.Wood, ry)
    end
  end
  box("FRackTarp", x, 4.85, z, 13.6, 0.3, 7.0, TEAL, Enum.Material.Fabric, ry)
end

-- F2 axe-throwing target: stump slab + painted rings + stuck axes
do
  local x, z = -100, -30
  P("FTargetSlab", Vector3.new(1.1,6.4,6.4), CFrame.new(x,3.4,z), C(226,192,142), Enum.Material.Wood, "Cyl")
  for i, ring in ipairs({{5.3,CORAL},{3.9,CREAM},{2.5,TEAL},{1.25,GOLD}}) do
    P("FTargetRing", Vector3.new(0.28,ring[1],ring[1]), CFrame.new(x+0.62,3.4,z), ring[2], Enum.Material.SmoothPlastic, "Cyl")
  end
  for _, leg in ipairs({-2.2, 2.2}) do
    beam("FTargetLeg", x-0.4,3.2,z+leg, x-2.4,0.15,z+leg*1.25, 0.5, WOOD2, Enum.Material.Wood)
  end
  for i, off in ipairs({{0.7,0.9},{-1.3,-0.6}}) do
    beam("FTargetAxeHandle", x+0.75,3.4+off[2],z+off[1], x+3.6,4.5+off[2],z+off[1]+0.5, 0.3, WOOD, Enum.Material.Wood)
    box("FTargetAxeHead", x+0.95,3.4+off[2],z+off[1], 0.75,1.05,0.4, C(190,205,218), Enum.Material.Metal, 0, "Wedge")
  end
end

-- F2 campfire ring: stones, teepee logs, neon flames, log benches
do
  local x, z = -90, 57
  for i = 0, 11 do
    local a = i / 12 * math.pi * 2
    P("FFireStone", Vector3.new(1.15,0.85,0.95), CFrame.new(x+math.cos(a)*3.1,0.45,z+math.sin(a)*3.1)*CFrame.Angles(0,-a,0),
      C(150,156,164), Enum.Material.Slate, "Ball")
  end
  for i = 0, 5 do
    local a = i / 6 * math.pi * 2
    beam("FFireLog", x+math.cos(a)*1.9,0.35,z+math.sin(a)*1.9, x,2.5,z, 0.42, WOOD2, Enum.Material.Wood)
  end
  P("FFlameOuter", Vector3.new(2.3,3.6,2.3), CFrame.new(x,2.1,z), C(255,120,40), Enum.Material.Neon, "Wedge", 0.18)
  P("FFlameInner", Vector3.new(1.35,2.6,1.35), CFrame.new(x,1.9,z)*CFrame.Angles(0,0.7,0), C(255,206,80), Enum.Material.Neon, "Wedge", 0.1)
  for i = 0, 7 do
    P("FFireEmber", Vector3.new(0.34,0.34,0.34),
      CFrame.new(x+math.sin(i*2.4)*1.1, 3.6+(i%4)*0.85, z+math.cos(i*2.4)*1.1), GOLD, Enum.Material.Neon, "Ball", 0.2)
  end
  for _, bench in ipairs({{x-6.4,z,0},{x+6.4,z,0},{x,z+6.4,math.pi/2}}) do
    P("FFireBench", Vector3.new(7.5,1.5,1.5), CFrame.new(bench[1],0.85,bench[2])*CFrame.Angles(0,bench[3],0), WOOD, Enum.Material.Wood, "Cyl")
    for _, e in ipairs({-3.4, 3.4}) do
      local ex = bench[3] == 0 and bench[1]+e or bench[1]
      local ez = bench[3] == 0 and bench[2] or bench[2]+e
      P("FFireBenchEnd", Vector3.new(0.3,1.36,1.36), CFrame.new(ex,0.85,ez)*CFrame.Angles(0,bench[3],0), C(240,204,150), Enum.Material.Wood, "Cyl")
    end
  end
end

-- F2 beehives (stacked boxes + roof + bee dots) + birdhouses
for _, hive in ipairs({{41,-37},{45,-33},{-58,40}}) do
  local x, z = hive[1], hive[2]
  for i = 0, 2 do
    box("FHiveBox", x, 0.85 + i*1.25, z, 2.9, 1.15, 2.9, i%2==0 and GOLD or C(255,226,150), Enum.Material.WoodPlanks, i*0.06)
  end
  P("FHiveRoof", Vector3.new(3.7,1.5,3.7), CFrame.new(x,4.95,z)*CFrame.Angles(0,math.pi/2,0), CORAL, Enum.Material.Slate, "Wedge")
  box("FHiveDoor", x, 0.75, z+1.48, 1.5, 0.5, 0.16, INK, Enum.Material.Wood)
  for i = 0, 6 do
    P("FBee", Vector3.new(0.34,0.3,0.44),
      CFrame.new(x+math.sin(i*2.7)*2.6, 2.2+(i%3)*0.8, z+2.2+math.cos(i*2.7)*1.2), GOLD, Enum.Material.Neon, "Ball")
  end
end
for _, bh in ipairs({{-104,44,CORAL},{-84,34,TEAL},{64,-24,GOLD},{96,26,CORAL}}) do
  local x, z, col = bh[1], bh[2], bh[3]
  P("FBirdPole", Vector3.new(0.55,8.5,0.55), CFrame.new(x,4.25,z)*CFrame.Angles(0,0,math.pi/2), WOOD2, Enum.Material.Wood, "Cyl")
  box("FBirdHouse", x, 9.6, z, 2.5, 2.7, 2.5, col, Enum.Material.WoodPlanks)
  P("FBirdRoof", Vector3.new(3.3,1.6,3.3), CFrame.new(x,11.6,z)*CFrame.Angles(0,math.pi/2,0), CREAM, Enum.Material.Slate, "Wedge")
  P("FBirdHole", Vector3.new(0.95,0.95,0.24), CFrame.new(x,9.95,z+1.28), INK, Enum.Material.SmoothPlastic, "Ball")
  beam("FBirdPerch", x,9.05,z+1.2, x,9.05,z+2.3, 0.2, WOOD, Enum.Material.Wood)
  P("FBirdBody", Vector3.new(0.72,0.8,1.15), CFrame.new(x,9.65,z+2.0), TEAL, Enum.Material.SmoothPlastic, "Ball")
  P("FBirdHead", Vector3.new(0.58,0.55,0.6), CFrame.new(x,10.25,z+2.35), C(255,170,60), Enum.Material.SmoothPlastic, "Ball")
  P("FBirdBeak", Vector3.new(0.26,0.26,0.6), CFrame.new(x,10.18,z+2.95)*CFrame.Angles(math.pi,0,0), CORAL, Enum.Material.SmoothPlastic, "Wedge")
end

-- F2 resin taps: spile + bucket on pine-edge trunks (standalone posts)
for _, tap in ipairs({{-52,-36},{-44,30},{13,43}}) do
  local x, z = tap[1], tap[2]
  P("FTapTrunk", Vector3.new(2.0,11,2.0), CFrame.new(x,5.5,z)*CFrame.Angles(0,0,math.pi/2), C(122,78,48), Enum.Material.Wood, "Cyl")
  for i = 0, 3 do
    P("FTapBark", Vector3.new(0.3,10.4,0.3), CFrame.new(x+math.cos(i*1.57)*1.02,5.5,z+math.sin(i*1.57)*1.02), C(92,56,34), Enum.Material.Wood)
  end
  for t = 0, 2 do
    local w = 8.5 - t*2.1
    P("FTapCanopy", Vector3.new(w*0.55,2.3,w*0.55), CFrame.new(x,12.4+t*2.6,z), C(26,150,92), Enum.Material.Grass, "Ball")
    for i = 0, 5 do
      local a = i*math.pi/3 + t*0.5
      P("FTapFrond", Vector3.new(w*0.5,1.1,w*0.66),
        CFrame.new(x+math.cos(a)*w*0.3, 11.9+t*2.6, z+math.sin(a)*w*0.3)*CFrame.Angles(math.sin(a)*0.58,-a,-math.cos(a)*0.58),
        C(20,138,84), Enum.Material.Grass, "Wedge")
    end
  end
  beam("FTapSpile", x,4.6,z+0.8, x,4.25,z+2.0, 0.24, C(190,205,218), Enum.Material.Metal)
  P("FTapBucket", Vector3.new(1.5,1.7,1.5), CFrame.new(x,3.15,z+2.15)*CFrame.Angles(0,0,math.pi/2), CORAL, Enum.Material.Metal, "Cyl")
  P("FTapSap", Vector3.new(1.25,0.22,1.25), CFrame.new(x,3.95,z+2.15)*CFrame.Angles(0,0,math.pi/2), GOLD, Enum.Material.Neon, "Cyl")
end

-- F3 carved totem at redwood approach: stacked faces, wings, beaks
do
  local x, z = 97, -15
  local faces = {
    {C(240,110,70), C(255,244,214)}, {C(20,184,166), C(255,196,64)},
    {C(255,196,64), C(200,70,60)}, {C(120,90,200), C(255,244,214)},
  }
  P("FTotemBase", Vector3.new(4.6,1.4,4.6), CFrame.new(x,0.7,z)*CFrame.Angles(0,0,math.pi/2), C(150,156,164), Enum.Material.Slate, "Cyl")
  for i, f in ipairs(faces) do
    local y = 3.1 + (i-1)*3.6
    P("FTotemSeg", Vector3.new(3.3,3.5,3.3), CFrame.new(x,y,z)*CFrame.Angles(0,0,math.pi/2), f[1], Enum.Material.Wood, "Cyl")
    for _, sd in ipairs({-1, 1}) do
      P("FTotemEye", Vector3.new(0.85,0.85,0.4), CFrame.new(x+sd*0.85,y+0.65,z+1.62), CREAM, Enum.Material.SmoothPlastic, "Ball")
      P("FTotemPupil", Vector3.new(0.42,0.42,0.3), CFrame.new(x+sd*0.85,y+0.65,z+1.85), INK, Enum.Material.SmoothPlastic, "Ball")
      P("FTotemWing", Vector3.new(3.6,1.7,0.4), CFrame.new(x+sd*3.1,y+0.5,z-0.3)*CFrame.Angles(0,sd*0.25,sd*0.38), f[2], Enum.Material.Wood, "Wedge")
    end
    P("FTotemBeak", Vector3.new(1.0,1.15,1.5), CFrame.new(x,y-0.55,z+1.95)*CFrame.Angles(math.pi,0,0), f[2], Enum.Material.Wood, "Wedge")
    box("FTotemMouth", x, y-1.35, z+1.6, 1.9, 0.42, 0.3, INK, Enum.Material.Wood)
  end
  P("FTotemCrest", Vector3.new(0.5,3.2,2.2), CFrame.new(x,16.6,z), CORAL, Enum.Material.Wood, "Wedge")
end

-- F3 mushroom fairy ring + glow dots at oak/redwood seam
for i = 0, 11 do
  local a = i / 12 * math.pi * 2
  local x, z = 88 + math.cos(a)*7.5, 18 + math.sin(a)*7.5
  local s = 0.8 + (i % 3) * 0.35
  P("FFairyStem", Vector3.new(0.55*s,1.1*s,0.55*s), CFrame.new(x,0.55*s,z)*CFrame.Angles(0,0,math.pi/2), CREAM, Enum.Material.SmoothPlastic, "Cyl")
  P("FFairyCap", Vector3.new(1.8*s,0.95*s,1.8*s), CFrame.new(x,1.3*s,z), i%2==0 and CORAL or TEAL, Enum.Material.Neon, "Ball", 0.08)
  P("FFairyDot", Vector3.new(0.34,0.34,0.34), CFrame.new(x,2.5*s,z), GOLD, Enum.Material.Neon, "Ball", 0.25)
end

local n = 0; for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
print(string.format("DEEP-F logging detail parts=%d", n))
end)()

-- ===== DEEP-G detail loops x3 (non-collide, clear of lanes) =====
;(function() if true then return end -- hub-compact: DEEP-G mini props OFF
	local g = Instance.new("Folder"); g.Name = "DeepG"; g.Parent = world
	local INK = Color3.fromRGB(34,30,28)
	-- G1 bear + cub at the stream bank (modeled, off-path)
	local function bear(x,z,s,col)
		ball(g,"GBearBody",Vector3.new(4.6*s,3.4*s,3.0*s),Vector3.new(x,2.6*s,z),col,Enum.Material.Fabric,false)
		ball(g,"GBearHead",Vector3.new(2.3*s,2.1*s,2.1*s),Vector3.new(x+2.9*s,3.9*s,z),col,Enum.Material.Fabric,false)
		ball(g,"GBearMuzzle",Vector3.new(1.5*s,1.05*s,1.25*s),Vector3.new(x+4.05*s,3.55*s,z),Color3.fromRGB(214,178,138),Enum.Material.Fabric,false)
		ball(g,"GBearNose",Vector3.new(0.5*s,0.4*s,0.55*s),Vector3.new(x+4.75*s,3.85*s,z),INK,Enum.Material.SmoothPlastic,false)
		for _,sd in ipairs({-1,1}) do
			ball(g,"GBearEar",Vector3.new(0.85*s,0.85*s,0.45*s),Vector3.new(x+2.45*s,5.0*s,z+sd*0.85*s),col,Enum.Material.Fabric,false)
			ball(g,"GBearEye",Vector3.new(0.34*s,0.34*s,0.2*s),Vector3.new(x+3.85*s,4.35*s,z+sd*0.62*s),INK,Enum.Material.SmoothPlastic,false)
			for _,dx in ipairs({-1.55,1.55}) do
				cyl(g,"GBearLeg",2.5*s,1.15*s,Vector3.new(x+dx*s,1.25*s,z+sd*1.05*s),col,Enum.Material.Fabric,false)
				ball(g,"GBearPaw",Vector3.new(1.5*s,0.7*s,1.25*s),Vector3.new(x+(dx+0.35)*s,0.35*s,z+sd*1.05*s),col,Enum.Material.Fabric,false)
			end
		end
		ball(g,"GBearTail",Vector3.new(0.9*s,0.9*s,0.9*s),Vector3.new(x-2.45*s,3.1*s,z),col,Enum.Material.Fabric,false)
	end
	bear(-38, 46, 1.15, Color3.fromRGB(122,82,52))
	bear(-30.5, 50.5, 0.62, Color3.fromRGB(146,102,66))
	-- G2 log crane at lumber-yard edge (A-frame, cable, hanging log)
	do local x, z = -88, -50 -- clear south mill yard (render critique x2: campfire, then canopy)
		for _,sd in ipairs({-1,1}) do
			beam(g,"GCraneLeg",Vector3.new(x-5,0,z+sd*4.5),Vector3.new(x,15,z),0.85,WOOD_DARK,Enum.Material.Wood,false)
			beam(g,"GCraneLeg",Vector3.new(x+5,0,z+sd*4.5),Vector3.new(x,15,z),0.85,WOOD_DARK,Enum.Material.Wood,false)
			beam(g,"GCraneBrace",Vector3.new(x-3.4,4.6,z+sd*3.1),Vector3.new(x+3.4,4.6,z+sd*3.1),0.4,WOOD,Enum.Material.Wood,false)
		end
		beam(g,"GCraneBoom",Vector3.new(x,15,z),Vector3.new(x+11,12.5,z),0.7,WOOD_DARK,Enum.Material.Wood,false)
		cyl(g,"GCraneWinch",1.6,2.0,Vector3.new(x-4.4,2.2,z),Color3.fromRGB(196,90,60),Enum.Material.Metal,false,Vector3.new(90,0,0))
		beam(g,"GCraneCable",Vector3.new(x+10.6,12.6,z),Vector3.new(x+10.6,7.6,z),0.14,INK,Enum.Material.Metal,false)
		for _,dx in ipairs({-2.6,2.6}) do beam(g,"GCraneSling",Vector3.new(x+10.6,7.6,z),Vector3.new(x+10.6+dx,5.9,z),0.16,Color3.fromRGB(196,170,120),Enum.Material.Fabric,false) end
		cyl(g,"GCraneLog",8.5,2.3,Vector3.new(x+10.6,5.2,z),Color3.fromRGB(140,96,58),Enum.Material.Wood,false,Vector3.new(0,0,90))
		for _,dx in ipairs({-4.3,4.3}) do cyl(g,"GCraneLogEnd",0.35,2.0,Vector3.new(x+10.6+dx,5.2,z),Color3.fromRGB(232,205,160),Enum.Material.Wood,false,Vector3.new(0,0,90)) end
		ball(g,"GCraneHook",Vector3.new(0.7,0.9,0.7),Vector3.new(x+10.6,7.9,z),Color3.fromRGB(90,96,110),Enum.Material.Metal,false)
	end
	-- G3 autumn maple row along path edge (vibrant, clear of |z|<9 path)
	for i=0,7 do
		local x = -62 + i*17; local z = (i%2==0) and 15.5 or -15.5
		local col = ({Color3.fromRGB(240,120,52),Color3.fromRGB(232,72,58),Color3.fromRGB(250,178,60),Color3.fromRGB(214,92,120)})[1+(i%4)]
		cyl(g,"GMapleTrunk",6.5,1.25,Vector3.new(x,3.25,z),Color3.fromRGB(110,74,46),Enum.Material.Wood,false)
		for _,b in ipairs({{-2.4,8.6,0},{2.4,8.9,0.8},{0,9.8,-2.0}}) do
			beam(g,"GMapleBranch",Vector3.new(x,5.6,z),Vector3.new(x+b[1],b[2],z+b[3]),0.42,Color3.fromRGB(110,74,46),Enum.Material.Wood,false)
		end
		ball(g,"GMapleCanopy",Vector3.new(9.5,5.6,9.5),Vector3.new(x,11.4,z),col,Enum.Material.Grass,false)
		ball(g,"GMapleCanopyTop",Vector3.new(6.8,4.4,6.8),Vector3.new(x+0.8,14.0,z-0.5),col,Enum.Material.Grass,false)
		for j=1,6 do local a=j*1.05
			ball(g,"GMapleLeafFall",Vector3.new(0.85,0.28,0.85),Vector3.new(x+math.cos(a)*4.6,0.55,z+math.sin(a)*4.6),col,Enum.Material.Grass,false)
		end
	end
	local n=0; for _,d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n+=1; d.CanCollide=false; d.CanQuery=false end end
	print(string.format("DEEP-G logging detail parts=%d", n))
end)()

-- ===== DEEP-H detail loops x3 (non-collide, clear of lanes) =====
;(function() if true then return end -- hub-compact: DEEP-H mini props OFF
	local g = Instance.new("Folder"); g.Name = "DeepH"; g.Parent = world
	local INK = Color3.fromRGB(34, 30, 28)
	-- H1 log flume: raised channel, water, floating logs, trestles
	do local x, z = 18, 54 -- LOOP4: occupancy audit clear strip z48-64 x16-64
		for i = 0, 5 do
			local fx = x + i * 7.5
			part(g, "HFlumeBed", Vector3.new(7.6, 0.5, 3.6), Vector3.new(fx, 4.6 - i * 0.35, z), WOOD_DARK, Enum.Material.WoodPlanks, nil, false)
			part(g, "HFlumeWater", Vector3.new(7.6, 0.35, 2.9), Vector3.new(fx, 5.0 - i * 0.35, z), Color3.fromRGB(70, 180, 235), Enum.Material.Glass, nil, false, 0.3)
			for _, sd in ipairs({ -1, 1 }) do
				part(g, "HFlumeWall", Vector3.new(7.6, 1.5, 0.45), Vector3.new(fx, 5.3 - i * 0.35, z + sd * 1.8), WOOD, Enum.Material.WoodPlanks, nil, false)
				beam(g, "HFlumeLeg", Vector3.new(fx - 2.6, 0, z + sd * 2.4), Vector3.new(fx, 4.5 - i * 0.35, z + sd * 1.4), 0.55, WOOD_DARK, Enum.Material.Wood, false)
			end
			if i % 2 == 0 then
				cyl(g, "HFlumeLog", 5.6, 1.5, Vector3.new(fx, 5.45 - i * 0.35, z), Color3.fromRGB(140, 96, 58), Enum.Material.Wood, false, Vector3.new(0, 90, 90))
				cyl(g, "HFlumeLogEnd", 0.3, 1.3, Vector3.new(fx + 2.85, 5.45 - i * 0.35, z), Color3.fromRGB(232, 205, 160), Enum.Material.Wood, false, Vector3.new(0, 90, 90))
			end
		end
		ball(g, "HFlumeSplash", Vector3.new(4.6, 1.1, 4.6), Vector3.new(x + 42, 1.2, z), Color3.fromRGB(190, 232, 255), Enum.Material.Glass, false, 0.35)
	end
	-- H2 picnic set: checkered top, benches, mugs, pie, lantern
	do local x, z = -96, -36
		for i = 0, 3 do for j = 0, 1 do
			part(g, "HPicnicCheck", Vector3.new(1.9, 0.35, 1.9), Vector3.new(x - 2.85 + i * 1.9, 3.05, z - 0.95 + j * 1.9),
				(i + j) % 2 == 0 and Color3.fromRGB(226, 72, 64) or Color3.fromRGB(255, 248, 235), Enum.Material.Fabric, nil, false)
		end end
		part(g, "HPicnicTop", Vector3.new(8.4, 0.4, 4.4), Vector3.new(x, 2.8, z), WOOD_LIGHT, Enum.Material.WoodPlanks, nil, false)
		for _, sd in ipairs({ -1, 1 }) do
			part(g, "HPicnicBench", Vector3.new(8.4, 0.4, 1.5), Vector3.new(x, 1.6, z + sd * 3.4), WOOD, Enum.Material.WoodPlanks, nil, false)
			for _, dx in ipairs({ -3.4, 3.4 }) do
				beam(g, "HPicnicLeg", Vector3.new(x + dx, 0, z + sd * 4.0), Vector3.new(x + dx * 0.7, 2.8, z), 0.5, WOOD_DARK, Enum.Material.Wood, false)
			end
		end
		cyl(g, "HPicnicPie", 0.7, 2.6, Vector3.new(x - 1.6, 3.55, z), Color3.fromRGB(214, 140, 64), Enum.Material.SmoothPlastic, false)
		ball(g, "HPicnicPieTop", Vector3.new(2.2, 0.8, 2.2), Vector3.new(x - 1.6, 3.95, z), Color3.fromRGB(240, 180, 96), Enum.Material.SmoothPlastic, false)
		for i, mc in ipairs({ Color3.fromRGB(52, 150, 220), Color3.fromRGB(240, 170, 52), Color3.fromRGB(90, 200, 120) }) do
			cyl(g, "HPicnicMug", 0.95, 0.85, Vector3.new(x + 1.2 + i * 1.15, 3.7, z + (i % 2 == 0 and 0.9 or -0.9)), mc, Enum.Material.SmoothPlastic, false)
		end
		part(g, "HPicnicLantern", Vector3.new(1.0, 1.5, 1.0), Vector3.new(x + 3.4, 4.0, z), Color3.fromRGB(255, 206, 110), Enum.Material.Neon, nil, false)
		part(g, "HPicnicLanternCap", Vector3.new(1.4, 0.35, 1.4), Vector3.new(x + 3.4, 4.95, z), INK, Enum.Material.Metal, nil, false)
	end
	-- H3 beaver dam + beaver (sticks, mud, flat tail, teeth)
	do local x, z = 72, 56 -- LOOP5: east of flume splash, clear of hedge
		for i = 0, 9 do
			local a = i * 0.85
			beam(g, "HDamStick", Vector3.new(x - 7 + i * 1.55, 0.4, z + math.sin(a) * 1.6),
				Vector3.new(x - 5.4 + i * 1.55, 2.5 + (i % 3) * 0.5, z + math.cos(a) * 1.6), 0.42,
				i % 2 == 0 and WOOD_DARK or WOOD, Enum.Material.Wood, false)
		end
		ball(g, "HDamMud", Vector3.new(13, 1.7, 3.8), Vector3.new(x, 0.65, z), Color3.fromRGB(110, 82, 56), Enum.Material.Ground, false)
		ball(g, "HBeaverBody", Vector3.new(3.6, 2.5, 2.5), Vector3.new(x + 3.4, 3.9, z + 2.2), Color3.fromRGB(128, 88, 54), Enum.Material.Fabric, false)
		ball(g, "HBeaverHead", Vector3.new(1.9, 1.7, 1.8), Vector3.new(x + 5.5, 4.9, z + 2.2), Color3.fromRGB(140, 98, 62), Enum.Material.Fabric, false)
		part(g, "HBeaverTail", Vector3.new(3.0, 0.4, 1.7), Vector3.new(x + 0.6, 2.5, z + 1.2), Color3.fromRGB(84, 60, 44), Enum.Material.SmoothPlastic, nil, false, 0, Vector3.new(0, 0, 14))
		part(g, "HBeaverTeeth", Vector3.new(0.5, 0.75, 0.7), Vector3.new(x + 6.35, 3.55, z + 1.2), Color3.fromRGB(255, 252, 240), Enum.Material.SmoothPlastic, nil, false)
		for _, sd in ipairs({ -1, 1 }) do
			ball(g, "HBeaverEye", Vector3.new(0.32, 0.32, 0.2), Vector3.new(x + 6.05, 4.45, z + 1.2 + sd * 0.55), INK, Enum.Material.SmoothPlastic, false)
			ball(g, "HBeaverEar", Vector3.new(0.65, 0.65, 0.35), Vector3.new(x + 5.0, 4.95, z + 1.2 + sd * 0.7), Color3.fromRGB(110, 76, 48), Enum.Material.Fabric, false)
		end
		cyl(g, "HBeaverStick", 3.4, 0.5, Vector3.new(x + 6.6, 3.2, z + 1.2), WOOD_LIGHT, Enum.Material.Wood, false, Vector3.new(0, 0, 68))
	end
	local n = 0; for _, d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n += 1; d.CanCollide = false; d.CanQuery = false end end
	print(string.format("DEEP-H logging detail parts=%d", n))
end)()

-- ===== DEEP-I: tethered hot-air balloon skyline + hazard winch.
-- Balloon high (no lane collision), vibrant striped envelope.
;(function()
	local g = Instance.new("Folder"); g.Name = "DeepI"; g.Parent = world
	local INK = Color3.fromRGB(34, 30, 28)
	do local x, z, y = -38, -88, 74
		local cols = { Color3.fromRGB(226, 72, 52), Color3.fromRGB(255, 196, 40),
			Color3.fromRGB(18, 170, 170), Color3.fromRGB(150, 90, 220),
			Color3.fromRGB(46, 190, 96), Color3.fromRGB(255, 246, 224) }
		for ring = 0, 5 do
			local t = ring / 5
			local rr = 13 * math.sin(math.pi * (0.18 + t * 0.72))
			local yy = y - 11 + ring * 4.4
			for i = 0, 11 do
				local a = i / 12 * math.pi * 2
				part(g, "IBalloonStripe", Vector3.new(rr * 0.64, 5.8, 1.6),
					Vector3.new(x + math.cos(a) * rr, yy, z + math.sin(a) * rr),
					cols[i % 6 + 1], Enum.Material.Fabric, nil, false, 0,
					Vector3.new(0, -math.deg(a) + 90, 0))
			end
		end
		ball(g, "IBalloonCore", Vector3.new(15, 19, 15), Vector3.new(x, y + 1, z), Color3.fromRGB(38, 90, 110), Enum.Material.Fabric, false)
		ball(g, "IBalloonCap", Vector3.new(9, 5, 9), Vector3.new(x, y + 12.5, z), cols[1], Enum.Material.Fabric, false)
		ball(g, "IBalloonThroat", Vector3.new(6.5, 4.5, 6.5), Vector3.new(x, y - 13.5, z), INK, Enum.Material.Fabric, false)
		part(g, "IBalloonBurnerGlow", Vector3.new(2.2, 2.2, 2.2), Vector3.new(x, y - 16.5, z),
			Color3.fromRGB(255, 170, 60), Enum.Material.Neon, nil, false)
		for _, dx in ipairs({ -2.6, 2.6 }) do for _, dz in ipairs({ -2.6, 2.6 }) do
			beam(g, "IBalloonRope", Vector3.new(x + dx * 1.7, y - 12, z + dz * 1.7),
				Vector3.new(x + dx, y - 19, z + dz), 0.18, INK, Enum.Material.Fabric, false)
		end end
		for i = 0, 3 do
			part(g, "IBalloonBasket", Vector3.new(6.4 - i * 0.35, 1.15, 6.4 - i * 0.35),
				Vector3.new(x, y - 22.6 + i * 1.18, z),
				i % 2 == 0 and WOOD or WOOD_DARK, Enum.Material.WoodPlanks, nil, false)
		end
		part(g, "IBalloonBasketRim", Vector3.new(7.0, 0.7, 7.0), Vector3.new(x, y - 17.6, z), WOOD_LIGHT, Enum.Material.Wood, nil, false)
		for _, dx in ipairs({ -3.6, 3.6 }) do
			ball(g, "IBalloonSandbag", Vector3.new(1.7, 2.4, 1.7), Vector3.new(x + dx, y - 20.5, z),
				Color3.fromRGB(196, 170, 120), Enum.Material.Fabric, false)
		end
		beam(g, "IBalloonFlagPole", Vector3.new(x, y - 17.6, z), Vector3.new(x, y - 13.8, z), 0.16, WOOD_DARK, Enum.Material.Wood, false)
		part(g, "IBalloonFlag", Vector3.new(3.2, 1.7, 0.16), Vector3.new(x + 1.7, y - 14.6, z),
			Color3.fromRGB(46, 190, 96), Enum.Material.Fabric, nil, false)
		beam(g, "IBalloonTether", Vector3.new(x, y - 23.2, z), Vector3.new(x + 6, 1.2, z + 8), 0.14, INK, Enum.Material.Metal, false)
		local winch = part(g, "IBalloonWinch", Vector3.new(4.6, 2.6, 3.4), Vector3.new(x + 6, 1.3, z + 8),
			Color3.fromRGB(255, 196, 40), Enum.Material.Metal, nil, false)
		if winch then winch:SetAttribute("TexKind", "hazard") end
		cyl(g, "IBalloonWinchDrum", 3.2, 1.9, Vector3.new(x + 6, 3.1, z + 8),
			Color3.fromRGB(150, 162, 178), Enum.Material.Metal, false, Vector3.new(90, 0, 0))
	end
	local n = 0; for _, d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n += 1; d.CanCollide = false; d.CanQuery = false end end
	print(string.format("DEEP-I logging detail parts=%d", n))
end)()


-- ============================================================
-- FACADE DETAIL PASS (Bobby: buildings read 2000s-Roblox plain
-- blocks next to the UI). Dresses large wall slabs in place:
-- cornice + sign band, base skirting, framed windows with
-- mullions and reflective glass, striped awning, corner trim.
-- Detail-LOOKING, perf-aware: capped walls, thin non-collide/
-- non-query/no-shadow parts, colours varied per building.
-- ============================================================
;(function() -- own registers: main chunk is at the local limit
	local WS = game:GetService("Workspace")
	local ACCENTS = { Color3.fromRGB(46,150,80), Color3.fromRGB(220,140,50), Color3.fromRGB(160,90,50), Color3.fromRGB(90,140,190) }
	local GLASS = Color3.fromRGB(150, 205, 235)
	local CREAM = Color3.fromRGB(246, 240, 226)
	local DARK = Color3.fromRGB(52, 56, 68)
	local folder = Instance.new("Folder"); folder.Name = "FacadeDetail"; folder.Parent = WS
	local dressed, added = 0, 0
	local function trim(wall, sx, sy, sz, ox, oy, oz, col, mat, pitch)
		local p = Instance.new("Part"); p.Name = "FacadeTrim"
		p.Size = Vector3.new(sx, sy, sz); p.Color, p.Material = NATURALIZE(p.Name, col, mat or Enum.Material.SmoothPlastic)
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		local cf = wall.CFrame * CFrame.new(ox, oy, oz)
		if pitch then cf = cf * CFrame.Angles(math.rad(pitch), 0, 0) end
		p.CFrame = cf; p.Parent = folder; added += 1
		return p
	end
	local walls = {}
	for _, d in ipairs(WS:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 0.1 then
			local s, n = d.Size, string.lower(d.Name)
			local wallLike = s.X >= 11 and s.Y >= 6.5 and s.Z <= 3.2
			local named = (n:find("building") or n:find("block") or n:find("cabinbody")
				or n:find("shopfront") or n:find("shopback") or n:find("shopsiding")
				or n:find("hutwall") or n:find("cabinwall")) and s.X >= 8
			local skip = n:find("glass") or n:find("window") or n:find("door")
				or n:find("sign") or n:find("roof") or n:find("floor")
				or n:find("ground") or n:find("road") or n:find("facade")
			if (wallLike or named) and not skip and s.Y >= 5.5 then
				walls[#walls + 1] = d
			end
		end
	end
	-- biggest facades first, cap for perf
	table.sort(walls, function(a, b) return a.Size.X * a.Size.Y > b.Size.X * b.Size.Y end)
	for _, wall in ipairs(walls) do
		if dressed >= 36 then break end
		dressed += 1
		local s = wall.Size
		local seed = math.floor(wall.Position.X * 3 + wall.Position.Z * 7 + s.X)
		local accent = ACCENTS[(math.abs(seed) % #ACCENTS) + 1]
		local frameCol = (seed % 2 == 0) and CREAM or DARK
		local front = s.Z / 2 + 0.14
		-- cornice + sign band + skirting (front and back)
		for _, side in ipairs({ 1, -1 }) do
			trim(wall, s.X + 0.8, 0.7, 0.5, 0, s.Y / 2 - 0.2, side * front, frameCol, Enum.Material.Wood)
			trim(wall, s.X * 0.72, 1.1, 0.3, 0, s.Y / 2 - 1.5, side * front, accent)
			trim(wall, s.X + 0.4, 1.0, 0.4, 0, -s.Y / 2 + 0.5, side * front, DARK, Enum.Material.Concrete)
			-- corner pilasters
			trim(wall, 0.8, s.Y, 0.45, -s.X / 2 + 0.4, 0, side * front, frameCol, Enum.Material.Wood)
			trim(wall, 0.8, s.Y, 0.45, s.X / 2 - 0.4, 0, side * front, frameCol, Enum.Material.Wood)
		end
		-- framed windows with mullions, both faces
		local cols = math.clamp(math.floor(s.X / 10), 1, 3)
		local rows = math.clamp(math.floor(s.Y / 10), 1, 2)
		for _, side in ipairs({ 1, -1 }) do
			for cx = 1, cols do
				for ry = 1, rows do
					local ox = (cx - (cols + 1) / 2) * (s.X / (cols + 0.6))
					local oy = (ry - (rows + 1) / 2) * (s.Y / (rows + 0.9)) - 0.4
					trim(wall, 3.4, 4.2, 0.24, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 2.9, 3.7, 0.3, ox, oy, side * front, GLASS, Enum.Material.Glass)
					trim(wall, 0.22, 3.7, 0.36, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 2.9, 0.22, 0.36, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 3.8, 0.35, 0.55, ox, oy - 2.25, side * front, frameCol, Enum.Material.Wood) -- sill
				end
			end
		end
		-- striped awning over the ground floor (front only)
		if s.Y >= 10 then
			local slats = 7
			for k = 0, slats - 1 do
				local ox = (k - (slats - 1) / 2) * (s.X * 0.8 / slats)
				trim(wall, s.X * 0.8 / slats + 0.06, 0.22, 3.4, ox, -s.Y / 2 + 5.6,
					front + 1.5, (k % 2 == 0) and accent or CREAM, Enum.Material.Fabric, -24)
			end
		end
	end
	print(string.format("[FacadeDetail] dressed %d facades, +%d trim parts", dressed, added))
end)()

----------------------------------------------------------------------
-- Crew B hero model: lumber grading rack + saw blade
-- Decorative only (no seat/prompt/collide/query/shadow), off the
-- spawn corridor, vibrant, unique TexKind panel. Vehicles stay
-- parked props (Bobby Jan 1).
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("GradingRack", ws, CFrame.new(-102, 0, 36)) then return end -- hero replaces part-built rack
	local m = Instance.new("Model"); m.Name = "CrewBGradingRack"; m.Parent = ws
	local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape, tex)
		local p = Instance.new("Part")
		p.Name = name; p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		p.Color, p.Material = NATURALIZE(p.Name, Color3.fromRGB(r, g, b), mat or Enum.Material.SmoothPlastic)
		if shape then p.Shape = shape end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
		pcall(function() p:SetAttribute("LodDecor", true) end)
		pcall(function() p:SetAttribute("DetailDecor", true) end)
		if tex then pcall(function() p:SetAttribute("TexKind", tex) end) end
		p.Parent = m
		return p
	end

	local cx, cz = -102, 36
	-- grading table + A-frame legs
	B("CrewBGradeTop", 12, 0.5, 4.4, cx, 3.1, cz, 150, 104, 62, Enum.Material.WoodPlanks, 0, 0, nil, "rings")
	for _, dx in ipairs({ -5.2, 5.2 }) do
		B("CrewBGradeLeg", 0.55, 3.4, 0.55, cx + dx, 1.55, cz - 1.7, 96, 64, 38, Enum.Material.Wood, 0, 12)
		B("CrewBGradeLeg", 0.55, 3.4, 0.55, cx + dx, 1.55, cz + 1.7, 96, 64, 38, Enum.Material.Wood, 0, -12)
		B("CrewBGradeBrace", 0.4, 0.4, 3.8, cx + dx, 1.1, cz, 120, 82, 48, Enum.Material.Wood)
	end
	-- stacked graded planks, grade-stamp discs on the ends
	local grades = { { 52, 199, 123 }, { 255, 199, 44 }, { 255, 122, 69 }, { 80, 170, 255 } }
	for row = 0, 3 do
		for col = 0, 2 do
			B("CrewBPlank", 3.6, 0.42, 1.05, cx - 4 + col * 4, 3.6 + row * 0.5, cz - 1.1 + (row % 2) * 2.2,
				226 - row * 14, 188 - row * 10, 132, Enum.Material.WoodPlanks)
		end
		local g = grades[row + 1]
		B("CrewBGradeStamp", 0.18, 0.85, 0.85, cx + 6.15, 3.6 + row * 0.5, cz - 1.1 + (row % 2) * 2.2,
			g[1], g[2], g[3], Enum.Material.Neon, 0, 0, Enum.PartType.Cylinder)
	end
	-- measuring caliper over the stack
	B("CrewBCaliperBar", 8.5, 0.28, 0.28, cx, 6.15, cz, 64, 72, 84, Enum.Material.Metal)
	B("CrewBCaliperJaw", 0.3, 1.7, 0.3, cx - 3.4, 5.35, cz, 255, 92, 60, Enum.Material.Metal)
	B("CrewBCaliperJaw", 0.3, 1.7, 0.3, cx + 1.8, 5.35, cz, 255, 92, 60, Enum.Material.Metal)
	for i = 0, 8 do B("CrewBCaliperTick", 0.14, 0.42, 0.34, cx - 4 + i, 6.32, cz, 240, 244, 248, Enum.Material.SmoothPlastic) end
	-- big saw blade on a stand, teeth around the rim
	B("CrewBSawStand", 0.7, 4.6, 0.7, cx - 8.6, 2.3, cz + 2.6, 72, 80, 92, Enum.Material.Metal, 0, 10)
	B("CrewBSawStand", 0.7, 4.6, 0.7, cx - 8.6, 2.3, cz + 2.6, 72, 80, 92, Enum.Material.Metal, 0, -10)
	B("CrewBSawBlade", 0.32, 6.4, 6.4, cx - 8.6, 5.6, cz + 2.6, 205, 218, 232, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewBSawHub", 0.6, 1.5, 1.5, cx - 8.6, 5.6, cz + 2.6, 255, 122, 69, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	for i = 0, 17 do
		local a = i / 18 * math.pi * 2
		B("CrewBSawTooth", 0.34, 0.72, 0.5, cx - 8.6, 5.6 + math.sin(a) * 3.35, cz + 2.6 + math.cos(a) * 3.35,
			170, 186, 204, Enum.Material.Metal, 0, math.deg(a))
	end
	-- log-end rounds leaning at the table foot (rings texture)
	for i, dx in ipairs({ -3.5, 0.5, 4.2 }) do
		B("CrewBLogRound", 0.9, 3.1 - i * 0.35, 3.1 - i * 0.35, cx + dx, 1.45, cz + 3.6,
			232, 204, 158, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder, "rings")
	end

end)()

----------------------------------------------------------------------
-- Crew B detail: hydraulic log splitter (east of grading rack, off
-- spawn->pine lane). Hero hook replaces part-built fallback.
-- Decorative only: no seat/prompt/collide/query/shadow.
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("LogSplitter", ws, CFrame.new(-86, 0, 40)) then return end
	local m = Instance.new("Model"); m.Name = "CrewBLogSplitter"; m.Parent = ws
	local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape, tex)
		local p = Instance.new("Part")
		p.Name = name; p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		p.Color, p.Material = NATURALIZE(p.Name, Color3.fromRGB(r, g, b), mat or Enum.Material.SmoothPlastic)
		if shape then p.Shape = shape end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
		pcall(function() p:SetAttribute("LodDecor", true) end)
		pcall(function() p:SetAttribute("DetailDecor", true) end)
		if tex then pcall(function() p:SetAttribute("TexKind", tex) end) end
		p.Parent = m
		return p
	end
	local cx, cz = -86, 40
	B("CrewBSplitterBeam", 13, 1.1, 2.2, cx, 3.2, cz, 255, 140, 40, Enum.Material.Metal)
	B("CrewBSplitterBeamStripe", 13.1, 0.35, 2.3, cx, 2.72, cz, 52, 58, 66, Enum.Material.Metal, 0, 0, nil, "hazard")
	for _, dx in ipairs({ -5.4, 5.4 }) do
		B("CrewBSplitterLeg", 0.6, 3.1, 0.6, cx + dx, 1.55, cz - 1.15, 72, 80, 92, Enum.Material.Metal, 0, 12)
		B("CrewBSplitterLeg", 0.6, 3.1, 0.6, cx + dx, 1.55, cz + 1.15, 72, 80, 92, Enum.Material.Metal, 0, -12)
	end
	for _, dz in ipairs({ -1.7, 1.7 }) do
		B("CrewBSplitterWheel", 0.6, 2.9, 2.9, cx + 3.8, 1.45, cz + dz, 36, 40, 48, Enum.Material.Rubber, 0, 0, Enum.PartType.Cylinder)
		B("CrewBSplitterHub", 0.75, 1.0, 1.0, cx + 3.8, 1.45, cz + dz, 255, 199, 44, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	end
	-- wedge + ram plate + cylinder (separate named moving parts)
	B("CrewBSplitterWedge", 1.7, 3.4, 0.55, cx - 5.6, 5.2, cz, 205, 218, 232, Enum.Material.Metal, 0, 0)
	B("CrewBSplitterWedgeEdge", 0.5, 3.7, 0.28, cx - 4.65, 5.2, cz, 240, 248, 255, Enum.Material.Metal)
	B("CrewBSplitterRam", 0.85, 3.1, 2.7, cx + 1.9, 5.05, cz, 214, 48, 72, Enum.Material.Metal)
	B("CrewBSplitterCylinder", 4.6, 1.7, 1.7, cx + 4.7, 5.05, cz, 64, 150, 220, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewBSplitterRod", 2.4, 0.55, 0.55, cx + 3.0, 5.05, cz, 225, 235, 245, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	-- log on the beam, split halves + end grain
	B("CrewBSplitterLog", 5.4, 2.7, 2.7, cx - 1.5, 5.05, cz, 128, 88, 54, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder)
	B("CrewBSplitterLogEnd", 0.35, 2.55, 2.55, cx - 4.35, 5.05, cz, 232, 204, 158, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder, "rings")
	B("CrewBSplitterCrack", 4.8, 0.28, 0.4, cx - 1.5, 6.32, cz, 62, 42, 28, Enum.Material.Wood)
	for _, s in ipairs({ -1, 1 }) do
		B("CrewBSplitHalf", 4.4, 1.25, 1.7, cx - 3.4, 1.05, cz + s * 3.1, 196, 150, 96, Enum.Material.WoodPlanks, s * 18, 0)
		B("CrewBSplitHalfEnd", 0.3, 1.5, 1.5, cx - 5.45, 1.05, cz + s * 3.75, 232, 204, 158, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder, "rings")
	end
	-- engine block, tank, lever, hose segments
	B("CrewBSplitterEngine", 3.2, 2.6, 2.8, cx + 5.2, 2.0, cz - 3.4, 52, 168, 92, Enum.Material.Metal)
	B("CrewBSplitterTank", 2.2, 1.1, 1.4, cx + 5.2, 3.85, cz - 3.4, 255, 92, 60, Enum.Material.Metal)
	B("CrewBSplitterExhaust", 0.4, 1.8, 0.4, cx + 6.4, 4.2, cz - 4.3, 90, 98, 110, Enum.Material.Metal, 0, -14)
	B("CrewBSplitterLever", 0.3, 2.6, 0.3, cx + 3.4, 5.4, cz + 2.0, 52, 58, 66, Enum.Material.Metal, 0, -24)
	B("CrewBSplitterLeverKnob", 0.75, 0.75, 0.75, cx + 2.85, 6.6, cz + 2.0, 214, 48, 72, Enum.Material.Rubber, 0, 0, Enum.PartType.Ball)
	for i = 0, 4 do
		B("CrewBSplitterHose", 1.15, 0.42, 0.42, cx + 4.9 - i * 0.55, 3.5 + math.sin(i / 4 * math.pi) * 0.75, cz - 2.1 + i * 0.35,
			34, 38, 46, Enum.Material.Rubber, -32, 0)
	end
end)()

----------------------------------------------------------------------
-- Secondary-B detail: pedal grindstone + axe rack (south of the log
-- splitter at -94,52, off the spawn->pine lane, clear of tent/pine/
-- campfire). Hero hook replaces part-built fallback. Decorative
-- only: no seat/prompt/collide/query/shadow, no sign/board.
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("Grindstone", ws, CFrame.new(-94, 0, 52)) then return end
	local m = Instance.new("Model"); m.Name = "SecondaryBGrindstone"; m.Parent = ws
	local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape, tex)
		local p = Instance.new("Part")
		p.Name = name; p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		p.Color, p.Material = NATURALIZE(p.Name, Color3.fromRGB(r, g, b), mat or Enum.Material.SmoothPlastic)
		if shape then p.Shape = shape end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
		pcall(function() p:SetAttribute("LodDecor", true) end)
		pcall(function() p:SetAttribute("DetailDecor", true) end)
		if tex then pcall(function() p:SetAttribute("TexKind", tex) end) end
		p.Parent = m
		return p
	end
	local cx, cz = -94, 52
	-- A-frame legs + cross braces + axle supports
	for _, dx in ipairs({ -1.9, 1.9 }) do
		B("GrindLeg", 0.5, 3.6, 0.5, cx + dx, 1.7, cz - 1.15, 96, 64, 38, Enum.Material.Wood, 0, 14)
		B("GrindLeg", 0.5, 3.6, 0.5, cx + dx, 1.7, cz + 1.15, 96, 64, 38, Enum.Material.Wood, 0, -14)
		B("GrindBrace", 0.35, 0.35, 2.9, cx + dx, 1.05, cz, 120, 82, 48, Enum.Material.Wood)
		B("GrindAxlePost", 0.45, 1.5, 0.45, cx + dx, 3.55, cz, 72, 80, 92, Enum.Material.Metal)
	end
	B("GrindBaseRail", 4.6, 0.4, 0.5, cx, 0.35, cz - 1.55, 120, 82, 48, Enum.Material.WoodPlanks)
	B("GrindBaseRail", 4.6, 0.4, 0.5, cx, 0.35, cz + 1.55, 120, 82, 48, Enum.Material.WoodPlanks)
	-- stone wheel (separate named part) + hub + axle + wet trough
	B("GrindWheel", 0.85, 4.3, 4.3, cx, 4.15, cz, 148, 156, 168, Enum.Material.Slate, 0, 0, Enum.PartType.Cylinder)
	B("GrindWheelBand", 0.95, 4.45, 4.45, cx, 4.15, cz, 96, 104, 118, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("GrindHub", 1.3, 1.25, 1.25, cx, 4.15, cz, 255, 140, 40, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("GrindAxle", 5.2, 0.42, 0.42, cx, 4.15, cz, 64, 72, 84, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("GrindTrough", 2.2, 0.7, 4.9, cx, 1.55, cz, 52, 120, 168, Enum.Material.Metal)
	B("GrindWater", 1.9, 0.22, 4.55, cx, 1.92, cz, 80, 200, 255, Enum.Material.Glass)
	-- crank arm + handle + foot treadle + pitman rod
	B("GrindCrank", 0.32, 1.9, 0.32, cx + 2.75, 3.35, cz + 0.55, 72, 80, 92, Enum.Material.Metal, 0, -28)
	B("GrindCrankGrip", 0.95, 0.5, 0.5, cx + 3.15, 2.55, cz + 0.55, 196, 150, 96, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder)
	B("GrindTreadle", 3.4, 0.28, 1.15, cx, 0.55, cz + 2.45, 150, 104, 62, Enum.Material.WoodPlanks, 0, 0, nil, "rings")
	B("GrindPitman", 0.26, 2.5, 0.26, cx + 1.55, 1.75, cz + 1.95, 96, 64, 38, Enum.Material.Wood, 0, 18)
	-- axe rack beside it: posts, rail, three leaning axes (haft+head+edge)
	local rx = cx - 4.6
	for _, dz in ipairs({ -1.9, 1.9 }) do
		B("AxeRackPost", 0.45, 3.3, 0.45, rx, 1.65, cz + dz, 96, 64, 38, Enum.Material.Wood)
		B("AxeRackFoot", 1.7, 0.35, 0.5, rx, 0.25, cz + dz, 120, 82, 48, Enum.Material.WoodPlanks)
	end
	B("AxeRackRail", 0.4, 0.4, 4.3, rx, 3.05, cz, 150, 104, 62, Enum.Material.Wood)
	B("AxeRackRailLow", 0.35, 0.35, 4.3, rx, 1.15, cz, 150, 104, 62, Enum.Material.Wood)
	local heads = { { 214, 48, 72 }, { 46, 190, 96 }, { 255, 170, 32 } }
	for i, dz in ipairs({ -1.35, 0, 1.35 }) do
		local h = heads[i]
		B("RackAxeHaft", 0.34, 3.7, 0.34, rx + 0.85, 1.85, cz + dz, 196, 150, 96, Enum.Material.Wood, 0, 16)
		B("RackAxeHead", 1.15, 0.95, 0.42, rx + 0.32, 3.35, cz + dz, h[1], h[2], h[3], Enum.Material.Metal, 0, 16)
		B("RackAxeEdge", 0.32, 1.05, 0.46, rx - 0.28, 3.42, cz + dz, 235, 242, 250, Enum.Material.Metal, 0, 16)
	end
	-- whetstone + oil can on a stump side table
	B("GrindStump", 1.9, 1.7, 1.9, cx + 3.6, 0.85, cz - 2.3, 128, 88, 54, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder)
	B("GrindStumpTop", 1.95, 0.22, 1.95, cx + 3.6, 1.78, cz - 2.3, 232, 204, 158, Enum.Material.Wood, 0, 0, Enum.PartType.Cylinder, "rings")
	B("Whetstone", 1.25, 0.32, 0.55, cx + 3.35, 2.05, cz - 2.45, 110, 118, 132, Enum.Material.Slate, 24, 0)
	B("OilCan", 0.62, 0.85, 0.62, cx + 4.05, 2.3, cz - 1.95, 255, 92, 60, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("OilCanSpout", 0.2, 0.8, 0.2, cx + 4.28, 2.95, cz - 1.95, 205, 218, 232, Enum.Material.Metal, 0, -24)
	-- Crew D detail: peavey + felling wedges leaning on the axe rack
	-- (inside the grindstone footprint, lane clear, no sign).
	B("PeaveyHandle", 0.34, 4.6, 0.34, rx + 1.15, 2.15, cz - 2.75, 196, 150, 96, Enum.Material.Wood, 0, 20)
	B("PeaveySocket", 0.55, 0.9, 0.55, rx + 0.38, 0.55, cz - 2.75, 72, 80, 92, Enum.Material.Metal, 0, 20)
	B("PeaveySpike", 0.3, 0.95, 0.3, rx + 0.18, 0.28, cz - 2.75, 220, 228, 240, Enum.Material.Metal, 0, 38)
	B("PeaveyHook", 0.28, 1.15, 0.28, rx + 0.85, 1.25, cz - 2.35, 72, 80, 92, Enum.Material.Metal, 0, -32)
	B("PeaveyHookTip", 0.26, 0.7, 0.26, rx + 1.2, 1.7, cz - 2.35, 220, 228, 240, Enum.Material.Metal, 0, 24)
	B("FellingWedgeA", 0.85, 0.42, 0.55, cx + 3.15, 2.08, cz - 1.55, 255, 170, 32, Enum.Material.SmoothPlastic, 18, 0)
	B("FellingWedgeB", 0.85, 0.42, 0.55, cx + 3.85, 2.08, cz - 2.75, 46, 190, 96, Enum.Material.SmoothPlastic, -24, 0)
	B("LeatherStrop", 0.5, 1.9, 0.14, rx + 0.25, 2.05, cz + 2.25, 150, 92, 58, Enum.Material.Fabric, 0, 8)
	B("StropRing", 0.5, 0.5, 0.14, rx + 0.12, 3.15, cz + 2.25, 220, 228, 240, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
end)()
