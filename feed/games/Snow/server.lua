--!nonstrict
--[[
	Snow Shovel Simulator -- SERVER (single Script, ServerScriptService)
	Hub + private per-player job sites (Pressure Wash v8 template
	patterns, fresh winter build). Generous winter hub (~520x420:
	shop, job-board plaza, salt shed, plow-truck yard, frozen park,
	reserved snow lots) and NO job properties in it. Taking a job
	builds that property on demand in a far slot (16 base, auto to
	32), teleports only the owner there, tears it down on
	finish/leave/quit. Two players on the same job get independent
	sites, snow, piles and progress.

	VERB -- scoop-drag-throw (never walk-over-tile):
	  Hold + aim at snow: blade scrapes where you drag; cleared snow
	  fills the shovel load and the load slows you down. Release:
	  throw the load along an arc to your aim point. Snow piles GROW
	  (soft sphere mounds) where loads land. Throwing onto cleared
	  pavement re-covers it; marked dump zones pay a neat-pile bonus.
	  Ice patches want timing chip strikes (rhythm crits). Salt
	  spreader (upgrade) melts ice/snow. Snowblower (late upgrade)
	  clears a swath and sprays an arc to the chute aim. Snowfall
	  slowly re-covers cleared ground during BIG jobs.

	Cleared paths are crisp via client EditableImage snow masks
	(SnowInit/SnowStroke/SnowClear); server keeps invisible
	authoritative coverage nodes for percent/zones/pay/save/resume.
	No uploaded textures, no external asset IDs. Sound hooks are client-side
	with EMPTY placeholder IDs (silent until Bobby supplies licensed IDs).
	Nothing published. Not Studio-playtested (headless QA only).

	Remotes (ReplicatedStorage/Remotes):
	  ScoopAim(hitPos, holding)  client->server ~10/sec while held
	  ThrowSnow(targetPos)       client->server on release
	  ChipStrike(hitPos)         client->server click (ice timing)
	  ModeAim(hitPos, holding)   client->server salt/blower held aim
	  SetMode(mode)              "shovel"|"salt"|"blower"
	  BuyUpgrade(id) / TakeJob(id) / FinishJob() / LeaveJob()
	  StateUpdate(table) / Toast(string)      server->client
	  SnowInit(table) / SnowStroke(table) / SnowClear() server->owner
	  WorkFX(player, kind, a, b) server->all (scrape/throw/salt/blow)
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	EnabledTiers = { big = true, quick = true }, -- flip one false: tier gone
	FinishMinPct = 75,
	BonusAtPct = 50,
	BonusExtrasPct = 80,
	BonusPayMult = 1.15,
	AutosaveInterval = 120,
	DataStoreName = "SnowShovel_v1",
	SaveSurfaceVersion = 1,
	ProgressSaveMinInterval = 8,
	ScoopMinInterval = 0.07,
	ThrowRange = 30,
	SnowfallInterval = 18,     -- BIG jobs: re-cover tick
	SnowfallPerTick = 3,       -- nodes re-covered per tick (pressure, not undo)
	ShopPos = Vector3.new(0, 4, 16), -- hub compact: shop moved in close
	ShopBuyRadius = 52, -- spawn (0,66) is 50 from ShopPos: starter buy must work there
	-- Perf caps (streaming OFF: every built site replicates to everyone,
	-- so caps are the mitigation; build warns past them, never silently)
	HubPartCap = 6700, SitePartCap = 3600, MaxSites = 32, MaxNpcs = 40,
	-- Wave 4: BIG sites are the perf risk (streaming OFF, ~3.2k parts
	-- each replicating to everyone). Cap concurrent BIG sites; extra
	-- BIG takes queue FIFO with a toast, QUICK takes always allowed.
	-- 8 big ~= hub 6.0k + 8x3.2k = ~32k parts worst case.
	MaxConcurrentBigSites = 8,
	Coop = { Enabled = false, PaySplit = "equal", CrewCap = 2,
		InviteExpiry = 60, InviteCooldown = 3, DeclineCooldown = 30 }, -- r5-r7, OFF default
	-- Round 6 vehicle/progression defaults (queued in MORNING-DECISIONS):
	Vehicle = { PassengerSeat = false, AutoReturn = false, AutoReturnSeconds = 90 }, -- Jan 1: parked decoration only
	Prestige = { Enabled = true, RequiredJobs = 100, Max = 5, PayBonusPer = 0.02, CoinBonus = 2500 },
	Seasonal = { Enabled = false, Event = "holiday_lights", PayMult = 1.10, DecorCap = 300 }, -- OFF default; decor <=300 hub parts
	Contracts = { Enabled = true, DailyGoal = 2, DailyReward = 100, WeeklyGoal = 12, WeeklyReward = 600 },
	-- Round 8 toggles, OFF default (Workspace attributes DayNightEnabled /
	-- WeatherEnabled override). Visual/schedule only, no economy effect.
	DayNight = { Enabled = false, DayLengthSec = 720, StartClock = 16.35 },
	Weather = { Enabled = false },
}
-- Snow node types. hp = scrape work; load = shovel-load units when cleared.
local SNOW_TYPES = {
	snow  = { hp = 10, load = 1.0, xp = 0.03 },
	deep  = { hp = 22, load = 1.8, xp = 0.05 },
	ridge = { hp = 28, load = 2.2, xp = 0.06 }, -- plow ridge chunks
	ice   = { hp = 34, load = 0.4, xp = 0.08 }, -- chip/salt, shovel skates
}
-- Shovel tiers: blade radius (studs), load cap, scrape dps mult.
local SHOVEL = {
	[0] = { radius = 1.55, cap = 14, dps = 1.0,  name = "Plastic Shovel" },
	{ radius = 1.8,  cap = 20, dps = 1.18, name = "Steel-Edge Shovel", price = 60 }, -- crewB first-buy: starter-priced, wider blade visible
	{ radius = 2.05, cap = 28, dps = 1.38, name = "Ergo Push Shovel", price = 1300 },
	{ radius = 2.35, cap = 38, dps = 1.62, name = "Sleigh Scoop", price = 3200 },
	{ radius = 2.7,  cap = 52, dps = 1.9,  name = "Titanium Snow Pusher", price = 7500 },
}
local BOOTS = { -- load slow-down relief + snow speed
	[0] = { relief = 0, name = "Sneakers" },
	{ relief = 0.35, name = "Insulated Boots", price = 350 },
	{ relief = 0.6,  name = "Arctic Boots", price = 1050 },
	{ relief = 0.82, name = "Expedition Boots", price = 2800 },
}
local GLOVES = { -- scoop dps + chip crit window
	[0] = { dps = 1.0, crit = 0.16, name = "Thin Gloves" },
	{ dps = 1.15, crit = 0.22, name = "Work Gloves", price = 300 },
	{ dps = 1.32, crit = 0.3,  name = "Heated Gloves", price = 900 },
}
local ONE_TIME = {
	salt = { price = 900, name = "Salt Spreader" },
	saltbag = { price = 1200, name = "Big Salt Hopper" },
	blower = { price = 6500, name = "Snowblower" },
	blower2 = { price = 9000, name = "Two-Stage Blower" },
}
-- CREW (real, persisted): stats/wages match the WORKERS cards.
-- Wage is charged ONLY on a finished job, only for crew who actually
-- cleared nodes on it: QUICK = asking wage, BIG = wage x6 (long job),
-- total capped at 35% of the owner's share so wages can never
-- softlock/negative a payday. Hiring/firing/assigning is free.
CONFIG.WorkerCap = 3
CONFIG.WorkerRoles = { "Shoveler", "Salter", "Blower", "Plow Hand" }
CONFIG.WorkerDefs = {
	{ id = 1, name = "Alex R.", speed = 2, skill = 2, stamina = 4, wage = 40, role = "Shoveler" },
	{ id = 2, name = "Jordan M.", speed = 2, skill = 3, stamina = 4, wage = 45, role = "Salter" },
	{ id = 3, name = "Sam K.", speed = 3, skill = 4, stamina = 2, wage = 45, role = "Blower" },
	{ id = 4, name = "Riley T.", speed = 3, skill = 5, stamina = 2, wage = 50, role = "Plow Hand" },
	{ id = 5, name = "Casey L.", speed = 4, skill = 2, stamina = 5, wage = 55, role = "Shoveler" },
	{ id = 6, name = "Jamie P.", speed = 5, skill = 3, stamina = 3, wage = 55, role = "Salter" },
	{ id = 7, name = "Taylor W.", speed = 5, skill = 4, stamina = 3, wage = 60, role = "Blower" },
	{ id = 8, name = "Morgan D.", speed = 2, skill = 2, stamina = 2, wage = 30, role = "Plow Hand" },
}
function CONFIG.cleanCrew(raw)
	local out, seen = {}, {}
	if type(raw) ~= "table" then return out end
	for _, e in ipairs(raw) do
		if #out >= CONFIG.WorkerCap then break end
		local id = type(e) == "table" and math.floor(tonumber(e.id) or 0) or 0
		local def = CONFIG.WorkerDefs[id]
		if def and def.id == id and not seen[id] then
			seen[id] = true
			local role = def.role
			for _, r in ipairs(CONFIG.WorkerRoles) do if e.role == r then role = r end end
			out[#out + 1] = { id = id, role = role }
		end
	end
	return out
end
-- Wage iterates the WORKED set, not the current crew list: firing a
-- worker after they cleared nodes does not dodge the wage (Leaf/
-- Mining pattern). workerCleared persists with saved job progress,
-- so leaving/rejoining cannot dodge it either. (Crew C fix: this
-- used to iterate d.crew and was never saved -- both dodges worked.)
function CONFIG.crewWageDue(d, job, ownerShare)
	local cleared = (job and job.workerCleared) or {}
	local mult = (job and job.def and job.def.tier == "big") and 6 or 1
	local due, names = 0, {}
	for id, n in pairs(cleared) do
		local def = CONFIG.WorkerDefs[id]
		if def and def.id == id and (tonumber(n) or 0) > 0 then
			due += def.wage * mult; names[#names + 1] = def.name
		end
	end
	table.sort(names)
	return math.min(due, math.floor(math.max(ownerShare or 0, 0) * 0.35)), names
end
-- workerCleared persistence: {[workerId]=nodes} in memory; saved with
-- STRING keys (DataStore-safe), read back accepting string or numeric
-- keys, only known worker ids, capped.
function CONFIG.cleanWorkerCleared(raw)
	local out = {}
	if type(raw) ~= "table" then return out end
	for _, def in ipairs(CONFIG.WorkerDefs) do
		local n = tonumber(raw[def.id]) or tonumber(raw[tostring(def.id)]) or 0
		if n > 0 then out[def.id] = math.min(math.floor(n), 1000000) end
	end
	return out
end
function CONFIG.workerClearedSave(cleared)
	local out, any = {}, false
	for id, n in pairs(cleared or {}) do
		local def = CONFIG.WorkerDefs[id]
		if def and def.id == id and (tonumber(n) or 0) > 0 then
			out[tostring(id)] = math.min(math.floor(n), 1000000); any = true
		end
	end
	return any and out or nil
end
local function xpForNext(level) return 45 + (level - 1) * 28 end
-- Wave3 save-fuzz guard: NaN/inf/huge/wrong-type -> default, else clamped.
-- (math.max(0, NaN) is NaN in Luau; NaN coins made every price check pass.)
local function finiteNum(v, default, lo, hi)
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then return default end
	return math.clamp(n, lo, hi)
end

---------------------------------------------------------------- SERVICES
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
for _, name in ipairs({ "ScoopAim", "ThrowSnow", "ChipStrike", "ModeAim",
	"SetMode", "BuyUpgrade", "TakeJob", "FinishJob", "LeaveJob",
	"StateUpdate", "Toast", "SnowInit", "SnowStroke", "SnowClear", "WorkFX",
	"OpenPanel", "SetSoundPrefs", "DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "PrestigeRequest",
	"SnowStrokeBatch", "WorkerAction" }) do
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
worldRoot.Name = "SnowShovelWorld"
worldRoot.Parent = Workspace
local world = worldRoot -- swapped to site folder during site builds
local HUB_BOARD_POS = { x = 20, z = 56 } -- legacy plaza centre (board removed Jan 1)
CONFIG._heroFallbackLogged = {} -- crewB: orange warn spam -> white info, once per model/session
function CONFIG.heroFallbackInfo(name, why)
	local base = string.gsub(tostring(name or "hero"), "_v%d+$", "")
	if CONFIG._heroFallbackLogged[base] then return end
	CONFIG._heroFallbackLogged[base] = true
	print("[hero] " .. base .. " " .. tostring(why or "unavailable")
		.. " - part-built fallback in use (info only, once per session)")
end
local COATS = { Color3.fromRGB(180, 60, 56), Color3.fromRGB(52, 92, 140),
	Color3.fromRGB(60, 128, 84), Color3.fromRGB(220, 150, 52),
	Color3.fromRGB(120, 84, 160), Color3.fromRGB(70, 74, 84) }
local HUB_SPAWN = Vector3.new(0, 3.2, 66)
local currentSiteOwner = nil
local npcs = {}
local activeInstances = {}
local playerData = {}
local toast, broadcastState, sendSnowInit, leaveJobFn, spawnSiteHomeowner
local saltBins = {} -- {pos, owner} refill prompts pruned on teardown

---------------------------------------------------------------- BUILD HELPERS
local rng = Random.new(20261231)
local partCount = 0
local OFF = { x = 0, z = 0 }
local function setOff(x, z) OFF.x, OFF.z = x, z end

local TEXTURED = {}
for _, m in ipairs({ "Concrete", "Asphalt", "Brick", "Wood", "WoodPlanks",
	"Grass", "Slate", "Ground", "Sand", "Marble", "Fabric", "Metal",
	"Rubber", "Ice", "Snow" }) do
	local ok, mat = pcall(function() return Enum.Material[m] end)
	if ok and mat then TEXTURED[mat] = true end
end
local function mat(name)
	local ok, m = pcall(function() return Enum.Material[name] end)
	if ok and m then return m end
	return Enum.Material.SmoothPlastic
end
local SNOW_MAT = mat("Snow")
local ICE_MAT = mat("Ice")

-- opts: name, transp, collide, query, shadow, shape, mesh, refl, noJitter, wedge, corner
local function P(parent, size, cf, color, material, opts)
	opts = opts or {}
	if OFF.x ~= 0 or OFF.z ~= 0 then cf = CFrame.new(OFF.x, 0, OFF.z) * cf end
	local p = Instance.new(opts.wedge and "WedgePart"
		or opts.corner and "CornerWedgePart" or "Part")
	p.Name = opts.name or "Part"
	p.Size = size
	p.CFrame = cf
	if material and not opts.noJitter
		and (TEXTURED[material] or material == Enum.Material.SmoothPlastic) then
		local pos = cf.Position
		local h = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719) * 43758.5453
		local amp = TEXTURED[material] and 0.15 or 0.06
		local f = (1 - amp / 2) + (h - math.floor(h)) * amp
		color = Color3.new(math.clamp(color.R * f, 0, 1),
			math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
	end
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if opts.refl then p.Reflectance = opts.refl end
	p.Anchored = true
	p.CanCollide = opts.collide == true
	p.CanQuery = opts.query ~= false
	p.CanTouch = false
	p.Transparency = opts.transp or 0
	-- Wave 4 shadow trim: tiny/thin non-colliding decor never casts,
	-- even when a builder asked for shadow=true (icicles, bulbs,
	-- joints, siding lines: invisible shadows, real Future cost).
	local maxDim = math.max(size.X, size.Y, size.Z)
	local minDim = math.min(size.X, size.Y, size.Z)
	local tinyDecor = opts.collide ~= true
		and (maxDim < 0.9 or minDim < 0.12)
	p.CastShadow = not tinyDecor and (opts.shadow == true
		or (opts.shadow ~= false and opts.query ~= false
			and (opts.transp or 0) < 0.5 and maxDim >= 0.5))
	-- Wave 4 detail LOD tag: client hides DetailDecor past a radius.
	-- Decor ONLY: never colliding, never gameplay (dump/pile/sign/
	-- prompt/plow-ridge/pavement excluded by name), never a prompt
	-- anchor. Whitelisted thin overlays tag at any length; other
	-- query-off small parts tag by size.
	local nm = p.Name
	local excluded = string.find(nm, "Dump", 1, true)
		or string.find(nm, "Pile", 1, true)
		or string.find(nm, "Sign", 1, true)
		or string.find(nm, "Prompt", 1, true)
		or string.find(nm, "Anchor", 1, true)
		or string.find(nm, "PlowChunk", 1, true)
		or string.find(nm, "Pavement", 1, true)
		or string.find(nm, "SaltBin", 1, true)
	if not excluded and opts.collide ~= true and (opts.transp or 0) < 0.95 then
		local overlay = string.find(nm, "Joint", 1, true)
			or string.find(nm, "SidingLine", 1, true)
			or string.find(nm, "StallLine", 1, true)
			or string.find(nm, "PlazaRing", 1, true)
			or string.find(nm, "SlushTrack", 1, true)
			or string.find(nm, "Drift", 1, true)
			or string.find(nm, "Garland", 1, true)
			or string.find(nm, "Bunting", 1, true)
			or string.find(nm, "StringWire", 1, true)
		if overlay or (opts.query == false and maxDim <= 3.5) then
			pcall(function() p:SetAttribute("DetailDecor", true) end)
		end
	end
	-- DEEP-H texture auto-tag (see client DEEP-H block)
	do
		local kindByMat = { Brick = "brick", WoodPlanks = "wood", Wood = "wood",
			Concrete = "concrete", Asphalt = "asphalt", Grass = "grass",
			Slate = "shingle", Marble = "tile", Metal = "metal",
			DiamondPlate = "metal", CorrodedMetal = "metal",
			Granite = "concrete", Pebble = "concrete", Sand = "stucco",
			Ground = "dirt", Fabric = "stucco", Snow = "snow", Ice = "tile",
			Cobblestone = "concrete", LeafyGrass = "leaf" }
		local kind = kindByMat[material and material.Name or ""]
		local nm = p.Name or ""
		if kind == "wood" and (string.find(nm, "Trunk", 1, true)
			or string.find(nm, "Log", 1, true)) then kind = "bark" end
		if kind == "grass" and string.find(nm, "Litter", 1, true) then kind = "leaf" end
		local dims = { size.X, size.Y, size.Z }; table.sort(dims)
		if kind and not opts.wedge and not opts.corner and not opts.shape
			and not opts.mesh and (opts.transp or 0) < 0.05
			and dims[3] >= 8 and dims[2] >= 2.5 and not string.find(nm, "Sign", 1, true) and not string.find(nm, "Poster", 1, true)
			and not string.find(nm, "Label", 1, true) and not string.find(nm, "Card", 1, true)
			and not string.find(nm, "Menu", 1, true) and not string.find(nm, "NPC", 1, true)
			and not string.find(nm, "Npc", 1, true) and not string.find(nm, "Surface", 1, true)
			and not string.find(nm, "Pavement", 1, true) and not string.find(nm, "Dump", 1, true)
			and not string.find(nm, "Prompt", 1, true) and not string.find(nm, "Anchor", 1, true) then
			pcall(function() p:SetAttribute("TexKind", kind) end)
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
-- soft blob: squashed sphere -- drifts, piles, snow caps, tree snow.
-- Basically no blocks for snow masses, ever.
local function blob(parent, x, y, z, sx, sy, sz, color, material, opts)
	if type(opts) ~= "table" then opts = {} end
	opts.shape = Enum.PartType.Ball
	opts.name = opts.name or "SnowBlob"
	return box(parent, x, y, z, sx, sy, sz, color, material or SNOW_MAT, opts.yaw or 0, opts)
end
local SNOW_C = Color3.fromRGB(238, 244, 252)
local SNOW_SHADOW_C = Color3.fromRGB(205, 220, 240)
local ICE_C = Color3.fromRGB(168, 205, 232)

local function speckle(parent, cx, cz, w, d, y, count, colors, material, seed, sMin, sMax)
	local r = Random.new(seed)
	for _ = 1, count do
		local s = sMin + r:NextNumber() * (sMax - sMin)
		box(parent, cx + (r:NextNumber() - 0.5) * w, y,
			cz + (r:NextNumber() - 0.5) * d, s * 0.62, 0.045, s * (0.4 + r:NextNumber() * 0.45),
			colors[r:NextInteger(1, #colors)], material, r:NextNumber() * 180,
			{ query = false, shadow = false, name = "Speckle" })
	end
end
-- drift line: overlapping soft mounds along a segment (edges, fences, walls)
local function driftLine(parent, x1, z1, x2, z2, baseY, scale, seed)
	local r = Random.new(seed)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local n = math.max(2, math.floor(len / (3.0 * scale))) -- r8 trim
	for i = 0, n do
		local t = i / n
		local wob = (r:NextNumber() - 0.5) * 1.2 * scale
		local px, pz = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
		if len > 0.1 then
			px += -(z2 - z1) / len * wob
			pz += (x2 - x1) / len * wob
		end
		local s = (3.55 + r:NextNumber() * 2.6) * scale
		blob(parent, px, baseY + s * 0.16, pz, s, s * (0.34 + r:NextNumber() * 0.16),
			s * (0.8 + r:NextNumber() * 0.4),
			r:NextNumber() < 0.25 and SNOW_SHADOW_C or SNOW_C, SNOW_MAT,
			{ query = false, yaw = r:NextNumber() * 180, name = "Drift" })
	end
end
local function model(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end
local function sign(parent, x, y, z, w, h, yawDeg, text, sub, bg, fg)
	local m = model(parent, "Sign")
	local cf = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	P(m, Vector3.new(w + 0.5, h + 0.5, 0.35), cf, Color3.fromRGB(52, 40, 30),
		Enum.Material.Wood, { name = "SignFrame" })
	local board = P(m, Vector3.new(w, h, 0.2), cf * CFrame.new(0, 0, 0.16),
		bg, Enum.Material.WoodPlanks, { name = "SignBoard" })
	-- snow cap on top edge
	local capPos = (cf * CFrame.new(0, h / 2 + 0.32, 0)).Position
	blob(m, capPos.X - OFF.x, capPos.Y, capPos.Z - OFF.z, w * 0.92, 0.55, 0.9,
		SNOW_C, SNOW_MAT, { query = false, yaw = yawDeg or 0, name = "SignSnowCap" })
	-- board sits at local +Z, so its readable face is Back (+Z);
	-- Front (-Z) pointed the text into the frame (blank from spawn).
	-- WAVE5: timber battens framing the back poster (blank slab read)
	for _, t in ipairs({ -0.44, 0.44 }) do
		P(m, Vector3.new(0.42, h + 0.2, 0.18), cf * CFrame.new(w * t, 0, -0.3),
			Color3.fromRGB(96, 74, 52), Enum.Material.Wood,
			{ name = "Wave5SignBackBatten", query = false })
	end
	P(m, Vector3.new(w + 0.2, 0.42, 0.18), cf * CFrame.new(0, 0, -0.3),
		Color3.fromRGB(96, 74, 52), Enum.Material.Wood,
		{ name = "Wave5SignBackRail", query = false })
	local backPoster = P(m, Vector3.new(w * 0.92, h * 0.92, 0.14),
		cf * CFrame.new(0, 0, -0.24), Color3.fromRGB(238, 232, 216),
		Enum.Material.SmoothPlastic, { name = "SignBackPoster", query = false })
	local backGui = Instance.new("SurfaceGui")
	backGui.Face = Enum.NormalId.Front
	backGui.CanvasSize = Vector2.new(400, 200)
	backGui.Parent = backPoster
	local backLabel = Instance.new("TextLabel")
	backLabel.Size = UDim2.new(1, 0, 1, 0)
	backLabel.BackgroundTransparency = 1
	backLabel.Text = text
	backLabel.TextColor3 = Color3.fromRGB(52, 62, 78)
	backLabel.Font = Enum.Font.GothamBold
	backLabel.TextScaled = true
	backLabel.Parent = backGui
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(400, 200)
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, sub and 0.62 or 1, 0)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = fg
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
	if sub then
		local s2 = Instance.new("TextLabel")
		s2.Position = UDim2.new(0, 0, 0.62, 0)
		s2.Size = UDim2.new(1, 0, 0.38, 0)
		s2.BackgroundTransparency = 1
		s2.Text = sub
		s2.TextColor3 = fg
		s2.Font = Enum.Font.Gotham
		s2.TextScaled = true
		s2.Parent = gui
	end
	return m
end
-- opts.teleport: hold-to-teleport prompts (go/leave/enter) hold E
-- longer (Bobby's standard); other prompts are a short E hold / tap.
-- KeyboardKeyCode + RequiresLineOfSight are explicit: the defaults
-- (E, LOS required) let a bin/sign post silently block the prompt.
local R5 -- round 5 vehicle+coop, defined after promptAnchor
local function addPrompt(anchor, actionText, objectText, handler, opts)
	opts = opts or {}
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = actionText
	pr.ObjectText = objectText
	pr.HoldDuration = opts.hold or (opts.teleport and 0.6 or 0.25)
	pr.MaxActivationDistance = opts.distance or 14
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pr.RequiresLineOfSight = false
	pr.ClickablePrompt = true
	pr.Parent = anchor
	if pr.Triggered then
		pr.Triggered:Connect(function(player)
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if hrp and (hrp.Position - anchor.Position).Magnitude <= 18 then
				-- round 5: while driving only the vehicle prompt works
				if R5 and R5.byPlayer[player]
					and not string.find(string.lower(actionText or ""), "truck", 1, true) then
					if toast then toast(player, "The plow is a parked display.") end
					return
				end
				local ok = pcall(handler, player)
				if not ok and toast then
					toast(player, "That prompt hiccuped - try again, or use the HUD buttons.")
				end
			end
		end)
	end
	return pr
end
local function promptAnchor(parent, x, y, z, name)
	return box(parent, x, y, z, 1, 1, 1, Color3.fromRGB(255, 255, 255),
		Enum.Material.SmoothPlastic,
		0, { transp = 1, query = false, shadow = false, name = name or "PromptAnchor" })
end


---------------------------------------------------------------- ROUND 5
-- Driveable themed hub vehicle + co-op mask sync (flag OFF default).
-- Vehicle: server-authoritative KINEMATIC arcade driving (PW round-4
-- pattern): anchored model moved on Heartbeat, capped ~25mph, hub
-- bounds clamp, overlap collision stop/slide, driver HRP anchored in
-- cab. Hub-only by design: it can never reach a job site, so site
-- teleport/teardown can never happen under a seated driver (prompts
-- also refuse while driving except the vehicle prompt).
-- Co-op: stroke-event relay, no local prediction. Server quantizes,
-- sequences, batches identical entries to every member incl. sender;
-- late joiner gets Init snapshot (cleared/cleaned nodes) + bounded
-- stroke log replay. Flag off = legacy immediate stroke, no log,
-- invites refused: solo byte-behaviour unchanged.
R5 = { byPlayer = {}, list = {}, hub = nil, invites = {}, declineBlock = {},
	onJoin = nil, onDetach = nil }
R6 = {} -- round 6 progression, assigned before finishJob
do
	local MAX_F, MAX_R = 36, 14 -- studs/s (~25mph / ~10mph)
	local function finite(v) return type(v) == "number" and v == v
		and v ~= math.huge and v ~= -math.huge end
	local function originCF(e)
		return CFrame.new(e.pos) * CFrame.Angles(0, e.yaw, 0)
			* CFrame.Angles(e.pitch or 0, 0, e.roll or 0)
	end
	local function promptText(e)
		if e.prompt then
			e.prompt.ActionText = e.driver and "Parked display" or "Parked display"
			e.prompt.ObjectText = e.driver
				and ("Plow truck - parked display")
				or "Plow truck - parked display"
		end
		if e.passPrompt then
			e.passPrompt.ActionText = e.passenger and "Parked display" or "Parked display"
			e.passPrompt.ObjectText = e.passenger
				and ("Parked display - decoration only")
				or "Parked display - decoration only"
		end
	end
	local function applyTransform(e)
		-- NaN/teleport guard: a poisoned pose resets home, never spreads
		if not (finite(e.pos.X) and finite(e.pos.Z) and finite(e.yaw)
			and finite(e.speed)) then
			e.pos, e.yaw, e.speed = e.homePos, e.homeYaw, 0
		end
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
		local driver = e.driver
		local root = driver and driver.Character
			and driver.Character:FindFirstChild("HumanoidRootPart")
		if root then
			root.CFrame = origin * CFrame.new(e.seat.X, e.seat.Y, e.seat.Z)
				* CFrame.Angles(0, math.pi, 0)
		end
		local pass = e.passenger
		local proot = pass and pass.Character
			and pass.Character:FindFirstChild("HumanoidRootPart")
		if proot and e.passengerSeat then
			proot.CFrame = origin * CFrame.new(e.passengerSeat.X,
				e.passengerSeat.Y, e.passengerSeat.Z)
				* CFrame.Angles(0, math.pi, 0)
		end
	end
	R5.applyTransform = applyTransform
	local KNOCK = { WorkCone = true, TrafficCone = true }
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
				sizeOverride or e.boxSize, params)
		end)
		if not ok or type(parts) ~= "table" then return false end
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and not KNOCK[part.Name]
				and (part.Transparency or 0) < 0.55 then
				local top = part.Position.Y + part.Size.Y / 2
				local bottom = part.Position.Y - part.Size.Y / 2
				if top > 1.7 and bottom < 8.6 then
					if part.CanCollide then return true end
					local node, depth = part.Parent, 0
					while node and depth < 4 do
						if string.sub(node.Name or "", 1, 4) == "NPC_" then
							return true -- never drive through people
						end
						node, depth = node.Parent, depth + 1
					end
				end
			end
		end
		return false
	end
	R5.blockedAt = blockedAt
	function R5.register(model, pos, yaw, opts)
		-- Bobby Jan 1: vehicles are decorative parked assets only.
		-- Registration disabled: no seat/prompt/drive path can be created.
		pcall(function() model:SetAttribute("DriveableVehicle", false) end)
		pcall(function() model:SetAttribute("ParkedDecorVehicle", true) end)
		do return nil end -- (dead code below kept for reference)
		opts = opts or {}
		local e = { model = model, pos = Vector3.new(pos.X, 0, pos.Z),
			yaw = yaw, homePos = Vector3.new(pos.X, 0, pos.Z), homeYaw = yaw,
			speed = 0, steerVis = 0, spin = 0, pitch = 0, roll = 0,
			throttle = 0, steer = 0, brake = false, driver = nil,
			passenger = nil, emptySince = nil,
			passengerSeat = opts.passengerSeat or Vector3.new(
				-(opts.seat and opts.seat.X or -1.6),
				opts.seat and opts.seat.Y or 4.95,
				opts.seat and opts.seat.Z or 4.6),
			lastDriver = nil, bounds = opts.bounds, seat = opts.seat
				or Vector3.new(-1.6, 4.95, 4.6),
			boxSize = opts.boxSize or Vector3.new(7.2, 6, 19),
			halfLen = opts.halfLen or 9.5, halfWid = opts.halfWid or 4,
			parts = {}, wheels = {}, lastInputAt = 0, stateAcc = 0,
			blockedToastAt = 0, enterAt = 0 }
		local inv = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0)):Inverse()
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") then
				local localCF = inv * part.CFrame
				if part.Name == "TruckWheel" or part.Name == "TruckHub" then
					table.insert(e.wheels, { part = part, localCF = localCF,
						front = localCF.Position.Z > 0 })
				else
					table.insert(e.parts, { part = part, localCF = localCF })
				end
			end
		end
		local anchorLocal = opts.anchor or Vector3.new(-4.6, 3.2, 5.2)
		local anchor = P(model, Vector3.new(1, 1, 1),
			CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
				* CFrame.new(anchorLocal.X, anchorLocal.Y, anchorLocal.Z),
			Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic,
			{ name = "VehiclePromptAnchor", transp = 1, query = false })
		table.insert(e.parts, { part = anchor,
			localCF = CFrame.new(anchorLocal.X, anchorLocal.Y, anchorLocal.Z) })
		e.anchor = anchor
		e.prompt = addPrompt(anchor, "Parked display",
			"Plow truck - parked display",
			function(player) R5.toggle(player, e) end, { hold = 0.45 })
		-- round 6 passenger seat: mirrored anchor/prompt (hold E)
		if CONFIG.Vehicle and CONFIG.Vehicle.PassengerSeat then
			local pLocal = Vector3.new(-anchorLocal.X, anchorLocal.Y, anchorLocal.Z)
			local pAnchor = P(model, Vector3.new(1, 1, 1),
				CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
					* CFrame.new(pLocal.X, pLocal.Y, pLocal.Z),
				Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic,
				{ name = "PassengerPromptAnchor", transp = 1, query = false })
			table.insert(e.parts, { part = pAnchor,
				localCF = CFrame.new(pLocal.X, pLocal.Y, pLocal.Z) })
			e.passAnchor = pAnchor
			e.passPrompt = addPrompt(pAnchor, "Parked display",
				"Parked display - decoration only",
				function(player) R5.togglePassenger(player, e) end, { hold = 0.45 })
		end
		pcall(function() model:SetAttribute("DriveableVehicle", false) end)
		table.insert(R5.list, e)
		R5.hub = e
		return e
	end
	function R5.enter(player, e)
		do return false end -- Jan 1: parked decoration only, no entry/ride
		if e.dead or not e.model or not e.model.Parent then return false end
		if os.clock() - (e.enterAt or 0) < 0.35 then return false end -- spam
		e.enterAt = os.clock()
		if R5.byPlayer[player] then
			if toast then toast(player, "You are already in the truck -- exit first (hold E / EXIT).") end
			return false
		end
		if e.driver then
			if toast then toast(player, e.driver.Name .. " is driving that truck.") end
			return false
		end
		local d = playerData[player]
		if d and d.job then
			if toast then toast(player, "The truck stays at the hub -- finish or leave your job first.") end
			return false
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if not (finite(root.Position.X) and finite(root.Position.Z)) then
			return false
		end
		if (root.Position - e.pos).Magnitude > 20 then
			if toast then toast(player, "That truck is a parked display.") end
			return false
		end
		if math.abs(e.speed) > 2 then
			if toast then toast(player, "Let it roll to a stop first.") end
			return false
		end
		e.driver = player
		e.lastDriver = player
		e.emptySince = nil
		R5.byPlayer[player] = e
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
				R5.exit(player, false, true)
			end)
		end
		promptText(e)
		applyTransform(e)
		if toast then
			toast(player, "Parked display - decoration only.")
		end
		if broadcastState then broadcastState() end
		return true
	end
	function R5.exit(player, place, force)
		local e = R5.byPlayer[player]
		if not e then return false end
		if e.passenger == player then return R5.exitPassenger(player, place, force) end
		if not force and math.abs(e.speed) > 6 then
			if toast then toast(player, "Brake to a stop first (S / Space), then exit.") end
			return false
		end
		R5.byPlayer[player] = nil
		e.driver = nil
		if not e.passenger then e.emptySince = os.clock() end
		e.throttle, e.steer, e.brake = 0, 0, false
		if e.diedConn then
			pcall(function() e.diedConn:Disconnect() end)
			e.diedConn = nil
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
			for _, off in ipairs({ { -6.2, 5.2 }, { 6.2, 5.2 },
				{ 0, -12.5 }, { 0, 12.5 } }) do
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
					break
				end
			end
		end
		applyTransform(e)
		if broadcastState then broadcastState() end
		return true
	end
	function R5.enterPassenger(player, e)
		do return false end -- Jan 1: parked decoration only, no entry/ride
		if not (CONFIG.Vehicle and CONFIG.Vehicle.PassengerSeat) then
			if toast then toast(player, "Parked display - decoration only.") end
			return false
		end
		if e.dead or not e.model or not e.model.Parent then return false end
		if os.clock() - (e.enterAt or 0) < 0.35 then return false end
		e.enterAt = os.clock()
		if R5.byPlayer[player] then
			if toast then toast(player, "You are already in the truck -- exit first (hold E / EXIT).") end
			return false
		end
		if e.passenger then
			if toast then toast(player, e.passenger.Name .. " is in the passenger seat.") end
			return false
		end
		local d = playerData[player]
		if d and d.job then
			if toast then toast(player, "The truck stays at the hub -- finish or leave your job first.") end
			return false
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if not (finite(root.Position.X) and finite(root.Position.Z)) then return false end
		if (root.Position - e.pos).Magnitude > 22 then
			if toast then toast(player, "That truck is a parked display.") end
			return false
		end
		if math.abs(e.speed) > 2 then
			if toast then toast(player, "Let it roll to a stop first.") end
			return false
		end
		e.passenger = player
		e.emptySince = nil
		R5.byPlayer[player] = e
		pcall(function() hum:UnequipTools() end)
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			e.passDiedConn = hum.Died:Connect(function()
				R5.exitPassenger(player, false, true)
			end)
		end
		promptText(e)
		applyTransform(e)
		if toast then toast(player, "Parked display - decoration only.") end
		if broadcastState then broadcastState() end
		return true
	end
	function R5.exitPassenger(player, place, force)
		local e = R5.byPlayer[player]
		if not e or e.passenger ~= player then return false end
		if not force and math.abs(e.speed) > 6 then
			if toast then toast(player, "Brake to a stop first, then exit.") end
			return false
		end
		R5.byPlayer[player] = nil
		e.passenger = nil
		if not e.driver then e.emptySince = os.clock() end
		if e.passDiedConn then
			pcall(function() e.passDiedConn:Disconnect() end)
			e.passDiedConn = nil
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
			local sign = (e.passengerSeat and e.passengerSeat.X >= 0) and 1 or -1
			local seatZ = e.passengerSeat and e.passengerSeat.Z or 5.2
			local cy, sy = math.cos(e.yaw), math.sin(e.yaw)
			for _, off in ipairs({ { sign * 6.2, seatZ }, { -sign * 6.2, seatZ },
				{ 0, -12.5 }, { 0, 12.5 } }) do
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
					break
				end
			end
		end
		applyTransform(e)
		if broadcastState then broadcastState() end
		return true
	end
	function R5.togglePassenger(player, e)
		do return false end -- Jan 1: parked decoration only, no entry/ride
		if e.passenger == player then R5.exitPassenger(player, true, false)
		elseif e.driver == player then
			if toast then toast(player, "Parked display - decoration only.") end
		elseif e.passenger then
			if toast then toast(player, e.passenger.Name .. " is in the passenger seat.") end
		else R5.enterPassenger(player, e) end
	end
	function R5.toggle(player, e)
		do return false end -- Jan 1: parked decoration only, no entry/ride
		if e.passenger == player then
			if toast then toast(player, "Parked display - decoration only.") end
		elseif e.driver == player then R5.exit(player, true, false)
		elseif e.driver then
			if toast then toast(player, e.driver.Name .. " is driving that truck.") end
		else R5.enter(player, e) end
	end
	function R5.resetHome(e)
		if e.passenger then R5.exitPassenger(e.passenger, false, true) end
		if e.driver then R5.exit(e.driver, false, true) end
		e.emptySince = nil
		e.pos, e.yaw, e.speed = e.homePos, e.homeYaw, 0
		e.throttle, e.steer, e.brake = 0, 0, false
		applyTransform(e)
	end
	-- respawn: vehicle returns home (never stranded mid-hub by a death)
	function R5.onRespawn(player)
		for _, e in ipairs(R5.list) do
			if e.passenger == player then R5.exitPassenger(player, false, true) end
			if e.driver == player or e.lastDriver == player then
				R5.resetHome(e)
				e.lastDriver = nil
			end
		end
	end
	function R5.onLeave(player)
		if R5.byPlayer[player] then R5.exit(player, false, true) end
		R5.invites[player] = nil
		if R5.declineBlock then R5.declineBlock[player] = nil end
	end
	function R5.stateFor(player)
		local e = R5.byPlayer[player] or R5.hub
		if not e then return { x = 0, z = 0, driving = false, speed = 0 } end
		return { x = e.pos.X, z = e.pos.Z, driving = false, -- Jan 1: parked decoration only
			riding = false,
			driverName = e.driver and e.driver.Name or nil,
			passengerName = e.passenger and e.passenger.Name or nil,
			autoReturn = CONFIG.Vehicle and CONFIG.Vehicle.AutoReturn == true,
			speed = math.floor(math.abs(e.speed) * 10 + 0.5) / 10 }
	end
	local function step(e, dt)
		if e.dead then return end
		if e.driver then
			local char = e.driver.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				R5.exit(e.driver, false, true)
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
			local dec = 52 * dt
			e.speed = e.speed > 0 and math.max(0, e.speed - dec)
				or math.min(0, e.speed + dec)
		elseif e.throttle > 0 then
			local rate = e.speed < 0 and 52 or 24
			e.speed = math.min(MAX_F, e.speed + rate * e.throttle * dt)
		elseif e.throttle < 0 then
			if e.speed > 0.5 then
				e.speed = math.max(0, e.speed - 52 * -e.throttle * dt)
			else
				e.speed = math.max(-MAX_R, e.speed + 16 * e.throttle * dt)
			end
		else
			local dec = 9 * dt
			e.speed = e.speed > 0 and math.max(0, e.speed - dec)
				or math.min(0, e.speed + dec)
			if math.abs(e.speed) < 0.15 then e.speed = 0 end
		end
		local steerTarget = e.steer * 0.52
		e.steerVis += (steerTarget - e.steerVis) * math.clamp(dt * 8, 0, 1)
		if e.speed ~= 0 then
			local effSteer = e.steerVis / 0.52
			local turnFactor = math.clamp(math.abs(e.speed) / 9, 0, 1)
				* (1 - 0.42 * math.clamp(math.abs(e.speed) / MAX_F, 0, 1))
			local yawDelta = -effSteer * 0.95 * turnFactor
				* (e.speed >= 0 and 1 or -1) * dt
			local candYaw = e.yaw + yawDelta
			local fwd = Vector3.new(math.sin(candYaw), 0, math.cos(candYaw))
			local candPos = e.pos + fwd * (e.speed * dt)
			local b = e.bounds
			if b then -- hub clamp: never leaves hub, never reaches a site
				local hx = math.abs(math.sin(candYaw)) * e.halfLen
					+ math.abs(math.cos(candYaw)) * e.halfWid
				local hz = math.abs(math.cos(candYaw)) * e.halfLen
					+ math.abs(math.sin(candYaw)) * e.halfWid
				candPos = Vector3.new(
					math.clamp(candPos.X, b[1] + hx, b[3] - hx), 0,
					math.clamp(candPos.Z, b[2] + hz, b[4] - hz))
			end
			if not blockedAt(e, e.pos, e.yaw)
				and blockedAt(e, candPos, candYaw) then
				local fwdOld = Vector3.new(math.sin(e.yaw), 0, math.cos(e.yaw))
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
						toast(e.driver, "Blocked -- reverse (S) and steer clear.")
					end
				end
			end
			local moved = (candPos - e.pos).Magnitude
				* (e.speed >= 0 and 1 or -1)
			e.pos, e.yaw = candPos, candYaw
			e.spin += moved / 1.7
		end
		local accel = (e.speed - prevSpeed) / math.max(dt, 0.001)
		local pitchT = math.clamp(-accel * 0.0009, -0.035, 0.035)
		local rollT = math.clamp((e.steerVis / 0.52)
			* math.clamp(math.abs(e.speed) / MAX_F, 0, 1) * 0.045,
			-0.05, 0.05)
		local blend = math.clamp(dt * 6, 0, 1)
		e.pitch += (pitchT - e.pitch) * blend
		e.roll += (rollT - e.roll) * blend
		applyTransform(e)
		if e.driver then
			e.stateAcc += dt
			if e.stateAcc >= 0.5 then
				e.stateAcc = 0
				if broadcastState then broadcastState() end
			end
		end
	end
	RunService.Heartbeat:Connect(function(dt)
		dt = tonumber(dt) or 0.016
		if not finite(dt) or dt <= 0 then dt = 0.016 end
		if dt > 0.25 then dt = 0.25 end
		local steps = math.max(1, math.ceil(dt / 0.034)) -- no tunneling
		local sub = dt / steps
		local snapshot = {}
		for _, e in ipairs(R5.list) do table.insert(snapshot, e) end
		for _, e in ipairs(snapshot) do
			-- round 6 auto-return: empty + stopped + away from home
			if not e.driver and not e.passenger and e.speed == 0 then
				local homeDist = (e.pos - e.homePos).Magnitude
				if homeDist > 3 then
					e.emptySince = e.emptySince or os.clock()
					local secs = CONFIG.Vehicle and CONFIG.Vehicle.AutoReturnSeconds or 90
					if CONFIG.Vehicle and CONFIG.Vehicle.AutoReturn
						and os.clock() - e.emptySince >= secs then
						local last = e.lastDriver
						R5.resetHome(e)
						if last and playerData[last] and toast then
							toast(last, "The truck auto-returned to its yard spot.")
						end
						if broadcastState then broadcastState() end
					end
				else
					e.emptySince = nil
				end
			end
			if e.driver or e.speed ~= 0 then
				for _ = 1, steps do step(e, sub) end
			end
		end
	end)
	R.DriveInput.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		do return end -- Jan 1: parked decoration only, drive input ignored
		local e = R5.byPlayer[player]
		if not e then return end
		if action == "exit" then R5.exit(player, true, false) return end
		if e.driver ~= player then return end -- passenger inputs never drive
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not finite(throttle or 0 / 0) then throttle = 0 end
		if not finite(steer or 0 / 0) then steer = 0 end
		e.throttle = math.clamp(throttle, -1, 1)
		e.steer = math.clamp(steer, -1, 1)
		e.brake = brake == true
		e.lastInputAt = os.clock()
	end)

	---------------- co-op (flag OFF default; solo unchanged) --------
	function R5.coopEnabled()
		local attr = nil
		pcall(function() attr = Workspace:GetAttribute("CoopEnabled") end)
		if type(attr) == "boolean" then return attr end
		return CONFIG.Coop and CONFIG.Coop.Enabled == true
	end
	function R5.membersOf(job)
		local out = {}
		if job and job.members then
			for p in pairs(job.members) do
				if playerData[p] then table.insert(out, p) end
			end
		end
		if #out == 0 and job and job.owner then out = { job.owner } end
		-- owner first, then name: deterministic pay remainder + lists
		table.sort(out, function(a, b)
			if job and a == job.owner then return true end
			if job and b == job.owner then return false end
			return a.Name < b.Name
		end)
		return out
	end
	function R5.isMember(job, player)
		return job ~= nil and (job.owner == player
			or (job.members ~= nil and job.members[player] == true))
	end
	-- round 7: invite-list / crew-HUD state. Additive fields only;
	-- flag OFF -> enabled=false, candidates empty, client hides all
	-- co-op UI, solo behaviour unchanged.
	function R5.jobName(job)
		return job and (job.def and job.def.name) or "job"
	end
	function R5.jobLevel(job)
		return job and (job.def and job.def.levelReq) or 1
	end
	function R5.toastThrottled(player, msg)
		local d = playerData[player]
		if not d or not toast then return end
		if os.clock() - (d.lastCoopToastAt or -99) < 2 then return end
		d.lastCoopToastAt = os.clock()
		toast(player, msg)
	end
	function R5.pendingFor(owner)
		for target, inv in pairs(R5.invites) do
			if inv.owner == owner and os.clock() < inv.expires
				and playerData[target] then
				return target, inv
			end
		end
		return nil
	end
	function R5.ineligibleReason(player, target, job)
		local td = playerData[target]
		if not td then return "not in this server" end
		if td.job then return "on a job" end
		if R5.byPlayer[target] then return "at the parked truck" end
		if td.level < R5.jobLevel(job) then
			return "needs Lv " .. R5.jobLevel(job)
		end
		local inv = R5.invites[target]
		if inv and os.clock() < inv.expires then return "invite pending" end
		local block = R5.declineBlock and R5.declineBlock[target]
		if block and (block[player] or 0) > os.clock() then
			return "declined recently"
		end
		return nil
	end
	function R5.candidates(player, job)
		local out = {}
		if not R5.coopEnabled() or not job or job.owner ~= player then
			return out
		end
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= player and playerData[p] then
				local reason = R5.ineligibleReason(player, p, job)
				table.insert(out, { name = p.Name,
					level = playerData[p].level,
					eligible = reason == nil, reason = reason })
			end
		end
		table.sort(out, function(a, b)
			if a.eligible ~= b.eligible then return a.eligible end
			return a.name < b.name
		end)
		while #out > 8 do table.remove(out) end
		return out
	end
	function R5.coopState(player, d)
		local job = d and d.job
		local names = {}
		if job then
			for _, p in ipairs(R5.membersOf(job)) do
				table.insert(names, p.Name)
			end
		end
		local inv = R5.invites[player]
		local inviteFrom, inviteJob, inviteExpiresIn = nil, nil, nil
		if inv and os.clock() < inv.expires and inv.owner
			and playerData[inv.owner] then
			inviteFrom = inv.owner.Name
			inviteJob = R5.jobName(inv.job)
			inviteExpiresIn = math.max(0,
				math.ceil(inv.expires - os.clock()))
		end
		local pendingTo, pendingExpiresIn = nil, nil
		if job and job.owner == player then
			local target, pinv = R5.pendingFor(player)
			if target then
				pendingTo = target.Name
				pendingExpiresIn = math.max(0,
					math.ceil(pinv.expires - os.clock()))
			end
		end
		return { enabled = R5.coopEnabled(),
			isOwner = job ~= nil and job.owner == player,
			ownerName = job and job.owner and job.owner.Name or nil,
			jobName = job and R5.jobName(job) or nil,
			members = names, paySplit = CONFIG.Coop.PaySplit or "equal",
			crewCap = CONFIG.Coop.CrewCap or 2, inviteFrom = inviteFrom,
			inviteJob = inviteJob, inviteExpiresIn = inviteExpiresIn,
			pendingTo = pendingTo, pendingExpiresIn = pendingExpiresIn,
			candidates = R5.candidates(player, job) }
	end
	local function quant(v) return math.floor(v / 0.05 + 0.5) * 0.05 end
	-- entry: array, [1] filled with seq here. Returns true if batched.
	function R5.emitStroke(job, entry)
		if not R5.coopEnabled() or not job or not job.members then
			return false
		end
		job.coopSeq = (job.coopSeq or 0) + 1
		entry[1] = job.coopSeq
		for i = 2, #entry do
			if type(entry[i]) == "number" and finite(entry[i]) then
				entry[i] = quant(entry[i])
			end
		end
		job.coopLog = job.coopLog or {}
		job.coopPending = job.coopPending or {}
		table.insert(job.coopLog, entry)
		table.insert(job.coopPending, entry)
		if #job.coopLog > 600 then
			-- checkpoint compaction: Init snapshot (cleared/cleaned
			-- nodes) now carries state up to here; drop the log.
			job.coopSnapshotSeq = job.coopSeq
			job.coopLog = {}
			job.coopCompactions = (job.coopCompactions or 0) + 1
		end
		if #job.coopPending >= 24 then R5.flush(job) end
		return true
	end
	function R5.flush(job)
		if not job or not job.coopPending or #job.coopPending == 0 then
			return
		end
		local pending = job.coopPending
		job.coopPending = {}
		for start = 1, #pending, 24 do
			local strokes = {}
			for i = start, math.min(#pending, start + 23) do
				table.insert(strokes, pending[i])
			end
			for _, member in ipairs(R5.membersOf(job)) do
				R.SnowStrokeBatch:FireClient(member,
					{ jobId = job.def.id, slot = job.slot, strokes = strokes })
			end
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.12)
			for _, job in ipairs(activeInstances) do R5.flush(job) end
			-- round 7: invite expiry sweep (toast + HUD refresh)
			for target, inv in pairs(R5.invites) do
				if os.clock() > inv.expires then
					R5.invites[target] = nil
					if toast and playerData[target] then
						toast(target, "The co-op invite from "
							.. (inv.owner and inv.owner.Name or "your partner")
							.. " expired.")
					end
					if toast and inv.owner and playerData[inv.owner] then
						toast(inv.owner, target.Name
							.. " did not answer the co-op invite in time.")
					end
					if broadcastState then broadcastState() end
				end
			end
		end
	end)
	-- Init catch-up payload: snapshot is the cleared/cleaned node list
	-- already in Init; log replays strokes since the checkpoint.
	function R5.initPayload(job)
		if not R5.coopEnabled() then return nil end
		return { snapshotSeq = job.coopSnapshotSeq or 0,
			seq = job.coopSeq or 0, log = job.coopLog or {},
			compactions = job.coopCompactions or 0 }
	end
	R.CoopInvite.OnServerEvent:Connect(function(player, targetName)
		local d = playerData[player]
		if not R5.coopEnabled() then
			R5.toastThrottled(player, "Co-op is not enabled on this server yet.")
			return
		end
		if not d or not d.job or d.job.owner ~= player then
			R5.toastThrottled(player, "Only the job owner on site can invite a co-op partner.")
			return
		end
		-- round 7 validation: garbage types / self / oversize refused
		-- before any state changes; nil/"" keeps legacy invite-first.
		if targetName ~= nil and type(targetName) ~= "string" then
			R5.toastThrottled(player, "That invite was not understood - pick a name from the CO-OP CREW list.")
			return
		end
		if type(targetName) == "string" and #targetName > 64 then
			R5.toastThrottled(player, "That player name is too long.")
			return
		end
		if targetName == player.Name then
			R5.toastThrottled(player, "You cannot invite yourself - pick a partner at the hub.")
			return
		end
		local cooldown = CONFIG.Coop.InviteCooldown or 3
		if os.clock() - (d.lastCoopInvite or 0) < cooldown then
			R5.toastThrottled(player, "Invite cooling down - wait a few seconds.")
			return
		end
		d.lastCoopInvite = os.clock()
		local job = d.job
		if #R5.membersOf(job) >= (CONFIG.Coop.CrewCap or 2) then
			R5.toastThrottled(player, string.format("Crew is full (%d) for this job.", CONFIG.Coop.CrewCap or 2))
			return
		end
		local pendingTarget = R5.pendingFor(player)
		if pendingTarget then
			R5.toastThrottled(player, "Already invited " .. pendingTarget.Name .. " - cancel that invite first.")
			return
		end
		local target = nil
		if type(targetName) == "string" and targetName ~= "" then
			for _, p in ipairs(Players:GetPlayers()) do
				if p.Name == targetName then target = p break end
			end
			if not target or not playerData[target] then
				R5.toastThrottled(player, targetName .. " is not in this server right now.")
				return
			end
			local reason = R5.ineligibleReason(player, target, job)
			if reason then
				R5.toastThrottled(player, target.Name .. " cannot join right now (" .. reason .. ").")
				return
			end
		else
			local cands = R5.candidates(player, job)
			for _, c in ipairs(cands) do
				if c.eligible then
					for _, p in ipairs(Players:GetPlayers()) do
						if p.Name == c.name then target = p break end
					end
					break
				end
			end
			if not target then
				R5.toastThrottled(player, "No eligible partner at the hub right now.")
				return
			end
		end
		local expiry = CONFIG.Coop.InviteExpiry or 60
		R5.invites[target] = { owner = player, job = job,
			expires = os.clock() + expiry }
		if toast then
			toast(player, "Co-op invite sent to " .. target.Name .. " (" .. expiry .. "s to accept).")
			toast(target, player.Name .. " invited you to co-op " .. R5.jobName(job) .. " -- ACCEPT to join, DECLINE to pass. Pay splits equally.")
		end
		if broadcastState then broadcastState() end
	end)
	R.CoopCancel.OnServerEvent:Connect(function(player)
		local d = playerData[player]
		if not d then return end
		if os.clock() - (d.lastCoopCancel or 0) < 0.8 then return end
		d.lastCoopCancel = os.clock()
		local target = R5.pendingFor(player)
		if not target then
			R5.toastThrottled(player, "No pending co-op invite to cancel.")
			return
		end
		R5.invites[target] = nil
		if toast then
			toast(player, "Co-op invite to " .. target.Name .. " cancelled.")
			toast(target, player.Name .. " cancelled the co-op invite.")
		end
		if broadcastState then broadcastState() end
	end)
	R.CoopRespond.OnServerEvent:Connect(function(player, accept)
		local d = playerData[player]
		if not d then return end
		-- garbage accept values never clear a real invite
		if type(accept) ~= "boolean" then
			R5.toastThrottled(player, "Use ACCEPT or DECLINE on the co-op invite banner.")
			return
		end
		local inv = R5.invites[player]
		if not inv then
			R5.toastThrottled(player, "No pending co-op invite.")
			return
		end
		if os.clock() - (d.lastCoopRespond or 0) < 0.8 then return end
		d.lastCoopRespond = os.clock()
		if os.clock() > inv.expires then
			R5.invites[player] = nil
			if toast then
				toast(player, "That co-op invite expired.")
				if inv.owner and playerData[inv.owner] then
					toast(inv.owner, player.Name .. " did not answer the co-op invite in time.")
				end
			end
			if broadcastState then broadcastState() end
			return
		end
		R5.invites[player] = nil
		if accept ~= true then
			-- decline cooldown: the same owner cannot re-spam this player
			R5.declineBlock = R5.declineBlock or {}
			R5.declineBlock[player] = R5.declineBlock[player] or {}
			R5.declineBlock[player][inv.owner] = os.clock()
				+ (CONFIG.Coop.DeclineCooldown or 30)
			if toast and inv.owner and playerData[inv.owner] then
				toast(inv.owner, player.Name .. " declined the co-op invite.")
			end
			if broadcastState then broadcastState() end
			return
		end
		local job = inv.job
		if not R5.coopEnabled() or inv.owner == player or d.job
			or not job or job.owner ~= inv.owner
			or not playerData[inv.owner] or playerData[inv.owner].job ~= job
			or #R5.membersOf(job) >= (CONFIG.Coop.CrewCap or 2)
			or R5.byPlayer[player]
			or d.level < R5.jobLevel(job) then
			R5.toastThrottled(player, "That co-op invite is no longer valid.")
			if broadcastState then broadcastState() end
			return
		end
		job.members = job.members or { [job.owner] = true }
		job.members[player] = true
		if R5.onJoin then R5.onJoin(player, job) end
		if broadcastState then broadcastState() end
	end)
	-- Detach a member. Partner: site stays. Owner: partner promoted.
	-- Returns "promoted"|"detached"|nil (nil = solo, caller tears down).
	function R5.detach(player, job)
		if not job or not job.members then return nil end
		local members = R5.membersOf(job)
		if #members < 2 then job.members = nil return nil end
		job.members[player] = nil
		local rest = R5.membersOf(job)
		if job.owner == player and rest[1] then
			job.owner = rest[1]
			if toast then
				toast(rest[1], "Your co-op partner left -- you are now the job owner. Progress is yours to finish.")
			end
			return "promoted"
		end
		if job.owner and toast then
			toast(job.owner, player.Name .. " left the co-op job.")
		end
		return "detached"
	end
end

---------------------------------------------------------------- SCENERY
local function makePine(parent, x, z, scale, seed)
	local r = Random.new(seed)
	local m = model(parent, "SnowPine")
	local trunkC = Color3.fromRGB(74, 54, 40)
	box(m, x, 2.2 * scale, z, 0.9 * scale, 4.4 * scale, 0.9 * scale, trunkC,
		Enum.Material.Wood, 0, { collide = true, name = "Trunk" })
	local greens = { Color3.fromRGB(34, 74, 52), Color3.fromRGB(28, 64, 46),
		Color3.fromRGB(42, 84, 56) }
	local tiers = 4
	for i = 0, tiers - 1 do
		local t = i / tiers
		local rad = (5.6 - t * 3.6) * scale
		local y = (4.6 + i * 2.7) * scale
		-- foliage: ring of blobs, not a cone block
		local n = 7 - i
		for j = 0, n - 1 do
			local a = (j / n) * math.pi * 2 + r:NextNumber() * 0.5
			local rr = rad * (0.55 + r:NextNumber() * 0.3)
			blob(m, x + math.cos(a) * rr, y + (r:NextNumber() - 0.5) * scale,
				z + math.sin(a) * rr, rad * 0.95, rad * 0.62, rad * 0.95,
				greens[r:NextInteger(1, 3)], Enum.Material.Grass,
				{ query = false, name = "PineFoliage" })
			-- snow resting on top of each foliage blob
			if r:NextNumber() < 0.66 then -- r8 trim funds trophy hall
				blob(m, x + math.cos(a) * rr, y + rad * 0.3, z + math.sin(a) * rr,
					rad * 0.92, rad * 0.34, rad * 0.92, SNOW_C, SNOW_MAT,
					{ query = false, name = "PineSnow" })
			end
		end
		blob(m, x, y + 0.4 * scale, z, rad * 1.15, rad * 0.8, rad * 1.15,
			greens[1], Enum.Material.Grass, { query = false, name = "PineCore" })
	end
	blob(m, x, (4.6 + tiers * 2.7) * scale, z, 1.7 * scale, 1.1 * scale, 1.7 * scale,
		SNOW_C, SNOW_MAT, { query = false, name = "PineTopSnow" })
	driftLine(m, x - 3 * scale, z + 2.4 * scale, x + 3 * scale, z + 2.8 * scale, 0, 0.8, seed + 5)
	return m
end
local function makeBareTree(parent, x, z, scale, seed)
	local r = Random.new(seed)
	local m = model(parent, "BareTree")
	local bark = Color3.fromRGB(70, 58, 50)
	local function branch(x0, y0, z0, dx, dy, dz, len, thick, depth)
		local ex, ey, ez = x0 + dx * len, y0 + dy * len, z0 + dz * len
		local mid = Vector3.new((x0 + ex) / 2, (y0 + ey) / 2, (z0 + ez) / 2)
		local dir = Vector3.new(dx, dy, dz)
		local cf = CFrame.lookAt(mid, mid + dir) * CFrame.Angles(math.pi / 2, 0, 0)
		P(m, Vector3.new(thick, len, thick), cf, bark, Enum.Material.Wood,
			{ mesh = "cylinder", name = "Branch" })
		if depth <= 0 then
			if r:NextNumber() < 0.6 then
				blob(m, ex, ey + 0.15, ez, 1.1 * scale, 0.4 * scale, 1.1 * scale,
					SNOW_C, SNOW_MAT, { query = false, name = "BranchSnow" })
			end
			return
		end
		for _ = 1, 2 do
			local nd = Vector3.new(dx + (r:NextNumber() - 0.5) * 1.1,
				dy + r:NextNumber() * 0.35, dz + (r:NextNumber() - 0.5) * 1.1).Unit
			branch(ex, ey, ez, nd.X, nd.Y, nd.Z, len * 0.68, thick * 0.62, depth - 1)
		end
	end
	box(m, x, 2.6 * scale, z, 1.1 * scale, 5.2 * scale, 1.1 * scale, bark,
		Enum.Material.Wood, 0, { collide = true, name = "Trunk" })
	for i = 0, 3 do
		local a = i * 1.7 + r:NextNumber()
		branch(x, 4.8 * scale, z, math.cos(a) * 0.7, 0.85, math.sin(a) * 0.7,
			4.4 * scale, 0.5 * scale, 2)
	end
	return m
end
local function makeBush(parent, x, z, s, seed)
	local r = Random.new(seed)
	local m = model(parent, "SnowBush")
	for i = 1, 5 do
		local a = r:NextNumber() * math.pi * 2
		local rr = r:NextNumber() * 1.3 * s
		blob(m, x + math.cos(a) * rr, 0.9 * s, z + math.sin(a) * rr,
			2.6 * s, 1.9 * s, 2.6 * s, Color3.fromRGB(40, 78, 52),
			Enum.Material.Grass, { query = false, name = "BushBlob" })
		blob(m, x + math.cos(a) * rr, 1.75 * s, z + math.sin(a) * rr,
			2.2 * s, 0.8 * s, 2.2 * s, SNOW_C, SNOW_MAT,
			{ query = false, name = "BushSnow" })
	end
	return m
end
local function makeStreetlight(parent, x, z, armDirZ)
	local m = model(parent, "Streetlight")
	local poleC = Color3.fromRGB(48, 52, 58)
	box(m, x, 0.5, z, 1.4, 1, 1.4, Color3.fromRGB(90, 94, 100),
		Enum.Material.Concrete, 0, { collide = true, name = "LampBase" })
	blob(m, x, 1.05, z, 1.7, 0.5, 1.7, SNOW_C, SNOW_MAT, { query = false })
	box(m, x, 7.5, z, 0.45, 14, 0.45, poleC, Enum.Material.Metal, 0,
		{ collide = true, name = "LampPole" })
	box(m, x, 14.4, z + armDirZ * 2.2, 0.35, 0.35, 4.8, poleC,
		Enum.Material.Metal, 0, { name = "LampArm" })
	local head = box(m, x, 14.1, z + armDirZ * 4.4, 1.1, 0.5, 2.2,
		Color3.fromRGB(255, 214, 150), Enum.Material.Neon, 0,
		{ name = "LampHead", noJitter = true })
	blob(m, x, 14.5, z + armDirZ * 4.4, 1.2, 0.45, 2.3, SNOW_C, SNOW_MAT,
		{ query = false, name = "LampSnow" })
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 205, 140)
	light.Brightness = 1.6
	light.Range = 42
	light.Parent = head
	-- warm pool on the snow below (soft disc, not a block)
	local pool = box(m, x, 0.14, z + armDirZ * 4.4, 0.08, 15, 15,
		Color3.fromRGB(255, 220, 165), Enum.Material.SmoothPlastic, 0,
		{ shape = Enum.PartType.Cylinder, transp = 0.86, query = false,
			shadow = false, name = "LampPool", noJitter = true })
	pool.CFrame = pool.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	return m
end
local function makeCar(parent, x, z, yawDeg, bodyColor)
	local m = model(parent, "SnowCar")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local function LP(lx, ly, lz, sx, sy, sz, color, material, opts)
		opts = opts or {}
		return P(m, Vector3.new(sx, sy, sz), base * CFrame.new(lx, ly, lz),
			color, material, opts)
	end
	LP(0, 1.55, 0, 6.4, 1.7, 13.5, bodyColor, Enum.Material.Metal,
		{ collide = true, name = "CarBody", refl = 0.25 })
	LP(0, 2.95, -0.4, 5.6, 1.5, 6.8, Color3.fromRGB(30, 38, 48),
		Enum.Material.Glass, { collide = true, name = "CarCabin", refl = 0.4 })
	-- snow blanket over roof/hood/trunk: soft slabs of blobs
	local r = Random.new(math.floor(x * 7 + z * 13))
	for i = 0, 6 do
		local lz = -6 + i * 2
		local ly = (lz > -3.8 and lz < 3) and 3.95 or 2.6
		local p = (base * CFrame.new((r:NextNumber() - 0.5) * 1.2, ly, lz)).Position
		blob(m, p.X - OFF.x, p.Y, p.Z - OFF.z, 4.7, 0.95, 2.7, SNOW_C, SNOW_MAT,
			{ query = false, yaw = yawDeg, name = "CarSnow" })
	end
	for _, sx in ipairs({ -2.9, 2.9 }) do
		for _, sz in ipairs({ -4.4, 4.4 }) do
			local p = (base * CFrame.new(sx, 1.05, sz)).Position
			local wheel = box(m, p.X - OFF.x, p.Y, p.Z - OFF.z, 0.9, 2.1, 2.1,
				Color3.fromRGB(22, 22, 24), Enum.Material.Rubber, yawDeg,
				{ shape = Enum.PartType.Cylinder, name = "Wheel" })
			blob(m, p.X - OFF.x, 0.35, p.Z - OFF.z, 1.6, 0.7, 2.6, SNOW_SHADOW_C,
				SNOW_MAT, { query = false, yaw = yawDeg, name = "WheelSnow" })
		end
	end
	LP(0, 1.7, 6.85, 5.2, 0.7, 0.25, Color3.fromRGB(255, 240, 200),
		Enum.Material.Glass, { name = "Headlights", noJitter = true, refl = 0.5 })
	LP(0, 1.7, -6.85, 5.2, 0.6, 0.25, Color3.fromRGB(190, 40, 40),
		Enum.Material.Glass, { name = "Taillights", noJitter = true, refl = 0.4 })
	-- Detail round: cabin was one dark glass box and lights were
	-- single bars. Body-colour pillars split the glass, dark grille/
	-- plate split the light bars, mirrors + skirts + hubs finish it.
	-- Parked dressing only; detail never collides/queries.
	for _, sx in ipairs({ -2.78, 2.78 }) do
		for _, pz in ipairs({ -3.55, -0.4, 2.75 }) do
			LP(sx, 2.95, pz, 0.32, 1.55, 0.5, bodyColor, Enum.Material.Metal,
				{ query = false, shadow = false, name = "CarPillar" })
		end
		LP(sx * 1.16, 3.35, 2.9, 0.75, 0.65, 0.28, Color3.fromRGB(28, 32, 38),
			Enum.Material.SmoothPlastic, { query = false, shadow = false, name = "CarMirror" })
		LP(sx * 1.08, 0.92, 0, 0.16, 0.55, 5.8, Color3.fromRGB(26, 30, 36),
			Enum.Material.SmoothPlastic, { query = false, shadow = false, name = "CarSkirt" })
		for _, hz in ipairs({ -4.4, 4.4 }) do
			local hp = (base * CFrame.new(sx, 1.05, hz)).Position
			box(m, hp.X - OFF.x, hp.Y, hp.Z - OFF.z, 0.98, 1.05, 1.05,
				Color3.fromRGB(178, 190, 202), Enum.Material.Metal, yawDeg,
				{ shape = Enum.PartType.Cylinder, query = false, shadow = false, name = "CarHub" })
		end
	end
	LP(0, 1.68, 6.92, 2.3, 0.8, 0.3, Color3.fromRGB(30, 36, 44),
		Enum.Material.Metal, { query = false, shadow = false, name = "CarGrille" })
	LP(0, 1.68, -6.92, 2.1, 0.85, 0.3, Color3.fromRGB(240, 246, 250),
		Enum.Material.SmoothPlastic, { query = false, shadow = false, name = "CarPlate" })
	-- parked car: no exhaust puffs (engine off, decoration only)
	return m
end
local function makeMailbox(parent, x, z, yawDeg)
	local m = model(parent, "Mailbox")
	box(m, x, 1.8, z, 0.4, 3.6, 0.4, Color3.fromRGB(90, 66, 46),
		Enum.Material.Wood, 0, { collide = true, name = "MailboxPost" })
	local cf = CFrame.new(x, 4, z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	P(m, Vector3.new(1.5, 1.1, 2.6), cf, Color3.fromRGB(52, 74, 110),
		Enum.Material.Metal, { collide = true, name = "MailboxBox" })
	local top = (cf * CFrame.new(0, 0.62, 0)).Position
	blob(m, top.X - OFF.x, top.Y, top.Z - OFF.z, 1.6, 0.6, 2.7, SNOW_C, SNOW_MAT,
		{ query = false, yaw = yawDeg, name = "MailboxSnow" })
	local flag = (cf * CFrame.new(0.85, 0.5, 0.9)).Position
	box(m, flag.X - OFF.x, flag.Y, flag.Z - OFF.z, 0.12, 0.9, 0.5,
		Color3.fromRGB(200, 50, 45), Enum.Material.SmoothPlastic, yawDeg,
		{ name = "MailboxFlag" })
	return m
end
local function makeFence(parent, x1, z1, x2, z2, color, seed)
	local m = model(parent, "SnowFence")
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local n = math.max(2, math.floor(len / 3.2))
	local r = Random.new(seed)
	for i = 0, n do
		local t = i / n
		local px, pz = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
		box(m, px, 2.1, pz, 0.42, 4.2, 0.42, color, Enum.Material.Wood, yaw,
			{ collide = true, name = "FencePost" })
		blob(m, px, 4.35, pz, 0.85, 0.45, 0.85, SNOW_C, SNOW_MAT,
			{ query = false, name = "PostSnowCap" })
		if i < n then
			local mx, mz = x1 + (x2 - x1) * (t + 0.5 / n), z1 + (z2 - z1) * (t + 0.5 / n)
			for _, ry in ipairs({ 1.4, 3.1 }) do
				box(m, mx, ry, mz, 0.22, 0.55, len / n + 0.3, color,
					Enum.Material.WoodPlanks, yaw, { name = "FenceRail" })
			end
			-- pickets between posts
			for k = 1, 3 do
				local tt = t + (k / 4) / n
				box(m, x1 + (x2 - x1) * tt, 1.9 + (r:NextNumber() - 0.5) * 0.12,
					z1 + (z2 - z1) * tt, 0.55, 3.8, 0.16, color,
					Enum.Material.WoodPlanks, yaw, { name = "Picket" })
			end
		end
	end
	driftLine(m, x1, z1 + 1.4, x2, z2 + 1.4, 0, 0.85, seed + 3)
	return m
end
-- icicles hanging from an eave segment
local function icicles(parent, x1, y, z1, x2, z2, seed)
	local r = Random.new(seed)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local n = math.floor(len / 1.15)
	for i = 0, n do
		if r:NextNumber() < 0.72 then
			local t = i / math.max(n, 1)
			local h = 0.7 + r:NextNumber() * 1.7
			local p = box(parent, x1 + (x2 - x1) * t, y - h / 2, z1 + (z2 - z1) * t,
				0.22 + r:NextNumber() * 0.16, h, 0.22 + r:NextNumber() * 0.16,
				ICE_C, ICE_MAT, 0,
				{ mesh = "cone", transp = 0.28, query = false, shadow = false,
					name = "Icicle", refl = 0.35 })
			p.CFrame = p.CFrame * CFrame.Angles(math.pi, 0, 0)
		end
	end
end

---------------------------------------------------------------- HOUSE
-- Front faces +Z. opts: w,d,wall,trim,roof,garage(-1|0|1),stories,seed
local function makeHouse(parent, cx, cz, opts)
	opts = opts or {}
	local w, d = opts.w or 44, opts.d or 36
	local stories = opts.stories or 2
	local wallH = stories * 9.5
	local wall = opts.wall or Color3.fromRGB(196, 178, 152)
	local trim = opts.trim or Color3.fromRGB(245, 242, 235)
	local roofC = opts.roof or Color3.fromRGB(84, 62, 58)
	local r = Random.new(opts.seed or 7)
	local m = model(parent, opts.name or "House")
	-- foundation + walls (collide)
	box(m, cx, 0.8, cz, w + 1.6, 1.6, d + 1.6, Color3.fromRGB(118, 116, 112),
		Enum.Material.Concrete, 0, { collide = true, name = "Foundation" })
	box(m, cx, 1.6 + wallH / 2, cz - d / 2 + 0.6, w, wallH, 1.2, wall,
		Enum.Material.WoodPlanks, 0, { collide = true, name = "WallBack" })
	box(m, cx - w / 2 + 0.6, 1.6 + wallH / 2, cz, 1.2, wallH, d, wall,
		Enum.Material.WoodPlanks, 0, { collide = true, name = "WallLeft" })
	box(m, cx + w / 2 - 0.6, 1.6 + wallH / 2, cz, 1.2, wallH, d, wall,
		Enum.Material.WoodPlanks, 0, { collide = true, name = "WallRight" })
	-- front wall segments leaving door gap at doorX
	local doorX = cx + (opts.doorOff or -w * 0.22)
	local frontZ = cz + d / 2 - 0.6
	local leftW = (doorX - 2.2) - (cx - w / 2)
	local rightW = (cx + w / 2) - (doorX + 2.2)
	box(m, cx - w / 2 + leftW / 2, 1.6 + wallH / 2, frontZ, leftW, wallH, 1.2,
		wall, Enum.Material.WoodPlanks, 0, { collide = true, name = "WallFrontL" })
	box(m, doorX + 2.2 + rightW / 2, 1.6 + wallH / 2, frontZ, rightW, wallH, 1.2,
		wall, Enum.Material.WoodPlanks, 0, { collide = true, name = "WallFrontR" })
	box(m, doorX, 1.6 + 7.6 + (wallH - 7.6) / 2, frontZ, 4.4, wallH - 7.6, 1.2,
		wall, Enum.Material.WoodPlanks, 0, { collide = true, name = "WallFrontTop" })
	-- siding shadow lines + corner trim + frieze
	-- Round 4: lines were wall-coloured, so facades read as one flat
	-- slab in the arrival eye. Darker + thicker + denser = real siding.
	local sidingC = Color3.new(wall.R * 0.74, wall.G * 0.74, wall.B * 0.76)
	for i = 1, math.floor(wallH / 1.55) do
		local y = 1.6 + i * 1.55
		box(m, cx, y, frontZ + 0.66, w, 0.22, 0.12, sidingC, Enum.Material.WoodPlanks,
			0, { query = false, shadow = false, name = "SidingLine" })
		box(m, cx - w / 2 - 0.04, y, cz, 0.12, 0.22, d, sidingC,
			Enum.Material.WoodPlanks, 0, { query = false, shadow = false, name = "SidingLine" })
		box(m, cx + w / 2 + 0.04, y, cz, 0.12, 0.22, d, sidingC,
			Enum.Material.WoodPlanks, 0, { query = false, shadow = false, name = "SidingLine" })
	end
	for _, sx in ipairs({ -1, 1 }) do
		box(m, cx + sx * (w / 2 - 0.3), 1.6 + wallH / 2, frontZ + 0.45, 1.1, wallH, 0.5,
			trim, Enum.Material.Wood, 0, { name = "CornerTrim" })
	end
	box(m, cx, 1.6 + wallH - 0.5, frontZ + 0.4, w + 0.6, 1, 0.6, trim,
		Enum.Material.Wood, 0, { name = "Frieze" })
	-- windows: warm glow, frame, muntins, shutters, snowy sill
	local function window(x, y, z, yaw)
		local cf = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), 0)
		local lit = r:NextNumber() < 0.75
		P(m, Vector3.new(3.9, 5.1, 0.35), cf, trim, Enum.Material.Wood, { name = "WinFrame" })
		P(m, Vector3.new(3.3, 4.5, 0.42), cf,
			lit and Color3.fromRGB(255, 196, 110) or Color3.fromRGB(46, 62, 80),
			lit and Enum.Material.Neon or Enum.Material.Glass,
			{ name = "WinGlass", noJitter = true, refl = 0.3 })
		P(m, Vector3.new(0.18, 4.5, 0.5), cf, trim, Enum.Material.Wood,
			{ query = false, name = "MuntinV" })
		P(m, Vector3.new(3.3, 0.18, 0.5), cf, trim, Enum.Material.Wood,
			{ query = false, name = "MuntinH" })
		for _, sx in ipairs({ -1, 1 }) do
			P(m, Vector3.new(1.15, 5.1, 0.22),
				cf * CFrame.new(sx * 2.65, 0, -0.05),
				opts.shutter or Color3.fromRGB(70, 96, 84), Enum.Material.WoodPlanks,
				{ name = "Shutter" })
		end
		local sill = (cf * CFrame.new(0, -2.75, 0.35)).Position
		blob(m, sill.X - OFF.x, sill.Y, sill.Z - OFF.z, 4.4, 0.55, 1,
			SNOW_C, SNOW_MAT, { query = false, yaw = yaw, name = "SillSnow" })
		if lit then
			-- interior silhouette layer just inside the glass: curtains
			-- always, plus a lamp / tree / person variant, frost corners
			local sil = Color3.fromRGB(96, 58, 44)
			for _, sx in ipairs({ -1, 1 }) do
				P(m, Vector3.new(0.85, 4.5, 0.07),
					cf * CFrame.new(sx * 1.28, 0, 0.3),
					Color3.fromRGB(150, 66, 58), Enum.Material.Fabric,
					{ query = false, shadow = false, name = "Curtain" })
			end
			local variant = r:NextInteger(1, 3)
			if variant == 1 then -- table lamp
				P(m, Vector3.new(0.16, 1.5, 0.07), cf * CFrame.new(0.55, -1.45, 0.3),
					sil, Enum.Material.SmoothPlastic, { query = false, shadow = false, name = "LampStem" })
				P(m, Vector3.new(1.05, 0.85, 0.07), cf * CFrame.new(0.55, -0.35, 0.3),
					Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
					{ query = false, shadow = false, name = "LampShade", noJitter = true })
			elseif variant == 2 then -- little tree with baubles
				P(m, Vector3.new(1.7, 3.1, 0.07), cf * CFrame.new(-0.4, -0.55, 0.3),
					Color3.fromRGB(34, 84, 52), Enum.Material.Grass,
					{ query = false, shadow = false, mesh = "cone", name = "WindowTree" })
				for i = 1, 5 do
					P(m, Vector3.new(0.22, 0.22, 0.08),
						cf * CFrame.new(-0.4 + (r:NextNumber() - 0.5) * 1.1,
							-1.7 + r:NextNumber() * 2.4, 0.34),
						({ Color3.fromRGB(220, 70, 60), Color3.fromRGB(255, 205, 80),
							Color3.fromRGB(120, 200, 250) })[r:NextInteger(1, 3)],
						Enum.Material.Neon, { query = false, shadow = false,
							shape = Enum.PartType.Ball, name = "Bauble", noJitter = true })
				end
			else -- person at the window
				P(m, Vector3.new(0.95, 1.05, 0.07), cf * CFrame.new(0.35, 0.55, 0.3),
					sil, Enum.Material.SmoothPlastic,
					{ query = false, shadow = false, shape = Enum.PartType.Ball, name = "WindowPersonHead" })
				P(m, Vector3.new(1.5, 1.7, 0.07), cf * CFrame.new(0.35, -0.85, 0.3),
					sil, Enum.Material.SmoothPlastic,
					{ query = false, shadow = false, name = "WindowPersonBody" })
			end
			for _, fx in ipairs({ -1.45, 1.45 }) do
				for _, fy in ipairs({ -2.0, 2.0 }) do
					local frost = P(m, Vector3.new(0.75, 0.75, 0.05),
						cf * CFrame.new(fx, fy, 0.33) * CFrame.Angles(0, 0, math.pi / 4),
						Color3.fromRGB(232, 244, 252), Enum.Material.SmoothPlastic,
						{ query = false, shadow = false, transp = 0.45, name = "FrostCorner" })
				end
			end
			local pool = (cf * CFrame.new(0, -y + 0.16, 3.4)).Position
			local disc = box(m, pool.X - OFF.x, 0.16, pool.Z - OFF.z, 0.07, 8, 8,
				Color3.fromRGB(255, 214, 150), Enum.Material.SmoothPlastic, 0,
				{ shape = Enum.PartType.Cylinder, transp = 0.9, query = false,
					shadow = false, name = "WindowGlowPool", noJitter = true })
			disc.CFrame = disc.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		end
	end
	local winXs = {}
	for i = 0, 3 do winXs[#winXs + 1] = cx - w / 2 + (i + 0.5) * (w / 4) end
	for s = 0, stories - 1 do
		local y = 6.4 + s * 9.5
		for _, wx in ipairs(winXs) do
			if not (s == 0 and math.abs(wx - doorX) < 6) then
				window(wx, y, frontZ + 0.72, 0)
			end
		end
		window(cx - w / 2 - 0.05, y, cz - d * 0.22, -90)
		window(cx - w / 2 - 0.05, y, cz + d * 0.22, -90)
		window(cx + w / 2 + 0.05, y, cz - d * 0.22, 90)
		window(cx + w / 2 + 0.05, y, cz + d * 0.22, 90)
	end
	-- door stands OPEN (round-3 wave 2: house is enterable, warm
	-- interior inside; no new clearable surface -- floor is dressing)
	box(m, doorX - 2.1, 5.4, frontZ - 2.2, 4.2, 7.6, 0.45,
		opts.door or Color3.fromRGB(122, 44, 40), Enum.Material.Wood, 74,
		{ collide = true, name = "FrontDoorOpen" })
	box(m, doorX, 7.6, frontZ + 0.66, 2.2, 2.4, 0.16,
		Color3.fromRGB(255, 200, 120), Enum.Material.Neon, 0,
		{ name = "DoorGlass", noJitter = true })
	local wreath = box(m, doorX - 3.6, 5.6, frontZ - 3.4, 0.35, 1.7, 1.7,
		Color3.fromRGB(36, 82, 50), Enum.Material.Grass, 0,
		{ shape = Enum.PartType.Cylinder, name = "Wreath" })
	wreath.CFrame = wreath.CFrame * CFrame.Angles(0, math.pi / 2, 0)
	blob(m, doorX, 9.6, frontZ + 0.5, 3.6, 0.45, 0.8, SNOW_C, SNOW_MAT, { query = false, name = "DoorHeaderSnow" })
	local porchZ = cz + d / 2 + 4.2
	box(m, doorX, 1.5, porchZ, 13, 0.7, 8.6, Color3.fromRGB(128, 124, 118),
		Enum.Material.Concrete, 0, { collide = true, name = "PorchDeck" })
	for _, sx in ipairs({ -5.6, 5.6 }) do
		box(m, doorX + sx, 6.2, porchZ + 3.6, 0.7, 9.4, 0.7, trim,
			Enum.Material.Wood, 0, { collide = true, name = "PorchPost" })
	end
	local porchRoof = P(m, Vector3.new(14.5, 3.2, 10),
		CFrame.new(doorX, 12.4, porchZ + 0.6) * CFrame.Angles(0, math.pi, 0),
		roofC, Enum.Material.Slate, { wedge = true, name = "PorchRoof" })
	blob(m, doorX, 13.6, porchZ - 1.4, 13.5, 1.1, 5.5, SNOW_C, SNOW_MAT,
		{ query = false, name = "PorchRoofSnow" })
	icicles(m, doorX - 6.8, 11.1, porchZ + 5.2, doorX + 6.8, porchZ + 5.2,
		(opts.seed or 7) + 31)
	local lamp = box(m, doorX + 3.4, 8.6, frontZ + 0.9, 0.7, 1.1, 0.7,
		Color3.fromRGB(255, 205, 130), Enum.Material.Neon, 0,
		{ name = "PorchLamp", noJitter = true })
	-- porch life: welcome mat, boot pair, lantern, firewood stack
	box(m, doorX, 1.92, porchZ + 1.2, 4.6, 0.12, 2.6,
		Color3.fromRGB(120, 52, 44), Enum.Material.Fabric, 0,
		{ name = "WelcomeMat", query = false })
	for _, bx in ipairs({ doorX - 3.4, doorX - 2.5 }) do
		box(m, bx, 2.35, porchZ - 2.6, 0.75, 1.1, 1.7,
			Color3.fromRGB(52, 44, 40), Enum.Material.Rubber, 8,
			{ name = "PorchBoot", query = false })
		blob(m, bx, 2.95, porchZ - 2.6, 0.8, 0.25, 1.2, SNOW_C, SNOW_MAT,
			{ query = false })
	end
	box(m, doorX + 4.6, 2.5, porchZ + 2.8, 0.9, 1.3, 0.9,
		Color3.fromRGB(255, 190, 110), Enum.Material.Neon, 0,
		{ name = "PorchLantern", noJitter = true, query = false })
	for row = 0, 2 do
		for i = 0, 4 - row do
			local log = box(m, doorX - 9.2 + i * 1.05 + row * 0.5,
				0.65 + row * 0.95, porchZ - 1, 0.95, 0.95, 3.6,
				Color3.fromRGB(104, 76, 52), Enum.Material.Wood, 0,
				{ shape = Enum.PartType.Cylinder, name = "FirewoodLog" })
			log.CFrame = log.CFrame * CFrame.Angles(math.pi / 2, 0, 0)
		end
	end
	blob(m, doorX - 7.2, 3.6, porchZ - 1, 5.6, 0.7, 4, SNOW_C, SNOW_MAT,
		{ query = false, name = "FirewoodSnow" })
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 200, 135)
	pl.Brightness = 1.4
	pl.Range = 30
	pl.Parent = lamp
	-- INTERIOR (wave 2): living room + kitchen + dining + loft.
	-- Door path stays clear; furniture hugs walls. All dressing --
	-- the clearable job stays outside on drive/walk/porch steps.
	do
		local inC = Color3.fromRGB(232, 220, 198)
		box(m, cx, 1.45, cz, w - 2.4, 0.6, d - 2.4,
			Color3.fromRGB(154, 118, 86), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "InteriorFloor" })
		for tx = -3, 3 do
			box(m, cx + tx * (w / 7.5), 1.78, cz, 0.18, 0.05, d - 3,
				Color3.fromRGB(122, 92, 64), Enum.Material.Wood, 0,
				{ query = false, shadow = false, name = "InteriorFloorSeam" })
		end
		box(m, cx + 4, 1.85, cz - 2, 17, 0.14, 12,
			Color3.fromRGB(146, 62, 54), Enum.Material.Fabric, 0,
			{ query = false, name = "InteriorRug" })
		box(m, cx + 4, 1.94, cz - 2, 14.6, 0.08, 9.6,
			Color3.fromRGB(196, 150, 104), Enum.Material.Fabric, 0,
			{ query = false, shadow = false, name = "InteriorRugInner" })
		-- fireplace on back wall + glow + mantel stockings
		local fx2 = cx + 4
		box(m, fx2, 4.6, cz - d / 2 + 2.1, 9, 5.8, 2.6,
			Color3.fromRGB(128, 82, 68), Enum.Material.Brick, 0,
			{ collide = true, name = "InteriorFireplace" })
		local fire = box(m, fx2, 3.4, cz - d / 2 + 3.5, 4.6, 3.2, 0.4,
			Color3.fromRGB(255, 166, 70), Enum.Material.Neon, 0,
			{ query = false, name = "InteriorFireGlow", noJitter = true })
		local fpl = Instance.new("PointLight")
		fpl.Color = Color3.fromRGB(255, 186, 110)
		fpl.Brightness = 1.6
		fpl.Range = 24
		fpl.Parent = fire
		box(m, fx2, 7.8, cz - d / 2 + 2.3, 10, 0.55, 3,
			Color3.fromRGB(104, 74, 50), Enum.Material.Wood, 0,
			{ name = "InteriorMantel" })
		for i = -1, 1 do
			box(m, fx2 + i * 2.6, 6.7, cz - d / 2 + 3.9, 0.95, 1.7, 0.3,
				({ Color3.fromRGB(196, 60, 52), Color3.fromRGB(70, 140, 90),
					Color3.fromRGB(240, 190, 70) })[i + 2],
				Enum.Material.Fabric, 0, { query = false, name = "InteriorStocking" })
		end
		-- ROUND 6 interior: hearth stone, ember bed, log stack, throw
		box(m, fx2, 1.95, cz - d / 2 + 4.6, 10.5, 0.35, 3.4,
			Color3.fromRGB(104, 100, 96), Enum.Material.Slate, 0,
			{ query = false, name = "R6HearthStone" })
		for i = 0, 4 do
			blob(m, fx2 - 1.8 + i * 0.9, 2.25, cz - d / 2 + 3.9, 0.8, 0.45, 0.8,
				Color3.fromRGB(255, 120, 50), Enum.Material.Neon,
				{ query = false, shadow = false, name = "R6Ember", noJitter = true })
		end
		for i = 0, 2 do
			local lg = box(m, fx2 + 6.8, 2.3 + i * 0.75, cz - d / 2 + 3.2,
				0.72, 3.4, 0.72, Color3.fromRGB(104, 76, 52), Enum.Material.Wood, 0,
				{ shape = Enum.PartType.Cylinder, query = false, name = "R6HearthLog" })
			lg.CFrame = lg.CFrame * CFrame.Angles(math.pi / 2, 0, 0)
		end
		-- sofa facing the fire + cushions + coffee table + mugs
		local sofaC = Color3.fromRGB(84, 104, 92)
		box(m, fx2, 3.1, cz - 2 + 6.5, 11, 2.6, 3.4, sofaC,
			Enum.Material.Fabric, 0, { collide = true, name = "InteriorSofa" })
		box(m, fx2, 4.9, cz - 2 + 8.1, 11, 2.4, 1.1, sofaC,
			Enum.Material.Fabric, 0, { name = "InteriorSofaBack" })
		for i = -1, 1 do
			blob(m, fx2 + i * 3.4, 4.6, cz - 2 + 7.2, 2.5, 1.5, 1.2,
				i == 0 and Color3.fromRGB(214, 160, 90) or inC,
				Enum.Material.Fabric, { query = false, name = "InteriorCushion" })
		end
		box(m, fx2, 2.9, cz - 2 + 1.2, 6.4, 0.45, 3,
			Color3.fromRGB(110, 80, 54), Enum.Material.Wood, 0,
			{ collide = true, name = "InteriorCoffeeTable" })
		for i = -1, 1, 2 do
			box(m, fx2 + i * 1.8, 3.5, cz - 2 + 1.2, 0.62, 0.72, 0.62,
				Color3.fromRGB(196, 60, 52), Enum.Material.SmoothPlastic, 0,
				{ shape = Enum.PartType.Cylinder, query = false, name = "InteriorMug" })
		end
		-- kitchen counter east wall + stools + kettle
		box(m, cx + w / 2 - 4.2, 3.6, cz + 4, 5.4, 3.7, 15,
			Color3.fromRGB(96, 118, 112), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "InteriorKitchen" })
		box(m, cx + w / 2 - 4.2, 5.65, cz + 4, 6, 0.45, 15.6, inC,
			Enum.Material.Marble, 0, { name = "InteriorKitchenTop" })
		for i = 0, 2 do
			local stool = box(m, cx + w / 2 - 9.4, 3.6, cz - 1 + i * 5,
				0.45, 2.3, 2.3, Color3.fromRGB(150, 70, 56),
				Enum.Material.Fabric, 0,
				{ shape = Enum.PartType.Cylinder, collide = true, name = "InteriorStool" })
			stool.CFrame = stool.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		end
		blob(m, cx + w / 2 - 4.2, 6.5, cz + 8.5, 1.5, 1.3, 1.5,
			Color3.fromRGB(70, 74, 82), Enum.Material.Metal, { query = false, name = "InteriorKettle" })
		-- dining table west + chairs + pendant
		box(m, cx - w / 2 + 9, 3.9, cz + 5, 9, 0.5, 5.6,
			Color3.fromRGB(122, 88, 58), Enum.Material.Wood, 0,
			{ collide = true, name = "InteriorDiningTable" })
		for _, ch in ipairs({ { -3, -4.2 }, { 3, -4.2 }, { -3, 4.2 }, { 3, 4.2 } }) do
			box(m, cx - w / 2 + 9 + ch[1], 3.1, cz + 5 + ch[2], 2.1, 2.7, 0.5,
				Color3.fromRGB(104, 74, 50), Enum.Material.Wood, 0,
				{ collide = true, name = "InteriorChair" })
		end
		local pend = box(m, cx - w / 2 + 9, 9.6, cz + 5, 2.6, 1.5, 2.6,
			Color3.fromRGB(255, 214, 150), Enum.Material.Neon, 0,
			{ query = false, name = "InteriorPendant", noJitter = true })
		local ppl = Instance.new("PointLight")
		ppl.Color = Color3.fromRGB(255, 216, 160)
		ppl.Brightness = 1.2
		ppl.Range = 22
		ppl.Parent = pend
		-- bookshelf + wall art + coat hooks by the door
		box(m, cx - w / 2 + 2.6, 5.4, cz - 6, 2.2, 7.4, 9,
			Color3.fromRGB(96, 68, 46), Enum.Material.Wood, 0,
			{ collide = true, name = "InteriorBookshelf" })
		for lvl = 0, 2 do
			for i = 0, 4 do
				box(m, cx - w / 2 + 3.8, 3.2 + lvl * 2.3, cz - 9.4 + i * 1.7,
					0.5, 1.6, 1.15,
					({ Color3.fromRGB(196, 70, 58), Color3.fromRGB(70, 120, 170),
						Color3.fromRGB(240, 190, 80), Color3.fromRGB(90, 150, 90),
						Color3.fromRGB(150, 90, 160) })[(i + lvl) % 5 + 1],
					Enum.Material.SmoothPlastic, 0,
					{ query = false, name = "InteriorBook" })
			end
		end
		sign(m, cx - 6, 8.2, cz - d / 2 + 1.5, 8, 3.6, 180,
			"FIRST SNOW", "the year the driveway won", Color3.fromRGB(70, 96, 120), inC)
		for i = 0, 2 do
			box(m, doorX + 5.4 + i * 2.2, 5.6, frontZ - 1.5, 1.5, 3.6, 0.7,
				COATS[(i + (opts.seed or 7)) % #COATS + 1], Enum.Material.Fabric, 0,
				{ query = false, name = "InteriorCoatHook" })
		end
		-- entry runner door -> rug + armchair/lamp by the fire + beams
		box(m, doorX + 2, 1.86, cz + d / 2 - 7.5, 5.4, 0.13, 13,
			Color3.fromRGB(96, 116, 140), Enum.Material.Fabric, 0,
			{ query = false, name = "InteriorRunner" })
		box(m, fx2 - 9.5, 3.2, cz - d / 2 + 7.5, 4.6, 2.9, 4.2,
			Color3.fromRGB(160, 96, 70), Enum.Material.Fabric, 24,
			{ collide = true, name = "InteriorArmchair" })
		box(m, fx2 - 13.5, 4.4, cz - d / 2 + 5.5, 0.4, 5.6, 0.4,
			Color3.fromRGB(60, 54, 50), Enum.Material.Metal, 0,
			{ query = false, name = "InteriorFloorLampStem" })
		blob(m, fx2 - 13.5, 7.6, cz - d / 2 + 5.5, 2.3, 1.7, 2.3,
			Color3.fromRGB(255, 226, 176), Enum.Material.Neon,
			{ query = false, name = "InteriorFloorLampShade", noJitter = true })
		box(m, fx2, 11.5, cz - d / 2 + 2.1, 6.4, 7.6, 2.4,
			Color3.fromRGB(138, 90, 74), Enum.Material.Brick, 0,
			{ name = "InteriorChimneyBreast" })
		for i = -1, 1 do
			box(m, cx + i * (w / 3.4), 11.3, cz, 1.1, 1.3, d - 3,
				Color3.fromRGB(96, 68, 46), Enum.Material.Wood, 0,
				{ name = "InteriorCeilingBeam" })
		end
		blob(m, cx + w / 2 - 4.6, 3.6, cz - d / 2 + 4.6, 3.4, 3.8, 3.4,
			Color3.fromRGB(52, 110, 70), Enum.Material.Grass,
			{ query = false, name = "InteriorPlant" })
		box(m, cx + w / 2 - 4.6, 2.4, cz - d / 2 + 4.6, 2.2, 1.6, 2.2,
			Color3.fromRGB(160, 96, 66), Enum.Material.Brick, 0,
			{ collide = true, name = "InteriorPlantPot" })
		-- loft over the back-left corner: stairs + platform + bed
		for i = 0, 6 do
			box(m, cx - w / 2 + 4.6, 2.3 + i * 1.18, cz - d / 2 + 15.5 - i * 1.9,
				4.4, 0.55, 2.1, Color3.fromRGB(122, 92, 64),
				Enum.Material.WoodPlanks, 0,
				{ collide = true, name = "InteriorStair" })
		end
		box(m, cx - w / 2 + 10.5, 10.1, cz - d / 2 + 6.5, 17, 0.6, 11,
			Color3.fromRGB(140, 106, 76), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "InteriorLoft" })
		box(m, cx - w / 2 + 8.5, 11.2, cz - d / 2 + 5.5, 9, 1.6, 5.4, inC,
			Enum.Material.Fabric, 0, { collide = true, name = "InteriorBed" })
		blob(m, cx - w / 2 + 8.5, 12.2, cz - d / 2 + 5.5, 8.6, 1.1, 5,
			Color3.fromRGB(150, 70, 64), Enum.Material.Fabric,
			{ query = false, name = "InteriorBlanket" })
		box(m, cx - w / 2 + 10.5, 11.6, cz - d / 2 + 11.8, 17, 0.4, 0.4,
			Color3.fromRGB(96, 68, 46), Enum.Material.Wood, 0,
			{ collide = true, name = "InteriorLoftRail" })
	end
	-- main roof: two wedges + snow blanket blobs + ridge + gutters + icicles
	local roofY = 1.6 + wallH
	local roofH = math.min(13, d * 0.36)
	for _, sgn in ipairs({ 1, -1 }) do
		local cf = CFrame.new(cx, roofY + roofH / 2, cz + sgn * (d / 4 + 0.8))
			* CFrame.Angles(0, sgn > 0 and math.pi or 0, 0)
		P(m, Vector3.new(w + 4.5, roofH, d / 2 + 3.4), cf, roofC,
			Enum.Material.Slate, { wedge = true, collide = true, name = "RoofSlope" })
		-- snow blanket: base slab-blob + overlapping mounds on the slope
		local slope = math.atan2(roofH, d / 2 + 3.4)
		-- wave 4: segmented base (single slab read as a perfect oval)
		for seg = -1, 1 do
			local baseSlab = blob(m, cx + seg * (w / 3),
				roofY + roofH * 0.52 + 0.35 + (seg == 0 and 0.18 or 0),
				cz + sgn * (d / 4 + 1.2 + seg * 0.7),
				w / 3 + 3.2, 1.35, d / 2 + 3.2,
				seg == 0 and SNOW_C or SNOW_SHADOW_C, SNOW_MAT,
				{ query = false, name = "RoofSnowBase" })
			baseSlab.CFrame = baseSlab.CFrame
				* CFrame.Angles(sgn * slope * 0.92, 0, 0)
		end
		for i = 0, 8 do
			for j = 0, 2 do
				local fx = cx - w / 2 + (i + 0.5) * (w / 9) + (r:NextNumber() - 0.5) * 1.6
				local t = j / 2 -- 0 ridge, 1 eave
				local fz = cz + sgn * (1.5 + t * (d / 2 + 1.6))
				local fy = roofY + roofH * (1 - t * 0.92) + 0.5
				local b = blob(m, fx, fy, fz, w / 6.8, 1.5, d / 3.6,
					r:NextNumber() < 0.2 and SNOW_SHADOW_C or SNOW_C, SNOW_MAT,
					{ query = false, name = "RoofSnow" })
				b.CFrame = b.CFrame * CFrame.Angles(sgn * slope * 0.85, 0, 0)
			end
		end
		-- WAVE5: shingle shadow lines + pale fascia so the slope is not
		-- one flat dark slab where snow blanket thins at the eave.
		for li = 1, 3 do
			local lt = li / 4
			local line = box(m, cx, roofY + roofH * (1 - lt * 0.92) + 0.28,
				cz + sgn * (1.5 + lt * (d / 2 + 1.6)), w + 4.2, 0.16, 0.5,
				Color3.new(roofC.R * 0.55, roofC.G * 0.55, roofC.B * 0.55),
				Enum.Material.Slate, 0, { name = "Wave5ShingleLine", query = false })
			line.CFrame = line.CFrame * CFrame.Angles(sgn * slope * 0.92, 0, 0)
		end
		box(m, cx, roofY - 0.35, cz + sgn * (d / 2 + 2.45), w + 4.7, 0.7, 0.35,
			Color3.fromRGB(238, 236, 228), Enum.Material.Wood, 0,
			{ name = "Wave5Fascia", query = false })
		box(m, cx, roofY + 0.15, cz + sgn * (d / 2 + 2.3), w + 4.6, 0.55, 0.8,
			Color3.fromRGB(210, 212, 214), Enum.Material.Metal, 0, { name = "Gutter" })
		blob(m, cx, roofY + 0.55, cz + sgn * (d / 2 + 2.3), w + 4.2, 0.6, 1.1,
			SNOW_C, SNOW_MAT, { query = false, name = "GutterSnow" })
		icicles(m, cx - w / 2 - 1.6, roofY - 0.1, cz + sgn * (d / 2 + 2.6),
			cx + w / 2 + 1.6, cz + sgn * (d / 2 + 2.6), (opts.seed or 7) + 47 + sgn)
		for _, sx in ipairs({ -1, 1 }) do
			box(m, cx + sx * (w / 2 + 1.7), roofY / 2, cz + sgn * (d / 2 + 2.3),
				0.45, roofY, 0.45, Color3.fromRGB(200, 202, 205),
				Enum.Material.Metal, 0, { name = "Downspout" })
		end
	end
	blob(m, cx, roofY + roofH + 0.5, cz, w + 3.6, 1.3, 3.4, SNOW_C, SNOW_MAT,
		{ query = false, name = "RidgeSnow" })
	-- gable triangles (wedges rotated) + round attic window
	for _, sx in ipairs({ -1, 1 }) do
		P(m, Vector3.new(d - 1, roofH, 1.1),
			CFrame.new(cx + sx * (w / 2 - 0.55), roofY + roofH / 2, cz)
				* CFrame.Angles(0, sx > 0 and math.pi / 2 or -math.pi / 2, 0),
			wall, Enum.Material.WoodPlanks, { wedge = true, name = "Gable" })
	end
	-- chimney + smoke puffs (static soft blobs; client animates breath/fog)
	local chX, chZ = cx + w * 0.3, cz - d * 0.18
	box(m, chX, roofY + roofH - 1, chZ, 3.4, 10, 3.4,
		Color3.fromRGB(138, 82, 70), Enum.Material.Brick, 0,
		{ collide = true, name = "Chimney" })
	blob(m, chX, roofY + roofH + 4.2, chZ, 3.9, 0.8, 3.9, SNOW_C, SNOW_MAT,
		{ query = false, name = "ChimneySnow" })
	for i = 1, 4 do
		blob(m, chX + i * 1.5, roofY + roofH + 5.6 + i * 1.9, chZ - i * 0.7,
			1.6 + i * 0.9, 1.2 + i * 0.6, 1.6 + i * 0.9,
			Color3.fromRGB(228, 233, 240), Enum.Material.SmoothPlastic,
			{ transp = 0.45 + i * 0.11, query = false, shadow = false, name = "SmokePuff" })
	end
	-- garage wing
	if opts.garage and opts.garage ~= 0 then
		local gx = cx + opts.garage * (w / 2 + 13)
		local gw, gd, gh = 26, 30, 11
		box(m, gx, 0.8, cz + 2, gw + 1.4, 1.6, gd + 1.4,
			Color3.fromRGB(118, 116, 112), Enum.Material.Concrete, 0,
			{ collide = true, name = "GarageFoundation" })
		box(m, gx, 1.6 + gh / 2, cz + 2 - gd / 2 + 0.6, gw, gh, 1.2, wall,
			Enum.Material.WoodPlanks, 0, { collide = true, name = "GarageBack" })
		for _, sx in ipairs({ -1, 1 }) do
			box(m, gx + sx * (gw / 2 - 0.6), 1.6 + gh / 2, cz + 2, 1.2, gh, gd,
				wall, Enum.Material.WoodPlanks, 0, { collide = true, name = "GarageSide" })
		end
		local gFront = cz + 2 + gd / 2 - 0.6
		box(m, gx, 1.6 + gh - 1.1, gFront, gw, 2.2, 1.2, wall,
			Enum.Material.WoodPlanks, 0, { collide = true, name = "GarageHeader" })
		for _, sx in ipairs({ -1, 1 }) do
			box(m, gx + sx * (gw / 2 - 1.6), 1.6 + (gh - 2.2) / 2, gFront, 3.2,
				gh - 2.2, 1.2, wall, Enum.Material.WoodPlanks, 0,
				{ collide = true, name = "GarageJamb" })
		end
		-- sectional door with panel lines + windows + snow drift at base
		local doorW = gw - 6.4
		box(m, gx, 1.6 + (gh - 2.2) / 2, gFront + 0.15, doorW, gh - 2.2, 0.5,
			trim, Enum.Material.Metal, 0, { collide = true, name = "GarageDoor" })
		for i = 1, 3 do
			box(m, gx, 1.6 + i * (gh - 2.2) / 4, gFront + 0.46, doorW, 0.16, 0.12,
				Color3.fromRGB(170, 168, 160), Enum.Material.Metal, 0,
				{ query = false, shadow = false, name = "GaragePanelLine" })
		end
		for i = 0, 3 do
			box(m, gx - doorW / 2 + (i + 0.5) * (doorW / 4), 1.6 + gh - 3.6,
				gFront + 0.46, doorW / 5.2, 1.5, 0.14,
				Color3.fromRGB(255, 202, 125), Enum.Material.Neon, 0,
				{ query = false, name = "GarageWindow", noJitter = true })
		end
		driftLine(m, gx - doorW / 2, gFront + 1.6, gx + doorW / 2, gFront + 1.9,
			0.2, 0.75, (opts.seed or 7) + 61)
		for _, sgn in ipairs({ 1, -1 }) do
			P(m, Vector3.new(gw + 3.6, 6.5, gd / 2 + 2.6),
				CFrame.new(gx, 1.6 + gh + 3.25, cz + 2 + sgn * (gd / 4 + 0.6))
					* CFrame.Angles(0, sgn > 0 and math.pi or 0, 0),
				roofC, Enum.Material.Slate, { wedge = true, name = "GarageRoof" })
			-- wave 4: snow blanket tilted to the roof slope (was a
			-- flat oval slab floating over the wedge in renders)
			local gSlope = math.atan2(6.5, gd / 2 + 2.6)
			for seg = -1, 1 do
				local gBase = blob(m, gx + seg * (gw / 3),
					1.6 + gh + 4.35 + (seg == 0 and 0.15 or 0),
					cz + 2 + sgn * (gd / 4 + 0.6 + seg * 0.6),
					gw / 3 + 2.8, 1.25, gd / 2 + 2.4,
					seg == 0 and SNOW_C or SNOW_SHADOW_C, SNOW_MAT,
					{ query = false, name = "GarageRoofSnowBase" })
				gBase.CFrame = gBase.CFrame
					* CFrame.Angles(sgn * gSlope * 0.92, 0, 0)
			end
			for i = 0, 6 do
				local gb = blob(m, gx - gw / 2 + (i + 0.5) * (gw / 7),
					1.6 + gh + 4.6, cz + 2 + sgn * (gd / 4 + 0.6),
					gw / 5.4, 1.4, gd / 2.9,
					i % 3 == 0 and SNOW_SHADOW_C or SNOW_C, SNOW_MAT,
					{ query = false, name = "GarageRoofSnow" })
				gb.CFrame = gb.CFrame * CFrame.Angles(sgn * gSlope * 0.85, 0, 0)
			end
		end
		icicles(m, gx - gw / 2, 1.6 + gh + 0.2, gFront + 2.2,
			gx + gw / 2, gFront + 2.2, (opts.seed or 7) + 67)
	end
	-- foundation drifts + bushes
	driftLine(m, cx - w / 2, frontZ + 1.7, cx + w / 2, frontZ + 1.7, 0, 0.9,
		(opts.seed or 7) + 71)
	driftLine(m, cx - w / 2 - 1.6, cz - d / 2, cx - w / 2 - 1.6, cz + d / 2, 0, 0.9,
		(opts.seed or 7) + 73)
	driftLine(m, cx + w / 2 + 1.6, cz - d / 2, cx + w / 2 + 1.6, cz + d / 2, 0, 0.9,
		(opts.seed or 7) + 79)
	return m, doorX, porchZ
end

---------------------------------------------------------------- LOTS
-- A clearable surface: axis-aligned pavement rect; client mask sits on top.
local function surf(list, zone, cx, cz, w, d, y, weights)
	list[#list + 1] = { zone = zone, cx = cx, cz = cz, w = w, d = d, y = y,
		snow = weights[1], deep = weights[2], ridge = weights[3], ice = weights[4] }
end
local PAVE = Color3.fromRGB(104, 106, 110)
local PAVE_DARK = Color3.fromRGB(78, 80, 86)
local function pavement(parent, cx, cz, w, d, y, seed, dark)
	box(parent, cx, y - 0.14, cz, w, 0.3, d, dark and PAVE_DARK or PAVE,
		Enum.Material.Concrete, 0, { collide = true, name = "Pavement" })
	-- expansion joints
	local r = Random.new(seed)
	local nx = math.floor(w / 9)
	for i = 1, nx do
		box(parent, cx - w / 2 + i * (w / (nx + 1)), y + 0.02, cz, 0.16, 0.05, d,
			Color3.fromRGB(70, 72, 76), Enum.Material.Concrete, 0,
			{ query = false, shadow = false, name = "Joint" })
	end
	local nz = math.floor(d / 9)
	for i = 1, nz do
		box(parent, cx, y + 0.02, cz - d / 2 + i * (d / (nz + 1)), w, 0.05, 0.16,
			Color3.fromRGB(70, 72, 76), Enum.Material.Concrete, 0,
			{ query = false, shadow = false, name = "Joint" })
	end
	speckle(parent, cx, cz, w, d, y + 0.03, math.floor(w * d / 26),
		{ Color3.fromRGB(88, 90, 94), Color3.fromRGB(122, 124, 128),
			Color3.fromRGB(96, 100, 108) }, Enum.Material.Concrete, seed + 1, 0.5, 1.5)
	-- icy sheen patches under the snow (revealed as you clear)
	for _ = 1, math.max(1, math.floor(w * d / 420)) do
		local p = blob(parent, cx + (r:NextNumber() - 0.5) * w * 0.8, y + 0.045,
			cz + (r:NextNumber() - 0.5) * d * 0.8,
			4 + r:NextNumber() * 6, 0.09, 3 + r:NextNumber() * 5,
			ICE_C, ICE_MAT, { transp = 0.45, query = false, shadow = false,
				name = "IceSheen", refl = 0.5 })
	end
end
-- plow ridge: chunky soft lumps along the curb (clearable ridge nodes sit here)
local function plowRidge(parent, x1, x2, z, seed)
	local r = Random.new(seed)
	local n = math.floor((x2 - x1) / 2.4)
	for i = 0, n do
		local x = x1 + i * 2.4 + (r:NextNumber() - 0.5)
		local s = 2.6 + r:NextNumber() * 1.8
		blob(parent, x, s * 0.22, z + (r:NextNumber() - 0.5) * 1.4,
			s, s * (0.5 + r:NextNumber() * 0.25), s * 0.9,
			r:NextNumber() < 0.3 and Color3.fromRGB(196, 206, 218) or SNOW_C,
			SNOW_MAT, { query = false, yaw = r:NextNumber() * 180, name = "PlowChunk" })
	end
end
local function dumpZoneMarker(parent, cx, cz, w, d)
	-- subtle: corner stakes + faint ring, no billboard clutter
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			box(parent, cx + sx * w / 2, 1.1, cz + sz * d / 2, 0.28, 2.2, 0.28,
				Color3.fromRGB(214, 120, 40), Enum.Material.Wood, 0,
				{ name = "DumpStake" })
			blob(parent, cx + sx * w / 2, 2.3, cz + sz * d / 2, 0.7, 0.4, 0.7,
				SNOW_C, SNOW_MAT, { query = false })
		end
	end
	-- tall corner flags: the throw target must read from the entry
	for _, sx in ipairs({ -1, 1 }) do
		box(parent, cx + sx * w / 2, 3.4, cz - d / 2, 0.16, 6.8, 0.16,
			Color3.fromRGB(90, 70, 50), Enum.Material.Wood, 0,
			{ name = "DumpFlagPole", query = false })
		box(parent, cx + sx * w / 2 + 1.1, 6.2, cz - d / 2, 2.2, 1.3, 0.12,
			Color3.fromRGB(240, 120, 32), Enum.Material.Fabric, 0,
			{ name = "DumpFlag", query = false, noJitter = true })
	end
	local ring = box(parent, cx, 0.32, cz, w, 0.06, d,
		Color3.fromRGB(120, 180, 230), Enum.Material.SmoothPlastic, 0,
		{ transp = 0.93, query = false, shadow = false, name = "DumpZoneTint",
			noJitter = true })
	return ring
end
local function saltBin(parent, x, z, owner)
	local m = model(parent, "SaltBin")
	box(m, x, 1.5, z, 4.6, 3, 3.2, Color3.fromRGB(196, 140, 44),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "SaltBinBox" })
	local lid = P(m, Vector3.new(5, 1.6, 3.8),
		CFrame.new(x, 3.7, z) * CFrame.Angles(0, math.pi, 0),
		Color3.fromRGB(150, 104, 36), Enum.Material.Wood,
		{ wedge = true, name = "SaltBinLid" })
	blob(m, x, 4.35, z - 0.7, 4.6, 0.7, 2.4, SNOW_C, SNOW_MAT, { query = false })
	sign(m, x, 1.7, z + 1.75, 3.6, 1.5, 0, "SALT", nil,
		Color3.fromRGB(250, 246, 235), Color3.fromRGB(90, 60, 20))
	local anchor = promptAnchor(m, x, 2.4, z + 2.6, "SaltBinAnchor")
	saltBins[#saltBins + 1] = { pos = Vector3.new(x + OFF.x, 2.4, z + 2.6 + OFF.z),
		owner = owner }
	addPrompt(anchor, "Refill salt", "Salt bin", function(player)
		local d = playerData[player]
		if not d then return end
		if owner and player ~= owner then
			if toast then toast(player, "That salt bin belongs to another site.") end
			return
		end
		d.salt = d.saltMax
		if toast then toast(player, "Salt hopper refilled.") end
		if broadcastState then broadcastState() end
	end)
	return m
end

-- Whole-property lot. cfg scales driveway/patio/sidewalk for tier sizing.
local function buildLot(parent, cfg, owner)
	local surfaces, dumps = {}, {}
	local seed = cfg.seed
	-- snowfield ground (collide everywhere: walk-grid support)
	box(parent, 0, -0.55, 6, 252, 1.1, 238, SNOW_C, SNOW_MAT, 0,
		{ collide = true, name = "SnowGround", noJitter = true })
	speckle(parent, 0, 6, 240, 226, 0.04, 90,
		{ SNOW_SHADOW_C, Color3.fromRGB(226, 236, 248), Color3.fromRGB(255, 255, 255) },
		SNOW_MAT, seed + 101, 1.2, 3.4)
	-- street: plowed asphalt with slush tracks + curb + ridge
	box(parent, 0, -0.1, 92, 252, 0.35, 30, Color3.fromRGB(58, 60, 66),
		Enum.Material.Asphalt, 0, { collide = true, name = "Street" })
	for _, tz in ipairs({ 86, 98 }) do
		-- wave 4: overlapping streaks, not spaced ovals (polka dots)
		for i = 0, 17 do
			box(parent, -114 + i * 13.5 + (i % 3) * 0.8, 0.1,
				tz + ((i * 7) % 3 - 1) * 0.55,
				15, 0.08, 1.8, Color3.fromRGB(150, 164, 180), SNOW_MAT,
				(i % 5 - 2) * 1.5,
				{ transp = 0.4, query = false, shadow = false, name = "SlushTrack" })
		end
	end
	box(parent, 0, 0.28, 76.4, 252, 0.55, 1.4, Color3.fromRGB(130, 132, 136),
		Enum.Material.Concrete, 0, { collide = true, name = "Curb" })
	-- house
	local houseCfg = cfg.house
	local _, doorX, porchZ = makeHouse(parent, cfg.houseX or -14, -34, houseCfg)
	local garageX = (cfg.houseX or -14) + (houseCfg.garage or 1) * ((houseCfg.w or 44) / 2 + 13)
	-- driveway: garage front to street
	local driveW = cfg.driveW or 24
	local driveTop = -34 + 2 + 15 -- garage front z
	local driveBot = 92
	local driveD = driveBot - driveTop
	local driveCz = (driveTop + driveBot) / 2
	pavement(parent, garageX, driveCz, driveW, driveD, 0.16, seed + 201)
	surf(surfaces, "Driveway", garageX, driveCz, driveW, driveD, 0.18,
		{ 0.62, 0.26, 0.04, 0.08 })
	-- turnaround / apron pad (BIG extras)
	if cfg.apron then
		pavement(parent, garageX + driveW / 2 + cfg.apron / 2, 30, cfg.apron, 30,
			0.16, seed + 211)
		surf(surfaces, "Extras", garageX + driveW / 2 + cfg.apron / 2, 30,
			cfg.apron, 30, 0.18, { 0.7, 0.2, 0, 0.1 })
	end
	-- walkway porch -> sidewalk, with a gentle jog (two rects)
	local walkW = cfg.walkW or 7
	local sideZ = 68
	pavement(parent, doorX, (porchZ + 4 + 34) / 2, walkW, 34 - (porchZ + 4),
		0.16, seed + 221)
	surf(surfaces, "Walkway", doorX, (porchZ + 4 + 34) / 2, walkW,
		34 - (porchZ + 4), 0.18, { 0.66, 0.2, 0, 0.14 })
	local jogX = doorX + (cfg.jog or 10)
	pavement(parent, (doorX + jogX) / 2, 34, math.abs(jogX - doorX) + walkW, walkW,
		0.16, seed + 231)
	surf(surfaces, "Walkway", (doorX + jogX) / 2, 34, math.abs(jogX - doorX) + walkW,
		walkW, 0.18, { 0.66, 0.2, 0, 0.14 })
	pavement(parent, jogX, (34 + sideZ) / 2, walkW, sideZ - 34, 0.16, seed + 241)
	surf(surfaces, "Walkway", jogX, (34 + sideZ) / 2, walkW, sideZ - 34, 0.18,
		{ 0.62, 0.22, 0.02, 0.14 })
	-- porch deck + steps (each tread its own surface)
	pavement(parent, doorX, porchZ, 13, 8.6, 1.88, seed + 251)
	surf(surfaces, "Porch & Steps", doorX, porchZ, 13, 8.6, 1.9, { 0.72, 0.18, 0, 0.1 })
	for i = 0, 2 do
		local sy = 1.35 - i * 0.48
		local sz = porchZ + 4.9 + i * 1.7
		box(parent, doorX, sy - 0.24, sz, 9, 0.48, 1.9,
			Color3.fromRGB(122, 120, 114), Enum.Material.Concrete, 0,
			{ collide = true, name = "Step" })
		blob(parent, doorX - 3.6, sy + 0.12, sz, 2.2, 0.4, 1.7, SNOW_C, SNOW_MAT,
			{ query = false, name = "StepSnowEdge" })
		surf(surfaces, "Porch & Steps", doorX, sz, 9, 1.9, sy + 0.02,
			{ 0.6, 0.15, 0, 0.25 })
	end
	-- sidewalk along street + plow ridge strip (ridge nodes)
	local sideW = cfg.sideW or 116
	pavement(parent, 0, sideZ, sideW, 7, 0.16, seed + 261)
	surf(surfaces, "Sidewalk", 0, sideZ, sideW, 7, 0.18, { 0.58, 0.24, 0.06, 0.12 })
	plowRidge(parent, -sideW / 2, sideW / 2, 73.6, seed + 271)
	surf(surfaces, "Sidewalk", 0, 73.6, sideW, 3.6, 0.5, { 0.18, 0.22, 0.55, 0.05 })
	-- back patio + side path (BIG)
	if cfg.patio then
		local px, pz = (cfg.houseX or -14) - 6, -34 - (houseCfg.d or 36) / 2 - 17
		pavement(parent, px, pz, cfg.patio, 30, 0.16, seed + 281)
		surf(surfaces, "Extras", px, pz, cfg.patio, 30, 0.18, { 0.64, 0.24, 0, 0.12 })
		-- patio furniture under snow blobs + fire pit ring
		for i = 0, 3 do
			local fx = px - cfg.patio / 2 + 8 + i * (cfg.patio - 16) / 3
			blob(parent, fx, 1.5, pz - 8, 5.4, 2.6, 5.4, SNOW_C, SNOW_MAT,
				{ query = false, name = "PatioFurnitureSnow" })
		end
		for i = 0, 9 do
			local a = i / 10 * math.pi * 2
			blob(parent, px + math.cos(a) * 4.4, 0.7, pz + 7 + math.sin(a) * 4.4,
				1.9, 1.3, 1.9, Color3.fromRGB(104, 96, 90), Enum.Material.Slate,
				{ name = "FirePitStone" })
		end
		blob(parent, px, 0.55, pz + 7, 6.4, 0.9, 6.4, SNOW_SHADOW_C, SNOW_MAT,
			{ query = false, name = "FirePitSnow" })
		local pathX = (cfg.houseX or -14) - (houseCfg.w or 44) / 2 - 7
		pavement(parent, pathX, -16, 6.5, 84, 0.16, seed + 291)
		surf(surfaces, "Extras", pathX, -16, 6.5, 84, 0.18, { 0.6, 0.26, 0, 0.14 })
	end
	-- dump zones on the lawns (throw targets)
	dumps[#dumps + 1] = { cx = garageX - driveW / 2 - 13, cz = 46, w = 20, d = 26 }
	dumps[#dumps + 1] = { cx = doorX - 20, cz = 8, w = 18, d = 22 }
	if cfg.patio then
		dumps[#dumps + 1] = { cx = (cfg.houseX or -14) + 34, cz = -62, w = 22, d = 20 }
	end
	for _, dz in ipairs(dumps) do dumpZoneMarker(parent, dz.cx, dz.cz, dz.w, dz.d) end
	-- lawn life: blue shadow-drift clusters (blank white lawn was the
	-- flattest site read), a snow angel, bird feeder, garden stakes
	do
		local lr = Random.new(seed + 401)
		for i = 1, 26 do
			local lx = (i % 2 == 0) and (-96 + lr:NextNumber() * 42)
				or (58 + lr:NextNumber() * 40)
			local lz = -78 + lr:NextNumber() * 128
			-- clustered mounds, mostly white: single flat shadow ovals
			-- read as puddles in the render critique
			for k = 0, 2 do
				blob(parent, lx + (lr:NextNumber() - 0.5) * 5, 0.55 + k * 0.22,
					lz + (lr:NextNumber() - 0.5) * 4,
					(5 + lr:NextNumber() * 6) * (1 - k * 0.22), 1.15,
					(3.5 + lr:NextNumber() * 4) * (1 - k * 0.2),
					lr:NextNumber() < 0.28 and SNOW_SHADOW_C or SNOW_C, SNOW_MAT,
					{ query = false, yaw = lr:NextNumber() * 180, name = "LawnDrift" })
			end
		end
		-- snow angel imprint (shadow blobs: body, head, wing sweeps)
		blob(parent, -76, 0.16, 52, 1.7, 0.22, 4.6, SNOW_SHADOW_C, SNOW_MAT,
			{ query = false, name = "SnowAngelBody" })
		blob(parent, -76, 0.16, 49.2, 1.5, 0.22, 1.5, SNOW_SHADOW_C, SNOW_MAT,
			{ query = false, name = "SnowAngelHead" })
		for _, sx in ipairs({ -1, 1 }) do
			blob(parent, -76 + sx * 2.6, 0.16, 50.8, 4.4, 0.22, 1.9,
				SNOW_SHADOW_C, SNOW_MAT, { query = false, yaw = sx * 32, name = "SnowAngelWing" })
			blob(parent, -76 + sx * 1.5, 0.16, 55.4, 2.6, 0.22, 1.4,
				SNOW_SHADOW_C, SNOW_MAT, { query = false, yaw = sx * -24, name = "SnowAngelLeg" })
		end
		-- bird feeder with seed spill + two winter birds
		box(parent, 78, 3.4, -30, 0.4, 6.8, 0.4, Color3.fromRGB(90, 66, 46),
			Enum.Material.Wood, 0, { collide = true, name = "FeederPost" })
		box(parent, 78, 7.3, -30, 2.6, 2.2, 2.6, Color3.fromRGB(150, 96, 58),
			Enum.Material.WoodPlanks, 0, { name = "FeederHouse" })
		blob(parent, 78, 8.7, -30, 3.2, 0.7, 3.2, SNOW_C, SNOW_MAT, { query = false })
		blob(parent, 78, 0.22, -30, 4.6, 0.3, 4.6, Color3.fromRGB(214, 196, 150),
			Enum.Material.Sand, { query = false, name = "SeedSpill" })
		for _, bp in ipairs({ { 76.4, -28.2 }, { 79.8, -31.6 } }) do
			blob(parent, bp[1], 0.62, bp[2], 0.85, 0.8, 1.15,
				Color3.fromRGB(196, 60, 52), Enum.Material.Fabric,
				{ query = false, name = "WinterBird" })
			blob(parent, bp[1], 1.12, bp[2] - 0.45, 0.55, 0.55, 0.55,
				Color3.fromRGB(40, 40, 46), Enum.Material.Fabric,
				{ query = false, name = "BirdHead" })
		end
		for i = 0, 5 do -- buried garden-bed edging + stakes, west lawn
			box(parent, -88 + i * 3.1, 0.5, -52, 2.9, 0.9, 0.5,
				Color3.fromRGB(120, 84, 54), Enum.Material.WoodPlanks, 0,
				{ name = "GardenEdge", query = false })
			box(parent, -88 + i * 3.1, 1.7, -50.6, 0.22, 2.6, 0.22,
				Color3.fromRGB(150, 116, 78), Enum.Material.Wood, (i % 3 - 1) * 7,
				{ name = "GardenStake", query = false })
		end
	end
	-- fences, trees, bushes, car, mailbox, lights, drifts
	local fenceC = Color3.fromRGB(232, 230, 224)
	makeFence(parent, -104, -84, 104, -84, fenceC, seed + 301)
	makeFence(parent, -104, -84, -104, 60, fenceC, seed + 311)
	makeFence(parent, 104, -84, 104, 60, fenceC, seed + 321)
	local r = Random.new(seed + 331)
	local treeSpots = { { -88, -60 }, { -70, 34 }, { 84, -58 }, { 92, 26 },
		{ -96, -6 }, { 66, -76 }, { -52, -76 }, { 96, 52 } }
	for i, t in ipairs(treeSpots) do
		if i % 3 == 0 then makeBareTree(parent, t[1], t[2], 1.15, seed + 340 + i)
		else makePine(parent, t[1], t[2], 0.95 + r:NextNumber() * 0.5, seed + 340 + i) end
	end
	for i = 0, 7 do
		makeBush(parent, (cfg.houseX or -14) - 26 + i * 7.5, -34 + (houseCfg.d or 36) / 2 + 3.4,
			0.9, seed + 360 + i)
	end
	if cfg.car then
		makeCar(parent, garageX + 4, 18, 4, cfg.car)
	end
	makeMailbox(parent, jogX + 7, 62, 180)
	makeStreetlight(parent, -58, 74, 1)
	makeStreetlight(parent, 58, 74, 1)
	driftLine(parent, -100, 62, -30, 63, 0, 1, seed + 371)
	driftLine(parent, 34, 62, 100, 63, 0, 1, seed + 373)
	driftLine(parent, garageX + driveW / 2 + 2, -6, garageX + driveW / 2 + 2, 60,
		0, 0.9, seed + 379)
	saltBin(parent, garageX - driveW / 2 - 6, -2, owner)
	-- wave 4 arrival framing (eye render: entry was sign + flat lawn):
	-- warm lanterns flank the walkway mouth, boot prints lead in,
	-- snow-capped planters dress the sign base. Decor only, no
	-- new clearable surface, walkway centre stays clear.
	for _, sx in ipairs({ -1, 1 }) do
		box(parent, jogX + sx * 6.5, 1.5, 57, 0.45, 3, 0.45,
			Color3.fromRGB(52, 46, 42), Enum.Material.Metal, 0,
			{ collide = true, name = "ArrivalLanternPost" })
		box(parent, jogX + sx * 6.5, 3.35, 57, 0.95, 1.15, 0.95,
			Color3.fromRGB(255, 205, 130), Enum.Material.Neon, 0,
			{ query = false, shadow = false, name = "ArrivalLantern", noJitter = true })
		blob(parent, jogX + sx * 6.5, 4.05, 57, 1.5, 0.5, 1.5,
			SNOW_C, SNOW_MAT, { query = false, name = "ArrivalLanternSnow" })
		box(parent, jogX - 9 + sx * 7.5, 0.85, 61.5, 3.2, 1.7, 2.2,
			Color3.fromRGB(112, 78, 54), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "ArrivalPlanter" })
		blob(parent, jogX - 9 + sx * 7.5, 1.95, 61.5, 3.4, 0.8, 2.4,
			SNOW_C, SNOW_MAT, { query = false, name = "ArrivalPlanterSnow" })
		makeBush(parent, jogX - 9 + sx * 7.5, 61.5, 1.1, seed + 390 + sx)
	end
	for i = 0, 7 do
		blob(parent, jogX + (i % 2 == 0 and -0.9 or 0.9), 0.1, 64 - i * 2.6,
			1.1, 0.12, 2.0, SNOW_SHADOW_C, SNOW_MAT,
			{ transp = 0.35, query = false, shadow = false, name = "ArrivalBootPrint" })
	end
	-- WAVE5: blue-shadow drift mounds + sparkle flanking the entry
	-- (arrival foreground was one flat white expanse). Decor only,
	-- walkway centre and clearable pavement untouched.
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 3 do
			blob(parent, jogX + sx * (11 + i * 2.2), 0.55, 58 - i * 7,
				6.5 - i * 0.7, 1.5, 4.6, i % 2 == 0 and SNOW_SHADOW_C or SNOW_C, SNOW_MAT,
				{ query = false, yaw = sx * (12 + i * 9), name = "Wave5ArrivalDrift" })
		end
	end
	-- Round 4: wet-concrete edge strips + cross joints framing the
	-- walkway mouth (arrival foreground read as flat white/grey slabs).
	for _, sx in ipairs({ -1, 1 }) do
		box(parent, jogX + sx * 4.9, 0.22, 47, 0.45, 0.1, 20,
			Color3.fromRGB(132, 142, 156), Enum.Material.Concrete, 0,
			{ query = false, shadow = false, name = "ArrivalJointEdge" })
	end
	for i = 0, 4 do
		box(parent, jogX, 0.22, 40 + i * 4.2, 9.4, 0.1, 0.28,
			Color3.fromRGB(144, 154, 168), Enum.Material.Concrete, 0,
			{ query = false, shadow = false, name = "ArrivalJointCross" })
	end
	speckle(parent, jogX, 46, 44, 34, 0.14, 30, -- r6 trim
		{ SNOW_SHADOW_C, ICE_C, Color3.fromRGB(255, 255, 255) },
		SNOW_MAT, (seed or 7) + 501, 0.5, 1.3)
	-- ROUND 6 detail wave 2: segmented snowbanks flank the walkway
	-- (flat lawn in arrival eye), ice sheen + salt scatter at mouth.
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 3 do
			blob(parent, jogX + sx * 7.6, 0.85, 52 - i * 6.5,
				4.8 - i * 0.4, 1.9, 5.6, i % 2 == 0 and SNOW_C or SNOW_SHADOW_C,
				SNOW_MAT, { query = false, yaw = sx * (8 + i * 7), name = "R6Snowbank" })
		end
		local sheen = box(parent, jogX + sx * 13, 0.16, 44, 0.1, 5.5, 5.5,
			ICE_C, ICE_MAT, 0, { shape = Enum.PartType.Cylinder,
			transp = 0.68, query = false, shadow = false, name = "R6IceSheen", refl = 0.5 })
		sheen.CFrame = sheen.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	end
	for i = 0, 9 do
		blob(parent, jogX - 3.6 + (i % 5) * 1.8, 0.3, 55.5 - math.floor(i / 5) * 2.2,
			0.38, 0.14, 0.38, Color3.fromRGB(226, 218, 200), Enum.Material.Sand,
			{ query = false, shadow = false, name = "R6SaltScatter" })
	end
	-- job sign at sidewalk
	sign(parent, jogX - 9, 4.6, 60, 11, 4.6, 0, cfg.signText, cfg.signSub,
		Color3.fromRGB(36, 66, 96), Color3.fromRGB(240, 246, 252))
	box(parent, jogX - 13, 1.6, 60, 0.5, 3.4, 0.5, Color3.fromRGB(70, 54, 40),
		Enum.Material.Wood, 0, { collide = true, name = "SignPost" })
	box(parent, jogX - 5, 1.6, 60, 0.5, 3.4, 0.5, Color3.fromRGB(70, 54, 40),
		Enum.Material.Wood, 0, { collide = true, name = "SignPost" })
	return surfaces, dumps, Vector3.new(jogX, 3, 56), Vector3.new(jogX - 9, 5, 60)
end

-- Small QUICK property: cottage + one main clearable focus.
local function buildQuick(parent, cfg, owner)
	local surfaces, dumps = {}, {}
	local seed = cfg.seed
	box(parent, 0, -0.55, 2, 168, 1.1, 168, SNOW_C, SNOW_MAT, 0,
		{ collide = true, name = "SnowGround", noJitter = true })
	speckle(parent, 0, 2, 160, 160, 0.04, 100,
		{ SNOW_SHADOW_C, Color3.fromRGB(255, 255, 255) }, SNOW_MAT, seed + 101, 1.2, 3)
	box(parent, 0, -0.1, 66, 168, 0.35, 26, Color3.fromRGB(58, 60, 66),
		Enum.Material.Asphalt, 0, { collide = true, name = "Street" })
	box(parent, 0, 0.28, 52.4, 168, 0.55, 1.4, Color3.fromRGB(130, 132, 136),
		Enum.Material.Concrete, 0, { collide = true, name = "Curb" })
	local _, doorX, porchZ = makeHouse(parent, cfg.houseX or -16, -30, cfg.house)
	local garageX = (cfg.houseX or -16) + (cfg.house.garage or 1) * ((cfg.house.w or 36) / 2 + 13)
	if cfg.focus == "driveway" or cfg.focus == "duplex" then
		local dw = cfg.driveW or 21
		-- duplex drives are shorter (54 vs 68): two full drives ran
		-- ~9.5 min at starter gear, over the QUICK band (round 3 trim)
		local dd = cfg.focus == "duplex" and 54 or 68
		local dcz = cfg.focus == "duplex" and 20 or 26
		pavement(parent, garageX, dcz, dw, dd, 0.16, seed + 201)
		surf(surfaces, "Driveway", garageX, dcz, dw, dd, 0.18, { 0.6, 0.27, 0.05, 0.08 })
		if cfg.focus == "duplex" then
			pavement(parent, garageX - dw - 4, dcz, dw, dd, 0.16, seed + 211)
			surf(surfaces, "Driveway", garageX - dw - 4, dcz, dw, dd, 0.18,
				{ 0.64, 0.22, 0.04, 0.1 })
			-- shared apron strip to the street (visual join, not scored)
			pavement(parent, garageX - dw / 2 - 2, 50, dw * 2 + 4, 7, 0.16, seed + 215)
		end
	end
	-- walkway + porch always (the satisfying crisp path)
	pavement(parent, doorX, (porchZ + 4 + 44) / 2, 6.5, 44 - (porchZ + 4), 0.16, seed + 221)
	surf(surfaces, "Walkway", doorX, (porchZ + 4 + 44) / 2, 6.5, 44 - (porchZ + 4),
		0.18, { 0.64, 0.2, 0, 0.16 })
	pavement(parent, doorX, porchZ, 13, 8.6, 1.88, seed + 251)
	surf(surfaces, "Porch & Steps", doorX, porchZ, 13, 8.6, 1.9, { 0.7, 0.18, 0, 0.12 })
	for i = 0, 2 do
		local sy, sz = 1.35 - i * 0.48, porchZ + 4.9 + i * 1.7
		box(parent, doorX, sy - 0.24, sz, 9, 0.48, 1.9,
			Color3.fromRGB(122, 120, 114), Enum.Material.Concrete, 0,
			{ collide = true, name = "Step" })
		surf(surfaces, "Porch & Steps", doorX, sz, 9, 1.9, sy + 0.02,
			{ 0.58, 0.15, 0, 0.27 })
	end
	if cfg.focus == "sidewalk" or cfg.focus == "steps" then
		local sideW = cfg.sideW or 92
		pavement(parent, 0, 44, sideW, 7, 0.16, seed + 261)
		surf(surfaces, "Sidewalk", 0, 44, sideW, 7, 0.18, { 0.56, 0.26, 0.06, 0.12 })
		plowRidge(parent, -sideW / 2, sideW / 2, 49.6, seed + 271)
		surf(surfaces, "Sidewalk", 0, 49.6, sideW, 3.6, 0.5, { 0.16, 0.2, 0.58, 0.06 })
	end
	if cfg.focus == "plaza" then
		-- trimmed 52x40 -> 46x36 (round 3: starter ~8.7 -> ~7.2 min)
		pavement(parent, 18, 18, 46, 36, 0.16, seed + 281, true)
		surf(surfaces, "Plaza", 18, 18, 46, 36, 0.18, { 0.66, 0.2, 0, 0.14 })
		-- frozen fountain centrepiece
		local ring = box(parent, 18, 0.9, 18, 1.8, 15, 15,
			Color3.fromRGB(140, 138, 132), Enum.Material.Concrete, 0,
			{ shape = Enum.PartType.Cylinder, collide = true, name = "FountainRing" })
		ring.CFrame = ring.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		local ice = box(parent, 18, 1.72, 18, 0.25, 13.4, 13.4, ICE_C, ICE_MAT, 0,
			{ shape = Enum.PartType.Cylinder, name = "FountainIce", refl = 0.55 })
		ice.CFrame = ice.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		blob(parent, 18, 2.1, 18, 9, 1.1, 9, SNOW_C, SNOW_MAT, { query = false })
		box(parent, 18, 4.4, 18, 1.6, 5.4, 1.6, Color3.fromRGB(140, 138, 132),
			Enum.Material.Concrete, 0, { collide = true, name = "FountainPost" })
		blob(parent, 18, 7.4, 18, 3.6, 1.2, 3.6, SNOW_C, SNOW_MAT, { query = false })
		icicles(parent, 15.8, 6.9, 18, 20.2, 18, seed + 283)
	end
	dumps[#dumps + 1] = { cx = -52, cz = 22, w = 20, d = 30 }
	dumps[#dumps + 1] = { cx = 56, cz = -6, w = 20, d = 28 }
	for _, dz in ipairs(dumps) do dumpZoneMarker(parent, dz.cx, dz.cz, dz.w, dz.d) end
	makeFence(parent, -76, -62, 76, -62, Color3.fromRGB(150, 120, 92), seed + 301)
	makePine(parent, -62, -38, 1.2, seed + 341)
	makePine(parent, 64, -44, 1.05, seed + 342)
	makeBareTree(parent, -66, 30, 1.1, seed + 343)
	makeBush(parent, doorX - 9, porchZ - 2, 0.9, seed + 361)
	makeBush(parent, doorX + 9, porchZ - 2, 0.9, seed + 362)
	if cfg.car then makeCar(parent, garageX + 3, 6, -3, cfg.car) end
	makeMailbox(parent, doorX + 8, 40, 180)
	makeStreetlight(parent, -40, 50, 1)
	makeStreetlight(parent, 44, 50, 1)
	driftLine(parent, -72, 38, -34, 39, 0, 0.95, seed + 371)
	saltBin(parent, garageX - 16, -8, owner)
	sign(parent, doorX - 11, 4.6, 38, 11, 4.6, 0, cfg.signText, cfg.signSub,
		Color3.fromRGB(36, 66, 96), Color3.fromRGB(240, 246, 252))
	box(parent, doorX - 15, 1.6, 38, 0.5, 3.4, 0.5, Color3.fromRGB(70, 54, 40),
		Enum.Material.Wood, 0, { collide = true, name = "SignPost" })
	box(parent, doorX - 7, 1.6, 38, 0.5, 3.4, 0.5, Color3.fromRGB(70, 54, 40),
		Enum.Material.Wood, 0, { collide = true, name = "SignPost" })
	return surfaces, dumps, Vector3.new(doorX, 3, 36), Vector3.new(doorX - 11, 5, 38)
end

-- BIG plaza: storefront row + parking lot + walks.
local function buildPlaza(parent, cfg, owner)
	local surfaces, dumps = {}, {}
	local seed = cfg.seed
	box(parent, 0, -0.55, 4, 264, 1.1, 244, SNOW_C, SNOW_MAT, 0,
		{ collide = true, name = "SnowGround", noJitter = true })
	speckle(parent, 0, 4, 252, 232, 0.04, 90,
		{ SNOW_SHADOW_C, Color3.fromRGB(255, 255, 255) }, SNOW_MAT, seed + 101, 1.2, 3.4)
	box(parent, 0, -0.1, 102, 264, 0.35, 28, Color3.fromRGB(58, 60, 66),
		Enum.Material.Asphalt, 0, { collide = true, name = "Street" })
	box(parent, 0, 0.28, 87.4, 264, 0.55, 1.4, Color3.fromRGB(130, 132, 136),
		Enum.Material.Concrete, 0, { collide = true, name = "Curb" })
	-- storefront row (3 shops, awnings, glowing windows, parapet snow)
	local shops = {
		{ x = -64, name = "WINTER GOODS", wall = Color3.fromRGB(150, 84, 66), awn = Color3.fromRGB(44, 96, 84) },
		{ x = 0, name = "HOT COCOA CAFE", wall = Color3.fromRGB(196, 170, 138), awn = Color3.fromRGB(150, 52, 48) },
		{ x = 64, name = "SKI & SKATE", wall = Color3.fromRGB(96, 116, 140), awn = Color3.fromRGB(52, 74, 120) },
	}
	for si, shop in ipairs(shops) do
		local m = model(parent, "Storefront")
		box(m, shop.x, 11, -58, 60, 22, 30, shop.wall, Enum.Material.Brick, 0,
			{ collide = true, name = "ShopBlock" })
		box(m, shop.x, 22.6, -58, 62, 1.4, 32, Color3.fromRGB(90, 86, 82),
			Enum.Material.Concrete, 0, { name = "Parapet" })
		blob(m, shop.x, 23.5, -58, 60, 1.4, 31, SNOW_C, SNOW_MAT,
			{ query = false, name = "ShopRoofSnowBase" })
		for i = 0, 5 do
			for j = 0, 2 do
				blob(m, shop.x - 26 + i * 10.4, 23.9, -68 + j * 10, 14, 1.9, 13.5,
					SNOW_C, SNOW_MAT, { query = false, name = "ShopRoofSnow" })
			end
		end
		icicles(m, shop.x - 29, 21.9, -42.2, shop.x + 29, -42.2, seed + 400 + si)
		sign(m, shop.x, 18.6, -42.4, 34, 4.4, 0, shop.name, nil,
			Color3.fromRGB(40, 44, 52), Color3.fromRGB(255, 224, 160))
		for i = 0, 3 do
			local wx = shop.x - 21 + i * 14
			box(m, wx, 7.5, -42.7, 10.5, 11, 0.5, Color3.fromRGB(255, 198, 118),
				Enum.Material.Neon, 0, { name = "ShopWindow", noJitter = true })
			box(m, wx, 7.5, -42.35, 0.35, 11, 0.3, Color3.fromRGB(52, 52, 56),
				Enum.Material.Metal, 0, { query = false, name = "Mullion" })
			box(m, wx, 12.6, -42.35, 10.5, 0.35, 0.3, Color3.fromRGB(52, 52, 56),
				Enum.Material.Metal, 0, { query = false, name = "Mullion" })
			blob(m, wx, 1.7, -41.6, 10, 0.7, 1.6, SNOW_C, SNOW_MAT, { query = false })
		end
		-- striped awning with snow on top
		for i = 0, 7 do
			local awn = P(m, Vector3.new(6.8, 0.35, 7),
				CFrame.new(shop.x - 24.5 + i * 7, 14.6, -39.4)
					* CFrame.Angles(math.rad(-24), 0, 0),
				i % 2 == 0 and shop.awn or Color3.fromRGB(238, 234, 224),
				Enum.Material.Fabric, { name = "Awning" })
		end
		for i = 0, 6 do
			blob(m, shop.x - 24 + i * 8, 16.1, -41.4, 9.5, 1.05, 4, SNOW_C,
				SNOW_MAT, { query = false, name = "AwningSnow" })
		end
		box(m, shop.x, 5.2, -42.6, 6, 10.4, 0.6, Color3.fromRGB(48, 56, 66),
			Enum.Material.Glass, 0, { collide = true, name = "ShopDoor", refl = 0.4 })
	end
	-- storefront walk + parking lot + entries
	pavement(parent, 0, -34, 196, 13, 0.16, seed + 201)
	surf(surfaces, "Storefront Walk", 0, -34, 196, 13, 0.18, { 0.62, 0.2, 0, 0.18 })
	pavement(parent, 0, 16, 150, 72, 0.16, seed + 211, true)
	surf(surfaces, "Parking Lot", 0, 16, 150, 72, 0.18, { 0.6, 0.27, 0.03, 0.1 })
	-- parking stall lines peeking through + parked snow cars
	for i = 0, 11 do
		box(parent, -66 + i * 12, 0.2, -8, 0.35, 0.05, 22,
			Color3.fromRGB(226, 220, 190), Enum.Material.Concrete, 0,
			{ query = false, shadow = false, name = "StallLine" })
	end
	makeCar(parent, -54, -6, 2, Color3.fromRGB(150, 60, 54))
	makeCar(parent, -18, -6, -2, Color3.fromRGB(70, 96, 140))
	makeCar(parent, 42, 44, 178, Color3.fromRGB(210, 212, 216))
	makeCar(parent, 66, 44, 182, Color3.fromRGB(52, 88, 70))
	pavement(parent, 0, 76, 150, 9, 0.16, seed + 221)
	surf(surfaces, "Sidewalk", 0, 76, 150, 9, 0.18, { 0.56, 0.26, 0.06, 0.12 })
	plowRidge(parent, -75, 75, 82.6, seed + 231)
	surf(surfaces, "Sidewalk", 0, 82.6, 150, 3.6, 0.5, { 0.16, 0.2, 0.58, 0.06 })
	for _, ex in ipairs({ -64, 0, 64 }) do
		pavement(parent, ex, -20, 9, 16, 0.16, seed + 241 + ex)
		surf(surfaces, "Extras", ex, -20, 9, 16, 0.18, { 0.66, 0.18, 0, 0.16 })
	end
	dumps[#dumps + 1] = { cx = -102, cz = 22, w = 26, d = 60 }
	dumps[#dumps + 1] = { cx = 102, cz = 22, w = 26, d = 60 }
	dumps[#dumps + 1] = { cx = 0, cz = -86, w = 60, d = 20 }
	for _, dz in ipairs(dumps) do dumpZoneMarker(parent, dz.cx, dz.cz, dz.w, dz.d) end
	for i, tx in ipairs({ -112, -96, 96, 112 }) do
		makePine(parent, tx, -52, 1.25, seed + 340 + i)
		makeStreetlight(parent, tx * 0.72, 70, 1)
	end
	makeStreetlight(parent, -40, -26, 1)
	makeStreetlight(parent, 40, -26, 1)
	saltBin(parent, -88, -30, owner)
	saltBin(parent, 88, -30, owner)
	sign(parent, -84, 4.6, 68, 12, 4.6, 0, cfg.signText, cfg.signSub,
		Color3.fromRGB(36, 66, 96), Color3.fromRGB(240, 246, 252))
	box(parent, -88.4, 1.6, 68, 0.5, 3.4, 0.5, Color3.fromRGB(70, 54, 40),
		Enum.Material.Wood, 0, { collide = true, name = "SignPost" })
	box(parent, -79.6, 1.6, 68, 0.5, 3.4, 0.5, Color3.fromRGB(70, 54, 40),
		Enum.Material.Wood, 0, { collide = true, name = "SignPost" })
	return surfaces, dumps, Vector3.new(0, 3, 68), Vector3.new(-84, 5, 68)
end

---------------------------------------------------------------- JOBS
local HOUSE_A = { w = 44, d = 36, garage = 1, stories = 2, seed = 11,
	wall = Color3.fromRGB(196, 178, 152), roof = Color3.fromRGB(84, 62, 58),
	door = Color3.fromRGB(122, 44, 40), shutter = Color3.fromRGB(70, 96, 84) }
local HOUSE_B = { w = 48, d = 38, garage = -1, stories = 2, seed = 23,
	wall = Color3.fromRGB(168, 186, 200), roof = Color3.fromRGB(58, 64, 78),
	door = Color3.fromRGB(40, 74, 110), shutter = Color3.fromRGB(240, 240, 238) }
local HOUSE_C = { w = 42, d = 34, garage = 1, stories = 1, seed = 37,
	wall = Color3.fromRGB(214, 196, 168), roof = Color3.fromRGB(96, 70, 52),
	door = Color3.fromRGB(54, 92, 66), shutter = Color3.fromRGB(122, 44, 40) }
local COTTAGE = { w = 36, d = 30, garage = 1, stories = 1, seed = 41,
	wall = Color3.fromRGB(206, 188, 164), roof = Color3.fromRGB(88, 66, 60),
	door = Color3.fromRGB(150, 52, 48), shutter = Color3.fromRGB(70, 96, 84) }
local COTTAGE_B = { w = 38, d = 30, garage = -1, stories = 2, seed = 53,
	wall = Color3.fromRGB(188, 202, 214), roof = Color3.fromRGB(64, 70, 84),
	door = Color3.fromRGB(44, 84, 120), shutter = Color3.fromRGB(238, 238, 236) }
local MANSION = { w = 62, d = 44, garage = 1, stories = 2, seed = 67,
	wall = Color3.fromRGB(222, 210, 190), roof = Color3.fromRGB(52, 56, 70),
	door = Color3.fromRGB(66, 40, 34), shutter = Color3.fromRGB(52, 66, 58) }
local BARNHOUSE = { w = 46, d = 38, garage = 1, stories = 2, seed = 71,
	wall = Color3.fromRGB(158, 66, 56), roof = Color3.fromRGB(70, 62, 58),
	door = Color3.fromRGB(240, 238, 230), shutter = Color3.fromRGB(240, 238, 230) }

local JOB_DEFS = {
	-- QUICK ~4-8 min
	{ id = "q_driveway", tier = "quick", name = "Maple Driveway", pay = 600, levelReq = 1,
		finishPct = 75, builder = "quick", seed = 1001,
		cfg = { seed = 1001, focus = "driveway", house = COTTAGE, driveW = 20,
			car = Color3.fromRGB(120, 140, 170),
			signText = "MAPLE DRIVEWAY", signSub = "Quick job - clear the drive" } },
	{ id = "q_walkway", tier = "quick", name = "Birch Walkway & Steps", pay = 460, levelReq = 1,
		finishPct = 75, builder = "quick", seed = 1002,
		cfg = { seed = 1002, focus = "steps", house = COTTAGE_B, sideW = 78,
			signText = "BIRCH WALKWAY", signSub = "Quick job - icy steps!" } },
	{ id = "q_corner", tier = "quick", name = "Corner Lot Sidewalk", pay = 640, levelReq = 2,
		finishPct = 75, builder = "quick", seed = 1003,
		cfg = { seed = 1003, focus = "sidewalk", house = COTTAGE, sideW = 104,
			signText = "CORNER LOT", signSub = "Quick job - plow ridge" } },
	{ id = "q_duplex", tier = "quick", name = "Duplex Double Drive", pay = 880, levelReq = 3,
		finishPct = 75, builder = "quick", seed = 1004,
		cfg = { seed = 1004, focus = "duplex", house = COTTAGE_B, driveW = 17,
			signText = "DUPLEX DRIVES", signSub = "Quick job - both sides" } },
	{ id = "q_plaza", tier = "quick", name = "Fountain Plaza Entry", pay = 820, levelReq = 3,
		finishPct = 75, builder = "quick", seed = 1005,
		cfg = { seed = 1005, focus = "plaza", house = COTTAGE,
			signText = "FOUNTAIN PLAZA", signSub = "Quick job - icy plaza" } },
	{ id = "q_church", tier = "quick", name = "Chapel Steps & Walk", pay = 860, levelReq = 4,
		finishPct = 78, builder = "quick", seed = 1006,
		cfg = { seed = 1006, focus = "steps", house = COTTAGE_B, sideW = 96,
			car = Color3.fromRGB(210, 212, 216),
			signText = "CHAPEL STEPS", signSub = "Quick job - mind the ice" } },
	-- BIG whole properties ~34-42 min (snowfall re-covers while you work)
	{ id = "b_maple", tier = "big", name = "Maple House Estate", pay = 3400, levelReq = 1,
		builder = "lot", seed = 2001,
		cfg = { seed = 2001, house = HOUSE_A, driveW = 24, sideW = 116, patio = 42,
			apron = 20, jog = 10, car = Color3.fromRGB(150, 60, 54),
			signText = "MAPLE HOUSE", signSub = "Big project - whole property" } },
	{ id = "b_birch", tier = "big", name = "Birchwood House", pay = 3800, levelReq = 3,
		builder = "lot", seed = 2002,
		cfg = { seed = 2002, house = HOUSE_B, houseX = 12, driveW = 25, sideW = 122,
			patio = 44, apron = 20, jog = -12, car = Color3.fromRGB(70, 96, 140),
			signText = "BIRCHWOOD HOUSE", signSub = "Big project - whole property" } },
	{ id = "b_cedar", tier = "big", name = "Cedar Ranch", pay = 3600, levelReq = 4,
		builder = "lot", seed = 2003,
		cfg = { seed = 2003, house = HOUSE_C, driveW = 26, sideW = 118, patio = 46,
			apron = 22, jog = 12, car = Color3.fromRGB(52, 88, 70),
			signText = "CEDAR RANCH", signSub = "Big project - whole property" } },
	{ id = "b_mansion", tier = "big", name = "Hillcrest Mansion", pay = 6200, levelReq = 6,
		builder = "lot", seed = 2004,
		cfg = { seed = 2004, house = MANSION, houseX = -22, driveW = 28, sideW = 132,
			patio = 52, apron = 26, jog = 14, car = Color3.fromRGB(40, 42, 48),
			signText = "HILLCREST MANSION", signSub = "Big project - whole estate" } },
	{ id = "b_farm", tier = "big", name = "Red Barn Farmhouse", pay = 5400, levelReq = 5,
		builder = "lot", seed = 2005,
		cfg = { seed = 2005, house = BARNHOUSE, driveW = 27, sideW = 126, patio = 48,
			apron = 24, jog = -10, car = Color3.fromRGB(170, 70, 50),
			signText = "RED BARN FARM", signSub = "Big project - whole property" } },
	{ id = "b_plaza", tier = "big", name = "Winter Plaza & Shops", pay = 6800, levelReq = 7,
		builder = "plaza", seed = 2006,
		cfg = { seed = 2006, signText = "WINTER PLAZA",
			signSub = "Big project - lot + shops" } },
}
local JOBS = {}
local JOB_BY_ID = {}
for _, def in ipairs(JOB_DEFS) do
	if CONFIG.EnabledTiers[def.tier] then
		JOBS[#JOBS + 1] = def
		JOB_BY_ID[def.id] = def
	end
end

-- Coverage nodes: invisible authoritative grid over each surface.
local NODE_PITCH = 1.7
local function buildNodes(def, surfaces)
	local r = Random.new(def.seed * 31 + 7)
	local nodes = {}
	for si, s in ipairs(surfaces) do
		local cols = math.max(1, math.floor(s.w / NODE_PITCH))
		local rows = math.max(1, math.floor(s.d / NODE_PITCH))
		for i = 0, cols - 1 do
			for j = 0, rows - 1 do
				local x = s.cx - s.w / 2 + (i + 0.5) * (s.w / cols)
				local z = s.cz - s.d / 2 + (j + 0.5) * (s.d / rows)
				-- regional type patches via smooth-ish noise
				local n = math.sin(x * 0.11 + def.seed) * math.cos(z * 0.13 - def.seed)
					+ math.sin((x + z) * 0.045) * 0.6
				local roll = math.clamp(0.5 + n * 0.28 + (r:NextNumber() - 0.5) * 0.22, 0, 0.999)
				local kind, acc = "snow", 0
				for _, k in ipairs({ "snow", "deep", "ridge", "ice" }) do
					acc += s[k] or 0
					if roll <= acc then kind = k break end
				end
				nodes[#nodes + 1] = {
					x = x, z = z, y = s.y, zone = s.zone, surf = si, kind = kind,
					hp = SNOW_TYPES[kind].hp, maxHp = SNOW_TYPES[kind].hp,
					cleared = false,
				}
			end
		end
	end
	return nodes
end
local function jobPct(job)
	if job.total == 0 then return 0 end
	return job.clearedCount / job.total * 100
end
local function zonePct(job, zone)
	local zt = job.zoneTotals[zone]
	if not zt or zt.total == 0 then return 0 end
	return zt.cleared / zt.total * 100
end
local function jobZones(job)
	local out = {}
	for zone, zt in pairs(job.zoneTotals) do
		out[#out + 1] = { name = zone, pct = math.floor(zonePct(job, zone) * 10) / 10 }
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

---------------------------------------------------------------- SITE SLOTS
-- Wave 4 BIG-site cap + FIFO queue. QUICK sites never queue.
local bigQueue = {} -- { {player=, jobId=}, ... } FIFO
local takeJobFn = nil -- assigned when takeJob is defined below
local function activeBigCount()
	local n = 0
	for _, j in ipairs(activeInstances) do
		if j.def and j.def.tier == "big" then n += 1 end
	end
	return n
end
local function bigQueuePos(player)
	for i, e in ipairs(bigQueue) do
		if e.player == player then return i end
	end
	return nil
end
local function dequeueBig(player)
	for i = #bigQueue, 1, -1 do
		if bigQueue[i].player == player then table.remove(bigQueue, i) end
	end
end
-- A BIG slot freed: promote queued players while under the cap.
-- Stale entries (left / already on a job / job gone) are dropped,
-- never promoted into a broken state.
local function promoteBigQueue()
	while #bigQueue > 0
		and activeBigCount() < CONFIG.MaxConcurrentBigSites do
		local e = table.remove(bigQueue, 1)
		local d = playerData[e.player]
		if d and not d.job and takeJobFn then
			if toast then
				toast(e.player, "A BIG site opened up - sending you to your job now!")
			end
			takeJobFn(e.player, e.jobId, true)
		end
	end
end
local slotUsed = {}
local function slotCenter(slot)
	local col = (slot - 1) % 8
	local row = math.floor((slot - 1) / 8)
	return Vector3.new(2400 + col * 900, 0, -2400 + row * 900)
end
local function allocSlot()
	for slot = 1, 32 do
		if not slotUsed[slot] then slotUsed[slot] = true return slot end
	end
	return nil
end

-- DEEP2 site dressing (2026-12-31 work-mode): job sites are where
-- 30+ min is spent, but yards read flat vs the hub. Edge/corner
-- visual-only dressing (~95 parts, query/collide off, DetailDecor
-- LOD-tagged): drift banks, snowman, sled, wood pile, bird feeder,
-- footprint trail, ice sheen, sparkle. Placed on the site rim so
-- clearable surfaces, dumps, entry and prompts are never covered.
local function dressSiteEdges(parent, builder, seed)
	local halfW, backZ, frontZ, yardZ = 126, -113, 125, 56
	if builder == "quick" then halfW, backZ, frontZ, yardZ = 84, -82, 86, 38
	elseif builder == "plaza" then halfW, backZ, frontZ, yardZ = 132, -118, 126, 72 end
	local r = Random.new(seed)
	-- drift banks along rim segments (corners + mid-edges)
	driftLine(parent, -halfW + 6, backZ + 8, -halfW + 44, backZ + 8, 0, 1.6, seed + 11)
	driftLine(parent, halfW - 44, backZ + 8, halfW - 6, backZ + 8, 0, 1.6, seed + 23)
	driftLine(parent, -halfW + 8, -30, -halfW + 8, 8, 0, 1.55, seed + 37)
	driftLine(parent, halfW - 8, -6, halfW - 8, 32, 0, 1.55, seed + 41)
	-- modeled snowman, front-left rim (carrot, scarf, hat, stick arms)
	local sx, sz = -halfW + 20, yardZ
	blob(parent, sx, 1.5, sz, 4.6, 3.0, 4.6, SNOW_C, SNOW_MAT, { query = false, name = "Deep2SnowmanBase" })
	blob(parent, sx, 4.1, sz, 3.4, 2.6, 3.4, SNOW_C, SNOW_MAT, { query = false, name = "Deep2SnowmanMid" })
	blob(parent, sx, 6.2, sz, 2.4, 2.2, 2.4, SNOW_C, SNOW_MAT, { query = false, name = "Deep2SnowmanHead" })
	box(parent, sx, 6.1, sz + 1.5, 0.42, 0.42, 1.7, Color3.fromRGB(245, 124, 32),
		Enum.Material.SmoothPlastic, 0, { query = false, name = "Deep2Carrot" })
	blob(parent, sx, 5.15, sz, 3.0, 0.8, 3.0, Color3.fromRGB(230, 57, 70),
		Enum.Material.Fabric, { query = false, name = "Deep2Scarf" })
	box(parent, sx + 1.1, 4.3, sz + 1.2, 0.8, 2.0, 0.24, Color3.fromRGB(230, 57, 70),
		Enum.Material.Fabric, 18, { query = false, name = "Deep2ScarfTail" })
	blob(parent, sx, 7.55, sz, 2.9, 0.35, 2.9, Color3.fromRGB(38, 34, 48),
		Enum.Material.Fabric, { query = false, name = "Deep2HatBrim" })
	box(parent, sx, 8.35, sz, 1.8, 1.4, 1.8, Color3.fromRGB(38, 34, 48),
		Enum.Material.Fabric, 0, { query = false, name = "Deep2HatTop" })
	for _, side in ipairs({ -1, 1 }) do
		box(parent, sx + side * 2.6, 4.7, sz, 3.2, 0.28, 0.28, Color3.fromRGB(96, 64, 40),
			Enum.Material.Wood, side * 24, { query = false, name = "Deep2StickArm" })
	end
	-- sled leaning on the right rim: runners, slats, rope
	local lx, lz = halfW - 18, yardZ - 4
	for _, side in ipairs({ -1, 1 }) do
		box(parent, lx + side * 1.15, 0.55, lz, 0.3, 0.5, 6.4, Color3.fromRGB(150, 160, 172),
			Enum.Material.Metal, 24, { query = false, name = "Deep2SledRunner" })
	end
	for i = 0, 4 do
		box(parent, lx, 1.05, lz - 2.4 + i * 1.25, 3.1, 0.28, 0.95,
			i % 2 == 0 and Color3.fromRGB(214, 64, 52) or Color3.fromRGB(176, 118, 72),
			Enum.Material.WoodPlanks, 24, { query = false, name = "Deep2SledSlat" })
	end
	blob(parent, lx, 1.45, lz, 2.7, 0.7, 4.6, SNOW_C, SNOW_MAT, { query = false, name = "Deep2SledSnow" })
	-- wood pile, back-right rim: stacked log cylinders + snow cap
	local wx, wz = -halfW + 24, backZ + 54 -- DEEP-I: was halfW-24/backZ+26 = inside DEEP-H igloo
	for row = 0, 2 do
		for i = 0, 3 - row do
			-- cylinder axis is X: length first, yaw 90 lays it front-back
			box(parent, wx + (i - (3 - row) / 2) * 1.55, 0.85 + row * 1.35, wz,
				5.6, 1.45, 1.45, Color3.fromRGB(128, 88, 54), Enum.Material.Wood,
				90, { query = false, name = "Deep2Log", shape = Enum.PartType.Cylinder })
		end
	end
	blob(parent, wx, 4.6, wz, 6.4, 0.9, 5.4, SNOW_C, SNOW_MAT, { query = false, name = "Deep2WoodSnow" })
	-- bird feeder, back-left rim: post, hopper, roof, seed spill
	local bx, bz = -halfW + 26, backZ + 30
	box(parent, bx, 3.2, bz, 0.45, 6.4, 0.45, Color3.fromRGB(84, 60, 42),
		Enum.Material.Wood, 0, { query = false, name = "Deep2FeederPost" })
	box(parent, bx, 7.0, bz, 2.6, 2.2, 2.6, Color3.fromRGB(250, 206, 110),
		Enum.Material.WoodPlanks, 0, { query = false, name = "Deep2FeederBox" })
	box(parent, bx, 8.5, bz, 3.6, 0.5, 3.6, Color3.fromRGB(214, 64, 52),
		Enum.Material.Slate, 0, { query = false, name = "Deep2FeederRoof" })
	blob(parent, bx, 8.95, bz, 3.0, 0.55, 3.0, SNOW_C, SNOW_MAT, { query = false, name = "Deep2FeederSnow" })
	speckle(parent, bx, bz, 7, 7, 0.12, 8, { Color3.fromRGB(214, 170, 90) },
		Enum.Material.Ground, seed + 53, 0.3, 0.6)
	-- footprint trail across the front rim + ice sheen + sparkle
	for i = 0, 11 do
		box(parent, -34 + i * 4.6 + (i % 2) * 1.1, 0.1, yardZ - 8 + math.sin(i * 0.8) * 2.2,
			0.8, 0.09, 1.35, SNOW_SHADOW_C, SNOW_MAT, 84 + (i % 2) * 14,
			{ query = false, shadow = false, name = "Deep2Footprint" })
	end
	for i = 1, 6 do
		blob(parent, (r:NextNumber() - 0.5) * halfW * 1.5, 0.12,
			backZ + 24 + r:NextNumber() * 40, 6 + r:NextNumber() * 5, 0.22, 3.6,
			ICE_C, ICE_MAT, { query = false, transp = 0.4, name = "Deep2IceSheen" })
	end
	speckle(parent, 0, (backZ + frontZ) / 2, halfW * 1.7, (frontZ - backZ) * 0.8,
		0.09, 26, { Color3.fromRGB(255, 255, 255), SNOW_SHADOW_C },
		SNOW_MAT, seed + 67, 0.5, 1.1)
	-- DEEP-G: warm lantern posts along the front rim (render loop 1:
	-- white yard read flat/empty from the street; warm points + blue
	-- shadow patches give the snow depth). Visual-only, off surfaces.
	for i = -2, 2 do
		local px = i * (halfW * 0.36)
		box(parent, px, 2.6, yardZ + 14, 0.42, 5.2, 0.42,
			Color3.fromRGB(52, 44, 40), Enum.Material.Metal, 0,
			{ query = false, name = "DeepGLanternPost" })
		box(parent, px, 5.6, yardZ + 14, 1.15, 1.35, 1.15,
			Color3.fromRGB(255, 196, 92), Enum.Material.Neon, 0,
			{ query = false, name = "DeepGLanternGlow", noJitter = true })
		box(parent, px, 6.45, yardZ + 14, 1.7, 0.35, 1.7,
			Color3.fromRGB(38, 34, 48), Enum.Material.Metal, 0,
			{ query = false, name = "DeepGLanternCap" })
		blob(parent, px, 6.8, yardZ + 14, 1.5, 0.4, 1.5, SNOW_C, SNOW_MAT,
			{ query = false, name = "DeepGLanternSnow" })
		blob(parent, px + 4.5, 0.1, yardZ + 5, 8, 0.18, 5,
			SNOW_SHADOW_C, SNOW_MAT,
			{ query = false, transp = 0.45, name = "DeepGShadowPatch" })
	end
	-- DEEP-H igloo at the back-right rim: block dome rings, tunnel,
	-- warm glow door, snow bricks, flag. Visual-only, off surfaces.
	do local ix, iz = halfW - 24, backZ + 26
		for ring = 0, 3 do
			local rr = 7.2 - ring * 1.55
			local yy = 1.3 + ring * 1.85
			local cnt = 10 - ring
			for i = 0, cnt - 1 do
				local a = i / cnt * math.pi * 2 + ring * 0.3
				box(parent, ix + math.cos(a) * rr, yy, iz + math.sin(a) * rr,
					3.6, 1.9, 1.5, ring % 2 == 0 and SNOW_C or SNOW_SHADOW_C, SNOW_MAT,
					-math.deg(a), { query = false, name = "DeepHIglooBlock" })
			end
		end
		blob(parent, ix, 8.6, iz, 5.6, 2.2, 5.6, SNOW_C, SNOW_MAT, { query = false, name = "DeepHIglooCap" })
		blob(parent, ix, 0.22, iz, 19, 0.4, 19, SNOW_SHADOW_C, SNOW_MAT,
			{ query = false, transp = 0.35, name = "DeepHIglooShadow" }) -- LOOP2 white-on-white read
		box(parent, ix, 3.9, iz + 13.2, 3.6, 0.7, 0.5, Color3.fromRGB(18, 170, 170),
			Enum.Material.SmoothPlastic, 0, { query = false, name = "DeepHIglooDoorFrame" })
		for i = 0, 2 do -- entry tunnel toward yard
			box(parent, ix, 1.7, iz + 7.6 + i * 2.4, 4.2, 3.4, 2.5, SNOW_C, SNOW_MAT, 0,
				{ query = false, name = "DeepHIglooTunnel" })
		end
		box(parent, ix, 1.8, iz + 13.2, 2.7, 3.2, 0.4, Color3.fromRGB(255, 196, 92),
			Enum.Material.Neon, 0, { query = false, name = "DeepHIglooGlow", noJitter = true })
		box(parent, ix, 10.6, iz, 0.3, 3.6, 0.3, Color3.fromRGB(96, 64, 40),
			Enum.Material.Wood, 0, { query = false, name = "DeepHIglooFlagPole" })
		box(parent, ix + 1.15, 11.9, iz, 2.3, 1.3, 0.18, Color3.fromRGB(230, 57, 70),
			Enum.Material.Fabric, 0, { query = false, name = "DeepHIglooFlag" })
		for i = 0, 4 do -- snow bricks stacked beside it
			box(parent, ix - 9.5 + (i % 3) * 2.6, 0.8 + math.floor(i / 3) * 1.55, iz + 4,
				2.4, 1.5, 1.6, SNOW_SHADOW_C, SNOW_MAT, i * 9, { query = false, name = "DeepHIglooBrick" })
		end
	end
	-- DEEP-I snowball target range, front-right rim: ring targets,
	-- snowball pyramid, hazard-striped backstop. Visual-only.
	do local tx, tz = halfW - 34, yardZ + 24
		local back = box(parent, tx, 3.4, tz + 3.2, 26, 6.8, 0.7,
			Color3.fromRGB(255, 196, 40), Enum.Material.Metal, 0,
			{ query = false, name = "DeepITargetBackstop" })
		if back then back:SetAttribute("TexKind", "hazard") end
		for i = 0, 6 do -- physical hazard bars (read even if decals off)
			box(parent, tx - 11 + i * 3.7, 3.4, tz + 2.75, 1.7, 6.9, 0.3,
				Color3.fromRGB(24, 34, 48), Enum.Material.Metal, 0,
				{ query = false, name = "DeepITargetStripe" })
		end
		local ringCols = { Color3.fromRGB(226, 72, 52), Color3.fromRGB(255, 246, 224),
			Color3.fromRGB(18, 170, 170) }
		for i = -1, 1 do
			local cx2 = tx + i * 8
			box(parent, cx2, 2.2, tz, 0.5, 4.4, 0.5, Color3.fromRGB(96, 64, 40),
				Enum.Material.Wood, 0, { query = false, name = "DeepITargetPost" })
			for ring = 0, 2 do
				local rr = 4.8 - ring * 1.45 -- DEEP-I loop2 bigger read
				box(parent, cx2, 6.4, tz - ring * 0.22, rr, rr, 0.35, ringCols[ring + 1],
					Enum.Material.SmoothPlastic, 0,
					{ query = false, name = "DeepITargetRing", shape = Enum.PartType.Ball })
			end
			blob(parent, cx2, 8.6, tz, 3.6, 0.7, 1.6, SNOW_C, SNOW_MAT,
				{ query = false, name = "DeepITargetSnowCap" })
		end
		for row = 0, 2 do for i = 0, 2 - row do
			blob(parent, tx - 15 + i * 1.9 + row * 0.95, 0.85 + row * 1.55, tz - 2,
				1.8, 1.7, 1.8, SNOW_C, SNOW_MAT, { query = false, name = "DeepISnowball" })
		end end
		box(parent, tx + 15, 3.0, tz - 2, 0.45, 6.0, 0.45, Color3.fromRGB(96, 64, 40),
			Enum.Material.Wood, 0, { query = false, name = "DeepITargetSignPost" })
		box(parent, tx + 15, 6.6, tz - 2, 5.2, 2.2, 0.35, Color3.fromRGB(18, 170, 170),
			Enum.Material.WoodPlanks, 0, { query = false, name = "DeepITargetSign" })
		blob(parent, tx + 15, 7.9, tz - 2, 5.4, 0.5, 1.2, SNOW_C, SNOW_MAT,
			{ query = false, name = "DeepITargetSignSnow" })
	end

end

local function buildSiteInstance(owner, def, slot)
	local center = slotCenter(slot)
	local folder = Instance.new("Folder")
	folder.Name = "Site_" .. def.id .. "_" .. tostring(owner.UserId)
	folder.Parent = worldRoot
	local prevWorld, prevOwner = world, currentSiteOwner
	world, currentSiteOwner = folder, owner
	setOff(center.X, center.Z)
	local surfaces, dumps, entry, signPos
	if def.builder == "lot" then
		surfaces, dumps, entry, signPos = buildLot(folder, def.cfg, owner)
	elseif def.builder == "plaza" then
		surfaces, dumps, entry, signPos = buildPlaza(folder, def.cfg, owner)
	else
		surfaces, dumps, entry, signPos = buildQuick(folder, def.cfg, owner)
	end
	pcall(dressSiteEdges, folder, def.builder, (def.cfg and def.cfg.seed) or 7)
	setOff(0, 0)
	world, currentSiteOwner = prevWorld, prevOwner
	local nodes = buildNodes(def, surfaces)
	local zoneTotals = {}
	for _, node in ipairs(nodes) do
		zoneTotals[node.zone] = zoneTotals[node.zone] or { total = 0, cleared = 0 }
		zoneTotals[node.zone].total += 1
	end
	-- spatial hash for scoop queries
	local grid = {}
	for idx, node in ipairs(nodes) do
		local key = math.floor(node.x / 4) .. ":" .. math.floor(node.z / 4)
		grid[key] = grid[key] or {}
		grid[key][#grid[key] + 1] = idx
	end
	local job = {
		def = def, owner = owner, slot = slot, folder = folder, center = center,
		surfaces = surfaces, dumps = dumps, nodes = nodes, grid = grid,
		total = #nodes, clearedCount = 0, zoneTotals = zoneTotals,
		entry = center + entry, signPos = center + signPos,
		-- wave 4 arrival eye: face INTO the property (was signPos:
		-- lot/quick signs sit street-side, so players arrived
		-- facing the street with the house behind them)
		lookPos = center + Vector3.new(entry.X * 0.15, 3, entry.Z * 0.15),
		piles = {}, pileFolder = nil, footprints = {}, footprintIdx = 0,
		startedAt = os.clock(), snowfallAcc = 0, neatThrows = 0, throws = 0,
	}
	local pf = Instance.new("Folder")
	pf.Name = "SnowPiles"
	pf.Parent = folder
	job.pileFolder = pf
	activeInstances[#activeInstances + 1] = job
	local siteParts = #folder:GetDescendants()
	job.partCount = siteParts
	if siteParts > CONFIG.SitePartCap then
		warn(string.format("[SnowShovel] site %s parts=%d over cap %d (streaming off)",
			def.id, siteParts, CONFIG.SitePartCap))
	end
	if spawnSiteHomeowner then spawnSiteHomeowner(job) end
	-- leave prompt at the job sign: hold E teleports back to the hub
	-- (world/OFF restored above, so anchor in world coords directly)
	local leaveAnchor = box(folder, job.signPos.X, 3, job.signPos.Z, 1, 1, 1,
		Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic, 0,
		{ transp = 1, query = false, shadow = false, name = "LeaveSitePromptAnchor" })
	addPrompt(leaveAnchor, "Return to hub", "Progress saves", function(player)
		if leaveJobFn and playerData[player] and playerData[player].job == job
			and R5.isMember(job, player) then leaveJobFn(player) end
	end, { teleport = true })
	return job
end
local function teardownInstance(job)
	slotUsed[job.slot] = nil
	for i, j in ipairs(activeInstances) do
		if j == job then table.remove(activeInstances, i) break end
	end
	for i = #saltBins, 1, -1 do
		if saltBins[i].owner == job.owner then table.remove(saltBins, i) end
	end
	for i = #npcs, 1, -1 do
		if npcs[i].siteJob == job then table.remove(npcs, i) end
	end
	if job.folder then job.folder:Destroy() end
	if job.def and job.def.tier == "big" then promoteBigQueue() end
end
local function nodesNear(job, lx, lz, radius)
	local out = {}
	local gx, gz = math.floor(lx / 4), math.floor(lz / 4)
	local span = math.ceil(radius / 4)
	for ix = gx - span, gx + span do
		for iz = gz - span, gz + span do
			local cell = job.grid[ix .. ":" .. iz]
			if cell then
				for _, idx in ipairs(cell) do
					local node = job.nodes[idx]
					local dx, dz = node.x - lx, node.z - lz
					if dx * dx + dz * dz <= radius * radius then
						out[#out + 1] = idx
					end
				end
			end
		end
	end
	return out
end

---------------------------------------------------------------- LIGHTING
local function setupLighting()
	Lighting.ClockTime = 14.9 -- ref-bar bright warm winter sun
	Lighting.Brightness = 2.65
	Lighting.Ambient = Color3.fromRGB(172, 164, 152)
	Lighting.OutdoorAmbient = Color3.fromRGB(196, 188, 172)
	Lighting.FogColor = Color3.fromRGB(255, 224, 192)
	Lighting.FogStart = 260
	Lighting.FogEnd = 820
	Lighting.GlobalShadows = true
	-- Technology lives in the .rbxlx (Future token); it is not
	-- scriptable, this pcall only helps paste-script installs.
	pcall(function() Lighting.Technology = Enum.Technology.Future end)
	local atmo = Instance.new("Atmosphere")
	atmo.Density = 0.18
	atmo.Offset = 0.25
	atmo.Color = Color3.fromRGB(255, 230, 200)
	atmo.Decay = Color3.fromRGB(220, 170, 140)
	atmo.Glare = 0.35
	atmo.Haze = 1.6
	atmo.Parent = Lighting
	local sky = Instance.new("Sky")
	sky.SkyboxBk = "" sky.SkyboxDn = "" sky.SkyboxFt = ""
	sky.SkyboxLf = "" sky.SkyboxRt = "" sky.SkyboxUp = ""
	sky.SunAngularSize = 14
	sky.MoonAngularSize = 8
	sky.CelestialBodiesShown = true
	sky.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Brightness = 0.02
	cc.Contrast = 0.12
	cc.Saturation = 0.42 -- ref-bar vibrant
	cc.TintColor = Color3.fromRGB(255, 242, 222)
	cc.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.55
	bloom.Size = 28
	bloom.Threshold = 0.82
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.09
	rays.Spread = 0.7
	rays.Parent = Lighting
end

---------------------------------------------------------------- HUB

-- SPAWN-FIX model density: snow pines/lamps/benches/fence/cabins/truck/
-- snowman (spawn eye was flat snow disc + empty horizon).
local function spawnDensity(hub)
	-- TEXTURE PASS: procedural surface detail readable at player distance
	for i = 0, 11 do -- grass variation patches
		box(hub, 0 - 55 + (i * 37) % 110, 0.16, 58 - 30 + (i * 23) % 60, 7 + (i % 3) * 3, 0.1, 5 + (i % 4) * 2,
			i % 2 == 0 and Color3.fromRGB(96, 148, 74) or Color3.fromRGB(74, 128, 62), Enum.Material.Grass, i * 15, { name = "GrassPatch", query = false })
	end
	for i = 0, 9 do -- concrete cracks/stains on plaza
		box(hub, 0 - 30 + (i * 17) % 60, 0.34, 58 + (i * 13) % 36, 3.5, 0.06, 0.28, Color3.fromRGB(92, 90, 86), Enum.Material.Concrete, i * 37, { name = "ConcreteCrack", query = false })
		box(hub, 0 - 26 + (i * 19) % 52, 0.33, 58 + 4 + (i * 11) % 30, 2.6, 0.06, 1.8, Color3.fromRGB(128, 124, 116), Enum.Material.Concrete, i * 21, { name = "ConcreteStain", query = false })
	end
	for r = 0, 5 do -- brick mortar courses + offset joints on facade band
		box(hub, 0, 2.2 + r * 1.35, 38, 64, 0.16, 0.18, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, 0, { name = "BrickMortar", query = false })
		for j = 0, 7 do box(hub, 0 - 28 + j * 8 + (r % 2) * 4, 2.85 + r * 1.35, 38, 0.18, 1.2, 0.18, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, 0, { name = "BrickJoint", query = false }) end
	end
	for i = 0, 7 do -- wood plank walkway boards with grain strips
		box(hub, 0 - 3.5 + (i % 2) * 7, 0.3, 58 + 6 + math.floor(i / 2) * 3.2, 6.4, 0.22, 2.9, i % 2 == 0 and Color3.fromRGB(150, 110, 72) or Color3.fromRGB(134, 96, 62), Enum.Material.WoodPlanks, 0, { name = "WalkPlank", query = false })
		box(hub, 0 - 3.5 + (i % 2) * 7, 0.43, 58 + 6 + math.floor(i / 2) * 3.2, 5.6, 0.05, 0.3, Color3.fromRGB(104, 74, 46), Enum.Material.Wood, 0, { name = "WoodGrain", query = false })
	end
	for r = 0, 3 do -- roof shingle rows on facade awning band
		box(hub, 0, 11.6 + r * 0.85, 38 + 1.2 - r * 0.55, 66, 0.22, 1.7, r % 2 == 0 and Color3.fromRGB(112, 72, 58) or Color3.fromRGB(96, 60, 48), Enum.Material.Slate, 0, { name = "RoofShingle", query = false })
	end
	for i = 0, 9 do -- metal panel seams (side wall / containers)
		box(hub, 0 - 45 + i * 10, 4.5, 38 - 6, 0.22, 9, 0.22, Color3.fromRGB(90, 96, 102), Enum.Material.Metal, 0, { name = "MetalSeam", query = false })
	end

	local g = model(hub, "SpawnDensity")
	local function pine2(x, z, s)
		local m = model(g, "SpawnPine")
		P(m, Vector3.new(6 * s, 1.1 * s, 1.1 * s), CFrame.new(x, 3 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(96, 68, 44), Enum.Material.Wood, { name = "Trunk", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		for i = 0, 4 do
			local w = (9 - i * 1.5) * s
			blob(m, x, (5.2 + i * 2.5) * s, z, w, 2.6 * s, w,
				({ Color3.fromRGB(52, 104, 70), Color3.fromRGB(62, 118, 78) })[i % 2 + 1], Enum.Material.Grass,
				{ name = "PineTier", shadow = true })
			blob(m, x, (6.3 + i * 2.5) * s, z, w * 0.82, 1.1 * s, w * 0.82, SNOW_C, SNOW_MAT, { name = "PineSnow", query = false })
		end
		blob(m, x, 0.5, z, 6 * s, 1, 6 * s, SNOW_C, SNOW_MAT, { name = "PineBaseSnow", query = false })
	end
	pine2(-24, 56, 1.05); pine2(-40, 40, 1.25); pine2(48, 66, 1.1); pine2(62, 46, 1.3); pine2(-58, 64, 0.95)
	local function lamp2(x, z)
		P(g, Vector3.new(10, 0.42, 0.42), CFrame.new(x, 5, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(52, 58, 64), Enum.Material.Metal, { name = "LampPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(g, x, 0.5, z, 1.6, 1, 1.6, Color3.fromRGB(140, 146, 154), Enum.Material.Concrete, 0, { name = "LampBase", collide = true })
		box(g, x, 10.4, z, 1.6, 1.2, 1.6, Color3.fromRGB(255, 228, 170), Enum.Material.Glass, 0, { name = "LampHead", query = false })
		blob(g, x, 11.25, z, 2.2, 0.8, 2.2, SNOW_C, SNOW_MAT, { name = "LampSnowCap", query = false })
	end
	lamp2(-12, 60); lamp2(36, 52); lamp2(-30, 46)
	local function bench2(x, z, yaw)
		for _, s in ipairs({ -2.4, 2.4 }) do box(g, x + s, 0.9, z, 0.35, 1.8, 1.9, Color3.fromRGB(52, 58, 64), Enum.Material.Metal, yaw, { name = "BenchEnd", collide = true }) end
		for i = 0, 2 do box(g, x, 1.85, z + (i - 1) * 0.55, 6, 0.22, 0.44, Color3.fromRGB(150, 108, 66), Enum.Material.WoodPlanks, yaw, { name = "BenchSeat" }) end
		blob(g, x, 2.2, z, 5.6, 0.55, 1.7, SNOW_C, SNOW_MAT, { name = "BenchSnow", query = false })
		for i = 0, 1 do box(g, x, 2.9 + i * 0.7, z - 0.95, 6, 0.5, 0.2, Color3.fromRGB(150, 108, 66), Enum.Material.WoodPlanks, yaw, { name = "BenchBack" }) end
	end
	bench2(-18, 48, 18); bench2(42, 58, -14)
	-- snowman west foreground (modeled: spheres/hat/carrot/arms/scarf)
	local sm = model(g, "Snowman")
	blob(sm, -16, 1.7, 58, 3.6, 3.2, 3.6, SNOW_C, SNOW_MAT, { name = "SnowmanBase", collide = true, shadow = true })
	blob(sm, -16, 4.3, 58, 2.6, 2.4, 2.6, SNOW_C, SNOW_MAT, { name = "SnowmanMid", shadow = true })
	blob(sm, -16, 6.3, 58, 1.8, 1.7, 1.8, SNOW_C, SNOW_MAT, { name = "SnowmanHead", shadow = true })
	box(sm, -16, 7.45, 58, 1.7, 0.3, 1.7, Color3.fromRGB(44, 46, 52), Enum.Material.Fabric, 0, { name = "HatBrim", query = false })
	box(sm, -16, 8.15, 58, 1.15, 1.2, 1.15, Color3.fromRGB(44, 46, 52), Enum.Material.Fabric, 0, { name = "HatTop", query = false })
	P(sm, Vector3.new(1.5, 0.34, 0.34), CFrame.new(-16, 6.25, 59.3), Color3.fromRGB(232, 120, 44), Enum.Material.SmoothPlastic,
		{ name = "Carrot", shape = Enum.PartType.Cylinder, query = false })
	box(sm, -16, 5.45, 58, 2.2, 0.55, 2.2, Color3.fromRGB(190, 60, 54), Enum.Material.Fabric, 0, { name = "Scarf", shape = Enum.PartType.Cylinder, query = false })
	for _, s in ipairs({ -1, 1 }) do
		P(sm, Vector3.new(3.4, 0.24, 0.24), CFrame.lookAt(Vector3.new(-16 + s * 1.1, 4.8, 58), Vector3.new(-16 + s * 3.6, 6, 58)) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(96, 68, 44), Enum.Material.Wood, { name = "StickArm", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 7 do box(g, 34 + (i % 4) * 2.7, 1.15 + math.floor(i / 4) * 2.3, 68, 2.5, 2.2, 2.5,
		Color3.fromRGB(196, 140, 70), Enum.Material.WoodPlanks, i * 8, { name = "SaltCrate", collide = i < 4, shadow = true }) end
	for i = 0, 9 do -- split-rail fence west
		local z = 28 + i * 4.4
		box(g, -34, 1.8, z, 0.55, 3.6, 0.55, Color3.fromRGB(120, 88, 56), Enum.Material.Wood, 0, { name = "FencePost", collide = i % 3 == 0 })
		blob(g, -34, 3.85, z, 0.95, 0.5, 0.95, SNOW_C, SNOW_MAT, { name = "FenceSnow", query = false })
	end
	box(g, -34, 2.9, 48, 0.3, 0.4, 44, Color3.fromRGB(140, 104, 66), Enum.Material.Wood, 0, { name = "FenceRail", query = false })
	box(g, -34, 1.5, 48, 0.3, 0.4, 44, Color3.fromRGB(140, 104, 66), Enum.Material.Wood, 0, { name = "FenceRail", query = false })
	-- parked plow truck west
	local tr = model(g, "ParkedPlow")
	box(tr, -44, 3.4, 70, 14, 4.4, 6.4, Color3.fromRGB(196, 84, 52), Enum.Material.Metal, 0, { name = "PlowBody", collide = true, shadow = true })
	box(tr, -35.5, 4.8, 70, 5.4, 4.6, 6, Color3.fromRGB(40, 54, 70), Enum.Material.Glass, 0, { name = "PlowCab", shadow = true, refl = 0.55 }) -- solid glossy glass, parked
	box(tr, -31.8, 1.9, 70, 1.2, 3.6, 11, Color3.fromRGB(240, 170, 44), Enum.Material.Metal, 0, { name = "PlowBlade", collide = true, shadow = true })
	for _, wx in ipairs({ -48, -37 }) do for _, wz in ipairs({ 66.6, 73.4 }) do
		P(tr, Vector3.new(1.1, 3, 3), CFrame.new(wx, 1.5, wz), Color3.fromRGB(36, 36, 40), Enum.Material.Rubber,
			{ name = "PlowWheel", shape = Enum.PartType.Cylinder, query = false })
	end end
	blob(tr, -44, 5.9, 70, 13, 0.8, 5.8, SNOW_C, SNOW_MAT, { name = "PlowSnow", query = false })
	for _, s in ipairs({ -1, 1 }) do -- horizon cabins
		local x = s * 104
		box(g, x, 7, 6, 32, 14, 26, Color3.fromRGB(150, 108, 72), Enum.Material.WoodPlanks, 0, { name = "HorizonCabin", collide = true, shadow = true })
		box(g, x, 16.4, -1, 35, 1.1, 17, Color3.fromRGB(96, 70, 54), Enum.Material.Slate, 0, { name = "CabinRoof", shadow = true })
		box(g, x, 16.4, 13, 35, 1.1, 17, Color3.fromRGB(96, 70, 54), Enum.Material.Slate, 0, { name = "CabinRoof", shadow = true })
		blob(g, x, 17.4, 6, 34, 1.2, 27, SNOW_C, SNOW_MAT, { name = "CabinRoofSnow", query = false })
		box(g, x + 10, 19, 6, 3, 6, 3, Color3.fromRGB(150, 92, 76), Enum.Material.Brick, 0, { name = "Chimney", shadow = true })
		for i = -1, 1 do box(g, x + i * 10, 8, 19.4, 4.6, 5.4, 0.4, Color3.fromRGB(255, 226, 170), Enum.Material.Glass, 0, { name = "CabinWindow", query = false }) end
		box(g, x, 4.4, 19.4, 4.8, 8.8, 0.5, Color3.fromRGB(96, 64, 44), Enum.Material.Wood, 0, { name = "CabinDoor", query = false })
	end
end

local function buildHub()
	local hub = model(world, "Hub")
	local _dok, _derr = pcall(spawnDensity, hub); if not _dok then warn('[spawn-fix] density failed, hub continues', _derr) end
	-- snowfield ground 520x420 + plowed streets cross
	box(hub, 0, -0.55, 0, 540, 1.1, 440, SNOW_C, SNOW_MAT, 0,
		{ collide = true, name = "HubGround", noJitter = true })
	speckle(hub, 0, 0, 520, 420, 0.04, 0, -- r6 trim: speckle paid for vehicle/spawn detail
		{ SNOW_SHADOW_C, Color3.fromRGB(255, 255, 255), Color3.fromRGB(224, 234, 246) },
		SNOW_MAT, 9001, 1.4, 3.8)
	-- streets (plowed, slush tracks, curbs, ridges)
	local function street(cx, cz, w, d, alongX)
		box(hub, cx, -0.08, cz, w, 0.35, d, Color3.fromRGB(56, 58, 64),
			Enum.Material.Asphalt, 0, { collide = true, name = "HubStreet" })
		local r = Random.new(9100 + math.floor(cx + cz))
		for i = 0, 44, 3 do -- wave 4 streaks; r7 trim funds detail waves
			local t = -0.48 + i / 44 * 0.96
			for _, off in ipairs({ -0.22, 0.22 }) do
				if alongX then
					box(hub, cx + t * w, 0.11, cz + off * d + ((i * 7) % 3 - 1) * 0.4,
						17, 0.08, 1.8, Color3.fromRGB(148, 162, 178), SNOW_MAT,
						(i % 5 - 2) * 1.5,
						{ transp = 0.4, query = false, shadow = false, name = "SlushTrack" })
				else
					box(hub, cx + off * w + ((i * 7) % 3 - 1) * 0.4, 0.11, cz + t * d,
						1.8, 0.08, 17, Color3.fromRGB(148, 162, 178), SNOW_MAT,
						(i % 5 - 2) * 1.5,
						{ transp = 0.4, query = false, shadow = false, name = "SlushTrack" })
				end
			end
		end
	end
	street(0, 86, 540, 30, true)
	street(-118, 0, 30, 440, false)
	street(148, -20, 28, 300, false)
	plowRidge(hub, -250, 250, 69.5, 9201)
	-- cleared sidewalks (dark wet concrete ribbons through snow)
	pavement(hub, 0, 62, 300, 8, 0.15, 9301)
	pavement(hub, -96, -10, 8, 220, 0.15, 9311)
	pavement(hub, 20, 30, 9, 70, 0.15, 9321)
	-- spawn plaza: circular-ish paved disc + job board + benches + lamps
	local plaza = box(hub, 20, 0.02, 46, 0.3, 64, 64, PAVE,
		Enum.Material.Concrete, 0,
		{ shape = Enum.PartType.Cylinder, collide = true, name = "SpawnPlaza" })
	plaza.CFrame = plaza.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	for _, ringR in ipairs({ 26, 19, 12 }) do
		local ring = box(hub, 20, 0.2, 46, 0.1, ringR * 2, ringR * 2,
			Color3.fromRGB(96, 100, 108), Enum.Material.Concrete, 0,
			{ shape = Enum.PartType.Cylinder, query = false,
				shadow = false, name = "PlazaRing" })
		ring.CFrame = ring.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		local inner = box(hub, 20, 0.22, 46, 0.1, ringR * 2 - 1.6,
			ringR * 2 - 1.6, PAVE, Enum.Material.Concrete, 0,
			{ shape = Enum.PartType.Cylinder, query = false,
				shadow = false, name = "PlazaRingInner" })
		inner.CFrame = inner.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	end
	local medallion = box(hub, 20, 0.24, 46, 0.12, 9, 9,
		Color3.fromRGB(214, 120, 40), Enum.Material.Concrete, 0,
		{ shape = Enum.PartType.Cylinder, query = false, shadow = false,
			name = "PlazaMedallion" })
	medallion.CFrame = medallion.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	blob(hub, 20, 0.42, 46, 7.5, 0.5, 7.5, SNOW_C, SNOW_MAT,
		{ query = false, name = "PlazaCentreSnow" })
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		blob(hub, 20 + math.cos(a) * 30, 0.5, 46 + math.sin(a) * 30,
			6.5, 1.3, 6.5, SNOW_C, SNOW_MAT, { query = false, name = "PlazaEdgeDrift" })
	end
	-- Bobby Jan 1: NO physical job board (clutter next to the
	-- TAKE A JOB tab). Flat ice inlay on the plaza instead:
	-- ankle-height procedural detail, walk-over, space reclaimed.
	for i = 0, 3 do
		local a = i * math.pi / 4
		box(hub, HUB_BOARD_POS.x, 0.34, HUB_BOARD_POS.z, 15, 0.08, 1.1,
			i % 2 == 0 and Color3.fromRGB(150, 205, 235) or Color3.fromRGB(240, 246, 252),
			Enum.Material.Ice, a, { query = false, shadow = false, name = "PlazaIceInlay" })
	end
	-- benches with snow seats
	for _, bx in ipairs({ -16, 56 }) do
		for i = 0, 2 do
			box(hub, bx, 1.7 + i * 0.02, 40 + i * 1.15, 9, 0.35, 1,
				Color3.fromRGB(110, 82, 58), Enum.Material.WoodPlanks, 0,
				{ collide = true, name = "BenchSlat" })
		end
		blob(hub, bx, 2.15, 41.2, 9.2, 0.55, 3.4, SNOW_C, SNOW_MAT, { query = false })
		for _, sx in ipairs({ -3.8, 3.8 }) do
			box(hub, bx + sx, 0.85, 41.2, 0.5, 1.7, 3.2,
				Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0,
				{ collide = true, name = "BenchLeg" })
		end
	end
	-- SHOP: winter outfitter, big glowing windows, awning, sign, roof snow
	local shop = model(hub, "WinterShop")
	local sx, sz = 0, -96
	-- Round 3: ENTERABLE interior (was a solid 96x26x44 block with
	-- fake window shelves). Shell = floor/back/side walls + front
	-- piers between real glass + open double doorway; warm interior
	-- (counter, gear shelves, coat racks, fireplace nook, cocoa bar)
	-- reads through the glass and rewards walking in. Shopkeeper
	-- stands inside behind the counter now.
	local wallC = Color3.fromRGB(146, 92, 70)
	box(shop, sx, 0.3, sz, 96, 0.6, 44, Color3.fromRGB(150, 116, 88),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "ShopFloor" })
	for tx = -4, 4 do -- plank seams
		box(shop, sx + tx * 10.6, 0.63, sz, 0.22, 0.05, 43,
			Color3.fromRGB(116, 88, 62), Enum.Material.Wood, 0,
			{ query = false, shadow = false, name = "FloorSeam" })
	end
	box(shop, sx, 13, sz - 21.4, 96, 26, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "ShopBackWall" })
	for _, sgn in ipairs({ -1, 1 }) do
		box(shop, sx + sgn * 47.4, 13, sz, 1.2, 26, 44, wallC,
			Enum.Material.Brick, 0, { collide = true, name = "ShopSideWall" })
	end
	-- front wall: header over glass/door + piers between windows
	box(shop, sx, 20.5, sz + 21.4, 96, 11, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "ShopHeader" })
	box(shop, sx, 1, sz + 21.4, 96, 2, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "ShopSillWall" })
	for _, px in ipairs({ -45.5, -30, -15, -6.2, 6.2, 15, 30, 45.5 }) do
		box(shop, sx + px, 8.5, sz + 21.4, 3, 13, 1.2, wallC,
			Enum.Material.Brick, 0, { collide = true, name = "ShopPier" })
	end
	-- ceiling + beams + pendant lamps (warm pools inside)
	box(shop, sx, 25.4, sz, 96, 1, 44, Color3.fromRGB(104, 84, 66),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "ShopCeiling" })
	for bx = -36, 36, 18 do
		box(shop, sx + bx, 24.4, sz, 1.4, 1.2, 43,
			Color3.fromRGB(78, 58, 40), Enum.Material.Wood, 0,
			{ name = "CeilingBeam" })
	end
	for _, lx in ipairs({ -28, 0, 28 }) do
		box(shop, sx + lx, 22.6, sz + 4, 0.22, 3.4, 0.22,
			Color3.fromRGB(40, 42, 48), Enum.Material.Metal, 0,
			{ query = false, name = "PendantCord" })
		local shade = box(shop, sx + lx, 20.7, sz + 4, 3.4, 1.7, 3.4,
			Color3.fromRGB(44, 96, 84), Enum.Material.Metal, 0,
			{ mesh = "cone", name = "PendantShade" })
		local bulb = blob(shop, sx + lx, 19.9, sz + 4, 1.15, 1.15, 1.15,
			Color3.fromRGB(255, 216, 150), Enum.Material.Neon,
			{ query = false, shadow = false, name = "PendantBulb", noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 208, 145)
		pl.Brightness = 1.35
		pl.Range = 44
		pl.Parent = bulb
	end
	-- rug runner door -> counter, counter + register + cocoa bar
	box(shop, sx, 0.68, sz + 10, 10, 0.1, 24, Color3.fromRGB(150, 52, 48),
		Enum.Material.Fabric, 0, { query = false, name = "ShopRug" })
	box(shop, sx, 0.72, sz + 10, 8.4, 0.06, 22.4, Color3.fromRGB(196, 120, 70),
		Enum.Material.Fabric, 0, { query = false, shadow = false, name = "ShopRugInner" })
	-- crewB facade depth: exterior shovel rack by the door (starter
	-- Steel-Edge display) - modelled handles/grips/blades, snow caps
	box(shop, sx + 12, 2.6, sz + 23.6, 9, 0.35, 0.35, Color3.fromRGB(96, 70, 48), Enum.Material.Wood, 0, { name = "ShovelRackBar" })
	for _, rx in ipairs({ sx + 8, sx + 16 }) do
		box(shop, rx, 1.3, sz + 23.6, 0.4, 2.6, 0.4, Color3.fromRGB(80, 58, 40), Enum.Material.Wood, 0, { collide = true, name = "ShovelRackPost" })
	end
	for i, bladeC in ipairs({ Color3.fromRGB(232, 96, 40), Color3.fromRGB(40, 140, 220), Color3.fromRGB(240, 190, 50) }) do
		local gx = sx + 9.6 + (i - 1) * 2.6
		box(shop, gx, 2.5, sz + 24.1, 0.22, 3.6, 0.22, Color3.fromRGB(150, 104, 58), Enum.Material.Wood, 0, { name = "RackShovelHandle" })
		box(shop, gx, 4.45, sz + 24.1, 0.85, 0.22, 0.22, Color3.fromRGB(40, 44, 52), Enum.Material.SmoothPlastic, 0, { name = "RackShovelGrip" })
		box(shop, gx, 0.65, sz + 24.1, 1.5, 1.15, 0.18, bladeC, Enum.Material.Metal, 0, { name = "RackShovelBlade" })
		blob(shop, gx, 1.35, sz + 24.1, 1.3, 0.35, 0.5, SNOW_C, SNOW_MAT, { query = false, name = "RackShovelSnow" })
	end
	box(shop, sx + 14, 2.3, sz - 12, 34, 3.6, 3.4,
		Color3.fromRGB(110, 80, 54), Enum.Material.WoodPlanks, 0,
		{ collide = true, name = "ShopCounter" })
	box(shop, sx + 14, 4.3, sz - 12, 35, 0.4, 4.1,
		Color3.fromRGB(80, 58, 40), Enum.Material.Wood, 0, { name = "CounterTop" })
	box(shop, sx + 26, 5.6, sz - 12.4, 2.6, 2.2, 2.2,
		Color3.fromRGB(38, 40, 46), Enum.Material.Metal, 0, { name = "Register" })
	box(shop, sx + 26, 6.9, sz - 11.4, 2.2, 1.3, 0.18,
		Color3.fromRGB(140, 230, 180), Enum.Material.Neon, 0,
		{ query = false, name = "RegisterScreen", noJitter = true })
	for i = 0, 3 do -- cocoa mugs on the counter
		local mug = box(shop, sx + 2 + i * 3.4, 5.05, sz - 11.2, 0.95, 1.05, 0.95,
			COATS[i % #COATS + 1], Enum.Material.SmoothPlastic, 0,
			{ shape = Enum.PartType.Cylinder, query = false, name = "CocoaMug" })
		mug.CFrame = mug.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		blob(shop, sx + 2 + i * 3.4, 5.65, sz - 11.2, 0.8, 0.3, 0.8,
			Color3.fromRGB(246, 240, 228), Enum.Material.SmoothPlastic,
			{ query = false, shadow = false, name = "CocoaFoam" })
	end
	-- back-wall gear shelves: shovels by blade colour, salt sacks, boots
	for i = 0, 5 do
		local gx = sx - 38 + i * 9.5
		box(shop, gx, 7.5, sz - 19.6, 8.4, 15, 1.7,
			Color3.fromRGB(96, 70, 48), Enum.Material.Wood, 0,
			{ collide = true, name = "GearShelf" })
		for lvl = 0, 2 do
			local sy = 3.4 + lvl * 4.4
			box(shop, gx, sy, sz - 18.4, 8.4, 0.35, 1.9,
				Color3.fromRGB(128, 96, 64), Enum.Material.WoodPlanks, 0,
				{ name = "ShelfBoard" })
			for k = 0, 2 do
				local ix = gx - 2.6 + k * 2.6
				if lvl == 0 then -- boot pairs
					for _, sgn in ipairs({ -0.55, 0.55 }) do
						box(shop, ix + sgn, sy + 1.15, sz - 18.3, 0.95, 2, 1.15,
							COATS[(i + k) % #COATS + 1], Enum.Material.Leather, 0,
							{ query = false, name = "ShelfBoot" })
						box(shop, ix + sgn, sy + 0.35, sz - 17.8, 0.95, 0.55, 2,
							Color3.fromRGB(52, 44, 38), Enum.Material.Leather, 0,
							{ query = false, name = "ShelfBootFoot" })
					end
				elseif lvl == 1 then -- salt sacks (soft blobs, no blocks)
					blob(shop, ix, sy + 1.05, sz - 18.4, 2.15, 1.95, 1.55,
						Color3.fromRGB(232, 222, 200), Enum.Material.Fabric,
						{ query = false, name = "SaltSack" })
					box(shop, ix, sy + 1.5, sz - 17.55, 1.25, 0.75, 0.12,
						Color3.fromRGB(214, 120, 40), Enum.Material.Fabric, 0,
						{ query = false, shadow = false, name = "SackLabel" })
				else -- glove / hat bundles
					blob(shop, ix, sy + 0.95, sz - 18.4, 1.8, 1.5, 1.4,
						COATS[(i * 2 + k) % #COATS + 1], Enum.Material.Fabric,
						{ query = false, name = "HatBundle" })
					blob(shop, ix, sy + 1.95, sz - 18.4, 0.65, 0.65, 0.65,
						Color3.fromRGB(248, 248, 250), Enum.Material.Fabric,
						{ query = false, shadow = false, name = "BundlePom" })
				end
			end
		end
	end
	-- shovel rack along the west wall: handles + coloured blades
	for i = 0, 6 do
		local rz = sz - 14 + i * 4.6
		local handle = box(shop, sx - 44.6, 5.6, rz, 0.38, 8.6, 0.38,
			Color3.fromRGB(140, 100, 60), Enum.Material.Wood, 0,
			{ query = false, name = "RackHandle" })
		handle.CFrame = handle.CFrame * CFrame.Angles(0, 0, math.rad(9))
		box(shop, sx - 43.9, 1.5, rz, 0.45, 2.5, 3.1,
			({ Color3.fromRGB(200, 70, 50), Color3.fromRGB(60, 110, 190),
				Color3.fromRGB(240, 170, 40), Color3.fromRGB(70, 160, 90),
				Color3.fromRGB(150, 90, 190) })[i % 5 + 1],
			Enum.Material.Metal, 0, { query = false, name = "RackBlade" })
	end
	-- coat racks east wall: rail + hanging coats (real interior now)
	for _, rz in ipairs({ sz - 6, sz + 8 }) do
		box(shop, sx + 44.8, 9.6, rz, 0.35, 0.35, 13,
			Color3.fromRGB(90, 94, 100), Enum.Material.Metal, 0,
			{ query = false, name = "CoatRail" })
		for i = 0, 4 do
			box(shop, sx + 44.6, 6.4, rz - 5 + i * 2.55, 0.85, 6.1, 2.1,
				COATS[(i + (rz > sz and 2 or 0)) % #COATS + 1],
				Enum.Material.Fabric, 0, { query = false, name = "HangingCoat" })
			blob(shop, sx + 44.6, 3.55, rz - 5 + i * 2.55, 0.95, 0.8, 2.2,
				COATS[(i + (rz > sz and 2 or 0)) % #COATS + 1],
				Enum.Material.Fabric, { query = false, name = "CoatHemBlob" })
		end
	end
	-- fireplace nook (west): stone surround, fire glow, log pile, chairs
	box(shop, sx - 45.8, 6.5, sz + 13, 2.6, 13, 13,
		Color3.fromRGB(122, 116, 110), Enum.Material.Slate, 0,
		{ collide = true, name = "Fireplace" })
	box(shop, sx - 44.2, 3.4, sz + 13, 1.2, 5.6, 7.4,
		Color3.fromRGB(34, 30, 28), Enum.Material.Slate, 0,
		{ query = false, name = "Firebox" })
	for i = 0, 2 do
		blob(shop, sx - 43.9, 1.7 + i * 0.85, sz + 11.4 + i * 1.6,
			1.5, 1.25 + i * 0.3, 1.5,
			i == 1 and Color3.fromRGB(255, 196, 80) or Color3.fromRGB(240, 110, 40),
			Enum.Material.Neon, { query = false, shadow = false,
				name = "FireFlame", noJitter = true })
	end
	local fireLight = Instance.new("PointLight")
	fireLight.Color = Color3.fromRGB(255, 160, 80)
	fireLight.Brightness = 1.5
	fireLight.Range = 30
	fireLight.Parent = box(shop, sx - 42.6, 3.2, sz + 13, 0.8, 0.8, 0.8,
		Color3.fromRGB(255, 180, 90), Enum.Material.Neon, 0,
		{ query = false, shadow = false, name = "FireGlow", noJitter = true })
	box(shop, sx - 44.6, 7.1, sz + 13, 2.2, 0.55, 14.4,
		Color3.fromRGB(96, 70, 48), Enum.Material.Wood, 0, { name = "Mantel" })
	for i = 0, 3 do -- stockings on the mantel
		box(shop, sx - 43.4, 5.7, sz + 8.6 + i * 2.9, 0.3, 2.3, 1.15,
			COATS[i % #COATS + 1], Enum.Material.Fabric, 0,
			{ query = false, name = "Stocking" })
	end
	for _, cz in ipairs({ sz + 7.5, sz + 18.5 }) do -- armchairs facing fire
		box(shop, sx - 38.5, 2, cz, 4.4, 2.2, 4.6,
			Color3.fromRGB(120, 62, 52), Enum.Material.Fabric, 0,
			{ collide = true, name = "ArmchairSeat" })
		box(shop, sx - 36.6, 4.3, cz, 1.1, 5.4, 4.6,
			Color3.fromRGB(110, 56, 48), Enum.Material.Fabric, 0,
			{ collide = true, name = "ArmchairBack" })
		for _, sgn in ipairs({ -1, 1 }) do
			box(shop, sx - 38.5, 3.4, cz + sgn * 2.15, 4.4, 1.7, 0.95,
				Color3.fromRGB(110, 56, 48), Enum.Material.Fabric, 0,
				{ name = "ArmchairArm" })
		end
	end
	-- centre display tables (bare floor in cutaway critique): folded
	-- coat stacks, boot table, blower display model, garland swags
	for _, tx in ipairs({ sx - 24, sx + 24 }) do
		box(shop, tx, 2.1, sz + 6, 17, 3.4, 7.5,
			Color3.fromRGB(104, 78, 54), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "DisplayTable" })
		box(shop, tx, 4, sz + 6, 17.8, 0.4, 8.3,
			Color3.fromRGB(80, 58, 40), Enum.Material.Wood, 0, { name = "TableTop" })
		for i = 0, 3 do
			for lvl = 0, 2 do
				blob(shop, tx - 6 + i * 4, 4.75 + lvl * 0.85, sz + 6,
					3.4, 0.95, 4.6, COATS[(i + lvl + (tx > sx and 2 or 0)) % #COATS + 1],
					Enum.Material.Fabric, { query = false, name = "FoldedCoats" })
			end
		end
	end
	-- snowblower display model centre (the late-game goal, visible)
	box(shop, sx, 2.5, sz - 2, 6.4, 3.6, 5.2, Color3.fromRGB(196, 60, 48),
		Enum.Material.Metal, 0, { collide = true, name = "DisplayBlower" })
	box(shop, sx, 1.4, sz + 1.6, 7.2, 2.2, 2, Color3.fromRGB(60, 62, 68),
		Enum.Material.Metal, 0, { name = "DisplayBlowerIntake" })
	local dchute = box(shop, sx + 1.8, 5.6, sz - 2, 1.7, 4.6, 1.7,
		Color3.fromRGB(40, 42, 48), Enum.Material.SmoothPlastic, 0,
		{ shape = Enum.PartType.Cylinder, name = "DisplayBlowerChute" })
	dchute.CFrame = dchute.CFrame * CFrame.Angles(0, 0, math.rad(-24))
	for _, wx in ipairs({ -2.6, 2.6 }) do
		local wheel = box(shop, sx + wx, 1.15, sz - 3.6, 0.9, 2.3, 2.3,
			Color3.fromRGB(28, 28, 30), Enum.Material.Rubber, 0,
			{ shape = Enum.PartType.Cylinder, name = "DisplayBlowerWheel" })
		wheel.CFrame = wheel.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	end
	sign(shop, sx, 9.6, sz - 2, 15, 3.2, 0, "SNOWBLOWER", "mode 3 - the big upgrade",
		Color3.fromRGB(120, 44, 40), Color3.fromRGB(255, 240, 220))
	-- wainscot paneling on back/side walls (flat brick critique)
	for wx = -42, 42, 7 do
		box(shop, sx + wx, 4.4, sz - 20.7, 6.2, 8.8, 0.22,
			Color3.fromRGB(96, 68, 48), Enum.Material.WoodPlanks, 0,
			{ query = false, name = "Wainscot" })
	end
	-- garland swags beam to beam with warm bulbs
	for _, gz in ipairs({ sz - 8, sz + 12 }) do
		for i = 0, 22 do
			local t = i / 22
			local gx = sx - 42 + t * 84
			local gy = 23.2 - math.sin(t * math.pi * 3) * 1.7
			blob(shop, gx, gy, gz, 1.5, 1.1, 1.5,
				Color3.fromRGB(46, 96, 62), Enum.Material.Grass,
				{ query = false, shadow = false, name = "Garland" })
			if i % 2 == 0 then
				blob(shop, gx, gy - 0.85, gz, 0.5, 0.62, 0.5,
					Color3.fromRGB(255, 206, 130), Enum.Material.Neon,
					{ query = false, shadow = false, name = "GarlandBulb", noJitter = true })
			end
		end
	end
	-- wall signs inside (real prices, matches shop panel)
	sign(shop, sx - 20, 18.6, sz - 20.6, 30, 4.2, 0,
		"GEAR WALL", "shovels - boots - gloves - salt - blowers",
		Color3.fromRGB(38, 58, 84), Color3.fromRGB(255, 226, 165))
	sign(shop, sx + 30, 15.5, sz - 20.6, 24, 3.6, 0,
		"HOT COCOA", "free for the crew",
		Color3.fromRGB(96, 52, 36), Color3.fromRGB(255, 240, 220))
	box(shop, sx, 26.8, sz, 99, 1.6, 47, Color3.fromRGB(88, 84, 80),
		Enum.Material.Concrete, 0, { name = "ShopParapet" })
	-- roof snow: irregular overlapping drifts, no single oval slab
	blob(shop, sx, 27.9, sz, 97, 1.5, 45, SNOW_C, SNOW_MAT,
		{ query = false, name = "ShopRoofBlanket" })
	local roofR = Random.new(9511)
	for i = 0, 9 do
		for j = 0, 4 do
			blob(shop, sx - 44 + i * 9.8 + roofR:NextNumber(-2.4, 2.4),
				28 + roofR:NextNumber(0, 0.7),
				sz - 18 + j * 9 + roofR:NextNumber(-2, 2),
				roofR:NextNumber(11, 17), roofR:NextNumber(1.4, 2.4),
				roofR:NextNumber(9, 13), SNOW_C, SNOW_MAT,
				{ query = false, name = "ShopRoofSnow" })
		end
	end
	box(shop, sx + 34, 30.5, sz - 12, 5, 6, 5,
		Color3.fromRGB(120, 80, 66), Enum.Material.Brick, 0,
		{ name = "ShopChimney", collide = true })
	blob(shop, sx + 34, 33.8, sz - 12, 5.6, 0.8, 5.6, SNOW_C, SNOW_MAT,
		{ query = false, name = "ChimneySnow" })
	icicles(shop, sx - 47, 25.9, sz + 23.2, sx + 47, sz + 23.2, 9501)
	sign(shop, sx, 21.5, sz + 22.6, 52, 6.4, 0, "WINTER OUTFITTER",
		"Shovels - salt - blowers - boots",
		Color3.fromRGB(38, 58, 84), Color3.fromRGB(255, 226, 165))
	for i = 0, 5 do
		local wx = sx - 37.5 + i * 15
		box(shop, wx, 8.5, sz + 21.4, 11.5, 13, 0.35,
			Color3.fromRGB(190, 220, 240), Enum.Material.Glass, 0,
			{ name = "ShopWindow", transp = 0.32, collide = true, refl = 0.35 })
		box(shop, wx, 8.5, sz + 22.65, 0.4, 13, 0.3, Color3.fromRGB(50, 50, 54),
			Enum.Material.Metal, 0, { query = false, name = "Mullion" })
		-- warm interior glow card just inside the glass (depth cue)
		box(shop, wx, 8.5, sz + 20.2, 10.8, 12.2, 0.15,
			Color3.fromRGB(255, 206, 140), Enum.Material.Neon, 0,
			{ name = "WindowGlow", transp = 0.45, query = false,
				shadow = false, noJitter = true })
		blob(shop, wx, 1.6, sz + 23.4, 11, 0.8, 1.8, SNOW_C, SNOW_MAT,
			{ query = false })
	end
	for i = 0, 11 do
		P(shop, Vector3.new(7.6, 0.35, 8),
			CFrame.new(sx - 42 + i * 7.65, 16.4, sz + 25.6)
				* CFrame.Angles(math.rad(-24), 0, 0),
			i % 2 == 0 and Color3.fromRGB(44, 96, 84) or Color3.fromRGB(238, 234, 224),
			Enum.Material.Fabric, { name = "ShopAwning" })
	end
	for i = 0, 9 do
		blob(shop, sx - 41 + i * 9.1, 18, sz + 23.6, 10.5, 1.15, 4.4, SNOW_C,
			SNOW_MAT, { query = false, name = "ShopAwningSnow" })
	end
	-- open double doors (walk straight in; prompt still outside)
	for _, sgn in ipairs({ -1, 1 }) do
		local door = box(shop, sx + sgn * 5.6, 6, sz + 19.6, 4.4, 12, 0.4,
			Color3.fromRGB(120, 170, 200), Enum.Material.Glass, sgn * -38,
			{ collide = true, name = "ShopDoorOpen", transp = 0.3, refl = 0.4 })
		box(shop, sx + sgn * 4.1, 6, sz + 21.2, 0.32, 3.6, 0.32,
			Color3.fromRGB(180, 150, 80), Enum.Material.Metal, 0,
			{ query = false, name = "DoorHandle" })
	end
	box(shop, sx, 0.72, sz + 22.6, 11, 0.14, 2.6,
		Color3.fromRGB(70, 64, 58), Enum.Material.Fabric, 0,
		{ query = false, name = "DoorMat" })
	driftLine(shop, sx - 48, sz + 25, sx + 48, sz + 25.4, 0, 1, 9511)
	-- display row: shovels, salt spreader, blower props on the walk
	for i = 0, 4 do
		local dx = sx - 34 + i * 7
		box(shop, dx, 3.6, sz + 30, 0.4, 7.2, 0.4, Color3.fromRGB(140, 100, 60),
			Enum.Material.Wood, 0, { name = "DisplayHandle" })
		box(shop, dx, 0.9, sz + 30.5, 3, 1.9, 0.45,
			({ Color3.fromRGB(200, 70, 50), Color3.fromRGB(60, 110, 190),
				Color3.fromRGB(240, 170, 40), Color3.fromRGB(70, 160, 90),
				Color3.fromRGB(150, 90, 190) })[i + 1],
			Enum.Material.SmoothPlastic, 0, { name = "DisplayBlade" })
		blob(shop, dx, 1.95, sz + 30.5, 3.1, 0.5, 0.8, SNOW_C, SNOW_MAT,
			{ query = false })
	end
	saltBin(shop, sx + 40, sz + 31, nil)
	-- plow truck yard (parked prop): cab, bed, blade, salt load, beacon
	local truck = model(hub, "PlowTruck")
	local tx, tz, tyaw = 84, -58, -18
	local tbase = CFrame.new(tx, 0, tz) * CFrame.Angles(0, math.rad(tyaw), 0)
	local function TP(lx, ly, lz, sx2, sy2, sz2, color, material, opts)
		opts = opts or {}
		return P(truck, Vector3.new(sx2, sy2, sz2),
			tbase * CFrame.new(lx, ly, lz), color, material, opts)
	end
	TP(0, 3.4, 2, 9.5, 4.6, 15, Color3.fromRGB(214, 130, 36),
		Enum.Material.Metal, { collide = true, name = "TruckBed", refl = 0.2 })
	blob(truck, tx, 6.1, tz + 1, 8.6, 1.8, 13, Color3.fromRGB(238, 232, 218),
		Enum.Material.Sand, { query = false, yaw = tyaw, name = "SaltLoad" })
	TP(0, 4.6, -10.5, 9, 6.4, 7.5, Color3.fromRGB(226, 142, 40),
		Enum.Material.Metal, { collide = true, name = "TruckCab", refl = 0.25 })
	TP(0, 6.4, -13.2, 8.2, 3.2, 0.5, Color3.fromRGB(40, 54, 70),
		Enum.Material.Glass, { name = "TruckWindshield", refl = 0.45 })
	-- solid glossy side glass + door handles (parked plow; cab sides
	-- were plain orange slab with no windows)
	for _, sx in ipairs({ -1, 1 }) do
		TP(sx * 4.56, 6.4, -10.8, 0.18, 2.6, 5.2, Color3.fromRGB(40, 54, 70),
			Enum.Material.Glass, { name = "TruckSideGlass", query = false, refl = 0.5 })
		TP(sx * 4.58, 6.4, -10.8, 0.14, 2.7, 0.3, Color3.fromRGB(30, 32, 36),
			Enum.Material.Metal, { name = "TruckGlassPillar", query = false })
		TP(sx * 4.58, 4.7, -8.6, 0.16, 0.3, 1.2, Color3.fromRGB(30, 32, 36),
			Enum.Material.Metal, { name = "TruckDoorHandle", query = false })
	end
	TP(0, 8.2, -10.5, 8.6, 0.8, 7.6, SNOW_C, SNOW_MAT, { query = false, name = "TruckRoofSnow" })
	local beacon = TP(0, 9.1, -10.5, 1.3, 0.9, 1.3, Color3.fromRGB(255, 160, 40),
		Enum.Material.Neon, { name = "TruckBeacon", noJitter = true })
	local bl = Instance.new("PointLight")
	bl.Color = Color3.fromRGB(255, 160, 40)
	bl.Brightness = 1.2
	bl.Range = 26
	bl.Parent = beacon
	-- angled plow blade with snow curl
	local blade = TP(0, 2.2, -16.5, 15, 4.4, 0.7, Color3.fromRGB(90, 96, 104),
		Enum.Material.Metal, { collide = true, name = "PlowBlade" })
	blade.CFrame = blade.CFrame * CFrame.Angles(math.rad(-18), math.rad(14), 0)
	blob(truck, tx + 3, 1.1, tz - 19, 13, 2.2, 3.6, SNOW_C, SNOW_MAT,
		{ query = false, yaw = tyaw + 14, name = "BladeSnowCurl" })
	for _, wx in ipairs({ -4.4, 4.4 }) do
		for _, wz in ipairs({ -10, 6.5 }) do
			local p = (tbase * CFrame.new(wx, 1.9, wz)).Position
			local wheel = box(truck, p.X, p.Y, p.Z, 1.4, 3.8, 3.8,
				Color3.fromRGB(24, 24, 26), Enum.Material.Rubber, tyaw,
				{ shape = Enum.PartType.Cylinder, name = "TruckWheel" })
		end
	end
	-- round 5 detail iter 1: plow read as a plain orange block.
	-- Blade cutting edge + wear strip, hydraulic arms, salt spinner,
	-- mirrors/exhaust/mudflaps, side chevrons. (Cab interior
	-- removed by CrewA -- see exterior reinvestment below.)
	TP(0, 0.55, -16.9, 15.2, 0.7, 0.9, Color3.fromRGB(52, 56, 62),
		Enum.Material.Metal, { collide = true, name = "BladeEdge" })
	for _, sx in ipairs({ -3.4, 3.4 }) do
		TP(sx, 2.6, -14.6, 0.55, 0.55, 4.6, Color3.fromRGB(70, 76, 84),
			Enum.Material.Metal, { name = "HydraulicArm", query = false })
		TP(sx * 1.42, 6.6, -13.4, 0.35, 1.7, 1.1, Color3.fromRGB(30, 32, 36),
			Enum.Material.SmoothPlastic, { name = "TruckMirror", query = false })
		TP(sx * 1.32, 1.3, 8.6, 1.6, 2.4, 0.25, Color3.fromRGB(24, 24, 26),
			Enum.Material.Rubber, { name = "Mudflap", query = false })
		TP(sx * 1.02, 4.1, 9.6, 2.2, 0.8, 0.3, Color3.fromRGB(240, 170, 40),
			Enum.Material.Metal, { name = "RearChevron", query = false })
	end
	TP(0, 1.6, 10.2, 2.4, 1.2, 1.2, Color3.fromRGB(90, 96, 104),
		Enum.Material.Metal, { name = "SaltSpinner", shape = Enum.PartType.Cylinder, query = false })
	TP(4.9, 6.4, -6.2, 0.5, 5.4, 0.5, Color3.fromRGB(60, 64, 70),
		Enum.Material.Metal, { name = "ExhaustStack", shape = Enum.PartType.Cylinder, query = false })
	-- CrewA: fabric cab seats/steering disc/dash/gauges/radio/
	-- mats/belts/headliner behind solid glass removed (invisible,
	-- parked decor; cab is a solid block). Parts reinvested in
	-- exterior functional detail: blade-top work lamps, grille +
	-- indicators, wipers, door seams/hinges, fuel tank + straps,
	-- rear bed ladder, blade ribs. Livery stripe/bed ribs kept.
	-- No sign/board added; all query=false on the vehicle skin.
	for _, sx in ipairs({ -3.2, 3.2 }) do -- blade-top lamp posts + lamps
		TP(sx, 4.75, -16.7, 0.28, 1.1, 0.28, Color3.fromRGB(52, 56, 62),
			Enum.Material.Metal, { name = "ExtLampPost", query = false })
		TP(sx, 5.55, -16.85, 1.5, 0.95, 0.45, Color3.fromRGB(246, 238, 205),
			Enum.Material.Glass, { name = "ExtBladeLamp", query = false })
		TP(sx, 4.15, -14.35, 1.7, 0.6, 0.3, Color3.fromRGB(232, 150, 40),
			Enum.Material.Glass, { name = "ExtIndicator", query = false })
		TP(sx * 0.62, 6.1, -13.58, 0.2, 2.5, 0.14, Color3.fromRGB(24, 26, 30),
			Enum.Material.Rubber, { name = "ExtWiper", query = false })
	end
	TP(0, 3.1, -14.35, 4.4, 1.7, 0.3, Color3.fromRGB(40, 44, 50),
		Enum.Material.Metal, { name = "ExtGrille", query = false })
	for i = 0, 2 do
		TP(0, 2.65 + i * 0.45, -14.55, 4.0, 0.18, 0.14, Color3.fromRGB(150, 158, 166),
			Enum.Material.Metal, { name = "ExtGrilleSlat", query = false })
	end
	for _, sx in ipairs({ -1, 1 }) do
		TP(sx * 4.58, 4.6, -7.0, 0.14, 5.6, 0.22, Color3.fromRGB(150, 84, 24),
			Enum.Material.Metal, { name = "ExtDoorSeam", query = false })
		for _, hy in ipairs({ 3.4, 6.9 }) do
			TP(sx * 4.6, hy, -13.55, 0.16, 0.55, 0.34, Color3.fromRGB(52, 56, 62),
				Enum.Material.Metal, { name = "ExtDoorHinge", query = false })
		end
		-- livery: side stripe + bed ribs (breaks the orange slab)
		TP(sx * 4.62, 4.55, -1.5, 0.16, 0.85, 17, Color3.fromRGB(36, 66, 96),
			Enum.Material.Metal, { name = "LiveryStripe", query = false })
		for rz = -3, 3, 2 do
			TP(sx * 4.69, 3.4, 2 + rz * 1.9, 0.18, 4.2, 0.5,
				Color3.fromRGB(186, 110, 30), Enum.Material.Metal,
				{ name = "BedRib", query = false })
		end
	end
	TP(-4.35, 1.55, 0.5, 1.25, 1.7, 5.2, Color3.fromRGB(120, 128, 138),
		Enum.Material.Metal, { name = "ExtFuelTank", query = false })
	for _, fz in ipairs({ -1.2, 2.2 }) do
		TP(-4.42, 1.55, fz, 1.4, 1.85, 0.35, Color3.fromRGB(52, 56, 62),
			Enum.Material.Metal, { name = "ExtTankStrap", query = false })
	end
	for _, lx in ipairs({ -3.9, -2.7 }) do -- rear bed ladder rails
		TP(lx, 3.1, 9.85, 0.22, 5.6, 0.22, Color3.fromRGB(90, 96, 104),
			Enum.Material.Metal, { name = "ExtLadderRail", query = false })
	end
	for i = 0, 3 do
		TP(-3.3, 1.4 + i * 1.25, 9.85, 1.35, 0.2, 0.2, Color3.fromRGB(90, 96, 104),
			Enum.Material.Metal, { name = "ExtLadderRung", query = false })
	end
	for i = -2, 2 do -- blade stiffening ribs on the front face
		TP(i * 2.9, 2.3, -17.05, 0.42, 3.9, 0.3, Color3.fromRGB(70, 76, 84),
			Enum.Material.Metal, { name = "ExtBladeRib", query = false })
	end
	for _, strapZ in ipairs({ -3.5, 1.5, 6.5 }) do
		TP(0, 6.95, strapZ, 8.8, 0.22, 0.55, Color3.fromRGB(52, 56, 64),
			Enum.Material.Fabric, { name = "SaltTarpStrap", query = false })
	end
	-- Jan 1 (Bobby): vehicles are parked decoration only, no driving.
	-- R5.register skipped: no drive/passenger prompts or seats; every
	-- part is anchored via P, so the plow stays parked dressing.
	-- round 5 detail iter 2: yard was flat white around the plow.
	-- Tire tracks (dark slush strips), drift edge, salt piles, and a
	-- late-game goal sign (Aurora/Eternal Winter ranks).
	for i = 0, 5 do
		for _, sx in ipairs({ -4.4, 4.4 }) do
			box(truck, tx + sx, 0.16, tz - 26 + i * 9, 1.7, 0.1, 7.5,
				Color3.fromRGB(150, 168, 192), ICE_MAT, tyaw,
				{ query = false, shadow = false, name = "SlushTrack" })
		end
	end
	driftLine(truck, tx - 22, tz + 16, tx + 22, tz + 18, 0, 0.9, 9771)
	blob(truck, tx + 20, 1.6, tz - 6, 9, 3.4, 9,
		Color3.fromRGB(238, 232, 218), Enum.Material.Sand,
		{ query = false, name = "SaltPile" })
	sign(truck, tx + 24, 5, tz + 10, 15, 5, -24, "AURORA CREW",
		"40 jobs Blizzard - 100 Eternal Winter",
		Color3.fromRGB(24, 44, 78), Color3.fromRGB(190, 230, 255))
	sign(truck, tx - 14, 5, tz - 14, 13, 4.4, 24, "PLOW YARD", "parked plow - decoration only",
		Color3.fromRGB(60, 52, 40), Color3.fromRGB(245, 240, 228))
	-- frozen park: pond ice, gazebo, pines, snowman
	local park = model(hub, "FrozenPark")
	local pond = box(park, -178, 0.12, -108, 0.3, 72, 96, ICE_C, ICE_MAT, 0,
		{ shape = Enum.PartType.Cylinder, collide = true, name = "FrozenPond",
			refl = 0.55 })
	pond.CFrame = pond.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	-- ice cracks: thin pale lines
	local cr = Random.new(9601)
	for i = 1, 16 do
		box(park, -178 + (cr:NextNumber() - 0.5) * 76, 0.3,
			-108 + (cr:NextNumber() - 0.5) * 54,
			6 + cr:NextNumber() * 16, 0.05, 0.22,
			Color3.fromRGB(232, 244, 252), ICE_MAT, cr:NextNumber() * 180,
			{ query = false, shadow = false, name = "IceCrack" })
	end
	for i = 0, 9 do
		local a = i / 10 * math.pi * 2
		blob(park, -178 + math.cos(a) * 46, 0.7, -108 + math.sin(a) * 34,
			9, 1.7, 9, SNOW_C, SNOW_MAT, { query = false, name = "PondDrift" })
	end
	-- gazebo
	local gx, gz = -178, -26
	local deck = box(park, gx, 0.7, gz, 1.4, 30, 30,
		Color3.fromRGB(118, 90, 66), Enum.Material.WoodPlanks, 0,
		{ shape = Enum.PartType.Cylinder, collide = true, name = "GazeboDeck" })
	deck.CFrame = deck.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		box(park, gx + math.cos(a) * 13.4, 7, gz + math.sin(a) * 13.4,
			0.8, 12.6, 0.8, Color3.fromRGB(240, 238, 232), Enum.Material.Wood, 0,
			{ collide = true, name = "GazeboPost" })
	end
	local groof = box(park, gx, 16.4, gz, 34, 7.5, 34,
		Color3.fromRGB(74, 88, 104), Enum.Material.Slate, 0,
		{ mesh = "cone", name = "GazeboRoof" })
	blob(park, gx, 19.6, gz, 17, 3.4, 17, SNOW_C, SNOW_MAT,
		{ query = false, name = "GazeboRoofSnow" })
	icicles(park, gx - 15, 13.2, gz + 12, gx + 15, gz + 12, 9611)
	local glamp = box(park, gx, 11.4, gz, 1.4, 1.8, 1.4,
		Color3.fromRGB(255, 208, 140), Enum.Material.Neon, 0,
		{ name = "GazeboLamp", noJitter = true })
	local gpl = Instance.new("PointLight")
	gpl.Color = Color3.fromRGB(255, 205, 140)
	gpl.Brightness = 1.5
	gpl.Range = 38
	gpl.Parent = glamp
	-- snowman with scarf + carrot
	local sm = model(park, "Snowman")
	blob(sm, -138, 2.2, -52, 6.4, 4.6, 6.4, SNOW_C, SNOW_MAT, { collide = true, name = "SnowmanBase" })
	blob(sm, -138, 6,  -52, 4.6, 3.8, 4.6, SNOW_C, SNOW_MAT, { name = "SnowmanMid" })
	blob(sm, -138, 9, -52, 3.2, 2.9, 3.2, SNOW_C, SNOW_MAT, { name = "SnowmanHead" })
	local carrot = box(sm, -138, 9, -49.9, 0.42, 0.42, 1.7,
		Color3.fromRGB(232, 118, 36), Enum.Material.SmoothPlastic, 0,
		{ mesh = "cone", name = "CarrotNose" })
	carrot.CFrame = carrot.CFrame * CFrame.Angles(math.pi / 2, 0, 0)
	for _, ex in ipairs({ -0.65, 0.65 }) do
		blob(sm, -138 + ex, 9.55, -50.55, 0.42, 0.42, 0.42,
			Color3.fromRGB(28, 28, 32), Enum.Material.SmoothPlastic,
			{ query = false, name = "CoalEye" })
	end
	local scarf = box(sm, -138, 7.65, -52, 0.85, 3.7, 3.7,
		Color3.fromRGB(196, 52, 52), Enum.Material.Fabric, 0,
		{ shape = Enum.PartType.Cylinder, name = "Scarf" })
	scarf.CFrame = scarf.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	box(sm, -136.6, 6.2, -50.6, 1.1, 2.6, 0.35, Color3.fromRGB(196, 52, 52),
		Enum.Material.Fabric, 18, { name = "ScarfTail" })
	-- reserved snow lots (future), pine forest edges, lamps
	for _, lot in ipairs({ { 196, -128 }, { 196, 24 }, { -196, 96 }, { 60, 150 } }) do
		driftLine(hub, lot[1] - 44, lot[2] - 34, lot[1] + 44, lot[2] - 34, 0, 1.15,
			9700 + lot[1])
		driftLine(hub, lot[1] - 44, lot[2] + 34, lot[1] + 44, lot[2] + 34, 0, 1.15,
			9710 + lot[1])
		sign(hub, lot[1], 4.4, lot[2] + 30, 15, 4.2, 0, "FUTURE LOT",
			"More winter coming", Color3.fromRGB(70, 78, 88),
			Color3.fromRGB(235, 240, 246))
	end
	local fr = Random.new(9801)
	for i = 0, 34 do
		local x = -252 + i * 15 + (fr:NextNumber() - 0.5) * 7
		makePine(hub, x, -196 + (fr:NextNumber() - 0.5) * 16,
			1.15 + fr:NextNumber() * 0.7, 9810 + i)
		if i % 2 == 0 then
			makePine(hub, x, 196 + (fr:NextNumber() - 0.5) * 16,
				1.1 + fr:NextNumber() * 0.7, 9860 + i)
		end
	end
	for i = 0, 12 do
		makePine(hub, -252 + (fr:NextNumber() - 0.5) * 12, -170 + i * 28,
			1.15 + fr:NextNumber() * 0.6, 9910 + i)
		makePine(hub, 252 + (fr:NextNumber() - 0.5) * 12, -170 + i * 28,
			1.15 + fr:NextNumber() * 0.6, 9960 + i)
	end
	for _, lp in ipairs({ { -70, 66, 1 }, { 80, 66, 1 }, { -96, -70, 1 },
		{ 40, -58, 1 }, { -140, 30, 1 }, { 148, 40, -1 }, { -40, 118, -1 },
		{ 120, 118, -1 } }) do
		makeStreetlight(hub, lp[1], lp[2], lp[3])
	end
	makeCar(hub, -58, 86, 90, Color3.fromRGB(120, 140, 170))
	makeCar(hub, 108, 86, 90, Color3.fromRGB(196, 90, 60))
	makeCar(hub, -118, -44, 0, Color3.fromRGB(84, 110, 90))
	-- string lights: catenary bulbs shop -> plaza -> board (warm detail)
	local function stringLights(x1, y1, z1, x2, y2, z2, seed)
		local r = Random.new(seed)
		local n = 12
		for i = 0, n do
			local t = i / n
			local sag = math.sin(t * math.pi) * 3.2
			local px = x1 + (x2 - x1) * t
			local py = y1 + (y2 - y1) * t - sag
			local pz = z1 + (z2 - z1) * t
			if i < n then
				local t2 = (i + 1) / n
				local mx = x1 + (x2 - x1) * (t + t2) / 2
				local my = y1 + (y2 - y1) * (t + t2) / 2
					- math.sin((t + t2) / 2 * math.pi) * 3.2
				local mz = z1 + (z2 - z1) * (t + t2) / 2
				local segLen = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2) / n
				box(hub, mx, my + 0.25, mz, 0.09, 0.09, segLen + 0.3,
					Color3.fromRGB(40, 42, 48), Enum.Material.SmoothPlastic,
					math.deg(math.atan2(x2 - x1, z2 - z1)),
					{ query = false, shadow = false, name = "StringWire" })
			end
			local warm = r:NextNumber() < 0.72
			blob(hub, px, py - 0.35, pz, 0.62, 0.78, 0.62,
				warm and Color3.fromRGB(255, 206, 130)
					or Color3.fromRGB(170, 216, 250),
				Enum.Material.Neon, { query = false, shadow = false,
					name = "StringBulb", noJitter = true })
		end
	end
	stringLights(-44, 19, -70, -30, 15, 30, 10001)
	stringLights(44, 19, -70, 58, 15, 30, 10002)
	stringLights(-30, 15, 30, 8, 9.2, 60, 10003) -- ends on plaza lantern (board gone)
	stringLights(58, 15, 30, 32, 9.2, 60, 10004) -- ends on plaza lantern (board gone)
	for _, pole in ipairs({ { -30, 30 }, { 58, 30 } }) do
		box(hub, pole[1], 7.5, pole[2], 0.5, 15, 0.5,
			Color3.fromRGB(64, 50, 40), Enum.Material.Wood, 0,
			{ collide = true, name = "StringPole" })
		blob(hub, pole[1], 15.2, pole[2], 1, 0.5, 1, SNOW_C, SNOW_MAT,
			{ query = false })
	end
	-- wave 2 hub buildings: warming gazebo dressing, enterable salt
	-- shed by the plow yard, crew-rank board by the job board
	do
		for i = 0, 5 do
			local a = i / 6 * math.pi * 2 + 0.5
			if i ~= 1 then -- gap = entry facing the pond path
				box(park, gx + math.cos(a) * 10.6, 2.5, gz + math.sin(a) * 10.6,
					8.6, 0.55, 2.2, Color3.fromRGB(128, 96, 66),
					Enum.Material.WoodPlanks, -math.deg(a) + 90,
					{ collide = true, name = "GazeboBench" })
				blob(park, gx + math.cos(a) * 10.6, 3.0, gz + math.sin(a) * 10.6,
					8.2, 0.4, 1.9, SNOW_C, SNOW_MAT,
					{ query = false, yaw = -math.deg(a) + 90, name = "GazeboBenchSnow" })
			end
		end
		box(park, gx, 3.2, gz, 5.6, 0.5, 5.6, Color3.fromRGB(104, 78, 54),
			Enum.Material.Wood, 0, { collide = true, name = "GazeboTable" })
		box(park, gx, 1.9, gz, 1.1, 2.4, 1.1, Color3.fromRGB(80, 60, 42),
			Enum.Material.Wood, 0, { collide = true, name = "GazeboTableLeg" })
		for i = 0, 3 do
			box(park, gx + (i % 2 - 0.5) * 3.4, 3.85, gz + (math.floor(i / 2) - 0.5) * 3.4,
				0.7, 0.8, 0.7, Color3.fromRGB(196, 60, 52),
				Enum.Material.SmoothPlastic, 0,
				{ shape = Enum.PartType.Cylinder, query = false, name = "GazeboMug" })
		end
		blob(park, gx, 4.2, gz, 1.5, 1.7, 1.5, Color3.fromRGB(70, 120, 150),
			Enum.Material.Metal, { query = false, name = "GazeboThermos" })
		sign(park, gx, 8.6, gz + 14.6, 15, 3.2, 0, "WARMING GAZEBO",
			"cocoa, benches, thaw out", Color3.fromRGB(70, 96, 120),
			Color3.fromRGB(240, 246, 252))
		for i = 0, 2 do -- sled rack leaning on the gazebo rail
			box(park, gx + 15.5, 2.4, gz - 6 + i * 4.4, 0.4, 5.4, 2.7,
				({ Color3.fromRGB(196, 60, 52), Color3.fromRGB(52, 110, 190),
					Color3.fromRGB(240, 170, 40) })[i + 1],
				Enum.Material.SmoothPlastic, 0, { query = false, name = "SledRack" })
		end
	end
	do -- salt shed: open-front shell, sacks + bench + lamp inside
		local shed = model(hub, "SaltShed")
		local hx, hz = 112, -94
		local shedC = Color3.fromRGB(122, 92, 64)
		box(shed, hx, 0.35, hz, 28, 0.7, 21, Color3.fromRGB(140, 138, 132),
			Enum.Material.Concrete, 0, { collide = true, name = "ShedFloor" })
		box(shed, hx, 7, hz - 10, 28, 14, 1.1, shedC, Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "ShedBackWall" })
		for _, sgn in ipairs({ -1, 1 }) do
			box(shed, hx + sgn * 13.4, 7, hz, 1.1, 14, 21, shedC,
				Enum.Material.WoodPlanks, 0, { collide = true, name = "ShedSideWall" })
			box(shed, hx + sgn * 11.8, 7, hz + 10, 4.4, 14, 1.1, shedC,
				Enum.Material.WoodPlanks, 0, { collide = true, name = "ShedFrontPier" })
		end
		box(shed, hx, 12.4, hz + 10, 28, 3.2, 1.1, shedC, Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "ShedHeader" })
		local shedRoof = P(shed, Vector3.new(31, 4.6, 24),
			CFrame.new(hx, 16.2, hz) * CFrame.Angles(0, math.pi, 0),
			Color3.fromRGB(84, 62, 58), Enum.Material.Slate,
			{ wedge = true, collide = true, name = "ShedRoof" })
		blob(shed, hx, 19.1, hz + 1, 29, 1.3, 15, SNOW_C, SNOW_MAT,
			{ query = false, name = "ShedRoofSnow" })
		icicles(shed, hx - 14, 13.9, hz + 11.6, hx + 14, hz + 11.6, 10101)
		sign(shed, hx, 12.4, hz + 10.8, 17, 3, 0, "SALT SHED",
			"crew storage - mind the sacks", Color3.fromRGB(150, 104, 36),
			Color3.fromRGB(250, 246, 235))
		for row = 0, 2 do -- salt sack stacks (soft blobs, no blocks)
			for i = 0, 3 - row do
				blob(shed, hx - 9 + i * 3.6 + row * 1.8, 1.7 + row * 1.9, hz - 6.5,
					3.3, 2, 2.6, Color3.fromRGB(238, 232, 218), Enum.Material.Sand,
					{ query = false, name = "ShedSaltSack" })
			end
		end
		box(shed, hx + 8.5, 3.4, hz - 5, 9, 0.5, 3.6,
			Color3.fromRGB(110, 80, 54), Enum.Material.Wood, 0,
			{ collide = true, name = "ShedWorkbench" })
		for _, lx in ipairs({ -3.8, 3.8 }) do
			box(shed, hx + 8.5 + lx, 1.7, hz - 5, 0.6, 3.4, 3,
				Color3.fromRGB(80, 60, 42), Enum.Material.Wood, 0,
				{ collide = true, name = "ShedBenchLeg" })
		end
		for i = 0, 3 do -- shovels racked on the east wall
			box(shed, hx + 12.2, 4.6, hz + 1 + i * 2.6, 0.32, 7.6, 0.32,
				Color3.fromRGB(140, 100, 60), Enum.Material.Wood, 0,
				{ query = false, name = "ShedShovelHandle" })
			box(shed, hx + 12.2, 1.2, hz + 1 + i * 2.6, 0.4, 1.9, 2,
				({ Color3.fromRGB(200, 70, 50), Color3.fromRGB(60, 110, 190),
					Color3.fromRGB(240, 170, 40), Color3.fromRGB(90, 170, 110) })[i + 1],
				Enum.Material.Metal, 0,
				{ query = false, name = "ShedShovelBlade" })
		end
		local shedLamp = box(shed, hx, 10.6, hz, 1.3, 1.6, 1.3,
			Color3.fromRGB(255, 208, 140), Enum.Material.Neon, 0,
			{ query = false, name = "ShedLamp", noJitter = true })
		local slp = Instance.new("PointLight")
		slp.Color = Color3.fromRGB(255, 205, 140)
		slp.Brightness = 1.3
		slp.Range = 32
		slp.Parent = shedLamp
		saltBin(shed, hx + 9, hz + 6.5, nil)
	end
	-- crew-rank board removed at source (duplicate of WORKERS panel; hub-compact was deleting it every boot)
	-- hub prompt: hold E at the shop opens SHOP. Jobs have no
	-- physical prompt (TAKE A JOB tab only, Bobby Jan 1).
	addPrompt(promptAnchor(hub, 0, 3, 14, "ShopPrompt"),
		"Winter Outfitter", "Shop", function(player)
		R.OpenPanel:FireClient(player, "shop")
	end, { teleport = true })
	-- hub snow piles (already-shovelled look)
	for _, pp in ipairs({ { -30, 54 }, { 74, 54 }, { -84, -40 }, { 56, -40 } }) do
		for i = 0, 4 do
			blob(hub, pp[1] + (i - 2) * 2.6, 1 + (2 - math.abs(i - 2)) * 0.8,
				pp[2] + ((i * 37) % 3 - 1), 6.5 - math.abs(i - 2), 3.4, 6,
				SNOW_C, SNOW_MAT, { query = false, name = "HubPile" })
		end
	end
	-- round-2 arrival dressing: the first thing a new player sees is
	-- spawn -> board, so that sightline gets banks, prints and bunting
	for i = 0, 9 do
		local t = i / 9
		local px, pz = 2 + t * 16, 63 - t * 9
		for _, side in ipairs({ -1, 1 }) do
			blob(hub, px + side * 4.6, 0.55, pz + side * 1.2, 4.6, 1.15, 3.4,
				SNOW_C, SNOW_MAT, { query = false, yaw = -28, name = "ArrivalBank" })
		end
		blob(hub, px + (i % 2 == 0 and 0.7 or -0.7), 0.3, pz, 0.8, 0.14, 1.3,
			SNOW_SHADOW_C, SNOW_MAT, { query = false, yaw = -28, name = "BootPrint" })
	end
	-- wave3 spawn-eye: warm lanterns flank the arrival path (eye -> board)
	for _, lp in ipairs({ { 1, 57 }, { 15, 49 } }) do
		box(hub, lp[1], 2.6, lp[2], 0.35, 5.2, 0.35,
			Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ name = "ArrivalLanternPost", collide = true })
		box(hub, lp[1], 5.5, lp[2], 1.1, 1.3, 1.1,
			Color3.fromRGB(255, 196, 110), Enum.Material.Neon, 0,
			{ name = "ArrivalLantern", query = false })
		blob(hub, lp[1], 6.35, lp[2], 1.5, 0.45, 1.5, SNOW_C, SNOW_MAT,
			{ query = false, name = "ArrivalLanternSnow" })
	end
	-- ROUND 6 detail wave 3: spawn-path ice sheen patches + salt
	-- scatter (flat white foreground in hub render), bench snow caps.
	for i = 0, 3 do
		local t = i / 3
		local sheen = box(hub, 3 + t * 14, 0.3, 64 - t * 8, 0.1, 6.5, 6.5,
			ICE_C, ICE_MAT, 0, { shape = Enum.PartType.Cylinder, transp = 0.5,
			query = false, shadow = false, name = "R6SpawnSheen", refl = 0.5 })
		sheen.CFrame = sheen.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		blob(hub, 5 + t * 12, 0.34, 61 - t * 7, 1.6, 0.2, 1.6,
			Color3.fromRGB(238, 232, 218), Enum.Material.Sand,
			{ query = false, shadow = false, name = "R6SpawnSalt" })
	end
	for i = 0, 13 do -- bunting flags board -> string pole
		local t = i / 13
		local px, pz = 12 + t * -40, 52 + t * -20
		local py = 14.2 - math.sin(t * math.pi) * 2.4
		box(hub, px, py - 0.85, pz, 1.15, 1.7, 0.08,
			({ Color3.fromRGB(196, 60, 52), Color3.fromRGB(240, 190, 70),
				Color3.fromRGB(70, 140, 190), Color3.fromRGB(240, 240, 245) })[i % 4 + 1],
			Enum.Material.Fabric, 63, { query = false, shadow = false, name = "BuntingFlag" })
	end
	-- detail round: sleds + snowball fort on the west lawn, crates by
	-- the shop, ice-fishing holes on the pond (all non-blocking)
	for _, sled in ipairs({ { -46, 34, 24, Color3.fromRGB(196, 60, 52) },
		{ -41, 40, -14, Color3.fromRGB(52, 110, 190) } }) do
		box(hub, sled[1], 0.55, sled[2], 2.6, 0.35, 6.4, sled[4],
			Enum.Material.SmoothPlastic, sled[3],
			{ name = "Sled", query = false })
		box(hub, sled[1], 0.95, sled[2], 2.2, 0.5, 1.4,
			Color3.fromRGB(120, 84, 54), Enum.Material.Wood, sled[3],
			{ name = "SledSeat", query = false })
		blob(hub, sled[1], 0.85, sled[2] + 1.6, 2.4, 0.5, 3, SNOW_C,
			SNOW_MAT, { query = false })
	end
	for i = 0, 5 do
		blob(hub, -58 + i * 3.4, 1.5, 8 + (i % 2) * 1.2, 4.2, 3, 3.6,
			SNOW_C, SNOW_MAT, { query = false, name = "SnowFort" })
	end
	for i = 0, 7 do
		blob(hub, -56 + (i % 4) * 1.7, 0.55 + math.floor(i / 4) * 1.05,
			14.5, 1.15, 1.15, 1.15, SNOW_C, SNOW_MAT,
			{ query = false, name = "Snowball" })
	end
	for i, crate in ipairs({ { 56, -84, 0 }, { 60.5, -84, 12 },
		{ 58, -84, 0 } }) do
		box(hub, crate[1], i == 3 and 4.4 or 1.6, crate[2], 4.2, 3.2, 4.2,
			Color3.fromRGB(146, 108, 72), Enum.Material.WoodPlanks,
			crate[3], { name = "ShopCrate", collide = true })
		blob(hub, crate[1], (i == 3 and 6.2 or 3.4), crate[2], 4.4, 0.6,
			4.4, SNOW_C, SNOW_MAT, { query = false })
	end
	for _, hole in ipairs({ { -190, -118 }, { -166, -96 }, { -178, -126 } }) do
		local disc = box(hub, hole[1], 0.34, hole[2], 0.12, 3.4, 3.4,
			Color3.fromRGB(30, 54, 78), ICE_MAT, 0,
			{ shape = Enum.PartType.Cylinder, name = "IceHole",
				query = false, refl = 0.4 })
		disc.CFrame = disc.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		box(hub, hole[1] + 3, 0.9, hole[2] + 1, 1.6, 1.8, 1.6,
			Color3.fromRGB(196, 70, 52), Enum.Material.Metal, 0,
			{ name = "FishingBucket", query = false })
	end
	-- ROUND 7 detail wave 1 (spawn/board): lantern pair flanking the
	-- board approach, duration sign (first-5: QUICK vs BIG at a
	-- glance), boot scraper + salt bucket where players stand.
	for _, lx in ipairs({ 8, 32 }) do
		local post = P(hub, Vector3.new(7.6, 0.55, 0.55),
			CFrame.new(lx, 3.8, 60) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(44, 52, 64), Enum.Material.Metal,
			{ name = "R7BoardLanternPost", shape = Enum.PartType.Cylinder, collide = true })
		box(hub, lx, 8.15, 60, 2.1, 1.1, 2.1, Color3.fromRGB(52, 62, 76),
			Enum.Material.Metal, 0, { name = "R7BoardLanternCap", mesh = "cone" })
		local core = blob(hub, lx, 7.35, 60, 1.25, 1.45, 1.25,
			Color3.fromRGB(255, 206, 140), Enum.Material.Neon,
			{ query = false, shadow = false, name = "R7BoardLanternCore", noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 205, 145)
		pl.Brightness = 1.1
		pl.Range = 30
		pl.Parent = core
		blob(hub, lx, 8.85, 60, 1.7, 0.45, 1.7, SNOW_C, SNOW_MAT,
			{ query = false, name = "R7BoardLanternSnow" })
	end
	sign(hub, 20, 3.1, 63.6, 11, 3.4, 0, "QUICK ~5 MIN",
		"BIG ~35 MIN - finish % pays", Color3.fromRGB(36, 66, 96),
		Color3.fromRGB(240, 246, 252))
	box(hub, 13.5, 0.35, 61.5, 3.2, 0.5, 1.6, Color3.fromRGB(74, 56, 42),
		Enum.Material.Wood, 12, { name = "R7BootScraper", collide = true })
	for i = 0, 2 do
		box(hub, 12.7 + i * 0.8, 0.85, 61.5, 0.18, 0.7, 1.3,
			Color3.fromRGB(150, 156, 164), Enum.Material.Metal, 12,
			{ name = "R7BootScraperBlade", query = false })
	end
	local bucket = box(hub, 26.5, 1.0, 61.5, 1.9, 2.0, 1.9,
		Color3.fromRGB(196, 120, 52), Enum.Material.Metal, 0,
		{ name = "R7SaltBucket", shape = Enum.PartType.Cylinder, collide = true })
	bucket.CFrame = bucket.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	blob(hub, 26.5, 2.05, 61.5, 1.6, 0.4, 1.6,
		Color3.fromRGB(246, 248, 250), Enum.Material.SmoothPlastic,
		{ query = false, name = "R7SaltBucketFill" })
	-- ROUND 7 detail wave 2 (interior/verb): frost creeping over the
	-- shop window corners, shopkeeper apron, practice throw target
	-- west of the plaza (aim rehearsal before the first job).
	for _, fx in ipairs({ -38, -22, 22, 38 }) do
		local frost = P(hub, Vector3.new(5.2, 4.6, 0.16),
			CFrame.new(fx, 12.6, -74.35) * CFrame.Angles(0, 0, math.rad(38)),
			ICE_C, ICE_MAT, { name = "R7WindowFrost", wedge = true,
				transp = 0.42, query = false, shadow = false, refl = 0.35 })
		blob(hub, fx, 2.35, -73.9, 6.4, 0.6, 1.1, SNOW_C, SNOW_MAT,
			{ query = false, name = "R7WindowSillSnow" })
	end
	box(hub, 14, 4.7, -111.1, 2.5, 3.6, 0.28, Color3.fromRGB(238, 232, 216),
		Enum.Material.Fabric, 0, { name = "R7ShopkeeperApron", query = false })
	box(hub, 14, 3.6, -110.9, 1.5, 1.1, 0.2, Color3.fromRGB(196, 120, 70),
		Enum.Material.Fabric, 0, { name = "R7ApronPocket", query = false })
	for i = 1, 3 do
		blob(hub, -24 + (i - 2) * 1.7, 0.8 + (i % 2) * 0.5, 52 + (i % 2) * 1.4,
			4.6 - i * 0.7, 1.7, 4.2 - i * 0.6, SNOW_C, SNOW_MAT,
			{ query = false, name = "R7PracticePile" })
	end
	local ring = box(hub, -24, 0.32, 52, 0.1, 8.6, 8.6,
		Color3.fromRGB(214, 120, 40), Enum.Material.Concrete, 0,
		{ name = "R7PracticeRing", shape = Enum.PartType.Cylinder,
			query = false, shadow = false })
	ring.CFrame = ring.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	sign(hub, -24, 3.4, 58.5, 10, 3.2, 0, "PRACTICE THROWS",
		"hold + drag scoops - release throws", Color3.fromRGB(36, 66, 96),
		Color3.fromRGB(240, 246, 252))
	return hub
end
setupLighting()
local hubPartsBefore = partCount
local _hok, _herr = pcall(buildHub); if not _hok then warn('[spawn-fix] buildHub FAILED', _herr) end
local hubPartCount = partCount - hubPartsBefore

---------------------------------------------------------------- ROUND 7 SEASONAL DECOR
-- First season: winter holiday ("holiday_lights"). Flag OFF default:
-- nothing builds until CONFIG.Seasonal.Enabled or the Workspace
-- SeasonalEvent attribute names a known event. Decor is hub-only,
-- detailed-not-blocky (blob foliage, catenary swags, striped awning),
-- capped at CONFIG.Seasonal.DecorCap (300) hub parts, non-colliding
-- except trunks/poles/stall masses placed off the spawn->board path.
-- Toggle off destroys the whole folder (cleanup proof in harness_r7).
-- Other known events (blizzard) are pay-only this round.
local R7 = { folder = nil, parts = 0, builtFor = nil }
R7.known = { holiday_lights = true, blizzard = true, spring_thaw = true }
R7.decorEvent = "holiday_lights"
R7.decorEvents = { holiday_lights = true, spring_thaw = true } -- r8 second season
R7.payEvents = { holiday_lights = true, blizzard = true } -- spring_thaw decor-only, no pay
function R7.seasonalName()
	local attr = nil
	pcall(function() attr = Workspace:GetAttribute("SeasonalEvent") end)
	if type(attr) == "string" and attr ~= "" then
		return R7.known[attr] and attr or nil -- garbage grants nothing
	end
	if CONFIG.Seasonal and CONFIG.Seasonal.Enabled then
		local ev = CONFIG.Seasonal.Event
		return R7.known[ev] and ev or nil
	end
	return nil
end
function R7.clear()
	if R7.folder then R7.folder:Destroy() end
	partCount -= R7.parts
	R7.folder, R7.parts, R7.builtFor = nil, 0, nil
end
function R7.build(g)
	local warm = Color3.fromRGB(255, 206, 140)
	local red = Color3.fromRGB(168, 64, 58)
	local gold = Color3.fromRGB(212, 168, 84)
	local ice = Color3.fromRGB(168, 205, 232)
	local pine = Color3.fromRGB(38, 84, 56)
	local pineDark = Color3.fromRGB(30, 68, 46)
	local cream = Color3.fromRGB(238, 230, 214)
	local bulbCols = { warm, red, gold, ice }
	-- grand holiday pine west of the plaza (-34, 24)
	local tx, tz = -34, 24
	P(g, Vector3.new(6.4, 1.7, 1.7),
		CFrame.new(tx, 3.2, tz) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(74, 54, 40), Enum.Material.Wood,
		{ name = "SeasonalTreeTrunk", shape = Enum.PartType.Cylinder, collide = true })
	local skirt = box(g, tx, 0.32, tz, 0.35, 15, 15, red,
		Enum.Material.Fabric, 0, { name = "SeasonalTreeSkirt",
			shape = Enum.PartType.Cylinder, query = false })
	skirt.CFrame = skirt.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	local skirtTrim = box(g, tx, 0.55, tz, 0.18, 15.7, 15.7, gold,
		Enum.Material.Fabric, 0, { name = "SeasonalTreeSkirtTrim",
			shape = Enum.PartType.Cylinder, query = false, shadow = false })
	skirtTrim.CFrame = skirtTrim.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	local rng7 = Random.new(777001)
	for tier = 0, 4 do
		local t = tier / 5
		local rad = 8.6 - t * 5.4
		local y = 6.4 + tier * 3.5
		blob(g, tx, y, tz, rad * 1.25, rad * 0.72, rad * 1.25,
			tier % 2 == 0 and pine or pineDark, Enum.Material.Grass,
			{ query = false, name = "SeasonalTreeCore" })
		for j = 0, 5 do
			local a = (j / 6) * math.pi * 2 + tier * 0.55
			local rr = rad * 0.78
			blob(g, tx + math.cos(a) * rr, y - 0.5, tz + math.sin(a) * rr,
				rad * 0.82, rad * 0.5, rad * 0.82, pine, Enum.Material.Grass,
				{ query = false, yaw = math.deg(a), name = "SeasonalTreeFoliage" })
			if j % 3 ~= 2 then
				blob(g, tx + math.cos(a) * rr, y + rad * 0.22,
					tz + math.sin(a) * rr, rad * 0.62, rad * 0.24, rad * 0.62,
					SNOW_C, SNOW_MAT, { query = false, name = "SeasonalTreeSnow" })
			end
		end
		for j = 0, 3 do
			local a = (j / 4) * math.pi * 2 + tier * 0.9 + 0.4
			blob(g, tx + math.cos(a) * rad * 0.98, y - 1.1,
				tz + math.sin(a) * rad * 0.98, 0.85, 0.85, 0.85,
				bulbCols[(tier + j) % 4 + 1], Enum.Material.Neon,
				{ query = false, shadow = false, name = "SeasonalOrnament", noJitter = true })
		end
	end
	for i = 0, 17 do -- gold garland spiral
		local t = i / 17
		local a = t * math.pi * 5
		local rad = 8.9 - t * 5.6
		blob(g, tx + math.cos(a) * rad, 5.6 + t * 15.4, tz + math.sin(a) * rad,
			0.55, 0.55, 0.55, gold, Enum.Material.Neon,
			{ query = false, shadow = false, name = "SeasonalGarland", noJitter = true })
	end
	for _, rot in ipairs({ 0, 45 }) do -- star: crossed wedges + core
		P(g, Vector3.new(3.4, 3.4, 0.5),
			CFrame.new(tx, 23.6, tz) * CFrame.Angles(0, math.rad(rot), math.rad(45)),
			gold, Enum.Material.Neon, { name = "SeasonalStar", wedge = true,
				query = false, shadow = false, noJitter = true })
	end
	local starCore = blob(g, tx, 23.6, tz, 1.5, 1.5, 1.5, warm,
		Enum.Material.Neon, { query = false, shadow = false,
			name = "SeasonalStarCore", noJitter = true })
	local starLight = Instance.new("PointLight")
	starLight.Color = Color3.fromRGB(255, 214, 150)
	starLight.Brightness = 1.4
	starLight.Range = 52
	starLight.Parent = starCore
	local giftCols = { red, Color3.fromRGB(52, 92, 140),
		Color3.fromRGB(60, 128, 84), gold, Color3.fromRGB(120, 84, 160) }
	for i = 1, 5 do
		local a = i * 1.26 + 0.5
		local gx, gz = tx + math.cos(a) * 6.4, tz + math.sin(a) * 6.4
		local gs = 2.1 + (i % 3) * 0.55
		box(g, gx, gs / 2 + 0.4, gz, gs, gs, gs, giftCols[i],
			Enum.Material.SmoothPlastic, i * 17,
			{ name = "SeasonalGift", collide = true })
		box(g, gx, gs / 2 + 0.42, gz, gs + 0.14, gs * 0.34, 0.5, cream,
			Enum.Material.Fabric, i * 17, { name = "SeasonalGiftRibbon", query = false })
		box(g, gx, gs / 2 + 0.42, gz, 0.5, gs * 0.34, gs + 0.14, cream,
			Enum.Material.Fabric, i * 17, { name = "SeasonalGiftRibbon", query = false })
	end
	for i = 0, 7 do -- low rope fence ring (non-colliding decor)
		local a = (i / 8) * math.pi * 2
		local px, pz = tx + math.cos(a) * 10.5, tz + math.sin(a) * 10.5
		P(g, Vector3.new(2.6, 0.42, 0.42),
			CFrame.new(px, 1.3, pz) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(96, 74, 52), Enum.Material.Wood,
			{ name = "SeasonalFencePost", shape = Enum.PartType.Cylinder, query = false })
		blob(g, px, 2.75, pz, 0.8, 0.4, 0.8, SNOW_C, SNOW_MAT,
			{ query = false, name = "SeasonalFenceSnow" })
		local a2 = ((i + 1) / 8) * math.pi * 2
		local qx, qz = tx + math.cos(a2) * 10.5, tz + math.sin(a2) * 10.5
		local mid = Vector3.new((px + qx) / 2, 2.15, (pz + qz) / 2)
		local len = math.sqrt((qx - px) ^ 2 + (qz - pz) ^ 2)
		P(g, Vector3.new(len, 0.16, 0.16),
			CFrame.lookAt(mid, Vector3.new(qx, 2.35, qz))
				* CFrame.Angles(0, math.pi / 2, 0),
			red, Enum.Material.Fabric, { name = "SeasonalFenceRope", query = false })
	end
	-- wreath: shop door only (board-post wreath removed with board)
	for _, w in ipairs({ { 0, 11.5, -73.2 } }) do
		for j = 0, 8 do
			local a = (j / 9) * math.pi * 2
			blob(g, w[1] + math.cos(a) * 1.65, w[2] + math.sin(a) * 1.65, w[3],
				1.15, 1.15, 0.8, j % 2 == 0 and pine or pineDark,
				Enum.Material.Grass, { query = false, name = "SeasonalWreath" })
			if j % 3 == 0 then
				blob(g, w[1] + math.cos(a) * 1.95, w[2] + math.sin(a) * 1.95,
					w[3] + 0.35, 0.42, 0.42, 0.42, red, Enum.Material.Neon,
					{ query = false, shadow = false, name = "SeasonalWreathBerry", noJitter = true })
			end
		end
		for _, sgn in ipairs({ -1, 1 }) do
			P(g, Vector3.new(1.3, 0.9, 0.3),
				CFrame.new(w[1] + sgn * 0.65, w[2] - 1.95, w[3] + 0.3)
					* CFrame.Angles(0, 0, math.rad(sgn * 32)),
				red, Enum.Material.Fabric, { name = "SeasonalWreathBow",
					wedge = true, query = false })
		end
	end
	-- candy-stripe poles + light swags around the plaza
	local poles = { { -12, 18 }, { 52, 18 }, { -12, 74 }, { 52, 74 } }
	for _, p in ipairs(poles) do
		for seg = 0, 5 do
			P(g, Vector3.new(2.1, 0.85, 0.85),
				CFrame.new(p[1], 1.05 + seg * 2.05, p[2])
					* CFrame.Angles(0, 0, math.pi / 2),
				seg % 2 == 0 and cream or red, Enum.Material.SmoothPlastic,
				{ name = "SeasonalCandyPole", shape = Enum.PartType.Cylinder,
					collide = seg == 0 })
		end
		blob(g, p[1], 13.1, p[2], 1.5, 0.7, 1.5, SNOW_C, SNOW_MAT,
			{ query = false, name = "SeasonalPoleSnow" })
		blob(g, p[1], 13.9, p[2], 0.8, 0.8, 0.8, gold, Enum.Material.Neon,
			{ query = false, shadow = false, name = "SeasonalPoleFinial", noJitter = true })
	end
	local function swag(x1, z1, x2, z2, seed)
		local prev = nil
		for i = 0, 7 do
			local t = i / 7
			local sag = math.sin(t * math.pi) * 2.6
			local pos = Vector3.new(x1 + (x2 - x1) * t, 12.6 - sag,
				z1 + (z2 - z1) * t)
			if prev then
				local mid = (prev + pos) / 2
				P(g, Vector3.new((pos - prev).Magnitude, 0.09, 0.09),
					CFrame.lookAt(mid, pos) * CFrame.Angles(0, math.pi / 2, 0),
					Color3.fromRGB(40, 44, 52), Enum.Material.Metal,
					{ name = "SeasonalSwagWire", query = false, shadow = false })
			end
			if i > 0 and i < 7 then
				blob(g, pos.X, pos.Y - 0.55, pos.Z, 0.62, 0.78, 0.62,
					bulbCols[(i + seed) % 4 + 1], Enum.Material.Neon,
					{ query = false, shadow = false, name = "SeasonalSwagBulb", noJitter = true })
			end
			prev = pos
		end
	end
	swag(-12, 18, 52, 18, 0)
	swag(-12, 74, 52, 74, 1)
	swag(-12, 18, -12, 74, 2)
	-- holiday cocoa stall west of the shop (-62, -60), facing +Z
	local sx, sz = -62, -60
	for _, off in ipairs({ { -7, -3.5 }, { 7, -3.5 }, { -7, 3.5 }, { 7, 3.5 } }) do
		box(g, sx + off[1], 4.6, sz + off[2], 0.65, 9.2, 0.65,
			Color3.fromRGB(96, 74, 52), Enum.Material.Wood, 0,
			{ name = "SeasonalStallPost", collide = true })
	end
	box(g, sx, 2.1, sz + 2.6, 15, 4.2, 2.6, Color3.fromRGB(110, 80, 54),
		Enum.Material.WoodPlanks, 0, { name = "SeasonalStallCounter", collide = true })
	box(g, sx, 4.45, sz + 2.6, 15.8, 0.5, 3.4, Color3.fromRGB(80, 58, 40),
		Enum.Material.Wood, 0, { name = "SeasonalStallCounterTop" })
	box(g, sx, 5.6, sz - 3.2, 14, 0.4, 1.8, Color3.fromRGB(96, 70, 48),
		Enum.Material.Wood, 0, { name = "SeasonalStallShelf" })
	for i = 0, 6 do -- striped awning wedges, muted red/cream
		local awn = P(g, Vector3.new(2.35, 1.6, 9.6),
			CFrame.new(sx - 7.05 + i * 2.35, 10.3, sz + 0.4)
				* CFrame.Angles(math.rad(-16), math.pi, 0),
			i % 2 == 0 and red or cream, Enum.Material.Fabric,
			{ name = "SeasonalStallAwning", wedge = true })
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(g, sx + sgn * 7.4, 3.4, sz, 0.4, 6.8, 7.6,
			Color3.fromRGB(146, 92, 70), Enum.Material.WoodPlanks, 0,
			{ name = "SeasonalStallSide", collide = true })
	end
	for i = 1, 3 do
		box(g, sx - 9.6, 1.5 + (i - 1) * 0.2, sz - 4 + i * 3.4, 3.4, 2.8, 3.4,
			Color3.fromRGB(146, 108, 72), Enum.Material.WoodPlanks, i * 11,
			{ name = "SeasonalStallCrate", collide = true })
		blob(g, sx - 9.6, 3.2 + (i - 1) * 0.2, sz - 4 + i * 3.4, 3.5, 0.55, 3.5,
			SNOW_C, SNOW_MAT, { query = false, name = "SeasonalCrateSnow" })
	end
	local urn = box(g, sx - 4.6, 5.9, sz + 2.4, 2.4, 2.4, 2.4,
		Color3.fromRGB(150, 156, 164), Enum.Material.Metal, 0,
		{ name = "SeasonalCocoaUrn", shape = Enum.PartType.Cylinder })
	urn.CFrame = urn.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	blob(g, sx - 4.6, 7.35, sz + 2.4, 1.7, 0.6, 1.7,
		Color3.fromRGB(90, 58, 38), Enum.Material.SmoothPlastic,
		{ query = false, name = "SeasonalCocoaTop" })
	for i = 0, 2 do
		local mug = box(g, sx + 0.5 + i * 3.1, 5.25, sz + 2.9, 0.95, 1.05, 0.95,
			giftCols[i + 1], Enum.Material.SmoothPlastic, 0,
			{ name = "SeasonalCocoaMug", shape = Enum.PartType.Cylinder, query = false })
		mug.CFrame = mug.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		blob(g, sx + 0.5 + i * 3.1, 5.85, sz + 2.9, 0.8, 0.3, 0.8, cream,
			Enum.Material.SmoothPlastic, { query = false, shadow = false,
				name = "SeasonalCocoaFoam" })
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(g, sx + sgn * 6.2, 7.6, sz + 3.9, 1.1, 1.5, 1.1,
			Color3.fromRGB(44, 52, 64), Enum.Material.Metal, 0,
			{ name = "SeasonalStallLantern", query = false })
		blob(g, sx + sgn * 6.2, 7.6, sz + 3.95, 0.72, 0.95, 0.72, warm,
			Enum.Material.Neon, { query = false, shadow = false,
				name = "SeasonalStallLanternCore", noJitter = true })
	end
	-- r7 render critique: plain side slab -> battens; bare awning
	-- edge -> pine garland with berries
	for _, sgn in ipairs({ -1, 1 }) do
		for i = 0, 2 do
			box(g, sx + sgn * 7.65, 3.4, sz - 2.6 + i * 2.6, 0.22, 6.6, 0.5,
				Color3.fromRGB(96, 62, 44), Enum.Material.Wood, 0,
				{ name = "SeasonalStallBatten", query = false })
		end
	end
	for i = 0, 8 do
		blob(g, sx - 6.8 + i * 1.7, 9.15 - math.sin(i / 8 * math.pi) * 0.55,
			sz + 4.55, 1.5, 1.05, 1.0, i % 2 == 0 and pine or pineDark,
			Enum.Material.Grass, { query = false, name = "SeasonalStallGarland" })
		if i % 2 == 0 then
			blob(g, sx - 6.8 + i * 1.7, 8.75 - math.sin(i / 8 * math.pi) * 0.55,
				sz + 4.95, 0.4, 0.4, 0.4, red, Enum.Material.Neon,
				{ query = false, shadow = false, name = "SeasonalStallBerry", noJitter = true })
		end
	end
	sign(g, sx, 12.6, sz + 4.6, 13, 3.4, 0, "HOLIDAY COCOA",
		"warm up - +10% job pay this season", Color3.fromRGB(96, 44, 40),
		Color3.fromRGB(248, 238, 220))
end
function R7.sync()
	if OFF.x ~= 0 or OFF.z ~= 0 or world ~= worldRoot then return end
	local nm = R7.seasonalName()
	local want = nm and R7.decorEvents[nm] and nm or nil
	if want == R7.builtFor then return end
	R7.clear()
	if want then
		local before = partCount
		local g = model(worldRoot, "SeasonalDecor")
		R7.folder = g
		if want == R7.decorEvent then R7.build(g)
		elseif R7.buildSecond then R7.buildSecond(g) end
		R7.parts = partCount - before
		R7.builtFor = want
		if R7.parts > (CONFIG.Seasonal.DecorCap or 300) then
			warn(string.format("[SnowShovel] seasonal decor parts=%d over cap %d",
				R7.parts, CONFIG.Seasonal.DecorCap or 300))
		end
	end
	if broadcastState then broadcastState() end
end
R7.sync() -- flag OFF default: builds nothing
pcall(function()
	Workspace:GetAttributeChangedSignal("SeasonalEvent"):Connect(function()
		R7.sync()
	end)
end)
task.spawn(function() -- poll fallback (attribute set before load, etc.)
	while true do
		task.wait(2)
		R7.sync()
	end
end)

---------------------------------------------------------------- ROUND 8
-- Second-season decor (spring_thaw, decor-only, NO pay), trophy hall
-- + derived achievements/collections (display only, from existing
-- save fields), accessibility prefs (persisted via SetSoundPrefs
-- trailing table), day/night + NPC schedule + weather ambience
-- (CONFIG/attribute toggles, OFF default, visual/schedule only).
local R8 = { npcSpeedMult = 1, clock = nil, phase = "day",
	weatherIntensity = 0, hallParts = 0, lampBase = {} }
R8.baseLighting = { clock = Lighting.ClockTime,
	brightness = Lighting.Brightness, ambient = Lighting.Ambient,
	outdoor = Lighting.OutdoorAmbient, fogColor = Lighting.FogColor,
	fogStart = Lighting.FogStart, fogEnd = Lighting.FogEnd }
function R8.flag(attr, cfg)
	local v = nil
	pcall(function() v = Workspace:GetAttribute(attr) end)
	if type(v) == "boolean" then return v end
	return cfg == true
end
function R8.dayNightOn()
	return R8.flag("DayNightEnabled",
		CONFIG.DayNight and CONFIG.DayNight.Enabled)
end
function R8.weatherOn()
	return R8.flag("WeatherEnabled",
		CONFIG.Weather and CONFIG.Weather.Enabled)
end

-- Achievements: DERIVED from existing save fields only. No new
-- rewards, no economy effect; the panel/hall are display surfaces.
function R8.achievementsFor(d)
	local jobs = d.jobsDone or 0
	local tiers = d.tiers or {}
	local owned = d.owned or {}
	local gearCur = (tiers.shovel or 0) + (tiers.boots or 0)
		+ (tiers.gloves or 0)
		+ (owned.salt and 1 or 0) + (owned.saltbag and 1 or 0)
		+ (owned.blower and 1 or 0) + (owned.blower2 and 1 or 0)
	local defs = {
		{ "first_shift", "First Shift", "Finish 1 job", "*", jobs, 1 },
		{ "regular", "Regular Crew", "Finish 3 jobs", "*", jobs, 3 },
		{ "pro", "Pro", "Finish 6 jobs", "*", jobs, 6 },
		{ "veteran", "Veteran", "Finish 10 jobs", "*", jobs, 10 },
		{ "foreman", "Foreman", "Finish 16 jobs", "*", jobs, 16 },
		{ "legend", "Snow Legend", "Finish 25 jobs", "T", jobs, 25 },
		{ "blizzard", "Blizzard Crew", "Finish 40 jobs", "T", jobs, 40 },
		{ "aurora", "Aurora Crew", "Finish 60 jobs", "T", jobs, 60 },
		{ "eternal", "Eternal Winter", "Finish 100 jobs", "T", jobs, 100 },
		{ "level5", "Seasoned", "Reach level 5", "^", d.level or 1, 5 },
		{ "level10", "Old Hand", "Reach level 10", "^", d.level or 1, 10 },
		{ "level20", "Winterproof", "Reach level 20", "^", d.level or 1, 20 },
		{ "salt", "Salt Hand", "Own the Salt Spreader", "#",
			owned.salt and 1 or 0, 1 },
		{ "blower", "Machine Crew", "Own a snowblower", "#",
			owned.blower and 1 or 0, 1 },
		{ "gear_half", "Half Kitted", "Collect 7 gear upgrades", "#",
			gearCur, 7 },
		{ "gear_full", "Full Kit", "Collect all 13 gear upgrades", "#",
			gearCur, 13 },
		{ "prestige1", "Second Winter", "Prestige once", "P",
			d.prestige or 0, 1 },
		{ "prestige5", "Five Winters", "Prestige 5 times", "P",
			d.prestige or 0, 5 },
		{ "coins5k", "Snow Bank", "Hold 5,000 coins", "$",
			d.coins or 0, 5000 },
		{ "coins20k", "Blizzard Bank", "Hold 20,000 coins", "$",
			d.coins or 0, 20000 },
	}
	local list, earned = {}, 0
	for _, a in ipairs(defs) do
		local cur = math.min(a[5], a[6])
		local got = a[5] >= a[6]
		if got then earned += 1 end
		list[#list + 1] = { id = a[1], name = a[2], desc = a[3],
			icon = a[4], cur = cur, goal = a[6], earned = got }
	end
	local rankCur = 0
	for _, g in ipairs({ 1, 3, 6, 10, 16, 25, 40, 60, 100 }) do
		if jobs >= g then rankCur += 1 end
	end
	return { list = list, earned = earned, total = #defs,
		collections = {
			{ name = "Gear collection", cur = gearCur, goal = 13 },
			{ name = "Crew ranks", cur = rankCur, goal = 9 },
			{ name = "Prestige stars", cur = d.prestige or 0, goal = 5 },
		} }
end
function R8.stateFor(d)
	return { achievements = R8.achievementsFor(d),
		dayNight = { enabled = R8.dayNightOn(),
			clock = math.floor((R8.clock or R8.baseLighting.clock) * 100) / 100,
			phase = R8.phase },
		weather = { enabled = R8.weatherOn(),
			intensity = math.floor(R8.weatherIntensity * 100) / 100 },
		trophyHallParts = R8.hallParts }
end
-- a11y prefs: whitelist-validated, fuzz-safe, defaults preserve
-- LMB/E + 100% text. Stored on d, persisted in serialize/load.
function R8.cleanA11y(raw, cur)
	local out = { textScale = 1, reduceMotion = false,
		colorblind = true, promptKey = "E" }
	if type(cur) == "table" then
		for k in pairs(out) do
			if cur[k] ~= nil then out[k] = cur[k] end
		end
	end
	if type(raw) ~= "table" then return out end
	if type(raw.textScale) == "number" and raw.textScale == raw.textScale then
		local best, bd = 1, 1e9
		for _, s in ipairs({ 0.85, 1, 1.15, 1.3 }) do
			if math.abs(raw.textScale - s) < bd then
				best, bd = s, math.abs(raw.textScale - s)
			end
		end
		out.textScale = best
	end
	if type(raw.reduceMotion) == "boolean" then
		out.reduceMotion = raw.reduceMotion
	end
	if type(raw.colorblind) == "boolean" then
		out.colorblind = raw.colorblind
	end
	if raw.promptKey == "E" or raw.promptKey == "F"
		or raw.promptKey == "R" then
		out.promptKey = raw.promptKey
	end
	return out
end

-- Trophy hall east of the plaza (104, 38), entry facing south to
-- the street. Enterable interior: trophy shelves with named
-- plaques, glass gear-collection cases, hearth nook, banners.
-- Display only; the prompt opens the achievements panel.
do
	local before = partCount
	local hall = model(worldRoot, "TrophyHall")
	local hx, hz = 104, 38
	local wallC = Color3.fromRGB(122, 88, 66)
	local trimC = Color3.fromRGB(74, 56, 42)
	local gold = Color3.fromRGB(212, 168, 84)
	box(hall, hx, 0.3, hz, 46, 0.6, 32, Color3.fromRGB(150, 116, 88),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "HallFloor" })
	for tx = -4, 4 do
		box(hall, hx + tx * 5.1, 0.63, hz, 0.2, 0.05, 31,
			Color3.fromRGB(116, 88, 62), Enum.Material.Wood, 0,
			{ query = false, shadow = false, name = "HallFloorSeam" })
	end
	box(hall, hx, 0.68, hz + 4, 12, 0.1, 22, Color3.fromRGB(96, 52, 66),
		Enum.Material.Fabric, 0, { query = false, name = "HallRug" })
	for i = 0, 5 do -- rug pattern stripes (shape, not just colour)
		box(hall, hx - 5 + i * 2, 0.74, hz + 4, 0.9, 0.05, 22,
			Color3.fromRGB(196, 160, 96), Enum.Material.Fabric, 0,
			{ query = false, shadow = false, name = "HallRugStripe" })
	end
	box(hall, hx, 10, hz - 15.4, 46, 20, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "HallBackWall" })
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 22.4, 10, hz, 1.2, 20, 32, wallC,
			Enum.Material.Brick, 0, { collide = true, name = "HallSideWall" })
		-- wainscot + trim line inside side walls
		box(hall, hx + sgn * 21.6, 3, hz, 0.35, 6, 31, trimC,
			Enum.Material.WoodPlanks, 0, { name = "HallWainscot" })
	end
	box(hall, hx, 16.5, hz + 15.4, 46, 7, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "HallHeader" })
	box(hall, hx, 1, hz + 15.4, 46, 2, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "HallSill" })
	for _, px in ipairs({ -20, -13, -6.2, 6.2, 13, 20 }) do
		box(hall, hx + px, 7.5, hz + 15.4, 2.6, 11, 1.2, wallC,
			Enum.Material.Brick, 0, { collide = true, name = "HallPier" })
	end
	for _, wx in ipairs({ -16.5, -9.6, 9.6, 16.5 }) do -- warm glass
		box(hall, hx + wx, 7.5, hz + 15.4, 4.2, 11, 0.3,
			Color3.fromRGB(255, 214, 150), Enum.Material.Glass, 0,
			{ transp = 0.35, query = false, name = "HallWindow" })
		box(hall, hx + wx, 7.5, hz + 15.7, 0.35, 11, 0.35, trimC,
			Enum.Material.Wood, 0, { query = false, name = "HallMullion" })
		blob(hall, hx + wx, 2.3, hz + 16.1, 4.6, 0.7, 1.2,
			SNOW_C, SNOW_MAT, { query = false, name = "HallSillSnow" })
	end
	for _, sgn in ipairs({ -1, 1 }) do -- open double doors, angled
		box(hall, hx + sgn * 4.6, 6, hz + 14.2, 4.4, 12, 0.4,
			Color3.fromRGB(84, 58, 40), Enum.Material.Wood, sgn * 38,
			{ collide = true, name = "HallDoor" })
		blob(hall, hx + sgn * 6.4, 6, hz + 15.9, 0.5, 0.5, 0.5, gold,
			Enum.Material.Metal, { query = false, name = "HallDoorKnob" })
	end
	box(hall, hx, 20.4, hz, 46, 0.9, 32, Color3.fromRGB(104, 84, 66),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "HallCeiling" })
	for bx = -18, 18, 12 do
		box(hall, hx + bx, 19.4, hz, 1.3, 1.1, 31, trimC,
			Enum.Material.Wood, 0, { name = "HallBeam" })
	end
	local roof = P(hall, Vector3.new(50, 7, 36),
		CFrame.new(hx, 24.4, hz) * CFrame.Angles(0, math.pi, 0),
		Color3.fromRGB(74, 88, 104), Enum.Material.Slate,
		{ wedge = true, collide = true, name = "HallRoof" })
	for i = 0, 6 do -- segmented roof snow mounds, not a slab
		blob(hall, hx - 19 + i * 6.3, 27.6 - math.abs(i - 3) * 0.35,
			hz + 3, 7.4, 1.5, 13, SNOW_C, SNOW_MAT,
			{ query = false, name = "HallRoofSnow" })
	end
	icicles(hall, hx - 22, 20.6, hz + 17.6, hx + 22, hz + 17.6, 12001)
	sign(hall, hx, 17.6, hz + 16.4, 30, 4.6, 0, "TROPHY HALL",
		"crew achievements + collections - display only",
		Color3.fromRGB(96, 70, 30), Color3.fromRGB(255, 240, 210))
	-- trophy shelves on the back wall: 3 shelves x 5 cups + plaques
	local plaqueNames = { "FIRST SHIFT", "PRO", "VETERAN", "FOREMAN",
		"LEGEND", "BLIZZARD", "AURORA", "ETERNAL", "FULL KIT",
		"PRESTIGE" }
	for shelf = 0, 2 do
		local sy = 4.2 + shelf * 4.6
		box(hall, hx, sy, hz - 13.6, 36, 0.5, 2.6, trimC,
			Enum.Material.Wood, 0, { collide = true, name = "HallShelf" })
		for i = 0, 4 do
			local cx = hx - 14.4 + i * 7.2
			local tc = shelf == 2 and gold
				or shelf == 1 and Color3.fromRGB(210, 214, 220)
				or Color3.fromRGB(196, 130, 80)
			local cup = box(hall, cx, sy + 1.9, hz - 13.6, 1.9, 2.4, 1.9,
				tc, Enum.Material.Metal, 0,
				{ mesh = "cone", name = "HallTrophy", refl = 0.4 })
			cup.CFrame = cup.CFrame * CFrame.Angles(math.pi, 0, 0)
			box(hall, cx, sy + 0.65, hz - 13.6, 0.55, 0.9, 0.55, tc,
				Enum.Material.Metal, 0, { name = "HallTrophyStem" })
			for _, sgn in ipairs({ -1, 1 }) do -- cup handles
				blob(hall, cx + sgn * 1.15, sy + 2.1, hz - 13.6,
					0.5, 1.1, 0.5, tc, Enum.Material.Metal,
					{ query = false, name = "HallTrophyHandle" })
			end
			if shelf < 2 then
				sign(hall, cx, sy - 1.15, hz - 14.6, 6.4, 1.5, 0,
					plaqueNames[shelf * 5 + i + 1], nil,
					Color3.fromRGB(52, 40, 30),
					Color3.fromRGB(255, 240, 210))
			end
		end
	end
	-- glass collection cases: gear silhouettes (shovel / salt / blower)
	for ci, cx in ipairs({ hx - 16, hx, hx + 16 }) do
		box(hall, cx, 1.6, hz + 2, 9, 3.2, 4.4, trimC,
			Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "HallCaseBase" })
		box(hall, cx, 5.6, hz + 2, 9, 4.8, 4.4,
			Color3.fromRGB(190, 220, 238), Enum.Material.Glass, 0,
			{ transp = 0.55, query = false, name = "HallCaseGlass" })
		box(hall, cx, 8.2, hz + 2, 9.4, 0.4, 4.8, gold,
			Enum.Material.Metal, 0, { name = "HallCaseTrim" })
		if ci == 1 then -- shovel silhouette, angled
			box(hall, cx, 5.4, hz + 2, 0.35, 5.6, 0.35,
				Color3.fromRGB(140, 100, 60), Enum.Material.Wood, 0,
				{ query = false, name = "HallCaseShovelHandle" })
			box(hall, cx, 3.6, hz + 2.4, 2.2, 2.4, 0.4,
				Color3.fromRGB(200, 70, 50), Enum.Material.Metal, 0,
				{ query = false, name = "HallCaseShovelBlade" })
		elseif ci == 2 then -- salt spreader hopper + spinner
			blob(hall, cx, 6.2, hz + 2, 4.6, 3.2, 3.6,
				Color3.fromRGB(238, 232, 218), Enum.Material.Sand,
				{ query = false, name = "HallCaseSalt" })
			box(hall, cx, 4.1, hz + 2, 3.4, 0.5, 3.4,
				Color3.fromRGB(90, 96, 104), Enum.Material.Metal, 0,
				{ shape = Enum.PartType.Cylinder, query = false,
					name = "HallCaseSpinner" })
		else -- blower chute + body
			box(hall, cx, 4.8, hz + 2, 5, 3.4, 3.6,
				Color3.fromRGB(196, 60, 52), Enum.Material.Metal, 0,
				{ query = false, name = "HallCaseBlower" })
			box(hall, cx + 1.8, 7, hz + 2, 1.1, 3.6, 1.1,
				Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0,
				{ query = false, name = "HallCaseChute" })
		end
		sign(hall, cx, 9.6, hz + 4.6, 8.6, 1.6, 0,
			({ "SHOVELS", "SALT GEAR", "BLOWERS" })[ci], nil,
			Color3.fromRGB(52, 40, 30), Color3.fromRGB(255, 240, 210))
	end
	-- hearth nook west wall + benches + banner pair (shape + text)
	box(hall, hx - 20.6, 4.4, hz - 6, 2.6, 8.8, 9,
		Color3.fromRGB(120, 104, 96), Enum.Material.Brick, 0,
		{ collide = true, name = "HallHearth" })
	blob(hall, hx - 19.2, 2.2, hz - 6, 1.6, 2.6, 4.6,
		Color3.fromRGB(255, 150, 60), Enum.Material.Neon,
		{ query = false, shadow = false, name = "HallFire", noJitter = true })
	local fireLight = Instance.new("PointLight")
	fireLight.Color = Color3.fromRGB(255, 180, 100)
	fireLight.Brightness = 1.2
	fireLight.Range = 30
	fireLight.Parent = hall:FindFirstChild("HallFire")
	for i = 0, 2 do
		box(hall, hx - 19.4, 1.1, hz - 7.6 + i * 1.6, 0.7, 0.7, 2.6,
			Color3.fromRGB(84, 58, 40), Enum.Material.Wood, i * 24,
			{ shape = Enum.PartType.Cylinder, query = false,
				name = "HallLog" })
	end
	for _, bx in ipairs({ hx - 12, hx + 12 }) do
		box(hall, bx, 1.7, hz + 10, 10, 0.4, 2.6,
			Color3.fromRGB(110, 82, 58), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "HallBench" })
		for _, sgn in ipairs({ -1, 1 }) do
			box(hall, bx + sgn * 4.2, 0.85, hz + 10, 0.6, 1.7, 2.4,
				Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0,
				{ collide = true, name = "HallBenchLeg" })
		end
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 19, 13.5, hz - 14.4, 5.4, 9, 0.3,
			sgn < 0 and Color3.fromRGB(96, 52, 66)
				or Color3.fromRGB(36, 66, 96),
			Enum.Material.Fabric, 0, { query = false, name = "HallBanner" })
		local star = P(hall, Vector3.new(2.6, 2.6, 0.3),
			CFrame.new(hx + sgn * 19, 15.2, hz - 14.1)
				* CFrame.Angles(0, 0, math.rad(45)),
			gold, Enum.Material.Neon,
			{ wedge = true, query = false, shadow = false,
				name = "HallBannerStar", noJitter = true })
	end
	for _, lx in ipairs({ hx - 12, hx + 12 }) do -- pendant lamps
		box(hall, lx, 17.8, hz + 2, 0.22, 4.4, 0.22,
			Color3.fromRGB(40, 42, 48), Enum.Material.Metal, 0,
			{ query = false, name = "HallPendantCord" })
		local bulb = blob(hall, lx, 15.2, hz + 2, 1.3, 1.3, 1.3,
			Color3.fromRGB(255, 216, 150), Enum.Material.Neon,
			{ query = false, shadow = false, name = "HallPendantBulb",
				noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 208, 145)
		pl.Brightness = 1.25
		pl.Range = 40
		pl.Parent = bulb
	end
	-- approach: cleared path, lantern pair, planters, drift edges
	pavement(hall, hx, hz + 26, 10, 22, 0.15, 12011)
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 7, 2.6, hz + 24, 0.4, 5.2, 0.4,
			Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ collide = true, name = "HallLanternPost" })
		box(hall, hx + sgn * 7, 5.6, hz + 24, 1.2, 1.4, 1.2,
			Color3.fromRGB(255, 196, 110), Enum.Material.Neon, 0,
			{ query = false, name = "HallLantern" })
		blob(hall, hx + sgn * 7, 6.6, hz + 24, 1.7, 0.5, 1.7,
			SNOW_C, SNOW_MAT, { query = false, name = "HallLanternSnow" })
		blob(hall, hx + sgn * 14, 1.1, hz + 20, 6.5, 2.2, 5,
			SNOW_C, SNOW_MAT, { query = false, name = "HallDrift" })
	end
	-- r8 detail wave 2 (render critique: flat facade/roof slab):
	-- stone base course, corner pilasters, fascia, door canopy,
	-- horizontal window mullions, path chevrons (shape pattern)
	box(hall, hx, 1.1, hz + 16.1, 46.4, 2.2, 0.5,
		Color3.fromRGB(130, 132, 138), Enum.Material.Concrete, 0,
		{ name = "HallBaseCourse" })
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 22.2, 10, hz + 15.9, 1.6, 20, 0.7, trimC,
			Enum.Material.Wood, 0, { name = "HallPilaster" })
		box(hall, hx + sgn * 22.2, 19.6, hz + 15.9, 2.2, 1.1, 0.9, gold,
			Enum.Material.Metal, 0, { name = "HallPilasterCap" })
	end
	box(hall, hx, 20.9, hz + 17.4, 50, 1.1, 0.6, trimC,
		Enum.Material.Wood, 0, { name = "HallFascia" })
	local canopy = P(hall, Vector3.new(15, 2.2, 6.5),
		CFrame.new(hx, 13.6, hz + 18.6) * CFrame.Angles(0, math.pi, 0),
		Color3.fromRGB(84, 88, 104), Enum.Material.Slate,
		{ wedge = true, name = "HallDoorCanopy" })
	blob(hall, hx, 14.9, hz + 18.2, 13, 0.8, 4.6, SNOW_C, SNOW_MAT,
		{ query = false, name = "HallCanopySnow" })
	for _, wx in ipairs({ -16.5, -9.6, 9.6, 16.5 }) do
		box(hall, hx + wx, 7.5, hz + 15.75, 4.2, 0.35, 0.3, trimC,
			Enum.Material.Wood, 0, { query = false, name = "HallMullionH" })
	end
	for i = 0, 3 do -- salt chevrons on the approach path
		for _, sgn in ipairs({ -1, 1 }) do
			box(hall, hx + sgn * 1.6, 0.42, hz + 21 + i * 4.4,
				3.4, 0.08, 0.8, Color3.fromRGB(238, 232, 218),
				Enum.Material.Sand, sgn * 32,
				{ query = false, shadow = false, name = "HallPathChevron" })
		end
	end
	addPrompt(promptAnchor(hall, hx, 3, hz + 19, "TrophyHallPrompt"),
		"Trophy hall", "Achievements", function(player)
			R.OpenPanel:FireClient(player, "trophies")
		end, { teleport = true })
	R8.hallParts = partCount - before
	hubPartCount += R8.hallParts
end

-- Second-season decor: spring_thaw (decor-only, no pay). Maple
-- syrup stall, crocus beds, meltwater channel, blossom arch,
-- puddles with ripple rings, sap buckets. Same cap/toggle rules.
function R7.buildSecond(g)
	local cream = Color3.fromRGB(238, 230, 214)
	local bark = Color3.fromRGB(96, 74, 52)
	local budPink = Color3.fromRGB(232, 168, 190)
	local budWhite = Color3.fromRGB(248, 240, 238)
	local leafGreen = Color3.fromRGB(96, 150, 84)
	local water = Color3.fromRGB(120, 190, 228)
	-- blossom arch over the plaza approach (20, 30)
	for _, sgn in ipairs({ -1, 1 }) do
		local ax = 20 + sgn * 7
		local trunk = box(g, ax, 5.5, 30, 1.1, 11, 1.1, bark,
			Enum.Material.Wood, 0,
			{ shape = Enum.PartType.Cylinder, collide = true,
				name = "SeasonalArchTrunk" })
		for j = 0, 5 do
			local a = j / 6 * math.pi * 2
			blob(g, ax + math.cos(a) * 2.6, 11.6 + (j % 2) * 1.2,
				30 + math.sin(a) * 2.6, 4.6, 3, 4.6,
				j % 2 == 0 and budPink or budWhite, Enum.Material.Grass,
				{ query = false, name = "SeasonalBlossom" })
		end
	end
	for i = 0, 8 do -- arch span blossom blobs, sagging catenary
		local t = i / 8
		blob(g, 13 + t * 14, 13.4 - math.sin(t * math.pi) * 1.6, 30,
			4.6, 3.1, 4.6, i % 2 == 0 and budWhite or budPink,
			Enum.Material.Grass, { query = false, name = "SeasonalBlossom" })
	end
	sign(g, 20, 10.6, 33.4, 15, 3, 0, "SPRING THAW",
		"maple syrup + first crocus", Color3.fromRGB(84, 110, 66),
		Color3.fromRGB(248, 244, 228))
	-- maple syrup stall west of the shop (same pitch as cocoa stall)
	local sx, sz = -62, -60
	for _, off in ipairs({ { -7, -3.5 }, { 7, -3.5 }, { -7, 3.5 }, { 7, 3.5 } }) do
		box(g, sx + off[1], 4.6, sz + off[2], 0.65, 9.2, 0.65, bark,
			Enum.Material.Wood, 0,
			{ name = "SeasonalStallPost", collide = true })
	end
	box(g, sx, 2.1, sz + 2.6, 15, 4.2, 2.6, Color3.fromRGB(110, 80, 54),
		Enum.Material.WoodPlanks, 0,
		{ name = "SeasonalStallCounter", collide = true })
	box(g, sx, 4.45, sz + 2.6, 15.8, 0.5, 3.4, Color3.fromRGB(80, 58, 40),
		Enum.Material.Wood, 0, { name = "SeasonalStallCounterTop" })
	for i = 0, 6 do
		P(g, Vector3.new(2.35, 1.6, 9.6),
			CFrame.new(sx - 7.05 + i * 2.35, 10.3, sz + 0.4)
				* CFrame.Angles(math.rad(-16), math.pi, 0),
			i % 2 == 0 and leafGreen or cream, Enum.Material.Fabric,
			{ name = "SeasonalStallAwning", wedge = true })
	end
	for i = 0, 3 do -- syrup bottles: amber glass + cork + label stripe
		local bx = sx - 5.4 + i * 3.6
		box(g, bx, 5.6, sz + 2.6, 1.1, 1.9, 1.1,
			Color3.fromRGB(196, 120, 40), Enum.Material.Glass, 0,
			{ shape = Enum.PartType.Cylinder, query = false,
				name = "SeasonalSyrupBottle" })
		box(g, bx, 6.75, sz + 2.6, 0.55, 0.5, 0.55,
			Color3.fromRGB(214, 184, 140), Enum.Material.Wood, 0,
			{ shape = Enum.PartType.Cylinder, query = false,
				name = "SeasonalSyrupCork" })
		box(g, bx, 5.5, sz + 3.18, 0.9, 0.8, 0.08, cream,
			Enum.Material.Fabric, 0,
			{ query = false, shadow = false, name = "SeasonalSyrupLabel" })
	end
	for i = 0, 2 do -- sap buckets with lids beside the stall
		local bx = sx + 10.5
		box(g, bx, 1.5, sz - 3 + i * 3.6, 2.4, 3, 2.4,
			Color3.fromRGB(168, 176, 184), Enum.Material.Metal, 0,
			{ shape = Enum.PartType.Cylinder, collide = true,
				name = "SeasonalSapBucket" })
		blob(g, bx, 3.15, sz - 3 + i * 3.6, 2.2, 0.4, 2.2,
			Color3.fromRGB(214, 150, 70), Enum.Material.Glass,
			{ query = false, name = "SeasonalSapTop" })
	end
	sign(g, sx, 12.6, sz + 4.6, 14, 3.2, 0, "MAPLE SYRUP",
		"first run of the season", Color3.fromRGB(120, 76, 36),
		Color3.fromRGB(250, 240, 220))
	-- crocus beds flanking the board path: shoots + cup flowers
	local crocusCols = { Color3.fromRGB(150, 110, 200),
		Color3.fromRGB(240, 200, 70), budWhite }
	local rng8 = Random.new(88001)
	for _, bed in ipairs({ { 2, 44 }, { 38, 44 }, { -14, 18 }, { 54, 18 } }) do
		blob(g, bed[1], 0.45, bed[2], 11, 0.9, 6,
			Color3.fromRGB(92, 72, 52), Enum.Material.Ground,
			{ query = false, name = "SeasonalCrocusBed" })
		for i = 1, 14 do
			local fx = bed[1] + rng8:NextNumber(-4.6, 4.6)
			local fz = bed[2] + rng8:NextNumber(-2.2, 2.2)
			box(g, fx, 1.15, fz, 0.16, 1.1, 0.16, leafGreen,
				Enum.Material.Grass, rng8:NextNumber(0, 180),
				{ query = false, shadow = false, name = "SeasonalShoot" })
			blob(g, fx, 1.95, fz, 1.15, 1.35, 1.15,
				crocusCols[i % 3 + 1], Enum.Material.SmoothPlastic,
				{ query = false, name = "SeasonalCrocus" })
		end
	end
	-- meltwater channel + puddles with ripple rings (visual only)
	for i = 0, 7 do
		local t = i / 7
		local px, pz = -44 + t * 60, 96 - math.sin(t * math.pi) * 6
		local disc = box(g, px, 0.32, pz + ((i % 3) - 1) * 1.3,
			0.14, 8 + (i % 3) * 1.8, 4.6 + (i % 2) * 1.6, water,
			Enum.Material.Glass, 0,
			{ shape = Enum.PartType.Cylinder, transp = 0.3,
				query = false, shadow = false, name = "SeasonalMeltwater" })
		disc.CFrame = disc.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		local ring = box(g, px, 0.42, pz, 0.06, 4.6, 2.8,
			Color3.fromRGB(220, 240, 252), Enum.Material.Glass, 0,
			{ shape = Enum.PartType.Cylinder, transp = 0.45,
				query = false, shadow = false, name = "SeasonalRipple" })
		ring.CFrame = ring.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		if i % 2 == 0 then
			blob(g, px + 4.6, 0.6, pz + 2.6, 2.2, 1.1, 1.8,
				Color3.fromRGB(130, 132, 138), Enum.Material.Slate,
				{ query = false, name = "SeasonalChannelStone" })
		end
	end
	-- budding saplings + rain barrel near the plaza
	for _, sp in ipairs({ { -24, 58 }, { 64, 58 }, { -24, 8 } }) do
		box(g, sp[1], 2.4, sp[2], 0.5, 4.8, 0.5, bark,
			Enum.Material.Wood, 0,
			{ shape = Enum.PartType.Cylinder, collide = true,
				name = "SeasonalSaplingTrunk" })
		for j = 0, 3 do
			local a = j / 4 * math.pi * 2
			blob(g, sp[1] + math.cos(a) * 1.7, 5.6 + (j % 2) * 0.9,
				sp[2] + math.sin(a) * 1.7, 3.2, 2.4, 3.2,
				j % 2 == 0 and leafGreen or budPink, Enum.Material.Grass,
				{ query = false, name = "SeasonalSaplingBud" })
		end
	end
	box(g, 58, 2.2, -52, 3.6, 4.4, 3.6, Color3.fromRGB(96, 120, 140),
		Enum.Material.Metal, 0,
		{ shape = Enum.PartType.Cylinder, collide = true,
			name = "SeasonalRainBarrel" })
	blob(g, 58, 4.5, -52, 3.2, 0.35, 3.2, water, Enum.Material.Glass,
		{ query = false, name = "SeasonalRainTop" })
end

-- Day/night + weather loop. OFF default: lighting stays at the
-- authored winter-afternoon values and nothing moves. ON: clock
-- cycles, ambient/brightness/fog interpolate with a readability
-- floor (never pitch black), existing lamps boost at night (work
-- lights), NPC walkers follow the schedule speed, weather
-- intensity is published as a Workspace attribute for the client
-- visual layer only. No gameplay/economy effect either way.
local function lerpC(a, b, t)
	return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t,
		a.B + (b.B - a.B) * t)
end
function R8.applyLighting()
	local base = R8.baseLighting
	if not R8.dayNightOn() then
		Lighting.ClockTime = base.clock
		Lighting.Brightness = base.brightness
		Lighting.Ambient = base.ambient
		Lighting.OutdoorAmbient = base.outdoor
		Lighting.FogColor = base.fogColor
		Lighting.FogStart = base.fogStart
		Lighting.FogEnd = base.fogEnd
		R8.phase, R8.npcSpeedMult = "day", 1
		for light, b in pairs(R8.lampBase) do
			if light.Parent then light.Brightness = b end
		end
		pcall(function()
			Workspace:SetAttribute("R8Phase", "off")
			Workspace:SetAttribute("R8Clock", base.clock)
		end)
		return
	end
	local clock = R8.clock or base.clock
	-- sun factor: 1 at midday, 0 deep night, smooth shoulders
	local sun = math.clamp(math.sin((clock - 6) / 12 * math.pi), 0, 1)
	sun = sun * sun * (3 - 2 * sun)
	Lighting.ClockTime = clock
	Lighting.Brightness = 0.95 + sun * 1.25
	Lighting.Ambient = lerpC(Color3.fromRGB(74, 86, 116),
		base.ambient, sun)
	Lighting.OutdoorAmbient = lerpC(Color3.fromRGB(66, 78, 108),
		base.outdoor, sun)
	Lighting.FogColor = lerpC(Color3.fromRGB(96, 112, 146),
		base.fogColor, sun)
	Lighting.FogStart = 200 + sun * 60
	Lighting.FogEnd = 560 + sun * 260 -- readability floor at night
	local phase = (clock >= 7 and clock < 17) and "day"
		or (clock >= 17 and clock < 20.5) and "evening"
		or (clock >= 5.5 and clock < 7) and "dawn" or "night"
	R8.phase = phase
	R8.npcSpeedMult = phase == "day" and 1
		or phase == "night" and 0.25 or 0.6
	-- work lights: boost existing PointLights (capped scan)
	local boost = 1 + (1 - sun) * 0.9
	local scanned = 0
	for _, d in ipairs(worldRoot:GetDescendants()) do
		if d.ClassName == "PointLight" then
			scanned += 1
			if scanned > 80 then break end
			if R8.lampBase[d] == nil then R8.lampBase[d] = d.Brightness end
			d.Brightness = R8.lampBase[d] * boost
		end
	end
	pcall(function()
		Workspace:SetAttribute("R8Phase", phase)
		Workspace:SetAttribute("R8Clock", clock)
	end)
end
task.spawn(function()
	R8.clock = (CONFIG.DayNight and CONFIG.DayNight.StartClock)
		or R8.baseLighting.clock
	local wasOn = false
	while true do
		task.wait(1)
		local on = R8.dayNightOn()
		if on then
			local len = math.max(60,
				(CONFIG.DayNight and CONFIG.DayNight.DayLengthSec) or 720)
			R8.clock = ((R8.clock or 12) + 24 / len) % 24
			R8.applyLighting()
		elseif wasOn then
			R8.applyLighting() -- restore authored lighting once
		end
		wasOn = on
		if R8.weatherOn() then
			local t = os.clock()
			R8.weatherIntensity = 0.45
				+ 0.35 * math.sin(t / 47) + 0.2 * math.sin(t / 13.7)
			R8.weatherIntensity = math.clamp(R8.weatherIntensity, 0.1, 1)
		else
			R8.weatherIntensity = 0
		end
		pcall(function()
			Workspace:SetAttribute("R8Weather", R8.weatherIntensity)
		end)
	end
end)

---------------------------------------------------------------- PLAYER DATA
local function defaultData()
	return {
		coins = 60, xp = 0, level = 1, -- crewB starter coins: Steel-Edge Shovel (60) buyable in first minute
		tiers = { shovel = 0, boots = 0, gloves = 0 },
		owned = {},
		salt = 0, saltMax = 60,
		mode = "shovel", load = 0, jobsDone = 0, lastAction = 0,
		soundVol = 0.7, soundMute = false, lastSoundPref = 0,
		reduceFx = false, seenIntro = false, detailLevel = "high",
		a11y = nil, -- r8 accessibility prefs (cleaned on use)
		job = nil, savedJob = nil,
		prestige = 0, prestigeBase = 0,
		contractDay = 0, contractDaily = 0, contractDailyClaimed = false,
		contractWeek = 0, contractWeekly = 0, contractWeeklyClaimed = false,
		crew = {}, -- persisted hires {id, role}, cap CONFIG.WorkerCap
		lastScoop = 0, lastChip = 0, lastSave = 0, lastToast = {},
		loaded = false, sessionLock = nil,
	}
end
toast = function(player, msg)
	R.Toast:FireClient(player, msg)
end
local function toastThrottled(player, key, msg, seconds)
	local d = playerData[player]
	if not d then return end
	local now = os.clock()
	if now - (d.lastToast[key] or -99) < seconds then return end
	d.lastToast[key] = now
	toast(player, msg)
end
local function loadCap(d) return SHOVEL[d.tiers.shovel].cap end
local function baseWalkSpeed(d)
	local frac = math.clamp(d.load / math.max(loadCap(d), 1), 0, 1)
	local relief = BOOTS[d.tiers.boots].relief
	local speed = 16 * (1 - 0.46 * frac * (1 - relief))
	if d.mode == "blower" then speed *= 0.82 end
	return speed
end
local function applyWalkSpeed(player)
	local d = playerData[player]
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not d or not hum then return end
	hum.WalkSpeed = baseWalkSpeed(d)
end
local function nextPrices(d)
	local out = {}
	local function tierPrice(list, cur)
		local nxt = list[cur + 1]
		return nxt and nxt.price or nil
	end
	out.shovel = tierPrice(SHOVEL, d.tiers.shovel)
	out.boots = tierPrice(BOOTS, d.tiers.boots)
	out.gloves = tierPrice(GLOVES, d.tiers.gloves)
	for id, spec in pairs(ONE_TIME) do
		out[id] = (not d.owned[id]) and spec.price or nil
	end
	return out
end
local sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = playerData[player]
	if not d then return end
	local jobs = {}
	for _, def in ipairs(JOBS) do
		jobs[#jobs + 1] = {
			id = def.id, name = def.name, tier = def.tier, pay = def.pay,
			levelReq = def.levelReq, finishPct = def.finishPct or CONFIG.FinishMinPct,
			pos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z },
			savedPct = (d.savedJob and d.savedJob.id == def.id)
				and d.savedJob.pct or nil,
		}
	end
	local jobInfo = nil
	if d.job then
		jobInfo = {
			id = d.job.def.id, name = d.job.def.name, tier = d.job.def.tier,
			pct = math.floor(jobPct(d.job) * 10) / 10,
			finishPct = d.job.def.finishPct or CONFIG.FinishMinPct,
			zones = jobZones(d.job),
			-- sampled uncleared nodes (world = center + local): on-site
			-- trail/marker aim at the nearest, never the job sign
			remaining = (function() local out = {} local stride = math.max(1, math.floor(#d.job.nodes / 160)) for i, n in ipairs(d.job.nodes) do if i % stride == 0 and not n.cleared then out[#out + 1] = { x = d.job.center.X + n.x, y = n.y, z = d.job.center.Z + n.z } end end return out end)(),
			pos = { x = d.job.signPos.X, z = d.job.signPos.Z },
			neatThrows = d.job.neatThrows, throws = d.job.throws,
		}
	end
	R.StateUpdate:FireClient(player, {
		coins = d.coins, xp = math.floor(d.xp), level = d.level, jobsDone = d.jobsDone or 0,
		xpNext = xpForNext(d.level),
		tiers = d.tiers, owned = d.owned, prices = nextPrices(d),
		mode = d.mode, load = math.floor(d.load * 10) / 10, loadCap = loadCap(d), walkSpeed = baseWalkSpeed(d),
		salt = math.floor(d.salt), saltMax = d.saltMax,
		location = d.job and "site" or "hub",
		site = d.job and { slot = d.job.slot, jobId = d.job.def.id } or nil,
		hubPos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z },
		shopPos = { x = CONFIG.ShopPos.X, z = CONFIG.ShopPos.Z },
		jobs = jobs, job = jobInfo,
		truck = R5.stateFor(player),
		coop = R5.coopState(player, d),
		progression = R6.stateFor and R6.stateFor(d) or nil,
		bigQueuePos = bigQueuePos(player),
		bigSitesActive = activeBigCount(),
		maxConcurrentBigSites = CONFIG.MaxConcurrentBigSites,
		shovelName = SHOVEL[d.tiers.shovel].name,
		soundVol = d.soundVol, soundMute = d.soundMute,
		reduceFx = d.reduceFx == true, seenIntro = d.seenIntro == true,
		detailLevel = d.detailLevel == "balanced" and "balanced" or "high",
		a11y = R8.cleanA11y(nil, d.a11y),
		-- dump zones in world coords: client landing-ring colour
		crew = d.crew or {},
		workerDefs = (function()
			local hiredRole = {}
			for _, e in ipairs(d.crew or {}) do hiredRole[e.id] = e.role end
			local out = {}
			for _, def in ipairs(CONFIG.WorkerDefs) do
				out[#out + 1] = { id = def.id, name = def.name, speed = def.speed,
					skill = def.skill, stamina = def.stamina, wage = def.wage,
					role = hiredRole[def.id] or def.role, hired = hiredRole[def.id] ~= nil,
					clearedThisJob = (d.job and d.job.workerCleared and d.job.workerCleared[def.id]) or 0 }
			end
			return out
		end)(),
		dumps = (function()
			if not d.job then return nil end
			local out = {}
			for _, dz in ipairs(d.job.dumps) do
				out[#out + 1] = { cx = d.job.center.X + dz.cx,
					cz = d.job.center.Z + dz.cz, w = dz.w, d = dz.d }
			end
			return out
		end)(),
	})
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
			warn("[state-safety] Snow sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = (function() local ok, rows = pcall(function() local rows = {} for _, def in ipairs(JOBS) do rows[#rows+1] = { id = def.id, name = def.name, tier = def.tier, pay = def.pay, levelReq = def.levelReq, finishPct = def.finishPct, pos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z } } end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), shifts = {}, job = nil, location = "hub", jobsDone = 0,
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
broadcastState = function()
	for player in pairs(playerData) do sendState(player) end
end
local function addXP(player, amount)
	local d = playerData[player]
	if not d then return end
	d.xp = finiteNum(d.xp, 0, 0, 10000) + finiteNum(amount, 0, 0, 1000)
	while d.level < 99 and d.xp >= xpForNext(d.level) do
		d.xp -= xpForNext(d.level)
		d.level += 1
		toast(player, "Level up! You are level " .. d.level .. ".")
	end
end

---------------------------------------------------------------- DATASTORE
local store = nil
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)
local function serialize(d, releasing)
	local saved = nil
	if d.job then
		local cleared = {}
		for idx, node in ipairs(d.job.nodes) do
			if node.cleared then cleared[#cleared + 1] = idx end
		end
		local piles = {}
		for key, pile in pairs(d.job.piles) do
			piles[#piles + 1] = { key = key, x = pile.x, z = pile.z, vol = pile.vol }
		end
		saved = { id = d.job.def.id, cleared = cleared, piles = piles,
			workerCleared = CONFIG.workerClearedSave(d.job.workerCleared),
			pct = math.floor(jobPct(d.job) * 10) / 10,
			total = d.job.total, version = CONFIG.SaveSurfaceVersion }
	elseif d.savedJob then
		saved = d.savedJob
	end
	return {
		coins = d.coins, xp = d.xp, level = d.level, jobsDone = d.jobsDone or 0, tiers = d.tiers,
		owned = d.owned, salt = d.salt, saltMax = d.saltMax,
		soundVol = d.soundVol, soundMute = d.soundMute,
		reduceFx = d.reduceFx == true, seenIntro = d.seenIntro == true,
		detailLevel = d.detailLevel == "balanced" and "balanced" or "high",
		a11y = R8.cleanA11y(nil, d.a11y),
		savedJob = saved,
		crew = CONFIG.cleanCrew(d.crew),
		prestige = d.prestige or 0, prestigeBase = d.prestigeBase or 0,
		contractDay = d.contractDay or 0, contractDaily = d.contractDaily or 0,
		contractDailyClaimed = d.contractDailyClaimed == true,
		contractWeek = d.contractWeek or 0, contractWeekly = d.contractWeekly or 0,
		contractWeeklyClaimed = d.contractWeeklyClaimed == true,
		sessionLock = releasing and nil or d.sessionLock,
	}
end
local function validateSavedJob(raw)
	if type(raw) ~= "table" or not JOB_BY_ID[raw.id] then return nil end
	if raw.version ~= CONFIG.SaveSurfaceVersion then return nil end
	if type(raw.cleared) ~= "table" then return nil end
	local total = math.floor(finiteNum(raw.total, 0, 1, 20000))
	local seen, cleared, scanned = {}, {}, 0
	for _, idx in pairs(raw.cleared) do
		scanned += 1
		if scanned > total * 2 + 100 then return nil end -- corrupt/huge
		local n = finiteNum(idx, -1, -1, total)
		if n >= 1 and n == math.floor(n) and not seen[n] then
			seen[n] = true; cleared[#cleared + 1] = n
		end
	end
	local piles = {}
	if type(raw.piles) == "table" then
		for _, pile in ipairs(raw.piles) do
			if #piles >= 200 then break end
			if type(pile) == "table" then
				piles[#piles + 1] = { key = tostring(pile.key or #piles),
					x = finiteNum(pile.x, 0, -1000, 1000),
					z = finiteNum(pile.z, 0, -1000, 1000),
					vol = finiteNum(pile.vol, 0, 0, 500) }
			end
		end
	end
	-- pct recomputed, never trusted from save
	return { id = raw.id, cleared = cleared, piles = piles, total = total,
		workerCleared = CONFIG.cleanWorkerCleared(raw.workerCleared),
		pct = math.floor(#cleared / total * 1000) / 10,
		version = CONFIG.SaveSurfaceVersion }
end
local function refreshSavedJob(player)
	local d = playerData[player]
	if not d or not d.job then return end
	if d.job.owner ~= player then return end -- co-op partner never overwrites
	d.savedJob = serialize(d, false).savedJob
end
local function loadData(player)
	local d = playerData[player]
	if not store then d.loaded = true return end
	local key = "player_" .. player.UserId
	local ok, data = pcall(function() return store:GetAsync(key) end)
	if not ok then
		-- never wipe: play session-only, do not save over unknown data
		d.loaded = false
		toast(player, "Save data could not load - progress this session will not overwrite it.")
		return
	end
	if type(data) == "table" then
		d.coins = math.floor(finiteNum(data.coins, 0, 0, 1000000))
		d.xp = finiteNum(data.xp, 0, 0, 10000)
		d.level = math.floor(finiteNum(data.level, 1, 1, 99))
		d.jobsDone = math.floor(finiteNum(data.jobsDone, 0, 0, 100000))
		if type(data.tiers) == "table" then
			-- clamp per list: tier 9 in SHOVEL[9] was a nil-index crash
			local tierMax = { shovel = #SHOVEL, boots = #BOOTS, gloves = #GLOVES }
			for k in pairs(d.tiers) do
				d.tiers[k] = math.clamp(math.floor(finiteNum(data.tiers[k], 0, 0, 99)),
					0, tierMax[k] or 0)
			end
		end
		d.owned = type(data.owned) == "table" and data.owned or {}
		d.saltMax = math.clamp(math.floor(finiteNum(data.saltMax, 60, 10, 500)), 10, 500)
		d.salt = finiteNum(data.salt, 0, 0, d.saltMax)
		-- owned must be a clean boolean map (corrupt save hardening)
		local cleanOwned = {}
		for id in pairs(ONE_TIME) do cleanOwned[id] = d.owned[id] == true end
		d.owned = cleanOwned
		d.soundVol = finiteNum(data.soundVol, 0.7, 0, 1)
		d.soundMute = data.soundMute == true
		d.reduceFx = data.reduceFx == true
		d.seenIntro = data.seenIntro == true or d.jobsDone > 0
		d.detailLevel = data.detailLevel == "balanced" and "balanced" or "high"
		d.a11y = R8.cleanA11y(data.a11y, nil)
		d.savedJob = validateSavedJob(data.savedJob)
		d.prestige = math.floor(finiteNum(data.prestige, 0, 0, CONFIG.Prestige.Max))
		d.prestigeBase = math.floor(finiteNum(data.prestigeBase, 0, 0, 100000))
		d.contractDay = math.floor(finiteNum(data.contractDay, 0, 0, 100000))
		d.contractDaily = math.floor(finiteNum(data.contractDaily, 0, 0, 1000))
		d.contractDailyClaimed = data.contractDailyClaimed == true
		d.contractWeek = math.floor(finiteNum(data.contractWeek, 0, 0, 20000))
		d.contractWeekly = math.floor(finiteNum(data.contractWeekly, 0, 0, 1000))
		d.contractWeeklyClaimed = data.contractWeeklyClaimed == true
		d.crew = CONFIG.cleanCrew(data.crew)
	end
	d.sessionLock = tostring(os.time()) .. "_" .. player.UserId
	d.loaded = true
end
local function saveData(player, releasing)
	local d = playerData[player]
	if not d or not store or not d.loaded then return end
	local now = os.clock()
	if not releasing and now - d.lastSave < CONFIG.ProgressSaveMinInterval then
		return
	end
	d.lastSave = now
	local key = "player_" .. player.UserId
	local payload = serialize(d, releasing)
	pcall(function() store:SetAsync(key, payload) end)
end

---------------------------------------------------------------- TOOL VISUALS
local BLADE_COLORS = { Color3.fromRGB(200, 70, 50), Color3.fromRGB(60, 110, 190),
	Color3.fromRGB(240, 170, 40), Color3.fromRGB(70, 160, 90),
	Color3.fromRGB(150, 90, 190) }
local function giveTool(player)
	local d = playerData[player]
	local char = player.Character
	if not d or not char then return end
	local old = char:FindFirstChild("SnowTool")
	if old then old:Destroy() end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		local bo = backpack:FindFirstChild("SnowTool")
		if bo then bo:Destroy() end
	end
	local tool = Instance.new("Tool")
	tool.Name = "SnowTool"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.35, 4.6, 0.35)
	handle.Color = Color3.fromRGB(140, 100, 60)
	handle.Material = Enum.Material.Wood
	handle.CanCollide = false
	handle.Parent = tool
	local function tpart(size, offset, color, material, shape, name)
		local p = Instance.new("Part")
		p.Name = name or "ToolPart"
		p.Size = size
		p.Color = color
		p.Material = material
		if shape then p.Shape = shape end
		p.CanCollide = false
		p.CastShadow = false -- wave 4: held-tool decor
		p.Massless = true
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		p.CFrame = handle.CFrame * CFrame.new(offset)
		p.Parent = tool
		weld.Parent = p
		return p
	end
	if d.mode == "salt" and d.owned.salt then
		handle.Size = Vector3.new(0.35, 3.4, 0.35)
		tpart(Vector3.new(2.2, 1.8, 2.2), Vector3.new(0, -2.4, 0),
			Color3.fromRGB(214, 140, 44), Enum.Material.Metal, nil, "SaltHopper")
		tpart(Vector3.new(2.5, 0.4, 2.5), Vector3.new(0, -3.5, 0),
			Color3.fromRGB(90, 94, 100), Enum.Material.Metal,
			Enum.PartType.Ball, "SaltSpinner")
		-- salt fill level visible
		local fillFrac = math.clamp(d.salt / math.max(d.saltMax, 1), 0, 1)
		tpart(Vector3.new(1.9, 0.3 + fillFrac * 1.2, 1.9),
			Vector3.new(0, -2.9 + fillFrac * 0.6, 0),
			Color3.fromRGB(240, 236, 224), Enum.Material.Sand, nil, "SaltFill")
	elseif d.mode == "blower" and d.owned.blower then
		handle.Size = Vector3.new(0.4, 3.2, 0.4)
		tpart(Vector3.new(3.4, 2.2, 2.6), Vector3.new(0, -2.6, 0.4),
			Color3.fromRGB(196, 60, 48), Enum.Material.Metal, nil, "BlowerBody")
		tpart(Vector3.new(3.8, 1.7, 1.1), Vector3.new(0, -3.4, 1.9),
			Color3.fromRGB(60, 62, 68), Enum.Material.Metal, nil, "BlowerIntake")
		local chute = tpart(Vector3.new(1.1, 2.8, 1.1), Vector3.new(0.9, -0.6, 0.4),
			Color3.fromRGB(40, 42, 48), Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder, "BlowerChute")
		chute.CFrame = chute.CFrame * CFrame.Angles(0, 0, math.rad(-24))
	else
		local tier = d.tiers.shovel
		local bladeW = 2.2 + tier * 0.45
		tpart(Vector3.new(bladeW, 1.9, 0.32), Vector3.new(0, -3.1, 0.25),
			BLADE_COLORS[tier + 1], tier >= 1 and Enum.Material.Metal
				or Enum.Material.SmoothPlastic, nil, "ShovelBlade")
		tpart(Vector3.new(bladeW, 0.35, 0.5), Vector3.new(0, -4.05, 0.3),
			Color3.fromRGB(180, 184, 190), Enum.Material.Metal, nil, "BladeEdge")
		for _, sx in ipairs({ -1, 1 }) do -- blade side walls + ribs (modeled scoop)
			tpart(Vector3.new(0.28, 1.9, 1.15), Vector3.new(sx * (bladeW / 2 - 0.14), -3.1, 0.72), BLADE_COLORS[tier + 1], Enum.Material.Metal, nil, "BladeSideWall")
		end
		for i = -1, 1 do tpart(Vector3.new(0.3, 1.7, 0.22), Vector3.new(i * bladeW * 0.3, -3.1, 0.55), Color3.fromRGB(52, 54, 58), Enum.Material.Metal, nil, "BladeRib") end
		tpart(Vector3.new(0.85, 0.9, 0.85), Vector3.new(0, -2.05, 0.12), Color3.fromRGB(90, 94, 100), Enum.Material.Metal, Enum.PartType.Cylinder, "ShaftCollar")
		-- D-grip
		tpart(Vector3.new(1.3, 0.32, 0.32), Vector3.new(0, 2.45, 0),
			Color3.fromRGB(52, 54, 58), Enum.Material.SmoothPlastic, nil, "DGrip")
		-- snow load visible on the blade, grows with load (always
		-- present so scoop ticks can resize it live, bucketed)
		local frac = math.clamp(d.load / math.max(loadCap(d), 1), 0, 1)
		local loadPart = tpart(Vector3.new(bladeW * 0.92, 0.5 + frac * 1.5, 1),
			Vector3.new(0, -2.8, 0.75), SNOW_C, SNOW_MAT,
			Enum.PartType.Ball, "BladeSnowLoad")
		loadPart.CanQuery = false
		loadPart.Transparency = frac > 0.03 and 0 or 1
		d.bladeBucket = math.floor(frac * 4)
	end
	-- boots/gloves tiers visible on the character (upgrade readability)
	pcall(function()
		for _, old in ipairs(char:GetChildren()) do
			if old.Name == "GearCuff" then old:Destroy() end
		end
		local bootC = ({ Color3.fromRGB(90, 90, 96), Color3.fromRGB(52, 92, 140),
			Color3.fromRGB(196, 60, 52), Color3.fromRGB(240, 170, 40) })[d.tiers.boots + 1]
		local gloveC = ({ Color3.fromRGB(120, 120, 126), Color3.fromRGB(70, 130, 90),
			Color3.fromRGB(240, 120, 40) })[d.tiers.gloves + 1]
		local function cuff(anchorName, size, yOff, color)
			local anchor = char:FindFirstChild(anchorName)
			if not anchor then return end
			local p = Instance.new("Part")
			p.Name = "GearCuff"
			p.Size = size
			p.Color = color
			p.Material = Enum.Material.Fabric
			p.CanCollide = false
			p.CanQuery = false
			p.CastShadow = false -- wave 4: held-tool decor
			p.Massless = true
			p.CFrame = anchor.CFrame * CFrame.new(0, yOff, 0)
			p.Parent = char
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = anchor
			weld.Part1 = p
			weld.Parent = p
		end
		cuff("LeftLowerLeg", Vector3.new(0.95, 0.85, 0.95), -0.55, bootC)
		cuff("RightLowerLeg", Vector3.new(0.95, 0.85, 0.95), -0.55, bootC)
		cuff("LeftHand", Vector3.new(0.72, 0.72, 0.72), 0, gloveC)
		cuff("RightHand", Vector3.new(0.72, 0.72, 0.72), 0, gloveC)
	end)
	-- tool-fix: named tip origin at blade edge / spinner / chute mouth
	local tip = Instance.new("Attachment"); tip.Name = "ToolTip"
	tip.Position = d.mode == "salt" and Vector3.new(0, -3.7, 0)
		or d.mode == "blower" and Vector3.new(1.5, 0.6, 0.4) or Vector3.new(0, -4.25, 0.35)
	tip.Parent = handle
	tool.Parent = char
end

-- Live blade-load readability: resize the welded mound when the load
-- crosses a quarter bucket (no tool rebuild per scoop tick).
local function refreshBladeLoad(player)
	local d = playerData[player]
	local char = player.Character
	if not d or not char then return end
	local frac = math.clamp(d.load / math.max(loadCap(d), 1), 0, 1)
	local bucket = math.floor(frac * 4)
	if bucket == d.bladeBucket then return end
	d.bladeBucket = bucket
	local tool = char:FindFirstChild("SnowTool")
	local part = tool and tool:FindFirstChild("BladeSnowLoad")
	if part then
		local tier = d.tiers.shovel
		part.Size = Vector3.new((2.2 + tier * 0.45) * 0.92,
			0.5 + frac * 1.5, 1)
		part.Transparency = frac > 0.03 and 0 or 1
	end
end

---------------------------------------------------------------- NPC PEOPLE
local SKINS = { Color3.fromRGB(240, 200, 168), Color3.fromRGB(198, 150, 112),
	Color3.fromRGB(140, 98, 70), Color3.fromRGB(104, 70, 48) }
local HAIRS = { Color3.fromRGB(38, 30, 24), Color3.fromRGB(96, 64, 38),
	Color3.fromRGB(196, 158, 96), Color3.fromRGB(150, 60, 40),
	Color3.fromRGB(210, 210, 214) }
local function makePerson(name, x, z, yawDeg, coat, seed, siteJob)
	if #npcs >= CONFIG.MaxNpcs then return nil end -- perf cap
	local r = Random.new(seed)
	local m = model(world, name)
	-- height variety: kids shorter, adults vary (scale whole figure)
	local sc = name == "SkaterKid" and 0.74 or (0.92 + r:NextNumber() * 0.16)
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local skin = SKINS[r:NextInteger(1, #SKINS)]
	local function LP(lx, ly, lz, sx, sy, sz, color, material, shape, pname)
		local p = P(m, Vector3.new(sx * sc, sy * sc, sz * sc),
			base * CFrame.new(lx * sc, ly * sc, lz * sc),
			color, material, { shape = shape, name = pname or "NpcPart" })
		return p
	end
	-- puffy coat torso, scarf, hat with pom, mittens, boots, face
	local accent = COATS[r:NextInteger(1, #COATS)]
	LP(0, 3.6, 0, 2.15, 2.9, 1.35, coat, Enum.Material.Fabric, nil, "Coat")
	LP(0, 2.35, 0, 2.3, 0.7, 1.5, coat, Enum.Material.Fabric, nil, "CoatHem")
	LP(0, 3.7, 0.7, 0.22, 2.5, 0.1, Color3.fromRGB(40, 42, 48),
		Enum.Material.Metal, nil, "CoatZipper")
	for _, by in ipairs({ 4.5, 3.8, 3.1 }) do
		LP(0.42, by, 0.72, 0.24, 0.24, 0.1, Color3.fromRGB(240, 238, 232),
			Enum.Material.SmoothPlastic, Enum.PartType.Ball, "CoatButton")
	end
	for _, px in ipairs({ -0.68, 0.68 }) do
		LP(px, 2.75, 0.7, 0.72, 0.62, 0.12, accent, Enum.Material.Fabric, nil, "CoatPocket")
	end
	local headGroup = {}
	local function HG(...)
		local p = LP(...)
		headGroup[#headGroup + 1] = { part = p, base = p.CFrame }
		return p
	end
	HG(0, 5.35, 0, 1.65, 0.7, 1.65, accent,
		Enum.Material.Fabric, Enum.PartType.Ball, "Scarf")
	HG(0.55, 4.5, 0.72, 0.62, 1.7, 0.3, accent,
		Enum.Material.Fabric, nil, "ScarfTail")
	HG(0.55, 4.05, 0.74, 0.64, 0.22, 0.32, Color3.fromRGB(240, 238, 232),
		Enum.Material.Fabric, nil, "ScarfStripe")
	local head = HG(0, 6.35, 0, 1.45, 1.5, 1.45, skin,
		Enum.Material.SmoothPlastic, Enum.PartType.Ball, "Head")
	for _, ex in ipairs({ -0.34, 0.34 }) do
		HG(ex, 6.48, 0.7, 0.17, 0.24, 0.1, Color3.fromRGB(30, 28, 30),
			Enum.Material.SmoothPlastic, nil, "Eye")
		HG(ex * 1.9, 6.18, 0.66, 0.34, 0.22, 0.1, Color3.fromRGB(238, 150, 140),
			Enum.Material.SmoothPlastic, Enum.PartType.Ball, "Cheek")
	end
	HG(0, 6.28, 0.76, 0.24, 0.34, 0.18, skin, Enum.Material.SmoothPlastic, nil, "Nose")
	HG(0, 5.98, 0.7, 0.44, 0.12, 0.1, Color3.fromRGB(150, 80, 80),
		Enum.Material.SmoothPlastic, nil, "Mouth")
	HG(0, 7.15, 0, 1.8, 0.95, 1.8, coat, Enum.Material.Fabric,
		Enum.PartType.Ball, "Hat")
	HG(0, 6.88, 0, 1.86, 0.34, 1.86, accent, Enum.Material.Fabric,
		Enum.PartType.Ball, "HatBand")
	HG(0, 7.85, 0, 0.75, 0.75, 0.75, Color3.fromRGB(248, 248, 250),
		Enum.Material.Fabric, Enum.PartType.Ball, "HatPom")
	local arms = {}
	for _, sx in ipairs({ -1.35, 1.35 }) do
		local arm = LP(sx, 3.9, 0, 0.72, 2.5, 0.72, coat, Enum.Material.Fabric, nil, "Arm")
		local mitten = LP(sx, 2.45, 0, 0.8, 0.85, 0.8, accent,
			Enum.Material.Fabric, Enum.PartType.Ball, "Mitten")
		arms[#arms + 1] = { arm = arm, armBase = arm.CFrame,
			mitten = mitten, mittenBase = mitten.CFrame, side = sx > 0 and 1 or -1 }
	end
	for _, sx in ipairs({ -0.55, 0.55 }) do
		LP(sx, 1.15, 0, 0.78, 2.3, 0.85, Color3.fromRGB(58, 62, 72),
			Enum.Material.Fabric, nil, "Leg")
		LP(sx, 0.32, 0.22, 0.85, 0.62, 1.5, Color3.fromRGB(44, 38, 34),
			Enum.Material.Leather, nil, "Boot")
	end
	-- round-3 variety: hair peeking under hat, glasses/beard/backpack/
	-- held mug or phone, coat stripe -- seeded so cast stays stable
	local hairC = HAIRS[r:NextInteger(1, #HAIRS)]
	for _, sgn in ipairs({ -1, 1 }) do
		HG(sgn * 0.72, 6.05, -0.1, 0.34, 1.15, 1.05, hairC,
			Enum.Material.SmoothPlastic, Enum.PartType.Ball, "HairSide")
	end
	local roll = r:NextNumber()
	if roll < 0.34 then -- glasses
		HG(0, 6.5, 0.74, 1.24, 0.42, 0.1, Color3.fromRGB(30, 30, 34),
			Enum.Material.Glass, nil, "Glasses")
	elseif roll < 0.58 then -- beard
		HG(0, 5.78, 0.52, 0.95, 0.85, 0.55, hairC,
			Enum.Material.Fabric, Enum.PartType.Ball, "Beard")
	end
	LP(0, 4.62, 0.69, 2.18, 0.34, 0.1, accent,
		Enum.Material.Fabric, nil, "CoatStripe")
	if r:NextNumber() < 0.45 then -- backpack
		LP(0, 3.85, -0.95, 1.55, 2.15, 0.75, accent,
			Enum.Material.Fabric, nil, "Backpack")
		LP(0, 4.55, -1.36, 1.2, 0.7, 0.14,
			Color3.fromRGB(240, 238, 232), Enum.Material.Fabric, nil, "PackFlap")
	end
	local held = nil
	if name == "CocoaFan" or name == "Shopkeeper" then
		held = LP(1.35, 2.05, 0.55, 0.62, 0.72, 0.62,
			Color3.fromRGB(196, 60, 52), Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder, "HeldMug")
	elseif name == "DogWalker" then
		held = LP(-1.35, 2.1, 0.5, 0.55, 1.0, 0.14,
			Color3.fromRGB(28, 30, 36), Enum.Material.Glass, nil, "HeldPhone")
	end
	local legs = {}
	for _, child in ipairs(m:GetChildren()) do
		if child.Name == "Leg" or child.Name == "Boot" then
			legs[#legs + 1] = { part = child, base = child.CFrame }
		end
	end
	-- speech bubble (homeowner reactions / hub flavour), text set by loop
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "NpcBubble"
	bubble.Size = UDim2.new(0, 190, 0, 44)
	bubble.StudsOffset = Vector3.new(0, 3.4, 0)
	bubble.AlwaysOnTop = false
	bubble.MaxDistance = 45
	bubble.Adornee = head
	bubble.Parent = head
	local bubbleLabel = Instance.new("TextLabel")
	bubbleLabel.Size = UDim2.new(1, 0, 1, 0)
	bubbleLabel.BackgroundColor3 = Color3.fromRGB(248, 250, 252)
	bubbleLabel.BackgroundTransparency = 0.12
	bubbleLabel.TextColor3 = Color3.fromRGB(30, 44, 62)
	bubbleLabel.Font = Enum.Font.GothamBold
	bubbleLabel.TextSize = 15
	bubbleLabel.TextWrapped = true
	bubbleLabel.Text = ""
	bubbleLabel.Parent = bubble
	local npc = { model = m, base = base, head = head, headBase = head.CFrame,
		headGroup = headGroup, arms = arms, legs = legs, siteJob = siteJob,
		phase = r:NextNumber() * 10, x = x + OFF.x, z = z + OFF.z,
		name = name, bubble = bubble, bubbleLabel = bubbleLabel,
		root = CFrame.new(OFF.x, 0, OFF.z) * base, scale = sc }
	npc.allParts = {}
	for _, child in ipairs(m:GetChildren()) do
		if child:IsA("BasePart") then
			npc.allParts[#npc.allParts + 1] =
				{ part = child, localCF = npc.root:Inverse() * child.CFrame }
		end
	end
	npcs[#npcs + 1] = npc
	return npc
end
-- hub cast
makePerson("Shopkeeper", 14, -112, 0, COATS[2], 11001) -- inside, behind counter
makePerson("PlowDriver", 68, -44, 130, COATS[4], 11002)
makePerson("SkaterKid", -170, -104, 40, COATS[1], 11003)
local dogWalkerNpc = makePerson("DogWalker", -86, 30, -70, COATS[3], 11004)
makePerson("CocoaFan", -40, 36, -140, COATS[5], 11005) -- by sleds/fort: pair-chatters with SledKid
local kidNpc = makePerson("SledKid", -52, 22, 40, COATS[1], 11006)
-- walkers ping-pong a sidewalk stretch (hub life, perf-capped cast)
if dogWalkerNpc then
	dogWalkerNpc.walk = { ax = -96, az = 30, bx = -96, bz = -88,
		speed = 4.6, t = 0.25, dir = 1 }
end
if kidNpc then
	kidNpc.walk = { ax = -62, az = 24, bx = -30, bz = 44,
		speed = 6.4, t = 0.1, dir = 1 }
end
spawnSiteHomeowner = function(job)
	-- homeowner watches from the porch/entry, bundled up
	local prevWorld = world
	world = job.folder
	setOff(job.center.X, job.center.Z)
	local entryLocal = job.entry - job.center
	makePerson("Homeowner", entryLocal.X + 9, entryLocal.Z - 7, 160,
		COATS[(job.def.seed % #COATS) + 1], job.def.seed + 77, job)
	setOff(0, 0)
	world = prevWorld
end

---------------------------------------------------------------- JOB FLOW
local function teleportPlayer(player, pos, lookPos)
	-- round 5: never teleport a seated driver (exit first, no place)
	if R5.byPlayer[player] then R5.exit(player, false, true) end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return false end
	hrp.CFrame = CFrame.lookAt(pos, lookPos or (pos + Vector3.new(0, 0, -10)))
	hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	return true
end
sendSnowInit = function(player, job)
	local surfaces = {}
	for _, s in ipairs(job.surfaces) do
		surfaces[#surfaces + 1] = {
			cx = job.center.X + s.cx, cy = s.y, cz = job.center.Z + s.cz,
			w = s.w, d = s.d,
			snow = s.snow, deep = s.deep, ridge = s.ridge, ice = s.ice,
		}
	end
	local cleared = {}
	for _, node in ipairs(job.nodes) do
		if node.cleared then
			local s = job.surfaces[node.surf]
			cleared[#cleared + 1] = { node.surf, node.x - s.cx, node.z - s.cz }
		end
	end
	R.SnowInit:FireClient(player, {
		jobId = job.def.id, seed = job.def.seed, surfaces = surfaces,
		cleared = cleared, entryX = job.entry.X, entryZ = job.entry.Z,
		coop = R5.initPayload(job),
	})
end
local function growPile(job, lx, lz, vol, neat)
	-- piles live on a 5-stud grid; each is a cluster of soft mounds that
	-- GROWS with every load thrown there
	local gx, gz = math.floor(lx / 5), math.floor(lz / 5)
	local key = gx .. ":" .. gz
	local pile = job.piles[key]
	if not pile then
		pile = { x = lx, z = lz, vol = 0, parts = {} }
		job.piles[key] = pile
	end
	pile.vol += vol
	local prevWorld = world
	world = job.pileFolder
	setOff(job.center.X, job.center.Z)
	-- rebuild mound cluster sized by volume (capped part count)
	for _, p in ipairs(pile.parts) do p:Destroy() end
	pile.parts = {}
	local r = Random.new(gx * 131 + gz * 17 + 5)
	local baseR = math.min(7.5, 1.6 + math.sqrt(pile.vol) * 0.85)
	local height = math.min(5.2, 0.7 + pile.vol * 0.055)
	local n = neat and 5 or 7
	for i = 0, n - 1 do
		local a = (i / n) * math.pi * 2 + r:NextNumber() * 0.6
		local rr = (i == 0) and 0 or baseR * (0.45 + r:NextNumber() * 0.3)
		local s = baseR * (i == 0 and 1.5 or 1.0)
		local p = blob(world, pile.x + math.cos(a) * rr,
			height * (i == 0 and 0.52 or 0.34), pile.z + math.sin(a) * rr,
			s, height * (i == 0 and 1.05 or 0.68), s * 0.92,
			r:NextNumber() < 0.18 and SNOW_SHADOW_C or SNOW_C, SNOW_MAT,
			{ query = false, yaw = r:NextNumber() * 180, name = "GrownPile" })
		pile.parts[#pile.parts + 1] = p
	end
	setOff(0, 0)
	world = prevWorld
	return pile
end
R5.onJoin = function(player, job)
	local d = playerData[player]
	d.job = job
	d.load = 0
	teleportPlayer(player, job.entry + Vector3.new(4, 0, 0),
		job.lookPos or job.signPos)
	sendSnowInit(player, job)
	applyWalkSpeed(player)
	giveTool(player)
	toast(player, "Joined " .. job.owner.Name .. "'s co-op job -- shared snow, equal pay split, owner finishes.")
	toast(job.owner, player.Name .. " joined your co-op job.")
	sendState(player)
end
---------------------------------------------------------------- ROUND 6 PROGRESSION
-- Prestige (soft rebirth: keep coins/gear, +2% pay per level, cap 5,
-- needs 100 jobs since last prestige), daily/weekly contracts
-- (auto-pay once, persisted claim flags), seasonal event framework
-- (OFF default; Workspace attribute SeasonalEvent="<name>" or CONFIG).
-- Economy: daily 2 jobs and weekly 12 jobs rewards are <1 quick job /
-- ~2-3 quick jobs -- retention, not a pay lane. See economy_sim.py.
R6.dayNum = function() return math.floor(os.time() / 86400) end
R6.weekNum = function() return math.floor(R6.dayNum() / 7) end
R6.seasonalActive = function()
	-- round 7: R7 owns the whitelist + decor toggle (defined after
	-- the hub build, before this assignment runs at chunk load).
	return R7.seasonalName()
end
R6.payMult = function(d)
	local m = 1 + (d.prestige or 0) * (CONFIG.Prestige.PayBonusPer or 0)
	local sev = R6.seasonalActive()
	if sev and R7.payEvents[sev] then m *= (CONFIG.Seasonal.PayMult or 1) end
	return m
end
R6.prestigeReady = function(d)
	return CONFIG.Prestige.Enabled and (d.prestige or 0) < CONFIG.Prestige.Max
		and (d.jobsDone or 0) - (d.prestigeBase or 0) >= CONFIG.Prestige.RequiredJobs
end
R6.stateFor = function(d)
	local today, week = R6.dayNum(), R6.weekNum()
	local daily = (d.contractDay == today) and (d.contractDaily or 0) or 0
	local weekly = (d.contractWeek == week) and (d.contractWeekly or 0) or 0
	return {
		prestige = d.prestige or 0, prestigeMax = CONFIG.Prestige.Max,
		prestigeReady = R6.prestigeReady(d),
		jobsToPrestige = math.max(0, CONFIG.Prestige.RequiredJobs
			- ((d.jobsDone or 0) - (d.prestigeBase or 0))),
		payMult = math.floor(R6.payMult(d) * 1000 + 0.5) / 1000,
		seasonal = R6.seasonalActive() or false,
		seasonalDecor = R7.parts or 0,
		seasonalDecorCap = CONFIG.Seasonal.DecorCap or 300,
		r8 = R8.stateFor(d),
		contract = CONFIG.Contracts.Enabled and {
			dailyDone = daily, dailyGoal = CONFIG.Contracts.DailyGoal,
			dailyReward = CONFIG.Contracts.DailyReward,
			dailyClaimed = d.contractDay == today and d.contractDailyClaimed == true,
			weeklyDone = weekly, weeklyGoal = CONFIG.Contracts.WeeklyGoal,
			weeklyReward = CONFIG.Contracts.WeeklyReward,
			weeklyClaimed = d.contractWeek == week and d.contractWeeklyClaimed == true,
		} or nil,
	}
end
R6.contractTick = function(player)
	local d = playerData[player]
	if not d or not CONFIG.Contracts.Enabled then return end
	local today, week = R6.dayNum(), R6.weekNum()
	if d.contractDay ~= today then
		d.contractDay, d.contractDaily, d.contractDailyClaimed = today, 0, false
	end
	if d.contractWeek ~= week then
		d.contractWeek, d.contractWeekly, d.contractWeeklyClaimed = week, 0, false
	end
	d.contractDaily = (d.contractDaily or 0) + 1
	d.contractWeekly = (d.contractWeekly or 0) + 1
	if d.contractDaily >= CONFIG.Contracts.DailyGoal
		and not d.contractDailyClaimed then
		d.contractDailyClaimed = true
		d.coins += CONFIG.Contracts.DailyReward
		toast(player, string.format("Daily contract done (%d jobs): +%d coins.",
			CONFIG.Contracts.DailyGoal, CONFIG.Contracts.DailyReward))
	end
	if d.contractWeekly >= CONFIG.Contracts.WeeklyGoal
		and not d.contractWeeklyClaimed then
		d.contractWeeklyClaimed = true
		d.coins += CONFIG.Contracts.WeeklyReward
		toast(player, string.format("Weekly contract done (%d jobs): +%d coins.",
			CONFIG.Contracts.WeeklyGoal, CONFIG.Contracts.WeeklyReward))
	end
end
R.PrestigeRequest.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastPrestige or 0) < 0.8 then return end
	d.lastPrestige = os.clock()
	if not CONFIG.Prestige.Enabled then
		toast(player, "Prestige is not enabled on this server yet.")
		return
	end
	if (d.prestige or 0) >= CONFIG.Prestige.Max then
		toast(player, "Max prestige reached -- legend status is permanent.")
		return
	end
	if not R6.prestigeReady(d) then
		toast(player, string.format(
			"Prestige needs %d jobs since your last prestige (%d to go).",
			CONFIG.Prestige.RequiredJobs,
			math.max(0, CONFIG.Prestige.RequiredJobs
				- ((d.jobsDone or 0) - (d.prestigeBase or 0)))))
		return
	end
	-- two-step confirm: first click arms, second within 10s confirms
	if os.clock() - (d.prestigeArmAt or -99) > 10 then
		d.prestigeArmAt = os.clock()
		toast(player, string.format(
			"Prestige to level %d? You KEEP coins and gear, gain +%d%% pay forever and +%d coins. Click PRESTIGE again to confirm.",
			(d.prestige or 0) + 1,
			math.floor(CONFIG.Prestige.PayBonusPer * 100 + 0.5),
			CONFIG.Prestige.CoinBonus * ((d.prestige or 0) + 1)))
		return
	end
	d.prestigeArmAt = nil
	d.prestige = (d.prestige or 0) + 1
	d.prestigeBase = d.jobsDone or 0
	local bonus = CONFIG.Prestige.CoinBonus * d.prestige
	d.coins += bonus
	toast(player, string.format(
		"PRESTIGE %d! +%d coins, pay is now +%d%% forever. Next prestige in %d jobs.",
			d.prestige, bonus,
			math.floor(d.prestige * CONFIG.Prestige.PayBonusPer * 100 + 0.5),
			CONFIG.Prestige.RequiredJobs))
	saveData(player, false)
	sendState(player)
end)

local function finishJob(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastFinish or 0) < 0.3 then return end
	d.lastFinish = os.clock()
	if not d.job then
		toastThrottled(player, "nojob", "No active job - open TAKE A JOB to pick one.", 3)
		return
	end
	local job = d.job
	if job.members and job.owner ~= player then
		toast(player, "Only the job owner can finish -- ask " .. job.owner.Name .. " (pay splits equally).")
		return
	end
	local pct = jobPct(job)
	local need = job.def.finishPct or CONFIG.FinishMinPct
	if pct < need then
		toast(player, string.format("Not yet - %.1f%% clear, need %d%% to finish.",
			pct, need))
		return
	end
	local pay = math.floor(job.def.pay * pct / 100)
	local tip = 0
	if pct >= 95 then tip = math.floor(job.def.pay * 0.18)
	elseif pct >= 85 then tip = math.floor(job.def.pay * 0.1) end
	local neatBonus = job.neatThrows * 6
	local bonus = 0
	if pct >= CONFIG.BonusAtPct
		and zonePct(job, "Extras") >= CONFIG.BonusExtrasPct then
		bonus = math.floor(pay * (CONFIG.BonusPayMult - 1))
	end
	local streakBonus = job.streakBonus or 0
	local total = math.floor((pay + tip + neatBonus + bonus + streakBonus)
		* R6.payMult(d)) -- prestige/seasonal
	local members = R5.membersOf(job)
	local share = math.floor(total / #members)
	local ownerShare = total - share * (#members - 1)
	R5.flush(job)
	d.jobsDone = (d.jobsDone or 0) + 1
	R6.contractTick(player)
	local wageDue, wageNames = CONFIG.crewWageDue(d, job, ownerShare)
	ownerShare -= wageDue
	d.coins += ownerShare
	addXP(player, 26 + pct * 0.55)
	d.job = nil
	d.savedJob = nil
	d.load = 0
	R.SnowClear:FireClient(player)
	teardownInstance(job)
	teleportPlayer(player, HUB_SPAWN, HUB_SPAWN + Vector3.new(0, 0, -10))
	applyWalkSpeed(player)
	giveTool(player)
	toast(player, string.format("Job done: %.1f%% clear. Paid %d coins%s%s%s%s%s.",
		pct, ownerShare,
		tip > 0 and (" (tip " .. tip .. ")") or "",
		neatBonus > 0 and (" (neat piles +" .. neatBonus .. ")") or "",
		streakBonus > 0 and (" (neat streaks +" .. streakBonus .. ")") or "",
		bonus > 0 and (" (extras bonus +" .. bonus .. ")") or "",
		wageDue > 0 and string.format(" Crew wages -%d (%s).", wageDue,
			table.concat(wageNames, ", ")) or ""))
	for _, member in ipairs(members) do
		if member ~= player and playerData[member] then
			local md = playerData[member]
			md.jobsDone = (md.jobsDone or 0) + 1
			R6.contractTick(member)
			md.coins += share
			addXP(member, 26 + pct * 0.55)
			md.job = nil
			md.load = 0
			if md.savedJob and md.savedJob.id == job.def.id then md.savedJob = nil end
			R.SnowClear:FireClient(member)
			teleportPlayer(member, HUB_SPAWN, HUB_SPAWN + Vector3.new(0, 0, -10))
			applyWalkSpeed(member)
			giveTool(member)
			toast(member, string.format("Co-op job done: %.1f%% clear. Your equal share: %d coins.", pct, share))
			saveData(member, false)
			sendState(member)
		end
	end
	-- Round 4 late game: ranks continue past Legend with a one-time
	-- coin bonus (jobsDone already persisted; no schema change).
	local rankInfo = ({ [1] = { "Crew", 50 }, [3] = { "Regular", 100 },
		[6] = { "Pro", 200 }, [10] = { "Veteran", 350 },
		[16] = { "Foreman", 600 }, [25] = { "Snow Legend", 1000 },
		[40] = { "Blizzard", 1750 }, [60] = { "Aurora", 3000 },
		[100] = { "Eternal Winter", 6000 } })[d.jobsDone]
	if rankInfo then
		d.coins += rankInfo[2]
		task.delay(1.2, function()
			if playerData[player] == d then
				toast(player, string.format("RANK UP: %s! +%d bonus coins. Crew ranks live in WORKERS.",
					rankInfo[1], rankInfo[2]))
			end
		end)
	end
	if d.jobsDone == 1 then
		task.delay(1.2, function()
			if playerData[player] == d then
				toast(player, "First job banked! SHOP (hold E at the Winter Outfitter) - gloves/boots are next.")
			end
		end)
	end
	saveData(player, false)
	sendState(player)
end
leaveJobFn = function(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastLeave or 0) < 0.3 then return end
	d.lastLeave = os.clock()
	if not d.job then
		toastThrottled(player, "nojob2", "You are already at the hub - TAKE A JOB to take the next one.", 3)
		return
	end
	local job = d.job
	local detach = R5.detach(player, job)
	if detach then
		-- partner leaves: site stays; owner leaves: partner promoted
		if detach == "promoted" and d.savedJob
			and d.savedJob.id == job.def.id then d.savedJob = nil end
		d.job = nil
		d.load = 0
		R.SnowClear:FireClient(player)
		teleportPlayer(player, HUB_SPAWN, HUB_SPAWN + Vector3.new(0, 0, -10))
		applyWalkSpeed(player)
		giveTool(player)
		toast(player, detach == "promoted"
			and "Back at the hub. Your partner now owns the job and its progress."
			or "Back at the hub. The job continues with its owner.")
		saveData(player, false)
		sendState(player)
		if broadcastState then broadcastState() end
		return
	end
	refreshSavedJob(player)
	d.job = nil
	d.load = 0
	R.SnowClear:FireClient(player)
	teardownInstance(job)
	teleportPlayer(player, HUB_SPAWN, HUB_SPAWN + Vector3.new(0, 0, -10))
	applyWalkSpeed(player)
	giveTool(player)
	toast(player, "Back at the hub. Progress saved - resume any time.")
	saveData(player, false)
	sendState(player)
end
local function takeJob(player, jobId, fromQueue)
	if R5.byPlayer[player] then
		toast(player, "The plow is a parked display.")
		return
	end
	local d = playerData[player]
	local def = JOB_BY_ID[jobId]
	if not d then return end
	if not fromQueue and os.clock() - (d.lastTake or 0) < 0.45 then return end -- spam guard
	d.lastTake = os.clock()
	if not def then
		toastThrottled(player, "badjob", "That job is not available any more - reopen TAKE A JOB.", 3)
		return
	end
	if d.job then
		toastThrottled(player, "hasjob", "Finish or RETURN TO HUB (H) first - progress saves.", 3)
		return
	end
	if d.level < def.levelReq then
		toast(player, def.name .. " needs level " .. def.levelReq .. ".")
		return
	end
	-- Wave 4 cap: BIG queues at the cap, QUICK always goes through
	-- (and taking a QUICK job leaves the BIG queue).
	if def.tier == "big" and not fromQueue
		and activeBigCount() >= CONFIG.MaxConcurrentBigSites then
		local pos = bigQueuePos(player)
		if pos then
			bigQueue[pos].jobId = jobId -- switch queued job, keep place
		else
			bigQueue[#bigQueue + 1] = { player = player, jobId = jobId }
			pos = #bigQueue
		end
		toast(player, string.format(
			"All %d BIG sites are busy - you are #%d in line for %s. "
				.. "You will travel automatically when one opens. "
				.. "QUICK jobs are open right now (taking one leaves the line).",
			CONFIG.MaxConcurrentBigSites, pos, def.name))
		sendState(player)
		return
	end
	dequeueBig(player)
	local slot = allocSlot()
	if not slot then
		toast(player, "All job sites are busy right now - try again in a moment.")
		return
	end
	-- Guarded build: a builder error must not leak the slot, orphan
	-- the folder, corrupt world/OFF for every later build, or leave
	-- the player staring at the hub with no explanation.
	local prevWorld, prevOwner = world, currentSiteOwner
	local saltBefore = #saltBins
	local okBuild, job = pcall(buildSiteInstance, player, def, slot)
	if not okBuild or type(job) ~= "table" or not job.folder
		or not job.folder.Parent or #job.folder:GetDescendants() < 50
		or (job.total or 0) <= 0 or #(job.surfaces or {}) == 0 then
		world, currentSiteOwner = prevWorld, prevOwner
		setOff(0, 0)
		slotUsed[slot] = nil
		for i = #saltBins, saltBefore + 1, -1 do table.remove(saltBins, i) end
		for i = #activeInstances, 1, -1 do
			if activeInstances[i].slot == slot then
				if activeInstances[i].folder then activeInstances[i].folder:Destroy() end
				table.remove(activeInstances, i)
			end
		end
		local orphan = worldRoot:FindFirstChild(
			"Site_" .. def.id .. "_" .. tostring(player.UserId))
		if orphan then orphan:Destroy() end
		toast(player, "That job site failed to build - you are still at the hub, "
			.. "nothing was charged. Try taking the job again.")
		sendState(player)
		return
	end
	d.job = job
	d.load = 0
	-- resume exact progress
	local resumed = false
	if d.savedJob and d.savedJob.id == def.id
		and d.savedJob.total == job.total then
		for _, idx in ipairs(d.savedJob.cleared) do
			local node = job.nodes[idx]
			if node and not node.cleared then
				node.cleared = true
				node.hp = 0
				job.clearedCount += 1
				job.zoneTotals[node.zone].cleared += 1
			end
		end
		if type(d.savedJob.piles) == "table" then
			for _, p in ipairs(d.savedJob.piles) do
				growPile(job, p.x, p.z, p.vol, true)
			end
		end
		resumed = job.clearedCount > 0
		-- wage debt rides the saved progress (fire/leave-proof)
		job.workerCleared = CONFIG.cleanWorkerCleared(d.savedJob.workerCleared)
	end
	local arrived = teleportPlayer(player, job.entry, job.lookPos or job.signPos)
	sendSnowInit(player, job)
	if not arrived then
		toast(player, "Your site is built but your character was not ready to "
			.. "travel - respawn, then RETURN TO HUB and retake the job.")
	end
	applyWalkSpeed(player)
	giveTool(player)
	toast(player, resumed
		and string.format("Resumed %s at %.1f%%. Snowfall %s.",
			def.name, jobPct(job),
			def.tier == "big" and "is re-covering slowly" or "holds off")
		or (def.name .. ": hold to scoop-drag, release to throw. "
			.. "Dump zones pay neat-pile bonuses."))
	sendState(player)
end
takeJobFn = takeJob
R.TakeJob.OnServerEvent:Connect(function(player, jobId)
	local d = playerData[player]
	if d and not d.seenIntro then d.seenIntro = true end
	if type(jobId) == "string" then takeJob(player, jobId) end
end)
R.FinishJob.OnServerEvent:Connect(function(player) finishJob(player) end)
R.LeaveJob.OnServerEvent:Connect(function(player) leaveJobFn(player) end)

---------------------------------------------------------------- CORE VERB
local function clearNode(player, job, idx)
	local node = job.nodes[idx]
	if node.cleared then return 0 end
	node.cleared = true
	node.hp = 0
	job.clearedCount += 1
	job.zoneTotals[node.zone].cleared += 1
	addXP(player, SNOW_TYPES[node.kind].xp)
	return SNOW_TYPES[node.kind].load
end
local function strokeToClient(player, job, lx, lz, radius, strength, kind)
	local wx, wz = job.center.X + lx, job.center.Z + lz
	-- co-op: identical quantized entry to every member (incl. sender)
	if R5.emitStroke(job, { 0, wx, wz, radius, strength, kind or "erase" }) then
		return
	end
	R.SnowStroke:FireClient(player, {
		x = wx, z = wz,
		radius = radius, strength = strength, kind = kind or "erase",
	})
end
local function damageNodes(player, job, lx, lz, radius, dps, effByKind, loadGain)
	-- returns load gained from fully cleared nodes
	local gained = 0
	for _, idx in ipairs(nodesNear(job, lx, lz, radius)) do
		local node = job.nodes[idx]
		if not node.cleared then
			local dx, dz = node.x - lx, node.z - lz
			local dist = math.sqrt(dx * dx + dz * dz)
			local fall = math.clamp(1.15 - dist / radius, 0.15, 1)
			local eff = effByKind[node.kind] or 1
			node.hp -= dps * eff * fall
			if node.hp <= 0 then
				gained += clearNode(player, job, idx) * (loadGain or 1)
			end
		end
	end
	return gained
end
-- CREW RUNTIME (scoped: chunk local-register budget). Server-owned
-- models for every hired worker: at the hub they wait by you in
-- formation; on a job site each walks to its own uncleared snow and
-- visibly scoop-lift-tosses, really clearing nodes (mask stroke +
-- percent + saved progress). Roles change what they are good at.
-- They stop at 92% so the player lands the finish/tip, rest when
-- stamina runs out, and only work while the owner is on site.
;(function()
	local EFF = {
		Shoveler = { radius = 1.7, eff = { snow = 1, deep = 0.75, ridge = 0.55, ice = 0.25 } },
		Salter = { radius = 2.0, eff = { snow = 0.55, deep = 0.35, ridge = 0.15, ice = 1.6 } },
		Blower = { radius = 2.6, eff = { snow = 0.9, deep = 0.7, ridge = 0.3, ice = 0.12 } },
		["Plow Hand"] = { radius = 1.6, eff = { snow = 0.85, deep = 1.1, ridge = 1.4, ice = 0.5 } },
	}
	local COAT = { Color3.fromRGB(232, 96, 40), Color3.fromRGB(40, 170, 200),
		Color3.fromRGB(120, 200, 70), Color3.fromRGB(240, 190, 50),
		Color3.fromRGB(190, 90, 220), Color3.fromRGB(240, 90, 120),
		Color3.fromRGB(70, 110, 240), Color3.fromRGB(90, 200, 170) }
	local live = {} -- player -> { [id] = worker }
	local function buildModel(player, entry)
		local def = CONFIG.WorkerDefs[entry.id]
		local model = Instance.new("Model")
		model.Name = "Crew_" .. tostring(player.UserId) .. "_" .. def.id
		model.Parent = worldRoot
		local coat = COAT[def.id]
		local parts = {}
		local function limb(name, sx, sy, sz, ox, oy, oz, c, mat, shape)
			local p = Instance.new("Part")
			p.Name = name; p.Size = Vector3.new(sx, sy, sz); p.Color = c
			p.Material = mat or Enum.Material.Fabric
			if shape then p.Shape = shape end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false
			p:SetAttribute("ox", ox); p:SetAttribute("oy", oy); p:SetAttribute("oz", oz)
			p.Parent = model; parts[name] = p; return p
		end
		limb("legL", 0.55, 1.4, 0.55, -0.35, 0.7, 0, Color3.fromRGB(44, 52, 88))
		limb("legR", 0.55, 1.4, 0.55, 0.35, 0.7, 0, Color3.fromRGB(44, 52, 88))
		limb("bootL", 0.62, 0.35, 0.95, -0.35, 0.18, -0.12, Color3.fromRGB(38, 34, 40), Enum.Material.Rubber)
		limb("bootR", 0.62, 0.35, 0.95, 0.35, 0.18, -0.12, Color3.fromRGB(38, 34, 40), Enum.Material.Rubber)
		limb("torso", 1.55, 1.55, 0.85, 0, 2.15, 0, coat)
		limb("stripe", 1.6, 0.28, 0.9, 0, 1.75, 0, Color3.fromRGB(250, 248, 240), Enum.Material.SmoothPlastic)
		limb("armL", 0.45, 1.35, 0.45, -1.02, 2.1, 0, coat)
		limb("armR", 0.45, 1.35, 0.45, 1.02, 2.1, 0, coat)
		limb("head", 0.95, 0.95, 0.95, 0, 3.45, 0, Color3.fromRGB(255, 205, 160), Enum.Material.SmoothPlastic)
		limb("cap", 1.08, 0.34, 1.08, 0, 4.05, 0, coat, Enum.Material.Fabric)
		limb("scarf", 1.05, 0.34, 1.0, 0, 2.92, 0, Color3.fromRGB(250, 240, 210))
		-- modelled shovel: shaft, D-grip, blade, snow load (toss hides it)
		limb("toolHandle", 0.16, 0.16, 2.6, 1.0, 1.7, -1.1, Color3.fromRGB(150, 104, 58), Enum.Material.Wood)
		limb("toolGrip", 0.55, 0.16, 0.16, 1.0, 2.15, 0.15, Color3.fromRGB(40, 44, 52), Enum.Material.SmoothPlastic)
		limb("toolBlade", 1.1, 0.14, 0.95, 1.0, 1.02, -2.55, coat, Enum.Material.Metal)
		limb("toolSnow", 0.85, 0.42, 0.72, 1.0, 1.28, -2.55, SNOW_C, SNOW_MAT, Enum.PartType.Ball)
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(190, 30); bb.StudsOffset = Vector3.new(0, 2.7, 0)
		bb.MaxDistance = 30 -- dialogue-overlap: near-only, single-line plate; bb.Parent = parts.head
		local tag = Instance.new("TextLabel")
		tag.Size = UDim2.fromScale(1, 1); tag.BackgroundColor3 = Color3.fromRGB(24, 70, 110)
		tag.BackgroundTransparency = 0.12; tag.Font = Enum.Font.GothamBlack
		tag.TextSize = 15; tag.TextColor3 = Color3.fromRGB(255, 255, 255)
		tag.TextStrokeTransparency = 0.4; tag.Parent = bb
		local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = tag
		return { def = def, entry = entry, model = model, parts = parts, tag = tag,
			pos = nil, targetIdx = nil, nextCycle = 0, workUntil = 0, restUntil = 0,
			phase = def.id * 1.37, cycles = 0 }
	end
	local function syncCrew(player)
		local d = playerData[player]
		live[player] = live[player] or {}
		local want = {}
		if d then for _, e in ipairs(d.crew or {}) do want[e.id] = e end end
		for id, w in pairs(live[player]) do
			if not want[id] then w.model:Destroy(); live[player][id] = nil end
		end
		for id, e in pairs(want) do
			local w = live[player][id]
			if not w then w = buildModel(player, e); live[player][id] = w end
			w.entry = e
		end
	end
	R.WorkerAction.OnServerEvent:Connect(function(player, action, id)
		local d = playerData[player]
		if not d or type(action) ~= "string" then return end
		if os.clock() - (d.lastWorkerAction or 0) < 0.3 then return end
		d.lastWorkerAction = os.clock()
		id = math.floor(tonumber(id) or 0)
		local def = CONFIG.WorkerDefs[id]
		if not def or def.id ~= id then return end
		d.crew = CONFIG.cleanCrew(d.crew)
		local at = nil
		for i, e in ipairs(d.crew) do if e.id == id then at = i end end
		if action == "hire" then
			if at then toast(player, def.name .. " is already on your crew.") return end
			if #d.crew >= CONFIG.WorkerCap then
				toast(player, "Crew full (" .. CONFIG.WorkerCap .. ") - fire someone first.") return
			end
			d.crew[#d.crew + 1] = { id = id, role = def.role }
			toast(player, string.format("Hired %s (%s). Wage $%d per QUICK job, $%d per BIG - only if they clear snow, paid at finish (crew total capped at 35%% of your pay).",
				def.name, def.role, def.wage, def.wage * 6))
		elseif action == "fire" then
			if not at then return end
			table.remove(d.crew, at)
			toast(player, "Fired " .. def.name .. " - slot open in WORKERS (left rail).")
		elseif action == "assign" then
			if not at then
				toast(player, "Hire " .. def.name .. " first, then ASSIGN changes their role.") return
			end
			local idx = 1
			for i, r in ipairs(CONFIG.WorkerRoles) do
				if r == d.crew[at].role then idx = i end
			end
			d.crew[at].role = CONFIG.WorkerRoles[idx % #CONFIG.WorkerRoles + 1]
			toast(player, def.name .. " is now your " .. d.crew[at].role .. ".")
		else return end
		syncCrew(player); d.lastSave = 0; saveData(player, false); sendState(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		if live[player] then
			for _, w in pairs(live[player]) do w.model:Destroy() end
			live[player] = nil
		end
	end)
	local function pose(w, base, yaw, scoop, toss, walkBob)
		local face = CFrame.new(base) * CFrame.Angles(0, yaw, 0)
		for name, part in pairs(w.parts) do
			local o = Vector3.new(part:GetAttribute("ox"), part:GetAttribute("oy"),
				part:GetAttribute("oz"))
			if name == "armR" or name == "armL" or string.sub(name, 1, 4) == "tool" then
				o = o + Vector3.new(-toss * 0.7, -scoop * 0.55 + toss * 0.7, -scoop * 0.85)
			elseif name == "torso" or name == "head" or name == "cap" or name == "scarf" or name == "stripe" then
				o = o + Vector3.new(0, -scoop * 0.2, -scoop * 0.24)
			elseif name == "legL" or name == "bootL" then
				o = o + Vector3.new(0, walkBob, walkBob * 1.6)
			elseif name == "legR" or name == "bootR" then
				o = o + Vector3.new(0, -walkBob, -walkBob * 1.6)
			end
			part.CFrame = face * CFrame.new(o)
			if name == "toolSnow" then part.Transparency = toss > 0.55 and 1 or 0 end
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.15)
			local now = os.clock()
			for player, d in pairs(playerData) do
				syncCrew(player)
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local slot = 0
				for _, w in pairs(live[player] or {}) do
					slot += 1
					local job = d.job
					local onSite = job ~= nil and hrp ~= nil and hum ~= nil and hum.Health > 0
						and (hrp.Position - job.center).Magnitude < 400
					local role = w.entry.role
					local resting = now < w.restUntil
					local dest, yaw, scoop, toss = nil, 0, 0, 0
					if onSite and not resting and jobPct(job) < 92 then
						-- pick/keep own uncleared node (spread by slot)
						local node = w.targetIdx and job.nodes[w.targetIdx]
						if not node or node.cleared then
							local from = w.pos or hrp.Position
							local best, bestScore = nil, nil
							for idx, n in ipairs(job.nodes) do
								if not n.cleared and idx % 3 == (slot - 1) % 3 then
									local dx = job.center.X + n.x - from.X
									local dz = job.center.Z + n.z - from.Z
									local score = dx * dx + dz * dz
									if not bestScore or score < bestScore then
										best, bestScore = idx, score
									end
								end
							end
							w.targetIdx = best
							node = best and job.nodes[best]
						end
						if node then
							dest = Vector3.new(job.center.X + node.x, 0.2,
								job.center.Z + node.z + 2.2)
							yaw = math.atan2(-(node.x - (dest.X - job.center.X)),
								-(node.z - (dest.Z - job.center.Z)))
							local cyc = ((now * (0.42 + w.def.speed * 0.045)) + w.phase) % 1
							scoop = cyc < 0.5 and math.sin(cyc / 0.5 * math.pi) or 0
							toss = cyc >= 0.5 and math.sin((cyc - 0.5) / 0.5 * math.pi) or 0
							if w.pos and (dest - w.pos).Magnitude < 3.2
								and now >= w.nextCycle then
								w.nextCycle = now + 3.4 - w.def.speed * 0.28
								if w.workUntil == 0 then
									w.workUntil = now + 40 + w.def.stamina * 16
								elseif now > w.workUntil then
									w.workUntil = 0; w.restUntil = now + 12
								end
								local spec = EFF[role] or EFF.Shoveler
								local before = job.clearedCount
								damageNodes(player, job, node.x, node.z, spec.radius,
									9 + w.def.skill * 2.2, spec.eff, 0)
								local gained = job.clearedCount - before
								if gained > 0 then
									job.workerCleared = job.workerCleared or {}
									job.workerCleared[w.def.id] =
										(job.workerCleared[w.def.id] or 0) + gained
									refreshSavedJob(player)
								end
								strokeToClient(player, job, node.x, node.z,
									spec.radius, 0.55, role == "Salter" and "salt" or "erase")
								w.cycles += 1
								if w.cycles % 4 == 0 then -- toss lands in a pile
									growPile(job, node.x + 4.5, node.z + 1.5, 2.2, false)
								end
								R.WorkFX:FireAllClients(player, "throw",
									Vector3.new(dest.X, 3.4, dest.Z),
									Vector3.new(dest.X + 4.5, 0.7, dest.Z + 1.5))
								sendState(player)
							end
						end
					end
					if not dest then -- hub / resting / done: formation by owner
						w.targetIdx = nil
						local anchor = hrp and hrp.Position or HUB_SPAWN
						local side = (slot - 2) * 3.6
						if hrp then
							dest = (hrp.CFrame * CFrame.new(side, -2.8, 5 + (slot % 2) * 1.8)).Position
							yaw = math.atan2(-hrp.CFrame.LookVector.X, -hrp.CFrame.LookVector.Z)
						else
							dest = Vector3.new(anchor.X + side, 0.2, anchor.Z + 6)
						end
						if resting then scoop = 0.15 end -- leaning on the shovel
					end
					if not w.pos or (dest - w.pos).Magnitude > 90 then
						w.pos = dest -- job teleport / respawn: arrive with owner
					else
						local step = math.min(1, 0.15 * (5 + w.def.speed * 1.6)
							/ math.max((dest - w.pos).Magnitude, 0.01))
						w.pos = w.pos:Lerp(dest, step)
					end
					local moving = (dest - w.pos).Magnitude > 1.2
					local bob = moving and math.abs(math.sin(now * 7 + w.phase)) * 0.16 or 0
					pose(w, w.pos + Vector3.new(0, bob, 0), yaw, scoop, toss,
						moving and math.sin(now * 7 + w.phase) * 0.22 or 0)
					local label = w.def.name .. " - " .. role
						.. (resting and " (resting)" or (onSite and " - working" or ""))
					if w.tag.Text ~= label then w.tag.Text = label end
				end
			end
		end
	end)
end)()

-- Round 4 robustness: a NaN/inf aim Vector3 passes typeof and every
-- distance comparison, then poisons piles + the saved job (DataStore
-- cannot encode NaN). Reject non-finite aim at every verb remote.
local function finiteVec(v)
	return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z
		and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end
local function playerAlive(player)
	local hum = player.Character
		and player.Character:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0
end
local function playerLocalPos(player, job)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return nil end
	return hrp.Position.X - job.center.X, hrp.Position.Z - job.center.Z, hrp
end

R.ScoopAim.OnServerEvent:Connect(function(player, hitPos, holding)
	if R5.byPlayer[player] then return end
	local d = playerData[player]
	if not d or not d.job or d.mode ~= "shovel" then return end
	if not playerAlive(player) then return end
	if not finiteVec(hitPos) or not holding then return end
	local now = os.clock()
	if now - d.lastScoop < CONFIG.ScoopMinInterval then return end
	d.lastScoop = now
	local job = d.job
	local px, pz, hrp = playerLocalPos(player, job)
	if not px then return end
	local lx, lz = hitPos.X - job.center.X, hitPos.Z - job.center.Z
	-- blade must be near the player (reach), scrape where aimed
	local dx, dz = lx - px, lz - pz
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist > 11 then
		lx, lz = px + dx / dist * 11, pz + dz / dist * 11
	end
	if d.load >= loadCap(d) - 0.01 then
		toastThrottled(player, "full", "Shovel full - release to throw it!", 3)
		return
	end
	local shovel = SHOVEL[d.tiers.shovel]
	local dps = 7.5 * shovel.dps * GLOVES[d.tiers.gloves].dps
	-- ice: shovel skates; ridge chunks resist; deep snow heavy
	local eff = { snow = 1, deep = 0.72, ridge = 0.55, ice = 0.12 }
	local gained = damageNodes(player, job, lx, lz, shovel.radius, dps, eff, 1)
	d.load = math.min(loadCap(d), d.load + gained)
	refreshBladeLoad(player)
	strokeToClient(player, job, lx, lz, shovel.radius, 0.55, "erase")
	R.WorkFX:FireAllClients(player, "scrape",
		Vector3.new(job.center.X + lx, 0.4, job.center.Z + lz), d.load / loadCap(d))
	applyWalkSpeed(player)
	refreshSavedJob(player)
	sendState(player)
end)

R.ThrowSnow.OnServerEvent:Connect(function(player, targetPos)
	local d = playerData[player]
	if not d or not d.job or d.load <= 0.05 then return end
	if os.clock() - (d.lastThrow or 0) < 0.25 then return end
	d.lastThrow = os.clock()
	if not playerAlive(player) then
		d.load = 0
		toastThrottled(player, "deadthrow",
			"Your load spilled - progress kept, respawn at your site entry.", 4)
		sendState(player)
		return
	end
	if not finiteVec(targetPos) then return end
	local job = d.job
	local px, pz = playerLocalPos(player, job)
	if not px then return end
	local lx, lz = targetPos.X - job.center.X, targetPos.Z - job.center.Z
	local dx, dz = lx - px, lz - pz
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist < 3 then
		local m = math.max(dist, 0.01)
		lx, lz = px + dx / m * 3, pz + dz / m * 3
		dist = 3
	elseif dist > CONFIG.ThrowRange then
		lx, lz = px + dx / dist * CONFIG.ThrowRange,
			pz + dz / dist * CONFIG.ThrowRange
	end
	local vol = d.load
	local loadFrac = math.clamp(vol / math.max(loadCap(d), 1), 0, 1)
	local ringR = 1.7 + loadFrac * 1.8 -- matches client landing ring
	d.load = 0
	job.throws += 1
	-- dump zone? neat pile bonus, no re-cover. Edge spill (centre in,
	-- ring crossing the border) still pays neat but holds the streak:
	-- the client ring shows lime "EDGE" before you release.
	local inDump, spill = false, false
	for _, dz2 in ipairs(job.dumps) do
		if math.abs(lx - dz2.cx) <= dz2.w / 2
			and math.abs(lz - dz2.cz) <= dz2.d / 2 then
			inDump = true
			spill = math.abs(lx - dz2.cx) + ringR > dz2.w / 2
				or math.abs(lz - dz2.cz) + ringR > dz2.d / 2
			break
		end
	end
	growPile(job, lx, lz, vol * 1.35, inDump)
	if inDump then
		job.neatThrows += 1
		if spill then
			toastThrottled(player, "spill",
				"Edge of the dump zone - some spilled out. Centre the ring to grow the streak.", 5)
		else
			job.neatStreak = (job.neatStreak or 0) + 1
		end
		addXP(player, 1.2)
		if job.neatStreak == 3 or job.neatStreak == 5 or job.neatStreak % 8 == 0 then
			local sb = job.neatStreak == 3 and 15 or job.neatStreak == 5 and 30 or 50
			job.streakBonus = (job.streakBonus or 0) + sb
			toast(player, string.format("Neat streak x%d! +%d coins banked for payday.", job.neatStreak, sb))
		else
			toastThrottled(player, "neat", "Neat pile! Dump-zone bonus banked.", 4)
		end
		R.WorkFX:FireAllClients(player, "neat",
			Vector3.new(job.center.X + lx, 1.2, job.center.Z + lz), job.neatStreak)
	else
		job.neatStreak = 0
		-- landing on cleared pavement re-covers it (partial hp)
		local recovered = 0
		for _, idx in ipairs(nodesNear(job, lx, lz, ringR)) do
			local node = job.nodes[idx]
			if node.cleared and recovered < math.floor(vol * 0.55) then
				node.cleared = false
				node.hp = node.maxHp * 0.55
				job.clearedCount -= 1
				job.zoneTotals[node.zone].cleared -= 1
				recovered += 1
			end
		end
		if recovered > 0 then
			strokeToClient(player, job, lx, lz, ringR, 0.8, "recover")
			toastThrottled(player, "recover",
				"That landed on cleared pavement - it re-covered some!", 5)
		end
	end
	R.WorkFX:FireAllClients(player, "throw",
		Vector3.new(job.center.X + px, 4.5, job.center.Z + pz),
		Vector3.new(job.center.X + lx, 0.6, job.center.Z + lz))
	applyWalkSpeed(player)
	giveTool(player)
	refreshSavedJob(player)
	saveData(player, false)
	sendState(player)
end)

R.ChipStrike.OnServerEvent:Connect(function(player, hitPos)
	local d = playerData[player]
	if not d or not d.job or d.mode ~= "shovel" then return end
	if not playerAlive(player) then return end
	if not finiteVec(hitPos) then return end
	local now = os.clock()
	if now - d.lastChip < 0.28 then return end
	local interval = now - d.lastChip
	d.lastChip = now
	local job = d.job
	local px, pz = playerLocalPos(player, job)
	if not px then return end
	local lx, lz = hitPos.X - job.center.X, hitPos.Z - job.center.Z
	if math.sqrt((lx - px) ^ 2 + (lz - pz) ^ 2) > 11 then return end
	-- rhythm timing: strikes 0.55-0.85s apart crit (gloves widen window)
	local critWindow = GLOVES[d.tiers.gloves].crit
	local crit = interval >= 0.7 - critWindow and interval <= 0.7 + critWindow
	local dps = crit and 26 or 9
	local eff = { snow = 0.5, deep = 0.4, ridge = 0.8, ice = 1 }
	local gained = damageNodes(player, job, lx, lz, 1.35, dps, eff, 0.5)
	d.load = math.min(loadCap(d), d.load + gained)
	refreshBladeLoad(player)
	strokeToClient(player, job, lx, lz, 1.35, crit and 0.9 or 0.45, "erase")
	R.WorkFX:FireAllClients(player, crit and "chipcrit" or "chip",
		Vector3.new(job.center.X + lx, 0.5, job.center.Z + lz), crit and 1 or 0)
	if crit then
		toastThrottled(player, "crit", "Perfect chip rhythm - ice cracks!", 3)
	end
	applyWalkSpeed(player)
	refreshSavedJob(player)
	sendState(player)
end)

R.SetSoundPrefs.OnServerEvent:Connect(function(player, vol, mute, reduceFx, seenIntro, detailLevel, a11y)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastSoundPref or 0) < 0.25 then return end -- spam guard
	d.lastSoundPref = os.clock()
	local changed = false
	if type(vol) == "number" and vol == vol then -- NaN-safe
		local v = math.clamp(vol, 0, 1)
		if math.abs(v - (d.soundVol or 0.7)) > 0.005 then
			d.soundVol = v changed = true
		end
	end
	if type(mute) == "boolean" and mute ~= d.soundMute then
		d.soundMute = mute changed = true
	end
	if type(reduceFx) == "boolean" and reduceFx ~= d.reduceFx then
		d.reduceFx = reduceFx changed = true
	end
	if seenIntro == true and not d.seenIntro then
		d.seenIntro = true changed = true -- once-only onboarding, persisted
	end
	if (detailLevel == "high" or detailLevel == "balanced")
		and detailLevel ~= d.detailLevel then
		d.detailLevel = detailLevel changed = true -- wave 4 LOD setting
	end
	if type(a11y) == "table" then -- r8 accessibility prefs, whitelist
		local cleaned = R8.cleanA11y(a11y, d.a11y)
		local cur = R8.cleanA11y(nil, d.a11y)
		if cleaned.textScale ~= cur.textScale
			or cleaned.reduceMotion ~= cur.reduceMotion
			or cleaned.colorblind ~= cur.colorblind
			or cleaned.promptKey ~= cur.promptKey then
			d.a11y = cleaned changed = true
		end
	end
	if changed then saveData(player, false) end
	sendState(player)
end)
R.SetMode.OnServerEvent:Connect(function(player, mode)
	local d = playerData[player]
	if not d or type(mode) ~= "string" then return end
	if mode == d.mode then sendState(player) return end
	if os.clock() - (d.lastMode or 0) < 0.3 then return end
	d.lastMode = os.clock()
	if mode == "salt" and not d.owned.salt then
		toast(player, "Buy the Salt Spreader at the Winter Outfitter first.")
		return
	end
	if mode == "blower" and not d.owned.blower then
		toast(player, "Buy the Snowblower at the Winter Outfitter first.")
		return
	end
	if mode ~= "shovel" and mode ~= "salt" and mode ~= "blower" then return end
	d.mode = mode
	applyWalkSpeed(player)
	giveTool(player)
	sendState(player)
end)

R.ModeAim.OnServerEvent:Connect(function(player, hitPos, holding)
	local d = playerData[player]
	if not d or not d.job or not holding then return end
	if not playerAlive(player) then return end
	if not finiteVec(hitPos) then return end
	local now = os.clock()
	if now - d.lastScoop < CONFIG.ScoopMinInterval then return end
	d.lastScoop = now
	local job = d.job
	local px, pz = playerLocalPos(player, job)
	if not px then return end
	local lx, lz = hitPos.X - job.center.X, hitPos.Z - job.center.Z
	local dx, dz = lx - px, lz - pz
	local dist = math.max(math.sqrt(dx * dx + dz * dz), 0.01)
	if d.mode == "salt" and d.owned.salt then
		if d.salt <= 0 then
			toastThrottled(player, "nosalt",
				"Out of salt - refill at a salt bin.", 4)
			return
		end
		local ax, az = px + dx / dist * math.min(dist, 9),
			pz + dz / dist * math.min(dist, 9)
		d.salt = math.max(0, d.salt - 0.55)
		-- salt melts ice fast, snow slowly, does nothing to ridge chunks
		local eff = { snow = 0.35, deep = 0.18, ridge = 0.02, ice = 1.15 }
		damageNodes(player, job, ax, az, 3.1, 6.5, eff, 0)
		strokeToClient(player, job, ax, az, 3.1, 0.3, "salt")
		R.WorkFX:FireAllClients(player, "salt",
			Vector3.new(job.center.X + ax, 0.5, job.center.Z + az),
			d.salt / math.max(d.saltMax, 1))
	elseif d.mode == "blower" and d.owned.blower then
		-- swath ahead of player toward aim; chute throws to aim point
		local twoStage = d.owned.blower2
		local reach = twoStage and 10 or 8
		local ax, az = px + dx / dist * reach * 0.55, pz + dz / dist * reach * 0.55
		local eff = { snow = 1, deep = 0.8, ridge = 0.35, ice = 0.1 }
		local gained = damageNodes(player, job, ax, az,
			twoStage and 3.4 or 2.8, twoStage and 15 or 11.5, eff, 1)
		-- blown snow piles at the chute target (aim), same re-cover rules
		local tx, tz = px + dx / dist * math.min(math.max(dist, 8), 24),
			pz + dz / dist * math.min(math.max(dist, 8), 24)
		job.blowAcc = (job.blowAcc or 0) + gained
		if job.blowAcc > 6 then
			local inDump = false
			for _, dz2 in ipairs(job.dumps) do
				if math.abs(tx - dz2.cx) <= dz2.w / 2
					and math.abs(tz - dz2.cz) <= dz2.d / 2 then
					inDump = true break
				end
			end
			growPile(job, tx, tz, job.blowAcc * 1.2, inDump)
			if inDump then
				job.neatThrows += 1
			else
				-- chute snow on cleared pavement re-covers, same rule
				-- as a thrown load (aim the chute at a dump zone)
				local rec = 0
				for _, idx in ipairs(nodesNear(job, tx, tz, 2.8)) do
					local node = job.nodes[idx]
					if node.cleared and rec < math.floor(job.blowAcc * 0.4) then
						node.cleared = false
						node.hp = node.maxHp * 0.55
						job.clearedCount -= 1
						job.zoneTotals[node.zone].cleared -= 1
						rec += 1
					end
				end
				if rec > 0 then
					strokeToClient(player, job, tx, tz, 2.8, 0.8, "recover")
					toastThrottled(player, "blowrecover",
						"Blower chute is re-covering cleared pavement - aim it at a dump zone.", 6)
				end
			end
			job.blowAcc = 0
		end
		strokeToClient(player, job, ax, az, twoStage and 3.4 or 2.8, 0.7, "erase")
		R.WorkFX:FireAllClients(player, "blow",
			Vector3.new(job.center.X + ax, 1, job.center.Z + az),
			Vector3.new(job.center.X + tx, 0.8, job.center.Z + tz))
	else
		return
	end
	refreshSavedJob(player)
	sendState(player)
end)

---------------------------------------------------------------- SHOP
R.BuyUpgrade.OnServerEvent:Connect(function(player, id)
	local d = playerData[player]
	if not d or type(id) ~= "string" then return end
	if os.clock() - (d.lastBuy or 0) < 0.35 then return end -- spam guard
	d.lastBuy = os.clock()
	if id == "saltbag" and not d.owned.salt then
		toast(player, "Buy the Salt Spreader first - the big hopper fits on it.")
		return
	end
	if id == "blower2" and not d.owned.blower then
		toast(player, "Buy the Snowblower first - two-stage is its upgrade.")
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if d.job or not hrp
		or (hrp.Position - Vector3.new(CONFIG.ShopPos.X, hrp.Position.Y, CONFIG.ShopPos.Z)).Magnitude
			> CONFIG.ShopBuyRadius then
		toast(player, "Head to the Winter Outfitter at the hub to shop.")
		return
	end
	local price = nextPrices(d)[id]
	if not price then
		toast(player, "Already maxed / owned.")
		return
	end
	if d.coins < price then
		toast(player, string.format("Need %d coins - you have %d.", price, d.coins))
		return
	end
	d.coins -= price
	if id == "shovel" or id == "boots" or id == "gloves" then
		d.tiers[id] += 1
		local list = id == "shovel" and SHOVEL or id == "boots" and BOOTS or GLOVES
		toast(player, "Bought " .. list[d.tiers[id]].name .. "!")
	else
		d.owned[id] = true
		toast(player, "Bought " .. ONE_TIME[id].name .. "!")
		if id == "salt" then d.salt = d.saltMax end
		if id == "saltbag" then d.saltMax = 140 d.salt = d.saltMax end
	end
	applyWalkSpeed(player)
	giveTool(player)
	saveData(player, false)
	sendState(player)
end)

---------------------------------------------------------------- LOOPS
-- snowfall re-cover on BIG jobs + footprints + NPC idle bob
local function snowfallTick(job)
	if job.def.tier ~= "big" then return end
	local clearedIdx = {}
	for idx, node in ipairs(job.nodes) do
		if node.cleared then clearedIdx[#clearedIdx + 1] = idx end
	end
	if #clearedIdx < 40 then return end
	job.gustTicks = (job.gustTicks or 0) + 1
	local gust = job.gustTicks % 5 == 0 -- ~90s: whiteout burst
	local r = Random.new(math.floor(os.clock() * 10) + job.def.seed)
	for _ = 1, CONFIG.SnowfallPerTick + (gust and 7 or 0) do
		local idx = clearedIdx[r:NextInteger(1, #clearedIdx)]
		local node = job.nodes[idx]
		if node.cleared then
			node.cleared = false
			node.hp = node.maxHp * 0.35 -- thin fresh layer, quick to re-clear
			job.clearedCount -= 1
			job.zoneTotals[node.zone].cleared -= 1
			strokeToClient(job.owner, job, node.x, node.z, 1.5, 0.55, "recover")
		end
	end
	if gust then
		toast(job.owner, "WHITEOUT GUST! Fresh snow just dusted cleared ground - thin layer, quick to re-clear.")
	else
		toastThrottled(job.owner, "snowfall",
			"Snowfall is dusting cleared ground back over...", 45)
	end
	refreshSavedJob(job.owner)
	for _, m in ipairs(R5.membersOf(job)) do sendState(m) end
end
task.spawn(function()
	local lastTick = os.clock()
	while true do
		task.wait(2)
		if os.clock() - lastTick >= CONFIG.SnowfallInterval then
			lastTick = os.clock()
			for _, job in ipairs(activeInstances) do snowfallTick(job) end
		end
	end
end)
task.spawn(function()
	local lastSaveAll = os.clock()
	while true do
		task.wait(10)
		if os.clock() - lastSaveAll >= CONFIG.AutosaveInterval then
			lastSaveAll = os.clock()
			for player in pairs(playerData) do saveData(player, false) end
		end
	end
end)
-- footprints in snow + NPC breathing bob (server, cheap, pooled)
local footprintPool = {}
task.spawn(function()
	while true do
		task.wait(0.45)
		for player, d in pairs(playerData) do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp.AssemblyLinearVelocity.Magnitude > 4 then
				d.footSide = not d.footSide
				local side = d.footSide and 0.55 or -0.55
				local right = hrp.CFrame.RightVector
				local pos = hrp.Position + right * side
				local print_ = footprintPool[#footprintPool]
				if #footprintPool >= 160 then
					print_ = table.remove(footprintPool, 1)
				else
					print_ = Instance.new("Part")
					print_.Name = "Footprint"
					print_.Shape = Enum.PartType.Ball
					print_.Size = Vector3.new(0.75, 0.14, 1.25)
					print_.Color = SNOW_SHADOW_C
					print_.Material = SNOW_MAT
					print_.Anchored = true
					print_.CanCollide = false
					print_.CanQuery = false
					print_.CanTouch = false
					print_.CastShadow = false
					print_.Transparency = 0.35
					print_.Parent = worldRoot
				end
				print_.CFrame = CFrame.new(pos.X, 0.22, pos.Z)
					* CFrame.Angles(0, math.atan2(-hrp.CFrame.LookVector.X,
						-hrp.CFrame.LookVector.Z), 0)
				footprintPool[#footprintPool + 1] = print_
			end
		end
		local t = os.clock()
		for i = #npcs, 1, -1 do
			local npc = npcs[i]
			if not (npc.head and npc.head.Parent) then
				table.remove(npcs, i) -- site homeowner torn down: prune
			else
				-- whole head group bobs together (head alone separated
				-- from hat/scarf); arms sway; wave near a player, and
				-- the homeowner celebrates past 90% clear
				local bob = math.sin(t * 1.6 + npc.phase) * 0.07
				for _, e in ipairs(npc.headGroup or {}) do
					e.part.CFrame = e.base * CFrame.new(0, bob, 0)
				end
				local pctHere = npc.siteJob ~= nil and jobPct(npc.siteJob) or nil
			-- celebrate in bursts, not arms-up forever (timing layer)
			local celebrate = pctHere ~= nil and pctHere >= 90
				and (t + npc.phase) % 6 < 2.4
			-- personality lines rotate ~9s; homeowner by progress band,
			-- hub cast by role; CocoaFan/SledKid pair-chatter when close
			if npc.bubbleLabel then
				local slot = math.floor(t / 9 + npc.phase) % 3 + 1
				local msg = ""
				if pctHere ~= nil then
					local lines = pctHere >= 95 and
						{ "Spotless! Thank you!", "Best the drive has looked all winter!", "Cocoa's on me!" }
						or pctHere >= 75 and
						{ "Nearly there - finish line!", "I can see pavement again!", "Steps too and we're golden!" }
						or pctHere >= 40 and
						{ "Looking great, keep going!", "That pile placement? Chef's kiss.", "Halfway to a clear morning!" }
						or pctHere >= 10 and
						{ "Thanks for coming out!", "Cold one today, huh?", "Dump zones pay extra, I hear!" }
						or { "Driveway, walkway - all of it, please!",
							"Car's buried, no rush... some rush.", "Watch the ice by the steps!" }
					msg = lines[slot]
				elseif npc.name == "Shopkeeper" then
					msg = ({ "Gear wall's at the back!", "Gloves first - trust me.", "Blower's by the window. One day!" })[slot]
				elseif npc.name == "PlowDriver" then
					msg = ({ "Ridge at the curb is my fault. Sorry.", "Salt shed's stocked, crew.", "Third pass tonight if this keeps up." })[slot]
				elseif npc.name == "SkaterKid" then
					msg = ({ "Pond ice is PERFECT today.", "Watch my spin!", "Fell twice. Worth it." })[slot]
				elseif npc.name == "DogWalker" then
					msg = ({ "He loves the snow. I tolerate it.", "One more lap, buddy.", "Paws are fine, he's dramatic." })[slot]
				elseif npc.name == "CocoaFan" or npc.name == "SledKid" then
					local other = nil
					for _, n2 in ipairs(npcs) do
						if n2 ~= npc and (n2.name == "CocoaFan" or n2.name == "SledKid") then
							other = n2 break
						end
					end
					local close = other ~= nil
						and math.abs(other.x - npc.x) < 20
						and math.abs(other.z - npc.z) < 20
					if close then
						local turn = math.floor(t / 3.5) % 2 == 0
						if npc.name == "CocoaFan" then
							msg = turn and "One more run, then cocoa!" or ""
						else
							msg = turn and "" or "Watch this jump!"
						end
					elseif npc.name == "CocoaFan" then
						msg = ({ "Cocoa inside is free!", "Fort's holding. Mostly.", "Best seat in the hub." })[slot]
					else
						msg = ({ "Sled hill when?", "My fort. No grown-ups.", "Snowball truce? ...No." })[slot]
					end
				end
				if npc.bubbleLabel.Text ~= msg then npc.bubbleLabel.Text = msg end
				npc.bubble.Enabled = msg ~= ""
			end
				local near = false
				for _, d2 in pairs(playerData) do
					local ch = nil
				end
				for player in pairs(playerData) do
					local hrp2 = player.Character
						and player.Character:FindFirstChild("HumanoidRootPart")
					if hrp2 and (hrp2.Position - Vector3.new(npc.x, hrp2.Position.Y, npc.z)).Magnitude < 20 then
						near = true break
					end
				end
				local waveNow = near and (t + npc.phase) % 8 < 2.2
			for _, a in ipairs(npc.arms or {}) do
				local sway = math.sin(t * 1.6 + npc.phase) * 0.08 * a.side
				if (celebrate or (a.side > 0 and waveNow)) then
						local wave = math.sin(t * 9 + npc.phase) * 0.45
						a.arm.CFrame = a.armBase * CFrame.new(0.55, 1.15, 0)
							* CFrame.Angles(0, 0, -2.55 + wave)
						a.mitten.CFrame = a.mittenBase * CFrame.new(1.15, 2.6, 0)
							* CFrame.Angles(0, 0, wave)
					else
						a.arm.CFrame = a.armBase * CFrame.Angles(sway, 0, sway * 0.6)
						a.mitten.CFrame = a.mittenBase * CFrame.Angles(sway, 0, sway * 0.6)
					end
				end
			end
		end
	end
end)

-- NPC walkers: smooth ping-pong + leg swing (0.12s tick, 2 walkers)
task.spawn(function()
	while true do
		task.wait(0.12)
		local t = os.clock()
		for _, npc in ipairs(npcs) do
			if npc.walk and npc.head and npc.head.Parent then
				local w = npc.walk
				local dx, dz = w.bx - w.ax, w.bz - w.az
				local len = math.sqrt(dx * dx + dz * dz)
				w.t += (w.speed * (R8.npcSpeedMult or 1) * 0.12 / len) * w.dir -- r8 schedule
				if w.t > 1 then w.t, w.dir = 1, -1 end
				if w.t < 0 then w.t, w.dir = 0, 1 end
				local px, pz = w.ax + dx * w.t, w.az + dz * w.t
				local yaw = math.atan2(dx * w.dir, dz * w.dir)
				local bobY = math.abs(math.sin(t * 7 + npc.phase)) * 0.14
				npc.root = CFrame.new(px, bobY, pz) * CFrame.Angles(0, yaw, 0)
				npc.x, npc.z = px, pz
				local swing = math.sin(t * 7 + npc.phase) * 0.5
				for _, e in ipairs(npc.allParts or {}) do
					local cf = npc.root * e.localCF
					if e.part.Name == "Leg" or e.part.Name == "Boot" then
						local side = e.localCF.Position.X > 0 and 1 or -1
						cf = cf * CFrame.Angles(swing * side, 0, 0)
					end
					e.part.CFrame = cf
					-- keep head/arm anim bases in sync with the walk
					for _, h in ipairs(npc.headGroup or {}) do
						if h.part == e.part then h.base = cf end
					end
					for _, a in ipairs(npc.arms or {}) do
						if a.arm == e.part then a.armBase = cf end
						if a.mitten == e.part then a.mittenBase = cf end
					end
				end
			end
		end
	end
end)

---------------------------------------------------------------- JOIN / LEAVE
local function onCharacter(player)
	R5.onRespawn(player) -- death/respawn resets the plow home
	local char = player.Character
	if not char then return end
	local hum = char:WaitForChild("Humanoid", 5)
	if hum then
		hum.WalkSpeed = 16
		hum.JumpPower = 50
	end
	-- Death/respawn: back to your site entry if a job is active
	-- (was: always hub, job still active, verb dead until leave+retake)
	local d = playerData[player]
	if d and d.job then
		d.load = 0
		teleportPlayer(player, d.job.entry, d.job.lookPos or d.job.signPos)
		if sendSnowInit then sendSnowInit(player, d.job) end
		toast(player, "Back at your job site - progress kept. Hold left mouse to scoop.")
	else
		teleportPlayer(player, HUB_SPAWN, HUB_SPAWN + Vector3.new(0, 0, -10))
	end
	applyWalkSpeed(player)
	giveTool(player)
	if d then sendState(player) end
end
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
	playerData[player] = defaultData()
	loadData(player)
	if player.Character then onCharacter(player) end
	player.CharacterAdded:Connect(function() onCharacter(player) end)
	task.delay(0.5, function()
		sendState(player)
		local d = playerData[player]
		if d and d.savedJob and JOB_BY_ID[d.savedJob.id] then
			toast(player, string.format(
				"Saved job waiting: %s at %.1f%% - resume it from TAKE A JOB.",
				JOB_BY_ID[d.savedJob.id].name, d.savedJob.pct or 0))
		else
			toast(player, "Welcome! Starter coins: SHOP Steel-Edge Shovel (60), then TAKE A JOB for a QUICK job.")
		end
	end)
end
Players.PlayerAdded:Connect(onPlayerJoined)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerJoined, player) end
Players.PlayerRemoving:Connect(function(player) joinedPlayers[player] = nil end)
end
Players.PlayerRemoving:Connect(function(player)
	R5.onLeave(player)
	dequeueBig(player)
	local d = playerData[player]
	if d and d.job then
		local detach = R5.detach(player, d.job)
		if not detach then
			refreshSavedJob(player)
			teardownInstance(d.job)
		elseif detach == "promoted" and d.savedJob
			and d.savedJob.id == d.job.def.id then
			d.savedJob = nil
		end
		d.job = nil
	end
	saveData(player, true)
	playerData[player] = nil
end)
game:BindToClose(function()
	for player in pairs(playerData) do saveData(player, true) end
end)
if hubPartCount > CONFIG.HubPartCap then
	warn(string.format("[SnowShovel] hub parts=%d over cap %d", hubPartCount, CONFIG.HubPartCap))
end
print(string.format(
	"[SnowShovel] hub parts=%d jobs=%d (quick=%d big=%d) tiers quick=%s big=%s",
	hubPartCount, #JOBS,
	(function() local n = 0 for _, j in ipairs(JOBS) do
		if j.tier == "quick" then n += 1 end end return n end)(),
	(function() local n = 0 for _, j in ipairs(JOBS) do
		if j.tier == "big" then n += 1 end end return n end)(),
	tostring(CONFIG.EnabledTiers.quick), tostring(CONFIG.EnabledTiers.big)))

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
				stall(8, 44, -0.3488, BLUE, CREAM, CORAL, "WARM UP", "snow", BLUE, CORAL)
		stall(37, 64, -1.5168, CORAL, CREAM, BLUE, "GEAR UP", "snow", CORAL, BLUE)
		sellScale(28, 64, -1.4995, "snow")
				plaza(4, 62, 0.12, 6, 4, 3.6)
				pennantString(5.1, 51.2, 14.9, 70.8, 12)
				lanternPole(-4, 56)
		lanternPole(16, 70)
		lanternPole(28, 50)
		lanternPole(6, 48)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("REFBAR market parts=%d", n))
	end
end)()

-- ===== WorkerC detail pass (2026-12-31): spawn framing, board trim, horizon.
-- Visual only: non-collide/query/touch, no lights/prompts/economy. Guarded
-- so a re-run never duplicates. Waves: (1) snowman greeters + shovel rack
-- flanking spawn path, (2) board banner poles + lantern trim, (3) pine
-- ridge + cabin horizon north/east/west.
;(function()
	local WS = game:GetService("Workspace")
	if not WS:FindFirstChild("WorkerCDetail") then
		local root = Instance.new("Model"); root.Name = "WorkerCDetail"; root.Parent = WS
		local function part(name, size, cf, color, mat, shape)
			local p = Instance.new("Part"); p.Name = name; p.Size = size; p.CFrame = cf
			p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder
			elseif shape == "Wedge" then p.Shape = Enum.PartType.Wedge end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
			p.Parent = root; return p
		end
		local SNOW = Color3.fromRGB(248, 250, 255)
		local CORAL = Color3.fromRGB(255, 92, 72)
		local TEAL = Color3.fromRGB(20, 184, 166)
		local GOLD = Color3.fromRGB(255, 196, 64)
		local BLUE = Color3.fromRGB(52, 140, 255)
		local WOOD = Color3.fromRGB(150, 98, 58)
		local DARK = Color3.fromRGB(38, 34, 40)
		-- wave 1: snowman greeters (modeled, not stacked blocks)
		local function snowman(x, z, scarf, hat)
			part("WC_SnowBase", Vector3.new(3.4, 2.6, 3.4), CFrame.new(x, 1.1, z), SNOW, Enum.Material.Snow, "Ball")
			part("WC_SnowBelly", Vector3.new(2.5, 2.2, 2.5), CFrame.new(x, 3.1, z), SNOW, Enum.Material.Snow, "Ball")
			part("WC_SnowHead", Vector3.new(1.7, 1.7, 1.7), CFrame.new(x, 4.9, z), SNOW, Enum.Material.Snow, "Ball")
			for i = 0, 2 do
				part("WC_SnowButton", Vector3.new(0.28, 0.28, 0.28),
					CFrame.new(x, 3.7 - i * 0.55, z + 1.18 - i * 0.1), DARK, nil, "Ball")
			end
			part("WC_SnowEyeL", Vector3.new(0.2, 0.2, 0.2), CFrame.new(x - 0.34, 5.15, z + 0.78), DARK, nil, "Ball")
			part("WC_SnowEyeR", Vector3.new(0.2, 0.2, 0.2), CFrame.new(x + 0.34, 5.15, z + 0.78), DARK, nil, "Ball")
			part("WC_SnowCarrot", Vector3.new(0.32, 0.32, 1.15),
				CFrame.new(x, 4.9, z + 1.25) * CFrame.Angles(math.pi / 2, 0, 0),
				Color3.fromRGB(255, 128, 32), nil, "Wedge")
			part("WC_SnowScarf", Vector3.new(0.55, 1.85, 1.85),
				CFrame.new(x, 4.15, z) * CFrame.Angles(0, 0, math.pi / 2), scarf, Enum.Material.Fabric, "Cyl")
			part("WC_SnowScarfTail", Vector3.new(0.55, 1.5, 0.16),
				CFrame.new(x + 0.75, 3.35, z + 0.95) * CFrame.Angles(0, 0, 0.18), scarf, Enum.Material.Fabric)
			part("WC_SnowHatBrim", Vector3.new(0.22, 2.1, 2.1),
				CFrame.new(x, 5.72, z) * CFrame.Angles(0, 0, math.pi / 2), hat, Enum.Material.Fabric, "Cyl")
			part("WC_SnowHatTop", Vector3.new(1.15, 1.35, 1.35),
				CFrame.new(x, 6.35, z) * CFrame.Angles(0, 0, math.pi / 2), hat, Enum.Material.Fabric, "Cyl")
			part("WC_SnowArmL", Vector3.new(0.18, 2.6, 0.18),
				CFrame.new(x - 1.85, 3.7, z) * CFrame.Angles(0, 0, 1.05), WOOD, Enum.Material.Wood)
			part("WC_SnowArmR", Vector3.new(0.18, 2.6, 0.18),
				CFrame.new(x + 1.85, 3.9, z) * CFrame.Angles(0, 0, -1.25), WOOD, Enum.Material.Wood)
		end
		snowman(-8, 57, CORAL, TEAL)
		snowman(13, 73, TEAL, CORAL)
		-- shovel rack + salt bins beside spawn (west, off the board path)
		part("WC_RackPost", Vector3.new(0.4, 4.6, 0.4), CFrame.new(-13.5, 2.3, 66), WOOD, Enum.Material.Wood)
		part("WC_RackPost", Vector3.new(0.4, 4.6, 0.4), CFrame.new(-8.5, 2.3, 66), WOOD, Enum.Material.Wood)
		part("WC_RackBar", Vector3.new(5.6, 0.35, 0.35), CFrame.new(-11, 4.4, 66), WOOD, Enum.Material.Wood)
		local bladeCols = { GOLD, BLUE, CORAL, TEAL }
		for i = 1, 4 do
			local x = -12.8 + (i - 1) * 1.25
			part("WC_RackShaft", Vector3.new(0.2, 3.9, 0.2),
				CFrame.new(x, 2.5, 66.35) * CFrame.Angles(0.22, 0, 0), WOOD, Enum.Material.Wood)
			part("WC_RackBlade", Vector3.new(1.05, 1.35, 0.18),
				CFrame.new(x, 0.85, 66.75) * CFrame.Angles(0.22, 0, 0), bladeCols[i], Enum.Material.Metal)
			part("WC_RackGrip", Vector3.new(0.85, 0.22, 0.22), CFrame.new(x, 4.45, 65.95), DARK, Enum.Material.Metal)
		end
		for i, bx in ipairs({ -15.5, -6.5 }) do
			part("WC_SaltBin", Vector3.new(2.4, 2.0, 2.4), CFrame.new(bx, 1.0, 70), i == 1 and BLUE or CORAL, Enum.Material.Metal)
			part("WC_SaltBinLid", Vector3.new(2.7, 0.35, 2.7), CFrame.new(bx, 2.15, 70), SNOW, Enum.Material.Snow)
			part("WC_SaltBinStripe", Vector3.new(2.45, 0.45, 2.45), CFrame.new(bx, 1.45, 70), GOLD, Enum.Material.SmoothPlastic)
		end
		-- (board banner poles/trim removed Jan 1 with the job board)
		-- wave 3: pine ridge + cabins on the horizon (north/east/west)
		local function pine(x, z, s, tint)
			part("WC_PineTrunk", Vector3.new(0.9 * s, 3.4 * s, 0.9 * s), CFrame.new(x, 1.7 * s, z), WOOD, Enum.Material.Wood)
			for i = 0, 1 do
				local w = (7.2 - i * 2.4) * s
				part("WC_PineTier", Vector3.new(w, 3.4 * s, w),
					CFrame.new(x, (4.6 + i * 2.9) * s, z), tint, Enum.Material.Grass, "Ball")
			end
			part("WC_PineSnow", Vector3.new(3.4 * s, 0.9 * s, 3.4 * s),
				CFrame.new(x, 9.2 * s, z), SNOW, Enum.Material.Snow, "Ball")
		end
		local tints = { Color3.fromRGB(24, 140, 110), Color3.fromRGB(16, 120, 140), Color3.fromRGB(36, 160, 96) }
		for i = 0, 11 do
			pine(-190 + i * 34 + (i % 3) * 6, -178 - (i % 2) * 16, 1.7 + (i % 3) * 0.35, tints[1 + i % 3])
		end
		for i = 0, 5 do
			pine(-196 - (i % 2) * 14, -110 + i * 42, 1.6 + (i % 2) * 0.4, tints[1 + i % 3])
			pine(206 + (i % 2) * 14, -110 + i * 42, 1.6 + ((i + 1) % 2) * 0.4, tints[1 + (i + 1) % 3])
		end
		local function cabin(x, z, wall, roof)
			part("WC_CabinWall", Vector3.new(17, 9, 13), CFrame.new(x, 4.5, z), wall, Enum.Material.WoodPlanks)
			part("WC_CabinRoof", Vector3.new(19, 5.5, 15),
				CFrame.new(x, 11.5, z) * CFrame.Angles(0, math.pi / 2, 0), roof, Enum.Material.Slate, "Wedge")
			part("WC_CabinRoofSnow", Vector3.new(18, 0.8, 7), CFrame.new(x, 13.6, z - 3), SNOW, Enum.Material.Snow)
			for _, wx in ipairs({ -4.5, 4.5 }) do
				part("WC_CabinWindow", Vector3.new(3.2, 3.6, 0.3), CFrame.new(x + wx, 5.2, z + 6.6),
					Color3.fromRGB(255, 214, 120), Enum.Material.Neon)
			end
			part("WC_CabinDoor", Vector3.new(3.4, 6.4, 0.3), CFrame.new(x, 3.2, z + 6.6), DARK, Enum.Material.Wood)
			part("WC_CabinChimney", Vector3.new(2.2, 5, 2.2), CFrame.new(x + 5.5, 14.5, z - 2),
				Color3.fromRGB(168, 84, 70), Enum.Material.Brick)
		end
		cabin(-118, -158, Color3.fromRGB(214, 132, 84), Color3.fromRGB(150, 52, 52))
		cabin(96, -162, Color3.fromRGB(96, 168, 220), Color3.fromRGB(64, 84, 140))
		cabin(168, -120, Color3.fromRGB(250, 206, 110), Color3.fromRGB(44, 140, 110))
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKERC snow detail parts=%d", n))
	end
end)()

-- DEEP-DETAIL snow (2026-12-31 work-mode): modeled/textured hub edges,
-- horizon, interior diorama, ground variation. Visual-only: non-collide/
-- query/touch, no lights/prompts/economy. Tall pieces off spawn->board path.
;(function()

local WS = game:GetService("Workspace")
if not WS:FindFirstChild("DeepDetail") then
local root = Instance.new("Model"); root.Name = "DeepDetail"; root.Parent = WS
local function P(name, size, cf, col, mat, shape, transp)
  local p = Instance.new("Part"); p.Name = name; p.Size = size; p.CFrame = cf
  p.Color = col; p.Material = mat or Enum.Material.SmoothPlastic
  if shape == "Ball" then p.Shape = Enum.PartType.Ball
  elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder
  elseif shape == "Wedge" then p.Shape = Enum.PartType.Wedge end
  p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
  p.CastShadow = false; p.Transparency = transp or 0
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

local SNOW,ICE,CORAL,TEAL,GOLD,BLUE,WOOD,DARK,CREAM = C(248,250,255),C(150,220,255),C(255,92,72),C(20,184,166),C(255,196,64),C(52,140,255),C(150,98,58),C(38,34,40),C(255,244,214)
-- 1) Ice rink west: modeled boards, skate-mark texture, goals, benches
box("DeepIce",-54,0.22,26,34,0.35,22,ICE,Enum.Material.Ice)
for i=1,26 do local a=i*2.399; box("DeepSkateMark",-54+math.cos(a)*(4+i%11),0.45,26+math.sin(a)*(3+i%7),3.2,0.06,0.22,C(235,250,255),Enum.Material.Ice,a) end
for _,s in ipairs({-1,1}) do
  box("DeepRinkBoard",-54,1.5,26+s*11,34,2.6,0.5,CREAM,Enum.Material.WoodPlanks)
  box("DeepRinkStripe",-54,2.45,26+s*11,34,0.55,0.56,s>0 and CORAL or BLUE,Enum.Material.SmoothPlastic)
  box("DeepRinkBoard",-54+s*17,1.5,26,0.5,2.6,22,CREAM,Enum.Material.WoodPlanks)
  -- goal frame + net lines
  local gx=-54+s*13
  box("DeepGoalTop",gx,3.1,26,0.35,0.35,7,CORAL,Enum.Material.Metal)
  for _,gz in ipairs({-3.5,3.5}) do box("DeepGoalPost",gx,1.6,26+gz,0.35,3.2,0.35,CORAL,Enum.Material.Metal) end
  for i=-3,3 do box("DeepGoalNet",gx+s*1.2,1.6,26+i,0.08,3,0.08,SNOW,Enum.Material.Fabric) end
end
for i=0,3 do box("DeepBench",-66+i*8,1.0,40.5,5,0.35,1.4,WOOD,Enum.Material.WoodPlanks); grain(-66+i*8,1.22,40.5,4.6,0,C(110,70,40)) end
-- 2) Cocoa cart SW: spoked wheels, striped umbrella wedges, mugs, steam
local cx,cz=-40,82
box("DeepCartBody",cx,2.2,cz,9,3,4.5,CORAL,Enum.Material.WoodPlanks); grain(cx,2.2,cz+2.3,8.4,0,C(190,60,45))
box("DeepCartCounter",cx,3.9,cz,9.8,0.4,5.4,CREAM,Enum.Material.WoodPlanks)
for _,s in ipairs({-1,1}) do
  P("DeepCartWheel",Vector3.new(0.5,4.4,4.4),CFrame.new(cx+s*3.4,2.2,cz+2.6)*CFrame.Angles(0,0,math.pi/2),WOOD,Enum.Material.Wood,"Cyl")
  for i=0,5 do local a=i*math.pi/3; box("DeepSpoke",cx+s*3.4,2.2+math.sin(a)*1.1,cz+2.95,0.18,2.3,0.18,CREAM,Enum.Material.Wood) end
end
box("DeepUmbrellaPole",cx,7,cz,0.35,6.5,0.35,DARK,Enum.Material.Metal)
for i=0,7 do local a=i*math.pi/4; P("DeepUmbrella",Vector3.new(5.6,0.35,3.4),CFrame.new(cx+math.cos(a)*2.8,10.4,cz+math.sin(a)*2.8)*CFrame.Angles(0,-a,0.28),i%2==0 and CORAL or CREAM,Enum.Material.Fabric,"Wedge") end
for i=1,5 do local mx=cx-3.4+i*1.5; P("DeepMug",Vector3.new(0.85,0.95,0.95),CFrame.new(mx,4.6,cz+1.4)*CFrame.Angles(0,0,math.pi/2),({TEAL,GOLD,BLUE,CORAL,CREAM})[i],Enum.Material.SmoothPlastic,"Cyl")
  box("DeepCocoaTop",mx,5.12,cz+1.4,0.8,0.12,0.8,C(90,52,30),Enum.Material.SmoothPlastic)
  P("DeepSteam",Vector3.new(0.7,1.1,0.7),CFrame.new(mx,5.9,cz+1.4),SNOW,Enum.Material.Snow,"Ball",0.55) end
-- 3) Plow truck SE: cab glass, blade ribs, beacon, salt hopper, tire treads
local px,pz=50,84
box("DeepPlowBody",px,3.4,pz,15,3.6,5.6,GOLD,Enum.Material.Metal)
box("DeepPlowCab",px+5.2,6.6,pz,5.4,3.6,5.2,GOLD,Enum.Material.Metal)
box("DeepPlowGlass",px+7.6,7.1,pz,0.35,2.2,4.4,C(40,70,95),Enum.Material.Glass)
for _,s in ipairs({-1,1}) do box("DeepPlowSideGlass",px+5.2,7.1,pz+s*2.65,4.2,2,0.2,C(40,70,95),Enum.Material.Glass)
  box("DeepPlowMirror",px+7.8,6.8,pz+s*3.4,0.25,1.2,0.7,DARK,Enum.Material.Metal) end
P("DeepBeacon",Vector3.new(1.1,1.1,1.1),CFrame.new(px+5.2,9.1,pz),C(255,140,40),Enum.Material.Neon,"Ball")
box("DeepHopper",px-3.6,6.3,pz,7.5,2.6,5,C(70,80,95),Enum.Material.Metal)
P("DeepSaltHeap",Vector3.new(6.6,1.8,4.2),CFrame.new(px-3.6,7.9,pz),SNOW,Enum.Material.Snow,"Ball")
for i=-3,3 do box("DeepBladeRib",px+10.6,2.0,pz+i*1.15,0.5,3.6,0.45,CORAL,Enum.Material.Metal) end
box("DeepBlade",px+10.2,2.0,pz,0.45,3.8,8.6,C(255,120,60),Enum.Material.Metal)
for _,wx in ipairs({-4.8,4.8}) do for _,s in ipairs({-1,1}) do
  P("DeepTire",Vector3.new(1.3,3.6,3.6),CFrame.new(px+wx,1.8,pz+s*3.0)*CFrame.Angles(0,0,math.pi/2),DARK,Enum.Material.Rubber,"Cyl")
  P("DeepHubcap",Vector3.new(1.45,1.5,1.5),CFrame.new(px+wx,1.8,pz+s*3.0)*CFrame.Angles(0,0,math.pi/2),CREAM,Enum.Material.Metal,"Cyl")
  for i=0,7 do local a=i*math.pi/4; box("DeepTread",px+wx,1.8+math.sin(a)*1.85,pz+s*3.0+math.cos(a)*0,1.4,0.35,0.5,C(70,70,78),Enum.Material.Rubber) end
end end
-- 4) Open cabin interior diorama east: fireplace, sofa, rug pattern, books, kitchen
local ix,iz=64,14
box("DeepCabinFloor",ix,0.35,iz,24,0.7,17,C(176,124,78),Enum.Material.WoodPlanks); grain(ix,0.75,iz,22,0,C(130,86,50))
box("DeepCabinBack",ix,6.5,iz-8.5,24,13,0.8,C(214,150,96),Enum.Material.WoodPlanks)
for i=-5,5 do box("DeepPlankSeam",ix+i*2.2,6.5,iz-8.0,0.18,12.6,0.15,C(160,104,62),Enum.Material.Wood) end
for _,s in ipairs({-1,1}) do box("DeepCabinSide",ix+s*12,6.5,iz,0.8,13,17,C(198,134,84),Enum.Material.WoodPlanks) end
P("DeepCabinRoof",Vector3.new(26,6,19),CFrame.new(ix,16,iz)*CFrame.Angles(0,math.pi/2,0),C(150,52,52),Enum.Material.Slate,"Wedge")
shingles(ix,14.2,iz+7.5,24,0,C(120,40,40))
box("DeepRug",ix,0.85,iz+1,13,0.18,8,CORAL,Enum.Material.Fabric)
box("DeepRugInner",ix,0.97,iz+1,10.5,0.14,5.8,TEAL,Enum.Material.Fabric)
for i=-3,3 do P("DeepRugDiamond",Vector3.new(1.1,0.12,1.1),CFrame.new(ix+i*1.7,1.08,iz+1)*CFrame.Angles(0,math.pi/4,0),GOLD,Enum.Material.Fabric) end
box("DeepFireplace",ix-8.5,3.4,iz-6.8,6,6.8,2.6,C(168,84,70),Enum.Material.Brick)
for r=0,4 do box("DeepMortar",ix-8.5,1.2+r*1.25,iz-5.4,6.05,0.16,0.12,CREAM,Enum.Material.Concrete) end
box("DeepFireGlow",ix-8.5,2.0,iz-5.2,3.4,2.6,0.4,C(255,150,50),Enum.Material.Neon)
for i=1,4 do P("DeepFlame",Vector3.new(0.9,1.9-i*0.25,0.9),CFrame.new(ix-9.6+i*0.75,2.7,iz-5.0),i%2==0 and GOLD or CORAL,Enum.Material.Neon,"Ball",0.15) end
box("DeepMantel",ix-8.5,7.1,iz-6.4,7,0.5,3.2,WOOD,Enum.Material.Wood)
box("DeepSofa",ix+1,1.9,iz+3.4,10,2.2,3.4,TEAL,Enum.Material.Fabric)
box("DeepSofaBack",ix+1,3.8,iz+4.9,10,2.6,1.1,TEAL,Enum.Material.Fabric)
for i=-1,1 do box("DeepCushion",ix+1+i*3.1,3.15,iz+3.2,2.7,0.55,2.6,({CORAL,GOLD,CREAM})[i+2],Enum.Material.Fabric) end
box("DeepShelf",ix+8.8,4.6,iz-7.4,5.6,8.6,1.1,WOOD,Enum.Material.Wood)
for r=0,3 do for i=0,6 do box("DeepBook",ix+6.6+i*0.72,1.9+r*1.95,iz-6.75,0.55,1.55,0.8,({CORAL,TEAL,GOLD,BLUE,C(255,110,180),C(90,200,110),CREAM})[1+(i+r)%7],Enum.Material.SmoothPlastic) end end
box("DeepKitchen",ix+8.6,2.0,iz+4.6,6.4,3.4,2.6,CREAM,Enum.Material.WoodPlanks)
box("DeepKitchenTop",ix+8.6,3.85,iz+4.6,6.8,0.35,3,C(90,100,115),Enum.Material.Marble)
P("DeepKettle",Vector3.new(1.3,1.4,1.4),CFrame.new(ix+7.4,4.75,iz+4.6)*CFrame.Angles(0,0,math.pi/2),C(190,205,218),Enum.Material.Metal,"Cyl")
-- 5) Modeled pines (wedge fronds, snow caps, ornaments) hub edges + horizon mountains/cabins
local function pine(x,z,s,orn)
  P("DeepPineTrunk",Vector3.new(1.0*s,4.2*s,1.0*s),CFrame.new(x,2.1*s,z)*CFrame.Angles(0,0,math.pi/2),WOOD,Enum.Material.Wood,"Cyl")
  for t=0,2 do local w=(8.6-t*2.2)*s; local cy=(5.2+t*2.7)*s
    P("DeepPineCore",Vector3.new(w*0.55,2.4*s,w*0.55),CFrame.new(x,cy,z),C(22,145,105),Enum.Material.Grass,"Ball")
    for i=0,5 do local a=i*math.pi/3+t*0.5
      P("DeepPineFrond",Vector3.new(w*0.5,1.15*s,w*0.68),CFrame.new(x+math.cos(a)*w*0.30,cy-0.5*s,z+math.sin(a)*w*0.30)*CFrame.Angles(math.sin(a)*0.55,-a,-math.cos(a)*0.55),t%2==0 and C(18,130,95) or C(36,165,110),Enum.Material.Grass,"Wedge") end
    P("DeepPineSnowCap",Vector3.new(w*0.62,0.55*s,w*0.62),CFrame.new(x,cy+1.15*s,z),SNOW,Enum.Material.Snow,"Ball")
  end
  if orn then for i=1,9 do local a=i*2.4; P("DeepOrnament",Vector3.new(0.55,0.55,0.55),CFrame.new(x+math.cos(a)*(3.6-i*0.22),4.6+i*0.85,z+math.sin(a)*(3.6-i*0.22)),({CORAL,GOLD,BLUE,C(255,110,180)})[1+i%4],Enum.Material.Neon,"Ball") end end
end
pine(-34,44,1.15,true); pine(42,40,1.05,true); pine(-62,66,1.3,false); pine(78,58,1.25,false); pine(-24,96,1.2,false); pine(30,100,1.15,true)
for i=0,7 do local mx=-210+i*58; P("DeepMountain",Vector3.new(64,42+(i%3)*12,40),CFrame.new(mx,17,-228-(i%2)*26)*CFrame.Angles(0,math.pi/2,0),C(165,195,230),Enum.Material.Slate,"Wedge")
  P("DeepMountainSnow",Vector3.new(30,18,34),CFrame.new(mx,36+(i%3)*12,-228-(i%2)*26)*CFrame.Angles(0,math.pi/2,0),SNOW,Enum.Material.Snow,"Wedge") end
for i=0,9 do pine(-200+i*44,-188-(i%2)*18,2.1+(i%3)*0.4,false) end
-- 6) Ground variation: drifts, ice sheen, footprints, salt sparkle (edges, not centre path)
for i=1,44 do local a=i*2.399; local gx=math.cos(a)*(34+(i*13)%58); local gz=44+math.sin(a)*(26+(i*17)%52)
  P("DeepDrift",Vector3.new(4+(i%4)*1.6,1.0+(i%3)*0.45,3+(i%3)*1.4),CFrame.new(gx,0.35,gz)*CFrame.Angles(0,a,0),SNOW,Enum.Material.Snow,"Ball") end
for i=1,18 do local a=i*1.71; P("DeepIceSheen",Vector3.new(5+(i%3)*2,0.14,3.4),CFrame.new(math.cos(a)*(28+(i*11)%46),0.16,50+math.sin(a)*(22+(i*7)%40))*CFrame.Angles(0,a,0),ICE,Enum.Material.Ice,"Ball",0.35) end
for i=0,15 do box("DeepFootprint",-14+(i%2)*1.1,0.14,88-i*1.9,0.75,0.1,1.25,C(205,225,245),Enum.Material.Snow,i%2==0 and 0.12 or -0.12) end
for i=1,36 do P("DeepSaltSparkle",Vector3.new(0.42,0.3,0.42),CFrame.new(-30+(i*37)%78,0.18,34+(i*23)%66),CREAM,Enum.Material.Snow,"Ball") end
local n=0; for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
print(string.format("DEEP snow detail parts=%d",n))
end
end)()

-- ===== FACADE DETAIL PASS (2026-12-31, Bobby: buildings read 2000s
-- Roblox vs the UI) ===== Spawn-facing main building gets layered
-- trim: cornice dentils, pilaster caps, window frames/mullions/sills,
-- awning scallops, sign dressing, roof crest/shingles, material
-- bands. Perf-aware: ~140 parts, anchored, no collide/query/touch,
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
	local TIMBER = Color3.fromRGB(96, 64, 42)
	local CREAM = Color3.fromRGB(252, 246, 232)
	local SNOWC = Color3.fromRGB(248, 251, 255)
	-- winter shop front z=-74.6 (sx 0, sz -96, w 96, h 26)
	box("FacadeCornice", 0, 25.9, -74.2, 98, 0.8, 1.8, TIMBER, Enum.Material.Wood)
	box("SnowEave", 0, 26.55, -74.2, 98, 0.55, 2.1, SNOWC, Enum.Material.Snow)
	for i = 0, 19 do -- icicles under the eave
		part("Icicle", Vector3.new(0.55, 1.6 + (i % 3) * 0.7, 0.55),
			CFrame.new(-46 + i * 4.8, 24.6 - (i % 3) * 0.3, -74.0),
			Color3.fromRGB(205, 235, 255), Enum.Material.Glass, "Wedge")
	end
	-- timber framing across the header band (y 15..26)
	box("TimberRailTop", 0, 24.6, -74.75, 96, 1.1, 0.5, TIMBER, Enum.Material.Wood)
	box("TimberRailMid", 0, 19.8, -74.75, 96, 1.0, 0.5, TIMBER, Enum.Material.Wood)
	for i = 0, 8 do
		box("TimberPost", -44 + i * 11, 22.2, -74.75, 1.15, 5.6, 0.5, TIMBER, Enum.Material.Wood)
		local brace = box("TimberBrace", -38.5 + i * 11, 22.2, -74.8, 1.0, 6.4, 0.45,
			TIMBER, Enum.Material.Wood)
		brace.CFrame = CFrame.new(-38.5 + i * 11, 22.2, -74.8)
			* CFrame.Angles(0, 0, math.rad(i % 2 == 0 and 38 or -38))
	end
	-- stone base band + window muntins/sills/flower-snow boxes
	box("StoneBase", 0, 1.15, -74.55, 97, 2.3, 0.9,
		Color3.fromRGB(138, 132, 124), Enum.Material.Slate)
	for _, wx in ipairs({ -37.5, -22.5, -10.5, 10.5, 22.5, 37.5 }) do
		box("WinMuntinV", wx, 8.5, -74.85, 0.45, 12.6, 0.35, TIMBER, Enum.Material.Wood)
		box("WinMuntinH", wx, 8.5, -74.85, 11.5, 0.45, 0.35, TIMBER, Enum.Material.Wood)
		box("WinSill", wx, 2.15, -74.5, 13, 0.6, 1.3, CREAM, Enum.Material.Marble)
		box("WinSnowBox", wx, 2.75, -74.3, 11, 0.7, 1.7, SNOWC, Enum.Material.Snow)
	end
	-- wreaths on the outer piers
	for _, wx in ipairs({ -45.5, 45.5 }) do
		part("Wreath", Vector3.new(4.6, 0.9, 4.6),
			CFrame.new(wx, 12.5, -74.2) * CFrame.Angles(math.pi / 2, 0, 0),
			Color3.fromRGB(46, 130, 76), Enum.Material.Grass, "Cyl")
		for i = 0, 5 do
			local a = i / 6 * math.pi * 2
			part("WreathBerry", Vector3.new(0.8, 0.8, 0.8),
				CFrame.new(wx + math.cos(a) * 1.9, 12.5 + math.sin(a) * 1.9, -73.7),
				Color3.fromRGB(220, 60, 60), Enum.Material.SmoothPlastic, "Ball")
		end
	end
	-- chimney with snow cap + hanging sign bracket
	box("Chimney", 34, 29.5, -100, 5.5, 8, 5.5,
		Color3.fromRGB(150, 92, 76), Enum.Material.Brick)
	box("ChimneyCap", 34, 33.8, -100, 7, 0.9, 7, SNOWC, Enum.Material.Snow)
	box("SignBracket", -30, 17.5, -72.6, 0.5, 0.5, 4.6, TIMBER, Enum.Material.Wood)
	box("HangingSign", -30, 14.9, -70.6, 10, 4.8, 0.45,
		Color3.fromRGB(44, 96, 84), Enum.Material.Wood)
	box("HangingSignSnow", -30, 17.55, -70.6, 10.4, 0.55, 1.0, SNOWC, Enum.Material.Snow)
	print(string.format("FACADE pass parts=%d", n))
end)()

-- Crew C detail: salt-bag pallet by spawn (pallet slats + stacked
-- bags with stripe + scoop; decor only, no prompt/sign).
do
	local g = model(worldRoot, "CrewCSaltPallet")
	local woodC, bagC = Color3.fromRGB(150, 108, 66), Color3.fromRGB(240, 150, 40)
	for i = 0, 4 do
		box(g, -14, 0.55, 58.4 + i * 0.85, 5.2, 0.28, 0.62, woodC,
			Enum.Material.WoodPlanks, 0, { name = "PalletSlat", query = false, shadow = true })
	end
	for lvl = 0, 2 do
		for i = 0, 2 do
			local bx, bz = -15.6 + i * 1.65, 60.1 + (lvl % 2) * 0.25
			local by = 1.25 + lvl * 1.05
			box(g, bx, by, bz, 1.55, 0.95, 2.6, bagC,
				Enum.Material.Fabric, (i - 1) * 4, { name = "SaltBag", query = false, shadow = true })
			box(g, bx, by + 0.5, bz, 1.57, 0.1, 0.7, Color3.fromRGB(250, 246, 238),
				Enum.Material.Fabric, (i - 1) * 4, { name = "SaltBagStripe", query = false })
		end
	end
	box(g, -11.6, 0.95, 61.6, 0.22, 1.9, 0.22, woodC,
		Enum.Material.Wood, 0, { name = "ScoopHandle", query = false })
	box(g, -11.6, 0.3, 62.15, 0.95, 0.18, 1.15, Color3.fromRGB(200, 205, 212),
		Enum.Material.Metal, 0, { name = "ScoopBlade", query = false, shadow = true })
end


-- Crew C detail: snowball crate east of the salt-bag pallet
-- (-9.3,60.6; spawn corridor x~0 clear). Slatted crate, stacked
-- snowballs with sparkle caps, one loose ball + mitten pair on
-- the rim; decor only, no prompt/sign.
do
	local g = model(worldRoot, "CrewCSnowballCrate")
	local woodC = Color3.fromRGB(150, 108, 66)
	local cx, cz = -9.3, 60.6
	for lvl = 0, 1 do
		for _, sgn in ipairs({ -1, 1 }) do
			box(g, cx, 0.55 + lvl * 0.85, cz + sgn * 1.15, 3.4, 0.34, 0.26, woodC,
				Enum.Material.WoodPlanks, 0, { name = "SnowCrateSlat", query = false, shadow = true })
			box(g, cx + sgn * 1.6, 0.55 + lvl * 0.85, cz, 0.26, 0.34, 2.5, woodC,
				Enum.Material.WoodPlanks, 0, { name = "SnowCrateSlat", query = false })
		end
	end
	box(g, cx, 0.16, cz, 3.4, 0.24, 2.5, Color3.fromRGB(134, 96, 58),
		Enum.Material.WoodPlanks, 0, { name = "SnowCrateBase", query = false })
	for i = 0, 5 do
		box(g, cx - 1.05 + (i % 3) * 1.05, 1.55, cz - 0.55 + math.floor(i / 3) * 1.1,
			0.95, 0.9, 0.95, Color3.fromRGB(246, 250, 255), Enum.Material.Snow, i * 24,
			{ name = "CrateSnowball", query = false, shadow = true, shape = Enum.PartType.Ball })
	end
	box(g, cx, 2.35, cz, 0.95, 0.9, 0.95, Color3.fromRGB(246, 250, 255),
		Enum.Material.Snow, 0, { name = "TopSnowball", query = false, shape = Enum.PartType.Ball })
	box(g, cx - 2.3, 0.48, cz + 0.9, 0.95, 0.9, 0.95, Color3.fromRGB(246, 250, 255),
		Enum.Material.Snow, 0, { name = "LooseSnowball", query = false, shadow = true, shape = Enum.PartType.Ball })
	for _, sgn in ipairs({ -1, 1 }) do
		box(g, cx + sgn * 1.85, 1.75, cz - 1.15, 0.55, 0.85, 0.28,
			Color3.fromRGB(196, 52, 64), Enum.Material.Fabric, sgn * 18,
			{ name = "RimMitten", query = false })
	end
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
-- (board/shop prompts, buy radius via CONFIG.ShopPos, trophy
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
		-- Detail round: hub ground/hedges/paths were flat SmoothPlastic
		-- long boxes (the most-seen surfaces in the compact hub). Now
		-- themed material + procedural TexKind, rounded hedge caps.
		-- Same part count; caps are visual-only, hedge bases collide.
		local function slab(name, x, y, z, sx, sy, sz, color, yaw, mat, tex, shape)
			local p = Instance.new("Part")
			p.Name = name
			p.Size = Vector3.new(sx, sy, sz)
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, yaw or 0, 0)
			p.Color = color
			p.Material = mat or Enum.Material.SmoothPlastic
			if shape then p.Shape = shape end
			if tex then pcall(function() p:SetAttribute("TexKind", tex) end) end
			p.Anchored = true
			p.CanCollide = true
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			p.Parent = g
			return p
		end
		local cx, cz = (rect[1] + rect[3]) / 2, (rect[2] + rect[4]) / 2
		local w, d = rect[3] - rect[1], rect[4] - rect[2]
		slab("CompactGround", cx, -0.62, cz, w + 4, 1, d + 4, groundColor, 0, Enum.Material.Snow, "snow")
		slab("HedgeN", cx, 1.1, rect[2], w, 2.2, 2, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		slab("HedgeS", cx, 1.1, rect[4], w, 2.2, 2, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		slab("HedgeW", rect[1], 1.1, cz, 2, 2.2, d, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		slab("HedgeE", rect[3], 1.1, cz, 2, 2.2, d, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		for _, cap in ipairs({
			slab("HedgeTopN", cx, 2.05, rect[2], w, 2.1, 2.1, hedgeColor, 0, Enum.Material.Snow, "snow", Enum.PartType.Cylinder),
			slab("HedgeTopS", cx, 2.05, rect[4], w, 2.1, 2.1, hedgeColor, 0, Enum.Material.Snow, "snow", Enum.PartType.Cylinder),
			slab("HedgeTopW", rect[1], 2.05, cz, d, 2.1, 2.1, hedgeColor, math.pi / 2, Enum.Material.Snow, "snow", Enum.PartType.Cylinder),
			slab("HedgeTopE", rect[3], 2.05, cz, d, 2.1, 2.1, hedgeColor, math.pi / 2, Enum.Material.Snow, "snow", Enum.PartType.Cylinder),
		}) do cap.CanCollide = false; cap.CanQuery = false; cap.CastShadow = false end
		for _, seg in ipairs(paths) do
			local ax, az, bx, bz = seg[1], seg[2], seg[3], seg[4]
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			if len > 4 then
				local p = slab("CompactPath", (ax + bx) / 2, 0.07, (az + bz) / 2,
					6, 0.14, len, pathColor, math.atan2(bx - ax, bz - az),
					Enum.Material.Ice, "frost")
				p.CanCollide = false; p.CanQuery = false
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
	-- SNOW: spawn (0,66) board (20,56); winter shop was (0,-90),
	-- trophy hall x82..126, salt shed/plow/frozen park far out,
	-- 3.7k pine scatter. Rect 170x140.
	local RECT = { -85, -50, 85, 90 }
	local world = findPath("SnowShovelWorld")
	local hub = findPath("SnowShovelWorld/Hub")
	killRoot("RefBarMarket")
	killRoot("DeepDetail")
	killRoot("WorkerCDetail")
	killRoot("FacadePass")
	for _, n in ipairs({ "FrozenPark", "SaltShed", "PlowTruck", "RankBoard" }) do
		killPath("SnowShovelWorld/Hub/" .. n)
	end
	-- winter shop south to the plaza (sign -> (0,7), ShopPos and
	-- prompt re-pointed in source); shopkeeper + salt bin ride along
	shiftNpcsInRect(npcs, { -50, -120, 50, -60 }, 0, 80)
	movePath("SnowShovelWorld/Hub/WinterShop", 0, 80)
	-- trophy hall east of the board
	movePath("SnowShovelWorld/TrophyHall", -48, 0)
	-- one sign per building/station
	killSignClutter(world)
	killSignTexts(world, {
		["SNOWBLOWER"] = true, ["GEAR WALL"] = true, ["HOT COCOA"] = true,
		["SALT"] = true, ["FUTURE LOT"] = true, ["CREW RANKS"] = true,
		["QUICK ~5 MIN"] = true, ["SHOVELS"] = true, ["SALT GEAR"] = true,
		["BLOWERS"] = true, ["AURORA CREW"] = true, ["PLOW YARD"] = true,
		["WARMING GAZEBO"] = true, ["SALT SHED"] = true,
	})
	-- pine forest + snow scatter: cull outside, thin hard inside,
	-- keep the plaza/corridors readable
	killNamed(world, { BuntingFlag = true, BuntingString = true })
	thin(world, { ArrivalBank = true }, 2)
	cullOutside(world, RECT)
	thinModels(world, { SnowPine = 3, SnowCar = 2, Streetlight = 2 })
	thin(world, { Drift = true, Speckle = true, SlushTrack = true,
		PlowChunk = true, Joint = true, StringBulb = true, StringWire = true }, 3)
	clearCorridor(world, 0, 66, 20, 58, 4.5)
	clearCorridor(world, 0, 66, 0, 16, 5)
	clearCorridor(world, 20, 58, 52, 56, 4.5)
	clearCorridor(world, 0, 66, -24, 59, 4)
	clampNpcs(npcs, RECT)
	compactVehicles(R5.list, RECT)
	clampSlabs(world, RECT)
	finishHub(RECT, Color3.fromRGB(240, 248, 255), Color3.fromRGB(36, 132, 94),
		Color3.fromRGB(206, 222, 236),
		{ { 0, 66, 20, 58 }, { 0, 66, 0, 18 }, { 20, 58, 52, 56 }, { 0, 66, -24, 59 } })
	report("snow", RECT)
end)()

----------------------------------------------------------------------
-- Crew B hero model: salt spreader cart + shovel rack
-- Decorative only (no seat/prompt/collide/query/shadow), off the
-- spawn corridor, vibrant, unique TexKind panel. Vehicles stay
-- parked props (Bobby Jan 1).
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	local m = Instance.new("Model"); m.Name = "CrewBSaltCart"; m.Parent = ws
	local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape, tex)
		local p = Instance.new("Part")
		p.Name = name; p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		p.Color = Color3.fromRGB(r, g, b)
		p.Material = mat or Enum.Material.SmoothPlastic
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

	local cx, cz = 32, 80
	-- frost panel backdrop (unique texture read at spawn)
	B("CrewBFrostPanel", 13, 6.5, 0.5, cx, 4.4, cz + 4.6, 168, 216, 248, Enum.Material.Ice, 0, 0, nil, "frost")
	B("CrewBFrostFrame", 13.6, 0.55, 0.7, cx, 7.9, cz + 4.6, 30, 96, 140, Enum.Material.WoodPlanks)
	for _, dx in ipairs({ -6.2, 6.2 }) do
		B("CrewBFrostPost", 0.6, 8.2, 0.6, cx + dx, 4.1, cz + 4.6, 30, 96, 140, Enum.Material.Wood)
	end
	-- spreader hopper: tapered stack + salt mound + spinner disc
	B("CrewBHopperLow", 3.4, 1.6, 3.4, cx - 2.6, 2.5, cz, 255, 140, 40, Enum.Material.SmoothPlastic)
	B("CrewBHopperMid", 4.4, 1.5, 4.4, cx - 2.6, 4.0, cz, 255, 166, 64, Enum.Material.SmoothPlastic)
	B("CrewBHopperRim", 4.9, 0.45, 4.9, cx - 2.6, 4.95, cz, 214, 92, 30, Enum.Material.SmoothPlastic)
	for i = 0, 6 do
		local a = i / 7 * math.pi * 2
		B("CrewBSaltMound", 1.7, 1.1, 1.7, cx - 2.6 + math.cos(a) * 1.15, 5.45, cz + math.sin(a) * 1.15,
			250, 252, 255, Enum.Material.Snow, 0, 0, Enum.PartType.Ball)
	end
	B("CrewBSaltPeak", 2.2, 1.5, 2.2, cx - 2.6, 5.8, cz, 255, 255, 255, Enum.Material.Snow, 0, 0, Enum.PartType.Ball)
	B("CrewBSpinner", 0.35, 3.6, 3.6, cx - 2.6, 1.35, cz, 64, 72, 84, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		B("CrewBSaltGrain", 0.4, 0.4, 0.4, cx - 2.6 + math.cos(a) * 2.6, 0.75, cz + math.sin(a) * 2.6,
			245, 250, 255, Enum.Material.Neon, 0, 0, Enum.PartType.Ball)
	end
	-- wheels + push handle (parked cart, no seat/prompt)
	for _, dz in ipairs({ -2.1, 2.1 }) do
		B("CrewBCartWheel", 0.55, 2.5, 2.5, cx - 2.6, 1.25, cz + dz, 36, 40, 48, Enum.Material.Rubber, 0, 0, Enum.PartType.Cylinder)
		B("CrewBCartHub", 0.7, 0.9, 0.9, cx - 2.6, 1.25, cz + dz, 255, 199, 44, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	end
	B("CrewBCartHandle", 4.6, 0.32, 0.32, cx + 1.2, 3.6, cz - 1.5, 64, 72, 84, Enum.Material.Metal, 0, -18)
	B("CrewBCartHandle", 4.6, 0.32, 0.32, cx + 1.2, 3.6, cz + 1.5, 64, 72, 84, Enum.Material.Metal, 0, -18)
	B("CrewBCartGrip", 0.35, 0.35, 3.3, cx + 3.3, 4.35, cz, 214, 48, 72, Enum.Material.Rubber)
	-- shovel rack: three vibrant shovels leaning on a rail
	B("CrewBRackRail", 6.4, 0.4, 0.4, cx + 4.6, 3.4, cz + 2.8, 30, 96, 140, Enum.Material.Wood)
	local shovels = { { 255, 92, 60 }, { 52, 199, 123 }, { 80, 170, 255 } }
	for i, col in ipairs(shovels) do
		local x = cx + 2.6 + (i - 1) * 2.1
		B("CrewBShovelShaft", 0.3, 4.6, 0.3, x, 2.5, cz + 2.2, 196, 150, 96, Enum.Material.Wood, 0, 14)
		B("CrewBShovelBlade", 1.55, 1.9, 0.28, x - 0.55, 0.95, cz + 2.2, col[1], col[2], col[3], Enum.Material.SmoothPlastic, 0, 14)
		B("CrewBShovelGrip", 1.0, 0.3, 0.3, x + 0.62, 4.72, cz + 2.2, col[1], col[2], col[3], Enum.Material.Rubber, 0, 14)
	end

end)()

----------------------------------------------------------------------
-- Crew B detail: snow cannon (SW plaza, off spawn/shop corridors)
-- Hero hook (Snow lacked one): ServerStorage/MuseModels/<name>
-- replaces the part-built fallback; clone is decorative only
-- (scripts/prompts/seats stripped, anchored, non-collide/query).
----------------------------------------------------------------------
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
	print("[hero] " .. tostring(name) .. " unavailable - part-built fallback in use (info only)")
	return nil
end
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("SnowCannon", ws, CFrame.new(-34, 0, 80)) then return end
	local m = Instance.new("Model"); m.Name = "CrewBSnowCannon"; m.Parent = ws
	local function B(name, sx, sy, sz, x, y, z, r, g, b, mat, ry, rz, shape, tex)
		local p = Instance.new("Part")
		p.Name = name; p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(ry or 0), math.rad(rz or 0))
		p.Color = Color3.fromRGB(r, g, b)
		p.Material = mat or Enum.Material.SmoothPlastic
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
	local cx, cz = -34, 80
	B("CrewBCannonPad", 12, 0.45, 9, cx, 0.35, cz, 168, 216, 248, Enum.Material.Ice, 0, 0, nil, "frost")
	-- tripod + yoke
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2 + 0.5
		B("CrewBCannonLeg", 0.55, 5.6, 0.55, cx + math.cos(a) * 2.1, 2.6, cz + math.sin(a) * 2.1,
			30, 96, 140, Enum.Material.Metal, 0, math.cos(a) * 22)
		B("CrewBCannonFoot", 1.6, 0.35, 1.6, cx + math.cos(a) * 3.3, 0.65, cz + math.sin(a) * 3.3,
			255, 140, 40, Enum.Material.Metal)
	end
	B("CrewBCannonYoke", 1.1, 2.4, 1.1, cx, 5.2, cz, 52, 58, 66, Enum.Material.Metal)
	-- barrel (separate named part) aimed up-left, ring ribs + nozzle ring
	B("CrewBCannonBarrel", 7.6, 4.3, 4.3, cx - 0.8, 7.6, cz, 64, 170, 235, Enum.Material.Metal, 0, 24, Enum.PartType.Cylinder)
	for i = 0, 3 do
		B("CrewBCannonRib", 0.5, 4.75, 4.75, cx - 3.6 + i * 1.9, 8.75 - i * 0.8, cz,
			i % 2 == 0 and 255 or 30, i % 2 == 0 and 176 or 96, i % 2 == 0 and 48 or 140,
			Enum.Material.Metal, 0, 24, Enum.PartType.Cylinder)
	end
	B("CrewBCannonNozzleRing", 0.7, 4.9, 4.9, cx - 4.35, 9.15, cz, 255, 92, 60, Enum.Material.Metal, 0, 24, Enum.PartType.Cylinder)
	-- fan hub + blades inside the mouth (separate named moving parts)
	B("CrewBCannonFanHub", 0.8, 1.4, 1.4, cx - 4.5, 9.25, cz, 52, 58, 66, Enum.Material.Metal, 0, 24, Enum.PartType.Cylinder)
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		B("CrewBCannonFanBlade", 0.28, 2.6, 0.85, cx - 4.55, 9.25 + math.sin(a) * 1.35, cz + math.cos(a) * 1.35,
			220, 244, 255, Enum.Material.Metal, 0, math.deg(a))
	end
	for i = 0, 7 do -- nozzle studs around the ring
		local a = i / 8 * math.pi * 2
		B("CrewBCannonNozzle", 0.55, 0.55, 0.55, cx - 4.7, 9.25 + math.sin(a) * 2.25, cz + math.cos(a) * 2.25,
			255, 214, 90, Enum.Material.Neon, 0, 0, Enum.PartType.Ball)
	end
	-- motor box, hose coil, snow spray puffs drifting from the mouth
	B("CrewBCannonMotor", 3.0, 2.4, 2.6, cx + 3.4, 6.4, cz, 255, 140, 40, Enum.Material.Metal)
	B("CrewBCannonMotorVent", 2.4, 0.35, 2.0, cx + 3.4, 7.75, cz, 52, 58, 66, Enum.Material.Metal)
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		B("CrewBCannonHose", 0.5, 0.5, 0.5, cx + 4.6 + math.cos(a) * 1.5, 1.5 + math.sin(a) * 1.5, cz + 3.2,
			34, 38, 46, Enum.Material.Rubber, 0, 0, Enum.PartType.Ball)
	end
	for i = 1, 7 do
		local t = i / 7
		B("CrewBCannonSpray", 1.1 + t * 2.2, 0.9 + t * 1.6, 1.1 + t * 2.2,
			cx - 5.2 - t * 6.5, 9.6 + t * 2.6 - t * t * 3.4, cz + math.sin(i * 2.1) * 1.3,
			250, 252, 255, Enum.Material.Snow, 0, 0, Enum.PartType.Ball)
	end
end)()
