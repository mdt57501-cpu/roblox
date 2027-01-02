--!nonstrict
--[[
	Car Detailing Simulator v1 -- SERVER (single Script, ServerScriptService)

	Unique verb: MULTI-STAGE AIM WORK PER PANEL. Walking over a car does
	nothing. Every panel (door, hood, roof, glass, wheel, seat, engine
	bay...) is a sequence of stages and only the correct next tool,
	aimed and held/dragged over that panel, advances it:
	  exterior : foam cannon -> scrub mitt -> rinse -> dry towel
	             (+ clay / polish / wax on bigger jobs)
	  wheels   : foam -> wheel brush -> rinse -> dry -> dressing
	  glass    : foam -> mitt -> rinse -> dry (+ rain wax on full jobs)
	  interior : vacuum nozzle -> wipe-down
	  engine   : foam -> mitt/brush -> rinse -> dry
	Rinsing foam you have not scrubbed washes the foam off (back to
	dirty). Rinsed panels left wet >100s form water spots: the dry
	towel then works at half power on those nodes until they are gone.
	Server owns authoritative coverage nodes (invisible) for percent /
	zones / pay / save-resume; the client renders each panel as a
	procedural EditableImage mask (foam adds white, mitt erases dirt in
	crisp strokes, rinse leaves a wet sheen, dry clears it, wax adds a
	warm gloss). No uploaded textures, no external asset IDs. Sound is
	hook-only (client SOUND config, EMPTY placeholder IDs, silent-safe;
	volume/mute prefs persist here via SetSoundPrefs).

	Structure (template: Pressure Wash v8): generous detailing-shop hub
	(~520x420) + PRIVATE job sites. Taking a job builds your own copy
	(driveway / garage / showroom / fleet yard) in a far slot (16 base,
	auto-expanding to 32) and teleports only you there; another player
	on the same job gets a fully independent site. Mixed tiers:
	QUICK one-car washes and BIG full-detail / fleet projects; either
	tier removable via CONFIG.EnabledTiers. Save/resume is exact
	(node stage string), finish/leave tears the site down.

	ROUND 6: runabout passenger seat + empty auto-return, adversarial
	co-op hardening (one-shot finish, member-only flush), prestige/
	contracts/seasonal (Car Show Season flag OFF) progression.
	Remote contract (ReplicatedStorage/Remotes):
	  ToolAim(hitPos, active, toolId)  client -> server (~10/sec)
	  SetTool(toolId) / BuyUpgrade(id) client -> server
	  TakeJob(jobId) / FinishJob() / LeaveJob()  client -> server
	  StateUpdate(table) / Toast(string)         server -> client
	  ToolFX(player, hitPos, toolId)             server -> all clients
	  PanelInit(table) / PanelStroke(table) / PanelClear() server -> owner
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	EnabledTiers = { big = true, quick = true }, -- flip one off = tier gone
	ToolMinInterval = 0.07,
	SpotAfterSeconds = 100, -- rinsed-and-left-wet -> water spots
	AutosaveInterval = 120,
	DataStoreName = "CarDetailingV1_v1",
	SaveSurfaceVersion = 1, -- bump when panel/node layout changes
	ProgressSaveMinInterval = 8,
	MaxAnimatedNpcs = 28, -- perf cap: extra site customers idle static
	-- WAVE 4 concurrency caps (streaming OFF, every site replicates to
	-- everyone): hub 4,515 parts + worst site 1,333. Total 24 keeps a
	-- full server <= ~36.5k parts; BIG capped at 12 (long occupancy +
	-- 60-74 client mask panels each). QUICK bypasses the BIG cap and
	-- only queues if the total cap is also full. Overflow = FIFO queue.
	MaxConcurrentBigSites = 12, MaxConcurrentSites = 24,
	PartBudgetHub = 4550, PartBudgetSite = 1500, -- streaming-off guardrails (warn-only prints)
	TransitionCooldown = 0.7, -- take/leave/finish spam debounce (site rebuild guard)
	-- Round 5 co-op mask sync: OFF by default, solo unchanged. Enable
	-- with Coop.Enabled=true or Workspace attribute CoopEnabled=true.
	-- Stroke events (not pixels) are sequenced + batched to the crew;
	-- late join = snapshot stage string + bounded stroke log.
	Coop = { Enabled = false, PaySplit = "equal", MaxCrew = 2,
		InviteExpireSeconds = 45, InviteCooldown = 3, RespondCooldown = 0.8,
		LeaveCooldown = 0.8, MaxCandidates = 12 }, -- round7 real invite UI
	Vehicle = { PassengerEnabled = false, AutoReturnEnabled = false, -- Jan 1: parked decoration only
		AutoReturnSeconds = 120, AutoReturnMinDist = 18 },
	Progression = { PrestigeEnabled = true, PrestigeLevel = 15,
		PrestigeMax = 10, PrestigePayPer = 0.02, ContractsEnabled = true,
		SeasonalEnabled = false, SeasonalName = "Summer Car Show Season",
		SeasonalDecorCap = 300, -- round7 first-season decor, flag OFF
		-- round8 second season (decor only, no economy): Winter Lights
		-- Detail Nights. Flag OFF; Workspace attribute Seasonal2Enabled.
		-- If both seasons are on, season 2 wins (one folder at a time,
		-- so the perf cap is never doubled) and the season-1 contract
		-- pauses until season 2 is switched off.
		Seasonal2Enabled = false, Seasonal2Name = "Winter Lights Detail Nights",
		Seasonal2DecorCap = 260 },
	-- round8 ambience: gentle day->golden->evening lighting cycle
	-- (never dark: mask readability floor) + NPC schedule lines +
	-- work-light brightening at evening. Weather is visual-only
	-- client drizzle on the plaza, flag OFF (attribute WeatherEnabled).
	Ambience = { DayNightEnabled = true, CycleSeconds = 720,
		WeatherEnabled = false, WeatherCap = 48 },
	ShopPos = Vector3.new(0, 4, -38), -- hub-compact
	HubSpawn = Vector3.new(0, 3.2, 62),
}

-- CREW (real, persisted): stats/wages match the WORKERS cards.
-- Wage is charged ONLY on a finished job, only for crew who actually
-- detailed panels on it: QUICK = asking wage, BIG = wage x6 (long job),
-- total capped at 35% of the owner's share so wages can never
-- softlock/negative a payday. Hiring/firing/assigning is free.
CONFIG.WorkerCap = 3
CONFIG.WorkerRoles = { "Washer", "Polisher", "Interior Pro", "Finisher" }
CONFIG.WorkerDefs = {
	{ id = 1, name = "Alex R.", speed = 5, skill = 2, stamina = 2, wage = 45, role = "Washer" },
	{ id = 2, name = "Jordan M.", speed = 2, skill = 4, stamina = 4, wage = 50, role = "Polisher" },
	{ id = 3, name = "Sam K.", speed = 3, skill = 5, stamina = 2, wage = 50, role = "Interior Pro" },
	{ id = 4, name = "Riley T.", speed = 3, skill = 2, stamina = 3, wage = 40, role = "Finisher" },
	{ id = 5, name = "Casey L.", speed = 4, skill = 3, stamina = 5, wage = 60, role = "Washer" },
	{ id = 6, name = "Jamie P.", speed = 5, skill = 4, stamina = 3, wage = 60, role = "Polisher" },
	{ id = 7, name = "Taylor W.", speed = 5, skill = 5, stamina = 3, wage = 65, role = "Interior Pro" },
	{ id = 8, name = "Morgan D.", speed = 2, skill = 3, stamina = 2, wage = 35, role = "Finisher" },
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
-- worker after they cleared leaves/panels does not dodge the wage
-- (Mining pattern). workerCleared persists with saved job progress,
-- so leaving/rejoining cannot dodge it either.
function CONFIG.crewWageDue(d, job, ownerShare)
	local cleared = (job and job.workerCleared) or {}
	local tier = job and (job.tier or (job.tpl and job.tpl.def.tier))
	local mult = tier == "big" and 6 or 1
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
-- workerCleared persistence: {[workerId]=amount} in memory; saved with
-- STRING keys (DataStore-safe), read back accepting string or numeric
-- keys, only known worker ids, capped. This is what makes the wage
-- fire-proof and leave/rejoin-proof: it rides the saved job progress.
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

function CONFIG.workerDefsState(d, job)
	local hiredRole = {}
	for _, e in ipairs(d.crew or {}) do hiredRole[e.id] = e.role end
	local out = {}
	for _, def in ipairs(CONFIG.WorkerDefs) do
		out[#out + 1] = { id = def.id, name = def.name, speed = def.speed,
			skill = def.skill, stamina = def.stamina, wage = def.wage,
			role = hiredRole[def.id] or def.role, hired = hiredRole[def.id] ~= nil,
			clearedThisJob = (job and job.workerCleared and job.workerCleared[def.id]) or 0 }
	end
	return out
end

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

-- Tools: radius = work disc (studs), power = node progress per tick at
-- centre (node stage needs 1.0), reach = max HRP->hit distance,
-- water = tank drain per tick. Contact tools are close work; foam /
-- rinse are sprayed from further back. Upgrades widen/strengthen them
-- and visibly change the tool model in your hand + hub display rack.
local TOOLS = {
	foam   = { name = "Foam Cannon",  radius = 1.9,  power = 0.55, reach = 20, water = 0.12, key = "1" },
	mitt   = { name = "Scrub Mitt",   radius = 1.15, power = 0.42, reach = 10, water = 0,    key = "2" },
	rinse  = { name = "Rinse Spray",  radius = 1.6,  power = 0.65, reach = 20, water = 0.16,  key = "3" },
	dry    = { name = "Dry Towel",    radius = 1.3,  power = 0.5,  reach = 10, water = 0,    key = "4" },
	clay   = { name = "Clay Bar",     radius = 0.95, power = 0.34, reach = 10, water = 0,    key = "5" },
	polish = { name = "Polisher",     radius = 1.05, power = 0.36, reach = 10, water = 0,    key = "6" },
	wax    = { name = "Wax Pad",      radius = 1.25, power = 0.45, reach = 10, water = 0,    key = "7" },
	wheel  = { name = "Wheel Brush",  radius = 0.85, power = 0.42, reach = 10, water = 0,    key = "8" },
	vacuum = { name = "Vacuum",       radius = 1.05, power = 0.55, reach = 11, water = 0,    key = "9" },
	wipe   = { name = "Interior Wipe",radius = 1.05, power = 0.5,  reach = 10, water = 0,    key = "0" },
}
local TOOL_ORDER = { "foam", "mitt", "rinse", "dry", "clay", "polish", "wax", "wheel", "vacuum", "wipe" }

-- Stage sequences per panel kind, by job detail level:
-- wash = quick wash, wax = wash+wax, full = clay/polish/wax + interior
-- + engine. Interior/engine panels only exist on jobs that list them.
local SEQUENCES = {
	exterior = {
		wash = { "foam", "mitt", "rinse", "dry" },
		wax  = { "foam", "mitt", "rinse", "dry", "wax" },
		full = { "foam", "mitt", "rinse", "clay", "dry", "polish", "wax" },
	},
	glass = {
		wash = { "foam", "mitt", "rinse", "dry" },
		wax  = { "foam", "mitt", "rinse", "dry", "wax" },
		full = { "foam", "mitt", "rinse", "dry", "wax" },
	},
	wheel = {
		wash = { "foam", "wheel", "rinse", "dry" },
		wax  = { "foam", "wheel", "rinse", "dry", "wheel" },
		full = { "foam", "wheel", "rinse", "dry", "wheel" },
	},
	interior = {
		wash = { "vacuum" },
		wax  = { "vacuum", "wipe" },
		full = { "vacuum", "wipe" },
	},
	engine = {
		wash = { "foam", "mitt", "rinse", "dry" },
		wax  = { "foam", "mitt", "rinse", "dry" },
		full = { "foam", "mitt", "rinse", "dry" },
	},
}

-- Upgrades (tiered; index = tier reached). Each visibly changes the
-- in-hand tool model (bottle size/colour, mitt pile, pad colour,
-- polisher body, tank size on the hub rack).
local UPGRADES = {
	{ id = "foam",   name = "Foam Cannon",  desc = "Wider, thicker foam blanket", prices = { 400, 1900, 5600 } },
	{ id = "mitt",   name = "Mitt + Towels",desc = "Bigger mitt/towel contact patch", prices = { 350, 1600, 4500 } },
	{ id = "rinse",  name = "Pressure Rinse",desc = "Stronger, wider rinse fan", prices = { 450, 2100, 6000 } },
	{ id = "tank",   name = "Water Tank",   desc = "More water before a refill trip", prices = { 300, 1450, 4000, 8500 } },
	{ id = "hose",   name = "Long Hose",    desc = "Spray from further back", prices = { 350, 1600, 4500 } },
	{ id = "finish", name = "Finish Kit",   desc = "Clay/polish/wax/wheel/vacuum speed", prices = { 500, 2400, 6800 } },
}
local TANK_MAX = { [0] = 100, 170, 260, 390, 560 }
-- Mid/late goals (persisted; small coin rewards, next goal shown in HUD)
local GOALS = {
	{ id = "jobs1", label = "Finish your first job", stat = "jobsDone", need = 1, reward = 150 },
	{ id = "tip1", label = "Finish a job at 95%+ (tip)", stat = "tipFinishes", need = 1, reward = 250 },
	{ id = "jobs5", label = "Finish 5 jobs", stat = "jobsDone", need = 5, reward = 500 },
	{ id = "jobs15", label = "Finish 15 jobs", stat = "jobsDone", need = 15, reward = 1200 },
	{ id = "tip5", label = "Earn the 95% tip 5 times", stat = "tipFinishes", need = 5, reward = 1800 },
	{ id = "jobs40", label = "Finish 40 jobs", stat = "jobsDone", need = 40, reward = 4000 },
	{ id = "tip15", label = "Earn the 95% tip 15 times", stat = "tipFinishes", need = 15, reward = 6000 },
	{ id = "jobs100", label = "Finish 100 jobs (Apex legend)", stat = "jobsDone", need = 100, reward = 4500 },
}
local function xpForNext(level) return 45 + (level - 1) * 28 end

---------------------------------------------------------------- SERVICES / REMOTES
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
for _, name in ipairs({ "ToolAim", "SetTool", "BuyUpgrade", "TakeJob", "FinishJob",
	"LeaveJob", "StateUpdate", "Toast", "ToolFX", "PanelInit", "PanelStroke", "PanelClear", "OpenPanel",
	"SetSoundPrefs", "SetSettings", "DriveInput", "CoopInvite", "CoopRespond", "CoopLeave", "PanelStrokeBatch", "PrestigeRequest", "WorkerAction" }) do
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
worldRoot.Name = "CarDetailingWorld"
worldRoot.Parent = Workspace
local world = worldRoot -- swapped to site folder while a site builds
local playerData = {}
local toast, broadcastState, sendPanelInit, leaveJobFn, sendState, takeJob, onPlayerAdded, joiningPlayers
joiningPlayers = {} -- join-init guard (idempotent PlayerAdded/catch-up/self-heal)
local updateTrophyHall -- round8: defined with achievements below
local vehicle = { list = {}, byPlayer = {}, hub = nil, arrival = nil }
local coopInvites = {}
local coopLeave, coopInviteFn, coopRespondFn, coopLeaveFn
local hubModel, seasonalFolder, seasonalPartCount = nil, nil, 0
local seasonal2Folder, seasonal2PartCount = nil, 0 -- round8 second season
local trophyCups, trophyPlaques, trophyHeader = {}, {}, nil -- round8 hall
local syncSeasonalDecor -- round7: assigned after buildHub; toggle-safe
local function seasonal2Enabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("Seasonal2Enabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Progression.Seasonal2Enabled == true
end
local function seasonalEnabled()
	-- season 2 takes precedence: never two decor folders at once
	if seasonal2Enabled() then return false end
	local ok, attr = pcall(function() return Workspace:GetAttribute("SeasonalEnabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Progression.SeasonalEnabled == true
end
local function weatherEnabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("WeatherEnabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Ambience.WeatherEnabled == true
end
-- round8 ambience phase from the cycle clock (gentle, never night-dark)
local ambiencePhase, ambienceClock = "afternoon", 15.7
local function ambienceState()
	return { phase = ambiencePhase, clock = ambienceClock,
		dayNight = CONFIG.Ambience.DayNightEnabled == true,
		weather = weatherEnabled(), weatherCap = CONFIG.Ambience.WeatherCap }
end
-- round8 achievements/collections: derived from save data only,
-- economy-safe (no coins move here; goal rewards stay in checkGoals).
-- Shape glyph + DONE/OPEN text so state is never colour-only.
local ACH_SHAPES = { "*", "#", "+", "o", "@", "^", "=", "%" }
local function achievementsState(d)
	local list, done = {}, 0
	for i, g in ipairs(GOALS) do
		local prog = math.min(d[g.stat] or 0, g.need)
		local isDone = d.goalsDone[g.id] == true
		if isDone then done += 1 end
		list[#list + 1] = { id = g.id, label = g.label, shape = ACH_SHAPES[(i - 1) % #ACH_SHAPES + 1],
			done = isDone, progress = prog, need = g.need, reward = g.reward }
	end
	local gear, gearMax = 0, 0
	for _, u in ipairs(UPGRADES) do
		gear += d.upgrades[u.id] or 0; gearMax += #u.prices
	end
	return { list = list, done = done, total = #GOALS,
		collections = {
			{ id = "gear", label = "Gear tiers owned", shape = "#",
				progress = gear, need = gearMax },
			{ id = "prestige", label = "Prestige stars", shape = "*",
				progress = d.prestige or 0, need = CONFIG.Progression.PrestigeMax },
			{ id = "tips", label = "95% tip finishes", shape = "+",
				progress = d.tipFinishes or 0, need = 15 },
		} }
end
local function coopEnabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("CoopEnabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Coop.Enabled == true
end
local function crewCount(inst)
	local n = 0
	if inst and inst.members then for _ in pairs(inst.members) do n += 1 end end
	return math.max(1, n)
end

---------------------------------------------------------------- WAVE 4 SITE QUEUE
-- Caps above keep a full streaming-off server inside the part budget.
-- Overflow players queue FIFO and are auto-teleported when a spot opens;
-- QUICK jobs bypass the BIG cap. Clicking the queued job again cancels.
local siteQueue = {}
local function activeCounts()
	-- distinct site instances: a shared co-op site counts once
	local total, big, seen = 0, 0, {}
	for _, d in pairs(playerData) do
		if d.active and not seen[d.active] then
			seen[d.active] = true
			total += 1
			if d.active.tpl.def.tier == "big" then big += 1 end
		end
	end
	return total, big
end
local function capacityInfo()
	local total, big = activeCounts()
	return { total = total, totalCap = CONFIG.MaxConcurrentSites,
		big = big, bigCap = CONFIG.MaxConcurrentBigSites, queued = #siteQueue }
end
local function canAdmit(tier)
	local total, big = activeCounts()
	if total >= CONFIG.MaxConcurrentSites then return false end
	if tier == "big" and big >= CONFIG.MaxConcurrentBigSites then return false end
	return true
end
local function queueIndex(player)
	for i, e in ipairs(siteQueue) do if e.player == player then return i end end
	return nil
end
local function queueInfo(player)
	local i = queueIndex(player)
	if not i then return nil end
	local e = siteQueue[i]
	return { position = i, total = #siteQueue, jobId = e.id, tier = e.tier, name = e.name }
end
local function removeFromQueue(player)
	local i = queueIndex(player)
	if i then table.remove(siteQueue, i) end
	return i ~= nil
end
local function enqueue(player, id, tier, name)
	local i = queueIndex(player)
	if i then siteQueue[i] = { player = player, id = id, tier = tier, name = name }
	else table.insert(siteQueue, { player = player, id = id, tier = tier, name = name }); i = #siteQueue end
	local total, big = activeCounts()
	if tier == "big" and big >= CONFIG.MaxConcurrentBigSites then
		toast(player, string.format("All %d BIG detail sites are busy - you are #%d in line for %s. QUICK jobs still start right away, or click %s again to leave the line. We will teleport you when a BIG spot opens.",
			CONFIG.MaxConcurrentBigSites, i, name, name))
	else
		toast(player, string.format("All %d detail sites are busy (%d active) - you are #%d in line for %s. Click it again to leave the line; we will teleport you when a spot opens.",
			CONFIG.MaxConcurrentSites, total, i, name))
	end
	if sendState then sendState(player) end
end
local function processQueue()
	for i = #siteQueue, 1, -1 do
		local e = siteQueue[i]
		if not playerData[e.player] or playerData[e.player].active then table.remove(siteQueue, i) end
	end
	local guard = 0
	while #siteQueue > 0 and guard <= #siteQueue + 2 do
		guard += 1
		local admitted = false
		for i, e in ipairs(siteQueue) do
			if canAdmit(e.tier) then -- QUICK may skip a BIG-blocked head
				table.remove(siteQueue, i)
				toast(e.player, "A detail spot opened - starting " .. e.name .. " now!")
				takeJob(e.player, e.id, true)
				admitted = true
				break
			end
		end
		if not admitted then break end
	end
	for _, e in ipairs(siteQueue) do if sendState then sendState(e.player) end end
end
local refillPoints = {} -- {pos, owner=nil|player}
local npcs = {}
local partCount = 0
local rng = Random.new(20261231)

---------------------------------------------------------------- BUILD HELPERS
local OFF = { x = 0, z = 0 } -- site relocation offset, applied in P()
local function setOff(x, z) OFF.x, OFF.z = x, z end

-- WAVE 4 LOD: small/non-structural detail is tagged LodDecor; the client
-- hides it beyond the player's Detail radius (High/Balanced/Low setting).
-- Colliding and work-surface parts are never tagged.
local LOD_DECOR_NAMES = { TexSpeckle = true, MowStripe = true, MarbleVein = true,
	GrassTuft = true, Flower = true, SmokePuff = true, FoamPuddle = true,
	Puddle = true, LaneDash = true, MortarJoint = true, DriveJoint = true,
	WalkJoint = true, SidewalkJoint = true, MatRib = true, ContainerRib = true,
	RollupSlat = true, DrainSlat = true, HedgeBlob = true, BushClump = true,
	BoothTuft = true, FoamBubble = true, Suds = true }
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
		"Fence", "Net", "Cage", "Zone", "MowStripe" }) then return t end
	if mat == Enum.Material.Glass then return math.min(t, 0.22) end
	if NAT_HAS(name, { "Foam", "Suds", "Bubble", "Soap" }) then return math.min(t, 0.12) end
	if NAT_HAS(name, { "Puddle", "Water", "Sheet", "Sheen" }) then return math.min(t, 0.28) end
	return math.min(t, 0.38)
end
local TEXTURED_MATS = {}
for _, m in ipairs({ "Concrete", "Asphalt", "Brick", "Wood", "WoodPlanks", "Grass",
	"Slate", "Ground", "Sand", "Marble", "Fabric", "Metal", "Rubber", "DiamondPlate" }) do
	TEXTURED_MATS[Enum.Material[m]] = true
end
-- opts: name, transp, collide, query, shadow, shape, mesh, refl, noJitter, wedge, corner
local function P(parent, size, cf, color, material, opts)
	opts = opts or {}
	if OFF.x ~= 0 or OFF.z ~= 0 then cf = CFrame.new(OFF.x, 0, OFF.z) * cf end
	local p = Instance.new(opts.wedge and "WedgePart" or opts.corner and "CornerWedgePart" or "Part")
	p.Name = opts.name or "Part"
	p.Size = size
	p.CFrame = cf
	-- procedural texture-look: deterministic per-part shade jitter on
	-- natural materials + smooth plastic; zero uploaded assets
	if material and not opts.noJitter
		and (TEXTURED_MATS[material] or material == Enum.Material.SmoothPlastic) then
		local pos = cf.Position
		local h = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719) * 43758.5453
		local amp = TEXTURED_MATS[material] and 0.16 or 0.07
		local f = (1 - amp / 2) + (h - math.floor(h)) * amp
		color = Color3.new(math.clamp(color.R * f, 0, 1), math.clamp(color.G * f, 0, 1), math.clamp(color.B * f, 0, 1))
	end
	p.Color, p.Material = NATURALIZE(p.Name, color, material or Enum.Material.SmoothPlastic)
	if opts.refl then p.Reflectance = opts.refl end
	p.Anchored = true
	p.CanCollide = opts.collide == true
	p.CanQuery = opts.query ~= false
	p.CanTouch = false
	p.Transparency = NAT_TRANSP(p.Name, p.Material, opts.transp or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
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
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if opts.shape and not opts.wedge and not opts.corner then p.Shape = opts.shape end
	if opts.mesh then
		local m = Instance.new("SpecialMesh")
		m.MeshType = opts.mesh == "cone" and Enum.MeshType.Wedge --[[no cone member in MeshType; Wedge approximates it]] or Enum.MeshType.Cylinder
		m.Scale = Vector3.new(1, 1, 1)
		m.Parent = p
	end
	-- Crew B texture auto-tag (client Crew B block): large flat
	-- surfaces only; car panels/glass/signs/NPCs excluded so the
	-- verb surfaces and hero paint stay clean.
	do
		local kindByMat = { Brick = "brick", WoodPlanks = "wood", Wood = "wood",
			Concrete = "concrete", Asphalt = "asphalt", Grass = "grass",
			Slate = "shingle", Marble = "tile", Metal = "metal",
			DiamondPlate = "metal", CorrodedMetal = "metal",
			Granite = "concrete", Pebble = "concrete", Sand = "stucco",
			Ground = "dirt", Fabric = "stucco", Snow = "snow", Ice = "tile",
			Cobblestone = "concrete", LeafyGrass = "leaf" }
		local kind = kindByMat[p.Material and p.Material.Name or ""]
		local nm = p.Name or ""
		local dims = { size.X, size.Y, size.Z }; table.sort(dims)
		if kind and not opts.shape and not opts.wedge and not opts.corner
			and (opts.transp or 0) < 0.05
			and dims[3] >= 8 and dims[2] >= 2.5
			and not string.find(nm, "Sign", 1, true) and not string.find(nm, "Poster", 1, true)
			and not string.find(nm, "Label", 1, true) and not string.find(nm, "Card", 1, true)
			and not string.find(nm, "Menu", 1, true) and not string.find(nm, "NPC", 1, true)
			and not string.find(nm, "Npc", 1, true) and not string.find(nm, "Surface", 1, true)
			and not string.find(nm, "Panel", 1, true) and not string.find(nm, "Glass", 1, true)
			and not string.find(nm, "Tire", 1, true) and not string.find(nm, "Wheel", 1, true)
			and not string.find(nm, "Dump", 1, true) and not string.find(nm, "Prompt", 1, true)
			and not string.find(nm, "Anchor", 1, true) then
			pcall(function() p:SetAttribute("TexKind", kind) end)
		end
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
-- part in a local frame (car/building base CFrame); rx/ry/rz degrees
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
local function speckle(parent, cx, cz, w, d, y, count, colors, material, seed, sMin, sMax)
	local r = Random.new(seed)
	for _ = 1, count do
		local sx = r:NextNumber(sMin or 0.25, sMax or 0.8)
		box(parent, cx + r:NextNumber(-w / 2, w / 2), y, cz + r:NextNumber(-d / 2, d / 2),
			sx, 0.05, sx * r:NextNumber(0.5, 1.4), colors[r:NextInteger(1, #colors)],
			material, r:NextNumber(0, 180), { name = "TexSpeckle", query = false })
	end
end
local function mowStripes(parent, cx, cz, w, d, y, bandW)
	-- visual pass: no perfect striped lawn - irregular band widths,
	-- offsets, lengths and skipped bands, faint tint over textured grass
	local n = math.floor(w / bandW)
	for i = 0, n - 1 do
		if i % 2 == 0 and i % 6 ~= 4 then
			local h1 = math.sin(i * 12.9898 + cx * 0.37 + cz * 0.91) * 43758.5453
			local h2 = math.sin(i * 78.233 + cz * 0.53) * 12543.123
			local f1, f2 = h1 - math.floor(h1), h2 - math.floor(h2)
			box(parent, cx - w / 2 + bandW * (i + 0.5) + (f1 - 0.5) * bandW * 0.5,
				y, cz + (f2 - 0.5) * d * 0.12,
				bandW * (0.62 + f1 * 0.55), 0.04, d * (0.78 + f2 * 0.2),
				Color3.fromRGB(96, 148, 76), Enum.Material.Grass, (f1 - 0.5) * 3,
				{ name = "MowStripe", query = false, transp = 0.55 })
		end
	end
end
-- framed sign (backer + cap + rail, never a floating flat board)
local function sign(parent, x, y, z, w, h, yawDeg, text, sub, bg, fg)
	local frameC = Color3.fromRGB(44, 48, 54)
	box(parent, x, y, z, w + 0.7, h + 0.7, 0.22, frameC, Enum.Material.Metal, yawDeg,
		{ name = "SignBacker", shadow = true })
	local rad = math.rad(yawDeg or 0)
	local fx, fz = -math.sin(rad), -math.cos(rad)
	box(parent, x + fx * 0.05, y + h / 2 + 0.45, z + fz * 0.05, w + 1.1, 0.45, 0.9,
		frameC, Enum.Material.Metal, yawDeg, { name = "SignCap", shadow = true })
	box(parent, x, y - h / 2 - 0.4, z, w + 0.9, 0.4, 0.6,
		frameC, Enum.Material.Metal, yawDeg, { name = "SignRail", shadow = true })
	local board = box(parent, x + fx * 0.14, y, z + fz * 0.14, w, h, 0.35,
		bg or Color3.fromRGB(22, 48, 74), Enum.Material.SmoothPlastic, yawDeg,
		{ name = "Sign", shadow = true })
	-- WAVE5: back battens (sign backs were blank slabs at spawn)
	do
		local px, pz = math.cos(rad), -math.sin(rad)
		for _, t in ipairs({ -0.36, 0, 0.36 }) do
			box(parent, x - fx * 0.2 + px * w * t, y, z - fz * 0.2 + pz * w * t,
				0.38, h + 0.3, 0.16, Color3.fromRGB(86, 92, 100), Enum.Material.Metal, yawDeg,
				{ name = "Wave5SignBackBatten", query = false })
		end
		box(parent, x - fx * 0.2, y, z - fz * 0.2, w + 0.3, 0.38, 0.16,
			Color3.fromRGB(86, 92, 100), Enum.Material.Metal, yawDeg,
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
local C = {
	grass = Color3.fromRGB(86, 132, 66), grassDark = Color3.fromRGB(68, 112, 56),
	asphalt = Color3.fromRGB(52, 54, 60), concrete = Color3.fromRGB(176, 178, 180),
	concreteDark = Color3.fromRGB(138, 140, 144), curb = Color3.fromRGB(198, 198, 198),
	white = Color3.fromRGB(244, 244, 240), trim = Color3.fromRGB(248, 248, 246),
	glass = Color3.fromRGB(88, 122, 146), wood = Color3.fromRGB(144, 102, 62),
	woodDark = Color3.fromRGB(102, 70, 40), trunk = Color3.fromRGB(94, 66, 42),
	leaf = Color3.fromRGB(54, 104, 56), leafDark = Color3.fromRGB(38, 82, 46),
	yellow = Color3.fromRGB(222, 178, 50), red = Color3.fromRGB(172, 50, 44),
	black = Color3.fromRGB(27, 27, 31), metal = Color3.fromRGB(148, 154, 162),
	navy = Color3.fromRGB(24, 46, 72), teal = Color3.fromRGB(32, 110, 118),
	foamBlue = Color3.fromRGB(64, 140, 190),
}
local function addPrompt(anchor, actionText, objectText, handler)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = actionText
	pr.ObjectText = objectText
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pr.HoldDuration = 0.6
	pr.MaxActivationDistance = 14
	pr.RequiresLineOfSight = false
	pr.ClickablePrompt = true
	pr.Parent = anchor
	local ok, ev = pcall(function() return pr.Triggered end)
	if ok and ev and ev.Connect then
		ev:Connect(function(player)
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and (hrp.Position - anchor.Position).Magnitude <= 20 then handler(player)
			elseif toast then toast(player, "Walk up to it first, then hold E.") end
		end)
	end
	return pr
end
local function promptAnchor(parent, x, y, z, name)
	return box(parent, x, y, z, 0.6, 0.6, 0.6, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = name or "PromptAnchor", transp = 1, query = false })
end
local function addClick(part, handler)
	local cd = Instance.new("ClickDetector")
	cd.MaxActivationDistance = 36; cd.Parent = part
	cd.MouseClick:Connect(function(player) handler(player) end)
	return cd
end

---------------------------------------------------------------- SCENERY
local function makeTree(parent, x, z, scale, pine)
	scale = scale or 1
	local t = model(parent, "Tree")
	local trunkH = (pine and 5 or 6) * scale
	local lean = rng:NextNumber(-2.5, 2.5)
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
	P(t, Vector3.new(0.22, 4.6 * scale, 4.6 * scale),
		CFrame.new(x, 0.11, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(72, 52, 34), Enum.Material.Ground,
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
		for i = 0, 3 do
			local a = i * math.pi / 2 + rng:NextNumber(0, 0.9)
			P(t, Vector3.new(3.6 * scale, 0.42 * scale, 0.42 * scale),
				CFrame.new(x + math.cos(a) * 1.5 * scale, trunkH + 1.1 * scale, z + math.sin(a) * 1.5 * scale)
					* CFrame.Angles(0, -a, math.rad(48)),
				C.trunk, Enum.Material.Wood, { name = "Branch", shape = Enum.PartType.Cylinder, query = false })
		end
		local greens = { C.leaf, C.leafDark, Color3.fromRGB(70, 120, 60) }
		for i = 1, 8 do
			local a = (i / 8) * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
			local rr = (i == 8) and 0 or rng:NextNumber(1.6, 2.9) * scale
			local s = rng:NextNumber(3.6, 5.4) * scale
			P(t, Vector3.new(s, s * rng:NextNumber(0.72, 0.9), s),
				CFrame.new(x + math.cos(a) * rr, trunkH + (i == 8 and 4.6 or rng:NextNumber(2.2, 3.8)) * scale,
					z + math.sin(a) * rr),
				greens[rng:NextInteger(1, 3)], Enum.Material.Grass,
				{ name = "Canopy", shape = Enum.PartType.Ball, shadow = true, query = false })
		end
	end
	return t
end
local function makeBush(parent, x, z, s)
	s = s or 1
	local b = model(parent, "Bush")
	P(b, Vector3.new(0.2, 3.4 * s, 3.4 * s), CFrame.new(x, 0.1, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(72, 52, 34), Enum.Material.Ground,
		{ name = "Mulch", shape = Enum.PartType.Cylinder, query = false })
	for i = 1, 5 do
		local a = (i / 5) * math.pi * 2
		local rr = (i == 5) and 0 or 0.95 * s
		local d = rng:NextNumber(1.9, 2.7) * s
		P(b, Vector3.new(d, d * 0.78, d),
			CFrame.new(x + math.cos(a) * rr, 0.95 * s + (i == 5 and 0.55 * s or 0), z + math.sin(a) * rr),
			i % 2 == 0 and C.leafDark or C.leaf, Enum.Material.Grass,
			{ name = "BushClump", shape = Enum.PartType.Ball, shadow = true, query = false })
	end
	for _ = 1, 4 do
		local a = rng:NextNumber(0, math.pi * 2)
		P(b, Vector3.new(0.34, 0.34, 0.34),
			CFrame.new(x + math.cos(a) * 1.5 * s, rng:NextNumber(1.1, 1.9) * s, z + math.sin(a) * 1.5 * s),
			Color3.fromRGB(196, 120, 140), Enum.Material.SmoothPlastic,
			{ name = "Flower", shape = Enum.PartType.Ball, query = false })
	end
	return b
end
local function hedgeRun(parent, x1, z1, x2, z2, height)
	local h = model(parent, "Hedge")
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	LP(h, base, 0, height * 0.42, 0, 1.7, height * 0.84, len, C.leafDark, Enum.Material.Grass, 0, 0, 0,
		{ name = "HedgeCore", collide = true, shadow = true })
	local n = math.max(2, math.floor(len / 6.4)) -- Round8 trim: funds trophy hall; blobs sized up
	for row = 0, 1 do
		for i = 0, n do
			local lz = -len / 2 + (i + row * 0.5) * (len / n)
			if lz <= len / 2 then
				local d = rng:NextNumber(3.5, 4.5)
				LP(h, base, (row == 0 and -0.55 or 0.55) + rng:NextNumber(-0.25, 0.25),
					height * rng:NextNumber(0.72, 0.95), lz, d, d * rng:NextNumber(0.66, 0.85), d,
					row == 0 and C.leaf or Color3.fromRGB(64, 116, 58), Enum.Material.Grass, 0, 0, 0,
					{ name = "HedgeBlob", shape = Enum.PartType.Ball, shadow = true, query = false })
			end
		end
	end
	return h
end
local function grassTufts(parent, x1, z1, x2, z2, count, seed)
	local r = Random.new(seed)
	for _ = 1, count do
		local t = r:NextNumber(0, 1)
		local x = x1 + (x2 - x1) * t + r:NextNumber(-0.7, 0.7)
		local z = z1 + (z2 - z1) * t + r:NextNumber(-0.7, 0.7)
		local s = r:NextNumber(0.55, 0.95)
		P(parent, Vector3.new(s, s * 1.5, s), CFrame.new(x, s * 0.7, z),
			r:NextNumber(0, 1) < 0.5 and C.leaf or C.grassDark, Enum.Material.Grass,
			{ name = "GrassTuft", mesh = "cone", query = false })
	end
end
local function makeStreetlight(parent, x, z, armDirZ)
	local m = model(parent, "Streetlight")
	P(m, Vector3.new(9.5, 0.42, 0.42), CFrame.new(x, 4.75, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(70, 74, 80), Enum.Material.Metal,
		{ name = "Pole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(0.5, 1.1, 1.1), CFrame.new(x, 0.25, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.concreteDark, Enum.Material.Concrete, { name = "Base", shape = Enum.PartType.Cylinder })
	box(m, x, 9.4, z + armDirZ * 1.9, 0.32, 0.32, 4.0, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, 0,
		{ name = "Arm", shadow = true })
	box(m, x, 9.25, z + armDirZ * 3.7, 1.0, 0.34, 1.9, Color3.fromRGB(58, 62, 68), Enum.Material.Metal, 0,
		{ name = "Head", shadow = true })
	box(m, x, 9.05, z + armDirZ * 3.7, 0.8, 0.12, 1.6, Color3.fromRGB(240, 232, 200),
		Enum.Material.Glass, 0, { name = "Lens", query = false, refl = 0.3 })
	return m
end
-- simple segmented person (hub cast / customers); gentle bob in heartbeat
local function makePerson(parent, x, z, yawDeg, shirt, pants, skin, hair, name, opts)
	opts = opts or {}
	local m = model(parent, name or "Person")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local variant = 0
	for i = 1, #(name or "") do variant += string.byte(name, i) end
	local shoeC = ({ C.black, C.white, Color3.fromRGB(190, 60, 50), Color3.fromRGB(60, 90, 160) })[variant % 4 + 1]
	for _, sx in ipairs({ -0.42, 0.42 }) do
		local side = sx > 0 and "R" or "L"
		LP(m, base, sx, 1.15, 0, 0.62, 2.3, 0.68, pants, Enum.Material.Fabric, 0, 0, 0,
			{ name = "Leg" .. side, collide = true, shadow = true })
		LP(m, base, sx, 0.34, 0, 0.66, 0.3, 0.72, pants, Enum.Material.Fabric, 0, 0, 0,
			{ name = "Cuff" .. side, query = false })
		LP(m, base, sx, 0.16, 0.16, 0.66, 0.32, 1.05, shoeC, Enum.Material.Rubber, 0, 0, 0,
			{ name = "Shoe" .. side, shadow = true })
		LP(m, base, sx, 0.34, 0.62, 0.6, 0.14, 0.3, C.white, Enum.Material.Rubber, 0, 0, 0,
			{ name = "ToeCap" .. side, query = false })
		LP(m, base, sx * 2.35, 3.55, 0, 0.55, 2.15, 0.6, shirt, Enum.Material.Fabric, 0, 0, sx > 0 and 6 or -6,
			{ name = "Arm" .. side, shadow = true })
		LP(m, base, sx * 2.52, 2.72, 0.03, 0.58, 0.34, 0.64, C.white, Enum.Material.Fabric, 0, 0, sx > 0 and 6 or -6,
			{ name = "SleeveCuff" .. side, query = false })
		LP(m, base, sx * 2.62, 2.38, 0.05, 0.5, 0.55, 0.55, skin, Enum.Material.SmoothPlastic, 0, 0, 0,
			{ name = "Hand" .. side, shape = Enum.PartType.Ball, query = false })
	end
	LP(m, base, 0, 3.85, 0, 1.85, 2.5, 1.0, shirt, Enum.Material.Fabric, 0, 0, 0,
		{ name = "Torso", collide = true, shadow = true })
	LP(m, base, 0, 4.95, 0.52, 1.2, 0.28, 0.08, C.white, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "Collar", query = false })
	LP(m, base, 0, 5.85, 0, 1.15, 1.25, 1.1, skin, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "Head", shadow = true })
	LP(m, base, 0, 6.42, -0.06, 1.24, 0.5, 1.18, hair, Enum.Material.Fabric, 0, 0, 0,
		{ name = "Hair", shadow = true })
	for _, sx in ipairs({ -0.28, 0.28 }) do
		LP(m, base, sx, 5.92, 0.57, 0.16, 0.2, 0.06, C.black, Enum.Material.SmoothPlastic, 0, 0, 0,
			{ name = "Eye", query = false })
		LP(m, base, sx, 6.12, 0.57, 0.3, 0.07, 0.06, hair, Enum.Material.Fabric, 0, 0, sx > 0 and -8 or 8,
			{ name = "Brow", query = false })
		LP(m, base, sx * 1.55, 5.62, 0.52, 0.24, 0.16, 0.06, Color3.fromRGB(226, 150, 140),
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Cheek", query = false })
	end
	LP(m, base, 0, 5.72, 0.6, 0.18, 0.3, 0.14, skin, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "Nose", shape = Enum.PartType.Ball, query = false })
	LP(m, base, 0, 5.42, 0.57, 0.42, 0.09, 0.06, Color3.fromRGB(150, 84, 72),
		Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Mouth", query = false })
	LP(m, base, 0, 6.18, -0.34, 1.28, 1.05, 0.55, hair, Enum.Material.Fabric, 0, 0, 0,
		{ name = "HairBack", shape = Enum.PartType.Ball, query = false })
	LP(m, base, 0, 2.72, 0.52, 1.7, 0.3, 0.08, C.black, Enum.Material.Rubber, 0, 0, 0,
		{ name = "Belt", query = false })
	LP(m, base, 0.48, 4.35, 0.54, 0.55, 0.62, 0.08, C.white, Enum.Material.Fabric, 0, 0, 0,
		{ name = "ShirtPocket", query = false })
	-- clothing / identity variety (deterministic per name, no assets)
	if opts.apron then
		LP(m, base, 0, 3.55, 0.54, 1.45, 2.0, 0.1, Color3.fromRGB(38, 52, 66), Enum.Material.Fabric, 0, 0, 0,
			{ name = "Apron", query = false })
		LP(m, base, 0, 4.72, 0.54, 1.45, 0.3, 0.1, C.teal, Enum.Material.Fabric, 0, 0, 0,
			{ name = "ApronStrap", query = false })
		LP(m, base, 0.36, 3.05, 0.6, 0.6, 0.55, 0.08, Color3.fromRGB(52, 68, 84), Enum.Material.Fabric, 0, 0, 0,
			{ name = "ApronPocket", query = false })
	elseif variant % 3 == 0 then -- chest stripe tee
		LP(m, base, 0, 4.35, 0.52, 1.86, 0.42, 0.08, C.white, Enum.Material.Fabric, 0, 0, 0,
			{ name = "ShirtStripe", query = false })
	elseif variant % 3 == 1 then -- open overshirt panels
		for _, sx in ipairs({ -0.62, 0.62 }) do
			LP(m, base, sx, 3.85, 0.5, 0.62, 2.4, 0.1, pants, Enum.Material.Fabric, 0, 0, 0,
				{ name = "Overshirt", query = false })
		end
	end
	if opts.cap or variant % 4 == 0 then
		LP(m, base, 0, 6.62, 0.02, 1.3, 0.42, 1.24, opts.cap or C.navy, Enum.Material.Fabric, 0, 0, 0,
			{ name = "Cap", shape = Enum.PartType.Ball, query = false })
		LP(m, base, 0, 6.48, 0.82, 1.05, 0.12, 0.62, opts.cap or C.navy, Enum.Material.Fabric, 0, 0, 0,
			{ name = "CapBrim", query = false })
	elseif variant % 4 == 1 then -- bun
		LP(m, base, 0, 6.78, -0.42, 0.62, 0.62, 0.62, hair, Enum.Material.Fabric, 0, 0, 0,
			{ name = "HairBun", shape = Enum.PartType.Ball, query = false })
	elseif variant % 4 == 2 then -- side sweep
		LP(m, base, 0.34, 6.55, 0.28, 0.9, 0.5, 0.7, hair, Enum.Material.Fabric, 0, 0, -14,
			{ name = "HairSweep", shape = Enum.PartType.Ball, query = false })
	end
	if variant % 5 == 0 then -- glasses
		for _, sx in ipairs({ -0.28, 0.28 }) do
			LP(m, base, sx, 5.92, 0.6, 0.42, 0.36, 0.06, C.black, Enum.Material.SmoothPlastic, 0, 0, 0,
				{ name = "Glasses", query = false })
		end
		LP(m, base, 0, 5.98, 0.6, 0.2, 0.07, 0.06, C.black, Enum.Material.SmoothPlastic, 0, 0, 0,
			{ name = "GlassesBridge", query = false })
	end
	LP(m, base, 1.1, 2.62, 0.06, 0.6, 0.22, 0.66, C.black, Enum.Material.Rubber, 0, 0, 6,
		{ name = "Watch", query = false })
	local walk = nil
	if opts.walk then
		walk = {}
		for _, wp in ipairs(opts.walk) do walk[#walk + 1] = { x = wp[1] + OFF.x, z = wp[2] + OFF.z } end
	end
	-- WAVE 2 personality: readable speech bubble (BillboardGui, no asset,
	-- MaxDistance keeps it local; text swaps on celebrate/impatience)
	local bubbleLabel = nil
	if opts.line then
		local anchor = LP(m, base, 0, 7.6, 0, 0.4, 0.4, 0.4, C.white,
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "BubbleAnchor", transp = 1, query = false })
		local gui = Instance.new("BillboardGui")
		gui.Name = "SpeechBubble"; gui.Size = UDim2.fromOffset(190, 40)
		gui.StudsOffset = Vector3.new(0, 1.2, 0); gui.MaxDistance = 42
		gui.AlwaysOnTop = false; gui.Parent = anchor
		bubbleLabel = Instance.new("TextLabel")
		bubbleLabel.Size = UDim2.fromScale(1, 1)
		bubbleLabel.BackgroundColor3 = Color3.fromRGB(250, 248, 242)
		bubbleLabel.BackgroundTransparency = 0.08
		bubbleLabel.TextColor3 = Color3.fromRGB(34, 40, 52)
		bubbleLabel.Font = Enum.Font.GothamBold; bubbleLabel.TextSize = 15
		bubbleLabel.TextWrapped = true; bubbleLabel.Text = opts.line
		bubbleLabel.Parent = gui
	end
	table.insert(npcs, { model = m, baseY = 0, phase = rng:NextNumber(0, 6.28),
		bubble = bubbleLabel, line = opts.line, celebrateLine = opts.celebrateLine,
		x = x + OFF.x, z = z + OFF.z, yaw = yawDeg or 0, owner = opts.owner,
		role = opts.role or "idle", walk = walk, speed = opts.speed or 2.2,
		celebrateUntil = 0 })
	return m
end

---------------------------------------------------------------- CARS
-- Car types: dims in studs, local front = +Z. belt = beltline height,
-- roof = roof height, cabZ = {rear, front} of cabin, wheelZ = axle |z|.
local CAR_TYPES = {
	sedan       = { L = 14,   W = 6.2, belt = 3.1, roof = 4.95, cabZ = { -3.6, 2.6 }, wheelZ = 4.6, wheelR = 1.28 },
	coupe       = { L = 13.4, W = 6.1, belt = 2.85, roof = 4.42, cabZ = { -3.2, 2.2 }, wheelZ = 4.4, wheelR = 1.3 },
	convertible = { L = 13.6, W = 6.1, belt = 2.9, roof = 2.95, cabZ = { -3.0, 2.3 }, wheelZ = 4.4, wheelR = 1.28, open = true },
	suv         = { L = 14.6, W = 6.6, belt = 3.6, roof = 6.1, cabZ = { -5.4, 2.8 }, wheelZ = 4.8, wheelR = 1.45 },
	pickup      = { L = 15.6, W = 6.6, belt = 3.7, roof = 6.0, cabZ = { -0.6, 3.4 }, wheelZ = 5.2, wheelR = 1.5, bed = true },
	van         = { L = 15.2, W = 6.7, belt = 4.4, roof = 7.0, cabZ = { 2.6, 5.6 }, wheelZ = 5.0, wheelR = 1.42, van = true },
	boxtruck    = { L = 17.5, W = 7.0, belt = 4.2, roof = 6.4, cabZ = { 3.4, 6.2 }, wheelZ = 5.8, wheelR = 1.55, box = true },
	limo        = { L = 20.5, W = 6.3, belt = 3.1, roof = 5.2, cabZ = { -7.4, 3.4 }, wheelZ = 7.6, wheelR = 1.3 },
	classic     = { L = 14.8, W = 6.4, belt = 3.25, roof = 5.35, cabZ = { -3.4, 2.6 }, wheelZ = 4.8, wheelR = 1.34, classic = true },
	hatch       = { L = 12.6, W = 6.0, belt = 3.2, roof = 5.3, cabZ = { -4.6, 2.4 }, wheelZ = 4.1, wheelR = 1.24 },
}
local function rotYaw(v, yawDeg)
	local a = math.rad(yawDeg or 0)
	local c, s = math.cos(a), math.sin(a)
	return Vector3.new(v.X * c + v.Z * s, v.Y, -v.X * s + v.Z * c)
end
-- Panel defs for one car placement. spec: {type,x,z,yaw,color,name,
-- detail="wash|wax|full", interior=bool, engine=bool, zonePrefix}
-- Returns panels in SITE-LOCAL coords (instance OFF added later):
-- {name, zone, kind, seq, center, right, up, w, h, seed, dirt}
local function carPanels(spec, seedBase)
	local t = CAR_TYPES[spec.type] or CAR_TYPES.sedan
	local detail = spec.detail or "wash"
	local panels = {}
	local function add(name, zone, kind, lc, right, up, w, h, dirt)
		local seq = SEQUENCES[kind][detail]
		table.insert(panels, {
			name = (spec.name or "Car") .. " " .. name,
			zone = (spec.zonePrefix and (spec.zonePrefix .. " ") or "") .. zone,
			kind = kind, seq = seq,
			center = Vector3.new(spec.x, 0, spec.z) + rotYaw(lc, spec.yaw),
			right = rotYaw(right, spec.yaw), up = rotYaw(up, spec.yaw),
			w = w, h = h, seed = seedBase + #panels * 7919, dirt = dirt or 1,
			carColor = spec.color,
		})
	end
	local L, W, belt, roof = t.L, t.W, t.belt, t.roof
	local cabRear, cabFront = t.cabZ[1], t.cabZ[2]
	local hoodLen = L / 2 - cabFront
	local trunkLen = cabRear + L / 2
	-- sides (rocker to beltline; wheels sit below this band)
	local sideH = belt - 1.05
	for _, sx in ipairs({ 1, -1 }) do
		local right = sx > 0 and Vector3.new(0, 0, -1) or Vector3.new(0, 0, 1)
		local sideName = sx > 0 and "Right Side" or "Left Side"
		if t.box then
			add(sideName .. " Cargo", "Exterior", "exterior",
				Vector3.new(sx * (W / 2 + 0.06), 4.6, -2.6), right, Vector3.new(0, 1, 0), 11.5, 5.6, 1.1)
			add(sideName .. " Cab", "Exterior", "exterior",
				Vector3.new(sx * (W / 2 + 0.06), (1.05 + belt) / 2, 5.6), right, Vector3.new(0, 1, 0), 5.4, sideH, 1)
		elseif t.van then
			add(sideName, "Exterior", "exterior",
				Vector3.new(sx * (W / 2 + 0.06), (1.05 + 6.7) / 2, -0.4), right, Vector3.new(0, 1, 0), L - 2.2, 5.65, 1.05)
		else
			add(sideName, "Exterior", "exterior",
				Vector3.new(sx * (W / 2 + 0.06), (1.05 + belt) / 2, 0), right, Vector3.new(0, 1, 0), L - 2.3, sideH, 1)
		end
		-- side glass
		if not t.open then
			local gRear, gFront = cabRear + 0.25, cabFront - 0.55
			if t.van or t.box then gRear = cabRear + 0.2 end
			local gH = math.max(0.9, roof - belt - 0.55)
			add(sideName .. " Glass", "Glass", "glass",
				Vector3.new(sx * (W / 2 - 0.28), belt + gH / 2 + 0.18, (gRear + gFront) / 2),
				right, Vector3.new(0, 1, 0), math.max(1.6, gFront - gRear), gH, 0.8)
		end
		-- wheels
		for _, wz in ipairs({ t.wheelZ, -t.wheelZ }) do
			add((wz > 0 and "Front " or "Rear ") .. (sx > 0 and "Right Wheel" or "Left Wheel"),
				"Wheels", "wheel",
				Vector3.new(sx * (W / 2 + 0.1), t.wheelR, wz), right, Vector3.new(0, 1, 0),
				t.wheelR * 1.9, t.wheelR * 1.9, 1.25)
		end
	end
	-- hood (propped open when the engine bay is part of the job)
	if spec.engine then
		local hinge = Vector3.new(0, belt + 0.42, cabFront + 0.15)
		local dir = Vector3.new(0, 0.82, 0.57)
		add("Hood", "Exterior", "exterior", hinge + dir * (hoodLen * 0.42),
			Vector3.new(1, 0, 0), dir * -1, W - 1.0, hoodLen * 0.84, 0.95)
		add("Engine Bay", "Engine", "engine",
			Vector3.new(0, belt - 0.12, cabFront + hoodLen * 0.48),
			Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), W - 1.7, hoodLen * 0.8, 1.3)
	else
		local slope = Vector3.new(0, 0.16, -0.987)
		add("Hood", "Exterior", "exterior",
			Vector3.new(0, belt + 0.34, cabFront + hoodLen * 0.46),
			Vector3.new(1, 0, 0), slope, W - 1.0, hoodLen * 0.86, 1)
	end
	-- roof / bed / cargo top
	if t.bed then
		add("Cab Roof", "Exterior", "exterior",
			Vector3.new(0, roof + 0.06, (cabRear + cabFront) / 2 - 0.3),
			Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), W - 1.1, cabFront - cabRear - 0.6, 0.9)
		add("Truck Bed", "Exterior", "exterior",
			Vector3.new(0, belt - 0.55, (cabRear - L / 2) / 2 - 0.2),
			Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), W - 1.3, trunkLen - 0.8, 1.3)
	elseif t.box then
		add("Cargo Roof", "Exterior", "exterior",
			Vector3.new(0, 7.55, -2.6), Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), W - 0.7, 11.6, 1)
		add("Cab Roof", "Exterior", "exterior",
			Vector3.new(0, roof + 0.06, 4.9), Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), W - 1.2, 3.2, 0.9)
	elseif not t.open then
		add("Roof", "Exterior", "exterior",
			Vector3.new(0, roof + 0.08, (cabRear + cabFront) / 2 - 0.35),
			Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), W - 1.15,
			math.max(2.2, cabFront - cabRear - 1.15), 0.9)
	end
	-- trunk / rear deck (not on van/box/suv hatch rear)
	if not t.van and not t.box and not t.bed and spec.type ~= "suv" and spec.type ~= "hatch" then
		add("Trunk", "Exterior", "exterior",
			Vector3.new(0, belt + 0.3, cabRear - trunkLen * 0.44),
			Vector3.new(1, 0, 0), Vector3.new(0, 0.1, -0.995), W - 1.05, trunkLen * 0.82, 0.95)
	end
	-- windshield + rear glass (raked)
	local rake = t.van and 0.32 or 0.58 -- sin of rake from vertical-ish
	local wsUp = Vector3.new(0, math.sqrt(1 - rake * rake), -rake)
	add("Windshield", "Glass", "glass",
		Vector3.new(0, (belt + roof) / 2 + 0.12, cabFront - 0.28),
		Vector3.new(1, 0, 0), wsUp, W - 1.25, math.max(1.5, roof - belt - 0.25), 0.85)
	if not t.open and not t.van and not t.box and not t.bed then
		local rUp = Vector3.new(0, 0.84, 0.54)
		add("Rear Glass", "Glass", "glass",
			Vector3.new(0, (belt + roof) / 2 + 0.1, cabRear + 0.32),
			Vector3.new(-1, 0, 0), rUp, W - 1.35, math.max(1.3, roof - belt - 0.45), 0.85)
	end
	-- fascias
	add("Front Bumper + Grille", "Exterior", "exterior",
		Vector3.new(0, 1.95, L / 2 + 0.08), Vector3.new(1, 0, 0), Vector3.new(0, 1, 0),
		W - 0.7, 2.1, 1.15)
	local rearH = (t.van or t.box) and 5.4 or 2.0
	add("Rear Bumper", "Exterior", "exterior",
		Vector3.new(0, (t.van or t.box) and 3.9 or 1.95, -L / 2 - 0.08),
		Vector3.new(-1, 0, 0), Vector3.new(0, 1, 0), W - 0.7, rearH, 1.1)
	-- interior (vacuum + wipe): seats, dash, carpets
	if spec.interior then
		local seatY = belt - 0.62
		add("Front Seats", "Interior", "interior",
			Vector3.new(0, seatY, cabFront - 1.85), Vector3.new(1, 0, 0), Vector3.new(0, 0, -1),
			W - 1.9, 2.3, 1.1)
		if not t.van and not t.box and not t.bed then
			add("Rear Seats", "Interior", "interior",
				Vector3.new(0, seatY, cabRear + 1.35), Vector3.new(1, 0, 0), Vector3.new(0, 0, -1),
				W - 1.9, 2.2, 1.1)
		end
		add("Dash + Console", "Interior", "interior",
			Vector3.new(0, belt + 0.02, cabFront - 0.55), Vector3.new(1, 0, 0),
			Vector3.new(0, 0.55, -0.835), W - 1.8, 1.5, 0.8)
		add("Carpets + Mats", "Interior", "interior",
			Vector3.new(0, 1.62, (cabRear + cabFront) / 2), Vector3.new(1, 0, 0), Vector3.new(0, 0, -1),
			W - 2.0, math.max(2.4, cabFront - cabRear - 1.4), 1.25)
		if t.van then
			add("Cargo Floor", "Interior", "interior",
				Vector3.new(0, 1.7, -2.4), Vector3.new(1, 0, 0), Vector3.new(0, 0, -1),
				W - 1.6, 8.6, 1.3)
		end
	end
	return panels
end

-- Detailed car geometry. Panels from carPanels() sit on these surfaces.
local function makeCar(parent, spec)
	local t = CAR_TYPES[spec.type] or CAR_TYPES.sedan
	local L, W, belt, roof = t.L, t.W, t.belt, t.roof
	local cabRear, cabFront = t.cabZ[1], t.cabZ[2]
	local body = spec.color or Color3.fromRGB(150, 40, 40)
	local darkBody = Color3.new(body.R * 0.72, body.G * 0.72, body.B * 0.72)
	local chrome = Color3.fromRGB(196, 200, 206)
	local glassC = Color3.fromRGB(70, 104, 128)
	local car = model(parent, spec.name or "Car")
	local base = CFrame.new(spec.x, 0, spec.z) * CFrame.Angles(0, math.rad(spec.yaw or 0), 0)
	local function lp(lx, ly, lz, sx, sy, sz, color, mat, rx, ry, rz, opts)
		return LP(car, base, lx, ly, lz, sx, sy, sz, color, mat, rx, ry, rz, opts)
	end
	-- lower body: main mass, shoulder crease, rockers, under-shadow
	lp(0, (0.72 + belt) / 2, 0, W, belt - 0.72, L - 0.5, body, Enum.Material.Metal, 0, 0, 0,
		{ name = "Body", collide = true, shadow = true, refl = 0.18 })
	lp(0, belt - 0.18, 0, W - 0.24, 0.42, L - 1.1, darkBody, Enum.Material.Metal, 0, 0, 0,
		{ name = "Shoulder", shadow = true, refl = 0.18 })
	lp(0, 0.62, 0, W - 0.7, 0.5, L - 1.6, Color3.fromRGB(22, 22, 26), Enum.Material.Rubber, 0, 0, 0,
		{ name = "UnderShadow", query = false })
	for _, sx in ipairs({ 1, -1 }) do
		lp(sx * (W / 2 + 0.02), 1.0, 0, 0.16, 0.5, L - 3.4, Color3.fromRGB(30, 30, 34),
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Rocker", query = false })
		-- side trim strip + door seams + handles
		lp(sx * (W / 2 + 0.05), belt - 0.85, 0, 0.09, 0.16, L - 2.8, chrome, Enum.Material.Metal, 0, 0, 0,
			{ name = "SideTrim", query = false, refl = 0.5 })
		local doorZ = t.van and { 4.6 } or t.box and { 5.2 } or { 1.15, -2.15 }
		for _, dz in ipairs(doorZ) do
			lp(sx * (W / 2 + 0.04), (1.15 + belt) / 2, dz, 0.07, belt - 1.2, 0.13,
				Color3.fromRGB(18, 18, 22), Enum.Material.SmoothPlastic, 0, 0, 0, { name = "DoorSeam", query = false })
			lp(sx * (W / 2 + 0.1), belt - 0.55, dz - 0.75, 0.12, 0.17, 0.95, chrome, Enum.Material.Metal, 0, 0, 0,
				{ name = "DoorHandle", query = false, refl = 0.5 })
		end
		-- wheel-arch shadow + lip
		for _, wz in ipairs({ t.wheelZ, -t.wheelZ }) do
			lp(sx * (W / 2 - 0.04), t.wheelR + 0.12, wz, 0.18, t.wheelR * 2.32, t.wheelR * 2.32,
				Color3.fromRGB(14, 14, 17), Enum.Material.Rubber, 0, 0, 0,
				{ name = "WheelArch", shape = Enum.PartType.Cylinder, query = false })
		end
		for _, wz in ipairs({ t.wheelZ, -t.wheelZ }) do
			lp(sx * (W / 2 - 0.32), belt - 0.32, wz, 0.85, 0.85, t.wheelR * 2.5, body,
				Enum.Material.Metal, 0, 0, 0,
				{ name = "FenderHump", shape = Enum.PartType.Ball, shadow = true, refl = 0.18 })
		end
		-- mirror on a stalk
		lp(sx * (W / 2 + 0.28), belt + 0.62, cabFront - 0.75, 0.62, 0.14, 0.14, C.black,
			Enum.Material.SmoothPlastic, 0, 0, sx * -12, { name = "MirrorStalk", query = false })
		lp(sx * (W / 2 + 0.55), belt + 0.78, cabFront - 0.75, 0.34, 0.62, 1.0, darkBody,
			Enum.Material.Metal, 0, 0, 0, { name = "Mirror", shadow = true })
		lp(sx * (W / 2 + 0.55), belt + 0.78, cabFront - 1.28, 0.3, 0.5, 0.08, chrome,
			Enum.Material.Glass, 0, 0, 0, { name = "MirrorGlass", query = false, refl = 0.6 })
	end
	-- wheels: tire, sidewall ring, brake disc, rim, 5 spokes, hub, lugs
	for _, sx in ipairs({ 1, -1 }) do
		for _, wz in ipairs({ t.wheelZ, -t.wheelZ }) do
			local wx = sx * (W / 2 - 0.28)
			lp(wx, t.wheelR, wz, 0.95, t.wheelR * 2, t.wheelR * 2, Color3.fromRGB(24, 24, 28),
				Enum.Material.Rubber, 0, 0, 0, { name = "Tire", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			lp(wx + sx * 0.34, t.wheelR, wz, 0.34, t.wheelR * 1.72, t.wheelR * 1.72,
				Color3.fromRGB(34, 34, 38), Enum.Material.Rubber, 0, 0, 0,
				{ name = "Sidewall", shape = Enum.PartType.Cylinder, query = false })
			if t.classic then
				lp(wx + sx * 0.44, t.wheelR, wz, 0.2, t.wheelR * 1.5, t.wheelR * 1.5,
					Color3.fromRGB(238, 236, 228), Enum.Material.Rubber, 0, 0, 0,
					{ name = "Whitewall", shape = Enum.PartType.Cylinder, query = false })
			end
			lp(wx + sx * 0.4, t.wheelR, wz, 0.22, t.wheelR * 1.06, t.wheelR * 1.06,
				Color3.fromRGB(120, 124, 130), Enum.Material.Metal, 0, 0, 0,
				{ name = "BrakeDisc", shape = Enum.PartType.Cylinder, query = false })
			lp(wx + sx * 0.52, t.wheelR, wz, 0.2, t.wheelR * 1.28, t.wheelR * 1.28,
				Color3.fromRGB(52, 54, 60), Enum.Material.Metal, 0, 0, 0,
				{ name = "RimBarrel", shape = Enum.PartType.Cylinder, query = false })
			for i = 0, 4 do
				local a = i * math.pi * 2 / 5 + 0.4
				lp(wx + sx * 0.64, t.wheelR + math.sin(a) * t.wheelR * 0.34, wz + math.cos(a) * t.wheelR * 0.34,
					0.16, t.wheelR * 0.78, 0.3, chrome, Enum.Material.Metal, math.deg(a) + 90, 0, 0,
					{ name = "Spoke", query = false, refl = 0.55 })
			end
			lp(wx + sx * 0.66, t.wheelR, wz, 0.24, 0.52, 0.52, chrome, Enum.Material.Metal, 0, 0, 0,
				{ name = "Hub", shape = Enum.PartType.Cylinder, query = false, refl = 0.55 })
		end
	end
	-- cabin: glasshouse with pillars, or open top / van / box
	local cabLen = cabFront - cabRear
	local cabMid = (cabRear + cabFront) / 2
	if t.box then
		-- cargo box with ribbed sides + roof rail + rear door seams
		lp(0, 4.65, -2.6, W, 5.7, 11.8, Color3.fromRGB(232, 233, 235), Enum.Material.Metal, 0, 0, 0,
			{ name = "CargoBox", collide = true, shadow = true })
		for i = 0, 7 do
			for _, sx in ipairs({ 1, -1 }) do
				lp(sx * (W / 2 + 0.04), 4.65, -7.6 + i * 1.45, 0.09, 5.5, 0.22,
					Color3.fromRGB(198, 200, 204), Enum.Material.Metal, 0, 0, 0, { name = "CargoRib", query = false })
			end
		end
		lp(0, 7.58, -2.6, W + 0.15, 0.22, 12.0, Color3.fromRGB(210, 212, 216), Enum.Material.Metal, 0, 0, 0,
			{ name = "CargoRoof", shadow = true })
		lp(0, (belt + roof) / 2, cabMid, W - 0.5, roof - belt, cabLen, glassC, Enum.Material.Glass, 0, 0, 0,
			{ name = "CabGlass", transp = 0.12, collide = true, refl = 0.55 })
		lp(0, roof + 0.02, cabMid - 0.2, W - 0.3, 0.34, cabLen + 0.5, body, Enum.Material.Metal, 0, 0, 0,
			{ name = "CabRoof", shadow = true })
	elseif t.van then
		lp(0, (belt + roof) / 2 + 0.4, -1.6, W - 0.15, roof - belt + 0.6, L - 4.6, body,
			Enum.Material.Metal, 0, 0, 0, { name = "VanBody", collide = true, shadow = true, refl = 0.15 })
		lp(0, roof + 0.05, -1.4, W - 0.4, 0.3, L - 4.2, darkBody, Enum.Material.Metal, 0, 0, 0,
			{ name = "VanRoof", shadow = true })
		for _, sx in ipairs({ 1, -1 }) do
			lp(sx * (W / 2 - 0.2), belt + 1.15, cabMid, 0.3, 1.9, cabLen - 0.7, glassC, Enum.Material.Glass, 0, 0, 0,
				{ name = "CabGlass", transp = 0.12, refl = 0.55 })
			lp(sx * (W / 2 + 0.04), 4.9, -2.2, 0.08, 0.2, 8.6, chrome, Enum.Material.Metal, 0, 0, 0,
				{ name = "VanStripe", query = false })
		end
		lp(0, belt - 0.55, L / 2 - 0.85, W - 0.7, 1.5, 2.1, body, Enum.Material.Metal, 0, 180, 0,
			{ name = "VanNose", wedge = true, shadow = true, refl = 0.15 })
		lp(0, belt + 1.28, cabFront - 0.42, W - 1.5, 2.5, 0.16, glassC, Enum.Material.Glass, -20, 0, 0,
			{ name = "VanWindshield", transp = 0.22, refl = 0.46 })
	elseif t.open then
		-- windshield frame + folded soft top + tonneau
		lp(0, belt + 0.85, cabFront - 0.35, W - 1.1, 1.9, 0.16, glassC, Enum.Material.Glass, -30, 0, 0,
			{ name = "Windshield", transp = 0.22, refl = 0.45 })
		lp(0, belt + 0.28, cabRear + 0.5, W - 1.3, 0.55, 1.7, Color3.fromRGB(38, 36, 40),
			Enum.Material.Fabric, 0, 0, 0, { name = "FoldedTop", shadow = true })
		for _, sx in ipairs({ 1, -1 }) do
			lp(sx * (W / 2 - 0.55), belt + 0.8, cabFront - 0.75, 0.24, 1.9, 0.34, darkBody,
				Enum.Material.Metal, -30, 0, 0, { name = "APillar" })
		end
	else
		lp(0, (belt + roof) / 2, cabMid - 0.15, W - 0.9, roof - belt, cabLen - 0.4, glassC,
			Enum.Material.Glass, 0, 0, 0, { name = "CabinGlass", transp = 0.12, collide = true, refl = 0.55 })
		lp(0, roof - 0.02, cabMid - 0.35, W - 0.75, 0.34, cabLen - 0.9, body, Enum.Material.Metal, 0, 0, 0,
			{ name = "Roof", shadow = true, refl = 0.18 })
		if spec.type == "suv" then
			for _, sx in ipairs({ 1, -1 }) do
				lp(sx * (W / 2 - 0.85), roof + 0.32, cabMid - 0.4, 0.22, 0.22, cabLen - 1.6, chrome,
					Enum.Material.Metal, 0, 0, 0, { name = "RoofRail", query = false })
			end
		end
		-- pillars + window frames
		for _, sx in ipairs({ 1, -1 }) do
			lp(sx * (W / 2 - 0.42), (belt + roof) / 2, cabFront - 0.72, 0.3, roof - belt, 0.42, darkBody,
				Enum.Material.Metal, -24, 0, 0, { name = "APillar" })
			lp(sx * (W / 2 - 0.42), (belt + roof) / 2, cabMid - 0.1, 0.28, roof - belt, 0.34, C.black,
				Enum.Material.SmoothPlastic, 0, 0, 0, { name = "BPillar", query = false })
			lp(sx * (W / 2 - 0.42), (belt + roof) / 2, cabRear + 0.55, 0.32, roof - belt, 0.6, darkBody,
				Enum.Material.Metal, 20, 0, 0, { name = "CPillar" })
			lp(sx * (W / 2 - 0.3), belt + 0.12, cabMid - 0.15, 0.14, 0.2, cabLen - 0.5, chrome,
				Enum.Material.Metal, 0, 0, 0, { name = "WindowSill", query = false })
		end
		-- raked windshield / rear glass panes over the glasshouse
		lp(0, (belt + roof) / 2 + 0.08, cabFront - 0.48, W - 1.2, roof - belt + 0.55, 0.14, glassC,
			Enum.Material.Glass, -42, 0, 0, { name = "Windshield", transp = 0.1, refl = 0.55 })
		if not t.bed then
			lp(0, (belt + roof) / 2 + 0.06, cabRear + 0.5, W - 1.3, roof - belt + 0.35, 0.14, glassC,
				Enum.Material.Glass, 38, 0, 0, { name = "RearGlass", transp = 0.1, refl = 0.55 })
		end
	end
	-- hood: closed wedge, or propped open over a dressed engine bay
	local hoodLen = L / 2 - cabFront
	if spec.engine then
		local hingeZ, hingeY = cabFront + 0.15, belt + 0.42
		lp(0, hingeY + 0.82 * hoodLen * 0.42, hingeZ + 0.57 * hoodLen * 0.42,
			W - 0.9, 0.22, hoodLen * 0.88, body, Enum.Material.Metal, -55, 0, 0,
			{ name = "HoodOpen", shadow = true, refl = 0.18 })
		lp(W / 2 - 0.9, belt + 0.75, cabFront + hoodLen * 0.55, 0.09, 2.1, 0.09, chrome,
			Enum.Material.Metal, 18, 0, 0, { name = "PropRod", query = false })
		-- engine bay: block, cover, intake, battery, reservoirs, hoses
		lp(0, belt - 0.62, cabFront + hoodLen * 0.48, W - 1.5, 0.5, hoodLen * 0.82,
			Color3.fromRGB(30, 30, 34), Enum.Material.Metal, 0, 0, 0, { name = "BayFloor" })
		lp(0, belt - 0.18, cabFront + hoodLen * 0.5, 3.3, 0.75, 2.6,
			Color3.fromRGB(58, 60, 66), Enum.Material.Metal, 0, 0, 0, { name = "EngineBlock", shadow = true })
		lp(0, belt + 0.28, cabFront + hoodLen * 0.5, 2.9, 0.34, 2.2,
			Color3.fromRGB(36, 38, 44), Enum.Material.SmoothPlastic, 0, 0, 0, { name = "EngineCover" })
		lp(0, belt + 0.5, cabFront + hoodLen * 0.5, 1.7, 0.14, 0.7, C.red,
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "CoverStripe", query = false })
		for i = -1, 1 do
			lp(i * 0.85, belt + 0.12, cabFront + hoodLen * 0.5 + 1.35, 0.5, 0.5, 0.9,
				Color3.fromRGB(84, 88, 96), Enum.Material.Metal, 0, 0, 0,
				{ name = "IntakeRunner", shape = Enum.PartType.Cylinder, query = false })
		end
		lp(-(W / 2 - 1.25), belt - 0.05, cabFront + hoodLen * 0.72, 1.25, 0.95, 1.5,
			Color3.fromRGB(26, 26, 30), Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Battery" })
		lp(-(W / 2 - 1.25), belt + 0.48, cabFront + hoodLen * 0.72, 1.1, 0.12, 0.5, C.red,
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "BatteryCap", query = false })
		for _, rx in ipairs({ W / 2 - 1.15, W / 2 - 2.1 }) do
			lp(rx, belt + 0.02, cabFront + hoodLen * 0.3, 0.72, 0.85, 0.72,
				Color3.fromRGB(226, 228, 220), Enum.Material.SmoothPlastic, 0, 0, 0,
				{ name = "Reservoir", transp = 0.25 })
			lp(rx, belt + 0.5, cabFront + hoodLen * 0.3, 0.5, 0.16, 0.5, C.black,
				Enum.Material.SmoothPlastic, 0, 0, 0, { name = "ReservoirCap", query = false })
		end
		lp(1.15, belt + 0.05, cabFront + hoodLen * 0.78, 2.3, 0.42, 0.42,
			Color3.fromRGB(24, 24, 28), Enum.Material.Rubber, 0, 0, 90,
			{ name = "RadiatorHose", shape = Enum.PartType.Cylinder, query = false })
	else
		lp(0, belt + 0.02, cabFront + hoodLen * 0.47, W - 0.85, 0.48, hoodLen * 0.92, body,
			Enum.Material.Metal, 0, 180, 0, { name = "Hood", wedge = true, shadow = true, refl = 0.18 })
		for _, sx in ipairs({ 1, -1 }) do -- hood crease lines
			lp(sx * (W / 2 - 1.15), belt + 0.42, cabFront + hoodLen * 0.47, 0.09, 0.09, hoodLen * 0.8,
				darkBody, Enum.Material.Metal, 4, 0, 0, { name = "HoodCrease", query = false })
		end
	end
	-- trunk deck / pickup bed walls / classic fins
	local trunkLen = cabRear + L / 2
	if t.bed then
		for _, sx in ipairs({ 1, -1 }) do
			lp(sx * (W / 2 - 0.22), belt - 0.25, (cabRear - L / 2) / 2, 0.45, 1.5, trunkLen - 0.4, body,
				Enum.Material.Metal, 0, 0, 0, { name = "BedWall", shadow = true })
		end
		lp(0, belt - 0.25, -L / 2 + 0.3, W - 0.4, 1.5, 0.4, body, Enum.Material.Metal, 0, 0, 0,
			{ name = "Tailgate", shadow = true })
		lp(0, belt - 0.62, (cabRear - L / 2) / 2, W - 1.1, 0.22, trunkLen - 0.7,
			Color3.fromRGB(38, 38, 42), Enum.Material.DiamondPlate, 0, 0, 0, { name = "BedFloor" })
	elseif not t.van and not t.box and spec.type ~= "suv" and spec.type ~= "hatch" then
		lp(0, belt + 0.0, cabRear - trunkLen * 0.44, W - 0.9, 0.44, trunkLen * 0.86, body,
			Enum.Material.Metal, 0, 0, 0, { name = "Trunk", wedge = true, shadow = true, refl = 0.18 })
		if spec.type == "coupe" then
			lp(0, belt + 0.62, -L / 2 + 0.55, W - 1.5, 0.16, 0.85, C.black, Enum.Material.SmoothPlastic, -8, 0, 0,
				{ name = "Spoiler", shadow = true })
			for _, sx in ipairs({ 1, -1 }) do
				lp(sx * (W / 2 - 1.15), belt + 0.38, -L / 2 + 0.6, 0.18, 0.42, 0.6, C.black,
					Enum.Material.SmoothPlastic, 0, 0, 0, { name = "SpoilerPost", query = false })
			end
		end
		if t.classic then
			for _, sx in ipairs({ 1, -1 }) do
				lp(sx * (W / 2 - 0.42), belt + 0.55, -L / 2 + 1.15, 0.34, 1.05, 2.5, body,
					Enum.Material.Metal, 0, 0, 0, { name = "Fin", wedge = true, shadow = true })
				lp(sx * (W / 2 - 0.42), belt + 0.95, -L / 2 + 0.28, 0.42, 0.42, 0.42, chrome,
					Enum.Material.Metal, 0, 0, 0, { name = "FinTip", shape = Enum.PartType.Ball, query = false, refl = 0.6 })
			end
		end
	end
	-- front fascia: grille slats, segmented headlights, bumper, plate
	lp(0, 2.15, L / 2 - 0.12, W - 2.5, 0.95, 0.4, Color3.fromRGB(24, 24, 28), Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "Grille" })
	for i = 0, 4 do
		lp(0, 1.82 + i * 0.17, L / 2 + 0.1, W - 2.7, 0.07, 0.08, chrome, Enum.Material.Metal, 0, 0, 0,
			{ name = "GrilleSlat", query = false, refl = 0.5 })
	end
	for _, sx in ipairs({ 1, -1 }) do
		lp(sx * (W / 2 - 1.05), 2.42, L / 2 - 0.05, 1.75, 0.62, 0.42, Color3.fromRGB(238, 234, 214),
			Enum.Material.Glass, 0, sx * -8, 0, { name = "Headlight", refl = 0.45 })
		for i = 0, 2 do
			lp(sx * (W / 2 - 1.05) + (i - 1) * 0.5, 2.42, L / 2 + 0.18, 0.38, 0.4, 0.08, chrome,
				Enum.Material.Glass, 0, 0, 0, { name = "LampLens", shape = Enum.PartType.Cylinder, query = false, refl = 0.6 })
		end
		lp(sx * (W / 2 - 1.0), 1.62, L / 2 + 0.02, 1.5, 0.34, 0.3, Color3.fromRGB(226, 150, 52),
			Enum.Material.Glass, 0, 0, 0, { name = "Indicator", query = false })
		lp(sx * (W / 2 - 1.05), 2.45, -L / 2 + 0.05, 1.8, 0.55, 0.4, Color3.fromRGB(158, 36, 34),
			Enum.Material.Glass, 0, 0, 0, { name = "Taillight", refl = 0.4 })
		lp(sx * (W / 2 - 1.05), 2.45, -L / 2 - 0.18, 1.55, 0.16, 0.07, Color3.fromRGB(196, 70, 62),
			Enum.Material.Glass, 0, 0, 0, { name = "TailStrip", query = false })
		-- exhaust tips
		lp(sx * (W / 2 - 1.25), 0.72, -L / 2 - 0.12, 0.42, 0.42, 0.75, chrome, Enum.Material.Metal, 90, 0, 0,
			{ name = "Exhaust", shape = Enum.PartType.Cylinder, query = false, refl = 0.6 })
	end
	lp(0, 1.02, L / 2 - 0.05, W - 0.25, 0.72, 0.65, darkBody, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "BumperF", shadow = true })
	lp(0, 1.02, -L / 2 + 0.05, W - 0.25, 0.72, 0.65, darkBody, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "BumperR", shadow = true })
	lp(0, 1.55, L / 2 + 0.3, 2.1, 0.85, 0.09, C.white, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "PlateF", query = false })
	lp(0, 1.62, -L / 2 - 0.3, 2.1, 0.85, 0.09, C.white, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "PlateR", query = false })
	-- wipers resting on the windshield
	for _, sx in ipairs({ 1, -1 }) do
		lp(sx * 1.25, belt + 0.42, cabFront + 0.08, 0.1, 0.1, 2.0, C.black, Enum.Material.Rubber,
			-34, sx * 14, 0, { name = "Wiper", query = false })
	end
	-- hero details: DRL strip, full-width tail strip, fuel door, shark fin
	for _, sx in ipairs({ 1, -1 }) do
		lp(sx * (W / 2 - 1.05), 2.78, L / 2 + 0.16, 1.7, 0.13, 0.08,
			Color3.fromRGB(220, 242, 255), Enum.Material.Neon, 0, sx * -8, 0,
			{ name = "DRLStrip", query = false, noJitter = true })
		lp(sx * (W / 2 + 0.06), 1.28, 0, 0.1, 0.22, L - 3.0, darkBody,
			Enum.Material.Metal, 0, 0, 0, { name = "SideSkirt", query = false })
	end
	lp(0, 2.72, -L / 2 - 0.14, W - 2.2, 0.15, 0.08, Color3.fromRGB(196, 52, 48),
		Enum.Material.Neon, 0, 0, 0, { name = "TailStripFull", query = false, noJitter = true })
	lp(W / 2 + 0.05, belt - 0.75, cabRear - 0.9, 0.1, 0.85, 0.85, darkBody,
		Enum.Material.Metal, 0, 0, 0, { name = "FuelDoor", shape = Enum.PartType.Cylinder, query = false })
	if not t.open and not t.van and not t.box then
		lp(0, roof + 0.28, cabRear + 0.7, 0.26, 0.55, 1.1, darkBody,
			Enum.Material.Metal, 0, 0, 0, { name = "SharkFin", wedge = true, query = false })
	end
	-- interior dressing: ALWAYS built. Exterior-only jobs used to
	-- show a hollow solid-glass cabin with no seats/dash/wheel --
	-- the car the player stares at for the whole job read fake
	-- through its own glasshouse. ~25 parts/car, few cars live.
	do
		local seatC = Color3.fromRGB(74, 62, 58)
		local seatC2 = Color3.fromRGB(92, 78, 70)
		lp(0, 1.58, cabMid, W - 1.7, 0.24, cabLen - 0.8, Color3.fromRGB(44, 42, 46), Enum.Material.Fabric, 0, 0, 0,
			{ name = "Carpet", query = false })
		local function seatRow(z, bench)
			if bench then
				lp(0, belt - 0.78, z, W - 1.9, 0.55, 1.9, seatC, Enum.Material.Fabric, 0, 0, 0,
					{ name = "BenchBase", shadow = true })
				lp(0, belt + 0.35, z - 1.05, W - 1.9, 1.9, 0.5, seatC2, Enum.Material.Fabric, 10, 0, 0,
					{ name = "BenchBack", shadow = true })
				for i = -1, 1 do
					lp(i * 1.55, belt + 1.55, z - 1.3, 1.0, 0.62, 0.4, seatC, Enum.Material.Fabric, 10, 0, 0,
						{ name = "Headrest", query = false })
					lp(i * 1.55, belt - 0.48, z, 0.09, 0.09, 1.7, seatC2, Enum.Material.Fabric, 0, 0, 0,
						{ name = "SeatSeam", query = false })
				end
			else
				for _, sx in ipairs({ 1, -1 }) do
					lp(sx * 1.45, belt - 0.78, z, 2.15, 0.55, 1.95, seatC, Enum.Material.Fabric, 0, 0, 0,
						{ name = "SeatBase", shadow = true })
					lp(sx * 1.45, belt + 0.38, z - 1.08, 2.15, 2.0, 0.5, seatC2, Enum.Material.Fabric, 12, 0, 0,
						{ name = "SeatBack", shadow = true })
					lp(sx * 1.45, belt + 1.62, z - 1.34, 1.05, 0.62, 0.4, seatC, Enum.Material.Fabric, 12, 0, 0,
						{ name = "Headrest", query = false })
					for i = -1, 1 do
						lp(sx * 1.45 + i * 0.62, belt - 0.48, z, 0.08, 0.08, 1.75, seatC2, Enum.Material.Fabric, 0, 0, 0,
							{ name = "SeatSeam", query = false })
					end
				end
			end
		end
		seatRow(cabFront - 1.85, false)
		if not t.van and not t.box and not t.bed then seatRow(cabRear + 1.35, true) end
		-- dash, wheel, console, screen
		lp(0, belt - 0.12, cabFront - 0.62, W - 1.6, 0.85, 1.15, Color3.fromRGB(40, 40, 46),
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Dash", shadow = true })
		lp(0, belt + 0.42, cabFront - 0.95, 1.7, 0.95, 0.14, Color3.fromRGB(30, 60, 84),
			Enum.Material.Glass, -14, 0, 0, { name = "Screen", query = false, refl = 0.5 })
		lp(-1.45, belt + 0.28, cabFront - 1.25, 1.55, 1.55, 0.18, C.black, Enum.Material.Rubber, 68, 0, 0,
			{ name = "SteeringWheel", shape = Enum.PartType.Cylinder, query = false })
		lp(-1.45, belt + 0.28, cabFront - 1.25, 0.5, 0.5, 0.3, Color3.fromRGB(52, 52, 58),
			Enum.Material.SmoothPlastic, 68, 0, 0, { name = "WheelHub", shape = Enum.PartType.Cylinder, query = false })
		lp(0, belt - 0.72, cabFront - 2.2, 1.05, 0.75, 2.6, Color3.fromRGB(48, 46, 50),
			Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Console" })
		lp(0, belt - 0.28, cabFront - 1.7, 0.16, 0.7, 0.16, chrome, Enum.Material.Metal, -16, 0, 0,
			{ name = "Shifter", query = false })
	end
	return car
end

---------------------------------------------------------------- PROPS / ENVIRONMENTS
local function groundSlab(parent, cx, cz, w, d, color, mat, name)
	return box(parent, cx, -0.5, cz, w, 1, d, color, mat, 0,
		{ name = name or "Ground", collide = true, shadow = false })
end
local function roadEW(parent, x1, x2, z, w)
	local m = model(parent, "Road")
	box(m, (x1 + x2) / 2, 0.02, z, x2 - x1, 0.12, w, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "Asphalt", collide = true })
	for x = x1 + 4, x2 - 4, 9 do
		box(m, x, 0.1, z, 4.2, 0.05, 0.55, Color3.fromRGB(226, 204, 120), Enum.Material.SmoothPlastic, 0,
			{ name = "LaneDash", query = false })
	end
	speckle(m, (x1 + x2) / 2, z, x2 - x1, w, 0.1, math.floor((x2 - x1) / 6), -- Round5 perf trim: road speckle
		{ Color3.fromRGB(66, 68, 74), Color3.fromRGB(44, 46, 52) }, Enum.Material.Asphalt, 991, 0.3, 0.9)
	return m
end
local function sidewalkEW(parent, x1, x2, z)
	box(parent, (x1 + x2) / 2, 0.14, z, x2 - x1, 0.28, 5, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Sidewalk", collide = true })
	for x = x1 + 6, x2 - 2, 24 do -- Round5 perf trim: sidewalk joints
		box(parent, x, 0.3, z, 0.22, 0.05, 5, C.concreteDark, Enum.Material.Concrete, 0,
			{ name = "WalkJoint", query = false })
	end
end
local function parkingLines(parent, cx, cz, n, stallW, depth, yawDeg)
	local base = CFrame.new(cx, 0, cz) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	for i = 0, n do
		LP(parent, base, -n * stallW / 2 + i * stallW, 0.09, 0, 0.42, 0.05, depth,
			Color3.fromRGB(232, 232, 226), Enum.Material.SmoothPlastic, 0, 0, 0,
			{ name = "StallLine", query = false })
	end
end
-- detailing props: bucket, cart with bottles, washer unit, vacuum, cones
local function makeBucket(parent, x, z, color)
	local m = model(parent, "Bucket")
	P(m, Vector3.new(1.5, 1.7, 1.7), CFrame.new(x, 0.75, z) * CFrame.Angles(0, 0, math.rad(90)),
		color or C.foamBlue, Enum.Material.SmoothPlastic,
		{ name = "BucketBody", mesh = "cylinder", collide = true, shadow = true })
	P(m, Vector3.new(0.18, 1.55, 1.55), CFrame.new(x, 1.52, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(240, 246, 250), Enum.Material.SmoothPlastic,
		{ name = "Suds", shape = Enum.PartType.Cylinder, query = false })
	for i = 1, 5 do
		local a = i * 1.26
		P(m, Vector3.new(0.42, 0.42, 0.42),
			CFrame.new(x + math.cos(a) * 0.5, 1.68, z + math.sin(a) * 0.5),
			Color3.fromRGB(250, 252, 255), Enum.Material.SmoothPlastic,
			{ name = "FoamBubble", shape = Enum.PartType.Ball, query = false })
	end
	return m
end
local BOTTLE_COLORS = {
	Color3.fromRGB(64, 140, 190), Color3.fromRGB(220, 120, 60), Color3.fromRGB(90, 170, 90),
	Color3.fromRGB(190, 70, 90), Color3.fromRGB(240, 200, 70), Color3.fromRGB(120, 90, 180),
}
local function makeBottle(parent, x, y, z, color, s)
	s = s or 1
	local m = model(parent, "Bottle")
	P(m, Vector3.new(0.85 * s, 0.55 * s, 0.55 * s), CFrame.new(x, y + 0.42 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
		color, Enum.Material.SmoothPlastic, { name = "BottleBody", shape = Enum.PartType.Cylinder, query = false })
	box(m, x, y + 0.42 * s, z + 0.3 * s, 0.42 * s, 0.55 * s, 0.06, C.white, Enum.Material.SmoothPlastic, 0,
		{ name = "BottleLabel", query = false })
	box(m, x, y + 0.98 * s, z, 0.22 * s, 0.3 * s, 0.22 * s, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "BottleCap", query = false })
	box(m, x + 0.22 * s, y + 1.12 * s, z, 0.5 * s, 0.14 * s, 0.16 * s, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "Trigger", query = false })
	return m
end
local function makeCart(parent, x, z, yawDeg)
	local m = model(parent, "DetailCart")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	for lvl = 0, 2 do
		LP(m, base, 0, 0.85 + lvl * 1.15, 0, 3.4, 0.18, 2.0, Color3.fromRGB(44, 48, 54),
			Enum.Material.Metal, 0, 0, 0, { name = "CartShelf", collide = lvl == 0, shadow = true })
	end
	for _, sx in ipairs({ -1.55, 1.55 }) do
		for _, sz in ipairs({ -0.85, 0.85 }) do
			LP(m, base, sx, 1.7, sz, 0.16, 3.3, 0.16, C.metal, Enum.Material.Metal, 0, 0, 0,
				{ name = "CartPost", query = false })
			LP(m, base, sx, 0.32, sz, 0.62, 0.62, 0.3, C.black, Enum.Material.Rubber, 0, 0, 0,
				{ name = "Caster", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	LP(m, base, 1.95, 3.1, 0, 0.16, 0.16, 1.9, C.metal, Enum.Material.Metal, 0, 0, 0,
		{ name = "CartHandle", query = false })
	-- bottles + folded towels on shelves (local coords -> world for bottles)
	for i = 0, 4 do
		local lp = Vector3.new(-1.3 + i * 0.65, 3.25, -0.45)
		local wp = Vector3.new(x, 0, z) + rotYaw(lp, yawDeg or 0)
		makeBottle(m, wp.X - OFF.x, wp.Y, wp.Z - OFF.z, BOTTLE_COLORS[(i % 6) + 1], 0.95)
	end
	for i = 0, 2 do
		LP(m, base, -1.05 + i * 1.05, 2.32, 0.35, 0.95, 0.42, 1.25,
			({ Color3.fromRGB(240, 200, 70), Color3.fromRGB(120, 190, 220), Color3.fromRGB(240, 240, 238) })[i + 1],
			Enum.Material.Fabric, 0, i * 7 - 7, 0, { name = "FoldedTowel", query = false })
	end
	LP(m, base, 0.9, 1.35, 0, 1.5, 0.8, 1.5, Color3.fromRGB(190, 60, 55), Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "PolisherCase", shadow = true })
	return m
end
local function makeWasherUnit(parent, x, z, yawDeg, tier)
	tier = tier or 0
	local m = model(parent, "PressureWasher")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local bodyC = ({ Color3.fromRGB(210, 90, 50), Color3.fromRGB(64, 140, 190),
		Color3.fromRGB(40, 160, 110), Color3.fromRGB(150, 70, 180) })[math.min(4, tier + 1)]
	LP(m, base, 0, 1.35, 0, 2.2, 2.3, 1.7, bodyC, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "WasherBody", collide = true, shadow = true })
	LP(m, base, 0, 2.75, -0.3, 1.9, 0.5, 0.28, C.black, Enum.Material.Rubber, -18, 0, 0,
		{ name = "WasherHandle", query = false })
	for _, sx in ipairs({ -0.95, 0.95 }) do
		LP(m, base, sx, 0.62, -0.75, 1.15, 1.15, 0.42, C.black, Enum.Material.Rubber, 0, 90, 0,
			{ name = "WasherWheel", shape = Enum.PartType.Cylinder, query = false })
	end
	-- hose reel: torus approximated by ring of small cylinders + wound hose disc
	LP(m, base, 0, 2.15, 0.95, 1.7, 1.7, 0.5, Color3.fromRGB(36, 60, 90), Enum.Material.Rubber, 0, 0, 0,
		{ name = "HoseCoil", shape = Enum.PartType.Cylinder, query = false })
	LP(m, base, 0, 2.15, 1.22, 0.5, 0.5, 0.24, C.metal, Enum.Material.Metal, 0, 0, 0,
		{ name = "ReelHub", shape = Enum.PartType.Cylinder, query = false })
	-- foam bottle on top grows with tier
	local bs = 0.9 + tier * 0.22
	LP(m, base, 0.62, 2.55 + bs * 0.4, 0.45, 0.72 * bs, 0.95 * bs, 0.72 * bs,
		Color3.fromRGB(240, 246, 250), Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "FoamBottle", shape = Enum.PartType.Cylinder, transp = 0.15 })
	return m
end
local function makeVacuumUnit(parent, x, z, yawDeg)
	local m = model(parent, "VacuumUnit")
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	LP(m, base, 0, 1.25, 0, 2.0, 2.5, 2.0, Color3.fromRGB(214, 120, 44), Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "VacCanister", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	LP(m, base, 0, 2.72, 0, 1.7, 0.5, 1.7, C.black, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "VacLid", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 5 do
		local a = i * math.pi / 3
		LP(m, base, math.cos(a) * 1.02, 1.25, math.sin(a) * 1.02, 0.14, 2.3, 0.14,
			Color3.fromRGB(180, 96, 34), Enum.Material.SmoothPlastic, 0, 0, 0, { name = "VacRib", query = false })
	end
	-- corrugated hose arcing to the floor: segmented cylinders
	for i = 0, 6 do
		local t = i / 6
		LP(m, base, 0.9 + t * 2.6, 2.6 - t * t * 2.2, 0.4 + t * 0.8, 0.42, 0.42, 0.62,
			Color3.fromRGB(40, 40, 46), Enum.Material.Rubber, 0, -18, 0,
			{ name = "VacHose", shape = Enum.PartType.Cylinder, query = false })
	end
	return m
end
local function makeCone(parent, x, z)
	local m = model(parent, "Cone")
	box(m, x, 0.09, z, 1.15, 0.18, 1.15, Color3.fromRGB(216, 104, 44), Enum.Material.Rubber, 0,
		{ name = "ConeBase", collide = true })
	P(m, Vector3.new(0.95, 1.9, 0.95), CFrame.new(x, 1.05, z), Color3.fromRGB(226, 112, 48),
		Enum.Material.SmoothPlastic, { name = "ConeBody", mesh = "cone", shadow = true })
	P(m, Vector3.new(0.62, 0.5, 0.62), CFrame.new(x, 1.12, z), C.white,
		Enum.Material.SmoothPlastic, { name = "ConeStripe", mesh = "cone", query = false })
	return m
end
local function makeSpigot(parent, x, z, owner)
	local m = model(parent, "Spigot")
	box(m, x, 1.5, z, 0.55, 3.0, 0.55, C.metal, Enum.Material.Metal, 0,
		{ name = "SpigotPost", collide = true, shadow = true })
	box(m, x, 3.15, z + 0.55, 0.34, 0.34, 1.35, Color3.fromRGB(90, 96, 104), Enum.Material.Metal, 0,
		{ name = "SpigotArm", query = false })
	P(m, Vector3.new(0.55, 0.55, 0.55), CFrame.new(x, 2.95, z + 1.15), C.foamBlue,
		Enum.Material.Metal, { name = "SpigotTap", shape = Enum.PartType.Ball, query = false })
	P(m, Vector3.new(0.16, 1.7, 1.7), CFrame.new(x, 0.08, z + 1.15) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(96, 150, 190), Enum.Material.Glass,
		{ name = "Puddle", shape = Enum.PartType.Cylinder, transp = 0.35, query = false, refl = 0.5 })
	sign(m, x, 4.35, z, 5.2, 1.5, 180, "WATER", "stand here to refill", C.navy)
	table.insert(refillPoints, { pos = Vector3.new(x + OFF.x, 2, z + OFF.z), owner = owner })
	return m
end
local function drainGrate(parent, cx, cz, w)
	box(parent, cx, 0.07, cz, w, 0.08, 1.15, Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0,
		{ name = "DrainChannel", query = false })
	for x = cx - w / 2 + 0.7, cx + w / 2 - 0.5, 1.4 do
		box(parent, x, 0.13, cz, 0.5, 0.06, 0.95, Color3.fromRGB(84, 88, 94), Enum.Material.Metal, 0,
			{ name = "DrainSlat", query = false })
	end
end
local function fenceRun(parent, x1, z1, x2, z2, color)
	local m = model(parent, "Fence")
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	local n = math.floor(len / 2.0)
	for i = 0, n do
		local lz = -len / 2 + i * 2.0
		LP(m, base, 0, 2.1, lz, 0.2, 4.2, 0.82, color or C.white, Enum.Material.Wood, 0, 0, 0,
			{ name = "Picket", collide = true, shadow = true })
		LP(m, base, 0, 4.42, lz, 0.24, 0.5, 0.84, color or C.white, Enum.Material.Wood, 0, 0, 0,
			{ name = "PicketTip", mesh = "cone", query = false })
	end
	for _, ry in ipairs({ 1.2, 3.2 }) do
		LP(m, base, -0.16, ry, 0, 0.16, 0.4, len, color or C.white, Enum.Material.Wood, 0, 0, 0,
			{ name = "FenceRail", query = false })
	end
	return m
end
local function chainLink(parent, x1, z1, x2, z2)
	local m = model(parent, "ChainLink")
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	LP(m, base, 0, 3.4, 0, 0.12, 6.4, len, Color3.fromRGB(170, 176, 184), Enum.Material.Metal, 0, 0, 0,
		{ name = "Mesh", transp = 0.72, collide = true })
	LP(m, base, 0, 6.7, 0, 0.22, 0.22, len, C.metal, Enum.Material.Metal, 0, 0, 0,
		{ name = "TopRail", query = false })
	local n = math.floor(len / 14)
	for i = 0, n do
		LP(m, base, 0, 3.4, -len / 2 + i * 14, 0.4, 6.9, 0.4, C.metal, Enum.Material.Metal, 0, 0, 0,
			{ name = "FencePost", collide = true, shadow = true })
	end
	return m
end

local function setupLighting()
	Lighting.ClockTime = 15.0 -- warm afternoon (interior/entry readability pass)
	Lighting.Brightness = 2.2
	Lighting.Ambient = Color3.fromRGB(138, 130, 118) -- warm floor: interiors never read dark
	Lighting.OutdoorAmbient = Color3.fromRGB(146, 140, 130)
	Lighting.FogColor = Color3.fromRGB(188, 216, 236)
	Lighting.FogStart = 320
	Lighting.FogEnd = 850
	Lighting.GlobalShadows = true
	-- Lighting.Technology=Future is serialized in the .rbxlx (non-scriptable at runtime)
	local function ensure(class, name, props)
		local inst = Lighting:FindFirstChild(name)
		if not inst then
			inst = Instance.new(class)
			inst.Name = name
			inst.Parent = Lighting
		end
		for k, v in pairs(props) do pcall(function() inst[k] = v end) end
		return inst
	end
	ensure("Atmosphere", "DetailAtmosphere", {
		Density = 0.32, Offset = 0.25, Color = Color3.fromRGB(205, 224, 238),
		Decay = Color3.fromRGB(120, 150, 180), Glare = 0.25, Haze = 1.6,
	})
	ensure("Sky", "DetailSky", { CelestialBodiesShown = true })
	ensure("ColorCorrectionEffect", "DetailGrade", {
		Brightness = 0.06, Contrast = 0.06, Saturation = 0.14, -- visual pass: +0.42 over saturated palette read neon/kid; palette carries vibrancy now
		TintColor = Color3.fromRGB(255, 248, 238),
	})
	ensure("BloomEffect", "DetailBloom", { Intensity = 0.18, Size = 24, Threshold = 0.95 })
	ensure("SunRaysEffect", "DetailSunRays", { Intensity = 0.05, Spread = 0.7 })
end

-- Detailing shop building (hub): glass front, 3 open wash bays with
-- foam arches, chemical shelves, tool display rack, fascia sign.
local function plantOffice(parent, x, z)
	P(parent, Vector3.new(1.6, 2.0, 2.0), CFrame.new(x, 0.9, z) * CFrame.Angles(math.rad(180), 0, 0),
		Color3.fromRGB(176, 96, 64), Enum.Material.Slate, { name = "OfficePot", mesh = "cone", collide = true, shadow = true })
	for i = 1, 6 do
		local a = i / 6 * math.pi * 2
		P(parent, Vector3.new(2.8, 0.5, 0.16),
			CFrame.new(x + math.cos(a) * 0.7, 2.9, z + math.sin(a) * 0.7) * CFrame.Angles(0, -a, math.rad(32)),
			C.leaf, Enum.Material.Grass, { name = "OfficeLeaf", query = false, shadow = true })
	end
end
local function buildShop(parent, cx, cz)
	local m = model(parent, "DetailShop")
	local wall = Color3.fromRGB(214, 210, 202)
	local accent = C.navy
	-- main block behind bays, with a REAL office doorway at cx+1
	-- (fix: was one solid 96-wide block; glass in front of a wall)
	box(m, cx - 25, 8, cz - 16, 46, 16, 26, wall, Enum.Material.Brick, 0,
		{ name = "ShopBlockL", collide = true, shadow = true })
	box(m, cx + 26, 8, cz - 16, 44, 16, 26, wall, Enum.Material.Brick, 0,
		{ name = "ShopBlockR", collide = true, shadow = true })
	box(m, cx + 1, 13, cz - 16, 6, 6, 26, wall, Enum.Material.Brick, 0,
		{ name = "ShopDoorHeader", collide = true, shadow = true })
	-- office interior (hollow behind the doorway)
	box(m, cx + 1, 0.12, cz - 16, 6, 0.24, 26, Color3.fromRGB(150, 132, 110), Enum.Material.WoodPlanks, 0,
		{ name = "OfficeFloor", collide = true })
	box(m, cx - 2.2, 5, cz - 16, 0.4, 10, 26, Color3.fromRGB(226, 220, 206), Enum.Material.Concrete, 0,
		{ name = "OfficeWallL", collide = true })
	box(m, cx + 4.2, 5, cz - 16, 0.4, 10, 26, Color3.fromRGB(226, 220, 206), Enum.Material.Concrete, 0,
		{ name = "OfficeWallR", collide = true })
	box(m, cx + 1, 10.1, cz - 16, 6.4, 0.4, 26, C.trim, Enum.Material.Concrete, 0,
		{ name = "OfficeCeiling", query = false })
	box(m, cx + 1, 5, cz - 28.8, 6.4, 10, 0.4, Color3.fromRGB(226, 220, 206), Enum.Material.Concrete, 0,
		{ name = "OfficeBackWall", collide = true })
	-- open glass office door, flat against interior wall (no collision)
	box(m, cx - 1.6, 4.6, cz - 5.2, 0.3, 9.2, 4.6, C.glass, Enum.Material.Glass, 0,
		{ name = "OfficeDoorOpen", transp = 0.28, refl = 0.45 })
	box(m, cx - 1.6, 4.6, cz - 7.3, 0.35, 2.4, 0.25, C.metal, Enum.Material.Metal, 0,
		{ name = "OfficeDoorPull", query = false })
	sign(m, cx + 1, 11.3, cz - 2.4, 9, 1.9, 180, "OFFICE - ENTER", nil, C.teal)
	box(m, cx + 1, 0.2, cz - 1.2, 6, 0.12, 3.4, Color3.fromRGB(40, 60, 80), Enum.Material.Fabric, 0,
		{ name = "OfficeMat", query = false })
	box(m, cx, 16.6, cz - 16, 99, 1.3, 29, Color3.fromRGB(66, 70, 78), Enum.Material.Concrete, 0,
		{ name = "ShopRoof", shadow = true })
	box(m, cx, 17.6, cz - 16, 60, 1.1, 16, Color3.fromRGB(56, 60, 68), Enum.Material.Slate, 0,
		{ name = "ShopRoofTop", shadow = true })
	-- parapet + fascia sign band
	box(m, cx, 14.6, cz - 2.6, 97, 3.4, 1.1, accent, Enum.Material.Metal, 0,
		{ name = "Fascia", shadow = true })
	sign(m, cx, 14.6, cz - 1.9, 62, 3.0, 180, "APEX AUTO DETAILING", "foam - clay - polish - wax", accent)
	-- brick courses on the block front
	for i = 0, 5 do
		box(m, cx, 2.2 + i * 2.4, cz - 2.92, 96, 0.22, 0.14, Color3.fromRGB(188, 182, 172),
			Enum.Material.Brick, 0, { name = "BrickCourse", query = false })
	end
	-- glass storefront left, office door, windows with mullions
	for i = 0, 3 do
		local wx = cx - 38 + i * 11
		box(m, wx, 5.2, cz - 2.85, 9.4, 8.6, 0.35, C.glass, Enum.Material.Glass, 0,
			{ name = "ShopGlass", collide = true, transp = 0.28, refl = 0.45 })
		box(m, wx, 9.75, cz - 2.8, 9.9, 0.5, 0.5, accent, Enum.Material.Metal, 0, { name = "GlassHeader", query = false })
		box(m, wx, 5.2, cz - 2.72, 0.32, 8.6, 0.2, accent, Enum.Material.Metal, 0, { name = "Mullion", query = false })
		box(m, wx, 7.4, cz - 2.72, 9.4, 0.3, 0.2, accent, Enum.Material.Metal, 0, { name = "Transom", query = false })
	end
	-- chemical shelves visible behind glass
	for shelf = 0, 2 do
		box(m, cx - 27, 2.0 + shelf * 2.1, cz - 5.2, 34, 0.22, 1.4, C.woodDark, Enum.Material.Wood, 0,
			{ name = "Shelf", query = false })
		for i = 0, 11 do
			makeBottle(m, cx - 42 + i * 2.75, 2.12 + shelf * 2.1, cz - 5.2,
				BOTTLE_COLORS[((i + shelf * 3) % 6) + 1], 1.25)
		end
	end
	-- three open wash bays right of storefront: piers, lintels, foam arches
	for b = 0, 2 do
		local bx = cx + 14 + b * 17
		for _, sx in ipairs({ -7.6, 7.6 }) do
			box(m, bx + sx, 5.5, cz + 4, 1.7, 11, 1.7, accent, Enum.Material.Metal, 0,
				{ name = "BayPier", collide = true, shadow = true })
			box(m, bx + sx, 0.5, cz + 4, 2.3, 1.0, 2.3, C.concreteDark, Enum.Material.Concrete, 0,
				{ name = "PierFoot", collide = true })
		end
		box(m, bx, 11.4, cz + 4, 17, 1.5, 1.9, accent, Enum.Material.Metal, 0,
			{ name = "BayLintel", shadow = true })
		sign(m, bx, 11.4, cz + 5.05, 11, 1.25, 180,
			({ "BAY 1 - FOAM", "BAY 2 - CLAY + POLISH", "BAY 3 - WAX" })[b + 1], nil,
			Color3.fromRGB(34, 66, 96))
		-- foam arch inside bay: two legs + top bar + nozzle bumps
		for _, sx in ipairs({ -5.6, 5.6 }) do
			box(m, bx + sx, 4.6, cz - 1, 0.85, 9.2, 0.85, C.teal, Enum.Material.Metal, 0,
				{ name = "ArchLeg", collide = true, shadow = true })
		end
		box(m, bx, 9.35, cz - 1, 12.1, 0.85, 0.85, C.teal, Enum.Material.Metal, 0,
			{ name = "ArchTop", shadow = true })
		for i = 0, 6 do
			P(m, Vector3.new(0.4, 0.4, 0.4), CFrame.new(bx - 4.8 + i * 1.6, 8.8, cz - 1),
				C.metal, Enum.Material.Metal, { name = "ArchNozzle", shape = Enum.PartType.Ball, query = false })
		end
		box(m, bx, 5.5, cz - 2.7, 15.4, 11, 0.5, Color3.fromRGB(198, 202, 206), Enum.Material.Brick, 0,
			{ name = "BayBackWall", query = false })
		for _, lz in ipairs({ -1, 3 }) do
			box(m, bx, 10.3, cz + lz, 8.5, 0.42, 1.5, Color3.fromRGB(60, 64, 70), Enum.Material.Metal, 0,
				{ name = "BayLightFixture", query = false })
			box(m, bx, 10.02, cz + lz, 8.0, 0.2, 1.15, Color3.fromRGB(246, 242, 226), Enum.Material.Glass, 0,
				{ name = "BayLightLens", query = false, refl = 0.4 })
		end
		-- bay floor: wet concrete, drain, guide rails
		box(m, bx, 0.06, cz + 1, 15.4, 0.12, 15, Color3.fromRGB(128, 134, 140), Enum.Material.Concrete, 0,
			{ name = "BayFloor", collide = true })
		drainGrate(m, bx, cz + 6.5, 13)
		for _, sx in ipairs({ -4.6, 4.6 }) do
			box(m, bx + sx, 0.28, cz + 1, 0.5, 0.42, 13.5, C.yellow, Enum.Material.Metal, 0,
				{ name = "GuideRail", query = false })
		end
	end
	-- tool display rack by the door: washer tiers + mitt/towel colours
	box(m, cx - 44, 2.6, cz + 3, 1.1, 5.2, 12, C.woodDark, Enum.Material.Wood, 0,
		{ name = "RackBack", collide = true, shadow = true })
	for tier = 0, 3 do
		makeWasherUnit(m, cx - 41.5, cz - 1.5 + tier * 3.4, 90, tier)
	end
	sign(m, cx - 44, 6.1, cz + 3, 11, 1.4, -90, "GEAR UPGRADES", "shop button", C.navy)
	-- DETAIL: office interior dressing (counter, chairs, posters, clock)
	box(m, cx + 1, 2.2, cz - 20, 5.4, 4.4, 1.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "OfficeCounter", collide = true, shadow = true })
	box(m, cx + 1, 4.55, cz - 20, 5.8, 0.3, 2.0, C.trim, Enum.Material.Marble, 0,
		{ name = "OfficeCounterTop", query = false })
	sign(m, cx + 1, 7.6, cz - 28.4, 5.6, 2.2, 180, "APEX", "foam - clay - wax", C.navy)
	for i, dz in ipairs({ -10, -14 }) do
		box(m, cx - 1.2, 1.5, cz + dz, 1.9, 0.35, 1.9, C.teal, Enum.Material.Fabric, 0,
			{ name = "WaitingChair", collide = true, shadow = true })
		box(m, cx - 2.0, 2.9, cz + dz, 0.3, 2.6, 1.9, C.teal, Enum.Material.Fabric, 0,
			{ name = "WaitingChairBack", shadow = true })
	end
	for i, dz in ipairs({ -12, -17, -22 }) do
		box(m, cx + 3.95, 6.4, cz + dz, 0.15, 3.6, 2.8,
			({ C.red, C.teal, C.yellow })[i], Enum.Material.SmoothPlastic, 0,
			{ name = "OfficePoster", query = false })
	end
	P(m, Vector3.new(0.25, 2.4, 2.4), CFrame.new(cx - 1.9, 8.2, cz - 20) * CFrame.Angles(0, 0, math.rad(90)),
		C.trim, Enum.Material.SmoothPlastic, { name = "OfficeClock", shape = Enum.PartType.Cylinder, query = false })
	for _, dz in ipairs({ -9, -16, -23 }) do
		box(m, cx + 1, 9.7, cz + dz, 3.6, 0.22, 1.1, Color3.fromRGB(246, 242, 226), Enum.Material.Glass, 0,
			{ name = "OfficeLight", query = false, refl = 0.4 })
	end
	plantOffice(m, cx + 3.2, cz - 6)
	-- ROUND 3 waiting-area dressing: rug runner, wainscot, before/after
	-- photo frames, price board, water cooler, coffee kit, key hooks
	box(m, cx + 1, 0.3, cz - 14, 4.6, 0.1, 20, Color3.fromRGB(44, 84, 96), Enum.Material.Fabric, 0,
		{ name = "WaitingRug", query = false })
	for i = 0, 6 do
		box(m, cx + 1, 0.37, cz - 22 + i * 2.8, 3.6, 0.05, 0.5, Color3.fromRGB(206, 176, 120),
			Enum.Material.Fabric, 0, { name = "RugStripe", query = false })
	end
	for _, wx in ipairs({ cx - 1.95, cx + 3.95 }) do
		box(m, wx, 1.7, cz - 16, 0.14, 3.4, 25, Color3.fromRGB(120, 96, 72), Enum.Material.WoodPlanks, 0,
			{ name = "Wainscot", query = false })
		box(m, wx, 3.5, cz - 16, 0.18, 0.24, 25, C.woodDark, Enum.Material.Wood, 0,
			{ name = "WainscotRail", query = false })
	end
	for i, dz in ipairs({ -11, -15.5 }) do -- before (dirty) / after (gloss) frames
		box(m, cx - 1.92, 6.6, cz + dz, 0.16, 3.2, 4.0, C.woodDark, Enum.Material.Wood, 0,
			{ name = "PhotoFrame", query = false })
		box(m, cx - 1.82, 6.6, cz + dz, 0.1, 2.7, 3.5,
			i == 1 and Color3.fromRGB(122, 106, 88) or Color3.fromRGB(70, 140, 190),
			Enum.Material.SmoothPlastic, 0, { name = "PhotoPrint", query = false, refl = i == 2 and 0.5 or 0 })
		box(m, cx - 1.74, 6.25, cz + dz, 0.08, 0.9, 2.6,
			i == 1 and Color3.fromRGB(96, 84, 70) or Color3.fromRGB(196, 52, 48),
			Enum.Material.Metal, 0, { name = "PhotoCar", query = false, refl = i == 2 and 0.6 or 0.05 })
		for _, wz in ipairs({ -0.85, 0.85 }) do
			P(m, Vector3.new(0.1, 0.55, 0.55), CFrame.new(cx - 1.72, 5.72, cz + dz + wz) * CFrame.Angles(0, 0, math.rad(90)),
				C.black, Enum.Material.Rubber, { name = "PhotoWheel", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	sign(m, cx + 3.9, 7.4, cz - 19, 4.6, 3.4, -90, "WASH 480", "FULL DETAIL - TIP AT 95%", C.navy)
	P(m, Vector3.new(2.6, 1.5, 1.5), CFrame.new(cx + 3.1, 1.5, cz - 9) * CFrame.Angles(0, 0, math.rad(90)),
		C.trim, Enum.Material.SmoothPlastic, { name = "WaterCooler", shape = Enum.PartType.Cylinder, collide = true })
	P(m, Vector3.new(1.7, 1.25, 1.25), CFrame.new(cx + 3.1, 3.7, cz - 9) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(150, 200, 235), Enum.Material.Glass,
		{ name = "CoolerBottle", shape = Enum.PartType.Cylinder, transp = 0.35, query = false, refl = 0.4 })
	box(m, cx - 0.6, 5.15, cz - 20, 1.5, 0.9, 1.1, C.black, Enum.Material.Metal, 0,
		{ name = "CoffeeMachine", query = false })
	P(m, Vector3.new(0.55, 0.5, 0.5), CFrame.new(cx + 0.7, 4.98, cz - 20) * CFrame.Angles(0, 0, math.rad(90)),
		C.white, Enum.Material.SmoothPlastic, { name = "CoffeeCup", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 3 do -- key hooks with fobs by the counter
		box(m, cx + 3.92, 5.6, cz - 23 + i * 1.1, 0.14, 0.5, 0.32,
			({ C.red, C.teal, C.yellow, C.navy })[i + 1], Enum.Material.SmoothPlastic, 0,
			{ name = "KeyFob", query = false })
	end
	for _, dz in ipairs({ -10, -17, -24 }) do -- pendant shades over waiting area
		P(m, Vector3.new(1.6, 0.14, 0.14), CFrame.new(cx + 1, 9.0, cz + dz) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "PendantCord", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.15, 1.05, 1.15), CFrame.new(cx + 1, 8.3, cz + dz) * CFrame.Angles(math.rad(180), 0, 0),
			C.teal, Enum.Material.Metal, { name = "PendantShade", mesh = "cone", query = false, shadow = true })
		local bulb = P(m, Vector3.new(0.55, 0.55, 0.55), CFrame.new(cx + 1, 7.55, cz + dz),
			Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
			{ name = "PendantBulb", shape = Enum.PartType.Ball, query = false, noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 224, 178); pl.Brightness = 1.9; pl.Range = 30
		pl.Shadows = false; pl.Parent = bulb
	end
	-- WAVE 2 customer lounge depth (office corridor, centre lane kept
	-- clear for the spawn->office path audit): sofa bench + side table
	-- left wall, TV + magazine rack right wall, trophy shelf + goal
	-- plaques over/behind counter (goal ladder visible in-world)
	box(m, cx - 1.35, 1.35, cz - 12.5, 1.7, 0.55, 6.4, Color3.fromRGB(64, 92, 110),
		Enum.Material.Fabric, 0, { name = "LoungeSofa", collide = true, shadow = true })
	box(m, cx - 2.0, 2.6, cz - 12.5, 0.45, 2.6, 6.4, Color3.fromRGB(52, 76, 92),
		Enum.Material.Fabric, 0, { name = "LoungeSofaBack", shadow = true })
	for _, dz in ipairs({ -14.6, -12.5, -10.4 }) do
		box(m, cx - 1.3, 1.68, dz, 1.5, 0.16, 1.8, Color3.fromRGB(206, 176, 120),
			Enum.Material.Fabric, 0, { name = "SofaCushion", query = false })
	end
	P(m, Vector3.new(0.22, 1.7, 1.7), CFrame.new(cx - 1.2, 1.5, cz - 7.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "SideTableTop", shape = Enum.PartType.Cylinder, collide = true })
	P(m, Vector3.new(1.5, 0.22, 0.22), CFrame.new(cx - 1.2, 0.75, cz - 7.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "SideTableLeg", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 2 do -- magazines fanned on the side table
		box(m, cx - 1.2 + (i - 1) * 0.34, 1.68 + i * 0.05, cz - 7.6, 0.85, 0.05, 1.15,
			({ C.red, C.teal, C.yellow })[i + 1], Enum.Material.SmoothPlastic, (i - 1) * 18,
			{ name = "Magazine", query = false })
	end
	box(m, cx + 3.95, 6.9, cz - 12.5, 0.18, 3.4, 5.6, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "LoungeTV", query = false })
	box(m, cx + 3.84, 6.9, cz - 12.5, 0.08, 3.0, 5.1, Color3.fromRGB(70, 140, 190),
		Enum.Material.Glass, 0, { name = "LoungeTVScreen", query = false, refl = 0.55 })
	box(m, cx + 3.84, 6.25, cz - 13.6, 0.06, 1.1, 2.6, C.red, Enum.Material.Metal, 0,
		{ name = "TVCar", query = false, refl = 0.5 })
	sign(m, cx + 3.9, 4.35, cz - 12.5, 4.8, 1.1, -90, "NOW DETAILING", "bay cam - live shine", C.navy)
	for i = 0, 3 do -- magazine rack pockets under TV
		box(m, cx + 3.8, 2.2, cz - 15.2 + i * 1.8, 0.35, 1.7, 1.45,
			({ C.teal, C.yellow, C.red, C.navy })[i + 1], Enum.Material.SmoothPlastic, 0,
			{ name = "MagazineRack", query = false })
	end
	-- trophy shelf + cups over the counter, goal plaques on back wall
	box(m, cx + 1, 8.55, cz - 28.2, 5.6, 0.28, 1.1, C.woodDark, Enum.Material.Wood, 0,
		{ name = "TrophyShelf", query = false })
	for i = 0, 3 do
		local tx = cx - 0.9 + i * 1.3
		P(m, Vector3.new(0.85, 0.85, 0.85), CFrame.new(tx, 9.35, cz - 28.2),
			Color3.fromRGB(222, 186, 92), Enum.Material.Metal,
			{ name = "TrophyCup", mesh = "cone", query = false, refl = 0.6 })
		box(m, tx, 8.85, cz - 28.2, 0.55, 0.35, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "TrophyBase", query = false })
	end
	sign(m, cx + 1, 9.9, cz - 28.35, 5.8, 1.0, 180, "GOAL WALL", nil, C.navy)
	for i, g in ipairs(GOALS) do -- 7 plaques, two rows on left wall by counter
		local row = i <= 4 and 0 or 1
		local col = (i - 1) % 4
		sign(m, cx - 1.9, 7.9 - row * 1.75, cz - 19.4 - col * 2.15, 1.95, 1.35, 90,
			string.upper(string.sub(g.id, 1, 6)), "+" .. g.reward, Color3.fromRGB(52, 64, 80))
	end
	-- WAVE 2 bay tool walls: pegboard + hanging tools + labelled bins
	for b = 0, 2 do
		local bx = cx + 14 + b * 17
		box(m, bx, 5.9, cz - 2.35, 9.6, 5.6, 0.28, Color3.fromRGB(146, 108, 72),
			Enum.Material.WoodPlanks, 0, { name = "ToolPegboard", query = false, shadow = true })
		for px = -4, 4, 2 do for py = 0, 2 do
			box(m, bx + px, 4.2 + py * 1.7, cz - 2.16, 0.16, 0.16, 0.1, C.black,
				Enum.Material.Metal, 0, { name = "PegHole", query = false })
		end end
		-- hanging mitt / towel / brush / polisher silhouettes
		P(m, Vector3.new(1.15, 1.15, 1.15), CFrame.new(bx - 3.4, 6.6, cz - 2.0),
			Color3.fromRGB(120, 190, 220), Enum.Material.Fabric,
			{ name = "WallMitt", shape = Enum.PartType.Ball, query = false })
		box(m, bx - 1.4, 6.3, cz - 2.0, 1.25, 2.3, 0.22, C.yellow, Enum.Material.Fabric, 0,
			{ name = "WallTowel", query = false })
		box(m, bx + 0.7, 6.9, cz - 2.0, 0.34, 2.5, 0.34, C.woodDark, Enum.Material.Wood, 0,
			{ name = "WallBrushHandle", query = false })
		box(m, bx + 0.7, 5.45, cz - 2.0, 1.15, 0.65, 0.5, Color3.fromRGB(52, 52, 58),
			Enum.Material.Rubber, 0, { name = "WallBrushHead", query = false })
		P(m, Vector3.new(1.5, 0.4, 1.5), CFrame.new(bx + 2.9, 6.2, cz - 2.0) * CFrame.Angles(math.rad(90), 0, 0),
			Color3.fromRGB(246, 246, 242), Enum.Material.Fabric,
			{ name = "WallPolishPad", shape = Enum.PartType.Cylinder, query = false })
		box(m, bx + 2.9, 7.35, cz - 2.0, 0.8, 1.15, 0.7, C.teal, Enum.Material.SmoothPlastic, 0,
			{ name = "WallPolisher", query = false })
		for i, lbl in ipairs({ "MITTS", "TOWELS", "CLAY" }) do -- labelled bins under pegboard
			box(m, bx - 3.2 + (i - 1) * 3.2, 2.35, cz - 1.9, 2.7, 1.9, 1.5,
				({ C.teal, C.yellow, C.red })[i], Enum.Material.SmoothPlastic, 0,
				{ name = "ToolBin", collide = true, shadow = true })
			sign(m, bx - 3.2 + (i - 1) * 3.2, 2.5, cz - 1.08, 2.3, 0.85, 180, lbl, nil, C.navy)
		end
		-- coiled spare hose rings + step stool + creeper at bay side
		for ring = 0, 2 do
			P(m, Vector3.new(0.24, 2.3 - ring * 0.42, 2.3 - ring * 0.42),
				CFrame.new(bx + 6.35, 5.6, cz + 2.6) * CFrame.Angles(0, 0, math.rad(90)),
				C.black, Enum.Material.Rubber, { name = "HoseRing", shape = Enum.PartType.Cylinder, query = false })
		end
		box(m, bx - 6.2, 0.85, cz + 3.4, 2.2, 1.7, 1.7, Color3.fromRGB(90, 96, 104),
			Enum.Material.Metal, 0, { name = "StepStool", collide = true, shadow = true })
		box(m, bx + 5.9, 0.32, cz + 6.2, 1.9, 0.32, 4.6, C.red, Enum.Material.SmoothPlastic, 12,
			{ name = "Creeper", collide = true, shadow = true })
	end
	-- ROUND 3 bay interiors: wall cabinets, hose reels, wet sheen, carts
	for b = 0, 2 do
		local bx = cx + 14 + b * 17
		for _, sx in ipairs({ -6.4, 6.4 }) do
			box(m, bx + sx, 3.4, cz - 1.9, 2.2, 6.8, 1.1, Color3.fromRGB(52, 66, 80), Enum.Material.Metal, 0,
				{ name = "BayCabinet", collide = true, shadow = true })
			for dr = 0, 2 do
				box(m, bx + sx, 1.8 + dr * 2.1, cz - 1.3, 1.8, 0.16, 0.1, C.metal, Enum.Material.Metal, 0,
					{ name = "CabinetDrawer", query = false })
			end
		end
		P(m, Vector3.new(0.5, 2.6, 2.6), CFrame.new(bx - 6.4, 7.6, cz - 1.8) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(220, 120, 60), Enum.Material.Metal,
			{ name = "HoseReel", shape = Enum.PartType.Cylinder, query = false, shadow = true })
		P(m, Vector3.new(0.62, 1.9, 1.9), CFrame.new(bx - 6.4, 7.6, cz - 1.8) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Rubber, { name = "HoseCoil", shape = Enum.PartType.Cylinder, query = false })
		for i = 0, 3 do
			makeBottle(m, bx + 5.6 + i * 0.55, 6.95, cz - 1.9, BOTTLE_COLORS[(i + b) % 6 + 1], 0.9)
		end
		box(m, bx, 0.16, cz + 2.5, 9.5, 0.05, 8.5, Color3.fromRGB(96, 140, 170), Enum.Material.Glass, 0,
			{ name = "BayWetSheen", transp = 0.55, query = false, refl = 0.6 })
		for i = 0, 4 do
			P(m, Vector3.new(0.06, 1.1 + (i % 3) * 0.5, 0.8), CFrame.new(bx - 3.6 + i * 1.8, 0.2, cz + 5.2 - (i % 2) * 2.4) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(240, 248, 255), Enum.Material.Glass,
				{ name = "FoamPuddle", shape = Enum.PartType.Cylinder, transp = 0.3, query = false })
		end
	end
	-- Interior/entry readability pass: real bay lights (fixtures were
	-- emissive-only), entry bench/planters/posted OPEN sign, menu board
	-- inside the door, counter props. Centre lane stays clear.
	for b = 0, 2 do
		local bx2 = cx + 14 + b * 17
		local host = box(m, bx2, 10.6, cz + 1, 1.2, 0.4, 1.2,
			Color3.fromRGB(255, 240, 210), Enum.Material.Neon, 0,
			{ name = "BayLightHost", query = false, noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 232, 196); pl.Brightness = 2.0; pl.Range = 36
		pl.Shadows = false; pl.Parent = host
	end
	box(m, cx - 7.5, 1.15, cz + 1.5, 7.5, 0.5, 2.0, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "EntryBench", collide = true, shadow = true })
	box(m, cx - 7.5, 2.5, cz + 0.6, 7.5, 1.7, 0.35, C.woodDark, Enum.Material.Wood, 0,
		{ name = "EntryBenchBack", query = false })
	for _, sx in ipairs({ -5.5, 7.5 }) do
		box(m, cx + sx, 1.0, cz + 2.2, 3.6, 2.0, 2.0, Color3.fromRGB(150, 96, 54),
			Enum.Material.WoodPlanks, 0, { name = "EntryPlanter", collide = true })
		for i = -1, 1 do
			box(m, cx + sx + i * 1.1, 2.65, cz + 2.2, 1.5, 1.4, 1.5,
				Color3.fromRGB(70, 140, 70), Enum.Material.Grass, 0,
				{ shape = Enum.PartType.Ball, query = false, name = "EntryPlanterBush" })
		end
	end
	box(m, cx + 6.2, 2.6, cz + 4.6, 0.45, 5.2, 0.45, C.woodDark, Enum.Material.Wood, 0,
		{ name = "OpenSignPost", collide = true })
	sign(m, cx + 6.2, 5.9, cz + 4.6, 5.4, 2.0, 180, "OPEN", "office - lounge - keys",
		Color3.fromRGB(30, 110, 60))
	-- framed price/menu board just inside the office door (right wall)
	box(m, cx + 3.95, 6.2, cz - 6.5, 0.22, 4.6, 3.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "MenuFrame", query = false })
	sign(m, cx + 3.8, 6.2, cz - 6.5, 3.2, 4.2, 90, "MENU", "wash - wax - full detail\ntip at 95%",
		C.navy)
	-- counter props: brochure rack + plant + card reader (bare-counter fix)
	box(m, cx - 1.2, 5.3, cz - 20, 1.7, 1.2, 0.5, C.teal, Enum.Material.Metal, 0,
		{ name = "BrochureRack", query = false })
	for i = 0, 2 do
		box(m, cx - 1.7 + i * 0.5, 5.75, cz - 19.7, 0.4, 0.75, 0.1,
			({ C.red, C.yellow, Color3.fromRGB(120, 200, 240) })[i + 1],
			Enum.Material.SmoothPlastic, 0, { name = "Brochure", query = false })
	end
	plantOffice(m, cx + 2.6, cz - 17.5)
	-- Vibrant reference pass: striped parts stall + bunting + lantern.
	for _, px in ipairs({ cx - 26, cx - 16 }) do
		box(m, px, 4.4, cz + 7, 0.55, 8.8, 0.55, Color3.fromRGB(146, 96, 52),
			Enum.Material.Wood, 0, { collide = true, name = "StallPost" })
	end
	for i = 0, 5 do
		box(m, cx - 25.2 + i * 1.75, 9.3, cz + 7.6, 1.8, 0.32, 6.4,
			i % 2 == 0 and Color3.fromRGB(40, 140, 255) or Color3.fromRGB(250, 248, 240),
			Enum.Material.Fabric, 0, { rx = 14, name = "StallAwning", query = false, shadow = false })
	end
	box(m, cx - 21, 2.1, cz + 7, 10.5, 0.5, 4.6, Color3.fromRGB(196, 132, 72),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "StallCounter" })
	for i, cc2 in ipairs({ Color3.fromRGB(255, 92, 60), Color3.fromRGB(255, 196, 40),
		Color3.fromRGB(60, 220, 140), Color3.fromRGB(190, 110, 255) }) do
		box(m, cx - 24.5 + i * 2.3, 3.3, cz + 7, 1.7, 1.9, 1.7, cc2,
			Enum.Material.SmoothPlastic, i * 21, { name = "StallGoods", query = false })
	end
	for i = 0, 7 do
		box(m, cx - 13 + i * 3.4, 11.4 - math.sin(i / 7 * math.pi) * 1.1, cz + 2.5,
			1.6, 2.0, 0.14, ({ Color3.fromRGB(255, 80, 60), Color3.fromRGB(255, 190, 40),
			Color3.fromRGB(50, 200, 110), Color3.fromRGB(60, 160, 255) })[i % 4 + 1],
			Enum.Material.Fabric, 0, { mesh = "wedge", name = "Bunting", query = false, shadow = false })
	end
	box(m, cx - 13, 4.2, cz + 9, 0.5, 8.4, 0.5, Color3.fromRGB(70, 52, 36),
		Enum.Material.Wood, 0, { collide = true, name = "LanternPost" })
	box(m, cx - 13, 8.9, cz + 9, 1.5, 1.9, 1.5, Color3.fromRGB(255, 196, 80),
		Enum.Material.Neon, 0, { name = "LanternGlow", query = false, shadow = false, noJitter = true })
	-- Texture/models pass (procedural): concrete cracks/stains on apron,
	-- metal panel seams on bay piers + fascia, wood grain on bench,
	-- office floor plank lines, grass variation, cone shrubs.
	for i, cp in ipairs({ { -18, 10, 24 }, { 4, 14, -30 }, { 26, 9, 48 }, { 44, 13, -16 } }) do
		box(m, cx + cp[1], 0.22, cz + cp[2], 6.0, 0.05, 0.3,
			Color3.fromRGB(56, 58, 62), Enum.Material.Concrete, cp[3],
			{ name = "TexConcreteCrack", query = false, shadow = false })
		box(m, cx + cp[1] + 2.2, 0.22, cz + cp[2] + 1.4, 3.4, 0.05, 0.26,
			Color3.fromRGB(56, 58, 62), Enum.Material.Concrete, cp[3] + 60,
			{ name = "TexConcreteCrack", query = false, shadow = false })
		box(m, cx + cp[1] - 2.5, 0.2, cz + cp[2] - 2.0, 4.2, 0.04, 2.6,
			Color3.fromRGB(96, 100, 104), Enum.Material.Concrete, cp[3] + 12,
			{ name = "TexConcreteStain", query = false, shadow = false, transp = 0.35 })
	end
	for b = 0, 2 do -- bay pier metal panel seams
		local bx3 = cx + 14 + b * 17
		for _, sx in ipairs({ -6.4, 6.4 }) do
			for i = 0, 2 do
				box(m, bx3 + sx, 2.2 + i * 2.6, cz - 1.28, 2.0, 0.16, 0.1,
					Color3.fromRGB(34, 44, 56), Enum.Material.Metal, 0,
					{ name = "TexMetalSeam", query = false, shadow = false })
			end
		end
	end
	for i = -4, 4 do -- fascia metal panel seams
		box(m, cx + i * 10.5, 14.6, cz - 1.98, 0.24, 3.2, 0.1,
			Color3.fromRGB(30, 44, 60), Enum.Material.Metal, 0,
			{ name = "TexFasciaSeam", query = false, shadow = false })
	end
	for i = 0, 2 do -- bench wood grain
		box(m, cx - 7.5, 1.42, cz + 0.9 + i * 0.6, 7.3, 0.05, 0.2,
			Color3.fromRGB(96, 64, 38), Enum.Material.Wood, 0,
			{ name = "TexWoodGrain", query = false, shadow = false })
	end
	for i = 0, 7 do -- office floor plank lines down the corridor
		box(m, cx + 1, 0.27, cz - 6 - i * 2.8, 5.6, 0.05, 0.24,
			Color3.fromRGB(110, 92, 70), Enum.Material.Wood, 0,
			{ name = "TexFloorPlank", query = false, shadow = false })
	end
	for i, gp in ipairs({ { -16, 6 }, { 58, 8 }, { -30, 16 } }) do
		box(m, cx + gp[1], 0.16, cz + gp[2], 7.0, 0.1, 4.4,
			i % 2 == 0 and Color3.fromRGB(84, 128, 58) or Color3.fromRGB(104, 142, 66),
			Enum.Material.Grass, i * 31, { name = "TexGrassPatch", query = false, shadow = false })
	end
	for _, sx in ipairs({ -5.5, 7.5 }) do -- cone shrubs in entry planters
P(m, Vector3.new(2.1, 3.2, 2.1), CFrame.new(cx + sx, 4.4, cz + 2.2),
			Color3.fromRGB(52, 116, 58), Enum.Material.Grass,
			{ name = "ModelConeShrub", mesh = "cone", query = false })
	end
	makeCart(m, cx + 31, cz + 5.5, -18)
	makeBucket(m, cx + 47, cz + 5, C.foamBlue)
	return m
end

-- Round 5 driveable vehicle (pattern: Pressure Wash v9 truck).
-- Server-authoritative KINEMATIC arcade driving, deliberately not a
-- physics VehicleSeat: every world part here is anchored and the hub
-- is flat, so Heartbeat moves the anchored model on a capped-speed
-- bicycle model. No flipping, no falling through slabs, headless
-- verifiable (enter -> DriveInput -> displacement -> exit). Driver
-- HRP is anchored in the cab and re-seated every step; exit places
-- them beside the door. Collision is an overlap query against
-- collidable scenery (low pads/curbs pass under, cones knock through,
-- NPCs/players block). Bounds clamp the vehicle inside the hub.
-- Autopilot entries (customer arrival car) share the same stepper.
do
	local KNOCK_THROUGH = { ConeBase = true, ConeBody = true, ConeStripe = true }
	local WHEEL_NAMES = { Tire = true, Sidewall = true, Whitewall = true, BrakeDisc = true, RimBarrel = true, Spoke = true, Hub = true }
	local TIRE_NAME = "Tire"

	local function originCF(entry)
		return CFrame.new(entry.pos) * CFrame.Angles(0, entry.yaw, 0)
			* CFrame.Angles(entry.pitch or 0, 0, entry.roll or 0)
	end

	local function applyTransform(entry)
		local origin = originCF(entry)
		for _, rec in ipairs(entry.parts) do
			if rec.part.Parent then
				if rec.wheelCenter then
					local c = rec.wheelCenter
					rec.part.CFrame = origin * CFrame.new(c)
						* CFrame.Angles(0, rec.front and -(entry.steerVis or 0) or 0, 0)
						* CFrame.Angles(entry.spin or 0, 0, 0)
						* CFrame.new(-c) * rec.localCF
				elseif rec.beaconCenter then
					local c = rec.beaconCenter
					rec.part.CFrame = origin * CFrame.new(c)
						* CFrame.Angles(0, entry.beaconAngle or 0, 0)
						* CFrame.new(-c) * rec.localCF
				else
					rec.part.CFrame = origin * rec.localCF
				end
			end
		end
		local driver = entry.driver
		local root = driver and driver.Character
			and driver.Character:FindFirstChild("HumanoidRootPart")
		if root and entry.seat then
			-- character forward is HRP -Z; yaw + pi faces vehicle front (+Z local)
			root.CFrame = origin * CFrame.new(entry.seat)
				* CFrame.Angles(0, math.pi, 0)
		end
		local proot = entry.passenger and entry.passenger.Character
			and entry.passenger.Character:FindFirstChild("HumanoidRootPart")
		if proot and entry.passengerSeat then
			proot.CFrame = origin * CFrame.new(entry.passengerSeat)
				* CFrame.Angles(0, math.pi, 0)
		end
	end
	vehicle.applyTransform = applyTransform

	local function blockedAt(entry, pos, yaw, sizeOverride)
		local ok, parts = pcall(function()
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local excl = { entry.model }
			if entry.driver and entry.driver.Character then
				table.insert(excl, entry.driver.Character)
			end
			if entry.passenger and entry.passenger.Character then
				table.insert(excl, entry.passenger.Character)
			end
			params.FilterDescendantsInstances = excl
			pcall(function() params.RespectCanCollide = true end)
			local cf = CFrame.new(pos.X, entry.halfH or 3, pos.Z) * CFrame.Angles(0, yaw, 0)
			return Workspace:GetPartBoundsInBox(cf,
				sizeOverride or Vector3.new(entry.halfW * 2 - 0.4, (entry.halfH or 3) * 2, entry.halfL * 2 - 0.6),
				params)
		end)
		if not ok or type(parts) ~= "table" then return false end
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and not KNOCK_THROUGH[part.Name]
				and (part.Transparency or 0) < 0.55 then
				local top = part.Position.Y + part.Size.Y / 2
				local bottom = part.Position.Y - part.Size.Y / 2
				if top > 1.7 and bottom < (entry.halfH or 3) * 2 + 2 then
					if part.CanCollide then return true end
					local node, depth = part.Parent, 0
					while node and depth < 4 do
						local nm = node.Name or ""
						if nm == "NPC" or nm == "Person" or string.sub(nm, 1, 4) == "NPC_" or nm == "ShopTech" or nm == "BayRunner" or nm == "CounterStaff" or nm == "QueueCustomer" or nm == "LoungeCustomer" or nm == "SiteCustomer" or string.sub(nm, 1, 8) == "Customer" then
							return true -- never drive through people
						end
						node, depth = node.Parent, depth + 1
					end
				end
			end
		end
		return false
	end
	vehicle.blockedAt = blockedAt

	local function promptText(entry)
		if entry.prompt then
			entry.prompt.ActionText = "Parked display"
			entry.prompt.ObjectText = entry.label .. " - parked display"
		end
		if entry.passengerPrompt then
			entry.passengerPrompt.ActionText = "Parked display"
			entry.passengerPrompt.ObjectText = entry.label .. " - parked display"
		end
	end

	-- register(model, pos, yaw, opts): pos/yaw = model build origin.
	-- opts: label, shortLabel, bounds {x0,z0,x1,z1}, halfW, halfL,
	-- halfH, seat Vector3, promptAt Vector3, maxF, maxR, accel,
	-- driveable (default true), autopilot table, canEnter(player)->ok,msg
	function vehicle.register(model, pos, yaw, opts)
		opts = opts or {}
		-- Jan 1 (Bobby): vehicles are decorative parked only; the
		-- sole moving entry is the NPC customer-arrival autopilot,
		-- which no player can enter. Force it here so no call site
		-- can re-enable seats/prompts/player control.
		opts.driveable = false
		opts.promptAt, opts.passengerSeat, opts.passengerPromptAt = nil, nil, nil
		opts.canEnter, opts.seat = nil, nil
		local entry = {
			model = model, pos = Vector3.new(pos.X, 0, pos.Z), yaw = yaw,
			homePos = Vector3.new(pos.X, 0, pos.Z), homeYaw = yaw,
			speed = 0, steerVis = 0, spin = 0, pitch = 0, roll = 0,
			throttle = 0, steer = 0, brake = false, driver = nil,
			passenger = nil, passengerSeat = opts.passengerSeat,
			emptySince = tick(), lastDriveRemoteAt = {},
			bounds = opts.bounds, label = opts.label or "Vehicle",
			shortLabel = opts.shortLabel or "vehicle",
			halfW = opts.halfW or 3.4, halfL = opts.halfL or 7.5,
			halfH = opts.halfH or 3, seat = opts.seat,
			maxF = opts.maxF or 32, maxR = opts.maxR or 13,
			accel = opts.accel or 22, wheelR = opts.wheelR or 1.4,
			driveable = false, -- forced parked (see above)
			autopilot = opts.autopilot, canEnter = opts.canEnter,
			parts = {}, lastInputAt = 0, stateAcc = 0, blockedToastAt = 0,
			beaconAngle = 0,
		}
		local inv = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0)):Inverse()
		local tires = {}
		local raw = {}
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") then
				local localCF = inv * part.CFrame
				table.insert(raw, { part = part, localCF = localCF })
				if part.Name == TIRE_NAME then table.insert(tires, localCF.Position) end
			end
		end
		for _, rec in ipairs(raw) do
			if WHEEL_NAMES[rec.part.Name] and #tires > 0 then
				local best, bestD = tires[1], 1e18
				for _, c in ipairs(tires) do
					local d = (rec.localCF.Position - c).Magnitude
					if d < bestD then best, bestD = c, d end
				end
				rec.wheelCenter = best
				rec.front = best.Z > 0
			elseif rec.part.Name == "VehicleBeacon" then
				rec.beaconCenter = rec.localCF.Position
			end
			table.insert(entry.parts, rec)
		end
		do
			-- solid glossy glass on parked display vehicles (Bobby)
			for _, rec in ipairs(entry.parts) do
				local nm = rec.part.Name
				if nm == "CabGlass" or nm == "VanWindshield" or nm == "RearWindow"
						or nm == "CabinGlass" or nm == "Windshield" or nm == "RearGlass" then
					rec.part.Transparency = 0.16; rec.part.Reflectance = 0.55
				end
			end
		end
		if entry.driveable and opts.promptAt then
			local anchor = (function(model, pos, yaw, promptAt)
			local cy, sy = math.cos(yaw), math.sin(yaw)
			local wx = pos.X + promptAt.X * cy + promptAt.Z * sy
			local wz = pos.Z - promptAt.X * sy + promptAt.Z * cy
			return promptAnchor(model, wx, promptAt.Y, wz, "VehiclePromptAnchor")
		end)(model, pos, yaw, opts.promptAt)
			table.insert(entry.parts, { part = anchor,
				localCF = CFrame.new(opts.promptAt) })
			entry.anchor = anchor
			entry.prompt = (function(anchor, action, object, handler)
			local pr = Instance.new("ProximityPrompt")
			pr.ActionText = action
			pr.ObjectText = object
			pr.KeyboardKeyCode = Enum.KeyCode.E
			pr.HoldDuration = 0.6
			pr.MaxActivationDistance = 14
			pr.RequiresLineOfSight = false
			pr.ClickablePrompt = true
			pr.Parent = anchor
			local ok, ev = pcall(function() return pr.Triggered end)
			if ok and ev and ev.Connect then
				ev:Connect(function(player)
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					if hrp and (hrp.Position - anchor.Position).Magnitude <= 24 then handler(player)
					elseif toast then toast(player, "The runabout is a parked display.") end
				end)
			end
			return pr
		end)(anchor,
				"Parked display",
				entry.label .. " - parked display",
				function(player) vehicle.toggle(player, entry) end)
			pcall(function() model:SetAttribute("DriveableVehicle", false) end)
		end
		if entry.driveable and CONFIG.Vehicle.PassengerEnabled
				and opts.passengerSeat and opts.passengerPromptAt then
			local cy, sy = math.cos(yaw), math.sin(yaw)
			local pa = opts.passengerPromptAt
			local pAnchor = promptAnchor(model,
				pos.X + pa.X * cy + pa.Z * sy, pa.Y,
				pos.Z - pa.X * sy + pa.Z * cy, "VehiclePassengerPromptAnchor")
			table.insert(entry.parts, { part = pAnchor,
				localCF = CFrame.new(pa) })
			local pp = Instance.new("ProximityPrompt")
			pp.ActionText = "Parked display"
			pp.ObjectText = entry.label .. " - parked display"
			pp.KeyboardKeyCode = Enum.KeyCode.E
			pp.HoldDuration = 0.6
			pp.MaxActivationDistance = 14
			pp.RequiresLineOfSight = false
			pp.ClickablePrompt = true
			pp.Parent = pAnchor
			entry.passengerPrompt = pp
			local ok, ev = pcall(function() return pp.Triggered end)
			if ok and ev and ev.Connect then
				ev:Connect(function(player)
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					if hrp and (hrp.Position - pAnchor.Position).Magnitude <= 24 then
						vehicle.togglePassenger(player, entry)
					elseif toast then toast(player, "The runabout is a parked display.") end
				end)
			end
		end
		table.insert(vehicle.list, entry)
		if opts.hub then vehicle.hub = entry end
		return entry
	end

	function vehicle.enter(player, entry, isPassenger)
		do return false end -- Jan 1: decorative parked only, no seats/ride, NPC autopilot unenterable
		if entry.dead or not entry.model or not entry.model.Parent then
			return false
		end
		if vehicle.byPlayer[player] then
			if toast then toast(player, "You are already in the runabout - exit first (hold E / EXIT).") end
			return false
		end
		if isPassenger then
			if not CONFIG.Vehicle.PassengerEnabled or not entry.passengerSeat then
				if toast then toast(player, "Parked display - decoration only.") end
				return false
			end
			if entry.passenger then
				if toast then toast(player, entry.passenger.Name .. " is already riding shotgun.") end
				return false
			end
		elseif entry.driver then
			if toast then toast(player, entry.driver.Name .. " is driving that " .. entry.shortLabel
				.. " - ride shotgun at the other door.") end
			return false
		end
		if entry.canEnter then
			local ok, msg = entry.canEnter(player, entry)
			if not ok then if toast and msg then toast(player, msg) end return false end
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - entry.pos).Magnitude > entry.halfL + 9 then
			if toast then toast(player, "That vehicle is a parked display.") end
			return false
		end
		if math.abs(entry.speed) > 2 then
			if toast then toast(player, "Let it roll to a stop first.") end
			return false
		end
		if isPassenger then entry.passenger = player else entry.driver = player end
		vehicle.byPlayer[player] = entry -- guards block job/buy/tool/board
		entry.emptySince = nil
		if not isPassenger then
			entry.throttle, entry.steer, entry.brake = 0, 0, false
			entry.lastInputAt = tick()
		end
		pcall(function() hum:UnequipTools() end)
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			local conn = hum.Died:Connect(function()
				vehicle.exit(player, false, true)
			end)
			if isPassenger then entry.passengerDiedConn = conn else entry.diedConn = conn end
		end
		promptText(entry)
		applyTransform(entry)
		if toast then
			if isPassenger then
				toast(player, entry.driver
					and "Parked display - decoration only."
					or "Parked display - decoration only.")
			else
				toast(player, "Parked display - decoration only.")
			end
		end
		if broadcastState then broadcastState() end
		return true
	end

	function vehicle.exit(player, place, force)
		local entry = vehicle.byPlayer[player]
		if not entry then return false end
		local isPassenger = entry.passenger == player
		if entry.driver ~= player and not isPassenger then
			vehicle.byPlayer[player] = nil -- stale mapping self-heals
			return false
		end
		if not force and math.abs(entry.speed) > 6 then
			if toast then toast(player, "Brake to a stop first (S / Space), then exit.") end
			return false
		end
		vehicle.byPlayer[player] = nil
		if isPassenger then entry.passenger = nil else entry.driver = nil end
		if not entry.driver and not entry.passenger then
			entry.emptySince = tick() -- auto-return clock starts
		end
		if not isPassenger then
			entry.throttle, entry.steer, entry.brake = 0, 0, false
		end
		local conn = isPassenger and entry.passengerDiedConn or entry.diedConn
		if conn then pcall(function() conn:Disconnect() end) end
		if isPassenger then entry.passengerDiedConn = nil else entry.diedConn = nil end
		promptText(entry)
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
			local cy, sy = math.cos(entry.yaw), math.sin(entry.yaw)
			local seat = isPassenger and entry.passengerSeat or entry.seat
			local seatZ = seat and seat.Z or 0
			local side = (seat and seat.X >= 0) and 1 or -1
			for _, off in ipairs({
				{ side * (entry.halfW + 2.2), seatZ },
				{ -side * (entry.halfW + 2.2), seatZ },
				{ 0, -(entry.halfL + 2.5) }, { 0, entry.halfL + 2.5 } }) do
				local wx = entry.pos.X + off[1] * cy + off[2] * sy
				local wz = entry.pos.Z - off[1] * sy + off[2] * cy
				local b = entry.bounds
				local inBounds = not b or (wx > b[1] + 1.5 and wx < b[3] - 1.5
					and wz > b[2] + 1.5 and wz < b[4] - 1.5)
				if inBounds and not blockedAt(entry, Vector3.new(wx, 0, wz),
					entry.yaw, Vector3.new(2.4, 5, 2.4)) then
					root.CFrame = CFrame.new(wx, 3.2, wz)
						* CFrame.Angles(0, entry.yaw + math.pi, 0)
					pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
					pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
					break
				end
			end
		end
		applyTransform(entry)
		if vehicle.restoreSpeed then pcall(vehicle.restoreSpeed, player) end
		if broadcastState then broadcastState() end
		return true
	end

	function vehicle.toggle(player, entry)
		do return false end -- Jan 1: parked decoration only
		if entry.driver == player then
			vehicle.exit(player, true, false)
		elseif entry.passenger == player then
			if toast then toast(player, "Exit the passenger seat first (other door / EXIT SEAT).") end
		elseif entry.driver then
			if toast then toast(player, entry.driver.Name .. " is driving that " .. entry.shortLabel
				.. " - ride shotgun at the other door.") end
		else
			vehicle.enter(player, entry)
		end
	end

	function vehicle.togglePassenger(player, entry)
		do return false end -- Jan 1: parked decoration only
		if entry.passenger == player then
			vehicle.exit(player, true, false)
		elseif entry.driver == player then
			if toast then toast(player, "Exit the driver seat first (EXIT), then ride shotgun.") end
		else
			vehicle.enter(player, entry, true)
		end
	end

	function vehicle.unregister(entry)
		if not entry then return end
		if entry.passenger then vehicle.exit(entry.passenger, false, true) end
		if entry.driver then vehicle.exit(entry.driver, false, true) end
		entry.dead = true
		for i = #vehicle.list, 1, -1 do
			if vehicle.list[i] == entry then table.remove(vehicle.list, i) end
		end
		if vehicle.hub == entry then vehicle.hub = nil end
	end

	function vehicle.stateFor(player)
		local entry = vehicle.byPlayer[player] or vehicle.hub
		if entry then
			return { x = entry.pos.X, z = entry.pos.Z,
				driving = false, -- Jan 1: parked decoration only
				passenger = false,
				driverName = entry.driver and entry.driver.Name or nil,
				passengerName = entry.passenger and entry.passenger.Name or nil,
				speed = math.floor(math.abs(entry.speed) * 10 + 0.5) / 10,
				label = entry.label,
				arrival = vehicle.arrival and { x = vehicle.arrival.pos.X, z = vehicle.arrival.pos.Z,
					speed = math.floor(math.abs(vehicle.arrival.speed) * 10 + 0.5) / 10 } or nil }
		end
		return nil
	end

	local function autopilotInput(entry, dt)
		local ap = entry.autopilot
		if not ap then return end
		local now = tick()
		if ap.pauseUntil and now < ap.pauseUntil then
			entry.throttle, entry.steer, entry.brake = 0, 0, true
			return
		end
		local wp = ap.waypoints[ap.idx]
		if not wp then
			ap.idx = 1
			wp = ap.waypoints[1]
			-- loop restart: teleport home while off-stage (far edge)
			entry.pos = Vector3.new(ap.home[1], 0, ap.home[2])
			entry.yaw = ap.homeYaw or entry.yaw
			entry.speed = 0
			if ap.onLoop then pcall(ap.onLoop, entry) end
			applyTransform(entry)
		end
		local dx, dz = wp[1] - entry.pos.X, wp[2] - entry.pos.Z
		local dist = math.sqrt(dx * dx + dz * dz)
		if dist < (wp[4] or 6) then
			if wp[3] and wp[3] > 0 then ap.pauseUntil = now + wp[3] end
			if ap.onWaypoint then pcall(ap.onWaypoint, entry, ap.idx) end
			ap.idx += 1
			entry.throttle, entry.steer = 0, 0
			entry.brake = wp[3] ~= nil and wp[3] > 0
			return
		end
		local wantYaw = math.atan2(dx, dz)
		local diff = wantYaw - entry.yaw
		while diff > math.pi do diff -= math.pi * 2 end
		while diff < -math.pi do diff += math.pi * 2 end
		-- steer sign: yawDelta = -steer * ... in the stepper
		entry.steer = math.clamp(-diff * 1.6, -1, 1)
		local cruise = ap.cruise or 16
		local target = cruise
		if dist < 26 then target = math.max(4, cruise * dist / 26) end
		if math.abs(diff) > 1.1 then target = 3 end
		if entry.speed < target then
			entry.throttle = math.clamp((target - entry.speed) / 8, 0.15, 1)
			entry.brake = false
		elseif entry.speed > target + 2 then
			entry.throttle = 0
			entry.brake = true
		else
			entry.throttle = 0.12
			entry.brake = false
		end
	end

	local function step(entry, dt)
		if entry.dead then return end
		if entry.autopilot and not entry.driver then
			autopilotInput(entry, dt)
		elseif entry.driver then
			local char = entry.driver.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				vehicle.exit(entry.driver, false, true)
				return
			end
			if tick() - entry.lastInputAt > 0.7 then
				entry.throttle, entry.steer, entry.brake = 0, 0, false
			end
		else
			entry.throttle, entry.steer, entry.brake = 0, 0, false
		end
		local prevSpeed = entry.speed
		local BRAKE, DRAG = 52, 9
		if entry.brake then
			local dec = BRAKE * dt
			entry.speed = entry.speed > 0 and math.max(0, entry.speed - dec)
				or math.min(0, entry.speed + dec)
		elseif entry.throttle > 0 then
			local rate = entry.speed < 0 and BRAKE or entry.accel
			entry.speed = math.min(entry.maxF, entry.speed + rate * entry.throttle * dt)
		elseif entry.throttle < 0 then
			if entry.speed > 0.5 then
				entry.speed = math.max(0, entry.speed - BRAKE * -entry.throttle * dt)
			else
				entry.speed = math.max(-entry.maxR,
					entry.speed + entry.accel * 0.7 * entry.throttle * dt)
			end
		else
			local dec = DRAG * dt
			entry.speed = entry.speed > 0 and math.max(0, entry.speed - dec)
				or math.min(0, entry.speed + dec)
			if math.abs(entry.speed) < 0.15 then entry.speed = 0 end
		end
		local steerTarget = entry.steer * 0.52
		entry.steerVis += (steerTarget - entry.steerVis)
			* math.clamp(dt * 8, 0, 1)
		if entry.speed ~= 0 then
			local effSteer = entry.steerVis / 0.52
			local turnFactor = math.clamp(math.abs(entry.speed) / 9, 0, 1)
				* (1 - 0.42 * math.clamp(math.abs(entry.speed) / entry.maxF, 0, 1))
			local yawDelta = -effSteer * 0.95 * turnFactor
				* (entry.speed >= 0 and 1 or -1) * dt
			local candYaw = entry.yaw + yawDelta
			local fwd = Vector3.new(math.sin(candYaw), 0, math.cos(candYaw))
			local candPos = entry.pos + fwd * (entry.speed * dt)
			local b = entry.bounds
			if b then
				local hx = math.abs(math.sin(candYaw)) * entry.halfL
					+ math.abs(math.cos(candYaw)) * entry.halfW
				local hz = math.abs(math.cos(candYaw)) * entry.halfL
					+ math.abs(math.sin(candYaw)) * entry.halfW
				candPos = Vector3.new(
					math.clamp(candPos.X, b[1] + hx, b[3] - hx), 0,
					math.clamp(candPos.Z, b[2] + hz, b[4] - hz))
			end
			if not blockedAt(entry, entry.pos, entry.yaw)
				and blockedAt(entry, candPos, candYaw) then
				local fwdOld = Vector3.new(math.sin(entry.yaw), 0, math.cos(entry.yaw))
				local slidePos = entry.pos + fwdOld * (entry.speed * dt)
				if b then
					slidePos = Vector3.new(
						math.clamp(slidePos.X, b[1] + 4, b[3] - 4), 0,
						math.clamp(slidePos.Z, b[2] + 4, b[4] - 4))
				end
				if not blockedAt(entry, slidePos, entry.yaw) then
					candPos, candYaw = slidePos, entry.yaw
				elseif not blockedAt(entry, entry.pos, candYaw) then
					candPos = entry.pos
					entry.speed *= 0.55
				else
					candPos, candYaw = entry.pos, entry.yaw
					entry.speed = 0
					if entry.driver and toast
						and tick() - entry.blockedToastAt > 4 then
						entry.blockedToastAt = tick()
						toast(entry.driver, "Blocked - reverse (S) and steer clear.")
					end
				end
			end
			local moved = (candPos - entry.pos).Magnitude
				* (entry.speed >= 0 and 1 or -1)
			entry.pos, entry.yaw = candPos, candYaw
			entry.spin += moved / entry.wheelR
		end
		local accel = (entry.speed - prevSpeed) / math.max(dt, 0.001)
		local pitchT = math.clamp(-accel * 0.0009, -0.035, 0.035)
		local rollT = math.clamp((entry.steerVis / 0.52)
			* math.clamp(math.abs(entry.speed) / entry.maxF, 0, 1) * 0.045,
			-0.05, 0.05)
		local blend = math.clamp(dt * 6, 0, 1)
		entry.pitch += (pitchT - entry.pitch) * blend
		entry.roll += (rollT - entry.roll) * blend
		if entry.driver or (entry.autopilot and math.abs(entry.speed) > 0.5) then
			entry.beaconAngle += dt * 7
		end
		if entry.passenger then
			local pchar = entry.passenger.Character
			local proot = pchar and pchar:FindFirstChild("HumanoidRootPart")
			local phum = pchar and pchar:FindFirstChildOfClass("Humanoid")
			if not proot or not phum or phum.Health <= 0 then
				vehicle.exit(entry.passenger, false, true)
			end
		end
		applyTransform(entry)
		if entry.driver or entry.passenger then
			entry.stateAcc += dt
			if entry.stateAcc >= 0.5 then
				entry.stateAcc = 0
				if vehicle.sendState then
					if entry.driver then vehicle.sendState(entry.driver) end
					if entry.passenger then vehicle.sendState(entry.passenger) end
				end
			end
		end
	end

	RunService.Heartbeat:Connect(function(dt)
		dt = tonumber(dt) or 0.016
		if dt <= 0 then dt = 0.016 end
		if dt > 0.25 then dt = 0.25 end
		local steps = math.max(1, math.ceil(dt / 0.034))
		local sub = dt / steps
		local snapshot = {}
		for _, entry in ipairs(vehicle.list) do table.insert(snapshot, entry) end
		for _, entry in ipairs(snapshot) do
			if entry.autopilot then -- Jan 1: only the NPC arrival car moves; parked display never steps
				for _ = 1, steps do step(entry, sub) end
			end
			-- Round 6 auto-return: empty hub runabout left far from its
			-- bay teleports home after the idle window. Never with
			-- anyone aboard, never rolling, never the arrival car.
			if CONFIG.Vehicle.AutoReturnEnabled and entry == vehicle.hub
					and not entry.driver and not entry.passenger
					and not entry.autopilot and entry.speed == 0
					and entry.emptySince
					and tick() - entry.emptySince >= CONFIG.Vehicle.AutoReturnSeconds
					and (entry.pos - entry.homePos).Magnitude > CONFIG.Vehicle.AutoReturnMinDist then
				entry.pos = entry.homePos
				entry.yaw = entry.homeYaw
				entry.throttle, entry.steer, entry.brake = 0, 0, false
				entry.emptySince = tick()
				applyTransform(entry)
				if broadcastState then broadcastState() end
			end
		end
	end)

	R.DriveInput.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		do return end -- Jan 1: parked decoration only, drive input ignored (NPC autopilot unaffected)
		local entry = vehicle.byPlayer[player]
		if not entry then return end
		if action == "exit" then -- exit always allowed, spam gate or not
			vehicle.exit(player, true, false)
			return
		end
		local now2 = tick()
		if now2 - (entry.lastDriveRemoteAt[player] or 0) < 0.03 then return end
		entry.lastDriveRemoteAt[player] = now2
		if entry.passenger == player then return end -- shotgun has no pedals
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not throttle or throttle ~= throttle
			or throttle == math.huge or throttle == -math.huge then throttle = 0 end
		if not steer or steer ~= steer
			or steer == math.huge or steer == -math.huge then steer = 0 end
		entry.throttle = math.clamp(throttle, -1, 1)
		entry.steer = math.clamp(steer, -1, 1)
		entry.brake = brake == true
		entry.lastInputAt = tick()
	end)
end


local function buildHub()
	local hub = model(worldRoot, "Hub")
	hubModel = hub
	groundSlab(hub, 0, 0, 260, 220, -- hub-compact Jan1: was 520x420
		 C.grass, Enum.Material.Grass, "HubGround")
	mowStripes(hub, 0, 0, 260, 220, 0.03, 26) -- Round5 perf trim
	-- streets + sidewalks
	roadEW(hub, -130, 130, 18, 17)
	sidewalkEW(hub, -130, 130, 30.5)
	sidewalkEW(hub, -130, 130, 5.5)
	-- shop apron + parking
	box(hub, 0, 0.05, -16, 110, 0.14, 44, C.concrete, Enum.Material.Concrete, 0,
		{ name = "ShopApron", collide = true })
	speckle(hub, 0, -16, 108, 42, 0.14, 12, { C.concreteDark, Color3.fromRGB(196, 198, 200) },
		Enum.Material.Concrete, 4242, 0.3, 0.9)
	buildShop(hub, 0, -38) -- hub-compact: shop front z=-40, short walk from spawn
	-- spawn plaza south (no physical job board -- TAKE A JOB tab only)
	box(hub, 0, 0.08, 58, 92, 0.18, 46, Color3.fromRGB(196, 190, 178), Enum.Material.Concrete, 0,
		{ name = "Plaza", collide = true })
	for i = 0, 7 do
		box(hub, -40 + i * 11.5, 0.19, 58, 0.3, 0.05, 46, C.concreteDark, Enum.Material.Concrete, 0,
			{ name = "PlazaJoint", query = false })
	end
	-- WAVE5: cross joints + teal/navy inlay bands (spawn plaza was one
	-- flat beige expanse in the eye render)
	for i = 0, 3 do
		box(hub, 0, 0.19, 42 + i * 10.5, 92, 0.05, 0.3, C.concreteDark, Enum.Material.Concrete, 0,
			{ name = "Wave5PlazaJointCross", query = false })
	end
	for i, bz in ipairs({ 44, 72 }) do
		box(hub, 0, 0.2, bz, 88, 0.06, 1.6, i == 1 and C.teal or C.navy, Enum.Material.Concrete, 0,
			{ name = "Wave5PlazaInlay", query = false })
	end
	for i = 0, 7 do
		box(hub, -38 + i * 11, 0.21, 58, 3.2, 0.06, 3.2, i % 2 == 0 and C.teal or C.yellow,
			Enum.Material.Concrete, 45, { name = "Wave5PlazaDiamond", query = false })
	end
	-- hub props: cart, buckets, vacuum, cones, refill spigot, work van
	makeCart(hub, -34, -24, 24)
	makeBucket(hub, -30, -22, C.foamBlue)
	makeBucket(hub, 30, -24, Color3.fromRGB(220, 120, 60))
	makeVacuumUnit(hub, 40, -26, -30)
	makeCone(hub, -58, -12); makeCone(hub, 58, -12); makeCone(hub, 0, 38)
	makeSpigot(hub, 52, -30, nil)
	-- Jan 1 (Bobby): shop runabout is decoration only, no driving.
	-- Customer/job cars stay fixed; customer arrival car below keeps
	-- its NPC autopilot (driveable=false, no player control).
	local runabout = makeCar(hub, { type = "van", x = 62, z = -18, yaw = 90, color = C.white, name = "WorkVan", interior = true })
	do
		local base = CFrame.new(62, 0, -18) * CFrame.Angles(0, math.rad(90), 0)
		for _, sx in ipairs({ -1, 1 }) do
			LP(runabout, base, sx * 3.42, 5.55, -1.7, 0.12, 1.35, 9.2, C.teal, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "RunaboutLivery", query = false, noJitter = true })
			LP(runabout, base, sx * 3.44, 4.62, -1.7, 0.1, 0.34, 9.2, C.yellow, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "RunaboutStripe", query = false, noJitter = true })
			LP(runabout, base, sx * 3.43, 6.45, -1.7, 0.1, 0.28, 9.2, C.navy, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "RunaboutStripe", query = false, noJitter = true })
			LP(runabout, base, sx * 3.1, 1.35, -6.9, 1.5, 1.9, 0.24, Color3.fromRGB(32, 32, 36), Enum.Material.Rubber, 0, 0, 0, { name = "RunaboutMudflap", query = false })
			LP(runabout, base, sx * 3.1, 1.35, 3.4, 1.5, 1.8, 0.24, Color3.fromRGB(32, 32, 36), Enum.Material.Rubber, 0, 0, 0, { name = "RunaboutMudflap", query = false })
			LP(runabout, base, sx * 3.55, 2.35, 4.15, 0.75, 0.3, 3.0, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RunaboutStep", query = false })
		end
		for i = -2, 2 do LP(runabout, base, i * 1.05, 7.42, -1.5, 0.55, 0.28, 8.8, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RoofRackBar", query = false }) end
		for _, rz in ipairs({ -5.6, 2.6 }) do LP(runabout, base, 0, 7.42, rz, 5.6, 0.28, 0.55, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RoofRackRail", query = false }) end
		LP(runabout, base, 0, 7.85, 3.9, 2.4, 0.32, 1.3, C.black, Enum.Material.Metal, 0, 0, 0, { name = "BeaconBase", query = false })
		LP(runabout, base, 0, 8.35, 3.9, 1.55, 0.75, 0.55, Color3.fromRGB(240, 170, 50), Enum.Material.Neon, 0, 0, 0, { name = "VehicleBeacon", query = false, noJitter = true })
		-- rear doors: seams, windows, handles, ladder
		LP(runabout, base, 0, 4.65, -7.72, 0.18, 5.4, 0.16, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, 0, 0, 0, { name = "RearDoorSeam", query = false })
		for _, sx in ipairs({ -1.55, 1.55 }) do
			LP(runabout, base, sx, 6.05, -7.74, 2.35, 1.65, 0.14, C.glass, Enum.Material.Glass, 0, 0, 0, { name = "RearWindow", transp = 0.1, refl = 0.55, query = false })
			LP(runabout, base, sx * 0.32, 4.35, -7.78, 0.85, 0.2, 0.14, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RearHandle", query = false })
		end
		for i = 0, 4 do LP(runabout, base, 2.65, 2.2 + i * 1.05, -7.86, 1.25, 0.18, 0.16, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RearLadderRung", query = false }) end
		for _, sx in ipairs({ 2.05, 3.25 }) do LP(runabout, base, sx, 4.25, -7.86, 0.18, 5.2, 0.16, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RearLadderRail", query = false }) end
		-- hose reel + buckets visible on the side / roof rack load
		LP(runabout, base, -3.58, 3.35, -4.6, 0.35, 2.15, 2.15, Color3.fromRGB(36, 60, 90), Enum.Material.Rubber, 0, 0, 0, { name = "RunaboutHoseReel", shape = Enum.PartType.Cylinder, query = false })
		LP(runabout, base, -3.78, 3.35, -4.6, 0.22, 0.65, 0.65, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "RunaboutReelHub", shape = Enum.PartType.Cylinder, query = false })
		LP(runabout, base, -1.5, 7.95, -2.8, 2.5, 0.75, 3.6, Color3.fromRGB(190, 60, 55), Enum.Material.SmoothPlastic, 0, 0, 0, { name = "RoofCase", query = false })
		LP(runabout, base, 1.55, 7.9, -2.8, 2.2, 0.65, 3.2, C.teal, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "RoofCase", query = false })
		-- Round 6 detail wave A (cab read as two seat slabs behind glass;
		-- cargo bay empty): belts/armrests/mats/door cards/visors/dash
		-- dressing + cargo shelving with labeled bottles/towels + spare.
		for _, sx in ipairs({ -1.45, 1.45 }) do
			LP(runabout, base, sx - 0.45, 4.6, 3.05, 0.3, 2.5, 0.14,
				Color3.fromRGB(40, 42, 48), Enum.Material.Fabric, 0, 0, sx < 0 and 26 or -26,
				{ name = "Seatbelt", query = false })
			LP(runabout, base, sx + 0.62, 3.85, 3.75, 0.38, 0.45, 0.28,
				Color3.fromRGB(190, 70, 60), Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
			LP(runabout, base, sx + (sx < 0 and -1.05 or 1.05), 4.05, 3.8, 0.36, 0.36, 1.9,
				Color3.fromRGB(62, 70, 80), Enum.Material.Fabric, 0, 0, 0, { name = "Armrest", query = false })
			LP(runabout, base, sx, 3.18, 4.95, 1.85, 0.14, 1.6,
				Color3.fromRGB(46, 48, 52), Enum.Material.Rubber, 0, 0, 0, { name = "FloorMat", query = false })
			local dx = sx < 0 and -3.05 or 3.05
			LP(runabout, base, dx, 3.9, 4.1, 0.16, 2.1, 3.4,
				Color3.fromRGB(84, 92, 102), Enum.Material.Fabric, 0, 0, 0, { name = "DoorCard", query = false })
			LP(runabout, base, dx * 0.98, 3.25, 4.5, 0.22, 0.75, 2.2,
				Color3.fromRGB(66, 74, 84), Enum.Material.Fabric, 0, 0, 0, { query = false })
			LP(runabout, base, dx * 0.98, 3.75, 2.95, 0.2, 0.85, 0.85,
				Color3.fromRGB(36, 38, 42), Enum.Material.SmoothPlastic, 0, 0, 90,
				{ name = "DoorSpeaker", shape = Enum.PartType.Cylinder, query = false })
			LP(runabout, base, sx, 5.95, 5.55, 2.0, 0.14, 1.0,
				Color3.fromRGB(210, 204, 188), Enum.Material.Fabric, -24, 0, 0, { name = "SunVisor", query = false })
		end
		for i = -2, 2 do
			LP(runabout, base, i * 1.15, 4.72, 5.72, 0.85, 0.3, 0.16,
				Color3.fromRGB(36, 38, 42), Enum.Material.SmoothPlastic, 0, 0, 0, { name = "DashVent", query = false })
		end
		LP(runabout, base, 1.45, 4.95, 5.55, 1.5, 1.95, 0.12,
			Color3.fromRGB(238, 234, 222), Enum.Material.SmoothPlastic, -14, 0, 5,
			{ name = "RouteClipboard", query = false })
		for _, cx2 in ipairs({ -0.38, 0.38 }) do
			LP(runabout, base, cx2, 4.18, 4.35, 0.7, 0.28, 0.7,
				Color3.fromRGB(36, 38, 42), Enum.Material.SmoothPlastic, 0, 0, 90,
				{ name = "Cupholder", shape = Enum.PartType.Cylinder, query = false })
		end
		LP(runabout, base, 0, 5.85, 5.78, 2.3, 0.8, 0.18,
			Color3.fromRGB(120, 150, 165), Enum.Material.Glass, 0, 0, 0,
			{ name = "RearviewMirror", refl = 0.55, query = false })
		-- cargo shelving both walls: uprights, shelves, bottles, towels
		for _, sx in ipairs({ -2.75, 2.75 }) do
			for _, sz in ipairs({ -6.4, -3.4, -0.4 }) do
				LP(runabout, base, sx, 4.1, sz, 0.24, 4.6, 0.24, C.metal, Enum.Material.Metal, 0, 0, 0, { query = false })
			end
			for _, sy in ipairs({ 2.6, 4.2, 5.8 }) do
				LP(runabout, base, sx, sy, -3.4, 1.05, 0.22, 6.6, Color3.fromRGB(96, 104, 112), Enum.Material.Metal, 0, 0, 0, { name = "CargoShelf", query = false })
			end
			for i = 0, 5 do
				LP(runabout, base, sx, 3.35, -6.0 + i * 1.05, 0.62, 1.25, 0.62,
					({ C.teal, Color3.fromRGB(240, 180, 60), Color3.fromRGB(220, 90, 120),
						Color3.fromRGB(90, 170, 90), Color3.fromRGB(90, 130, 220), C.white })[i + 1],
					Enum.Material.SmoothPlastic, 0, 0, 0, { name = "CargoBottle", shape = Enum.PartType.Cylinder, query = false })
				LP(runabout, base, sx, 4.12, -6.0 + i * 1.05, 0.34, 0.32, 0.34,
					Color3.fromRGB(36, 38, 42), Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
			end
			for i = 0, 2 do
				LP(runabout, base, sx, 4.75 + i * 0.52, -5.2, 0.95, 0.46, 2.3,
					({ C.white, Color3.fromRGB(170, 210, 230), Color3.fromRGB(240, 220, 170) })[i + 1],
					Enum.Material.Fabric, 0, 0, 0, { name = "TowelStack", query = false })
			end
		end
		LP(runabout, base, 0, 3.4, -6.55, 0.85, 3.1, 3.1, Color3.fromRGB(32, 32, 36),
			Enum.Material.Rubber, 0, 0, 90, { name = "SpareWheel", shape = Enum.PartType.Cylinder, query = false })
		LP(runabout, base, 0, 3.4, -6.05, 0.5, 1.7, 1.7, C.metal,
			Enum.Material.Metal, 0, 0, 90, { shape = Enum.PartType.Cylinder, query = false })
		-- livery swoosh segments over the flat side stripes
		for _, sx in ipairs({ -3.46, 3.46 }) do
			for i = 0, 4 do
				LP(runabout, base, sx, 3.55 + i * 0.3, 1.8 - i * 1.9, 0.12, 0.6, 2.15,
					i % 2 == 0 and Color3.fromRGB(240, 196, 80) or C.teal,
					Enum.Material.SmoothPlastic, -8, 0, 0, { name = "LiverySwoosh", query = false, noJitter = true })
			end
		end
	end
	vehicle.register(runabout, Vector3.new(62, 0, -18), math.rad(90), {
		driveable = false, -- Jan 1: parked display, no drive/ride prompts
		-- Crew D: register pos was stale pre-compact (128,-34) while the
		-- van is built at (62,-18); state/auto-return pointed at empty
		-- east edge. Bounds now the compact hub (260x220).
		hub = true, label = "Apex shop runabout", shortLabel = "runabout",
		bounds = { -124, -104, 124, 104 }, halfW = 3.4, halfL = 7.7, halfH = 4.1,
		seat = Vector3.new(-1.45, 4.85, 3.75), promptAt = Vector3.new(-4.7, 3.6, 4.2),
		passengerSeat = Vector3.new(1.45, 4.85, 3.75),
		passengerPromptAt = Vector3.new(4.7, 3.6, 4.2),
		maxF = 34, maxR = 13, accel = 24, wheelR = 1.42,
	})
	-- runabout bay paint + post sign (old floating sign would hang in
	-- the air once the van drives away)
	for _, e in ipairs({ { 62, -25.5, 21, 0.55 }, { 62, -10.5, 21, 0.55 },
		{ 51.5, -18, 0.55, 15 }, { 72.5, -18, 0.55, 15 } }) do -- Crew D: was orphaned at pre-compact (128,-34)
		box(hub, e[1], 0.16, e[2], e[3], 0.06, e[4], C.yellow, Enum.Material.SmoothPlastic, 0,
			{ name = "RunaboutBayLine", query = false, noJitter = true })
	end
	for _, px in ipairs({ 53, 71 }) do -- Crew D: under the (62,-7) sign, was (119/137,-23)
		box(hub, px, 2.6, -7, 0.55, 5.2, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "RunaboutSignPost", collide = true, shadow = true })
	end
	sign(hub, 62, 6.1, -7, 20, 2.6, 180, "APEX MOBILE DETAILING", "shop runabout - parked display", C.navy)
	-- Round 5 animated customer arrival/departure (ambient, not a job
	-- car): drives the road, turns into the customer bay, pauses with
	-- the driver inside, leaves east, loops with a new colour.
	-- Bay/lane at x=78, EAST of the parked runabout (62,-18): the old
	-- x=64 lane drove straight through the van and wedged on its body.
	for _, e in ipairs({ { 78, -46.5, 13.5, 0.55 }, { 78, -21.5, 13.5, 0.55 },
		{ 71.3, -34, 0.55, 25 }, { 84.7, -34, 0.55, 25 } }) do
		box(hub, e[1], 0.16, e[2], e[3], 0.06, e[4], C.teal, Enum.Material.SmoothPlastic, 0,
			{ name = "ArrivalBayLine", query = false, noJitter = true })
	end
	for i = 0, 2 do
		box(hub, 78, 0.17, -14 - i * 4.2, 1.0, 0.06, 3.0, C.teal, Enum.Material.SmoothPlastic, 0,
			{ name = "ArrivalArrow", query = false, noJitter = true })
		box(hub, 78, 0.18, -16.2 - i * 4.2, 2.2, 0.06, 2.2, C.teal, Enum.Material.SmoothPlastic, 45,
			{ name = "ArrivalArrowHead", query = false, noJitter = true })
	end
	for _, px in ipairs({ 72, 84 }) do
		box(hub, px, 2.6, -20, 0.55, 5.2, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "ArrivalSignPost", collide = true, shadow = true })
	end
	sign(hub, 78, 6.1, -20, 15, 2.6, 180, "CUSTOMER ARRIVAL", "drop-off + pick-up", Color3.fromRGB(28, 84, 60))
	local arrivalCar = makeCar(hub, { type = "sedan", x = -118, z = 18, yaw = 90, -- Crew D compact hub
		color = Color3.fromRGB(196, 52, 48), name = "ArrivalCustomerCar", interior = true })
	do
		local base = CFrame.new(-118, 0, 18) * CFrame.Angles(0, math.rad(90), 0)
		local shirt, skin, hair = Color3.fromRGB(90, 130, 190), Color3.fromRGB(232, 190, 160), Color3.fromRGB(44, 34, 28)
		LP(arrivalCar, base, -1.45, 3.55, 0.55, 1.55, 1.9, 0.85, shirt, Enum.Material.Fabric, 0, 0, 0, { name = "ArrivalDriverTorso", query = false })
		LP(arrivalCar, base, -1.45, 4.85, 0.55, 1.0, 1.1, 0.95, skin, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "ArrivalDriverHead", query = false })
		LP(arrivalCar, base, -1.45, 5.42, 0.48, 1.08, 0.42, 1.0, hair, Enum.Material.Fabric, 0, 0, 0, { name = "ArrivalDriverHair", query = false })
		for _, sx in ipairs({ -0.62, 0.62 }) do
			LP(arrivalCar, base, -1.45 + sx, 3.85, 1.05, 0.42, 0.42, 1.45, shirt, Enum.Material.Fabric, -18, 0, 0, { name = "ArrivalDriverArm", query = false })
			LP(arrivalCar, base, -1.45 + sx * 0.72, 2.55, 1.15, 0.55, 0.55, 1.9, Color3.fromRGB(60, 62, 70), Enum.Material.Fabric, 0, 0, 0, { name = "ArrivalDriverLeg", query = false })
		end
	end
	local arrivalPalette = { Color3.fromRGB(196, 52, 48), Color3.fromRGB(52, 96, 190),
		Color3.fromRGB(64, 150, 120), Color3.fromRGB(240, 200, 70), Color3.fromRGB(150, 90, 180),
		Color3.fromRGB(240, 240, 238) }
	local arrivalIdx = 1
	vehicle.arrival = vehicle.register(arrivalCar, Vector3.new(-118, 0, 18), math.rad(90), {
		label = "Customer arrival car", shortLabel = "customer car", driveable = false,
		-- Crew D: route was pre-compact (home -240, exit 245) -- the car
		-- drove off the 260-wide hub slab over void. Now: west road edge
		-- -> customer bay pause -> east road edge -> loop teleport home.
		bounds = { -124, -104, 124, 104 }, halfW = 3.1, halfL = 7.0, halfH = 2.6,
		maxF = 16, maxR = 8, accel = 13, wheelR = 1.28,
		autopilot = { idx = 1, cruise = 13, home = { -118, 18 }, homeYaw = math.rad(90),
			-- Lane x=78 clears the parked van (east edge ~70) and runs
			-- between the arrival sign posts (72/84, z=-20).
			waypoints = {
				{ -40, 18 }, { 20, 18 }, { 48, 16 }, { 64, 8 }, { 78, -6 },
				{ 78, -34, 14, 3 },
				{ 78, -52 }, { 92, -60 }, { 104, -44 }, { 108, -16 },
				{ 118, 18 },
			},
			onLoop = function(entry)
				arrivalIdx = arrivalIdx % #arrivalPalette + 1
				local col = arrivalPalette[arrivalIdx]
				local dark = Color3.new(col.R * 0.72, col.G * 0.72, col.B * 0.72)
				for _, rec in ipairs(entry.parts) do
					local nm = rec.part.Name
					if nm == "Body" or nm == "Roof" or nm == "Hood" or nm == "Trunk" or nm == "FenderHump" then
						rec.part.Color = col
					elseif nm == "Shoulder" or nm == "Mirror" or nm == "BumperF" or nm == "BumperR" then
						rec.part.Color = dark
					end
				end
			end,
		},
	})
	-- hub cast
	makePerson(hub, -20, -24, 90, C.teal, Color3.fromRGB(52, 56, 66),
		Color3.fromRGB(232, 190, 160), Color3.fromRGB(60, 42, 30), "ShopTech",
		{ role = "staff", apron = true, cap = C.teal, walk = { { -20, -24 }, { 24, -24 } }, speed = 2.6,
			line = "Foam first. The shop runabout is parked by the east bay.", celebrateLine = "That's the shine!" })
	makePerson(hub, 30, 46, 90, Color3.fromRGB(220, 170, 60), Color3.fromRGB(70, 74, 84),
		Color3.fromRGB(198, 150, 118), Color3.fromRGB(30, 26, 24), "Customer",
		{ role = "customer", walk = { { 30, 46 }, { 48, 46 }, { 48, 72 }, { 30, 72 } }, speed = 1.9,
			line = "My coupe better sparkle.", celebrateLine = "Worth every coin!" })
	makePerson(hub, 56, 50, 90, Color3.fromRGB(190, 80, 90), Color3.fromRGB(240, 240, 238),
		Color3.fromRGB(240, 204, 176), Color3.fromRGB(120, 84, 50), "Customer2",
		{ role = "customer", walk = { { 56, 50 }, { 76, 50 }, { 76, 74 }, { 56, 74 } }, speed = 1.7,
			line = "95% gets a tip, right?", celebrateLine = "Tip earned!" })
	-- WAVE 2 staff routines + lounge/queue cast (cap still MaxAnimatedNpcs)
	makePerson(hub, 14, -22, 0, C.teal, Color3.fromRGB(52, 56, 66),
		Color3.fromRGB(150, 104, 72), Color3.fromRGB(24, 22, 24), "BayRunner",
		{ role = "staff", apron = true, walk = { { 14, -22 }, { 48, -22 }, { 48, -30 }, { 14, -30 } },
			speed = 3.1, line = "Bay 2 needs towels! Crew up for big jobs!", celebrateLine = "Bays are humming!" })
	makePerson(hub, 1, -55.5, 180, Color3.fromRGB(240, 236, 226), Color3.fromRGB(70, 74, 84),
		Color3.fromRGB(238, 196, 160), Color3.fromRGB(150, 108, 62), "CounterStaff",
		{ role = "wipe", apron = true, line = "Keys here when you're done.",
			celebrateLine = "Another happy driver!" })
	makePerson(hub, 2.6, -52, 0, Color3.fromRGB(120, 84, 140), Color3.fromRGB(58, 60, 72),
		Color3.fromRGB(206, 156, 116), Color3.fromRGB(52, 38, 28), "QueueCustomer",
		{ role = "queue", line = "How long for a full detail?",
			celebrateLine = "That was fast!" })
	makePerson(hub, -14, -24, 0, Color3.fromRGB(88, 128, 84), Color3.fromRGB(84, 68, 54),
		Color3.fromRGB(104, 70, 48), Color3.fromRGB(190, 190, 186), "LoungeCustomer",
		{ role = "lounge", line = "Bay cam is my favourite show.",
			celebrateLine = "Look at that gloss!" })
	-- paved paths: plaza -> road crossing -> shop apron, with crosswalk
	box(hub, 0, 0.07, 44, 13, 0.14, 30, Color3.fromRGB(196, 190, 178), Enum.Material.Concrete, 0,
		{ name = "PlazaPath", collide = true })
	for i = 0, 5 do
		box(hub, -5 + i * 2.1, 0.12, 18, 1.25, 0.06, 15, Color3.fromRGB(236, 236, 230),
			Enum.Material.SmoothPlastic, 0, { name = "CrosswalkStripe", query = false })
	end
	box(hub, 0, 0.07, -4, 13, 0.14, 14, Color3.fromRGB(196, 190, 178), Enum.Material.Concrete, 0,
		{ name = "ShopPath", collide = true })
	for _, px in ipairs({ -13, 13 }) do
		box(hub, px, 1.05, 40, 7.5, 2.1, 2.6, Color3.fromRGB(120, 84, 62), Enum.Material.Brick, 0,
			{ name = "Planter", collide = true, shadow = true })
		makeBush(hub, px - 2, 40, 0.95); makeBush(hub, px + 2, 40, 0.85)
	end
	-- perimeter hedge so the hub reads as a place, not a slab
	hedgeRun(hub, -129, -109, 129, -109, 4.2)
	hedgeRun(hub, -129, 109, 129, 109, 4.2)
	hedgeRun(hub, -129, -109, -129, 109, 4.2)
	hedgeRun(hub, 129, -109, 129, 109, 4.2)
	-- WAVE 3 spawn-eye find: sign was a huge dark slab 6 studs ahead-left
	-- of spawn blocking the shop view; smaller, further, framed + lit
	sign(hub, -15, 5.4, 50, 11, 2.2, 180, "APEX DETAILING", "TAKE A JOB (top-right) to start", C.navy)
	box(hub, -19.5, 2.1, 50, 0.5, 4.2, 0.5, C.woodDark, Enum.Material.Wood, 0, { name = "SpawnSignPost", collide = true })
	box(hub, -10.5, 2.1, 50, 0.5, 4.2, 0.5, C.woodDark, Enum.Material.Wood, 0, { name = "SpawnSignPost", collide = true })
	for _, lx in ipairs({ -19.5, -10.5 }) do
		P(hub, Vector3.new(0.55, 0.55, 0.55), CFrame.new(lx, 4.6, 50.6),
			Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
			{ name = "SpawnSignLantern", shape = Enum.PartType.Ball, query = false, noJitter = true })
	end
	-- foreground pavement banding so spawn plaza is not one flat slab
	for i = 0, 3 do
		box(hub, -2, 0.18, 42 + i * 5, 64, 0.06, 0.7, Color3.fromRGB(150, 140, 124),
			Enum.Material.Marble, 0, { name = "PlazaBand", query = false })
	end
	-- ROUND 2 detail: plaza medallion rings + carpet bollard lights
	for i, ring in ipairs({ { 15, Color3.fromRGB(150, 140, 124) }, { 11.5, Color3.fromRGB(28, 84, 60) },
		{ 8, Color3.fromRGB(196, 190, 178) }, { 4.5, Color3.fromRGB(240, 196, 80) } }) do
		P(hub, Vector3.new(0.09 + i * 0.012, ring[1], ring[1]),
			CFrame.new(-22, 0.2 + i * 0.012, 58) * CFrame.Angles(0, 0, math.rad(90)),
			ring[2], Enum.Material.Marble, { name = "PlazaMedallion", shape = Enum.PartType.Cylinder, query = false })
	end
	for _, bx in ipairs({ -2, 4, 10, 16 }) do
		for _, bz in ipairs({ 56.2, 63.8 }) do
			P(hub, Vector3.new(1.7, 0.42, 0.42), CFrame.new(bx, 0.85, bz) * CFrame.Angles(0, 0, math.rad(90)),
				C.navy, Enum.Material.Metal, { name = "Bollard", shape = Enum.PartType.Cylinder, query = false })
			P(hub, Vector3.new(0.5, 0.5, 0.5), CFrame.new(bx, 1.85, bz),
				Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
				{ name = "BollardLight", shape = Enum.PartType.Ball, query = false, noJitter = true })
		end
	end
	-- ROUND 2b: plaza inlay lines + south planter row (breaks the slab)
	for _, ix in ipairs({ -34, -18, -6, 6, 34 }) do
		box(hub, ix, 0.2, 58, 0.55, 0.06, 44, Color3.fromRGB(150, 140, 124),
			Enum.Material.Marble, 0, { name = "PlazaInlay", query = false })
	end
	for _, px in ipairs({ -36, -20, 38 }) do
		box(hub, px, 1.0, 78, 11, 2.0, 3.0, Color3.fromRGB(120, 84, 62),
			Enum.Material.Brick, 0, { name = "PlazaPlanter", collide = true, shadow = true })
		makeBush(hub, px - 3, 78, 1.0); makeBush(hub, px + 3, 78, 0.9)
	end
	-- plaza planters (board canopy/bench removed Jan 1, space reclaimed)
	for _, px in ipairs({ 4, 36 }) do
		box(hub, px, 1.0, 56, 6, 2.0, 2.6, Color3.fromRGB(120, 84, 62), Enum.Material.Brick, 0,
			{ name = "PlazaPlanter", collide = true, shadow = true })
		makeBush(hub, px - 1.4, 56, 0.95); makeBush(hub, px + 1.4, 56, 0.85)
	end
	-- Round 5 detail iter 1 (hub eye: planters read as brown slabs with
	-- bush balls): brick courses, pale rim, soil and flower dots on the
	-- spawn/plaza planters. No new lights; LOD-sized trim.
	for _, pl in ipairs({ { -13, 40, 7.5, 2.6 }, { 13, 40, 7.5, 2.6 },
		{ -36, 78, 11, 3.0 }, { -20, 78, 11, 3.0 }, { 38, 78, 11, 3.0 },
		{ 4, 56, 6, 2.6 }, { 36, 56, 6, 2.6 } }) do
		box(hub, pl[1], 2.08, pl[2], pl[3] + 0.45, 0.34, pl[4] + 0.45,
			Color3.fromRGB(206, 188, 164), Enum.Material.Brick, 0, { name = "PlanterRim", query = false })
		box(hub, pl[1], 2.22, pl[2], pl[3] - 0.5, 0.22, pl[4] - 0.5,
			Color3.fromRGB(74, 54, 38), Enum.Material.Ground, 0, { name = "PlanterSoil", query = false })
		for r = 0, 2 do
			box(hub, pl[1], 0.42 + r * 0.58, pl[2], pl[3] + 0.08, 0.2, pl[4] + 0.08,
				Color3.fromRGB(96, 62, 46), Enum.Material.Brick, 0, { name = "PlanterCourse", query = false })
		end
		for i = -2, 2 do
			P(hub, Vector3.new(0.42, 0.42, 0.42),
				CFrame.new(pl[1] + i * (pl[3] / 5.2), 2.62, pl[2] + (i % 2 == 0 and 0.45 or -0.45)),
				({ Color3.fromRGB(240, 150, 170), Color3.fromRGB(255, 220, 110), Color3.fromRGB(240, 240, 238) })[math.abs(i) % 3 + 1],
				Enum.Material.SmoothPlastic, { name = "Flower", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- Round 6 detail wave B (spawn foreground / progression invisible
	-- in-world / verb not shown): contracts + prestige board east of
	-- the plaza, foam-cannon demo stand west of spawn, safety
	-- dressing by the shop, seasonal Car Show Season arch (flag-gated).
	sign(hub, 48, 7.6, 64, 19, 3.4, 180, "DAILY + WEEKLY CONTRACTS",
		"finish cars - bonus coins", Color3.fromRGB(150, 110, 40))
	sign(hub, 48, 4.2, 64, 17, 2.6, 180, "PRESTIGE at Lv 15",
		"+2% pay forever", C.navy)
	for _, px in ipairs({ 40, 56 }) do
		box(hub, px, 3.4, 64, 0.55, 6.8, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "ContractsPost", collide = true, shadow = true })
	end
	do -- foam demo stand: pedestal, cannon, foam blob, demo panel
		box(hub, -34, 1.3, 68, 4.4, 2.6, 4.4, Color3.fromRGB(150, 154, 158),
			Enum.Material.Concrete, 0, { name = "DemoPedestal", collide = true, shadow = true })
		box(hub, -34, 2.85, 68, 4.9, 0.5, 4.9, C.teal, Enum.Material.Metal, 0, { name = "DemoPedestalCap" })
		box(hub, -34, 3.22, 68, 3.4, 0.18, 3.4, Color3.fromRGB(240, 196, 80),
			Enum.Material.SmoothPlastic, 0, { name = "DemoRing", query = false })
		box(hub, -35.6, 4.6, 66.4, 0.55, 3.4, 0.55, C.metal, Enum.Material.Metal, 0,
			{ name = "DemoCannonStand", collide = true })
		box(hub, -34.9, 6.5, 67.1, 1.5, 0.9, 2.6, Color3.fromRGB(240, 180, 60),
			Enum.Material.Metal, 35, { name = "DemoFoamCannon" })
		P(hub, Vector3.new(1.15, 1.15, 2.2), CFrame.new(-33.9, 6.3, 68.2) * CFrame.Angles(math.rad(65), 0, 0),
			C.metal, Enum.Material.Metal, { name = "DemoNozzle", shape = Enum.PartType.Cylinder, query = false })
		for i = 0, 6 do
			P(hub, Vector3.new(1.1 - i * 0.09, 1.1 - i * 0.09, 1.1 - i * 0.09),
				CFrame.new(-33.6 + i * 0.32, 6.05 - i * 0.34, 68.7 + i * 0.3),
				Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic,
				{ name = "DemoFoamBlob", shape = Enum.PartType.Ball, query = false })
		end
		box(hub, -31.8, 4.4, 70.2, 0.5, 3.6, 4.6, Color3.fromRGB(52, 96, 190),
			Enum.Material.Metal, 35, { name = "DemoPanel", collide = true, shadow = true })
		for i = 0, 4 do
			P(hub, Vector3.new(0.8, 0.8, 0.8),
				CFrame.new(-32.15 + (i % 2) * 0.5, 3.6 + i * 0.55, 69.2 + i * 0.42),
				Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic,
				{ name = "DemoPanelFoam", shape = Enum.PartType.Ball, query = false })
		end
		sign(hub, -34, 9.6, 64.6, 15, 2.4, 180, "FOAM - MITT - RINSE - DRY",
			"aim with Left Mouse", C.navy)
	end
	do -- shop safety dressing
		box(hub, 10, 4.4, -52, 3.0, 2.3, 1.0, Color3.fromRGB(238, 238, 234),
			Enum.Material.Metal, 0, { name = "FirstAidBox", collide = true })
		box(hub, 10, 4.4, -51.45, 1.6, 0.5, 0.2, Color3.fromRGB(190, 60, 55),
			Enum.Material.SmoothPlastic, 0, { query = false })
		box(hub, 10, 4.4, -51.45, 0.5, 1.6, 0.2, Color3.fromRGB(190, 60, 55),
			Enum.Material.SmoothPlastic, 0, { query = false })
		for i = 0, 1 do
			P(hub, Vector3.new(2.5, 0.9, 0.9), CFrame.new(13.4 + i * 1.5, 1.55, -52) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(186, 52, 44), Enum.Material.Metal,
				{ name = "Extinguisher", shape = Enum.PartType.Cylinder, query = false })
		end
		P(hub, Vector3.new(0.3, 3.4, 3.4), CFrame.new(-10, 9.4, -52.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.white, Enum.Material.SmoothPlastic, { name = "ShopClock", shape = Enum.PartType.Cylinder, query = false })
		box(hub, -10, 9.95, -52.2, 0.2, 1.4, 0.18, C.black, Enum.Material.Metal, 0, { query = false })
		box(hub, -9.55, 9.15, -52.2, 0.16, 1.9, 0.18, C.black, Enum.Material.Metal, 0, { query = false })
	end
	-- ROUND 7 detail wave 1 (spawn foreground / verb read): muted-gold
	-- welcome inlay chevrons at spawn, bollard caps,
	-- foam-demo stage discs (foam>mitt>rinse>dry colours, muted).
	for i = 0, 5 do
		box(hub, -3.2 + i * 1.28, 0.24, 57.5 - i * 0.9, 1.5, 0.09, 0.5,
			Color3.fromRGB(176, 140, 78), Enum.Material.Metal, -32,
			{ name = "R7SpawnChevron", query = false })
	end
	for _, bx in ipairs({ -8, -4, 4, 8 }) do
		P(hub, Vector3.new(0.85, 0.85, 0.85), CFrame.new(bx, 2.55, 70),
			Color3.fromRGB(176, 140, 78), Enum.Material.Metal,
			{ name = "R7BollardCap", shape = Enum.PartType.Ball, query = false })
		box(hub, bx, 1.25, 70, 0.55, 2.5, 0.55, C.navy, Enum.Material.Metal, 0,
			{ name = "R7Bollard", collide = true, shadow = true })
	end
	for i, col in ipairs({ Color3.fromRGB(226, 234, 240), Color3.fromRGB(110, 150, 168),
		Color3.fromRGB(84, 128, 160), Color3.fromRGB(206, 172, 96) }) do
		P(hub, Vector3.new(0.16, 1.15, 1.15),
			CFrame.new(-36.6 + i * 1.7, 3.35, 70.6) * CFrame.Angles(0, 0, math.rad(90)),
			col, Enum.Material.SmoothPlastic, { name = "R7DemoStageDisc", shape = Enum.PartType.Cylinder, query = false })
	end
	-- ROUND 7 detail wave 2 (interior/queue/NPC corner): contracts-board
	-- gold trim + trophy plinth trim. (Queue posts by the old board removed.)
	-- All non-collidable except posts, off the spawn->board lane.
	box(hub, 48, 9.55, 63.6, 19.4, 0.35, 0.5, Color3.fromRGB(176, 140, 78),
		Enum.Material.Metal, 0, { name = "R7ContractsTrim", query = false })
	box(hub, 48, 2.75, 63.6, 17.4, 0.3, 0.5, Color3.fromRGB(176, 140, 78),
		Enum.Material.Metal, 0, { name = "R7ContractsTrim", query = false })
	-- ROUND 8 TROPHY HALL (west plaza pavilion, balances contracts
	-- board east): open colonnade, back wall with wainscot + brick
	-- courses, carpet runner, 8 pedestals (one per goal) with cups +
	-- plaques. Display is save-driven: hold E at the lectern and the
	-- cups/plaques/header rewrite to YOUR achievements (gold cup +
	-- DONE text vs dim cup + progress; never colour-only). Shared
	-- world display = last viewer wins; the TROPHIES panel is personal.
	-- Economy-safe: viewing moves no coins. Funded by hedge trim.
	do
		local gold = Color3.fromRGB(206, 170, 84)
		box(hub, -54, 0.16, 58, 22, 0.32, 38, Color3.fromRGB(168, 164, 156),
			Enum.Material.Concrete, 0, { name = "R8TrophyFloor", collide = true, shadow = true })
		box(hub, -54, 0.36, 58, 18, 0.1, 5.5, Color3.fromRGB(96, 52, 52),
			Enum.Material.Fabric, 0, { name = "R8TrophyCarpet", query = false })
		for _, ez in ipairs({ 55.1, 60.9 }) do
			box(hub, -54, 0.42, ez, 18, 0.08, 0.45, gold,
				Enum.Material.Fabric, 0, { name = "R8TrophyCarpetEdge", query = false })
		end
		-- back wall (west) + wainscot + courses + cornice
		box(hub, -64.5, 6.5, 58, 1.6, 13, 38, Color3.fromRGB(214, 210, 202),
			Enum.Material.Brick, 0, { name = "R8TrophyWall", collide = true, shadow = true })
		box(hub, -63.6, 2.2, 58, 0.35, 4.4, 37, C.teal,
			Enum.Material.WoodPlanks, 0, { name = "R8TrophyWainscot", query = false })
		box(hub, -63.55, 4.55, 58, 0.4, 0.35, 37, C.navy,
			Enum.Material.Wood, 0, { name = "R8TrophyRail", query = false })
		for r = 0, 3 do
			box(hub, -63.6, 6.2 + r * 1.7, 58, 0.25, 0.28, 37,
				Color3.fromRGB(188, 182, 172), Enum.Material.Brick, 0,
				{ name = "R8TrophyCourse", query = false })
		end
		box(hub, -64.2, 13.3, 58, 2.6, 0.7, 39, C.navy,
			Enum.Material.Metal, 0, { name = "R8TrophyCornice", shadow = true })
		-- columns + canopy (striped, like board canopy) + lanterns
		for _, cz in ipairs({ 41, 58, 75 }) do
			P(hub, Vector3.new(12.6, 0.85, 0.85), CFrame.new(-44.5, 6.3, cz) * CFrame.Angles(0, 0, math.rad(90)),
				C.navy, Enum.Material.Metal, { name = "R8TrophyColumn", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			box(hub, -44.5, 0.7, cz, 1.9, 1.4, 1.9, Color3.fromRGB(150, 146, 138),
				Enum.Material.Concrete, 0, { name = "R8TrophyColumnBase", collide = true })
			P(hub, Vector3.new(0.8, 0.8, 0.8), CFrame.new(-44.5, 12.9, cz),
				gold, Enum.Material.Metal, { name = "R8TrophyFinial", shape = Enum.PartType.Ball, query = false })
			P(hub, Vector3.new(0.65, 0.8, 0.65), CFrame.new(-46.5, 10.6, cz),
				Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
				{ name = "R8TrophyLantern", shape = Enum.PartType.Ball, query = false, noJitter = true })
		end
		for i = 0, 8 do
			box(hub, -54.5, 12.9, 40.5 + i * 4.4, 21, 0.3, 4.1,
				i % 2 == 0 and C.teal or C.trim, Enum.Material.Fabric, 0,
				{ name = "R8TrophyCanopy", shadow = true })
		end
		box(hub, -44.2, 12.72, 58, 0.5, 0.42, 39, gold,
			Enum.Material.Metal, 0, { name = "R8TrophyCanopyEdge", query = false })
		trophyHeader = sign(hub, -63.4, 11.2, 58, 24, 2.6, 90,
			"TROPHY HALL", "hold E at the lectern - your cups light up", C.navy)
		-- pedestals: back row x=-60, front row x=-53, goals in order
		for i, g in ipairs(GOALS) do
			local row = i <= 4 and 0 or 1
			local px = row == 0 and -60 or -53
			local pz = 45.5 + ((i - 1) % 4) * 8.3
			box(hub, px, 1.7, pz, 2.6, 3.4, 2.6, Color3.fromRGB(120, 124, 132),
				Enum.Material.Concrete, 0, { name = "R8TrophyPedestal", collide = true, shadow = true })
			box(hub, px, 3.55, pz, 3.1, 0.35, 3.1, gold,
				Enum.Material.Metal, 0, { name = "R8TrophyPedestalTrim", query = false })
			-- round8 render iteration: pedestals read as grey cubes;
			-- teal front panel + gold band at eye height
			box(hub, px + 1.34, 1.7, pz, 0.12, 2.5, 2.0, C.teal,
				Enum.Material.Fabric, 0, { name = "R8TrophyPedestalFront", query = false })
			box(hub, px + 1.36, 2.75, pz, 0.14, 0.3, 2.1, gold,
				Enum.Material.Metal, 0, { name = "R8TrophyPedestalBand", query = false })
			local cup = P(hub, Vector3.new(1.5, 1.5, 1.5), CFrame.new(px, 4.9, pz),
				Color3.fromRGB(150, 152, 158), Enum.Material.Metal,
				{ name = "R8TrophyCup", mesh = "cone", query = false, refl = 0.4 })
			P(hub, Vector3.new(0.5, 0.8, 0.5), CFrame.new(px, 4.05, pz),
				C.woodDark, Enum.Material.Wood, { name = "R8TrophyStem", shape = Enum.PartType.Cylinder, query = false })
			trophyCups[i] = cup
			-- plaque: single board + SurfaceGui (sign() would cost 7 parts)
			local plaque = box(hub, px + 1.45, 2.2, pz, 0.18, 1.7, 2.5,
				Color3.fromRGB(52, 64, 80), Enum.Material.Metal, 0,
				{ name = "R8TrophyPlaque", query = false })
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Right; gui.CanvasSize = Vector2.new(250, 170)
			gui.Parent = plaque
			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.fromScale(1, 1); lbl.BackgroundTransparency = 1
			lbl.TextColor3 = Color3.fromRGB(255, 240, 210)
			lbl.Font = Enum.Font.GothamBold; lbl.TextScaled = true
			lbl.TextWrapped = true
			lbl.Text = ACH_SHAPES[(i - 1) % #ACH_SHAPES + 1] .. " " .. g.label
			lbl.Parent = gui
			trophyPlaques[i] = lbl
		end
		-- lectern + prompt + click opens personal panel
		box(hub, -47.5, 1.5, 58, 1.6, 3.0, 2.4, C.woodDark,
			Enum.Material.Wood, 0, { name = "R8TrophyLectern", collide = true, shadow = true })
		box(hub, -47.5, 3.15, 58, 2.0, 0.3, 2.8, gold,
			Enum.Material.Metal, 0, { name = "R8TrophyLecternTop", query = false })
		local lecternSign = sign(hub, -47.5, 5.6, 58, 9, 1.9, 90,
			"YOUR TROPHIES", "hold E to light your cups", Color3.fromRGB(128, 96, 44))
		addPrompt(promptAnchor(hub, -46.2, 3.2, 58, "TrophyPromptAnchor"),
			"View Trophies", "Trophy Hall - hold E", function(player)
				if vehicle.byPlayer[player] then
					toast(player, "The runabout is a parked display.")
				elseif updateTrophyHall then updateTrophyHall(player) end
			end)
		addClick(lecternSign, function(player)
			R.OpenPanel:FireClient(player, "trophies")
			if toast then toast(player, "Your achievements + collections. Hold E at the lectern to light the hall cups.") end
		end)
		-- bench + rope posts at the open east edge
		box(hub, -45.5, 1.35, 49, 2.0, 0.4, 7, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "R8TrophyBench", collide = true, shadow = true })
		for _, rz in ipairs({ 44, 72 }) do
			box(hub, -44.5, 1.5, rz, 0.4, 3.0, 0.4, C.woodDark,
				Enum.Material.Wood, 0, { name = "R8TrophyRopePost", collide = true })
			P(hub, Vector3.new(0.6, 0.6, 0.6), CFrame.new(-44.5, 3.2, rz),
				gold, Enum.Material.Metal, { name = "R8TrophyRopeFinial", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- ROUND 8 detail wave 1 (spawn eye: medallion read as flat rings,
	-- planter foreground slab): compass-rose spokes on the medallion +
	-- stone edging + mulch discs at spawn planters. Non-collidable.
	for i = 0, 7 do
		local a = i * math.pi / 4
		box(hub, -22 + math.cos(a) * 4.6, 0.3, 58 + math.sin(a) * 4.6,
			5.2, 0.07, 0.85, i % 2 == 0 and Color3.fromRGB(176, 140, 78) or C.navy,
			Enum.Material.Metal, -math.deg(a), { name = "R8CompassSpoke", query = false })
	end
	P(hub, Vector3.new(0.16, 2.2, 2.2), CFrame.new(-22, 0.32, 58) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(176, 140, 78), Enum.Material.Metal,
		{ name = "R8CompassHub", shape = Enum.PartType.Cylinder, query = false })
	for _, pl in ipairs({ { -13, 40 }, { 13, 40 } }) do
		for i = -3, 3 do
			P(hub, Vector3.new(0.85, 0.7, 0.85),
				CFrame.new(pl[1] + i * 1.15, 0.35, pl[2] + 1.85),
				Color3.fromRGB(150, 146, 138), Enum.Material.Concrete,
				{ name = "R8PlanterStone", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- ROUND 8 detail wave 2 (fountain read as grey drum + flat water):
	-- rim stones, inner step ring, ripple discs. Non-collidable.
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		P(hub, Vector3.new(1.5, 1.1, 1.5),
			CFrame.new(96 + math.cos(a) * 8.1, 1.55, 62 + math.sin(a) * 8.1),
			Color3.fromRGB(158, 154, 146), Enum.Material.Concrete,
			{ name = "R8FountainStone", shape = Enum.PartType.Ball, query = false })
	end
	for i, rr in ipairs({ 6.4, 4.6, 2.9 }) do
		P(hub, Vector3.new(0.1, rr * 2, rr * 2),
			CFrame.new(96, 1.68 + i * 0.03, 62) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(140, 196, 228), Enum.Material.Glass,
			{ name = "R8FountainRipple", shape = Enum.PartType.Cylinder, query = false, transp = 0.35, refl = 0.5 })
	end
	-- seasonal decor is NOT built here: syncSeasonalDecor() owns a
	-- DEEP-F (work-mode): foam-arch gateway + pennants + bay dressing +
	-- roofline bubbles/flags. Render critique: spawn sightline was a
	-- plain path to a distant shop, board slab dominating right.
	-- All decor: query=false, shadow=false, LodDecor via opts.decor.
	if false then -- hub-compact: DeepF arch/pennants/flags OFF
		local m = model(hub, "DeepF")
		local D = { name = "DeepF", query = false, shadow = false, decor = true }
		local function dbox(x, y, z, sx, sy, sz, col, mat, yaw)
			local o = { name = "DeepF", query = false, shadow = false, decor = true }
			return box(m, x, y, z, sx, sy, sz, col, mat or Enum.Material.SmoothPlastic, yaw or 0, o)
		end
		local function dball(x, y, z, s, col, mat, transp, refl)
			return P(m, Vector3.new(s, s, s), CFrame.new(x, y, z), col,
				mat or Enum.Material.SmoothPlastic,
				{ name = "DeepF", shape = Enum.PartType.Ball, query = false,
					shadow = false, decor = true, transp = transp or 0, refl = refl or 0 })
		end
		local cols = { Color3.fromRGB(255,92,72), Color3.fromRGB(255,170,40),
			Color3.fromRGB(255,220,64), Color3.fromRGB(64,200,110),
			Color3.fromRGB(32,190,205), Color3.fromRGB(150,100,240) }
		local cream = Color3.fromRGB(255,246,226)
		-- F1: foam arch gateway over plaza path (z=34, clear of board diag)
		for _, sx in ipairs({ -12, 12 }) do
			for i = 0, 5 do
				dbox(sx, 1.1 + i * 2.1, 34, 2.2, 2.1, 2.2,
					i % 2 == 0 and Color3.fromRGB(0,175,190) or cream, Enum.Material.Metal)
			end
			dball(sx, 13.6, 34, 2.6, Color3.fromRGB(255,196,64), Enum.Material.Metal)
			-- foam cannon totem at post base: tank, band, lance, nozzle, foam
			P(m, Vector3.new(2.6, 2.6, 2.6), CFrame.new(sx * 1.28, 1.5, 37.5) * CFrame.Angles(0, 0, math.rad(90)),
				sx < 0 and cols[1] or cols[5], Enum.Material.Metal,
				{ name = "DeepF", shape = Enum.PartType.Cylinder, query = false, shadow = false, decor = true })
			dbox(sx * 1.28, 3.1, 37.5, 2.8, 0.5, 2.8, cream, Enum.Material.Metal)
			local lance = dbox(sx * 1.28 - sx * 0.09, 4.6, 37.5, 0.4, 4.6, 0.4,
				Color3.fromRGB(40,44,52), Enum.Material.Metal)
			lance.CFrame = CFrame.new(sx * 1.19, 4.6, 37.5) * CFrame.Angles(0, 0, math.rad(sx < 0 and -32 or 32))
			for i = 0, 4 do
				dball(sx * 1.19 - sx * (0.16 + i * 0.05), 6.6 + i * 0.55, 37.5,
					1.15 - i * 0.13, cream, Enum.Material.Snow)
			end
			-- bucket stack beside totem
			for i = 0, 2 do
				P(m, Vector3.new(1.7 - i * 0.22, 2.3 - i * 0.25, 2.3 - i * 0.25),
					CFrame.new(sx * 1.45, 0.85 + i * 1.55, 34.5) * CFrame.Angles(0, 0, math.rad(90)),
					cols[(i + (sx < 0 and 2 or 4)) % 6 + 1], Enum.Material.SmoothPlastic,
					{ name = "DeepF", shape = Enum.PartType.Cylinder, query = false, shadow = false, decor = true })
			end
		end
		for i = 0, 11 do -- rainbow beam segments
			dbox(-11 + i * 2, 13.4, 34, 2.05, 2.0, 2.2, cols[i % 6 + 1], Enum.Material.Metal)
		end
		for i = 0, 10 do -- bubble row under beam
			dball(-10 + i * 2, 11.9 - math.sin(i / 10 * math.pi) * 0.5, 34,
				1.25, Color3.fromRGB(185,232,252), Enum.Material.Glass, 0.3, 0.6)
		end
		sign(m, 0, 16.6, 34, 21, 3.0, 180, "SHINE CO", "foam - mitt - rinse - dry",
			Color3.fromRGB(0,140,165), cream)
		dbox(0, 18.35, 34.3, 21.6, 0.45, 0.3, Color3.fromRGB(255,196,64), Enum.Material.Metal)
		dbox(0, 14.85, 34.3, 21.6, 0.45, 0.3, Color3.fromRGB(255,92,72), Enum.Material.Metal)
		for _, sx in ipairs({ -10.8, 10.8 }) do
			dball(sx, 18.4, 34.3, 1.5, Color3.fromRGB(185,232,252), Enum.Material.Glass, 0.3, 0.6)
			dball(sx, 14.8, 34.3, 1.2, cream, Enum.Material.Snow)
		end
		-- F2: pennant strings across the walk to the shop (sagging, high)
		for _, zz in ipairs({ 24, 2 }) do
			for _, sx in ipairs({ -15, 15 }) do
				dbox(sx, 6.5, zz, 0.55, 13, 0.55, Color3.fromRGB(52,58,68), Enum.Material.Metal)
				dball(sx, 13.3, zz, 1.0, Color3.fromRGB(255,196,64), Enum.Material.Metal)
			end
			for i = 0, 13 do
				local t = i / 13
				local x = -14 + t * 28
				local y = 12.6 - math.sin(t * math.pi) * 1.7
				P(m, Vector3.new(1.7, 2.1, 0.16), CFrame.new(x, y - 1.05, zz)
					* CFrame.Angles(0, 0, math.rad(180)), cols[i % 6 + 1],
					Enum.Material.Fabric, { name = "DeepF", wedge = true, query = false, shadow = false, decor = true })
			end
		end
		-- F2b: glossy wet-look bay mats + hose coils + bottle crates (apron)
		for b = 0, 2 do
			local bx = 14 + b * 17
			local mat1 = dbox(bx, 0.22, -42, 13, 0.1, 12, cols[b * 2 + 1], Enum.Material.SmoothPlastic)
			mat1.Reflectance = 0.45
			for i = 0, 3 do
				dbox(bx - 4.8 + i * 3.2, 0.3, -42, 1.5, 0.08, 11, cream, Enum.Material.SmoothPlastic)
			end
			for ring = 0, 2 do
				P(m, Vector3.new(0.5, 3.4 - ring * 0.7, 3.4 - ring * 0.7),
					CFrame.new(bx + 8.6, 0.35 + ring * 0.5, -44) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(36,60,90), Enum.Material.Rubber,
					{ name = "DeepF", shape = Enum.PartType.Cylinder, query = false, shadow = false, decor = true })
			end
		end
		for i = 0, 5 do -- bottle crate row left of bays
			local cx = -52 + i * 4.4
			dbox(cx, 0.9, -44, 3.8, 1.8, 3.2, Color3.fromRGB(120,84,52), Enum.Material.WoodPlanks)
			for j = 0, 2 do
				P(m, Vector3.new(1.15, 0.95, 0.95), CFrame.new(cx - 1.1 + j * 1.1, 2.35, -44)
					* CFrame.Angles(0, 0, math.rad(90)), cols[(i + j) % 6 + 1],
					Enum.Material.SmoothPlastic, { name = "DeepF", shape = Enum.PartType.Cylinder,
						query = false, shadow = false, decor = true })
			end
		end
		-- F3: roofline bubble cluster + flag poles flanking plaza
		for i = 0, 8 do
			dball(-26 + i * 6.5, 19.6 + math.sin(i * 1.3) * 1.1, -66,
				3.4 - (i % 3) * 0.6, Color3.fromRGB(185,232,252), Enum.Material.Glass, 0.28, 0.65)
		end
		for _, fp in ipairs({ { -44, 44 }, { 44, 44 }, { -44, 78 }, { 52, 78 } }) do
			dbox(fp[1], 8, fp[2], 0.5, 16, 0.5, Color3.fromRGB(52,58,68), Enum.Material.Metal)
			dball(fp[1], 16.4, fp[2], 1.1, Color3.fromRGB(255,196,64), Enum.Material.Metal)
			for i = 0, 2 do
				dbox(fp[1] + 1.7, 14.9 - i * 1.05, fp[2], 3.4 - i * 0.6, 0.95, 0.18,
					cols[(i + (fp[1] > 0 and 3 or 0)) % 6 + 1], Enum.Material.Fabric)
			end
			dball(fp[1], 1.2, fp[2], 3.2, Color3.fromRGB(64,180,96), Enum.Material.Grass)
			for i = 0, 4 do
				local a = i / 5 * math.pi * 2
				dball(fp[1] + math.cos(a) * 1.5, 2.6, fp[2] + math.sin(a) * 1.5, 0.8, cols[i % 6 + 1])
			end
		end
		-- F3b: colored runner strips flanking spawn path (foreground was plain)
		for i = 0, 7 do
			for _, sx in ipairs({ -6.5, 6.5 }) do
				dbox(sx, 0.26, 58 - i * 3.1, 2.6, 0.09, 2.7, cols[(i + (sx > 0 and 3 or 0)) % 6 + 1],
					Enum.Material.SmoothPlastic)
			end
		end
		print("DEEPF car detail wave done")
	end
	-- hub-compact: Deep3 horizon wave OFF
	-- DEEP-F perf: shadow-trim pass. Density waves pushed hub casters
	-- to 964 (w4 budget <900); small/thin non-collide decor casts no
	-- readable shadow, so it stops paying shadow-map cost. Structural
	-- and colliding parts keep theirs.
	do
		local trimmed = 0
		for _, d in ipairs(hub:GetDescendants()) do
			if d:IsA("BasePart") and d.CastShadow and not d.CanCollide then
				local mx = math.max(d.Size.X, d.Size.Y, d.Size.Z)
				local mn = math.min(d.Size.X, d.Size.Y, d.Size.Z)
				if mx <= 3.2 or mn <= 0.4 then d.CastShadow = false; trimmed += 1 end
			end
		end
		print("DEEPF shadow-trimmed " .. trimmed .. " hub casters")
	end
	-- separate capped folder so the flag can toggle without a rebuild.
	return hub
end

-- Site environments. All build in site-local coords (OFF = slot centre);
-- cars are placed by the job def inside the cleared work area.
-- ROUND 7 FIRST SEASON: Summer Car Show Season decor (flag OFF default).
-- Detailed but capped: <= SeasonalDecorCap (300) hub parts in its own
-- folder, all non-collidable except arch posts, LodDecor where small,
-- zero PointLights. Toggle via Workspace attribute SeasonalEnabled
-- (signal + throttled sync from sendState); cleanup destroys the whole
-- folder and restores partCount, so on/off/on never leaks or doubles.

-- DEEP3 (2026-12-31 work-mode): customer entry + horizon. Render
-- critique: plaza centre sparse, north horizon flat,
-- no customer read at spawn. Adds key-drop +
-- waiting umbrella bench, customer sedan SW, board-card color bars,
-- bubble columns at shop entry, water tower + north house row.
-- Visual only (customer car is a parked prop, not a job).
function CONFIG.buildDeep3(hub)
	local m = model(hub, "Deep3")
	local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
		Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
		Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
	-- key drop + waiting bench/umbrella west plaza edge
	box(m, -40, 2.2, 66, 3.2, 4.4, 2.2, Color3.fromRGB(28,84,140), Enum.Material.Metal, 0,
		{ name = "Deep3KeyDrop", collide = true, shadow = true })
	box(m, -40, 3.6, 67.2, 2.2, 0.35, 0.15, C.black, Enum.Material.Metal, 0,
		{ name = "Deep3KeySlot", query = false })
	sign(m, -40, 6.2, 66, 10, 2.2, 180, "KEY DROP", "customers check in here", Color3.fromRGB(28,84,140), C.white)
	box(m, -40, 4.4, 66, 0.5, 1.6, 0.5, C.woodDark, Enum.Material.Wood, 0, { name = "Deep3KeyPost", query = false })
	for _, bx in ipairs({ -32, -24 }) do
		box(m, bx, 1.3, 72, 6.4, 0.35, 1.9, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "Deep3WaitBench", collide = true, shadow = true })
		box(m, bx, 2.5, 72.9, 6.4, 1.4, 0.25, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "Deep3WaitBack", query = false })
	end
	P(m, Vector3.new(9, 0.5, 0.5), CFrame.new(-28, 4.5, 72) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "Deep3UmbrellaPole", shape = Enum.PartType.Cylinder, collide = true })
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		P(m, Vector3.new(5.2, 4.6, 4.6),
			CFrame.new(-28 + math.cos(a) * 3.4, 8.6, 72 + math.sin(a) * 3.4),
			i % 2 == 0 and Color3.fromRGB(0,180,200) or C.white, Enum.Material.Fabric,
			{ name = "Deep3Umbrella", mesh = "cone", query = false })
	end
	-- LOOP2: customer car sat on grass in render -- paved pad + lines
	box(m, -72, 0.12, 84, 36, 0.24, 24, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "Deep3CustPad", collide = true })
	for i = -2, 2 do
		box(m, -72 + i * 7, 0.27, 84, 0.35, 0.05, 20, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "Deep3CustLine", query = false })
	end
	box(m, -72, 0.5, 94.5, 30, 0.7, 0.8, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Deep3WheelStop", collide = true })
	makeCar(m, { type = "sedan", x = -72, z = 84, yaw = 90,
		color = Color3.fromRGB(240,140,40), name = "Deep3CustomerCar", interior = true })
	sign(m, -72, 6.5, 72, 15, 2.6, 180, "CUSTOMER PARKING", "drop off - we detail - you shine",
		Color3.fromRGB(0,140,120), C.white)
	for _, sx in ipairs({ -79, -65 }) do
		box(m, sx, 2.4, 72, 0.55, 4.8, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "Deep3CustPost", collide = true })
	end
	-- bubble columns flanking shop entry (0,-43)
	for _, sx in ipairs({ -14, 14 }) do
		for i = 0, 6 do
			P(m, Vector3.new(1.5 - i * 0.1, 1.5 - i * 0.1, 1.5 - i * 0.1),
				CFrame.new(sx + math.sin(i * 1.7) * 0.7, 1.4 + i * 1.55, -41),
				Color3.fromRGB(170,225,250), Enum.Material.Glass,
				{ name = "Deep3Bubble", shape = Enum.PartType.Ball, query = false, transp = 0.35, refl = 0.6 })
		end
		P(m, Vector3.new(1.2, 3.4, 3.4), CFrame.new(sx, 0.6, -41) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(0,150,170), Enum.Material.Metal,
			{ name = "Deep3BubbleBase", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	-- water tower + north houses (horizon)
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		box(m, -200 + sx * 7, 16, -180 + sz * 7, 1.2, 32, 1.2, C.woodDark,
			Enum.Material.Wood, 0, { name = "Deep3TowerLeg", shadow = true })
	end end
	P(m, Vector3.new(17, 19, 19), CFrame.new(-200, 40, -180) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(40,150,210), Enum.Material.Metal,
		{ name = "Deep3TowerTank", shape = Enum.PartType.Cylinder, shadow = true, refl = 0.2 })
	P(m, Vector3.new(13, 13, 13), CFrame.new(-200, 52, -180),
		Color3.fromRGB(226,80,50), Enum.Material.Slate, { name = "Deep3TowerRoof", mesh = "cone", shadow = true })
	sign(m, -200, 40, -169.5, 17, 3.4, 180, "SHINE CO", nil, Color3.fromRGB(20,60,110), C.white)
	for i, hx in ipairs({ 80, 128, 176 }) do
		local wall = ({ Color3.fromRGB(250,220,170), Color3.fromRGB(190,230,205), Color3.fromRGB(245,205,215) })[i]
		box(m, hx, 7, -188, 34, 14, 26, wall, Enum.Material.WoodPlanks, 0,
			{ name = "Deep3House", collide = true, shadow = true })
		for _, s in ipairs({ -1, 1 }) do
			local r = box(m, hx, 16.5, -188 + s * 6.5, 37, 0.7, 16, cols[i + 2],
				Enum.Material.Slate, 0, { name = "Deep3HouseRoof", shadow = true })
			r.CFrame = CFrame.new(hx, 16.5, -188 + s * 6.5) * CFrame.Angles(math.rad(s * 28), 0, 0)
		end
		for w = -1, 1 do
			box(m, hx + w * 10, 8.5, -174.7, 5, 6, 0.3, Color3.fromRGB(170,220,245),
				Enum.Material.Glass, 0, { name = "Deep3HouseWindow", query = false, refl = 0.4 })
		end
		box(m, hx, 4.5, -174.7, 5.5, 9, 0.4, cols[i], Enum.Material.Wood, 0,
			{ name = "Deep3HouseDoor", query = false })
		makeTree(m, hx - 22, -174, 1.15, false)
	end
end

local function buildSeasonalDecor(parent)
	local gold = Color3.fromRGB(176, 140, 78)
	local cream = Color3.fromRGB(238, 228, 208)
	local mutedRed = Color3.fromRGB(150, 62, 54)
	local mutedTeal = Color3.fromRGB(52, 104, 110)
	-- show arch over the south plaza (posts collide, rest dressing)
	for _, sx in ipairs({ -17, 17 }) do
		box(parent, sx, 8.5, 94, 1.1, 17, 1.1, C.navy, Enum.Material.Metal, 0,
			{ name = "R7SeasonalPost", collide = true, shadow = true })
		box(parent, sx, 1.0, 94, 2.6, 2.0, 2.6, Color3.fromRGB(120, 118, 114),
			Enum.Material.Concrete, 0, { name = "R7SeasonalPostBase", collide = true, shadow = true })
		P(parent, Vector3.new(2.0, 2.0, 2.0), CFrame.new(sx, 17.6, 94), gold,
			Enum.Material.Metal, { name = "R7SeasonalFinial", shape = Enum.PartType.Ball, query = false })
		for band = 0, 3 do
			box(parent, sx, 3.4 + band * 3.6, 94, 1.35, 0.5, 1.35, gold,
				Enum.Material.Metal, 0, { name = "R7SeasonalPostBand", query = false })
		end
	end
	box(parent, 0, 16.6, 94, 37, 1.3, 1.6, C.navy, Enum.Material.Metal, 0,
		{ name = "R7SeasonalArchBeam", shadow = true })
	box(parent, 0, 15.8, 94, 37, 0.35, 1.8, gold, Enum.Material.Metal, 0,
		{ name = "R7SeasonalArchTrim", query = false })
	sign(parent, 0, 13.4, 94, 28, 4.2, 180, "SUMMER CAR SHOW SEASON",
		"show-shine every car - 10 cars, +2500", Color3.fromRGB(128, 96, 44), cream)
	for i = 0, 15 do -- bunting swag, muted palette + gold
		local t = i / 15
		box(parent, -16 + 32 * t, 15.0 - math.sin(t * math.pi) * 1.7, 95.2,
			1.7, 2.5, 0.16, ({ gold, mutedTeal, mutedRed, cream })[i % 4 + 1],
			Enum.Material.Fabric, (i - 7.5) * 2, { name = "R7SeasonalBunting", query = false, decor = true })
	end
	-- show-field dressing: rosette poles, trophy table, judge stand,
	-- carpet runner with gold edge, flower tubs, ribbon rosettes.
	for _, px in ipairs({ -24, -12, 12, 24 }) do
		box(parent, px, 3.2, 104, 0.45, 6.4, 0.45, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R7SeasonalRosettePole", collide = true, shadow = true })
		P(parent, Vector3.new(0.18, 1.7, 1.7),
			CFrame.new(px, 6.9, 104) * CFrame.Angles(0, 0, math.rad(90)), mutedRed,
			Enum.Material.Fabric, { name = "R7SeasonalRosette", shape = Enum.PartType.Cylinder, query = false })
		P(parent, Vector3.new(0.2, 0.95, 0.95),
			CFrame.new(px, 6.9, 103.85) * CFrame.Angles(0, 0, math.rad(90)), gold,
			Enum.Material.Metal, { name = "R7SeasonalRosetteCore", shape = Enum.PartType.Cylinder, query = false })
		for tail = -1, 1, 2 do
			box(parent, px + tail * 0.42, 5.55, 104, 0.5, 1.5, 0.12, mutedRed,
				Enum.Material.Fabric, tail * 14, { name = "R7SeasonalRosetteTail", query = false, decor = true })
		end
	end
	box(parent, 0, 0.28, 102, 7, 0.22, 18, Color3.fromRGB(128, 52, 48),
		Enum.Material.Fabric, 0, { name = "R7SeasonalCarpet", query = false })
	for _, ex in ipairs({ -3.7, 3.7 }) do
		box(parent, ex, 0.34, 102, 0.45, 0.16, 18, gold, Enum.Material.Fabric, 0,
			{ name = "R7SeasonalCarpetEdge", query = false, decor = true })
	end
	for i = 0, 5 do
		box(parent, 0, 0.42, 95 + i * 3, 1.3, 0.1, 1.3, gold, Enum.Material.Fabric, 45,
			{ name = "R7SeasonalCarpetDiamond", query = false, decor = true })
	end
	do -- trophy table: top, legs, cloth, 5 cups (stem+cup+handles)
		box(parent, -30, 2.5, 96, 9, 0.4, 3.2, C.wood, Enum.Material.Wood, 0,
			{ name = "R7SeasonalTrophyTable", collide = true, shadow = true })
		box(parent, -30, 2.78, 96, 9.3, 0.18, 3.5, cream, Enum.Material.Fabric, 0,
			{ name = "R7SeasonalTableCloth", query = false })
		for _, lx in ipairs({ -34, -26 }) do
			box(parent, lx, 1.2, 96, 0.5, 2.4, 2.6, C.woodDark, Enum.Material.Wood, 0,
				{ name = "R7SeasonalTableLeg", collide = true })
		end
		for i = 0, 4 do
			local cx = -33.4 + i * 1.7
			P(parent, Vector3.new(0.55, 0.9, 0.55), CFrame.new(cx, 3.3, 96), gold,
				Enum.Material.Metal, { name = "R7SeasonalTrophyStem", shape = Enum.PartType.Cylinder, query = false })
			P(parent, Vector3.new(1.05, 1.05, 1.05), CFrame.new(cx, 4.25, 96), gold,
				Enum.Material.Metal, { name = "R7SeasonalTrophyCup", shape = Enum.PartType.Ball, query = false })
		end
		sign(parent, -30, 6.6, 97.8, 10, 2.0, 180, "BEST IN SHOW", nil,
			Color3.fromRGB(128, 96, 44), cream)
	end
	for _, tx in ipairs({ -22, 22 }) do -- flower tubs flanking carpet
		P(parent, Vector3.new(2.4, 2.0, 2.4), CFrame.new(tx, 1.0, 100),
			Color3.fromRGB(112, 76, 54), Enum.Material.Wood,
			{ name = "R7SeasonalTub", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		for i = 0, 6 do
			local a = i / 7 * math.pi * 2
			P(parent, Vector3.new(0.62, 0.62, 0.62),
				CFrame.new(tx + math.cos(a) * 0.75, 2.35, 100 + math.sin(a) * 0.75),
				({ mutedRed, cream, gold })[i % 3 + 1], Enum.Material.SmoothPlastic,
				{ name = "R7SeasonalBloom", shape = Enum.PartType.Ball, query = false, decor = true })
		end
		P(parent, Vector3.new(1.9, 1.1, 1.9), CFrame.new(tx, 2.15, 100), C.leaf,
			Enum.Material.Grass, { name = "R7SeasonalTubGreenery", shape = Enum.PartType.Ball, query = false })
	end
	for i = 0, 9 do -- pennant string posts along show field
		local px = -36 + i * 8
		box(parent, px, 2.6, 112, 0.35, 5.2, 0.35, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R7SeasonalPennantPost", collide = true })
		box(parent, px + 1.1, 4.85, 112, 2.2, 0.85, 0.12,
			({ mutedTeal, gold, mutedRed })[i % 3 + 1], Enum.Material.Fabric, 0,
			{ name = "R7SeasonalPennant", query = false, decor = true })
	end
end

-- ROUND 8 SECOND SEASON: Winter Lights Detail Nights (flag OFF,
-- decor only, no economy). Different from Summer Car Show: silver/
-- navy/ice + warm amber string lights, snow-dusted arch + planters,
-- wreaths, lantern posts, snowman detailer, ice-blue runner.
-- Capped <= Seasonal2DecorCap, zero PointLights, own folder.
local function buildSeasonal2Decor(parent)
	local silver = Color3.fromRGB(196, 204, 214)
	local ice = Color3.fromRGB(168, 204, 228)
	local snow = Color3.fromRGB(242, 246, 250)
	local amber = Color3.fromRGB(255, 214, 150)
	local pine = Color3.fromRGB(44, 84, 62)
	local berry = Color3.fromRGB(168, 62, 56)
	for _, sx in ipairs({ -17, 17 }) do
		box(parent, sx, 8.5, 94, 1.1, 17, 1.1, C.navy, Enum.Material.Metal, 0,
			{ name = "R8Season2Post", collide = true, shadow = true })
		box(parent, sx, 1.0, 94, 2.6, 2.0, 2.6, Color3.fromRGB(120, 124, 132),
			Enum.Material.Concrete, 0, { name = "R8Season2PostBase", collide = true, shadow = true })
		P(parent, Vector3.new(2.3, 1.1, 2.3), CFrame.new(sx, 2.25, 94), snow,
			Enum.Material.SmoothPlastic, { name = "R8Season2SnowCap", shape = Enum.PartType.Ball, query = false })
		P(parent, Vector3.new(1.9, 1.9, 1.9), CFrame.new(sx, 17.6, 94), amber,
			Enum.Material.Neon, { name = "R8Season2Finial", shape = Enum.PartType.Ball, query = false, noJitter = true })
		for band = 0, 3 do
			box(parent, sx, 3.4 + band * 3.6, 94, 1.35, 0.5, 1.35, silver,
				Enum.Material.Metal, 0, { name = "R8Season2PostBand", query = false })
		end
		-- wreath on each post: pine ring balls + berries + bow
		for i = 0, 7 do
			local a = i / 8 * math.pi * 2
			P(parent, Vector3.new(0.72, 0.72, 0.72),
				CFrame.new(sx + math.cos(a) * 1.05, 10.5 + math.sin(a) * 1.05, 95.0),
				pine, Enum.Material.Grass, { name = "R8Season2Wreath", shape = Enum.PartType.Ball, query = false, decor = true })
			if i % 2 == 0 then
				P(parent, Vector3.new(0.34, 0.34, 0.34),
					CFrame.new(sx + math.cos(a) * 1.35, 10.5 + math.sin(a) * 1.35, 95.15),
					berry, Enum.Material.SmoothPlastic, { name = "R8Season2Berry", shape = Enum.PartType.Ball, query = false, decor = true })
			end
		end
		box(parent, sx, 9.15, 95.1, 0.9, 0.55, 0.18, berry,
			Enum.Material.Fabric, 0, { name = "R8Season2Bow", query = false })
	end
	box(parent, 0, 16.6, 94, 37, 1.3, 1.6, C.navy, Enum.Material.Metal, 0,
		{ name = "R8Season2ArchBeam", shadow = true })
	box(parent, 0, 17.45, 94, 37, 0.45, 1.9, snow, Enum.Material.SmoothPlastic, 0,
		{ name = "R8Season2ArchSnow", query = false })
	box(parent, 0, 15.8, 94, 37, 0.35, 1.8, silver, Enum.Material.Metal, 0,
		{ name = "R8Season2ArchTrim", query = false })
	sign(parent, 0, 13.4, 94, 30, 4.2, 180, "WINTER LIGHTS DETAIL NIGHTS",
		"evening shine under the string lights", Color3.fromRGB(36, 58, 92),
		Color3.fromRGB(240, 246, 252))
	-- two string-light swags (glow balls, no PointLights)
	for swag = 0, 1 do
		for i = 0, 17 do
			local t = i / 17
			P(parent, Vector3.new(0.55, 0.7, 0.55),
				CFrame.new(-16 + 32 * t, 15.1 - swag * 1.5 - math.sin(t * math.pi) * 1.6, 95.3 + swag * 0.5),
				({ amber, ice, Color3.fromRGB(255, 240, 214), silver })[i % 4 + 1],
				Enum.Material.Neon, { name = "R8Season2StringLight", shape = Enum.PartType.Ball, query = false, noJitter = true, decor = true })
		end
	end
	-- ice-blue runner with silver edge + snow drifts
	box(parent, 0, 0.28, 103, 7, 0.22, 20, ice, Enum.Material.Glass, 0,
		{ name = "R8Season2Runner", query = false, transp = 0.18, refl = 0.5 })
	for _, ex in ipairs({ -3.7, 3.7 }) do
		box(parent, ex, 0.36, 103, 0.45, 0.16, 20, silver,
			Enum.Material.Metal, 0, { name = "R8Season2RunnerEdge", query = false })
	end
	for i = 0, 7 do
		local dx = -30 + i * 8.5
		P(parent, Vector3.new(4.6, 1.5, 3.2), CFrame.new(dx, 0.55, 112 + (i % 2) * 2.5),
			snow, Enum.Material.SmoothPlastic, { name = "R8Season2Drift", shape = Enum.PartType.Ball, query = false, decor = true })
	end
	-- lantern posts along the runner
	for _, lp in ipairs({ { -9, 98 }, { 9, 98 }, { -9, 108 }, { 9, 108 } }) do
		box(parent, lp[1], 2.6, lp[2], 0.42, 5.2, 0.42, C.navy, Enum.Material.Metal, 0,
			{ name = "R8Season2LanternPost", collide = true, shadow = true })
		box(parent, lp[1], 5.55, lp[2], 1.25, 1.5, 1.25, Color3.fromRGB(44, 52, 66),
			Enum.Material.Metal, 0, { name = "R8Season2LanternCase", shadow = true })
		P(parent, Vector3.new(0.85, 1.05, 0.85), CFrame.new(lp[1], 5.55, lp[2]), amber,
			Enum.Material.Neon, { name = "R8Season2LanternGlow", shape = Enum.PartType.Ball, query = false, noJitter = true })
		P(parent, Vector3.new(1.6, 0.7, 1.6), CFrame.new(lp[1], 6.55, lp[2]), snow,
			Enum.Material.SmoothPlastic, { name = "R8Season2LanternSnow", shape = Enum.PartType.Ball, query = false })
	end
	-- snowman detailer with mitt + foam cannon prop (west of runner)
	do
		local sx, sz = -24, 102
		P(parent, Vector3.new(3.6, 3.0, 3.6), CFrame.new(sx, 1.4, sz), snow,
			Enum.Material.SmoothPlastic, { name = "R8Season2Snowman", shape = Enum.PartType.Ball, collide = true, shadow = true })
		P(parent, Vector3.new(2.5, 2.3, 2.5), CFrame.new(sx, 3.9, sz), snow,
			Enum.Material.SmoothPlastic, { name = "R8Season2Snowman", shape = Enum.PartType.Ball, shadow = true })
		P(parent, Vector3.new(1.7, 1.6, 1.7), CFrame.new(sx, 5.8, sz), snow,
			Enum.Material.SmoothPlastic, { name = "R8Season2SnowmanHead", shape = Enum.PartType.Ball, shadow = true })
		P(parent, Vector3.new(0.32, 0.32, 1.15), CFrame.new(sx, 5.75, sz + 1.15) * CFrame.Angles(math.rad(90), 0, 0),
			Color3.fromRGB(226, 120, 44), Enum.Material.SmoothPlastic,
			{ name = "R8Season2Carrot", mesh = "cone", query = false })
		for _, ex in ipairs({ -0.34, 0.34 }) do
			P(parent, Vector3.new(0.2, 0.2, 0.2), CFrame.new(sx + ex, 6.15, sz + 0.78),
				C.black, Enum.Material.SmoothPlastic, { name = "R8Season2Eye", shape = Enum.PartType.Ball, query = false })
		end
		box(parent, sx, 6.85, sz, 1.9, 0.28, 1.9, C.navy, Enum.Material.Fabric, 0,
			{ name = "R8Season2HatBrim", query = false })
		P(parent, Vector3.new(1.25, 1.15, 1.25), CFrame.new(sx, 7.55, sz), C.navy,
			Enum.Material.Fabric, { name = "R8Season2Hat", shape = Enum.PartType.Cylinder, query = false })
		box(parent, sx, 4.95, sz + 0.55, 1.9, 0.55, 1.15, berry, Enum.Material.Fabric, 0,
			{ name = "R8Season2Scarf", query = false })
		box(parent, sx + 0.75, 4.15, sz + 1.05, 0.62, 1.7, 0.22, berry, Enum.Material.Fabric, 8,
			{ name = "R8Season2ScarfTail", query = false })
		for _, ax in ipairs({ -1, 1 }) do
			box(parent, sx + ax * 1.85, 4.35, sz, 1.9, 0.3, 0.3, C.trunk, Enum.Material.Wood,
				ax * -24, { name = "R8Season2Arm", query = false })
		end
		P(parent, Vector3.new(1.05, 1.05, 1.05), CFrame.new(sx + 2.85, 4.85, sz),
			Color3.fromRGB(120, 190, 220), Enum.Material.Fabric,
			{ name = "R8Season2Mitt", shape = Enum.PartType.Ball, query = false })
		for i = 0, 2 do
			P(parent, Vector3.new(0.3, 0.3, 0.3), CFrame.new(sx, 4.45 - i * 0.75, sz + 1.22),
				C.black, Enum.Material.SmoothPlastic, { name = "R8Season2Button", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- pine tubs with snow + berries flanking the arch
	for _, tx in ipairs({ -24, 24 }) do
		P(parent, Vector3.new(2.6, 2.1, 2.6), CFrame.new(tx, 1.05, 94),
			Color3.fromRGB(92, 68, 50), Enum.Material.Wood,
			{ name = "R8Season2Tub", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(parent, Vector3.new(2.9, 4.6, 2.9), CFrame.new(tx, 4.3, 94), pine,
			Enum.Material.Grass, { name = "R8Season2Pine", mesh = "cone", shadow = true })
		P(parent, Vector3.new(1.7, 2.4, 1.7), CFrame.new(tx, 6.6, 94), snow,
			Enum.Material.SmoothPlastic, { name = "R8Season2PineSnow", mesh = "cone", query = false })
		for i = 0, 5 do
			local a = i / 6 * math.pi * 2
			P(parent, Vector3.new(0.4, 0.4, 0.4),
				CFrame.new(tx + math.cos(a) * 1.25, 3.6 + (i % 3) * 0.9, 94 + math.sin(a) * 1.25),
				({ amber, berry, ice })[i % 3 + 1], Enum.Material.Neon,
				{ name = "R8Season2PineLight", shape = Enum.PartType.Ball, query = false, noJitter = true, decor = true })
		end
	end
end

syncSeasonalDecor = function()
	if not hubModel then return end
	-- one season at a time (season 2 wins): toggle-clean, cap-safe,
	-- idempotent under attribute spam.
	local want2 = seasonal2Enabled()
	local want1 = seasonalEnabled() -- already false when season 2 is on
	if want2 and not seasonal2Folder then
		local folder = Instance.new("Folder")
		folder.Name = "Seasonal2Decor"
		folder.Parent = hubModel
		local before = partCount
		buildSeasonal2Decor(folder)
		seasonal2PartCount = partCount - before
		if seasonal2PartCount > CONFIG.Progression.Seasonal2DecorCap then
			print("SEASONAL2 DECOR OVER CAP " .. seasonal2PartCount)
		end
		seasonal2Folder = folder
		print(string.format("SEASONAL2STATS on parts=%d cap=%d",
			seasonal2PartCount, CONFIG.Progression.Seasonal2DecorCap))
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
		if seasonalPartCount > CONFIG.Progression.SeasonalDecorCap then
			print("SEASONAL DECOR OVER CAP " .. seasonalPartCount)
		end
		seasonalFolder = folder
		print(string.format("SEASONALSTATS on parts=%d cap=%d",
			seasonalPartCount, CONFIG.Progression.SeasonalDecorCap))
	elseif not want1 and seasonalFolder then
		seasonalFolder:Destroy()
		seasonalFolder = nil
		partCount -= seasonalPartCount
		seasonalPartCount = 0
		print("SEASONALSTATS off parts=0")
	end
end
pcall(function()
	for _, attr in ipairs({ "SeasonalEnabled", "Seasonal2Enabled", "WeatherEnabled" }) do
		Workspace:GetAttributeChangedSignal(attr):Connect(function()
			syncSeasonalDecor()
			if broadcastState then broadcastState() end
		end)
	end
end)
-- round8 trophy hall display update (save-driven, spam-gated)
local trophyLastAt = {}
updateTrophyHall = function(player)
	local d = playerData[player]
	if not d then return end
	local now = tick()
	if trophyLastAt[player] and now - trophyLastAt[player] < 1 then
		toast(player, "Trophy hall is already lit for you - give it a second.")
		return
	end
	trophyLastAt[player] = now
	local ach = achievementsState(d)
	for i, a in ipairs(ach.list) do
		local cup = trophyCups[i]
		if cup then
			cup.Color = a.done and Color3.fromRGB(222, 186, 92)
				or Color3.fromRGB(128, 132, 140)
			cup.Transparency = a.done and 0 or 0.35
			cup.Reflectance = a.done and 0.65 or 0.15
		end
		local lbl = trophyPlaques[i]
		if lbl then
			lbl.Text = a.shape .. " " .. a.label .. "\n"
				.. (a.done and "DONE" or (a.progress .. "/" .. a.need))
		end
	end
	if trophyHeader then
		local gui = trophyHeader:FindFirstChildOfClass("SurfaceGui")
		if gui then
			local labels = gui:GetChildren()
			if labels[1] then labels[1].Text = player.Name .. " - TROPHY HALL" end
			if labels[2] then
				labels[2].Text = ach.done .. "/" .. ach.total
					.. " goals done - gold cup + DONE = earned"
			end
		end
	end
	toast(player, string.format("Trophy Hall lit for %s: %d/%d goals done. Gold cup + DONE plaque = earned; dim cup shows progress.",
		player.Name, ach.done, ach.total))
	if sendState then sendState(player) end
end

local SITE_INFO = {
	driveway = { bounds = { -85, -70, 85, 70 }, entry = Vector3.new(0, 3.2, 44), signPos = Vector3.new(22, 0, 40) },
	garage   = { bounds = { -75, -60, 75, 60 }, entry = Vector3.new(0, 3.2, 40), signPos = Vector3.new(24, 0, 36) },
	showroom = { bounds = { -95, -75, 95, 75 }, entry = Vector3.new(0, 3.2, 52), signPos = Vector3.new(26, 0, 46) },
	fleet    = { bounds = { -105, -80, 105, 80 }, entry = Vector3.new(0, 3.2, 58), signPos = Vector3.new(28, 0, 52) },
}
local function siteProps(parent, owner, seed)
	makeCart(parent, -26, 26, 18)
	makeBucket(parent, -22, 22, C.foamBlue)
	makeBucket(parent, 24, 24, Color3.fromRGB(90, 170, 90))
	makeWasherUnit(parent, 28, 28, -140, 1)
	makeVacuumUnit(parent, -30, 30, 40)
	makeCone(parent, -18, 34); makeCone(parent, 18, 34)
	makeSpigot(parent, 34, 18, owner)
	-- ROUND 7 site detail (verb read at the pad): towel rail with
	-- muted stage towels + step stool + bucket colour bands.
	for i, col in ipairs({ Color3.fromRGB(226, 234, 240), Color3.fromRGB(110, 150, 168),
		Color3.fromRGB(206, 172, 96) }) do
		box(parent, -30 + i * 1.6, 3.1, 20, 1.25, 2.1, 0.22, col,
			Enum.Material.Fabric, 18, { name = "R7StageTowel", query = false })
	end
	box(parent, -27.4, 4.3, 20, 6.4, 0.28, 0.28, C.metal, Enum.Material.Metal, 18,
		{ name = "R7TowelRail", query = false })
	box(parent, 30, 0.85, 26, 2.6, 0.35, 2.0, Color3.fromRGB(176, 140, 78),
		Enum.Material.Wood, -12, { name = "R7StepStoolTop", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		box(parent, 30 + sx * 1.05, 0.4, 26, 0.35, 0.8, 1.7, C.woodDark,
			Enum.Material.Wood, -12, { name = "R7StepStoolLeg", collide = true })
	end
	-- Round 6 detail wave C (work pad read bare around the car):
	-- drain grate + puddle sheen, floor guide arrows, safety sign,
	-- hose coil by the spigot. Non-collidable, off the walk lane.
	for i = -2, 2 do
		box(parent, i * 1.35, 0.22, 30, 0.85, 0.1, 4.6, Color3.fromRGB(70, 74, 80),
			Enum.Material.Metal, 0, { name = "DrainGrate", query = false })
	end
	P(parent, Vector3.new(0.08, 7.5, 5.0), CFrame.new(9, 0.2, 28) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(120, 160, 190), Enum.Material.Glass,
		{ name = "PadPuddle", shape = Enum.PartType.Cylinder, refl = 0.55, transp = 0.3, query = false })
	for i = 0, 2 do
		box(parent, -14 + i * 14, 0.2, 36, 1.0, 0.08, 3.4, C.teal,
			Enum.Material.SmoothPlastic, 0, { name = "PadGuideArrow", query = false, noJitter = true })
		box(parent, -14 + i * 14, 0.21, 33.9, 2.3, 0.08, 2.3, C.teal,
			Enum.Material.SmoothPlastic, 45, { name = "PadGuideArrowHead", query = false, noJitter = true })
	end
	sign(parent, -34, 5.6, 12, 13, 2.6, 90, "WET FLOOR", "mind the hose", Color3.fromRGB(150, 110, 40))
	box(parent, -34, 2.2, 12, 0.5, 4.4, 0.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "WetFloorPost", collide = true, shadow = true })
	for i = 0, 2 do
		P(parent, Vector3.new(0.55, 3.4 - i * 0.55, 3.4 - i * 0.55),
			CFrame.new(31.5, 0.45 + i * 0.5, 15) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(36, 60, 90), Enum.Material.Rubber,
			{ name = "HoseCoil", shape = Enum.PartType.Cylinder, query = false })
	end
	speckle(parent, 0, 10, 70, 55, 0.16, 16,
		{ Color3.fromRGB(150, 154, 158), Color3.fromRGB(166, 170, 174) }, Enum.Material.Concrete, seed, 0.18, 0.42)
	-- DEEP-G detailing shelf station (render loop 1: grey pad, gear
	-- read as scattered buckets): framed shelves, labeled-look bottles
	-- with caps, folded towel stacks, spray bottles. Visual-only.
	local shx, shz = -36, -14 -- NW pad corner: in arrival eye frame (E side was out of frame)
	for _, px in ipairs({ -3.4, 3.4 }) do
		box(parent, shx + px, 3.4, shz, 0.45, 6.8, 0.45, C.metal,
			Enum.Material.Metal, 0, { name = "DeepGShelfPost", query = false })
		box(parent, shx + px, 3.4, shz + 2.2, 0.45, 6.8, 0.45, C.metal,
			Enum.Material.Metal, 0, { name = "DeepGShelfPost", query = false })
	end
	local bottleCols = { Color3.fromRGB(52, 140, 255), Color3.fromRGB(255, 128, 32),
		Color3.fromRGB(44, 190, 96), Color3.fromRGB(214, 64, 140),
		Color3.fromRGB(255, 196, 64), Color3.fromRGB(120, 90, 220) }
	for lvl = 0, 2 do
		local sy = 1.1 + lvl * 2.15
		box(parent, shx, sy, shz + 1.1, 7.6, 0.32, 2.9, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "DeepGShelfBoard", query = false })
		for i = 1, 4 do
			local bx = shx - 2.7 + (i - 1) * 1.8
			P(parent, Vector3.new(1.35, 0.78, 0.78),
				CFrame.new(bx, sy + 0.85, shz + 0.7) * CFrame.Angles(0, 0, math.rad(90)),
				bottleCols[((lvl * 4 + i) % 6) + 1], Enum.Material.SmoothPlastic,
				{ name = "DeepGBottle", shape = Enum.PartType.Cylinder, query = false })
			box(parent, bx, sy + 1.68, shz + 0.7, 0.42, 0.34, 0.42,
				Color3.fromRGB(30, 34, 44), Enum.Material.SmoothPlastic, 0,
				{ name = "DeepGBottleCap", query = false })
			box(parent, bx, sy + 0.85, shz + 0.24, 0.62, 0.8, 0.1,
				Color3.fromRGB(245, 240, 228), Enum.Material.SmoothPlastic, 0,
				{ name = "DeepGBottleLabel", query = false })
		end
		box(parent, shx + 2.9, sy + 0.62, shz + 1.7, 1.7, 0.55, 1.5,
			bottleCols[lvl + 1], Enum.Material.Fabric, 8,
			{ name = "DeepGFoldedTowel", query = false })
	end
	box(parent, shx, 7.15, shz + 1.1, 8.2, 0.4, 3.4, C.teal,
		Enum.Material.SmoothPlastic, 0, { name = "DeepGShelfCanopy", query = false })
	sign(parent, shx, 6.15, shz - 0.35, 7.4, 1.5, 180, "DETAIL GEAR", nil, C.navy)
end
local function buildDrivewaySite(parent, job, owner)
	local m = model(parent, "DrivewaySite")
	groundSlab(m, 0, 0, 170, 140, C.grass, Enum.Material.Grass, "SiteGround")
	mowStripes(m, 0, 0, 170, 140, 0.03, 11)
	-- concrete driveway apron (work area) with joints + oil stains
	box(m, 0, 0.06, 2, 64, 0.14, 78, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Driveway", collide = true })
	for i = 0, 6 do
		box(m, -27 + i * 9, 0.15, 2, 0.18, 0.05, 78, Color3.fromRGB(156, 158, 160), Enum.Material.Concrete, 0,
			{ name = "DriveJoint", query = false })
	end
	for i = 0, 7 do
		box(m, 0, 0.15, -32 + i * 10, 64, 0.05, 0.18, Color3.fromRGB(156, 158, 160), Enum.Material.Concrete, 0,
			{ name = "DriveJoint", query = false })
	end
	for _, st in ipairs({ { -12, -8, 5.5 }, { 14, 16, 4.2 }, { 4, -24, 3.4 } }) do
		P(m, Vector3.new(0.1, st[3], st[3] * 0.72),
			CFrame.new(st[1], 0.16, st[2]) * CFrame.Angles(0, st[1] * 7, math.rad(90)),
			Color3.fromRGB(52, 50, 54), Enum.Material.Asphalt,
			{ name = "OilStain", shape = Enum.PartType.Cylinder, transp = 0.45, query = false })
	end
	drainGrate(m, 0, 38, 56)
	-- house facade north: siding, windows w/ shutters, door, porch, roof
	local wall = Color3.fromRGB(206, 198, 182)
	box(m, -6, 8, -52, 104, 16, 10, wall, Enum.Material.WoodPlanks, 0,
		{ name = "House", collide = true, shadow = true })
	for i = 0, 6 do
		box(m, -6, 2 + i * 2.2, -46.9, 104, 0.2, 0.14, Color3.fromRGB(184, 174, 158),
			Enum.Material.WoodPlanks, 0, { name = "SidingLine", query = false })
	end
	-- pitched roof: two wedges + ridge + gutters
	for _, s in ipairs({ 1, -1 }) do
		-- sloped thin-box roof planes (deterministic vs wedge orientation)
		P(m, Vector3.new(106, 0.5, 7.4),
			CFrame.new(-6, 17.9, -52 + s * 2.8) * CFrame.Angles(math.rad(-34 * s), 0, 0),
			Color3.fromRGB(96, 78, 70), Enum.Material.Slate, { name = "RoofSlope", shadow = true })
		for i = 0, 4 do -- shingle courses
			P(m, Vector3.new(106, 0.16, 0.5),
				CFrame.new(-6, 16.6 + i * 0.72, -52 + s * (5.1 - i * 1.18)) * CFrame.Angles(math.rad(-34 * s), 0, 0),
				Color3.fromRGB(80, 64, 58), Enum.Material.Slate, { name = "ShingleCourse", query = false })
		end
	end
	P(m, Vector3.new(106, 0.8, 0.8), CFrame.new(-6, 19.9, -52) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(80, 64, 58), Enum.Material.Slate, { name = "RidgeRoll", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(106, 0.55, 0.55), CFrame.new(-6, 15.9, -45.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "Gutter", shape = Enum.PartType.Cylinder, query = false })
	for _, wx in ipairs({ -42, -20, 14, 34 }) do
		box(m, wx, 8.6, -46.8, 7.6, 8.2, 0.4, C.trim, Enum.Material.SmoothPlastic, 0, { name = "WinFrame", shadow = true })
		box(m, wx, 8.6, -46.55, 6.6, 7.2, 0.3, C.glass, Enum.Material.Glass, 0,
			{ name = "WinGlass", transp = 0.2, refl = 0.45 })
		box(m, wx, 8.6, -46.38, 0.3, 7.2, 0.14, C.trim, Enum.Material.SmoothPlastic, 0, { name = "WinMullion", query = false })
		box(m, wx, 8.6, -46.38, 6.6, 0.3, 0.14, C.trim, Enum.Material.SmoothPlastic, 0, { name = "WinTransom", query = false })
		box(m, wx, 13.05, -46.6, 8.8, 0.55, 0.8, C.trim, Enum.Material.SmoothPlastic, 0, { name = "WinHeader", query = false })
		box(m, wx, 4.15, -46.5, 8.6, 0.5, 0.95, C.trim, Enum.Material.SmoothPlastic, 0, { name = "WinSill", query = false })
		for _, sx in ipairs({ -4.9, 4.9 }) do
			box(m, wx + sx, 8.6, -46.75, 1.9, 8.0, 0.3, Color3.fromRGB(70, 96, 84), Enum.Material.Wood, 0,
				{ name = "Shutter", shadow = true })
			for i = 0, 4 do
				box(m, wx + sx, 5.6 + i * 1.5, -46.55, 1.6, 0.18, 0.12, Color3.fromRGB(54, 76, 66),
					Enum.Material.Wood, 0, { name = "ShutterLouver", query = false })
			end
		end
		makeBush(m, wx, -43.5, 1.15)
	end
	-- front door + porch
	box(m, -2, 5.4, -46.8, 5.2, 10.4, 0.45, Color3.fromRGB(96, 52, 44), Enum.Material.Wood, 0,
		{ name = "FrontDoor", shadow = true })
	box(m, -2, 8.2, -46.5, 3.4, 3.6, 0.2, C.glass, Enum.Material.Glass, 0, { name = "DoorGlass", transp = 0.25, query = false })
	P(m, Vector3.new(0.5, 0.5, 0.5), CFrame.new(0.15, 5.2, -46.4), Color3.fromRGB(206, 178, 92),
		Enum.Material.Metal, { name = "DoorKnob", shape = Enum.PartType.Ball, query = false, refl = 0.6 })
	box(m, -2, 0.35, -42.5, 16, 0.7, 8, C.concrete, Enum.Material.Concrete, 0, { name = "Porch", collide = true })
	for _, px in ipairs({ -8.6, 4.6 }) do
		P(m, Vector3.new(9.5, 0.7, 0.7), CFrame.new(px, 5.4, -39.2) * CFrame.Angles(0, 0, math.rad(90)),
			C.trim, Enum.Material.Wood, { name = "PorchPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	P(m, Vector3.new(17.5, 0.45, 9.5),
		CFrame.new(-2, 10.4, -42.6) * CFrame.Angles(math.rad(-13), 0, 0),
		Color3.fromRGB(96, 78, 70), Enum.Material.Slate, { name = "PorchRoof", shadow = true })
	-- attached garage east with open rollup door
	box(m, 52, 7, -50, 44, 14, 14, Color3.fromRGB(196, 188, 172), Enum.Material.WoodPlanks, 0,
		{ name = "GarageBlock", collide = true, shadow = true })
	box(m, 52, 14.6, -50, 47, 1.2, 17, Color3.fromRGB(88, 72, 64), Enum.Material.Slate, 0,
		{ name = "GarageRoof", shadow = true })
	box(m, 52, 9.8, -42.8, 30, 7.5, 0.5, Color3.fromRGB(60, 58, 62), Enum.Material.Metal, 0,
		{ name = "GarageDark", query = false })
	for i = 0, 4 do
		box(m, 52, 11.2 + i * 0.62, -42.45, 30, 0.5, 0.3, Color3.fromRGB(206, 208, 210), Enum.Material.Metal, 0,
			{ name = "RollupSlat", query = false })
	end
	box(m, 52, 13.2, -42.5, 32, 1.0, 0.7, C.trim, Enum.Material.SmoothPlastic, 0, { name = "GarageHeader", query = false })
	-- street south, mailbox, fences, trees, hedges
	roadEW(m, -85, 85, 58, 15)
	sidewalkEW(m, -85, 85, 48)
	local mb = model(m, "Mailbox")
	box(mb, -38, 1.7, 46, 0.4, 3.4, 0.4, C.woodDark, Enum.Material.Wood, 0, { name = "Post", collide = true })
	box(mb, -38, 3.8, 46, 1.5, 1.2, 2.7, Color3.fromRGB(44, 70, 110), Enum.Material.Metal, 0, { name = "Box", shadow = true })
	P(mb, Vector3.new(1.5, 0.6, 2.7), CFrame.new(-38, 4.45, 46) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(44, 70, 110), Enum.Material.Metal, { name = "BoxTop", shape = Enum.PartType.Cylinder, query = false })
	box(mb, -37.1, 4.3, 46.9, 0.14, 1.1, 0.55, C.red, Enum.Material.SmoothPlastic, 0, { name = "Flag", query = false })
	fenceRun(m, -80, -38, -80, 44, C.white)
	fenceRun(m, 80, -38, 80, 44, C.white)
	hedgeRun(m, -80, 44, -36, 44, 3.2)
	hedgeRun(m, 36, 44, 80, 44, 3.2)
	makeTree(m, -62, -18, 1.2, false); makeTree(m, 66, 18, 1.05, true); makeTree(m, -58, 30, 0.95, false)
	grassTufts(m, -80, 42, 80, 42, 60, 3131)
	-- DETAIL ROUND 3 (render critique: flat grey driveway, bare house wall)
	for _, wp in ipairs({ { -14, 20, 9 }, { 16, 28, 7 }, { -20, -18, 8 }, { 22, -26, 6 } }) do
		P(m, Vector3.new(0.1, wp[3], wp[3] * 0.7), CFrame.new(wp[1], 0.17, wp[2]) * CFrame.Angles(0, wp[1] * 3, math.rad(90)),
			Color3.fromRGB(110, 130, 145), Enum.Material.Glass,
			{ name = "WetPatch", shape = Enum.PartType.Cylinder, transp = 0.45, query = false, refl = 0.6 })
	end
	for i = 0, 9 do -- garden hose snaking from house to work area
		local hx, hz = 30 - i * 2.6, -40 + math.sin(i * 1.15) * 3.2 + i * 3.4
		P(m, Vector3.new(0.42, 3.0, 0.42), CFrame.new(hx, 0.32, hz) * CFrame.Angles(math.rad(90), math.sin(i * 1.15) * 0.7, 0),
			Color3.fromRGB(52, 120, 70), Enum.Material.Rubber,
			{ name = "GardenHose", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(11, 0.5, 0.5), CFrame.new(-34, 5.5, 26) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "HoopPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	box(m, -34, 11.2, 24.6, 5.2, 3.6, 0.3, C.trim, Enum.Material.SmoothPlastic, 0, { name = "Backboard", shadow = true })
	box(m, -34, 11.2, 24.4, 2.2, 1.7, 0.15, C.red, Enum.Material.SmoothPlastic, 0, { name = "BackboardSquare", query = false })
	P(m, Vector3.new(0.5, 1.9, 1.9), CFrame.new(-34, 10.2, 23.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(220, 110, 40), Enum.Material.Metal, { name = "HoopRim", shape = Enum.PartType.Cylinder, query = false })
	for _, wx in ipairs({ -42, -20, 14, 34 }) do
		box(m, wx, 0.9, -44.2, 8.6, 1.8, 2.2, Color3.fromRGB(96, 70, 50), Enum.Material.Wood, 0,
			{ name = "FlowerBed", collide = true, shadow = true })
		for k = -3, 3 do makeBush(m, wx + k * 1.15, -44.2, 0.55) end
	end
	for i = 0, 4 do
		P(m, Vector3.new(0.22, 3.4, 2.6), CFrame.new(-2 + math.sin(i * 2.1) * 0.8, 0.18, -36 + i * 4.6) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(188, 182, 170), Enum.Material.Concrete,
			{ name = "SteppingStone", shape = Enum.PartType.Cylinder, collide = true })
	end
	-- ROUND 2 detail: foundation band, welcome mat, garage interior depth,
	-- driveway border + tyre wear tracks (flat, no trip lips)
	box(m, -6, 0.85, -46.85, 104, 1.7, 0.35, Color3.fromRGB(128, 118, 108),
		Enum.Material.Brick, 0, { name = "FoundationBand", query = false })
	box(m, -2, 0.78, -41.6, 6.5, 0.14, 3.2, Color3.fromRGB(96, 52, 44),
		Enum.Material.Fabric, 0, { name = "WelcomeMat", query = false })
	sign(m, 2.8, 7.6, -46.6, 3.4, 1.7, 180, "421", nil, C.navy)
	for i, gx in ipairs({ 40, 48, 64 }) do
		box(m, gx, 5.2, -42.2, 6.5, 7.5, 0.5, Color3.fromRGB(92, 76, 62),
			Enum.Material.WoodPlanks, 0, { name = "GarageShelfUnit", query = false })
		for lvl = 0, 2 do
			box(m, gx, 3.1 + lvl * 2.1, -41.85, 5.6, 1.15, 0.35,
				({ Color3.fromRGB(176, 132, 92), Color3.fromRGB(120, 140, 160), Color3.fromRGB(150, 90, 70) })[lvl + 1],
				Enum.Material.Wood, 0, { name = "GarageBox", query = false })
		end
	end
	P(m, Vector3.new(0.7, 0.85, 0.85), CFrame.new(52, 11.6, -41.6),
		Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
		{ name = "GarageBulb", shape = Enum.PartType.Ball, query = false, noJitter = true })
	for _, sx in ipairs({ -31.4, 31.4 }) do
		box(m, sx, 0.17, 2, 1.3, 0.07, 78, Color3.fromRGB(140, 96, 74),
			Enum.Material.Brick, 0, { name = "DriveBorder", query = false })
	end
	for _, sx in ipairs({ -3.4, 3.4 }) do
		box(m, sx, 0.16, 6, 2.1, 0.05, 62, Color3.fromRGB(150, 152, 154),
			Enum.Material.Concrete, 0, { name = "TyreWearTrack", query = false, transp = 0.35 })
	end
	for _, wx in ipairs({ -42, -20, 14, 34 }) do
		box(m, wx, 3.55, -45.9, 7.4, 1.1, 1.5, Color3.fromRGB(96, 70, 50),
			Enum.Material.Wood, 0, { name = "WindowBox", query = false })
		for k = -1, 1 do
			P(m, Vector3.new(2.0, 1.5, 1.6), CFrame.new(wx + k * 2.2, 4.35, -45.9),
				k == 0 and C.leaf or C.leafDark, Enum.Material.Grass,
				{ name = "WindowBoxGreenery", shape = Enum.PartType.Ball, query = false })
		end
	end
	P(m, Vector3.new(0.62, 0.78, 0.62), CFrame.new(-2, 8.9, -40.2),
		Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
		{ name = "PorchLantern", shape = Enum.PartType.Ball, query = false, noJitter = true })
	for _, px in ipairs({ -7.5, 3.5 }) do
		P(m, Vector3.new(1.6, 2.1, 2.1), CFrame.new(px, 1.55, -40.6) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(170, 96, 66), Enum.Material.Brick,
			{ name = "PorchPot", shape = Enum.PartType.Cylinder, collide = true })
		makeBush(m, px, -40.6, 0.85)
	end
	-- ROUND 3 iteration 2 (render: slab grid + flat wall): curtains,
	-- downspouts, corner boards, porch bench, foam puddles, cracks
	for _, wx in ipairs({ -42, -20, 14, 34 }) do
		for _, cx2 in ipairs({ -2.4, 2.4 }) do
			box(m, wx + cx2, 8.6, -46.32, 1.7, 7.0, 0.12,
				Color3.fromRGB(232, 222, 200), Enum.Material.Fabric, 0,
				{ name = "Curtain", query = false })
		end
	end
	for _, dx in ipairs({ -56, 44 }) do
		P(m, Vector3.new(15.5, 0.55, 0.55), CFrame.new(dx, 8, -46.3) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "Downspout", shape = Enum.PartType.Cylinder, query = false })
		box(m, dx, 8, -46.85, 1.1, 16, 0.3, C.trim, Enum.Material.Wood, 0,
			{ name = "CornerBoard", query = false })
	end
	box(m, -13.5, 1.5, -43.5, 7.5, 0.5, 2.2, C.wood, Enum.Material.Wood, 0,
		{ name = "PorchBench", collide = true, shadow = true })
	box(m, -13.5, 3.1, -44.5, 7.5, 2.6, 0.4, C.wood, Enum.Material.Wood, 0,
		{ name = "PorchBenchBack", query = false })
	for _, bx in ipairs({ -16.8, -10.2 }) do
		box(m, bx, 0.7, -43.5, 0.6, 1.4, 2.0, C.woodDark, Enum.Material.Wood, 0,
			{ name = "BenchLeg", collide = true })
	end
	for _, fp in ipairs({ { -9, 8, 2.3 }, { 11, -2, 1.9 }, { -16, 24, 1.6 }, { 18, 14, 1.4 } }) do
		P(m, Vector3.new(0.1, fp[3], fp[3] * 0.75), CFrame.new(fp[1], 0.19, fp[2]) * CFrame.Angles(0, fp[1] * 5, math.rad(90)),
			Color3.fromRGB(245, 248, 250), Enum.Material.SmoothPlastic,
			{ name = "FoamPuddle", shape = Enum.PartType.Cylinder, transp = 0.5, query = false })
	end
	for i = 0, 5 do -- hairline driveway cracks, rotated thin strips
		box(m, -24 + i * 9.5, 0.17, -20 + (i % 3) * 17, 0.14, 0.04, 7.5,
			Color3.fromRGB(120, 122, 124), Enum.Material.Concrete, 18 + i * 23,
			{ name = "DriveCrack", query = false })
	end
	siteProps(m, owner, 5150)
	return m
end
local function buildGarageSite(parent, job, owner)
	local m = model(parent, "GarageSite")
	groundSlab(m, 0, 0, 150, 120, C.asphalt, Enum.Material.Asphalt, "SiteGround")
	-- polished concrete bay floor with painted border + drain
	box(m, 0, 0.06, 0, 96, 0.14, 78, Color3.fromRGB(150, 152, 156), Enum.Material.Concrete, 0,
		{ name = "BayFloor", collide = true })
	for _, e in ipairs({ { 0, -38.4, 96, 0.8 }, { 0, 38.4, 96, 0.8 }, { -47.6, 0, 0.8, 78 }, { 47.6, 0, 0.8, 78 } }) do
		box(m, e[1], 0.15, e[2], e[3], 0.05, e[4], C.yellow, Enum.Material.SmoothPlastic, 0,
			{ name = "BayBorder", query = false })
	end
	speckle(m, 0, 0, 94, 76, 0.15, 28, { C.concreteDark, Color3.fromRGB(172, 174, 178) },
		Enum.Material.Concrete, 6060, 0.3, 0.9)
	for _, bx in ipairs({ -34, 0, 34 }) do -- WAVE 4 arrival: painted bays
		for _, e in ipairs({ { bx, -24, 26, 0.7 }, { bx, 24, 26, 0.7 },
			{ bx - 13, 0, 0.7, 48 }, { bx + 13, 0, 0.7, 48 } }) do
			box(m, e[1], 0.16, e[2], e[3], 0.05, e[4], Color3.fromRGB(70, 130, 170),
				Enum.Material.SmoothPlastic, 0, { name = "BayPaint", query = false })
		end
	end
	for i = 0, 7 do -- centre aisle dashes from the entry
		box(m, 0, 0.16, 34 - i * 4.5, 1.1, 0.05, 2.6, C.yellow,
			Enum.Material.SmoothPlastic, 0, { name = "AisleDash", query = false })
	end
	drainGrate(m, 0, 30, 70)
	-- building shell: back + side walls, open front with rollup doors up
	local wall = Color3.fromRGB(188, 186, 180)
	box(m, 0, 10, -44, 112, 20, 2.5, wall, Enum.Material.Brick, 0, { name = "BackWall", collide = true, shadow = true })
	for _, sx in ipairs({ -55, 55 }) do
		box(m, sx, 10, -4, 2.5, 20, 82, wall, Enum.Material.Brick, 0, { name = "SideWall", collide = true, shadow = true })
	end
	box(m, 0, 20.8, -4, 114, 1.6, 84, Color3.fromRGB(70, 74, 82), Enum.Material.Concrete, 0,
		{ name = "RoofSlab", shadow = true })
	-- WAVE5: brighter ceiling + pale beams (arrival read as dark void)
	box(m, 0, 19.9, -4, 110, 0.3, 80, Color3.fromRGB(238, 240, 242), Enum.Material.Concrete, 0,
		{ name = "GarageCeiling", query = false })
	for i = 0, 4 do
		box(m, 0, 19.55, -36 + i * 16, 110, 0.45, 1.1, Color3.fromRGB(196, 202, 208), Enum.Material.Metal, 0,
			{ name = "Wave5CeilingBeam", query = false })
	end
	-- Round 4: garage back/side walls were flat pale slabs in the
	-- arrival eye. Teal wainscot band + brick courses = workshop wall.
	box(m, 0, 3.1, -42.68, 111, 4.6, 0.18, C.teal, Enum.Material.Concrete, 0,
		{ name = "GarageWainscot", query = false })
	box(m, 0, 5.55, -42.68, 111, 0.4, 0.24, C.navy, Enum.Material.Concrete, 0,
		{ name = "GarageWainscotRail", query = false })
	for wy = 7.2, 18.5, 1.9 do
		box(m, 0, wy, -42.7, 111, 0.3, 0.14, Color3.fromRGB(126, 124, 118),
			Enum.Material.Brick, 0, { name = "GarageBrickCourse", query = false })
	end
	for _, sx in ipairs({ -53.68, 53.68 }) do
		box(m, sx, 3.1, -4, 0.18, 4.6, 81, C.teal, Enum.Material.Concrete, 0,
			{ name = "GarageWainscot", query = false })
		for wy = 7.2, 18.5, 1.9 do
			box(m, sx, wy, -4, 0.14, 0.3, 81, Color3.fromRGB(126, 124, 118),
				Enum.Material.Brick, 0, { name = "GarageBrickCourse", query = false })
		end
	end
	for i = 0, 6 do -- roof trusses visible from inside
		box(m, -45 + i * 15, 19.4, -4, 0.8, 1.1, 80, Color3.fromRGB(90, 94, 102), Enum.Material.Metal, 0,
			{ name = "Truss", query = false })
	end
	for b = 0, 2 do
		local bx = -34 + b * 34
		box(m, bx, 17.6, 36.5, 28, 4.6, 1.2, Color3.fromRGB(200, 202, 206), Enum.Material.Metal, 0,
			{ name = "RollupUp", shadow = true })
		for i = 0, 5 do
			box(m, bx, 15.9 + i * 0.72, 37.2, 28, 0.5, 0.25, Color3.fromRGB(172, 176, 182), Enum.Material.Metal, 0,
				{ name = "RollupSlat", query = false })
		end
		box(m, bx + 15.5, 8, 36.5, 3, 16, 2, wall, Enum.Material.Brick, 0, { name = "FrontPier", collide = true, shadow = true })
	end
	sign(m, 0, 22.6, 38, 46, 3.2, 180, "DETAIL GARAGE", "clay - polish - wax", C.navy)
	-- back wall: tool cabinets, shelves of bottles, tire stack, banner
	for i = 0, 3 do
		local cx = -42 + i * 15
		box(m, cx, 3.4, -41.5, 12, 6.8, 2.6, Color3.fromRGB(178, 52, 48), Enum.Material.Metal, 0,
			{ name = "ToolCabinet", collide = true, shadow = true })
		for d = 0, 4 do
			box(m, cx, 1.4 + d * 1.25, -40.1, 10.6, 0.18, 0.16, chromeOr(), Enum.Material.Metal, 0,
				{ name = "DrawerPull", query = false })
		end
	end
	for shelf = 0, 2 do
		box(m, 34, 3 + shelf * 2.6, -41.8, 30, 0.25, 1.8, C.woodDark, Enum.Material.Wood, 0,
			{ name = "Shelf", query = false })
		for i = 0, 9 do
			makeBottle(m, 21.5 + i * 2.8, 3.14 + shelf * 2.6, -41.8, BOTTLE_COLORS[((i + shelf) % 6) + 1], 1.35)
		end
	end
	for i = 0, 3 do
		P(m, Vector3.new(1.25, 3.6, 3.6), CFrame.new(50, 0.65 + i * 1.3, -38) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(28, 28, 32), Enum.Material.Rubber,
			{ name = "TireStack", shape = Enum.PartType.Cylinder, collide = i == 0, shadow = true })
	end
	sign(m, 0, 15.5, -42.6, 44, 4.2, 180, "NO SHORTCUTS", "every panel, every stage", Color3.fromRGB(34, 66, 96))
	-- hanging shop lights (emissive-look lenses, no neon)
	for lx = -36, 36, 24 do
		for lz = -28, 20, 24 do
			box(m, lx, 18.6, lz, 7.5, 0.5, 1.6, Color3.fromRGB(60, 64, 70), Enum.Material.Metal, 0,
				{ name = "LightFixture", query = false })
			local lens = box(m, lx, 18.3, lz, 7.0, 0.22, 1.25, Color3.fromRGB(255, 246, 214), Enum.Material.Neon, 0,
				{ name = "LightLens", query = false, noJitter = true })
			if lx == 0 then -- centre row carries real lights (perf cap)
				local pl = Instance.new("PointLight")
				pl.Color = Color3.fromRGB(255, 238, 205); pl.Brightness = 2.2; pl.Range = 55
				pl.Shadows = false; pl.Parent = lens
			end
			box(m, lx, 19.6, lz, 0.18, 1.6, 0.18, C.metal, Enum.Material.Metal, 0, { name = "LightStem", query = false })
		end
	end
	-- outside: apron, road, a tree, cones
	roadEW(m, -75, 75, 52, 14)
	sidewalkEW(m, -75, 75, 43.5)
	makeTree(m, -64, 34, 1.05, false); makeTree(m, 64, 34, 1.0, true)
	-- DETAIL ROUND 5 (render critique: flat garage walls/floor)
	box(m, 0, 12.5, -42.6, 112, 1.6, 0.3, C.teal, Enum.Material.Metal, 0, { name = "WallStripe", query = false })
	for _, sx in ipairs({ -53.6, 53.6 }) do
		box(m, sx, 12.5, -4, 0.3, 1.6, 82, C.teal, Enum.Material.Metal, 0, { name = "WallStripeSide", query = false })
	end
	for i, px in ipairs({ -38, -12, 14, 40 }) do
		box(m, px, 15.8, -42.6, 12, 4.6, 0.25, ({ C.navy, C.red, C.teal, Color3.fromRGB(190,130,40) })[i],
			Enum.Material.SmoothPlastic, 0, { name = "GaragePoster", query = false })
	end
	for i = 0, 5 do
		local ax = -42 + i * 17
		for _, sd in ipairs({ -1, 1 }) do
			box(m, ax + sd * 1.4, 0.2, 26, 3.4, 0.06, 0.9, C.yellow, Enum.Material.SmoothPlastic,
				sd * 38, { name = "LaneChevron", query = false })
		end
	end
	for _, fx in ipairs({ -28, 28 }) do
		P(m, Vector3.new(2.4, 0.24, 0.24), CFrame.new(fx, 18.6, -4) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "GarageFanStem", shape = Enum.PartType.Cylinder, query = false })
		for b = 0, 4 do
			local a = b / 5 * math.pi * 2
			box(m, fx + math.cos(a) * 3.2, 17.3, -4 + math.sin(a) * 3.2, 5.6, 0.14, 1.2,
				C.metal, Enum.Material.Metal, -math.deg(a), { name = "GarageFanBlade", query = false, shadow = true })
		end
	end
	-- Round 5 detail iter 1 (garage arrival eye: ceiling void, flat
	-- floor, slab cabinets): skylight strips, floor expansion joints +
	-- bay numbers, wall clock, hose reels, cabinet drawer fronts.
	for _, sx in ipairs({ -34, 0, 34 }) do
		box(m, sx, 19.68, -4, 20, 0.16, 62, Color3.fromRGB(225, 242, 252), Enum.Material.Neon, 0,
			{ name = "GarageSkylight", query = false, transp = 0.18, refl = 0.4 })
		for i = 0, 5 do
			box(m, sx, 19.6, -32 + i * 11.2, 20.4, 0.2, 0.55, Color3.fromRGB(120, 128, 136), Enum.Material.Metal, 0,
				{ name = "SkylightMullion", query = false })
		end
		-- bay number: pale disc + dark bars (reads as a numeral block)
		P(m, Vector3.new(0.14, 5.2, 5.2), CFrame.new(sx, 0.2, 30) * CFrame.Angles(0, 0, math.rad(90)),
			C.white, Enum.Material.SmoothPlastic, { name = "BayNumberDisc", shape = Enum.PartType.Cylinder, query = false })
		local bars = sx < 0 and 1 or sx == 0 and 2 or 3
		for b = 1, bars do
			box(m, sx + (b - (bars + 1) / 2) * 1.05, 0.3, 30, 0.62, 0.08, 3.0, C.navy,
				Enum.Material.SmoothPlastic, 0, { name = "BayNumberBar", query = false })
		end
	end
	for i = 0, 7 do
		box(m, -42 + i * 12, 0.17, 0, 0.28, 0.05, 76, Color3.fromRGB(118, 120, 124), Enum.Material.Concrete, 0,
			{ name = "GarageFloorJoint", query = false })
	end
	for i = 0, 5 do
		box(m, 0, 0.17, -32.5 + i * 13, 94, 0.05, 0.28, Color3.fromRGB(118, 120, 124), Enum.Material.Concrete, 0,
			{ name = "GarageFloorJoint", query = false })
	end
	P(m, Vector3.new(0.35, 4.6, 4.6), CFrame.new(46, 14.8, -42.55) * CFrame.Angles(0, 0, math.rad(90)),
		C.white, Enum.Material.SmoothPlastic, { name = "GarageClock", shape = Enum.PartType.Cylinder, query = false })
	box(m, 46, 15.55, -42.3, 0.22, 1.7, 0.14, C.black, Enum.Material.SmoothPlastic, 0, { name = "ClockHand", query = false })
	box(m, 46.75, 14.8, -42.3, 1.7, 0.22, 0.14, C.black, Enum.Material.SmoothPlastic, 0, { name = "ClockHand", query = false })
	for _, hx in ipairs({ -50, 50 }) do
		P(m, Vector3.new(0.7, 3.4, 3.4), CFrame.new(hx, 6.2, -42.2) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(36, 60, 90), Enum.Material.Rubber, { name = "GarageHoseReel", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.5, 0.9, 0.9), CFrame.new(hx, 6.2, -41.75) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "GarageReelHub", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 3 do
		local cx = -42 + i * 15
		for d = 0, 4 do
			box(m, cx, 0.95 + d * 1.25, -40.16, 11.2, 1.02, 0.12,
				Color3.fromRGB(196, 66, 60), Enum.Material.Metal, 0, { name = "CabinetDrawerFront", query = false })
		end
	end
	-- Round 5 detail iter 2 (arrival eye still black ceiling void):
	-- pale ceiling light panels between skylights (no PointLights),
	-- hanging bay signs, wall stripe contrast.
	for _, lx in ipairs({ -17, 17 }) do
		for _, lz in ipairs({ -24, 0, 24 }) do
			box(m, lx, 19.72, lz, 10, 0.14, 16, Color3.fromRGB(240, 244, 238), Enum.Material.Neon, 0,
				{ name = "GarageCeilingPanel", query = false })
		end
	end
	for i, sx in ipairs({ -34, 0, 34 }) do
		box(m, sx, 15.6, 24, 9, 2.6, 0.3, C.teal, Enum.Material.SmoothPlastic, 0,
			{ name = "GarageBaySign", query = false })
		for b = 1, i do
			box(m, sx + (b - (i + 1) / 2) * 1.6, 15.6, 23.8, 0.9, 1.7, 0.14, C.white,
				Enum.Material.SmoothPlastic, 0, { name = "GarageBaySignBar", query = false })
		end
		box(m, sx - 3.6, 17.6, 24, 0.22, 1.6, 0.22, C.metal, Enum.Material.Metal, 0,
			{ name = "GarageBaySignRod", query = false })
		box(m, sx + 3.6, 17.6, 24, 0.22, 1.6, 0.22, C.metal, Enum.Material.Metal, 0,
			{ name = "GarageBaySignRod", query = false })
	end
	siteProps(m, owner, 6161)
	return m
end
function chromeOr() return Color3.fromRGB(196, 200, 206) end
local function buildShowroomSite(parent, job, owner)
	local m = model(parent, "ShowroomSite")
	groundSlab(m, 0, 0, 190, 150, C.grass, Enum.Material.Grass, "SiteGround")
	mowStripes(m, 0, 0, 190, 150, 0.03, 13)
	-- polished tile floor with grout grid + reflection sheen bands
	box(m, 0, 0.07, -4, 132, 0.16, 96, Color3.fromRGB(202, 200, 196), Enum.Material.Marble, 0,
		{ name = "ShowFloor", collide = true, refl = 0.35 })
	for i = 0, 10 do
		box(m, -60 + i * 12, 0.17, -4, 0.18, 0.04, 96, Color3.fromRGB(176, 174, 170), Enum.Material.Marble, 0,
			{ name = "Grout", query = false })
	end
	for i = 0, 7 do
		box(m, 0, 0.17, -46 + i * 12, 132, 0.04, 0.18, Color3.fromRGB(176, 174, 170), Enum.Material.Marble, 0,
			{ name = "Grout", query = false })
	end
	-- glass walls front/sides with mullions, solid back, flat roof + fascia
	box(m, 0, 10, -52, 136, 20, 2.5, Color3.fromRGB(226, 224, 218), Enum.Material.Brick, 0,
		{ name = "BackWall", collide = true, shadow = true })
	for i = 0, 8 do
		local gx = -60 + i * 15
		if gx == 0 then
			-- open entrance bay (fix: glass was walk-through everywhere)
			box(m, gx, 15.5, 44, 13.6, 3, 0.35, C.glass, Enum.Material.Glass, 0,
				{ name = "ShowGlassHeader", transp = 0.3, refl = 0.5 })
			sign(m, gx, 12.6, 44.6, 11, 2.0, 180, "ENTER", nil, C.teal)
			box(m, gx - 5.4, 5.5, 43.2, 0.3, 11, 4.8, C.glass, Enum.Material.Glass, 0,
				{ name = "ShowDoorOpen", transp = 0.28, refl = 0.45 })
			box(m, gx, 0.18, 44, 12, 0.14, 3.6, Color3.fromRGB(120, 44, 52), Enum.Material.Fabric, 0,
				{ name = "ShowEntryMat", query = false })
		else
			box(m, gx, 8.5, 44, 13.6, 17, 0.35, C.glass, Enum.Material.Glass, 0,
				{ name = "ShowGlass", collide = true, transp = 0.3, refl = 0.5 })
		end
		box(m, gx - 7.3, 8.5, 44, 0.7, 17, 0.7, Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ name = "Mullion", collide = true, shadow = true })
	end
	for _, sx in ipairs({ -66, 66 }) do
		for i = 0, 5 do
			box(m, sx, 8.5, -40 + i * 16, 0.35, 17, 14.6, C.glass, Enum.Material.Glass, 0,
				{ name = "SideGlass", collide = true, transp = 0.3, refl = 0.5 })
			box(m, sx, 8.5, -48 + i * 16, 0.7, 17, 0.7, Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
				{ name = "Mullion", collide = true })
		end
	end
	box(m, 0, 20.6, -4, 140, 1.7, 102, Color3.fromRGB(60, 64, 72), Enum.Material.Concrete, 0,
		{ name = "ShowRoof", shadow = true })
	box(m, 0, 19.65, -4, 132, 0.3, 96, Color3.fromRGB(226, 228, 230), Enum.Material.Concrete, 0,
		{ name = "ShowCeiling", query = false })
	for _, sx in ipairs({ -36, 0, 36 }) do -- real showroom lights over the cars
		local host = box(m, sx, 18.9, -4, 6.5, 0.35, 2.2,
			Color3.fromRGB(255, 244, 214), Enum.Material.Neon, 0,
			{ name = "ShowLightHost", query = false, noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 238, 205); pl.Brightness = 2.3; pl.Range = 62
		pl.Shadows = false; pl.Parent = host
	end
	box(m, 0, 18.6, 45.2, 138, 2.6, 1.1, C.navy, Enum.Material.Metal, 0, { name = "Fascia", shadow = true })
	sign(m, 0, 18.6, 46, 58, 2.4, 180, "PRESTIGE SHOWROOM", "full details only", C.navy)
	-- ceiling spot tracks + banners + planters + rope line
	for tx = -44, 44, 22 do
		box(m, tx, 19.3, -4, 0.5, 0.5, 84, Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ name = "SpotTrack", query = false })
		for tz = -36, 28, 16 do
			P(m, Vector3.new(1.15, 1.5, 1.15), CFrame.new(tx, 18.4, tz) * CFrame.Angles(math.rad(24), 0, 0),
				Color3.fromRGB(40, 44, 50), Enum.Material.Metal,
				{ name = "SpotHead", mesh = "cylinder", query = false })
			P(m, Vector3.new(0.95, 0.95, 0.95), CFrame.new(tx, 17.75, tz + 0.35),
				Color3.fromRGB(250, 244, 222), Enum.Material.Glass,
				{ name = "SpotLens", shape = Enum.PartType.Ball, query = false, refl = 0.5 })
		end
	end
	for i, bx in ipairs({ -40, 0, 40 }) do
		box(m, bx, 14.5, -50.4, 16, 9, 0.3, ({ C.navy, C.teal, Color3.fromRGB(120, 44, 52) })[i],
			Enum.Material.Fabric, 0, { name = "Banner", query = false })
		sign(m, bx, 14.5, -50.1, 15, 3.4, 180,
			({ "CERAMIC", "PAINT CORRECTION", "CONCOURS" })[i], nil,
			({ C.navy, C.teal, Color3.fromRGB(120, 44, 52) })[i])
	end
	for _, px in ipairs({ -56, -28, 28, 56 }) do
		box(m, px, 1.1, 38, 7.5, 2.2, 2.6, Color3.fromRGB(120, 84, 62), Enum.Material.Brick, 0,
			{ name = "Planter", collide = true, shadow = true })
		box(m, px, 2.3, 38, 7.1, 0.3, 2.2, Color3.fromRGB(66, 48, 32), Enum.Material.Ground, 0,
			{ name = "PlanterSoil", query = false })
		makeBush(m, px - 2, 38, 0.95); makeBush(m, px + 2, 38, 0.85)
	end
	-- display plinths + carpet runner so cars sit on a stage, not tile
	for _, px in ipairs({ -38, 0, 38 }) do
		P(m, Vector3.new(0.16, 21, 21), CFrame.new(px, 0.08, -6) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(52, 56, 64), Enum.Material.Concrete,
			{ name = "Plinth", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.06, 19.4, 19.4), CFrame.new(px, 0.19, -6) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(120, 44, 52), Enum.Material.Fabric,
			{ name = "PlinthCarpet", shape = Enum.PartType.Cylinder, query = false })
		for i = 0, 5 do
			local a = i * math.pi / 3 + 0.26
			local sx, sz = px + math.cos(a) * 11.4, -6 + math.sin(a) * 11.4
			P(m, Vector3.new(3.1, 0.34, 0.34), CFrame.new(sx, 1.55, sz) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(206, 178, 92), Enum.Material.Metal,
				{ name = "Stanchion", shape = Enum.PartType.Cylinder, collide = true, shadow = true, refl = 0.55 })
			P(m, Vector3.new(0.62, 0.62, 0.62), CFrame.new(sx, 3.25, sz),
				Color3.fromRGB(206, 178, 92), Enum.Material.Metal,
				{ name = "StanchionBall", shape = Enum.PartType.Ball, query = false, refl = 0.6 })
		end
	end
	box(m, 0, 0.18, 26, 13, 0.1, 34, Color3.fromRGB(120, 44, 52), Enum.Material.Fabric, 0,
		{ name = "CarpetRunner", query = false })
	for _, rx in ipairs({ -6.1, 6.1 }) do -- WAVE 4 arrival: runner borders
		box(m, rx, 0.26, 26, 0.7, 0.06, 34, Color3.fromRGB(206, 178, 92),
			Enum.Material.Fabric, 0, { name = "RunnerBorder", query = false })
	end
	for i = 0, 5 do
		box(m, 0, 0.26, 12 + i * 5.6, 3.2, 0.06, 3.2, Color3.fromRGB(150, 62, 72),
			Enum.Material.Fabric, 45, { name = "RunnerDiamond", query = false })
	end
	-- WAVE 2 showroom depth: reception desk + customer lounge (back-left,
	-- clear of plinths/entry runner), spec stands, trophy case, clock
	box(m, -52, 0.22, -36, 26, 0.1, 20, Color3.fromRGB(44, 64, 84), Enum.Material.Fabric, 0,
		{ name = "LoungeRug", query = false })
	box(m, -52, 2.1, -44, 13, 4.2, 2.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "ReceptionDesk", collide = true, shadow = true })
	box(m, -52, 4.35, -44, 13.6, 0.3, 3.2, C.trim, Enum.Material.Marble, 0,
		{ name = "ReceptionTop", query = false })
	sign(m, -52, 2.5, -42.55, 9, 2.0, 180, "RECEPTION", "keys - coffee - lounge", C.navy)
	box(m, -56.5, 5.05, -44.4, 2.6, 1.5, 0.18, C.black, Enum.Material.SmoothPlastic, -14,
		{ name = "ReceptionMonitor", query = false })
	box(m, -47.5, 4.85, -44, 1.4, 0.7, 1.1, C.black, Enum.Material.Metal, 0,
		{ name = "CoffeeMachine2", query = false })
	for _, sx in ipairs({ -58, -46 }) do -- lounge sofas facing each other
		box(m, sx, 1.35, -32, 2.2, 0.6, 9.5, Color3.fromRGB(64, 92, 110), Enum.Material.Fabric, 0,
			{ name = "ShowSofa", collide = true, shadow = true })
		box(m, sx + (sx < -52 and -1.25 or 1.25), 2.7, -32, 0.5, 3.0, 9.5,
			Color3.fromRGB(52, 76, 92), Enum.Material.Fabric, 0, { name = "ShowSofaBack", shadow = true })
		for cz2 = -35.4, -28.6, 3.4 do
			box(m, sx, 1.72, cz2, 1.9, 0.16, 2.9, Color3.fromRGB(206, 176, 120),
				Enum.Material.Fabric, 0, { name = "ShowCushion", query = false })
		end
	end
	box(m, -52, 1.15, -32, 4.6, 0.35, 7.2, C.woodDark, Enum.Material.Wood, 0,
		{ name = "CoffeeTable", collide = true, shadow = true })
	for i = 0, 2 do
		box(m, -52 + (i - 1) * 0.8, 1.42 + i * 0.06, -32 + (i - 1) * 1.4, 1.5, 0.07, 2.0,
			({ C.red, C.teal, C.yellow })[i + 1], Enum.Material.SmoothPlastic, (i - 1) * 16,
			{ name = "ShowMagazine", query = false })
	end
	plantOffice(m, -62, -26); plantOffice(m, -42, -26)
	for _, px in ipairs({ -38, 0, 38 }) do -- spec stand by each plinth
		box(m, px + 8.6, 1.9, 6.5, 0.5, 3.8, 0.5, C.metal, Enum.Material.Metal, 0,
			{ name = "SpecStandPost", collide = true })
		sign(m, px + 8.6, 4.3, 6.5, 4.6, 2.6, 180, "FULL DETAIL", "clay - polish - wax", C.navy)
	end
	-- trophy case on back wall (goal rewards visible at the big jobs)
	box(m, 52, 4.6, -49.6, 17, 9.2, 1.7, C.woodDark, Enum.Material.Wood, 0,
		{ name = "TrophyCase", collide = true, shadow = true })
	box(m, 52, 4.9, -48.65, 15.6, 7.8, 0.18, C.glass, Enum.Material.Glass, 0,
		{ name = "TrophyGlass", transp = 0.35, query = false, refl = 0.5 })
	for shelf = 0, 2 do
		box(m, 52, 2.3 + shelf * 2.7, -49.4, 15.4, 0.24, 1.3, C.wood, Enum.Material.Wood, 0,
			{ name = "TrophyShelf2", query = false })
		for i = 0, 4 do
			P(m, Vector3.new(0.95, 0.95, 0.95),
				CFrame.new(45.8 + i * 3.1, 3.15 + shelf * 2.7, -49.4),
				Color3.fromRGB(222, 186, 92), Enum.Material.Metal,
				{ name = "CaseTrophy", mesh = "cone", query = false, refl = 0.6 })
		end
	end
	sign(m, 52, 10.3, -49.4, 14, 1.7, 180, "CONCOURS TROPHIES", nil, C.navy)
	P(m, Vector3.new(0.3, 3.4, 3.4), CFrame.new(0, 16.5, -50.4) * CFrame.Angles(0, 0, math.rad(90)),
		C.trim, Enum.Material.SmoothPlastic, { name = "ShowClock", shape = Enum.PartType.Cylinder, query = false })
	-- outside: forecourt, road, trees, hedge
	box(m, 0, 0.05, 58, 150, 0.12, 26, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Forecourt", collide = true })
	roadEW(m, -95, 95, 74, 13)
	makeTree(m, -82, 52, 1.15, false); makeTree(m, 82, 52, 1.1, false)
	hedgeRun(m, -92, -68, 92, -68, 4.0)
	siteProps(m, owner, 7171)
	return m
end
local function buildFleetSite(parent, job, owner)
	local m = model(parent, "FleetSite")
	groundSlab(m, 0, 0, 210, 160, C.asphalt, Enum.Material.Asphalt, "SiteGround")
	speckle(m, 0, 0, 200, 150, 0.06, 110, { Color3.fromRGB(66, 68, 74), Color3.fromRGB(44, 46, 52) },
		Enum.Material.Asphalt, 8181, 0.35, 1.0)
	-- wash pad concrete with drains + painted stall grid
	box(m, 0, 0.07, -2, 150, 0.16, 92, C.concrete, Enum.Material.Concrete, 0,
		{ name = "WashPad", collide = true })
	for i = 0, 9 do
		box(m, -67.5 + i * 15, 0.17, -2, 0.3, 0.05, 92, C.concreteDark, Enum.Material.Concrete, 0,
			{ name = "PadJoint", query = false })
	end
	drainGrate(m, 0, 36, 130)
	drainGrate(m, 0, -40, 130)
	parkingLines(m, 0, -2, 7, 19, 76, 0)
	for i = 0, 4 do -- WAVE 4 arrival: entry lane chevrons to the pad
		box(m, -3.4, 0.18, 52 - i * 5, 5.5, 0.06, 1.4, C.yellow,
			Enum.Material.SmoothPlastic, 32, { name = "EntryChevron", query = false })
		box(m, 3.4, 0.18, 52 - i * 5, 5.5, 0.06, 1.4, C.yellow,
			Enum.Material.SmoothPlastic, -32, { name = "EntryChevron", query = false })
	end
	for i = 0, 6 do -- coloured stall mouths read from the gate
		box(m, -57 + i * 19, 0.18, 34, 15, 0.06, 1.6,
			({ Color3.fromRGB(70, 130, 170), Color3.fromRGB(200, 150, 50),
				Color3.fromRGB(90, 160, 100) })[i % 3 + 1],
			Enum.Material.SmoothPlastic, 0, { name = "StallMouth", query = false })
	end
	-- warehouse facade north: cladding ribs, dock doors, sign
	box(m, 0, 13, -62, 170, 26, 12, Color3.fromRGB(172, 176, 182), Enum.Material.Metal, 0,
		{ name = "Warehouse", collide = true, shadow = true })
	for i = 0, 21 do
		box(m, -80 + i * 7.6, 13, -55.8, 0.5, 25, 0.35, Color3.fromRGB(148, 152, 160), Enum.Material.Metal, 0,
			{ name = "CladdingRib", query = false })
	end
	box(m, 0, 26.8, -62, 174, 1.6, 15, Color3.fromRGB(96, 100, 108), Enum.Material.Concrete, 0,
		{ name = "WarehouseRoof", shadow = true })
	for i = 0, 3 do
		local dx = -57 + i * 38
		box(m, dx, 7.5, -55.6, 24, 15, 0.6, Color3.fromRGB(196, 200, 206), Enum.Material.Metal, 0,
			{ name = "DockDoor", shadow = true })
		for s = 0, 7 do
			box(m, dx, 1.6 + s * 1.75, -55.2, 24, 0.3, 0.2, Color3.fromRGB(160, 164, 172), Enum.Material.Metal, 0,
				{ name = "DockSlat", query = false })
		end
		box(m, dx, 16.4, -55.4, 10, 1.6, 0.5, C.yellow, Enum.Material.SmoothPlastic, 0,
			{ name = "DockNumber", query = false })
	end
	sign(m, 0, 22.5, -55.4, 64, 4.4, 180, "FLEET SERVICES", "vans - trucks - wash + interior", C.navy)
	-- containers, light poles, chain-link perimeter, gate
	local contColors = { Color3.fromRGB(178, 84, 52), Color3.fromRGB(52, 96, 150), Color3.fromRGB(70, 140, 90) }
	for i, cp in ipairs({ { -88, -34, 0 }, { -88, -34, 1 }, { 88, -20, 0 } }) do
		local cy = 4.4 + (cp[3] or 0) * 8.9
		box(m, cp[1], cy, cp[2], 16, 8.6, 34, contColors[i], Enum.Material.Metal, 0,
			{ name = "Container", collide = true, shadow = true })
		for r = 0, 9 do
			box(m, cp[1] + 8.1, cy, cp[2] - 15 + r * 3.3, 0.3, 8.2, 0.7,
				Color3.new(contColors[i].R * 0.8, contColors[i].G * 0.8, contColors[i].B * 0.8),
				Enum.Material.Metal, 0, { name = "ContainerRib", query = false })
		end
	end
	for _, lp in ipairs({ { -70, 30 }, { 70, 30 }, { -70, -44 }, { 70, -44 } }) do
		makeStreetlight(m, lp[1], lp[2], lp[2] > 0 and -1 or 1)
	end
	chainLink(m, -102, 62, -14, 62)
	chainLink(m, 14, 62, 102, 62)
	chainLink(m, -102, -52, -102, 62)
	chainLink(m, 102, -52, 102, 62)
	sign(m, 0, 6.4, 62, 24, 3.0, 180, "FLEET WASH", "TAKE A JOB to start", C.navy)
	roadEW(m, -105, 105, 72, 13)
	siteProps(m, owner, 9191)
	return m
end
local SITE_BUILDERS = {
	driveway = buildDrivewaySite, garage = buildGarageSite,
	showroom = buildShowroomSite, fleet = buildFleetSite,
}

---------------------------------------------------------------- JOBS
-- cars: placements in site-local coords. detail/interior/engine per car.
-- estMinutes is the duration-sim target band midpoint (see duration_sim.py);
-- the sim recomputes from panel stage-area and must agree within ~15%.
local JOB_DEFS = {
	-- QUICK: one car, wash stages (foam/mitt/rinse/dry + wheels/glass)
	{ id = "quick_sedan", name = "Sedan Wash - Maple Drive", tier = "quick", level = 1, pay = 480,
		site = "driveway", finishPct = 85, estMinutes = 5.6,
		cars = { { type = "sedan", x = 0, z = 2, yaw = 0, color = Color3.fromRGB(150, 44, 44), name = "Red Sedan", detail = "wash" } } },
	{ id = "quick_hatch", name = "Hatchback Wash - Garage Bay", tier = "quick", level = 1, pay = 450,
		site = "garage", finishPct = 85, estMinutes = 5.2,
		cars = { { type = "hatch", x = 0, z = 0, yaw = 0, color = Color3.fromRGB(64, 140, 190), name = "Blue Hatch", detail = "wash" } } },
	{ id = "quick_coupe", name = "Coupe Wash + Wax", tier = "quick", level = 2, pay = 550,
		site = "driveway", finishPct = 85, estMinutes = 6.4,
		cars = { { type = "coupe", x = 0, z = 2, yaw = 0, color = Color3.fromRGB(238, 190, 60), name = "Yellow Coupe", detail = "wax" } } },
	{ id = "quick_suv", name = "Family SUV Wash", tier = "quick", level = 2, pay = 560,
		site = "driveway", finishPct = 85, estMinutes = 6.5,
		cars = { { type = "suv", x = 0, z = 2, yaw = 0, color = Color3.fromRGB(90, 96, 104), name = "Grey SUV", detail = "wash" } } },
	{ id = "quick_pickup", name = "Pickup Wash + Bed", tier = "quick", level = 3, pay = 550,
		site = "garage", finishPct = 85, estMinutes = 6.4,
		cars = { { type = "pickup", x = 0, z = 0, yaw = 0, color = Color3.fromRGB(52, 110, 70), name = "Green Pickup", detail = "wash" } } },
	{ id = "quick_convertible", name = "Convertible Wash, Wax + Interior", tier = "quick", level = 3, pay = 520,
		site = "driveway", finishPct = 85, estMinutes = 5.9,
		cars = { { type = "convertible", x = 0, z = 2, yaw = 0, color = Color3.fromRGB(240, 240, 238), name = "White Convertible", detail = "wax", interior = true } } },
	-- BIG: full details / fleets (34-42 min at starter-mid gear, sim-judged)
	{ id = "big_showroom_trio", name = "Showroom Trio - Full Detail x3", tier = "big", level = 4, pay = 4600,
		site = "showroom", finishPct = 80, estMinutes = 35.6,
		cars = {
			{ type = "coupe", x = -38, z = -6, yaw = 0, color = Color3.fromRGB(196, 52, 48), name = "Red Coupe", detail = "full", interior = true, engine = true, zonePrefix = "Coupe" },
			{ type = "suv", x = 0, z = -6, yaw = 0, color = Color3.fromRGB(40, 44, 52), name = "Black SUV", detail = "full", interior = true, engine = true, zonePrefix = "SUV" },
			{ type = "classic", x = 38, z = -6, yaw = 0, color = Color3.fromRGB(64, 150, 120), name = "Classic", detail = "full", interior = true, engine = true, zonePrefix = "Classic" },
		} },
	{ id = "big_fleet_vans", name = "Fleet Vans x4 - Wash, Wax + Interior", tier = "big", level = 4, pay = 4900,
		site = "fleet", finishPct = 80, estMinutes = 38.2,
		cars = {
			{ type = "van", x = -57, z = -2, yaw = 0, color = C.white, name = "Van 1", detail = "wax", interior = true, zonePrefix = "Van 1" },
			{ type = "van", x = -19, z = -2, yaw = 0, color = Color3.fromRGB(210, 214, 220), name = "Van 2", detail = "wax", interior = true, zonePrefix = "Van 2" },
			{ type = "van", x = 19, z = -2, yaw = 0, color = C.white, name = "Van 3", detail = "wash", interior = true, zonePrefix = "Van 3" },
			{ type = "van", x = 57, z = -2, yaw = 0, color = Color3.fromRGB(196, 208, 224), name = "Van 4", detail = "wash", interior = true, zonePrefix = "Van 4" },
		} },
	{ id = "big_limo_pair", name = "Limo + Sedan - Full Detail", tier = "big", level = 5, pay = 4450,
		site = "showroom", finishPct = 80, estMinutes = 34.5,
		cars = {
			{ type = "limo", x = -26, z = -4, yaw = 0, color = Color3.fromRGB(26, 26, 32), name = "Black Limo", detail = "full", interior = true, engine = true, zonePrefix = "Limo" },
			{ type = "sedan", x = 30, z = -4, yaw = 0, color = Color3.fromRGB(150, 160, 175), name = "Silver Sedan", detail = "full", interior = true, engine = true, zonePrefix = "Sedan" },
			{ type = "coupe", x = 30, z = 24, yaw = 180, color = Color3.fromRGB(120, 60, 160), name = "Purple Coupe", detail = "wax", interior = true, zonePrefix = "Coupe" },
		} },
	{ id = "big_dealership_row", name = "Dealership Row - 5 Cars Wash + Wax", tier = "big", level = 5, pay = 4750,
		site = "fleet", finishPct = 80, estMinutes = 36.9,
		cars = {
			{ type = "sedan", x = -64, z = -4, yaw = 0, color = Color3.fromRGB(196, 52, 48), name = "Row Sedan", detail = "wax", zonePrefix = "Sedan" },
			{ type = "hatch", x = -32, z = -4, yaw = 0, color = Color3.fromRGB(64, 140, 190), name = "Row Hatch", detail = "wax", zonePrefix = "Hatch" },
			{ type = "suv", x = 0, z = -4, yaw = 0, color = Color3.fromRGB(240, 240, 238), name = "Row SUV", detail = "wax", zonePrefix = "SUV" },
			{ type = "coupe", x = 32, z = -4, yaw = 0, color = Color3.fromRGB(238, 190, 60), name = "Row Coupe", detail = "wax", zonePrefix = "Coupe" },
			{ type = "pickup", x = 64, z = -4, yaw = 0, color = Color3.fromRGB(52, 110, 70), name = "Row Pickup", detail = "wax", zonePrefix = "Pickup" },
		} },
	{ id = "big_garage_collection", name = "Garage Collection - Classics Full Detail", tier = "big", level = 6, pay = 5000,
		site = "garage", finishPct = 80, estMinutes = 39,
		cars = {
			{ type = "classic", x = -42, z = -2, yaw = 0, color = Color3.fromRGB(150, 44, 44), name = "Red Classic", detail = "full", interior = true, engine = true, zonePrefix = "Red Classic" },
			{ type = "convertible", x = -14, z = -2, yaw = 0, color = Color3.fromRGB(64, 140, 190), name = "Blue Convertible", detail = "full", interior = true, engine = true, zonePrefix = "Convertible" },
			{ type = "coupe", x = 14, z = -2, yaw = 0, color = Color3.fromRGB(40, 44, 52), name = "Black Coupe", detail = "full", interior = true, engine = true, zonePrefix = "Black Coupe" },
			{ type = "hatch", x = 42, z = -2, yaw = 0, color = Color3.fromRGB(238, 190, 60), name = "Yellow Hatch", detail = "wax", interior = true, zonePrefix = "Yellow Hatch" },
		} },
	{ id = "big_boxtruck_fleet", name = "Box Truck + Vans - Fleet Detail", tier = "big", level = 6, pay = 4950,
		site = "fleet", finishPct = 80, estMinutes = 38.6,
		cars = {
			{ type = "boxtruck", x = -38, z = -2, yaw = 0, color = C.white, name = "Box Truck", detail = "wax", interior = true, zonePrefix = "Box Truck" },
			{ type = "van", x = 6, z = -2, yaw = 0, color = C.white, name = "Fleet Van", detail = "full", interior = true, engine = true, zonePrefix = "Van" },
			{ type = "pickup", x = 44, z = -2, yaw = 0, color = Color3.fromRGB(210, 120, 50), name = "Work Pickup", detail = "wax", interior = true, engine = true, zonePrefix = "Pickup" },
		} },
}

---------------------------------------------------------------- TEMPLATES / NODES
local NODE_SPACING = { exterior = 0.95, glass = 0.95, wheel = 0.5, interior = 0.85, engine = 0.8 }
local templates = {} -- id -> template
local templateOrder = {}
local function buildTemplate(def)
	local panels = {}
	for ci, carSpec in ipairs(def.cars) do
		local cp = carPanels(carSpec, 100003 * ci + #def.id * 131)
		for _, p in ipairs(cp) do table.insert(panels, p) end
	end
	local nodes = {}
	local stageUnits, stageArea = 0, 0
	local toolAreas = {}
	local zoneSet, zones = {}, {}
	for pi, p in ipairs(panels) do
		p.id = pi
		stageArea += p.w * p.h * #p.seq
		for _, toolId in ipairs(p.seq) do
			toolAreas[toolId] = (toolAreas[toolId] or 0) + p.w * p.h
		end
		if not zoneSet[p.zone] then zoneSet[p.zone] = true; table.insert(zones, p.zone) end
		local spacing = NODE_SPACING[p.kind] or 0.95
		local cols = math.max(1, math.floor(p.w / spacing))
		local rows = math.max(1, math.floor(p.h / spacing))
		p.cols, p.rows, p.spacing = cols, rows, spacing
		p.nodeStart = #nodes + 1
		for r = 0, rows - 1 do
			for c = 0, cols - 1 do
				local du = -p.w / 2 + (c + 0.5) * (p.w / cols)
				local dv = -p.h / 2 + (r + 0.5) * (p.h / rows)
				local skip = false
				if p.kind == "wheel" then
					local rr = math.sqrt(du * du + dv * dv)
					if rr > p.w * 0.47 then skip = true end
				end
				if not skip then
					table.insert(nodes, {
						p = pi, du = du, dv = dv,
						pos = p.center + p.right * du + p.up * dv,
						stage = 0, prog = 0, spot = false, wetAt = nil,
					})
					stageUnits += #p.seq
				end
			end
		end
		p.nodeEnd = #nodes
	end
	local tpl = { def = def, panels = panels, nodes = nodes, zones = zones,
		stageUnits = stageUnits, stageArea = stageArea }
	templates[def.id] = tpl
	table.insert(templateOrder, tpl)
	local ta = {}
	for _, toolId in ipairs(TOOL_ORDER) do
		ta[#ta + 1] = toolId .. "=" .. string.format("%.0f", toolAreas[toolId] or 0)
	end
	print(string.format("JOBSTATS id=%s tier=%s site=%s cars=%d panels=%d nodes=%d stageUnits=%d stageArea=%.0f est=%.1f pay=%d tools=%s",
		def.id, def.tier, def.site, #def.cars, #panels, #nodes, stageUnits, stageArea, def.estMinutes, def.pay,
		table.concat(ta, ",")))
	return tpl
end
for _, def in ipairs(JOB_DEFS) do
	if CONFIG.EnabledTiers[def.tier] then buildTemplate(def) end
end
local function encodeStages(nodes)
	local chars = {}
	for i, n in ipairs(nodes) do
		chars[i] = n.spot and string.char(65 + n.stage) or tostring(n.stage)
	end
	return table.concat(chars)
end
local function decodeStages(nodes, str)
	if type(str) ~= "string" or #str ~= #nodes then return false end
	for i, n in ipairs(nodes) do
		local ch = string.sub(str, i, i)
		local b = string.byte(ch)
		if b >= 48 and b <= 57 then
			n.stage = b - 48; n.spot = false
		elseif b >= 65 and b <= 74 then
			n.stage = b - 65; n.spot = true
		else
			return false
		end
		n.prog = 0
		n.wetAt = nil
	end
	return true
end
local function jobPctOf(inst)
	local done = 0
	for _, n in ipairs(inst.nodes) do done += n.stage end
	return inst.tpl.stageUnits > 0 and (100 * done / inst.tpl.stageUnits) or 0
end
local function zonePcts(inst)
	local tot, done = {}, {}
	for _, n in ipairs(inst.nodes) do
		local z = inst.tpl.panels[n.p].zone
		tot[z] = (tot[z] or 0) + #inst.tpl.panels[n.p].seq
		done[z] = (done[z] or 0) + n.stage
	end
	local out = {}
	for _, z in ipairs(inst.tpl.zones) do
		out[#out + 1] = { name = z, pct = tot[z] and (100 * (done[z] or 0) / tot[z]) or 0 }
	end
	return out
end
local function spotCount(inst)
	local n = 0
	for _, node in ipairs(inst.nodes) do if node.spot then n += 1 end end
	return n
end

---------------------------------------------------------------- CO-OP MASK SYNC (Round 5, flag OFF)
-- EditableImage masks do not replicate, so sync STROKE EVENTS, not
-- pixels (PW v9 COOP-DESIGN): server quantizes the stroke, assigns a
-- per-site sequence, batches the identical entry to every crew member
-- including the sender (no local prediction = no divergence). Late
-- join = snapshot stage string (exact node stage+spot) + bounded log.
local function coopInit(inst)
	if inst.coopLog then return end
	inst.coopSeq = 0
	inst.coopLog = {}
	inst.coopPending = {}
	inst.coopSnapshotSeq = 0
	inst.coopSnapshotStages = encodeStages(inst.nodes)
	inst.coopCompactions = 0
end
local function coopFlush(inst)
	if not inst.coopPending or #inst.coopPending == 0 then return end
	local batch = inst.coopPending
	inst.coopPending = {}
	inst.coopFlushAt = nil
	for member in pairs(inst.members or {}) do
		-- round 6: detached members get no crew events
		local md = playerData[member]
		if md and md.active == inst then
			R.PanelStrokeBatch:FireClient(member, batch)
		end
	end
end
local function coopRelay(inst, entry)
	if not coopEnabled() then return end
	coopInit(inst)
	inst.coopSeq += 1
	entry.seq = inst.coopSeq
	table.insert(inst.coopLog, entry)
	table.insert(inst.coopPending, entry)
	if #inst.coopLog > 600 then
		-- compaction: snapshot captures every stroke incl. this one
		inst.coopSnapshotStages = encodeStages(inst.nodes)
		inst.coopSnapshotSeq = inst.coopSeq
		inst.coopLog = {}
		inst.coopCompactions += 1
	end
	if #inst.coopPending >= 24 then
		coopFlush(inst)
	elseif not inst.coopFlushAt then
		inst.coopFlushAt = tick()
		task.delay(0.12, function() coopFlush(inst) end)
	end
end
-- ROUND 7: purge expired invites once, notify both sides (lazy, on
-- state/invite/respond -- no polling loop, expiry is server tick()).
local function purgeCoopInvites()
	local now = tick()
	for target, inv in pairs(coopInvites) do
		if now >= inv.expires then
			coopInvites[target] = nil
			if toast and playerData[target] then
				toast(target, "Crew invite from " .. inv.from.Name .. " expired.")
			end
			if toast and playerData[inv.from] then
				toast(inv.from, "Crew invite to " .. target.Name .. " expired - invite again if you still want a crew.")
			end
		end
	end
end
local function coopOutgoingFor(player)
	for target, inv in pairs(coopInvites) do
		if inv.from == player then return target, inv end
	end
	return nil, nil
end
local function coopStateFor(player)
	if not coopEnabled() then return nil end
	purgeCoopInvites()
	local d = playerData[player]
	local inst = d and d.active
	local members = {}
	if inst and inst.members then
		for member in pairs(inst.members) do members[#members + 1] = member.Name end
		table.sort(members)
	end
	local pending = nil
	local inv = coopInvites[player]
	if inv then
		pending = { from = inv.from.Name, jobTitle = inv.inst.tpl.def.name,
			expiresIn = math.max(0, math.ceil(inv.expires - tick())) }
	end
	local outTarget, outInv = coopOutgoingFor(player)
	local outgoing = nil
	if outTarget then
		outgoing = { to = outTarget.Name,
			expiresIn = math.max(0, math.ceil(outInv.expires - tick())) }
	end
	-- picker candidates: every other player, server-judged eligibility
	-- with a short reason; client renders, never decides. Capped.
	local candidates = {}
	if inst and inst.owner == player and crewCount(inst) < CONFIG.Coop.MaxCrew then
		local names = {}
		for _, pl in ipairs(Players:GetPlayers()) do
			if pl ~= player then names[#names + 1] = pl end
		end
		table.sort(names, function(a, b) return a.Name < b.Name end)
		for _, pl in ipairs(names) do
			if #candidates >= CONFIG.Coop.MaxCandidates then break end
			local pd = playerData[pl]
			local reason, eligible = "ready", true
			if not pd then reason, eligible = "joining...", false
			elseif pd.active then reason, eligible = "on a job", false
			elseif vehicle.byPlayer[pl] then reason, eligible = "at the parked runabout", false
			elseif pd.level < inst.tpl.def.level then
				reason, eligible = "needs Lv " .. inst.tpl.def.level, false
			elseif coopInvites[pl] then reason, eligible = "invite pending", false
			end
			candidates[#candidates + 1] = { name = pl.Name,
				level = pd and pd.level or 0, eligible = eligible, reason = reason }
		end
	end
	return { enabled = true, paySplit = CONFIG.Coop.PaySplit,
		isOwner = inst ~= nil and inst.owner == player,
		members = members, crew = inst and crewCount(inst) or 0,
		maxCrew = CONFIG.Coop.MaxCrew, pendingInvite = pending,
		outgoingInvite = outgoing, candidates = candidates,
		canInvite = inst ~= nil and inst.owner == player
			and crewCount(inst) < CONFIG.Coop.MaxCrew and not inst.finishing,
		canLeaveCrew = inst ~= nil and crewCount(inst) > 1,
		seq = inst and inst.coopSeq or 0,
		snapshotSeq = inst and inst.coopSnapshotSeq or 0,
		logSize = inst and inst.coopLog and #inst.coopLog or 0,
		compactions = inst and inst.coopCompactions or 0,
		contrib = inst and inst.contrib and inst.contrib[player] or 0 }
end
local function stateToMembers(inst)
	if sendState then
		for member in pairs(inst.members or {}) do sendState(member) end
	end
end
local function checkSpots(player, inst)
	local now = tick()
	local formed = 0
	local formedPos = {}
	for _, node in ipairs(inst.nodes) do
		if node.wetAt and not node.spot and now - node.wetAt > CONFIG.SpotAfterSeconds - 30
			and now - node.wetAt <= CONFIG.SpotAfterSeconds and player
			and (not inst.spotWarnAt or now - inst.spotWarnAt > 45) then
			inst.spotWarnAt = now
			if toast then toast(player, "Wet panels are about to spot - dry them in the next ~30 seconds!") end
		end
		if node.wetAt and not node.spot and now - node.wetAt > CONFIG.SpotAfterSeconds then
			local seq = inst.tpl.panels[node.p].seq
			local nxt = seq[node.stage + 1]
			if nxt == "dry" or nxt == "clay" then
				node.spot = true
				formed += 1
				if #formedPos < 120 then
					local wp = node.pos + Vector3.new(inst.offX, 0, inst.offZ)
					formedPos[#formedPos + 1] = { x = wp.X, y = wp.Y, z = wp.Z }
				end
			end
		end
	end
	if formed > 0 and player then
		if coopEnabled() and inst.members and crewCount(inst) >= 1 and inst.coopLog then
			coopRelay(inst, { tool = "__spots", spots = formedPos, actor = player.Name })
		elseif coopEnabled() then
			coopInit(inst)
			coopRelay(inst, { tool = "__spots", spots = formedPos, actor = player.Name })
		else
			R.PanelStroke:FireClient(player, { tool = "__spots", spots = formedPos })
		end
	end
	if formed > 0 and player and (not inst.spotToastAt or now - inst.spotToastAt > 30) then
		inst.spotToastAt = now
		if toast then toast(player, "Water spots formed on wet panels - dry towel works slower there. Dry sooner!") end
	end
	return formed
end

---------------------------------------------------------------- PLAYER DATA
local store = nil
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)

-- WAVE 3 save fuzz guard: every loaded field is type/finite/range checked.
-- Corrupt, old, huge, NaN or missing data can never crash load or mint
-- infinite money; unknown keys are dropped, tiers clamp to real maxima.
local HINT_KEYS = { welcome = true, firstJob = true, firstWork = true, firstFinish = true }
local function finiteNum(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function clampInt(v, lo, hi, fallback)
	if not finiteNum(v) then return fallback end
	return math.clamp(math.floor(v), lo, hi)
end
local function sanitizeSettings(raw)
	-- round8 accessibility: shape icons (default ON), reduced motion,
	-- text scale, remappable prompt key display (E/F/Q). Fuzz-safe:
	-- anything unrecognised degrades to the safe default.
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
local function defaultContracts()
	return { dailyDay = -1, dailyJobs = 0, dailyClaimed = false,
		weeklyWeek = -1, weeklyJobs = 0, weeklyClaimed = false }
end
local function defaultData()
	return { coins = 350, level = 1, xp = 0, upgrades = {}, tank = TANK_MAX[0], starterGrant = true, -- first buy <60s: tank 300 / mitt+hose 350
		tool = "foam", saved = {}, active = nil, location = "hub", lastToolAt = 0,
		lastStateAt = 0, lastSaveAt = 0, lastFinish = nil,
		soundVolume = 0.8, soundMuted = false,
		settings = sanitizeSettings(nil), seenHints = {},
		jobsDone = 0, tipFinishes = 0, goalsDone = {},
		prestige = 0, contracts = defaultContracts(),
		seasonal = { id = "", jobs = 0, claimed = false },
		crew = {} } -- persisted hires {id, role}, cap CONFIG.WorkerCap
end
local function savePlayer(player, force)
	local d = playerData[player]
	if not d or not store then return end
	local now = tick()
	if not force and now - d.lastSaveAt < CONFIG.ProgressSaveMinInterval then return end
	d.lastSaveAt = now
	if d.active and (not d.active.owner or d.active.owner == player) then
		local pct = jobPctOf(d.active)
		if pct > 0.5 and pct < 99.9 then
			d.saved[d.active.tpl.def.id] = { v = CONFIG.SaveSurfaceVersion,
				stages = encodeStages(d.active.nodes), pct = pct,
				workerCleared = CONFIG.workerClearedSave(d.active.workerCleared) }
		end
	end
	local payload = { coins = d.coins, level = d.level, xp = d.xp,
		upgrades = d.upgrades, saved = d.saved,
		soundVolume = d.soundVolume, soundMuted = d.soundMuted,
		jobsDone = d.jobsDone, tipFinishes = d.tipFinishes, goalsDone = d.goalsDone,
		settings = d.settings, seenHints = d.seenHints,
		prestige = d.prestige or 0, contracts = d.contracts, seasonal = d.seasonal,
		crew = CONFIG.cleanCrew(d.crew),
		starterGrant = d.starterGrant == true }
	pcall(function() store:SetAsync("player_" .. player.UserId, payload) end)
end
local function loadPlayer(player)
	local d = defaultData()
	if store then
		local ok, payload = pcall(function() return store:GetAsync("player_" .. player.UserId) end)
		if ok and type(payload) == "table" then
			d.coins = clampInt(payload.coins, 0, 10000000, 0)
			d.level = clampInt(payload.level, 1, 50, 1)
			d.xp = clampInt(payload.xp, 0, 100000, 0)
			d.upgrades = {}
			if type(payload.upgrades) == "table" then
				for _, u in ipairs(UPGRADES) do
					local t = payload.upgrades[u.id]
					-- out-of-range tier = corrupt, not free max gear
					d.upgrades[u.id] = (finiteNum(t) and t >= 0 and t <= #u.prices)
						and math.floor(t) or 0
				end
			end
			d.soundVolume = math.clamp(finiteNum(payload.soundVolume) and payload.soundVolume or 0.8, 0, 1)
			d.soundMuted = payload.soundMuted == true
			d.settings = sanitizeSettings(payload.settings)
			d.seenHints = sanitizeHints(payload.seenHints)
			d.jobsDone = clampInt(payload.jobsDone, 0, 1000000, 0)
			d.starterGrant = payload.starterGrant == true
			d.crew = CONFIG.cleanCrew(payload.crew)
			d.tipFinishes = clampInt(payload.tipFinishes, 0, 1000000, 0)
			d.goalsDone = {}
			if type(payload.goalsDone) == "table" then
				for _, g in ipairs(GOALS) do
					if payload.goalsDone[g.id] == true then d.goalsDone[g.id] = true end
				end
			end
			-- round 6 progression fuzz: corrupt values degrade safely
			d.prestige = clampInt(payload.prestige, 0, CONFIG.Progression.PrestigeMax, 0)
			if type(payload.contracts) == "table" then
				local c = payload.contracts
				d.contracts = {
					dailyDay = clampInt(c.dailyDay, -1, 1000000, -1),
					dailyJobs = clampInt(c.dailyJobs, 0, 1000, 0),
					dailyClaimed = c.dailyClaimed == true,
					weeklyWeek = clampInt(c.weeklyWeek, -1, 1000000, -1),
					weeklyJobs = clampInt(c.weeklyJobs, 0, 1000, 0),
					weeklyClaimed = c.weeklyClaimed == true }
			end
			if type(payload.seasonal) == "table" then
				d.seasonal = {
					id = (type(payload.seasonal.id) == "string"
						and #payload.seasonal.id <= 48) and payload.seasonal.id or "",
					jobs = clampInt(payload.seasonal.jobs, 0, 1000, 0),
					claimed = payload.seasonal.claimed == true }
			end
			-- keep only structurally valid saved jobs (known id, layout
			-- version, exact stage-string length + charset, sane pct)
			d.saved = {}
			if type(payload.saved) == "table" then
				for jobId, sv in pairs(payload.saved) do
					local tpl = type(jobId) == "string" and templates[jobId] or nil
					if tpl and type(sv) == "table" and sv.v == CONFIG.SaveSurfaceVersion
						and type(sv.stages) == "string" and #sv.stages == #tpl.nodes
						and not string.find(sv.stages, "[^0-9A-J]") then
						d.saved[jobId] = { v = sv.v, stages = sv.stages,
							pct = math.clamp(finiteNum(sv.pct) and sv.pct or 0, 0, 100),
						workerCleared = CONFIG.cleanWorkerCleared(sv.workerCleared) }
					end
				end
			end
		end
	end
	-- one-time starter grant for pre-grant saves that never bought/worked
	if d.starterGrant ~= true then
		d.starterGrant = true
		local bought = false
		for _, u in ipairs(UPGRADES) do if (d.upgrades[u.id] or 0) > 0 then bought = true end end
		if (d.jobsDone or 0) == 0 and not bought and d.coins < 350 then d.coins = 350 end
	end
	d.tank = TANK_MAX[d.upgrades.tank or 0]
	playerData[player] = d
	return d
end
toast = function(player, msg) R.Toast:FireClient(player, msg) end
-- Once-only onboarding hints (persisted; never re-teach a returning player)
local function hintOnce(player, key, msg)
	local d = playerData[player]
	if not d or d.seenHints[key] then return false end
	d.seenHints[key] = true
	toast(player, msg)
	savePlayer(player, true)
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
	local d = playerData[player]
	if not d then return nil end
	local earned = nil
	for _, g in ipairs(GOALS) do
		if not d.goalsDone[g.id] and (d[g.stat] or 0) >= g.need then
			d.goalsDone[g.id] = true
			d.coins += g.reward
			earned = g
			toast(player, string.format("GOAL DONE: %s (+%d coins)", g.label, g.reward))
		end
	end
	return earned
end
local function celebrateNpcs(owner, seconds)
	local untilT = tick() + (seconds or 3)
	for _, n in ipairs(npcs) do
		if owner == nil or n.owner == owner then n.celebrateUntil = untilT end
	end
end
local function addXp(player, amount)
	local d = playerData[player]
	if not d then return end
	if not finiteNum(amount) then return end
	d.xp = math.clamp(d.xp + amount, 0, 100000)
	for _ = 1, 60 do
		if d.xp < xpForNext(d.level) then break end
		d.xp -= xpForNext(d.level)
		d.level += 1
		toast(player, "Level up! You are now level " .. d.level)
	end
end
-- effective tool stats with upgrades
local TOOL_UPGRADE = { foam = "foam", mitt = "mitt", dry = "mitt", wipe = "mitt",
	rinse = "rinse", clay = "finish", polish = "finish", wax = "finish",
	wheel = "finish", vacuum = "finish" }
local function toolStats(d, toolId)
	local base = TOOLS[toolId]
	if not base then return nil end
	local tier = d.upgrades[TOOL_UPGRADE[toolId]] or 0
	local hose = d.upgrades.hose or 0
	local spray = (toolId == "foam" or toolId == "rinse")
	return {
		id = toolId, name = base.name, key = base.key, tier = tier,
		radius = base.radius * (1 + 0.09 * tier),
		power = base.power * (1 + 0.22 * tier) * (spray and (1 + 0.10 * hose) or 1), -- hose = spray pressure too
		reach = base.reach + (spray and hose * 4.5 or hose * 0.7),
		water = base.water,
	}
end

---------------------------------------------------------------- TOOL MODELS (visible upgrades)
local function buildToolModel(player)
	local d = playerData[player]
	if not d then return end
	local char = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then return end
	for _, item in ipairs(backpack:GetChildren()) do
		if item.Name == "DetailTool" then item:Destroy() end
	end
	if char then
		for _, item in ipairs(char:GetChildren()) do
			if item.Name == "DetailTool" then item:Destroy() end
		end
	end
	local toolId = d.tool
	local tier = d.upgrades[TOOL_UPGRADE[toolId]] or 0
	local tierColors = { Color3.fromRGB(210, 90, 50), Color3.fromRGB(64, 140, 190),
		Color3.fromRGB(40, 160, 110), Color3.fromRGB(150, 70, 180) }
	local accent = tierColors[math.min(4, tier + 1)]
	local tool = Instance.new("Tool")
	tool.Name = "DetailTool"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.42, 0.42, 1.5)
	handle.Color = Color3.fromRGB(40, 42, 48)
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.Massless = true
	handle.CFrame = CFrame.new(0, 0, 0)
	handle.Parent = tool
	local function tpart(name, size, offset, color, mat, shape)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
		p.CanCollide = false
		p.Massless = true
		if shape then p.Shape = shape end
		p.CFrame = CFrame.new(offset)
		p.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	if toolId == "foam" then
		tpart("Lance", Vector3.new(0.2, 0.2, 2.4), Vector3.new(0, 0.12, -1.7), C.metal, Enum.Material.Metal)
		tpart("Nozzle", Vector3.new(0.55, 0.55, 0.7), Vector3.new(0, 0.12, -3.0), accent, Enum.Material.Metal, Enum.PartType.Cylinder)
		local bs = 0.85 + tier * 0.24
		tpart("FoamBottle", Vector3.new(0.95 * bs, 1.35 * bs, 0.95 * bs), Vector3.new(0, -0.95 * bs, -1.15),
			Color3.fromRGB(242, 247, 251), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		tpart("BottleBand", Vector3.new(1.0 * bs, 0.4 * bs, 1.0 * bs), Vector3.new(0, -0.95 * bs, -1.15),
			accent, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	elseif toolId == "rinse" then
		tpart("Lance", Vector3.new(0.18, 0.18, 2.9), Vector3.new(0, 0.1, -1.95), C.metal, Enum.Material.Metal)
		tpart("FanTip", Vector3.new(0.85, 0.3, 0.55), Vector3.new(0, 0.1, -3.55), accent, Enum.Material.Metal)
		tpart("Grip", Vector3.new(0.5, 1.0, 0.5), Vector3.new(0, -0.55, 0.25), accent, Enum.Material.Rubber)
	elseif toolId == "mitt" then
		local mittColors = { Color3.fromRGB(120, 190, 220), Color3.fromRGB(90, 200, 140),
			Color3.fromRGB(240, 200, 70), Color3.fromRGB(200, 120, 220) }
		local mc = mittColors[math.min(4, tier + 1)]
		local s = 1 + tier * 0.13
		for i = 0, 6 do
			local a = i * 0.9
			tpart("MittPile", Vector3.new(0.85 * s, 0.85 * s, 0.85 * s),
				Vector3.new(math.cos(a) * 0.42 * s, math.sin(a) * 0.42 * s, -1.15 - (i % 2) * 0.35),
				mc, Enum.Material.Fabric, Enum.PartType.Ball)
		end
		tpart("MittCuff", Vector3.new(0.95, 0.95, 0.7), Vector3.new(0, 0, -0.35), accent, Enum.Material.Fabric, Enum.PartType.Cylinder)
	elseif toolId == "dry" or toolId == "wipe" then
		local tc = toolId == "dry" and Color3.fromRGB(240, 200, 70) or Color3.fromRGB(150, 210, 235)
		local s = 1 + tier * 0.12
		tpart("Towel", Vector3.new(1.7 * s, 0.42, 1.9 * s), Vector3.new(0, 0, -1.25), tc, Enum.Material.Fabric)
		tpart("TowelFold", Vector3.new(1.7 * s, 0.3, 0.7), Vector3.new(0, 0.32, -1.7),
			Color3.new(tc.R * 0.85, tc.G * 0.85, tc.B * 0.85), Enum.Material.Fabric)
	elseif toolId == "clay" then
		tpart("ClayPad", Vector3.new(1.25, 0.4, 1.55), Vector3.new(0, 0, -1.2), accent, Enum.Material.SmoothPlastic)
		tpart("ClayBar", Vector3.new(0.95, 0.34, 1.2), Vector3.new(0, -0.36, -1.2),
			Color3.fromRGB(90, 150, 220), Enum.Material.SmoothPlastic)
	elseif toolId == "polish" then
		tpart("PolisherBody", Vector3.new(0.95, 0.95, 2.1), Vector3.new(0, 0.25, -1.2), accent, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		tpart("PolishDisc", Vector3.new(1.65 + tier * 0.16, 0.34, 1.65 + tier * 0.16), Vector3.new(0, -0.42, -2.0),
			Color3.fromRGB(246, 246, 242), Enum.Material.Fabric, Enum.PartType.Cylinder)
		tpart("PolishPad", Vector3.new(1.5 + tier * 0.16, 0.22, 1.5 + tier * 0.16), Vector3.new(0, -0.66, -2.0),
			Color3.fromRGB(220, 120, 60), Enum.Material.Fabric, Enum.PartType.Cylinder)
	elseif toolId == "wax" then
		tpart("WaxPad", Vector3.new(1.45, 0.42, 1.45), Vector3.new(0, -0.2, -1.35),
			Color3.fromRGB(250, 238, 200), Enum.Material.Fabric, Enum.PartType.Cylinder)
		tpart("WaxTin", Vector3.new(1.15, 0.55, 1.15), Vector3.new(0, 0.45, -0.55), accent, Enum.Material.Metal, Enum.PartType.Cylinder)
	elseif toolId == "wheel" then
		tpart("BrushHead", Vector3.new(0.75, 0.75, 1.7), Vector3.new(0, 0, -1.7), accent, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		for i = 0, 7 do
			local a = i * math.pi / 4
			tpart("Bristle", Vector3.new(0.3, 0.3, 1.5),
				Vector3.new(math.cos(a) * 0.48, math.sin(a) * 0.48, -1.7),
				Color3.fromRGB(52, 52, 58), Enum.Material.Rubber, Enum.PartType.Ball)
		end
	elseif toolId == "vacuum" then
		tpart("VacNozzle", Vector3.new(1.7, 0.55, 1.1), Vector3.new(0, -0.15, -1.85), accent, Enum.Material.SmoothPlastic)
		tpart("VacTube", Vector3.new(0.5, 0.5, 1.9), Vector3.new(0, 0.15, -0.75), Color3.fromRGB(40, 40, 46), Enum.Material.Rubber, Enum.PartType.Cylinder)
		tpart("VacHoseStub", Vector3.new(0.62, 0.62, 1.1), Vector3.new(0, 0.5, 0.75), Color3.fromRGB(40, 40, 46), Enum.Material.Rubber, Enum.PartType.Cylinder)
	end
	-- R9 TOOL ORIGIN: client spray FX starts at this Attachment =
	-- foam/rinse lance nozzle, mitt/towel/pad contact face.
	local tipOffsets = { foam = Vector3.new(0, 0.12, -3.35), rinse = Vector3.new(0, 0.1, -3.85),
		mitt = Vector3.new(0, 0, -1.95), dry = Vector3.new(0, 0, -2.2), wipe = Vector3.new(0, 0, -2.2),
		clay = Vector3.new(0, -0.2, -2.0), polish = Vector3.new(0, -0.66, -2.0),
		wax = Vector3.new(0, -0.2, -2.1), wheel = Vector3.new(0, 0, -2.6),
		vacuum = Vector3.new(0, -0.15, -2.4) }
	local tipAtt = Instance.new("Attachment")
	tipAtt.Name = "Tip"
	tipAtt.Position = tipOffsets[toolId] or Vector3.new(0, 0, -2)
	tipAtt.Parent = handle
	tool.Parent = backpack
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then pcall(function() hum:EquipTool(tool) end) end
	end
end

---------------------------------------------------------------- STATE
local progressionState -- round 6, defined after broadcastState
local lastSeasonalSyncAt = 0
sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = playerData[player]
	if not d then return end
	if syncSeasonalDecor and tick() - lastSeasonalSyncAt > 2 then
		lastSeasonalSyncAt = tick(); syncSeasonalDecor()
	end
	d.lastStateAt = tick()
	local jobs = {}
	for _, tpl in ipairs(templateOrder) do
		local def = tpl.def
		local saved = d.saved[def.id]
		jobs[#jobs + 1] = { id = def.id, name = def.name, tier = def.tier, level = def.level,
			pay = def.pay, estMinutes = def.estMinutes, finishPct = def.finishPct,
			site = def.site, cars = #def.cars, savedPct = saved and saved.pct or nil,
			}
	end
	local tools = {}
	for _, id in ipairs(TOOL_ORDER) do
		local st = toolStats(d, id)
		tools[#tools + 1] = { id = id, name = st.name, key = st.key, radius = st.radius, tier = st.tier }
	end
	local upgrades = {}
	for _, u in ipairs(UPGRADES) do
		local tier = d.upgrades[u.id] or 0
		upgrades[#upgrades + 1] = { id = u.id, name = u.name, desc = u.desc, tier = tier,
			maxTier = #u.prices, price = u.prices[tier + 1] }
	end
	local active = nil
	if d.active then
		local inst = d.active
		checkSpots(player, inst)
		local pct = jobPctOf(inst)
		local nextCounts = {}
		local remaining = {}
		-- Always sampled: on-site trail/marker target the NEAREST
		-- unfinished node, never job.pos (entry sign). Client pool
		-- markers still only render these at pct >= 78.
		do
			local stride = math.max(1, math.floor(#inst.nodes / 220))
			for i, n in ipairs(inst.nodes) do
				if n.stage < #inst.tpl.panels[n.p].seq and i % stride == 0 then
					local wp = n.pos + Vector3.new(inst.offX, 0, inst.offZ)
					remaining[#remaining + 1] = { x = wp.X, y = wp.Y, z = wp.Z }
				end
			end
		end
		for _, n in ipairs(inst.nodes) do
			local nxt = inst.tpl.panels[n.p].seq[n.stage + 1]
			if nxt then nextCounts[nxt] = (nextCounts[nxt] or 0) + 1 end
		end
		active = { id = inst.tpl.def.id, name = inst.tpl.def.name, tier = inst.tpl.def.tier,
			pct = pct, finishPct = inst.tpl.def.finishPct, zones = zonePcts(inst),
			spots = spotCount(inst), nextCounts = nextCounts, remaining = remaining,
			pos = { x = inst.signWorld.X, z = inst.signWorld.Z } }
	end
	R.StateUpdate:FireClient(player, {
		coins = d.coins, level = d.level, xp = d.xp, xpNext = xpForNext(d.level),
		tool = d.tool, tools = tools, upgrades = upgrades, jobs = jobs, job = active,
		location = d.location,
		site = d.active and { slot = d.active.slot, jobId = d.active.tpl.def.id } or nil,
		hubPos = { x = CONFIG.HubSpawn.X, z = CONFIG.HubSpawn.Z },
		shopPos = { x = CONFIG.ShopPos.X, z = CONFIG.ShopPos.Z },
		spigotPos = d.active and { x = d.active.offX + 34, z = d.active.offZ + 18 } or nil,
		tank = math.floor(d.tank), tankMax = TANK_MAX[d.upgrades.tank or 0],
		lastFinish = d.lastFinish,
		sound = { volume = d.soundVolume, muted = d.soundMuted },
		goal = nextGoal(d), jobsDone = d.jobsDone, tipFinishes = d.tipFinishes,
		settings = d.settings,
		queue = queueInfo(player), capacity = capacityInfo(),
		vehicle = vehicle.stateFor(player), coop = coopStateFor(player),
		progression = progressionState(d),
		achievements = achievementsState(d), ambience = ambienceState(),
		fresh = d.jobsDone == 0 and next(d.saved) == nil,
		crew = d.crew or {},
		workerDefs = CONFIG.workerDefsState(d, d.active),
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
			warn("[state-safety] Car sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = (function() local ok, rows = pcall(function() local rows = {} for _, tpl in ipairs(templateOrder) do local def = tpl.def rows[#rows+1] = { id = def.id, name = def.name, tier = def.tier, level = def.level, pay = def.pay, estMinutes = def.estMinutes, finishPct = def.finishPct, site = def.site, cars = #def.cars } end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), shifts = {}, job = nil, location = "hub", jobsDone = 0,
				tiers = {}, prices = {}, owned = {}, upgrades = {}, upgradeDefs = {},
				tools = {}, workers = {}, workerDefs = {}, palette = {},
				settings = {}, sound = {}, soundVol = 0.8, soundMute = false,
				seasonal = { enabled = false, name = "" }, seasonal2 = { enabled = false, name = "" },
				coop = { enabled = false, members = {}, candidates = {}, roster = {}, crew = 0, maxCrew = 0 },
				hubPos = { x = 0, z = 62 }, shopPos = { x = 0, z = 0 },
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
vehicle.sendState = function(player) sendState(player) end
vehicle.restoreSpeed = function(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and not vehicle.byPlayer[player] then hum.WalkSpeed = 16 end
end
broadcastState = function()
	for _, player in ipairs(Players:GetPlayers()) do sendState(player) end
end
---------------------------------------------------------------- PROGRESSION (round 6)
-- Prestige (rebirth): Lv 15 gate, resets level/XP only, +2% finish
-- pay per prestige (cap 10). Contracts daily 3 jobs +350 / weekly
-- 12 +1750 UTC once per period. Car Show Season framework flag OFF;
-- enabled: 10 jobs pays +2500 once.
local CONTRACTS = { dailyNeed = 3, dailyReward = 350,
	weeklyNeed = 12, weeklyReward = 1750,
	seasonalNeed = 10, seasonalReward = 2500 }
local function utcDay() return math.floor(os.time() / 86400) end
local function utcWeek() return math.floor(utcDay() / 7) end
local function ensureContracts(d)
	d.contracts = d.contracts or defaultContracts()
	local day, week = utcDay(), utcWeek()
	if d.contracts.dailyDay ~= day then
		d.contracts.dailyDay = day; d.contracts.dailyJobs = 0
		d.contracts.dailyClaimed = false
	end
	if d.contracts.weeklyWeek ~= week then
		d.contracts.weeklyWeek = week; d.contracts.weeklyJobs = 0
		d.contracts.weeklyClaimed = false
	end
	d.seasonal = d.seasonal or { id = "", jobs = 0, claimed = false }
	if seasonalEnabled()
			and d.seasonal.id ~= CONFIG.Progression.SeasonalName then
		d.seasonal = { id = CONFIG.Progression.SeasonalName, jobs = 0, claimed = false }
	end
end
local function prestigeMult(d)
	if not CONFIG.Progression.PrestigeEnabled then return 1 end
	return 1 + math.min(d.prestige or 0, CONFIG.Progression.PrestigeMax)
		* CONFIG.Progression.PrestigePayPer
end
progressionState = function(d)
	ensureContracts(d)
	return {
		prestige = d.prestige or 0, prestigeMax = CONFIG.Progression.PrestigeMax,
		prestigeLevel = CONFIG.Progression.PrestigeLevel,
		prestigePayPct = math.floor((prestigeMult(d) - 1) * 100 + 0.5),
		canPrestige = CONFIG.Progression.PrestigeEnabled
			and d.level >= CONFIG.Progression.PrestigeLevel
			and (d.prestige or 0) < CONFIG.Progression.PrestigeMax
			and not d.active,
		daily = { jobs = d.contracts.dailyJobs, need = CONTRACTS.dailyNeed,
			reward = CONTRACTS.dailyReward, claimed = d.contracts.dailyClaimed },
		weekly = { jobs = d.contracts.weeklyJobs, need = CONTRACTS.weeklyNeed,
			reward = CONTRACTS.weeklyReward, claimed = d.contracts.weeklyClaimed },
		seasonal = { enabled = seasonalEnabled(),
			name = CONFIG.Progression.SeasonalName,
			jobs = d.seasonal.jobs, need = CONTRACTS.seasonalNeed,
			reward = CONTRACTS.seasonalReward, claimed = d.seasonal.claimed },
		seasonal2 = { enabled = seasonal2Enabled(),
			name = CONFIG.Progression.Seasonal2Name },
	}
end
local function recordContractJob(player)
	local d = playerData[player]
	if not d or not CONFIG.Progression.ContractsEnabled then return 0 end
	ensureContracts(d)
	local bonus = 0
	d.contracts.dailyJobs = math.min(CONTRACTS.dailyNeed, d.contracts.dailyJobs + 1)
	d.contracts.weeklyJobs = math.min(CONTRACTS.weeklyNeed, d.contracts.weeklyJobs + 1)
	if not d.contracts.dailyClaimed
			and d.contracts.dailyJobs >= CONTRACTS.dailyNeed then
		d.contracts.dailyClaimed = true -- set before coins: no double-pay
		bonus += CONTRACTS.dailyReward
		toast(player, string.format("DAILY CONTRACT DONE: %d cars today (+%d coins).",
			CONTRACTS.dailyNeed, CONTRACTS.dailyReward))
	end
	if not d.contracts.weeklyClaimed
			and d.contracts.weeklyJobs >= CONTRACTS.weeklyNeed then
		d.contracts.weeklyClaimed = true
		bonus += CONTRACTS.weeklyReward
		toast(player, string.format("WEEKLY CONTRACT DONE: %d cars this week (+%d coins).",
			CONTRACTS.weeklyNeed, CONTRACTS.weeklyReward))
	end
	if seasonalEnabled() and not d.seasonal.claimed then
		d.seasonal.jobs = math.min(CONTRACTS.seasonalNeed, d.seasonal.jobs + 1)
		if d.seasonal.jobs >= CONTRACTS.seasonalNeed then
			d.seasonal.claimed = true
			bonus += CONTRACTS.seasonalReward
			toast(player, string.format("%s COMPLETE: %d cars (+%d coins)!",
				string.upper(CONFIG.Progression.SeasonalName),
				CONTRACTS.seasonalNeed, CONTRACTS.seasonalReward))
		end
	end
	if bonus > 0 then d.coins += bonus end
	return bonus
end
sendPanelInit = function(player, inst)
	local coopPayload = nil
	local snapStages = nil
	if coopEnabled() then
		coopInit(inst)
		snapStages = inst.coopSnapshotStages
		coopPayload = { snapshotSeq = inst.coopSnapshotSeq, seq = inst.coopSeq,
			log = inst.coopLog, compactions = inst.coopCompactions }
	end
	local panels = {}
	for _, p in ipairs(inst.tpl.panels) do
		-- per-panel stage string for resume-accurate mask seeding
		local grid = {}
		for i = 1, p.cols * p.rows do grid[i] = "x" end
		for i = p.nodeStart, p.nodeEnd do
			local n = inst.nodes[i]
			local col = math.clamp(math.floor((n.du + p.w / 2) / p.w * p.cols), 0, p.cols - 1)
			local row = math.clamp(math.floor((n.dv + p.h / 2) / p.h * p.rows), 0, p.rows - 1)
			if snapStages then
				grid[row * p.cols + col + 1] = string.sub(snapStages, i, i)
			else
				grid[row * p.cols + col + 1] = n.spot and string.char(65 + n.stage) or tostring(n.stage)
			end
		end
		local chars = grid
		local center = p.center + Vector3.new(inst.offX, 0, inst.offZ)
		panels[#panels + 1] = { id = p.id, name = p.name, zone = p.zone, kind = p.kind,
			seq = p.seq, cx = center.X, cy = center.Y, cz = center.Z,
			rx = p.right.X, ry = p.right.Y, rz = p.right.Z,
			ux = p.up.X, uy = p.up.Y, uz = p.up.Z,
			w = p.w, h = p.h, cols = p.cols, rows = p.rows,
			seed = p.seed, dirt = p.dirt, stages = table.concat(chars),
			nodeStart = p.nodeStart, nodeEnd = p.nodeEnd }
	end
	R.PanelInit:FireClient(player, { jobId = inst.tpl.def.id, panels = panels, coop = coopPayload })
end

---------------------------------------------------------------- JOB FLOW
local slotsUsed = {}
local function allocSlot()
	for slot = 1, 32 do
		if not slotsUsed[slot] then slotsUsed[slot] = true; return slot end
	end
	return nil
end
local function slotCenter(slot)
	local col = (slot - 1) % 8
	local row = math.floor((slot - 1) / 8)
	return 2400 + col * 1000, 2400 + row * 1000
end
local function teleport(player, pos)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp then hrp.CFrame = CFrame.new(pos) end
end
local function teardownInst(inst)
	if inst.folder then inst.folder:Destroy() end
	slotsUsed[inst.slot] = nil
	for i = #refillPoints, 1, -1 do
		local rp = refillPoints[i]
		if rp.inst == inst or (not rp.inst and rp.owner == inst.owner) then
			table.remove(refillPoints, i)
		end
	end
end
local function teardownSite(player)
	local d = playerData[player]
	if not d or not d.active then return end
	local inst = d.active
	d.active = nil
	d.location = "hub"
	R.PanelClear:FireClient(player)
	teardownInst(inst)
	processQueue() -- a freed spot admits the queue head immediately
end
local function transitionBlocked(player, d)
	local now = tick()
	if d.transitioning or (d.lastTransitionAt and now - d.lastTransitionAt < CONFIG.TransitionCooldown) then
		if not d.transitionToastAt or now - d.transitionToastAt > 3 then
			d.transitionToastAt = now
			toast(player, "One sec - the shop is moving cars around.")
		end
		return true
	end
	d.lastTransitionAt = now
	return false
end

---------------------------------------------------------------- CO-OP FLOW
coopLeave = function(player, finished, removing)
	local d = playerData[player]
	local inst = d and d.active
	if not inst then return false end
	local members = {}
	for member in pairs(inst.members or { [player] = true }) do members[#members + 1] = member end
	if finished then
		-- owner finished: caller already paid everyone; clear + teardown once
		for _, member in ipairs(members) do
			local md = playerData[member]
			if md then
				md.active = nil; md.location = "hub"; md.coopStash = nil
				R.PanelClear:FireClient(member)
				teleport(member, CONFIG.HubSpawn)
			end
		end
		teardownInst(inst)
		processQueue()
		return true
	end
	if inst.owner ~= player then
		-- partner detach: site stays, stash restored (shared progress
		-- never overwrites the partner's own saved copy)
		inst.members[player] = nil
		d.active = nil; d.location = "hub"
		if d.coopStash then d.saved[inst.tpl.def.id] = d.coopStash.saved; d.coopStash = nil end
		R.PanelClear:FireClient(player)
		if not removing then teleport(player, CONFIG.HubSpawn) end
		savePlayer(player, true)
		if inst.owner and playerData[inst.owner] then
			toast(inst.owner, player.Name .. " left the crew - the car stays with you.")
			sendState(inst.owner)
		end
		if not removing then sendState(player) end
		return true
	end
	-- owner leaves with a partner: promote partner, site stays
	local partner = nil
	for member in pairs(inst.members or {}) do if member ~= player then partner = member end end
	if not partner then return false end
	inst.members[player] = nil
	d.active = nil; d.location = "hub"
	d.saved[inst.tpl.def.id] = nil -- shared progress now belongs to partner
	d.coopStash = nil
	inst.owner = partner
	local pd = playerData[partner]
	if pd then pd.coopStash = nil end
	for _, rp in ipairs(refillPoints) do if rp.inst == inst then rp.owner = partner end end
	-- site customer celebration now follows the promoted owner
	for _, n in ipairs(npcs) do if n.owner == player then n.owner = partner end end
	R.PanelClear:FireClient(player)
	if not removing then teleport(player, CONFIG.HubSpawn) end
	savePlayer(player, true)
	toast(partner, player.Name .. " left - you are crew lead now. Finish or leave when ready; progress saves to you.")
	sendState(partner)
	if not removing then sendState(player) end
	return true
end
-- ROUND 7 real invite flow: picker sends an explicit name (nil =
-- legacy placeholder kept only for old clients, still fully validated).
-- Anti-spam: cooldown + one outgoing + one pending per target; spam
-- toasts are throttled so 20 clicks cannot flood either player.
local function coopSpamToast(player, d, msg)
	if tick() - (d.lastCoopToastAt or 0) < 2 then return end
	d.lastCoopToastAt = tick()
	toast(player, msg)
end
coopInviteFn = function(player, targetName)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastCoopInviteAt or 0) < CONFIG.Coop.InviteCooldown then
		coopSpamToast(player, d, "One sec - invites have a short cooldown.")
		return
	end
	d.lastCoopInviteAt = tick()
	if not coopEnabled() then toast(player, "Co-op is off right now - solo detailing only."); return end
	purgeCoopInvites()
	local inst = d.active
	if not inst or inst.owner ~= player then
		toast(player, "Start a job first - the crew lead invites from the site.")
		return
	end
	if inst.finishing then toast(player, "This job is finishing - invite on the next car."); return end
	if crewCount(inst) >= CONFIG.Coop.MaxCrew then
		toast(player, "Crew is full (" .. CONFIG.Coop.MaxCrew .. "/" .. CONFIG.Coop.MaxCrew .. ").")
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
		for _, pl in ipairs(Players:GetPlayers()) do
			if pl.Name == targetName then target = pl end
		end
		if not target then toast(player, "No player named " .. targetName .. " here."); return end
	else
		for _, pl in ipairs(Players:GetPlayers()) do
			local pd = playerData[pl]
			if pl ~= player and pd and not pd.active and not vehicle.byPlayer[pl]
				and pd.level >= inst.tpl.def.level and not coopInvites[pl] then
				target = pl; break
			end
		end
		if not target then toast(player, "Nobody eligible at the hub to invite right now."); return end
	end
	local td = playerData[target]
	if not td then toast(player, target.Name .. " is still joining - try again in a moment."); return end
	if td.active then toast(player, target.Name .. " is already on a job."); return end
	if vehicle.byPlayer[target] then
		toast(player, "The runabout is a parked display."); return
	end
	if td.level < inst.tpl.def.level then
		toast(player, target.Name .. " needs level " .. inst.tpl.def.level .. " for this job."); return
	end
	if coopInvites[target] then
		toast(player, target.Name .. " already has a crew invite pending."); return
	end
	coopInvites[target] = { from = player, inst = inst,
		expires = tick() + CONFIG.Coop.InviteExpireSeconds }
	toast(player, "Crew invite sent to " .. target.Name .. " - equal pay split, expires in "
		.. CONFIG.Coop.InviteExpireSeconds .. "s.")
	toast(target, player.Name .. " invited you to crew on " .. inst.tpl.def.name
		.. " - ACCEPT or DECLINE in the CREW panel (equal split, "
		.. CONFIG.Coop.InviteExpireSeconds .. "s).")
	sendState(target); sendState(player)
end
coopRespondFn = function(player, accept)
	local d = playerData[player]
	if not d then return end
	if accept ~= true and accept ~= false then
		coopSpamToast(player, d, "Use ACCEPT or DECLINE in the CREW panel.")
		return
	end
	if tick() - (d.lastCoopRespondAt or 0) < CONFIG.Coop.RespondCooldown then return end
	d.lastCoopRespondAt = tick()
	local inv = coopInvites[player]
	coopInvites[player] = nil -- one-shot, whatever happens next
	if not inv then
		toast(player, "No crew invite pending.")
		sendState(player); return
	end
	if tick() >= inv.expires then
		toast(player, "That crew invite expired - ask for a fresh one.")
		if playerData[inv.from] then
			toast(inv.from, "Your crew invite to " .. player.Name .. " expired.")
			sendState(inv.from)
		end
		sendState(player); return
	end
	if accept == false then
		toast(player, "Declined " .. inv.from.Name .. "'s crew invite.")
		if playerData[inv.from] then
			toast(inv.from, player.Name .. " declined the crew invite.")
			sendState(inv.from)
		end
		sendState(player); return
	end
	local inst = inv.inst
	if inst.finishing then
		toast(player, "That crew just finished - ask for a fresh invite.")
		sendState(player); return
	end
	local ownerData = playerData[inv.from]
	if not coopEnabled() or not ownerData or ownerData.active ~= inst or inst.owner ~= inv.from then
		toast(player, "That crew job is gone.")
		sendState(player); return
	end
	if d.active then
		toast(player, "Finish or leave your current job before joining a crew.")
		sendState(player); return
	end
	if vehicle.byPlayer[player] then
		toast(player, "The runabout is a parked display.")
		sendState(player); return
	end
	if d.level < inst.tpl.def.level then
		toast(player, "Level " .. inst.tpl.def.level .. " required for this job.")
		sendState(player); return
	end
	if crewCount(inst) >= CONFIG.Coop.MaxCrew then
		toast(player, "Crew is already full.")
		sendState(player); return
	end
	coopInit(inst)
	d.coopStash = { saved = d.saved[inst.tpl.def.id] }
	removeFromQueue(player)
	inst.members = inst.members or { [inst.owner] = true }
	inst.members[player] = true
	inst.contrib = inst.contrib or {}
	inst.contrib[player] = inst.contrib[player] or 0
	d.active = inst
	d.location = "site"
	d.lastFinish = nil
	d.milestones = {}
	local pct = jobPctOf(inst)
	for _, ms in ipairs({ 25, 50, 75, 90 }) do if pct >= ms then d.milestones[ms] = true end end
	teleport(player, inst.entryWorld + Vector3.new(4, 0, 4))
	sendPanelInit(player, inst) -- snapshot stages + bounded stroke log
	toast(player, string.format("Crewed up on %s at %.1f%% - same car, same masks, equal split. Crew lead finishes.", inst.tpl.def.name, pct))
	toast(inv.from, player.Name .. " joined your crew!")
	stateToMembers(inst)
end
-- CREW panel LEAVE/CANCEL: cancels a pending outgoing invite, or
-- leaves a 2-person crew (partner detaches / owner promotes, exactly
-- like LeaveJob). Solo owner is told to use Return to shop instead,
-- so this button can never silently abandon a saved job.
coopLeaveFn = function(player)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastCoopLeaveAt or 0) < CONFIG.Coop.LeaveCooldown then return end
	d.lastCoopLeaveAt = tick()
	if not coopEnabled() then toast(player, "Co-op is off right now."); return end
	purgeCoopInvites()
	local outTarget, outInv = coopOutgoingFor(player)
	if outTarget and outInv then
		coopInvites[outTarget] = nil
		toast(player, "Cancelled the crew invite to " .. outTarget.Name .. ".")
		if playerData[outTarget] then
			toast(outTarget, player.Name .. " cancelled the crew invite.")
			sendState(outTarget)
		end
		sendState(player); return
	end
	local inst = d.active
	if inst and crewCount(inst) > 1 then
		local wasOwner = inst.owner == player
		local pct = jobPctOf(inst)
		coopLeave(player, false)
		toast(player, wasOwner and "Crew lead handed over - the car stays on site."
			or string.format("Left the crew at %.1f%% - your own saved copy is untouched.", pct))
		return
	end
	toast(player, inst and "Solo job: use Return to shop to leave (progress saves)."
		or "No crew to leave - start a job, then invite from the CREW panel.")
	sendState(player)
end
takeJob = function(player, jobId, fromQueue)
	local d = playerData[player]
	local tpl = templates[jobId]
	if not d then return end
	if vehicle.byPlayer[player] then toast(player, "The runabout is a parked display."); return end
	if not tpl then toast(player, "That job is not available - pick another in TAKE A JOB."); return end
	if d.active then toast(player, "Finish or leave your current job first (Return to shop button)."); return end
	if d.level < tpl.def.level then
		toast(player, "Level " .. tpl.def.level .. " required for " .. tpl.def.name)
		return
	end
	if not fromQueue then
		local qi = queueIndex(player)
		if qi and siteQueue[qi].id == jobId then
			removeFromQueue(player)
			for _, e in ipairs(siteQueue) do sendState(e.player) end -- positions shifted
			toast(player, "Left the line for " .. tpl.def.name .. " - pick any job in TAKE A JOB.")
			sendState(player); return
		end
		if not canAdmit(tpl.def.tier) then
			enqueue(player, jobId, tpl.def.tier, tpl.def.name); return
		end
	end
	removeFromQueue(player) -- admitted (directly or from queue): no longer waiting
	if not fromQueue and transitionBlocked(player, d) then return end
	if fromQueue then d.lastTransitionAt = tick() end
	d.transitioning = true
	local slot = allocSlot()
	if not slot then d.transitioning = false -- Crew D: was stuck true, blocking every later take/leave/finish
		toast(player, "All detail bays are busy - try again in a moment."); return end
	local offX, offZ = slotCenter(slot)
	local folder = Instance.new("Folder")
	folder.Name = "Site_" .. slot .. "_" .. jobId
	folder.Parent = worldRoot
	local partsBefore = partCount
	local refillBefore = #refillPoints
	local prevWorld = world
	world = folder
	setOff(offX, offZ)
	SITE_BUILDERS[tpl.def.site](folder, tpl.def, player)
	for _, carSpec in ipairs(tpl.def.cars) do makeCar(folder, carSpec) end
	-- job sign + customer at the entry
	local info = SITE_INFO[tpl.def.site]
	for _, px in ipairs({ info.signPos.X - 7, info.signPos.X + 7 }) do
		box(folder, px, 3.2, info.signPos.Z, 0.75, 6.4, 0.75, C.woodDark, Enum.Material.Wood, 0,
			{ name = "JobSignPost", collide = true, shadow = true })
	end
	sign(folder, info.signPos.X, 7.4, info.signPos.Z, 21, 4.4, 180, tpl.def.name,
		(tpl.def.tier == "quick" and "QUICK" or "BIG") .. " - finish at " .. tpl.def.finishPct .. "%",
		tpl.def.tier == "quick" and Color3.fromRGB(28, 84, 60) or Color3.fromRGB(120, 64, 28))
	makePerson(folder, info.signPos.X - 10, info.signPos.Z + 3, 195,
		Color3.fromRGB(90, 130, 190), Color3.fromRGB(60, 62, 70),
		Color3.fromRGB(232, 190, 160), Color3.fromRGB(44, 34, 28), "SiteCustomer",
		{ role = "siteCustomer", owner = player,
			line = tpl.def.tier == "big" and "Take your time - make them perfect."
				or "Quick wash, please - no spots!",
			celebrateLine = "Look at that shine!" })
	setOff(0, 0)
	world = prevWorld
	-- instance nodes (clone stages; resume exact if saved)
	local nodes = {}
	for i, tn in ipairs(tpl.nodes) do
		nodes[i] = { p = tn.p, du = tn.du, dv = tn.dv, pos = tn.pos,
			stage = 0, prog = 0, spot = false, wetAt = nil }
	end
	local resumed = false
	local saved = d.saved[jobId]
	if saved and saved.v == CONFIG.SaveSurfaceVersion then
		resumed = decodeStages(nodes, saved.stages)
	end
	local inst = { tpl = tpl, nodes = nodes, folder = folder, slot = slot,
		-- who already earned a wage on the resumed progress (resume
		-- cannot dodge it); fresh job = nobody yet
		workerCleared = (resumed and saved)
			and CONFIG.cleanWorkerCleared(saved.workerCleared) or {},
		owner = player, members = { [player] = true }, contrib = { [player] = 0 },
		offX = offX, offZ = offZ,
		signWorld = Vector3.new(info.signPos.X + offX, 4, info.signPos.Z + offZ),
		entryWorld = Vector3.new(info.entry.X + offX, info.entry.Y, info.entry.Z + offZ),
		spotToastAt = nil }
	d.active = inst
	for i = refillBefore + 1, #refillPoints do refillPoints[i].inst = inst end
	if coopEnabled() then coopInit(inst) end
	d.milestones = {}
	local startPct = jobPctOf(inst)
	for _, ms in ipairs({ 25, 50, 75, 90 }) do
		if startPct >= ms then d.milestones[ms] = true end
	end
	d.location = "site"
	d.lastFinish = nil
	print(string.format("SITESTATS job=%s slot=%d parts=%d nodes=%d resumed=%s",
		jobId, slot, partCount - partsBefore, #nodes, tostring(resumed)))
	if partCount - partsBefore > CONFIG.PartBudgetSite then
		print("PARTBUDGET WARNING site " .. jobId .. " " .. (partCount - partsBefore))
	end
	teleport(player, inst.entryWorld)
	sendPanelInit(player, inst)
	sendState(player)
	d.transitioning = false
	if resumed then
		toast(player, string.format("Resumed %s at %.1f%% - pick up the stage order where you left it (foam, mitt, rinse, dry).", tpl.def.name, startPct))
	elseif d.jobsDone == 0 and hintOnce(player, "firstJob",
		"First job! HOLD LEFT MOUSE to foam the whole car white, then mitt, rinse, dry - in that order. Keys 1-0 / wheel switch tools.") then
		-- hint toast above is the start message this once
	else
		toast(player, "Started " .. tpl.def.name .. " - HOLD LEFT MOUSE to foam first, then mitt, rinse, dry. Keys 1-0 / wheel switch tools.")
	end
end
leaveJobFn = function(player)
	local d = playerData[player]
	if not d then return end
	if not d.active then toast(player, "No job running - TAKE A JOB (top-right) to start one."); return end
	if transitionBlocked(player, d) then return end
	local pct = jobPctOf(d.active)
	if crewCount(d.active) > 1 or d.active.owner ~= player then
		local wasOwner = d.active.owner == player
		coopLeave(player, false)
		toast(player, wasOwner and "Crew lead handed over - the car stays on site."
			or string.format("Left the crew at %.1f%% - your own saved copy is untouched.", pct))
		return
	end
	savePlayer(player, true)
	local name = d.active.tpl.def.name
	teardownSite(player)
	teleport(player, CONFIG.HubSpawn)
	sendState(player)
	toast(player, string.format("Back at the shop. %s saved at %.1f%%.", name, pct))
end
local function finishJob(player)
	local d = playerData[player]
	if not d then return end
	if not d.active then toast(player, "No job running - TAKE A JOB (top-right) to start one."); return end
	if transitionBlocked(player, d) then return end
	local inst = d.active
	if inst.finishing then return end -- round 6: no double-pay on spam
	if inst.owner and inst.owner ~= player then
		toast(player, "Crew lead " .. inst.owner.Name .. " finishes the job - keep detailing!")
		return
	end
	local pct = jobPctOf(inst)
	local def = inst.tpl.def
	if pct < def.finishPct then
		toast(player, string.format("Not yet - %.1f%% done, need %.1f%% to finish.", pct, def.finishPct))
		return
	end
	local spots = spotCount(inst)
	local pay = def.pay * (0.55 + 0.45 * pct / 100)
	if pct >= 95 then pay *= 1.15 end -- tip
	pay *= math.max(0.9, 1 - spots * 0.002) -- water-spot penalty, capped
	pay = math.floor(pay + 0.5)
	local xpGain = math.floor(def.pay / 22 + pct / 4)
	-- equal split among crew present; remainder to crew lead so the
	-- shares sum exactly to the solo total (no coin inflation)
	inst.finishing = true -- locked before any coins move
	local members = {}
	for member in pairs(inst.members or { [player] = true }) do
		if playerData[member] then members[#members + 1] = member end
	end
	if #members == 0 then members = { player } end
	local share = math.floor(pay / #members)
	local remainder = pay - share * #members
	local ownerPayPre = math.floor((share + remainder) * prestigeMult(d))
	local wageDue, wageNames = CONFIG.crewWageDue(d, inst, ownerPayPre)
	local firstFinishers = {}
	local paidByMember = {}
	for _, member in ipairs(members) do
		local md = playerData[member]
		if md then
			local myPay = math.floor((share + (member == player and remainder or 0))
				* prestigeMult(md))
			if member == player then myPay -= wageDue end -- crew wages: owner only
			paidByMember[member] = myPay
			md.coins += myPay
			md.saved[def.id] = nil
			md.jobsDone += 1
			recordContractJob(member)
			if pct >= 95 then md.tipFinishes += 1 end
			local goalEarned = checkGoals(member)
			md.lastFinish = { name = def.name, pay = myPay, pct = pct, spots = spots,
				goal = goalEarned and goalEarned.label or nil }
			addXp(member, xpGain)
			if md.jobsDone == 1 then firstFinishers[#firstFinishers + 1] = member end
		end
	end
	if #members > 1 then coopLeave(player, true) else teardownSite(player) end
	teleport(player, CONFIG.HubSpawn)
	celebrateNpcs(nil, 3.5) -- hub cast reacts to the finished car
	for _, member in ipairs(members) do
		if playerData[member] then savePlayer(member, true); sendState(member) end
	end
	if #members > 1 then
		for _, member in ipairs(members) do
			toast(member, string.format("%s done at %.1f%% - crew split paid you %d coins (total %d%s).%s",
				def.name, pct, paidByMember[member] or 0, pay, pct >= 95 and ", tip included" or "",
				(member == player and wageDue > 0) and string.format(" Crew wages -%d (%s).",
					wageDue, table.concat(wageNames, ", ")) or ""))
		end
	else
		toast(player, string.format("%s done at %.1f%% - paid %d coins%s%s.", def.name, pct,
			paidByMember[player] or pay,
			pct >= 95 and " (tip included)" or "",
			wageDue > 0 and string.format(" Crew wages -%d (%s).", wageDue,
				table.concat(wageNames, ", ")) or ""))
	end
	for _, member in ipairs(firstFinishers) do
		local m = member
		task.delay(4.5, function()
			hintOnce(m, "firstFinish", "Paid! Open SHOP - a bigger mitt or tank makes the next car faster. TAKE A JOB for another job.")
		end)
	end
	if false then
		task.delay(4.5, function()
			hintOnce(player, "firstFinish", "Paid! Open SHOP - a bigger mitt or tank makes the next car faster. TAKE A JOB for another job.")
		end)
	end
end

---------------------------------------------------------------- TOOL APPLICATION
local function applyTool(player, hitPos, toolId)
	local d = playerData[player]
	if not d then return end
	if vehicle.byPlayer[player] then return end -- no detailing from the cab
	-- Round 4: NaN aim passed the reach check (NaN comparisons are
	-- false) and drained the tank; reject non-finite aim up front.
	if typeof(hitPos) ~= "Vector3" or hitPos.X ~= hitPos.X or hitPos.Y ~= hitPos.Y
		or hitPos.Z ~= hitPos.Z or math.abs(hitPos.X) >= 1e6 or math.abs(hitPos.Z) >= 1e6
		or type(toolId) ~= "string" or not TOOLS[toolId] then
		if d and (not d.badAimToastAt or tick() - d.badAimToastAt > 8) then
			d.badAimToastAt = tick()
			toast(player, "Pick a tool (1-0 / toolbar), then hold Left Mouse on a panel.")
		end
		return
	end
	if not d.active then
		if not d.noJobToastAt or tick() - d.noJobToastAt > 8 then
			d.noJobToastAt = tick()
			toast(player, "No car yet - TAKE A JOB (top-right) to start a job, then foam first.")
		end
		return
	end
	local stats = toolStats(d, toolId)
	if not stats then return end
	local now = tick()
	if now - d.lastToolAt < CONFIG.ToolMinInterval then return end
	d.lastToolAt = now
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	if (hrp.Position - hitPos).Magnitude > stats.reach + 3 then
		if not d.reachToastAt or now - d.reachToastAt > 8 then
			d.reachToastAt = now
			toast(player, "Too far - step closer to the panel (contact tools need arm's reach).")
		end
		return
	end
	if stats.water > 0 then
		if d.tank <= 0 then
			if not d.tankToastAt or now - d.tankToastAt > 6 then
				d.tankToastAt = now
				toast(player, "Tank empty - stand at the WATER spigot to refill.")
			end
			return
		end
		d.tank = math.max(0, d.tank - stats.water)
	end
	local inst = d.active
	checkSpots(player, inst)
	if coopEnabled() then
		-- quantize before the node loop so every crew mask stroke is
		-- the exact stroke the server scored
		hitPos = Vector3.new(math.floor(hitPos.X * 20 + 0.5) / 20,
			math.floor(hitPos.Y * 20 + 0.5) / 20,
			math.floor(hitPos.Z * 20 + 0.5) / 20)
	end
	local localHit = hitPos - Vector3.new(inst.offX, 0, inst.offZ)
	local radius = stats.radius
	local advanced, regressed, wrongHint = 0, 0, nil
	local panelsTouchedDone = {}
	local touched, finishedTouched = 0, 0
	for _, node in ipairs(inst.nodes) do
		local dx = node.pos.X - localHit.X
		local dy = node.pos.Y - localHit.Y
		local dz = node.pos.Z - localHit.Z
		local dist2 = dx * dx + dy * dy + dz * dz
		if dist2 <= radius * radius then
			touched += 1
			local seq = inst.tpl.panels[node.p].seq
			if node.stage >= #seq then finishedTouched += 1 end
			local nxt = seq[node.stage + 1]
			if nxt == toolId then
				local falloff = 1 - 0.5 * (math.sqrt(dist2) / radius)
				local power = stats.power * falloff
				if node.spot and toolId == "dry" then power *= 0.45 end
				node.prog += power
				if node.prog >= 1 then
					node.prog = 0
					node.stage += 1
					advanced += 1
					if node.stage >= #seq then panelsTouchedDone[node.p] = true end
					if toolId == "rinse" then node.wetAt = now end
					if toolId == "dry" or toolId == "clay" then
						node.spot = false
						node.wetAt = nil
					end
					if node.stage >= #seq then node.wetAt = nil; node.spot = false end
				end
			elseif toolId == "rinse" and node.stage == 1 and seq[1] == "foam" and (seq[2] == "mitt" or seq[2] == "wheel") then
				-- rinsing unscrubbed foam washes it off: back to dirty
				node.prog += stats.power * 0.8
				if node.prog >= 1 then
					node.prog = 0
					node.stage = 0
					regressed += 1
				end
			elseif nxt and not wrongHint then
				wrongHint = nxt
			end
		end
	end
	-- WAVE 2 verb feel: panel-complete pop (first time a panel's every
	-- node reaches the end of its sequence) + stage-transition cheer
	local panelPop, stageDoneTool = nil, nil
	if advanced > 0 then
		inst.panelsDone = inst.panelsDone or {}
		for pIdx in pairs(panelsTouchedDone) do
			if not inst.panelsDone[pIdx] then
				local panel = inst.tpl.panels[pIdx]
				local allDone = true
				for ni = panel.nodeStart, panel.nodeEnd do
					if inst.nodes[ni].stage < #panel.seq then allDone = false; break end
				end
				if allDone then inst.panelsDone[pIdx] = true; panelPop = panel.name end
			end
		end
		inst.stageCheered = inst.stageCheered or {}
		if not inst.stageCheered[toolId] then
			local anyLeft, anyDone = false, false
			for _, node in ipairs(inst.nodes) do
				local seq = inst.tpl.panels[node.p].seq
				if seq[node.stage + 1] == toolId then anyLeft = true end
				if node.stage > 0 and seq[node.stage] == toolId then anyDone = true end
			end
			if anyDone and not anyLeft then
				inst.stageCheered[toolId] = true; stageDoneTool = toolId
			end
		end
		if panelPop then celebrateNpcs(inst.owner or player, 1.6) end
		if stageDoneTool then
			celebrateNpcs(inst.owner or player, 2.2)
			toast(player, TOOLS[stageDoneTool].name .. " stage complete everywhere - next tool in the order!")
		end
	end
	if advanced > 0 then
		addXp(player, advanced * 0.012)
		hintOnce(player, "firstWork", "That's it - white foam on, then scrub it off with the mitt (key 2). Rinse (3), dry (4). Watch the % climb.")
		local pctNow = jobPctOf(inst)
		for _, ms in ipairs({ 25, 50, 75, 90 }) do
			if pctNow >= ms and not (d.milestones and d.milestones[ms]) then
				d.milestones = d.milestones or {}; d.milestones[ms] = true
				if ms >= 50 then celebrateNpcs(inst.owner or player, 2.5) end
				toast(player, string.format("%d%% done - %s", ms,
					ms >= 90 and "almost there, hunt the gold markers!" or ms == 50 and "customer is watching - 95%+ earns a 15% tip!" or "keep the stage order going."))
			end
		end
	end
	if regressed > 0 and (not d.rinseToastAt or now - d.rinseToastAt > 8) then
		d.rinseToastAt = now
		toast(player, "You rinsed the foam off before scrubbing - foam again, then mitt (wheel brush on wheels).")
	elseif advanced == 0 and wrongHint and (d.hintTool ~= toolId
		or not d.hintToastAt or now - d.hintToastAt > 10) then
		d.hintToastAt = now
		d.hintTool = toolId
		-- wrong-order feel: name both tools + the order; refund spray water
		if stats.water > 0 then d.tank = math.min(TANK_MAX[d.upgrades.tank or 0], d.tank + stats.water) end
		toast(player, string.format("%s won't work yet - that panel needs %s next. Order: foam, mitt, rinse, dry, then finish tools.",
			TOOLS[toolId].name, TOOLS[wrongHint].name))
	elseif advanced == 0 and touched > 0 and finishedTouched == touched
		and (not d.doneToastAt or now - d.doneToastAt > 10) then
		d.doneToastAt = now
		toast(player, "That panel is finished - move to a dirty panel (gold markers past 78%).")
	elseif advanced == 0 and touched == 0 and (not d.missToastAt or now - d.missToastAt > 10) then
		d.missToastAt = now
		toast(player, "No panel there - aim at the car body, glass, wheels or seats.")
	end
	if advanced > 0 then
		inst.contrib = inst.contrib or {}
		inst.contrib[player] = (inst.contrib[player] or 0) + advanced
	end
	if coopEnabled() then
		coopRelay(inst, { x = hitPos.X, y = hitPos.Y, z = hitPos.Z,
			tool = toolId, radius = radius, power = stats.power,
			panelPop = panelPop, stageDone = stageDoneTool, actor = player.Name })
	else
		R.PanelStroke:FireClient(player, { x = hitPos.X, y = hitPos.Y, z = hitPos.Z,
			tool = toolId, radius = radius, power = stats.power,
			panelPop = panelPop, stageDone = stageDoneTool })
	end
	-- FX cap: only broadcast other-player FX when someone else can see it
	if #Players:GetPlayers() > 1 then R.ToolFX:FireAllClients(player, hitPos, toolId) end
	if now - d.lastStateAt > 0.45 then
		if coopEnabled() and crewCount(inst) > 1 then stateToMembers(inst) else sendState(player) end
	end
	if advanced > 0 and (not inst.owner or inst.owner == player) then savePlayer(player, false) end
end


-- CREW RUNTIME (scoped: chunk local-register budget). Server-owned
-- models for every hired worker: at the hub they wait by you in
-- formation; on your job site each walks to its own panel node and
-- visibly foams/mitts/rinses/dries/finishes it in stage order
-- (real node stage progress, percent, saved stages, mask stroke).
-- Roles prefer their tools and help with the next needed tool at
-- reduced power when their stage is not up yet. They stop at 92%
-- so the player lands the finish/tip, rest when stamina runs out,
-- and only work while the job owner is on site. No XP for crew work.
;(function()
	local PREF = {
		Washer = { foam = true, mitt = true, rinse = true },
		Polisher = { clay = true, polish = true, wax = true },
		["Interior Pro"] = { vacuum = true, wipe = true, wheel = true },
		Finisher = { dry = true, wax = true, polish = true, wipe = true },
	}
	local ROLE_TOOL = { Washer = "foam", Polisher = "polish",
		["Interior Pro"] = "vacuum", Finisher = "dry" }
	local TOOL_SET = { foam = "spray", rinse = "spray", mitt = "mitt",
		dry = "towel", wipe = "towel", clay = "pad", polish = "pad",
		wax = "pad", wheel = "brush", vacuum = "vacuum" }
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
		local parts, toolSets = {}, {}
		local function limb(name, sx, sy, sz, ox, oy, oz, c, mat, shape, ry, set)
			local p = Instance.new("Part")
			p.Name = name; p.Size = Vector3.new(sx, sy, sz); p.Color, p.Material = NATURALIZE(p.Name, c, mat or Enum.Material.SmoothPlastic)
			if shape then p.Shape = shape end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false
			p:SetAttribute("ox", ox); p:SetAttribute("oy", oy); p:SetAttribute("oz", oz)
			p:SetAttribute("ry", ry or 0)
			if set then
				p:SetAttribute("tool", true)
				toolSets[set] = toolSets[set] or {}
				toolSets[set][#toolSets[set] + 1] = name
			end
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
		-- spray: lance + nozzle + foam bottle + foam puff
		limb("sprayLance", 2.6, 0.2, 0.2, 0.72, 1.95, -1.7, Color3.fromRGB(70, 76, 90), Enum.Material.Metal, Enum.PartType.Cylinder, 90, "spray")
		limb("sprayNozzle", 0.55, 0.55, 0.7, 0.72, 1.95, -3.1, Color3.fromRGB(255, 140, 40), Enum.Material.Metal, Enum.PartType.Cylinder, 90, "spray")
		limb("sprayBottle", 0.95, 1.35, 0.95, 0.72, 1.05, -1.15, Color3.fromRGB(242, 247, 251), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, 0, "spray")
		limb("sprayBand", 1.0, 0.4, 1.0, 0.72, 1.05, -1.15, Color3.fromRGB(64, 190, 220), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, 0, "spray")
		limb("sprayPuff", 1.25, 0.95, 1.25, 0.72, 1.95, -4.0, Color3.fromRGB(248, 252, 255), Enum.Material.SmoothPlastic, Enum.PartType.Ball, 0, "spray")
		-- mitt: pile balls + cuff
		limb("mittMain", 1.05, 1.05, 1.05, 0.72, 1.8, -1.9, Color3.fromRGB(120, 190, 220), Enum.Material.Fabric, Enum.PartType.Ball, 0, "mitt")
		limb("mittPileL", 0.7, 0.7, 0.7, 0.3, 2.15, -2.15, Color3.fromRGB(150, 210, 235), Enum.Material.Fabric, Enum.PartType.Ball, 0, "mitt")
		limb("mittPileR", 0.7, 0.7, 0.7, 1.15, 1.45, -2.15, Color3.fromRGB(90, 200, 140), Enum.Material.Fabric, Enum.PartType.Ball, 0, "mitt")
		limb("mittCuff", 0.95, 0.95, 0.7, 0.72, 1.8, -1.15, Color3.fromRGB(52, 56, 68), Enum.Material.Fabric, Enum.PartType.Cylinder, 90, "mitt")
		-- towel: folded dry towel
		limb("towelMain", 1.7, 0.42, 1.9, 0.72, 1.8, -1.95, Color3.fromRGB(240, 200, 70), Enum.Material.Fabric, nil, 0, "towel")
		limb("towelFold", 1.7, 0.3, 0.7, 0.72, 2.12, -2.35, Color3.fromRGB(214, 170, 52), Enum.Material.Fabric, nil, 0, "towel")
		-- pad: polisher body + disc
		limb("padBody", 0.95, 0.95, 2.1, 0.72, 2.05, -1.35, Color3.fromRGB(220, 120, 60), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, 90, "pad")
		limb("padDisc", 0.34, 1.65, 1.65, 0.72, 1.55, -2.55, Color3.fromRGB(246, 246, 242), Enum.Material.Fabric, Enum.PartType.Cylinder, 90, "pad")
		limb("padFace", 0.22, 1.5, 1.5, 0.72, 1.55, -2.78, Color3.fromRGB(255, 220, 150), Enum.Material.Fabric, Enum.PartType.Cylinder, 90, "pad")
		-- brush: wheel brush head + handle
		limb("brushHandle", 1.8, 0.3, 0.3, 0.72, 1.9, -1.2, Color3.fromRGB(52, 56, 68), Enum.Material.Rubber, Enum.PartType.Cylinder, 90, "brush")
		limb("brushHead", 0.75, 0.75, 1.7, 0.72, 1.55, -2.5, Color3.fromRGB(240, 190, 50), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, 90, "brush")
		-- vacuum: nozzle + tube + canister
		limb("vacNozzle", 1.7, 0.55, 1.1, 0.72, 1.35, -2.6, Color3.fromRGB(150, 90, 200), Enum.Material.SmoothPlastic, nil, 0, "vacuum")
		limb("vacTube", 1.9, 0.5, 0.5, 0.72, 1.8, -1.35, Color3.fromRGB(40, 40, 46), Enum.Material.Rubber, Enum.PartType.Cylinder, 90, "vacuum")
		limb("vacCan", 1.15, 1.5, 1.15, 0, 2.2, 0.75, Color3.fromRGB(90, 60, 160), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, 0, "vacuum")
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(190, 30); bb.StudsOffset = Vector3.new(0, 2.7, 0)
		bb.MaxDistance = 30 -- dialogue-overlap: near-only, single-line plate; bb.Parent = parts.head
		local tag = Instance.new("TextLabel")
		tag.Size = UDim2.fromScale(1, 1); tag.BackgroundColor3 = Color3.fromRGB(62, 44, 130)
		tag.BackgroundTransparency = 0.12; tag.Font = Enum.Font.GothamBlack
		tag.TextSize = 15; tag.TextColor3 = Color3.fromRGB(255, 255, 255)
		tag.TextStrokeTransparency = 0.4; tag.Parent = bb
		local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = tag
		return { def = def, entry = entry, model = model, parts = parts,
			toolSets = toolSets, tag = tag, pos = nil, targetIdx = nil,
			nextCycle = 0, workUntil = 0, restUntil = 0,
			phase = def.id * 1.37, cycles = 0, shownSet = nil, tool = nil }
	end
	local function showTool(w, toolId)
		w.tool = toolId
		local set = TOOL_SET[toolId] or "spray"
		if w.shownSet == set then return end
		w.shownSet = set
		for setName, names in pairs(w.toolSets) do
			for _, name in ipairs(names) do
				w.parts[name].Transparency = setName == set and 0 or 1
			end
		end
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
			if not w.tool then showTool(w, ROLE_TOOL[e.role] or "foam") end
		end
	end
	R.WorkerAction.OnServerEvent:Connect(function(player, action, id)
		local d = playerData[player]
		if not d or type(action) ~= "string" then return end
		if tick() - (d.lastWorkerAction or 0) < 0.3 then return end
		d.lastWorkerAction = tick()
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
			toast(player, string.format("Hired %s (%s). Wage $%d per QUICK job, $%d per BIG - only if they detail panels, paid at finish (crew total capped at 35%% of your pay).",
				def.name, def.role, def.wage, def.wage * 6))
		elseif action == "fire" then
			if not at then return end
			table.remove(d.crew, at)
			toast(player, "Fired " .. def.name .. " - slot open on the crew board.")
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
		syncCrew(player); d.lastSaveAt = 0; savePlayer(player, true); sendState(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		if live[player] then
			for _, w in pairs(live[player]) do w.model:Destroy() end
			live[player] = nil
		end
	end)
	local function pose(w, base, yaw, work, walkBob)
		local face = CFrame.new(base) * CFrame.Angles(0, yaw, 0)
		for name, part in pairs(w.parts) do
			local o = Vector3.new(part:GetAttribute("ox"), part:GetAttribute("oy"),
				part:GetAttribute("oz"))
			if part:GetAttribute("tool") then
				o = o + Vector3.new(math.sin(work * 6.28) * 0.18, -work * 0.2, -work * 0.55)
			elseif name == "armR" or name == "armL" then
				o = o + Vector3.new(0, -work * 0.25, -work * 0.55)
			elseif name == "torso" or name == "head" or name == "cap" or name == "stripe" then
				o = o + Vector3.new(0, -work * 0.14, -work * 0.24)
			elseif name == "legL" or name == "bootL" then
				o = o + Vector3.new(0, walkBob, walkBob * 1.6)
			elseif name == "legR" or name == "bootR" then
				o = o + Vector3.new(0, -walkBob, -walkBob * 1.6)
			end
			part.CFrame = face * CFrame.new(o)
				* CFrame.Angles(0, math.rad(part:GetAttribute("ry") or 0), 0)
			if name == "sprayPuff" and w.shownSet == "spray" then
				part.Transparency = work > 0.55 and 1 or 0
			end
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.15)
			local now = tick()
			for player, d in pairs(playerData) do
				syncCrew(player)
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				for slot, entry in ipairs(d.crew or {}) do
					local w = live[player] and live[player][entry.id]
					if w then
						local inst = d.active
						local onSite = inst ~= nil and inst.owner == player
							and hrp ~= nil and hum ~= nil and hum.Health > 0
							and (hrp.Position - inst.entryWorld).Magnitude < 400
						local role = entry.role
						local resting = now < w.restUntil
						local dest, yaw, work = nil, 0, 0
						local pct = inst and jobPctOf(inst) or 0
						if onSite and not resting and pct < 92 and not inst.finishing then
							local pref = PREF[role] or PREF.Washer
							local node = w.targetIdx and inst.nodes[w.targetIdx]
							local function nextTool(n)
								return n and inst.tpl.panels[n.p].seq[n.stage + 1]
							end
							if not node or not nextTool(node) then
								local from = w.pos
								if not from or (from - hrp.Position).Magnitude > 90 then from = hrp.Position end
								local best, bestScore = nil, nil
								for pass = 1, 2 do
									for idx, n in ipairs(inst.nodes) do
										local nxt = nextTool(n)
										if nxt and (pass == 2 or pref[nxt]) then
											local wp = n.pos + Vector3.new(inst.offX, 0, inst.offZ)
											local dx, dz = wp.X - from.X, wp.Z - from.Z
											local score = dx * dx + dz * dz
												+ (idx % 3 ~= (slot - 1) % 3 and 625 or 0)
											if not bestScore or score < bestScore then
												best, bestScore = idx, score
											end
										end
									end
									if best then break end
								end
								w.targetIdx = best
								node = best and inst.nodes[best]
							end
							local toolId = node and nextTool(node)
							if node and toolId then
								showTool(w, toolId)
								local wp = node.pos + Vector3.new(inst.offX, 0, inst.offZ)
								local panel = inst.tpl.panels[node.p]
								local normal = panel.right:Cross(panel.up)
								local ox, oz = normal.X, normal.Z
								if math.abs(ox) + math.abs(oz) < 0.3 then
									ox, oz = wp.X - inst.entryWorld.X, wp.Z - inst.entryWorld.Z
								end
								local len = math.max(0.001, math.sqrt(ox * ox + oz * oz))
								dest = Vector3.new(wp.X + ox / len * 3.1, 0.2, wp.Z + oz / len * 3.1)
								yaw = math.atan2(-(wp.X - dest.X), -(wp.Z - dest.Z))
								local cyc = ((now * (0.42 + w.def.speed * 0.045)) + w.phase) % 1
								work = math.sin(cyc * math.pi)
								if w.pos and (dest - w.pos).Magnitude < 3.8
									and now >= w.nextCycle then
									w.nextCycle = now + 3.1 - w.def.speed * 0.22
									if w.workUntil == 0 then
										w.workUntil = now + 35 + w.def.stamina * 14
									elseif now > w.workUntil then
										w.workUntil = 0; w.restUntil = now + 12
									end
									checkSpots(player, inst)
									local base = TOOLS[toolId]
									local radius = base.radius * 0.95
									local power = base.power * (0.9 + w.def.skill * 0.16)
										* (pref[toolId] and 1.15 or 0.6)
									local localHit = node.pos
									local advanced = 0
									for _, n in ipairs(inst.nodes) do
										local seq = inst.tpl.panels[n.p].seq
										if seq[n.stage + 1] == toolId then
											local dx = n.pos.X - localHit.X
											local dy = n.pos.Y - localHit.Y
											local dz = n.pos.Z - localHit.Z
											local dist2 = dx * dx + dy * dy + dz * dz
											if dist2 <= radius * radius then
												local falloff = 1 - 0.5 * (math.sqrt(dist2) / radius)
												local p = power * falloff
												if n.spot and toolId == "dry" then p *= 0.45 end
												n.prog += p
												if n.prog >= 1 then
													n.prog = 0; n.stage += 1; advanced += 1
													if toolId == "rinse" then n.wetAt = tick() end
													if toolId == "dry" or toolId == "clay" then
														n.spot = false; n.wetAt = nil
													end
													if n.stage >= #seq then
														n.wetAt = nil; n.spot = false
													end
												end
											end
										end
									end
									if advanced > 0 then
										inst.workerCleared = inst.workerCleared or {}
										inst.workerCleared[w.def.id] =
											(inst.workerCleared[w.def.id] or 0) + advanced
										savePlayer(player, false)
									end
									if coopEnabled() then
										coopRelay(inst, { x = wp.X, y = wp.Y, z = wp.Z,
											tool = toolId, radius = radius, power = power,
											actor = w.def.name })
									else
										R.PanelStroke:FireClient(player, { x = wp.X, y = wp.Y,
											z = wp.Z, tool = toolId, radius = radius, power = power })
									end
									sendState(player)
								end
							end
						end
						if not dest then -- hub / resting / done: formation by owner
							w.targetIdx = nil
							showTool(w, ROLE_TOOL[role] or "foam")
							local anchor = hrp and hrp.Position or CONFIG.HubSpawn
							local side = (slot - 2) * 3.6
							if hrp then
								dest = (hrp.CFrame * CFrame.new(side, -2.8, 5 + (slot % 2) * 1.8)).Position
								yaw = math.atan2(-hrp.CFrame.LookVector.X, -hrp.CFrame.LookVector.Z)
							else
								dest = Vector3.new(anchor.X + side, 0.2, anchor.Z + 6)
							end
							if resting then work = 0.15 end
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
						pose(w, w.pos + Vector3.new(0, bob, 0), yaw, work,
							moving and math.sin(now * 7 + w.phase) * 0.22 or 0)
						local label = w.def.name .. " - " .. role
							.. (resting and " (resting)"
								or (onSite and pct < 92 and (" - " .. (w.tool or "working")) or ""))
						if w.tag.Text ~= label then w.tag.Text = label end
					end
				end
			end
		end
	end)
end)()

---------------------------------------------------------------- REMOTES / BOOT
R.ToolAim.OnServerEvent:Connect(function(player, hitPos, active, toolId)
	if active then applyTool(player, hitPos, toolId) end
end)
R.SetTool.OnServerEvent:Connect(function(player, toolId)
	local d = playerData[player]
	if not d then -- self-heal a missed join (client fires SetTool on bind)
		if onPlayerAdded then task.spawn(onPlayerAdded, player) end
		return
	end
	if vehicle.byPlayer[player] then sendState(player); return end
	if type(toolId) ~= "string" or not TOOLS[toolId] then toast(player, "That tool does not exist - keys 1-0 or click the toolbar."); return end
	if d.tool ~= toolId then
		d.tool = toolId
		buildToolModel(player)
	end
	sendState(player)
end)
R.SetSoundPrefs.OnServerEvent:Connect(function(player, volume, muted)
	local d = playerData[player]
	if not d then return end
	local volNum = tonumber(volume) -- NaN volume poisoned the save payload
	if volNum and volNum == volNum then d.soundVolume = math.clamp(volNum, 0, 1) end
	d.soundMuted = muted == true
	savePlayer(player, false)
	sendState(player)
end)
R.SetSettings.OnServerEvent:Connect(function(player, raw)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastSettingsAt or 0) < 0.5 then return end -- spam: forced save per call
	d.lastSettingsAt = tick()
	d.settings = sanitizeSettings(raw)
	savePlayer(player, true)
	sendState(player)
	toast(player, "Settings saved.")
end)
R.BuyUpgrade.OnServerEvent:Connect(function(player, upgradeId)
	local d = playerData[player]
	if not d then return end
	if vehicle.byPlayer[player] then toast(player, "The runabout is a parked display."); return end
	if tick() - (d.lastBuyAt or 0) < 0.35 then return end -- double-click must not buy two tiers
	d.lastBuyAt = tick()
	if d.active then
		toast(player, "Shop is back at Apex - finish or leave this job, then buy upgrades (no mid-job tank refills).")
		return
	end
	local foundUpgrade = false
	for _, u in ipairs(UPGRADES) do if u.id == upgradeId then foundUpgrade = true end end
	if not foundUpgrade then toast(player, "That upgrade does not exist - pick one in SHOP."); return end
	for _, u in ipairs(UPGRADES) do
		if u.id == upgradeId then
			local tier = d.upgrades[u.id] or 0
			local price = u.prices[tier + 1]
			if not price then toast(player, u.name .. " is maxed out."); return end
			if d.coins < price then
				toast(player, "Need " .. price .. " coins for " .. u.name .. " tier " .. (tier + 1) .. ".")
				return
			end
			d.coins -= price
			d.upgrades[u.id] = tier + 1
			if u.id == "tank" then d.tank = TANK_MAX[tier + 1] end
			buildToolModel(player) -- visible change in hand
			savePlayer(player, true)
			sendState(player)
			toast(player, u.name .. " upgraded to tier " .. (tier + 1) .. " - check your tool!")
			return
		end
	end
end)
R.TakeJob.OnServerEvent:Connect(takeJob)
R.FinishJob.OnServerEvent:Connect(finishJob)
R.LeaveJob.OnServerEvent:Connect(leaveJobFn)
R.CoopInvite.OnServerEvent:Connect(function(player, targetName) coopInviteFn(player, targetName) end)
R.CoopRespond.OnServerEvent:Connect(function(player, accept) coopRespondFn(player, accept) end)
R.CoopLeave.OnServerEvent:Connect(function(player) coopLeaveFn(player) end)
R.PrestigeRequest.OnServerEvent:Connect(function(player, confirm)
	local d = playerData[player]
	if not d then return end
	if tick() - (d.lastPrestigeAt or 0) < 1 then return end
	d.lastPrestigeAt = tick()
	if not CONFIG.Progression.PrestigeEnabled then
		toast(player, "Prestige is switched off right now.")
		return
	end
	if confirm ~= "confirm" then
		toast(player, string.format(
			"Prestige resets your level to 1 (coins/gear/saved cars kept) for +%d%% pay forever. Tap PRESTIGE again to confirm.",
			math.floor(CONFIG.Progression.PrestigePayPer * 100 + 0.5)))
		return
	end
	if d.active then toast(player, "Finish or leave your job first, then prestige.") return end
	if vehicle.byPlayer[player] then toast(player, "The runabout is a parked display.") return end
	if (d.prestige or 0) >= CONFIG.Progression.PrestigeMax then
		toast(player, "Prestige maxed (" .. CONFIG.Progression.PrestigeMax .. ") - show legend status locked in.")
		return
	end
	if d.level < CONFIG.Progression.PrestigeLevel then
		toast(player, string.format("Prestige needs level %d (you are %d). Keep detailing!",
			CONFIG.Progression.PrestigeLevel, d.level))
		return
	end
	d.prestige = (d.prestige or 0) + 1
	d.level = 1
	d.xp = 0
	savePlayer(player, true)
	sendState(player)
	celebrateNpcs(nil, 3.5)
	toast(player, string.format(
		"PRESTIGE %d! Level reset to 1, finish pay now +%d%% forever. Coins, gear and saved cars kept.",
		d.prestige, math.floor((prestigeMult(d) - 1) * 100 + 0.5)))
end)

---------------------------------------------------------------- R9 SPAWN DENSITY
-- Spawn-eye critique: flat plaza/parking expanse, blank sign back left,
-- flat horizon. Modeled props + a display car + horizon buildings,
-- off spawn->board lane, no new lights. ~280 parts cap.
if false then -- hub-compact: spawn-density planters/horizon OFF
	local g = model(worldRoot, "SpawnDensityR9")
	local function bench(x, z, yaw)
		local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw), 0)
		for i = -1, 1 do LP(g, base, 0, 1.15, i * 0.62, 6.2, 0.28, 0.5, C.wood, Enum.Material.WoodPlanks, 0, 0, 0, { name = "R9BenchSlat", collide = true, shadow = true }) end
		for i = 0, 1 do LP(g, base, 0, 2.1 + i * 0.85, -1.05, 6.2, 0.55, 0.24, C.wood, Enum.Material.WoodPlanks, -12, 0, 0, { name = "R9BenchBack", shadow = true }) end
		for _, sx in ipairs({ -2.6, 2.6 }) do LP(g, base, sx, 0.55, 0, 0.45, 1.1, 1.7, C.black, Enum.Material.Metal, 0, 0, 0, { name = "R9BenchLeg", collide = true }) end
	end
	local function planter(x, z)
		box(g, x, 0.8, z, 7.5, 1.6, 3.2, Color3.fromRGB(150, 96, 72), Enum.Material.Brick, 0, { name = "R9Planter", collide = true, shadow = true })
		box(g, x, 1.7, z, 7.0, 0.3, 2.7, Color3.fromRGB(64, 46, 32), Enum.Material.Ground, 0, { name = "R9PlanterSoil", query = false })
		for i = -1, 1 do makeBush(g, x + i * 2.3, z, 0.8) end
	end
	local function building(x, z, w, h, wall, accent)
		box(g, x, h / 2, z, w, h, 20, wall, Enum.Material.Concrete, 0, { name = "R9HorizonBuilding", collide = true, shadow = true })
		box(g, x, h + 0.8, z, w + 2, 1.6, 22, accent, Enum.Material.Metal, 0, { name = "R9Parapet", shadow = true })
		for i = 0, math.floor(w / 9) - 1 do
			box(g, x - w / 2 + 6 + i * 9, h * 0.58, z + 10.15, 5.5, h * 0.5, 0.3, C.glass, Enum.Material.Glass, 0, { name = "R9Window", query = false, refl = 0.4 })
		end
		box(g, x, 3.4, z + 10.2, 6, 6.8, 0.35, accent, Enum.Material.Metal, 0, { name = "R9Door", query = false })
	end
	for _, t in ipairs({ { -30, 78, 1.25, false }, { 34, 80, 1.2, false }, { -56, 64, 1.35, true },
		{ 60, 66, 1.3, false }, { -44, 96, 1.4, false }, { 48, 98, 1.35, true } }) do makeTree(g, t[1], t[2], t[3], t[4]) end
	for _, l in ipairs({ { -14, 72, -1 }, { 16, 72, -1 }, { -14, 46, 1 }, { 38, 46, 1 } }) do makeStreetlight(g, l[1], l[2], l[3]) end
	bench(-20, 70, 20); bench(26, 74, -20)
	planter(-26, 56); planter(44, 58); planter(-10, 88); planter(18, 90)
	makeCar(g, { type = "hatch", x = -54, z = 52, yaw = 90, color = Color3.fromRGB(210, 150, 44), name = "R9DisplayHatch", interior = true })
	makeCone(g, -38, 66); makeCone(g, -34, 70); makeCone(g, 52, 72)
	makeBucket(g, -40, 60, C.foamBlue); makeBucket(g, 48, 64, Color3.fromRGB(220, 120, 60))
	makeCart(g, 56, 54, -18)
	hedgeRun(g, -70, 104, -12, 104, 3.6); hedgeRun(g, 12, 104, 70, 104, 3.6)
	building(-130, -176, 52, 22, Color3.fromRGB(206, 212, 218), C.navy)
	building(-44, -182, 44, 28, Color3.fromRGB(222, 214, 198), C.teal)
	building(44, -178, 48, 24, Color3.fromRGB(214, 204, 190), Color3.fromRGB(150, 74, 52))
	building(132, -172, 52, 20, Color3.fromRGB(200, 210, 220), C.navy)
end


if false then -- hub-compact: R9b mini props/sign OFF
	local g = model(worldRoot, "SpawnDensityR9b")
	makeTree(g, -24, 60, 1.15, false); makeTree(g, 42, 62, 1.1, false)
	makeCart(g, -18, 66, 24); makeBucket(g, -15, 63, C.foamBlue)
	makeCone(g, -12, 58); makeCone(g, 34, 66); makeCone(g, 37, 63)
	sign(g, -17, 6.8, 52, 8, 2.2, 180, "APEX", "TAKE A JOB (top-right)", Color3.fromRGB(28, 84, 60), C.white)
	box(g, -17, 3.2, 52, 0.55, 6.4, 0.55, C.woodDark, Enum.Material.Wood, 0, { name = "R9SignPost", collide = true, shadow = true })
end


setupLighting()
buildHub()
if syncSeasonalDecor then syncSeasonalDecor() end
-- ROUND 8 AMBIENCE: gentle afternoon->golden->evening cycle (clock
-- 14.8-17.9, ambient floor keeps panel masks readable), work-light
-- lenses brighten at evening, hub NPC schedule lines change by phase.
-- Perf: 2s tick, lighting writes only on real change, work-light /
-- NPC-line writes only on phase change. CONFIG.Ambience.DayNightEnabled.
do
	local workLights = nil
	local NPC_LINES = {
		staff = { afternoon = nil, -- keep authored line
			golden = "Golden hour - best light to check your gloss.",
			evening = "Evening details under the bay lights. Foam first." },
		customer = { afternoon = nil,
			golden = "That sunset shine better be on my coupe.",
			evening = "Picking up before close - is it gleaming?" },
		queue = { afternoon = nil,
			golden = "Golden hour queue... worth it for the shine.",
			evening = "Last cars of the day, right?" },
		wipe = { afternoon = nil,
			golden = "Keys here - golden-hour pickups are my favourite.",
			evening = "Evening pickups at the counter, keys ready." },
		lounge = { afternoon = nil,
			golden = "Bay cam at golden hour. Cinema.",
			evening = "Evening bay cam + coffee. Perfect." },
	}
	local function applyPhase(phase)
		-- work lights: cache hub lenses/bulbs once, brighten at evening
		if not workLights and hubModel then
			workLights = {}
			for _, d in ipairs(hubModel:GetDescendants()) do
				if d:IsA("BasePart") and (string.find(d.Name, "Lens", 1, true)
						or string.find(d.Name, "Bulb", 1, true)
						or string.find(d.Name, "BollardLight", 1, true)
						or string.find(d.Name, "Lantern", 1, true)) then
					workLights[#workLights + 1] = { part = d, base = d.Color }
				end
			end
		end
		local warm = Color3.fromRGB(255, 214, 150)
		for _, rec in ipairs(workLights or {}) do
			if rec.part.Parent then
				rec.part.Color = phase == "evening" and warm
					or phase == "golden" and Color3.fromRGB(255, 228, 180) or rec.base
			end
		end
		-- NPC schedules: hub cast lines by role + phase (site customers
		-- keep their job lines; celebrate lines always win in anim loop)
		for _, n in ipairs(npcs) do
			if not n.owner and n.line then
				if not n.baseLine then n.baseLine = n.line end
				local byRole = NPC_LINES[n.role]
				n.line = (byRole and byRole[phase]) or n.baseLine
			end
		end
		print("AMBIENCE phase=" .. phase .. " clock=" .. string.format("%.2f", ambienceClock))
		if broadcastState then broadcastState() end
	end
	task.spawn(function()
		while true do
			task.wait(2)
			if CONFIG.Ambience.DayNightEnabled then
				local cycle = math.max(60, CONFIG.Ambience.CycleSeconds or 720)
				local t = (tick() % cycle) / cycle
				local clock = 15.65 + 0.95 * math.sin(t * math.pi * 2 - 0.6) -- 14.70-16.60, never dusk-dark (floor above 14.5 readability bound)
				local phase = clock < 15.4 and "afternoon"
					or clock < 16.1 and "golden" or "evening"
				if math.abs(clock - ambienceClock) > 0.02 then
					ambienceClock = clock
					Lighting.ClockTime = clock
					-- readability floor: never below these, masks stay legible
					local evening = phase == "evening"
					Lighting.Brightness = evening and 2.05 or 2.2
					Lighting.Ambient = evening and Color3.fromRGB(120, 116, 126)
						or Color3.fromRGB(138, 130, 118)
					Lighting.OutdoorAmbient = evening and Color3.fromRGB(126, 124, 138)
						or Color3.fromRGB(146, 140, 130)
					Lighting.FogColor = evening and Color3.fromRGB(226, 196, 176)
						or Color3.fromRGB(188, 216, 236)
				end
				if phase ~= ambiencePhase then
					ambiencePhase = phase
					applyPhase(phase)
				end
			end
		end
	end)
end
print(string.format("HUBSTATS parts=%d jobs=%d", partCount, #templateOrder))
if partCount > CONFIG.PartBudgetHub then
	print("PARTBUDGET WARNING hub " .. partCount .. " > " .. CONFIG.PartBudgetHub)
end

-- Join init is idempotent and catch-up safe: PlayerAdded connects only
-- after the long world build, so anyone who joined during the build is
-- picked up by the GetPlayers loop below; the guard makes event+loop+
-- SetTool self-heal races collapse to one init (one leaderstats, one
-- CharacterAdded connection, one data load).
onPlayerAdded = function(player)
	if playerData[player] or joiningPlayers[player] then return end
	joiningPlayers[player] = "joining"
	local d = loadPlayer(player) -- yields on DataStore
	if joiningPlayers[player] == "left" then joiningPlayers[player] = nil; playerData[player] = nil; return end
	joiningPlayers[player] = nil
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	leaderstats.Parent = player
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"; coins.Value = d.coins; coins.Parent = leaderstats
	local level = Instance.new("IntValue")
	level.Name = "Level"; level.Value = d.level; level.Parent = leaderstats
	local firstSpawn = true
	local function onCharacter()
		task.wait(0.2)
		if vehicle.byPlayer[player] then vehicle.exit(player, false, true) end
		if d.active then teleport(player, d.active.entryWorld)
		else teleport(player, CONFIG.HubSpawn) end
		buildToolModel(player)
		if d.active then
			sendPanelInit(player, d.active)
			if not firstSpawn then
				toast(player, "Back at your car - stage progress and tank kept. Foam, mitt, rinse, dry.")
			end
		end
		firstSpawn = false
		sendState(player)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then task.spawn(onCharacter) end -- already spawned (catch-up join)
	task.spawn(function()
		task.wait(0.6)
		sendState(player)
		local savedName, savedPct, savedCount = nil, nil, 0
		for jobId, sv in pairs(d.saved or {}) do
			savedCount += 1
			if not savedName and templates[jobId] then
				savedName = templates[jobId].def.name; savedPct = sv.pct
			end
		end
		if savedName then
			toast(player, string.format("Welcome back - %s saved at %.1f%%%s. TAKE A JOB (top-right) to resume it.",
				savedName, savedPct or 0, savedCount > 1 and (" (+" .. (savedCount - 1) .. " more saved)") or ""))
		elseif d.jobsDone == 0 then
			hintOnce(player, "welcome", "Welcome to Apex! You have 350 starter coins - SHOP (top-right) buys your first upgrade now, then TAKE A JOB (top-right) for your first wash.")
		else
			toast(player, "Welcome back to Apex. TAKE A JOB (top-right) for your next job.")
		end
	end)
end
Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerAdded, player) end
Players.PlayerRemoving:Connect(function(player)
	if joiningPlayers[player] then joiningPlayers[player] = "left" end -- left mid-load: init aborts
	removeFromQueue(player)
	coopInvites[player] = nil
	for target, inv in pairs(coopInvites) do
		if inv.from == player then
			coopInvites[target] = nil
			if toast and playerData[target] then
				toast(target, player.Name .. " left - crew invite cancelled.")
				if sendState then sendState(target) end
			end
		end
	end
	if vehicle.byPlayer[player] then vehicle.exit(player, false, true) end
	local d = playerData[player]
	if d and d.active and (crewCount(d.active) > 1 or d.active.owner ~= player) then
		coopLeave(player, false, true) -- detach/promote; saves inside
	else
		savePlayer(player, true)
		if d and d.active then teardownSite(player) end
	end
	playerData[player] = nil
end)
-- NPC life: idle bob/sway, waypoint walk (leg/arm swing, facing),
-- celebrate (arms up + hop). Perf cap: first MaxAnimatedNpcs animate;
-- extra private-site customers stay posed rather than costing frames.
task.spawn(function()
	while true do
		task.wait(0.14)
		local now = tick()
		local animated = 0
		for i = #npcs, 1, -1 do
			local n = npcs[i]
			if not n.model or not n.model.Parent then
				table.remove(npcs, i)
			elseif animated < CONFIG.MaxAnimatedNpcs then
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
				if n.bubble then
					local want = celebrating and (n.celebrateLine or n.line) or n.line
					if want and n.bubble.Text ~= want then n.bubble.Text = want end
				end
				local offset = Vector3.new(0, math.sin(now * 1.9 + n.phase) * 0.055, 0)
				local yawDelta, swing = 0, 0
				if not celebrating and n.role == "queue" then
					-- impatience readable: shuffle + fast foot tap
					offset = Vector3.new(math.sin(now * 0.9 + n.phase) * 0.35,
						math.abs(math.sin(now * 9 + n.phase)) * 0.05, 0)
					swing = math.sin(now * 9 + n.phase) * 0.22
				elseif not celebrating and n.role == "wipe" then
					swing = math.sin(now * 5.2 + n.phase) * 0.6 -- counter wiping
				elseif not celebrating and n.role == "lounge" then
					yawDelta = math.sin(now * 0.6 + n.phase) * 0.35 -- watching bay cam
				end
				if celebrating then
					offset = Vector3.new(0, math.abs(math.sin(now * 7 + n.phase)) * 0.55, 0)
					swing = 2.6
				elseif n.walk and #n.walk >= 2 then
					-- ping-pong along waypoint loop (closed), face travel dir
					local pts = n.walk
					local total = 0
					local segs = {}
					for k = 1, #pts do
						local a, b = pts[k], pts[k % #pts + 1]
						local len = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
						segs[k] = len; total += len
					end
					local dist = (now * n.speed + n.phase * 10) % math.max(total, 0.01)
					for k = 1, #pts do
						if dist <= segs[k] or k == #pts then
							local a, b = pts[k], pts[k % #pts + 1]
							local t = segs[k] > 0 and dist / segs[k] or 0
							local px, pz = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
							offset = Vector3.new(px - n.x,
								math.abs(math.sin(now * 6.5 + n.phase)) * 0.09, pz - n.z)
							local targetYaw = math.deg(math.atan2(b.x - a.x, b.z - a.z))
							yawDelta = math.rad(targetYaw - n.yaw)
							swing = math.sin(now * 6.5 + n.phase) * 0.55
							break
						end
						dist -= segs[k]
					end
				end
				local pivot = CFrame.new(n.x, 0, n.z)
				local moved = CFrame.new(n.x + offset.X, offset.Y, n.z + offset.Z)
					* CFrame.Angles(0, yawDelta, 0)
				for _, rec in ipairs(n.parts) do
					local cf = moved * (pivot:Inverse() * rec.base)
					local nm = rec.name
					if celebrating and (string.sub(nm, 1, 3) == "Arm" or string.sub(nm, 1, 4) == "Hand"
						or string.sub(nm, 1, 10) == "SleeveCuff") then
						cf = cf * CFrame.Angles(0, 0, string.sub(nm, -1) == "R" and -swing or swing)
					elseif n.role == "wipe" and not celebrating then
						if nm == "ArmR" or nm == "HandR" or nm == "SleeveCuffR" then
							cf = cf * CFrame.Angles(swing, 0, 0)
						end
					elseif swing ~= 0 and not celebrating then
						if string.sub(nm, 1, 3) == "Leg" or string.sub(nm, 1, 4) == "Shoe"
							or string.sub(nm, 1, 4) == "Cuff" or string.sub(nm, 1, 6) == "ToeCap" then
							cf = cf * CFrame.Angles(string.sub(nm, -1) == "R" and swing or -swing, 0, 0)
						elseif string.sub(nm, 1, 3) == "Arm" or string.sub(nm, 1, 4) == "Hand"
							or string.sub(nm, 1, 10) == "SleeveCuff" then
							cf = cf * CFrame.Angles(string.sub(nm, -1) == "R" and -swing * 0.7 or swing * 0.7, 0, 0)
						end
					elseif nm == "Head" then
						cf = cf + Vector3.new(0, math.sin(now * 1.9 + n.phase) * 0.04, 0)
					end
					rec.part.CFrame = cf
				end
			end
		end
	end
end)
-- refill + autosave loops (never depend on the player being awake)
task.spawn(function()
	while true do
		task.wait(0.4)
		for _, player in ipairs(Players:GetPlayers()) do
			local d = playerData[player]
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if d and hrp then
				local maxTank = TANK_MAX[d.upgrades.tank or 0]
				if d.tank < maxTank then
					for _, rp in ipairs(refillPoints) do
						if (rp.owner == nil or rp.owner == player
								or (rp.inst and d.active == rp.inst))
							and (hrp.Position - rp.pos).Magnitude <= 9 then
							local before = d.tank
							d.tank = math.min(maxTank, d.tank + 14)
							if before < maxTank and d.tank >= maxTank then
								toast(player, "Tank full.")
							end
							if tick() - d.lastStateAt > 0.45 then sendState(player) end
							break
						end
					end
				end
			end
		end
	end
end)
task.spawn(function()
	while true do
		task.wait(CONFIG.AutosaveInterval)
		for _, player in ipairs(Players:GetPlayers()) do savePlayer(player, true) end
	end
end)

-- ===== WorkerC detail pass (2026-12-31): spawn forecourt, board awning, horizon.
-- Visual only: non-collide/query/touch, no lights/prompts/economy. Guarded.
-- Waves: (1) paver apron + planters + display coupe at spawn, (2) striped
-- tire stack + foam cannon at plaza, (3) horizon buildings/trees.
;(function()
	local WS = game:GetService("Workspace")
	if not WS:FindFirstChild("WorkerCDetail") then
		local root = Instance.new("Model"); root.Name = "WorkerCDetail"; root.Parent = WS
		local function part(name, size, cf, color, mat, shape)
			local p = Instance.new("Part"); p.Name = name; p.Size = size; p.CFrame = cf
			p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
			if shape == "Ball" then p.Shape = Enum.PartType.Ball
			elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder
			elseif shape == "Wedge" then p.Shape = Enum.PartType.Wedge end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.CastShadow = false -- DEEP-F perf: decor never casts (w4 shadow budget)
			p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
			p.Parent = root; return p
		end
		local TEAL = Color3.fromRGB(16, 190, 200)
		local CORAL = Color3.fromRGB(255, 92, 72)
		local GOLD = Color3.fromRGB(255, 196, 64)
		local GREEN = Color3.fromRGB(52, 190, 96)
		local CREAM = Color3.fromRGB(255, 244, 220)
		local DARK = Color3.fromRGB(34, 38, 46)
		local GLASS = Color3.fromRGB(120, 210, 245)
		-- wave 1: patterned paver apron around spawn (0,62)
		local tileCols = { Color3.fromRGB(238, 226, 200), TEAL, Color3.fromRGB(248, 210, 150), CORAL }
		for ix = -3, 3 do
			for iz = 0, 2 do
				if not (ix >= 1 and iz == 0) then -- keep board diagonal clear
					part("WC_Paver", Vector3.new(4.7, 0.22, 4.7),
						CFrame.new(ix * 5, 0.14, 66 + iz * 5),
						tileCols[1 + (ix + iz * 2) % 4], Enum.Material.Concrete)
				end
			end
		end
		local function planter(x, z, col)
			part("WC_PlanterBox", Vector3.new(6.4, 1.7, 2.6), CFrame.new(x, 0.85, z), col, Enum.Material.WoodPlanks)
			part("WC_PlanterTrim", Vector3.new(6.7, 0.4, 2.9), CFrame.new(x, 1.85, z), CREAM, Enum.Material.Wood)
			for i = 0, 4 do
				part("WC_PlanterShrub", Vector3.new(1.7, 1.5, 1.7),
					CFrame.new(x - 2.4 + i * 1.2, 2.7, z), GREEN, Enum.Material.Grass, "Ball")
				part("WC_PlanterFlower", Vector3.new(0.55, 0.55, 0.55),
					CFrame.new(x - 2.4 + i * 1.2, 3.55, z + 0.4),
					({ CORAL, GOLD, Color3.fromRGB(255, 110, 180) })[1 + i % 3], nil, "Ball")
			end
		end
		planter(-11, 60, TEAL); planter(12, 74, CORAL); planter(-13, 74, GOLD)
		-- display coupe east of spawn, angled (modeled: body/cabin/wheels/trim)
		local carCF = CFrame.new(30, 0, 72) * CFrame.Angles(0, math.rad(-24), 0)
		local function carPart(name, size, off, color, mat, shape)
			return part(name, size, carCF * CFrame.new(off), color, mat, shape)
		end
		carPart("WC_CarBody", Vector3.new(15.5, 2.5, 6.6), Vector3.new(0, 2.2, 0), TEAL, Enum.Material.Metal)
		carPart("WC_CarNose", Vector3.new(3.6, 1.7, 6.2), Vector3.new(8.6, 1.85, 0), TEAL, Enum.Material.Metal)
		carPart("WC_CarCabin", Vector3.new(7.6, 2.5, 5.9), Vector3.new(-0.8, 4.55, 0), GLASS, Enum.Material.Glass)
		carPart("WC_CarRoof", Vector3.new(6.8, 0.5, 5.5), Vector3.new(-0.8, 5.95, 0), DARK, Enum.Material.Metal)
		carPart("WC_CarStripe", Vector3.new(15.6, 0.7, 6.7), Vector3.new(0, 1.55, 0), CREAM, Enum.Material.SmoothPlastic)
		carPart("WC_CarSpoiler", Vector3.new(1.6, 0.35, 6.4), Vector3.new(-8.2, 4.5, 0), CORAL, Enum.Material.Metal)
		carPart("WC_CarSpoilerPost", Vector3.new(0.4, 1.2, 0.4), Vector3.new(-7.9, 3.8, -2.4), DARK, Enum.Material.Metal)
		carPart("WC_CarSpoilerPost", Vector3.new(0.4, 1.2, 0.4), Vector3.new(-7.9, 3.8, 2.4), DARK, Enum.Material.Metal)
		for _, w in ipairs({ { 5.4, -3.35 }, { 5.4, 3.35 }, { -5.4, -3.35 }, { -5.4, 3.35 } }) do
			local wheel = carPart("WC_CarWheel", Vector3.new(1.1, 3.1, 3.1),
				Vector3.new(w[1], 1.55, w[2]), DARK, Enum.Material.Rubber, "Cyl")
			wheel.CFrame = carCF * CFrame.new(w[1], 1.55, w[2]) * CFrame.Angles(math.pi / 2, 0, 0)
			local hub = carPart("WC_CarHub", Vector3.new(1.25, 1.7, 1.7),
				Vector3.new(w[1], 1.55, w[2]), GOLD, Enum.Material.Metal, "Cyl")
			hub.CFrame = carCF * CFrame.new(w[1], 1.55, w[2]) * CFrame.Angles(math.pi / 2, 0, 0)
		end
		carPart("WC_CarHeadlight", Vector3.new(0.4, 0.9, 1.6), Vector3.new(10.45, 2.1, -2), Color3.fromRGB(255, 240, 170), Enum.Material.Neon)
		carPart("WC_CarHeadlight", Vector3.new(0.4, 0.9, 1.6), Vector3.new(10.45, 2.1, 2), Color3.fromRGB(255, 240, 170), Enum.Material.Neon)
		carPart("WC_CarTaillight", Vector3.new(0.4, 0.8, 5.6), Vector3.new(-7.85, 2.6, 0), CORAL, Enum.Material.Neon)
		-- cones + bucket + cart west of spawn
		for i, cp in ipairs({ { -7, 68 }, { -9.5, 71 }, { 6, 76 } }) do
			part("WC_Cone", Vector3.new(1.5, 2.4, 1.5),
				CFrame.new(cp[1], 1.2, cp[2]) * CFrame.Angles(0, 0, 0), CORAL, Enum.Material.SmoothPlastic, "Wedge")
			part("WC_ConeBand", Vector3.new(1.15, 0.5, 1.15), CFrame.new(cp[1], 1.25, cp[2]), CREAM, nil, "Ball")
			part("WC_ConeBase", Vector3.new(2.0, 0.25, 2.0), CFrame.new(cp[1], 0.13, cp[2]), DARK, Enum.Material.Rubber)
		end
		for i = 0, 2 do
			local tire = part("WC_TireStack", Vector3.new(1.6, 4.4, 4.4),
				CFrame.new(36, 0.85 + i * 1.65, 56), DARK, Enum.Material.Rubber, "Cyl")
			tire.CFrame = CFrame.new(36, 0.85 + i * 1.65, 56) * CFrame.Angles(0, 0, math.pi / 2)
			local rim = part("WC_TireRim", Vector3.new(1.7, 2.2, 2.2),
				CFrame.new(36, 0.85 + i * 1.65, 56), GOLD, Enum.Material.Metal, "Cyl")
			rim.CFrame = CFrame.new(36, 0.85 + i * 1.65, 56) * CFrame.Angles(0, 0, math.pi / 2)
		end
		part("WC_FoamTank", Vector3.new(2.0, 3.6, 2.0), CFrame.new(-7, 1.8, 44), CORAL, Enum.Material.Metal, "Cyl")
		part("WC_FoamTankBand", Vector3.new(2.15, 0.6, 2.15), CFrame.new(-7, 2.7, 44), CREAM, Enum.Material.Metal, "Cyl")
		part("WC_FoamLance", Vector3.new(0.35, 4.4, 0.35),
			CFrame.new(-5.6, 2.8, 44.8) * CFrame.Angles(0, 0, -0.7), DARK, Enum.Material.Metal)
		part("WC_FoamNozzle", Vector3.new(0.9, 1.3, 0.9),
			CFrame.new(-4.3, 4.1, 44.8) * CFrame.Angles(0, 0, -0.7), GOLD, Enum.Material.Metal, "Wedge")
		for i = 0, 4 do
			part("WC_FoamBlob", Vector3.new(1.15 - i * 0.14, 1.15 - i * 0.14, 1.15 - i * 0.14),
				CFrame.new(-3.6 + i * 0.75, 4.6 + i * 0.45, 44.8), CREAM, Enum.Material.Snow, "Ball")
		end
		-- wave 3: horizon buildings + trees north/sides
		local function building(x, z, w, h, wall, roof)
			part("WC_HorizonWall", Vector3.new(w, h, 14), CFrame.new(x, h / 2, z), wall, Enum.Material.Brick)
			part("WC_HorizonRoof", Vector3.new(w + 2, 4.5, 16),
				CFrame.new(x, h + 2, z) * CFrame.Angles(0, math.pi / 2, 0), roof, Enum.Material.Slate, "Wedge")
			for i = 0, 3 do
				part("WC_HorizonWindow", Vector3.new(3.2, 4.2, 0.3),
					CFrame.new(x - w / 2 + 4 + i * (w - 8) / 3, h * 0.58, z + 7.1),
					Color3.fromRGB(255, 230, 160), Enum.Material.Neon)
			end
			part("WC_HorizonAwning", Vector3.new(w * 0.7, 0.35, 4.5),
				CFrame.new(x, h * 0.34, z + 8.6) * CFrame.Angles(0.35, 0, 0), CORAL, Enum.Material.Fabric)
		end
		building(-118, -152, 34, 22, Color3.fromRGB(252, 214, 160), Color3.fromRGB(64, 150, 170))
		building(104, -158, 38, 26, Color3.fromRGB(176, 224, 252), Color3.fromRGB(220, 92, 72))
		building(172, -104, 30, 19, Color3.fromRGB(255, 202, 176), Color3.fromRGB(52, 170, 110))
		building(-176, -96, 30, 20, Color3.fromRGB(214, 252, 206), Color3.fromRGB(120, 92, 200))
		for i = 0, 9 do
			local x = -168 + i * 37 + (i % 3) * 6
			local z = -176 - (i % 2) * 16
			part("WC_HorizonTrunk", Vector3.new(1.2, 6, 1.2), CFrame.new(x, 3, z),
				Color3.fromRGB(140, 96, 60), Enum.Material.Wood)
			part("WC_HorizonCanopy", Vector3.new(10, 8, 10), CFrame.new(x, 10, z),
				({ GREEN, TEAL, Color3.fromRGB(96, 210, 110) })[1 + i % 3], Enum.Material.Grass, "Ball")
			part("WC_HorizonCanopy2", Vector3.new(6.5, 5.5, 6.5), CFrame.new(x + 3, 13, z + 1),
				GOLD, Enum.Material.Grass, "Ball")
		end
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKERC car detail parts=%d", n))
	end
end)()

-- ===== DEEP-H detail loops x3 (hub forecourt; non-collide/query/shadow) =====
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
 local TEAL=Color3.fromRGB(16,190,200); local CORAL=Color3.fromRGB(255,92,72)
 local GOLD=Color3.fromRGB(255,196,64); local CREAM=Color3.fromRGB(255,244,220)
 local DARK=Color3.fromRGB(34,38,46); local PINK=Color3.fromRGB(255,110,180)
 local GREEN=Color3.fromRGB(52,190,96); local PURP=Color3.fromRGB(139,92,246)
 -- H1 modeled pressure-washer carts flanking spawn path (tank/gauge/hose/wand/wheels)
 local function washer(x,z,col,yaw)
  local cf=CFrame.new(x,0,z)*CFrame.Angles(0,math.rad(yaw),0)
  local function P(n,s,o,c,m,sh) return part(n,s,cf*CFrame.new(o),c,m,sh) end
  P("HWasherBody",Vector3.new(3.4,3.2,2.6),Vector3.new(0,2.4,0),col,Enum.Material.Metal)
  P("HWasherTank",Vector3.new(2.2,2.6,2.2),Vector3.new(0,5.2,0),CREAM,Enum.Material.SmoothPlastic,"Cyl")
  P("HWasherCap",Vector3.new(0.9,0.7,0.9),Vector3.new(0,6.8,0),DARK,Enum.Material.Rubber,"Cyl")
  P("HWasherPanel",Vector3.new(2.6,1.5,0.25),Vector3.new(0,2.9,1.42),DARK,Enum.Material.Metal)
  P("HWasherGauge",Vector3.new(0.9,0.9,0.3),Vector3.new(-0.7,3.1,1.6),CREAM,Enum.Material.Glass,"Ball")
  P("HWasherDial",Vector3.new(0.55,0.55,0.35),Vector3.new(0.7,3.1,1.6),GOLD,Enum.Material.Metal,"Ball")
  for i=0,2 do P("HWasherBtn",Vector3.new(0.42,0.42,0.3),Vector3.new(-0.8+i*0.8,2.25,1.6),({GREEN,CORAL,TEAL})[i+1],Enum.Material.Neon,"Ball") end
  for _,s in ipairs({-1,1}) do
   local w=P("HWasherWheel",Vector3.new(0.7,2.2,2.2),Vector3.new(s*1.95,1.1,-0.7),DARK,Enum.Material.Rubber,"Cyl")
   w.CFrame=cf*CFrame.new(s*1.95,1.1,-0.7)*CFrame.Angles(0,0,math.pi/2)
   local h=P("HWasherHub",Vector3.new(0.8,1.0,1.0),Vector3.new(s*1.95,1.1,-0.7),GOLD,Enum.Material.Metal,"Cyl")
   h.CFrame=cf*CFrame.new(s*1.95,1.1,-0.7)*CFrame.Angles(0,0,math.pi/2)
   P("HWasherLeg",Vector3.new(0.4,1.6,0.4),Vector3.new(s*1.3,0.8,1.1),DARK,Enum.Material.Metal)
   P("HWasherHandle",Vector3.new(0.35,3.4,0.35),Vector3.new(s*1.5,4.4,-1.9),DARK,Enum.Material.Metal)
  end
  P("HWasherGrip",Vector3.new(3.3,0.45,0.45),Vector3.new(0,6.1,-1.9),CORAL,Enum.Material.Rubber)
  for i=0,3 do -- hose coil rings on side
   local r=P("HWasherHose",Vector3.new(0.45,2.5-i*0.28,2.5-i*0.28),Vector3.new(1.95,3.4,0.5),TEAL,Enum.Material.Rubber,"Cyl")
   r.CFrame=cf*CFrame.new(1.95+i*0.18,3.4,0.5)*CFrame.Angles(0,0,math.pi/2) end
  local wand=P("HWasherWand",Vector3.new(0.32,5.2,0.32),Vector3.new(-2.4,3.6,1.2),DARK,Enum.Material.Metal)
  wand.CFrame=cf*CFrame.new(-2.4,3.6,1.2)*CFrame.Angles(0,0,0.5)
  P("HWasherNozzle",Vector3.new(0.8,1.2,0.8),Vector3.new(-3.6,5.9,1.2),GOLD,Enum.Material.Metal,"Wedge")
  for i=0,4 do P("HWasherFoam",Vector3.new(1.0-i*0.13,1.0-i*0.13,1.0-i*0.13),Vector3.new(-4.2-i*0.7,6.4+i*0.4,1.2),CREAM,Enum.Material.Snow,"Ball") end
 end
 washer(-16,42,TEAL,24); washer(17,42,CORAL,-24)
 -- H2 pennant catenaries + bubble columns over forecourt (high, off path)
 local cols={CORAL,GOLD,TEAL,PINK,GREEN,PURP}
 for _,zz in ipairs({44,56}) do
  for i=0,17 do local t=i/17; local x=-26+t*52; local y=17.5-math.sin(t*math.pi)*2.2
   part("HPennant",Vector3.new(1.15,1.7,0.16),CFrame.new(x,y-0.75,zz)*CFrame.Angles(0,0,math.rad((i%2)*14-7)),cols[1+i%6],Enum.Material.Fabric,"Wedge")
   part("HPennantRope",Vector3.new(3.1,0.16,0.16),CFrame.new(x+1.45,y+0.1,zz)*CFrame.Angles(0,0,math.rad(math.cos(t*math.pi)*-9)),DARK,Enum.Material.Fabric) end
 end
 for _,x in ipairs({-24,24}) do
  part("HBubbleBase",Vector3.new(3.2,1.2,3.2),CFrame.new(x,0.6,50),PURP,Enum.Material.Marble,"Cyl")
  for i=0,7 do part("HBubble",Vector3.new(1.5-(i%3)*0.3,1.5-(i%3)*0.3,1.5-(i%3)*0.3),
   CFrame.new(x+math.sin(i*2.2)*1.1,2.2+i*1.55,50+math.cos(i*1.7)*0.9),
   Color3.fromRGB(205,242,255),Enum.Material.Glass,"Ball",0.35) end
 end
 -- H3 showroom turntable west: disc, light ring, convertible, spot cones
 do local x,z=-34,64
  part("HTurnDisc",Vector3.new(24,0.7,24),CFrame.new(x,0.35,z)*CFrame.Angles(0,0,math.pi/2),DARK,Enum.Material.Marble,"Cyl")
  part("HTurnRing",Vector3.new(25,0.5,25),CFrame.new(x,0.18,z)*CFrame.Angles(0,0,math.pi/2),GOLD,Enum.Material.Neon,"Cyl")
  for i=0,11 do local a=i/12*math.pi*2
   part("HTurnLamp",Vector3.new(1.1,1.1,1.1),CFrame.new(x+math.cos(a)*11,0.9,z+math.sin(a)*11),CREAM,Enum.Material.Neon,"Ball") end
  local cf=CFrame.new(x,0.7,z)*CFrame.Angles(0,math.rad(32),0)
  local function P(n,s,o,c,m,sh) return part(n,s,cf*CFrame.new(o),c,m,sh) end
  P("HConvBody",Vector3.new(16,2.4,6.8),Vector3.new(0,2.1,0),PINK,Enum.Material.Metal)
  P("HConvNose",Vector3.new(3.8,1.6,6.3),Vector3.new(8.8,1.75,0),PINK,Enum.Material.Metal)
  P("HConvTub",Vector3.new(7.8,1.1,5.9),Vector3.new(-1.2,3.6,0),CREAM,Enum.Material.Fabric)
  for _,s in ipairs({-1,1}) do
   P("HConvSeat",Vector3.new(2.2,1.9,2.1),Vector3.new(-0.4,4.3,s*1.55),CORAL,Enum.Material.Fabric)
   P("HConvSeatBack",Vector3.new(0.7,2.4,2.1),Vector3.new(-1.7,4.8,s*1.55),CORAL,Enum.Material.Fabric)
   P("HConvMirror",Vector3.new(0.5,0.8,1.3),Vector3.new(3.4,4.6,s*3.6),DARK,Enum.Material.Metal)
   P("HConvLight",Vector3.new(0.4,0.9,1.7),Vector3.new(10.65,2.0,s*2),Color3.fromRGB(255,240,170),Enum.Material.Neon) end
  local shield=P("HConvShield",Vector3.new(0.25,2.5,5.9),Vector3.new(3.2,4.9,0),Color3.fromRGB(150,225,250),Enum.Material.Glass)
  shield.Transparency=0.18 -- solid glossy vehicle glass
  P("HConvWheel2",Vector3.new(1.5,1.5,1.5),Vector3.new(2.2,4.5,-1.55),DARK,Enum.Material.Rubber,"Ball")
  for _,w in ipairs({{5.6,-3.45},{5.6,3.45},{-5.6,-3.45},{-5.6,3.45}}) do
   local wh=P("HConvWheel",Vector3.new(1.15,3.2,3.2),Vector3.new(w[1],1.6,w[2]),DARK,Enum.Material.Rubber,"Cyl")
   wh.CFrame=cf*CFrame.new(w[1],1.6,w[2])*CFrame.Angles(math.pi/2,0,0)
   local hb=P("HConvHub",Vector3.new(1.3,1.8,1.8),Vector3.new(w[1],1.6,w[2]),CREAM,Enum.Material.Metal,"Cyl")
   hb.CFrame=cf*CFrame.new(w[1],1.6,w[2])*CFrame.Angles(math.pi/2,0,0) end
  for _,s in ipairs({-1,1}) do
   part("HSpotPole",Vector3.new(0.5,13,0.5),CFrame.new(x+s*13,6.5,z-9),DARK,Enum.Material.Metal)
   part("HSpotHead",Vector3.new(1.8,1.4,1.8),CFrame.new(x+s*13,13.4,z-9),GOLD,Enum.Material.Neon)
   local cone=part("HSpotCone",Vector3.new(7,13,7),CFrame.new(x+s*7,7,z-4.5)*CFrame.Angles(0,0,s*0.45),Color3.fromRGB(255,240,180),Enum.Material.Glass,"Wedge",0.82) end
 end
 local n=0; for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
 print(string.format("DEEP-H car detail parts=%d",n))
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

 -- BLOCKER: no fall rescue (mining/fishing have one) -- off-map = stuck
 task.spawn(function() while true do task.wait(1)
  for _,pl in ipairs(game:GetService("Players"):GetPlayers()) do
   local hrp=pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
   if hrp and hrp.Position.Y<-25 then hrp.CFrame=CFrame.new(0,6,62) end end end end)
 -- I1 tire + rim display rack west forecourt (stacked tires, chrome rims, sign posts)
 do local x,z=-27,24 -- loop2: was edge-hidden behind truck
  for _,s in ipairs({-1,1}) do part("IRackPost",Vector3.new(0.7,11,0.7),CFrame.new(x+s*5.5,5.5,z),DARK,Enum.Material.Metal) end
  for lvl=0,2 do part("IRackShelf",Vector3.new(12,0.5,3.4),CFrame.new(x,1.2+lvl*3.6,z),TEAL,Enum.Material.Metal)
   for i=0,3 do local tx=x-4.2+i*2.8
    local t=part("ITire",Vector3.new(1.5,2.7,2.7),CFrame.new(tx,2.9+lvl*3.6,z),DARK,Enum.Material.Rubber,"Cyl")
    t.CFrame=CFrame.new(tx,2.9+lvl*3.6,z)*CFrame.Angles(0,0,math.pi/2)
    local r=part("IRim",Vector3.new(1.65,1.5,1.5),CFrame.new(tx,2.9+lvl*3.6,z),({GOLD,CREAM,CORAL,PURP})[1+(i+lvl)%4],Enum.Material.Metal,"Cyl")
    r.CFrame=CFrame.new(tx,2.9+lvl*3.6,z)*CFrame.Angles(0,0,math.pi/2)
    for sp=0,2 do part("IRimSpoke",Vector3.new(1.75,0.32,1.35),CFrame.new(tx,2.9+lvl*3.6,z)*CFrame.Angles(sp*1.05,0,0),CREAM,Enum.Material.Metal) end
   end end
  part("IRackSign",Vector3.new(11,2.0,0.4),CFrame.new(x,12.2,z),CORAL,Enum.Material.SmoothPlastic)
  for i=0,5 do part("IRackDot",Vector3.new(1.0,1.0,0.5),CFrame.new(x-4.5+i*1.8,12.2,z+0.3),CREAM,Enum.Material.Neon,"Ball") end
 end
 -- I2 vacuum + air station east: twin canisters, hose loops, gauge tower, cones
 do local x,z=29,24 -- loop2: was hidden behind board
  part("IVacBase",Vector3.new(11,0.6,6),CFrame.new(x,0.3,z),CREAM,Enum.Material.Concrete)
  for i=0,1 do local vx=x-3+i*6; local col=i==0 and PURP or TEAL
   part("IVacBody",Vector3.new(3.6,6.4,3.6),CFrame.new(vx,3.8,z),col,Enum.Material.Metal,"Cyl")
   part("IVacDome",Vector3.new(3.2,2.0,3.2),CFrame.new(vx,7.8,z),CREAM,Enum.Material.SmoothPlastic,"Ball")
   part("IVacSlot",Vector3.new(1.6,0.5,0.4),CFrame.new(vx,5.6,z+1.85),GOLD,Enum.Material.Neon)
   part("IVacGauge",Vector3.new(1.3,1.3,0.4),CFrame.new(vx,4.4,z+1.85),CREAM,Enum.Material.Glass,"Ball")
   for h=0,3 do local ring=part("IVacHose",Vector3.new(0.5,3.4-h*0.4,3.4-h*0.4),CFrame.new(vx+2.1+h*0.22,4.2,z),DARK,Enum.Material.Rubber,"Cyl")
    ring.CFrame=CFrame.new(vx+2.1+h*0.22,4.2,z)*CFrame.Angles(0,0,math.pi/2) end
   part("IVacNozzle",Vector3.new(0.7,2.2,0.7),CFrame.new(vx+2.6,1.8,z+1.4)*CFrame.Angles(0,0,0.4),GOLD,Enum.Material.Metal,"Wedge")
  end
  for i=0,3 do local cx=x-6+i*4
   part("ICone",Vector3.new(1.7,2.6,1.7),CFrame.new(cx,1.3,z+5.2),Color3.fromRGB(255,120,40),Enum.Material.SmoothPlastic,"Wedge")
   part("IConeBand",Vector3.new(1.35,0.55,1.35),CFrame.new(cx,1.5,z+5.2),CREAM,Enum.Material.Neon)
   part("IConeBase",Vector3.new(2.2,0.35,2.2),CFrame.new(cx,0.2,z+5.2),DARK,Enum.Material.Rubber) end
 end
 -- I3 overhead bubble bridge mid-forecourt (high, clear of path/cameras)
 do local z=-2
  for _,s in ipairs({-1,1}) do part("IBridgePost",Vector3.new(1.1,19,1.1),CFrame.new(s*19,9.5,z),TEAL,Enum.Material.Metal)
   part("IBridgeBall",Vector3.new(2.4,2.4,2.4),CFrame.new(s*19,20.2,z),GOLD,Enum.Material.Neon,"Ball") end
  part("IBridgeBeam",Vector3.new(39,1.6,1.2),CFrame.new(0,18.6,z),CORAL,Enum.Material.Metal)
  for i=0,12 do local bx=-18+i*3
   part("IBridgeBubble",Vector3.new(1.7,1.7,1.7),CFrame.new(bx,16.4-math.sin(i/12*math.pi)*1.6,z),Color3.fromRGB(200,240,255),Enum.Material.Glass,"Ball",0.3)
   part("IBridgeDrop",Vector3.new(0.22,1.8,0.22),CFrame.new(bx,17.6-math.sin(i/12*math.pi)*1.6,z),CREAM,Enum.Material.Fabric) end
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
	local ACCENTS = { Color3.fromRGB(52,140,190), Color3.fromRGB(240,196,80), Color3.fromRGB(76,180,150), Color3.fromRGB(220,92,72) }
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
		pcall(function() p:SetAttribute("LodDecor", true) end)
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
			if (wallLike or named) and not skip and s.Y >= 5.5 then
				walls[#walls + 1] = d
			end
		end
	end
	-- biggest facades first, cap for perf
	table.sort(walls, function(a, b) return math.max(a.Size.X, a.Size.Z) * a.Size.Y > math.max(b.Size.X, b.Size.Z) * b.Size.Y end)
	for _, wall in ipairs(walls) do
		if dressed >= 36 then break end -- perf cap (trim Jan 1)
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
-- Crew B hero model: ceramic-coating turntable display
-- Decorative only (no seat/prompt/collide/query/shadow), off the
-- spawn corridor, vibrant, unique TexKind panel. Vehicles stay
-- parked props (Bobby Jan 1).
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("CoatingDisplay", ws, CFrame.new(28, 0, 72)) then return end -- hero replaces part-built display
	local m = Instance.new("Model"); m.Name = "CrewBCoatingDisplay"; m.Parent = ws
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

	local cx, cz = 28, 72
	-- carbon panel backdrop (unique texture)
	B("CrewBCarbonPanel", 14, 7, 0.5, cx, 4.7, cz + 5.6, 92, 104, 124, Enum.Material.Metal, 0, 0, nil, "carbon")
	B("CrewBCarbonFrame", 14.6, 0.55, 0.7, cx, 8.45, cz + 5.6, 20, 180, 200, Enum.Material.Neon)
	for _, dx in ipairs({ -6.7, 6.7 }) do
		B("CrewBCarbonPost", 0.6, 8.6, 0.6, cx + dx, 4.3, cz + 5.6, 36, 44, 56, Enum.Material.Metal)
	end
	-- turntable + gloss ring
	B("CrewBTurntable", 0.55, 12.5, 12.5, cx, 0.32, cz, 44, 52, 66, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewBGlossRing", 0.3, 10.6, 10.6, cx, 0.72, cz, 20, 220, 235, Enum.Material.Neon, 0, 0, Enum.PartType.Cylinder)
	B("CrewBTurntableTop", 0.35, 9.6, 9.6, cx, 0.85, cz, 235, 242, 248, Enum.Material.Marble, 0, 0, Enum.PartType.Cylinder)
	-- mini coupe display model (decorative: no seat/prompt/drive)
	B("CrewBMiniBody", 8.6, 1.55, 3.7, cx, 1.95, cz, 235, 48, 72, Enum.Material.SmoothPlastic)
	B("CrewBMiniNose", 1.8, 1.05, 3.5, cx + 4.9, 1.7, cz, 214, 36, 60, Enum.Material.SmoothPlastic, 0, -7)
	B("CrewBMiniCabin", 4.3, 1.45, 3.3, cx - 0.5, 3.35, cz, 168, 224, 248, Enum.Material.Glass)
	B("CrewBMiniRoof", 4.5, 0.32, 3.45, cx - 0.5, 4.2, cz, 235, 48, 72, Enum.Material.SmoothPlastic)
	B("CrewBMiniStripe", 8.7, 0.42, 0.85, cx, 2.82, cz, 255, 255, 255, Enum.Material.SmoothPlastic)
	B("CrewBMiniSpoiler", 0.4, 0.28, 3.9, cx - 4.7, 3.5, cz, 36, 40, 48, Enum.Material.SmoothPlastic)
	for _, dz in ipairs({ -1.5, 1.5 }) do
		B("CrewBMiniSpoilerPost", 0.3, 0.9, 0.3, cx - 4.7, 3.0, cz + dz, 36, 40, 48, Enum.Material.Metal)
	end
	for _, dx in ipairs({ -3.0, 3.1 }) do
		for _, dz in ipairs({ -1.95, 1.95 }) do
			B("CrewBMiniWheel", 0.55, 1.75, 1.75, cx + dx, 1.35, cz + dz, 28, 30, 36, Enum.Material.Rubber, 0, 0, Enum.PartType.Cylinder)
			B("CrewBMiniRim", 0.65, 0.95, 0.95, cx + dx, 1.35, cz + dz, 230, 236, 244, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
		end
	end
	for _, dz in ipairs({ -1.25, 1.25 }) do
		B("CrewBMiniLight", 0.3, 0.55, 0.95, cx + 5.72, 1.95, cz + dz, 255, 240, 170, Enum.Material.Neon)
		B("CrewBMiniTail", 0.3, 0.5, 0.95, cx - 4.42, 2.15, cz + dz, 255, 60, 60, Enum.Material.Neon)
	end
	-- coating bottle row + shine stars over the paint
	local bottleCols = { { 20, 200, 220 }, { 255, 199, 44 }, { 120, 230, 140 }, { 255, 122, 200 } }
	for i, c in ipairs(bottleCols) do
		local x = cx - 4.5 + (i - 1) * 1.55
		B("CrewBCoatBottle", 1.05, 1.9, 1.05, x, 1.55, cz - 4.6, c[1], c[2], c[3], Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
		B("CrewBCoatCap", 0.6, 0.55, 0.6, x, 2.75, cz - 4.6, 36, 40, 48, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
		B("CrewBCoatLabel", 1.1, 0.8, 1.1, x, 1.45, cz - 4.6, 255, 255, 255, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
	end
	for i, off in ipairs({ { -2.6, 5.3, -1 }, { 1.8, 5.7, 1.2 }, { 4.4, 4.9, -0.6 } }) do
		B("CrewBShineStar", 0.22, 1.5, 0.42, cx + off[1], off[2], cz + off[3], 255, 244, 170, Enum.Material.Neon, 0, 0)
		B("CrewBShineStar", 0.22, 0.42, 1.5, cx + off[1], off[2], cz + off[3], 255, 244, 170, Enum.Material.Neon, 0, 0)
	end

end)()

----------------------------------------------------------------------
-- Crew C model: foam-arch test rig (SW flank, mirroring the coating
-- display; spawn lane at x=0 stays clear). Decorative only: no
-- seat/prompt/collide/query/shadow, no drivable vehicle. Hero
-- FoamArchRig replaces it when present.
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("FoamArchRig", ws, CFrame.new(-28, 0, 72)) then return end
	local m = Instance.new("Model"); m.Name = "CrewCFoamArchRig"; m.Parent = ws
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
	local cx, cz = -28, 72
	-- carbon-textured wash pad with drain stripes
	B("CrewCFoamPad", 13, 0.4, 9, cx, 0.22, cz, 84, 96, 116, Enum.Material.Metal, 0, 0, nil, "carbon")
	for i = -2, 2 do
		B("CrewCFoamDrain", 11.5, 0.14, 0.55, cx, 0.48, cz + i * 1.7, 20, 200, 220, Enum.Material.Neon)
	end
	-- arch: twin posts, top beam, side arms (separate named segments)
	for _, dx in ipairs({ -4.6, 4.6 }) do
		B("CrewCFoamPost", 0.85, 8.6, 0.85, cx + dx, 4.3, cz, 24, 140, 190, Enum.Material.Metal)
		B("CrewCFoamPostFoot", 2.0, 0.5, 2.0, cx + dx, 0.65, cz, 36, 44, 56, Enum.Material.Metal)
		B("CrewCFoamPostStripe", 0.95, 1.1, 0.95, cx + dx, 6.4, cz, 255, 199, 64, Enum.Material.SmoothPlastic)
		B("CrewCFoamSideArm", 0.5, 0.5, 4.6, cx + dx, 7.6, cz, 24, 140, 190, Enum.Material.Metal)
	end
	B("CrewCFoamBeam", 10.4, 0.95, 0.95, cx, 8.75, cz, 24, 140, 190, Enum.Material.Metal)
	B("CrewCFoamBeamStripe", 10.5, 0.34, 1.0, cx, 8.35, cz, 255, 122, 200, Enum.Material.Neon)
	-- nozzle row under the beam + foam blobs mid-spray
	for i = -3, 3 do
		B("CrewCFoamNozzle", 0.55, 0.85, 0.55, cx + i * 1.35, 7.85, cz, 240, 190, 60, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
		B("CrewCFoamBlob", 0.95, 0.8, 0.95, cx + i * 1.35, 6.9 - (math.abs(i) % 2) * 0.55, cz,
			248, 252, 255, Enum.Material.SmoothPlastic, i * 31, 0, Enum.PartType.Ball)
		B("CrewCFoamBlobSmall", 0.55, 0.5, 0.55, cx + i * 1.35 + 0.45, 6.1 - (math.abs(i) % 2) * 0.4, cz + 0.4,
			214, 240, 255, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	end
	-- side spray wands angled in from the posts
	for _, s in ipairs({ -1, 1 }) do
		B("CrewCFoamWand", 0.34, 3.4, 0.34, cx + s * 4.1, 5.2, cz, 150, 162, 178, Enum.Material.Metal, 0, s * 32)
		B("CrewCFoamWandTip", 0.6, 0.6, 0.6, cx + s * 3.2, 6.55, cz, 255, 90, 90, Enum.Material.Neon, 0, 0, Enum.PartType.Ball)
	end
	-- foam cannon tank + hose coil + bucket at the left post
	B("CrewCFoamTank", 2.3, 3.6, 2.3, cx - 6.3, 2.2, cz + 2.6, 255, 150, 40, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
	B("CrewCFoamTankBand", 2.45, 0.6, 2.45, cx - 6.3, 2.9, cz + 2.6, 30, 44, 72, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewCFoamTankCap", 0.9, 0.6, 0.9, cx - 6.3, 4.3, cz + 2.6, 36, 44, 56, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	B("CrewCFoamGauge", 0.85, 0.85, 0.3, cx - 6.3, 3.55, cz + 1.35, 245, 248, 252, Enum.Material.Glass, 0, 0, Enum.PartType.Cylinder)
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		B("CrewCFoamHoseCoil", 0.62, 0.62, 0.62, cx + 6.2 + math.cos(a) * 1.05, 1.15 + math.sin(a) * 1.05, cz + 2.8,
			36, 40, 48, Enum.Material.Rubber, 0, 0, Enum.PartType.Ball)
	end
	B("CrewCFoamBucket", 1.9, 2.0, 1.9, cx + 6.2, 1.4, cz - 2.4, 20, 200, 220, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
	B("CrewCFoamBucketFoam", 1.7, 0.55, 1.7, cx + 6.2, 2.55, cz - 2.4, 248, 252, 255, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	B("CrewCFoamMitt", 1.25, 0.6, 1.5, cx + 5.2, 0.75, cz - 3.6, 120, 220, 140, Enum.Material.Fabric, 28, 0)
	-- Crew D detail: detail caddy on the pad corner (same footprint,
	-- lane clear) -- crate, three labelled bottles, wheel brush, clay.
	B("CrewCCaddyCrate", 2.6, 1.1, 1.9, cx - 5.4, 0.95, cz - 3.3, 36, 44, 72, Enum.Material.SmoothPlastic)
	B("CrewCCaddyRim", 2.8, 0.28, 2.1, cx - 5.4, 1.58, cz - 3.3, 255, 199, 64, Enum.Material.SmoothPlastic)
	for i, col in ipairs({ { 255, 90, 140 }, { 40, 200, 220 }, { 120, 235, 140 } }) do
		local bx = cx - 6.15 + (i - 1) * 0.78
		B("CrewCCaddyBottle", 0.58, 1.35, 0.58, bx, 2.35, cz - 3.45, col[1], col[2], col[3], Enum.Material.Glass, 0, 0, Enum.PartType.Cylinder)
		B("CrewCCaddyLabel", 0.62, 0.5, 0.62, bx, 2.25, cz - 3.45, 255, 250, 238, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Cylinder)
		B("CrewCCaddyTrigger", 0.5, 0.22, 0.24, bx + 0.28, 3.12, cz - 3.45, 36, 44, 56, Enum.Material.Metal)
	end
	B("CrewCCaddyBrushHandle", 0.3, 1.7, 0.3, cx - 4.55, 2.2, cz - 2.85, 255, 140, 40, Enum.Material.SmoothPlastic, 0, 18)
	B("CrewCCaddyBrushHead", 0.85, 0.55, 0.85, cx - 4.3, 3.05, cz - 2.85, 90, 220, 255, Enum.Material.Fabric, 0, 0, Enum.PartType.Ball)
	B("CrewCCaddyClay", 1.05, 0.32, 0.8, cx - 5.9, 1.85, cz - 2.75, 90, 140, 255, Enum.Material.SmoothPlastic, 22, 0)
end)()
