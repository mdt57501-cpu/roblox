--!nonstrict
--[[
	Mining Simulator -- SERVER (single Script, ServerScriptService)
	Hub mining town + PRIVATE mine sites (template: Pressure Wash v8
	hub/site architecture). Taking a contract builds your own copy of
	the quarry / cave in a far slot (16 base, auto-expanding to 32),
	teleports only you there, tears it down on finish/leave/quit.
	Two players on the same contract get independent sites/rock.

	VERB (never walk-over-tile): weak-point pickaxe. Aim the crosshair
	at a glowing crack point on a faceted rock face, HOLD to run the
	power meter, RELEASE in the sweet zone for a PERFECT hit that
	cracks a chunk off with debris. Off-sweet = good/glancing. Aim
	quality matters: dead-center on the crack pays, edge hits glance.
	Cleared faces drop physical ore chunks: click a chunk to pick it
	up (backpack cap), click the rail cart to load it, send the cart
	down the rails to the tipple to get paid at the assayer's daily
	price. Cave-in warning zones in the deep mines: dust, rumble
	toast, red ring -- get out or shore the zone up with timber
	support beams first. Drill is the late-game hold-to-bore tool (hold LEFT MOUSE on a
	crack; no timing, heat-limited, no perfect chunks). Controls
	standard: core verb = Left Mouse, hold-E = shop/exit signs.

	Mixed tiers, either removable via CONFIG.EnabledTiers:
	QUICK surface quarries (~5-7 min) + BIG deep cave systems
	(~34-42 min starter/mid gear, simulation -- see duration_sim.py).
	Save/resume exact: per-node remaining HP, cart load, backpack,
	loose chunks, shored zones, zone bonus all persist per contract.
	No external asset IDs, no uploaded textures: parts, built-in
	materials, SurfaceGuis only. Procedural texture = material +
	shade jitter + patterned detail geometry (TEXTURE-AUDIT.md).

	Remote contract (ReplicatedStorage/Remotes):
	  Swing(nodeId, weakIdx, power01, aim01)   client -> server
	  DrillTick(nodeId, weakIdx)               client -> server
	  PickupOre(chunkId) / DepositOre() / SendCart() / CallCart(stopIdx)
	  CartInput(...)  kept for client load only; Jan 1: cart is
	  load/send automation, nobody rides it (no ride prompt/HUD)
	  InstallBeam(zoneIdx)                     client -> server
	  BuyUpgrade(id) / TakeJob(jobId) / FinishJob() / LeaveJob()
  WorkerAction("hire"|"fire"|"assign", workerId)  real server crew
	  StateUpdate(table)  server -> client (location hub|site, job,
	    jobs[], shop[], prices, backpack/cart, combo, cave warning)
	  Toast(string)       server -> client
	  SwingFX(player, pos, quality, oreKind)   server -> all clients
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	EnabledTiers = { big = true, quick = true }, -- flip one off: tier gone
	SwingCooldown = 0.55,
	DrillTickInterval = 0.32,
	SweetLo = 0.72, SweetHi = 0.88,   -- perfect power window
	GoodLo = 0.48, GoodHi = 0.97,
	BaseDamage = 1.4,
	PerfectMult = 2.2, GoodMult = 1.2, GlanceMult = 0.5,
	ReachStuds = 17,                  -- must stand near the face
	FinishMinPct = 80,
	BonusZonePct = 90, BonusPayMult = 1.15,
	AutosaveInterval = 120,
	DataStoreName = "MiningSim_v1",
	SaveVersion = 1,
	ProgressSaveMinInterval = 8,
	MaxNPCs = 24,             -- perf cap: hub cast + one foreman per live mine
	MaxConcurrentBigSites = 6, -- wave 4 perf cap: caves ~5.1k parts (round-9 sampled, top risk);
	                         -- beyond this, BIG caves queue FIFO (QUICK quarries always allowed)
	MaxBigQueue = 16,
	CartRide = { MaxToTipple = 30, MaxDeep = 22, Accel = 18, RevAccel = 14,
		Brake = 42, Drag = 7 }, -- legacy ride tuning, unreachable (Jan 1 no-ride)
	-- ROUND 6 CO-OP (OFF default; Workspace attribute CoopEnabled=true
	-- overrides). Solo path unchanged: members={owner}, no invites.
	-- Shared backpack/cart/loose (owner gear caps), equal pay split
	-- (remainder owner), owner-only finish, partner detach / owner
	-- promote on leave. See COOP-DESIGN.md.
	Coop = { Enabled = false, MaxMembers = 2, PaySplit = "equal",
		InviteCooldown = 5, InviteExpireSeconds = 45, DeclineCooldown = 20 },
	Vehicle = { PassengerSeat = false, AutoReturnSeconds = 0 }, -- Jan 1: no seats, cart rolls itself
	Prestige = { Enabled = false, MinLevel = 12, PayMultPer = 0.05, MaxMult = 1.5 },
	Seasons = { Enabled = false, Variant = "winter-gem-festival",
		PartCap = 300 }, -- round 7 first season, flag OFF, toggleable
	-- Round 8. Second season OFF like the first (attribute
	-- Seasonal2Enabled). Day/night + weather OFF by default
	-- (attributes DayNightEnabled / WeatherEnabled): shipped dusk
	-- hub stays readable; clock clamps 6.2-19.8 with an ambient
	-- floor, work lights come on at dusk, caves keep their own
	-- lantern lighting. Weather is visual-only, client-rendered
	-- (surface rain / cave dust), part-capped.
	SecondSeason = { Enabled = false, Name = "Spring Thaw Festival",
		PartCap = 300 },
	DayNight = { Enabled = false, CycleMinutes = 16,
		MinClock = 6.2, MaxClock = 19.8 },
	Weather = { Enabled = false, Kind = "rain-or-dust", ClientPartCap = 110 },
	TrophyHall = { PartCap = 340 },
	Contracts = { DailyReward = 450, WeeklyReward = 2600 },
	HubSpawn = Vector3.new(0, 3.2, 64),
	ShopPos = Vector3.new(-34, 4, 6), ShopBuyRadius = 72, -- Crew C: spawn (0,64) is 67 studs out; 40 made the 600 starter-grant SHOP buy fail at spawn despite READY/next-buy HUD (location==hub gate still bars site buys)
}

-- Hero/model fallback logging (Bobby Jan 1: no orange warn spam):
-- print info ONCE per model name per session. Any hero/generated
-- model rejection that falls back to the part-built version must
-- route through here, never warn(). On CONFIG: local-register cap.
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

-- CREW (real, persisted; Snow/PW pattern): stats/wages match the
-- WORKERS cards. Server-owned rigs chop real faces (FACE) or haul
-- loose chunks into the cart (CART); PLAZA/SHOP rest at the hub.
-- Wage is charged ONLY at finish, only for crew who actually worked
-- this contract (faces cleared or chunks carted, tracked on the
-- instance + saved progress, so firing/leaving cannot dodge it):
-- QUICK = asking wage, BIG = wage x6 (long job), total capped at
-- 35% of the owner's share so wages can never softlock/negative a
-- payday. Hiring/firing/assigning is free. FACE crew stop at 92%
-- mined so the player lands the finish/tip (never 100% for them).
CONFIG.WorkerCap = 3
CONFIG.WorkerStations = { "FACE", "CART", "PLAZA", "SHOP" }
CONFIG.WorkerDefs = {
	{ id = 1, name = "Pete Alvarez", role = "Miner", stars = 3, speed = 62, skill = 74, stamina = 80, wage = 110 },
	{ id = 2, name = "June Park", role = "Hauler", stars = 4, speed = 88, skill = 66, stamina = 72, wage = 130 },
	{ id = 3, name = "Old Hank", role = "Miner", stars = 5, speed = 48, skill = 95, stamina = 58, wage = 180 },
	{ id = 4, name = "Rosa Diaz", role = "Sorter", stars = 3, speed = 70, skill = 82, stamina = 64, wage = 120 },
	{ id = 5, name = "Ben Carter", role = "Hauler", stars = 2, speed = 76, skill = 52, stamina = 90, wage = 90 },
	{ id = 6, name = "Mia Chen", role = "Sorter", stars = 4, speed = 66, skill = 90, stamina = 70, wage = 150 },
}
function CONFIG.workerDefaultStation(def)
	return def.role == "Hauler" and "CART" or "FACE"
end
function CONFIG.cleanCrew(raw)
	local out, seen = {}, {}
	if type(raw) ~= "table" then return out end
	for _, e in ipairs(raw) do
		if #out >= CONFIG.WorkerCap then break end
		local id = type(e) == "table" and math.floor(tonumber(e.id) or 0) or 0
		local def = CONFIG.WorkerDefs[id]
		if def and def.id == id and not seen[id] then
			seen[id] = true
			local station = CONFIG.workerDefaultStation(def)
			for _, s in ipairs(CONFIG.WorkerStations) do
				if e.station == s then station = s end
			end
			out[#out + 1] = { id = id, station = station }
		end
	end
	return out
end
-- inst.workerWorked[id] = faces cleared + chunks carted this contract
function CONFIG.crewWageDue(inst, ownerShare)
	local worked = (inst and inst.workerWorked) or {}
	local mult = (inst and inst.def and inst.def.tier == "big") and 6 or 1
	local due, names = 0, {}
	for id, n in pairs(worked) do
		local def = CONFIG.WorkerDefs[id]
		if def and def.id == id and (tonumber(n) or 0) > 0 then
			due += def.wage * mult; names[#names + 1] = def.name
		end
	end
	table.sort(names)
	return math.min(due, math.floor(math.max(ownerShare or 0, 0) * 0.35)), names
end

-- Round 8 accessibility: every ore carries a shape name + marker
-- geometry, so ore type never depends on color alone.
-- coal = square, copper = disc, gold = star, gem = diamond.
local ORES = {
	coal   = { name = "Coal",   shape = "square",  price = 14,  color = Color3.fromRGB(28, 26, 32),   glow = Color3.fromRGB(90, 80, 110),  mat = Enum.Material.Slate,   refl = 0.35 },
	copper = { name = "Copper", shape = "disc",    price = 26,  color = Color3.fromRGB(196, 110, 58), glow = Color3.fromRGB(255, 160, 80),  mat = Enum.Material.Metal,   refl = 0.25 },
	gold   = { name = "Gold",   shape = "star",    price = 45, color = Color3.fromRGB(242, 196, 64), glow = Color3.fromRGB(255, 226, 120), mat = Enum.Material.Metal,   refl = 0.45 },
	gem    = { name = "Gem",    shape = "diamond", price = 85, color = Color3.fromRGB(86, 220, 230), glow = Color3.fromRGB(170, 250, 255), mat = Enum.Material.Glass,   refl = 0.6 },
}
local ORE_KINDS = { "coal", "copper", "gold", "gem" }
local function oreTag(kind) -- "star Gold" for text surfaces
	local d = ORES[kind]
	return d and (d.shape .. " " .. d.name) or tostring(kind)
end
-- assayer daily price swing, seeded by UTC day: 0.85x .. 1.30x
local function orePrices()
	local day = math.floor(os.time() / 86400)
	local out = {}
	for kind, def in pairs(ORES) do
		local r = Random.new(day * 131 + #kind * 17 + string.byte(kind, 1))
		out[kind] = math.floor(def.price * (0.85 + r:NextNumber() * 0.45) + 0.5)
	end
	return out
end

-- Contracts. nodes = rock faces; hp = total face HP (split over 3
-- crack weak-points); yield = ore chunks per cleared face.
local JOB_DEFS = {
	-- QUICK: surface quarries / outcrops, daylight, one unstable face
	{ id = "coal_quarry", tier = "quick", kind = "quarry", ore = "coal",
	  name = "Coal Creek Quarry", nodes = 13, hp = 14, yield = 3, pay = 900,
	  level = 1, zones = 2, unstable = { 2 }, desc = "Open-pit coal seam above the creek. Learn the crack timing." },
	{ id = "copper_outcrop", tier = "quick", kind = "quarry", ore = "copper",
	  name = "Copper Outcrop", nodes = 14, hp = 14, yield = 3, pay = 1500,
	  level = 2, zones = 2, unstable = { 2 }, desc = "Green-stained copper showing in a terraced pit." },
	{ id = "gold_bank", tier = "quick", kind = "quarry", ore = "gold",
	  name = "Sunwash Gold Bank", nodes = 11, hp = 13, yield = 2, pay = 1900,
	  level = 3, zones = 2, unstable = { 1 }, desc = "Gold veins in a sun-baked river bluff. Watch the loose bank." },
	{ id = "gem_pocket", tier = "quick", kind = "quarry", ore = "gem",
	  name = "Gem Pocket Dig", nodes = 10, hp = 16, yield = 2, pay = 2600,
	  level = 4, zones = 2, unstable = { 2 }, desc = "A shallow pocket of crystal. Hard rock, rich chunks." },
	-- BIG: deep cave systems, zoned chambers, lantern light, cave-ins
	{ id = "coal_deep", tier = "big", kind = "cave", ore = "coal",
	  name = "Old Coal Deep", nodes = 50, hp = 26, yield = 3, pay = 9000,
	  level = 2, zones = 5, unstable = { 3, 5 }, desc = "Five chambers under the hill. Timber the bad roof or run." },
	{ id = "copper_gallery", tier = "big", kind = "cave", ore = "copper",
	  name = "Copper Gallery", nodes = 50, hp = 26, yield = 3, pay = 13000,
	  level = 4, zones = 5, unstable = { 2, 4 }, desc = "A flooded gallery, copper veins in every wall." },
	{ id = "goldmother", tier = "big", kind = "cave", ore = "gold",
	  name = "Goldmother Deep", nodes = 50, hp = 27, yield = 3, pay = 19000,
	  level = 6, zones = 5, unstable = { 3, 5 }, desc = "The mother lode. Deep, dark, and the roof talks back." },
	{ id = "crystal_hollow", tier = "big", kind = "cave", ore = "gem",
	  name = "Crystal Hollow", nodes = 48, hp = 28, yield = 2, pay = 24000,
	  level = 8, zones = 5, unstable = { 2, 5 }, desc = "Crystal clusters in black rock. Slow faces, huge chunks." },
}

local PICK_MULT  = { [0] = 1.0, 1.25, 1.55, 1.9, 2.3 }
local PICK_PRICE = { 600, 2000, 5500, 14000 }
local PICK_NAME  = { [0] = "Rusty Pick", "Steel Pick", "Reinforced Pick", "Carbide Pick", "Titan Pick" }
local PACK_CAP   = { [0] = 8, 12, 17, 24 }
local PACK_PRICE = { 500, 1800, 5000 }
local CART_CAP   = { [0] = 30, 45, 65 }
local CART_PRICE = { 1600, 5500 }
local LAMP_RANGE = { [0] = 26, 36, 48 }
local LAMP_PRICE = { 450, 1300 }
local BOOT_SPEED = { [0] = 16, 19, 22 }
local BOOT_PRICE = { 700, 2400 }
local DRILL_PRICE = 16000
local GILDED_PRICES = { 6000, 12000, 24000, 48000, 96000 } -- late sink, cosmetic
local TIMBER_PRICE = 250 -- +3 support beams, repeatable

-- wave 3: steeper curve (was 45+30/lv: one QUICK contract -> lv3,
-- gates meaningless). First QUICK (~166 XP) -> lv2.
local function xpForNext(level) return 80 + (level - 1) * 55 end

---------------------------------------------------------------- SERVICES
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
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
for _, name in ipairs({ "Swing", "DrillTick", "PickupOre", "DepositOre",
	"SendCart", "CallCart", "InstallBeam", "BuyUpgrade", "TakeJob",
	"FinishJob", "LeaveJob", "StateUpdate", "Toast", "SwingFX", "OpenPanel", "SetSoundPrefs", "CartInput", "CoopInvite", "CoopRespond", "CoopCancel", "CoopLeave", "Prestige", "RequestState", "WorkerAction" }) do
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
worldRoot.Name = "MiningWorld"
worldRoot.Parent = Workspace
local world = worldRoot -- builders parent here; site builds swap it

local playerData = {}
local toast, broadcastState, leaveJobFn
local npcs = {}        -- animated figures {model parts..., home, phase, walk}
local drips = {}       -- cave droplets {part, top, bottom, speed, owner}
local activeInstances = {}
local bigQueue = {} -- wave 4 FIFO {player=, jobId=} waiting for a cave slot
local R7 = { coopDeclines = {} } -- round 7 state in one local (register headroom)
-- Round 8 registry: second-season model, work-light heads, clock/phase.
local R8 = { season2Model = nil, workLights = {}, clock = 16.4,
	phase = "day", npcSpeed = 1, dayNightOn = false, weatherOn = false,
	pollAt = 0, litApplied = nil, phaseApplied = nil, clockDir = 1 }
local function bigSiteCount() local n = 0; for _, inst in ipairs(activeInstances) do if inst.def.tier == "big" then n += 1 end end; return n end
local function queuePosOf(player) for i, q in ipairs(bigQueue) do if q.player == player then return i end end; return nil end

---------------------------------------------------------------- HELPERS
local rng = Random.new(20261231)
local partCount = 0
local OFF = { x = 0, z = 0 } -- site relocation offset, applied in P()
local function setOff(x, z) OFF.x, OFF.z = x, z end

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
local TEXTURED = {}
for _, m in ipairs({ "Concrete", "Asphalt", "Brick", "Wood", "WoodPlanks",
	"Grass", "Slate", "Ground", "Sand", "Marble", "Fabric", "Metal",
	"Rubber", "Rock", "Cobblestone", "Granite", "Pebble" }) do
	TEXTURED[m] = true
end
local function jitter(c, amt)
	local f = 1 + (rng:NextNumber() * 2 - 1) * (amt or 0.07)
	return Color3.new(math.min(1, c.R * f), math.min(1, c.G * f), math.min(1, c.B * f))
end
local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

-- core part factory. shape: "box"|"wedge"|"corner"|"ball"|"cyl"
local function P(parent, name, shape, sx, sy, sz, x, y, z, color, mat, o)
	o = o or {}
	local class = "Part"
	if shape == "wedge" then class = "WedgePart"
	elseif shape == "corner" then class = "CornerWedgePart" end
	local p = Instance.new(class)
	p.Name = name
	p.Size = Vector3.new(sx, sy, sz)
	if shape == "ball" then p.Shape = Enum.PartType.Ball
	elseif shape == "cyl" then p.Shape = Enum.PartType.Cylinder end
	local cf = CFrame.new(x + OFF.x, y, z + OFF.z)
	if o.ry or o.rx or o.rz then
		cf = cf * CFrame.Angles(math.rad(o.rx or 0), math.rad(o.ry or 0), math.rad(o.rz or 0))
	end
	p.CFrame = cf
	p.Color, p.Material = NATURALIZE(p.Name, o.noJitter and color or jitter(color, o.jitter), mat or Enum.Material.SmoothPlastic)
	p.Anchored = true
	p.CanCollide = o.collide or false
	-- Crew D perf: tiny non-collide decor never needs shadow/query
	-- (raycast aim skips DecorLOD anyway); detail stays, cost drops.
	local tinyDecor = not p.CanCollide and math.max(sx, sy, sz) <= 1.6
	p.CanQuery = o.query ~= false and not tinyDecor
	p.CanTouch = false
	p.Transparency = NAT_TRANSP(p.Name, p.Material, o.transp or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.Reflectance = o.refl or 0
	p.CastShadow = o.shadow ~= false and not o.decor and not tinyDecor
	-- wave 4 client LOD tag: small/thin non-collide detail hides at
	-- distance per client Detail setting; glow/collide cores excluded.
	local mx = math.max(sx, sy, sz); local mn = math.min(sx, sy, sz)
	if o.decor or (o.shadow == false and not p.CanCollide and mx <= 7 and mn <= 0.65
		and p.Material ~= Enum.Material.Neon and (o.transp or 0) < 0.85) then
		p:SetAttribute("DecorLOD", true)
	end
	if o.top then p.TopSurface = o.top end
	-- Crew D textures: tag large flat surfaces for client procedural
	-- decals (Mining was the last sibling with none). Ore/crack/sign/
	-- NPC/cart verb surfaces excluded so gameplay reads stay clean.
	do
		local kindByMat = { Rock = "strata", Granite = "strata",
			WoodPlanks = "wood", Wood = "wood", Brick = "brick",
			Cobblestone = "brick", Concrete = "concrete",
			Grass = "grass", Slate = "shingle", Metal = "metal",
			DiamondPlate = "metal", Ground = "dirt", Sand = "stucco",
			Marble = "tile", Asphalt = "asphalt" }
		local kind = kindByMat[mat and mat.Name or ""]
		local dims = { sx, sy, sz }; table.sort(dims)
		local nm = name or ""
		if kind and shape == "box" and (o.transp or 0) < 0.05
			and dims[3] >= 8 and dims[2] >= 2.5
			and not nm:find("Sign", 1, true) and not nm:find("Ore", 1, true)
			and not nm:find("Crack", 1, true) and not nm:find("Chunk", 1, true)
			and not nm:find("NPC", 1, true) and not nm:find("Npc", 1, true)
			and not nm:find("Cart", 1, true) and not nm:find("Anchor", 1, true)
			and not nm:find("Poster", 1, true) and not nm:find("Label", 1, true) then
			pcall(function() p:SetAttribute("TexKind", kind) end)
		end
	end
	p.Parent = parent or world
	partCount += 1
	return p
end
local function box(parent, name, sx, sy, sz, x, y, z, color, mat, o)
	return P(parent, name, "box", sx, sy, sz, x, y, z, color, mat, o)
end
local function wedge(parent, name, sx, sy, sz, x, y, z, color, mat, o)
	return P(parent, name, "wedge", sx, sy, sz, x, y, z, color, mat, o)
end
local function ball(parent, name, sx, sy, sz, x, y, z, color, mat, o)
	return P(parent, name, "ball", sx, sy, sz, x, y, z, color, mat, o)
end
-- cylinder axis is X in Roblox; rz=90 makes it vertical (Y)
local function cyl(parent, name, len, dia, x, y, z, color, mat, o)
	o = o or {}
	if o.rz == nil and o.rx == nil then o.rz = 90 end
	return P(parent, name, "cyl", len, dia, dia, x, y, z, color, mat, o)
end

local function sign(parent, text, sx, sy, x, y, z, ry, bg, fg)
	local board = box(parent, "Sign", sx, sy, 0.35, x, y, z, bg or rgb(74, 52, 34),
		Enum.Material.WoodPlanks, { ry = ry })
	-- frame trim
	local fr = rgb(46, 32, 20)
	local rad = math.rad(ry or 0)
	local dx, dz = math.cos(rad), -math.sin(rad)
	for _, s in ipairs({ -1, 1 }) do
		box(parent, "SignTrim", sx + 0.3, 0.28, 0.42, x, y + s * (sy / 2), z, fr, Enum.Material.Wood, { ry = ry })
		box(parent, "SignTrim", 0.28, sy, 0.42, x + dx * s * (sx / 2), y, z + dz * s * (sx / 2), fr, Enum.Material.Wood, { ry = ry })
	end
	-- Round 4: sign backs were blank boards; battens + poster behind.
	local backDx, backDz = -math.sin(rad), -math.cos(rad)
	local poster = box(parent, "SignBackPoster", sx * 0.92, sy * 0.86, 0.1,
		x + backDx * 0.24, y, z + backDz * 0.24, rgb(238, 230, 208),
		Enum.Material.SmoothPlastic, { ry = ry, shadow = false, decor = true })
	for _, t in ipairs({ -0.44, 0.44 }) do
		box(parent, "SignBackBatten", 0.4, sy + 0.15, 0.16,
			x + dx * sx * t + backDx * 0.32, y, z + dz * sx * t + backDz * 0.32,
			rgb(96, 70, 46), Enum.Material.Wood, { ry = ry, shadow = false, decor = true })
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = fg or rgb(245, 230, 200)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
	return board
end

local function prompt(part, action, object, dist, fn, hold)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = action
	pr.ObjectText = object
	pr.MaxActivationDistance = dist or 12
	pr.HoldDuration = hold or 0.5 -- Crew D: hold-E parity (was tap=0, broke harness holdE>=0.5 audit; Car 0.6)
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pr.RequiresLineOfSight = false
	pr.Parent = part
	pr.Triggered:Connect(function(player)
		-- Jan 1: nobody rides the cart; clear any stale ride flag so
		-- shop/exit/load prompts can never be blocked by it.
		local d = playerData[player]
		if d then d.ridingCart = nil end
		fn(player)
	end)
	return pr
end

local function pointLight(parent, color, range, brightness)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
	return l
end

-- faceted rock cluster: clustered wedges/balls, NO plain blocks.
-- This is the anti-block primitive: every rock in the game is this.
local ROCK_PALETTES = {
	slate   = { rgb(96, 98, 108), rgb(78, 80, 92), rgb(112, 110, 118), rgb(66, 68, 80) },
	brown   = { rgb(122, 96, 74), rgb(104, 80, 60), rgb(140, 112, 86), rgb(88, 68, 52) },
	dark    = { rgb(84, 82, 94), rgb(68, 66, 78), rgb(100, 96, 110), rgb(56, 54, 66) },
	sand    = { rgb(178, 150, 110), rgb(160, 132, 94), rgb(196, 168, 128), rgb(142, 116, 82) },
	redrock = { rgb(150, 92, 66), rgb(132, 78, 54), rgb(168, 108, 80), rgb(114, 66, 46) },
}
local function rockCluster(parent, cx, cy, cz, scale, palette, seed, o)
	o = o or {}
	local r = Random.new(seed or rng:NextInteger(1, 999999))
	local pal = ROCK_PALETTES[palette] or ROCK_PALETTES.slate
	local n = o.count or 10
	local made = {}
	for i = 1, n do
		local t = i / n
		local ang = r:NextNumber() * math.pi * 2
		local rad = (i == 1) and 0 or r:NextNumber(0.25, 0.95) * scale
		local px = cx + math.cos(ang) * rad * (o.spreadX or 1)
		local pz = cz + math.sin(ang) * rad * (o.spreadZ or 1)
		local s = scale * r:NextNumber(0.55, 1.15) * (1 - t * 0.35)
		local py = cy + r:NextNumber(-0.15, 0.45) * scale * (o.tall or 1)
		local col = pal[r:NextInteger(1, #pal)]
		local mat = (i % 3 == 0) and Enum.Material.Rock or Enum.Material.Slate
		local part
		if i % 4 == 0 then
			part = ball(parent, "Rock", s * 1.5, s * r:NextNumber(0.8, 1.3), s * 1.4,
				px, py, pz, col, mat, { ry = r:NextNumber(0, 360), collide = o.collide, jitter = 0.1 })
		else
			part = wedge(parent, "Rock", s * r:NextNumber(1.1, 1.7), s * r:NextNumber(0.9, 1.6),
				s * r:NextNumber(1.1, 1.7), px, py, pz, col, mat,
				{ ry = r:NextNumber(0, 360), rx = r:NextNumber(-24, 24),
				  rz = r:NextNumber(-24, 24), collide = o.collide, jitter = 0.1 })
		end
		table.insert(made, part)
	end
	return made
end

local function lantern(parent, x, y, z, withLight, hangFrom, lightRange)
	local g = Instance.new("Model"); g.Name = "Lantern"; g.Parent = parent
	if hangFrom then
		cyl(g, "Chain", hangFrom - y, 0.12, x, (hangFrom + y) / 2 + 0.6, z, rgb(40, 40, 44), Enum.Material.Metal)
	end
	wedge(g, "LanternCap", 1.5, 0.8, 1.5, x, y + 0.95, z, rgb(52, 48, 46), Enum.Material.Metal, { ry = 45 })
	local glass = box(g, "LanternGlass", 0.85, 1.15, 0.85, x, y, z, rgb(255, 196, 110),
		Enum.Material.Neon, { noJitter = true, transp = 0.15, shadow = false })
	ball(g, "Flame", 0.42, 0.62, 0.42, x, y - 0.05, z, rgb(255, 230, 170), Enum.Material.Neon, { noJitter = true, shadow = false })
	for _, a in ipairs({ 45, 135, 225, 315 }) do
		local rad = math.rad(a)
		box(g, "LanternBar", 0.12, 1.3, 0.12, x + math.cos(rad) * 0.55, y, z + math.sin(rad) * 0.55,
			rgb(40, 38, 40), Enum.Material.Metal)
	end
	box(g, "LanternBase", 1.25, 0.22, 1.25, x, y - 0.68, z, rgb(52, 48, 46), Enum.Material.Metal)
	if withLight then pointLight(glass, rgb(255, 190, 110), lightRange or 26, 1.6) end -- wave4: was 30 everywhere
	return g
end

local function barrel(parent, x, z, yBase)
	yBase = yBase or 0
	cyl(parent, "Barrel", 2.6, 1.9, x, yBase + 1.3, z, rgb(116, 82, 52), Enum.Material.WoodPlanks, { collide = true })
	for _, dy in ipairs({ 0.5, 1.3, 2.1 }) do
		cyl(parent, "BarrelBand", 0.22, 2.02, x, yBase + dy, z, rgb(58, 56, 60), Enum.Material.Metal)
	end
	cyl(parent, "BarrelTop", 0.18, 1.7, x, yBase + 2.65, z, rgb(132, 96, 62), Enum.Material.Wood)
end
local function crate(parent, x, z, yBase, s, ry)
	s = s or 2.4; yBase = yBase or 0
	box(parent, "Crate", s, s, s, x, yBase + s / 2, z, rgb(146, 112, 72), Enum.Material.WoodPlanks,
		{ collide = true, ry = ry or 0 })
	local rad = math.rad(ry or 0)
	for _, side in ipairs({ -1, 1 }) do for _, f in ipairs({ -0.42, 0.42 }) do
		box(parent, "CrateBatten", s * 1.02, s * 0.16, 0.14,
			x + side * math.sin(rad) * (s / 2 + 0.05), yBase + s / 2 + f * s,
			z + side * math.cos(rad) * (s / 2 + 0.05), rgb(112, 84, 52), Enum.Material.Wood, { ry = ry or 0 })
	end end
	for _, side in ipairs({ -1, 1 }) do
		box(parent, "CrateSideBatten", 0.14, s * 0.16, s * 1.02,
			x + side * math.cos(rad) * (s / 2 + 0.05), yBase + s * 0.58,
			z - side * math.sin(rad) * (s / 2 + 0.05), rgb(112, 84, 52), Enum.Material.Wood, { ry = ry or 0 })
	end
	box(parent, "CrateTopCross", s * 1.02, 0.14, s * 0.2, x, yBase + s + 0.05, z, rgb(112, 84, 52), Enum.Material.Wood, { ry = ry or 0 })
	box(parent, "CrateStencil", s * 0.52, s * 0.3, 0.12, x + math.sin(rad) * (s / 2 + 0.06), yBase + s * 0.52,
		z + math.cos(rad) * (s / 2 + 0.06), rgb(232, 220, 196), Enum.Material.SmoothPlastic, { ry = ry or 0 })
end

local function pine(parent, x, z, s, seed)
	local r = Random.new(seed or rng:NextInteger(1, 999999))
	s = s or 1
	cyl(parent, "Trunk", 7 * s, 1.1 * s, x, 3.5 * s, z, rgb(92, 64, 42), Enum.Material.Wood, { collide = true })
	local greens = { rgb(46, 84, 52), rgb(38, 74, 46), rgb(56, 96, 58) }
	for i = 1, 3 do
		local w = (9 - i * 1.9) * s
		local y = (6 + i * 2.6) * s
		for k = 1, 2 do
			local a = r:NextNumber() * math.pi * 2
			ball(parent, "PineFoliage", w, 2.6 * s, w,
				x + math.cos(a) * 0.7 * s, y + r:NextNumber(-0.4, 0.4), z + math.sin(a) * 0.7 * s,
				greens[r:NextInteger(1, 3)], Enum.Material.Grass, { jitter = 0.12 })
		end
	end
	wedge(parent, "PineTop", 2.2 * s, 3.4 * s, 2.2 * s, x, 17.4 * s, z, greens[2], Enum.Material.Grass, { ry = 45 })
end

local function timberFrame(parent, x, z, ry, w, h)
	-- mine support set: two posts, cap beam, diagonal braces, wedges
	w = w or 11; h = h or 11
	local rad = math.rad(ry or 0)
	local dx, dz = math.cos(rad), -math.sin(rad)
	local wood, dark = rgb(122, 88, 56), rgb(96, 68, 42)
	for _, s in ipairs({ -1, 1 }) do
		box(parent, "SupportPost", 1.1, h, 1.1, x + dx * s * (w / 2), h / 2, z + dz * s * (w / 2),
			wood, Enum.Material.Wood, { ry = ry, collide = true })
		box(parent, "PostFoot", 1.7, 0.7, 1.7, x + dx * s * (w / 2), 0.35, z + dz * s * (w / 2),
			dark, Enum.Material.Wood, { ry = ry })
		-- diagonal brace
		box(parent, "Brace", 0.7, h * 0.62, 0.7,
			x + dx * s * (w / 2 - 1.6), h * 0.62, z + dz * s * (w / 2 - 1.6),
			dark, Enum.Material.Wood, { ry = ry, rz = s * 38 })
		wedge(parent, "Shim", 1.3, 0.8, 1.3, x + dx * s * (w / 2), h - 0.4, z + dz * s * (w / 2),
			dark, Enum.Material.Wood, { ry = (ry or 0) + 45 })
	end
	box(parent, "CapBeam", w + 2.4, 1.2, 1.3, x, h + 0.4, z, wood, Enum.Material.Wood,
		{ ry = ry, collide = true })
	box(parent, "CapBeam2", w + 1.2, 0.8, 0.9, x, h + 1.35, z, dark, Enum.Material.Wood, { ry = ry })
end

local function rails(parent, x1, z1, x2, z2, y)
	y = y or 0
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local ang = math.deg(math.atan2(-(z2 - z1), x2 - x1))
	local mx, mz = (x1 + x2) / 2, (z1 + z2) / 2
	local rad = math.rad(ang)
	local px, pz = math.sin(rad), math.cos(rad) -- perpendicular
	for _, s in ipairs({ -1.15, 1.15 }) do
		box(parent, "Rail", len, 0.32, 0.3, mx + px * s, y + 0.42, mz + pz * s,
			rgb(150, 152, 158), Enum.Material.Metal, { ry = ang, refl = 0.4, collide = false })
	end
	local ties = math.floor(len / 2.6)
	for i = 0, ties do
		local t = ties == 0 and 0 or i / ties
		box(parent, "Tie", 0.9, 0.28, 3.6, x1 + (x2 - x1) * t, y + 0.16, z1 + (z2 - z1) * t,
			rgb(84, 60, 40), Enum.Material.Wood, { ry = ang })
	end
	-- gravel bed: flattened discs, not a slab stripe
	local beds = math.floor(len / 5)
	for i = 0, beds do
		local t = beds == 0 and 0 or i / beds
		ball(parent, "RailBed", 5.8, 0.42, 4.8, x1 + (x2 - x1) * t, y + 0.02, z1 + (z2 - z1) * t,
			rgb(74, 68, 62), Enum.Material.Ground, { ry = ang + rng:NextNumber(-8, 8), shadow = false, decor = true })
	end
end

-- Round 8: white ore shape badge (readable in grayscale), front
-- plane at (x,y,z) facing ry degrees, scale ~1.
local function oreShapeBadge(parent, kind, x, y, z, ry, sc)
	sc = sc or 1
	local rad = math.rad(ry or 0)
	local c, sn = math.cos(rad), math.sin(rad)
	local function L(lx, ly) return x + lx * c, y + ly, z - lx * sn end
	local white = rgb(246, 240, 226)
	local function bar(lx, ly, len, ang)
		local px, py, pz = L(lx * sc, ly * sc)
		box(parent, "OreShape_" .. kind, len * sc, 0.26 * sc, 0.18, px, py, pz,
			white, Enum.Material.SmoothPlastic,
			{ ry = ry, rz = ang, noJitter = true, shadow = false })
	end
	if kind == "coal" then -- square outline
		bar(0, 0.68, 1.55, 0); bar(0, -0.68, 1.55, 0)
		bar(-0.68, 0, 1.55, 90); bar(0.68, 0, 1.55, 90)
	elseif kind == "copper" then -- disc + hub
		ball(parent, "OreShape_" .. kind, 1.65 * sc, 1.65 * sc, 0.3, x, y, z,
			white, Enum.Material.SmoothPlastic,
			{ ry = ry, noJitter = true, shadow = false })
		ball(parent, "OreShapeHub", 0.62 * sc, 0.62 * sc, 0.38, x, y, z,
			rgb(70, 58, 46), Enum.Material.SmoothPlastic,
			{ ry = ry, noJitter = true, shadow = false })
	elseif kind == "gold" then -- star (three crossed bars)
		bar(0, 0, 1.9, 0); bar(0, 0, 1.9, 60); bar(0, 0, 1.9, 120)
	else -- gem diamond outline
		bar(-0.44, 0.44, 1.3, -45); bar(0.44, 0.44, 1.3, 45)
		bar(-0.44, -0.44, 1.3, 45); bar(0.44, -0.44, 1.3, -45)
	end
end

local function oreChunkModel(parent, kind, x, y, z, s, seed)
	local def = ORES[kind]
	local r = Random.new(seed or rng:NextInteger(1, 999999))
	local g = Instance.new("Model"); g.Name = "OreChunk"; g.Parent = parent
	rockCluster(g, x, y, z, s * 0.62, "dark", r:NextInteger(1, 99999), { count = 3 })
	for _ = 1, 3 do
		local a = r:NextNumber() * math.pi * 2
		wedge(g, "OreCrystal", s * 0.34, s * r:NextNumber(0.5, 0.85), s * 0.34,
			x + math.cos(a) * s * 0.45, y + s * 0.32, z + math.sin(a) * s * 0.45,
			def.color, def.mat, { ry = r:NextNumber(0, 360), rx = r:NextNumber(-30, 30),
			rz = r:NextNumber(-30, 30), refl = def.refl, transp = kind == "gem" and 0.25 or 0 })
	end
	-- Crew-C texture detail: each ore reads by surface, not colour
	-- alone. Coal = glossy facets + dust; copper = patina discs;
	-- gold = nuggets + glints; gem = inner core + facet shards.
	-- Decor/query-off: never eats a crack/chunk click.
	for i = 1, 5 do
		local a = r:NextNumber() * math.pi * 2
		local px2 = x + math.cos(a) * s * r:NextNumber(0.25, 0.62)
		local pz2 = z + math.sin(a) * s * r:NextNumber(0.25, 0.62)
		local py2 = y + s * r:NextNumber(0.05, 0.55)
		if kind == "coal" then
			wedge(g, "CoalFacet", s * 0.3, s * 0.42, s * 0.3, px2, py2, pz2,
				rgb(52, 50, 62), Enum.Material.Slate,
				{ ry = r:NextNumber(0, 360), rz = r:NextNumber(-35, 35),
				  refl = 0.55, shadow = false, decor = true, query = false })
			ball(g, "CoalDust", s * 0.2, s * 0.1, s * 0.2, px2, py2 + s * 0.2, pz2,
				rgb(128, 124, 118), Enum.Material.Ground,
				{ shadow = false, decor = true, query = false })
		elseif kind == "copper" then
			ball(g, "CopperPatina", s * 0.34, s * 0.34, s * 0.12, px2, py2, pz2,
				rgb(72, 178, 152), Enum.Material.Metal,
				{ ry = r:NextNumber(0, 360), refl = 0.2,
				  shadow = false, decor = true, query = false })
		elseif kind == "gold" then
			ball(g, "GoldNugget", s * 0.32, s * 0.26, s * 0.32, px2, py2, pz2,
				rgb(255, 214, 92), Enum.Material.Metal,
				{ refl = 0.65, shadow = false, decor = true, query = false })
			if i <= 2 then
				ball(g, "GoldGlint", s * 0.1, s * 0.1, s * 0.1,
					px2 + s * 0.12, py2 + s * 0.16, pz2,
					rgb(255, 248, 210), Enum.Material.Neon,
					{ noJitter = true, shadow = false, decor = true, query = false })
			end
		else
			wedge(g, "GemShard", s * 0.2, s * 0.55, s * 0.2, px2, py2 + s * 0.12, pz2,
				rgb(170, 250, 255), Enum.Material.Glass,
				{ ry = r:NextNumber(0, 360), rz = r:NextNumber(-28, 28),
				  refl = 0.7, transp = 0.3, shadow = false, decor = true, query = false })
		end
	end
	if kind == "gem" then
		ball(g, "GemCore", s * 0.5, s * 0.65, s * 0.5, x, y + s * 0.42, z,
			rgb(120, 235, 245), Enum.Material.Neon,
			{ noJitter = true, transp = 0.35, shadow = false, decor = true, query = false })
	end
	-- round 8: one white shape marker on top (square/disc/star/diamond)
	local ms = s * 0.52
	local markerCol = rgb(246, 240, 226)
	if kind == "coal" then
		box(g, "OreShape_coal", ms, ms, ms * 0.4, x, y + s * 0.78, z, markerCol,
			Enum.Material.SmoothPlastic, { noJitter = true, shadow = false })
	elseif kind == "copper" then
		ball(g, "OreShape_copper", ms * 1.25, ms * 1.25, ms * 0.4, x, y + s * 0.78, z,
			markerCol, Enum.Material.SmoothPlastic, { noJitter = true, shadow = false })
	elseif kind == "gold" then
		wedge(g, "OreShape_gold", ms * 1.3, ms * 1.3, ms * 0.4, x, y + s * 0.82, z,
			markerCol, Enum.Material.SmoothPlastic, { rz = 45, noJitter = true, shadow = false })
	else
		wedge(g, "OreShape_gem", ms, ms * 1.5, ms * 0.4, x, y + s * 0.85, z,
			markerCol, Enum.Material.SmoothPlastic, { rz = 180, noJitter = true, shadow = false })
	end
	return g
end

-- simple animated person: legs/arms swing, hat, lantern or pick prop
local function npc(parent, x, z, ry, shirt, pants, hatColor, opts)
	opts = opts or {}
	if #npcs >= CONFIG.MaxNPCs then -- perf cap
		local g0 = Instance.new("Model"); g0.Name = "NPC_CAPPED"; g0.Parent = parent
		return { model = g0, parts = {}, home = Vector3.new(x + OFF.x, 0, z + OFF.z),
			ry = ry, phase = 0, walk = nil, owner = opts.owner, base = {},
			role = "capped", reaction = nil, reactionUntil = 0, waveAt = 0 }
	end
	local g = Instance.new("Model"); g.Name = opts.name or "Miner"; g.Parent = parent
	local skin = rgb(222, 184, 148)
	local parts = {}
	local function limb(name, sx, sy, sz, lx, ly, lz, col, mat)
		local rad = math.rad(ry)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		local p = box(g, name, sx, sy, sz, wx, ly, wz, col, mat or Enum.Material.Fabric, { ry = ry })
		parts[name] = p
		return p
	end
	-- sweepA segmented limbs (was single box leg/arm)
	limb("LegL", 0.88, 1.35, 0.98, -0.55, 1.95, 0, pants) -- thigh
	limb("LegR", 0.88, 1.35, 0.98, 0.55, 1.95, 0, pants)
	limb("ShinL", 0.7, 1.25, 0.8, -0.55, 0.68, 0, pants)
	limb("ShinR", 0.7, 1.25, 0.8, 0.55, 0.68, 0, pants)
	limb("BootL", 0.95, 0.5, 1.5, -0.55, 0.25, 0.25, rgb(62, 44, 30), Enum.Material.Leather)
	limb("BootR", 0.95, 0.5, 1.5, 0.55, 0.25, 0.25, rgb(62, 44, 30), Enum.Material.Leather)
	limb("Torso", 2.1, 2.7, 1.15, 0, 3.95, 0, shirt)
	limb("Belt", 2.2, 0.45, 1.25, 0, 2.75, 0, rgb(70, 50, 32), Enum.Material.Leather)
	limb("ArmL", 0.78, 1.3, 0.88, -1.45, 4.5, 0, shirt) -- upper arm
	limb("ArmR", 0.78, 1.3, 0.88, 1.45, 4.5, 0, shirt)
	limb("ForearmL", 0.62, 1.2, 0.7, -1.45, 3.25, 0.15, skin, Enum.Material.SmoothPlastic)
	limb("ForearmR", 0.62, 1.2, 0.7, 1.45, 3.25, 0.15, skin, Enum.Material.SmoothPlastic)
	limb("HandL", 0.7, 0.7, 0.75, -1.45, 2.5, 0, skin, Enum.Material.SmoothPlastic)
	limb("HandR", 0.7, 0.7, 0.75, 1.45, 2.5, 0, skin, Enum.Material.SmoothPlastic)
	local head = limb("Head", 1.35, 1.35, 1.25, 0, 6.05, 0, skin, Enum.Material.SmoothPlastic)
	limb("Beard", 1.15, 0.85, 0.35, 0, 5.6, 0.62, opts.beard or rgb(96, 70, 48), Enum.Material.Fabric)
	limb("EyeL", 0.17, 0.22, 0.12, -0.32, 6.28, 0.64, rgb(36, 32, 30), Enum.Material.SmoothPlastic)
	limb("EyeR", 0.17, 0.22, 0.12, 0.32, 6.28, 0.64, rgb(36, 32, 30), Enum.Material.SmoothPlastic)
	limb("BrowL", 0.36, 0.1, 0.12, -0.32, 6.48, 0.64, opts.beard or rgb(96, 70, 48), Enum.Material.Fabric)
	limb("BrowR", 0.36, 0.1, 0.12, 0.32, 6.48, 0.64, opts.beard or rgb(96, 70, 48), Enum.Material.Fabric)
	limb("Nose", 0.24, 0.34, 0.24, 0, 6.02, 0.68, skin, Enum.Material.SmoothPlastic)
	limb("EarL", 0.18, 0.36, 0.3, -0.72, 6.05, 0, skin, Enum.Material.SmoothPlastic)
	limb("EarR", 0.18, 0.36, 0.3, 0.72, 6.05, 0, skin, Enum.Material.SmoothPlastic)
	limb("SuspL", 0.34, 2.3, 0.14, -0.62, 4.15, 0.62, rgb(96, 66, 42), Enum.Material.Leather)
	limb("SuspR", 0.34, 2.3, 0.14, 0.62, 4.15, 0.62, rgb(96, 66, 42), Enum.Material.Leather)
	limb("Pocket", 0.85, 0.8, 0.16, 0, 3.35, 0.62, pants, Enum.Material.Fabric)
	limb("Buckle", 0.55, 0.36, 0.16, 0, 2.75, 0.66, rgb(190, 160, 90), Enum.Material.Metal)
	-- round 3 depth: deterministic variant (hair/beard/scarf/glasses)
	local variant = math.floor(math.abs(x * 7 + z * 13)) % 4
	local hairCol = opts.beard or ({ rgb(96, 70, 48), rgb(52, 44, 38),
		rgb(150, 116, 82), rgb(110, 62, 44) })[variant + 1]
	limb("CheekL", 0.3, 0.22, 0.1, -0.48, 5.9, 0.6, rgb(214, 150, 128), Enum.Material.SmoothPlastic)
	limb("CheekR", 0.3, 0.22, 0.1, 0.48, 5.9, 0.6, rgb(214, 150, 128), Enum.Material.SmoothPlastic)
	limb("VestL", 0.6, 2.2, 0.16, -0.7, 4.05, 0.66, rgb(96, 74, 52), Enum.Material.Leather)
	limb("VestR", 0.6, 2.2, 0.16, 0.7, 4.05, 0.66, rgb(96, 74, 52), Enum.Material.Leather)
	limb("KneeL", 0.9, 0.75, 0.2, -0.55, 1.25, 0.52, rgb(74, 60, 46), Enum.Material.Leather)
	limb("KneeR", 0.9, 0.75, 0.2, 0.55, 1.25, 0.52, rgb(74, 60, 46), Enum.Material.Leather)
	limb("BootCuffL", 0.98, 0.55, 1.05, -0.55, 0.68, 0.08, rgb(52, 38, 26), Enum.Material.Leather)
	limb("BootCuffR", 0.98, 0.55, 1.05, 0.55, 0.68, 0.08, rgb(52, 38, 26), Enum.Material.Leather)
	limb("Pouch", 0.85, 1.0, 0.45, 0.95, 2.35, 0.5, rgb(96, 66, 42), Enum.Material.Leather)
	limb("AnkleWrapL", 0.95, 0.42, 1.02, -0.55, 0.95, 0.04, rgb(120, 96, 70), Enum.Material.Fabric)
	limb("AnkleWrapR", 0.95, 0.42, 1.02, 0.55, 0.95, 0.04, rgb(120, 96, 70), Enum.Material.Fabric)
	limb("VestButton1", 0.2, 0.2, 0.12, 0, 4.45, 0.66, rgb(190, 160, 90), Enum.Material.Metal)
	limb("VestButton2", 0.2, 0.2, 0.12, 0, 3.85, 0.66, rgb(190, 160, 90), Enum.Material.Metal)
	limb("CuffL", 0.85, 0.45, 0.95, -1.45, 2.85, 0, rgb(84, 62, 44), Enum.Material.Leather)
	limb("CuffR", 0.85, 0.45, 0.95, 1.45, 2.85, 0, rgb(84, 62, 44), Enum.Material.Leather)
	limb("SideburnL", 0.2, 0.85, 0.5, -0.68, 6.3, -0.1, hairCol, Enum.Material.Fabric)
	limb("SideburnR", 0.2, 0.85, 0.5, 0.68, 6.3, -0.1, hairCol, Enum.Material.Fabric)
	if variant == 1 then -- long beard over the short one
		limb("BeardLong", 0.9, 1.1, 0.32, 0, 5.25, 0.6, hairCol, Enum.Material.Fabric)
	elseif variant == 2 then -- neck scarf
		limb("Scarf", 1.5, 0.55, 1.35, 0, 5.35, 0, rgb(168, 74, 60), Enum.Material.Fabric)
		limb("ScarfTail", 0.55, 1.3, 0.18, 0.45, 4.6, 0.68, rgb(150, 64, 52), Enum.Material.Fabric)
	elseif variant == 3 then -- spectacles (assayer/foreman read the ledger)
		limb("GlassL", 0.44, 0.36, 0.08, -0.32, 6.28, 0.7, rgb(190, 220, 230), Enum.Material.Glass)
		limb("GlassR", 0.44, 0.36, 0.08, 0.32, 6.28, 0.7, rgb(190, 220, 230), Enum.Material.Glass)
		limb("GlassBridge", 0.3, 0.08, 0.08, 0, 6.36, 0.7, rgb(60, 54, 48), Enum.Material.Metal)
	end
	if opts.walk then -- shouldered pickaxe prop for walking miners
		limb("PickHandle", 0.2, 3.6, 0.2, 1.75, 4.9, -0.3, rgb(122, 88, 56), Enum.Material.Wood)
		limb("PickHead", 2.3, 0.34, 0.34, 1.75, 6.65, -0.3, rgb(110, 112, 120), Enum.Material.Metal)
	end
	parts["HatBrim"] = cyl(g, "HatBrim", 0.22, 2.5, x, 6.82, z, hatColor, Enum.Material.Fabric)
	parts["HatDome"] = ball(g, "HatDome", 1.65, 1.05, 1.65, x, 7.05, z, hatColor, Enum.Material.Fabric)
	if opts.lampHat then
		box(g, "HatLamp", 0.55, 0.55, 0.4, x + math.sin(math.rad(ry)) * 0.95, 7.0,
			z + math.cos(math.rad(ry)) * 0.95, rgb(255, 220, 150), Enum.Material.Neon, { ry = ry, noJitter = true })
	end
	local entry = { model = g, parts = parts, home = Vector3.new(x + OFF.x, 0, z + OFF.z),
		ry = ry, phase = rng:NextNumber() * 6.28, walk = opts.walk, owner = opts.owner,
		base = {}, role = opts.name or "Miner", reaction = nil, reactionUntil = 0, waveAt = 0,
		reactAt = 0, sayText = nil, sayAt = 0, sayUntil = 0, sayShown = nil, chatterAt = 0,
		variant = variant }
	for name, p in pairs(parts) do entry.base[name] = p.CFrame end
	-- wave 2 speech bubble: personality lines, MaxDistance caps cost
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "SpeechBubble"; bubble.Size = UDim2.fromOffset(190, 46)
	bubble.StudsOffset = Vector3.new(0, 2.9, 0); bubble.MaxDistance = 48 -- DEEP-I declutter
	bubble.AlwaysOnTop = false; bubble.Enabled = false
	bubble.Parent = parts.Head
	local bl = Instance.new("TextLabel")
	bl.Name = "Line"; bl.Size = UDim2.fromScale(1, 1)
	bl.BackgroundColor3 = rgb(250, 244, 230); bl.BackgroundTransparency = 0.08
	bl.TextColor3 = rgb(44, 38, 30); bl.Font = Enum.Font.GothamBold
	bl.TextSize = 15; bl.TextWrapped = true; bl.Text = ""
	bl.Parent = bubble
	entry.bubble = bubble; entry.bubbleLabel = bl
	table.insert(npcs, entry)
	return entry, head
end

---------------------------------------------------------------- HUB
-- Generous mining town ~520x420: assayer, pick shop, ore exchange,
-- blacksmith, bunkhouse, headframe + decorative shaft, rail line,
-- boardwalk main street, water tower, pine/rock dressing, mountain
-- ring. Reserved lots for future buildings (err big, per Bobby).
local function building(parent, x, z, ry, w, d, h, wallCol, roofCol, label, opts)
	opts = opts or {}
	local g = Instance.new("Model"); g.Name = label or "Building"; g.Parent = parent
	local rad = math.rad(ry)
	local function L(lx, lz) -- local -> world (pre-OFF)
		return x + lx * math.cos(rad) + lz * math.sin(rad),
		       z - lx * math.sin(rad) + lz * math.cos(rad)
	end
	-- stone foundation: clustered rocks, not a slab
	for i = -2, 2 do
		local fx, fz = L(i * w / 5, d / 2)
		rockCluster(g, fx, 0.5, fz, 1.6, "brown", rng:NextInteger(1, 99999), { count = 3 })
		local bx, bz = L(i * w / 5, -d / 2)
		rockCluster(g, bx, 0.5, bz, 1.6, "brown", rng:NextInteger(1, 99999), { count = 3 })
	end
	-- plank walls + vertical battens (procedural plank texture)
	local wx, wz = L(0, d / 2)
	if opts.enterable then
		-- front wall in two segments + lintel: a real 4-stud doorway
		local segW = (w - 4.2) / 2
		for _, sgn in ipairs({ -1, 1 }) do
			local sx2, sz2 = L(sgn * (2.1 + segW / 2), d / 2)
			box(g, "WallFrontSeg", segW, h, 0.7, sx2, h / 2 + 0.8, sz2, wallCol,
				Enum.Material.WoodPlanks, { ry = ry, collide = true })
		end
		box(g, "DoorLintel", 4.6, h - 6.8, 0.7, wx, 7.6 + (h - 6.8) / 2, wz, wallCol,
			Enum.Material.WoodPlanks, { ry = ry, collide = true })
	else
		box(g, "WallFront", w, h, 0.7, wx, h / 2 + 0.8, wz, wallCol, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	end
	wx, wz = L(0, -d / 2)
	box(g, "WallBack", w, h, 0.7, wx, h / 2 + 0.8, wz, wallCol, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	for _, s in ipairs({ -1, 1 }) do
		wx, wz = L(s * w / 2, 0)
		box(g, "WallSide", 0.7, h, d, wx, h / 2 + 0.8, wz, wallCol, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	end
	local battens = math.floor(w / 2.2)
	for i = 0, battens do
		local lx = -w / 2 + (w / battens) * i
		local bx, bz = L(lx, d / 2 + 0.42)
		box(g, "Batten", 0.42, h, 0.22, bx, h / 2 + 0.8, bz, jitter(wallCol, 0.16), Enum.Material.Wood, { ry = ry })
	end
	for row = 1, 4 do -- painted siding shadow lines (texture, no asset)
		local tx2, tz2 = L(0, d / 2 + 0.44)
		box(g, "SidingLine", w, 0.22, 0.16, tx2, 2.2 + row * (h / 5), tz2,
			jitter(wallCol, 0.22), Enum.Material.Wood, { ry = ry, shadow = false, decor = true })
	end
	-- corner posts + top plate
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		local cx, cz = L(sx * w / 2, sz * d / 2)
		box(g, "CornerPost", 0.9, h + 0.8, 0.9, cx, (h + 0.8) / 2 + 0.4, cz, rgb(84, 60, 40), Enum.Material.Wood, { ry = ry, collide = true })
	end end
	-- pitched roof: two wedge slabs + ridge + gable triangles + shingle rows
	local roofH = opts.roofH or (d * 0.42)
	for _, s in ipairs({ -1, 1 }) do
		local rx2, rz2 = L(0, s * d / 4)
		wedge(g, "Roof", w + 2.6, roofH, d / 2 + 1.8, rx2, h + 0.8 + roofH / 2, rz2,
			roofCol, Enum.Material.WoodPlanks, { ry = ry + (s > 0 and 0 or 180) })
		for row = 1, 3 do
			local t = row / 4
			local sx2, sz2 = L(0, s * (d / 2 + 0.7) * (1 - t))
			box(g, "ShingleRow", w + 2.7, 0.22, 0.9, sx2, h + 0.9 + roofH * t, sz2,
				jitter(roofCol, 0.18), Enum.Material.Wood, { ry = ry })
		end
	end
	local gx, gz = L(0, 0)
	cyl(g, "Ridge", w + 2.8, 0.55, gx, h + 0.9 + roofH, gz, jitter(roofCol, 0.12), Enum.Material.Wood, { rz = 0, ry = ry })
	for _, s in ipairs({ -1, 1 }) do
		local tx, tz = L(s * w / 2, 0)
		wedge(g, "Gable", 0.7, roofH, d, tx, h + 0.8 + roofH / 2, tz, wallCol,
			Enum.Material.WoodPlanks, { ry = ry + 90 })
	end
	-- door + frame + step + knob
	local dx2, dz2 = L(opts.doorX or 0, d / 2 + 0.45)
	if opts.enterable then
		local ox2, oz2 = L((opts.doorX or 0) - 3.4, d / 2 - 1.6) -- swung inside, flat to wall
		box(g, "DoorOpen", 3.4, 6.6, 0.35, ox2, 4.1, oz2, rgb(76, 52, 34),
			Enum.Material.WoodPlanks, { ry = ry, collide = true })
		box(g, "DoorBrace", 3.0, 0.5, 0.45, ox2, 5.6, oz2, rgb(56, 40, 26), Enum.Material.Wood, { ry = ry })
	else
		box(g, "Door", 3.2, 6.4, 0.4, dx2, 4.0, dz2, rgb(76, 52, 34), Enum.Material.WoodPlanks, { ry = ry })
	end
	for _, s in ipairs({ -1, 1 }) do
		local fx, fz = L((opts.doorX or 0) + s * 1.85, d / 2 + 0.5)
		box(g, "DoorFrame", 0.5, 6.9, 0.5, fx, 4.1, fz, rgb(56, 40, 26), Enum.Material.Wood, { ry = ry })
	end
	local hx, hz = L(opts.doorX or 0, d / 2 + 0.5)
	box(g, "DoorHeader", 4.2, 0.55, 0.55, hx, 7.5, hz, rgb(56, 40, 26), Enum.Material.Wood, { ry = ry })
	ball(g, "Knob", 0.42, 0.42, 0.42, dx2 + math.cos(rad) * 1.1, 4.0, dz2 - math.sin(rad) * 1.1,
		rgb(190, 160, 90), Enum.Material.Metal, { refl = 0.5 })
	-- glowing windows with frames, muntins, sills, shutters
	local wins = opts.windows or { -w / 3, w / 3 }
	for _, lx in ipairs(wins) do
		local vx, vz = L(lx, d / 2 + 0.45)
		box(g, "WindowGlow", 3.0, 3.6, 0.3, vx, h * 0.58 + 0.8, vz, rgb(255, 206, 130),
			Enum.Material.Neon, { ry = ry, noJitter = true, transp = 0.08 })
		box(g, "MuntinV", 0.22, 3.6, 0.36, vx, h * 0.58 + 0.8, vz, rgb(56, 40, 26), Enum.Material.Wood, { ry = ry })
		box(g, "MuntinH", 3.0, 0.22, 0.36, vx, h * 0.58 + 0.8, vz, rgb(56, 40, 26), Enum.Material.Wood, { ry = ry })
		for _, s in ipairs({ -1, 1 }) do
			local fx, fz = L(lx + s * 1.65, d / 2 + 0.5)
			box(g, "WinFrame", 0.4, 4.0, 0.45, fx, h * 0.58 + 0.8, fz, rgb(56, 40, 26), Enum.Material.Wood, { ry = ry })
			local shx, shz = L(lx + s * 2.6, d / 2 + 0.42)
			box(g, "Shutter", 1.3, 3.7, 0.22, shx, h * 0.58 + 0.8, shz, opts.shutter or rgb(86, 104, 78),
				Enum.Material.WoodPlanks, { ry = ry })
		end
		local slx, slz = L(lx, d / 2 + 0.75)
		box(g, "Sill", 3.9, 0.4, 0.9, slx, h * 0.58 - 1.15, slz, rgb(84, 60, 40), Enum.Material.Wood, { ry = ry })
		-- flower/ore box on sill
		box(g, "SillBox", 3.2, 0.7, 0.8, slx, h * 0.58 - 0.7, slz, rgb(104, 74, 48), Enum.Material.Wood, { ry = ry })
		for f = -1, 1 do
			local fx, fz = L(lx + f * 1.0, d / 2 + 0.75)
			ball(g, "SillPlant", 0.85, 0.7, 0.85, fx, h * 0.58 - 0.1, fz, rgb(70, 120, 64), Enum.Material.Grass)
		end
	end
	-- porch: deck planks, posts, sloped porch roof, steps
	if opts.porch then
		local px2, pz2 = L(0, d / 2 + 3.4)
		for i = -4, 4 do
			local bx, bz = L(i * (w / 9), d / 2 + 3.4)
			box(g, "PorchPlank", w / 9 - 0.14, 0.5, 6.4, bx, 0.85, bz, rgb(128, 94, 62),
				Enum.Material.WoodPlanks, { ry = ry, collide = true })
		end
		for _, s in ipairs({ -1, 0, 1 }) do
			local cx, cz = L(s * (w / 2 - 1), d / 2 + 6.1)
			box(g, "PorchPost", 0.75, 7.6, 0.75, cx, 4.6, cz, rgb(84, 60, 40), Enum.Material.Wood, { ry = ry, collide = true })
			wedge(g, "PorchBrace", 0.5, 2.2, 0.5, cx, 7.6, cz, rgb(84, 60, 40), Enum.Material.Wood, { ry = ry, rz = 40 })
		end
		wedge(g, "PorchRoof", w + 1.6, 2.2, 7.6, px2, 9.3, pz2, roofCol, Enum.Material.WoodPlanks, { ry = ry })
		for st = 1, 2 do
			local sx3, sz3 = L(opts.doorX or 0, d / 2 + 6.4 + st * 0.9)
			box(g, "Step", 5.2, 0.45, 1.1, sx3, 0.95 - st * 0.42, sz3, rgb(116, 86, 56),
				Enum.Material.WoodPlanks, { ry = ry, collide = true })
		end
		local lx2, lz2 = L(w / 2 - 1, d / 2 + 6.1)
		lantern(g, lx2, 6.9, lz2, opts.lamp, 8.4)
	end
	if label then
		local sx4, sz4 = L(0, d / 2 + (opts.porch and 6.9 or 1.2))
		sign(g, label, math.min(w * 0.82, 22), 3.1, sx4, h + 1.6, sz4, ry,
			rgb(64, 44, 28), rgb(250, 232, 190))
	end
	if opts.enterable and opts.interior == "bunk" then
		-- WAVE 2 INTERIOR (bunkhouse): 4 bunk beds, footlockers, stove,
		-- card table, coat hooks, shift board, one capped lantern light.
		-- Doorway (front centre) and the walk to the table stay clear.
		local function BB(name, sx, sy, sz, lx, ly, lz, col, mat, o)
			o = o or {}; o.ry = ry
			local bx, bz = L(lx, lz)
			return box(g, name, sx, sy, sz, bx, ly, bz, col, mat, o)
		end
		BB("BunkFloor", w - 1, 0.5, d - 1, 0, 1.05, 0, rgb(122, 92, 62), Enum.Material.WoodPlanks, { collide = true })
		for i = -3, 3 do BB("BunkFloorLine", 0.28, 0.54, d - 1.4, i * (w / 7), 1.06, 0, rgb(98, 72, 48), Enum.Material.Wood) end
		BB("BunkStep", 5.2, 0.5, 2.4, 0, 0.85, d / 2 + 0.8, rgb(116, 86, 56), Enum.Material.WoodPlanks, { collide = true })
		BB("BunkRug", 13, 0.22, 8, 0, 1.42, 2.5, rgb(96, 84, 110), Enum.Material.Fabric)
		BB("BunkRugInner", 11.2, 0.24, 6.4, 0, 1.44, 2.5, rgb(124, 108, 138), Enum.Material.Fabric)
		local blanketCols = { rgb(150, 70, 58), rgb(72, 104, 128), rgb(96, 128, 84), rgb(168, 128, 70) }
		for bi, bx in ipairs({ -11.5, -4.2, 4.2, 11.5 }) do -- bunks along the back wall
			for _, px2 in ipairs({ -2.9, 2.9 }) do
				BB("BunkPost", 0.55, 7.6, 0.55, bx + px2, 5.0, -d / 2 + 2.2, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
				BB("BunkPost", 0.55, 7.6, 0.55, bx + px2, 5.0, -d / 2 + 6.4, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
			end
			for lvl, ly in ipairs({ 2.6, 6.3 }) do
				BB("BunkFrame", 6.4, 0.45, 4.6, bx, ly, -d / 2 + 4.3, rgb(96, 70, 46), Enum.Material.WoodPlanks, { collide = true, name = "BunkBed" })
				BB("BunkMattress", 6.0, 0.65, 4.2, bx, ly + 0.55, -d / 2 + 4.3, rgb(216, 206, 188), Enum.Material.Fabric)
				BB("BunkBlanket", 4.1, 0.4, 4.3, bx + 0.8, ly + 0.95, -d / 2 + 4.3, blanketCols[bi], Enum.Material.Fabric)
			BB("BlanketStripe", 4.15, 0.44, 0.8, bx + 0.8, ly + 0.97, -d / 2 + 2.9,
				rgb(240, 236, 224), Enum.Material.Fabric, { shadow = false, decor = true })
				BB("BunkPillow", 1.7, 0.55, 3.2, bx - 2.0, ly + 0.95, -d / 2 + 4.3, rgb(240, 236, 224), Enum.Material.Fabric)
			end
			BB("Footlocker", 4.6, 1.9, 2.0, bx, 2.25, -d / 2 + 8.3, rgb(88, 96, 84), Enum.Material.Metal, { collide = true, name = "Footlocker" })
			BB("LockerStrap", 4.7, 0.4, 2.1, bx, 3.05, -d / 2 + 8.3, rgb(62, 50, 38), Enum.Material.Leather)
			for r2 = 0, 3 do BB("BunkLadderRung", 1.7, 0.28, 0.28, bx + 3.35, 2.6 + r2 * 1.35, -d / 2 + 4.3, rgb(110, 82, 56), Enum.Material.Wood) end
		end
		-- card table + stools centre, mugs and cards on top
		local tx, tz = L(0, 3.2)
		cyl(g, "BunkTable", 0.5, 6.4, tx, 3.7, tz, rgb(104, 76, 50), Enum.Material.WoodPlanks, { collide = true })
		cyl(g, "BunkTableLeg", 2.4, 0.8, tx, 2.4, tz, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
		for i = 0, 3 do
			local a = i * math.pi / 2 + 0.5
			local sx3, sz3 = L(math.cos(a) * 4.6, 3.2 + math.sin(a) * 4.6)
			cyl(g, "BunkStool", 0.4, 2.0, sx3, 2.5, sz3, rgb(116, 86, 56), Enum.Material.WoodPlanks, { collide = true })
			cyl(g, "BunkStoolLeg", 1.2, 0.45, sx3, 1.8, sz3, rgb(84, 60, 40), Enum.Material.Wood)
			local mx3, mz3 = L(math.cos(a) * 2.0, 3.2 + math.sin(a) * 2.0)
			cyl(g, "BunkMug", 0.85, 0.8, mx3, 4.35, mz3, blanketCols[i + 1], Enum.Material.Metal)
		end
		BB("PlayingCards", 2.6, 0.14, 1.8, 0.4, 4.02, 3.0, rgb(240, 236, 224), Enum.Material.Fabric)
		-- stove west, coat hooks + hats east, shift board by the door
		local stx, stz = L(-w / 2 + 3.4, 4.5)
		cyl(g, "BunkStove", 4.4, 3.2, stx, 3.5, stz, rgb(48, 46, 50), Enum.Material.Metal, { collide = true })
		cyl(g, "BunkStovePipe", 6.5, 0.85, stx, 8.6, stz, rgb(70, 68, 72), Enum.Material.Metal)
		ball(g, "BunkStoveGlow", 1.15, 0.85, 0.5, stx, 3.0, stz + 1.55, rgb(255, 140, 50), Enum.Material.Neon, { noJitter = true })
		-- round 7 interior: kettle on the bunkhouse stove
		ball(g, "BunkKettle", 1.7, 1.5, 1.7, stx + 0.7, 6.35, stz, rgb(90, 90, 98),
			Enum.Material.Metal, { refl = 0.35, shadow = false, decor = true })
		cyl(g, "KettleSpout", 1.3, 0.4, stx + 1.65, 6.7, stz, rgb(90, 90, 98),
			Enum.Material.Metal, { rz = 48, shadow = false, decor = true })
		BB("CoatRail", 0.4, 0.5, 13, w / 2 - 1.1, 7.4, 1.5, rgb(84, 60, 40), Enum.Material.Wood, { name = "CoatRail" })
		for i = 0, 3 do
			local hx3, hz3 = L(w / 2 - 1.7, -3.2 + i * 3.1)
			ball(g, "HookHat", 1.7, 0.75, 1.7, hx3, 6.7, hz3, blanketCols[i + 1], Enum.Material.Fabric)
			BB("HookCoat", 0.5, 3.4, 1.9, w / 2 - 1.5, 4.9, -3.2 + i * 3.1, blanketCols[(i + 1) % 4 + 1], Enum.Material.Fabric)
		end
		BB("ShiftBoard", 9.5, 6.2, 0.4, -8.5, 6.8, d / 2 - 0.85, rgb(104, 76, 50), Enum.Material.Wood, { name = "ShiftBoard" })
		for i = 0, 5 do BB("ShiftCard", 2.3, 1.7, 0.2, -11.6 + (i % 3) * 3.1, 7.9 - math.floor(i / 3) * 2.6, d / 2 - 1.1,
			({ rgb(240, 230, 205), rgb(245, 196, 84), rgb(170, 210, 190) })[i % 3 + 1], Enum.Material.Fabric) end
		-- Round 4 iter2: bunkhouse walls were flat in the interior eye;
		-- vertical battens on back + side walls (decor, off walk lanes).
		for i = -4, 4 do
			BB("BunkBatten", 0.42, h - 1.6, 0.2, i * (w / 9), h / 2 + 0.4, -d / 2 + 0.62,
				rgb(116, 90, 62), Enum.Material.Wood, { shadow = false, decor = true })
		end
		for _, sx in ipairs({ -1, 1 }) do
			for i = -2, 2 do
				BB("BunkBattenSide", 0.2, h - 1.6, 0.42, sx * (w / 2 - 0.62), h / 2 + 0.4, i * (d / 5),
					rgb(116, 90, 62), Enum.Material.Wood, { shadow = false, decor = true })
			end
		end
		for i = -1, 1 do BB("BunkBeam", w - 1.5, 0.8, 0.9, 0, h - 0.2, i * (d / 3.2), rgb(84, 60, 40), Enum.Material.Wood) end
		local lx3, lz3 = L(0, 1.5)
		lantern(g, lx3, h - 2.2, lz3, true, h - 0.4)
	elseif opts.enterable then
		-- ROUND 3 INTERIOR (mine office): floor, rug, desk + ledger +
		-- balance scale, ore-sample shelves, map board, safe, stove,
		-- ceiling beams, one capped PointLight. Doorway stays clear.
		local function IB(name, sx, sy, sz, lx, ly, lz, col, mat, o)
			o = o or {}; o.ry = ry
			local bx, bz = L(lx, lz)
			return box(g, name, sx, sy, sz, bx, ly, bz, col, mat, o)
		end
		IB("OfficeFloor", w - 1, 0.5, d - 1, 0, 1.05, 0, rgb(128, 96, 64), Enum.Material.WoodPlanks, { collide = true })
		for i = -3, 3 do IB("FloorPlankLine", 0.3, 0.54, d - 1.4, i * (w / 7), 1.06, 0, rgb(104, 76, 50), Enum.Material.Wood) end
		IB("OfficeStep", 5.2, 0.5, 2.4, 0, 0.85, d / 2 + 0.8, rgb(116, 86, 56), Enum.Material.WoodPlanks, { collide = true })
		IB("WainscotBack", w - 1.4, 3.4, 0.35, 0, 3.0, -d / 2 + 0.75, rgb(104, 76, 50), Enum.Material.WoodPlanks)
		IB("WainscotWest", 0.35, 3.4, d - 1.4, -w / 2 + 0.75, 3.0, 0, rgb(104, 76, 50), Enum.Material.WoodPlanks)
		IB("WainscotEast", 0.35, 3.4, d - 1.4, w / 2 - 0.75, 3.0, 0, rgb(104, 76, 50), Enum.Material.WoodPlanks)
		IB("OfficeRug", 11, 0.22, 7, 0, 1.42, 1.5, rgb(140, 66, 56), Enum.Material.Fabric)
		IB("OfficeRugInner", 9.4, 0.24, 5.6, 0, 1.44, 1.5, rgb(168, 96, 70), Enum.Material.Fabric)
		IB("OfficeDesk", 9.5, 0.55, 3.6, -5.5, 3.6, -d / 2 + 4.2, rgb(92, 66, 42), Enum.Material.Wood, { collide = true })
		for _, sx in ipairs({ -9.6, -1.4 }) do IB("DeskLeg", 0.7, 2.4, 3.2, sx, 2.3, -d / 2 + 4.2, rgb(76, 54, 36), Enum.Material.Wood, { collide = true }) end
		IB("Ledger", 2.6, 0.35, 1.9, -6.8, 4.05, -d / 2 + 4.2, rgb(240, 230, 205), Enum.Material.Fabric)
		-- round 7 interior: wall clock + sample jars on the desk
		local ckx, ckz = L(8.5, -d / 2 + 0.95)
		cyl(g, "OfficeClockRim", 0.4, 3.85, ckx, 8.9, ckz - 0.08, rgb(84, 60, 40),
			Enum.Material.Wood, { rx = 90, shadow = false, decor = true })
		cyl(g, "OfficeClock", 0.45, 3.4, ckx, 8.9, ckz, rgb(240, 232, 210),
			Enum.Material.SmoothPlastic, { rx = 90, shadow = false, decor = true })
		IB("ClockHandH", 0.22, 1.5, 0.18, 8.5, 9.35, -d / 2 + 1.25, rgb(44, 38, 30),
			Enum.Material.Metal, { shadow = false, decor = true })
		IB("ClockHandM", 1.7, 0.18, 0.18, 8.95, 8.9, -d / 2 + 1.25, rgb(44, 38, 30),
			Enum.Material.Metal, { shadow = false, decor = true })
		for i, kind in ipairs({ "copper", "gem" }) do
			local jx, jz = L(-9.3 + i * 1.7, -d / 2 + 3.1)
			cyl(g, "SampleJar", 1.6, 1.15, jx, 4.7, jz, rgb(190, 220, 230),
				Enum.Material.Glass, { transp = 0.35, refl = 0.4, shadow = false, decor = true })
			oreChunkModel(g, kind, jx, 4.45, jz, 0.7, 9300 + i)
		end
		IB("LedgerCover", 2.8, 0.2, 2.1, -6.8, 3.9, -d / 2 + 4.2, rgb(110, 52, 44), Enum.Material.Leather)
		local scx, scz = L(-2.6, -d / 2 + 4.2)
		cyl(g, "DeskScalePost", 2.6, 0.3, scx, 5.2, scz, rgb(150, 130, 80), Enum.Material.Metal, { refl = 0.4 })
		IB("DeskScaleBeam", 4.4, 0.26, 0.26, -2.6, 6.4, -d / 2 + 4.2, rgb(150, 130, 80), Enum.Material.Metal)
		for _, sgn in ipairs({ -1, 1 }) do
			local px3, pz3 = L(-2.6 + sgn * 2.0, -d / 2 + 4.2)
			cyl(g, "DeskScalePan", 0.24, 1.7, px3, 5.7, pz3, rgb(170, 150, 96), Enum.Material.Metal, { refl = 0.45 })
		end
		oreChunkModel(g, "gold", scx - 2.0, 6.1, scz, 0.95, 4242)
		IB("OfficeChairSeat", 2.3, 0.4, 2.3, -5.5, 2.7, -d / 2 + 7.6, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
		IB("OfficeChairBack", 2.3, 2.8, 0.4, -5.5, 4.2, -d / 2 + 8.7, rgb(84, 60, 40), Enum.Material.Wood)
		-- ore-sample shelves on the east wall
		for sh2 = 0, 2 do
			IB("SampleShelf", 1.9, 0.4, 13, w / 2 - 1.6, 4.2 + sh2 * 2.7, -1, rgb(92, 66, 42), Enum.Material.Wood, { collide = sh2 == 0 })
			for i, kind in ipairs({ "coal", "copper", "gold", "gem" }) do
				local ox3, oz3 = L(w / 2 - 1.6, -5.4 + i * 2.9)
				oreChunkModel(g, kind, ox3, 5.1 + sh2 * 2.7, oz3, 1.25, 7000 + sh2 * 10 + i)
			end
		end
		-- claim map board on the west wall: frame, parchment, claim pins
		IB("MapBoard", 0.4, 6.4, 12, -w / 2 + 0.9, 6.6, -1, rgb(104, 76, 50), Enum.Material.Wood)
		IB("MapParchment", 0.3, 5.6, 11, -w / 2 + 1.15, 6.6, -1, rgb(232, 216, 182), Enum.Material.Fabric)
		for i = 1, 7 do
			local mx2, mz2 = L(-w / 2 + 1.45, -5 + i * 1.45)
			ball(g, "MapPin", 0.42, 0.42, 0.42, mx2, 5.2 + (i % 3) * 1.5, mz2,
				({ rgb(196, 70, 60), rgb(245, 196, 84), rgb(86, 220, 230) })[(i % 3) + 1], Enum.Material.SmoothPlastic)
		end
		-- iron safe + stove with pipe
		IB("OfficeSafe", 3.6, 4.6, 3.2, w / 2 - 3.4, 3.6, -d / 2 + 3.2, rgb(58, 60, 66), Enum.Material.Metal, { collide = true })
		local sfx, sfz = L(w / 2 - 3.4, -d / 2 + 5.0)
		cyl(g, "SafeDial", 0.4, 1.3, sfx, 4.2, sfz, rgb(170, 150, 96), Enum.Material.Metal, { rx = 90, refl = 0.45 })
		local stx, stz = L(-w / 2 + 3.6, d / 2 - 3.6)
		cyl(g, "OfficeStove", 4.2, 3.0, stx, 3.4, stz, rgb(48, 46, 50), Enum.Material.Metal, { collide = true })
		cyl(g, "StovePipe", 7.5, 0.85, stx, 9.2, stz, rgb(70, 68, 72), Enum.Material.Metal)
		ball(g, "StoveGlow", 1.1, 0.8, 0.5, stx, 2.9, stz + 1.45, rgb(255, 140, 50), Enum.Material.Neon, { noJitter = true })

		-- WAVE 5 final detail (assayer eye: flat back wall, bare desk
		-- front): interior wall battens, desk-front slats, hanging ore
		-- sample sacks from the beam. Non-collidable decor.
		for i = -4, 4 do
			IB("OfficeBatten", 0.42, 8.6, 0.22, i * 3.1, 6.4, -d / 2 + 0.62,
				rgb(116, 90, 62), Enum.Material.Wood, { shadow = false, decor = true })
		end
		for i = -2, 2 do
			IB("DeskSlat", 0.5, 2.5, 0.2, -5.5 + i * 1.9, 2.35, -d / 2 + 6.15,
				rgb(76, 54, 36), Enum.Material.Wood, { shadow = false, decor = true })
		end
		for i, kind in ipairs({ "coal", "copper", "gold", "gem" }) do
			local sx3, sz3 = L(3.5 + i * 2.6, -d / 2 + 3.4)
			ball(g, "SampleSack", 1.35, 1.7, 1.35, sx3, 7.6, sz3,
				rgb(168, 138, 96), Enum.Material.Fabric, { shadow = false, decor = true })
			oreChunkModel(g, kind, sx3, 8.75, sz3, 0.8, 9100 + i)
		end
		for i = -1, 1 do IB("CeilingBeam", w - 1.5, 0.8, 0.9, 0, h - 0.4, i * (d / 3.2), rgb(84, 60, 40), Enum.Material.Wood) end
		local lx3, lz3 = L(0, 0)
		lantern(g, lx3, h - 2.4, lz3, true, h - 0.6)
	end
	if opts.chimney then
		local cx, cz = L(w / 3, -d / 5)
		box(g, "Chimney", 2.6, 9, 2.6, cx, h + roofH + 1.5, cz, rgb(128, 96, 84), Enum.Material.Brick, { ry = ry, collide = true })
		box(g, "ChimneyCap", 3.3, 0.6, 3.3, cx, h + roofH + 6.2, cz, rgb(96, 72, 62), Enum.Material.Concrete, { ry = ry })
		for i = 1, 4 do -- smoke puffs (static-ish, animated by NPC loop tag)
			local puff = ball(g, "SmokePuff", 1.6 + i * 0.7, 1.3 + i * 0.5, 1.6 + i * 0.7,
				cx + i * 0.9, h + roofH + 7 + i * 1.7, cz + i * 0.4,
				rgb(214, 210, 208), Enum.Material.SmoothPlastic, { transp = 0.35 + i * 0.1, shadow = false })
			puff:SetAttribute("smoke", i)
		end
	end
	return g
end

---------------------------------------------------------------- SEASONAL
-- Round 7 first-season decor: Winter Gem Festival. Flag OFF by
-- default (CONFIG.Seasons.Enabled); Workspace attribute
-- SeasonalEnabled=true/false overrides live. One model, built /
-- destroyed as a unit, hard part cap, emissive only (no PointLights).
function R7.seasonalEnabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("SeasonalEnabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Seasons.Enabled == true
end
function R7.buildSeasonalDecor(parent)
	local sg = Instance.new("Model"); sg.Name = "SeasonalWinterGemFestival"; sg.Parent = parent
	local snow = rgb(242, 246, 250)
	local ice = rgb(170, 220, 235)
	local gemCols = { rgb(86, 220, 230), rgb(242, 196, 64), rgb(220, 110, 160),
		rgb(120, 220, 150), rgb(170, 140, 240) }
	-- snow caps on the spawn arch + icicles under the beam
	for _, sx in ipairs({ -11, 11 }) do
		ball(sg, "SeasonalSnowCap", 2.3, 1.0, 2.3, sx, 14.95, 64, snow,
			Enum.Material.Snow, { shadow = false, decor = true })
		for i = 0, 3 do
			ball(sg, "SeasonalPostSnow", 1.5, 0.8, 1.5, sx + (i % 2 == 0 and 0.8 or -0.8),
				3 + i * 3.2, 64, snow, Enum.Material.Snow, { shadow = false, decor = true })
		end
	end
	box(sg, "SeasonalBeamSnow", 24.4, 0.55, 1.7, 0, 14.7, 64, snow,
		Enum.Material.Snow, { shadow = false, decor = true })
	for i = 0, 8 do
		wedge(sg, "SeasonalIcicle", 0.42, 1.6 + (i % 3) * 0.5, 0.42, -9.6 + i * 2.4,
			12.55, 64.75, ice, Enum.Material.Glass,
			{ rx = 180, transp = 0.3, refl = 0.4, shadow = false, decor = true })
	end
	sign(sg, "WINTER GEM FESTIVAL", 15, 2.1, 0, 10.15, 64.7, 0,
		rgb(44, 62, 84), rgb(220, 244, 250))
	-- gem garland sagging between the arch posts
	for i = 0, 12 do
		local t = i / 12
		wedge(sg, "SeasonalGarlandGem", 0.75, 1.15, 0.75, -10.4 + 20.8 * t,
			11.15 - math.sin(t * math.pi) * 1.15, 65.15, gemCols[1 + i % 5],
			Enum.Material.Glass, { ry = i * 27, rz = 180, transp = 0.18, refl = 0.55,
				shadow = false, decor = true })
	end
	-- ice lanterns flanking the spawn lane (emissive cores, no lights)
	for _, lp in ipairs({ { -7, 57 }, { 7, 57 }, { -7, 71 }, { 7, 71 } }) do
		cyl(sg, "SeasonalIceLantern", 2.6, 1.7, lp[1], 1.55, lp[2], ice,
			Enum.Material.Glass, { transp = 0.35, refl = 0.45, shadow = false, decor = true })
		ball(sg, "SeasonalLanternCore", 0.8, 1.1, 0.8, lp[1], 1.55, lp[2],
			rgb(255, 214, 140), Enum.Material.Neon,
			{ noJitter = true, shadow = false, decor = true })
		ball(sg, "SeasonalLanternSnow", 2.0, 0.7, 2.0, lp[1], 3.05, lp[2], snow,
			Enum.Material.Snow, { shadow = false, decor = true })
	end
	-- crystal display pedestals
	for _, px in ipairs({ -16.5, 16.5 }) do
		box(sg, "SeasonalPedestal", 3.6, 2.4, 3.6, px, 1.2, 58, rgb(84, 62, 44),
			Enum.Material.WoodPlanks, { collide = true })
		box(sg, "SeasonalPedestalSnow", 3.9, 0.4, 3.9, px, 2.6, 58, snow,
			Enum.Material.Snow, { shadow = false, decor = true })
		for i = 0, 2 do
			wedge(sg, "SeasonalCrystal", 1.0, 2.6 + i * 0.7, 1.0,
				px - 1.0 + i * 1.0, 4.1 + i * 0.35, 58, gemCols[1 + (i + (px > 0 and 2 or 0)) % 5],
				Enum.Material.Glass, { ry = i * 40, rz = (i - 1) * 13, transp = 0.15,
					refl = 0.6, shadow = false, decor = true })
		end
	end
	-- snowman miner with scarf, hat and shouldered pick
	do
		local mx, mz = -19.5, 65
		ball(sg, "SeasonalSnowmanBase", 4.4, 3.4, 4.4, mx, 1.7, mz, snow, Enum.Material.Snow, { collide = true })
		ball(sg, "SeasonalSnowmanMid", 3.2, 2.8, 3.2, mx, 4.6, mz, snow, Enum.Material.Snow, {})
		ball(sg, "SeasonalSnowmanHead", 2.3, 2.2, 2.3, mx, 7.0, mz, snow, Enum.Material.Snow, {})
		for i = 0, 2 do
			ball(sg, "SeasonalSnowmanButton", 0.42, 0.42, 0.3, mx, 5.3 - i * 0.85, mz + 1.55,
				rgb(36, 32, 30), Enum.Material.Slate, { shadow = false, decor = true })
		end
		for _, sx in ipairs({ -0.45, 0.45 }) do
			ball(sg, "SeasonalSnowmanEye", 0.34, 0.34, 0.26, mx + sx, 7.35, mz + 1.05,
				rgb(36, 32, 30), Enum.Material.Slate, { shadow = false, decor = true })
		end
		wedge(sg, "SeasonalSnowmanNose", 0.45, 1.5, 0.45, mx, 7.0, mz + 1.55,
			rgb(232, 128, 52), Enum.Material.SmoothPlastic, { rx = 90, shadow = false, decor = true })
		cyl(sg, "SeasonalSnowmanScarf", 0.85, 2.5, mx, 6.05, mz, rgb(168, 74, 60),
			Enum.Material.Fabric, { shadow = false, decor = true })
		box(sg, "SeasonalScarfTail", 0.8, 2.0, 0.3, mx + 0.8, 4.9, mz + 1.45,
			rgb(150, 64, 52), Enum.Material.Fabric, { shadow = false, decor = true })
		cyl(sg, "SeasonalSnowmanHatBrim", 0.3, 3.1, mx, 8.15, mz, rgb(84, 62, 44),
			Enum.Material.Fabric, { shadow = false, decor = true })
		ball(sg, "SeasonalSnowmanHat", 2.1, 1.3, 2.1, mx, 8.6, mz, rgb(96, 70, 48),
			Enum.Material.Fabric, { shadow = false, decor = true })
		box(sg, "SeasonalSnowPickHandle", 0.3, 5.2, 0.3, mx + 2.6, 5.4, mz - 0.4,
			rgb(122, 88, 56), Enum.Material.Wood, { rz = 18, shadow = false, decor = true })
		box(sg, "SeasonalSnowPickHead", 3.0, 0.45, 0.45, mx + 3.4, 7.9, mz - 0.4,
			rgb(110, 112, 120), Enum.Material.Metal, { shadow = false, decor = true })
	end
	-- gift crates with ribbon crosses
	for i, gp in ipairs({ { 19, 70 }, { 21.6, 68.4 }, { -21.5, 71 } }) do
		local s = 2.6 - (i - 1) * 0.35
		box(sg, "SeasonalGift", s, s, s, gp[1], s / 2 + 0.2, gp[2],
			({ rgb(150, 70, 58), rgb(72, 104, 128), rgb(96, 128, 84) })[i],
			Enum.Material.Fabric, { collide = true, ry = i * 14 })
		box(sg, "SeasonalGiftRibbon", s + 0.12, s + 0.12, 0.55, gp[1], s / 2 + 0.2, gp[2],
			rgb(245, 196, 84), Enum.Material.Fabric, { ry = i * 14, shadow = false, decor = true })
		box(sg, "SeasonalGiftRibbon2", 0.55, s + 0.12, s + 0.12, gp[1], s / 2 + 0.2, gp[2],
			rgb(245, 196, 84), Enum.Material.Fabric, { ry = i * 14, shadow = false, decor = true })
	end
	-- pine wreath with gem studs on the spawn arch post
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		ball(sg, "SeasonalWreath", 0.95, 0.95, 0.6, -11 + math.cos(a) * 2.3,
			8.6 + math.sin(a) * 2.3, 64.95, i % 2 == 0 and rgb(62, 104, 66) or rgb(78, 124, 76),
			Enum.Material.Grass, { shadow = false, decor = true })
		if i % 3 == 0 then
			ball(sg, "SeasonalWreathGem", 0.5, 0.5, 0.4, -11 + math.cos(a) * 2.3,
				8.6 + math.sin(a) * 2.3, 65.35, gemCols[1 + i % 5], Enum.Material.Glass,
				{ transp = 0.15, refl = 0.5, shadow = false, decor = true })
		end
	end
	-- drifts, frozen puddles, snowball stack, sled, cocoa stand
	for i = -3, 3 do
		ball(sg, "SeasonalDrift", 6.5, 1.25, 3.4, i * 10.5, 0.5, 49.5, snow,
			Enum.Material.Snow, { shadow = false, decor = true })
	end
	for _, pp in ipairs({ { -5, 52 }, { 6, 76 }, { -14, 76 } }) do
		cyl(sg, "SeasonalFrozenPuddle", 0.14, 5.4, pp[1], 0.35, pp[2], ice,
			Enum.Material.Glass, { transp = 0.25, refl = 0.55, shadow = false, decor = true })
	end
	for i = 0, 5 do
		ball(sg, "SeasonalSnowball", 1.15, 1.15, 1.15, 13.5 + (i % 3) * 1.25,
			0.75 + math.floor(i / 3) * 1.05, 72.5, snow, Enum.Material.Snow,
			{ shadow = false, decor = true })
	end
	do -- sled leaning by the east planter
		for _, sx in ipairs({ -1, 1 }) do
			box(sg, "SeasonalSledRunner", 0.35, 0.5, 6.4, 23.5 + sx * 1.5, 0.55, 62,
				rgb(96, 70, 48), Enum.Material.Wood, { shadow = false, decor = true })
		end
		for i = 0, 4 do
			box(sg, "SeasonalSledSlat", 3.6, 0.3, 0.95, 23.5, 1.0, 59.6 + i * 1.25,
				rgb(150, 70, 58), Enum.Material.WoodPlanks, { shadow = false, decor = true })
		end
	end
	do -- cocoa stand: table, urn, mugs, snow cap
		box(sg, "SeasonalCocoaTable", 6.5, 0.5, 3.2, -24, 2.9, 58, rgb(96, 70, 46),
			Enum.Material.WoodPlanks, { collide = true })
		for _, sx in ipairs({ -2.8, 2.8 }) do
			box(sg, "SeasonalCocoaLeg", 0.6, 2.7, 2.6, -24 + sx, 1.35, 58,
				rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
		end
		cyl(sg, "SeasonalCocoaUrn", 2.6, 2.2, -25.6, 4.5, 58, rgb(120, 122, 130),
			Enum.Material.Metal, { refl = 0.4 })
		ball(sg, "SeasonalUrnSnow", 2.4, 0.7, 2.4, -25.6, 5.95, 58, snow,
			Enum.Material.Snow, { shadow = false, decor = true })
		for i = 0, 2 do
			cyl(sg, "SeasonalCocoaMug", 0.8, 0.75, -23.2 + i * 1.3, 3.55, 58.6,
				gemCols[i + 1], Enum.Material.Metal, { shadow = false, decor = true })
		end
		sign(sg, "COCOA - 2 COINS", 6.5, 1.6, -24, 6.9, 58.4, 0,
			rgb(64, 44, 28), rgb(250, 232, 190))
	end
	local n = 0
	for _, d in ipairs(sg:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
	print(string.format("SEASONALSTATS parts=%d cap=%d", n, CONFIG.Seasons.PartCap))
	if n > CONFIG.Seasons.PartCap then
		sg:Destroy() -- hard budget: never ship an over-cap set
		return nil
	end
	return sg
end
function R7.syncSeasonal()
	if not R7.seasonalParent then return end
	if R7.seasonalEnabled() and not R7.seasonalModel then
		R7.seasonalModel = R7.buildSeasonalDecor(R7.seasonalParent)
	elseif not R7.seasonalEnabled() and R7.seasonalModel then
		R7.seasonalModel:Destroy()
		R7.seasonalModel = nil
	end
end

---------------------------------------------------------------- ROUND 8
-- Second season: Spring Thaw Festival. One model, OFF by default,
-- attribute Seasonal2Enabled, hard part cap. Placed in the south-east
-- gap opposite the trophy hall so winter + spring can run together.
function R7.season2Enabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("Seasonal2Enabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.SecondSeason.Enabled == true
end
function R7.buildSeason2Decor(parent)
	local sg = Instance.new("Model"); sg.Name = "SeasonalSpringThaw"; sg.Parent = parent
	local leaf = rgb(92, 150, 78); local leaf2 = rgb(118, 170, 92)
	local blossom = rgb(240, 178, 196); local water = rgb(96, 156, 184)
	local cx, cz = 40, 76
	-- thaw arch: two posts + beam + sign + green bunting
	for _, sx in ipairs({ -13, 13 }) do
		cyl(sg, "Seasonal2ArchPost", 14, 1.0, cx + sx, 7, cz - 8,
			rgb(110, 80, 54), Enum.Material.Wood, { collide = true })
		ball(sg, "Seasonal2Blossom", 2.3, 1.9, 2.3, cx + sx, 14.6, cz - 8,
			blossom, Enum.Material.Grass, { shadow = false })
		for i = 0, 3 do
			ball(sg, "Seasonal2Vine", 1.3, 1.1, 1.3,
				cx + sx + (i % 2 == 0 and 0.95 or -0.95), 3 + i * 3.1, cz - 8,
				i % 2 == 0 and leaf or leaf2, Enum.Material.Grass, { shadow = false })
		end
	end
	box(sg, "Seasonal2ArchBeam", 28, 1.1, 1.2, cx, 13.9, cz - 8,
		rgb(110, 80, 54), Enum.Material.Wood)
	sign(sg, "SPRING THAW FESTIVAL", 19, 2.8, cx, 11.6, cz - 7.6, 0,
		rgb(58, 104, 66), rgb(250, 244, 224))
	for i = 0, 10 do
		local t = i / 10
		wedge(sg, "Seasonal2Bunting", 1.9, 2.5, 0.16, cx - 12 + 24 * t,
			12.9 - math.sin(t * math.pi) * 1.6, cz - 7.2,
			({ leaf, blossom, rgb(240, 220, 150), leaf2 })[1 + i % 4],
			Enum.Material.Fabric, { rz = 180, shadow = false })
	end
	-- melt stream: winding water discs + stepping stones + banks
	for i = 0, 7 do
		local sx2 = cx - 14 + i * 4
		local sz2 = cz + 4 + math.sin(i * 1.1) * 3.2
		ball(sg, "Seasonal2Stream", 5.6, 0.35, 4.2, sx2, 0.32, sz2, water,
			Enum.Material.Glass, { refl = 0.5, transp = 0.18, shadow = false })
		ball(sg, "Seasonal2Bank", 6.4, 0.5, 1.6, sx2, 0.3, sz2 - 2.6,
			rgb(104, 128, 78), Enum.Material.Grass, { shadow = false })
		if i % 2 == 0 then
			ball(sg, "Seasonal2StepStone", 2.0, 0.8, 1.7, sx2 + 1, 0.55, sz2,
				rgb(138, 132, 122), Enum.Material.Slate, { shadow = false })
		end
	end
	-- waterwheel on a frame by the stream east end
	do
		local wx, wz = cx + 17, cz + 6
		for _, sx in ipairs({ -1.6, 1.6 }) do
			box(sg, "Seasonal2WheelFrame", 0.7, 9.5, 0.7, wx + sx, 4.75, wz,
				rgb(96, 70, 46), Enum.Material.Wood, { collide = true })
		end
		cyl(sg, "Seasonal2WheelAxle", 4.6, 0.7, wx, 7.6, wz,
			rgb(80, 58, 40), Enum.Material.Wood, { rz = 0 })
		for i = 0, 7 do
			local a = i / 8 * math.pi * 2
			box(sg, "Seasonal2WheelPaddle", 2.6, 1.5, 0.35,
				wx, 7.6 + math.sin(a) * 3.6, wz + math.cos(a) * 3.6,
				rgb(122, 90, 58), Enum.Material.WoodPlanks,
				{ rx = math.deg(a), shadow = false })
			box(sg, "Seasonal2WheelSpoke", 0.4, 7.4, 0.4,
				wx, 7.6, wz, rgb(110, 80, 54), Enum.Material.Wood,
				{ rx = i * 45, shadow = false })
		end
	end
	-- flower beds + seedling crates + watering cans
	for bed = 0, 2 do
		local bx, bz = cx - 12 + bed * 11, cz - 2
		box(sg, "Seasonal2Bed", 8.5, 1.1, 3.6, bx, 0.75, bz,
			rgb(110, 80, 54), Enum.Material.WoodPlanks, { collide = true })
		box(sg, "Seasonal2BedSoil", 8.1, 0.4, 3.2, bx, 1.4, bz,
			rgb(84, 62, 44), Enum.Material.Ground, { shadow = false })
		for i = 0, 6 do
			local fx = bx - 3.4 + i * 1.15
			cyl(sg, "Seasonal2Stem", 1.5, 0.2, fx, 2.2, bz + (i % 2) * 1.2 - 0.6,
				leaf, Enum.Material.Grass, { shadow = false })
			ball(sg, "Seasonal2Flower", 0.85, 0.95, 0.85, fx, 3.25,
				bz + (i % 2) * 1.2 - 0.6,
				({ blossom, rgb(240, 214, 110), rgb(226, 130, 110), rgb(240, 240, 230) })[1 + i % 4],
				Enum.Material.SmoothPlastic, { shadow = false })
		end
	end
	for ci = 0, 2 do
		local kx, kz = cx - 16, cz + 1 + ci * 4.5
		box(sg, "Seasonal2Crate", 4.0, 1.5, 3.0, kx, 0.95, kz,
			rgb(146, 112, 72), Enum.Material.WoodPlanks)
		for i = 0, 3 do
			ball(sg, "Seasonal2Seedling", 0.65, 0.9, 0.65, kx - 1.4 + i * 0.95,
				2.1, kz, leaf2, Enum.Material.Grass, { shadow = false })
		end
	end
	-- birdhouses + puddles + grass tufts
	for _, bp in ipairs({ { cx - 18, cz - 6 }, { cx + 19, cz - 4 } }) do
		cyl(sg, "Seasonal2BirdPost", 7.5, 0.55, bp[1], 3.75, bp[2],
			rgb(96, 70, 46), Enum.Material.Wood)
		box(sg, "Seasonal2Birdhouse", 2.4, 2.8, 2.4, bp[1], 8.9, bp[2],
			rgb(238, 228, 204), Enum.Material.WoodPlanks)
		wedge(sg, "Seasonal2BirdRoof", 3.2, 1.6, 3.2, bp[1], 11, bp[2],
			rgb(150, 84, 60), Enum.Material.Metal)
		ball(sg, "Seasonal2BirdHole", 0.9, 0.9, 0.3, bp[1], 9.5, bp[2] - 1.25,
			rgb(52, 54, 58), Enum.Material.SmoothPlastic, { shadow = false })
	end
	for _, pp in ipairs({ { cx - 8, cz + 11 }, { cx + 9, cz + 12 }, { cx + 2, cz - 12 } }) do
		ball(sg, "Seasonal2Puddle", 6.2, 0.3, 4.4, pp[1], 0.3, pp[2], water,
			Enum.Material.Glass, { refl = 0.5, transp = 0.15, shadow = false })
	end
	for i = 0, 11 do
		ball(sg, "Seasonal2Tuft", 1.6, 0.9, 1.6, cx - 18 + (i % 6) * 7.2,
			0.65, i < 6 and cz - 13 or cz + 13.5,
			i % 2 == 0 and leaf2 or leaf, Enum.Material.Grass, { shadow = false })
	end
	local n = 0
	for _, d in ipairs(sg:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
	print(string.format("SEASONAL2STATS parts=%d cap=%d", n, CONFIG.SecondSeason.PartCap))
	if n > CONFIG.SecondSeason.PartCap then sg:Destroy(); return nil end
	return sg
end
function R7.syncSeason2()
	if not R7.seasonalParent then return end
	if R7.season2Enabled() and not R8.season2Model then
		R8.season2Model = R7.buildSeason2Decor(R7.seasonalParent)
	elseif not R7.season2Enabled() and R8.season2Model then
		R8.season2Model:Destroy(); R8.season2Model = nil
	end
end

-- Trophy hall (south-west gap, open front facing the street):
-- achievement plaques, ore collection pedestals with shape badges,
-- golden pick replica. Plaques show goals; TROPHIES panel shows
-- the player's own save progress.
local TROPHY_PLAQUES = {
	{ "FIRST CONTRACT", "finish 1 contract" }, { "CREW REGULAR", "finish 10 contracts" },
	{ "DEEP LEGEND", "finish 50 contracts" }, { "SHARP PICK", "land 100 PERFECT swings" },
	{ "CRACK MASTER", "land 1,000 PERFECT swings" }, { "HAULER", "sell 1,000 ore chunks" },
	{ "ALL FOUR ORES", "100 sold of every ore" }, { "LEVEL 10", "reach level 10" },
}
local function buildTrophyHall(hub)
	local th = Instance.new("Model"); th.Name = "TrophyHall"; th.Parent = hub
	local cx, cz = -30, 72 -- hub-compact: trophies near spawn (0,64), front open to street
	box(th, "TrophyPad", 36, 0.55, 22, cx, 0.45, cz, rgb(138, 128, 116),
		Enum.Material.Cobblestone, { collide = true })
	for i = -3, 3 do
		box(th, "TrophyPadJoint", 0.3, 0.6, 21, cx + i * 5, 0.48, cz,
			rgb(112, 102, 90), Enum.Material.Cobblestone, { shadow = false })
	end
	for i, kind in ipairs(ORE_KINDS) do
		box(th, "TrophyRug_" .. kind, 2.2, 0.18, 15, cx - 12 + (i - 1) * 8,
			0.82, cz - 1, ORES[kind].color, Enum.Material.Fabric, { shadow = false })
	end
	box(th, "TrophyBackWall", 36, 15, 1.2, cx, 8.2, 86, rgb(150, 118, 88),
		Enum.Material.WoodPlanks, { collide = true })
	for i = 0, 8 do
		box(th, "TrophyWallBatten", 0.8, 14.4, 0.5, cx - 16 + i * 4, 8.2, 85.3,
			rgb(122, 92, 62), Enum.Material.Wood, { shadow = false })
	end
	box(th, "TrophyWainscot", 36, 3.6, 0.5, cx, 2.4, 85.2, rgb(96, 70, 46),
		Enum.Material.Wood, { shadow = false })
	for _, sx in ipairs({ -18, 18 }) do
		box(th, "TrophySideWall", 1.1, 12, 16, cx + sx, 6.7, cz + 2,
			rgb(150, 118, 88), Enum.Material.WoodPlanks, { collide = true })
		box(th, "TrophySideTrim", 1.7, 0.8, 16, cx + sx, 13.1, cz + 2,
			rgb(96, 70, 46), Enum.Material.Wood)
		for wi = 0, 2 do
			box(th, "TrophyGlass", 0.35, 3.0, 3.8, cx + sx * 0.985, 10.4,
				cz - 3 + wi * 5, rgb(170, 200, 214), Enum.Material.Glass,
				{ transp = 0.25, refl = 0.35, shadow = false })
		end
	end
	wedge(th, "TrophyRoof", 38, 5, 13, cx, 17.6, cz - 3.4, rgb(94, 64, 48),
		Enum.Material.WoodPlanks, { ry = 180 })
	wedge(th, "TrophyRoof", 38, 5, 13, cx, 17.6, cz + 7.4, rgb(86, 58, 44),
		Enum.Material.WoodPlanks)
	box(th, "TrophyRidge", 38, 0.9, 1.8, cx, 20.3, cz + 2, rgb(70, 52, 36),
		Enum.Material.Wood)
	sign(th, "TROPHY HALL", 22, 3.6, cx, 15.2, cz - 9.6, 180,
		rgb(64, 44, 28), rgb(250, 232, 190))
	sign(th, "your contracts, perfects + ore haul - open TROPHIES", 26, 2.2,
		cx, 12.7, cz - 9.6, 180, rgb(238, 230, 208), rgb(64, 44, 28))
	for _, px in ipairs({ cx - 15, cx - 5, cx + 5, cx + 15 }) do
		cyl(th, "TrophyColumn", 13.5, 1.0, px, 7.4, cz - 9,
			rgb(110, 80, 54), Enum.Material.Wood, { collide = true })
		ball(th, "TrophyFinial", 1.4, 1.4, 1.4, px, 14.6, cz - 9,
			rgb(196, 158, 62), Enum.Material.Metal, { shadow = false })
		lantern(th, px, 11.6, cz - 7.6, false, 13.2) -- emissive only
	end
	for i, pl in ipairs(TROPHY_PLAQUES) do
		local row = i <= 4 and 0 or 1
		local col = (i - 1) % 4
		sign(th, pl[1] .. "\n" .. pl[2], 7.6, 3.4, cx - 12.6 + col * 8.4,
			11.6 - row * 4.3, 85.2, 180,
			row == 0 and rgb(84, 62, 40) or rgb(138, 98, 32), rgb(250, 240, 214))
	end
	for i, kind in ipairs(ORE_KINDS) do
		local px = cx - 12 + (i - 1) * 8
		box(th, "TrophyPedestal_" .. kind, 4.8, 3.2, 4.8, px, 2.3, cz + 4,
			rgb(112, 102, 90), Enum.Material.Slate, { collide = true })
		box(th, "TrophyPedestalCap_" .. kind, 5.3, 0.5, 5.3, px, 4.1, cz + 4,
			ORES[kind].color, Enum.Material.Metal)
		oreChunkModel(th, kind, px, 5.2, cz + 4, 2.6, 7700 + i)
		oreShapeBadge(th, kind, px, 2.4, cz + 1.45, 180, 1.2)
		sign(th, oreTag(kind):upper(), 6.6, 1.9, px, 7.6, cz + 4, 180,
			rgb(238, 230, 208), rgb(64, 44, 28))
	end
	-- golden pick replica on a centre plinth
	box(th, "TrophyPlinth", 5.6, 2.0, 5.6, cx, 1.7, cz - 3, rgb(96, 70, 46),
		Enum.Material.Wood, { collide = true })
	cyl(th, "TrophyPlinthDisc", 0.4, 5.6, cx, 2.9, cz - 3,
		rgb(242, 196, 64), Enum.Material.Metal)
	box(th, "TrophyPickHandle", 0.5, 6.0, 0.5, cx - 1.0, 5.8, cz - 3,
		rgb(242, 196, 64), Enum.Material.Metal, { rz = 18 })
	box(th, "TrophyPickHead", 4.6, 0.7, 0.7, cx + 0.3, 8.6, cz - 3,
		rgb(232, 186, 70), Enum.Material.Metal, { rz = -8 })
	wedge(th, "TrophyPickTipL", 0.7, 1.9, 0.7, cx - 2.1, 8.0, cz - 3,
		rgb(232, 186, 70), Enum.Material.Metal, { rz = 160 })
	wedge(th, "TrophyPickTipR", 0.7, 1.9, 0.7, cx + 2.6, 8.3, cz - 3,
		rgb(232, 186, 70), Enum.Material.Metal, { rz = 200 })
	sign(th, "THE GOLDEN PICK", 13, 2.4, cx, 4.6, cz - 6.8, 180,
		rgb(138, 98, 32), rgb(250, 240, 214))
	for _, bx in ipairs({ cx - 13, cx + 13 }) do
		box(th, "TrophyBench", 9, 0.45, 2.2, bx, 1.9, cz - 6,
			rgb(134, 100, 66), Enum.Material.WoodPlanks, { collide = true })
		for _, lx in ipairs({ -3.6, 3.6 }) do
			box(th, "TrophyBenchLeg", 0.6, 1.5, 1.9, bx + lx, 1.1, cz - 6,
				rgb(70, 52, 36), Enum.Material.Wood)
		end
	end
	-- wave 2 (render read: pick blocked plaques): assay side table with
	-- balance scale + labelled sample jars, hanging lantern row.
	box(th, "TrophyAssayTable", 9, 0.5, 3.4, cx + 12.5, 3.4, cz + 8,
		rgb(120, 88, 58), Enum.Material.WoodPlanks, { collide = true })
	for _, lx in ipairs({ -4, 4 }) do
		box(th, "TrophyAssayLeg", 0.6, 3.2, 3.0, cx + 12.5 + lx, 1.8, cz + 8,
			rgb(84, 60, 40), Enum.Material.Wood)
	end
	box(th, "TrophyScalePost", 0.35, 3.4, 0.35, cx + 9.8, 5.3, cz + 8,
		rgb(70, 70, 78), Enum.Material.Metal)
	box(th, "TrophyScaleBeam", 4.6, 0.3, 0.3, cx + 9.8, 7.0, cz + 8,
		rgb(150, 150, 158), Enum.Material.Metal, { rz = 4 })
	for _, sx in ipairs({ -2.1, 2.1 }) do
		cyl(th, "TrophyScalePan", 0.25, 1.7, cx + 9.8 + sx, 6.1 - sx * 0.06, cz + 8,
			rgb(190, 160, 90), Enum.Material.Metal)
	end
	for i, kind in ipairs(ORE_KINDS) do
		local jx = cx + 12.6 + (i - 1) * 1.9
		cyl(th, "TrophySampleJar", 1.9, 1.3, jx, 4.6, cz + 8,
			rgb(210, 226, 230), Enum.Material.Glass, { transp = 0.35 })
		ball(th, "TrophySampleOre", 0.95, 0.95, 0.95, jx, 4.1, cz + 8,
			ORES[kind].color, Enum.Material.Slate)
		oreShapeBadge(th, kind, jx, 4.7, cz + 7.2, 180, 0.55)
	end
	box(th, "TrophyLedger", 2.6, 0.35, 1.9, cx + 11.2, 3.85, cz + 6.9,
		rgb(238, 230, 208), Enum.Material.SmoothPlastic, { ry = 14 })
	for i = 0, 4 do
		local lx = cx - 14 + i * 7
		box(th, "TrophyLanternCord", 0.18, 2.2, 0.18, lx, 13.6, cz - 8.6,
			rgb(50, 44, 38), Enum.Material.Metal, { shadow = false })
		box(th, "TrophyLantern", 1.1, 1.4, 1.1, lx, 11.8, cz - 8.6,
			rgb(255, 214, 140), Enum.Material.Neon, { shadow = false })
		box(th, "TrophyLanternCap", 1.5, 0.35, 1.5, lx, 12.7, cz - 8.6,
			rgb(64, 48, 34), Enum.Material.Metal, { shadow = false })
	end
	local n = 0
	for _, d in ipairs(th:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
	print(string.format("TROPHYSTATS parts=%d cap=%d", n, CONFIG.TrophyHall.PartCap))
	return th
end

-- Work-light poles (street/plaza/trophy): emissive heads only, no
-- new PointLights; dusk turns them Neon bright.
local function buildWorkLights(hub)
	for _, sp in ipairs({ { -58, 52 }, { 58, 52 }, { -120, 44 }, { 120, 44 },
		{ -16, 60 }, { 30, 60 } }) do
		cyl(hub, "WorkLightBase", 0.7, 2.4, sp[1], 0.55, sp[2],
			rgb(112, 102, 90), Enum.Material.Slate)
		cyl(hub, "WorkLightPole", 14, 0.6, sp[1], 7.6, sp[2],
			rgb(74, 74, 82), Enum.Material.Metal, { collide = true })
		box(hub, "WorkLightArm", 3.2, 0.45, 0.45, sp[1], 14.8, sp[2],
			rgb(74, 74, 82), Enum.Material.Metal)
		for _, sx in ipairs({ -1.25, 1.25 }) do
			local head = box(hub, "WorkLightHead", 1.4, 0.8, 1.05,
				sp[1] + sx, 14.25, sp[2], rgb(226, 230, 224),
				Enum.Material.Glass, { noJitter = true, shadow = false })
			table.insert(R8.workLights, head)
		end
	end
end

local function buildHub()
	local hub = Instance.new("Folder"); hub.Name = "Hub"; hub.Parent = world
	-- ground: big collide slab under dirt/grass patch discs (no flat look)
	box(hub, "HubGround", 280, 2, 220, 0, -1.05, 20, rgb(104, 122, 66), Enum.Material.Ground, { collide = true })
	local groundCols = { rgb(92, 142, 70), rgb(118, 158, 76), rgb(142, 122, 78), rgb(76, 132, 78), rgb(156, 132, 84) }
	for i = 1, 34 do
		local gx = rng:NextNumber(-130, 130)
		local gz = rng:NextNumber(-80, 120)
		if math.abs(gz - 30) > 13 then -- keep main street clear
			ball(hub, "GroundPatch", rng:NextNumber(8, 19), 0.5, rng:NextNumber(6, 14),
				gx, 0.02, gz, groundCols[rng:NextInteger(1, #groundCols)],
				rng:NextNumber() < 0.5 and Enum.Material.Grass or Enum.Material.Ground,
				{ ry = rng:NextNumber(0, 360), jitter = 0.12, shadow = false, decor = true })
		end
	end
	-- main street: packed dirt discs + wheel ruts + boardwalks
	for x = -130, 130, 12 do
		ball(hub, "Street", 13, 0.5, 19, x + rng:NextNumber(-1.5, 1.5), 0.06, 30,
			rgb(168, 128, 80), Enum.Material.Ground, { jitter = 0.1, shadow = false, decor = true })
	end
	for _, rz in ipairs({ 24.5, 35.5 }) do
		for x = -125, 125, 10 do
			ball(hub, "Rut", 8, 0.34, 1.5, x, 0.14, rz + rng:NextNumber(-0.4, 0.4),
				rgb(128, 92, 58), Enum.Material.Ground, { shadow = false, decor = true })
		end
	end
	for _, bz in ipairs({ 16.5, 43.5 }) do
		for x = -120, 120, 5.6 do
			box(hub, "Boardwalk", 5.35, 0.42, 5.6, x, 0.42, bz, rgb(134, 100, 66),
				Enum.Material.WoodPlanks, { collide = true, jitter = 0.09 })
		end
		for x = -120, 120, 15.5 do
			box(hub, "BoardwalkPost", 0.6, 0.9, 0.6, x, 0.1, bz - 2.6, rgb(96, 70, 46), Enum.Material.Wood)
			box(hub, "BoardwalkPost", 0.6, 0.9, 0.6, x, 0.1, bz + 2.6, rgb(96, 70, 46), Enum.Material.Wood)
		end
	end
	-- buildings row (north side faces street, ry=0 front = +z)
	building(hub, -34, 2, 0, 34, 24, 13, rgb(238, 150, 84), rgb(38, 142, 150), "PICK & PACK OUTFITTERS",
		{ porch = true, lamp = true, windows = { -11, 11 }, shutter = rgb(120, 72, 52) })
	building(hub, 34, 0, 0, 30, 22, 12, rgb(250, 224, 168), rgb(42, 132, 146), "ASSAYER'S OFFICE",
		{ porch = true, lamp = true, windows = { -9.5, 9.5 }, shutter = rgb(66, 84, 96), enterable = true })
	building(hub, -96, 2, 0, 28, 20, 11, rgb(150, 196, 124), rgb(196, 84, 58), "ORE EXCHANGE",
		{ porch = true, windows = { -8.5, 8.5 } })
	building(hub, 96, 2, 0, 28, 20, 11, rgb(232, 116, 84), rgb(74, 82, 96), "BLACKSMITH",
		{ porch = true, chimney = true, windows = { -8.5, 8.5 }, shutter = rgb(90, 60, 48) })
	-- south side (faces -z toward street: ry=180)
	building(hub, -70, 74, 180, 30, 20, 11, rgb(196, 150, 224), rgb(84, 96, 168), "LANTERN & LAMP CO.",
		{ porch = true, lamp = true, windows = { -9, 9 } })
	building(hub, 78, 74, 180, 32, 20, 12, rgb(140, 200, 140), rgb(150, 96, 58), "TIMBER YARD OFFICE",
		{ porch = true, windows = { -10, 10 } })
	-- contract plaza (no physical board -- TAKE A JOB tab only, Bobby Jan 1)
	local plaza = Instance.new("Model"); plaza.Name = "ContractPlaza"; plaza.Parent = hub
	for i = 1, 18 do
		local a = i / 18 * math.pi * 2
		ball(plaza, "PlazaStone", 7.5, 0.6, 6, 16 + math.cos(a) * rng:NextNumber(4, 15), 0.1,
			52 + math.sin(a) * rng:NextNumber(3, 10), rgb(138, 128, 116), Enum.Material.Cobblestone,
			{ ry = rng:NextNumber(0, 360) })
	end
	lantern(plaza, 6.5, 6.4, 47, true, 8.2)
	lantern(plaza, 25.5, 6.4, 47, true, 8.2)
	for _, s in ipairs({ -1, 1 }) do
		box(plaza, "LampPost", 0.55, 8.4, 0.55, 16 + s * 9.5, 4.2, 47, rgb(70, 52, 36), Enum.Material.Wood, { collide = true })
	end
	-- assayer price board beside office
	local prices = orePrices()
	sign(hub, string.format("TODAY Coal %d - Copper %d - Gold %d - Gem %d",
		prices.coal, prices.copper, prices.gold, prices.gem),
		19, 2.6, 34, 7.4, 14.6, 0, rgb(48, 52, 58), rgb(255, 224, 150))
	-- hold-E shop prompt + click tutorial at spawn (jobs: TAKE A JOB tab)
	local shopAnchor = box(hub, "ShopAnchor", 2, 2, 2, -34, 4, 16,
		rgb(255, 255, 255), Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false })
	prompt(shopAnchor, "Open outfitters", "Pick & Pack", 16, function(p)
		R.OpenPanel:FireClient(p, "shop")
	end, 0.6)
	-- Crew-C declutter: no physical HOW IT WORKS board (HOW TO PLAY
	-- UI + objective bar + foreman dialogue already teach the verb).
	for i = 0, 7 do box(hub, "SpawnPlank", 4.6, 0.35, 1.9, 3 + i * 1.6, 0.4, 63 - i * 2.9, rgb(128, 94, 62), Enum.Material.WoodPlanks, { collide = true, ry = -18 + (i % 2) * 3 }) end
	-- ore-cart planters flanking spawn
	for _, sx in ipairs({ -10, 10 }) do
		box(hub, "PlanterCart", 6.5, 1.8, 3, sx, 1.1, 68, rgb(96, 70, 44), Enum.Material.WoodPlanks, { collide = true })
		for i = -2, 2 do
			ball(hub, "PlanterBush", 1.3, 1.0, 1.3, sx + i * 1.3, 2.4, 68,
				rgb(86, 124, 70), Enum.Material.Grass)
			ball(hub, "PlanterFlower", 0.45, 0.45, 0.45, sx + i * 1.3 + 0.3, 3.0, 67.6,
				rgb(232, 196, 110), Enum.Material.SmoothPlastic)
		end
		for _, wx in ipairs({ -2.4, 2.4 }) do
			ball(hub, "PlanterWheel", 1.1, 1.1, 0.5, sx + wx, 0.55, 69.6, rgb(52, 44, 38), Enum.Material.Wood)
		end
	end
	-- darker worn-dirt patches + crate/barrel clusters so the street
	-- foreground is not a pale flat sheet
	for i = 1, 24 do
		local gx = rng:NextNumber(-170, 170)
		local gz = rng:NextNumber(38, 92)
		ball(hub, "WornDirt", rng:NextNumber(6, 13), 0.42, rng:NextNumber(4, 9),
			gx, 0.16, gz, ({ rgb(104, 88, 64), rgb(94, 96, 70), rgb(116, 98, 72) })[rng:NextInteger(1, 3)],
			Enum.Material.Ground, { ry = rng:NextNumber(0, 360), jitter = 0.1, shadow = false, decor = true })
	end
	for _, cx in ipairs({ -52, -14, 44, 88 }) do
		box(hub, "Crate", 3.2, 3.2, 3.2, cx, 1.9, 47.5, rgb(134, 100, 66), Enum.Material.WoodPlanks, { collide = true, ry = rng:NextNumber(-14, 14) })
		box(hub, "CrateTop", 2.5, 2.5, 2.5, cx + 0.4, 4.7, 47.5, rgb(146, 110, 74), Enum.Material.WoodPlanks, { ry = rng:NextNumber(-20, 20) })
		cyl(hub, "Barrel", 3.6, 2.3, cx + 4.2, 2.1, 47.8, rgb(96, 70, 44), Enum.Material.Wood, {})
		cyl(hub, "BarrelBand", 0.5, 2.45, cx + 4.2, 3.1, 47.8, rgb(70, 66, 72), Enum.Material.Metal, {})
		cyl(hub, "BarrelBand", 0.5, 2.45, cx + 4.2, 1.2, 47.8, rgb(70, 66, 72), Enum.Material.Metal, {})
	end
	for i = 0, 3 do local px2 = -46 + i * 3.2 -- pick rack on outfitters porch
		box(hub, "PorchPickHandle", 0.26, 5.0, 0.26, px2, 3.4, 17.8, rgb(122, 88, 56), Enum.Material.Wood, { rx = -16 })
		box(hub, "PorchPickHead", 2.3, 0.36, 0.36, px2, 5.85, 17.1, rgb(110, 112, 120), Enum.Material.Metal)
	end
	box(hub, "ScaleBase", 3.4, 0.7, 2.2, 26, 1.35, 17.5, rgb(84, 86, 94), Enum.Material.Metal, { collide = true })
	cyl(hub, "ScalePost", 4.6, 0.34, 26, 3.9, 17.5, rgb(150, 130, 80), Enum.Material.Metal, { refl = 0.4 })
	box(hub, "ScaleBeam", 5.6, 0.3, 0.3, 26, 6.1, 17.5, rgb(150, 130, 80), Enum.Material.Metal)
	for _, s in ipairs({ -1, 1 }) do cyl(hub, "ScalePan", 0.28, 2.0, 26 + s * 2.6, 5.2, 17.5, rgb(170, 150, 96), Enum.Material.Metal, { refl = 0.45 }) end
	oreChunkModel(hub, "gold", 23.4, 5.7, 17.5, 1.1, 31337)
	-- headframe + decorative shaft (north-east), rails into it
	local hf = Instance.new("Model"); hf.Name = "Headframe"; hf.Parent = hub
	local hx, hz = 58, -64
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		box(hf, "HeadLeg", 1.4, 34, 1.4, hx + sx * 7, 17, hz + sz * 7, rgb(96, 70, 46),
			Enum.Material.Wood, { rz = sx * 9, rx = -sz * 9, collide = true })
	end end
	for lvl = 1, 4 do
		local y = lvl * 7.5
		local inset = 7 - lvl * 0.9
		for _, s in ipairs({ -1, 1 }) do
			box(hf, "HeadBraceH", inset * 2 + 1.5, 0.8, 0.8, hx, y, hz + s * inset, rgb(84, 60, 40), Enum.Material.Wood)
			box(hf, "HeadBraceH", 0.8, 0.8, inset * 2 + 1.5, hx + s * inset, y, hz, rgb(84, 60, 40), Enum.Material.Wood)
			box(hf, "HeadBraceX", 0.6, 10.5, 0.6, hx + s * inset, y - 3.4, hz, rgb(76, 54, 36), Enum.Material.Wood, { rz = s * 38 })
		end
	end
	cyl(hf, "SheaveWheel", 1.2, 7, hx, 33, hz, rgb(70, 70, 76), Enum.Material.Metal, { rz = 0 })
	for i = 1, 6 do
		local a = i / 6 * math.pi * 2
		box(hf, "SheaveSpoke", 0.5, 6.4, 0.5, hx + math.cos(a) * 0.0, 33, hz, rgb(90, 90, 98),
			Enum.Material.Metal, { rx = math.deg(a) })
	end
	box(hf, "Cage", 6, 7, 6, hx, 4.5, hz, rgb(80, 78, 84), Enum.Material.Metal, { collide = true, transp = 0.25 })
	for i = -2, 2 do
		box(hf, "CageBar", 0.35, 7, 0.35, hx + i * 1.4, 4.5, hz + 3.05, rgb(58, 58, 64), Enum.Material.Metal)
	end
	cyl(hf, "Cable", 24, 0.22, hx, 21, hz, rgb(40, 40, 44), Enum.Material.Metal)
	rockCluster(hf, hx - 12, 2, hz - 8, 5, "brown", 777, { count = 12, collide = true })
	rockCluster(hf, hx + 13, 1.6, hz + 6, 4, "slate", 778, { count = 10, collide = true })
	sign(hf, "No. 3 SHAFT", 13, 2.8, hx, 12, hz + 10.5, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	-- rail line through town to headframe + parked carts
	rails(hub, -230, -34, 52, -34)
	rails(hub, 52, -34, hx, hz + 12)
	-- water tower
	local wt = Instance.new("Model"); wt.Name = "WaterTower"; wt.Parent = hub
	local tx, tz = -58, -70
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		box(wt, "TowerLeg", 1.1, 26, 1.1, tx + sx * 6, 13, tz + sz * 6, rgb(96, 70, 46),
			Enum.Material.Wood, { rz = sx * 7, rx = -sz * 7, collide = true })
	end end
	for lvl = 1, 3 do
		box(wt, "TowerBrace", 13.5, 0.7, 0.7, tx, lvl * 7, tz + 6 - lvl * 0.7, rgb(84, 60, 40), Enum.Material.Wood)
		box(wt, "TowerBrace", 13.5, 0.7, 0.7, tx, lvl * 7, tz - 6 + lvl * 0.7, rgb(84, 60, 40), Enum.Material.Wood)
	end
	cyl(wt, "Tank", 13, 15, tx, 32, tz, rgb(140, 104, 72), Enum.Material.WoodPlanks, { collide = true })
	for _, dy in ipairs({ 27, 32, 37 }) do
		cyl(wt, "TankBand", 0.5, 15.3, tx, dy, tz, rgb(70, 68, 72), Enum.Material.Metal)
	end
	wedge(wt, "TankRoof", 16.5, 5.5, 16.5, tx, 41.2, tz, rgb(96, 64, 48), Enum.Material.WoodPlanks, { ry = 45 })
	cyl(wt, "Spout", 9, 0.8, tx + 6, 22, tz + 6, rgb(90, 90, 96), Enum.Material.Metal, { rz = 38 })
	-- blacksmith forge glow + anvil + grindstone
	local forge = box(hub, "ForgeFire", 4.2, 2.2, 3, 96, 2.2, 17.5, rgb(255, 140, 50),
		Enum.Material.Neon, { noJitter = true })
	pointLight(forge, rgb(255, 150, 70), 26, 1.8)
	rockCluster(hub, 96, 1.2, 17.5, 2.6, "dark", 555, { count = 7 })
	box(hub, "Anvil", 3.2, 1.1, 1.3, 90, 2.1, 18, rgb(84, 86, 94), Enum.Material.Metal, { refl = 0.4, collide = true })
	wedge(hub, "AnvilHorn", 1.8, 0.9, 1.0, 88.1, 2.1, 18, rgb(84, 86, 94), Enum.Material.Metal, { ry = 90 })
	cyl(hub, "AnvilStump", 1.7, 2.2, 90, 0.85, 18, rgb(104, 76, 50), Enum.Material.Wood, { collide = true })
	cyl(hub, "Grindstone", 0.9, 4.4, 103, 2.6, 18, rgb(150, 148, 152), Enum.Material.Concrete, { rz = 0 })
	-- ore piles + sample chunks by exchange, timber stacks, crates/barrels
	for i, kind in ipairs({ "coal", "copper", "gold", "gem" }) do
		local ox = -112 + i * 8.5
		rockCluster(hub, ox, 1.0, 17, 2.8, "dark", 900 + i, { count = 9 })
		for c = 1, 5 do
			oreChunkModel(hub, kind, ox + rng:NextNumber(-2.4, 2.4), 1.7 + rng:NextNumber(0, 0.8),
				17 + rng:NextNumber(-2, 2), 1.5, 950 + i * 10 + c)
		end
		sign(hub, (ORES[kind].shape .. " " .. ORES[kind].name):upper(), 6.4, 1.7, ox, 4.6, 20.6, 0, rgb(64, 44, 28), rgb(250, 232, 190))
		oreShapeBadge(hub, kind, ox + 3.4, 4.6, 20.85, 0, 0.85)
	end
	for stack = 1, 4 do
		local sx = 58 + stack * 11
		for row = 0, 2 do for col = 0, 3 - row do
			cyl(hub, "Log", 13, 1.5, sx, 0.8 + row * 1.35, 62 + col * 1.6 - row * 0.8,
				rgb(116, 84, 56), Enum.Material.Wood, { rz = 0, ry = 90, collide = row == 0 })
		end end
	end
	for i = 1, 26 do
		local cx = rng:NextNumber(-190, 190)
		local cz = rng:NextNumber() < 0.5 and rng:NextNumber(12, 15) or rng:NextNumber(46, 50)
		if rng:NextNumber() < 0.5 then barrel(hub, cx, cz) else crate(hub, cx, cz, 0, rng:NextNumber(2, 3.2), rng:NextNumber(0, 40)) end
	end
	-- fences, lamp posts along street, hitching rails
	for x = -200, 200, 24 do
		if math.abs(x) > 26 then
			box(hub, "LampPost", 0.55, 9.5, 0.55, x, 4.75, 18.5, rgb(70, 52, 36), Enum.Material.Wood, { collide = true })
			box(hub, "LampArm", 0.4, 0.4, 2.6, x, 9.3, 19.6, rgb(70, 52, 36), Enum.Material.Wood)
			lantern(hub, x, 8.2, 20.7, math.abs(x) % 48 < 24, 9.2)
		end
	end
	for _, fz in ipairs({ -14, 96 }) do
		for x = -210, 210, 10.5 do
			if rng:NextNumber() < 0.92 then
				box(hub, "FencePost", 0.55, 3.6, 0.55, x, 1.8, fz + rng:NextNumber(-0.3, 0.3),
					rgb(110, 82, 56), Enum.Material.Wood, { rz = rng:NextNumber(-3, 3), collide = true })
			end
		end
		for _, fy in ipairs({ 1.5, 2.9 }) do
			for x = -205, 205, 10.5 do
				box(hub, "FenceRail", 10.6, 0.42, 0.3, x, fy, fz, rgb(122, 92, 62), Enum.Material.Wood,
					{ rz = rng:NextNumber(-1.6, 1.6) })
			end
		end
	end
	-- pines + rock outcrops dressing (kept off street/plaza)
	for i = 1, 20 do
		local px = rng:NextNumber(-135, 135)
		local pz = rng:NextNumber(-85, 125)
		if math.abs(pz - 30) > 34 and math.abs(px) > 30 or math.abs(pz) > 120 then
			pine(hub, px, pz, rng:NextNumber(0.8, 1.5), 4000 + i)
		end
	end
	for i = 1, 14 do
		local px = rng:NextNumber(-130, 130)
		local pz = rng:NextNumber(-80, 120)
		if math.abs(pz - 30) > 30 then
			rockCluster(hub, px, rng:NextNumber(0.6, 1.8), pz, rng:NextNumber(2, 4.6),
				({ "slate", "brown", "redrock" })[rng:NextInteger(1, 3)], 5000 + i,
				{ count = 9, collide = true })
		end
	end

	-- south dressing: prospector tents, wagon, grass tufts
	for _, tent in ipairs({ { -120, 118, 20 }, { -96, 128, -14 }, { 118, 122, 34 }, { 142, 112, -24 } }) do
		local tx2, tz2, try = tent[1], tent[2], tent[3]
		for _, s in ipairs({ -1, 1 }) do
			wedge(hub, "TentSide", 11, 6.5, 0.5, tx2 + s * 2.6, 3.2, tz2, rgb(196, 178, 144),
				Enum.Material.Fabric, { ry = try, rz = s * 42 })
		end
		cyl(hub, "TentPole", 12.5, 0.35, tx2, 6.6, tz2, rgb(96, 70, 46), Enum.Material.Wood, { rz = 0, ry = try + 90 })
		barrel(hub, tx2 + 7, tz2 + 3)
		crate(hub, tx2 - 7, tz2 + 2, 0, 2.4, try)
		lantern(hub, tx2 + 5.5, 3.4, tz2 - 4, false)
	end
	-- ore wagon
	local wag = Instance.new("Model"); wag.Name = "OreWagon"; wag.Parent = hub
	box(wag, "WagonBed", 7, 1.8, 12, 44, 3.6, 104, rgb(118, 86, 56), Enum.Material.WoodPlanks, { ry = 24, collide = true })
	for _, s in ipairs({ -1, 1 }) do
		box(wag, "WagonSide", 0.5, 2.6, 12, 44 + s * 3.4, 5.2, 104, rgb(104, 76, 50), Enum.Material.WoodPlanks, { ry = 24 })
	end
	rockCluster(wag, 44, 5.4, 104, 2.6, "dark", 4242, { count = 7 })
	for _, wx in ipairs({ -3.6, 3.6 }) do for _, wz in ipairs({ -4.4, 4.4 }) do
		cyl(wag, "WagonWheel", 0.5, wz > 0 and 4.6 or 3.6, 44 + wx, wz > 0 and 2.3 or 1.8, 104 + wz,
			rgb(84, 60, 40), Enum.Material.Wood, { ry = 24 })
	end end
	for i = 1, 40 do
		local gx = rng:NextNumber(-240, 240)
		local gz = rng:NextNumber(-190, 190)
		if math.abs(gz - 30) > 16 then
			wedge(hub, "GrassTuft", 1.3, rng:NextNumber(1.2, 2.2), 1.3, gx, 0.8, gz,
				rgb(104, 124, 78), Enum.Material.Grass, { ry = rng:NextNumber(0, 360), jitter = 0.14 })
		end
	end
	-- mountain ring: faceted wedge peaks with snow caps, fog-faded
	for i = 1, 38 do
		local a = i / 38 * math.pi * 2
		local dist = rng:NextNumber(330, 430)
		local mx, mz = math.cos(a) * dist, math.sin(a) * dist * 0.82
		local hgt = rng:NextNumber(55, 115)
		local wid = rng:NextNumber(70, 130)
		local pal = ({ "slate", "brown", "slate" })[rng:NextInteger(1, 3)]
		rockCluster(hub, mx, hgt * 0.32, mz, wid * 0.34, pal, 6000 + i,
			{ count = 5, tall = 2.6, spreadX = 1.25, spreadZ = 0.9 })
		local peakRy = rng:NextNumber(0, 360)
		wedge(hub, "Peak", wid * 0.62, hgt, wid * 0.55, mx, hgt / 2, mz,
			ROCK_PALETTES[pal][2], Enum.Material.Slate, { ry = peakRy, jitter = 0.08 })
		wedge(hub, "SnowCap", wid * 0.3, hgt * 0.34, wid * 0.27, mx, hgt * 0.86, mz,
			rgb(238, 242, 248), Enum.Material.Snow, { ry = peakRy })
	end
	-- hub cast
	npc(hub, 28, 17.5, 180, rgb(96, 110, 128), rgb(70, 62, 54), rgb(58, 52, 48),
		{ name = "Assayer", lampHat = false, beard = rgb(200, 196, 190) })
	npc(hub, -28, 17.5, 180, rgb(150, 84, 60), rgb(76, 64, 52), rgb(96, 64, 42), { name = "Outfitter" })
	npc(hub, 90, 19, 200, rgb(84, 78, 74), rgb(62, 56, 50), rgb(52, 48, 46), { name = "Blacksmith", beard = rgb(60, 48, 38) })
	npc(hub, -60, 31, 90, rgb(110, 96, 70), rgb(72, 62, 50), rgb(120, 88, 54),
		{ name = "MinerWalk1", walk = { x1 = -120, z1 = 31, x2 = 120, z2 = 31, speed = 0.021 }, lampHat = true })
	npc(hub, 70, 28.5, 270, rgb(92, 104, 88), rgb(68, 60, 52), rgb(88, 66, 44),
		{ name = "MinerWalk2", walk = { x1 = 130, z1 = 28.5, x2 = -130, z2 = 28.5, speed = 0.017 }, lampHat = true })
	npc(hub, 16, 49, 180, rgb(128, 92, 64), rgb(74, 64, 52), rgb(70, 54, 38), { name = "Foreman" })
	npc(hub, -144.5, 7.2, 270, rgb(104, 116, 96), rgb(70, 62, 54), rgb(88, 66, 44), { name = "BunkMiner" }) -- inside bunkhouse, by the card table

	npc(hub, 31.8, -9.4, 180, rgb(96, 110, 128), rgb(70, 62, 54), rgb(120, 96, 70),
		{ name = "AssayerClerk", beard = rgb(90, 70, 50) }) -- inside office, behind desk
	box(hub, "PorchBench", 7.5, 0.5, 2.0, 24, 1.6, 15.5, rgb(116, 86, 56),
		Enum.Material.WoodPlanks, { collide = true })
	box(hub, "PorchBenchBack", 7.5, 1.9, 0.35, 24, 2.8, 16.4, rgb(92, 66, 42),
		Enum.Material.Wood, { shadow = false, decor = true })
	for _, cx2 in ipairs({ 42.5, 45.3 }) do
		box(hub, "EntryCrate", 2.6, 2.6, 2.6, cx2, 1.3, 15.5, rgb(150, 116, 78),
			Enum.Material.WoodPlanks, { collide = true })
		box(hub, "EntryCrateBand", 2.7, 0.4, 2.7, cx2, 2.2, 15.5, rgb(92, 66, 42),
			Enum.Material.Wood, { shadow = false, decor = true })
	end
	oreChunkModel(hub, "gold", 42.5, 3.1, 15.5, 1.3, 9501)
	box(hub, "OpenSignPost", 0.45, 5.2, 0.45, 40.5, 2.6, 18.5, rgb(84, 60, 40),
		Enum.Material.Wood, { collide = true })
	sign(hub, "OPEN", 4.6, 1.9, 40.5, 5.9, 18.5, 0, rgb(52, 104, 66), rgb(250, 240, 210))
	-- Texture/models pass (procedural): liner wood grain, porch shingle
	-- rows, foundation mortar, street dirt/grass variation, crate frame
	-- edges replacing flat crate boxes. Decor only.
	for i = 0, 4 do
		box(hub, "TexWoodGrain", 27.5, 0.16, 0.1, 34, 5.6 + i * 1.35, -10.55,
			i % 2 == 0 and rgb(214, 196, 162) or rgb(226, 210, 178),
			Enum.Material.Wood, { shadow = false, decor = true })
	end
	for i = 0, 3 do -- shingle rows over assayer porch/front roof edge
		box(hub, "TexShingle", 31, 0.32, 1.0, 34, 12.6 + i * 0.55, 11.8 - i * 0.9,
			i % 2 == 0 and rgb(62, 66, 76) or rgb(80, 84, 94),
			Enum.Material.Slate, { shadow = false, decor = true })
	end
	for i = 0, 2 do -- stone foundation mortar lines
		box(hub, "TexMortar", 30.5, 0.18, 0.12, 34, 0.7 + i * 0.85, 11.15,
			rgb(196, 190, 176), Enum.Material.Concrete, { shadow = false, decor = true })
	end
	for i, gp in ipairs({ { 18, 24 }, { 52, 26 }, { 8, 36 }, { 60, 38 } }) do
		box(hub, "TexGroundPatch", 7.5, 0.1, 4.6, gp[1], 0.14, gp[2],
			i % 2 == 0 and rgb(96, 128, 66) or rgb(138, 116, 82),
			i % 2 == 0 and Enum.Material.Grass or Enum.Material.Ground,
			{ ry = i * 27, shadow = false, decor = true })
	end
	for _, cx2 in ipairs({ 42.5, 45.3 }) do -- crate frame edges (modeled, not flat box)
		for _, ex in ipairs({ -1.25, 1.25 }) do
			box(hub, "ModelCrateEdge", 0.32, 2.7, 0.32, cx2 + ex, 1.35, 16.75,
				rgb(92, 66, 42), Enum.Material.Wood, { shadow = false, decor = true })
		end
		box(hub, "ModelCrateEdge", 2.7, 0.32, 0.32, cx2, 2.55, 16.75,
			rgb(92, 66, 42), Enum.Material.Wood, { shadow = false, decor = true })
	end
	for _, hx2 in ipairs({ -22, 22 }) do
		for _, s in ipairs({ -1, 1 }) do box(hub, "HitchPost", 0.6, 3.6, 0.6, hx2 + s * 6, 1.8, 56, rgb(84, 60, 40), Enum.Material.Wood, { collide = true }) end
		cyl(hub, "HitchRail", 12.5, 0.42, hx2, 3.3, 56, rgb(110, 82, 56), Enum.Material.Wood, { rz = 0, ry = 90 })
		box(hub, "Trough", 7.5, 1.5, 2.6, hx2, 0.95, 59.5, rgb(104, 76, 50), Enum.Material.WoodPlanks, { collide = true })
		box(hub, "TroughWater", 6.9, 0.3, 2.0, hx2, 1.72, 59.5, rgb(96, 140, 160), Enum.Material.Glass, { transp = 0.25, refl = 0.4 })
	end
	-- spawn arch sign
	for _, s in ipairs({ -1, 1 }) do
		box(hub, "ArchPost", 1.0, 14.5, 1.0, s * 11, 7.25, 64, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
	end
	box(hub, "ArchBeam", 24, 1.1, 1.1, 0, 13.9, 64, rgb(96, 70, 46), Enum.Material.Wood)
	sign(hub, "COPPER CREEK MINING CO.", 16, 2.4, 0, 12.2, 64.7, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	lantern(hub, -11, 11.2, 64, true, 12)
	lantern(hub, 11, 11.2, 64, true, 12)

	-- WAVE 5 final detail (spawn eye: pale flat ground, scattered planks
	-- read as debris): ore-chunk planters + grass tuft balls flanking the
	-- spawn plank run and arch posts. Non-collidable, off the walk lane.
	for _, sx in ipairs({ -8.5, 15.5 }) do
		for _, zz in ipairs({ 50, 57, 64 }) do
			ball(hub, "SpawnTuft", 2.6, 1.5, 2.6, sx, 0.75, zz,
				rgb(84, 128, 66), Enum.Material.Grass, { shadow = false, decor = true })
			ball(hub, "SpawnTuftTop", 1.7, 1.1, 1.7, sx + 0.5, 1.5, zz + 0.4,
				rgb(104, 150, 78), Enum.Material.Grass, { shadow = false, decor = true })
		end
	end
	for i, kind in ipairs({ "copper", "gold", "gem" }) do
		oreChunkModel(hub, kind, -13.5, 1.0, 44 + i * 4.2, 1.5, 9200 + i)
		oreChunkModel(hub, kind, 20.5, 1.0, 44 + i * 4.2, 1.5, 9250 + i)
	end
	-- ROUND 6 detail wave: pennant bunting on the spawn arch, ore
	-- display carts flanking the lane, season dressing (flagged).
	for i = -5, 5 do
		local bx = i * 2.1
		local sag = 12.9 - (1 - (i / 5) ^ 2) * 1.1
		wedge(hub, "BuntingPennant", 1.15, 1.55, 0.14, bx, sag - 0.75, 64,
			({ rgb(196, 110, 58), rgb(238, 226, 198), rgb(96, 140, 110) })[1 + (i + 5) % 3],
			Enum.Material.Fabric, { rx = 180, ry = 90, rz = (i % 2 == 0) and 7 or -7, shadow = false, decor = true })
	end
	cyl(hub, "BuntingRope", 22, 0.09, 0, 12.75, 64, rgb(84, 60, 40), Enum.Material.Fabric, { rz = 90, shadow = false, decor = true })
	for _, sx in ipairs({ -4.6, 4.6 }) do
		for zz = 46, 66, 4 do
			ball(hub, "LaneGravel", 2.4, 0.5, 3.4, sx, 0.22, zz,
				rgb(122, 108, 92), Enum.Material.Ground, { shadow = false, decor = true })
		end
	end
	for _, sx in ipairs({ -30, 30 }) do
		barrel(hub, sx, 52); crate(hub, sx + 3.2, 52, 0, 2.4, 12)
		ball(hub, "DisplayOrePile", 4.6, 2.2, 4.6, sx - 3.4, 0.8, 52,
			rgb(70, 64, 60), Enum.Material.Slate, { shadow = false, decor = true })
		ball(hub, "DisplayOreGlint", 1.1, 0.9, 1.1, sx - 3.4, 2.0, 52,
			rgb(255, 196, 96), Enum.Material.Neon, { shadow = false, decor = true })
	end
	-- Round 7 detail iter1 (spawn): arch post braces + stone collars
	-- + lane edge stones so the entry reads built, not two poles.
	for _, sx in ipairs({ -11, 11 }) do
		box(hub, "ArchBrace", 0.55, 6.4, 0.55, sx * 0.86, 11.6, 64, rgb(76, 54, 36),
			Enum.Material.Wood, { rz = sx > 0 and 42 or -42, shadow = false, decor = true })
		for i = 0, 3 do
			local a = i * math.pi / 2 + 0.4
			ball(hub, "ArchCollarStone", 1.5, 1.0, 1.5,
				sx + math.cos(a) * 1.15, 0.5, 64 + math.sin(a) * 1.15,
				rgb(110, 104, 96), Enum.Material.Slate, { shadow = false, decor = true })
		end
	end
	for i = 0, 5 do
		for _, sx in ipairs({ -5.6, 5.6 }) do
			-- iter2: stones read as dark holes; lighter + raised
			ball(hub, "LaneEdgeStone", 1.0, 0.85, 1.0, sx, 0.55, 52 + i * 4.4,
				i % 2 == 0 and rgb(168, 156, 134) or rgb(148, 138, 118),
				Enum.Material.Slate, { shadow = false, decor = true })
		end
	end
	R7.seasonalParent = hub
	buildTrophyHall(hub) -- round 8 detail wave 1
	buildWorkLights(hub)
	R7.syncSeasonal() -- round 7: winter gem festival, flag OFF default
	R7.syncSeason2() -- round 8: spring thaw, flag OFF default
	print(string.format("HUBSTATS parts=%d", partCount))
end

---------------------------------------------------------------- SITES
local function hashSeed(s)
	local h = 5381
	for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
	return h
end

-- One mineable rock face: faceted cluster + embedded vein + 3 glowing
-- crack weak-points. (x,y,z) center, ry = facing (front = +z local).
local function buildNode(parent, id, zone, x, y, z, ry, oreKind, hp, palette, seed)
	local r = Random.new(seed)
	local g = Instance.new("Model"); g.Name = "Node_" .. id; g.Parent = parent
	local rad = math.rad(ry)
	local function L(lx, ly, lz)
		return x + lx * math.cos(rad) + lz * math.sin(rad), y + ly,
		       z - lx * math.sin(rad) + lz * math.cos(rad)
	end
	-- main faceted mass, flattened toward the wall (local -z)
	local faceParts = {}
	for i = 1, 10 do
		local lx = r:NextNumber(-3.6, 3.6)
		local ly = r:NextNumber(-3.4, 3.6)
		local lz = r:NextNumber(-1.8, 0.4) - math.abs(lx) * 0.22
		local s = r:NextNumber(2.2, 4.4)
		local px, py, pz = L(lx, ly, lz)
		local pal = ROCK_PALETTES[palette]
		local col = pal[r:NextInteger(1, #pal)]
		local part
		if i % 4 == 0 then
			part = ball(g, "FaceRock", s * 1.45, s * 1.15, s * 1.1, px, py, pz, col,
				Enum.Material.Slate, { ry = ry + r:NextNumber(-40, 40), jitter = 0.11, collide = true })
		else
			part = wedge(g, "FaceRock", s * r:NextNumber(1.1, 1.6), s * r:NextNumber(1.0, 1.55),
				s * 0.95, px, py, pz, col, i % 3 == 0 and Enum.Material.Rock or Enum.Material.Slate,
				{ ry = ry + r:NextNumber(-35, 35), rx = r:NextNumber(-22, 22),
				  rz = r:NextNumber(-22, 22), jitter = 0.11, collide = true })
		end
		table.insert(faceParts, part)
	end
	-- rubble skirt at base
	for i = 1, 4 do
		local px, py, pz = L(r:NextNumber(-4.4, 4.4), -4.6 + r:NextNumber(0, 0.7), r:NextNumber(0.8, 2.6))
		local s = r:NextNumber(0.8, 1.9)
		wedge(g, "Rubble", s * 1.4, s, s * 1.2, px, py, pz, ROCK_PALETTES[palette][2],
			Enum.Material.Slate, { ry = r:NextNumber(0, 360), rz = r:NextNumber(-25, 25), jitter = 0.12 })
	end
	-- embedded vein: crystal/ore cluster poking through the face,
	-- denser toward center; revealed stump glows when cleared
	local def = ORES[oreKind]
	local veinParts = {}
	for i = 1, 8 do
		local lx = r:NextNumber(-3.1, 3.1)
		local ly = r:NextNumber(-3.0, 3.2)
		local px, py, pz = L(lx, ly, 0.55 - math.abs(lx) * 0.1)
		local s = r:NextNumber(0.55, 1.25)
		local vp = wedge(g, "Vein", s * 0.7, s * r:NextNumber(1.1, 1.9), s * 0.7, px, py, pz,
			def.color, def.mat, { ry = ry + r:NextNumber(0, 360), rx = r:NextNumber(-38, 38),
			rz = r:NextNumber(-38, 38), refl = def.refl, transp = oreKind == "gem" and 0.22 or 0 })
		table.insert(veinParts, vp)
	end
	-- crack weak-points: glowing core + radiating crack segments
	local weak = {}
	local weakSpots = { { -2.0, 1.7 }, { 2.1, 0.4 }, { -0.3, -2.1 } }
	for wi, spot in ipairs(weakSpots) do
		local lx = spot[1] + r:NextNumber(-0.5, 0.5)
		local ly = spot[2] + r:NextNumber(-0.5, 0.5)
		local cx, cy, cz = L(lx, ly, 1.05)
		-- round 8: diamond core (wedge rotated 45) so the weak point
		-- reads by SHAPE + white cracks, not glow color alone.
		local core = wedge(g, string.format("Weak_%d_%d", id, wi), 0.88, 0.88, 0.5,
			cx, cy, cz, def.glow, Enum.Material.Neon,
			{ ry = ry, rz = 45, noJitter = true, transp = 0.42, shadow = false })
		core:SetAttribute("nodeId", id)
		core:SetAttribute("weakIdx", wi)
		-- generous click hitbox: 3.4x3.4 invisible query plate in front of
		-- the face (server still validates node id + reach distance)
		local hit = box(g, "WeakHitbox", 3.4, 3.4, 1.1, cx, cy, cz, def.glow,
			Enum.Material.SmoothPlastic, { ry = ry, transp = 1, shadow = false, noJitter = true })
		hit:SetAttribute("nodeId", id)
		hit:SetAttribute("weakIdx", wi)
		local cracks = {}
		local segs = r:NextInteger(3, 4)
		for sIdx = 1, segs do
			local ang = (sIdx / segs) * 360 + r:NextNumber(-38, 38)
			local len = r:NextNumber(0.7, 1.5)
			local aRad = math.rad(ang)
			local mx, my, mz = L(lx + math.cos(aRad) * (0.3 + len * 0.5),
				ly + math.sin(aRad) * (0.3 + len * 0.5), 0.98)
			local seg = box(g, "Crack", len, 0.14, 0.15, mx, my, mz, rgb(246, 240, 226),
				Enum.Material.Neon, { ry = ry, rz = ang + r:NextNumber(-16, 16),
				noJitter = true, transp = 0.45, shadow = false, query = false })
			table.insert(cracks, seg)
			-- jagged continuation: bent second segment from the tip
			local bang = ang + r:NextNumber(-58, 58)
			local blen = len * r:NextNumber(0.45, 0.8)
			local bRad = math.rad(bang)
			local tipx = lx + math.cos(aRad) * (0.3 + len)
			local tipy = ly + math.sin(aRad) * (0.3 + len)
			local bx, by, bz = L(tipx + math.cos(bRad) * blen * 0.5,
				tipy + math.sin(bRad) * blen * 0.5, 0.96)
			local bseg = box(g, "CrackBranch", blen, 0.12, 0.14, bx, by, bz, rgb(246, 240, 226),
				Enum.Material.Neon, { ry = ry, rz = bang,
				noJitter = true, transp = 0.55, shadow = false, query = false })
			table.insert(cracks, bseg)
		end
		weak[wi] = { hp = hp / 3, maxHp = hp / 3, part = core, cracks = cracks,
			pos = Vector3.new(cx + OFF.x, cy, cz + OFF.z), broken = false }
	end
	return { id = id, zone = zone, ore = oreKind, hp = hp, maxHp = hp,
		pos = Vector3.new(x + OFF.x, y, z + OFF.z), ry = ry, model = g,
		faceParts = faceParts, veinParts = veinParts, weak = weak, cleared = false }
end

local function buildCart(parent, x, z, ry)
	local g = Instance.new("Model"); g.Name = "OreCart"; g.Parent = parent
	local rad = math.rad(ry or 0)
	local function L(lx, ly, lz)
		return x + lx * math.cos(rad) + lz * math.sin(rad), ly,
		       z - lx * math.sin(rad) + lz * math.cos(rad)
	end
	local iron, wood = rgb(74, 74, 82), rgb(112, 82, 54)
	-- hopper: sloped wedge sides, plank floor, rim, corner posts, rivets
	local fx, fy, fz = L(0, 1.9, 0)
	box(g, "CartFloor", 4.6, 0.5, 6.4, fx, fy, fz, wood, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	for _, s in ipairs({ -1, 1 }) do
		local sx, sy, sz = L(s * 2.35, 3.3, 0)
		wedge(g, "CartSide", 0.55, 3.1, 6.6, sx, sy, sz, iron, Enum.Material.Metal,
			{ ry = ry, rz = s * 14, refl = 0.25, collide = true })
		local ex, ey, ez = L(0, 3.3, s * 3.25)
		wedge(g, "CartEnd", 5.2, 3.1, 0.55, ex, ey, ez, iron, Enum.Material.Metal,
			{ ry = ry, rx = -s * 14, refl = 0.25, collide = true })
		for riv = -2, 2 do
			local rx2, ry2, rz2 = L(s * 2.72, 4.35, riv * 1.35)
			ball(g, "Rivet", 0.3, 0.3, 0.3, rx2, ry2, rz2, rgb(120, 122, 130), Enum.Material.Metal, { refl = 0.4 })
		end
	end
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		local px, py, pz = L(sx * 2.45, 3.4, sz * 3.3)
		box(g, "CartPost", 0.5, 3.4, 0.5, px, py, pz, rgb(58, 58, 64), Enum.Material.Metal, { ry = ry })
	end end
	for _, sgn in ipairs({ -1, 1 }) do -- end battens so the cart face is not a plain slab
		for i = -2, 2 do
			local bx2, by2, bz2 = L(i * 1.05, 3.3, sgn * 3.62)
			box(g, "CartBatten", 0.42, 2.9, 0.22, bx2, by2, bz2, wood, Enum.Material.Wood, { ry = ry })
		end
		local hx3, hy3, hz3 = L(0, 4.55, sgn * 3.66)
		box(g, "CartEndRail", 5.3, 0.45, 0.24, hx3, hy3, hz3, wood, Enum.Material.Wood, { ry = ry })
	end
	local rimx, rimy, rimz = L(0, 4.95, 0)
	box(g, "CartRimF", 5.6, 0.4, 0.5, rimx, rimy, rimz + math.cos(rad) * 3.45, wood, Enum.Material.Wood, { ry = ry })
	box(g, "CartRimB", 5.6, 0.4, 0.5, rimx, rimy, rimz - math.cos(rad) * 3.45, wood, Enum.Material.Wood, { ry = ry })
	-- chassis, axles, flanged wheels, brake lever, coupling, lantern
	local cx2, cy2, cz2 = L(0, 1.35, 0)
	box(g, "CartChassis", 3.4, 0.6, 5.6, cx2, cy2, cz2, rgb(58, 58, 64), Enum.Material.Metal, { ry = ry })
	local wheels = {}
	for _, sz in ipairs({ -1, 1 }) do
		local ax, ay, az = L(0, 0.95, sz * 2.1)
		cyl(g, "Axle", 3.4, 0.42, ax, ay, az, rgb(90, 90, 98), Enum.Material.Metal, { ry = ry })
		for _, sx in ipairs({ -1, 1 }) do
			local wx, wy, wz = L(sx * 1.15, 0.95, sz * 2.1)
			local wheel = cyl(g, "CartWheel", 0.42, 1.9, wx, wy, wz, rgb(66, 66, 74),
				Enum.Material.Metal, { ry = ry, refl = 0.3 })
			table.insert(wheels, wheel)
			local hx2, hy2, hz2 = L(sx * 1.42, 0.95, sz * 2.1)
			ball(g, "Hub", 0.55, 0.55, 0.55, hx2, hy2, hz2, rgb(120, 122, 130), Enum.Material.Metal)
			for _, a in ipairs({ 0, 60, 120 }) do -- spokes so wheel spin reads
				box(g, "WheelSpoke", 0.18, 1.7, 0.3, wx, wy, wz, rgb(96, 98, 106),
					Enum.Material.Metal, { ry = ry, rx = a })
			end
		end
	end
	-- round 7 verb detail: coupling chain links + ore stencil discs
	for i = 0, 4 do
		local chx, chy, chz = L(0, 1.7 - math.sin(i / 4 * math.pi) * 0.35, 4.15 + i * 0.42)
		ball(g, "CouplingLink", 0.42, 0.42, 0.3, chx, chy, chz, rgb(70, 70, 78),
			Enum.Material.Metal, { refl = 0.3, shadow = false, decor = true })
	end
	for _, sgn in ipairs({ -1, 1 }) do
		local stx2, sty2, stz2 = L(sgn * 2.78, 3.5, 0)
		cyl(g, "CartStencil", 0.22, 1.7, stx2, sty2, stz2, rgb(245, 196, 84),
			Enum.Material.Metal, { ry = ry, rz = 0, shadow = false, decor = true })
	end
	local bx, by, bz = L(2.9, 3.6, 3.2)
	cyl(g, "BrakeLever", 3.4, 0.28, bx, by, bz, iron, Enum.Material.Metal, { rz = 32 })
	ball(g, "BrakeKnob", 0.55, 0.55, 0.55, bx + 0.9, by + 1.5, bz, rgb(150, 60, 50), Enum.Material.Wood)
	local lx2, ly2, lz2 = L(0, 5.9, 3.6)
	lantern(g, lx2, ly2, lz2, true)
	-- round 5 rider perch (rear/deep end): footboard slats, guard
	-- rails, brake wheel, side ladder, number plate, lamp guard.
	-- The rider stands here; ore stays in the hopper ahead of them.
	for i = -2, 2 do
		local px3, py3, pz3 = L(i * 1.05, 2.25, -4.45)
		box(g, "PerchSlat", 0.92, 0.32, 1.9, px3, py3, pz3, wood, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	end
	for _, sx in ipairs({ -1, 1 }) do
		local bx3, by3, bz3 = L(sx * 2.2, 1.55, -4.1)
		box(g, "PerchBracket", 0.4, 1.9, 0.4, bx3, by3, bz3, iron, Enum.Material.Metal, { ry = ry, rx = 24 })
		for _, pz4 in ipairs({ -5.25, -3.75 }) do
			local gx, gy, gz = L(sx * 2.55, 4.1, pz4)
			cyl(g, "GuardPost", 3.6, 0.24, gx, gy, gz, iron, Enum.Material.Metal, { ry = ry })
		end
		local gx2, gy2, gz2 = L(sx * 2.55, 5.85, -4.5)
		cyl(g, "GuardRail", 1.7, 0.22, gx2, gy2, gz2, iron, Enum.Material.Metal, { rx = 90 })
		local gx3, gy3, gz3 = L(sx * 2.55, 4.7, -4.5)
		cyl(g, "GuardRailMid", 1.7, 0.18, gx3, gy3, gz3, iron, Enum.Material.Metal, { rx = 90 })
	end
	do -- rear guard rail across the back (gate gap in the middle)
		for _, sx in ipairs({ -1, 1 }) do
			local gx, gy, gz = L(sx * 1.7, 5.85, -5.25)
			cyl(g, "GuardRailBack", 1.8, 0.22, gx, gy, gz, iron, Enum.Material.Metal, { rz = 90 })
		end
		-- brake wheel on a stand, spins with cart speed (movers flag)
		local stx, sty, stz = L(1.85, 3.6, -3.95)
		box(g, "BrakeStand", 0.42, 2.6, 0.42, stx, sty, stz, iron, Enum.Material.Metal, { ry = ry })
		local wx2, wy2, wz2 = L(1.85, 5.15, -3.95)
		cyl(g, "BrakeWheel", 0.22, 1.7, wx2, wy2, wz2, rgb(150, 60, 50), Enum.Material.Metal, { rx = 90 })
		for _, a in ipairs({ 0, 60, 120 }) do
			box(g, "BrakeSpoke", 0.16, 1.55, 0.16, wx2, wy2, wz2, rgb(120, 48, 40), Enum.Material.Metal, { rz = a })
		end
		-- side ladder up to the perch (east side)
		for i = 0, 3 do
			local lx3, ly3, lz3 = L(2.95, 0.8 + i * 0.85, -4.45)
			cyl(g, "LadderRung", 0.95, 0.16, lx3, ly3, lz3, iron, Enum.Material.Metal, { rx = 90 })
		end
		for _, dz2 in ipairs({ -0.5, 0.5 }) do
			local lx4, ly4, lz4 = L(2.95, 2.1, -4.45 + dz2)
			cyl(g, "LadderRail", 3.4, 0.18, lx4, ly4, lz4, iron, Enum.Material.Metal, { ry = ry })
		end
		-- number plate + coupling hook + headlamp guard bars
		local npx, npy, npz = L(2.78, 3.9, 0)
		box(g, "CartPlate", 0.14, 1.15, 2.3, npx, npy, npz, rgb(46, 44, 50), Enum.Material.Metal, { ry = ry })
		local cpx, cpy, cpz = L(0, 1.5, -5.7)
		wedge(g, "Coupling", 0.5, 0.9, 1.1, cpx, cpy, cpz, iron, Enum.Material.Metal, { ry = ry, rx = -30 })
		for i = -1, 1 do
			local hgx, hgy, hgz = L(i * 0.55, 5.9, 4.25)
			cyl(g, "LampGuard", 1.5, 0.13, hgx, hgy, hgz, iron, Enum.Material.Metal, { ry = ry })
		end
		local ogx, ogy, ogz = L(0, 0.32, 0)
		ball(g, "OilStain", 4.6, 0.22, 6.2, ogx, ogy, ogz, rgb(38, 36, 40), Enum.Material.Slate, { shadow = false, decor = true })
	end
	-- round 6: front passenger perch + livery stripes/decals/lights
	for i = -2, 2 do
		local px3, py3, pz3 = L(i * 1.05, 2.25, 4.45)
		box(g, "PassPerchSlat", 0.92, 0.32, 1.9, px3, py3, pz3, wood, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	end
	for _, sx in ipairs({ -1, 1 }) do
		local bx3, by3, bz3 = L(sx * 2.2, 1.55, 4.1)
		box(g, "PassBracket", 0.4, 1.9, 0.4, bx3, by3, bz3, iron, Enum.Material.Metal, { ry = ry, rx = -24 })
		for _, pz4 in ipairs({ 3.75, 5.25 }) do
			local gx, gy, gz = L(sx * 2.55, 4.1, pz4)
			cyl(g, "PassGuardPost", 3.6, 0.24, gx, gy, gz, iron, Enum.Material.Metal, { ry = ry })
		end
		local gx2, gy2, gz2 = L(sx * 2.55, 5.85, 4.5)
		cyl(g, "PassGuardRail", 1.7, 0.22, gx2, gy2, gz2, iron, Enum.Material.Metal, { rx = 90 })
		-- livery: cream stripe + copper chevrons + side plate (procedural)
		local lx5, ly5, lz5 = L(sx * 2.78, 4.62, 0)
		box(g, "LiveryStripe", 0.12, 0.42, 6.4, lx5, ly5, lz5, rgb(238, 226, 198), Enum.Material.Metal, { ry = ry, shadow = false })
		for ci = -1, 1 do
			local cx5, cy5, cz5 = L(sx * 2.8, 2.55, ci * 1.9)
			box(g, "LiveryChevron", 0.12, 0.5, 1.15, cx5, cy5, cz5, rgb(196, 110, 58), Enum.Material.Metal, { ry = ry, rx = 32, shadow = false })
		end
		local px6, py6, pz6 = L(sx * 2.8, 3.55, 0)
		box(g, "LiveryPlate", 0.12, 0.95, 2.1, px6, py6, pz6, rgb(46, 44, 50), Enum.Material.Metal, { ry = ry, shadow = false })
	end
	for _, sx in ipairs({ -1, 1 }) do -- front marker lamps (emissive, no PointLight cost)
		local mx, my, mz = L(sx * 2.3, 4.9, 3.85)
		ball(g, "MarkerLamp", 0.5, 0.5, 0.5, mx, my, mz, rgb(255, 196, 96), Enum.Material.Neon, { shadow = false })
		local tx2, ty2, tz2 = L(sx * 2.3, 4.9, -3.85)
		ball(g, "TailLamp", 0.45, 0.45, 0.45, tx2, ty2, tz2, rgb(220, 70, 54), Enum.Material.Neon, { shadow = false })
	end
	-- ore load visuals (toggled by load fraction)
	local loadChunks = {}
	for i = 1, 8 do
		local ox, oy, oz = L(((i - 1) % 3 - 1) * 1.35, 4.35 + math.floor((i - 1) / 3) * 0.75,
			((i * 7) % 5 - 2) * 1.15)
		local chunk = oreChunkModel(g, "coal", ox, oy, oz, 1.9, 3100 + i)
		chunk.Name = "CartLoad" .. i
		for _, d in ipairs(chunk:GetDescendants()) do
			if d:IsA("BasePart") then d.Transparency = 1 end
		end
		table.insert(loadChunks, chunk)
	end
	-- snapshot base CFrames for rail movement (world coords incl OFF)
	local movers = {}
	for _, d in ipairs(g:GetDescendants()) do
		if d:IsA("BasePart") then
			table.insert(movers, { part = d, base = d.CFrame,
				wheel = d.Name == "CartWheel" or d.Name == "WheelSpoke"
					or d.Name == "BrakeWheel" or d.Name == "BrakeSpoke" })
		end
	end
	return { model = g, movers = movers, loadChunks = loadChunks, wheels = wheels,
		homeX = x + OFF.x, homeZ = z + OFF.z, x = x + OFF.x, z = z + OFF.z,
		load = 0, state = "idle", stopIdx = 1 }
end

local function moveCart(cart, nx, nz)
	local dx, dz = nx - cart.homeX, nz - cart.homeZ
	cart.spin = (cart.spin or 0) + (nz - cart.z) / 0.95 -- wheel radius
	for _, m in ipairs(cart.movers) do
		if m.wheel and cart.spin ~= 0 then
			local c = m.base.Position
			m.part.CFrame = CFrame.new(dx, 0, dz) * CFrame.new(c)
				* CFrame.Angles(cart.spin, 0, 0) * CFrame.new(-c) * m.base
		else
			m.part.CFrame = m.base + Vector3.new(dx, 0, dz)
		end
	end
	cart.x, cart.z = nx, nz
end

local function setCartLoadVisual(cart, oreKind, load, cap)
	local shown = math.ceil((load / math.max(1, cap)) * #cart.loadChunks)
	if load > 0 and shown < 1 then shown = 1 end
	for i, chunk in ipairs(cart.loadChunks) do
		for _, d in ipairs(chunk:GetDescendants()) do
			if d:IsA("BasePart") then
				d.Transparency = (i <= shown) and 0 or 1
				if d.Name == "OreCrystal" then
					d.Color = ORES[oreKind].color
					d.Material = ORES[oreKind].mat
				end
			end
		end
	end
end

local function tipple(parent, x, z, ry)
	local g = Instance.new("Model"); g.Name = "Tipple"; g.Parent = parent
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		box(g, "TippleLeg", 1.1, 15, 1.1, x + sx * 5.5, 7.5, z + sz * 5.5, rgb(96, 70, 46),
			Enum.Material.Wood, { rz = sx * 6, rx = -sz * 6, collide = true })
	end end
	box(g, "TippleDeck", 14, 0.8, 14, x, 15.2, z, rgb(128, 94, 62), Enum.Material.WoodPlanks, { ry = ry, collide = true })
	-- hopper bin: sloped wedge walls + chute down to cart height
	for _, s in ipairs({ -1, 1 }) do
		wedge(g, "HopperWall", 0.7, 6, 11, x + s * 4.6, 18.8, z, rgb(110, 80, 54),
			Enum.Material.WoodPlanks, { rz = s * 18 })
		wedge(g, "HopperWall", 11, 6, 0.7, x, 18.8, z + s * 4.6, rgb(110, 80, 54),
			Enum.Material.WoodPlanks, { rx = -s * 18 })
	end
	wedge(g, "Chute", 4.4, 9, 3.2, x, 10.5, z, rgb(84, 84, 92), Enum.Material.Metal, { rx = 16, refl = 0.2 })
	sign(g, "TIPPLE - SEND CART HERE", 15, 2.7, x, 13.2, z + 7.4, ry or 0, rgb(64, 44, 28), rgb(250, 232, 190))
	lantern(g, x - 6.4, 13.4, z + 6.4, true, 15)
	lantern(g, x + 6.4, 13.4, z + 6.4, true, 15)
	barrel(g, x - 8.5, z + 4)
	crate(g, x + 8.5, z + 3, 0, 2.8, 18)
	return g
end

local function scaffold(parent, x, z, ry, h)
	local g = Instance.new("Model"); g.Name = "Scaffold"; g.Parent = parent
	local rad = math.rad(ry or 0)
	local function L(lx, lz)
		return x + lx * math.cos(rad) + lz * math.sin(rad),
		       z - lx * math.sin(rad) + lz * math.cos(rad)
	end
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		local px, pz = L(sx * 4.4, sz * 2.6)
		box(g, "ScafPost", 0.65, h, 0.65, px, h / 2, pz, rgb(110, 82, 56), Enum.Material.Wood, { collide = true })
	end end
	for i = -3, 3 do
		local px, pz = L(i * 1.35, 0)
		box(g, "ScafPlank", 1.22, 0.42, 6.2, px, h, pz, rgb(134, 100, 66),
			Enum.Material.WoodPlanks, { ry = ry, collide = true })
	end
	for _, s in ipairs({ -1, 1 }) do
		local px, pz = L(s * 4.4, 2.6)
		box(g, "ScafRail", 0.4, 0.4, 0.4, px, h + 2.2, pz, rgb(110, 82, 56), Enum.Material.Wood)
	end
	local rx2, rz2 = L(0, 2.6)
	box(g, "ScafRailTop", 9.4, 0.42, 0.42, rx2, h + 2.4, rz2, rgb(110, 82, 56), Enum.Material.Wood, { ry = ry })
	-- ladder
	local lx2, lz2 = L(5.4, 0)
	for _, s in ipairs({ -1, 1 }) do
		box(g, "LadderRail", 0.4, h + 1.6, 0.4, lx2, (h + 1.6) / 2, lz2 + s * 1.1,
			rgb(110, 82, 56), Enum.Material.Wood, { rz = -9 })
	end
	for i = 1, math.floor(h / 1.5) do
		cyl(g, "LadderRung", 2.2, 0.3, lx2 + (h - i * 1.5) * 0.16, i * 1.5, lz2,
			rgb(128, 94, 62), Enum.Material.Wood, { rz = 0, rx = 90 })
	end
	return g
end

local PALETTE_BY_ORE = { coal = "dark", copper = "brown", gold = "sand", gem = "slate" }

local function buildQuarry(parent, def, inst)
	local r = Random.new(hashSeed(def.id))
	local palette = PALETTE_BY_ORE[def.ore]
	-- pit floor + patch discs
	box(parent, "SiteGround", 240, 2, 220, 0, -1.05, 0, rgb(128, 108, 80), Enum.Material.Ground, { collide = true })
	for i = 1, 90 do
		ball(parent, "PitPatch", r:NextNumber(7, 16), 0.34, r:NextNumber(6, 13),
			r:NextNumber(-105, 105), 0.02, r:NextNumber(-95, 95),
			({ rgb(136, 116, 86), rgb(124, 106, 78), rgb(144, 124, 94), rgb(120, 118, 84) })[r:NextInteger(1, 4)],
			r:NextNumber() < 0.4 and Enum.Material.Grass or Enum.Material.Ground,
			{ ry = r:NextNumber(0, 360), jitter = 0.12, shadow = false, decor = true })
	end
	-- terraced benches: stepped rock walls both sides + back wall arc
	for _, side in ipairs({ -1, 1 }) do
		for bench = 0, 2 do
			local bx = side * (44 + bench * 17)
			local bh = 7 + bench * 7
			for z = -84, 84, 14 do
				rockCluster(parent, bx + r:NextNumber(-2, 2), bh * 0.42, z + r:NextNumber(-2.5, 2.5),
					5.4 - bench * 0.5, palette, r:NextInteger(1, 99999),
					{ count = 6, tall = 1.5, spreadZ = 1.15, collide = bench == 0 })
				ball(parent, "BenchTop", 13, 1.0, 11.5, bx, bh - 0.3, z,
					ROCK_PALETTES[palette][3], Enum.Material.Ground, { ry = r:NextNumber(-6, 6), shadow = false, decor = true })
			end
		end
	end
	for x = -88, 88, 12 do
		rockCluster(parent, x + r:NextNumber(-2, 2), 6.5, -96 + r:NextNumber(-2, 2), 6.2,
			palette, r:NextInteger(1, 99999), { count = 9, tall = 1.7, spreadX = 1.2, collide = true })
		rockCluster(parent, x, 15, -104, 5.4, palette, r:NextInteger(1, 99999), { count = 7, tall = 1.5 })
	end
	-- entrance gap south: timber portal + sign
	timberFrame(parent, 0, 88, 0, 15, 13)
	sign(parent, def.name:upper(), 19, 3.2, 0, 15.6, 89.2, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	lantern(parent, -6.4, 10.6, 88, true, 13)
	lantern(parent, 6.4, 10.6, 88, true, 13)
	-- rails + tipple + stops
	rails(parent, 0, 96, 0, -78)
	tipple(parent, 13, 82, 0)
	inst.stops = { { x = 0, z = 52 }, { x = 0, z = 4 }, { x = 0, z = -44 } }
	inst.tipplePos = { x = 0, z = 84 }
	inst.spawnLocal = Vector3.new(0, 3.2, 78)
	-- creek pond + reeds at pit corner
	for i = 1, 9 do
		ball(parent, "Pond", r:NextNumber(9, 16), 0.5, r:NextNumber(7, 12),
			-66 + r:NextNumber(-9, 9), 0.22, 62 + r:NextNumber(-8, 8),
			rgb(72, 128, 150), Enum.Material.Glass, { transp = 0.32, refl = 0.55 })
	end
	for i = 1, 22 do
		local rx2 = -66 + r:NextNumber(-15, 15)
		local rz2 = 62 + r:NextNumber(-13, 13)
		cyl(parent, "Reed", r:NextNumber(2.6, 4.2), 0.22, rx2, 1.8, rz2, rgb(84, 128, 72), Enum.Material.Grass,
			{ rz = r:NextNumber(-9, 9) })
		ball(parent, "ReedHead", 0.5, 1.1, 0.5, rx2, 3.9, rz2, rgb(110, 82, 52), Enum.Material.Wood)
	end
	-- rim pines + boulders
	for i = 1, 22 do
		local side = r:NextNumber() < 0.5 and -1 or 1
		pine(parent, side * r:NextNumber(82, 112), r:NextNumber(-100, 100), r:NextNumber(0.9, 1.5), 7000 + i)
	end
	for i = 1, 16 do
		rockCluster(parent, r:NextNumber(-38, 38), r:NextNumber(0.5, 1.4), r:NextNumber(-80, 76),
			r:NextNumber(1.6, 3.4), palette, r:NextInteger(1, 99999), { count = 7, collide = true })
	end
	-- nodes: two zones (south bench / north bench), faces toward rails.
	-- Some high faces get scaffolds.
	local nodes = {}
	local perZone = math.ceil(def.nodes / def.zones)
	for i = 1, def.nodes do
		local zone = math.min(def.zones, math.floor((i - 1) / perZone) + 1)
		local idxInZone = (i - 1) % perZone
		local side = (i % 2 == 0) and 1 or -1
		local row = math.floor(idxInZone / 2)
		local zoneZ = zone == 1 and 44 or -34
		local z = zoneZ - row * 15 + r:NextNumber(-2.5, 2.5)
		local high = (i % 4 == 0)
		local x = side * (high and 40 or 31)
		local y = high and 10.5 or 4.6
		local ry = side > 0 and -90 or 90
		if high then scaffold(parent, side * 33.5, z, side > 0 and -90 or 90, 6.2) end
		local node = buildNode(parent, i, zone, x, y, z, ry, def.ore, def.hp, palette,
			hashSeed(def.id) + i * 7919)
		table.insert(nodes, node)
	end
	inst.nodes = nodes
	inst.zoneCenters = { { x = 0, z = 30 }, { x = 0, z = -42 } }
	-- props: barrels, crates, spare timbers, wheelbarrow, tool rack
	for i = 1, 12 do
		local px = (r:NextNumber() < 0.5 and -1 or 1) * r:NextNumber(12, 24)
		local pz = r:NextNumber(-70, 70)
		if r:NextNumber() < 0.5 then barrel(parent, px, pz) else crate(parent, px, pz, 0, r:NextNumber(2, 3), r:NextNumber(0, 40)) end
	end
	for i = 1, 5 do
		box(parent, "SpareTimber", 1.0, 1.0, 13, 17 + (i % 3) * 1.2, 0.6 + math.floor(i / 3) * 1.1, 60,
			rgb(122, 88, 56), Enum.Material.Wood, { collide = true })
	end
	-- foreman by the portal
	npc(parent, 7, 76, 180, rgb(128, 92, 64), rgb(74, 64, 52), rgb(70, 54, 38),
		{ name = "SiteForeman", owner = inst, lampHat = true })
	inst.foremanPos = Vector3.new(7 + OFF.x, 3, 76 + OFF.z)
end

local function buildCave(parent, def, inst)
	local r = Random.new(hashSeed(def.id))
	local palette = PALETTE_BY_ORE[def.ore]
	-- floor slab (full bounds collide) + gravel/puddle patches
	box(parent, "SiteGround", 120, 2, 380, 0, -1.05, -40, rgb(92, 84, 76), Enum.Material.Ground, { collide = true })
	for i = 1, 38 do
		ball(parent, "CaveFloorPatch", r:NextNumber(7, 18), 0.34, r:NextNumber(6, 15),
			r:NextNumber(-34, 34), 0.02, r:NextNumber(-215, 105),
			({ rgb(84, 78, 72), rgb(78, 74, 70), rgb(90, 82, 74), rgb(72, 70, 76) })[r:NextInteger(1, 4)],
			Enum.Material.Ground, { ry = r:NextNumber(0, 360), jitter = 0.12, shadow = false, decor = true })
	end
	for i = 1, 10 do -- puddles catching lantern light
		ball(parent, "Puddle", r:NextNumber(4, 10), 0.34, r:NextNumber(3, 7),
			r:NextNumber(-20, 20), 0.16, r:NextNumber(-205, 90),
			rgb(58, 84, 104), Enum.Material.Glass, { transp = 0.3, refl = 0.65, shadow = false, decor = true })
	end
	-- tunnel walls: clustered faceted rock both sides, chamber widening
	local zoneZ = { 62, 12, -38, -88, -138 }
	local function halfWidth(z)
		for _, cz in ipairs(zoneZ) do
			if math.abs(z - cz) < 24 then return 27 end
		end
		return 16
	end
	for z = 108, -196, -12.5 do
		local hw = halfWidth(z)
		for _, side in ipairs({ -1, 1 }) do
			rockCluster(parent, side * (hw + 4.5) + r:NextNumber(-1.5, 1.5),
				r:NextNumber(3.5, 6.5), z + r:NextNumber(-2, 2), r:NextNumber(4.6, 6.4),
				palette, r:NextInteger(1, 99999),
				{ count = 7, tall = 1.65, spreadZ = 1.1, collide = true })
			rockCluster(parent, side * (hw + 7), r:NextNumber(11, 14.5), z + r:NextNumber(-3, 3),
				r:NextNumber(4.2, 5.8), palette, r:NextInteger(1, 99999),
				{ count = 3, tall = 1.3, spreadZ = 1.1 })
		end
		-- ceiling: angled rock slabs + clusters closing the arch
		for _, side in ipairs({ -1, 1 }) do
			wedge(parent, "CeilingSlab", hw * 0.82 + 6, 4.0, 13, side * (hw * 0.52), 21.6, z,
				ROCK_PALETTES[palette][1], Enum.Material.Slate,
				{ rz = side * 21, ry = r:NextNumber(-4, 4), jitter = 0.1, shadow = false })
		end
		rockCluster(parent, r:NextNumber(-4, 4), 23.2, z, 5.2, palette,
			r:NextInteger(1, 99999), { count = 3, tall = 0.8, spreadX = 1.6 })
		-- stalactites + occasional drip
		for sIdx = 1, 2 do
			local sx = r:NextNumber(-hw, hw)
			local slen = r:NextNumber(3, 7.5)
			wedge(parent, "Stalactite", r:NextNumber(1.2, 2.4), slen, r:NextNumber(1.2, 2.4),
				sx, 19 - slen / 2, z + r:NextNumber(-4, 4), ROCK_PALETTES[palette][3],
				Enum.Material.Slate, { ry = r:NextNumber(0, 360), rx = 180, jitter = 0.1, shadow = false })
			if sIdx == 1 and r:NextNumber() < 0.55 then
				local drop = ball(parent, "Drip", 0.34, 0.55, 0.34, sx, 18 - slen, z,
					rgb(150, 200, 230), Enum.Material.Glass, { transp = 0.35, refl = 0.6, shadow = false })
				table.insert(drips, { part = drop, top = 18 - slen, y = 18 - slen,
					speed = r:NextNumber(6, 11), owner = inst })
			end
		end
		-- stalagmites near walls
		if r:NextNumber() < 0.75 then
			local side = r:NextNumber() < 0.5 and -1 or 1
			local sh = r:NextNumber(2.5, 6)
			wedge(parent, "Stalagmite", r:NextNumber(1.6, 3), sh, r:NextNumber(1.6, 3),
				side * (hw - r:NextNumber(1, 4)), sh / 2, z + r:NextNumber(-4, 4),
				ROCK_PALETTES[palette][1], Enum.Material.Slate,
				{ ry = r:NextNumber(0, 360), jitter = 0.1, collide = true })
		end
	end
	-- end wall
	for x = -26, 26, 9 do
		rockCluster(parent, x, 6, -198, 6, palette, r:NextInteger(1, 99999),
			{ count = 7, tall = 1.8, spreadX = 1.15, collide = true })
		rockCluster(parent, x, 15, -202, 5, palette, r:NextInteger(1, 99999), { count = 5, tall = 1.4 })
	end
	-- entrance portal: timber frame, sign, daylight spill rocks outside
	timberFrame(parent, 0, 104, 0, 17, 14)
	timberFrame(parent, 0, 96, 0, 16, 13)
	sign(parent, def.name:upper(), 21, 3.4, 0, 16.8, 105.4, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	lantern(parent, -7.4, 11.4, 104, true, 14)
	lantern(parent, 7.4, 11.4, 104, true, 14)
	for i = 1, 10 do
		local side = r:NextNumber() < 0.5 and -1 or 1
		pine(parent, side * r:NextNumber(18, 42), r:NextNumber(112, 140), r:NextNumber(0.9, 1.4), 8000 + i)
		rockCluster(parent, side * r:NextNumber(14, 30), 1.6, r:NextNumber(108, 128),
			r:NextNumber(2.4, 4.4), palette, r:NextInteger(1, 99999), { count = 6, collide = true })
	end
	-- support frames down the tunnel + hanging lanterns
	local lampFlip = false
	for z = 88, -188, -18 do
		local hw = halfWidth(z)
		timberFrame(parent, 0, z, 0, hw * 2 - 4, 13.5)
		lampFlip = not lampFlip
		local lx = lampFlip and -6 or 6
		lantern(parent, lx, 10.8, z - 6, (z % 36 == 16), 14.6, 23) -- tunnel: spacing ~36, range 23 covers overlap
	end
	-- rails, tipple, stops per zone
	rails(parent, 0, 112, 0, -182)
	tipple(parent, 13, 94, 0)
	inst.stops = {}
	for i, cz in ipairs(zoneZ) do inst.stops[i] = { x = 0, z = cz } end
	inst.tipplePos = { x = 0, z = 96 }
	inst.spawnLocal = Vector3.new(0, 3.2, 100)
	inst.zoneCenters = {}
	for i, cz in ipairs(zoneZ) do inst.zoneCenters[i] = { x = 0, z = cz } end
	-- chamber dressing: crates, barrels, spare timbers, ore piles
	for zi, cz in ipairs(zoneZ) do
		for i = 1, 4 do
			local px = (r:NextNumber() < 0.5 and -1 or 1) * r:NextNumber(13, 21)
			local pz = cz + r:NextNumber(-17, 17)
			if r:NextNumber() < 0.45 then barrel(parent, px, pz)
			elseif r:NextNumber() < 0.7 then crate(parent, px, pz, 0, r:NextNumber(2, 3.1), r:NextNumber(0, 40))
			else
				rockCluster(parent, px, 1.0, pz, 2.4, "dark", r:NextInteger(1, 99999), { count = 7 })
				oreChunkModel(parent, def.ore, px, 1.9, pz, 1.7, r:NextInteger(1, 99999))
			end
		end
		-- round 3 cave dressing: tool cache, lunch pail + bench,
		-- readable ore-vein glints on the walls, wedged support feet
		local cacheX = (zi % 2 == 0) and 19 or -19
		box(parent, "ToolCache", 5.2, 0.5, 2.2, cacheX, 2.6, cz - 12, rgb(110, 80, 54), Enum.Material.WoodPlanks, { collide = true })
		for i = 0, 2 do
			box(parent, "CachePickHandle", 0.28, 4.6, 0.28, cacheX - 1.6 + i * 1.6, 4.6, cz - 12.4, rgb(122, 88, 56), Enum.Material.Wood, { rx = -14 })
			box(parent, "CachePickHead", 2.2, 0.36, 0.36, cacheX - 1.6 + i * 1.6, 6.8, cz - 12.9, rgb(110, 112, 120), Enum.Material.Metal)
		end
		cyl(parent, "LunchPail", 1.5, 1.7, -cacheX, 1.15, cz + 9, rgb(150, 152, 158), Enum.Material.Metal, { refl = 0.35 })
		box(parent, "LunchBench", 6.4, 0.5, 2.0, -cacheX, 1.9, cz + 11.5, rgb(116, 86, 56), Enum.Material.WoodPlanks, { collide = true })
		for _, sx in ipairs({ -2.6, 2.6 }) do
			box(parent, "BenchLeg", 0.6, 1.8, 1.7, -cacheX + sx, 0.9, cz + 11.5, rgb(96, 70, 46), Enum.Material.Wood, { collide = true })
		end
		for vi = 1, 4 do -- vein glints: small glowing ore flecks, readable in the dark
			local vside = vi % 2 == 0 and -1 or 1
			ball(parent, "VeinGlint", 0.9, 0.9, 0.55, vside * 25.5, 3 + (vi * 1.7) % 8,
				cz - 16 + vi * 8.5, ORES[def.ore].glow, Enum.Material.Neon,
				{ noJitter = true, transp = 0.12, shadow = false })
		end
		-- wave 2 dressing layer 2: refuge niche opposite the tool cache,
		-- chain hoist from the roof, chalk tally of cleared faces
		local nicheX = -cacheX
		box(parent, "RefugeBench", 6.8, 0.5, 2.2, nicheX, 2.0, cz - 14, rgb(116, 86, 56), Enum.Material.WoodPlanks, { collide = true, name = "RefugeBench" })
		for _, sx in ipairs({ -2.8, 2.8 }) do
			box(parent, "RefugeLeg", 0.6, 1.9, 1.9, nicheX + sx, 0.95, cz - 14, rgb(96, 70, 46), Enum.Material.Wood, { collide = true })
		end
		barrel(parent, nicheX + 5.2, cz - 14)
		box(parent, "FirstAidBox", 2.2, 1.7, 0.7, nicheX, 5.6, cz - 16.8, rgb(238, 236, 230), Enum.Material.Metal, { name = "FirstAidBox" })
		box(parent, "FirstAidCrossV", 0.55, 1.3, 0.2, nicheX, 5.6, cz - 16.35, rgb(196, 60, 52), Enum.Material.SmoothPlastic, { shadow = false })
		box(parent, "FirstAidCrossH", 1.3, 0.55, 0.2, nicheX, 5.6, cz - 16.35, rgb(196, 60, 52), Enum.Material.SmoothPlastic, { shadow = false })
		local chainX = (zi % 2 == 0) and -8 or 8
		for ci = 0, 5 do
			ball(parent, "HoistChain", 0.42, 0.62, 0.42, chainX, 15.5 - ci * 1.05, cz + 4, rgb(90, 92, 98), Enum.Material.Metal, { shadow = false })
		end
		wedge(parent, "HoistHook", 0.5, 1.6, 0.5, chainX, 8.6, cz + 4, rgb(110, 112, 120), Enum.Material.Metal, { rz = 180 })
		for ti = 0, 4 do -- chalk tally marks by the chamber sign
			box(parent, "ChalkTally", 0.28, 2.0, 0.18, -16.5 + ti * 0.85, 4.6, cz + 19.2, rgb(240, 238, 230),
				Enum.Material.SmoothPlastic, { ry = 90, rz = ti == 4 and 55 or 0, shadow = false })
		end
		sign(parent, "CHAMBER " .. zi, 10.5, 2.4, -13.5, 8.6, cz + 20, 90,
			rgb(64, 44, 28), rgb(250, 232, 190))
		lantern(parent, 12, 7.6, cz - 16, true, 12)
		box(parent, "LampPost", 0.55, 9.6, 0.55, 12, 4.8, cz - 16, rgb(70, 52, 36), Enum.Material.Wood, { collide = true })
		-- round 8 cave lighting variation: tripod work light per
		-- chamber (emissive head, no extra PointLight), head tint
		-- cools with depth so chambers read differently in the dark.
		do
			local tx, tz = -12, cz + 14
			for leg = 0, 2 do
				local a = leg / 3 * math.pi * 2
				box(parent, "CaveWorkLeg", 0.35, 6.4, 0.35,
					tx + math.cos(a) * 1.5, 3.1, tz + math.sin(a) * 1.5,
					rgb(74, 74, 82), Enum.Material.Metal,
					{ rz = math.cos(a) * 16, rx = math.sin(a) * 16 })
			end
			local tints = { rgb(255, 226, 170), rgb(255, 214, 150),
				rgb(240, 220, 180), rgb(210, 228, 240), rgb(190, 224, 248) }
			box(parent, "CaveWorkHead", 2.2, 1.3, 1.1, tx, 6.9, tz,
				tints[math.min(zi, #tints)], Enum.Material.Neon,
				{ noJitter = true, shadow = false })
			box(parent, "CaveWorkHousing", 2.5, 0.4, 1.4, tx, 7.75, tz,
				rgb(52, 52, 58), Enum.Material.Metal)
			-- cable snaking to the wall + junction box
			box(parent, "CaveWorkCable", 9, 0.22, 0.35, tx - 5.5, 0.35, tz + 1.5,
				rgb(40, 40, 44), Enum.Material.Rubber, { ry = 14, shadow = false })
			box(parent, "CaveJunction", 1.4, 1.9, 0.7, tx - 10, 1.4, tz + 3,
				rgb(150, 110, 54), Enum.Material.Metal)
		end
	end
	-- nodes: per chamber, on side walls facing rails; some high+scaffold
	local nodes = {}
	local perZone = math.ceil(def.nodes / def.zones)
	for i = 1, def.nodes do
		local zone = math.min(def.zones, math.floor((i - 1) / perZone) + 1)
		local idx = (i - 1) % perZone
		local cz = zoneZ[zone]
		local side = (idx % 2 == 0) and -1 or 1
		local slot = math.floor(idx / 2)
		local z = cz + 16 - slot * 8.2 + r:NextNumber(-1.6, 1.6)
		local high = (i % 5 == 0)
		local x = side * 24.5
		local y = high and 10.8 or 4.7
		local ry = side > 0 and -90 or 90
		if high then scaffold(parent, side * 18.5, z, ry, 6.4) end
		local node = buildNode(parent, i, zone, x, y, z, ry, def.ore, def.hp, palette,
			hashSeed(def.id) + i * 7919)
		table.insert(nodes, node)
	end
	inst.nodes = nodes
	npc(parent, 7, 98, 180, rgb(128, 92, 64), rgb(74, 64, 52), rgb(70, 54, 38),
		{ name = "SiteForeman", owner = inst, lampHat = true })

	-- WAVE 5 final detail (cave arrival eye: flat dark floor, no edge
	-- read): gravel berm balls flanking the rail run + glowing crystal
	-- clusters at the entrance walls (weak-point colour cue). Decor only.
	for zz = 100, 40, -10 do
		for _, sx in ipairs({ -5.6, 5.6 }) do
			ball(parent, "RailBerm", 2.2, 0.9, 3.0, sx, 0.35, zz,
				rgb(104, 94, 84), Enum.Material.Ground,
				{ ry = zz * 7 % 60, shadow = false, decor = true })
		end
	end
	for _, sx in ipairs({ -13.5, 13.5 }) do
		for i = 0, 2 do
			ball(parent, "EntranceCrystal", 0.85, 2.0 + i * 0.5, 0.85,
				sx + (i - 1) * 1.1, 1.1 + i * 0.3, 92 - i * 5,
				rgb(255, 196, 84), Enum.Material.Neon,
				{ noJitter = true, shadow = false, decor = true })
		end
	end
	inst.foremanPos = Vector3.new(7 + OFF.x, 3, 98 + OFF.z)
end

-- unstable-zone dressing: warning ring + ghost support frame + sign.
-- Returns ring parts for pulse animation.
local function buildUnstable(parent, inst, zoneIdx)
	local c = inst.zoneCenters[zoneIdx]
	local ring = {}
	for i = 1, 22 do
		local a = i / 22 * math.pi * 2
		local seg = box(parent, "CaveInRing", 3.4, 0.3, 0.85,
			c.x + math.cos(a) * 17, 0.32, c.z + math.sin(a) * 17,
			rgb(232, 84, 60), Enum.Material.Neon,
			{ ry = -math.deg(a), noJitter = true, transp = 0.35, shadow = false })
		table.insert(ring, seg)
	end
	-- ghost frame where the player can install real supports
	local ghost = {}
	local gw, gh = 15, 12.5
	for _, s in ipairs({ -1, 1 }) do
		local post = box(parent, "GhostPost", 1.1, gh, 1.1, c.x + s * gw / 2, gh / 2, c.z,
			rgb(120, 220, 160), Enum.Material.Neon, { transp = 0.72, shadow = false })
		table.insert(ghost, post)
	end
	local cap = box(parent, "GhostCap", gw + 2.2, 1.2, 1.3, c.x, gh + 0.4, c.z,
		rgb(120, 220, 160), Enum.Material.Neon, { transp = 0.72, shadow = false })
	table.insert(ghost, cap)
	sign(parent, "UNSTABLE ROOF - SHORE IT UP (E)", 17, 2.6, c.x + 11, 10.6, c.z + 18.5, 0,
		rgb(96, 40, 32), rgb(255, 226, 200))
	return { ring = ring, ghost = ghost, center = { x = c.x + OFF.x, z = c.z + OFF.z } }
end

---------------------------------------------------------------- PLAYER DATA
local store
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)

local SEEN_KEYS = { welcome = true, firstJob = true, firstPerfect = true, firstChunk = true,
	firstCart = true, firstFinish = true, firstCaveIn = true, firstRide = true, starterGrant = true }
local function defaultData()
	return { coins = 600, level = 1, xp = 0, timber = 2, soundVol = 0.8, soundMuted = false, -- 600 starter: pick 600 / pack 500 / lamp 450, first buy <60s
		textScale = 1, reducedFx = false, highContrast = false, detailLevel = "medium", seen = { starterGrant = true },
		up = { pick = 0, pack = 0, cart = 0, lamp = 0, boots = 0, drill = false, gilded = 0 },
		savedJobs = {}, location = "hub", instance = nil, combo = 0,
		lastSwing = 0, lastDrill = 0, drillHeat = 0, drillLockUntil = 0,
		lastSave = 0, perfects = 0, oreSold = 0, prestige = 0, contracts = {},
		contractsDone = 0, oreByKind = { coal = 0, copper = 0, gold = 0, gem = 0 },
		crew = {}, -- persisted hires {id, station}, cap CONFIG.WorkerCap
		reducedMotion = false, promptDisplay = "both" }
end
-- Wave 3 save fuzz hardening: corrupt/old/huge/NaN saves degrade to sane
-- values field-by-field (old versions migrate, non-tables go fresh).
local function cleanNum(v, default, lo, hi)
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return default end
	return math.clamp(v, lo, hi)
end
local function cleanInt(v, default, lo, hi) return math.floor(cleanNum(v, default, lo, hi)) end
-- progress fields reject out-of-range values instead of clamping to max
-- (a corrupt cartLoad=9999 must not become a full cart)
local function cleanRange(v, default, lo, hi)
	if type(v) ~= "number" or v ~= v or v < lo or v > hi then return default end
	return v
end
local function sanitizeSave(saved)
	local d = defaultData()
	if type(saved) ~= "table" then return d end
	d.coins = cleanInt(saved.coins, 0, 0, 1000000000)
	d.level = cleanInt(saved.level, 1, 1, 200)
	d.xp = cleanNum(saved.xp, 0, 0, xpForNext(d.level) - 1)
	d.timber = cleanInt(saved.timber, 2, 0, 999)
	d.perfects = cleanInt(saved.perfects, 0, 0, 1000000) -- Round 4: was never saved (reset every session)
	d.oreSold = cleanInt(saved.oreSold, 0, 0, 10000000) -- round 5 lifetime haul
	d.prestige = cleanInt(saved.prestige, 0, 0, 50)
	if type(saved.contracts) == "table" then
		for _, k in ipairs({ "dDay", "dProg", "dDone", "wWeek", "wProg", "wDone" }) do
			d.contracts[k] = cleanInt(saved.contracts[k], 0, 0, 100000000)
		end
	end
	d.soundVol = cleanNum(saved.soundVol, 0.8, 0, 1)
	d.soundMuted = saved.soundMuted == true
	d.textScale = cleanNum(saved.textScale, 1, 0.85, 1.5)
	d.reducedFx = saved.reducedFx == true
	d.highContrast = saved.highContrast == true
	d.reducedMotion = saved.reducedMotion == true
	d.promptDisplay = (saved.promptDisplay == "key" or saved.promptDisplay == "tap")
		and saved.promptDisplay or "both"
	d.contractsDone = cleanInt(saved.contractsDone, 0, 0, 1000000)
	d.crew = CONFIG.cleanCrew(saved.crew)
	if type(saved.oreByKind) == "table" then
		for _, kind in ipairs(ORE_KINDS) do
			d.oreByKind[kind] = cleanInt(saved.oreByKind[kind], 0, 0, 10000000)
		end
	end
	d.detailLevel = (saved.detailLevel == "low" or saved.detailLevel == "high") and saved.detailLevel or "medium"
	if type(saved.seen) == "table" then
		for k in pairs(SEEN_KEYS) do if saved.seen[k] == true then d.seen[k] = true end end
	end
	if type(saved.up) == "table" then
		d.up.pick = cleanInt(saved.up.pick, 0, 0, #PICK_PRICE)
		d.up.pack = cleanInt(saved.up.pack, 0, 0, #PACK_PRICE)
		d.up.cart = cleanInt(saved.up.cart, 0, 0, #CART_PRICE)
		d.up.lamp = cleanInt(saved.up.lamp, 0, 0, #LAMP_PRICE)
		d.up.boots = cleanInt(saved.up.boots, 0, 0, #BOOT_PRICE)
		d.up.drill = saved.up.drill == true
		d.up.gilded = cleanInt(saved.up.gilded, 0, 0, #GILDED_PRICES)
	end
	-- one-time starter grant for pre-grant saves that never bought/worked
	if not d.seen.starterGrant then
		d.seen.starterGrant = true
		local bought = d.up.pick + d.up.pack + d.up.cart + d.up.lamp
			+ d.up.boots + d.up.gilded > 0 or d.up.drill
		if d.contractsDone == 0 and d.oreSold == 0 and not bought
			and d.coins < 600 then d.coins = 600 end
	end
	if type(saved.savedJobs) == "table" then
		for _, def in ipairs(JOB_DEFS) do
			local sv = saved.savedJobs[def.id]
			if type(sv) == "table" then
				local nodeHp, weakHp = {}, {}
				if type(sv.nodeHp) == "table" then
					for i = 1, def.nodes do
						if sv.nodeHp[i] ~= nil then nodeHp[i] = cleanRange(sv.nodeHp[i], def.hp, 0, def.hp) end
					end
				end
				if type(sv.weakHp) == "table" then
					for i = 1, def.nodes do
						if type(sv.weakHp[i]) == "table" then
							weakHp[i] = {}
							for wi = 1, 3 do weakHp[i][wi] = cleanRange(sv.weakHp[i][wi], def.hp / 3, 0, def.hp) end
						end
					end
				end
				local shored = {}
				if type(sv.shored) == "table" then
					for _, zi in ipairs(def.unstable) do if sv.shored[zi] == true then shored[zi] = true end end
				end
				local workerWorked = {}
				if type(sv.workerWorked) == "table" then
					for _, wdef in ipairs(CONFIG.WorkerDefs) do
						local n = cleanRange(sv.workerWorked[wdef.id] or sv.workerWorked[tostring(wdef.id)], 0, 0, 10000)
						if n > 0 then workerWorked[wdef.id] = math.floor(n) end
					end
				end
				d.savedJobs[def.id] = { v = CONFIG.SaveVersion, nodeHp = nodeHp, weakHp = weakHp,
					workerWorked = workerWorked,
					cartLoad = math.floor(cleanRange(sv.cartLoad, 0, 0, CART_CAP[d.up.cart])),
					backpack = math.floor(cleanRange(sv.backpack, 0, 0, PACK_CAP[d.up.pack])),
					loose = math.floor(cleanRange(sv.loose, 0, 0, 200)), shored = shored,
					bonusZone = math.floor(cleanRange(sv.bonusZone, 1, 1, def.zones)),
					richNode = (type(sv.richNode) == "number" and sv.richNode >= 1
						and sv.richNode <= def.nodes) and math.floor(sv.richNode) or nil }
			end
		end
	end
	return d
end

local function savePlayer(player, force)
	local d = playerData[player]
	if not d or not store then return end
	if not force and tick() - d.lastSave < CONFIG.ProgressSaveMinInterval then return end
	d.lastSave = tick()
	local payload = { coins = d.coins, level = d.level, xp = d.xp, timber = d.timber, perfects = d.perfects, oreSold = d.oreSold, prestige = d.prestige, contracts = d.contracts,
		up = d.up, savedJobs = d.savedJobs, soundVol = d.soundVol, soundMuted = d.soundMuted,
		textScale = d.textScale, reducedFx = d.reducedFx, highContrast = d.highContrast,
		reducedMotion = d.reducedMotion, promptDisplay = d.promptDisplay,
		contractsDone = d.contractsDone or 0, oreByKind = d.oreByKind,
		crew = CONFIG.cleanCrew(d.crew),
		detailLevel = d.detailLevel, seen = d.seen }
	pcall(function() store:SetAsync("player_" .. player.UserId, payload) end)
end

-- once-only onboarding hints: mark + persist, true only the first time
local function markSeen(player, key)
	local d = playerData[player]
	if not d or d.seen[key] then return false end
	d.seen[key] = true
	savePlayer(player, true)
	return true
end
local function hrp(player)
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end
local function teleport(player, pos)
	local root = hrp(player)
	if root then root.CFrame = CFrame.new(pos) end
end
toast = function(player, msg) R.Toast:FireClient(player, msg) end

-- Round 5 late-game goal: lifetime ore haul milestones. Bonuses are
-- small vs late income (~1-3% of a BIG contract) -- a goal, not a farm.
function CONFIG.oreSoldAdd(player, chunks, kind)
	local d = playerData[player]
	if not d or not chunks or chunks <= 0 then return end
	local before = d.oreSold or 0
	d.oreSold = before + chunks
	if kind and ORES[kind] then
		d.oreByKind = d.oreByKind or { coal = 0, copper = 0, gold = 0, gem = 0 }
		d.oreByKind[kind] = (d.oreByKind[kind] or 0) + chunks
	end
	if CONFIG.contractProgress then CONFIG.contractProgress(player, "ore", chunks) end
	for _, m in ipairs({ { 250, 500, "Cart Hand" }, { 750, 2000, "Ore Runner" },
		{ 2000, 6000, "Tipple Regular" }, { 5000, 18000, "Master Hauler" } }) do
		if before < m[1] and d.oreSold >= m[1] then
			d.coins += m[2]
			toast(player, string.format("HAUL MILESTONE: %d lifetime chunks sold -- %s! +%d bonus coins.", m[1], m[3], m[2]))
			savePlayer(player, true)
		end
	end
end
local function addXp(player, amount)
	local d = playerData[player]
	d.xp += amount
	while d.xp >= xpForNext(d.level) do
		d.xp -= xpForNext(d.level)
		d.level += 1
		toast(player, "LEVEL UP! You are now level " .. d.level)
	end
end

local function jobDef(jobId)
	for _, def in ipairs(JOB_DEFS) do if def.id == jobId then return def end end
	return nil
end
local function enabledJobs()
	local out = {}
	for _, def in ipairs(JOB_DEFS) do
		if CONFIG.EnabledTiers[def.tier] then table.insert(out, def) end
	end
	return out
end

local function instancePct(inst)
	local mined, total = 0, 0
	for _, node in ipairs(inst.nodes) do
		total += node.maxHp
		mined += node.maxHp - math.max(0, node.hp)
	end
	return total > 0 and (mined / total * 100) or 0
end
local function zonePct(inst, zone)
	local mined, total = 0, 0
	for _, node in ipairs(inst.nodes) do
		if node.zone == zone then
			total += node.maxHp
			mined += node.maxHp - math.max(0, node.hp)
		end
	end
	return total > 0 and (mined / total * 100) or 0
end

local function snapshotProgress(player)
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then return end
	-- co-op: only the OWNER's save holds the shared site (no duplicate
	-- resume copies); a partner-triggered snapshot writes the owner's.
	if inst.owner ~= player and playerData[inst.owner] then d = playerData[inst.owner] end
	local nodeHp, weakHp = {}, {}
	for _, node in ipairs(inst.nodes) do
		nodeHp[node.id] = math.max(0, node.hp)
		-- per-weak hp persists exactly: before, resume re-split node hp
		-- evenly, reviving broken cracks so their spill chunk could be
		-- farmed by leave/rejoin cycles.
		weakHp[node.id] = {}
		for wi, weak in ipairs(node.weak) do weakHp[node.id][wi] = math.max(0, weak.hp) end
	end
	d.savedJobs[inst.def.id] = { v = CONFIG.SaveVersion, nodeHp = nodeHp, weakHp = weakHp,
		-- in-flight cart ore is folded back into cartLoad on save, so a
		-- leave/disconnect mid-roll restores it exactly once (wave 3).
		cartLoad = inst.cart.load + (inst.cartInFlight or 0),
		backpack = inst.backpack, -- Crew D: CART crew carry rides the save as loose (was lost on leave/rejoin)
		loose = inst.looseCount + (CONFIG.crewCarryCount and CONFIG.crewCarryCount(inst.owner) or 0),
		workerWorked = inst.workerWorked or {},
		shored = inst.shored, bonusZone = inst.bonusZone, richNode = inst.richNode }
end


---------------------------------------------------------------- CO-OP / CONTRACTS / PRESTIGE (round 6)
function CONFIG.coopEnabled()
	local o = Workspace:GetAttribute("CoopEnabled")
	if o ~= nil then return o == true end
	return CONFIG.Coop.Enabled == true
end
function CONFIG.coopIsMember(inst, player)
	return inst ~= nil and inst.members ~= nil and inst.members[player] == true
end
function CONFIG.coopMemberList(inst)
	local out, seen = {}, {}
	if inst and inst.memberList then
		for _, m in ipairs(inst.memberList) do
			if inst.members[m] and playerData[m] and not seen[m] then
				seen[m] = true
				table.insert(out, m)
			end
		end
	end
	return out
end
function CONFIG.coopToast(inst, msg, except)
	for _, m in ipairs(CONFIG.coopMemberList(inst)) do
		if m ~= except then toast(m, msg) end
	end
end
function CONFIG.coopBroadcast(inst)
	for _, m in ipairs(CONFIG.coopMemberList(inst)) do broadcastState(m) end
end
-- Equal split, remainder to owner; shares always sum to total.
-- oreChunks: haul-goal credit in full to each member (not currency).
function CONFIG.coopPay(inst, total, oreChunks, label)
	local members = CONFIG.coopMemberList(inst)
	if #members == 0 then return end
	local share = math.floor(total / #members)
	local remainder = total - share * #members
	for _, m in ipairs(members) do
		local md = playerData[m]
		local amt = share + (m == inst.owner and remainder or 0)
		md.coins += amt
		if oreChunks and oreChunks > 0 then CONFIG.oreSoldAdd(m, oreChunks, inst.def.ore) end
		if #members > 1 then
			toast(m, string.format("%s: your crew share is %d coins (split %d ways).",
				label or "Crew pay", amt, #members))
		end
		savePlayer(m, true)
	end
end
function CONFIG.prestigeMult(d)
	if not CONFIG.Prestige.Enabled then return 1 end
	return math.min(CONFIG.Prestige.MaxMult, 1 + (d.prestige or 0) * CONFIG.Prestige.PayMultPer)
end
-- Daily/weekly contracts: deterministic seeded goals, reward once per
-- period. Economy: daily 450 ~ half a QUICK contract, weekly 2600 ~
-- one rich QUICK; checked in economy_sim.py (round 6).
local CONTRACT_KINDS = {
	{ kind = "faces", daily = 12, weekly = 70, text = "clear %d rock faces" },
	{ kind = "ore", daily = 40, weekly = 260, text = "sell %d ore chunks" },
	{ kind = "perfect", daily = 15, weekly = 90, text = "land %d PERFECT swings" },
}
local function contractDef(periodIdx, weekly)
	local def = CONTRACT_KINDS[1 + (periodIdx % #CONTRACT_KINDS)]
	return def, weekly and def.weekly or def.daily
end
function CONFIG.contractProgress(player, kind, amount)
	local d = playerData[player]
	if not d or not amount or amount <= 0 then return end
	d.contracts = d.contracts or {}
	local day = math.floor(os.time() / 86400)
	local week = math.floor(day / 7)
	if d.contracts.dDay ~= day then d.contracts.dDay, d.contracts.dProg, d.contracts.dDone = day, 0, 0 end
	if d.contracts.wWeek ~= week then d.contracts.wWeek, d.contracts.wProg, d.contracts.wDone = week, 0, 0 end
	local dDef, dGoal = contractDef(day, false)
	local wDef, wGoal = contractDef(week + 1, true)
	if dDef.kind == kind and d.contracts.dDone == 0 then
		d.contracts.dProg += amount
		if d.contracts.dProg >= dGoal then
			d.contracts.dDone = 1
			d.coins += CONFIG.Contracts.DailyReward
			toast(player, string.format("DAILY CONTRACT done (%s): +%d coins!",
				string.format(dDef.text, dGoal), CONFIG.Contracts.DailyReward))
			savePlayer(player, true)
		end
	end
	if wDef.kind == kind and d.contracts.wDone == 0 then
		d.contracts.wProg += amount
		if d.contracts.wProg >= wGoal then
			d.contracts.wDone = 1
			d.coins += CONFIG.Contracts.WeeklyReward
			toast(player, string.format("WEEKLY CONTRACT done (%s): +%d coins!",
				string.format(wDef.text, wGoal), CONFIG.Contracts.WeeklyReward))
			savePlayer(player, true)
		end
	end
end
function CONFIG.contractState(d)
	local c = d.contracts or {}
	local day = math.floor(os.time() / 86400)
	local week = math.floor(day / 7)
	local dDef, dGoal = contractDef(day, false)
	local wDef, wGoal = contractDef(week + 1, true)
	return {
		daily = { text = string.format(dDef.text, dGoal), goal = dGoal,
			prog = c.dDay == day and (c.dProg or 0) or 0,
			done = c.dDay == day and c.dDone == 1, reward = CONFIG.Contracts.DailyReward },
		weekly = { text = string.format(wDef.text, wGoal), goal = wGoal,
			prog = c.wWeek == week and (c.wProg or 0) or 0,
			done = c.wWeek == week and c.wDone == 1, reward = CONFIG.Contracts.WeeklyReward },
	}
end

-- Round 8 achievements/collections: display derived from lifetime
-- stats + per-ore counts. No coins/XP: nothing here can be farmed.
local ACHIEVEMENTS = {
	{ id = "first_contract", name = "First Contract", desc = "Finish 1 contract", goal = 1,
		prog = function(d) return d.contractsDone or 0 end },
	{ id = "contracts_10", name = "Crew Regular", desc = "Finish 10 contracts", goal = 10,
		prog = function(d) return d.contractsDone or 0 end },
	{ id = "contracts_50", name = "Deep Legend", desc = "Finish 50 contracts", goal = 50,
		prog = function(d) return d.contractsDone or 0 end },
	{ id = "perfect_100", name = "Sharp Pick", desc = "Land 100 PERFECT swings", goal = 100,
		prog = function(d) return d.perfects or 0 end },
	{ id = "perfect_1000", name = "Crack Master", desc = "Land 1,000 PERFECT swings", goal = 1000,
		prog = function(d) return d.perfects or 0 end },
	{ id = "haul_1000", name = "Hauler", desc = "Sell 1,000 ore chunks", goal = 1000,
		prog = function(d) return d.oreSold or 0 end },
	{ id = "all_ores", name = "All Four Ores", desc = "100 sold of every ore", goal = 100,
		prog = function(d)
			local m = math.huge
			for _, kind in ipairs(ORE_KINDS) do
				m = math.min(m, (d.oreByKind and d.oreByKind[kind]) or 0)
			end
			return m
		end },
	{ id = "level_10", name = "Seasoned Miner", desc = "Reach level 10", goal = 10,
		prog = function(d) return d.level or 1 end },
	{ id = "prestige_1", name = "Copper Creek Legend", desc = "Prestige once", goal = 1,
		prog = function(d) return d.prestige or 0 end },
}
local function achievementState(d)
	local list, unlocked = {}, 0
	for _, a in ipairs(ACHIEVEMENTS) do
		local prog = math.min(a.prog(d), a.goal)
		local done = prog >= a.goal
		if done then unlocked += 1 end
		table.insert(list, { id = a.id, name = a.name, desc = a.desc,
			prog = prog, goal = a.goal, done = done })
	end
	local collections = {}
	for _, kind in ipairs(ORE_KINDS) do
		table.insert(collections, { id = kind, name = oreTag(kind),
			count = (d.oreByKind and d.oreByKind[kind]) or 0 })
	end
	table.insert(collections, { id = "perfects", name = "PERFECT swings",
		count = d.perfects or 0 })
	return { list = list, unlocked = unlocked, total = #ACHIEVEMENTS,
		collections = collections }
end
local function maybeAchievementToast(player)
	local d = playerData[player]
	if not d then return end
	if not d.achToasted then
		d.achToasted = {}
		for _, a in ipairs(achievementState(d).list) do
			if a.done then d.achToasted[a.id] = true end
		end
		return
	end
	for _, a in ipairs(achievementState(d).list) do
		if a.done and not d.achToasted[a.id] then
			d.achToasted[a.id] = true
			toast(player, "ACHIEVEMENT: " .. a.name .. " - " .. a.desc
				.. ". See the Trophy Hall / TROPHIES panel.")
		end
	end
end

local function shopList(d)
	local function tier(id, name, cur, prices, desc)
		local nxt = prices[cur + 1]
		return { id = id, name = name, tier = cur, price = nxt, maxed = nxt == nil, desc = desc }
	end
	return {
		tier("pick", "Pickaxe (" .. PICK_NAME[d.up.pick] .. ")", d.up.pick, PICK_PRICE,
			"More damage per swing. Next: " .. (PICK_NAME[d.up.pick + 1] or "MAX")),
		tier("pack", "Ore Backpack", d.up.pack, PACK_PRICE,
			"Carry " .. PACK_CAP[d.up.pack] .. " chunks before loading the cart."),
		tier("cart", "Mine Cart", d.up.cart, CART_PRICE,
			"Cart holds " .. CART_CAP[d.up.cart] .. " chunks per trip to the tipple."),
		tier("lamp", "Lantern", d.up.lamp, LAMP_PRICE, "Brighter light underground."),
		tier("boots", "Boots", d.up.boots, BOOT_PRICE, "Move faster between faces and cart."),
		{ id = "drill", name = "Pneumatic Drill", tier = d.up.drill and 1 or 0,
			price = d.up.drill and nil or DRILL_PRICE, maxed = d.up.drill,
			desc = "Hold Left Mouse to bore: steady damage, no timing, overheats. No perfect chunks." },
		{ id = "gilded", name = "Gilded Pick Trim", tier = d.up.gilded or 0,
			price = GILDED_PRICES[(d.up.gilded or 0) + 1], maxed = (d.up.gilded or 0) >= #GILDED_PRICES,
			desc = "Cosmetic gold trim for your pick. Pure Copper Creek flex." },
		{ id = "timber", name = "Support Timbers x3", tier = d.timber,
			price = TIMBER_PRICE, maxed = false,
			desc = "Shore up unstable zones so the roof cannot fall on you." },
	}
end

broadcastState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = playerData[player]
	if not d then return end
	if not d.achToasted then maybeAchievementToast(player) end -- seed unlocks
	local prices = orePrices()
	local jobs = {}
	for _, def in ipairs(enabledJobs()) do
		local saved = d.savedJobs[def.id]
		local savedPct = nil
		if saved and saved.nodeHp then
			local mined, total = 0, 0
			for i = 1, def.nodes do
				total += def.hp
				mined += def.hp - math.max(0, saved.nodeHp[i] or def.hp)
			end
			savedPct = math.floor(mined / total * 1000) / 10
		end
		table.insert(jobs, { id = def.id, name = def.name, tier = def.tier, kind = def.kind,
			ore = def.ore, oreName = oreTag(def.ore), price = prices[def.ore],
			nodes = def.nodes, pay = def.pay, level = def.level, desc = def.desc,
			locked = d.level < def.level, savedPct = savedPct,
			bigFull = def.tier == "big" and bigSiteCount() >= CONFIG.MaxConcurrentBigSites,
			})
	end
	local inst = d.instance
	local jobState = nil
	if inst then
		local zones = {}
		for zi = 1, inst.def.zones do
			zones[zi] = { pct = math.floor(zonePct(inst, zi) * 10) / 10,
				unstable = inst.unstable[zi] ~= nil, shored = inst.shored[zi] == true }
		end
		jobState = { id = inst.def.id, name = inst.def.name, tier = inst.def.tier,
			kind = inst.def.kind, ore = inst.def.ore,
			pct = math.floor(instancePct(inst) * 10) / 10,
			finishPct = CONFIG.FinishMinPct, pay = inst.def.pay,
			backpack = inst.backpack,
			packCap = PACK_CAP[(playerData[inst.owner] or d).up.pack],
			cartLoad = inst.cart.load + (inst.cartInFlight or 0),
			cartCap = CART_CAP[(playerData[inst.owner] or d).up.cart],
			cartState = inst.cart.state, cartPos = { x = inst.cart.x, z = inst.cart.z },
			cartRide = { riding = false, role = nil, -- Jan 1: nobody rides
				speed = 0,
				load = inst.cart.load, stopIdx = inst.cart.stopIdx,
				stops = #inst.stops },
			loose = inst.looseCount, crewCarry = CONFIG.crewCarryCount and CONFIG.crewCarryCount(inst.owner) or 0,
			zones = zones, bonusZone = inst.bonusZone,
			bonusMet = zonePct(inst, inst.bonusZone) >= CONFIG.BonusZonePct,
			warningZone = inst.warning and inst.warning.zone or nil,
			pos = { x = inst.spawnWorld.X, z = inst.spawnWorld.Z } }
	end
	R.StateUpdate:FireClient(player, {
		coins = d.coins, level = d.level, xp = math.floor(d.xp), xpNext = xpForNext(d.level),
		timber = d.timber, combo = d.combo, drill = d.up.drill, drillHeat = math.floor(d.drillHeat or 0),
		walkSpeed = BOOT_SPEED[d.up.boots], pickName = PICK_NAME[d.up.pick] .. ((d.up.gilded or 0) > 0 and (" (Gilded x" .. d.up.gilded .. ")") or ""),
		location = d.location, jobs = jobs, job = jobState, shop = shopList(d),
		prices = prices,
		shopPos = { x = CONFIG.ShopPos.X, z = CONFIG.ShopPos.Z },
		hubPos = { x = CONFIG.HubSpawn.X, z = CONFIG.HubSpawn.Z },
		sound = { vol = d.soundVol or 0.8, muted = d.soundMuted == true },
		settings = { textScale = d.textScale or 1, reducedFx = d.reducedFx == true,
			highContrast = d.highContrast == true, detailLevel = d.detailLevel or "medium",
			reducedMotion = d.reducedMotion == true,
			promptDisplay = d.promptDisplay or "both" },
		achievements = achievementState(d),
		environment = { dayNight = R8.dayNightOn, weather = R8.weatherOn,
			weatherKind = CONFIG.Weather.Kind, phase = R8.phase,
			clock = math.floor(R8.clock * 10 + 0.5) / 10 },
		bigQueue = { pos = queuePosOf(player), waiting = #bigQueue,
			active = bigSiteCount(), cap = CONFIG.MaxConcurrentBigSites },
		seen = d.seen,
		perfects = d.perfects or 0, oreSold = d.oreSold or 0,
		coop = (function()
			local names = {}
			if inst then for _, m in ipairs(CONFIG.coopMemberList(inst)) do table.insert(names, m.Name) end end
			local inv = d.coopInvite
			local pending, outgoing, roster = nil, nil, {}
			if inv and tick() < inv.expires then
				pending = { from = inv.fromName, jobTitle = inv.inst and inv.inst.def.name or "a contract",
					expiresIn = math.max(0, math.ceil(inv.expires - tick())) }
			end
			for other, od in pairs(playerData) do
				if od.coopInvite and od.coopInvite.from == player and tick() < od.coopInvite.expires then
					outgoing = { to = other.Name,
						expiresIn = math.max(0, math.ceil(od.coopInvite.expires - tick())) }
				end
			end
			if CONFIG.coopEnabled() and inst and inst.owner == player then
				for other, od in pairs(playerData) do
					if other ~= player then
						local status, eligible = "in town", true
						if od.instance then status, eligible = "on a contract", false
						elseif od.ridingCart then status, eligible = "at the cart", false
						elseif od.level < inst.def.level then
							status, eligible = "needs Lv " .. inst.def.level, false
						elseif od.coopInvite and tick() < od.coopInvite.expires then
							status, eligible = "invite pending", false
						elseif R7.coopDeclines[other] and (R7.coopDeclines[other][player] or 0) > tick() then
							status, eligible = "declined - cooling down", false
						end
						table.insert(roster, { name = other.Name, level = od.level,
							status = status, eligible = eligible })
					end
				end
				table.sort(roster, function(a, b) return a.name < b.name end)
			end
			return { enabled = CONFIG.coopEnabled(), isOwner = inst ~= nil and inst.owner == player,
				members = names, crew = #names, maxCrew = CONFIG.Coop.MaxMembers,
				paySplit = CONFIG.Coop.PaySplit,
				inviteFrom = pending and pending.from or nil,
				pendingInvite = pending, outgoingInvite = outgoing, roster = roster }
		end)(),
		contracts = CONFIG.contractState(d),
		crew = CONFIG.cleanCrew(d.crew), workerCap = CONFIG.WorkerCap,
		workerDefs = (function()
			local hired = {}
			for _, e in ipairs(CONFIG.cleanCrew(d.crew)) do hired[e.id] = e.station end
			local out = {}
			for _, def in ipairs(CONFIG.WorkerDefs) do
				out[#out + 1] = { id = def.id, name = def.name, role = def.role,
					stars = def.stars, speed = def.speed, skill = def.skill,
					stamina = def.stamina, wage = def.wage,
					hired = hired[def.id] ~= nil, station = hired[def.id],
					worked = (inst and inst.workerWorked and inst.workerWorked[def.id]) or 0 }
			end
			return out
		end)(),
		prestige = { enabled = CONFIG.Prestige.Enabled, count = d.prestige or 0,
			minLevel = CONFIG.Prestige.MinLevel },
		season = CONFIG.Seasons.Enabled and CONFIG.Seasons.Variant or nil,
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
			warn("[state-safety] Mining broadcastState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = (function() local ok, rows = pcall(function() local rows = {} for _, def in ipairs(enabledJobs()) do rows[#rows+1] = { id = def.id, name = def.name, tier = def.tier, kind = def.kind, ore = def.ore, oreName = def.ore, nodes = def.nodes, pay = def.pay, level = def.level, desc = def.desc, locked = false } end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), shifts = {}, job = nil, location = "hub", jobsDone = 0,
				tiers = {}, prices = {}, owned = {}, upgrades = {}, upgradeDefs = {},
				tools = {}, workers = {}, workerDefs = {}, crew = {}, workerCap = 3, palette = {},
				settings = {}, sound = {}, soundVol = 0.8, soundMute = false,
				seasonal = { enabled = false, name = "" }, seasonal2 = { enabled = false, name = "" },
				coop = { enabled = false, members = {}, candidates = {}, roster = {}, crew = 0, maxCrew = 0 },
				hubPos = { x = 0, z = 64 }, shopPos = { x = 0, z = 0 },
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
local function broadcastAll()
	for player in pairs(playerData) do broadcastState(player) end
end

---------------------------------------------------------------- SITE FLOW
local slotTaken = {}
local function allocSlot()
	for slot = 1, 32 do
		if not slotTaken[slot] then slotTaken[slot] = true return slot end
	end
	return nil
end

local spawnLooseChunk -- fwd
local function applyNodeVisual(node)
	for wi, weak in ipairs(node.weak) do
		local frac = 1 - math.max(0, weak.hp) / weak.maxHp
		if weak.hp <= 0 then
			weak.broken = true
			weak.part.Transparency = 0.88
			weak.part.Color = rgb(70, 66, 72)
			for _, seg in ipairs(weak.cracks) do seg.Transparency = 0.85 end
		else
			weak.broken = false
			weak.part.Transparency = 0.42 - frac * 0.34
			weak.part.Color = ORES[node.ore].glow
			for _, seg in ipairs(weak.cracks) do
				seg.Transparency = math.max(0.1, 0.48 - frac * 0.38)
			end
		end
	end
	if node.hp <= 0 and not node.cleared then
		node.cleared = true
		for _, part in ipairs(node.faceParts) do
			part.Transparency = 0.62
			part.CFrame = part.CFrame + Vector3.new(0, -2.6, 0)
			part.CanCollide = false
		end
		for _, part in ipairs(node.veinParts) do
			part.Material = Enum.Material.Neon
			part.Color = ORES[node.ore].glow
		end
	end
end

spawnLooseChunk = function(inst, nearPos)
	inst.nextChunkId += 1
	local id = inst.nextChunkId
	setOff(inst.originX, inst.originZ)
	local lx = nearPos.X - inst.originX + rng:NextNumber(-2.6, 2.6)
	local lz = nearPos.Z - inst.originZ + rng:NextNumber(-2.6, 2.6)
	local model = oreChunkModel(inst.folder, inst.def.ore, lx, 1.0, lz, 2.0, rng:NextInteger(1, 99999))
	setOff(0, 0)
	model.Name = "LooseOre_" .. id
	local core = model:GetDescendants()[1]
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d:SetAttribute("chunkId", id)
			if not core or not core:IsA("BasePart") then core = d end
		end
	end
	local hitBall = ball(model, "ChunkHitbox", 3.0, 3.0, 3.0, lx + inst.originX, 1.2, lz + inst.originZ,
		rgb(255, 255, 255), Enum.Material.SmoothPlastic,
		{ transp = 1, shadow = false, noJitter = true })
	hitBall:SetAttribute("chunkId", id)
	local chunk = { id = id, model = model, pos = Vector3.new(lx + inst.originX, 1, lz + inst.originZ) }
	inst.chunks[id] = chunk
	inst.looseCount += 1
	if core and core:IsA("BasePart") then
		prompt(core, "Pick up", oreTag(inst.def.ore) .. " chunk", 11, function(player)
			if CONFIG.coopIsMember(inst, player) then pickupOre(player, id) end
		end, 0.25) -- frequent verb: shorter hold, still hold-E
	end
	return chunk
end

local function buildInstance(player, def)
	local slot = allocSlot()
	if not slot then return nil end
	local originX = 3000 + slot * 1600
	local folder = Instance.new("Folder")
	folder.Name = string.format("Site_%d_%s", slot, def.id)
	folder.Parent = worldRoot
	local inst = { def = def, owner = player, members = { [player] = true },
		memberList = { player }, slot = slot, folder = folder,
		originX = originX, originZ = 0, nodes = {}, chunks = {}, nextChunkId = 0,
		looseCount = 0, backpack = 0, shored = {}, unstable = {},
		bonusZone = 1, warning = nil, perfectsInZone = {},
		nextCaveIn = tick() + rng:NextNumber(75, 115), partsBefore = partCount }
	local d = playerData[player]
	local saved = d.savedJobs[def.id]
	if saved and saved.v ~= CONFIG.SaveVersion then saved = nil end
	inst.bonusZone = (saved and saved.bonusZone) or rng:NextInteger(1, def.zones)
	inst.workerWorked = {}
	if saved and type(saved.workerWorked) == "table" then
		for id, n in pairs(saved.workerWorked) do
			local nid = math.floor(tonumber(id) or 0)
			if CONFIG.WorkerDefs[nid] and (tonumber(n) or 0) > 0 then
				inst.workerWorked[nid] = math.floor(n)
			end
		end
	end
	local prevWorld = world
	world = folder
	setOff(originX, 0)
	if def.kind == "cave" then buildCave(folder, def, inst) else buildQuarry(folder, def, inst) end
	for _, zoneIdx in ipairs(def.unstable) do
		inst.unstable[zoneIdx] = buildUnstable(folder, inst, zoneIdx)
	end
	-- cart at first stop
	local stop = inst.stops[1]
	inst.cart = buildCart(folder, stop.x, stop.z, 0)
	inst.spawnWorld = Vector3.new(inst.spawnLocal.X + originX, inst.spawnLocal.Y, inst.spawnLocal.Z)
	-- cart prompts on invisible anchors that ride with the cart
	local function cartAnchor(name, lx, lz)
		local a = box(folder, name, 1, 1, 1, stop.x + lx, 4.6, stop.z + lz,
			rgb(255, 255, 255), Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false })
		table.insert(inst.cart.movers, { part = a, base = a.CFrame })
		return a
	end
	prompt(cartAnchor("DepositAnchor", 4.6, 0), "Load cart", "Ore cart", 14, function(p)
		if CONFIG.coopIsMember(inst, p) then depositOre(p) end
	end)
	local sendAnchor = cartAnchor("SendAnchor", -4.6, 0)
	local sendPrompt = prompt(sendAnchor, "Send to tipple", "Ore cart", 14, function(p)
		if CONFIG.coopIsMember(inst, p) then sendCart(p) end
	end)
	-- Jan 1 (Bobby): cart is decoration/automation only -- no ride or
	-- passenger prompts. Load cart + Send to tipple (above) stay as
	-- stationary automation; the cart rolls itself, nobody rides it.
	-- round 5: rideable-cart rail bounds (derail-proof clamp) +
	-- station platforms so stops read as stations, not just signs
	inst.railMaxZ = inst.tipplePos.z
	inst.railMinZ = inst.stops[#inst.stops].z - 28
	do -- buffer stop at the deep end of the line
		local bz = inst.railMinZ - 3
		for _, sx in ipairs({ -1, 1 }) do
			box(folder, "BufferPost", 0.8, 4.6, 0.8, sx * 1.6, 2.3, bz, rgb(84, 60, 40),
				Enum.Material.Wood, { collide = true, rx = 18 })
			box(folder, "BufferBrace", 0.55, 4.2, 0.55, sx * 1.6, 1.8, bz - 1.8, rgb(96, 70, 46),
				Enum.Material.Wood, { rx = -32 })
		end
		for i = -2, 2 do
			box(folder, "BufferBeam", 1.15, 1.15, 0.7, i * 1.18, 3.6, bz + 0.7,
				i % 2 == 0 and rgb(196, 70, 54) or rgb(238, 230, 214),
				Enum.Material.Wood, { collide = true })
		end
		sign(folder, "END OF THE LINE", 9, 2, 0, 6.4, bz, 0, rgb(96, 40, 32), rgb(255, 226, 200))
	end
	-- call-cart posts at every stop
	for stopIdx, s in ipairs(inst.stops) do
		-- station platform: plank deck east of the rails, worn edge
		-- stripe, support posts, bench, ore sacks, crate/barrel
		for i = -3, 3 do
			box(folder, "StationPlank", 6.4, 0.42, 1.86, s.x + 6.6, 0.62, s.z + i * 1.95,
				rgb(124, 94, 62), Enum.Material.WoodPlanks, { collide = true })
		end
		box(folder, "StationEdge", 0.55, 0.5, 13.6, s.x + 3.65, 0.68, s.z,
			rgb(214, 172, 70), Enum.Material.Wood, { shadow = false, decor = true })
		for _, pz in ipairs({ -6, 0, 6 }) do
			box(folder, "StationPost", 0.6, 1.3, 0.6, s.x + 9.4, 0.3, s.z + pz, rgb(84, 60, 40), Enum.Material.Wood)
		end
		box(folder, "StationBench", 1.7, 0.4, 5.6, s.x + 8.6, 1.75, s.z - 3.4, rgb(116, 86, 56),
			Enum.Material.WoodPlanks, { collide = true })
		for _, pz in ipairs({ -5.6, -1.2 }) do
			box(folder, "StationBenchLeg", 1.4, 1.0, 0.5, s.x + 8.6, 1.1, s.z + pz, rgb(84, 60, 40), Enum.Material.Wood)
		end
		for i = 1, 3 do
			ball(folder, "OreSack", 1.7, 1.5, 1.7, s.x + 8.4 + (i % 2) * 1.5, 1.35, s.z + 3.6 + i * 1.35,
				rgb(150, 128, 96), Enum.Material.Fabric, { ry = i * 37 })
			cyl(folder, "SackTie", 0.5, 0.62, s.x + 8.4 + (i % 2) * 1.5, 2.25, s.z + 3.6 + i * 1.35,
				rgb(96, 74, 52), Enum.Material.Leather)
		end
		if stopIdx % 2 == 0 then barrel(folder, s.x + 8.8, s.z + 6.2)
		else crate(folder, s.x + 8.8, s.z + 6.2, 0, 2.6, 15) end
		box(folder, "CallPost", 0.6, 5.2, 0.6, s.x + 6.5, 2.6, s.z, rgb(84, 60, 40),
			Enum.Material.Wood, { collide = true })
		lantern(folder, s.x + 6.5, 6.1, s.z, false)
		sign(folder, "CART STOP " .. stopIdx, 6.2, 1.6, s.x + 9.9, 5.6, s.z + 5.5, 0,
			rgb(64, 44, 28), rgb(250, 232, 190))
		local post = folder:GetDescendants()[#folder:GetDescendants()]
		local anchor = box(folder, "CallAnchor", 1, 1, 1, s.x + 6.5, 3, s.z,
			rgb(255, 255, 255), Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false })
		prompt(anchor, "Call cart here", "Cart stop " .. stopIdx, 13, function(p)
			if CONFIG.coopIsMember(inst, p) then callCart(p, stopIdx) end
		end)
	end
	-- beam-install prompts on ghost caps
	for zoneIdx, u in pairs(inst.unstable) do
		prompt(u.ghost[#u.ghost], "Install supports (1 timber)", "Unstable zone " .. zoneIdx, 26,
			function(p) if CONFIG.coopIsMember(inst, p) then installBeam(p, zoneIdx) end end)
	end
	-- crew exit: hold E to travel back to town (progress saved)
	local exitLocalX, exitLocalZ = inst.spawnLocal.X, inst.spawnLocal.Z + 6
	sign(folder, "CREW EXIT - hold E", 13, 3.2, exitLocalX, 7.4, exitLocalZ, 180,
		rgb(118, 74, 60), rgb(250, 232, 190))
	box(folder, "ExitPostL", 0.7, 8.4, 0.7, exitLocalX - 5.5, 4.2, exitLocalZ, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
	box(folder, "ExitPostR", 0.7, 8.4, 0.7, exitLocalX + 5.5, 4.2, exitLocalZ, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
	-- Crew-C declutter: no physical tutorial/crew boards at arrival
	-- (objective bar + HOW TO PLAY + CO-OP CREW panel own that text;
	-- same rule as the removed contract board). Arrival frame now
	-- reads: exit sign, pick rack, assay table, cracks ahead.
	for i = -2, 2 do box(folder, "ArrivalPlank", 3.4, 0.42, 13, i * 3.55, 0.42, inst.spawnLocal.Z + 1, rgb(128, 94, 62), Enum.Material.WoodPlanks, { collide = true }) end
	for _, sx in ipairs({ -1, 1 }) do box(folder, "RackPost", 0.55, 5.6, 0.55, sx * 5 + 14, 2.8, inst.spawnLocal.Z - 12, rgb(84, 60, 40), Enum.Material.Wood, { collide = true }) end
	box(folder, "RackBar", 11, 0.5, 0.5, 14, 5.3, inst.spawnLocal.Z - 12, rgb(96, 70, 46), Enum.Material.Wood)
	for i = 0, 3 do local px2 = 10.5 + i * 2.4
		box(folder, "RackPickHandle", 0.24, 4.6, 0.24, px2, 2.5, inst.spawnLocal.Z - 11.2, rgb(122, 88, 56), Enum.Material.Wood, { rx = -14 })
		box(folder, "RackPickHead", 2.0, 0.32, 0.32, px2, 4.75, inst.spawnLocal.Z - 11.75, rgb(110, 112, 120), Enum.Material.Metal)
	end
	barrel(folder, -14, inst.spawnLocal.Z - 10, 0)
	cyl(folder, "WaterTop", 0.2, 1.65, -14, 2.78, inst.spawnLocal.Z - 10, rgb(96, 140, 160), Enum.Material.Glass, { transp = 0.25, refl = 0.4 })
	-- DEEP-G ore assay table at arrival (render loop 1: signs + grey
	-- rock, nothing that teaches ore value at a glance): table, balance
	-- scale with pans, four shaped ore samples, ledger, lantern.
	do
		local tx, tz = -18, inst.spawnLocal.Z - 22 -- in arrival frame, past tutorial sign
		box(folder, "DeepGAssayTop", 9, 0.45, 3.6, tx, 2.9, tz, rgb(128, 94, 62),
			Enum.Material.WoodPlanks, { shadow = false, decor = true })
		for _, lx in ipairs({ -3.9, 3.9 }) do
			for _, lz in ipairs({ -1.4, 1.4 }) do
				box(folder, "DeepGAssayLeg", 0.5, 2.9, 0.5, tx + lx, 1.45, tz + lz,
					rgb(96, 70, 46), Enum.Material.Wood, { shadow = false, decor = true })
			end
		end
		box(folder, "DeepGScalePost", 0.35, 3.4, 0.35, tx - 2.6, 4.8, tz,
			rgb(70, 66, 72), Enum.Material.Metal, { shadow = false, decor = true })
		box(folder, "DeepGScaleBeam", 4.6, 0.28, 0.28, tx - 2.6, 6.55, tz,
			rgb(150, 118, 62), Enum.Material.Metal, { rz = 4, shadow = false, decor = true })
		for _, side in ipairs({ -1, 1 }) do
			cyl(folder, "DeepGScalePan", 0.22, 1.9, tx - 2.6 + side * 2.15,
				5.55 - side * 0.16, tz, rgb(196, 158, 84), Enum.Material.Metal,
				{ shadow = false, decor = true })
			box(folder, "DeepGScaleChain", 0.12, 1.0, 0.12, tx - 2.6 + side * 2.15,
				6.05 - side * 0.16, tz, rgb(90, 86, 92), Enum.Material.Metal,
				{ shadow = false, decor = true })
		end
		local oreCols = { rgb(38, 36, 42), rgb(196, 110, 62), rgb(255, 196, 64), rgb(96, 220, 200) }
		for i, oc in ipairs(oreCols) do
			ball(folder, "DeepGOreSample", 1.25, 1.0, 1.25, tx + 0.4 + (i - 1) * 1.55,
				3.65, tz + 0.7, oc, i >= 3 and Enum.Material.Neon or Enum.Material.Slate,
				{ ry = i * 37, shadow = false, decor = true, noJitter = i >= 3 })
			box(folder, "DeepGOreTag", 1.1, 0.55, 0.12, tx + 0.4 + (i - 1) * 1.55,
				3.35, tz + 1.85, rgb(245, 238, 220), Enum.Material.SmoothPlastic,
				{ shadow = false, decor = true })
		end
		box(folder, "DeepGLedger", 2.2, 0.35, 1.6, tx + 3.1, 3.3, tz - 0.8,
			rgb(122, 52, 44), Enum.Material.Fabric, { ry = -14, shadow = false, decor = true })
		box(folder, "DeepGLanternGlow", 0.95, 1.15, 0.95, tx - 4.1, 3.75, tz - 0.9,
			rgb(255, 196, 92), Enum.Material.Neon, { shadow = false, decor = true, noJitter = true })
		box(folder, "DeepGLanternCap", 1.3, 0.3, 1.3, tx - 4.1, 4.5, tz - 0.9,
			rgb(52, 48, 56), Enum.Material.Metal, { shadow = false, decor = true })
		sign(folder, "ORE SAMPLES", 6.4, 1.3, tx, 4.35, tz + 2.3, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	end
	-- gravel piles + timber stacks + warning flags near spawn/cart stop 1
	for _, gp in ipairs({ { -18, -16 }, { 16, -20 }, { 24, -4 } }) do
		ball(folder, "GravelPile", 7, 3.2, 7, gp[1], 0.9, inst.spawnLocal.Z + gp[2],
			rgb(112, 104, 96), Enum.Material.Ground)
		ball(folder, "GravelPileTop", 4.2, 2.2, 4.2, gp[1], 2.2, inst.spawnLocal.Z + gp[2],
			rgb(128, 118, 106), Enum.Material.Ground)
	end
	for lvl = 0, 2 do
		for i = 0, 2 - lvl do
			cyl(folder, "TimberStack", 9, 1.05, 20, 0.75 + lvl * 0.95, inst.spawnLocal.Z - 30 + i * 1.15 + lvl * 0.55,
				rgb(110, 82, 54), Enum.Material.Wood, { rz = 0 })
		end
	end
	for _, fx in ipairs({ -12, 12 }) do
		box(folder, "FlagPost", 0.35, 7, 0.35, fx, 3.5, inst.spawnLocal.Z - 14, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
		wedge(folder, "WarningFlag", 3.2, 1.7, 0.18, fx + 1.7, 6.2, inst.spawnLocal.Z - 14,
			rgb(196, 84, 60), Enum.Material.Fabric, { ry = 0 })
	end
	local exitAnchor = box(folder, "SiteExitAnchor", 2, 2, 2, exitLocalX, 4, exitLocalZ,
		rgb(255, 255, 255), Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false })
	prompt(exitAnchor, "Return to town (progress saved)", "Crew exit", 14, function(p)
		if CONFIG.coopIsMember(inst, p) and leaveJobFn then leaveJobFn(p) end
	end, 0.6)
	-- foreman talk prompt
	local fa = box(folder, "ForemanAnchor", 1, 1, 1,
		inst.foremanPos.X - originX, 4.5, inst.foremanPos.Z,
		rgb(255, 255, 255), Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false })
	prompt(fa, "Talk", "Foreman", 12, function(p)
		if not CONFIG.coopIsMember(inst, p) then return end
		toast(p, string.format("Foreman: Clear %s %d to %d%% for a +%d%% contract bonus. Aim for the glowing cracks, release in the gold!",
			def.kind == "cave" and "Chamber" or "Zone", inst.bonusZone,
			CONFIG.BonusZonePct, math.floor((CONFIG.BonusPayMult - 1) * 100)))
	end)
	setOff(0, 0)
	world = prevWorld
	-- apply saved progress exactly
	if saved then
		inst.backpack = saved.backpack or 0
		inst.cart.load = saved.cartLoad or 0
		inst.shored = saved.shored or {}
			for _, node in ipairs(inst.nodes) do
			local hp = saved.nodeHp and saved.nodeHp[node.id]
			if hp ~= nil then
				node.hp = hp
				local wh = saved.weakHp and saved.weakHp[node.id]
				if type(wh) == "table" then
					for wi, weak in ipairs(node.weak) do
						weak.hp = type(wh[wi]) == "number" and math.max(0, wh[wi]) or hp / 3
						weak.announced = weak.hp <= 0 -- broken crack stays broken: no repeat spill
					end
				else -- old save: even split, but a cleared face stays cleared
					local per = hp / 3
					for _, weak in ipairs(node.weak) do weak.hp = per; weak.announced = per <= 0 end
				end
			end
			applyNodeVisual(node)
		end
		for zoneIdx in pairs(inst.shored) do
			local u = inst.unstable[zoneIdx]
			if u then
				for _, seg in ipairs(u.ring) do seg.Transparency = 1 end
				for _, gpart in ipairs(u.ghost) do gpart.Transparency = 1 end
			end
		end
	else
		for _, node in ipairs(inst.nodes) do applyNodeVisual(node) end
	end
	-- rich vein persists per contract (wave 3): before, leave/rejoin
	-- re-rolled it, so players could reroll until it sat on their next face.
	inst.richNode = (saved and saved.richNode) or rng:NextInteger(1, #inst.nodes)
	local rich = inst.nodes[inst.richNode]
	if rich and not rich.cleared then
		setOff(originX, 0)
		cyl(inst.folder, "RichVeinRing", 0.3, 9.5, rich.pos.X - originX, 0.55, rich.pos.Z, rgb(245, 205, 90), Enum.Material.Neon, { shadow = false })
		setOff(0, 0)
	end
	setCartLoadVisual(inst.cart, def.ore, inst.cart.load, CART_CAP[d.up.cart])
	-- loose chunks from save respawn by the cart stop
	local loose = saved and (saved.loose or 0) or 0
	for _ = 1, loose do
		spawnLooseChunk(inst, Vector3.new(inst.cart.x + 6, 1, inst.cart.z))
	end
	inst.looseCount = loose
	table.insert(activeInstances, inst)
	print(string.format("SITESTATS job=%s tier=%s nodes=%d parts=%d slot=%d",
		def.id, def.tier, #inst.nodes, partCount - inst.partsBefore, slot))
	return inst
end

local function teardownInstance(inst)
	if inst.cart and inst.cart.rider then CONFIG.cartRideExit(inst.cart.rider, false, true) end
	if inst.cart and inst.cart.passenger then CONFIG.cartRideExit(inst.cart.passenger, false, true) end
	for i = #npcs, 1, -1 do if npcs[i].owner == inst then table.remove(npcs, i) end end
	for i = #drips, 1, -1 do if drips[i].owner == inst then table.remove(drips, i) end end
	for i = #activeInstances, 1, -1 do
		if activeInstances[i] == inst then table.remove(activeInstances, i) end
	end
	slotTaken[inst.slot] = nil
	inst.folder:Destroy()
end

local function remoteGate(player, key, interval)
	local d = playerData[player]; if not d then return false end
	d.lastRemote = d.lastRemote or {}
	local now = tick()
	if now - (d.lastRemote[key] or -9) < interval then
		if now - (d.lastRemote[key .. "Toast"] or -9) > 2.5 then
			d.lastRemote[key .. "Toast"] = now
			toast(player, "Easy - one click at a time.")
		end
		return false
	end
	d.lastRemote[key] = now
	return true
end
local function toastThrottled(player, key, msg)
	local d = playerData[player]; if not d then return end
	d.lastRemote = d.lastRemote or {}
	local now = tick()
	if now - (d.lastRemote[key] or -9) > 2.5 then d.lastRemote[key] = now; toast(player, msg) end
end
local function npcSay(n, text, dur)
	if not n or n.role == "capped" then return end
	n.sayText = text; n.sayAt = 0; n.sayUntil = tick() + (dur or 3.4)
end
local FOREMAN_LINES = {
	early = { "Fresh face! Hold, release in the gold.", "Cracks glow where the rock is weak." },
	mid = { "Half the chamber's yours already.", "Cart's hungry. Keep the chunks coming." },
	late = { "Nearly mined out - don't get sloppy.", "Assayer's going to smile at this haul." },
	perfect = { "Clean crack! That's the spot.", "PERFECT. Rock never stood a chance." },
	combo = { "Combo's climbing - damage too!", "Steady hands. Keep that streak alive." },
	warning = { "Roof's talking - MOVE!", "Dust means run. Out of the ring!" },
	milestone = { "Look at that progress!", "Chamber's giving it up. Keep swinging!" },
	cart = { "Cart away! Assayer pays on arrival.", "That's a payday rolling down the rails." },
	rich = { "Rich vein! Bonus chunks in that face!", "Knew that wall was hiding something." },
}
local function foremanSay(inst, band)
	if not inst then return end
	local pct = instancePct(inst)
	if band == "progress" then band = pct < 35 and "early" or pct < 75 and "mid" or "late" end
	local lines = FOREMAN_LINES[band]
	if not lines then return end
	for _, n in ipairs(npcs) do
		if n.owner == inst then npcSay(n, lines[1 + (math.floor(tick()) + (n.variant or 0)) % #lines]) return end
	end
end
local HUB_LINES = {
	"Contracts are in TAKE A JOB. Coal Creek's the starter.",
	"Bunkhouse is open if you need a breather.",
	"Assayer prices swing daily - check before you sell.",
	"Shore the red-ring zones or the roof decides for you.",
	"Perfect hits build combo. Glances kill it.",
}
local function npcReact(inst, kind, dur, lineBand)
	local now = tick()
	local idx = 0
	for _, n in ipairs(npcs) do
		if (inst and n.owner == inst) or (not inst and not n.owner and not n.walk) then
			idx += 1
			n.reaction = kind
			n.reactAt = now + (idx - 1) * 0.22 -- stagger, not a chorus line
			n.reactionUntil = n.reactAt + (dur or 2.2)
			if inst then
				if lineBand then foremanSay(inst, lineBand) end
				return
			elseif kind == "cheer" then
				npcSay(n, HUB_LINES[1 + (idx + math.floor(now)) % #HUB_LINES], 3.2)
			end
		end
	end
end

-- wave 4: cave concurrency cap + FIFO queue. QUICK quarries never capped;
-- taking QUICK (or LEAVE) cancels a queued cave request.
local startJob -- fwd
local function removeFromBigQueue(player)
	for i = #bigQueue, 1, -1 do if bigQueue[i].player == player then table.remove(bigQueue, i); return true end end
	return false
end
local function promoteBigQueue()
	while bigSiteCount() < CONFIG.MaxConcurrentBigSites and #bigQueue > 0 do
		local q = table.remove(bigQueue, 1)
		local d = playerData[q.player]
		local def = jobDef(q.jobId)
		if d and def and not d.instance and d.level >= def.level and CONFIG.EnabledTiers[def.tier] then
			toast(q.player, "A cave crew slot opened - " .. def.name .. " is yours. Heading underground!")
			if startJob(q.player, def) then
				for i, w in ipairs(bigQueue) do
					toast(w.player, string.format("Cave queue: you are #%d of %d waiting.", i, #bigQueue))
				end
				return
			end
		end
	end
end
startJob = function(player, def)
	local d = playerData[player]
	if not d or d.instance then return false end
	local inst = buildInstance(player, def)
	if not inst then toast(player, "All mine slots are busy. Try again in a minute.") return false end
	d.instance = inst
	d.location = "site"
	d.combo = 0
	teleport(player, inst.spawnWorld)
	local saved = d.savedJobs[def.id]
	if saved then
		toast(player, string.format("Resuming %s at %.1f%% mined - backpack %d, cart %d, loose %d. LEAVE saves, FINISH at %d%%.",
			def.name, instancePct(inst), inst.backpack, inst.cart.load, inst.looseCount, CONFIG.FinishMinPct))
	else
		toast(player, string.format("%s: aim at glowing cracks, HOLD to charge, release in the gold zone!", def.name))
		if markSeen(player, "firstJob") then
			toast(player, "First contract: clear faces, click chunks into your backpack, click the cart to load + send it.")
		end
	end
	broadcastState(player)
	return true
end
local function takeJob(player, jobId)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart first.") return end
	if not remoteGate(player, "take", 0.8) then return end
	local d = playerData[player]
	local def = jobDef(jobId)
	if not d then return end
	if not def then toast(player, "That contract does not exist - pick one in TAKE A JOB.") return end
	if d.instance then toast(player, "Finish or leave your current contract first.") return end
	if not CONFIG.EnabledTiers[def.tier] then toast(player, "That contract tier is closed.") return end
	if d.level < def.level then
		toast(player, string.format("%s needs level %d (you are %d).", def.name, def.level, d.level))
		return
	end
	if def.tier == "big" and bigSiteCount() >= CONFIG.MaxConcurrentBigSites then
		local pos = queuePosOf(player)
		if pos then
			bigQueue[pos].jobId = def.id
			toast(player, string.format("Cave crews are full (%d/%d). You are #%d in queue for %s - QUICK quarries are open now (taking one leaves the queue), LEAVE cancels.",
				CONFIG.MaxConcurrentBigSites, CONFIG.MaxConcurrentBigSites, pos, def.name))
		elseif #bigQueue >= CONFIG.MaxBigQueue then
			toast(player, "Cave crews and the queue are full right now - run a QUICK quarry and try the caves again shortly.")
		else
			table.insert(bigQueue, { player = player, jobId = def.id })
			toast(player, string.format("Cave crews are full (%d/%d) - queued #%d for %s. You will head underground automatically when a crew finishes. QUICK quarries are open now (taking one leaves the queue).",
				CONFIG.MaxConcurrentBigSites, CONFIG.MaxConcurrentBigSites, #bigQueue, def.name))
		end
		broadcastState(player)
		return
	end
	if def.tier == "quick" and removeFromBigQueue(player) then
		toast(player, "Left the cave queue - QUICK quarry it is.")
	end
	startJob(player, def)
end

-- Round 6 co-op leave: partner detaches (site stays, NO duplicate
-- resume copy written); owner leaving with a partner PROMOTES the
-- partner (snapshot transfers to them, leaver's copy cleared).
-- Solo leave is the original path. Returns true if site torn down.
local function coopDetach(player, silent)
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then return false end
	if d.ridingCart then CONFIG.cartRideExit(player, false, true) end
	local members = CONFIG.coopMemberList(inst)
	if #members <= 1 then return false end -- solo: caller does teardown path
	if inst.owner == player then
		local partner = nil
		for _, m in ipairs(members) do if m ~= player then partner = m break end end
		if CONFIG.flushCrewCarry then CONFIG.flushCrewCarry(player, "loose") end -- carry stays on site for partner
		snapshotProgress(player) -- writes owner's savedJobs[def]
		local pd = playerData[partner]
		pd.savedJobs[inst.def.id] = d.savedJobs[inst.def.id]
		d.savedJobs[inst.def.id] = nil -- leaver keeps no duplicate copy
		inst.owner = partner
		inst.members[player] = nil
		d.instance, d.location, d.combo = nil, "hub", 0
		teleport(player, CONFIG.HubSpawn)
		savePlayer(player, true); savePlayer(partner, true)
		toast(partner, player.Name .. " left -- you own this contract now. Progress is saved under you; finish pays you.")
		if not silent then toast(player, "Crew contract handed to " .. partner.Name .. ". Your copy is cleared so it cannot double-resume.") end
		broadcastState(player); broadcastState(partner)
	else
		inst.members[player] = nil
		d.instance, d.location, d.combo = nil, "hub", 0
		teleport(player, CONFIG.HubSpawn)
		savePlayer(player, true)
		CONFIG.coopToast(inst, player.Name .. " left the crew. Site and progress stay with the owner.")
		if not silent then toast(player, "Left the crew. The shared site stays with its owner (no duplicate save).") end
		broadcastState(player); CONFIG.coopBroadcast(inst)
	end
	return true
end
CONFIG.coopDetach = coopDetach

leaveJobFn = function(player, silent)
	local d = playerData[player]
	if not d then return end
	if d.ridingCart and not silent then
		toast(player, "Exit the cart first (hold E / EXIT), then head back to town.")
		return
	end
	if not d.instance then
		if removeFromBigQueue(player) then
			if not silent then toast(player, "Left the cave queue. Pick any contract in TAKE A JOB.") end
			broadcastState(player)
		elseif not silent then toast(player, "You are already in town.") end
		return
	end
	if coopDetach(player, silent) then return end -- crew site stays up
	local wasBig = d.instance.def.tier == "big"
	snapshotProgress(player)
	teardownInstance(d.instance)
	d.instance = nil
	d.location = "hub"
	d.combo = 0
	teleport(player, CONFIG.HubSpawn)
	savePlayer(player, true)
	if not silent then toast(player, "Progress saved. The face will wait for you.") end
	broadcastState(player)
	if wasBig then promoteBigQueue() end
end

local function finishJob(player)
	local rd = playerData[player]
	if rd and rd.ridingCart then toast(player, "Exit the cart first (hold E / EXIT), then finish.") return end
	if not remoteGate(player, "finish", 0.8) then return end
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract in TAKE A JOB first.") return end
	if inst.finished then toast(player, "That contract is already settled.") return end
	if inst.owner ~= player then
		toast(player, "Only the contract owner (" .. inst.owner.Name .. ") can finish. Ask them to hit FINISH.")
		return
	end
	local pct = instancePct(inst)
	if pct < CONFIG.FinishMinPct then
		toast(player, string.format("Contract needs %d%% mined -- you are at %.1f%%.",
			CONFIG.FinishMinPct, pct))
		return
	end
	inst.finished = true -- settled exactly once, even under spam/leave races
	local bonus = zonePct(inst, inst.bonusZone) >= CONFIG.BonusZonePct
	local contractPay = math.floor(inst.def.pay * pct / 100 * (bonus and CONFIG.BonusPayMult or 1)
		* CONFIG.prestigeMult(d))
	local tip = pct >= 95 and math.floor(inst.def.pay * 0.12) or 0
	local crewCarry = CONFIG.flushCrewCarry and CONFIG.flushCrewCarry(player, "pay") or 0 -- CART crew hands pay too
	local oreUnits = inst.backpack + inst.cart.load + (inst.cartInFlight or 0) + crewCarry
	inst.cartInFlight = 0 -- settled here; the rolling cart must not pay again
	local orePay = oreUnits * orePrices()[inst.def.ore]
	local total = contractPay + tip + orePay
	local members = CONFIG.coopMemberList(inst)
	local name, wasBig = inst.def.name, inst.def.tier == "big"
	-- crew wages: only crew who worked this contract, capped at 35%
	-- of the owner's share (owner = finisher; coopPay remainder rule)
	local share = math.floor(total / math.max(1, #members))
	local ownerShare = total - share * math.max(0, #members - 1)
	local wageDue, wageNames = CONFIG.crewWageDue(inst, ownerShare)
	CONFIG.coopPay(inst, total, oreUnits, name .. " complete")
	if wageDue > 0 then d.coins -= wageDue end
	for _, m in ipairs(members) do
		local md0 = playerData[m]
		if md0 then md0.contractsDone = (md0.contractsDone or 0) + 1 end
		addXp(m, 30 + pct * 0.5)
		maybeAchievementToast(m)
	end
	d.savedJobs[inst.def.id] = nil
	teardownInstance(inst)
	for _, m in ipairs(members) do
		local md = playerData[m]
		if md then
			md.instance, md.location, md.combo = nil, "hub", 0
			teleport(m, CONFIG.HubSpawn)
			savePlayer(m, true)
			toast(m, string.format("%s complete at %.1f%%! Contract %d%s%s + ore %d = %d coins%s%s.",
				name, pct, contractPay, bonus and " (foreman bonus)" or "",
				tip > 0 and (" + tip " .. tip) or "", orePay, total,
				#members > 1 and " (crew split)" or "",
				(m == player and wageDue > 0) and string.format(
					" Crew wages -%d (%s)", wageDue, table.concat(wageNames, ", ")) or ""))
			broadcastState(m)
		end
	end
	if markSeen(player, "firstFinish") then
		toast(player, "Coins banked! OUTFITTERS (hold E at Pick & Pack): Steel Pick + bigger backpack are the first buys.")
	else
		toast(player, "Coins banked! OUTFITTERS (hold E at Pick & Pack) has gear and Gilded Pick Trim.")
	end
	npcReact(nil, "cheer", 3)
	R.SwingFX:FireAllClients(player, CONFIG.HubSpawn, "finish", "gold", 0)
	if wasBig then promoteBigQueue() end
end

---------------------------------------------------------------- ACTIONS
-- workerId set = crew chop: same real node/chunks, worked credit to
-- that worker, owner toasts throttled (no per-crack spam)
local function damageNode(player, inst, node, weakIdx, damage, quality, workerId)
	local d = playerData[player]
	local weak = node.weak[weakIdx]
	if not weak or node.cleared then return end
	if weak.hp <= 0 then -- chipping through a broken crack: weak spill
		for _, w in ipairs(node.weak) do
			if w.hp > 0 then weak = w damage *= 0.35 break end
		end
		if not workerId then toastThrottled(player, "spill", "That crack is already broken - hits spill to the next crack at 35%. Aim at a glowing crack!") end -- sweepA: spill was silent
	end
	weak.hp -= damage
	node.hp = 0
	for _, w in ipairs(node.weak) do node.hp += math.max(0, w.hp) end
	local wasCleared = node.cleared
	applyNodeVisual(node)
	R.SwingFX:FireAllClients(player, weak.pos, quality, inst.def.ore,
		playerData[player] and playerData[player].combo or 0)
	if weak.hp <= 0 and not weak.announced then
		weak.announced = true
		if not workerId then
			toast(player, quality == "perfect" and "PERFECT! A chunk cracks clean off!"
				or "Crack broken through!")
		end
		-- debris chunks spill even before the whole face falls
		if node.hp > 0 and rng:NextNumber() < 0.8 then
			spawnLooseChunk(inst, node.pos)
			if not workerId then
				toast(player, "An ore chunk spilled out -- click it to pick it up.")
			end
		end
	end
	if node.hp <= 0 and not wasCleared then
		if workerId then
			inst.workerWorked = inst.workerWorked or {}
			inst.workerWorked[workerId] = (inst.workerWorked[workerId] or 0) + 1
		end
		addXp(player, 6)
		CONFIG.contractProgress(player, "faces", 1)
		if quality == "perfect" then npcReact(inst, "cheer", 2.4, "perfect") end
		local pctNow = instancePct(inst)
		for _, m in ipairs({ 25, 50, 75 }) do
			if pctNow >= m and not inst["milestone" .. m] then
				inst["milestone" .. m] = true
				CONFIG.coopToast(inst, m .. "% mined - " .. (m == 75 and "finish unlocks at " .. CONFIG.FinishMinPct .. "%!" or "keep swinging!"))
				npcReact(inst, "cheer", 2.6, "milestone")
			end
		end
		if not inst.bonusAnnounced and zonePct(inst, inst.bonusZone) >= CONFIG.BonusZonePct then
			inst.bonusAnnounced = true
			CONFIG.coopToast(inst, "FOREMAN BONUS MET - zone " .. inst.bonusZone .. " is " ..
				CONFIG.BonusZonePct .. "%+ mined. +15% contract pay locked in!")
			npcReact(inst, "cheer", 3, "milestone")
			local bc = inst.zoneCenters[inst.bonusZone]
			if bc then R.SwingFX:FireAllClients(player,
				Vector3.new(bc.x + inst.originX, 8, bc.z + inst.originZ), "perfect", inst.def.ore, d.combo) end
		end
		local richBonus = (inst.richNode == node.id) and 2 or 0
		if richBonus > 0 then toast(player, "RICH VEIN! That face pays +" .. richBonus .. " bonus chunks."); foremanSay(inst, "rich") end
		for _ = 1, inst.def.yield + richBonus do spawnLooseChunk(inst, node.pos) end
		if workerId and CONFIG.WorkerDefs[workerId] then
			toastThrottled(player, "crewFace", string.format(
				"%s cleared a face! %d %s chunks on the ground. Mined %.1f%%.",
				CONFIG.WorkerDefs[workerId].name, inst.def.yield,
				ORES[inst.def.ore].name, instancePct(inst)))
		else
			toast(player, string.format("Face cleared! %d %s chunks on the ground. Mined %.1f%%.",
				inst.def.yield, ORES[inst.def.ore].name, instancePct(inst)))
		end
		snapshotProgress(player)
		savePlayer(inst.owner)
		CONFIG.coopBroadcast(inst)
	end
end

-- Round 4: NaN/inf/fractional indices throw on table lookup
-- (nodes[NaN]) or silently miss; require finite integers at remotes.
local function finiteIndex(v)
	return type(v) == "number" and v == v and math.abs(v) < 1e6 and v == math.floor(v)
end
local function onSwing(player, nodeId, weakIdx, power, aim)
	local d = playerData[player]
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart to swing your pick.") return end
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first - TAKE A JOB (top-left).") return end
	if not finiteIndex(nodeId) or not finiteIndex(weakIdx) then toast(player, "Aim at a glowing crack, hold Left Mouse, release in the gold.") return end
	if tick() - d.lastSwing < CONFIG.SwingCooldown then
		if tick() - (d.lastSwingToast or 0) > 2.5 then d.lastSwingToast = tick(); toast(player, "Pick is still swinging - release in the gold, then swing again.") end
		return end
	local node = inst.nodes[nodeId]
	if not node or node.cleared or not node.weak[weakIdx] then
		toast(player, "That face is already cleared - find a glowing crack.")
		return
	end
	local root = hrp(player)
	if not root or (root.Position - node.pos).Magnitude > CONFIG.ReachStuds + 6 then
		toast(player, "Too far from the face - walk closer, then hold Left Mouse on a glowing crack.")
		return
	end
	d.lastSwing = tick()
	power = tonumber(power) or 0; aim = tonumber(aim) or 0
	if power ~= power or power == math.huge then power = 0 end -- NaN would poison node hp
	if aim ~= aim or aim == math.huge then aim = 0 end
	power = math.clamp(power, 0, 1)
	aim = math.clamp(aim, 0, 1)
	local quality, mult
	if power >= CONFIG.SweetLo and power <= CONFIG.SweetHi and aim >= 0.62 then
		quality, mult = "perfect", CONFIG.PerfectMult
		if markSeen(player, "firstPerfect") then
			toast(player, "PERFECT release! Perfects stack combo damage - a glance breaks the streak.")
		end
		d.combo += 1
		d.perfects = (d.perfects or 0) + 1
		maybeAchievementToast(player)
		CONFIG.contractProgress(player, "perfect", 1)
		-- Round 4 late game: lifetime perfect milestones (persisted now)
		local perfBonus = ({ [25] = 300, [100] = 1000, [250] = 2500,
			[500] = 6000, [1000] = 15000 })[d.perfects]
		if perfBonus then
			d.coins += perfBonus
			toast(player, string.format("PERFECT MILESTONE: %d lifetime perfects! +%d bonus coins.", d.perfects, perfBonus))
			savePlayer(player, true)
		end
		if d.combo == 5 or d.combo == 10 or d.combo == 20 then
			toast(player, "COMBO x" .. d.combo .. " - perfect streak, damage is climbing!")
			if d.combo >= 10 then foremanSay(inst, "combo") end
		elseif d.combo == 15 then
			addXp(player, 10); toast(player, "COMBO x15 - bonus XP. The foreman is watching.")
		elseif d.combo == 3 then
			toast(player, "Combo x3 - perfects stack damage. A glance breaks it.")
		end
		addXp(player, 0.4)
		inst.perfectsInZone[node.zone] = (inst.perfectsInZone[node.zone] or 0) + 1
	elseif power >= CONFIG.GoodLo and power <= CONFIG.GoodHi and aim >= 0.3 then
		quality, mult = "good", CONFIG.GoodMult
	else
		quality, mult = "glance", CONFIG.GlanceMult
		d.combo = 0
	end
	local comboMult = 1 + math.min(d.combo, 12) * 0.04
	local aimMult = 0.55 + aim * 0.65
	local damage = CONFIG.BaseDamage * PICK_MULT[d.up.pick] * mult * aimMult * comboMult
	damageNode(player, inst, node, weakIdx, damage, quality)
	CONFIG.coopBroadcast(inst)
end

local function onDrill(player, nodeId, weakIdx)
	local d = playerData[player]
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart to drill.") return end
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first.") return end
	if not d.up.drill then toast(player, "No drill yet - the pickaxe timing game is your tool (drill is at the outfitters).") return end
	if not finiteIndex(nodeId) or not finiteIndex(weakIdx) then toast(player, "Hold Left Mouse on a glowing crack to drill.") return end
	if tick() - d.lastDrill < CONFIG.DrillTickInterval then return end
	if tick() < d.drillLockUntil then
		toastThrottled(player, "drillLock", "Drill overheated! Let it cool.")
		return
	end
	local node = inst.nodes[nodeId]
	if not node or node.cleared or not node.weak[weakIdx] then
		toast(player, "That face is already cleared - drill a glowing crack.")
		return
	end
	local root = hrp(player)
	if not root or (root.Position - node.pos).Magnitude > CONFIG.ReachStuds + 6 then
		toast(player, "Too far to drill - walk closer to the face.")
		return
	end
	d.lastDrill = tick()
	d.drillHeat += 9
	if d.drillHeat >= 100 then
		d.drillHeat = 0
		d.drillLockUntil = tick() + 3.5
		toast(player, "Drill overheated! Cooling down...")
	end
	d.combo = 0
	damageNode(player, inst, node, weakIdx, 0.62 * PICK_MULT[d.up.pick], "drill")
	CONFIG.coopBroadcast(inst)
end

function pickupOre(player, chunkId)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart to pick up chunks.") return end
	-- no spam gate: pickup validates chunk/distance/cap; fast legit clicks must land
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first.") return end
	if not finiteIndex(chunkId) then toast(player, "Click directly on an ore chunk to pick it up.") return end
	local chunk = inst.chunks[chunkId]
	if not chunk then toast(player, "That chunk is already picked up.") return end
	local root = hrp(player)
	if not root or (root.Position - chunk.pos).Magnitude > 20 then
		toast(player, "Too far from that chunk - walk closer, then click it.")
		return
	end
	local packCap = PACK_CAP[(playerData[inst.owner] or d).up.pack]
	if inst.backpack >= packCap then
		toastThrottled(player, "packFull", "Crew backpack full (" .. packCap .. ") -- load the cart!")
		return
	end
	inst.chunks[chunkId] = nil
	inst.looseCount -= 1
	inst.backpack += 1
	if markSeen(player, "firstChunk") then
		toast(player, "Chunk in the backpack! Click the rail cart to load it, click again when full to send it.")
	end
	R.SwingFX:FireAllClients(player, chunk.pos, "pickup", inst.def.ore)
	if inst.backpack >= packCap then toast(player, "Backpack full - click the cart to load it!") end
	chunk.model:Destroy()
	CONFIG.coopBroadcast(inst)
end

function depositOre(player)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart to load ore.") return end
	if not remoteGate(player, "deposit", 0.25) then return end
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first.") return end
	local root = hrp(player)
	if not root then toast(player, "No character yet - wait a second.") return end
	local cartPos = Vector3.new(inst.cart.x, 3, inst.cart.z)
	if (root.Position - cartPos).Magnitude > 18 then
		toast(player, "Get to the cart to load it.")
		return
	end
	if inst.cart.state ~= "idle" then toastThrottled(player, "cartRolling", "Cart is on the rails -- wait for it.") return end
	if inst.backpack <= 0 then toast(player, "Backpack is empty. Mine a face first.") return end
	local cartCap = CART_CAP[(playerData[inst.owner] or d).up.cart]
	local room = cartCap - inst.cart.load
	if room <= 0 then toast(player, "Cart is full -- click the cart again (or SEND CART) to send it to the tipple.") return end
	local moved = math.min(room, inst.backpack)
	inst.backpack -= moved
	inst.cart.load += moved
	setCartLoadVisual(inst.cart, inst.def.ore, inst.cart.load, cartCap)
	toast(player, string.format("Loaded %d chunks. Cart %d/%d.", moved, inst.cart.load, cartCap))
	snapshotProgress(player)
	CONFIG.coopBroadcast(inst)
end

local function animateCart(inst, tx, tz, done)
	local cart = inst.cart
	local sx, sz = cart.x, cart.z
	local dist = math.sqrt((tx - sx) ^ 2 + (tz - sz) ^ 2)
	local steps = math.max(6, math.floor(dist / 2.6))
	task.spawn(function()
		for i = 1, steps do
			if not inst.folder.Parent then return end
			local t = i / steps
			local ease = t * t * (3 - 2 * t)
			moveCart(cart, sx + (tx - sx) * ease, sz + (tz - sz) * ease)
			task.wait(0.055)
		end
		if done then done() end
	end)
end

function sendCart(player)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Cart is load/send only -- load it, then SEND CART to the tipple.") return end
	if not remoteGate(player, "send", 0.6) then return end
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first.") return end
	local cart = inst.cart
	if cart.passenger then cart.passenger = nil end -- Jan 1: no passengers, never block send
	if cart.state ~= "idle" then toastThrottled(player, "cartRolling", "Cart is already rolling.") return end
	if cart.load <= 0 then toast(player, "Cart is empty -- load some ore first.") return end
	local root = hrp(player)
	if root and (root.Position - Vector3.new(cart.x, 3, cart.z)).Magnitude > 22 then
		toast(player, "Stand by the cart to send it.")
		return
	end
	cart.state = "toTipple"
	local load, ore = cart.load, inst.def.ore
	-- wave 3: zero the load at send and track it as in-flight. Finish
	-- pays in-flight ore and clears it; arrival pays only if still
	-- in-flight. One load, one payment, whichever path ends the job.
	cart.load = 0
	inst.cartInFlight = load
	setCartLoadVisual(cart, ore, 0, CART_CAP[(playerData[inst.owner] or d).up.cart])
	local backX, backZ = cart.x, cart.z
	markSeen(player, "firstCart")
	toast(player, "Cart rolling to the tipple...")
	broadcastState(player)
	animateCart(inst, inst.tipplePos.x + inst.originX, inst.tipplePos.z, function()
		if (inst.cartInFlight or 0) <= 0 then return end -- already settled at finish
		inst.cartInFlight = 0
		local pay = load * orePrices()[ore]
		setCartLoadVisual(cart, ore, 0, CART_CAP[(playerData[inst.owner] or d).up.cart])
		npcReact(inst, "cheer", 2.2, "cart")
		CONFIG.coopToast(inst, string.format("Assayer paid %d coins for %d %s chunks (%d each).",
			pay, load, ORES[ore].name, orePrices()[ore]))
		CONFIG.coopPay(inst, pay, load, "Tipple")
		cart.state = "returning"
		CONFIG.coopBroadcast(inst)
		animateCart(inst, backX, backZ, function()
			cart.state = "idle"
			cart.idleSince = tick()
			snapshotProgress(inst.owner)
			savePlayer(inst.owner)
			CONFIG.coopBroadcast(inst)
		end)
	end)
end

function callCart(player, stopIdx)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart first -- you are already on it.") return end
	if not remoteGate(player, "call", 0.6) then return end
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first.") return end
	if not finiteIndex(stopIdx) or not inst.stops[stopIdx] then toast(player, "That cart stop does not exist.") return end
	local stop = inst.stops[stopIdx]
	local root = hrp(player)
	if root and (root.Position - Vector3.new(stop.x + inst.originX, 3, stop.z)).Magnitude > 24 then
		toast(player, "Stand at cart stop " .. stopIdx .. " to call the cart there.") return end
	if inst.cart.passenger then toast(player, "Passenger aboard -- they exit first, then call the cart.") return end
	if inst.cart.state ~= "idle" then toastThrottled(player, "cartRolling", "Cart is rolling -- wait for it.") return end
	inst.cart.state = "called"
	inst.cart.stopIdx = stopIdx
	broadcastState(player)
	animateCart(inst, stop.x + inst.originX, stop.z, function()
		inst.cart.state = "idle"
		inst.cart.idleSince = tick()
		CONFIG.coopToast(inst, "Cart arrived at stop " .. stopIdx .. ".")
		CONFIG.coopBroadcast(inst)
	end)
end

---------------------------------------------------------------- CREW RUNTIME (real server crew, Snow/PW pattern)
-- Server-owned rigs for every hired worker (scoped IIFE: chunk
-- local-register budget). Hub: PLAZA/SHOP stations or formation by
-- the owner. On the owner's contract FACE crew walk to their own
-- uncleared face and visibly chop it (real damageNode: chunks spill,
-- percent/saved progress move), CART crew bend-lift loose chunks
-- and really load the cart (load/send stays the player's click).
-- They rest when stamina runs out, FACE crew stop at 92% mined so
-- the player lands the finish/tip, and only work while the owner
-- is on site. Wages settle at finish (see CONFIG.crewWageDue).
;(function()
	-- Crew D tune (sim vs duration_sim player model): at 1/0.7/0.45
	-- the default crew mined 49.2% of a QUICK coal contract alone in
	-- 120s headless and an all-FACE best trio ~68% (~102% of player
	-- mining dps) -- crew replaced the player. x0.65: default ~32%,
	-- best trio ~44% (~66% of player dps, Car-crew parity), wage
	-- still finish-only capped 35%.
	local ROLE_EFF = { Miner = 0.65, Sorter = 0.46, Hauler = 0.29 } -- chop
	local CARRY_CAP = { Hauler = 3, Sorter = 2, Miner = 1 }
	local COAT = { rgb(64, 150, 220), rgb(240, 170, 60), rgb(120, 200, 120),
		rgb(220, 110, 160), rgb(150, 120, 230), rgb(90, 200, 200) }
	local live = {} -- player -> { [id] = worker }
	local function buildModel(player, entry)
		local def = CONFIG.WorkerDefs[entry.id]
		local g = Instance.new("Model")
		g.Name = "Crew_" .. tostring(player.UserId) .. "_" .. def.id
		g.Parent = worldRoot
		local col, skin, pants = COAT[def.id], rgb(240, 200, 160), rgb(70, 62, 54)
		local parts = {}
		local function wp(name, sx, sy, sz, ox, oy, oz, c, shape, mat)
			local p = Instance.new("Part"); p.Name = name
			p.Size = Vector3.new(sx, sy, sz); p.Color = c
			if shape then p.Shape = shape end
			p.Material = mat or Enum.Material.Fabric
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false; p.Parent = g
			p:SetAttribute("ox", ox); p:SetAttribute("oy", oy); p:SetAttribute("oz", oz)
			parts[name] = p; return p
		end
		wp("LegL", 0.64, 0.9, 0.72, -0.42, 1.35, 0, pants) -- sweepA thigh
		wp("LegR", 0.64, 0.9, 0.72, 0.42, 1.35, 0, pants)
		wp("ShinL", 0.52, 0.85, 0.6, -0.42, 0.52, 0, pants)
		wp("ShinR", 0.52, 0.85, 0.6, 0.42, 0.52, 0, pants)
		wp("BootL", 0.72, 0.42, 1.15, -0.42, 0.21, -0.18, rgb(62, 44, 30), nil, Enum.Material.Leather)
		wp("BootR", 0.72, 0.42, 1.15, 0.42, 0.21, -0.18, rgb(62, 44, 30), nil, Enum.Material.Leather)
		wp("Torso", 1.7, 1.9, 0.95, 0, 2.75, 0, col)
		wp("Belt", 1.78, 0.4, 1.02, 0, 1.95, 0, rgb(70, 50, 32), nil, Enum.Material.Leather)
		wp("VestL", 0.55, 1.7, 0.16, -0.52, 2.85, -0.52, rgb(96, 74, 52), nil, Enum.Material.Leather)
		wp("VestR", 0.55, 1.7, 0.16, 0.52, 2.85, -0.52, rgb(96, 74, 52), nil, Enum.Material.Leather)
		wp("ArmL", 0.57, 0.9, 0.57, -1.15, 3.1, 0, col) -- sweepA upper arm
		wp("ArmR", 0.57, 0.9, 0.57, 1.15, 3.1, 0, col)
		wp("ForearmL", 0.46, 0.85, 0.46, -1.15, 2.25, -0.1, skin, nil, Enum.Material.SmoothPlastic)
		wp("ForearmR", 0.46, 0.85, 0.46, 1.15, 2.25, -0.1, skin, nil, Enum.Material.SmoothPlastic)
		wp("HandL", 0.52, 0.52, 0.52, -1.15, 1.72, 0, skin, Enum.PartType.Ball, Enum.Material.SmoothPlastic)
		wp("HandR", 0.52, 0.52, 0.52, 1.15, 1.72, 0, skin, Enum.PartType.Ball, Enum.Material.SmoothPlastic)
		wp("Head", 1.05, 1.05, 1.0, 0, 4.25, 0, skin, nil, Enum.Material.SmoothPlastic)
		wp("Beard", 0.9, 0.65, 0.3, 0, 3.92, -0.5, rgb(96, 70, 48))
		wp("HatBrim", 1.85, 0.2, 1.85, 0, 4.82, 0, rgb(245, 196, 84), Enum.PartType.Cylinder)
		wp("HatDome", 1.25, 0.75, 1.25, 0, 5.12, 0, rgb(245, 196, 84), Enum.PartType.Ball)
		wp("HatLamp", 0.42, 0.42, 0.3, 0, 4.95, -0.68, rgb(255, 220, 150), nil, Enum.Material.Neon)
		wp("PickHandle", 0.2, 3.1, 0.2, 1.3, 2.6, -1.0, rgb(140, 100, 62), Enum.PartType.Cylinder, Enum.Material.Wood)
		wp("PickHead", 2.0, 0.32, 0.32, 1.3, 4.05, -1.0, rgb(150, 155, 165), nil, Enum.Material.Metal)
		wp("OreChunk", 0.85, 0.7, 0.85, -0.8, 1.6, -1.1, rgb(242, 196, 64), Enum.PartType.Ball, Enum.Material.Metal)
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(200, 30); bb.StudsOffset = Vector3.new(0, 2.6, 0)
		bb.MaxDistance = 30 -- dialogue-overlap: near-only, single-line plate; bb.Parent = parts.Head
		local tag = Instance.new("TextLabel")
		tag.Size = UDim2.fromScale(1, 1); tag.BackgroundColor3 = rgb(24, 40, 28)
		tag.BackgroundTransparency = 0.15; tag.Font = Enum.Font.GothamBlack
		tag.TextSize = 15; tag.TextColor3 = rgb(255, 255, 255)
		tag.TextStrokeTransparency = 0.4; tag.Parent = bb
		local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = tag
		return { def = def, entry = entry, model = g, parts = parts, tag = tag,
			pos = nil, carry = 0, targetNodeId = nil, targetChunkId = nil,
			nextCycle = 0, workUntil = 0, restUntil = 0, phase = def.id * 1.37 }
	end
	local function syncCrew(player)
		local d = playerData[player]
		live[player] = live[player] or {}
		local want = {}
		if d then for _, e in ipairs(CONFIG.cleanCrew(d.crew)) do want[e.id] = e end end
		for id, w in pairs(live[player]) do
			if not want[id] then w.model:Destroy(); live[player][id] = nil end
		end
		for id, e in pairs(want) do
			local w = live[player][id]
			if not w then w = buildModel(player, e); live[player][id] = w end
			w.entry = e
		end
	end
	-- Crew D carry truth: chunks in a CART worker's hands are real ore.
	-- Counted in saves (snapshot loose), paid at finish, dropped loose
	-- on fire / owner handover -- never silently deleted with the rig.
	function CONFIG.crewCarryCount(player)
		local n = 0
		for _, w in pairs(live[player] or {}) do n += w.carry or 0 end
		return n
	end
	function CONFIG.flushCrewCarry(player, mode, onlyId)
		local d = playerData[player]
		local inst = d and d.instance
		local n = 0
		for id, w in pairs(live[player] or {}) do
			if (not onlyId or id == onlyId) and (w.carry or 0) > 0 then
				n += w.carry
				if mode == "pay" and inst then
					inst.workerWorked = inst.workerWorked or {}
					inst.workerWorked[id] = (inst.workerWorked[id] or 0) + w.carry
				elseif mode == "loose" and inst and inst.folder.Parent then
					for _ = 1, w.carry do
						spawnLooseChunk(inst, w.pos or Vector3.new(inst.cart.x + 6, 1, inst.cart.z))
					end
				end
				w.carry = 0
			end
		end
		return n
	end
	R.WorkerAction.OnServerEvent:Connect(function(player, action, id)
		local d = playerData[player]
		if not d or type(action) ~= "string" then return end
		if tick() - (d.lastWorkerAction or 0) < 0.3 then return end
		d.lastWorkerAction = tick()
		if not finiteIndex(id) then return end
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
			local station = CONFIG.workerDefaultStation(def)
			d.crew[#d.crew + 1] = { id = id, station = station }
			toast(player, string.format(
				"Hired %s (%s, %s). Wage %d per QUICK contract, %d per BIG - only if they work, paid at finish.",
				def.name, def.role, station, def.wage, def.wage * 6))
		elseif action == "fire" then
			if not at then return end
			local dropped = CONFIG.flushCrewCarry(player, "loose", id)
			table.remove(d.crew, at)
			toast(player, "Fired " .. def.name
				.. " - work already done this contract is still paid at finish."
				.. (dropped > 0 and (" Dropped " .. dropped .. " carried chunks loose.") or ""))
		elseif action == "assign" then
			if not at then
				toast(player, "Hire " .. def.name .. " first, then ASSIGN changes their station.") return
			end
			local idx = 1
			for i, s in ipairs(CONFIG.WorkerStations) do
				if s == d.crew[at].station then idx = i end
			end
			d.crew[at].station = CONFIG.WorkerStations[idx % #CONFIG.WorkerStations + 1]
			toast(player, def.name .. " assigned to " .. d.crew[at].station .. ".")
		else return end
		syncCrew(player); savePlayer(player, true); broadcastState(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		if live[player] then
			for _, w in pairs(live[player]) do w.model:Destroy() end
			live[player] = nil
		end
	end)
	local function pose(w, base, look, mode, now)
		local flat = Vector3.new(look.X, base.Y, look.Z)
		if (flat - base).Magnitude < 0.1 then flat = base + Vector3.new(0, 0, -1) end
		local face = CFrame.lookAt(base, flat)
		local cyc = math.sin(now * 3.6 + w.phase)
		for name, part in pairs(w.parts) do
			local off = Vector3.new(part:GetAttribute("ox") or 0,
				part:GetAttribute("oy") or 0, part:GetAttribute("oz") or 0)
			local pos, rot = off, CFrame.new()
			if name == "ArmL" or name == "ArmR" or name == "ForearmL" or name == "ForearmR" or name == "HandL" or name == "HandR" then -- sweepA
				if mode == "chop" or mode == "haul" then
					rot = CFrame.Angles(-0.85 + cyc * 0.55, 0, name:find("L") and 0.15 or -0.15)
					pos = off + Vector3.new(0, 0.3, -0.5)
				elseif mode == "walk" then
					rot = CFrame.Angles(math.sin(now * 6 + w.phase) * 0.45
						* (name:find("L") and 1 or -1), 0, 0)
				else
					rot = CFrame.Angles(math.sin(now * 2.2 + w.phase) * 0.14, 0, 0)
				end
			elseif name == "PickHandle" or name == "PickHead" then
				if mode == "chop" then -- overhead chop cycle at the crack
					local chop = 0.55 + cyc * 0.85
					pos = Vector3.new(0.55, 3.1 + math.max(0, cyc) * 0.7, -1.35)
					rot = CFrame.Angles(chop, 0, name == "PickHead" and 0 or 0.12)
					if name == "PickHead" then
						pos += Vector3.new(0, 1.45 * math.cos(chop), -1.45 * math.sin(chop))
					end
				else -- shouldered carry
					pos = Vector3.new(1.35, name == "PickHead" and 5.15 or 3.8, 0.3)
					rot = CFrame.Angles(0.35, 0, 0.3)
				end
			elseif name == "OreChunk" then
				if w.carry > 0 then -- lift chunk up and over toward cart
					local lift = mode == "haul" and (cyc + 1) / 2 or 0.35
					pos = Vector3.new(-0.4, 1.3 + lift * 2.1, -1.0 - lift * 1.6)
					rot = CFrame.Angles(now * 1.8 + w.phase, 0, 0)
				elseif mode == "chop" then
					pos = Vector3.new(-1.5, 0.4, -1.7) -- mined pile at feet
				else
					pos = Vector3.new(-0.95, 1.75, -0.55) -- carried sample
				end
			elseif name == "Torso" or name == "Head" or name == "Beard"
				or name:sub(1, 3) == "Hat" or name:sub(1, 4) == "Vest" then
				if mode == "chop" or mode == "haul" then
					local lean = 0.18 + (mode == "haul" and math.max(0, cyc) * 0.25 or cyc * 0.07)
					rot = CFrame.Angles(lean, 0, 0)
					pos = off + Vector3.new(0, -lean * 0.3, -lean * 0.75)
				end
			elseif name == "LegL" or name == "LegR" or name == "ShinL" or name == "ShinR" or name == "BootL" or name == "BootR" then -- sweepA
				if mode == "walk" then
					rot = CFrame.Angles((name:find("L") and 1 or -1)
						* math.sin(now * 6 + w.phase) * 0.4, 0, 0)
				elseif mode == "chop" or mode == "haul" then
					rot = CFrame.Angles(name:find("L") and 0.14 or -0.14, 0, 0)
				end
			end
			part.CFrame = face * CFrame.new(pos) * rot
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.15)
			local now = tick()
			for player, d in pairs(playerData) do
				syncCrew(player)
				local root = hrp(player)
				local inst = d.instance
				local onSite = inst ~= nil and inst.owner == player and root ~= nil
					and (root.Position - inst.spawnWorld).Magnitude < 600
				local pct = onSite and instancePct(inst) or 0
				local claimedNodes, claimedChunks = {}, {}
				local ids = {}
				for id in pairs(live[player] or {}) do ids[#ids + 1] = id end
				table.sort(ids)
				for slot, id in ipairs(ids) do
					local w = live[player][id]
					local station = w.entry.station
					local resting = now < w.restUntil
					local dest, look, mode, status = nil, nil, "idle", ""
					if onSite and not resting and station == "FACE" and pct < 92 then
						local node = w.targetNodeId and inst.nodes[w.targetNodeId]
						if not node or node.cleared or claimedNodes[node.id] then
							local from = w.pos or root.Position
							local best, bestScore = nil, nil
							for _, n in ipairs(inst.nodes) do
								if not n.cleared and not claimedNodes[n.id] then
									local dx, dz = n.pos.X - from.X, n.pos.Z - from.Z
									-- ground faces first; high scaffold faces stay the player's
									local score = dx * dx + dz * dz + (n.pos.Y > 7 and 9000 or 0)
									if not bestScore or score < bestScore then
										best, bestScore = n, score
									end
								end
							end
							node = best
							w.targetNodeId = node and node.id or nil
						end
						if node then
							claimedNodes[node.id] = true
							local toward = inst.originX >= node.pos.X and 1 or -1
							dest = Vector3.new(node.pos.X + toward * 5.5, 0, node.pos.Z)
							look = node.pos; mode = "chop"; status = " - chopping"
							if w.pos and (dest - w.pos).Magnitude < 2.4 and now >= w.nextCycle then
								w.nextCycle = now + 2.6 - w.def.speed / 100 * 0.9
								if w.workUntil == 0 then
									w.workUntil = now + 30 + w.def.stamina * 0.55
								elseif now > w.workUntil then
									w.workUntil = 0; w.restUntil = now + 10
								end
								local weakIdx = 1
								for wi, weak in ipairs(node.weak) do
									if weak.hp > 0 then weakIdx = wi break end
								end
								local dmg = (0.55 + w.def.skill / 100 * 0.75)
									* (ROLE_EFF[w.def.role] or 0.7)
								damageNode(player, inst, node, weakIdx, dmg, "good", w.def.id)
								broadcastState(player)
							end
						end
					elseif onSite and not resting and station == "CART" then
						local cartPos = Vector3.new(inst.cart.x, 0, inst.cart.z)
						local cartSide = cartPos + Vector3.new(4.8, 0, (slot - 2) * 2.4)
						local cap = CARRY_CAP[w.def.role] or 1
						local chunk = w.targetChunkId and inst.chunks[w.targetChunkId]
						if chunk and claimedChunks[chunk.id] then chunk = nil end
						if not chunk and w.carry < cap then
							local from = w.pos or root.Position
							local bestScore = nil
							for _, c in pairs(inst.chunks) do
								if not claimedChunks[c.id] then
									local dx, dz = c.pos.X - from.X, c.pos.Z - from.Z
									local score = dx * dx + dz * dz
									if not bestScore or score < bestScore then
										chunk, bestScore = c, score
									end
								end
							end
							w.targetChunkId = chunk and chunk.id or nil
						end
						if chunk and w.carry < cap then
							claimedChunks[chunk.id] = true
							dest = Vector3.new(chunk.pos.X, 0, chunk.pos.Z)
							look = chunk.pos; mode = "haul"; status = " - hauling ore"
							if w.pos and (dest - w.pos).Magnitude < 3 and now >= w.nextCycle then
								w.nextCycle = now + 1.1 - w.def.speed / 100 * 0.4
								if w.workUntil == 0 then
									w.workUntil = now + 30 + w.def.stamina * 0.55
								elseif now > w.workUntil then
									w.workUntil = 0; w.restUntil = now + 10
								end
								if inst.chunks[chunk.id] == chunk then -- player may beat them to it
									inst.chunks[chunk.id] = nil
									inst.looseCount = math.max(0, inst.looseCount - 1)
									w.carry += 1
									chunk.model:Destroy()
									broadcastState(player)
								end
								w.targetChunkId = nil
							end
						elseif w.carry > 0 then
							dest = cartSide; look = cartPos; mode = "haul"
							status = " - loading cart"
							if w.pos and (dest - w.pos).Magnitude < 2.6 and now >= w.nextCycle then
								w.nextCycle = now + 0.8
								local cartCap = CART_CAP[d.up.cart]
								if inst.cart.state ~= "idle" then
									status = " - cart rolling"
								elseif inst.cart.load >= cartCap then
									status = " - cart full, send it!"
									toastThrottled(player, "crewCartFull",
										"Cart is full - click it (or SEND CART) to send it to the tipple.")
								else
									local moved = math.min(w.carry, cartCap - inst.cart.load)
									w.carry -= moved
									inst.cart.load += moved
									inst.workerWorked = inst.workerWorked or {}
									inst.workerWorked[w.def.id] =
										(inst.workerWorked[w.def.id] or 0) + moved
									setCartLoadVisual(inst.cart, inst.def.ore, inst.cart.load, cartCap)
									snapshotProgress(player)
									broadcastState(player)
								end
							end
						else
							dest = cartSide; look = cartPos
							status = " - waiting for ore"
						end
					end
					if not dest then -- hub stations / resting / holding: no fake work
						w.targetNodeId, w.targetChunkId = nil, nil
						if not onSite and station == "PLAZA" then
							dest = Vector3.new(12 + slot * 2.2, 0, 52)
							look = Vector3.new(0, 0, 64)
						elseif not onSite and station == "SHOP" then
							dest = Vector3.new(-30 + slot * 2.2, 0, 20)
							look = Vector3.new(-34, 0, 6)
						elseif root then
							local side = (slot - 2) * 3.6
							dest = (root.CFrame * CFrame.new(side, -2.8, 5 + (slot % 2) * 1.8)).Position
							dest = Vector3.new(dest.X, math.max(0, dest.Y), dest.Z)
							look = root.Position
						else
							dest = Vector3.new(CONFIG.HubSpawn.X + (slot - 2) * 3.6, 0,
								CONFIG.HubSpawn.Z + 6)
							look = CONFIG.HubSpawn
						end
						if resting then status = " (resting)"
						elseif onSite and station == "FACE" and pct >= 92 then
							status = " - holding, you finish"
						elseif onSite then status = " - standing by" end
					end
					if not w.pos or (dest - w.pos).Magnitude > 90 then
						w.pos = dest -- contract teleport / respawn: arrive with owner
					else
						local dist = (dest - w.pos).Magnitude
						local step = math.min(1, (7 + w.def.speed * 0.07) * 0.15
							/ math.max(dist, 0.01))
						w.pos = w.pos:Lerp(dest, step)
					end
					local moving = (dest - w.pos).Magnitude > 1.4
					if moving then mode = "walk" end
					local bob = moving and math.abs(math.sin(now * 6 + w.phase)) * 0.14 or 0
					pose(w, w.pos + Vector3.new(0, bob, 0), look or dest, mode, now)
					local label = w.def.name .. " - " .. w.def.role .. " - " .. station .. status
					if w.tag.Text ~= label then w.tag.Text = label end
				end
			end
		end
	end)
end)()

---------------------------------------------------------------- RIDEABLE CART (round 5)
-- The ore cart is rideable: hold E at the perch, W/S or hold Left
-- Mouse to roll toward the tipple, Space brake, mobile pedals.
-- Server-authoritative KINEMATIC rail movement (PW truck pattern):
-- x locked to the rails, z clamped to the line, substepped -- it
-- cannot derail, flip, or leave the site. Driving a loaded cart to
-- the tipple dumps + pays (the cart-to-tipple loop, ridden); the
-- old send/call/deposit flow is unchanged when nobody is riding.
-- Station capture: coast/brake near a stop and the cart eases onto
-- the platform mark. Exit refused above 6 studs/s; death, cave-in
-- scramble, fall rescue, teardown and disconnect force-exit first.
local function cartSeatRider(inst)
	local cart = inst.cart
	local root = cart.rider and hrp(cart.rider)
	if root then
		root.CFrame = CFrame.new(cart.x, 5.55, cart.z - 4.45)
			* CFrame.Angles(0, cart.rideYaw or math.pi, 0)
	end
end
local function cartPromptText(inst)
	local pr = inst.cart.ridePrompt
	if pr then
		pr.ActionText = "Load cart"
		pr.ObjectText = "Ore cart - load + send to tipple (no riding)"
	end
	local pp = inst.cart.passPrompt
	if pp then
		pp.ActionText = "Send to tipple"
		pp.ObjectText = "Ore cart - rolls itself, nobody rides"
	end
end
local function cartSeatPassenger(inst)
	local cart = inst.cart
	local root = cart.passenger and hrp(cart.passenger)
	if root then
		root.CFrame = CFrame.new(cart.x, 5.55, cart.z + 4.45)
			* CFrame.Angles(0, cart.rideYaw or math.pi, 0)
	end
end
function CONFIG.cartRideExit(player, place, force)
	local d = playerData[player]
	local inst = d and d.ridingCart
	if not inst then return false end
	local cart = inst.cart
	local isPassenger = cart.passenger == player
	if not force and math.abs(cart.speed or 0) > 6 then
		toastThrottled(player, "cartExitSpeed", "Brake to a stop first (S / Space), then exit.")
		return false
	end
	d.ridingCart = nil
	d.cartPassenger = nil
	if isPassenger then
		cart.passenger = nil -- driver keeps rolling/stopped state
	else
		cart.rider = nil
		cart.throttle, cart.brake, cart.speed = 0, false, 0 -- handbrake set
		cart.state = "idle"
		cart.idleSince = tick()
	end
	-- nearest station becomes the cart's stop (driver exit only)
	local best, bestD = cart.stopIdx, isPassenger and 0 or 1e9
	for i, st in ipairs(inst.stops) do
		local dd = math.abs(cart.z - st.z)
		if dd < bestD then best, bestD = i, dd end
	end
	if bestD <= 8 then cart.stopIdx = best end
	cartPromptText(inst)
	local root = hrp(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if root then root.Anchored = false end
	if hum then
		pcall(function() hum.Sit = false end)
		pcall(function() hum.AutoRotate = true end)
		hum.WalkSpeed = BOOT_SPEED[d.up.boots]
	end
	if place and root and hum and hum.Health > 0 then
		-- platform side first, then the other side, then behind
		root.CFrame = CFrame.new(cart.x + 6.6, 3.4, cart.z + (isPassenger and 4.45 or -4.45))
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
	end
	broadcastState(player)
	return true
end
function CONFIG.cartRideEnter(player, inst)
	do return false end -- Jan 1: cart is load/send automation only, no riding
	local d = playerData[player]
	if not d or d.instance ~= inst then return false end
	local cart = inst.cart
	if d.ridingCart then toast(player, "You are already riding -- exit first (hold E / EXIT).") return false end
	if cart.state ~= "idle" then
		toastThrottled(player, "cartRolling", "Cart is rolling -- wait for it to stop, then board.")
		return false
	end
	local root = hrp(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return false end
	if (root.Position - Vector3.new(cart.x, 3, cart.z)).Magnitude > 17 then
		toast(player, "Get to the cart perch (rear platform) to ride.")
		return false
	end
	d.ridingCart = inst
	cart.rider = player
	cart.state = "ridden"
	cart.speed, cart.throttle, cart.brake = 0, 0, false
	cart.lastInputAt = tick()
	cart.rideYaw = math.pi -- face the tipple
	cart.atStop = nil
	pcall(function() hum:UnequipTools() end)
	pcall(function() hum.AutoRotate = false end)
	hum.WalkSpeed = 0
	root.Anchored = true
	pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
	cartPromptText(inst)
	cartSeatRider(inst)
	if markSeen(player, "firstRide") then
		toast(player, "Riding! W or hold Left Mouse rolls to the tipple, S rolls deep, Space brakes. Loaded cart + tipple = payday.")
	else
		toast(player, "Riding! W/LMB to the tipple, S deep, Space brake, hold E or EXIT to get off.")
	end
	broadcastState(player)
	return true
end
function CONFIG.cartRideToggle(player, inst)
	do return end -- Jan 1: no ride toggle, cart is load/send only
	local d = playerData[player]
	if not d then return end
	-- enter/exit spam guard (prompt hold + EXIT button share it)
	if tick() - (d.lastCartToggle or -9) < 0.7 then return end
	d.lastCartToggle = tick()
	if inst.cart.rider == player then CONFIG.cartRideExit(player, true, false)
	elseif inst.cart.rider then toast(player, "Someone is already riding that cart.")
	else CONFIG.cartRideEnter(player, inst) end
end
function CONFIG.cartPassengerToggle(player, inst)
	do return end -- Jan 1: no passenger perch, cart rolls itself
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastCartToggle or -9) < 0.7 then return end
	d.lastCartToggle = tick()
	local cart = inst.cart
	if cart.passenger == player then CONFIG.cartRideExit(player, true, false) return end
	if cart.passenger then toast(player, "Passenger perch is taken.") return end
	if cart.rider == player then toast(player, "You are driving -- exit first to ride shotgun.") return end
	if d.ridingCart then toast(player, "You are already on a cart.") return end
	if cart.state ~= "idle" and cart.state ~= "ridden" then
		toastThrottled(player, "cartRolling", "Cart is rolling -- wait for it to stop, then board.")
		return
	end
	if math.abs(cart.speed or 0) > 6 then toast(player, "Cart is moving too fast to board -- brake first.") return end
	local root = hrp(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return end
	if (root.Position - Vector3.new(cart.x, 3, cart.z)).Magnitude > 17 then
		toast(player, "Get to the cart front perch to ride shotgun.")
		return
	end
	d.ridingCart = inst
	d.cartPassenger = true
	cart.passenger = player
	pcall(function() hum:UnequipTools() end)
	pcall(function() hum.AutoRotate = false end)
	hum.WalkSpeed = 0
	root.Anchored = true
	pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
	cartPromptText(inst)
	cartSeatPassenger(inst)
	toast(player, "Riding shotgun! No controls -- hold E / EXIT at a stop to get off.")
	broadcastState(player)
	if cart.rider then broadcastState(cart.rider) end
end
local function cartTippleDump(player, inst)
	local cart = inst.cart
	if cart.load <= 0 or cart.dumpedAtTipple then return end
	cart.dumpedAtTipple = true
	local d = playerData[player]
	local load, ore = cart.load, inst.def.ore
	cart.load = 0
	setCartLoadVisual(cart, ore, 0, CART_CAP[(playerData[inst.owner] or d).up.cart])
	local pay = load * orePrices()[ore]
	markSeen(player, "firstCart")
	npcReact(inst, "cheer", 2.2, "cart")
	CONFIG.coopToast(inst, string.format("Tipple dump! Assayer paid %d coins for %d %s chunks (%d each).",
		pay, load, ORES[ore].name, orePrices()[ore]))
	CONFIG.coopPay(inst, pay, load, "Tipple")
	snapshotProgress(player)
	savePlayer(inst.owner)
	CONFIG.coopBroadcast(inst)
end
local function cartRideStep(inst, dt)
	local cart = inst.cart
	local player = cart.rider
	if not player then return end
	local root = hrp(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 or not inst.folder.Parent then
		CONFIG.cartRideExit(player, false, true)
		return
	end
	if tick() - (cart.lastInputAt or 0) > 0.7 then
		cart.throttle, cart.brake = 0, false -- input died: coast
	end
	local CR = CONFIG.CartRide
	local speed = cart.speed or 0
	if cart.brake then
		local dec = CR.Brake * dt
		speed = speed > 0 and math.max(0, speed - dec) or math.min(0, speed + dec)
	elseif (cart.throttle or 0) > 0 then
		local rate = speed < 0 and CR.Brake or CR.Accel
		speed = math.min(CR.MaxToTipple, speed + rate * cart.throttle * dt)
	elseif (cart.throttle or 0) < 0 then
		if speed > 0.5 then speed = math.max(0, speed - CR.Brake * -cart.throttle * dt)
		else speed = math.max(-CR.MaxDeep, speed + CR.RevAccel * cart.throttle * dt) end
	else
		-- station capture: coasting slowly near a platform mark
		-- eases the cart onto the stop instead of rolling past it
		-- (capture overrides drag, else drag zeroes the spring
		-- a stud short of the mark -- harness round 5)
		local capturing = false
		for i, st in ipairs(inst.stops) do
			local dz = st.z - cart.z
			if math.abs(dz) < 3.2 and math.abs(speed) < 8 then
				capturing = true
				speed = speed + (dz * 1.1 - speed) * math.clamp(dt * 4, 0, 1)
				if math.abs(dz) < 0.6 and math.abs(speed) < 0.9 then
					speed = 0
					moveCart(cart, inst.originX, st.z)
					if cart.atStop ~= i then
						cart.atStop = i
						cart.stopIdx = i
						toast(player, "Cart stop " .. i .. " -- platform side. Hold E / EXIT to get off.")
						broadcastState(player)
					end
				end
				break
			end
		end
		if not capturing then
			local dec = CR.Drag * dt
			speed = speed > 0 and math.max(0, speed - dec) or math.min(0, speed + dec)
			if math.abs(speed) < 0.15 then speed = 0 end
		end
	end
	if math.abs(speed) > 1 then cart.atStop = nil end
	local nz = cart.z + speed * dt
	-- derail-proof: rail-locked x, z clamped to the line
	if nz > inst.railMaxZ then
		nz = inst.railMaxZ
		if speed > 0 then speed = 0 end
	elseif nz < inst.railMinZ then
		nz = inst.railMinZ
		if speed < 0 then
			speed = 0
			toastThrottled(player, "cartEnd", "End of the line -- buffer stop. S is done, W heads back.")
		end
	end
	cart.speed = speed
	moveCart(cart, inst.originX, nz)
	-- face travel direction (smooth flip, never a snap)
	local targetYaw = speed < -1.5 and 0 or math.pi
	local yaw = cart.rideYaw or math.pi
	local dy = targetYaw - yaw
	while dy > math.pi do dy -= math.pi * 2 end
	while dy < -math.pi do dy += math.pi * 2 end
	cart.rideYaw = yaw + dy * math.clamp(dt * 3.5, 0, 1)
	cartSeatRider(inst)
	if nz < inst.railMaxZ - 6 then cart.dumpedAtTipple = false end
	if nz >= inst.railMaxZ - 0.6 then cartTippleDump(player, inst) end
	cartSeatPassenger(inst)
	cart.stateAcc = (cart.stateAcc or 0) + dt
	if cart.stateAcc >= 0.3 then
		cart.stateAcc = 0
		broadcastState(player) -- speedometer + load
		if cart.passenger then broadcastState(cart.passenger) end
	end
end
RunService.Heartbeat:Connect(function(dt)
	dt = tonumber(dt) or 0.016
	if dt ~= dt or dt == math.huge or dt <= 0 then dt = 0.016 end
	if dt > 0.25 then dt = 0.25 end
	local steps = math.max(1, math.ceil(dt / 0.034))
	local sub = dt / steps
	for _, inst in ipairs(activeInstances) do
		if inst.cart and inst.cart.rider then
			for _ = 1, steps do cartRideStep(inst, sub) end
		end
		if inst.cart and inst.cart.passenger then cartSeatPassenger(inst) end
	end
end)
R.CartInput.OnServerEvent:Connect(function(player, throttle, brake, action)
	do return end -- Jan 1: no cart driving input, ever
	local d = playerData[player]
	local inst = d and d.ridingCart
	if not inst then return end
	if d.cartPassenger and action ~= "exit" then return end -- no controls on the perch
	if action == "exit" then
		if tick() - (d.lastCartToggle or -9) < 0.7 then return end
		d.lastCartToggle = tick()
		CONFIG.cartRideExit(player, true, false)
		return
	end
	throttle = tonumber(throttle)
	if not throttle or throttle ~= throttle or throttle == math.huge or throttle == -math.huge then
		throttle = 0
	end
	inst.cart.throttle = math.clamp(throttle, -1, 1)
	inst.cart.brake = brake == true
	inst.cart.lastInputAt = tick()
end)

function installBeam(player, zoneIdx)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart to install supports.") return end
	if not remoteGate(player, "beam", 0.6) then return end
	local d = playerData[player]
	local inst = d and d.instance
	if not inst then toast(player, "Take a contract first.") return end
	if not finiteIndex(zoneIdx) then toast(player, "Stand in an unstable zone and use SHORE UP.") return end
	local u = inst.unstable[zoneIdx]
	if not u then toast(player, "That zone is solid already.") return end
	if inst.shored[zoneIdx] then toast(player, "Already shored up.") return end
	if d.timber <= 0 then toast(player, "No timbers left -- buy more at the outfitters.") return end
	local root = hrp(player)
	if not root or (root.Position - Vector3.new(u.center.x, root.Position.Y, u.center.z)).Magnitude > 32 then
		toast(player, "Stand in the red-ring zone to install supports.")
		return
	end
	d.timber -= 1
	inst.shored[zoneIdx] = true
	if inst.warning and inst.warning.zone == zoneIdx then inst.warning = nil end
	-- real timber set replaces the ghost
	local prevWorld = world
	world = inst.folder
	setOff(inst.originX, inst.originZ)
	local c = inst.zoneCenters[zoneIdx]
	timberFrame(inst.folder, c.x, c.z, 0, 15, 12.5)
	timberFrame(inst.folder, c.x, c.z - 9, 0, 15, 12.5)
	timberFrame(inst.folder, c.x, c.z + 9, 0, 15, 12.5)
	setOff(0, 0)
	world = prevWorld
	for _, seg in ipairs(u.ring) do seg.Transparency = 1 end
	for _, gpart in ipairs(u.ghost) do gpart.Transparency = 1 end
	toast(player, "Supports installed. That roof is not coming down.")
	snapshotProgress(player)
	savePlayer(player, true)
	broadcastState(player)
end

local function buyUpgrade(player, id)
	if playerData[player] and playerData[player].ridingCart then toast(player, "Exit the cart to shop.") return end
	if not remoteGate(player, "buy", 0.35) then return end
	local d = playerData[player]
	if not d then return end
	if type(id) ~= "string" then toast(player, "That gear does not exist.") return end
	local root = hrp(player)
	if d.location ~= "hub" or not root
		or (root.Position - CONFIG.ShopPos).Magnitude > CONFIG.ShopBuyRadius then
		toast(player, "Visit Pick & Pack Outfitters in town to buy gear.")
		return
	end
	local function charge(price)
		if d.coins < price then
			toast(player, string.format("Need %d coins -- you have %d.", price, d.coins))
			return false
		end
		d.coins -= price
		return true
	end
	if id == "gilded" then
		local price = GILDED_PRICES[(d.up.gilded or 0) + 1]
		if not price then toast(player, "Your pick is fully gilded.")
		elseif charge(price) then d.up.gilded = (d.up.gilded or 0) + 1
			toast(player, "Gilded trim tier " .. d.up.gilded .. " - it catches the lantern light.") end
	elseif id == "timber" then
		if charge(TIMBER_PRICE) then d.timber += 3 toast(player, "Bought 3 support timbers.") end
	elseif id == "drill" then
		if d.up.drill then toast(player, "You already own the drill.")
		elseif charge(DRILL_PRICE) then d.up.drill = true toast(player, "Pneumatic drill! Hold LEFT MOUSE on a glowing crack to bore.") end
	else
		local tables = { pick = PICK_PRICE, pack = PACK_PRICE, cart = CART_PRICE,
			lamp = LAMP_PRICE, boots = BOOT_PRICE }
		local prices = tables[id]
		if not prices then toast(player, "That gear does not exist.") return end
		local price = prices[d.up[id] + 1]
		if not price then toast(player, "Already maxed out.")
		elseif charge(price) then
			d.up[id] += 1
			toast(player, "Upgraded! " .. id .. " is now tier " .. d.up[id] .. ".")
			applyCharacter(player)
		end
	end
	savePlayer(player, true)
	broadcastState(player)
end

function applyCharacter(player)
	local d = playerData[player]
	local char = player.Character
	if not d or not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then hum.WalkSpeed = BOOT_SPEED[d.up.boots] end
	local root = hrp(player)
	if root then
		local lamp = root:FindFirstChild("MinerLantern")
		if not lamp then
			lamp = Instance.new("PointLight")
			lamp.Name = "MinerLantern"
			lamp.Color = rgb(255, 198, 120)
			lamp.Shadows = false
			lamp.Parent = root
		end
		lamp.Range = LAMP_RANGE[d.up.lamp]
		lamp.Brightness = 1.5
	end
end

---------------------------------------------------------------- REMOTES
R.Swing.OnServerEvent:Connect(onSwing)
R.DrillTick.OnServerEvent:Connect(onDrill)
R.PickupOre.OnServerEvent:Connect(pickupOre)
R.DepositOre.OnServerEvent:Connect(depositOre)
R.SendCart.OnServerEvent:Connect(sendCart)
R.CallCart.OnServerEvent:Connect(callCart)
R.InstallBeam.OnServerEvent:Connect(installBeam)
R.BuyUpgrade.OnServerEvent:Connect(buyUpgrade)
R.TakeJob.OnServerEvent:Connect(takeJob)
R.FinishJob.OnServerEvent:Connect(finishJob)
R.LeaveJob.OnServerEvent:Connect(function(player)
	if remoteGate(player, "leave", 0.8) then leaveJobFn(player) end
end)
-- settings (remote keeps its wave-3 name): sound + accessibility
R.SetSoundPrefs.OnServerEvent:Connect(function(player, vol, muted, textScale, reducedFx, highContrast, detailLevel, reducedMotion, promptDisplay)
	if not remoteGate(player, "sound", 0.5) then return end -- settings spam cannot hammer the DataStore
	local d = playerData[player]; if not d then return end
	if type(vol) == "number" and vol == vol and vol ~= math.huge then d.soundVol = math.clamp(vol, 0, 1) end
	if type(muted) == "boolean" then d.soundMuted = muted end
	if type(textScale) == "number" and textScale == textScale and textScale ~= math.huge then
		d.textScale = math.clamp(textScale, 0.85, 1.5) end
	if type(reducedFx) == "boolean" then d.reducedFx = reducedFx end
	if type(highContrast) == "boolean" then d.highContrast = highContrast end
	if type(reducedMotion) == "boolean" then d.reducedMotion = reducedMotion end
	if promptDisplay == "key" or promptDisplay == "tap" or promptDisplay == "both" then
		d.promptDisplay = promptDisplay end
	if detailLevel == "low" or detailLevel == "medium" or detailLevel == "high" then d.detailLevel = detailLevel end
	savePlayer(player, true)
	broadcastState(player)
end)

---------------------------------------------------------------- CO-OP INVITE (round 7: named roster picker, decline cooldown,
-- 45s expiry sweep, cancel, leave-crew; flag OFF = solo unchanged)
function R7.coopExpireSweep(target, inv)
	task.spawn(function()
		while tick() < inv.expires do
			task.wait(math.min(5, inv.expires - tick()))
		end
		local td = playerData[target]
		if td and td.coopInvite == inv then
			td.coopInvite = nil
			toast(target, "That co-op invite expired.")
			broadcastState(target)
			if playerData[inv.from] then
				toast(inv.from, target.Name .. " did not answer the co-op invite (expired).")
				broadcastState(inv.from)
			end
		end
	end)
end
R.CoopInvite.OnServerEvent:Connect(function(player, targetName)
	local d = playerData[player]
	if not d then return end
	if not CONFIG.coopEnabled() then
		if tick() - (d.lastCoopInviteAt or -9) >= 3 then
			d.lastCoopInviteAt = tick()
			toast(player, "Co-op is off on this server - contracts are solo.")
		end
		return
	end
	if tick() - (d.lastCoopInviteAt or -9) < CONFIG.Coop.InviteCooldown then
		toast(player, "Easy - one invite at a time.")
		return
	end
	d.lastCoopInviteAt = tick()
	local inst = d.instance
	if not inst then toast(player, "Take a contract first, then invite a partner to your site.") return end
	if inst.owner ~= player then toast(player, "Only the contract owner can invite.") return end
	if inst.finished then toast(player, "This contract is wrapping up - invite on the next one.") return end
	if #CONFIG.coopMemberList(inst) >= CONFIG.Coop.MaxMembers then
		toast(player, "This site already has a full crew (" .. CONFIG.Coop.MaxMembers .. ").")
		return
	end
	if type(targetName) ~= "string" or #targetName == 0 or #targetName > 40 then
		toast(player, "Pick a player from the CREW roster to invite.")
		return
	end
	if targetName == player.Name then
		toast(player, "You cannot invite yourself - you already own this contract.")
		return
	end
	local target, targetData = nil, nil
	for other, od in pairs(playerData) do
		if other.Name == targetName then target, targetData = other, od end
	end
	if not target then toast(player, "No player named " .. targetName .. " here.") return end
	if targetData.instance then toast(player, target.Name .. " is already on a contract.") return end
	if targetData.ridingCart then toast(player, target.Name .. " is busy at the cart - ask again in a moment.") return end
	if targetData.level < inst.def.level then
		toast(player, string.format("%s needs level %d for %s.", target.Name, inst.def.level, inst.def.name))
		return
	end
	if targetData.coopInvite and tick() < targetData.coopInvite.expires then
		toast(player, target.Name .. " already has a pending invite.")
		return
	end
	for _, od in pairs(playerData) do
		if od.coopInvite and od.coopInvite.from == player and tick() < od.coopInvite.expires then
			toast(player, "You already have an invite out - cancel it first (CREW panel).")
			return
		end
	end
	local declines = R7.coopDeclines[target]
	if declines and (declines[player] or 0) > tick() then
		toast(player, target.Name .. " declined recently - give them "
			.. math.ceil(declines[player] - tick()) .. "s before re-inviting.")
		return
	end
	local inv = { from = player, fromName = player.Name, inst = inst,
		expires = tick() + CONFIG.Coop.InviteExpireSeconds }
	targetData.coopInvite = inv
	R7.coopExpireSweep(target, inv)
	toast(player, "Invite sent to " .. target.Name .. ".")
	toast(target, player.Name .. " invites you to co-op " .. inst.def.name
		.. " -- ACCEPT or DECLINE within " .. CONFIG.Coop.InviteExpireSeconds
		.. "s. Pay splits " .. CONFIG.Coop.PaySplit .. ".")
	broadcastState(target)
	broadcastState(player)
end)
R.CoopCancel.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastCoopCancelAt or -9) < 1 then return end
	d.lastCoopCancelAt = tick()
	for other, od in pairs(playerData) do
		if od.coopInvite and od.coopInvite.from == player then
			od.coopInvite = nil
			toast(player, "Co-op invite to " .. other.Name .. " cancelled.")
			toast(other, player.Name .. " cancelled the co-op invite.")
			broadcastState(other)
			broadcastState(player)
			return
		end
	end
	toast(player, "No outgoing co-op invite to cancel.")
end)
R.CoopLeave.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastCoopLeaveAt or -9) < 1 then return end
	d.lastCoopLeaveAt = tick()
	if not CONFIG.coopEnabled() then
		toast(player, "Co-op is off - this contract is solo (LEAVE saves progress).")
		return
	end
	if not d.instance then toast(player, "You are not on a crew contract.") return end
	if #CONFIG.coopMemberList(d.instance) <= 1 then
		toast(player, "Solo crew - LEAVE saves your progress and heads to town.")
		return
	end
	toast(player, "Leaving the crew - heading back to town.")
	coopDetach(player, false)
end)
R.CoopRespond.OnServerEvent:Connect(function(player, accept)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastCoopRespondAt or -9) < 0.8 then return end
	d.lastCoopRespondAt = tick()
	if type(accept) ~= "boolean" then
		toast(player, "Use ACCEPT or DECLINE on the co-op invite.")
		return
	end
	local inv = d.coopInvite
	if not inv then toast(player, "No pending co-op invite.") broadcastState(player) return end
	d.coopInvite = nil -- one-shot either way
	if tick() >= inv.expires then
		toast(player, "That invite expired.")
		if playerData[inv.from] then broadcastState(inv.from) end
		broadcastState(player)
		return
	end
	if accept ~= true then
		R7.coopDeclines[player] = R7.coopDeclines[player] or {}
		R7.coopDeclines[player][inv.from] = tick() + CONFIG.Coop.DeclineCooldown
		toast(player, "Invite declined.")
		if playerData[inv.from] then
			toast(inv.from, player.Name .. " declined the invite.")
			broadcastState(inv.from)
		end
		broadcastState(player)
		return
	end
	if not CONFIG.coopEnabled() then toast(player, "Co-op is off on this server.") broadcastState(player) return end
	local inst = inv.inst
	if not inst or not inst.folder.Parent or inst.finished
		or not CONFIG.coopIsMember(inst, inv.from) or inst.owner ~= inv.from then
		toast(player, "That site is gone -- invite cancelled.")
		broadcastState(player)
		return
	end
	if d.instance then toast(player, "Finish or leave your current contract first.") broadcastState(player) return end
	if d.ridingCart then toast(player, "Exit the cart first, then accept.") broadcastState(player) return end
	if d.level < inst.def.level then
		toast(player, string.format("%s needs level %d (you are %d).", inst.def.name, inst.def.level, d.level))
		broadcastState(player)
		return
	end
	if #CONFIG.coopMemberList(inst) >= CONFIG.Coop.MaxMembers then
		toast(player, "That crew is already full.")
		broadcastState(player)
		return
	end
	removeFromBigQueue(player)
	inst.members[player] = true
	local listed = false
	for _, m in ipairs(inst.memberList) do if m == player then listed = true break end end
	if not listed then table.insert(inst.memberList, player) end
	d.instance, d.location, d.combo = inst, "site", 0
	teleport(player, inst.spawnWorld + Vector3.new(4, 0, 0))
	toast(player, "Joined " .. inv.fromName .. "'s crew on " .. inst.def.name
		.. " at " .. string.format("%.0f", instancePct(inst))
		.. "% mined. Shared backpack/cart -- pay splits " .. CONFIG.Coop.PaySplit .. "!")
	CONFIG.coopToast(inst, player.Name .. " joined the crew!", player)
	CONFIG.coopBroadcast(inst)
end)
R.Prestige.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if not CONFIG.Prestige.Enabled then toast(player, "Prestige is off on this server.") return end
	if not remoteGate(player, "prestige", 1) then return end
	if d.instance then toast(player, "Finish or leave your contract before prestiging.") return end
	if d.level < CONFIG.Prestige.MinLevel then
		toast(player, "Prestige needs level " .. CONFIG.Prestige.MinLevel .. " (you are " .. d.level .. ").")
		return
	end
	d.prestige = (d.prestige or 0) + 1
	d.level, d.xp = 1, 0
	toast(player, string.format("PRESTIGE %d! Level reset, contract pay +%d%% forever. Gear and coins kept.",
		d.prestige, math.floor((CONFIG.prestigeMult(d) - 1) * 100 + 0.5)))
	savePlayer(player, true)
	broadcastState(player)
end)

---------------------------------------------------------------- PLAYERS
-- Idempotent join init: catch-up loop below + PlayerAdded can both fire
-- for one player; guard collapses to one load/leaderstats/connection.
-- (Guard table hung off R7: main-chunk local budget.)
R7.joiningPlayers = {}
local function onPlayerAdded(player)
	if playerData[player] or R7.joiningPlayers[player] then return end
	R7.joiningPlayers[player] = "joining"
	local d = defaultData()
	if store then
		local ok, saved = pcall(function() return store:GetAsync("player_" .. player.UserId) end)
		if ok then d = sanitizeSave(saved) end
	end
	if R7.joiningPlayers[player] == "left" then R7.joiningPlayers[player] = nil; return end
	R7.joiningPlayers[player] = nil
	playerData[player] = d
	local stats = Instance.new("Folder"); stats.Name = "leaderstats"; stats.Parent = player
	local coins = Instance.new("IntValue"); coins.Name = "Coins"; coins.Value = d.coins; coins.Parent = stats
	local level = Instance.new("IntValue"); level.Name = "Level"; level.Value = d.level; level.Parent = stats
	player.CharacterAdded:Connect(function()
		if d.ridingCart then CONFIG.cartRideExit(player, false, true) end
		task.wait(0.2)
		applyCharacter(player)
		if d.instance then
			teleport(player, d.instance.spawnWorld)
			if d.diedOnce then
				local hadCombo = (d.combo or 0) > 0
				d.combo = 0
				toast(player, "Back at the mine entrance. Backpack and cart kept" ..
					(hadCombo and ", combo reset." or "."))
			end
		else teleport(player, CONFIG.HubSpawn) end
		d.diedOnce = true
		broadcastState(player)
	end)
	if player.Character then
		applyCharacter(player)
		teleport(player, CONFIG.HubSpawn)
	end
	task.delay(0.6, function()
		if not d.seen.welcome then
			markSeen(player, "welcome")
			toast(player, "Welcome to Copper Creek! You have 600 starter coins - SHOP buys a Steel Pick (600) or backpack (500) now, then Coal Creek Quarry is the starter contract.")
		else
			local waiting = nil
			for _, def in ipairs(JOB_DEFS) do
				local sv = d.savedJobs[def.id]
				if sv and sv.nodeHp then
					local mined, total = 0, 0
					for i = 1, def.nodes do total += def.hp; mined += def.hp - (sv.nodeHp[i] or def.hp) end
					if mined > 0 then
						waiting = string.format("%s saved at %.1f%% mined - RESUME it from TAKE A JOB.", def.name, mined / total * 100)
						break
					end
				end
			end
			toast(player, waiting or "Welcome back to Copper Creek! TAKE A JOB has your work.")
		end
		broadcastState(player)
	end)
end
R.RequestState.OnServerEvent:Connect(function(player) -- client self-heal
	if playerData[player] then broadcastState(player)
	else task.spawn(onPlayerAdded, player) end
end)
Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerAdded, player) end
Players.PlayerRemoving:Connect(function(player)
	if R7.joiningPlayers[player] then R7.joiningPlayers[player] = "left" end
	local d = playerData[player]
	R7.coopDeclines[player] = nil
	for _, od in pairs(playerData) do
		if od.coopInvite and od.coopInvite.from == player then od.coopInvite = nil end
	end
	for _, row in pairs(R7.coopDeclines) do row[player] = nil end
	if d and d.ridingCart then CONFIG.cartRideExit(player, false, true) end
	removeFromBigQueue(player)
	local freedBig = false
	if d and d.instance then
		if not coopDetach(player, true) then
			freedBig = d.instance.def.tier == "big"
			snapshotProgress(player)
			teardownInstance(d.instance)
			d.instance = nil
		end
	end
	savePlayer(player, true)
	playerData[player] = nil
	if freedBig then promoteBigQueue() end
end)

---------------------------------------------------------------- LOOPS
-- NPC idle/walk, drips, ring pulse, cave-ins, drill cooling, autosave
task.spawn(function()
	local t = 0
	local seasonalPollAt = 0
	while true do
		task.wait(0.12)
		t += 0.12
		if t - seasonalPollAt >= 1 then
			seasonalPollAt = t
			R7.syncSeasonal() -- live attribute toggle, whole-model cleanup
			R7.syncSeason2()
			-- round 8 environment poll: day/night + weather flags.
			-- Clock itself advances smoothly below; clients apply
			-- hub/quarry lighting from state.environment (caves keep
			-- lantern lighting), server drives work-light heads.
			local function attrBool(name, fallback)
				local ok, v = pcall(function() return Workspace:GetAttribute(name) end)
				if ok and type(v) == "boolean" then return v end
				return fallback
			end
			local dn = attrBool("DayNightEnabled", CONFIG.DayNight.Enabled)
			local wx = attrBool("WeatherEnabled", CONFIG.Weather.Enabled)
			if dn ~= R8.dayNightOn then
				R8.dayNightOn = dn
				if not dn then
					R8.phase = "day"; R8.phaseApplied = nil; R8.npcSpeed = 1
					for _, head in ipairs(R8.workLights) do
						head.Material = Enum.Material.Glass
						head.Color = rgb(226, 230, 224)
					end
					R8.litApplied = false
				end
				broadcastAll()
			end
			if dn then
				local ok, pin = pcall(function()
					return Workspace:GetAttribute("DayNightClock") end)
				if ok and type(pin) == "number" and pin == pin then
					R8.clock = math.clamp(pin, CONFIG.DayNight.MinClock,
						CONFIG.DayNight.MaxClock)
				end
			end
			if wx ~= R8.weatherOn then
				R8.weatherOn = wx
				broadcastAll()
			end
		end
		if R8.dayNightOn then
			local span = CONFIG.DayNight.MaxClock - CONFIG.DayNight.MinClock
			R8.clock += span / (CONFIG.DayNight.CycleMinutes * 60) * 0.12 * R8.clockDir
			if R8.clock >= CONFIG.DayNight.MaxClock then
				R8.clock = CONFIG.DayNight.MaxClock; R8.clockDir = -1
			elseif R8.clock <= CONFIG.DayNight.MinClock then
				R8.clock = CONFIG.DayNight.MinClock; R8.clockDir = 1
			end
			local clock = R8.clock
			R8.phase = clock < 8 and "morning" or clock < 17 and "day"
				or clock < 18.8 and "evening" or "night"
			if R8.phaseApplied ~= R8.phase then
				R8.phaseApplied = R8.phase
				R8.npcSpeed = R8.phase == "night" and 0.45
					or R8.phase == "evening" and 0.75 or 1
				broadcastAll() -- clients relight hub/quarry per phase
			end
			local lit = clock >= 17.4 or clock <= 7.2
			if R8.litApplied ~= lit then
				R8.litApplied = lit
				for _, head in ipairs(R8.workLights) do
					head.Material = lit and Enum.Material.Neon or Enum.Material.Glass
					head.Color = lit and rgb(255, 226, 170) or rgb(226, 230, 224)
				end
			end
		end
		local ppos = {}
		for player in pairs(playerData) do
			local root = hrp(player)
			if root then table.insert(ppos, root.Position) end
		end
		for ni, entry in ipairs(npcs) do
			local bob = math.sin(t * 2.2 + entry.phase) * 0.07
			local dx, dz, swing = 0, 0, 0
			if entry.walk then
				local w = entry.walk
				-- round 8 schedule: town walkers slow at dusk/night
				local cycle = (t * w.speed * (entry.owner and 1 or R8.npcSpeed)
					+ entry.phase * 0.1) % 2
				local frac = cycle < 1 and cycle or 2 - cycle
				dx = (w.x1 + (w.x2 - w.x1) * frac) - entry.home.X
				dz = (w.z1 + (w.z2 - w.z1) * frac) - entry.home.Z
				swing = math.sin(t * 5.2 + entry.phase) * 0.32
				bob = math.abs(math.sin(t * 5.2 + entry.phase)) * 0.14
			end
			local cx, cz = entry.home.X + dx, entry.home.Z + dz
			local nearDist, nearPos = 1e9, nil
			for _, pp in ipairs(ppos) do
				local dd = math.sqrt((pp.X - cx) ^ 2 + (pp.Z - cz) ^ 2)
				if dd < nearDist then nearDist, nearPos = dd, pp end
			end
			local reacting = entry.reaction and tick() >= (entry.reactAt or 0) and tick() < (entry.reactionUntil or 0)
			if not reacting and not entry.walk and nearDist > 200 and (math.floor(t / 0.12) + ni) % 4 ~= 0 then
				continue -- perf: far idle NPCs at 1/4 rate
			end
			if not reacting and nearDist < 11 and tick() - (entry.waveAt or 0) > 14 then
				entry.waveAt = tick(); entry.reaction = "wave"; entry.reactAt = tick()
				entry.reactionUntil = tick() + 1.8; reacting = true
				npcSay(entry, entry.owner and "Hey! Face is looking good."
					or entry.role == "BunkMiner" and "Off shift? Table's free."
					or "Hey! TAKE A JOB has fresh contracts.", 2.8)
			end
			if entry.bubble then -- speech bubble near players only, toggle on change
				local show = entry.sayText and tick() >= (entry.sayAt or 0)
					and tick() < (entry.sayUntil or 0) and nearDist < 95
				local key = show and entry.sayText or nil
				if key ~= entry.sayShown then
					entry.sayShown = key
					entry.bubble.Enabled = key ~= nil
					if key then entry.bubbleLabel.Text = key end
				end
			end
			local kind = reacting and entry.reaction or nil
			if kind == "cheer" then bob += math.abs(math.sin(t * 9 + entry.phase)) * 0.5 end
			local lookYaw = 0
			if nearPos and nearDist < 20 then
				local want = math.atan2(nearPos.X - cx, nearPos.Z - cz) - math.rad(entry.ry)
				while want > math.pi do want -= math.pi * 2 end
				while want < -math.pi do want += math.pi * 2 end
				lookYaw = math.clamp(want, -0.85, 0.85)
			end
			local HEAD = { Head = true, Beard = true, BeardLong = true, EyeL = true, EyeR = true,
				BrowL = true, BrowR = true, Nose = true, EarL = true, EarR = true,
				CheekL = true, CheekR = true, SideburnL = true, SideburnR = true,
				GlassL = true, GlassR = true, GlassBridge = true, HatBrim = true, HatDome = true }
			for name, part in pairs(entry.parts) do
				local base = entry.base[name]
				if base then
					local rot = 0
					if name == "LegL" or name == "ShinL" or name == "ArmR" or name == "ForearmR" then rot = swing -- sweepA segmented follow
					elseif name == "LegR" or name == "ShinR" or name == "ArmL" or name == "ForearmL" then rot = -swing end
					local off = Vector3.new(dx, bob, dz)
					if kind == "cheer" and (name == "ArmL" or name == "ForearmL" or name == "HandL" or name == "CuffL"
						or name == "ArmR" or name == "ForearmR" or name == "HandR" or name == "CuffR") then
						off += Vector3.new(0, 2.2, 0)
					elseif kind == "wave" and (name == "ArmR" or name == "ForearmR" or name == "HandR" or name == "CuffR") then
						off += Vector3.new(math.sin(t * 11) * 0.35, 2.1, 0)
					elseif kind == "wince" and HEAD[name] then
						off += Vector3.new(math.sin(t * 26) * 0.14, -0.18, 0)
					end
					local cf = (base + off) * CFrame.Angles(rot, 0, 0)
					if HEAD[name] and lookYaw ~= 0 then
						local center = Vector3.new(cx, cf.Position.Y, cz)
						cf = (CFrame.new(center) * CFrame.Angles(0, lookYaw, 0)
							* CFrame.new(-center)) * cf
					end
					part.CFrame = cf
				end
			end
		end
		-- pair chatter: the two street walkers swap lines when they cross
		do
			local walkers = {}
			for _, e2 in ipairs(npcs) do if e2.walk and not e2.owner then table.insert(walkers, e2) end end
			if #walkers >= 2 then
				local a, b = walkers[1], walkers[2]
				local function wpos(e2)
					local w = e2.walk
					local cycle = (t * w.speed + e2.phase * 0.1) % 2
					local frac = cycle < 1 and cycle or 2 - cycle
					return w.x1 + (w.x2 - w.x1) * frac, w.z1 + (w.z2 - w.z1) * frac
				end
				local ax, az = wpos(a); local bx, bz = wpos(b)
				if (ax - bx) ^ 2 + (az - bz) ^ 2 < 18 * 18 and tick() - (a.chatterAt or 0) > 30 then
					a.chatterAt = tick(); b.chatterAt = tick()
					local pairs2 = {
						{ "Goldmother pay still the best?", "If the roof lets you keep it." },
						{ "Bunkhouse stove's lit again.", "About time. Cards tonight?" },
						{ "Assayer raised copper today.", "Then my cart's rolling twice." },
						{ "Heard dust in chamber three.", "Shore it or run. No third option." },
					}
					local pair = pairs2[1 + math.floor(tick() / 30) % #pairs2]
					npcSay(a, pair[1], 3.6)
					b.sayText = pair[2]; b.sayAt = tick() + 3.8; b.sayUntil = tick() + 7.4
				end
			end
		end
		for _, drip in ipairs(drips) do
			drip.y -= drip.speed * 0.12
			if drip.y < 0.4 then drip.y = drip.top end
			local p = drip.part.Position
			drip.part.CFrame = CFrame.new(p.X, drip.y, p.Z)
		end
		for _, inst in ipairs(activeInstances) do
			for zoneIdx, u in pairs(inst.unstable) do
				if not inst.shored[zoneIdx] then
					local warning = inst.warning and inst.warning.zone == zoneIdx
					local pulse = warning and (0.05 + 0.3 * math.abs(math.sin(t * 9)))
						or (0.4 + 0.25 * math.sin(t * 2.4))
					for _, seg in ipairs(u.ring) do seg.Transparency = pulse end
					for _, gpart in ipairs(u.ghost) do
						gpart.Transparency = 0.62 + 0.18 * math.sin(t * 3)
					end
				end
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		for player, d in pairs(playerData) do
			if d.drillHeat > 0 and tick() - d.lastDrill > 1.2 then
				d.drillHeat = math.max(0, d.drillHeat - 22)
			end
			local stats = player:FindFirstChild("leaderstats")
			if stats then
				local c = stats:FindFirstChild("Coins")
				local l = stats:FindFirstChild("Level")
				if c then c.Value = d.coins end
				if l then l.Value = d.level end
			end
		end
		for player, d in pairs(playerData) do
			local root = hrp(player)
			if root and root.Position.Y < -25 then
				if d.ridingCart then CONFIG.cartRideExit(player, false, true) end
				teleport(player, d.instance and d.instance.spawnWorld or CONFIG.HubSpawn)
				toast(player, "Back on solid ground - progress is saved.")
			end
		end
		-- round 6 cart auto-return (OFF default: AutoReturnSeconds=0)
		if CONFIG.Vehicle.AutoReturnSeconds > 0 then
			for _, inst in ipairs(activeInstances) do
				local cart = inst.cart
				if cart and cart.state == "idle" and not cart.rider and not cart.passenger
					and cart.idleSince and tick() - cart.idleSince >= CONFIG.Vehicle.AutoReturnSeconds
					and math.abs(cart.z - inst.stops[1].z) > 2 then
					cart.state = "called"
					cart.stopIdx = 1
					CONFIG.coopToast(inst, "Cart auto-returning to stop 1.")
					animateCart(inst, inst.originX, inst.stops[1].z, function()
						cart.state = "idle"
						cart.idleSince = tick()
						CONFIG.coopBroadcast(inst)
					end)
				end
			end
		end
		-- cave-in scheduler
		for _, inst in ipairs(activeInstances) do
			local player = inst.owner
			local root = hrp(player)
			local function anyMemberNear(cx, cz, r)
				for _, m in ipairs(CONFIG.coopMemberList(inst)) do
					local mr = hrp(m)
					if mr and math.abs(mr.Position.X - cx) < r and math.abs(mr.Position.Z - cz) < r then
						return true
					end
				end
				return false
			end
			if inst.warning then
				if not inst.warning.midWarned and tick() >= inst.warning.at - 3.5 then
					inst.warning.midWarned = true
					local mc = inst.unstable[inst.warning.zone].center
					R.SwingFX:FireAllClients(player, Vector3.new(mc.x, 10, mc.z), "warning", inst.def.ore)
					CONFIG.coopToast(inst, "ROCK IS FALLING -- GET OUT OF THE RED RING NOW!")
				end
				if tick() >= inst.warning.at then
					local zone = inst.warning.zone
					inst.warning = nil
					inst.nextCaveIn = tick() + rng:NextNumber(80, 125)
					inst.perfectsInZone[zone] = 0
					local c = inst.unstable[zone].center
					-- falling rock debris
					setOff(inst.originX, inst.originZ)
					local prevWorld = world
					world = inst.folder
					for i = 1, 9 do
						rockCluster(inst.folder, c.x - inst.originX + rng:NextNumber(-13, 13),
							rng:NextNumber(0.6, 2.2), c.z + rng:NextNumber(-13, 13),
							rng:NextNumber(1.6, 3.2), PALETTE_BY_ORE[inst.def.ore],
							rng:NextInteger(1, 99999), { count = 6, collide = true })
					end
					setOff(0, 0)
					world = prevWorld
					R.SwingFX:FireAllClients(player, Vector3.new(c.x, 8, c.z), "cavein", inst.def.ore)
					local caught = {}
					for _, m in ipairs(CONFIG.coopMemberList(inst)) do
						local mr = hrp(m)
						if mr and math.abs(mr.Position.X - c.x) < 19 and math.abs(mr.Position.Z - c.z) < 19 then
							table.insert(caught, m)
						end
					end
					if #caught > 0 then
						-- shared backpack: half lost ONCE total, not per member
						local lost = math.ceil(inst.backpack / 2)
						inst.backpack -= lost
						for _, m in ipairs(caught) do
							if playerData[m] and playerData[m].ridingCart then
								CONFIG.cartRideExit(m, false, true)
							end
							teleport(m, Vector3.new(c.x, 3.2, c.z + 26))
							toast(m, string.format(
								"CAVE-IN! You scrambled out and dropped %d chunks by your feet - pick them back up. Shore that zone up!", lost))
						end
						for _ = 1, lost do spawnLooseChunk(inst, Vector3.new(c.x, 1, c.z + 26)) end
					else
						CONFIG.coopToast(inst, "The unstable roof came down -- good thing you were clear of it.")
					end
						-- buried faces regain a little rock
					for _, node in ipairs(inst.nodes) do
						if node.zone == zone and not node.cleared then
							for _, weak in ipairs(node.weak) do
								weak.hp = math.min(weak.maxHp, weak.hp + weak.maxHp * 0.15)
								weak.announced = weak.hp <= 0
							end
							node.hp = 0
							for _, w in ipairs(node.weak) do node.hp += math.max(0, w.hp) end
							applyNodeVisual(node)
						end
					end
					snapshotProgress(player)
					CONFIG.coopBroadcast(inst)
				end
			elseif tick() >= inst.nextCaveIn then
				-- pick an unshored unstable zone the player is working
				local candidates = {}
				for zoneIdx in pairs(inst.unstable) do
					if not inst.shored[zoneIdx] then table.insert(candidates, zoneIdx) end
				end
				if #candidates == 0 then
					inst.nextCaveIn = tick() + 60
				else
					local zone = candidates[rng:NextInteger(1, #candidates)]
					local c = inst.unstable[zone].center
					local near = anyMemberNear(c.x, c.z, 30)
					local hammered = (inst.perfectsInZone[zone] or 0) >= 6
					if hammered and not near and not anyMemberNear(c.x, c.z, 48) then
						-- worked hard but player already left: warn, don't punish empty rock
					inst.nextCaveIn = tick() + 25
					toastThrottled(player, "roofHint", "The roof groans over " ..
						(inst.def.kind == "cave" and "chamber " or "zone ") .. zone ..
						" - shore it up with timbers before you work it again.")
				elseif near or hammered then
						inst.warning = { zone = zone, at = tick() + 7, midWarned = false }
						npcReact(inst, "wince", 3, "warning")
					CONFIG.coopToast(inst, "DUST FROM THE ROOF in " ..
						(inst.def.kind == "cave" and "chamber " or "zone ") .. zone ..
						" -- CAVE-IN IN 7s! Run toward the entrance, out of the red ring!")
						R.SwingFX:FireAllClients(player, Vector3.new(c.x, 10, c.z), "warning", inst.def.ore)
						CONFIG.coopBroadcast(inst)
					else
						inst.nextCaveIn = tick() + 18
					end
				end
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(CONFIG.AutosaveInterval)
		for player, d in pairs(playerData) do
			if d.instance then snapshotProgress(player) end
			savePlayer(player, true)
		end
	end
end)

---------------------------------------------------------------- WORLD INIT
Lighting.ClockTime = 15.2 -- warm afternoon (interior/entry readability pass)
Lighting.Brightness = 2.2
Lighting.Ambient = rgb(132, 124, 112) -- warm floor: interiors never read dark
Lighting.OutdoorAmbient = rgb(140, 134, 126)
Lighting.FogColor = rgb(196, 178, 158)
Lighting.FogStart = 260
Lighting.FogEnd = 780
Lighting.GlobalShadows = true
local atmosphere = Instance.new("Atmosphere")
atmosphere.Density = 0.32
atmosphere.Offset = 0.25
atmosphere.Color = rgb(214, 196, 172)
atmosphere.Decay = rgb(120, 104, 92)
atmosphere.Glare = 0.35
atmosphere.Haze = 1.6
atmosphere.Parent = Lighting
local bloom = Instance.new("BloomEffect")
bloom.Intensity = 0.28
bloom.Size = 24
bloom.Threshold = 0.95
bloom.Parent = Lighting
local cc = Instance.new("ColorCorrectionEffect")
cc.Saturation = 0.14 -- visual pass: was +0.43, neon over saturated palette
cc.Contrast = 0.06
cc.Brightness = 0.05
cc.TintColor = rgb(255, 244, 228)
cc.Parent = Lighting
local sun = Instance.new("SunRaysEffect")
sun.Intensity = 0.08
sun.Spread = 0.7
sun.Parent = Lighting

---------------------------------------------------------------- R9 SPAWN DENSITY
-- Spawn-eye already dense centre; flanks/foreground edges were thin.
-- Pines, lantern posts (emissive, no PointLight), ore cart, fence,
-- crates/barrels, horizon cabins. Centre lane kept clear. ~220 cap.
if false then -- hub-compact: spawn-density OFF
	local g = Instance.new("Model"); g.Name = "SpawnDensityR9"; g.Parent = world
	for _, t in ipairs({ { -24, 76, 1.15 }, { 26, 78, 1.1 }, { -40, 64, 1.3 }, { 44, 62, 1.25 },
		{ -34, 92, 1.4 }, { 38, 94, 1.35 } }) do pine(g, t[1], t[2], t[3], 9100 + t[1]) end
	for _, l in ipairs({ { -13, 70 }, { 15, 70 }, { -20, 52 }, { 30, 52 } }) do
		box(g, "R9LampPost", 0.55, 8.6, 0.55, l[1], 4.3, l[2], rgb(70, 52, 36), Enum.Material.Wood, { collide = true })
		box(g, "R9LampArm", 2.4, 0.4, 0.4, l[1] + (l[1] < 0 and 1.1 or -1.1), 8.5, l[2], rgb(70, 52, 36), Enum.Material.Wood)
		lantern(g, l[1] + (l[1] < 0 and 2.1 or -2.1), 7.3, l[2], false, 8.5)
	end
	-- ore cart foreground-left: tub, wheels, rails stub, ore load
	do
		local cx, cz = -19, 60
		box(g, "R9CartTub", 6.4, 2.2, 3.6, cx, 2.2, cz, rgb(96, 70, 44), Enum.Material.WoodPlanks, { collide = true, ry = 18 })
		box(g, "R9CartRim", 6.8, 0.45, 4.0, cx, 3.45, cz, rgb(70, 52, 36), Enum.Material.Wood, { ry = 18 })
		for i = 1, 6 do ball(g, "R9CartOre", 1.5, 1.1, 1.4, cx - 2.2 + (i % 3) * 2.2, 3.8, cz - 0.8 + math.floor(i / 3) * 1.6,
			i % 2 == 0 and rgb(196, 150, 60) or rgb(96, 98, 108), Enum.Material.Rock, { ry = i * 37 }) end
		for _, wx in ipairs({ -2.3, 2.3 }) do for _, wz in ipairs({ -1.9, 1.9 }) do
			cyl(g, "R9CartWheel", 0.5, 1.7, cx + wx, 0.85, cz + wz, rgb(52, 44, 38), Enum.Material.Metal, { rx = 90 })
		end end
		rails(g, cx - 9, cz + 4.5, cx + 9, cz - 1.5, 0)
	end
	for _, c in ipairs({ { 24, 62 }, { 27.4, 62.4 }, { -30, 52 } }) do crate(g, c[1], c[2], 0, 2.8, 14) end
	barrel(g, 31, 60, 0); barrel(g, -33, 56, 0); barrel(g, 21, 86, 0)
	for x = -52, 52, 6.5 do -- split-rail fence south, centre gap
		if math.abs(x) > 9 then box(g, "R9FencePost", 0.6, 3.6, 0.6, x, 1.8, 102, rgb(96, 70, 46), Enum.Material.Wood, { collide = true, rz = (x % 13 == 0) and 4 or -3 }) end
	end
	for _, ry in ipairs({ 1.2, 2.6 }) do
		box(g, "R9FenceRail", 42, 0.4, 0.3, -31, ry, 102, rgb(122, 88, 56), Enum.Material.Wood, { rz = 1.5 })
		box(g, "R9FenceRail", 42, 0.4, 0.3, 31, ry, 102, rgb(122, 88, 56), Enum.Material.Wood, { rz = -1.5 })
	end
	for _, cab in ipairs({ { -96, -128 }, { -30, -136 }, { 110, -124 } }) do
		box(g, "R9Cabin", 24, 11, 17, cab[1], 5.5, cab[2], rgb(140, 104, 76), Enum.Material.WoodPlanks, { collide = true })
		wedge(g, "R9CabinRoof", 27, 6, 20, cab[1], 14, cab[2], rgb(96, 64, 48), Enum.Material.WoodPlanks, {})
		for _, wx in ipairs({ -7, 0, 7 }) do box(g, "R9CabinWindow", 3.2, 3.8, 0.3, cab[1] + wx, 6, cab[2] + 8.65,
			rgb(255, 220, 150), Enum.Material.Glass, { shadow = false, decor = true }) end
	end
end


if false then -- hub-compact: R9b barrels/sign OFF
	local g = Instance.new("Model"); g.Name = "SpawnDensityR9b"; g.Parent = world
	barrel(g, 19, 72, 0); barrel(g, 21.6, 73.5, 0); crate(g, 17, 75, 0, 2.8, -12)
	box(g, "R9SignPost", 0.55, 8.4, 0.55, -8, 4.2, 56, rgb(84, 60, 40), Enum.Material.Wood, { collide = true })
	sign(g, "JOBS ->", 9, 2.2, -8, 7.8, 56, 0, rgb(96, 70, 44), rgb(250, 232, 190))
end


---------------------------------------------------------------- DETAIL WAVE D1 (2026-12-31 worker D)
-- Vibrant spawn/street dressing: striped shop awnings, flower beds,
-- sample stall, pennant strings, gem planters. All non-collidable,
-- query=false so dressing never eats a click or blocks a walk lane.
do
	local g = Instance.new("Model"); g.Name = "DetailD1"; g.Parent = world
	local D = { shadow = false, decor = true, query = false }
	local function awningRow(cx, cz, width, colA, colB)
		local n = math.floor(width / 2.2)
		for i = 0, n - 1 do
			box(g, "D1Awning", 2.25, 0.3, 6.8, cx - width / 2 + 1.1 + i * 2.2, 9.2, cz,
				i % 2 == 0 and colA or colB, Enum.Material.Fabric,
				{ rx = 16, shadow = false, decor = true, query = false })
			ball(g, "D1AwningScallop", 2.1, 1.0, 0.5, cx - width / 2 + 1.1 + i * 2.2, 8.25, cz + 3.25,
				i % 2 == 0 and colA or colB, Enum.Material.Fabric, D)
		end
		for _, s in ipairs({ -1, 1 }) do
			cyl(g, "D1AwningPole", 8.4, 0.42, cx + s * (width / 2 - 0.4), 4.2, cz + 3.1,
				rgb(96, 66, 40), Enum.Material.Wood, D)
		end
	end
	awningRow(-34, 15.5, 24, rgb(230, 90, 60), rgb(255, 248, 232)) -- outfitters
	awningRow(34, 12.5, 22, rgb(26, 150, 150), rgb(255, 248, 232)) -- assayer
	-- flower beds flanking the spawn lane (soil mound, stems, blooms)
	local bloomCols = { rgb(255, 90, 120), rgb(255, 190, 40), rgb(150, 100, 255),
		rgb(255, 120, 60), rgb(90, 200, 255) }
	for bi, bed in ipairs({ { -12.5, 53 }, { -14, 43 }, { 23, 53 }, { 25, 43 }, { -13, 70 }, { 24, 70 } }) do
		cyl(g, "D1BedSoil", 0.7, 6.4, bed[1], 0.35, bed[2], rgb(92, 64, 42), Enum.Material.Ground, D)
		cyl(g, "D1BedRim", 0.9, 6.9, bed[1], 0.3, bed[2], rgb(150, 116, 78), Enum.Material.WoodPlanks, D)
		for i = 1, 9 do
			local a = i / 9 * math.pi * 2 + bi
			local fx, fz = bed[1] + math.cos(a) * 2.1, bed[2] + math.sin(a) * 2.1
			cyl(g, "D1Stem", 1.5, 0.16, fx, 1.15, fz, rgb(52, 140, 70), Enum.Material.Grass, D)
			ball(g, "D1Bloom", 0.95, 0.8, 0.95, fx, 2.0, fz, bloomCols[(i + bi) % 5 + 1],
				Enum.Material.SmoothPlastic, D)
			ball(g, "D1Leaf", 1.1, 0.5, 0.7, fx + 0.5, 1.0, fz, rgb(70, 170, 90), Enum.Material.Grass, D)
		end
		ball(g, "D1BloomCore", 1.3, 1.0, 1.3, bed[1], 2.2, bed[2], bloomCols[bi % 5 + 1],
			Enum.Material.SmoothPlastic, D)
	end
	-- ore-sample stall, left flank of the lane
	do
		local sx, sz = -21.5, 39
		for _, px in ipairs({ sx - 5, sx + 5 }) do
			cyl(g, "D1StallPole", 8.6, 0.5, px, 4.3, sz + 2.4, rgb(96, 66, 40), Enum.Material.Wood, D)
			cyl(g, "D1StallPole", 8.6, 0.5, px, 4.3, sz - 2.4, rgb(96, 66, 40), Enum.Material.Wood, D)
		end
		for i = 0, 5 do
			box(g, "D1StallCanopy", 2.0, 0.3, 7.2, sx - 5 + i * 2.0, 9.0, sz,
				i % 2 == 0 and rgb(255, 170, 40) or rgb(255, 248, 232), Enum.Material.Fabric,
				{ rx = 12, shadow = false, decor = true, query = false })
		end
		box(g, "D1StallCounter", 11, 0.5, 4.4, sx, 2.2, sz, rgb(196, 132, 72), Enum.Material.WoodPlanks, D)
		box(g, "D1StallFront", 11, 2.0, 0.4, sx, 1.1, sz + 2.1, rgb(150, 104, 62), Enum.Material.WoodPlanks, D)
		for i, kind in ipairs({ "coal", "copper", "gold", "gem" }) do
			oreChunkModel(g, kind, sx - 3.9 + i * 2.6, 2.9, sz, 1.15, 9700 + i)
		end
		sign(g, "ORE SAMPLES", 8, 1.8, sx, 6.6, sz + 2.7, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	end
	-- pennant strings across the street + spawn lane
	for _, row in ipairs({ { -22, 22, 34, 13 }, { -14, 20, 52, 12.6 } }) do
		for i = 0, 12 do
			local t = i / 12
			local x = row[1] + (row[2] - row[1]) * t
			local y = row[4] - math.sin(t * math.pi) * 1.6
			wedge(g, "D1Pennant", 1.15, 1.55, 0.14, x, y - 1.0, row[3],
				bloomCols[i % 5 + 1], Enum.Material.Fabric,
				{ rx = 180, ry = 90, shadow = false, decor = true, query = false })
			if i < 12 then
				local t2 = (i + 0.5) / 12
				box(g, "D1PennantRope", (row[2] - row[1]) / 12, 0.09, 0.09,
					row[1] + (row[2] - row[1]) * t2, row[4] - math.sin(t2 * math.pi) * 1.6, row[3],
					rgb(70, 54, 38), Enum.Material.Fabric, D)
			end
		end
	end
	-- gem crystal planters flanking the spawn arch
	for _, px in ipairs({ -14.5, 14.5 }) do
		cyl(g, "D1Planter", 1.6, 4.6, px, 0.8, 68, rgb(120, 92, 64), Enum.Material.WoodPlanks, D)
		for i = 1, 5 do
			local a = i / 5 * math.pi * 2
			wedge(g, "D1Crystal", 0.9, 2.6 + (i % 3) * 0.7, 0.9,
				px + math.cos(a) * 1.1, 2.4, 68 + math.sin(a) * 1.1,
				i % 2 == 0 and rgb(90, 230, 255) or rgb(190, 120, 255), Enum.Material.Neon,
				{ ry = i * 40, rz = (i % 2 == 0 and 14 or -14), shadow = false, decor = true, query = false, noJitter = true })
		end
	end
end

---------------------------------------------------------------- DETAIL WAVE D2 (worker D)
-- D1 render critique fixes are in D1 block edits; D2 = bright assayer
-- interior (posters/shelf/lanterns/rug/plant) + horizon water tower,
-- windmill, street flower scatter + puddles. Non-collidable decor.
do
	local g = Instance.new("Model"); g.Name = "DetailD2"; g.Parent = world
	local D = { shadow = false, decor = true, query = false }
	-- assayer interior: back wall z=-10.6, room x 19..49, z -11..11
	for i, px in ipairs({ 24, 34, 44 }) do
		box(g, "D2PosterFrame", 5.2, 6.4, 0.25, px, 6.6, -10.35, rgb(96, 66, 40), Enum.Material.Wood, D)
		box(g, "D2Poster", 4.5, 5.7, 0.3, px, 6.6, -10.3,
			({ rgb(255, 240, 210), rgb(210, 240, 235), rgb(255, 226, 200) })[i], Enum.Material.SmoothPlastic, D)
		wedge(g, "D2PosterGem", 2.0, 2.6, 0.35, px, 7.2, -10.1,
			({ rgb(90, 230, 255), rgb(255, 190, 40), rgb(190, 120, 255) })[i], Enum.Material.Neon,
			{ rz = 45, shadow = false, decor = true, query = false, noJitter = true })
		box(g, "D2PosterBar", 3.4, 0.5, 0.35, px, 4.6, -10.1, rgb(70, 54, 38), Enum.Material.Wood, D)
	end
	for i, pz in ipairs({ -6, 1, 8 }) do -- left wall posters
		box(g, "D2SideFrame", 0.25, 5.6, 4.6, 19.7, 6.4, pz, rgb(96, 66, 40), Enum.Material.Wood, D)
		box(g, "D2SidePoster", 0.3, 4.9, 3.9, 19.75, 6.4, pz,
			({ rgb(255, 226, 200), rgb(220, 245, 215), rgb(255, 240, 210) })[i], Enum.Material.SmoothPlastic, D)
		ball(g, "D2SideOre", 0.4, 1.7, 1.7, 19.95, 6.9, pz,
			({ rgb(255, 170, 40), rgb(90, 200, 120), rgb(90, 180, 255) })[i], Enum.Material.Neon, D)
	end
	-- shelf with sample jars, right back corner
	for lvl = 0, 2 do
		box(g, "D2Shelf", 9, 0.35, 1.8, 43.5, 3.2 + lvl * 2.4, -9.6, rgb(150, 104, 62), Enum.Material.WoodPlanks, D)
		for j = 0, 4 do
			cyl(g, "D2Jar", 1.5, 1.0, 40.2 + j * 1.7, 4.15 + lvl * 2.4, -9.6,
				rgb(210, 235, 240), Enum.Material.Glass, { transp = 0.35, shadow = false, decor = true, query = false })
			ball(g, "D2JarOre", 0.7, 0.6, 0.7, 40.2 + j * 1.7, 3.85 + lvl * 2.4, -9.6,
				({ rgb(60, 60, 66), rgb(200, 120, 60), rgb(255, 190, 40), rgb(90, 230, 255), rgb(190, 120, 255) })[(j + lvl) % 5 + 1],
				Enum.Material.Neon, D)
			cyl(g, "D2JarLid", 0.25, 1.1, 40.2 + j * 1.7, 5.0 + lvl * 2.4, -9.6,
				rgb(196, 64, 52), Enum.Material.Metal, D)
		end
	end
	-- colourful paper lanterns (emissive, no PointLight) + cords
	for i, lx in ipairs({ 25, 31, 37, 43 }) do
		cyl(g, "D2LanternCord", 2.2, 0.09, lx, 11.2, -3, rgb(50, 40, 32), Enum.Material.Fabric, D)
		ball(g, "D2PaperLantern", 1.5, 1.3, 1.5, lx, 9.6, -3,
			({ rgb(255, 120, 90), rgb(255, 200, 80), rgb(110, 220, 170), rgb(120, 190, 255) })[i],
			Enum.Material.Neon, { shadow = false, decor = true, query = false, noJitter = true, transp = 0.12 })
	end
	for _, px in ipairs({ 21.5, 46.5 }) do
		cyl(g, "D2PlantPot", 1.8, 2.2, px, 0.9, 8.5, rgb(200, 100, 60), Enum.Material.Concrete, D)
		for i = 1, 6 do
			local a = i / 6 * math.pi * 2
			wedge(g, "D2PlantLeaf", 0.7, 2.6, 0.25, px + math.cos(a) * 0.8, 2.8, 8.5 + math.sin(a) * 0.8,
				rgb(60, 180, 100), Enum.Material.Grass,
				{ ry = math.deg(a), rz = 24, shadow = false, decor = true, query = false })
		end
	end
	box(g, "D2WainscotStripe", 29, 0.5, 0.2, 34, 3.4, -10.45, rgb(26, 150, 150), Enum.Material.Wood, D)
	-- horizon: water tower (left) + windmill (right), pennant caps
	do
		local tx, tz = -118, -92
		for _, s in ipairs({ -1, 1 }) do for _, t in ipairs({ -1, 1 }) do
			cyl(g, "D2TowerLeg", 30, 1.1, tx + s * 6, 15, tz + t * 6, rgb(110, 80, 54), Enum.Material.Wood, D)
		end end
		cyl(g, "D2TowerTank", 13, 17, tx, 36, tz, rgb(196, 120, 70), Enum.Material.WoodPlanks, D)
		for i = 0, 3 do cyl(g, "D2TowerBand", 0.8, 17.5, tx, 31 + i * 3.4, tz, rgb(80, 62, 48), Enum.Material.Metal, D) end
		wedge(g, "D2TowerRoof", 19, 6, 19, tx, 45.5, tz, rgb(180, 70, 50), Enum.Material.WoodPlanks, D)
		sign(g, "COPPER CREEK", 15, 3, tx, 36, tz + 8.8, 0, rgb(120, 70, 40), rgb(255, 240, 210))
		local wx, wz = 128, -86
		wedge(g, "D2MillBody", 13, 30, 13, wx, 15, wz, rgb(240, 228, 200), Enum.Material.Concrete, D)
		wedge(g, "D2MillRoof", 15, 7, 15, wx, 33.5, wz, rgb(90, 160, 200), Enum.Material.Slate, D)
		for i = 0, 3 do
			local a = math.rad(i * 90 + 24)
			box(g, "D2MillBlade", 2.6, 17, 0.35, wx + math.cos(a) * 8.5, 30 + math.sin(a) * 8.5, wz + 7.4,
				rgb(255, 248, 232), Enum.Material.Fabric,
				{ rz = math.deg(a) - 90, shadow = false, decor = true, query = false })
		end
		ball(g, "D2MillHub", 2.4, 2.4, 2.4, wx, 30, wz + 7.6, rgb(196, 64, 52), Enum.Material.Metal, D)
	end
	-- street-edge flower scatter + reflective puddles
	local cols = { rgb(255, 90, 120), rgb(255, 190, 40), rgb(150, 100, 255), rgb(255, 255, 255) }
	for i = 1, 36 do
		local side = i % 2 == 0 and -1 or 1
		local fx = side * (13 + (i * 37 % 9))
		local fz = 16 + (i * 53 % 46)
		ball(g, "D2StreetBloom", 0.8, 0.65, 0.8, fx, 0.75, fz, cols[i % 4 + 1], Enum.Material.SmoothPlastic, D)
		ball(g, "D2StreetTuft", 1.5, 0.8, 1.5, fx + side * 0.8, 0.4, fz + 0.6, rgb(80, 160, 84), Enum.Material.Grass, D)
	end
	for _, pp in ipairs({ { -9, 40 }, { 18, 30 }, { -18, 24 }, { 14, 62 } }) do
		cyl(g, "D2Puddle", 0.12, 4.2, pp[1], 0.14, pp[2], rgb(140, 200, 235), Enum.Material.Glass,
			{ transp = 0.3, refl = 0.5, shadow = false, decor = true, query = false })
	end
end

---------------------------------------------------------------- DETAIL WAVE D3 (worker D)
-- Plaza dressing (lantern string; board awning/queue removed Jan 1),
-- street benches/planters, pickaxe rack, wheelbarrow, string lights.
do
	local g = Instance.new("Model"); g.Name = "DetailD3"; g.Parent = world
	local D = { shadow = false, decor = true, query = false }
	-- lantern string over plaza
	for i = 0, 8 do
		local t = i / 8
		local x = 6 + t * 20
		local y = 13.4 - math.sin(t * math.pi) * 1.4
		ball(g, "D3PlazaLantern", 1.15, 1.0, 1.15, x, y, 50,
			({ rgb(255, 170, 60), rgb(255, 110, 90), rgb(110, 220, 170), rgb(120, 190, 255) })[i % 4 + 1],
			Enum.Material.Neon, { shadow = false, decor = true, query = false, noJitter = true })
	end
	-- street benches + planters (flanks, off lane)
	for _, b in ipairs({ { -18, 28, 0 }, { 20, 24, 0 }, { -20, 62, 0 }, { 30, 64, 0 } }) do
		box(g, "D3BenchSeat", 6.4, 0.45, 2.0, b[1], 1.7, b[2], rgb(160, 112, 68), Enum.Material.WoodPlanks, D)
		box(g, "D3BenchBack", 6.4, 1.8, 0.35, b[1], 2.9, b[2] - 1.0, rgb(140, 96, 58), Enum.Material.WoodPlanks, D)
		for _, s in ipairs({ -1, 1 }) do
			box(g, "D3BenchLeg", 0.5, 1.6, 1.7, b[1] + s * 2.7, 0.8, b[2], rgb(80, 62, 48), Enum.Material.Metal, D)
		end
		cyl(g, "D3BenchPlanter", 1.5, 2.6, b[1] + 4.6, 0.75, b[2], rgb(200, 100, 60), Enum.Material.Concrete, D)
		ball(g, "D3BenchShrub", 2.3, 1.7, 2.3, b[1] + 4.6, 2.1, b[2], rgb(64, 165, 92), Enum.Material.Grass, D)
		for i = 1, 5 do
			local a = i / 5 * math.pi * 2
			ball(g, "D3BenchBloom", 0.55, 0.5, 0.55, b[1] + 4.6 + math.cos(a) * 0.95, 2.6,
				b[2] + math.sin(a) * 0.95,
				({ rgb(255, 90, 120), rgb(255, 190, 40), rgb(255, 255, 255) })[i % 3 + 1],
				Enum.Material.SmoothPlastic, D)
		end
	end
	-- pickaxe rack by outfitters front (-34, front z=14)
	do
		local rx, rz = -44, 17
		box(g, "D3RackBar", 9, 0.45, 0.45, rx, 4.6, rz, rgb(96, 66, 40), Enum.Material.Wood, D)
		box(g, "D3RackBar", 9, 0.45, 0.45, rx, 1.2, rz, rgb(96, 66, 40), Enum.Material.Wood, D)
		for _, s in ipairs({ -1, 1 }) do
			cyl(g, "D3RackPost", 5.4, 0.45, rx + s * 4.4, 2.7, rz, rgb(80, 56, 36), Enum.Material.Wood, D)
		end
		for i = 0, 4 do
			local px = rx - 3.4 + i * 1.7
			cyl(g, "D3RackPickHandle", 4.6, 0.3, px, 2.7, rz + 0.55, rgb(150, 104, 62), Enum.Material.Wood,
				{ rx = 14, shadow = false, decor = true, query = false })
			box(g, "D3RackPickHead", 2.2, 0.4, 0.4, px, 5.0, rz + 1.15,
				({ rgb(120, 122, 132), rgb(150, 156, 168), rgb(245, 196, 84), rgb(90, 180, 200), rgb(190, 120, 255) })[i + 1],
				Enum.Material.Metal, D)
		end
		sign(g, "PICKS", 6, 1.6, rx, 6.6, rz + 0.4, 0, rgb(64, 44, 28), rgb(250, 232, 190))
	end
	-- wheelbarrow + ore pile, street right flank
	do
		local wx, wz = 26, 34
		wedge(g, "D3BarrowTub", 4.6, 1.9, 3.2, wx, 1.9, wz, rgb(60, 160, 110), Enum.Material.Metal,
			{ ry = -24, shadow = false, decor = true, query = false })
		cyl(g, "D3BarrowWheel", 0.45, 1.7, wx + 2.2, 0.85, wz - 1.1, rgb(52, 44, 38), Enum.Material.Metal,
			{ rx = 90, shadow = false, decor = true, query = false })
		for _, s in ipairs({ -1, 1 }) do
			cyl(g, "D3BarrowHandle", 3.4, 0.28, wx - 2.6, 1.5, wz + s * 1.2, rgb(150, 104, 62),
				Enum.Material.Wood, { rz = 78, ry = -24, shadow = false, decor = true, query = false })
		end
		oreChunkModel(g, "gold", wx, 3.1, wz, 1.5, 9801)
		oreChunkModel(g, "copper", wx - 1.4, 3.0, wz + 0.8, 1.2, 9802)
	end
	-- string lights between street lamp posts (emissive bulbs)
	for _, row in ipairs({ { -20, 20, 26 }, { -18, 18, 44 } }) do
		for i = 0, 14 do
			local t = i / 14
			ball(g, "D3StringBulb", 0.62, 0.62, 0.62, row[1] + (row[2] - row[1]) * t,
				12.2 - math.sin(t * math.pi) * 1.8, row[3],
				({ rgb(255, 210, 110), rgb(255, 150, 90), rgb(150, 230, 200) })[i % 3 + 1],
				Enum.Material.Neon, { shadow = false, decor = true, query = false, noJitter = true })
		end
	end
end

---------------------------------------------------------------- DETAIL WAVE E2 (deep round)
-- Window displays, mesa + pine horizon layers. Decor, query=false.
do
	local g = Instance.new("Model"); g.Name = "DetailE2"; g.Parent = world
	local D = { shadow = false, decor = true, query = false }
	-- outfitters window display: pick silhouettes + ore jars in both windows
	for _, wx in ipairs({ -45, -23 }) do
		for i = -1, 1 do
			cyl(g, "E2WinPickHandle", 3.4, 0.22, wx + i * 1.1, 7.4, 14.9, rgb(150, 104, 62), Enum.Material.Wood,
				{ rx = 10, shadow = false, decor = true, query = false })
			box(g, "E2WinPickHead", 1.9, 0.34, 0.3, wx + i * 1.1, 9.0, 15.2,
				({ rgb(255, 196, 80), rgb(120, 220, 240), rgb(220, 140, 255) })[i + 2], Enum.Material.Neon, D)
		end
		cyl(g, "E2WinJar", 1.4, 1.0, wx + 1.9, 6.4, 14.9, rgb(210, 240, 245), Enum.Material.Glass,
			{ transp = 0.3, shadow = false, decor = true, query = false })
	end
	-- assayer window: gold scale pans silhouette (interior visible from street)
	for _, s in ipairs({ -1, 1 }) do
		cyl(g, "E2ScalePan", 0.3, 2.2, 34 + s * 3.2, 7.8, 12.9, rgb(255, 200, 90), Enum.Material.Metal, D)
		oreChunkModel(g, s < 0 and "gold" or "gem", 34 + s * 3.2, 8.5, 12.9, 1.0, 9900 + s)
	end
	box(g, "E2ScaleBeam", 8.6, 0.4, 0.4, 34, 9.6, 12.9, rgb(150, 110, 60), Enum.Material.Metal, D)
	-- horizon mesas (flat-top wedges, warm strata bands) + pine rows
	for mi, mesa in ipairs({ { -190, -170, 90, 34 }, { 40, -200, 120, 44 }, { 210, -160, 84, 30 } }) do
		ball(g, "E2Mesa", mesa[3], mesa[4], 46, mesa[1], mesa[4] / 4, mesa[2],
			({ rgb(214, 128, 84), rgb(198, 110, 78), rgb(226, 148, 92) })[mi], Enum.Material.Slate, D)
		for band = 1, 3 do
			ball(g, "E2MesaBand", mesa[3] * (1 - band * 0.22), 3.2, 47, mesa[1],
				mesa[4] * band / 4, mesa[2], rgb(240, 196, 140), Enum.Material.Slate, D)
		end
	end
	for i = 1, 26 do
		local px = -240 + i * 19 + (i % 3) * 4
		local pz = -128 - (i % 4) * 9
		cyl(g, "E2PineTrunk", 7, 1.1, px, 3.5, pz, rgb(96, 66, 42), Enum.Material.Wood, D)
		for lvl = 0, 2 do
			ball(g, "E2PineTop", 9 - lvl * 2.2, 5.5, 9 - lvl * 2.2, px, 9 + lvl * 4.2, pz,
				rgb(38, 128, 72), Enum.Material.Grass, D)
		end
	end
end

---------------------------------------------------------------- DETAIL WAVE F (deep round)
-- Ore pedestals on spawn lane, storefront hanging signs/flower boxes,
-- roofline flags + chimney smoke. Decor: query=false, no PointLights.
if false then -- hub-compact: DetailF pedestals/hanging signs OFF
	local g = Instance.new("Model"); g.Name = "DetailF"; g.Parent = world
	local D = { shadow = false, decor = true, query = false }
	local cols = { rgb(255,92,72), rgb(255,170,40), rgb(255,220,64),
		rgb(64,200,110), rgb(32,190,205), rgb(170,110,255) }
	-- F1: shaped-ore pedestals flanking spawn lane
	local ores = { { "coal", rgb(52,52,60) }, { "copper", rgb(220,130,70) },
		{ "gold", rgb(255,196,64) }, { "gem", rgb(90,225,255) } }
	for i, ore in ipairs(ores) do
		local pz = 58 - (i - 1) * 8
		box(g, "F_Pedestal", 3.4, 2.6, 3.4, -8.5, 1.3, pz, rgb(120,84,52), Enum.Material.WoodPlanks, D)
		box(g, "F_PedestalTrim", 3.8, 0.45, 3.8, -8.5, 2.8, pz, rgb(255,246,226), Enum.Material.Wood, D)
		box(g, "F_PedestalPanel", 3.5, 1.6, 0.25, -8.5, 1.5, pz + 1.8, cols[i], Enum.Material.Wood, D)
		box(g, "F_PedestalBase", 4.0, 0.5, 4.0, -8.5, 0.25, pz, rgb(96,66,40), Enum.Material.Wood, D)
		oreChunkModel(g, ore[1], -8.5, 4.0, pz, 1.7, 7100 + i)
		ball(g, "F_PedestalGlow", 0.8, 0.8, 0.8, -8.5, 5.6, pz, ore[2], Enum.Material.Neon, D)
		for j = 0, 3 do
			ball(g, "F_PedestalBloom", 0.7, 0.6, 0.7, -10.2 + j * 1.15, 0.75, pz + 2.3,
				cols[(i + j) % 6 + 1], Enum.Material.SmoothPlastic, D)
		end
	end
	-- colored runner strips down lane edges (arrows diagonal stays clear)
	for i = 0, 7 do
		box(g, "F_RunnerL", 2.4, 0.12, 2.7, -4.6, 0.32, 62 - i * 3.4,
			cols[i % 6 + 1], Enum.Material.Fabric, D)
		box(g, "F_RunnerR", 2.4, 0.12, 2.7, 5.2, 0.32, 62 - i * 3.4,
			cols[(i + 3) % 6 + 1], Enum.Material.Fabric, D)
	end
	-- F2: hanging perpendicular signs + flower boxes on north storefronts
	for i, bx in ipairs({ -34, 34, -96, 96, -150, 152 }) do
		box(g, "F_HangArm", 0.35, 0.35, 5.5, bx + 13, 11.5, 15.5, rgb(70,52,36), Enum.Material.Wood, D)
		box(g, "F_HangSign", 0.3, 3.6, 4.6, bx + 13, 9.2, 17.5, cols[i % 6 + 1], Enum.Material.WoodPlanks, D)
		ball(g, "F_HangOre", 0.5, 1.7, 1.7, bx + 13.25, 9.2, 17.5,
			rgb(255,246,226), Enum.Material.Neon, D)
		for j = 0, 3 do
			box(g, "F_FlowerBox", 3.6, 0.9, 1.1, bx - 9 + j * 6, 4.6, 14.6,
				rgb(150,90,55), Enum.Material.WoodPlanks, D)
			ball(g, "F_FlowerTop", 3.2, 1.1, 1.3, bx - 9 + j * 6, 5.5, 14.6,
				rgb(64,175,92), Enum.Material.Grass, D)
			ball(g, "F_Flower", 0.75, 0.65, 0.75, bx - 9.8 + j * 6, 6.15, 14.9,
				cols[(i + j) % 6 + 1], Enum.Material.SmoothPlastic, D)
			ball(g, "F_Flower", 0.75, 0.65, 0.75, bx - 8.2 + j * 6, 6.15, 14.3,
				cols[(i + j + 2) % 6 + 1], Enum.Material.SmoothPlastic, D)
		end
	end
	-- F3: roofline flags + chimney smoke puffs + ridge caps
	for i, bx in ipairs({ -34, 34, -96, 96, -150, 152, -70, 78 }) do
		local bz = (bx == -70 or bx == 78) and 74 or 2
		cyl(g, "F_FlagPole", 9, 0.4, bx, 19.5, bz, rgb(80,62,48), Enum.Material.Wood, D)
		for j = 0, 2 do
			box(g, "F_RoofFlag", 4.6 - j * 0.8, 1.1, 0.18, bx + 2.5 - j * 0.4, 23 - j * 1.25, bz,
				cols[(i + j) % 6 + 1], Enum.Material.Fabric, D)
		end
		ball(g, "F_FlagBall", 1.0, 1.0, 1.0, bx, 24.3, bz, rgb(255,196,64), Enum.Material.Metal, D)
	end
	for _, cp in ipairs({ { 104, 8 }, { -58, -2 }, { 160, 8 } }) do
		box(g, "F_Chimney", 2.6, 6.5, 2.6, cp[1], 17, cp[2], rgb(170,90,70), Enum.Material.Brick, D)
		box(g, "F_ChimneyCap", 3.2, 0.6, 3.2, cp[1], 20.4, cp[2], rgb(90,70,58), Enum.Material.Concrete, D)
		for i = 0, 4 do
			ball(g, "F_Smoke", 2.2 + i * 0.9, 1.9 + i * 0.7, 2.2 + i * 0.9,
				cp[1] + i * 1.7, 22 + i * 2.1, cp[2] - i * 0.5,
				rgb(245,246,248), Enum.Material.Snow,
				{ shadow = false, decor = true, query = false, transp = 0.25 + i * 0.1, noJitter = true })
		end
	end
	-- F3b: large plaza/street medallions (aerial ground read pale)
	for i, mp in ipairs({ { 0, 52, 15 }, { 16, 52, 13 }, { -30, 30, 17 },
			{ 34, 30, 17 }, { -80, 30, 19 }, { 84, 30, 19 }, { 0, 84, 16 } }) do
		ball(g, "F_Medallion", mp[3], 0.35, mp[3] * 0.72, mp[1], 0.22, mp[2],
			cols[i % 6 + 1], Enum.Material.Cobblestone, D)
		ball(g, "F_MedallionCore", mp[3] * 0.55, 0.4, mp[3] * 0.4, mp[1], 0.28, mp[2],
			rgb(255,246,226), Enum.Material.Cobblestone, D)
	end
	print("DEEPF mining detail wave done")
end

buildHub()
for _, def in ipairs(JOB_DEFS) do
	print(string.format("JOBSTATS id=%s tier=%s kind=%s ore=%s nodes=%d hp=%d yield=%d pay=%d zones=%d",
		def.id, def.tier, def.kind, def.ore, def.nodes, def.hp, def.yield, def.pay, def.zones))
end
print("Mining Simulator server ready. Hub parts=" .. partCount)

-- ===== DEEP-H detail loops x3 (hub spawn sightline; decor only) =====
;(function()
 local WS=game:GetService("Workspace")
 if WS:FindFirstChild("DeepHDetail") then return end
 local root=Instance.new("Model"); root.Name="DeepHDetail"; root.Parent=WS
 local function part(name,size,cf,color,mat,shape,transp)
  local p=Instance.new("Part"); p.Name=name; p.Size=size; p.CFrame=cf; p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
  if shape=="Ball" then p.Shape=Enum.PartType.Ball elseif shape=="Cyl" then p.Shape=Enum.PartType.Cylinder
  elseif shape=="Wedge" then p.Shape=Enum.PartType.Wedge end
  p.Anchored=true; p.CanCollide=false; p.CanQuery=false; p.CanTouch=false; p.CastShadow=false
  p.Transparency=NAT_TRANSP(p.Name,p.Material,transp or 0); p.TopSurface=Enum.SurfaceType.Smooth; p.BottomSurface=Enum.SurfaceType.Smooth
  if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
  p.Parent=root; return p end
 local WOOD=Color3.fromRGB(150,104,62); local WOODD=Color3.fromRGB(102,68,40)
 local IRON=Color3.fromRGB(70,76,88); local GOLD=Color3.fromRGB(255,196,64)
 local TEAL=Color3.fromRGB(16,190,200); local CORAL=Color3.fromRGB(255,92,72)
 local CREAM=Color3.fromRGB(255,244,220); local GEM=Color3.fromRGB(86,220,230)
 -- H1 display ore cart on rails west of spawn, heaped shaped ore
 do local x,z=-19,52
  for i=0,7 do part("HRailTie",Vector3.new(5.4,0.35,1.1),CFrame.new(x,0.2,z-9+i*2.6),WOODD,Enum.Material.Wood) end
  for _,s in ipairs({-1,1}) do part("HRail",Vector3.new(0.4,0.45,20),CFrame.new(x+s*1.7,0.55,z),IRON,Enum.Material.Metal) end
  part("HCartBin",Vector3.new(5.6,3.0,7.4),CFrame.new(x,3.4,z),Color3.fromRGB(196,110,58),Enum.Material.Metal)
  part("HCartRim",Vector3.new(6.2,0.55,8.0),CFrame.new(x,5.05,z),WOODD,Enum.Material.Wood)
  for i=0,4 do part("HCartSlat",Vector3.new(5.8,0.4,0.3),CFrame.new(x,2.3+i*0.62,z+3.82),IRON,Enum.Material.Metal) end
  for _,w in ipairs({{-1.7,-2.5},{1.7,-2.5},{-1.7,2.5},{1.7,2.5}}) do
   local wh=part("HCartWheel",Vector3.new(0.6,2.0,2.0),CFrame.new(x+w[1],1.35,z+w[2]),IRON,Enum.Material.Metal,"Cyl")
   wh.CFrame=CFrame.new(x+w[1],1.35,z+w[2])*CFrame.Angles(0,0,math.pi/2)
   part("HCartHub",Vector3.new(0.75,0.8,0.8),CFrame.new(x+w[1],1.35,z+w[2])*CFrame.Angles(0,0,math.pi/2),GOLD,Enum.Material.Metal,"Cyl") end
  local oreCols={Color3.fromRGB(40,38,48),Color3.fromRGB(220,130,70),GOLD,GEM,Color3.fromRGB(255,110,180)}
  for i=1,14 do local a=i*2.39
   part("HCartOre",Vector3.new(1.5,1.3,1.5),CFrame.new(x+math.sin(a)*1.9,5.6+(i%3)*0.55,z+math.cos(a*1.3)*2.7)*CFrame.Angles(0.4*i,0.7*i,0.3*i),oreCols[1+i%5],i%5==3 and Enum.Material.Glass or Enum.Material.Slate,"Wedge") end
  part("HCartLamp",Vector3.new(1.0,1.3,1.0),CFrame.new(x,6.6,z+4.3),Color3.fromRGB(255,230,160),Enum.Material.Neon)
  part("HCartLampCap",Vector3.new(1.4,0.35,1.4),CFrame.new(x,7.45,z+4.3),IRON,Enum.Material.Metal,"Wedge")
 end
 -- H2 timber headframe tower east: legs, braces, sheave wheel, cable+bucket
 do local x,z=34,48
  for _,s in ipairs({{-1,-1},{1,-1},{-1,1},{1,1}}) do
   local leg=part("HHeadLeg",Vector3.new(1.1,24,1.1),CFrame.new(x+s[1]*4.6,12,z+s[2]*4.6),WOOD,Enum.Material.Wood)
   leg.CFrame=CFrame.new(x+s[1]*4.6,12,z+s[2]*4.6)*CFrame.Angles(s[2]*0.16,0,-s[1]*0.16) end
  for lvl=0,3 do local y=4+lvl*6; local w=11-lvl*1.5
   part("HHeadBraceF",Vector3.new(w,0.8,0.8),CFrame.new(x,y,z+5.4-lvl*0.8),WOODD,Enum.Material.Wood)
   part("HHeadBraceB",Vector3.new(w,0.8,0.8),CFrame.new(x,y,z-5.4+lvl*0.8),WOODD,Enum.Material.Wood)
   part("HHeadBraceL",Vector3.new(0.8,0.8,w),CFrame.new(x-5.4+lvl*0.8,y,z),WOODD,Enum.Material.Wood)
   part("HHeadBraceR",Vector3.new(0.8,0.8,w),CFrame.new(x+5.4-lvl*0.8,y,z),WOODD,Enum.Material.Wood) end
  part("HHeadTop",Vector3.new(9,1.2,9),CFrame.new(x,24.6,z),WOODD,Enum.Material.WoodPlanks)
  local wheel=part("HHeadWheel",Vector3.new(1.2,8.6,8.6),CFrame.new(x,27.5,z),CORAL,Enum.Material.Metal,"Cyl")
  wheel.CFrame=CFrame.new(x,27.5,z)*CFrame.Angles(0,0,math.pi/2)
  for i=0,5 do local a=i/6*math.pi*2
   part("HHeadSpoke",Vector3.new(1.5,7.6,0.7),CFrame.new(x,27.5,z)*CFrame.Angles(a,0,0),CREAM,Enum.Material.Metal) end
  part("HHeadAxle",Vector3.new(3.4,1.6,1.6),CFrame.new(x,27.5,z)*CFrame.Angles(0,0,math.pi/2),IRON,Enum.Material.Metal,"Cyl")
  part("HHeadCable",Vector3.new(0.28,15,0.28),CFrame.new(x+4.1,19,z),IRON,Enum.Material.Metal)
  part("HHeadBucket",Vector3.new(3.6,3.2,3.6),CFrame.new(x+4.1,10,z),TEAL,Enum.Material.Metal,"Cyl")
  for i=1,6 do part("HHeadOre",Vector3.new(1.2,1.0,1.2),CFrame.new(x+4.1+math.sin(i*2.4)*1.1,11.9,z+math.cos(i*2.4)*1.1)*CFrame.Angles(i,i*2,0),i%2==0 and GOLD or GEM,Enum.Material.Glass,"Wedge") end
  part("HHeadFlag",Vector3.new(4.4,2.2,0.2),CFrame.new(x+2.4,31.5,z),CORAL,Enum.Material.Fabric,"Wedge")
  part("HHeadPole",Vector3.new(0.35,5,0.35),CFrame.new(x,30,z),WOODD,Enum.Material.Wood)
 end
 -- H3 crystal garden + lantern path posts (path edges, clear centre)
 local cryCols={GEM,Color3.fromRGB(255,110,180),Color3.fromRGB(160,255,190),GOLD,Color3.fromRGB(170,140,255)}
 for i=0,9 do local x=(i%2==0 and -23 or 23)+(math.floor(i/2)-2)*2.2; local z=40-math.floor(i/2)*7
  part("HCrystalBase",Vector3.new(3.4,1.0,3.4),CFrame.new(x,0.5,z),Color3.fromRGB(96,90,110),Enum.Material.Slate,"Ball")
  for j=0,2 do part("HCrystal",Vector3.new(1.15-j*0.22,3.6-j*0.8,1.15-j*0.22),
   CFrame.new(x+(j-1)*1.15,2.6-j*0.35,z+(j%2)*0.8)*CFrame.Angles((j-1)*0.22,0,(j-1)*-0.3),
   cryCols[1+(i+j)%5],Enum.Material.Glass,"Wedge") end end
 for i=0,4 do for _,s in ipairs({-1,1}) do local x=s*(11.5); local z=54-i*9
  part("HLanternPost",Vector3.new(0.55,6.4,0.55),CFrame.new(x,3.2,z),WOODD,Enum.Material.Wood)
  part("HLanternArm",Vector3.new(2.2,0.4,0.4),CFrame.new(x-s*0.9,6.5,z),WOODD,Enum.Material.Wood)
  part("HLanternGlow",Vector3.new(0.95,1.2,0.95),CFrame.new(x-s*1.8,5.5,z),Color3.fromRGB(255,226,150),Enum.Material.Neon)
  part("HLanternCap",Vector3.new(1.8,0.5,1.8),CFrame.new(x-s*1.8,6.5,z),CORAL,Enum.Material.Metal,"Wedge")
  part("HLanternBase",Vector3.new(1.7,0.8,1.7),CFrame.new(x,0.4,z),Color3.fromRGB(120,116,128),Enum.Material.Concrete,"Cyl") end end
 local n=0; for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
 print(string.format("DEEP-H mining detail parts=%d",n))
end)()
-- ===== DEEP-I detail loops x3 (secondary sightlines; spawn already dense) =====
;(function()
 local WS=game:GetService("Workspace")
 if WS:FindFirstChild("DeepIDetail") then return end
 local root=Instance.new("Model"); root.Name="DeepIDetail"; root.Parent=WS
 local function part(name,size,cf,color,mat,shape,transp)
  local p=Instance.new("Part"); p.Name=name; p.Size=size; p.CFrame=cf; p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
  if shape=="Ball" then p.Shape=Enum.PartType.Ball elseif shape=="Cyl" then p.Shape=Enum.PartType.Cylinder
  elseif shape=="Wedge" then p.Shape=Enum.PartType.Wedge end
  p.Anchored=true; p.CanCollide=false; p.CanQuery=false; p.CanTouch=false; p.CastShadow=false
  p.Transparency=NAT_TRANSP(p.Name,p.Material,transp or 0); p.TopSurface=Enum.SurfaceType.Smooth; p.BottomSurface=Enum.SurfaceType.Smooth
  if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
  p.Parent=root; return p end
 local TEAL=Color3.fromRGB(16,190,200); local CORAL=Color3.fromRGB(255,92,72)
 local GOLD=Color3.fromRGB(255,196,64); local CREAM=Color3.fromRGB(255,244,220)
 local DARK=Color3.fromRGB(34,38,46); local PINK=Color3.fromRGB(255,110,180)
 local GREEN=Color3.fromRGB(52,190,96); local PURP=Color3.fromRGB(139,92,246)
 local WOOD=Color3.fromRGB(150,104,62); local WOODD=Color3.fromRGB(102,68,40)

 -- I1 stamp mill west street: flywheel, hammer stamps, ore chute, trough
 do local x,z=-31,26
  part("IMillBase",Vector3.new(12,1.0,7),CFrame.new(x,0.5,z),Color3.fromRGB(120,116,128),Enum.Material.Concrete)
  for _,s in ipairs({-1,1}) do part("IMillPost",Vector3.new(0.9,12,0.9),CFrame.new(x+s*4.6,6.5,z-2),WOODD,Enum.Material.Wood)
   part("IMillPost2",Vector3.new(0.9,12,0.9),CFrame.new(x+s*4.6,6.5,z+2.4),WOODD,Enum.Material.Wood) end
  part("IMillBeam",Vector3.new(11,1.1,1.1),CFrame.new(x,12.6,z+0.2),WOOD,Enum.Material.Wood)
  local fw=part("IMillWheel",Vector3.new(1.1,9.5,9.5),CFrame.new(x-6.8,6.2,z),CORAL,Enum.Material.Metal,"Cyl")
  fw.CFrame=CFrame.new(x-6.8,6.2,z)*CFrame.Angles(0,0,math.pi/2)
  for i=0,5 do part("IMillSpoke",Vector3.new(1.35,8.4,0.8),CFrame.new(x-6.8,6.2,z)*CFrame.Angles(i*1.05,0,0),CREAM,Enum.Material.Metal) end
  part("IMillAxle",Vector3.new(13,1.2,1.2),CFrame.new(x-1,6.2,z)*CFrame.Angles(0,0,math.pi/2),DARK,Enum.Material.Metal,"Cyl")
  for i=0,2 do local sx=x-3+i*3
   part("IMillStamp",Vector3.new(1.5,7.5,1.5),CFrame.new(sx,6.8+(i%2)*1.4,z+0.2),WOOD,Enum.Material.Wood)
   part("IMillHead",Vector3.new(2.1,2.2,2.1),CFrame.new(sx,2.2+(i%2)*1.4,z+0.2),DARK,Enum.Material.Metal)
   part("IMillOre",Vector3.new(1.6,1.2,1.6),CFrame.new(sx,1.4,z+2.2)*CFrame.Angles(i,i*2,0),({GOLD,TEAL,PINK})[i+1],Enum.Material.Glass,"Wedge") end
  part("IMillChute",Vector3.new(4.5,0.5,7),CFrame.new(x+7.5,5.2,z)*CFrame.Angles(0,0,0.55),WOOD,Enum.Material.WoodPlanks)
  part("IMillTrough",Vector3.new(9,1.4,2.6),CFrame.new(x,1.2,z+4.6),TEAL,Enum.Material.Metal)
  part("IMillWater",Vector3.new(8.4,0.4,2.0),CFrame.new(x,2.0,z+4.6),Color3.fromRGB(120,220,255),Enum.Material.Glass,nil,0.25)
 end
 -- I2 assay scale tower east (clear of headframe): big balance, pans of ore
 do local x,z=26,14 -- loop2: in-frame
  part("IScaleBase",Vector3.new(9,1.0,9),CFrame.new(x,0.5,z),CREAM,Enum.Material.Concrete,"Cyl")
  part("IScalePost",Vector3.new(1.2,15,1.2),CFrame.new(x,8,z),WOODD,Enum.Material.Wood)
  part("IScaleBeam",Vector3.new(16,0.8,0.8),CFrame.new(x,15.4,z)*CFrame.Angles(0,0,0.07),GOLD,Enum.Material.Metal)
  part("IScaleDial",Vector3.new(2.6,2.6,0.6),CFrame.new(x,13.2,z+0.8),CREAM,Enum.Material.Glass,"Ball")
  part("IScaleNeedle",Vector3.new(0.3,2.0,0.3),CFrame.new(x+0.5,13.6,z+1.2)*CFrame.Angles(0,0,-0.6),CORAL,Enum.Material.Neon)
  for _,s in ipairs({-1,1}) do local px=x+s*7.4; local py=15.4-s*0.5
   for c=0,2 do part("IScaleChain",Vector3.new(0.18,4.6,0.18),CFrame.new(px+(c-1)*1.5,py-2.3,z+(c%2)*1.2-0.6),DARK,Enum.Material.Metal) end
   part("IScalePan",Vector3.new(5.2,0.7,5.2),CFrame.new(px,py-4.8,z),TEAL,Enum.Material.Metal,"Cyl")
   for i=1,6 do part("IScaleOre",Vector3.new(1.3,1.1,1.3),CFrame.new(px+math.sin(i*2.4)*1.5,py-3.9+(i%2)*0.7,z+math.cos(i*2.1)*1.5)*CFrame.Angles(i,i*2,0),
    s<0 and GOLD or TEAL,Enum.Material.Glass,"Wedge") end end
 end
 -- I3 overhead ore-bucket cable across street (high, clear)
 do local z=34
  part("ICable",Vector3.new(64,0.28,0.28),CFrame.new(0,21,z),DARK,Enum.Material.Metal)
  for i=0,4 do local bx=-24+i*12; local by=19.6-math.sin(i/4*math.pi)*1.8
   part("ICableDrop",Vector3.new(0.25,2.2,0.25),CFrame.new(bx,by+1.4,z),DARK,Enum.Material.Metal)
   part("IBucket",Vector3.new(3.4,2.8,3.4),CFrame.new(bx,by-1.2,z),({CORAL,TEAL,GOLD,PURP,GREEN})[i+1],Enum.Material.Metal,"Cyl")
   for j=1,4 do part("IBucketOre",Vector3.new(1.1,0.9,1.1),CFrame.new(bx+math.sin(j*2.2)*0.9,by+0.5,z+math.cos(j*2.2)*0.9)*CFrame.Angles(j,j*2,0),
    j%2==0 and GOLD or TEAL,Enum.Material.Glass,"Wedge") end end
 end
 local n=0; for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
 print(string.format("DEEP-I detail parts=%d",n))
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
	local ACCENTS = { Color3.fromRGB(206,102,26), Color3.fromRGB(245,196,84), Color3.fromRGB(64,160,150), Color3.fromRGB(150,90,60) }
	local GLASS = Color3.fromRGB(150, 205, 235)
	local CREAM = Color3.fromRGB(246, 240, 226)
	local DARK = Color3.fromRGB(52, 56, 68)
	local folder = Instance.new("Folder"); folder.Name = "FacadeDetail"; folder.Parent = WS
	local dressed, added = 0, 0
	local function trim(wall, sx, sy, sz, ox, oy, oz, col, mat, pitch, roll)
		local p = Instance.new("Part"); p.Name = "FacadeTrim"
		p.Size = Vector3.new(sx, sy, sz); p.Color, p.Material = NATURALIZE(p.Name, col, mat or Enum.Material.SmoothPlastic)
		if p.Material == Enum.Material.Glass then
			p.Transparency = 0.16; p.Reflectance = 0.55 -- solid glossy, not flat card
		end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		local cf = wall.CFrame * CFrame.new(ox, oy, oz)
		if pitch then cf = cf * CFrame.Angles(math.rad(pitch), 0, 0) end
		if roll then cf = cf * CFrame.Angles(0, 0, math.rad(roll)) end
		p.CFrame = cf; p.Parent = folder; added += 1
		pcall(function() p:SetAttribute("DecorLOD", true) end)
		return p
	end
	local walls = {}
	for _, d in ipairs(WS:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 0.1 then
			local s, n = d.Size, string.lower(d.Name)
			local wallLike = (s.X >= 11 and s.Z <= 3.2) or (s.Z >= 11 and s.X <= 3.2)
			wallLike = wallLike and s.Y >= 6.5
			local named = (n:find("building") or n:find("block") or n:find("cabinbody")
				or n:find("shopfront") or n:find("shopback") or n:find("shopsiding")
				or n:find("hutwall") or n:find("cabinwall")) and math.max(s.X, s.Z) >= 8
			local skip = n:find("glass") or n:find("window") or n:find("door")
				or n:find("sign") or n:find("roof") or n:find("floor")
				or n:find("ground") or n:find("road") or n:find("facade")
			-- Declutter + part watch: building() walls already carry
			-- glowing windows/muntins/shutters/battens/siding/sign/
			-- porch. Dressing them again stacked a second window row,
			-- sign band and awning over the first (duplicate facade)
			-- for ~30 trim parts a wall. Only plain slabs get dressed.
			local alreadyDetailed = false
			if d.Parent then
				for _, sib in ipairs(d.Parent:GetChildren()) do
					if sib.Name == "WindowGlow" or sib.Name == "Batten"
						or sib.Name == "SidingLine" then
						alreadyDetailed = true; break
					end
				end
			end
			if (wallLike or named) and not skip and not alreadyDetailed and s.Y >= 5.5 then
				walls[#walls + 1] = d
			end
		end
	end
	-- biggest facades first, cap for perf
	table.sort(walls, function(a, b) return math.max(a.Size.X, a.Size.Z) * a.Size.Y > math.max(b.Size.X, b.Size.Z) * b.Size.Y end)
	for _, wall in ipairs(walls) do
		if dressed >= 24 then break end -- perf cap (trim Jan 1)
		dressed += 1
		local s = wall.Size
		local seed = math.floor(wall.Position.X * 3 + wall.Position.Z * 7 + s.X)
		local accent = ACCENTS[(math.abs(seed) % #ACCENTS) + 1]
		local frameCol = (seed % 2 == 0) and CREAM or DARK
		-- side walls (width along local Z) dress transposed, so east/
		-- west facades get the same depth as north/south ones
		local transposed = s.Z > s.X and s.X <= 3.2
		local W = transposed and s.Z or s.X
		local front = (transposed and s.X or s.Z) / 2 + 0.14
		local rawTrim = trim
		local function trim(_, sx, sy, sz, ox, oy, oz, col, mat, pitch)
			if transposed then
				return rawTrim(wall, sz, sy, sx, oz, oy, ox, col, mat, nil, pitch and -pitch or nil)
			end
			return rawTrim(wall, sx, sy, sz, ox, oy, oz, col, mat, pitch)
		end
		-- cornice + sign band + skirting (front and back)
		for _, side in ipairs({ 1, -1 }) do
			trim(wall, W + 0.8, 0.7, 0.5, 0, s.Y / 2 - 0.2, side * front, frameCol, Enum.Material.Wood)
			trim(wall, W * 0.72, 1.1, 0.3, 0, s.Y / 2 - 1.5, side * front, accent)
			trim(wall, W + 0.4, 1.0, 0.4, 0, -s.Y / 2 + 0.5, side * front, DARK, Enum.Material.Concrete)
			-- corner pilasters
			trim(wall, 0.8, s.Y, 0.45, -W / 2 + 0.4, 0, side * front, frameCol, Enum.Material.Wood)
			trim(wall, 0.8, s.Y, 0.45, W / 2 - 0.4, 0, side * front, frameCol, Enum.Material.Wood)
		end
		-- framed windows with mullions, both faces
		local cols = math.clamp(math.floor(W / 10), 1, 3)
		local rows = math.clamp(math.floor(s.Y / 10), 1, 2)
		for _, side in ipairs({ 1, -1 }) do
			for cx = 1, cols do
				for ry = 1, rows do
					local ox = (cx - (cols + 1) / 2) * (W / (cols + 0.6))
					local oy = (ry - (rows + 1) / 2) * (s.Y / (rows + 0.9)) - 0.4
					trim(wall, 3.4, 4.2, 0.24, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 2.9, 3.7, 0.3, ox, oy, side * front, GLASS, Enum.Material.Glass)
					if side > 0 then -- mullions + sill: front face only (perf trim)
						trim(wall, 0.22, 3.7, 0.36, ox, oy, side * front, frameCol, Enum.Material.Wood)
						trim(wall, 2.9, 0.22, 0.36, ox, oy, side * front, frameCol, Enum.Material.Wood)
						trim(wall, 3.8, 0.35, 0.55, ox, oy - 2.25, side * front, frameCol, Enum.Material.Wood) -- sill
					end
				end
			end
		end
		-- striped awning ABOVE the ground-row windows (front only).
		-- Was centred on the window row, cutting through the glass;
		-- now sits over the window heads, skipped if it would hit
		-- the sign band or the upper row. 5 wider slats (perf trim).
		if s.Y >= 10 then
			local groundOy = -(rows - 1) / 2 * (s.Y / (rows + 0.9)) - 0.4
			local awnOy = groundOy + 2.1 + 0.95
			local ceilOy = s.Y / 2 - 2.6
			if rows > 1 then ceilOy = math.min(ceilOy, groundOy + s.Y / (rows + 0.9) - 2.6) end
			if awnOy < ceilOy then
				local slats = 5
				for k = 0, slats - 1 do
					local ox = (k - (slats - 1) / 2) * (W * 0.8 / slats)
					trim(wall, W * 0.8 / slats + 0.06, 0.22, 3.4, ox, awnOy,
						front + 1.5, (k % 2 == 0) and accent or CREAM, Enum.Material.Fabric, -24)
				end
			end
		end
	end
	print(string.format("[FacadeDetail] dressed %d facades, +%d trim parts", dressed, added))
end)()

----------------------------------------------------------------------
-- Crew D hero-wired model: assayer balance table (right flank of
-- the hub lane, mirroring the ore-sample stall; lane kept clear).
-- Hero clone (ServerStorage/MuseModels/AssayBalance) replaces it;
-- part-built below is the fallback. Decorative only: no seat,
-- prompt, collide, query or shadow. Cart stays load/send only.
----------------------------------------------------------------------
;(function()
	local ws0 = game:GetService("Workspace")
	if CONFIG.tryHeroClone("AssayBalance", ws0, CFrame.new(21.5, 0, 39)) then return end
	local m = Instance.new("Model"); m.Name = "CrewDAssayBalance"; m.Parent = ws0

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

	local cx, cz = 21.5, 39
	-- table: strata-textured stone top, legs, lower shelf, drawer
	B("CrewDAssayTop", 11, 0.6, 4.6, cx, 3.0, cz, 150, 128, 104, Enum.Material.Slate, 0, 0, nil, "strata")
	for _, dx in ipairs({ -4.8, 4.8 }) do for _, dz in ipairs({ -1.8, 1.8 }) do
		B("CrewDAssayLeg", 0.6, 2.8, 0.6, cx + dx, 1.4, cz + dz, 96, 66, 40, Enum.Material.Wood)
	end end
	B("CrewDAssayShelf", 10, 0.4, 3.8, cx, 0.9, cz, 122, 88, 56, Enum.Material.WoodPlanks)
	B("CrewDAssayDrawer", 3.4, 1.1, 0.35, cx - 2.6, 2.15, cz + 2.25, 150, 104, 62, Enum.Material.WoodPlanks)
	B("CrewDAssayKnob", 0.45, 0.45, 0.45, cx - 2.6, 2.15, cz + 2.55, 255, 196, 64, Enum.Material.Metal, 0, 0, Enum.PartType.Ball)
	-- balance: column, beam, pointer, twin pans on chains, finial
	B("CrewDAssayBase", 2.6, 0.5, 2.2, cx, 3.55, cz, 70, 58, 46, Enum.Material.Metal)
	B("CrewDAssayColumn", 0.45, 4.6, 0.45, cx, 5.9, cz, 196, 150, 64, Enum.Material.Metal)
	B("CrewDAssayBeam", 8.6, 0.35, 0.35, cx, 8.25, cz, 220, 172, 76, Enum.Material.Metal, 0, 3)
	B("CrewDAssayPointer", 0.22, 1.7, 0.22, cx, 7.3, cz + 0.35, 255, 90, 90, Enum.Material.Neon, 0, 3)
	B("CrewDAssayFinial", 0.8, 0.8, 0.8, cx, 8.85, cz, 255, 210, 90, Enum.Material.Neon, 0, 0, Enum.PartType.Ball)
	for i, dx in ipairs({ -4.1, 4.1 }) do
		local py = (i == 1) and 5.35 or 5.95 -- beam tilt: gold side heavier
		for _, dz in ipairs({ -1.1, 1.1 }) do
			B("CrewDAssayChain", 0.12, 8.25 - py, 0.12, cx + dx, (8.25 + py) / 2, cz + dz, 120, 110, 96, Enum.Material.Metal, 0, dx < 0 and -6 or 6)
		end
		B("CrewDAssayPan", 2.9, 0.35, 2.9, cx + dx, py, cz, 210, 168, 84, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
		B("CrewDAssayPanRim", 3.1, 0.22, 3.1, cx + dx, py + 0.22, cz, 240, 196, 104, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	end
	-- pan loads: gold nuggets (heavy) vs iron weights (light)
	for i = 1, 7 do
		B("CrewDAssayNugget", 0.75, 0.6, 0.7, cx - 4.1 + math.sin(i * 2.4) * 0.85, 5.85 + (i % 2) * 0.35,
			cz + math.cos(i * 2.4) * 0.85, 255, 196, 64, Enum.Material.Metal, i * 37, 0, Enum.PartType.Ball)
	end
	for i = 1, 3 do
		B("CrewDAssayWeight", 0.9 - i * 0.16, 0.85, 0.9 - i * 0.16, cx + 4.1, 6.55 + i * 0.8, cz,
			64, 66, 78, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
		B("CrewDAssayWeightLoop", 0.4, 0.4, 0.16, cx + 4.1, 7.05 + i * 0.8, cz, 150, 152, 164, Enum.Material.Metal, 0, 0, Enum.PartType.Ball)
	end
	-- tabletop dressing: gem tray, magnifier, ledger, lantern
	B("CrewDAssayTray", 3.6, 0.3, 2.4, cx + 3.6, 3.45, cz + 0.9, 96, 66, 40, Enum.Material.WoodPlanks)
	for i, col in ipairs({ { 90, 230, 255 }, { 190, 120, 255 }, { 90, 255, 170 }, { 255, 120, 170 } }) do
		B("CrewDAssayGem", 0.65, 1.05, 0.65, cx + 2.5 + i * 0.72, 4.05, cz + 0.9, col[1], col[2], col[3],
			Enum.Material.Neon, i * 40, (i % 2 == 0) and 12 or -12, Enum.PartType.Ball)
	end
	B("CrewDAssayLedger", 2.2, 0.28, 1.7, cx - 3.8, 3.45, cz + 1.1, 250, 240, 214, Enum.Material.SmoothPlastic, -14)
	B("CrewDAssayLedgerBand", 2.25, 0.32, 0.4, cx - 3.8, 3.46, cz + 1.1, 180, 60, 70, Enum.Material.SmoothPlastic, -14)
	B("CrewDAssayLampPost", 0.35, 3.4, 0.35, cx - 5.0, 5.0, cz - 1.7, 70, 52, 36, Enum.Material.Wood)
	B("CrewDAssayLamp", 0.95, 1.15, 0.95, cx - 5.0, 7.1, cz - 1.7, 255, 214, 130, Enum.Material.Neon)
	B("CrewDAssayLampCap", 1.25, 0.3, 1.25, cx - 5.0, 7.85, cz - 1.7, 96, 66, 40, Enum.Material.Wood)
	-- sacks + crate under the shelf
	for i, dx in ipairs({ -3.4, -1.6, 3.2 }) do
		B("CrewDAssaySack", 1.7, 1.9, 1.5, cx + dx, 1.0, cz - 0.4, 196, 168, 118, Enum.Material.Fabric, i * 23, 0, Enum.PartType.Ball)
		B("CrewDAssaySackTie", 0.55, 0.5, 0.55, cx + dx, 2.05, cz - 0.4, 150, 104, 62, Enum.Material.Fabric, 0, 0, Enum.PartType.Ball)
	end
end)()

----------------------------------------------------------------------
-- Crew C model: ore sluice wash trough (west flank, lane clear).
-- Small on purpose (Mining hub part watch, ~5,171): strata-textured
-- boards carry the detail. Decorative only: no seat/prompt/
-- collide/query/shadow; cart stays load/send only. Hero OreSluice
-- replaces it when present.
----------------------------------------------------------------------
;(function()
	local ws0 = game:GetService("Workspace")
	if CONFIG.tryHeroClone("OreSluice", ws0, CFrame.new(-30, 0, 54)) then return end
	local m = Instance.new("Model"); m.Name = "CrewCOreSluice"; m.Parent = ws0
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
	local cx, cz = -30, 54
	-- trestle legs (tall end north, low end south: water runs downhill)
	for _, leg in ipairs({ { -2.2, -3.4, 4.6 }, { 2.2, -3.4, 4.6 }, { -2.2, 3.4, 2.6 }, { 2.2, 3.4, 2.6 } }) do
		B("CrewCSluiceLeg", 0.55, leg[3], 0.55, cx + leg[1], leg[3] / 2, cz + leg[2], 96, 66, 40, Enum.Material.Wood)
	end
	B("CrewCSluiceBrace", 5.2, 0.4, 0.4, cx, 1.5, cz - 3.4, 122, 88, 56, Enum.Material.Wood)
	B("CrewCSluiceBrace", 5.2, 0.4, 0.4, cx, 1.1, cz + 3.4, 122, 88, 56, Enum.Material.Wood)
	-- trough: strata-textured bed + side boards, tilted to the slope
	B("CrewCSluiceBed", 4.6, 0.4, 9.2, cx, 3.75, cz, 150, 128, 104, Enum.Material.Slate, 0, 0, nil, "strata")
	for _, dx in ipairs({ -2.45, 2.45 }) do
		B("CrewCSluiceSide", 0.4, 1.5, 9.2, cx + dx, 4.35, cz, 170, 112, 64, Enum.Material.WoodPlanks, 0, 0, nil, "wood")
	end
	-- riffle bars across the bed trapping the heavy stuff
	for i = 0, 4 do
		B("CrewCSluiceRiffle", 4.4, 0.42, 0.42, cx, 4.05 - i * 0.16, cz - 3.2 + i * 1.6, 70, 58, 46, Enum.Material.Metal)
	end
	-- water strip + foam flecks running the trough
	B("CrewCSluiceWater", 3.9, 0.22, 8.6, cx, 4.18, cz, 96, 190, 240, Enum.Material.Glass)
	for i = 0, 5 do
		B("CrewCSluiceFoam", 0.8, 0.3, 0.8, cx - 1.2 + (i % 3) * 1.2, 4.38 - i * 0.09, cz - 3.4 + i * 1.35,
			245, 250, 252, Enum.Material.SmoothPlastic, i * 37, 0, Enum.PartType.Ball)
	end
	-- ore caught behind the riffles: coal/copper/gold/gem
	for i, col in ipairs({ { 52, 52, 60 }, { 220, 120, 60 }, { 255, 196, 64 }, { 90, 230, 255 } }) do
		B("CrewCSluiceOre", 0.85, 0.7, 0.85, cx - 1.5 + i * 0.95, 4.35, cz + 1.9,
			col[1], col[2], col[3], Enum.Material.Neon, i * 43, 12, Enum.PartType.Ball)
	end
	-- header tank + spout at the tall end, bucket + shovel at the low end
	B("CrewCSluiceTank", 3.4, 2.6, 3.4, cx, 6.6, cz - 5.2, 196, 104, 52, Enum.Material.WoodPlanks, 0, 0, Enum.PartType.Cylinder, "wood")
	B("CrewCSluiceTankBand", 3.55, 0.45, 3.55, cx, 7.3, cz - 5.2, 64, 66, 78, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewCSluiceSpout", 0.5, 0.5, 2.2, cx, 5.55, cz - 3.9, 120, 110, 96, Enum.Material.Metal)
	B("CrewCSluiceBucket", 1.8, 1.9, 1.8, cx + 3.9, 0.95, cz + 4.2, 90, 150, 200, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewCSluiceShovelHandle", 0.26, 4.4, 0.26, cx - 3.9, 2.0, cz + 3.6, 170, 120, 70, Enum.Material.Wood, 0, 16)
	B("CrewCSluiceShovelBlade", 1.15, 1.5, 0.3, cx - 4.55, 0.55, cz + 3.6, 150, 162, 178, Enum.Material.Metal, 0, 16)
	-- Crew D detail: gold pan + classifier screen at the low end
	-- (existing sluice footprint, lane clear, no sign).
	B("CrewCPanRim", 0.32, 2.5, 2.5, cx - 3.7, 0.55, cz + 5.1, 70, 58, 46, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	B("CrewCPanBed", 0.3, 2.15, 2.15, cx - 3.7, 0.62, cz + 5.1, 120, 96, 64, Enum.Material.Slate, 0, 90, Enum.PartType.Cylinder)
	B("CrewCPanWater", 0.18, 1.8, 1.8, cx - 3.7, 0.78, cz + 5.1, 96, 190, 240, Enum.Material.Glass, 0, 90, Enum.PartType.Cylinder)
	for i = 1, 5 do
		B("CrewCPanGold", 0.34, 0.26, 0.34, cx - 4.25 + (i % 3) * 0.55, 0.92, cz + 4.75 + math.floor(i / 3) * 0.6,
			255, 205, 70, Enum.Material.Neon, i * 41, 0, Enum.PartType.Ball)
	end
	B("CrewCClassifierFrame", 2.7, 0.32, 2.1, cx + 3.9, 2.15, cz + 4.2, 96, 66, 40, Enum.Material.Wood, 0, 0)
	for i = -2, 2 do
		B("CrewCClassifierBar", 0.14, 0.14, 2.0, cx + 3.9 + i * 0.5, 2.34, cz + 4.2, 170, 178, 192, Enum.Material.Metal)
	end
	B("CrewCClassifierOre", 0.7, 0.55, 0.7, cx + 3.55, 2.6, cz + 4.0, 220, 120, 60, Enum.Material.Neon, 28, 10, Enum.PartType.Ball)
	B("CrewCClassifierOre", 0.6, 0.5, 0.6, cx + 4.3, 2.58, cz + 4.55, 90, 230, 255, Enum.Material.Neon, -20, 8, Enum.PartType.Ball)
end)()
