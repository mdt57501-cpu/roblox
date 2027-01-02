--!nonstrict
--[[
	Pizza Shop -- SERVER (single Script, ServerScriptService)
	Hub restaurant + private kitchen stations (v8 Pressure Wash structure
	adapted): a generous hub pizzeria at the origin (dining room, counter,
	open kitchen, patio, street) and, on taking a shift, a private kitchen
	station built on demand in a far slot (16 base, auto-expanding to 32),
	teleporting only the owner. Two players on the same shift get two
	independent stations/orders. Mixed tiers: QUICK shifts (~4-8 min) and
	BIG catering/rush shifts (~34-42 min), either tier removable via
	CONFIG.EnabledTiers. Save/resume of shift progress (exact order index),
	coins/level/upgrades in one DataStore.

	VERB CHAIN (aim / timing / focus, never walk-over-tile):
	  dough toss timing (needle in the sweet zone, 3 tosses, tear if
	  sloppy) -> sauce ladle drag spiral (coverage graded on a disc grid)
	  -> cheese scatter aim (coverage + clumping graded) -> topping
	  click-place per ticket (count + evenness + clustering graded) ->
	  oven slide-in + pull timing (browning stages, burnt/underdone) ->
	  box flap sequence -> serve. Prep the next pizza while one bakes:
	  orders queue with patience, rush events squeeze patience for bonus
	  tips. Server is authoritative for every grade; the client only sends
	  toss quality, stroke/scatter points, placements, and timings.
	No external asset IDs: parts, materials, SurfaceGuis, lights only.
	Procedural textures: material + shade jitter + speckle/grain/vein
	overlays. Sound is hook-only (client SOUND config, EMPTY placeholder
	IDs, silent-safe; volume/mute persist via SetSoundPrefs). Nothing published; delivery scooter is a parked prop + tip
	bonus; round 5: hub scooter is DRIVEABLE with a capped delivery
	mini-loop, and co-op two-cooks-one-station is implemented flag-OFF.

	Remote contract (ReplicatedStorage/Remotes):
	  TakeShift(shiftId) / LeaveShift() / FinishShift()  client -> server
	  PizzaAction(action, dataTable)                     client -> server
	    toss{quality,torn} sauce{points} cheese{points}
	    topping{type,u,v} undoTopping{} finishToppings{}
	    ovenInsert{} ovenPull{slot} box{index,quality} serve{index}
	    trash{}
	  BuyUpgrade(id)                                     client -> server
	  StateUpdate(table) / Toast(string)                 server -> client
	  PizzaFX(player, kind)                              server -> all
	  DriveInput(throttle,steer,action?,brake?)          client -> server
  CO-OP (round 5, CONFIG.Coop.Enabled=false): CoopInvite/CoopRespond
  client->server, PizzaStrokeBatch{table} server->station members
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	EnabledTiers = { big = true, quick = true }, -- flip one off: tier gone
	DataStoreName = "PizzaShop_v1",
	SaveVersion = 1,
	AutosaveInterval = 120,
	HubSpawn = Vector3.new(0, 3.2, 62),
	ShopPos = Vector3.new(-30, 4, 30),
	QueueVisible = 4,
	RushPatienceMult = 1.6, RushDuration = 70, RushTipMult = 1.5,
	MaxAnimatedNpcs = 36, -- perf cap; extra station NPCs idle static
	-- WAVE 4 concurrency caps (streaming OFF, every station replicates
	-- to everyone): hub 5,742 parts + station 2,740 (same build for
	-- QUICK and BIG). 32 stations was ~93k parts - the top perf risk.
	-- Total 12 keeps a full server <= ~38.6k parts; BIG capped at 6
	-- (35-42 min occupancy). QUICK bypasses the BIG cap and only
	-- queues if the total cap is also full. Overflow = FIFO queue.
	MaxConcurrentBigStations = 6, MaxConcurrentStations = 12,
	PartBudgetHub = 6350, -- round5: +scooter prompt/markers/detail (LOD decor)
	PartBudgetStation = 3050, -- streaming-off guardrails
	TransitionCooldown = 0.7, -- take/leave/finish spam debounce (station rebuild guard)
	-- ROUND 5 CO-OP: two cooks, one station (PW/Painting pattern, see
	-- COOP-DESIGN.md). OFF = solo path unchanged (no log/batch/members,
	-- invites refused). Workspace attribute CoopEnabled=true enables.
	Coop = { Enabled = false, MaxMembers = 2, PaySplit = "equal",
		StrokeBatchInterval = 0.12, StrokeBatchMax = 24,
		StrokeLogMax = 600, InviteExpireSeconds = 45, InviteCooldown = 3,
		RespondCooldown = 0.8, LeaveCooldown = 0.8, MaxCandidates = 12 }, -- round7 invite UI
	-- ROUND 5 delivery mini-loop caps (economy: ~18-30 coins/run,
	-- 12/day max = <=360/day, well under one QUICK shift's pay)
	DeliveryDailyCap = 12, DeliveryBasePay = 18,
	-- ROUND 6 flags (defaults queued for Bobby): scooter passenger OFF
	-- (hot box eats the pillion; prompt explains), auto-return OFF
	-- (scooter stays where parked). Workspace attributes
	-- VehiclePassenger / VehicleAutoReturn / SeasonalEnabled override.
	Vehicle = { PassengerEnabled = false, AutoReturnEnabled = false,
		AutoReturnSeconds = 90 },
	Seasonal = { Enabled = false, Name = "Autumn Festival Week",
		RushTipMult = 1.10, DecorCap = 300 }, -- round7 first season, flag OFF
	-- ROUND 8 second season (flag OFF, decor-only, no economy change):
	-- Winter Hearth Week. Workspace attribute Seasonal2Enabled. If
	-- both seasons are on, season 2 wins (one folder, cap never
	-- doubles; autumn rush-tip pauses while winter is up).
	Seasonal2 = { Enabled = false, Name = "Winter Hearth Week",
		DecorCap = 260 },
	-- ROUND 8 ambience: gentle day/night (afternoon->golden->evening,
	-- never night-dark; canvas readability floor) + visual-only
	-- evening rain on street/windows (client-local, cap 48).
	-- Attributes: WeatherEnabled. Day/night CONFIG-only.
	Ambience = { DayNightEnabled = true, CycleSeconds = 720,
		WeatherEnabled = false, WeatherCap = 48 },
}

local TOPPINGS = {
	pepperoni = { label = "Pepperoni", color = Color3.fromRGB(150, 44, 38), size = 0.62 },
	basil     = { label = "Basil",     color = Color3.fromRGB(52, 110, 52), size = 0.5 },
	tomato    = { label = "Tomato",    color = Color3.fromRGB(196, 62, 44), size = 0.58 },
	mushroom  = { label = "Mushroom",  color = Color3.fromRGB(196, 172, 140), size = 0.55 },
	pepper    = { label = "Pepper",    color = Color3.fromRGB(58, 138, 66), size = 0.52 },
	onion     = { label = "Onion",     color = Color3.fromRGB(222, 206, 226), size = 0.5 },
	sausage   = { label = "Sausage",   color = Color3.fromRGB(122, 78, 52), size = 0.5 },
	bacon     = { label = "Bacon",     color = Color3.fromRGB(166, 84, 62), size = 0.56 },
	ham       = { label = "Ham",       color = Color3.fromRGB(214, 138, 140), size = 0.56 },
	pineapple = { label = "Pineapple", color = Color3.fromRGB(232, 190, 72), size = 0.5 },
	chicken   = { label = "Chicken",   color = Color3.fromRGB(216, 184, 138), size = 0.54 },
	olive     = { label = "Olive",     color = Color3.fromRGB(52, 56, 44), size = 0.4 },
}
local RECIPES = {
	{ id = "margherita", name = "Margherita", price = 26, tops = { basil = 8, tomato = 6 } },
	{ id = "pepperoni", name = "Pepperoni", price = 30, tops = { pepperoni = 12 } },
	{ id = "veggie", name = "Garden Veggie", price = 32, tops = { pepper = 8, mushroom = 8, onion = 6 } },
	{ id = "meat", name = "Meat Lovers", price = 38, tops = { pepperoni = 10, sausage = 8, bacon = 6 } },
	{ id = "hawaiian", name = "Hawaiian", price = 34, tops = { ham = 8, pineapple = 8 } },
	{ id = "bbq", name = "BBQ Chicken", price = 38, tops = { chicken = 8, onion = 6, bacon = 4 } },
	{ id = "supreme", name = "Supreme", price = 42, tops = { pepperoni = 8, mushroom = 6, pepper = 6, sausage = 6 } },
	{ id = "olive", name = "Olive & Basil", price = 30, tops = { olive = 10, basil = 6 } },
}
local RECIPE_BY_ID = {}
for _, r in ipairs(RECIPES) do RECIPE_BY_ID[r.id] = r end

-- Shift = job. QUICK 8-11 pizzas, BIG 52-64 (duration sim: duration_sim.py)
local SHIFTS = {
	{ id = "lunch_counter", tier = "quick", name = "Lunch Counter", pizzas = 8, pay = 430, level = 1, patience = 210,
	  blurb = "Eight lunch orders. Learn the line: toss, sauce, cheese, top, bake, box." },
	{ id = "school_lunch", tier = "quick", name = "School Lunch Run", pizzas = 9, pay = 470, level = 1, patience = 195,
	  blurb = "Nine pizzas, hungry kids, patience runs thin. Keep the oven loaded." },
	{ id = "dinner_rush", tier = "quick", name = "Dinner Rush", pizzas = 10, pay = 540, level = 2, patience = 185,
	  blurb = "Ten dinner orders and a rush in the middle. Multitask the bake." },
	{ id = "late_slice", tier = "quick", name = "Late-Night Slices", pizzas = 11, pay = 600, level = 3, patience = 175,
	  blurb = "Eleven late orders. Tired customers tip big for golden crusts." },
	{ id = "office_party", tier = "big", name = "Office Party Catering", pizzas = 52, pay = 3900, level = 3, patience = 240,
	  blurb = "Fifty-two pizzas for an office party. A whole shift on the line." },
	{ id = "wedding", tier = "big", name = "Wedding Catering", pizzas = 56, pay = 4300, level = 4, patience = 235,
	  blurb = "Fifty-six wedding pizzas. Presentation grades matter." },
	{ id = "stadium", tier = "big", name = "Stadium Night", pizzas = 60, pay = 4700, level = 5, patience = 225,
	  blurb = "Sixty pizzas, two rushes, no mercy from the queue." },
	{ id = "festival", tier = "big", name = "Festival Weekend", pizzas = 64, pay = 5100, level = 6, patience = 220,
	  blurb = "Sixty-four festival pizzas. The full catering marathon." },
}
local SHIFT_BY_ID = {}
for _, s in ipairs(SHIFTS) do SHIFT_BY_ID[s.id] = s end

local UPGRADES = {
	oven    = { label = "Brick Oven", prices = { 500, 3000, 14000 },
		desc = { "Faster bake, wider golden window", "SECOND oven slot: bake two at once", "Blazing deck, widest golden window" } },
	prep    = { label = "Prep Station", prices = { 400, 2400, 11000 },
		desc = { "Bigger ladle + cheese scatter", "Wider dough sweet zone", "Pro bench: everything wider" } },
	counter = { label = "Counter & Queue", prices = { 350, 1600, 6000 },
		desc = { "Customers wait 25% longer", "Comfy queue: 55% patience, tips +15%", "Lounge queue: 85% patience, tips +25%" } },
	scooter = { label = "Delivery Hot-Box", prices = { 450, 3200 },
		desc = { "Delivery-order tips +70%, all tips +10% (scooters stay parked)", "Bigger hot-box: delivery-order tips +150%, all tips +20%" } },
}
local BAKE_TIME = { [0] = 48, 42, 36, 30 }
local GOLDEN = { [0] = { 0.94, 1.10 }, { 0.92, 1.13 }, { 0.90, 1.16 }, { 0.88, 1.20 } }
local function ovenSlots(tier) return tier >= 2 and 2 or 1 end
local function xpForNext(level) return 60 + (level - 1) * 40 end
-- Mid/late goals (persisted; small coin rewards, next goal in HUD)
local GOALS = {
	{ id = "shift1", label = "Finish your first shift", stat = "shiftsDone", need = 1, reward = 200 },
	{ id = "pizza25", label = "Serve 25 pizzas", stat = "pizzasMade", need = 25, reward = 300 },
	{ id = "perfect5", label = "Serve 5 pizzas graded 90+", stat = "perfectPizzas", need = 5, reward = 500 },
	{ id = "shift5", label = "Finish 5 shifts", stat = "shiftsDone", need = 5, reward = 800 },
	{ id = "pizza100", label = "Serve 100 pizzas", stat = "pizzasMade", need = 100, reward = 1500 },
	{ id = "perfect25", label = "Serve 25 pizzas graded 90+", stat = "perfectPizzas", need = 25, reward = 3000 },
	{ id = "pizza400", label = "Serve 400 pizzas (BIG catering pro)", stat = "pizzasMade", need = 400, reward = 6000 },
	{ id = "pizza1000", label = "Serve 1000 pizzas (Nonna legend)", stat = "pizzasMade", need = 1000, reward = 8000 },
	{ id = "perfect100", label = "Serve 100 pizzas graded 90+", stat = "perfectPizzas", need = 100, reward = 2500 },
	{ id = "shift25", label = "Finish 25 shifts", stat = "shiftsDone", need = 25, reward = 3000 },
}

-- ROUND 6 seasonal framework (flag OFF): Festival Rush Week only
-- multiplies tips INSIDE an existing rush by 1.10 (capped, no new
-- rushes, no duration change) + hub bunting when enabled at boot.
local function seasonal2Enabled()
	local o = game:GetService("Workspace"):GetAttribute("Seasonal2Enabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Seasonal2.Enabled == true
end
local function seasonalEnabled()
	if seasonal2Enabled() then return false end -- round8 precedence
	local o = game:GetService("Workspace"):GetAttribute("SeasonalEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Seasonal.Enabled == true
end
local function weatherEnabled()
	local o = game:GetService("Workspace"):GetAttribute("WeatherEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Ambience.WeatherEnabled == true
end
-- ROUND 8 ambience phase (written by the ambience loop after boot)
local ambiencePhase, ambienceClock = "afternoon", 17.6
local function ambienceState()
	return { phase = ambiencePhase, clock = ambienceClock,
		dayNight = CONFIG.Ambience.DayNightEnabled == true,
		weather = weatherEnabled(), weatherCap = CONFIG.Ambience.WeatherCap }
end

-- ROUND 6 prestige (NON-destructive): titles from lifetime pizzas;
-- no reset, no pay multiplier. True rebirth queued for Bobby.
local PRESTIGE = {
	{ pizzas = 400, name = "Prestige I - Catering Pro" },
	{ pizzas = 1000, name = "Prestige II - Nonna Legend" },
	{ pizzas = 2500, name = "Prestige III - Oven Master" },
	{ pizzas = 5000, name = "Prestige IV - Pizza Royalty" },
	{ pizzas = 10000, name = "Prestige V - Living Legend" },
}
local function prestigeFor(d)
	local n = d.pizzasMade or 0
	local level, title, nxt = 0, nil, PRESTIGE[1]
	for i, r in ipairs(PRESTIGE) do
		if n >= r.pizzas then level, title, nxt = i, r.name, PRESTIGE[i + 1] end
	end
	return { level = level, title = title, pizzasMade = n,
		nextAt = nxt and nxt.pizzas or nil, nextTitle = nxt and nxt.name or nil }
end
-- ROUND 8 achievements/collections: derived from save, shape glyph +
-- done/progress/need/reward (never colour-only). Economy-safe: the
-- trophy wall + panel only DISPLAY; goal coins pay in the existing
-- finish flow exactly as before.
local ACH_SHAPES = { "*", "#", "+", "o", "@", "^", "=", "%", "~", "!" }
local function achievementsState(d)
	local list, done = {}, 0
	for i, g in ipairs(GOALS) do
		local prog = math.min(d[g.stat] or 0, g.need)
		local isDone = (d.goalsDone and d.goalsDone[g.id] == true) or prog >= g.need
		if isDone then done += 1 end
		list[i] = { id = g.id, label = g.label, shape = ACH_SHAPES[(i - 1) % #ACH_SHAPES + 1],
			done = isDone, progress = prog, need = g.need, reward = g.reward }
	end
	local tiers, tierMax = 0, 0
	for id, def in pairs(UPGRADES) do
		tiers += (d.upgrades and d.upgrades[id]) or 0
		tierMax += #def.prices
	end
	local pr = prestigeFor(d)
	local collections = {
		{ id = "gear", label = "Kitchen gear tiers owned", shape = "#",
			progress = tiers, need = tierMax },
		{ id = "prestige", label = "Prestige titles earned", shape = "*",
			progress = pr.level, need = #PRESTIGE },
		{ id = "perfect", label = "Perfect pizzas (90+) served", shape = "+",
			progress = math.min(d.perfectPizzas or 0, 100), need = 100 },
	}
	return { list = list, done = done, total = #GOALS, collections = collections }
end
-- ROUND 6 daily/weekly contracts (personal, finish-only progress so
-- leave/spam cannot farm; co-op members each progress their own).
-- Caps: daily <=500 (< one QUICK shift total ~800), weekly <=1800
-- (~2 QUICK shifts). Economy-checked in economy_sim.py.
local function contractFor(d)
	local day = math.floor(os.time() / 86400)
	local kind = day % 3
	local defs = {
		[0] = { text = "Daily contract: finish any QUICK shift", reward = 250 },
		[1] = { text = "Daily contract: finish a shift at avg grade 85+", reward = 350 },
		[2] = { text = "Daily contract: finish any shift", reward = 500 },
	}
	local c = defs[kind]
	return { text = c.text, reward = c.reward, kind = kind,
		done = d.contractDay == day and d.contractDone == true }
end
local function weeklyFor(d)
	local week = math.floor(os.time() / 604800)
	local kind = week % 3
	local defs = {
		[0] = { text = "Weekly contract: finish 3 shifts", need = 3, reward = 1200 },
		[1] = { text = "Weekly contract: serve 32 pizzas on finished shifts", need = 32, reward = 1500 },
		[2] = { text = "Weekly contract: finish 2 shifts at avg grade 85+", need = 2, reward = 1800 },
	}
	local c = defs[kind]
	local fresh = d.weeklyWeek == week
	return { text = c.text, need = c.need, reward = c.reward, kind = kind, week = week,
		progress = fresh and math.min(d.weeklyProgress or 0, c.need) or 0,
		done = fresh and d.weeklyDone == true }
end
-- Returns daily+weekly pay for this finish (personal).
local function contractsOnFinish(d, st, avg)
	local pay = 0
	local c = contractFor(d)
	if not c.done then
		local met = (c.kind == 0 and st.shift.tier == "quick")
			or (c.kind == 1 and avg >= 85) or c.kind == 2
		if met then
			pay += c.reward
			d.contractDay = math.floor(os.time() / 86400)
			d.contractDone = true
		end
	end
	local w = weeklyFor(d)
	if d.weeklyWeek ~= w.week then
		d.weeklyWeek, d.weeklyProgress, d.weeklyDone = w.week, 0, false
	end
	if not d.weeklyDone then
		local inc = 0
		if w.kind == 0 then inc = 1
		elseif w.kind == 1 then inc = st.served
		elseif w.kind == 2 and avg >= 85 then inc = 1 end
		d.weeklyProgress = math.min(w.need, (d.weeklyProgress or 0) + inc)
		if d.weeklyProgress >= w.need then
			d.weeklyDone = true
			pay += w.reward
		end
	end
	return pay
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
for _, name in ipairs({ "TakeShift", "LeaveShift", "FinishShift", "PizzaAction",
	"BuyUpgrade", "StateUpdate", "Toast", "PizzaFX", "OpenPanel", "SetSoundPrefs", "SetSettings",
	"DriveInput", "CoopInvite", "CoopRespond", "CoopLeave", "PizzaStrokeBatch", "WorkerAction" }) do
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
local worldRoot = Instance.new("Folder"); worldRoot.Name = "PizzaShopWorld"; worldRoot.Parent = Workspace
local world = worldRoot
local OFF = { x = 0, z = 0 }
local function setOff(x, z) OFF.x, OFF.z = x, z end
local playerData = {}
local toast, broadcastState, leaveShiftFn, sendState, takeShift
local VEH = { list = {}, byPlayer = {} } -- round 5 driveable scooter registry
local hubModel, seasonalFolder, seasonalPartCount = nil, nil, 0
local seasonal2Folder, seasonal2PartCount = nil, 0 -- round8 second season
local trophyCups, trophyPlaques, trophyHeader = {}, {}, nil -- round8 trophy wall
local updateTrophyHall -- round8 forward (defined after buildHub)
local syncSeasonalDecor -- round7: assigned after buildHub; toggle-safe

---------------------------------------------------------------- WAVE 4 STATION QUEUE
-- Caps above keep a full streaming-off server inside the part budget.
-- Overflow players queue FIFO and are auto-teleported when a spot opens;
-- QUICK jobs bypass the BIG cap. Clicking the queued job again cancels.
local stationQueue = {}
local function activeCounts()
	local total, big, seen = 0, 0, {}
	for _, d in pairs(playerData) do
		-- co-op partners share one station: count the STATION once
		if d.station and not seen[d.station] then
			seen[d.station] = true
			total += 1
			if d.station.shift.tier == "big" then big += 1 end
		end
	end
	return total, big
end
local function capacityInfo()
	local total, big = activeCounts()
	return { total = total, totalCap = CONFIG.MaxConcurrentStations,
		big = big, bigCap = CONFIG.MaxConcurrentBigStations, queued = #stationQueue }
end
local function canAdmit(tier)
	local total, big = activeCounts()
	if total >= CONFIG.MaxConcurrentStations then return false end
	if tier == "big" and big >= CONFIG.MaxConcurrentBigStations then return false end
	return true
end
local function queueIndex(player)
	for i, e in ipairs(stationQueue) do if e.player == player then return i end end
	return nil
end
local function queueInfo(player)
	local i = queueIndex(player)
	if not i then return nil end
	local e = stationQueue[i]
	return { position = i, total = #stationQueue, jobId = e.id, tier = e.tier, name = e.name }
end
local function removeFromQueue(player)
	local i = queueIndex(player)
	if i then table.remove(stationQueue, i) end
	return i ~= nil
end
local function enqueue(player, id, tier, name)
	local i = queueIndex(player)
	if i then stationQueue[i] = { player = player, id = id, tier = tier, name = name }
	else table.insert(stationQueue, { player = player, id = id, tier = tier, name = name }); i = #stationQueue end
	local total, big = activeCounts()
	if tier == "big" and big >= CONFIG.MaxConcurrentBigStations then
		toast(player, string.format("All %d BIG kitchen stations are busy - you are #%d in line for %s. QUICK jobs still start right away, or click %s again to leave the line. We will teleport you when a BIG station opens.",
			CONFIG.MaxConcurrentBigStations, i, name, name))
	else
		toast(player, string.format("All %d kitchen stations are busy (%d active) - you are #%d in line for %s. Click it again to leave the line; we will teleport you when a spot opens.",
			CONFIG.MaxConcurrentStations, total, i, name))
	end
	if sendState then sendState(player) end
end
local function processQueue()
	for i = #stationQueue, 1, -1 do
		local e = stationQueue[i]
		if not playerData[e.player] or playerData[e.player].station then table.remove(stationQueue, i) end
	end
	local guard = 0
	while #stationQueue > 0 and guard <= #stationQueue + 2 do
		guard += 1
		local admitted = false
		for i, e in ipairs(stationQueue) do
			if canAdmit(e.tier) then -- QUICK may skip a BIG-blocked head
				table.remove(stationQueue, i)
				toast(e.player, "A kitchen station opened - starting " .. e.name .. " now!")
				takeShift(e.player, e.id, true)
				admitted = true
				break
			end
		end
		if not admitted then break end
	end
	for _, e in ipairs(stationQueue) do if sendState then sendState(e.player) end end
end
local npcs = {}
local fireLights = {}

---------------------------------------------------------------- BUILD HELPERS
local rng = Random.new(20261230)
local partCount = 0

-- WAVE 4 LOD: small/non-structural detail is tagged LodDecor; the client
-- hides it beyond the player's Detail radius (High/Balanced/Low setting).
-- Colliding and work-surface parts are never tagged.
local LOD_DECOR_NAMES = { TexSpeckle = true, MowStripe = true, MarbleVein = true,
	GrassTuft = true, Flower = true, SmokePuff = true, FoamPuddle = true,
	Puddle = true, LaneDash = true, MortarJoint = true, DriveJoint = true,
	WalkJoint = true, SidewalkJoint = true, MatRib = true, ContainerRib = true,
	RollupSlat = true, DrainSlat = true, HedgeBlob = true, BushClump = true,
	BoothTuft = true, FoamBubble = true, Suds = true }
local TEXTURED = {}
for _, m in ipairs({ "Concrete", "Asphalt", "Brick", "Wood", "WoodPlanks", "Grass",
	"Slate", "Ground", "Sand", "Marble", "Fabric", "Metal", "Rubber", "Granite", "Pebble" }) do
	TEXTURED[Enum.Material[m]] = true
end
local function P(parent, size, cf, color, material, opts)
	opts = opts or {}
	if OFF.x ~= 0 or OFF.z ~= 0 then cf = CFrame.new(OFF.x, 0, OFF.z) * cf end
	local p = Instance.new(opts.wedge and "WedgePart" or opts.corner and "CornerWedgePart" or "Part")
	p.Name = opts.name or "Part"; p.Size = size; p.CFrame = cf
	if material and not opts.noJitter and (TEXTURED[material] or material == Enum.Material.SmoothPlastic) then
		local pos = cf.Position
		local h = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719) * 43758.5453
		local amp = TEXTURED[material] and 0.15 or 0.06
		local f = (1 - amp / 2) + (h - math.floor(h)) * amp
		color = Color3.new(math.clamp(color.R * f, 0, 1), math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
	end
	p.Color = color; p.Material = material or Enum.Material.SmoothPlastic
	if opts.refl then p.Reflectance = opts.refl end
	p.Anchored = true; p.CanCollide = opts.collide == true
	p.CanQuery = opts.query ~= false; p.CanTouch = false
	p.Transparency = opts.transp or 0
	-- WAVE 4 shadow audit: only structural/large parts cast. Small trim,
	-- thin strips and decor no longer pay shadow-map cost (explicit
	-- opts.shadow still wins either way).
	local dims = { size.X, size.Y, size.Z }
	table.sort(dims)
	local floorish = string.find(p.Name, "Floor") or string.find(p.Name, "Ground")
		or string.find(p.Name, "Road") or string.find(p.Name, "Sidewalk")
		or string.find(p.Name, "Driveway") or string.find(p.Name, "Plaza")
		or string.find(p.Name, "Street") or string.find(p.Name, "Parking")
		or string.find(p.Name, "Carpet") or string.find(p.Name, "Rug")
		or string.find(p.Name, "Asphalt") or string.find(p.Name, "Grout")
	-- foliage blobs / sign trim / chair slats / small props: thousands of
	-- casters for no readable shadow (hedge core, sign backer, chair seat
	-- still cast the readable shape). Overrides explicit opts.shadow.
	local noShadow = p.Name == "HedgeBlob" or p.Name == "BushClump"
		or p.Name == "LeafBlade" or p.Name == "FacadeIvy"
		or p.Name == "GrassTuft" or p.Name == "Flower"
		or p.Name == "SignCap" or p.Name == "SignRail" or p.Name == "Sign"
		or p.Name == "BackSlat" or p.Name == "DoughBall" or p.Name == "Pot"
	p.CastShadow = not noShadow and (opts.shadow == true or (opts.shadow ~= false
		and opts.query ~= false and (opts.transp or 0) < 0.5 and not floorish
		and ((opts.collide == true and dims[3] >= 2)
			or (dims[3] * dims[2] >= 8 and dims[2] >= 1)
			or size.X * size.Y * size.Z >= 4)))
	if opts.decor == true or (opts.collide ~= true and (LOD_DECOR_NAMES[p.Name]
		or (opts.query == false and dims[3] <= 1.2))) then
		p:SetAttribute("LodDecor", true)
	end

	-- DEEP5 texture auto-tag: large flat surfaces get a client
	-- EditableImage pattern by material (see client DEEP5 block).
	-- Signs/labels/NPCs/items excluded; geometry lines stay as the
	-- fallback if EditableImage APIs are off. No asset IDs.
	do
		local kindByMat = {
			[Enum.Material.Brick] = "brick", [Enum.Material.WoodPlanks] = "wood",
			[Enum.Material.Wood] = "wood", [Enum.Material.Concrete] = "concrete",
			[Enum.Material.Asphalt] = "asphalt", [Enum.Material.Grass] = "grass",
			[Enum.Material.Slate] = "shingle", [Enum.Material.Marble] = "tile",
			[Enum.Material.Metal] = "metal", [Enum.Material.Granite] = "concrete",
			[Enum.Material.Pebble] = "concrete", [Enum.Material.Sand] = "stucco",
			[Enum.Material.Ground] = "grass",
		}
		local kind = kindByMat[material or Enum.Material.SmoothPlastic]
		local dims = { size.X, size.Y, size.Z }
		table.sort(dims)
		local nm = p.Name
		if opts.tex then -- explicit tag (thin flat surfaces auto-tag misses)
			p:SetAttribute("TexKind", opts.tex)
		elseif kind and not opts.wedge and not opts.corner and not opts.shape
			and (opts.transp or 0) < 0.05
			and dims[3] >= 8 and dims[2] >= 2.5
			and not string.find(nm, "Sign") and not string.find(nm, "Poster")
			and not string.find(nm, "Label") and not string.find(nm, "Card")
			and not string.find(nm, "Menu") and not string.find(nm, "Npc")
			and not string.find(nm, "NPC") and not string.find(nm, "Trash")
			and not string.find(nm, "Item") and not string.find(nm, "Pizza")
			and not string.find(nm, "Dough") and not string.find(nm, "Cheese") then
			p:SetAttribute("TexKind", kind)
		end
	end

	p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
	if opts.shape and not opts.wedge and not opts.corner then p.Shape = opts.shape end
	if opts.mesh then
		local m = Instance.new("SpecialMesh")
		m.MeshType = opts.mesh == "cone" and Enum.MeshType.Wedge --[[no cone member in MeshType; Wedge approximates it]] or opts.mesh == "sphere" and Enum.MeshType.Sphere or Enum.MeshType.Cylinder
		m.Scale = Vector3.new(1, 1, 1); m.Parent = p
	end
	p.Parent = parent; partCount += 1
	return p
end
local function box(parent, x, y, z, sx, sy, sz, color, material, yawDeg, opts)
	local cf = CFrame.new(x, y, z)
	if yawDeg and yawDeg ~= 0 then cf = cf * CFrame.Angles(0, math.rad(yawDeg), 0) end
	return P(parent, Vector3.new(sx, sy, sz), cf, color, material, opts)
end
local function disc(parent, x, y, z, diam, thick, color, material, opts)
	return P(parent, Vector3.new(thick, diam, diam),
		CFrame.new(x, y, z) * CFrame.Angles(0, 0, math.rad(90)), color, material, opts)
end
local function ball(parent, x, y, z, sx, sy, sz, color, material, opts)
	opts = opts or {}; opts.shape = Enum.PartType.Ball
	return P(parent, Vector3.new(sx, sy, sz), CFrame.new(x, y, z), color, material, opts)
end
local function model(parent, name)
	local m = Instance.new("Model"); m.Name = name; m.Parent = parent; return m
end

---------------------------------------------------------------- HERO MODELS
-- Optional generated mesh models in ServerStorage/MuseModels.
-- Base-name, version-agnostic lookup: caller may pass the bare base
-- or any _vN name; bare, _v1, _v2, _v3, _v4 (any _v<number>) all
-- match, highest version present wins. Absent/error -> nil and the
-- part-built fallback is left completely unchanged. pcall-guarded.
function CONFIG.cloneHeroModel(name) -- on CONFIG: main chunk at 200-local cap
	local ok, clone = pcall(function()
		local folder = game:GetService("ServerStorage"):FindFirstChild("MuseModels")
		if not folder then return nil end
		local base = string.gsub(name, "_v%d+$", "")
		local src, bestVer = nil, -1
		for _, child in ipairs(folder:GetChildren()) do
			local ver = nil
			if child.Name == base then ver = 0
			elseif string.sub(child.Name, 1, #base + 2) == base .. "_v" then
				local digits = string.sub(child.Name, #base + 3)
				if string.match(digits, "^%d+$") then ver = tonumber(digits) end
			end
			if ver and ver > bestVer then src, bestVer = child, ver end
		end
		if not src then return nil end
		pcall(function() src.Archivable = true end)
		return src:Clone()
	end)
	if ok then return clone end
	return nil
end

-- Scale a hero clone so its longest bbox side is targetMax studs,
-- yaw it, sit its bbox bottom on baseY centred at (cx, cz), anchor
-- every part (display only: no collide/query, scripts stripped).
-- Returns the clone, or nil (clone destroyed) on any failure.
function CONFIG.placeHeroModel(clone, parent, cx, baseY, cz, targetMax, yawRad)
	if not clone then return nil end
	local ok = pcall(function()
		local parts = {}
		if clone:IsA("BasePart") then table.insert(parts, clone) end
		for _, d in ipairs(clone:GetDescendants()) do
			if d:IsA("BasePart") then table.insert(parts, d)
			elseif d:IsA("Script") or d:IsA("LocalScript") then d:Destroy() end
		end
		if #parts == 0 then error("hero model has no parts") end
		local function bbox()
			local lo = Vector3.new(math.huge, math.huge, math.huge)
			local hi = -lo
			for _, p in ipairs(parts) do
				local s = p.Size / 2
				for _, sx in ipairs({ -1, 1 }) do for _, sy in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
					local c = p.CFrame:PointToWorldSpace(Vector3.new(sx * s.X, sy * s.Y, sz * s.Z))
					lo = Vector3.new(math.min(lo.X, c.X), math.min(lo.Y, c.Y), math.min(lo.Z, c.Z))
					hi = Vector3.new(math.max(hi.X, c.X), math.max(hi.Y, c.Y), math.max(hi.Z, c.Z))
				end end end
			end
			return lo, hi
		end
		local lo, hi = bbox()
		local size, center = hi - lo, (hi + lo) / 2
		local factor = math.clamp(targetMax / math.max(size.X, size.Y, size.Z, 0.001), 0.001, 1000)
		local rot = CFrame.Angles(0, yawRad or 0, 0)
		for _, p in ipairs(parts) do
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			local pos = center + rot:VectorToWorldSpace((p.Position - center) * factor)
			p.Size = p.Size * factor
			p.CFrame = CFrame.new(pos) * rot * (p.CFrame - p.Position)
		end
		local lo2, hi2 = bbox()
		local delta = Vector3.new(cx - (lo2.X + hi2.X) / 2, baseY - lo2.Y, cz - (lo2.Z + hi2.Z) / 2)
		for _, p in ipairs(parts) do p.CFrame = p.CFrame + delta end
		clone.Parent = parent
	end)
	if ok then return clone end
	pcall(function() clone:Destroy() end)
	return nil
end
local function speckle(parent, cx, cz, w, d, y, count, colors, material, seed, sMin, sMax)
	local r = Random.new(seed)
	for _ = 1, count do
		local sx = r:NextNumber(sMin or 0.2, sMax or 0.7)
		box(parent, cx + r:NextNumber(-w / 2, w / 2), y, cz + r:NextNumber(-d / 2, d / 2),
			sx, 0.05, sx * r:NextNumber(0.5, 1.4), colors[r:NextInteger(1, #colors)],
			material, r:NextNumber(0, 180), { name = "TexSpeckle", query = false })
	end
end
local function marbleVeins(parent, cx, cz, w, d, y, count, seed)
	local r = Random.new(seed)
	for _ = 1, count do
		local x, z = cx + r:NextNumber(-w / 2, w / 2), cz + r:NextNumber(-d / 2, d / 2)
		local a = r:NextNumber(0, 180); local len = r:NextNumber(2.5, 6)
		box(parent, x, y, z, len, 0.04, 0.1, Color3.fromRGB(150, 152, 160), Enum.Material.Marble, a,
			{ name = "MarbleVein", query = false, transp = 0.35 })
		box(parent, x + math.cos(math.rad(a)) * len * 0.45, y, z - math.sin(math.rad(a)) * len * 0.45,
			len * 0.5, 0.04, 0.07, Color3.fromRGB(170, 168, 160), Enum.Material.Marble, a + r:NextNumber(-35, 35),
			{ name = "MarbleVein", query = false, transp = 0.45 })
	end
end
local function sign(parent, x, y, z, w, h, yawDeg, text, sub, bg, fg)
	local frameC = Color3.fromRGB(56, 40, 30)
	box(parent, x, y, z, w + 0.7, h + 0.7, 0.22, frameC, Enum.Material.Wood, yawDeg, { name = "SignBacker", shadow = true })
	local rad = math.rad(yawDeg or 0); local fx, fz = -math.sin(rad), -math.cos(rad)
	box(parent, x + fx * 0.05, y + h / 2 + 0.45, z + fz * 0.05, w + 1.1, 0.45, 0.9, frameC, Enum.Material.Wood, yawDeg, { name = "SignCap", shadow = true })
	box(parent, x, y - h / 2 - 0.4, z, w + 0.9, 0.4, 0.6, frameC, Enum.Material.Wood, yawDeg, { name = "SignRail", shadow = true })
	local board = box(parent, x + fx * 0.14, y, z + fz * 0.14, w, h, 0.35, bg or Color3.fromRGB(74, 36, 30), Enum.Material.SmoothPlastic, yawDeg, { name = "Sign", shadow = true })
	local gui = Instance.new("SurfaceGui"); gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(w * 40, h * 40); gui.Parent = board
	local label = Instance.new("TextLabel"); label.Size = UDim2.fromScale(1, sub and 0.66 or 1)
	label.BackgroundTransparency = 1; label.Text = text
	label.TextColor3 = fg or Color3.fromRGB(250, 240, 220); label.Font = Enum.Font.GothamBold
	label.TextScaled = true; label.Parent = gui
	if sub then
		local s = label:Clone(); s.Position = UDim2.fromScale(0, 0.66); s.Size = UDim2.fromScale(1, 0.34)
		s.Text = sub; s.Font = Enum.Font.Gotham; s.Parent = gui
	end
	return board
end
-- Hold-E prompt (Bobby standard: teleport/shift/enter = hold E; core verb
-- = Left Mouse). ClickablePrompt keeps mobile tap working.
local function addPrompt(anchor, actionText, objectText, handler)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = actionText; pr.ObjectText = objectText
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pr.HoldDuration = 0.6; pr.MaxActivationDistance = 14
	pr.RequiresLineOfSight = false; pr.ClickablePrompt = true
	pr.Parent = anchor
	pr.Triggered:Connect(function(player)
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		-- Scooters are parked decoration: no seated-rider prompt guard.
		if hrp and (hrp.Position - anchor.Position).Magnitude <= 20 then handler(player)
		elseif toast then toast(player, "Walk up to the prompt first, then hold E.") end
	end)
	return pr
end
local function addClick(part, handler)
	local cd = Instance.new("ClickDetector")
	cd.MaxActivationDistance = 36; cd.Parent = part
	cd.MouseClick:Connect(function(player) handler(player) end)
	return cd
end
local C = {
	cream = Color3.fromRGB(238, 228, 208), white = Color3.fromRGB(246, 244, 238), creamDark = Color3.fromRGB(216, 200, 172),
	brick = Color3.fromRGB(150, 82, 62), brickDark = Color3.fromRGB(122, 64, 48),
	terra = Color3.fromRGB(176, 96, 64), wood = Color3.fromRGB(146, 104, 64),
	woodDark = Color3.fromRGB(102, 70, 42), woodLight = Color3.fromRGB(182, 140, 94),
	marble = Color3.fromRGB(232, 230, 226), steel = Color3.fromRGB(158, 164, 170),
	steelDark = Color3.fromRGB(104, 110, 118), black = Color3.fromRGB(34, 32, 34),
	red = Color3.fromRGB(164, 52, 42), green = Color3.fromRGB(74, 116, 66),
	leaf = Color3.fromRGB(62, 112, 58), leafDark = Color3.fromRGB(44, 88, 48),
	glass = Color3.fromRGB(120, 150, 158), brass = Color3.fromRGB(176, 140, 78),
	tileA = Color3.fromRGB(226, 216, 196), tileB = Color3.fromRGB(120, 62, 52),
	asphalt = Color3.fromRGB(54, 56, 62), concrete = Color3.fromRGB(176, 176, 172),
	grass = Color3.fromRGB(92, 140, 72), dough = Color3.fromRGB(236, 214, 168),
}

---------------------------------------------------------------- SCENERY
local function brickWall(parent, x, y, z, len, h, thick, yawDeg, baseColor, collide)
	local m = model(parent, "BrickWall")
	local rad = math.rad(yawDeg or 0)
	local function localBox(lx, ly, lz, sx, sy, sz, col, mat, opts)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, y + ly, wz, sx, sy, sz, col, mat, yawDeg, opts)
	end
	localBox(0, 0, 0, len, h, thick, baseColor or C.brick, Enum.Material.Brick,
		{ name = "WallCore", collide = collide, shadow = true })
	local courses = math.floor(h / 1.15)
	for i = 1, courses - 1 do
		-- Round 4: transp 0.25 mortar vanished; walls read as flat slabs.
		localBox(0, -h / 2 + i * 1.15, thick / 2 + 0.03, len, 0.32, 0.1,
			Color3.fromRGB(222, 206, 182), Enum.Material.Concrete, { name = "MortarCourse", query = false, transp = 0.02 })
		localBox(0, -h / 2 + i * 1.15, -thick / 2 - 0.03, len, 0.32, 0.1,
			Color3.fromRGB(216, 200, 176), Enum.Material.Concrete, { name = "MortarCourse", query = false, transp = 0.05 })
	end
	local r = Random.new(math.floor(x * 7 + z * 13 + len))
	for i = 0, courses - 1 do
		local off = (i % 2) * 1.6
		local lx = -len / 2 + off + 1.6
		while lx < len / 2 - 0.5 do
			if r:NextNumber() < 0.16 then -- round8 trim funds trophy wall
				localBox(lx, -h / 2 + i * 1.15 + 0.57, thick / 2 + 0.03, 0.18, 0.95, 0.08,
					Color3.fromRGB(206, 188, 164), Enum.Material.Concrete, { name = "MortarJoint", query = false, transp = 0.12 })
			end
			lx += 4.8
		end
	end
	localBox(0, h / 2 + 0.22, 0, len + 0.5, 0.45, thick + 0.55, C.creamDark, Enum.Material.Concrete,
		{ name = "WallCap", shadow = true })
	return m
end
local function tileFloor(parent, cx, cz, w, d, y, colA, colB, tile)
	tile = tile or 4
	box(parent, cx, y - 0.16, cz, w, 0.32, d, Color3.fromRGB(120, 112, 100), Enum.Material.Concrete,
		0, { name = "GroutBase", collide = true })
	local nx, nz = math.floor(w / tile), math.floor(d / tile)
	for ix = 0, nx - 1 do for iz = 0, nz - 1 do
		local col = (ix + iz) % 2 == 0 and colA or colB
		box(parent, cx - w / 2 + tile * (ix + 0.5), y, cz - d / 2 + tile * (iz + 0.5),
			tile - 0.14, 0.14, tile - 0.14, col, Enum.Material.Marble, 0,
			{ name = "FloorTile", query = false })
	end end
	speckle(parent, cx, cz, w - 2, d - 2, y + 0.09, math.floor(w * d / 130),
		{ Color3.fromRGB(150, 140, 124), Color3.fromRGB(96, 84, 72) }, Enum.Material.Marble, 777, 0.15, 0.45)
end
local function hangingLamp(parent, x, yTop, z, drop, shadeColor, withLight)
	local m = model(parent, "HangingLamp")
	P(m, Vector3.new(drop, 0.09, 0.09), CFrame.new(x, yTop - drop / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "LampCord", query = false })
	disc(m, x, yTop - 0.12, z, 0.7, 0.22, C.brass, Enum.Material.Metal, { name = "CeilingRose", query = false })
	local shadeY = yTop - drop
	P(m, Vector3.new(2.3, 1.5, 2.3), CFrame.new(x, shadeY, z) * CFrame.Angles(math.rad(180), 0, 0),
		shadeColor or C.red, Enum.Material.Metal, { name = "LampShade", mesh = "cone", shadow = true })
	disc(m, x, shadeY - 0.72, z, 2.34, 0.12, C.brass, Enum.Material.Metal, { name = "ShadeRim", query = false })
	local bulb = ball(m, x, shadeY - 0.95, z, 0.62, 0.72, 0.62, Color3.fromRGB(255, 226, 170),
		Enum.Material.Neon, { name = "Bulb", query = false, noJitter = true })
	if withLight then
		local li = Instance.new("PointLight"); li.Color = Color3.fromRGB(255, 214, 160)
		li.Brightness = 2.4; li.Range = 38; li.Parent = bulb -- WAVE4 trim 26->20
	end
	return m
end
local function chair(parent, x, z, yawDeg, seatColor)
	local m = model(parent, "Chair")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, opts)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, ly, wz, sx, sy, sz, col, mat, yawDeg, opts)
	end
	lb(0, 1.55, 0, 1.9, 0.22, 1.9, seatColor or C.wood, Enum.Material.Wood, { name = "ChairSeat", collide = true, shadow = true })
	lb(0, 1.72, 0, 1.7, 0.14, 1.7, C.red, Enum.Material.Fabric, { name = "SeatPad", query = false })
	for _, s in ipairs({ { -0.8, -0.8 }, { 0.8, -0.8 }, { -0.8, 0.8 }, { 0.8, 0.8 } }) do
		lb(s[1], 0.72, s[2], 0.2, 1.45, 0.2, C.woodDark, Enum.Material.Wood, { name = "ChairLeg", query = false })
	end
	for i = -1, 1 do
		lb(i * 0.62, 2.75, -0.88 - math.abs(i) * 0.1, 0.5, 2.3, 0.16, C.wood, Enum.Material.Wood,
			{ name = "BackSlat", shadow = true })
	end
	lb(0, 3.85, -0.95, 1.95, 0.3, 0.2, C.woodDark, Enum.Material.Wood, { name = "BackRail", shadow = true })
	return m
end
local function tableSet(parent, x, z, seats, seed)
	local m = model(parent, "TableSet")
	local r = Random.new(seed or 5)
	disc(m, x, 2.62, z, 5.6, 0.28, C.marble, Enum.Material.Marble, { name = "TableTop", collide = true, shadow = true })
	disc(m, x, 2.44, z, 5.9, 0.14, C.woodDark, Enum.Material.Wood, { name = "TableEdge", query = false })
	P(m, Vector3.new(2.1, 0.55, 0.55), CFrame.new(x, 1.25, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "Pedestal", shape = Enum.PartType.Cylinder, shadow = true })
	disc(m, x, 0.16, z, 3.0, 0.3, C.black, Enum.Material.Metal, { name = "PedestalFoot", collide = true })
	marbleVeins(m, x, z, 4.6, 4.6, 2.78, 3, (seed or 5) + 40)
	for i = 1, seats do
		local a = (i - 1) / seats * math.pi * 2 + 0.4
		local px, pz = x + math.cos(a) * 1.85, z + math.sin(a) * 1.85
		disc(m, px, 2.82, pz, 1.5, 0.1, Color3.fromRGB(246, 244, 238), Enum.Material.SmoothPlastic, { name = "Plate", query = false })
		disc(m, px, 2.88, pz, 1.05, 0.08, Color3.fromRGB(232, 226, 214), Enum.Material.SmoothPlastic, { name = "PlateInner", query = false })
		P(m, Vector3.new(0.55, 0.34, 0.34), CFrame.new(px + 0.75, 3.05, pz + 0.3) * CFrame.Angles(0, 0, math.rad(90)),
			C.glass, Enum.Material.Glass, { name = "Glass", shape = Enum.PartType.Cylinder, query = false, transp = 0.35 })
		chair(m, x + math.cos(a) * 3.9, z + math.sin(a) * 3.9, -math.deg(a) + 90, C.wood)
	end
	disc(m, x, 2.95, z, 0.55, 0.4, C.brass, Enum.Material.Metal, { name = "CandleCup", query = false })
	ball(m, x, 3.3, z, 0.22, 0.4, 0.22, Color3.fromRGB(255, 196, 110), Enum.Material.Neon, { name = "Flame", query = false, noJitter = true })
	box(m, x + 1.1, 3.25, z - 0.9, 0.12, 1.0, 0.8, C.cream, Enum.Material.SmoothPlastic, 25, { name = "MenuStand", query = false })
	box(m, x - 1.15, 3.0, z + 0.85, 0.7, 0.45, 0.25, C.steel, Enum.Material.Metal, -15, { name = "NapkinHolder", query = false })
	if r:NextNumber() < 0.7 then
		disc(m, x - 0.2, 2.86, z + 0.15, 2.5, 0.14, Color3.fromRGB(222, 176, 104), Enum.Material.SmoothPlastic, { name = "TablePizzaCrust", query = false })
		disc(m, x - 0.2, 2.95, z + 0.15, 2.15, 0.08, Color3.fromRGB(238, 196, 96), Enum.Material.SmoothPlastic, { name = "TablePizzaCheese", query = false })
		for _ = 1, 7 do
			local a, rr = r:NextNumber(0, 6.28), r:NextNumber(0.2, 0.85)
			disc(m, x - 0.2 + math.cos(a) * rr, 3.02, z + 0.15 + math.sin(a) * rr, 0.42, 0.07,
				Color3.fromRGB(150, 44, 38), Enum.Material.SmoothPlastic, { name = "Pepperoni", query = false })
		end
	end
	return m
end
local function plant(parent, x, z, scale, potColor)
	local m = model(parent, "Plant"); scale = scale or 1
	P(m, Vector3.new(1.5 * scale, 1.9 * scale, 1.9 * scale),
		CFrame.new(x, 0.75 * scale, z) * CFrame.Angles(math.rad(180), 0, 0),
		potColor or C.terra, Enum.Material.Slate, { name = "Pot", mesh = "cone", collide = true, shadow = true })
	disc(m, x, 1.52 * scale, z, 2.0 * scale, 0.22 * scale, potColor or C.terra, Enum.Material.Slate, { name = "PotRim", query = false })
	disc(m, x, 1.6 * scale, z, 1.75 * scale, 0.12, Color3.fromRGB(74, 54, 38), Enum.Material.Ground, { name = "Soil", query = false })
	local r = Random.new(math.floor(x * 3 + z * 7))
	for i = 1, 5 do -- round8 trim (leaf blades)
		local a = i / 5 * math.pi * 2 + r:NextNumber(-0.3, 0.3)
		local lean = r:NextNumber(18, 42)
		P(m, Vector3.new(2.6 * scale, 0.55 * scale, 0.16),
			CFrame.new(x + math.cos(a) * 0.8 * scale, (2.6 + r:NextNumber(0, 0.7)) * scale, z + math.sin(a) * 0.8 * scale)
				* CFrame.Angles(0, -a, math.rad(lean)),
			i % 2 == 0 and C.leaf or C.leafDark, Enum.Material.Grass, { name = "LeafBlade", query = false, shadow = true })
	end
	ball(m, x, 2.5 * scale, z, 1.7 * scale, 1.5 * scale, 1.7 * scale, C.leafDark, Enum.Material.Grass, { name = "PlantCore", query = false })
	return m
end
local SKIN = { Color3.fromRGB(238, 196, 160), Color3.fromRGB(206, 156, 116), Color3.fromRGB(150, 104, 72), Color3.fromRGB(104, 70, 48) }
local SHIRTS = { Color3.fromRGB(164, 52, 42), Color3.fromRGB(74, 96, 128), Color3.fromRGB(88, 128, 84),
	Color3.fromRGB(210, 180, 120), Color3.fromRGB(120, 84, 140), Color3.fromRGB(226, 222, 214) }
local HAIR = { Color3.fromRGB(52, 38, 28), Color3.fromRGB(24, 22, 24), Color3.fromRGB(150, 108, 62), Color3.fromRGB(190, 190, 186) }
local function npc(parent, x, z, yawDeg, seed, opts)
	opts = opts or {}
	local r = Random.new(seed)
	local m = model(parent, opts.name or "NPC")
	local rad = math.rad(yawDeg or 0)
	local skin, shirt, hair = SKIN[r:NextInteger(1, #SKIN)], opts.shirt or SHIRTS[r:NextInteger(1, #SHIRTS)], HAIR[r:NextInteger(1, #HAIR)]
	local pants = ({ Color3.fromRGB(58, 60, 72), Color3.fromRGB(84, 68, 54),
		Color3.fromRGB(46, 64, 84), Color3.fromRGB(110, 96, 80) })[r:NextInteger(1, 4)]
	local shoeC = ({ C.black, Color3.fromRGB(240, 240, 238), Color3.fromRGB(190, 60, 50) })[r:NextInteger(1, 3)]
	local seated = opts.seated
	local hipY = seated and 1.75 or 2.55
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	if seated then
		for _, s in ipairs({ -0.42, 0.42 }) do
			lb(s, 1.62, 0.75, 0.55, 0.55, 1.6, pants, Enum.Material.Fabric, { name = "Thigh" .. (s > 0 and "R" or "L"), query = false })
			lb(s, 0.75, 1.45, 0.5, 1.5, 0.5, pants, Enum.Material.Fabric, { name = "Shin" .. (s > 0 and "R" or "L"), query = false })
			lb(s, 0.14, 1.72, 0.55, 0.26, 0.95, shoeC, Enum.Material.Rubber, { name = "Shoe", query = false })
		end
	else
		for _, s in ipairs({ -0.42, 0.42 }) do
			lb(s, 1.32, 0, 0.58, 2.45, 0.62, pants, Enum.Material.Fabric, { name = "Leg" .. (s > 0 and "R" or "L"), query = false, shadow = true })
			lb(s, 0.14, 0.18, 0.6, 0.28, 1.0, shoeC, Enum.Material.Rubber, { name = "Shoe", query = false })
		end
	end
	lb(0, hipY + 0.95, 0, 1.65, 1.95, 0.95, shirt, Enum.Material.Fabric, { name = "Torso", shadow = true })
	lb(0, hipY + 0.12, 0, 1.7, 0.35, 1.0, pants, Enum.Material.Fabric, { name = "Waistband", query = false })
	if opts.apron then
		lb(0, hipY + 0.72, 0.52, 1.35, 1.75, 0.1, Color3.fromRGB(240, 236, 226), Enum.Material.Fabric, { name = "Apron", query = false })
		lb(0, hipY + 1.62, 0.52, 1.35, 0.22, 0.1, C.red, Enum.Material.Fabric, { name = "ApronStrap", query = false })
		lb(0.32, hipY + 0.35, 0.58, 0.55, 0.5, 0.08, Color3.fromRGB(222, 216, 200), Enum.Material.Fabric, { name = "ApronPocket", query = false })
	end
	local armSwing = opts.armPose or 0
	for _, s in ipairs({ -1, 1 }) do
		local ax = s * 1.08
		lb(ax, hipY + 1.28, armSwing * 0.3, 0.48, 1.25, 0.52, shirt, Enum.Material.Fabric, { name = "UpperArm" .. (s > 0 and "R" or "L"), query = false, shadow = true })
		lb(ax, hipY + 0.42, armSwing * 0.75, 0.42, 1.05, 0.46, skin, Enum.Material.SmoothPlastic, { name = "Forearm" .. (s > 0 and "R" or "L"), query = false })
		ball(m, x + (ax) * math.cos(rad) + (armSwing * 0.95) * math.sin(rad), hipY - 0.18,
			z - ax * math.sin(rad) + (armSwing * 0.95) * math.cos(rad), 0.46, 0.5, 0.46, skin,
			Enum.Material.SmoothPlastic, { name = "Hand" .. (s > 0 and "R" or "L"), query = false })
	end
	local headY = hipY + 2.55
	ball(m, x, headY, z, 1.18, 1.3, 1.12, skin, Enum.Material.SmoothPlastic, { name = "Head", shadow = true })
	ball(m, x - math.sin(rad) * 0.1, headY + 0.34, z - math.cos(rad) * 0.1, 1.26, 0.85, 1.2, hair, Enum.Material.Fabric, { name = "Hair", query = false })
	if r:NextNumber() < 0.45 then
		ball(m, x - math.sin(rad) * 0.55, headY + 0.62, z - math.cos(rad) * 0.55, 0.55, 0.55, 0.55, hair, Enum.Material.Fabric, { name = "HairBun", query = false })
	end
	if opts.chefHat then
		disc(m, x, headY + 0.78, z, 1.3, 0.5, Color3.fromRGB(248, 246, 240), Enum.Material.Fabric, { name = "ChefHatBand", query = false })
		ball(m, x, headY + 1.35, z, 1.55, 1.0, 1.5, Color3.fromRGB(248, 246, 240), Enum.Material.Fabric, { name = "ChefHatTop", query = false })
	end
	for _, s in ipairs({ -0.26, 0.26 }) do
		local wx = x + s * math.cos(rad) + 0.55 * math.sin(rad)
		local wz = z - s * math.sin(rad) + 0.55 * math.cos(rad)
		ball(m, wx, headY + 0.08, wz, 0.13, 0.17, 0.08, C.black, Enum.Material.SmoothPlastic, { name = "Eye", query = false, noJitter = true })
	end
	local mx, mz = x + 0.56 * math.sin(rad), z + 0.56 * math.cos(rad)
	box(m, mx, headY - 0.34, mz, 0.42, 0.09, 0.07, Color3.fromRGB(150, 84, 72), Enum.Material.SmoothPlastic, yawDeg, { name = "Mouth", query = false })
	ball(m, mx, headY - 0.12, mz, 0.2, 0.28, 0.18, skin, Enum.Material.SmoothPlastic, { name = "Nose", query = false })
	for _, s in ipairs({ -1, 1 }) do
		local bx = x + s * 0.26 * math.cos(rad) + 0.55 * math.sin(rad)
		local bz = z - s * 0.26 * math.sin(rad) + 0.55 * math.cos(rad)
		box(m, bx, headY + 0.3, bz, 0.32, 0.08, 0.07, hair, Enum.Material.Fabric, yawDeg, { name = "Brow", query = false })
		local cx2 = x + s * 0.44 * math.cos(rad) + 0.5 * math.sin(rad)
		local cz2 = z - s * 0.44 * math.sin(rad) + 0.5 * math.cos(rad)
		ball(m, cx2, headY - 0.22, cz2, 0.26, 0.18, 0.1, Color3.fromRGB(226, 150, 140),
			Enum.Material.SmoothPlastic, { name = "Cheek", query = false })
	end
	-- clothing variety: stripe / cardigan / scarf / cap / glasses / watch
	local v = r:NextInteger(1, 12)
	if not opts.apron and v % 3 == 0 then
		lb(0, hipY + 1.35, 0.5, 1.66, 0.4, 0.08, C.cream, Enum.Material.Fabric, { name = "ShirtStripe", query = false })
	elseif not opts.apron and v % 3 == 1 then
		for _, s2 in ipairs({ -0.56, 0.56 }) do
			lb(s2, hipY + 0.95, 0.48, 0.55, 1.9, 0.09, pants, Enum.Material.Fabric, { name = "Cardigan", query = false })
		end
	end
	if v % 4 == 0 and not opts.chefHat then
		ball(m, x, headY + 0.52, z, 1.34, 0.55, 1.28, C.red, Enum.Material.Fabric, { name = "Cap", query = false })
		local bx2, bz2 = x + 0.78 * math.sin(rad), z + 0.78 * math.cos(rad)
		box(m, bx2, headY + 0.38, bz2, 0.95, 0.1, 0.55, C.red, Enum.Material.Fabric, yawDeg, { name = "CapBrim", query = false })
	end
	if v % 5 == 0 then
		for _, s2 in ipairs({ -0.26, 0.26 }) do
			local gx = x + s2 * math.cos(rad) + 0.58 * math.sin(rad)
			local gz = z - s2 * math.sin(rad) + 0.58 * math.cos(rad)
			box(m, gx, headY + 0.08, gz, 0.4, 0.34, 0.06, C.black, Enum.Material.SmoothPlastic, yawDeg,
				{ name = "Glasses", query = false })
		end
	end
	if seated then -- napkin + fork hand dressing for diners
		lb(0, hipY + 0.28, 0.62, 1.1, 0.5, 0.07, C.cream, Enum.Material.Fabric, { name = "Napkin", query = false })
	end
	if opts.work == "toss" then -- CREW-A dough disc tossed over the hands
		disc(m, x, hipY + 2.6, z + 0.9, 2.3, 0.22, C.dough, Enum.Material.SmoothPlastic,
			{ name = "CrewDough", query = false, shadow = true })
		disc(m, x, hipY + 2.74, z + 0.9, 1.7, 0.1, Color3.fromRGB(246, 232, 200), Enum.Material.SmoothPlastic,
			{ name = "CrewDoughTop", query = false })
	elseif opts.work == "sauce" then -- CREW-A ladle + sauce pot in hand line
		ball(m, x + 1.1, hipY + 0.1, z + 0.95, 0.85, 0.5, 0.85, C.steel,
			Enum.Material.Metal, { name = "CrewLadleCup", query = false })
		disc(m, x + 1.1, hipY + 0.34, z + 0.95, 0.68, 0.12, Color3.fromRGB(176, 52, 36),
			Enum.Material.SmoothPlastic, { name = "CrewLadleSauce", query = false })
	end
	local walk = nil
	if opts.walk then
		walk = {}
		for _, wp in ipairs(opts.walk) do walk[#walk + 1] = { x = wp[1] + OFF.x, z = wp[2] + OFF.z } end
	end
	-- WAVE 2 personality bubble (BillboardGui, MaxDistance local)
	local bubbleLabel = nil
	if opts.line then
		local anchor = ball(m, x, headY + 1.55, z, 0.35, 0.35, 0.35, C.cream,
			Enum.Material.SmoothPlastic, { name = "BubbleAnchor", query = false })
		anchor.Transparency = 1
		local gui = Instance.new("BillboardGui")
		gui.Name = "SpeechBubble"; gui.Size = UDim2.fromOffset(200, 42)
		gui.StudsOffset = Vector3.new(0, 1.1, 0); gui.MaxDistance = 40
		gui.AlwaysOnTop = false; gui.Parent = anchor
		bubbleLabel = Instance.new("TextLabel")
		bubbleLabel.Size = UDim2.fromScale(1, 1)
		bubbleLabel.BackgroundColor3 = Color3.fromRGB(250, 243, 228)
		bubbleLabel.BackgroundTransparency = 0.08
		bubbleLabel.TextColor3 = Color3.fromRGB(46, 34, 28)
		bubbleLabel.Font = Enum.Font.GothamBold; bubbleLabel.TextSize = 15
		bubbleLabel.TextWrapped = true; bubbleLabel.Text = opts.line
		bubbleLabel.Parent = gui
	end
	table.insert(npcs, { model = m, phase = r:NextNumber(0, 6.28), seated = seated,
		bubble = bubbleLabel, line = opts.line, celebrateLine = opts.celebrateLine,
		x = x + OFF.x, z = z + OFF.z, yaw = yawDeg or 0, role = opts.role or (seated and "diner" or "idle"),
		walk = walk, speed = opts.speed or 2.0, owner = opts.owner, celebrateUntil = 0,
		work = opts.work }) -- CREW-A verb animation tag
	return m
end

local function brickOven(parent, x, z, yawDeg, scale)
	scale = scale or 1
	local m = model(parent, "BrickOven")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	lb(0, 0.5, 0, 15 * scale, 1.0, 10 * scale, C.concrete, Enum.Material.Concrete, { name = "Hearth", collide = true, shadow = true })
	lb(0, 3.4, -0.6, 14 * scale, 4.8, 8.6 * scale, C.brick, Enum.Material.Brick, { name = "OvenBody", collide = true, shadow = true })
	lb(0, 6.6, -0.9, 12.4 * scale, 1.8, 7.6 * scale, C.brickDark, Enum.Material.Brick, { name = "OvenDome1", shadow = true })
	lb(0, 8.1, -1.2, 10.2 * scale, 1.5, 6.4 * scale, C.brick, Enum.Material.Brick, { name = "OvenDome2", shadow = true })
	lb(0, 9.3, -1.5, 7.6 * scale, 1.2, 5.2 * scale, C.brickDark, Enum.Material.Brick, { name = "OvenDome3", shadow = true })
	for i = 1, 5 do
		lb(0, 1.6 + i * 1.05, 3.78 * scale, 13.6 * scale, 0.13, 0.07, Color3.fromRGB(206, 190, 168),
			Enum.Material.Concrete, { name = "OvenMortar", query = false, transp = 0.3 })
	end
	local mouthY, mouthZ = 3.6 * scale, 3.75 * scale
	lb(0, mouthY, mouthZ - 0.7, 6.4 * scale, 4.4 * scale, 1.6, Color3.fromRGB(24, 16, 12),
		Enum.Material.Slate, { name = "OvenMouth", query = false, noJitter = true })
	for i = 0, 10 do
		local a = math.pi * (i / 10)
		local ax, ay = math.cos(a) * 3.55 * scale, mouthY + 0.6 + math.sin(a) * 2.5 * scale
		local wx = x + ax * math.cos(rad) + (mouthZ + 0.25) * math.sin(rad)
		local wz = z - ax * math.sin(rad) + (mouthZ + 0.25) * math.cos(rad)
		P(m, Vector3.new(1.15 * scale, 1.7 * scale, 0.7),
			CFrame.new(wx, ay, wz) * CFrame.Angles(0, rad, a - math.pi / 2),
			i % 2 == 0 and C.terra or C.brickDark, Enum.Material.Brick,
			{ name = "ArchStone", wedge = true, shadow = true })
	end
	lb(0, mouthY - 2.35 * scale, mouthZ + 0.5, 8.2 * scale, 0.55, 1.7, C.concrete, Enum.Material.Concrete,
		{ name = "OvenSill", collide = true, shadow = true })
	for i = -1, 1 do
		local wx = x + (i * 1.1) * math.cos(rad) + (mouthZ - 0.5) * math.sin(rad)
		local wz = z - (i * 1.1) * math.sin(rad) + (mouthZ - 0.5) * math.cos(rad)
		P(m, Vector3.new(2.6 * scale, 0.5, 0.5), CFrame.new(wx, mouthY - 1.75 * scale, wz)
			* CFrame.Angles(0, rad + i * 0.5, math.rad(90)), Color3.fromRGB(70, 46, 30),
			Enum.Material.Wood, { name = "FireLog", shape = Enum.PartType.Cylinder, query = false })
	end
	lb(0, mouthY - 2.0 * scale, mouthZ - 0.4, 4.6 * scale, 0.35, 1.1, Color3.fromRGB(255, 110, 40),
		Enum.Material.Neon, { name = "EmberBed", query = false, noJitter = true })
	for i = -2, 2 do
		local fx = i * 0.85 * scale
		local wx = x + fx * math.cos(rad) + (mouthZ - 0.45) * math.sin(rad)
		local wz = z - fx * math.sin(rad) + (mouthZ - 0.45) * math.cos(rad)
		P(m, Vector3.new(0.85 * scale, (1.7 - math.abs(i) * 0.3) * scale, 0.85 * scale),
			CFrame.new(wx, mouthY - 0.95 * scale, wz),
			i % 2 == 0 and Color3.fromRGB(255, 150, 50) or Color3.fromRGB(255, 196, 84),
			Enum.Material.Neon, { name = "Flame", mesh = "cone", query = false, noJitter = true })
	end
	local glowAnchor = lb(0, mouthY, mouthZ + 1.2, 0.4, 0.4, 0.4, C.black, Enum.Material.SmoothPlastic,
		{ name = "FireGlowAnchor", query = false, transp = 1 })
	local li = Instance.new("PointLight"); li.Color = Color3.fromRGB(255, 150, 70)
	li.Brightness = 2.2; li.Range = 24; li.Parent = glowAnchor -- WAVE4 trim 30->24
	table.insert(fireLights, li)
	lb(2.8 * scale, 11.4, -2.2 * scale, 2.0, 3.6, 2.0, C.brick, Enum.Material.Brick, { name = "Chimney", shadow = true })
	lb(2.8 * scale, 13.4, -2.2 * scale, 2.6, 0.45, 2.6, C.concrete, Enum.Material.Concrete, { name = "ChimneyCap", shadow = true })
	for i = 1, 4 do
		local sx2 = 2.8 * scale + i * 0.55
		local wx = x + sx2 * math.cos(rad) + (-2.2 * scale) * math.sin(rad)
		local wz = z - sx2 * math.sin(rad) + (-2.2 * scale) * math.cos(rad)
		ball(m, wx, 13.9 + i * 1.05, wz, 1.1 + i * 0.45, 0.9 + i * 0.3, 1.1 + i * 0.45,
			Color3.fromRGB(226, 228, 230), Enum.Material.SmoothPlastic,
			{ name = "SmokePuff", query = false, transp = 0.45 + i * 0.09 })
	end
	lb(0, 7.85, 3.1 * scale, 11 * scale, 0.35, 1.3, C.woodDark, Enum.Material.Wood, { name = "Mantel", shadow = true })
	for i = -2, 2 do
		local jx = i * 2.1 * scale
		local wx = x + jx * math.cos(rad) + 3.1 * scale * math.sin(rad)
		local wz = z - jx * math.sin(rad) + 3.1 * scale * math.cos(rad)
		P(m, Vector3.new(0.95, 0.8, 0.8), CFrame.new(wx, 8.5, wz) * CFrame.Angles(0, 0, math.rad(90)),
			({ C.terra, C.green, C.cream, C.red, C.brass })[i + 3], Enum.Material.Slate,
			{ name = "MantelJar", shape = Enum.PartType.Cylinder, query = false })
		disc(m, wx, 9.02, wz, 0.7, 0.14, C.woodDark, Enum.Material.Wood, { name = "JarLid", query = false })
	end
	local px = 6.4 * scale
	local pwx = x + px * math.cos(rad) + 4.4 * math.sin(rad)
	local pwz = z - px * math.sin(rad) + 4.4 * math.cos(rad)
	P(m, Vector3.new(7.5, 0.22, 0.22), CFrame.new(pwx, 3.4, pwz) * CFrame.Angles(0, rad, math.rad(68)),
		C.woodLight, Enum.Material.Wood, { name = "PeelHandle", query = false, shadow = true })
	disc(m, pwx - math.sin(rad) * 0.4, 6.9, pwz - math.cos(rad) * 0.4, 2.6, 0.16, C.woodLight,
		Enum.Material.Wood, { name = "PeelHead", query = false, shadow = true })
	for row = 0, 2 do for i = 0, 3 - row do
		local lx = -8.6 * scale + i * 1.15
		local wx = x + lx * math.cos(rad) + 3.4 * math.sin(rad)
		local wz = z - lx * math.sin(rad) + 3.4 * math.cos(rad)
		P(m, Vector3.new(2.4, 0.95, 0.95), CFrame.new(wx, 0.55 + row * 0.92, wz) * CFrame.Angles(0, rad, 0),
			Color3.fromRGB(110, 78, 50), Enum.Material.Wood, { name = "Firewood", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end end
	return m
end
local BIN_ORDER = { "pepperoni", "mushroom", "pepper", "onion", "sausage", "basil", "tomato", "olive" }
local function ingredientRail(parent, x, y, z, yawDeg, count)
	local m = model(parent, "IngredientRail")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, y + ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	count = count or 8
	lb(0, -0.55, 0, count * 2.15 + 0.6, 0.35, 2.5, C.steelDark, Enum.Material.Metal, { name = "RailBase", shadow = true })
	local r = Random.new(4242)
	for i = 1, count do
		local lx = -((count - 1) * 2.15) / 2 + (i - 1) * 2.15
		local top = TOPPINGS[BIN_ORDER[((i - 1) % #BIN_ORDER) + 1]]
		lb(lx, 0, 0, 1.95, 0.95, 2.25, C.steel, Enum.Material.Metal, { name = "Bin", shadow = true })
		lb(lx, 0.52, 0, 1.75, 0.22, 2.05, top.color, Enum.Material.SmoothPlastic, { name = "BinContents", query = false })
		for _ = 1, 6 do
			local ox, oz = lx + r:NextNumber(-0.65, 0.65), r:NextNumber(-0.75, 0.75)
			local wx = x + ox * math.cos(rad) + oz * math.sin(rad)
			local wz = z - ox * math.sin(rad) + oz * math.cos(rad)
			disc(m, wx, y + 0.68, wz, r:NextNumber(0.4, 0.62), 0.12, top.color,
				Enum.Material.SmoothPlastic, { name = "BinPiece", query = false })
		end
		lb(lx, -0.1, 1.16, 1.5, 0.5, 0.06, C.cream, Enum.Material.SmoothPlastic, { name = "BinLabel", query = false })
	end
	return m
end
local function prepCounter(parent, x, z, len, yawDeg, opts)
	opts = opts or {}
	local m = model(parent, "PrepCounter")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	lb(0, 1.55, 0, len, 3.1, 4.6, opts.cabinet or Color3.fromRGB(84, 104, 92), Enum.Material.Wood,
		{ name = "CounterBody", collide = true, shadow = true })
	lb(0, 3.28, 0, len + 0.7, 0.42, 5.3, C.marble, Enum.Material.Marble, { name = "MarbleTop", collide = true, shadow = true })
	lb(0, 0.22, 2.15, len, 0.44, 0.35, C.black, Enum.Material.Rubber, { name = "ToeKick", query = false })
	local doors = math.floor(len / 4.4)
	for i = 1, doors do
		local lx = -len / 2 + (i - 0.5) * (len / doors)
		lb(lx, 1.6, 2.34, len / doors - 0.35, 2.55, 0.12, Color3.fromRGB(94, 116, 102), Enum.Material.Wood,
			{ name = "CabinetDoor", query = false })
		lb(lx + len / doors / 2 - 0.55, 2.45, 2.48, 0.14, 0.9, 0.14, C.brass, Enum.Material.Metal,
			{ name = "DoorHandle", query = false })
		lb(lx, 2.98, 2.36, len / doors - 0.35, 0.1, 0.1, C.woodDark, Enum.Material.Wood, { name = "DrawerLine", query = false })
	end
	local fx = x + (-len / 4) * math.cos(rad); local fz = z - (-len / 4) * math.sin(rad)
	speckle(m, fx, fz, len / 2.4, 3.6, 3.52, 26, { Color3.fromRGB(250, 248, 242), Color3.fromRGB(240, 234, 220) },
		Enum.Material.SmoothPlastic, math.floor(x + z), 0.3, 0.9)
	lb(len / 2 - 3.4, 3.58, -0.9, 5.6, 0.16, 3.4, C.steel, Enum.Material.Metal, { name = "DoughTray", query = false })
	for i = 0, 2 do for j = 0, 1 do
		local lx, lz = len / 2 - 5.1 + i * 1.75, -1.7 + j * 1.65
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		ball(m, wx, 3.95, wz, 1.35, 0.85, 1.35, C.dough, Enum.Material.SmoothPlastic, { name = "DoughBall", query = false, shadow = true })
	end end
	local rpx = x + (len / 5) * math.cos(rad) + 1.5 * math.sin(rad)
	local rpz = z - (len / 5) * math.sin(rad) + 1.5 * math.cos(rad)
	P(m, Vector3.new(3.4, 0.55, 0.55), CFrame.new(rpx, 3.78, rpz) * CFrame.Angles(0, rad + 0.4, math.rad(90)),
		C.woodLight, Enum.Material.Wood, { name = "RollingPin", shape = Enum.PartType.Cylinder, query = false })
	lb(-len / 2 + 2.2, 3.72, 1.4, 1.5, 0.5, 0.12, C.steel, Enum.Material.Metal, { name = "BenchScraper", query = false })
	return m
end
local function scooter(parent, x, z, yawDeg, bodyColor)
	local m = model(parent, "DeliveryScooter")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	local function wheel(lx)
		local wx = x + lx * math.cos(rad); local wz = z - lx * math.sin(rad)
		P(m, Vector3.new(0.55, 2.1, 2.1), CFrame.new(wx, 1.05, wz) * CFrame.Angles(0, rad, 0),
			C.black, Enum.Material.Rubber, { name = "ScooterWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.62, 0.9, 0.9), CFrame.new(wx, 1.05, wz) * CFrame.Angles(0, rad, 0),
			C.steel, Enum.Material.Metal, { name = "WheelHub", shape = Enum.PartType.Cylinder, query = false })
	end
	wheel(2.5); wheel(-2.5)
	lb(0, 1.15, 0, 4.6, 0.35, 1.5, C.steelDark, Enum.Material.Metal, { name = "Floorboard", shadow = true })
	local shx = x + 2.15 * math.cos(rad); local shz = z - 2.15 * math.sin(rad)
	P(m, Vector3.new(0.7, 3.1, 1.9), CFrame.new(shx, 2.7, shz) * CFrame.Angles(0, rad, math.rad(-14)),
		bodyColor or C.red, Enum.Material.SmoothPlastic, { name = "LegShield", wedge = true, shadow = true, refl = 0.25 })
	lb(-0.5, 2.15, 0, 3.6, 1.15, 1.55, bodyColor or C.red, Enum.Material.SmoothPlastic, { name = "ScooterBody", shadow = true, refl = 0.25 })
	lb(-0.7, 2.95, 0, 2.7, 0.5, 1.35, Color3.fromRGB(52, 40, 34), Enum.Material.Fabric, { name = "ScooterSeat", shadow = true })
	ball(m, x + 2.62 * math.cos(rad), 3.6, z - 2.62 * math.sin(rad), 0.75, 0.75, 0.75,
		Color3.fromRGB(255, 240, 200), Enum.Material.Glass, { name = "Headlamp", query = false, noJitter = true, refl = 0.5 })
	-- solid glossy windscreen (parked prop; no riding)
	local wsx = x + 2.35 * math.cos(rad); local wsz = z - 2.35 * math.sin(rad)
	P(m, Vector3.new(0.16, 1.7, 1.9), CFrame.new(wsx, 5.15, wsz) * CFrame.Angles(0, rad, math.rad(-16)),
		C.glass, Enum.Material.Glass, { name = "ScooterWindscreen", query = false, refl = 0.55 })
	lb(2.0, 4.35, 0, 0.28, 0.28, 2.5, C.steel, Enum.Material.Metal, { name = "Handlebar", query = false })
	for _, s in ipairs({ -1, 1 }) do
		local mx2 = x + 1.9 * math.cos(rad) + s * 1.45 * math.sin(rad)
		local mz2 = z - 1.9 * math.sin(rad) + s * 1.45 * math.cos(rad)
		P(m, Vector3.new(0.9, 0.12, 0.12), CFrame.new(mx2, 4.85, mz2) * CFrame.Angles(0, rad, math.rad(55 * s)),
			C.steelDark, Enum.Material.Metal, { name = "MirrorStalk", query = false })
		disc(m, mx2, 5.25, mz2, 0.72, 0.12, C.glass, Enum.Material.Glass, { name = "Mirror", query = false, refl = 0.6 })
	end
	lb(-3.1, 2.35, 0, 0.9, 0.25, 1.8, C.steelDark, Enum.Material.Metal, { name = "RearRack", query = false })
	lb(-3.35, 4.05, 0, 2.9, 3.1, 2.9, C.red, Enum.Material.Fabric, { name = "HotBox", collide = true, shadow = true })
	lb(-3.35, 5.68, 0, 3.05, 0.28, 3.05, Color3.fromRGB(140, 42, 34), Enum.Material.Fabric, { name = "HotBoxLid", query = false })
	sign(m, x - 3.35 * math.cos(rad) + 1.52 * math.sin(rad), 4.05, z + 3.35 * math.sin(rad) + 1.52 * math.cos(rad),
		2.2, 1.4, yawDeg + 90, "PIZZA", "HOT & FAST", C.cream, C.red)
	lb(0.6, 0.55, 0.85, 0.16, 1.1, 0.16, C.steelDark, Enum.Material.Metal, { name = "Kickstand", query = false })
	-- ROUND 6 scooter interior/livery wave: pillion pad + pegs + grab
	-- rail (passenger flag OFF default -- hot box crowds it), checker
	-- livery band, leg-shield badge, exhaust, plate, helmet on rack.
	lb(-2.05, 3.32, 0, 1.15, 0.42, 1.25, Color3.fromRGB(66, 50, 40),
		Enum.Material.Fabric, { name = "R6Pillion", shadow = true })
	for _, s2 in ipairs({ -1, 1 }) do
		lb(-1.85, 1.55, s2 * 1.0, 0.85, 0.18, 0.42, C.steelDark,
			Enum.Material.Metal, { name = "R6PassengerPeg", query = false })
		lb(-0.5, 1.78, s2 * 0.82, 3.5, 0.34, 0.1, C.cream,
			Enum.Material.SmoothPlastic, { name = "R6LiveryBand", query = false })
		for k = 0, 4 do
			lb(-1.9 + k * 0.72, 1.78, s2 * 0.89, 0.34, 0.34, 0.06,
				k % 2 == 0 and C.red or C.green, Enum.Material.SmoothPlastic,
				{ name = "R6Checker", query = false })
		end
	end
	lb(-2.62, 3.95, 0, 0.18, 0.18, 1.7, C.steel, Enum.Material.Metal,
		{ name = "R6GrabRail", query = false })
	disc(m, x + 2.55 * math.cos(rad), 3.15, z - 2.55 * math.sin(rad), 0.85, 0.14,
		C.cream, Enum.Material.SmoothPlastic, { name = "R6Badge", query = false })
	lb(-3.35, 1.55, 0, 1.7, 0.55, 0.1, C.white, Enum.Material.SmoothPlastic,
		{ name = "R6Plate", query = false })
	P(m, Vector3.new(2.0, 0.42, 0.42),
		CFrame.new(x - 1.6 * math.cos(rad) + 0.75 * math.sin(rad), 0.72,
			z + 1.6 * math.sin(rad) + 0.75 * math.cos(rad))
			* CFrame.Angles(0, rad, math.rad(90)),
		C.steel, Enum.Material.Metal,
		{ name = "R6Exhaust", shape = Enum.PartType.Cylinder, query = false })
	ball(m, x - 2.45 * math.cos(rad), 4.15, z + 2.45 * math.sin(rad), 1.05, 0.95, 1.05,
		C.red, Enum.Material.SmoothPlastic, { name = "R6Helmet", query = false, refl = 0.3 })
	return m
end
local checkGoalsRef, saveDataRef, celebrateNpcsRef

---------------------------------------------------------------- DELIVERY MINI-LOOP (round 5)
-- Drive the hub scooter to the glowing drop ring, stop inside it, get
-- paid, next drop appears. Hub-only, capped per day (persisted), pay
-- scales with the scooter upgrade. Never touches shift state: you
-- cannot enter while on a shift, and taking a shift while driving is
-- refused, so the loop cannot break a shift.
-- CrewA: spots MUST sit inside the compact hub rect
-- [-62,-62..62,78]: the old scooter-era spots were outside the
-- hedge on culled ground, unreachable on foot.
local DELIVERY_SPOTS = {
	{ x = -48, z = 68, label = "the west patio" },
	{ x = 36, z = 70, label = "the east patio" },
	{ x = -36, z = 44, label = "the patio umbrellas" },
	{ x = 30, z = 46, label = "the trophy-side path" },
	{ x = 0, z = 72, label = "the street curb" },
	{ x = -54, z = 52, label = "the west hedge" },
	{ x = -20, z = 70, label = "the south walk" },
	{ x = 54, z = 56, label = "the east hedge" },
}
local deliveryRing = nil
local function deliveryDay() return math.floor(os.time() / 86400) end
local function deliveryLeft(pd)
	if pd.data.deliveryDay ~= deliveryDay() then return CONFIG.DeliveryDailyCap end
	return math.max(0, CONFIG.DeliveryDailyCap - (pd.data.deliveriesToday or 0))
end
local function showDeliveryRing(spot)
	if not deliveryRing then
		local m = model(worldRoot, "DeliveryRing")
		local ring = disc(m, 0, 0.45, 0, 9, 0.3, Color3.fromRGB(255, 190, 70),
			Enum.Material.Neon, { name = "DeliveryRingDisc", query = false, noJitter = true })
		ring.Transparency = 0.45
		local beam = P(m, Vector3.new(26, 0.8, 0.8), CFrame.new(0, 13, 0)
			* CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 190, 70),
			Enum.Material.Neon, { name = "DeliveryBeam", shape = Enum.PartType.Cylinder,
				query = false, noJitter = true })
		beam.Transparency = 0.65
		local pin = ball(m, 0, 8.5, 0, 2.2, 2.8, 2.2, Color3.fromRGB(255, 170, 50),
			Enum.Material.Neon, { name = "DeliveryPin", query = false, noJitter = true })
		pin.Transparency = 0.25
		deliveryRing = m
	end
	for _, part in ipairs(deliveryRing:GetDescendants()) do
		if part:IsA("BasePart") and spot then
			part.CFrame = CFrame.new(spot.x, part.Position.Y, spot.z)
				* (part.CFrame - part.CFrame.Position)
		end
	end
	if deliveryRing then
		deliveryRing.Parent = spot and worldRoot or nil
	end
end
-- One shared ring model: when its owner clears/leaves, re-point it
-- at another active delivery instead of vanishing/misleading.
function CONFIG.refreshDeliveryRing(preferred)
	local pd = preferred and playerData[preferred]
	if pd and pd.deliverySpot then showDeliveryRing(pd.deliverySpot) return end
	for _, other in pairs(playerData) do
		if other.deliverySpot then showDeliveryRing(other.deliverySpot) return end
	end
	showDeliveryRing(nil)
end
-- Jan 1 2027: scooters are parked decoration, so the delivery
-- mini-loop runs ON FOOT from the DELIVERY PICKUP counter prompt.
-- Same ring/daily cap/pay (hot-box tier scales pay) as the
-- old scooter loop; pd.deliverySpot is runtime-only, state carries
-- it for the client banner + chevron trail.
local function assignDelivery(player)
	local pd = playerData[player]
	if not pd then return end
	if deliveryLeft(pd) <= 0 then
		pd.deliverySpot = nil
		CONFIG.refreshDeliveryRing()
		toast(player, "Delivery list is done for today ("
			.. CONFIG.DeliveryDailyCap .. " runs) -- shifts pay the real money.")
		if sendState then sendState(player) end
		return
	end
	local root = player.Character
		and player.Character:FindFirstChild("HumanoidRootPart")
	local ox = root and root.Position.X or 66
	local oz = root and root.Position.Z or 16
	local spot
	for _ = 1, 8 do
		spot = DELIVERY_SPOTS[math.random(#DELIVERY_SPOTS)]
		local dx, dz = spot.x - ox, spot.z - oz
		if dx * dx + dz * dz > 900 then break end -- at least 30 studs away
	end
	pd.deliverySpot = spot
	showDeliveryRing(spot)
	toast(player, "Delivery up! Walk to " .. spot.label
		.. " and stand in the gold ring. Scooters stay parked. ("
		.. deliveryLeft(pd) .. " runs left today)")
	if sendState then sendState(player) end
end
local function completeDelivery(player, pd)
	if pd.data.deliveryDay ~= deliveryDay() then
		pd.data.deliveryDay = deliveryDay()
		pd.data.deliveriesToday = 0
	end
	if (pd.data.deliveriesToday or 0) >= CONFIG.DeliveryDailyCap then
		pd.deliverySpot = nil; CONFIG.refreshDeliveryRing()
		if sendState then sendState(player) end
		return
	end
	pd.data.deliveriesToday += 1
	pd.data.deliveries = (pd.data.deliveries or 0) + 1
	local pay = CONFIG.DeliveryBasePay + (pd.data.upgrades.scooter or 0) * 6
	pd.data.coins += pay
	if checkGoalsRef then checkGoalsRef(player) end
	if saveDataRef then saveDataRef(player) end
	toast(player, string.format("Delivered hot! +%d coins (%d runs left today)",
		pay, deliveryLeft(pd)))
	if celebrateNpcsRef then celebrateNpcsRef(nil, 2, { customer = true }) end
	pd.deliverySpot = nil
	assignDelivery(player) -- next drop, or done-for-today toast at cap
end
local deliveryAcc = 0
RunService.Heartbeat:Connect(function(dt)
	deliveryAcc += dt or 0.016
	if deliveryAcc < 0.25 then return end
	deliveryAcc = 0
	for player, pd in pairs(playerData) do
		local spot = pd.deliverySpot
		if spot and not pd.station then
			local root = player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			if root then
				local dx, dz = spot.x - root.Position.X, spot.z - root.Position.Z
				if dx * dx + dz * dz <= 81 then completeDelivery(player, pd) end
			end
		end
	end
end)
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

-- register helper used by buildHub for the driveable hub scooter
local function registerScooter(m, x, z, yawDeg)
	return VEH.register(m, Vector3.new(x, 0, z), math.rad(yawDeg or 0), {
		kind = "scooter", label = "Parked delivery scooter",
		bounds = { -136, -101, 136, 101 },
		seat = Vector3.new(-0.7, 4.35, 0), seatYaw = -math.pi / 2,
		passengerSeat = Vector3.new(-2.05, 4.7, 0),
		passengerEnabled = CONFIG.Vehicle.PassengerEnabled,
		autoReturnEnabled = CONFIG.Vehicle.AutoReturnEnabled,
		autoReturnSeconds = CONFIG.Vehicle.AutoReturnSeconds,
		fwdOff = math.pi / 2, -- scooter model faces local +X
		anchor = Vector3.new(0, 3, 2.6),
		passengerAnchor = Vector3.new(-2.2, 3, 2.6),
		halfX = 1.7, halfZ = 4.8, maxF = 38, maxR = 12, accel = 30, turn = 1.25,
		wheelNames = { ScooterWheel = true, WheelHub = true },
		canEnter = function(player)
			local pd = playerData[player]
			if pd and pd.station then
				toast(player, "Finish or leave the shift first -- scooters stay parked at the hub.")
				return false
			end
			if queueIndex(player) then
				toast(player, "You are in line for a station -- leaving would lose your spot.")
				return false
			end
			return true
		end,
		onEnter = function(player, e) assignDelivery(player) end,
		onExit = function(player, e) end, -- parked: delivery is on foot, not tied to a vehicle
		onStep = nil, -- on-foot delivery polls in Heartbeat above
		extra = function(player, e)
			local pd = playerData[player]
			local spot = pd and pd.deliverySpot
			if spot then
				return { delivery = { x = spot.x, z = spot.z,
					label = spot.label, left = deliveryLeft(pd) } }
			end
			return nil
		end,
	})
end

local function shelfUnit(parent, x, z, yawDeg, seed)
	local m = model(parent, "ShelfUnit")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	for _, s in ipairs({ -4.6, 4.6 }) do
		lb(s, 4.4, 0, 0.35, 8.8, 2.6, C.steelDark, Enum.Material.Metal, { name = "ShelfUpright", collide = true, shadow = true })
	end
	local r = Random.new(seed or 9)
	local crateCols = { C.terra, C.green, C.wood, Color3.fromRGB(196, 160, 90) }
	for lvl = 0, 3 do
		local y = 0.7 + lvl * 2.45
		lb(0, y, 0, 9.6, 0.28, 2.7, C.wood, Enum.Material.Wood, { name = "ShelfBoard", shadow = true })
		local lx = -3.9
		while lx < 3.6 do
			local w = r:NextNumber(1.7, 2.6)
			local kind = r:NextInteger(1, 3)
			if kind == 1 then
				lb(lx + w / 2, y + 0.85, 0, w, 1.45, 2.2, crateCols[r:NextInteger(1, #crateCols)], Enum.Material.Wood, { name = "Crate", shadow = true })
				for _ = 1, 5 do
					local ox, oz = lx + w / 2 + r:NextNumber(-w / 3, w / 3), r:NextNumber(-0.7, 0.7)
					local wx = x + ox * math.cos(rad) + oz * math.sin(rad)
					local wz = z - ox * math.sin(rad) + oz * math.cos(rad)
					ball(m, wx, y + 1.7, wz, 0.62, 0.58, 0.62,
						({ Color3.fromRGB(196, 62, 44), Color3.fromRGB(88, 140, 66), Color3.fromRGB(232, 190, 72) })[r:NextInteger(1, 3)],
						Enum.Material.SmoothPlastic, { name = "Produce", query = false })
				end
			elseif kind == 2 then
				local wx = x + (lx + w / 2) * math.cos(rad); local wz = z - (lx + w / 2) * math.sin(rad)
				ball(m, wx, y + 0.95, wz, w, 1.7, 2.0, Color3.fromRGB(232, 222, 198), Enum.Material.Fabric, { name = "FlourSack", shadow = true })
				lb(lx + w / 2, y + 1.55, 0, w * 0.7, 0.3, 0.2, C.red, Enum.Material.Fabric, { name = "SackLabel", query = false })
			else
				for j = 0, 2 do
					local ox = lx + 0.45 + j * 0.85
					local wx = x + ox * math.cos(rad); local wz = z - ox * math.sin(rad)
					P(m, Vector3.new(1.15, 0.68, 0.68), CFrame.new(wx, y + 0.75, wz) * CFrame.Angles(0, 0, math.rad(90)),
						({ Color3.fromRGB(180, 60, 40), Color3.fromRGB(120, 140, 70), Color3.fromRGB(220, 190, 120) })[j + 1],
						Enum.Material.Glass, { name = "Jar", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
					disc(m, wx, y + 1.38, wz, 0.6, 0.14, C.brass, Enum.Material.Metal, { name = "JarLid", query = false })
				end
			end
			lx += w + 0.35
		end
	end
	return m
end

local function windowWall(parent, x, z, len, yawDeg, yBase)
	local m = model(parent, "WindowWall")
	local rad = math.rad(yawDeg or 0)
	local function lb(lx, ly, lz, sx, sy, sz, col, mat, o)
		local wx = x + lx * math.cos(rad) + lz * math.sin(rad)
		local wz = z - lx * math.sin(rad) + lz * math.cos(rad)
		return box(m, wx, yBase + ly, wz, sx, sy, sz, col, mat, yawDeg, o)
	end
	lb(0, 1.1, 0, len, 2.2, 1.1, C.brick, Enum.Material.Brick, { name = "WindowSillWall", collide = true, shadow = true })
	lb(0, 2.35, 0, len + 0.4, 0.35, 1.5, C.creamDark, Enum.Material.Concrete, { name = "SillCap", query = false })
	lb(0, 10.6, 0, len, 3.4, 1.1, C.cream, Enum.Material.Concrete, { name = "HeaderWall", collide = true, shadow = true })
	lb(0, 6.1, 0, len, 7.0, 0.18, C.glass, Enum.Material.Glass, { name = "Glass", collide = true, transp = 0.32, refl = 0.45 })
	lb(0, 8.15, 0.12, len, 0.4, 0.3, C.woodDark, Enum.Material.Wood, { name = "Transom", query = false })
	local n = math.floor(len / 7)
	for i = 0, n do
		lb(-len / 2 + i * (len / n), 6.1, 0.1, 0.45, 7.0, 0.34, C.woodDark, Enum.Material.Wood, { name = "Mullion", shadow = true })
	end
	for i = 1, n do
		lb(-len / 2 + (i - 0.5) * (len / n), 7.6, -0.55, len / n - 1.2, 0.5, 0.1,
			Color3.fromRGB(255, 214, 150), Enum.Material.Neon, { name = "WindowGlow", query = false, transp = 0.35, noJitter = true })
	end
	return m
end
local function awning(parent, x, y, z, len, yawDeg)
	local m = model(parent, "Awning")
	local rad = math.rad(yawDeg or 0)
	local stripes = math.floor(len / 3.2)
	for i = 0, stripes - 1 do
		local lx = -len / 2 + (i + 0.5) * (len / stripes)
		local wx = x + lx * math.cos(rad) + 2.6 * math.sin(rad)
		local wz = z - lx * math.sin(rad) + 2.6 * math.cos(rad)
		P(m, Vector3.new(len / stripes - 0.08, 0.22, 5.6),
			CFrame.new(wx, y, wz) * CFrame.Angles(math.rad(24), rad, 0),
			i % 2 == 0 and C.red or C.cream, Enum.Material.Fabric, { name = "AwningStripe", shadow = true })
	end
	for i = 0, stripes * 2 - 1 do
		local lx = -len / 2 + (i + 0.5) * (len / (stripes * 2))
		local wx = x + lx * math.cos(rad) + 5.05 * math.sin(rad)
		local wz = z - lx * math.sin(rad) + 5.05 * math.cos(rad)
		ball(m, wx, y - 1.55, wz, 1.55, 1.1, 0.3, i % 2 == 0 and C.red or C.cream,
			Enum.Material.Fabric, { name = "ValanceScallop", query = false })
	end
	return m
end
local function tree(parent, x, z, scale)
	-- DEEP ROUND modeled tree: root flares, tapered ridged trunk,
	-- 5 two-segment branches, 3 flattened canopy layers + fringe.
	local m = model(parent, "Tree"); scale = scale or 1
	local bark, barkHi = Color3.fromRGB(96, 68, 44), Color3.fromRGB(128, 92, 58)
	local function beam(x1,y1,z1,x2,y2,z2,thick,col,name)
		local a,b = Vector3.new(x1,y1,z1), Vector3.new(x2,y2,z2)
		P(m, Vector3.new(thick,thick,(b-a).Magnitude), CFrame.lookAt((a+b)/2,b),
			col, Enum.Material.Wood, { name = name or "Branch", query = false, shadow = false })
	end
	disc(m, x, 0.14, z, 5.6 * scale, 0.26, Color3.fromRGB(84, 62, 42), Enum.Material.Ground, { name = "Mulch", query = false })
	for i = 1, 8 do local a = i / 8 * math.pi * 2
		ball(m, x + math.cos(a) * 2.65 * scale, 0.3, z + math.sin(a) * 2.65 * scale,
			0.85 * scale, 0.5 * scale, 0.65 * scale, Color3.fromRGB(196,188,172),
			Enum.Material.Slate, { name = "MulchStone", query = false })
	end
	for i = 1, 5 do local a = i / 5 * math.pi * 2 + 0.4
		beam(x, 1.1 * scale, z, x + math.cos(a) * 2.1 * scale, 0.12, z + math.sin(a) * 2.1 * scale, 0.6 * scale, bark, "Root")
	end
	P(m, Vector3.new(3.4 * scale, 2.0 * scale, 2.0 * scale),
		CFrame.new(x, 1.7 * scale, z) * CFrame.Angles(0, 0, math.rad(90)),
		bark, Enum.Material.Wood, { name = "Trunk", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(3.6 * scale, 1.45 * scale, 1.45 * scale),
		CFrame.new(x + 0.2 * scale, 4.9 * scale, z) * CFrame.Angles(0, 0, math.rad(90)),
		barkHi, Enum.Material.Wood, { name = "TrunkMid", shape = Enum.PartType.Cylinder, query = false, shadow = false })
	P(m, Vector3.new(3.2 * scale, 1.0 * scale, 1.0 * scale),
		CFrame.new(x + 0.45 * scale, 7.8 * scale, z) * CFrame.Angles(0, 0, math.rad(90)),
		bark, Enum.Material.Wood, { name = "TrunkTop", shape = Enum.PartType.Cylinder, query = false, shadow = false })
	for i = 1, 6 do local a = i / 6 * math.pi * 2
		box(m, x + math.cos(a) * 0.92 * scale, 3.4 * scale, z + math.sin(a) * 0.92 * scale,
			0.3 * scale, 5.6 * scale, 0.3 * scale, i % 2 == 0 and barkHi or Color3.fromRGB(76,52,34),
			Enum.Material.Wood, math.deg(a), { name = "BarkRidge", query = false })
	end
	local r = Random.new(math.floor(x * 5 + z * 11))
	local tips = {}
	for i = 1, 5 do
		local a = i / 5 * math.pi * 2 + r:NextNumber(-0.3, 0.3)
		local mx, my, mz = x + 0.4 * scale + math.cos(a) * 2.3 * scale, (8.8 + (i % 2)) * scale, z + math.sin(a) * 2.3 * scale
		local tx, ty, tz = x + 0.4 * scale + math.cos(a) * 4.2 * scale, (10.8 + (i % 3) * 0.8) * scale, z + math.sin(a) * 4.2 * scale
		beam(x + 0.35 * scale, 7.4 * scale, z, mx, my, mz, 0.52 * scale, bark)
		beam(mx, my, mz, tx, ty, tz, 0.3 * scale, barkHi, "BranchTip")
		tips[i] = { tx, ty, tz }
	end
	beam(x + 0.45 * scale, 8.8 * scale, z, x + 0.75 * scale, 12.6 * scale, z, 0.34 * scale, bark, "Leader")
	local leafDark = Color3.fromRGB(44, 128, 58)
	ball(m, x + 0.4 * scale, 10.4 * scale, z, 9.8 * scale, 3.5 * scale, 9.8 * scale, leafDark, Enum.Material.Grass, { name = "CanopyUnder", query = false, shadow = true })
	ball(m, x + 0.1 * scale, 11.9 * scale, z - 0.3 * scale, 8.8 * scale, 3.9 * scale, 8.8 * scale, C.leaf, Enum.Material.Grass, { name = "CanopyMid", query = false, shadow = true })
	ball(m, x + 0.7 * scale, 13.4 * scale, z + 0.2 * scale, 6.4 * scale, 3.3 * scale, 6.4 * scale,
		Color3.fromRGB(110, 196, 92), Enum.Material.Grass, { name = "CanopyTop", query = false, shadow = true })
	for i, t in ipairs(tips) do
		ball(m, t[1], t[2] + 0.7 * scale, t[3], 3.7 * scale, 2.3 * scale, 3.7 * scale,
			i % 2 == 0 and C.leaf or Color3.fromRGB(110,196,92), Enum.Material.Grass, { name = "LeafCluster", query = false })
		ball(m, t[1] * 0.92 + x * 0.08, t[2] - 0.5 * scale, t[3] * 0.92 + z * 0.08, 2.8 * scale, 1.8 * scale, 2.8 * scale,
			leafDark, Enum.Material.Grass, { name = "LeafClusterLow", query = false })
	end
	return m
end

---------------------------------------------------------------- HUB

-- SPAWN-FIX model density: street trees/lamps/benches/planters/parked
-- car+neighbor storefronts (was flat beige plaza + empty horizon).
local function spawnDensity(hub)
	-- TEXTURE PASS: procedural surface detail readable at player distance
	for i = 0, 11 do -- grass variation patches
		box(hub, 0 - 55 + (i * 37) % 110, 0.16, 48 - 30 + (i * 23) % 60, 7 + (i % 3) * 3, 0.1, 5 + (i % 4) * 2,
			i % 2 == 0 and Color3.fromRGB(96, 148, 74) or Color3.fromRGB(74, 128, 62), Enum.Material.Grass, i * 15, { name = "GrassPatch", query = false })
	end
	for i = 0, 9 do -- concrete cracks/stains on plaza
		box(hub, 0 - 30 + (i * 17) % 60, 0.34, 48 + (i * 13) % 36, 3.5, 0.06, 0.28, Color3.fromRGB(92, 90, 86), Enum.Material.Concrete, i * 37, { name = "ConcreteCrack", query = false })
		box(hub, 0 - 26 + (i * 19) % 52, 0.33, 48 + 4 + (i * 11) % 30, 2.6, 0.06, 1.8, Color3.fromRGB(128, 124, 116), Enum.Material.Concrete, i * 21, { name = "ConcreteStain", query = false })
	end
	for r = 0, 5 do -- brick mortar courses + offset joints on facade band
		box(hub, 0, 2.2 + r * 1.35, 33.2, 64, 0.16, 0.18, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, 0, { name = "BrickMortar", query = false })
		for j = 0, 7 do box(hub, 0 - 28 + j * 8 + (r % 2) * 4, 2.85 + r * 1.35, 33.2, 0.18, 1.2, 0.18, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, 0, { name = "BrickJoint", query = false }) end
	end
	for i = 0, 7 do -- wood plank walkway boards with grain strips
		box(hub, 0 - 8.5 + (i % 2) * 17, 0.3, 48 + 6 + math.floor(i / 2) * 3.2, 6.4, 0.22, 2.9, i % 2 == 0 and Color3.fromRGB(150, 110, 72) or Color3.fromRGB(134, 96, 62), Enum.Material.WoodPlanks, 0, { name = "WalkPlank", query = false })
		box(hub, 0 - 8.5 + (i % 2) * 17, 0.43, 48 + 6 + math.floor(i / 2) * 3.2, 5.6, 0.05, 0.3, Color3.fromRGB(104, 74, 46), Enum.Material.Wood, 0, { name = "WoodGrain", query = false })
	end
	for r = 0, 3 do -- roof shingle rows on facade awning band
		box(hub, 0, 11.6 + r * 0.85, 33.2 + 1.2 - r * 0.55, 66, 0.22, 1.7, r % 2 == 0 and Color3.fromRGB(112, 72, 58) or Color3.fromRGB(96, 60, 48), Enum.Material.Slate, 0, { name = "RoofShingle", query = false })
	end
	for i = 0, 9 do -- metal panel seams (side wall / containers)
		box(hub, 0 - 45 + i * 10, 4.5, 33.2 - 6, 0.22, 9, 0.22, Color3.fromRGB(90, 96, 102), Enum.Material.Metal, 0, { name = "MetalSeam", query = false })
	end

	local g = model(hub, "SpawnDensity")
	tree(g, -30, 52, 1.05); tree(g, 30, 52, 1.05); tree(g, -52, 38, 1.2); tree(g, 52, 38, 1.2)
	local function lamp2(x, z)
		P(g, Vector3.new(10, 0.42, 0.42), CFrame.new(x, 5, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(56, 48, 44), Enum.Material.Metal, { name = "LampPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(g, x, 0.5, z, 1.6, 1, 1.6, Color3.fromRGB(140, 132, 120), Enum.Material.Concrete, 0, { name = "LampBase", collide = true })
		ball(g, x, 10.4, z, 1.6, 1.3, 1.6, Color3.fromRGB(255, 228, 170), Enum.Material.Glass, { name = "LampGlobe", query = false })
		box(g, x, 11.3, z, 2.1, 0.4, 2.1, Color3.fromRGB(56, 48, 44), Enum.Material.Metal, 0, { name = "LampCap", query = false })
	end
	lamp2(-16, 56); lamp2(16, 56); lamp2(-40, 46); lamp2(40, 46)
	local function bench2(x, z, yaw)
		for _, s in ipairs({ -2.4, 2.4 }) do box(g, x + s, 0.9, z, 0.35, 1.8, 1.9, Color3.fromRGB(56, 48, 44), Enum.Material.Metal, yaw, { name = "BenchEnd", collide = true }) end
		for i = 0, 2 do box(g, x, 1.85, z + (i - 1) * 0.55, 6, 0.22, 0.44, Color3.fromRGB(156, 112, 70), Enum.Material.WoodPlanks, yaw, { name = "BenchSeat" }) end
		for i = 0, 1 do box(g, x, 2.8 + i * 0.7, z - 0.95, 6, 0.5, 0.2, Color3.fromRGB(156, 112, 70), Enum.Material.WoodPlanks, yaw, { name = "BenchBack" }) end
	end
	bench2(-29, 57, 0); bench2(29, 57, 0) -- workb clear of stalls
	for _, px in ipairs({ -10.5, 10.5 }) do for _, pz in ipairs({ 44, 52 }) do
		box(g, px, 1.1, pz, 4.6, 2.2, 2.2, Color3.fromRGB(150, 84, 62), Enum.Material.Brick, 0, { name = "Planter", collide = true, shadow = true })
		for i = 0, 4 do ball(g, px - 1.6 + i * 0.8, 2.7, pz, 1.15, 0.95, 1.15,
			({ Color3.fromRGB(74, 138, 66), Color3.fromRGB(196, 110, 120), Color3.fromRGB(240, 210, 130) })[i % 3 + 1],
			Enum.Material.Grass, { name = "PlanterFlower", query = false }) end
	end end
	-- TASK-C declutter: TODAY/SHIFTS A-frame boards removed (TAKE A
	-- JOB tab owns shifts); modeled slice stands flank the carpet.
	for _, sx in ipairs({ -15, 15 }) do
		box(g, sx, 1.5, 54, 3.4, 3.0, 3.4, Color3.fromRGB(150, 84, 62), Enum.Material.Brick, 0,
			{ name = "SlicePlinth", collide = true, shadow = true, tex = "brick" })
		box(g, sx, 3.15, 54, 3.9, 0.3, 3.9, C.woodDark, Enum.Material.Wood, 0,
			{ name = "SlicePlinthCap", query = false, tex = "wood" })
		disc(g, sx, 3.45, 54, 3.3, 0.28, Color3.fromRGB(222, 176, 104), Enum.Material.SmoothPlastic,
			{ name = "SliceCrust", query = false })
		disc(g, sx, 3.62, 54, 2.9, 0.16, Color3.fromRGB(238, 196, 96), Enum.Material.SmoothPlastic,
			{ name = "SliceCheese", query = false })
		for k = 0, 5 do
			disc(g, sx + math.cos(k * 1.05) * 0.9, 3.76, 54 + math.sin(k * 1.05) * 0.9, 0.55, 0.12,
				Color3.fromRGB(150, 44, 38), Enum.Material.SmoothPlastic, { name = "SlicePepperoni", query = false })
			ball(g, sx + math.cos(k * 1.05 + 0.5) * 0.55, 3.82, 54 + math.sin(k * 1.05 + 0.5) * 0.55,
				0.42, 0.18, 0.42, C.green, Enum.Material.Grass, { name = "SliceBasil", query = false })
		end
		P(g, Vector3.new(0.22, 2.6, 0.22), CFrame.new(sx, 4.9, 54) * CFrame.Angles(0, 0, math.rad(90)),
			C.steel, Enum.Material.Metal, { name = "SliceStandPole", shape = Enum.PartType.Cylinder, query = false, tex = "metal" })
	end
	for i = 0, 5 do box(g, -26 + (i % 3) * 2.7, 1.1 + math.floor(i / 3) * 2.2, 40, 2.5, 2.1, 2.5,
		Color3.fromRGB(172, 134, 88), Enum.Material.WoodPlanks, i * 8, { name = "Crate", collide = i < 3, shadow = true }) end
	-- parked car right (body/cabin/wheels/lights/bumpers)
	local car = model(g, "ParkedCar")
	box(car, 40, 2.2, 70, 15, 2.6, 6.4, Color3.fromRGB(150, 64, 54), Enum.Material.Metal, 0, { name = "CarBody", collide = true, shadow = true })
	box(car, 39, 4.6, 70, 8.4, 2.6, 5.8, Color3.fromRGB(170, 205, 225), Enum.Material.Glass, 0, { name = "CarCabin", shadow = true })
	box(car, 39, 6.1, 70, 8.8, 0.5, 6.1, Color3.fromRGB(150, 64, 54), Enum.Material.Metal, 0, { name = "CarRoof", query = false })
	for _, wx in ipairs({ 34.5, 45.5 }) do for _, wz in ipairs({ 66.6, 73.4 }) do
		P(car, Vector3.new(1.1, 2.7, 2.7), CFrame.new(wx, 1.35, wz), Color3.fromRGB(36, 36, 40), Enum.Material.Rubber,
			{ name = "CarWheel", shape = Enum.PartType.Cylinder, query = false })
	end end
	for _, wz in ipairs({ 67.8, 72.2 }) do ball(car, 47.7, 2.5, wz, 0.7, 0.9, 0.9, Color3.fromRGB(255, 240, 190), Enum.Material.Glass, { name = "Headlight", query = false }) end
	-- INTERIOR-FIX: bright entry/dining/counter read at eye level
	for _, lp in ipairs({ { -28, 24 }, { 0, 24 }, { 28, 24 }, { -28, -8 }, { 28, -8 }, { 0, -34 } }) do
		hangingLamp(g, lp[1], 14.6, lp[2], 4.4, C.red, false) -- emissive only, PointLight cap 6
	end
	tableSet(g, -14, 30, 3, 901); tableSet(g, 38, 27, 3, 902)
	npc(g, -8, 27, 160, 901, { line = "Table for two, please!" })
	npc(g, 9, 25, -140, 902, { line = "Smells amazing in here." })
	npc(g, -2, -9.5, 180, 903, { apron = true, chefHat = true, shirt = Color3.fromRGB(240, 236, 226), line = "Welcome to Nonna's!" })
	-- host stand + menu at entry
	box(g, -7, 2.2, 31, 3.4, 4.4, 2.2, Color3.fromRGB(120, 84, 56), Enum.Material.Wood, 12, { name = "HostStand", collide = true, shadow = true, tex = "wood" })
	sign(g, -7, 5.6, 31.6, 4.6, 2.6, 180, "PLEASE WAIT", "to be seated", C.cream, C.red)
	-- register + display case with pizzas on counter (counter z=-4)
	box(g, -30, 4.6, -4, 3.2, 2.2, 2.6, Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0, { name = "Register", collide = true, shadow = true })
	box(g, -30, 6.1, -4.6, 2.6, 1.1, 0.3, Color3.fromRGB(170, 220, 200), Enum.Material.Glass, 0, { name = "RegisterScreen", query = false })
	for i = 0, 3 do box(g, -31.1 + i * 0.75, 5.05, -2.55, 0.55, 0.22, 0.4, C.cream, Enum.Material.SmoothPlastic, 0, { name = "RegisterKey", query = false }) end
	box(g, -14, 4.35, -4, 13, 0.5, 4.6, C.woodDark, Enum.Material.Wood, 0, { name = "DisplayCaseBase", collide = true })
	box(g, -14, 5.9, -4, 13, 2.6, 4.6, Color3.fromRGB(190, 220, 235), Enum.Material.Glass, 0, { name = "DisplayCaseGlass", transp = 0.55, query = false })
	for i = 0, 2 do
		disc(g, -18 + i * 4, 4.85, -4, 3.1, 0.22, Color3.fromRGB(222, 176, 104), Enum.Material.SmoothPlastic, { name = "DisplayPizzaCrust", query = false })
		disc(g, -18 + i * 4, 5.0, -4, 2.7, 0.14, Color3.fromRGB(238, 196, 96), Enum.Material.SmoothPlastic, { name = "DisplayPizzaCheese", query = false })
		for k = 0, 5 do disc(g, -18 + i * 4 + math.cos(k * 1.05) * 0.85, 5.12, -4 + math.sin(k * 1.05) * 0.85, 0.5, 0.1, Color3.fromRGB(150, 44, 38), Enum.Material.SmoothPlastic, { name = "DisplayPepperoni", query = false }) end
	end
	for i = 0, 5 do -- ingredient bowls on counter
		ball(g, 6 + i * 3.4, 4.15, -4, 2.2, 1.1, 2.2, C.steel, Enum.Material.Metal, { name = "IngredientBowl", query = false })
		disc(g, 6 + i * 3.4, 4.62, -4, 1.9, 0.22, ({ Color3.fromRGB(176, 52, 36), Color3.fromRGB(240, 206, 110), Color3.fromRGB(52, 110, 52), Color3.fromRGB(150, 44, 38), Color3.fromRGB(196, 172, 140), Color3.fromRGB(52, 138, 66) })[i + 1], Enum.Material.SmoothPlastic, { name = "IngredientFill", query = false })
	end
	-- oven glow mouths (north kitchen) + wall decor frames south wall
	for _, ox in ipairs({ -38, 38 }) do
		ball(g, ox, 4.6, -44, 7.5, 4.6, 1.2, Color3.fromRGB(255, 140, 60), Enum.Material.Neon, { name = "OvenGlow", query = false, noJitter = true })
		box(g, ox, 8.6, -44, 10, 1.2, 1.4, C.woodDark, Enum.Material.Wood, 0, { name = "OvenMantel", query = false })
	end
	for i, fx in ipairs({ -48, -24, 24, 48 }) do
		box(g, fx, 9.5, 32.6, 9, 6.5, 0.4, C.woodDark, Enum.Material.Wood, 0, { name = "WallArtFrame", query = false })
		box(g, fx, 9.5, 32.35, 7.8, 5.3, 0.3, ({ Color3.fromRGB(238, 196, 96), Color3.fromRGB(150, 190, 170), Color3.fromRGB(220, 150, 130), Color3.fromRGB(170, 200, 230) })[i], Enum.Material.SmoothPlastic, 0, { name = "WallArt", query = false })
		disc(g, fx, 9.5, 32.1, 3.4, 0.24, Color3.fromRGB(222, 176, 104), Enum.Material.SmoothPlastic, { name = "WallArtPizza", query = false })
	end
	-- neighbor storefronts + horizon blocks
	for _, s in ipairs({ -1, 1 }) do
		local x = s * 98
		box(g, x, 11, 26, 34, 22, 30, s < 0 and Color3.fromRGB(206, 186, 160) or Color3.fromRGB(186, 196, 200),
			Enum.Material.Brick, 0, { name = "NeighborShop", collide = true, shadow = true })
		box(g, x, 23.2, 26, 36, 2.2, 32, Color3.fromRGB(110, 82, 64), Enum.Material.Slate, 0, { name = "NeighborRoof", shadow = true })
		for i = -1, 1 do box(g, x + i * 10, 8, 41.4, 6.4, 9, 0.4, Color3.fromRGB(180, 214, 228), Enum.Material.Glass, 0, { name = "ShopWindow", query = false }) end
		P(g, Vector3.new(30, 0.5, 6), CFrame.new(x, 13.6, 43.5) * CFrame.Angles(math.rad(-18), 0, 0),
			s < 0 and Color3.fromRGB(74, 116, 66) or Color3.fromRGB(164, 52, 42), Enum.Material.Fabric, { name = "ShopAwning", shadow = true })
		sign(g, x, 18.5, 41.5, 24, 4.6, 180, s < 0 and "BAKERY" or "FLORIST", nil, Color3.fromRGB(58, 44, 36), Color3.fromRGB(250, 240, 220))
		box(g, s * 72, 17, -78, 30, 34, 26, Color3.fromRGB(196, 182, 168), Enum.Material.Concrete, 0, { name = "HorizonBlock", shadow = true })
		for r = 0, 3 do for cix = -1, 1 do box(g, s * 72 + cix * 8, 8 + r * 7, -64.7, 4, 4.6, 0.35,
			Color3.fromRGB(255, 226, 170), Enum.Material.Glass, 0, { name = "HorizonWindow", query = false }) end end
	end
end

local hubPartStart = 0
local function buildHub()
	hubPartStart = partCount
	local hub = model(world, "HubRestaurant")
	hubModel = hub
	local _dok, _derr = pcall(spawnDensity, hub); if not _dok then warn('[spawn-fix] density failed, hub continues', _derr) end
	-- DETAIL R10: ground/street/sidewalk in <=70-stud tiles. As single
	-- 280-wide slabs the client texture pass refused them (face >110),
	-- so the biggest flat surfaces in the hub were bare flat colour.
	for ix = 0, 3 do for iz = 0, 2 do
		box(hub, -105 + ix * 70, -0.55, -70 + iz * 70, 70, 1.1, 70, C.grass, Enum.Material.Grass, 0, { name = "HubGround", collide = true })
	end end
	speckle(hub, 0, 20, 260, 180, 0.06, 40, { Color3.fromRGB(110, 160, 84), Color3.fromRGB(74, 120, 60) }, Enum.Material.Grass, 31337, 0.4, 1.1)
	for ix = 0, 3 do box(hub, -105 + ix * 70, 0.02, 74, 70, 0.24, 22, C.asphalt, Enum.Material.Asphalt, 0, { name = "Street", collide = true }) end
	for x = -130, 130, 14 do
		box(hub, x, 0.18, 74, 7, 0.06, 0.7, Color3.fromRGB(232, 220, 170), Enum.Material.Concrete, 0, { name = "LaneDash", query = false })
	end
	for ix = 0, 3 do box(hub, -105 + ix * 70, 0.1, 60, 70, 0.35, 7, C.concrete, Enum.Material.Concrete, 0, { name = "Sidewalk", collide = true }) end
	for x = -136, 136, 12 do
		box(hub, x, 0.3, 60, 0.22, 0.05, 6.6, Color3.fromRGB(140, 140, 136), Enum.Material.Concrete, 0, { name = "SidewalkJoint", query = false })
	end
	box(hub, 104, 0.04, 8, 52, 0.22, 96, Color3.fromRGB(66, 68, 74), Enum.Material.Asphalt, 0, { name = "ParkingLot", collide = true })
	for i = 0, 7 do
		box(hub, 84, 0.2, -34 + i * 12, 26, 0.06, 0.55, Color3.fromRGB(230, 230, 226), Enum.Material.Concrete, 0, { name = "BayLine", query = false })
	end
	tileFloor(hub, 0, -12, 150, 92, 0.12, C.tileA, C.tileB, 4)
	brickWall(hub, 0, 7.5, -58, 152, 15, 1.6, 0, C.brick, true)
	brickWall(hub, -75, 7.5, -12, 92, 15, 1.6, 90, C.brick, true)
	brickWall(hub, 75, 7.5, -12, 92, 15, 1.6, 90, C.brick, true)
	windowWall(hub, -42, 34, 62, 180, 0)
	windowWall(hub, 42, 34, 62, 180, 0)
	-- OPEN ENTRANCE (fix: was a solid 22x15 EntranceWall + colliding
	-- DoorGlass -- nobody could get inside). Side piers + header only;
	-- 11-wide x 9.5-tall clear doorway, glass doors swung flat open
	-- against the inside wall, non-colliding.
	for _, s in ipairs({ -1, 1 }) do
		box(hub, s * 8.25, 7.5, 34, 5.5, 15, 1.6, C.cream, Enum.Material.Concrete, 0, { name = "EntrancePier", collide = true, shadow = true })
		box(hub, s * 5.65, 4.75, 34, 0.5, 9.5, 1.9, C.woodDark, Enum.Material.Wood, 0, { name = "DoorJamb", collide = true, shadow = true })
		-- swung-open glass door leaf, flat to interior wall (no collision)
		box(hub, s * 8.1, 4.4, 32.9, 4.4, 8.8, 0.3, C.glass, Enum.Material.Glass, 0, { name = "DoorGlassOpen", transp = 0.3, refl = 0.4 })
		box(hub, s * 8.1, 8.75, 32.9, 4.6, 0.35, 0.4, C.woodDark, Enum.Material.Wood, 0, { name = "DoorLeafRail", query = false })
		box(hub, s * 8.1, 0.55, 32.9, 4.6, 1.1, 0.38, C.steelDark, Enum.Material.Metal, 0, { name = "DoorKickPlate", query = false })
		box(hub, s * 6.15, 4.4, 32.65, 0.22, 2.6, 0.22, C.brass, Enum.Material.Metal, 0, { name = "DoorPull", query = false })
		-- sidelight window in each pier
		box(hub, s * 8.25, 5.6, 34.85, 3.2, 6.4, 0.25, C.glass, Enum.Material.Glass, 0, { name = "Sidelight", transp = 0.28, refl = 0.45 })
		box(hub, s * 8.25, 5.6, 34.95, 0.3, 6.4, 0.2, C.woodDark, Enum.Material.Wood, 0, { name = "SidelightMullion", query = false })
	end
	box(hub, 0, 12.25, 34, 11, 5.5, 1.6, C.cream, Enum.Material.Concrete, 0, { name = "EntranceHeader", collide = true, shadow = true })
	box(hub, 0, 9.65, 34, 11.4, 0.5, 2.0, C.woodDark, Enum.Material.Wood, 0, { name = "DoorTransom", query = false })
	box(hub, 0, 10.6, 34.2, 10.6, 1.5, 0.25, C.glass, Enum.Material.Glass, 0, { name = "TransomGlass", transp = 0.3, refl = 0.4 })
	sign(hub, 0, 12.3, 35.0, 10.5, 2.2, 180, "ENTER", "tap TAKE A JOB to start a shift", C.green, C.cream)
	-- flush threshold (steppable, never a trip lip)
	box(hub, 0, 0.14, 34, 11, 0.28, 3.2, C.steelDark, Enum.Material.Metal, 0, { name = "Threshold", collide = true, tex = "metal" })
	box(hub, 0, 0.28, 38.5, 16, 0.55, 7, C.concrete, Enum.Material.Concrete, 0, { name = "EntranceStep", collide = true, tex = "concrete" })
	box(hub, 0, 0.62, 36.8, 10, 0.12, 3.4, Color3.fromRGB(70, 52, 44), Enum.Material.Fabric, 0, { name = "DoorMat", query = false })
	sign(hub, 0, 12.6, 35.6, 34, 4.6, 180, "NONNA'S PIZZA", "WOOD FIRED - SINCE 1987", C.red, C.cream)
	awning(hub, -42, 10.4, 34.8, 60, 180); awning(hub, 42, 10.4, 34.8, 60, 180)
	box(hub, 0, 15.6, -12, 154, 1.2, 96, C.creamDark, Enum.Material.Concrete, 0, { name = "ParapetSlab", shadow = true })
	for _, s in ipairs({ -1, 1 }) do
		P(hub, Vector3.new(146, 7, 46), CFrame.new(0, 19.4, -12 + s * 22.5) * CFrame.Angles(0, s > 0 and 0 or math.pi, 0),
			C.terra, Enum.Material.Slate, { name = "RoofPlane", wedge = true, shadow = true })
	end
	box(hub, 0, 23.1, -12, 148, 0.9, 2.2, C.brickDark, Enum.Material.Slate, 0, { name = "RidgeRoll", shadow = true })
	for x = -60, 60, 24 do
		P(hub, Vector3.new(2.6, 1.5, 1.5), CFrame.new(x, 17.6, -40) * CFrame.Angles(0, 0, math.rad(90)),
			C.steel, Enum.Material.Metal, { name = "RoofVent", shape = Enum.PartType.Cylinder, query = false })
	end
	prepCounter(hub, -18, -4, 62, 0, {})
	prepCounter(hub, 44, -4, 34, 0, { cabinet = Color3.fromRGB(120, 72, 54) })
	box(hub, 0, 3.5, -4, 6, 0.4, 5.4, C.marble, Enum.Material.Marble, 0, { name = "PassGapTop", collide = true })
	for i, txt in ipairs({ "MARGHERITA 26", "PEPPERONI 30", "SUPREME 42" }) do
		sign(hub, -38 + (i - 1) * 38, 11.8, -6.5, 30, 4.2, 180, txt, i == 2 and "WOOD FIRED - 90 SECONDS" or "TOSSED TO ORDER",
			Color3.fromRGB(44, 40, 38), Color3.fromRGB(250, 240, 220))
	end
	brickOven(hub, -34, -46, 0, 1.15)
	brickOven(hub, 30, -46, 0, 0.95)
	-- Hero oven display beside the decorative hub oven at (-34,-46),
	-- only if Hero_PizzaOven (any _vN) is in ServerStorage/MuseModels;
	-- absent -> nothing built. Functional oven logic untouched.
	pcall(function()
		local cloneHeroModel, placeHeroModel = CONFIG.cloneHeroModel, CONFIG.placeHeroModel
		local hero = placeHeroModel(cloneHeroModel("Hero_PizzaOven"), hub, -52, 0.12, -46, 9, 0)
		if hero then hero.Name = "HeroPizzaOvenDisplay" end
	end)
	prepCounter(hub, -6, -30, 56, 0, {})
	ingredientRail(hub, -6, 4.35, -32.2, 0, 8)
	prepCounter(hub, 52, -30, 30, 90, {})
	shelfUnit(hub, -66, -34, 90, 21)
	shelfUnit(hub, 66, -20, -90, 33)
	box(hub, 68, 5, -44, 9, 10, 7, C.steel, Enum.Material.Metal, 0, { name = "WalkInFridge", collide = true, shadow = true })
	box(hub, 63.4, 5, -44, 0.3, 8.6, 5.6, C.steelDark, Enum.Material.Metal, 0, { name = "FridgeDoor", query = false })
	box(hub, 62.9, 5.2, -41.8, 0.22, 3.2, 0.22, C.brass, Enum.Material.Metal, 0, { name = "FridgeHandle", query = false })
	-- DETAIL R10 walk-in finish: door gasket, hinges, vent grille,
	-- thermometer dial, kick plate (was a blank steel box + slab).
	do
		for _, gy in ipairs({ 0.85, 9.15 }) do
			box(hub, 63.2, gy, -44, 0.18, 0.3, 5.9, Color3.fromRGB(40, 42, 46), Enum.Material.Rubber, 0, { name = "FridgeGasket", query = false })
		end
		for _, gz in ipairs({ -46.85, -41.15 }) do
			box(hub, 63.2, 5, gz, 0.18, 8.6, 0.3, Color3.fromRGB(40, 42, 46), Enum.Material.Rubber, 0, { name = "FridgeGasket", query = false })
		end
		for _, hy in ipairs({ 2.2, 5, 7.8 }) do
			box(hub, 63.15, hy, -46.6, 0.35, 0.9, 0.6, C.steelDark, Enum.Material.Metal, 0, { name = "FridgeHinge", query = false })
		end
		for i = 0, 4 do
			box(hub, 63.18, 8.35 - i * 0.32, -44, 0.14, 0.16, 4.6, C.steelDark, Enum.Material.Metal, 0, { name = "FridgeVent", query = false })
		end
		disc(hub, 63.1, 6.9, -42.6, 1.1, 0.16, C.cream, Enum.Material.SmoothPlastic, { name = "FridgeDial", query = false })
		box(hub, 63.0, 6.95, -42.6, 0.12, 0.75, 0.14, C.red, Enum.Material.SmoothPlastic, 0, { name = "FridgeNeedle", query = false })
		box(hub, 63.25, 0.45, -44, 0.2, 0.9, 5.8, C.steelDark, Enum.Material.Metal, 0, { name = "FridgeKick", query = false })
	end
	for i = 0, 3 do
		local z = 4 + i * 8.5
		box(hub, -70.5, 2.0, z, 3.2, 4.0, 7.4, C.red, Enum.Material.Fabric, 0, { name = "BoothBack", collide = true, shadow = true })
		box(hub, -68.2, 1.55, z, 2.2, 0.5, 7.4, Color3.fromRGB(140, 44, 36), Enum.Material.Fabric, 0, { name = "BoothSeat", collide = true })
		for k = -2, 2 do
			box(hub, -68.85, 3.1, z + k * 1.45, 0.25, 2.2, 0.5, Color3.fromRGB(120, 38, 32), Enum.Material.Fabric, 0, { name = "BoothTuft", query = false })
		end
		box(hub, -64.6, 2.7, z, 4.6, 0.3, 6.4, C.marble, Enum.Material.Marble, 0, { name = "BoothTable", collide = true, shadow = true })
		chair(hub, -60.8, z - 1.8, -90, C.wood); chair(hub, -60.8, z + 1.8, -90, C.wood)
		npc(hub, -67.6, z - 1.6, 90, 100 + i, { seated = true })
		if i % 2 == 0 then npc(hub, -60.8, z + 1.8, -90, 120 + i, { seated = true }) end
	end
	local tableSpots = { { -38, 16 }, { -18, 22 }, { 4, 16 }, { 26, 22 }, { 48, 16 }, { 62, 26 },
		{ -44, 28 }, { 14, 29 }, { 40, 29 }, { -8, 8 }, { 34, 8 }, { 58, 6 } }
	for i, s in ipairs(tableSpots) do
		tableSet(hub, s[1], s[2], i % 3 == 0 and 4 or 3, 200 + i * 7)
		if i % 2 == 1 then npc(hub, s[1] + 3.9, s[2], -90, 300 + i, { seated = true }) end
	end
	-- ROUND 2: dining rug + border (breaks checker dominance)
	for _, rcx in ipairs({ -30, 34 }) do
		box(hub, rcx, 0.3, 17, 46, 0.14, 30, Color3.fromRGB(110, 58, 52),
			Enum.Material.Fabric, 0, { name = "DiningRug", query = false })
		for _, rz in ipairs({ 2.6, 31.4 }) do
			box(hub, rcx, 0.4, rz, 46, 0.08, 1.0, Color3.fromRGB(206, 176, 120),
				Enum.Material.Fabric, 0, { name = "RugBorder", query = false })
		end
		for i = 0, 5 do for j = 0, 2 do
			box(hub, rcx - 18 + i * 7.2, 0.4, 9 + j * 8, 2.4, 0.08, 2.4,
				Color3.fromRGB(142, 84, 72), Enum.Material.Fabric, 45,
				{ name = "RugDiamond", query = false })
		end end
	end
	for x = -56, 56, 28 do for z = 8, 28, 20 do
		hangingLamp(hub, x, 14.6, z, 4.6, C.red, (x + z) % 56 == 0)
	end end
	for x = -40, 40, 40 do hangingLamp(hub, x, 14.6, -22, 4.2, C.green, x == 0) end
	for _, s in ipairs({ { -72, 30 }, { 72, 30 }, { -72, -2 }, { 72, -2 }, { -14, 31 }, { 14, 31 } }) do
		plant(hub, s[1], s[2], 1.25)
	end
	for i, z in ipairs({ 10, 20 }) do
		sign(hub, -74, 9.5, z, 9, 6, 90, i == 1 and "NAPOLI" or "FORNO", i == 1 and "EST. 1987" or "900 DEGREES", C.cream, C.red)
		-- round8: east PIZZA/VINO signs removed - trophy wall lives there
	end
	disc(hub, 0, 13.2, -57, 3.4, 0.3, C.cream, Enum.Material.SmoothPlastic, { name = "WallClock", query = false })
	npc(hub, -20, -9.5, 180, 401, { apron = true, chefHat = true, shirt = Color3.fromRGB(240, 236, 226), armPose = 0.7,
		work = "toss", line = "Marco tosses -- golden crust or it goes back!", celebrateLine = "Perfetto!" })
	npc(hub, 18, -9.5, 180, 402, { apron = true, armPose = 0.4,
		work = "sauce", line = "Sofia sauces -- ticket up, keep it moving.", celebrateLine = "Served!" })
	do -- CREW-A counter detail: tomato crate, flour sack, peel, herb pots
		box(hub, 28, 3.85, -4, 4.2, 0.7, 3.0, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "CrewTomatoCrate", collide = true, shadow = true })
		for i = 0, 5 do
			ball(hub, 26.6 + (i % 3) * 1.35, 4.45, -4.6 + math.floor(i / 3) * 1.3, 1.05, 0.95, 1.05,
				Color3.fromRGB(206, 52, 38), Enum.Material.SmoothPlastic, { name = "CrewTomato", query = false, shadow = true })
			ball(hub, 26.6 + (i % 3) * 1.35, 4.95, -4.6 + math.floor(i / 3) * 1.3, 0.4, 0.22, 0.4,
				Color3.fromRGB(52, 138, 66), Enum.Material.SmoothPlastic, { name = "CrewTomatoStem", query = false })
		end
		ball(hub, -24.5, 1.15, -9.5, 2.6, 2.3, 2.0, Color3.fromRGB(238, 226, 196), Enum.Material.Fabric,
			{ name = "CrewFlourSack", collide = true, shadow = true })
		box(hub, -24.5, 1.5, -8.42, 1.7, 0.9, 0.1, C.red, Enum.Material.Fabric, 0,
			{ name = "CrewFlourSackLabel", query = false })
		box(hub, 23.5, 2.2, -7.6, 0.28, 4.6, 0.28, C.woodDark, Enum.Material.Wood, 0,
			{ name = "CrewPeelHandle", query = false })
		disc(hub, 23.5, 5.1, -7.6, 2.5, 0.18, C.woodLight, Enum.Material.Wood,
			{ name = "CrewPeelHead", query = false, shadow = true })
		for i, hx in ipairs({ -2, 1.5 }) do
			P(hub, Vector3.new(1.3, 1.1, 1.3), CFrame.new(hx, 4.05, -4),
				Color3.fromRGB(176, 96, 62), Enum.Material.SmoothPlastic,
				{ name = "CrewHerbPot", shape = Enum.PartType.Cylinder, query = false })
			ball(hub, hx, 4.85, -4, 1.5, 0.9, 1.5, Color3.fromRGB(52, 138, 66),
				Enum.Material.Grass, { name = "CrewHerbTop", query = false })
		end
	end
	npc(hub, -30, -18, 90, 403, { apron = true, chefHat = true, shirt = Color3.fromRGB(240, 236, 226),
		armPose = 0.9, role = "staff", walk = { { -30, -18 }, { 30, -18 } }, speed = 2.8 })
	for i = 1, 4 do npc(hub, -30 + i * 1.5, 2 + i * 3.4, 180, 410 + i,
		{ role = "queue", line = ({ "Smells amazing in here.", "Pepperoni, extra crispy.",
			"How long is the wait?", "I dream about this crust." })[i],
			celebrateLine = "Finally - pizza!" }) end
	npc(hub, 0, 28, 180, 420, { role = "customer", walk = { { 0, 28 }, { 0, 8 } }, speed = 2.0,
		line = "Table for two, please.", celebrateLine = "Best seat in the house!" })
	-- WAVE 2 staff routines: server dining loop + delivery driver loop
	npc(hub, -8, 12, 90, 430, { apron = true, role = "staff", speed = 2.7,
		walk = { { -8, 12 }, { 30, 12 }, { 30, 24 }, { -20, 24 } },
		line = "More parmesan, anyone?", celebrateLine = "Hot and fresh!" })
	npc(hub, 64, 10, 0, 431, { role = "staff", speed = 3.0,
		walk = { { 64, 10 }, { 64, 28 }, { 8, 28 }, { 8, 36 } },
		line = "Scooters stay parked - shifts pay the money.", celebrateLine = "On my way!" })
	-- No physical shift board (Bobby 2027-01-01): TAKE A JOB tab is
	-- the only shift picker. Its footprint is dining space again --
	-- one table set clear of the host stand (10,29), the (14,29) and
	-- (26,22) tables, and the waiting bench at x=31.5.
	tableSet(hub, 23, 30, 3, 777)
	-- CrewA declutter: UPGRADES board removed (upgrades live in
	-- the UPGRADES tab). Footprint is a modeled display row: mini
	-- oven dome, prep crate, counter till, scooter wheel on a plinth.
	do
		local ux, uz = CONFIG.ShopPos.X, CONFIG.ShopPos.Z + 6
		box(hub, ux, 0.7, uz, 16, 1.4, 3.4, C.woodDark, Enum.Material.WoodPlanks, 0,
			{ name = "UpgradePlinth", collide = true, shadow = true, tex = "wood" })
		P(hub, Vector3.new(3.2, 2.6, 3.2), CFrame.new(ux - 5.7, 2.7, uz),
			Color3.fromRGB(176, 84, 58), Enum.Material.Brick,
			{ name = "UpgradeOvenDome", shape = Enum.PartType.Ball, collide = true, shadow = true, tex = "brick" })
		box(hub, ux - 5.7, 2.0, uz + 1.55, 1.7, 1.3, 0.3, Color3.fromRGB(40, 32, 28),
			Enum.Material.SmoothPlastic, 0, { name = "UpgradeOvenMouth", query = false })
		P(hub, Vector3.new(0.35, 1.15, 1.15),
			CFrame.new(ux - 5.7, 1.95, uz + 1.72) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 150, 60), Enum.Material.Neon,
			{ name = "UpgradeOvenGlow", shape = Enum.PartType.Cylinder, query = false })
		box(hub, ux - 1.9, 2.2, uz, 3.0, 1.7, 2.4, Color3.fromRGB(150, 106, 62),
			Enum.Material.WoodPlanks, 0, { name = "UpgradePrepCrate", collide = true, shadow = true, tex = "wood" })
		for i = 0, 4 do
			P(hub, Vector3.new(0.95, 0.95, 0.95),
				CFrame.new(ux - 2.9 + (i % 3) * 1.0, 3.35 + math.floor(i / 3) * 0.55, uz + (i % 2) * 0.7 - 0.35),
				Color3.fromRGB(216, 56, 44), Enum.Material.SmoothPlastic,
				{ name = "UpgradeTomato", shape = Enum.PartType.Ball, query = false, refl = 0.3 })
		end
		box(hub, ux + 1.9, 2.15, uz, 2.7, 1.6, 2.2, Color3.fromRGB(70, 76, 84),
			Enum.Material.Metal, 0, { name = "UpgradeTill", collide = true, shadow = true, refl = 0.3 })
		box(hub, ux + 1.9, 3.35, uz - 0.55, 2.2, 1.15, 0.25, Color3.fromRGB(150, 230, 200),
			Enum.Material.Neon, 0, { name = "UpgradeTillScreen", query = false })
		P(hub, Vector3.new(0.7, 2.7, 2.7),
			CFrame.new(ux + 5.7, 2.75, uz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(44, 44, 48), Enum.Material.Rubber,
			{ name = "UpgradeWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(hub, Vector3.new(0.85, 1.15, 1.15),
			CFrame.new(ux + 5.7, 2.75, uz) * CFrame.Angles(0, 0, math.rad(90)),
			C.red, Enum.Material.Metal,
			{ name = "UpgradeWheelHub", shape = Enum.PartType.Cylinder, query = false, refl = 0.4 })
	end
	-- Jan 1 (Bobby): vehicles are parked decoration only, no driving.
	-- Scooter built anchored as dressing; registerScooter skipped, so
	-- no drive prompt/seat; delivery mini-loop is on foot (counter prompt).
	scooter(hub, -44, 48, 25, C.red)
	scooter(hub, -52, 48, 25, C.green)
	-- CrewA declutter: DELIVERY SCOOTER board removed (parked
	-- scooters read as decoration; no riding prompt exists).
	box(hub, 0, 0.16, 48, 150, 0.32, 17, Color3.fromRGB(196, 178, 156), Enum.Material.Concrete, 0, { name = "PatioPavers", collide = true, tex = "concrete" })
	for x = -72, 72, 12 do box(hub, x, 0.35, 48, 0.25, 0.06, 16.5, Color3.fromRGB(160, 144, 122), Enum.Material.Concrete, 0, { name = "PaverJoint", query = false }) end
	for i, x in ipairs({ -58, -30, 30, 58 }) do
		tableSet(hub, x, 48, 3, 500 + i)
		P(hub, Vector3.new(9.5, 2.6, 9.5), CFrame.new(x, 8.6, 48) * CFrame.Angles(math.rad(180), 0, 0),
			i % 2 == 0 and C.green or C.red, Enum.Material.Fabric, { name = "Umbrella", mesh = "cone", shadow = true })
		P(hub, Vector3.new(6.4, 0.22, 0.22), CFrame.new(x, 5.6, 48) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "UmbrellaPole", shape = Enum.PartType.Cylinder, query = false })
	end
	-- CrewA detail: ingredient market cart in the free patio slot
	-- between the x=30/58 umbrella tables (walk line x=0 clear).
	-- Striped canopy (named CanopyStripe*), spoked wheels (CartWheel*
	-- anim-ready), crates of tomatoes/basil, cheese wheels, flour
	-- sacks. Decor query=false, cart body collide like tables.
	do
		local gx, gz = 44, 48
		box(hub, gx, 2.0, gz, 9.5, 2.6, 4.6, C.woodDark, Enum.Material.WoodPlanks, 0,
			{ name = "MarketCartBody", collide = true, shadow = true, tex = "wood" })
		box(hub, gx, 3.45, gz, 10.1, 0.3, 5.2, C.marble, Enum.Material.Marble, 0,
			{ name = "MarketCartCounter", query = false, tex = "marble" })
		for _, sx in ipairs({ -4.2, 4.2 }) do
			P(hub, Vector3.new(5.2, 0.32, 0.32),
				CFrame.new(gx + sx, 5.6, gz) * CFrame.Angles(0, 0, math.rad(90)),
				C.woodDark, Enum.Material.Wood,
				{ name = "CartCanopyPost", shape = Enum.PartType.Cylinder, query = false })
			P(hub, Vector3.new(0.55, 3.6, 3.6),
				CFrame.new(gx + sx, 1.8, gz + 2.55) * CFrame.Angles(0, 0, math.rad(90)),
				C.woodDark, Enum.Material.Wood,
				{ name = "CartWheel" .. (sx < 0 and "L" or "R"), shape = Enum.PartType.Cylinder, query = false, tex = "wood" })
			P(hub, Vector3.new(0.7, 0.9, 0.9),
				CFrame.new(gx + sx, 1.8, gz + 2.55) * CFrame.Angles(0, 0, math.rad(90)),
				C.brass, Enum.Material.Metal,
				{ name = "CartWheelHub", shape = Enum.PartType.Cylinder, query = false })
		end
		for i = 0, 7 do -- striped canopy, slight pitch toward street
			box(hub, gx - 4.9 + i * 1.4, 8.35, gz, 1.4, 0.22, 6.4,
				i % 2 == 0 and C.red or C.cream, Enum.Material.Fabric, 0,
				{ name = "CanopyStripe" .. i, query = false })
		end
		for i = 0, 7 do -- scalloped canopy valance
			ball(hub, gx - 4.9 + i * 1.4, 7.95, gz + 3.15, 1.35, 0.85, 0.3,
				i % 2 == 0 and C.cream or C.red, Enum.Material.Fabric,
				{ name = "CanopyScallop" .. i, query = false })
		end
		for ci, crate in ipairs({ { -3.1, Color3.fromRGB(216, 56, 44) },
			{ 0, C.green }, { 3.1, Color3.fromRGB(240, 196, 84) } }) do
			box(hub, gx + crate[1], 4.15, gz - 0.7, 2.7, 1.1, 2.7,
				Color3.fromRGB(156, 112, 70), Enum.Material.WoodPlanks, 0,
				{ name = "CartCrate" .. ci, query = false, tex = "wood" })
			for k = 0, 3 do
				ball(hub, gx + crate[1] - 0.65 + (k % 2) * 1.3, 4.95,
					gz - 1.35 + math.floor(k / 2) * 1.3, 1.05, 0.95, 1.05,
					crate[2], Enum.Material.SmoothPlastic,
					{ name = "CartProduce" .. ci .. "_" .. k, query = false, refl = 0.25 })
			end
		end
		for i = 1, 2 do -- cheese wheels on the counter front edge
			P(hub, Vector3.new(0.8, 2.0, 2.0),
				CFrame.new(gx - 2.2 + i * 2.6, 4.55, gz + 1.75) * CFrame.Angles(math.rad(90), 0, 0),
				Color3.fromRGB(246, 206, 96), Enum.Material.SmoothPlastic,
				{ name = "CartCheeseWheel" .. i, shape = Enum.PartType.Cylinder, query = false })
		end
		for i = 1, 2 do -- flour sacks leaning at the cart end
			ball(hub, gx + 5.6, 1.05, gz - 1.2 + i * 2.2, 2.1, 2.1, 1.7,
				Color3.fromRGB(238, 228, 204), Enum.Material.Fabric,
				{ name = "CartFlourSack" .. i, query = false })
		end
	end
	for x = -66, 66, 22 do
		if x ~= 0 then -- keep the spawn->door walk line clear
			box(hub, x, 1.0, 57.5, 9, 2.0, 2.6, C.brick, Enum.Material.Brick, 0, { name = "Planter", collide = true, shadow = true })
			for k = -2, 2 do plant(hub, x + k * 1.9, 57.5, 0.8) end
		end
	end
	P(hub, Vector3.new(17, 0.6, 0.6), CFrame.new(-86, 8.5, 56) * CFrame.Angles(0, 0, math.rad(90)),
		C.steelDark, Enum.Material.Metal, { name = "SignPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	sign(hub, -86, 15.5, 56, 17, 6.5, 180, "NONNA'S", "PIZZA - OPEN LATE", C.red, C.cream)
	disc(hub, -86, 20.6, 56, 4.6, 0.5, Color3.fromRGB(222, 176, 104), Enum.Material.SmoothPlastic, { name = "PizzaSignDisc", shadow = true })
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		disc(hub, -86 + math.cos(a) * 1.45, 20.95, 56 + math.sin(a) * 1.45, 0.85, 0.3,
			Color3.fromRGB(150, 44, 38), Enum.Material.SmoothPlastic, { name = "SignPepperoni", query = false })
	end
	tree(hub, -96, 30, 1.15); tree(hub, 96, -52, 1.25); tree(hub, -96, -52, 1.05); tree(hub, 122, 52, 1.0)
	-- WAVE 3 spawn-eye find: a lamp post sat at x=0, z=64.5, dead centre
	-- in a fresh player's face 2.5 studs from spawn. Offset the row.
	for x = -67.5, 67.5, 45 do
		P(hub, Vector3.new(13, 0.4, 0.4), CFrame.new(x, 6.5, 64.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "StreetLampPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		ball(hub, x, 13.3, 64.5, 1.15, 1.3, 1.15, Color3.fromRGB(255, 226, 170), Enum.Material.Neon, { name = "StreetLampGlobe", query = false, noJitter = true })
		disc(hub, x, 14.15, 64.5, 1.9, 0.35, C.black, Enum.Material.Metal, { name = "LampCap", query = false })
	end
	-- WAVE 3 spawn-eye detail: carpet edge checker + bollard lights so the
	-- spawn plaza foreground is not one flat beige slab
	for i = 0, 9 do
		for _, sx in ipairs({ -4.6, 4.6 }) do
			box(hub, sx, 0.16, 58 - i * 2.6, 1.1, 0.1, 1.3,
				i % 2 == 0 and C.cream or C.red, Enum.Material.Marble, 0,
				{ name = "CarpetEdgeTile", query = false })
		end
	end
	for _, bx in ipairs({ -7, 7 }) do
		for _, bz in ipairs({ 56, 46 }) do
			P(hub, Vector3.new(1.7, 0.42, 0.42), CFrame.new(bx, 0.85, bz) * CFrame.Angles(0, 0, math.rad(90)),
				C.black, Enum.Material.Metal, { name = "CarpetBollard", shape = Enum.PartType.Cylinder, collide = true })
			ball(hub, bx, 1.9, bz, 0.55, 0.55, 0.55, Color3.fromRGB(255, 226, 170),
				Enum.Material.Neon, { name = "CarpetBollardLight", query = false, noJitter = true })
		end
	end
	-- detail pass 1: mats, runner, dividers, host stand, queue rope, roof, string lights
	for x = -44, 44, 22 do
		box(hub, x, 0.3, -18, 18, 0.18, 5.5, Color3.fromRGB(52, 54, 58), Enum.Material.Rubber, 0, { name = "KitchenMat", query = false })
		for k = -3, 3 do box(hub, x + k * 2.4, 0.42, -18, 0.5, 0.06, 5.0, Color3.fromRGB(70, 72, 78), Enum.Material.Rubber, 0, { name = "MatRib", query = false }) end
		disc(hub, x + 8, 0.32, -24, 1.6, 0.14, C.steelDark, Enum.Material.Metal, { name = "FloorDrain", query = false })
	end
	box(hub, 0, 0.28, 14, 7, 0.16, 34, Color3.fromRGB(140, 52, 44), Enum.Material.Fabric, 0, { name = "DiningRunner", query = false })
	for k = -7, 7 do box(hub, 0, 0.38, 14 + k * 2.3, 6.2, 0.05, 0.5, Color3.fromRGB(190, 150, 90), Enum.Material.Fabric, 0, { name = "RunnerStripe", query = false }) end
	for _, s in ipairs({ { -28, 18 }, { 16, 18 }, { 52, 22 } }) do
		box(hub, s[1], 1.5, s[2], 10, 3.0, 1.8, C.brick, Enum.Material.Brick, 0, { name = "DividerPlanter", collide = true, shadow = true })
		for k = -2, 2 do plant(hub, s[1] + k * 2.0, s[2], 0.75) end
	end
	box(hub, 10, 2.2, 29, 3.4, 4.4, 2.2, C.woodDark, Enum.Material.Wood, -12, { name = "HostStand", collide = true, shadow = true, tex = "wood" })
	box(hub, 10, 4.55, 29, 3.8, 0.3, 2.6, C.marble, Enum.Material.Marble, -12, { name = "HostStandTop", query = false })
	sign(hub, 10, 3.2, 30.3, 3.0, 1.6, 180, "HOST", "", C.cream, C.red)
	box(hub, -12, 1.5, 30, 12, 0.5, 2.6, C.red, Enum.Material.Fabric, 0, { name = "WaitingBench", collide = true, shadow = true })
	box(hub, -12, 3.0, 31.2, 12, 2.6, 0.6, Color3.fromRGB(140, 44, 36), Enum.Material.Fabric, 0, { name = "BenchBack", shadow = true })
	for i = 1, 4 do
		local x = -30 + i * 3.4
		P(hub, Vector3.new(4.4, 0.3, 0.3), CFrame.new(x, 2.2, 6) * CFrame.Angles(0, 0, math.rad(90)),
			C.brass, Enum.Material.Metal, { name = "Stanchion", shape = Enum.PartType.Cylinder, collide = true })
		ball(hub, x, 4.55, 6, 0.62, 0.62, 0.62, C.brass, Enum.Material.Metal, { name = "StanchionBall", query = false })
		if i < 4 then
			box(hub, x + 1.7, 3.9, 6, 3.4, 0.32, 0.32, C.red, Enum.Material.Fabric, 0, { name = "QueueRope", query = false })
			box(hub, x + 1.7, 3.55, 6, 2.2, 0.28, 0.28, Color3.fromRGB(140, 44, 36), Enum.Material.Fabric, 0, { name = "QueueRopeSag", query = false })
		end
	end
	for row = 0, 5 do for _, s in ipairs({ -1, 1 }) do
		box(hub, 0, 16.6 + row * 1.12, -12 + s * (41 - row * 6.4), 147, 0.32, 1.1,
			row % 2 == 0 and Color3.fromRGB(190, 108, 72) or C.terra, Enum.Material.Slate, 0, { name = "RoofTileRow", query = false })
	end end
	for _, s in ipairs({ -1, 1 }) do
		P(hub, Vector3.new(152, 0.65, 0.65), CFrame.new(0, 15.2, -12 + s * 47.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.steelDark, Enum.Material.Metal, { name = "Gutter", shape = Enum.PartType.Cylinder, query = false })
		for _, x in ipairs({ -72, 72 }) do
			P(hub, Vector3.new(15, 0.45, 0.45), CFrame.new(x, 7.5, -12 + s * 47.5) * CFrame.Angles(0, 0, math.rad(90)),
				C.steelDark, Enum.Material.Metal, { name = "Downspout", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	brickWall(hub, -52, 20, -44, 5, 9, 5, 0, C.brick, false)
	for span = 0, 2 do
		local x0 = -60 + span * 60
		for _, x in ipairs({ x0, x0 + 60 }) do
			if x ~= 0 then -- no pole in the spawn->door walk line
				P(hub, Vector3.new(11, 0.35, 0.35), CFrame.new(x, 5.5, 55) * CFrame.Angles(0, 0, math.rad(90)),
					C.woodDark, Enum.Material.Wood, { name = "StringPole", shape = Enum.PartType.Cylinder, collide = true })
			end
		end
		for i = 0, 14 do
			local t = i / 14
			ball(hub, x0 + t * 60, 11 - math.sin(t * math.pi) * 1.7, 55, 0.42, 0.52, 0.42,
				Color3.fromRGB(255, 220, 160), Enum.Material.Neon, { name = "StringBulb", query = false, noJitter = true })
		end
	end
	-- detail pass 2: facade piers/cornice/planters, beams, backsplash, utensils
	for x = -70, 70, 14 do
		if math.abs(x) > 12 then
			box(hub, x, 6.2, 34.9, 2.2, 12.4, 1.2, C.brick, Enum.Material.Brick, 0, { name = "FacadePier", shadow = true })
			box(hub, x, 12.7, 34.9, 2.8, 0.7, 1.6, C.creamDark, Enum.Material.Concrete, 0, { name = "PierCap", query = false })
		end
	end
	box(hub, 0, 13.9, 34.8, 152, 1.1, 1.7, C.cream, Enum.Material.Concrete, 0, { name = "Cornice", shadow = true })
	box(hub, 0, 14.65, 34.8, 152, 0.45, 2.1, C.terra, Enum.Material.Slate, 0, { name = "CorniceCap", query = false })
	for x = -56, 56, 28 do
		if math.abs(x) > 10 then
			box(hub, x, 1.9, 36.2, 12, 1.3, 1.7, C.woodDark, Enum.Material.Wood, 0, { name = "WindowPlanter", collide = true, shadow = true })
			for k = -4, 4 do
				ball(hub, x + k * 1.25, 2.85, 36.2, 0.85, 0.7, 0.85,
					k % 3 == 0 and Color3.fromRGB(210, 90, 90) or C.leaf, Enum.Material.Grass, { name = "PlanterFlower", query = false })
			end
		end
	end
	sign(hub, 13.5, 6.4, 35.6, 6.5, 4.5, 180, "MENU", "SUPREME 42", Color3.fromRGB(44, 40, 38), C.cream)
	sign(hub, -13.5, 8.6, 35.6, 6.5, 2.6, 180, "OPEN", "TILL LATE", C.green, C.cream)
	for x = -63, 63, 21 do
		box(hub, x, 14.35, -12, 1.1, 0.9, 92, C.woodDark, Enum.Material.Wood, 0, { name = "CeilingBeam", shadow = true })
	end
	for ix = 0, 27 do for iy = 0, 1 do
		box(hub, -54 + ix * 4, 4.9 + iy * 2.7, -36.8, 3.8, 2.55, 0.18,
			(ix + iy) % 2 == 0 and Color3.fromRGB(84, 124, 104) or Color3.fromRGB(96, 138, 116),
			Enum.Material.Marble, 0, { name = "BacksplashTile", query = false, refl = 0.3 })
	end end
	box(hub, 0, 10.6, -36.4, 70, 0.28, 0.28, C.steel, Enum.Material.Metal, 0, { name = "UtensilRail", query = false })
	for i = 0, 9 do
		local x = -31.5 + i * 7
		P(hub, Vector3.new(2.6, 0.16, 0.16), CFrame.new(x, 9.2, -36.3) * CFrame.Angles(0, 0, math.rad(90)),
			C.steel, Enum.Material.Metal, { name = "UtensilHandle", query = false })
		if i % 3 == 0 then disc(hub, x, 7.7, -36.3, 1.15, 0.16, C.steel, Enum.Material.Metal, { name = "LadleBowl", query = false })
		elseif i % 3 == 1 then box(hub, x, 7.7, -36.3, 1.5, 1.1, 0.14, C.woodLight, Enum.Material.Wood, 0, { name = "HangingPeel", query = false })
		else box(hub, x, 7.7, -36.3, 0.9, 1.4, 0.14, C.steelDark, Enum.Material.Metal, 0, { name = "HangingSpatula", query = false }) end
	end
	P(hub, Vector3.new(2.4, 0.85, 0.85), CFrame.new(58, 1.4, -8) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "FireExtinguisher", shape = Enum.PartType.Cylinder, collide = true })
	-- DETAIL ITERATION A (entry legibility): red carpet spawn->door,
	-- chevron arrows, A-frame, lanterns, flanking planters (off-path)
	box(hub, 0, 0.34, 49, 6.5, 0.1, 26, Color3.fromRGB(150, 44, 38), Enum.Material.Fabric, 0, { name = "EntryCarpet", query = false })
	for i = 0, 4 do
		local cz = 58 - i * 5.2
		for _, s in ipairs({ -1, 1 }) do
			box(hub, s * 1.35, 0.42, cz, 3.1, 0.08, 0.85, Color3.fromRGB(255, 220, 150),
				Enum.Material.Neon, s * 38, { name = "EntryChevron", query = false, noJitter = true })
		end
	end
	for _, s in ipairs({ -1, 1 }) do
		plant(hub, s * 10.5, 38.5, 1.35)
		box(hub, s * 7.2, 8.6, 35.3, 0.9, 1.5, 0.9, C.black, Enum.Material.Metal, 0, { name = "LanternCase", query = false })
		ball(hub, s * 7.2, 8.6, 35.35, 0.62, 0.95, 0.62, Color3.fromRGB(255, 214, 150), Enum.Material.Neon, { name = "LanternGlow", query = false, noJitter = true })
	end
	-- A-frame sidewalk sign pointing in (off the walk line)
	-- TASK-C declutter: PIZZA/NOW HIRING boards removed (ENTER sign +
	-- TAKE A JOB tab already say it); tomato/basil crates instead.
	for _, sx in ipairs({ -8.5, 8.5 }) do
		box(hub, sx, 1.15, 44, 4.4, 2.3, 3.2, Color3.fromRGB(156, 112, 70), Enum.Material.WoodPlanks, sx > 0 and 6 or -6,
			{ name = "EntryCrate", collide = true, shadow = true, tex = "wood" })
		for k = 0, 5 do
			ball(hub, sx - 1.5 + (k % 3) * 1.5, 2.65, 43.3 + math.floor(k / 3) * 1.4,
				1.05, 0.95, 1.05, sx < 0 and Color3.fromRGB(196, 52, 42) or C.green,
				Enum.Material.SmoothPlastic, { name = sx < 0 and "EntryTomato" or "EntryBasil", query = false })
		end
	end
	-- DETAIL ITERATION B (dining corner): pendant over the reclaimed
	-- dining table, waiting bench, clock. (Floor arrows + ticket rail
	-- pointed at / hung over the old shift board -- removed with it.)
	hangingLamp(hub, 23, 14.6, 27, 5.2, C.green, true)
	box(hub, 31.5, 1.5, 30, 2.4, 0.5, 11, C.red, Enum.Material.Fabric, 0, { name = "WaitingBenchEast", collide = true, shadow = true })
	box(hub, 32.6, 3.0, 30, 0.6, 2.6, 11, Color3.fromRGB(140, 44, 36), Enum.Material.Fabric, 0, { name = "WaitingBenchEastBack", shadow = true })
	-- DETAIL ROUND 3 (render critique: flat roof slab, sparse dining)
	for _, dx in ipairs({ -45, 0, 45 }) do -- roof dormers with lit windows
		box(hub, dx, 20.2, 6, 9, 5.5, 7, C.cream, Enum.Material.Concrete, 0, { name = "Dormer", shadow = true })
		P(hub, Vector3.new(10, 3.2, 8.4), CFrame.new(dx, 24.2, 6), C.terra, Enum.Material.Slate, { name = "DormerRoof", wedge = true, shadow = true })
		box(hub, dx, 20.4, 9.6, 5.6, 3.8, 0.3, Color3.fromRGB(255, 214, 150), Enum.Material.Neon, 0, { name = "DormerWindow", query = false, noJitter = true })
		box(hub, dx, 20.4, 9.8, 0.3, 3.8, 0.2, C.woodDark, Enum.Material.Wood, 0, { name = "DormerMullion", query = false })
	end
	for i = 0, 26 do -- ivy climbing facade piers
		local ix = -70 + (i % 9) * 17.5 + math.sin(i * 7.3) * 1.6
		if math.abs(ix) > 13 then
			ball(hub, ix, 1.2 + (i % 5) * 1.9, 35.65, 2.2, 1.7, 0.7,
				i % 2 == 0 and C.leaf or C.leafDark, Enum.Material.Grass, { name = "FacadeIvy", query = false, shadow = true })
		end
	end
	for _, fx in ipairs({ -36, 0, 36 }) do -- ceiling fans over dining
		P(hub, Vector3.new(2.6, 0.22, 0.22), CFrame.new(fx, 13.4, 18) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "FanStem", shape = Enum.PartType.Cylinder, query = false })
		for b = 0, 4 do
			local a = b / 5 * math.pi * 2
			box(hub, fx + math.cos(a) * 2.6, 12.1, 18 + math.sin(a) * 2.6, 4.6, 0.14, 1.05,
				C.wood, Enum.Material.Wood, -math.deg(a), { name = "FanBlade", query = false, shadow = true })
		end
		ball(hub, fx, 11.8, 18, 0.8, 0.7, 0.8, Color3.fromRGB(255, 226, 170), Enum.Material.Neon, { name = "FanLight", query = false, noJitter = true })
	end
	for i, ax in ipairs({ -52, -26, 52 }) do -- framed wall art, dining south wall inside
		box(hub, ax, 8.8, 32.9, 8.4, 5.6, 0.3, C.woodDark, Enum.Material.Wood, 0, { name = "ArtFrame", query = false })
		box(hub, ax, 8.8, 32.7, 7.6, 4.8, 0.2, ({ C.red, C.green, Color3.fromRGB(210, 160, 80) })[i],
			Enum.Material.SmoothPlastic, 0, { name = "ArtCanvas", query = false })
		disc(hub, ax, 8.8, 32.55, 3.2, 0.18, Color3.fromRGB(238, 205, 140), Enum.Material.SmoothPlastic, { name = "ArtPizza", query = false })
	end
	box(hub, 20, 0.24, 24.5, 20, 0.09, 9, Color3.fromRGB(74, 116, 66), Enum.Material.Fabric, 0, { name = "DiningRugEast", query = false })
	scooter(hub, 96, 22, 90, Color3.fromRGB(210, 160, 60)); scooter(hub, 96, 4, 90, C.red)
	-- ROUND 3 dining/kitchen dressing: wainscot + chair rail, pass heat
	-- lamps, dough sheeter, proofing cabinet, gelato case, coat rack,
	-- high chairs, condiment caddies, floor inlay medallions
	for _, wx in ipairs({ -74, 74 }) do
		box(hub, wx, 2.2, 12, 0.35, 4.4, 44, Color3.fromRGB(96, 116, 104), Enum.Material.WoodPlanks, 0,
			{ name = "Wainscot", query = false, tex = "wood" })
		box(hub, wx, 4.55, 12, 0.45, 0.3, 44, C.woodDark, Enum.Material.Wood, 0,
			{ name = "ChairRail", query = false })
	end
	for i = 0, 4 do -- heat lamps over the pass gap
		local hx = -16 + i * 8
		P(hub, Vector3.new(2.2, 0.14, 0.14), CFrame.new(hx, 8.6, -4) * CFrame.Angles(0, 0, math.rad(90)),
			C.steelDark, Enum.Material.Metal, { name = "HeatLampCord", shape = Enum.PartType.Cylinder, query = false })
		P(hub, Vector3.new(1.5, 1.3, 1.3), CFrame.new(hx, 7.3, -4) * CFrame.Angles(math.rad(180), 0, 0),
			C.steel, Enum.Material.Metal, { name = "HeatLampShade", mesh = "cone", query = false, shadow = true })
		ball(hub, hx, 6.85, -4, 0.62, 0.62, 0.62, Color3.fromRGB(255, 170, 90), Enum.Material.Neon,
			{ name = "HeatLampBulb", query = false, noJitter = true })
	end
	box(hub, -58, 3.1, -24, 7, 6.2, 5, C.steel, Enum.Material.Metal, 0,
		{ name = "DoughSheeter", collide = true, shadow = true })
	P(hub, Vector3.new(5.6, 1.1, 1.1), CFrame.new(-58, 5.2, -24) * CFrame.Angles(0, 0, math.rad(90)),
		C.steelDark, Enum.Material.Metal, { name = "SheeterRoller", shape = Enum.PartType.Cylinder, query = false })
	box(hub, -58, 6.35, -24, 5.4, 0.25, 3.6, C.dough, Enum.Material.SmoothPlastic, 6,
		{ name = "SheetedDough", query = false })
	box(hub, 62, 5.5, -36, 8, 11, 6, Color3.fromRGB(210, 220, 224), Enum.Material.Metal, 0,
		{ name = "ProofingCabinet", collide = true, shadow = true })
	box(hub, 57.9, 5.5, -36, 0.25, 9.4, 4.8, C.glass, Enum.Material.Glass, 0,
		{ name = "ProofingGlass", transp = 0.35, query = false, refl = 0.45 })
	for lvl = 0, 4 do
		for k = -1, 1 do
			ball(hub, 62, 2.2 + lvl * 1.9, -36 + k * 1.7, 1.35, 0.7, 1.35, C.dough,
				Enum.Material.SmoothPlastic, { name = "ProofBall", query = false })
		end
	end
	-- gelato case by the counter (coloured tubs under glass)
	box(hub, 34, 2.4, 2, 13, 4.8, 5, C.steel, Enum.Material.Metal, 0,
		{ name = "GelatoCase", collide = true, shadow = true })
	box(hub, 34, 5.15, 2, 12.4, 0.7, 4.4, C.glass, Enum.Material.Glass, 0,
		{ name = "GelatoGlass", transp = 0.3, query = false, refl = 0.5 })
	for i, gc in ipairs({ Color3.fromRGB(240, 200, 210), Color3.fromRGB(150, 200, 150),
		Color3.fromRGB(120, 80, 50), Color3.fromRGB(250, 240, 210), Color3.fromRGB(240, 190, 90) }) do
		disc(hub, 29.6 + i * 2.2, 4.85, 2, 1.9, 0.35, gc, Enum.Material.SmoothPlastic,
			{ name = "GelatoTub", query = false })
	end
	sign(hub, 34, 7.3, 4.8, 11, 1.8, 180, "GELATO", nil, C.green, C.cream)
	-- coat rack + high chairs + condiment caddies near tables
	P(hub, Vector3.new(8.5, 0.35, 0.35), CFrame.new(-70, 4.25, 30) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "CoatRack", shape = Enum.PartType.Cylinder, collide = true })
	for i, cc in ipairs({ C.red, C.green, Color3.fromRGB(70, 90, 130) }) do
		ball(hub, -70 + (i - 2) * 0.9, 6.9, 30, 1.15, 2.4, 0.8, cc, Enum.Material.Fabric,
			{ name = "HangingCoat", query = false })
	end
	for _, hc in ipairs({ { -14, 26 }, { 44, 26 } }) do
		box(hub, hc[1], 3.1, hc[2], 2.0, 0.3, 2.0, C.woodLight, Enum.Material.Wood, 0,
			{ name = "HighChairSeat", collide = true })
		box(hub, hc[1], 3.9, hc[2] + 0.9, 2.0, 1.6, 0.25, C.woodLight, Enum.Material.Wood, 0,
			{ name = "HighChairBack", query = false })
		for _, sx in ipairs({ -0.8, 0.8 }) do
			box(hub, hc[1] + sx, 1.5, hc[2], 0.28, 3.0, 0.28, C.woodDark, Enum.Material.Wood, 0,
				{ name = "HighChairLeg", query = false })
		end
	end
	-- ROUND 3 iteration 2 (render: checker expanse + slab mats)
	for i = -4, 4 do
		box(hub, i * 7, 0.14, -11.5, 3.4, 0.06, 3.4, C.terra, Enum.Material.Marble, 45,
			{ name = "KitchenInlay", query = false })
		box(hub, i * 7, 0.15, -11.5, 1.7, 0.06, 1.7, C.cream, Enum.Material.Marble, 45,
			{ name = "KitchenInlayCore", query = false })
	end
	for i = -3, 3 do
		box(hub, i * 9, 0.42, -18, 7.6, 0.05, 0.5, C.red, Enum.Material.Fabric, 0,
			{ name = "MatStripe", query = false })
	end
	box(hub, 0, 2.2, 3.35, 62, 0.9, 0.18, C.green, Enum.Material.Marble, 0,
		{ name = "CounterTileBand", query = false })
	for _, md in ipairs({ { -30, 17 }, { 34, 17 } }) do -- rug medallion inlays
		disc(hub, md[1], 0.46, md[2], 7.5, 0.07, Color3.fromRGB(206, 176, 120), Enum.Material.Fabric,
			{ name = "RugMedallion", query = false })
		disc(hub, md[1], 0.5, md[2], 5.2, 0.07, Color3.fromRGB(140, 52, 44), Enum.Material.Fabric,
			{ name = "RugMedallionIn", query = false })
	end
	-- WAVE 2 dining depth: wall sconces, garland string lights, serving
	-- station (bus tubs/napkins) -- all off the spawn walk lines
	for _, sx in ipairs({ -73.6, 73.6 }) do for _, sz in ipairs({ 0, 14, 28 }) do
		box(hub, sx, 8.6, sz, 0.5, 1.7, 0.9, C.brass, Enum.Material.Metal, 0,
			{ name = "Sconce", query = false })
		ball(hub, sx + (sx < 0 and 0.55 or -0.55), 9.15, sz, 0.62, 0.8, 0.62,
			Color3.fromRGB(255, 220, 160), Enum.Material.Neon, { name = "SconceGlow", query = false, noJitter = true })
	end end
	for span = 0, 2 do -- garland swags across dining beams
		local gx0 = -48 + span * 48
		for i = 0, 12 do
			local t = i / 12
			ball(hub, gx0 + t * 48, 12.6 - math.sin(t * math.pi) * 1.6, 18,
				0.4, 0.5, 0.4, i % 2 == 0 and Color3.fromRGB(255, 220, 160) or C.red,
				Enum.Material.Neon, { name = "GarlandBulb", query = false, noJitter = true })
		end
	end
	box(hub, -58, 2.0, 30.5, 10, 4.0, 2.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "ServingStation", collide = true, shadow = true })
	box(hub, -58, 4.15, 30.5, 10.5, 0.3, 3.1, C.marble, Enum.Material.Marble, 0,
		{ name = "ServingTop", query = false })
	for i = 0, 2 do
		box(hub, -61.2 + i * 3.2, 4.75, 30.5, 2.5, 0.9, 2.0,
			({ C.steel, C.cream, C.red })[i + 1], Enum.Material.SmoothPlastic, 0,
			{ name = "BusTub", query = false })
	end
	sign(hub, -58, 6.6, 31.9, 8.5, 1.6, 180, "NAPKINS - PARMESAN", nil, C.green, C.cream)
	-- WAVE 2 delivery counter (east dining wall): hot shelf, boxes,
	-- helmet hooks, ticket rail, goal trophy shelf above
	box(hub, 69.5, 2.1, 16, 4.6, 4.2, 17, Color3.fromRGB(96, 116, 104), Enum.Material.Wood, 0,
		{ name = "DeliveryCounter", collide = true, shadow = true })
	box(hub, 69.5, 4.35, 16, 5.2, 0.3, 17.6, C.marble, Enum.Material.Marble, 0,
		{ name = "DeliveryTop", query = false })
	sign(hub, 66.9, 7.6, 16, 13, 2.2, -90, "DELIVERY PICKUP", "hold E - walk it over, scooters stay parked", C.red, C.cream)
	local deliveryAnchor = box(hub, 65.8, 3.2, 16, 0.6, 0.6, 0.6, C.cream,
		Enum.Material.SmoothPlastic, 0, { name = "DeliveryPromptAnchor", query = false, transp = 1 })
	addPrompt(deliveryAnchor, "Take Delivery", "Delivery pickup - walk it to the gold ring", function(player)
		local pd = playerData[player]
		if not pd then return end
		if pd.station then
			if toast then toast(player, "Finish or leave the shift first -- deliveries are on foot from the hub.") end
			return
		end
		if queueIndex(player) then
			if toast then toast(player, "You are in line for a station -- leaving would lose your spot.") end
			return
		end
		assignDelivery(player)
	end)
	for lvl = 0, 1 do -- hot shelf tiers with boxed pizzas + heat glow
		box(hub, 71.6, 5.6 + lvl * 2.3, 16, 2.2, 0.24, 15, C.steel, Enum.Material.Metal, 0,
			{ name = "HotShelf", query = false })
		for i = 0, 3 do
			box(hub, 71.6, 6.15 + lvl * 2.3, 10.6 + i * 3.6, 1.9, 0.85, 3.1,
				Color3.fromRGB(206, 176, 138), Enum.Material.SmoothPlastic, (i % 2) * 6 - 3,
				{ name = "HotBoxPizza", query = false, shadow = true })
		end
		for i = 0, 3 do
			ball(hub, 70.6, 7.15 + lvl * 2.3, 10.6 + i * 3.6, 0.5, 0.5, 0.5,
				Color3.fromRGB(255, 170, 90), Enum.Material.Neon,
				{ name = "HotShelfGlow", query = false, noJitter = true })
		end
	end
	for i = 0, 2 do -- helmets on hooks by the counter
		ball(hub, 73.2, 5.4, 25.5 + i * 2.6, 1.35, 1.15, 1.35,
			({ C.red, C.green, Color3.fromRGB(70, 90, 130) })[i + 1],
			Enum.Material.SmoothPlastic, { name = "Helmet", query = false, shadow = true })
	end
	box(hub, 67.2, 9.6, 16, 0.4, 0.3, 15, C.steelDark, Enum.Material.Metal, 0,
		{ name = "DeliveryTicketRail", query = false })
	for i = 0, 5 do
		box(hub, 67.0, 8.85, 10.2 + i * 2.3, 0.1, 1.25, 1.6, C.cream,
			Enum.Material.SmoothPlastic, (i % 3 - 1) * 5, { name = "DeliveryTicket", query = false })
	end
	-- ROUND 8 TROPHY WALL (east wall over delivery counter): back
	-- panel + header + 10 cups/plaques rewritten from the viewer's
	-- save by updateTrophyHall (hold E at lectern). Gold cup + DONE
	-- text = earned; dim cup + progress = open (never colour-only).
	-- Shared display: last viewer wins; TROPHIES panel is personal.
	box(hub, 73.9, 13.4, 16, 0.4, 7.6, 20.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "R8TrophyBack", query = false })
	box(hub, 73.65, 17.35, 16, 0.5, 0.4, 20.9, C.brass, Enum.Material.Metal, 0,
		{ name = "R8TrophyTrim", query = false })
	box(hub, 73.65, 9.5, 16, 0.5, 0.4, 20.9, C.brass, Enum.Material.Metal, 0,
		{ name = "R8TrophyTrim", query = false })
	trophyHeader = sign(hub, 73.2, 16.0, 16, 15, 2.0, -90, "TROPHY HALL",
		"hold E at the lectern - gold cup + DONE = earned",
		Color3.fromRGB(74, 52, 40), C.cream)
	box(hub, 72.8, 11.3, 16, 2.4, 0.28, 19, C.woodDark, Enum.Material.Wood, 0,
		{ name = "GoalShelf", query = false })
	-- round8 render iteration: brass shelf lip + warm glow strip so
	-- the wall reads at dining distance (no PointLights)
	box(hub, 71.55, 11.3, 16, 0.22, 0.5, 19, C.brass, Enum.Material.Metal, 0,
		{ name = "R8TrophyShelfLip", query = false })
	box(hub, 72.8, 10.95, 16, 1.8, 0.16, 18.4, Color3.fromRGB(255, 214, 150),
		Enum.Material.Neon, 0, { name = "R8TrophyGlowStrip", query = false, noJitter = true, transp = 0.25 })
	for _, gz in ipairs({ 6.2, 25.8 }) do
		ball(hub, 72.9, 16.0, gz, 0.85, 1.05, 0.85, Color3.fromRGB(255, 224, 168),
			Enum.Material.Neon, { name = "R8TrophySconceGlow", query = false, noJitter = true })
	end
	for i, g in ipairs(GOALS) do
		local gz = 8.4 + (i - 1) * 1.72
		trophyCups[i] = P(hub, Vector3.new(1.05, 1.05, 1.05), CFrame.new(72.8, 12.05, gz),
			Color3.fromRGB(120, 124, 132), Enum.Material.Metal,
			{ name = "R8TrophyCup", mesh = "cone", query = false, refl = 0.15, transp = 0.35 })
		local plaque = box(hub, 72.35, 13.55, gz, 0.18, 1.5, 1.6,
			Color3.fromRGB(74, 52, 40), Enum.Material.Wood, 0,
			{ name = "R8TrophyPlaque", query = false })
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Left; gui.CanvasSize = Vector2.new(160, 150)
		gui.Parent = plaque
		local tl = Instance.new("TextLabel")
		tl.Size = UDim2.fromScale(1, 1); tl.BackgroundTransparency = 1
		tl.TextColor3 = C.cream; tl.Font = Enum.Font.GothamBold
		tl.TextSize = 30; tl.TextWrapped = true
		tl.Text = ACH_SHAPES[(i - 1) % #ACH_SHAPES + 1] .. " " .. g.id .. "\n0/" .. g.need
		tl.Parent = gui
		trophyPlaques[i] = tl
	end
	-- lectern south of delivery counter (staff x64 lane stays clear)
	box(hub, 67.5, 1.6, 27.5, 1.7, 3.2, 1.7, C.woodDark, Enum.Material.Wood, 0,
		{ name = "R8TrophyLectern", collide = true, shadow = true })
	box(hub, 67.5, 3.45, 27.5, 2.3, 0.35, 2.3, C.marble, Enum.Material.Marble, 0,
		{ name = "R8TrophyLecternTop", query = false })
	local lecternSign = sign(hub, 67.5, 5.6, 27.5, 6.5, 1.7, -90, "YOUR TROPHIES",
		"hold E - click for panel", Color3.fromRGB(74, 52, 40), C.cream)
	addClick(lecternSign, function(player)
		R.OpenPanel:FireClient(player, "trophies")
		if toast then toast(player, "Trophy Hall panel open - hold E at the lectern to put your cups on the wall.") end
	end)
	local trophyAnchor = box(hub, 65.8, 3.2, 27.5, 0.6, 0.6, 0.6, C.cream,
		Enum.Material.SmoothPlastic, 0, { name = "R8TrophyPromptAnchor", query = false, transp = 1 })
	addPrompt(trophyAnchor, "View Trophies", "Trophy Wall - hold E", function(player)
		if updateTrophyHall then updateTrophyHall(player) end
	end)
	-- WAVE 2 staff room (NE kitchen corner, enterable): partition walls
	-- with a real doorway gap in the south wall (x 55..59), lockers,
	-- bench, break table, microwave counter, clock, coat hooks.
	-- Walk-in fridge (68,-44) ends up inside; proofing cabinet stays out.
	box(hub, 54, 5, -49, 0.7, 10, 18, C.cream, Enum.Material.Concrete, 0,
		{ name = "StaffWallW", collide = true, shadow = true })
	box(hub, 66, 5, -40, 18, 10, 0.7, C.cream, Enum.Material.Concrete, 0,
		{ name = "StaffWallS", collide = true, shadow = true })
	box(hub, 57, 8.6, -40, 4.4, 2.8, 0.7, C.cream, Enum.Material.Concrete, 0,
		{ name = "StaffDoorHeader", collide = true })
	sign(hub, 57, 6.9, -39.4, 5.2, 1.5, 180, "STAFF ROOM", nil, C.green, C.cream)
	box(hub, 64, 0.32, -49, 19, 0.12, 17, Color3.fromRGB(96, 116, 104), Enum.Material.Fabric, 0,
		{ name = "StaffRug", query = false })
	for i = 0, 4 do -- lockers along north wall
		box(hub, 57.5 + i * 2.7, 4.1, -56.2, 2.4, 8.2, 1.7,
			({ C.green, Color3.fromRGB(70, 90, 130), C.red, C.steel, C.terra })[i + 1],
			Enum.Material.Metal, 0, { name = "Locker", collide = true, shadow = true })
		box(hub, 57.5 + i * 2.7, 6.9, -55.25, 1.7, 0.16, 0.1, C.steelDark,
			Enum.Material.Metal, 0, { name = "LockerVent", query = false })
		ball(hub, 58.4 + i * 2.7, 4.3, -55.25, 0.32, 0.32, 0.32, C.brass,
			Enum.Material.Metal, { name = "LockerKnob", query = false })
	end
	box(hub, 62, 1.5, -53.2, 13, 0.5, 2.2, C.wood, Enum.Material.Wood, 0,
		{ name = "StaffBench", collide = true, shadow = true })
	disc(hub, 63, 2.75, -46.5, 6.2, 0.3, C.woodLight, Enum.Material.Wood,
		{ name = "BreakTable", collide = true, shadow = true })
	P(hub, Vector3.new(2.6, 0.5, 0.5), CFrame.new(63, 1.3, -46.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.steelDark, Enum.Material.Metal, { name = "BreakTableLeg", shape = Enum.PartType.Cylinder, query = false })
	chair(hub, 63, -42.6, 180, C.wood) -- west chair removed: sealed the staff-room lane
	box(hub, 55.4, 2.1, -49, 2.6, 4.2, 9, C.steel, Enum.Material.Metal, 0,
		{ name = "StaffCounter", collide = true, shadow = true })
	box(hub, 55.4, 4.85, -49, 2.2, 1.5, 3.4, C.black, Enum.Material.Metal, 0,
		{ name = "Microwave", query = false })
	box(hub, 56.6, 4.85, -49, 0.12, 1.15, 2.4, Color3.fromRGB(255, 214, 150),
		Enum.Material.Glass, 0, { name = "MicrowaveWindow", query = false, refl = 0.4 })
	disc(hub, 63, 9.8, -57.2, 3.0, 0.28, C.cream, Enum.Material.SmoothPlastic,
		{ name = "StaffClock", query = false })
	for i = 0, 2 do
		ball(hub, 54.7, 6.4, -46 + i * 2.2, 1.0, 2.1, 0.75,
			({ C.red, C.green, Color3.fromRGB(70, 90, 130) })[i + 1],
			Enum.Material.Fabric, { name = "StaffCoat", query = false })
	end
	npc(hub, 66.5, -49.5, -90, 440, { apron = true, role = "staff",
		line = "Break's over in five.", celebrateLine = "Back to the ovens!" })

	-- WAVE 5 final detail (eye critique: flat beige plaza flanks + blank
	-- red sign slab from spawn): topiary balls framing the carpet, paver
	-- diamond inlays on the plaza, pizza medallions on the sign corners.
	-- All non-collidable decor (LodDecor via query=false), off the walk lane.
	for _, sx in ipairs({ -9.5, 9.5 }) do
		for _, zz in ipairs({ 44, 52, 60 }) do
			box(hub, sx, 0.9, zz, 1.7, 1.8, 1.7, C.terracotta or Color3.fromRGB(168, 92, 62),
				Enum.Material.Brick, 0, { name = "TopiaryPot", query = false })
			ball(hub, sx, 3.1, zz, 2.5, 2.7, 2.5, Color3.fromRGB(62, 128, 66),
				Enum.Material.Grass, { name = "HedgeBlob", query = false })
			ball(hub, sx, 4.35, zz, 1.5, 1.4, 1.5, Color3.fromRGB(82, 150, 78),
				Enum.Material.Grass, { name = "HedgeBlob", query = false })
		end
	end
	for _, sx in ipairs({ -20, -14, 14, 20 }) do
		for _, zz in ipairs({ 42, 50, 58 }) do
			box(hub, sx, 0.16, zz, 2.6, 0.1, 2.6,
				(sx + zz) % 12 == 0 and Color3.fromRGB(140, 52, 44) or Color3.fromRGB(96, 128, 96),
				Enum.Material.Slate, 45, { name = "PaverDiamond", query = false })
		end
	end
	for _, sx in ipairs({ -15.2, 15.2 }) do
		P(hub, Vector3.new(0.3, 3.1, 3.1),
			CFrame.new(sx, 12.6, 36.05) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(232, 196, 140), Enum.Material.SmoothPlastic,
			{ name = "SignMedallion", query = false, shape = Enum.PartType.Cylinder })
		for _, off in ipairs({ { -0.7, 0.6 }, { 0.75, 0.35 }, { 0, -0.8 } }) do
			P(hub, Vector3.new(0.22, 0.85, 0.85),
				CFrame.new(sx + off[1], 12.6 + off[2], 36.25) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(168, 52, 40), Enum.Material.SmoothPlastic,
				{ name = "SignMedallionPep", query = false, shape = Enum.PartType.Cylinder })
		end
	end
	-- ROUND 5 detail iter 1 (render critique: dining checker harsh,
	-- tables sparse, customers static): table settings on every table,
	-- counter pastry dome + cup stacks, window banquette cushions,
	-- sconce glow discs (no new PointLights), photo wall, queue decals,
	-- two more animated customers (phone at host stand, kid waving).
	for _, s in ipairs(tableSpots) do
		for k = 0, 2 do
			local a = k * 2.1 + s[1] * 0.01
			disc(hub, s[1] + math.cos(a) * 1.7, 3.08, s[2] + math.sin(a) * 1.7,
				1.15, 0.1, Color3.fromRGB(246, 244, 238), Enum.Material.SmoothPlastic,
				{ name = "R5Plate", query = false })
			box(hub, s[1] + math.cos(a) * 2.35, 3.1, s[2] + math.sin(a) * 2.35,
				0.16, 0.08, 0.85, C.steel, Enum.Material.Metal, -math.deg(a),
				{ name = "R5Cutlery", query = false })
		end
		disc(hub, s[1], 3.12, s[2], 2.3, 0.16, Color3.fromRGB(232, 196, 140),
			Enum.Material.SmoothPlastic, { name = "R5TablePizza", query = false })
		for k = 0, 4 do
			local a = k * 1.26 + s[2] * 0.02
			disc(hub, s[1] + math.cos(a) * 0.65, 3.24, s[2] + math.sin(a) * 0.65,
				0.42, 0.1, Color3.fromRGB(150, 44, 38), Enum.Material.SmoothPlastic,
				{ name = "R5TablePep", query = false })
		end
		P(hub, Vector3.new(1.15, 0.5, 0.5), CFrame.new(s[1] + 1.1, 3.65, s[2] - 1.0)
			* CFrame.Angles(0, 0, math.rad(90)), C.red, Enum.Material.Glass,
			{ name = "R5Shaker", shape = Enum.PartType.Cylinder, query = false })
	end
	-- pastry dome + cannoli tray on the counter pass
	ball(hub, 6, 4.6, -4, 4.6, 2.6, 4.6, C.glass, Enum.Material.Glass,
		{ name = "R5PastryDome", query = false, refl = 0.5 })
	for i = 0, 5 do
		local a = i * 1.05
		P(hub, Vector3.new(1.5, 0.55, 0.55),
			CFrame.new(6 + math.cos(a) * 1.25, 3.95, -4 + math.sin(a) * 1.25)
				* CFrame.Angles(0, -a, math.rad(90)),
			Color3.fromRGB(214, 170, 110), Enum.Material.SmoothPlastic,
			{ name = "R5Cannoli", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 3 do
		P(hub, Vector3.new(1.15, 0.85, 0.85), CFrame.new(-14 + i * 0.15, 4.15 + i * 0.62, -4)
			* CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 244, 238),
			Enum.Material.SmoothPlastic, { name = "R5CupStack",
				shape = Enum.PartType.Cylinder, query = false })
	end
	-- banquette cushions along front windows + sconces
	for i = 0, 5 do
		local bx = -55 + i * 22
		if math.abs(bx) > 12 then
			box(hub, bx, 2.0, 31.8, 13, 1.5, 2.6, C.green, Enum.Material.Fabric, 0,
				{ name = "R5Banquette", collide = true, shadow = true })
			for k = 0, 3 do
				box(hub, bx - 4.5 + k * 3, 3.05, 31.9, 2.6, 0.65, 2.2,
					k % 2 == 0 and Color3.fromRGB(96, 138, 86) or C.terra,
					Enum.Material.Fabric, (k - 1.5) * 4,
					{ name = "R5BanquetteCushion", query = false })
			end
		end
	end
	for _, sx in ipairs({ -63, -35, 35, 63 }) do
		box(hub, sx, 9.6, 33.6, 0.5, 2.6, 0.5, C.brass, Enum.Material.Metal, 0,
			{ name = "R5SconceArm", query = false })
		ball(hub, sx, 11.2, 33.4, 1.05, 1.25, 1.05, Color3.fromRGB(255, 224, 168),
			Enum.Material.Neon, { name = "R5SconceGlow", query = false, noJitter = true })
	end
	-- photo wall (framed prints, dining west wall)
	for i = 0, 3 do
		box(hub, -74.2, 9.2 - (i % 2) * 3.4, -6 + math.floor(i / 2) * 9,
			0.3, 2.9, 3.8, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R5PhotoFrame", query = false })
		box(hub, -74.0, 9.2 - (i % 2) * 3.4, -6 + math.floor(i / 2) * 9,
			0.16, 2.4, 3.3, ({ C.terra, C.green, C.cream, C.red })[i + 1],
			Enum.Material.SmoothPlastic, 0, { name = "R5Photo", query = false })
	end
	npc(hub, 14.5, 33, 180, 450, { role = "customer", armPose = 1.15,
		line = "Table for four? We're outside by the parked scooters.",
		celebrateLine = "Grazie!" })
	npc(hub, -22, 26, 90, 451, { role = "customer",
		walk = { { -22, 26 }, { -22, 10 }, { 8, 10 }, { 8, 26 } }, speed = 2.2,
		line = "Is the gelato case open?", celebrateLine = "Mint chip!" })
	-- ROUND 5 detail iter 2 (render critique: checker still harsh at
	-- eye level, roof/grass read flat in iso, scooter bay unmarked):
	-- soft rug discs under table clusters, pendant glow pools (neon,
	-- no new PointLights), crosswalk at street curb, painted scooter
	-- bay + cone, grass tufts/flowers along patio edge. All LOD decor.
	for i, s in ipairs(tableSpots) do
		if i % 2 == 1 then
			disc(hub, s[1], 0.14, s[2], 7.5, 0.12,
				i % 4 == 1 and Color3.fromRGB(150, 62, 52) or Color3.fromRGB(84, 104, 78),
				Enum.Material.Fabric, { name = "R5RugDisc", query = false })
			disc(hub, s[1], 0.2, s[2], 6.2, 0.1, Color3.fromRGB(226, 208, 182),
				Enum.Material.Fabric, { name = "R5RugInner", query = false })
		end
		disc(hub, s[1], 8.6, s[2], 2.6, 0.16, Color3.fromRGB(255, 214, 150),
			Enum.Material.Neon, { name = "R5PendantGlow", query = false, noJitter = true, transp = 0.35 })
	end
	for k = 0, 5 do -- crosswalk stripes at street curb delivery spot
		box(hub, -7.5 + k * 3, 0.16, 84, 1.8, 0.1, 7, C.white,
			Enum.Material.SmoothPlastic, 0, { name = "R5Crosswalk", query = false })
	end
	for _, lx in ipairs({ -49.5, -38.5 }) do -- scooter bay lines
		box(hub, lx, 0.16, 48, 0.45, 0.1, 13, Color3.fromRGB(240, 196, 72),
			Enum.Material.SmoothPlastic, 0, { name = "R5ScooterBay", query = false })
	end
	box(hub, -44, 0.16, 54.8, 11.4, 0.1, 0.45, Color3.fromRGB(240, 196, 72),
		Enum.Material.SmoothPlastic, 0, { name = "R5ScooterBay", query = false })
	for k = 1, 26 do -- patio-edge grass tufts + flowers (deterministic)
		local gx = -120 + k * 9.3
		local gz = 62 + math.sin(k * 2.7) * 4
		ball(hub, gx, 0.55, gz, 1.5, 1.1, 1.5,
			k % 2 == 0 and C.leaf or C.leafDark, Enum.Material.Grass,
			{ name = "GrassTuft", query = false })
		if k % 3 == 0 then
			ball(hub, gx + 0.7, 1.05, gz + 0.4, 0.42, 0.42, 0.42,
				Color3.fromRGB(232, 150, 170), Enum.Material.SmoothPlastic,
				{ name = "Flower", query = false })
		end
	end
	-- ROUND 6 detail wave 3 (NPC/verb): delivery driver waiting by the
	-- scooter bay with a line about the passenger flag, pass bell +
	-- ticket spike on the hub counter (verb read at eye level).
	npc(hub, -38, 42, 160, 460, { role = "customer", armPose = 0.7,
		line = "Scooters are parked decoration now - no riding.",
		celebrateLine = "Hot and fast!" })
	disc(hub, 12, 4.05, -4, 1.2, 0.38, C.brass, Enum.Material.Metal,
		{ name = "R6HubPassBell", query = false, refl = 0.4 })
	for i = 0, 2 do
		box(hub, 15.5, 4.0 + i * 0.3, -4, 1.7, 0.1, 2.3, C.cream,
			Enum.Material.SmoothPlastic, i * 11 - 9, { name = "R6HubTicket", query = false })
	end
	-- ROUND 6 detail wave 1 (spawn render: plaza flat beige, scattered
	-- tiles read as debris, topiary balls plain): carpet-edge brass
	-- studs, plaza inlay rings, topiary trunk wraps + flower collars,
	-- menu A-frame feet/chain, seasonal festival bunting ONLY when the
	-- seasonal flag is on at boot (framework proof, default off).
	for i = 0, 9 do
		for _, sx in ipairs({ -4.6, 4.6 }) do
			disc(hub, sx, 0.22, 60 - i * 2.6, 0.55, 0.12, C.brass,
				Enum.Material.Metal, { name = "R6CarpetStud", query = false })
		end
	end
	for _, ring in ipairs({ { -26, 58, 9 }, { 26, 58, 9 }, { -26, 40, 7 }, { 26, 40, 7 } }) do
		for k = 0, 7 do
			local a = k / 8 * math.pi * 2
			box(hub, ring[1] + math.cos(a) * ring[3], 0.15, ring[2] + math.sin(a) * ring[3],
				1.5, 0.09, 0.55, k % 2 == 0 and C.terra or C.green,
				Enum.Material.Slate, -math.deg(a), { name = "R6PlazaInlay", query = false })
		end
	end
	-- ROUND 7 detail wave 1 (spawn/entry): muted-gold carpet studs
	-- already read; add entry lantern posts with warm glow discs
	-- (no PointLights), menu-stand candle jars, welcome mat border.
	for _, lx in ipairs({ -9, 9 }) do
		box(hub, lx, 3.4, 52, 0.5, 6.8, 0.5, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R7LanternPost", collide = true, shadow = true })
		box(hub, lx, 7.15, 52, 1.5, 1.7, 1.5, Color3.fromRGB(58, 40, 34),
			Enum.Material.Metal, 0, { name = "R7LanternBox", shadow = true })
		disc(hub, lx, 7.15, 51.15, 1.05, 0.14, Color3.fromRGB(240, 206, 150),
			Enum.Material.Neon, { name = "R7LanternGlow", query = false, noJitter = true, transp = 0.15 })
		ball(hub, lx, 8.35, 52, 0.62, 0.62, 0.62, C.brass, Enum.Material.Metal,
			{ name = "R7LanternFinial", query = false })
	end
	for i = 0, 3 do
		disc(hub, -6 + i * 4, 0.3, 44, 1.1, 0.16, C.brass, Enum.Material.Metal,
			{ name = "R7MatStud", query = false })
	end
	-- ROUND 7 detail wave 2 (interior/verb read): dining wall trim
	-- rail + pass heat-lamp glow discs over hub counter (no lights),
	-- ticket-rail clips. Non-collidable, off walk lanes.
	box(hub, 0, 9.6, -57.1, 90, 0.4, 0.35, C.brass, Enum.Material.Metal, 0,
		{ name = "R7WallTrimRail", query = false })
	for i = 0, 5 do
		disc(hub, -15 + i * 6, 6.4, -4, 1.7, 0.16, Color3.fromRGB(240, 196, 140),
			Enum.Material.Neon, { name = "R7PassGlow", query = false, noJitter = true, transp = 0.3 })
		box(hub, -15 + i * 6, 7.3, -4, 0.22, 1.7, 0.22, C.steelDark,
			Enum.Material.Metal, 0, { name = "R7PassLampStem", query = false })
	end
	for i = 0, 6 do
		box(hub, -18 + i * 6, 10.55, -4, 0.5, 0.7, 0.3, C.brass,
			Enum.Material.Metal, 0, { name = "R7TicketClip", query = false })
	end
	-- ROUND 8 detail wave 1 (spawn critique: red facade sign read as
	-- blank slab, plaza flanks flat): brass frame + corner rosettes
	-- around the facade sign, stone edging along topiary rows,
	-- gold carpet edge strips. Non-collidable, off walk lane.
	for _, fy in ipairs({ 10.35, 14.85 }) do
		box(hub, 0, fy, 36.15, 33, 0.4, 0.3, C.brass, Enum.Material.Metal, 0,
			{ name = "R8SignFrame", query = false })
	end
	for _, fx in ipairs({ -16.4, 16.4 }) do
		box(hub, fx, 12.6, 36.15, 0.4, 4.9, 0.3, C.brass, Enum.Material.Metal, 0,
			{ name = "R8SignFrame", query = false })
		for _, fy in ipairs({ 10.35, 14.85 }) do
			ball(hub, fx, fy, 36.3, 0.85, 0.85, 0.5, C.brass, Enum.Material.Metal,
				{ name = "R8SignRosette", query = false })
		end
	end
	for _, sx in ipairs({ -11.2, 11.2 }) do
		for i = 0, 7 do
			box(hub, sx, 0.35, 40 + i * 3.4, 0.8, 0.7, 2.2,
				Color3.fromRGB(150, 142, 130), Enum.Material.Concrete, (i % 2) * 6 - 3,
				{ name = "R8PlanterStone", query = false })
		end
	end
	for _, sx in ipairs({ -4.6, 4.6 }) do
		box(hub, sx, 0.32, 48, 0.35, 0.08, 26, C.brass, Enum.Material.Metal, 0,
			{ name = "R8CarpetEdge", query = false })
	end
	-- ROUND 8 detail wave 2 (interior critique: dining walls flat
	-- between sconces): wainscot rail + framed menu boards on east/
	-- west dining walls, brass picture lights. Off lanes, no lights.
	for _, sx in ipairs({ -74.3, 74.3 }) do
		box(hub, sx, 4.6, 14, 0.35, 0.4, 44, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R8WainscotRail", query = false })
		box(hub, sx, 2.2, 14, 0.3, 4.4, 44, Color3.fromRGB(96, 116, 104),
			Enum.Material.Wood, 0, { name = "R8Wainscot", query = false })
	end
	for _, mp in ipairs({ { 74.2, -4 }, { 74.2, 4 }, { -74.2, 28 } }) do
		local mx, mz = mp[1], mp[2]
		local inward = mx > 0 and -1 or 1
		box(hub, mx, 8.2, mz, 0.3, 3.6, 5.2, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R8MenuFrame", query = false })
		box(hub, mx + inward * 0.2, 8.2, mz, 0.16, 3.1, 4.7, C.cream,
			Enum.Material.SmoothPlastic, 0, { name = "R8MenuBoard", query = false })
		box(hub, mx + inward * 0.3, 10.25, mz, 0.5, 0.22, 3.4, C.brass, Enum.Material.Metal, 0,
			{ name = "R8MenuLight", query = false })
	end
	-- seasonal decor is NOT built here: syncSeasonalDecor() owns a
	-- separate capped folder so the flag can toggle without a rebuild.
	print(string.format("HUBSTATS parts=%d", partCount - hubPartStart))
	if partCount - hubPartStart > CONFIG.PartBudgetHub then
		print("PARTBUDGET WARNING hub " .. (partCount - hubPartStart))
	end
	return hub
end

-- ROUND 7 FIRST SEASON: Autumn Festival Week decor (flag OFF).
-- Harvest-festival dressing in muted rust/gold/cream: arch + sign,
-- garland swags, pumpkin stacks (ribbed balls + stems), hay bales,
-- market crates, lantern string. Capped <= Seasonal.DecorCap (300)
-- hub parts in its own folder, zero PointLights, mostly LodDecor.
-- Toggle via Workspace attribute SeasonalEnabled (signal + throttled
-- sync from sendState); cleanup destroys folder + restores partCount.
local function buildSeasonalDecor(parent)
	local gold = Color3.fromRGB(176, 140, 78)
	local cream = Color3.fromRGB(238, 228, 208)
	local rust = Color3.fromRGB(150, 74, 48)
	local pumpkin = Color3.fromRGB(186, 104, 52)
	local hay = Color3.fromRGB(206, 176, 110)
	local leafMuted = Color3.fromRGB(112, 96, 52)
	for _, sx in ipairs({ -26, 26 }) do
		box(parent, sx, 7.5, 44, 1.0, 15, 1.0, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R7SeasonalPost", collide = true, shadow = true })
		box(parent, sx, 0.9, 44, 2.4, 1.8, 2.4, Color3.fromRGB(120, 112, 104),
			Enum.Material.Concrete, 0, { name = "R7SeasonalPostBase", collide = true, shadow = true })
		ball(parent, sx, 15.7, 44, 1.7, 1.7, 1.7, gold, Enum.Material.Metal,
			{ name = "R7SeasonalFinial", query = false })
		for band = 0, 3 do
			box(parent, sx, 3.2 + band * 3.4, 44, 1.3, 0.45, 1.3, gold,
				Enum.Material.Metal, 0, { name = "R7SeasonalPostBand", query = false })
		end
	end
	box(parent, 0, 14.8, 44, 54, 1.2, 1.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "R7SeasonalArchBeam", shadow = true })
	box(parent, 0, 14.05, 44, 54, 0.32, 1.7, gold, Enum.Material.Metal, 0,
		{ name = "R7SeasonalArchTrim", query = false })
	sign(parent, 0, 11.9, 44, 34, 3.8, 180, "AUTUMN FESTIVAL WEEK",
		"harvest slices - rush tips +10%", Color3.fromRGB(128, 72, 44), cream)
	for i = 0, 17 do -- garland swag: leaf balls + gold berries
		local t = i / 17
		local gx, gy = -25 + 50 * t, 13.4 - math.sin(t * math.pi) * 1.9
		ball(parent, gx, gy, 45.1, 1.25, 1.05, 1.0,
			({ rust, leafMuted, gold, cream })[i % 4 + 1], Enum.Material.Fabric,
			{ name = "R7SeasonalGarland", query = false, decor = true })
	end
	local function pumpkinStack(cx, cz, big)
		local sizes = big and { 3.2, 2.5, 1.8 } or { 2.6, 1.9 }
		local y = 0
		for _, d in ipairs(sizes) do
			y += d * 0.38
			ball(parent, cx, y, cz, d, d * 0.78, d, pumpkin, Enum.Material.SmoothPlastic,
				{ name = "R7SeasonalPumpkin", collide = true, shadow = true })
			for rib = 0, 3 do
				local a = rib / 4 * math.pi
				box(parent, cx + math.cos(a) * d * 0.46, y, cz + math.sin(a) * d * 0.46,
					0.16, d * 0.62, 0.16, Color3.fromRGB(158, 84, 40),
					Enum.Material.SmoothPlastic, -math.deg(a),
					{ name = "R7SeasonalPumpkinRib", query = false, decor = true })
			end
			y += d * 0.38
		end
		box(parent, cx, y + 0.45, cz, 0.42, 1.0, 0.42, Color3.fromRGB(84, 96, 52),
			Enum.Material.Wood, 12, { name = "R7SeasonalPumpkinStem", query = false })
	end
	pumpkinStack(-20, 50, true); pumpkinStack(20, 50, true)
	pumpkinStack(-32, 38, false); pumpkinStack(32, 38, false)
	for _, hx in ipairs({ -38, 38 }) do -- hay bales with twine bands
		P(parent, Vector3.new(3.4, 3.4, 3.4),
			CFrame.new(hx, 1.7, 48) * CFrame.Angles(math.rad(90), 0, 0), hay,
			Enum.Material.Grass, { name = "R7SeasonalHayBale", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		for band = -1, 1 do
			disc(parent, hx, 1.7, 48 + band * 1.1, 3.55, 0.22,
				Color3.fromRGB(150, 118, 72), Enum.Material.Fabric,
				{ name = "R7SeasonalHayBand", query = false, decor = true })
		end
	end
	for _, cx in ipairs({ -14, 14 }) do -- harvest crates with produce
		box(parent, cx, 1.1, 54, 4.6, 2.2, 3.4, C.wood, Enum.Material.Wood, 0,
			{ name = "R7SeasonalCrate", collide = true, shadow = true })
		for slat = 0, 2 do
			box(parent, cx, 0.55 + slat * 0.75, 52.25, 4.7, 0.32, 0.18, C.woodDark,
				Enum.Material.Wood, 0, { name = "R7SeasonalCrateSlat", query = false })
		end
		for i = 0, 5 do
			ball(parent, cx - 1.6 + (i % 3) * 1.6, 2.55, 53.4 + math.floor(i / 3) * 1.3,
				1.15, 1.0, 1.15, ({ pumpkin, rust, gold })[i % 3 + 1],
				Enum.Material.SmoothPlastic,
				{ name = "R7SeasonalProduce", query = false, decor = true })
		end
	end
	for i = 0, 11 do -- lantern string across plaza (glow discs, no lights)
		local t = i / 11
		local lx, ly = -33 + 66 * t, 12.6 - math.sin(t * math.pi) * 2.2
		box(parent, lx, ly + 0.75, 58, 0.14, 1.1, 0.14, C.black, Enum.Material.Metal, 0,
			{ name = "R7SeasonalLanternCord", query = false, decor = true })
		ball(parent, lx, ly, 58, 1.15, 1.35, 1.15,
			({ Color3.fromRGB(240, 206, 150), rust, cream })[i % 3 + 1],
			Enum.Material.Neon, { name = "R7SeasonalLantern", query = false, noJitter = true, transp = 0.12, decor = true })
	end
	for i = 0, 9 do -- fallen-leaf drifts on plaza edges
		local lx = -40 + i * 8.5
		box(parent, lx, 0.22, 63 + (i % 2) * 2.5, 3.2, 0.14, 2.2,
			({ rust, leafMuted, hay })[i % 3 + 1], Enum.Material.Ground, i * 23,
			{ name = "R7SeasonalLeafDrift", query = false, decor = true })
	end
end
-- ROUND 8 SECOND SEASON: Winter Hearth Week (flag OFF, decor-only).
-- Evergreen garland + berries, wreaths, snow caps/drifts, warm
-- lanterns, woodpile, hearth sign. Same arch footprint as autumn so
-- precedence swap is clean. Cap Seasonal2.DecorCap (260).
local function buildSeasonal2Decor(parent)
	local pine = Color3.fromRGB(44, 84, 52)
	local pineDark = Color3.fromRGB(32, 64, 42)
	local snow = Color3.fromRGB(242, 246, 250)
	local berry = Color3.fromRGB(168, 44, 40)
	local amber = Color3.fromRGB(255, 196, 110)
	local cream = Color3.fromRGB(238, 228, 208)
	for _, sx in ipairs({ -26, 26 }) do
		box(parent, sx, 7.5, 44, 1.0, 15, 1.0, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R8Season2Post", collide = true, shadow = true })
		box(parent, sx, 0.9, 44, 2.4, 1.8, 2.4, Color3.fromRGB(120, 112, 104),
			Enum.Material.Concrete, 0, { name = "R8Season2PostBase", collide = true, shadow = true })
		ball(parent, sx, 15.7, 44, 1.9, 1.1, 1.9, snow, Enum.Material.Snow,
			{ name = "R8Season2SnowCap", query = false })
		ball(parent, sx, 16.15, 44, 0.8, 0.8, 0.8, amber, Enum.Material.Neon,
			{ name = "R8Season2Finial", query = false, noJitter = true, transp = 0.1 })
		-- wreath on each post (pine ring + berries + bow)
		for i = 0, 9 do
			local a = i / 10 * math.pi * 2
			ball(parent, sx + math.cos(a) * 1.25, 9.6 + math.sin(a) * 1.25, 44.75,
				0.85, 0.85, 0.7, i % 2 == 0 and pine or pineDark, Enum.Material.Grass,
				{ name = "R8Season2Wreath", query = false, decor = true })
			if i % 3 == 0 then
				ball(parent, sx + math.cos(a) * 1.3, 9.6 + math.sin(a) * 1.3, 45.25,
					0.34, 0.34, 0.34, berry, Enum.Material.SmoothPlastic,
					{ name = "R8Season2Berry", query = false, decor = true })
			end
		end
		box(parent, sx, 8.05, 45.0, 1.1, 0.7, 0.4, berry, Enum.Material.Fabric, 0,
			{ name = "R8Season2Bow", query = false, decor = true })
	end
	box(parent, 0, 14.8, 44, 54, 1.2, 1.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "R8Season2ArchBeam", shadow = true })
	box(parent, 0, 15.65, 44, 54, 0.5, 1.9, snow, Enum.Material.Snow, 0,
		{ name = "R8Season2ArchSnow", query = false })
	sign(parent, 0, 11.9, 44, 34, 3.8, 180, "WINTER HEARTH WEEK",
		"wood-fired warmth - same menu, cozier room", Color3.fromRGB(52, 74, 58), cream)
	for i = 0, 21 do -- evergreen garland swag + berries + amber bulbs
		local t = i / 21
		local gx, gy = -25 + 50 * t, 13.4 - math.sin(t * math.pi) * 1.9
		ball(parent, gx, gy, 45.1, 1.3, 1.1, 1.0,
			i % 2 == 0 and pine or pineDark, Enum.Material.Grass,
			{ name = "R8Season2Garland", query = false, decor = true })
		if i % 3 == 1 then
			ball(parent, gx, gy - 0.55, 45.45, 0.42, 0.42, 0.42, amber,
				Enum.Material.Neon, { name = "R8Season2Bulb", query = false, noJitter = true, transp = 0.1, decor = true })
		elseif i % 3 == 0 then
			ball(parent, gx, gy + 0.3, 45.5, 0.34, 0.34, 0.34, berry,
				Enum.Material.SmoothPlastic, { name = "R8Season2Berry", query = false, decor = true })
		end
	end
	for _, wx in ipairs({ -20, 20 }) do -- woodpiles with snow tops
		for row = 0, 2 do
			for k = 0, 3 - row do
				P(parent, Vector3.new(3.6, 0.85, 0.85),
					CFrame.new(wx - 1.4 + k * 0.95 + row * 0.48, 0.55 + row * 0.82, 50)
						* CFrame.Angles(0, math.rad(90), math.rad(90)),
					C.wood, Enum.Material.Wood,
					{ name = "R8Season2Log", shape = Enum.PartType.Cylinder, collide = row == 0, shadow = true })
			end
		end
		ball(parent, wx, 3.15, 50, 3.6, 0.8, 3.2, snow, Enum.Material.Snow,
			{ name = "R8Season2WoodSnow", query = false })
	end
	for _, lx in ipairs({ -14, 14 }) do -- hearth lanterns on crates
		box(parent, lx, 1.1, 54, 4.2, 2.2, 3.2, C.wood, Enum.Material.Wood, 0,
			{ name = "R8Season2Crate", collide = true, shadow = true })
		box(parent, lx, 2.35, 54, 4.4, 0.3, 3.4, snow, Enum.Material.Snow, 0,
			{ name = "R8Season2CrateSnow", query = false })
		box(parent, lx, 3.6, 54, 1.5, 1.9, 1.5, Color3.fromRGB(58, 40, 34),
			Enum.Material.Metal, 0, { name = "R8Season2LanternBox", shadow = true })
		ball(parent, lx, 3.6, 54, 0.95, 1.15, 0.95, amber, Enum.Material.Neon,
			{ name = "R8Season2LanternGlow", query = false, noJitter = true, transp = 0.15 })
		ball(parent, lx, 4.85, 54, 1.7, 0.6, 1.7, snow, Enum.Material.Snow,
			{ name = "R8Season2LanternSnow", query = false })
	end
	for i = 0, 9 do -- snow drifts on plaza edges
		local lx = -40 + i * 8.5
		ball(parent, lx, 0.35, 63 + (i % 2) * 2.5, 4.2, 0.9, 2.8, snow,
			Enum.Material.Snow, { name = "R8Season2Drift", query = false, decor = true })
	end
	for _, px in ipairs({ -32, 32 }) do -- potted pines with lights
		P(parent, Vector3.new(2.6, 2.2, 2.6),
			CFrame.new(px, 1.1, 38) * CFrame.Angles(math.rad(180), 0, 0),
			Color3.fromRGB(168, 92, 62), Enum.Material.Slate,
			{ name = "R8Season2PinePot", mesh = "cone", collide = true, shadow = true })
		P(parent, Vector3.new(4.4, 7.5, 4.4), CFrame.new(px, 6.2, 38),
			pine, Enum.Material.Grass, { name = "R8Season2Pine", mesh = "cone", shadow = true })
		P(parent, Vector3.new(3.2, 3.4, 3.2), CFrame.new(px, 8.6, 38),
			snow, Enum.Material.Snow, { name = "R8Season2PineSnow", mesh = "cone", query = false })
		for i = 0, 5 do
			local a = i * 1.15
			ball(parent, px + math.cos(a) * 1.7, 4.2 + i * 0.85, 38 + math.sin(a) * 1.7,
				0.4, 0.4, 0.4, i % 2 == 0 and amber or berry, Enum.Material.Neon,
				{ name = "R8Season2PineLight", query = false, noJitter = true, transp = 0.1, decor = true })
		end
	end
end
syncSeasonalDecor = function()
	if not hubModel then return end
	-- round8 precedence: season 2 wins; only one folder at a time
	local want2 = seasonal2Enabled()
	local want1 = (not want2) and seasonalEnabled()
	if want2 and not seasonal2Folder then
		if seasonalFolder then
			seasonalFolder:Destroy(); seasonalFolder = nil
			partCount -= seasonalPartCount; seasonalPartCount = 0
			print("SEASONALSTATS off parts=0 (season2 precedence)")
		end
		local folder = Instance.new("Folder")
		folder.Name = "Seasonal2Decor"
		folder.Parent = hubModel
		local before = partCount
		buildSeasonal2Decor(folder)
		seasonal2PartCount = partCount - before
		if seasonal2PartCount > CONFIG.Seasonal2.DecorCap then
			print("SEASONAL2 DECOR OVER CAP " .. seasonal2PartCount)
		end
		seasonal2Folder = folder
		print(string.format("SEASONAL2STATS on parts=%d cap=%d",
			seasonal2PartCount, CONFIG.Seasonal2.DecorCap))
	elseif not want2 and seasonal2Folder then
		seasonal2Folder:Destroy()
		seasonal2Folder = nil
		partCount -= seasonal2PartCount
		seasonal2PartCount = 0
		print("SEASONAL2STATS off parts=0")
	end
	if want1 and not seasonalFolder then
		local folder = Instance.new("Folder")
		folder.Name = "SeasonalDecor"
		folder.Parent = hubModel
		local before = partCount
		buildSeasonalDecor(folder)
		seasonalPartCount = partCount - before
		if seasonalPartCount > CONFIG.Seasonal.DecorCap then
			print("SEASONAL DECOR OVER CAP " .. seasonalPartCount)
		end
		seasonalFolder = folder
		print(string.format("SEASONALSTATS on parts=%d cap=%d",
			seasonalPartCount, CONFIG.Seasonal.DecorCap))
	elseif not want1 and seasonalFolder then
		seasonalFolder:Destroy()
		seasonalFolder = nil
		partCount -= seasonalPartCount
		seasonalPartCount = 0
		print("SEASONALSTATS off parts=0")
	end
end
for _, attr in ipairs({ "SeasonalEnabled", "Seasonal2Enabled", "WeatherEnabled" }) do
	pcall(function()
		Workspace:GetAttributeChangedSignal(attr):Connect(function()
			syncSeasonalDecor()
			if broadcastState then broadcastState() end
		end)
	end)
end
-- ROUND 8 trophy wall update: display only, moves no coins.
local lastTrophyAt = {}
updateTrophyHall = function(player)
	local pd = playerData[player]
	if not pd then return end
	if tick() - (lastTrophyAt[player] or -9) < 1 then
		if toast then toast(player, "Trophy wall is still settling - one moment.") end
		return
	end
	lastTrophyAt[player] = tick()
	local ach = achievementsState(pd.data)
	for i, a in ipairs(ach.list) do
		local cup, plaque = trophyCups[i], trophyPlaques[i]
		if cup then
			cup.Color = a.done and Color3.fromRGB(222, 186, 92) or Color3.fromRGB(120, 124, 132)
			cup.Transparency = a.done and 0 or 0.35
			cup.Reflectance = a.done and 0.65 or 0.15
		end
		if plaque then
			plaque.Text = a.shape .. " " .. a.id .. "\n"
				.. (a.done and "DONE" or (a.progress .. "/" .. a.need))
		end
	end
	if trophyHeader then
		local labels = {}
		for _, d in ipairs(trophyHeader:GetDescendants()) do
			if d:IsA("TextLabel") then labels[#labels + 1] = d end
		end
		if labels[1] then labels[1].Text = player.Name .. " - TROPHY HALL" end
		if labels[2] then
			labels[2].Text = ach.done .. "/" .. ach.total
				.. " goals done - gold cup + DONE = earned"
		end
	end
	if toast then
		toast(player, string.format("Trophy wall updated for %s: %d/%d goals done. (Shared wall - last viewer wins; TROPHIES panel is yours.)",
			player.Name, ach.done, ach.total))
	end
	if sendState then sendState(player) end
end

---------------------------------------------------------------- STATION
local currentStationOwner = nil
local function buildStation(parent, shiftName)
	local st = model(parent, "KitchenStation")
	for ix = 0, 2 do for iz = 0, 1 do -- DETAIL R10 tiled (see hub)
		box(st, -50 + ix * 50, -0.55, -30 + iz * 60, 50, 1.1, 60, C.grass, Enum.Material.Grass, 0, { name = "StationGround", collide = true })
	end end
	for ix = 0, 2 do box(st, -50 + ix * 50, 0.02, 52, 50, 0.24, 16, C.asphalt, Enum.Material.Asphalt, 0, { name = "StationStreet", collide = true }) end
	tileFloor(st, 0, 0, 116, 84, 0.12, Color3.fromRGB(232, 224, 206), Color3.fromRGB(96, 116, 104), 4)
	brickWall(st, 0, 7.5, -42, 118, 15, 1.6, 0, C.brick, true)
	brickWall(st, -58, 7.5, 0, 84, 15, 1.6, 90, C.brick, true)
	brickWall(st, 58, 7.5, 0, 84, 15, 1.6, 90, C.brick, true)
	windowWall(st, -30, 42, 52, 180, 0)
	windowWall(st, 32, 42, 48, 180, 0)
	sign(st, 0, 12.8, 43.4, 40, 4.4, 180, shiftName or "PIZZA KITCHEN", "YOUR PRIVATE STATION", C.red, C.cream)
	awning(st, 0, 10.2, 42.8, 86, 180)
	box(st, 0, 15.6, 0, 120, 1.2, 88, C.creamDark, Enum.Material.Concrete, 0, { name = "StationRoofSlab", shadow = true })
	for _, s in ipairs({ -1, 1 }) do
		P(st, Vector3.new(112, 6, 42), CFrame.new(0, 19, s * 20.5) * CFrame.Angles(0, s > 0 and 0 or math.pi, 0),
			C.terra, Enum.Material.Slate, { name = "StationRoof", wedge = true, shadow = true })
	end
	brickOven(st, -16, -33, 0, 1.25)
	brickOven(st, 22, -34, 0, 0.9)
	prepCounter(st, 0, -13, 64, 0, {})
	ingredientRail(st, 0, 4.35, -15.4, 0, 8)
	for _, s in ipairs({ -24, 24 }) do
		disc(st, s, 3.72, -11.2, 4.6, 0.5, C.steel, Enum.Material.Metal, { name = "SauceWell", query = false })
		disc(st, s, 3.98, -11.2, 4.0, 0.22, s < 0 and Color3.fromRGB(176, 52, 36) or Color3.fromRGB(240, 206, 110),
			Enum.Material.SmoothPlastic, { name = "WellContents", query = false })
		P(st, Vector3.new(3.2, 0.16, 0.16), CFrame.new(s + 1.2, 4.5, -10.4) * CFrame.Angles(0, 0.6, math.rad(62)),
			C.steel, Enum.Material.Metal, { name = "LadleHandle", query = false })
		ball(st, s + 0.2, 4.15, -11.0, 0.95, 0.5, 0.95, C.steel, Enum.Material.Metal, { name = "LadleCup", query = false })
	end
	prepCounter(st, -44, -8, 34, 90, { cabinet = Color3.fromRGB(120, 72, 54) })
	prepCounter(st, 42, 6, 38, 90, {})
	box(st, 42, 8.6, 6, 0.5, 0.35, 34, C.steelDark, Enum.Material.Metal, 0, { name = "TicketRail", query = false })
	for i = 0, 6 do
		box(st, 41.6, 7.7, -8 + i * 4.6, 0.1, 1.7, 2.4, C.cream, Enum.Material.SmoothPlastic, 0, { name = "TicketStub", query = false })
		box(st, 41.55, 8.25, -8 + i * 4.6, 0.1, 0.4, 2.4, C.red, Enum.Material.SmoothPlastic, 0, { name = "TicketStripe", query = false })
	end
	for stack = 0, 2 do for i = 0, 4 do
		box(st, 42 + (stack - 1) * 0.15, 3.75 + i * 0.52, -6 + stack * 7, 5.4, 0.48, 5.4,
			Color3.fromRGB(206, 176, 138), Enum.Material.SmoothPlastic, (i % 2) * 4 - 2,
			{ name = "PizzaBoxStack", query = false, shadow = true })
	end end
	sign(st, 42, 6.4, 20.5, 13, 3.4, 180, "PASS", "BOX - SERVE", C.green, C.cream)
	prepCounter(st, -18, 27, 52, 180, { cabinet = Color3.fromRGB(84, 104, 92) })
	sign(st, -18, 9.6, 24.5, 30, 4.0, 180, "ORDER HERE", "TICKETS ON THE RAIL", Color3.fromRGB(44, 40, 38), C.cream)
	for i = 1, 5 do npc(st, -34 + i * 3.2, 34 + (i % 2) * 2.2, 180, 700 + i,
		{ role = "queue", owner = currentStationOwner,
			line = ({ "One supreme, please!", "Extra basil on mine.", "No pineapple. Ever.",
				"Make it golden!", "I can smell the oven..." })[i],
			celebrateLine = "That's mine - thanks!" }) end
	npc(st, -24, 21.5, 180, 710, { apron = true, armPose = 0.5, role = "staff", owner = currentStationOwner,
		walk = { { -24, 21.5 }, { 24, 18 }, { 36, 12 }, { 0, 16 } }, speed = 2.8,
		line = "Pass is clear - box it hot.", celebrateLine = "Order up!" })
	tableSet(st, 30, 32, 3, 720); tableSet(st, 46, 30, 3, 721)
	npc(st, 33.9, 32, -90, 722, { seated = true })
	shelfUnit(st, -52, -28, 90, 51)
	shelfUnit(st, 52, -28, -90, 52)
	box(st, 50, 5, -38, 10, 10, 6.5, C.steel, Enum.Material.Metal, 0, { name = "StationFridge", collide = true, shadow = true })
	box(st, 44.8, 5, -38, 0.3, 8.6, 5.2, C.steelDark, Enum.Material.Metal, 0, { name = "FridgeDoor", query = false })
	prepCounter(st, -44, 22, 26, 90, { cabinet = C.steelDark })
	box(st, -44, 3.45, 22, 4.2, 0.3, 7.5, C.steelDark, Enum.Material.Metal, 0, { name = "SinkBasin", query = false })
	P(st, Vector3.new(2.2, 0.28, 0.28), CFrame.new(-46.2, 4.6, 22) * CFrame.Angles(0, 0, math.rad(90)),
		C.steel, Enum.Material.Metal, { name = "FaucetPost", shape = Enum.PartType.Cylinder, query = false })
	box(st, -45.2, 5.65, 22, 2.2, 0.28, 0.28, C.steel, Enum.Material.Metal, 0, { name = "FaucetArm", query = false })
	for i = 0, 4 do
		disc(st, -44, 3.85 + i * 0.22, 15.5, 2.6, 0.14, Color3.fromRGB(246, 244, 238), Enum.Material.SmoothPlastic, { name = "PlateStack", query = false })
	end
	for x = -42, 42, 28 do for z = -24, 24, 24 do
		hangingLamp(st, x, 14.6, z, 4.6, (x + z) % 56 == 0 and C.green or C.red, x == -14 and z == 0)
	end end
	for _, s in ipairs({ { -54, 38 }, { 54, 38 }, { -54, -2 }, { 54, 14 } }) do plant(st, s[1], s[2], 1.2) end
	sign(st, -57, 9.5, 8, 10, 6, 90, "DOUGH", "TOSS - STRETCH - SAUCE", C.cream, C.red)
	sign(st, 57, 9.5, -12, 10, 6, -90, "FORNO", "PULL IT GOLDEN", C.green, C.cream)
	disc(st, 0, 13.4, -41, 3.6, 0.3, C.cream, Enum.Material.SmoothPlastic, { name = "StationClock", query = false })
	scooter(st, 48, 44, -30, C.red)
	tree(st, -66, 34, 1.1); tree(st, 66, -30, 1.2)
	sign(st, 8, 5.6, 40.5, 11, 7, 180, "TODAY", "SUPREME + RUSH TIPS", Color3.fromRGB(48, 58, 52), C.cream)
	-- detail pass 1: mats, proofing/speed racks, bins, delivery staging
	for x = -36, 36, 24 do
		box(st, x, 0.3, -6.5, 20, 0.18, 5.5, Color3.fromRGB(52, 54, 58), Enum.Material.Rubber, 0, { name = "StationMat", query = false })
		for k = -3, 3 do box(st, x + k * 2.6, 0.42, -6.5, 0.5, 0.06, 5.0, Color3.fromRGB(70, 72, 78), Enum.Material.Rubber, 0, { name = "MatRib", query = false }) end
	end
	box(st, 0, 0.28, 12, 56, 0.16, 6, Color3.fromRGB(96, 116, 104), Enum.Material.Fabric, 0, { name = "KitchenRunner", query = false })
	-- WAVE 4 arrival: entry runner spawn->kitchen (checker foreground broke up)
	box(st, 0, 0.27, 9, 7, 0.15, 22, Color3.fromRGB(140, 52, 44), Enum.Material.Fabric, 0, { name = "EntryRunner", query = false })
	for _, rx in ipairs({ -3.2, 3.2 }) do
		box(st, rx, 0.37, 9, 0.6, 0.06, 22, Color3.fromRGB(206, 176, 120),
			Enum.Material.Fabric, 0, { name = "RunnerBorder", query = false })
	end
	for i = 0, 4 do
		box(st, 0, 0.37, 1 + i * 4.2, 2.4, 0.06, 2.4, Color3.fromRGB(170, 80, 66),
			Enum.Material.Fabric, 45, { name = "RunnerDiamond", query = false })
	end
	for _, rz in ipairs({ 9.4, 14.6 }) do
		box(st, 0, 0.38, rz, 56, 0.07, 0.7, Color3.fromRGB(206, 176, 120),
			Enum.Material.Fabric, 0, { name = "RunnerBorder", query = false })
	end
	for i = 0, 7 do
		box(st, -24.5 + i * 7, 0.38, 12, 2.0, 0.07, 2.0, Color3.fromRGB(122, 140, 126),
			Enum.Material.Fabric, 45, { name = "RunnerDiamond", query = false })
	end
	for _, s in ipairs({ -1, 1 }) do
		box(st, -34 + s * 3.4, 4.6, 8, 0.35, 9.2, 5.5, C.steelDark, Enum.Material.Metal, 0, { name = "RackUpright", collide = true, shadow = true })
	end
	for lvl = 0, 5 do
		box(st, -34, 1.0 + lvl * 1.55, 8, 7.2, 0.22, 5.2, C.steel, Enum.Material.Metal, 0, { name = "ProofTray", shadow = true })
		for k = -1, 1 do
			ball(st, -34 + k * 2.2, 1.45 + lvl * 1.55, 8, 1.5, 0.75, 1.5, C.dough, Enum.Material.SmoothPlastic, { name = "ProofDough", query = false })
		end
	end
	sign(st, -34, 10.3, 8, 8, 2.2, 180, "PROOFING", "", C.cream, C.red)
	for _, s in ipairs({ -1, 1 }) do
		box(st, 30 + s * 3.0, 4.2, -2, 0.32, 8.4, 4.6, C.steelDark, Enum.Material.Metal, 0, { name = "SpeedRackUpright", collide = true, shadow = true })
	end
	for lvl = 0, 6 do
		box(st, 30, 0.9 + lvl * 1.2, -2, 6.4, 0.16, 4.2, lvl % 2 == 0 and C.steel or Color3.fromRGB(190, 196, 202), Enum.Material.Metal, 0, { name = "SheetPan", query = false })
	end
	for i, col in ipairs({ C.green, Color3.fromRGB(70, 90, 130), C.red }) do
		local x = -50 + i * 3.4
		P(st, Vector3.new(3.6, 2.5, 2.5), CFrame.new(x, 1.8, 34) * CFrame.Angles(0, 0, math.rad(90)),
			col, Enum.Material.Metal, { name = "KitchenBin", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		disc(st, x, 3.68, 34, 2.65, 0.25, C.steelDark, Enum.Material.Metal, { name = "BinLid", query = false })
	end
	box(st, 18, 2.5, 34, 16, 0.4, 5.5, C.wood, Enum.Material.Wood, 0, { name = "StagingTop", collide = true, shadow = true })
	for _, s in ipairs({ -7, 7 }) do box(st, 18 + s, 1.2, 34, 0.5, 2.4, 5.0, C.woodDark, Enum.Material.Wood, 0, { name = "StagingLeg", query = false }) end
	for i = 0, 3 do
		box(st, 12.5 + i * 3.7, 3.05, 34, 3.3, 0.7, 3.3, Color3.fromRGB(206, 176, 138), Enum.Material.SmoothPlastic, i * 5 - 7,
			{ name = "StagedBox", query = false, shadow = true })
	end
	sign(st, 18, 6.2, 36.8, 13, 3.0, 180, "DELIVERY", "PARKED SCOOTERS - HOT-BOX STAGING", C.red, C.cream)
	-- detail pass 2: backsplash, utensils, beams, extinguisher
	for ix = 0, 13 do for iy = 0, 1 do
		box(st, -52 + ix * 8, 4.9 + iy * 2.7, -40.8, 7.8, 2.55, 0.18,
			(ix + iy) % 2 == 0 and Color3.fromRGB(84, 124, 104) or Color3.fromRGB(96, 138, 116),
			Enum.Material.Marble, 0, { name = "BacksplashTile", query = false, refl = 0.3 })
	end end
	box(st, 8, 10.6, -40.4, 64, 0.28, 0.28, C.steel, Enum.Material.Metal, 0, { name = "UtensilRail", query = false })
	for i = 0, 8 do
		local x = -20 + i * 7
		P(st, Vector3.new(2.6, 0.16, 0.16), CFrame.new(x, 9.2, -40.3) * CFrame.Angles(0, 0, math.rad(90)),
			C.steel, Enum.Material.Metal, { name = "UtensilHandle", query = false })
		if i % 2 == 0 then disc(st, x, 7.7, -40.3, 1.15, 0.16, C.steel, Enum.Material.Metal, { name = "LadleBowl", query = false })
		else box(st, x, 7.7, -40.3, 1.5, 1.1, 0.14, C.woodLight, Enum.Material.Wood, 0, { name = "HangingPeel", query = false }) end
	end
	for x = -49, 49, 24.5 do
		box(st, x, 14.35, 0, 1.1, 0.9, 84, C.woodDark, Enum.Material.Wood, 0, { name = "CeilingBeam", shadow = true })
	end
	P(st, Vector3.new(2.4, 0.85, 0.85), CFrame.new(54, 1.4, 20) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "FireExtinguisher", shape = Enum.PartType.Cylinder, collide = true })
	-- DETAIL ROUND 5 (render critique: empty checker centre)
	prepCounter(st, -22, 2, 30, 0, { cabinet = Color3.fromRGB(96, 116, 104) })
	for i = 0, 5 do
		disc(st, -34 + i * 4.8, 3.85, 2, 3.4, 0.22, C.steel, Enum.Material.Metal, { name = "IslandPan", query = false })
		ball(st, -34 + i * 4.8, 4.15, 2, 1.6, 0.8, 1.6, C.dough, Enum.Material.SmoothPlastic, { name = "IslandDough", query = false })
	end
	for i, cp in ipairs({ { 14, 2 }, { 19, 2 }, { 16.5, 6 } }) do
		box(st, cp[1], 1.6 + (i == 3 and 3.1 or 0), cp[2], 4.6, 3.2, 4.6, C.wood, Enum.Material.WoodPlanks, i * 7,
			{ name = "FlourCrate", collide = true, shadow = true })
		ball(st, cp[1], 3.7 + (i == 3 and 3.1 or 0), cp[2], 3.4, 1.5, 3.4, C.cream, Enum.Material.Fabric, { name = "FlourSack", query = false })
	end
	box(st, -22, 10.8, 2, 30, 0.3, 0.3, C.steelDark, Enum.Material.Metal, 0, { name = "PanRail", query = false })
	for i = 0, 6 do
		local px = -34 + i * 4
		P(st, Vector3.new(1.8, 0.14, 0.14), CFrame.new(px, 9.9, 2) * CFrame.Angles(0, 0, math.rad(90)),
			C.steel, Enum.Material.Metal, { name = "PanHook", query = false })
		disc(st, px, 8.6, 2, 2.7, 0.22, i % 2 == 0 and C.steelDark or Color3.fromRGB(150, 90, 60),
			Enum.Material.Metal, { name = "HangingPan", query = false, shadow = true })
	end
	for i = 0, 3 do
		disc(st, -30 + i * 5.5, 2.5, 8.5, 2.0, 0.3, C.red, Enum.Material.Fabric, { name = "StoolSeat", collide = true, shadow = true })
		P(st, Vector3.new(2.4, 0.3, 0.3), CFrame.new(-30 + i * 5.5, 1.2, 8.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.steelDark, Enum.Material.Metal, { name = "StoolLeg", shape = Enum.PartType.Cylinder, query = false })
	end
	-- ROUND 2 detail: herb pots on pass, pepper/garlic strings by ovens,
	-- flour dust at bench, mop corner, framed photos (checker-breakers)
	for i, hx in ipairs({ 38, 42, 46 }) do
		P(st, Vector3.new(1.1, 1.5, 1.5), CFrame.new(hx, 4.05, 14.5) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(170, 96, 66), Enum.Material.Brick,
			{ name = "HerbPot", shape = Enum.PartType.Cylinder, query = false })
		ball(st, hx, 5.05, 14.5, 1.7, 1.15, 1.7, i == 2 and C.leafDark or C.leaf,
			Enum.Material.Grass, { name = "HerbTop", query = false })
	end
	for _, sx in ipairs({ -30, 36 }) do
		for i = 0, 6 do
			ball(st, sx, 11.6 - i * 0.72, -39.6, 0.55, 0.85, 0.55,
				i % 2 == 0 and C.red or Color3.fromRGB(240, 236, 220),
				Enum.Material.SmoothPlastic, { name = "PepperString", query = false })
		end
	end
	for _, fp in ipairs({ { -8, -6, 7 }, { 9, -5, 5.5 }, { -20, 6, 6 } }) do
		P(st, Vector3.new(0.07, fp[3], fp[3] * 0.72),
			CFrame.new(fp[1], 0.34, fp[2]) * CFrame.Angles(0, fp[1] * 4, math.rad(90)),
			Color3.fromRGB(246, 242, 232), Enum.Material.SmoothPlastic,
			{ name = "FlourDust", shape = Enum.PartType.Cylinder, transp = 0.45, query = false })
	end
	P(st, Vector3.new(3.2, 2.9, 2.9), CFrame.new(-53, 1.6, 28) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(220, 180, 60), Enum.Material.Metal,
		{ name = "MopBucket", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(st, Vector3.new(7.5, 0.22, 0.22), CFrame.new(-51.6, 4.4, 28) * CFrame.Angles(0, 0, math.rad(78)),
		C.wood, Enum.Material.Wood, { name = "MopHandle", shape = Enum.PartType.Cylinder, query = false })
	ball(st, -50.4, 1.15, 28, 1.5, 1.9, 1.5, Color3.fromRGB(226, 222, 210),
		Enum.Material.Fabric, { name = "MopHead", query = false })
	for i, fx in ipairs({ -36, -24, 24, 36 }) do
		box(st, fx, 11.4, 41.2, 7.5, 5.2, 0.3, C.woodDark, Enum.Material.Wood, 0,
			{ name = "PhotoFrame", query = false })
		box(st, fx, 11.4, 41.0, 6.6, 4.4, 0.32,
			({ Color3.fromRGB(226, 190, 140), Color3.fromRGB(176, 90, 70),
				Color3.fromRGB(120, 150, 110), Color3.fromRGB(240, 214, 160) })[i],
			Enum.Material.SmoothPlastic, 0, { name = "PhotoPrint", query = false })
		disc(st, fx, 11.4, 40.8, 3.1, 0.36, Color3.fromRGB(232, 196, 140),
			Enum.Material.SmoothPlastic, { name = "PhotoPizza", query = false })
	end
	-- ROUND 3 station dressing: heat lamps, sheeter, proofing cabinet,
	-- dining-nook wainscot/pendants, queue rope to the counter
	for i = 0, 3 do
		local hx = 36 + i * 4.2
		P(st, Vector3.new(2.0, 0.14, 0.14), CFrame.new(hx, 8.4, 12) * CFrame.Angles(0, 0, math.rad(90)),
			C.steelDark, Enum.Material.Metal, { name = "HeatLampCord", shape = Enum.PartType.Cylinder, query = false })
		P(st, Vector3.new(1.4, 1.2, 1.2), CFrame.new(hx, 7.2, 12) * CFrame.Angles(math.rad(180), 0, 0),
			C.steel, Enum.Material.Metal, { name = "HeatLampShade", mesh = "cone", query = false })
		ball(st, hx, 6.8, 12, 0.58, 0.58, 0.58, Color3.fromRGB(255, 170, 90), Enum.Material.Neon,
			{ name = "HeatLampBulb", query = false, noJitter = true })
	end
	box(st, -50, 3.1, -18, 7, 6.2, 5, C.steel, Enum.Material.Metal, 0,
		{ name = "DoughSheeter", collide = true, shadow = true })
	P(st, Vector3.new(5.6, 1.1, 1.1), CFrame.new(-50, 5.2, -18) * CFrame.Angles(0, 0, math.rad(90)),
		C.steelDark, Enum.Material.Metal, { name = "SheeterRoller", shape = Enum.PartType.Cylinder, query = false })
	box(st, -50, 6.35, -18, 5.4, 0.25, 3.6, C.dough, Enum.Material.SmoothPlastic, -6,
		{ name = "SheetedDough", query = false })
	box(st, 52, 5.5, -16, 8, 11, 6, Color3.fromRGB(210, 220, 224), Enum.Material.Metal, 0,
		{ name = "ProofingCabinet", collide = true, shadow = true })
	box(st, 47.9, 5.5, -16, 0.25, 9.4, 4.8, C.glass, Enum.Material.Glass, 0,
		{ name = "ProofingGlass", transp = 0.35, query = false, refl = 0.45 })
	for lvl = 0, 4 do for k = -1, 1 do
		ball(st, 52, 2.2 + lvl * 1.9, -16 + k * 1.7, 1.35, 0.7, 1.35, C.dough,
			Enum.Material.SmoothPlastic, { name = "ProofBall", query = false })
	end end
	box(st, 38, 0.3, 31, 34, 0.14, 15, Color3.fromRGB(110, 58, 52), Enum.Material.Fabric, 0,
		{ name = "NookRug", query = false })
	disc(st, 38, 0.42, 31, 7.5, 0.07, Color3.fromRGB(206, 176, 120), Enum.Material.Fabric,
		{ name = "NookMedallion", query = false })
	for i = 1, 3 do -- queue rope guiding customers to ORDER HERE
		local qx = -40 + i * 6
		P(st, Vector3.new(4.4, 0.3, 0.3), CFrame.new(qx, 2.2, 30) * CFrame.Angles(0, 0, math.rad(90)),
			C.brass, Enum.Material.Metal, { name = "Stanchion", shape = Enum.PartType.Cylinder, collide = true })
		ball(st, qx, 4.55, 30, 0.62, 0.62, 0.62, C.brass, Enum.Material.Metal,
			{ name = "StanchionBall", query = false })
		if i < 3 then
			box(st, qx + 3, 3.9, 30, 6, 0.32, 0.32, C.red, Enum.Material.Fabric, 0,
				{ name = "QueueRope", query = false })
			box(st, qx + 3, 3.5, 30, 4.2, 0.28, 0.28, Color3.fromRGB(140, 44, 36), Enum.Material.Fabric, 0,
				{ name = "QueueRopeSag", query = false })
		end
	end
	-- WAVE 2 station depth: delivery counter tiers + insulated bags,
	-- dining-nook booth/sconces/menu, goal plaques by the pass
	for lvl = 0, 1 do
		box(st, 18, 5.3 + lvl * 2.2, 36.6, 15, 0.24, 2.0, C.steel, Enum.Material.Metal, 0,
			{ name = "StationHotShelf", query = false })
		for i = 0, 3 do
			box(st, 12.5 + i * 3.7, 5.85 + lvl * 2.2, 36.6, 3.1, 0.8, 1.8,
				Color3.fromRGB(206, 176, 138), Enum.Material.SmoothPlastic, (i % 2) * 5 - 2,
				{ name = "StationHotBox", query = false, shadow = true })
		end
	end
	for i = 0, 2 do -- insulated delivery bags on hooks
		box(st, 8.5 + i * 3.4, 3.6, 37.6, 2.7, 3.4, 1.6,
			({ C.red, C.green, Color3.fromRGB(70, 90, 130) })[i + 1],
			Enum.Material.Fabric, 0, { name = "DeliveryBag", collide = true, shadow = true })
		box(st, 8.5 + i * 3.4, 5.45, 37.6, 2.2, 0.35, 1.3, C.cream,
			Enum.Material.Fabric, 0, { name = "BagFlap", query = false })
	end
	box(st, 54.5, 2.0, 31, 3.4, 4.0, 13, C.red, Enum.Material.Fabric, 0,
		{ name = "NookBoothBack", collide = true, shadow = true })
	box(st, 52.2, 1.55, 31, 2.2, 0.5, 13, Color3.fromRGB(140, 44, 36), Enum.Material.Fabric, 0,
		{ name = "NookBoothSeat", collide = true })
	for _, sz in ipairs({ 25.5, 31, 36.5 }) do
		ball(st, 56.8, 8.8, sz, 0.62, 0.8, 0.62, Color3.fromRGB(255, 220, 160),
			Enum.Material.Neon, { name = "NookSconce", query = false, noJitter = true })
	end
	sign(st, 57, 11.2, 31, 11, 3.2, -90, "NONNA'S", "golden crust - every time", C.cream, C.red)
	for i, g in ipairs(GOALS) do -- goal plaques over the pass counter
		sign(st, 30 + (i - 1) * 3.4, 10.6, 18.6, 3.0, 1.7, 180,
			string.upper(string.sub(g.id, 1, 6)), "+" .. g.reward, Color3.fromRGB(74, 52, 40), C.cream)
	end

	-- WAVE 5 final detail (arrival eye: flat green counter front, bare
	-- back-wall band over the ovens, checker foreground with no frame):
	-- counter slats + brass foot rail, jar shelf over the ovens, brass
	-- stanchions framing the entry runner. Non-collidable, off walk lane.
	for i = -7, 7 do
		box(st, i * 4.0, 1.55, -10.55, 0.55, 2.7, 0.22, C.woodDark,
			Enum.Material.Wood, 0, { name = "CounterSlat", query = false })
	end
	box(st, 0, 0.55, -10.25, 58, 0.28, 0.28, Color3.fromRGB(196, 158, 84),
		Enum.Material.Metal, 0, { name = "CounterFootRail", query = false })
	box(st, 0, 8.6, -40.6, 62, 0.4, 1.6, C.wood, Enum.Material.Wood, 0,
		{ name = "OvenShelf", query = false })
	for i = -5, 5 do
		ball(st, i * 5.6, 9.55, -40.6, 1.5, 1.7, 1.5,
			({ Color3.fromRGB(196, 92, 60), Color3.fromRGB(120, 150, 84),
				Color3.fromRGB(222, 190, 130), Color3.fromRGB(150, 70, 60) })[i % 4 + 1],
			Enum.Material.SmoothPlastic, { name = "ShelfJar", query = false })
		box(st, i * 5.6, 10.55, -40.6, 1.1, 0.35, 1.1, C.woodDark,
			Enum.Material.Wood, 0, { name = "ShelfJarLid", query = false })
	end
	for _, sx in ipairs({ -6.5, 6.5 }) do
		for _, zz in ipairs({ 10, 2 }) do
			disc(st, sx, 0.18, zz, 1.5, 0.3, Color3.fromRGB(170, 140, 80),
				Enum.Material.Metal, { name = "StanchionBase", query = false })
			box(st, sx, 1.7, zz, 0.32, 3.0, 0.32, Color3.fromRGB(196, 158, 84),
				Enum.Material.Metal, 0, { name = "StanchionPost", query = false })
			ball(st, sx, 3.45, zz, 0.75, 0.75, 0.75, Color3.fromRGB(220, 182, 100),
				Enum.Material.Metal, { name = "StanchionBall", query = false })
		end
	end
	-- ROUND 6 detail wave 2 (station render: prep bench bare at eye
	-- level, queue wall plain): tomato crate + knife block on island,
	-- ticket spike + bell at pass, flour handprints by bench, wall
	-- menu strips in nook, oven peel leaning + wood basket.
	box(st, -16, 4.15, 2, 5.2, 1.1, 3.6, C.wood, Enum.Material.WoodPlanks, 4,
		{ name = "R6TomatoCrate", query = false })
	for i = 0, 5 do
		ball(st, -17.8 + (i % 3) * 1.7, 4.95, 1.3 + math.floor(i / 3) * 1.5,
			1.15, 1.0, 1.15, Color3.fromRGB(196, 62, 44), Enum.Material.SmoothPlastic,
			{ name = "R6Tomato", query = false, refl = 0.25 })
	end
	box(st, -27, 4.5, 2, 2.2, 2.4, 1.6, C.woodDark, Enum.Material.Wood, -8,
		{ name = "R6KnifeBlock", query = false })
	for i = 0, 2 do
		box(st, -27.5 + i * 0.55, 6.15, 2, 0.18, 1.5, 0.5, C.steel,
			Enum.Material.Metal, (i - 1) * 7, { name = "R6Knife", query = false })
	end
	disc(st, 42, 3.95, 16.5, 1.15, 0.35, C.brass, Enum.Material.Metal,
		{ name = "R6PassBell", query = false, refl = 0.4 })
	P(st, Vector3.new(2.6, 0.14, 0.14), CFrame.new(44.5, 4.9, 16.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.steelDark, Enum.Material.Metal, { name = "R6TicketSpike", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 3 do
		box(st, 44.5, 4.15 + i * 0.34, 16.5, 1.7, 0.1, 2.3, C.cream,
			Enum.Material.SmoothPlastic, i * 9 - 12, { name = "R6SpikedTicket", query = false })
	end
	for i = 0, 4 do
		P(st, Vector3.new(0.06, 1.5, 1.9),
			CFrame.new(-8 + i * 4.2, 3.78, -9.2) * CFrame.Angles(math.rad(90), 0, i * 0.8),
			Color3.fromRGB(246, 242, 232), Enum.Material.SmoothPlastic,
			{ name = "R6FlourPrint", shape = Enum.PartType.Cylinder, transp = 0.35, query = false })
	end
	box(st, -4, 2.2, -27.5, 4.6, 4.4, 3.6, C.woodDark, Enum.Material.WoodPlanks, 0,
		{ name = "R6WoodBasket", collide = true, shadow = true })
	for i = 0, 3 do
		P(st, Vector3.new(3.6, 0.85, 0.85),
			CFrame.new(-4 + (i % 2) * 0.8 - 0.4, 4.75 + math.floor(i / 2) * 0.75, -27.5)
				* CFrame.Angles(0, i * 0.35, math.rad(90)),
			C.wood, Enum.Material.Wood, { name = "R6FireLog", shape = Enum.PartType.Cylinder, query = false })
	end
	P(st, Vector3.new(7.5, 0.22, 0.22), CFrame.new(6.5, 4.2, -29) * CFrame.Angles(0, 0, math.rad(68)),
		C.woodLight, Enum.Material.Wood, { name = "R6LeanPeelHandle", shape = Enum.PartType.Cylinder, query = false })
	box(st, 4.2, 7.6, -29, 3.4, 0.18, 3.0, C.woodLight, Enum.Material.Wood, 0,
		{ name = "R6LeanPeelHead", query = false })
	-- ROUND 7 station detail (verb/interior): dough proofing trays
	-- with cloth covers, peel rack, muted-gold pass trim.
	for i = 0, 2 do
		box(st, 24, 3.9 + i * 0.85, -18, 6.5, 0.35, 4.2, C.woodLight,
			Enum.Material.WoodPlanks, 0, { name = "R7ProofTray", query = false })
		box(st, 24, 4.22 + i * 0.85, -18, 6.1, 0.28, 3.8, C.cream,
			Enum.Material.Fabric, 0, { name = "R7ProofCloth", query = false })
	end
	for _, px in ipairs({ 20.8, 27.2 }) do
		box(st, px, 4.6, -18, 0.4, 2.6, 4.0, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R7ProofRackSide", collide = true })
	end
	box(st, 42, 3.55, 8.2, 10, 0.3, 0.4, C.brass, Enum.Material.Metal, 0,
		{ name = "R7PassTrim", query = false })
	for i = 0, 3 do
		disc(st, 38.5 + i * 2.4, 6.2, 12, 1.5, 0.15, Color3.fromRGB(240, 196, 140),
			Enum.Material.Neon, { name = "R7PassGlow", query = false, noJitter = true, transp = 0.3 })
	end
	return {
		folder = st, prepPos = Vector3.new(0, 3.62, -11.4), ovenPos = Vector3.new(-16, 2.2, -28.6),
		passPos = Vector3.new(42, 3.62, 12), spawnPos = Vector3.new(0, 3.2, 18),
	}
end

local function buildPizzaDisplay(parent, pos)
	local m = model(parent, "PizzaDisplay")
	local crust = disc(m, pos.X, pos.Y + 0.16, pos.Z, 5.2, 0.32, Color3.fromRGB(232, 196, 140),
		Enum.Material.SmoothPlastic, { name = "PizzaCrust", query = false, shadow = true })
	disc(m, pos.X, pos.Y + 0.3, pos.Z, 5.55, 0.3, Color3.fromRGB(222, 176, 104),
		Enum.Material.SmoothPlastic, { name = "PizzaRim", query = false })
	for i = 0, 13 do
		local a = i / 14 * math.pi * 2
		ball(m, pos.X + math.cos(a) * 2.55, pos.Y + 0.42, pos.Z + math.sin(a) * 2.55,
			0.95, 0.55, 0.95, i % 3 == 0 and Color3.fromRGB(206, 150, 88) or Color3.fromRGB(232, 196, 140),
			Enum.Material.SmoothPlastic, { name = "CrustBump", query = false })
	end
	local sauce = disc(m, pos.X, pos.Y + 0.36, pos.Z, 4.5, 0.12, Color3.fromRGB(176, 52, 36),
		Enum.Material.SmoothPlastic, { name = "PizzaSauce", query = false })
	local cheese = disc(m, pos.X, pos.Y + 0.44, pos.Z, 4.3, 0.12, Color3.fromRGB(240, 206, 110),
		Enum.Material.SmoothPlastic, { name = "PizzaCheese", query = false })
	sauce.Transparency = 1; cheese.Transparency = 1
	local tops = model(m, "PizzaToppings")
	return { model = m, crust = crust, sauce = sauce, cheese = cheese, tops = tops, pos = pos }
end
local function refreshPizzaDisplay(disp, pizza)
	if not disp then return end
	local stage = pizza and pizza.stage or "none"
	disp.sauce.Transparency = (stage == "sauce" or stage == "none" or stage == "dough") and 1 or 0
	disp.cheese.Transparency = (stage == "toppings" or stage == "oven" or stage == "box" or stage == "done") and 0 or 1
	if pizza and pizza.sauceCov then
		local d = 2.2 + pizza.sauceCov * 2.6
		disp.sauce.Size = Vector3.new(0.12, d, d)
	end
	if pizza and pizza.cheeseCov then
		local d = 2.0 + pizza.cheeseCov * 2.6
		disp.cheese.Size = Vector3.new(0.12, d, d)
	end
	local bake = pizza and pizza.bakeFrac or 0
	local pale, golden, burnt = Color3.fromRGB(232, 196, 140), Color3.fromRGB(206, 142, 66), Color3.fromRGB(84, 54, 34)
	disp.crust.Color = bake <= 1 and pale:Lerp(golden, math.clamp(bake, 0, 1))
		or golden:Lerp(burnt, math.clamp((bake - 1) / 0.5, 0, 1))
	for _, ch in ipairs(disp.tops:GetChildren()) do ch:Destroy() end
	if pizza then
		for _, t in ipairs(pizza.placed) do
			local def = TOPPINGS[t.type]
			disc(disp.tops, disp.pos.X + t.u * 2.15, disp.pos.Y + 0.56, disp.pos.Z + t.v * 2.15,
				def.size, 0.14, def.color, Enum.Material.SmoothPlastic, { name = "Top_" .. t.type, query = false })
			if t.type == "pepperoni" or t.type == "tomato" then
				disc(disp.tops, disp.pos.X + t.u * 2.15, disp.pos.Y + 0.66, disp.pos.Z + t.v * 2.15,
					def.size * 0.68, 0.1, Color3.new(def.color.R * 1.18, def.color.G * 1.25, def.color.B * 1.2),
					Enum.Material.SmoothPlastic, { name = "TopCup", query = false })
			elseif t.type == "basil" then
				ball(disp.tops, disp.pos.X + t.u * 2.15, disp.pos.Y + 0.62, disp.pos.Z + t.v * 2.15,
					0.62, 0.16, 0.4, Color3.fromRGB(74, 140, 70),
					Enum.Material.SmoothPlastic, { name = "BasilLeaf", query = false })
			end
		end
	end
end

---------------------------------------------------------------- LIGHTING
-- Lighting.Technology=Future is serialized in the .rbxlx (non-scriptable at runtime)
Lighting.Ambient = Color3.fromRGB(188, 168, 142) -- ref-bar vibrant warm
Lighting.OutdoorAmbient = Color3.fromRGB(202, 184, 158)
Lighting.Brightness = 2.6; Lighting.ClockTime = 14.8
Lighting.FogColor = Color3.fromRGB(255, 222, 188); Lighting.FogStart = 260; Lighting.FogEnd = 780
Lighting.GlobalShadows = true
pcall(function()
	local at = Instance.new("Atmosphere"); at.Density = 0.16; at.Offset = 0.25
	at.Color = Color3.fromRGB(240, 220, 196); at.Decay = Color3.fromRGB(120, 100, 92); at.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect"); cc.Saturation = 0.42; cc.Contrast = 0.12 -- ref-bar vibrant
	cc.TintColor = Color3.fromRGB(255, 244, 230); cc.Parent = Lighting
	local bl = Instance.new("BloomEffect"); bl.Intensity = 0.35; bl.Size = 24; bl.Threshold = 1.1; bl.Parent = Lighting
end)

local _hok, _herr = pcall(buildHub); if not _hok then warn('[spawn-fix] buildHub FAILED', _herr) end
if syncSeasonalDecor then syncSeasonalDecor() end

-- ROUND 8 AMBIENCE: gentle day/night + NPC schedules + work lights.
-- Clock stays afternoon->golden->evening (never night-dark) with an
-- ambient floor so the pizza canvas/tickets stay readable. Writes
-- throttled (2s tick, lighting only on change, lights/lines only on
-- phase change). Weather is client-local visual (state flag only).
task.spawn(function()
	local workLights = {}
	if hubModel then
		for _, d in ipairs(hubModel:GetDescendants()) do
			if d:IsA("PointLight") then
				workLights[#workLights + 1] = { light = d, base = d.Brightness }
			end
		end
	end
	local LINES = {
		staff = { golden = "Golden hour - ovens glow best now.",
			evening = "Evening service - lamps up, tickets moving." },
		queue = { golden = "Sunset slices hit different.",
			evening = "Dinner rush - worth the wait." },
		customer = { golden = "That golden light on the patio...",
			evening = "Cozy in here tonight." },
		diner = { golden = "Best table at golden hour.",
			evening = "Candlelight pizza. Perfect." },
		idle = { golden = "Nice evening for a slice.",
			evening = "Warm room, hot oven." },
	}
	local function applyPhase(phase)
		local mult = phase == "evening" and 1.4 or phase == "golden" and 1.18 or 1
		for _, rec in ipairs(workLights) do
			pcall(function() rec.light.Brightness = rec.base * mult end)
		end
		for _, n in ipairs(npcs) do
			if n.bubble and not n.owner then
				if n.baseLine == nil then n.baseLine = n.line end
				local set = LINES[n.role] or LINES.idle
				n.line = (phase ~= "afternoon" and set[phase]) or n.baseLine
				if tick() >= (n.celebrateUntil or 0) then n.bubble.Text = n.line end
			end
		end
		print(string.format("AMBIENCE phase=%s clock=%.2f", phase, ambienceClock))
		if broadcastState then broadcastState() end
	end
	if CONFIG.Ambience.DayNightEnabled ~= true then
		ambiencePhase, ambienceClock = "evening", 17.6
		return
	end
	local startedAt = tick()
	local lastPhase = nil
	while true do
		local cycle = math.max(60, CONFIG.Ambience.CycleSeconds or 720)
		local t = ((tick() - startedAt) % cycle) / cycle
		local clock = 15.1 + 1.1 * math.sin(t * math.pi * 2 - 0.6) -- ref-bar brighter cycle
		local phase = clock < 15.4 and "afternoon"
			or clock < 16.1 and "golden" or "evening"
		if math.abs(clock - ambienceClock) > 0.02 then
			ambienceClock = clock
			Lighting.ClockTime = clock
			Lighting.Brightness = phase == "evening" and 2.35 or 2.6
			Lighting.Ambient = phase == "evening"
				and Color3.fromRGB(172, 148, 124) or Color3.fromRGB(188, 168, 142)
			Lighting.OutdoorAmbient = phase == "evening"
				and Color3.fromRGB(180, 158, 138) or Color3.fromRGB(202, 184, 158)
			Lighting.FogColor = phase == "evening"
				and Color3.fromRGB(252, 204, 166) or Color3.fromRGB(255, 222, 188)
		end
		if phase ~= lastPhase then
			lastPhase = phase
			ambiencePhase = phase
			applyPhase(phase)
		end
		task.wait(2)
	end
end)

---------------------------------------------------------------- PLAYER DATA
local store
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)

-- WAVE 3 save fuzz guard: every loaded field is type/finite/range checked.
-- Corrupt, old-version, huge, NaN or missing data can never crash load or
-- mint infinite money; unknown keys dropped, tiers clamp to real maxima,
-- a structurally bogus savedShift is discarded instead of resumed.
local HINT_KEYS = { welcome = true, firstShift = true, firstServe = true, firstFinish = true }
local function finiteNum(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function clampInt(v, lo, hi, fallback)
	if not finiteNum(v) then return fallback end
	return math.clamp(math.floor(v), lo, hi)
end
local function sanitizeSettings(raw)
	-- round8 accessibility: icons default ON, reduced motion,
	-- text scale, prompt key E/F/Q. Fuzz degrades to safe defaults.
	local out = { uiScale = 1, calm = false, contrast = false, detail = "balanced",
		icons = true, motion = false, textScale = 1, promptKey = "E" }
	if type(raw) == "table" then
		if finiteNum(raw.uiScale) then
			out.uiScale = raw.uiScale >= 1.22 and 1.3 or raw.uiScale >= 1.07 and 1.15 or 1
		end
		out.calm = raw.calm == true
		out.contrast = raw.contrast == true
		if raw.detail == "high" or raw.detail == "low" then out.detail = raw.detail end
		out.icons = raw.icons ~= false
		out.motion = raw.motion == true
		if finiteNum(raw.textScale) then
			out.textScale = raw.textScale >= 1.22 and 1.3 or raw.textScale >= 1.07 and 1.15 or 1
		end
		if raw.promptKey == "F" or raw.promptKey == "Q" then out.promptKey = raw.promptKey end
	end
	return out
end
local function sanitizeHints(raw)
	local out = {}
	if type(raw) == "table" then
		for k in pairs(HINT_KEYS) do if raw[k] == true then out[k] = true end end
	end
	return out
end

-- WORKB workers: hire/fire/assign stat-card crew. Bounded passive net
-- (payback ~4h, well under active play); wage shown, net = earn - wage,
-- best-role assignment +25 pct. Server-authoritative, persisted.
local WORKERS = {
	{ id = "w1", name = "Marco the Prepper", stars = 2, speed = 55, skill = 48, stamina = 70,
		cost = 2000, wage = 18, earn = 26, best = "Prep" },
	{ id = "w2", name = "Sofia the Baker", stars = 3, speed = 72, skill = 78, stamina = 64,
		cost = 6000, wage = 42, earn = 64, best = "Oven" },
	{ id = "w3", name = "Enzo the Maestro", stars = 5, speed = 90, skill = 94, stamina = 88,
		cost = 18000, wage = 110, earn = 175, best = "Counter" },
}
local WORKER_ROLES = { "Prep", "Oven", "Counter" }
local function workerNet(def, role)
	local earn = def.earn * (role == def.best and 1.25 or 1)
	return math.floor(earn + 0.5) - def.wage
end
local function sanitizeWorkers(raw)
	local out = {}
	if type(raw) == "table" then
		for _, def in ipairs(WORKERS) do
			local w = raw[def.id]
			if type(w) == "table" and w.hired == true then
				local role = def.best
				for _, r in ipairs(WORKER_ROLES) do if w.role == r then role = r end end
				out[def.id] = { hired = true, role = role }
			end
		end
	end
	return out
end

local function defaultData()
	return { coins = 350, level = 1, xp = 0, upgrades = { oven = 0, prep = 0, counter = 0, scooter = 0 }, -- CREW-A first buy: starter grant = Counter tier 1
		savedShift = nil, shiftsDone = 0, pizzasMade = 0,
		soundVolume = 0.8, soundMuted = false, perfectPizzas = 0, goalsDone = {},
		deliveries = 0, deliveriesToday = 0, deliveryDay = 0,
		contractDay = 0, contractDone = false,
		weeklyWeek = 0, weeklyProgress = 0, weeklyDone = false,
		settings = sanitizeSettings(nil), seenHints = {}, workers = {} }
end
local function loadData(player)
	local d = defaultData()
	if store then
		local ok, saved = pcall(function() return store:GetAsync("player_" .. player.UserId) end)
		-- accept current + older/missing version (migrate through the
		-- sanitizer); a bare data table with no wrapper also migrates
		local raw = nil
		if ok and type(saved) == "table" then
			raw = type(saved.data) == "table" and saved.data or saved
		end
		if type(raw) == "table" then
			d.coins = clampInt(raw.coins, 0, 10000000, 0)
			d.level = clampInt(raw.level, 1, 50, 1)
			d.xp = clampInt(raw.xp, 0, 100000, 0)
			d.upgrades = { oven = 0, prep = 0, counter = 0, scooter = 0 }
			if type(raw.upgrades) == "table" then
				for id, def in pairs(UPGRADES) do
					local t = raw.upgrades[id]
					d.upgrades[id] = (finiteNum(t) and t >= 0 and t <= #def.prices)
						and math.floor(t) or 0
				end
			end
			d.shiftsDone = clampInt(raw.shiftsDone, 0, 1000000, 0)
			d.pizzasMade = clampInt(raw.pizzasMade, 0, 1000000, 0)
			d.perfectPizzas = clampInt(raw.perfectPizzas, 0, 1000000, 0)
			d.deliveries = clampInt(raw.deliveries, 0, 1000000, 0)
			d.deliveriesToday = clampInt(raw.deliveriesToday, 0, CONFIG.DeliveryDailyCap, 0)
			d.deliveryDay = clampInt(raw.deliveryDay, 0, 100000, 0)
			d.contractDay = clampInt(raw.contractDay, 0, 100000, 0)
			d.contractDone = raw.contractDone == true
			d.weeklyWeek = clampInt(raw.weeklyWeek, 0, 100000, 0)
			d.weeklyProgress = clampInt(raw.weeklyProgress, 0, 32, 0)
			d.weeklyDone = raw.weeklyDone == true
			d.soundVolume = math.clamp(finiteNum(raw.soundVolume) and raw.soundVolume or 0.8, 0, 1)
			d.soundMuted = raw.soundMuted == true
			d.workers = sanitizeWorkers(raw.workers)
			d.settings = sanitizeSettings(raw.settings)
			d.seenHints = sanitizeHints(raw.seenHints)
			d.goalsDone = {}
			if type(raw.goalsDone) == "table" then
				for _, g in ipairs(GOALS) do
					if raw.goalsDone[g.id] == true then d.goalsDone[g.id] = true end
				end
			end
			d.savedShift = nil
			local sv = raw.savedShift
			if type(sv) == "table" and type(sv.shiftId) == "string" and SHIFT_BY_ID[sv.shiftId] then
				local shift = SHIFT_BY_ID[sv.shiftId]
				-- out-of-range served = corrupt: discard, never resume
				-- a minted near-complete shift with a huge banked pot
				local served = (finiteNum(sv.served) and sv.served >= 0
					and sv.served <= shift.pizzas - 1) and math.floor(sv.served) or -1
				if served >= 0 then
					d.savedShift = { shiftId = sv.shiftId, served = served,
						banked = clampInt(sv.banked, 0, served * 120, 0),
						gradeSum = math.clamp(finiteNum(sv.gradeSum) and sv.gradeSum or 0, 0, 100 * served),
						orderIndex = served + 1 }
				end
			end
		end
	end
	-- CREW-A first buy: pre-grant saves top up to cheapest upgrade
	if d.shiftsDone == 0 and d.upgrades.oven == 0 and d.upgrades.prep == 0
		and d.upgrades.counter == 0 and d.upgrades.scooter == 0 then
		d.coins = math.max(d.coins, UPGRADES.counter.prices[1])
	end
	return d
end
local function saveData(player)
	local pd = playerData[player]; if not pd or not store then return end
	local d = pd.data
	pcall(function()
		store:SetAsync("player_" .. player.UserId, { version = CONFIG.SaveVersion, data = {
			coins = d.coins, level = d.level, xp = d.xp, upgrades = d.upgrades,
			savedShift = d.savedShift, shiftsDone = d.shiftsDone, pizzasMade = d.pizzasMade,
			soundVolume = d.soundVolume, soundMuted = d.soundMuted,
			perfectPizzas = d.perfectPizzas, goalsDone = d.goalsDone,
			deliveries = d.deliveries, deliveriesToday = d.deliveriesToday,
			deliveryDay = d.deliveryDay, contractDay = d.contractDay,
			contractDone = d.contractDone, weeklyWeek = d.weeklyWeek,
			weeklyProgress = d.weeklyProgress, weeklyDone = d.weeklyDone,
			settings = d.settings, seenHints = d.seenHints, workers = d.workers } })
	end)
end
toast = function(player, msg) R.Toast:FireClient(player, msg) end
saveDataRef = saveData
-- Once-only onboarding hints (persisted; never re-teach a returning player)
local function hintOnce(player, key, msg)
	local pd = playerData[player]
	if not pd or pd.data.seenHints[key] then return false end
	pd.data.seenHints[key] = true
	toast(player, msg)
	saveData(player)
	return true
end
local function nextGoal(d)
	for _, g in ipairs(GOALS) do
		if not d.goalsDone[g.id] then
			return { id = g.id, label = g.label, reward = g.reward,
				progress = math.min(d[g.stat] or 0, g.need), need = g.need }
		end
	end
	return nil
end
local function checkGoals(player)
	local pd = playerData[player]
	if not pd then return nil end
	local earned = nil
	for _, g in ipairs(GOALS) do
		if not pd.data.goalsDone[g.id] and (pd.data[g.stat] or 0) >= g.need then
			pd.data.goalsDone[g.id] = true
			pd.data.coins += g.reward
			earned = g
			toast(player, string.format("GOAL DONE: %s (+%d coins)", g.label, g.reward))
		end
	end
	return earned
end
local function celebrateNpcs(owner, seconds, roles)
	local untilT = tick() + (seconds or 3)
	for _, n in ipairs(npcs) do
		if (owner == nil or n.owner == owner) and (not roles or roles[n.role]) then
			n.celebrateUntil = untilT
		end
	end
end

celebrateNpcsRef = celebrateNpcs
checkGoalsRef = checkGoals

---------------------------------------------------------------- CO-OP (round 5, flag OFF)
-- Two cooks, one station: partner shares the owner's station object
-- (orders/prep/oven/pass/banked). Canvas sync = sequenced stroke
-- entries (sauce/cheese quantized points, topping placements, stage
-- events) batched to every member incl. sender; late join =
-- checkpoint snapshot (prep stage/grades/points/placed) + bounded
-- log replay. Solo unchanged with flag off: no log, no batch, invite
-- refused. Owner gear governs the station (bake time/oven slots/
-- prep radius/tips); pay splits at finish; finish is owner-only.
local function coopEnabled()
	local o = Workspace:GetAttribute("CoopEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Coop.Enabled == true
end
local function coopMembers(st)
	local out = {}
	if st and st.members then
		-- owner first, then partner (deterministic pay remainder)
		if st.owner and st.members[st.owner] then table.insert(out, st.owner) end
		for m in pairs(st.members) do
			if m ~= st.owner then table.insert(out, m) end
		end
	end
	return out
end
-- ROUND 7 invite lifecycle: purge expired once + notify both sides;
-- one outgoing per owner, one pending per target (stored on target pd).
local function purgeCoopInvites()
	local now = tick()
	for target, td in pairs(playerData) do
		local inv = td.coopInvite
		if inv and now >= inv.expires then
			td.coopInvite = nil
			if toast then toast(target, "Co-op invite from " .. inv.from.Name .. " expired.") end
			if toast and playerData[inv.from] then
				toast(inv.from, "Co-op invite to " .. target.Name .. " expired - invite again if you still want a second cook.")
			end
		end
	end
end
local function coopOutgoingFor(player)
	for target, td in pairs(playerData) do
		if td.coopInvite and td.coopInvite.from == player then
			return target, td.coopInvite
		end
	end
	return nil, nil
end
local function coopSpamToast(player, pd, msg)
	if tick() - (pd.lastCoopToastAt or 0) < 2 then return end
	pd.lastCoopToastAt = tick()
	toast(player, msg)
end
local function quantizePoints(points)
	local out = {}
	local capped = math.min(#points, 640)
	for i = 1, capped do
		local v = tonumber(points[i]) or 0
		if v ~= v then v = 0 end
		out[i] = math.floor(math.clamp(v, -1.2, 1.2) * 100 + 0.5) / 100
	end
	return out
end
local function coopSnapshotOf(st)
	local p = st.prep
	local placed = {}
	if p then
		for i, pl in ipairs(p.placed) do
			placed[i] = { type = pl.type, u = pl.u, v = pl.v }
		end
	end
	return { seq = st.coopSeq or 0, served = st.served, banked = st.banked,
		orderIndex = st.orderIndex,
		prep = p and { stage = p.stage, orderIndex = p.order.index,
			recipeId = p.order.recipeId, grades = p.grades,
			sauceCov = p.sauceCov, cheeseCov = p.cheeseCov,
			saucePoints = p.saucePoints, cheesePoints = p.cheesePoints,
			placed = placed, boxed = p.boxed } or nil }
end
local function coopCheckpoint(st)
	st.coopSnapshot = coopSnapshotOf(st)
	st.coopSnapshotSeq = st.coopSeq or 0
	st.coopLog = {}
	st.coopCompactions = (st.coopCompactions or 0) + 1
end
local function coopFlush(st)
	if not st.coopPending or #st.coopPending == 0 then return end
	local batch = st.coopPending
	st.coopPending = {}
	for start = 1, #batch, CONFIG.Coop.StrokeBatchMax do
		local strokes = {}
		for i = start, math.min(#batch, start + CONFIG.Coop.StrokeBatchMax - 1) do
			table.insert(strokes, batch[i])
		end
		for _, m in ipairs(coopMembers(st)) do
			R.PizzaStrokeBatch:FireClient(m,
				{ shiftId = st.shift.id, slot = st.slot, strokes = strokes })
		end
	end
end
local function coopRecord(st, entry)
	if not coopEnabled() or not st then return false end
	st.coopSeq = (st.coopSeq or 0) + 1
	entry[1] = st.coopSeq
	st.coopLog = st.coopLog or {}
	st.coopPending = st.coopPending or {}
	table.insert(st.coopLog, entry)
	table.insert(st.coopPending, entry)
	if #st.coopLog > CONFIG.Coop.StrokeLogMax then coopCheckpoint(st) end
	if #st.coopPending >= CONFIG.Coop.StrokeBatchMax then coopFlush(st) end
	return true
end
task.spawn(function()
	while true do
		task.wait(CONFIG.Coop.StrokeBatchInterval)
		if coopEnabled() then
			local seen = {}
			for _, pd in pairs(playerData) do
				local st = pd.station
				if st and not seen[st] then
					seen[st] = true
					coopFlush(st)
				end
			end
		end
	end
end)
local function coopSendAll(st)
	for _, m in ipairs(coopMembers(st)) do sendState(m) end
end

---------------------------------------------------------------- SHIFT STATE
local slots = {}
local function allocSlot()
	for i = 1, 32 do if not slots[i] then return i end end
	return nil
end
local function slotCenter(i) return Vector3.new(2400 + (i % 8) * 420, 0, 2400 + math.floor((i - 1) / 8) * 420) end

local function makeOrders(shift, seedSalt)
	local r = Random.new(9000 + shift.pizzas * 131 + (seedSalt or 0))
	local orders = {}
	for i = 1, shift.pizzas do
		local recipe = RECIPES[r:NextInteger(1, #RECIPES)]
		orders[i] = { index = i, recipeId = recipe.id, delivery = r:NextNumber() < 0.3,
			patience = shift.patience * r:NextNumber(0.9, 1.15) }
	end
	return orders
end
local function newPizza(order)
	return { order = order, stage = "dough", grades = {}, placed = {},
		sauceCov = 0, cheeseCov = 0, bakeFrac = 0, bakeStart = nil, slot = nil, boxed = false }
end
local function currentOrder(st) return st.orders[st.orderIndex] end
local function ensurePrep(st)
	if not st.prep and currentOrder(st) and st.served + (#st.oven) + (#st.pass) < #st.orders then
		local idx = st.nextPrepIndex
		if idx <= #st.orders then
			st.prep = newPizza(st.orders[idx]); st.nextPrepIndex = idx + 1
			st.orders[idx].startedAt = tick()
		end
	end
end

local function shiftRows(pd)
	local rows = {}
	for _, s in ipairs(SHIFTS) do
		if CONFIG.EnabledTiers[s.tier] then
			local saved = pd.data.savedShift
			table.insert(rows, { id = s.id, tier = s.tier, name = s.name, pizzas = s.pizzas,
				pay = s.pay, level = s.level, blurb = s.blurb, locked = pd.data.level < s.level,
				savedDone = (saved and saved.shiftId == s.id) and saved.served or nil,
				})
		end
	end
	return rows
end
local function pizzaPayload(p, withPoints)
	if not p then return nil end
	local recipe = RECIPE_BY_ID[p.order.recipeId]
	local need = {}
	for t, n in pairs(recipe.tops) do
		local have = 0
		for _, pl in ipairs(p.placed) do if pl.type == t then have += 1 end end
		table.insert(need, { type = t, label = TOPPINGS[t].label, need = n, have = have })
	end
	table.sort(need, function(a, b) return a.type < b.type end)
	local out = { stage = p.stage, recipeId = recipe.id, recipeName = recipe.name, price = recipe.price,
		delivery = p.order.delivery, orderIndex = p.order.index, grades = p.grades,
		sauceCov = p.sauceCov, cheeseCov = p.cheeseCov, bakeFrac = p.bakeFrac,
		placed = p.placed, need = need, boxed = p.boxed }
	if withPoints then
		out.saucePoints = p.saucePoints
		out.cheesePoints = p.cheesePoints
	end
	return out
end
local lastSeasonalSyncAt = 0
sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local pd = playerData[player]; if not pd then return end
	if syncSeasonalDecor and tick() - lastSeasonalSyncAt > 2 then
		lastSeasonalSyncAt = tick(); syncSeasonalDecor()
	end
	local st = pd.station
	local payload = {
		coins = pd.data.coins, level = pd.data.level, xp = pd.data.xp, xpNext = xpForNext(pd.data.level),
		upgrades = pd.data.upgrades, upgradeDefs = UPGRADES, shifts = shiftRows(pd),
		location = st and "station" or "hub", hubPos = { x = 0, z = 48 }, shopPos = CONFIG.ShopPos,
		pizzasMade = pd.data.pizzasMade, shiftsDone = pd.data.shiftsDone,
		sound = { volume = pd.data.soundVolume, muted = pd.data.soundMuted },
		goal = nextGoal(pd.data), perfectPizzas = pd.data.perfectPizzas, workers = pd.data.workers,
		contract = contractFor(pd.data), weekly = weeklyFor(pd.data),
		prestige = prestigeFor(pd.data),
		seasonal = { enabled = seasonalEnabled(), name = CONFIG.Seasonal.Name },
		seasonal2 = { enabled = seasonal2Enabled(), name = CONFIG.Seasonal2.Name },
		achievements = achievementsState(pd.data),
		ambience = ambienceState(),
		settings = pd.data.settings,
		vehicle = VEH.stateFor and VEH.stateFor(player) or nil,
		deliveries = pd.data.deliveries,
		delivery = pd.deliverySpot and { x = pd.deliverySpot.x, z = pd.deliverySpot.z,
			label = pd.deliverySpot.label, left = deliveryLeft(pd) } or nil,
		queue = queueInfo(player), capacity = capacityInfo(),
		coop = (function()
			if coopEnabled() then purgeCoopInvites() end
			local names = {}
			if st then
				for _, m in ipairs(coopMembers(st)) do table.insert(names, m.Name) end
			end
			local inv = pd.coopInvite
			local pending = nil
			if inv and inv.expires > tick() then
				pending = { from = inv.from.Name, jobTitle = inv.shiftName,
					expiresIn = math.max(0, math.ceil(inv.expires - tick())) }
			end
			local outTarget, outInv = coopOutgoingFor(player)
			local outgoing = nil
			if outTarget then
				outgoing = { to = outTarget.Name,
					expiresIn = math.max(0, math.ceil(outInv.expires - tick())) }
			end
			local candidates = {}
			if coopEnabled() and st and st.owner == player
				and #coopMembers(st) < CONFIG.Coop.MaxMembers then
				local others = {}
				for other in pairs(playerData) do
					if other ~= player then others[#others + 1] = other end
				end
				table.sort(others, function(a, b) return a.Name < b.Name end)
				for _, other in ipairs(others) do
					if #candidates >= CONFIG.Coop.MaxCandidates then break end
					local od = playerData[other]
					local reason, eligible = "ready", true
					if od.station then reason, eligible = "on a shift", false
						elseif od.data.level < st.shift.level then
						reason, eligible = "needs Lv " .. st.shift.level, false
					elseif od.coopInvite then reason, eligible = "invite pending", false
					end
					candidates[#candidates + 1] = { name = other.Name,
						level = od.data.level, eligible = eligible, reason = reason }
				end
			end
			local out = { enabled = coopEnabled(),
				isOwner = st ~= nil and st.owner == player,
				members = names, crew = st and #coopMembers(st) or 0,
				maxCrew = CONFIG.Coop.MaxMembers,
				paySplit = CONFIG.Coop.PaySplit,
				pendingInvite = pending, outgoingInvite = outgoing,
				candidates = candidates,
				canInvite = st ~= nil and st.owner == player
					and #coopMembers(st) < CONFIG.Coop.MaxMembers
					and not st.finished,
				canLeaveCrew = st ~= nil and #coopMembers(st) > 1,
				inviteFrom = pending and pending.from or nil }
			if st and pd.coopCatchup then
				-- deep2: snapshot was one-shot; an intermediate sendState
				-- (worker tick/toast) could consume it before the client
				-- applied it. Send on 3 consecutive states; client dedupes.
				pd.coopCatchup = (type(pd.coopCatchup) == "number" and pd.coopCatchup - 1) or 2
				if pd.coopCatchup <= 0 then pd.coopCatchup = nil end
				if not st.coopSnapshot then coopCheckpoint(st) end
				out.snapshot = st.coopSnapshot
				out.snapshotSeq = st.coopSnapshotSeq or 0
				out.seq = st.coopSeq or 0
				out.log = st.coopLog or {}
				out.compactions = st.coopCompactions or 0
			end
			return out
		end)(),
		fresh = pd.data.pizzasMade == 0 and pd.data.shiftsDone == 0 and pd.data.savedShift == nil,
	}
	if st then
		local queue = {}
		for i = st.orderIndex, math.min(#st.orders, st.orderIndex + CONFIG.QueueVisible - 1) do
			local o = st.orders[i]
			table.insert(queue, { index = i, recipeName = RECIPE_BY_ID[o.recipeId].name,
				delivery = o.delivery, patienceLeft = math.max(0, o.patienceLeft or o.patience),
				patience = o.patience })
		end
		local oven = {}
		for slot, p in pairs(st.oven) do
			local frac = p.bakeStart and (tick() - p.bakeStart) / st.bakeTime or 0
			local gw = GOLDEN[pd.data.upgrades.oven] or GOLDEN[0]
			oven[slot] = { slot = slot, bakeFrac = frac, recipeName = RECIPE_BY_ID[p.order.recipeId].name,
				orderIndex = p.order.index, goldenLo = gw[1], goldenHi = gw[2] }
		end
		local pass = {}
		for i, p in ipairs(st.pass) do pass[i] = pizzaPayload(p) end
		payload.station = { slot = st.slot, shiftId = st.shift.id, shiftName = st.shift.name,
			tier = st.shift.tier, total = #st.orders, served = st.served, banked = st.banked,
			avgGrade = st.served > 0 and st.gradeSum / st.served or 0,
			rush = tick() < st.rushUntil, queue = queue, prep = pizzaPayload(st.prep),
			oven = oven, ovenSlots = ovenSlots((playerData[st.owner] or pd).data.upgrades.oven), pass = pass,
			bakeTime = st.bakeTime, pos = { x = st.center.X, z = st.center.Z } }
	end
	R.StateUpdate:FireClient(player, payload)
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
			warn("[state-safety] Pizza sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = {}, shifts = (function() local ok, rows = pcall(function() local rows = {} for _, s in ipairs(SHIFTS) do if CONFIG.EnabledTiers[s.tier] then rows[#rows+1] = { id = s.id, tier = s.tier, name = s.name, pizzas = s.pizzas, pay = s.pay, level = s.level, blurb = s.blurb, locked = false } end end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), job = nil, location = "hub", jobsDone = 0,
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

local function teleport(player, pos)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp then
		pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero end) -- DEEP6 anti-fling
		pcall(function() hrp.AssemblyAngularVelocity = Vector3.zero end)
		hrp.CFrame = CFrame.new(pos)
	end
end
-- DEEP5 fall rescue (Pizza was the only game without one): falling
-- through / respawning into the void returns you to your station
-- entry (shift kept) or the hub spawn. Checked every 0.5s.
task.spawn(function()
	while true do
		task.wait(0.5)
		for player, pd in pairs(playerData) do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp.Position.Y < -10 then
				if pd.station then
					teleport(player, pd.station.center + pd.station.refs.spawnPos)
				else
					teleport(player, CONFIG.HubSpawn)
				end
				toast(player, "Back on solid ground - your shift progress is kept.")
			end
		end
	end
end)
local function teardownStation(player)
	local pd = playerData[player]; if not pd or not pd.station then return end
	local st = pd.station
	slots[st.slot] = nil
	if st.folder then st.folder:Destroy() end
	-- detach every member (co-op partner returns to hub with owner)
	for _, m in ipairs(coopMembers(st)) do
		local md = playerData[m]
		if md and md.station == st then md.station = nil end
	end
	pd.station = nil
	processQueue() -- a freed station admits the queue head immediately
end
local function persistShiftProgress(player)
	local pd = playerData[player]; local st = pd and pd.station
	if not st then return end
	if st.owner ~= player then return end -- only owner snapshots shared progress
	if st.served >= #st.orders then pd.data.savedShift = nil
	else
		pd.data.savedShift = { shiftId = st.shift.id, served = st.served, banked = st.banked,
			gradeSum = st.gradeSum, orderIndex = st.orderIndex }
	end
	saveData(player)
end
local function transitionBlocked(player, pd)
	local now = tick()
	if pd.transitioning or (pd.lastTransitionAt and now - pd.lastTransitionAt < CONFIG.TransitionCooldown) then
		if not pd.transitionToastAt or now - pd.transitionToastAt > 3 then
			pd.transitionToastAt = now
			toast(player, "One sec - the kitchen is resetting your station.")
		end
		return true
	end
	pd.lastTransitionAt = now
	return false
end
leaveShiftFn = function(player, silent)
	local pd = playerData[player]
	if not pd then return end
	if not pd.station then if not silent then toast(player, "No shift running - tap TAKE A JOB to start one.") end; return end
	if transitionBlocked(player, pd) and not silent then return end
	local st = pd.station
	local members = coopMembers(st)
	if #members > 1 and st.owner ~= player then
		-- partner leaves: detach, station stays, partner save untouched
		st.members[player] = nil
		pd.station = nil
		teleport(player, CONFIG.HubSpawn)
		if not silent then toast(player, "Left the co-op station. Your own saved shift is untouched.") end
		toast(st.owner, player.Name .. " left the station -- solo from here.")
		sendState(player); sendState(st.owner)
		return
	end
	if #members > 1 and st.owner == player then
		-- owner leaves: promote partner, progress becomes theirs
		local partner
		for _, m in ipairs(members) do if m ~= player then partner = m end end
		st.members[player] = nil
		st.owner = partner
		pd.station = nil
		pd.data.savedShift = nil -- no duplicate resume copy for the leaver
		teleport(player, CONFIG.HubSpawn)
		if not silent then toast(player, "Handed the station to " .. partner.Name .. ".") end
		toast(partner, "You are station owner now -- finish or leave to save progress.")
		persistShiftProgress(partner)
		sendState(player); sendState(partner)
		return
	end
	persistShiftProgress(player)
	teardownStation(player)
	teleport(player, CONFIG.HubSpawn)
	if not silent then toast(player, "Back at the hub. Shift progress saved - retake it to resume.") end
	sendState(player)
end

takeShift = function(player, shiftId, fromQueue)
	local pd = playerData[player]
	if not pd then return end
	-- CrewA: delivery clears only once the station build succeeds
	-- (below); a locked/queued/failed shift tap used to silently
	-- cancel an active on-foot delivery.
	if pd.station then toast(player, "You are already on a shift - LEAVE first to pick another."); return end
	local shift = SHIFT_BY_ID[shiftId]
	if not shift or not CONFIG.EnabledTiers[shift.tier] then toast(player, "That shift is not available."); return end
	if pd.data.level < shift.level then toast(player, "Reach level " .. shift.level .. " for " .. shift.name .. "."); return end
	if not fromQueue then
		local qi = queueIndex(player)
		if qi and stationQueue[qi].id == shiftId then
			removeFromQueue(player)
			for _, e in ipairs(stationQueue) do sendState(e.player) end -- positions shifted
			toast(player, "Left the line for " .. shift.name .. " - pick any shift in TAKE A JOB.")
			sendState(player); return
		end
		if not canAdmit(shift.tier) then
			enqueue(player, shiftId, shift.tier, shift.name); return
		end
	end
	removeFromQueue(player) -- admitted (directly or from queue): no longer waiting
	if not fromQueue and transitionBlocked(player, pd) then return end
	if fromQueue then pd.lastTransitionAt = tick() end
	pd.transitioning = true
	-- DEEP6: build+verify before teleport, retry once in a fresh slot
	-- (Painting parity). Was unprotected: a build error wedged
	-- pd.transitioning=true forever (every later shift refused),
	-- leaked the half-built folder, and left world/OFF pointing at
	-- the dead station for every later builder.
	local slot, center, folder, refs, disp, before
	for attempt = 1, 2 do
		slot = allocSlot()
		if not slot then pd.transitioning = false; toast(player, "All kitchen stations are busy right now."); return end
		slots[slot] = true -- reserve during build (allocSlot alone did not)
		center = slotCenter(slot)
		folder = model(world, "Station_" .. slot .. "_" .. shift.id)
		before = partCount
		setOff(center.X, center.Z); world = folder
		currentStationOwner = player
		local okB, built = pcall(buildStation, folder, shift.name)
		currentStationOwner = nil
		world = worldRoot; setOff(0, 0)
		refs = okB and built or nil
		local okD, builtDisp = false, nil
		if refs and refs.spawnPos and refs.prepPos and partCount - before >= 200 then
			okD, builtDisp = pcall(buildPizzaDisplay, folder, center + refs.prepPos)
		end
		if okD and builtDisp then disp = builtDisp; break end
		warn("station build failed", shift.id, "attempt", attempt, built)
		if folder then folder:Destroy() end
		slots[slot] = nil
		folder, refs, disp = nil, nil, nil
		if attempt == 1 then
			toast(player, "That station hit a snag building -- rebuilding it for you...")
		else
			pd.transitioning = false
			toast(player, "ERROR: " .. shift.name .. " failed to build twice. You are still at the hub -- pick another shift or try again.")
			processQueue()
			return
		end
	end
	local saved = pd.data.savedShift
	local resumed = saved and saved.shiftId == shift.id
	local patienceMult = 1 + (pd.data.upgrades.counter >= 3 and 0.85 or pd.data.upgrades.counter == 2 and 0.55 or pd.data.upgrades.counter == 1 and 0.25 or 0)
	local orders = makeOrders(shift, player.UserId % 997)
	for _, o in ipairs(orders) do o.patience = o.patience * patienceMult; o.patienceLeft = o.patience end
	local st = { slot = slot, center = center, folder = folder, refs = refs, display = disp,
		shift = shift, orders = orders, served = resumed and saved.served or 0,
		banked = resumed and saved.banked or 0, gradeSum = resumed and saved.gradeSum or 0,
		orderIndex = resumed and saved.orderIndex or 1, prep = nil, oven = {}, pass = {},
		bakeTime = BAKE_TIME[pd.data.upgrades.oven], rushUntil = 0, rushFired = {},
		startedAt = tick(), owner = player, members = { [player] = true },
		coopSeq = 0, coopLog = {}, coopPending = {}, contrib = {} }
	st.nextPrepIndex = st.orderIndex
	if pd.deliverySpot then pd.deliverySpot = nil; CONFIG.refreshDeliveryRing() end
	pd.station = st; slots[slot] = st
	local okP, errP = pcall(function() ensurePrep(st); refreshPizzaDisplay(disp, st.prep) end)
	if not okP then -- DEEP6: never wedge transitioning / leak station
		warn("station prep failed", shift.id, errP)
		pd.station = nil; slots[slot] = nil
		if folder then folder:Destroy() end
		pd.transitioning = false
		toast(player, "ERROR: station prep failed -- you are still at the hub, try the shift again.")
		processQueue(); return
	end
	teleport(player, center + refs.spawnPos)
	if partCount - before > CONFIG.PartBudgetStation then
		print("PARTBUDGET WARNING station " .. (partCount - before))
	end
	print(string.format("SITESTATS shift=%s slot=%d parts=%d resumed=%s served=%d",
		shift.id, slot, partCount - before, tostring(resumed == true), st.served))
	if resumed then
		toast(player, string.format("Resumed %s at %d/%d served (banked %d) - ticket up! Toss the dough.",
			shift.name, st.served, #st.orders, st.banked))
	elseif pd.data.pizzasMade == 0 and hintOnce(player, "firstShift",
		"First shift! Click the pizza in the GREEN zone x3, drag sauce spiral, scatter cheese, place toppings, oven, box, serve.") then
		-- hint toast above is the start message this once
	else
		toast(player, "Started " .. shift.name .. " - ticket up! Toss the dough.")
	end
	pd.transitioning = false
	sendState(player)
end

local function finishShift(player)
	local pd = playerData[player]; local st = pd and pd.station
	if not st then if pd then toast(player, "No shift running - tap TAKE A JOB to start one.") end; return end
	if st.owner ~= player then
		toast(player, "Only the station owner (" .. st.owner.Name .. ") can finish the shift.")
		return
	end
	if st.finished then return end -- ROUND 6: double-finish can never double-pay
	if st.served < #st.orders then
		toast(player, string.format("Shift not done: %d/%d pizzas served.", st.served, #st.orders)); return
	end
	if transitionBlocked(player, pd) then return end
	local avg = st.gradeSum / math.max(1, st.served)
	local bonus = math.floor(st.shift.pay * (0.55 + 0.45 * avg / 100))
	local total = st.banked + bonus
	st.finished = true
	local members = coopMembers(st)
	coopFlush(st)
	-- pay split: equal default, contribution weights by pizzas served;
	-- remainder to owner so shares sum exactly. Solo = unchanged.
	local shares = {}
	if #members <= 1 then
		shares[player] = total
	else
		local weights, wsum = {}, 0
		for _, m in ipairs(members) do
			weights[m] = CONFIG.Coop.PaySplit == "contribution"
				and (st.contrib[m] or 0) or 1
			wsum += weights[m]
		end
		if wsum <= 0 then
			for _, m in ipairs(members) do weights[m] = 1 end
			wsum = #members
		end
		local paid = 0
		for _, m in ipairs(members) do
			shares[m] = math.floor(total * weights[m] / wsum)
			paid += shares[m]
		end
		shares[player] += total - paid
	end
	local xpGain = math.floor(st.shift.pizzas * 10 * (0.7 + avg / 200))
	for _, m in ipairs(members) do
		local md = playerData[m]
		if md then
			local contractPay = contractsOnFinish(md.data, st, avg)
			md.data.coins += (shares[m] or 0) + contractPay
			if contractPay > 0 then
				toast(m, "Contract bonus +" .. contractPay .. " coins (daily/weekly).")
			end
			md.data.shiftsDone += 1
			if m == player then md.data.savedShift = nil end
			checkGoals(m)
			md.data.xp = math.clamp(md.data.xp + xpGain, 0, 100000)
			for _ = 1, 60 do
				if md.data.xp < xpForNext(md.data.level) then break end
				md.data.xp -= xpForNext(md.data.level); md.data.level += 1
				toast(m, "Level up! You are now level " .. md.data.level .. ".")
			end
			saveData(m)
		end
	end
	teardownStation(player)
	for _, m in ipairs(members) do teleport(m, CONFIG.HubSpawn) end
	celebrateNpcs(nil, 3.5, { queue = true, diner = true, customer = true })
	for _, m in ipairs(members) do
		toast(m, string.format("%s complete! Avg grade %d, banked %d + bonus %d = %d coins%s.",
			st.shift.name, math.floor(avg), st.banked, bonus, shares[m] or 0,
			#members > 1 and (" (co-op split of " .. total .. ", " .. CONFIG.Coop.PaySplit .. ")") or ""))
		sendState(m)
	end
	if pd.data.shiftsDone == 1 then
		task.delay(4.5, function()
			hintOnce(player, "firstFinish", "Shift paid! Open UPGRADES - oven tier 2 bakes two at once. Tap TAKE A JOB for your next shift (level 2 unlocks Dinner Rush).")
		end)
	end
	sendState(player)
end

---------------------------------------------------------------- GRADING
-- Round 4: math.max(lo, NaN) is NaN in Luau, so a NaN quality/u/v from
-- the client poisoned grades -> pay -> coins. Clamp is finite-safe now.
local function clamp(v, lo, hi)
	if type(v) ~= "number" or v ~= v then return lo end
	return math.max(lo, math.min(hi, v))
end
local function coverageGrade(points, radius, ideal)
	local N = 26
	local covered, total = 0, 0
	local sectors = { 0, 0, 0, 0, 0, 0, 0, 0 }
	local sectorTotal = { 0, 0, 0, 0, 0, 0, 0, 0 }
	local pts = {}
	local capped = math.min(#points, 640) -- spam/perf cap; client sends ~220 max
	for i = 1, capped - 1, 2 do
		local u, v = tonumber(points[i]), tonumber(points[i + 1])
		if u and v and u == u and v == v and math.abs(u) < 1e6 and math.abs(v) < 1e6 then
			table.insert(pts, { clamp(u, -1.2, 1.2), clamp(v, -1.2, 1.2) })
		end
	end
	if #pts == 0 then return 0, 0, 0, 0 end
	for ix = 0, N - 1 do for iy = 0, N - 1 do
		local u = -1 + (ix + 0.5) * 2 / N
		local v = -1 + (iy + 0.5) * 2 / N
		local rr = math.sqrt(u * u + v * v)
		if rr <= 0.94 then
			total += 1
			local sec = math.floor((math.atan2(v, u) + math.pi) / (math.pi / 4)) % 8 + 1
			sectorTotal[sec] += 1
			for _, p in ipairs(pts) do
				local du, dv = u - p[1], v - p[2]
				if du * du + dv * dv <= radius * radius then
					covered += 1; sectors[sec] += 1; break
				end
			end
		end
	end end
	local cov = covered / math.max(1, total)
	local spill = 0
	for _, p in ipairs(pts) do
		if math.sqrt(p[1] ^ 2 + p[2] ^ 2) > 0.9 then spill += 1 end
	end
	spill = spill / #pts
	local mean, var = 0, 0
	for s = 1, 8 do mean += sectors[s] / math.max(1, sectorTotal[s]) end
	mean /= 8
	for s = 1, 8 do local d = sectors[s] / math.max(1, sectorTotal[s]) - mean; var += d * d end
	local even = clamp(1 - math.sqrt(var / 8) * 2.2, 0, 1)
	local grade = clamp(100 - math.abs(cov - ideal) * 230 - spill * 35 - (1 - even) * 28, 5, 100)
	return cov, spill, even, grade
end
local function toppingGrade(pizza)
	local recipe = RECIPE_BY_ID[pizza.order.recipeId]
	local countScore, kinds, wrong = 0, 0, 0
	for t, n in pairs(recipe.tops) do
		kinds += 1
		local have = 0
		for _, pl in ipairs(pizza.placed) do if pl.type == t then have += 1 end end
		countScore += math.max(0, 1 - math.abs(have - n) / math.max(1, n))
	end
	countScore = kinds > 0 and countScore / kinds or 1
	for _, pl in ipairs(pizza.placed) do if not recipe.tops[pl.type] then wrong += 1 end end
	local sectors = { 0, 0, 0, 0, 0, 0, 0, 0 }
	for _, pl in ipairs(pizza.placed) do
		local sec = math.floor((math.atan2(pl.v, pl.u) + math.pi) / (math.pi / 4)) % 8 + 1
		sectors[sec] += 1
	end
	local mean = #pizza.placed / 8
	local var = 0
	for s = 1, 8 do var += (sectors[s] - mean) ^ 2 end
	local even = clamp(1 - math.sqrt(var / 8) / math.max(1, mean) * 0.85, 0, 1)
	local minDist = 9
	for i = 1, #pizza.placed do for j = i + 1, #pizza.placed do
		local a, b = pizza.placed[i], pizza.placed[j]
		local d = math.sqrt((a.u - b.u) ^ 2 + (a.v - b.v) ^ 2)
		if d < minDist then minDist = d end
	end end
	local cluster = #pizza.placed > 1 and clamp(minDist / 0.22, 0, 1) or 1
	local rim = 0
	for _, pl in ipairs(pizza.placed) do
		if math.sqrt(pl.u ^ 2 + pl.v ^ 2) > 0.88 then rim += 1 end
	end
	local grade = clamp(countScore * 55 + even * 25 + cluster * 20 - wrong * 7 - rim * 2, 5, 100)
	return grade, even, cluster
end
local function bakeGrade(frac, ovenTier)
	local g = GOLDEN[ovenTier] or GOLDEN[0]
	if frac >= g[1] and frac <= g[2] then return 100 end
	if frac < g[1] then return clamp(100 - (g[1] - frac) * 260, 5, 100) end
	return clamp(100 - (frac - g[2]) * 300, 5, 100)
end
local function overallGrade(p)
	local g = p.grades
	return (g.dough or 60) * 0.14 + (g.sauce or 60) * 0.18 + (g.cheese or 60) * 0.16
		+ (g.toppings or 60) * 0.24 + (g.bake or 60) * 0.20 + (g.box or 70) * 0.08
end

local function servePizza(player, st, idx)
	local pd = playerData[st.owner] or playerData[player] -- owner gear governs
	local p = st.pass[idx]
	if not p then toast(player, "Nothing at the pass to serve - box a pizza first."); return end
	if not p.boxed then toast(player, "Box it first - fold the flaps, then serve."); return end
	table.remove(st.pass, idx)
	local grade = overallGrade(p)
	local recipe = RECIPE_BY_ID[p.order.recipeId]
	local patienceFrac = clamp((p.order.patienceLeft or 0) / math.max(1, p.order.patience), 0, 1)
	local tip = recipe.price * (grade / 100) * (0.25 + patienceFrac * 0.75)
	if tick() < st.rushUntil then
		tip *= CONFIG.RushTipMult
		if seasonalEnabled() then tip *= CONFIG.Seasonal.RushTipMult end
	end
	if p.order.delivery then
		tip *= 1 + (pd.data.upgrades.scooter >= 2 and 1.5 or pd.data.upgrades.scooter == 1 and 0.7 or 0)
	end
	tip *= 1 + (pd.data.upgrades.scooter >= 2 and 0.2 or pd.data.upgrades.scooter == 1 and 0.1 or 0)
	if pd.data.upgrades.counter >= 3 then tip *= 1.25
	elseif pd.data.upgrades.counter >= 2 then tip *= 1.15 end
	local regularBonus = (st.served + 1) % 4 == 0 and 15 or 0
	local earned = math.floor(recipe.price * (0.45 + 0.55 * grade / 100) + tip) + regularBonus
	st.banked += earned; st.gradeSum += grade; st.served += 1
	st.contrib = st.contrib or {}
	st.contrib[player] = (st.contrib[player] or 0) + 1
	for _, m in ipairs(coopMembers(st)) do
		local md = playerData[m]
		if md then
			md.data.pizzasMade += 1
			if grade >= 90 then md.data.perfectPizzas += 1 end
			checkGoals(m)
		end
	end
	celebrateNpcs(player, 2.2, { queue = true })
	st.orderIndex = st.served + 1
	local stars = grade >= 92 and "***** PERFECT" or grade >= 82 and "****" or grade >= 70 and "***" or grade >= 55 and "**" or "*"
	toast(player, string.format("%s served! Grade %d %s  +%d coins (banked %d)",
		recipe.name, math.floor(grade), stars, earned, st.banked))
	local gg = p.grades
	toast(player, string.format("Breakdown: dough %d - sauce %d - cheese %d - toppings %d - bake %d - box %d",
		math.floor(gg.dough or 60), math.floor(gg.sauce or 60), math.floor(gg.cheese or 60),
		math.floor(gg.toppings or 60), math.floor(gg.bake or 60), math.floor(gg.box or 70)))
	R.PizzaFX:FireAllClients(player, "serve", earned, math.floor(grade),
		{ dough = gg.dough, sauce = gg.sauce, cheese = gg.cheese,
			toppings = gg.toppings, bake = gg.bake, box = gg.box })
	if regularBonus > 0 then toast(player, "A regular loved that one - +15 bonus coins!") end
	if st.served >= #st.orders then
		toast(player, "All pizzas served! Hit FINISH SHIFT to collect pay.")
	else
		ensurePrep(st)
	end
	persistShiftProgress(st.owner)
	if playerData[player] and playerData[player].data.pizzasMade == 1 then
		task.delay(4.5, function()
			hintOnce(player, "firstServe", "First pizza served! While the next one bakes, start prepping the one after - that's how you beat the queue.")
		end)
	end
end

local function pizzaAction(player, action, data)
	local pd = playerData[player]; local st = pd and pd.station
	if not st then
		if pd and (not pd.actionToastAt or tick() - pd.actionToastAt > 6) then
			pd.actionToastAt = tick()
			toast(player, "Start a shift first - tap TAKE A JOB.")
		end
		return
	end
	if type(action) ~= "string" then
		toast(player, "Use the prep panel buttons - toss, sauce, cheese, toppings, oven.")
		return
	end
	data = type(data) == "table" and data or {}
	-- spam guard: identical duplicate actions inside 0.15s are dropped
	-- (signature includes slot/index/quality so legit fast play passes)
	pd.lastActionAt = pd.lastActionAt or {}
	local sig = action .. ":" .. tostring(data.slot or data.index or data.quality or "")
		.. ":" .. st.served .. ":" .. (st.prep and st.prep.order.index or 0)
		.. ":" .. (data.slot and st.oven[data.slot] and st.oven[data.slot].order.index or 0)
	if action ~= "topping" and pd.lastActionAt[sig]
		and tick() - pd.lastActionAt[sig] < 0.15 then
		if not pd.spamToastAt or tick() - pd.spamToastAt > 6 then
			pd.spamToastAt = tick()
			toast(player, "Easy - one step at a time, the line is keeping up.")
		end
		return
	end
	pd.lastActionAt[sig] = tick()
	local ownerPd = playerData[st.owner] or pd
	local prepTier = ownerPd.data.upgrades.prep
	if action == "toss" and st.prep and st.prep.stage == "dough" then
		local q = clamp(tonumber(data.quality) or 0, 0, 1)
		if data.torn then
			st.prep.grades.dough = math.max(25, q * 60)
			toast(player, "Dough tore! Re-balled it - toss again, gentler on the stretch.")
			st.prep.tornOnce = true
		else
			local g = 35 + q * 65
			if st.prep.tornOnce then g = math.min(g, 72) end
			st.prep.grades.dough = g; st.prep.stage = "sauce"
			toast(player, string.format("Dough stretched (grade %d). Ladle the sauce in a spiral.", math.floor(g)))
		end
	elseif action == "sauce" and st.prep and st.prep.stage == "sauce" then
		if type(data.points) ~= "table" or #data.points < 10 then
			toast(player, "Drag the ladle in a spiral first - cover ~78% of the base."); return
		end
		local radius = 0.17 + prepTier * 0.02
		local cov, spill, even, grade = coverageGrade(data.points or {}, radius, 0.78)
		st.prep.saucePoints = quantizePoints(data.points)
		st.prep.sauceCov = cov; st.prep.grades.sauce = grade; st.prep.stage = "cheese"
		toast(player, string.format("Sauce %.1f%% coverage (grade %d). Scatter the cheese.", cov * 100, math.floor(grade)))
	elseif action == "cheese" and st.prep and st.prep.stage == "cheese" then
		if type(data.points) ~= "table" or #data.points < 10 then
			toast(player, "Drag to scatter the cheese first - cover ~72%, even."); return
		end
		local radius = 0.14 + prepTier * 0.018
		local cov, spill, even, grade = coverageGrade(data.points or {}, radius, 0.72)
		st.prep.cheesePoints = quantizePoints(data.points)
		st.prep.cheeseCov = cov; st.prep.grades.cheese = grade; st.prep.stage = "toppings"
		toast(player, string.format("Cheese %.1f%% coverage (grade %d). Place toppings per ticket.", cov * 100, math.floor(grade)))
	elseif action == "topping" and st.prep and st.prep.stage == "toppings" then
		local t = tostring(data.type or "")
		local u, v = clamp(tonumber(data.u) or 0, -1, 1), clamp(tonumber(data.v) or 0, -1, 1)
		if not TOPPINGS[t] then
			toast(player, "Pick a topping bin first, then click the pizza.")
		elseif #st.prep.placed >= 60 then
			toast(player, "That pizza is loaded - DONE TOPPING and into the oven!")
		elseif math.sqrt(u * u + v * v) > 1.02 then
			toast(player, "Off the pizza - click on the base to place it.")
		else
			table.insert(st.prep.placed, { type = t, u = u, v = v })
			local recipe = RECIPE_BY_ID[st.prep.order.recipeId]
			local have = 0
			for _, pl in ipairs(st.prep.placed) do if pl.type == t then have += 1 end end
			if not recipe.tops[t] and not st.prep.wrongWarned then
				st.prep.wrongWarned = true
				toast(player, TOPPINGS[t].label .. " is not on this ticket - it costs grade. UNDO removes it.")
			elseif recipe.tops[t] and have == recipe.tops[t] + 1 then
				toast(player, "That's more " .. TOPPINGS[t].label .. " than the ticket asks - extra costs grade.")
			end
		end
	elseif action == "undoTopping" and st.prep and st.prep.stage == "toppings" then
		if #st.prep.placed == 0 then toast(player, "Nothing to undo - place a topping first.")
		else table.remove(st.prep.placed) end
	elseif action == "finishToppings" and st.prep and st.prep.stage == "toppings" then
		if #st.prep.placed == 0 then
			toast(player, "No toppings placed yet - click pieces onto the pizza per ticket."); return
		end
		local grade = toppingGrade(st.prep)
		st.prep.grades.toppings = grade; st.prep.stage = "ovenReady"
		toast(player, string.format("Toppings graded %d. Slide it into the oven!", math.floor(grade)))
	elseif action == "ovenInsert" and st.prep and st.prep.stage == "ovenReady" then
		local slotsN = ovenSlots(ownerPd.data.upgrades.oven)
		local free = nil
		for s = 1, slotsN do if not st.oven[s] then free = s break end end
		if not free then toast(player, "Oven full! Pull a pizza first (or buy Oven tier 2)."); return end
		st.prep.stage = "baking"; st.prep.bakeStart = tick(); st.prep.slot = free
		st.oven[free] = st.prep; st.prep = nil
		ensurePrep(st)
		toast(player, "In the oven. Prep the next pizza while it bakes - pull it golden!")
		R.PizzaFX:FireAllClients(player, "ovenIn")
	elseif action == "ovenPull" then
		local slot = math.floor(clamp(tonumber(data.slot) or 1, 1, 8)) -- NaN slot index throws
		local p = st.oven[slot]
		if not p then
			toast(player, "That oven slot is empty - slide a topped pizza in first.")
		elseif (tick() - p.bakeStart) / st.bakeTime < 0.5 and not p.pullWarned then
			p.pullWarned = true
			toast(player, string.format("That pizza is RAW (%.1f%% baked) - PULL again to take it out anyway.",
				(tick() - p.bakeStart) / st.bakeTime * 100))
			return
		else
			local frac = (tick() - p.bakeStart) / st.bakeTime
			p.bakeFrac = frac; p.grades.bake = bakeGrade(frac, ownerPd.data.upgrades.oven)
			p.stage = "box"; st.oven[slot] = nil
			table.insert(st.pass, p)
			local word = frac < 0.9 and "underdone - pale crust" or frac > 1.3 and "BURNT edges!"
				or frac > 1.16 and "dark, a touch over" or "golden!"
			toast(player, string.format("Pulled %s (bake grade %d). Box it at the pass.", word, math.floor(p.grades.bake)))
			R.PizzaFX:FireAllClients(player, "ovenOut")
		end
	elseif action == "box" then
		local idx = math.floor(clamp(tonumber(data.index) or 1, 1, 32))
		local p = st.pass[idx]
		if not p then
			toast(player, "Nothing at the pass to box - pull a pizza from the oven first.")
		elseif p.boxed then
			toast(player, "Already boxed - hit SERVE!")
		else
			local q = clamp(tonumber(data.quality) or 0.5, 0, 1)
			p.grades.box = 40 + q * 60; p.boxed = true; p.stage = "done"
			toast(player, "Boxed clean. Serve it!")
		end
	elseif action == "serve" then
		servePizza(player, st, math.floor(clamp(tonumber(data.index) or 1, 1, 32)))
	elseif action == "trash" and st.prep then
		if st.prep.stage ~= "dough" and (not st.prep.trashArmedAt or tick() - st.prep.trashArmedAt > 5) then
			st.prep.trashArmedAt = tick()
			toast(player, "Trash this pizza and lose the work? Hit TRASH again to confirm.")
			return
		end
		toast(player, "Trashed that base. Fresh dough ball - same ticket.")
		local order = st.prep.order
		st.prep = newPizza(order)
	else
		if not pd.actionToastAt or tick() - pd.actionToastAt > 6 then
			pd.actionToastAt = tick()
			local stage = st.prep and st.prep.stage or "oven/pass"
			toast(player, "Not that step yet - current step: " .. stage .. ". Follow the stage label on the prep panel.")
		end
		return
	end
	-- co-op stroke sync: sequenced entry to every member (incl. sender)
	if coopEnabled() then
		local entry = { 0, action }
		if action == "sauce" and st.prep then entry[3] = st.prep.saucePoints
		elseif action == "cheese" and st.prep then entry[3] = st.prep.cheesePoints
		elseif action == "topping" then
			entry[3] = tostring(data.type or "")
			entry[4] = math.floor(clamp(tonumber(data.u) or 0, -1, 1) * 100 + 0.5) / 100
			entry[5] = math.floor(clamp(tonumber(data.v) or 0, -1, 1) * 100 + 0.5) / 100
		elseif action == "ovenPull" or action == "box" or action == "serve" then
			entry[3] = math.floor(clamp(tonumber(data.slot or data.index) or 1, 1, 32))
		end
		entry[6] = st.prep and st.prep.stage or "oven/pass"
		entry[7] = st.served
		coopRecord(st, entry)
	end
	refreshPizzaDisplay(st.display, st.prep)
	if coopEnabled() and #coopMembers(st) > 1 then coopSendAll(st)
	else sendState(player) end
end

local function buyUpgrade(player, id)
	local pd = playerData[player]; if not pd then return end
	if tick() - (pd.lastBuyAt or 0) < 0.35 then return end -- double-click buys one tier
	pd.lastBuyAt = tick()
	if pd.station then
		toast(player, "Upgrades are at the hub - finish or leave this shift first (oven changes mid-bake would break timings).")
		return
	end
	local def = UPGRADES[id]; if not def then toast(player, "That upgrade does not exist."); return end
	local tier = pd.data.upgrades[id] or 0
	if tier >= #def.prices then toast(player, def.label .. " is maxed."); return end
	local price = def.prices[tier + 1]
	if pd.data.coins < price then
		toast(player, string.format("%s tier %d costs %d - you have %d.", def.label, tier + 1, price, pd.data.coins)); return
	end
	pd.data.coins -= price; pd.data.upgrades[id] = tier + 1
	saveData(player)
	toast(player, string.format("%s tier %d bought! %s", def.label, tier + 1, def.desc[tier + 1]))
	sendState(player)
end


-- Hired crew are VISIBLE (Trash pattern; was passive-only: coins
-- ticked with nobody on the floor). One rig per worker id
-- server-wide (first owner); fire/leave frees it. Spots are
-- post-hubcompact plaza coords south of the counter, facing spawn,
-- clear of the spawn->door corridor. Wage/net unchanged: earn-wage
-- per minute only while the owner is on a shift.
do -- scoped: main chunk is at the 200-local cap
local workerRigs = {} -- id -> {model=, owner=}
local WORKER_SPOTS = { w1 = { -15, 46, "toss" }, w2 = { -10.5, 46, "sauce" },
	w3 = { -6, 46, "toss" } }
local function refreshWorkerRigs(player)
	local pd = playerData[player]; if not pd then return end
	local ox, oz = OFF.x, OFF.z; setOff(0, 0) -- rigs are hub coords
	for _, def in ipairs(WORKERS) do
		local w = pd.data.workers and pd.data.workers[def.id]
		local hired = w and w.hired
		local rig = workerRigs[def.id]
		if hired and not rig then
			local s = WORKER_SPOTS[def.id]
			local m = npc(worldRoot, s[1], s[2], 180, 700 + #def.id,
				{ name = "HiredWorker_" .. def.id, apron = true, chefHat = true,
					shirt = Color3.fromRGB(240, 236, 226), armPose = 0.7,
					work = s[3], role = "hiredCrew",
					line = def.name .. " -- " .. (w.role or def.best) .. " duty!" })
			workerRigs[def.id] = { model = m, owner = player }
		elseif hired and rig and rig.owner == player then
			for _, n in ipairs(npcs) do -- ASSIGN updates the duty bubble
				if n.model == rig.model then
					n.line = def.name .. " -- " .. (w.role or def.best) .. " duty!"
					if n.bubble then n.bubble.Text = n.line end
				end
			end
		elseif not hired and rig and rig.owner == player then
			for i, n in ipairs(npcs) do
				if n.model == rig.model then table.remove(npcs, i) break end
			end
			if rig.model then rig.model:Destroy() end
			workerRigs[def.id] = nil
			-- rehome: another player still has this hire -- rig must not vanish for them
			for other, od in pairs(playerData) do
				if other ~= player and od.data and od.data.workers
					and od.data.workers[def.id] and od.data.workers[def.id].hired then
					refreshWorkerRigs(other) break
				end
			end
		end
	end
	setOff(ox, oz)
end
CONFIG.refreshWorkerRigs = refreshWorkerRigs
end
local function workerAction(player, action, id, role)
	local pd = playerData[player]; if not pd then return end
	if tick() - (pd.lastWorkerAt or 0) < 0.35 then return end
	pd.lastWorkerAt = tick()
	local def
	for _, w in ipairs(WORKERS) do if w.id == id then def = w end end
	if not def then toast(player, "That worker does not exist."); return end
	pd.data.workers = pd.data.workers or {}
	local cur = pd.data.workers[def.id]
	if action == "hire" then
		if cur and cur.hired then toast(player, def.name .. " already works for you."); return end
		if pd.data.coins < def.cost then
			toast(player, string.format("Hiring %s costs %d - you have %d.", def.name, def.cost, pd.data.coins)); return
		end
		pd.data.coins -= def.cost
		pd.data.workers[def.id] = { hired = true, role = def.best }
		toast(player, string.format("%s hired! Net +%d/min on %s while on a shift.", def.name, workerNet(def, def.best), def.best))
	elseif action == "fire" then
		if not (cur and cur.hired) then toast(player, def.name .. " does not work for you."); return end
		pd.data.workers[def.id] = nil
		toast(player, def.name .. " let go. No refund on the hire fee.")
	elseif action == "assign" then
		if not (cur and cur.hired) then toast(player, "Hire " .. def.name .. " first."); return end
		local ok = false
		for _, r in ipairs(WORKER_ROLES) do if role == r then ok = true end end
		if not ok then toast(player, "Pick Prep, Oven or Counter."); return end
		cur.role = role
		toast(player, string.format("%s assigned to %s (net +%d/min on a shift).", def.name, role, workerNet(def, role)))
	else return end
	CONFIG.refreshWorkerRigs(player)
	saveData(player); sendState(player)
end
task.spawn(function() -- worker net, 1/min, ONLY while on a shift (PW lesson: no hub AFK farm)
	while true do
		task.wait(60)
		for player, pd in pairs(playerData) do
			local total = 0
			for _, def in ipairs(WORKERS) do
				local w = pd.data.workers and pd.data.workers[def.id]
				if w and w.hired and pd.station then total += workerNet(def, w.role) end -- hub = idle
			end
			if total > 0 then
				pd.data.coins += total
				toast(player, string.format("Crew earned +%d (after wages).", total))
				sendState(player)
			end
		end
	end
end)

---------------------------------------------------------------- WIRING
-- DEEP7 anti-spam: shift remotes had no cooldown (toast/build spam)
local function shiftGate(player, key, cooldown)
	local pd = playerData[player]; if not pd then return false end
	if tick() - (pd[key] or -99) < (cooldown or 0.8) then return false end
	pd[key] = tick(); return true
end
-- TakeShift gate is short: queue cancel/requeue is a toggle players
-- click twice fast; 0.8s silently ate the requeue click (station
-- build itself is transition-guarded, so spam cannot double-build).
R.TakeShift.OnServerEvent:Connect(function(player, shiftId) if shiftGate(player, "lastTakeShiftAt", 0.3) then takeShift(player, tostring(shiftId)) end end)
R.LeaveShift.OnServerEvent:Connect(function(player) if shiftGate(player, "lastLeaveShiftAt") then leaveShiftFn(player) end end)
R.FinishShift.OnServerEvent:Connect(function(player) if shiftGate(player, "lastFinishShiftAt") then finishShift(player) end end)
R.PizzaAction.OnServerEvent:Connect(pizzaAction)
-- ROUND 7 real invite flow: picker sends explicit name (nil = legacy
-- placeholder, still validated). Anti-spam cooldown + one outgoing +
-- one pending per target; spam toasts throttled.
local function coopInviteFn(player, targetName)
	local pd = playerData[player]
	if not pd then return end
	if tick() - (pd.lastCoopInviteAt or -99) < CONFIG.Coop.InviteCooldown then
		coopSpamToast(player, pd, "One sec - invites have a short cooldown.")
		return
	end
	pd.lastCoopInviteAt = tick()
	if not coopEnabled() then
		toast(player, "Co-op is off on this server (owner enables CoopEnabled).")
		return
	end
	purgeCoopInvites()
	local st = pd.station
	if not st or st.owner ~= player then
		toast(player, "Start a shift first -- only the station owner can invite a second cook.")
		return
	end
	if st.finished then toast(player, "This shift is finishing - invite on the next one."); return end
	if #coopMembers(st) >= CONFIG.Coop.MaxMembers then
		toast(player, "This station already has a full crew (" .. CONFIG.Coop.MaxMembers .. "/" .. CONFIG.Coop.MaxMembers .. ").")
		return
	end
	local outTarget = coopOutgoingFor(player)
	if outTarget then
		toast(player, "Invite to " .. outTarget.Name .. " is still pending - cancel it in the CREW panel first.")
		return
	end
	local target = nil
	if targetName ~= nil then
		if type(targetName) ~= "string" or #targetName < 1 or #targetName > 40 then
			toast(player, "Pick a player from the CREW list to invite."); return
		end
		if targetName == player.Name then
			toast(player, "You cannot invite yourself - pick someone at the hub."); return
		end
		target = playerData and nil
		for other in pairs(playerData) do
			if other.Name == targetName then target = other end
		end
		if not target then toast(player, "No player named " .. targetName .. " here."); return end
	else
		for other, od in pairs(playerData) do
			if other ~= player and not od.station 				and od.data.level >= st.shift.level and not od.coopInvite then
				target = other; break
			end
		end
		if not target then
			toast(player, "No eligible cook at the hub to invite (they must not be on a shift).")
			return
		end
	end
	local td = playerData[target]
	if not td then toast(player, target.Name .. " is still joining - try again in a moment."); return end
	if td.station then toast(player, target.Name .. " is already on a shift."); return end
	if td.data.level < st.shift.level then
		toast(player, target.Name .. " needs level " .. st.shift.level .. " for " .. st.shift.name .. ".")
		return
	end
	if td.coopInvite and td.coopInvite.expires > tick() then
		toast(player, target.Name .. " already has a pending invite.")
		return
	end
	td.coopInvite = { from = player, station = st, shiftName = st.shift.name,
		expires = tick() + CONFIG.Coop.InviteExpireSeconds }
	toast(player, "Invited " .. target.Name .. " to cook " .. st.shift.name
		.. " with you - expires in " .. CONFIG.Coop.InviteExpireSeconds .. "s.")
	toast(target, player.Name .. " invited you to cook " .. st.shift.name
		.. " -- ACCEPT or DECLINE in the CREW panel within "
		.. CONFIG.Coop.InviteExpireSeconds .. "s. Pay splits " .. CONFIG.Coop.PaySplit .. ".")
	sendState(target); sendState(player)
end
local function coopRespondFn(player, accept)
	local pd = playerData[player]
	if not pd then return end
	if accept ~= true and accept ~= false then
		coopSpamToast(player, pd, "Use ACCEPT or DECLINE in the CREW panel.")
		return
	end
	if tick() - (pd.lastCoopRespondAt or -99) < CONFIG.Coop.RespondCooldown then return end
	pd.lastCoopRespondAt = tick()
	local inv = pd.coopInvite
	pd.coopInvite = nil -- one-shot
	if not inv then
		toast(player, "No co-op invite pending.")
		sendState(player); return
	end
	if tick() >= inv.expires then
		toast(player, "That invite expired -- ask the station owner to invite again.")
		if playerData[inv.from] then
			toast(inv.from, "Your co-op invite to " .. player.Name .. " expired.")
			sendState(inv.from)
		end
		sendState(player); return
	end
	if not coopEnabled() then
		toast(player, "Co-op is off on this server.")
		sendState(player); return
	end
	if accept == false then
		toast(player, "Declined " .. inv.from.Name .. "'s co-op invite.")
		if playerData[inv.from] then
			toast(inv.from, player.Name .. " declined the co-op invite.")
			sendState(inv.from)
		end
		sendState(player); return
	end
	local od = playerData[inv.from]
	local st = od and od.station
	if not st or st ~= inv.station or st.finished or st.owner ~= inv.from then
		toast(player, "That station is no longer available.")
		sendState(player); return
	end
	if pd.station then
		toast(player, "Finish or leave your current shift before joining a crew.")
		sendState(player); return
	end
	if pd.data.level < st.shift.level then
		toast(player, "Level " .. st.shift.level .. " required for " .. st.shift.name .. ".")
		sendState(player); return
	end
	if #coopMembers(st) >= CONFIG.Coop.MaxMembers then
		toast(player, "Crew is already full.")
		sendState(player); return
	end
	removeFromQueue(player)
	coopCheckpoint(st) -- fresh snapshot at join: exact prep/served
	st.members[player] = true
	pd.station = st
	pd.coopCatchup = 3 -- deep2: 3-state catchup window
	if not st.coopSnapshot then coopCheckpoint(st) end
	teleport(player, st.center + st.refs.spawnPos + Vector3.new(4, 0, 0))
	toast(player, "Cooking with " .. inv.from.Name .. " on " .. st.shift.name
		.. " (" .. st.served .. "/" .. #st.orders .. " served). Pay splits "
		.. CONFIG.Coop.PaySplit .. "!")
	toast(inv.from, player.Name .. " joined your station -- two cooks, one line!")
	coopSendAll(st)
end
-- CREW panel LEAVE/CANCEL: cancel outgoing invite, or leave 2-cook
-- crew (partner detaches / owner promotes via leaveShiftFn). Solo
-- owner told to use LEAVE, so this never abandons a saved shift.
local function coopLeaveFn(player)
	local pd = playerData[player]
	if not pd then return end
	if tick() - (pd.lastCoopLeaveAt or -99) < CONFIG.Coop.LeaveCooldown then return end
	pd.lastCoopLeaveAt = tick()
	if not coopEnabled() then toast(player, "Co-op is off on this server."); return end
	purgeCoopInvites()
	local outTarget = coopOutgoingFor(player)
	if outTarget and playerData[outTarget] then
		playerData[outTarget].coopInvite = nil
		toast(player, "Cancelled the co-op invite to " .. outTarget.Name .. ".")
		toast(outTarget, player.Name .. " cancelled the co-op invite.")
		sendState(outTarget); sendState(player); return
	end
	local st = pd.station
	if st and #coopMembers(st) > 1 then
		leaveShiftFn(player, false)
		return
	end
	toast(player, st and "Solo shift: use LEAVE to leave (progress saves)."
		or "No crew to leave - start a shift, then invite from the CREW panel.")
	sendState(player)
end
R.CoopInvite.OnServerEvent:Connect(coopInviteFn)
R.CoopRespond.OnServerEvent:Connect(coopRespondFn)
R.CoopLeave.OnServerEvent:Connect(coopLeaveFn)
R.BuyUpgrade.OnServerEvent:Connect(function(player, id) buyUpgrade(player, tostring(id)) end)
R.WorkerAction.OnServerEvent:Connect(function(player, action, id, role) workerAction(player, tostring(action), tostring(id), tostring(role)) end)
R.SetSoundPrefs.OnServerEvent:Connect(function(player, volume, muted)
	local pd = playerData[player]
	if not pd then return end
	local volNum = tonumber(volume) -- NaN volume poisoned the save payload
	if volNum and volNum == volNum then pd.data.soundVolume = math.clamp(volNum, 0, 1) end
	pd.data.soundMuted = muted == true
	if not pd.soundSaveAt or tick() - pd.soundSaveAt > 2 then
		pd.soundSaveAt = tick()
		saveData(player)
	end
	sendState(player)
end)

R.SetSettings.OnServerEvent:Connect(function(player, raw)
	local pd = playerData[player]
	if not pd then return end
	if tick() - (pd.lastSettingsAt or 0) < 0.5 then return end -- spam: save per call
	pd.lastSettingsAt = tick()
	pd.data.settings = sanitizeSettings(raw)
	saveData(player)
	sendState(player)
	toast(player, "Settings saved.")
end)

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
	playerData[player] = { data = loadData(player), station = nil }
	if CONFIG.refreshWorkerRigs then CONFIG.refreshWorkerRigs(player) end
	local firstSpawn = true
	local function onCharacterAdded()
		if VEH.byPlayer[player] then VEH.exit(player, false, true) end
		task.wait(0.2)
		local pd = playerData[player]
		if pd and pd.station then
			pd.coopCatchup = coopEnabled() and 3 or nil
			teleport(player, pd.station.center + pd.station.refs.spawnPos)
			if not firstSpawn then
				local baking = 0
				for _ in pairs(pd.station.oven) do baking += 1 end
				toast(player, baking > 0
					and "Back at your station - oven still baking, watch the golden window!"
					or "Back at your station - shift still running.")
			end
		elseif pd then teleport(player, CONFIG.HubSpawn) end
		firstSpawn = false
	end
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then task.spawn(onCharacterAdded) end -- catch-up: character already spawned
	task.spawn(function()
		task.wait(0.5)
		local pd = playerData[player]
		if pd then
			sendState(player)
			local saved = pd.data.savedShift
			if saved and SHIFT_BY_ID[saved.shiftId] then
				toast(player, string.format("Welcome back - %s saved at %d/%d served (banked %d). Tap TAKE A JOB to resume.",
					SHIFT_BY_ID[saved.shiftId].name, saved.served or 0,
					SHIFT_BY_ID[saved.shiftId].pizzas, saved.banked or 0))
			elseif pd.data.pizzasMade == 0 and pd.data.shiftsDone == 0 then
				hintOnce(player, "welcome", "Welcome to Nonna's! UPGRADES Counter & Queue (350 starter coins), then TAKE A JOB for your first shift.")
			else
				toast(player, "Welcome back to Nonna's. Tap TAKE A JOB for your next shift.")
			end
		end
	end)
end
Players.PlayerAdded:Connect(onPlayerJoined)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerJoined, player) end
Players.PlayerRemoving:Connect(function(player) joinedPlayers[player] = nil end)
end
Players.PlayerRemoving:Connect(function(player)
	if CONFIG.refreshWorkerRigs and playerData[player] then
		local keep = playerData[player].data.workers
		playerData[player].data.workers = {}
		CONFIG.refreshWorkerRigs(player)
		playerData[player].data.workers = keep
	end
	for target, td in pairs(playerData) do
		if td.coopInvite and td.coopInvite.from == player then
			td.coopInvite = nil
			if toast then toast(target, player.Name .. " left - co-op invite cancelled.") end
			if sendState then sendState(target) end
		end
	end
	if VEH.byPlayer[player] then VEH.exit(player, false, true) end
	removeFromQueue(player)
	if playerData[player] and playerData[player].deliverySpot then
		playerData[player].deliverySpot = nil
		CONFIG.refreshDeliveryRing()
	end
	if playerData[player] then
		if playerData[player].station then leaveShiftFn(player, true) end
		if playerData[player] then saveData(player); playerData[player] = nil end
	end
end)

local function animateNpcs(now)
	-- NPC life (0.16s loop):
	-- diners eat (forearm to mouth + nod), queue shuffles/taps,
	-- walkers travel waypoints with swing, celebrate arms-up hop.
	-- Prunes torn-down station NPCs (table used to grow forever).
	local animated = 0
	for i = #npcs, 1, -1 do
		local n = npcs[i]
		if not n.model or not n.model.Parent then
			table.remove(npcs, i)
		elseif animated < CONFIG.MaxAnimatedNpcs or n.work then -- CREW-A crew always animated
			animated += 1
			if not n.parts then
				n.parts = {}
				for _, ch in ipairs(n.model:GetChildren()) do
					if ch:IsA("BasePart") then
						n.parts[#n.parts + 1] = { part = ch, base = ch.CFrame, name = ch.Name }
					end
				end
			end
			local celebrating = now < (n.celebrateUntil or 0)
			local workSwing = n.work and math.sin(now * 3.1 + n.phase) * 0.75 or 0
			if n.bubble and celebrating and n.celebrateLine then n.bubble.Text = n.celebrateLine end
			local offset = Vector3.new(0, math.sin(now * 1.8 + n.phase) * 0.04, 0)
			local yawDelta, swing = 0, 0
			if celebrating then
				offset = Vector3.new(0, math.abs(math.sin(now * 6 + n.phase)) * 0.5, 0)
				swing = 2.6
			elseif n.walk and #n.walk >= 2 then
				local pts, total, segs = n.walk, 0, {}
				for k = 1, #pts do
					local a, b = pts[k], pts[k % #pts + 1]
					segs[k] = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
					total += segs[k]
				end
				local dist = (now * n.speed + n.phase * 10) % math.max(total, 0.01)
				for k = 1, #pts do
					if dist <= segs[k] or k == #pts then
						local a, b = pts[k], pts[k % #pts + 1]
						local t = segs[k] > 0 and dist / segs[k] or 0
						offset = Vector3.new(a.x + (b.x - a.x) * t - n.x,
							math.abs(math.sin(now * 6 + n.phase)) * 0.08,
							a.z + (b.z - a.z) * t - n.z)
						yawDelta = math.rad(math.deg(math.atan2(b.x - a.x, b.z - a.z)) - n.yaw)
						swing = math.sin(now * 6 + n.phase) * 0.5
						break
					end
					dist -= segs[k]
				end
			elseif n.role == "queue" then
				-- impatient shuffle + foot tap; tap/shuffle speed up as
				-- the front ticket's patience runs out (n.impatient 0/1/2)
				local imp = n.impatient or 0
				local sh = (math.sin(now * (0.7 + imp * 0.55) + n.phase) + 1) / 2
				offset = Vector3.new(0, math.abs(math.sin(now * (9 + imp * 5) + n.phase)) * 0.03 * imp, -sh * (0.55 + imp * 0.3))
				swing = math.sin(now * (9 + imp * 5) + n.phase) * (0.18 + imp * 0.14)
			end
			local pivot = CFrame.new(n.x, 0, n.z)
			local moved = CFrame.new(n.x + offset.X, offset.Y, n.z + offset.Z)
				* CFrame.Angles(0, yawDelta, 0)
			for _, rec in ipairs(n.parts) do
				local cf = moved * (pivot:Inverse() * rec.base)
				local nm = rec.name
				if n.work and (nm == "CrewDough" or nm == "CrewDoughTop") then
					-- tossed dough: rises, spins, settles back to the hands
					local lift = math.abs(math.sin(now * 3.1 + n.phase))
					cf = cf + Vector3.new(0, lift * 1.9, 0)
					cf = cf * CFrame.Angles(0, now * 4.2 + n.phase, math.sin(now * 3.1 + n.phase) * 0.22)
				elseif n.work and (string.sub(nm, 1, 8) == "UpperArm"
					or string.sub(nm, 1, 7) == "Forearm" or string.sub(nm, 1, 4) == "Hand"
					or nm == "CrewLadleCup" or nm == "CrewLadleSauce") then
					-- both arms work the verb (toss / ladle circles)
					cf = cf * CFrame.Angles(workSwing, 0, string.sub(nm, -1) == "R" and -0.18 or 0.18)
						+ Vector3.new(0, math.abs(workSwing) * 0.35, 0)
				elseif celebrating and (string.sub(nm, 1, 8) == "UpperArm"
					or string.sub(nm, 1, 7) == "Forearm" or string.sub(nm, 1, 4) == "Hand") then
					cf = cf * CFrame.Angles(0, 0, string.sub(nm, -1) == "R" and -swing or swing)
				elseif n.seated and (nm == "ForearmR" or nm == "HandR") then
					-- eating: right forearm lifts toward mouth in a cycle
					local lift = (math.sin(now * 2.2 + n.phase) + 1) / 2
					cf = cf * CFrame.Angles(-lift * 0.85, 0, 0)
						+ Vector3.new(0, lift * 0.35, 0)
				elseif swing ~= 0 and not celebrating then
					if string.sub(nm, 1, 3) == "Leg" or string.sub(nm, 1, 5) == "Thigh"
						or string.sub(nm, 1, 4) == "Shin" then
						cf = cf * CFrame.Angles(string.sub(nm, -1) == "R" and swing or -swing, 0, 0)
					elseif string.sub(nm, 1, 8) == "UpperArm" or string.sub(nm, 1, 7) == "Forearm"
						or string.sub(nm, 1, 4) == "Hand" then
						cf = cf * CFrame.Angles(string.sub(nm, -1) == "R" and -swing * 0.7 or swing * 0.7, 0, 0)
					end
				elseif nm == "Head" then
					cf = cf + Vector3.new(0, math.sin(now * 1.8 + n.phase) * 0.04, 0)
				end
				rec.part.CFrame = cf
			end
		end
	end
end
task.spawn(function()
	while true do
		task.wait(0.16)
		animateNpcs(tick())
	end
end)
local tickCount = 0
task.spawn(function()
	while true do
		task.wait(1)
		tickCount += 1
		local now = tick()
		for i, li in ipairs(fireLights) do
			pcall(function() li.Brightness = 2.0 + math.sin(now * 7 + i * 1.7) * 0.45 + math.sin(now * 13 + i) * 0.2 end)
		end
		for player, pd in pairs(playerData) do
			local st = pd.station
			if st and st.owner == player then -- shared station drains once
				local changed = false
				for _, frac in ipairs({ 0.35, 0.7 }) do
					local key = tostring(frac)
					if not st.rushFired[key] and st.served >= math.floor(#st.orders * frac) and st.served < #st.orders then
						st.rushFired[key] = true; st.rushUntil = now + CONFIG.RushDuration
						toast(player, "RUSH! Queue patience drains faster - tips boosted while it lasts.")
						changed = true
					end
				end
				local drain = now < st.rushUntil and CONFIG.RushPatienceMult or 1
				-- WAVE 2 impatience readability: station queue bubbles/tap
				-- speed track the front ticket's patience fraction
				local front = st.orders[st.orderIndex]
				local pFrac = front and clamp((front.patienceLeft or front.patience)
					/ math.max(1, front.patience), 0, 1) or 1
				for _, n in ipairs(npcs) do
					if n.owner == player and n.role == "queue" then
						n.impatient = pFrac < 0.25 and 2 or pFrac < 0.5 and 1 or 0
						if n.bubble and now >= (n.celebrateUntil or 0) then
							n.bubble.Text = n.impatient == 2 and "My pizza?? Please hurry!"
								or n.impatient == 1 and "Getting hungry over here..."
								or (n.line or n.bubble.Text)
						end
					end
				end
				for i = st.orderIndex, math.min(#st.orders, st.orderIndex + CONFIG.QueueVisible - 1) do
					local o = st.orders[i]
					o.patienceLeft = math.max(0, (o.patienceLeft or o.patience) - drain)
					if o.patienceLeft <= 30 and not o.warned then
						o.warned = true
						toast(player, "Ticket #" .. i .. " patience low - finish that pizza or the tip is gone!")
					end
				end
				if tickCount % 5 == 0 then changed = true end
				if tickCount % CONFIG.AutosaveInterval == 0 then persistShiftProgress(player) end
				if changed then sendState(player) end
			end
		end
	end
end)
print("Pizza Shop server ready. Hub parts built; shifts=" .. #SHIFTS)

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
				local yaw = math.atan2(-(z2 - z1), x2 - x1) -- deep2: pennant face to viewer, width along string
				part(root, "RefBarStringPennant", Vector3.new(1.0, 1.3, 0.12),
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
				stall(-26, 43, 0.62, CORAL, CREAM, GREEN, "SLICES", "pizza", CORAL, CREAM) -- deep2: out of door sightline
		stall(26, 43, -0.62, GREEN, CREAM, CORAL, "OVEN FRESH", "pizza", GREEN, CORAL)
		sellScale(25, 57, -1.373, "pizza")
				plaza(-14, 56, 0.40, 3, 1, 3.6); plaza(14, 56, 0.40, 3, 1, 3.6) -- workb side strips
		plaza(-14, 48, 0.40, 3, 1, 3.6); plaza(14, 48, 0.40, 3, 1, 3.6)
				pennantString(-12, 50, 12, 50, 15) -- deep2: raised above sign/door read
				lanternPole(-16, 58)
		lanternPole(16, 58)
		lanternPole(-16, 40)
		lanternPole(16, 40)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("REFBAR market parts=%d", n))
	end
end)()

-- ============================================================
-- WORKB detail loops (visual-only, non-collide/query/touch):
-- 1) facade read: 3D pizza discs on sign, door awning, flower boxes
-- 2) bright interior: counter stools,
--    pendants, garland, checker band, menu easel
-- 3) horizon/street: skyline, water tower, tree puffs, string lights
-- ============================================================
do
	local WS = workspace
	if not WS:FindFirstChild("WorkBDressing") then
		local root = Instance.new("Model"); root.Name = "WorkBDressing"; root.Parent = WS
		local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz)
			local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
			p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.CastShadow = false; p.Parent = root
			return p
		end
		local RED = Color3.fromRGB(226, 56, 44)
		local CREAM = Color3.fromRGB(255, 240, 214)
		local GOLD = Color3.fromRGB(255, 196, 64)
		local GREEN = Color3.fromRGB(46, 160, 80)
		local WOOD = Color3.fromRGB(140, 96, 58)
		local CRUST = Color3.fromRGB(232, 178, 96)
		local CHEESE = Color3.fromRGB(250, 205, 92)
		local PEP = Color3.fromRGB(186, 48, 40)
		-- 1) 3D pizza discs flanking the sign (blank slab in renders)
		for _, sx in ipairs({ -20.5, 20.5 }) do
			B("SignPizzaCrust", Vector3.new(0.5, 5.6, 5.6), sx, 12.6, 35.9, CRUST, Enum.Material.SmoothPlastic, "Cyl", 0, math.pi / 2, 0)
			B("SignPizzaCheese", Vector3.new(0.56, 4.9, 4.9), sx, 12.6, 36.0, CHEESE, Enum.Material.SmoothPlastic, "Cyl", 0, math.pi / 2, 0)
			for k = 0, 5 do
				B("SignPepperoni", Vector3.new(0.62, 0.95, 0.95),
					sx + math.cos(k * 1.05) * 1.45, 12.6 + math.sin(k * 1.05) * 1.45, 36.05,
					PEP, Enum.Material.SmoothPlastic, "Cyl", 0, math.pi / 2, 0)
			end
			B("SignBasil", Vector3.new(0.62, 0.8, 0.8), sx, 12.6, 36.05, GREEN, Enum.Material.Grass, "Cyl", 0, math.pi / 2, 0)
		end
		-- striped door awning + scallops
		for i = 0, 7 do
			B("DoorAwning", Vector3.new(1.95, 0.28, 4.6), -6.8 + i * 1.95, 10.9, 36.6,
				i % 2 == 0 and RED or CREAM, Enum.Material.Fabric, nil, -0.38, 0, 0)
			B("DoorAwningScallop", Vector3.new(1.7, 1.1, 0.5), -6.8 + i * 1.95, 10.0, 38.6,
				i % 2 == 0 and CREAM or RED, Enum.Material.Fabric, "Ball")
		end
		-- flower boxes under both window walls
		for _, cx in ipairs({ -42, 42 }) do
			B("FlowerBox", Vector3.new(34, 1.5, 1.6), cx, 1.9, 35.3, WOOD, Enum.Material.WoodPlanks)
			for i = 0, 11 do
				B("WindowFlower", Vector3.new(1.25, 1.0, 1.25), cx - 15 + i * 2.7, 3.0, 35.3,
					({ RED, GOLD, Color3.fromRGB(244, 130, 170), GREEN })[i % 4 + 1],
					Enum.Material.Grass, "Ball")
			end
		end
		-- menu easel inside entry (left, clear of doorway)
		B("MenuEasel", Vector3.new(4.6, 6.2, 0.35), -13.5, 3.6, 29.5, Color3.fromRGB(52, 74, 58), Enum.Material.Wood, nil, -0.12, 0.35, 0)
		B("MenuEaselPaper", Vector3.new(3.9, 5.2, 0.2), -13.35, 3.7, 29.72, CREAM, Enum.Material.SmoothPlastic, nil, -0.12, 0.35, 0)
		for ln = 0, 3 do
			B("MenuLine", Vector3.new(3.0 - ln * 0.35, 0.3, 0.14), -13.3, 5.3 - ln * 1.05, 29.86,
				ln == 0 and RED or Color3.fromRGB(90, 80, 70), Enum.Material.SmoothPlastic, nil, -0.12, 0.35, 0)
		end
		-- counter stools + pendants over counter
		for i = 0, 6 do
			local sx = -24 + i * 8
			B("StoolSeat", Vector3.new(0.45, 2.5, 2.5), sx, 3.1, 1.6, RED, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
			B("StoolPost", Vector3.new(2.9, 0.4, 0.4), sx, 1.6, 1.6, Color3.fromRGB(70, 72, 78), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			B("StoolBase", Vector3.new(0.3, 1.9, 1.9), sx, 0.3, 1.6, Color3.fromRGB(70, 72, 78), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		for i = 0, 4 do
			local sx = -24 + i * 12
			B("PendantRod", Vector3.new(3.4, 0.22, 0.22), sx, 13.6, -1, Color3.fromRGB(60, 52, 48), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			B("PendantShade", Vector3.new(2.6, 1.5, 2.6), sx, 12.2, -1, RED, Enum.Material.Metal, "Ball")
			B("PendantBulb", Vector3.new(1.0, 1.0, 1.0), sx, 11.55, -1, Color3.fromRGB(255, 232, 170), Enum.Material.Neon, "Ball")
		end
		-- tomato/basil garland across dining room
		B("GarlandString", Vector3.new(84, 0.16, 0.16), 0, 11.9, 18, WOOD, Enum.Material.Wood)
		for i = 0, 20 do
			B("GarlandBall", Vector3.new(0.8, 0.8, 0.8), -40 + i * 4, 11.5 - (i % 2) * 0.3, 18,
				({ RED, GREEN, CREAM, GOLD })[i % 4 + 1], Enum.Material.SmoothPlastic, "Ball")
		end
		-- checker band under interior windows
		for i = 0, 29 do
			B("CheckerBand", Vector3.new(3.9, 1.7, 0.22), -58 + i * 4, 1.35, 32.55,
				i % 2 == 0 and RED or CREAM, Enum.Material.SmoothPlastic)
		end
		-- 3) skyline + water tower (horizon was a peach slab)
		local skyCols = { Color3.fromRGB(240, 180, 130), Color3.fromRGB(170, 205, 225),
			Color3.fromRGB(245, 215, 160), Color3.fromRGB(200, 175, 220), Color3.fromRGB(175, 220, 185) }
		for i = 0, 6 do
			local bx, bh = -105 + i * 35, 26 + (i * 13) % 22
			B("Skyline", Vector3.new(26, bh, 20), bx, bh / 2, -138, skyCols[i % 5 + 1], Enum.Material.Concrete)
			B("SkylineCornice", Vector3.new(28, 1.4, 22), bx, bh + 0.7, -138, CREAM, Enum.Material.Marble)
			B("SkylineParapet", Vector3.new(27, 2.0, 1.1), bx, bh + 2.2, -128.2, skyCols[i % 5 + 1], Enum.Material.Brick)
			B("SkylineRoofBox", Vector3.new(7, 3.2, 6), bx - 6, bh + 3.0, -140, Color3.fromRGB(150, 152, 158), Enum.Material.Metal)
			B("SkylinePlinth", Vector3.new(27.5, 2.2, 21.5), bx, 1.1, -138, Color3.fromRGB(196,186,170), Enum.Material.Slate)
			for r = 0, math.floor(bh / 8) - 1 do
				B("SkylineBand", Vector3.new(26.7, 0.6, 20.7), bx, 6.2 + r * 8, -138, CREAM, Enum.Material.Marble)
				for wx = -1, 1 do
					local lit = (r * 3 + wx + i) % 3 ~= 0
					B("SkylineWinFrame", Vector3.new(4.6, 5.6, 0.55), bx + wx * 7.6, 9.6 + r * 8, -127.85, CREAM, Enum.Material.Marble)
					B("SkylineWindow", Vector3.new(3.8, 4.8, 0.45), bx + wx * 7.6, 9.6 + r * 8, -127.7,
						lit and Color3.fromRGB(255, 232, 175) or Color3.fromRGB(140, 195, 225),
						lit and Enum.Material.Neon or Enum.Material.Glass)
					B("SkylineMullion", Vector3.new(0.32, 4.8, 0.55), bx + wx * 7.6, 9.6 + r * 8, -127.62, CREAM, Enum.Material.Marble)
					B("SkylineSill", Vector3.new(5.2, 0.55, 1.0), bx + wx * 7.6, 6.65 + r * 8, -127.7, CREAM, Enum.Material.Marble)
				end
			end
			B("SkylineShopGlass", Vector3.new(15, 5.4, 0.5), bx - 3, 4.4, -127.8, Color3.fromRGB(170, 220, 240), Enum.Material.Glass)
			B("SkylineDoor", Vector3.new(4.2, 6.8, 0.6), bx + 8.5, 4.2, -127.8, WOOD, Enum.Material.Wood)
		end
		for _, lx in ipairs({ -4.5, 4.5 }) do for _, lz in ipairs({ -4.5, 4.5 }) do
			B("TowerLeg", Vector3.new(26, 0.8, 0.8), 112 + lx, 13, -72 + lz, WOOD, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
		end end
		B("TowerTank", Vector3.new(13, 15, 15), 112, 33, -72, Color3.fromRGB(196, 120, 80), Enum.Material.WoodPlanks, "Cyl", 0, 0, math.pi / 2)
		B("TowerRoof", Vector3.new(9, 17, 17), 112, 43.5, -72, RED, Enum.Material.Slate, "Wedge", 0, math.pi / 4, 0)
		B("TowerBand", Vector3.new(1.1, 15.5, 15.5), 112, 30, -72, Color3.fromRGB(90, 60, 40), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		-- (tree puffs removed: tree() is modeled now)
		for i = 1, 11 do
			local t = i / 12
			B("StringLight", Vector3.new(0.7, 0.7, 0.7), -16 + t * 32,
				10.6 - math.sin(t * math.pi) * 1.5, 56,
				i % 2 == 0 and GOLD or Color3.fromRGB(255, 160, 90), Enum.Material.Neon, "Ball")
		end
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKB pizza dressing parts=%d", n))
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
			p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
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
				B("GrassTuft", Vector3.new(0.4, 1.05, 0.8),
					cx + math.cos(a) * r, 0.68, cz + math.sin(a) * r, -- deep2 smaller
					i % 2 == 0 and TUFT or Color3.fromRGB(64, 172, 76),
					Enum.Material.Grass, "Wedge", 0, a, 0.18)
			end
		end

		brickWalk(-24, 40, 26, 0); brickWalk(24, 40, 26, 0)
		pickets(-34, 58, 22, 0); pickets(34, 58, 22, 0)
		tufts(-30, 50, 16, 9); tufts(30, 50, 16, 9) -- deep2: no tufts in spawn carpet
		-- lamp banners
		for _, lx in ipairs({ -16, 16 }) do
			B("LampBanner", Vector3.new(0.18, 5.2, 2.0), lx + (lx < 0 and 1.4 or -1.4), 7.6, 56,
				Color3.fromRGB(226, 56, 44), Enum.Material.Fabric)
			B("LampBannerDisc", Vector3.new(0.24, 1.5, 1.5), lx + (lx < 0 and 1.4 or -1.4), 8.4, 56,
				Color3.fromRGB(255, 214, 92), Enum.Material.SmoothPlastic, "Cyl", 0, math.pi / 2, 0)
		end
		-- interior: striped wallpaper band + wainscot on dining walls
		for i = 0, 23 do
			B("WallpaperStripe", Vector3.new(5.6, 5.5, 0.18), -69 + i * 6, 11.2, -56.9,
				i % 2 == 0 and Color3.fromRGB(244, 226, 196) or Color3.fromRGB(232, 204, 168),
				Enum.Material.SmoothPlastic)
		end
		B("WainscotRail", Vector3.new(148, 0.7, 0.3), 0, 8.2, -56.85,
			Color3.fromRGB(140, 96, 58), Enum.Material.Wood)
		for i = 0, 17 do
			B("WainscotPanel", Vector3.new(6.4, 5.2, 0.2), -68 + i * 8, 5.2, -56.9,
				Color3.fromRGB(168, 120, 78), Enum.Material.WoodPlanks)
		end
		-- dining rug runner with border
		B("DiningRug", Vector3.new(9, 0.16, 44), 0, 0.34, 12,
			Color3.fromRGB(178, 52, 48), Enum.Material.Fabric)
		B("DiningRugInner", Vector3.new(7, 0.18, 42), 0, 0.36, 12,
			Color3.fromRGB(226, 120, 84), Enum.Material.Fabric)

		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKB frat dressing parts=%d", n))
	end
end

-- ============================================================
-- DEEP ROUND (Bobby screenshot bar): ground texture variation,
-- hedges/paths/planters on the empty side lawns, interior storage
-- walls (empty kitchen corners), roof detail, water-tower bracing.
-- Visual + a few colliding shelf units; no gameplay change.
-- ============================================================
do
	local WS = workspace
	if not WS:FindFirstChild("DeepRoundDressing") then
		local root = Instance.new("Model"); root.Name = "DeepRoundDressing"; root.Parent = WS
		local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, collide)
			local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
			p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
			p.Anchored = true; p.CanCollide = collide == true; p.CanQuery = collide == true; p.CanTouch = false
			p.CastShadow = false; p.Parent = root
			return p
		end
		local function beam(name, x1, y1, z1, x2, y2, z2, thick, color, mat)
			local a, b = Vector3.new(x1, y1, z1), Vector3.new(x2, y2, z2)
			local p = Instance.new("Part")
			p.Name = name; p.Size = Vector3.new(thick, thick, (b - a).Magnitude)
			p.CFrame = CFrame.lookAt((a + b) / 2, b)
			p.Color = color; p.Material = mat or Enum.Material.Wood
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.CastShadow = false; p.Parent = root
			return p
		end
		local WOOD = Color3.fromRGB(140, 96, 58)
		local WOOD2 = Color3.fromRGB(110, 74, 44)
		local CREAM = Color3.fromRGB(255, 240, 214)
		local RED = Color3.fromRGB(206, 62, 48)
		local GREEN = Color3.fromRGB(52, 150, 76)
		local GREEN2 = Color3.fromRGB(76, 182, 96)
		-- mowing bands on side/back lawns (subtle), speckle discs, blades
		for i = 0, 9 do
			B("MowBandSide", Vector3.new(13, 0.12, 190), -132 + i * 13, 0.08, -6,
				i % 2 == 0 and Color3.fromRGB(96, 168, 84) or Color3.fromRGB(88, 158, 78), Enum.Material.Grass)
			B("MowBandSide", Vector3.new(13, 0.12, 190), 82 + i * 13, 0.08, -6,
				i % 2 == 0 and Color3.fromRGB(88, 158, 78) or Color3.fromRGB(96, 168, 84), Enum.Material.Grass)
		end
		for i = 1, 70 do
			local gx = (i % 2 == 0 and -1 or 1) * (84 + (i * 37) % 52)
			local gz = -92 + (i * 53) % 150
			B("GrassPatch", Vector3.new(0.14, 3 + (i % 4) * 1.4, 3 + (i % 4) * 1.4), gx, 0.14, gz,
				({ Color3.fromRGB(80, 150, 72), Color3.fromRGB(108, 182, 92), Color3.fromRGB(92, 164, 80) })[i % 3 + 1],
				Enum.Material.Grass, "Cyl", 0, 0, math.pi / 2)
			if i % 3 == 0 then
				for k = 1, 3 do
					B("GrassBlade", Vector3.new(0.2, 1.5, 0.5), gx + (k - 2) * 0.42, 0.8, gz,
						GREEN, Enum.Material.Grass, nil, 0, k * 1.05 + i, (k - 2) * 0.4)
				end
			end
		end
		-- hedges + planters framing the building sides, stone paths
		for _, sx in ipairs({ -1, 1 }) do
			B("SideHedge", Vector3.new(3, 2.4, 84), sx * 82, 1.2, -12, Color3.fromRGB(44, 138, 70), Enum.Material.Grass, nil, 0, 0, 0, true)
			for i = 0, 10 do
				B("SideHedgeTop", Vector3.new(3.5, 1.6, 7.6), sx * 82, 2.9, -50 + i * 7.6,
					i % 2 == 0 and GREEN2 or GREEN, Enum.Material.Grass, "Ball")
			end
			for i = 0, 6 do
				B("SidePathSlab", Vector3.new(6.5, 0.3, 4.2), sx * 88, 0.18, 44 - i * 5.2,
					i % 2 == 0 and Color3.fromRGB(238, 226, 200) or Color3.fromRGB(224, 208, 180), Enum.Material.Slate)
			end
			for i = 0, 3 do
				local px, pz = sx * (92 + i * 13), 52
				B("PlanterBox", Vector3.new(7, 1.7, 3.2), px, 0.85, pz, Color3.fromRGB(196, 110, 84), Enum.Material.Brick, nil, 0, 0, 0, true)
				B("PlanterSoil", Vector3.new(6.6, 0.4, 2.8), px, 1.8, pz, Color3.fromRGB(110, 72, 44), Enum.Material.Ground)
				for f = 1, 5 do
					B("PlanterStem", Vector3.new(1.6, 0.28, 0.28), px - 2.6 + f * 1.3, 2.7, pz, GREEN, Enum.Material.Grass, "Cyl", 0, 0, math.pi / 2)
					B("PlanterFlower", Vector3.new(1.05, 0.6, 1.05), px - 2.6 + f * 1.3, 3.7, pz,
						({ RED, Color3.fromRGB(250, 205, 92), Color3.fromRGB(244, 130, 170), CREAM })[f % 4 + 1],
						Enum.Material.SmoothPlastic, "Ball")
				end
			end
		end
		-- interior storage walls: shelving with crates/jars/sacks (west+east)
		local function shelfWall(x, z0, dir)
			for u = 0, 3 do
				local cz = z0 + u * 13
				B("ShelfUnit", Vector3.new(3.2, 10.5, 12), x, 5.25, cz, WOOD, Enum.Material.WoodPlanks, nil, 0, 0, 0, true)
				for lvl = 1, 3 do
					B("ShelfBoard", Vector3.new(3.9, 0.5, 12), x + dir * 0.4, lvl * 3.1, cz, WOOD2, Enum.Material.Wood)
					for i = 1, 4 do
						local iz = cz - 4.2 + i * 2.8
						if (lvl + i + u) % 3 == 0 then
							B("ShelfJar", Vector3.new(1.9, 1.5, 1.5), x + dir * 0.7, lvl * 3.1 + 1.2, iz,
								({ Color3.fromRGB(226, 84, 60), Color3.fromRGB(250, 205, 92), Color3.fromRGB(96, 180, 96) })[(i + lvl) % 3 + 1],
								Enum.Material.Glass, "Cyl", 0, 0, math.pi / 2)
							B("ShelfJarLid", Vector3.new(0.45, 1.65, 1.65), x + dir * 0.7, lvl * 3.1 + 2.35, iz, WOOD2, Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
						elseif (lvl + i) % 2 == 0 then
							B("ShelfCrate", Vector3.new(2.6, 2.3, 2.6), x + dir * 0.6, lvl * 3.1 + 1.4, iz,
								({ Color3.fromRGB(206, 62, 48), Color3.fromRGB(64, 170, 160), Color3.fromRGB(250, 205, 92) })[(i + u) % 3 + 1],
								Enum.Material.WoodPlanks)
						else
							B("FlourSack", Vector3.new(2.5, 2.1, 2.3), x + dir * 0.6, lvl * 3.1 + 1.3, iz, CREAM, Enum.Material.Fabric, "Ball")
						end
					end
				end
			end
		end
		shelfWall(-70.5, -44, 1)
		shelfWall(70.5, -44, -1)
		-- dough proofing rack + mop sink, NW kitchen corner
		for _, dx in ipairs({ -3, 3 }) do B("RackPost", Vector3.new(0.5, 9, 0.5), -58 + dx, 4.5, -50, Color3.fromRGB(150,152,158), Enum.Material.Metal) end
		for lvl = 1, 4 do
			B("RackTray", Vector3.new(7.5, 0.35, 4.6), -58, lvl * 2.1, -50, Color3.fromRGB(190,192,198), Enum.Material.Metal)
			for i = 1, 4 do
				B("DoughBall", Vector3.new(1.5, 1.0, 1.5), -60.6 + i * 1.75, lvl * 2.1 + 0.7, -50,
					Color3.fromRGB(246, 226, 188), Enum.Material.SmoothPlastic, "Ball")
			end
		end
		B("MopSink", Vector3.new(6, 2.6, 4.4), 66, 1.3, -20, Color3.fromRGB(170, 175, 182), Enum.Material.Metal)
		B("MopSinkWater", Vector3.new(5.2, 0.4, 3.6), 66, 2.7, -20, Color3.fromRGB(150, 215, 240), Enum.Material.Glass)
		beam("MopHandle", 63.2, 0.4, -17.5, 64.4, 6.4, -19, 0.32, WOOD)
		B("MopHead", Vector3.new(1.5, 1.9, 1.5), 63.1, 0.95, -17.4, CREAM, Enum.Material.Fabric, "Ball")
		-- roof detail: parapet trim, vents, AC units, sign supports
		B("RoofParapetTrim", Vector3.new(154, 0.8, 1.4), 0, 15.9, 34.2, RED, Enum.Material.Slate)
		for _, vx in ipairs({ -52, -18, 18, 52 }) do
			B("RoofVent", Vector3.new(4.6, 1.7, 1.7), vx, 17.2, -30, Color3.fromRGB(170,175,182), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			B("RoofVentCap", Vector3.new(0.7, 2.6, 2.6), vx, 19.7, -30, Color3.fromRGB(90,94,102), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		for _, ax in ipairs({ -38, 38 }) do
			B("RoofAC", Vector3.new(11, 4.2, 8), ax, 17.6, -44, Color3.fromRGB(185,190,196), Enum.Material.Metal)
			for i = 1, 4 do B("RoofACGrille", Vector3.new(9.5, 0.4, 0.3), ax, 16.4 + i * 0.85, -39.85, Color3.fromRGB(110,115,122), Enum.Material.Metal) end
			B("RoofACFan", Vector3.new(0.5, 5.5, 5.5), ax, 19.9, -44, Color3.fromRGB(110,115,122), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		-- water tower: cross braces, ladder, tank staves + bands
		for _, sgn in ipairs({ -1, 1 }) do
			beam("TowerBrace", 112 - 4.5, 2, -72 + sgn * 4.5, 112 + 4.5, 24, -72 + sgn * 4.5, 0.55, WOOD2)
			beam("TowerBrace", 112 + 4.5, 2, -72 + sgn * 4.5, 112 - 4.5, 24, -72 + sgn * 4.5, 0.55, WOOD2)
			beam("TowerBraceSide", 112 + sgn * 4.5, 2, -76.5, 112 + sgn * 4.5, 24, -67.5, 0.55, WOOD2)
		end
		for i = 1, 10 do B("TowerRung", Vector3.new(1.8, 0.28, 0.28), 107.2, 2.5 + i * 2.3, -72, Color3.fromRGB(150,152,158), Enum.Material.Metal) end
		for _, dz in ipairs({ -1, 1 }) do B("TowerLadderRail", Vector3.new(0.3, 25, 0.3), 107.2, 13.5, -72 + dz, Color3.fromRGB(150,152,158), Enum.Material.Metal) end
		for i = 1, 12 do
			local a = i / 12 * math.pi * 2
			B("TowerStave", Vector3.new(0.5, 12.5, 3.4), 112 + math.cos(a) * 7.45, 33, -72 + math.sin(a) * 7.45,
				i % 2 == 0 and Color3.fromRGB(206, 132, 88) or Color3.fromRGB(188, 116, 76),
				Enum.Material.WoodPlanks, nil, 0, -a, 0)
		end
		for _, by in ipairs({ 28.5, 37.5 }) do
			B("TowerBand2", Vector3.new(1.0, 15.6, 15.6), 112, by, -72, Color3.fromRGB(90, 60, 40), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
				-- modeled side/back lawn trees (trunk, branches, layered canopy)
		local function lawnTree(tx, tz, sc)
			B("TreeMulch", Vector3.new(0.3, 5.8 * sc, 5.8 * sc), tx, 0.15, tz, Color3.fromRGB(84,62,42), Enum.Material.Ground, "Cyl", 0, 0, math.pi / 2)
			B("TreeTrunk", Vector3.new(7.5 * sc, 1.7 * sc, 1.7 * sc), tx, 3.7 * sc, tz, Color3.fromRGB(96,68,44), Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
			for i = 1, 5 do
				local a = i / 5 * math.pi * 2 + 0.6
				beam("TreeBranch", tx, 6.8 * sc, tz, tx + math.cos(a) * 4.0 * sc, 10.4 * sc, tz + math.sin(a) * 4.0 * sc, 0.45 * sc, Color3.fromRGB(110,78,50), Enum.Material.Wood)
				B("LeafCluster", Vector3.new(3.8 * sc, 2.3 * sc, 3.8 * sc),
					tx + math.cos(a) * 4.2 * sc, 11.4 * sc, tz + math.sin(a) * 4.2 * sc,
					i % 2 == 0 and GREEN2 or GREEN, Enum.Material.Grass, "Ball")
			end
			B("CanopyUnder", Vector3.new(9.8 * sc, 3.5 * sc, 9.8 * sc), tx, 10.6 * sc, tz, Color3.fromRGB(44,128,58), Enum.Material.Grass, "Ball")
			B("CanopyMid", Vector3.new(8.8 * sc, 3.9 * sc, 8.8 * sc), tx - 0.3 * sc, 12.1 * sc, tz, GREEN, Enum.Material.Grass, "Ball")
			B("CanopyTop", Vector3.new(6.4 * sc, 3.3 * sc, 6.4 * sc), tx + 0.5 * sc, 13.6 * sc, tz, Color3.fromRGB(110,196,92), Enum.Material.Grass, "Ball")
		end
		lawnTree(-104, -64, 1.15); lawnTree(-122, -18, 1.0); lawnTree(-108, 26, 1.1)
		lawnTree(122, -64, 1.1); lawnTree(132, 8, 1.0); lawnTree(-64, -84, 1.2)
		lawnTree(0, -88, 1.25); lawnTree(64, -84, 1.15)
		for _, bx in ipairs({ -96, 96 }) do
			B("LawnBench", Vector3.new(8, 0.7, 2.6), bx, 1.6, -40, WOOD, Enum.Material.WoodPlanks)
			B("LawnBenchBack", Vector3.new(8, 0.55, 0.5), bx, 3.3, -41.3, WOOD2, Enum.Material.Wood)
		end
		print(string.format("DEEP pizza dressing parts=%d", n))
	end
end

-- DEEP2 surface loop: barrel-tile roof ribs (front slope read as flat
-- slab in iso) + front-lawn mowing bands flanking the carpet.
do
	local WS = workspace
	if not WS:FindFirstChild("Deep2Dressing") then
		local root = Instance.new("Model"); root.Name = "Deep2Dressing"; root.Parent = WS
		local function B(name, size, x, y, z, color, mat, rx)
			local p = Instance.new("Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, 0, 0)
			p.Color = color; p.Material = mat or Enum.Material.Slate
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false; p.Parent = root
			return p
		end
		local terraA = Color3.fromRGB(196, 104, 70)
		local terraB = Color3.fromRGB(172, 86, 58)
		for i = 0, 24 do -- ribs down the front roof slope
			B("RoofBarrelRib", Vector3.new(1.4, 0.35, 42), -72 + i * 6, 19.62, 10.5,
				i % 2 == 0 and terraA or terraB, Enum.Material.Slate, 0.154)
		end
		for _, sx in ipairs({ -1, 1 }) do -- front lawn mowing bands
			for i = 0, 5 do
				B("FrontMowBand", Vector3.new(7, 0.12, 34), sx * (24 + i * 7), 0.1, 58,
					i % 2 == 0 and Color3.fromRGB(98, 172, 86) or Color3.fromRGB(86, 156, 76),
					Enum.Material.Grass)
			end
		end
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("DEEP2 pizza dressing parts=%d", n))
	end
end

-- ============================================================
-- DEEP5 detail loop: spawn read. Render critique (spawn eye):
-- clean carpet read but horizon is a flat brown wall, pennants
-- float as squares, no rooftop focal. Adds giant rooftop pizza
-- slice, spawn medallion, parked delivery scooters, string-light
-- catenary over the carpet. Visual only, non-collide/query/touch
-- except scooter masses off-lane.
-- ============================================================
do
  local WS = workspace
  if not WS:FindFirstChild("Deep5Dressing") then
    local root = Instance.new("Model"); root.Name = "Deep5Dressing"; root.Parent = WS
    local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, collide, transp)
      local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
      p.Name = name; p.Size = size
      p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
      p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
      if shape == "Ball" then p.Shape = Enum.PartType.Ball
      elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
      p.Anchored = true; p.CanCollide = collide == true
      p.CanQuery = collide == true; p.CanTouch = false
      p.Transparency = transp or 0
      p.CastShadow = false; p.Parent = root
      return p
    end
    local function beam(name, x1, y1, z1, x2, y2, z2, thick, color, mat)
      local a, b = Vector3.new(x1, y1, z1), Vector3.new(x2, y2, z2)
      local p = Instance.new("Part")
      p.Name = name; p.Size = Vector3.new(thick, thick, (b - a).Magnitude)
      p.CFrame = CFrame.lookAt((a + b) / 2, b)
      p.Color = color; p.Material = mat or Enum.Material.Wood
      p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
      p.CastShadow = false; p.Parent = root
      return p
    end
    local RED = Color3.fromRGB(206, 62, 48)
    local CREAM = Color3.fromRGB(255, 240, 214)
    local GREEN = Color3.fromRGB(52, 150, 76)
    local CHEESE = Color3.fromRGB(250, 196, 72)
    local CRUST = Color3.fromRGB(222, 160, 88)
    -- spawn medallion rings (flat, walk-over) at (0,62)
    for i, r in ipairs({ 5.5, 4.3, 3.1 }) do -- LOOP3 plaza medallion
      B("Deep5Medallion", Vector3.new(0.14, r * 2, r * 2), 0, 0.34 + i * 0.02, 50,
        ({ RED, CREAM, GREEN })[i], Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
    end
    B("Deep5MedallionPizza", Vector3.new(0.16, 3.8, 3.8), 0, 0.42, 50,
      CHEESE, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
    for i = 1, 6 do
      local ang = i / 6 * math.pi * 2
      B("Deep5MedallionPep", Vector3.new(0.18, 1.5, 1.5),
        math.cos(ang) * 1.15, 0.44, 50 + math.sin(ang) * 1.15,
        RED, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
    end
    -- giant rooftop pizza slice over the facade (0, ~21, 35), tip down
    for i, w in ipairs({ 13, 10, 6.8, 3.4 }) do -- LOOP3 stepped slice triangle
      B("Deep5SliceCheese", Vector3.new(w, 3.7, 1.6), 0, 28.6 - i * 3.55, 35.5,
        CHEESE, Enum.Material.SmoothPlastic)
    end
    B("Deep5SliceCrust", Vector3.new(14.6, 2.7, 2.7), 0, 30.4, 35.5,
      CRUST, Enum.Material.SmoothPlastic, "Cyl")
    for i = -3, 3 do
      B("Deep5CrustBump", Vector3.new(1.9, 1.9, 1.9), i * 2.05, 31.6, 35.5,
        CRUST, Enum.Material.SmoothPlastic, "Ball")
    end
    for i, pp in ipairs({ { -3.4, 26.5 }, { 3.2, 26.8 }, { 0, 23.4 }, { -1.8, 20.2 }, { 2.0, 19.6 } }) do
      B("Deep5SlicePep", Vector3.new(0.7, 2.7, 2.7), pp[1], pp[2], 36.6,
        RED, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
      B("Deep5SlicePepRim", Vector3.new(0.75, 3.0, 3.0), pp[1], pp[2], 36.45,
        Color3.fromRGB(160, 44, 36), Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
    end
    for i, dx in ipairs({ -4.5, -1.5, 1.5, 4.5 }) do -- cheese drips off crust
      B("Deep5SliceDrip", Vector3.new(1.1, 2.6 + (i % 3), 1.1), dx, 28.2, 36.4,
        CHEESE, Enum.Material.SmoothPlastic, "Ball")
    end
    beam("Deep5SliceStrut", -5, 15.5, 33, -2, 24, 35, 0.7, Color3.fromRGB(90, 60, 40), Enum.Material.Metal)
    beam("Deep5SliceStrut", 5, 15.5, 33, 2, 24, 35, 0.7, Color3.fromRGB(90, 60, 40), Enum.Material.Metal)
    -- parked delivery scooters flanking the plaza (modeled)
    local function scooter(x, z, ry, bodyC)
      local c, s = math.cos(ry), math.sin(ry)
      local function at(dx, dz) return x + dx * c - dz * s, z + dx * s + dz * c end
      local bx, bz = at(0, 0)
      B("Deep5ScooterBody", Vector3.new(2.0, 1.7, 5.6), bx, 1.9, bz, bodyC,
        Enum.Material.SmoothPlastic, "Ball", 0, ry, 0, true)
      local fx, fz = at(0, -2.9)
      B("Deep5ScooterShield", Vector3.new(1.9, 3.4, 0.55), fx, 3.1, fz, bodyC,
        Enum.Material.SmoothPlastic, nil, -0.25, ry, 0)
      for _, dz in ipairs({ -2.7, 2.7 }) do
        local wx, wz = at(0, dz)
        B("Deep5ScooterWheel", Vector3.new(0.65, 2.1, 2.1), wx, 1.05, wz,
          Color3.fromRGB(38, 38, 44), Enum.Material.Rubber, "Cyl", 0, ry, math.pi / 2)
        B("Deep5ScooterHub", Vector3.new(0.72, 0.9, 0.9), wx, 1.05, wz,
          CREAM, Enum.Material.Metal, "Cyl", 0, ry, math.pi / 2)
      end
      local sx2, sz2 = at(0, 0.9)
      B("Deep5ScooterSeat", Vector3.new(1.7, 0.65, 2.6), sx2, 3.05, sz2,
        Color3.fromRGB(70, 44, 32), Enum.Material.Leather, "Ball", 0, ry, 0)
      local dx2, dz2 = at(0, 3.4)
      B("Deep5DeliveryBox", Vector3.new(3.4, 3.0, 3.0), dx2, 4.3, dz2, CREAM,
        Enum.Material.SmoothPlastic, nil, 0, ry, 0)
      B("Deep5DeliveryLogo", Vector3.new(0.3, 2.2, 2.2), dx2, 4.3, dz2, CHEESE,
        Enum.Material.SmoothPlastic, "Cyl", 0, ry, math.pi / 2)
      local hx, hz = at(0, -3.1)
      beam("Deep5ScooterBar", hx - 1.3 * c, 5.0, hz - 1.3 * s, hx + 1.3 * c, 5.0, hz + 1.3 * s,
        0.32, Color3.fromRGB(60, 60, 66), Enum.Material.Metal)
      B("Deep5ScooterLamp", Vector3.new(0.8, 0.8, 0.8), hx, 4.5, hz,
        Color3.fromRGB(255, 240, 190), Enum.Material.SmoothPlastic, "Ball")
    end
    scooter(-31, 54, 0.5, RED)
    scooter(31, 54, -0.5, GREEN)
    scooter(-38, 44, 0.9, Color3.fromRGB(64, 170, 160))
    -- string-light catenary over the carpet (z=48)
    for _, sx in ipairs({ -1, 1 }) do
      B("Deep5LightPole", Vector3.new(0.55, 11, 0.55), sx * 21, 5.5, 48,
        Color3.fromRGB(90, 60, 40), Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2, true)
    end
    local bulbCols = { RED, Color3.fromRGB(250, 205, 92), GREEN, Color3.fromRGB(64, 170, 220) }
    local prev = nil
    for i = 0, 16 do
      local t = i / 16
      local x = -21 + 42 * t
      local y = 11 - math.sin(t * math.pi) * 2.6
      if prev then beam("Deep5StringWire", prev[1], prev[2], 48, x, y, 48, 0.14,
        Color3.fromRGB(50, 44, 40), Enum.Material.SmoothPlastic) end
      B("Deep5StringBulb", Vector3.new(0.85, 0.85, 0.85), x, y - 0.65, 48,
        bulbCols[i % 4 + 1], Enum.Material.SmoothPlastic, "Ball")
      prev = { x, y }
    end
    local n = 0
    for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
    print(string.format("DEEP5 pizza dressing parts=%d", n))
  end
end

-- DEEP6 detail loop L1: spawn critique (deep5 render) = medallion
-- target dominates, door read small, flanks are stall clutter.
-- Adds ingredient gardens, menu totems with modeled pizzas,
-- tomato-vine arch over the carpet, checker carpet edges.
-- Visual only; masses off-lane collide, decor non-query.
do
  local WS = workspace
  if not WS:FindFirstChild("Deep6Dressing") then
    local root = Instance.new("Model"); root.Name = "Deep6Dressing"; root.Parent = WS
    local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, collide, transp)
      local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
      p.Name = name; p.Size = size
      p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
      p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
      if shape == "Ball" then p.Shape = Enum.PartType.Ball
      elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
      p.Anchored = true; p.CanCollide = collide == true
      p.CanQuery = collide == true; p.CanTouch = false
      p.Transparency = transp or 0
      p.CastShadow = false; p.Parent = root
      return p
    end
    local function beam(name, x1, y1, z1, x2, y2, z2, thick, color, mat)
      local a, b = Vector3.new(x1, y1, z1), Vector3.new(x2, y2, z2)
      local p = Instance.new("Part")
      p.Name = name; p.Size = Vector3.new(thick, thick, (b - a).Magnitude)
      p.CFrame = CFrame.lookAt((a + b) / 2, b)
      p.Color = color; p.Material = mat or Enum.Material.Wood
      p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
      p.CastShadow = false; p.Parent = root
      return p
    end
    local RED = Color3.fromRGB(206, 62, 48)
    local CREAM = Color3.fromRGB(255, 240, 214)
    local GREEN = Color3.fromRGB(52, 150, 76)
    local GREEN2 = Color3.fromRGB(86, 182, 96)
    local CHEESE = Color3.fromRGB(250, 196, 72)
    local CRUST = Color3.fromRGB(222, 160, 88)
    local WOOD = Color3.fromRGB(140, 96, 58)
    local SOIL = Color3.fromRGB(84, 60, 40)
    -- checker inlay strips along both carpet edges (lane clarity)
    for _, sx in ipairs({ -4.6, 4.6 }) do
      for i = 0, 13 do
        B("Deep6Checker", Vector3.new(1.7, 0.14, 1.7), sx, 0.4, 62 - i * 1.85, -- LOOP2 longer run
          i % 2 == 0 and RED or CREAM, Enum.Material.SmoothPlastic)
      end
    end
    -- tomato-vine arch over the carpet at z=54 (posts off-lane)
    for _, sx in ipairs({ -9.5, 9.5 }) do
      B("Deep6VinePost", Vector3.new(0.8, 13, 0.8), sx, 6.5, 54, WOOD,
        Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2, true)
      B("Deep6VinePlanter", Vector3.new(3.6, 1.6, 3.6), sx, 0.8, 54,
        Color3.fromRGB(172, 86, 58), Enum.Material.Brick, nil, 0, 0, 0, true)
      for i = 0, 7 do -- vine spiral up the post + tomatoes
        local ang = i * 1.15
        B("Deep6VineLeaf", Vector3.new(1.15, 1.15, 1.15),
          sx + math.cos(ang) * 0.85, 2 + i * 1.45, 54 + math.sin(ang) * 0.85,
          i % 2 == 0 and GREEN or GREEN2, Enum.Material.Grass, "Ball")
        if i % 2 == 0 then
          B("Deep6Tomato", Vector3.new(0.85, 0.85, 0.85),
            sx + math.cos(ang + 0.7) * 1.05, 2.6 + i * 1.45, 54 + math.sin(ang + 0.7) * 1.05,
            RED, Enum.Material.SmoothPlastic, "Ball")
        end
      end
    end
    local prev = nil
    for i = 0, 14 do -- sagging vine beam + leaves/tomatoes
      local t = i / 14
      local x = -9.5 + 19 * t
      local y = 13 - math.sin(t * math.pi) * 1.7
      if prev then beam("Deep6VineBeam", prev[1], prev[2], 54, x, y, 54, 0.42,
        Color3.fromRGB(70, 110, 56), Enum.Material.Wood) end
      B("Deep6VineLeaf", Vector3.new(1.0, 1.0, 1.0), x, y - 0.45, 54, -- LOOP2 smaller leaves
        i % 2 == 0 and GREEN2 or GREEN, Enum.Material.Grass, "Ball")
      if i % 3 == 1 then
        B("Deep6Tomato", Vector3.new(1.0, 1.0, 1.0), x, y - 1.55, 54,
          RED, Enum.Material.SmoothPlastic, "Ball")
        B("Deep6TomatoTop", Vector3.new(0.55, 0.4, 0.55), x, y - 0.95, 54,
          GREEN, Enum.Material.Grass, "Ball")
      end
      prev = { x, y }
    end
    -- ingredient gardens flanking the plaza (tomato/basil/wheat rows)
    for _, gx in ipairs({ -23.5, 23.5 }) do -- LOOP2 gardens in-frame
      B("Deep6GardenBed", Vector3.new(15, 1.5, 6.5), gx, 0.75, 56, WOOD, -- LOOP3
        Enum.Material.WoodPlanks, nil, 0, 0, 0, true)
      B("Deep6GardenSoil", Vector3.new(14.2, 0.5, 5.7), gx, 1.65, 56, SOIL,
        Enum.Material.Ground)
      for row = 0, 2 do
        for i = 0, 5 do
          local px = gx - 6 + i * 2.4
          local pz = 54.2 + row * 1.9
          if row == 0 then -- tomato stakes
            B("Deep6Stake", Vector3.new(0.28, 4.6, 0.28), px, 3.9, pz, WOOD,
              Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
            B("Deep6TomatoBush", Vector3.new(1.9, 2.2, 1.9), px, 4.3, pz,
              GREEN, Enum.Material.Grass, "Ball")
            B("Deep6Tomato", Vector3.new(0.8, 0.8, 0.8), px + 0.75, 4.9, pz + 0.5,
              RED, Enum.Material.SmoothPlastic, "Ball")
            B("Deep6Tomato", Vector3.new(0.7, 0.7, 0.7), px - 0.7, 3.7, pz - 0.45,
              RED, Enum.Material.SmoothPlastic, "Ball")
          elseif row == 1 then -- basil mounds
            B("Deep6Basil", Vector3.new(1.7, 1.25, 1.7), px, 2.5, pz,
              GREEN2, Enum.Material.Grass, "Ball")
            B("Deep6BasilTop", Vector3.new(1.05, 0.8, 1.05), px + 0.3, 3.25, pz + 0.2,
              GREEN, Enum.Material.Grass, "Ball")
          else -- wheat: stalk + grain head
            B("Deep6WheatStalk", Vector3.new(0.2, 3.8, 0.2), px, 3.7, pz,
              Color3.fromRGB(196, 164, 92), Enum.Material.Grass, "Cyl", 0, 0, math.pi / 2)
            B("Deep6WheatHead", Vector3.new(0.75, 1.7, 0.75), px, 6.1, pz,
              Color3.fromRGB(232, 196, 104), Enum.Material.Grass, "Ball")
          end
        end
      end
    end
    -- CrewA declutter: menu totem boards removed (menu/prices
    -- live in the TAKE A JOB / UPGRADES tabs). The modeled pizzas
    -- stay as a tiered display stand: post + 3 round trays.
    for _, tx in ipairs({ -16.5, 16.5 }) do
      B("Deep6MenuPost", Vector3.new(0.8, 9.5, 0.8), tx, 4.75, 45, WOOD,
        Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2, true)
      for r = 0, 2 do
        B("Deep6MenuTray", Vector3.new(0.32, 4.6 - r * 0.5, 4.6 - r * 0.5),
          tx, 8.05 + r * 2.9, 45.55, WOOD, Enum.Material.WoodPlanks,
          "Cyl", 0, 0, math.pi / 2, true)
      end
      for r = 0, 2 do
        local py = 12.2 - r * 2.9
        B("Deep6MenuPizza", Vector3.new(0.35, 2.35, 2.35), tx - 0.55, py, 45.55,
          CRUST, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
        B("Deep6MenuCheese", Vector3.new(0.4, 2.0, 2.0), tx - 0.55, py, 45.58,
          CHEESE, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
        for k = 0, 3 do
          local ang = k * 1.7 + r
          B("Deep6MenuPep", Vector3.new(0.45, 0.62, 0.62),
            tx - 0.55 + math.cos(ang) * 0.55, py + math.sin(ang) * 0.55, 45.62,
            ({ RED, GREEN, Color3.fromRGB(240, 140, 40), Color3.fromRGB(150, 90, 60) })[k + 1],
            Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
        end
        -- CrewA: menu text/price bars removed with the board;
        -- a basil sprig + tomato carry the tier instead.
        B("Deep6MenuBasil", Vector3.new(0.5, 0.9, 0.9), tx + 1.55, py, 45.62,
          GREEN, Enum.Material.Grass, "Ball")
        B("Deep6MenuTomato", Vector3.new(0.85, 0.85, 0.85), tx + 1.55, py - 1.05, 45.62,
          RED, Enum.Material.SmoothPlastic, "Ball")
      end
      B("Deep6MenuCap", Vector3.new(1.5, 1.5, 1.5), tx, 15.9, 45, CHEESE,
        Enum.Material.SmoothPlastic, "Ball")
    end
    -- flour sacks + crates by the gardens (modeled, off-lane)
    for _, sp in ipairs({ { -19.5, 57 }, { 19.5, 57 }, { -19.5, 67 }, { 19.5, 67 } }) do
      B("Deep6FlourSack", Vector3.new(2.6, 3.1, 2.6), sp[1], 1.55, sp[2],
        Color3.fromRGB(238, 228, 204), Enum.Material.Fabric, "Ball", 0, 0, 0, true)
      B("Deep6SackBand", Vector3.new(2.75, 0.85, 2.75), sp[1], 1.9, sp[2],
        RED, Enum.Material.Fabric, "Ball")
      B("Deep6SackTie", Vector3.new(1.1, 0.9, 1.1), sp[1], 3.35, sp[2],
        Color3.fromRGB(222, 206, 172), Enum.Material.Fabric, "Ball")
    end
    local n = 0
    for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
    print(string.format("DEEP6 pizza dressing parts=%d", n))
  end
end
-- DEEP7 detail: right foreground oven hero (brick dome, fire glow,
-- chimney smoke rings, pizza-box stack, peel leaning). Off-lane.
do
  local WS = workspace
  if not WS:FindFirstChild("Deep7Dressing") then
    local root = Instance.new("Model"); root.Name = "Deep7Dressing"; root.Parent = WS
    local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, collide, transp)
      local p = Instance.new("Part")
      p.Name = name; p.Size = size
      p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
      p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
      if shape == "Ball" then p.Shape = Enum.PartType.Ball
      elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
      p.Anchored = true; p.CanCollide = collide == true
      p.CanQuery = collide == true; p.CanTouch = false
      p.Transparency = transp or 0; p.CastShadow = false; p.Parent = root
      return p
    end
    local cx, cz = 34, 44 -- LOOP3 clear of the entry lane
    local BRICK = Color3.fromRGB(176,84,58)
    local BRICK2 = Color3.fromRGB(150,66,46)
    local CREAM = Color3.fromRGB(255,240,214)
    local RED = Color3.fromRGB(206,62,48)
    B("Deep7OvenBase", Vector3.new(18,1,13), cx,0.5,cz, Color3.fromRGB(150,148,144), Enum.Material.Concrete, nil,0,0,0,true)
    B("Deep7OvenBody", Vector3.new(13,7,9), cx,4.5,cz-1, BRICK, Enum.Material.Brick, nil,0,0,0,true)
    for i=0,3 do -- brick course lines
      B("Deep7BrickLine", Vector3.new(13.2,0.32,9.2), cx,2.2+i*1.7,cz-1, BRICK2, Enum.Material.Brick)
    end
    B("Deep7OvenDome", Vector3.new(11,6,8), cx,9.6,cz-1, BRICK2, Enum.Material.Brick, "Ball",0,0,0,true)
    B("Deep7OvenMouth", Vector3.new(6.4,4.6,1.2), cx,4.6,cz+3.6, Color3.fromRGB(38,26,22), Enum.Material.SmoothPlastic)
    B("Deep7OvenArch", Vector3.new(7.6,1.4,1.0), cx,7.3,cz+3.7, CREAM, Enum.Material.SmoothPlastic)
    for i=0,4 do -- fire glow + logs + pizza inside mouth
      B("Deep7Flame", Vector3.new(1.1,1.8+(i%3)*0.7,1.1), cx-2.2+i*1.1,3.4,cz+3.9,
        ({Color3.fromRGB(240,110,40),Color3.fromRGB(255,170,50),Color3.fromRGB(255,220,90)})[i%3+1],
        Enum.Material.Neon, "Ball")
    end
    B("Deep7OvenPizza", Vector3.new(0.4,3.6,3.6), cx+1.6,3.1,cz+4.4, Color3.fromRGB(250,196,72),
      Enum.Material.SmoothPlastic, "Cyl", 0,0,math.pi/2)
    for k=0,4 do
      local a=k*1.35
      B("Deep7OvenPep", Vector3.new(0.5,0.8,0.8), cx+1.6+math.cos(a)*1.0,3.1+math.sin(a)*1.0,cz+4.65,
        RED, Enum.Material.SmoothPlastic, "Cyl", 0,0,math.pi/2)
    end
    B("Deep7Chimney", Vector3.new(4.5,2.0,2.0), cx+3.8,13.6,cz-2, BRICK, Enum.Material.Brick, "Cyl", 0,0,math.pi/2, true)
    for i=0,4 do -- smoke rings
      B("Deep7Smoke", Vector3.new(1.6+i*0.55,1.3,1.6+i*0.55), cx+3.8+math.sin(i*1.4)*0.8,15.6+i*1.5,cz-2,
        Color3.fromRGB(235,238,242), Enum.Material.SmoothPlastic, "Ball", 0,0,0,false,0.35)
    end
    for i=0,5 do -- pizza box stack left
      B("Deep7PizzaBox", Vector3.new(5.6,0.85,5.6), cx-8.6,1.5+i*0.92,cz+3.4,
        i%2==0 and CREAM or Color3.fromRGB(240,222,188), Enum.Material.Cardboard, nil,0,(i%3-1)*0.12,0,true)
      B("Deep7BoxBand", Vector3.new(5.7,0.4,1.4), cx-8.6,1.5+i*0.92,cz+3.4, RED, Enum.Material.SmoothPlastic, nil,0,(i%3-1)*0.12,0)
    end
    -- peel leaning right: flat head + long handle
    B("Deep7PeelHead", Vector3.new(0.35,4.4,4.4), cx+7.6,3.2,cz+3.8, Color3.fromRGB(200,205,212),
      Enum.Material.Metal, "Cyl", 0,0,math.pi/2, true)
    B("Deep7PeelHandle", Vector3.new(0.45,7.5,0.45), cx+8.6,6.4,cz+3.2, Color3.fromRGB(140,96,58),
      Enum.Material.Wood, "Cyl", 0,0,math.rad(18))
    local n=0
    for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
    print(string.format("DEEP7 pizza dressing parts=%d", n))
  end
end

-- ===== FACADE DETAIL PASS (2026-12-31, Bobby: buildings read 2000s
-- Roblox vs the UI) ===== Spawn-facing main building gets layered
-- trim: cornice dentils, pilaster caps, window frames/mullions/sills,
-- awning scallops, sign dressing, roof crest/shingles, material
-- bands. Perf-aware: ~150 parts, anchored, no collide/query/touch,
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
	local CREAM = Color3.fromRGB(250, 243, 228)
	local RED = Color3.fromRGB(190, 60, 48)
	local STONE = Color3.fromRGB(214, 200, 178)
	-- restaurant front z=34, width 152, parapet y~15.6, ridge y~23
	box("FacadeCornice2", 0, 15.0, 35.0, 154, 0.6, 1.6, CREAM, Enum.Material.Marble)
	for i = 0, 24 do
		box("FacadeDentil", -72 + i * 6, 14.4, 35.0, 2.4, 0.65, 1.2, RED, Enum.Material.Slate)
	end
	for _, sx in ipairs({ -1, 1 }) do -- stone quoins up both corners
		for i = 0, 6 do
			box("Quoin", sx * 74.6, 1.6 + i * 2.1, 34.9, i % 2 == 0 and 3.4 or 2.4, 1.7, 1.1,
				STONE, Enum.Material.Marble)
		end
		-- gutter downspout at each front corner
		part("Downspout", Vector3.new(0.65, 15, 0.65),
			CFrame.new(sx * 72.5, 7.5, 35.6), Color3.fromRGB(110, 80, 66),
			Enum.Material.Metal, "Cyl")
	end
	-- sign backer + bulb border around NONNA'S PIZZA (y 12.6, w 34)
	box("SignBacker", 0, 12.6, 34.95, 37, 5.6, 0.5, Color3.fromRGB(90, 40, 34), Enum.Material.Wood)
	for i = 0, 12 do
		part("SignBulb", Vector3.new(0.85, 0.85, 0.85),
			CFrame.new(-18 + i * 3, 15.55, 35.3), Color3.fromRGB(255, 220, 130),
			Enum.Material.Neon, "Ball")
		part("SignBulb", Vector3.new(0.85, 0.85, 0.85),
			CFrame.new(-18 + i * 3, 9.65, 35.3), Color3.fromRGB(255, 220, 130),
			Enum.Material.Neon, "Ball")
	end
	-- awning scallop edge + flower boxes under both window walls
	for _, cx in ipairs({ -42, 42 }) do
		for i = 0, 11 do
			part("AwningScallop", Vector3.new(2.6, 1.7, 1.2),
				CFrame.new(cx - 27.5 + i * 5, 9.2, 38.6),
				i % 2 == 0 and RED or CREAM, Enum.Material.Fabric, "Ball")
		end
		for _, fx in ipairs({ cx - 18, cx, cx + 18 }) do
			box("WindowBox", fx, 1.9, 35.3, 13, 1.7, 2.0,
				Color3.fromRGB(140, 95, 60), Enum.Material.WoodPlanks)
			for i = 0, 5 do
				part("WindowBloom", Vector3.new(1.6, 1.6, 1.6),
					CFrame.new(fx - 5 + i * 2, 3.1, 35.3),
					i % 2 == 0 and Color3.fromRGB(255, 110, 130)
						or Color3.fromRGB(255, 240, 200),
					Enum.Material.SmoothPlastic, "Ball")
			end
		end
	end
	-- menu boards flanking the entrance
	for _, sx in ipairs({ -1, 1 }) do
		box("MenuBoard", sx * 13.5, 6.4, 35.1, 6.4, 8.6, 0.45,
			Color3.fromRGB(52, 46, 42), Enum.Material.Slate)
		box("MenuFrame", sx * 13.5, 10.9, 35.15, 7.2, 0.7, 0.55,
			Color3.fromRGB(140, 95, 60), Enum.Material.Wood)
		for i = 0, 4 do
			box("MenuLine", sx * 13.5, 9.2 - i * 1.45, 35.4, 4.6 - (i % 2) * 1.2, 0.32, 0.2,
				CREAM, Enum.Material.SmoothPlastic)
		end
	end
	-- ridge crest tiles along the roof peak
	for i = 0, 20 do
		part("RidgeCrest", Vector3.new(2.4, 3.4, 2.4),
			CFrame.new(-70 + i * 7, 23.9, -12) * CFrame.Angles(0, 0, math.pi / 2),
			i % 2 == 0 and Color3.fromRGB(198, 110, 74) or Color3.fromRGB(176, 92, 62),
			Enum.Material.Slate, "Cyl")
	end
	print(string.format("FACADE pass parts=%d", n))
end)()


-- Crew C detail: flour-sack stack + tomato crate on the plaza west
-- of the hired-crew rig spots (-19,46; rigs x-15..-6, spawn->door
-- corridor x~0 clear). Modeled sacks (body/top fold/stripe) and a
-- slatted crate with tomatoes; decor only, no sign/prompt.
do
	local g = model(worldRoot, "CrewCFlourSacks")
	for i = 0, 2 do
		local sx, sy, sz = -19.2 + (i % 2) * 1.7, 0.85 + math.floor(i / 2) * 1.55, 46 + (i % 2) * 0.4
		box(g, sx, sy, sz, 1.9, 1.6, 1.3, Color3.fromRGB(238, 228, 204),
			Enum.Material.Fabric, i * 14 - 10, { name = "FlourSack", query = false, shadow = true })
		box(g, sx, sy + 0.85, sz, 1.5, 0.28, 1.0, Color3.fromRGB(226, 212, 182),
			Enum.Material.Fabric, i * 14 - 10, { name = "SackFold", query = false })
		box(g, sx, sy + 0.1, sz + 0.67, 1.2, 0.5, 0.06, Color3.fromRGB(196, 52, 42),
			Enum.Material.SmoothPlastic, i * 14 - 10, { name = "SackStripe", query = false })
	end
	local cx, cz = -19.4, 48.6
	for _, sgn in ipairs({ -1, 1 }) do
		box(g, cx, 0.55, cz + sgn * 1.05, 3.2, 0.32, 0.24, Color3.fromRGB(150, 108, 66),
			Enum.Material.WoodPlanks, 0, { name = "TomatoCrateSlat", query = false, shadow = true, tex = "wood" })
		box(g, cx + sgn * 1.5, 0.55, cz, 0.24, 0.32, 2.3, Color3.fromRGB(150, 108, 66),
			Enum.Material.WoodPlanks, 0, { name = "TomatoCrateSlat", query = false })
	end
	box(g, cx, 0.18, cz, 3.2, 0.24, 2.3, Color3.fromRGB(134, 96, 58),
		Enum.Material.WoodPlanks, 0, { name = "TomatoCrateBase", query = false })
	for i = 0, 5 do
		ball(g, cx - 1.05 + (i % 3) * 1.05, 0.95, cz - 0.5 + math.floor(i / 3) * 1.0,
			0.85, 0.8, 0.85, Color3.fromRGB(214, 48, 38), Enum.Material.SmoothPlastic,
			{ name = "CrateTomato", query = false })
		box(g, cx - 1.05 + (i % 3) * 1.05, 1.38, cz - 0.5 + math.floor(i / 3) * 1.0,
			0.4, 0.12, 0.4, Color3.fromRGB(62, 140, 66), Enum.Material.SmoothPlastic, i * 30,
			{ name = "TomatoTop", query = false })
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
	-- PIZZA: spawn (0,62) dining (20,30) upgrades/shop (-30,30);
	-- trophy wall was x72 deep east, restaurant wings to x+-136
	-- with bakery/florist + skyline city backdrop. Rect 124x140.
	local RECT = { -62, -62, 62, 78 }
	local hub = findPath("PizzaShopWorld/HubRestaurant")
	killRoot("RefBarMarket")
	for _, n in ipairs({ "WorkBDressing", "WorkBFratDressing", "DeepRoundDressing",
		"Deep6Dressing", "Deep5Dressing", "Deep2Dressing", "Deep7Dressing", "FacadePass" }) do
		killRoot(n) -- skyline city block + dressing/mini-prop passes
	end
	-- trophy display moves to a stand by the dining corner (plaques + sign
	-- + prompt); backing panel added below
	-- CrewA: delivery counter/prompt/sign sat at x65-70, outside
	-- RECT, so the cull deleted the on-foot delivery start entirely.
	-- Shift the existing parts in (no new props): counter x55.5.
	moveNamed(hub, "DeliveryCounter", -14, 0)
	moveNamed(hub, "DeliveryTop", -14, 0)
	moveNamed(hub, "DeliveryPromptAnchor", -14, 0)
	moveSignTexts(hub, { ["DELIVERY PICKUP"] = true }, -14, 0)
	moveNamed(hub, "R8TrophyPlaque", -28, 14)
	moveSignTexts(hub, { ["TROPHY HALL"] = true }, -28, 14)
	movePath("PizzaShopWorld/HubRestaurant/R8TrophyPromptAnchor", -28, 14)
	-- one sign per station; menu keeps the center menu board only
	killSignClutter(hub)
	killSignTexts(hub, {
		["TODAY"] = true, ["SHIFTS"] = true, ["PLEASE WAIT"] = true,
		["BAKERY"] = true, ["FLORIST"] = true, ["ENTER"] = true,
		["MARGHERITA 26"] = true, ["SUPREME 42"] = true,
		["NAPOLI"] = true, ["FORNO"] = true, ["HOST"] = true,
		["MENU"] = true, ["OPEN"] = true, ["PIZZA"] = true,
		["NOW HIRING"] = true,
		["GELATO"] = true, ["NAPKINS - PARMESAN"] = true,
		["YOUR TROPHIES"] = true,
		["STAFF ROOM"] = true, ["DELIVERY SCOOTER"] = true,
	})
	-- mini tableware + side-wing dining clutter
	killNamed(hub, { StringBulb = true, StringWire = true, R5TablePep = true, R5Plate = true, R5Cutlery = true,
		RugDiamond = true, MatRib = true, GarlandBulb = true })
	-- cut the restaurant wings at |x|<=58: cull outside rect, then
	-- clamp over-wide centered slabs (floor/roof/walls) to fit
	cullOutside(hub, RECT, nil, { NpcPart = true })
	for _, p in ipairs(partsOf(hub)) do
		if p.Parent and p.Size.X > 116 and math.abs(p.Position.X) < 8
			and math.abs(p.CFrame.LookVector.X) < 0.1 then
			p.Size = Vector3.new(116, p.Size.Y, p.Size.Z)
		end
	end
	thin(hub, { TexSpeckle = true, GrassTuft = true,
		PlanterFlower = true, HangingLamp = true }, 2)
	thinModels(hub, { Plant = 2, Tree = 2 })
	killNamed(hub, { Plate = true, PlateInner = true, Glass = true,
		Pepperoni = true, MarbleVein = true }) -- tabletop mini props
	-- keep one parked scooter by the door, drop the rest
	local scooters = {}
	for _, c in ipairs(hub:GetChildren()) do
		if c.Name == "DeliveryScooter" then scooters[#scooters + 1] = c end
	end
	for i, s in ipairs(scooters) do if i > 1 then kill(s) end end
	clearCorridor(hub, 0, 62, 0, 34, 5, { NpcPart = true })
	clampNpcs(npcs, { -50, -50, 50, 66 })
	compactVehicles(VEH.list, RECT)
	clampSlabs(hub, RECT)
	local g = finishHub(RECT, Color3.fromRGB(196, 188, 172), Color3.fromRGB(70, 140, 76),
		Color3.fromRGB(238, 226, 204),
		{ { 0, 62, 0, 36 }, { 0, 62, -30, 40 }, { 0, 62, 38, 44 } })
	-- trophy stand backing + restaurant end walls where wings were cut
	local function extra(name, x, y, z, sx, sy, sz, color)
		local p = Instance.new("Part")
		p.Name = name p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(x, y, z) p.Color = color
		p.Material = Enum.Material.SmoothPlastic p.Anchored = true
		p.CanCollide = true p.Parent = g
	end
	extra("TrophyStandBack", 45.5, 7, 30, 1, 14, 22, Color3.fromRGB(120, 82, 52))
	extra("TrophyStandPost", 45.5, 2, 21, 1.4, 4, 1.4, Color3.fromRGB(96, 64, 40))
	extra("TrophyStandPost", 45.5, 2, 39, 1.4, 4, 1.4, Color3.fromRGB(96, 64, 40))
	extra("EndWallW", -58, 6, -11, 2, 12, 92, Color3.fromRGB(168, 92, 72))
	extra("EndWallE", 58, 6, -11, 2, 12, 92, Color3.fromRGB(168, 92, 72))
	report("pizza", RECT)
end)()

---------------------------------------------------------------- DETAIL WAVE (2027-01-01 crew audit)
-- Patio ingredient garden cart SE of spawn (50,64), clear of the
-- spawn->door path and patio tables: wood cart with spoked wheels,
-- tomato trellis with vines + fruit, basil pots, wheat sheaf, flour
-- sacks and a crate of peppers. One readable hero, no sign/board
-- (TAKE A JOB / UPGRADES tabs own info), collide on cart body only,
-- rest query=false. Built after hub-compact so the cull cannot eat it.
do
	local m = model(worldRoot, "GardenCart")
	local cx, cz = 50, 64
	local wood = Color3.fromRGB(150, 102, 62)
	local woodDark = Color3.fromRGB(110, 72, 42)
	box(m, cx, 0.16, cz, 13, 0.32, 10, Color3.fromRGB(196, 178, 156),
		Enum.Material.Concrete, 0, { name = "GardenPad", collide = true, tex = "concrete", texFaces = "Top" })
	-- cart bed with slatted sides (wood texture) + handles
	box(m, cx, 2.6, cz, 8.6, 0.5, 5.0, wood, Enum.Material.WoodPlanks, 0,
		{ name = "GardenCartBed", collide = true, shadow = true, tex = "wood", texFaces = "Top" })
	for _, sz in ipairs({ -2.35, 2.35 }) do
		for i = 0, 2 do
			box(m, cx, 3.35 + i * 0.72, cz + sz, 8.6, 0.5, 0.28, i % 2 == 0 and wood or woodDark,
				Enum.Material.WoodPlanks, 0, { name = "GardenCartSlat", query = false, tex = "wood" })
		end
	end
	for _, sx in ipairs({ -4.15, 4.15 }) do
		box(m, cx + sx, 3.7, cz, 0.3, 2.2, 5.0, woodDark, Enum.Material.WoodPlanks, 0,
			{ name = "GardenCartEnd", collide = true, shadow = true })
	end
	for _, sz in ipairs({ -1.6, 1.6 }) do
		P(m, Vector3.new(0.34, 4.6, 0.34), CFrame.new(cx - 6.1, 2.5, cz + sz) * CFrame.Angles(0, 0, math.rad(64)),
			woodDark, Enum.Material.Wood, { name = "GardenCartHandle", shape = Enum.PartType.Cylinder, query = false })
	end
	-- spoked wheels: rim ring segments, hub, spokes
	for _, sz in ipairs({ -2.85, 2.85 }) do
		for i = 0, 9 do
			local a = i / 10 * math.pi * 2
			box(m, cx + math.cos(a) * 1.85, 1.95 + math.sin(a) * 1.85, cz + sz,
				1.25, 0.42, 0.4, woodDark, Enum.Material.Wood, math.deg(a) + 90,
				{ name = "GardenWheelRim", query = false })
		end
		for i = 0, 3 do
			local a = i / 4 * math.pi
			P(m, Vector3.new(0.3, 3.5, 0.3), CFrame.new(cx, 1.95, cz + sz) * CFrame.Angles(0, 0, a),
				wood, Enum.Material.Wood, { name = "GardenWheelSpoke", shape = Enum.PartType.Cylinder, query = false })
		end
		P(m, Vector3.new(0.7, 0.95, 0.95), CFrame.new(cx, 1.95, cz + sz) * CFrame.Angles(math.rad(90), 0, 0),
			Color3.fromRGB(196, 62, 44), Enum.Material.Metal, { name = "GardenWheelHub", shape = Enum.PartType.Cylinder, query = false })
	end
	box(m, cx + 3.4, 1.1, cz, 0.5, 2.2, 4.4, woodDark, Enum.Material.Wood, 0,
		{ name = "GardenCartLeg", collide = true })
	-- soil bed + tomato trellis: stakes, crossbars, vines, fruit, leaves
	box(m, cx - 1.4, 3.15, cz, 5.4, 0.55, 4.2, Color3.fromRGB(88, 62, 44),
		Enum.Material.Ground, 0, { name = "GardenSoil", query = false })
	for _, sx in ipairs({ -3.6, 0.8 }) do
		P(m, Vector3.new(0.32, 6.4, 0.32), CFrame.new(cx + sx, 6.2, cz - 1.4),
			woodDark, Enum.Material.Wood, { name = "GardenStake", shape = Enum.PartType.Cylinder, collide = true })
		P(m, Vector3.new(0.32, 6.4, 0.32), CFrame.new(cx + sx, 6.2, cz + 1.4),
			woodDark, Enum.Material.Wood, { name = "GardenStake", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 2 do
		P(m, Vector3.new(4.6, 0.24, 0.24), CFrame.new(cx - 1.4, 5.2 + i * 1.7, cz - 1.4) * CFrame.Angles(0, 0, math.rad(90)),
			wood, Enum.Material.Wood, { name = "GardenTrellisBar", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(4.6, 0.24, 0.24), CFrame.new(cx - 1.4, 5.2 + i * 1.7, cz + 1.4) * CFrame.Angles(0, 0, math.rad(90)),
			wood, Enum.Material.Wood, { name = "GardenTrellisBar", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 11 do
		local t = i / 11
		local vx = cx - 3.4 + t * 4.2
		local vy = 4.1 + t * 4.6
		P(m, Vector3.new(0.2, 1.15, 0.2),
			CFrame.new(vx, vy, cz + math.sin(t * 9) * 1.15) * CFrame.Angles(math.sin(t * 9) * 0.7, 0, math.rad(-38)),
			Color3.fromRGB(62, 138, 70), Enum.Material.Grass, { name = "GardenVine", shape = Enum.PartType.Cylinder, query = false })
		if i % 2 == 0 then
			ball(m, vx + 0.35, vy - 0.45, cz + math.sin(t * 9) * 1.15 + 0.4, 0.95, 0.9, 0.95,
				Color3.fromRGB(206, 52, 38), Enum.Material.SmoothPlastic, { name = "GardenTomato", query = false, refl = 0.25 })
			ball(m, vx + 0.35, vy + 0.05, cz + math.sin(t * 9) * 1.15 + 0.4, 0.42, 0.24, 0.42,
				Color3.fromRGB(52, 138, 66), Enum.Material.Grass, { name = "GardenTomatoStem", query = false })
		else
			ball(m, vx - 0.4, vy + 0.3, cz + math.sin(t * 9) * 1.15 - 0.35, 1.15, 0.5, 0.8,
				Color3.fromRGB(74, 160, 82), Enum.Material.Grass, { name = "GardenLeaf", query = false })
		end
	end
	-- basil pots + pepper crate + flour sacks on the other half of the bed
	for i = 0, 2 do
		local px = cx + 2.3 + (i % 2) * 1.7
		local pz = cz - 1.35 + math.floor(i / 2) * 2.4 + (i % 2) * 0.5
		P(m, Vector3.new(1.35, 1.25, 1.35), CFrame.new(px, 3.55, pz),
			Color3.fromRGB(176, 96, 66), Enum.Material.Brick, { name = "GardenBasilPot", shape = Enum.PartType.Cylinder, query = false, tex = "brick" })
		for k = 0, 4 do
			local a = k / 5 * math.pi * 2
			ball(m, px + math.cos(a) * 0.42, 4.5 + (k % 2) * 0.3, pz + math.sin(a) * 0.42,
				0.85, 0.55, 0.65, Color3.fromRGB(52, 150, 74), Enum.Material.Grass, { name = "GardenBasil", query = false })
		end
	end
	box(m, cx + 2.9, 3.45, cz + 1.55, 2.6, 1.15, 1.9, wood, Enum.Material.WoodPlanks, -7,
		{ name = "GardenPepperCrate", query = false, tex = "wood" })
	for i = 0, 5 do
		ball(m, cx + 2.15 + (i % 3) * 0.8, 4.25, cz + 1.2 + math.floor(i / 3) * 0.75,
			0.62, 0.95, 0.62, i % 2 == 0 and Color3.fromRGB(64, 170, 80) or Color3.fromRGB(240, 190, 60),
			Enum.Material.SmoothPlastic, { name = "GardenPepper", query = false, refl = 0.2 })
	end
	for i = 0, 1 do
		ball(m, cx - 5.6, 1.05, cz + 2.9 - i * 2.3, 2.5, 2.1, 1.9,
			Color3.fromRGB(238, 226, 196), Enum.Material.Fabric, { name = "GardenFlourSack", collide = true, shadow = true })
		box(m, cx - 5.6, 1.35, cz + 3.88 - i * 2.3, 1.6, 0.85, 0.1, Color3.fromRGB(196, 62, 44),
			Enum.Material.Fabric, 0, { name = "GardenFlourLabel", query = false })
	end
	-- wheat sheaf leaning on the cart end
	for i = 0, 5 do
		local lean = math.rad(-16 + i * 3)
		P(m, Vector3.new(0.16, 4.8, 0.16), CFrame.new(cx + 4.9, 2.6, cz - 1.2 + i * 0.42) * CFrame.Angles(0, 0, lean),
			Color3.fromRGB(222, 190, 120), Enum.Material.Grass, { name = "GardenWheatStalk", shape = Enum.PartType.Cylinder, query = false })
		ball(m, cx + 4.9 + math.sin(-lean) * 2.5, 5.15, cz - 1.2 + i * 0.42, 0.5, 1.15, 0.5,
			Color3.fromRGB(238, 206, 130), Enum.Material.Grass, { name = "GardenWheatHead", query = false })
	end
end
