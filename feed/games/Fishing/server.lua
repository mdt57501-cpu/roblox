-- Fishing Pier Simulator (server) -- ONE Script in ServerScriptService.
-- DETAIL PASS (map kept: bigger-pier layout unchanged): de-blocked posts/
-- lanterns, plank-grain decks, rope rails, water detail, detailed fish,
-- hold-to-charge cast-aim (power + sweeping aim, sweet-distance bonus),
-- tension fight (hold/release REEL vs surging fish, line can snap),
-- fish shadows circling your bobber. Procedural texture only: materials +
-- deterministic shade jitter + patterned detail parts, no asset IDs.
-- Bigger-pier fix: decks widened Sunny 16->28, Sunset 22->34, Deep 34->46.
-- v2 deep pass: rod tool w/ tiers, NPCs, animated boats/gulls/lighthouse,
-- quests, achievements, species collection, deckhand helper, prestige,
-- rotating bonus zone, golden-hour events. Timing minigame unchanged:
-- server owns cast validation, bite timing, expiry and the rarity roll.
-- Client sends Action("cast") / Action("reel", timingValue) / buy / unlock
-- / hire / prestige / claimQuest.
-- Round 5: driveable skiff "SS Sunny" moored east of Sunny Pier (hold E
-- at the rail; WASD + mobile pedals; bounded channel x21..74 z12..58 so
-- it can never reach Sunset/Deep or bypass a gate; exit always returns
-- to the Sunny deck). BOAT_FISHING flag: cast from the stopped boat,
-- Sunny zone only. Rarity is pre-rolled server-side at the bite so the
-- tension fight scales with the fish (quality can still upgrade it).
-- Round 6: boat passenger seat, auto-return (flag OFF), co-op crew alpha
-- (flag OFF, shared pier/boat), daily/weekly contracts, seasonal derby/
-- ice framework (flag OFF). Map kept; prestige/daily already shipped.
-- Round 7: real crew invite roster/popup (flag OFF), Summer Festival
-- seasonal decor (flag OFF, cap 300, toggle-cleanup), detail x2,
-- first-5 objective gaps fixed. Season renamed derby/ice -> summer
-- festival so framework + decor agree (flag was OFF, no live points).
-- Round 8: Winter Harbor second-season decor (flag OFF), weather
-- ambience (visual only, flag OFF), dusk day/night cycle + NPC dusk
-- schedule, trophy wall/summary, accessibility settings, detail x2.
-- Jan 1 (Bobby): all vehicles decoration only -- SS Sunny stays moored
-- east of Sunny Pier, no board/helm prompts, no sailing; pier fishing
-- unchanged. DriveInput remote kept only so the client still loads.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")
pcall(function() Workspace.StreamingEnabled = false end) -- whole pier must stay loaded (gates/NPCs/interior); see README perf note

---------------------------------------------------------------- definitions
-- Costs MUST match client.lua exactly: cost = floor(base * scale^level + 0.5)
local UPGRADES = {
	rod    = { name = "Fishing Rod",   base = 35, scale = 2.4, max = 12 },
	basket = { name = "Fish Basket",   base = 40, scale = 2.3, max = 12 },
	luck   = { name = "Luck Charm",    base = 60, scale = 2.5, max = 12 },
	speed  = { name = "Boots (Speed)", base = 35, scale = 2.0, max = 10 }, -- W3: was dead (payback 68min fresh)
	value  = { name = "Fish Value",    base = 60, scale = 2.5, max = 12 },
}
local UPGRADE_ORDER = { "rod", "basket", "luck", "speed", "value" }
local ROD_TIERS = {
	{ name = "Bamboo Rod",   blank = Color3.fromRGB(196, 164, 96),  grip = Color3.fromRGB(120, 84, 48),  accent = Color3.fromRGB(90, 140, 70),  mat = Enum.Material.Wood },
	{ name = "Fiberglass Rod", blank = Color3.fromRGB(60, 130, 220), grip = Color3.fromRGB(40, 44, 54),  accent = Color3.fromRGB(220, 230, 240), mat = Enum.Material.SmoothPlastic },
	{ name = "Carbon Rod",   blank = Color3.fromRGB(34, 36, 44),    grip = Color3.fromRGB(90, 30, 40),   accent = Color3.fromRGB(200, 60, 70),  mat = Enum.Material.Metal },
	{ name = "Golden Rod",   blank = Color3.fromRGB(245, 190, 60),  grip = Color3.fromRGB(110, 70, 30),  accent = Color3.fromRGB(255, 240, 180), mat = Enum.Material.Metal },
	{ name = "Aurora Rod",   blank = Color3.fromRGB(120, 255, 220), grip = Color3.fromRGB(50, 30, 90),   accent = Color3.fromRGB(220, 130, 255), mat = Enum.Material.Neon },
}

local AREAS = {
	sunset = { name = "Sunset Dock", cost = 1200 },
	deep = { name = "Deep Sea Platform", cost = 9000 },
}
local AREA_ORDER = { "sunset", "deep" }
local ZONE_CENTERS = {
	start = Vector3.new(0, 1.6, 35), sunset = Vector3.new(0, 1.6, 93), deep = Vector3.new(0, 1.8, 147),
}
local ZONE_NAMES = { start = "Sunny Pier", sunset = "Sunset Dock", deep = "Deep Sea Platform" }

-- zone rarity weights (Common, Rare, Epic, Legendary) + value multiplier
local ZONES = {
	start  = { weights = { 70, 22, 7, 1, 0.2 },    valueMult = 1 },
	sunset = { weights = { 50, 32, 14, 4, 0.8 },    valueMult = 1.6 },
	deep   = { weights = { 32, 36, 22, 10, 2.2 },   valueMult = 2.5 },
}
local RARITIES = {
	{ name = "Common",    color = Color3.fromRGB(210, 215, 220), min = 8,   max = 15,  xp = 4, size = 0.85,
		fish = { "Minnow", "Bluegill", "Perch", "Sunfish", "Anchovy", "Sardine" } },
	{ name = "Rare",      color = Color3.fromRGB(80, 170, 255),  min = 26,  max = 45,  xp = 10, size = 1.1,
		fish = { "Rainbow Trout", "Sea Bass", "Koi", "Snapper", "Mackerel" } },
	{ name = "Epic",      color = Color3.fromRGB(190, 110, 255), min = 85,  max = 140, xp = 25, size = 1.45,
		fish = { "Golden Marlin", "Crystal Eel", "Moonfish", "Electric Ray" } },
	{ name = "Legendary", color = Color3.fromRGB(255, 190, 40),  min = 280, max = 450, xp = 60, size = 1.9,
		fish = { "Leviathan Pup", "Aurora Whale Shark", "Sunken Kingfish", "Celestial Koi" } },
	{ name = "Mythic",    color = Color3.fromRGB(255, 130, 230), min = 650, max = 950, xp = 120, size = 2.3,
		fish = { "Aurora Leviathan", "Moonlit Kraken Pup" } },
}
local SPECIES_COLOR = {
	Minnow = Color3.fromRGB(170, 190, 200), Bluegill = Color3.fromRGB(90, 140, 190),
	Perch = Color3.fromRGB(150, 170, 90), Sunfish = Color3.fromRGB(240, 170, 70),
	Anchovy = Color3.fromRGB(150, 175, 205), Sardine = Color3.fromRGB(130, 160, 190),
	["Rainbow Trout"] = Color3.fromRGB(240, 130, 160), ["Sea Bass"] = Color3.fromRGB(110, 160, 175),
	Koi = Color3.fromRGB(250, 140, 60), Snapper = Color3.fromRGB(235, 90, 90),
	Mackerel = Color3.fromRGB(70, 150, 170), ["Golden Marlin"] = Color3.fromRGB(250, 200, 60),
	["Crystal Eel"] = Color3.fromRGB(170, 230, 255), Moonfish = Color3.fromRGB(205, 190, 255),
	["Electric Ray"] = Color3.fromRGB(120, 110, 255), ["Leviathan Pup"] = Color3.fromRGB(70, 90, 160),
	["Aurora Whale Shark"] = Color3.fromRGB(110, 255, 205), ["Sunken Kingfish"] = Color3.fromRGB(255, 170, 40),
	["Celestial Koi"] = Color3.fromRGB(255, 215, 245),
	["Aurora Leviathan"] = Color3.fromRGB(140, 255, 230),
	["Moonlit Kraken Pup"] = Color3.fromRGB(255, 150, 235),
}
local SPECIES_TOTAL = 21

-- quest chain: kind = counter key (see counterOf), auto-claimed in order
local QUESTS = {
	{ kind = "caught", goal = 5, reward = 60, text = "Catch 5 fish" },
	{ kind = "caught", goal = 15, reward = 120, text = "Catch 15 fish" },
	{ kind = "perfect", goal = 3, reward = 150, text = "Land 3 PERFECT reels" },
	{ kind = "rarePlus", goal = 5, reward = 200, text = "Catch 5 Rare-or-better fish" },
	{ kind = "soldCoins", goal = 1500, reward = 300, text = "Sell 1,500 coins of fish" },
	{ kind = "unlocks", goal = 1, reward = 250, text = "Unlock the Sunset Dock" },
	{ kind = "epicPlus", goal = 3, reward = 600, text = "Catch 3 Epic-or-better fish" },
	{ kind = "helper", goal = 1, reward = 500, text = "Hire a deckhand (Shop)" },
	{ kind = "caught", goal = 100, reward = 1200, text = "Catch 100 fish" },
	{ kind = "species", goal = 10, reward = 1500, text = "Discover 10 fish species" },
	{ kind = "legendary", goal = 1, reward = 2000, text = "Catch a Legendary fish" },
	{ kind = "soldCoins", goal = 25000, reward = 4000, text = "Sell 25,000 coins of fish" },
	-- round 3 mid/late collection goals (appended; old questIdx still valid)
	{ kind = "species", goal = 15, reward = 3000, text = "Discover 15 fish species" },
	{ kind = "perfect", goal = 25, reward = 3500, text = "Land 25 PERFECT reels" },
	{ kind = "legendary", goal = 5, reward = 6000, text = "Catch 5 Legendary-or-better fish" },
	{ kind = "caught", goal = 500, reward = 8000, text = "Catch 500 fish" },
	{ kind = "species", goal = 21, reward = 15000, text = "Complete the collection: all 21 species" },
	-- round 5 late-game goals (appended; old questIdx still valid)
	{ kind = "mythic", goal = 1, reward = 20000, text = "Land a MYTHIC fish (monster fight!)" },
	{ kind = "caught", goal = 1000, reward = 15000, text = "Catch 1,000 fish" },
}
local ACHIEVEMENTS = {
	{ id = "first_catch", name = "First Catch", kind = "caught", goal = 1 },
	{ id = "catch_50", name = "Pier Regular (50 fish)", kind = "caught", goal = 50 },
	{ id = "catch_250", name = "Seasoned Angler (250 fish)", kind = "caught", goal = 250 },
	{ id = "catch_1000", name = "Master Angler (1,000 fish)", kind = "caught", goal = 1000 },
	{ id = "first_epic", name = "Epic Moment", kind = "epicPlus", goal = 1 },
	{ id = "first_legendary", name = "Legend Hunter", kind = "legendary", goal = 1 },
	{ id = "perfect_10", name = "Dead Centre (10 PERFECT)", kind = "perfect", goal = 10 },
	{ id = "streak_15", name = "On Fire (15 catch streak)", kind = "comboBest", goal = 15 },
	{ id = "species_12", name = "Field Guide (12 species)", kind = "species", goal = 12 },
	{ id = "helper_3", name = "Crew Captain (deckhand Lv3)", kind = "helper", goal = 3 },
	{ id = "prestige_1", name = "Fishing Legend", kind = "prestige", goal = 1 },
	{ id = "lifetime_50k", name = "Rich Waters (50K lifetime)", kind = "lifetime", goal = 50000 },
	{ id = "perfect_25", name = "Dead Centre Pro (25 PERFECT)", kind = "perfect", goal = 25 },
	{ id = "species_21", name = "Full Field Guide (21 species)", kind = "species", goal = 21 },
	{ id = "mythic_1", name = "Monster Hunter (land a Mythic)", kind = "mythic", goal = 1 },
}
local HELPER_BASE_COST, HELPER_GROWTH, HELPER_MAX = 4500, 3.0, 10
-- W4 concurrency caps + server-size guidance (also in README): ONE helper
-- rig per player (level scales payout, never rig count), 6 authored slots,
-- overflow shares slots ring-offset. Global rig cap bounds NPC anim/replication
-- on big servers: capped players keep helper INCOME (payout is timer-based,
-- rig-independent) and get a rig when one frees (retried in ambient loop).
local SERVER_GUIDANCE = { recommendedMaxPlayers = 12, maxHelperRigs = 8,
	staticNpcs = 7, helperSlots = 6, staticPointLights = 14 }
local function helperCost(level)
	if level >= HELPER_MAX then return nil end
	return math.floor(HELPER_BASE_COST * (HELPER_GROWTH ^ level) + 0.5)
end

local SELL_POS = Vector3.new(-19, 1, -16)
local SPAWN_POS = Vector3.new(0, 3, -27)
local SELL_RADIUS = 9
local SPOT_RADIUS = 9
local WALK_AWAY = 13
local BITE_EXPIRY = 14 -- tension-fight window (was 2.5s single needle tap)
local CAST_COOLDOWN = 0.4 -- round 5 feel: 0.8s of dead CAST taps after every catch
local COMBO_WINDOW = 16 -- W3 sim: full catch cycle is ~11.6s at rod 0, so 10s killed every streak before fish #2; cast also refreshes the timer

local function upgradeCost(id, level)
	local def = UPGRADES[id]
	if not def or level >= def.max then return nil end
	return math.floor(def.base * (def.scale ^ level) + 0.5)
end
local function xpForLevel(level) return math.floor(80 * (level ^ 1.32)) end
local function rodTierOf(data) return math.clamp(1 + math.floor(data.upgrades.rod / 3), 1, 5) end
local function prestigeMultOf(data) return 1 + 0.25 * (data.prestige or 0) end
-- Uniform prestige gate (round 4): Level 10 OR 200,000 coins earned since
-- the last prestige (lifetime - prestigeBase; lifetime itself is kept).
local PRESTIGE_LEVEL = 10
local PRESTIGE_LIFETIME = 200000

-- Round 5 retention: daily streak / playtime milestones / redeem codes.
-- CODES is server-only and is NEVER sent to the client.
local DAILY_REWARDS = { 35, 75, 150, 275, 500, 800, 1200 } -- day 1..7, then cycles
local PLAY_MILESTONES = {
	{ at = 600, reward = 75 },
	{ at = 1800, reward = 150 },
	{ at = 3600, reward = 275 },
	{ at = 7200, reward = 500 },
	{ at = 14400, reward = 800 },
	{ at = 28800, reward = 1500 },
}
local CODES = { LAUNCH = 75, FISHINGCREW = 275, FISHINGDAY = 800 }
local function utcDay() return math.floor(os.time() / 86400) end
-- Streak that today's claim will be (or was, if already claimed today).
local function dailyNextStreak(data, today)
	if data.dailyLastDay == today then return math.max(1, data.dailyStreak) end
	return (data.dailyLastDay == today - 1) and (data.dailyStreak + 1) or 1
end
local function dailyRewardForStreak(streak)
	return DAILY_REWARDS[((math.max(1, streak) - 1) % 7) + 1]
end
local function nextMilestoneOf(data)
	for _, m in ipairs(PLAY_MILESTONES) do
		if not data.playMilestones[tostring(m.at)] then return m end
	end
	return nil
end

local function statsOf(data)
	local u = data.upgrades
	return {
		rod = u.rod, luck = u.luck,
		capacity = 8 + 6 * u.basket,
		walkSpeed = 16 + 1.9 * u.speed, -- W3 buff (see ECONOMY.md)
		valueMult = 1 + 0.18 * u.value, -- W3: +25%/lv dominated every other buy (payback ~1min)
		biteFactor = math.max(0.45, 1 - 0.05 * u.rod),
	}
end

-- Round 4: destroy template leftovers before building. The template slab
-- is a walkable sea floor and its SpawnLocation faces backwards.
for _, child in ipairs(Workspace:GetChildren()) do
	if child.Name == "SafetyBaseplate" or child.Name == "Baseplate"
		or child.Name == "SpawnLocation" then
		child:Destroy()
	end
end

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
local actionRemote = remotes:FindFirstChild("Action")
if actionRemote and not actionRemote:IsA("RemoteEvent") then actionRemote:Destroy(); actionRemote = nil end
if not actionRemote then actionRemote = Instance.new("RemoteEvent"); actionRemote.Name = "Action"; actionRemote.Parent = remotes end
for _, dup in ipairs(remotes:GetChildren()) do if dup ~= actionRemote and dup.Name == "Action" then dup:Destroy() end end
local stateRemote = remotes:FindFirstChild("State")
if stateRemote and not stateRemote:IsA("RemoteEvent") then stateRemote:Destroy(); stateRemote = nil end
if not stateRemote then stateRemote = Instance.new("RemoteEvent"); stateRemote.Name = "State"; stateRemote.Parent = remotes end
for _, dup in ipairs(remotes:GetChildren()) do if dup ~= stateRemote and dup.Name == "State" then dup:Destroy() end end
local driveRemote = remotes:FindFirstChild("DriveInput")
if driveRemote and not driveRemote:IsA("RemoteEvent") then driveRemote:Destroy(); driveRemote = nil end
if not driveRemote then driveRemote = Instance.new("RemoteEvent"); driveRemote.Name = "DriveInput"; driveRemote.Parent = remotes end
for _, dup in ipairs(remotes:GetChildren()) do if dup ~= driveRemote and dup.Name == "DriveInput" then dup:Destroy() end end
-- Vehicle registry (one table: main chunk local budget). Model/parts are
-- built with the world below; enter/exit/step methods are filled in after
-- toast/sendState exist. Jan 1: decoration only (boatFishing=false,
-- enter/enterPassenger hard-refuse, no prompts) -- never boardable.
local VEH = { driver = nil, passenger = nil, pos = Vector3.new(23, -2.3, 24), yaw = 0,
	speed = 0, steerVis = 0, throttle = 0, steer = 0, brake = false,
	parts = {}, bounds = { 21, 12, 74, 58 }, boatFishing = false,
	deckExit = Vector3.new(11, 3.2, 24), lastInputAt = 0, stateAcc = 0,
	blockedToastAt = 0, bobAcc = 0, bobT = 0, pitch = 0, roll = 0,
	homePos = Vector3.new(23, -2.3, 24), homeYaw = 0, emptySince = nil }

-- Round 6 CONFIG (defaults queued for Bobby; Workspace attributes
-- CoopEnabled / SeasonalEnabled / AutoReturnEnabled override at runtime
-- for a two-client alpha test without editing code).
local CONFIG = {
	coopEnabled = false, -- alpha OFF: solo unchanged until enabled
	coopCrewCap = 2, coopPaySplit = "equal", coopPartnerMinLevel = 1,
	coopSellShareFrac = 0.10, -- partner share on top of earner's 100%
	passengerEnabled = false, -- Jan 1: boat is decoration only, no seats
	autoReturnEnabled = false, autoReturnSeconds = 180, -- queued default OFF
	seasonalEnabled = false, seasonalId = "summer-festival-1",
	seasonalName = "Summer Festival Derby",
	seasonalTiers = { { 5, 150 }, { 15, 400 }, { 30, 900 } },
	-- Economy: Sunny EV ~28.9/fish; daily 12 fish ~347 gross, reward 90
	-- (~26%); weekly 75 ~2,167 gross, reward 550 (~25%). Capped per period.
	coopInviteExpiry = 60, coopInviteCooldown = 8, coopDeclineCooldown = 30,
	seasonalDecorEnabled = false, seasonalDecorCap = 300, -- R7 decor, flag OFF
	seasonalDecor2Enabled = false, seasonalDecor2Cap = 300, -- R8 Winter Harbor, flag OFF
	seasonalDecor2Name = "Winter Harbor",
	dayNightEnabled = true, dayNightCycleSeconds = 480, -- R8 dusk cycle (DayNightEnabled=false disables)
	weatherEnabled = false, weatherCap = 120, -- R8 rain rings/mist, visual only, flag OFF
	contractDailyGoal = 12, contractDailyReward = 90,
	contractWeeklyGoal = 75, contractWeeklyReward = 550,
}
-- Hero/model fallback logging: print info ONCE per model name per
-- session, never warn() spam (parity with sibling games).
CONFIG._fallbackLogged = {}
function CONFIG.logFallbackOnce(name, msg)
	local key = tostring(name)
	if CONFIG._fallbackLogged[key] then return end
	CONFIG._fallbackLogged[key] = true
	print("[fallback] " .. key .. ": " .. tostring(msg)
		.. " -- using detailed part-built fallback")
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
		CONFIG.logFallbackOnce("hero:" .. name, "hero model unavailable")
	return nil
end

local R6 = { crews = {}, invites = {}, lastInvite = {}, outgoing = {},
	declineUntil = {}, decorCount = 0, decorFolder = nil } -- R7 invite/decor state
local R8 = { decor2Count = 0, weatherCount = 0, dayPhase = "golden" } -- R8, filled after R6 block


---------------------------------------------------------------- build helpers
local rng = Random.new(20261231)
local world = Instance.new("Folder"); world.Name = "World"; world.Parent = Workspace
local gatePrompts = {}
local gatesFolder = Instance.new("Folder"); gatesFolder.Name = "Gates"; gatesFolder.Parent = Workspace
local npcFolder = Instance.new("Folder"); npcFolder.Name = "NPCs"; npcFolder.Parent = Workspace

local WOOD = Color3.fromRGB(160, 110, 64)
local WOOD_DARK = Color3.fromRGB(102, 72, 44)
local WOOD_LIGHT = Color3.fromRGB(204, 160, 104)
local WOOD_SUNSET = Color3.fromRGB(172, 98, 56)
local CREAM = Color3.fromRGB(250, 244, 228)

-- Procedural texture: deterministic per-part shade jitter (hash of name +
-- position) so no two planks/posts share a flat colour card. Neon exempt.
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
	local f = 0.93 + (h - math.floor(h)) * 0.14
	return Color3.new(math.clamp(color.R * f, 0, 1), math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
end
local function wantsShadow(name, size, transparency)
	if (transparency or 0) > 0.4 then return false end
	if size.X > 34 or size.Z > 34 then return false end -- ground/water/deck slabs
	-- W4 tiny-decor trim: beads/grain/knots/barnacles/cage bars cast nothing
	-- a player can see; require real volume + footprint (audit in TEXTURE-AUDIT)
	return size.Y > 0.7 and size.X * size.Y * size.Z >= 0.9
		and math.max(size.X, size.Z) >= 0.55
end
-- NOTE: always set CFrame (not Position+Rotation) so rotation is real.
local function part(parent, name, size, pos, color, material, collide, transparency, rotDeg, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	if rotDeg then
		p.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z))
	else
		p.CFrame = CFrame.new(pos)
	end
	p.Material = material or Enum.Material.WoodPlanks
	p.Color, p.Material = NATURALIZE(name, jitterColor(name, pos, color, p.Material), p.Material)
	if shape then p.Shape = shape end
	p.Anchored = true
	p.CanCollide = collide ~= false
	p.CanQuery = collide ~= false
	p.CanTouch = false
	p.CastShadow = wantsShadow(name, size, transparency)
	p.Transparency = NAT_TRANSP(p.Name, p.Material, transparency or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	-- Procedural surface textures (client block at file end): tag
	-- large flat surfaces by material. Fishing was the last sibling
	-- with no surface-texture system -- bait-shop/market walls, deck
	-- slabs and ground read as flat colour cards. Signs/posters/
	-- NPCs/spots/fish/glass/sails/water excluded; verb + hero
	-- surfaces stay clean. Unique kind: "tidewood" salt-bleached
	-- pier planks.
	do
		local kindByMat = { WoodPlanks = "tidewood", Wood = "tidewood",
			Brick = "brick", Concrete = "concrete", Granite = "concrete",
			Pebble = "concrete", Cobblestone = "concrete", Slate = "shingle",
			Marble = "tile", Ice = "tile", Metal = "metal",
			DiamondPlate = "metal", CorrodedMetal = "metal",
			Sand = "stucco", Fabric = "stucco", Grass = "grass",
			LeafyGrass = "leaf", Ground = "dirt" }
		local kind = kindByMat[p.Material and p.Material.Name or ""]
		local dims = { size.X, size.Y, size.Z }; table.sort(dims)
		local nm = name or ""
		if kind and (not shape or shape == Enum.PartType.Block)
			and (transparency or 0) < 0.05
			and dims[3] >= 8 and dims[2] >= 2.5
			and not string.find(nm, "Sign", 1, true)
			and not string.find(nm, "Poster", 1, true)
			and not string.find(nm, "Label", 1, true)
			and not string.find(nm, "Card", 1, true)
			and not string.find(nm, "Menu", 1, true)
			and not string.find(nm, "NPC", 1, true)
			and not string.find(nm, "Npc", 1, true)
			and not string.find(nm, "Spot", 1, true)
			and not string.find(nm, "Fish", 1, true)
			and not string.find(nm, "Glass", 1, true)
			and not string.find(nm, "Window", 1, true)
			and not string.find(nm, "Door", 1, true)
			and not string.find(nm, "Sail", 1, true)
			and not string.find(nm, "Water", 1, true)
			and not string.find(nm, "Prompt", 1, true)
			and not string.find(nm, "Anchor", 1, true) then
			pcall(function() p:SetAttribute("TexKind", kind) end)
		end
	end
	p.Parent = parent
	return p
end
local function ball(parent, name, size, pos, color, material, collide, transparency)
	-- Part.Shape=Ball renders a sphere as wide as the SMALLEST side, so
	-- ellipsoid sizes (hills, clouds, fish bodies) would collapse.
	-- SpecialMesh Sphere scales freely on all axes to the part Size.
	local p = part(parent, name, size, pos, color, material, collide, transparency)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(1, 1, 1)
	mesh.Parent = p
	return p
end
local function cyl(parent, name, len, diam, pos, color, material, collide, rotDeg)
	-- cylinder axis is X; default rot stands it upright
	return part(parent, name, Vector3.new(len, diam, diam), pos, color, material, collide, 0,
		rotDeg or Vector3.new(0, 0, 90), Enum.PartType.Cylinder)
end
local function wedge(parent, name, size, pos, color, material, collide, rotDeg, transparency)
	local p = Instance.new("WedgePart")
	p.Name = name
	p.Size = size
	if rotDeg then
		p.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z))
	else
		p.CFrame = CFrame.new(pos)
	end
	p.Material = material or Enum.Material.SmoothPlastic
	p.Color, p.Material = NATURALIZE(name, jitterColor(name, pos, color, p.Material), p.Material)
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CanTouch = false
	p.CastShadow = wantsShadow(name, size, transparency)
	p.Transparency = NAT_TRANSP(p.Name, p.Material, transparency or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
-- beam stretched between two points (braces, ropes, fronds, lines)
local function beam(parent, name, a, b, thick, color, material, collide)
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(thick, thick, len)
	p.CFrame = CFrame.lookAt(mid, b)
	p.Material = material or Enum.Material.Wood
	p.Color, p.Material = NATURALIZE(name, jitterColor(name, mid, color, p.Material), p.Material)
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CanTouch = false
	p.CastShadow = thick >= 0.45 -- W4: ropes/cage bars/twigs cast nothing visible
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local function sign(parentPart, text, color, height, width, heightStuds)
	local gui = Instance.new("BillboardGui")
	local wpx = width or 260
	gui.Size = UDim2.new(wpx / 27, 0, heightStuds or (wpx <= 200 and 1.5 or 2.7), 0) -- studs
	gui.StudsOffset = Vector3.new(0, height or 5, 0.85) -- clear of board front face
	gui.AlwaysOnTop = false
	gui.MaxDistance = 55 -- DEEP-G declutter: signs local to approach (was 80, wall of labels)
	gui.Parent = parentPart
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 0.16
	label.BackgroundColor3 = Color3.fromRGB(18, 28, 42)
	label.Text = text
	label.TextColor3 = color or Color3.fromRGB(255, 240, 200)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = label
	return label
end
local function boardSign(x, y, z, text, color, rotY, w)
	local post = cyl(world, "SignPost", y, 0.62, Vector3.new(x, y / 2, z), WOOD_DARK, Enum.Material.Wood)
	cyl(world, "SignPostWrap", 0.34, 0.78, Vector3.new(x, y - 0.7, z), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
	cyl(world, "SignPostWrap", 0.34, 0.78, Vector3.new(x, 0.8, z), Color3.fromRGB(186, 158, 110), Enum.Material.SmoothPlastic, false)
	local board = part(world, "SignBoard", Vector3.new(w or 9, 3.2, 0.45), Vector3.new(x, y + 1.4, z),
		Color3.fromRGB(96, 66, 40), Enum.Material.WoodPlanks, false, 0, Vector3.new(0, rotY or 0, 0))
	part(world, "SignTrim", Vector3.new((w or 9) + 0.5, 0.5, 0.6), Vector3.new(x, y + 3.2, z),
		WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, rotY or 0, 0))
	sign(board, text, color, 0.4, (w or 9) * 27) -- billboard matches board width
	return post
end
local lampCount = 0
local function lamp(x, y, z, warm, lit)
	-- round post, rope wraps, caged lantern with conical cap (no square lamp)
	cyl(world, "LampPost", 5.2, 0.52, Vector3.new(x, y + 2.6, z), WOOD_DARK, Enum.Material.Wood)
	cyl(world, "LampBase", 0.9, 1.05, Vector3.new(x, y + 0.45, z), Color3.fromRGB(96, 66, 40), Enum.Material.Wood, false)
	cyl(world, "LampWrap", 0.3, 0.68, Vector3.new(x, y + 4.35, z), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
	cyl(world, "LampCap", 0.85, 1.65, Vector3.new(x, y + 6.05, z), Color3.fromRGB(74, 58, 44), Enum.Material.Metal, false)
	ball(world, "LampFinial", Vector3.new(0.42, 0.42, 0.42), Vector3.new(x, y + 6.62, z), Color3.fromRGB(196, 156, 84), Enum.Material.Metal, false)
	for i = 0, 3 do
		local ang = i / 4 * math.pi * 2 + 0.4
		beam(world, "LampCage", Vector3.new(x + math.cos(ang) * 0.62, y + 4.62, z + math.sin(ang) * 0.62),
			Vector3.new(x + math.cos(ang) * 0.5, y + 5.85, z + math.sin(ang) * 0.5), 0.09,
			Color3.fromRGB(64, 52, 42), Enum.Material.Metal, false)
	end
	cyl(world, "LampCageRing", 0.14, 1.32, Vector3.new(x, y + 4.62, z), Color3.fromRGB(64, 52, 42), Enum.Material.Metal, false)
	local bulb = ball(world, "LampBulb", Vector3.new(1.05, 1.05, 1.05), Vector3.new(x, y + 5.25, z),
		warm or Color3.fromRGB(255, 214, 130), Enum.Material.Neon, false)
	if lit ~= false and lampCount < 12 then
		lampCount = lampCount + 1
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 202, 132)
		light.Brightness = 1.15
		light.Range = 16 -- W4 range trim (count audit: 14 static, see README)
		light.Parent = bulb
	end
	return bulb
end
local function crate(x, y, z, s, rotY)
	s = s or 2.6
	local c = part(world, "Crate", Vector3.new(s, s * 0.72, s), Vector3.new(x, y, z), WOOD_LIGHT, Enum.Material.WoodPlanks, true, 0, Vector3.new(0, rotY or 0, 0))
	part(world, "CrateBand", Vector3.new(s + 0.12, s * 0.2, s + 0.12), Vector3.new(x, y, z), WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, rotY or 0, 0))
	-- corner battens + diagonal brace + top slats: a crate, not a cube
	local g = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(rotY or 0), 0)
	for _, cx in ipairs({ -1, 1 }) do
		for _, cz in ipairs({ -1, 1 }) do
			local cf = g * CFrame.new(cx * (s / 2 - 0.14), 0, cz * (s / 2 - 0.14))
			local b = part(world, "CrateBatten", Vector3.new(0.34, s * 0.78, 0.34), cf.Position, WOOD_DARK, Enum.Material.Wood, false)
			b.CFrame = cf
		end
	end
	local diagCf = g * CFrame.new(0, 0, s / 2 + 0.06) * CFrame.Angles(0, 0, math.rad(38))
	local diag = part(world, "CrateBrace", Vector3.new(s * 1.12, 0.34, 0.16), diagCf.Position, WOOD_DARK, Enum.Material.Wood, false)
	diag.CFrame = diagCf
	for i = -1, 1 do
		local cf = g * CFrame.new(i * s * 0.3, s * 0.38, 0)
		local slat = part(world, "CrateSlat", Vector3.new(s * 0.24, 0.14, s * 0.94), cf.Position, WOOD, Enum.Material.WoodPlanks, false)
		slat.CFrame = cf
	end
	return c
end
local function barrel(x, y, z, color)
	cyl(world, "Barrel", 3, 2.3, Vector3.new(x, y, z), color or WOOD, Enum.Material.Wood)
	cyl(world, "BarrelBelly", 1.5, 2.62, Vector3.new(x, y, z), color or WOOD, Enum.Material.Wood, false) -- bulged staves
	cyl(world, "BarrelBand", 0.35, 2.45, Vector3.new(x, y + 0.95, z), Color3.fromRGB(70, 72, 80), Enum.Material.Metal, false)
	cyl(world, "BarrelBand", 0.35, 2.45, Vector3.new(x, y - 0.95, z), Color3.fromRGB(70, 72, 80), Enum.Material.Metal, false)
	cyl(world, "BarrelLid", 0.22, 2.05, Vector3.new(x, y + 1.52, z), WOOD_LIGHT, Enum.Material.WoodPlanks, false)
	for i = 0, 5 do -- stave seams
		local ang = i / 6 * math.pi * 2
		beam(world, "BarrelStave", Vector3.new(x + math.cos(ang) * 1.18, y - 1.35, z + math.sin(ang) * 1.18),
			Vector3.new(x + math.cos(ang) * 1.18, y + 1.35, z + math.sin(ang) * 1.18), 0.09, WOOD_DARK, Enum.Material.Wood, false)
	end
end
local function palm(x, z, lean, scale, parent)
	parent = parent or world
	scale = scale or 1
	local base = Vector3.new(x, 0, z)
	local p1 = base + Vector3.new(lean * 0.8, 4.4 * scale, 0)
	local p2 = base + Vector3.new(lean * 2.0, 8.4 * scale, 0)
	local top = base + Vector3.new(lean * 3.4, 11.6 * scale, 0)
	beam(parent, "PalmTrunk", base + Vector3.new(0, -0.5, 0), p1, 1.25 * scale, Color3.fromRGB(128, 96, 62), Enum.Material.Wood, true)
	beam(parent, "PalmTrunk", p1, p2, 1.0 * scale, Color3.fromRGB(138, 104, 66), Enum.Material.Wood, false)
	beam(parent, "PalmTrunk", p2, top, 0.8 * scale, Color3.fromRGB(148, 112, 70), Enum.Material.Wood, false)
	for i = 1, 3 do
		ball(parent, "Coconut", Vector3.new(0.85, 0.85, 0.85) * scale,
			top + Vector3.new(math.cos(i * 2.1) * 0.7, -0.5, math.sin(i * 2.1) * 0.7),
			Color3.fromRGB(96, 74, 44), Enum.Material.SmoothPlastic, false)
	end
	for i = 0, 5 do
		local ang = i / 6 * math.pi * 2 + lean
		local tip = top + Vector3.new(math.cos(ang) * 6.4 * scale, -2.3 * scale, math.sin(ang) * 6.4 * scale)
		local mid = top + Vector3.new(math.cos(ang) * 3.4 * scale, 1.15 * scale, math.sin(ang) * 3.4 * scale)
		beam(parent, "PalmFrond", top, mid, 0.42 * scale, Color3.fromRGB(52, 158, 76), Enum.Material.Grass, false)
		beam(parent, "PalmFrond", mid, tip, 0.3 * scale, Color3.fromRGB(64, 172, 84), Enum.Material.Grass, false)
	end
	return top
end

-- blocky NPC: returns rig table with base CFrames for idle animation
local function makeNPC(name, pos, yawDeg, shirt, pants, skin, hatColor, hatStyle)
	local model = Instance.new("Model")
	model.Name = "NPC_" .. name
	model.Parent = npcFolder
	local yaw = math.rad(yawDeg or 0)
	local function localPart(pname, size, off, color, material, shape, rotDeg)
		local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(off)
		if rotDeg then cf = cf * CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z)) end
		local p = part(model, pname, size, cf.Position, color, material or Enum.Material.SmoothPlastic, false, 0, nil, shape)
		p.CFrame = cf
		return p
	end
	local rig = { model = model, pos = pos, yaw = yaw, base = {}, phase = rng:NextNumber(0, 6) }
	rig.legL = localPart("LegL", Vector3.new(1.9, 0.82, 0.82), Vector3.new(-0.48, 0.95, 0), pants, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.legR = localPart("LegR", Vector3.new(1.9, 0.82, 0.82), Vector3.new(0.48, 0.95, 0), pants, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	localPart("ShoeL", Vector3.new(0.9, 0.35, 1.25), Vector3.new(-0.48, 0.18, -0.15), Color3.fromRGB(52, 42, 36))
	localPart("ShoeR", Vector3.new(0.9, 0.35, 1.25), Vector3.new(0.48, 0.18, -0.15), Color3.fromRGB(52, 42, 36))
	rig.torso = localPart("Torso", Vector3.new(1.9, 2.1, 1.0), Vector3.new(0, 2.95, 0), shirt)
	-- vest / apron stripe
	localPart("Apron", Vector3.new(1.5, 1.5, 0.18), Vector3.new(0, 2.75, -0.55), Color3.fromRGB(240, 238, 230))
	rig.armL = localPart("ArmL", Vector3.new(2.0, 0.74, 0.74), Vector3.new(-1.35, 3.0, 0), shirt, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.armR = localPart("ArmR", Vector3.new(2.0, 0.74, 0.74), Vector3.new(1.35, 3.0, 0), shirt, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.handL = localPart("HandL", Vector3.new(0.68, 0.68, 0.68), Vector3.new(-1.35, 1.85, 0), skin, nil, Enum.PartType.Ball)
	rig.handR = localPart("HandR", Vector3.new(0.68, 0.68, 0.68), Vector3.new(1.35, 1.85, 0), skin, nil, Enum.PartType.Ball)
	rig.head = localPart("Head", Vector3.new(1.32, 1.32, 1.32), Vector3.new(0, 4.7, 0), skin, nil, Enum.PartType.Ball)
	-- eyes + smile (front is -Z local)
	localPart("EyeL", Vector3.new(0.16, 0.22, 0.1), Vector3.new(-0.3, 4.85, -0.62), Color3.fromRGB(30, 30, 36), Enum.Material.SmoothPlastic)
	localPart("EyeR", Vector3.new(0.16, 0.22, 0.1), Vector3.new(0.3, 4.85, -0.62), Color3.fromRGB(30, 30, 36), Enum.Material.SmoothPlastic)
	localPart("Mouth", Vector3.new(0.45, 0.12, 0.1), Vector3.new(0, 4.45, -0.62), Color3.fromRGB(150, 84, 70), Enum.Material.SmoothPlastic)
	if hatStyle == "cap" then
		localPart("HatTop", Vector3.new(1.45, 0.55, 1.45), Vector3.new(0, 5.5, 0), hatColor)
		localPart("HatBrim", Vector3.new(1.45, 0.16, 0.9), Vector3.new(0, 5.28, -1.0), hatColor)
	elseif hatStyle == "sun" then
		local brim = localPart("HatBrim", Vector3.new(0.22, 2.7, 2.7), Vector3.new(0, 5.38, 0), hatColor, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		brim.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(0, 5.38, 0) * CFrame.Angles(0, 0, math.rad(90))
		localPart("HatTop", Vector3.new(1.35, 0.7, 1.35), Vector3.new(0, 5.7, 0), hatColor)
	elseif hatStyle == "bandana" then
		localPart("HatTop", Vector3.new(1.4, 0.6, 1.4), Vector3.new(0, 5.45, 0), hatColor)
		localPart("HatTail", Vector3.new(0.5, 0.9, 0.16), Vector3.new(0.45, 4.95, 0.66), hatColor)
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
	localPart("ApronPocket", Vector3.new(0.8, 0.62, 0.1), Vector3.new(0.32, 2.42, -0.66), Color3.fromRGB(226, 222, 208))
	localPart("BootToeL", Vector3.new(0.88, 0.3, 0.62), Vector3.new(-0.48, 0.16, -0.92), Color3.fromRGB(52, 42, 36), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	localPart("BootToeR", Vector3.new(0.88, 0.3, 0.62), Vector3.new(0.48, 0.16, -0.92), Color3.fromRGB(52, 42, 36), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	-- round 3 clothing/face depth: sleeve+glove cuffs, vest panels, buttons,
	-- pant cuffs + knee patches, ears, smile arc, hair tufts/bun, hat band.
	-- ~16 small parts/NPC, offset by water/spot perf trims below.
	local cuffCol = Color3.fromRGB(250, 244, 228)
	for _, side in ipairs({ -1, 1 }) do
		localPart("SleeveCuff", Vector3.new(0.42, 0.86, 0.86), Vector3.new(side * 1.35, 2.28, 0), cuffCol, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
		localPart("PantCuff", Vector3.new(0.4, 0.94, 0.94), Vector3.new(side * 0.48, 0.42, 0), cuffCol, nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
		localPart("KneePatch", Vector3.new(0.62, 0.62, 0.14), Vector3.new(side * 0.48, 1.05, -0.42), Color3.fromRGB(120, 96, 70))
		localPart("Ear", Vector3.new(0.3, 0.42, 0.3), Vector3.new(side * 0.68, 4.7, 0), skin, nil, Enum.PartType.Ball)
		localPart("HairTuft", Vector3.new(0.55, 0.9, 0.55), Vector3.new(side * 0.62, 4.95, 0.28), hair, nil, Enum.PartType.Ball)
		localPart("SmileArc", Vector3.new(0.3, 0.09, 0.08), Vector3.new(side * 0.26, 4.38, -0.6), Color3.fromRGB(150, 84, 70), nil, nil, Vector3.new(0, side * 24, side * -18))
	end
	localPart("VestL", Vector3.new(0.62, 1.7, 0.14), Vector3.new(-0.58, 2.9, -0.53), Color3.fromRGB(70, 96, 110))
	localPart("VestR", Vector3.new(0.62, 1.7, 0.14), Vector3.new(0.58, 2.9, -0.53), Color3.fromRGB(70, 96, 110))
	for i = 0, 2 do
		localPart("Button", Vector3.new(0.16, 0.16, 0.1), Vector3.new(0, 3.45 - i * 0.5, -0.58), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, Enum.PartType.Ball)
	end
	if #name % 3 == 0 then -- bun for some, keeps silhouettes varied
		localPart("HairBun", Vector3.new(0.72, 0.72, 0.72), Vector3.new(0, 5.55, 0.42), hair, nil, Enum.PartType.Ball)
	end
	localPart("HatBand", Vector3.new(0.3, 1.52, 1.52), Vector3.new(0, 5.3, 0), Color3.fromRGB(52, 62, 78), nil, Enum.PartType.Cylinder, Vector3.new(0, 0, 90))
	rig.eyelids = {
		localPart("EyelidL", Vector3.new(0.24, 0.26, 0.08), Vector3.new(-0.3, 4.85, -0.64), skin),
		localPart("EyelidR", Vector3.new(0.24, 0.26, 0.08), Vector3.new(0.3, 4.85, -0.64), skin),
	}
	for _, lid in ipairs(rig.eyelids) do lid.Transparency = 1 end
	rig.reactUntil, rig.reactKind, rig.nearDist = 0, nil, 999
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("BasePart") then rig.base[p] = p.CFrame end
	end
	rig.shoulderR = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(1.35, 3.95, 0)).Position
	rig.shoulderL = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(-1.35, 3.95, 0)).Position
	rig.baseName = name
	rig.nameLabel = sign(rig.head, name, Color3.fromRGB(255, 244, 205), 2.2, 150)
	return rig
end
-- simple rod prop in an NPC's right hand, line + bobber into the water
local function npcRod(rig, waterPoint)
	local handPos = rig.handR.Position
	local tip = handPos + Vector3.new(math.sin(rig.yaw) * -1, 0, math.cos(rig.yaw) * -1) * -4.6 + Vector3.new(0, 3.4, 0)
	-- forward is -Z rotated by yaw:
	local fwd = Vector3.new(-math.sin(rig.yaw), 0, -math.cos(rig.yaw))
	tip = handPos + fwd * 4.8 + Vector3.new(0, 3.2, 0)
	local rodPart = beam(rig.model, "NpcRod", handPos + fwd * -0.7 + Vector3.new(0, -0.3, 0), tip, 0.14,
		Color3.fromRGB(90, 64, 40), Enum.Material.Wood, false)
	local linePartNpc = beam(rig.model, "NpcLine", tip, waterPoint, 0.045, Color3.fromRGB(240, 245, 250), Enum.Material.SmoothPlastic, false)
	-- rod+line sway with the arm (ambient loop rotates rig.rodParts)
	rig.rodParts = { rodPart, linePartNpc }
	rig.rodBase = { [rodPart] = rodPart.CFrame, [linePartNpc] = linePartNpc.CFrame }
	ball(rig.model, "NpcBobber", Vector3.new(0.55, 0.55, 0.55), waterPoint + Vector3.new(0, 0.15, 0),
		Color3.fromRGB(255, 80, 60), Enum.Material.Neon, false)
	return tip
end

---------------------------------------------------------------- lighting / sky
pcall(function() Lighting.Technology = Enum.Technology.Future end) -- no Compatibility popup
Lighting.ClockTime = 15.6 -- vibrant afternoon (was peach-washed 17.0), interiors readable
Lighting.Ambient = Color3.fromRGB(142, 136, 122) -- warm floor
Lighting.OutdoorAmbient = Color3.fromRGB(152, 160, 152)
Lighting.FogColor = Color3.fromRGB(190, 224, 242)
Lighting.FogStart = 140
Lighting.FogEnd = 520
Lighting.Brightness = 2.3
Lighting.GlobalShadows = true
Lighting.ShadowSoftness = 0.35
-- dedupe template Lighting effects (all effect classes) before adding ours
for _, child in ipairs(Lighting:GetChildren()) do
	local cn = child.ClassName
	if cn == "Atmosphere" or cn == "BloomEffect" or cn == "ColorCorrectionEffect"
		or cn == "SunRaysEffect" or cn == "DepthOfFieldEffect" or cn == "BlurEffect" then
		child:Destroy()
	end
end
do
	local atmo = Instance.new("Atmosphere")
	atmo.Density = 0.3
	atmo.Haze = 1.7
	atmo.Glare = 0.4
	atmo.Offset = 0.3
	atmo.Color = Color3.fromRGB(210, 232, 250)
	atmo.Decay = Color3.fromRGB(120, 130, 180)
	atmo.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.26
	bloom.Size = 24
	bloom.Threshold = 0.94
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.1
	rays.Spread = 0.7
	rays.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.15 -- visual pass: was +0.43, neon over saturated palette
	cc.Contrast = 0.07
	cc.TintColor = Color3.fromRGB(255, 246, 232) -- warm daylight
	cc.Parent = Lighting
end

---------------------------------------------------------------- world: sea + sky
local anim = { boats = {}, gulls = {}, foam = {}, clouds = {}, npcs = {}, flags = {}, shadows = {}, crabs = {} }
local water = part(world, "Water", Vector3.new(340, 0.6, 380), Vector3.new(0, -2.6, 95),
	Color3.fromRGB(8, 156, 204), Enum.Material.SmoothPlastic, false, 0.22)
water.CanQuery = false
-- deeper / shallower colour patches
for i = 1, 14 do
	local x = rng:NextNumber(-120, 120)
	local z = rng:NextNumber(-10, 230)
	if math.abs(x) < 24 and z < 180 then x = x + ((x >= 0) and 34 or -34) end
	local d = cyl(world, "WaterPatch", 0.18, rng:NextNumber(18, 42), Vector3.new(x, -2.42, z),
		(i % 2 == 0) and Color3.fromRGB(16, 108, 176) or Color3.fromRGB(30, 158, 196),
		Enum.Material.SmoothPlastic, false)
	d.Transparency = 0.62
	d.CanQuery = false
end
for i = 1, 30 do -- drifting foam streaks (W2 trim 40->30)
	local x = rng:NextNumber(-95, 95)
	local z = rng:NextNumber(0, 215)
	if math.abs(x) < 20 and z < 178 then x = x + ((x >= 0) and 27 or -27) end
	local f = part(world, "Foam", Vector3.new(rng:NextNumber(3, 8.5), 0.14, rng:NextNumber(0.9, 2.2)),
		Vector3.new(x, -2.18, z), Color3.fromRGB(242, 250, 255), Enum.Material.SmoothPlastic, false, 0.42)
	f.CanQuery = false
	table.insert(anim.foam, { p = f, x = x, z = z, ph = rng:NextNumber(0, 6) })
end
-- water detail: layered depth bands, wave-crest wedges, caustic sparkle
-- near the pier, kelp shadows. All translucent, non-collidable, no texture IDs.
for i = 1, 7 do
	local band = part(world, "DepthBand", Vector3.new(300, 0.1, 16 + i * 3),
		Vector3.new(0, -2.5 + i * 0.012, 178 + i * 13),
		Color3.fromRGB(22, 92, 168), Enum.Material.SmoothPlastic, false, 0.55)
	band.CanQuery = false
end
for i = 1, 26 do -- W2 trim 34->26 wave crests
	local x = rng:NextNumber(-105, 105)
	local z = rng:NextNumber(-4, 220)
	if math.abs(x) < 25 and z < 178 then x = x + ((x >= 0) and 32 or -32) end
	local crest = wedge(world, "WaveCrest", Vector3.new(rng:NextNumber(3.5, 7.5), 0.55, 1.5),
		Vector3.new(x, -2.12, z), Color3.fromRGB(196, 232, 250), Enum.Material.SmoothPlastic, false,
		Vector3.new(0, rng:NextNumber(-24, 24), 0), 0.5)
	crest.CanQuery = false
	table.insert(anim.foam, { p = crest, x = x, z = z, ph = rng:NextNumber(0, 6), crest = true })
end
for i = 1, 30 do -- sun caustics (W2 trim 46->30) dancing beside the decks
	local side = (i % 2 == 0) and 1 or -1
	local x = side * rng:NextNumber(15.5, 30)
	local z = rng:NextNumber(2, 176)
	local sp = cyl(world, "Caustic", 0.09, rng:NextNumber(1.1, 2.6), Vector3.new(x, -2.16, z),
		Color3.fromRGB(255, 226, 170), Enum.Material.Neon, false)
	sp.Transparency = rng:NextNumber(0.55, 0.82)
	sp.CanQuery = false
	table.insert(anim.foam, { p = sp, x = x, z = z, ph = rng:NextNumber(0, 6), sparkle = true })
end
for i = 1, 18 do -- kelp shadow clumps under the surface
	local side = (i % 2 == 0) and 1 or -1
	local k = ball(world, "KelpShadow", Vector3.new(rng:NextNumber(4, 8), 0.5, rng:NextNumber(5, 10)),
		Vector3.new(side * rng:NextNumber(20, 44), -2.48, rng:NextNumber(6, 180)),
		Color3.fromRGB(26, 96, 84), Enum.Material.SmoothPlastic, false, 0.45)
	k.CanQuery = false
end
for i = 1, 9 do -- buoys with stripes + tiny lamp
	local x = (i % 2 == 0) and rng:NextNumber(27, 66) or rng:NextNumber(-66, -27)
	local z = rng:NextNumber(8, 185)
	ball(world, "Buoy", Vector3.new(2.3, 2.3, 2.3), Vector3.new(x, -1.95, z),
		Color3.fromRGB(236, 72, 60), Enum.Material.SmoothPlastic, false)
	cyl(world, "BuoyStripe", 0.7, 2.42, Vector3.new(x, -1.8, z), CREAM, Enum.Material.SmoothPlastic, false)
	cyl(world, "BuoyPost", 1.8, 0.32, Vector3.new(x, -0.4, z), WOOD_DARK, Enum.Material.Wood, false)
	ball(world, "BuoyLamp", Vector3.new(0.6, 0.6, 0.6), Vector3.new(x, 0.75, z),
		Color3.fromRGB(255, 220, 120), Enum.Material.Neon, false)
end
-- low sun + glow over the open sea (the sunset you fish into)
local sun = ball(world, "Sun", Vector3.new(15, 15, 15), Vector3.new(-24, 20, 252),
	Color3.fromRGB(255, 186, 92), Enum.Material.Neon, false)
sun.CanQuery = false
local sunGlow = ball(world, "SunGlow", Vector3.new(28, 28, 5), Vector3.new(-24, 20, 257),
	Color3.fromRGB(255, 160, 90), Enum.Material.Neon, false, 0.8)
sunGlow.CanQuery = false
-- sun glitter path on the water
for i = 1, 16 do
	local g = part(world, "SunGlitter", Vector3.new(rng:NextNumber(4, 11), 0.12, 1.1),
		Vector3.new(-24 + rng:NextNumber(-7, 7) + i * 0.3, -2.14, 188 + i * 3.9),
		Color3.fromRGB(255, 196, 110), Enum.Material.Neon, false, 0.45)
	g.CanQuery = false
end
-- distant islands + headlands (horizon is never empty)
local function island(x, z, s)
	local sand = cyl(world, "IslandSand", 2.2, 34 * s, Vector3.new(x, -1.9, z),
		Color3.fromRGB(234, 208, 156), Enum.Material.Sand, false)
	sand.CanQuery = false
	ball(world, "IslandHill", Vector3.new(22 * s, 7 * s, 17 * s), Vector3.new(x, 0.2, z),
		Color3.fromRGB(88, 160, 92), Enum.Material.Grass, false)
	ball(world, "IslandHill", Vector3.new(13 * s, 9.5 * s, 11 * s), Vector3.new(x + 6 * s, 1.0, z - 3 * s),
		Color3.fromRGB(76, 148, 84), Enum.Material.Grass, false)
	palm(x - 7 * s, z + 4 * s, 0.7, 0.95 * s)
	palm(x + 9 * s, z + 6 * s, -0.8, 0.8 * s)
end
island(-98, 72, 1.0)
island(104, 142, 1.2)
island(-82, 212, 1.35)
island(88, 230, 1.05)
-- hills behind the shore
for i, hx in ipairs({ -92, -46, 2, 50, 96 }) do
	ball(world, "Headland", Vector3.new(78, 13 + (i % 3) * 4, 38), Vector3.new(hx, -5, -138),
		Color3.fromRGB(138, 168, 138), Enum.Material.Grass, false)
end
-- puffy sunset clouds (drift slowly)
for i = 1, 7 do
	local cx, cy, cz = rng:NextNumber(-120, 120), rng:NextNumber(80, 98), rng:NextNumber(50, 240)
	local cloud = { parts = {}, x = cx, speed = rng:NextNumber(0.5, 1.1) }
	for j = 1, 4 do
		local p = ball(world, "Cloud", Vector3.new(rng:NextNumber(11, 19), rng:NextNumber(3.6, 5.6), rng:NextNumber(7, 11)),
			Vector3.new(cx + (j - 2) * 8, cy + rng:NextNumber(-1, 1.5), cz + rng:NextNumber(-3, 3)),
			Color3.fromRGB(255, 222, 208), Enum.Material.SmoothPlastic, false, 0.5)
		p.CanQuery = false
		table.insert(cloud.parts, { p = p, off = p.Position - Vector3.new(cx, cy, cz) })
	end
	cloud.y, cloud.z = cy, cz
	table.insert(anim.clouds, cloud)
end
-- seagulls circling the pier
for i = 1, 7 do
	local gull = { cx = rng:NextNumber(-26, 26), cz = rng:NextNumber(18, 150), r = rng:NextNumber(13, 30),
		h = rng:NextNumber(17, 29), speed = rng:NextNumber(0.22, 0.4) * ((i % 2 == 0) and 1 or -1),
		ph = rng:NextNumber(0, 6) }
	gull.body = part(world, "GullBody", Vector3.new(0.65, 0.55, 1.7), Vector3.new(0, 24, 60),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic, false)
	gull.head = ball(world, "GullHead", Vector3.new(0.62, 0.62, 0.62), Vector3.new(0, 24, 59),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic, false)
	gull.beak = wedge(world, "GullBeak", Vector3.new(0.3, 0.3, 0.75), Vector3.new(0, 24, 58.4),
		Color3.fromRGB(250, 170, 50), Enum.Material.SmoothPlastic, false, Vector3.new(0, 180, 0))
	gull.wingL = part(world, "GullWing", Vector3.new(2.5, 0.14, 0.95), Vector3.new(-1.4, 24, 60),
		Color3.fromRGB(226, 234, 242), Enum.Material.SmoothPlastic, false)
	gull.wingR = part(world, "GullWing", Vector3.new(2.5, 0.14, 0.95), Vector3.new(1.4, 24, 60),
		Color3.fromRGB(226, 234, 242), Enum.Material.SmoothPlastic, false)
	for _, p in ipairs({ gull.body, gull.head, gull.beak, gull.wingL, gull.wingR }) do p.CanQuery = false end
	table.insert(anim.gulls, gull)
end

---------------------------------------------------------------- shore
part(world, "Sand", Vector3.new(118, 2, 50), Vector3.new(0, -1, -20),
	Color3.fromRGB(234, 208, 156), Enum.Material.Sand)
for i = 1, 16 do -- sand colour patches + shells/pebbles
	local p = cyl(world, "SandPatch", 0.16, rng:NextNumber(5, 13),
		Vector3.new(rng:NextNumber(-52, 52), 0.06, rng:NextNumber(-40, 1)),
		(i % 2 == 0) and Color3.fromRGB(224, 194, 140) or Color3.fromRGB(242, 220, 172),
		Enum.Material.Sand, false)
	p.CanQuery = false
end
part(world, "Grass", Vector3.new(118, 2.6, 18), Vector3.new(0, -0.7, -49),
	Color3.fromRGB(96, 176, 86), Enum.Material.Grass)
for i = 1, 26 do -- flowers on the grass strip
	ball(world, "Flower", Vector3.new(0.55, 0.55, 0.55),
		Vector3.new(rng:NextNumber(-54, 54), 0.85, rng:NextNumber(-56, -42)),
		({ Color3.fromRGB(250, 120, 150), Color3.fromRGB(255, 220, 90), Color3.fromRGB(190, 140, 255), CREAM })[1 + (i % 4)],
		Enum.Material.SmoothPlastic, false)
end
-- rocky headlands instead of prison walls (still block walking around)
for _, side in ipairs({ -1, 1 }) do
	for i = 0, 6 do
		local rz = -48 + i * 9
		local rock = ball(world, "ShoreRock", Vector3.new(rng:NextNumber(9, 14), rng:NextNumber(6, 10), rng:NextNumber(9, 13)),
			Vector3.new(side * 58, 0.2, rz), Color3.fromRGB(132, 128, 122), Enum.Material.Rock, true)
		ball(world, "RockMoss", Vector3.new(6, 2.2, 6), Vector3.new(side * 56, 4.4, rz + 1),
			Color3.fromRGB(92, 160, 86), Enum.Material.Grass, false)
	end
end
for i = 0, 8 do
	ball(world, "ShoreRock", Vector3.new(13, 9, 10), Vector3.new(-56 + i * 14, 0.2, -60),
		Color3.fromRGB(128, 124, 118), Enum.Material.Rock, true)
end
-- boardwalk: spawn -> pier, branch -> market, branch -> bait shop
local function boardwalk(x1, z1, x2, z2, width)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	part(world, "Boardwalk", Vector3.new(width, 0.45, len), Vector3.new((x1 + x2) / 2, 0.22, (z1 + z2) / 2),
		WOOD_LIGHT, Enum.Material.WoodPlanks, true, 0, Vector3.new(0, yaw, 0))
	local steps = math.floor(len / 2.2)
	for i = 1, steps do
		local t = i / (steps + 1)
		part(world, "BoardwalkLine", Vector3.new(width - 0.3, 0.14, 0.42),
			Vector3.new(x1 + (x2 - x1) * t, 0.48, z1 + (z2 - z1) * t),
			WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, yaw, 0))
	end
end
boardwalk(0, -33, 0, 4, 11)
boardwalk(0, -20, -15, -17, 7)
boardwalk(0, -24, 17, -22, 7)
boardwalk(-15, -17, -19, -13, 7)

local spawn = Instance.new("SpawnLocation")
spawn.Name = "Spawn"
spawn.Size = Vector3.new(8, 1, 8)
spawn.CFrame = CFrame.lookAt(Vector3.new(SPAWN_POS.X, 0.55, SPAWN_POS.Z), Vector3.new(SPAWN_POS.X, 0.55, SPAWN_POS.Z + 10))
spawn.Color = Color3.fromRGB(90, 200, 220)
spawn.Material = Enum.Material.Neon
spawn.Anchored = true
spawn.Neutral = true
spawn.Duration = 0
spawn.CanTouch = false
spawn.CanQuery = false
spawn.CastShadow = false
spawn.Parent = world
part(world, "SpawnRing", Vector3.new(9.6, 0.35, 9.6), Vector3.new(SPAWN_POS.X, 0.18, SPAWN_POS.Z),
	WOOD_DARK, Enum.Material.WoodPlanks, false)
boardSign(7.5, 5.2, -6, "FISHING PIER SIMULATOR", Color3.fromRGB(190, 240, 255), -18, 10) -- Crew-C: instruction removed (objective/HOW TO own it)

-- Fish Market stall (sell point): counter, fish on ice, awning, lanterns, vendor
local sellPad = part(world, "MarketPad", Vector3.new(15, 0.5, 13),
	Vector3.new(SELL_POS.X, 0.25, SELL_POS.Z), Color3.fromRGB(60, 220, 130), Enum.Material.Neon, true, 0.18)
sign(sellPad, "FISH MARKET\nStand here to sell fish", Color3.fromRGB(170, 255, 200), 10.5, 300)
part(world, "StallCounter", Vector3.new(12.5, 3.1, 4.2), Vector3.new(-19, 1.55, -25), WOOD_DARK, Enum.Material.Wood)
part(world, "StallTop", Vector3.new(13.2, 0.45, 4.9), Vector3.new(-19, 3.3, -25), WOOD_LIGHT, Enum.Material.WoodPlanks, false)
part(world, "IceBed", Vector3.new(11, 0.5, 3.4), Vector3.new(-19, 3.75, -25),
	Color3.fromRGB(220, 242, 252), Enum.Material.Ice, false)
for i = 1, 6 do -- fish laid out on the ice
	local fx = -23.6 + i * 1.75
	ball(world, "MarketFish", Vector3.new(0.65, 0.55, 2.1), Vector3.new(fx, 4.15, -25),
		SPECIES_COLOR[({ "Koi", "Snapper", "Mackerel", "Sea Bass", "Rainbow Trout", "Bluegill" })[i]],
		Enum.Material.SmoothPlastic, false)
	wedge(world, "MarketFishTail", Vector3.new(0.7, 0.7, 0.8), Vector3.new(fx, 4.15, -23.75),
		Color3.fromRGB(120, 160, 190), Enum.Material.SmoothPlastic, false, Vector3.new(0, 180, 0))
end
for _, dx in ipairs({ -5.9, 5.9 }) do
	for _, dz in ipairs({ -22.8, -28.2 }) do
		part(world, "StallPost", Vector3.new(0.7, 8.6, 0.7), Vector3.new(-19 + dx, 4.3, dz), WOOD_DARK, Enum.Material.Wood)
	end
end
for i = 0, 6 do -- striped awning with scalloped front edge
	part(world, "Awning", Vector3.new(2.15, 0.32, 8.6), Vector3.new(-25.4 + i * 2.16, 8.75, -25.5),
		(i % 2 == 0) and Color3.fromRGB(232, 82, 70) or CREAM,
		Enum.Material.SmoothPlastic, false, 0, Vector3.new(9, 0, 0)) -- front edge low
	ball(world, "AwningScallop", Vector3.new(1.5, 0.9, 0.5), Vector3.new(-25.4 + i * 2.16, 8.05, -21.5),
		(i % 2 == 0) and Color3.fromRGB(232, 82, 70) or CREAM, Enum.Material.SmoothPlastic, false)
end
boardSign(-19, 9.6, -21.2, "FRESH FISH DAILY", Color3.fromRGB(255, 226, 160), 0, 11)
crate(-30.5, 0.95, -14, 2.7, 14); crate(-27.4, 0.95, -13.4, 2.7, -9); crate(-29, 2.85, -13.8, 2.5, 32)
crate(-9.5, 0.95, -14.5, 2.7, 6)
barrel(-31.5, 1.5, -19); barrel(-8, 1.5, -20, Color3.fromRGB(90, 130, 170))
lamp(-27.5, 0, -10.5); lamp(-10.5, 0, -10.5)
local vendor = makeNPC("Marta the Fishmonger", Vector3.new(-19, 0, -29.6), 180,
	Color3.fromRGB(214, 92, 76), Color3.fromRGB(70, 80, 110), Color3.fromRGB(238, 196, 160),
	Color3.fromRGB(240, 220, 170), "sun")
vendor.role = "wave"
vendor.phrase = "Marta: Fresh fish! Sell on the green pad"
table.insert(anim.npcs, vendor)

-- Bait & Tackle shop (east shore): walls, gable roof, menu board, gear outside
do
	local sx, sz = 24, -27
	part(world, "ShopFloor", Vector3.new(19, 0.6, 15), Vector3.new(sx, 0.3, sz), WOOD_LIGHT, Enum.Material.WoodPlanks)
	part(world, "ShopBack", Vector3.new(19, 9, 0.8), Vector3.new(sx, 4.5, sz - 7.1), Color3.fromRGB(94, 172, 166), Enum.Material.WoodPlanks)
	part(world, "ShopSideL", Vector3.new(0.8, 9, 15), Vector3.new(sx - 9.1, 4.5, sz), Color3.fromRGB(84, 158, 154), Enum.Material.WoodPlanks)
	part(world, "ShopSideR", Vector3.new(0.8, 9, 15), Vector3.new(sx + 9.1, 4.5, sz), Color3.fromRGB(84, 158, 154), Enum.Material.WoodPlanks)
	-- front wall with door + window openings (segments)
	part(world, "ShopFrontL", Vector3.new(6.4, 9, 0.8), Vector3.new(sx - 6.3, 4.5, sz + 7.1), Color3.fromRGB(94, 172, 166), Enum.Material.WoodPlanks)
	part(world, "ShopFrontR", Vector3.new(6.4, 9, 0.8), Vector3.new(sx + 6.3, 4.5, sz + 7.1), Color3.fromRGB(94, 172, 166), Enum.Material.WoodPlanks)
	part(world, "ShopLintel", Vector3.new(6.4, 3.4, 0.8), Vector3.new(sx, 7.3, sz + 7.1), Color3.fromRGB(94, 172, 166), Enum.Material.WoodPlanks)
	part(world, "ShopDoor", Vector3.new(3.4, 5.6, 0.35), Vector3.new(sx + 1.9, 2.8, sz + 6.6), Color3.fromRGB(70, 130, 150), Enum.Material.Wood, false, 0, Vector3.new(0, -38, 0))
	ball(world, "DoorKnob", Vector3.new(0.42, 0.42, 0.42), Vector3.new(sx + 0.8, 2.8, sz + 7.3),
		Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false)
	for _, wx in ipairs({ sx - 6.3, sx + 6.3 }) do -- glowing windows with frames + shutters
		part(world, "ShopWindow", Vector3.new(3.6, 3.2, 0.3), Vector3.new(wx, 5.2, sz + 7.55),
			Color3.fromRGB(255, 224, 150), Enum.Material.Neon, false, 0.15)
		part(world, "WindowFrame", Vector3.new(4.1, 0.4, 0.45), Vector3.new(wx, 7.0, sz + 7.55), Color3.fromRGB(70, 130, 150), Enum.Material.Wood, false)
		part(world, "WindowFrame", Vector3.new(4.1, 0.4, 0.45), Vector3.new(wx, 3.4, sz + 7.55), Color3.fromRGB(70, 130, 150), Enum.Material.Wood, false)
		part(world, "WindowCross", Vector3.new(0.3, 3.2, 0.4), Vector3.new(wx, 5.2, sz + 7.6), Color3.fromRGB(70, 130, 150), Enum.Material.Wood, false)
		part(world, "Shutter", Vector3.new(1.3, 3.4, 0.25), Vector3.new(wx - 2.6, 5.2, sz + 7.5), Color3.fromRGB(86, 160, 120), Enum.Material.WoodPlanks, false)
		part(world, "Shutter", Vector3.new(1.3, 3.4, 0.25), Vector3.new(wx + 2.6, 5.2, sz + 7.5), Color3.fromRGB(86, 160, 120), Enum.Material.WoodPlanks, false)
		part(world, "FlowerBox", Vector3.new(3.8, 0.7, 0.9), Vector3.new(wx, 3.0, sz + 7.9), WOOD_DARK, Enum.Material.Wood, false)
		for fi = 1, 4 do
			ball(world, "WindowFlower", Vector3.new(0.6, 0.6, 0.6), Vector3.new(wx - 1.4 + fi * 0.75, 3.6, sz + 7.9),
				Color3.fromRGB(250, 120, 150), Enum.Material.SmoothPlastic, false)
		end
	end
	-- gable roof (two wedges) + ridge + chimney
	wedge(world, "ShopRoof", Vector3.new(21, 5.5, 9.6), Vector3.new(sx, 11.4, sz - 4.4),
		Color3.fromRGB(196, 88, 66), Enum.Material.WoodPlanks, true, Vector3.new(0, 0, 0)) -- tall edge +Z toward ridge
	wedge(world, "ShopRoof", Vector3.new(21, 5.5, 9.6), Vector3.new(sx, 11.4, sz + 4.4),
		Color3.fromRGB(206, 96, 72), Enum.Material.WoodPlanks, true, Vector3.new(0, 180, 0))
	part(world, "ShopRidge", Vector3.new(21.4, 0.6, 1.1), Vector3.new(sx, 14.3, sz), WOOD_DARK, Enum.Material.Wood, false)
	part(world, "Chimney", Vector3.new(2, 4.6, 2), Vector3.new(sx + 6.5, 13.4, sz - 3), Color3.fromRGB(158, 96, 84), Enum.Material.Brick)
	boardSign(sx, 9.4, sz + 8.6, "BAIT & TACKLE", Color3.fromRGB(190, 240, 255), 0, 12)
	-- menu / price board by the door
	local menu = part(world, "MenuBoard", Vector3.new(4.6, 5.6, 0.4), Vector3.new(sx - 8.6, 3.4, sz + 9.6),
		Color3.fromRGB(44, 58, 66), Enum.Material.Wood, true, 0, Vector3.new(0, 14, 0))
	sign(menu, "TODAY'S PRICES\nCommon 8-15 · Rare 26-45\nEpic 85-140 · Legendary 280+\nMythic 650+", Color3.fromRGB(255, 240, 200), 0.6, 124, 4.8)
	for _, lx in ipairs({ -1.7, 1.7 }) do -- menu board legs (never floating)
		part(world, "MenuLeg", Vector3.new(0.4, 1.6, 0.4),
			Vector3.new(sx - 8.6 + lx, 0.8, sz + 9.6), WOOD_DARK, Enum.Material.Wood, true)
	end
	-- gear outside: rod rack, bait barrels, crates, life ring on wall
	for i = 1, 4 do
		beam(world, "RackRod", Vector3.new(sx + 8.2, 0.4, sz + 8.8 + i * 0.55),
			Vector3.new(sx + 9.6, 6.4, sz + 8.2 + i * 0.55), 0.16,
			ROD_TIERS[math.min(i + 1, 5)].blank, Enum.Material.SmoothPlastic, false)
	end
	barrel(sx - 11.5, 1.5, sz + 6, Color3.fromRGB(86, 160, 120))
	barrel(sx - 11.5, 1.5, sz + 9.2)
	crate(sx + 11.8, 0.95, sz + 7, 2.7, -12)
	local ring = cyl(world, "LifeRing", 0.55, 2.6, Vector3.new(sx - 9.7, 5.6, sz + 2),
		CREAM, Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 0))
	for i = 0, 3 do
		part(world, "LifeRingStripe", Vector3.new(0.7, 0.85, 0.85),
			Vector3.new(sx - 9.7, 5.6 + math.sin(i * math.pi / 2) * 1.15, sz + 2 + math.cos(i * math.pi / 2) * 1.15),
			Color3.fromRGB(232, 82, 70), Enum.Material.SmoothPlastic, false)
	end
	lamp(sx - 12, 0, sz + 11)
end

-- Round 3 bait-shop INTERIOR (enterable; door opening already in front wall).
-- Layout: centre aisle x 21..27 stays clear door->back; counter west,
-- shelves on back wall, rod rack east wall, collection board west wall.
-- Collidable furniture only where it should block; decor non-collidable.
do
	local sx, sz = 24, -27
	-- plank floor strips + oval rug + door mat (all flat, non-collidable)
	for i = 0, 7 do
		part(world, "ShopFloorPlank", Vector3.new(17.6, 0.12, 1.55), Vector3.new(sx, 0.66, sz - 6.2 + i * 1.78),
			i % 2 == 0 and WOOD_LIGHT or Color3.fromRGB(188, 146, 96), Enum.Material.WoodPlanks, false)
	end
	local rug = cyl(world, "ShopRug", 0.14, 7.6, Vector3.new(sx, 0.78, sz + 1), Color3.fromRGB(168, 72, 66), Enum.Material.SmoothPlastic, false)
	rug.Size = Vector3.new(0.14, 7.6, 10.5)
	local rugIn = cyl(world, "ShopRugInner", 0.16, 5.6, Vector3.new(sx, 0.8, sz + 1), Color3.fromRGB(232, 196, 150), Enum.Material.SmoothPlastic, false)
	rugIn.Size = Vector3.new(0.16, 5.6, 8.2)
	part(world, "DoorMat", Vector3.new(4.6, 0.14, 2.2), Vector3.new(sx, 0.72, sz + 6.2), Color3.fromRGB(86, 120, 104), Enum.Material.SmoothPlastic, false)
	-- wainscot + trim on back/side walls, ceiling beams
	part(world, "ShopWainscot", Vector3.new(17.8, 2.6, 0.24), Vector3.new(sx, 1.9, sz - 6.62), Color3.fromRGB(70, 130, 126), Enum.Material.WoodPlanks, false)
	for _, side in ipairs({ -1, 1 }) do
		part(world, "ShopWainscotSide", Vector3.new(0.24, 2.6, 14.2), Vector3.new(sx + side * 8.62, 1.9, sz), Color3.fromRGB(70, 130, 126), Enum.Material.WoodPlanks, false)
	end
	for i = -1, 1 do
		part(world, "ShopBeam", Vector3.new(18.4, 0.65, 0.8), Vector3.new(sx, 8.55, sz + i * 4.6), WOOD_DARK, Enum.Material.Wood, false)
	end
	-- Round 4 iter2: teal side/back walls above wainscot were flat in
	-- the bait-inside eye; horizontal siding lines give them a surface.
	for wy = 4.3, 8.1, 1.27 do
		part(world, "ShopSidingLine", Vector3.new(17.8, 0.22, 0.14),
			Vector3.new(sx, wy, sz - 6.58), Color3.fromRGB(52, 104, 100),
			Enum.Material.WoodPlanks, false)
		for _, side in ipairs({ -1, 1 }) do
			part(world, "ShopSidingLineSide", Vector3.new(0.14, 0.22, 14.2),
				Vector3.new(sx + side * 8.58, wy, sz), Color3.fromRGB(52, 104, 100),
				Enum.Material.WoodPlanks, false)
		end
	end
	-- L counter (west): body, plank front, top, register, scale, bait tins
	part(world, "ShopCounter", Vector3.new(3.2, 3.1, 9.5), Vector3.new(sx - 6.2, 2.15, sz - 0.5), Color3.fromRGB(120, 84, 52), Enum.Material.Wood, true)
	for i = 0, 5 do
		part(world, "CounterPlank", Vector3.new(0.18, 2.7, 1.35), Vector3.new(sx - 4.52, 2.05, sz - 4.4 + i * 1.58),
			i % 2 == 0 and WOOD_LIGHT or WOOD, Enum.Material.WoodPlanks, false)
	end
	part(world, "CounterTop", Vector3.new(3.9, 0.35, 10.3), Vector3.new(sx - 6.2, 3.88, sz - 0.5), WOOD_LIGHT, Enum.Material.WoodPlanks, true)
	part(world, "Register", Vector3.new(1.5, 1.15, 1.4), Vector3.new(sx - 6.6, 4.65, sz - 3.4), Color3.fromRGB(58, 68, 80), Enum.Material.Metal, false)
	part(world, "RegisterScreen", Vector3.new(1.25, 0.9, 0.16), Vector3.new(sx - 6.15, 5.45, sz - 3.4), Color3.fromRGB(150, 235, 200), Enum.Material.Neon, false, 0, Vector3.new(0, 90, -12))
	for i = 0, 3 do
		ball(world, "RegisterKey", Vector3.new(0.3, 0.18, 0.3), Vector3.new(sx - 6.05, 4.35, sz - 3.95 + i * 0.38), CREAM, Enum.Material.SmoothPlastic, false)
	end
	cyl(world, "CounterScale", 0.5, 1.7, Vector3.new(sx - 6.3, 4.3, sz + 0.6), Color3.fromRGB(170, 178, 188), Enum.Material.Metal, false)
	ball(world, "ScaleFish", Vector3.new(0.55, 0.45, 1.7), Vector3.new(sx - 6.3, 4.8, sz + 0.6), SPECIES_COLOR["Koi"], Enum.Material.SmoothPlastic, false)
	for i = 0, 4 do -- bait tins with coloured lids on the counter
		cyl(world, "BaitTin", 0.85, 0.95, Vector3.new(sx - 6.9 + (i % 2) * 1.25, 4.5, sz + 2.2 + math.floor(i / 2) * 1.25),
			Color3.fromRGB(210, 216, 222), Enum.Material.Metal, false)
		cyl(world, "BaitTinLid", 0.22, 1.02, Vector3.new(sx - 6.9 + (i % 2) * 1.25, 5.02, sz + 2.2 + math.floor(i / 2) * 1.25),
			({ Color3.fromRGB(232, 82, 70), Color3.fromRGB(250, 190, 70), Color3.fromRGB(90, 200, 220), Color3.fromRGB(150, 220, 130), Color3.fromRGB(190, 140, 255) })[i + 1],
			Enum.Material.SmoothPlastic, false)
	end
	-- back-wall shelves: 3 boards, jars (glass + contents + lid), tackle boxes
	for lvl = 0, 2 do
		local sy = 3.4 + lvl * 1.9
		part(world, "ShopShelf", Vector3.new(13.5, 0.32, 1.7), Vector3.new(sx + 0.6, sy, sz - 5.9), WOOD_DARK, Enum.Material.Wood, true)
		for _, bx in ipairs({ sx - 5.4, sx + 0.6, sx + 6.4 }) do
			wedge(world, "ShelfBracket", Vector3.new(0.4, 1.15, 1.45), Vector3.new(bx, sy - 0.72, sz - 6.05), WOOD_DARK, Enum.Material.Wood, false)
		end
		for i = 0, 6 do
			local jx = sx - 4.9 + i * 1.85
			if (i + lvl) % 3 == 2 then
				part(world, "ShelfTackle", Vector3.new(1.45, 0.95, 1.05), Vector3.new(jx, sy + 0.65, sz - 5.9),
					({ Color3.fromRGB(70, 160, 100), Color3.fromRGB(90, 150, 200), Color3.fromRGB(220, 120, 70) })[1 + (i % 3)],
					Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, (i % 2) * 10 - 5, 0))
				part(world, "ShelfTackleLatch", Vector3.new(0.4, 0.3, 0.12), Vector3.new(jx, sy + 0.8, sz - 5.32), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false)
			else
				local jar = cyl(world, "BaitJar", 1.25, 0.95, Vector3.new(jx, sy + 0.8, sz - 5.9),
					Color3.fromRGB(205, 238, 250), Enum.Material.Glass, false)
				jar.Transparency = 0.45
				ball(world, "BaitJarFill", Vector3.new(0.72, 0.8, 0.72), Vector3.new(jx, sy + 0.62, sz - 5.9),
					({ Color3.fromRGB(240, 150, 90), Color3.fromRGB(150, 200, 110), Color3.fromRGB(250, 210, 110) })[1 + ((i + lvl) % 3)],
					Enum.Material.SmoothPlastic, false)
				cyl(world, "BaitJarLid", 0.24, 1.02, Vector3.new(jx, sy + 1.52, sz - 5.9), Color3.fromRGB(196, 88, 66), Enum.Material.Metal, false)
			end
		end
	end
	-- east rod wall: rack rail + 5 angled rods with reels + price tags
	beam(world, "RodWallRail", Vector3.new(sx + 8.15, 6.3, sz - 4.6), Vector3.new(sx + 8.15, 6.3, sz + 4.6), 0.34, WOOD_DARK, Enum.Material.Wood, true)
	for i = 0, 4 do
		local rz = sz - 3.8 + i * 1.9
		beam(world, "WallRod", Vector3.new(sx + 7.15, 0.85, rz), Vector3.new(sx + 8.25, 6.9, rz), 0.15,
			ROD_TIERS[i + 1].blank, ROD_TIERS[i + 1].mat, false)
		ball(world, "WallRodReel", Vector3.new(0.55, 0.55, 0.55), Vector3.new(sx + 7.45, 2.35, rz + 0.3), ROD_TIERS[i + 1].accent, Enum.Material.Metal, false)
		part(world, "PriceTag", Vector3.new(0.1, 0.62, 0.85), Vector3.new(sx + 7.7, 4.6, rz), CREAM, Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, 0, 14))
	end
	-- west collection board: plaque + species dots (21) + mounted fish
	part(world, "CollectionBoard", Vector3.new(0.3, 4.6, 7.6), Vector3.new(sx - 8.55, 5.6, sz + 3.4), Color3.fromRGB(52, 66, 78), Enum.Material.Wood, false)
	for i = 0, 20 do
		local col, row = i % 7, math.floor(i / 7)
		ball(world, "CollectionDot", Vector3.new(0.18, 0.52, 0.52),
			Vector3.new(sx - 8.32, 6.9 - row * 1.25, sz + 0.9 + col * 0.85),
			({ Color3.fromRGB(210, 215, 220), Color3.fromRGB(80, 170, 255), Color3.fromRGB(190, 110, 255), Color3.fromRGB(255, 190, 40), Color3.fromRGB(255, 130, 230) })[1 + math.min(4, row + (col > 4 and 1 or 0))],
			Enum.Material.Neon, false)
	end
	for i, mz in ipairs({ sz - 3.6, sz + 5.9 }) do
		part(world, "MountPlaque", Vector3.new(0.24, 1.7, 3.4), Vector3.new(sx - 8.6, 6.4, mz), WOOD_DARK, Enum.Material.Wood, false)
		ball(world, "MountFish", Vector3.new(0.55, 1.0, 2.5), Vector3.new(sx - 8.25, 6.4, mz),
			i == 1 and SPECIES_COLOR["Golden Marlin"] or SPECIES_COLOR["Koi"], Enum.Material.SmoothPlastic, false)
		wedge(world, "MountTail", Vector3.new(0.4, 1.15, 0.9), Vector3.new(sx - 8.25, 6.4, mz + 1.65),
			Color3.fromRGB(120, 160, 190), Enum.Material.SmoothPlastic, false, Vector3.new(0, 180, 0))
	end
	-- hanging lanterns (2 point lights max: perf cap) + window light shafts
	for _, lz in ipairs({ sz - 2.4, sz + 3.2 }) do
		beam(world, "LanternCord", Vector3.new(sx, 8.5, lz), Vector3.new(sx, 7.15, lz), 0.09, WOOD_DARK, Enum.Material.Wood, false)
		local lampBall = ball(world, "ShopLantern", Vector3.new(0.85, 1.05, 0.85), Vector3.new(sx, 6.55, lz), Color3.fromRGB(255, 214, 130), Enum.Material.Neon, false)
		lampBall.CanQuery = false
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 210, 150); pl.Brightness = 1.9; pl.Range = 23
		pl.Parent = lampBall
	end
	for _, wx in ipairs({ sx - 6.3, sx + 6.3 }) do
		local shaft = wedge(world, "WindowShaft", Vector3.new(3.2, 6.5, 5.5), Vector3.new(wx, 3.6, sz + 4.4),
			Color3.fromRGB(255, 226, 170), Enum.Material.SmoothPlastic, false, Vector3.new(24, 0, 0), 0.93)
		shaft.CanQuery = false; shaft.CastShadow = false
	end
	-- corner crates/barrel/stool/plant (east-front corner, out of the aisle)
	crate(sx + 6.9, 1.55, sz + 5.6, 2.5, 12)
	barrel(sx + 4.6, 2.1, sz + 6.1, Color3.fromRGB(86, 160, 120))
	cyl(world, "ShopStool", 0.4, 1.7, Vector3.new(sx - 4.1, 2.5, sz + 4.6), WOOD_LIGHT, Enum.Material.Wood, true)
	cyl(world, "StoolLeg", 1.9, 0.5, Vector3.new(sx - 4.1, 1.55, sz + 4.6), WOOD_DARK, Enum.Material.Wood, true)
	cyl(world, "PlantPot", 1.5, 1.6, Vector3.new(sx + 7.6, 1.35, sz - 5.6), Color3.fromRGB(196, 96, 66), Enum.Material.SmoothPlastic, true)
	for i = 0, 4 do
		local ang = i / 5 * math.pi * 2
		beam(world, "PlantLeaf", Vector3.new(sx + 7.6, 2.1, sz - 5.6),
			Vector3.new(sx + 7.6 + math.cos(ang) * 1.5, 3.9, sz - 5.6 + math.sin(ang) * 1.5), 0.34,
			Color3.fromRGB(64, 168, 88), Enum.Material.Grass, false)
	end
	-- Interior/entry readability pass: cream upper liner on back wall,
	-- aisle runner, counter props (bare-counter fix), entry bench/planters.
	part(world, "ShopLinerBack", Vector3.new(17.8, 3.6, 0.22), Vector3.new(sx, 7.0, sz - 6.6),
		Color3.fromRGB(242, 230, 202), Enum.Material.SmoothPlastic, false)
	part(world, "AisleRunner", Vector3.new(4.6, 0.12, 11.5), Vector3.new(sx, 0.74, sz + 0.6),
		Color3.fromRGB(150, 62, 56), Enum.Material.Fabric, false)
	part(world, "AisleRunnerInner", Vector3.new(3.8, 0.13, 10.7), Vector3.new(sx, 0.75, sz + 0.6),
		Color3.fromRGB(206, 150, 92), Enum.Material.Fabric, false)
	for i, tc in ipairs({ Color3.fromRGB(220, 90, 70), Color3.fromRGB(90, 180, 120),
		Color3.fromRGB(240, 190, 80), Color3.fromRGB(110, 170, 220) }) do
		cyl(world, "CounterBaitTin", 0.95, 0.85, Vector3.new(sx - 6.2, 4.55, sz + 2.2 + i * 1.0),
			tc, Enum.Material.Metal, false)
		cyl(world, "CounterBaitTinLid", 0.22, 0.92, Vector3.new(sx - 6.2, 5.1, sz + 2.2 + i * 1.0),
			CREAM, Enum.Material.SmoothPlastic, false)
	end
	part(world, "CounterLedger", Vector3.new(1.9, 0.28, 1.4), Vector3.new(sx - 6.0, 4.2, sz - 1.8),
		Color3.fromRGB(110, 52, 44), Enum.Material.Leather, false)
	part(world, "CounterLedgerPage", Vector3.new(1.7, 0.3, 1.2), Vector3.new(sx - 6.0, 4.24, sz - 1.8),
		CREAM, Enum.Material.SmoothPlastic, false)
	cyl(world, "CounterMug", 0.75, 0.62, Vector3.new(sx - 5.2, 4.45, sz - 2.9),
		Color3.fromRGB(70, 150, 190), Enum.Material.SmoothPlastic, false)
	part(world, "EntryBench", Vector3.new(6.5, 0.45, 1.9), Vector3.new(sx - 7.5, 1.55, sz + 10.5),
		WOOD_LIGHT, Enum.Material.WoodPlanks, true)
	part(world, "EntryBenchBack", Vector3.new(6.5, 1.7, 0.32), Vector3.new(sx - 7.5, 2.7, sz + 9.7),
		WOOD_DARK, Enum.Material.Wood, false)
	for _, px in ipairs({ sx - 5.2, sx + 5.2 }) do
		part(world, "EntryPlanter", Vector3.new(3.4, 1.7, 1.9), Vector3.new(px, 1.35, sz + 9.3),
			Color3.fromRGB(150, 96, 54), Enum.Material.WoodPlanks, true)
		for i = -1, 1 do
			ball(world, "EntryPlanterBush", Vector3.new(1.45, 1.35, 1.45),
				Vector3.new(px + i * 1.05, 2.75, sz + 9.3),
				Color3.fromRGB(64, 168, 88), Enum.Material.Grass, false)
			ball(world, "EntryPlanterFlower", Vector3.new(0.5, 0.5, 0.5),
				Vector3.new(px + i * 1.05 + 0.35, 3.35, sz + 8.9),
				Color3.fromRGB(244, 150, 170), Enum.Material.SmoothPlastic, false)
		end
	end
	part(world, "OpenSignPost", Vector3.new(0.42, 5.0, 0.42), Vector3.new(sx + 7.8, 2.5, sz + 10.8),
		WOOD_DARK, Enum.Material.Wood, true)
	local openBoard = part(world, "OpenBoard", Vector3.new(4.4, 1.9, 0.35),
		Vector3.new(sx + 7.8, 5.7, sz + 10.8), Color3.fromRGB(38, 120, 76), Enum.Material.Wood, true)
	sign(openBoard, "OPEN", Color3.fromRGB(255, 244, 205), 0.4, 120, 1.7)
	-- Vibrant reference pass: striped bait stall + bunting + lantern.
	for _, px in ipairs({ sx + 12.5, sx + 22.5 }) do
		part(world, "StallPost", Vector3.new(0.55, 8.8, 0.55),
			Vector3.new(px, 4.4, sz + 12), WOOD_DARK, Enum.Material.Wood, true)
	end
	for i = 0, 5 do
		part(world, "StallAwning", Vector3.new(1.8, 0.32, 6.4),
			Vector3.new(sx + 13.3 + i * 1.75, 9.3, sz + 12.6),
			i % 2 == 0 and Color3.fromRGB(255, 90, 120) or Color3.fromRGB(250, 248, 240),
			Enum.Material.Fabric, false, 0, Vector3.new(14, 0, 0))
	end
	part(world, "StallCounter", Vector3.new(10.5, 0.5, 4.6),
		Vector3.new(sx + 17.5, 2.1, sz + 12), WOOD_LIGHT, Enum.Material.WoodPlanks, true)
	for i, cc2 in ipairs({ Color3.fromRGB(255, 92, 60), Color3.fromRGB(255, 196, 40),
		Color3.fromRGB(60, 220, 170), Color3.fromRGB(120, 170, 255) }) do
		part(world, "StallGoods", Vector3.new(1.7, 1.9, 1.7),
			Vector3.new(sx + 14 + i * 2.3, 3.3, sz + 12), cc2,
			Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, i * 19, 0))
	end
	for i = 0, 7 do
		wedge(world, "Bunting", Vector3.new(1.6, 2.0, 0.14),
			Vector3.new(sx - 11 + i * 3.2, 11.2 - math.sin(i / 7 * math.pi) * 1.1, sz + 10.5),
			({ Color3.fromRGB(255, 80, 60), Color3.fromRGB(255, 190, 40),
			Color3.fromRGB(50, 200, 110), Color3.fromRGB(60, 160, 255) })[i % 4 + 1],
			Enum.Material.Fabric, false, Vector3.new(0, 0, 180))
	end
	part(world, "LanternPost", Vector3.new(0.5, 8.4, 0.5),
		Vector3.new(sx - 13.5, 4.2, sz + 11), WOOD_DARK, Enum.Material.Wood, true)
	part(world, "LanternGlow", Vector3.new(1.5, 1.9, 1.5),
		Vector3.new(sx - 13.5, 8.9, sz + 11), Color3.fromRGB(255, 196, 80),
		Enum.Material.Neon, false)
	-- Texture/models pass (procedural): liner wood grain, counter plank
	-- grain, roof shingle rows, dock stains, sand/grass variation,
	-- cone shrubs in entry planters. Decor only.
	for i = 0, 2 do
		part(world, "TexWoodGrain", Vector3.new(17.8, 0.15, 0.1),
			Vector3.new(sx, 5.9 + i * 1.1, sz - 6.45),
			i % 2 == 0 and Color3.fromRGB(218, 200, 168) or Color3.fromRGB(230, 214, 184),
			Enum.Material.Wood, false)
	end
	for i = 0, 5 do -- counter-front plank grain (vertical seams)
		part(world, "TexCounterPlank", Vector3.new(0.14, 2.7, 0.16),
			Vector3.new(sx - 4.55, 2.05, sz - 4.6 + i * 1.65),
			Color3.fromRGB(88, 60, 36), Enum.Material.Wood, false)
	end
	for i = 0, 3 do -- shingle rows on front roof slope
		part(world, "TexShingle", Vector3.new(20.5, 0.3, 1.05),
			Vector3.new(sx, 9.7 + i * 1.15, sz + 7.6 - i * 1.75),
			i % 2 == 0 and Color3.fromRGB(150, 84, 62) or Color3.fromRGB(170, 100, 74),
			Enum.Material.Slate, false, 0, Vector3.new(32, 0, 0))
	end
	for i, sp in ipairs({ { -6, 13 }, { 7, 15 }, { -11, 20 } }) do
		part(world, "TexDockStain", Vector3.new(4.6, 0.06, 2.8),
			Vector3.new(sx + sp[1], 0.68, sz + sp[2]),
			Color3.fromRGB(104, 84, 60), Enum.Material.WoodPlanks, false, 0.3,
			Vector3.new(0, i * 24, 0))
	end
	for i, gp in ipairs({ { -14, 12 }, { 14, 14 }, { -16, 22 } }) do
		part(world, "TexGroundPatch", Vector3.new(6.5, 0.1, 4.2),
			Vector3.new(sx + gp[1], 0.62, sz + gp[2]),
			i % 2 == 0 and Color3.fromRGB(226, 204, 156) or Color3.fromRGB(120, 168, 96),
			i % 2 == 0 and Enum.Material.Sand or Enum.Material.Grass, false, 0,
			Vector3.new(0, i * 29, 0))
	end
	for _, px in ipairs({ sx - 5.2, sx + 5.2 }) do -- cone shrubs
		wedge(world, "ModelConeShrub", Vector3.new(2.1, 3.1, 2.1),
			Vector3.new(px, 4.3, sz + 9.3), Color3.fromRGB(52, 140, 78),
			Enum.Material.Grass, false, Vector3.new(0, 45, 0))
	end
	-- shopkeeper behind the counter (wave role; reacts to nearby catches)
	local keeper = makeNPC("Bait Keeper Bea", Vector3.new(sx - 7.3, 0.6, sz - 0.6), -90,
		Color3.fromRGB(70, 160, 150), Color3.fromRGB(96, 74, 58), Color3.fromRGB(196, 140, 105),
		Color3.fromRGB(250, 190, 70), "bandana")
	keeper.role = "wave"
	keeper.phrase = "Bea: Bait, rods, tall tales - all stocked!"
	table.insert(anim.npcs, keeper)
end

-- Wave 2 interior layer 2: STOCK ROOM (east-back nook behind a partition
-- with a curtained doorway; rod wall now reads as rod storage) + back
-- LOADING DOCK behind the shop (platform/awning/hand truck/Dockhand Doss).
-- Map kept: partition inside the existing shell, dock on sand behind it.
-- Aisle x21.2..26.8 untouched; doorway lane + dock approach path-audited.
do
	local sx, sz = 24, -27
	-- partition x=28.2, doorway gap z -28.8..-26.0, lintel above
	part(world, "StockWallA", Vector3.new(0.55, 7.6, 4.6), Vector3.new(sx + 4.2, 4.4, sz - 4.1), Color3.fromRGB(150, 118, 82), Enum.Material.WoodPlanks, true)
	part(world, "StockWallB", Vector3.new(0.55, 7.6, 1.6), Vector3.new(sx + 4.2, 4.4, sz + 1.8), Color3.fromRGB(150, 118, 82), Enum.Material.WoodPlanks, true)
	part(world, "StockLintel", Vector3.new(0.55, 1.9, 2.9), Vector3.new(sx + 4.2, 7.35, sz - 0.4), Color3.fromRGB(150, 118, 82), Enum.Material.WoodPlanks, true)
	cyl(world, "StockDoorPost", 6.4, 0.5, Vector3.new(sx + 4.2, 3.8, sz - 1.85), WOOD_DARK, Enum.Material.Wood, true)
	cyl(world, "StockDoorPost", 6.4, 0.5, Vector3.new(sx + 4.2, 3.8, sz + 1.05), WOOD_DARK, Enum.Material.Wood, true)
	for i = 0, 3 do -- bead curtain strips in the doorway (walk-through decor)
		local cur = part(world, "StockCurtain", Vector3.new(0.12, 5.6, 0.3), Vector3.new(sx + 4.2, 3.6, sz - 1.35 + i * 0.62),
			({ Color3.fromRGB(90, 200, 220), Color3.fromRGB(250, 190, 70), Color3.fromRGB(232, 120, 150), Color3.fromRGB(150, 220, 130) })[i + 1],
			Enum.Material.SmoothPlastic, false, 0.35)
		cur.CanQuery = false
	end
	local stockSign = part(world, "StockSign", Vector3.new(0.24, 1.15, 3.6), Vector3.new(sx + 3.85, 7.35, sz - 0.4), WOOD_DARK, Enum.Material.Wood, false)
	sign(stockSign, "STOCK ROOM", Color3.fromRGB(255, 232, 165), 0.1, 110, 1.1)
	-- bait fridge (north-east corner) with glass door + fish silhouettes
	part(world, "BaitFridge", Vector3.new(2.6, 5.2, 2.2), Vector3.new(sx + 6.6, 3.2, sz - 5.4), Color3.fromRGB(214, 228, 234), Enum.Material.Metal, true)
	local fridgeDoor = part(world, "BaitFridgeDoor", Vector3.new(0.18, 4.2, 1.8), Vector3.new(sx + 5.25, 3.4, sz - 5.4), Color3.fromRGB(170, 225, 245), Enum.Material.Glass, false, 0.4)
	fridgeDoor.CanQuery = false
	beam(world, "FridgeHandle", Vector3.new(sx + 5.1, 4.6, sz - 4.7), Vector3.new(sx + 5.1, 3.2, sz - 4.7), 0.16, Color3.fromRGB(90, 100, 112), Enum.Material.Metal, false)
	for i = 0, 2 do
		ball(world, "FridgeFish", Vector3.new(0.4, 0.55, 1.5), Vector3.new(sx + 5.55, 2.4 + i * 1.25, sz - 5.4),
			({ Color3.fromRGB(150, 200, 230), Color3.fromRGB(250, 170, 90), Color3.fromRGB(170, 230, 190) })[i + 1], Enum.Material.SmoothPlastic, false)
	end
	-- ice chest against the partition (north segment, out of the doorway lane)
	part(world, "IceChest", Vector3.new(1.9, 1.7, 3.2), Vector3.new(sx + 5.5, 1.45, sz - 3.9), Color3.fromRGB(90, 150, 200), Enum.Material.SmoothPlastic, true)
	part(world, "IceChestLid", Vector3.new(2.05, 0.35, 3.35), Vector3.new(sx + 5.5, 2.45, sz - 3.9), CREAM, Enum.Material.SmoothPlastic, false)
	for i = 0, 3 do
		ball(world, "IceCube", Vector3.new(0.5, 0.4, 0.5), Vector3.new(sx + 5.2 + (i % 2) * 0.7, 2.75, sz - 4.7 + math.floor(i / 2) * 1.4),
			Color3.fromRGB(215, 242, 255), Enum.Material.Glass, false)
	end
	-- north stock shelf over the plant corner: spare jars + coiled line spools
	part(world, "StockShelf", Vector3.new(4.4, 0.3, 1.3), Vector3.new(sx + 6.2, 6.1, sz - 6.1), WOOD_DARK, Enum.Material.Wood, true)
	for i = 0, 3 do
		cyl(world, "LineSpool", 0.85, 0.8, Vector3.new(sx + 4.7 + i * 1.05, 6.7, sz - 6.1),
			({ Color3.fromRGB(240, 200, 90), Color3.fromRGB(90, 200, 220), Color3.fromRGB(232, 120, 150), Color3.fromRGB(150, 220, 130) })[i + 1],
			Enum.Material.SmoothPlastic, false)
	end
	-- hanging net on the partition (ring + cross cords) + clipboard
	local netRing = cyl(world, "StockNetRing", 0.22, 2.3, Vector3.new(sx + 4.65, 5.6, sz - 4.3), Color3.fromRGB(196, 170, 120), Enum.Material.Wood, false, Vector3.new(0, 0, 0))
	netRing.CanQuery = false
	for i = -1, 1 do
		beam(world, "StockNetCord", Vector3.new(sx + 4.65, 6.65, sz - 4.3 + i * 0.65), Vector3.new(sx + 4.65, 4.55, sz - 4.3 + i * 0.65), 0.07, Color3.fromRGB(220, 210, 180), Enum.Material.SmoothPlastic, false)
		beam(world, "StockNetCord", Vector3.new(sx + 4.65, 5.6 + i * 0.65, sz - 5.35), Vector3.new(sx + 4.65, 5.6 + i * 0.65, sz - 3.25), 0.07, Color3.fromRGB(220, 210, 180), Enum.Material.SmoothPlastic, false)
	end
	part(world, "StockClipboard", Vector3.new(0.14, 1.3, 0.9), Vector3.new(sx + 3.88, 4.6, sz + 1.8), Color3.fromRGB(226, 214, 186), Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, 0, 6))
	-- stacked tackle crates at the room's south end (simple 2-part crates)
	for i = 0, 2 do
		local cy = 1.25 + i * 1.35
		part(world, "StockCrate", Vector3.new(2.3, 1.3, 2.3), Vector3.new(sx + 7.3, cy, sz + 2.7),
			({ Color3.fromRGB(70, 160, 100), Color3.fromRGB(90, 150, 200), Color3.fromRGB(220, 140, 70) })[i + 1], Enum.Material.SmoothPlastic, true, 0, Vector3.new(0, i * 9 - 6, 0))
		part(world, "StockCrateLid", Vector3.new(2.45, 0.28, 2.45), Vector3.new(sx + 7.3, cy + 0.78, sz + 2.7), WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, i * 9 - 6, 0))
		part(world, "StockCrateBand", Vector3.new(2.38, 0.3, 2.38), Vector3.new(sx + 7.3, cy, sz + 2.7), WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, i * 9 - 6, 0))
	end
	-- BACK DOCK: platform behind the shop + west steps + awning + dressing
	part(world, "DockPlatform", Vector3.new(14, 0.7, 3.8), Vector3.new(sx, 0.35, sz - 9.6), WOOD, Enum.Material.WoodPlanks, true)
	for i = 0, 5 do
		part(world, "DockPlank", Vector3.new(13.7, 0.12, 0.5), Vector3.new(sx, 0.74, sz - 11.1 + i * 0.62),
			i % 2 == 0 and WOOD_LIGHT or Color3.fromRGB(188, 146, 96), Enum.Material.WoodPlanks, false)
	end
	part(world, "DockStep", Vector3.new(1.6, 0.45, 3.2), Vector3.new(sx - 7.7, 0.22, sz - 9.6), WOOD_DARK, Enum.Material.WoodPlanks, true)
	for _, px in ipairs({ sx - 6.4, sx + 6.4 }) do
		cyl(world, "DockPost", 6.2, 0.5, Vector3.new(px, 3.4, sz - 11.2), WOOD_DARK, Enum.Material.Wood, true)
		beam(world, "DockBrace", Vector3.new(px, 5.9, sz - 11.2), Vector3.new(px, 7.1, sz - 8.2), 0.28, WOOD_DARK, Enum.Material.Wood, false)
	end
	local awning = wedge(world, "DockAwning", Vector3.new(14.6, 1.6, 4.6), Vector3.new(sx, 7.3, sz - 9.7), Color3.fromRGB(86, 160, 150), Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 0))
	awning.CanQuery = false
	beam(world, "DockAwningTrim", Vector3.new(sx - 7.2, 6.55, sz - 11.9), Vector3.new(sx + 7.2, 6.55, sz - 11.9), 0.3, CREAM, Enum.Material.SmoothPlastic, false)
	local dockSign = part(world, "DockSign", Vector3.new(5.6, 1.5, 0.3), Vector3.new(sx - 4.2, 5.55, sz - 11.85), WOOD_DARK, Enum.Material.Wood, false)
	sign(dockSign, "BAIT DELIVERIES", Color3.fromRGB(190, 240, 255), 0.1, 170, 1.4)
	-- hand truck with a fish crate, coiled rope, bait barrels (simple builds)
	beam(world, "HandTruckRail", Vector3.new(sx - 4.6, 0.8, sz - 10.6), Vector3.new(sx - 4.6, 4.4, sz - 9.9), 0.2, Color3.fromRGB(196, 80, 60), Enum.Material.Metal, false)
	beam(world, "HandTruckRail", Vector3.new(sx - 3.4, 0.8, sz - 10.6), Vector3.new(sx - 3.4, 4.4, sz - 9.9), 0.2, Color3.fromRGB(196, 80, 60), Enum.Material.Metal, false)
	beam(world, "HandTruckBar", Vector3.new(sx - 4.6, 4.4, sz - 9.9), Vector3.new(sx - 3.4, 4.4, sz - 9.9), 0.2, Color3.fromRGB(196, 80, 60), Enum.Material.Metal, false)
	for _, wx in ipairs({ sx - 4.75, sx - 3.25 }) do
		cyl(world, "HandTruckWheel", 0.3, 0.95, Vector3.new(wx, 1.15, sz - 10.65), Color3.fromRGB(44, 46, 54), Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 0))
	end
	part(world, "DockFishCrate", Vector3.new(2.2, 1.5, 1.9), Vector3.new(sx - 4.0, 1.9, sz - 10.2), Color3.fromRGB(90, 150, 200), Enum.Material.SmoothPlastic, true, 0, Vector3.new(-10, 0, 0))
	ball(world, "DockFish", Vector3.new(0.5, 0.45, 1.6), Vector3.new(sx - 4.0, 2.85, sz - 10.2), SPECIES_COLOR["Snapper"], Enum.Material.SmoothPlastic, false)
	for i = 0, 2 do
		local coil = cyl(world, "RopeCoil", 0.32, 1.9 - i * 0.35, Vector3.new(sx + 5.6, 0.95 + i * 0.34, sz - 10.4), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		coil.CanQuery = false
	end
	barrel(sx + 3.4, 2.2, sz - 10.3, Color3.fromRGB(86, 160, 120))
	-- dockhand (pair-chatter partner for Bea; wave role, reacts to catches)
	local doss = makeNPC("Dockhand Doss", Vector3.new(sx + 1.2, 0.7, sz - 10.1), 180,
		Color3.fromRGB(220, 140, 70), Color3.fromRGB(70, 84, 96), Color3.fromRGB(150, 102, 72),
		Color3.fromRGB(90, 200, 220), "cap")
	doss.role = "wave"
	doss.phrase = "Doss: Fresh bait in, every morning!"
	table.insert(anim.npcs, doss)
end

-- beach dressing: umbrellas, towels, cooler, sandcastle, palms, fence
local function umbrella(x, z, c1, c2)
	cyl(world, "UmbrellaPole", 6.4, 0.32, Vector3.new(x, 3.2, z), CREAM, Enum.Material.Metal, false, Vector3.new(8, 0, 90))
	for i = 0, 7 do
		local ang = i / 8 * math.pi * 2
		wedge(world, "UmbrellaPanel", Vector3.new(3.4, 1.5, 2.6),
			Vector3.new(x + math.cos(ang) * 2.15, 6.55, z + math.sin(ang) * 2.15),
			(i % 2 == 0) and c1 or c2, Enum.Material.SmoothPlastic, false,
			Vector3.new(0, -math.deg(ang) + 270, 0)) -- tall edge at pole, slope down outward
	end
	ball(world, "UmbrellaTop", Vector3.new(0.6, 0.6, 0.6), Vector3.new(x, 7.45, z), c1, Enum.Material.SmoothPlastic, false)
end
umbrella(38, -6, Color3.fromRGB(232, 82, 70), CREAM)
umbrella(-40, -4, Color3.fromRGB(70, 150, 220), CREAM)
umbrella(46, -20, Color3.fromRGB(250, 190, 70), CREAM)
for i, t in ipairs({ { 36, -2, 20 }, { 41, -9, -14 }, { -37, -1, 8 }, { -43, -8, 30 } }) do
	part(world, "Towel", Vector3.new(3.2, 0.16, 6), Vector3.new(t[1], 0.12, t[2]),
		({ Color3.fromRGB(250, 140, 90), Color3.fromRGB(90, 200, 220), Color3.fromRGB(250, 210, 90), Color3.fromRGB(170, 130, 250) })[i],
		Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, t[3], 0))
end
part(world, "Cooler", Vector3.new(2.4, 1.7, 1.6), Vector3.new(39.5, 0.85, -4.5), Color3.fromRGB(240, 244, 248), Enum.Material.SmoothPlastic)
part(world, "CoolerLid", Vector3.new(2.55, 0.4, 1.75), Vector3.new(39.5, 1.85, -4.5), Color3.fromRGB(70, 150, 220), Enum.Material.SmoothPlastic, false)
-- sandcastle
cyl(world, "Sandcastle", 2.6, 3.4, Vector3.new(-34, 1.3, 2), Color3.fromRGB(238, 214, 168), Enum.Material.Sand)
cyl(world, "Sandcastle", 3.6, 2.2, Vector3.new(-31.8, 1.8, 3.4), Color3.fromRGB(238, 214, 168), Enum.Material.Sand)
wedge(world, "CastleFlag", Vector3.new(0.12, 0.9, 1.3), Vector3.new(-31.8, 4.3, 3.9), Color3.fromRGB(232, 82, 70), Enum.Material.SmoothPlastic, false)
palm(30, -38, 0.9, 1.05); palm(42, -14, -0.7, 0.95); palm(-44, -34, 0.8, 1.1)
palm(-36, -44, -0.6, 0.9); palm(14, -46, 0.7, 1.0); palm(-14, -47, -0.9, 0.92); palm(50, -34, 0.6, 0.85)
-- low fence along the grass edge with a gap at the boardwalk
for fx = -52, 52, 4 do
	if math.abs(fx) > 5 then
		part(world, "FencePost", Vector3.new(0.42, 2.4, 0.42), Vector3.new(fx, 1.2, -41), CREAM, Enum.Material.Wood)
	end
end
part(world, "FenceRail", Vector3.new(46, 0.32, 0.3), Vector3.new(-29, 1.95, -41), CREAM, Enum.Material.Wood, false)
part(world, "FenceRail", Vector3.new(46, 0.32, 0.3), Vector3.new(29, 1.95, -41), CREAM, Enum.Material.Wood, false)
lamp(5.5, 0, -8); lamp(-5.5, 0, -34)
-- shoreline: wet-sand strip + foam lace where sand meets water (gap at pier)
for fx = -54, 54, 4.5 do
	if math.abs(fx) > 16 then
		local wet = part(world, "WetSand", Vector3.new(4.6, 0.22, 3.4), Vector3.new(fx, -0.12, 3.6),
			Color3.fromRGB(206, 176, 128), Enum.Material.Sand, false)
		wet.CanQuery = false
		local lace = part(world, "ShoreFoam", Vector3.new(rng:NextNumber(2.6, 4.2), 0.16, 1.1),
			Vector3.new(fx + rng:NextNumber(-0.8, 0.8), -0.55, 5.6),
			Color3.fromRGB(244, 251, 255), Enum.Material.SmoothPlastic, false, 0.35)
		lace.CanQuery = false
	end
end
-- dune grass tufts along the grass/sand edge + shells and starfish on sand
for i = 1, 22 do
	local gx = rng:NextNumber(-54, 54)
	if math.abs(gx) > 6 then
		wedge(world, "DuneGrass", Vector3.new(1.5, rng:NextNumber(1.4, 2.3), 1.5),
			Vector3.new(gx, 0.75, rng:NextNumber(-42, -38)),
			Color3.fromRGB(110, 176, 92), Enum.Material.Grass, false,
			Vector3.new(0, rng:NextNumber(0, 180), 0))
	end
end
for i = 1, 14 do
	local sx2, sz2 = rng:NextNumber(-50, 50), rng:NextNumber(-36, 0)
	if math.abs(sx2) > 7 then
		ball(world, "Shell", Vector3.new(0.62, 0.34, 0.62), Vector3.new(sx2, 0.16, sz2),
			({ Color3.fromRGB(250, 226, 214), Color3.fromRGB(244, 196, 178), CREAM })[1 + (i % 3)],
			Enum.Material.SmoothPlastic, false)
	end
end
for i, st in ipairs({ { 30, -12 }, { -28, -6 }, { 44, -28 }, { -46, -18 }, { 18, -2 }, { -16, -34 } }) do
	for arm = 0, 4 do
		local ang = arm / 5 * math.pi * 2
		beam(world, "Starfish", Vector3.new(st[1], 0.2, st[2]),
			Vector3.new(st[1] + math.cos(ang) * 1.15, 0.2, st[2] + math.sin(ang) * 1.15),
			0.42, Color3.fromRGB(246, 150, 84), Enum.Material.SmoothPlastic, false)
	end
end

---------------------------------------------------------------- piers + spots
local spots = {} -- { pos, area, disc }
local function makeSpot(x, deckTopY, z, area, color)
	local disc = cyl(world, "FishingSpot", 0.35, 4.8, Vector3.new(x, deckTopY + 0.18, z),
		color, Enum.Material.Neon, false)
	disc.Transparency = 0.22
	disc.CanQuery = false
	for i = 0, 4 do -- beaded ring (W2 trim 6->5 beads/spot, 26 spots)
		local ang = i / 5 * math.pi * 2
		local bead = ball(world, "SpotBead", Vector3.new(0.42, 0.3, 0.42),
			Vector3.new(x + math.cos(ang) * 2.45, deckTopY + 0.3, z + math.sin(ang) * 2.45),
			color, Enum.Material.Neon, false, 0.15)
		bead.CanQuery = false
	end
	local inner = cyl(world, "SpotCore", 0.42, 2.5, Vector3.new(x, deckTopY + 0.2, z),
		Color3.fromRGB(255, 255, 255), Enum.Material.Neon, false)
	inner.Transparency = 0.35
	inner.CanQuery = false
	-- little bucket + tackle box beside some spots
	if (math.floor(x + z) % 2 == 0) then
		cyl(world, "Bucket", 1.25, 1.35, Vector3.new(x + ((x < 0) and -2.6 or 2.6), deckTopY + 0.62, z + 1.8),
			Color3.fromRGB(90, 150, 200), Enum.Material.Metal)
		part(world, "TackleBox", Vector3.new(1.7, 0.85, 1.05), Vector3.new(x + ((x < 0) and -2.6 or 2.6), deckTopY + 0.42, z - 1.9),
			Color3.fromRGB(70, 160, 100), Enum.Material.SmoothPlastic, true, 0, Vector3.new(0, 18, 0))
	end
	-- slim light shaft + floating ring (was a solid-looking slab in renders)
	local pillar = cyl(world, "SpotPillar", 4.4, 0.42, Vector3.new(x, deckTopY + 3.2, z), color, Enum.Material.Neon, false)
	pillar.Transparency = 0.9; pillar.CanQuery = false; pillar.CastShadow = false
	local spotRing = ball(world, "SpotOrb", Vector3.new(0.62, 0.62, 0.62), Vector3.new(x, deckTopY + 5.5, z), color, Enum.Material.Neon, false, 0.25)
	spotRing.CanQuery = false; spotRing.CastShadow = false
	table.insert(spots, { pos = Vector3.new(x, deckTopY + 1, z), area = area, disc = disc, ring = spotRing, ringY = deckTopY + 5.5 })
end

local function bunting(x1, y1, z1, x2, y2, z2)
	local cols = { Color3.fromRGB(232, 82, 70), Color3.fromRGB(250, 190, 70), Color3.fromRGB(90, 200, 220), Color3.fromRGB(150, 220, 130) }
	local n = 7
	local prev = Vector3.new(x1, y1, z1)
	for i = 1, n do
		local t = i / n
		local sag = math.sin(t * math.pi) * -1.15
		local p = Vector3.new(x1 + (x2 - x1) * t, y1 + (y2 - y1) * t + sag, z1 + (z2 - z1) * t)
		beam(world, "BuntingRope", prev, p, 0.07, Color3.fromRGB(70, 58, 46), Enum.Material.SmoothPlastic, false)
		if i < n then
			local flag = wedge(world, "BuntingFlag", Vector3.new(0.08, 0.8, 0.68), p + Vector3.new(0, -0.42, 0),
				cols[1 + (i % 4)], Enum.Material.SmoothPlastic, false, Vector3.new(0, 90, 0))
			table.insert(anim.flags, { p = flag, base = flag.CFrame, ph = i * 0.7 })
		end
		prev = p
	end
end

local function makeDeck(name, width, z1, z2, deckTopY, color, area, spotColor, spotXs, spotZs, railColor)
	local depth = z2 - z1
	local cz = (z1 + z2) / 2
	part(world, name, Vector3.new(width, 1, depth), Vector3.new(0, deckTopY - 0.5, cz), color, Enum.Material.WoodPlanks)
	-- edge beams + plank seams + centre runner
	for _, side in ipairs({ -1, 1 }) do
		part(world, "DeckEdge", Vector3.new(0.8, 1.15, depth), Vector3.new(side * (width / 2 - 0.4), deckTopY - 0.45, cz),
			WOOD_DARK, Enum.Material.Wood, false)
	end
	part(world, "DeckRunner", Vector3.new(4.2, 0.14, depth), Vector3.new(0, deckTopY + 0.06, cz),
		Color3.fromRGB(178, 62, 58), Enum.Material.SmoothPlastic, false, 0.12)
	for _, side in ipairs({ -1, 1 }) do
		part(world, "RunnerBorder", Vector3.new(0.34, 0.16, depth), Vector3.new(side * 1.95, deckTopY + 0.07, cz),
			Color3.fromRGB(240, 220, 180), Enum.Material.SmoothPlastic, false, 0.3)
	end
	-- plank-grain surface: staggered board rows (jittered shades), grain
	-- streaks, knots and nail heads -- the deck reads as boards, not a slab
	local rowI = 0
	for z = z1 + 1.1, z2 - 0.6, 2.2 do
		rowI = rowI + 1
		local segs = math.max(3, math.floor(width / 7)) -- R2: no 9-15 stud slabs on wide decks
		for sg = 0, segs - 1 do
			local segW = (width - 1.2) / segs
			local sx = -(width - 1.2) / 2 + segW * (sg + 0.5)
			-- Round 4: deep platform is grey metal; the wood tone spread
			-- read as one flat field in the arrival eye. Wider spread +
			-- rivets (below) make it read as riveted plate.
			local tone = area == "deep" and (0.60 + ((rowI * 3 + sg * 7) % 5) * 0.17)
				or (0.78 + ((rowI * 3 + sg * 7) % 5) * 0.11)
			local boardCol = Color3.new(math.clamp(color.R * tone, 0, 1), math.clamp(color.G * tone, 0, 1), math.clamp(color.B * tone, 0, 1))
			local board = part(world, "DeckBoard", Vector3.new(segW - 0.14, 0.13, 2.02),
				Vector3.new(sx, deckTopY + 0.045, z), boardCol, Enum.Material.WoodPlanks, false)
			board.CanQuery = false
			if area == "deep" and (rowI + sg) % 2 == 0 then
				for _, rx in ipairs({ -segW / 2 + 0.55, segW / 2 - 0.55 }) do
					local rivet = cyl(world, "DeckRivet", 0.1, 0.34,
						Vector3.new(sx + rx, deckTopY + 0.14, z),
						Color3.fromRGB(58, 64, 78), Enum.Material.Metal, false)
					rivet.CanQuery = false
				end
			end
			if (rowI + sg) % 4 == 0 then -- grain streak (W2 trim) along the board
				local gr = part(world, "DeckGrain", Vector3.new(segW * rng:NextNumber(0.25, 0.45), 0.04, 0.09),
					Vector3.new(sx + rng:NextNumber(-1.4, 1.4), deckTopY + 0.115, z + rng:NextNumber(-0.6, 0.6)),
					WOOD, Enum.Material.Wood, false, 0.72) -- R2: grain whispers, not sticks
				gr.CanQuery = false
			end
			if (rowI * 2 + sg) % 7 == 0 then -- knot (W2 trim)
				local knot = cyl(world, "DeckKnot", 0.06, rng:NextNumber(0.4, 0.62),
					Vector3.new(sx + rng:NextNumber(-2, 2), deckTopY + 0.12, z + rng:NextNumber(-0.5, 0.5)),
					Color3.fromRGB(88, 60, 36), Enum.Material.Wood, false)
				knot.CanQuery = false
			end
		end
	end
	for z = z1 + 2, z2 - 1, 4 do
		part(world, "PlankLine", Vector3.new(width - 0.6, 0.12, 0.5),
			Vector3.new(0, deckTopY + 0.05, z), WOOD_DARK, Enum.Material.Wood, false)
	end
	-- support posts with cross braces + foam rings
	for z = z1 + 3, z2, 10.5 do
		local postXs = { -(width / 2 - 0.9), width / 2 - 0.9 }
		if width > 24 then table.insert(postXs, 2, 0) end -- centre row: no sag look
		for _, px in ipairs(postXs) do
			cyl(world, "PierPost", 6.4, 1.35, Vector3.new(px, deckTopY - 3.4, z), WOOD_DARK, Enum.Material.Wood)
			cyl(world, "PostWrap", 0.42, 1.52, Vector3.new(px, deckTopY - 1.15, z),
				Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false) -- rope wrap under deck
			cyl(world, "PostTideBand", 0.8, 1.46, Vector3.new(px, -1.85, z),
				Color3.fromRGB(72, 96, 74), Enum.Material.SmoothPlastic, false) -- algae tide line
			for bi = 1, 2 do -- barnacle clusters at the waterline
				local bang = rng:NextNumber(0, 6.28)
				ball(world, "Barnacle", Vector3.new(0.42, 0.34, 0.42),
					Vector3.new(px + math.cos(bang) * 0.72, -2.05 + bi * 0.22, z + math.sin(bang) * 0.72),
					Color3.fromRGB(226, 222, 208), Enum.Material.SmoothPlastic, false)
			end
			local ring = cyl(world, "FoamRing", 0.16, 3.4, Vector3.new(px, -2.16, z),
				Color3.fromRGB(242, 250, 255), Enum.Material.SmoothPlastic, false)
			ring.Transparency = 0.4
			ring.CanQuery = false
			local ring2 = cyl(world, "FoamRingOuter", 0.12, 5.1, Vector3.new(px, -2.2, z),
				Color3.fromRGB(242, 250, 255), Enum.Material.SmoothPlastic, false)
			ring2.Transparency = 0.62
			ring2.CanQuery = false
		end
		beam(world, "PierBrace", Vector3.new(-(width / 2 - 0.9), deckTopY - 4.6, z),
			Vector3.new(width / 2 - 0.9, deckTopY - 1.2, z), 0.42, WOOD_DARK, Enum.Material.Wood, false)
	end
	-- two-height rails + posts; invisible wall above stops swimming/gate bypass
	for _, side in ipairs({ -1, 1 }) do
		local rx = side * (width / 2 - 0.32)
		part(world, "RailTop", Vector3.new(0.5, 0.5, depth), Vector3.new(rx, deckTopY + 2.15, cz), railColor, Enum.Material.Wood)
		part(world, "RailMid", Vector3.new(0.34, 0.34, depth), Vector3.new(rx, deckTopY + 1.15, cz), railColor, Enum.Material.Wood, false)
		local prevPostZ = nil
		for z = z1 + 2, z2, 10 do
			cyl(world, "RailPost", 2.15, 0.5, Vector3.new(rx, deckTopY + 1.07, z), railColor, Enum.Material.Wood)
			ball(world, "RailCap", Vector3.new(0.62, 0.62, 0.62), Vector3.new(rx, deckTopY + 2.55, z), WOOD_LIGHT, Enum.Material.Wood, false)
			cyl(world, "RailWrap", 0.26, 0.64, Vector3.new(rx, deckTopY + 1.72, z),
				Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
			if prevPostZ then -- sagging rope between posts, under the top rail
				local a = Vector3.new(rx, deckTopY + 1.72, prevPostZ)
				local b = Vector3.new(rx, deckTopY + 1.72, z)
				local prev = a
				for ri = 1, 4 do
					local t = ri / 4
					local p = a:Lerp(b, t) + Vector3.new(0, math.sin(t * math.pi) * -0.42, 0)
					beam(world, "RailRope", prev, p, 0.13, Color3.fromRGB(206, 182, 132), Enum.Material.SmoothPlastic, false)
					if ri == 2 then ball(world, "RailBulb", Vector3.new(0.52, 0.66, 0.52), p + Vector3.new(0, -0.42, 0), Color3.fromRGB(255, 206, 110), Enum.Material.Neon, false) end
					prev = p
				end
			end
			prevPostZ = z
		end
		local wall = part(world, "SideWall", Vector3.new(0.6, 7, depth),
			Vector3.new(side * (width / 2 + 0.25), deckTopY + 3.5, cz),
			Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, true, 1)
		wall.CanQuery = false
	end
	for _, z in ipairs(spotZs) do
		for _, x in ipairs(spotXs) do makeSpot(x, deckTopY, z, area, spotColor) end
	end
end

do -- pier entrance arch: spawn-view focal point (layout unchanged)
	for _, ax in ipairs({ -13.2, 13.2 }) do
		cyl(world, "PierArchPost", 12.5, 1.5, Vector3.new(ax, 6.2, 3), WOOD_DARK, Enum.Material.Wood, true)
		cyl(world, "PierArchWrap", 0.6, 1.75, Vector3.new(ax, 10.8, 3), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		ball(world, "PierArchLantern", Vector3.new(1.35, 1.55, 1.35), Vector3.new(ax * 0.9, 9.4, 3), Color3.fromRGB(255, 196, 90), Enum.Material.Neon, false)
	end
	beam(world, "PierArchBeam", Vector3.new(-14, 12.2, 3), Vector3.new(14, 12.2, 3), 1.15, WOOD_DARK, Enum.Material.Wood, false)
	for i = 0, 10 do
		local ax = -11 + i * 2.2; local sag = 11.5 - math.sin(i / 10 * math.pi) * 1.3
		ball(world, "PierStringBulb", Vector3.new(0.6, 0.76, 0.6), Vector3.new(ax, sag, 3), Color3.fromRGB(255, 214, 120), Enum.Material.Neon, false)
		wedge(world, "PierPennant", Vector3.new(1.0, 1.35, 0.16), Vector3.new(ax + 1.1, sag - 0.6, 3),
			({ Color3.fromRGB(226, 72, 64), Color3.fromRGB(250, 190, 70), Color3.fromRGB(70, 190, 210), Color3.fromRGB(120, 210, 130) })[1 + (i % 4)],
			Enum.Material.SmoothPlastic, false, Vector3.new(180, 90, 0))
	end
end
makeDeck("SunnyPier", 28, 2, 64, 0.6, WOOD, "start",
	Color3.fromRGB(80, 220, 255), { -10, 10 }, { 12, 27, 42, 57 }, WOOD_DARK)
makeDeck("SunsetDock", 34, 68, 118, 0.6, WOOD_SUNSET, "sunset",
	Color3.fromRGB(255, 160, 70), { -13.5, 13.5 }, { 78, 93, 108 }, Color3.fromRGB(120, 70, 40))
makeDeck("DeepPlatform", 46, 122, 172, 0.8, Color3.fromRGB(112, 118, 130), "deep",
	Color3.fromRGB(190, 110, 255), { -18.5, 18.5 }, { 132, 147, 162 }, Color3.fromRGB(80, 86, 100))
-- extra staggered Sunny spots between the main rows (11 total on Sunny)
makeSpot(-10, 0.6, 19.5, "start", Color3.fromRGB(80, 220, 255))
makeSpot(10, 0.6, 34.5, "start", Color3.fromRGB(80, 220, 255))
makeSpot(-10, 0.6, 49.5, "start", Color3.fromRGB(80, 220, 255))
do -- hero first spot (10,12): the spot the tutorial sends you to, dressed
	local hx, hz, hy = 13.15, 7.6, 0.6
	part(world, "HeroCooler", Vector3.new(2.3, 1.5, 1.6), Vector3.new(hx, hy + 0.75, hz),
		Color3.fromRGB(64, 150, 190), Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, -14, 0))
	part(world, "HeroCoolerLid", Vector3.new(2.45, 0.42, 1.75), Vector3.new(hx, hy + 1.68, hz),
		CREAM, Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, -14, 0))
	beam(world, "HeroCoolerHandle", Vector3.new(hx - 0.9, hy + 1.9, hz), Vector3.new(hx, hy + 2.45, hz), 0.14,
		Color3.fromRGB(240, 240, 235), Enum.Material.SmoothPlastic, false)
	beam(world, "HeroCoolerHandle", Vector3.new(hx, hy + 2.45, hz), Vector3.new(hx + 0.9, hy + 1.9, hz), 0.14,
		Color3.fromRGB(240, 240, 235), Enum.Material.SmoothPlastic, false)
	for i = 0, 2 do -- woven fish basket rings
		cyl(world, "HeroBasket", 0.5, 1.9 - i * 0.22, Vector3.new(hx - 0.4, hy + 0.3 + i * 0.48, hz + 2.6),
			i % 2 == 0 and Color3.fromRGB(196, 158, 96) or Color3.fromRGB(172, 134, 76), Enum.Material.Wood, false)
	end
	ball(world, "HeroBasketFish", Vector3.new(0.55, 0.45, 1.7), Vector3.new(hx - 0.4, hy + 1.75, hz + 2.6),
		SPECIES_COLOR.Koi, Enum.Material.SmoothPlastic, false)
	wedge(world, "HeroBasketFishTail", Vector3.new(0.6, 0.65, 0.7), Vector3.new(hx - 0.4, hy + 1.8, hz + 3.65),
		SPECIES_COLOR.Koi, Enum.Material.SmoothPlastic, false, Vector3.new(0, 180, 0))
	beam(world, "HeroRodRest", Vector3.new(hx + 0.7, hy, hz + 2.2), Vector3.new(hx + 0.7, hy + 2.1, hz + 2.2), 0.2,
		WOOD_DARK, Enum.Material.Wood, false)
	beam(world, "HeroRodRestFork", Vector3.new(hx + 0.7, hy + 2.1, hz + 2.2), Vector3.new(hx + 0.35, hy + 2.75, hz + 2.2), 0.14,
		WOOD_DARK, Enum.Material.Wood, false)
	beam(world, "HeroRodRestFork", Vector3.new(hx + 0.7, hy + 2.1, hz + 2.2), Vector3.new(hx + 1.05, hy + 2.75, hz + 2.2), 0.14,
		WOOD_DARK, Enum.Material.Wood, false)
	local heroSign = part(world, "HeroSpotSign", Vector3.new(3.6, 1.9, 0.3), Vector3.new(12.9, hy + 2.6, 5.4),
		Color3.fromRGB(70, 110, 120), Enum.Material.WoodPlanks, false, 0, Vector3.new(0, -24, 0))
	sign(heroSign, "SPOT No.1\nGold band = deep water", Color3.fromRGB(190, 240, 255), 0.3, 150, 1.9)
	cyl(world, "HeroSpotSignPost", 2.2, 0.4, Vector3.new(12.9, hy + 1.0, 5.4), WOOD_DARK, Enum.Material.Wood, false)
end
do -- foam lace scallops lapping both sides of Sunny Pier (hero water edge)
	for side = -1, 1, 2 do
		for i = 0, 17 do
			local fz = 4 + i * 3.4 + ((i % 2) * 0.8)
			local lace = ball(world, "FoamLace", Vector3.new(2.6 + (i % 3) * 0.7, 0.32, 1.7),
				Vector3.new(side * (15.2 + (i % 2) * 0.9), -2.14, fz),
				Color3.fromRGB(244, 252, 255), Enum.Material.SmoothPlastic, false, 0.38)
			lace.CanQuery = false; lace.CastShadow = false
		end
	end
end
-- deep platform: metal plate seams, end rail/wall, end spots facing open sea
for z = 126, 170, 8 do
	part(world, "PlateSeam", Vector3.new(45, 0.12, 0.45), Vector3.new(0, 0.86, z),
		Color3.fromRGB(74, 80, 94), Enum.Material.Metal, false)
end
part(world, "EndRail", Vector3.new(46, 0.5, 0.5), Vector3.new(0, 2.95, 171.7), Color3.fromRGB(80, 86, 100), Enum.Material.Metal)
part(world, "EndRailMid", Vector3.new(46, 0.34, 0.34), Vector3.new(0, 1.95, 171.7), Color3.fromRGB(80, 86, 100), Enum.Material.Metal, false)
local endWall = part(world, "EndWall", Vector3.new(46, 7, 0.6), Vector3.new(0, 4.3, 172.2),
	Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, true, 1)
endWall.CanQuery = false
for _, x in ipairs({ -14, 0, 14 }) do makeSpot(x, 0.8, 168, "deep", Color3.fromRGB(190, 110, 255)) end
-- total spots: 11 + 6 + 6 + 3 = 26

-- pier dressing: benches, crates, barrels, rope coils, life rings, bunting, lamps
local function bench(x, z, rotY)
	local g = CFrame.new(x, 0.6, z) * CFrame.Angles(0, math.rad(rotY), 0)
	local function bp(name, size, off, color)
		local cf = g * CFrame.new(off)
		local p = part(world, name, size, cf.Position, color, Enum.Material.WoodPlanks, false)
		p.CFrame = cf
		return p
	end
	for si = -1, 1 do
		bp("BenchSlat", Vector3.new(4.6, 0.3, 0.42), Vector3.new(0, 1.05, si * 0.52), WOOD_LIGHT)
		bp("BenchBackSlat", Vector3.new(4.6, 0.34, 0.24), Vector3.new(0, 1.95 + si * 0.44, 0.72), WOOD_LIGHT)
	end
	bp("BenchBackPost", Vector3.new(0.32, 1.5, 0.3), Vector3.new(-2.0, 1.75, 0.72), WOOD_DARK)
	bp("BenchBackPost", Vector3.new(0.32, 1.5, 0.3), Vector3.new(2.0, 1.75, 0.72), WOOD_DARK)
	bp("BenchLeg", Vector3.new(0.4, 1.05, 1.3), Vector3.new(-1.9, 0.52, 0), WOOD_DARK)
	bp("BenchLeg", Vector3.new(0.4, 1.05, 1.3), Vector3.new(1.9, 0.52, 0), WOOD_DARK)
end
bench(-11.8, 20, 90); bench(11.8, 35, -90); bench(-11.8, 50, 90)
bench(-15.2, 86, 90); bench(15.2, 101, -90)
crate(11.6, 1.55, 8.5, 2.5, 12); crate(-11.8, 1.55, 61, 2.5, -20)
barrel(11.8, 2.1, 60.5); barrel(-15.2, 2.1, 71.5, Color3.fromRGB(190, 110, 60)); barrel(15.2, 2.1, 114.5)
for _, rp in ipairs({ { -11.6, 0.75, 31 }, { 15.0, 0.75, 82 }, { -20.4, 0.95, 138 } }) do
	local coil = cyl(world, "RopeCoil", 0.42, 2.1, Vector3.new(rp[1], rp[2], rp[3]),
		Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
	cyl(world, "RopeCoilTop", 0.36, 1.45, Vector3.new(rp[1], rp[2] + 0.36, rp[3]),
		Color3.fromRGB(206, 182, 132), Enum.Material.SmoothPlastic, false)
end
boardSign(11.8, 4.6, 6, "SUNNY PIER", Color3.fromRGB(170, 235, 255), -14, 9)
-- sign() boards sit on posts at deck height: nudge handled by boardSign y base 0
lamp(-12.6, 0.6, 20); lamp(12.6, 0.6, 35, nil, false); lamp(-12.6, 0.6, 50)
lamp(-15.6, 0.6, 85); lamp(15.6, 0.6, 100, nil, false)
lamp(-21.6, 0.8, 140); lamp(21.6, 0.8, 155, nil, false)
bunting(-12.6, 6.1, 20, 12.6, 6.1, 35)
bunting(12.6, 6.1, 35, -12.6, 6.1, 50)
bunting(-15.6, 6.1, 85, 15.6, 6.1, 100)

-- sunset dock dressing: tiki torches, hut, net rack
local function tikiTorch(x, z, lit)
	cyl(world, "TorchPole", 5.4, 0.42, Vector3.new(x, 3.3, z), WOOD_DARK, Enum.Material.Wood)
	cyl(world, "TorchBasket", 1.15, 1.15, Vector3.new(x, 6.3, z), Color3.fromRGB(120, 86, 50), Enum.Material.Wood, false)
	local flame = ball(world, "TorchFlame", Vector3.new(0.95, 1.5, 0.95), Vector3.new(x, 7.35, z),
		Color3.fromRGB(255, 160, 60), Enum.Material.Neon, false, 0.15)
	if lit ~= false and lampCount < 14 then
		lampCount = lampCount + 1
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 170, 90)
		light.Brightness = 1.2
		light.Range = 15 -- W4 range trim
		light.Parent = flame
	end
	table.insert(anim.flags, { p = flame, base = flame.CFrame, ph = x, flame = true })
end
tikiTorch(-15.6, 74); tikiTorch(15.6, 88, false); tikiTorch(-15.6, 104); tikiTorch(15.6, 114, false)
do -- sunset hut
	local hx, hz = -12.5, 114.6
	part(world, "HutWalls", Vector3.new(7.5, 5.6, 6.5), Vector3.new(hx, 3.4, hz), Color3.fromRGB(222, 188, 140), Enum.Material.WoodPlanks)
	part(world, "HutDoor", Vector3.new(2.2, 4.2, 0.35), Vector3.new(hx + 3.85, 2.7, hz), WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, 90, 0))
	part(world, "HutWindow", Vector3.new(0.35, 2, 2.4), Vector3.new(hx + 3.85, 4.2, hz - 2), Color3.fromRGB(255, 224, 150), Enum.Material.Neon, false, 0.15)
	wedge(world, "HutRoof", Vector3.new(9.4, 3.4, 5.2), Vector3.new(hx, 7.9, hz - 2.2), Color3.fromRGB(176, 132, 74), Enum.Material.Grass, true, Vector3.new(0, 0, 0))
	wedge(world, "HutRoof", Vector3.new(9.4, 3.4, 5.2), Vector3.new(hx, 7.9, hz + 2.2), Color3.fromRGB(186, 142, 82), Enum.Material.Grass, true, Vector3.new(0, 180, 0))
end
do -- drying net rack
	for _, dx in ipairs({ -3.4, 3.4 }) do
		part(world, "NetPost", Vector3.new(0.4, 5.4, 0.4), Vector3.new(15.0 + dx * 0.2, 3.3, 72.5 + dx), WOOD_DARK, Enum.Material.Wood)
	end
	beam(world, "NetBar", Vector3.new(14.3, 5.9, 69.1), Vector3.new(15.7, 5.9, 75.9), 0.3, WOOD_DARK, Enum.Material.Wood, false)
	local net = part(world, "DryingNet", Vector3.new(0.14, 3.6, 6.4), Vector3.new(15.0, 4.0, 72.5),
		Color3.fromRGB(210, 200, 170), Enum.Material.SmoothPlastic, false, 0.55)
	net.CanQuery = false
	for i = 1, 3 do
		ball(world, "NetFloat", Vector3.new(0.55, 0.55, 0.55), Vector3.new(15.0, 5.75, 70.1 + i * 1.7),
			Color3.fromRGB(250, 190, 70), Enum.Material.SmoothPlastic, false)
	end
end
boardSign(14.8, 4.6, 72, "SUNSET DOCK\nRarer fish here", Color3.fromRGB(255, 205, 150), -14, 10)

-- deep platform dressing: containers, crane, antenna
local function container(x, z, color, rotY)
	local g = CFrame.new(x, 0.8, z) * CFrame.Angles(0, math.rad(rotY), 0)
	local bodyCf = g * CFrame.new(0, 2.6, 0)
	local body = part(world, "Container", Vector3.new(11, 5.2, 5), bodyCf.Position, color, Enum.Material.Metal, true)
	body.CFrame = bodyCf
	for i = -4, 4 do
		local cf = g * CFrame.new(i * 1.2, 2.6, 2.56)
		local rib = part(world, "ContainerRib", Vector3.new(0.5, 5.2, 0.22), cf.Position, color, Enum.Material.Metal, false)
		rib.CFrame = cf
	end
	local doorCf = g * CFrame.new(5.56, 2.6, 0)
	local door = part(world, "ContainerDoor", Vector3.new(0.25, 4.6, 4.4), doorCf.Position,
		Color3.fromRGB(60, 64, 74), Enum.Material.Metal, false)
	door.CFrame = doorCf
end
container(-16.5, 125.2, Color3.fromRGB(70, 140, 190), 0)
container(16.5, 125.2, Color3.fromRGB(220, 120, 60), 0)
container(-20.0, 139.5, Color3.fromRGB(80, 170, 120), 90)
do -- harbour crane with hook + crate load
	local cx, cz = 20.5, 143
	cyl(world, "CraneBase", 2.2, 4.6, Vector3.new(cx, 1.9, cz), Color3.fromRGB(90, 96, 110), Enum.Material.Metal)
	part(world, "CraneMast", Vector3.new(1.4, 17, 1.4), Vector3.new(cx, 10.5, cz), Color3.fromRGB(240, 180, 60), Enum.Material.Metal)
	beam(world, "CraneArm", Vector3.new(cx, 18.6, cz), Vector3.new(cx - 13, 21.5, cz), 1.0, Color3.fromRGB(240, 180, 60), Enum.Material.Metal, false)
	beam(world, "CraneBrace", Vector3.new(cx, 14, cz), Vector3.new(cx - 9, 20.4, cz), 0.4, Color3.fromRGB(200, 150, 50), Enum.Material.Metal, false)
	beam(world, "CraneCable", Vector3.new(cx - 12.4, 21.3, cz), Vector3.new(cx - 12.4, 12.5, cz), 0.14, Color3.fromRGB(50, 52, 60), Enum.Material.Metal, false)
	crate(cx - 12.4, 10.6, cz, 3.6, 8)
	part(world, "CraneCab", Vector3.new(3, 3, 3), Vector3.new(cx - 1.8, 16.4, cz), Color3.fromRGB(70, 130, 170), Enum.Material.Metal, false)
	part(world, "CraneCabGlass", Vector3.new(2.6, 1.5, 0.3), Vector3.new(cx - 3.35, 16.9, cz), Color3.fromRGB(190, 230, 250), Enum.Material.Neon, false, 0.2, Vector3.new(0, 90, 0))
end
boardSign(19, 4.8, 152, "DEEP SEA PLATFORM\nBest fish in the game", Color3.fromRGB(225, 190, 255), -14, 8)

-- gates: arch frame + translucent barrier (client opens collision per player)
local function makeGate(z, width, area, text)
	for _, side in ipairs({ -1, 1 }) do
		local filler = part(world, "GateFiller", Vector3.new(30, 10, 1), Vector3.new(side * (width / 2 + 15), 3.5, z),
			Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, true, 1)
		filler.CanQuery = false
		cyl(world, "GatePost", 10.5, 1.25, Vector3.new(side * (width / 2 - 0.6), 5.2, z), WOOD_DARK, Enum.Material.Wood)
		cyl(world, "GatePostWrap", 0.5, 1.45, Vector3.new(side * (width / 2 - 0.6), 8.6, z),
			Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		ball(world, "GatePostCap", Vector3.new(1.5, 1.5, 1.5), Vector3.new(side * (width / 2 - 0.6), 10.9, z),
			Color3.fromRGB(255, 200, 90), Enum.Material.Neon, false)
	end
	part(world, "GateBeam", Vector3.new(width + 1.6, 1.2, 1.2), Vector3.new(0, 10.1, z), WOOD_DARK, Enum.Material.Wood, false)
	local gate = part(gatesFolder, "Gate_" .. area, Vector3.new(width, 8.6, 1),
		Vector3.new(0, 4.9, z), Color3.fromRGB(255, 110, 70), Enum.Material.Neon, true, 0.38)
	sign(gate, text, Color3.fromRGB(255, 226, 180), 7.6, 340)
	-- W3 spawn-eye: vertical slats + mid rail so the translucent gate reads
	-- as a gate from spawn, not a flat red wall (painter render critique)
	for i = -3, 3 do
		part(world, "GateSlat", Vector3.new(0.55, 8.6, 0.3), Vector3.new(i * width / 7, 4.9, z - 0.65),
			WOOD_DARK, Enum.Material.Wood, false)
	end
	part(world, "GateMidRail", Vector3.new(width, 0.55, 0.3), Vector3.new(0, 4.9, z - 0.65),
		WOOD_DARK, Enum.Material.Wood, false)
	local gp = Instance.new("ProximityPrompt")
	gp.Name = "UnlockPrompt"; gp.ActionText = "Unlock"; gp.ObjectText = text
	gp.KeyboardKeyCode = Enum.KeyCode.E; gp.HoldDuration = 0.6; gp.MaxActivationDistance = 14
	gp.RequiresLineOfSight = false; gp.Parent = gate
	table.insert(gatePrompts, { prompt = gp, area = area })
	-- hanging lanterns on the arch
	for _, dx in ipairs({ -width / 4, width / 4 }) do
		beam(world, "GateLanternCord", Vector3.new(dx, 9.5, z), Vector3.new(dx, 8.3, z), 0.09,
			Color3.fromRGB(60, 50, 40), Enum.Material.SmoothPlastic, false)
		ball(world, "GateLantern", Vector3.new(0.95, 1.15, 0.95), Vector3.new(dx, 7.7, z),
			Color3.fromRGB(255, 190, 100), Enum.Material.Neon, false, 0.1)
	end
	-- W4 zone-arrival dressing (eye-render critique: bare board/grey field
	-- past the gate): warm centre runner + edge stripes + planters, all
	-- non-collidable / edge-placed so the walk corridor stays clear.
	-- render iter2/3: a centre runner conflicted with the existing red
	-- DeckRunner (painter + in-world); zone threshold stripes instead.
	local threshCol = (area == "deep") and Color3.fromRGB(128, 96, 190)
		or Color3.fromRGB(38, 128, 140)
	local runnerY = (area == "deep") and 1.02 or 0.8
	for i = 0, 2 do
		part(world, "ArrivalThreshold", Vector3.new(width - 5 - i * 3, 0.14, 0.9),
			Vector3.new(0, runnerY, z + 2.2 + i * 1.7), threshCol,
			Enum.Material.Fabric, false)
	end
	for _, side in ipairs({ -1, 1 }) do
		local px = side * (width / 2 - 2.4)
		cyl(world, "ArrivalPlanter", 1.5, 2.5, Vector3.new(px, runnerY + 0.63, z + 5.5),
			Color3.fromRGB(150, 84, 54), Enum.Material.Brick, false)
		ball(world, "ArrivalShrub", Vector3.new(2.6, 1.9, 2.6),
			Vector3.new(px, runnerY + 2.18, z + 5.5), Color3.fromRGB(58, 138, 84),
			Enum.Material.Grass, false)
		ball(world, "ArrivalBloom", Vector3.new(0.55, 0.55, 0.55),
			Vector3.new(px - side * 0.8, runnerY + 2.98, z + 4.8),
			(area == "deep") and Color3.fromRGB(190, 150, 255)
			or Color3.fromRGB(255, 150, 90), Enum.Material.Neon, false)
		cyl(world, "ArrivalPlanter", 1.5, 2.5, Vector3.new(px, runnerY + 0.63, z + 13.5),
			Color3.fromRGB(150, 84, 54), Enum.Material.Brick, false)
		ball(world, "ArrivalShrub", Vector3.new(2.6, 1.9, 2.6),
			Vector3.new(px, runnerY + 2.18, z + 13.5), Color3.fromRGB(66, 150, 90),
			Enum.Material.Grass, false)
	end
end
part(world, "GateBridge", Vector3.new(34, 1, 6), Vector3.new(0, 0.1, 66), WOOD, Enum.Material.WoodPlanks)
part(world, "GateBridge", Vector3.new(46, 1, 6), Vector3.new(0, 0.2, 120), WOOD_SUNSET, Enum.Material.WoodPlanks)
makeGate(66, 31, "sunset", "SUNSET DOCK\nHold E: unlock 1,200 coins")
makeGate(120, 40, "deep", "DEEP SEA PLATFORM\nHold E: unlock 9,000 coins")


-- WAVE 5 final detail (eye critique: flat boardwalk foreground from
-- spawn, flat teal bait-shop back wall, flat grey deep platform):
-- buoy/shell edge markers + crabs on the boardwalk, interior siding
-- strips + hanging fish silhouettes in the bait shop, hazard chevrons
-- + spot-guide discs + life-ring posts on the deep platform.
-- All non-collidable decor, off the walk corridor / spot pads.
do
	for i = 0, 5 do
		for _, sx in ipairs({ -6.4, 6.4 }) do
			ball(world, "BoardwalkBuoy", Vector3.new(1.05, 1.05, 1.05),
				Vector3.new(sx, 0.95, -30 + i * 6),
				({ Color3.fromRGB(232, 92, 70), Color3.fromRGB(250, 240, 225),
					Color3.fromRGB(70, 170, 190) })[i % 3 + 1],
				Enum.Material.SmoothPlastic, false)
		end
	end
	for _, cx in ipairs({ -7.8, 7.8 }) do
		ball(world, "BoardwalkCrab", Vector3.new(1.7, 0.65, 1.25),
			Vector3.new(cx, 0.62, -17), Color3.fromRGB(226, 110, 62),
			Enum.Material.SmoothPlastic, false)
		for _, ex in ipairs({ -0.35, 0.35 }) do
			ball(world, "CrabEye", Vector3.new(0.3, 0.55, 0.3),
				Vector3.new(cx + ex, 1.15, -16.55), Color3.fromRGB(40, 36, 34),
				Enum.Material.SmoothPlastic, false)
		end
	end
	for i = 0, 7 do -- bait-shop interior back-wall siding strips (sx=24, sz=-27)
		part(world, "ShopSidingStrip", Vector3.new(0.5, 8.6, 0.18),
			Vector3.new(17.2 + i * 1.95, 4.6, -33.52),
			Color3.fromRGB(76, 148, 142), Enum.Material.WoodPlanks, false)
	end
	for i = 0, 4 do -- hanging fish silhouettes under the back beam
		local fx = 19 + i * 2.6
		beam(world, "FishString", Vector3.new(fx, 8.4, -33.1),
			Vector3.new(fx, 7.35, -33.1), 0.07, Color3.fromRGB(60, 50, 40),
			Enum.Material.SmoothPlastic, false)
		ball(world, "HangingFish", Vector3.new(1.9, 0.85, 0.4),
			Vector3.new(fx, 6.85, -33.1),
			({ Color3.fromRGB(120, 190, 220), Color3.fromRGB(250, 170, 90),
				Color3.fromRGB(190, 150, 255) })[i % 3 + 1],
			Enum.Material.SmoothPlastic, false)
		wedge(world, "HangingFishTail", Vector3.new(0.75, 0.95, 0.3),
			Vector3.new(fx - 1.25, 6.85, -33.1), Color3.fromRGB(90, 150, 180),
			Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 90))
	end
	for i = 0, 4 do -- deep platform hazard chevrons flanking the runner
		for _, sx in ipairs({ -8.5, 8.5 }) do
			part(world, "DeepChevron", Vector3.new(3.4, 0.14, 1.0),
				Vector3.new(sx, 0.92, 128 + i * 6),
				i % 2 == 0 and Color3.fromRGB(250, 196, 70) or Color3.fromRGB(70, 76, 92),
				Enum.Material.Metal, false, 0, Vector3.new(0, sx < 0 and 32 or -32, 0))
		end
		for _, sx in ipairs({ -4.2, 4.2 }) do
			local gd = cyl(world, "DeepGuideDisc", 0.16, 1.5,
				Vector3.new(sx, 0.94, 130 + i * 6), Color3.fromRGB(190, 150, 255),
				Enum.Material.Neon, false)
			gd.Transparency = 0.25
		end
	end
	for _, sx in ipairs({ -18.5, 18.5 }) do
		cyl(world, "LifeRingPost", 4.6, 0.5, Vector3.new(sx, 3.0, 134),
			WOOD_DARK, Enum.Material.Wood, false)
		cyl(world, "DeepLifeRing", 0.5, 2.5, Vector3.new(sx, 5.2, 134),
			CREAM, Enum.Material.SmoothPlastic, false, Vector3.new(90, 0, 0))
		for i = 0, 3 do
			part(world, "DeepLifeRingStripe", Vector3.new(0.8, 0.8, 0.62),
				Vector3.new(sx + math.cos(i * math.pi / 2) * 1.08, 5.2 + math.sin(i * math.pi / 2) * 1.08, 134),
				Color3.fromRGB(232, 82, 70), Enum.Material.SmoothPlastic, false)
		end
	end
end

do -- R5 bait-shop boat corner (west wall, off the aisle): life ring + SS Sunny poster
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		ball(world, "ShopLifeRing", Vector3.new(0.5, 0.5, 0.5), Vector3.new(17.6, 6.4 + math.sin(a) * 1.05, -24 + math.cos(a) * 1.05), i % 2 == 0 and CREAM or Color3.fromRGB(232, 82, 70), Enum.Material.SmoothPlastic, false)
	end
	local poster = part(world, "BoatPoster", Vector3.new(0.22, 3.4, 4.6), Vector3.new(17.55, 5.6, -29.5), Color3.fromRGB(38, 128, 150), Enum.Material.WoodPlanks, false)
	sign(poster, "SS SUNNY\nMoored at Sunny Pier\nFish from the pier!", Color3.fromRGB(255, 236, 180), 0.1, 200, 2.6)
	part(world, "BoatPosterHull", Vector3.new(0.3, 0.9, 3.4), Vector3.new(17.7, 4.6, -29.5), Color3.fromRGB(240, 120, 80), Enum.Material.Wood, false)
	wedge(world, "BoatPosterBow", Vector3.new(0.3, 0.9, 1.3), Vector3.new(17.7, 4.6, -27.4), Color3.fromRGB(240, 120, 80), Enum.Material.Wood, false, Vector3.new(0, 180, 0))
end
-- bonus-zone marker (moved by server; x2 fish value in that zone)
local bonusRing = cyl(world, "BonusRing", 0.4, 24, ZONE_CENTERS.start + Vector3.new(0, -0.7, 0),
	Color3.fromRGB(255, 215, 70), Enum.Material.Neon, false)
bonusRing.Transparency = 0.45
bonusRing.CanQuery = false
local bonusBeam = cyl(world, "BonusBeam", 46, 2.4, ZONE_CENTERS.start + Vector3.new(0, 22, 0),
	Color3.fromRGB(255, 225, 120), Enum.Material.Neon, false)
bonusBeam.Transparency = 0.86
bonusBeam.CanQuery = false
local bonusLabel = sign(bonusRing, "BONUS ZONE x2\nSunny Pier", Color3.fromRGB(255, 240, 170), 9, 300)

---------------------------------------------------------------- boats (bobbing)
local function makeBoat(x, z, yawDeg, hullColor, sailColor, withCabin)
	local model = Instance.new("Model")
	model.Name = "Boat"
	model.Parent = world
	local base = CFrame.new(x, -1.7, z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local parts = {}
	local function bp(name, size, off, color, material, shape, rot)
		local cf = base * CFrame.new(off) * (rot or CFrame.new())
		local p = part(model, name, size, cf.Position, color, material or Enum.Material.Wood, false, 0, nil, shape)
		p.CFrame = cf
		table.insert(parts, { p = p, off = CFrame.new(off) * (rot or CFrame.new()) })
		return p
	end
	local function bw(name, size, off, color, rot)
		local cf = base * CFrame.new(off) * (rot or CFrame.new())
		local p = wedge(model, name, size, cf.Position, color, Enum.Material.Wood, false)
		p.CFrame = cf
		table.insert(parts, { p = p, off = CFrame.new(off) * (rot or CFrame.new()) })
		return p
	end
	-- hull: stern box + tapered bow wedge + rim + deck + stripe
	bp("BoatHull", Vector3.new(5.2, 2.6, 9), Vector3.new(0, 0, 1.6), hullColor, Enum.Material.Wood)
	bw("BoatBow", Vector3.new(5.2, 2.6, 4.6), Vector3.new(0, 0, -5.2), hullColor, CFrame.Angles(0, math.rad(180), 0))
	bp("BoatStripe", Vector3.new(5.45, 0.7, 9.2), Vector3.new(0, 0.75, 1.6), CREAM, Enum.Material.SmoothPlastic)
	bp("BoatDeck", Vector3.new(4.5, 0.4, 10.5), Vector3.new(0, 1.45, 0.4), WOOD_LIGHT, Enum.Material.WoodPlanks)
	bp("BoatRimL", Vector3.new(0.45, 0.7, 11), Vector3.new(-2.45, 1.75, 0.4), WOOD_DARK, Enum.Material.Wood)
	bp("BoatRimR", Vector3.new(0.45, 0.7, 11), Vector3.new(2.45, 1.75, 0.4), WOOD_DARK, Enum.Material.Wood)
	bp("BoatBench", Vector3.new(4.2, 0.35, 1.1), Vector3.new(0, 1.95, 3.6), WOOD_LIGHT, Enum.Material.WoodPlanks)
	bp("BoatBench", Vector3.new(4.2, 0.35, 1.1), Vector3.new(0, 1.95, -2.4), WOOD_LIGHT, Enum.Material.WoodPlanks)
	if withCabin then
		bp("BoatCabin", Vector3.new(3.8, 2.6, 4.2), Vector3.new(0, 3.0, 3.4), CREAM, Enum.Material.WoodPlanks)
		bp("BoatCabinRoof", Vector3.new(4.4, 0.45, 4.9), Vector3.new(0, 4.5, 3.4), hullColor, Enum.Material.Wood)
		-- solid glossy glass (was a flat Neon slab): framed front
		-- pane with mullions + side panes, decorative boat only
		local cabGlass = bp("BoatCabinGlass", Vector3.new(3.2, 1.3, 0.25), Vector3.new(0, 3.5, 1.22), Color3.fromRGB(140, 205, 238), Enum.Material.Glass)
		cabGlass.Transparency = 0.16; cabGlass.Reflectance = 0.55
		bp("BoatGlassMullion", Vector3.new(0.16, 1.3, 0.3), Vector3.new(0, 3.5, 1.2), WOOD_DARK, Enum.Material.Wood)
		bp("BoatGlassSill", Vector3.new(3.5, 0.2, 0.34), Vector3.new(0, 2.8, 1.2), WOOD_DARK, Enum.Material.Wood)
		for _, sx in ipairs({ -1, 1 }) do
			local sideGlass = bp("BoatCabinSideGlass", Vector3.new(0.22, 1.1, 2.2), Vector3.new(sx * 1.92, 3.5, 3.4), Color3.fromRGB(140, 205, 238), Enum.Material.Glass)
			sideGlass.Transparency = 0.16; sideGlass.Reflectance = 0.55
			bp("BoatGlassMullion", Vector3.new(0.26, 1.1, 0.16), Vector3.new(sx * 1.92, 3.5, 3.4), WOOD_DARK, Enum.Material.Wood)
		end
	end
	-- mast, boom, triangular sails, rigging, flag, lantern
	bp("BoatMast", Vector3.new(0.42, 12.5, 0.42), Vector3.new(0, 7.4, -0.6), WOOD_DARK, Enum.Material.Wood)
	bp("BoatBoom", Vector3.new(0.34, 0.34, 6.4), Vector3.new(0, 3.1, 2.4), WOOD_DARK, Enum.Material.Wood)
	local sail = bw("BoatSail", Vector3.new(0.22, 8.6, 5.6), Vector3.new(0, 7.6, 2.2), sailColor, CFrame.Angles(0, math.rad(180), 0))
	sail.Material = Enum.Material.SmoothPlastic
	sail.Transparency = 0.06
	local jib = bw("BoatJib", Vector3.new(0.2, 7.2, 4.4), Vector3.new(0, 6.8, -3.1), sailColor, CFrame.Angles(0, 0, 0))
	jib.Material = Enum.Material.SmoothPlastic
	jib.Transparency = 0.06
	bp("BoatFlag", Vector3.new(0.14, 1.0, 1.9), Vector3.new(0, 13.9, 0.45), hullColor, Enum.Material.SmoothPlastic)
	bp("BoatLantern", Vector3.new(0.7, 0.85, 0.7), Vector3.new(0, 3.4, 5.9), Color3.fromRGB(255, 210, 120), Enum.Material.Neon)
	bp("BoatCrate", Vector3.new(1.9, 1.4, 1.9), Vector3.new(-1.1, 2.35, 5.2), WOOD_LIGHT, Enum.Material.WoodPlanks)
	table.insert(anim.boats, { base = base, parts = parts, ph = rng:NextNumber(0, 6) })
	return model
end
makeBoat(-33, 44, 24, Color3.fromRGB(196, 72, 60), CREAM, false)
makeBoat(37, 94, -28, Color3.fromRGB(62, 112, 192), Color3.fromRGB(255, 236, 205), true)
makeBoat(-43, 148, 14, Color3.fromRGB(70, 162, 112), CREAM, false)
makeBoat(35, 184, -12, Color3.fromRGB(240, 170, 60), Color3.fromRGB(255, 240, 220), true)
makeBoat(-31, 194, 40, Color3.fromRGB(150, 90, 180), CREAM, false)

---------------------------------------------------------------- moored skiff decoration (round 5 build, Jan 1 no-drive)
-- Detailed motor skiff moored east of Sunny Pier as decoration only:
-- anchored parts, gentle bob in step(), no prompts, never boardable.
do
	local model = Instance.new("Model")
	model.Name = "SunnySkiff"
	model.Parent = world
	pcall(function() model:SetAttribute("DriveableBoat", false); model:SetAttribute("DecorativeBoat", true) end)
	VEH.model = model
	local base = CFrame.new(VEH.pos) * CFrame.Angles(0, VEH.yaw, 0)
	local HULL = Color3.fromRGB(38, 128, 150)
	local HULL2 = Color3.fromRGB(28, 96, 122)
	local TRIM = Color3.fromRGB(240, 196, 90)
	local function bp(name, size, off, color, mat, collide, shape, rot, kind, center, transp)
		local localCF = CFrame.new(off) * (rot or CFrame.new())
		local cf = base * localCF
		local p
		if shape == "ball" then
			p = ball(model, name, size, cf.Position, color, mat, collide, transp)
		elseif shape == "wedge" then
			p = wedge(model, name, size, cf.Position, color, mat, collide, nil, transp)
		else
			p = part(model, name, size, cf.Position, color, mat, collide, transp, nil, shape)
		end
		p.CFrame = cf
		table.insert(VEH.parts, { p = p, localCF = localCF, kind = kind, center = center })
		return p
	end
	-- hull: tapered bow wedge, flared sides, stern, waterline stripe, keel
	bp("SkiffHull", Vector3.new(5.6, 2.4, 9.2), Vector3.new(0, 0.9, -1.4), HULL, Enum.Material.Wood, true)
	bp("SkiffBow", Vector3.new(5.6, 2.4, 4.4), Vector3.new(0, 0.9, 5.4), HULL, Enum.Material.Wood, true, "wedge", CFrame.Angles(0, math.rad(180), 0))
	bp("SkiffBowTip", Vector3.new(1.4, 1.7, 2.2), Vector3.new(0, 1.5, 7.2), HULL2, Enum.Material.Wood, true, "wedge", CFrame.Angles(0, math.rad(180), 0))
	for _, sx in ipairs({ -1, 1 }) do
		bp("SkiffSide", Vector3.new(0.55, 2.9, 11.6), Vector3.new(sx * 2.85, 1.35, 0.4), HULL2, Enum.Material.WoodPlanks, true, nil, CFrame.Angles(0, 0, math.rad(sx * -7)))
		bp("SkiffStripe", Vector3.new(0.62, 0.55, 11.7), Vector3.new(sx * 2.98, 2.15, 0.4), TRIM, Enum.Material.SmoothPlastic, false, nil, CFrame.Angles(0, 0, math.rad(sx * -7)))
		bp("SkiffGunwale", Vector3.new(0.85, 0.42, 12.1), Vector3.new(sx * 3.05, 2.92, 0.4), WOOD_DARK, Enum.Material.Wood, true)
		for i = 0, 4 do -- hull plank seams
			bp("SkiffPlankLine", Vector3.new(0.14, 0.16, 11.4), Vector3.new(sx * 3.12, 0.55 + i * 0.52, 0.4), HULL2, Enum.Material.Wood, false)
		end
		for i = 0, 2 do -- rope fenders hanging on the pier side + far side
			bp("SkiffFender", Vector3.new(0.85, 1.9, 0.85), Vector3.new(sx * 3.45, 1.7, -3.4 + i * 3.6), Color3.fromRGB(226, 220, 205), Enum.Material.Fabric, false, "ball")
			bp("SkiffFenderRope", Vector3.new(0.12, 1.1, 0.12), Vector3.new(sx * 3.3, 2.85, -3.4 + i * 3.6), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		end
	end
	bp("SkiffStern", Vector3.new(5.9, 2.9, 0.6), Vector3.new(0, 1.45, -5.9), HULL2, Enum.Material.WoodPlanks, true)
	bp("SkiffTransomTrim", Vector3.new(6.1, 0.45, 0.75), Vector3.new(0, 2.95, -5.9), WOOD_DARK, Enum.Material.Wood, false)
	bp("SkiffKeel", Vector3.new(0.7, 0.9, 10.5), Vector3.new(0, -0.55, 0.2), HULL2, Enum.Material.Wood, false)
	-- plank floor strips + bow deck triangle + cleats
	for i = -2, 2 do
		bp("SkiffFloor", Vector3.new(1.02, 0.22, 10.8), Vector3.new(i * 1.08, 1.32, 0.1), i % 2 == 0 and WOOD_LIGHT or WOOD, Enum.Material.WoodPlanks, true)
	end
	bp("SkiffBowDeck", Vector3.new(4.6, 0.35, 3.4), Vector3.new(0, 2.62, 5.2), WOOD_LIGHT, Enum.Material.WoodPlanks, true, "wedge", CFrame.Angles(0, math.rad(180), 0))
	for _, cx in ipairs({ -2.4, 2.4 }) do
		bp("SkiffCleat", Vector3.new(0.9, 0.28, 0.34), Vector3.new(cx, 3.28, 4.6), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false)
		bp("SkiffCleat", Vector3.new(0.9, 0.28, 0.34), Vector3.new(cx, 3.28, -5.2), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false)
	end
	-- bench seats with slats + legs, stern bench, cooler + tackle + crates
	for _, bz in ipairs({ 3.4, -3.9 }) do
		for i = 0, 2 do
			bp("SkiffBenchSlat", Vector3.new(5.0, 0.3, 0.52), Vector3.new(0, 2.25, bz - 0.62 + i * 0.62), WOOD_LIGHT, Enum.Material.WoodPlanks, true)
		end
		for _, lx in ipairs({ -2.2, 2.2 }) do
			bp("SkiffBenchLeg", Vector3.new(0.42, 0.95, 1.7), Vector3.new(lx, 1.75, bz), WOOD_DARK, Enum.Material.Wood, false)
		end
	end
	bp("SkiffCooler", Vector3.new(2.2, 1.5, 1.6), Vector3.new(-1.7, 2.2, -5.0), Color3.fromRGB(64, 150, 190), Enum.Material.SmoothPlastic, true)
	bp("SkiffCoolerLid", Vector3.new(2.35, 0.4, 1.75), Vector3.new(-1.7, 3.12, -5.0), CREAM, Enum.Material.SmoothPlastic, false)
	bp("SkiffTackle", Vector3.new(1.7, 0.95, 1.1), Vector3.new(1.8, 1.95, -4.9), Color3.fromRGB(196, 72, 60), Enum.Material.SmoothPlastic, true)
	bp("SkiffTackleLid", Vector3.new(1.8, 0.3, 1.2), Vector3.new(1.8, 2.55, -4.9), Color3.fromRGB(160, 52, 44), Enum.Material.SmoothPlastic, false)
	for i = 0, 2 do -- woven fish basket rings by the helm
		bp("SkiffBasket", Vector3.new(0.46, 1.75 - i * 0.2, 1.75 - i * 0.2), Vector3.new(2.0, 1.68 + i * 0.44, 1.9), i % 2 == 0 and Color3.fromRGB(196, 158, 96) or Color3.fromRGB(172, 134, 76), Enum.Material.Wood, false, Enum.PartType.Cylinder, CFrame.Angles(0, 0, math.rad(90)))
	end
	-- helm console: body, dash, gauges, windshield, wheel (steers visually)
	bp("SkiffConsole", Vector3.new(3.4, 2.5, 1.5), Vector3.new(-0.9, 2.6, 1.55), CREAM, Enum.Material.SmoothPlastic, true)
	bp("SkiffDash", Vector3.new(3.5, 0.5, 1.7), Vector3.new(-0.9, 3.95, 1.5), Color3.fromRGB(52, 62, 76), Enum.Material.SmoothPlastic, false, nil, CFrame.Angles(math.rad(-12), 0, 0))
	for i = 0, 2 do
		bp("SkiffGauge", Vector3.new(0.16, 0.62, 0.62), Vector3.new(-1.9 + i * 1.0, 4.02, 0.78), i == 1 and Color3.fromRGB(255, 170, 60) or Color3.fromRGB(150, 225, 255), Enum.Material.Neon, false, Enum.PartType.Cylinder)
	end
	local shield = bp("SkiffWindshield", Vector3.new(3.6, 1.9, 0.16), Vector3.new(-0.9, 5.15, 2.05), Color3.fromRGB(170, 220, 245), Enum.Material.Glass, false, nil, CFrame.Angles(math.rad(-16), 0, 0), nil, nil, 0.16)
	shield.CanQuery = false; shield.Reflectance = 0.55 -- solid glossy glass (Bobby)
	bp("SkiffShieldFrame", Vector3.new(3.75, 0.28, 0.3), Vector3.new(-0.9, 6.05, 1.8), WOOD_DARK, Enum.Material.Wood, false, nil, CFrame.Angles(math.rad(-16), 0, 0))
	local wheelCenter = Vector3.new(-0.9, 4.35, 0.62)
	bp("SkiffWheelHub", Vector3.new(0.55, 0.55, 0.55), wheelCenter, WOOD_DARK, Enum.Material.Wood, false, "ball", nil, "wheel", wheelCenter)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		bp("SkiffWheelRim", Vector3.new(0.34, 0.34, 0.34), wheelCenter + Vector3.new(math.cos(a) * 0.95, math.sin(a) * 0.95, 0), WOOD, Enum.Material.Wood, false, "ball", nil, "wheel", wheelCenter)
	end
	for i = 0, 2 do
		local a = i / 3 * math.pi
		bp("SkiffWheelSpoke", Vector3.new(1.9, 0.2, 0.2), wheelCenter, WOOD_DARK, Enum.Material.Wood, false, nil, CFrame.Angles(0, 0, a), "wheel", wheelCenter)
	end
	bp("SkiffThrottle", Vector3.new(0.22, 1.15, 0.22), Vector3.new(0.95, 3.6, 1.15), Color3.fromRGB(52, 62, 76), Enum.Material.Metal, false, nil, CFrame.Angles(math.rad(-24), 0, 0))
	bp("SkiffThrottleKnob", Vector3.new(0.42, 0.42, 0.42), Vector3.new(0.95, 4.18, 0.92), Color3.fromRGB(220, 70, 55), Enum.Material.SmoothPlastic, false, "ball")
	-- canopy frame + striped top over the helm (shade, silhouette)
	for _, px in ipairs({ -2.75, 2.75 }) do
		for _, pz in ipairs({ -1.6, 2.5 }) do
			bp("SkiffCanopyPost", Vector3.new(0.3, 4.6, 0.3), Vector3.new(px, 5.1, pz), WOOD_DARK, Enum.Material.Wood, false)
		end
	end
	for i = 0, 5 do
		bp("SkiffCanopy", Vector3.new(1.08, 0.22, 5.0), Vector3.new(-2.7 + i * 1.08, 7.5, 0.45), i % 2 == 0 and Color3.fromRGB(240, 120, 80) or CREAM, Enum.Material.Fabric, false, nil, CFrame.Angles(0, 0, math.rad(i < 3 and 4 or -4)))
	end
	-- mast light + pennant, bow/stern lanterns (neon only: no new PointLight)
	bp("SkiffMast", Vector3.new(0.26, 3.6, 0.26), Vector3.new(0, 8.6, 2.5), WOOD_DARK, Enum.Material.Wood, false)
	bp("SkiffMastLight", Vector3.new(0.62, 0.72, 0.62), Vector3.new(0, 10.55, 2.5), Color3.fromRGB(255, 220, 130), Enum.Material.Neon, false, "ball")
	bp("SkiffPennant", Vector3.new(0.14, 0.85, 1.9), Vector3.new(0, 9.9, 1.55), Color3.fromRGB(240, 120, 80), Enum.Material.Fabric, false, "wedge", CFrame.Angles(0, 0, math.rad(180)))
	bp("SkiffBowLantern", Vector3.new(0.6, 0.75, 0.6), Vector3.new(0, 3.6, 6.9), Color3.fromRGB(120, 255, 170), Enum.Material.Neon, false, "ball")
	bp("SkiffSternLantern", Vector3.new(0.6, 0.75, 0.6), Vector3.new(2.55, 3.9, -5.9), Color3.fromRGB(255, 120, 100), Enum.Material.Neon, false, "ball")
	bp("SkiffSternPost", Vector3.new(0.24, 1.5, 0.24), Vector3.new(2.55, 3.1, -5.9), WOOD_DARK, Enum.Material.Wood, false)
	-- life ring on the console side + rope coils + rod holders with rods
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		bp("SkiffLifeRing", Vector3.new(0.42, 0.42, 0.42), Vector3.new(1.05, 3.1 + math.sin(a) * 0.85, 1.55 + math.cos(a) * 0.85), i % 2 == 0 and CREAM or Color3.fromRGB(232, 82, 70), Enum.Material.SmoothPlastic, false, "ball")
	end
	for _, rz in ipairs({ -2.2, 0.6 }) do
		bp("SkiffRopeCoil", Vector3.new(0.34, 1.5, 1.5), Vector3.new(-2.15, 1.62, rz), Color3.fromRGB(206, 182, 132), Enum.Material.Fabric, false, Enum.PartType.Cylinder, CFrame.Angles(0, 0, math.rad(90)))
	end
	for _, rx in ipairs({ -2.5, 2.5 }) do
		bp("SkiffRodHolder", Vector3.new(0.4, 1.5, 0.4), Vector3.new(rx, 3.5, -4.6), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false, Enum.PartType.Cylinder, CFrame.Angles(math.rad(18), 0, math.rad(90)))
		bp("SkiffRod", Vector3.new(0.13, 0.13, 6.4), Vector3.new(rx, 5.6, -6.6), Color3.fromRGB(90, 60, 40), Enum.Material.Wood, false, nil, CFrame.Angles(math.rad(38), 0, 0))
		bp("SkiffRodTip", Vector3.new(0.3, 0.3, 0.3), Vector3.new(rx, 7.55, -8.55), Color3.fromRGB(255, 90, 70), Enum.Material.Neon, false, "ball")
	end
	-- outboard motor: cowling, shaft, fin, spinning prop, tiller
	bp("SkiffMotor", Vector3.new(1.7, 2.3, 1.9), Vector3.new(0, 3.3, -6.85), Color3.fromRGB(44, 54, 68), Enum.Material.Metal, true, "wedge", CFrame.Angles(0, 0, 0))
	bp("SkiffMotorStripe", Vector3.new(1.78, 0.5, 1.95), Vector3.new(0, 3.75, -6.85), TRIM, Enum.Material.SmoothPlastic, false)
	bp("SkiffMotorCap", Vector3.new(1.45, 0.6, 1.6), Vector3.new(0, 4.65, -6.85), Color3.fromRGB(58, 70, 88), Enum.Material.Metal, false, "ball")
	bp("SkiffMotorShaft", Vector3.new(0.55, 3.4, 0.8), Vector3.new(0, 0.9, -6.95), Color3.fromRGB(70, 80, 96), Enum.Material.Metal, false)
	bp("SkiffMotorFin", Vector3.new(0.2, 1.1, 1.7), Vector3.new(0, -0.75, -6.8), Color3.fromRGB(70, 80, 96), Enum.Material.Metal, false, "wedge")
	local propCenter = Vector3.new(0, -0.15, -7.55)
	bp("SkiffPropHub", Vector3.new(0.5, 0.5, 0.7), propCenter, Color3.fromRGB(150, 158, 170), Enum.Material.Metal, false, Enum.PartType.Cylinder, CFrame.Angles(math.rad(90), 0, 0), "prop", propCenter)
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2
		bp("SkiffPropBlade", Vector3.new(0.16, 1.5, 0.55), propCenter + Vector3.new(math.cos(a) * 0.62, math.sin(a) * 0.62, 0), Color3.fromRGB(170, 178, 190), Enum.Material.Metal, false, nil, CFrame.Angles(0, 0, a + 0.5), "prop", propCenter)
	end
	-- name boards both sides (billboard sign rides the part)
	for _, sx in ipairs({ -1, 1 }) do
		local board = bp("SkiffNameBoard", Vector3.new(0.24, 1.15, 5.2), Vector3.new(sx * 3.22, 1.95, 0.6), Color3.fromRGB(24, 70, 96), Enum.Material.WoodPlanks, false)
		sign(board, "SS SUNNY", Color3.fromRGB(255, 236, 180), 0.1, 170, 1.05)
	end
	-- wake foam (transparency/scale driven by speed in applyTransform)
	for i = 1, 3 do
		local wake = bp("SkiffWake", Vector3.new(2.6 + i * 1.5, 0.16, 3.6), Vector3.new(0, 0.12, -8.6 - i * 3.1), Color3.fromRGB(242, 250, 255), Enum.Material.SmoothPlastic, false, "ball", nil, "wake", nil, 1)
		wake.CanQuery = false; wake.CastShadow = false
	end
	for _, sx in ipairs({ -1, 1 }) do
		local bowWave = bp("SkiffBowWave", Vector3.new(1.7, 0.35, 3.4), Vector3.new(sx * 2.9, 0.22, 5.6), Color3.fromRGB(242, 250, 255), Enum.Material.SmoothPlastic, false, "ball", CFrame.Angles(0, math.rad(sx * 22), 0), "wake", nil, 1)
		bowWave.CanQuery = false; bowWave.CastShadow = false
	end
	-- Jan 1: no boarding/helm prompts -- moored decoration only.
	VEH.prompts = {}
	-- Crew-C declutter: no third SS SUNNY board (hull boards + poster name her).
	-- detail iter2 (render critique: flat teal hull side, slab windshield,
	-- flat canopy edge): hull ribs + cream waterline, shield side frames,
	-- canopy scallops, bow rail + anchor/chain, bucket + gaff.
	for _, sx in ipairs({ -1, 1 }) do
		bp("SkiffWaterline", Vector3.new(0.66, 0.5, 11.7), Vector3.new(sx * 3.0, 0.28, 0.4), CREAM, Enum.Material.SmoothPlastic, false, nil, CFrame.Angles(0, 0, math.rad(sx * -7)))
		for i = 0, 6 do
			bp("SkiffHullRib", Vector3.new(0.18, 2.5, 0.42), Vector3.new(sx * 3.16, 1.35, -4.6 + i * 1.65), Color3.fromRGB(52, 150, 172), Enum.Material.Wood, false, nil, CFrame.Angles(0, 0, math.rad(sx * -7)))
		end
		bp("SkiffShieldPost", Vector3.new(0.3, 2.1, 0.3), Vector3.new(-0.9 + sx * 1.78, 5.1, 2.05), WOOD_DARK, Enum.Material.Wood, false, nil, CFrame.Angles(math.rad(-16), 0, 0))
		bp("SkiffBowRailPost", Vector3.new(0.24, 1.5, 0.24), Vector3.new(sx * 2.2, 3.6, 5.9), Color3.fromRGB(150, 158, 170), Enum.Material.Metal, false)
	end
	bp("SkiffBowRail", Vector3.new(4.6, 0.22, 0.22), Vector3.new(0, 4.38, 5.9), Color3.fromRGB(150, 158, 170), Enum.Material.Metal, false)
	for i = 0, 9 do
		local sx2 = -2.7 + i * 0.6
		bp("SkiffCanopyScallop", Vector3.new(0.55, 0.55, 0.55), Vector3.new(sx2, 7.32, 2.95), i % 2 == 0 and Color3.fromRGB(240, 120, 80) or CREAM, Enum.Material.Fabric, false, "ball")
		bp("SkiffCanopyScallop", Vector3.new(0.55, 0.55, 0.55), Vector3.new(sx2, 7.32, -2.05), i % 2 == 0 and CREAM or Color3.fromRGB(240, 120, 80), Enum.Material.Fabric, false, "ball")
	end
	bp("SkiffAnchor", Vector3.new(0.28, 1.7, 0.28), Vector3.new(1.6, 3.35, 5.6), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false, nil, CFrame.Angles(math.rad(72), 0, 0))
	bp("SkiffAnchorFluke", Vector3.new(1.5, 0.5, 0.24), Vector3.new(1.6, 2.95, 6.35), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false, "wedge", CFrame.Angles(0, 0, math.rad(180)))
	for i = 0, 4 do
		bp("SkiffChainLink", Vector3.new(0.34, 0.34, 0.34), Vector3.new(1.6 - i * 0.34, 3.0, 5.1 - i * 0.3), Color3.fromRGB(110, 118, 130), Enum.Material.Metal, false, "ball")
	end
	bp("SkiffBucket", Vector3.new(1.25, 1.35, 1.25), Vector3.new(-2.0, 2.15, 3.9), Color3.fromRGB(240, 170, 50), Enum.Material.SmoothPlastic, true, Enum.PartType.Cylinder, CFrame.Angles(0, 0, math.rad(90)))
	bp("SkiffBucketWater", Vector3.new(0.18, 1.05, 1.05), Vector3.new(-2.0, 2.78, 3.9), Color3.fromRGB(70, 180, 220), Enum.Material.SmoothPlastic, false, Enum.PartType.Cylinder, CFrame.Angles(0, 0, math.rad(90)))
	bp("SkiffGaff", Vector3.new(0.14, 0.14, 4.6), Vector3.new(2.55, 3.35, 1.2), WOOD_DARK, Enum.Material.Wood, false, nil, CFrame.Angles(math.rad(10), 0, 0))
	bp("SkiffGaffHook", Vector3.new(0.16, 0.8, 0.16), Vector3.new(2.55, 3.75, 3.4), Color3.fromRGB(170, 178, 190), Enum.Material.Metal, false, nil, CFrame.Angles(math.rad(38), 0, 0))
	-- Round 6 cabin/console detail + passenger bench + livery wave:
	-- chart table with rolled chart, compass, radio, cup holders, seat
	-- cushions/backrest, hull livery band + stern name light strip.
	bp("SkiffChartTable", Vector3.new(2.0, 0.22, 1.5), Vector3.new(1.75, 3.15, 1.55), WOOD_LIGHT, Enum.Material.WoodPlanks, false)
	bp("SkiffChart", Vector3.new(1.7, 0.08, 1.2), Vector3.new(1.75, 3.3, 1.55), CREAM, Enum.Material.SmoothPlastic, false, nil, CFrame.Angles(0, math.rad(12), 0))
	bp("SkiffChartLine", Vector3.new(1.4, 0.1, 0.14), Vector3.new(1.75, 3.36, 1.45), Color3.fromRGB(70, 140, 190), Enum.Material.SmoothPlastic, false, nil, CFrame.Angles(0, math.rad(28), 0))
	bp("SkiffCompass", Vector3.new(0.62, 0.62, 0.62), Vector3.new(-0.1, 4.35, 1.5), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false, "ball")
	bp("SkiffCompassGlass", Vector3.new(0.5, 0.5, 0.5), Vector3.new(-0.1, 4.48, 1.5), Color3.fromRGB(170, 225, 245), Enum.Material.Glass, false, "ball", nil, nil, nil, 0.35)
	bp("SkiffRadio", Vector3.new(1.15, 0.75, 0.55), Vector3.new(-1.95, 4.45, 1.35), Color3.fromRGB(44, 54, 68), Enum.Material.SmoothPlastic, false)
	bp("SkiffRadioDial", Vector3.new(0.34, 0.34, 0.34), Vector3.new(-2.2, 4.5, 1.05), TRIM, Enum.Material.Metal, false, "ball")
	bp("SkiffRadioLight", Vector3.new(0.2, 0.2, 0.2), Vector3.new(-1.7, 4.62, 1.05), Color3.fromRGB(120, 255, 170), Enum.Material.Neon, false, "ball")
	for _, cx in ipairs({ -2.35, 0.55 }) do
		bp("SkiffCupHolder", Vector3.new(0.24, 0.72, 0.72), Vector3.new(cx, 4.28, 0.95), WOOD_DARK, Enum.Material.Wood, false, Enum.PartType.Cylinder, CFrame.Angles(0, 0, math.rad(90)))
	end
	bp("SkiffHelmCushion", Vector3.new(1.9, 0.34, 1.5), Vector3.new(-0.9, 2.62, -0.55), Color3.fromRGB(196, 72, 60), Enum.Material.Fabric, false)
	bp("SkiffPassengerCushion", Vector3.new(2.1, 0.36, 1.55), Vector3.new(1.25, 2.62, -3.9), Color3.fromRGB(64, 150, 190), Enum.Material.Fabric, false)
	bp("SkiffPassengerBack", Vector3.new(2.1, 1.5, 0.36), Vector3.new(1.25, 3.45, -4.72), Color3.fromRGB(64, 150, 190), Enum.Material.Fabric, false)
	bp("SkiffPassengerPillow", Vector3.new(0.95, 0.95, 0.34), Vector3.new(0.55, 3.35, -4.45), CREAM, Enum.Material.Fabric, false, "ball")
	for _, sx in ipairs({ -1, 1 }) do
		bp("SkiffLiveryBand", Vector3.new(0.64, 0.34, 11.7), Vector3.new(sx * 3.02, 2.62, 0.4), Color3.fromRGB(240, 120, 80), Enum.Material.SmoothPlastic, false, nil, CFrame.Angles(0, 0, math.rad(sx * -7)))
	end
	bp("SkiffSternLightStrip", Vector3.new(3.4, 0.22, 0.18), Vector3.new(0, 2.35, -6.28), Color3.fromRGB(255, 190, 90), Enum.Material.Neon, false)
	-- mooring posts + channel marker buoys (bounds read in-world; buoys block)
	for _, mz in ipairs({ 17, 31 }) do
		cyl(world, "MooringPost", 5.4, 0.85, Vector3.new(18.6, -0.4, mz), WOOD_DARK, Enum.Material.Wood, true)
		cyl(world, "MooringWrap", 0.4, 1.0, Vector3.new(18.6, 1.7, mz), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		ball(world, "MooringCap", Vector3.new(0.95, 0.8, 0.95), Vector3.new(18.6, 2.55, mz), WOOD_LIGHT, Enum.Material.Wood, false)
	end
	for _, bpos in ipairs({ { 24, 14 }, { 70, 14 }, { 72, 35 }, { 70, 55 }, { 24, 55 } }) do
		ball(world, "ChannelBuoy", Vector3.new(2.1, 2.1, 2.1), Vector3.new(bpos[1], -1.85, bpos[2]), Color3.fromRGB(250, 170, 50), Enum.Material.SmoothPlastic, false)
		cyl(world, "ChannelBuoyStripe", 0.65, 2.22, Vector3.new(bpos[1], -1.72, bpos[2]), CREAM, Enum.Material.SmoothPlastic, false)
		cyl(world, "ChannelBuoyPost", 1.7, 0.3, Vector3.new(bpos[1], -0.35, bpos[2]), WOOD_DARK, Enum.Material.Wood, false)
		ball(world, "ChannelBuoyLamp", Vector3.new(0.58, 0.58, 0.58), Vector3.new(bpos[1], 0.72, bpos[2]), Color3.fromRGB(255, 220, 120), Enum.Material.Neon, false)
	end
end


---------------------------------------------------------------- round 6 detail
-- Spawn/arrival dressing (non-collidable, off corridor/spot pads):
-- tackle crates/rope at spawn boardwalk edges, pennant strings over
-- Sunset/Deep gate tops. Jan 1 (Bobby): physical derby/contract
-- board removed -- contracts/crew live in the GOALS tab only.
do
	for _, sx in ipairs({ -1, 1 }) do
		part(world, "SpawnTackleCrate", Vector3.new(2.2, 1.6, 2.2), Vector3.new(sx * 8.6, 1.15, -19.5), WOOD_LIGHT, Enum.Material.WoodPlanks, false)
		part(world, "SpawnTackleCrateLid", Vector3.new(2.35, 0.32, 2.35), Vector3.new(sx * 8.6, 2.1, -19.5), WOOD, Enum.Material.Wood, false)
		cyl(world, "SpawnRopeCoil", 0.4, 1.7, Vector3.new(sx * 8.6, 2.45, -19.5), Color3.fromRGB(206, 182, 132), Enum.Material.Fabric, false)
		ball(world, "SpawnBuoyBall", Vector3.new(1.05, 1.05, 1.05), Vector3.new(sx * 7.4, 0.85, -16.8), sx < 0 and Color3.fromRGB(232, 82, 70) or Color3.fromRGB(70, 170, 220), Enum.Material.SmoothPlastic, false)
	end
	for _, gz in ipairs({ 67, 121 }) do
		for i = 0, 10 do
			local gx = -11 + i * 2.2
			local sag = math.sin(i / 10 * math.pi) * 1.15
			ball(world, "GatePennant", Vector3.new(0.62, 0.85, 0.3), Vector3.new(gx, 10.6 - sag, gz),
				i % 3 == 0 and Color3.fromRGB(240, 120, 80) or (i % 3 == 1 and CREAM or Color3.fromRGB(70, 170, 220)),
				Enum.Material.Fabric, false)
		end
	end
end


---------------------------------------------------------------- round 7 detail
-- Two logged waves, map kept, all non-collidable + off corridor/aisle/
-- spot pads. Wave 1: spawn boardwalk + bait interior + Bea counter.
-- Wave 2: hero-spot verb dressing + market scale/ice detail.
do
	-- W1 spawn: runner edge stripes + shell inlay + tide board
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 4 do
			part(world, "R7RunnerStripe", Vector3.new(0.55, 0.14, 2.3),
				Vector3.new(sx * 3.4, 0.72, -23 + i * 3.1),
				i % 2 == 0 and Color3.fromRGB(74, 158, 160) or CREAM,
				Enum.Material.Fabric, false)
		end
		for i = 0, 3 do
			ball(world, "R7ShellInlay", Vector3.new(0.62, 0.3, 0.62),
				Vector3.new(sx * 4.6, 0.78, -21.5 + i * 4.2),
				Color3.fromRGB(238, 214, 196), Enum.Material.SmoothPlastic, false)
		end
	end
	-- Crew-C declutter: TIDE BOARD removed (gold-band/crew text in objective/hint/HOW TO).
	-- W1 bait interior (sx=24, sz=-27): herb bundles, price tags, jar
	-- labels, rug fringe, Bea ledger -- aisle x21..27 stays clear
	for i = -1, 1 do
		beam(world, "R7HerbString", Vector3.new(24 + i * 4.5, 8.2, -31.5),
			Vector3.new(24 + i * 4.5, 7.1, -31.5), 0.08,
			Color3.fromRGB(150, 124, 88), Enum.Material.Fabric, false)
		ball(world, "R7HerbBundle", Vector3.new(0.95, 1.35, 0.95),
			Vector3.new(24 + i * 4.5, 6.55, -31.5),
			Color3.fromRGB(92, 150, 96), Enum.Material.Grass, false)
		ball(world, "R7HerbBundleTop", Vector3.new(0.65, 0.8, 0.65),
			Vector3.new(24 + i * 4.5, 7.25, -31.5),
			Color3.fromRGB(112, 168, 110), Enum.Material.Grass, false)
	end
	for i = 0, 5 do
		part(world, "R7JarLabel", Vector3.new(0.85, 0.62, 0.1),
			Vector3.new(19.6 + i * 1.85, 4.15, -31.85), CREAM,
			Enum.Material.SmoothPlastic, false)
	end
	for i = 0, 3 do
		part(world, "R7PriceTag", Vector3.new(0.1, 0.7, 1.05),
			Vector3.new(19.42, 3.35, -30.6 + i * 2.1),
			i % 2 == 0 and CREAM or Color3.fromRGB(232, 184, 96),
			Enum.Material.SmoothPlastic, false)
	end
	for i = 0, 5 do
		part(world, "R7RugFringe", Vector3.new(0.5, 0.12, 1.1),
			Vector3.new(21.2 + i * 1.15, 0.82, -20.55),
			Color3.fromRGB(232, 196, 150), Enum.Material.Fabric, false)
	end
	part(world, "R7BeaLedger", Vector3.new(1.7, 0.2, 1.25),
		Vector3.new(17.6, 4.18, -25.2), CREAM, Enum.Material.SmoothPlastic,
		false, 0, Vector3.new(0, 14, 0))
	beam(world, "R7BeaPencil", Vector3.new(18.15, 4.32, -25.55),
		Vector3.new(18.7, 4.32, -25.05), 0.09,
		Color3.fromRGB(232, 184, 96), Enum.Material.Wood, false)
	-- W2 hero spot (10,12) verb dressing: measuring board + ticks,
	-- bucket of fish, striped towel, spare bobbers on the rail line
	local measure = part(world, "R7MeasureBoard", Vector3.new(0.35, 1.5, 6.4),
		Vector3.new(13.9, 1.35, 15.5), WOOD_LIGHT, Enum.Material.WoodPlanks, false)
	sign(measure, "MEASURE\n12in = keeper!", Color3.fromRGB(255, 240, 200), 0.9, 110, 1.5)
	for i = 0, 5 do
		part(world, "R7MeasureTick", Vector3.new(0.14, 0.5 + (i % 2) * 0.35, 0.22),
			Vector3.new(13.68, 1.15, 13 + i * 1.05), WOOD_DARK, Enum.Material.Wood, false)
	end
	cyl(world, "R7FishBucket", 1.7, 1.85, Vector3.new(12.9, 1.45, 19.6),
		Color3.fromRGB(120, 132, 142), Enum.Material.Metal, false)
	cyl(world, "R7FishBucketWater", 0.24, 1.6, Vector3.new(12.9, 2.32, 19.6),
		Color3.fromRGB(90, 170, 205), Enum.Material.Glass, false)
	for i = 0, 1 do
		ball(world, "R7BucketFish", Vector3.new(0.5, 0.42, 1.35),
			Vector3.new(12.65 + i * 0.55, 2.5, 19.6),
			Color3.fromRGB(150, 190, 205), Enum.Material.SmoothPlastic, false)
	end
	for i = 0, 2 do
		part(world, "R7TowelStripe", Vector3.new(2.6, 0.13, 0.72),
			Vector3.new(-12.6, 0.72, 15.8 + i * 0.78),
			i % 2 == 0 and Color3.fromRGB(222, 110, 88) or CREAM,
			Enum.Material.Fabric, false)
	end
	for i = 0, 3 do
		ball(world, "R7SpareBobber", Vector3.new(0.52, 0.52, 0.52),
			Vector3.new(13.4, 1.05, 9.2 + i * 0.85),
			i % 2 == 0 and Color3.fromRGB(232, 82, 70) or CREAM,
			Enum.Material.SmoothPlastic, false)
	end
	-- W2 market (west): scale dial + needle, ice sparkle, crate tags
	cyl(world, "R7ScaleDial", 0.28, 1.7, Vector3.new(-16.2, 4.6, -21.5),
		CREAM, Enum.Material.Metal, false, Vector3.new(0, 0, 0))
	beam(world, "R7ScaleNeedle", Vector3.new(-15.95, 4.6, -21.5),
		Vector3.new(-15.95, 5.25, -21.05), 0.1,
		Color3.fromRGB(196, 66, 58), Enum.Material.Metal, false)
	for i = 0, 5 do
		ball(world, "R7IceSparkle", Vector3.new(0.55, 0.4, 0.55),
			Vector3.new(-21.5 + (i % 3) * 1.7, 2.55, -18.5 + math.floor(i / 3) * 1.9),
			Color3.fromRGB(220, 242, 250), Enum.Material.Glass, false)
	end
	for i = 0, 2 do
		part(world, "R7CrateTag", Vector3.new(1.0, 0.65, 0.1),
			Vector3.new(-23.8, 1.7, -24.5 + i * 2.6), CREAM,
			Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, 90, 0))
	end
end

---------------------------------------------------------------- lighthouse
local beamPivot
do
	local lx, lz = -25, 166 -- off-platform rock, clear of deep spots
	ball(world, "LighthouseRock", Vector3.new(11, 4.5, 11), Vector3.new(lx, 0.4, lz),
		Color3.fromRGB(120, 118, 114), Enum.Material.Rock, true)
	for i = 0, 4 do
		cyl(world, "Lighthouse", 4.4, 6.8 - i * 0.72, Vector3.new(lx, 3.6 + i * 4.4, lz),
			(i % 2 == 0) and Color3.fromRGB(242, 242, 240) or Color3.fromRGB(222, 62, 56),
			Enum.Material.SmoothPlastic)
	end
	part(world, "LighthouseDoor", Vector3.new(1.9, 3.6, 0.4), Vector3.new(lx + 2.9, 3.4, lz + 1.4),
		WOOD_DARK, Enum.Material.Wood, false, 0, Vector3.new(0, -62, 0))
	for i = 1, 3 do
		part(world, "LighthouseWindow", Vector3.new(1.1, 1.5, 0.35),
			Vector3.new(lx + math.sin(i * 2.2) * (3.1 - i * 0.3), 7 + i * 4.4, lz + math.cos(i * 2.2) * (3.1 - i * 0.3)),
			Color3.fromRGB(255, 226, 150), Enum.Material.Neon, false, 0.1, Vector3.new(0, math.deg(i * 2.2), 0))
	end
	cyl(world, "LighthouseGallery", 0.7, 7.6, Vector3.new(lx, 25.9, lz), Color3.fromRGB(70, 76, 90), Enum.Material.Metal, false)
	for i = 0, 9 do
		local ang = i / 10 * math.pi * 2
		part(world, "GalleryRail", Vector3.new(0.22, 1.5, 0.22),
			Vector3.new(lx + math.cos(ang) * 3.55, 26.9, lz + math.sin(ang) * 3.55),
			Color3.fromRGB(70, 76, 90), Enum.Material.Metal, false)
	end
	local lampRoom = cyl(world, "LampRoom", 3.4, 4.6, Vector3.new(lx, 28.0, lz),
		Color3.fromRGB(255, 238, 175), Enum.Material.Neon, false)
	lampRoom.Transparency = 0.18
	local beacon = ball(world, "Beacon", Vector3.new(2.5, 2.5, 2.5), Vector3.new(lx, 28.0, lz),
		Color3.fromRGB(255, 244, 185), Enum.Material.Neon, false)
	local beaconLight = Instance.new("PointLight")
	beaconLight.Color = Color3.fromRGB(255, 235, 170)
	beaconLight.Brightness = 2.2
	beaconLight.Range = 38 -- W4 range trim
	beaconLight.Parent = beacon
	-- conical roof from 4 wedges + finial
	for i = 0, 3 do
		wedge(world, "LighthouseRoof", Vector3.new(5.6, 3.2, 2.9),
			Vector3.new(lx + math.cos(i * math.pi / 2) * 1.35, 31.3, lz + math.sin(i * math.pi / 2) * 1.35),
			Color3.fromRGB(196, 66, 58), Enum.Material.SmoothPlastic, false,
			Vector3.new(0, -i * 90 + 270, 0)) -- tall edge toward center
	end
	ball(world, "LighthouseFinial", Vector3.new(0.8, 0.8, 0.8), Vector3.new(lx, 33.3, lz),
		Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false)
	-- rotating twin beams (translucent wedges, animated in ambient loop)
	beamPivot = { pos = Vector3.new(lx, 28.0, lz), angle = 0.6, beams = {} }
	for i = 1, 2 do
		local b = wedge(world, "LighthouseBeam", Vector3.new(4.6, 3.6, 50), Vector3.new(lx, 26.5, lz + 26),
			Color3.fromRGB(255, 240, 180), Enum.Material.Neon, false, nil, 0.88)
		b.CanQuery = false
		table.insert(beamPivot.beams, b)
	end
end


-- fish shadows circling under the pier + occasional jumping fish
for i = 1, 8 do
	local shadow = {
		cx = (i % 2 == 0) and rng:NextNumber(27, 37) or rng:NextNumber(-37, -27),
		cz = rng:NextNumber(14, 158), r = rng:NextNumber(4, 9),
		speed = rng:NextNumber(0.35, 0.6) * ((i % 2 == 0) and 1 or -1),
		ph = rng:NextNumber(0, 6), size = rng:NextNumber(0.8, 1.5),
	}
	shadow.body = ball(world, "FishShadow", Vector3.new(0.9 * shadow.size, 0.35, 2.6 * shadow.size),
		Vector3.new(shadow.cx, -2.32, shadow.cz), Color3.fromRGB(24, 66, 104), Enum.Material.SmoothPlastic, false, 0.35)
	shadow.body.CanQuery = false
	shadow.tail = wedge(world, "FishShadowTail", Vector3.new(0.2, 0.3, 1.0 * shadow.size),
		Vector3.new(shadow.cx, -2.32, shadow.cz + 1.7 * shadow.size), Color3.fromRGB(24, 66, 104),
		Enum.Material.SmoothPlastic, false, nil, 0.35)
	shadow.tail.CanQuery = false
	table.insert(anim.shadows, shadow)
end
-- beach crabs sidestepping on the sand
for i = 1, 3 do
	local crab = { x = ({ -34, 30, 44 })[i], z = ({ 0, -3, -12 })[i], ph = i * 2.1, parts = {} }
	local function cp(name, size, off, color, shape)
		-- (shape was passed as `collide` before: crabs were collidable blocks)
		local pos = Vector3.new(crab.x, 0, crab.z) + off
		local p
		if shape == Enum.PartType.Ball then
			p = ball(world, name, size, pos, color, Enum.Material.SmoothPlastic, false)
		else
			p = part(world, name, size, pos, color, Enum.Material.SmoothPlastic, false)
		end
		crab.parts[p] = off
		return p
	end
	cp("CrabBody", Vector3.new(1.7, 0.75, 1.25), Vector3.new(0, 0.55, 0), Color3.fromRGB(232, 96, 62), Enum.PartType.Ball)
	cp("CrabClawL", Vector3.new(0.85, 0.7, 0.85), Vector3.new(-1.15, 0.6, -0.75), Color3.fromRGB(242, 116, 72), Enum.PartType.Ball)
	cp("CrabClawR", Vector3.new(0.85, 0.7, 0.85), Vector3.new(1.15, 0.6, -0.75), Color3.fromRGB(242, 116, 72), Enum.PartType.Ball)
	cp("CrabEyeL", Vector3.new(0.22, 0.5, 0.22), Vector3.new(-0.35, 1.15, -0.45), Color3.fromRGB(40, 36, 36))
	cp("CrabEyeR", Vector3.new(0.22, 0.5, 0.22), Vector3.new(0.35, 1.15, -0.45), Color3.fromRGB(40, 36, 36))
	for leg = 1, 3 do
		cp("CrabLegL", Vector3.new(1.15, 0.2, 0.24), Vector3.new(-1.25, 0.32, -0.4 + leg * 0.42), Color3.fromRGB(210, 84, 54))
		cp("CrabLegR", Vector3.new(1.15, 0.2, 0.24), Vector3.new(1.25, 0.32, -0.4 + leg * 0.42), Color3.fromRGB(210, 84, 54))
	end
	table.insert(anim.crabs, crab)
end
-- pelican perched on a pier post
local pelican = { head = nil, baseHead = nil }
do
	local px, pz = -14.6, 58.5
	cyl(world, "PelicanPost", 5.6, 1.15, Vector3.new(px, 2.2, pz), WOOD_DARK, Enum.Material.Wood, true)
	ball(world, "PelicanBody", Vector3.new(1.7, 1.55, 2.5), Vector3.new(px, 5.9, pz),
		Color3.fromRGB(246, 244, 238), Enum.Material.SmoothPlastic, false)
	wedge(world, "PelicanWingL", Vector3.new(0.35, 1.15, 2.1), Vector3.new(px - 0.95, 6.0, pz + 0.25),
		Color3.fromRGB(214, 212, 206), Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 14))
	wedge(world, "PelicanWingR", Vector3.new(0.35, 1.15, 2.1), Vector3.new(px + 0.95, 6.0, pz + 0.25),
		Color3.fromRGB(214, 212, 206), Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, -14))
	pelican.head = ball(world, "PelicanHead", Vector3.new(1.05, 1.05, 1.15), Vector3.new(px, 7.15, pz - 1.05),
		Color3.fromRGB(250, 248, 242), Enum.Material.SmoothPlastic, false)
	pelican.baseHead = pelican.head.CFrame
	wedge(world, "PelicanBeak", Vector3.new(0.62, 0.55, 2.5), Vector3.new(px, 6.85, pz - 2.75),
		Color3.fromRGB(250, 176, 72), Enum.Material.SmoothPlastic, false, Vector3.new(6, 180, 0))
	ball(world, "PelicanPouch", Vector3.new(0.85, 0.8, 1.7), Vector3.new(px, 6.35, pz - 2.3),
		Color3.fromRGB(252, 196, 110), Enum.Material.SmoothPlastic, false, 0.12)
	ball(world, "PelicanEyeL", Vector3.new(0.2, 0.2, 0.2), Vector3.new(px - 0.5, 7.4, pz - 1.45),
		Color3.fromRGB(36, 36, 42), Enum.Material.SmoothPlastic, false)
	ball(world, "PelicanEyeR", Vector3.new(0.2, 0.2, 0.2), Vector3.new(px + 0.5, 7.4, pz - 1.45),
		Color3.fromRGB(36, 36, 42), Enum.Material.SmoothPlastic, false)
end
-- string lights: market awning corners to the shore lamps
local function stringLights(a, b)
	local prev = a
	for i = 1, 9 do
		local t = i / 9
		local p = a:Lerp(b, t) + Vector3.new(0, math.sin(t * math.pi) * -1.3, 0)
		beam(world, "StringWire", prev, p, 0.06, Color3.fromRGB(52, 46, 42), Enum.Material.SmoothPlastic, false)
		if i < 9 then
			ball(world, "StringBulb", Vector3.new(0.42, 0.52, 0.42), p + Vector3.new(0, -0.42, 0),
				({ Color3.fromRGB(255, 210, 120), Color3.fromRGB(255, 150, 120), Color3.fromRGB(160, 230, 255) })[1 + (i % 3)],
				Enum.Material.Neon, false, 0.08)
		end
		prev = p
	end
end
stringLights(Vector3.new(-25, 8.4, -22), Vector3.new(-27.5, 6.2, -10.5))
stringLights(Vector3.new(-13, 8.4, -22), Vector3.new(-10.5, 6.2, -10.5))
stringLights(Vector3.new(15.5, 9.2, -19.5), Vector3.new(5.5, 6.2, -8))


-- coin telescope + life rings at the deep platform end
do
	local tx, tz = -4.5, 170.2
	cyl(world, "TelescopePost", 3.4, 0.85, Vector3.new(tx, 2.5, tz), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, true)
	local scope = cyl(world, "Telescope", 4.6, 1.05, Vector3.new(tx, 4.8, tz + 0.8),
		Color3.fromRGB(196, 156, 84), Enum.Material.Metal, false)
	scope.CFrame = CFrame.new(scope.Position) * CFrame.Angles(math.rad(-18), 0, 0) * CFrame.Angles(0, math.rad(-90), 0) -- axis up-sea
	local eye = cyl(world, "TelescopeEye", 1.1, 0.6, Vector3.new(tx, 3.65, tz - 1.15),
		Color3.fromRGB(52, 56, 66), Enum.Material.Metal, false)
	eye.CFrame = CFrame.new(eye.Position) * CFrame.Angles(math.rad(-18), 0, 0) * CFrame.Angles(0, math.rad(-90), 0) -- axis up-sea
	ball(world, "TelescopeLens", Vector3.new(0.95, 0.95, 0.95), Vector3.new(tx, 6.25, tz + 2.15),
		Color3.fromRGB(150, 220, 255), Enum.Material.Glass, false, 0.25)
	for _, spec in ipairs({ { -13.7, 40, 3.4 }, { 16.7, 96, 3.4 }, { -22.7, 150, 3.6 } }) do
		local ring = cyl(world, "LifeRing", 0.55, 3.1, Vector3.new(spec[1], spec[3], spec[2]),
			CREAM, Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 0))
		-- rot 0 keeps cylinder axis X = disc plane YZ, hanging vertical on rail
		-- (cyl() default rotZ90 would lay it flat like a plate)
		for i = 0, 3 do
			local ang = i / 4 * math.pi * 2 + 0.4
			part(world, "LifeRingStripe", Vector3.new(0.62, 1.05, 1.05),
				Vector3.new(spec[1], spec[3] + math.sin(ang) * 1.42, spec[2] + math.cos(ang) * 1.42),
				Color3.fromRGB(238, 84, 62), Enum.Material.SmoothPlastic, false)
		end
	end
end

---------------------------------------------------------------- detail overlay
-- Patterned surface detail on the kept map's buildings (procedural only):
-- shop siding + shingle rows, market counter planks, hut thatch rows,
-- container rust streaks + door bars, crane lattice, stall awning trim.
do
	for i = 0, 7 do -- bait-shop horizontal siding, front + sides
		local sy = 1.1 + i * 1.05
		if sy < 5.6 then -- R3: split front siding around the door opening
			for _, segX in ipairs({ 17.7, 30.3 }) do
				part(world, "ShopSiding", Vector3.new(6.6, 0.22, 0.18), Vector3.new(segX, sy, -19.82),
					Color3.fromRGB(226, 200, 162), Enum.Material.Wood, false)
			end
		else
			part(world, "ShopSiding", Vector3.new(19.15, 0.22, 0.18), Vector3.new(24, sy, -19.82),
				Color3.fromRGB(226, 200, 162), Enum.Material.Wood, false)
		end
		part(world, "ShopSiding", Vector3.new(0.18, 0.22, 15.15), Vector3.new(14.82, sy, -27),
			Color3.fromRGB(220, 194, 156), Enum.Material.Wood, false)
		part(world, "ShopSiding", Vector3.new(0.18, 0.22, 15.15), Vector3.new(33.18, sy, -27),
			Color3.fromRGB(220, 194, 156), Enum.Material.Wood, false)
	end
	for i = 0, 4 do -- shingle rows stepping up both roof slopes
		local t = i / 4
		part(world, "ShopShingle", Vector3.new(21.1, 0.2, 0.55),
			Vector3.new(24, 9.35 + t * 4.9, -19.9 - t * 4.3), Color3.fromRGB(176, 76, 58), Enum.Material.Wood, false)
		part(world, "ShopShingle", Vector3.new(21.1, 0.2, 0.55),
			Vector3.new(24, 9.35 + t * 4.9, -34.1 + t * 4.3), Color3.fromRGB(168, 70, 54), Enum.Material.Wood, false)
	end
	for i = -5, 5 do -- market counter vertical planks
		part(world, "CounterPlank", Vector3.new(0.24, 3.0, 0.16), Vector3.new(-19 + i * 1.14, 1.55, -22.82),
			WOOD, Enum.Material.Wood, false)
	end
	for i = 0, 3 do -- sunset hut thatch rows
		local t = i / 3
		part(world, "HutThatch", Vector3.new(9.55, 0.24, 0.6),
			Vector3.new(-12.5, 6.55 + t * 2.9, 110.9 + t * 2.6), Color3.fromRGB(158, 116, 62), Enum.Material.Grass, false)
		part(world, "HutThatch", Vector3.new(9.55, 0.24, 0.6),
			Vector3.new(-12.5, 6.55 + t * 2.9, 118.3 - t * 2.6), Color3.fromRGB(166, 124, 68), Enum.Material.Grass, false)
	end
	for _, cpos in ipairs({ { -16.5, 125.2 }, { 16.5, 125.2 } }) do -- container rust + door bars
		for i = 1, 5 do
			part(world, "ContainerRust", Vector3.new(rng:NextNumber(0.4, 0.9), rng:NextNumber(1.2, 2.6), 0.14),
				Vector3.new(cpos[1] + rng:NextNumber(-4.6, 4.6), rng:NextNumber(2.2, 4.6), cpos[2] + 2.62),
				Color3.fromRGB(146, 92, 58), Enum.Material.CorrodedMetal, false, 0.25)
		end
		for i = -1, 1 do
			cyl(world, "ContainerBar", 4.4, 0.22, Vector3.new(cpos[1] + 5.72, 3.4, cpos[2] + i * 1.5),
				Color3.fromRGB(52, 56, 66), Enum.Material.Metal, false)
		end
	end
	for i = 0, 5 do -- crane mast lattice diagonals
		local y0 = 3.4 + i * 2.6
		beam(world, "CraneLattice", Vector3.new(19.85, y0, 142.35), Vector3.new(21.15, y0 + 2.6, 142.35),
			0.2, Color3.fromRGB(210, 156, 52), Enum.Material.Metal, false)
		beam(world, "CraneLattice", Vector3.new(21.15, y0, 143.65), Vector3.new(19.85, y0 + 2.6, 143.65),
			0.2, Color3.fromRGB(210, 156, 52), Enum.Material.Metal, false)
	end
	-- pier-edge cleats + coiled hose + gaff hooks at intervals (working pier)
	for _, cp in ipairs({ { -12.9, 26 }, { 12.9, 44 }, { -15.9, 92 }, { 15.9, 108 }, { -21.9, 148 }, { 21.9, 162 } }) do
		local dy = cp[2] > 120 and 0.8 or 0.6
		cyl(world, "CleatPost", 0.8, 0.4, Vector3.new(cp[1], dy + 0.4, cp[2]), Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false)
		beam(world, "CleatBar", Vector3.new(cp[1] - 0.75, dy + 0.82, cp[2]), Vector3.new(cp[1] + 0.75, dy + 0.82, cp[2]),
			0.24, Color3.fromRGB(70, 76, 88), Enum.Material.Metal, false)
	end
end

---------------------------------------------------------------- NPC fishers
local fisher1 = makeNPC("Old Salty Pete", Vector3.new(12.4, 0.6, 49.5), -90,
	Color3.fromRGB(80, 130, 170), Color3.fromRGB(96, 84, 66), Color3.fromRGB(232, 186, 150),
	Color3.fromRGB(240, 200, 90), "sun")
fisher1.role = "fish"
fisher1.phrase = "Pete: Release in the gold band, deep water!"
npcRod(fisher1, Vector3.new(23.5, -2.1, 49.5))
table.insert(anim.npcs, fisher1)
local fisher2 = makeNPC("Sunset Sue", Vector3.new(-15.2, 0.6, 100.5), 90,
	Color3.fromRGB(232, 130, 90), Color3.fromRGB(70, 90, 130), Color3.fromRGB(196, 140, 105),
	Color3.fromRGB(232, 82, 70), "cap")
fisher2.role = "fish"
fisher2.phrase = "Sue: Ease off when it surges, love"
npcRod(fisher2, Vector3.new(-26.5, -2.1, 100.5))
table.insert(anim.npcs, fisher2)
local fisher3 = makeNPC("Captain Deep", Vector3.new(4.5, 0.8, 169.2), 180,
	Color3.fromRGB(52, 64, 96), Color3.fromRGB(44, 48, 62), Color3.fromRGB(238, 196, 160),
	Color3.fromRGB(36, 44, 70), "cap")
fisher3.role = "fish"
fisher3.phrase = "Captain: Big shadows mean big fish"
npcRod(fisher3, Vector3.new(4.5, -2.1, 180.5))
table.insert(anim.npcs, fisher3)
local kid = makeNPC("Little Fisher Finn", Vector3.new(-12.4, 0.6, 34.5), 90,
	Color3.fromRGB(250, 200, 70), Color3.fromRGB(90, 170, 120), Color3.fromRGB(244, 205, 170),
	Color3.fromRGB(90, 200, 220), "bandana")
kid.role = "fish"
kid.phrase = "Finn: I caught a Koi once! Nearly"
npcRod(kid, Vector3.new(-23.5, -2.1, 34.5))
table.insert(anim.npcs, kid)

-- Wave 2 NPC layer 2: personality lines rotate while a player is near;
-- pair chatter alternates lines between two rigs on a shared clock.
do
	local byName = {}
	for _, rig in ipairs(anim.npcs) do byName[rig.baseName] = rig end
	local lines = {
		["Marta the Fishmonger"] = { "Marta: Fresh fish! Sell on the green pad", "Marta: Epic fish? I pay Epic prices", "Marta: Basket full is money waiting" },
		["Bait Keeper Bea"] = { "Bea: Bait, rods, tall tales - all stocked!", "Bea: Stock room's through the beads, hon", "Bea: Gold band casts, that's the secret" },
		["Dockhand Doss"] = { "Doss: Fresh bait in, every morning!", "Doss: Mind the hand truck, she's loaded", "Doss: Bea runs the shop, I run the dock" },
		["Old Salty Pete"] = { "Pete: Release in the gold band, deep water!", "Pete: Forty years, never snapped a line. Twice.", "Pete: Watch the shadows, lad" },
		["Little Fisher Finn"] = { "Finn: I caught a Koi once! Nearly", "Finn: Pete says patience. I say snacks.", "Finn: The SS Sunny boat is MINE when I grow up. She just sits there now!" },
		["Sunset Sue"] = { "Sue: Ease off when it surges, love", "Sue: Sunset water holds the pretty ones", "Sue: Green tension, green money" },
		["Captain Deep"] = { "Captain: Big shadows mean big fish", "Captain: The deep platform rewards the patient", "Captain: Mythics bite when it's quiet" },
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
	pairChatter("Bait Keeper Bea", "Dockhand Doss", {
		"Bea: Doss, more worms out front!", "Doss: Coming up, boss!",
		"Bea: And ice for the fridge!", "Doss: Ice, worms, got it!" })
	pairChatter("Old Salty Pete", "Little Fisher Finn", {
		"Pete: Any bites yet, Finn?", "Finn: One! It got away though...",
		"Pete: That's fishing, lad", "Finn: Next one's a Koi, watch!" })
end

---------------------------------------------------------------- player data
local store = nil
do
	local ok, result = pcall(function() return DataStoreService:GetDataStore("FishingPierSimulator_v1") end)
	if ok then store = result end
end

-- entry: { data, carry, carryValue, phase, token, biteAt, castPos, castArea,
--          bobber (model), bobberPos, lastCastAt, combo, comboAt, helperNpc,
--          helperTimer, helperPayouts }
local playersData = {}
local departed = {} -- left during loadData yield
local bonusArea = "start"
local nextBonusAt = os.clock() + 300
local goldenUntil = 0
local nextGoldenAt = os.clock() + 210

local function defaultData()
	return {
		coins = 0, level = 1, xp = 0, total = 0, carry = 0, carryValue = 0, -- basket survives rejoin
		upgrades = { rod = 0, basket = 0, luck = 0, speed = 0, value = 0 },
		unlocked = { sunset = false, deep = false },
		lifetime = 0, prestige = 0, prestigeBase = 0, helper = 0, questIdx = 1,
		achievements = {}, collection = {},
		counters = { perfect = 0, rarePlus = 0, epicPlus = 0, legendary = 0,
			mythic = 0, soldCoins = 0, unlocks = 0, comboBest = 0 },
		-- round 5 retention (old saves simply lack them)
		dailyStreak = 0, dailyLastDay = 0, playSeconds = 0,
		playMilestones = {}, redeemedCodes = {},
		soundVolume = 70, soundMuted = false, -- round 3 sound hooks (client config)
		-- W3 accessibility/settings parity (persisted, whitelist-sanitized)
		settings = { particles = true, popups = true, combo = true,
			reducedFlash = false, bigText = false, detail = "High",
			-- R8 accessibility (persisted, whitelist-sanitized)
			reducedMotion = false, colorblindIcons = true,
			textScale = "Normal", promptKey = "E" }, -- W4 LOD detail (persisted)
		hints = {}, -- W3 once-only contextual hints already shown
		-- round 6 contracts + seasonal (persisted; prestige keeps both)
		contracts = { day = 0, daily = 0, dailyDone = false,
			week = 0, weekly = 0, weeklyDone = false },
		seasonal = { id = "", points = 0, claimed = {} },
	}
end

local function sanitize(raw)
	local data = defaultData()
	if type(raw) ~= "table" then return data end
	local function num(v, fallback, lo, hi)
		if type(v) ~= "number" or v ~= v then return fallback end
		return math.clamp(math.floor(v), lo, hi)
	end
	data.coins = num(raw.coins, 0, 0, 1000000000)
	data.level = num(raw.level, 1, 1, 500)
	data.xp = math.min(num(raw.xp, 0, 0, 1000000000), xpForLevel(data.level) - 1)
	data.total = num(raw.total, 0, 0, 1000000000)
	data.lifetime = num(raw.lifetime, 0, 0, 1000000000)
	data.prestige = num(raw.prestige, 0, 0, 50) -- W3 fuzz cap: x13.5 max from a tampered save
	-- migrate old saves: prestige>0 with no prestigeBase -> base = lifetime
	data.prestigeBase = num(raw.prestigeBase, data.prestige > 0 and data.lifetime or 0, 0, data.lifetime)
	data.helper = num(raw.helper, 0, 0, HELPER_MAX)
	data.questIdx = num(raw.questIdx, 1, 1, #QUESTS + 1)
	if type(raw.upgrades) == "table" then
		for _, id in ipairs(UPGRADE_ORDER) do
			data.upgrades[id] = num(raw.upgrades[id], 0, 0, UPGRADES[id].max)
		end
	end
	if type(raw.unlocked) == "table" then
		for _, id in ipairs(AREA_ORDER) do
			data.unlocked[id] = raw.unlocked[id] == true
		end
	end
	if data.unlocked.deep then data.unlocked.sunset = true end
	-- Crew D: basket carry persists (was silently lost on leave/rejoin);
	-- capped at the basket the save actually owns, value zeroed if empty
	data.carry = num(raw.carry, 0, 0, 8 + 6 * data.upgrades.basket)
	data.carryValue = data.carry > 0 and num(raw.carryValue, 0, 0, 100000000) or 0
	if type(raw.achievements) == "table" then
		for _, def in ipairs(ACHIEVEMENTS) do
			if raw.achievements[def.id] == true then data.achievements[def.id] = true end
		end
	end
	if type(raw.collection) == "table" then
		for _, rarity in ipairs(RARITIES) do
			for _, name in ipairs(rarity.fish) do
				local c = num(raw.collection[name], 0, 0, 1000000)
				if c > 0 then data.collection[name] = c end
			end
		end
	end
	if type(raw.counters) == "table" then
		for k in pairs(data.counters) do
			data.counters[k] = num(raw.counters[k], 0, 0, 1000000000)
		end
	end
	-- Round 5 retention: type-check + clamp; corrupt values default, never wipe
	data.dailyStreak = num(raw.dailyStreak, 0, 0, 10000)
	data.dailyLastDay = num(raw.dailyLastDay, 0, 0, 200000)
	data.playSeconds = num(raw.playSeconds, 0, 0, 100000000)
	if type(raw.playMilestones) == "table" then
		for _, m in ipairs(PLAY_MILESTONES) do
			if raw.playMilestones[tostring(m.at)] == true then
				data.playMilestones[tostring(m.at)] = true
			end
		end
	end
	if type(raw.redeemedCodes) == "table" then
		for code in pairs(CODES) do
			if raw.redeemedCodes[code] == true then data.redeemedCodes[code] = true end
		end
	end
	data.soundVolume = num(raw.soundVolume, 70, 0, 100)
	data.soundMuted = raw.soundMuted == true
	if type(raw.settings) == "table" then
		for k in pairs(data.settings) do
			if type(raw.settings[k]) == "boolean" then data.settings[k] = raw.settings[k] end
		end
		local dv = raw.settings.detail -- W4: enum-whitelist, junk -> High
		data.settings.detail = (dv == "Balanced" or dv == "Low") and dv or "High"
		-- R8 enum-whitelists: junk -> safe defaults, never wipe the save
		local tv = raw.settings.textScale
		data.settings.textScale = (tv == "Large" or tv == "XLarge") and tv or "Normal"
		local pv = raw.settings.promptKey
		data.settings.promptKey = (pv == "F" or pv == "G") and pv or "E"
	end
	if type(raw.hints) == "table" then
		for _, k in ipairs({ "bite", "sold" }) do
			if raw.hints[k] == true then data.hints[k] = true end
		end
	end
	-- round 6: whitelist + clamp; junk fields default, never wipe
	if type(raw.contracts) == "table" then
		data.contracts.day = num(raw.contracts.day, 0, 0, 200000)
		data.contracts.daily = num(raw.contracts.daily, 0, 0, 100000)
		data.contracts.dailyDone = raw.contracts.dailyDone == true
		data.contracts.week = num(raw.contracts.week, 0, 0, 100000)
		data.contracts.weekly = num(raw.contracts.weekly, 0, 0, 1000000)
		data.contracts.weeklyDone = raw.contracts.weeklyDone == true
	end
	if type(raw.seasonal) == "table" then
		if type(raw.seasonal.id) == "string" and #raw.seasonal.id <= 40 then
			data.seasonal.id = raw.seasonal.id
		end
		data.seasonal.points = num(raw.seasonal.points, 0, 0, 9999)
		if type(raw.seasonal.claimed) == "table" then
			for _, tier in ipairs(CONFIG.seasonalTiers) do
				local key = tostring(tier[1])
				if raw.seasonal.claimed[key] == true then
					data.seasonal.claimed[key] = true
				end
			end
		end
	end
	-- v1 saves: unlocks counter derived so the quest chain never stalls
	if data.counters.unlocks == 0 then
		data.counters.unlocks = (data.unlocked.sunset and 1 or 0) + (data.unlocked.deep and 1 or 0)
	end
	return data
end

-- Round 4 session locking: UpdateAsync claim + guarded save.
-- Save table gains _v (version), _ts (last write), _lock = { id, ts }.
-- Skipped entirely when game.JobId == "" (Studio / unpublished).
local LOCK_STALE = 300
local LOCK_TOAST = "Your save is active in another server - progress won't save this session. Rejoin in a few minutes."
local function lockIdFor(player)
	if game.JobId == "" then return nil end
	return game.JobId .. "-" .. player.UserId .. "-" .. os.time() .. "-" .. math.random(1000000000)
end
local function freshOtherLock(old, myId, now)
	if type(old) ~= "table" or type(old._lock) ~= "table" then return false end
	local lock = old._lock
	if type(lock.id) ~= "string" or lock.id == myId then return false end
	if type(lock.ts) ~= "number" then return false end
	return now - lock.ts <= LOCK_STALE
end
local function copyTable(t)
	local o = {}
	for k, v in pairs(t) do o[k] = v end
	return o
end

-- Returns data, noSave, lockId, lockBlocked.
-- Claim: nil save -> {_v=0,_ts,_lock} defaults; no/stale/my lock -> claim
-- and load; fresh other lock -> abort, retry 5s x4, then session-only.
-- Corrupt non-table -> abort, never overwrite. Transform never yields.
local function loadData(player)
	if not store then return defaultData(), false, nil, false end
	local key = "u_" .. player.UserId
	local myId = lockIdFor(player)
	if not myId then -- locking skipped (JobId == "")
		local ok, raw = pcall(function() return store:GetAsync(key) end)
		if not ok then
			warn("[FishingPier] Load failed for", player.Name, raw, "- saving disabled this session")
			return defaultData(), true, nil, false
		end
		if raw ~= nil and type(raw) ~= "table" then
			warn("[FishingPier] Corrupt save shape for", player.Name, "- saving disabled this session")
			return defaultData(), true, nil, false
		end
		return sanitize(raw), false, nil, false
	end
	for attempt = 1, 5 do -- first try + 4 retries, 5s apart
		local status, claimed = nil, nil
		local now = os.time()
		local ok, err = pcall(function()
			return store:UpdateAsync(key, function(old)
				if old ~= nil and type(old) ~= "table" then
					status = "corrupt"
					return nil -- abort: never overwrite corrupt data
				end
				if freshOtherLock(old, myId, now) then
					status = "blocked"
					return nil -- abort: another server owns this save
				end
				status = "claimed"
				claimed = old
				local out = old and copyTable(old) or { _v = 0 }
				if type(out._v) ~= "number" then out._v = 0 end
				out._ts = now
				out._lock = { id = myId, ts = now }
				return out
			end)
		end)
		if not ok then
			warn("[FishingPier] Load failed for", player.Name, err, "- saving disabled this session")
			return defaultData(), true, nil, false
		end
		if status == "claimed" then
			return sanitize(claimed), false, myId, false
		elseif status == "corrupt" then
			warn("[FishingPier] Corrupt save shape for", player.Name, "- saving disabled this session")
			return defaultData(), true, nil, false
		end
		if attempt < 5 then task.wait(5) end
	end
	warn("[FishingPier] Save locked by another server for", player.Name, "- session-only")
	return defaultData(), true, nil, true
end

-- Release a claim we took but never used (player left during load).
local function releaseClaim(player, myId)
	if not store or not myId then return end
	local now = os.time()
	local ok, err = pcall(function()
		return store:UpdateAsync("u_" .. player.UserId, function(old)
			if type(old) ~= "table" then return nil end
			if type(old._lock) ~= "table" or old._lock.id ~= myId then return nil end
			local out = copyTable(old)
			out._v = (type(old._v) == "number" and old._v or 0) + 1
			out._ts = now
			out._lock = nil
			return out
		end)
	end)
	if not ok then warn("[FishingPier] Lock release failed for", player.Name, err) end
end

local function saveData(player, release)
	local entry = playersData[player]
	if not entry or not store or entry.noSave or entry.released then return end
	if entry.saving then -- queue, never drop (leave save)
		entry.saveAgain = true
		entry.saveRelease = entry.saveRelease or release
		return
	end
	entry.saving = true
	entry.saveRelease = release
	repeat
		entry.saveAgain = false
		local releaseThis = entry.saveRelease
		entry.saveRelease = false
		local d = entry.data
		local snapshot = {
			coins = d.coins, level = d.level, xp = d.xp, total = d.total,
			carry = entry.carry, carryValue = entry.carryValue,
			upgrades = copyTable(d.upgrades), unlocked = copyTable(d.unlocked), lifetime = d.lifetime,
			prestige = d.prestige, prestigeBase = d.prestigeBase or 0,
			helper = d.helper, questIdx = d.questIdx,
			achievements = copyTable(d.achievements), collection = copyTable(d.collection),
			counters = copyTable(d.counters),
			dailyStreak = d.dailyStreak, dailyLastDay = d.dailyLastDay,
			playSeconds = d.playSeconds,
			soundVolume = d.soundVolume, soundMuted = d.soundMuted,
			playMilestones = copyTable(d.playMilestones),
			redeemedCodes = copyTable(d.redeemedCodes),
			settings = copyTable(d.settings), hints = copyTable(d.hints),
			contracts = copyTable(d.contracts),
			seasonal = { id = d.seasonal.id, points = d.seasonal.points,
				claimed = copyTable(d.seasonal.claimed) },
		}
		if not entry.lockId then -- locking skipped (JobId == "")
			local ok, err = pcall(function() store:SetAsync("u_" .. player.UserId, snapshot) end)
			if not ok then warn("[FishingPier] Save failed for", player.Name, err) end
		else
			local myId = entry.lockId
			local now = os.time()
			local status = nil
			local ok, err = pcall(function()
				return store:UpdateAsync("u_" .. player.UserId, function(old)
					if old ~= nil and type(old) ~= "table" then
						status = "corrupt"
						return nil -- never overwrite corrupt data
					end
					if freshOtherLock(old, myId, now) then
						status = "superseded"
						return nil -- another server took over: abort
					end
					status = "saved"
					local out = copyTable(snapshot)
					out._v = ((type(old) == "table" and type(old._v) == "number") and old._v or 0) + 1
					out._ts = now
					if not releaseThis then out._lock = { id = myId, ts = now } end -- release: _lock stays nil
					return out
				end)
			end)
			if not ok then
				warn("[FishingPier] Save failed for", player.Name, err)
			elseif status == "superseded" or status == "corrupt" then
				entry.noSave = true
				warn("[FishingPier] Save " .. status .. " for", player.Name, "- saving disabled this session")
				if status == "superseded" and not entry.supersededToasted then
					entry.supersededToasted = true
					stateRemote:FireClient(player, { kind = "toast", text = LOCK_TOAST })
				end
			elseif releaseThis then
				entry.released = true
			end
		end
	until not entry.saveAgain or entry.released or entry.noSave
	entry.saving = false
end

local function toast(player, text)
	stateRemote:FireClient(player, { kind = "toast", text = text })
end
local function banner(player, text, sub)
	stateRemote:FireClient(player, { kind = "banner", text = text, sub = sub })
end
local function fx(player, kind, amount, pos)
	stateRemote:FireClient(player, { kind = "fx", fx = kind, amount = amount,
		x = pos and pos.X or 0, y = pos and pos.Y or 0, z = pos and pos.Z or 0 })
end
local function sendPhase(player, phase, fight)
	stateRemote:FireClient(player, { kind = "fish", phase = phase, fight = fight })
end
-- Round 5 rarity-scaled fight tiers (index = rarity 1..5). Rare = the old
-- one-size fight; Common is gentler, Mythic is a monster: faster surges,
-- tighter surge cycle, slower progress, shorter snap grace, longer limit.
local FIGHT_TIERS = {
	{ label = "Small fish", surge = 0.50, period = 1.15, progress = 1.15, snap = 0.55, limit = 10 },
	{ label = "Strong fish", surge = 0.62, period = 1.0, progress = 1.0, snap = 0.45, limit = 11 },
	{ label = "Fierce fish", surge = 0.72, period = 0.90, progress = 0.90, snap = 0.42, limit = 12 },
	{ label = "HUGE fish", surge = 0.82, period = 0.82, progress = 0.80, snap = 0.38, limit = 13 },
	{ label = "MONSTER fish", surge = 0.92, period = 0.75, progress = 0.72, snap = 0.32, limit = 14 },
}
-- Server rarity roll (zone x rod x luck x golden x sweet x big-shadow).
-- Rolled at the BITE so fight strength matches the fish; reel quality can
-- still upgrade/downgrade one tier in reelIn (50/28/50%: EV-checked vs
-- the old quality-weight table, PERFECT/Great within ~7%, Sloppy less
-- punishing because snap risk is now its real cost; see ECONOMY.md).
local function rollRarityIndex(entry, area)
	local st = statsOf(entry.data)
	local zone = ZONES[area] or ZONES.start
	local golden = os.clock() < goldenUntil
	local weights, totalWeight = {}, 0
	for i = 1, 5 do
		local w = zone.weights[i]
		if i == 2 then w = w * (1 + 0.08 * st.rod) * (1 + 0.06 * st.luck) end
		if i == 3 then w = w * (1 + 0.14 * st.rod) * (1 + 0.12 * st.luck) end
		if i == 4 then w = w * (1 + 0.20 * st.rod) * (1 + 0.18 * st.luck) end
		if i == 5 then w = w * (1 + 0.26 * st.rod) * (1 + 0.24 * st.luck) end
		if golden and i >= 3 then w = w * 1.6 end
		if entry.castSweet and i >= 3 then w = w * 1.3 end
		if entry.bigShadow and i >= 3 then w = w * 1.8 end
		weights[i] = w
		totalWeight = totalWeight + w
	end
	local roll = rng:NextNumber(0, totalWeight)
	local acc = 0
	for i = 1, 5 do
		acc = acc + weights[i]
		if roll <= acc then return i end
	end
	return 1
end

-- Round 3 NPC reactions: nearest rig within 34 studs cheers/shrugs briefly.
local function npcReact(pos, kind, big)
	if not pos then return end
	-- W2 timing: nearest reacts after a beat; big moments pull a second rig
	-- in a half-second later (staggered, not robotic unison).
	local sorted = {}
	for _, rig in ipairs(anim.npcs) do
		local dist = (rig.pos - pos).Magnitude
		if dist < 34 then table.insert(sorted, { rig = rig, dist = dist }) end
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
local function speciesCount(data)
	local n = 0
	for _ in pairs(data.collection) do n = n + 1 end
	return n
end
local function counterOf(entry, kind)
	local d = entry.data
	if kind == "caught" then return d.total
	elseif kind == "helper" then return d.helper
	elseif kind == "prestige" then return d.prestige
	elseif kind == "lifetime" then return d.lifetime
	elseif kind == "species" then return speciesCount(d)
	elseif kind == "level" then return d.level
	else return d.counters[kind] or 0 end
end
local function comboMultOf(entry)
	return 1 + math.min(entry.combo or 0, 50) * 0.02
end

local function nearestSpotPos(player, d, area)
	-- marker on a real glowing spot (nearest unlocked), not the zone centre
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local from = root and root.Position or SPAWN_POS
	local bestPos, bestDist = nil, math.huge
	for _, spot in ipairs(spots) do
		if (area == nil or spot.area == area) and (spot.area == "start" or d.unlocked[spot.area]) then
			local dx, dz = spot.pos.X - from.X, spot.pos.Z - from.Z
			local dist = dx * dx + dz * dz
			if dist < bestDist then bestDist, bestPos = dist, spot.pos end
		end
	end
	return bestPos or ZONE_CENTERS[area or "start"]
end
-- Next-goal HUD (always): cheapest meaningful buy ahead, with progress.
-- Areas outrank upgrades once close (they change the game); helper only
-- surfaces after Sunset so early goals stay bite-size.
local function nextGoalOf(d)
	local best = nil
	local function consider(name, cost, prio)
		if not cost then return end
		local score = cost / prio
		if not best or score < best.score then
			best = { name = name, cost = cost, score = score }
		end
	end
	for _, id in ipairs(UPGRADE_ORDER) do
		local c = upgradeCost(id, d.upgrades[id])
		if c then consider(UPGRADES[id].name .. " Lv" .. (d.upgrades[id] + 1), c, 1) end
	end
	if not d.unlocked.sunset then consider("Sunset Dock", AREAS.sunset.cost, 2.2)
	elseif not d.unlocked.deep then consider("Deep Sea Platform", AREAS.deep.cost, 2.2) end
	if d.unlocked.sunset then
		local hc = helperCost(d.helper)
		if hc then consider(d.helper > 0 and ("Deckhand Lv" .. (d.helper + 1)) or "Hire Deckhand", hc, 1.4) end
	end
	if not best then return "NEXT: Prestige / complete the 21-species collection" end
	if d.coins >= best.cost then
		return "NEXT: " .. best.name .. " - " .. best.cost .. "c READY (SHOP / gate)"
	end
	return "NEXT: " .. best.name .. " - " .. d.coins .. "/" .. best.cost .. "c"
end
local function objectiveOf(player, entry)
	local d = entry.data
	local st = statsOf(d)
	if entry.carry >= st.capacity then
		return "Basket full! Sell at the Fish Market (west)", SELL_POS
	end
	-- first-5-minutes chain: cast -> sell -> first upgrade, each taught once
	if d.total == 0 then
		return "Stand on a glowing spot - HOLD Left Mouse, release in the gold band", Vector3.new(10, 1.6, 12)
	end
	-- First buy inside ~60s: 2 fish (EV ~58c) usually cover the 35c rod;
	-- only send them for a 3rd when the basket cannot pay for it yet.
	if d.counters.soldCoins == 0 and entry.carry >= 2
		and d.coins + (entry.carryValue or 0) >= 35 then
		return "Sell at the Fish Market (west) - then buy Fishing Rod Lv1 (35c) in SHOP", SELL_POS
	end
	if d.counters.soldCoins == 0 and entry.carry >= 3 then
		return "Nice! Sell at the Fish Market (west, green pad)", SELL_POS
	end
	if d.counters.soldCoins == 0 then
		return "Catch " .. math.max(1, 2 - entry.carry) .. " more fish, sell, buy Rod Lv1 (35c)",
			nearestSpotPos(player, d, "start")
	end
	local upgradeSum = d.upgrades.rod + d.upgrades.basket + d.upgrades.luck + d.upgrades.speed + d.upgrades.value
	if d.counters.soldCoins > 0 and upgradeSum == 0 and d.coins >= 35 then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") -- Crew D: shop is a panel (buy has no distance gate); trail to the bait-shop building sent players walking for a UI click (logging parity)
		return "Open SHOP (right) - buy Fishing Rod Lv1 for 35 coins", root and root.Position or SPAWN_POS
	end
	if d.counters.soldCoins > 0 and upgradeSum == 0 then -- R7: sold, still short
		return "Sell a few more fish - first upgrade is 35 coins",
			nearestSpotPos(player, d, "start")
	end
	if not d.unlocked.sunset and d.coins >= AREAS.sunset.cost then
		return "Sunset Dock affordable! Hold E at its gate (or SHOP)", Vector3.new(0, 2, 66)
	end
	if d.unlocked.sunset and not d.unlocked.deep and d.coins >= AREAS.deep.cost then
		return "Deep Sea Platform affordable! Hold E at its gate (or SHOP)", Vector3.new(0, 2, 120)
	end
	if entry.carry > 0 and entry.carry >= st.capacity * 0.75 then
		return "Nearly full - sell at the Fish Market soon", SELL_POS
	end
	local best = d.unlocked.deep and "deep" or (d.unlocked.sunset and "sunset" or "start")
	if bonusArea ~= best and (bonusArea == "start" or d.unlocked[bonusArea]) then
		return "Bonus zone x2 at " .. ZONE_NAMES[bonusArea] .. " - fish there!", nearestSpotPos(player, d, bonusArea)
	end
	return "Fish at " .. ZONE_NAMES[best] .. " (glowing spots)", nearestSpotPos(player, d, best)
end

local sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local entry = playersData[player]
	if not entry then return end
	local d = entry.data
	local st = statsOf(d)
	local quest = QUESTS[d.questIdx]
	local objective, objectivePos = objectiveOf(player, entry)
	local achList = {}
	for id in pairs(d.achievements) do table.insert(achList, id) end
	-- Crew D: achievement progress (was LOCKED/DONE only, no x/goal --
	-- a first-session player could not tell 3/50 from 0/50). Order
	-- matches ACHIEVEMENTS / client ACHIEVEMENT_NAMES.
	local achProg = {}
	for i, def in ipairs(ACHIEVEMENTS) do
		achProg[i] = { math.min(counterOf(entry, def.kind), def.goal), def.goal }
	end
	local comboFrac = 0
	if entry.combo > 0 then
		comboFrac = math.clamp(1 - (os.clock() - entry.comboAt) / COMBO_WINDOW, 0, 1)
	end
	local today = utcDay()
	local nextMs = nextMilestoneOf(d)
	stateRemote:FireClient(player, {
		kind = "state",
		data = {
			coins = d.coins, level = d.level, xp = d.xp, xpNext = xpForLevel(d.level),
			carry = entry.carry, capacity = st.capacity, carryValue = entry.carryValue,
			upgrades = d.upgrades, unlocked = d.unlocked, total = d.total,
			working = entry.phase ~= "idle",
			workPos = entry.bobberPos and { x = entry.bobberPos.X, y = entry.bobberPos.Y, z = entry.bobberPos.Z } or nil,
			combo = entry.combo, comboMult = comboMultOf(entry), comboFrac = comboFrac,
			toolTier = rodTierOf(d), toolName = ROD_TIERS[rodTierOf(d)].name,
			quest = quest and { text = quest.text, prog = math.min(counterOf(entry, quest.kind), quest.goal),
				goal = quest.goal, reward = quest.reward, idx = d.questIdx } or nil,
			achievements = achList, achievementCount = #achList,
			achievementProgress = achProg,
			helper = d.helper, helperCost = helperCost(d.helper),
			prestige = d.prestige, prestigeMult = prestigeMultOf(d),
			prestigeLevel = PRESTIGE_LEVEL, prestigeNeed = PRESTIGE_LIFETIME,
			prestigeProgress = d.lifetime - (d.prestigeBase or 0),
			bonusArea = bonusArea, bonusMult = 2,
			goldenHour = os.clock() < goldenUntil,
			objective = objective,
			nextGoal = nextGoalOf(d),
			objectivePos = objectivePos and { x = objectivePos.X, y = objectivePos.Y, z = objectivePos.Z } or nil,
			lifetime = d.lifetime,
			collection = d.collection, collectionTotal = speciesCount(d),
			eventActive = os.clock() < goldenUntil, eventName = "Golden Hour",
			dailyCanClaim = d.dailyLastDay ~= today,
			dailyStreak = dailyNextStreak(d, today),
			dailyReward = dailyRewardForStreak(dailyNextStreak(d, today)),
			playSeconds = d.playSeconds,
			soundVolume = d.soundVolume, soundMuted = d.soundMuted,
			settings = d.settings,
			vehicle = VEH.stateFor and VEH.stateFor(player) or nil, -- round 5 skiff
			r6 = R6.stateFor and R6.stateFor(player) or nil, -- round 6 crew/contracts/season
			r8 = R8.stateFor and R8.stateFor(player) or nil, -- round 8 trophy summary
			nextMilestoneAt = nextMs and nextMs.at or nil,
			nextMilestoneReward = nextMs and nextMs.reward or nil,
		},
	})
end
	-- STATE-SAFETY v1: pcall the whole state build/send. One bad optional field
	-- (settings/coop/seasonal/workers/vehicle/...) used to error before
	-- FireClient, so the client sat on "Waiting for server" with no
	-- jobs forever. On failure send a minimal jobs/state payload
	-- (unless a full state landed in the last 30s, so a transient
	-- error never clobbers a good HUD); next broadcast self-heals.
	local fallbackNoted, lastOkAt = false, {}
	return function(player)
		local ok, err = pcall(impl, player)
		if ok then lastOkAt[player] = os.clock(); return end
		if not fallbackNoted then -- info once per session, never warn-spam
			fallbackNoted = true
			print("[state-safety] Fishing sendState fallback (once/session): " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				stateRemote:FireClient(player, { kind = "state", _minimal = true, data = { _minimal = true,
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

local function syncLeaderstats(player)
	local entry = playersData[player]
	if not entry then return end
	local stats = player:FindFirstChild("leaderstats")
	if not stats then return end
	local coins = stats:FindFirstChild("Coins")
	local level = stats:FindFirstChild("Level")
	local fish = stats:FindFirstChild("Fish")
	if coins then coins.Value = math.clamp(entry.data.coins, 0, 2000000000) end
	if level then level.Value = math.clamp(entry.data.level, 0, 2000000000) end
	if fish then fish.Value = math.clamp(entry.data.total, 0, 2000000000) end
end

local function rootOf(player)
	local character = player.Character
	if not character then return nil end
	return character:FindFirstChild("HumanoidRootPart")
end
local function areaUnlocked(data, area)
	if area == "start" then return true end
	return data.unlocked[area] == true
end

-- quests + achievements: check after any counter change; auto-claim chain
local function checkProgress(player)
	local entry = playersData[player]
	if not entry then return end
	local d = entry.data
	local changed = false
	while QUESTS[d.questIdx] and counterOf(entry, QUESTS[d.questIdx].kind) >= QUESTS[d.questIdx].goal do
		local q = QUESTS[d.questIdx]
		d.questIdx = d.questIdx + 1
		d.coins = d.coins + q.reward
		d.lifetime = d.lifetime + q.reward
		banner(player, "QUEST COMPLETE!", q.text .. "  +" .. q.reward .. " coins")
		toast(player, "Quest complete: " .. q.text .. " (+" .. q.reward .. ")")
		local root = rootOf(player)
		if root then fx(player, "complete", q.reward, root.Position + Vector3.new(0, 3, 0)) end
		changed = true
	end
	for _, def in ipairs(ACHIEVEMENTS) do
		if not d.achievements[def.id] and counterOf(entry, def.kind) >= def.goal then
			d.achievements[def.id] = true
			stateRemote:FireClient(player, { kind = "achievement", text = def.name })
			banner(player, "ACHIEVEMENT!", def.name) -- banner+burst; no duplicate toast
			changed = true
		end
	end
	if changed then syncLeaderstats(player) end
end


-- Round 5 retention payouts: coins + lifetime (like quest/level bonuses).
local function grantCoins(player, amount)
	local entry = playersData[player]
	if not entry or amount <= 0 then return end
	entry.data.coins = entry.data.coins + amount
	entry.data.lifetime = entry.data.lifetime + amount
	checkProgress(player)
	syncLeaderstats(player)
end
local function checkPlayMilestones(player)
	local entry = playersData[player]
	if not entry then return false end
	local d = entry.data
	local total, labels = 0, {}
	for _, m in ipairs(PLAY_MILESTONES) do
		local key = tostring(m.at)
		if d.playSeconds >= m.at and not d.playMilestones[key] then
			d.playMilestones[key] = true
			total = total + m.reward
			table.insert(labels, math.floor(m.at / 60) .. "m")
		end
	end
	if total <= 0 then return false end
	grantCoins(player, total)
	banner(player, "PLAYTIME REWARD", table.concat(labels, ", ") .. " played  +" .. total .. " coins")
	toast(player, "Playtime milestone: +" .. total .. " coins")
	saveData(player)
	return true
end
local function gainXp(player, amount)
	local entry = playersData[player]
	if not entry then return end
	local d = entry.data
	d.xp = d.xp + amount
	local leveled = false
	while d.xp >= xpForLevel(d.level) do
		d.xp = d.xp - xpForLevel(d.level)
		d.level = d.level + 1
		local bonus = 20 + 15 * d.level
		d.coins = d.coins + bonus
		d.lifetime = d.lifetime + bonus
		leveled = true
		stateRemote:FireClient(player, { kind = "levelup", level = d.level })
		banner(player, "LEVEL " .. d.level .. "!", "Bonus +" .. bonus .. " coins")
		toast(player, "Level " .. d.level .. "! Bonus +" .. bonus .. " coins")
		local root = rootOf(player)
		if root then fx(player, "levelup", bonus, root.Position + Vector3.new(0, 3, 0)) end
	end
	if leveled then syncLeaderstats(player) end
end

local function applyWalkSpeed(player)
	local entry = playersData[player]
	local character = player.Character
	if not entry or not character then return end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then humanoid.WalkSpeed = statsOf(entry.data).walkSpeed end
end


---------------------------------------------------------------- round 6
-- Co-op alpha (shared-world crew, NOT job instances: this map is already
-- one shared pier, so instancing would fight the kept layout),
-- daily/weekly contracts, seasonal framework. Crew state is runtime-only
-- (never persisted: no save corruption, leave = clean detach). Contracts
-- + seasonal points ARE persisted (whitelist-sanitized, prestige keeps).
do
	local function dataOf(player) local e = playersData[player]; return e and e.data or nil end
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
		syncLeaderstats(player)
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
		local day = utcDay()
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
			banner(player, "DAILY CONTRACT!", "Catch" .. " " .. CONFIG.contractDailyGoal
				.. " done")
			pay(player, CONFIG.contractDailyReward, "Daily contract:")
		end
		if c.weekly >= CONFIG.contractWeeklyGoal and not c.weeklyDone then
			c.weeklyDone = true
			banner(player, "WEEKLY CONTRACT!", "Catch" .. " " .. CONFIG.contractWeeklyGoal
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

	
---------------------------------------------------------------- R9 SPAWN DENSITY
-- Jan 1 (Bobby): physical START/job board + its hold-E prompt REMOVED
-- ("no reason to have a job board and a jobs tab -- just clutter").
-- Crew-D: TAKE A JOB button also removed; objective marker/trail
-- point at the glowing spot, never at a board. Hub space reclaimed.


do -- R9 iter2: foreground dock props in spawn frame (edges only)
	crate(-8.5, 0.95, -14, 2.5, 10); crate(8.5, 0.95, -14, 2.5, -10)
	barrel(-10.5, 1.5, -18); barrel(10.5, 1.5, -18, Color3.fromRGB(86, 160, 120))
end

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
			local p = part(folder, name, size, pos, color, mat, false, 0, rot)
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
		-- Summer Festival palette (recorded): coral / teal / cream / gold,
		-- muted to sit with the pier wood + teal shop, not neon verb colours.
		local CORAL = Color3.fromRGB(222, 110, 88)
		local TEAL = Color3.fromRGB(74, 158, 160)
		local GOLD2 = Color3.fromRGB(232, 184, 96)
		local LEAF = Color3.fromRGB(92, 150, 96)
		local palette = { CORAL, CREAM, TEAL, GOLD2 }
		-- festival sign first (uses the returned board for its billboard)
		local board = P("SeasonSignBoard", Vector3.new(9, 3.0, 0.45),
			Vector3.new(-10.5, 5.2, -25.5), Color3.fromRGB(96, 66, 40),
			Enum.Material.WoodPlanks, Vector3.new(0, 18, 0))
		if board then
			sign(board, "SUMMER FESTIVAL\nDerby + contracts: QUESTS panel",
				Color3.fromRGB(255, 226, 160), 0.4, 240, 2.6)
		end
		for _, sx in ipairs({ -1, 1 }) do
			C("SeasonSignPost", 4.4, 0.55, Vector3.new(-10.5 + sx * 3.2, 2.2, -25.8),
				WOOD_DARK, Enum.Material.Wood)
		end
		-- four festival poles flanking the spawn boardwalk
		for _, px in ipairs({ -7.5, 7.5 }) do
			for _, pz in ipairs({ -22, -8 }) do
				C("SeasonPole", 9, 0.55, Vector3.new(px, 4.5, pz), WOOD_DARK, Enum.Material.Wood)
				C("SeasonPoleBase", 0.8, 1.3, Vector3.new(px, 0.4, pz),
					Color3.fromRGB(120, 84, 52), Enum.Material.Wood)
				C("SeasonPoleWrap", 0.4, 0.78, Vector3.new(px, 7.6, pz),
					Color3.fromRGB(206, 182, 132), Enum.Material.Fabric)
				B("SeasonPoleFinial", Vector3.new(0.85, 0.85, 0.85),
					Vector3.new(px, 9.35, pz), GOLD2, Enum.Material.Wood)
			end
		end
		-- sagging pennant + paper-lantern strings across the boardwalk
		local function stringAcross(z)
			local prev = nil
			for i = 0, 8 do
				local x = -7.5 + i * (15 / 8)
				local y = 8.8 - math.sin(i / 8 * math.pi) * 1.25
				if prev then
					BM("SeasonString", prev, Vector3.new(x, y, z), 0.09,
						Color3.fromRGB(90, 70, 50), Enum.Material.Fabric)
				end
				prev = Vector3.new(x, y, z)
				if i > 0 and i < 8 then
					W("SeasonPennant", Vector3.new(1.05, 1.4, 0.14),
						Vector3.new(x, y - 0.78, z), palette[1 + (i % 4)],
						Enum.Material.Fabric, Vector3.new(0, 0, 180))
				end
				if i % 2 == 1 then
					B("SeasonLantern", Vector3.new(0.95, 1.15, 0.95),
						Vector3.new(x, y - 1.05, z), palette[1 + ((i + 1) % 4)],
						Enum.Material.Fabric)
					C("SeasonLanternCap", 0.22, 0.55, Vector3.new(x, y - 0.42, z),
						WOOD_DARK, Enum.Material.Wood)
				end
			end
		end
		stringAcross(-22); stringAcross(-15); stringAcross(-8)
		-- side strings pole to pole
		for _, px in ipairs({ -7.5, 7.5 }) do
			local prev = nil
			for i = 0, 6 do
				local z = -22 + i * (14 / 6)
				local y = 8.8 - math.sin(i / 6 * math.pi) * 1.1
				if prev then
					BM("SeasonStringSide", prev, Vector3.new(px, y, z), 0.09,
						Color3.fromRGB(90, 70, 50), Enum.Material.Fabric)
				end
				prev = Vector3.new(px, y, z)
				if i > 0 and i < 6 then
					W("SeasonPennantSide", Vector3.new(0.14, 1.3, 1.0),
						Vector3.new(px, y - 0.72, z), palette[1 + (i % 4)],
						Enum.Material.Fabric, Vector3.new(180, 0, 0))
				end
			end
		end
		-- two festival stalls (counter, striped canopy wedges, goods)
		for _, sx in ipairs({ -1, 1 }) do
			local cx, cz = sx * 11.5, -14.5
			P("SeasonStallCounter", Vector3.new(5.2, 2.2, 2.4),
				Vector3.new(cx, 1.35, cz), WOOD_LIGHT, Enum.Material.WoodPlanks)
			P("SeasonStallStripe", Vector3.new(5.35, 0.55, 2.55),
				Vector3.new(cx, 2.15, cz), sx < 0 and CORAL or TEAL, Enum.Material.Fabric)
			for _, dx in ipairs({ -2.4, 2.4 }) do
				for _, dz in ipairs({ -1.05, 1.05 }) do
					C("SeasonStallPost", 5.6, 0.42, Vector3.new(cx + dx, 2.8, cz + dz),
						WOOD_DARK, Enum.Material.Wood)
				end
			end
			for i = 0, 3 do
				W("SeasonStallCanopy", Vector3.new(1.55, 1.5, 3.6),
					Vector3.new(cx - 2.35 + i * 1.57, 6.15, cz),
					i % 2 == 0 and CREAM or (sx < 0 and CORAL or TEAL),
					Enum.Material.Fabric, Vector3.new(0, 0, i % 2 == 0 and 8 or -8))
			end
			for i = 0, 2 do
				B("SeasonStallGoods", Vector3.new(0.95, 0.8, 0.95),
					Vector3.new(cx - 1.6 + i * 1.6, 2.85, cz), palette[1 + (i % 4)],
					Enum.Material.SmoothPlastic)
				C("SeasonStallJar", 1.0, 0.72, Vector3.new(cx - 0.8 + i * 1.6, 2.95, cz + 0.75),
					Color3.fromRGB(190, 225, 235), Enum.Material.Glass)
			end
		end
		-- flower planters at the boardwalk corners
		for _, pp in ipairs({ { -6.2, -24 }, { 6.2, -24 }, { -6.2, -5.5 }, { 6.2, -5.5 } }) do
			P("SeasonPlanter", Vector3.new(2.6, 1.0, 1.3), Vector3.new(pp[1], 0.75, pp[2]),
				WOOD, Enum.Material.WoodPlanks)
			P("SeasonPlanterSoil", Vector3.new(2.4, 0.3, 1.1), Vector3.new(pp[1], 1.3, pp[2]),
				Color3.fromRGB(86, 62, 42), Enum.Material.Ground)
			for i = 0, 2 do
				B("SeasonPlanterLeaf", Vector3.new(0.85, 0.6, 0.85),
					Vector3.new(pp[1] - 0.8 + i * 0.8, 1.65, pp[2]), LEAF, Enum.Material.Grass)
				B("SeasonPlanterFlower", Vector3.new(0.5, 0.5, 0.5),
					Vector3.new(pp[1] - 0.8 + i * 0.8, 2.0, pp[2]),
					palette[1 + (i % 4)], Enum.Material.SmoothPlastic)
			end
		end
		-- paper lanterns under the pier arch + beach umbrellas on the sand
		for i = 0, 8 do
			local x = -11 + i * 2.75
			local y = 11.3 - math.sin(i / 8 * math.pi) * 1.1
			B("SeasonArchLantern", Vector3.new(1.05, 1.3, 1.05), Vector3.new(x, y - 1.2, 3),
				palette[1 + (i % 4)], Enum.Material.Fabric)
			C("SeasonArchLanternCap", 0.24, 0.6, Vector3.new(x, y - 0.48, 3),
				WOOD_DARK, Enum.Material.Wood)
		end
		for _, up in ipairs({ { -17, -10 }, { 18, -5 }, { -19, 3 } }) do
			C("SeasonUmbrellaPole", 6.4, 0.34, Vector3.new(up[1], 3.2, up[2]),
				WOOD_DARK, Enum.Material.Wood)
			for i = 0, 5 do
				local ang = i / 6 * math.pi * 2
				W("SeasonUmbrellaPanel", Vector3.new(2.7, 1.15, 1.7),
					Vector3.new(up[1] + math.cos(ang) * 1.55, 6.35, up[2] + math.sin(ang) * 1.55),
					i % 2 == 0 and CORAL or CREAM, Enum.Material.Fabric,
					Vector3.new(0, -math.deg(ang), 18))
			end
			B("SeasonUmbrellaFinial", Vector3.new(0.5, 0.5, 0.5),
				Vector3.new(up[1], 7.15, up[2]), GOLD2, Enum.Material.Wood)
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
-- Second-season decor (Winter Harbor, flag OFF), weather ambience
-- (visual only, flag OFF), day/night dusk cycle + NPC dusk schedule
-- (CONFIG, attribute can disable), trophy summary for the QUESTS
-- panel, detail waves x2 + trophy-wall frame. Map kept: every R8
-- part is non-collidable, no new PointLights, caps enforced.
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

	-- generic capped builder for R8 folders (non-collide, no shadow)
	local function makeKit(folder, cap)
		local n = 0
		local kit = {}
		local function room() n = n + 1 return n <= cap end
		function kit.count() return math.min(n, cap) end
		function kit.P(name, size, pos, color, mat, rot, transp)
			if not room() then return nil end
			local p = part(folder, name, size, pos, color, mat, false, transp or 0, rot)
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

	-- Winter Harbor palette: snow / ice blue / pine / cranberry / gold,
	-- muted against pier wood + teal shop (recorded in README).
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
		local board = k.P("Season2SignBoard", Vector3.new(9, 3.0, 0.45),
			Vector3.new(10.5, 5.2, -25.5), Color3.fromRGB(70, 88, 110),
			Enum.Material.WoodPlanks, Vector3.new(0, -18, 0))
		if board then
			sign(board, "WINTER HARBOR\nFrost lanterns + snowman by the market",
				Color3.fromRGB(220, 240, 255), 0.4, 240, 2.6)
		end
		for _, sx in ipairs({ -1, 1 }) do
			k.C("Season2SignPost", 4.4, 0.55, Vector3.new(10.5 + sx * 3.2, 2.2, -25.8),
				WOOD_DARK, Enum.Material.Wood)
			k.B("Season2SignSnow", Vector3.new(1.1, 0.5, 1.1),
				Vector3.new(10.5 + sx * 3.2, 4.55, -25.8), SNOW, Enum.Material.Snow)
		end
		-- frost poles + icicle/lantern strings across the boardwalk
		for _, px in ipairs({ -7.5, 7.5 }) do
			for _, pz in ipairs({ -22, -8 }) do
				k.C("Season2Pole", 9, 0.55, Vector3.new(px, 4.5, pz), WOOD_DARK, Enum.Material.Wood)
				k.C("Season2PoleBase", 0.8, 1.3, Vector3.new(px, 0.4, pz),
					Color3.fromRGB(96, 110, 128), Enum.Material.Slate)
				k.B("Season2PoleSnow", Vector3.new(1.5, 0.55, 1.5),
					Vector3.new(px, 9.15, pz), SNOW, Enum.Material.Snow)
				k.B("Season2PoleFinial", Vector3.new(0.7, 0.7, 0.7),
					Vector3.new(px, 9.7, pz), ICE, Enum.Material.Glass)
				-- wreath on each pole: pine ring of blobs + berries + bow
				for i = 0, 7 do
					local ang = i / 8 * math.pi * 2
					k.B("Season2Wreath", Vector3.new(0.62, 0.62, 0.5),
						Vector3.new(px + math.cos(ang) * 0.85, 6.4 + math.sin(ang) * 0.85, pz + 0.45),
						PINE8, Enum.Material.Grass)
					if i % 2 == 0 then
						k.B("Season2Berry", Vector3.new(0.3, 0.3, 0.3),
							Vector3.new(px + math.cos(ang) * 0.85, 6.4 + math.sin(ang) * 0.85, pz + 0.78),
							BERRY, Enum.Material.SmoothPlastic)
					end
				end
				k.W("Season2Bow", Vector3.new(0.9, 0.55, 0.2),
					Vector3.new(px, 5.35, pz + 0.55), BERRY, Enum.Material.Fabric,
					Vector3.new(0, 0, 180))
			end
		end
		local function frostString(z)
			local prev = nil
			for i = 0, 8 do
				local x = -7.5 + i * (15 / 8)
				local y = 8.8 - math.sin(i / 8 * math.pi) * 1.2
				if prev then
					k.BM("Season2String", prev, Vector3.new(x, y, z), 0.09,
						PINE8, Enum.Material.Grass)
				end
				prev = Vector3.new(x, y, z)
				if i > 0 and i < 8 then -- icicle: tapered wedge pointing down
					k.W("Season2Icicle", Vector3.new(0.34, 1.15, 0.34),
						Vector3.new(x, y - 0.62, z), ICE, Enum.Material.Glass,
						Vector3.new(0, 0, 180))
				end
				if i % 2 == 1 then
					k.B("Season2Lantern", Vector3.new(0.95, 1.15, 0.95),
						Vector3.new(x, y - 1.05, z), winterPal[1 + ((i + 1) % 4)],
						Enum.Material.Fabric)
					k.C("Season2LanternCap", 0.22, 0.55, Vector3.new(x, y - 0.42, z),
						WOOD_DARK, Enum.Material.Wood)
					k.B("Season2LanternSnow", Vector3.new(0.8, 0.3, 0.8),
						Vector3.new(x, y - 0.32, z), SNOW, Enum.Material.Snow)
				end
			end
		end
		frostString(-22); frostString(-15); frostString(-8)
		-- snow drifts + gift crates along the boardwalk edges
		for _, dp in ipairs({ { -6.4, -24.5 }, { 6.4, -24.5 }, { -6.4, -5.5 },
			{ 6.4, -5.5 }, { -9.5, -16 }, { 9.5, -16 } }) do
			k.B("Season2Drift", Vector3.new(3.4, 1.15, 2.2),
				Vector3.new(dp[1], 0.55, dp[2]), SNOW, Enum.Material.Snow)
			k.B("Season2DriftTop", Vector3.new(2.1, 0.8, 1.5),
				Vector3.new(dp[1] + 0.5, 1.05, dp[2]), SNOW, Enum.Material.Snow)
		end
		for i, gp in ipairs({ { -11.5, -20 }, { 11.5, -20 }, { -11.5, -10 } }) do
			local col = winterPal[1 + (i % 4)]
			k.P("Season2Gift", Vector3.new(1.7, 1.4, 1.7),
				Vector3.new(gp[1], 1.0, gp[2]), col, Enum.Material.Fabric,
				Vector3.new(0, i * 17, 0))
			k.P("Season2GiftRibbon", Vector3.new(1.78, 0.32, 0.4),
				Vector3.new(gp[1], 1.72, gp[2]), CREAM, Enum.Material.Fabric,
				Vector3.new(0, i * 17, 0))
			k.B("Season2GiftBow", Vector3.new(0.55, 0.4, 0.55),
				Vector3.new(gp[1], 1.95, gp[2]), GOLD8, Enum.Material.Fabric)
		end
		-- snowman angler by the market: scarf, carrot, stick arms, rod
		local mx, mz = -13.5, -6.5
		k.B("Season2SnowmanBase", Vector3.new(3.0, 2.4, 3.0), Vector3.new(mx, 1.1, mz), SNOW, Enum.Material.Snow)
		k.B("Season2SnowmanMid", Vector3.new(2.2, 1.9, 2.2), Vector3.new(mx, 3.0, mz), SNOW, Enum.Material.Snow)
		k.B("Season2SnowmanHead", Vector3.new(1.5, 1.4, 1.5), Vector3.new(mx, 4.55, mz), SNOW, Enum.Material.Snow)
		k.W("Season2Carrot", Vector3.new(0.34, 0.34, 1.1), Vector3.new(mx, 4.5, mz - 0.95),
			Color3.fromRGB(240, 130, 50), Enum.Material.SmoothPlastic, Vector3.new(0, 180, 0))
		for _, sx in ipairs({ -1, 1 }) do
			k.B("Season2CoalEye", Vector3.new(0.2, 0.2, 0.2),
				Vector3.new(mx + sx * 0.32, 4.85, mz - 0.68),
				Color3.fromRGB(30, 30, 36), Enum.Material.Slate)
			k.BM("Season2StickArm", Vector3.new(mx + sx * 1.0, 3.3, mz),
				Vector3.new(mx + sx * 2.6, 4.3, mz + 0.3), 0.16,
				Color3.fromRGB(96, 70, 44), Enum.Material.Wood)
		end
		k.C("Season2Scarf", 0.55, 1.75, Vector3.new(mx, 3.95, mz), BERRY, Enum.Material.Fabric)
		k.P("Season2ScarfTail", Vector3.new(0.55, 1.3, 0.18), Vector3.new(mx + 0.7, 3.2, mz - 0.85),
			BERRY, Enum.Material.Fabric, Vector3.new(8, 0, -10))
		k.C("Season2HatBrim", 0.18, 2.0, Vector3.new(mx, 5.3, mz),
			Color3.fromRGB(52, 62, 78), Enum.Material.Fabric)
		k.C("Season2HatTop", 1.1, 1.35, Vector3.new(mx, 5.9, mz),
			Color3.fromRGB(52, 62, 78), Enum.Material.Fabric)
		k.BM("Season2SnowRod", Vector3.new(mx + 2.4, 4.2, mz + 0.3),
			Vector3.new(mx + 5.2, 6.4, mz - 2.5), 0.13,
			Color3.fromRGB(90, 64, 40), Enum.Material.Wood)
		-- frost lanterns under the pier arch + ice discs on the sand
		for i = 0, 8 do
			local x = -11 + i * 2.75
			local y = 11.3 - math.sin(i / 8 * math.pi) * 1.1
			k.B("Season2ArchLantern", Vector3.new(1.05, 1.3, 1.05),
				Vector3.new(x, y - 1.2, 3), winterPal[1 + (i % 4)], Enum.Material.Fabric)
			k.W("Season2ArchIcicle", Vector3.new(0.3, 1.0, 0.3),
				Vector3.new(x + 1.3, y - 0.7, 3), ICE, Enum.Material.Glass,
				Vector3.new(0, 0, 180))
		end
		for _, ip in ipairs({ { -17, -10 }, { 18, -5 }, { -19, 3 } }) do
			k.C("Season2IceDisc", 0.22, 5.2, Vector3.new(ip[1], 0.35, ip[2]),
				ICE, Enum.Material.Glass, nil, 0.25)
			k.C("Season2IceRing", 0.3, 3.4, Vector3.new(ip[1], 0.42, ip[2]),
				SNOW, Enum.Material.Snow, nil, 0.35)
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

	-- Weather ambience (visual only, flag OFF): rain rings on the water
	-- + low mist banks. No gameplay effect, no lights, capped, 2Hz anim.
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
		for i = 1, 36 do -- rain rings scattered on both sides of Sunny Pier
			local side = i % 2 == 0 and 1 or -1
			local x = side * (19 + (i * 7.3) % 26)
			local z = -4 + (i * 11.7) % 62
			local ring = k.C("WeatherRainRing", 0.12, 2.2, Vector3.new(x, -2.15, z),
				Color3.fromRGB(210, 235, 250), Enum.Material.Glass, nil, 0.45)
			if ring then
				table.insert(weatherParts,
					{ p = ring, kind = "ring", ph = i * 0.37, x = x, z = z })
			end
		end
		for i = 1, 14 do -- mist banks drifting over the water / boardwalk
			local x = -30 + (i * 13.1) % 62
			local z = -18 + (i * 17.3) % 90
			local mist = k.B("WeatherMist", Vector3.new(13, 2.6, 7),
				Vector3.new(x, 0.6, z), Color3.fromRGB(226, 236, 244),
				Enum.Material.SmoothPlastic, 0.72)
			if mist then
				table.insert(weatherParts,
					{ p = mist, kind = "mist", ph = i * 0.61, x = x, z = z })
			end
		end
		for i = 1, 24 do -- fine rain streaks over the boardwalk (static slant)
			local x = -14 + (i * 5.7) % 29
			local z = -26 + (i * 7.9) % 34
			local drop = k.BM("WeatherRainStreak", Vector3.new(x, 9.5, z),
				Vector3.new(x - 0.7, 6.8, z), 0.05,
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

	-- Detail waves x2 + trophy-wall frame (always on, non-collidable).
	-- W1 spawn/market: trophy frame on the bait-shop west wall (client
	-- mounts your species/achievement trophies inside it), tide gauge,
	-- rope coils, bench + tackle. W2 hero spots: cast-distance buoys,
	-- compass rose on Deep, sunset bench + lantern garland.
	do
		local k = makeKit(world, 400)
		for _, pz in ipairs({ -33.5, -16.5 }) do
			k.C("R8TrophyPost", 9.5, 0.62, Vector3.new(14.7, 4.75, pz), WOOD_DARK, Enum.Material.Wood)
			k.B("R8TrophyFinial", Vector3.new(0.8, 0.8, 0.8), Vector3.new(14.7, 9.85, pz),
				GOLD8, Enum.Material.Metal)
		end
		k.BM("R8TrophyBeam", Vector3.new(14.7, 9.4, -33.5), Vector3.new(14.7, 9.4, -16.5),
			0.55, WOOD_DARK, Enum.Material.Wood)
		for i = 0, 6 do -- garland bulbs along the trophy beam (neon, no light)
			k.B("R8TrophyBulb", Vector3.new(0.5, 0.62, 0.5),
				Vector3.new(14.7, 8.85 - math.sin(i / 6 * math.pi) * 0.35, -32.5 + i * 2.55),
				Color3.fromRGB(255, 214, 130), Enum.Material.Neon)
		end
		local tboard = k.P("R8TrophySign", Vector3.new(0.4, 1.7, 8.5),
			Vector3.new(14.7, 10.6, -25), Color3.fromRGB(96, 66, 40),
			Enum.Material.WoodPlanks)
		if tboard then
			sign(tboard, "TROPHY WALL\nyour species + achievements mount here",
				Color3.fromRGB(255, 226, 160), 0.3, 230, 2.2)
		end
		-- tide gauge post by the market steps: striped marks + float ball
		k.C("R8TidePost", 7.5, 0.5, Vector3.new(-24.5, 1.2, -6), WOOD_DARK, Enum.Material.Wood)
		for i = 0, 5 do
			k.C("R8TideMark", 0.34, 0.72, Vector3.new(-24.5, -0.6 + i * 1.05, -6),
				i % 2 == 0 and CREAM or BERRY, Enum.Material.SmoothPlastic)
		end
		k.B("R8TideFloat", Vector3.new(0.85, 0.85, 0.85), Vector3.new(-23.6, -1.7, -6),
			Color3.fromRGB(240, 120, 60), Enum.Material.SmoothPlastic)
		-- rope coils + bench + tackle by spawn
		for _, rp in ipairs({ { -8.5, -19 }, { 8.5, -12 } }) do
			for i = 0, 2 do
				k.C("R8RopeCoil", 0.34, 1.9 - i * 0.42, Vector3.new(rp[1], 0.45 + i * 0.32, rp[2]),
					Color3.fromRGB(196, 170, 120), Enum.Material.Fabric)
			end
		end
		k.P("R8BenchSeat", Vector3.new(5.2, 0.4, 1.6), Vector3.new(-9.5, 1.55, -27.5),
			WOOD_LIGHT, Enum.Material.WoodPlanks)
		k.P("R8BenchBack", Vector3.new(5.2, 1.5, 0.32), Vector3.new(-9.5, 2.6, -28.25),
			WOOD, Enum.Material.WoodPlanks, Vector3.new(-10, 0, 0))
		for _, sx in ipairs({ -1, 1 }) do
			k.P("R8BenchLeg", Vector3.new(0.45, 1.4, 1.4), Vector3.new(-9.5 + sx * 2.2, 0.75, -27.5),
				WOOD_DARK, Enum.Material.Wood)
		end
		k.P("R8TackleBox", Vector3.new(1.7, 0.95, 1.05), Vector3.new(-8.2, 2.25, -27.5),
			Color3.fromRGB(74, 158, 160), Enum.Material.SmoothPlastic, Vector3.new(0, 14, 0))
		k.BM("R8TackleHandle", Vector3.new(-8.7, 2.95, -27.5), Vector3.new(-7.7, 2.95, -27.5),
			0.14, WOOD_DARK, Enum.Material.Wood)
		-- W2: cast-distance marker buoys east of Sunny (read the sweet band)
		for i, bz in ipairs({ 14, 24, 34, 44 }) do
			k.B("R8DistBuoy", Vector3.new(1.5, 1.7, 1.5), Vector3.new(27, -1.9, bz),
				i % 2 == 0 and GOLD8 or Color3.fromRGB(240, 120, 60), Enum.Material.SmoothPlastic)
			k.C("R8DistBuoyBand", 0.4, 1.62, Vector3.new(27, -1.55, bz), CREAM, Enum.Material.Fabric)
			k.C("R8DistBuoyPost", 1.6, 0.3, Vector3.new(27, -0.35, bz), WOOD_DARK, Enum.Material.Wood)
			k.B("R8DistBuoyTop", Vector3.new(0.55, 0.55, 0.55), Vector3.new(27, 0.65, bz),
				ICE, Enum.Material.Neon)
		end
		-- compass rose inlay on the Deep platform + sunset bench
		for i = 0, 7 do
			local ang = i / 8 * math.pi * 2
			k.W("R8CompassPoint", Vector3.new(1.1, 0.22, 3.4),
				Vector3.new(math.cos(ang) * 3.1, 1.32, 147 + math.sin(ang) * 3.1),
				i % 2 == 0 and GOLD8 or ICE, Enum.Material.SmoothPlastic,
				Vector3.new(0, -math.deg(ang) + 90, 0))
		end
		k.C("R8CompassHub", 0.3, 1.7, Vector3.new(0, 1.36, 147), BERRY, Enum.Material.Metal)
		k.P("R8SunsetBench", Vector3.new(5.2, 0.4, 1.6), Vector3.new(-13.5, 2.1, 93),
			WOOD_LIGHT, Enum.Material.WoodPlanks, Vector3.new(0, 90, 0))
		k.P("R8SunsetBenchBack", Vector3.new(0.32, 1.5, 5.2), Vector3.new(-14.25, 3.15, 93),
			WOOD, Enum.Material.WoodPlanks, Vector3.new(0, 0, 10))
		for _, sz in ipairs({ -1, 1 }) do
			k.P("R8SunsetBenchLeg", Vector3.new(1.4, 1.4, 0.45), Vector3.new(-13.5, 1.3, 93 + sz * 2.2),
				WOOD_DARK, Enum.Material.Wood)
		end
		R8.detailCount = k.count()
	end

	-- Trophy summary from save data (economy-safe: read-only counts).
	function R8.stateFor(player)
		local entry = playersData[player]
		if not entry then return nil end
		local d = entry.data
		local species, ach = 0, 0
		for _ in pairs(d.collection) do species = species + 1 end
		for _ in pairs(d.achievements) do ach = ach + 1 end
		return {
			trophySpecies = species, trophySpeciesTotal = SPECIES_TOTAL,
			trophyAch = ach, trophyAchTotal = #ACHIEVEMENTS,
			trophyMythic = d.counters.mythic or 0,
			trophyLegendary = d.counters.legendary or 0,
			trophyPrestige = d.prestige or 0, trophyTotal = d.total or 0,
			dayPhase = R8.dayPhase or "golden",
		}
	end

	-- Day/night: slow golden -> dusk -> night -> golden cycle around the
	-- shipped golden-hour look. Readability floor: ambient/brightness
	-- never drop to true night; existing pier lamps brighten instead
	-- (no new PointLights). Golden Hour event owns lighting while live.
	local BASE = { clock = 15.6, amb = Color3.fromRGB(142, 136, 122),
		out = Color3.fromRGB(152, 160, 152), fog = Color3.fromRGB(190, 224, 242),
		bright = 2.3, lamp = 1.7 }
	local DUSK = { amb = Color3.fromRGB(122, 116, 140),
		out = Color3.fromRGB(134, 126, 152), fog = Color3.fromRGB(196, 150, 150),
		bright = 2.05, lamp = 2.2 }
	local lamps = {}
	for _, obj in ipairs(world:GetDescendants()) do
		if obj:IsA("PointLight") then table.insert(lamps, obj) end
	end
	R8.lampCount = #lamps
	local function lerpCol(a, b, t)
		return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t,
			a.B + (b.B - a.B) * t)
	end
	-- NPC dusk schedule: small authored shifts toward lamps/benches.
	local DUSK_SHIFT = {
		["Marta the Fishmonger"] = Vector3.new(0, 0, 1.6),
		["Bait Keeper Bea"] = Vector3.new(0, 0, 1.2),
		["Dockhand Doss"] = Vector3.new(-1.2, 0, 0),
		["Old Salty Pete"] = Vector3.new(0, 0, -1.6),
		["Little Fisher Finn"] = Vector3.new(1.6, 0, 2.2),
		["Sunset Sue"] = Vector3.new(0, 0, -2.0),
		["Captain Deep"] = Vector3.new(-1.6, 0, 0),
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
		local k = (math.sin(t * math.pi * 2 - math.pi / 2) + 1) / 2 -- 0 golden, 1 night
		R8.dayK = k
		R8.dayPhase = k < 0.35 and "golden" or k < 0.75 and "dusk" or "night"
		applySchedule(k >= 0.35)
		if now < goldenUntil then return end -- event owns the sky
		Lighting.ClockTime = 15.6 + k * 2.0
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
							local d = 1.2 + ph * 3.4
							e.p.Size = Vector3.new(0.12, d, d)
							e.p.Transparency = 0.25 + ph * 0.6
						else
							e.p.CFrame = CFrame.new(
								e.x + math.sin(now * 0.11 + e.ph) * 3.2, 0.6, e.z)
						end
					end
				end
			end
		end
	end)
end

---------------------------------------------------------------- rod tool
local function buildRod(player)
	local entry = playersData[player]
	if not entry then return end
	local tier = rodTierOf(entry.data)
	local def = ROD_TIERS[tier]
	-- destroy any existing rod
	for _, container in ipairs({ player:FindFirstChild("Backpack"), player.Character }) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and child.Name == "Fishing Rod" then child:Destroy() end
			end
		end
	end
	local tool = Instance.new("Tool")
	tool.Name = "Fishing Rod"
	tool.ToolTip = def.name
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	-- Grip orients the tool in hand (built CFrames are Handle-relative only):
	-- pitch tip up-forward, hand at the grip point above the butt
	tool.Grip = CFrame.Angles(math.rad(30), 0, 0) * CFrame.new(0, 0, 0.51)
	-- rod built along a forward/up diagonal in tool space; Handle at origin.
	-- Segment endpoints (butt -> tip):
	local pts = {
		Vector3.new(0, -0.55, 0.85), Vector3.new(0, 0, 0), Vector3.new(0, 0.95, -1.7),
		Vector3.new(0, 1.95, -3.3), Vector3.new(0, 2.8, -4.8), Vector3.new(0, 3.45, -6.1),
	}
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.34, 0.34, 1.5)
	handle.CFrame = CFrame.lookAt((pts[1] + pts[2]) / 2, pts[2])
	handle.Color = def.grip
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.CastShadow = false
	handle.Massless = true
	handle.Parent = tool
	local function toolPart(name, size, cf, color, material, shape)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
		if shape then p.Shape = shape end
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Massless = true
		p.Anchored = false
		p.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	local function rodBeam(name, a, b, thick, color, material)
		local mid = (a + b) / 2
		local len = (b - a).Magnitude
		return toolPart(name, Vector3.new(thick, thick, len), CFrame.lookAt(mid, b), color, material)
	end
	rodBeam("Butt", pts[1], pts[2], 0.3, def.grip)
	ball(tool, "ButtCap", Vector3.new(0.45, 0.45, 0.45), pts[1], def.accent, Enum.Material.Metal, false).Anchored = false
	-- blank segments taper toward the tip
	local thicknesses = { 0.26, 0.21, 0.16, 0.12 }
	for i = 2, 5 do
		rodBeam("RodBlank" .. i, pts[i], pts[i + 1], thicknesses[i - 1], def.blank, def.mat)
	end
	-- guides (small rings under the blank)
	for i = 3, 6 do
		local guidePos = pts[i] + Vector3.new(0, -0.24, 0)
		local guideDir = (pts[math.min(i + 1, 6)] - pts[i - 1]).Unit
		local g = toolPart("Guide" .. i, Vector3.new(0.1, 0.42 - (i - 3) * 0.06, 0.42 - (i - 3) * 0.06),
			CFrame.lookAt(guidePos, guidePos + guideDir) * CFrame.Angles(0, math.pi / 2, 0),
			def.accent, Enum.Material.Metal, Enum.PartType.Cylinder) -- ring axis along rod
		g.Transparency = 0.1
	end
	-- reel: body, spool, crank arm + knob (right side of the grip)
	toolPart("ReelBody", Vector3.new(0.34, 0.85, 0.95), CFrame.new(0.32, -0.42, -0.55), def.accent, Enum.Material.Metal)
	toolPart("ReelSpool", Vector3.new(0.5, 0.62, 0.62),
		CFrame.new(0.55, -0.42, -0.55), -- spool axis X, out the side of the rod
		Color3.fromRGB(235, 240, 245), Enum.Material.Metal, Enum.PartType.Cylinder)
	rodBeam("ReelCrank", Vector3.new(0.72, -0.42, -0.55), Vector3.new(0.85, -0.95, -0.2), 0.13, def.accent, Enum.Material.Metal)
	local knob = toolPart("ReelKnob", Vector3.new(0.34, 0.34, 0.34), CFrame.new(0.88, -1.05, -0.14),
		def.grip, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	for i = 0, 3 do -- grip wrap rings
		local gp = pts[1]:Lerp(pts[2], 0.25 + i * 0.2)
		toolPart("GripWrap", Vector3.new(0.44, 0.44, 0.16),
			CFrame.lookAt(gp, pts[2]), def.accent, Enum.Material.Leather)
	end
	for i = 3, 5 do -- accent bands at blank joints
		toolPart("JointBand", Vector3.new(0.4, 0.4, 0.3),
			CFrame.lookAt(pts[i], pts[i + 1]), def.accent, Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	for i = 0, 2 do -- spool line wraps
		toolPart("SpoolWrap", Vector3.new(0.56, 0.5 - i * 0.07, 0.5 - i * 0.07),
			CFrame.new(0.55, -0.42, -0.55), Color3.fromRGB(190, 225, 245), Enum.Material.Fabric, Enum.PartType.Cylinder)
	end
	-- line from tip with a dangling lure
	local tip = toolPart("Tip", Vector3.new(0.3, 0.3, 0.3), CFrame.new(pts[6]), def.accent, Enum.Material.Neon, Enum.PartType.Ball)
	rodBeam("Line", pts[6], pts[6] + Vector3.new(0, -2.3, -0.55), 0.045, Color3.fromRGB(240, 245, 250))
	toolPart("Lure", Vector3.new(0.34, 0.5, 0.34), CFrame.new(pts[6] + Vector3.new(0, -2.55, -0.6)),
		Color3.fromRGB(255, 90, 70), Enum.Material.Neon, Enum.PartType.Ball)
	toolPart("LureFeather", Vector3.new(0.12, 0.85, 0.4),
		CFrame.new(pts[6] + Vector3.new(0, -3.05, -0.6)) * CFrame.Angles(math.rad(24), 0, 0),
		def.accent, Enum.Material.Fabric)
	-- Crew-C rod detail: bail arm, drag knob, hook, thread wraps.
	rodBeam("ReelBail", Vector3.new(0.82, -0.18, -0.55), Vector3.new(0.82, -0.42, -0.95), 0.07, def.accent, Enum.Material.Metal)
	rodBeam("ReelBail2", Vector3.new(0.82, -0.42, -0.95), Vector3.new(0.55, -0.66, -0.95), 0.07, def.accent, Enum.Material.Metal)
	toolPart("DragKnob", Vector3.new(0.3, 0.42, 0.42), CFrame.new(0.86, -0.42, -0.55), def.grip, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	rodBeam("HookShank", pts[6] + Vector3.new(0, -2.75, -0.6), pts[6] + Vector3.new(0, -3.25, -0.6), 0.06, Color3.fromRGB(200, 208, 218), Enum.Material.Metal)
	rodBeam("HookBend", pts[6] + Vector3.new(0, -3.25, -0.6), pts[6] + Vector3.new(0.22, -3.05, -0.6), 0.06, Color3.fromRGB(200, 208, 218), Enum.Material.Metal)
	for i = 3, 6 do
		local wp = pts[i] + Vector3.new(0, -0.1, 0)
		toolPart("ThreadWrap", Vector3.new(0.3, 0.3, 0.22),
			CFrame.lookAt(wp, pts[math.min(i + 1, 6)]), def.accent, Enum.Material.Fabric, Enum.PartType.Cylinder)
	end
	toolPart("LureEye", Vector3.new(0.16, 0.16, 0.16),
		CFrame.new(pts[6] + Vector3.new(0.14, -2.45, -0.72)),
		Color3.fromRGB(20, 26, 36), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	if tier >= 5 then
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(150, 255, 225)
		light.Brightness = 0.9
		light.Range = 9
		light.Parent = tip
	elseif tier >= 4 then
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 215, 120)
		light.Brightness = 0.55
		light.Range = 7
		light.Parent = tip
	end
	-- fix the butt cap weld (ball() made a world part; re-weld it into the tool)
	for _, child in ipairs(tool:GetChildren()) do
		if child.Name == "ButtCap" and child:IsA("BasePart") then
			child.CanCollide = false
			child.CanQuery = false
			child.CanTouch = false
			child.CastShadow = false
			child.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = child
			weld.Parent = child
		end
	end
	-- force re-equip if unequipped (hotbar/backpack toggle, physics drop)
	tool.Unequipped:Connect(function()
		task.spawn(function()
			task.wait(0.1)
			local bp = player:FindFirstChild("Backpack")
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if bp and tool.Parent == bp and hum and hum.Health > 0
				and playersData[player] == entry then
				pcall(function() hum:EquipTool(tool) end)
			end
		end)
	end)
	local backpack = player:FindFirstChild("Backpack")
	if backpack then tool.Parent = backpack end
	local character = player.Character
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local ok = pcall(function() humanoid:EquipTool(tool) end)
			if not ok and backpack then tool.Parent = backpack end
		end
	end
	if not tool.Parent then tool:Destroy() end -- no backpack/character: no orphan
end

---------------------------------------------------------------- helper deckhand NPC
local helperSlots = { Vector3.new(-12.4, 0.6, 44.5), Vector3.new(12.4, 0.6, 19.5), Vector3.new(-15.2, 0.6, 88),
	Vector3.new(15.2, 0.6, 110.5), Vector3.new(-20.6, 0.8, 152), Vector3.new(20.6, 0.8, 137.5) }
local helperSlotUsed = {}
local helperOverflow = 0
local helperRigCount = 0 -- W4 global cap counter (SERVER_GUIDANCE.maxHelperRigs)
local function dropHelperNpc(entry)
	if entry and entry.helperNpc then
		if entry.helperNpc.slot then helperSlotUsed[entry.helperNpc.slot] = nil end
		for i, rig in ipairs(anim.npcs) do
			if rig == entry.helperNpc then table.remove(anim.npcs, i) break end
		end
		entry.helperNpc.model:Destroy()
		entry.helperNpc = nil
		helperRigCount = math.max(0, helperRigCount - 1)
	end
end
local function refreshHelperNpc(player)
	local entry = playersData[player]
	if not entry then return end
	if entry.data.helper <= 0 then
		dropHelperNpc(entry)
		return
	end
	if entry.helperNpc then
		if entry.helperNpc.nameLabel then
			entry.helperNpc.nameLabel.Text = "Deckhand Lv" .. entry.data.helper
		end
		return
	end
	if helperRigCount >= SERVER_GUIDANCE.maxHelperRigs then
		entry.helperRigCapped = true -- income continues; ambient loop retries
		return
	end
	entry.helperRigCapped = nil
	-- W2 scaling cap: 6 authored slots; overflow shares round-robin WITHOUT
	-- marking the slot used (a leaver must not free someone else's slot).
	local slotIdx = nil
	for i = 1, #helperSlots do
		if not helperSlotUsed[i] then slotIdx = i break end
	end
	local shared = false
	if not slotIdx then
		helperOverflow = helperOverflow + 1
		slotIdx = 1 + (helperOverflow % #helperSlots)
		shared = true
	end
	if not shared then helperSlotUsed[slotIdx] = true end
	local slot = helperSlots[slotIdx]
	if shared then -- W3: overflow rigs ring-offset, never stacked in one spot
		slot = slot + Vector3.new(((helperOverflow % 3) - 1) * 2.4, 0, (math.floor(helperOverflow / 3) % 2) * 2.4 - 1.2)
	end
	local yaw = (slot.X < 0) and 90 or -90
	local rig = makeNPC("Deckhand Lv" .. entry.data.helper, slot, yaw,
		Color3.fromRGB(255, 140, 40), Color3.fromRGB(60, 74, 96), Color3.fromRGB(232, 186, 150),
		Color3.fromRGB(250, 220, 120), "bandana")
	-- hi-vis crew vest so YOUR deckhand reads at a glance among pier NPCs
	-- (front/back reflective bands ride the rig base CFrames, no prompt)
	do
		local vestCf = CFrame.new(slot) * CFrame.Angles(0, rig.yaw, 0)
		for _, zo in ipairs({ -0.58, 0.58 }) do
			local band = part(rig.model, "DeckhandVestBand", Vector3.new(1.96, 0.42, 0.14),
				(vestCf * CFrame.new(0, 3.15, zo)).Position,
				Color3.fromRGB(255, 235, 90), Enum.Material.Neon, false)
			band.CFrame = vestCf * CFrame.new(0, 3.15, zo)
			rig.base[band] = band.CFrame
		end
	end
	-- Crew-D: catch bucket + fish at the deckhand's feet (static deck
	-- prop, not in rig.base, so it doesn't bob with the rig)
	do
		local bx = slot + Vector3.new(slot.X < 0 and 1.8 or -1.8, 0, 1.6)
		part(rig.model, "DeckhandBucket", Vector3.new(1.5, 1.6, 1.5),
			bx + Vector3.new(0, 0.8, 0), Color3.fromRGB(38, 150, 170), Enum.Material.Metal, false)
		part(rig.model, "DeckhandBucketRim", Vector3.new(1.7, 0.28, 1.7),
			bx + Vector3.new(0, 1.65, 0), Color3.fromRGB(240, 170, 60), Enum.Material.Metal, false)
		local f = part(rig.model, "DeckhandCatch", Vector3.new(0.45, 0.5, 2.0),
			bx + Vector3.new(0.2, 1.95, 0), Color3.fromRGB(170, 215, 235), Enum.Material.SmoothPlastic, false)
		f.CFrame = CFrame.new(bx + Vector3.new(0.2, 1.95, 0)) * CFrame.Angles(math.rad(-24), math.rad(20), 0)
	end
	rig.role = "fish"
	rig.isHelper = true
	rig.slot = (not shared) and slotIdx or nil
	local fwd = Vector3.new(-math.sin(rig.yaw), 0, -math.cos(rig.yaw))
	npcRod(rig, slot + fwd * 11 + Vector3.new(0, -2.7, 0))
	entry.helperNpc = rig
	helperRigCount = helperRigCount + 1
	table.insert(anim.npcs, rig)
end

---------------------------------------------------------------- splash / ripple / fish visual
local function splash(pos, big)
	local anchor = part(Workspace, "SplashAnchor", Vector3.new(0.4, 0.4, 0.4), pos,
		Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, false, 1)
	anchor.CanQuery = false
	local att = Instance.new("Attachment")
	att.Parent = anchor
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.fromRGB(210, 240, 255))
	pe.Size = NumberSequence.new(big and 0.55 or 0.4)
	pe.Lifetime = NumberRange.new(0.35, 0.7)
	pe.Rate = 0
	pe.Speed = NumberRange.new(big and 9 or 6, big and 14 or 9)
	pe.SpreadAngle = Vector2.new(38, 38)
	pe.Acceleration = Vector3.new(0, -32, 0)
	pe.Parent = att
	pe:Emit(big and 26 or 14)
	task.delay(1.5, function() anchor:Destroy() end)
	-- expanding ripple rings
	for i = 1, 3 do
		task.spawn(function()
			task.wait((i - 1) * 0.2)
			local ring = cyl(Workspace, "Ripple", 0.14, 1.6, Vector3.new(pos.X, -2.12, pos.Z),
				Color3.fromRGB(235, 248, 255), Enum.Material.SmoothPlastic, false)
			ring.Transparency = 0.3
			ring.CanQuery = false
			local start = os.clock()
			while os.clock() - start < 1.15 do
				local t = (os.clock() - start) / 1.15
				local d = 1.6 + t * (big and 7.5 or 5)
				ring.Size = Vector3.new(0.14, d, d)
				ring.Transparency = 0.3 + t * 0.65
				task.wait(0.05)
			end
			ring:Destroy()
		end)
	end
end

local activeFishVisuals = 0
-- Detailed catch model: belly, gill stripe, forked tail, dorsal + pectoral
-- fins, scale speckle, eye highlights; species silhouettes (eel long, ray
-- flat-wide, marlin bill, koi whiskers, whale-shark spots). Parts ride an
-- offset list so the arc + flop animation moves the whole fish.
local function fishVisual(player, fromPos, rarity, speciesName)
	if activeFishVisuals >= 6 then return end
	local root = rootOf(player)
	if not root then return end
	activeFishVisuals = activeFishVisuals + 1
	local s = rarity.size
	local color = SPECIES_COLOR[speciesName] or rarity.color
	local belly = Color3.new(math.min(1, color.R * 0.45 + 0.5), math.min(1, color.G * 0.45 + 0.5), math.min(1, color.B * 0.45 + 0.52))
	local isEel = string.find(speciesName, "Eel") ~= nil
	local isRay = string.find(speciesName, "Ray") ~= nil
	local isMarlin = string.find(speciesName, "Marlin") ~= nil
	local isKoi = string.find(speciesName, "Koi") ~= nil
	local bodyW, bodyH, bodyL = 0.75 * s, 0.95 * s, 2.3 * s
	if isEel then bodyW, bodyH, bodyL = 0.5 * s, 0.55 * s, 3.6 * s end
	if isRay then bodyW, bodyH, bodyL = 2.9 * s, 0.32 * s, 2.2 * s end
	local model = Instance.new("Model")
	model.Name = "CaughtFish"
	model.Parent = Workspace
	local extras = {} -- {p, off, wag} wag = tail-wiggle amount
	local function fp(name, size, off, col, mat, shape, wag, rot)
		local p
		if shape == "wedge" then
			p = wedge(model, name, size, fromPos, col, mat or Enum.Material.SmoothPlastic, false)
		elseif shape == "ball" then
			p = ball(model, name, size, fromPos, col, mat or Enum.Material.SmoothPlastic, false)
		else
			p = part(model, name, size, fromPos, col, mat or Enum.Material.SmoothPlastic, false)
		end
		p.CanQuery = false
		table.insert(extras, { p = p, off = off, wag = wag or 0, rot = rot })
		return p
	end
	local body = fp("FishBody", Vector3.new(bodyW, bodyH, bodyL), Vector3.new(0, 0, 0), color, nil, "ball")
	fp("FishBelly", Vector3.new(bodyW * 0.82, bodyH * 0.62, bodyL * 0.86), Vector3.new(0, -bodyH * 0.3, bodyL * 0.04), belly, nil, "ball")
	fp("FishGill", Vector3.new(bodyW * 1.04, bodyH * 0.9, 0.16 * s), Vector3.new(0, 0, -bodyL * 0.3), rarity.color, nil, "ball")
	-- forked tail: two angled wedges
	fp("FishTailTop", Vector3.new(0.2 * s, 0.85 * s, 0.95 * s), Vector3.new(0, 0.34 * s, bodyL * 0.62), color, nil, "wedge", 1, Vector3.new(-32, 0, 0))
	fp("FishTailBot", Vector3.new(0.2 * s, 0.85 * s, 0.95 * s), Vector3.new(0, -0.34 * s, bodyL * 0.62), color, nil, "wedge", 1, Vector3.new(32, 0, 0))
	fp("FishFin", Vector3.new(0.16 * s, 0.8 * s, 1.0 * s), Vector3.new(0, bodyH * 0.62, bodyL * 0.05), rarity.color, nil, "wedge")
	for _, side in ipairs({ -1, 1 }) do
		fp("FishPecFin", Vector3.new(0.75 * s, 0.14 * s, 0.62 * s),
			Vector3.new(side * bodyW * 0.72, -bodyH * 0.22, -bodyL * 0.18), rarity.color, nil, "wedge", 0.4,
			Vector3.new(0, side * 28, side * -24))
		fp("FishEye", Vector3.new(0.21 * s, 0.21 * s, 0.21 * s),
			Vector3.new(side * bodyW * 0.42, bodyH * 0.2, -bodyL * 0.4), Color3.fromRGB(22, 22, 30), nil, "ball")
		fp("FishEyeGlint", Vector3.new(0.08 * s, 0.08 * s, 0.08 * s),
			Vector3.new(side * bodyW * 0.5, bodyH * 0.28, -bodyL * 0.44), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, "ball")
	end
	-- Crew-C fish texture: lateral stripe, pattern patches, fin
	-- rays, mouth line (koi patches read orange, others belly-tone).
	for _, side in ipairs({ -1, 1 }) do
		fp("FishStripe", Vector3.new(0.08 * s, 0.16 * s, bodyL * 0.78),
			Vector3.new(side * bodyW * 0.5, bodyH * 0.05, bodyL * 0.02),
			rarity.color, Enum.Material.SmoothPlastic, "ball")
		for i = 1, 4 do
			fp("FishPatch", Vector3.new(0.08 * s, 0.3 * s, 0.4 * s),
				Vector3.new(side * bodyW * 0.48, math.cos(i * 2.1 + side) * bodyH * 0.26,
					-bodyL * 0.3 + i * bodyL * 0.17),
				isKoi and Color3.fromRGB(240, 110, 60) or belly,
				Enum.Material.SmoothPlastic, "ball")
		end
	end
	for i = 0, 3 do
		fp("DorsalRay", Vector3.new(0.06 * s, 0.62 * s, 0.1 * s),
			Vector3.new(0, bodyH * 0.62, -bodyL * 0.08 + i * bodyL * 0.11),
			belly, Enum.Material.SmoothPlastic, "part", 0, Vector3.new(-18, 0, 0))
		fp("TailRay", Vector3.new(0.06 * s, 0.1 * s, 0.8 * s),
			Vector3.new(0, (i - 1.5) * 0.3 * s, bodyL * 0.66),
			belly, Enum.Material.SmoothPlastic, "part", 1, Vector3.new((i - 1.5) * 16, 0, 0))
	end
	fp("FishMouth", Vector3.new(bodyW * 0.5, 0.09 * s, 0.12 * s),
		Vector3.new(0, -bodyH * 0.22, -bodyL * 0.5),
		Color3.fromRGB(40, 36, 44), Enum.Material.SmoothPlastic, "ball")
	for i = 1, 7 do -- scale speckle along the flank
		local side = (i % 2 == 0) and 1 or -1
		fp("FishScale", Vector3.new(0.1 * s, 0.3 * s, 0.42 * s),
			Vector3.new(side * bodyW * 0.5, math.sin(i * 1.7) * bodyH * 0.24, -bodyL * 0.25 + i * bodyL * 0.1),
			belly, Enum.Material.SmoothPlastic, "ball")
	end
	if isMarlin then
		fp("FishBill", Vector3.new(0.14 * s, 0.14 * s, 1.7 * s), Vector3.new(0, 0.05 * s, -bodyL * 0.85), rarity.color, Enum.Material.Metal, "part")
	end
	if isKoi then
		for _, side in ipairs({ -1, 1 }) do
			fp("FishWhisker", Vector3.new(0.07 * s, 0.07 * s, 0.8 * s),
				Vector3.new(side * bodyW * 0.34, -bodyH * 0.18, -bodyL * 0.55), belly, nil, "part", 0, Vector3.new(0, side * 24, 0))
		end
	end
	if string.find(speciesName, "Whale") or string.find(speciesName, "Leviathan") then
		for i = 1, 6 do
			fp("FishSpot", Vector3.new(0.34 * s, 0.16 * s, 0.34 * s),
				Vector3.new(math.sin(i * 2.3) * bodyW * 0.3, bodyH * 0.46, -bodyL * 0.3 + i * bodyL * 0.12),
				CREAM, nil, "ball")
		end
	end
	if rarity.name == "Legendary" or rarity.name == "Epic" or rarity.name == "Mythic" then
		local light = Instance.new("PointLight")
		light.Color = rarity.color
		light.Brightness = 1.4
		light.Range = 10
		light.Parent = body
	end
	local function pose(cf, wagPhase)
		for _, e in ipairs(extras) do
			local wag = math.sin(wagPhase) * 0.5 * e.wag
			local rot = e.rot and CFrame.Angles(math.rad(e.rot.X), math.rad(e.rot.Y), math.rad(e.rot.Z)) or CFrame.new()
			e.p.CFrame = cf * CFrame.new(e.off) * CFrame.Angles(0, wag, 0) * rot
		end
	end
	task.spawn(function()
		local start = os.clock()
		local dur = 0.85
		local target = root.Position + Vector3.new(0, 2.6, 0)
		while os.clock() - start < dur do
			local t = (os.clock() - start) / dur
			local pos = fromPos:Lerp(target, t) + Vector3.new(0, math.sin(t * math.pi) * 5.5, 0)
			local dir = (target - fromPos)
			local yaw = math.atan2(-dir.X, -dir.Z)
			local pitch = math.cos(t * math.pi) * 0.85
			pose(CFrame.new(pos) * CFrame.Angles(pitch, yaw, math.sin(t * 22) * 0.35), t * 26)
			task.wait(0.03)
		end
		local flopStart = os.clock()
		local deckPos = root.Position + root.CFrame.LookVector * 2.6
		deckPos = Vector3.new(deckPos.X, math.max(1.35, root.Position.Y - 1.9), deckPos.Z)
		while os.clock() - flopStart < 0.95 do
			local t = os.clock() - flopStart
			local hop = math.abs(math.sin(t * 11)) * 0.55 * (1 - t)
			local cf = CFrame.new(deckPos + Vector3.new(0, hop, 0))
				* CFrame.Angles(0, math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z) + math.pi / 2, math.sin(t * 13) * 0.5)
			pose(cf, t * 18)
			if t > 0.6 then
				local fade = (t - 0.6) / 0.35
				for _, e in ipairs(extras) do e.p.Transparency = fade end
			end
			task.wait(0.03)
		end
		model:Destroy()
		activeFishVisuals = math.max(0, activeFishVisuals - 1)
	end)
end

---------------------------------------------------------------- fishing core
local function clearBobber(entry)
	if entry.bobber then entry.bobber:Destroy(); entry.bobber = nil end
	if entry.shadows then entry.shadows:Destroy(); entry.shadows = nil end
	entry.bobberPos = nil
end
local function breakCombo(player, entry, why)
	if entry.combo >= 5 then
		toast(player, "Catch streak ended at " .. entry.combo .. (why and (" (" .. why .. ")") or ""))
	end
	entry.combo = 0
end
local function endCast(player, entry, phase)
	entry.phase = "idle"
	entry.token = entry.token + 1
	entry.bigShadow = false
	entry.castPos = nil
	entry.castArea = nil
	entry.pendingRarity = nil -- round 5 bite pre-roll
	clearBobber(entry)
	sendPhase(player, phase or "idle")
end


---------------------------------------------------------------- driveable skiff logic (round 5)
-- Kinematic arcade sailing, PW-truck pattern: Heartbeat moves anchored
-- parts; bounds clamp inside the Sunny channel (never Sunset/Deep, never
-- a gate bypass); overlap query stops on buoys/posts/NPCs/players; exit
-- always lands on the Sunny deck. Guards: occupied, already driving,
-- dead, moving, stale input coast, NaN-clamped DriveInput, driver-only.
do
	local MAX_F, MAX_R = 18, 7 -- studs/s (~12 mph / ~5 mph: a skiff, not a speedboat)
	local ACCEL, BRAKE, REV_ACCEL, DRAG, TURN = 11, 20, 7, 5.5, 0.78
	local function originCF()
		local speedFrac = math.clamp(math.abs(VEH.speed) / MAX_F, 0, 1)
		local bobY = math.sin(VEH.bobT * 1.3) * 0.13 * (1 - speedFrac * 0.45)
		return CFrame.new(VEH.pos.X, VEH.pos.Y + bobY, VEH.pos.Z)
			* CFrame.Angles(0, VEH.yaw, 0)
			* CFrame.Angles(VEH.pitch, 0, VEH.roll)
	end
	local function applyTransform()
		local origin = originCF()
		local speedFrac = math.clamp(math.abs(VEH.speed) / MAX_F, 0, 1)
		for _, rec in ipairs(VEH.parts) do
			if rec.p.Parent then
				if rec.kind == "wheel" then
					rec.p.CFrame = origin * CFrame.new(rec.center)
						* CFrame.Angles(0, 0, -VEH.steerVis * 2.4)
						* CFrame.new(-rec.center) * rec.localCF
				elseif rec.kind == "prop" then
					rec.p.CFrame = origin * CFrame.new(rec.center)
						* CFrame.Angles(0, 0, VEH.propSpin or 0)
						* CFrame.new(-rec.center) * rec.localCF
				else
					rec.p.CFrame = origin * rec.localCF
				end
				if rec.kind == "wake" then
					rec.p.Transparency = speedFrac < 0.06 and 1
						or math.clamp(0.88 - speedFrac * 0.55, 0.3, 0.88)
				end
			end
		end
		local driver = VEH.driver
		local root = driver and driver.Character
			and driver.Character:FindFirstChild("HumanoidRootPart")
		if root then
			-- helm seat behind console (local -0.9, front +Z); HRP -Z is
			-- character forward, so yaw + pi faces the bow
			root.CFrame = origin * CFrame.new(-0.9, 4.35, -0.55)
				* CFrame.Angles(0, math.pi, 0)
		end
		-- round 6 passenger on the stern bench cushion, facing the bow
		local proot = VEH.passenger and VEH.passenger.Character
			and VEH.passenger.Character:FindFirstChild("HumanoidRootPart")
		if proot then
			proot.CFrame = origin * CFrame.new(1.25, 3.95, -3.9)
				* CFrame.Angles(0, math.pi, 0)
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
			local cf = CFrame.new(pos.X, 0, pos.Z) * CFrame.Angles(0, yaw, 0)
			return Workspace:GetPartBoundsInBox(cf,
				sizeOverride or Vector3.new(6.6, 4.5, 13.6), params)
		end)
		if not ok or type(parts) ~= "table" then return false end
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and (part.Transparency or 0) < 0.55 then
				local top = part.Position.Y + part.Size.Y / 2
				local bottom = part.Position.Y - part.Size.Y / 2
				if top > -1.9 and bottom < 3.4 then
					if part.CanCollide then return true end
					-- channel buoys + people block even though non-collidable
					if string.sub(part.Name, 1, 4) == "Buoy"
						or string.sub(part.Name, 1, 11) == "ChannelBuoy" then
						return true
					end
					local node, depth = part.Parent, 0
					while node and depth < 4 do
						if string.sub(node.Name or "", 1, 4) == "NPC_" then return true end
						node, depth = node.Parent, depth + 1
					end
				end
			end
		end
		return false
	end
	VEH.blockedAt = blockedAt
	local function promptText()
		for _, gp in ipairs(VEH.prompts or {}) do
			gp.ActionText = "Fish from pier"
			gp.ObjectText = "SS Sunny - moored decoration, not boardable"
		end
	end
	function VEH.stateFor(player)
		return { x = VEH.pos.X, z = VEH.pos.Z, kind = "boat",
			driving = false, riding = false, -- Jan 1: moored decoration
			driverName = nil, passengerName = nil, speed = 0 }
	end
	function VEH.enter(player)
		do return false end -- Jan 1: SS Sunny is moored decoration, never boardable
		if VEH.driver == player or VEH.passenger == player then return false end
		if VEH.driver then return VEH.enterPassenger(player) end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		local nearDeck = VEH.deckAnchor
			and (root.Position - VEH.deckAnchor.Position).Magnitude <= 15
		local nearBoat = (root.Position - VEH.pos).Magnitude <= 17
		if not nearDeck and not nearBoat then
			toast(player, "Board at the Sunny Pier rail sign (east side).")
			return false
		end
		if math.abs(VEH.speed) > 2 then
			toast(player, "Let the boat settle first.")
			return false
		end
		local entry = playersData[player]
		if entry and entry.phase ~= "idle" then
			toast(player, "Reel in first, then board.")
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
		toast(player, "Sailing! W/S throttle + reverse, A/D steer, Space brake. "
			.. "Stop and HOLD Left Mouse to fish Sunny water. Hold E / EXIT to leave.")
		sendState(player)
		return true
	end
	function VEH.exit(player, place, force)
		if VEH.driver ~= player then return false end
		if not force and math.abs(VEH.speed) > 4 then
			toast(player, "Brake to a stop first (S / Space), then leave.")
			return false
		end
		local entry = playersData[player]
		if entry and entry.phase ~= "idle" then endCast(player, entry, "idle") end
		VEH.driver = nil
		if not VEH.passenger then VEH.emptySince = os.clock() end
		VEH.throttle, VEH.steer, VEH.brake = 0, 0, false
		if VEH.diedConn then
			pcall(function() VEH.diedConn:Disconnect() end)
			VEH.diedConn = nil
		end
		promptText()
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root then root.Anchored = false end
		if hum then
			pcall(function() hum.Sit = false end)
			pcall(function() hum.AutoRotate = true end)
			pcall(function()
				hum.WalkSpeed = entry and statsOf(entry.data).walkSpeed or 16
			end)
		end
		if place and root and hum and hum.Health > 0 then
			-- always back to the Sunny deck: swim-proof, gate-proof
			root.CFrame = CFrame.lookAt(VEH.deckExit, VEH.deckExit + Vector3.new(10, 0, 0))
			pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
			pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		end
		applyTransform()
		sendState(player)
		return true
	end
	-- Round 6 passenger seat (stern bench). Same guards as driver:
	-- near rail/boat, boat settled, not mid-cast, seat free, flag on.
	function VEH.enterPassenger(player)
		do return false end -- Jan 1: no passenger seat, decoration only
		if not CONFIG.passengerEnabled then
			toast(player, VEH.driver and (VEH.driver.Name .. " is sailing the SS Sunny.")
				or "Passenger seat is off.")
			return false
		end
		if VEH.passenger then
			toast(player, "Passenger seat taken by " .. VEH.passenger.Name .. ".")
			return false
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		local nearDeck = VEH.deckAnchor
			and (root.Position - VEH.deckAnchor.Position).Magnitude <= 15
		local nearBoat = (root.Position - VEH.pos).Magnitude <= 17
		if not nearDeck and not nearBoat then
			toast(player, "Board at the Sunny Pier rail sign (east side).")
			return false
		end
		if math.abs(VEH.speed) > 2 then
			toast(player, "Let the boat settle first.")
			return false
		end
		local entry = playersData[player]
		if entry and entry.phase ~= "idle" then
			toast(player, "Reel in first, then board.")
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
		toast(player, "Riding the SS Sunny! Stop + HOLD Left Mouse to fish. Hold E / EXIT to leave.")
		if VEH.driver then toast(VEH.driver, player.Name .. " hopped aboard.") end
		sendState(player)
		return true
	end
	function VEH.exitPassenger(player, place, force)
		if VEH.passenger ~= player then return false end
		if not force and math.abs(VEH.speed) > 4 then
			toast(player, "Brake to a stop first, then leave.")
			return false
		end
		local entry = playersData[player]
		if entry and entry.phase ~= "idle" then endCast(player, entry, "idle") end
		VEH.passenger = nil
		if not VEH.driver then VEH.emptySince = os.clock() end
		if VEH.passDiedConn then
			pcall(function() VEH.passDiedConn:Disconnect() end)
			VEH.passDiedConn = nil
		end
		promptText()
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root then root.Anchored = false end
		if hum then
			pcall(function() hum.Sit = false end)
			pcall(function() hum.AutoRotate = true end)
			pcall(function()
				hum.WalkSpeed = entry and statsOf(entry.data).walkSpeed or 16
			end)
		end
		if place and root and hum and hum.Health > 0 then
			root.CFrame = CFrame.lookAt(VEH.deckExit + Vector3.new(0, 0, 3),
				VEH.deckExit + Vector3.new(10, 0, 3))
			pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		end
		applyTransform(); sendState(player)
		return true
	end
	function VEH.toggle(player)
		do return end -- Jan 1: SS Sunny never boardable
		if VEH.driver == player then VEH.exit(player, true, false)
		elseif VEH.passenger == player then VEH.exitPassenger(player, true, false)
		else VEH.enter(player) end
	end
	for _, gp in ipairs(VEH.prompts or {}) do
		if gp.Triggered then gp.Triggered:Connect(function(player) VEH.toggle(player) end) end
	end
	local function step(dt)
		VEH.bobT = VEH.bobT + dt
		-- round 6: passenger validity + auto-return (flag OFF default;
		-- never with anyone aboard, never while moving)
		if VEH.passenger then
			local pchar = VEH.passenger.Character
			local phum = pchar and pchar:FindFirstChildOfClass("Humanoid")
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
				and (VEH.pos - VEH.homePos).Magnitude > 2 then
				VEH.pos, VEH.yaw, VEH.speed = VEH.homePos, VEH.homeYaw, 0
				VEH.emptySince = nil
				promptText(); applyTransform()
			end
		end
		local driverEntry = VEH.driver and playersData[VEH.driver]
		if VEH.driver then
			local char = VEH.driver.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				VEH.exit(VEH.driver, false, true)
				return
			end
			if os.clock() - VEH.lastInputAt > 0.7 then
				VEH.throttle, VEH.steer, VEH.brake = 0, 0, false -- input died: coast
			end
			local passEntry = VEH.passenger and playersData[VEH.passenger]
			if (driverEntry and driverEntry.phase ~= "idle")
				or (passEntry and passEntry.phase ~= "idle") then
				VEH.throttle, VEH.brake = 0, true -- anchored while fishing
			end
		else
			VEH.throttle, VEH.steer, VEH.brake = 0, 0, false
		end
		local prevSpeed = VEH.speed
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
			if math.abs(VEH.speed) < 0.12 then VEH.speed = 0 end
		end
		local steerTarget = VEH.steer * 0.5
		VEH.steerVis = VEH.steerVis + (steerTarget - VEH.steerVis) * math.clamp(dt * 6, 0, 1)
		if VEH.speed ~= 0 then
			local effSteer = VEH.steerVis / 0.5
			-- boats turn even at low speed, less at full throttle
			local turnFactor = math.clamp(0.35 + math.abs(VEH.speed) / 10, 0, 1)
				* (1 - 0.35 * math.clamp(math.abs(VEH.speed) / MAX_F, 0, 1))
			local yawDelta = -effSteer * TURN * turnFactor
				* (VEH.speed >= 0 and 1 or -1) * dt
			local candYaw = VEH.yaw + yawDelta
			local fwd = Vector3.new(math.sin(candYaw), 0, math.cos(candYaw))
			local candPos = VEH.pos + fwd * (VEH.speed * dt)
			local b = VEH.bounds
			local hx = math.abs(math.sin(candYaw)) * 7.4 + math.abs(math.cos(candYaw)) * 3.7
			local hz = math.abs(math.cos(candYaw)) * 7.4 + math.abs(math.sin(candYaw)) * 3.7
			candPos = Vector3.new(
				math.clamp(candPos.X, b[1] + hx, b[3] - hx), VEH.pos.Y,
				math.clamp(candPos.Z, b[2] + hz, b[4] - hz))
			if not blockedAt(VEH.pos, VEH.yaw) and blockedAt(candPos, candYaw) then
				local fwdOld = Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw))
				local slidePos = VEH.pos + fwdOld * (VEH.speed * dt)
				slidePos = Vector3.new(
					math.clamp(slidePos.X, b[1] + 4, b[3] - 4), VEH.pos.Y,
					math.clamp(slidePos.Z, b[2] + 4, b[4] - 4))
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
						toast(VEH.driver, "Bumped! Reverse (S) and steer clear.")
					end
				end
			end
			VEH.pos, VEH.yaw = candPos, candYaw
		end
		VEH.propSpin = (VEH.propSpin or 0) + VEH.speed * dt * 2.2
		local accel = (VEH.speed - prevSpeed) / math.max(dt, 0.001)
		local pitchT = math.sin(VEH.bobT * 1.15 + 1) * 0.014
			+ math.clamp(-accel * 0.0016, -0.045, 0.045)
			- math.clamp(VEH.speed / MAX_F, 0, 1) * 0.028 -- bow rises on plane
		local rollT = math.sin(VEH.bobT * 0.85) * 0.022
			+ math.clamp((VEH.steerVis / 0.5)
				* math.clamp(math.abs(VEH.speed) / MAX_F, 0, 1) * 0.06, -0.07, 0.07)
		local blend = math.clamp(dt * 5, 0, 1)
		VEH.pitch = VEH.pitch + (pitchT - VEH.pitch) * blend
		VEH.roll = VEH.roll + (rollT - VEH.roll) * blend
		VEH.bobAcc = VEH.bobAcc + dt
		if VEH.driver or VEH.speed ~= 0 or VEH.bobAcc >= 1 / 15 then
			VEH.bobAcc = 0
			applyTransform()
		end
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
	driveRemote.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		do return end -- Jan 1: no sailing input, ever (remote kept for client load)
		if VEH.passenger == player then -- passenger: EXIT only, no hijack
			if action == "exit" then VEH.exitPassenger(player, true, false) end
			return
		end
		if VEH.driver ~= player then return end
		if action == "exit" then VEH.exit(player, true, false) return end
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not throttle or throttle ~= throttle then throttle = 0 end
		if not steer or steer ~= steer then steer = 0 end
		local entry = playersData[player]
		if entry and entry.phase ~= "idle" and throttle ~= 0
			and os.clock() - (VEH.fishToastAt or -10) > 4 then
			VEH.fishToastAt = os.clock()
			toast(player, "Anchored while fishing - reel in to sail.")
		end
		VEH.throttle = math.clamp(throttle, -1, 1)
		VEH.steer = math.clamp(steer, -1, 1)
		VEH.brake = brake == true
		VEH.lastInputAt = os.clock()
	end)
	applyTransform()
end

local function castFailToast(player, entry, text)
	local now = os.clock()
	if now - (entry.lastCastToastAt or -10) < 2.5 then return end
	entry.lastCastToastAt = now
	toast(player, text)
end
local function startCast(player, entry, castArg)
	local now = os.clock()
	if entry.phase ~= "idle" then
		castFailToast(player, entry, entry.phase == "bite" and "Fish on! HOLD REEL to land it first"
			or entry.phase == "nibble" and "Nibble... wait for FISH ON!"
			or "Line is already out - wait for the bite!")
		return
	end
	if now - entry.lastCastAt < CAST_COOLDOWN then return end
	local root = rootOf(player)
	if not root then return end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return end
	local rod = player.Character and player.Character:FindFirstChild("Fishing Rod")
	if not rod or not rod:IsA("Tool") then
		castFailToast(player, entry, "Equip your fishing rod to cast!")
		return
	end
	if root.Position.Y < -2 or root.Position.Y > 9 then
		castFailToast(player, entry, "Stand on the pier to cast!")
		return
	end
	local st = statsOf(entry.data)
	if entry.carry >= st.capacity then
		castFailToast(player, entry, "Basket full! Sell at the Fish Market (west)")
		return
	end
	local pos = root.Position
	local best, bestDist = nil, SPOT_RADIUS
	local fromBoat = false -- Jan 1: pier fishing only, SS Sunny moored
	if fromBoat then
		-- round 5: fish from the stopped skiff, Sunny zone only (flag-gated)
		if not VEH.boatFishing then
			castFailToast(player, entry, "Fish from a glowing pier spot - SS Sunny is moored decoration")
			return
		end
		if math.abs(VEH.speed) > 0.6 then
			castFailToast(player, entry, "Stand on a glowing pier spot to cast")
			return
		end
		best = { area = "start", pos = VEH.pos }
	else
		for _, spot in ipairs(spots) do
			local dx, dz = pos.X - spot.pos.X, pos.Z - spot.pos.Z
			local dist = math.sqrt(dx * dx + dz * dz) -- horizontal; Y gated above
			if dist < bestDist then best, bestDist = spot, dist end
		end
	end
	if not best then
		castFailToast(player, entry, "Stand on a glowing fishing spot to cast")
		return
	end
	if not areaUnlocked(entry.data, best.area) then
		castFailToast(player, entry, "That zone is locked - hold E at its gate to unlock")
		return
	end

	entry.lastCastAt = now
	entry.lastActiveAt = now
	if entry.combo > 0 then entry.comboAt = now end -- W3: streak = consecutive catches; timer only punishes idling
	entry.phase = "casting"
	entry.castPos = pos
	entry.castArea = best.area
	entry.token = entry.token + 1
	local token = entry.token

	clearBobber(entry)
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.1 then flat = Vector3.new(0, 0, 1) end
	flat = flat.Unit
	-- bias the cast toward open water (outward from the spot) so facing
	-- along/across the pier never drops the bobber on the deck
	local outward
	if fromBoat then
		outward = Vector3.new(math.sin(VEH.yaw), 0, math.cos(VEH.yaw)) -- cast off the bow
	elseif math.abs(best.pos.X) > 2 then
		outward = Vector3.new(best.pos.X > 0 and 1 or -1, 0, 0)
	else
		outward = Vector3.new(0, 0, 1) -- end-of-platform spots cast to sea
	end
	-- cast-aim: client hold-charge sends {power 0..1, aim -1..1}; server
	-- clamps both, rotates the outward direction by aim, distance by power.
	-- Sweet distance (13-16.5 studs) = deeper water, better rarity weights.
	local power, aim = 0.55, 0
	if type(castArg) == "table" then
		if type(castArg.power) == "number" and castArg.power == castArg.power then power = math.clamp(castArg.power, 0, 1) end
		if type(castArg.aim) == "number" and castArg.aim == castArg.aim then aim = math.clamp(castArg.aim, -1, 1) end
	end
	local baseDir = (flat * 0.3 + outward).Unit
	local ang = aim * 0.62
	local castDir = Vector3.new(
		baseDir.X * math.cos(ang) - baseDir.Z * math.sin(ang), 0,
		baseDir.X * math.sin(ang) + baseDir.Z * math.cos(ang)).Unit
	local castDist = 7 + power * 13
	entry.castSweet = castDist >= 13 and castDist <= 16.5
	local bobberPos = Vector3.new(pos.X + castDir.X * castDist, -2.05, pos.Z + castDir.Z * castDist)
	local bobber = Instance.new("Model")
	bobber.Name = "Bobber"
	bobber.Parent = Workspace
	local topHalf = ball(bobber, "BobberTop", Vector3.new(0.85, 0.85, 0.85), bobberPos + Vector3.new(0, 0.16, 0),
		Color3.fromRGB(255, 70, 60), Enum.Material.Neon, false)
	local botHalf = ball(bobber, "BobberBottom", Vector3.new(0.8, 0.7, 0.8), bobberPos + Vector3.new(0, -0.22, 0),
		CREAM, Enum.Material.SmoothPlastic, false)
	local antenna = cyl(bobber, "BobberAntenna", 0.9, 0.14, bobberPos + Vector3.new(0, 0.75, 0),
		Color3.fromRGB(255, 220, 80), Enum.Material.Neon, false)
	local ringStripe = cyl(bobber, "BobberStripe", 0.22, 0.88, bobberPos + Vector3.new(0, -0.02, 0),
		Color3.fromRGB(255, 220, 80), Enum.Material.SmoothPlastic, false)
	-- Crew-C bobber detail: gloss cap, painted dots, eyelet, shot.
	local gloss = ball(bobber, "BobberGloss", Vector3.new(0.34, 0.2, 0.34),
		bobberPos + Vector3.new(-0.18, 0.48, -0.14), Color3.fromRGB(255, 240, 235), Enum.Material.Neon, false)
	local eyelet = cyl(bobber, "BobberEyelet", 0.34, 0.16, bobberPos + Vector3.new(0, 1.28, 0),
		Color3.fromRGB(200, 208, 218), Enum.Material.Metal, false)
	local shot = ball(bobber, "BobberShot", Vector3.new(0.3, 0.3, 0.3),
		bobberPos + Vector3.new(0, -0.72, 0), Color3.fromRGB(90, 96, 108), Enum.Material.Metal, false)
	local dots = {}
	for i = 0, 3 do
		local a = i * math.pi / 2 + 0.6
		dots[#dots + 1] = ball(bobber, "BobberDot" .. i, Vector3.new(0.2, 0.2, 0.2),
			bobberPos + Vector3.new(math.cos(a) * 0.4, 0.22, math.sin(a) * 0.4),
			CREAM, Enum.Material.SmoothPlastic, false)
	end
	for _, p in ipairs({ topHalf, botHalf, antenna, ringStripe, gloss, eyelet, shot }) do p.CanQuery = false end
	for _, p in ipairs(dots) do p.CanQuery = false end
	entry.bobber = bobber
	entry.bobberPos = bobberPos
	-- fish shadows circling YOUR bobber under the surface (animated in tick)
	local shadowModel = Instance.new("Model")
	shadowModel.Name = "BobberShadows"
	shadowModel.Parent = Workspace
	entry.shadows = shadowModel
	for i = 1, 3 do
		local sz = 0.75 + i * 0.28
		local shBody = ball(shadowModel, "ShadowFish", Vector3.new(0.85 * sz, 0.32, 2.5 * sz),
			bobberPos + Vector3.new(3, -0.35, 0), Color3.fromRGB(22, 62, 100), Enum.Material.SmoothPlastic, false, 0.32)
		shBody.CanQuery = false
		local shTail = wedge(shadowModel, "ShadowTail", Vector3.new(0.18, 0.28, 0.95 * sz),
			bobberPos + Vector3.new(3, -0.35, 1.6 * sz), Color3.fromRGB(22, 62, 100), Enum.Material.SmoothPlastic, false, nil, 0.32)
		shTail.CanQuery = false
	end
	entry.bigShadow = rng:NextNumber() < 0.12
	if entry.bigShadow and entry.shadows then
		for _, p in ipairs(entry.shadows:GetChildren()) do
			if p:IsA("BasePart") then p.Size = p.Size * 1.7 end
		end
		toast(player, "A BIG shadow circles your bobber... land it!")
	end
	if entry.castSweet then
		toast(player, "Sweet cast! Deep water - rarer fish here")
		fx(player, "golden", 0, bobberPos + Vector3.new(0, 1.6, 0))
	end

	sendPhase(player, "casting")
	sendState(player)
	task.spawn(function()
		task.wait(0.38) -- line flight time, then splash (bigger with power)
		if playersData[player] == entry and entry.token == token then
			splash(bobberPos + Vector3.new(0, 0.25, 0), power > 0.72)
		end
	end)
	local delay = math.max(1.6, rng:NextNumber(2, 6) * st.biteFactor)
	task.spawn(function()
		-- W2 bite telegraph: a 0.9s nibble (bobber dips, shadows tighten,
		-- client warns WAIT) before the real bite. Reeling now = too soon.
		task.wait(math.max(0.4, delay - 0.9))
		if playersData[player] ~= entry or entry.token ~= token or entry.phase ~= "casting" then return end
		entry.phase = "nibble"
		if entry.bobberPos then splash(entry.bobberPos + Vector3.new(0, 0.15, 0), false) end
		sendPhase(player, "nibble")
		sendState(player)
		task.wait(0.9)
		if playersData[player] ~= entry or entry.token ~= token or entry.phase ~= "nibble" then return end
		entry.phase = "bite"
		entry.biteAt = os.clock() -- server-owned bite timestamp
		entry.pendingRarity = rollRarityIndex(entry, entry.castArea or "start")
		if entry.bobber then
			for _, p in ipairs(entry.bobber:GetChildren()) do
				if p:IsA("BasePart") then
					p.CFrame = p.CFrame + Vector3.new(0, -0.55, 0)
					if p.Name == "BobberTop" then p.Color = Color3.fromRGB(255, 220, 60) end
				end
			end
		end
		if entry.bobberPos then splash(entry.bobberPos + Vector3.new(0, 0.2, 0), false) end
		entry.fightAt = os.clock()
		local tier = FIGHT_TIERS[entry.pendingRarity or 2]
		sendPhase(player, "bite", { label = tier.label, surge = tier.surge,
			period = tier.period, progress = tier.progress, snap = tier.snap,
			limit = tier.limit })
		if not entry.data.hints.bite then -- W3 once-only, persisted
			entry.data.hints.bite = true
			toast(player, "FISH ON! HOLD Left Mouse to pull, release when it surges - keep tension green")
		end
		sendState(player)
		task.wait(math.max(BITE_EXPIRY, tier.limit + 1.5))
		if playersData[player] ~= entry or entry.token ~= token or entry.phase ~= "bite" then return end
		entry.lastCastAt = os.clock()
		breakCombo(player, entry, "fish escaped")
		endCast(player, entry, "idle")
		toast(player, "The fish shook free!")
		sendState(player)
	end)
end

-- Quality from the tension fight: client sends a control score mapped to
-- 0..1 (0.5 = kept tension in the green), or -1 if the line snapped.

local function reelIn(player, entry, timingValue)
	if entry.phase == "casting" or entry.phase == "nibble" then
		local nibbling = entry.phase == "nibble"
		entry.lastCastAt = os.clock()
		breakCombo(player, entry, "reeled early")
		endCast(player, entry, "idle")
		toast(player, nibbling and "Too soon! That was just a nibble - wait for FISH ON"
			or "Reeled too early - no fish yet!")
		sendState(player)
		return
	end
	if entry.phase ~= "bite" then
		castFailToast(player, entry, "Nothing on the line - cast from a glowing spot first")
		return
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then -- death mid-fight: close the cast now
		endCast(player, entry, "idle")
		toast(player, "Fish lost - your basket of fish is safe")
		sendState(player)
		return
	end
	local now = os.clock()
	entry.lastActiveAt = now
	local elapsed = now - (entry.biteAt or now)
	local area = entry.castArea or "start"
	local pendingRarity = entry.pendingRarity
	local bobberPos = entry.bobberPos
	entry.lastCastAt = now
	endCast(player, entry, "idle")
	if elapsed > math.max(BITE_EXPIRY, (FIGHT_TIERS[entry.pendingRarity or 2].limit) + 1.5) + 0.35 then
		breakCombo(player, entry, "fish escaped")
		toast(player, "The fish shook free!")
		sendState(player)
		return
	end
	if type(timingValue) ~= "number" or timingValue ~= timingValue then timingValue = 0 end
	if timingValue < 0 then -- line snapped / fight abandoned
		npcReact(rootOf(player) and rootOf(player).Position, "shrug")
		breakCombo(player, entry, "line snapped")
		toast(player, "SNAP! The line broke - ease off when it surges")
		sendState(player)
		return
	end
	timingValue = math.clamp(timingValue, 0, 1)
	local dist = math.abs(timingValue - 0.5)
	local quality, qMult
	if dist <= 0.08 then quality, qMult = "PERFECT!", { 0.7, 1.5, 2.2, 3.5, 5.0 }
	elseif dist <= 0.18 then quality, qMult = "Great", { 0.9, 1.25, 1.5, 2.0, 2.8 }
	elseif dist <= 0.32 then quality, qMult = "Okay", { 1, 1, 1, 1, 1 }
	else quality, qMult = "Sloppy", { 1.6, 0.6, 0.45, 0.3, 0.15 } end

	-- rarity was pre-rolled at the bite (fight strength matched it);
	-- reel quality can still shift it one tier: PERFECT/Great upgrade
	-- chance, Sloppy downgrade chance. qMult table kept for reference.
	local st = statsOf(entry.data)
	local zone = ZONES[area] or ZONES.start
	local rarityIndex = pendingRarity or rollRarityIndex(entry, area)
	local shiftRoll = rng:NextNumber()
	if quality == "PERFECT!" and shiftRoll < 0.50 then
		rarityIndex = math.min(5, rarityIndex + 1)
	elseif quality == "Great" and shiftRoll < 0.28 then
		rarityIndex = math.min(5, rarityIndex + 1)
	elseif quality == "Sloppy" and shiftRoll < 0.50 then
		rarityIndex = math.max(1, rarityIndex - 1)
	end
	local rarity = RARITIES[rarityIndex]
	local fishName = rarity.fish[rng:NextInteger(1, #rarity.fish)]

	-- combo streak first, then value with combo/bonus/prestige multipliers
	entry.combo = entry.combo + 1
	entry.comboAt = now
	if entry.combo > entry.data.counters.comboBest then
		entry.data.counters.comboBest = entry.combo
	end
	local isBonus = (area == bonusArea)
	local value = math.floor(rng:NextNumber(rarity.min, rarity.max) * zone.valueMult
		* st.valueMult * comboMultOf(entry) * prestigeMultOf(entry.data)
		* (isBonus and 2 or 1) + 0.5)

	entry.carry = entry.carry + 1
	entry.carryValue = entry.carryValue + value
	entry.data.total = entry.data.total + 1
	local isNewSpecies = not entry.data.collection[fishName]
	entry.data.collection[fishName] = (entry.data.collection[fishName] or 0) + 1
	if quality == "PERFECT!" then entry.data.counters.perfect = entry.data.counters.perfect + 1 end
	if rarityIndex >= 2 then entry.data.counters.rarePlus = entry.data.counters.rarePlus + 1 end
	if rarityIndex >= 3 then entry.data.counters.epicPlus = entry.data.counters.epicPlus + 1 end
	if rarityIndex >= 4 then entry.data.counters.legendary = entry.data.counters.legendary + 1 end
	if rarityIndex >= 5 then entry.data.counters.mythic = (entry.data.counters.mythic or 0) + 1 end
	gainXp(player, rarity.xp)

	if bobberPos then
		splash(bobberPos + Vector3.new(0, 0.3, 0), rarityIndex >= 3)
		fishVisual(player, bobberPos + Vector3.new(0, 0.6, 0), rarity, fishName)
		fx(player, rarityIndex >= 4 and "golden" or "work", value, bobberPos + Vector3.new(0, 1.6, 0))
	end
	stateRemote:FireClient(player, {
		kind = "catch", name = fishName, rarity = rarity.name,
		value = value, quality = quality, combo = entry.combo,
		newSpecies = isNewSpecies, bonus = isBonus,
	})
	if rarityIndex >= 3 then
		banner(player, string.upper(rarity.name) .. " " .. string.upper(fishName) .. "!",
			quality .. " reel · worth " .. value .. " coins" .. (isBonus and " · BONUS x2" or ""))
	end
	npcReact(rootOf(player) and rootOf(player).Position, rarityIndex >= 3 and "cheer" or "clap", rarityIndex >= 4)
	if isNewSpecies then
		toast(player, "New species discovered: " .. fishName .. " (" .. speciesCount(entry.data) .. "/" .. SPECIES_TOTAL .. ")")
	end
	if entry.combo == 10 or entry.combo == 25 or entry.combo == 50 then
		banner(player, entry.combo .. " CATCH STREAK!", "Combo value x" .. string.format("%.1f", comboMultOf(entry)))
	end
	if entry.carry >= st.capacity then
		toast(player, "Basket full! Sell at the Fish Market (west)")
	end
	-- round 6: contract + seasonal (Epic+ scores derby points) + crew
	R6.progress(player, 1, rarityIndex >= 3 and (rarityIndex - 2) or 0)
	if rarityIndex >= 3 then
		R6.sharedEvent(player, rarity.name .. " fish", math.floor(value * 0.5))
	end
	checkProgress(player)
	syncLeaderstats(player)
	sendState(player)
end

---------------------------------------------------------------- actions
-- Buy/unlock/hire/prestige are coin- and state-validated server-side and
-- rate-limited above; cast/reel are exempt (own cooldown/phase checks).
-- Hold-E gate unlock prompts (Bobby standard: hold-type = hold E).
for _, gp in ipairs(gatePrompts) do
	if gp.prompt.Triggered then gp.prompt.Triggered:Connect(function(player)
		local entry = playersData[player]; if not entry then return end
		-- W2 gate spam guard: one gate toast per 2.5s (hold-E mashing)
		if os.clock() - (entry.lastGateToastAt or -10) < 2.5 then return end
		entry.lastGateToastAt = os.clock()
		local d = entry.data; local area = AREAS[gp.area]
		if d.unlocked[gp.area] then toast(player, area.name .. " already unlocked - walk through!"); return end
		if gp.area == "deep" and not d.unlocked.sunset then toast(player, "Unlock Sunset Dock first"); return end
		if d.coins < area.cost then toast(player, "Need " .. area.cost .. " coins to unlock " .. area.name .. " (you have " .. d.coins .. ")"); return end
		d.coins = d.coins - area.cost; d.unlocked[gp.area] = true; d.counters.unlocks = d.counters.unlocks + 1
		banner(player, "UNLOCKED!", area.name .. " is open - rarer fish await")
		checkProgress(player); syncLeaderstats(player); sendState(player)
	end) end
end

actionRemote.OnServerEvent:Connect(function(player, action, arg)
	local entry = playersData[player]
	if not entry then -- self-heal a missed join (client retries claimQuest)
		if action == "claimQuest" and R6.onPlayerAdded then task.spawn(R6.onPlayerAdded, player) end
		return
	end
	if type(action) ~= "string" then return end
	if action ~= "cast" and action ~= "reel" then -- timing actions exempt
		local nowA = os.clock()
		if nowA - (entry.lastActionAt or 0) < 0.12 then return end
		entry.lastActionAt = nowA
	end
	local d = entry.data

	if action == "cast" then
		startCast(player, entry, arg)
		return
	end
	if action == "reel" then
		reelIn(player, entry, arg)
		return
	end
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

	if action == "buy" then
		if type(arg) ~= "string" or not UPGRADES[arg] then
			toast(player, "Unknown upgrade")
			return
		end
		local level = d.upgrades[arg]
		local cost = upgradeCost(arg, level)
		if not cost then toast(player, UPGRADES[arg].name .. " is maxed"); return end
		if d.coins < cost then toast(player, "Need " .. cost .. " coins for " .. UPGRADES[arg].name); return end
		d.coins = d.coins - cost
		d.upgrades[arg] = level + 1
		applyWalkSpeed(player)
		if arg == "rod" then
			buildRod(player)
			toast(player, UPGRADES[arg].name .. " -> level " .. (level + 1) .. " (" .. ROD_TIERS[rodTierOf(d)].name .. ")")
		else
			toast(player, UPGRADES[arg].name .. " -> level " .. (level + 1))
		end
		local root = rootOf(player)
		if root then fx(player, "complete", 0, root.Position + Vector3.new(0, 3, 0)) end
		syncLeaderstats(player)
		sendState(player)
	elseif action == "unlock" then
		if type(arg) ~= "string" or not AREAS[arg] then
			toast(player, "Unknown area")
			return
		end
		if d.unlocked[arg] then toast(player, AREAS[arg].name .. " already unlocked"); return end
		if arg == "deep" and not d.unlocked.sunset then
			toast(player, "Unlock Sunset Dock first"); return
		end
		local cost = AREAS[arg].cost
		if d.coins < cost then toast(player, "Need " .. cost .. " coins to unlock " .. AREAS[arg].name); return end
		d.coins = d.coins - cost
		d.unlocked[arg] = true
		d.counters.unlocks = d.counters.unlocks + 1
		banner(player, "UNLOCKED!", AREAS[arg].name .. " is open - rarer fish await")
		toast(player, "Unlocked: " .. AREAS[arg].name .. "!")
		checkProgress(player)
		syncLeaderstats(player)
		sendState(player)
	elseif action == "hire" then
		local cost = helperCost(d.helper)
		if not cost then toast(player, "Deckhand is max level (" .. HELPER_MAX .. ")"); return end
		if d.coins < cost then
			toast(player, "Need " .. cost .. " coins to hire a deckhand (Lv" .. (d.helper + 1) .. ")")
			return
		end
		d.coins = d.coins - cost
		d.helper = d.helper + 1
		refreshHelperNpc(player)
		banner(player, "DECKHAND HIRED!", "Lv" .. d.helper .. " - catches fish for you while you fish")
		toast(player, "Deckhand Lv" .. d.helper .. " hired! He fishes the pier for you.")
		checkProgress(player)
		syncLeaderstats(player)
		sendState(player)
	elseif action == "claimDaily" then
		local today = utcDay()
		if d.dailyLastDay == today then
			toast(player, "Daily reward already claimed - come back tomorrow!")
			sendState(player)
			return
		end
		local streak = dailyNextStreak(d, today)
		local reward = dailyRewardForStreak(streak)
		d.dailyStreak = streak
		d.dailyLastDay = today
		grantCoins(player, reward)
		banner(player, "DAILY REWARD", "Day " .. (((streak - 1) % 7) + 1)
			.. " of your streak  +" .. reward .. " coins")
		toast(player, "Daily reward claimed: +" .. reward .. " coins (streak " .. streak .. ")")
		sendState(player)
		saveData(player)
	elseif action == "redeemCode" then
		if (entry.codeFails or 0) > 10 then return end -- locked out this session
		local nowCode = os.clock()
		if nowCode - (entry.lastCodeAt or -10) < 2 then
			toast(player, "Slow down - wait a moment between codes")
			return
		end
		entry.lastCodeAt = nowCode
		if type(arg) ~= "string" then
			entry.codeFails = (entry.codeFails or 0) + 1
			toast(player, "That code doesn't look right")
			return
		end
		local code = string.upper(string.gsub(arg, "^%s*(.-)%s*$", "%1"))
		if #code < 3 or #code > 24 or not string.match(code, "^[%w%-_]+$") then
			entry.codeFails = (entry.codeFails or 0) + 1
			toast(player, "That code doesn't look right")
			return
		end
		if d.redeemedCodes[code] then
			toast(player, "You already redeemed that code")
			return
		end
		local reward = CODES[code]
		if not reward then
			entry.codeFails = (entry.codeFails or 0) + 1
			toast(player, "Unknown code")
			return
		end
		d.redeemedCodes[code] = true
		grantCoins(player, reward)
		banner(player, "CODE REDEEMED", "The pier provides  +" .. reward .. " coins")
		toast(player, "Code redeemed: +" .. reward .. " coins")
		sendState(player)
		saveData(player)
	elseif action == "prestige" then
		if d.level < PRESTIGE_LEVEL and (d.lifetime - (d.prestigeBase or 0)) < PRESTIGE_LIFETIME then
			toast(player, "Prestige needs Level " .. PRESTIGE_LEVEL
				.. " or " .. PRESTIGE_LIFETIME .. " coins earned since your last prestige (you: Lv" .. d.level
				.. ", " .. (d.lifetime - (d.prestigeBase or 0)) .. ")")
			return
		end
		if VEH.driver == player then VEH.exit(player, false, true) end
		if VEH.passenger == player and VEH.exitPassenger then VEH.exitPassenger(player, false, true) end
		if entry.phase ~= "idle" then endCast(player, entry, "idle") end
		d.prestige = d.prestige + 1
		d.prestigeBase = d.lifetime -- next prestige must be re-earned
		d.coins = 0
		d.level = 1
		d.xp = 0
		-- kept: helper, quests, achievements, collection, lifetime, counters,
		-- and ALL round-5 retention (daily streak, playtime, redeemed codes)
		d.upgrades = { rod = 0, basket = 0, luck = 0, speed = 0, value = 0 }
		d.unlocked = { sunset = false, deep = false }
		entry.carry = 0
		entry.carryValue = 0
		entry.combo = 0
		refreshHelperNpc(player)
		applyWalkSpeed(player)
		buildRod(player)
		local root = rootOf(player)
		if root then
			root.CFrame = CFrame.lookAt(SPAWN_POS, SPAWN_POS + Vector3.new(0, 0, 10))
			fx(player, "golden", 0, SPAWN_POS + Vector3.new(0, 3, 0))
		end
		banner(player, "FISHING LEGEND x" .. d.prestige .. "!",
			"Permanent +" .. (d.prestige * 25) .. "% fish value. Helper, collection & achievements kept!")
		toast(player, "Prestiged! Fish are now worth x" .. string.format("%.2f", prestigeMultOf(d)))
		checkProgress(player)
		syncLeaderstats(player)
		sendState(player)
		saveData(player)
	end
end)

---------------------------------------------------------------- main tick
local HELPER_PAY = { start = 14, sunset = 24, deep = 40 } -- per 20s at Lv1, x1.9/level
task.spawn(function()
	local tickCount = 0
	while true do
		task.wait(0.25)
		tickCount = tickCount + 1
		local now = os.clock()
		-- rotating bonus zone
		if now >= nextBonusAt then
			nextBonusAt = now + 300
			local options = { "start", "sunset", "deep" }
			local pick = options[rng:NextInteger(1, 3)]
			if pick == bonusArea then
				for i, id in ipairs(options) do
					if id == pick then pick = options[1 + (i % 3)] break end
				end
			end
			bonusArea = pick
			local c = ZONE_CENTERS[bonusArea]
			bonusRing.CFrame = CFrame.new(c + Vector3.new(0, -0.7, 0)) * CFrame.Angles(0, 0, math.rad(90))
			bonusBeam.CFrame = CFrame.new(c + Vector3.new(0, 22, 0)) * CFrame.Angles(0, 0, math.rad(90))
			bonusLabel.Text = "BONUS ZONE x2\n" .. ZONE_NAMES[bonusArea]
			for player in pairs(playersData) do
				banner(player, "BONUS ZONE MOVED!", ZONE_NAMES[bonusArea] .. " fish are worth x2 for 5 minutes")
				sendState(player)
			end
		end
		-- golden hour event
		if now >= nextGoldenAt and now >= goldenUntil then
			goldenUntil = now + 45
			nextGoldenAt = now + 360
			Lighting.ClockTime = 17.4
			sun.Color = Color3.fromRGB(255, 150, 70)
			for player in pairs(playersData) do
				banner(player, "GOLDEN HOUR!", "Epic, Legendary & Mythic fish are biting for 45 seconds!")
				sendState(player)
			end
		elseif goldenUntil > 0 and now >= goldenUntil then
			goldenUntil = 0
			Lighting.ClockTime = 15.6
			sun.Color = Color3.fromRGB(255, 186, 92)
			for player in pairs(playersData) do sendState(player) end
		end
		-- bonus ring pulse
		local pulse = 24 + math.sin(now * 2.2) * 2.4
		bonusRing.Size = Vector3.new(0.4, pulse, pulse)

		for player, entry in pairs(playersData) do
			local root = rootOf(player)
			if root then
				local pos = root.Position
				local lockedHere = (pos.Z > 67 and pos.Z <= 121 and not entry.data.unlocked.sunset)
					or (pos.Z > 121 and not entry.data.unlocked.deep)
				if lockedHere then
					if entry.phase ~= "idle" then endCast(player, entry, "idle") end
					root.CFrame = CFrame.lookAt(SPAWN_POS, SPAWN_POS + Vector3.new(0, 0, 10))
					toast(player, "That zone is locked - unlock it in the Shop")
				elseif pos.Y < -6 then -- fell in the water (no template sea floor)
					if entry.phase ~= "idle" then endCast(player, entry, "idle") end
					root.CFrame = CFrame.lookAt(SPAWN_POS, SPAWN_POS + Vector3.new(0, 0, 10))
					toast(player, "You fell in! Back to shore.")
				else
					if entry.carry > 0 and (pos - SELL_POS).Magnitude <= SELL_RADIUS then
						if entry.phase ~= "idle" then endCast(player, entry, "idle") end
						local earned = entry.carryValue
						local count = entry.carry
						entry.data.coins = entry.data.coins + earned
						entry.data.lifetime = entry.data.lifetime + earned
						entry.data.counters.soldCoins = entry.data.counters.soldCoins + earned
						entry.carry = 0
						entry.carryValue = 0
						entry.lastActiveAt = now
						toast(player, "Sold " .. count .. " fish for +" .. earned .. " coins")
						if not entry.data.hints.sold then -- W3 once-only
							entry.data.hints.sold = true
							toast(player, "Coins spend in the SHOP (right) - Rod and Value pay back fastest")
						end
						R6.sellShare(player, earned) -- round 6 crew share (no-op solo/off)
						fx(player, "sell", earned, SELL_POS + Vector3.new(0, 4.5, 0))
						checkProgress(player)
						syncLeaderstats(player)
						sendState(player)
					end
					if entry.phase ~= "idle" and entry.castPos
						and (pos - entry.castPos).Magnitude > WALK_AWAY then
						entry.lastCastAt = now
						breakCombo(player, entry, "walked away")
						endCast(player, entry, "idle")
						toast(player, "Cast cancelled - you walked away")
						sendState(player)
					end
				end
			end
			-- combo decay
			if entry.combo > 0 and now - entry.comboAt > COMBO_WINDOW then
				breakCombo(player, entry, "streak timed out")
				sendState(player)
			end
			-- bobber bobbing
			if entry.bobber and (entry.phase == "casting" or entry.phase == "nibble") then
				local bob = entry.phase == "nibble" and (-0.3 + math.sin(now * 11 + (player.UserId % 7)) * 0.12)
					or math.sin(now * 2.6 + (player.UserId % 7)) * 0.14
				local offsets = { BobberTop = 0.16, BobberBottom = -0.22, BobberAntenna = 0.75, BobberStripe = -0.02,
					BobberGloss = 0.48, BobberEyelet = 1.28, BobberShot = -0.72,
					BobberDot0 = 0.22, BobberDot1 = 0.22, BobberDot2 = 0.22, BobberDot3 = 0.22 }
				for _, p in ipairs(entry.bobber:GetChildren()) do
					local off = p:IsA("BasePart") and offsets[p.Name]
					if off then
						local cf = p.CFrame
						-- keep each part's XZ (dots/gloss sit off-axis)
						p.CFrame = cf - cf.Position
							+ Vector3.new(cf.Position.X, entry.bobberPos.Y + off + bob, cf.Position.Z)
					end
				end
			end
			-- fish shadows circle the bobber; on bite they dart in tight
			if entry.shadows and entry.bobberPos and entry.phase ~= "idle" then
				local kids = entry.shadows:GetChildren()
				for i = 1, math.floor(#kids / 2) do
					local shBody, shTail = kids[(i - 1) * 2 + 1], kids[(i - 1) * 2 + 2]
					if shBody and shTail then
						local speed = entry.phase == "bite" and 2.6 or entry.phase == "nibble" and 1.5 or (0.55 + i * 0.22)
						local radius = entry.phase == "bite" and 1.6 or entry.phase == "nibble" and 2.3 or (3.2 + i * 1.5)
						local a = now * speed + i * 2.1 + (player.UserId % 5)
						local p = entry.bobberPos + Vector3.new(math.cos(a) * radius, -0.38, math.sin(a) * radius)
						local yaw = math.atan2(-(-math.sin(a)), -(math.cos(a)))
						local wig = math.sin(now * 7 + i * 2) * 0.3
						shBody.CFrame = CFrame.new(p) * CFrame.Angles(0, yaw + wig * 0.4, 0)
						shTail.CFrame = CFrame.new(p) * CFrame.Angles(0, yaw, 0)
							* CFrame.new(0, 0, 1.45 + i * 0.3) * CFrame.Angles(0, wig, 0)
					end
				end
			end
			-- deckhand trickle income (only while actively fishing: AFK
			-- standing must not farm lifetime/prestige overnight)
			if entry.data.helper > 0 and entry.lastActiveAt and now - entry.lastActiveAt < 60 then
				entry.helperTimer = entry.helperTimer + 0.25
				if entry.helperTimer >= 20 then
					entry.helperTimer = 0
					local best = entry.data.unlocked.deep and "deep"
						or (entry.data.unlocked.sunset and "sunset" or "start")
					local pay = math.floor(HELPER_PAY[best] * (1.9 ^ (entry.data.helper - 1))
						* prestigeMultOf(entry.data) + 0.5)
					entry.data.coins = entry.data.coins + pay
					entry.data.lifetime = entry.data.lifetime + pay
					entry.helperPayouts = entry.helperPayouts + 1
					local npcPos = entry.helperNpc and entry.helperNpc.pos or ZONE_CENTERS.start
					fx(player, "sell", pay, npcPos + Vector3.new(0, 5.5, 0))
					if entry.helperPayouts % 3 == 1 then
						toast(player, "Your deckhand sold his catch: +" .. pay .. " coins")
					end
					checkProgress(player)
					syncLeaderstats(player)
					sendState(player)
				end
			end
			if tickCount % 4 == 0 then -- 1s: lifetime playtime + milestones
				entry.data.playSeconds = entry.data.playSeconds + 1
				checkPlayMilestones(player)
			end
			-- 1s state refresh keeps combo bar / objective / golden timer live
			if tickCount % 4 == 0 then sendState(player) end
		end
	end
end)

---------------------------------------------------------------- ambient animation
task.spawn(function()
	local ambientTick = 0
	while true do
		task.wait(0.1)
		local now = os.clock()
		ambientTick = ambientTick + 1
		local slowTick = ambientTick % 3 == 0 -- foam/clouds ~3.3Hz
		local halfTick = ambientTick % 2 == 0 -- shadows/crabs 5Hz
		for _, boat in ipairs(anim.boats) do
			local bob = math.sin(now * 0.85 + boat.ph) * 0.34
			local roll = math.sin(now * 0.7 + boat.ph) * 0.035
			local pitch = math.cos(now * 0.6 + boat.ph) * 0.025
			local cf = boat.base * CFrame.new(0, bob, 0) * CFrame.Angles(pitch, 0, roll)
			for _, item in ipairs(boat.parts) do
				item.p.CFrame = cf * item.off
			end
		end
		for _, gull in ipairs(anim.gulls) do
			local ang = now * gull.speed + gull.ph
			local pos = Vector3.new(gull.cx + math.cos(ang) * gull.r,
				gull.h + math.sin(now * 0.9 + gull.ph) * 1.6,
				gull.cz + math.sin(ang) * gull.r)
			local dirSign = gull.speed >= 0 and 1 or -1
			local yaw = math.atan2(-(-math.sin(ang) * dirSign), -(math.cos(ang) * dirSign))
			local flap = math.sin(now * 7 + gull.ph) * 0.55
			local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0.18 * dirSign)
			gull.body.CFrame = cf
			gull.head.CFrame = cf * CFrame.new(0, 0.28, -1.0)
			gull.beak.CFrame = cf * CFrame.new(0, 0.22, -1.55) * CFrame.Angles(0, math.pi, 0)
			gull.wingL.CFrame = cf * CFrame.new(-1.35, 0.15, 0) * CFrame.Angles(0, 0, flap)
			gull.wingR.CFrame = cf * CFrame.new(1.35, 0.15, 0) * CFrame.Angles(0, 0, -flap)
		end
		for _, f in ipairs(slowTick and anim.foam or {}) do
			local fy = f.crest and -2.12 or (f.sparkle and -2.16 or -2.18)
			f.p.CFrame = CFrame.new(f.x + math.sin(now * 0.32 + f.ph) * 2.4, fy,
				f.z + math.cos(now * 0.21 + f.ph) * 1.4)
			if f.sparkle then f.p.Transparency = 0.62 + math.sin(now * 2.7 + f.ph * 3) * 0.22 end
		end
		for _, cloud in ipairs(slowTick and anim.clouds or {}) do
			cloud.x = cloud.x + cloud.speed * 0.1
			if cloud.x > 150 then cloud.x = -150 end
			for _, item in ipairs(cloud.parts) do
				item.p.CFrame = CFrame.new(Vector3.new(cloud.x, cloud.y, cloud.z) + item.off)
			end
		end
		for _, flag in ipairs(anim.flags) do
			if flag.flame then
				local s = 1 + math.sin(now * 11 + flag.ph) * 0.22
				flag.p.Size = Vector3.new(0.95 * s, 1.5 * (2 - s) * 0.72, 0.95 * s)
			else
				flag.p.CFrame = flag.base * CFrame.Angles(math.sin(now * 2.6 + flag.ph) * 0.28, 0, 0)
			end
		end
		-- lighthouse beams sweep the sea
		beamPivot.angle = beamPivot.angle + 0.045
		for i, b in ipairs(beamPivot.beams) do
			local a = beamPivot.angle + (i - 1) * math.pi
			local dir = Vector3.new(math.sin(a), -0.06, math.cos(a))
			local centre = beamPivot.pos + dir * 27
			b.CFrame = CFrame.lookAt(centre, centre + dir)
		end
		if ambientTick % 40 == 0 then -- W4: capped helpers claim freed rig slots
			for plr, e in pairs(playersData) do
				if e.helperRigCapped and e.data.helper > 0 and not e.helperNpc then
					refreshHelperNpc(plr)
				end
			end
		end
		-- NPC idle: gentle bob; fishers sway rod arm; vendor waves
		for _, rig in ipairs(anim.npcs) do
			if rig.model and rig.model.Parent then
				if ambientTick % 5 == 0 then -- 0.5s: phrase range + anim distance cull
					local best = 999
					for plr in pairs(playersData) do
						local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
						if r then best = math.min(best, (r.Position - rig.pos).Magnitude) end
					end
					rig.nearDist = best
					if rig.nameLabel then
						if best >= 17 then
							rig.nameLabel.Text = rig.baseName
						elseif rig.chatter then
							-- pair chatter: shared 4.5s clock, speakers alternate;
							-- the listener shows their name (no double-talk)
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
				-- perf cap: far rigs (and empty servers) skip per-part animation
				-- W2 helper scaling: far helpers animate at half rate when
				-- many players bring deckhands (culling radius unchanged)
				local helperHalfRate = rig.isHelper and (rig.nearDist or 999) > 35
					and ambientTick % 2 == 1 and now >= (rig.reactUntil or 0)
				if ((rig.nearDist or 999) > 115 and now >= (rig.reactUntil or 0)) or helperHalfRate then
					-- still blink-cheap: nothing moves this tick
				else
				local reacting = now >= (rig.reactAt or 0) and now < (rig.reactUntil or 0)
				local bob = math.sin(now * (reacting and 9 or 1.7) + rig.phase) * (reacting and 0.22 or 0.07)
				if rig.eyelids then -- blink ~0.13s every ~3.7s, phase-offset per rig
					local blink = ((now + rig.phase) % 3.7) < 0.13
					for _, lid in ipairs(rig.eyelids) do lid.Transparency = blink and 0 or 1 end
				end
				for p, baseCf in pairs(rig.base) do
					if p.Parent then p.CFrame = baseCf + Vector3.new(0, bob, 0) end
				end
				if rig.role == "fish" then
					local sway = math.sin(now * 1.15 + rig.phase) * 0.16 + 0.5 -- +X = arm forward
					local shoulder = rig.shoulderR + Vector3.new(0, bob, 0)
					rig.armR.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(sway, 0, 0) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulder) * (rig.base[rig.armR] + Vector3.new(0, bob, 0))
					rig.handR.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(sway, 0, 0) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulder) * (rig.base[rig.handR] + Vector3.new(0, bob, 0))
					if rig.rodParts then
						for _, rp in ipairs(rig.rodParts) do
							if rp.Parent then
								rp.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
									* CFrame.Angles(sway, 0, 0) * CFrame.Angles(0, -rig.yaw, 0)
									* CFrame.new(-shoulder) * (rig.rodBase[rp] + Vector3.new(0, bob, 0))
							end
						end
					end
				elseif rig.role == "wave" then
					local wave = 2.5 + math.sin(now * 5.2) * 0.45 -- up-and-out, not across head
					local shoulder = rig.shoulderR + Vector3.new(0, bob, 0)
					rig.armR.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(0, 0, wave) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulder) * (rig.base[rig.armR] + Vector3.new(0, bob, 0))
					rig.handR.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
						* CFrame.Angles(0, 0, wave) * CFrame.Angles(0, -rig.yaw, 0)
						* CFrame.new(-shoulder) * (rig.base[rig.handR] + Vector3.new(0, bob, 0))
				end
				if reacting then -- cheer: both arms up; clap/shrug: arms out, bounce
					local lift = rig.reactKind == "cheer" and 2.45
						or (1.15 + math.sin(now * 13 + rig.phase) * 0.4)
					for _, arm in ipairs({ rig.armR, rig.handR }) do
						local shoulder = rig.shoulderR + Vector3.new(0, bob, 0)
						arm.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
							* CFrame.Angles(0, 0, lift) * CFrame.Angles(0, -rig.yaw, 0)
							* CFrame.new(-shoulder) * (rig.base[arm] + Vector3.new(0, bob, 0))
					end
					for _, arm in ipairs({ rig.armL, rig.handL }) do
						local shoulder = rig.shoulderL + Vector3.new(0, bob, 0)
						arm.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
							* CFrame.Angles(0, 0, -lift) * CFrame.Angles(0, -rig.yaw, 0)
							* CFrame.new(-shoulder) * (rig.base[arm] + Vector3.new(0, bob, 0))
					end
					if rig.rodParts then -- rod follows the cheer, line stays attached-ish
						for _, rp in ipairs(rig.rodParts) do
							if rp.Parent and rig.rodBase[rp] then
								local shoulder = rig.shoulderR + Vector3.new(0, bob, 0)
								rp.CFrame = CFrame.new(shoulder) * CFrame.Angles(0, rig.yaw, 0)
									* CFrame.Angles(0, 0, lift * 0.55) * CFrame.Angles(0, -rig.yaw, 0)
									* CFrame.new(-shoulder) * (rig.rodBase[rp] + Vector3.new(0, bob, 0))
							end
						end
					end
				end
			end
			end
		end
		for _, shadow in ipairs(halfTick and anim.shadows or {}) do
			local ang = now * shadow.speed + shadow.ph
			local pos = Vector3.new(shadow.cx + math.cos(ang) * shadow.r, -2.32,
				shadow.cz + math.sin(ang) * shadow.r)
			local dirSign = shadow.speed >= 0 and 1 or -1
			local yaw = math.atan2(-(-math.sin(ang) * dirSign), -(math.cos(ang) * dirSign))
			local wiggle = math.sin(now * 6 + shadow.ph) * 0.22
			shadow.body.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw + wiggle * 0.4, 0)
			shadow.tail.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
				* CFrame.new(0, 0, 1.7 * shadow.size) * CFrame.Angles(0, wiggle, 0)
		end
		for _, crab in ipairs(halfTick and anim.crabs or {}) do
			local side = math.sin(now * 0.42 + crab.ph) * 4.2
			local bobY = math.abs(math.sin(now * 7 + crab.ph)) * 0.09
			for p, off in pairs(crab.parts) do
				p.CFrame = CFrame.new(Vector3.new(crab.x + side, bobY, crab.z) + off)
					* CFrame.Angles(0, math.cos(now * 0.42 + crab.ph) * 0.35, 0)
			end
		end
		if pelican.head then
			pelican.head.CFrame = pelican.baseHead
				* CFrame.Angles(math.sin(now * 0.8) * 0.14, math.sin(now * 0.45) * 0.5, 0)
		end
		-- fishing spot discs breathe; rings bob above the shaft
		for i, spot in ipairs(slowTick and spots or {}) do
			if spot.disc then
				spot.disc.Transparency = 0.22 + math.sin(now * 2.4 + i * 0.8) * 0.13
			end
			if spot.ring then
				spot.ring.CFrame = CFrame.new(spot.pos.X, spot.ringY + math.sin(now * 1.9 + i * 0.9) * 0.32, spot.pos.Z)
			end
		end
	end
end)

-- a fish leaps near the pier every few seconds (pure ambience)
task.spawn(function()
	while true do
		task.wait(rng:NextNumber(6, 13))
		local side = rng:NextNumber() < 0.5 and -1 or 1
		local from = Vector3.new(side * rng:NextNumber(13, 24), -2.0, rng:NextNumber(16, 150))
		local species = { "Minnow", "Koi", "Snapper", "Mackerel" }
		local name = species[rng:NextInteger(1, #species)]
		splash(from + Vector3.new(0, 0.3, 0), false)
		local fish = ball(Workspace, "JumpingFish", Vector3.new(0.65, 0.8, 2.0), from,
			SPECIES_COLOR[name], Enum.Material.SmoothPlastic, false)
		fish.CanQuery = false
		local tail = wedge(Workspace, "JumpingFishTail", Vector3.new(0.2, 1.0, 0.85), from,
			SPECIES_COLOR[name], Enum.Material.SmoothPlastic, false)
		tail.CanQuery = false
		local start = os.clock()
		local dur = 0.85
		local dirZ = rng:NextNumber(-7, 7)
		while os.clock() - start < dur do
			local t = (os.clock() - start) / dur
			local pos = from + Vector3.new(0, math.sin(t * math.pi) * 4.6, dirZ * t)
			local cf = CFrame.new(pos) * CFrame.Angles(math.cos(t * math.pi) * 0.95, 0, math.sin(t * 20) * 0.3)
			fish.CFrame = cf
			tail.CFrame = cf * CFrame.new(0, 0, 1.35) * CFrame.Angles(0, math.sin(t * 24) * 0.5, 0)
			task.wait(0.03)
		end
		splash(from + Vector3.new(0, 0.3, dirZ), false)
		fish:Destroy()
		tail:Destroy()
	end
end)

---------------------------------------------------------------- join / leave / save
local joiningPlayers = {}
local function onPlayerAdded(player)
	if playersData[player] or joiningPlayers[player] then return end
	joiningPlayers[player] = true
	local data, noSave, lockId, lockBlocked = loadData(player) -- yields (claim/retry)
	joiningPlayers[player] = nil
	if departed[player] then
		departed[player] = nil
		releaseClaim(player, lockId) -- left during load: free the claim
		return
	end
	playersData[player] = {
		data = data, noSave = noSave, lockId = lockId, lockBlocked = lockBlocked,
		lastActiveAt = nil, -- set on first cast/reel/sell
		carry = data.carry or 0, carryValue = data.carryValue or 0, -- resume basket
		phase = "idle", token = 0, biteAt = 0, castPos = nil, castArea = nil,
		bobber = nil, bobberPos = nil, lastCastAt = 0,
		combo = 0, comboAt = 0, helperNpc = nil, helperTimer = 0, helperPayouts = 0,
		lastCodeAt = -10, codeFails = 0,
	}
	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local coins = Instance.new("IntValue"); coins.Name = "Coins"; coins.Value = math.clamp(data.coins, 0, 2000000000); coins.Parent = stats
	local level = Instance.new("IntValue"); level.Name = "Level"; level.Value = math.clamp(data.level, 0, 2000000000); level.Parent = stats
	local fish = Instance.new("IntValue"); fish.Name = "Fish"; fish.Value = math.clamp(data.total, 0, 2000000000); fish.Parent = stats
	stats.Parent = player

	player.CharacterAdded:Connect(function()
		if VEH.driver == player then VEH.exit(player, false, true) end
		task.wait(0.15)
		local entry = playersData[player]
		if entry and entry.phase ~= "idle" then
			endCast(player, entry, "idle")
			toast(player, "Cast lost - your basket of fish is safe")
		end
		applyWalkSpeed(player)
		buildRod(player)
		sendState(player)
		sendPhase(player, "idle")
	end)
	if player.Character then
		applyWalkSpeed(player)
		buildRod(player)
	end
	refreshHelperNpc(player)
	checkProgress(player)
	checkPlayMilestones(player) -- grants any crossed-but-unclaimed on load
	sendState(player)
	sendPhase(player, "idle")
	if data.total == 0 then
		toast(player, "Welcome! Follow the gold marker to a glowing spot, then HOLD Left Mouse to cast.")
	elseif not lockBlocked then -- W3 resume clarity: where am I, what next
		task.delay(1.5, function()
			if playersData[player] then
				toast(player, "Welcome back! Lv" .. data.level .. " - " .. data.coins
					.. " coins - " .. data.total .. " fish caught. Gold marker = your next goal.")
			end
		end)
	end
	if data.dailyLastDay ~= utcDay() then
		task.delay(data.total == 0 and 14 or 4, function()
			if playersData[player] then toast(player, "Your daily reward is ready - tap REWARDS!") end
		end)
	end
	if lockBlocked then
		task.spawn(function()
			task.wait(2)
			if playersData[player] then toast(player, LOCK_TOAST) end
		end)
	end
	if data.prestige > 0 then
		toast(player, "Fishing Legend x" .. data.prestige .. " - fish worth x" .. string.format("%.2f", prestigeMultOf(data)))
	end
end

R6.onPlayerAdded = onPlayerAdded -- claimQuest self-heal hook (above)
Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerAdded, player) end

Players.PlayerRemoving:Connect(function(player)
	if VEH.driver == player then VEH.exit(player, false, true) end
	if VEH.passenger == player and VEH.exitPassenger then VEH.exitPassenger(player, false, true) end
	R6.onLeave(player) -- round 6 crew detach (partner notified)
	departed[player] = true
	local entry = playersData[player]
	if entry then
		entry.token = entry.token + 1
		clearBobber(entry)
		dropHelperNpc(entry)
	end
	saveData(player, true) -- final save releases the session lock
	playersData[player] = nil
	task.delay(35, function() departed[player] = nil end)
end)

task.spawn(function()
	while true do
		task.wait(120)
		for player in pairs(playersData) do saveData(player) task.wait(0.4) end
	end
end)

game:BindToClose(function()
	for player, entry in pairs(playersData) do
		saveData(player, true) -- queues behind any in-flight save
		local waited = 0
		while entry.saving and waited < 25 do -- shutdown must not kill the queued write
			task.wait(0.25); waited = waited + 0.25
		end
	end
end)

---------------------------------------------------------------- DETAIL WAVE D1 (2026-12-31 worker D)
-- Vibrant spawn dressing: bait-shop striped awning, flower planters,
-- beach umbrellas/towels, pennant strings, channel buoys. All
-- non-collidable, off corridor/spot pads (collision stays 100%).
do
	local cols = { Color3.fromRGB(255, 90, 120), Color3.fromRGB(255, 190, 40),
		Color3.fromRGB(90, 220, 200), Color3.fromRGB(255, 130, 60), Color3.fromRGB(150, 120, 255) }
	-- striped awning over bait-shop front (24,-19.9) with scallops
	for i = 0, 8 do
		part(world, "D1BaitAwning", Vector3.new(2.05, 0.3, 5.8),
			Vector3.new(16.2 + i * 2.0, 8.9, -17.6),
			i % 2 == 0 and Color3.fromRGB(230, 90, 60) or Color3.fromRGB(255, 248, 232),
			Enum.Material.Fabric, false, 0, Vector3.new(16, 0, 0))
		ball(world, "D1BaitScallop", Vector3.new(1.9, 0.9, 0.5),
			Vector3.new(16.2 + i * 2.0, 8.05, -15.0),
			i % 2 == 0 and Color3.fromRGB(230, 90, 60) or Color3.fromRGB(255, 248, 232),
			Enum.Material.Fabric, false)
	end
	for _, px in ipairs({ 15.6, 32.4 }) do
		cyl(world, "D1AwningPole", 8.2, 0.42, Vector3.new(px, 4.1, -15.2), WOOD_DARK, Enum.Material.Wood, false)
	end
	-- flower planters flanking spawn boardwalk
	for bi, bed in ipairs({ { -8.5, -32 }, { 8.5, -32 }, { -8.5, -20 }, { 8.5, -20 }, { -11, -8 }, { 11, -8 } }) do
		cyl(world, "D1Planter", 1.5, 4.4, Vector3.new(bed[1], 0.75, bed[2]),
			Color3.fromRGB(200, 110, 70), Enum.Material.Concrete, false)
		ball(world, "D1Shrub", Vector3.new(3.1, 1.7, 3.1), Vector3.new(bed[1], 2.0, bed[2]),
			Color3.fromRGB(64, 175, 100), Enum.Material.Grass, false)
		for i = 1, 7 do
			local a = i / 7 * math.pi * 2 + bi
			ball(world, "D1Bloom", Vector3.new(0.8, 0.7, 0.8),
				Vector3.new(bed[1] + math.cos(a) * 1.5, 2.7, bed[2] + math.sin(a) * 1.5),
				cols[(i + bi) % 5 + 1], Enum.Material.SmoothPlastic, false)
		end
	end
	-- beach umbrellas + towels + coolers on the sand flanks
	for ui, u in ipairs({ { -17, -16, Color3.fromRGB(255, 90, 90) }, { 17, -34, Color3.fromRGB(60, 180, 230) },
			{ -18, -36, Color3.fromRGB(255, 190, 40) } }) do
		cyl(world, "D1UmbrellaPole", 6.4, 0.32, Vector3.new(u[1], 3.2, u[2]), WOOD_LIGHT, Enum.Material.Wood, false)
		for i = 0, 7 do
			local a = i / 8 * math.pi * 2
			wedge(world, "D1UmbrellaSeg", Vector3.new(2.6, 0.28, 4.6),
				Vector3.new(u[1] + math.cos(a) * 2.2, 6.7 - math.abs(math.sin(a)) * 0.2, u[2] + math.sin(a) * 2.2),
				i % 2 == 0 and u[3] or Color3.fromRGB(255, 248, 232), Enum.Material.Fabric, false,
				Vector3.new(0, -math.deg(a), 14))
		end
		ball(world, "D1UmbrellaTip", Vector3.new(0.6, 0.6, 0.6), Vector3.new(u[1], 7.3, u[2]), u[3], Enum.Material.SmoothPlastic, false)
		part(world, "D1Towel", Vector3.new(3.4, 0.16, 6.2), Vector3.new(u[1] + 2.8, 0.35, u[2] + 1),
			cols[ui % 5 + 1], Enum.Material.Fabric, false, 0, Vector3.new(0, ui * 24, 0))
		part(world, "D1TowelStripe", Vector3.new(3.4, 0.2, 0.9), Vector3.new(u[1] + 2.8, 0.38, u[2] + 1),
			Color3.fromRGB(255, 248, 232), Enum.Material.Fabric, false, 0, Vector3.new(0, ui * 24, 0))
		part(world, "D1Cooler", Vector3.new(1.9, 1.5, 1.3), Vector3.new(u[1] - 2.4, 0.95, u[2] + 2),
			Color3.fromRGB(240, 245, 250), Enum.Material.SmoothPlastic, false)
		part(world, "D1CoolerLid", Vector3.new(2.0, 0.35, 1.4), Vector3.new(u[1] - 2.4, 1.85, u[2] + 2),
			u[3], Enum.Material.SmoothPlastic, false)
	end
	-- pennant strings across spawn boardwalk
	for _, row in ipairs({ { -11, 11, -17, 12.4 }, { -12, 12, -4, 12.6 } }) do
		for i = 0, 11 do
			local t = i / 11
			wedge(world, "D1Pennant", Vector3.new(0.95, 1.35, 0.14),
				Vector3.new(row[1] + (row[2] - row[1]) * t, row[4] - math.sin(t * math.pi) * 1.5 - 0.9, row[3]),
				cols[i % 5 + 1], Enum.Material.Fabric, false, Vector3.new(180, 90, 0))
		end
	end
	-- channel buoys bobbing flanks (static, emissive tips)
	for i, bp2 in ipairs({ { -20, 8 }, { 20, 16 }, { -22, 40 }, { 22, 48 }, { -24, 84 }, { 24, 96 } }) do
		ball(world, "D1Buoy", Vector3.new(2.0, 1.7, 2.0), Vector3.new(bp2[1], -0.6, bp2[2]),
			i % 2 == 0 and Color3.fromRGB(255, 90, 70) or Color3.fromRGB(255, 200, 60),
			Enum.Material.SmoothPlastic, false)
		cyl(world, "D1BuoyBand", 0.5, 2.1, Vector3.new(bp2[1], -0.5, bp2[2]),
			Color3.fromRGB(255, 248, 232), Enum.Material.SmoothPlastic, false)
		ball(world, "D1BuoyTip", Vector3.new(0.55, 0.55, 0.55), Vector3.new(bp2[1], 0.65, bp2[2]),
			Color3.fromRGB(255, 240, 180), Enum.Material.Neon, false)
	end
end


---------------------------------------------------------------- DETAIL WAVE D2 (worker D)
-- Bright bait-shop interior: cream wainscot, posters, paper lanterns,
-- hanging fish mobile, counter bunting, patterned rug, plant.
-- Shop centre (24,-27); walls x 14.9/33.1, z -34.1/-19.9. Decor only.
do
	local cols = { Color3.fromRGB(255, 120, 90), Color3.fromRGB(255, 200, 80),
		Color3.fromRGB(110, 220, 170), Color3.fromRGB(120, 190, 255), Color3.fromRGB(255, 140, 190) }
	-- cream wainscot panels on back + side walls (lower half was flat teal)
	for i = 0, 5 do
		part(world, "D2Wainscot", Vector3.new(2.7, 3.2, 0.18), Vector3.new(16.8 + i * 2.9, 2.2, -33.6),
			Color3.fromRGB(250, 240, 216), Enum.Material.WoodPlanks, false)
	end
	part(world, "D2WainscotRail", Vector3.new(17.6, 0.35, 0.24), Vector3.new(24, 3.95, -33.6),
		Color3.fromRGB(230, 140, 70), Enum.Material.Wood, false)
	for i = 0, 4 do
		part(world, "D2WainscotSide", Vector3.new(0.18, 3.2, 2.7), Vector3.new(32.6, 2.2, -32 + i * 2.9),
			Color3.fromRGB(250, 240, 216), Enum.Material.WoodPlanks, false)
	end
	-- posters with fish silhouettes on back wall
	for i, px in ipairs({ 18.5, 24, 29.5 }) do
		part(world, "D2PosterFrame", Vector3.new(4.4, 5.2, 0.22), Vector3.new(px, 6.8, -33.65),
			WOOD_DARK, Enum.Material.Wood, false)
		part(world, "D2Poster", Vector3.new(3.8, 4.6, 0.26), Vector3.new(px, 6.8, -33.6),
			Color3.fromRGB(255, 246, 224), Enum.Material.SmoothPlastic, false)
		ball(world, "D2PosterFish", Vector3.new(2.6, 1.3, 0.3), Vector3.new(px - 0.3, 7.3, -33.4),
			cols[i], Enum.Material.SmoothPlastic, false)
		wedge(world, "D2PosterTail", Vector3.new(0.9, 1.3, 0.3), Vector3.new(px + 1.35, 7.3, -33.4),
			cols[i], Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 90))
		ball(world, "D2PosterEye", Vector3.new(0.28, 0.28, 0.32), Vector3.new(px - 1.15, 7.55, -33.4),
			Color3.fromRGB(24, 32, 44), Enum.Material.SmoothPlastic, false)
		part(world, "D2PosterBar", Vector3.new(2.8, 0.45, 0.3), Vector3.new(px, 5.35, -33.4),
			Color3.fromRGB(70, 90, 110), Enum.Material.Wood, false)
	end
	-- paper lanterns + cords across ceiling
	for i, lx in ipairs({ 18, 22, 26, 30 }) do
		cyl(world, "D2LanternCord", 1.8, 0.09, Vector3.new(lx, 8.6, -27), WOOD_DARK, Enum.Material.Fabric, false)
		ball(world, "D2PaperLantern", Vector3.new(1.5, 1.25, 1.5), Vector3.new(lx, 7.4, -27),
			cols[i], Enum.Material.Neon, false, 0.12)
	end
	-- hanging fish mobile near door
	for i = 1, 5 do
		local mx = 21 + i * 1.3
		local my = 6.4 - (i % 2) * 0.7
		cyl(world, "D2MobileCord", 8.8 - my, 0.07, Vector3.new(mx, (8.8 + my) / 2, -21.5),
			WOOD_DARK, Enum.Material.Fabric, false)
		ball(world, "D2MobileFish", Vector3.new(1.5, 0.75, 0.4), Vector3.new(mx, my, -21.5),
			cols[i], Enum.Material.Neon, false, 0.08)
		wedge(world, "D2MobileTail", Vector3.new(0.55, 0.8, 0.35), Vector3.new(mx + 0.95, my, -21.5),
			cols[i], Enum.Material.SmoothPlastic, false, Vector3.new(0, 0, 90))
	end
	-- counter-front bunting (counter L west; front faces aisle +x)
	for i = 0, 7 do
		wedge(world, "D2CounterPennant", Vector3.new(0.14, 1.15, 0.95),
			Vector3.new(19.6, 2.5, -32.5 + i * 1.35), cols[i % 5 + 1], Enum.Material.Fabric, false,
			Vector3.new(180, 0, 0))
	end
	-- patterned rug in aisle centre (thin, non-collidable)
	part(world, "D2Rug", Vector3.new(7.5, 0.12, 9), Vector3.new(24.5, 0.68, -26),
		Color3.fromRGB(38, 150, 170), Enum.Material.Fabric, false)
	for i = -2, 2 do
		part(world, "D2RugStripe", Vector3.new(7.5, 0.14, 0.8), Vector3.new(24.5, 0.7, -26 + i * 1.9),
			i % 2 == 0 and Color3.fromRGB(255, 220, 150) or Color3.fromRGB(255, 140, 110),
			Enum.Material.Fabric, false)
	end
	-- plant + watering can by door
	cyl(world, "D2PlantPot", 1.7, 2.1, Vector3.new(30.8, 1.45, -21.8), Color3.fromRGB(200, 100, 60), Enum.Material.Concrete, false)
	for i = 1, 6 do
		local a = i / 6 * math.pi * 2
		wedge(world, "D2PlantLeaf", Vector3.new(0.65, 2.5, 0.22),
			Vector3.new(30.8 + math.cos(a) * 0.75, 3.4, -21.8 + math.sin(a) * 0.75),
			Color3.fromRGB(60, 185, 105), Enum.Material.Grass, false, Vector3.new(0, -math.deg(a), 22))
	end
	cyl(world, "D2WaterCan", 1.2, 1.3, Vector3.new(29.2, 1.2, -21.2), Color3.fromRGB(90, 180, 220), Enum.Material.Metal, false)
	beam(world, "D2WaterSpout", Vector3.new(29.2, 1.5, -21.2), Vector3.new(30.3, 2.1, -21.6), 0.22,
		Color3.fromRGB(90, 180, 220), Enum.Material.Metal, false)
end


---------------------------------------------------------------- DETAIL WAVE D3 (worker D)
-- Horizon beach huts + hot-air balloon, pier-rail pennant strings,
-- spot-side flower pots (off pads), crab models on the sand.
if false then -- hub-compact: DetailF mini props OFF
	local cols = { Color3.fromRGB(255, 110, 90), Color3.fromRGB(90, 200, 230),
		Color3.fromRGB(255, 200, 80), Color3.fromRGB(120, 220, 160), Color3.fromRGB(255, 140, 190) }
	-- colourful beach huts on both shores (horizon dressing)
	for hi, hut in ipairs({ { -52, -30 }, { -58, -8 }, { 54, -38 }, { 60, -14 }, { -56, 22 }, { 58, 30 } }) do
		local col = cols[hi % 5 + 1]
		part(world, "D3Hut", Vector3.new(11, 8, 9), Vector3.new(hut[1], 4, hut[2]),
			col, Enum.Material.WoodPlanks, false)
		wedge(world, "D3HutRoof", Vector3.new(13, 4.5, 11), Vector3.new(hut[1], 10.2, hut[2]),
			Color3.fromRGB(250, 244, 228), Enum.Material.Fabric, false)
		part(world, "D3HutDoor", Vector3.new(2.6, 5, 0.4),
			Vector3.new(hut[1], 2.5, hut[2] + (hut[1] < 0 and 4.6 or -4.6)),
			Color3.fromRGB(70, 90, 110), Enum.Material.Wood, false)
		part(world, "D3HutWindow", Vector3.new(2.4, 2.4, 0.4),
			Vector3.new(hut[1] + 3.2, 5.2, hut[2] + (hut[1] < 0 and 4.6 or -4.6)),
			Color3.fromRGB(255, 236, 180), Enum.Material.Glass, false)
		for i = 0, 4 do -- striped hut awning
			part(world, "D3HutAwning", Vector3.new(1.7, 0.25, 3.6),
				Vector3.new(hut[1] - 3.4 + i * 1.7, 6.4, hut[2] + (hut[1] < 0 and 5.8 or -5.8)),
				i % 2 == 0 and col or Color3.fromRGB(255, 248, 232), Enum.Material.Fabric, false,
				0, Vector3.new(hut[1] < 0 and 16 or -16, 0, 0))
		end
	end
	-- hot-air balloon over the bay (striped envelope, basket, ropes)
	do
		local bx, by, bz = -64, 52, 70
		for i = 0, 7 do
			local a = i / 8 * math.pi * 2
			ball(world, "D3BalloonSeg", Vector3.new(7.5, 15, 7.5),
				Vector3.new(bx + math.cos(a) * 4.6, by, bz + math.sin(a) * 4.6),
				i % 2 == 0 and Color3.fromRGB(255, 110, 90) or Color3.fromRGB(255, 220, 130),
				Enum.Material.Fabric, false)
		end
		ball(world, "D3BalloonTop", Vector3.new(9, 6, 9), Vector3.new(bx, by + 7.5, bz),
			Color3.fromRGB(90, 200, 230), Enum.Material.Fabric, false)
		part(world, "D3BalloonBasket", Vector3.new(4.6, 3.6, 4.6), Vector3.new(bx, by - 13, bz),
			WOOD, Enum.Material.WoodPlanks, false)
		for _, s in ipairs({ -1, 1 }) do for _, t in ipairs({ -1, 1 }) do
			beam(world, "D3BalloonRope", Vector3.new(bx + s * 2, by - 11.2, bz + t * 2),
				Vector3.new(bx + s * 5.5, by - 5.5, bz + t * 5.5), 0.22, WOOD_DARK, Enum.Material.Fabric, false)
		end end
	end
	-- pennant strings along Sunny pier rails (above rail, off spots)
	for _, side in ipairs({ -1, 1 }) do
		for i = 0, 16 do
			local z = 8 + i * 3.4
			wedge(world, "D3RailPennant", Vector3.new(0.14, 1.25, 0.95),
				Vector3.new(side * 13.2, 5.6 - math.sin(i / 16 * math.pi * 4) * 0.35, z),
				cols[i % 5 + 1], Enum.Material.Fabric, false, Vector3.new(180, 0, 0))
		end
	end
	-- flower pots between Sunny spots (x=+-12.6 rail line, off pads)
	for pi, pz in ipairs({ 12, 27, 42, 57 }) do
		for _, side in ipairs({ -1, 1 }) do
			cyl(world, "D3SpotPot", 1.4, 2.3, Vector3.new(side * 12.4, 1.3, pz),
				Color3.fromRGB(200, 110, 70), Enum.Material.Concrete, false)
			ball(world, "D3SpotShrub", Vector3.new(2.2, 1.5, 2.2), Vector3.new(side * 12.4, 2.6, pz),
				Color3.fromRGB(64, 175, 100), Enum.Material.Grass, false)
			for i = 1, 5 do
				local a = i / 5 * math.pi * 2 + pi
				ball(world, "D3SpotBloom", Vector3.new(0.6, 0.55, 0.6),
					Vector3.new(side * 12.4 + math.cos(a) * 0.95, 3.25, pz + math.sin(a) * 0.95),
					cols[(i + pi) % 5 + 1], Enum.Material.SmoothPlastic, false)
			end
		end
	end
	-- crab models on sand flanks
	for _, crab in ipairs({ { -13, -30, 20 }, { 14, -38, -35 }, { -15, -12, 60 } }) do
		local cx, cz, ry = crab[1], crab[2], crab[3]
		ball(world, "D3CrabBody", Vector3.new(2.2, 1.0, 1.7), Vector3.new(cx, 0.75, cz),
			Color3.fromRGB(240, 90, 60), Enum.Material.SmoothPlastic, false)
		for _, s in ipairs({ -1, 1 }) do
			ball(world, "D3CrabClaw", Vector3.new(0.95, 0.8, 0.95), Vector3.new(cx + s * 1.5, 0.8, cz + 1.1),
				Color3.fromRGB(255, 120, 70), Enum.Material.SmoothPlastic, false)
			for leg = 0, 2 do
				beam(world, "D3CrabLeg", Vector3.new(cx + s * 1.0, 0.7, cz - 0.5 + leg * 0.55),
					Vector3.new(cx + s * 2.1, 0.25, cz - 0.9 + leg * 0.7), 0.2,
					Color3.fromRGB(220, 80, 55), Enum.Material.SmoothPlastic, false)
			end
			cyl(world, "D3CrabEyeStalk", 0.8, 0.16, Vector3.new(cx + s * 0.45, 1.55, cz + 0.7),
				Color3.fromRGB(220, 80, 55), Enum.Material.SmoothPlastic, false)
			ball(world, "D3CrabEye", Vector3.new(0.34, 0.34, 0.34), Vector3.new(cx + s * 0.45, 2.0, cz + 0.7),
				Color3.fromRGB(24, 32, 44), Enum.Material.SmoothPlastic, false)
		end
	end
end

---------------------------------------------------------------- DETAIL WAVE E2 (deep round)
-- Striped lighthouse horizon, market fish eyes/fins, bait rod rack.
do
	local cols = { Color3.fromRGB(255, 110, 90), Color3.fromRGB(90, 200, 230),
		Color3.fromRGB(255, 200, 80), Color3.fromRGB(120, 220, 160) }
	-- lighthouse on west horizon rocks (striped tower, lamp room, beam cone)
	do
		local lx, lz = -112, 172
		ball(world, "E2LightRock", Vector3.new(30, 10, 24), Vector3.new(lx, -2, lz),
			Color3.fromRGB(110, 116, 128), Enum.Material.Slate, false)
		for i = 0, 4 do
			cyl(world, "E2LightBand", 7, 11 - i * 0.9, Vector3.new(lx, 6 + i * 7, lz),
				i % 2 == 0 and Color3.fromRGB(240, 84, 70) or Color3.fromRGB(255, 248, 232),
				Enum.Material.SmoothPlastic, false)
		end
		cyl(world, "E2LightRoom", 5, 7.5, Vector3.new(lx, 43.5, lz), Color3.fromRGB(255, 230, 150), Enum.Material.Neon, false)
		wedge(world, "E2LightRoof", Vector3.new(10, 5, 10), Vector3.new(lx, 48.5, lz),
			Color3.fromRGB(52, 72, 96), Enum.Material.Slate, false)
		wedge(world, "E2LightBeam", Vector3.new(3, 3, 44), Vector3.new(lx + 22, 43.5, lz + 8),
			Color3.fromRGB(255, 240, 180), Enum.Material.Neon, false, Vector3.new(0, -18, 0), 0.72)
	end
	-- market fish detail: eyes + dorsal fins on the ice-bed fish
	for i = 1, 6 do
		local fx = -23.6 + i * 1.75
		ball(world, "E2FishEye", Vector3.new(0.22, 0.22, 0.22), Vector3.new(fx + 0.3, 4.35, -25.75),
			Color3.fromRGB(20, 28, 40), Enum.Material.SmoothPlastic, false)
		wedge(world, "E2FishFin", Vector3.new(0.16, 0.65, 0.9), Vector3.new(fx, 4.65, -24.9),
			cols[i % 4 + 1], Enum.Material.SmoothPlastic, false, Vector3.new(180, 0, 0))
	end
	-- bait-shop interior rod rack on east wall (visible through door)
	for i = 0, 4 do
		local rz = -31 + i * 1.9
		beam(world, "E2RodRackRod", Vector3.new(32.2, 1.2, rz), Vector3.new(31.4, 7.6, rz), 0.14,
			cols[i % 4 + 1], Enum.Material.Wood, false)
		cyl(world, "E2RodReel", 0.35, 0.85, Vector3.new(31.9, 2.6, rz), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false)
		ball(world, "E2RodLure", Vector3.new(0.4, 0.55, 0.4), Vector3.new(31.45, 6.9, rz), cols[(i + 1) % 4 + 1], Enum.Material.Neon, false)
	end
	part(world, "E2RodRackBar", Vector3.new(0.35, 0.4, 9.5), Vector3.new(31.7, 5.4, -27.2), WOOD_DARK, Enum.Material.Wood, false)
end


---------------------------------------------------------------- DETAIL WAVE F (deep round 2)
-- Modeled life + zone identity, visual-only (collide=false everywhere):
-- F1 pelicans on water pilings, draped net, life-ring posts, anchor,
--    tackle boxes + fish buckets by the bait shop, gull flock.
-- F2 Sunset kelp + foam arcs; Deep jellyfish (neon bells/tentacles).
-- F3 horizon sun disc + rays over Deep water (vibrant focal point).
do
	local cols = { Color3.fromRGB(255, 110, 90), Color3.fromRGB(90, 200, 230),
		Color3.fromRGB(255, 200, 80), Color3.fromRGB(120, 220, 160) }
	local WHITE = Color3.fromRGB(255, 250, 240)
	local INK = Color3.fromRGB(24, 32, 44)
	-- F1 pelican: piling + body/head/long beak/wings/legs/eye
	local function pelican(x, z, yaw)
		cyl(world, "FPiling", 7.5, 1.15, Vector3.new(x, 0.6, z), WOOD_DARK, Enum.Material.Wood, false)
		cyl(world, "FPilingWrap", 0.5, 1.35, Vector3.new(x, 3.4, z), Color3.fromRGB(196, 170, 120), Enum.Material.SmoothPlastic, false)
		local c, sn = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
		local function at(dx, dy, dz) return Vector3.new(x + dx * c + dz * sn, dy, z - dx * sn + dz * c) end
		for _, s in ipairs({ -0.35, 0.35 }) do
			beam(world, "FPelicanLeg", at(s, 4.35, 0), at(s, 5.05, 0.1), 0.16, Color3.fromRGB(240, 150, 70), Enum.Material.SmoothPlastic, false)
		end
		ball(world, "FPelicanBody", Vector3.new(1.7, 1.5, 2.7), at(0, 5.75, 0), WHITE, Enum.Material.SmoothPlastic, false)
		for _, s in ipairs({ -1, 1 }) do
			wedge(world, "FPelicanWing", Vector3.new(0.35, 1.15, 2.3), at(s * 0.85, 5.95, -0.25),
				Color3.fromRGB(214, 226, 238), Enum.Material.SmoothPlastic, false, Vector3.new(0, yaw, s * 14))
		end
		beam(world, "FPelicanNeck", at(0, 6.15, 1.05), at(0, 7.15, 1.45), 0.52, WHITE, Enum.Material.SmoothPlastic, false)
		ball(world, "FPelicanHead", Vector3.new(0.95, 0.9, 1.05), at(0, 7.45, 1.55), WHITE, Enum.Material.SmoothPlastic, false)
		wedge(world, "FPelicanBeak", Vector3.new(0.42, 0.5, 2.3), at(0, 7.2, 3.05),
			Color3.fromRGB(255, 160, 60), Enum.Material.SmoothPlastic, false, Vector3.new(180, yaw, 0))
		ball(world, "FPelicanPouch", Vector3.new(0.55, 0.7, 1.5), at(0, 6.85, 2.6),
			Color3.fromRGB(255, 190, 110), Enum.Material.SmoothPlastic, false)
		for _, s in ipairs({ -1, 1 }) do
			ball(world, "FPelicanEye", Vector3.new(0.17, 0.17, 0.17), at(s * 0.42, 7.6, 1.85), INK, Enum.Material.SmoothPlastic, false)
		end
	end
	pelican(-16.5, 16, 35); pelican(16.5, 38, -40); pelican(-19.5, 86, 55); pelican(22.5, 140, -55)
	-- F1 draped fishing net between two water posts (grid + cork floats)
	do
		local x, z1, z2 = -16.5, 46, 60
		for _, z in ipairs({ z1, z2 }) do
			cyl(world, "FNetPost", 8, 0.8, Vector3.new(x, 1.2, z), WOOD_DARK, Enum.Material.Wood, false)
			ball(world, "FNetPostCap", Vector3.new(0.85, 0.85, 0.85), Vector3.new(x, 5.4, z), cols[1], Enum.Material.SmoothPlastic, false)
		end
		for i = 0, 7 do
			local z = z1 + i * 2
			local sag = math.sin(i / 7 * math.pi) * 0.85
			beam(world, "FNetV", Vector3.new(x, 5.0 - sag, z), Vector3.new(x, 1.1 - sag * 0.4, z),
				0.07, Color3.fromRGB(235, 240, 230), Enum.Material.Fabric, false)
			ball(world, "FNetCork", Vector3.new(0.55, 0.55, 0.55), Vector3.new(x, 5.15 - sag, z),
				cols[i % 4 + 1], Enum.Material.SmoothPlastic, false)
			ball(world, "FNetWeight", Vector3.new(0.34, 0.44, 0.34), Vector3.new(x, 0.95 - sag * 0.4, z),
				Color3.fromRGB(90, 100, 115), Enum.Material.Metal, false)
		end
		for r = 0, 3 do
			local y = 1.6 + r * 1.1
			beam(world, "FNetH", Vector3.new(x, y, z1), Vector3.new(x, y - 0.5, (z1 + z2) / 2), 0.07, Color3.fromRGB(235, 240, 230), Enum.Material.Fabric, false)
			beam(world, "FNetH", Vector3.new(x, y - 0.5, (z1 + z2) / 2), Vector3.new(x, y, z2), 0.07, Color3.fromRGB(235, 240, 230), Enum.Material.Fabric, false)
		end
	end
	-- F1 life-ring posts (segmented ring, red/white) flanking Sunny pier
	local function lifeRing(x, z)
		cyl(world, "FLifePost", 6.4, 0.7, Vector3.new(x, 1.4, z), WOOD_DARK, Enum.Material.Wood, false)
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2
			cyl(world, "FLifeRingSeg", 0.85, 0.62,
				Vector3.new(x, 4.9 + math.sin(a) * 1.25, z + math.cos(a) * 1.25),
				i % 3 == 0 and Color3.fromRGB(240, 70, 60) or WHITE, Enum.Material.SmoothPlastic, false,
				Vector3.new(math.deg(a), 0, 0))
		end
	end
	lifeRing(16.5, 8); lifeRing(-16.5, 64)
	-- F1 anchor + chain on the west beach approach (off dock lane)
	do
		local x, z = -13.5, -40
		beam(world, "FAnchorShaft", Vector3.new(x, 0.5, z), Vector3.new(x + 1.2, 4.6, z), 0.42, Color3.fromRGB(70, 84, 102), Enum.Material.Metal, false)
		beam(world, "FAnchorBar", Vector3.new(x + 0.35, 3.7, z - 1.7), Vector3.new(x + 0.35, 3.7, z + 1.7), 0.34, Color3.fromRGB(70, 84, 102), Enum.Material.Metal, false)
		for _, s in ipairs({ -1, 1 }) do
			wedge(world, "FAnchorFluke", Vector3.new(1.5, 1.7, 0.4), Vector3.new(x + s * 1.55, 0.95, z),
				Color3.fromRGB(84, 100, 120), Enum.Material.Metal, false, Vector3.new(0, 0, s * 38))
		end
		cyl(world, "FAnchorRing", 0.3, 1.15, Vector3.new(x + 1.35, 5.15, z), Color3.fromRGB(150, 164, 182), Enum.Material.Metal, false, Vector3.new(0, 0, 0))
		for i = 0, 6 do
			ball(world, "FChainLink", Vector3.new(0.5, 0.34, 0.72),
				Vector3.new(x + 1.7 + i * 0.85, 4.7 - i * 0.62, z + math.sin(i * 1.4) * 0.35),
				Color3.fromRGB(110, 122, 140), Enum.Material.Metal, false)
		end
	end
	-- F1 tackle boxes + fish buckets by bait-shop west wall (off aisle)
	local function tackle(x, z, col, yaw)
		part(world, "FTackleBox", Vector3.new(2.3, 1.15, 1.5), Vector3.new(x, 1.15, z), col, Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, yaw, 0))
		part(world, "FTackleLid", Vector3.new(2.45, 0.42, 1.62), Vector3.new(x, 1.92, z), WHITE, Enum.Material.SmoothPlastic, false, 0, Vector3.new(0, yaw, 0))
		beam(world, "FTackleHandle", Vector3.new(x - 0.75, 2.15, z), Vector3.new(x, 2.75, z), 0.14, INK, Enum.Material.Metal, false)
		beam(world, "FTackleHandle", Vector3.new(x, 2.75, z), Vector3.new(x + 0.75, 2.15, z), 0.14, INK, Enum.Material.Metal, false)
		for _, s in ipairs({ -0.7, 0.7 }) do
			part(world, "FTackleLatch", Vector3.new(0.34, 0.5, 0.14), Vector3.new(x + s, 1.72, z + 0.82), Color3.fromRGB(240, 200, 90), Enum.Material.Metal, false)
		end
	end
	tackle(13.5, -31.5, cols[1], 12); tackle(13.7, -28.4, cols[2], -8); tackle(-12.6, -33.5, cols[3], 20)
	local function fishBucket(x, z, col)
		cyl(world, "FBucket", 1.7, 1.85, Vector3.new(x, 1.35, z), col, Enum.Material.Metal, false)
		cyl(world, "FBucketRim", 0.28, 2.0, Vector3.new(x, 2.25, z), WHITE, Enum.Material.Metal, false)
		for i = 0, 2 do
			wedge(world, "FBucketFishTail", Vector3.new(0.16, 1.15, 0.85),
				Vector3.new(x - 0.5 + i * 0.5, 2.85, z + (i % 2) * 0.4 - 0.2),
				cols[i % 4 + 1], Enum.Material.SmoothPlastic, false, Vector3.new(24 - i * 18, i * 40, 0))
		end
	end
	fishBucket(13.2, -34.6, cols[2]); fishBucket(-14.4, -31.2, cols[4])
	-- F1 gull flock in a V over the channel (body + swept wings + beak)
	for i = 0, 6 do
		local side = i == 0 and 0 or (i % 2 == 0 and 1 or -1)
		local rank = math.ceil(i / 2)
		local gx, gy, gz = side * rank * 5.5, 30 + rank * 1.1, 58 - rank * 6
		ball(world, "FGullBody", Vector3.new(0.85, 0.7, 2.1), Vector3.new(gx, gy, gz), WHITE, Enum.Material.SmoothPlastic, false)
		ball(world, "FGullHead", Vector3.new(0.62, 0.58, 0.68), Vector3.new(gx, gy + 0.28, gz + 1.15), WHITE, Enum.Material.SmoothPlastic, false)
		wedge(world, "FGullBeak", Vector3.new(0.24, 0.26, 0.85), Vector3.new(gx, gy + 0.2, gz + 1.85),
			Color3.fromRGB(255, 170, 60), Enum.Material.SmoothPlastic, false, Vector3.new(180, 0, 0))
		for _, s in ipairs({ -1, 1 }) do
			wedge(world, "FGullWing", Vector3.new(3.4, 0.22, 1.15), Vector3.new(gx + s * 1.95, gy + 0.42, gz - 0.15),
				Color3.fromRGB(226, 236, 246), Enum.Material.SmoothPlastic, false, Vector3.new(0, s * -12, s * 17))
		end
	end
	-- F2 kelp strands flanking Sunset dock (stem + leaf blades + bulbs)
	for i = 0, 9 do
		local side = i % 2 == 0 and -1 or 1
		local kx, kz = side * (21 + (i % 3) * 2.4), 72 + i * 4.1
		beam(world, "FKelpStem", Vector3.new(kx, -2.2, kz), Vector3.new(kx + side * 0.8, 1.6, kz + 0.6),
			0.22, Color3.fromRGB(34, 150, 96), Enum.Material.Grass, false)
		for j = 0, 3 do
			wedge(world, "FKelpLeaf", Vector3.new(0.14, 1.7, 0.85),
				Vector3.new(kx + side * (0.3 + j * 0.22), -0.7 + j * 0.75, kz + j * 0.18),
				j % 2 == 0 and Color3.fromRGB(52, 196, 120) or Color3.fromRGB(30, 164, 104),
				Enum.Material.Grass, false, Vector3.new(18, j * 55, side * 24))
		end
		ball(world, "FKelpBulb", Vector3.new(0.62, 0.62, 0.62), Vector3.new(kx + side * 0.85, 1.85, kz + 0.65),
			Color3.fromRGB(255, 210, 90), Enum.Material.SmoothPlastic, false)
	end
	-- F2 foam arcs on open water (flattened white crescents)
	for i = 0, 11 do
		local side = i % 2 == 0 and -1 or 1
		local fx, fz = side * (24 + (i % 4) * 5), 6 + i * 13.5
		for j = 0, 4 do
			local a = (j - 2) * 0.42
			ball(world, "FFoamArc", Vector3.new(2.6, 0.32, 0.95),
				Vector3.new(fx + math.sin(a) * 3.4, -1.95, fz + math.cos(a) * 2.2),
				WHITE, Enum.Material.SmoothPlastic, false)
		end
	end
	-- F2 Deep jellyfish: translucent neon bell + oral arms + tentacles
	for i = 0, 7 do
		local side = i % 2 == 0 and -1 or 1
		local jx, jz = side * (27 + (i % 3) * 4.5), 128 + i * 5.2
		local col = ({ Color3.fromRGB(255, 130, 220), Color3.fromRGB(120, 220, 255),
			Color3.fromRGB(190, 150, 255), Color3.fromRGB(255, 190, 120) })[i % 4 + 1]
		ball(world, "FJellyBell", Vector3.new(3.1, 2.3, 3.1), Vector3.new(jx, 0.05, jz), col, Enum.Material.Neon, false, 0.38)
		ball(world, "FJellyCore", Vector3.new(1.5, 1.2, 1.5), Vector3.new(jx, -0.2, jz), WHITE, Enum.Material.Neon, false, 0.25)
		for t = 0, 5 do
			local a = t / 6 * math.pi * 2
			beam(world, "FJellyTentacle",
				Vector3.new(jx + math.cos(a) * 1.25, -0.85, jz + math.sin(a) * 1.25),
				Vector3.new(jx + math.cos(a) * 1.7, -4.6, jz + math.sin(a) * 1.7),
				0.16, col, Enum.Material.Neon, false)
		end
	end
	-- F3 horizon sun disc + short rays over Deep water
	ball(world, "FSunDisc", Vector3.new(34, 34, 3), Vector3.new(0, 17, 252),
		Color3.fromRGB(255, 196, 84), Enum.Material.Neon, false, 0.12)
	ball(world, "FSunCore", Vector3.new(25, 25, 3.4), Vector3.new(0, 17, 251),
		Color3.fromRGB(255, 226, 140), Enum.Material.Neon, false, 0.05)
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		wedge(world, "FSunRay", Vector3.new(2.6, 9, 1.6),
			Vector3.new(math.cos(a) * 21.5, 17 + math.sin(a) * 21.5, 252),
			Color3.fromRGB(255, 180, 80), Enum.Material.Neon, false,
			Vector3.new(0, 0, math.deg(a) - 90), 0.3)
	end
end

print("[FishingPier] v2 world built: " .. #spots .. " spots, " .. #anim.npcs .. " NPCs")

-- ===== DEEP-G detail loops x3 (non-collide, off-deck / deck edge) =====
;(function() if true then return end -- hub-compact: DEEP-G plaza mini props OFF
	local WHITE2 = Color3.fromRGB(252,252,248)
	-- G1 leaping dolphin pair + sea turtle in the channel
	local function dolphin(x,y,z,dir)
		local col = Color3.fromRGB(96,168,220); local belly = Color3.fromRGB(226,244,252)
		ball(world,"GDolphinBody",Vector3.new(2.0,2.0,6.4),Vector3.new(x,y,z),col,Enum.Material.SmoothPlastic,false)
		ball(world,"GDolphinBelly",Vector3.new(1.65,1.5,5.2),Vector3.new(x,y-0.55,z+0.3*dir),belly,Enum.Material.SmoothPlastic,false)
		wedge(world,"GDolphinBeak",Vector3.new(0.85,0.7,1.9),Vector3.new(x,y+0.15,z+3.9*dir),col,Enum.Material.SmoothPlastic,false,Vector3.new(dir>0 and 180 or 0,0,0))
		wedge(world,"GDolphinDorsal",Vector3.new(0.28,1.7,1.5),Vector3.new(x,y+1.45,z-0.4*dir),col,Enum.Material.SmoothPlastic,false,Vector3.new(0,0,0))
		for _,sd in ipairs({-1,1}) do
			wedge(world,"GDolphinFin",Vector3.new(2.2,0.28,1.1),Vector3.new(x+sd*1.55,y-0.5,z+1.2*dir),col,Enum.Material.SmoothPlastic,false,Vector3.new(0,sd*-18,sd*22))
			wedge(world,"GDolphinFluke",Vector3.new(1.9,0.28,1.25),Vector3.new(x+sd*1.05,y+0.35,z-3.55*dir),col,Enum.Material.SmoothPlastic,false,Vector3.new(0,sd*24,sd*-14))
			ball(world,"GDolphinEye",Vector3.new(0.34,0.34,0.34),Vector3.new(x+sd*0.92,y+0.55,z+2.45*dir),Color3.fromRGB(24,34,52),Enum.Material.SmoothPlastic,false)
		end
		for i=1,6 do ball(world,"GDolphinSplash",Vector3.new(1.15,0.5,1.15),Vector3.new(x+math.sin(i*2.4)*2.6,-1.9,z-3*dir+math.cos(i*2.4)*2.2),WHITE2,Enum.Material.SmoothPlastic,false) end
	end
	dolphin(31, 1.8, 46, 1); dolphin(-33, 1.2, 96, -1)
	do local x, z = 27, 78 -- turtle
		ball(world,"GTurtleShell",Vector3.new(5.6,2.2,6.8),Vector3.new(x,-1.15,z),Color3.fromRGB(64,168,110),Enum.Material.SmoothPlastic,false)
		ball(world,"GTurtleShellTop",Vector3.new(4.2,1.7,5.2),Vector3.new(x,-0.55,z),Color3.fromRGB(92,196,128),Enum.Material.Grass,false)
		for i=0,5 do local a=i*1.05
			ball(world,"GTurtleSpot",Vector3.new(1.05,0.5,1.05),Vector3.new(x+math.cos(a)*1.7,0.18,z+math.sin(a)*2.1),Color3.fromRGB(46,138,92),Enum.Material.SmoothPlastic,false)
		end
		ball(world,"GTurtleHead",Vector3.new(1.7,1.5,1.9),Vector3.new(x,-0.9,z+4.3),Color3.fromRGB(120,214,150),Enum.Material.SmoothPlastic,false)
		for _,sd in ipairs({-1,1}) do
			ball(world,"GTurtleEye",Vector3.new(0.36,0.36,0.36),Vector3.new(x+sd*0.62,-0.45,z+5.05),Color3.fromRGB(24,34,52),Enum.Material.SmoothPlastic,false)
			wedge(world,"GTurtleFlipper",Vector3.new(3.0,0.4,1.5),Vector3.new(x+sd*3.5,-1.55,z+2.0),Color3.fromRGB(92,196,128),Enum.Material.SmoothPlastic,false,Vector3.new(0,sd*-24,sd*16))
			wedge(world,"GTurtleFlipperB",Vector3.new(2.4,0.4,1.3),Vector3.new(x+sd*3.3,-1.6,z-2.6),Color3.fromRGB(92,196,128),Enum.Material.SmoothPlastic,false,Vector3.new(0,sd*24,sd*12))
		end
	end
	-- G2 crab-pot stack + coiled rope at pier edge (clear of centre corridor)
	do local x, z = -12.6, 16
		for lvl=0,2 do
			local y = 1.55 + lvl*2.05; local w = 4.6 - lvl*0.5
			part(world,"GCrabPot",Vector3.new(w,1.9,w*0.82),Vector3.new(x,y,z),Color3.fromRGB(150,104,62),Enum.Material.Wood,false,0,Vector3.new(0,lvl*13,0))
			for i=0,4 do part(world,"GCrabPotSlat",Vector3.new(w+0.15,0.24,0.3),Vector3.new(x,y-0.75+i*0.38,z+w*0.42),WOOD_DARK,Enum.Material.Wood,false) end
			ball(world,"GCrabPotBuoy",Vector3.new(0.95,0.95,0.95),Vector3.new(x+w/2+0.5,y+0.4,z),Color3.fromRGB(255,110,90),Enum.Material.SmoothPlastic,false)
		end
		for i=0,2 do cyl(world,"GRopeCoil",0.42,2.9-i*0.45,Vector3.new(x+4.6,0.95+i*0.4,z+1.6),Color3.fromRGB(214,188,140),Enum.Material.Fabric,false) end
		ball(world,"GCrab",Vector3.new(1.7,0.85,1.35),Vector3.new(x+4.4,1.05,z-2.4),Color3.fromRGB(240,92,70),Enum.Material.SmoothPlastic,false)
		for _,sd in ipairs({-1,1}) do
			ball(world,"GCrabClaw",Vector3.new(0.85,0.7,0.85),Vector3.new(x+4.4+sd*1.25,1.25,z-3.35),Color3.fromRGB(255,128,92),Enum.Material.SmoothPlastic,false)
			ball(world,"GCrabEye",Vector3.new(0.3,0.55,0.3),Vector3.new(x+4.4+sd*0.42,1.85,z-3.0),WHITE2,Enum.Material.SmoothPlastic,false)
			for i=0,2 do beam(world,"GCrabLeg",Vector3.new(x+4.4+sd*0.8,0.95,z-2.9+i*0.65),Vector3.new(x+4.4+sd*2.0,0.62,z-3.3+i*0.8),0.2,Color3.fromRGB(214,76,58),Enum.Material.SmoothPlastic,false) end
		end
	end
	-- G3 rainbow arc over Deep water (vibrant horizon, segmented bands)
	for band=0,4 do
		local col = ({Color3.fromRGB(255,92,92),Color3.fromRGB(255,170,60),Color3.fromRGB(255,224,90),Color3.fromRGB(92,220,140),Color3.fromRGB(92,180,255)})[band+1]
		local R = 62 - band*3.4
		for i=0,26 do
			local a = i/26*math.pi
			ball(world,"GRainbow",Vector3.new(5.6,3.1,2.2),Vector3.new(math.cos(a)*R,2+math.sin(a)*R*0.72,238),col,Enum.Material.Neon,false,0.42)
		end
	end
	for _,cx in ipairs({-62,62}) do
		for i=0,4 do ball(world,"GRainbowCloud",Vector3.new(9-i*0.9,4.2,6),Vector3.new(cx+(i-2)*4.4,3.2+(i%2)*1.6,238),WHITE2,Enum.Material.SmoothPlastic,false,0.12) end
	end
	print("[DeepG] fishing detail ready")
end)()

-- ===== DEEP-H detail loops x3 (off-deck water / deck edge, non-collide) =====
;(function() if true then return end -- hub-compact: DEEP-H plaza mini props OFF
 local CREAM=Color3.fromRGB(255,244,220); local CORAL=Color3.fromRGB(255,92,72)
 local TEAL=Color3.fromRGB(16,190,200); local GOLD=Color3.fromRGB(255,196,64)
 local NAVY=Color3.fromRGB(24,42,84)
 -- H1 modeled sailboat west water: hull, stripes, mast, sails, rigging, crew bench
 do local x,z=-34,30
  ball(world,"HBoatHull",Vector3.new(7.5,4.2,20),Vector3.new(x,-1.2,z),CORAL,Enum.Material.Wood,false)
  ball(world,"HBoatStripe",Vector3.new(7.9,1.1,20.4),Vector3.new(x,0.35,z),CREAM,Enum.Material.Wood,false)
  part(world,"HBoatDeck",Vector3.new(6.4,0.6,17),Vector3.new(x,1.15,z),Color3.fromRGB(196,150,96),Enum.Material.WoodPlanks,false)
  wedge(world,"HBoatBow",Vector3.new(6.8,3.6,5.5),Vector3.new(x,-0.4,z+11.5),CORAL,Enum.Material.Wood,false,Vector3.new(0,180,0))
  cyl(world,"HBoatMast",19,0.65,Vector3.new(x,10.5,z+1),Color3.fromRGB(120,80,48),Enum.Material.Wood,false)
  part(world,"HBoatBoom",Vector3.new(0.4,0.4,10.5),Vector3.new(x,3.4,z-3.6),Color3.fromRGB(120,80,48),Enum.Material.Wood,false)
  for i=0,4 do -- striped mainsail segments (tapered)
   part(world,"HBoatSail",Vector3.new(0.22,3.1,9.6-i*1.7),Vector3.new(x,5.2+i*3.05,z-3.4+i*0.85),i%2==0 and CREAM or TEAL,Enum.Material.Fabric,false) end
  for i=0,3 do
   part(world,"HBoatJib",Vector3.new(0.22,3.4,6.8-i*1.5),Vector3.new(x,5.6+i*3.3,z+5.6-i*0.75),i%2==0 and GOLD or CREAM,Enum.Material.Fabric,false) end
  beam(world,"HBoatRigF",Vector3.new(x,19.6,z+1),Vector3.new(x,2.2,z+12.8),0.16,NAVY,Enum.Material.Fabric,false)
  beam(world,"HBoatRigB",Vector3.new(x,19.6,z+1),Vector3.new(x,2.2,z-9.5),0.16,NAVY,Enum.Material.Fabric,false)
  part(world,"HBoatFlag",Vector3.new(0.18,1.7,3.6),Vector3.new(x,20.4,z-0.8),CORAL,Enum.Material.Fabric,false)
  for _,s in ipairs({-1,1}) do
   part(world,"HBoatBench",Vector3.new(1.6,0.5,7),Vector3.new(x+s*2.3,1.9,z-4),Color3.fromRGB(150,104,62),Enum.Material.Wood,false)
   ball(world,"HBoatBuoy",Vector3.new(1.5,1.5,1.5),Vector3.new(x+s*5.2,-1.7,z+6),s<0 and GOLD or TEAL,Enum.Material.SmoothPlastic,false) end
  part(world,"HBoatCrate",Vector3.new(3,2.2,3),Vector3.new(x,2.6,z-7.5),Color3.fromRGB(170,120,72),Enum.Material.Wood,false)
  for i=1,4 do ball(world,"HBoatFish",Vector3.new(0.8,0.6,2.2),Vector3.new(x-0.8+(i%2)*1.6,3.95,z-8.2+math.floor(i/2)*1.4),Color3.fromRGB(140,200,230),Enum.Material.SmoothPlastic,false) end
 end
 -- H2 fish-market stall east deck edge: awning, counter, iced fish, scales, crates
 do local x,z=10.5,26
  for _,s in ipairs({{-1,-1},{1,-1},{-1,1},{1,1}}) do
   part(world,"HStallPost",Vector3.new(0.55,8.6,0.55),Vector3.new(x+s[1]*4.6,4.3,z+s[2]*3.2),Color3.fromRGB(120,80,48),Enum.Material.Wood,false) end
  for i=0,7 do part(world,"HStallAwning",Vector3.new(1.55,0.3,8.6),Vector3.new(x-5.4+i*1.55,9.0,z),i%2==0 and TEAL or CREAM,Enum.Material.Fabric,false,0,Vector3.new(0,0,7)) end
  part(world,"HStallCounter",Vector3.new(10.4,2.6,4.6),Vector3.new(x,1.9,z+1.2),Color3.fromRGB(176,124,76),Enum.Material.WoodPlanks,false)
  part(world,"HStallIce",Vector3.new(9.8,0.55,4.0),Vector3.new(x,3.45,z+1.2),Color3.fromRGB(225,246,255),Enum.Material.Glass,false)
  local fishCols={Color3.fromRGB(140,200,230),Color3.fromRGB(255,150,120),Color3.fromRGB(255,205,90),Color3.fromRGB(170,230,180)}
  for i=1,10 do local fx=x-4.2+(i-1)%5*2.1; local fz=z+0.2+math.floor((i-1)/5)*2.0
   ball(world,"HStallFish",Vector3.new(0.85,0.55,2.5),Vector3.new(fx,3.95,fz),fishCols[1+i%4],Enum.Material.SmoothPlastic,false)
   wedge(world,"HStallTail",Vector3.new(1.0,0.4,0.9),Vector3.new(fx,3.95,fz-1.6),fishCols[1+i%4],Enum.Material.SmoothPlastic,false)
   ball(world,"HStallEye",Vector3.new(0.3,0.3,0.3),Vector3.new(fx+0.35,4.2,fz+0.95),NAVY,Enum.Material.SmoothPlastic,false) end
  cyl(world,"HStallScalePole",4.2,0.35,Vector3.new(x+5.6,5.2,z+1),NAVY,Enum.Material.Metal,false)
  part(world,"HStallScaleBeam",Vector3.new(4.6,0.3,0.3),Vector3.new(x+5.6,7.3,z+1),NAVY,Enum.Material.Metal,false)
  for _,s in ipairs({-1,1}) do
   beam(world,"HStallScaleChain",Vector3.new(x+5.6+s*2.1,7.3,z+1),Vector3.new(x+5.6+s*2.1,5.9,z+1),0.12,NAVY,Enum.Material.Metal,false)
   cyl(world,"HStallScalePan",0.35,2.3,Vector3.new(x+5.6+s*2.1,5.75,z+1),GOLD,Enum.Material.Metal,false) end
  for i=0,2 do part(world,"HStallCrate",Vector3.new(3.2,2.0,3.2),Vector3.new(x-7.2,1.0+i*2.05,z+2.5),Color3.fromRGB(170,120,72),Enum.Material.Wood,false,0,Vector3.new(0,i*12,0)) end
 end
 -- H3 buoy lighthouse + foam arcs east water
 do local x,z=34,38
  cyl(world,"HBuoyBase",2.2,7.5,Vector3.new(x,-1.6,z),CORAL,Enum.Material.Metal,false)
  cyl(world,"HBuoyStripe",1.6,6.2,Vector3.new(x,0.2,z),CREAM,Enum.Material.Metal,false)
  cyl(world,"HBuoyTower",7.5,3.6,Vector3.new(x,4.6,z),CORAL,Enum.Material.Metal,false)
  cyl(world,"HBuoyBand",1.4,3.9,Vector3.new(x,6.4,z),CREAM,Enum.Material.Metal,false)
  ball(world,"HBuoyLamp",Vector3.new(2.6,2.6,2.6),Vector3.new(x,9.6,z),Color3.fromRGB(255,240,170),Enum.Material.Neon,false)
  wedge(world,"HBuoyRoof",Vector3.new(4.6,2.4,4.6),Vector3.new(x,11.8,z),NAVY,Enum.Material.Metal,false)
  for i=0,11 do local a=i/12*math.pi*2
   ball(world,"HBuoyFoam",Vector3.new(2.6,0.55,1.5),Vector3.new(x+math.cos(a)*6.4,-2.0,z+math.sin(a)*6.4),CREAM,Enum.Material.SmoothPlastic,false,0.25) end
  for i=0,5 do local a=i/6*math.pi*2
   ball(world,"HBuoyGull",Vector3.new(0.9,0.7,1.9),Vector3.new(x+math.cos(a)*3.4,8.6,z+math.sin(a)*3.4),CREAM,Enum.Material.SmoothPlastic,false)
   ball(world,"HBuoyGullHead",Vector3.new(0.65,0.65,0.65),Vector3.new(x+math.cos(a)*3.4,9.25,z+math.sin(a)*3.4+0.8),CREAM,Enum.Material.SmoothPlastic,false) end
 end
 print("[DeepH] fishing detail ready")
end)()

-- ===== DEEP-I detail loops x3 (off-deck water; deck corridor untouched) =====
;(function() if true then return end -- hub-compact: DEEP-I plaza mini props OFF
 local CREAM=Color3.fromRGB(255,244,220); local CORAL=Color3.fromRGB(255,92,72)
 local TEAL=Color3.fromRGB(16,190,200); local GOLD=Color3.fromRGB(255,196,64)
 local NAVY=Color3.fromRGB(24,42,84); local PINK=Color3.fromRGB(255,110,180)
 -- I1 shrimp trawler east water: hull, cabin, net booms, hanging nets, buoys
 do local x,z=36,16 -- loop2: in spawn frame edge
  ball(world,"ITrawlHull",Vector3.new(8.5,4.6,22),Vector3.new(x,-1.4,z),TEAL,Enum.Material.Wood,false)
  ball(world,"ITrawlStripe",Vector3.new(8.9,1.2,22.4),Vector3.new(x,0.4,z),GOLD,Enum.Material.Wood,false)
  part(world,"ITrawlDeck",Vector3.new(7.2,0.6,18),Vector3.new(x,1.3,z),Color3.fromRGB(196,150,96),Enum.Material.WoodPlanks,false)
  part(world,"ITrawlCabin",Vector3.new(6.2,4.6,6.5),Vector3.new(x,3.9,z+4.5),CREAM,Enum.Material.Wood,false)
  wedge(world,"ITrawlRoof",Vector3.new(7.2,2.2,7.6),Vector3.new(x,7.2,z+4.5),CORAL,Enum.Material.Wood,false)
  for _,s in ipairs({-1,1}) do
   part(world,"ITrawlWin",Vector3.new(0.35,1.7,2.2),Vector3.new(x+s*3.2,4.6,z+4.5),Color3.fromRGB(150,225,250),Enum.Material.Glass,false,0.2)
   beam(world,"ITrawlBoom",Vector3.new(x,9.5,z-1),Vector3.new(x+s*11,4.5,z-8),0.45,NAVY,Enum.Material.Metal,false)
   for i=0,4 do beam(world,"ITrawlNet",Vector3.new(x+s*(3+i*1.9),8.6-i*0.95,z-2.6-i*1.35),Vector3.new(x+s*(3+i*1.9),2.2,z-2.6-i*1.35),0.14,CREAM,Enum.Material.Fabric,false) end
   for i=0,3 do ball(world,"ITrawlFloat",Vector3.new(1.1,1.1,1.1),Vector3.new(x+s*(4+i*2.2),1.6,z-4-i*1.5),i%2==0 and CORAL or GOLD,Enum.Material.SmoothPlastic,false) end
  end
  cyl(world,"ITrawlMast",15,0.6,Vector3.new(x,8.5,z-1),Color3.fromRGB(120,80,48),Enum.Material.Wood,false)
  part(world,"ITrawlFlag",Vector3.new(0.18,1.8,4.2),Vector3.new(x,15.8,z-3),PINK,Enum.Material.Fabric,false)
  for i=0,2 do part(world,"ITrawlCrate",Vector3.new(3.2,2.0,3.2),Vector3.new(x-2+i*2.1,2.6,z-7.5),Color3.fromRGB(170,120,72),Enum.Material.Wood,false,0,Vector3.new(0,i*14,0)) end
 end
 -- I2 striped lighthouse west horizon (tall read from spawn, off pier)
 do local x,z=-40,72 -- loop2: nearer horizon read
  cyl(world,"ILightRock",5,15,Vector3.new(x,-3.5,z),Color3.fromRGB(110,108,124),Enum.Material.Slate,false)
  for i=0,4 do cyl(world,"ILightBand",5.2,7.6-i*0.55,Vector3.new(x,1.5+i*5.1,z),i%2==0 and CORAL or CREAM,Enum.Material.Concrete,false) end
  cyl(world,"ILightGallery",1.0,8.6,Vector3.new(x,27.6,z),NAVY,Enum.Material.Metal,false)
  for i=0,9 do local a=i/10*math.pi*2
   cyl(world,"ILightRail",2.0,0.22,Vector3.new(x+math.cos(a)*4.1,29.1,z+math.sin(a)*4.1),NAVY,Enum.Material.Metal,false) end
  cyl(world,"ILightLampRoom",3.6,4.6,Vector3.new(x,29.9,z),Color3.fromRGB(255,240,170),Enum.Material.Glass,false)
  ball(world,"ILightLamp",Vector3.new(2.8,2.8,2.8),Vector3.new(x,29.9,z),Color3.fromRGB(255,244,190),Enum.Material.Neon,false)
  wedge(world,"ILightRoof",Vector3.new(6.4,3.6,6.4),Vector3.new(x,33.6,z),NAVY,Enum.Material.Metal,false)
  part(world,"ILightDoor",Vector3.new(2.0,4.2,0.4),Vector3.new(x,2.2,z+3.9),NAVY,Enum.Material.Wood,false)
  for i=0,11 do local a=i/12*math.pi*2
   ball(world,"ILightFoam",Vector3.new(3.0,0.6,1.7),Vector3.new(x+math.cos(a)*8.6,-2.0,z+math.sin(a)*8.6),CREAM,Enum.Material.SmoothPlastic,false,0.25) end
 end
 -- I3 leaping swordfish + splash east channel (modeled bill/fin/tail)
 do local x,z=26,64
  ball(world,"ISwordBody",Vector3.new(1.9,2.3,11),Vector3.new(x,3.4,z),Color3.fromRGB(70,130,220),Enum.Material.SmoothPlastic,false)
  ball(world,"ISwordBelly",Vector3.new(1.7,1.7,10),Vector3.new(x,2.7,z),CREAM,Enum.Material.SmoothPlastic,false)
  beam(world,"ISwordBill",Vector3.new(x,3.8,z+5.2),Vector3.new(x,4.6,z+10.5),0.55,NAVY,Enum.Material.Metal,false)
  wedge(world,"ISwordDorsal",Vector3.new(0.35,3.4,4.2),Vector3.new(x,6.0,z-0.5),Color3.fromRGB(50,90,190),Enum.Material.SmoothPlastic,false)
  for _,s in ipairs({-1,1}) do
   wedge(world,"ISwordFin",Vector3.new(3.6,0.35,1.8),Vector3.new(x+s*2.2,2.6,z+2.6),Color3.fromRGB(50,90,190),Enum.Material.SmoothPlastic,false,Vector3.new(0,s*28,s*18))
   wedge(world,"ISwordTail",Vector3.new(0.35,4.6,2.6),Vector3.new(x,3.6,z-6.4),Color3.fromRGB(50,90,190),Enum.Material.SmoothPlastic,false,Vector3.new(s*32,0,0))
   ball(world,"ISwordEye",Vector3.new(0.45,0.45,0.45),Vector3.new(x+s*0.95,4.1,z+4.2),NAVY,Enum.Material.SmoothPlastic,false) end
  for i=0,13 do local a=i/14*math.pi*2
   ball(world,"ISwordSplash",Vector3.new(1.5,0.7,1.1),Vector3.new(x+math.cos(a)*5.6,-1.9,z+math.sin(a)*7.6),CREAM,Enum.Material.SmoothPlastic,false,0.2)
   ball(world,"ISwordDrop",Vector3.new(0.65,0.9,0.65),Vector3.new(x+math.sin(i*2.4)*2.6,0.6+(i%4)*0.8,z-4+math.cos(i*1.9)*3.4),Color3.fromRGB(190,238,255),Enum.Material.Glass,false,0.25) end
 end
 print("[DeepI] fishing detail ready")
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
	local ACCENTS = { Color3.fromRGB(46,165,190), Color3.fromRGB(255,200,90), Color3.fromRGB(240,110,90), Color3.fromRGB(90,200,160) }
	local GLASS = Color3.fromRGB(150, 205, 235)
	local CREAM = Color3.fromRGB(246, 240, 226)
	local DARK = Color3.fromRGB(52, 56, 68)
	local folder = Instance.new("Folder"); folder.Name = "FacadeDetail"; folder.Parent = WS
	local dressed, added = 0, 0
	local function trim(wall, sx, sy, sz, ox, oy, oz, col, mat, pitch)
		local p = Instance.new("Part"); p.Name = "FacadeTrim"
		p.Size = Vector3.new(sx, sy, sz); p.Color, p.Material = NATURALIZE(p.Name, col, mat or Enum.Material.SmoothPlastic)
		if p.Material == Enum.Material.Glass then
			p.Transparency = 0.16; p.Reflectance = 0.55 -- solid glossy, not flat card
		end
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
-- Crew D hero-wired model: rod rack + tackle bench west of the
-- fish-market stall (sell lane and pier corridor kept clear).
-- Hero clone (ServerStorage/MuseModels/RodRack) replaces it;
-- part-built below is the fallback. Decorative only: no seat,
-- prompt, collide, query or shadow. Boat stays moored decor.
----------------------------------------------------------------------
;(function()
	local ws0 = game:GetService("Workspace")
	if CONFIG.tryHeroClone("RodRack", ws0, CFrame.new(-31.5, 0, -25)) then return end
	local m = Instance.new("Model"); m.Name = "CrewDRodRack"; m.Parent = ws0

		local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape, tex)
		local q = Instance.new("Part")
		q.Name = name; q.Size = Vector3.new(sx, sy, sz)
		q.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		q.Color, q.Material = NATURALIZE(q.Name, Color3.fromRGB(r, g, b), mat or Enum.Material.SmoothPlastic)
		if shape then q.Shape = shape end
		q.Anchored = true; q.CanCollide = false; q.CanQuery = false
		q.CanTouch = false; q.CastShadow = false
		q.TopSurface = Enum.SurfaceType.Smooth; q.BottomSurface = Enum.SurfaceType.Smooth
		pcall(function() q:SetAttribute("LodDecor", true) end)
		pcall(function() q:SetAttribute("DetailDecor", true) end)
		if tex then pcall(function() q:SetAttribute("TexKind", tex) end) end
		q.Parent = m
		return q
	end

	local cx, cz = -31.5, -25
	-- rack frame: posts, crossbars, feet
	for _, dx in ipairs({ -3.4, 3.4 }) do
		B("CrewDRackPost", 0.55, 6.4, 0.55, cx + dx, 3.2, cz, 102, 72, 44, Enum.Material.Wood)
		B("CrewDRackFoot", 1.6, 0.45, 2.6, cx + dx, 0.25, cz, 84, 58, 36, Enum.Material.WoodPlanks)
	end
	B("CrewDRackBarTop", 7.6, 0.45, 0.45, cx, 5.9, cz, 140, 100, 62, Enum.Material.Wood)
	B("CrewDRackBarLow", 7.6, 0.45, 0.45, cx, 1.5, cz, 140, 100, 62, Enum.Material.Wood)
	-- four leaning rods: blank, handle, reel, guides, line, bobber
	local rodCols = { { 232, 82, 70 }, { 40, 170, 220 }, { 255, 196, 64 }, { 90, 210, 130 } }
	for i = 1, 4 do
		local rx = cx - 2.7 + (i - 1) * 1.8
		local c = rodCols[i]
		B("CrewDRodBlank", 0.22, 7.6, 0.22, rx, 4.1, cz + 0.55, c[1], c[2], c[3], Enum.Material.SmoothPlastic, 0, 9)
		B("CrewDRodHandle", 0.42, 1.7, 0.42, rx - 0.55, 1.15, cz + 0.55, 70, 48, 32, Enum.Material.Wood, 0, 9, Enum.PartType.Cylinder)
		B("CrewDRodReel", 0.85, 0.85, 0.5, rx - 0.28, 2.15, cz + 0.95, 220, 224, 232, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
		B("CrewDRodReelCore", 0.45, 0.45, 0.62, rx - 0.28, 2.15, cz + 0.95, 52, 60, 72, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
		for g = 1, 3 do
			B("CrewDRodGuide", 0.4, 0.4, 0.14, rx + 0.35 + g * 0.42, 3.6 + g * 1.35, cz + 0.55,
				240, 244, 248, Enum.Material.Metal, 0, 0, Enum.PartType.Ball)
		end
		B("CrewDRodLine", 0.07, 3.4, 0.07, rx + 1.62, 6.0, cz + 0.55, 235, 245, 250, Enum.Material.SmoothPlastic)
		B("CrewDRodBobber", 0.55, 0.55, 0.55, rx + 1.62, 4.25, cz + 0.55, 255, 90, 80, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
		B("CrewDRodBobberCap", 0.57, 0.24, 0.57, rx + 1.62, 4.48, cz + 0.55, 255, 252, 244, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	end
	-- tackle bench: top, legs, open tackle box with lure rows
	B("CrewDTackleTop", 6.4, 0.45, 2.6, cx, 2.35, cz + 3.4, 178, 138, 92, Enum.Material.WoodPlanks)
	for _, dx in ipairs({ -2.8, 2.8 }) do for _, dz in ipairs({ -0.9, 0.9 }) do
		B("CrewDTackleLeg", 0.5, 2.2, 0.5, cx + dx, 1.1, cz + 3.4 + dz, 102, 72, 44, Enum.Material.Wood)
	end end
	B("CrewDTackleBox", 3.4, 1.0, 2.0, cx - 1.2, 3.1, cz + 3.4, 40, 170, 220, Enum.Material.SmoothPlastic)
	B("CrewDTackleLid", 3.4, 0.35, 2.0, cx - 1.2, 4.35, cz + 2.55, 28, 130, 180, Enum.Material.SmoothPlastic, 0, 0)
	B("CrewDTackleTray", 3.1, 0.25, 1.7, cx - 1.2, 3.72, cz + 3.4, 235, 245, 250, Enum.Material.SmoothPlastic)
	for i = 1, 6 do
		local c = rodCols[(i % 4) + 1]
		B("CrewDLure", 0.34, 0.3, 0.85, cx - 2.45 + i * 0.46, 3.98, cz + 3.15 + (i % 2) * 0.55,
			c[1], c[2], c[3], Enum.Material.Neon, i * 30, 0, Enum.PartType.Ball)
	end
	-- bait bucket with water + shrimp, landing net leaning on post
	B("CrewDBaitBucket", 1.7, 2.0, 1.7, cx + 2.3, 3.6, cz + 3.4, 255, 170, 40, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
	B("CrewDBaitWater", 1.45, 0.25, 1.45, cx + 2.3, 4.55, cz + 3.4, 90, 200, 235, Enum.Material.Glass, 0, 0, Enum.PartType.Cylinder)
	for i = 1, 4 do
		B("CrewDBaitShrimp", 0.5, 0.32, 0.34, cx + 2.3 + math.sin(i * 1.9) * 0.45, 4.75, cz + 3.4 + math.cos(i * 1.9) * 0.45,
			255, 150, 140, Enum.Material.SmoothPlastic, i * 47, 0, Enum.PartType.Ball)
	end
	B("CrewDNetHandle", 0.3, 6.2, 0.3, cx + 4.35, 3.1, cz + 1.6, 140, 100, 62, Enum.Material.Wood, 0, -13, Enum.PartType.Cylinder)
	B("CrewDNetHoop", 2.5, 2.5, 0.22, cx + 5.15, 6.15, cz + 1.6, 220, 224, 232, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewDNetMesh", 2.2, 2.2, 0.1, cx + 5.15, 6.15, cz + 1.6, 200, 235, 245, Enum.Material.Glass, 0, 0, Enum.PartType.Cylinder)
end)()

----------------------------------------------------------------------
-- Crew D model: catch-of-the-day hanging scale + ice crate east of
-- the Fish Market counter (-8.5,-25; sell pad/boardwalk lanes
-- clear). Hero clone (ServerStorage/MuseModels/MarketScale)
-- replaces it; part-built below is the fallback. Decorative only.
----------------------------------------------------------------------
;(function()
	local ws0 = game:GetService("Workspace")
	if CONFIG.tryHeroClone("MarketScale", ws0, CFrame.new(-8.5, 0, -25)) then return end
	local m = Instance.new("Model"); m.Name = "CrewDMarketScale"; m.Parent = ws0
	local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape)
		local q = Instance.new("Part")
		q.Name = name; q.Size = Vector3.new(sx, sy, sz)
		q.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		q.Color, q.Material = NATURALIZE(q.Name, Color3.fromRGB(r, g, b), mat or Enum.Material.SmoothPlastic)
		if shape then q.Shape = shape end
		q.Anchored = true; q.CanCollide = false; q.CanQuery = false
		q.CanTouch = false; q.CastShadow = false
		q.TopSurface = Enum.SurfaceType.Smooth; q.BottomSurface = Enum.SurfaceType.Smooth
		pcall(function() q:SetAttribute("LodDecor", true) end)
		pcall(function() q:SetAttribute("DetailDecor", true) end)
		q.Parent = m
		return q
	end
	local cx, cz = -8.5, -25
	-- tripod: three splayed legs, cross braces, top hook ring
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2 + 0.5
		B("CrewDScaleLeg", 0.42, 8.6, 0.42, cx + math.cos(a) * 1.5, 4.1, cz + math.sin(a) * 1.5,
			102, 72, 44, Enum.Material.Wood, 0, math.cos(a) * 16)
		B("CrewDScaleFoot", 1.1, 0.35, 1.1, cx + math.cos(a) * 2.6, 0.2, cz + math.sin(a) * 2.6,
			84, 58, 36, Enum.Material.WoodPlanks)
	end
	B("CrewDScaleBraceA", 4.6, 0.3, 0.3, cx, 2.4, cz + 1.2, 140, 100, 62, Enum.Material.Wood, 24)
	B("CrewDScaleBraceB", 4.6, 0.3, 0.3, cx, 2.4, cz - 1.2, 140, 100, 62, Enum.Material.Wood, -24)
	B("CrewDScaleHook", 0.7, 0.7, 0.7, cx, 8.35, cz, 220, 224, 232, Enum.Material.Metal, 0, 0, Enum.PartType.Ball)
	-- dial: rim, face, tick marks, needle, glass
	B("CrewDScaleDialRim", 0.45, 2.5, 2.5, cx, 7.0, cz, 232, 82, 70, Enum.Material.Metal, 90, 0, Enum.PartType.Cylinder)
	B("CrewDScaleDialFace", 0.5, 2.15, 2.15, cx, 7.0, cz + 0.06, 255, 248, 225, Enum.Material.SmoothPlastic, 90, 0, Enum.PartType.Cylinder)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		B("CrewDScaleTick", 0.14, 0.42, 0.1, cx + math.sin(a) * 0.85, 7.0 + math.cos(a) * 0.85, cz + 0.34,
			52, 60, 72, Enum.Material.SmoothPlastic, 0, -math.deg(a))
	end
	B("CrewDScaleNeedle", 0.16, 1.5, 0.1, cx + 0.3, 7.35, cz + 0.36, 232, 82, 70, Enum.Material.Neon, 0, -38)
	B("CrewDScaleDialHub", 0.42, 0.42, 0.42, cx, 7.0, cz + 0.38, 255, 196, 64, Enum.Material.Metal, 0, 0, Enum.PartType.Ball)
	-- chains down to the weighing pan + big catch fish on it
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2
		B("CrewDScaleChain", 0.12, 2.6, 0.12, cx + math.cos(a) * 0.85, 4.9, cz + math.sin(a) * 0.85,
			160, 168, 180, Enum.Material.Metal, 0, math.cos(a) * 20)
	end
	B("CrewDScalePan", 0.35, 3.4, 3.4, cx, 3.55, cz, 190, 198, 210, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	B("CrewDScalePanLip", 0.3, 3.65, 3.65, cx, 3.78, cz, 140, 150, 165, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	B("CrewDCatchBody", 1.15, 1.0, 3.3, cx, 4.35, cz, 250, 140, 60, Enum.Material.SmoothPlastic, 18, 0, Enum.PartType.Ball)
	B("CrewDCatchBelly", 0.95, 0.6, 2.7, cx + 0.28, 4.05, cz + 0.1, 255, 236, 205, Enum.Material.SmoothPlastic, 18, 0, Enum.PartType.Ball)
	B("CrewDCatchTail", 0.28, 1.15, 1.0, cx - 0.55, 4.5, cz - 1.95, 232, 110, 50, Enum.Material.SmoothPlastic, 18)
	B("CrewDCatchDorsal", 0.2, 0.75, 1.5, cx, 5.05, cz - 0.3, 232, 110, 50, Enum.Material.SmoothPlastic, 18)
	for i = 1, 3 do -- scale stripes (procedural texture)
		B("CrewDCatchStripe", 1.22, 1.05, 0.34, cx + (i - 2) * 0.18, 4.38, cz + (i - 2) * 0.85,
			255, 252, 244, Enum.Material.SmoothPlastic, 18, 0, Enum.PartType.Ball)
	end
	B("CrewDCatchEye", 0.3, 0.3, 0.3, cx + 0.62, 4.62, cz + 1.35, 30, 36, 48, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	-- ice crate beside tripod: slatted walls, ice cubes, two fish, tags
	local ix, iz = cx + 3.6, cz + 1.4
	for s = 0, 3 do
		B("CrewDIceCrateSlat", 3.6, 0.42, 0.28, ix, 0.55 + s * 0.62, iz + 1.45, 178, 138, 92, Enum.Material.WoodPlanks)
		B("CrewDIceCrateSlat", 3.6, 0.42, 0.28, ix, 0.55 + s * 0.62, iz - 1.45, 160, 122, 80, Enum.Material.WoodPlanks)
		B("CrewDIceCrateSide", 0.28, 0.42, 3.1, ix - 1.7, 0.55 + s * 0.62, iz, 168, 130, 86, Enum.Material.WoodPlanks)
		B("CrewDIceCrateSide", 0.28, 0.42, 3.1, ix + 1.7, 0.55 + s * 0.62, iz, 186, 146, 98, Enum.Material.WoodPlanks)
	end
	B("CrewDIceBed", 3.3, 0.5, 2.7, ix, 2.35, iz, 220, 242, 252, Enum.Material.Ice)
	for i = 1, 8 do
		B("CrewDIceCube", 0.55, 0.45, 0.55, ix - 1.3 + (i % 4) * 0.85, 2.75, iz - 0.8 + math.floor(i / 4) * 1.5,
			235, 250, 255, Enum.Material.Ice, i * 27)
	end
	for i, fc in ipairs({ { 90, 190, 235 }, { 235, 90, 90 } }) do
		local fx = ix - 0.85 + (i - 1) * 1.7
		B("CrewDIceFish", 0.62, 0.5, 2.2, fx, 2.95, iz, fc[1], fc[2], fc[3], Enum.Material.SmoothPlastic, i * 14 - 7, 0, Enum.PartType.Ball)
		B("CrewDIceFishTail", 0.2, 0.65, 0.7, fx, 3.0, iz - 1.35, fc[1], fc[2], fc[3], Enum.Material.SmoothPlastic, i * 14 - 7)
		B("CrewDIceFishEye", 0.2, 0.2, 0.2, fx + 0.3, 3.12, iz + 0.85, 30, 36, 48, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
		B("CrewDPriceTag", 0.85, 0.6, 0.08, fx, 3.55, iz + 1.15, 255, 248, 225, Enum.Material.SmoothPlastic, 0, -12)
		B("CrewDPriceTagStick", 0.09, 0.8, 0.09, fx, 3.05, iz + 1.15, 120, 90, 60, Enum.Material.Wood)
	end
	-- Crew D detail: fillet board + knife leaning on the tripod leg
	-- (inside the scale footprint, sell lane clear, no sign).
	B("CrewDFilletBoard", 2.6, 0.28, 1.7, cx - 2.7, 1.15, cz + 2.3, 232, 204, 158, Enum.Material.WoodPlanks, 18, 0)
	B("CrewDFilletBoardLeg", 0.35, 1.1, 0.35, cx - 3.7, 0.55, cz + 2.75, 120, 86, 54, Enum.Material.Wood)
	B("CrewDFilletBoardLeg", 0.35, 1.1, 0.35, cx - 1.7, 0.55, cz + 1.85, 120, 86, 54, Enum.Material.Wood)
	B("CrewDFillet", 1.7, 0.32, 0.85, cx - 2.95, 1.45, cz + 2.25, 255, 150, 140, Enum.Material.SmoothPlastic, 18, 0, Enum.PartType.Ball)
	B("CrewDFilletStripe", 1.5, 0.36, 0.28, cx - 2.95, 1.48, cz + 2.25, 255, 236, 220, Enum.Material.SmoothPlastic, 18, 0, Enum.PartType.Ball)
	B("CrewDKnifeBlade", 1.5, 0.1, 0.42, cx - 1.95, 1.42, cz + 2.75, 220, 228, 240, Enum.Material.Metal, 42, 0)
	B("CrewDKnifeHandle", 0.95, 0.28, 0.34, cx - 1.35, 1.45, cz + 3.25, 52, 64, 96, Enum.Material.SmoothPlastic, 42, 0)
	B("CrewDLemon", 0.62, 0.5, 0.62, cx - 3.75, 1.5, cz + 1.85, 255, 220, 70, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	B("CrewDLemonCore", 0.44, 0.54, 0.44, cx - 3.75, 1.52, cz + 1.85, 255, 248, 205, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
end)()
