--!nonstrict
--[[
	Leaf Blower Simulator -- SERVER (single Script, ServerScriptService)
	Generous company-yard hub (~520x420: Leaf Crew Shop, job-board plaza,
	truck yard, reserved lots, park/fountain) + PRIVATE job sites built
	on demand in far slots (16 base, auto-expand 32), teleports only the
	owner, tears down on finish/leave/quit. Two players on the same job
	get independent sites/leaves/piles. 7 BIG whole-yard projects + 6
	QUICK jobs, either tier removable via CONFIG.EnabledTiers.
	VERB = HERDING: aim the wind cone (hold), leaves flutter and clear
	along a crisp line in the client EditableImage leaf-coverage mask;
	cleared mass lands in a visible pile on the nearest tarp only if
	blown toward it -- blow away, or blast too close with turbo/wide,
	and leaves scatter and re-settle. Bag piles at the tarp (E) before
	finishing; bagged share earns a tip. Wet clumps need a close blast
	or rake teeth. Rake (6 / RAKE button) = short precise pulls, no scatter, no fuel.
	Vacuum/mulcher (late) bags directly. Wind gusts periodically push
	loose leaves back; bagged piles are safe. Save/resume exact
	(cleaned indices + piled/bagged counts). No external asset IDs.
	Forked from Pressure Wash v8 infrastructure (hub/sites/masks/QA).
	Sound hooks client-side, EMPTY placeholder IDs (silent until licensed).
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	BlowMinInterval = 0.07,                  -- rate limit (client sends ~10/sec)
	BlowTickDamage = 7.5,                      -- base HP per accepted tick, fan, pressure 0
	RakeDuration = 20, RakeDamageMult = 2,
	ShopPos = Vector3.new(0, 4, -6), ShopBuyRadius = 70, -- Crew C: spawn (0,58) is 64 studs out; 32 made the starter-grant SHOP buy fail at spawn despite READY/next-buy HUD (sites are thousands of studs away, so hub-only still holds)
	JobResetCooldown = 45,                    -- legacy field; private sites re-leafy by rebuilding fresh
	-- TIER REMOVAL (v4.1): flip a flag to false and that whole tier is
	-- gone -- its jobs are never built from JOB_DEFS (no leaf, no signs,
	-- not in StateUpdate), and quick-tier set-piece geometry (the marked
	-- QUICK-JOB SET PIECES section) never builds. Nothing else branches
	-- on tier except per-job finish/bonus thresholds and sign label/color.
	-- Saved progress for a disabled tier's job is discarded on load
	-- (validateSavedJob finds no such job); re-enabling restores the tier
	-- exactly, big-job saves untouched either way. (Disabling BIG instead
	-- shifts quick leaf seeds, since seeding is by job order; a saved
	-- quick job then fails the leafTotal check and is discarded safely.)
	-- Deleting the defs (and
	-- the set-piece section) also works if removal becomes permanent.
	EnabledTiers = { big = true, quick = true },
	FinishMinPct = 70,                        -- DEFAULT finish % (big jobs; per-job finishPct overrides)
	BonusAtPct = 45,                          -- DEFAULT bonus-request % (big jobs; per-job bonusAtPct overrides)
	BonusExtrasPct = 80,                      -- Extras zone % needed for the bonus
	BonusPayMult = 1.15,                      -- +15% pay when the bonus is met
	AutosaveInterval = 120,
	DataStoreName = "LeafBlower_v1",
	-- Save/resume: cleaned patch indices are only valid for this surface
	-- layout. Bump when job surfaces change; stale saves are discarded.
	SaveSurfaceVersion = 1, -- v7 fine leaf cells: v6 saved indices invalid, discarded safely
	ProgressSaveMinInterval = 8, -- throttle DataStore writes from blow triggers
	-- Perf caps (streaming OFF: built sites replicate to everyone)
	HubPartCap = 6600, SitePartCap = 3400, MaxNpcs = 48,
	-- Wave 4: BIG sites are the perf risk (streaming OFF, ~2.55k
	-- parts each replicating to everyone). Cap concurrent BIG
	-- sites; extra BIG takes queue FIFO with a toast, QUICK takes
	-- always allowed. 8 big ~= hub 5.9k + 8x2.55k = ~26k parts.
	MaxConcurrentBigSites = 8,
	Coop = { Enabled = false, PaySplit = "equal", CrewCap = 2,
		InviteExpiry = 60, InviteCooldown = 3, DeclineCooldown = 30 }, -- r5-r7, OFF default
	-- Round 6 vehicle/progression defaults (queued in MORNING-DECISIONS):
	Vehicle = { PassengerSeat = false, AutoReturn = false, AutoReturnSeconds = 90 }, -- Jan 1: parked decoration only
	Prestige = { Enabled = true, RequiredJobs = 100, Max = 5, PayBonusPer = 0.02, CoinBonus = 2500 },
	Seasonal = { Enabled = false, Event = "autumn_festival", PayMult = 1.10, DecorCap = 300 }, -- OFF default; decor <=300 hub parts
	Contracts = { Enabled = true, DailyGoal = 2, DailyReward = 50, WeeklyGoal = 12, WeeklyReward = 300 },
	-- Round 8 toggles, OFF default (Workspace attributes DayNightEnabled /
	-- WeatherEnabled override). Visual/schedule only, no economy effect.
	DayNight = { Enabled = false, DayLengthSec = 720, StartClock = 15.3 },
	Weather = { Enabled = false },
}

-- CREW (real, persisted): stats/wages match the WORKERS cards.
-- Wage is charged ONLY on a finished job, only for crew who actually
-- cleared or bagged leaves on it: QUICK = asking wage, BIG = wage x6 (long job),
-- total capped at 35% of the owner's share so wages can never
-- softlock/negative a payday. Hiring/firing/assigning is free.
CONFIG.WorkerCap = 3
CONFIG.WorkerRoles = { "Blower", "Raker", "Bagger", "Mulcher" }
CONFIG.WorkerDefs = {
	{ id = 1, name = "Alex R.", speed = 5, skill = 3, stamina = 3, wage = 55, role = "Blower" },
	{ id = 2, name = "Jordan M.", speed = 5, skill = 4, stamina = 3, wage = 60, role = "Raker" },
	{ id = 3, name = "Sam K.", speed = 2, skill = 2, stamina = 2, wage = 30, role = "Bagger" },
	{ id = 4, name = "Riley T.", speed = 2, skill = 3, stamina = 2, wage = 35, role = "Mulcher" },
	{ id = 5, name = "Casey L.", speed = 3, skill = 4, stamina = 4, wage = 55, role = "Blower" },
	{ id = 6, name = "Jamie P.", speed = 4, skill = 5, stamina = 2, wage = 55, role = "Raker" },
	{ id = 7, name = "Taylor W.", speed = 4, skill = 2, stamina = 3, wage = 45, role = "Bagger" },
	{ id = 8, name = "Morgan D.", speed = 5, skill = 3, stamina = 5, wage = 65, role = "Mulcher" },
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

-- Nozzles: radius (studs), damage mult, per-leaf-type effectiveness.
-- Gear/geometry balance (QA duration sim, calibrated to Bobby's v3 play):
-- the old fan (radius 3.6) + old pressure/nozzle mults made a house ~22 min
-- at starter gear and ~5.7 min upgraded (4.7x blow speedup) against
-- targets of 30-40 / 15-20. The starter fan is now a focused 2.8-radius
-- blow (area rate ~0.60x of the 3.6 fan, more aiming), and pressure /
-- nozzle damage are compressed so full upgraded gear (surface+turbo+jet+
-- rake+pressure3) is ~2.3x starter blow speed, not 4.7x. Leaf HP is
-- unchanged -- no spongy leaf. Surface cleaner keeps the huge flat swath
-- (radius 3.8, walls weak via the blow wall penalty); jet keeps its
-- pinpoint wet/twig effectiveness; rake stays 2x for 20s. NOTE for the
-- QA sim: its starter RATE was calibrated at fan radius 3.6, so it must
-- scale RATE by (fanRadius/3.6)^2 (and gear factors are absolute vs that
-- calibration) or it will keep reporting the old ~22/~5.7 numbers.
local NOZZLES = {
	fan     = { radius = 2.0, dmg = 1.0, eff = { dry = 1.15, drift = 0.85, wet = 0.35, twig = 0.55 } }, -- standard wind cone
	jet     = { radius = 1.05, dmg = 1.9, eff = { dry = 1.0, drift = 0.9, wet = 1.8, twig = 1.5 } }, -- concentrator: wet clumps up close
	turbo   = { radius = 2.1, dmg = 1.45, eff = { dry = 1.3, drift = 1.2, wet = 1.1, twig = 1.1 } }, -- backpack power; scatters if too close
	surface = { radius = 3.6, dmg = 0.72, eff = { dry = 1.25, drift = 1.0, wet = 0.3, twig = 0.45 } }, -- wide sweep nozzle, flat ground only
	vacuum  = { radius = 2.2, dmg = 0.62, eff = { dry = 1.1, drift = 0.95, wet = 0.7, twig = 0.8 } }, -- late mulcher-vac: bags directly, no pile
}
-- XP per patch is fractional (a full house is now ~1,100 patches): patch XP
-- halved in the retune so a whole first job still lands ~2 levels and level
-- gates track job order. Leaf HP is UNCHANGED -- longer jobs come from more
-- surface, never spongier leaf.
-- v7 FINE DIRT CELLS: ~0.95-stud pitch cells (was 1.95 patches 1.5-2.35
-- wide). Blow damage falls off with distance from stream center, so a
-- sweep leaves a clean LINE with leafy edges; pointing at one spot only
-- cleans a small circle. HP is per-cell (dwell ~2-4 ticks center-stream
-- for dry/drift at starter fan; wet/twig want jet/turbo/rake).
local LEAF_TYPES = {
	dry   = { hp = 16, xp = 0.02, color = Color3.fromRGB(196, 110, 38), mat = Enum.Material.Ground, transp = 0.05, refl = 0 },
	drift = { hp = 24, xp = 0.025, color = Color3.fromRGB(150, 62, 30), mat = Enum.Material.Ground, transp = 0.02, refl = 0 },
	wet   = { hp = 42, xp = 0.035, color = Color3.fromRGB(92, 54, 30), mat = Enum.Material.Ground, transp = 0.0, refl = 0.3 },
	twig  = { hp = 33, xp = 0.03, color = Color3.fromRGB(110, 78, 44), mat = Enum.Material.Wood, transp = 0.0, refl = 0 },
}
-- Tiered upgrades: index = tier reached (1..n). Tier 0 = starter gear.
-- Retune prices scale with the doubled house pay (1400..9000). Crew-C
-- research round: a one-time 350 starter grant makes the first buy
-- land inside the first minute (tank 300 / pressure+hose 350 in SHOP
-- at the compact hub) instead of after a 4-6 min first QUICK job;
-- Maple House pay (~1400 at 100%,
-- ~1260 at 90%+tip) then covers pressure1+tank1 (650) with room for hose1
-- or the jet -- a real choice, not the whole shop.
-- Pressure tiers are deliberately modest (+12%ish each): with the old
-- 1.5/2.2/3.2/4.6 ladder, pressure alone blew the upgraded-duration
-- target. Progression feel now comes from nozzle width/specialization
-- and rake as much as raw PSI. (Prices unchanged -- see SERVER-NOTES.)
local PRESSURE_MULT = { [0] = 1.0, 1.12, 1.24, 1.36, 1.52 }
local PRESSURE_PRICE = { 350, 1100, 2600, 5500 }
local TANK_MAX = { [0] = 100, 160, 240, 360, 520 }
local TANK_PRICE = { 300, 900, 2200, 4800 }
local HOSE_RANGE = { [0] = 28, 38, 50, 65 }
local HOSE_PRICE = { 350, 1000, 2400 }
local ONE_TIME_PRICE = { nozzle_jet = 450, nozzle_turbo = 2200, nozzle_surface = 3600, rake = 900, nozzle_vacuum = 5200 }
-- Drain: starter tank = ~67s of continuous blow (0.22 -> 0.17 when
-- houses doubled, -> 0.15 with the focused fan: at the slower starter
-- pace a 34-38 min house needs ~16-18 refill trips, inside the 12-18
-- budget; every lot has a toggleable spigot + hydrants nearby, so trips
-- are short). Rake drains at half rate.
local TANK_DRAIN_PER_TICK = 0.15
local RAKE_DRAIN_PER_TICK = 0.075

local function xpForNext(level) return 45 + (level - 1) * 28 end
-- Wave3 save-fuzz guard: NaN/inf/huge/wrong-type -> default, else clamped.
-- (math.max(0, NaN) is NaN in Luau; NaN coins made every price check pass.)
local function finiteNum(v, default, lo, hi)
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then return default end
	return math.clamp(n, lo, hi)
end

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
for _, name in ipairs({ "BlowAim", "BuyUpgrade", "TakeJob", "FinishJob", "SetNozzle", "ToggleRake", "DriveInput", "LeaveJob", "StateUpdate", "Toast", "BlowFX", "LeafInit", "LeafStroke", "LeafClear", "LeafGust", "OpenPanel", "SetSoundPrefs", "CoopInvite", "CoopRespond", "CoopCancel", "PrestigeRequest",
	"LeafStrokeBatch", "WorkerAction" }) do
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
worldRoot.Name = "LeafBlowerWorld"
worldRoot.Parent = Workspace
-- Builders parent into `world`; site builds swap it to the site folder
-- (and restore it after), so every model(world,...) in the reused v5
-- builders lands inside the instance and dies with it on teardown.
local world = worldRoot
local HUB_SPAWN = Vector3.new(0, 3.2, 58)
local HUB_TRUCK_POS = Vector3.new(38, 0, -34) -- parked prop by the shop
local currentSiteOwner = nil -- player whose site is being built (prompt ownership)
local siteHomeowners = {}
local npcs = {} -- all NPC people (hub cast + site homeowners) -- per-instance homeowner NPC entries (pruned on teardown)
local activeInstances = {} -- instance job tables currently built
local spawnSiteHomeowner -- function(instance), assigned in NPC section
local leaveJobFn -- function(player), assigned in JOB FLOW (site sign prompt)
local bagPileFn -- function(player, instance, tarp), assigned in JOB FLOW (tarp prompt)

-- Forward declarations: interactable prompts are built with the world but
-- their handlers need player data / toasts, which are defined further down.
local playerData = {} -- Player -> data table (filled in PLAYER DATA section)
local toast -- function(player, msg), defined in PLAYER DATA section
local updatePatchVisual -- v8: no-op (leaf visual is client EditableImage masks)
local sendLeafInit -- function(player, job), defined in JOB FLOW section
local refillPoints = {} -- { pos, on, owner? }: hub points owner=nil; site points pruned on teardown
local broadcastState -- function(), defined in JOB FLOW

---------------------------------------------------------------- BUILD HELPERS
local rng = Random.new(20261230)
local partCount = 0

-- RELOCATION: global build offset applied in P() (every geometry
-- builder funnels through P/box/LP/sign/promptAnchor). v6 calls the
-- reused v4/v5 builders with OFF = slotCenter - templateCenter for a
-- private site (or the hub offset for shop/plaza) and resets OFF to 0
-- after. Anything a builder STORES as a world position (refill
-- points, gate hinge CFrames, ladder/roof teleport targets, direct
-- .CFrame assignments) captures ox/oz = OFF at build time and adds it
-- explicitly -- audited per builder in v5, still true per instance.
-- Leaf specs stay in template-local coords and are translated by the
-- same instance offset when the site's leaf parts are created.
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
	-- v7 texture pass: deterministic per-part shade jitter on natural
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
	-- v8: shadows default ON for real masses (contact shadows sell
	-- realism); thin overlays/speckle opt out via query=false.
	-- Wave 4 trim: tiny/thin non-colliding decor never casts, even
	-- when a builder asked for shadow=true (plank lines, acorns,
	-- tufts, grain: invisible shadows, real Future cost).
	local maxDim = math.max(size.X, size.Y, size.Z)
	local minDim = math.min(size.X, size.Y, size.Z)
	local tinyDecor = opts.collide ~= true
		and (maxDim < 0.9 or minDim < 0.12)
	p.CastShadow = not tinyDecor and (opts.shadow == true
		or (opts.shadow ~= false and opts.query ~= false
			and (opts.transp or 0) < 0.5 and maxDim >= 0.5))
	-- Wave 4 detail LOD tag: client hides DetailDecor past a radius.
	-- Decor ONLY: never colliding, never gameplay (tarp/pile/bag/
	-- sign/prompt/hydrant excluded by name). Whitelisted thin
	-- overlays tag at any length; other query-off small parts tag
	-- by size.
	local nm = p.Name
	local excluded = string.find(nm, "Tarp", 1, true)
		or string.find(nm, "Pile", 1, true)
		or string.find(nm, "Bag", 1, true)
		or string.find(nm, "Sign", 1, true)
		or string.find(nm, "Prompt", 1, true)
		or string.find(nm, "Anchor", 1, true)
		or string.find(nm, "Hydrant", 1, true)
	if not excluded and opts.collide ~= true and (opts.transp or 0) < 0.95 then
		local overlay = string.find(nm, "Speckle", 1, true)
			or string.find(nm, "MowStripe", 1, true)
			or string.find(nm, "WoodGrain", 1, true)
			or string.find(nm, "Litter", 1, true)
			or string.find(nm, "Drift", 1, true)
			or string.find(nm, "Garland", 1, true)
			or string.find(nm, "Bunting", 1, true)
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

-- v7 procedural texture overlays: thin speckle/grain parts scattered on a
-- flat surface (template-local coords; OFF applies via box()). Deterministic
-- per seed so sites rebuild identically. Query/collide off, no shadow.
local function speckle(parent, cx, cz, w, d, y, count, colors, material, seed, sMin, sMax)
	local r = Random.new(seed)
	for _ = 1, count do
		local sx = r:NextNumber(sMin or 0.25, sMax or 0.8)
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
	-- back face: poster panel WITH text (blank cream slab in renders)
	local backPoster = box(parent, x - fx * 0.16, y, z - fz * 0.16, w * 0.92, h * 0.92, 0.14,
		Color3.fromRGB(238, 230, 214), Enum.Material.SmoothPlastic, yawDeg,
		{ name = "SignBackPoster", query = false })
	local backGui = Instance.new("SurfaceGui")
	backGui.Face = Enum.NormalId.Back
	backGui.CanvasSize = Vector2.new(w * 40, h * 40)
	backGui.Parent = backPoster
	local backLabel = Instance.new("TextLabel")
	backLabel.Size = UDim2.fromScale(1, 1)
	backLabel.BackgroundTransparency = 1
	backLabel.Text = text
	backLabel.TextColor3 = Color3.fromRGB(90, 62, 36)
	backLabel.Font = Enum.Font.GothamBold
	backLabel.TextScaled = true
	backLabel.Parent = backGui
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
	grass = Color3.fromRGB(96, 128, 62), grassDark = Color3.fromRGB(76, 106, 52),
	asphalt = Color3.fromRGB(52, 54, 60), concrete = Color3.fromRGB(178, 180, 182),
	concreteDark = Color3.fromRGB(140, 142, 146), curb = Color3.fromRGB(200, 200, 200),
	white = Color3.fromRGB(245, 245, 242), trim = Color3.fromRGB(250, 250, 248),
	glass = Color3.fromRGB(92, 126, 148), wood = Color3.fromRGB(146, 104, 64),
	woodDark = Color3.fromRGB(104, 72, 42), trunk = Color3.fromRGB(96, 68, 44),
	leaf = Color3.fromRGB(196, 104, 34), leafDark = Color3.fromRGB(150, 62, 30),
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
	for i = 1, 2 do -- bark bands break the smooth trunk cylinder
		P(t, Vector3.new(0.34 * scale, (1.42 - i * 0.14) * scale, (1.42 - i * 0.14) * scale),
			CFrame.new(x + lean * 0.02 * i * scale, trunkH * (0.2 + i * 0.22), z)
				* CFrame.Angles(math.rad(lean), 0, math.rad(90)),
			Color3.fromRGB(74, 54, 36), Enum.Material.Wood,
			{ name = "BarkBand", shape = Enum.PartType.Cylinder, query = false })
	end
	for _ = 1, 3 do -- acorns in the litter
		local a = rng:NextNumber(0, 6.28)
		local rr = rng:NextNumber(1.6, 4.6) * scale
		P(t, Vector3.new(0.34 * scale, 0.44 * scale, 0.34 * scale),
			CFrame.new(x + math.cos(a) * rr, 0.3, z + math.sin(a) * rr),
			Color3.fromRGB(146, 102, 52), Enum.Material.Wood,
			{ name = "Acorn", shape = Enum.PartType.Ball, query = false })
	end
	-- mulch ring at the base
	P(t, Vector3.new(0.22, 4.6 * scale, 4.6 * scale),
		CFrame.new(x, 0.11, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(74, 54, 36), Enum.Material.Ground,
		{ name = "MulchRing", shape = Enum.PartType.Cylinder, query = false })
	-- fallen-leaf litter ring: flat autumn discs + quads under canopy
	for _ = 1, 9 do
		local a = rng:NextNumber(0, 6.28)
		local rr = rng:NextNumber(2.2, 5.2) * scale
		P(t, Vector3.new(0.09, rng:NextNumber(1.4, 2.6) * scale, rng:NextNumber(1.2, 2.2) * scale),
			CFrame.new(x + math.cos(a) * rr, 0.16, z + math.sin(a) * rr)
				* CFrame.Angles(0, rng:NextNumber(0, 3.14), math.rad(90)),
			({ Color3.fromRGB(188, 96, 36), Color3.fromRGB(164, 66, 30),
				Color3.fromRGB(212, 138, 48) })[rng:NextInteger(1, 3)],
			Enum.Material.Ground, { name = "LeafLitter", shape = Enum.PartType.Cylinder, query = false })
	end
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
		local families = {
			{ Color3.fromRGB(204, 108, 32), Color3.fromRGB(168, 66, 28), Color3.fromRGB(226, 146, 44) },
			{ Color3.fromRGB(178, 52, 36), Color3.fromRGB(146, 40, 32), Color3.fromRGB(204, 84, 40) },
			{ Color3.fromRGB(220, 166, 48), Color3.fromRGB(196, 128, 34), Color3.fromRGB(232, 190, 76) },
			{ Color3.fromRGB(150, 96, 36), Color3.fromRGB(122, 70, 30), Color3.fromRGB(176, 122, 48) },
		}
		local greens = families[math.floor(rng:NextNumber(1, 4.99))]
		local blobs = { { 0, 0.6, 0, 7.6 }, { 2.7, 1.7, 1.1, 5.2 }, { -2.7, 1.5, -1, 4.9 },
			{ 0.5, 3.1, -0.5, 4.7 }, { -1.6, 0.2, 2.4, 4.2 }, { 2.2, 0.1, -2.3, 4.0 },
			{ -0.6, 2.2, 2.2, 3.8 }, { 1.4, 2.6, 1.8, 3.5 } }
		-- dark underside mass so the canopy has depth from below
		P(t, Vector3.new(8.6 * scale, 2.6 * scale, 8.6 * scale),
			CFrame.new(x, trunkH + 1.9 * scale, z),
			Color3.new(greens[2].R * 0.62, greens[2].G * 0.62, greens[2].B * 0.62),
			Enum.Material.Grass, { name = "CanopyShade", shape = Enum.PartType.Ball, query = false })
		for i, b in ipairs(blobs) do
			local jx, jz = rng:NextNumber(-0.4, 0.4), rng:NextNumber(-0.4, 0.4)
			P(t, Vector3.new(b[4] * scale, b[4] * 0.82 * scale, b[4] * scale),
				CFrame.new(x + (b[1] + jx) * scale, trunkH + 2.4 * scale + b[2] * scale, z + (b[3] + jz) * scale),
				greens[(i % 3) + 1], Enum.Material.Grass,
				{ name = "Canopy", shape = Enum.PartType.Ball, shadow = true, query = false })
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
	for i = 1, (noFlowers and 0 or 7) do
		P(parent, Vector3.new(0.3, 0.3, 0.3),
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
	LP(car, base, 0, 4.0, -0.6, 5.2, 2.0, 6.4, C.glass, Enum.Material.Glass, 0, 0, 0, { name = "CabinGlass", transp = 0.22, collide = true, shadow = true, refl = 0.4 })
	-- sloped hood + trunk wedges and raked windshield/rear glass
	LP(car, base, 0, 3.15, 4.9, 5.7, 1.15, 3.6, bodyColor, Enum.Material.Metal, 0, 0, 0, { name = "Hood", wedge = true, shadow = true })
	LP(car, base, 0, 3.2, -5.3, 5.7, 1.0, 2.6, bodyColor, Enum.Material.Metal, 0, 180, 0, { name = "TrunkDeck", wedge = true, shadow = true })
	LP(car, base, 0, 4.25, 2.95, 5.0, 0.16, 2.3, C.glass, Enum.Material.Glass, -32, 0, 0, { name = "Windshield", transp = 0.1, refl = 0.55 })
	LP(car, base, 0, 4.3, -4.05, 5.0, 0.16, 2.0, C.glass, Enum.Material.Glass, 30, 0, 0, { name = "RearGlass", transp = 0.22, refl = 0.4 })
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
	-- interior layer: warm room glow, curtains, sill plant (reads
	-- inhabited at eye level instead of flat blue glass)
	LP(g, wb, 0, 0, 0.02, 2.7, 3.9, 0.06, Color3.fromRGB(255, 214, 160),
		Enum.Material.Neon, 0, 0, 0, { query = false, shadow = false, name = "RoomGlow" })
	for _, sx in ipairs({ -1, 1 }) do
		LP(g, wb, sx * 1.12, 0.15, 0.3, 0.62, 3.9, 0.07,
			Color3.fromRGB(168, 92, 66), Enum.Material.Fabric, 0, 0, 0,
			{ query = false, shadow = false, name = "Curtain" })
	end
	LP(g, wb, 0.62, -1.72, 0.3, 0.62, 0.55, 0.07, Color3.fromRGB(150, 84, 52),
		Enum.Material.Clay, 0, 0, 0, { query = false, shadow = false, name = "PlantPot" })
	for i = 0, 2 do
		LP(g, wb, 0.62 + (i - 1) * 0.36, -1.05 + (i % 2) * 0.28, 0.3,
			0.34, 0.72, 0.07, Color3.fromRGB(52, 110, 58), Enum.Material.Grass,
			0, 0, (i - 2) * 18, { query = false, shadow = false, name = "PlantLeaf" })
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
		0, 0, 0, { name = "Walls", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			LP(house, base, sx * (w / 2 - 0.1), h / 2 + 1, sz * (d / 2 - 0.1), 0.7, h, 0.7, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		end
	end
	-- siding lines / brick courses on front + both sides
	-- Round 4: 0.82 lines vanished at eye distance; 0.70 reads as siding.
	local lineColor = opts.style == "brick" and Color3.fromRGB(172, 150, 134)
		or Color3.new(wall.R * 0.70, wall.G * 0.70, wall.B * 0.72)
	local step = opts.style == "brick" and 1.25 or 1.5 -- v7 denser courses/siding
	for y = 2.2, h, step do
		LP(house, base, 0, y, d / 2 + 0.06, w, 0.22, 0.12, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(house, base, -w / 2 - 0.06, y, 0, 0.12, 0.22, d, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(house, base, w / 2 + 0.06, y, 0, 0.12, 0.22, d, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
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
			{ name = "RoofSlab", collide = true, shadow = true })
		for r = 1, 7 do -- shingle rows up the slope (v7 denser)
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
		for gi = 0, 5 do -- leaf clog mounds spilling from the gutter
			LP(house, base, -w / 2 + 3 + gi * (w - 6) / 5, 1 + h + 0.12,
				s * (d / 2 + 1.85), 3.4, 0.85, 1.15,
				gi % 2 == 0 and C.leaf or C.leafDark, Enum.Material.Ground,
				0, gi * 23, 0, { query = false, shape = Enum.PartType.Ball, name = "GutterLeaves" })
		end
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

	-- woodpile against the side wall + tarp over it
	for row = 0, 2 do
		for i = 0, 4 - row do
			P(house, Vector3.new(3.4, 0.85, 0.85),
				base * CFrame.new(w / 2 + 2.0, 0.65 + row * 0.85,
					-d / 4 + i * 1.0 + row * 0.5) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(120, 86, 54), Enum.Material.Wood,
				{ name = "FirewoodLog", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	LP(house, base, w / 2 + 2.0, 3.35, -d / 4 + 1.6, 3.9, 0.28, 5.6,
		Color3.fromRGB(52, 92, 140), Enum.Material.Fabric, 0, 0, 6,
		{ query = false, name = "WoodpileTarp" })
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
			{ name = "PorchDeck", collide = true, shadow = true })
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
		for gi = 1, 7 do -- v7 plank grain lines on porch deck
			LP(house, base, -w / 8, 1.33, d / 2 + 0.6 + gi * 0.8, pw - 1, 0.05, 0.1,
				C.woodDark, Enum.Material.Wood, 0, 0, 0, { name = "WoodGrain", query = false, transp = 0.3 })
		end
		LP(house, base, -w / 8, 9.6, d / 2 + 3.4, pw + 1.6, 0.5, 7.4, roofC, Enum.Material.Slate, 6, 0, 0,
			{ name = "PorchRoof", collide = true, shadow = true })
		LP(house, base, -w / 8 - pw / 2 + 0.3, 2.6, d / 2 + 5.9, 0.3, 0.35, 0.3, C.trim, Enum.Material.Wood)
		LP(house, base, -w / 8, 3.1, d / 2 + 6.15, pw, 0.3, 0.3, C.trim, Enum.Material.Wood, 0, 0, 0, { name = "PorchRail" })
		-- porch life: welcome mat, mum pots, boots, rocking chair
		LP(house, base, doorX, 1.38, d / 2 + 3.4, 4.4, 0.12, 2.6,
			Color3.fromRGB(128, 84, 52), Enum.Material.Fabric, 0, 0, 0,
			{ name = "WelcomeMat", query = false })
		for _, mx in ipairs({ doorX - 3.6, doorX + 3.6 }) do
			P(house, Vector3.new(1.9, 1.8, 1.9),
				base * CFrame.new(mx, 2.2, d / 2 + 4.6),
				Color3.fromRGB(168, 92, 60), Enum.Material.SmoothPlastic,
				{ name = "PorchMumPot", shape = Enum.PartType.Cylinder,
					collide = true })
			P(house, Vector3.new(2.9, 2, 2.9),
				base * CFrame.new(mx, 4, d / 2 + 4.6),
				Color3.fromRGB(220, 150, 52), Enum.Material.Grass,
				{ name = "PorchMum", shape = Enum.PartType.Ball,
					query = false })
		end
		for _, bx in ipairs({ doorX - 5.6, doorX - 4.8 }) do
			LP(house, base, bx, 1.85, d / 2 + 1.6, 0.7, 1.1, 1.6,
				Color3.fromRGB(74, 56, 42), Enum.Material.Rubber, 0, 0, 0,
				{ name = "PorchBoot", query = false })
		end
		local chairX = -w / 8 + pw / 2 - 3.4
		LP(house, base, chairX, 2.2, d / 2 + 3.6, 2.4, 0.3, 2.4,
			C.wood, Enum.Material.Wood, 0, 0, 0,
			{ name = "RockingChairSeat", collide = true })
		LP(house, base, chairX, 4.2, d / 2 + 2.6, 2.4, 3.8, 0.3,
			C.wood, Enum.Material.Wood, 0, 0, 0,
			{ name = "RockingChairBack", query = false })
		for _, rx in ipairs({ -1, 1 }) do
			LP(house, base, chairX + rx * 1.05, 1.5, d / 2 + 3.6, 0.28,
				0.28, 3.6, C.woodDark, Enum.Material.Wood, 0, 0, 0,
				{ name = "Rocker", query = false })
		end
	end

	-- attached garage on local +X: volume, panelled door, small roof
	if opts.garage then
		local gx, gw, gd, gh = w / 2 + 8.5, 17, d - 4, 10
		LP(house, base, gx, gh / 2 + 0.5, 1, gw, gh, gd, wall, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "Garage", collide = true, shadow = true })
		for y = 2.2, gh, 2.3 do
			LP(house, base, gx, y, 1 + gd / 2 + 0.06, gw, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		end
		-- pitched garage roof (slab pair + ridge roll + fascia), not a slab
		local gRoofH, gSlope = 3.4, math.deg(math.atan2(3.4, gd / 2 + 1.2))
		local gSlopeLen = math.sqrt((gd / 2 + 1.2) ^ 2 + gRoofH ^ 2)
		for _, gs2 in ipairs({ 1, -1 }) do
			LP(house, base, gx, gh + 0.9 + gRoofH / 2, 1 + gs2 * (gd / 4 + 0.3), gw + 2, 0.5, gSlopeLen,
				roofC, Enum.Material.Slate, gs2 * gSlope, 0, 0,
				{ name = "GarageRoof", collide = true, shadow = true })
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
		-- garage door with panel grid + window row (leaf job surface for job 4)
		local gz = 1 + gd / 2
		LP(house, base, gx, 4.6, gz + 0.18, 13.4, 8.6, 0.35, Color3.fromRGB(226, 228, 230), Enum.Material.Metal, 0, 0, 0,
			{ name = "GarageDoor", collide = true, shadow = true })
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
	local n = math.max(1, math.floor(len / 5.2))
	for row = 0, 1 do
		for i = 0, n do
			local t = (i + row * 0.5) / (n + 0.5)
			if t <= 1 then
				local off = (row == 0 and -0.9 or 0.9) + rng:NextNumber(-0.5, 0.5)
				local hx = x1 + (x2 - x1) * t + perpX * off + rng:NextNumber(-0.8, 0.8)
				local hz = z1 + (z2 - z1) * t + perpZ * off + rng:NextNumber(-0.8, 0.8)
				local s = rng:NextNumber(3.9, 6.6)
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
	local greens = { Color3.fromRGB(88, 118, 56), Color3.fromRGB(150, 104, 44), Color3.fromRGB(72, 104, 50), Color3.fromRGB(172, 112, 48) }
	for _ = 1, count do
		local t = r:NextNumber()
		local x = x1 + (x2 - x1) * t + r:NextNumber(-0.7, 0.7)
		local z = z1 + (z2 - z1) * t + r:NextNumber(-0.7, 0.7)
		local h = r:NextNumber(0.55, 1.05)
		P(parent, Vector3.new(r:NextNumber(0.7, 1.15), h, r:NextNumber(0.7, 1.15)),
			CFrame.new(x, h / 2, z) * CFrame.Angles(r:NextNumber(-0.14, 0.14), r:NextNumber(0, 3.14), r:NextNumber(-0.14, 0.14)),
			greens[r:NextInteger(1, 4)], Enum.Material.Grass,
			{ name = "GrassTuft", mesh = "cone", query = false })
	end
end

---------------------------------------------------------------- INTERACTABLES
-- ProximityPrompt helper. Server validates HRP distance <= 16 on trigger
-- (prompt itself shows at 11). Headless stub note: the mock runtime's
-- Instance proxy has no "Triggered" event, so the connect is guarded --
-- prompts still build headless, handlers just never fire there.
-- Bobby's prompt standard: hold-to-teleport prompts (climb / return
-- to hub / enter) hold E for 0.6s; other prompts short E hold / tap.
-- Teleport prompts are recognised by their action text so every
-- ladder/roof/leave call site gets the standard automatically.
local R5 -- round 5 vehicle+coop, defined after promptAnchor
local function addPrompt(anchor, actionText, objectText, handler, opts)
	opts = opts or {}
	local owner = currentSiteOwner -- site prompts belong to the site owner only
	local lower = string.lower(actionText or "")
	local teleport = opts.teleport or string.find(lower, "climb", 1, true)
		or string.find(lower, "return to hub", 1, true)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = actionText
	pr.ObjectText = objectText
	pr.HoldDuration = opts.hold or (teleport and 0.6 or 0.25)
	pr.MaxActivationDistance = opts.distance or 12
	pr.RequiresLineOfSight = false
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pr.ClickablePrompt = true
	pr.Parent = anchor
	if pr.Triggered then
		pr.Triggered:Connect(function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root and (root.Position - anchor.Position).Magnitude <= 16 then
				if R5 and R5.byPlayer[player]
					and not string.find(string.lower(actionText or ""), "truck", 1, true) then
					if toast then toast(player, "The vacuum truck is a parked display.") end
					return
				end
				if owner and player ~= owner
					and not (playerData[player] and playerData[player].job
						and playerData[player].job.owner == owner
						and R5 and R5.isMember(playerData[player].job, player)) then
					if toast then toast(player, "This is someone else's private job site.") end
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
	return P(parent, Vector3.new(1, 1, 1), CFrame.new(x, y, z), C.white,
		Enum.Material.SmoothPlastic, { name = name or "PromptAnchor", transp = 1, query = false })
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
				and ("Leaf vacuum truck - parked display")
				or "Leaf vacuum truck - parked display"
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
			"Leaf vacuum truck - parked display",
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
		return job and job.name or "job"
	end
	function R5.jobLevel(job)
		return job and job.level or 1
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
				R.LeafStrokeBatch:FireClient(member,
					{ jobId = job.id, slot = job.slot, strokes = strokes })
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

-- Movable prop group: prompt slides every part by `slide` and back,
-- revealing the leaf underneath. Anchor rides along with the group.
local function makeMovable(parent, parts, slide, actionText, objectText, toastText)
	local orig = {}
	for i, p in ipairs(parts) do orig[i] = p.CFrame end
	local moved = false
	addPrompt(parts[1], actionText, objectText, function(player)
		moved = not moved
		for i, p in ipairs(parts) do
			if p.Parent then p.CFrame = moved and (orig[i] + slide) or orig[i] end
		end
		if toast then toast(player, toastText) end
	end)
end

-- Parked work-truck prop (hub + every site curb): detailed cab/flatbed/
-- tank, free refill point. Driving is a flagged 50/50 in v6, so there
-- is no seat/prompt/drive loop; DriveInput stays registered but unused.
local truck = { pos = HUB_TRUCK_POS, driver = nil } -- hub truck, for StateUpdate
local function buildWorkTruckProp(parent, pos, yawDeg, subText, driveable) -- Jan 1: parked decoration only; driveable arg ignored, visuals unconditional
	driveable = false
	local m = model(parent, "WorkTruck")
	local yaw = math.rad(yawDeg or 90)
	local blue = Color3.fromRGB(40, 110, 200)
	local function tp(size, x, y, z, color, material, opts, rot)
		local cf = CFrame.new(x, y, z)
		if rot then cf = cf * rot end
		local p = P(m, size, CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * cf,
			color, material, opts)
		return p
	end
	-- chassis + cab (front +Z) + glass + grille/lights/bumpers/mirrors
	tp(Vector3.new(6.2, 1.0, 17), 0, 1.7, 0, C.black, Enum.Material.Metal, { name = "Chassis", collide = true, shadow = true })
	tp(Vector3.new(6.4, 4.4, 5.6), 0, 4.3, 5.2, blue, Enum.Material.Metal, { name = "Cab", collide = true, shadow = true })
	tp(Vector3.new(5.8, 2.5, 0.35), 0, 5.5, 8.0, C.glass, Enum.Material.Glass,
		{ name = "Windshield", transp = 0.08, refl = 0.55 }, CFrame.Angles(math.rad(-14), 0, 0)) -- solid glossy, parked
	tp(Vector3.new(6.2, 1.5, 2.6), 0, 3.6, 8.3, blue, Enum.Material.Metal,
		{ name = "Hood", wedge = true, shadow = true })
	tp(Vector3.new(0.4, 2.0, 4.6), -3.25, 5.3, 5.4, C.glass, Enum.Material.Glass, { name = "SideGlassL", transp = 0.08, refl = 0.55 })
	tp(Vector3.new(0.4, 2.0, 4.6), 3.25, 5.3, 5.4, C.glass, Enum.Material.Glass, { name = "SideGlassR", transp = 0.08, refl = 0.55 })
	tp(Vector3.new(6.6, 0.6, 6.0), 0, 6.8, 5.2, blue, Enum.Material.Metal, { name = "CabRoof", shadow = true })
	tp(Vector3.new(6.0, 1.6, 0.5), 0, 2.8, 8.1, C.black, Enum.Material.Metal, { name = "Grille" })
	tp(Vector3.new(1.7, 0.8, 0.3), -2.1, 3.9, 8.1, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, { name = "Headlight" })
	tp(Vector3.new(1.7, 0.8, 0.3), 2.1, 3.9, 8.1, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, { name = "Headlight" })
	tp(Vector3.new(1.7, 0.7, 0.3), -2.1, 3.4, -8.6, Color3.fromRGB(150, 34, 32), Enum.Material.Glass, { name = "Taillight" })
	tp(Vector3.new(1.7, 0.7, 0.3), 2.1, 3.4, -8.6, Color3.fromRGB(150, 34, 32), Enum.Material.Glass, { name = "Taillight" })
	tp(Vector3.new(6.6, 1.1, 0.7), 0, 1.3, 8.4, C.metal, Enum.Material.Metal, { name = "BumperF", collide = true })
	tp(Vector3.new(6.6, 1.1, 0.7), 0, 1.3, -8.7, C.metal, Enum.Material.Metal, { name = "BumperR", collide = true })
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.9, 1.1, 0.3), sx * 3.8, 5.6, 7.6, C.black, Enum.Material.SmoothPlastic, { name = "Mirror" })
		tp(Vector3.new(0.3, 0.3, 1.4), sx * 3.5, 5.6, 6.9, C.black, Enum.Material.Metal, { name = "MirrorArm" })
		tp(Vector3.new(0.35, 2.6, 0.35), sx * 3.3, 2.6, 2.2, C.metal, Enum.Material.Metal, { name = "StepRail" })
	end
	-- amber beacon + roof sign board
	tp(Vector3.new(1.1, 0.8, 1.1), 0, 7.5, 5.2, Color3.fromRGB(255, 170, 40), Enum.Material.Neon, { name = "Beacon", shape = Enum.PartType.Ball })
	-- flatbed + water tank + hose reel + crates + wand rack
	tp(Vector3.new(6.6, 0.8, 11.5), 0, 2.6, -2.8, C.black, Enum.Material.Metal, { name = "Flatbed", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.35, 1.6, 11.5), sx * 3.2, 3.6, -2.8, blue, Enum.Material.Metal, { name = "BedRail" })
	end
	tp(Vector3.new(5.4, 9.0, 5.4), 0, 5.6, -3.2, Color3.fromRGB(240, 244, 248), Enum.Material.Metal,
		{ name = "TruckTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true },
		CFrame.Angles(math.rad(90), 0, 0))
	tp(Vector3.new(5.7, 0.9, 5.7), 0, 5.6, -6.2, blue, Enum.Material.Metal,
		{ name = "TankBand", shape = Enum.PartType.Cylinder }, CFrame.Angles(math.rad(90), 0, 0))
	-- wave 4: tank ribs + rear chevron plate (rear read as one flat
	-- white disc in the arrival eye render)
	for _, rz in ipairs({ -4.6, -1.8, 0.6 }) do
		tp(Vector3.new(5.55, 0.45, 5.55), 0, 5.6, rz,
			Color3.fromRGB(196, 206, 216), Enum.Material.Metal,
			{ name = "TankRib", shape = Enum.PartType.Cylinder, query = false },
			CFrame.Angles(math.rad(90), 0, 0))
	end
	for i = -1, 1 do
		tp(Vector3.new(1.5, 0.55, 0.18), i * 1.7, 3.1, -8.95,
			Color3.fromRGB(240, 170, 40), Enum.Material.Metal,
			{ name = "RearChevron", query = false }, CFrame.Angles(0, 0, math.rad(35)))
	end
	for _, cz2 in ipairs({ -7.85, 1.45 }) do -- tank end caps (spheres)
		tp(Vector3.new(5.3, 5.3, 2.2), 0, 5.6, cz2, Color3.fromRGB(232, 238, 244), Enum.Material.Metal,
			{ name = "TankCap", shape = Enum.PartType.Ball, shadow = true })
	end
	tp(Vector3.new(6.4, 0.35, 0.35), 3.45, 6.4, 1.6, C.metal, Enum.Material.Metal,
		{ name = "ExhaustStack", shape = Enum.PartType.Cylinder }, CFrame.Angles(0, 0, math.rad(90)))
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.25, 1.7, 2.6), sx * 3.05, 1.15, -6.6, Color3.fromRGB(22, 22, 25),
			Enum.Material.Rubber, { name = "Mudflap", query = false })
		tp(Vector3.new(0.3, 0.35, 1.6), sx * 3.95, 1.9, -0.5, C.metal, Enum.Material.Metal, -- CrewA: on ExtToolbox outer face (was floating at y4.9; sign board spans y2.2-4.6)
			{ name = "ToolboxHandle", query = false })
	end
	tp(Vector3.new(3.2, 1.1, 3.2), 2.2, 4.4, -7.6, C.red, Enum.Material.Metal,
		{ name = "HoseReel", shape = Enum.PartType.Cylinder, shadow = true }, CFrame.Angles(0, 0, math.rad(90)))
	tp(Vector3.new(2.6, 2.2, 2.6), -2.0, 4.1, -7.4, C.wood, Enum.Material.WoodPlanks, { name = "TruckCrate", collide = true, shadow = true })
	tp(Vector3.new(0.3, 5.2, 0.3), -3.0, 5.4, 1.2, C.metal, Enum.Material.Metal,
		{ name = "WandRack", shape = Enum.PartType.Cylinder }, CFrame.Angles(0, 0, math.rad(90)))
	-- side sign boards (move with the truck; SurfaceGui on the board)
	for _, sx in ipairs({ -1, 1 }) do
		local board = tp(Vector3.new(10.5, 2.4, 0.3), sx * 3.45, 3.4, -2.8,
			Color3.fromRGB(20, 60, 110), Enum.Material.SmoothPlastic, { name = "TruckSign" },
			CFrame.Angles(0, math.rad(sx > 0 and -90 or 90), 0))
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.CanvasSize = Vector2.new(420, 96)
		gui.Parent = board
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 0.68)
		label.BackgroundTransparency = 1
		label.Text = "LEAF CREW"
		label.TextColor3 = C.white
		label.Font = Enum.Font.GothamBold
		label.TextScaled = true
		label.Parent = gui
		local sub = label:Clone()
		sub.Position = UDim2.fromScale(0, 0.68)
		sub.Size = UDim2.fromScale(1, 0.32)
		sub.Text = subText or "free fuel - stand here to fill up"
		sub.Font = Enum.Font.Gotham
		sub.Parent = gui
	end
	-- wheels (spin + front steer visually)
	for _, wx in ipairs({ -3.15, 3.15 }) do
		for _, wz in ipairs({ 5.6, -5.8 }) do
			local cf = CFrame.new(wx, 1.55, wz)
			P(m, Vector3.new(1.05, 3.1, 3.1),
				CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * cf,
				C.black, Enum.Material.Rubber,
				{ name = "TruckWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			tp(Vector3.new(1.12, 1.5, 1.5), wx, 1.55, wz, C.metal, Enum.Material.Metal,
				{ name = "TruckHub", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	do -- Detail round: vacuum identity is VISUAL, not drive-only.
		-- It was gated on `driveable`, so when Bobby made vehicles
		-- parked-only every truck lost its hopper/boom/suction and
		-- read as a plain water tank. Parts only; register stays gated.
		-- round 5: leaf-collection / vacuum truck identity.
		-- Hopper mesh screen + leaf load, overhead vacuum boom + hose,
		-- rear suction nozzle. (Cab interior removed by CrewA.)
		-- Detail iter 1: the
		-- plain white tank read as a water truck, not leaf crew.
		tp(Vector3.new(6.0, 0.5, 9.5), 0, 8.35, -3.2, C.metal,
			Enum.Material.Metal, { name = "HopperMesh", query = false })
		for i = 0, 4 do
			tp(Vector3.new(4.6 - i * 0.5, 1.5, 3.2), (i % 2 - 0.5) * 1.6,
				8.7, -6.4 + i * 1.7,
				({ Color3.fromRGB(196, 110, 38), Color3.fromRGB(150, 62, 30),
					Color3.fromRGB(214, 150, 52) })[i % 3 + 1],
				Enum.Material.Ground,
				{ name = "HopperLeafLoad", shape = Enum.PartType.Ball, query = false })
		end
		tp(Vector3.new(1.15, 1.15, 13.5), 0, 10.1, 0.5, C.black,
			Enum.Material.Rubber, { name = "VacuumBoom", shape = Enum.PartType.Cylinder, query = false },
			CFrame.Angles(math.rad(90), 0, 0))
		tp(Vector3.new(1.3, 4.6, 1.3), 0, 8.2, -6.0, C.black,
			Enum.Material.Rubber, { name = "VacuumDropHose", shape = Enum.PartType.Cylinder, query = false })
		tp(Vector3.new(4.8, 2.6, 1.6), 0, 1.7, -9.7, C.metal,
			Enum.Material.Metal, { name = "SuctionNozzle", collide = true, shadow = true },
			CFrame.Angles(math.rad(18), 0, 0))
		tp(Vector3.new(5.0, 0.55, 0.8), 0, 0.65, -10.3, Color3.fromRGB(52, 56, 62),
			Enum.Material.Metal, { name = "SuctionLip", query = false })
	end
	do -- parked visual detail (see above); no seat/prompt/drive.
		-- CrewA: fabric cab seats/steering disc/dash/gauges/radio/
		-- mats/belts behind solid glass removed (invisible inside
		-- the solid cab block, parked decor). Parts reinvested in
		-- exterior functional detail below; livery stripe/straps/
		-- hose coil/mud kept. No sign/board added.
		for _, sx in ipairs({ -1, 1 }) do
			tp(Vector3.new(0.18, 1.9, 0.12), sx * 1.5, 5.35, 8.32,
				C.black, Enum.Material.Rubber, { name = "ExtWiper", query = false },
				CFrame.Angles(math.rad(-14), 0, math.rad(sx * 16)))
			tp(Vector3.new(0.14, 4.2, 0.2), sx * 3.28, 4.3, 3.0,
				Color3.fromRGB(28, 76, 140), Enum.Material.Metal,
				{ name = "ExtDoorSeam", query = false })
			tp(Vector3.new(0.16, 0.28, 1.1), sx * 3.36, 4.6, 3.75,
				C.black, Enum.Material.Metal, { name = "ExtDoorHandle", query = false })
			for _, hy in ipairs({ 3.4, 5.9 }) do
				tp(Vector3.new(0.16, 0.55, 0.3), sx * 3.3, hy, 7.85,
					C.metal, Enum.Material.Metal, { name = "ExtDoorHinge", query = false })
			end
			tp(Vector3.new(0.14, 0.42, 0.8), sx * 3.36, 2.2, 7.9,
				Color3.fromRGB(232, 150, 40), Enum.Material.Glass,
				{ name = "ExtMarkerF", query = false })
			tp(Vector3.new(0.14, 0.42, 0.8), sx * 3.48, 2.2, -8.4,
				Color3.fromRGB(190, 50, 44), Enum.Material.Glass,
				{ name = "ExtMarkerR", query = false })
			-- toolbox body under the existing floating handle + latch
			tp(Vector3.new(0.9, 1.5, 2.6), sx * 3.35, 1.5, -0.5,
				Color3.fromRGB(52, 62, 74), Enum.Material.Metal,
				{ name = "ExtToolbox", query = false })
			tp(Vector3.new(0.16, 0.4, 0.5), sx * 3.84, 1.85, -0.5,
				C.metal, Enum.Material.Metal, { name = "ExtToolboxLatch", query = false })
			-- suction-nozzle caster wheel + fork (functional rear)
			tp(Vector3.new(0.5, 1.1, 1.1), sx * 1.9, 0.55, -10.15,
				C.black, Enum.Material.Rubber,
				{ name = "ExtNozzleCaster", shape = Enum.PartType.Cylinder, query = false })
			tp(Vector3.new(0.22, 1.1, 0.7), sx * 1.9, 1.35, -10.15,
				C.metal, Enum.Material.Metal, { name = "ExtCasterFork", query = false })
			-- beacon guard uprights
			tp(Vector3.new(0.14, 1.35, 0.14), sx * 0.82, 7.5, 5.2,
				C.black, Enum.Material.Metal, { name = "ExtBeaconGuard", query = false })
			tp(Vector3.new(0.16, 0.8, 15), sx * 3.62, 4.55, -1.5, Color3.fromRGB(214, 130, 36),
				Enum.Material.Metal, { name = "LiveryStripe", query = false })
			for i = 0, 2 do -- hose coil rings on the tank side
				tp(Vector3.new(0.35, 2.6 - i * 0.5, 2.6 - i * 0.5), sx * 3.3, 5.4, 2.8,
					C.black, Enum.Material.Rubber,
					{ name = "HoseCoil", shape = Enum.PartType.Cylinder, query = false },
					CFrame.Angles(0, 0, math.rad(90)))
			end
			for i = 0, 3 do -- mud splatter low on the body
				tp(Vector3.new(0.14, 0.7, 1.1), sx * 3.55, 1.2 + (i % 2) * 0.7,
					-6 + i * 3.4, Color3.fromRGB(92, 70, 46), Enum.Material.Ground,
					{ name = "MudSplatter", shape = Enum.PartType.Ball, query = false })
			end
		end
		for _, bz in ipairs({ -4.2, 0.5, 5.0 }) do -- vacuum-boom clamp rings
			tp(Vector3.new(1.45, 1.45, 0.38), 0, 10.1, bz,
				C.metal, Enum.Material.Metal,
				{ name = "ExtBoomClamp", shape = Enum.PartType.Cylinder, query = false },
				CFrame.Angles(math.rad(90), 0, 0))
		end
		tp(Vector3.new(0.16, 0.9, 0.9), -3.3, 3.2, 2.7, C.black,
			Enum.Material.Metal,
			{ name = "ExtFuelCap", shape = Enum.PartType.Cylinder, query = false })
		for _, strapZ in ipairs({ -6.2, -3.2, -0.2 }) do
			tp(Vector3.new(6.4, 0.22, 0.55), 0, 8.75, strapZ, Color3.fromRGB(52, 56, 64),
				Enum.Material.Fabric, { name = "HopperStrap", query = false })
		end
	end
	local refill = { pos = Vector3.new(pos.X, 2, pos.Z), on = true }
	table.insert(refillPoints, refill)
	-- Jan 1: no R5.register call -- no seat/prompt/drive path; hopper/boom/suction visuals above always build.
	return refill
end

-- DriveInput: round 5 real drive handler registered in R5 core above.

---------------------------------------------------------------- JOB LOTS
-- Lot space (template-local coords; lots build at instance OFF, leaf specs translate by the same OFF): a = studs along the street from house center (world x = cx + a),
-- b = studs toward the street from house center (world z = cz + fz * b).
-- fz = front direction (-1 south row, +1 north row); gs = garage side sign.
local LOT_SPECS = {
	maple = { cx = -88, cz = 58, fz = -1, gs = -1, w = 30, d = 26, h = 13, porch = true, kind = "dog_garden",
		fence = Color3.fromRGB(168, 132, 96), shed = Color3.fromRGB(120, 140, 110) },
	blue = { cx = -88, cz = -58, fz = 1, gs = 1, w = 30, d = 26, h = 13, porch = false, kind = "court",
		fence = Color3.fromRGB(196, 196, 200), shed = Color3.fromRGB(110, 130, 170),
		patio = { a = 6, b = -19, w = 16, h = 10 } },
	brick = { cx = -28, cz = 58, fz = -1, gs = -1, w = 30, d = 26, h = 13, porch = true, kind = "pool",
		fence = Color3.fromRGB(150, 110, 80), shed = Color3.fromRGB(160, 120, 90),
		patio = { a = 2, b = -19, w = 16, h = 10 } },
	green = { cx = -28, cz = -58, fz = 1, gs = 1, w = 30, d = 26, h = 13, porch = false, kind = "greenhouse",
		fence = Color3.fromRGB(140, 160, 130), shed = Color3.fromRGB(130, 150, 120) },
}
local function lotXZ(spec, a, b) return spec.cx + a, spec.cz + spec.fz * b end
local function lotPatio(spec)
	return spec.patio or { a = -spec.gs * 7, b = -20.5, w = 20, h = 12 }
end

-- Privacy-fence run in lot space (axis aligned): panels + posts + top rail.
local function fenceRun(parent, spec, a1, b1, a2, b2, color)
	local len = math.sqrt((a2 - a1) ^ 2 + (b2 - b1) ^ 2)
	if len < 0.5 then return end
	local segs = math.max(1, math.ceil(len / 12))
	for i = 0, segs - 1 do
		local t0, t1 = i / segs, (i + 1) / segs
		local ma, mb = a1 + (a2 - a1) * (t0 + t1) / 2, b1 + (b2 - b1) * (t0 + t1) / 2
		local x, z = lotXZ(spec, ma, mb)
		local segLen = len / segs
		if math.abs(a2 - a1) > math.abs(b2 - b1) then
			box(parent, x, 2.3, z, segLen, 4.6, 0.35, color, Enum.Material.WoodPlanks, 0,
				{ name = "FencePanel", collide = true, shadow = true })
			box(parent, x, 4.75, z, segLen, 0.35, 0.55, C.woodDark, Enum.Material.Wood)
		else
			box(parent, x, 2.3, z, 0.35, 4.6, segLen, color, Enum.Material.WoodPlanks, 0,
				{ name = "FencePanel", collide = true, shadow = true })
			box(parent, x, 4.75, z, 0.55, 0.35, segLen, C.woodDark, Enum.Material.Wood)
		end
	end
	-- vertical plank shadow lines + mid rail (panel never reads flat)
	local planks = math.floor(len / 1.9)
	for i = 1, planks do
		local t = i / (planks + 1)
		local x, z = lotXZ(spec, a1 + (a2 - a1) * t, b1 + (b2 - b1) * t)
		local dark = Color3.new(color.R * 0.58, color.G * 0.58, color.B * 0.58) -- wave 4: read at distance
		if math.abs(a2 - a1) > math.abs(b2 - b1) then
			box(parent, x, 2.3, z, 0.22, 4.6, 0.48, dark, Enum.Material.Wood, 0, { query = false, name = "FencePlankLine" })
		else
			box(parent, x, 2.3, z, 0.48, 4.6, 0.22, dark, Enum.Material.Wood, 0, { query = false, name = "FencePlankLine" })
		end
	end
	-- WAVE5: protruding rails (panel still read as flat slab at arrival)
	for i = 0, segs - 1 do
		local t0, t1 = i / segs, (i + 1) / segs
		local ma, mb = a1 + (a2 - a1) * (t0 + t1) / 2, b1 + (b2 - b1) * (t0 + t1) / 2
		local x, z = lotXZ(spec, ma, mb)
		local segLen = len / segs
		local railC = Color3.new(color.R * 0.82, color.G * 0.82, color.B * 0.82)
		for _, ry in ipairs({ 1.25, 3.55 }) do
			if math.abs(a2 - a1) > math.abs(b2 - b1) then
				box(parent, x, ry, z, segLen, 0.34, 0.52, railC, Enum.Material.Wood, 0, { name = "FenceRail", query = false })
			else
				box(parent, x, ry, z, 0.52, 0.34, segLen, railC, Enum.Material.Wood, 0, { name = "FenceRail", query = false })
			end
		end
	end
	for i = 0, segs do
		local x, z = lotXZ(spec, a1 + (a2 - a1) * i / segs, b1 + (b2 - b1) * i / segs)
		box(parent, x, 2.55, z, 0.6, 5.1, 0.6, C.woodDark, Enum.Material.Wood, 0,
			{ name = "FencePost", collide = true, shadow = true })
		P(parent, Vector3.new(0.95, 0.7, 0.95), CFrame.new(x, 5.45, z),
			C.woodDark, Enum.Material.Wood,
			{ name = "PostCap", mesh = "cone", query = false })
	end
end

-- Rail fence in world space (farm pens): posts + two long rails, cheap.
local function railFence(parent, x1, z1, x2, z2, color)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	for _, ry in ipairs({ 1.6, 3.2 }) do
		LP(parent, base, 0, ry, 0, 0.28, 0.5, len, color or C.wood, Enum.Material.Wood, 0, 0, 0,
			{ name = "Rail", collide = true })
	end
	local n = math.max(1, math.floor(len / 9))
	for i = 0, n do
		LP(parent, base, 0, 2.1, -len / 2 + len * i / n, 0.55, 4.2, 0.55, C.woodDark, Enum.Material.Wood,
			0, 0, 0, { name = "RailPost", collide = true, shadow = true })
	end
end

local function buildLot(spec)
	local ox, oz = OFF.x, OFF.z -- stored positions/teleports add the instance offset
	local lot = model(world, "Lot")
	local gs, fz = spec.gs, spec.fz
	local aFree, aGarage = -gs * 24, gs * 36
	local aMin, aMax = math.min(aFree, aGarage), math.max(aFree, aGarage)
	local doorA, driveA = -gs * spec.w / 4, gs * (spec.w / 2 + 8.5)

	-- perimeter fence: back, both sides, front with driveway/walkway gaps
	fenceRun(lot, spec, aMin, -36, aMax, -36, spec.fence)
	fenceRun(lot, spec, aGarage, 32, aGarage, -36, spec.fence)
	fenceRun(lot, spec, aFree, 32, aFree, 10.5, spec.fence)   -- gate gap b 5.5..10.5
	fenceRun(lot, spec, aFree, 5.5, aFree, -36, spec.fence)
	local gaps = { { doorA - 3.2, doorA + 3.2 }, { driveA - 7.2, driveA + 7.2 } }
	local cursor = aMin
	table.sort(gaps, function(p, q) return p[1] < q[1] end)
	for _, gap in ipairs(gaps) do
		if gap[1] > cursor then fenceRun(lot, spec, cursor, 32, gap[1], 32, spec.fence) end
		cursor = math.max(cursor, gap[2])
	end
	if cursor < aMax then fenceRun(lot, spec, cursor, 32, aMax, 32, spec.fence) end

	-- openable side gate (swings into the yard)
	local gateParts, gateOffsets = {}, {}
	local hingeX, hingeZ = lotXZ(spec, aFree, 10.5)
	local hingeCF = CFrame.new(hingeX + ox, 0, hingeZ + oz)
	for _, board in ipairs({ { 1.2, 0.9 }, { 2.6, 0.9 }, { 4.0, 0.9 } }) do
		local p = box(lot, hingeX, board[1], hingeZ - fz * 2.5, 0.32, board[2], 5,
			spec.fence, Enum.Material.WoodPlanks, 0, { name = "GateBoard", collide = true, shadow = true })
		table.insert(gateParts, p)
		table.insert(gateOffsets, CFrame.new(0, board[1], -fz * 2.5))
	end
	local brace = box(lot, hingeX, 2.6, hingeZ - fz * 2.5, 0.2, 0.7, 5.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "GateBrace", collide = true })
	brace.CFrame = CFrame.new(hingeX + ox, 2.6, hingeZ - fz * 2.5 + oz) * CFrame.Angles(math.rad(38 * fz), 0, 0)
	table.insert(gateParts, brace)
	table.insert(gateOffsets, CFrame.new(0, 2.6, -fz * 2.5) * CFrame.Angles(math.rad(38 * fz), 0, 0))
	local latch = box(lot, hingeX, 3.4, hingeZ - fz * 4.7, 0.5, 0.35, 0.5, C.black, Enum.Material.Metal, 0, { name = "GateLatch" })
	table.insert(gateParts, latch)
	table.insert(gateOffsets, CFrame.new(0, 3.4, -fz * 4.7))
	local gateOpen, gateAngle = false, 0
	local gateAnchorX, gateAnchorZ = lotXZ(spec, aFree, 8)
	addPrompt(promptAnchor(lot, gateAnchorX, 3, gateAnchorZ, "GatePrompt"), "Open / close gate", "Side gate",
		function(player)
			gateOpen = not gateOpen
			local target = gateOpen and (-gs * fz * math.rad(102)) or 0
			local from = gateAngle
			task.spawn(function()
				for i = 1, 10 do
					gateAngle = from + (target - from) * i / 10
					for j, p in ipairs(gateParts) do
						if p.Parent then p.CFrame = hingeCF * CFrame.Angles(0, gateAngle, 0) * gateOffsets[j] end
					end
					task.wait(0.03)
				end
			end)
			if toast then toast(player, gateOpen and "Gate open - backyard this way." or "Gate closed.") end
		end)

	-- side walkway slab (free side, front to back) + front stoop if no porch
	local swX, swZ = lotXZ(spec, -gs * 18, 0)
	box(lot, swX, 0.18, swZ, 5, 0.36, 68, C.concrete, Enum.Material.Concrete, 0,
		{ name = "SideWalkway", collide = true })
	for i = -4, 4 do
		local jx, jz = lotXZ(spec, -gs * 18, i * 7.5)
		box(lot, jx, 0.39, jz, 5, 0.05, 0.3, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	if not spec.porch then
		local stX, stZ = lotXZ(spec, doorA, 16.5)
		box(lot, stX, 0.3, stZ, 15, 0.6, 6, C.concrete, Enum.Material.Concrete, 0,
			{ name = "FrontStoop", collide = true })
	end
	-- concrete pad strip along the garage outer wall (retune leaf surface)
	local gpX, gpZ = lotXZ(spec, gs * 34, 0)
	box(lot, gpX, 0.16, gpZ, 3.4, 0.32, 44, C.concrete, Enum.Material.Concrete, 0,
		{ name = "GarageSidePad", collide = true })
	-- low retaining wall inside the back fence (retune leaf surface)
	local rwX, rwZ = lotXZ(spec, gs * 6, -34.6)
	box(lot, rwX, 0.9, rwZ, 46, 1.8, 0.9, Color3.fromRGB(160, 120, 92), Enum.Material.Brick, 0,
		{ name = "RetainingWall", collide = true, shadow = true })
	box(lot, rwX, 1.95, rwZ, 46, 0.3, 1.2, C.concrete, Enum.Material.Concrete, 0,
		{ name = "RetainingCap" })

	-- backyard patio / deck
	local pat = lotPatio(spec)
	local patX, patZ = lotXZ(spec, pat.a, pat.b)
	box(lot, patX, 0.28, patZ, pat.w, 0.55, pat.h, Color3.fromRGB(196, 164, 138), Enum.Material.Concrete, 0,
		{ name = "Patio", collide = true, shadow = true })
	for i = 1, 4 do
		box(lot, patX, 0.59, patZ - pat.h / 2 + i * pat.h / 5, pat.w, 0.05, 0.3,
			C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	speckle(lot, patX, patZ, pat.w - 1, pat.h - 1, 0.6, 34,
		{ Color3.fromRGB(170, 140, 112), Color3.fromRGB(222, 192, 162) }, Enum.Material.Concrete, 910, 0.3, 0.9)
	speckle(lot, swX, swZ, 4.4, 66, 0.4, 26,
		{ Color3.fromRGB(150, 152, 154), Color3.fromRGB(205, 207, 209) }, Enum.Material.Concrete, 911, 0.25, 0.7)
	-- movable patio set (table, chairs, umbrella) - leaf hides underneath
	local setParts = { promptAnchor(lot, patX, 3.4, patZ, "PatioSetPrompt") }
	table.insert(setParts, box(lot, patX, 1.9, patZ, 6, 0.4, 3.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "PatioTable", collide = true, shadow = true }))
	for _, off in ipairs({ { -2.6, -1.4 }, { 2.6, -1.4 }, { -2.6, 1.4 }, { 2.6, 1.4 } }) do
		table.insert(setParts, box(lot, patX + off[1], 0.95, patZ + off[2], 0.4, 1.9, 0.4, C.woodDark, Enum.Material.Wood))
	end
	for _, off in ipairs({ { -4.2, 0 }, { 4.2, 0 }, { 0, -3.2 }, { 0, 3.2 } }) do
		table.insert(setParts, box(lot, patX + off[1], 1.35, patZ + off[2], 1.9, 0.3, 1.9,
			Color3.fromRGB(90, 140, 180), Enum.Material.Fabric, 0, { name = "PatioChair", collide = true }))
		table.insert(setParts, box(lot, patX + off[1], 2.3, patZ + off[2] + (off[2] == 0 and 0 or (off[2] > 0 and 0.85 or -0.85)),
			off[2] == 0 and 0.3 or 1.9, 1.9, off[2] == 0 and 1.9 or 0.3,
			Color3.fromRGB(90, 140, 180), Enum.Material.Fabric, 0, { name = "ChairBack" }))
	end
	table.insert(setParts, P(lot, Vector3.new(9.5, 3.4, 9.5), CFrame.new(patX, 7.2, patZ),
		Color3.fromRGB(220, 90, 70), Enum.Material.Fabric, { name = "PatioUmbrella", mesh = "cone", shadow = true }))
	table.insert(setParts, P(lot, Vector3.new(0.3, 5.6, 0.3), CFrame.new(patX, 4.4, patZ) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "UmbrellaPole", shape = Enum.PartType.Cylinder }))
	makeMovable(lot, setParts, Vector3.new(gs * 7, 0, 0), "Slide patio set", "Patio furniture",
		"Patio set slid aside - look at the leaf under there!")

	-- shed in the garage-side back corner
	local shX, shZ = lotXZ(spec, gs * 29, -29)
	box(lot, shX, 4, shZ, 11, 8, 9, spec.shed, Enum.Material.WoodPlanks, 0,
		{ name = "Shed", collide = true, shadow = true })
	box(lot, shX, 8.7, shZ, 12.4, 0.7, 10.6, Color3.fromRGB(84, 72, 64), Enum.Material.Slate, 0,
		{ name = "ShedRoof", collide = true, shadow = true })
	local shedDoorZ = shZ + fz * 4.65
	box(lot, shX, 3.6, shedDoorZ, 4.6, 7.2, 0.3, C.woodDark, Enum.Material.Wood, 0, { name = "ShedDoor", collide = true })
	box(lot, shX, 3.6, shedDoorZ + fz * 0.2, 5.6, 0.6, 0.15, C.trim, Enum.Material.Wood, 0, { query = false })
		.CFrame = CFrame.new(shX + ox, 3.6, shedDoorZ + fz * 0.2 + oz) * CFrame.Angles(0, 0, math.rad(52))
	box(lot, shX - gs * 5.65, 5.4, shZ, 0.3, 2.6, 3.2, C.glass, Enum.Material.Glass, 0,
		{ name = "ShedWindow", transp = 0.3 })
	box(lot, shX, 0.2, shZ + fz * 6.2, 8, 0.4, 3.4, C.concrete, Enum.Material.Concrete, 0,
		{ name = "ShedApron", collide = true })

	-- scaffold + ladder on the free side wall (upper wall / roofline access)
	local scX, scZ = lotXZ(spec, -gs * 18.5, 2)
	for _, off in ipairs({ { -2.2, -5.4 }, { 2.2, -5.4 }, { -2.2, 5.4 }, { 2.2, 5.4 } }) do
		P(lot, Vector3.new(0.45, 10.4, 0.45), CFrame.new(scX + off[1], 5.2, scZ + off[2] * fz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 190, 60), Enum.Material.Metal,
			{ name = "ScaffoldPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	box(lot, scX, 10.35, scZ, 5.4, 0.45, 12.4, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "ScaffoldDeck", collide = true, shadow = true })
	for i = 0, 3 do
		box(lot, scX, 10.62, scZ - 4.5 + i * 3, 5.4, 0.08, 0.35, C.woodDark, Enum.Material.Wood, 0, { query = false })
	end
	box(lot, scX - gs * 2.6, 12.2, scZ, 0.25, 0.3, 12.4, Color3.fromRGB(240, 190, 60), Enum.Material.Metal, 0,
		{ name = "ScaffoldRail", collide = true })
	for _, rz in ipairs({ -6, 0, 6 }) do
		box(lot, scX - gs * 2.6, 11.3, scZ + rz, 0.25, 1.9, 0.25, Color3.fromRGB(240, 190, 60), Enum.Material.Metal)
	end
	-- ladder at the front end of the scaffold
	local ladX, ladZ = lotXZ(spec, -gs * 18.5, 9.6)
	for _, lx in ipairs({ -1.1, 1.1 }) do
		box(lot, ladX + lx, 5.2, ladZ, 0.35, 10.8, 0.35, C.metal, Enum.Material.Metal, 0,
			{ name = "LadderRail", collide = true })
	end
	for i = 0, 8 do
		box(lot, ladX, 1 + i * 1.15, ladZ, 2.5, 0.28, 0.28, C.metal, Enum.Material.Metal, 0, { name = "LadderRung" })
	end
	local topX, topZ = lotXZ(spec, -gs * 18.5, 6)
	addPrompt(promptAnchor(lot, ladX, 2.4, ladZ, "LadderPrompt"), "Climb ladder", "Roof ladder",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(topX + ox, 12.6, topZ + oz) end
			if toast then toast(player, "Up on the scaffold - roof and gutter leaves are in reach.") end
		end)
	addPrompt(promptAnchor(lot, topX, 12.4, topZ, "LadderDownPrompt"), "Climb down", "Roof ladder",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local gx, gz = lotXZ(spec, -gs * 18.5, 12)
			if root then root.CFrame = CFrame.new(gx + ox, 3.2, gz + oz) end
		end)
	-- roof access (retune: roof slopes + garage roof are leaf now). From the
	-- scaffold deck, climb onto the free-side roof edge; the ridge prompt
	-- climbs back down. Roof slabs collide and the slope is walkable, and
	-- the garage roof is a drop from the main roof's garage-side edge.
	local roofX, roofZ = lotXZ(spec, -gs * 12, 0)
	addPrompt(promptAnchor(lot, topX, 12.4, topZ - fz * 9, "RoofPrompt"), "Climb onto roof", "Roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(roofX + ox, 23.4, roofZ + oz) end
			if toast then toast(player, "On the roof - shingle drift on both slopes, garage roof too. Mind the edge!") end
		end)
	addPrompt(promptAnchor(lot, roofX, 22.6, roofZ, "RoofDownPrompt"), "Climb down to scaffold", "Roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(topX + ox, 12.6, topZ + oz) end
		end)

	-- wall spigot on the back wall: toggles a local refill point
	local spX, spZ = lotXZ(spec, gs * 10, -spec.d / 2 - 0.7)
	P(lot, Vector3.new(0.55, 1.8, 0.55), CFrame.new(spX, 2.6, spZ) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "SpigotPipe", shape = Enum.PartType.Cylinder, collide = true })
	local wheel = P(lot, Vector3.new(1.5, 0.35, 1.5), CFrame.new(spX, 3.7, spZ) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "SpigotWheel", shape = Enum.PartType.Cylinder, shadow = true })
	P(lot, Vector3.new(2.6, 0.8, 2.6), CFrame.new(spX + 2.4, 1.9, spZ),
		Color3.fromRGB(52, 140, 80), Enum.Material.Plastic, { name = "HoseCoil", shape = Enum.PartType.Cylinder, shadow = true })
	local spigotEntry = { pos = Vector3.new(spX + ox, 2, spZ - fz * 2 + oz), on = false }
	table.insert(refillPoints, spigotEntry)
	addPrompt(promptAnchor(lot, spX, 3.2, spZ, "SpigotPrompt"), "Open / close fuel can", "Fuel can",
		function(player)
			spigotEntry.on = not spigotEntry.on
			wheel.Color = spigotEntry.on and Color3.fromRGB(60, 190, 90) or C.red
			if toast then
				toast(player, spigotEntry.on and "Fuel can open - refill right here."
					or "Fuel can closed.")
			end
		end)

	-- movable bins beside the garage (leaf pad underneath)
	local binX, binZ = lotXZ(spec, gs * 34, 6)
	box(lot, binX, 0.16, binZ, 4.4, 0.32, 7, C.concrete, Enum.Material.Concrete, 0,
		{ name = "BinPad", collide = true })
	local binParts = { promptAnchor(lot, binX, 4.6, binZ, "BinsPrompt") }
	for i, binColor in ipairs({ Color3.fromRGB(70, 74, 80), Color3.fromRGB(52, 110, 180) }) do
		local bz = binZ + (i - 1.5) * 3.2
		table.insert(binParts, box(lot, binX, 2.1, bz, 2.5, 4.2, 2.5, binColor, Enum.Material.Plastic, 0,
			{ name = "YardBin", collide = true, shadow = true }))
		table.insert(binParts, box(lot, binX, 4.35, bz, 2.7, 0.35, 2.7, C.black, Enum.Material.Plastic, 0,
			{ name = "YardBinLid" }))
	end
	makeMovable(lot, binParts, Vector3.new(0, 0, -fz * 7.5), "Slide bins aside", "Trash bins",
		"Bins slid aside - filthy pad underneath, as always.")

	-- per-house backyard identity
	if spec.kind == "dog_garden" then
		local dhX, dhZ = lotXZ(spec, -gs * 17, -30)
		box(lot, dhX, 1.9, dhZ, 5.4, 3.8, 5, Color3.fromRGB(170, 120, 80), Enum.Material.WoodPlanks, 0,
			{ name = "DogHouse", collide = true, shadow = true })
		box(lot, dhX, 4.5, dhZ, 6.4, 0.5, 6, Color3.fromRGB(120, 60, 50), Enum.Material.Slate, 0,
			{ name = "DogHouseRoof", shadow = true }).CFrame =
			CFrame.new(dhX, 4.5, dhZ) * CFrame.Angles(math.rad(14 * fz), 0, 0)
		box(lot, dhX, 1.7, dhZ + fz * 2.55, 2.4, 3.0, 0.25, C.black, Enum.Material.SmoothPlastic, 0,
			{ name = "DogDoor" })
		railFence(lot, dhX - 7, dhZ + fz * 7, dhX + 7, dhZ + fz * 7, C.metal)
		railFence(lot, dhX - 7, dhZ + fz * 7, dhX - 7, dhZ - fz * 4, C.metal)
		railFence(lot, dhX + 7, dhZ + fz * 7, dhX + 7, dhZ - fz * 4, C.metal)
		for i = 0, 2 do -- raised garden beds
			local gbX, gbZ = lotXZ(spec, gs * (8 + i * 7), -31)
			box(lot, gbX, 0.8, gbZ, 5.6, 1.6, 3.6, C.woodDark, Enum.Material.Wood, 0,
				{ name = "GardenBed", collide = true, shadow = true })
			box(lot, gbX, 1.7, gbZ, 5.2, 0.3, 3.2, Color3.fromRGB(80, 58, 40), Enum.Material.Ground, 0, { query = false })
			for j = 0, 3 do
				P(lot, Vector3.new(1.1, 1.0, 1.1), CFrame.new(gbX - 1.9 + j * 1.3, 2.3, gbZ),
					C.leaf, Enum.Material.Grass, { name = "Crop", shape = Enum.PartType.Ball, query = false })
			end
		end
		local bbX, bbZ = lotXZ(spec, -gs * 14, 26)
		P(lot, Vector3.new(0.7, 3.2, 0.7), CFrame.new(bbX, 1.6, bbZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.concrete, Enum.Material.Concrete, { name = "BirdBathStem", shape = Enum.PartType.Cylinder, collide = true })
		P(lot, Vector3.new(0.7, 4.2, 4.2), CFrame.new(bbX, 3.4, bbZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.concrete, Enum.Material.Concrete, { name = "BirdBathBowl", shape = Enum.PartType.Cylinder, shadow = true })
	elseif spec.kind == "court" then
		local ctX, ctZ = lotXZ(spec, -gs * 13, -28)
		box(lot, ctX, 0.2, ctZ, 22, 0.4, 15, Color3.fromRGB(96, 110, 130), Enum.Material.Concrete, 0,
			{ name = "CourtSlab", collide = true })
		box(lot, ctX, 0.43, ctZ, 22, 0.05, 0.4, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
		P(lot, Vector3.new(0.12, 5, 5), CFrame.new(ctX, 0.44, ctZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.white, Enum.Material.SmoothPlastic, { name = "CourtCircle", shape = Enum.PartType.Cylinder, query = false })
		local hoopZ = ctZ - fz * 5.6
		P(lot, Vector3.new(0.55, 13, 0.55), CFrame.new(ctX, 6.5, hoopZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "HoopPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(lot, ctX, 12.6, hoopZ + fz * 1.6, 5.6, 3.8, 0.3, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "Backboard", shadow = true })
		P(lot, Vector3.new(1.7, 0.35, 1.7), CFrame.new(ctX, 11.2, hoopZ + fz * 2.7) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 120, 40), Enum.Material.Metal, { name = "Rim", shape = Enum.PartType.Cylinder })
		local trX, trZ = lotXZ(spec, gs * 17, -32)
		P(lot, Vector3.new(0.5, 9.5, 9.5), CFrame.new(trX, 2.6, trZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Rubber, { name = "Trampoline", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(lot, Vector3.new(0.55, 10.6, 10.6), CFrame.new(trX, 2.45, trZ) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(52, 96, 190), Enum.Material.Fabric, { name = "TrampolinePad", shape = Enum.PartType.Cylinder })
		for i = 0, 5 do
			local ang = i / 6 * math.pi * 2
			P(lot, Vector3.new(0.35, 2.6, 0.35),
				CFrame.new(trX + math.cos(ang) * 4.4, 1.3, trZ + math.sin(ang) * 4.4) * CFrame.Angles(0, 0, math.rad(90)),
				C.metal, Enum.Material.Metal, { name = "TrampolineLeg", shape = Enum.PartType.Cylinder, collide = true })
			P(lot, Vector3.new(0.3, 7.5, 0.3),
				CFrame.new(trX + math.cos(ang) * 5.1, 6.2, trZ + math.sin(ang) * 5.1) * CFrame.Angles(0, 0, math.rad(90)),
				C.metal, Enum.Material.Metal, { name = "NetPole", shape = Enum.PartType.Cylinder })
		end
	elseif spec.kind == "pool" then
		local plX, plZ = lotXZ(spec, -gs * 14, -27)
		box(lot, plX, 0.26, plZ, 22, 0.52, 16, Color3.fromRGB(214, 206, 192), Enum.Material.Concrete, 0,
			{ name = "PoolDeck", collide = true, shadow = true })
		box(lot, plX, 0.62, plZ, 17.4, 0.5, 11.4, Color3.fromRGB(70, 180, 235), Enum.Material.Glass, 0,
			{ name = "PoolWater", transp = 0.25, collide = true })
		for _, edge in ipairs({ { 0, -6.2, 18.6, 1.0 }, { 0, 6.2, 18.6, 1.0 }, { -9.3, 0, 1.0, 13.4 }, { 9.3, 0, 1.0, 13.4 } }) do
			box(lot, plX + edge[1], 0.78, plZ + edge[2] * fz, edge[3], 0.55, edge[4],
				Color3.fromRGB(170, 205, 220), Enum.Material.Concrete, 0, { name = "PoolCoping", collide = true })
		end
		box(lot, plX, 2.6, plZ - fz * 7.6, 2.2, 0.4, 5.4, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "DivingBoard", collide = true, shadow = true })
		box(lot, plX, 1.3, plZ - fz * 9.6, 2.6, 2.6, 1.6, C.concrete, Enum.Material.Concrete, 0,
			{ name = "DivingBase", collide = true })
		for _, lx in ipairs({ -1.2, 1.2 }) do -- pool ladder rails
			P(lot, Vector3.new(0.3, 3.4, 0.3), CFrame.new(plX + lx + 6, 1.7, plZ + fz * 5.4) * CFrame.Angles(0, 0, math.rad(90)),
				C.metal, Enum.Material.Metal, { name = "PoolLadder", shape = Enum.PartType.Cylinder, collide = true })
		end
		for i = 0, 2 do -- lounge chairs on the deck
			local chX = plX - 7 + i * 7
			box(lot, chX, 1.0, plZ + fz * 7.3, 2.4, 0.35, 5.6, Color3.fromRGB(240, 240, 245), Enum.Material.Fabric, 0,
				{ name = "LoungeChair", collide = true, shadow = true })
			box(lot, chX, 1.9, plZ + fz * 9.6, 2.4, 2.2, 0.35, Color3.fromRGB(90, 170, 220), Enum.Material.Fabric, 0,
				{ name = "LoungeBack" })
		end
	elseif spec.kind == "greenhouse" then
		local ghX, ghZ = lotXZ(spec, -gs * 15, -28)
		box(lot, ghX, 0.25, ghZ, 15, 0.5, 11, C.concrete, Enum.Material.Concrete, 0,
			{ name = "GreenhouseSlab", collide = true })
		for _, off in ipairs({ { -7, -5 }, { 7, -5 }, { -7, 5 }, { 7, 5 }, { 0, -5 }, { 0, 5 } }) do
			box(lot, ghX + off[1], 4.2, ghZ + off[2], 0.45, 8.4, 0.45, C.trim, Enum.Material.Metal, 0,
				{ name = "GreenhousePost", collide = true })
		end
		box(lot, ghX, 4.2, ghZ - 5.1, 14.4, 8.4, 0.25, C.glass, Enum.Material.Glass, 0,
			{ name = "GreenhouseGlass", transp = 0.45, collide = true })
		box(lot, ghX, 4.2, ghZ + 5.1, 14.4, 8.4, 0.25, C.glass, Enum.Material.Glass, 0,
			{ name = "GreenhouseGlass", transp = 0.45, collide = true })
		box(lot, ghX - 7.1, 4.2, ghZ, 0.25, 8.4, 10.4, C.glass, Enum.Material.Glass, 0,
			{ name = "GreenhouseGlass", transp = 0.45, collide = true })
		box(lot, ghX + 7.1, 4.2, ghZ, 0.25, 8.4, 10.4, C.glass, Enum.Material.Glass, 0,
			{ name = "GreenhouseGlass", transp = 0.45, collide = true })
		for _, s in ipairs({ -1, 1 }) do
			local roofPart = box(lot, ghX, 10.4, ghZ + s * 2.7, 15, 0.25, 6.4, C.glass, Enum.Material.Glass, 0,
				{ name = "GreenhouseRoof", transp = 0.45, shadow = true })
			roofPart.CFrame = CFrame.new(ghX + ox, 10.4, ghZ + s * 2.7 + oz) * CFrame.Angles(math.rad(s * 32), 0, 0)
		end
		box(lot, ghX, 12.1, ghZ, 15, 0.45, 0.8, C.trim, Enum.Material.Metal, 0, { name = "GreenhouseRidge" })
		for row = -1, 1 do -- plant benches inside
			box(lot, ghX, 1.6, ghZ + row * 3.2, 12, 0.35, 2.2, C.wood, Enum.Material.WoodPlanks, 0,
				{ name = "PlantBench", collide = true })
			for j = 0, 5 do
				P(lot, Vector3.new(1.2, 1.3, 1.2), CFrame.new(ghX - 5 + j * 2, 2.5, ghZ + row * 3.2),
					j % 2 == 0 and C.leaf or Color3.fromRGB(240, 120, 90), Enum.Material.Grass,
					{ name = "GreenhousePlant", shape = Enum.PartType.Ball, query = false })
			end
		end
		local bbX, bbZ = lotXZ(spec, -gs * 14, 26)
		P(lot, Vector3.new(0.7, 3.2, 0.7), CFrame.new(bbX, 1.6, bbZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.concrete, Enum.Material.Concrete, { name = "BirdBathStem", shape = Enum.PartType.Cylinder, collide = true })
		P(lot, Vector3.new(0.7, 4.2, 4.2), CFrame.new(bbX, 3.4, bbZ) * CFrame.Angles(0, 0, math.rad(90)),
			C.concrete, Enum.Material.Concrete, { name = "BirdBathBowl", shape = Enum.PartType.Cylinder, shadow = true })
	end
	return lot
end

---------------------------------------------------------------- WORLD LAYOUT (v6 hub + private sites)
-- Street helpers shared by the hub and every site frontage.
local function roadEW(parent, x1, x2, z, w)
	local len = x2 - x1
	box(parent, (x1 + x2) / 2, 0.08, z, len, 0.16, w, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "Road", collide = true })
	for _, s in ipairs({ -1, 1 }) do
		box(parent, (x1 + x2) / 2, 0.2, z + s * (w / 2 - 1.2), len, 0.06, 0.55,
			C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	for x = x1 + 18, x2 - 10, 36 do
		box(parent, x, 0.2, z, 6, 0.06, 0.7, C.yellow, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	speckle(parent, (x1 + x2) / 2, z, len - 4, w - 3, 0.19, math.min(90, math.floor(len / 5)),
		{ Color3.fromRGB(86, 88, 96), Color3.fromRGB(38, 40, 46), Color3.fromRGB(110, 112, 118) },
		Enum.Material.Asphalt, math.floor(z * 3 + len), 0.3, 1.1)
end

local function roadNS(parent, x, z1, z2, w)
	local len = z2 - z1
	box(parent, x, 0.08, (z1 + z2) / 2, w, 0.16, len, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "Road", collide = true })
	for _, s in ipairs({ -1, 1 }) do
		box(parent, x + s * (w / 2 - 1.2), 0.2, (z1 + z2) / 2, 0.55, 0.06, len,
			C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	for z = z1 + 18, z2 - 10, 36 do
		box(parent, x, 0.2, z, 0.7, 0.06, 6, C.yellow, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	speckle(parent, x, (z1 + z2) / 2, w - 3, len - 4, 0.19, math.min(90, math.floor(len / 5)),
		{ Color3.fromRGB(86, 88, 96), Color3.fromRGB(38, 40, 46), Color3.fromRGB(110, 112, 118) },
		Enum.Material.Asphalt, math.floor(x * 3 + len), 0.3, 1.1)
end

local function sidewalkEW(parent, x1, x2, z)
	box(parent, (x1 + x2) / 2, 0.22, z, x2 - x1, 0.44, 6.5, C.concrete, Enum.Material.Concrete, 0,
		{ name = "Sidewalk", collide = true })
	for x = x1 + 10, x2 - 5, 24 do
		box(parent, x, 0.47, z, 0.3, 0.05, 6.5, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	speckle(parent, (x1 + x2) / 2, z, x2 - x1 - 4, 5.6, 0.47, math.min(60, math.floor((x2 - x1) / 7)),
		{ Color3.fromRGB(150, 152, 154), Color3.fromRGB(208, 210, 212) }, Enum.Material.Concrete,
		math.floor(z * 5 + x2), 0.25, 0.7)
end

local function parkingPad(parent, x, z, w, d)
	box(parent, x, 0.12, z, w, 0.24, d, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "ParkingPad", collide = true })
	speckle(parent, x, z, w - 2, d - 2, 0.27, math.floor(w * d / 60),
		{ Color3.fromRGB(86, 88, 96), Color3.fromRGB(38, 40, 46) }, Enum.Material.Asphalt,
		math.floor(x + z), 0.3, 1.0)
	local n = math.max(2, math.floor(w / 8))
	for i = 0, n do
		box(parent, x - w / 2 + 2 + i * (w - 4) / n, 0.27, z, 0.5, 0.06, d - 3,
			C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
end

local function districtSign(parent, x, z, yaw, text, sub)
	box(parent, x - 7, 3.4, z, 0.6, 6.8, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	box(parent, x + 7, 3.4, z, 0.6, 6.8, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	sign(parent, x, 8.2, z, 19, 4.0, yaw, text, sub, Color3.fromRGB(36, 110, 66), C.white)
end

local function treeCluster(parent, cx, cz, n, spread)
	for i = 1, n do
		local gx = cx + (i % 4 - 1.5) * spread + rng:NextNumber(-6, 6)
		local gz = cz + (math.floor(i / 4) - 1) * spread + rng:NextNumber(-6, 6)
		makeTree(parent, gx, gz, rng:NextNumber(1.0, 1.6), rng:NextNumber() < 0.45)
	end
end

local function buildShop()
	local ox, oz = OFF.x, OFF.z
	local shop = model(world, "Shop")
	local cx, cz = -152, -58 -- built at OFF(+152,0) -> hub shop (0,-58), front +Z
	-- floor, back + side walls, open storefront with glass wings
	box(shop, cx, 0.3, cz, 40, 0.6, 30, Color3.fromRGB(196, 200, 204), Enum.Material.Marble, 0, { name = "ShopFloor", collide = true })
	for tx = -3, 3 do -- v7 floor tile grid
		box(shop, cx + tx * 5.7, 0.63, cz, 0.18, 0.05, 30, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	for tz = -2, 2 do
		box(shop, cx, 0.63, cz + tz * 6, 40, 0.05, 0.18, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	speckle(shop, cx, cz, 38, 28, 0.64, 40,
		{ Color3.fromRGB(170, 176, 182), Color3.fromRGB(220, 224, 228) }, Enum.Material.Marble, 4242, 0.3, 0.9)
	box(shop, cx, 8, cz - 15, 40, 16, 1.2, Color3.fromRGB(52, 92, 140), Enum.Material.Brick, 0, { name = "BackWall", collide = true, shadow = true })
	box(shop, cx - 20, 8, cz, 1.2, 16, 30, Color3.fromRGB(52, 92, 140), Enum.Material.Brick, 0, { name = "SideWallW", collide = true, shadow = true })
	box(shop, cx + 20, 8, cz, 1.2, 16, 30, Color3.fromRGB(52, 92, 140), Enum.Material.Brick, 0, { name = "SideWallE", collide = true, shadow = true })
	for _, sx in ipairs({ -14.5, 14.5 }) do -- glass storefront wings, 11-wide open entrance in middle
		box(shop, cx + sx, 6, cz + 15, 11, 12, 0.5, C.glass, Enum.Material.Glass, 0, { name = "StoreGlass", transp = 0.35, collide = true })
		box(shop, cx + sx, 12.6, cz + 15, 11, 1.2, 0.8, C.trim, Enum.Material.Metal)
		box(shop, cx + sx, 0.9, cz + 15, 11, 1.8, 0.8, C.trim, Enum.Material.Metal)
		for i = -1, 1 do
			box(shop, cx + sx + i * 3.6, 6, cz + 15, 0.4, 12, 0.7, C.trim, Enum.Material.Metal)
		end
	end
	box(shop, cx, 14.2, cz + 15, 40, 3.6, 1.2, Color3.fromRGB(38, 70, 112), Enum.Material.Brick, 0, { name = "Fascia", collide = true, shadow = true })
	box(shop, cx, 16.6, cz, 43, 1.0, 33, Color3.fromRGB(70, 74, 84), Enum.Material.Slate, 0, { name = "ShopRoof", collide = true, shadow = true })
	-- striped awning over entrance
	for i = 0, 7 do
		box(shop, cx - 10.5 + i * 3, 11.6, cz + 17.6, 3, 0.3, 5.6,
			i % 2 == 0 and Color3.fromRGB(220, 70, 60) or C.white, Enum.Material.Fabric, 0, { name = "Awning", shadow = true })
	end
	sign(shop, cx, 19.6, cz + 14.5, 34, 5.4, 180, "LEAF CREW SHOP", "nozzles - motors - fuel - rakes", Color3.fromRGB(20, 60, 110), C.yellow)
	box(shop, cx - 14, 17.6, cz + 14.5, 0.6, 4, 0.6, C.metal, Enum.Material.Metal)
	box(shop, cx + 14, 17.6, cz + 14.5, 0.6, 4, 0.6, C.metal, Enum.Material.Metal)
	-- interior: counter, register, shelves with nozzle display models + price signs
	box(shop, cx + 8, 2.2, cz - 6, 16, 3.4, 3, C.wood, Enum.Material.WoodPlanks, 0, { name = "Counter", collide = true, shadow = true })
	box(shop, cx + 8, 4.05, cz - 6, 16.6, 0.35, 3.6, C.woodDark, Enum.Material.Wood, 0, { name = "CounterTop" })
	box(shop, cx + 13, 5.0, cz - 6, 2.2, 1.6, 1.8, C.black, Enum.Material.SmoothPlastic, 0, { name = "Register" })
	box(shop, cx + 13, 6.1, cz - 6.4, 2.0, 1.0, 0.2, Color3.fromRGB(120, 230, 160), Enum.Material.Neon, 0, { name = "RegisterScreen" })
	local displays = {
		{ "FAN NOZZLE", "starter - wide blow", Color3.fromRGB(120, 200, 240) },
		{ "JET NOZZLE", "450 coins - wet killer", Color3.fromRGB(240, 160, 60) },
		{ "TURBO NOZZLE", "2200 coins - spinning power", Color3.fromRGB(220, 60, 60) },
		{ "WIDE NOZZLE", "3600 coins - huge flat swath", Color3.fromRGB(90, 200, 120) },
		{ "VACUUM MULCHER", "5200 coins - bags as you go", Color3.fromRGB(240, 240, 250) },
		{ "MOTOR UPGRADES", "more airflow, faster herding", Color3.fromRGB(250, 210, 60) },
	}
	for i, d in ipairs(displays) do
		local sx = cx - 16.5 + (i - 1) * 6.6
		box(shop, sx, 3.4, cz - 13.4, 5.6, 6.8, 1.6, C.woodDark, Enum.Material.Wood, 0, { name = "ShelfUnit", collide = true })
		for lvl = 0, 1 do
			box(shop, sx, 1.6 + lvl * 2.1, cz - 12.4, 5.6, 0.3, 1.6, C.wood, Enum.Material.WoodPlanks)
			-- little wand model on each shelf level
			local wy = 2.6 + lvl * 2.1
			P(shop, Vector3.new(0.35, 2.6, 0.35), CFrame.new(sx - 1.2, wy, cz - 12.3) * CFrame.Angles(0, 0, math.rad(65)),
				d[3], Enum.Material.Metal, { name = "DisplayWand", shape = Enum.PartType.Cylinder })
			P(shop, Vector3.new(0.9, 1.1, 0.9), CFrame.new(sx + 0.6, wy + 0.7, cz - 12.3) * CFrame.Angles(0, 0, math.rad(-90)),
				d[3], Enum.Material.Metal, { name = "DisplayTip", mesh = "cone" })
			box(shop, sx + 1.8, wy - 0.4, cz - 12.3, 1.1, 1.8, 1.1, Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic,
				0, { name = "DetergentBottle" })
		end
		sign(shop, sx, 8.3, cz - 12.9, 6.2, 2.0, 180, d[1], d[2], Color3.fromRGB(24, 52, 84), C.white)
	end
	-- big refill tank beside the shop (refill point) + hose reel
	P(shop, Vector3.new(7, 13, 7), CFrame.new(cx + 26, 4.2, cz + 10) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(70, 150, 220), Enum.Material.Metal, { name = "RefillTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(shop, Vector3.new(7.4, 1.2, 7.4), CFrame.new(cx + 26, 8.6, cz + 10) * CFrame.Angles(0, 0, math.rad(90)),
		C.white, Enum.Material.Metal, { name = "TankBand", shape = Enum.PartType.Cylinder })
	sign(shop, cx + 26, 5.5, cz + 13.8, 8, 2.4, 180, "FREE REFILL", "stand here to fill your fuel", Color3.fromRGB(30, 110, 60), C.white)
	table.insert(refillPoints, { pos = Vector3.new(cx + 26 + ox, 2, cz + 12 + oz), on = true })
	-- parking stripes in front
	for i = 0, 4 do
		box(shop, cx - 16 + i * 8, 0.14, cz + 26, 0.5, 0.08, 13, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(shop, cx, 0.1, cz + 26, 44, 0.2, 15, C.asphalt, Enum.Material.Asphalt, 0, { name = "ShopLot", collide = true })
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 238, 205); light.Brightness = 2.1; light.Range = 46
	light.Parent = box(shop, cx, 13, cz, 1, 0.5, 1, Color3.fromRGB(255, 244, 210), Enum.Material.Neon, 0, { name = "ShopLight" })
	-- round-3 interior depth: beams, pendants, pegboard tool wall,
	-- runner rug, plant, queue rope, wall clock, leaf-bag stack
	for bx = -15, 15, 10 do
		box(shop, cx + bx, 15.1, cz, 1.2, 1.1, 29, C.woodDark,
			Enum.Material.Wood, 0, { name = "ShopBeam" })
	end
	for _, lx in ipairs({ -11, 11 }) do
		box(shop, cx + lx, 13.6, cz + 5, 0.2, 3, 0.2, C.black,
			Enum.Material.Metal, 0, { query = false, name = "PendantCord" })
		box(shop, cx + lx, 11.9, cz + 5, 3.1, 1.6, 3.1,
			Color3.fromRGB(190, 90, 40), Enum.Material.Metal, 0,
			{ mesh = "cone", name = "PendantShade" })
		local bulb = box(shop, cx + lx, 11.2, cz + 5, 1.05, 1.05, 1.05,
			Color3.fromRGB(255, 216, 150), Enum.Material.Neon, 0,
			{ shape = Enum.PartType.Ball, query = false, shadow = false,
				name = "PendantBulb", noJitter = true })
		local pl2 = Instance.new("PointLight")
		pl2.Color = Color3.fromRGB(255, 208, 145)
		pl2.Brightness = 1.9
		pl2.Range = 42
		pl2.Parent = bulb
	end
	box(shop, cx, 0.68, cz + 8, 9, 0.1, 15, Color3.fromRGB(150, 62, 30),
		Enum.Material.Fabric, 0, { query = false, name = "ShopRunner" })
	box(shop, cx, 0.72, cz + 8, 7.4, 0.06, 13.4, Color3.fromRGB(220, 150, 52),
		Enum.Material.Fabric, 0, { query = false, shadow = false, name = "ShopRunnerInner" })
	-- pegboard on east wall with hanging tools
	box(shop, cx + 19.2, 7.5, cz - 4, 0.35, 10, 17,
		Color3.fromRGB(170, 132, 92), Enum.Material.WoodPlanks, 0,
		{ name = "Pegboard", collide = true })
	for i = 0, 5 do
		local pz = cz - 10.5 + i * 2.7
		box(shop, cx + 18.8, 8.6, pz, 0.3, 4.6, 0.3, C.wood,
			Enum.Material.Wood, 0, { query = false, name = "PegToolHandle" })
		box(shop, cx + 18.8, 5.9, pz, 0.3, 1.1, 2.1,
			({ Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
				Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120) })[i % 4 + 1],
			Enum.Material.Metal, 0, { query = false, name = "PegToolHead" })
	end
	-- queue rope + posts, plant, clock, bag stack
	for _, qx in ipairs({ cx - 4, cx + 6 }) do
		local post = P(shop, Vector3.new(0.42, 3.6, 0.42),
			CFrame.new(qx, 2.4, cz + 1) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(180, 150, 80), Enum.Material.Metal,
			{ shape = Enum.PartType.Cylinder, name = "QueuePost", collide = true })
		box(shop, qx, 4.45, cz + 1, 0.85, 0.85, 0.85,
			Color3.fromRGB(200, 170, 90), Enum.Material.Metal, 0,
			{ shape = Enum.PartType.Ball, query = false, name = "QueueKnob" })
	end
	for i = 0, 7 do
		local t = i / 7
		box(shop, cx - 4 + t * 10, 4.05 - math.sin(t * math.pi) * 0.75, cz + 1,
			1.5, 0.32, 0.32, Color3.fromRGB(150, 44, 44), Enum.Material.Fabric, 0,
			{ query = false, name = "QueueRope" })
	end
	local pot = P(shop, Vector3.new(2.6, 3.4, 3.4),
		CFrame.new(cx - 16.5, 1.9, cz + 11) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(170, 90, 60), Enum.Material.Brick,
		{ shape = Enum.PartType.Cylinder, name = "PlantPot", collide = true })
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		box(shop, cx - 16.5 + math.cos(a) * 1.1, 5.2, cz + 11 + math.sin(a) * 1.1,
			2.5, 2.9, 2.5, Color3.fromRGB(70, 140, 70), Enum.Material.Grass, 0,
			{ shape = Enum.PartType.Ball, query = false, name = "PlantLeaf" })
	end
	local clockFace = P(shop, Vector3.new(0.4, 4.4, 4.4),
		CFrame.new(cx - 13, 12.2, cz - 14.2) * CFrame.Angles(0, 0, math.pi / 2),
		C.white, Enum.Material.SmoothPlastic,
		{ shape = Enum.PartType.Cylinder, query = false, name = "WallClock" })
	box(shop, cx - 13, 12.9, cz - 13.9, 0.22, 1.6, 0.15, C.black,
		Enum.Material.SmoothPlastic, 0, { query = false, name = "ClockHand" })
	for i = 0, 4 do -- paper leaf-bag stack by the door
		box(shop, cx + 16.8, 1.15 + i * 0.62, cz + 11.5, 3.6, 0.55, 2.6,
			Color3.fromRGB(196, 158, 104), Enum.Material.Fabric, (i % 3 - 1) * 7,
			{ name = "BagStack", collide = i == 0 })
	end
	-- Interior/entry readability pass: warm cream liner over the dark
	-- blue brick (interior faces only), a stocked display table + stools
	-- in the entry sightline, counter props, planters + posted OPEN sign.
	box(shop, cx, 7.5, cz - 14.25, 38.5, 13.5, 0.25, Color3.fromRGB(238, 226, 198),
		Enum.Material.SmoothPlastic, 0, { name = "ShopLinerBack", query = false })
	for _, sx in ipairs({ -19.25, 19.25 }) do
		box(shop, cx + sx, 7.5, cz, 0.25, 13.5, 28.5, Color3.fromRGB(238, 226, 198),
			Enum.Material.SmoothPlastic, 0, { name = "ShopLinerSide", query = false })
		box(shop, cx + sx * 0.985, 2.2, cz, 0.3, 3.2, 28.5, Color3.fromRGB(150, 96, 54),
			Enum.Material.WoodPlanks, 0, { name = "ShopWainscot", query = false })
	end
	box(shop, cx, 2.2, cz - 14.1, 38.5, 3.2, 0.3, Color3.fromRGB(150, 96, 54),
		Enum.Material.WoodPlanks, 0, { name = "ShopWainscotBack", query = false })
	-- display table (west of runner, first thing seen through the door)
	box(shop, cx - 10, 2.0, cz + 3, 9, 0.45, 4.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "DisplayTableTop", collide = true, shadow = true })
	for _, lx in ipairs({ -13.8, -6.2 }) do
		box(shop, cx + lx, 0.95, cz + 3, 0.7, 1.9, 4.0, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "DisplayTableLeg", collide = true })
	end
	for i, dc in ipairs({ Color3.fromRGB(240, 160, 60), Color3.fromRGB(90, 200, 120),
		Color3.fromRGB(120, 200, 240), Color3.fromRGB(220, 60, 60) }) do
		local tx = cx - 13.2 + (i - 1) * 2.15
		box(shop, tx, 3.0, cz + 3, 1.5, 1.55, 1.5, dc, Enum.Material.Metal, 0,
			{ name = "DisplayBlowerBody", query = false })
		P(shop, Vector3.new(0.32, 2.5, 0.32),
			CFrame.new(tx + 0.8, 2.8, cz + 3) * CFrame.Angles(0, 0, math.rad(72)),
			dc, Enum.Material.Metal, { name = "DisplayBlowerTube", shape = Enum.PartType.Cylinder, query = false })
		box(shop, tx, 2.35, cz + 4.45, 1.5, 0.5, 0.12, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "DisplayPriceCard", query = false })
	end
	sign(shop, cx - 10, 5.0, cz + 3, 7.6, 1.3, 180, "TRY BEFORE YOU BUY", "nozzles on the table - SHOP button to buy",
		Color3.fromRGB(24, 52, 84), C.white)
	for _, px in ipairs({ -13.6, -6.4 }) do -- sign posts (never floating)
		box(shop, cx + px, 3.9, cz + 2.8, 0.32, 3.4, 0.32, C.woodDark, Enum.Material.Wood, 0,
			{ name = "DisplaySignPost", query = false })
	end
	for _, sx in ipairs({ -12.5, -7.5 }) do -- stools by the table
		P(shop, Vector3.new(0.55, 2.1, 2.1),
			CFrame.new(cx + sx, 2.05, cz + 7.2) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(190, 90, 40), Enum.Material.Fabric,
			{ name = "ShopStoolSeat", shape = Enum.PartType.Cylinder, collide = true })
		P(shop, Vector3.new(1.7, 0.35, 0.35), CFrame.new(cx + sx, 0.95, cz + 7.2),
			C.metal, Enum.Material.Metal, { name = "ShopStoolLeg", shape = Enum.PartType.Cylinder, query = false })
	end
	-- counter props: fuel cans, card reader, tip jar, plant (bare-counter fix)
	for i, fc in ipairs({ Color3.fromRGB(220, 70, 60), Color3.fromRGB(240, 180, 60) }) do
		box(shop, cx + 1.5 + i * 1.9, 5.15, cz - 6.6, 1.5, 1.9, 1.1, fc, Enum.Material.Metal, 0,
			{ name = "CounterFuelCan", query = false })
	end
	box(shop, cx + 9.5, 4.85, cz - 5.2, 1.3, 1.15, 0.9, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "CardReader", query = false })
	box(shop, cx + 9.5, 5.55, cz - 5.2, 1.1, 0.35, 0.7, Color3.fromRGB(120, 230, 160),
		Enum.Material.Neon, 0, { name = "CardReaderScreen", query = false })
	P(shop, Vector3.new(1.15, 1.0, 1.0), CFrame.new(cx + 6.2, 4.85, cz - 5.1),
		Color3.fromRGB(190, 225, 235), Enum.Material.Glass,
		{ name = "TipJar", shape = Enum.PartType.Cylinder, query = false, transp = 0.35 })
	box(shop, cx, 0.72, cz + 14.2, 8.5, 0.14, 2.6, Color3.fromRGB(44, 84, 96),
		Enum.Material.Fabric, 0, { name = "WelcomeMat", query = false })
	for _, sx in ipairs({ -8.5, 8.5 }) do -- entry planters flanking the door
		box(shop, cx + sx, 1.0, cz + 18.6, 4.6, 2.0, 2.2, Color3.fromRGB(150, 96, 54),
			Enum.Material.WoodPlanks, 0, { name = "EntryPlanter", collide = true })
		for i = -1, 1 do
			box(shop, cx + sx + i * 1.4, 2.7, cz + 18.6, 1.7, 1.5, 1.7,
				Color3.fromRGB(70, 140, 70), Enum.Material.Grass, 0,
				{ shape = Enum.PartType.Ball, query = false, name = "EntryPlanterBush" })
			box(shop, cx + sx + i * 1.4 + 0.4, 3.35, cz + 18.2, 0.55, 0.55, 0.55,
				Color3.fromRGB(240, 150, 60), Enum.Material.SmoothPlastic, 0,
				{ shape = Enum.PartType.Ball, query = false, name = "EntryPlanterFlower" })
		end
	end
	box(shop, cx + 13.5, 2.6, cz + 19.5, 0.45, 5.2, 0.45, C.woodDark, Enum.Material.Wood, 0,
		{ name = "OpenSignPost", collide = true })
	sign(shop, cx + 13.5, 5.9, cz + 19.5, 5.2, 2.0, 180, "OPEN", "gear - fuel - rakes",
		Color3.fromRGB(30, 110, 60), C.white)	-- Vibrant reference pass: striped market stall + bunting + lantern
	-- post at shop entry (dense modeled hub, saturated palette).
	for _, px in ipairs({ cx - 24, cx - 14 }) do
		box(shop, px, 4.4, cz + 22, 0.55, 8.8, 0.55, Color3.fromRGB(146, 96, 52),
			Enum.Material.Wood, 0, { collide = true, name = "StallPost" })
	end
	for i = 0, 5 do -- green/white striped awning
		box(shop, cx - 23.2 + i * 1.75, 9.3, cz + 22.6, 1.8, 0.32, 6.4,
			i % 2 == 0 and Color3.fromRGB(36, 196, 92) or Color3.fromRGB(250, 248, 240),
			Enum.Material.Fabric, 0, { rx = 14, name = "StallAwning", query = false, shadow = false })
	end
	box(shop, cx - 19, 2.1, cz + 22, 10.5, 0.5, 4.6, Color3.fromRGB(196, 132, 72),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "StallCounter" })
	for i, cc2 in ipairs({ Color3.fromRGB(255, 92, 60), Color3.fromRGB(255, 196, 40),
		Color3.fromRGB(60, 170, 255), Color3.fromRGB(255, 120, 190) }) do
		box(shop, cx - 22.5 + i * 2.3, 3.3, cz + 22, 1.7, 1.9, 1.7, cc2,
			Enum.Material.SmoothPlastic, i * 17, { name = "StallGoods", query = false })
	end
	for i = 0, 7 do -- bunting across entry
		box(shop, cx - 14 + i * 4, 11.6 - math.sin(i / 7 * math.pi) * 1.1, cz + 17.5,
			1.7, 2.1, 0.14, ({ Color3.fromRGB(255, 80, 60), Color3.fromRGB(255, 190, 40),
			Color3.fromRGB(50, 200, 110), Color3.fromRGB(60, 160, 255) })[i % 4 + 1],
			Enum.Material.Fabric, 0, { mesh = "wedge", name = "Bunting", query = false, shadow = false })
	end
	box(shop, cx + 15, 4.2, cz + 20, 0.5, 8.4, 0.5, Color3.fromRGB(70, 52, 36),
		Enum.Material.Wood, 0, { collide = true, name = "LanternPost" })
	box(shop, cx + 15, 8.9, cz + 20, 1.5, 1.9, 1.5, Color3.fromRGB(255, 196, 80),
		Enum.Material.Neon, 0, { name = "LanternGlow", query = false, shadow = false, noJitter = true })
	-- Texture/models pass (procedural, no external assets): wood grain
	-- on liner/counter/table, brick mortar on fascia, concrete cracks
	-- on the lot, grass variation at entry, shingle rows, tank seams,
	-- cone shrubs replacing planter blobs. Decor: query/shadow off.
	for i = 0, 5 do -- liner wood grain (horizontal, varied tone)
		box(shop, cx, 3.4 + i * 1.9, cz - 14.05, 38.5, 0.16, 0.1,
			i % 2 == 0 and Color3.fromRGB(214, 196, 162) or Color3.fromRGB(226, 210, 178),
			Enum.Material.Wood, 0, { name = "TexWoodGrain", query = false, shadow = false })
	end
	for i = 0, 3 do -- counter-front grain + display-table grain
		box(shop, cx + 8, 1.2 + i * 0.85, cz - 4.42, 15.6, 0.14, 0.1,
			Color3.fromRGB(96, 64, 38), Enum.Material.Wood, 0,
			{ name = "TexCounterGrain", query = false, shadow = false })
		box(shop, cx - 10, 2.26, cz + 1.4 + i * 1.05, 8.8, 0.06, 0.22,
			Color3.fromRGB(70, 48, 30), Enum.Material.Wood, 0,
			{ name = "TexTableGrain", query = false, shadow = false })
	end
	for i = 0, 2 do -- brick mortar lines on fascia
		box(shop, cx, 13.1 + i * 1.15, cz + 15.65, 39.5, 0.16, 0.1,
			Color3.fromRGB(196, 200, 204), Enum.Material.Concrete, 0,
			{ name = "TexBrickMortar", query = false, shadow = false })
	end
	for i, cp in ipairs({ { -14, 24, 18 }, { -4, 29, -24 }, { 9, 23, 42 }, { 16, 30, -12 } }) do
		box(shop, cx + cp[1], 0.24, cz + cp[2], 5.5, 0.05, 0.28,
			Color3.fromRGB(52, 54, 58), Enum.Material.Concrete, cp[3],
			{ name = "TexConcreteCrack", query = false, shadow = false })
		box(shop, cx + cp[1] + 1.8, 0.24, cz + cp[2] + 1.2, 3.2, 0.05, 0.24,
			Color3.fromRGB(52, 54, 58), Enum.Material.Concrete, cp[3] + 55,
			{ name = "TexConcreteCrack", query = false, shadow = false })
	end
	for i, gp in ipairs({ { -12, 20 }, { 12, 21 }, { -17, 17 }, { 17, 18 } }) do
		box(shop, cx + gp[1], 0.16, cz + gp[2], 6.5, 0.1, 4.2,
			i % 2 == 0 and Color3.fromRGB(84, 128, 58) or Color3.fromRGB(104, 142, 66),
			Enum.Material.Grass, i * 23, { name = "TexGrassPatch", query = false, shadow = false })
	end
	for i = 0, 3 do -- shingle rows on roof front edge
		box(shop, cx, 16.35 + i * 0.34, cz + 16.9 - i * 0.55, 42.5, 0.3, 0.85,
			i % 2 == 0 and Color3.fromRGB(62, 66, 76) or Color3.fromRGB(78, 82, 92),
			Enum.Material.Slate, 0, { name = "TexShingle", query = false, shadow = false })
	end
	for i = -1, 1 do -- metal panel seams on refill tank
		box(shop, cx + 26 + i * 3.4, 4.2, cz + 13.62, 0.22, 6.4, 0.12,
			Color3.fromRGB(44, 96, 150), Enum.Material.Metal, 0,
			{ name = "TexMetalSeam", query = false, shadow = false })
	end
	for _, sx in ipairs({ -8.5, 8.5 }) do -- cone shrub model in entry planters
		box(shop, cx + sx, 4.6, cz + 18.6, 2.3, 3.4, 2.3,
			Color3.fromRGB(52, 116, 58), Enum.Material.Grass, 0,
			{ mesh = "cone", name = "ModelConeShrub", query = false })
	end

end

local function buildSpawnPlaza()
	local ox, oz = OFF.x, OFF.z
	local plaza = model(world, "SpawnPlaza")
	local cx, cz = -152, 58 -- built at OFF(+152,0) -> hub plaza (0,58)
	P(plaza, Vector3.new(0.5, 34, 34), CFrame.new(cx, 0.25, cz) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "PlazaSlab", shape = Enum.PartType.Cylinder, collide = true })
	P(plaza, Vector3.new(0.56, 26, 26), CFrame.new(cx, 0.28, cz) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(90, 170, 230), Enum.Material.Concrete, { name = "PlazaRing", shape = Enum.PartType.Cylinder, collide = true })
	speckle(plaza, cx, cz, 30, 30, 0.56, 44,
		{ Color3.fromRGB(150, 152, 154), Color3.fromRGB(70, 140, 200), Color3.fromRGB(208, 210, 212) },
		Enum.Material.Concrete, 777, 0.3, 0.9)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = CFrame.new(cx + ox, 0.8, cz + oz)
	spawn.Color = Color3.fromRGB(70, 160, 240)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Parent = plaza
	partCount += 1
	sign(plaza, cx, 9, cz + 15, 26, 5, 0, "LEAF BLOWER SIMULATOR", "grab a job - herd leaves to the tarp, bag the pile", Color3.fromRGB(20, 60, 110), C.white)
	box(plaza, cx - 11, 4.5, cz + 15, 0.7, 9, 0.7, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	box(plaza, cx + 11, 4.5, cz + 15, 0.7, 9, 0.7, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	-- Crew B declutter: physical tutorial step signs REMOVED (they
	-- duplicated the HOW-TO card / objective UI and left orphan posts
	-- after hub-compact sign culling). Title sign + UI carry it.
	-- (Jan 1 Bobby: no physical job board -- TAKE A JOB tab only;
	-- plaza space reclaimed, benches/planters stay)
	-- benches, planters, fountain-ish water feature
	for _, off in ipairs({ { -10, 8 }, { 10, 8 } }) do
		box(plaza, cx + off[1], 1.2, cz + off[2], 6, 0.4, 1.8, C.wood, Enum.Material.WoodPlanks, 0, { name = "Bench", collide = true })
		box(plaza, cx + off[1], 2.4, cz + off[2] + 0.9, 6, 1.6, 0.3, C.wood, Enum.Material.WoodPlanks)
		box(plaza, cx + off[1] - 2.4, 0.6, cz + off[2], 0.5, 1.2, 1.6, C.black, Enum.Material.Metal)
		box(plaza, cx + off[1] + 2.4, 0.6, cz + off[2], 0.5, 1.2, 1.6, C.black, Enum.Material.Metal)
	end
	for _, off in ipairs({ { -14, -2 }, { 14, 2 }, { -6, 14 }, { 6, 14 } }) do
		P(plaza, Vector3.new(1.6, 4.4, 4.4), CFrame.new(cx + off[1], 0.8, cz + off[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(170, 90, 60), Enum.Material.Brick, { name = "Planter", shape = Enum.PartType.Cylinder, collide = true })
		makeBush(plaza, cx + off[1], cz + off[2], 0.85)
	end
	-- round-2 arrival dressing in the spawn sightline (north): bunting
	-- tutorials, pumpkin cluster, play leaf-mound with rake,
	-- foreground drifts so first view is not flat lawn + sign backs
	for i = 0, 12 do
		local t = i / 12
		box(plaza, cx + 17 - t * 30, 10.6 - math.sin(t * math.pi) * 1.8, cz - 9 - t * 4,
			1.05, 1.55, 0.08,
			({ Color3.fromRGB(214, 110, 40), Color3.fromRGB(240, 190, 70),
				Color3.fromRGB(150, 62, 30), Color3.fromRGB(240, 236, 224) })[i % 4 + 1],
			Enum.Material.Fabric, 8, { query = false, shadow = false, name = "BuntingFlag" })
	end
	for i, pp in ipairs({ { -19, -18, 1.5 }, { -16.6, -19.4, 1.1 }, { -17.8, -16.2, 0.85 } }) do
		P(plaza, Vector3.new(pp[3] * 2, pp[3] * 1.6, pp[3] * 2),
			CFrame.new(cx + pp[1], pp[3] * 0.8, cz + pp[2]),
			Color3.fromRGB(222, 116, 36), Enum.Material.SmoothPlastic,
			{ name = "Pumpkin", shape = Enum.PartType.Ball, shadow = true })
		box(plaza, cx + pp[1], pp[3] * 1.75, cz + pp[2], 0.32, 0.7, 0.32,
			Color3.fromRGB(84, 96, 52), Enum.Material.Wood, 12, { query = false, name = "PumpkinStem" })
	end
	for i = 0, 6 do -- play mound: clustered leaf blobs, not a block
		local a = i / 7 * math.pi * 2
		P(plaza, Vector3.new(4.6 - (i % 3), 2.0, 4.2 - (i % 2)),
			CFrame.new(cx - 24 + math.cos(a) * 2.2, 0.85, cz - 4 + math.sin(a) * 2.0),
			({ Color3.fromRGB(196, 104, 34), Color3.fromRGB(168, 66, 28),
				Color3.fromRGB(220, 150, 52) })[i % 3 + 1],
			Enum.Material.Ground, { name = "PlayLeafMound", shape = Enum.PartType.Ball, query = false })
	end
	box(plaza, cx - 19.4, 2.6, cz - 6.5, 0.28, 6.4, 0.28, C.wood, Enum.Material.Wood, 0,
		{ query = false, name = "LeaningRakeHandle" })
	box(plaza, cx - 19.4, 0.45, cz - 6.5, 2.4, 0.9, 0.16, C.metal, Enum.Material.Metal, 0,
		{ query = false, name = "LeaningRakeHead" })
	speckle(plaza, cx, cz - 22, 64, 18, 0.62, 60,
		{ Color3.fromRGB(196, 104, 34), Color3.fromRGB(168, 66, 28), Color3.fromRGB(220, 150, 52) },
		Enum.Material.Ground, 3131, 0.7, 1.8)
	for i = 0, 9 do -- south foreground drift clusters (eye-render flat lawn)
		local dx = -34 + i * 7.5
		for k = 0, 2 do
			P(plaza, Vector3.new(3.9 - k * 0.7, 2.0, 3.1 - k * 0.5),
				CFrame.new(cx + dx + (k - 1) * 1.7, 0.55 + k * 0.3, cz + 30 + (i % 3) * 4.5),
				({ C.leaf, C.leafDark, Color3.fromRGB(220, 150, 52) })[(i + k) % 3 + 1],
				Enum.Material.Ground, { name = "ForegroundDrift", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- Plaza edge: how-it-works sign + bike rack (truck yard is west).
	box(plaza, cx - 2, 2.6, cz - 26, 0.5, 5.2, 0.5, C.metal, Enum.Material.Metal, 0, { collide = true })
	sign(plaza, cx - 2, 6.8, cz - 26, 17, 3.8, 180, "YOUR JOB SITE", "take a job - private site, your truck + refill at the curb", Color3.fromRGB(20, 60, 110), C.white)
	for i = 0, 3 do
		P(plaza, Vector3.new(2.6, 0.3, 0.3), CFrame.new(cx + 8, 1.3, cz - 28 + i * 1.8) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "BikeRack", shape = Enum.PartType.Cylinder, collide = true })
	end
end
local function buildStorefront()
	local ox, oz = OFF.x, OFF.z
	local s = model(world, "Storefront")
	local cx, cz = 152, -58 -- front faces +Z
	-- Round 3: ENTERABLE Maple Mart interior (was solid block).
	-- Shell + grocery aisles, coffee counter, coolers, checkout;
	-- doors stand open. Leaf job stays outside/roof; interior is
	-- the reward for exploring + reads warm through the glass.
	local wallC = Color3.fromRGB(196, 170, 140)
	box(s, cx, 0.3, cz, 44, 0.6, 28, Color3.fromRGB(206, 200, 188),
		Enum.Material.Marble, 0, { name = "MartFloor", collide = true })
	for tx = -3, 3 do
		box(s, cx + tx * 6.2, 0.63, cz, 0.18, 0.05, 27, C.concreteDark,
			Enum.Material.Concrete, 0, { query = false, shadow = false })
	end
	box(s, cx, 7.5, cz - 13.4, 44, 15, 1.2, wallC, Enum.Material.Brick, 0,
		{ name = "MartBackWall", collide = true, shadow = true })
	for _, sgn in ipairs({ -1, 1 }) do
		box(s, cx + sgn * 21.4, 7.5, cz, 1.2, 15, 28, wallC,
			Enum.Material.Brick, 0, { name = "MartSideWall", collide = true, shadow = true })
	end
	box(s, cx, 12.6, cz + 13.4, 44, 4.8, 1.2, wallC, Enum.Material.Brick, 0,
		{ name = "MartHeader", collide = true, shadow = true })
	box(s, cx, 0.7, cz + 13.4, 44, 1.4, 1.2, wallC, Enum.Material.Brick, 0,
		{ name = "MartSill", collide = true })
	for _, px in ipairs({ -20.5, -12.6, -4.4, 4.4, 12.6, 20.5 }) do
		box(s, cx + px, 5.6, cz + 13.4, 1.6, 9.6, 1.2, wallC,
			Enum.Material.Brick, 0, { name = "MartPier", collide = true })
	end
	box(s, cx, 14.6, cz, 44, 0.8, 28, Color3.fromRGB(238, 234, 224),
		Enum.Material.SmoothPlastic, 0, { name = "MartCeiling", collide = true })
	-- Round 4: interior side/back walls were flat tan slabs in the eye
	-- render. Wainscot band + brick courses give them a surface.
	for _, sgn in ipairs({ -1, 1 }) do
		box(s, cx + sgn * 20.72, 2.2, cz, 0.18, 3.2, 27.6,
			Color3.fromRGB(120, 44, 44), Enum.Material.WoodPlanks, 0,
			{ query = false, shadow = false, name = "MartWainscot" })
		box(s, cx + sgn * 20.72, 3.95, cz, 0.24, 0.35, 27.6,
			C.woodDark, Enum.Material.Wood, 0,
			{ query = false, shadow = false, name = "MartWainscotRail" })
		for wy = 5.2, 13.5, 1.65 do
			box(s, cx + sgn * 20.76, wy, cz, 0.12, 0.2, 27.6,
				Color3.fromRGB(164, 138, 112), Enum.Material.Brick, 0,
				{ query = false, shadow = false, name = "MartBrickCourse" })
		end
	end
	for wy = 5.2, 13.5, 1.65 do
		box(s, cx, wy, cz - 12.76, 43.6, 0.2, 0.12,
			Color3.fromRGB(164, 138, 112), Enum.Material.Brick, 0,
			{ query = false, shadow = false, name = "MartBrickCourse" })
	end
	for lx = -15, 15, 10 do -- ceiling light strips + warm pools
		local strip = box(s, cx + lx, 14.1, cz, 7.5, 0.28, 1.6,
			Color3.fromRGB(255, 240, 205), Enum.Material.Neon, 0,
			{ query = false, shadow = false, name = "MartLightStrip", noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 232, 190)
		pl.Brightness = 1.9
		pl.Range = 40
		pl.Parent = strip
	end
	-- grocery aisles: shelf units with colourful goods (blobs+boxes)
	local goodsC = { Color3.fromRGB(214, 90, 52), Color3.fromRGB(240, 190, 70),
		Color3.fromRGB(90, 170, 90), Color3.fromRGB(70, 130, 200),
		Color3.fromRGB(200, 90, 140), Color3.fromRGB(240, 240, 235) }
	for a = 0, 2 do
		local ax = cx - 13 + a * 11
		box(s, ax, 3.6, cz - 4, 3.2, 7.2, 15, Color3.fromRGB(120, 96, 72),
			Enum.Material.Wood, 0, { name = "AisleShelf", collide = true })
		for lvl = 0, 3 do
			local sy = 1.5 + lvl * 1.85
			for _, sgn in ipairs({ -1, 1 }) do
				box(s, ax + sgn * 1.75, sy, cz - 4, 0.7, 0.22, 15,
					Color3.fromRGB(150, 120, 88), Enum.Material.WoodPlanks, 0,
					{ query = false, name = "AisleBoard" })
				for g = 0, 6 do
					local gz = cz - 10.4 + g * 2.15
					if (g + lvl + a) % 3 == 0 then
						local jar = box(s, ax + sgn * 1.8, sy + 0.62, gz,
							0.72, 1.05, 0.72, goodsC[(g + lvl) % #goodsC + 1],
							Enum.Material.Glass, 0,
							{ shape = Enum.PartType.Cylinder, query = false, name = "GoodsJar" })
						jar.CFrame = jar.CFrame * CFrame.Angles(0, 0, math.pi / 2)
					else
						box(s, ax + sgn * 1.8, sy + 0.62, gz, 0.85, 1.05, 1.35,
							goodsC[(g * 2 + lvl + a) % #goodsC + 1],
							Enum.Material.SmoothPlastic, (g % 3 - 1) * 6,
							{ query = false, name = "GoodsBox" })
					end
				end
			end
		end
		sign(s, ax, 8.6, cz + 3.8, 7, 1.9, 180,
			({ "PANTRY", "SNACKS", "DRINKS" })[a + 1], nil,
			Color3.fromRGB(120, 44, 44), C.white)
	end
	-- produce bins front-left: pumpkin/apple mounds (soft blobs)
	for i = 0, 2 do
		local bx = cx - 17 + i * 6.4
		box(s, bx, 1.7, cz + 8.5, 5.6, 3.4, 4.6, Color3.fromRGB(110, 80, 52),
			Enum.Material.WoodPlanks, 0, { name = "ProduceBin", collide = true })
		for k = 0, 5 do
			local px2 = bx - 1.8 + (k % 3) * 1.8
			local pz2 = cz + 7.4 + math.floor(k / 3) * 2.1
			local pc = i == 0 and Color3.fromRGB(222, 116, 36)
				or i == 1 and Color3.fromRGB(196, 52, 48) or Color3.fromRGB(240, 190, 70)
			P(s, Vector3.new(1.55, 1.35, 1.55), CFrame.new(px2, 3.95, pz2),
				pc, Enum.Material.SmoothPlastic,
				{ shape = Enum.PartType.Ball, query = false, name = "Produce" })
		end
	end
	-- coffee counter east + stools + menu
	box(s, cx + 16.5, 2.4, cz - 8, 8.5, 4.2, 3.4, Color3.fromRGB(96, 64, 44),
		Enum.Material.WoodPlanks, 0, { name = "CoffeeCounter", collide = true })
	box(s, cx + 16.5, 4.7, cz - 8, 9.1, 0.4, 4, C.woodDark,
		Enum.Material.Wood, 0, { name = "CoffeeTop" })
	box(s, cx + 18.5, 6.1, cz - 9.2, 3.4, 2.5, 2, C.metal,
		Enum.Material.Metal, 0, { name = "EspressoMachine" })
	for i = 0, 2 do
		local stool = P(s, Vector3.new(0.5, 2.1, 2.1),
			CFrame.new(cx + 13.4 + i * 3.1, 2.5, cz - 4.6) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(150, 52, 48), Enum.Material.Fabric,
			{ shape = Enum.PartType.Cylinder, name = "StoolSeat", collide = true })
		box(s, cx + 13.4 + i * 3.1, 1.1, cz - 4.6, 0.35, 2.2, 0.35,
			C.metal, Enum.Material.Metal, 0, { query = false, name = "StoolLeg" })
	end
	sign(s, cx + 16.5, 10.4, cz - 12.6, 13, 3.4, 180, "COFFEE",
		"maple latte - pumpkin muffin", Color3.fromRGB(96, 52, 36), C.white)
	-- checkout lane front-right + register + belt
	box(s, cx + 14, 2.1, cz + 8, 11, 3.6, 3.2, Color3.fromRGB(70, 90, 120),
		Enum.Material.Metal, 0, { name = "Checkout", collide = true })
	box(s, cx + 14, 4.05, cz + 8, 11.4, 0.3, 3.5, Color3.fromRGB(40, 42, 48),
		Enum.Material.Rubber, 0, { name = "CheckoutBelt" })
	box(s, cx + 18.2, 5.5, cz + 8, 2.2, 2.2, 2, C.black,
		Enum.Material.SmoothPlastic, 0, { name = "MartRegister" })
	box(s, cx + 18.2, 6.9, cz + 8.8, 1.9, 1.2, 0.18,
		Color3.fromRGB(140, 230, 180), Enum.Material.Neon, 0,
		{ query = false, name = "MartRegisterScreen", noJitter = true })
	-- cooler wall back: glass doors with drink rows
	for i = 0, 3 do
		local kx = cx - 16.5 + i * 8.6
		box(s, kx, 5.4, cz - 12.2, 7.8, 10.8, 1.7, Color3.fromRGB(52, 70, 96),
			Enum.Material.Metal, 0, { name = "Cooler", collide = true })
		box(s, kx, 5.4, cz - 11.25, 6.9, 9.8, 0.3, Color3.fromRGB(170, 215, 240),
			Enum.Material.Glass, 0, { name = "CoolerGlass", transp = 0.35, query = false })
		for lvl = 0, 3 do
			for g = 0, 4 do
				box(s, kx - 2.5 + g * 1.25, 2.2 + lvl * 2.3, cz - 11.5,
					0.72, 1.5, 0.5, goodsC[(g + lvl + i) % #goodsC + 1],
					Enum.Material.SmoothPlastic, 0, { query = false, name = "CoolerDrink" })
			end
		end
	end
	for y = 11.4, 14, 1.3 do -- brick courses on header only (not across glass/door)
		box(s, cx, y, cz + 14.06, 44, 0.14, 0.1, Color3.fromRGB(214, 196, 172), Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(s, cx, 15.8, cz, 47, 1.2, 31, Color3.fromRGB(84, 78, 72), Enum.Material.Slate, 0, { name = "StoreRoof", collide = true, shadow = true })
	box(s, cx, 13.4, cz + 14.4, 44, 2.6, 1.0, Color3.fromRGB(120, 44, 44), Enum.Material.SmoothPlastic, 0, { name = "StoreFascia", shadow = true })
	sign(s, cx, 17.8, cz + 13.5, 36, 4.6, 180, "MAPLE MART", "groceries - coffee - open late", Color3.fromRGB(120, 44, 44), C.white)
	-- glass front with mullions + double doors (leaf surface)
	for i = -2, 2 do
		if i ~= 0 then
			box(s, cx + i * 8.4, 5.6, cz + 14.25, 7.4, 9.6, 0.4, C.glass, Enum.Material.Glass, 0,
				{ name = "StoreWindow", transp = 0.35, collide = true })
			box(s, cx + i * 8.4, 5.6, cz + 14.5, 0.35, 9.6, 0.2, C.trim, Enum.Material.Metal, 0, { query = false })
			box(s, cx + i * 8.4, 5.6, cz + 14.5, 7.4, 0.35, 0.2, C.trim, Enum.Material.Metal, 0, { query = false })
		end
	end
	-- doors stand OPEN (enterable interior, round 3)
	box(s, cx - 5.4, 5.2, cz + 12.2, 3.8, 10.4, 0.4, C.glass, Enum.Material.Glass, 52, { name = "StoreDoorL", transp = 0.3, collide = true })
	box(s, cx + 5.4, 5.2, cz + 12.2, 3.8, 10.4, 0.4, C.glass, Enum.Material.Glass, -52, { name = "StoreDoorR", transp = 0.3, collide = true })
	box(s, cx, 0.68, cz + 12.4, 9, 0.12, 3.4, Color3.fromRGB(120, 44, 44),
		Enum.Material.Fabric, 0, { query = false, name = "MartDoorMat" })
	box(s, cx - 0.5, 5.2, cz + 14.7, 0.25, 3.4, 0.25, C.metal, Enum.Material.Metal)
	box(s, cx + 0.5, 5.2, cz + 14.7, 0.25, 3.4, 0.25, C.metal, Enum.Material.Metal)
	-- striped awning, planters, crates, dumpster
	for i = 0, 10 do
		box(s, cx - 20 + i * 4, 11.4, cz + 16.8, 4, 0.3, 5.2,
			i % 2 == 0 and Color3.fromRGB(120, 44, 44) or C.white, Enum.Material.Fabric, 0, { name = "StoreAwning", shadow = true })
	end
	for _, px in ipairs({ -18, -9, 9, 18 }) do
		box(s, cx + px, 1.0, cz + 16.5, 3.4, 2.0, 2.2, Color3.fromRGB(150, 84, 56), Enum.Material.Brick, 0, { name = "Planter", collide = true })
		makeBush(s, cx + px, cz + 16.5, 0.8)
	end
	-- movable crate stack (leaf hides underneath)
	local crateParts = { promptAnchor(s, cx + 24.5, 7.6, cz + 8, "CratesPrompt") }
	for i = 0, 2 do
		table.insert(crateParts, box(s, cx + 24.5, 1.1 + i * 2.1, cz + 8, 3.6, 2.0, 3.6, C.wood, Enum.Material.WoodPlanks, i * 14, { name = "Crate", collide = true, shadow = true }))
	end
	makeMovable(s, crateParts, Vector3.new(0, 0, 8), "Slide crates aside", "Delivery crates",
		"Crates slid aside - greasy concrete underneath.")
	-- dumpster enclosure west side with its own pad
	box(s, cx - 27, 0.16, cz + 2, 15, 0.32, 20, C.concrete, Enum.Material.Concrete, 0,
		{ name = "DumpsterPad", collide = true })
	box(s, cx - 27, 2.6, cz + 6, 7, 5.2, 4.4, Color3.fromRGB(52, 110, 74), Enum.Material.Metal, 0, { name = "Dumpster", collide = true, shadow = true })
	box(s, cx - 27, 5.5, cz + 6, 7.3, 0.5, 4.7, Color3.fromRGB(40, 88, 58), Enum.Material.Metal, 0, { name = "DumpsterLid" })
	box(s, cx - 27, 2.6, cz - 2, 7, 5.2, 4.4, Color3.fromRGB(70, 90, 120), Enum.Material.Metal, 0, { name = "RecycleDumpster", collide = true, shadow = true })
	box(s, cx - 27, 5.5, cz - 2, 7.3, 0.5, 4.7, Color3.fromRGB(54, 70, 96), Enum.Material.Metal, 0, { name = "DumpsterLid2" })
	for _, wallSeg in ipairs({ { cx - 34.5, cz + 2, 0.4, 20 }, { cx - 27, cz - 8, 15, 0.4 }, { cx - 31, cz + 12, 7, 0.4 } }) do
		box(s, wallSeg[1], 2.4, wallSeg[2], wallSeg[3], 4.8, wallSeg[4], Color3.fromRGB(150, 130, 110),
			Enum.Material.WoodPlanks, 0, { name = "DumpsterEnclosure", collide = true, shadow = true })
	end
	-- bigger parking lot (leaf surface) + stripes + cart corral
	box(s, cx, 0.12, cz + 30, 58, 0.24, 28, C.asphalt, Enum.Material.Asphalt, 0, { name = "StoreLot", collide = true })
	for i = 0, 6 do
		box(s, cx - 24 + i * 8, 0.28, cz + 36, 0.5, 0.06, 12, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(s, cx, 0.28, cz + 24, 56, 0.06, 0.5, C.yellow, Enum.Material.SmoothPlastic, 0, { query = false })
	for i = 0, 4 do
		box(s, cx + 20, 1.6, cz + 22 + i * 1.7, 3.2, 0.3, 1.4, C.metal, Enum.Material.Metal, 0, { name = "Cart" })
		box(s, cx + 20, 2.4, cz + 22 + i * 1.7, 3.2, 1.4, 0.25, C.metal, Enum.Material.Metal)
	end
	for _, rail in ipairs({ { cx + 17.8, cz + 25.4 }, { cx + 22.2, cz + 25.4 } }) do
		P(s, Vector3.new(0.35, 10, 0.35), CFrame.new(rail[1], 1.6, rail[2]) * CFrame.Angles(math.rad(90), 0, 0),
			C.metal, Enum.Material.Metal, { name = "CorralRail", shape = Enum.PartType.Cylinder, collide = true })
	end
	sign(s, cx + 20, 5.2, cz + 19.6, 9, 2.2, 180, "CART RETURN", nil, Color3.fromRGB(120, 44, 44), C.white)
	makeCar(s, cx - 14, cz + 36, 180, Color3.fromRGB(180, 180, 186), "CustomerCar")
	makeCar(s, cx + 6, cz + 36, 180, Color3.fromRGB(90, 160, 120), "CustomerCar2")
	-- drive-thru lane east side: lane slab, menu board, pickup window, canopy
	box(s, cx + 29, 0.14, cz + 2, 13, 0.28, 44, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "DriveThruLane", collide = true })
	box(s, cx + 22.6, 4.6, cz - 2, 0.5, 5.4, 7, C.glass, Enum.Material.Glass, 0,
		{ name = "DriveThruWindow", transp = 0.3, collide = true })
	box(s, cx + 25.5, 9.2, cz - 2, 7, 0.5, 11, Color3.fromRGB(120, 44, 44), Enum.Material.Slate, 0,
		{ name = "DriveThruCanopy", collide = true, shadow = true })
	box(s, cx + 33, 3.4, cz + 12, 0.6, 6.8, 0.6, C.metal, Enum.Material.Metal, 0, { collide = true })
	sign(s, cx + 33, 8.6, cz + 12, 8, 5.4, 90, "DRIVE-THRU", "coffee - sandwiches - shakes", Color3.fromRGB(40, 44, 52), C.white)
	-- back alley slab + loading dock + back door + spigot
	box(s, cx, 0.14, cz - 20, 58, 0.28, 12, C.concrete, Enum.Material.Concrete, 0,
		{ name = "BackAlley", collide = true })
	box(s, cx - 12, 1.8, cz - 15.5, 16, 3.6, 3.4, C.concreteDark, Enum.Material.Concrete, 0,
		{ name = "LoadingDock", collide = true, shadow = true })
	box(s, cx - 12, 5.6, cz - 14.3, 7, 7.6, 0.4, Color3.fromRGB(110, 114, 120), Enum.Material.Metal, 0,
		{ name = "DockDoor", collide = true })
	box(s, cx + 14, 4.2, cz - 14.3, 3.8, 8.4, 0.4, Color3.fromRGB(120, 44, 44), Enum.Material.Metal, 0,
		{ name = "BackDoor", collide = true })
	-- rear service yard behind the alley (retune leaf surface)
	box(s, cx, 0.12, cz - 31, 58, 0.24, 14, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "RearServiceYard", collide = true })
	for i = 0, 5 do
		box(s, cx - 22 + i * 9, 0.27, cz - 31, 0.5, 0.06, 11, C.yellow, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	-- wave-2 second layer: stockroom behind the coffee counter
	-- (partition + open doorway + shelves/pallets/pallet jack) and
	-- storefront surroundings. No new leaf surface: all dressing.
	do
		local stockC = Color3.fromRGB(170, 150, 124)
		box(s, cx + 11.2, 6, cz - 10.8, 0.7, 12, 5.6, stockC,
			Enum.Material.WoodPlanks, 0, { name = "StockPartition", collide = true })
		box(s, cx + 16, 10.8, cz - 10.8, 10.4, 3.6, 0.7, stockC,
			Enum.Material.WoodPlanks, 0, { name = "StockHeader", collide = true })
		sign(s, cx + 16, 10.8, cz - 10.3, 8, 2.2, 180, "STOCK",
			"staff only (you're crew)", Color3.fromRGB(120, 44, 44), C.white)
		-- swinging door ajar into the stockroom
		box(s, cx + 13.4, 4.4, cz - 12.2, 3.6, 8.8, 0.35,
			Color3.fromRGB(150, 84, 56), Enum.Material.Wood, 38,
			{ name = "StockDoor", collide = true })
		for lvl = 0, 2 do -- stock shelves on east wall
			box(s, cx + 20.2, 2 + lvl * 3.1, cz - 8, 1.8, 0.4, 9.5,
				C.woodDark, Enum.Material.Wood, 0, { name = "StockShelf" })
			for i = 0, 3 do
				box(s, cx + 20.2, 3.1 + lvl * 3.1, cz - 11.4 + i * 2.3,
					1.5, 1.9, 1.9, goodsC[(i + lvl) % #goodsC + 1],
					Enum.Material.SmoothPlastic, (i % 2) * 10 - 5,
					{ query = false, name = "StockBox" })
			end
		end
		for i = 0, 2 do -- pallets + stacked cases
			box(s, cx + 15.5, 0.95, cz - 12.3 + i * 0.2, 4.6, 0.5, 3.6,
				C.wood, Enum.Material.WoodPlanks, i * 6,
				{ name = "StockPallet", collide = true })
			box(s, cx + 15.5, 2.5 + i * 0.1, cz - 12.3, 3.9, 2.6, 3,
				Color3.fromRGB(186, 156, 112), Enum.Material.SmoothPlastic, i * 6,
				{ name = "StockCases", collide = true })
			break
		end
		box(s, cx + 18.6, 2.6, cz - 12.4, 3.4, 2.2, 2.8,
			Color3.fromRGB(196, 150, 100), Enum.Material.SmoothPlastic, -8,
			{ name = "StockCases2", collide = true })
		-- pallet jack: forks + handle
		for _, fx in ipairs({ -0.8, 0.8 }) do
			box(s, cx + 14.6 + fx, 0.85, cz - 6.2, 0.55, 0.4, 4.6,
				Color3.fromRGB(220, 150, 40), Enum.Material.Metal, 0,
				{ query = false, name = "PalletJackFork" })
		end
		box(s, cx + 14.6, 3.2, cz - 3.6, 0.4, 4.6, 0.4,
			Color3.fromRGB(60, 62, 68), Enum.Material.Metal, 0,
			{ query = false, name = "PalletJackHandle" })
		-- clipboard + rota by the door
		sign(s, cx + 11.7, 6.8, cz - 8.6, 3.4, 2.6, 90, "ROTA",
			"leaves first, coffee second", C.white, Color3.fromRGB(52, 40, 26))
	end
	do -- surroundings: bench, bike rack, sandwich board, news box
		box(s, cx - 13.5, 1.9, cz + 17.5, 8.6, 0.5, 2.4, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "MartBench", collide = true })
		box(s, cx - 13.5, 3.3, cz + 16.4, 8.6, 2, 0.4, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "MartBenchBack" })
		for i = 0, 3 do
			P(s, Vector3.new(0.32, 3.4, 0.32),
				CFrame.new(cx + 15 + i * 2.6, 1.7, cz + 17.5), C.metal,
				Enum.Material.Metal,
				{ name = "BikeRack", shape = Enum.PartType.Cylinder, collide = true })
		end
		box(s, cx + 18.9, 3.3, cz + 17.5, 10.4, 0.35, 0.35, C.metal,
			Enum.Material.Metal, 0, { name = "BikeRackBar", collide = true })
		sign(s, cx - 6.5, 3.2, cz + 18.6, 4.6, 4.2, 180, "MAPLE LATTE",
			"2-for-1 after leaf jobs", Color3.fromRGB(96, 52, 36), C.white)
		box(s, cx + 7, 2.2, cz + 17.8, 2.6, 4.4, 2, Color3.fromRGB(52, 92, 140),
			Enum.Material.Metal, 0, { name = "NewsBox", collide = true })
		box(s, cx + 7, 3.6, cz + 18.9, 2.1, 1.7, 0.25, C.glass,
			Enum.Material.Glass, 0, { name = "NewsBoxGlass", transp = 0.25, query = false })
	end
	-- roof parapet (retune: flat roof + parapet faces are leaf; roof access
	-- prompt sits on the fascia ladder deck below)
	for _, seg in ipairs({ { cx, cz + 15.2, 47, 0.8 }, { cx, cz - 15.2, 47, 0.8 },
		{ cx - 23.2, cz, 0.8, 31 }, { cx + 23.2, cz, 0.8, 31 } }) do
		box(s, seg[1], 17.1, seg[2], seg[3], 1.8, seg[4], Color3.fromRGB(176, 152, 126),
			Enum.Material.Brick, 0, { name = "RoofParapet", collide = true, shadow = true })
	end
	box(s, cx - 12, 17.6, cz - 6, 7, 2.6, 5, C.metal, Enum.Material.Metal, 0,
		{ name = "RoofHVAC", collide = true, shadow = true })
	box(s, cx + 10, 17.3, cz + 4, 5, 2.0, 4, C.metal, Enum.Material.Metal, 0,
		{ name = "RoofVent", collide = true, shadow = true })
	local spEntry = { pos = Vector3.new(cx + 18 + ox, 2, cz - 17 + oz), on = false }
	table.insert(refillPoints, spEntry)
	P(s, Vector3.new(0.55, 1.8, 0.55), CFrame.new(cx + 18, 2.6, cz - 14.7) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "StoreSpigot", shape = Enum.PartType.Cylinder, collide = true })
	local spWheel = P(s, Vector3.new(1.5, 0.35, 1.5), CFrame.new(cx + 18, 3.7, cz - 14.7) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "StoreSpigotWheel", shape = Enum.PartType.Cylinder, shadow = true })
	addPrompt(promptAnchor(s, cx + 18, 3.2, cz - 15.4, "StoreSpigotPrompt"), "Open / close fuel can", "Fuel can",
		function(player)
			spEntry.on = not spEntry.on
			spWheel.Color = spEntry.on and Color3.fromRGB(60, 190, 90) or C.red
			if toast then toast(player, spEntry.on and "Fuel can open - refill right here." or "Fuel can closed.") end
		end)
	-- ladder to the fascia / roofline strip (east end of the front)
	local ladX, ladZ = cx + 19, cz + 16.4
	for _, lx in ipairs({ -1.1, 1.1 }) do
		box(s, ladX + lx, 6.4, ladZ, 0.35, 13.2, 0.35, C.metal, Enum.Material.Metal, 0,
			{ name = "StoreLadderRail", collide = true })
	end
	for i = 0, 10 do
		box(s, ladX, 1 + i * 1.18, ladZ, 2.5, 0.28, 0.28, C.metal, Enum.Material.Metal, 0, { name = "StoreLadderRung" })
	end
	box(s, ladX, 13.1, ladZ + 1.8, 5.4, 0.45, 4.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "StoreLadderDeck", collide = true, shadow = true })
	addPrompt(promptAnchor(s, ladX, 2.4, ladZ + 1, "StoreLadderPrompt"), "Climb ladder", "Roof ladder",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 15.4, ladZ + 1.8 + oz) end
			if toast then toast(player, "Up by the fascia - roofline leaves are in reach.") end
		end)
	addPrompt(promptAnchor(s, ladX, 14.6, ladZ + 1.8, "StoreLadderDownPrompt"), "Climb down", "Roof ladder",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 3.2, ladZ + 3.4 + oz) end
		end)
	addPrompt(promptAnchor(s, ladX - 2.2, 14.6, ladZ + 1.8, "StoreRoofPrompt"), "Climb onto roof", "Store roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(cx + 16 + ox, 19.6, cz + 10 + oz) end
			if toast then toast(player, "On the store roof - flat-roof and parapet leaves. Ladder deck is back at the front-east corner.") end
		end)
	addPrompt(promptAnchor(s, cx + 16, 18.8, cz + 10, "StoreRoofDownPrompt"), "Climb down to ladder deck", "Store roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 15.4, ladZ + 1.8 + oz) end
		end)
end

-- Mansion estate grounds: backyard pool + terrace + gazebo + hedges,
-- perimeter fence with gate, scaffold, spigot, movable terrace furniture.
-- Mansion center (150,60) faces -Z; garage west. Backyard is z 75..112.
local function buildMansionGrounds()
	local ox, oz = OFF.x, OFF.z
	local m = model(world, "MansionGrounds")
	local fenceC = Color3.fromRGB(52, 56, 64)
	-- perimeter: back z=112, east x=182, west x=108 (front open to street)
	for _, run in ipairs({ { 108, 112, 182, 112 }, { 182, 30, 182, 112 }, { 108, 30, 108, 78 }, { 108, 84, 108, 112 } }) do
		local len = math.sqrt((run[3] - run[1]) ^ 2 + (run[4] - run[2]) ^ 2)
		local segs = math.max(1, math.ceil(len / 12))
		for i = 0, segs - 1 do
			local t = (i + 0.5) / segs
			local mx, mz = run[1] + (run[3] - run[1]) * t, run[2] + (run[4] - run[2]) * t
			local segLen = len / segs
			if math.abs(run[3] - run[1]) > math.abs(run[4] - run[2]) then
				box(m, mx, 3, mz, segLen, 6, 0.4, fenceC, Enum.Material.Metal, 0,
					{ name = "EstateFence", collide = true, shadow = true })
				box(m, mx, 6.3, mz, segLen, 0.4, 0.7, C.trim, Enum.Material.Marble)
			else
				box(m, mx, 3, mz, 0.4, 6, segLen, fenceC, Enum.Material.Metal, 0,
					{ name = "EstateFence", collide = true, shadow = true })
				box(m, mx, 6.3, mz, 0.7, 0.4, segLen, C.trim, Enum.Material.Marble)
			end
		end
	end
	-- estate side gate (west fence gap z 78..84), swings inward
	local gateParts, gateOffsets = {}, {}
	local hingeCF = CFrame.new(108 + ox, 0, 84 + oz)
	for _, board in ipairs({ { 1.6 }, { 3.2 }, { 4.8 } }) do
		local p = box(m, 108, board[1], 81, 0.35, 1.1, 6, fenceC, Enum.Material.Metal, 0,
			{ name = "EstateGate", collide = true, shadow = true })
		table.insert(gateParts, p)
		table.insert(gateOffsets, CFrame.new(0, board[1], -3))
	end
	local gateOpen, gateAngle = false, 0
	addPrompt(promptAnchor(m, 108, 3.4, 81, "EstateGatePrompt"), "Open / close gate", "Estate gate",
		function(player)
			gateOpen = not gateOpen
			local target = gateOpen and math.rad(100) or 0
			local from = gateAngle
			task.spawn(function()
				for i = 1, 10 do
					gateAngle = from + (target - from) * i / 10
					for j, p in ipairs(gateParts) do
						if p.Parent then p.CFrame = hingeCF * CFrame.Angles(0, gateAngle, 0) * gateOffsets[j] end
					end
					task.wait(0.03)
				end
			end)
			if toast then toast(player, gateOpen and "Estate gate open." or "Estate gate closed.") end
		end)
	-- back terrace across the rear facade
	box(m, 150, 0.3, 82, 44, 0.6, 13, Color3.fromRGB(214, 206, 192), Enum.Material.Concrete, 0,
		{ name = "Terrace", collide = true, shadow = true })
	for i = 1, 5 do
		box(m, 150, 0.63, 76.5 + i * 2.2, 44, 0.05, 0.3, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	-- movable terrace set
	local setParts = { promptAnchor(m, 138, 3.6, 82, "TerraceSetPrompt") }
	table.insert(setParts, box(m, 138, 2.0, 82, 7, 0.4, 4, C.white, Enum.Material.Marble, 0,
		{ name = "TerraceTable", collide = true, shadow = true }))
	for _, off in ipairs({ { -3, -1.6 }, { 3, -1.6 }, { -3, 1.6 }, { 3, 1.6 } }) do
		table.insert(setParts, box(m, 138 + off[1], 1.0, 82 + off[2], 0.5, 2.0, 0.5, C.trim, Enum.Material.Marble))
	end
	table.insert(setParts, P(m, Vector3.new(10.5, 3.6, 10.5), CFrame.new(138, 7.6, 82),
		Color3.fromRGB(52, 56, 72), Enum.Material.Fabric, { name = "TerraceUmbrella", mesh = "cone", shadow = true }))
	table.insert(setParts, P(m, Vector3.new(0.3, 5.8, 0.3), CFrame.new(138, 4.6, 82) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "TerracePole", shape = Enum.PartType.Cylinder }))
	makeMovable(m, setParts, Vector3.new(9, 0, 0), "Slide terrace set", "Terrace furniture",
		"Terrace set slid aside - marble stains underneath!")
	-- pool + deck east backyard
	box(m, 162, 0.26, 98, 30, 0.52, 20, Color3.fromRGB(220, 212, 198), Enum.Material.Concrete, 0,
		{ name = "MansionPoolDeck", collide = true, shadow = true })
	box(m, 162, 0.62, 98, 23, 0.5, 13.4, Color3.fromRGB(70, 180, 235), Enum.Material.Glass, 0,
		{ name = "MansionPoolWater", transp = 0.25, collide = true })
	for _, edge in ipairs({ { 0, -7.4, 24.6, 1.1 }, { 0, 7.4, 24.6, 1.1 }, { -12.3, 0, 1.1, 15.9 }, { 12.3, 0, 1.1, 15.9 } }) do
		box(m, 162 + edge[1], 0.8, 98 + edge[2], edge[3], 0.55, edge[4],
			Color3.fromRGB(170, 205, 220), Enum.Material.Concrete, 0, { name = "MansionCoping", collide = true })
	end
	box(m, 162, 3.0, 89.2, 2.4, 0.4, 6, C.white, Enum.Material.SmoothPlastic, 0,
		{ name = "MansionDivingBoard", collide = true, shadow = true })
	box(m, 162, 1.5, 86.6, 3, 3, 1.8, C.concrete, Enum.Material.Concrete, 0,
		{ name = "MansionDivingBase", collide = true })
	for i = 0, 3 do
		local chX = 152 + i * 7
		box(m, chX, 1.0, 107.6, 2.6, 0.35, 6, C.white, Enum.Material.Fabric, 0,
			{ name = "MansionLounge", collide = true, shadow = true })
		box(m, chX, 2.0, 110.2, 2.6, 2.4, 0.35, Color3.fromRGB(52, 56, 72), Enum.Material.Fabric, 0,
			{ name = "MansionLoungeBack" })
	end
	-- gazebo west backyard
	local gzX, gzZ = 122, 98
	P(m, Vector3.new(0.6, 15, 15), CFrame.new(gzX, 0.3, gzZ) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "GazeboFloor", shape = Enum.PartType.Cylinder, collide = true })
	for i = 0, 5 do
		local ang = i / 6 * math.pi * 2
		P(m, Vector3.new(0.55, 9.5, 0.55),
			CFrame.new(gzX + math.cos(ang) * 6.4, 5.3, gzZ + math.sin(ang) * 6.4) * CFrame.Angles(0, 0, math.rad(90)),
			C.trim, Enum.Material.Marble, { name = "GazeboPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	P(m, Vector3.new(17, 6, 17), CFrame.new(gzX, 13.2, gzZ), Color3.fromRGB(52, 56, 72), Enum.Material.Slate,
		{ name = "GazeboRoof", mesh = "cone", shadow = true })
	P(m, Vector3.new(1.4, 1.4, 1.4), CFrame.new(gzX, 16.8, gzZ), C.yellow, Enum.Material.Metal,
		{ name = "GazeboFinial", shape = Enum.PartType.Ball })
	box(m, gzX, 1.6, gzZ, 6, 0.4, 2, C.wood, Enum.Material.WoodPlanks, 0, { name = "GazeboBench", collide = true })
	-- formal hedges + topiary + garden path
	for _, hx in ipairs({ 118, 132, 146, 160, 174 }) do
		makeBush(m, hx, 108.5, 1.25, true)
	end
	for _, tp in ipairs({ { 116, 88 }, { 178, 88 }, { 116, 70 }, { 178, 70 } }) do
		P(m, Vector3.new(3.4, 6.5, 3.4), CFrame.new(tp[1], 4.6, tp[2]), C.leafDark, Enum.Material.Grass,
			{ name = "Topiary", mesh = "cone", shadow = true })
		P(m, Vector3.new(1.6, 2.2, 1.6), CFrame.new(tp[1], 1.1, tp[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(170, 90, 60), Enum.Material.Brick, { name = "TopiaryPot", shape = Enum.PartType.Cylinder, collide = true })
	end
	box(m, 122, 0.2, 90, 5, 0.4, 22, C.concrete, Enum.Material.Concrete, 0,
		{ name = "GardenPath", collide = true })
	box(m, 145, 0.2, 90, 42, 0.4, 5, C.concrete, Enum.Material.Concrete, 0,
		{ name = "GardenPath2", collide = true })
	-- side paths along both walls
	box(m, 175.5, 0.18, 60, 6, 0.36, 62, C.concrete, Enum.Material.Concrete, 0,
		{ name = "EastSidePath", collide = true })
	box(m, 110.5, 0.18, 60, 5, 0.36, 62, C.concrete, Enum.Material.Concrete, 0,
		{ name = "WestSidePath", collide = true })
	-- scaffold on the east wall for the roofline strip
	local scX, scZ = 174.5, 52
	for _, off in ipairs({ { -2.2, -6 }, { 2.2, -6 }, { -2.2, 6 }, { 2.2, 6 } }) do
		P(m, Vector3.new(0.45, 14.4, 0.45), CFrame.new(scX + off[1], 7.2, scZ + off[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 190, 60), Enum.Material.Metal,
			{ name = "EstateScaffoldPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	box(m, scX, 14.35, scZ, 5.6, 0.45, 14, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "EstateScaffoldDeck", collide = true, shadow = true })
	box(m, scX + 2.7, 16.2, scZ, 0.25, 0.3, 14, Color3.fromRGB(240, 190, 60), Enum.Material.Metal, 0,
		{ name = "EstateScaffoldRail", collide = true })
	local ladZ = 61.5
	for _, lx in ipairs({ -1.1, 1.1 }) do
		box(m, scX + lx, 7.2, ladZ, 0.35, 14.8, 0.35, C.metal, Enum.Material.Metal, 0,
			{ name = "EstateLadderRail", collide = true })
	end
	for i = 0, 11 do
		box(m, scX, 1 + i * 1.18, ladZ, 2.5, 0.28, 0.28, C.metal, Enum.Material.Metal, 0, { name = "EstateLadderRung" })
	end
	addPrompt(promptAnchor(m, scX, 2.4, ladZ + 1, "EstateLadderPrompt"), "Climb ladder", "Estate scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(scX + ox, 16.6, 56 + oz) end
			if toast then toast(player, "Up on the estate scaffold - roof leaves are in reach.") end
		end)
	addPrompt(promptAnchor(m, scX, 16.4, 56, "EstateLadderDownPrompt"), "Climb down", "Estate scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(scX + ox, 3.2, ladZ + 3.4 + oz) end
		end)
	-- roof access (retune: mansion roof slopes + garage roof are leaf)
	addPrompt(promptAnchor(m, scX, 16.4, 49, "EstateRoofPrompt"), "Climb onto roof", "Mansion roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(164 + ox, 32.6, 60 + oz) end
			if toast then toast(player, "On the mansion roof - both slopes, and the garage roof below the west edge.") end
		end)
	addPrompt(promptAnchor(m, 164, 31.8, 60, "EstateRoofDownPrompt"), "Climb down to scaffold", "Mansion roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(scX + ox, 16.6, 56 + oz) end
		end)
	-- spigot on the back wall
	local spEntry = { pos = Vector3.new(162 + ox, 2, 78 + oz), on = false }
	table.insert(refillPoints, spEntry)
	P(m, Vector3.new(0.55, 1.8, 0.55), CFrame.new(162, 2.6, 75.7) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "EstateSpigot", shape = Enum.PartType.Cylinder, collide = true })
	local spWheel = P(m, Vector3.new(1.5, 0.35, 1.5), CFrame.new(162, 3.7, 75.7) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "EstateSpigotWheel", shape = Enum.PartType.Cylinder, shadow = true })
	addPrompt(promptAnchor(m, 162, 3.2, 76.4, "EstateSpigotPrompt"), "Open / close fuel can", "Fuel can",
		function(player)
			spEntry.on = not spEntry.on
			spWheel.Color = spEntry.on and Color3.fromRGB(60, 190, 90) or C.red
			if toast then toast(player, spEntry.on and "Fuel can open - refill right here." or "Fuel can closed.") end
		end)
	-- front motor court slab around the fountain
	box(m, 151, 0.14, 29, 40, 0.28, 17, Color3.fromRGB(190, 186, 180), Enum.Material.Concrete, 0,
		{ name = "MotorCourt", collide = true })
end

-- Sunny Acres Farm template (x 250..360, z 30..150): big red barn + silo,
-- farmhouse, tractor, pens, crop rows, hay bales, windmill.
local function buildFarm()
	local ox, oz = OFF.x, OFF.z
	local f = model(world, "SunnyAcresFarm")
	local barnRed = Color3.fromRGB(168, 44, 38)
	local barnDark = Color3.fromRGB(140, 36, 32)
	-- farmyard concrete pad in front of the barn + gravel yard
	box(f, 302, 0.16, 92, 52, 0.32, 30, C.concrete, Enum.Material.Concrete, 0,
		{ name = "BarnPad", collide = true })
	box(f, 300, 0.1, 66, 70, 0.2, 26, Color3.fromRGB(186, 168, 140), Enum.Material.Ground, 0,
		{ name = "FarmYard", collide = true })
	-- BARN center (302,122), front faces -Z (toward yard), 38 wide, 30 deep, 17 walls
	local bx, bz = 302, 122
	box(f, bx, 0.6, bz, 39, 1.2, 31, C.concreteDark, Enum.Material.Concrete, 0,
		{ name = "BarnFoundation", collide = true })
	box(f, bx, 9.5, bz, 38, 17, 30, barnRed, Enum.Material.WoodPlanks, 0,
		{ name = "BarnWalls", collide = true, shadow = true })
	for x = bx - 17, bx + 17, 3.4 do -- vertical board lines front
		box(f, x, 9.5, bz - 15.06, 0.22, 17, 0.1, barnDark, Enum.Material.Wood, 0, { query = false })
	end
	for _, sx in ipairs({ -1, 1 }) do
		for z = bz - 12, bz + 12, 4 do
			box(f, bx + sx * 19.06, 9.5, z, 0.1, 17, 0.22, barnDark, Enum.Material.Wood, 0, { query = false })
		end
		-- side windows with white frames
		for _, wz in ipairs({ bz - 8, bz + 2, bz + 10 }) do
			box(f, bx + sx * 19.1, 11, wz, 0.3, 4.4, 3.6, C.trim, Enum.Material.Wood, 0, { name = "BarnWindowFrame" })
			box(f, bx + sx * 19.2, 11, wz, 0.25, 3.8, 3.0, C.glass, Enum.Material.Glass, 0,
				{ name = "BarnWindow", transp = 0.3 })
		end
	end
	-- gambrel-ish roof: steep lower slabs + shallow upper slabs + ridge
	local roofC = Color3.fromRGB(96, 92, 100)
	for _, s in ipairs({ -1, 1 }) do
		local lower = box(f, bx, 21.5, bz + s * 13.4, 41, 0.6, 10.5, roofC, Enum.Material.Slate, 0,
			{ name = "BarnRoofLower", collide = true, shadow = true })
		lower.CFrame = CFrame.new(bx + ox, 21.5, bz + s * 13.4 + oz) * CFrame.Angles(math.rad(s * 52), 0, 0)
		local upper = box(f, bx, 26.6, bz + s * 6.2, 41, 0.6, 14.5, roofC, Enum.Material.Slate, 0,
			{ name = "BarnRoofUpper", collide = true, shadow = true })
		upper.CFrame = CFrame.new(bx + ox, 26.6, bz + s * 6.2 + oz) * CFrame.Angles(math.rad(s * 24), 0, 0)
		-- stepped gambrel gable ends
		for _, sx in ipairs({ -1, 1 }) do
			box(f, bx + sx * 18.6, 20.5, bz, 0.7, 5, 24, barnRed, Enum.Material.WoodPlanks, 0,
				{ name = "BarnGable", collide = true })
			box(f, bx + sx * 18.6, 24.8, bz, 0.7, 4.4, 15, barnRed, Enum.Material.WoodPlanks, 0,
				{ name = "BarnGable2", collide = true })
		end
	end
	box(f, bx, 29.6, bz, 41.5, 0.7, 2.2, Color3.fromRGB(70, 66, 74), Enum.Material.Slate, 0,
		{ name = "BarnRidge", shadow = true })
	-- cupola + weathervane
	box(f, bx, 31.4, bz, 4.4, 3.2, 4.4, C.trim, Enum.Material.Wood, 0, { name = "Cupola", collide = true, shadow = true })
	P(f, Vector3.new(6.4, 3.4, 6.4), CFrame.new(bx, 34.6, bz), roofC, Enum.Material.Slate,
		{ name = "CupolaRoof", mesh = "cone", shadow = true })
	P(f, Vector3.new(0.22, 3.6, 0.22), CFrame.new(bx, 37.6, bz) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "VanePole", shape = Enum.PartType.Cylinder })
	box(f, bx + 1.1, 38.8, bz, 2.6, 0.9, 0.16, C.black, Enum.Material.Metal, 0, { name = "VaneArrow" })
	-- big sliding doors with white X braces (front)
	for _, sx in ipairs({ -1, 1 }) do
		local dx = bx + sx * 6.2
		box(f, dx, 7, bz - 15.25, 11.6, 13.4, 0.5, barnDark, Enum.Material.WoodPlanks, 0,
			{ name = "BarnDoor", collide = true, shadow = true })
		box(f, dx, 13.2, bz - 15.6, 11.6, 0.9, 0.25, C.trim, Enum.Material.Wood, 0, { query = false })
		box(f, dx, 0.9, bz - 15.6, 11.6, 0.9, 0.25, C.trim, Enum.Material.Wood, 0, { query = false })
		for _, ang in ipairs({ 48, -48 }) do
			local bracePart = box(f, dx, 7, bz - 15.6, 15.5, 0.9, 0.22, C.trim, Enum.Material.Wood, 0, { query = false })
			bracePart.CFrame = CFrame.new(dx + ox, 7, bz - 15.6 + oz) * CFrame.Angles(0, 0, math.rad(ang))
		end
	end
	box(f, bx, 14.6, bz - 15.4, 26, 0.7, 0.7, C.metal, Enum.Material.Metal, 0, { name = "DoorRail" })
	-- hay loft door + pulley beam above
	box(f, bx, 20.5, bz - 15.25, 6.4, 6.4, 0.45, barnDark, Enum.Material.WoodPlanks, 0,
		{ name = "LoftDoor", collide = true })
	box(f, bx, 20.5, bz - 15.55, 7.2, 0.7, 0.2, C.trim, Enum.Material.Wood, 0, { query = false })
	box(f, bx, 24.6, bz - 17.2, 0.7, 0.7, 4.4, C.woodDark, Enum.Material.Wood, 0, { name = "PulleyBeam", shadow = true })
	P(f, Vector3.new(0.16, 4.6, 0.16), CFrame.new(bx, 22.2, bz - 19) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.SmoothPlastic, { name = "PulleyRope", shape = Enum.PartType.Cylinder, query = false })
	sign(f, bx, 16.8, bz - 15.7, 24, 3.4, 0, "SUNNY ACRES", nil, C.trim, barnRed)
	-- SILO east of barn
	local sx2, sz2 = 332, 124
	P(f, Vector3.new(11, 30, 11), CFrame.new(sx2, 15, sz2) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(196, 200, 206), Enum.Material.Metal,
		{ name = "Silo", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for i = 1, 5 do
		P(f, Vector3.new(11.35, 0.7, 11.35), CFrame.new(sx2, i * 5.4, sz2) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(160, 166, 174), Enum.Material.Metal, { name = "SiloBand", shape = Enum.PartType.Cylinder, query = false })
	end
	P(f, Vector3.new(12.4, 7, 12.4), CFrame.new(sx2, 33.4, sz2), Color3.fromRGB(150, 60, 52), Enum.Material.Metal,
		{ name = "SiloDome", mesh = "cone", shadow = true })
	box(f, sx2, 15, sz2 - 5.9, 2.6, 26, 0.5, Color3.fromRGB(170, 176, 184), Enum.Material.Metal, 0,
		{ name = "SiloChute", collide = true })
	-- FARMHOUSE west (makeHouse, porch, no garage)
	makeHouse(f, 262, 118, 180, { name = "Farmhouse", w = 26, d = 22, h = 12, garage = false, porch = true,
		wall = Color3.fromRGB(244, 240, 230), roof = Color3.fromRGB(120, 52, 44), style = "siding",
		door = Color3.fromRGB(168, 44, 38), shutter = Color3.fromRGB(168, 44, 38), walkLen = 20 })
	box(f, 262, 0.18, 96, 10, 0.36, 26, C.concrete, Enum.Material.Concrete, 0,
		{ name = "FarmhouseDrive", collide = true })
	-- TRACTOR on the barn pad (detailed part model, faces -Z)
	local tr = model(f, "Tractor")
	local tb = CFrame.new(286, 0, 92) * CFrame.Angles(0, math.rad(24), 0)
	local tractorGreen = Color3.fromRGB(52, 140, 66)
	LP(tr, tb, 0, 3.4, -2.6, 4.6, 3.2, 7.5, tractorGreen, Enum.Material.Metal, 0, 0, 0,
		{ name = "TractorHood", collide = true, shadow = true })
	LP(tr, tb, 0, 3.2, -6.6, 4.2, 3.6, 0.7, C.black, Enum.Material.Metal, 0, 0, 0, { name = "TractorGrille" })
	LP(tr, tb, -1.5, 4.4, -7.0, 1.1, 1.1, 0.4, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, 0, 0, 0, { name = "TractorLight" })
	LP(tr, tb, 1.5, 4.4, -7.0, 1.1, 1.1, 0.4, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, 0, 0, 0, { name = "TractorLight" })
	LP(tr, tb, 0, 6.2, 2.8, 5.2, 5.6, 5.6, C.glass, Enum.Material.Glass, 0, 0, 0,
		{ name = "TractorCab", transp = 0.35, collide = true, shadow = true })
	LP(tr, tb, 0, 9.3, 2.8, 5.8, 0.6, 6.2, tractorGreen, Enum.Material.Metal, 0, 0, 0,
		{ name = "TractorCabRoof", shadow = true })
	for _, px in ipairs({ -2.5, 2.5 }) do
		for _, pz in ipairs({ 0.2, 5.4 }) do
			LP(tr, tb, px, 6.2, pz, 0.45, 5.6, 0.45, tractorGreen, Enum.Material.Metal, 0, 0, 0, { name = "CabPost" })
		end
	end
	LP(tr, tb, 0, 4.6, 2.8, 2.2, 1.4, 2.0, C.black, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "TractorSeat" })
	P(tr, Vector3.new(0.55, 6.4, 0.55), tb * CFrame.new(1.7, 8.2, -4.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "ExhaustStack", shape = Enum.PartType.Cylinder, shadow = true })
	P(tr, Vector3.new(0.9, 1.2, 0.9), tb * CFrame.new(1.7, 11.8, -4.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "Muffler", shape = Enum.PartType.Cylinder })
	for _, wx in ipairs({ -3.1, 3.1 }) do -- big rear wheels + fenders
		LP(tr, tb, wx, 3.4, 3.4, 1.7, 6.8, 6.8, C.black, Enum.Material.Rubber, 0, 0, 0,
			{ name = "RearWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		LP(tr, tb, wx * 1.02, 3.4, 3.4, 1.8, 3.4, 3.4, Color3.fromRGB(250, 200, 40), Enum.Material.Metal, 0, 0, 0,
			{ name = "RearHub", shape = Enum.PartType.Cylinder, query = false })
		LP(tr, tb, wx, 7.3, 3.4, 2.0, 0.5, 7.4, tractorGreen, Enum.Material.Metal, 0, 0, 0,
			{ name = "RearFender", shadow = true })
	end
	for _, wx in ipairs({ -2.4, 2.4 }) do -- small front wheels
		LP(tr, tb, wx, 1.9, -5.4, 1.2, 3.8, 3.8, C.black, Enum.Material.Rubber, 0, 0, 0,
			{ name = "FrontWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		LP(tr, tb, wx * 1.03, 1.9, -5.4, 1.3, 1.9, 1.9, Color3.fromRGB(250, 200, 40), Enum.Material.Metal, 0, 0, 0,
			{ name = "FrontHub", shape = Enum.PartType.Cylinder, query = false })
	end
	LP(tr, tb, 0, 2.2, 7.2, 3.4, 0.6, 2.6, C.metal, Enum.Material.Metal, 0, 0, 0, { name = "Hitch" })
	-- pens: pig pen west with dry, chicken coop + run east
	railFence(f, 252, 78, 276, 78, C.wood)
	railFence(f, 252, 78, 252, 100, C.wood)
	railFence(f, 252, 100, 276, 100, C.wood)
	railFence(f, 276, 86, 276, 100, C.wood)
	box(f, 264, 0.22, 89, 20, 0.44, 18, Color3.fromRGB(110, 84, 58), Enum.Material.Ground, 0,
		{ name = "PigPenMud", collide = true })
	P(f, Vector3.new(9, 0.5, 7), CFrame.new(260, 0.5, 92) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(84, 62, 42), Enum.Material.Ground, { name = "MudWallows", shape = Enum.PartType.Cylinder, query = false })
	box(f, 270, 2.2, 96, 7, 4.4, 6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "PigShelter", collide = true, shadow = true })
	box(f, 270, 4.8, 96, 8, 0.5, 7, roofC, Enum.Material.Slate, 0, { name = "PigShelterRoof", shadow = true })
	box(f, 339, 0.14, 84, 24, 0.28, 22, Color3.fromRGB(186, 168, 140), Enum.Material.Ground, 0,
		{ name = "ChickenRunPad", collide = true })
	railFence(f, 326, 72, 352, 72, C.metal)
	railFence(f, 352, 72, 352, 96, C.metal)
	railFence(f, 326, 96, 352, 96, C.metal)
	railFence(f, 326, 72, 326, 84, C.metal)
	box(f, 344, 3.2, 88, 9, 6.4, 8, Color3.fromRGB(220, 200, 170), Enum.Material.WoodPlanks, 0,
		{ name = "ChickenCoop", collide = true, shadow = true })
	box(f, 344, 7.0, 88, 10.4, 0.6, 9.4, barnRed, Enum.Material.Slate, 0,
		{ name = "CoopRoof", shadow = true }).CFrame = CFrame.new(344 + ox, 7.0, 88 + oz) * CFrame.Angles(0, 0, math.rad(10))
	box(f, 344, 2.4, 83.8, 3.4, 4.8, 0.3, C.woodDark, Enum.Material.Wood, 0, { name = "CoopDoor", collide = true })
	box(f, 339, 1.2, 82, 3.4, 0.35, 5.4, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "CoopRamp", collide = true }).CFrame = CFrame.new(339 + ox, 1.2, 82 + oz) * CFrame.Angles(math.rad(-22), 0, 0)
	-- crop rows east field
	for i = 0, 7 do
		local rowX = 330 + i * 4.2
		box(f, rowX, 0.35, 52, 2.6, 0.7, 34, Color3.fromRGB(96, 70, 48), Enum.Material.Ground, 0,
			{ name = "CropRowSoil", collide = true })
		for j = 0, 3 do
			P(f, Vector3.new(2.2, 2.6, 2.2), CFrame.new(rowX, 1.9, 40 + j * 8),
				j % 2 == 0 and C.leaf or Color3.fromRGB(120, 190, 80), Enum.Material.Grass,
				{ name = "CropPlant", mesh = "cone", query = false })
		end
	end
	-- hay bales (one stack movable - leaf underneath)
	local baleParts = { promptAnchor(f, 314, 6.4, 86, "HayPrompt") }
	for _, bp in ipairs({ { 311.5, 2.2, 86 }, { 316.5, 2.2, 86 }, { 314, 6.0, 86 } }) do
		table.insert(baleParts, P(f, Vector3.new(4.4, 4.4, 4.4),
			CFrame.new(bp[1], bp[2], bp[3]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(232, 196, 110), Enum.Material.Fabric,
			{ name = "HayBale", shape = Enum.PartType.Cylinder, collide = true, shadow = true }))
	end
	makeMovable(f, baleParts, Vector3.new(0, 0, -9), "Roll hay bales aside", "Hay bales",
		"Bales rolled aside - matted leaf underneath.")
	for _, bp in ipairs({ { 258, 58 }, { 268, 52 }, { 344, 112 } }) do
		P(f, Vector3.new(4.4, 4.4, 4.4), CFrame.new(bp[1], 2.2, bp[2]) * CFrame.Angles(math.rad(90), 0, 0),
			Color3.fromRGB(232, 196, 110), Enum.Material.Fabric,
			{ name = "HayBale", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	-- windmill west field
	local wmX, wmZ = 256, 44
	for _, off in ipairs({ { -3.4, -3.4 }, { 3.4, -3.4 }, { -3.4, 3.4 }, { 3.4, 3.4 } }) do
		local leg = P(f, Vector3.new(0.45, 27, 0.45), CFrame.new(wmX + off[1] * 0.55, 13, wmZ + off[2] * 0.55),
			C.metal, Enum.Material.Metal, { name = "WindmillLeg", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		leg.CFrame = CFrame.new(wmX + off[1] * 0.55 + ox, 13, wmZ + off[2] * 0.55 + oz)
			* CFrame.Angles(math.rad(off[2] * 2.2), 0, math.rad(-off[1] * 2.2))
	end
	for _, ry in ipairs({ 7, 14, 21 }) do
		box(f, wmX, ry, wmZ, 7.6 - ry * 0.16, 0.35, 7.6 - ry * 0.16, C.metal, Enum.Material.Metal, 0,
			{ name = "WindmillBrace", query = false })
	end
	local rotorCF = CFrame.new(wmX + ox, 28.5, wmZ - 2.2 + oz)
	for i = 0, 9 do
		local ang = i / 10 * math.pi * 2
		local blade = box(f, wmX, 28.5, wmZ - 2.2, 1.5, 6.4, 0.18, Color3.fromRGB(210, 216, 222),
			Enum.Material.Metal, 0, { name = "WindmillBlade", shadow = true })
		blade.CFrame = rotorCF * CFrame.Angles(0, 0, ang) * CFrame.new(0, 3.6, 0)
	end
	P(f, Vector3.new(1.6, 1.6, 1.6), CFrame.new(wmX, 28.5, wmZ - 2.2), C.red, Enum.Material.Metal,
		{ name = "WindmillHub", shape = Enum.PartType.Ball })
	box(f, wmX, 28.5, wmZ + 4.6, 0.3, 3.4, 5.4, barnRed, Enum.Material.Metal, 0,
		{ name = "WindmillTail", shadow = true })
	-- farm gate on the leaf road + perimeter rail fence chunks
	railFence(f, 246, 62, 292, 62, C.wood)
	railFence(f, 308, 62, 362, 62, C.wood)
	railFence(f, 246, 62, 246, 150, C.wood)
	railFence(f, 246, 150, 362, 150, C.wood)
	railFence(f, 362, 62, 362, 150, C.wood)
	local gateParts, gateOffsets = {}, {}
	local hingeCF = CFrame.new(292 + ox, 0, 62 + oz)
	for _, board in ipairs({ { 1.4 }, { 2.8 }, { 4.2 } }) do
		local p = box(f, 296, board[1], 62, 8, 0.55, 0.3, C.wood, Enum.Material.Wood, 0,
			{ name = "FarmGate", collide = true, shadow = true })
		table.insert(gateParts, p)
		table.insert(gateOffsets, CFrame.new(4, board[1], 0))
	end
	local gateOpen, gateAngle = false, 0
	addPrompt(promptAnchor(f, 300, 3.2, 62, "FarmGatePrompt"), "Open / close gate", "Farm gate",
		function(player)
			gateOpen = not gateOpen
			local target = gateOpen and math.rad(-96) or 0
			local from = gateAngle
			task.spawn(function()
				for i = 1, 10 do
					gateAngle = from + (target - from) * i / 10
					for j, p in ipairs(gateParts) do
						if p.Parent then p.CFrame = hingeCF * CFrame.Angles(0, gateAngle, 0) * gateOffsets[j] end
					end
					task.wait(0.03)
				end
			end)
			if toast then toast(player, gateOpen and "Farm gate open." or "Farm gate closed.") end
		end)
	-- ladder up the barn front to the loft / roofline strip
	local ladX, ladZ = 318, 105.4
	for _, lx in ipairs({ -1.1, 1.1 }) do
		box(f, ladX + lx, 8.6, ladZ, 0.35, 17.6, 0.35, C.metal, Enum.Material.Metal, 0,
			{ name = "BarnLadderRail", collide = true })
	end
	for i = 0, 13 do
		box(f, ladX, 1 + i * 1.18, ladZ, 2.5, 0.28, 0.28, C.metal, Enum.Material.Metal, 0, { name = "BarnLadderRung" })
	end
	box(f, ladX, 17.6, ladZ - 1.6, 5.6, 0.45, 4.8, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "BarnLadderDeck", collide = true, shadow = true })
	addPrompt(promptAnchor(f, ladX, 2.4, ladZ - 1, "BarnLadderPrompt"), "Climb ladder", "Barn loft scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 19.8, ladZ - 1.6 + oz) end
			if toast then toast(player, "Up by the loft - roof leaves are in reach.") end
		end)
	addPrompt(promptAnchor(f, ladX, 19.6, ladZ - 1.6, "BarnLadderDownPrompt"), "Climb down", "Barn loft scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 3.2, ladZ - 3.6 + oz) end
		end)
	-- barn roof access (retune: gambrel slopes are leaf; ridge is walkable,
	-- slopes are sprayed from the ridge / ladder deck / ground with hose2+)
	addPrompt(promptAnchor(f, ladX - 2.2, 19.6, ladZ - 1.6, "BarnRoofPrompt"), "Climb onto barn roof", "Barn roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(314 + ox, 32.6, 122 + oz) end
			if toast then toast(player, "On the barn ridge - blow leaves off both gambrel slopes from up here.") end
		end)
	addPrompt(promptAnchor(f, 314, 31.8, 122, "BarnRoofDownPrompt"), "Climb down to loft scaffold", "Barn roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 19.8, ladZ - 1.6 + oz) end
		end)
	-- spigot on the barn front + hydrant refill in the yard
	local spEntry = { pos = Vector3.new(286 + ox, 2, 103 + oz), on = false }
	table.insert(refillPoints, spEntry)
	P(f, Vector3.new(0.55, 1.8, 0.55), CFrame.new(286, 2.6, 106.3) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "BarnSpigot", shape = Enum.PartType.Cylinder, collide = true })
	local spWheel = P(f, Vector3.new(1.5, 0.35, 1.5), CFrame.new(286, 3.7, 106.3) * CFrame.Angles(0, 0, math.rad(90)),
		C.red, Enum.Material.Metal, { name = "BarnSpigotWheel", shape = Enum.PartType.Cylinder, shadow = true })
	addPrompt(promptAnchor(f, 286, 3.2, 105.6, "BarnSpigotPrompt"), "Turn spigot on / off", "Barn spigot",
		function(player)
			spEntry.on = not spEntry.on
			spWheel.Color = spEntry.on and Color3.fromRGB(60, 190, 90) or C.red
			if toast then toast(player, spEntry.on and "Fuel can open - refill right here." or "Fuel can closed.") end
		end)
	makeHydrant(f, 306, 66)
	table.insert(refillPoints, { pos = Vector3.new(306 + ox, 2, 66 + oz), on = true })
	-- water trough + barrels + crates dressing
	box(f, 320, 1.1, 98, 8, 2.2, 3.2, C.metal, Enum.Material.Metal, 0,
		{ name = "Trough", collide = true, shadow = true })
	box(f, 320, 2.25, 98, 7.4, 0.25, 2.6, Color3.fromRGB(96, 150, 186), Enum.Material.Glass, 0,
		{ name = "TroughWater", transp = 0.3 })
	for i, bp in ipairs({ { 278, 104 }, { 280.6, 104 }, { 279.3, 101.6 } }) do
		P(f, Vector3.new(2.2, 3.4, 2.2), CFrame.new(bp[1], 1.7, bp[2]) * CFrame.Angles(0, 0, math.rad(90)),
			i == 2 and barnRed or Color3.fromRGB(70, 90, 140), Enum.Material.Metal,
			{ name = "Barrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	makeMailbox(f, 292, 56, 0)
end

-- Cheap deco storefront (polished slice dressing, ~20 parts).
local function decoStorefront(parent, cx, cz, face, name, sub, wallC, signC)
	local s = model(parent, "DecoStore")
	box(s, cx, 7, cz, 36, 14, 26, wallC, Enum.Material.Brick, 0,
		{ name = "DecoWalls", collide = true, shadow = true })
	-- brick courses on the front face
	for y = 2.6, 13, 3.4 do -- trimmed: paid for street dressing
		box(s, cx, y, cz + face * 13.06, 36, 0.13, 0.1,
			Color3.new(wallC.R * 0.84, wallC.G * 0.84, wallC.B * 0.84),
			Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(s, cx, 14.6, cz, 38, 1.2, 28, Color3.fromRGB(70, 74, 84), Enum.Material.Slate, 0,
		{ name = "DecoRoof", collide = true, shadow = true })
	box(s, cx, 15.45, cz + face * 13.6, 38, 0.7, 0.8, C.trim, Enum.Material.SmoothPlastic, 0,
		{ name = "ParapetCap", shadow = true })
	box(s, cx, 13.55, cz + face * 13.35, 37, 0.55, 0.7, C.trim, Enum.Material.SmoothPlastic, 0,
		{ name = "Cornice", shadow = true })
	box(s, cx, 12.2, cz + face * 13.4, 36, 2.4, 1.0, signC, Enum.Material.SmoothPlastic, 0, { name = "DecoFascia" })
	sign(s, cx, 12.2, cz + face * 14.15, 28, 3.2, face > 0 and 180 or 0, name, sub, signC, C.white)
	-- upper window row with sills (second storey reads as a real building)
	for i = -2, 2 do
		box(s, cx + i * 6.8, 10.6, cz + face * 13.15, 3.4, 3.6, 0.35, C.trim, Enum.Material.SmoothPlastic, 0, { name = "UpperFrame" })
		box(s, cx + i * 6.8, 10.6, cz + face * 13.3, 2.8, 3.0, 0.2, C.glass, Enum.Material.Glass, 0,
			{ name = "UpperGlass", transp = 0.18, refl = 0.4 })
		box(s, cx + i * 6.8, 8.65, cz + face * 13.35, 3.9, 0.32, 0.65, C.trim, Enum.Material.SmoothPlastic, 0, { name = "UpperSill" })
	end
	for i = -1, 1 do
		box(s, cx + i * 11, 4.6, cz + face * 13.2, 9, 7.4, 0.4, C.glass, Enum.Material.Glass, 0,
			{ name = "DecoGlass", transp = 0.2, refl = 0.4, collide = true })
		for m = -1, 1 do -- mullions
			box(s, cx + i * 11 + m * 3, 4.6, cz + face * 13.45, 0.32, 7.4, 0.18,
				Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0, { query = false })
		end
		box(s, cx + i * 11, 6.9, cz + face * 13.45, 9, 0.32, 0.18,
			Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0, { name = "Transom", query = false })
		box(s, cx + i * 11, 0.85, cz + face * 13.35, 9.4, 1.1, 0.5,
			Color3.fromRGB(90, 92, 96), Enum.Material.Concrete, 0, { name = "KickStrip" })
	end
	box(s, cx, 4.4, cz + face * 13.3, 4, 8.8, 0.4, C.woodDark, Enum.Material.Wood, 0,
		{ name = "DecoDoor", collide = true })
	box(s, cx, 7.6, cz + face * 13.55, 3.2, 2.2, 0.16, C.glass, Enum.Material.Glass, 0, { transp = 0.2, refl = 0.4 })
	-- sloped striped awning with wedge end caps
	for i = 0, 5 do
		P(s, Vector3.new(6, 0.28, 5.2),
			CFrame.new(cx - 15 + i * 6, 9.35, cz + face * 15.3) * CFrame.Angles(math.rad(face * 24), 0, 0),
			i % 2 == 0 and signC or C.white, Enum.Material.Fabric,
			{ name = "DecoAwning", shadow = true })
	end
	for _, sx in ipairs({ -1, 1 }) do
		P(s, Vector3.new(0.35, 2.6, 5.2),
			CFrame.new(cx + sx * 18.1, 9.0, cz + face * 15.3) * CFrame.Angles(0, face > 0 and math.rad(180) or 0, 0),
			signC, Enum.Material.Fabric, { name = "AwningCap", wedge = true, query = false })
	end
	parkingPad(s, cx, cz + face * 27, 34, 14)
	makeBush(s, cx - 16, cz + face * 15, 0.9, true)
	makeBush(s, cx + 16, cz + face * 15, 0.9, true)
	-- wave-2 street dressing: each shop reads from the sidewalk.
	-- Props hug the frontage, clear of the parking pad centre.
	local fz = cz + face * 16.5
	local function crate(x, z, col, nm)
		box(s, x, 1.5, z, 3.4, 3, 3.4, C.wood, Enum.Material.WoodPlanks, 8,
			{ name = nm or "ShopCrate", collide = true, shadow = true })
		P(s, Vector3.new(2.7, 1.5, 2.7), CFrame.new(x, 3.6, z), col,
			Enum.Material.SmoothPlastic,
			{ name = "ShopGoods", shape = Enum.PartType.Ball, query = false })
	end
	if name == "BAKERY" then
		crate(cx - 12, fz, Color3.fromRGB(232, 196, 140), "BreadCrate")
		crate(cx + 12, fz, Color3.fromRGB(214, 164, 104), "BreadCrate")
		sign(s, cx + 7, 3.4, fz + face * 2, 5.4, 3.4, face > 0 and 180 or 0,
			"FRESH", "sourdough today", signC, C.white)
	elseif name == "HARDWARE" then
		for i = 0, 3 do -- tool rack: handles + heads
			box(s, cx - 13 + i * 2.2, 3.6, fz, 0.34, 7.2, 0.34,
				C.woodDark, Enum.Material.Wood, 0, { query = false, name = "ToolHandle" })
			box(s, cx - 13 + i * 2.2, 7.4, fz, 1.5, 0.9, 0.4,
				C.metal, Enum.Material.Metal, 0, { query = false, name = "ToolHead" })
		end
		crate(cx + 12, fz, Color3.fromRGB(120, 130, 140), "PartsCrate")
	elseif name == "FLORIST" then
		for i = 0, 3 do -- flower buckets
			local bx = cx - 12 + i * 3.6
			P(s, Vector3.new(1.9, 2.6, 1.9), CFrame.new(bx, 1.3, fz),
				C.metal, Enum.Material.Metal,
				{ name = "FlowerBucket", shape = Enum.PartType.Cylinder, collide = true })
			P(s, Vector3.new(2.3, 1.7, 2.3), CFrame.new(bx, 3.3, fz),
				({ Color3.fromRGB(232, 110, 150), Color3.fromRGB(240, 190, 70),
					Color3.fromRGB(200, 80, 70), Color3.fromRGB(170, 130, 220) })[i + 1],
				Enum.Material.Grass,
				{ name = "FlowerBunch", shape = Enum.PartType.Ball, query = false })
		end
	elseif name == "DINER" then
		sign(s, cx - 11, 4.2, fz + face * 2, 6, 4.6, face > 0 and 180 or 0,
			"MENU", "pie - coffee - soup", signC, C.white)
		for i = 0, 1 do -- bistro tables
			local tx2 = cx + 8 + i * 7
			P(s, Vector3.new(0.4, 3.6, 3.6), CFrame.new(tx2, 2.9, fz)
				* CFrame.Angles(0, 0, math.rad(90)), C.white,
				Enum.Material.Metal,
				{ name = "BistroTable", shape = Enum.PartType.Cylinder, collide = true })
			box(s, tx2, 1.4, fz, 0.4, 2.8, 0.4, C.metal, Enum.Material.Metal, 0,
				{ name = "BistroLeg", collide = true })
		end
	elseif name == "CAFE" then
		for i = 0, 1 do
			local tx2 = cx - 10 + i * 9
			P(s, Vector3.new(0.4, 3.4, 3.4), CFrame.new(tx2, 2.9, fz)
				* CFrame.Angles(0, 0, math.rad(90)), C.woodDark,
				Enum.Material.Wood,
				{ name = "CafeTable", shape = Enum.PartType.Cylinder, collide = true })
			box(s, tx2, 1.4, fz, 0.4, 2.8, 0.4, C.black, Enum.Material.Metal, 0,
				{ name = "CafeLeg", collide = true })
			box(s, tx2 + 2.6, 1.8, fz, 1.9, 2.4, 0.5, signC,
				Enum.Material.Wood, 0, { name = "CafeChair", collide = true })
		end
		sign(s, cx + 11, 3.4, fz + face * 2, 5.4, 3.4, face > 0 and 180 or 0,
			"MAPLE LATTE", "oat milk ok", signC, C.white)
	elseif name == "BOOKS" then
		crate(cx - 12, fz, Color3.fromRGB(150, 90, 70), "BookCrate")
		for i = 0, 4 do -- bargain cart book spines
			box(s, cx + 9 + i * 1.15, 3.1, fz, 0.95, 2.2, 2.6,
				({ Color3.fromRGB(196, 70, 58), Color3.fromRGB(70, 120, 170),
					Color3.fromRGB(240, 190, 80), Color3.fromRGB(90, 150, 90),
					Color3.fromRGB(150, 90, 160) })[i + 1],
				Enum.Material.SmoothPlastic, (i % 2) * 8 - 4,
				{ query = false, name = "BargainBook" })
		end
		box(s, cx + 11.3, 1.7, fz, 7.4, 0.5, 3.4, C.woodDark,
			Enum.Material.Wood, 0, { name = "BookCart", collide = true })
	elseif name == "PHARMACY" then
		-- green cross sign + bench
		box(s, cx - 12, 6.4, fz, 1.1, 4.6, 0.5, Color3.fromRGB(50, 180, 110),
			Enum.Material.Neon, 0, { name = "PharmacyCrossV", noJitter = true })
		box(s, cx - 12, 6.4, fz, 4.6, 1.1, 0.5, Color3.fromRGB(50, 180, 110),
			Enum.Material.Neon, 0, { name = "PharmacyCrossH", noJitter = true })
		box(s, cx + 10, 1.9, fz, 8.6, 0.5, 2.4, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "ShopBench", collide = true })
		box(s, cx + 10, 3.2, fz - face * 1.1, 8.6, 1.9, 0.4, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "ShopBenchBack" })
	elseif name == "BARBER" then
		-- striped pole: stacked red/white/blue bands
		for i = 0, 5 do
			P(s, Vector3.new(1.15, 1.05, 1.15),
				CFrame.new(cx - 12, 2.2 + i * 1.05, fz), ({ C.red, C.white,
					Color3.fromRGB(60, 90, 180) })[i % 3 + 1],
				Enum.Material.SmoothPlastic,
				{ name = "BarberPole", shape = Enum.PartType.Cylinder, query = false })
		end
		box(s, cx + 10, 1.9, fz, 8.6, 0.5, 2.4, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "ShopBench", collide = true })
		box(s, cx + 10, 3.2, fz - face * 1.1, 8.6, 1.9, 0.4, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "ShopBenchBack" })
	end
	-- fallen-leaf drifts against every frontage (autumn street read)
	for i = 0, 2 do
		P(s, Vector3.new(5.5 - i, 1.0, 3.4),
			CFrame.new(cx - 14 + i * 13, 0.45, cz + face * 14.6),
			({ Color3.fromRGB(196, 110, 38), Color3.fromRGB(168, 72, 30),
				Color3.fromRGB(220, 150, 48) })[i + 1],
			Enum.Material.Ground,
			{ name = "FrontageDrift", shape = Enum.PartType.Ball, query = false })
	end
end

local function setupLighting()
	-- v8 muted-realistic afternoon: lower sun models surfaces, ambient
	-- pulled down so shadows read, saturation negative (no cartoon).
	pcall(function() Lighting.Technology = Enum.Technology.Future end)
	Lighting.ClockTime = 15.3 -- warm afternoon (interior/entry readability pass)
	pcall(function() Lighting.GeographicLatitude = 41.7 end)
	Lighting.Brightness = 2.2
	Lighting.Ambient = Color3.fromRGB(134, 122, 106) -- warm floor so interiors never read dark
	Lighting.OutdoorAmbient = Color3.fromRGB(140, 142, 152)
	pcall(function() Lighting.ExposureCompensation = 0.08 end)
	Lighting.FogColor = Color3.fromRGB(196, 216, 236)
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
	atm.Density = 0.32
	atm.Offset = 0.15
	atm.Color = Color3.fromRGB(238, 214, 182)
	atm.Decay = Color3.fromRGB(110, 135, 170)
	atm.Glare = 0.15
	atm.Haze = 1.2
	atm.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.44 -- Crew B vibrant parity (was 0.40, muted vs Logging 0.45)
	cc.Contrast = 0.07
	cc.Brightness = 0.05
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
-- ~520x420 company yard at the origin. Shop north-center, job-board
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

local function buildHub()
	local hub = model(world, "Hub")
	local prevWorld = world
	world = hub -- shop/plaza builders parent into the hub model
	-- ground slab (collide) + mow stripes + field patches
	box(hub, 0, -0.5, 0, HUB_W, 1, HUB_D, C.grass, Enum.Material.Grass, 0,
		{ name = "HubGround", collide = true })
	for i = 0, math.floor(HUB_W / 13) - 1 do
		if i % 2 == 0 then
			box(hub, -HUB_W / 2 + 13 * (i + 0.5), 0.02, 0, 13, 0.06, HUB_D,
				Color3.fromRGB(104, 132, 66), Enum.Material.Grass, 0, { name = "MowStripe", query = false })
		end
	end
	speckle(hub, 0, 0, HUB_W - 20, HUB_D - 20, 0.07, 60,
		{ Color3.fromRGB(78, 148, 62), Color3.fromRGB(116, 186, 88), Color3.fromRGB(140, 180, 84) },
		Enum.Material.Grass, 31337, 0.7, 1.7)
	-- wide streets: main EW, north/south EW, two NS cross streets
	roadEW(hub, -260, 260, 0, 28)
	roadEW(hub, -260, 260, -128, 22)
	roadEW(hub, -260, 260, 128, 22)
	roadNS(hub, -150, -210, 210, 22)
	roadNS(hub, 150, -210, 210, 22)
	sidewalkEW(hub, -260, 260, -18)
	sidewalkEW(hub, -260, 260, 18)
	sidewalkEW(hub, -260, 260, -114)
	sidewalkEW(hub, -260, 260, 114)
	for _, c in ipairs({ -14.6, 14.6, -117.6, 117.6 }) do
		box(hub, 0, 0.35, c, 520, 0.7, 1.2, C.curb, Enum.Material.Concrete, 0,
			{ name = "Curb", collide = true })
	end
	for _, cx in ipairs({ -150, 0, 150 }) do -- crosswalks over main street
		for i = -5, 5 do
			box(hub, cx, 0.2, i * 2.6, 6, 0.06, 1.5, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
		end
	end
	-- shop + spawn plaza (reused builders at hub offset)
	setOff(152, 0)
	buildShop()
	buildSpawnPlaza()
	setOff(0, 0)
	-- deco storefronts lining main street + north/south streets
	local deco = model(hub, "HubDeco")
	decoStorefront(deco, -86, -62, 1, "BAKERY", "fresh bread daily", Color3.fromRGB(232, 206, 178), Color3.fromRGB(170, 90, 50))
	decoStorefront(deco, 86, -62, 1, "HARDWARE", "tools - paint - keys", Color3.fromRGB(196, 206, 220), Color3.fromRGB(52, 92, 140))
	decoStorefront(deco, -86, 62, -1, "FLORIST", "bouquets", Color3.fromRGB(236, 214, 220), Color3.fromRGB(190, 90, 130))
	decoStorefront(deco, 86, 62, -1, "DINER", "open late", Color3.fromRGB(226, 220, 204), Color3.fromRGB(200, 60, 50))
	decoStorefront(deco, -86, -168, 1, "CAFE", "coffee - sandwiches", Color3.fromRGB(220, 196, 180), Color3.fromRGB(90, 60, 44))
	decoStorefront(deco, 86, -168, 1, "BOOKS", "used + new", Color3.fromRGB(206, 226, 202), Color3.fromRGB(52, 110, 74))
	decoStorefront(deco, -86, 168, -1, "PHARMACY", "prescriptions", Color3.fromRGB(214, 232, 238), Color3.fromRGB(40, 140, 160))
	decoStorefront(deco, 86, 168, -1, "BARBER", "walk-ins welcome", Color3.fromRGB(222, 204, 190), Color3.fromRGB(60, 64, 78))
	-- crew-rank board + trophies by the plaza (rank rewards in-world)
	do
		local rb = model(hub, "RankBoard")
		for _, sx2 in ipairs({ -6.5, 6.5 }) do
			box(rb, 40 + sx2, 4.4, 58, 0.8, 8.8, 0.8, C.woodDark,
				Enum.Material.Wood, 0, { name = "RankBoardPost", collide = true })
		end
		sign(rb, 40, 8.8, 58, 16, 7.6, 180, "CREW RANKS",
			"Crew 1 - Regular 3 - Pro 6 - Veteran 10\nForeman 16 - Legend 25 - Harvest 40 - Canopy 60 - Eternal Autumn 100",
			Color3.fromRGB(96, 70, 30), Color3.fromRGB(255, 240, 210))
		box(rb, 40, 1.4, 62.5, 11, 2.8, 3.4, C.concrete,
			Enum.Material.Concrete, 0, { name = "TrophyPedestal", collide = true })
		for i, tc in ipairs({ Color3.fromRGB(240, 190, 70),
			Color3.fromRGB(210, 214, 220), Color3.fromRGB(196, 130, 80) }) do
			local txx = 36.6 + (i - 1) * 3.4
			local cup = box(rb, txx, 4.6 - math.abs(i - 2) * 0.5, 62.5,
				1.7, 2.1, 1.7, tc, Enum.Material.Metal, 0,
				{ mesh = "cone", name = "RankTrophy", refl = 0.4 })
			cup.CFrame = cup.CFrame * CFrame.Angles(math.pi, 0, 0)
			box(rb, txx, 3.4 - math.abs(i - 2) * 0.5, 62.5, 0.5, 1.1, 0.5,
				tc, Enum.Material.Metal, 0, { name = "RankTrophyStem" })
		end
	end
	-- paved paths spawn -> shop + planter rings (foreground
	-- detail where the player actually stands)
	box(hub, 8, 0.14, 46, 30, 0.28, 7, C.concrete, Enum.Material.Concrete, 0,
		{ name = "HubPath", collide = true })
	box(hub, 0, 0.14, 8, 7, 0.28, 72, C.concrete, Enum.Material.Concrete, 0,
		{ name = "HubPath", collide = true })
	for i = 0, 9 do
		box(hub, 0, 0.31, -24 + i * 7.2, 7, 0.06, 0.35, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	for _, pl in ipairs({ { -14, 46 }, { 30, 46 }, { -14, 20 }, { 14, 20 }, { -14, -28 }, { 14, -28 } }) do
		P(hub, Vector3.new(1.5, 5.6, 5.6), CFrame.new(pl[1], 0.75, pl[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(150, 96, 72), Enum.Material.Brick,
			{ name = "Planter", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(hub, Vector3.new(0.5, 5.0, 5.0), CFrame.new(pl[1], 1.55, pl[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(74, 54, 36), Enum.Material.Ground,
			{ name = "PlanterSoil", shape = Enum.PartType.Cylinder, query = false })
		makeBush(hub, pl[1], pl[2], 0.85, false)
	end
	for i = 0, 7 do -- stepping pavers spawn -> south lawn
		box(hub, (i % 2 == 0) and -1.8 or 1.8, 0.16, 66 + i * 5.2, 4.6,
			0.3, 3.8, C.concrete, Enum.Material.Concrete, (i % 3 - 1) * 7,
			{ name = "SteppingPaver", collide = true })
	end
	for _, drift in ipairs({ { -22, 78 }, { 24, 84 }, { -34, 58 },
		{ 38, 64 }, { 0, 108 } }) do
		for i = 1, 5 do
			P(hub, Vector3.new(rng:NextNumber(4, 8), 1.1,
				rng:NextNumber(3, 5.4)),
				CFrame.new(drift[1] + rng:NextNumber(-3, 3), 0.45,
					drift[2] + rng:NextNumber(-2, 2))
					* CFrame.Angles(0, rng:NextNumber(0, 3.14), 0),
				({ Color3.fromRGB(196, 110, 38), Color3.fromRGB(168, 72, 30),
					Color3.fromRGB(220, 150, 48) })[(i % 3) + 1],
				Enum.Material.Ground,
				{ name = "LitterDrift", shape = Enum.PartType.Ball,
					query = false })
		end
	end
	-- wave3 spawn-eye: foreground was flat lawn; flank the spawn->board
	-- path with mum planters + pumpkins (non-blocking, eye guides north)
	for _, pp in ipairs({ { -7, 50 }, { 7, 50 }, { -7, 40 }, { 7, 40 } }) do
		P(hub, Vector3.new(1.4, 3.4, 3.4), CFrame.new(pp[1], 0.7, pp[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(150, 96, 72), Enum.Material.Brick,
			{ name = "SpawnPlanter", shape = Enum.PartType.Cylinder, query = false })
		makeBush(hub, pp[1], pp[2], 0.7, false)
		P(hub, Vector3.new(1.7, 1.4, 1.7), CFrame.new(pp[1] + (pp[1] < 0 and -2.6 or 2.6), 0.7, pp[2] + 1.8),
			Color3.fromRGB(232, 122, 32), Enum.Material.SmoothPlastic,
			{ name = "SpawnPumpkin", shape = Enum.PartType.Ball, query = false })
	end
	-- ROUND 6 detail wave 2: spawn foreground was flat green (eye
	-- render). Mow-stripe bands + litter speckle clusters + tufts
	-- break the lawn into surface, no new signs/props.
	for i = 0, 5 do
		box(hub, -45 + i * 18, 0.1, 88, 18, 0.12, 52,
			i % 2 == 0 and Color3.fromRGB(100, 124, 60) or Color3.fromRGB(95, 118, 56),
			Enum.Material.Grass, 0, { query = false, shadow = false, name = "R6MowStripe" })
	end
	for i = 0, 23 do
		local lx = -52 + (i * 37) % 104
		local lz = 64 + (i * 23) % 44
		box(hub, lx, 0.3, lz, 3.0 + (i % 3) * 0.9, 0.55, 2.4,
			({ Color3.fromRGB(196, 110, 38), Color3.fromRGB(168, 72, 30),
				Color3.fromRGB(220, 150, 48) })[i % 3 + 1],
			Enum.Material.Ground, i * 41,
			{ shape = Enum.PartType.Ball, query = false, shadow = false, name = "R6LitterSpeckle" })
	end
	grassTufts(hub, -48, 92, 48, 92, 36, 1201)
	makeTree(hub, -18, 74, 1.25, false) -- wave3 spawn-eye framing pair
	makeTree(hub, 18, 74, 1.15, false)
	grassTufts(hub, -60, 34, 60, 34, 40, 991)
	grassTufts(hub, -60, -36, 60, -36, 40, 997)
	-- truck yard west: pad, 3 parked trucks (props + refill), equipment
	local yard = model(hub, "TruckYard")
	parkingPad(yard, -205, -52, 92, 96)
	sign(yard, -205, 9, -104, 34, 4.4, 180, "TRUCK YARD", "your truck waits at your job site curb", Color3.fromRGB(20, 60, 110), C.white)
	box(yard, -219, 4, -104, 0.6, 8, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	box(yard, -191, 4, -104, 0.6, 8, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	buildWorkTruckProp(yard, Vector3.new(-228, 0, -70), 0, "free refill - truck yard", false)
	buildWorkTruckProp(yard, Vector3.new(-205, 0, -70), 0, "free refill - truck yard", false)
	buildWorkTruckProp(yard, Vector3.new(-182, 0, -70), 0, "free refill - truck yard", false)
	buildWorkTruckProp(hub, HUB_TRUCK_POS, 90, "free refill - parked hub truck", false) -- Jan 1: decoration only, no driving
	parkingPad(hub, HUB_TRUCK_POS.X, HUB_TRUCK_POS.Z, 30, 18)
	-- round 5 detail iter 2: flat lawn around the vacuum truck.
	-- Leaf-drift mounds (soft blobs, autumn palette), paper-bag row,
	-- late-game goal sign. Decor only, no new leaf surface.
	do
		local dr = Random.new(9917)
		local leafCols = { Color3.fromRGB(196, 110, 38),
			Color3.fromRGB(150, 62, 30), Color3.fromRGB(214, 150, 52) }
		for i = 1, 16 do
			local a = dr:NextNumber() * math.pi * 2
			local rr = 17 + dr:NextNumber() * 13
			box(hub, HUB_TRUCK_POS.X + math.cos(a) * rr, 0.85,
				HUB_TRUCK_POS.Z + math.sin(a) * rr * 0.7,
				4.5 + dr:NextNumber() * 3.5, 1.7 + dr:NextNumber(),
				4 + dr:NextNumber() * 3, leafCols[i % 3 + 1],
				Enum.Material.Ground, dr:NextNumber() * 180,
				{ name = "HubLeafDrift", shape = Enum.PartType.Ball, query = false })
		end
		for i = 0, 4 do
			box(hub, HUB_TRUCK_POS.X - 14 + i * 3.4, 1.5,
				HUB_TRUCK_POS.Z + 13.5, 2.7, 3.0, 2.2,
				Color3.fromRGB(196, 164, 116), Enum.Material.Fabric,
				i * 13, { name = "PaperLeafBag", collide = true, shadow = true })
		end
		sign(hub, HUB_TRUCK_POS.X + 22, 5, HUB_TRUCK_POS.Z + 14, 16, 5, 180,
			"ETERNAL AUTUMN", "40 jobs Harvest - 100 Eternal Autumn",
			Color3.fromRGB(120, 58, 26), Color3.fromRGB(255, 226, 180))
	end
	for i = 0, 5 do -- crates, cones, hose reels, spare tanks in the yard
		box(yard, -238 + i * 13, 1.6, -24, 4.2, 3.2, 4.2, C.wood, Enum.Material.WoodPlanks, i * 17,
			{ name = "YardCrate", collide = true, shadow = true })
		P(yard, Vector3.new(1.5, 2.4, 1.5), CFrame.new(-232 + i * 13, 1.2, -14),
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true })
	end
	for _, hx in ipairs({ -240, -170 }) do
		P(yard, Vector3.new(6, 11, 6), CFrame.new(hx, 3.8, -96) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(70, 150, 220), Enum.Material.Metal,
			{ name = "YardTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	makeFence(yard, -252, -6, -158, -6, Color3.fromRGB(196, 196, 200))
	-- reserved future lots (signposted empty pads, breathing room)
	reservedLot(hub, 205, -168, "FUTURE GARAGE", "reserved - company expansion")
	reservedLot(hub, -205, 168, "FUTURE SHOWROOM", "reserved - company expansion")
	reservedLot(hub, 205, 168, "FUTURE TRAINING LOT", "reserved - practice surfaces coming")
	-- leaderboard / fountain plaza east
	local east = model(hub, "LeaderboardPlaza")
	P(east, Vector3.new(0.5, 44, 44), CFrame.new(205, 0.25, 52) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "EastPlazaSlab", shape = Enum.PartType.Cylinder, collide = true })
	P(east, Vector3.new(1.6, 15, 15), CFrame.new(205, 0.8, 52) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "FountainBasin", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(east, Vector3.new(0.5, 13, 13), CFrame.new(205, 1.6, 52) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(96, 150, 186), Enum.Material.Glass, { name = "FountainWater", shape = Enum.PartType.Cylinder, transp = 0.3 })
	P(east, Vector3.new(1.1, 5, 1.1), CFrame.new(205, 3.8, 52) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "FountainStem", shape = Enum.PartType.Cylinder, collide = true })
	P(east, Vector3.new(3, 3, 3), CFrame.new(205, 7, 52),
		Color3.fromRGB(170, 220, 250), Enum.Material.Glass, { name = "FountainSpray", shape = Enum.PartType.Ball, transp = 0.45, query = false })
	sign(east, 205, 10, 22, 30, 5, 180, "LEADERBOARD PLAZA", "top leaf crews - coming soon", Color3.fromRGB(120, 84, 44), C.white)
	box(east, 193, 5, 22, 0.6, 10, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	box(east, 217, 5, 22, 0.6, 10, 0.6, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	for _, b in ipairs({ { 182, 38 }, { 228, 38 }, { 182, 68 }, { 228, 68 } }) do
		box(east, b[1], 1.2, b[2], 7, 0.4, 2, C.wood, Enum.Material.WoodPlanks, 0, { name = "Bench", collide = true })
		box(east, b[1], 0.6, b[2], 5.5, 1.2, 1.4, C.black, Enum.Material.Metal)
	end
	-- park SW: pond, picnic tables, benches, trees
	local park = model(hub, "HubPark")
	P(park, Vector3.new(0.5, 52, 72), CFrame.new(-205, 0.16, 52) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(232, 214, 170), Enum.Material.Sand, { name = "PondSand", shape = Enum.PartType.Cylinder, collide = true })
	P(park, Vector3.new(0.55, 44, 64), CFrame.new(-205, 0.22, 52) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(70, 170, 235), Enum.Material.Glass, { name = "PondWater", shape = Enum.PartType.Cylinder, transp = 0.22, collide = true })
	for _, t in ipairs({ { -238, 24 }, { -172, 24 }, { -238, 82 }, { -172, 82 } }) do
		box(park, t[1], 2.5, t[2], 6, 0.35, 3.2, C.wood, Enum.Material.WoodPlanks, 0, { name = "PicnicTop", collide = true })
		box(park, t[1], 1.5, t[2] - 2.3, 6, 0.3, 1.1, C.wood, Enum.Material.WoodPlanks, 0, { name = "PicnicBench", collide = true })
		box(park, t[1], 1.5, t[2] + 2.3, 6, 0.3, 1.1, C.wood, Enum.Material.WoodPlanks, 0, { name = "PicnicBench", collide = true })
	end
	sign(park, -205, 7, 8, 22, 4, 180, "COMPANY PARK", "break spot - mind the ducks", Color3.fromRGB(36, 110, 66), C.white)
	-- streetlights, hydrants (refill), parked cars, mailboxes, signs
	for _, x in ipairs({ -230, -150, -70, 70, 150, 230 }) do
		makeStreetlight(hub, x, -17, 1)
		makeStreetlight(hub, x + 35, 17, -1)
	end
	for _, hp in ipairs({ { -40, -20 }, { 58, 20 }, { -160, -20 }, { 160, 20 }, { -40, 116 }, { 40, -116 } }) do
		makeHydrant(hub, hp[1], hp[2])
		table.insert(refillPoints, { pos = Vector3.new(hp[1], 2, hp[2]), on = true })
	end
	makeCar(hub, -105, -8, 90, Color3.fromRGB(196, 52, 48), "HubCarRed")
	makeCar(hub, 112, 8, 90, Color3.fromRGB(52, 96, 190), "HubCarBlue")
	makeCar(hub, -105, 120, 90, Color3.fromRGB(235, 235, 238), "HubCarWhite")
	makeCar(hub, 118, -120, 90, Color3.fromRGB(90, 160, 220), "HubCarSky")
	for _, m in ipairs({ { -30, -20, 180 }, { 30, 20, 0 }, { -158, 20, 0 }, { 158, -20, 180 } }) do
		makeMailbox(hub, m[1], m[2], m[3])
	end
	districtSign(hub, 0, -104, 180, "COMPANY HQ", "shop - truck yard")
	districtSign(hub, -150, 104, 0, "MAIN STREET", "hub - take a job for your own site")
	-- power poles along the north sidewalk + sagging wire spans
	local poleXs = { -230, -185, -140, -95, -50, 50, 95, 140, 185, 230 }
	for pi, x in ipairs(poleXs) do
		P(hub, Vector3.new(24, 0.8, 0.8), CFrame.new(x, 12, -21) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "PowerPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(hub, x, 22.4, -21, 0.55, 0.55, 7.5, C.woodDark, Enum.Material.Wood, 0, { name = "Crossarm", shadow = true })
		for _, iz in ipairs({ -24.2, -21, -17.8 }) do
			P(hub, Vector3.new(0.55, 0.5, 0.5), CFrame.new(x, 22.95, iz) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(120, 150, 160), Enum.Material.Glass,
				{ name = "Insulator", shape = Enum.PartType.Cylinder, query = false })
		end
		if pi % 3 == 1 then
			P(hub, Vector3.new(3.6, 2.3, 2.3), CFrame.new(x + 1.9, 19.5, -21) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(96, 104, 110), Enum.Material.Metal,
				{ name = "Transformer", shape = Enum.PartType.Cylinder, shadow = true })
		end
		if pi > 1 then
			local x0 = poleXs[pi - 1]
			if x - x0 <= 60 then
				for _, wz in ipairs({ -24.2, -21, -17.8 }) do
					for seg = 0, 2 do
						local t0, t1 = seg / 3, (seg + 1) / 3
						local sag = function(t) return 23.2 - math.sin(t * math.pi) * 1.9 end
						local ax, ay = x0 + (x - x0) * t0, sag(t0)
						local bx, by = x0 + (x - x0) * t1, sag(t1)
						local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
						P(hub, Vector3.new(len, 0.09, 0.09),
							CFrame.new((ax + bx) / 2, (ay + by) / 2, wz)
								* CFrame.Angles(0, 0, math.atan2(by - ay, bx - ax)),
							Color3.fromRGB(24, 24, 28), Enum.Material.SmoothPlastic,
							{ name = "PowerWire", shape = Enum.PartType.Cylinder, query = false })
					end
				end
			end
		end
	end
	-- hub interactables (owner=nil prompts): shop / truck yard
	-- (no job-board prompt: TAKE A JOB tab only, Bobby Jan 1)
	addPrompt(promptAnchor(hub, 0, 3, 6, "ShopPrompt"),
		"Shop", "Upgrades", function(player)
			R.OpenPanel:FireClient(player, "shop")
		end, { teleport = true })
	addPrompt(promptAnchor(hub, -205, 3, -40, "TruckYardPrompt"),
		"Truck yard", "Your truck", function(player)
			if toast then toast(player, "Your work truck waits at your job-site curb with free refill. Take a job to head out.") end
		end)
	-- trees / bushes / fences / perimeter hedge (keeps players on the slab)
	for _, t in ipairs({ { -245, -195 }, { -120, -195 }, { 120, -195 }, { 245, -195 },
		{ -245, 195 }, { -120, 195 }, { 120, 195 }, { 245, 195 },
		{ -245, -120 }, { 245, -120 }, { -245, 120 }, { 245, 120 },
		{ -60, -100 }, { 60, -100 }, { -60, 100 }, { 60, 100 },
		{ -130, -40 }, { 130, 40 }, { -130, 88 }, { 130, -88 } }) do
		makeTree(hub, t[1], t[2], rng:NextNumber(1.0, 1.45), rng:NextNumber() < 0.35)
	end
	for _, b in ipairs({ { -44, -36 }, { 44, 36 }, { -44, 80 }, { 44, -80 },
		{ -170, -110 }, { 170, 110 }, { -170, 110 }, { 170, -110 } }) do
		makeBush(hub, b[1], b[2], 1.1, true)
	end
	makeFence(hub, -140, 96, -110, 96, C.white)
	makeFence(hub, 110, -96, 140, -96, Color3.fromRGB(214, 196, 170))
	hedgeRun(hub, -259, -209, 259, -209, 6.5)
	hedgeRun(hub, -259, 209, 259, 209, 6.5)
	hedgeRun(hub, -259, -209, -259, 209, 6.5)
	hedgeRun(hub, 259, -209, 259, 209, 6.5)
	-- distant hills + clouds (fog silhouettes around the hub)
	for _, hill in ipairs({ { -520, -520, 420, 90 }, { 0, -580, 520, 110 }, { 520, -520, 420, 90 },
		{ -520, 520, 460, 100 }, { 100, 580, 540, 115 }, { 560, 500, 420, 90 },
		{ -720, 0, 420, 100 }, { 720, 0, 420, 100 } }) do
		P(hub, Vector3.new(hill[3], hill[4], hill[3] * 0.8), CFrame.new(hill[1], -hill[4] * 0.32, hill[2]),
			Color3.fromRGB(112, 128, 70), Enum.Material.Grass, { name = "Hill", shape = Enum.PartType.Ball, query = false })
	end
	for _ = 1, 8 do -- WAVE5: puffier 5-ball clusters (was 3 flat discs)
		local cx, cy, cz = rng:NextNumber(-420, 420), rng:NextNumber(110, 160), rng:NextNumber(-340, 340)
		for i = 0, 4 do
			local lift = (i == 2) and rng:NextNumber(4, 8) or rng:NextNumber(-2, 3)
			P(hub, Vector3.new(rng:NextNumber(24, 42), rng:NextNumber(13, 20), rng:NextNumber(18, 30)),
				CFrame.new(cx + i * 17 - 34, cy + lift, cz + rng:NextNumber(-9, 9)),
				Color3.fromRGB(252, 252, 255), Enum.Material.SmoothPlastic,
				{ name = "Cloud", shape = Enum.PartType.Ball, transp = 0.22, query = false })
		end
	end
	world = prevWorld
end

-- Mansion house + portico + fountain + mailbox (template-local coords;
-- grounds are buildMansionGrounds). Extracted from the v5 town builder.
local function buildMansionHouse(parent)
	makeHouse(parent, 150, 60, 180, { name = "Mansion", w = 40, d = 30, h = 20, roofH = 9, garage = true, porch = true,
		wall = Color3.fromRGB(242, 238, 228), roof = Color3.fromRGB(52, 56, 72), style = "brick",
		door = Color3.fromRGB(30, 30, 36), shutter = Color3.fromRGB(30, 34, 44), driveLen = 26, walkLen = 26 })
	for _, px in ipairs({ 136, 146, 156, 166 }) do
		P(parent, Vector3.new(1.4, 15, 1.4), CFrame.new(px, 8.5, 41.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.trim, Enum.Material.Marble, { name = "Column", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(parent, px, 16.4, 41.5, 2.2, 0.8, 2.2, C.trim, Enum.Material.Marble)
	end
	box(parent, 151, 17.2, 41.5, 38, 1.0, 3.4, C.trim, Enum.Material.Marble, 0, { name = "Portico", shadow = true })
	P(parent, Vector3.new(1.6, 13, 13), CFrame.new(151, 0.8, 29) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "FountainBasin", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(parent, Vector3.new(0.5, 11.4, 11.4), CFrame.new(151, 1.5, 29) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(96, 150, 186), Enum.Material.Glass, { name = "FountainWater", shape = Enum.PartType.Cylinder, transp = 0.3 })
	P(parent, Vector3.new(1.1, 4.6, 1.1), CFrame.new(151, 3.6, 29) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "FountainStem", shape = Enum.PartType.Cylinder, collide = true })
	P(parent, Vector3.new(2.6, 2.6, 2.6), CFrame.new(151, 6.4, 29), Color3.fromRGB(170, 220, 250), Enum.Material.Glass,
		{ name = "FountainSpray", shape = Enum.PartType.Ball, transp = 0.45, query = false })
	makeMailbox(parent, 166, 20, 180)
end

-- Hub autumn dressing (world coords, OFF=0): bagged-leaf stacks by the
-- shop/board, a decor pile on a tarp, pumpkins, litter speckle.
local function hubAutumnDecor()
	local g = model(worldRoot, "HubAutumn")
	local moundCols = { Color3.fromRGB(196, 110, 38), Color3.fromRGB(168, 72, 30),
		Color3.fromRGB(220, 150, 48) }
	for _, spot in ipairs({ { -26, 34 }, { 44, 40 }, { -38, -30 } }) do
		box(g, spot[1], 0.14, spot[2], 12, 0.22, 9, Color3.fromRGB(38, 84, 150),
			Enum.Material.Fabric, rng:NextNumber(-14, 14), { name = "DecorTarp", collide = true })
		for i = 1, 6 do
			-- WAVE5: taller mounds (piles read as flat pancakes at eye level)
			P(g, Vector3.new(rng:NextNumber(3.6, 6.4), rng:NextNumber(2.3, 3.4), rng:NextNumber(3.2, 5.2)),
				CFrame.new(spot[1] + rng:NextNumber(-2.6, 2.6), 1.15, spot[2] + rng:NextNumber(-1.8, 1.8))
					* CFrame.Angles(0, rng:NextNumber(0, 3.14), 0),
				moundCols[(i % 3) + 1], Enum.Material.Ground,
				{ name = "DecorLeafPile", shape = Enum.PartType.Ball, query = false })
		end
		for i = 1, 4 do
			P(g, Vector3.new(1.7, 2.5, 1.7),
				CFrame.new(spot[1] + 8 + (i % 2) * 2, 1.25, spot[2] - 2.4 + math.floor(i / 2) * 2.2),
				Color3.fromRGB(168, 128, 84), Enum.Material.Fabric,
				{ name = "DecorLeafBag", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		end
	end
	for _, spot in ipairs({ { -14, 46 }, { 30, 48 }, { 8, -38 }, { -52, 8 } }) do
		for i = 1, 3 do
			local r = rng:NextNumber(0.9, 1.5)
			P(g, Vector3.new(r * 2, r * 1.6, r * 2),
				CFrame.new(spot[1] + rng:NextNumber(-1.6, 1.6), r * 0.8, spot[2] + rng:NextNumber(-1.6, 1.6)),
				Color3.fromRGB(214, 110, 32), Enum.Material.SmoothPlastic,
				{ name = "Pumpkin", shape = Enum.PartType.Ball, collide = true, shadow = true })
		end
	end
	-- wheelbarrow full of leaves by the board
	box(g, -34, 1.7, 52, 4.6, 1.6, 7, Color3.fromRGB(52, 110, 66),
		Enum.Material.Metal, 18, { name = "Wheelbarrow", collide = true })
	for i = 1, 5 do
		P(g, Vector3.new(rng:NextNumber(2.6, 4), 1.3, rng:NextNumber(2.2, 3.4)),
			CFrame.new(-34 + rng:NextNumber(-1.2, 1.2), 2.8,
				52 + rng:NextNumber(-2, 2)) * CFrame.Angles(0, rng:NextNumber(0, 3), 0),
			moundCols[(i % 3) + 1], Enum.Material.Ground,
			{ name = "BarrowLeaves", shape = Enum.PartType.Ball, query = false })
	end
	local bw = box(g, -35.6, 0.9, 55.4, 0.7, 1.9, 1.9, C.black,
		Enum.Material.Rubber, 18, { shape = Enum.PartType.Cylinder,
			name = "BarrowWheel", query = false })
	bw.CFrame = bw.CFrame * CFrame.Angles(0, 0, math.pi / 2)
	-- rake rack + birdhouses + mum pots near shop/board
	for i = 0, 3 do
		local rh = box(g, 14 + i * 1.6, 3.6, -34, 0.26, 7.4, 0.26,
			Color3.fromRGB(150, 104, 60), Enum.Material.Wood, 0,
			{ name = "RackRake", query = false })
		rh.CFrame = rh.CFrame * CFrame.Angles(math.rad(14), 0, 0)
		box(g, 14 + i * 1.6, 0.8, -32.9, 3, 1, 0.28,
			({ Color3.fromRGB(220, 140, 52), Color3.fromRGB(90, 160, 90),
				Color3.fromRGB(200, 80, 60), Color3.fromRGB(80, 130, 200) })[i + 1],
			Enum.Material.Metal, 0, { name = "RackRakeHead", query = false })
	end
	for _, bh in ipairs({ { -58, 62, Color3.fromRGB(90, 150, 200) },
		{ 64, 58, Color3.fromRGB(220, 150, 60) },
		{ -64, -52, Color3.fromRGB(180, 90, 110) } }) do
		box(g, bh[1], 4.5, bh[2], 0.45, 9, 0.45, C.woodDark,
			Enum.Material.Wood, 0, { name = "BirdhousePole", collide = true })
		box(g, bh[1], 10.2, bh[2], 2.6, 3, 2.6, bh[3],
			Enum.Material.WoodPlanks, 20, { name = "Birdhouse", query = false })
		P(g, Vector3.new(3.6, 1.8, 3.6), CFrame.new(bh[1], 12.4, bh[2]),
			C.woodDark, Enum.Material.Wood,
			{ name = "BirdhouseRoof", mesh = "cone", query = false })
	end
	for _, mp in ipairs({ { -8, 44 }, { 42, 44 }, { -16, -34 }, { 24, -34 } }) do
		P(g, Vector3.new(2.2, 2, 2.2), CFrame.new(mp[1], 1, mp[2]),
			Color3.fromRGB(168, 92, 60), Enum.Material.SmoothPlastic,
			{ name = "MumPot", shape = Enum.PartType.Cylinder, collide = true })
		P(g, Vector3.new(3.2, 2.2, 3.2), CFrame.new(mp[1], 3, mp[2]),
			({ Color3.fromRGB(220, 160, 48), Color3.fromRGB(196, 84, 60),
				Color3.fromRGB(150, 90, 170), Color3.fromRGB(226, 196, 90) })[(mp[1] % 4) + 1],
			Enum.Material.Grass,
			{ name = "MumBloom", shape = Enum.PartType.Ball, query = false })
	end
	speckle(g, 0, 20, 240, 170, 0.09, 220,
		{ Color3.fromRGB(188, 96, 36), Color3.fromRGB(164, 66, 30), Color3.fromRGB(212, 138, 48) },
		Enum.Material.Ground, 5150, 0.7, 1.6)
	-- ROUND 7 detail wave 1 (spawn/plaza): lantern pair on the
	-- plaza, duration sign (first-5 QUICK vs BIG), boot brush + leaf
	-- bin where players stand.
	for _, lx in ipairs({ 10, 24 }) do
		P(g, Vector3.new(7.6, 0.55, 0.55),
			CFrame.new(lx, 3.8, 62) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(52, 48, 44), Enum.Material.Metal,
			{ name = "R7PlazaLanternPost", shape = Enum.PartType.Cylinder, collide = true })
		P(g, Vector3.new(2.1, 1.1, 2.1), CFrame.new(lx, 8.15, 62),
			Color3.fromRGB(96, 70, 30), Enum.Material.Metal,
			{ name = "R7PlazaLanternCap", mesh = "cone" })
		local core = P(g, Vector3.new(1.25, 1.45, 1.25),
			CFrame.new(lx, 7.35, 62), Color3.fromRGB(255, 206, 140),
			Enum.Material.Neon, { name = "R7PlazaLanternCore",
				shape = Enum.PartType.Ball, query = false, noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 205, 145)
		pl.Brightness = 1.1
		pl.Range = 30
		pl.Parent = core
	end
	sign(g, -2, 3.4, 52, 11, 3.4, 180, "QUICK ~5 MIN",
		"BIG ~35 MIN - finish % pays", Color3.fromRGB(96, 70, 30),
		Color3.fromRGB(255, 240, 210))
	box(g, 12.5, 0.35, 60.5, 3.2, 0.5, 1.6, C.woodDark,
		Enum.Material.Wood, -10, { name = "R7BootBrush", collide = true })
	for i = 0, 2 do
		box(g, 11.7 + i * 0.8, 0.85, 60.5, 0.18, 0.7, 1.3,
			Color3.fromRGB(196, 150, 84), Enum.Material.Fabric, -10,
			{ name = "R7BootBrushBristle", query = false })
	end
	P(g, Vector3.new(2.6, 2.2, 2.2),
		CFrame.new(21.5, 1.3, 60.5) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(52, 110, 66), Enum.Material.Metal,
		{ name = "R7LeafBin", shape = Enum.PartType.Cylinder, collide = true })
	P(g, Vector3.new(1.9, 0.7, 1.9), CFrame.new(21.5, 2.75, 60.5),
		Color3.fromRGB(196, 110, 38), Enum.Material.Ground,
		{ name = "R7LeafBinFill", shape = Enum.PartType.Ball, query = false })
	-- ROUND 7 detail wave 2 (verb/interior): nozzle display stand west
	-- of the plaza (gear you can see before you can afford it) +
	-- flower boxes under the florist/diner windows.
	box(g, -18, 2.2, 52, 1.1, 4.4, 1.1, C.woodDark, Enum.Material.Wood, 0,
		{ name = "R7NozzleStandPost", collide = true })
	box(g, -18, 4.7, 52, 7.6, 0.45, 1.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "R7NozzleStandBar", collide = true })
	for i, nc in ipairs({ Color3.fromRGB(220, 140, 52),
		Color3.fromRGB(80, 130, 200), Color3.fromRGB(200, 80, 60) }) do
		local nx = -20.4 + (i - 1) * 2.4
		P(g, Vector3.new(1.15, 2.3, 1.15), CFrame.new(nx, 3.4, 52),
			nc, Enum.Material.Metal, { name = "R7DisplayNozzle", mesh = "cone" })
		P(g, Vector3.new(0.5, 1.1, 0.5),
			CFrame.new(nx, 4.95, 52) * CFrame.Angles(0, 0, math.pi / 2),
			C.black, Enum.Material.Rubber,
			{ name = "R7DisplayNozzleGrip", shape = Enum.PartType.Cylinder, query = false })
	end
	sign(g, -18, 7.3, 52, 10, 3.0, 180, "NOZZLES",
		"fan - jet - turbo at the SHOP", Color3.fromRGB(96, 70, 30),
		Color3.fromRGB(255, 240, 210))
	for _, fx in ipairs({ -86, 86 }) do
		box(g, fx, 3.1, 47.5, 12, 1.5, 1.9, C.woodDark, Enum.Material.Wood, 0,
			{ name = "R7FlowerBox", collide = true })
		for i = 0, 4 do
			P(g, Vector3.new(1.7, 1.5, 1.7),
				CFrame.new(fx - 4.4 + i * 2.2, 4.35, 47.5),
				({ Color3.fromRGB(220, 160, 48), Color3.fromRGB(196, 84, 60),
					Color3.fromRGB(150, 90, 170) })[i % 3 + 1],
				Enum.Material.Grass, { name = "R7FlowerBloom",
					shape = Enum.PartType.Ball, query = false })
		end
	end
end

---------------------------------------------------------------- R9 SPAWN DENSITY
-- Spawn-eye critique: flat lawn foreground, blank sign backs, empty
-- horizon. Modeled props only (trees/lamps/benches/fence/beds/houses),
-- off the spawn->board path, no new lights. ~300 parts cap.
do
	local g = model(worldRoot, "SpawnDensityR9")
	local function bench(x, z, yaw)
		local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw), 0)
		for i = -1, 1 do LP(g, base, 0, 1.15, i * 0.62, 6.2, 0.28, 0.5, C.wood, Enum.Material.WoodPlanks, 0, 0, 0, { name = "R9BenchSlat", collide = true, shadow = true }) end
		for i = 0, 1 do LP(g, base, 0, 2.1 + i * 0.85, -1.05, 6.2, 0.55, 0.24, C.wood, Enum.Material.WoodPlanks, -12, 0, 0, { name = "R9BenchBack", shadow = true }) end
		for _, sx in ipairs({ -2.6, 2.6 }) do LP(g, base, sx, 0.55, 0, 0.45, 1.1, 1.7, C.black, Enum.Material.Metal, 0, 0, 0, { name = "R9BenchLeg", collide = true }) end
	end
	local function bed(x, z, w)
		box(g, x, 0.45, z, w, 0.9, 3.4, C.woodDark, Enum.Material.WoodPlanks, 0, { name = "R9BedFrame", collide = true, shadow = true })
		box(g, x, 0.95, z, w - 0.5, 0.25, 2.9, Color3.fromRGB(64, 46, 32), Enum.Material.Ground, 0, { name = "R9BedSoil", query = false })
		for i = 0, math.floor(w / 2.2) do makeBush(g, x - w / 2 + 1.4 + i * 2.2, z, 0.62, false) end
	end
	local function house(x, z, wall, roof)
		box(g, x, 5, z, 26, 10, 18, wall, Enum.Material.Brick, 0, { name = "R9HorizonHouse", collide = true, shadow = true })
		local base = CFrame.new(x, 0, z)
		LP(g, base, 0, 12.6, -4.6, 28, 0.7, 11.5, roof, Enum.Material.WoodPlanks, 32, 0, 0, { name = "R9Roof", shadow = true })
		LP(g, base, 0, 12.6, 4.6, 28, 0.7, 11.5, roof, Enum.Material.WoodPlanks, -32, 0, 0, { name = "R9Roof", shadow = true })
		box(g, x + 8, 14.5, z, 2.2, 5, 2.2, C.concreteDark, Enum.Material.Brick, 0, { name = "R9Chimney", shadow = true })
		for _, wx in ipairs({ -8, 0, 8 }) do
			box(g, x + wx, 5.6, z + 9.15, 3.4, 4.2, 0.3, Color3.fromRGB(255, 226, 160), Enum.Material.Glass, 0, { name = "R9Window", query = false, refl = 0.3 })
			box(g, x + wx, 8.0, z + 9.2, 4.0, 0.4, 0.4, C.white, Enum.Material.Wood, 0, { name = "R9WindowTrim", query = false })
		end
		box(g, x, 3.2, z + 9.15, 3.6, 6.4, 0.35, C.woodDark, Enum.Material.Wood, 0, { name = "R9Door", query = false })
	end
	for _, t in ipairs({ { -19, 74, 1.25, false }, { 21, 76, 1.15, false }, { -36, 62, 1.35, true },
		{ 38, 64, 1.3, false }, { -27, 34, 1.1, false }, { 30, 30, 1.2, true },
		{ -52, 88, 1.4, false }, { 54, 90, 1.35, true } }) do makeTree(g, t[1], t[2], t[3], t[4]) end
	for _, l in ipairs({ { -11, 66, -1 }, { 12, 66, -1 }, { -11, 44, 1 }, { 26, 44, 1 } }) do makeStreetlight(g, l[1], l[2], l[3]) end
	bench(-15, 70, 25); bench(17, 72, -25); bench(-16, 40, 90)
	bed(-24, 56, 13); bed(33, 58, 11); bed(-8, 86, 16); bed(14, 88, 14)
	for x = -44, 44, 4 do -- picket fence south, gap at centre path
		if math.abs(x) > 7 then
			box(g, x, 1.7, 102, 0.55, 3.4, 0.28, C.white, Enum.Material.WoodPlanks, 0, { name = "R9Picket", collide = true, shadow = true })
			box(g, x, 3.55, 102, 0.7, 0.35, 0.34, C.white, Enum.Material.Wood, 0, { name = "R9PicketCap", query = false })
		end
	end
	for _, ry in ipairs({ 1.1, 2.5 }) do
		box(g, -26, ry, 101.8, 36, 0.32, 0.2, C.white, Enum.Material.Wood, 0, { name = "R9FenceRail", query = false })
		box(g, 26, ry, 101.8, 36, 0.32, 0.2, C.white, Enum.Material.Wood, 0, { name = "R9FenceRail", query = false })
	end
	for _, c in ipairs({ { -31, 70 }, { -28.6, 70.4 }, { 42, 74 } }) do
		box(g, c[1], 1.3, c[2], 2.6, 2.6, 2.6, C.wood, Enum.Material.WoodPlanks, 12, { name = "R9Crate", collide = true, shadow = true })
		box(g, c[1], 1.3, c[2], 2.75, 0.45, 2.75, C.woodDark, Enum.Material.Wood, 12, { name = "R9CrateBand", query = false })
	end
	house(-118, -172, Color3.fromRGB(226, 204, 178), Color3.fromRGB(150, 74, 52))
	house(-38, -178, Color3.fromRGB(206, 218, 228), Color3.fromRGB(70, 86, 110))
	house(44, -174, Color3.fromRGB(232, 220, 196), Color3.fromRGB(96, 120, 74))
	house(124, -170, Color3.fromRGB(220, 196, 188), Color3.fromRGB(120, 66, 60))
end


do -- R9 iter2: bag cluster + rake rack + signpost in spawn frame
	local g = model(worldRoot, "SpawnDensityR9b")
	for i, b in ipairs({ { -9, 63 }, { -7.2, 64.5 }, { -8.2, 62 } }) do
		P(g, Vector3.new(1.9, 2.6, 1.9), CFrame.new(b[1], 1.3, b[2]),
			Color3.fromRGB(196, 140, 74), Enum.Material.Fabric, { name = "R9LeafBag", shape = Enum.PartType.Ball, collide = true, shadow = true })
		P(g, Vector3.new(0.7, 0.8, 0.7), CFrame.new(b[1], 2.85, b[2]),
			Color3.fromRGB(160, 108, 54), Enum.Material.Fabric, { name = "R9BagTie", shape = Enum.PartType.Ball, query = false })
	end
	for i = 0, 3 do
		local rx = 10.5 + i * 1.1
		box(g, rx, 3.4, 63.5, 0.24, 6.8, 0.24, C.woodDark, Enum.Material.Wood, 0, { name = "R9RakeHandle", shadow = true })
		box(g, rx, 6.9, 63.5, 1.5, 0.24, 0.24, C.metal, Enum.Material.Metal, 0, { name = "R9RakeHead", query = false })
	end
end


buildHub()
hubAutumnDecor()
setupLighting()

---------------------------------------------------------------- ROUND 7 SEASONAL DECOR
-- First season: autumn harvest festival ("autumn_festival"). Flag OFF
-- default: nothing builds until CONFIG.Seasonal.Enabled or the
-- Workspace SeasonalEvent attribute names a known event. Hub-only,
-- detailed-not-blocky (garland arch, striped market stall, bunting,
-- scarecrow, corn bundles), capped at CONFIG.Seasonal.DecorCap (300)
-- colliding masses off the spawn path.
-- destroys the whole folder (cleanup proof in harness_r7). Other
-- known events (spring_cleanup) are pay-only this round.
local R7 = { folder = nil, parts = 0, builtFor = nil }
R7.known = { autumn_festival = true, spring_cleanup = true }
R7.decorEvent = "autumn_festival"
R7.decorEvents = { autumn_festival = true, spring_cleanup = true } -- r8 second season
R7.payEvents = { autumn_festival = true } -- spring_cleanup decor-only now, no pay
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
	local rust = Color3.fromRGB(168, 72, 30)
	local gold = Color3.fromRGB(212, 168, 84)
	local olive = Color3.fromRGB(96, 128, 62)
	local cream = Color3.fromRGB(238, 230, 214)
	local pumpkinC = Color3.fromRGB(214, 116, 36)
	local leafCols = { Color3.fromRGB(196, 110, 38), rust,
		Color3.fromRGB(220, 150, 48), gold }
	local function ball(x, y, z, sx, sy, sz, color, material, name, opts)
		opts = opts or {}
		opts.name = name
		opts.shape = Enum.PartType.Ball
		if opts.query == nil then opts.query = false end
		return P(g, Vector3.new(sx, sy, sz), CFrame.new(x, y, z),
			color, material, opts)
	end
	local function pumpkin(x, y, z, s, name)
		ball(x, y, z, s, s * 0.82, s, pumpkinC, Enum.Material.Ground,
			name or "SeasonalPumpkin", { query = true, collide = s > 2.4 })
		P(g, Vector3.new(0.75, 0.34, 0.34),
			CFrame.new(x, y + s * 0.48, z) * CFrame.Angles(0, 0, math.rad(72)),
			Color3.fromRGB(74, 96, 44), Enum.Material.Wood,
			{ name = "SeasonalPumpkinStem", shape = Enum.PartType.Cylinder, query = false })
	end
	local function hayBale(x, y, z, yaw)
		local bale = P(g, Vector3.new(3.6, 3.1, 3.1),
			CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), math.pi / 2),
			Color3.fromRGB(216, 182, 96), Enum.Material.Ground,
			{ name = "SeasonalHayBale", shape = Enum.PartType.Cylinder, collide = true })
		for _, off in ipairs({ -1.1, 1.1 }) do
			P(g, Vector3.new(0.22, 3.24, 3.24),
				CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), 0)
					* CFrame.new(off, 0, 0) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(150, 116, 62), Enum.Material.Fabric,
				{ name = "SeasonalHayTwine", shape = Enum.PartType.Cylinder, query = false })
		end
		return bale
	end
	-- garland arch over the board path (posts off the walk line)
	for _, px in ipairs({ -4, 20 }) do
		P(g, Vector3.new(11, 0.8, 0.8),
			CFrame.new(px, 5.5, 42) * CFrame.Angles(0, 0, math.pi / 2),
			C.woodDark, Enum.Material.Wood,
			{ name = "SeasonalArchPost", shape = Enum.PartType.Cylinder, collide = true })
		ball(px, 11.3, 42, 1.5, 1.2, 1.5, gold, Enum.Material.Metal,
			"SeasonalArchCap", { query = true })
	end
	box(g, 8, 11.1, 42, 26, 0.85, 0.85, C.woodDark, Enum.Material.Wood, 0,
		{ name = "SeasonalArchBeam", collide = true })
	for i = 0, 15 do
		local t = i / 15
		local sag = math.sin(t * math.pi) * 1.7
		ball(-3 + t * 22, 10.55 - sag, 42, 2.0, 1.45, 1.7,
			leafCols[i % 4 + 1], Enum.Material.Ground, "SeasonalArchGarland")
	end
	for i = 0, 2 do
		local lx = 2 + i * 6
		box(g, lx, 8.35, 42, 1.15, 1.55, 1.15, Color3.fromRGB(52, 48, 44),
			Enum.Material.Metal, 0, { name = "SeasonalArchLantern", query = false })
		ball(lx, 8.35, 42, 0.75, 1.0, 0.75, warm, Enum.Material.Neon,
			"SeasonalArchLanternCore", { noJitter = true })
	end
	local archLight = Instance.new("PointLight")
	archLight.Color = Color3.fromRGB(255, 205, 145)
	archLight.Brightness = 1.2
	archLight.Range = 40
	archLight.Parent = g:FindFirstChild("SeasonalArchLanternCore", true)
	sign(g, 8, 13.4, 42, 15, 3.4, 180, "HARVEST FESTIVAL",
		"+10% job pay this season", Color3.fromRGB(96, 52, 30),
		Color3.fromRGB(255, 240, 210))
	-- harvest market stall west lawn (-40, 8), facing +Z
	local sx, sz = -40, 8
	for _, off in ipairs({ { -7, -3.5 }, { 7, -3.5 }, { -7, 3.5 }, { 7, 3.5 } }) do
		box(g, sx + off[1], 4.6, sz + off[2], 0.65, 9.2, 0.65,
			C.woodDark, Enum.Material.Wood, 0,
			{ name = "SeasonalStallPost", collide = true })
	end
	box(g, sx, 2.1, sz + 2.6, 15, 4.2, 2.6, C.wood,
		Enum.Material.WoodPlanks, 0, { name = "SeasonalStallCounter", collide = true })
	box(g, sx, 4.45, sz + 2.6, 15.8, 0.5, 3.4, C.woodDark,
		Enum.Material.Wood, 0, { name = "SeasonalStallCounterTop" })
	box(g, sx, 5.6, sz - 3.2, 14, 0.4, 1.8, C.woodDark,
		Enum.Material.Wood, 0, { name = "SeasonalStallShelf" })
	for i = 0, 6 do
		P(g, Vector3.new(2.35, 1.6, 9.6),
			CFrame.new(sx - 7.05 + i * 2.35, 10.3, sz + 0.4)
				* CFrame.Angles(math.rad(-16), math.pi, 0),
			i % 2 == 0 and rust or cream, Enum.Material.Fabric,
			{ name = "SeasonalStallAwning", wedge = true })
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(g, sx + sgn * 7.4, 3.4, sz, 0.4, 6.8, 7.6,
			Color3.fromRGB(170, 90, 50), Enum.Material.WoodPlanks, 0,
			{ name = "SeasonalStallSide", collide = true })
	end
	for i = 1, 3 do
		local cx = sx - 5 + (i - 1) * 5
		box(g, cx, 5.35, sz + 2.6, 4.2, 1.3, 3.0,
			Color3.fromRGB(146, 108, 72), Enum.Material.WoodPlanks, i * 7,
			{ name = "SeasonalStallCrate", collide = true })
		pumpkin(cx - 1, 6.6, sz + 2.6, 1.9)
		pumpkin(cx + 1.1, 6.45, sz + 2.9, 1.55)
	end
	for i = 0, 1 do
		local bx = sx - 3.4 + i * 6.8
		P(g, Vector3.new(1.7, 3.4, 3.4),
			CFrame.new(bx, 6.55, sz - 3.2) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(150, 104, 60), Enum.Material.Wood,
			{ name = "SeasonalAppleBasket", shape = Enum.PartType.Cylinder })
		for j = 0, 3 do
			ball(bx - 0.8 + (j % 2) * 1.6, 7.55, sz - 3.9 + math.floor(j / 2) * 1.4,
				0.85, 0.85, 0.85,
				j % 2 == 0 and Color3.fromRGB(178, 52, 46)
					or Color3.fromRGB(140, 178, 72),
				Enum.Material.SmoothPlastic, "SeasonalApple")
		end
	end
	hayBale(sx - 10.5, 1.65, sz + 3, 18)
	hayBale(sx + 10.5, 1.65, sz + 2, -24)
	hayBale(sx + 10.5, 4.6, sz + 2, 8)
	-- r7 render critique: bare awning edge -> leaf garland; add
	-- glowing pumpkin lanterns + cider barrel by the counter
	for i = 0, 8 do
		ball(sx - 6.8 + i * 1.7, 9.15 - math.sin(i / 8 * math.pi) * 0.55,
			sz + 4.55, 1.55, 1.05, 1.0, leafCols[i % 4 + 1],
			Enum.Material.Ground, "SeasonalStallGarland")
	end
	for i = 0, 1 do
		local lx = sx - 6.4 + i * 12.8
		pumpkin(lx, 5.55, sz + 4.1, 1.8, "SeasonalPumpkinLantern")
		ball(lx, 5.55, sz + 4.95, 0.85, 0.6, 0.3, warm, Enum.Material.Neon,
			"SeasonalPumpkinLanternGlow", { noJitter = true })
	end
	P(g, Vector3.new(4.4, 3.3, 3.3),
		CFrame.new(sx + 10.8, 2.2, sz - 2.5) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(128, 88, 54), Enum.Material.WoodPlanks,
		{ name = "SeasonalCiderBarrel", shape = Enum.PartType.Cylinder, collide = true })
	for _, by in ipairs({ 0.9, 3.5 }) do
		P(g, Vector3.new(0.3, 3.45, 3.45),
			CFrame.new(sx + 10.8, by, sz - 2.5) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(52, 48, 44), Enum.Material.Metal,
			{ name = "SeasonalBarrelBand", shape = Enum.PartType.Cylinder, query = false })
	end
	sign(g, sx, 12.6, sz + 4.6, 13, 3.4, 180, "HARVEST MARKET",
		"pumpkins - apples - cider", Color3.fromRGB(96, 52, 30),
		Color3.fromRGB(255, 240, 210))
	-- bunting poles + flag swags around the board plaza
	local poles = { { -18, 64 }, { 36, 64 }, { -18, 38 }, { 36, 38 } }
	for _, p in ipairs(poles) do
		P(g, Vector3.new(12, 0.7, 0.7),
			CFrame.new(p[1], 6, p[2]) * CFrame.Angles(0, 0, math.pi / 2),
			C.woodDark, Enum.Material.Wood,
			{ name = "SeasonalBuntingPole", shape = Enum.PartType.Cylinder, collide = true })
		ball(p[1], 12.35, p[2], 1.1, 1.1, 1.1, gold, Enum.Material.Metal,
			"SeasonalBuntingFinial", { query = true })
	end
	local flagCols = { rust, gold, olive, cream }
	local function bunting(x1, z1, x2, z2, seed)
		local prev = nil
		for i = 0, 7 do
			local t = i / 7
			local sag = math.sin(t * math.pi) * 2.4
			local pos = Vector3.new(x1 + (x2 - x1) * t, 11.8 - sag,
				z1 + (z2 - z1) * t)
			if prev then
				local mid = (prev + pos) / 2
				P(g, Vector3.new((pos - prev).Magnitude, 0.09, 0.09),
					CFrame.lookAt(mid, pos) * CFrame.Angles(0, math.pi / 2, 0),
					Color3.fromRGB(70, 58, 44), Enum.Material.Fabric,
					{ name = "SeasonalBuntingWire", query = false })
			end
			if i > 0 and i < 7 then
				local yaw = math.atan2(-(z2 - z1), x2 - x1)
				P(g, Vector3.new(1.7, 2.2, 0.14),
					CFrame.new(pos.X, pos.Y - 1.15, pos.Z)
						* CFrame.Angles(math.pi, -yaw, 0),
					flagCols[(i + seed) % 4 + 1], Enum.Material.Fabric,
					{ name = "SeasonalBuntingFlag", wedge = true, query = false })
			end
			prev = pos
		end
	end
	bunting(-18, 64, 36, 64, 0)
	bunting(-18, 38, 36, 38, 1)
	bunting(-18, 38, -18, 64, 2)
	-- scarecrow west of the wheelbarrow (-48, 52)
	local cx, cz = -48, 52
	P(g, Vector3.new(8.6, 0.55, 0.55),
		CFrame.new(cx, 4.3, cz) * CFrame.Angles(0, 0, math.pi / 2),
		C.woodDark, Enum.Material.Wood,
		{ name = "SeasonalScarecrowPost", shape = Enum.PartType.Cylinder, collide = true })
	box(g, cx, 6.9, cz, 7.4, 0.45, 0.45, C.woodDark, Enum.Material.Wood, 0,
		{ name = "SeasonalScarecrowArm", collide = true })
	P(g, Vector3.new(3.1, 4.3, 1.7), CFrame.new(cx, 5.6, cz),
		Color3.fromRGB(168, 72, 44), Enum.Material.Fabric,
		{ name = "SeasonalScarecrowShirt", wedge = true, collide = true })
	ball(cx, 8.6, cz, 1.9, 2.0, 1.9, Color3.fromRGB(216, 192, 150),
		Enum.Material.Fabric, "SeasonalScarecrowHead", { query = true })
	P(g, Vector3.new(0.28, 4.4, 4.4),
		CFrame.new(cx, 9.55, cz) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(216, 182, 96), Enum.Material.Ground,
		{ name = "SeasonalScarecrowHatBrim", shape = Enum.PartType.Cylinder, query = false })
	P(g, Vector3.new(2.3, 1.9, 2.3), CFrame.new(cx, 10.4, cz),
		Color3.fromRGB(200, 164, 84), Enum.Material.Ground,
		{ name = "SeasonalScarecrowHat", mesh = "cone", query = false })
	box(g, cx, 7.55, cz + 0.75, 2.3, 0.8, 0.5, gold, Enum.Material.Fabric, 0,
		{ name = "SeasonalScarecrowScarf", query = false })
	for _, sgn in ipairs({ -1, 1 }) do
		P(g, Vector3.new(1.5, 2.0, 1.5), CFrame.new(cx + sgn * 3.9, 6.7, cz),
			Color3.fromRGB(216, 182, 96), Enum.Material.Ground,
			{ name = "SeasonalScarecrowStrawHand", mesh = "cone", query = false })
		P(g, Vector3.new(1.3, 1.7, 1.3), CFrame.new(cx + sgn * 0.9, 2.6, cz),
			Color3.fromRGB(216, 182, 96), Enum.Material.Ground,
			{ name = "SeasonalScarecrowStrawFoot", mesh = "cone", query = false })
	end
	for i = 0, 2 do
		ball(cx, 6.6 - i * 1.05, cz + 0.92, 0.34, 0.34, 0.34,
			Color3.fromRGB(52, 44, 38), Enum.Material.SmoothPlastic,
			"SeasonalScarecrowButton")
	end
	box(g, cx + 0.85, 4.7, cz + 0.88, 1.0, 1.0, 0.16, olive,
		Enum.Material.Fabric, 14, { name = "SeasonalScarecrowPatch", query = false })
	hayBale(cx + 4.6, 1.65, cz + 2.4, 30)
	pumpkin(cx - 3.6, 1.15, cz + 2.8, 2.7)
	pumpkin(cx - 5.6, 0.85, cz + 1.2, 2.0)
	-- corn-stalk bundles flanking the board approach
	for _, bx in ipairs({ 8, 26 }) do
		for i = 0, 4 do
			local lean = (i - 2) * 0.09
			P(g, Vector3.new(8.4, 0.34, 0.34),
				CFrame.new(bx + (i % 3 - 1) * 0.55, 4.2, 63 + (i % 2) * 0.6)
					* CFrame.Angles(lean, 0, math.pi / 2 + lean),
				Color3.fromRGB(188, 158, 84), Enum.Material.Ground,
				{ name = "SeasonalCornStalk", shape = Enum.PartType.Cylinder, query = false })
		end
		for i = 0, 3 do
			P(g, Vector3.new(0.5, 3.4, 1.15),
				CFrame.new(bx + (i - 1.5) * 0.8, 5.6 + (i % 2) * 1.3, 63.3)
					* CFrame.Angles(math.rad(38), i * 1.7, 0),
				Color3.fromRGB(168, 150, 76), Enum.Material.Grass,
				{ name = "SeasonalCornLeaf", wedge = true, query = false })
		end
		for i = 0, 1 do
			ball(bx - 0.7 + i * 1.4, 4.6 + i * 1.2, 63.9, 0.72, 1.7, 0.72,
				Color3.fromRGB(232, 192, 72), Enum.Material.Ground,
				"SeasonalCornCob")
		end
		P(g, Vector3.new(0.5, 1.9, 1.9),
			CFrame.new(bx, 2.2, 63.3) * CFrame.Angles(0, 0, math.pi / 2),
			rust, Enum.Material.Fabric,
			{ name = "SeasonalCornTwine", shape = Enum.PartType.Cylinder, query = false })
	end
	-- pumpkin cluster east of the board
	box(g, 30, 0.8, 60, 7.5, 1.6, 5.5, Color3.fromRGB(146, 108, 72),
		Enum.Material.WoodPlanks, -8, { name = "SeasonalPumpkinCrate", collide = true })
	pumpkin(27.8, 2.6, 59.4, 2.9)
	pumpkin(30.4, 2.45, 60.6, 2.5)
	pumpkin(32.6, 2.3, 59.2, 2.2)
	pumpkin(29.2, 4.6, 60, 2.0)
	pumpkin(34.6, 1.05, 62.4, 2.5)
	hayBale(36.5, 1.65, 57.5, -14)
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
			CONFIG.logFallbackOnce("seasonal-decor-cap", string.format("[LeafBlower] seasonal decor parts=%d over cap %d",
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
	local gearCur = (tiers.pressure or 0) + (tiers.tank or 0)
		+ (tiers.hose or 0)
		+ (owned.jet and 1 or 0) + (owned.turbo and 1 or 0)
		+ (owned.surface and 1 or 0) + (owned.rake and 1 or 0)
		+ (owned.vacuum and 1 or 0)
	local nozzleCur = 1 + (owned.jet and 1 or 0)
		+ (owned.turbo and 1 or 0) + (owned.surface and 1 or 0)
		+ (owned.vacuum and 1 or 0)
	local defs = {
		{ "first_shift", "First Shift", "Finish 1 job", "*", jobs, 1 },
		{ "regular", "Regular Crew", "Finish 3 jobs", "*", jobs, 3 },
		{ "pro", "Pro", "Finish 6 jobs", "*", jobs, 6 },
		{ "veteran", "Veteran", "Finish 10 jobs", "*", jobs, 10 },
		{ "foreman", "Foreman", "Finish 16 jobs", "*", jobs, 16 },
		{ "legend", "Leaf Legend", "Finish 25 jobs", "T", jobs, 25 },
		{ "harvest", "Harvest Crew", "Finish 40 jobs", "T", jobs, 40 },
		{ "canopy", "Canopy Crew", "Finish 60 jobs", "T", jobs, 60 },
		{ "eternal", "Eternal Autumn", "Finish 100 jobs", "T", jobs, 100 },
		{ "level5", "Seasoned", "Reach level 5", "^", d.level or 1, 5 },
		{ "level10", "Old Hand", "Reach level 10", "^", d.level or 1, 10 },
		{ "level20", "Autumnproof", "Reach level 20", "^", d.level or 1, 20 },
		{ "jet", "Wet-Work Hand", "Own the Jet nozzle", "#",
			owned.jet and 1 or 0, 1 },
		{ "rake", "Rake Hand", "Own the rake", "#",
			owned.rake and 1 or 0, 1 },
		{ "nozzles", "Full Nozzle Rack", "Own all 5 nozzles", "#",
			nozzleCur, 5 },
		{ "gear_half", "Half Kitted", "Collect 8 gear upgrades", "#",
			gearCur, 8 },
		{ "prestige1", "Second Autumn", "Prestige once", "P",
			d.prestige or 0, 1 },
		{ "prestige5", "Five Autumns", "Prestige 5 times", "P",
			d.prestige or 0, 5 },
		{ "coins5k", "Leaf Bank", "Hold 5,000 coins", "$",
			d.coins or 0, 5000 },
		{ "coins20k", "Harvest Bank", "Hold 20,000 coins", "$",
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
			{ name = "Gear collection", cur = gearCur, goal = 16 }, -- max obtainable: 11 tiers + 5 owned
			{ name = "Nozzle rack", cur = nozzleCur, goal = 5 },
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


-- Trophy hall south of the leaderboard plaza (205, 118), entry
-- facing north to the fountain. Enterable interior: trophy
-- shelves with named plaques, glass nozzle/gear cases, reading
-- nook, banners. Display only; prompt opens achievements panel.
do
	local before = partCount
	local hall = model(worldRoot, "TrophyHall")
	local hx, hz = 205, 118
	local function Z(d) return hz - d end -- front = -Z (north)
	local function ball(x, y, z, sx, sy, sz, color, material, opts)
		opts = opts or {}
		opts.shape = Enum.PartType.Ball
		if opts.query == nil then opts.query = false end
		return box(hall, x, y, z, sx, sy, sz, color, material, 0, opts)
	end
	local wallC = Color3.fromRGB(168, 124, 84)
	local trimC = Color3.fromRGB(84, 62, 40)
	local gold = Color3.fromRGB(212, 168, 84)
	box(hall, hx, 0.3, hz, 46, 0.6, 32, Color3.fromRGB(158, 122, 88),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "HallFloor" })
	for tx = -4, 4 do
		box(hall, hx + tx * 5.1, 0.63, hz, 0.2, 0.05, 31,
			Color3.fromRGB(122, 92, 64), Enum.Material.Wood, 0,
			{ query = false, shadow = false, name = "HallFloorSeam" })
	end
	box(hall, hx, 0.68, Z(4), 12, 0.1, 22, Color3.fromRGB(120, 64, 44),
		Enum.Material.Fabric, 0, { query = false, name = "HallRug" })
	for i = 0, 5 do
		box(hall, hx - 5 + i * 2, 0.74, Z(4), 0.9, 0.05, 22,
			Color3.fromRGB(216, 170, 96), Enum.Material.Fabric, 0,
			{ query = false, shadow = false, name = "HallRugStripe" })
	end
	box(hall, hx, 10, Z(-15.4), 46, 20, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "HallBackWall" })
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 22.4, 10, hz, 1.2, 20, 32, wallC,
			Enum.Material.Brick, 0, { collide = true, name = "HallSideWall" })
		box(hall, hx + sgn * 21.6, 3, hz, 0.35, 6, 31, trimC,
			Enum.Material.WoodPlanks, 0, { name = "HallWainscot" })
	end
	box(hall, hx, 16.5, Z(15.4), 46, 7, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "HallHeader" })
	box(hall, hx, 1, Z(15.4), 46, 2, 1.2, wallC,
		Enum.Material.Brick, 0, { collide = true, name = "HallSill" })
	for _, px in ipairs({ -20, -13, -6.2, 6.2, 13, 20 }) do
		box(hall, hx + px, 7.5, Z(15.4), 2.6, 11, 1.2, wallC,
			Enum.Material.Brick, 0, { collide = true, name = "HallPier" })
	end
	for _, wx in ipairs({ -16.5, -9.6, 9.6, 16.5 }) do
		box(hall, hx + wx, 7.5, Z(15.4), 4.2, 11, 0.3,
			Color3.fromRGB(255, 220, 170), Enum.Material.Glass, 0,
			{ transp = 0.35, query = false, name = "HallWindow" })
		box(hall, hx + wx, 7.5, Z(15.7), 0.35, 11, 0.35, trimC,
			Enum.Material.Wood, 0, { query = false, name = "HallMullion" })
		ball(hx + wx, 2.3, Z(16.1), 4.6, 0.8, 1.3,
			Color3.fromRGB(196, 110, 38), Enum.Material.Ground,
			{ name = "HallSillLeaves" })
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 4.6, 6, Z(14.2), 4.4, 12, 0.4,
			Color3.fromRGB(96, 68, 44), Enum.Material.Wood, sgn * -38,
			{ collide = true, name = "HallDoor" })
		ball(hx + sgn * 6.4, 6, Z(15.9), 0.5, 0.5, 0.5, gold,
			Enum.Material.Metal, { name = "HallDoorKnob" })
	end
	box(hall, hx, 20.4, hz, 46, 0.9, 32, Color3.fromRGB(110, 88, 68),
		Enum.Material.WoodPlanks, 0, { collide = true, name = "HallCeiling" })
	for bx = -18, 18, 12 do
		box(hall, hx + bx, 19.4, hz, 1.3, 1.1, 31, trimC,
			Enum.Material.Wood, 0, { name = "HallBeam" })
	end
	P(hall, Vector3.new(50, 7, 36),
		CFrame.new(hx, 24.4, hz) * CFrame.Angles(0, 0, 0),
		Color3.fromRGB(120, 72, 48), Enum.Material.Slate,
		{ wedge = true, collide = true, name = "HallRoof" })
	for i = 0, 6 do -- leaf litter mounds on the roof edge
		ball(hx - 19 + i * 6.3, 26.9 - math.abs(i - 3) * 0.3, Z(6),
			7.2, 1.3, 9, Color3.fromRGB(176, 96, 40),
			Enum.Material.Ground, { name = "HallRoofLeaves" })
	end
	sign(hall, hx, 17.6, Z(16.4), 30, 4.6, 0, "TROPHY HALL",
		"crew achievements + collections - display only",
		Color3.fromRGB(120, 84, 44), Color3.fromRGB(255, 240, 210))
	local plaqueNames = { "FIRST SHIFT", "PRO", "VETERAN", "FOREMAN",
		"LEGEND", "HARVEST", "CANOPY", "ETERNAL", "NOZZLES",
		"PRESTIGE" }
	for shelf = 0, 2 do
		local sy = 4.2 + shelf * 4.6
		box(hall, hx, sy, Z(-13.6), 36, 0.5, 2.6, trimC,
			Enum.Material.Wood, 0, { collide = true, name = "HallShelf" })
		for i = 0, 4 do
			local cx = hx - 14.4 + i * 7.2
			local tc = shelf == 2 and gold
				or shelf == 1 and Color3.fromRGB(210, 214, 220)
				or Color3.fromRGB(196, 130, 80)
			local cup = box(hall, cx, sy + 1.9, Z(-13.6), 1.9, 2.4, 1.9,
				tc, Enum.Material.Metal, 0,
				{ mesh = "cone", name = "HallTrophy", refl = 0.4 })
			cup.CFrame = cup.CFrame * CFrame.Angles(math.pi, 0, 0)
			box(hall, cx, sy + 0.65, Z(-13.6), 0.55, 0.9, 0.55, tc,
				Enum.Material.Metal, 0, { name = "HallTrophyStem" })
			for _, sgn in ipairs({ -1, 1 }) do
				ball(cx + sgn * 1.15, sy + 2.1, Z(-13.6),
					0.5, 1.1, 0.5, tc, Enum.Material.Metal,
					{ name = "HallTrophyHandle" })
			end
			if shelf < 2 then
				sign(hall, cx, sy - 1.15, Z(-14.6), 6.4, 1.5, 180,
					plaqueNames[shelf * 5 + i + 1], nil,
					Color3.fromRGB(60, 44, 30),
					Color3.fromRGB(255, 240, 210))
			end
		end
	end
	-- glass collection cases: nozzle cones / rake / vacuum tank
	for ci, cx in ipairs({ hx - 16, hx, hx + 16 }) do
		box(hall, cx, 1.6, Z(2), 9, 3.2, 4.4, trimC,
			Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "HallCaseBase" })
		box(hall, cx, 5.6, Z(2), 9, 4.8, 4.4,
			Color3.fromRGB(196, 224, 238), Enum.Material.Glass, 0,
			{ transp = 0.55, query = false, name = "HallCaseGlass" })
		box(hall, cx, 8.2, Z(2), 9.4, 0.4, 4.8, gold,
			Enum.Material.Metal, 0, { name = "HallCaseTrim" })
		if ci == 1 then -- nozzle cone trio
			for ni = 0, 2 do
				local cone = box(hall, cx - 2.4 + ni * 2.4, 5.2, Z(2),
					1.7, 3.4, 1.7,
					({ Color3.fromRGB(70, 150, 220),
						Color3.fromRGB(240, 170, 40),
						Color3.fromRGB(196, 60, 52) })[ni + 1],
					Enum.Material.Metal, 0,
					{ mesh = "cone", query = false, name = "HallCaseNozzle" })
			end
		elseif ci == 2 then -- rake silhouette
			box(hall, cx, 5.6, Z(2), 0.35, 5.8, 0.35,
				Color3.fromRGB(140, 100, 60), Enum.Material.Wood, 0,
				{ query = false, name = "HallCaseRakeHandle" })
			box(hall, cx, 3.4, Z(2.3), 3.6, 0.4, 0.4,
				Color3.fromRGB(90, 96, 104), Enum.Material.Metal, 0,
				{ query = false, name = "HallCaseRakeHead" })
			for ti = 0, 4 do
				box(hall, cx - 1.5 + ti * 0.75, 2.9, Z(2.3), 0.18, 0.9, 0.18,
					Color3.fromRGB(90, 96, 104), Enum.Material.Metal, 0,
					{ query = false, shadow = false, name = "HallCaseRakeTine" })
			end
		else -- vacuum tank + hose coil
			box(hall, cx - 1.2, 5.4, Z(2), 3.4, 4.4, 3.4,
				Color3.fromRGB(70, 150, 220), Enum.Material.Metal, 0,
				{ shape = Enum.PartType.Cylinder, query = false,
					name = "HallCaseTank" })
			ball(cx + 2.2, 5, Z(2), 2.6, 2.6, 1.1,
				Color3.fromRGB(52, 54, 58), Enum.Material.Rubber,
				{ name = "HallCaseHose" })
		end
		sign(hall, cx, 9.6, Z(4.6), 8.6, 1.6, 0,
			({ "NOZZLES", "RAKE", "VACUUM" })[ci], nil,
			Color3.fromRGB(60, 44, 30), Color3.fromRGB(255, 240, 210))
	end
	-- reading nook west wall: armchair blobs, lamp, book stack
	ball(hx - 18.6, 2.2, Z(-6), 5.4, 3.2, 5,
		Color3.fromRGB(120, 84, 60), Enum.Material.Fabric,
		{ query = true, collide = true, name = "HallArmchair" })
	ball(hx - 20.2, 5.2, Z(-6), 2.2, 5.6, 5.2,
		Color3.fromRGB(110, 76, 54), Enum.Material.Fabric,
		{ name = "HallArmchairBack" })
	box(hall, hx - 18.6, 1.1, Z(-11), 3.4, 2.2, 3.4, trimC,
		Enum.Material.WoodPlanks, 0,
		{ collide = true, name = "HallSideTable" })
	for bi = 0, 2 do
		box(hall, hx - 18.6, 2.5 + bi * 0.55, Z(-11), 2.2, 0.5, 1.7,
			({ Color3.fromRGB(150, 64, 56), Color3.fromRGB(52, 92, 140),
				Color3.fromRGB(84, 130, 74) })[bi + 1],
			Enum.Material.Fabric, bi * 17,
			{ query = false, name = "HallBook" })
	end
	for _, bx in ipairs({ hx - 12, hx + 12 }) do
		box(hall, bx, 1.7, Z(10), 10, 0.4, 2.6,
			Color3.fromRGB(120, 90, 62), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "HallBench" })
		for _, sgn in ipairs({ -1, 1 }) do
			box(hall, bx + sgn * 4.2, 0.85, Z(10), 0.6, 1.7, 2.4,
				Color3.fromRGB(52, 54, 58), Enum.Material.Metal, 0,
				{ collide = true, name = "HallBenchLeg" })
		end
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 19, 13.5, Z(-14.4), 5.4, 9, 0.3,
			sgn < 0 and Color3.fromRGB(150, 72, 36)
				or Color3.fromRGB(84, 110, 66),
			Enum.Material.Fabric, 0, { query = false, name = "HallBanner" })
		P(hall, Vector3.new(2.6, 2.6, 0.3),
			CFrame.new(hx + sgn * 19, 15.2, Z(-14.1))
				* CFrame.Angles(0, 0, math.rad(45)),
			gold, Enum.Material.Neon,
			{ wedge = true, query = false, shadow = false,
				name = "HallBannerStar", noJitter = true })
	end
	for _, lx in ipairs({ hx - 12, hx + 12 }) do
		box(hall, lx, 17.8, Z(2), 0.22, 4.4, 0.22,
			Color3.fromRGB(40, 42, 48), Enum.Material.Metal, 0,
			{ query = false, name = "HallPendantCord" })
		local bulb = ball(lx, 15.2, Z(2), 1.3, 1.3, 1.3,
			Color3.fromRGB(255, 220, 160), Enum.Material.Neon,
			{ shadow = false, name = "HallPendantBulb", noJitter = true })
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 212, 150)
		pl.Brightness = 1.25
		pl.Range = 40
		pl.Parent = bulb
	end
	-- approach path north to the fountain plaza + lanterns/planters
	box(hall, hx, 0.18, Z(27), 10, 0.35, 22, C.concrete,
		Enum.Material.Concrete, 0, { collide = true, name = "HallPath" })
	for i = 0, 4 do
		box(hall, hx, 0.38, Z(18 + i * 4.6), 10, 0.06, 0.4,
			C.concreteDark, Enum.Material.Concrete, 0,
			{ query = false, shadow = false, name = "HallPathJoint" })
	end
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 7, 2.6, Z(24), 0.4, 5.2, 0.4,
			Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ collide = true, name = "HallLanternPost" })
		box(hall, hx + sgn * 7, 5.6, Z(24), 1.2, 1.4, 1.2,
			Color3.fromRGB(255, 206, 120), Enum.Material.Neon, 0,
			{ query = false, name = "HallLantern" })
		ball(hx + sgn * 13, 1.4, Z(20), 5.6, 2.8, 5.6,
			Color3.fromRGB(96, 128, 62), Enum.Material.Grass,
			{ name = "HallPlanterBush" })
		for fi = 0, 3 do
			ball(hx + sgn * 13 + (fi % 2 - 0.5) * 3, 2.9,
				Z(20) + (math.floor(fi / 2) - 0.5) * 3, 0.9, 0.9, 0.9,
				Color3.fromRGB(232, 150, 170), Enum.Material.SmoothPlastic,
				{ name = "HallPlanterFlower" })
		end
	end
	-- r8 detail wave 2 (render critique: flat facade/roof slab,
	-- plain path/lawn): stone base, pilasters, fascia, door
	-- canopy, mullions, leaf-shape stepping stones + flower border
	box(hall, hx, 1.1, Z(16.1), 46.4, 2.2, 0.5,
		Color3.fromRGB(150, 148, 142), Enum.Material.Concrete, 0,
		{ name = "HallBaseCourse" })
	for _, sgn in ipairs({ -1, 1 }) do
		box(hall, hx + sgn * 22.2, 10, Z(15.9), 1.6, 20, 0.7, trimC,
			Enum.Material.Wood, 0, { name = "HallPilaster" })
		box(hall, hx + sgn * 22.2, 19.6, Z(15.9), 2.2, 1.1, 0.9, gold,
			Enum.Material.Metal, 0, { name = "HallPilasterCap" })
	end
	box(hall, hx, 20.9, Z(17.4), 50, 1.1, 0.6, trimC,
		Enum.Material.Wood, 0, { name = "HallFascia" })
	P(hall, Vector3.new(15, 2.2, 6.5),
		CFrame.new(hx, 13.6, Z(18.6)),
		Color3.fromRGB(120, 72, 48), Enum.Material.Slate,
		{ wedge = true, name = "HallDoorCanopy" })
	ball(hx, 14.7, Z(18.2), 12, 0.9, 4.4,
		Color3.fromRGB(176, 96, 40), Enum.Material.Ground,
		{ name = "HallCanopyLeaves" })
	for _, wx in ipairs({ -16.5, -9.6, 9.6, 16.5 }) do
		box(hall, hx + wx, 7.5, Z(15.75), 4.2, 0.35, 0.3, trimC,
			Enum.Material.Wood, 0, { query = false, name = "HallMullionH" })
	end
	for i = 0, 3 do -- leaf stepping stones + border flowers
		ball(hx + (i % 2 == 0 and -2.2 or 2.2), 0.42, Z(21 + i * 4.4),
			3.2, 0.35, 2.2, Color3.fromRGB(196, 110, 38),
			Enum.Material.Ground, { name = "HallLeafStone" })
		for _, sgn in ipairs({ -1, 1 }) do
			ball(hx + sgn * 6.4, 0.9, Z(20 + i * 4.6), 1.5, 1.3, 1.5,
				i % 2 == 0 and Color3.fromRGB(232, 150, 170)
					or Color3.fromRGB(240, 200, 70),
				Enum.Material.SmoothPlastic, { name = "HallPathFlower" })
		end
	end
	addPrompt(promptAnchor(hall, hx, 3, Z(19), "TrophyHallPrompt"),
		"Trophy hall", "Achievements", function(player)
			R.OpenPanel:FireClient(player, "trophies")
		end, { teleport = true })
	R8.hallParts = partCount - before
end

-- Second-season decor: spring_cleanup (decor-only, NO pay).
-- Blossom arch, seedling stall, tulip beds, birdhouses, compost
-- bins, watering cans. Same cap/toggle rules as autumn_festival.
function R7.buildSecond(g)
	local cream = Color3.fromRGB(238, 230, 214)
	local bark = Color3.fromRGB(96, 74, 52)
	local budPink = Color3.fromRGB(232, 168, 190)
	local budWhite = Color3.fromRGB(248, 240, 238)
	local leafGreen = Color3.fromRGB(96, 150, 84)
	local function ball(x, y, z, sx, sy, sz, color, material, name, opts)
		opts = opts or {}
		opts.name = name
		opts.shape = Enum.PartType.Ball
		if opts.query == nil then opts.query = false end
		return P(g, Vector3.new(sx, sy, sz), CFrame.new(x, y, z),
			color, material, opts)
	end
	-- blossom arch over the board path (same pitch as harvest arch)
	for _, px in ipairs({ -4, 20 }) do
		P(g, Vector3.new(11, 0.8, 0.8),
			CFrame.new(px, 5.5, 42) * CFrame.Angles(0, 0, math.pi / 2),
			bark, Enum.Material.Wood,
			{ name = "SeasonalArchPost", shape = Enum.PartType.Cylinder,
				collide = true })
		ball(px, 11.3, 42, 1.6, 1.3, 1.6, budPink, Enum.Material.Grass,
			"SeasonalArchCap", { query = true })
	end
	box(g, 8, 11.1, 42, 26, 0.85, 0.85, bark, Enum.Material.Wood, 0,
		{ name = "SeasonalArchBeam", collide = true })
	for i = 0, 15 do
		local t = i / 15
		local sag = math.sin(t * math.pi) * 1.7
		ball(-3 + t * 22, 10.55 - sag, 42, 2.6, 1.9, 2.1,
			i % 2 == 0 and budPink or budWhite, Enum.Material.Grass,
			"SeasonalArchBlossom")
	end
	for i = 0, 2 do
		local lx = 2 + i * 6
		box(g, lx, 8.35, 42, 1.15, 1.55, 1.15, Color3.fromRGB(52, 48, 44),
			Enum.Material.Metal, 0, { name = "SeasonalArchLantern", query = false })
		ball(lx, 8.35, 42, 0.75, 1.0, 0.75, Color3.fromRGB(255, 220, 160),
			Enum.Material.Neon, "SeasonalArchLanternCore",
			{ noJitter = true })
	end
	local archLight = Instance.new("PointLight")
	archLight.Color = Color3.fromRGB(255, 214, 170)
	archLight.Brightness = 1.1
	archLight.Range = 40
	archLight.Parent = g:FindFirstChild("SeasonalArchLanternCore", true)
	sign(g, 8, 13.4, 42, 16, 3.4, 180, "SPRING CLEANUP",
		"seedlings + first tulips", Color3.fromRGB(84, 110, 66),
		Color3.fromRGB(248, 244, 228))
	-- seedling stall west lawn (same pitch as harvest stall)
	local sx, sz = -40, 8
	for _, off in ipairs({ { -7, -3.5 }, { 7, -3.5 }, { -7, 3.5 }, { 7, 3.5 } }) do
		box(g, sx + off[1], 4.6, sz + off[2], 0.65, 9.2, 0.65,
			C.woodDark, Enum.Material.Wood, 0,
			{ name = "SeasonalStallPost", collide = true })
	end
	box(g, sx, 2.1, sz + 2.6, 15, 4.2, 2.6, C.wood,
		Enum.Material.WoodPlanks, 0,
		{ name = "SeasonalStallCounter", collide = true })
	box(g, sx, 4.45, sz + 2.6, 15.8, 0.5, 3.4, C.woodDark,
		Enum.Material.Wood, 0, { name = "SeasonalStallCounterTop" })
	box(g, sx, 5.6, sz - 3.2, 14, 0.4, 1.8, C.woodDark,
		Enum.Material.Wood, 0, { name = "SeasonalStallShelf" })
	for i = 0, 6 do
		P(g, Vector3.new(2.35, 1.6, 9.6),
			CFrame.new(sx - 7.05 + i * 2.35, 10.3, sz + 0.4)
				* CFrame.Angles(math.rad(-16), math.pi, 0),
			i % 2 == 0 and leafGreen or cream, Enum.Material.Fabric,
			{ name = "SeasonalStallAwning", wedge = true })
	end
	for tray = 0, 2 do -- seedling trays: soil + sprout blobs
		local tx = sx - 4.8 + tray * 4.8
		box(g, tx, 4.95, sz + 2.6, 4.2, 0.55, 2.6,
			Color3.fromRGB(70, 54, 40), Enum.Material.Ground, 0,
			{ query = false, name = "SeasonalSeedTray" })
		for si = 0, 5 do
			ball(tx - 1.6 + (si % 3) * 1.6, 5.65,
				sz + 2 + math.floor(si / 3) * 1.2, 0.95, 0.85, 0.95,
				si % 2 == 0 and leafGreen or Color3.fromRGB(130, 190, 100),
				Enum.Material.Grass, "SeasonalSprout")
		end
	end
	for i = 0, 3 do -- terracotta pots on the shelf
		box(g, sx - 5.4 + i * 3.6, 6.5, sz - 3.2, 1.7, 1.5, 1.7,
			Color3.fromRGB(176, 96, 64), Enum.Material.Brick, 0,
			{ shape = Enum.PartType.Cylinder, query = false,
				name = "SeasonalPot" })
		ball(sx - 5.4 + i * 3.6, 7.6, sz - 3.2, 1.5, 1.1, 1.5,
			i % 2 == 0 and budPink or leafGreen, Enum.Material.Grass,
			"SeasonalPotPlant")
	end
	for i = 0, 1 do -- watering cans beside the stall
		local cx = sx + 10.5
		box(g, cx, 1.3, sz - 2 + i * 4.4, 2.6, 2.6, 2.6,
			Color3.fromRGB(96, 150, 120), Enum.Material.Metal, 0,
			{ shape = Enum.PartType.Cylinder, collide = true,
				name = "SeasonalWateringCan" })
		box(g, cx + 1.9, 1.9, sz - 2 + i * 4.4, 2.2, 0.45, 0.45,
			Color3.fromRGB(80, 128, 102), Enum.Material.Metal, 0,
			{ query = false, name = "SeasonalCanSpout" })
	end
	sign(g, sx, 12.4, sz + 4.6, 14, 3.2, 180, "SEEDLINGS",
		"plant a row, clear a yard", Color3.fromRGB(84, 110, 66),
		Color3.fromRGB(248, 244, 228))
	-- tulip beds flanking paths: stems + cup flowers, mulch discs
	local tulipCols = { Color3.fromRGB(216, 84, 96),
		Color3.fromRGB(240, 200, 70), budPink, budWhite }
	local rng8 = Random.new(88002)
	for _, bed in ipairs({ { -16, 34 }, { 32, 34 }, { -16, -24 }, { 32, -24 } }) do
		ball(bed[1], 0.45, bed[2], 11, 0.9, 6,
			Color3.fromRGB(92, 72, 52), Enum.Material.Ground,
			"SeasonalTulipBed")
		for i = 1, 14 do
			local fx = bed[1] + rng8:NextNumber(-4.6, 4.6)
			local fz = bed[2] + rng8:NextNumber(-2.2, 2.2)
			box(g, fx, 1.3, fz, 0.16, 1.5, 0.16, leafGreen,
				Enum.Material.Grass, rng8:NextNumber(0, 180),
				{ query = false, shadow = false, name = "SeasonalTulipStem" })
			ball(fx, 2.5, fz, 1.2, 1.45, 1.2, tulipCols[i % 4 + 1],
				Enum.Material.SmoothPlastic, "SeasonalTulip")
		end
	end
	-- birdhouses on poles + compost bins near the park path
	for _, bp in ipairs({ { -58, 44 }, { 58, 44 }, { -58, -44 } }) do
		box(g, bp[1], 4.5, bp[2], 0.45, 9, 0.45, bark,
			Enum.Material.Wood, 0,
			{ shape = Enum.PartType.Cylinder, collide = true,
				name = "SeasonalBirdhousePole" })
		box(g, bp[1], 10, bp[2], 2.6, 3, 2.6,
			Color3.fromRGB(150, 110, 72), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "SeasonalBirdhouse" })
		P(g, Vector3.new(3.4, 1.6, 3.4),
			CFrame.new(bp[1], 12.2, bp[2]),
			Color3.fromRGB(120, 72, 48), Enum.Material.Slate,
			{ wedge = true, name = "SeasonalBirdhouseRoof" })
		ball(bp[1], 10.4, bp[2] + 1.35, 0.85, 0.85, 0.3,
			Color3.fromRGB(40, 34, 28), Enum.Material.SmoothPlastic,
			"SeasonalBirdhouseHole")
	end
	for i = 0, 2 do
		box(g, 52, 2, -34 + i * 5.4, 4.4, 4, 4.4,
			Color3.fromRGB(84, 110, 66), Enum.Material.WoodPlanks, 0,
			{ collide = true, name = "SeasonalCompostBin" })
		ball(52, 4.3, -34 + i * 5.4, 4, 0.9, 4,
			Color3.fromRGB(96, 128, 62), Enum.Material.Grass,
			"SeasonalCompostTop")
	end
end

-- Day/night + weather loop. OFF default: lighting stays at the
-- authored autumn-afternoon values and nothing moves. ON: clock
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
	Lighting.Ambient = lerpC(Color3.fromRGB(76, 74, 88),
		base.ambient, sun)
	Lighting.OutdoorAmbient = lerpC(Color3.fromRGB(68, 70, 86),
		base.outdoor, sun)
	Lighting.FogColor = lerpC(Color3.fromRGB(104, 104, 128),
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

---------------------------------------------------------------- QUICK-JOB SET PIECES (v4.1)
-- ALL quick-tier geometry lives in this one section and only builds when
-- CONFIG.EnabledTiers.quick is true (see CONFIG for tier removal). The
-- quick JOB_DEFS at the end of JOB_DEFS describe leaf on this geometry
-- (plus a few pre-existing props: yellow coupe + driveway, deco fence,
-- mailbox, hoop). Removing the quick tier = flip the flag; this whole
-- section then never runs and the map is exactly v4 again.
-- Every prompt goes through addPrompt/makeMovable, which distance-validate
-- the triggering player server-side (HRP within 16 studs).

-- Swing gate: hinge at (hx, hz), gate extends `len` studs toward
-- (dirX, dirZ) (axis-aligned unit). Boards at the given heights.
local function makeSwingGate(parent, hx, hz, len, dirX, dirZ, color, boardYs, objectText, toastText)
	local parts, offsets = {}, {}
	local hingeCF = CFrame.new(hx + OFF.x, 0, hz + OFF.z) -- gate parts build offset via P
	local alongX = dirX ~= 0
	for _, by in ipairs(boardYs) do
		local cx, cz = hx + dirX * len / 2, hz + dirZ * len / 2
		local p = box(parent, cx, by, cz, alongX and len or 0.32, 0.85, alongX and 0.32 or len,
			color, Enum.Material.WoodPlanks, 0, { name = "QuickGateBoard", collide = true, shadow = true })
		table.insert(parts, p)
		table.insert(offsets, CFrame.new(dirX * len / 2, by, dirZ * len / 2))
	end
	-- diagonal brace + latch at the free end
	local bx, bz = hx + dirX * len / 2, hz + dirZ * len / 2
	local brace = box(parent, bx, boardYs[2] or 2, bz, alongX and len * 0.95 or 0.2, 0.6, alongX and 0.2 or len * 0.95,
		C.woodDark, Enum.Material.Wood, 0, { name = "QuickGateBrace", collide = true })
	local braceCF = CFrame.new(dirX * len / 2, boardYs[2] or 2, dirZ * len / 2)
		* (alongX and CFrame.Angles(0, 0, math.rad(24)) or CFrame.Angles(math.rad(24), 0, 0))
	brace.CFrame = hingeCF * braceCF
	table.insert(parts, brace)
	table.insert(offsets, braceCF)
	local latch = box(parent, hx + dirX * (len - 0.4), (boardYs[2] or 2) + 0.6, hz + dirZ * (len - 0.4),
		0.5, 0.35, 0.5, C.black, Enum.Material.Metal, 0, { name = "QuickGateLatch" })
	table.insert(parts, latch)
	table.insert(offsets, CFrame.new(dirX * (len - 0.4), (boardYs[2] or 2) + 0.6, dirZ * (len - 0.4)))
	-- hinge post
	box(parent, hx, 2.2, hz, 0.6, 4.4, 0.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "QuickGatePost", collide = true, shadow = true })
	local open, angle = false, 0
	addPrompt(promptAnchor(parent, bx, 3, bz, "QuickGatePrompt"), "Open / close gate", objectText,
		function(player)
			open = not open
			local target = open and math.rad(100) or 0
			local from = angle
			task.spawn(function()
				for i = 1, 10 do
					angle = from + (target - from) * i / 10
					for j, p in ipairs(parts) do
						if p.Parent then p.CFrame = hingeCF * CFrame.Angles(0, angle, 0) * offsets[j] end
					end
					task.wait(0.03)
				end
			end)
			if toast then toast(player, toastText) end
		end)
end

-- Low rail fence run (playground / pool): posts + two rails, axis-aligned.
local function quickRailFence(parent, x1, z1, x2, z2, color)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	if len < 0.5 then return end
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	for _, ry in ipairs({ 1.1, 2.5, 3.3 }) do
		LP(parent, base, 0, ry, 0, 0.22, ry == 3.3 and 0.35 or 0.3, len, color, Enum.Material.Metal, 0, 0, 0,
			{ name = "QuickFenceRail", collide = true })
	end
	local n = math.max(1, math.floor(len / 6))
	for i = 0, n do
		LP(parent, base, 0, 1.8, -len / 2 + len * i / n, 0.4, 3.6, 0.4, color, Enum.Material.Metal, 0, 0, 0,
			{ name = "QuickFencePost", collide = true, shadow = true })
	end
end

-- 1. Car Detail props on the N3 driveway (yellow coupe + driveway already
-- exist at 55.5,-33): movable bins on the west edge, bucket, cones, cart.
local function buildQuickCarDetail()
	local q = model(world, "QuickCarDetail")
	local binParts = { promptAnchor(q, 50.8, 4.6, -25.8, "QuickBinsPrompt") }
	for i, binColor in ipairs({ Color3.fromRGB(70, 74, 80), Color3.fromRGB(52, 110, 180) }) do
		local bz = -24 - (i - 1) * 3.6
		table.insert(binParts, box(q, 50.8, 2.1, bz, 2.5, 4.2, 2.5, binColor, Enum.Material.Plastic, 0,
			{ name = "QuickBin", collide = true, shadow = true }))
		table.insert(binParts, box(q, 50.8, 4.35, bz, 2.7, 0.35, 2.7, C.black, Enum.Material.Plastic, 0,
			{ name = "QuickBinLid" }))
	end
	makeMovable(q, binParts, Vector3.new(-5.5, 0, 0), "Slide bins aside", "Trash bins",
		"Bins slid aside - wet-stained pad underneath.")
	-- wash bucket + suds, traffic cones, detailing cart
	P(q, Vector3.new(1.7, 1.9, 1.9), CFrame.new(60.5, 0.85, -27.5) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(220, 70, 60), Enum.Material.Plastic, { name = "WashBucket", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(q, Vector3.new(0.4, 1.7, 1.7), CFrame.new(60.5, 1.75, -27.5) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(245, 248, 255), Enum.Material.SmoothPlastic, { name = "BucketSuds", shape = Enum.PartType.Cylinder, query = false })
	for _, cp in ipairs({ { 49.8, -38 }, { 61, -22 } }) do
		P(q, Vector3.new(1.5, 2.2, 1.5), CFrame.new(cp[1], 1.1, cp[2]),
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true, shadow = true })
		box(q, cp[1], 0.12, cp[2], 1.7, 0.24, 1.7, Color3.fromRGB(240, 110, 40), Enum.Material.Plastic)
	end
	box(q, 60.8, 1.6, -36.5, 2.6, 2.6, 3.6, Color3.fromRGB(52, 92, 140), Enum.Material.Metal, 0,
		{ name = "DetailCart", collide = true, shadow = true })
	box(q, 60.8, 3.05, -36.5, 2.9, 0.3, 3.9, C.woodDark, Enum.Material.Wood, 0, { name = "DetailCartTop" })
	for i = 0, 2 do
		P(q, Vector3.new(0.55, 1.1, 0.55), CFrame.new(60.2 + i * 0.7, 3.75, -37.4) * CFrame.Angles(0, 0, math.rad(90)),
			({ Color3.fromRGB(240, 160, 60), Color3.fromRGB(90, 200, 120), Color3.fromRGB(120, 200, 240) })[i + 1],
			Enum.Material.Plastic, { name = "DetailBottle", shape = Enum.PartType.Cylinder })
	end
end

-- 2. Playground Cleanup: narrow community lot in the south gap between
-- deco houses S3 (x<=47) and S4's garage (x>=60). Mat x48.5..59.5,
-- z41..79; entry path + picnic area z28..41. Flag pole at (48,40) and
-- tree at (76,40) stay clear of the fence.
local function buildQuickPlayground()
	local ox, oz = OFF.x, OFF.z
	local q = model(world, "QuickPlayground")
	local cx = 54
	-- rubber mat + colored tile strips
	box(q, cx, 0.22, 60, 11, 0.44, 38, Color3.fromRGB(74, 96, 120), Enum.Material.Rubber, 0,
		{ name = "PlayMat", collide = true })
	for i = 0, 5 do
		box(q, cx, 0.47, 44.5 + i * 6.2, 10.6, 0.06, 2.6,
			({ Color3.fromRGB(200, 90, 80), Color3.fromRGB(240, 190, 80), Color3.fromRGB(90, 170, 110) })[i % 3 + 1],
			Enum.Material.Rubber, 0, { name = "PlayMatTile", query = false })
	end
	-- entry path slab (Extras) + bike rack
	box(q, cx, 0.18, 34.5, 9, 0.36, 13, C.concrete, Enum.Material.Concrete, 0,
		{ name = "PlayPath", collide = true })
	for i = 0, 3 do
		P(q, Vector3.new(2.6, 0.3, 0.3), CFrame.new(57.8, 1.3, 30.5 + i * 1.6) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "BikeRack", shape = Enum.PartType.Cylinder, collide = true })
	end
	-- perimeter low fence + openable front gate (gap x51.5..56.5 at z=41)
	local fenceC = Color3.fromRGB(52, 120, 170)
	quickRailFence(q, 48.5, 41, 48.5, 79, fenceC)
	quickRailFence(q, 59.5, 41, 59.5, 79, fenceC)
	quickRailFence(q, 48.5, 79, 59.5, 79, fenceC)
	quickRailFence(q, 48.5, 41, 51.5, 41, fenceC)
	quickRailFence(q, 56.5, 41, 59.5, 41, fenceC)
	makeSwingGate(q, 51.5, 41, 5, 1, 0, fenceC, { 0.9, 1.9, 2.9 }, "Playground gate",
		"Gate swung - mind the muddy mat inside.")
	for _, px in ipairs({ 49.5, 58.5 }) do
		box(q, px, 2.8, 40.6, 0.45, 5.6, 0.45, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	sign(q, cx, 5.6, 40.6, 11, 2.4, 0, "MAPLE PLAYGROUND", "please keep it clean", Color3.fromRGB(52, 120, 170), C.white)
	-- slide structure (north end): platform, ladder, chute, canopy
	local slideC = Color3.fromRGB(230, 90, 70)
	for _, px in ipairs({ 50, 55 }) do
		for _, pz in ipairs({ 44, 49 }) do
			box(q, px, 2.6, pz, 0.55, 5.2, 0.55, C.metal, Enum.Material.Metal, 0,
				{ name = "SlidePost", collide = true, shadow = true })
		end
	end
	box(q, 52.5, 5.3, 46.5, 6, 0.45, 6, Color3.fromRGB(240, 190, 80), Enum.Material.Metal, 0,
		{ name = "SlidePlatform", collide = true, shadow = true })
	for i = 0, 4 do -- ladder rungs on the north face
		box(q, 52.5, 0.9 + i * 1.05, 43.4, 2.6, 0.28, 0.28, C.metal, Enum.Material.Metal, 0, { name = "SlideLadderRung" })
	end
	for _, lx in ipairs({ 51.1, 53.9 }) do
		box(q, lx, 2.6, 43.4, 0.32, 5.2, 0.32, C.metal, Enum.Material.Metal, 0, { name = "SlideLadderRail", collide = true })
	end
	local chute = box(q, 52.5, 2.9, 53, 2.6, 0.35, 8.6, slideC, Enum.Material.Plastic, 0,
		{ name = "SlideChute", collide = true, shadow = true })
	chute.CFrame = CFrame.new(52.5 + ox, 2.9, 53 + oz) * CFrame.Angles(math.rad(32), 0, 0)
	for _, sx in ipairs({ -1.35, 1.35 }) do
		local lip = box(q, 52.5 + sx, 3.15, 53, 0.25, 0.8, 8.6, slideC, Enum.Material.Plastic, 0, { name = "SlideLip" })
		lip.CFrame = CFrame.new(52.5 + sx + ox, 3.15, 53 + oz) * CFrame.Angles(math.rad(32), 0, 0)
	end
	for _, px in ipairs({ 50, 55 }) do
		box(q, px, 7.4, 46.5, 0.4, 4.2, 0.4, C.metal, Enum.Material.Metal, 0, { name = "CanopyPost" })
	end
	local canopy = box(q, 52.5, 9.7, 46.5, 7, 0.35, 7, Color3.fromRGB(90, 170, 110), Enum.Material.Fabric, 0,
		{ name = "SlideCanopy", shadow = true })
	canopy.CFrame = CFrame.new(52.5 + ox, 9.7, 46.5 + oz) * CFrame.Angles(math.rad(10), 0, 0)
	-- swing frame (middle): A-legs, top bar, two swings
	for _, px in ipairs({ 49.6, 58.4 }) do
		for _, pz in ipairs({ 60.4, 65.6 }) do
			local leg = box(q, px, 3.9, pz, 0.4, 8.2, 0.4, C.metal, Enum.Material.Metal, 0,
				{ name = "SwingLeg", collide = true, shadow = true })
			leg.CFrame = CFrame.new(px + ox, 3.9, pz + (pz < 63 and 1.1 or -1.1) + oz) * CFrame.Angles(math.rad(pz < 63 and -16 or 16), 0, 0)
		end
	end
	P(q, Vector3.new(9.6, 0.45, 0.45), CFrame.new(cx, 7.7, 63),
		Color3.fromRGB(52, 120, 170), Enum.Material.Metal, { name = "SwingBar", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for _, sx in ipairs({ 51.8, 56.2 }) do
		for _, cz in ipairs({ -0.8, 0.8 }) do
			P(q, Vector3.new(5.4, 0.12, 0.12), CFrame.new(sx + cz, 5.0, 63) * CFrame.Angles(0, 0, math.rad(90)),
				C.black, Enum.Material.Metal, { name = "SwingChain", shape = Enum.PartType.Cylinder, query = false })
		end
		box(q, sx, 2.25, 63, 2.2, 0.3, 1.1, Color3.fromRGB(40, 44, 52), Enum.Material.Rubber, 0,
			{ name = "SwingSeat", collide = true, shadow = true })
	end
	-- climber (south end): posts + top bar grid + side rungs
	for _, px in ipairs({ 50.2, 57.8 }) do
		for _, pz in ipairs({ 70, 77 }) do
			box(q, px, 2.6, pz, 0.45, 5.2, 0.45, Color3.fromRGB(230, 140, 50), Enum.Material.Metal, 0,
				{ name = "ClimberPost", collide = true, shadow = true })
		end
	end
	for i = 0, 4 do
		P(q, Vector3.new(7.6, 0.3, 0.3), CFrame.new(cx, 5.3, 70.4 + i * 1.55),
			Color3.fromRGB(230, 140, 50), Enum.Material.Metal, { name = "ClimberBar", shape = Enum.PartType.Cylinder, collide = true })
	end
	for i = 0, 3 do
		box(q, 50.2, 1.1 + i * 1.25, 73.5, 0.28, 0.28, 7, C.metal, Enum.Material.Metal, 0, { name = "ClimberRung" })
		box(q, 57.8, 1.1 + i * 1.25, 73.5, 0.28, 0.28, 7, C.metal, Enum.Material.Metal, 0, { name = "ClimberRung" })
	end
	-- Extras: movable picnic table on the path + two benches
	local tableParts = { promptAnchor(q, 51.5, 3.4, 34.5, "QuickPicnicPrompt") }
	table.insert(tableParts, box(q, 51.5, 2.5, 34.5, 6, 0.35, 3.2, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "PicnicTop", collide = true, shadow = true }))
	for _, oz in ipairs({ -2.3, 2.3 }) do
		table.insert(tableParts, box(q, 51.5, 1.5, 34.5 + oz, 6, 0.3, 1.1, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "PicnicBench", collide = true }))
	end
	for _, ox in ipairs({ -2.4, 2.4 }) do
		table.insert(tableParts, box(q, 51.5 + ox, 1.25, 34.5, 0.4, 2.5, 5.6, C.woodDark, Enum.Material.Wood, 0,
			{ name = "PicnicLeg", collide = true }))
	end
	makeMovable(q, tableParts, Vector3.new(0, 0, -5), "Slide picnic table", "Picnic table",
		"Picnic table slid - crumbs and dry underneath.")
	for _, bz in ipairs({ 31.5, 37.5 }) do
		box(q, 57.6, 1.35, bz, 1.7, 0.35, 5.2, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "PlayBench", collide = true, shadow = true })
		box(q, 58.4, 2.5, bz, 0.3, 1.7, 5.2, C.wood, Enum.Material.WoodPlanks, 0, { name = "PlayBenchBack" })
		for _, oz in ipairs({ -2.1, 2.1 }) do
			box(q, 57.6, 0.65, bz + oz, 1.4, 1.3, 0.4, C.black, Enum.Material.Metal, 0, { name = "PlayBenchLeg" })
		end
	end
end

-- 3. Fence Line + Patio: patio slab behind the existing north deco picket
-- fence (78..106, z=-24), east of N4's walkway (x~84.5). New side fence
-- + gate at x=106.2 by the driveway; movable patio set on the slab.
local function buildQuickFencePatio()
	local q = model(world, "QuickFencePatio")
	box(q, 97, 0.26, -33.5, 18, 0.52, 15, Color3.fromRGB(206, 178, 150), Enum.Material.Concrete, 0,
		{ name = "QuickPatio", collide = true })
	for i = 1, 3 do
		box(q, 88 + i * 4.5, 0.55, -33.5, 0.3, 0.06, 15, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	-- side privacy fence with a gate gap z-31..-36 (gate swings to driveway)
	local fenceC = Color3.fromRGB(196, 196, 200)
	for _, seg in ipairs({ { -27.5, 7 }, { -39, 6 } }) do
		box(q, 106.2, 2.3, seg[1], 0.35, 4.6, seg[2], fenceC, Enum.Material.WoodPlanks, 0,
			{ name = "QuickSideFence", collide = true, shadow = true })
		box(q, 106.2, 4.75, seg[1], 0.55, 0.35, seg[2], C.woodDark, Enum.Material.Wood, 0, { name = "QuickSideFenceRail" })
	end
	makeSwingGate(q, 106.2, -31, 5, 0, -1, fenceC, { 1.2, 2.6, 4.0 }, "Patio side gate",
		"Side gate open - patio this way.")
	-- movable patio set (table, chairs, umbrella) - leaf underneath
	local setParts = { promptAnchor(q, 96, 3.6, -33.5, "QuickPatioSetPrompt") }
	table.insert(setParts, box(q, 96, 2.0, -33.5, 6.4, 0.4, 3.8, C.white, Enum.Material.SmoothPlastic, 0,
		{ name = "QuickPatioTable", collide = true, shadow = true }))
	for _, off in ipairs({ { -2.8, -1.5 }, { 2.8, -1.5 }, { -2.8, 1.5 }, { 2.8, 1.5 } }) do
		table.insert(setParts, box(q, 96 + off[1], 1.0, -33.5 + off[2], 0.4, 2.0, 0.4, C.metal, Enum.Material.Metal, 0,
			{ name = "QuickPatioTableLeg" }))
	end
	for _, off in ipairs({ { -4.6, 0 }, { 4.6, 0 }, { 0, -3.2 }, { 0, 3.2 } }) do
		table.insert(setParts, box(q, 96 + off[1], 1.35, -33.5 + off[2], 1.9, 0.3, 1.9,
			Color3.fromRGB(90, 140, 180), Enum.Material.Fabric, 0, { name = "QuickPatioChair", collide = true }))
		table.insert(setParts, box(q, 96 + off[1], 2.3, -33.5 + off[2] + (off[2] == 0 and 0 or (off[2] > 0 and 0.85 or -0.85)),
			1.9, 1.9, 0.3, Color3.fromRGB(90, 140, 180), Enum.Material.Fabric, 0, { name = "QuickPatioChairBack" }))
	end
	table.insert(setParts, P(q, Vector3.new(7.5, 0.35, 0.35), CFrame.new(96, 4.6, -33.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "QuickUmbrellaPole", shape = Enum.PartType.Cylinder }))
	table.insert(setParts, P(q, Vector3.new(8.5, 2.2, 8.5), CFrame.new(96, 8.6, -33.5),
		Color3.fromRGB(220, 90, 70), Enum.Material.Fabric, { name = "QuickUmbrella", mesh = "cone", shadow = true }))
	makeMovable(q, setParts, Vector3.new(-7, 0, 0), "Slide patio set", "Patio furniture",
		"Patio set slid aside - look at the leaf under there!")
	-- Extras props: planters along the fence, storage box, grill
	for _, px in ipairs({ 91, 101 }) do
		box(q, px, 1.0, -26.8, 6, 2.0, 2.2, Color3.fromRGB(150, 84, 56), Enum.Material.Brick, 0,
			{ name = "QuickPlanter", collide = true, shadow = true })
		makeBush(q, px, -26.8, 0.85, true)
	end
	box(q, 103.5, 1.6, -39.5, 5, 3.2, 2.6, Color3.fromRGB(110, 130, 110), Enum.Material.Plastic, 0,
		{ name = "QuickStorageBox", collide = true, shadow = true })
	box(q, 103.5, 3.35, -39.5, 5.3, 0.3, 2.9, Color3.fromRGB(90, 110, 90), Enum.Material.Plastic, 0,
		{ name = "QuickStorageLid" })
	P(q, Vector3.new(1.6, 2.6, 2.6), CFrame.new(89.5, 2.6, -39.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "QuickGrill", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for _, off in ipairs({ { -0.9, -0.9 }, { 0.9, -0.9 }, { -0.9, 0.9 }, { 0.9, 0.9 } }) do
		box(q, 89.5 + off[1], 0.9, -39.5 + off[2], 0.25, 1.8, 0.25, C.metal, Enum.Material.Metal, 0, { name = "QuickGrillLeg" })
	end
end

-- 4. Food Truck Pad Leaves: roadside pad between the shop lot (ends x=-130) and
-- the blue house lot fence (x=-112). Truck faces the road (serving side
-- south, z=-30.5); movable crates at the west end.
local function buildQuickFoodTruck()
	local ox, oz = OFF.x, OFF.z
	local q = model(world, "QuickFoodTruck")
	local cx, cz = -122.5, -34
	box(q, cx, 0.14, cz, 20, 0.28, 17, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "FoodTruckPad", collide = true })
	for i = 0, 2 do
		box(q, cx - 7 + i * 7, 0.31, cz + 6.8, 0.5, 0.06, 4.5, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	local bodyC = Color3.fromRGB(240, 140, 50)
	local trimC = Color3.fromRGB(160, 44, 44)
	-- cargo box body + roof + stripe
	box(q, cx - 1.5, 5.2, cz, 14, 7.6, 7, bodyC, Enum.Material.Metal, 0,
		{ name = "FoodTruckBody", collide = true, shadow = true })
	box(q, cx - 1.5, 9.25, cz, 14.6, 0.5, 7.6, C.white, Enum.Material.Metal, 0,
		{ name = "FoodTruckRoof", collide = true, shadow = true })
	box(q, cx - 1.5, 2.6, cz + 3.56, 14, 1.1, 0.14, trimC, Enum.Material.Metal, 0, { name = "FoodTruckStripe", query = false })
	box(q, cx - 1.5, 2.6, cz - 3.56, 14, 1.1, 0.14, trimC, Enum.Material.Metal, 0, { name = "FoodTruckStripe", query = false })
	-- serving window (south face) + counter + striped awning
	box(q, cx - 2.5, 6.2, cz + 3.55, 8.5, 3.4, 0.25, C.glass, Enum.Material.Glass, 0,
		{ name = "ServingWindow", transp = 0.3, collide = true })
	box(q, cx - 2.5, 4.35, cz + 4.3, 9.5, 0.35, 1.7, C.metal, Enum.Material.Metal, 0,
		{ name = "ServingCounter", collide = true, shadow = true })
	for i = 0, 5 do
		local awn = box(q, cx - 6.6 + i * 1.65, 8.6, cz + 4.6, 1.65, 0.22, 3.4,
			i % 2 == 0 and trimC or C.white, Enum.Material.Fabric, 0, { name = "FoodTruckAwning", shadow = true })
		awn.CFrame = CFrame.new(cx - 6.6 + i * 1.65 + ox, 8.6, cz + 4.6 + oz) * CFrame.Angles(math.rad(18), 0, 0)
	end
	sign(q, cx - 1.5, 11.2, cz + 3.2, 13, 2.6, 180, "TACO TRUCK", "tacos - burritos - elotes", trimC, C.white)
	box(q, cx - 6.5, 10.0, cz + 3.2, 0.4, 1.6, 0.4, C.metal, Enum.Material.Metal, 0, { name = "TruckSignPost" })
	box(q, cx + 3.5, 10.0, cz + 3.2, 0.4, 1.6, 0.4, C.metal, Enum.Material.Metal, 0, { name = "TruckSignPost" })
	-- cab at the east end
	box(q, cx + 7.3, 3.6, cz, 3.6, 4.6, 6.6, trimC, Enum.Material.Metal, 0,
		{ name = "FoodTruckCab", collide = true, shadow = true })
	box(q, cx + 8.6, 5.2, cz, 1.6, 2.2, 5.8, C.glass, Enum.Material.Glass, 0,
		{ name = "FoodTruckWindshield", transp = 0.1, refl = 0.55 })
	box(q, cx + 9.25, 1.6, cz, 0.5, 1.1, 6.4, C.metal, Enum.Material.Metal, 0, { name = "FoodTruckBumper" })
	for _, lz in ipairs({ -2.2, 2.2 }) do
		box(q, cx + 9.2, 2.9, cz + lz, 0.25, 0.8, 1.5, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, 0,
			{ name = "FoodTruckHeadlight" })
	end
	-- wheels + dry flaps + exhaust + propane tank (north side)
	for _, wx in ipairs({ cx - 5.5, cx + 6.8 }) do
		for _, wz in ipairs({ cz - 3.3, cz + 3.3 }) do
			P(q, Vector3.new(1.1, 3.2, 3.2), CFrame.new(wx, 1.6, wz) * CFrame.Angles(0, math.rad(90), 0),
				C.black, Enum.Material.Rubber, { name = "FoodTruckWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			P(q, Vector3.new(1.15, 1.6, 1.6), CFrame.new(wx, 1.6, wz) * CFrame.Angles(0, math.rad(90), 0),
				C.metal, Enum.Material.Metal, { name = "FoodTruckHub", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	P(q, Vector3.new(5.5, 1.6, 1.6), CFrame.new(cx - 6, 3.2, cz - 4.1) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "PropaneTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(q, Vector3.new(6.5, 0.5, 0.5), CFrame.new(cx + 5.2, 6.5, cz - 3.8) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "TruckExhaust", shape = Enum.PartType.Cylinder, shadow = true })
	-- rear doors (west face) with windows + handles
	for _, dz in ipairs({ -1.8, 1.8 }) do
		box(q, cx - 8.56, 5.0, cz + dz, 0.22, 6.8, 3.4, Color3.fromRGB(226, 120, 44), Enum.Material.Metal, 0,
			{ name = "FoodTruckRearDoor", collide = true })
		box(q, cx - 8.7, 7.2, cz + dz, 0.14, 2.0, 2.2, C.glass, Enum.Material.Glass, 0, { transp = 0.35 })
	end
	-- Extras: menu board by the serving side + movable crate stack
	box(q, cx + 4.6, 2.4, cz + 6.2, 0.5, 4.8, 0.5, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	sign(q, cx + 4.6, 5.9, cz + 6.2, 4.6, 4.4, 180, "MENU", "taco 3 - burrito 6\nelote 4 - soda 2", Color3.fromRGB(40, 44, 52), C.white)
	local crateParts = { promptAnchor(q, cx - 8.6, 6.4, cz + 5.6, "QuickCratesPrompt") }
	for i = 0, 2 do
		table.insert(crateParts, box(q, cx - 8.6, 1.1 + i * 2.1, cz + 5.6, 3.4, 2.0, 3.4, C.wood,
			Enum.Material.WoodPlanks, i * 13, { name = "QuickCrate", collide = true, shadow = true }))
	end
	makeMovable(q, crateParts, Vector3.new(0, 0, -6), "Slide crates aside", "Supply crates",
		"Crates slid aside - grease trap underneath.")
	-- grease barrel + traffic cone by the rear
	P(q, Vector3.new(3.4, 2.2, 2.2), CFrame.new(cx - 9.2, 1.7, cz - 5.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(70, 90, 120), Enum.Material.Metal, { name = "GreaseBarrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(q, Vector3.new(1.5, 2.2, 1.5), CFrame.new(cx + 9.6, 1.1, cz + 5.8),
		Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true, shadow = true })
end

-- 5. Pool Deck Only: community lap pool in the north gap between N3's
-- garage (x<=64) and N4 (x>=77). Deck x65.5..75.5, z-85..-40; entry
-- path z-39..-28 (tree at 74,-36 stays east of the path).
local function buildQuickPoolDeck()
	local offX, offZ = OFF.x, OFF.z
	local q = model(world, "QuickPoolDeck")
	local cx = 70.5
	box(q, 69.5, 0.18, -33.5, 6.5, 0.36, 11, C.concrete, Enum.Material.Concrete, 0,
		{ name = "PoolEntryPath", collide = true })
	-- deck slab + basin + water + coping ring
	box(q, cx, 0.3, -62.5, 10, 0.6, 45, Color3.fromRGB(220, 212, 198), Enum.Material.Concrete, 0,
		{ name = "PoolDeck", collide = true })
	box(q, cx, 0.45, -62.5, 6.6, 0.9, 33.6, Color3.fromRGB(180, 220, 235), Enum.Material.Concrete, 0,
		{ name = "PoolBasin", collide = true })
	box(q, cx, 0.72, -62.5, 6.0, 0.5, 33, Color3.fromRGB(70, 180, 235), Enum.Material.Glass, 0,
		{ name = "PoolWater", transp = 0.25 })
	for _, edge in ipairs({ { 0, -17.3, 7.6, 1.0 }, { 0, 17.3, 7.6, 1.0 }, { -3.8, 0, 1.0, 33.6 }, { 3.8, 0, 1.0, 33.6 } }) do
		box(q, cx + edge[1], 0.95, -62.5 + edge[2], edge[3], 0.5, edge[4], C.white, Enum.Material.Concrete, 0,
			{ name = "PoolCoping", collide = true, shadow = true })
	end
	-- lane line floats + pool ladder at the north end
	for i = 0, 7 do
		P(q, Vector3.new(0.8, 0.8, 0.8), CFrame.new(cx, 1.05, -48 - i * 4.2),
			i % 2 == 0 and Color3.fromRGB(220, 70, 60) or C.white, Enum.Material.Plastic,
			{ name = "LaneFloat", shape = Enum.PartType.Ball, query = false })
	end
	for _, lx in ipairs({ -1.2, 1.2 }) do
		P(q, Vector3.new(3.2, 0.3, 0.3), CFrame.new(cx + lx, 1.6, -44.6) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "PoolLadder", shape = Enum.PartType.Cylinder, collide = true })
	end
	box(q, cx, 3.1, -44.6, 2.7, 0.3, 0.3, C.metal, Enum.Material.Metal, 0, { name = "PoolLadderTop" })
	-- perimeter fence + front gate (gap x68..73 at z=-39)
	local fenceC = Color3.fromRGB(240, 240, 242)
	quickRailFence(q, 65, -39, 65, -86, fenceC)
	quickRailFence(q, 76, -39, 76, -86, fenceC)
	quickRailFence(q, 65, -86, 76, -86, fenceC)
	quickRailFence(q, 65, -39, 68, -39, fenceC)
	quickRailFence(q, 73, -39, 76, -39, fenceC)
	makeSwingGate(q, 68, -39, 5, 1, 0, fenceC, { 0.9, 1.9, 2.9 }, "Pool gate",
		"Pool gate open - deck's all yours.")
	for _, px in ipairs({ 66, 75 }) do
		box(q, px, 2.8, -38.6, 0.45, 5.6, 0.45, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	sign(q, cx, 5.6, -38.6, 11, 2.4, 180, "MAPLE POOL", "deck leaves wanted", Color3.fromRGB(30, 110, 160), C.white)
	-- movable lounge pair on the north deck end (leaf underneath)
	local loungeParts = { promptAnchor(q, cx, 3.4, -42.5, "QuickLoungePrompt") }
	for _, ox in ipairs({ -2.4, 2.4 }) do
		table.insert(loungeParts, box(q, cx + ox, 1.05, -42.5, 2.4, 0.35, 5.6, C.white, Enum.Material.Fabric, 0,
			{ name = "PoolLounge", collide = true, shadow = true }))
		local back = box(q, cx + ox, 2.0, -45.1, 2.4, 2.4, 0.35, Color3.fromRGB(90, 170, 220), Enum.Material.Fabric, 0,
			{ name = "PoolLoungeBack" })
		back.CFrame = CFrame.new(cx + ox + offX, 2.0, -45.1 + offZ) * CFrame.Angles(math.rad(-24), 0, 0)
		table.insert(loungeParts, back)
		for _, oz in ipairs({ -2.4, 2.4 }) do
			table.insert(loungeParts, box(q, cx + ox, 0.55, -42.5 + oz, 2.0, 0.7, 0.4, C.metal, Enum.Material.Metal, 0,
				{ name = "PoolLoungeLeg" }))
		end
	end
	makeMovable(q, loungeParts, Vector3.new(0, 0, 7.5), "Slide lounge chairs", "Lounge chairs",
		"Chairs wheeled out the gate - drift ring underneath.")
	-- Extras: umbrella + outdoor shower at the south end, planters
	P(q, Vector3.new(8.5, 0.35, 0.35), CFrame.new(74.6, 4.6, -82.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "PoolUmbrellaPole", shape = Enum.PartType.Cylinder, collide = true })
	P(q, Vector3.new(9, 2.4, 9), CFrame.new(74.6, 9.2, -82.5),
		Color3.fromRGB(90, 170, 220), Enum.Material.Fabric, { name = "PoolUmbrella", mesh = "cone", shadow = true })
	box(q, 66.4, 3.4, -83.5, 1.6, 6.8, 0.6, Color3.fromRGB(180, 220, 235), Enum.Material.Concrete, 0,
		{ name = "PoolShowerWall", collide = true, shadow = true })
	P(q, Vector3.new(0.35, 1.3, 1.3), CFrame.new(67.6, 6.9, -83.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "PoolShowerHead", shape = Enum.PartType.Cylinder })
	for _, pz in ipairs({ -50, -75 }) do
		box(q, 66.3, 1.0, pz, 1.8, 2.0, 4.5, Color3.fromRGB(150, 84, 56), Enum.Material.Brick, 0,
			{ name = "PoolPlanter", collide = true, shadow = true })
		makeBush(q, 66.3, pz, 0.8, true)
	end
end

-- 6. Equipment Shed + Pad: roadside at the farm edge west of the leaf
-- road (x293..307); crop rows start x330, windmill at (256,44), hay bale
-- at (268,52) -- pad x263..289, z27..47 clears all of them.
local function buildQuickShed()
	local ox, oz = OFF.x, OFF.z
	local q = model(world, "QuickShed")
	local cx, cz = 276, 41
	box(q, cx, 0.16, 37, 26, 0.32, 20, C.concrete, Enum.Material.Concrete, 0,
		{ name = "ShedPad", collide = true })
	for i = 1, 3 do
		box(q, cx - 13 + i * 6.5, 0.35, 37, 0.3, 0.06, 20, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	local shedC = Color3.fromRGB(120, 140, 110)
	box(q, cx, 0.5, cz, 15, 1.0, 11, C.concreteDark, Enum.Material.Concrete, 0,
		{ name = "ShedFoundation", collide = true })
	box(q, cx, 4.6, cz, 14, 8.2, 10, shedC, Enum.Material.WoodPlanks, 0,
		{ name = "EquipShed", collide = true, shadow = true })
	for x = cx - 6, cx + 6, 2.4 do -- vertical board lines, front
		box(q, x, 4.6, cz - 5.06, 0.2, 8.2, 0.1, Color3.fromRGB(100, 120, 92), Enum.Material.Wood, 0, { query = false })
	end
	-- gable roof slabs + ridge + stepped gable ends
	for _, s in ipairs({ -1, 1 }) do
		local slab = box(q, cx, 10.1, cz + s * 2.7, 15.4, 0.5, 6.6, Color3.fromRGB(84, 72, 64), Enum.Material.Slate, 0,
			{ name = "ShedRoofSlab", collide = true, shadow = true })
		slab.CFrame = CFrame.new(cx + ox, 10.1, cz + s * 2.7 + oz) * CFrame.Angles(math.rad(s * 28), 0, 0)
	end
	box(q, cx, 11.85, cz, 15.6, 0.5, 1.0, Color3.fromRGB(70, 60, 52), Enum.Material.Slate, 0, { name = "ShedRidge" })
	for _, sx in ipairs({ -1, 1 }) do
		box(q, cx + sx * 6.7, 9.6, cz, 0.6, 2.2, 7.5, shedC, Enum.Material.WoodPlanks, 0,
			{ name = "ShedGable", collide = true })
		box(q, cx + sx * 6.7, 11.0, cz, 0.6, 1.2, 4.0, shedC, Enum.Material.WoodPlanks, 0,
			{ name = "ShedGable2", collide = true })
	end
	-- double doors (south face) + X braces + window + sign
	for _, dx in ipairs({ -2.6, 2.6 }) do
		box(q, cx + dx, 4.0, cz - 5.18, 5.0, 7.4, 0.3, C.woodDark, Enum.Material.Wood, 0,
			{ name = "ShedDoor", collide = true, shadow = true })
		local brace = box(q, cx + dx, 4.0, cz - 5.4, 6.4, 0.7, 0.16, C.trim, Enum.Material.Wood, 0, { query = false })
		brace.CFrame = CFrame.new(cx + dx + ox, 4.0, cz - 5.4 + oz) * CFrame.Angles(0, 0, math.rad(dx < 0 and 48 or -48))
	end
	box(q, cx - 5.6, 6.2, cz - 5.15, 2.4, 2.4, 0.25, C.glass, Enum.Material.Glass, 0,
		{ name = "ShedWindow", transp = 0.3 })
	box(q, cx + 5.6, 6.2, cz - 5.15, 2.4, 2.4, 0.25, C.glass, Enum.Material.Glass, 0,
		{ name = "ShedWindow", transp = 0.3 })
	sign(q, cx, 8.6, cz - 5.45, 10, 1.9, 0, "EQUIPMENT", nil, Color3.fromRGB(90, 110, 82), C.white)
	-- workbench + tool rack on the pad front
	box(q, cx - 8.5, 2.2, 31.5, 6, 0.4, 2.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "Workbench", collide = true, shadow = true })
	for _, off in ipairs({ { -2.6, -1 }, { 2.6, -1 }, { -2.6, 1 }, { 2.6, 1 } }) do
		box(q, cx - 8.5 + off[1], 1.1, 31.5 + off[2], 0.4, 2.2, 0.4, C.woodDark, Enum.Material.Wood, 0,
			{ name = "WorkbenchLeg" })
	end
	for i = 0, 2 do
		P(q, Vector3.new(4.6, 0.16, 0.16), CFrame.new(cx - 10.6 + i * 1.1, 2.3, 29.6) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "ToolHandle", shape = Enum.PartType.Cylinder })
	end
	-- Extras: movable barrels (east pad edge), trough, crate stack
	local barrelParts = { promptAnchor(q, 286.5, 4.6, 33, "QuickBarrelsPrompt") }
	for i, bp in ipairs({ { 286.5, 30.5 }, { 286.5, 33.2 }, { 284.2, 31.8 } }) do
		table.insert(barrelParts, P(q, Vector3.new(3.5, 2.3, 2.3),
			CFrame.new(bp[1], 1.95, bp[2]) * CFrame.Angles(0, 0, math.rad(90)),
			({ Color3.fromRGB(70, 90, 120), Color3.fromRGB(160, 60, 50), Color3.fromRGB(90, 130, 80) })[i],
			Enum.Material.Metal, { name = "EquipBarrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true }))
	end
	makeMovable(q, barrelParts, Vector3.new(0, 0, 7), "Roll barrels aside", "Equipment barrels",
		"Barrels rolled aside - twig rings on the pad.")
	box(q, 266, 1.1, 31, 8, 2.2, 3.2, C.metal, Enum.Material.Metal, 0,
		{ name = "ShedTrough", collide = true, shadow = true })
	box(q, 266, 2.25, 31, 7.4, 0.25, 2.6, Color3.fromRGB(96, 150, 186), Enum.Material.Glass, 0,
		{ name = "ShedTroughWater", transp = 0.3 })
	for i = 0, 1 do
		box(q, 286.8, 1.1 + i * 2.1, 43.5, 3.4, 2.0, 3.4, C.wood, Enum.Material.WoodPlanks, i * 12,
			{ name = "ShedCrate", collide = true, shadow = true })
	end
end

---------------------------------------------------------------- JOBS + DIRT
-- Leaf surfaces per zone. facing "up": w=x extent, h=z extent.
-- "south"/"north": w=x, h=y. "east"/"west": w=z extent, h=y.
-- Zones: Front / Sides / Backyard / Extras (+ Roofline on mansion & farm).
local W = {
	drive = { dry = 0.5, wet = 0.3, drift = 0.2 },
	walk = { dry = 0.55, drift = 0.45 },
	frontWall = { drift = 0.45, dry = 0.4, twig = 0.15 },
	garageDoor = { wet = 0.35, twig = 0.3, dry = 0.35 },
	sideWall = { drift = 0.6, dry = 0.4 },
	backWall = { drift = 0.65, dry = 0.35 },
	patio = { dry = 0.55, drift = 0.45 },
	fence = { drift = 0.7, dry = 0.3 },
	shed = { drift = 0.5, twig = 0.25, dry = 0.25 },
	upper = { drift = 0.55, twig = 0.25, dry = 0.2 },
	flat = { dry = 0.6, drift = 0.25, wet = 0.15 },
	roof = { drift = 0.6, dry = 0.3, twig = 0.1 }, -- shingle drift streaks
	-- v4.1 quick-job mixes
	vehicle = { wet = 0.4, twig = 0.3, dry = 0.3 }, -- coupe: wet/twig matchup
	play = { dry = 0.55, drift = 0.45 },
	grease = { wet = 0.35, dry = 0.45, twig = 0.2 }, -- food truck
	deck = { drift = 0.55, dry = 0.45 },
	lawn = { dry = 0.52, drift = 0.3, wet = 0.1, twig = 0.08 },
	underTree = { drift = 0.45, dry = 0.3, twig = 0.15, wet = 0.1 },
}
-- tilt (optional, facing "up" only): { deg = pitch around world X for the
-- patch part, upZ = world-Z sign toward the ridge }. v offsets run up-slope.
local function S(zone, c, w, h, facing, weights, spacing, tilt)
	return { zone = zone, c = c, w = w, h = h, facing = facing, weights = weights, spacing = spacing, tilt = tilt }
end

-- Full-property surfaces for a job house, generated from its lot spec so
-- leaf always matches the built geometry. RETUNE: roughly double the v4
-- area (~2,900 -> ~5,600-6,000 sq studs) with real surfaces -- full-height
-- walls, both roof slopes, garage roof, fence inside AND outside faces,
-- driveway apron + sidewalk + curb, shed walls+roof, kind extras. Spacing
-- stays 1.95; leaf HP unchanged. Roof access: scaffold -> roof prompt.
local function houseSurfaces(spec)
	local gs, fz = spec.gs, spec.fz
	local frontFace = fz == 1 and "south" or "north"
	local backFace = fz == 1 and "north" or "south"
	local freeFace = gs == -1 and "east" or "west"
	local garageFace = gs == -1 and "west" or "east"
	local doorA, driveA = -gs * spec.w / 4, gs * (spec.w / 2 + 8.5)
	local aFree, aGarage = -gs * 24, gs * 36
	local aMin, aMax = math.min(aFree, aGarage), math.max(aFree, aGarage)
	local pat = lotPatio(spec)
	local function C(a, y, b)
		local x, z = lotXZ(spec, a, b)
		return { x, y, z }
	end
	local surfs = {
		-- FRONT: driveway + apron, walkway, full front wall, garage door,
		-- front roof slope (drift shingles; scaffold/roof prompt access)
		S("Front", C(driveA, 0.42, 25), 13, 26, "up", W.drive),
		S("Front", C(driveA, 0.52, 41.3), 13, 6.4, "up", W.drive),
		S("Front", C(doorA, 0.46, 25), 4.4, 26, "up", W.walk),
		S("Front", C(-gs * 2, 7.4, spec.d / 2 + 0.3), 29, 12.4, frontFace, W.frontWall),
		S("Front", C(driveA, 4.6, 12.3), 12.5, 8, frontFace, W.garageDoor),
		S("Front", C(driveA, 9.9, 12.3), 16.5, 1.8, frontFace, W.sideWall, 1.5),
		S("Front", C(0, 17.8, 7.05), 30, 10.5, "up", W.roof, nil, { deg = fz * 25.6, upZ = -fz }),
		-- SIDES: full free wall + gable, garage outer wall + gable, garage
		-- roof, side walkway, garage side pad, side fences both faces
		S("Sides", C(-gs * (spec.w / 2 + 0.3), 7.4, 0), 25, 12.4, freeFace, W.sideWall),
		S("Sides", C(-gs * 15.3, 15.3, 0), 13, 2.8, freeFace, W.upper, 1.6),
		S("Sides", C(gs * (spec.w / 2 + 17.3), 5.3, 1), 21, 9, garageFace, W.sideWall),
		S("Sides", C(gs * 15.3, 15.3, 0), 13, 2.8, garageFace, W.upper, 1.6),
		S("Sides", C(gs * 23.5, 12.05, 1), 13, 18, "up", W.roof),
		S("Sides", C(-gs * 18, 0.5, 0), 4.6, 56, "up", W.walk),
		S("Sides", C(gs * 34, 0.46, 0), 3.2, 40, "up", W.walk),
		S("Sides", C(aFree + gs * 0.3, 2.2, 21), 20, 3.2, freeFace, W.fence),
		S("Sides", C(aGarage - gs * 0.3, 2.2, 17), 28, 3.2, garageFace, W.fence),
		S("Sides", C(aFree - gs * 0.3, 2.2, -17), 34, 3.2, freeFace, W.fence),
		S("Sides", C(aGarage + gs * 0.3, 2.2, -17), 34, 3.2, garageFace, W.fence),
		-- BACKYARD: full back wall, back roof slope, patio, garage back
		-- wall, retaining wall, back + side fences inside AND outside
		S("Backyard", C(0, 7.4, -spec.d / 2 - 0.3), 29, 12.4, backFace, W.backWall),
		S("Backyard", C(0, 17.8, -7.05), 30, 10.5, "up", W.roof, nil, { deg = -fz * 25.6, upZ = fz }),
		S("Backyard", C(pat.a, 0.7, pat.b), pat.w - 1, pat.h - 1, "up", W.patio),
		S("Backyard", C(gs * 23.5, 5.2, -10.3), 16, 8.6, backFace, W.sideWall),
		S("Backyard", C(gs * 6, 1.0, -34.0), 44, 1.7, frontFace, W.shed, 1.5),
		S("Backyard", C(gs * 6, 2.2, -35.7), 54, 3.2, frontFace, W.fence),
		S("Backyard", C(gs * 6, 2.2, -36.3), 54, 3.2, backFace, W.fence),
		S("Backyard", C(aFree + gs * 0.3, 2.2, -17), 34, 3.2, garageFace, W.fence),
		S("Backyard", C(aGarage - gs * 0.3, 2.2, -17), 34, 3.2, freeFace, W.fence),
		-- EXTRAS: shed front/inner side/back/roof, mailbox, bin pad
		S("Extras", C(gs * 29, 4.2, -24.2), 10, 7, frontFace, W.shed),
		S("Extras", C(gs * 23.2, 4.2, -29), 8, 7, freeFace, W.shed),
		S("Extras", C(gs * 29, 4.2, -33.8), 10, 7, backFace, W.shed),
		S("Extras", C(gs * 29, 9.2, -29), 11, 9.5, "up", W.roof),
		S("Extras", { spec.cx + 12, 3.5, spec.cz + fz * 38 }, 2.4, 1.8, frontFace, W.shed, 0.9),
		S("Extras", C(gs * 34, 0.46, 6), 4, 6.4, "up", W.drive, 1.6),
	}
	-- front fence inside + outside faces, and sidewalk + curb strips in
	-- front of the lot: segmented around the driveway/walkway gaps so no
	-- leaf floats across the openings.
	local function frontSegments(zone, y, b, h, facing, weights, spacing, gaps)
		local sorted = {}
		for _, g in ipairs(gaps) do table.insert(sorted, g) end
		table.sort(sorted, function(p, q) return p[1] < q[1] end)
		local cursor = aMin
		local function emit(a1, a2)
			if a2 - a1 >= 3 then
				table.insert(surfs, S(zone, C((a1 + a2) / 2, y, b), a2 - a1, h, facing, weights, spacing))
			end
		end
		for _, gap in ipairs(sorted) do
			emit(cursor, gap[1])
			cursor = math.max(cursor, gap[2])
		end
		emit(cursor, aMax)
	end
	local fenceGaps = { { doorA - 3.2, doorA + 3.2 }, { driveA - 7.2, driveA + 7.2 } }
	frontSegments("Front", 2.2, 31.7, 3.2, backFace, W.fence, nil, fenceGaps)
	frontSegments("Front", 2.2, 32.3, 3.2, frontFace, W.fence, nil, fenceGaps)
	local walkGaps = { { doorA - 2.4, doorA + 2.4 }, { driveA - 7, driveA + 7 } }
	frontSegments("Front", 0.52, 41.5, 5.2, "up", W.walk, nil, walkGaps)
	frontSegments("Front", 0.8, 45.4, 1.1, "up", W.walk, 1.3, walkGaps)
	if spec.porch then
		table.insert(surfs, S("Front", C(-gs * 3.75, 1.44, spec.d / 2 + 3.2), 17.6, 5.6, "up", W.patio))
	else
		table.insert(surfs, S("Front", C(doorA, 0.74, 16.5), 14, 5.5, "up", W.patio))
	end
	if spec.kind == "dog_garden" then
		table.insert(surfs, S("Backyard", C(gs * 15, 0.4, -26.5), 20, 3, "up", W.walk))
		table.insert(surfs, S("Backyard", C(-gs * 17, 0.32, -25.5), 13, 6, "up", W.walk))
		table.insert(surfs, S("Extras", C(-gs * 17, 2.0, -27.2), 5, 3.4, frontFace, W.shed, 1.4))
		table.insert(surfs, S("Extras", C(-gs * 17, 4.95, -30), 5, 4.6, "up", W.roof, 1.4))
		for i = 0, 2 do -- raised garden bed fronts
			table.insert(surfs, S("Extras", C(gs * (8 + i * 7), 0.9, -29.0), 5.4, 1.4, frontFace, W.shed, 1.2))
		end
		table.insert(surfs, S("Extras", C(-gs * 14, 3.85, 26), 3.6, 3.6, "up", W.backWall, 1.2))
	elseif spec.kind == "court" then
		table.insert(surfs, S("Backyard", C(-gs * 13, 0.54, -28), 21, 14, "up", W.flat))
		table.insert(surfs, S("Extras", C(gs * 17, 2.98, -32), 8.6, 8.6, "up", W.patio, 1.7))
		table.insert(surfs, S("Extras", C(-gs * 13, 12.6, -32), 5.2, 3.4, frontFace, W.upper, 1.4))
	elseif spec.kind == "pool" then
		local pa, pb = -gs * 14, -27
		table.insert(surfs, S("Backyard", C(pa, 0.66, pb - 7.2), 21, 2.2, "up", W.patio))
		table.insert(surfs, S("Backyard", C(pa, 0.66, pb + 7.2), 21, 2.2, "up", W.patio))
		table.insert(surfs, S("Backyard", C(pa - 9.9, 0.66, pb), 2.2, 11, "up", W.patio))
		table.insert(surfs, S("Backyard", C(pa + 9.9, 0.66, pb), 2.2, 11, "up", W.patio))
		-- pool inner walls above the waterline
		table.insert(surfs, S("Backyard", C(pa, 1.05, pb - 5.9), 17, 0.9, frontFace, W.backWall, 1.3))
		table.insert(surfs, S("Backyard", C(pa, 1.05, pb + 5.9), 17, 0.9, backFace, W.backWall, 1.3))
		table.insert(surfs, S("Backyard", C(pa - 8.9, 1.05, pb), 11, 0.9, garageFace, W.backWall, 1.3))
		table.insert(surfs, S("Backyard", C(pa + 8.9, 1.05, pb), 11, 0.9, freeFace, W.backWall, 1.3))
		table.insert(surfs, S("Extras", C(pa, 1.18, pb - 7.4), 24, 1.1, "up", W.backWall, 1.4))
		table.insert(surfs, S("Extras", C(pa, 1.18, pb + 7.4), 24, 1.1, "up", W.backWall, 1.4))
		table.insert(surfs, S("Extras", C(pa, 3.34, pb - 7.6), 2.2, 5.4, "up", W.patio, 1.4))
	elseif spec.kind == "greenhouse" then
		local ga = -gs * 15
		table.insert(surfs, S("Backyard", C(ga, 4.4, -22.8), 13.6, 7.6, frontFace, W.backWall))
		table.insert(surfs, S("Backyard", C(ga, 4.4, -33.2), 13.6, 7.6, backFace, W.backWall))
		table.insert(surfs, S("Backyard", C(ga - 7.3, 4.4, -28), 9.6, 7.6, "west", W.backWall))
		table.insert(surfs, S("Backyard", C(ga + 7.3, 4.4, -28), 9.6, 7.6, "east", W.backWall))
		table.insert(surfs, S("Backyard", C(ga, 10.7, -25.3), 13.6, 4.8, "up", W.roof, nil,
			{ deg = fz * 32, upZ = -fz }))
		table.insert(surfs, S("Backyard", C(ga, 10.7, -30.7), 13.6, 4.8, "up", W.roof, nil,
			{ deg = -fz * 32, upZ = fz }))
		table.insert(surfs, S("Backyard", C(gs * 12, 0.4, -28), 16, 3, "up", W.walk))
		table.insert(surfs, S("Extras", C(-gs * 14, 3.85, 26), 3.6, 3.6, "up", W.backWall, 1.2))
		-- the two cars on the driveway (template-local coords)
		table.insert(surfs, S("Extras", { -4.5, 5.46, -33.6 }, 5, 6, "up", W.shed, 1.55))
		table.insert(surfs, S("Extras", { -4.5, 5.46, -20.1 }, 5, 6, "up", W.drive, 1.55))
		table.insert(surfs, S("Extras", { -7.68, 2.2, -33 }, 11, 2.2, "west", W.drive, 1.55))
		table.insert(surfs, S("Extras", { -1.32, 2.2, -33 }, 11, 2.2, "east", W.garageDoor, 1.55))
		table.insert(surfs, S("Extras", { -7.68, 2.2, -19.5 }, 11, 2.2, "west", W.drive, 1.55))
		table.insert(surfs, S("Extras", { -1.32, 2.2, -19.5 }, 11, 2.2, "east", W.garageDoor, 1.55))
	end
	-- LEAF LAWNS: the real job. Front lawn segmented around drive/walk,
	-- back lawn either side of the patio, side strip. Spacing 2.6 (mask
	-- still paints full coverage; nodes are the authoritative sample).
	frontSegments("Front", 0.18, 26, 19, "up", W.lawn, 2.6, fenceGaps)
	table.insert(surfs, S("Backyard", C(-gs * 13, 0.18, -27), 25, 16, "up", W.lawn, 2.6))
	table.insert(surfs, S("Backyard", C(gs * 16, 0.18, -19.5), 22, 5, "up", W.lawn, 2.6))
	table.insert(surfs, S("Sides", C(-gs * 22.5, 0.18, 0), 4.5, 44, "up", W.lawn, 2.6))
	table.insert(surfs, S("Sides", C(gs * 30, 0.18, -2), 5, 36, "up", W.lawn, 2.6))
	return surfs
end

local JOB_DEFS = {
	{ id = "maple_house", tier = "big", name = "Maple House - Whole Yard", level = 1, pay = 1700, gearFactor = 1.0,
		sizeLabel = "Full house", signPos = { -104, 20 }, signYaw = 0,
		bonusText = "Homeowner bonus: get the Extras (dog house, garden beds, bird bath, shed + shed roof, mailbox) 80% cleared for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.maple) },
	{ id = "blue_house", tier = "big", name = "Oak House - Whole Yard", level = 2, pay = 2000, gearFactor = 1.0,
		sizeLabel = "Full house", signPos = { -72, -20 }, signYaw = 180,
		bonusText = "Homeowner bonus: get the Extras (trampoline, backboard, shed + shed roof, mailbox) 80% cleared for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.blue) },
	{ id = "brick_pool", tier = "big", name = "Brick House, Pool Deck & Yard", level = 4, pay = 2400, gearFactor = 1.0,
		sizeLabel = "Full house + pool", signPos = { -44, 20 }, signYaw = 0,
		bonusText = "Homeowner bonus: get the Extras (pool coping, diving board, shed + shed roof, mailbox) 80% cleared for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.brick) },
	{ id = "green_cars", tier = "big", name = "Green House, Driveway & Yard", level = 5, pay = 2800, gearFactor = 1.0,
		sizeLabel = "Full house + cars", signPos = { 5, -20 }, signYaw = 180,
		bonusText = "Homeowner bonus: get the Extras (both cars, bird bath, shed + shed roof, mailbox) 80% cleared for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.green) },
	{ id = "mansion_estate", tier = "big", name = "Mansion Estate Grounds", level = 7, pay = 4200, gearFactor = 1.05,
		sizeLabel = "Estate", signPos = { 128, 20 }, signYaw = 0,
		bonusText = "Estate bonus: get the Extras (fountain, gazebo, coping, mailbox) 80% cleared for +15% pay!",
		surfaces = {
			S("Front", { 133, 0.4, 29 }, 16, 15, "up", W.flat, 2.25),
			S("Front", { 169, 0.4, 29 }, 16, 15, "up", W.flat, 2.25),
			S("Front", { 151, 0.4, 21.5 }, 38, 3, "up", W.flat, 2.25),
			S("Front", { 121.5, 0.42, 33 }, 12.5, 24, "up", W.drive, 2.25),
			S("Front", { 160, 0.46, 32 }, 4, 22, "up", W.walk, 2.25),
			S("Front", { 155, 1.44, 41.8 }, 23, 5.6, "up", W.patio, 2.25),
			S("Front", { 150, 10, 44.7 }, 36, 15, "north", W.frontWall, 2.25),
			S("Front", { 121.5, 4.6, 45.8 }, 12.5, 8, "north", W.garageDoor, 2.25),
			S("Sides", { 170.3, 10, 60 }, 26, 15, "east", W.sideWall, 2.25),
			S("Sides", { 112.7, 4.8, 59 }, 24, 8, "west", W.sideWall, 2.25),
			S("Sides", { 175.5, 0.5, 60 }, 5.4, 58, "up", W.walk, 2.25),
			S("Sides", { 110.5, 0.5, 60 }, 4.4, 58, "up", W.walk, 2.25),
			S("Backyard", { 150, 10, 75.3 }, 36, 15, "south", W.backWall, 2.25),
			S("Backyard", { 150, 0.74, 82 }, 42, 11.5, "up", W.patio, 2.25),
			S("Backyard", { 162, 0.66, 90.6 }, 29, 3, "up", W.patio, 2.25),
			S("Backyard", { 162, 0.66, 105.4 }, 29, 3, "up", W.patio, 2.25),
			S("Backyard", { 149.2, 0.66, 98 }, 3, 13, "up", W.patio, 2.25),
			S("Backyard", { 174.8, 0.66, 98 }, 3, 13, "up", W.patio, 2.25),
			S("Backyard", { 122, 0.54, 90 }, 4.4, 20, "up", W.walk, 2.25),
			S("Backyard", { 150, 0.54, 90 }, 34, 4.4, "up", W.walk, 2.25),
			S("Backyard", { 145, 3, 111.7 }, 68, 5, "north", W.fence, 2.25),
			S("Backyard", { 181.7, 3, 82 }, 52, 5, "west", W.fence, 2.25),
			S("Backyard", { 108.3, 3, 95 }, 30, 5, "east", W.fence, 2.25),
			S("Extras", { 151, 1.85, 29 }, 10, 10, "up", W.backWall, 1.8),
			S("Extras", { 122, 0.75, 98 }, 13, 13, "up", W.patio, 1.9),
			S("Extras", { 166, 3.5, 20 }, 2.4, 1.8, "north", W.shed, 0.9),
			S("Extras", { 162, 3.34, 89.2 }, 2.4, 5.6, "up", W.patio, 1.4),
			S("Extras", { 162, 1.2, 90.6 }, 24.6, 1.1, "up", W.backWall, 1.5),
			S("Extras", { 162, 1.2, 105.4 }, 24.6, 1.1, "up", W.backWall, 1.5),
			S("Backyard", { 162, 1.05, 91.6 }, 23, 0.9, "north", W.backWall, 1.3),
			S("Backyard", { 162, 1.05, 104.4 }, 23, 0.9, "south", W.backWall, 1.3),
			S("Backyard", { 149.8, 1.05, 98 }, 13, 0.9, "west", W.backWall, 1.3),
			S("Backyard", { 174.2, 1.05, 98 }, 13, 0.9, "east", W.backWall, 1.3),
			-- fence outside faces + sidewalk/curb in front of the estate
			S("Backyard", { 145, 2.8, 112.3 }, 68, 4.4, "south", W.fence, 2.25),
			S("Sides", { 182.3, 2.8, 73 }, 78, 4.4, "east", W.fence, 2.25),
			S("Sides", { 107.7, 2.8, 90 }, 44, 4.4, "west", W.fence, 2.25),
			S("Front", { 143, 0.52, 16.5 }, 29, 5.2, "up", W.walk, 2.25),
			S("Front", { 172, 0.52, 16.5 }, 19.6, 5.2, "up", W.walk, 2.25),
			S("Front", { 143, 0.8, 12.6 }, 29, 1.1, "up", W.walk, 1.3),
			S("Front", { 172, 0.8, 12.6 }, 19.6, 1.1, "up", W.walk, 1.3),
			S("Extras", { 151, 1.2, 22.6 }, 12, 1.4, "north", W.backWall, 1.3),
			-- roof slopes + gables + garage roof (estate scaffold roof prompt)
			S("Roofline", { 150, 25.8, 52.1 }, 38, 12, "up", W.roof, 2.25, { deg = -28.5, upZ = 1 }),
			S("Roofline", { 150, 25.8, 67.9 }, 38, 12, "up", W.roof, 2.25, { deg = 28.5, upZ = -1 }),
			S("Roofline", { 170.3, 22.8, 60 }, 17, 3.6, "east", W.upper, 1.8),
			S("Roofline", { 129.7, 22.8, 60 }, 17, 3.6, "west", W.upper, 1.8),
			S("Sides", { 121.5, 12.05, 59 }, 16, 24, "up", W.roof, 2.25),
		} },
	{ id = "storefront_plaza", tier = "big", name = "Maple Mart Lot & Walkways", level = 9, pay = 5200, gearFactor = 1.15,
		sizeLabel = "Plaza", signPos = { 126, -18 }, signYaw = 180,
		bonusText = "Manager bonus: get the Extras (dumpsters, crates, cart corral, menu board, fascia) 80% cleared for +15% pay!",
		surfaces = {
			S("Front", { 152, 6, -43.6 }, 40, 10, "south", W.garageDoor, 2.25),
			S("Front", { 152, 0.36, -28 }, 57, 27, "up", W.drive, 2.25),
			S("Front", { 152, 11.65, -41.2 }, 42, 4.6, "up", W.upper, 1.9),
			S("Sides", { 174.3, 7, -58 }, 26, 12, "east", W.sideWall, 2.25),
			S("Sides", { 129.7, 7, -58 }, 26, 12, "west", W.sideWall, 2.25),
			S("Sides", { 181, 0.42, -56 }, 11.5, 42, "up", W.drive, 2.25),
			S("Sides", { 125, 0.46, -56 }, 13.5, 18.5, "up", W.drive, 2.25),
			S("Backyard", { 152, 7, -72.3 }, 40, 12, "north", W.backWall, 2.25),
			S("Backyard", { 152, 0.42, -78 }, 57, 11.5, "up", W.flat, 2.25),
			S("Backyard", { 140, 5.6, -72.6 }, 6.6, 7.2, "north", W.garageDoor, 1.7),
			S("Extras", { 125, 2.6, -49.6 }, 6.6, 4.6, "south", W.shed, 1.5),
			S("Extras", { 125, 2.6, -57.7 }, 6.6, 4.6, "south", W.shed, 1.5),
			S("Extras", { 176.5, 0.36, -50 }, 5, 5, "up", W.drive, 1.4),
			S("Extras", { 172, 0.36, -32.6 }, 7, 11, "up", W.flat, 1.7),
			S("Extras", { 185, 8.6, -46 }, 7, 4.8, "west", W.upper, 1.5),
			S("Extras", { 152, 13.4, -43.2 }, 42, 2.4, "south", W.upper, 1.9),
			-- retune: rear service yard, dumpster enclosure both faces,
			-- drive-thru canopy, sidewalk/curb, flat roof + parapet
			S("Backyard", { 152, 0.4, -89 }, 56, 13, "up", W.flat, 2.25),
			S("Backyard", { 140, 3.9, -73.5 }, 16, 1.2, "up", W.flat, 1.5),
			S("Sides", { 117.2, 2.4, -56 }, 20, 4.4, "west", W.fence, 2.25),
			S("Sides", { 118.8, 2.4, -56 }, 20, 4.4, "east", W.fence, 2.25),
			S("Sides", { 125, 2.4, -66.3 }, 15, 4.4, "north", W.fence, 2.25),
			S("Sides", { 125, 2.4, -65.7 }, 15, 4.4, "south", W.fence, 2.25),
			S("Sides", { 121, 2.4, -45.7 }, 7, 4.4, "south", W.fence, 2.25),
			S("Sides", { 121, 2.4, -46.3 }, 7, 4.4, "north", W.fence, 2.25),
			S("Extras", { 177.5, 9.6, -60 }, 7, 11, "up", W.roof, 1.8),
			S("Front", { 138, 0.52, -16.5 }, 34, 5.2, "up", W.walk, 2.25),
			S("Front", { 172, 0.52, -16.5 }, 22, 5.2, "up", W.walk, 2.25),
			S("Front", { 138, 0.8, -12.6 }, 34, 1.1, "up", W.walk, 1.3),
			S("Front", { 172, 0.8, -12.6 }, 22, 1.1, "up", W.walk, 1.3),
			S("Roofline", { 152, 16.55, -58 }, 44, 28, "up", W.roof, 2.25),
			S("Roofline", { 152, 17.1, -43.3 }, 44, 1.5, "north", W.upper, 1.6),
			S("Roofline", { 152, 17.1, -72.7 }, 44, 1.5, "south", W.upper, 1.6),
			S("Roofline", { 129.3, 17.1, -58 }, 28, 1.5, "east", W.upper, 1.6),
			S("Roofline", { 174.7, 17.1, -58 }, 28, 1.5, "west", W.upper, 1.6),
		} },
	{ id = "farm", tier = "big", name = "Sunny Acres Farmyard", level = 11, pay = 6400, gearFactor = 1.15,
		sizeLabel = "Farm", signPos = { 292, 52 }, signYaw = 0,
		bonusText = "Farmer bonus: get the Extras (tractor, hay pad, trough, coop, mailbox) 80% cleared for +15% pay!",
		surfaces = {
			S("Front", { 302, 8, 106.4 }, 36, 14, "north", W.frontWall, 2.25),
			S("Front", { 302, 0.46, 92 }, 40, 22, "up", W.flat, 2.25),
			S("Front", { 300, 0.36, 66 }, 56, 20, "up", W.flat, 2.25),
			S("Front", { 262, 6.5, 106.7 }, 24, 10, "north", W.frontWall, 2.25),
			S("Front", { 265.25, 1.44, 103.8 }, 15, 5.6, "up", W.patio, 2.25),
			S("Front", { 262, 0.5, 96 }, 9, 24, "up", W.drive, 2.25),
			S("Sides", { 321.3, 9, 122 }, 26, 13, "east", W.sideWall, 2.25),
			S("Sides", { 282.7, 9, 122 }, 26, 13, "west", W.sideWall, 2.25),
			S("Sides", { 332, 14, 118.2 }, 9, 24, "north", W.shed, 2.25),
			S("Sides", { 275.3, 6.5, 118 }, 20, 10, "east", W.sideWall, 2.25),
			S("Sides", { 248.7, 6.5, 118 }, 20, 10, "west", W.sideWall, 2.25),
			S("Backyard", { 302, 9, 137.3 }, 34, 13, "south", W.backWall, 2.25),
			S("Backyard", { 262, 6.5, 129.3 }, 24, 10, "south", W.backWall, 2.25),
			S("Backyard", { 264, 0.58, 89 }, 19, 17, "up", W.patio, 2.25),
			S("Backyard", { 339, 0.36, 84 }, 20, 18, "up", W.flat, 2.25),
			S("Backyard", { 344, 0.85, 52 }, 24, 24, "up", W.patio, 2.25),
			S("Extras", { 287.5, 5.2, 89.5 }, 4.4, 7, "up", W.shed, 1.5),
			S("Extras", { 284.5, 9.8, 94.5 }, 5.4, 5.8, "up", W.shed, 1.5),
			S("Extras", { 314, 0.46, 86 }, 11, 7, "up", W.patio, 1.6),
			S("Extras", { 320, 2.5, 98 }, 7.6, 2.8, "up", W.backWall, 1.4),
			S("Extras", { 292, 3.5, 56 }, 2.4, 1.8, "south", W.shed, 0.9),
			S("Extras", { 344, 3.2, 83.7 }, 8.6, 5.8, "north", W.shed, 1.6),
			S("Roofline", { 302, 19.5, 106.4 }, 34, 4.6, "north", W.upper, 2.25),
			S("Roofline", { 321.3, 19, 122 }, 26, 4, "east", W.upper, 2.25),
			-- retune: barn gambrel slopes, farmhouse roof, silo sides,
			-- chicken run + coop walls/roof (barn ridge prompt for slopes)
			S("Roofline", { 302, 22.0, 108.2 }, 34, 7, "up", W.roof, 2.25, { deg = -52, upZ = 1 }),
			S("Roofline", { 302, 27.0, 115.5 }, 34, 9.5, "up", W.roof, 2.25, { deg = -24, upZ = 1 }),
			S("Roofline", { 302, 22.0, 135.8 }, 34, 7, "up", W.roof, 2.25, { deg = 52, upZ = -1 }),
			S("Roofline", { 302, 27.0, 128.5 }, 34, 9.5, "up", W.roof, 2.25, { deg = 24, upZ = -1 }),
			S("Roofline", { 262, 16.8, 112.1 }, 22, 8, "up", W.roof, 2.25, { deg = -25.6, upZ = 1 }),
			S("Roofline", { 262, 16.8, 123.9 }, 22, 8, "up", W.roof, 2.25, { deg = 25.6, upZ = -1 }),
			S("Sides", { 337.8, 14, 124 }, 6, 22, "east", W.shed, 2.25),
			S("Sides", { 326.2, 14, 124 }, 6, 22, "west", W.shed, 2.25),
			S("Backyard", { 339, 0.42, 84 }, 22, 20, "up", W.flat, 2.25),
			S("Extras", { 348.8, 3.2, 88 }, 8, 5.8, "east", W.shed, 1.8),
			S("Extras", { 344, 3.2, 92.3 }, 8.6, 5.8, "south", W.shed, 1.8),
			S("Extras", { 344, 7.6, 88 }, 9.5, 8.5, "up", W.roof, 1.8),
		} },
	-- ===== QUICK TIER (v4.1) =====
	-- Appended AFTER the big defs on purpose: leaf specs seed by job order,
	-- so big-job leaf (and saved cleaned indices) are bit-identical to v4.
	-- Quick jobs: finish 80%, bonus request at 40%, estZoneMinutes 0.35
	-- (compact sites, less zone-to-zone walking than a whole property).
	-- Leaf spacing 2.1 to hold the part budget. Gear assumed = starter.
	{ id = "quick_car_detail", name = "Driveway + Coupe Leaf Clear", level = 1, pay = 240, gearFactor = 1.0,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick detail", signPos = { 65, -19 }, signYaw = 180,
		bonusText = "Owner bonus: get the Extras (bins pad, mailbox, hoop backboard, detail cart) 80% cleared for +15% pay!",
		surfaces = {
			-- Vehicle: coupe roof/hood/trunk, both sides, front/rear,
			-- driveway pad, sidewalk + curb strip in front of the lot
			S("Vehicle", { 55.5, 5.46, -33.6 }, 5, 6, "up", W.vehicle, 2.1),
			S("Vehicle", { 55.5, 3.25, -28.0 }, 5, 3.6, "up", W.vehicle, 2.1),
			S("Vehicle", { 55.5, 3.25, -38.4 }, 5, 2.8, "up", W.vehicle, 2.1),
			S("Vehicle", { 52.32, 2.2, -33 }, 11, 2.2, "west", W.vehicle, 2.1),
			S("Vehicle", { 58.68, 2.2, -33 }, 11, 2.2, "east", W.vehicle, 2.1),
			S("Vehicle", { 55.5, 2.0, -26.25 }, 5, 2.0, "south", W.vehicle, 2.1),
			S("Vehicle", { 55.5, 2.0, -39.75 }, 5, 2.0, "north", W.vehicle, 2.1),
			S("Vehicle", { 55.5, 0.42, -33 }, 12.5, 25, "up", W.drive, 2.1),
			S("Vehicle", { 55.5, 0.52, -16.5 }, 23, 5.2, "up", W.walk, 2.1),
			S("Vehicle", { 55.5, 0.8, -12.6 }, 23, 1.1, "up", W.walk, 2.1),
			-- Extras: bin pad (slide the bins), mailbox, backboard, cart top
			S("Extras", { 50.8, 0.46, -25.8 }, 4, 7.6, "up", W.drive, 2.1),
			S("Extras", { 44, 3.5, -18.7 }, 2.4, 1.8, "south", W.shed, 1.2),
			S("Extras", { 61, 12.6, -38.25 }, 5.4, 3.6, "south", W.upper, 2.1),
			S("Extras", { 60.8, 3.35, -36.5 }, 2.7, 3.7, "up", W.shed, 1.4),
		} },
	{ id = "quick_playground", name = "Playground Leaf Cleanup", level = 1, pay = 260, gearFactor = 1.0,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick cleanup", signPos = { 53.5, 25 }, signYaw = 0,
		bonusText = "Parent bonus: get the Extras (entry path, picnic table, benches) 80% cleared for +15% pay!",
		surfaces = {
			-- Playset: rubber mat, fence inside faces, slide chute/platform/
			-- canopy, swing seats, climber top grid
			S("Playset", { 54, 0.55, 60 }, 10.5, 37, "up", W.play, 2.1),
			S("Playset", { 48.85, 1.9, 60 }, 36, 2.6, "east", W.fence, 2.1),
			S("Playset", { 59.15, 1.9, 60 }, 36, 2.6, "west", W.fence, 2.1),
			S("Playset", { 54, 1.9, 78.65 }, 10, 2.6, "north", W.fence, 2.1),
			S("Playset", { 50, 1.9, 41.35 }, 3, 2.6, "south", W.fence, 2.1),
			S("Playset", { 58, 1.9, 41.35 }, 3, 2.6, "south", W.fence, 2.1),
			S("Playset", { 52.5, 3.15, 53 }, 2.4, 7.2, "up", W.play, 2.1, { deg = 32, upZ = -1 }),
			S("Playset", { 52.5, 5.65, 46.5 }, 5.6, 5.6, "up", W.play, 2.1),
			S("Playset", { 52.5, 10.0, 46.5 }, 6.6, 6.6, "up", W.roof, 2.1),
			S("Playset", { 51.8, 2.55, 63 }, 2.1, 1.0, "up", W.play, 1.2),
			S("Playset", { 56.2, 2.55, 63 }, 2.1, 1.0, "up", W.play, 1.2),
			S("Playset", { 54, 5.6, 73.5 }, 7.4, 6.8, "up", W.play, 2.1),
			-- Extras: entry path (picnic table slides off it), table + benches
			S("Extras", { 54, 0.42, 34.5 }, 8.6, 12.4, "up", W.walk, 2.1),
			S("Extras", { 51.5, 2.85, 34.5 }, 5.8, 3.0, "up", W.patio, 2.1),
			S("Extras", { 57.6, 1.65, 31.5 }, 1.6, 5.0, "up", W.patio, 2.1),
			S("Extras", { 57.6, 1.65, 37.5 }, 1.6, 5.0, "up", W.patio, 2.1),
		} },
	{ id = "quick_fence_patio", name = "Patio + Fence Line Leaves", level = 2, pay = 260, gearFactor = 1.0,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick fence + patio", signPos = { 96, -18.5 }, signYaw = 180,
		bonusText = "Homeowner bonus: get the Extras (planters, storage box, grill) 80% cleared for +15% pay!",
		surfaces = {
			-- Fence: deco picket fence BOTH faces, new side fence both
			-- faces, patio slab, sidewalk strip in front of the fence
			S("Fence", { 92, 2.2, -23.65 }, 27, 3.8, "south", W.fence, 2.1),
			S("Fence", { 92, 2.2, -24.35 }, 27, 3.8, "north", W.fence, 2.1),
			S("Fence", { 105.85, 2.3, -27.5 }, 7, 3.8, "west", W.fence, 2.1),
			S("Fence", { 106.55, 2.3, -27.5 }, 7, 3.8, "east", W.fence, 2.1),
			S("Fence", { 105.85, 2.3, -39 }, 6, 3.8, "west", W.fence, 2.1),
			S("Fence", { 106.55, 2.3, -39 }, 6, 3.8, "east", W.fence, 2.1),
			S("Fence", { 97, 0.58, -33.5 }, 17.4, 14.4, "up", W.patio, 2.1),
			S("Fence", { 92, 0.52, -16.5 }, 27, 5.2, "up", W.walk, 2.1),
			-- Extras: planter fronts, storage box top/front, grill top
			S("Extras", { 91, 1.0, -25.55 }, 5.8, 1.8, "south", W.shed, 2.1),
			S("Extras", { 101, 1.0, -25.55 }, 5.8, 1.8, "south", W.shed, 2.1),
			S("Extras", { 103.5, 3.6, -39.5 }, 5.1, 2.7, "up", W.shed, 2.1),
			S("Extras", { 103.5, 1.6, -38.05 }, 4.8, 3.0, "south", W.shed, 2.1),
			S("Extras", { 89.5, 3.55, -39.5 }, 2.4, 2.4, "up", W.garageDoor, 1.4),
		} },
	{ id = "quick_food_truck", name = "Food Truck Pad Leaves", level = 3, pay = 300, gearFactor = 1.0,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick truck wash", signPos = { -118, -22 }, signYaw = 180,
		bonusText = "Owner bonus: get the Extras (menu board, crates pad, awning, grease barrel) 80% cleared for +15% pay!",
		surfaces = {
			-- Truck: both long faces, roof, rear doors, cab front/sides,
			-- grease pad (serving window/counter sit on the south face)
			S("Truck", { -124, 5.2, -30.3 }, 13.6, 7.2, "south", W.grease, 2.1),
			S("Truck", { -124, 5.2, -37.7 }, 13.6, 7.2, "north", W.grease, 2.1),
			S("Truck", { -124, 9.65, -34 }, 14.2, 7.2, "up", W.grease, 2.1),
			S("Truck", { -131.25, 5.0, -34 }, 6.6, 6.6, "west", W.grease, 2.1),
			S("Truck", { -113.2, 3.6, -34 }, 6.2, 4.2, "east", W.grease, 2.1),
			S("Truck", { -115.2, 5.95, -34 }, 3.4, 6.2, "up", W.grease, 2.1),
			S("Truck", { -122.5, 0.36, -34 }, 16, 13, "up", W.drive, 2.1),
			-- Extras: menu board face, crate pad, awning top, barrel top
			S("Extras", { -117.9, 5.9, -27.55 }, 4.4, 4.2, "south", W.upper, 2.1),
			S("Extras", { -131.1, 0.4, -28.4 }, 4.2, 4.2, "up", W.grease, 2.1),
			S("Extras", { -125, 9.0, -29.4 }, 9.6, 3.0, "up", W.grease, 2.1),
			S("Extras", { -131.7, 3.55, -39.4 }, 2.0, 2.0, "up", W.grease, 1.2),
		} },
	{ id = "quick_pool_deck", name = "Pool Deck Only", level = 4, pay = 280, gearFactor = 1.0,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick deck wash", signPos = { 67, -26 }, signYaw = 180,
		bonusText = "Manager bonus: get the Extras (entry path, lounge chairs, umbrella, shower wall) 80% cleared for +15% pay!",
		surfaces = {
			-- Deck: deck ring around the basin, coping, inner walls above
			-- the waterline, fence inside faces
			S("Deck", { 66.5, 0.68, -62.5 }, 1.9, 33, "up", W.deck, 2.1),
			S("Deck", { 74.5, 0.68, -62.5 }, 1.9, 33, "up", W.deck, 2.1),
			S("Deck", { 70.5, 0.68, -43 }, 9.6, 5.6, "up", W.deck, 2.1),
			S("Deck", { 70.5, 0.68, -82 }, 9.6, 5.6, "up", W.deck, 2.1),
			S("Deck", { 70.5, 1.28, -45.2 }, 7.4, 0.95, "up", W.backWall, 1.4),
			S("Deck", { 70.5, 1.28, -79.8 }, 7.4, 0.95, "up", W.backWall, 1.4),
			S("Deck", { 66.7, 1.28, -62.5 }, 0.95, 33, "up", W.backWall, 1.4),
			S("Deck", { 74.3, 1.28, -62.5 }, 0.95, 33, "up", W.backWall, 1.4),
			S("Deck", { 67.35, 1.0, -62.5 }, 32.6, 0.9, "east", W.backWall, 2.1),
			S("Deck", { 73.65, 1.0, -62.5 }, 32.6, 0.9, "west", W.backWall, 2.1),
			S("Deck", { 70.5, 1.0, -45.95 }, 5.8, 0.9, "north", W.backWall, 2.1),
			S("Deck", { 70.5, 1.0, -79.05 }, 5.8, 0.9, "south", W.backWall, 2.1),
			S("Deck", { 65.35, 1.9, -62.5 }, 45, 2.6, "east", W.fence, 2.1),
			S("Deck", { 75.65, 1.9, -62.5 }, 45, 2.6, "west", W.fence, 2.1),
			S("Deck", { 70.5, 1.9, -85.65 }, 10.4, 2.6, "north", W.fence, 2.1),
			S("Deck", { 66.5, 1.9, -38.65 }, 3, 2.6, "south", W.fence, 2.1),
			S("Deck", { 74.5, 1.9, -38.65 }, 3, 2.6, "south", W.fence, 2.1),
			-- Extras: entry path, lounge tops, umbrella, shower wall face
			S("Extras", { 69.5, 0.42, -33.5 }, 6.1, 10.4, "up", W.walk, 2.1),
			S("Extras", { 68.1, 1.35, -42.5 }, 2.3, 5.4, "up", W.patio, 2.1),
			S("Extras", { 72.9, 1.35, -42.5 }, 2.3, 5.4, "up", W.patio, 2.1),
			S("Extras", { 74.6, 10.2, -82.5 }, 7.5, 7.5, "up", W.roof, 2.1),
			S("Extras", { 67.35, 3.4, -83.5 }, 6.4, 1.5, "east", W.backWall, 2.1),
		} },
	{ id = "quick_shed_pad", name = "Equipment Shed + Pad", level = 6, pay = 460, gearFactor = 1.0,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick shed + pad", signPos = { 276, 22 }, signYaw = 0,
		bonusText = "Farmer bonus: get the Extras (barrels pad, trough, crates, workbench) 80% cleared for +15% pay!",
		surfaces = {
			-- Shed: all four walls, both roof slopes, concrete pad
			S("Shed", { 276, 4.4, 35.55 }, 13.6, 7.2, "north", W.shed, 2.1),
			S("Shed", { 276, 4.6, 46.3 }, 13.6, 7.6, "south", W.shed, 2.1),
			S("Shed", { 268.7, 4.6, 41 }, 9.6, 7.6, "west", W.shed, 2.1),
			S("Shed", { 283.3, 4.6, 41 }, 9.6, 7.6, "east", W.shed, 2.1),
			S("Shed", { 276, 10.35, 38.3 }, 14.8, 5.8, "up", W.roof, 2.1, { deg = -28, upZ = 1 }),
			S("Shed", { 276, 10.35, 43.7 }, 14.8, 5.8, "up", W.roof, 2.1, { deg = 28, upZ = -1 }),
			S("Shed", { 276, 0.38, 37 }, 25.4, 19.4, "up", W.flat, 2.1),
			-- Extras: barrel pad (roll them aside), trough, crates, bench
			S("Extras", { 285.8, 0.42, 31.8 }, 5.4, 5.4, "up", W.drive, 2.1),
			S("Extras", { 266, 2.45, 31 }, 7.6, 2.9, "up", W.backWall, 2.1),
			S("Extras", { 286.8, 3.35, 43.5 }, 3.2, 3.2, "up", W.shed, 1.6),
			S("Extras", { 267.5, 2.5, 31.5 }, 5.8, 2.4, "up", W.patio, 2.1),
		} },
}

local jobs = {}       -- id -> job runtime table
local jobOrder = {}


---------------------------------------------------------------- JOB TEMPLATES + PRIVATE SITES (v6)
-- jobs[id] is now a TEMPLATE (surfaces, leaf specs, stats). A player's
-- active job is an INSTANCE cloned from the template with its own
-- leaf parts, built on demand in a far-away slot and torn down on
-- finish/leave/quit. Leaf specs are generated once per template with
-- the identical seeded RNG sequence v5 used in buildDirt (same call
-- order incl. the yaw roll), so patch order/count/types/hp are
-- bit-identical and saved cleaned indices stay valid:
-- SaveSurfaceVersion stays 2, same DataStore. Instances only
-- TRANSLATE spec positions by (slotCenter - templateCenter).
local jobs = {}       -- id -> template
local jobOrder = {}   -- templates in def order (enabled tiers only)

local function pickLeafType(weights, r)
	local acc = 0
	for _, t in ipairs({ "dry", "drift", "wet", "twig" }) do
		acc += weights[t] or 0
		if r <= acc then return t end
	end
	return "dry"
end

local ZONE_ORDER = { "Front", "Sides", "Backyard",
	"Vehicle", "Playset", "Fence", "Truck", "Deck", "Shed",
	"Extras", "Roofline" }

-- v7 fine-cell leaf generation. Cells ~0.95 pitch (surf.spacing is the
-- v6 patch spacing; halved here, clamped for tiny surfaces). Density is
-- blotchy (coarse value-noise), heavier at edges/corners, streaked on
-- walls, tire-track bands on wet-bearing flats; type choice is regional
-- so dry/drift/wet/twig form patches, not confetti. Deterministic seed.
local function leafNoise(x, y, seed)
	local h = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
	return h - math.floor(h)
end
local function buildLeafSpecs(job, seedIndex)
	job.leafSpecs = {}
	job.area = 0
	job.zoneTotal = {}
	local jrng = Random.new(7000 + seedIndex * 131)
	for si, surf in ipairs(job.surfaces) do
		job.area += surf.w * surf.h
		local pitch = math.max(0.62, (surf.spacing or 1.95) / 2.05)
		local cols = math.max(1, math.floor(surf.w / pitch))
		local rows = math.max(1, math.floor(surf.h / pitch))
		local cw, ch = surf.w / cols, surf.h / rows
		for i = 0, cols - 1 do
			for j = 0, rows - 1 do
				local u0 = -surf.w / 2 + (i + 0.5) * cw
				local v0 = -surf.h / 2 + (j + 0.5) * ch
				-- blotch field (coarse) + edge/corner heaviness + wall streaks
				local blotch = leafNoise(math.floor((u0 + surf.w / 2) / 4.5), math.floor((v0 + surf.h / 2) / 4.5), si * 7 + seedIndex)
				local edge = math.max(math.abs(u0) / (surf.w / 2 + 0.01), math.abs(v0) / (surf.h / 2 + 0.01))
				local streak = 0
				if surf.facing ~= "up" then
					streak = math.max(0, math.sin(u0 * 1.7 + si * 2.3)) ^ 3 -- drip columns
				end
				local keepP = 0.36 + blotch * 0.44 + math.max(0, edge - 0.78) * 0.55 + streak * 0.18
				if jrng:NextNumber() < keepP then
					local u = u0 + jrng:NextNumber(-0.22, 0.22) * cw
					local v = v0 + jrng:NextNumber(-0.22, 0.22) * ch
					-- regional type: blotch-biased roll; tire tracks force wet
					local roll = math.clamp(blotch * 0.55 + jrng:NextNumber() * 0.45, 0, 0.999)
					local dtype = pickLeafType(surf.weights, roll)
					if surf.facing == "up" and (surf.weights.wet or 0) >= 0.25
						and math.abs(math.abs(u) - surf.w * 0.24) < 1.1 and jrng:NextNumber() < 0.65 then
						dtype = "wet" -- tire-track bands down driveways/lots
					end
					if streak > 0.55 and jrng:NextNumber() < 0.5 and (surf.weights.twig or surf.weights.drift) then
						dtype = (surf.weights.twig or 0) > 0.12 and "twig" or "drift"
					end
					local def = LEAF_TYPES[dtype]
					-- irregular cell footprint per type (never a uniform square)
					local s = pitch * jrng:NextNumber(0.78, 1.18)
					local s2 = s * jrng:NextNumber(0.62, 1.25)
					if dtype == "drift" then s *= 1.18; s2 *= 1.1 -- film spreads
					elseif dtype == "wet" then s *= 1.12; s2 *= 0.72 -- puddle ellipse
					elseif dtype == "twig" and surf.facing ~= "up" then s *= 0.55; s2 *= 1.9 -- drip streak
					elseif dtype == "dry" then s2 *= jrng:NextNumber(0.8, 1.3) end -- clumps
					local pos, size
					if surf.facing == "up" and surf.tilt then
						local pitchA = math.rad(math.abs(surf.tilt.deg))
						pos = Vector3.new(surf.c[1] + u,
							surf.c[2] + v * math.sin(pitchA),
							surf.c[3] + v * math.cos(pitchA) * surf.tilt.upZ)
						size = Vector3.new(s, 0.1, s2)
					elseif surf.facing == "up" then
						pos = Vector3.new(surf.c[1] + u, surf.c[2], surf.c[3] + v)
						size = Vector3.new(s, 0.1, s2)
					elseif surf.facing == "south" or surf.facing == "north" then
						pos = Vector3.new(surf.c[1] + u, surf.c[2] + v, surf.c[3])
						size = Vector3.new(s, s2, 0.1)
					else
						pos = Vector3.new(surf.c[1], surf.c[2] + v, surf.c[3] + u)
						size = Vector3.new(0.1, s2, s)
					end
					local shade = jrng:NextNumber(0.7, 1.28)
					local color = Color3.new(
						math.clamp(def.color.R * shade * jrng:NextNumber(0.92, 1.08), 0, 1),
						math.clamp(def.color.G * shade * jrng:NextNumber(0.92, 1.08), 0, 1),
						math.clamp(def.color.B * shade * jrng:NextNumber(0.92, 1.08), 0, 1))
					local rot = jrng:NextNumber(0, 3.14)
					local heavy = 0.8 + blotch * 0.4 + math.max(0, edge - 0.8) * 0.7 + streak * 0.25
					local hp = def.hp * heavy * jrng:NextNumber(0.85, 1.2)
					job.zoneTotal[surf.zone] = (job.zoneTotal[surf.zone] or 0) + 1
					table.insert(job.leafSpecs, {
						pos = pos, size = size, color = color, rot = rot,
						dtype = dtype, hp = hp, facing = surf.facing,
						zone = surf.zone, tiltDeg = surf.tilt and surf.tilt.deg or nil,
						surfIndex = si, u = u, v = v,
					})
				end
			end
		end
	end
	job.leafTotal = #job.leafSpecs
	local zoneCount = 0
	for _ in pairs(job.zoneTotal) do zoneCount += 1 end
	job.estMinutes = math.floor((job.area / (148 * (job.gearFactor or 1)) + (job.tier == "quick" and 1.8 or 7.2)) * 2 + 0.5) / 2
end

-- Site template metadata in template-local (v4) coords.
-- bounds = {minX, minZ, maxX, maxZ} of the site slab (bigger lots
-- than the v5 town parcels: street + across-street neighbors + yard
-- breathing room). center = slab midpoint; instance offset =
-- slotCenter - center. frontDir = property -> street direction in Z.
-- streetZ = road centerline; entry = spawn landing (local);
-- ownerPos = homeowner NPC spot (local).
local SITE_TEMPLATES = {
	maple_house = { bounds = { -185, -78, -5, 102 }, frontDir = -1, streetZ = 0,
		entry = { -100, 16 }, ownerPos = { -100, 42 },
		hint = "Whole yard, please - lawns, driveway, both sides, backyard, the lot! Herd to the tarps and bag the piles. Wet clumps under the maple need a close blast." },
	blue_house = { bounds = { -185, -102, -5, 78 }, frontDir = 1, streetZ = 0,
		entry = { -76, -16 }, ownerPos = { -100, -42 },
		hint = "Leaves everywhere - court, trampoline, whole yard. Fuel can's out back. Bag the piles before a gust takes them!" },
	brick_pool = { bounds = { -125, -78, 55, 102 }, frontDir = -1, streetZ = 0,
		entry = { -40, 16 }, ownerPos = { -40, 42 },
		hint = "Pool party Saturday! Deck and yard are buried. Slide the patio set - leaves hide under everything." },
	green_cars = { bounds = { -125, -102, 55, 78 }, frontDir = 1, streetZ = 0,
		entry = { 0, -16 }, ownerPos = { -40, -42 },
		hint = "Driveway and both cars too, please - leaves in every corner. Bird bath out front is my pride and joy." },
	mansion_estate = { bounds = { 55, -78, 235, 122 }, frontDir = -1, streetZ = 0,
		entry = { 132, 16 }, ownerPos = { 138, 36 },
		hint = "The whole estate, darling - motor court, terrace, pool, gazebo, lawns. Do be thorough, and bag every pile." },
	storefront_plaza = { bounds = { 60, -106, 240, 78 }, frontDir = 1, streetZ = 0,
		entry = { 130, -16 }, ownerPos = { 140, -36 },
		hint = "Lot, walkways, drive-thru, dumpster pad, back alley - inspector comes Monday. Fuel can out back." },
	farm = { bounds = { 210, -44, 390, 162 }, frontDir = -1, streetZ = 30,
		entry = { 296, 48 }, ownerPos = { 296, 74 },
		hint = "Barn yard, pens, tractor pad, farmhouse lawn - whole farm, friend. Roll the hay bales aside, leaves pile under them." },
	quick_car_detail = { bounds = { -20, -58, 130, 78 }, frontDir = 1, streetZ = 0,
		entry = { 62, -16 }, ownerPos = { 62, -22 },
		hint = "Driveway's buried and so is she. Slide the bins - wet clumps hide under there. Concentrator nozzle, up close." },
	quick_playground = { bounds = { -21, -58, 129, 92 }, frontDir = -1, streetZ = 10,
		entry = { 54, 30 }, ownerPos = { 58, 36 },
		hint = "Playset mat and paths are leaf-deep - kids are back Monday. Slide the picnic table off the entry path, please." },
	quick_fence_patio = { bounds = { 17, -58, 167, 78 }, frontDir = 1, streetZ = 0,
		entry = { 92, -16 }, ownerPos = { 90, -29 },
		hint = "Patio and fence line are drifted deep. Side gate swings open - planters and grill corners are the extras." },
	quick_food_truck = { bounds = { -197, -58, -47, 78 }, frontDir = 1, streetZ = 0,
		entry = { -118, -18 }, ownerPos = { -114, -27 },
		hint = "Leaves all over the pad, friend. Slide the crates - wet drifts underneath are nasty." },
	quick_pool_deck = { bounds = { -4, -98, 146, 68 }, frontDir = 1, streetZ = -8,
		entry = { 69.5, -30 }, ownerPos = { 73, -36 },
		hint = "Deck ring and coping, please. Wheel the lounge chairs out - leaf drifts underneath." },
	quick_shed_pad = { bounds = { 201, -72, 351, 62 }, frontDir = -1, streetZ = 4,
		entry = { 276, 20 }, ownerPos = { 284, 28 },
		hint = "Shed roof and pad are buried. Roll the barrels aside and check under them." },
}

for _, def in ipairs(JOB_DEFS) do
	-- Tier removal gate: a disabled tier's templates build nothing.
	if CONFIG.EnabledTiers[def.tier or "big"] then
		local job = {
			id = def.id, name = def.name, level = def.level, pay = def.pay,
			surfaces = (function()
				local out = {}
				for _, sf in ipairs(def.surfaces) do
					if sf.facing == "up" then table.insert(out, sf) end -- leaves settle on flat ground/roofs/decks, not walls
				end
				return out
			end)(),
			gearFactor = def.gearFactor, tier = def.tier or "big",
			finishPct = def.finishPct or CONFIG.FinishMinPct,
			bonusAtPct = def.bonusAtPct or CONFIG.BonusAtPct,
			estZoneMinutes = def.estZoneMinutes,
			sizeLabel = def.sizeLabel, bonusText = def.bonusText,
			signPos = def.signPos, signYaw = def.signYaw,
			site = SITE_TEMPLATES[def.id],
		}
		jobs[job.id] = job
		table.insert(jobOrder, job)
		buildLeafSpecs(job, #jobOrder)
		local zoneParts = {}
		for _, zone in ipairs(ZONE_ORDER) do
			if job.zoneTotal[zone] then
				table.insert(zoneParts, zone .. ":" .. job.zoneTotal[zone])
			end
		end
		print(string.format("JOBSTATS %s patches=%d area=%d zones=%s",
			job.id, job.leafTotal, math.floor(job.area + 0.5), table.concat(zoneParts, ",")))
	end
end

local function jobPct(job)
	if job.leafTotal == 0 then return 100 end
	return math.floor((1 - job.leafLeft / job.leafTotal) * 1000) / 10
end

local function zonePct(job, zone)
	local total = job.zoneTotal[zone] or 0
	if total == 0 then return 100 end
	return math.floor((1 - (job.zoneLeft[zone] or 0) / total) * 1000) / 10
end

local function jobZones(job)
	local zones = {}
	for _, zone in ipairs(ZONE_ORDER) do
		if job.zoneTotal[zone] then
			table.insert(zones, {
				name = zone, pct = zonePct(job, zone),
				left = job.zoneLeft[zone] or 0, total = job.zoneTotal[zone],
			})
		end
	end
	return zones
end


---------------------------------------------------------------- LEAF PILES / TARPS / BAGGING
-- Herding, not erasing: a cleared leaf node lands in a pile on the
-- nearest tarp IF you blew it generally toward that tarp (or it was
-- already near one). Blow away from every tarp -- or stand too close
-- with turbo/wide and blast the pile apart -- and leaves scatter:
-- the node re-settles at partial depth and must be herded again.
-- Rake pulls always pile (precision). Vacuum/mulcher bags directly.
-- Piles are visible mounds (flattened leaf-colored blobs + loose leaf
-- quads) that grow/shrink with piled mass; bagging at the tarp prompt
-- converts pile -> paper leaf bags and is required before finishing
-- with a big pile outstanding. Bagged share adds a pay tip.
local LEAF_MOUND_COLORS = {
	Color3.fromRGB(196, 110, 38), Color3.fromRGB(168, 72, 30),
	Color3.fromRGB(220, 150, 48), Color3.fromRGB(150, 62, 30),
	Color3.fromRGB(184, 96, 36),
}
local function updatePileVisual(tarp)
	local n = tarp.piled or 0
	local scale = n <= 0 and 0.001 or math.clamp(0.35 + math.sqrt(n) / 9, 0.35, 2.6)
	for i, part in ipairs(tarp.moundParts) do
		local base = tarp.moundBase[i]
		part.Size = Vector3.new(base[1] * scale, base[2] * scale, base[3] * scale)
		part.CFrame = CFrame.new(tarp.pos.X + base[4] * scale, 0.25 + base[2] * scale * 0.32,
			tarp.pos.Z + base[5] * scale) * CFrame.Angles(0, base[6], 0)
		part.Transparency = n <= 0 and 1 or 0
	end
	-- paper bags appear as bagged mass grows (cap visual at 10)
	local bags = math.clamp(math.floor((tarp.bagged or 0) / 140), 0, 10)
	for i, part in ipairs(tarp.bagParts) do
		part.Transparency = i <= bags and 0 or 1
	end
end

local function buildTarp(instance, folder, localX, localZ, label)
	-- local coords; OFF is the instance offset during site build
	local tarp = { pos = Vector3.new(localX + OFF.x, 0, localZ + OFF.z),
		piled = 0, bagged = 0, moundParts = {}, moundBase = {}, bagParts = {} }
	local g = model(folder, "LeafTarp")
	-- blue tarp: main sheet, folded-up edges, corner grommet discs, crease lines
	box(g, localX, 0.14, localZ, 13, 0.22, 10, Color3.fromRGB(38, 84, 150),
		Enum.Material.Fabric, 0, { name = "TarpSheet", collide = true })
	for _, e in ipairs({ { 0, -5.1, 13.4, 0.5, 0 }, { 0, 5.1, 13.4, 0.5, 0 },
		{ -6.6, 0, 0.5, 10.4, 0 }, { 6.6, 0, 0.5, 10.4, 0 } }) do
		box(g, localX + e[1], 0.42, localZ + e[2], e[3], 0.55, e[4],
			Color3.fromRGB(30, 68, 126), Enum.Material.Fabric, 0, { name = "TarpFold" })
	end
	for i = -2, 2 do
		box(g, localX + i * 2.6, 0.27, localZ, 0.16, 0.06, 9.6,
			Color3.fromRGB(56, 108, 176), Enum.Material.Fabric, 0,
			{ name = "TarpCrease", query = false })
	end
	-- mound blobs (scaled by updatePileVisual; start invisible)
	local moundDefs = { { 7.5, 2.2, 5.8, 0, 0, 0.4 }, { 5.2, 1.7, 4.2, -2.2, 1.2, 1.2 },
		{ 4.6, 1.5, 3.8, 2.4, -1.0, 2.1 }, { 3.6, 1.3, 3.0, 0.8, 2.0, 0.9 },
		{ 3.2, 1.1, 2.7, -1.4, -1.8, 2.8 }, { 2.6, 0.95, 2.2, 3.0, 1.6, 1.7 },
		{ 2.2, 0.85, 1.9, -3.2, -0.6, 0.2 } }
	for i, md in ipairs(moundDefs) do
		local part = P(g, Vector3.new(0.1, 0.1, 0.1), CFrame.new(localX, 0.3, localZ),
			LEAF_MOUND_COLORS[(i % #LEAF_MOUND_COLORS) + 1], Enum.Material.Ground,
			{ name = "LeafPileMound", shape = Enum.PartType.Ball, query = false })
		part.Transparency = 1
		table.insert(tarp.moundParts, part)
		table.insert(tarp.moundBase, md)
	end
	-- loose leaf quads scattered on/around the tarp (flutter dressing)
	local qrng = Random.new(math.floor(localX * 7 + localZ * 13) + 41)
	for _ = 1, 16 do
		local qx = localX + qrng:NextNumber(-7.5, 7.5)
		local qz = localZ + qrng:NextNumber(-5.8, 5.8)
		box(g, qx, 0.34, qz, qrng:NextNumber(0.5, 0.9), 0.06, qrng:NextNumber(0.35, 0.6),
			LEAF_MOUND_COLORS[math.floor(qrng:NextNumber(1, 5.99))], Enum.Material.Ground,
			qrng:NextNumber(0, 180), { name = "LooseLeafQuad", query = false })
	end
	-- paper leaf bags beside the tarp (revealed by bagged mass)
	for i = 1, 10 do
		local bx = localX + 8.6 + (i % 3) * 1.9
		local bz = localZ - 3.4 + math.floor((i - 1) / 3) * 2.1
		local bag = P(g, Vector3.new(1.7, 2.5, 1.7), CFrame.new(bx, 1.25, bz)
			* CFrame.Angles(math.rad(qrng:NextNumber(-4, 4)), qrng:NextNumber(0, 3), 0),
			Color3.fromRGB(168, 128, 84), Enum.Material.Fabric,
			{ name = "LeafBag", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		bag.Transparency = 1
		table.insert(tarp.bagParts, bag)
		box(g, bx, 2.62, bz, 1.15, 0.35, 0.5, Color3.fromRGB(146, 108, 68),
			Enum.Material.Fabric, qrng:NextNumber(0, 90), { name = "LeafBagFold", query = false })
	end
	sign(g, localX, 4.6, localZ - 6.4, 9, 2.2, 0, label,
		"herd leaves here - E to bag the pile", Color3.fromRGB(150, 72, 28), C.white)
	for _, px in ipairs({ -3.6, 3.6 }) do
		box(g, localX + px, 1.9, localZ - 6.4, 0.45, 3.8, 0.45, C.woodDark,
			Enum.Material.Wood, 0, { collide = true })
	end
	-- corner cones + leaning rake: the herd target reads from entry
	for _, c in ipairs({ { -7.4, -5.8 }, { 7.4, -5.8 },
		{ -7.4, 5.8 }, { 7.4, 5.8 } }) do
		P(g, Vector3.new(1.5, 2.2, 1.5),
			CFrame.new(localX + c[1], 1.1, localZ + c[2]),
			Color3.fromRGB(240, 116, 32), Enum.Material.SmoothPlastic,
			{ name = "TarpCone", mesh = "cone", query = false })
		box(g, localX + c[1], 1.15, localZ + c[2], 1.05, 0.4, 1.05,
			C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "TarpConeStripe", query = false })
	end
	local rakeHandle = box(g, localX - 8.6, 3.4, localZ - 4, 0.28, 7.6,
		0.28, Color3.fromRGB(150, 104, 60), Enum.Material.Wood, 0,
		{ name = "LeaningRake", query = false })
	rakeHandle.CFrame = rakeHandle.CFrame * CFrame.Angles(0, 0, math.rad(18))
	box(g, localX - 9.9, 0.7, localZ - 4, 0.3, 1.1, 3.4,
		Color3.fromRGB(220, 140, 52), Enum.Material.Metal, 0,
		{ name = "RakeHead", query = false })
	addPrompt(promptAnchor(g, localX, 2.4, localZ, "BagPilePrompt"),
		"Bag the pile", label, function(player)
			if bagPileFn then bagPileFn(player, instance, tarp) end
		end)
	table.insert(instance.tarps, tarp)
	return tarp
end

local function nearestTarp(instance, pos)
	local best, bestD = nil, math.huge
	for _, tarp in ipairs(instance.tarps or {}) do
		local dx, dz = tarp.pos.X - pos.X, tarp.pos.Z - pos.Z
		local d = dx * dx + dz * dz
		if d < bestD then best, bestD = tarp, d end
	end
	return best, math.sqrt(bestD)
end

---------------------------------------------------------------- SITE SLOTS
-- 16 base slots on a 1000-stud grid far from the hub; expands
-- dynamically to 32 if a big server fills them, then TakeJob queues
-- with a toast. Fog (200..700) hides every neighboring site.
local SLOT_BASE, SLOT_MAX = 16, 32
local slotOwner = {} -- slot -> instance
-- Wave 4 BIG-site cap + FIFO queue. QUICK sites never queue.
local bigQueue = {} -- { {player=, jobId=}, ... } FIFO
local takeJobFn = nil -- assigned when takeJob is defined below
local function activeBigCount()
	local n = 0
	for _, inst in ipairs(activeInstances) do
		if inst.tier == "big" then n += 1 end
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
local function slotCenter(slot)
	local i = slot - 1
	return 3000 + (i % 4) * 1000, math.floor(i / 4) * 1000
end
local function allocSlot()
	for slot = 1, SLOT_MAX do
		if not slotOwner[slot] then return slot end
	end
	return nil
end

local HOUSE_OPTS = {
	maple_house = { cx = -88, cz = 58, yaw = 180, spec = LOT_SPECS.maple,
		opts = { name = "House_S1_MapleHouse", w = 30, d = 26, h = 13, garage = true, porch = true,
			wall = Color3.fromRGB(232, 214, 178), roof = Color3.fromRGB(110, 74, 58), style = "siding",
			door = Color3.fromRGB(40, 90, 60), shutter = Color3.fromRGB(40, 90, 60) } },
	blue_house = { cx = -88, cz = -58, yaw = 0, spec = LOT_SPECS.blue,
		opts = { name = "House_N1_BlueHouse", w = 30, d = 26, h = 13, garage = true, porch = false,
			wall = Color3.fromRGB(168, 198, 226), roof = Color3.fromRGB(70, 76, 92), style = "siding",
			door = Color3.fromRGB(36, 54, 110), shutter = Color3.fromRGB(250, 250, 248) } },
	brick_pool = { cx = -28, cz = 58, yaw = 180, spec = LOT_SPECS.brick,
		opts = { name = "House_S2_BrickPool", w = 30, d = 26, h = 13, garage = true, porch = true,
			wall = Color3.fromRGB(176, 96, 74), roof = Color3.fromRGB(84, 62, 52), style = "brick",
			door = Color3.fromRGB(70, 44, 30), shutter = Color3.fromRGB(60, 60, 64) } },
	green_cars = { cx = -28, cz = -58, yaw = 0, spec = LOT_SPECS.green,
		opts = { name = "House_N2_GreenCars", w = 30, d = 26, h = 13, garage = true, porch = false,
			wall = Color3.fromRGB(206, 226, 196), roof = Color3.fromRGB(96, 70, 54), style = "siding",
			door = Color3.fromRGB(150, 44, 44), shutter = Color3.fromRGB(90, 120, 84) } },
}

local DECO_WALLS = {
	{ Color3.fromRGB(240, 226, 200), Color3.fromRGB(60, 64, 78) },
	{ Color3.fromRGB(222, 190, 170), Color3.fromRGB(120, 80, 60) },
	{ Color3.fromRGB(196, 216, 236), Color3.fromRGB(74, 84, 104) },
	{ Color3.fromRGB(236, 204, 196), Color3.fromRGB(100, 66, 56) },
	{ Color3.fromRGB(232, 220, 196), Color3.fromRGB(96, 70, 54) },
	{ Color3.fromRGB(206, 222, 236), Color3.fromRGB(70, 76, 92) },
}

-- Template geometry dispatch (all in template-local coords, OFF set).
local function buildTemplateGeometry(template, folder)
	local id = template.id
	local house = HOUSE_OPTS[id]
	if house then
		makeHouse(folder, house.cx, house.cz, house.yaw, house.opts)
		buildLot(house.spec)
		-- mailbox exactly under its leaf surface (v5 brick/green were offset)
		makeMailbox(folder, house.spec.cx + 12, house.spec.cz + house.spec.fz * 38,
			house.spec.fz == -1 and 180 or 0)
		if id == "green_cars" then
			makeCar(folder, -4.5, -33, 0, Color3.fromRGB(196, 52, 48), "JobCarRed")
			makeCar(folder, -4.5, -19.5, 0, Color3.fromRGB(52, 96, 190), "JobCarBlue")
		end
	elseif id == "mansion_estate" then
		buildMansionGrounds()
		buildMansionHouse(folder)
	elseif id == "storefront_plaza" then
		buildStorefront()
	elseif id == "farm" then
		buildFarm()
	elseif id == "quick_car_detail" then
		buildQuickCarDetail()
		makeCar(folder, 55.5, -33, 0, Color3.fromRGB(240, 190, 60), "QuickCoupe")
		makeMailbox(folder, 44, -18, 0)
		P(folder, Vector3.new(0.55, 13, 0.55), CFrame.new(61, 6.5, -40) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "HoopPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(folder, 61, 12.6, -38.6, 5.6, 3.8, 0.3, C.white, Enum.Material.SmoothPlastic, 0, { name = "Backboard", shadow = true })
		P(folder, Vector3.new(1.7, 0.35, 1.7), CFrame.new(61, 11.2, -37.4) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 120, 40), Enum.Material.Metal, { name = "Rim", shape = Enum.PartType.Cylinder })
	elseif id == "quick_playground" then
		buildQuickPlayground()
	elseif id == "quick_fence_patio" then
		buildQuickFencePatio()
		makeFence(folder, 78, -24, 106, -24, C.white)
	elseif id == "quick_food_truck" then
		buildQuickFoodTruck()
	elseif id == "quick_pool_deck" then
		buildQuickPoolDeck()
	elseif id == "quick_shed_pad" then
		buildQuickShed()
	end
end

-- Build one private site instance. owner=nil only for the startup
-- (owner=nil was only for old boot measurement builds; now unused.)
-- DEEP2 site dressing (2026-12-31 work-mode): yards read flat vs
-- the hub. Rim/corner visual-only dressing (~85 parts, query/
-- collide off, DetailDecor LOD-tagged): leaf-litter banks along
-- the hedge, mum/pumpkin corners, wheelbarrow + rake, birdbath,
-- acorn/twig speckle. Rim placement + entry exclusion so leaf
-- surfaces, tarps, entry and prompts are never covered/blocked.
local function dressSiteEdges(folder, site, seed)
	local minX, minZ, maxX, maxZ = site.bounds[1], site.bounds[2], site.bounds[3], site.bounds[4]
	local entryX, entryZ = site.entry[1], site.entry[2]
	local r = Random.new(seed)
	local leafCols = { Color3.fromRGB(196, 110, 38), Color3.fromRGB(168, 72, 30),
		Color3.fromRGB(220, 150, 48), Color3.fromRGB(150, 62, 30) }
	local function clearOfEntry(x, z)
		local dx, dz = x - entryX, z - entryZ
		return dx * dx + dz * dz > 20 * 20
	end
	-- litter banks: flattened leaf mounds hugging the hedge rim
	for i = 0, 27 do
		local edge = i % 4
		local t = r:NextNumber(0.06, 0.94)
		local x, z
		if edge == 0 then x, z = minX + (maxX - minX) * t, minZ + 5.5
		elseif edge == 1 then x, z = minX + (maxX - minX) * t, maxZ - 5.5
		elseif edge == 2 then x, z = minX + 5.5, minZ + (maxZ - minZ) * t
		else x, z = maxX - 5.5, minZ + (maxZ - minZ) * t end
		if clearOfEntry(x, z) then
			local w = r:NextNumber(4.5, 8)
			box(folder, x, 0.55, z, w, r:NextNumber(0.9, 1.6), w * 0.62,
				leafCols[r:NextInteger(1, 4)], Enum.Material.Grass,
				r:NextNumber(0, 180),
				{ name = "Deep2LitterBank", query = false, shape = Enum.PartType.Ball })
		end
	end
	-- mum + pumpkin corner clusters (skip the entry corner)
	for _, c in ipairs({ { minX + 13, minZ + 13 }, { maxX - 13, minZ + 13 },
		{ minX + 13, maxZ - 13 }, { maxX - 13, maxZ - 13 } }) do
		if clearOfEntry(c[1], c[2]) then
			box(folder, c[1], 0.8, c[2], 3.4, 1.6, 2.4, Color3.fromRGB(150, 84, 56),
				Enum.Material.Brick, 0, { name = "Deep2Planter", query = false })
			box(folder, c[1], 2.1, c[2], 2.9, 2.0, 2.2, Color3.fromRGB(214, 96, 40),
				Enum.Material.Grass, 0,
				{ name = "Deep2Mums", query = false, shape = Enum.PartType.Ball })
			for j = 1, 3 do
				local px, pz = c[1] + 3.4 + j * 1.9, c[2] + (j % 2) * 2.2 - 1
				box(folder, px, 0.75, pz, 1.6, 1.35, 1.6, Color3.fromRGB(232, 126, 32),
					Enum.Material.SmoothPlastic, 0,
					{ name = "Deep2Pumpkin", query = false, shape = Enum.PartType.Ball })
				box(folder, px, 1.6, pz, 0.3, 0.55, 0.3, Color3.fromRGB(84, 96, 44),
					Enum.Material.Ground, 16, { name = "Deep2PumpkinStem", query = false })
			end
		end
	end
	-- wheelbarrow with leaf load, rim opposite the entry side
	local wx = entryX < (minX + maxX) / 2 and maxX - 22 or minX + 22
	local wz = entryZ < (minZ + maxZ) / 2 and maxZ - 24 or minZ + 24
	box(folder, wx, 1.7, wz, 5.6, 1.7, 3.6, Color3.fromRGB(52, 140, 96),
		Enum.Material.Metal, 24, { name = "Deep2BarrowTray", query = false })
	box(folder, wx, 2.8, wz, 4.8, 1.5, 3.0, leafCols[1], Enum.Material.Grass, 24,
		{ name = "Deep2BarrowLeaves", query = false, shape = Enum.PartType.Ball })
	-- cylinder axis is X: thickness first
	box(folder, wx - 2.4, 0.95, wz + 1.6, 0.55, 1.9, 1.9, Color3.fromRGB(38, 34, 40),
		Enum.Material.Rubber, 24, { name = "Deep2BarrowWheel", query = false, shape = Enum.PartType.Cylinder })
	for _, side in ipairs({ -1, 1 }) do
		box(folder, wx + 3.6, 1.5, wz + side * 1.25, 3.6, 0.3, 0.3,
			Color3.fromRGB(150, 98, 58), Enum.Material.Wood, 24,
			{ name = "Deep2BarrowHandle", query = false })
		box(folder, wx + 1.8, 0.7, wz + side * 1.3, 0.32, 1.4, 0.32,
			Color3.fromRGB(90, 100, 115), Enum.Material.Metal, 0,
			{ name = "Deep2BarrowLeg", query = false })
	end
	-- rake leaning by the barrow: handle + head + teeth
	box(folder, wx + 5.5, 3.4, wz - 3, 0.32, 7.2, 0.32, Color3.fromRGB(176, 118, 72),
		Enum.Material.Wood, 0, { name = "Deep2RakeHandle", query = false })
	box(folder, wx + 5.5, 0.45, wz - 3, 3.4, 0.3, 0.5, Color3.fromRGB(214, 64, 52),
		Enum.Material.Metal, 0, { name = "Deep2RakeHead", query = false })
	for i = -3, 3 do
		box(folder, wx + 5.5 + i * 0.48, 0.28, wz - 3.45, 0.16, 0.5, 0.5,
			Color3.fromRGB(190, 200, 214), Enum.Material.Metal, 0,
			{ name = "Deep2RakeTooth", query = false })
	end
	-- birdbath, far rim: pedestal, basin, water disc, leaf floaters
	local bx = entryX < (minX + maxX) / 2 and minX + 24 or maxX - 24
	local bz = wz
	box(folder, bx, 1.6, bz, 1.1, 3.2, 1.1, Color3.fromRGB(196, 190, 178),
		Enum.Material.Concrete, 0, { name = "Deep2BirdbathPost", query = false })
	box(folder, bx, 3.5, bz, 4.4, 0.9, 4.4, Color3.fromRGB(210, 204, 192),
		Enum.Material.Concrete, 0,
		{ name = "Deep2BirdbathBasin", query = false, shape = Enum.PartType.Ball })
	box(folder, bx, 3.85, bz, 3.6, 0.35, 3.6, Color3.fromRGB(110, 190, 235),
		Enum.Material.Glass, 0,
		{ name = "Deep2BirdbathWater", query = false, shape = Enum.PartType.Ball, transp = 0.25 })
	speckle(folder, bx, bz, 3, 3, 4.05, 5, leafCols, Enum.Material.Grass, seed + 31, 0.4, 0.7)
	-- acorn + twig speckle along the street rim (texture, not cover)
	speckle(folder, (minX + maxX) / 2, site.streetZ - site.frontDir * 20,
		maxX - minX - 30, 5, 0.1, 22,
		{ Color3.fromRGB(140, 92, 48), Color3.fromRGB(96, 64, 36), leafCols[3] },
		Enum.Material.Ground, seed + 47, 0.35, 0.8)
	-- DEEP-G scarecrow + cider crates, rim opposite the entry side:
	-- a modeled silhouette the eye lands on across the flat lawn.
	local scx = (minX + maxX) / 2
	local scz = entryZ < (minZ + maxZ) / 2 and maxZ - 17 or minZ + 17
	if clearOfEntry(scx, scz) then
		box(folder, scx, 3.4, scz, 0.45, 6.8, 0.45, Color3.fromRGB(110, 78, 48),
			Enum.Material.Wood, 0, { name = "DeepGScarePost", query = false })
		box(folder, scx, 5.6, scz, 6.4, 0.4, 0.4, Color3.fromRGB(110, 78, 48),
			Enum.Material.Wood, 0, { name = "DeepGScareCrossbar", query = false })
		box(folder, scx, 4.6, scz, 2.6, 3.4, 1.5, Color3.fromRGB(214, 96, 40),
			Enum.Material.Fabric, 0, { name = "DeepGScareShirt", query = false })
		for _, side in ipairs({ -1, 1 }) do
			box(folder, scx + side * 2.2, 5.5, scz, 2.4, 1.15, 1.15,
				Color3.fromRGB(196, 84, 36), Enum.Material.Fabric, side * 8,
				{ name = "DeepGScareSleeve", query = false })
			box(folder, scx + side * 3.55, 5.35, scz, 0.9, 0.7, 0.7,
				Color3.fromRGB(232, 196, 110), Enum.Material.Grass, side * 20,
				{ name = "DeepGScareStrawHand", query = false, shape = Enum.PartType.Ball })
			box(folder, scx + side * 0.75, 1.9, scz, 1.05, 3.0, 1.05,
				Color3.fromRGB(62, 84, 128), Enum.Material.Fabric, side * 5,
				{ name = "DeepGScareLeg", query = false })
		end
		box(folder, scx, 7.15, scz, 1.85, 1.7, 1.85, Color3.fromRGB(238, 196, 140),
			Enum.Material.Fabric, 0,
			{ name = "DeepGScareHead", query = false, shape = Enum.PartType.Ball })
		box(folder, scx, 8.15, scz, 3.4, 0.32, 3.4, Color3.fromRGB(232, 196, 110),
			Enum.Material.Grass, 0,
			{ name = "DeepGScareHatBrim", query = false, shape = Enum.PartType.Cylinder })
		box(folder, scx, 8.75, scz, 1.9, 1.0, 1.9, Color3.fromRGB(214, 170, 84),
			Enum.Material.Grass, 0, { name = "DeepGScareHatTop", query = false })
		for i = 0, 2 do -- cider crates + apples beside him
			local cx2 = scx + 6.5 + (i % 2) * 3.1
			local cz2 = scz + math.floor(i / 2) * 3.0
			box(folder, cx2, 1.05 + math.floor(i / 2) * 0, cz2, 2.9, 2.1, 2.9,
				Color3.fromRGB(150, 104, 62), Enum.Material.WoodPlanks, i * 14,
				{ name = "DeepGCiderCrate", query = false })
			for j = 1, 4 do
				box(folder, cx2 - 0.8 + (j % 2) * 1.6, 2.35, cz2 - 0.7 + math.floor(j / 3) * 1.4,
					0.95, 0.9, 0.95, j % 2 == 0 and Color3.fromRGB(214, 48, 44)
						or Color3.fromRGB(140, 196, 64), Enum.Material.SmoothPlastic, 0,
					{ name = "DeepGApple", query = false, shape = Enum.PartType.Ball })
			end
		end
	end
	-- DEEP-H pumpkin patch + hay bales + corn stalks, rim opposite
	-- entry (clearOfEntry-gated): ribbed pumpkins, vines, bales
	-- with twine rings, corn with cobs. Visual-only.
	do local px = (minX + maxX) / 2 - 54 -- DEEP-I: was -26, hay bales on scarecrow/crates
		local pz = entryZ < (minZ + maxZ) / 2 and maxZ - 15 or minZ + 15
		if clearOfEntry(px, pz) then
			for row = 0, 1 do
				box(folder, px + 10.4, 0.28, pz + row * 5.4, 27, 0.5, 4.6,
					Color3.fromRGB(96, 64, 40), Enum.Material.Ground, 0,
					{ name = "DeepHPatchSoil", query = false }) -- LOOP2 soil rows
				for i = 0, 4 do
				local qx, qz = px + i * 5.2, pz + row * 5.4
				local sc = 1.7 + ((i + row * 2) % 3) * 0.45
				box(folder, qx, sc * 0.78, qz, sc * 2, sc * 1.55, sc * 2,
					row == 0 and Color3.fromRGB(245, 124, 32) or Color3.fromRGB(232, 96, 28),
					Enum.Material.SmoothPlastic, i * 24, { name = "DeepHPumpkin", query = false, shape = Enum.PartType.Ball })
				for rib = -1, 1 do
					box(folder, qx + rib * sc * 0.62, sc * 0.78, qz, 0.32, sc * 1.5, sc * 1.86,
						Color3.fromRGB(196, 82, 24), Enum.Material.SmoothPlastic, 0,
						{ name = "DeepHPumpkinRib", query = false, shape = Enum.PartType.Ball })
				end
				box(folder, qx, sc * 1.72, qz, 0.5, 0.95, 0.5, Color3.fromRGB(52, 140, 70),
					Enum.Material.Grass, 12, { name = "DeepHPumpkinStem", query = false })
				box(folder, qx + 2.2, 0.32, qz + 1.6, 2.6, 0.3, 1.7, Color3.fromRGB(70, 160, 80),
					Enum.Material.Grass, i * 37, { name = "DeepHPumpkinLeaf", query = false, shape = Enum.PartType.Ball })
			end end
			for i = 0, 2 do -- hay bales with twine rings
				local hx, hz = px + 27 + (i % 2) * 5.4, pz + math.floor(i / 2) * 5.6
				box(folder, hx, 2.1, hz, 4.4, 4.2, 4.2, Color3.fromRGB(240, 196, 84),
					Enum.Material.Grass, 0, { name = "DeepHHayBale", query = false, shape = Enum.PartType.Cylinder })
				for ring = -1, 1 do
					box(folder, hx + ring * 1.45, 2.1, hz, 0.34, 4.4, 4.4, Color3.fromRGB(196, 140, 52),
						Enum.Material.Fabric, 0, { name = "DeepHHayTwine", query = false, shape = Enum.PartType.Cylinder })
				end
			end
			for i = 0, 5 do -- corn stalks behind the patch
				local cx2, cz2 = px + i * 5.0, pz - 5.2
				box(folder, cx2, 4.4, cz2, 0.42, 8.8, 0.42, Color3.fromRGB(120, 170, 64),
					Enum.Material.Grass, 0, { name = "DeepHCornStalk", query = false })
				for leafI = 0, 3 do
					box(folder, cx2 + (leafI % 2 == 0 and 1.5 or -1.5), 3.4 + leafI * 1.5, cz2,
						3.0, 0.28, 0.85, Color3.fromRGB(90, 190, 84), Enum.Material.Grass,
						leafI * 28, { name = "DeepHCornLeaf", query = false })
				end
				box(folder, cx2 + 0.85, 5.6, cz2, 0.85, 2.3, 0.85, Color3.fromRGB(255, 214, 64),
					Enum.Material.SmoothPlastic, 0, { name = "DeepHCornCob", query = false, shape = Enum.PartType.Ball })
				box(folder, cx2, 9.3, cz2, 1.1, 1.5, 1.1, Color3.fromRGB(240, 220, 150),
					Enum.Material.Grass, 0, { name = "DeepHCornTassel", query = false, shape = Enum.PartType.Ball })
			end
		end
	end
	-- DEEP-I cider press, rim east of scarecrow (clearOfEntry-gated):
	-- screw press, slatted apple barrel, juice jug, hazard base.
	do local px2 = (minX + maxX) / 2 + 24
		local pz2 = entryZ < (minZ + maxZ) / 2 and maxZ - 16 or minZ + 16
		if clearOfEntry(px2, pz2) then
			local base = box(folder, px2, 0.7, pz2, 9.5, 1.4, 7,
				Color3.fromRGB(255, 196, 40), Enum.Material.Metal, 0,
				{ name = "DeepIPressBase", query = false })
			if base then base:SetAttribute("TexKind", "hazard") end
			for _, dx in ipairs({ -3.6, 3.6 }) do
				box(folder, px2 + dx, 6.2, pz2, 0.9, 11.2, 0.9,
					Color3.fromRGB(120, 78, 44), Enum.Material.Wood, 0,
					{ name = "DeepIPressPost", query = false })
			end
			box(folder, px2, 11.9, pz2, 9.2, 1.1, 2.2, Color3.fromRGB(102, 66, 38),
				Enum.Material.Wood, 0, { name = "DeepIPressBeam", query = false })
			box(folder, px2, 8.6, pz2, 1.1, 6.4, 1.1, Color3.fromRGB(150, 162, 178),
				Enum.Material.Metal, 0, { name = "DeepIPressScrew", query = false })
			for i = 0, 3 do
				box(folder, px2, 6.1 + i * 1.05, pz2, 1.7, 0.4, 1.7,
					Color3.fromRGB(90, 100, 115), Enum.Material.Metal, i * 30,
					{ name = "DeepIPressThread", query = false, shape = Enum.PartType.Ball })
			end
			box(folder, px2, 10.9, pz2, 7.6, 0.55, 0.55, Color3.fromRGB(214, 64, 52),
				Enum.Material.Wood, 0, { name = "DeepIPressHandle", query = false })
			for _, dx in ipairs({ -3.9, 3.9 }) do
				box(folder, px2 + dx, 10.9, pz2, 1.1, 1.1, 1.1,
					Color3.fromRGB(255, 196, 40), Enum.Material.SmoothPlastic, 0,
					{ name = "DeepIPressKnob", query = false, shape = Enum.PartType.Ball })
			end
			box(folder, px2, 5.5, pz2, 4.6, 0.8, 4.6, Color3.fromRGB(150, 104, 62),
				Enum.Material.WoodPlanks, 0, { name = "DeepIPressPlate", query = false })
			for i = 0, 9 do
				local a = i / 10 * math.pi * 2
				box(folder, px2 + math.cos(a) * 2.35, 3.1, pz2 + math.sin(a) * 2.35,
					1.35, 4.4, 0.35, Color3.fromRGB(168, 118, 70), Enum.Material.WoodPlanks,
					-math.deg(a) + 90, { name = "DeepIPressSlat", query = false })
			end
			for _, yy in ipairs({ 1.7, 4.5 }) do
				box(folder, px2, yy, pz2, 5.1, 0.5, 5.1, Color3.fromRGB(70, 76, 92),
					Enum.Material.Metal, 0, { name = "DeepIPressHoop", query = false,
					shape = Enum.PartType.Ball })
			end
			for i = 0, 7 do
				local a = i * 2.2
				box(folder, px2 + math.cos(a) * 1.5, 5.15, pz2 + math.sin(a) * 1.5,
					1.15, 1.1, 1.15, i % 2 == 0 and Color3.fromRGB(214, 48, 44)
					or Color3.fromRGB(140, 196, 64), Enum.Material.SmoothPlastic, 0,
					{ name = "DeepIPressApple", query = false, shape = Enum.PartType.Ball })
			end
			box(folder, px2 + 5.6, 1.9, pz2 + 1.5, 2.5, 3.6, 2.5,
				Color3.fromRGB(140, 230, 255), Enum.Material.Glass, 0,
				{ name = "DeepIPressJug", query = false, transp = 0.3 })
			box(folder, px2 + 5.6, 1.5, pz2 + 1.5, 2.2, 2.6, 2.2,
				Color3.fromRGB(245, 170, 52), Enum.Material.SmoothPlastic, 0,
				{ name = "DeepIPressJuice", query = false })
			box(folder, px2 + 4.6, 3.4, pz2 + 0.8, 0.32, 3.4, 0.32,
				Color3.fromRGB(245, 170, 52), Enum.Material.Neon, 18,
				{ name = "DeepIPressStream", query = false })
			box(folder, px2 - 6.2, 1.1, pz2 + 2, 3.2, 2.2, 3.2,
				Color3.fromRGB(150, 104, 62), Enum.Material.WoodPlanks, 14,
				{ name = "DeepIPressCrate", query = false })
		end
	end

end

local function buildSiteInstance(owner, template, slot)
	local site = template.site
	local minX, minZ, maxX, maxZ = site.bounds[1], site.bounds[2], site.bounds[3], site.bounds[4]
	local w, d = maxX - minX, maxZ - minZ
	local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local slotX, slotZ = slotCenter(slot)
	local offX, offZ = slotX - cx, slotZ - cz

	local folder = Instance.new("Folder")
	folder.Name = string.format("Site_%d_%s", slot, template.id)
	folder.Parent = worldRoot

	local instance = {
		id = template.id, name = template.name, level = template.level, pay = template.pay,
		tier = template.tier, finishPct = template.finishPct, bonusAtPct = template.bonusAtPct,
		bonusText = template.bonusText, sizeLabel = template.sizeLabel,
		estMinutes = template.estMinutes, template = template,
		leafTotal = template.leafTotal, leafLeft = template.leafTotal,
		zoneTotal = {}, zoneLeft = {}, leaf = {},
		bonusAnnounced = false, owner = owner, slot = slot, folder = folder,
		signWorldPos = { x = template.signPos[1] + offX, z = template.signPos[2] + offZ },
		entryPos = Vector3.new(site.entry[1] + offX, 3.2, site.entry[2] + offZ),
		lookPos = Vector3.new(cx + offX, 3.2, cz + offZ),
		refillEntries = {}, partCountSite = 0, siteW = w, siteD = d,
		tarps = {}, piledTotal = 0, baggedTotal = 0, scatteredTotal = 0,
		gustAt = os.clock() + 100 + rng:NextNumber(0, 50), gustCount = 0,
	}
	for zone, n in pairs(template.zoneTotal) do
		instance.zoneTotal[zone] = n
		instance.zoneLeft[zone] = n
	end

	local partsBefore = partCount
	local refillBefore = #refillPoints
	local prevWorld, prevOwner = world, currentSiteOwner
	world = folder
	currentSiteOwner = owner
	setOff(offX, offZ)

	-- ground slab + street frontage (road, sidewalks, curbs)
	box(folder, cx, -0.5, cz, w, 1, d, C.grass, Enum.Material.Grass, 0,
		{ name = "SiteGround", collide = true })
	local bandW = 9
	for i = 0, math.floor(w / bandW) - 1 do
		if i % 2 == 0 then
			box(folder, minX + bandW * (i + 0.5), 0.02, cz, bandW, 0.06, d,
				Color3.fromRGB(104, 132, 66), Enum.Material.Grass, 0, { name = "MowStripe", query = false })
		end
	end
	speckle(folder, cx, cz, w - 14, d - 14, 0.07, 90,
		{ Color3.fromRGB(76, 106, 52), Color3.fromRGB(168, 92, 36), Color3.fromRGB(196, 124, 44), Color3.fromRGB(104, 128, 62) },
		Enum.Material.Grass, slot * 101 + 7, 0.5, 1.3)
	grassTufts(folder, minX + 6, site.streetZ - site.frontDir * 20.5,
		maxX - 6, site.streetZ - site.frontDir * 20.5, 46, slot * 733 + 11)
	grassTufts(folder, minX + 6, site.streetZ + site.frontDir * 20.5,
		maxX - 6, site.streetZ + site.frontDir * 20.5, 46, slot * 733 + 29)
	roadEW(folder, minX, maxX, site.streetZ, 24)
	sidewalkEW(folder, minX, maxX, site.streetZ - site.frontDir * 16.5)
	sidewalkEW(folder, minX, maxX, site.streetZ + site.frontDir * 16.5)
	for _, s in ipairs({ -1, 1 }) do
		box(folder, cx, 0.35, site.streetZ + s * 12.6, w, 0.7, 1.2, C.curb,
			Enum.Material.Concrete, 0, { name = "Curb", collide = true })
	end
	-- neighboring deco houses across the street + mailboxes + trees
	local decoSpread = w >= 170 and 58 or 48
	local decoYaw = site.frontDir == 1 and 180 or 0
	for i, sx in ipairs({ -1, 1 }) do
		local palette = DECO_WALLS[((slot + i + #template.id) % #DECO_WALLS) + 1]
		local hx = cx + sx * decoSpread
		local hz = site.streetZ + site.frontDir * 55
		makeHouse(folder, hx, hz, decoYaw, { name = "NeighborHouse", w = 30, d = 26,
			h = i == 1 and 17 or 13, garage = false, porch = true,
			wall = palette[1], roof = palette[2], style = i == 1 and "siding" or "brick",
			door = Color3.fromRGB(70, 60, 90) })
		makeMailbox(folder, hx + 12, hz - site.frontDir * 38, decoYaw)
		makeTree(folder, hx - sx * 24, hz + site.frontDir * 10, 1.15, i == 2)
		makeBush(folder, hx - 10, hz - site.frontDir * 16, 1, true)
		makeBush(folder, hx + 10, hz - site.frontDir * 16, 1, true)
	end
	-- perimeter hedge + corner/back trees + streetlights + fences
	hedgeRun(folder, minX + 1, minZ + 1, maxX - 1, minZ + 1, 6)
	hedgeRun(folder, minX + 1, maxZ - 1, maxX - 1, maxZ - 1, 6)
	hedgeRun(folder, minX + 1, minZ + 1, minX + 1, maxZ - 1, 6)
	hedgeRun(folder, maxX - 1, minZ + 1, maxX - 1, maxZ - 1, 6)
	for _, t in ipairs({ { minX + 12, minZ + 12 }, { maxX - 12, minZ + 12 },
		{ minX + 12, maxZ - 12 }, { maxX - 12, maxZ - 12 },
		{ cx - w / 4, site.frontDir == 1 and minZ + 14 or maxZ - 14 },
		{ cx + w / 4, site.frontDir == 1 and minZ + 14 or maxZ - 14 } }) do
		makeTree(folder, t[1], t[2], rng:NextNumber(1.05, 1.4), rng:NextNumber() < 0.35)
	end
	makeStreetlight(folder, cx - w / 3, site.streetZ - site.frontDir * 14.5, site.frontDir)
	makeStreetlight(folder, cx + w / 3, site.streetZ + site.frontDir * 14.5, -site.frontDir)
	makeFence(folder, minX + 6, site.streetZ - site.frontDir * 21,
		minX + 34, site.streetZ - site.frontDir * 21, C.white)
	makeFence(folder, maxX - 34, site.streetZ - site.frontDir * 21,
		maxX - 6, site.streetZ - site.frontDir * 21, Color3.fromRGB(214, 196, 170))

	-- the property itself (reused v5 builders, template-local coords)
	buildTemplateGeometry(template, folder)
	pcall(dressSiteEdges, folder, site, slot * 977 + #template.id * 131)

	-- job sign at the template sign pos + return-to-hub prompt
	local sx, sz = template.signPos[1], template.signPos[2]
	for _, px in ipairs({ -4.2, 4.2 }) do
		local yawR = math.rad(template.signYaw or 0)
		box(folder, sx + px * math.cos(yawR), 2.6, sz - px * math.sin(yawR),
			0.55, 5.2, 0.55, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	sign(folder, sx, 6.4, sz, 11.5, 3.1, template.signYaw,
		(template.tier == "quick" and "QUICK JOB: " or "BIG PROJECT: ") .. template.name,
		string.format("~%g min - %d coins - level %d+ - finish %d%%",
			template.estMinutes, template.pay, template.level, template.finishPct),
		template.tier == "quick" and Color3.fromRGB(176, 96, 36) or Color3.fromRGB(128, 62, 30), C.white)
	addPrompt(promptAnchor(folder, sx, 3, sz, "LeaveSitePrompt"),
		"Return to hub", "Progress saves", function(player)
			if leaveJobFn then leaveJobFn(player) end
		end)
	-- wave 4 arrival framing (eye render: entry was flat lawn +
	-- sign back): mum planters + pumpkins flank the sign, leaf
	-- drift mounds + stepping pavers lead from entry toward the
	-- property. Decor only, no new leaf surface, entry stays clear.
	for _, px in ipairs({ -7.5, 7.5 }) do
		local yawR = math.rad(template.signYaw or 0)
		local mx, mz = sx + px * math.cos(yawR), sz - px * math.sin(yawR)
		box(folder, mx, 0.85, mz, 3.2, 1.7, 2.2,
			Color3.fromRGB(150, 84, 56), Enum.Material.Brick, 0,
			{ collide = true, name = "ArrivalPlanter" })
		box(folder, mx, 1.78, mz, 3.6, 0.24, 2.6, Color3.fromRGB(176, 104, 70), Enum.Material.Brick, 0,
			{ name = "Wave5ArrivalPlanterRim", query = false })
		box(folder, mx, 1.88, mz, 2.9, 0.14, 1.9, Color3.fromRGB(64, 48, 34), Enum.Material.Ground, 0,
			{ name = "Wave5ArrivalPlanterSoil", query = false })
		box(folder, mx, 2.35, mz, 2.0, 1.7, 1.6,
			Color3.fromRGB(196, 84, 40), Enum.Material.Grass, 0,
			{ shape = Enum.PartType.Ball, query = false, name = "ArrivalMums" })
		box(folder, mx + 2.4, 0.75, mz + 1.2, 1.5, 1.3, 1.5,
			Color3.fromRGB(226, 122, 32), Enum.Material.SmoothPlastic, 0,
			{ shape = Enum.PartType.Ball, name = "ArrivalPumpkin" })
		box(folder, mx + 2.4, 1.55, mz + 1.2, 0.28, 0.5, 0.28,
			Color3.fromRGB(84, 96, 44), Enum.Material.Ground, 18,
			{ name = "Wave5PumpkinStem", query = false })
	end
	for i = 1, 5 do
		local t = i / 6
		local px = site.entry[1] + (cx - site.entry[1]) * t * 0.45
		local pz = site.entry[2] + (cz - site.entry[2]) * t * 0.45
		box(folder, px + (i % 2 == 0 and -2.6 or 2.6), 0.07, pz,
			3.1, 0.12, 2.5, Color3.fromRGB(118, 110, 98),
			Enum.Material.Slate, i * 17,
			{ query = false, name = "Wave5ArrivalPaverBorder" })
		box(folder, px + (i % 2 == 0 and -2.6 or 2.6), 0.16, pz,
			2.6, 0.32, 2.0, Color3.fromRGB(168, 160, 148),
			Enum.Material.Concrete, i * 17,
			{ query = false, name = "ArrivalPaver" })
		box(folder, px + (i % 2 == 0 and 4.4 or -4.4), 0.8, pz + 1.5,
			3.0, 1.7, 2.4, Color3.fromRGB(186, 104, 36),
			Enum.Material.Grass, i * 29,
			{ shape = Enum.PartType.Ball, query = false, name = "ArrivalLeafDrift" })
	end

	-- ROUND 6 detail wave 3: arrival verb dressing -- paper bags
	-- staged by the sign, leaf edge-line along the paver path,
	-- mulch bed under the planters (flat lawn/sign-back critique).
	for i = 0, 2 do
		box(folder, sx + 11 + i * 2.3, 1.15, sz + 3.5, 1.9, 2.3, 1.9,
			Color3.fromRGB(196, 164, 120), Enum.Material.Fabric, i * 14,
			{ collide = true, name = "R6PaperBag" })
		box(folder, sx + 11 + i * 2.3, 2.45, sz + 3.5, 1.7, 0.35, 1.7,
			Color3.fromRGB(186, 104, 36), Enum.Material.Ground, i * 14,
			{ shape = Enum.PartType.Ball, query = false, name = "R6PaperBagLeaves" })
	end
	for i = 1, 6 do
		local t = i / 7
		local px = site.entry[1] + (cx - site.entry[1]) * t * 0.45
		local pz = site.entry[2] + (cz - site.entry[2]) * t * 0.45
		box(folder, px - 4.6, 0.3, pz, 2.6, 0.55, 1.7,
			Color3.fromRGB(176, 96, 36), Enum.Material.Ground, i * 31,
			{ shape = Enum.PartType.Ball, query = false, shadow = false, name = "R6LeafEdgeLine" })
		box(folder, px + 4.6, 0.3, pz + 1.2, 2.6, 0.55, 1.7,
			Color3.fromRGB(150, 74, 32), Enum.Material.Ground, i * 47,
			{ shape = Enum.PartType.Ball, query = false, shadow = false, name = "R6LeafEdgeLine" })
	end
	box(folder, sx, 0.18, sz + 4.6, 24, 0.3, 4.2,
		Color3.fromRGB(84, 62, 42), Enum.Material.Ground, 0,
		{ query = false, shadow = false, name = "R6MulchBed" })
	-- v8: NO leaf parts. Authoritative coverage nodes only (invisible,
	-- server-side); the owner client renders pixel leaf masks
	-- (EditableImage decals) from LeafInit surfaces and erases alpha
	-- along LeafStroke paths -- crisp lines, zero blocks, and ~4k
	-- fewer parts per big site reinvested in world detail.
	instance.leafGrid = {}
	instance.offX, instance.offZ = offX, offZ
	for idx, spec in ipairs(template.leafSpecs) do
		local wp = spec.pos + Vector3.new(offX, 0, offZ)
		local cell = {
			pos = wp, dtype = spec.dtype, hp = spec.hp, maxHp = spec.hp,
			facing = spec.facing, zone = spec.zone, rakeUntil = 0,
			surfIndex = spec.surfIndex, u = spec.u, v = spec.v, idx = idx,
		}
		table.insert(instance.leaf, cell)
		local key = math.floor(wp.X / 6) .. ":" .. math.floor(wp.Y / 6) .. ":" .. math.floor(wp.Z / 6)
		local bucket = instance.leafGrid[key]
		if not bucket then bucket = {}; instance.leafGrid[key] = bucket end
		table.insert(bucket, cell)
	end

	-- tarps: one near the entry/curb, one deep in the property opposite
	-- the street, so herding always has a downhill target per zone.
	buildTarp(instance, folder,
		math.clamp(site.entry[1] + (site.entry[1] < cx and 17 or -17), minX + 11, maxX - 11),
		site.streetZ - site.frontDir * 24, "CURB TARP")
	buildTarp(instance, folder, cx + (cx < site.entry[1] and -w * 0.22 or w * 0.22),
		site.frontDir == 1 and minZ + 20 or maxZ - 20, "BACK TARP")

	-- homeowner NPC (spawned by NPC section; world/OFF still site-local)
	if spawnSiteHomeowner then spawnSiteHomeowner(instance) end

	setOff(0, 0)
	-- parked work truck at the curb + hydrant by the entry (world coords,
	-- OFF=0 so the prop builder does not double-offset)
	local truckLocalX = site.entry[1] + (site.entry[1] < cx and 26 or -26)
	truckLocalX = math.clamp(truckLocalX, minX + 14, maxX - 14)
	local truckPos = Vector3.new(truckLocalX + offX, 0,
		site.streetZ - site.frontDir * 7 + offZ)
	buildWorkTruckProp(folder, truckPos, 90, "free fuel - your job-site truck", false)
	local hydrantLocalX = math.clamp(site.entry[1] - 12, minX + 8, maxX - 8)
	local hydrantZ = site.streetZ - site.frontDir * 16.5
	-- hydrant geometry in local coords needs OFF; refill entry is world
	setOff(offX, offZ)
	makeHydrant(folder, hydrantLocalX, hydrantZ)
	setOff(0, 0)
	table.insert(refillPoints, {
		pos = Vector3.new(hydrantLocalX + offX, 2, hydrantZ + offZ), on = true })

	world = prevWorld
	currentSiteOwner = prevOwner

	-- tag every refill point this build registered as owner-only;
	-- teardown prunes exactly these entries (no leaks)
	for i = refillBefore + 1, #refillPoints do
		refillPoints[i].owner = owner
		table.insert(instance.refillEntries, refillPoints[i])
	end
	instance.partCountSite = partCount - partsBefore
	if instance.partCountSite > CONFIG.SitePartCap then
		CONFIG.logFallbackOnce("site-cap:" .. tostring(template.id), string.format("[LeafBlower] site %s parts=%d over cap %d (streaming off)",
			template.id, instance.partCountSite, CONFIG.SitePartCap))
	end
	slotOwner[slot] = instance
	table.insert(activeInstances, instance)
	return instance
end

-- Full teardown: prune refill/NPC registries, destroy folder (prompts
-- die with it), free the slot, return the part count to baseline.
local function teardownInstance(instance)
	if not instance or instance.tornDown then return end
	instance.tornDown = true
	for _, entry in ipairs(instance.refillEntries) do
		for i = #refillPoints, 1, -1 do
			if refillPoints[i] == entry then table.remove(refillPoints, i) end
		end
	end
	instance.refillEntries = {}
	if instance.homeownerEntry then
		for i = #siteHomeowners, 1, -1 do
			if siteHomeowners[i] == instance.homeownerEntry then
				table.remove(siteHomeowners, i)
			end
		end
		if instance.homeownerEntry.npc then
			for i = #npcs, 1, -1 do
				if npcs[i] == instance.homeownerEntry.npc then table.remove(npcs, i) end
			end
		end
		instance.homeownerEntry = nil
	end
	for i = #activeInstances, 1, -1 do
		if activeInstances[i] == instance then table.remove(activeInstances, i) end
	end
	if slotOwner[instance.slot] == instance then slotOwner[instance.slot] = nil end
	partCount -= instance.partCountSite
	if instance.folder then instance.folder:Destroy() end
	instance.folder = nil
	instance.leaf = {}
	if instance.tier == "big" then promoteBigQueue() end
end
---------------------------------------------------------------- PLAYER DATA
-- (playerData forward-declared near the top for prompt handlers)

local function defaultData()
	return {
		coins = 350, level = 1, xp = 0, jobsDone = 0, starterGrant = true, -- first buy <60s
		tank = TANK_MAX[0],
		nozzle = "fan", rakeOn = false,
		owned = { jet = false, turbo = false, surface = false, rake = false, vacuum = false },
		tiers = { pressure = 0, tank = 0, hose = 0 },
		jobId = nil,               -- active job id
		job = nil,                 -- active private-site instance (v6)
		savedJob = nil,            -- persisted in-progress job (see DATASTORE)
		saveBucket = 0,            -- last saved 5%-progress bucket
		lastProgressSave = 0, progressSavePending = false,
		lastBlow = 0, lastToast = {}, refillToastAt = 0,
		soundVol = 0.7, soundMute = false, lastSoundPref = 0,
		fxParticles = true, fxShake = true, seenIntro = false, detailLevel = "high",
		a11y = nil, -- r8 accessibility prefs (cleaned on use)
		canSave = false, loaded = false,
		prestige = 0, prestigeBase = 0,
		contractDay = 0, contractDaily = 0, contractDailyClaimed = false,
		contractWeek = 0, contractWeekly = 0, contractWeeklyClaimed = false,
		crew = {}, -- persisted hires {id, role}, cap CONFIG.WorkerCap
	}
end

function toast(player, msg)
	R.Toast:FireClient(player, msg)
end

local function toastThrottled(player, key, msg, seconds)
	local d = playerData[player]
	if not d then return end
	local now = os.clock()
	if now - (d.lastToast[key] or 0) >= (seconds or 3) then
		d.lastToast[key] = now
		toast(player, msg)
	end
end

local function tankMax(d) return TANK_MAX[d.tiers.tank] end
local function hoseRange(d) return HOSE_RANGE[d.tiers.hose] end

local function nextPrices(d)
	local p = {}
	if not d.owned.jet then p.nozzle_jet = ONE_TIME_PRICE.nozzle_jet end
	if not d.owned.turbo then p.nozzle_turbo = ONE_TIME_PRICE.nozzle_turbo end
	if not d.owned.surface then p.nozzle_surface = ONE_TIME_PRICE.nozzle_surface end
	if not d.owned.rake then p.rake = ONE_TIME_PRICE.rake end
	if not d.owned.vacuum then p.nozzle_vacuum = ONE_TIME_PRICE.nozzle_vacuum end
	if PRESSURE_PRICE[d.tiers.pressure + 1] then p.pressure = PRESSURE_PRICE[d.tiers.pressure + 1] end
	if TANK_PRICE[d.tiers.tank + 1] then p.tank = TANK_PRICE[d.tiers.tank + 1] end
	if HOSE_PRICE[d.tiers.hose + 1] then p.hose = HOSE_PRICE[d.tiers.hose + 1] end
	-- aliases so either naming convention on the client resolves
	p.jet, p.turbo, p.surface, p.vacuum = p.nozzle_jet, p.nozzle_turbo, p.nozzle_surface, p.nozzle_vacuum
	return p
end

local sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = playerData[player]
	if not d then return end
	local jobState = nil
	if d.job then
		local job = d.job
		local pct = jobPct(job)
		local tip = pct >= 95 and 1.25 or (pct >= 85 and 1.10 or 1.0)
		local bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct
		jobState = {
			id = job.id, name = job.name, pct = pct, pay = job.pay,
			estPay = math.floor(job.pay * pct / 100 * tip
				* (bonusDone and CONFIG.BonusPayMult or 1) + 0.5),
			leafLeft = job.leafLeft, leafTotal = job.leafTotal,
			piled = math.floor(job.piledTotal or 0), bagged = math.floor(job.baggedTotal or 0),
			zones = jobZones(job),
			bonus = { text = job.bonusText, active = job.bonusAnnounced, done = bonusDone },
			estMinutes = job.estMinutes,
			tier = job.tier, finishPct = job.finishPct, bonusAtPct = job.bonusAtPct,
			-- sampled uncleared leaf cells (world): on-site trail/marker
			-- aim at the nearest, never the entry sign
			remaining = (function() local out = {} local stride = math.max(1, math.floor(#(job.leaf or {}) / 160)) for i, c in ipairs(job.leaf or {}) do if i % stride == 0 and (c.hp or 0) > 0 then out[#out + 1] = { x = c.pos.X, y = c.pos.Y, z = c.pos.Z } end end return out end)(),
			pos = { x = job.signWorldPos.x, z = job.signWorldPos.z },
			tarps = (function()
				local out = {}
				for _, t in ipairs(job.tarps or {}) do
					out[#out + 1] = { x = t.pos.X, z = t.pos.Z,
						piled = math.floor(t.piled or 0) }
				end
				return out
			end)(),
		}
	end
	local jobList = {}
	for _, job in ipairs(jobOrder) do
		local row = {
			id = job.id, name = job.name, level = job.level, pay = job.pay,
			estMinutes = job.estMinutes, sizeLabel = job.sizeLabel,
			tier = job.tier, finishPct = job.finishPct, bonusAtPct = job.bonusAtPct,
			locked = d.level < job.level,
			taken = false, -- private sites: another player never blocks you
			cooldown = 0,  -- sites rebuild fresh; no shared-property cooldown
		}
		if d.savedJob and d.savedJob.jobId == job.id and job.leafTotal > 0 then
			row.savedPct = math.floor(#d.savedJob.cleaned / job.leafTotal * 1000) / 10
		end
		table.insert(jobList, row)
	end
	R.StateUpdate:FireClient(player, {
		coins = d.coins, level = d.level, xp = math.floor(d.xp), xpNext = xpForNext(d.level),
		jobsDone = d.jobsDone or 0,
		tank = math.floor(d.tank), tankMax = tankMax(d),
		nozzle = d.nozzle, rakeOn = d.rakeOn,
		owned = { jet = d.owned.jet, turbo = d.owned.turbo, surface = d.owned.surface, rake = d.owned.rake, vacuum = d.owned.vacuum },
		tiers = { pressure = d.tiers.pressure, tank = d.tiers.tank, hose = d.tiers.hose },
		hoseRange = hoseRange(d),
		location = d.job and "site" or "hub",
		site = d.job and { slot = d.job.slot, jobId = d.job.id } or nil,
		hubPos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z }, -- spawn plaza (no job board)
		shopPos = { x = CONFIG.ShopPos.X, z = CONFIG.ShopPos.Z },
		truck = R5.stateFor(player),
		coop = R5.coopState(player, d),
		progression = R6.stateFor and R6.stateFor(d) or nil,
		job = jobState, jobs = jobList, prices = nextPrices(d),
		bigQueuePos = bigQueuePos(player),
		bigSitesActive = activeBigCount(),
		maxConcurrentBigSites = CONFIG.MaxConcurrentBigSites,
		soundVol = d.soundVol, soundMute = d.soundMute,
		fxParticles = d.fxParticles ~= false, fxShake = d.fxShake ~= false,
		detailLevel = d.detailLevel == "balanced" and "balanced" or "high",
		seenIntro = d.seenIntro == true,
		a11y = R8.cleanA11y(nil, d.a11y),
		crew = d.crew or {},
		workerDefs = CONFIG.workerDefsState(d, d.job),
	})
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Coins.Value = d.coins
		ls.Level.Value = d.level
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
			warn("[state-safety] Leaf sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = (function() local ok, rows = pcall(function() local rows = {} for _, job in ipairs(jobOrder) do rows[#rows+1] = { id = job.id, name = job.name, level = job.level, pay = job.pay, estMinutes = job.estMinutes, sizeLabel = job.sizeLabel, tier = job.tier, finishPct = job.finishPct, bonusAtPct = job.bonusAtPct, locked = false, taken = false, cooldown = 0 } end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), shifts = {}, job = nil, location = "hub", jobsDone = 0,
				tiers = {}, prices = {}, owned = {}, upgrades = {}, upgradeDefs = {},
				tools = {}, workers = {}, workerDefs = {}, palette = {},
				settings = {}, sound = {}, soundVol = 0.8, soundMute = false,
				seasonal = { enabled = false, name = "" }, seasonal2 = { enabled = false, name = "" },
				coop = { enabled = false, members = {}, candidates = {}, roster = {}, crew = 0, maxCrew = 0 },
				hubPos = { x = 0, z = 58 }, shopPos = { x = 0, z = 0 },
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

local function addXP(player, amount)
	local d = playerData[player]
	if not d then return end
	d.xp = finiteNum(d.xp, 0, 0, 10000) + finiteNum(amount, 0, 0, 1000)
	while d.level < 99 and d.xp >= xpForNext(d.level) do
		d.xp -= xpForNext(d.level)
		d.level += 1
		toast(player, "Level up! You are now level " .. d.level)
	end
end

---------------------------------------------------------------- DATASTORE (session-locked, no-wipe on load failure)
local store = nil
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)

local function serialize(d, releasing)
	return {
		coins = d.coins, level = d.level, xp = d.xp, jobsDone = d.jobsDone or 0,
		nozzle = d.nozzle, rakeOn = d.rakeOn,
		soundVol = d.soundVol, soundMute = d.soundMute,
		fxParticles = d.fxParticles ~= false, fxShake = d.fxShake ~= false,
		detailLevel = d.detailLevel == "balanced" and "balanced" or "high",
		seenIntro = d.seenIntro == true, starterGrant = d.starterGrant == true,
		a11y = R8.cleanA11y(nil, d.a11y),
		owned = d.owned, tiers = d.tiers,
		savedJob = d.savedJob,
		crew = CONFIG.cleanCrew(d.crew),
		prestige = d.prestige or 0, prestigeBase = d.prestigeBase or 0,
		contractDay = d.contractDay or 0, contractDaily = d.contractDaily or 0,
		contractDailyClaimed = d.contractDailyClaimed == true,
		contractWeek = d.contractWeek or 0, contractWeekly = d.contractWeekly or 0,
		contractWeeklyClaimed = d.contractWeeklyClaimed == true,
		lock = (not releasing and game.JobId ~= "") and { jobId = game.JobId, time = os.time() } or nil,
	}
end

-- SAVE/RESUME in-progress job (35-min projects must survive leaving).
-- Persisted shape: { v, jobId, leafTotal, cleaned = {patch indices},
-- bonusActive, bonusDone }. Patch index = position in job.leaf, which is
-- deterministic across servers (seeded build, static surfaces); v +
-- leafTotal guard against surface-layout changes between versions.
-- One saved slot per player. Taking a different job warns, and the slot is
-- only overwritten once the new job actually saves cleaned progress, so
-- peeking at another job never destroys saved work. Finishing clears it.
-- Sites are private and rebuild fresh; the saved cleaned set
-- applies to the fresh leaf when the player retakes the job.
local function validateSavedJob(raw)
	if type(raw) ~= "table" or type(raw.jobId) ~= "string" then return nil end
	local job = jobs[raw.jobId]
	if not job then return nil end
	if raw.v ~= CONFIG.SaveSurfaceVersion then return nil end
	if raw.leafTotal ~= job.leafTotal then return nil end
	if type(raw.cleaned) ~= "table" then return nil end
	local seen, cleaned, scanned = {}, {}, 0
	for _, idx in pairs(raw.cleaned) do
		scanned += 1
		if scanned > job.leafTotal * 2 then return nil end -- corrupt/huge: discard
		if type(idx) == "number" and idx == math.floor(idx)
			and idx >= 1 and idx <= job.leafTotal and not seen[idx] then
			seen[idx] = true
			table.insert(cleaned, idx)
		end
	end
	if #cleaned == 0 then return nil end
	table.sort(cleaned)
	return {
		v = CONFIG.SaveSurfaceVersion, jobId = raw.jobId, leafTotal = job.leafTotal,
		cleaned = cleaned,
		bonusActive = raw.bonusActive == true, bonusDone = raw.bonusDone == true,
		piled = math.floor(finiteNum(raw.piled, 0, 0, job.leafTotal)),
		bagged = math.floor(finiteNum(raw.bagged, 0, 0, job.leafTotal)),
		workerCleared = CONFIG.cleanWorkerCleared(raw.workerCleared),
	}
end

-- Snapshot the active job's cleaned patches into d.savedJob. Called by
-- saveData so every save path (5% trigger, zone complete, autosave,
-- PlayerRemoving, BindToClose, finish) persists current progress.
local function refreshSavedJob(player)
	local d = playerData[player]
	if not d or not d.job then return end
	local job = d.job
	if job.owner ~= player then return end
	local cleaned = {}
	for i, patch in ipairs(job.leaf) do
		if patch.hp <= 0 then table.insert(cleaned, i) end
	end
	-- Never overwrite a different job's saved progress with an untouched
	-- job: the slot only changes hands once new progress exists.
	if #cleaned == 0 and d.savedJob and d.savedJob.jobId ~= job.id then return end
	if #cleaned == 0 then
		if d.savedJob and d.savedJob.jobId == job.id then d.savedJob = nil end
		return
	end
	d.savedJob = {
		v = CONFIG.SaveSurfaceVersion, jobId = job.id, leafTotal = job.leafTotal,
		cleaned = cleaned,
		bonusActive = job.bonusAnnounced,
		bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct,
		piled = math.floor(job.piledTotal or 0), bagged = math.floor(job.baggedTotal or 0),
		workerCleared = CONFIG.workerClearedSave(job.workerCleared),
	}
end

local function loadData(player)
	local d = defaultData()
	playerData[player] = d
	if not store then return d end
	local key = "Player_" .. player.UserId
	local ok, saved = pcall(function()
		return store:UpdateAsync(key, function(old)
			if type(old) == "table" and type(old.lock) == "table"
				and game.JobId ~= "" and old.lock.jobId ~= game.JobId
				and os.time() - (old.lock.time or 0) < 180 then
				return nil -- locked by another live session: abort, do not touch
			end
			local base = type(old) == "table" and old or {}
			if game.JobId ~= "" then base.lock = { jobId = game.JobId, time = os.time() } end
			return base
		end)
	end)
	if not ok or saved == nil then
		-- Load failed or session-locked elsewhere: play on defaults, NEVER save (no-wipe).
		d.canSave = false
		d.loaded = false
		if ok and saved == nil then
			task.delay(2, function()
				if player.Parent then toast(player, "Your save is locked in another server - progress here will not save.") end
			end)
		end
		return d
	end
	d.canSave = true
	d.loaded = true
	d.coins = math.floor(finiteNum(saved.coins, 0, 0, 1000000))
	d.level = math.floor(finiteNum(saved.level, 1, 1, 99))
	d.xp = finiteNum(saved.xp, 0, 0, 10000)
	d.jobsDone = math.floor(finiteNum(saved.jobsDone, 0, 0, 100000))
	if type(saved.owned) == "table" then
		for k in pairs(d.owned) do d.owned[k] = saved.owned[k] == true end
	end
	if type(saved.tiers) == "table" then
		d.tiers.pressure = math.clamp(math.floor(finiteNum(saved.tiers.pressure, 0, 0, 99)), 0, #PRESSURE_PRICE)
		d.tiers.tank = math.clamp(math.floor(finiteNum(saved.tiers.tank, 0, 0, 99)), 0, #TANK_PRICE)
		d.tiers.hose = math.clamp(math.floor(finiteNum(saved.tiers.hose, 0, 0, 99)), 0, #HOSE_PRICE)
	end
	if type(saved.nozzle) == "string" and NOZZLES[saved.nozzle]
		and (saved.nozzle == "fan" or d.owned[saved.nozzle]) then
		d.nozzle = saved.nozzle
	end
	d.rakeOn = saved.rakeOn == true and d.owned.rake
	d.soundVol = finiteNum(saved.soundVol, 0.7, 0, 1)
	d.soundMute = saved.soundMute == true
	d.fxParticles = saved.fxParticles ~= false
	d.fxShake = saved.fxShake ~= false
	d.seenIntro = saved.seenIntro == true or d.jobsDone > 0
	-- one-time starter grant for pre-grant saves that never bought/worked
	d.starterGrant = saved.starterGrant == true
	if not d.starterGrant then
		d.starterGrant = true
		local bought = d.tiers.pressure + d.tiers.tank + d.tiers.hose > 0
			or d.owned.jet or d.owned.turbo or d.owned.surface
			or d.owned.rake or d.owned.vacuum
		if d.jobsDone == 0 and not bought and d.coins < 350 then d.coins = 350 end
	end
	d.detailLevel = saved.detailLevel == "balanced" and "balanced" or "high"
	d.a11y = R8.cleanA11y(saved.a11y, nil)
		d.savedJob = validateSavedJob(saved.savedJob)
	d.prestige = math.floor(finiteNum(saved.prestige, 0, 0, CONFIG.Prestige.Max))
	d.prestigeBase = math.floor(finiteNum(saved.prestigeBase, 0, 0, 100000))
	d.contractDay = math.floor(finiteNum(saved.contractDay, 0, 0, 100000))
	d.contractDaily = math.floor(finiteNum(saved.contractDaily, 0, 0, 1000))
	d.contractDailyClaimed = saved.contractDailyClaimed == true
	d.contractWeek = math.floor(finiteNum(saved.contractWeek, 0, 0, 20000))
	d.contractWeekly = math.floor(finiteNum(saved.contractWeekly, 0, 0, 1000))
	d.contractWeeklyClaimed = saved.contractWeeklyClaimed == true
	d.crew = CONFIG.cleanCrew(saved.crew)
	d.tank = tankMax(d)
	return d
end

local function saveData(player, releasing)
	local d = playerData[player]
	if not d or not d.canSave or not store then return end
	refreshSavedJob(player) -- persist in-progress job with every save
	d.lastProgressSave = os.clock()
	d.progressSavePending = false
	local key = "Player_" .. player.UserId
	local payload = serialize(d, releasing)
	pcall(function()
		store:UpdateAsync(key, function(old)
			if type(old) == "table" and type(old.lock) == "table"
				and game.JobId ~= "" and old.lock.jobId ~= game.JobId
				and os.time() - (old.lock.time or 0) < 180 then
				return nil -- another session took the lock; do not overwrite
			end
			return payload
		end)
	end)
end

---------------------------------------------------------------- WAND TOOL (5 visual tiers by pressure)
local TIER_COLORS = {
	[0] = Color3.fromRGB(140, 146, 154), Color3.fromRGB(52, 130, 220), Color3.fromRGB(64, 190, 110),
	Color3.fromRGB(240, 130, 40), Color3.fromRGB(250, 196, 40),
}
local NOZZLE_TIP_COLORS = {
	fan = Color3.fromRGB(120, 200, 240), jet = Color3.fromRGB(240, 160, 60),
	turbo = Color3.fromRGB(220, 60, 60), surface = Color3.fromRGB(90, 200, 120),
	vacuum = Color3.fromRGB(150, 90, 200), rake = Color3.fromRGB(196, 110, 38),
}

local function toolPart(tool, handle, size, offset, color, material, shape, mesh)
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = offset
	p.Color = color
	p.Material = material
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false -- wave 4: held-tool decor
	p.Massless = true
	if shape then p.Shape = shape end
	if mesh then
		local m = Instance.new("SpecialMesh")
		m.MeshType = mesh
		m.Parent = p
	end
	p.Parent = tool
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = p
	weld.Parent = p
	return p
end

local function giveTool(player)
	local d = playerData[player]
	if not d then return end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then return end
	-- Crew C: a buy/nozzle/rake refresh must not silently unequip --
	-- the objective then hid START/job text behind "equip" (and 1-5
	-- select nozzles, they do not equip the tool).
	local wasEquipped = player.Character
		and player.Character:FindFirstChild("LeafBlowerTool") ~= nil
	for _, loc in ipairs({ backpack, player.Character }) do
		if loc then
			local old = loc:FindFirstChild("LeafBlowerTool")
			if old then old:Destroy() end
		end
	end
	local tier = d.tiers.pressure
	local color = TIER_COLORS[tier]
	local tool = Instance.new("Tool")
	tool.Name = "LeafBlowerTool"
	tool.ToolTip = "Leaf Blower - hold click, aim the wind cone, herd to a tarp"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.45, 1.7, 0.45)
	handle.Color = C.black
	handle.Material = Enum.Material.Rubber
	handle.Anchored = false
	handle.CanCollide = false
	handle.CastShadow = false -- wave 4: held-tool decor
	handle.Massless = true
	handle.Parent = tool
	local barrelLen = 2.6 + tier * 0.55
	-- pump body + barrel pointing forward (-Z) + nozzle tip colored by nozzle type
	toolPart(tool, handle, Vector3.new(0.85 + tier * 0.12, 1.1, 1.7), CFrame.new(0, 0.95, -0.5),
		color, Enum.Material.Metal)
	toolPart(tool, handle, Vector3.new(0.34, barrelLen, 0.34),
		CFrame.new(0, 1.25, -1.2 - barrelLen / 2) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, Enum.PartType.Cylinder)
	toolPart(tool, handle, Vector3.new(0.75, 1.0, 0.75),
		CFrame.new(0, 1.25, -1.35 - barrelLen) * CFrame.Angles(math.rad(-90), 0, 0),
		NOZZLE_TIP_COLORS[d.rakeOn and "rake" or d.nozzle] or C.metal, Enum.Material.Metal, nil, Enum.MeshType.Wedge --[[no cone member in MeshType; Wedge approximates it]])
	if d.rakeOn and d.owned.rake then -- rake head: crossbar + tines
		toolPart(tool, handle, Vector3.new(2.4, 0.22, 0.3), CFrame.new(0, 0.7, -1.7 - barrelLen),
			C.wood, Enum.Material.Wood)
		for i = -5, 5 do
			toolPart(tool, handle, Vector3.new(0.09, 0.7, 0.09),
				CFrame.new(i * 0.22, 0.35, -1.85 - barrelLen) * CFrame.Angles(math.rad(24), 0, 0),
				C.metal, Enum.Material.Metal)
		end
	elseif d.nozzle == "surface" then -- wide sweep head
		toolPart(tool, handle, Vector3.new(2.6, 0.35, 1.1), CFrame.new(0, 0.95, -1.6 - barrelLen),
			NOZZLE_TIP_COLORS.surface, Enum.Material.Metal)
	end
	-- detergent canister under the body (rake cannon = bigger, white)
	toolPart(tool, handle, Vector3.new(0.8, 1.3, 0.8),
		CFrame.new(0, 0.1, -0.9) * CFrame.Angles(0, 0, math.rad(90)),
		d.owned.rake and Color3.fromRGB(245, 245, 250) or Color3.fromRGB(90, 170, 230),
		Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	toolPart(tool, handle, Vector3.new(0.3, 0.7, 0.3), CFrame.new(0, 0.55, 0.35),
		C.red, Enum.Material.SmoothPlastic) -- trigger
	if tier >= 2 then -- side pressure tanks appear from tier 2
		for _, sx in ipairs({ -0.75, 0.75 }) do
			toolPart(tool, handle, Vector3.new(0.55, 1.7, 0.55),
				CFrame.new(sx, 0.85, -0.4) * CFrame.Angles(0, 0, math.rad(90)),
				color, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
	end
	if tier >= 4 then -- gold crown ring on the max pump
		toolPart(tool, handle, Vector3.new(1.15, 0.4, 1.15),
			CFrame.new(0, 1.7, -0.5) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 220, 90), Enum.Material.Neon, Enum.PartType.Cylinder)
	end
	-- R9 TOOL ORIGIN: wind FX must start at the nozzle cone tip, not the
	-- handle (client nozzleTip() reads this Attachment; fallback was
	-- handle+1.4 forward, ~4 studs short/low of the real cone).
	local tipAtt = Instance.new("Attachment")
	tipAtt.Name = "Nozzle"
	local tipZ = -1.85 - barrelLen
	if d.rakeOn and d.owned.rake then tipZ = -2.1 - barrelLen
	elseif d.nozzle == "surface" then tipZ = -2.15 - barrelLen end
	tipAtt.Position = Vector3.new(0, (d.rakeOn and d.owned.rake) and 0.7 or 1.25, tipZ)
	tipAtt.Parent = handle
	tool.Parent = backpack
	if wasEquipped and player.Character then
		local hum0 = player.Character:FindFirstChildOfClass("Humanoid")
		if hum0 then pcall(function() hum0:EquipTool(tool) end) end
	end
	-- backpack water tank welded to the torso
	local char = player.Character
	local torso = char and (char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso"))
	if torso then
		local oldTank = char:FindFirstChild("BackpackTank")
		if oldTank then oldTank:Destroy() end
		local tankModel = Instance.new("Model")
		tankModel.Name = "BackpackTank"
		local tankPart = Instance.new("Part")
		tankPart.Name = "Tank"
		local tankScale = 1 + d.tiers.tank * 0.16
		tankPart.Size = Vector3.new(1.7 * tankScale, 2.5 * tankScale, 1.7 * tankScale)
		tankPart.Color = Color3.fromRGB(196, 84, 32) -- fuel tank orange
		tankPart.Material = Enum.Material.Metal
		tankPart.Shape = Enum.PartType.Cylinder
		tankPart.Anchored = false
		tankPart.CanCollide = false
		tankPart.CanQuery = false
		tankPart.CastShadow = false -- wave 4: held-tool decor
		tankPart.Massless = true
		tankPart.CFrame = torso.CFrame * CFrame.new(0, 0.1, 1.05) * CFrame.Angles(0, 0, math.rad(90))
		tankPart.Parent = tankModel
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = torso
		weld.Part1 = tankPart
		weld.Parent = tankPart
		tankModel.Parent = char
	end
end

---------------------------------------------------------------- JOB FLOW
function broadcastState()
	for _, p in ipairs(Players:GetPlayers()) do sendState(p) end
end

local function teleportPlayer(player, pos, lookPos)
	if R5.byPlayer[player] then R5.exit(player, false, true) end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then return false end
	if lookPos then
		root.CFrame = CFrame.lookAt(pos, Vector3.new(lookPos.X, pos.Y, lookPos.Z))
	else
		root.CFrame = CFrame.new(pos)
	end
	root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	return true
end

-- v8: send the owner client everything needed to build pixel leaf
-- masks for this site: washable surfaces (world coords), leaf-type
-- weights, deterministic seed, and already-cleaned node positions
-- (resume: client pre-erases discs there; exact % stays server-side).
function sendLeafInit(player, job)
	local template = job.template
	local surfaces = {}
	for i, surf in ipairs(template.surfaces) do
		surfaces[i] = {
			cx = surf.c[1] + job.offX, cy = surf.c[2], cz = surf.c[3] + job.offZ,
			w = surf.w, h = surf.h, facing = surf.facing,
			dry = surf.weights.dry or 0, drift = surf.weights.drift or 0,
			wet = surf.weights.wet or 0, twig = surf.weights.twig or 0,
			tiltDeg = surf.tilt and surf.tilt.deg or 0,
			upZ = surf.tilt and surf.tilt.upZ or 0,
		}
	end
	local cleaned = {}
	for _, cell in ipairs(job.leaf) do
		if cell.hp <= 0 then
			table.insert(cleaned, { cell.surfIndex, cell.u, cell.v })
		end
	end
	local seed = 7000
	for i, t in ipairs(jobOrder) do if t.id == job.id then seed = 7000 + i * 131 end end
	R.LeafInit:FireClient(player, { jobId = job.id, seed = seed,
		surfaces = surfaces, cleaned = cleaned,
		entryX = job.entryPos.X, entryZ = job.entryPos.Z,
		coop = R5.initPayload(job) })
end

bagPileFn = function(player, instance, tarp)
	local d = playerData[player]
	if not d then return end
	-- prompt spam guard, per tarp (bagging several tarps in a row is legit)
	if tarp.lastBagBy == player
		and os.clock() - (tarp.lastBagAt or 0) < 0.4 then return end
	tarp.lastBagBy, tarp.lastBagAt = player, os.clock()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		toastThrottled(player, "deadb", "Pile kept - respawn and bag it when you're back.", 4)
		return
	end
	if d.job ~= instance or not R5.isMember(instance, player) then
		toastThrottled(player, "nottarp", "That tarp belongs to another site - bag piles on your own job.", 4)
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root or (root.Position - tarp.pos).Magnitude > 20 then
		toastThrottled(player, "farb", "Stand by the tarp to bag the pile.", 4)
		return
	end
	if (tarp.piled or 0) < 15 then
		toast(player, "This pile is too small to bag - herd more leaves onto the tarp first.")
		return
	end
	local amount = math.floor(tarp.piled)
	tarp.piled = 0
	tarp.bagged = (tarp.bagged or 0) + amount
	instance.piledTotal = math.max(0, (instance.piledTotal or 0) - amount)
	instance.baggedTotal = (instance.baggedTotal or 0) + amount
	instance.bagCount = (instance.bagCount or 0) + 1
	updatePileVisual(tarp)
	addXP(player, amount * 0.01)
	if instance.bagCount % 3 == 0 then
		instance.bagBonus = (instance.bagBonus or 0) + 25
		toast(player, string.format("Bagged pile #%d! Neat-yard streak: +25 coins banked for payday.", instance.bagCount))
	else
		toast(player, string.format("Bagged a pile! %d leaf-mass in paper bags. Bagged leaves earn a pay tip.", amount))
	end
	saveData(player, false)
	sendState(player)
end

R5.onJoin = function(player, job)
	local d = playerData[player]
	d.job = job
	d.jobId = job.id
	teleportPlayer(player, job.entryPos + Vector3.new(4, 0, 0), job.lookPos)
	sendLeafInit(player, job)
	giveTool(player)
	toast(player, "Joined " .. job.owner.Name .. "'s co-op job -- shared leaves, equal pay split, owner finishes.")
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

local function finishJob(player, auto)
	local d = playerData[player]
	if not d or not d.job then return end
	local job = d.job
	if not auto and job.members and job.owner ~= player then
		toast(player, "Only the job owner can finish -- ask " .. job.owner.Name .. " (pay splits equally).")
		return
	end
	-- auto-finish at 100% may be triggered by either member; pay owner-anchored
	local finisher = player
	if job.members and job.owner ~= player and playerData[job.owner] then
		player = job.owner
		d = playerData[player]
	end
	local pct = jobPct(job)
	if not auto and pct < job.finishPct then
		toast(player, string.format("Only %.1f%% cleared - reach %d%% before finishing.", pct, job.finishPct))
		return
	end
	if (job.piledTotal or 0) > math.max(60, job.leafTotal * 0.12) then
		toast(player, "Big pile still on a tarp - bag it (hold E at the tarp) before finishing. Unbagged piles blow back!")
		return
	end
	local tipMult = pct >= 95 and 1.25 or (pct >= 85 and 1.10 or 1.0)
	local cleared = math.max(1, job.leafTotal - job.leafLeft)
	tipMult *= 1 + 0.10 * math.clamp((job.baggedTotal or 0) / cleared, 0, 1) -- bagged tip up to +10%
	local bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct
	local firstBonus = (d.jobsDone or 0) == 0 and 150 or 0
	local pay = math.floor((math.floor(job.pay * pct / 100 * tipMult
		* (bonusDone and CONFIG.BonusPayMult or 1) + 0.5)
		+ firstBonus + (job.bagBonus or 0)) * R6.payMult(d)) -- prestige/seasonal
	d.jobsDone = (d.jobsDone or 0) + 1
	R6.contractTick(player)
	-- Round 4 late game: ranks continue past Legend, one-time bonus.
	local rankInfo = ({ [1] = { "Crew", 50 }, [3] = { "Regular", 100 },
		[6] = { "Pro", 200 }, [10] = { "Veteran", 350 },
		[16] = { "Foreman", 600 }, [25] = { "Leaf Legend", 1000 },
		[40] = { "Harvest", 1750 }, [60] = { "Canopy", 3000 },
		[100] = { "Eternal Autumn", 6000 } })[d.jobsDone]
	if rankInfo then
		local rn, bonus = rankInfo[1], rankInfo[2]
		task.delay(1.2, function()
			toast(player, string.format("RANK UP: %s! +%d bonus coins. Next rank is in STATS (left rail).", rn, bonus))
		end)
		-- bonus folded into pay below via d.coins after pay lands
		d.rankBonusPending = bonus
	end
	local members = R5.membersOf(job)
	local share = math.floor(pay / #members)
	local ownerShare = pay - share * (#members - 1)
	R5.flush(job)
	local wageDue, wageNames = CONFIG.crewWageDue(d, job, ownerShare)
	ownerShare -= wageDue
	d.coins += ownerShare + (d.rankBonusPending or 0)
	d.rankBonusPending = nil
	pay = ownerShare -- toast below reports owner's share
	addXP(player, job.pay / 36)
	d.job = nil
	d.jobId = nil
	if d.savedJob and d.savedJob.jobId == job.id then d.savedJob = nil end
	saveData(player, false) -- bank pay + clear saved progress immediately
	R.LeafClear:FireClient(player)
	teardownInstance(job)
	teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20)) -- look north across plaza to shop
	local tipNote = tipMult > 1 and string.format(" (includes %.1f%% tip!)", (tipMult - 1) * 100) or ""
	if bonusDone then
		tipNote ..= " Bonus earned: +15% pay!"
	end
	if firstBonus > 0 then
		tipNote ..= " First-job bonus +150 toward your next SHOP upgrade!"
	end
	if (job.bagBonus or 0) > 0 then
		tipNote ..= string.format(" Bag streaks +%d.", job.bagBonus)
	end
	if wageDue > 0 then
		tipNote ..= string.format(" Crew wages -%d (%s).", wageDue,
			table.concat(wageNames, ", "))
	end
	if auto then
		toast(player, string.format("100%% cleared and bagged! %s complete: +%d coins%s Back at the hub.", job.name, pay, tipNote))
	else
		toast(player, string.format("%s finished at %.1f%%: +%d coins%s Back at the hub.", job.name, pct, pay, tipNote))
	end
	for _, member in ipairs(members) do
		if member ~= player and playerData[member] then
			local md = playerData[member]
			md.jobsDone = (md.jobsDone or 0) + 1
			R6.contractTick(member)
			md.coins += share
			addXP(member, job.pay / 36)
			md.job = nil
			md.jobId = nil
			if md.savedJob and md.savedJob.jobId == job.id then md.savedJob = nil end
			R.LeafClear:FireClient(member)
			teleportPlayer(member, HUB_SPAWN, Vector3.new(0, 3.2, 20)) -- look north across plaza to shop
			toast(member, string.format("Co-op job done at %.1f%%. Your equal share: %d coins.", pct, share))
			saveData(member, false)
		end
	end
	broadcastState()
end

-- LeaveJob: abandon the site, progress saved, return to hub.
local function leaveJob(player)
	local d = playerData[player]
	if not d then return end
	if not d.job then
		toast(player, "You are already at the hub. TAKE A JOB (top-right) starts work!")
		return
	end
	local job = d.job
	local pct = jobPct(job)
	local detach = R5.detach(player, job)
	if detach then
		if detach == "promoted" and d.savedJob
			and d.savedJob.jobId == job.id then d.savedJob = nil end
		R.LeafClear:FireClient(player)
		d.job = nil
		d.jobId = nil
		teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20)) -- look north across plaza to shop
		toast(player, detach == "promoted"
			and "Back at the hub. Your partner now owns the job and its progress."
			or "Back at the hub. The job continues with its owner.")
		saveData(player, false)
		broadcastState()
		return
	end
	saveData(player, false) -- snapshots cleaned indices before teardown
	R.LeafClear:FireClient(player)
	d.job = nil
	d.jobId = nil
	teardownInstance(job)
	teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20)) -- look north across plaza to shop
	if pct > 0 then
		toast(player, string.format("Left %s at %.1f%% - progress saved. Retake it in TAKE A JOB to resume your site.", job.name, pct))
	else
		toast(player, string.format("Left %s - back at the hub.", job.name))
	end
	broadcastState()
end
leaveJobFn = leaveJob
R.LeaveJob.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if d and os.clock() - (d.lastLeave or 0) < 0.3 then return end
	if d then d.lastLeave = os.clock() end
	leaveJob(player)
end)

-- Apply saved cleaned indices to the fresh private site. Exact %:
-- leaf starts untouched, so counts decrement once per saved index.
local function applySavedProgress(player, job)
	local d = playerData[player]
	local saved = d and d.savedJob
	if not saved or saved.jobId ~= job.id then return false end
	for _, idx in ipairs(saved.cleaned) do
		local patch = job.leaf[idx]
		if patch and patch.hp > 0 then
			patch.hp = 0
			patch.rakeUntil = 0
			job.leafLeft -= 1
			job.zoneLeft[patch.zone] = (job.zoneLeft[patch.zone] or 1) - 1
			updatePatchVisual(patch)
		end
	end
	-- restore pile/bagged mass onto the first tarp (counts exact; which
	-- tarp held it is cosmetic)
	job.piledTotal = saved.piled or 0
	job.baggedTotal = saved.bagged or 0
	-- restore who already earned a wage on this job (before the
	-- possible auto-finish below) so resume cannot dodge it
	job.workerCleared = CONFIG.cleanWorkerCleared(saved.workerCleared)
	if job.tarps and job.tarps[1] then
		job.tarps[1].piled = job.piledTotal
		job.tarps[1].bagged = job.baggedTotal
		updatePileVisual(job.tarps[1])
	end
	job.bonusAnnounced = saved.bonusActive or jobPct(job) >= job.bonusAtPct
	d.saveBucket = math.floor(jobPct(job) / 5)
	if job.leafLeft <= 0 then
		finishJob(player, true) -- saved set completed the property: pay out
	end
	return true
end

-- On join do NOT teleport or auto-claim: the player stays at the hub
-- and the saved job waits in TAKE A JOB (savedPct) until TakeJob
-- rebuilds their private site and applies the cleaned indices.
local function notifySavedJob(player)
	local d = playerData[player]
	if not d or d.job or not d.savedJob then return end
	local template = jobs[d.savedJob.jobId]
	if not template then return end
	local pct = template.leafTotal > 0
		and math.floor(#d.savedJob.cleaned / template.leafTotal * 1000) / 10 or 0
	task.delay(2, function()
		if player.Parent and playerData[player] == d and not d.job then
			toast(player, string.format("Saved job waiting: %s at %.1f%% - take it in TAKE A JOB to resume your site.", template.name, pct))
		end
	end)
end

local function takeJob(player, jobId, fromQueue)
	if R5.byPlayer[player] then
		toast(player, "The vacuum truck is a parked display.")
		return
	end
	local d = playerData[player]
	if not d or type(jobId) ~= "string" then return end
	if not fromQueue and os.clock() - (d.lastTake or 0) < 0.45 then return end
	d.lastTake = os.clock()
	local template = jobs[jobId]
	if not template then
		toastThrottled(player, "badjob", "That job is not available any more - reopen TAKE A JOB.", 3)
		return
	end
	if d.job then
		toast(player, "Finish or leave your current job first: " .. d.job.name .. " (Leave returns you to the hub, progress saved)")
		return
	end
	if d.level < template.level then
		toast(player, string.format("%s needs level %d (you are %d).", template.name, template.level, d.level))
		return
	end
	-- Wave 4 cap: BIG queues at the cap, QUICK always goes through
	-- (and taking a QUICK job leaves the BIG queue).
	if template.tier == "big" and not fromQueue
		and activeBigCount() >= CONFIG.MaxConcurrentBigSites then
		local pos = bigQueuePos(player)
		if pos then
			bigQueue[pos].jobId = jobId
		else
			bigQueue[#bigQueue + 1] = { player = player, jobId = jobId }
			pos = #bigQueue
		end
		toast(player, string.format(
			"All %d BIG sites are busy - you are #%d in line for %s. "
				.. "You will travel automatically when one opens. "
				.. "QUICK jobs are open right now (taking one leaves the line).",
			CONFIG.MaxConcurrentBigSites, pos, template.name))
		broadcastState()
		return
	end
	dequeueBig(player)
	local slot = allocSlot()
	if not slot then
		toast(player, "All job sites are busy right now - hang out at the hub and try again in a minute.")
		return
	end
	-- Guarded build: a builder error must not leak the slot, orphan
	-- the folder/refill points, corrupt world/OFF for later builds,
	-- or leave the player at the hub with no explanation.
	local prevWorld, prevOwner = world, currentSiteOwner
	local refillBefore = #refillPoints
	local okBuild, job = pcall(buildSiteInstance, player, template, slot)
	if not okBuild or type(job) ~= "table" or not job.folder
		or not job.folder.Parent or #job.folder:GetDescendants() < 50
		or #(job.leaf or {}) == 0 or #(job.tarps or {}) == 0 then
		world, currentSiteOwner = prevWorld, prevOwner
		setOff(0, 0)
		if slotOwner[slot] and slotOwner[slot].owner == player then
			slotOwner[slot] = nil
		end
		for i = #refillPoints, refillBefore + 1, -1 do
			table.remove(refillPoints, i)
		end
		for i = #activeInstances, 1, -1 do
			if activeInstances[i].slot == slot then
				if activeInstances[i].folder then
					activeInstances[i].folder:Destroy()
				end
				table.remove(activeInstances, i)
			end
		end
		local orphan = worldRoot:FindFirstChild(
			string.format("Site_%d_%s", slot, template.id))
		if orphan then orphan:Destroy() end
		toast(player, "That job site failed to build - you are still at the hub, "
			.. "nothing was charged. Try taking the job again.")
		broadcastState()
		return
	end
	d.job = job
	d.jobId = job.id
	d.saveBucket = 0
	job.bonusAnnounced = false
	local resumed = false
	if d.savedJob and d.savedJob.jobId == job.id then
		resumed = applySavedProgress(player, job)
		if d.job ~= job then return end -- auto-finished at 100%, already back at hub
	end
	sendLeafInit(player, job) -- client builds leaf masks while arriving
	if not teleportPlayer(player, job.entryPos, job.lookPos) then
		toast(player, "Your site is built but your character was not ready to "
			.. "travel - respawn, then Return to hub and retake the job.")
	end
	if resumed then
		toast(player, string.format("Resumed %s at %.1f%% - your private site is ready.", job.name, jobPct(job)))
	else
		if d.savedJob then
			toast(player, string.format("Heads up: your saved progress on %s will be replaced once you start clearing %s.",
				jobs[d.savedJob.jobId].name, job.name))
		end
		local zoneNames = {}
		for _, z in ipairs(jobZones(job)) do table.insert(zoneNames, z.name) end
		toast(player, string.format("Job taken: %s (%s, ~%g min) - %d coins at 100%%. Your private site: clear %s - finish at %d%%+!",
			job.name, job.sizeLabel, job.estMinutes, job.pay, table.concat(zoneNames, ", "), job.finishPct))
	end
	broadcastState()
end
takeJobFn = takeJob
R.TakeJob.OnServerEvent:Connect(function(player, jobId)
	takeJob(player, jobId)
end)

R.FinishJob.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastFinish or 0) < 0.3 then return end
	d.lastFinish = os.clock()
	if not d.job then
		toast(player, "You have no active job. TAKE A JOB (top-right) starts one!")
		return
	end
	finishJob(player, false)
end)

---------------------------------------------------------------- SHOP
R.BuyUpgrade.OnServerEvent:Connect(function(player, id)
	local d = playerData[player]
	if not d or type(id) ~= "string" then return end
	if os.clock() - (d.lastBuy or 0) < 0.35 then return end
	d.lastBuy = os.clock()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or (root.Position - CONFIG.ShopPos).Magnitude > CONFIG.ShopBuyRadius then
		toast(player, "Visit the Leaf Crew Shop at the hub (north side of Main St) to buy upgrades - finish or leave your job to return.")
		return
	end
	local price, apply, label
	if id == "nozzle_jet" or id == "nozzle_turbo" or id == "nozzle_surface" or id == "nozzle_vacuum" then
		local key = string.sub(id, 8) -- jet / turbo / surface
		if d.owned[key] then toast(player, "You already own that nozzle.") return end
		price = ONE_TIME_PRICE[id]
		label = key .. " nozzle"
		apply = function() d.owned[key] = true; d.nozzle = key; d.rakeOn = false end
	elseif id == "rake" then
		if d.owned.rake then toast(player, "You already own the rake.") return end
		price = ONE_TIME_PRICE.rake
		label = "leaf rake"
		apply = function() d.owned.rake = true; d.rakeOn = true end
	elseif id == "pressure" or id == "tank" or id == "hose" then
		local prices = id == "pressure" and PRESSURE_PRICE or (id == "tank" and TANK_PRICE or HOSE_PRICE)
		local nextTier = d.tiers[id] + 1
		if not prices[nextTier] then toast(player, "That upgrade is already maxed out.") return end
		price = prices[nextTier]
		label = id .. " tier " .. nextTier
		apply = function()
			d.tiers[id] = nextTier
			if id == "tank" then d.tank = tankMax(d) end
		end
	else
		toastThrottled(player, "badbuy", "That item is not in the shop catalogue.", 3)
		return
	end
	if d.coins < price then
		toast(player, string.format("Need %d coins for %s (you have %d).", price, label, d.coins))
		return
	end
	d.coins -= price
	apply()
	toast(player, string.format("Bought %s for %d coins!", label, price))
	giveTool(player) -- refresh wand visuals / backpack tank
	sendState(player)
end)

R.SetNozzle.OnServerEvent:Connect(function(player, id)
	local d = playerData[player]
	if not d or type(id) ~= "string" or not NOZZLES[id] then return end
	if d.nozzle == id and not d.rakeOn then sendState(player) return end
	if os.clock() - (d.lastNozzle or 0) < 0.3 then return end
	d.lastNozzle = os.clock()
	if id ~= "fan" and not d.owned[id] then
		toast(player, "You don't own the " .. id .. " nozzle yet - check the shop.")
		return
	end
	d.nozzle = id
	d.rakeOn = false
	giveTool(player)
	sendState(player)
end)

R.SetSoundPrefs.OnServerEvent:Connect(function(player, vol, mute, fxParticles, fxShake, seenIntro, detailLevel, a11y)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastSoundPref or 0) < 0.25 then return end
	d.lastSoundPref = os.clock()
	local changed = false
	if type(vol) == "number" and vol == vol then
		local nv = math.clamp(vol, 0, 1)
		if math.abs(nv - (d.soundVol or 0.7)) > 0.005 then
			d.soundVol = nv; changed = true
		end
	end
	if type(mute) == "boolean" and mute ~= d.soundMute then
		d.soundMute = mute; changed = true
	end
	if type(fxParticles) == "boolean" and fxParticles ~= d.fxParticles then
		d.fxParticles = fxParticles; changed = true
	end
	if type(fxShake) == "boolean" and fxShake ~= d.fxShake then
		d.fxShake = fxShake; changed = true
	end
	if seenIntro == true and not d.seenIntro then
		d.seenIntro = true; changed = true -- once-only tutorial, persisted
	end
	if (detailLevel == "high" or detailLevel == "balanced")
		and detailLevel ~= d.detailLevel then
		d.detailLevel = detailLevel; changed = true -- wave 4 LOD setting
	end
	if type(a11y) == "table" then -- r8 accessibility prefs, whitelist
		local cleaned = R8.cleanA11y(a11y, d.a11y)
		local cur = R8.cleanA11y(nil, d.a11y)
		if cleaned.textScale ~= cur.textScale
			or cleaned.reduceMotion ~= cur.reduceMotion
			or cleaned.colorblind ~= cur.colorblind
			or cleaned.promptKey ~= cur.promptKey then
			d.a11y = cleaned; changed = true
		end
	end
	if changed then saveData(player, false) end
	sendState(player)
end)
R.ToggleRake.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if os.clock() - (d.lastRake or 0) < 0.3 then return end
	d.lastRake = os.clock()
	if not d.owned.rake then
		toast(player, "The rake is " .. ONE_TIME_PRICE.rake .. " coins at the shop.")
		return
	end
	d.rakeOn = not d.rakeOn
	giveTool(player)
	toast(player, d.rakeOn and "Rake out - short, precise pulls. No scatter, straight to the pile." or "Rake away - blower back on.")
	sendState(player)
end)

---------------------------------------------------------------- SPRAY (core verb)
function updatePatchVisual(patch)
	-- v8: leaf has no server parts; visual state lives in the owner
	-- client's EditableImage masks, driven by LeafInit/LeafStroke.
end

R.BlowAim.OnServerEvent:Connect(function(player, hitPos, blowing)
	if R5.byPlayer[player] then return end
	local d = playerData[player]
	if not d then return end
	if typeof(hitPos) ~= "Vector3" or type(blowing) ~= "boolean" then return end
	if not blowing then return end
	if hitPos.X ~= hitPos.X or hitPos.Y ~= hitPos.Y or hitPos.Z ~= hitPos.Z then return end -- NaN guard
	if hitPos.X < -400 or hitPos.X > 8000 or hitPos.Z < -400 or hitPos.Z > 8000 or hitPos.Y < -5 or hitPos.Y > 90 then return end
	local now = os.clock()
	if now - d.lastBlow < CONFIG.BlowMinInterval then return end -- rate limit
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return end
	-- CrewA: hub clicks drained tank + fired FX before the job
	-- check below. The verb only exists on your site.
	if not (d.job and R5.isMember(d.job, player)) then
		if not d.job then
			toastThrottled(player, "nojob", "Take a job first - we will send you to your own site!", 6)
		end
		return
	end
	if (root.Position - hitPos).Magnitude > hoseRange(d) + 4 then return end -- hose reach

	local rakeMode = d.rakeOn and d.owned.rake
	if rakeMode and (root.Position - hitPos).Magnitude > 11 then
		toastThrottled(player, "rakeRange", "Rake reach is short - step closer to pull those leaves.", 4)
		return
	end
	if not rakeMode and d.tank <= 0 then
		toastThrottled(player, "tank", "Out of fuel! Refill at a fuel can, the truck, or the shop tank.", 4)
		sendState(player)
		return
	end
	d.lastBlow = now
	if not rakeMode then d.tank = math.max(0, d.tank - TANK_DRAIN_PER_TICK) end -- rake burns no fuel
	R.BlowFX:FireAllClients(player, hitPos, rakeMode and "rake" or d.nozzle)

	-- Leaf only cleans on the player's own private site instance.
	local job = d.job
	if job and R5.isMember(job, player) then
		local nozzle = rakeMode and { radius = 1.7, dmg = 0.85,
			eff = { dry = 1.1, drift = 1.0, wet = 1.25, twig = 1.4 } } or NOZZLES[d.nozzle]
		local radius2 = nozzle.radius * nozzle.radius
		local baseDmg = CONFIG.BlowTickDamage * PRESSURE_MULT[d.tiers.pressure] * nozzle.dmg
		-- herding geometry: aim direction vs direction to nearest tarp
		local aimDx, aimDz = hitPos.X - root.Position.X, hitPos.Z - root.Position.Z
		local aimLen = math.max(0.001, math.sqrt(aimDx * aimDx + aimDz * aimDz))
		aimDx, aimDz = aimDx / aimLen, aimDz / aimLen
		local playerDist = (root.Position - hitPos).Magnitude
		local pileTouched = {}
		local killedAny, zoneCompleted = false, false
		-- candidates from spatial buckets overlapped by the stream radius
		local candidates = job.leaf
		if job.leafGrid then
			candidates = {}
			local r = nozzle.radius
			for bx = math.floor((hitPos.X - r) / 6), math.floor((hitPos.X + r) / 6) do
				for by = math.floor((hitPos.Y - r) / 6), math.floor((hitPos.Y + r) / 6) do
					for bz = math.floor((hitPos.Z - r) / 6), math.floor((hitPos.Z + r) / 6) do
						local bucket = job.leafGrid[bx .. ":" .. by .. ":" .. bz]
						if bucket then for _, c in ipairs(bucket) do table.insert(candidates, c) end end
					end
				end
			end
		end
		for _, patch in ipairs(candidates) do
			if patch.hp > 0 then
				local delta = patch.pos - hitPos
				local dist2 = delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
				if dist2 <= radius2 then
					do
						local eff = nozzle.eff[patch.dtype] or 1
						if not rakeMode and d.nozzle == "surface" and patch.facing ~= "up" then eff *= 0.3 end
						-- wind-cone falloff: cone centre herds fast, edges
						-- flutter -- sweeping leaves a crisp cleared line
						local falloff = math.clamp(1.18 - (math.sqrt(dist2) / nozzle.radius) ^ 1.5, 0.12, 1)
						local dmg = baseDmg * eff * falloff
						-- wet clumps stick: only a CLOSE blast (or rake
						-- teeth) shifts them; from range they barely move
						if patch.dtype == "wet" and not rakeMode and playerDist > 13 then
							dmg *= 0.12
							toastThrottled(player, "wet", "Wet clump - get close and blast it, or rake it loose.", 6)
						end
						patch.hp -= dmg
						if patch.hp <= 0 then
							-- HERDING: where does this leaf-mass land?
							local tarp, tarpDist = nearestTarp(job, patch.pos)
							local scattered = false
							if not rakeMode and d.nozzle ~= "vacuum" and tarp then
								local tx, tz = tarp.pos.X - patch.pos.X, tarp.pos.Z - patch.pos.Z
								local tl = math.max(0.001, math.sqrt(tx * tx + tz * tz))
								local toward = (aimDx * tx + aimDz * tz) / tl
								local scatterP = 0
								-- FAIRNESS (round 3): sideways herding (toward
								-- -0.4..0.1) never scatters; only blowing clearly
								-- AWAY from tarps, or point-blank big nozzles.
								-- Client cone ring shows green/amber/red first.
								if toward < -0.65 then scatterP = 0.45
								elseif toward < -0.4 then scatterP = 0.22 end
								if playerDist < 5.5 and (d.nozzle == "turbo" or d.nozzle == "surface") then
									scatterP = math.min(0.6, scatterP + 0.25)
								end
								if rng:NextNumber() < scatterP then scattered = true end
							end
							if scattered then
								-- leaves re-settle downwind at partial depth
								patch.hp = patch.maxHp * 0.55
								job._scatterPos = job._scatterPos or {}
								if #job._scatterPos < 24 then table.insert(job._scatterPos, { patch.pos.X, patch.pos.Y, patch.pos.Z }) end -- sweepA repaint list
								job.scatteredTotal = (job.scatteredTotal or 0) + 1
								toastThrottled(player, "scatter",
									"Leaves scattered! Herd toward a tarp - and ease off up close with big nozzles.", 7)
							else
								patch.hp = 0
								job.leafLeft -= 1
								job.zoneLeft[patch.zone] = (job.zoneLeft[patch.zone] or 1) - 1
								if job.zoneLeft[patch.zone] <= 0 then zoneCompleted = true end
								killedAny = true
								addXP(player, LEAF_TYPES[patch.dtype].xp)
								if d.nozzle == "vacuum" and not rakeMode then
									job.baggedTotal = (job.baggedTotal or 0) + 1 -- mulched straight into the bag
								elseif tarp then
									tarp.piled = (tarp.piled or 0) + 1
									job.piledTotal = (job.piledTotal or 0) + 1
									pileTouched[tarp] = true
								end
							end
						end
						updatePatchVisual(patch)
					end
				end
			end
		end
		for tarp in pairs(pileTouched) do updatePileVisual(tarp) end
		-- erase stroke for the owner client's leaf-coverage masks. Client
		-- recomputes per-pixel erase from nozzle/type/pressure so wet
		-- and twig resist exactly like the authoritative nodes do.
		if job._scatterPos and #job._scatterPos > 0 then -- sweepA: scattered nodes stay counted at 55% HP, so repaint them (was phantom-cleared)
			for _, m in ipairs(R5.membersOf(job)) do R.LeafGust:FireClient(m, 1, 0, job._scatterPos, "scatter") end
			job._scatterPos = nil
		end
		if not R5.emitStroke(job, { 0, hitPos.X, hitPos.Y, hitPos.Z,
			rakeMode and "rake" or d.nozzle, nozzle.radius,
			PRESSURE_MULT[d.tiers.pressure] }) then
			R.LeafStroke:FireClient(player, hitPos, rakeMode and "rake" or d.nozzle,
				nozzle.radius, PRESSURE_MULT[d.tiers.pressure])
		end
		if not job.bonusAnnounced and jobPct(job) >= job.bonusAtPct then
			job.bonusAnnounced = true
			toast(player, job.bonusText)
			sendState(player)
		end
		-- save/resume triggers: every 5% of progress, and zone completion.
		-- Throttled; a pending flag flushes from the refill loop so a fast
		-- surface-cleaner sweep cannot spam DataStore writes.
		if killedAny then
			local bucket = math.floor(jobPct(job) / 5)
			if bucket > d.saveBucket or zoneCompleted then
				d.saveBucket = math.max(d.saveBucket, bucket)
				if os.clock() - d.lastProgressSave >= CONFIG.ProgressSaveMinInterval then
					saveData(player, false)
				else
					d.progressSavePending = true
				end
			end
		end
		if job.leafLeft <= 0 then
			finishJob(player, true) -- auto-complete at 100%
			return
		end
		d.blowCount = (d.blowCount or 0) + 1
		if killedAny or d.blowCount % 2 == 0 then sendState(player) end
	else
		if not d.job then
			toastThrottled(player, "nojob", "Take a job first - we will send you to your own site!", 6)
		end
		d.blowCount = (d.blowCount or 0) + 1
		if d.blowCount % 2 == 0 then sendState(player) end
	end
end)


-- CREW RUNTIME (scoped: chunk local-register budget). Server-owned
-- models for every hired worker: at the hub they wait by you in
-- formation; on your job site each walks to its own uncleared leaf
-- and visibly blows/rakes/mulches it onto a tarp (real node damage,
-- percent, saved progress, mask stroke), or bags tarp piles as a
-- Bagger. They stop clearing at 92% so the player lands the
-- finish/tip (Bagger may still bag past 92% - that only unblocks
-- finishing), rest when stamina runs out, and only work while the
-- job owner is on site. No XP for crew clears.
;(function()
	local EFF = {
		Blower = { radius = 1.6, nozzle = "fan", eff = { dry = 1.15, drift = 0.85, wet = 0.35, twig = 0.55 } },
		Raker = { radius = 1.45, nozzle = "rake", eff = { dry = 1.1, drift = 1.0, wet = 1.25, twig = 1.4 } },
		Bagger = { radius = 1.3, nozzle = "rake", eff = { dry = 0.8, drift = 0.75, wet = 0.9, twig = 1.0 } },
		Mulcher = { radius = 1.85, nozzle = "vacuum", eff = { dry = 1.1, drift = 0.95, wet = 0.7, twig = 0.8 } },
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
		local parts, toolSets = {}, {}
		local function limb(name, sx, sy, sz, ox, oy, oz, c, mat, shape, ry, set)
			local p = Instance.new("Part")
			p.Name = name; p.Size = Vector3.new(sx, sy, sz); p.Color = c
			p.Material = mat or Enum.Material.Fabric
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
		-- Blower: backpack motor + tube + flared nozzle
		limb("blowPack", 1.15, 1.5, 0.6, 0, 2.3, 0.72, Color3.fromRGB(52, 56, 68), Enum.Material.SmoothPlastic, nil, 0, "Blower")
		limb("blowPackStripe", 1.2, 0.3, 0.64, 0, 2.75, 0.72, Color3.fromRGB(255, 140, 40), Enum.Material.SmoothPlastic, nil, 0, "Blower")
		limb("blowTube", 2.7, 0.34, 0.34, 0.78, 1.55, -1.55, Color3.fromRGB(70, 76, 90), Enum.Material.Metal, Enum.PartType.Cylinder, 90, "Blower")
		limb("blowNozzle", 0.9, 0.55, 0.8, 0.78, 1.25, -3.05, Color3.fromRGB(255, 140, 40), Enum.Material.SmoothPlastic, nil, 0, "Blower")
		limb("blowPuff", 1.15, 0.7, 1.15, 0.78, 0.75, -3.9, Color3.fromRGB(240, 150, 60), Enum.Material.SmoothPlastic, Enum.PartType.Ball, 0, "Blower")
		-- Raker: long handle + head + tines + leaf load
		limb("rakeHandle", 3.4, 0.2, 0.2, 0.55, 1.35, -1.8, Color3.fromRGB(150, 104, 58), Enum.Material.Wood, Enum.PartType.Cylinder, 90, "Raker")
		limb("rakeHead", 1.9, 0.28, 0.35, 0.55, 0.5, -3.45, Color3.fromRGB(96, 140, 70), Enum.Material.Metal, nil, 0, "Raker")
		for i = -2, 2 do
			limb("rakeTine" .. i, 0.13, 0.65, 0.13, 0.55 + i * 0.42, 0.28, -3.45, Color3.fromRGB(96, 140, 70), Enum.Material.Metal, nil, 0, "Raker")
		end
		limb("rakeLoad", 1.35, 0.6, 0.95, 0.55, 0.55, -3.1, Color3.fromRGB(220, 120, 45), Enum.Material.Ground, Enum.PartType.Ball, 0, "Raker")
		-- Bagger: paper leaf bag + tie + scoop load
		limb("bagBody", 1.3, 1.55, 1.3, 0.85, 1.05, -1.45, Color3.fromRGB(214, 178, 124), Enum.Material.Fabric, Enum.PartType.Ball, 0, "Bagger")
		limb("bagTie", 0.55, 0.65, 0.55, 0.85, 2.05, -1.45, Color3.fromRGB(196, 160, 110), Enum.Material.Fabric, nil, 0, "Bagger")
		limb("bagLoad", 1.0, 0.65, 0.9, 0.2, 0.7, -2.6, Color3.fromRGB(245, 170, 60), Enum.Material.Ground, Enum.PartType.Ball, 0, "Bagger")
		-- Mulcher: vac body + hose + wide nozzle
		limb("mulchBody", 1.4, 1.55, 1.2, 0, 2.2, 0.78, Color3.fromRGB(52, 140, 80), Enum.Material.SmoothPlastic, nil, 0, "Mulcher")
		limb("mulchStripe", 1.45, 0.3, 1.25, 0, 1.7, 0.78, Color3.fromRGB(255, 214, 80), Enum.Material.SmoothPlastic, nil, 0, "Mulcher")
		limb("mulchHose", 2.5, 0.5, 0.5, 0.72, 1.5, -1.45, Color3.fromRGB(38, 104, 62), Enum.Material.Rubber, Enum.PartType.Cylinder, 90, "Mulcher")
		limb("mulchNozzle", 1.55, 0.5, 0.95, 0.72, 0.85, -2.95, Color3.fromRGB(255, 92, 60), Enum.Material.SmoothPlastic, nil, 0, "Mulcher")
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(190, 30); bb.StudsOffset = Vector3.new(0, 2.7, 0)
		bb.MaxDistance = 30 -- dialogue-overlap: near-only, single-line plate; bb.Parent = parts.head
		local tag = Instance.new("TextLabel")
		tag.Size = UDim2.fromScale(1, 1); tag.BackgroundColor3 = Color3.fromRGB(122, 62, 26)
		tag.BackgroundTransparency = 0.12; tag.Font = Enum.Font.GothamBlack
		tag.TextSize = 15; tag.TextColor3 = Color3.fromRGB(255, 255, 255)
		tag.TextStrokeTransparency = 0.4; tag.Parent = bb
		local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = tag
		return { def = def, entry = entry, model = model, parts = parts,
			toolSets = toolSets, tag = tag, pos = nil, targetIdx = nil,
			nextCycle = 0, workUntil = 0, restUntil = 0,
			phase = def.id * 1.37, cycles = 0, shownRole = nil }
	end
	local function showRole(w, role)
		if w.shownRole == role then return end
		w.shownRole = role
		for setName, names in pairs(w.toolSets) do
			for _, name in ipairs(names) do
				w.parts[name].Transparency = setName == role and 0 or 1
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
			w.entry = e; showRole(w, e.role)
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
			toast(player, string.format("Hired %s (%s). Wage $%d per QUICK job, $%d per BIG - only if they clear or bag leaves, paid at finish (crew total capped at 35%% of your pay).",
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
		syncCrew(player); saveData(player, false); sendState(player)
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
				o = o + Vector3.new(0, -work * 0.35, -work * 0.7)
			elseif name == "armR" or name == "armL" then
				o = o + Vector3.new(0, -work * 0.3, -work * 0.6)
			elseif name == "torso" or name == "head" or name == "cap" or name == "stripe" then
				o = o + Vector3.new(0, -work * 0.18, -work * 0.28)
			elseif name == "legL" or name == "bootL" then
				o = o + Vector3.new(0, walkBob, walkBob * 1.6)
			elseif name == "legR" or name == "bootR" then
				o = o + Vector3.new(0, -walkBob, -walkBob * 1.6)
			end
			part.CFrame = face * CFrame.new(o)
				* CFrame.Angles(0, math.rad(part:GetAttribute("ry") or 0), 0)
			if name == "blowPuff" or name == "rakeLoad" or name == "bagLoad" then
				if w.shownRole == "Blower" or w.shownRole == "Raker" or w.shownRole == "Bagger" then
					part.Transparency = work > 0.55 and 1 or 0
				end
			end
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
				for slot, entry in ipairs(d.crew or {}) do
					local w = live[player] and live[player][entry.id]
					if w then
						local job = d.job
						local onSite = job ~= nil and job.owner == player
							and hrp ~= nil and hum ~= nil and hum.Health > 0
							and (hrp.Position - job.entryPos).Magnitude < 600
						local role = entry.role
						local resting = now < w.restUntil
						local dest, yaw, work = nil, 0, 0
						local pct = job and jobPct(job) or 0
						local bagging = role == "Bagger" and job ~= nil
							and (job.piledTotal or 0) >= 15
						if onSite and not resting and (pct < 92 or bagging) then
							if bagging then
								local tarp = nil
								for _, t in ipairs(job.tarps or {}) do
									if not tarp or (t.piled or 0) > (tarp.piled or 0) then tarp = t end
								end
								if tarp and (tarp.piled or 0) >= 1 then
									dest = Vector3.new(tarp.pos.X + (slot - 2) * 4, 0.2, tarp.pos.Z + 7.5)
									yaw = math.atan2(-(tarp.pos.X - dest.X), -(tarp.pos.Z - dest.Z))
									local cyc = ((now * (0.42 + w.def.speed * 0.045)) + w.phase) % 1
									work = math.sin(cyc * math.pi)
									if w.pos and (dest - w.pos).Magnitude < 3.8
										and now >= w.nextCycle then
										w.nextCycle = now + 4.2 - w.def.speed * 0.3
										if w.workUntil == 0 then
											w.workUntil = now + 35 + w.def.stamina * 14
										elseif now > w.workUntil then
											w.workUntil = 0; w.restUntil = now + 12
										end
										local amount = math.min(math.floor(tarp.piled),
											10 + w.def.skill * 5)
										if amount > 0 then
											tarp.piled -= amount
											tarp.bagged = (tarp.bagged or 0) + amount
											job.piledTotal = math.max(0, (job.piledTotal or 0) - amount)
											job.baggedTotal = (job.baggedTotal or 0) + amount
											job.workerCleared = job.workerCleared or {}
											job.workerCleared[w.def.id] =
												(job.workerCleared[w.def.id] or 0) + amount
											updatePileVisual(tarp)
											refreshSavedJob(player)
											sendState(player)
										end
									end
								end
							else
								local patch = w.targetIdx and job.leaf[w.targetIdx]
								if not patch or patch.hp <= 0 then
									local from = w.pos
								if not from or (from - hrp.Position).Magnitude > 90 then from = hrp.Position end
									local best, bestScore = nil, nil
									for pass = 1, 2 do
										for idx, p in ipairs(job.leaf) do
											if p.hp > 0 and (pass == 2 or p.pos.Y <= 6.5) then
												local dx, dz = p.pos.X - from.X, p.pos.Z - from.Z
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
									patch = best and job.leaf[best]
								end
								if patch then
									local tarp = nearestTarp(job, patch.pos)
									local dx, dz = patch.pos.X, patch.pos.Z
									if tarp then
										dx, dz = patch.pos.X - tarp.pos.X, patch.pos.Z - tarp.pos.Z
									end
									local len = math.max(0.001, math.sqrt(dx * dx + dz * dz))
									dest = Vector3.new(patch.pos.X + dx / len * 3.4, 0.2,
										patch.pos.Z + dz / len * 3.4)
									yaw = math.atan2(-(patch.pos.X - dest.X),
										-(patch.pos.Z - dest.Z))
									local cyc = ((now * (0.42 + w.def.speed * 0.045)) + w.phase) % 1
									work = math.sin(cyc * math.pi)
									if w.pos and (dest - w.pos).Magnitude < 3.8
										and now >= w.nextCycle then
										w.nextCycle = now + 4.2 - w.def.speed * 0.3
										if w.workUntil == 0 then
											w.workUntil = now + 35 + w.def.stamina * 14
										elseif now > w.workUntil then
											w.workUntil = 0; w.restUntil = now + 12
										end
										local spec = EFF[role] or EFF.Blower
										local gained, pileTouched = 0, {}
										for _, p in ipairs(job.leaf) do
											if p.hp > 0 then
												local delta = p.pos - patch.pos
												local dist2 = delta.X * delta.X + delta.Y * delta.Y
													+ delta.Z * delta.Z
												if dist2 <= spec.radius * spec.radius then
													local falloff = math.clamp(1.18
														- (math.sqrt(dist2) / spec.radius) ^ 1.5, 0.12, 1)
													p.hp -= (5 + w.def.skill * 1.3)
														* (spec.eff[p.dtype] or 1) * falloff
													if p.hp <= 0 then
														p.hp = 0; gained += 1
														job.leafLeft -= 1
														job.zoneLeft[p.zone] =
															(job.zoneLeft[p.zone] or 1) - 1
														if role == "Mulcher" then
															job.baggedTotal = (job.baggedTotal or 0) + 1
														else
															local t2 = nearestTarp(job, p.pos)
															if t2 then
																t2.piled = (t2.piled or 0) + 1
																job.piledTotal = (job.piledTotal or 0) + 1
																pileTouched[t2] = true
															end
														end
													end
												end
											end
										end
										for t2 in pairs(pileTouched) do updatePileVisual(t2) end
										if gained > 0 then
											job.workerCleared = job.workerCleared or {}
											job.workerCleared[w.def.id] =
												(job.workerCleared[w.def.id] or 0) + gained
											if not job.bonusAnnounced
												and jobPct(job) >= job.bonusAtPct then
												job.bonusAnnounced = true
												toast(player, job.bonusText)
											end
											refreshSavedJob(player)
										end
										if not R5.emitStroke(job, { 0, patch.pos.X, patch.pos.Y,
											patch.pos.Z, spec.nozzle, spec.radius, 2.2 }) then
											R.LeafStroke:FireClient(player, patch.pos,
												spec.nozzle, spec.radius, 2.2)
										end
										sendState(player)
									end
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
							.. (resting and " (resting)" or (onSite and pct < 92 and " - working" or ""))
						if w.tag.Text ~= label then w.tag.Text = label end
					end
				end
			end
		end
	end)
end)()

---------------------------------------------------------------- LOOPS: refill, rake expiry, autosave, heartbeat
task.spawn(function()
	while true do
		task.wait(0.25)
		for _, player in ipairs(Players:GetPlayers()) do
			local d = playerData[player]
			if d and d.progressSavePending
				and os.clock() - d.lastProgressSave >= CONFIG.ProgressSaveMinInterval then
				saveData(player, false) -- flush throttled progress save
			end
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if d and root and root.Position.Y < -10 then
				-- fall rescue: back to site entry (job kept) or hub spawn
				if d.job then
					teleportPlayer(player, d.job.entryPos, d.job.lookPos)
				else
					teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20)) -- look north across plaza to shop
				end
			end
			if d and root and d.tank < tankMax(d) then
				for _, point in ipairs(refillPoints) do
					if point.on and (point.owner == nil or point.owner == player)
						and (root.Position - point.pos).Magnitude <= 13 then
						d.tank = math.min(tankMax(d), d.tank + 18)
						if d.tank >= tankMax(d) then
							toastThrottled(player, "refill", "Fuel full!", 5)
						end
						sendState(player)
						break
					end
				end
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		local now = os.clock()
		for _, job in ipairs(activeInstances) do
			if job.owner then
				for _, patch in ipairs(job.leaf) do
					if patch.rakeUntil > 0 and patch.rakeUntil <= now then
						patch.rakeUntil = 0
					end
				end
			end
		end
	end
end)

-- WIND GUSTS: every ~100-150s on an active site a gust pushes loose
-- leaves back: a capped slice of cleared nodes re-settles (mask
-- repainted on the owner client via LeafGust) and unbagged piles lose
-- a little mass. Bagging is the defence. Never in the first 100s.
task.spawn(function()
	while true do
		task.wait(5)
		local now = os.clock()
		for _, job in ipairs(activeInstances) do
			if job.owner and job.gustAt and not job.gustWarned
				and now >= job.gustAt - 10 and now < job.gustAt then
				job.gustWarned = true
				job.gustAng = rng:NextNumber(0, math.pi * 2)
				for _, m in ipairs(R5.membersOf(job)) do
					R.LeafGust:FireClient(m, math.cos(job.gustAng),
						math.sin(job.gustAng), {}, "warn")
				end
				toast(job.owner, "Leaves are stirring - a gust is coming! Bag that pile (hold E at the tarp).")
			end
			if job.owner and job.gustAt and now >= job.gustAt then
				job.gustWarned = false
				job.gustAt = now + 100 + rng:NextNumber(0, 50)
				job.gustCount = (job.gustCount or 0) + 1
				local cleared = job.leafTotal - job.leafLeft
				local revive = math.min(math.floor(job.leafTotal * 0.0035),
					math.floor(cleared * 0.02))
				local revivedPos = {}
				if revive > 0 then
					local pool = {}
					for _, patch in ipairs(job.leaf) do
						if patch.hp <= 0 then table.insert(pool, patch) end
					end
					for _ = 1, math.min(revive, #pool) do
						local idx = math.floor(rng:NextNumber(1, #pool + 0.999))
						local patch = pool[idx]
						table.remove(pool, idx)
						patch.hp = patch.maxHp * 0.7
						job.leafLeft += 1
						job.zoneLeft[patch.zone] = (job.zoneLeft[patch.zone] or 0) + 1
						if #revivedPos < 48 then
							table.insert(revivedPos, { patch.pos.X, patch.pos.Y, patch.pos.Z })
						end
					end
				end
				local pileLoss = 0
				for _, tarp in ipairs(job.tarps or {}) do
					local loss = math.floor((tarp.piled or 0) * 0.04)
					if loss > 0 then
						tarp.piled -= loss
						pileLoss += loss
						updatePileVisual(tarp)
					end
				end
				job.piledTotal = math.max(0, (job.piledTotal or 0) - pileLoss)
				local ang = job.gustAng or rng:NextNumber(0, math.pi * 2)
				job.gustAng = nil
				for _, m in ipairs(R5.membersOf(job)) do
					R.LeafGust:FireClient(m, math.cos(ang), math.sin(ang), revivedPos)
					toast(m, "Wind gust! Loose leaves blew back - bagged piles are safe.")
					sendState(m)
				end
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(CONFIG.AutosaveInterval)
		for _, player in ipairs(Players:GetPlayers()) do saveData(player, false) end
	end
end)

task.spawn(function()
	while true do
		task.wait(5)
		broadcastState() -- keeps board/state fresh on clients
	end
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
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local coins = Instance.new("IntValue"); coins.Name = "Coins"; coins.Parent = ls
	local level = Instance.new("IntValue"); level.Name = "Level"; level.Value = 1; level.Parent = ls
	ls.Parent = player
	local d = loadData(player)
	local function onCharacterAdded()
		R5.onRespawn(player) -- death/respawn resets the vacuum truck home
		task.wait(0.2)
		-- spawn/respawn: hub normally; if they died on their site,
		-- back to the site entry with the job kept
		if d.job then
			teleportPlayer(player, d.job.entryPos, d.job.lookPos)
		else
			teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20)) -- look north across plaza to shop
		end
		giveTool(player)
		sendState(player)
	end
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then task.spawn(onCharacterAdded) end -- catch-up: character already spawned (teleport+tool+state)
	notifySavedJob(player) -- stays at hub; saved site resumes on TakeJob
	sendState(player)
	task.delay(1.5, function()
		if player.Parent then
			if not d.job then
				toast(player, d.jobsDone == 0 and "Welcome to Leaf Crew HQ! You have 350 starter coins - SHOP (top-right) buys your first upgrade now, then TAKE A JOB (top-right, or J) for a QUICK job. Hold click: herd leaves onto a tarp, then bag the pile!" or "Welcome to Leaf Crew HQ! TAKE A JOB (top-right, or J) - hold click, herd leaves onto a tarp, then bag the pile!")
			end
			sendState(player)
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
	saveData(player, true) -- snapshots in-progress job before teardown
	if d and d.job then
		local detach = R5.detach(player, d.job)
		if not detach then
			teardownInstance(d.job)
		elseif detach == "promoted" and d.savedJob
			and d.savedJob.jobId == d.job.id then
			d.savedJob = nil
		end
		d.job = nil
		d.jobId = nil
	end
	playerData[player] = nil
end)

game:BindToClose(function()
	for _, player in ipairs(Players:GetPlayers()) do saveData(player, true) end
end)


---------------------------------------------------------------- NPC PEOPLE (vertical-slice detail pass)
-- Part-built people with varied skin/hair/clothing, animated server-side on
-- Heartbeat: idle sway, walk cycles, waves, a dog walk, a kid on a bike,
-- a jogger, a mail carrier, a porch sitter, kids tossing a ball.
-- Local space: forward = -Z (matches CFrame.lookAt). Parts are anchored,
-- non-colliding, non-queryable so blow passes through them.
-- npcs registry forward-declared near the top (site teardown prunes it)

local function npcPart(parent, size, color, material, shape)
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	-- wave 4: only body masses cast; faces/hands/props don't
	p.CastShadow = math.max(size.X, size.Y, size.Z) >= 1.4
		and math.min(size.X, size.Y, size.Z) >= 0.35
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then p.Shape = shape end
	p.Parent = parent
	partCount += 1
	return p
end

-- opts: skin, shirt, pants, shoes, hairColor, hairStyle, scale, apron, glasses, hatColor
local function makePerson(name, opts)
	if #npcs >= CONFIG.MaxNpcs then return nil end -- creation cap (wave 2)
	local s = opts.scale or 1
	local m = model(world, "NPC_" .. name)
	local npc = { model = m, scale = s, phase = rng:NextNumber(0, 6.28), parts = {}, opts = opts }
	local P_ = npc.parts
	-- legs: hip pivot at y=2.3s, shoe at bottom
	for _, side in ipairs({ "L", "R" }) do
		local sx = side == "L" and -0.42 or 0.42
		P_["leg" .. side] = npcPart(m, Vector3.new(0.72 * s, 2.1 * s, 0.8 * s), opts.pants, Enum.Material.Fabric)
		P_["shoe" .. side] = npcPart(m, Vector3.new(0.75 * s, 0.4 * s, 1.25 * s), opts.shoes or C.white, Enum.Material.SmoothPlastic)
		npc["hip" .. side] = Vector3.new(sx * s, 2.3 * s, 0)
	end
	-- torso with shirt stripe + collar (+ apron for the shopkeeper)
	P_.torso = npcPart(m, Vector3.new(1.9 * s, 2.1 * s, 1.0 * s), opts.shirt, Enum.Material.Fabric)
	P_.stripe = npcPart(m, Vector3.new(1.94 * s, 0.45 * s, 1.04 * s), opts.stripe or C.white, Enum.Material.Fabric)
	P_.collar = npcPart(m, Vector3.new(1.0 * s, 0.3 * s, 1.04 * s), opts.stripe or C.white, Enum.Material.Fabric)
	if opts.apron then
		P_.apron = npcPart(m, Vector3.new(1.5 * s, 1.9 * s, 0.14 * s), Color3.fromRGB(240, 240, 235), Enum.Material.Fabric)
		P_.apronStrap = npcPart(m, Vector3.new(1.5 * s, 0.28 * s, 0.16 * s), Color3.fromRGB(52, 92, 140), Enum.Material.Fabric)
	end
	-- arms: shoulder pivot y=4.15s; sleeve (upper) + skin forearm + hand, one part each segment
	for _, side in ipairs({ "L", "R" }) do
		P_["arm" .. side] = npcPart(m, Vector3.new(0.62 * s, 1.15 * s, 0.68 * s), opts.shirt, Enum.Material.Fabric)
		P_["fore" .. side] = npcPart(m, Vector3.new(0.55 * s, 1.05 * s, 0.6 * s), opts.skin, Enum.Material.SmoothPlastic)
		P_["hand" .. side] = npcPart(m, Vector3.new(0.55 * s, 0.55 * s, 0.6 * s), opts.skin, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		npc["shoulder" .. side] = Vector3.new((side == "L" and -1.28 or 1.28) * s, 4.15 * s, 0)
	end
	-- head + face
	P_.head = npcPart(m, Vector3.new(1.15 * s, 1.25 * s, 1.1 * s), opts.skin, Enum.Material.SmoothPlastic)
	P_.nose = npcPart(m, Vector3.new(0.22 * s, 0.3 * s, 0.22 * s), opts.skin, Enum.Material.SmoothPlastic)
	for _, side in ipairs({ "L", "R" }) do
		P_["eye" .. side] = npcPart(m, Vector3.new(0.16 * s, 0.22 * s, 0.08 * s), C.black, Enum.Material.SmoothPlastic)
		P_["brow" .. side] = npcPart(m, Vector3.new(0.3 * s, 0.09 * s, 0.08 * s), opts.hairColor, Enum.Material.SmoothPlastic)
	end
	P_.mouth = npcPart(m, Vector3.new(0.42 * s, 0.1 * s, 0.08 * s), Color3.fromRGB(150, 80, 80), Enum.Material.SmoothPlastic)
	for _, side in ipairs({ "L", "R" }) do
		P_["cheek" .. side] = npcPart(m, Vector3.new(0.34 * s, 0.24 * s, 0.08 * s),
			Color3.fromRGB(238, 150, 140), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	end
	if opts.vest then
		P_.vest = npcPart(m, Vector3.new(2.0 * s, 1.7 * s, 1.12 * s), opts.vest, Enum.Material.Fabric)
	end
	if opts.glasses then
		P_.glasses = npcPart(m, Vector3.new(1.15 * s, 0.42 * s, 0.1 * s), C.black, Enum.Material.SmoothPlastic)
		P_.glasses.Transparency = 0.55
	end
	-- round-3 accessories by role (clothing variety, perf-cheap)
	if opts.scarf then
		P_.scarf = npcPart(m, Vector3.new(1.5 * s, 0.55 * s, 1.5 * s), opts.scarf, Enum.Material.Fabric, Enum.PartType.Ball)
		P_.scarfTail = npcPart(m, Vector3.new(0.55 * s, 1.5 * s, 0.28 * s), opts.scarf, Enum.Material.Fabric)
	end
	if opts.backpack then
		P_.backpack = npcPart(m, Vector3.new(1.45 * s, 1.9 * s, 0.8 * s), opts.backpack, Enum.Material.Fabric)
		P_.packFlap = npcPart(m, Vector3.new(1.15 * s, 0.65 * s, 0.16 * s), C.white, Enum.Material.Fabric)
	end
	if opts.headphones then
		P_.phones = npcPart(m, Vector3.new(1.5 * s, 0.5 * s, 1.35 * s), C.black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for _, side in ipairs({ "L", "R" }) do
			P_["earcup" .. side] = npcPart(m, Vector3.new(0.34 * s, 0.72 * s, 0.72 * s),
				Color3.fromRGB(220, 90, 50), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		end
	end
	if opts.toolbelt then
		P_.belt = npcPart(m, Vector3.new(2.0 * s, 0.5 * s, 1.14 * s),
			Color3.fromRGB(96, 64, 40), Enum.Material.Leather)
		P_.beltPouch = npcPart(m, Vector3.new(0.8 * s, 0.95 * s, 0.4 * s),
			Color3.fromRGB(150, 104, 60), Enum.Material.Leather)
	end
	if opts.beard then
		P_.beard = npcPart(m, Vector3.new(0.95 * s, 0.85 * s, 0.55 * s), opts.hairColor,
			Enum.Material.Fabric, Enum.PartType.Ball)
	end
	-- hair styles
	local hc = opts.hairColor
	if opts.hairStyle == "short" then
		P_.hair = npcPart(m, Vector3.new(1.28 * s, 0.75 * s, 1.22 * s), hc, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	elseif opts.hairStyle == "bun" then
		P_.hair = npcPart(m, Vector3.new(1.28 * s, 0.8 * s, 1.22 * s), hc, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		P_.hairExtra = npcPart(m, Vector3.new(0.62 * s, 0.62 * s, 0.62 * s), hc, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	elseif opts.hairStyle == "long" then
		P_.hair = npcPart(m, Vector3.new(1.3 * s, 0.8 * s, 1.24 * s), hc, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		P_.hairExtra = npcPart(m, Vector3.new(1.24 * s, 2.2 * s, 0.4 * s), hc, Enum.Material.SmoothPlastic)
	elseif opts.hairStyle == "cap" then
		P_.hair = npcPart(m, Vector3.new(1.3 * s, 0.7 * s, 1.24 * s), opts.hatColor or C.red, Enum.Material.Fabric, Enum.PartType.Ball)
		P_.hairExtra = npcPart(m, Vector3.new(1.1 * s, 0.14 * s, 0.95 * s), opts.hatColor or C.red, Enum.Material.Fabric)
	elseif opts.hairStyle == "hat" then
		P_.hair = npcPart(m, Vector3.new(2.1 * s, 0.16 * s, 2.1 * s), opts.hatColor or Color3.fromRGB(230, 210, 160), Enum.Material.Fabric, Enum.PartType.Cylinder)
		P_.hairExtra = npcPart(m, Vector3.new(1.25 * s, 0.75 * s, 1.25 * s), opts.hatColor or Color3.fromRGB(230, 210, 160), Enum.Material.Fabric, Enum.PartType.Cylinder)
	elseif opts.hairStyle == "mohawk" then
		P_.hair = npcPart(m, Vector3.new(0.34 * s, 0.95 * s, 1.24 * s), hc, Enum.Material.SmoothPlastic)
	elseif opts.hairStyle == "greybun" then
		P_.hair = npcPart(m, Vector3.new(1.28 * s, 0.72 * s, 1.22 * s), Color3.fromRGB(215, 215, 218), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		P_.hairExtra = npcPart(m, Vector3.new(0.6 * s, 0.6 * s, 0.6 * s), Color3.fromRGB(215, 215, 218), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	end
	table.insert(npcs, npc)
	return npc
end

-- Pose a person at rootCF. pose: walkPhase (radians, nil=idle), swing amount,
-- wave (0..1), armsCrossed, seated, lean (radians), armRaiseL/R overrides.
local function posePerson(npc, rootCF, t, pose)
	pose = pose or {}
	local s = npc.scale
	local P_ = npc.parts
	local bob = pose.walkPhase and math.abs(math.sin(pose.walkPhase)) * 0.14 * s
		or math.sin(t * 1.6 + npc.phase) * 0.045 * s -- breathing
	local lean = pose.lean or 0
	local base = rootCF * CFrame.new(0, bob, 0) * CFrame.Angles(lean, 0, math.sin(t * 0.9 + npc.phase) * 0.02)
	local swing = pose.swing or 0.55
	local function limbCF(pivot, angX, angZ, drop)
		return base * CFrame.new(pivot) * CFrame.Angles(angX, 0, angZ or 0) * CFrame.new(0, -drop, 0)
	end
	-- legs + shoes
	for _, side in ipairs({ "L", "R" }) do
		local sign = side == "L" and 1 or -1
		local ang
		if pose.seated then ang = -1.35 + (pose.pedal and math.sin(pose.walkPhase + (side == "L" and 0 or math.pi)) * 0.55 or 0)
		elseif pose.walkPhase then ang = math.sin(pose.walkPhase) * swing * sign
		else ang = 0.03 * sign end
		local hip = npc["hip" .. side]
		P_["leg" .. side].CFrame = limbCF(hip, ang, 0, 1.05 * s)
		-- shoe follows leg end, kept flatter
		local shoeCF = base * CFrame.new(hip) * CFrame.Angles(ang * 0.82, 0, 0) * CFrame.new(0, -2.18 * s, -0.18 * s)
		P_["shoe" .. side].CFrame = shoeCF
	end
	-- torso stack
	P_.torso.CFrame = base * CFrame.new(0, 3.35 * s, 0)
	P_.stripe.CFrame = base * CFrame.new(0, 3.05 * s, 0)
	P_.collar.CFrame = base * CFrame.new(0, 4.32 * s, 0)
	if P_.apron then
		P_.apron.CFrame = base * CFrame.new(0, 3.25 * s, -0.57 * s)
		P_.apronStrap.CFrame = base * CFrame.new(0, 3.95 * s, -0.58 * s)
	end
	-- arms
	for _, side in ipairs({ "L", "R" }) do
		local sign = side == "L" and 1 or -1
		local shoulder = npc["shoulder" .. side]
		local angX, angZ, elbow = 0.06 * sign, 0.1 * -sign, -0.25
		if pose.armsCrossed then
			angX, angZ, elbow = -0.55, 0.85 * sign, -1.5
		elseif pose.holdBars then
			angX, elbow = -0.95, -0.35
		elseif pose.walkPhase then
			angX = math.sin(pose.walkPhase) * (pose.armSwing or 0.6) * -sign
			elbow = pose.jogging and -1.25 or -0.4
		end
		if side == "R" and pose.wave and pose.wave > 0 then
			angX = -2.85 * pose.wave
			angZ = math.sin(t * 9) * 0.45 * pose.wave
			elbow = -0.35
		end
		if pose.celebrate then -- both arms up, bouncing (bob handled by caller)
			angX = -2.95
			angZ = math.sin(t * 10 + (side == "L" and 0 or math.pi)) * 0.5
			elbow = -0.25
		end
		if side == "L" and pose.armRaiseL then angX, elbow = pose.armRaiseL, -0.2 end
		if side == "R" and pose.armRaiseR then angX, elbow = pose.armRaiseR, -0.2 end
		local upperCF = limbCF(shoulder, angX, angZ, 0.55 * s)
		P_["arm" .. side].CFrame = upperCF
		local elbowPos = base * CFrame.new(shoulder) * CFrame.Angles(angX, 0, angZ) * CFrame.new(0, -1.15 * s, 0)
		local foreCF = elbowPos * CFrame.Angles(elbow, 0, 0) * CFrame.new(0, -0.5 * s, 0)
		P_["fore" .. side].CFrame = foreCF
		P_["hand" .. side].CFrame = elbowPos * CFrame.Angles(elbow, 0, 0) * CFrame.new(0, -1.12 * s, 0)
		if side == "R" then npc.handRCF = P_["hand" .. side].CFrame end
		if side == "L" then npc.handLCF = P_["hand" .. side].CFrame end
	end
	-- head + face (slight look-around when idle)
	local headYaw = pose.walkPhase and 0 or math.sin(t * 0.45 + npc.phase) * 0.35
	local headCF = base * CFrame.new(0, 5.05 * s, 0) * CFrame.Angles(pose.headTilt or 0, headYaw, 0)
	P_.head.CFrame = headCF
	P_.nose.CFrame = headCF * CFrame.new(0, -0.08 * s, -0.62 * s)
	for _, side in ipairs({ "L", "R" }) do
		local ex = (side == "L" and -0.28 or 0.28) * s
		P_["eye" .. side].CFrame = headCF * CFrame.new(ex, 0.14 * s, -0.56 * s)
		P_["brow" .. side].CFrame = headCF * CFrame.new(ex, 0.36 * s, -0.56 * s)
	end
	P_.mouth.CFrame = headCF * CFrame.new(0, -0.38 * s, -0.56 * s)
	for _, side in ipairs({ "L", "R" }) do
		local ex = (side == "L" and -0.42 or 0.42) * s
		P_["cheek" .. side].CFrame = headCF * CFrame.new(ex, -0.18 * s, -0.54 * s)
	end
	if P_.vest then P_.vest.CFrame = base * CFrame.new(0, 3.5 * s, 0) end
	if P_.scarf then
		P_.scarf.CFrame = base * CFrame.new(0, 4.55 * s, 0)
		P_.scarfTail.CFrame = base * CFrame.new(0.45 * s, 3.7 * s, -0.62 * s)
	end
	if P_.backpack then
		P_.backpack.CFrame = base * CFrame.new(0, 3.55 * s, 0.92 * s)
		P_.packFlap.CFrame = base * CFrame.new(0, 4.25 * s, 1.36 * s)
	end
	if P_.belt then
		P_.belt.CFrame = base * CFrame.new(0, 2.42 * s, 0)
		P_.beltPouch.CFrame = base * CFrame.new(0.85 * s, 2.15 * s, -0.55 * s)
	end
	if P_.beard then P_.beard.CFrame = headCF * CFrame.new(0, -0.52 * s, -0.42 * s) end
	if P_.phones then
		P_.phones.CFrame = headCF * CFrame.new(0, 0.52 * s, 0)
		P_.earcupL.CFrame = headCF * CFrame.new(-0.68 * s, 0.05 * s, 0) * CFrame.Angles(0, 0, math.pi / 2)
		P_.earcupR.CFrame = headCF * CFrame.new(0.68 * s, 0.05 * s, 0) * CFrame.Angles(0, 0, math.pi / 2)
	end
	if P_.glasses then P_.glasses.CFrame = headCF * CFrame.new(0, 0.14 * s, -0.6 * s) end
	if P_.hair then
		local style = npc.opts.hairStyle
		if style == "hat" then
			P_.hair.CFrame = headCF * CFrame.new(0, 0.55 * s, 0) * CFrame.Angles(0, 0, math.rad(90))
			P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.85 * s, 0) * CFrame.Angles(0, 0, math.rad(90))
		elseif style == "cap" then
			P_.hair.CFrame = headCF * CFrame.new(0, 0.42 * s, 0.06 * s)
			P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.34 * s, -0.85 * s) * CFrame.Angles(math.rad(-8), 0, 0)
		elseif style == "mohawk" then
			P_.hair.CFrame = headCF * CFrame.new(0, 0.85 * s, 0)
		else
			P_.hair.CFrame = headCF * CFrame.new(0, 0.4 * s, 0.1 * s)
			if P_.hairExtra then
				if style == "long" then
					P_.hairExtra.CFrame = headCF * CFrame.new(0, -0.55 * s, 0.52 * s)
				else -- bun
					P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.78 * s, 0.42 * s)
				end
			end
		end
	end
end

local SKIN = { Color3.fromRGB(255, 214, 178), Color3.fromRGB(240, 190, 150), Color3.fromRGB(198, 140, 100),
	Color3.fromRGB(150, 102, 70), Color3.fromRGB(110, 72, 48), Color3.fromRGB(84, 54, 38) }

-- The cast
local shopkeeper = makePerson("Shopkeeper", { skin = SKIN[4], shirt = Color3.fromRGB(52, 92, 140),
	stripe = Color3.fromRGB(250, 200, 40), pants = Color3.fromRGB(60, 60, 70), hairColor = C.black,
	hairStyle = "short", apron = true, glasses = true, toolbelt = true })
local dogWalker = makePerson("DogWalker", { skin = SKIN[5], shirt = Color3.fromRGB(250, 190, 60),
	stripe = Color3.fromRGB(200, 90, 40), pants = Color3.fromRGB(70, 80, 140), hairColor = C.black, hairStyle = "bun", scarf = Color3.fromRGB(196, 60, 52) })
local bikeKid = makePerson("BikeKid", { skin = SKIN[3], shirt = Color3.fromRGB(70, 190, 120),
	stripe = C.white, pants = Color3.fromRGB(220, 90, 60), hairColor = Color3.fromRGB(40, 28, 20),
	hairStyle = "mohawk", scale = 0.72, backpack = Color3.fromRGB(52, 130, 200) })
local jogger = makePerson("Jogger", { skin = SKIN[1], shirt = Color3.fromRGB(240, 110, 170),
	stripe = C.white, pants = Color3.fromRGB(40, 40, 48), hairColor = Color3.fromRGB(220, 180, 90),
	hairStyle = "long", shoes = Color3.fromRGB(250, 120, 60), headphones = true })
local mailCarrier = makePerson("MailCarrier", { skin = SKIN[6], shirt = Color3.fromRGB(90, 130, 200),
	stripe = Color3.fromRGB(40, 60, 120), pants = Color3.fromRGB(50, 66, 110), hairColor = C.black,
	hairStyle = "cap", hatColor = Color3.fromRGB(40, 60, 120) })
local porchSitter = makePerson("PorchSitter", { skin = SKIN[2], shirt = Color3.fromRGB(160, 130, 200),
	stripe = C.white, pants = Color3.fromRGB(120, 110, 140), hairColor = Color3.fromRGB(215, 215, 218),
	hairStyle = "greybun", glasses = true, scale = 0.94, scarf = Color3.fromRGB(150, 90, 170) })
local kidA = makePerson("KidA", { skin = SKIN[4], shirt = Color3.fromRGB(240, 140, 50), stripe = C.white,
	pants = Color3.fromRGB(60, 90, 160), hairColor = C.black, hairStyle = "short", scale = 0.68 })
local kidB = makePerson("KidB", { skin = SKIN[1], shirt = Color3.fromRGB(110, 170, 240), stripe = C.white,
	pants = Color3.fromRGB(240, 200, 220), hairColor = Color3.fromRGB(160, 100, 50), hairStyle = "bun", scale = 0.66 })
-- wave-2 hub speech bubbles (personality + kid pair chatter)
local function hubBubble(npc)
	if not npc then return nil end
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "NpcBubble"
	bubble.Size = UDim2.new(0, 170, 0, 40)
	bubble.StudsOffset = Vector3.new(0, 3.6, 0)
	bubble.MaxDistance = 55 -- declutter: local chatter only
	bubble.Enabled = false -- no empty bubble bar; loop enables with text
	bubble.Adornee = npc.parts.head
	bubble.Parent = npc.parts.head
	local bl = Instance.new("TextLabel")
	bl.Size = UDim2.new(1, 0, 1, 0)
	bl.BackgroundColor3 = Color3.fromRGB(248, 246, 238)
	bl.BackgroundTransparency = 0.12
	bl.TextColor3 = Color3.fromRGB(52, 40, 26)
	bl.Font = Enum.Font.GothamBold
	bl.TextSize = 15
	bl.TextWrapped = true
	bl.Text = ""
	bl.Parent = bubble
	return bl
end
local skBubble = hubBubble(shopkeeper)
local porchBubble = hubBubble(porchSitter)
local kidABubble = hubBubble(kidA)
local kidBBubble = hubBubble(kidB)
-- v6: one homeowner per PRIVATE SITE, spawned with the instance and
-- torn down with it. Looks per job; pos/hint come from the template.
local HOMEOWNER_LOOKS = {
	maple_house = { skin = SKIN[2], shirt = Color3.fromRGB(190, 70, 60), stripe = C.white,
		pants = Color3.fromRGB(90, 100, 120), hairColor = Color3.fromRGB(90, 60, 36),
		hairStyle = "cap", hatColor = Color3.fromRGB(40, 90, 60) },
	blue_house = { skin = SKIN[3], shirt = Color3.fromRGB(70, 110, 200), stripe = C.white,
		pants = Color3.fromRGB(50, 54, 70), hairColor = C.black, hairStyle = "short" },
	brick_pool = { skin = SKIN[1], shirt = Color3.fromRGB(240, 180, 60), stripe = C.white,
		pants = Color3.fromRGB(240, 240, 245), hairColor = Color3.fromRGB(220, 180, 90), hairStyle = "long" },
	green_cars = { skin = SKIN[5], shirt = Color3.fromRGB(80, 160, 90), stripe = Color3.fromRGB(250, 220, 120),
		pants = Color3.fromRGB(90, 70, 50), hairColor = C.black, hairStyle = "bun" },
	mansion_estate = { skin = SKIN[2], shirt = Color3.fromRGB(52, 56, 72), stripe = Color3.fromRGB(250, 200, 40),
		pants = Color3.fromRGB(240, 238, 228), hairColor = Color3.fromRGB(215, 215, 218),
		hairStyle = "greybun", glasses = true },
	storefront_plaza = { skin = SKIN[4], shirt = Color3.fromRGB(160, 44, 44), stripe = C.white,
		pants = Color3.fromRGB(40, 44, 52), hairColor = Color3.fromRGB(40, 28, 20),
		hairStyle = "cap", hatColor = Color3.fromRGB(120, 44, 44), apron = true },
	farm = { skin = SKIN[2], shirt = Color3.fromRGB(190, 60, 50), stripe = Color3.fromRGB(250, 220, 160),
		pants = Color3.fromRGB(70, 90, 150), hairColor = Color3.fromRGB(120, 90, 60),
		hairStyle = "hat", hatColor = Color3.fromRGB(232, 196, 110), beard = true, toolbelt = true },
}
local QUICK_OWNER_LOOK = { skin = SKIN[3], shirt = Color3.fromRGB(90, 140, 180), stripe = C.white,
	pants = Color3.fromRGB(70, 74, 84), hairColor = Color3.fromRGB(60, 44, 30), hairStyle = "short" }

-- Called by buildSiteInstance while world/OFF point at the site, so
-- the model + talk prompt land in the site folder (owner-validated).
spawnSiteHomeowner = function(instance)
	local site = instance.template.site
	local look = HOMEOWNER_LOOKS[instance.id] or QUICK_OWNER_LOOK
	local person = makePerson("Homeowner_" .. instance.id, look)
	local pos = Vector3.new(site.ownerPos[1] + OFF.x, 0, site.ownerPos[2] + OFF.z)
	local entry = { npc = person, pos = pos, jobId = instance.id, instance = instance }
	instance.homeownerEntry = entry
	table.insert(siteHomeowners, entry)
	local hint = site.hint
	if not person then -- MaxNpcs reached: talk prompt only, no body
		addPrompt(promptAnchor(world, site.ownerPos[1], 3.4, site.ownerPos[2], "HomeownerPrompt"),
			"Talk", "Homeowner", function(player)
				if toast then toast(player, hint) end
			end)
		return
	end
	posePerson(person, CFrame.new(pos) * CFrame.Angles(0, math.pi, 0), 0, { armsCrossed = true })
	-- reaction bubble, text by progress in the heartbeat loop
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "NpcBubble"
	bubble.Size = UDim2.new(0, 170, 0, 40)
	bubble.StudsOffset = Vector3.new(0, 3.6, 0)
	bubble.MaxDistance = 55 -- declutter: local chatter only
	bubble.Enabled = false -- no empty bubble bar; loop enables with text
	bubble.Adornee = person.parts.head
	bubble.Parent = person.parts.head
	local bl = Instance.new("TextLabel")
	bl.Size = UDim2.new(1, 0, 1, 0)
	bl.BackgroundColor3 = Color3.fromRGB(248, 246, 238)
	bl.BackgroundTransparency = 0.12
	bl.TextColor3 = Color3.fromRGB(52, 40, 26)
	bl.Font = Enum.Font.GothamBold
	bl.TextSize = 15
	bl.TextWrapped = true
	bl.Text = ""
	bl.Parent = bubble
	entry.bubble, entry.bubbleLabel = bubble, bl
	addPrompt(promptAnchor(world, site.ownerPos[1], 3.4, site.ownerPos[2], "HomeownerPrompt"),
		"Talk", "Homeowner", function(player)
			if toast then toast(player, hint) end
		end)
end

-- Dog (animated with the walker)
local dog = { parts = {} }
do
	local m = model(world, "NPC_Dog")
	dog.model = m
	local fur, furDark = Color3.fromRGB(196, 150, 96), Color3.fromRGB(150, 108, 64)
	dog.parts.body = npcPart(m, Vector3.new(1.05, 1.05, 2.25), fur, Enum.Material.Fabric)
	dog.parts.head = npcPart(m, Vector3.new(0.95, 0.9, 1.0), fur, Enum.Material.Fabric)
	dog.parts.snout = npcPart(m, Vector3.new(0.55, 0.5, 0.7), furDark, Enum.Material.Fabric)
	dog.parts.nose = npcPart(m, Vector3.new(0.3, 0.28, 0.2), C.black, Enum.Material.SmoothPlastic)
	dog.parts.earL = npcPart(m, Vector3.new(0.28, 0.85, 0.55), furDark, Enum.Material.Fabric)
	dog.parts.earR = npcPart(m, Vector3.new(0.28, 0.85, 0.55), furDark, Enum.Material.Fabric)
	dog.parts.collar = npcPart(m, Vector3.new(1.0, 0.35, 1.0), C.red, Enum.Material.Fabric)
	dog.parts.tail = npcPart(m, Vector3.new(0.3, 1.3, 0.3), furDark, Enum.Material.Fabric)
	for _, leg in ipairs({ "FL", "FR", "BL", "BR" }) do
		dog.parts["leg" .. leg] = npcPart(m, Vector3.new(0.42, 1.25, 0.42), fur, Enum.Material.Fabric)
	end
	dog.parts.leash = npcPart(m, Vector3.new(0.09, 0.09, 1), C.red, Enum.Material.Fabric)
end

-- Bike for the kid
local bike = { parts = {} }
do
	local m = model(world, "NPC_Bike")
	bike.model = m
	local frameC = Color3.fromRGB(220, 60, 60)
	for _, w in ipairs({ "wheelF", "wheelR" }) do
		bike.parts[w] = npcPart(m, Vector3.new(0.22, 2.5, 2.5), C.black, Enum.Material.Rubber, Enum.PartType.Cylinder)
		bike.parts[w .. "Hub"] = npcPart(m, Vector3.new(0.3, 0.55, 0.55), C.metal, Enum.Material.Metal, Enum.PartType.Cylinder)
		bike.parts[w .. "Spoke"] = npcPart(m, Vector3.new(0.12, 2.3, 0.16), C.metal, Enum.Material.Metal)
	end
	bike.parts.frame = npcPart(m, Vector3.new(0.24, 0.24, 3.1), frameC, Enum.Material.Metal)
	bike.parts.seatPost = npcPart(m, Vector3.new(0.2, 1.5, 0.2), C.metal, Enum.Material.Metal)
	bike.parts.seat = npcPart(m, Vector3.new(0.75, 0.28, 1.15), C.black, Enum.Material.SmoothPlastic)
	bike.parts.bars = npcPart(m, Vector3.new(1.9, 0.2, 0.2), C.metal, Enum.Material.Metal)
	bike.parts.fork = npcPart(m, Vector3.new(0.2, 2.2, 0.2), frameC, Enum.Material.Metal)
end

-- Rocking chair + cane for the porch sitter; mail bag; homeowner mug; ball
local props = {}
do
	local m = model(world, "NPC_Props")
	props.chairSeat = npcPart(m, Vector3.new(2.4, 0.3, 2.2), C.wood, Enum.Material.WoodPlanks)
	props.chairBack = npcPart(m, Vector3.new(2.4, 3.0, 0.28), C.wood, Enum.Material.WoodPlanks)
	props.chairLegL = npcPart(m, Vector3.new(0.3, 1.7, 2.6), C.woodDark, Enum.Material.Wood)
	props.chairLegR = npcPart(m, Vector3.new(0.3, 1.7, 2.6), C.woodDark, Enum.Material.Wood)
	props.cane = npcPart(m, Vector3.new(0.14, 3.6, 0.14), C.woodDark, Enum.Material.Wood)
	props.mailBag = npcPart(m, Vector3.new(1.5, 1.7, 0.7), Color3.fromRGB(70, 90, 140), Enum.Material.Fabric)
	props.mug = npcPart(m, Vector3.new(0.55, 0.65, 0.55), Color3.fromRGB(240, 240, 245), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	props.ball = npcPart(m, Vector3.new(1.15, 1.15, 1.15), Color3.fromRGB(240, 120, 40), Enum.Material.Rubber, Enum.PartType.Ball)
end

local function nearestPlayerPos(pos, maxDist)
	local best, bestD = nil, maxDist
	for _, p in ipairs(Players:GetPlayers()) do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if root then
			local d = (root.Position - pos).Magnitude
			if d < bestD then best, bestD = root.Position, d end
		end
	end
	return best
end

-- Walkers: ping-pong along a straight sidewalk path.
local walkers = {
	{ npc = dogWalker, from = Vector3.new(-48, 0.45, 24), to = Vector3.new(48, 0.45, 24), speed = 7, dist = 40, dir = 1, dog = true },
	{ npc = jogger, from = Vector3.new(48, 0.45, 28), to = Vector3.new(-48, 0.45, 28), speed = 13, dist = 40, dir = 1, jogging = true },
	{ npc = mailCarrier, from = Vector3.new(-48, 0.45, 22.8), to = Vector3.new(48, 0.45, 22.8), speed = 6, dist = 60, dir = 1, mail = true },
	{ npc = bikeKid, from = Vector3.new(-48, 0, 32), to = Vector3.new(64, 0, 32), speed = 17, dist = 20, dir = 1, bike = true },
}

local npcTime = 0
RunService.Heartbeat:Connect(function(dt)
	dt = math.min(dt or 0.016, 0.1)
	npcTime += dt
	local t = npcTime

	-- Shopkeeper behind the counter; waves when a player is near.
	local skPos = Vector3.new(8, 0.6, -22)
	local near = nearestPlayerPos(skPos, 26)
	local skCF = near and CFrame.lookAt(skPos, Vector3.new(near.X, skPos.Y, near.Z))
		or CFrame.new(skPos) * CFrame.Angles(0, math.pi + math.sin(t * 0.4) * 0.3, 0)
	local skWave = near and ((t % 9) < 2.4) and 1 or 0
	posePerson(shopkeeper, skCF, t, { wave = skWave })
	if skBubble then
		local skLines = { "Jet nozzle's in stock - check the wall!",
			"Bag before the gust, trust me.", "Rake's worth every coin." }
		local msg = skLines[math.floor(t / 11) % 3 + 1]
		if skBubble.Text ~= msg then skBubble.Text = msg end
		skBubble.Parent.Enabled = msg ~= ""
	end

	-- Site homeowners watch their property, arms crossed; wave near
	-- the end. Entries are pruned by teardownInstance.
	for _, ho in ipairs(siteHomeowners) do
		if ho.npc then
		local hoNear = nearestPlayerPos(ho.pos, 52)
		local pctHere = (ho.instance ~= nil and not ho.instance.tornDown)
			and jobPct(ho.instance) or 0
		local phase = ho.npc.phase or 0
		local celebrate = pctHere >= 90 and ((t + phase) % 6) < 2.4
		local hoCF = hoNear and CFrame.lookAt(ho.pos, Vector3.new(hoNear.X, ho.pos.Y, hoNear.Z))
			or CFrame.new(ho.pos) * CFrame.Angles(0, math.pi, 0)
		if celebrate then
			hoCF = hoCF * CFrame.new(0, math.abs(math.sin(t * 6)) * 0.35, 0)
		end
		local waveNow = pctHere >= 75 and pctHere < 90
			and ((t + phase) % 8) < 2.2
		posePerson(ho.npc, hoCF, t,
			celebrate and { celebrate = true }
			or waveNow and { wave = 1 } or { armsCrossed = true })
		if ho.bubbleLabel then
			local lines = pctHere >= 95 and { "Spotless! Thank you!",
					"I can see the lawn again!", "Best crew in town!" }
				or pctHere >= 75 and { "Nearly there - finish line!",
					"One more pass!", "The neighbours are jealous." }
				or pctHere >= 40 and { "Looking great, keep going!",
					"That cone work is tidy.", "Coffee's on when you're done." }
				or pctHere >= 10 and { "Thanks for coming out!",
					"Watch the wet clumps.", "Gusts take loose piles!" }
				or { "Herd them to a tarp, please!",
					"Whole property, if you can.", "Mind the flower beds!" }
			local msg = lines[math.floor(t / 9 + phase) % 3 + 1]
			if ho.bubbleLabel.Text ~= msg then ho.bubbleLabel.Text = msg end
			ho.bubbleLabel.Parent.Enabled = msg ~= ""
		end
		end
	end
	props.mug.CFrame = CFrame.new(4, 4.6, -18) -- parked on the shop counter (hub compact)

	-- Porch sitter rocking by the hub plaza bench.
	local rock = math.sin(t * 1.5) * 0.07
	local chairCF = CFrame.new(-16, 1.3, 66) * CFrame.Angles(0, math.pi, 0) * CFrame.Angles(rock, 0, 0)
	props.chairSeat.CFrame = chairCF * CFrame.new(0, 1.7, 0)
	props.chairBack.CFrame = chairCF * CFrame.new(0, 3.1, 1.05) * CFrame.Angles(math.rad(10), 0, 0)
	props.chairLegL.CFrame = chairCF * CFrame.new(-1.0, 0.85, 0)
	props.chairLegR.CFrame = chairCF * CFrame.new(1.0, 0.85, 0)
	posePerson(porchSitter, chairCF * CFrame.new(0, 0.55, 0.15), t, { seated = true, headTilt = 0.12 })
	if porchBubble then
		local pLines = { "Lovely autumn, isn't it?",
			"Those kids never tire.", "Tea, then more leaves." }
		local msg = pLines[math.floor(t / 13) % 3 + 1]
		if porchBubble.Text ~= msg then porchBubble.Text = msg end
		porchBubble.Parent.Enabled = msg ~= ""
	end
	props.cane.CFrame = chairCF * CFrame.new(1.7, 1.8, -0.6) * CFrame.Angles(math.rad(14), 0, math.rad(-10))

	-- Kids tossing a ball on the hub plaza grass.
	local aPos, bPos = Vector3.new(-42, 0, 58), Vector3.new(-30, 0, 58)
	local toss = (t % 2.4) / 2.4
	local fromA = math.floor(t / 2.4) % 2 == 0
	local p0, p1 = fromA and aPos or bPos, fromA and bPos or aPos
	local ballPos = p0:Lerp(p1, toss) + Vector3.new(0, 3.4 + math.sin(toss * math.pi) * 4.2, 0)
	props.ball.CFrame = CFrame.new(ballPos)
	posePerson(kidA, CFrame.lookAt(aPos, bPos), t,
		{ armRaiseR = fromA and (-2.6 + toss * 1.8) or -2.4, headTilt = -0.25 })
	posePerson(kidB, CFrame.lookAt(bPos, aPos), t,
		{ armRaiseR = (not fromA) and (-2.6 + toss * 1.8) or -2.4, headTilt = -0.25 })
	-- pair chatter synced to the toss: thrower calls, catcher answers
	if kidABubble and kidBBubble then
		local aMsg = fromA and "Catch!" or ""
		local bMsg = (not fromA) and "Got it!" or ""
		if kidABubble.Text ~= aMsg then kidABubble.Text = aMsg end
		kidABubble.Parent.Enabled = aMsg ~= ""
		if kidBBubble.Text ~= bMsg then kidBBubble.Text = bMsg end
		kidBBubble.Parent.Enabled = bMsg ~= ""
	end

	-- Sidewalk / street walkers.
	for _, w in ipairs(walkers) do
		local pathLen = (w.to - w.from).Magnitude
		w.dist += w.speed * (R8.npcSpeedMult or 1) * dt * w.dir -- r8 schedule
		if w.dist > pathLen then w.dist, w.dir = pathLen, -1 end
		if w.dist < 0 then w.dist, w.dir = 0, 1 end
		local pos = w.from:Lerp(w.to, w.dist / pathLen)
		local ahead = pos + (w.to - w.from).Unit * w.dir
		local cf = CFrame.lookAt(pos, Vector3.new(ahead.X, pos.Y, ahead.Z))
		local phase = w.dist * (w.bike and 1.5 or w.jogging and 1.15 or 1.35)
		if w.bike then
			-- bike under the kid; kid seated, pedaling, hands on bars
			local spin = w.dist / 1.25
			local bp = bike.parts
			bp.wheelF.CFrame = cf * CFrame.new(0, 1.25, -1.95) * CFrame.Angles(spin, 0, 0)
			bp.wheelR.CFrame = cf * CFrame.new(0, 1.25, 1.95) * CFrame.Angles(spin, 0, 0)
			bp.wheelFHub.CFrame = cf * CFrame.new(0, 1.25, -1.95)
			bp.wheelRHub.CFrame = cf * CFrame.new(0, 1.25, 1.95)
			bp.wheelFSpoke.CFrame = cf * CFrame.new(0, 1.25, -1.95) * CFrame.Angles(spin, 0, 0)
			bp.wheelRSpoke.CFrame = cf * CFrame.new(0, 1.25, 1.95) * CFrame.Angles(spin, 0, 0)
			bp.frame.CFrame = cf * CFrame.new(0, 2.15, 0) * CFrame.Angles(math.rad(-9), 0, 0)
			bp.seatPost.CFrame = cf * CFrame.new(0, 2.5, 1.15) * CFrame.Angles(math.rad(14), 0, 0)
			bp.seat.CFrame = cf * CFrame.new(0, 3.3, 1.35)
			bp.fork.CFrame = cf * CFrame.new(0, 2.3, -1.8) * CFrame.Angles(math.rad(-16), 0, 0)
			bp.bars.CFrame = cf * CFrame.new(0, 3.55, -1.55)
			posePerson(w.npc, cf * CFrame.new(0, 1.55, 0.55), t,
				{ seated = true, pedal = true, walkPhase = phase, holdBars = true, lean = 0.28 })
		else
			posePerson(w.npc, cf, t, {
				walkPhase = phase, jogging = w.jogging,
				swing = w.jogging and 0.85 or 0.55, armSwing = w.jogging and 0.95 or 0.55,
				lean = w.jogging and 0.14 or 0.03,
				armRaiseR = w.dog and -0.7 or nil, -- leash hand held out
			})
		end
		if w.mail and mailCarrier.handLCF then
			props.mailBag.CFrame = cf * CFrame.new(-1.55, 2.9, 0.25)
		end
		if w.dog then
			local dogCF = cf * CFrame.new(2.3, 0, -1.6)
			local trot = math.sin(phase * 2) * 0.09
			local dp = dog.parts
			dp.body.CFrame = dogCF * CFrame.new(0, 1.55 + trot, 0)
			dp.head.CFrame = dogCF * CFrame.new(0, 2.15 + trot, -1.35)
			dp.snout.CFrame = dogCF * CFrame.new(0, 1.95 + trot, -2.1)
			dp.nose.CFrame = dogCF * CFrame.new(0, 2.05 + trot, -2.48)
			dp.earL.CFrame = dogCF * CFrame.new(-0.55, 2.2 + trot, -1.2) * CFrame.Angles(0.25, 0, 0.3)
			dp.earR.CFrame = dogCF * CFrame.new(0.55, 2.2 + trot, -1.2) * CFrame.Angles(0.25, 0, -0.3)
			dp.collar.CFrame = dogCF * CFrame.new(0, 2.0 + trot, -0.95)
			dp.tail.CFrame = dogCF * CFrame.new(0, 2.15 + trot, 1.25)
				* CFrame.Angles(math.rad(48), math.sin(t * 11) * 0.55, 0) * CFrame.new(0, 0.55, 0)
			for _, leg in ipairs({ "FL", "FR", "BL", "BR" }) do
				local lx = (leg == "FL" or leg == "BL") and -0.36 or 0.36
				local lz = (leg == "FL" or leg == "FR") and -0.78 or 0.78
				local diag = (leg == "FL" or leg == "BR") and 1 or -1
				dp["leg" .. leg].CFrame = dogCF * CFrame.new(lx, 1.15, lz)
					* CFrame.Angles(math.sin(phase * 2) * 0.6 * diag, 0, 0) * CFrame.new(0, -0.55, 0)
			end
			-- leash stretched hand -> collar
			if dogWalker.handRCF then
				local handPos = dogWalker.handRCF.Position
				local collarPos = dp.collar.CFrame.Position
				local mid = (handPos + collarPos) / 2
				local len = (handPos - collarPos).Magnitude
				dog.parts.leash.Size = Vector3.new(0.09, 0.09, len)
				dog.parts.leash.CFrame = CFrame.lookAt(mid, collarPos)
			end
		end
	end
end)


---------------------------------------------------------------- STARTUP STATS
-- SITESTATS: report template dims/leaf from data only. This used to
-- BUILD every template once at boot (~13 whole sites created and
-- destroyed before the first player could move) -- a real first-load
-- hitch in Studio for a print statement. Site part counts are now
-- measured by the headless harness when it actually takes each job.
local hubPartCount = partCount
local hubRefillCount = #refillPoints
local hubNpcCount = #npcs
if hubPartCount > CONFIG.HubPartCap then
	CONFIG.logFallbackOnce("hub-cap", string.format("[LeafBlower] hub parts=%d over cap %d", hubPartCount, CONFIG.HubPartCap))
end
print(string.format("HUBSTATS dims=%dx%d parts=%d refill=%d npcs=%d",
	HUB_W, HUB_D, hubPartCount, hubRefillCount, hubNpcCount))
for _, template in ipairs(jobOrder) do
	local b = template.site.bounds
	print(string.format("SITESTATS %s dims=%dx%d leaf=%d (not built at boot)",
		template.id, b[3] - b[1], b[4] - b[2], template.leafTotal))
end
print(string.format("[LeafBlower] hub built: %d parts (baseline %d), %d jobs, %d refill points (baseline %d), %d npcs (baseline %d), %d active sites",
	partCount, hubPartCount, #jobOrder, #refillPoints, hubRefillCount,
	#npcs, hubNpcCount, #activeInstances))

-- ===== WorkerC detail pass (2026-12-31): spawn framing, horizon.
-- Visual only: non-collide/query/touch, no lights/prompts/economy. Guarded.
-- Waves: (1) leaf-bag/rake/birdhouse framing at spawn, (2) garland +
-- (3) autumn tree line + houses on horizon. (Board garland removed Jan 1.)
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
		local ORANGE = Color3.fromRGB(255, 128, 32)
		local RED = Color3.fromRGB(232, 64, 52)
		local GOLD = Color3.fromRGB(255, 190, 48)
		local GREEN = Color3.fromRGB(52, 180, 84)
		local TEAL = Color3.fromRGB(20, 178, 170)
		local WOOD = Color3.fromRGB(150, 98, 58)
		local CREAM = Color3.fromRGB(255, 240, 210)
		-- wave 1: leaf bags + rake rack + birdhouses flanking spawn (0,58)
		local function leafBag(x, z, col, s)
			part("WC_LeafBag", Vector3.new(2.1 * s, 2.5 * s, 2.1 * s), CFrame.new(x, 1.2 * s, z), col, Enum.Material.Fabric, "Ball")
			part("WC_LeafBagTie", Vector3.new(0.6 * s, 0.7 * s, 0.6 * s), CFrame.new(x, 2.7 * s, z), GOLD, Enum.Material.Fabric, "Ball")
			part("WC_LeafBagBand", Vector3.new(0.5 * s, 2.16 * s, 2.16 * s),
				CFrame.new(x, 1.7 * s, z) * CFrame.Angles(0, 0, math.pi / 2), CREAM, Enum.Material.Fabric, "Cyl")
		end
		leafBag(-9, 63, GREEN, 1.1); leafBag(-11.5, 60.5, ORANGE, 0.9); leafBag(-8.6, 59.5, TEAL, 0.8)
		leafBag(11, 66, ORANGE, 1.05); leafBag(13.4, 63.5, GREEN, 0.85)
		part("WC_RakePost", Vector3.new(0.4, 4.8, 0.4), CFrame.new(-14, 2.4, 52), WOOD, Enum.Material.Wood)
		part("WC_RakePost", Vector3.new(0.4, 4.8, 0.4), CFrame.new(-9, 2.4, 52), WOOD, Enum.Material.Wood)
		part("WC_RakeBar", Vector3.new(5.6, 0.35, 0.35), CFrame.new(-11.5, 4.6, 52), WOOD, Enum.Material.Wood)
		for i = 1, 4 do
			local x = -13.3 + (i - 1) * 1.25
			part("WC_RakeShaft", Vector3.new(0.18, 4.1, 0.18),
				CFrame.new(x, 2.6, 52.4) * CFrame.Angles(0.2, 0, 0), WOOD, Enum.Material.Wood)
			part("WC_RakeHead", Vector3.new(1.5, 0.28, 0.18), CFrame.new(x, 0.75, 52.85),
				({ RED, GOLD, TEAL, GREEN })[i], Enum.Material.Metal)
			for t = -2, 2 do
				part("WC_RakeTooth", Vector3.new(0.12, 0.55, 0.12),
					CFrame.new(x + t * 0.3, 0.38, 52.85), Color3.fromRGB(210, 218, 226), Enum.Material.Metal)
			end
		end
		local function birdhouse(x, z, col)
			part("WC_BirdPole", Vector3.new(0.45, 7.5, 0.45), CFrame.new(x, 3.75, z), WOOD, Enum.Material.Wood)
			part("WC_BirdBox", Vector3.new(2.2, 2.6, 2.2), CFrame.new(x, 8.6, z), col, Enum.Material.WoodPlanks)
			part("WC_BirdRoof", Vector3.new(3.0, 1.6, 3.0),
				CFrame.new(x, 10.6, z) * CFrame.Angles(0, math.pi / 2, 0), RED, Enum.Material.Slate, "Wedge")
			part("WC_BirdHole", Vector3.new(0.25, 0.95, 0.95),
				CFrame.new(x, 9.0, z + 1.1) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(40, 30, 26), nil, "Cyl")
			part("WC_BirdPerch", Vector3.new(0.18, 0.18, 1.1), CFrame.new(x, 8.15, z + 1.5), WOOD, Enum.Material.Wood)
		end
		birdhouse(-16, 68, TEAL); birdhouse(16, 70, GOLD)
		-- flower beds flanking the spawn->board path
		for _, bed in ipairs({ { -6, 50 }, { 8, 62 } }) do
			part("WC_BedSoil", Vector3.new(7, 0.7, 3.2), CFrame.new(bed[1], 0.35, bed[2]),
				Color3.fromRGB(110, 72, 44), Enum.Material.Ground)
			for i = 0, 6 do
				local fx = bed[1] - 2.7 + i * 0.9
				part("WC_FlowerStem", Vector3.new(0.14, 1.1, 0.14), CFrame.new(fx, 1.1, bed[2] + (i % 2) * 0.9 - 0.45), GREEN, Enum.Material.Grass)
				part("WC_FlowerHead", Vector3.new(0.72, 0.72, 0.72), CFrame.new(fx, 1.85, bed[2] + (i % 2) * 0.9 - 0.45),
					({ RED, GOLD, Color3.fromRGB(255, 110, 180), ORANGE })[1 + i % 4], nil, "Ball")
			end
		end
		-- stepping-stone discs + leaf piles framing spawn foreground
		for i = 0, 5 do
			part("WC_StepStone", Vector3.new(0.35, 3.4, 3.4),
				CFrame.new(-5.5 + (i % 2) * 2.2, 0.18, 64 - i * 3.4) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(226, 214, 188), Enum.Material.Concrete, "Cyl")
			part("WC_LeafPile", Vector3.new(3.6, 1.15, 3.6),
				CFrame.new(6.5 - (i % 2) * 1.6, 0.5, 65 - i * 3.6),
				({ ORANGE, RED, GOLD })[1 + i % 3], Enum.Material.Grass, "Ball")
		end
		-- wave 3: autumn tree line + houses on the horizon
		local function autumnTree(x, z, s, tint)
			part("WC_TreeTrunk", Vector3.new(1.1 * s, 5 * s, 1.1 * s), CFrame.new(x, 2.5 * s, z), WOOD, Enum.Material.Wood)
			part("WC_TreeCanopy", Vector3.new(8 * s, 6.5 * s, 8 * s), CFrame.new(x, 8 * s, z), tint, Enum.Material.Grass, "Ball")
			part("WC_TreeCanopy2", Vector3.new(5.5 * s, 4.5 * s, 5.5 * s),
				CFrame.new(x + 2.4 * s, 10.4 * s, z + 1 * s), GOLD, Enum.Material.Grass, "Ball")
			part("WC_TreeCanopy3", Vector3.new(4.6 * s, 4 * s, 4.6 * s),
				CFrame.new(x - 2.6 * s, 9.6 * s, z - 1 * s), RED, Enum.Material.Grass, "Ball")
		end
		local tints = { ORANGE, RED, Color3.fromRGB(244, 160, 40), Color3.fromRGB(214, 84, 36) }
		for i = 0, 10 do
			autumnTree(-180 + i * 36 + (i % 3) * 7, -172 - (i % 2) * 18, 1.6 + (i % 3) * 0.3, tints[1 + i % 4])
		end
		for i = 0, 5 do
			autumnTree(-192 - (i % 2) * 14, -100 + i * 44, 1.5 + (i % 2) * 0.4, tints[1 + i % 4])
			autumnTree(198 + (i % 2) * 14, -100 + i * 44, 1.5 + ((i + 1) % 2) * 0.4, tints[1 + (i + 1) % 4])
		end
		local function house(x, z, wall, roof)
			part("WC_HouseWall", Vector3.new(18, 10, 14), CFrame.new(x, 5, z), wall, Enum.Material.Brick)
			part("WC_HouseRoof", Vector3.new(20, 6, 16),
				CFrame.new(x, 12.8, z) * CFrame.Angles(0, math.pi / 2, 0), roof, Enum.Material.Slate, "Wedge")
			for _, wx in ipairs({ -5, 5 }) do
				part("WC_HouseWindow", Vector3.new(3.4, 4, 0.3), CFrame.new(x + wx, 6, z + 7.1),
					Color3.fromRGB(255, 226, 150), Enum.Material.Neon)
				part("WC_HouseShutter", Vector3.new(1.0, 4, 0.24), CFrame.new(x + wx - 2.3, 6, z + 7.1), TEAL, Enum.Material.Wood)
				part("WC_HouseShutter", Vector3.new(1.0, 4, 0.24), CFrame.new(x + wx + 2.3, 6, z + 7.1), TEAL, Enum.Material.Wood)
			end
			part("WC_HouseDoor", Vector3.new(3.6, 7, 0.3), CFrame.new(x, 3.5, z + 7.1), RED, Enum.Material.Wood)
		end
		house(-112, -150, Color3.fromRGB(252, 222, 168), Color3.fromRGB(176, 64, 48))
		house(88, -156, Color3.fromRGB(170, 220, 252), Color3.fromRGB(64, 96, 168))
		house(162, -112, Color3.fromRGB(255, 196, 170), Color3.fromRGB(44, 150, 110))
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKERC leaf detail parts=%d", n))
	end
end)()

-- DEEP-DETAIL leaf (2026-12-31 work-mode): modeled maples/carts/interior/
-- horizon/ground litter. Visual-only, off the spawn path.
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

local CORAL,TEAL,GOLD,BLUE,WOOD,DARK,CREAM,GRASS = C(255,110,60),C(20,184,166),C(255,196,64),C(52,140,255),C(150,98,58),C(52,38,30),C(255,244,214),C(92,178,84)
local AUTUMN={C(255,128,32),C(238,72,48),C(255,184,48),C(214,92,36),C(255,150,70)}
-- 1) Modeled maples: branched trunks, clustered puffs, falling-leaf discs
local function maple(x,z,s)
  P("DeepMapleTrunk",Vector3.new(1.25*s,6.5*s,1.25*s),CFrame.new(x,3.25*s,z)*CFrame.Angles(0,0,math.pi/2),C(122,78,48),Enum.Material.Wood,"Cyl")
  for i=0,4 do local a=i*1.256
    P("DeepMapleBranch",Vector3.new(0.55*s,4.6*s,0.55*s),CFrame.new(x+math.cos(a)*1.7*s,7.6*s,z+math.sin(a)*1.7*s)*CFrame.Angles(math.sin(a)*0.7,0,-math.cos(a)*0.7),C(122,78,48),Enum.Material.Wood,"Cyl") end
  for i=1,11 do local a=i*2.399; local r=(i%4)*1.55*s
    P("DeepMaplePuff",Vector3.new((4.6-(i%3))*s,(3.4-(i%3)*0.5)*s,(4.6-(i%3))*s),CFrame.new(x+math.cos(a)*r,(10.2+(i%3)*1.5)*s,z+math.sin(a)*r),AUTUMN[1+i%5],Enum.Material.Grass,"Ball") end
  for i=1,10 do local a=i*2.1; P("DeepFallenLeaf",Vector3.new(1.5,0.14,1.1),CFrame.new(x+math.cos(a)*(3+i%4),0.16,z+math.sin(a)*(3+i%4))*CFrame.Angles(0,a,0),AUTUMN[1+i%5],Enum.Material.Grass,"Ball") end
end
maple(-36,34,1.15); maple(40,30,1.05); maple(-58,74,1.3); maple(62,72,1.2); maple(-22,92,1.1); maple(28,96,1.0)
-- 2) Cider cart west: barrels with hoops, apples, striped awning scallops
local cx,cz=-46,58
box("DeepCiderBody",cx,2.1,cz,10,3,5,C(214,92,36),Enum.Material.WoodPlanks); grain(cx,2.1,cz+2.56,9.2,0,C(160,64,28))
box("DeepCiderCounter",cx,3.8,cz,10.8,0.4,6,CREAM,Enum.Material.WoodPlanks)
for _,s in ipairs({-1,1}) do box("DeepAwningPost",cx+s*4.8,6.4,cz+2.4,0.4,5.6,0.4,WOOD,Enum.Material.Wood) end
for i=0,7 do box("DeepAwningStripe",cx-4.9+i*1.4,9.5,cz+0.8,1.45,0.3,6.4,i%2==0 and CORAL or CREAM,Enum.Material.Fabric)
  P("DeepAwningScallop",Vector3.new(1.4,1.0,0.35),CFrame.new(cx-4.9+i*1.4,9.0,cz+3.9),i%2==0 and CREAM or CORAL,Enum.Material.Fabric,"Ball") end
for i=0,2 do local bx=cx-3.4+i*3.4
  P("DeepBarrel",Vector3.new(2.5,3.1,3.1),CFrame.new(bx,5.6,cz-0.8)*CFrame.Angles(0,0,math.pi/2),WOOD,Enum.Material.WoodPlanks,"Cyl")
  for _,hy in ipairs({4.6,6.6}) do P("DeepBarrelHoop",Vector3.new(0.35,3.3,3.3),CFrame.new(bx,hy,cz-0.8)*CFrame.Angles(0,0,math.pi/2),DARK,Enum.Material.Metal,"Cyl") end
  for j=1,6 do P("DeepApple",Vector3.new(0.72,0.72,0.72),CFrame.new(bx-0.8+(j%3)*0.8,7.45,cz-1.5+math.floor(j/3)*1.1),j%2==0 and C(232,48,48) or GOLD,Enum.Material.SmoothPlastic,"Ball") end
end
-- 3) Leaf-vac truck east: cab glass, vac hose rings, hopper, treads
local px,pz=52,86
box("DeepVacBody",px,3.4,pz,15,3.6,5.6,C(64,190,110),Enum.Material.Metal)
box("DeepVacCab",px+5.2,6.6,pz,5.4,3.6,5.2,C(64,190,110),Enum.Material.Metal)
box("DeepVacGlass",px+7.6,7.1,pz,0.35,2.2,4.4,C(160,230,255),Enum.Material.Glass)
box("DeepVacHopper",px-3.8,6.4,pz,7.6,2.8,5.1,C(255,150,50),Enum.Material.Metal)
for i=1,12 do P("DeepLeafHeap",Vector3.new(1.7,1.3,1.7),CFrame.new(px-6.4+(i%4)*1.8,8.15,pz-1.5+math.floor(i/4)*1.6),AUTUMN[1+i%5],Enum.Material.Grass,"Ball") end
for i=0,6 do P("DeepHoseRing",Vector3.new(1.9-i*0.09,0.55,1.9-i*0.09),CFrame.new(px+9.6,5.6-i*0.72,pz+2.8)*CFrame.Angles(0.5,0,0),DARK,Enum.Material.Rubber,"Cyl") end
P("DeepVacNozzle",Vector3.new(2.6,1.8,2.6),CFrame.new(px+10.4,0.9,pz+4.4),GOLD,Enum.Material.Metal,"Wedge")
for _,wx in ipairs({-4.8,4.8}) do for _,s in ipairs({-1,1}) do
  P("DeepTire",Vector3.new(1.3,3.6,3.6),CFrame.new(px+wx,1.8,pz+s*3.0)*CFrame.Angles(0,0,math.pi/2),DARK,Enum.Material.Rubber,"Cyl")
  P("DeepHubcap",Vector3.new(1.45,1.5,1.5),CFrame.new(px+wx,1.8,pz+s*3.0)*CFrame.Angles(0,0,math.pi/2),CREAM,Enum.Material.Metal,"Cyl") end end
-- 4) Open shop interior diorama NE: shelves of modeled blowers, counter, rug, plants
local ix,iz=66,16
box("DeepShopFloor",ix,0.35,iz,24,0.7,17,C(196,150,104),Enum.Material.WoodPlanks); grain(ix,0.75,iz,22,0,C(150,108,68))
box("DeepShopBack",ix,6.5,iz-8.5,24,13,0.8,C(255,214,150),Enum.Material.Brick)
for r=0,5 do box("DeepMortar",ix,1.4+r*2.1,iz-8.0,24.05,0.18,0.14,CREAM,Enum.Material.Concrete) end
for _,s in ipairs({-1,1}) do box("DeepShopSide",ix+s*12,6.5,iz,0.8,13,17,C(244,190,120),Enum.Material.Brick) end
P("DeepShopRoof",Vector3.new(26,6,19),CFrame.new(ix,16,iz)*CFrame.Angles(0,math.pi/2,0),C(180,70,50),Enum.Material.Slate,"Wedge")
shingles(ix,14.2,iz+7.5,24,0,C(140,52,40))
box("DeepRug",ix,0.85,iz+1,13,0.18,8,C(238,72,48),Enum.Material.Fabric)
box("DeepRugInner",ix,0.97,iz+1,10.5,0.14,5.8,GOLD,Enum.Material.Fabric)
for r=0,2 do box("DeepShelf",ix-6,2.6+r*2.7,iz-6.9,11,0.35,2.2,WOOD,Enum.Material.Wood)
  for i=0,3 do local bx=ix-10.2+i*2.9; local col=({CORAL,TEAL,BLUE,GOLD})[1+(i+r)%4]
    box("DeepBlowerBody",bx,3.55+r*2.7,iz-6.9,1.9,1.25,1.25,col,Enum.Material.Metal)
    P("DeepBlowerNozzle",Vector3.new(2.2,0.85,0.85),CFrame.new(bx+1.9,3.45+r*2.7,iz-6.9),DARK,Enum.Material.Metal,"Wedge")
    box("DeepBlowerHandle",bx-0.3,4.45+r*2.7,iz-6.9,1.1,0.3,0.35,DARK,Enum.Material.Metal) end end
box("DeepCounter",ix+6.5,2.0,iz+3.8,8.5,3.4,2.8,TEAL,Enum.Material.WoodPlanks)
box("DeepCounterTop",ix+6.5,3.9,iz+3.8,9,0.35,3.3,CREAM,Enum.Material.Marble)
for i=1,4 do P("DeepPlant",Vector3.new(1.5,1.8,1.5),CFrame.new(ix-10+i*6.5,1.9,iz+6.8),C(52,170,90),Enum.Material.Grass,"Ball")
  P("DeepPlantPot",Vector3.new(1.3,1.2,1.3),CFrame.new(ix-10+i*6.5,1.0,iz+6.8)*CFrame.Angles(0,0,math.pi/2),CORAL,Enum.Material.SmoothPlastic,"Cyl") end
-- 5) Horizon shuttered houses + maple ridge
local function house(x,z,wall,roof)
  box("DeepHouseWall",x,5.5,z,19,11,14,wall,Enum.Material.Brick)
  P("DeepHouseRoof",Vector3.new(21,6,16),CFrame.new(x,14,z)*CFrame.Angles(0,math.pi/2,0),roof,Enum.Material.Slate,"Wedge")
  shingles(x,12.2,z+7,19,0,roof)
  for _,wx in ipairs({-5.5,5.5}) do box("DeepHouseWindow",x+wx,6.4,z+7.1,3.4,4,0.3,C(255,220,130),Enum.Material.Neon)
    box("DeepWindowCrossV",x+wx,6.4,z+7.3,0.28,4,0.16,CREAM,Enum.Material.Wood)
    box("DeepWindowCrossH",x+wx,6.4,z+7.3,3.4,0.28,0.16,CREAM,Enum.Material.Wood)
    for _,s in ipairs({-1,1}) do box("DeepShutter",x+wx+s*2.5,6.4,z+7.15,1.2,4,0.22,TEAL,Enum.Material.WoodPlanks) end end
  box("DeepHouseDoor",x,3.4,z+7.1,3.6,6.8,0.3,C(140,70,40),Enum.Material.Wood)
  box("DeepChimney",x+6,16.5,z-2,2.4,6,2.4,C(168,84,70),Enum.Material.Brick)
  for i=1,3 do P("DeepSmoke",Vector3.new(1.6+i*0.7,1.6+i*0.7,1.6+i*0.7),CFrame.new(x+6+i*1.2,20.5+i*1.7,z-2),CREAM,Enum.Material.SmoothPlastic,"Ball",0.45) end
end
house(-120,-150,C(255,190,120),C(180,70,50)); house(20,-168,C(170,220,255),C(70,90,160)); house(150,-140,C(255,170,190),C(60,160,110))
for i=0,10 do maple(-205+i*42,-196-(i%2)*20,2.0+(i%3)*0.35) end
-- 6) Ground variation: leaf litter, grass tufts, stepping stones, pumpkins
for i=1,52 do local a=i*2.399; P("DeepLitter",Vector3.new(3.4+(i%4),0.16,2.6+(i%3)),CFrame.new(math.cos(a)*(30+(i*13)%56),0.15,46+math.sin(a)*(24+(i*17)%50))*CFrame.Angles(0,a,0),AUTUMN[1+i%5],Enum.Material.Grass,"Ball",0.12) end
for i=1,40 do local a=i*1.93; for j=0,2 do P("DeepTuft",Vector3.new(0.32,1.5,0.7),CFrame.new(math.cos(a)*(26+(i*11)%52)+j*0.45,0.75,48+math.sin(a)*(20+(i*7)%46))*CFrame.Angles(0.25-j*0.25,a,0),j%2==0 and GRASS or C(64,150,70),Enum.Material.Grass,"Wedge") end end
for i=0,11 do P("DeepStepStone",Vector3.new(3.2,0.35,2.4),CFrame.new(-16+(i%2)*1.6,0.2,92-i*3.4)*CFrame.Angles(0,i*0.4,0),C(190,185,175),Enum.Material.Slate,"Cyl") end
for i=1,7 do local px2=-30+i*9; P("DeepPumpkin",Vector3.new(2.2,1.9,2.2),CFrame.new(px2,0.95,102+(i%2)*3),C(255,128,32),Enum.Material.SmoothPlastic,"Ball")
  box("DeepPumpkinStem",px2,2.15,102+(i%2)*3,0.4,0.8,0.4,C(52,140,70),Enum.Material.Grass,0.3) end
local n=0; for _,d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n+=1 end end
print(string.format("DEEP leaf detail parts=%d",n))
end
end)()

-- ===== FACADE DETAIL PASS (2026-12-31, Bobby: buildings read 2000s
-- Roblox vs the UI) ===== Spawn-facing main building gets layered
-- trim: cornice dentils, pilaster caps, window frames/mullions/sills,
-- awning scallops, sign dressing, roof crest/shingles, material
-- bands. Perf-aware: ~120 parts, anchored, no collide/query/touch,
-- no shadows on trim, no new lights.
;(function()
	local WS = game:GetService("Workspace")
	if WS:FindFirstChild("FacadePass") then return end
	local root = Instance.new("Model"); root.Name = "FacadePass"; root.Parent = WS
	local n = 0
	local function part(name, size, cf, color, mat, shape)
		local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
		-- +46z: hub-compact (below) moves the Shop model +46z; the
		-- facade is built at the shop's FINAL spot so trim lands on it
		p.Name = name; p.Size = size; p.CFrame = cf + Vector3.new(0, 0, 46); p.Color = color
		p.Material = mat or Enum.Material.SmoothPlastic
		if shape == "Ball" then p.Shape = Enum.PartType.Ball
		elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false; p.Parent = root
		pcall(function() p:SetAttribute("DetailDecor", true) end)
		n += 1
		return p
	end
	local function box(name, x, y, z, sx, sy, sz, color, mat, ry)
		return part(name, Vector3.new(sx, sy, sz),
			CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0), color, mat)
	end
	local CREAM = Color3.fromRGB(252, 246, 230)
	local WOOD = Color3.fromRGB(140, 95, 60)
	local LEAFC = { Color3.fromRGB(255, 140, 40), Color3.fromRGB(230, 80, 55),
		Color3.fromRGB(255, 195, 70), Color3.fromRGB(200, 110, 50) }
	-- leaf shop front z=-43 (hub 0,-58, w 40, h 16, roof y 16.6)
	box("FacadeCornice", 0, 16.15, -42.6, 43, 0.65, 1.6, CREAM, Enum.Material.Marble)
	for i = 0, 10 do
		box("FacadeDentil", -19 + i * 3.8, 15.55, -42.65, 1.9, 0.6, 1.1,
			WOOD, Enum.Material.Wood)
	end
	-- leaf garland swag across the fascia (sagging catenary of leaves)
	for i = 0, 16 do
		local t = i / 16
		part("GarlandLeaf", Vector3.new(2.3, 1.5, 0.8),
			CFrame.new(-19 + t * 38, 13.9 - math.sin(t * math.pi) * 1.7, -42.2)
				* CFrame.Angles(0, 0, math.rad((i % 5 - 2) * 16)),
			LEAFC[i % #LEAFC + 1], Enum.Material.SmoothPlastic, "Ball")
	end
	-- stone base + window boxes with autumn blooms
	box("StoneBase", 0, 1.0, -42.7, 41, 2.0, 0.9,
		Color3.fromRGB(142, 134, 122), Enum.Material.Slate)
	for _, wx in ipairs({ -14.5, 14.5 }) do
		box("WindowBox", wx, 2.6, -42.3, 11, 1.6, 1.9, WOOD, Enum.Material.WoodPlanks)
		for i = 0, 5 do
			part("WindowBloom", Vector3.new(1.6, 1.6, 1.6),
				CFrame.new(wx - 4.5 + i * 1.9, 3.8, -42.3),
				LEAFC[(i + (wx > 0 and 2 or 0)) % #LEAFC + 1],
				Enum.Material.SmoothPlastic, "Ball")
		end
		box("WinHeaderTrim", wx, 12.95, -42.7, 12.4, 0.65, 0.7, CREAM, Enum.Material.Marble)
	end
	-- side windows with trim (east wall faces the plaza)
	for i = 0, 1 do
		local wz = -66 + i * 13
		box("SideWinFrame", 20.35, 9.5, wz, 0.5, 7.2, 6.2, CREAM, Enum.Material.Marble)
		box("SideWinGlass", 20.5, 9.5, wz, 0.35, 6.4, 5.4,
			Color3.fromRGB(255, 226, 170), Enum.Material.Glass)
		box("SideWinMullion", 20.65, 9.5, wz, 0.3, 6.4, 0.45, WOOD, Enum.Material.Wood)
		box("SideWinSill", 20.45, 5.7, wz, 0.95, 0.55, 7.0, CREAM, Enum.Material.Marble)
	end
	-- roof shingle strips + ridge + leaf finials
	for i = 0, 4 do
		box("RoofShingleStrip", 0, 17.25, -70 + i * 6.2, 43.5, 0.26, 3.4,
			i % 2 == 0 and Color3.fromRGB(84, 88, 100) or Color3.fromRGB(70, 74, 84),
			Enum.Material.Slate)
	end
	for i = 0, 6 do
		part("RidgeCap", Vector3.new(1.9, 5.4, 1.9),
			CFrame.new(-18 + i * 6, 17.7, -58) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(96, 100, 112), Enum.Material.Slate, "Cyl")
	end
	for _, fx in ipairs({ -20, 20 }) do
		part("LeafFinial", Vector3.new(3.6, 2.2, 1.0),
			CFrame.new(fx, 18.6, -43) * CFrame.Angles(0, 0, math.rad(fx < 0 and -24 or 24)),
			LEAFC[fx < 0 and 1 or 2], Enum.Material.SmoothPlastic, "Ball")
	end
	print(string.format("FACADE pass parts=%d", n))
end)()

-- Crew C detail: tied leaf-bag row + leaning rake by spawn
-- (squashed bag bodies, tied necks, rake handle/head/tines;
-- decor only, no prompt/sign).
do
	local g = model(worldRoot, "CrewCLeafBags")
	local bagC = { Color3.fromRGB(52, 52, 58), Color3.fromRGB(70, 64, 52),
		Color3.fromRGB(44, 58, 48) }
	for i = 0, 3 do
		local bx, bz = 11 + i * 2.3, 65.5 + (i % 2) * 0.7
		box(g, bx, 1.05, bz, 2.0, 2.1, 2.0, bagC[i % 3 + 1],
			Enum.Material.SmoothPlastic, i * 17,
			{ name = "LeafBag", query = false, shadow = true, shape = Enum.PartType.Ball })
		box(g, bx, 2.35, bz, 0.55, 0.7, 0.55, bagC[i % 3 + 1],
			Enum.Material.SmoothPlastic, i * 23,
			{ name = "LeafBagTie", query = false, shape = Enum.PartType.Ball })
		box(g, bx + 0.5, 2.1, bz + 0.4, 0.7, 0.12, 0.5,
			Color3.fromRGB(214, 120, 40), Enum.Material.SmoothPlastic, i * 31,
			{ name = "LeafSpill", query = false })
	end
	box(g, 20.6, 2.6, 64.6, 0.24, 5.4, 0.24, Color3.fromRGB(150, 108, 66),
		Enum.Material.Wood, 0, { name = "RakeHandle", query = false })
	box(g, 20.6, 0.35, 64.6, 2.4, 0.22, 0.3, Color3.fromRGB(200, 205, 212),
		Enum.Material.Metal, 0, { name = "RakeHead", query = false, shadow = true })
	for i = 0, 7 do
		box(g, 19.55 + i * 0.3, 0.12, 64.85, 0.09, 0.3, 0.55,
			Color3.fromRGB(200, 205, 212), Enum.Material.Metal, 0,
			{ name = "RakeTine", query = false })
	end
end


-- Crew C detail: mulch-bag stack + hand fork west of the tied
-- leaf-bag row (7.3,65.6; spawn corridor x~0 clear). Modeled bags
-- (body/fold/stripe), spilled mulch, fork handle/tines; decor
-- only, no prompt/sign.
do
	local g = model(worldRoot, "CrewCMulchBags")
	for i = 0, 2 do
		local bx, by, bz = 6.6 + (i % 2) * 1.8, 0.8 + math.floor(i / 2) * 1.45, 65.6 + (i % 2) * 0.35
		box(g, bx, by, bz, 2.0, 1.5, 1.35, Color3.fromRGB(92, 64, 40),
			Enum.Material.Fabric, i * 12 - 8, { name = "MulchBag", query = false, shadow = true })
		box(g, bx, by + 0.82, bz, 1.6, 0.26, 1.05, Color3.fromRGB(78, 54, 34),
			Enum.Material.Fabric, i * 12 - 8, { name = "MulchBagFold", query = false })
		box(g, bx, by + 0.05, bz + 0.7, 1.3, 0.55, 0.06, Color3.fromRGB(232, 140, 44),
			Enum.Material.SmoothPlastic, i * 12 - 8, { name = "MulchBagStripe", query = false })
	end
	box(g, 8.9, 0.16, 66.6, 2.2, 0.3, 1.6, Color3.fromRGB(74, 52, 34),
		Enum.Material.Ground, 15, { name = "MulchSpill", query = false, shape = Enum.PartType.Ball })
	box(g, 9.6, 1.5, 65.2, 0.2, 3.0, 0.2, Color3.fromRGB(150, 108, 66),
		Enum.Material.Wood, 0, { name = "ForkHandle", query = false })
	for i = 0, 3 do
		box(g, 9.25 + i * 0.24, 0.22, 65.2, 0.09, 0.5, 0.09,
			Color3.fromRGB(200, 205, 212), Enum.Material.Metal, 0,
			{ name = "ForkTine", query = false })
	end
	box(g, 9.6, 0.52, 65.2, 1.05, 0.16, 0.16, Color3.fromRGB(200, 205, 212),
		Enum.Material.Metal, 0, { name = "ForkBar", query = false })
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
		slab("CompactGround", cx, -0.62, cz, w + 4, 1, d + 4, groundColor, 0, Enum.Material.Grass, "grass")
		slab("HedgeN", cx, 1.1, rect[2], w, 2.2, 2, hedgeColor, 0, Enum.Material.LeafyGrass, "autumn")
		slab("HedgeS", cx, 1.1, rect[4], w, 2.2, 2, hedgeColor, 0, Enum.Material.LeafyGrass, "autumn")
		slab("HedgeW", rect[1], 1.1, cz, 2, 2.2, d, hedgeColor, 0, Enum.Material.LeafyGrass, "autumn")
		slab("HedgeE", rect[3], 1.1, cz, 2, 2.2, d, hedgeColor, 0, Enum.Material.LeafyGrass, "autumn")
		for _, cap in ipairs({
			slab("HedgeTopN", cx, 2.05, rect[2], w, 2.1, 2.1, hedgeColor, 0, Enum.Material.LeafyGrass, "autumn", Enum.PartType.Cylinder),
			slab("HedgeTopS", cx, 2.05, rect[4], w, 2.1, 2.1, hedgeColor, 0, Enum.Material.LeafyGrass, "autumn", Enum.PartType.Cylinder),
			slab("HedgeTopW", rect[1], 2.05, cz, d, 2.1, 2.1, hedgeColor, math.pi / 2, Enum.Material.LeafyGrass, "autumn", Enum.PartType.Cylinder),
			slab("HedgeTopE", rect[3], 2.05, cz, d, 2.1, 2.1, hedgeColor, math.pi / 2, Enum.Material.LeafyGrass, "autumn", Enum.PartType.Cylinder),
		}) do cap.CanCollide = false; cap.CanQuery = false; cap.CastShadow = false end
		for _, seg in ipairs(paths) do
			local ax, az, bx, bz = seg[1], seg[2], seg[3], seg[4]
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			if len > 4 then
				local p = slab("CompactPath", (ax + bx) / 2, 0.07, (az + bz) / 2,
					6, 0.14, len, pathColor, math.atan2(bx - ax, bz - az),
					Enum.Material.Ground, "dirt")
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
	-- LEAF: spawn (0,58), no job board (Jan 1); shop was (0,-52), trophy
	-- hall x183..227, deco-store city + truck yard far out.
	-- Rect 150x130.
	local RECT = { -60, -35, 90, 95 }
	local world = findPath("LeafBlowerWorld")
	local hub = findPath("LeafBlowerWorld/Hub")
	killRoot("DeepDetail")
	killRoot("WorkerCDetail")
	-- FacadePass kept: built pre-shifted to the shop final spot (above)
	for _, n in ipairs({ "HubDeco", "TruckYard", "LeaderboardPlaza", "HubPark",
		"RankBoard", "HubCarRed", "HubCarBlue", "HubCarWhite", "HubCarSky",
		"PowerWire" }) do
		killPath("LeafBlowerWorld/Hub/" .. n)
	end
	-- shop south to the plaza (sign -> (0,3); ShopPos/prompt and
	-- shopkeeper pose re-pointed in source); refill point rides
	movePath("LeafBlowerWorld/Hub/Shop", 0, 46)
	-- trophy hall east of the board
	movePath("LeafBlowerWorld/TrophyHall", -148, -62)
	-- hub truck (refill) parked between shop and trophy hall
	movePath("LeafBlowerWorld/Hub/WorkTruck", 8, 34)
	for i = #refillPoints, 1, -1 do
		local r = refillPoints[i]
		if not r.owner then
			if inRect(r.pos.X, r.pos.Z, { -30, -80, 32, -25 }) then
				r.pos = r.pos + Vector3.new(0, 0, 46) -- shop refill
			elseif inRect(r.pos.X, r.pos.Z, { 25, -45, 50, -25 }) then
				r.pos = r.pos + Vector3.new(8, 0, 34) -- truck refill
			elseif not inRect(r.pos.X, r.pos.Z, { -120, -120, 140, 140 }) then
				-- far hub refill (truck yard) is gone with its building;
				-- site refills sit thousands of studs out and stay
				if math.abs(r.pos.X) < 400 and math.abs(r.pos.Z) < 400 then
					table.remove(refillPoints, i)
				end
			end
		end
	end
	-- one sign per building/station (FREE REFILL stays: functional)
	killSignClutter(world)
	killSignTexts(world, {
		["FAN NOZZLE"] = true, ["JET NOZZLE"] = true, ["TURBO NOZZLE"] = true,
		["WIDE NOZZLE"] = true, ["MOTOR UPGRADES"] = true,
		["TRY BEFORE YOU BUY"] = true, ["OPEN"] = true,
		["LEAF BLOWER SIMULATOR"] = true, ["1. TAKE A JOB"] = true,
		["2. HOLD + AIM"] = true, ["3. YOUR OWN SITE"] = true,
		["YOUR JOB SITE"] = true, ["ETERNAL AUTUMN"] = true,
		["COMPANY HQ"] = true, ["MAIN STREET"] = true,
		["QUICK ~5 MIN"] = true, ["NOZZLES"] = true, ["RAKE"] = true,
		["VACUUM"] = true, ["CREW RANKS"] = true,
		["FUTURE GARAGE"] = true, ["FUTURE SHOWROOM"] = true,
		["FUTURE TRAINING LOT"] = true, ["LEADERBOARD PLAZA"] = true,
		["COMPANY PARK"] = true, ["TRUCK YARD"] = true, ["VACUUM MULCHER"] = true,
		["JOBS ->"] = true,
	})
	cullOutside(world, RECT)
	thin(world, { TexSpeckle = true, GrassTuft = true, Bush = true,
		Flower = true, HedgeBlob = true }, 3)
	thinModels(world, { Tree = 3, Streetlight = 2 })
	clearCorridor(world, 0, 58, 0, 8, 5) -- spawn -> shop only (no board)
	clampNpcs(npcs, RECT)
	compactVehicles(R5.list, RECT)
	clampSlabs(world, RECT)
	finishHub(RECT, Color3.fromRGB(96, 184, 84), Color3.fromRGB(218, 118, 40),
		Color3.fromRGB(240, 228, 200),
		{ { 0, 58, 0, 10 } }) -- spawn -> shop path only
	report("leaf", RECT)
end)()

----------------------------------------------------------------------
-- Crew B hero model: leaf-vacuum trailer + bag stack
-- Decorative only (no seat/prompt/collide/query/shadow), off the
-- spawn corridor, vibrant, unique TexKind panel. Vehicles stay
-- parked props (Bobby Jan 1).
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("LeafVacTrailer", ws, CFrame.new(-28, 0, 68)) then return end -- hero replaces part-built trailer
	local m = Instance.new("Model"); m.Name = "CrewBVacTrailer"; m.Parent = ws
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

	local cx, cz = -28, 68
	-- autumn panel backdrop (unique texture)
	B("CrewBAutumnPanel", 13, 6.5, 0.5, cx, 4.4, cz + 5.2, 240, 170, 84, Enum.Material.WoodPlanks, 0, 0, nil, "autumn")
	B("CrewBAutumnFrame", 13.6, 0.55, 0.7, cx, 7.9, cz + 5.2, 122, 62, 28, Enum.Material.Wood)
	for _, dx in ipairs({ -6.2, 6.2 }) do
		B("CrewBAutumnPost", 0.6, 8.2, 0.6, cx + dx, 4.1, cz + 5.2, 122, 62, 28, Enum.Material.Wood)
	end
	-- vacuum trailer body (parked prop: no seat, no prompt, no drive)
	B("CrewBVacBody", 7.6, 4.2, 4.6, cx - 1, 3.6, cz, 255, 140, 40, Enum.Material.SmoothPlastic)
	B("CrewBVacRoof", 8.1, 0.5, 5.1, cx - 1, 5.95, cz, 196, 84, 28, Enum.Material.SmoothPlastic)
	B("CrewBVacStripe", 7.7, 0.8, 4.7, cx - 1, 2.2, cz, 255, 214, 80, Enum.Material.SmoothPlastic)
	B("CrewBVacWindow", 3.2, 1.7, 0.24, cx - 2.4, 4.5, cz - 2.36, 168, 224, 248, Enum.Material.Glass)
	B("CrewBVacVent", 2.6, 2.2, 0.24, cx + 1.4, 4.2, cz - 2.36, 64, 72, 84, Enum.Material.Metal)
	for i = 0, 4 do B("CrewBVacVentSlat", 2.4, 0.22, 0.3, cx + 1.4, 3.5 + i * 0.42, cz - 2.4, 150, 162, 178, Enum.Material.Metal) end
	for _, dz in ipairs({ -2.55, 2.55 }) do
		B("CrewBVacWheel", 0.6, 2.7, 2.7, cx - 1.6, 1.35, cz + dz, 36, 40, 48, Enum.Material.Rubber, 0, 0, Enum.PartType.Cylinder)
		B("CrewBVacHub", 0.75, 1.0, 1.0, cx - 1.6, 1.35, cz + dz, 255, 214, 80, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	end
	B("CrewBVacHitch", 3.6, 0.35, 0.35, cx + 4.4, 1.5, cz, 64, 72, 84, Enum.Material.Metal, 0, 8)
	-- intake hose arcing to a ground nozzle + leaf stream
	for i = 0, 6 do
		local t = i / 6
		B("CrewBVacHose", 1.15, 1.15, 1.15, cx - 5.2 - t * 3.4, 5.2 - t * t * 3.6, cz - 1 + t * 1.6,
			52, 58, 68, Enum.Material.Rubber, 0, 0, Enum.PartType.Ball)
	end
	B("CrewBVacNozzle", 2.2, 1.1, 1.7, cx - 9.4, 0.85, cz + 0.9, 255, 92, 60, Enum.Material.SmoothPlastic, 18, 0)
	local leafCols = { { 255, 140, 40 }, { 255, 199, 44 }, { 214, 72, 40 }, { 255, 122, 160 } }
	for i = 0, 9 do
		local c = leafCols[i % 4 + 1]
		B("CrewBLeafStream", 0.75, 0.22, 0.55, cx - 8.6 + (i % 3) * 0.7, 1.5 + i * 0.38, cz + 0.6 - (i % 2) * 0.5,
			c[1], c[2], c[3], Enum.Material.SmoothPlastic, i * 37, 24)
	end
	-- filled leaf bags stacked beside the trailer
	for i, off in ipairs({ { 5.6, 2.8 }, { 7.3, 2.6 }, { 6.4, 2.7 }, { 6.4, 0.9 } }) do
		local y = i == 3 and 3.1 or 1.35
		B("CrewBLeafBag", 1.9, 2.5, 1.9, cx + off[1], y, cz + off[2] - 1.6,
			58, 52, 48, Enum.Material.Fabric, i * 24, 0, Enum.PartType.Ball)
		B("CrewBLeafBagTie", 0.55, 0.7, 0.55, cx + off[1], y + 1.45, cz + off[2] - 1.6,
			255, 199, 44, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	end

end)()

----------------------------------------------------------------------
-- Crew C model: mulch tumbler + rake rack (SE flank, mirroring the
-- vacuum trailer; spawn->shop lane at x=0 stays clear). Decorative
-- only: no seat/prompt/collide/query/shadow. Hero MulchTumbler
-- replaces it when present.
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	if CONFIG.tryHeroClone("MulchTumbler", ws, CFrame.new(28, 0, 68)) then return end
	local m = Instance.new("Model"); m.Name = "CrewCMulchTumbler"; m.Parent = ws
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
	local cx, cz = 28, 68
	-- autumn-textured back board the tumbler reads against
	B("CrewCMulchPanel", 12, 5.6, 0.5, cx, 3.9, cz + 4.6, 232, 150, 72, Enum.Material.WoodPlanks, 0, 0, nil, "autumn")
	B("CrewCMulchPanelFrame", 12.6, 0.5, 0.7, cx, 6.9, cz + 4.6, 110, 58, 26, Enum.Material.Wood)
	-- A-frame legs + axle
	for _, dx in ipairs({ -3.4, 3.4 }) do
		B("CrewCMulchLegF", 0.55, 5.4, 0.55, cx + dx, 2.5, cz - 1.5, 64, 120, 66, Enum.Material.Metal, 0, dx < 0 and 10 or -10)
		B("CrewCMulchLegB", 0.55, 5.4, 0.55, cx + dx, 2.5, cz + 1.5, 64, 120, 66, Enum.Material.Metal, 0, dx < 0 and 10 or -10)
		B("CrewCMulchFoot", 1.6, 0.35, 4.2, cx + dx, 0.2, cz, 52, 96, 54, Enum.Material.Metal)
	end
	B("CrewCMulchAxle", 8.6, 0.45, 0.45, cx, 4.6, cz, 90, 96, 104, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	-- drum: ribbed barrel, end caps, hatch, leaf portholes
	B("CrewCMulchDrum", 6.4, 4.4, 4.4, cx, 4.6, cz, 46, 140, 76, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	for _, dx in ipairs({ -2.6, -0.9, 0.9, 2.6 }) do
		B("CrewCMulchRib", 0.42, 4.65, 4.65, cx + dx, 4.6, cz, 255, 170, 52, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	end
	for _, dx in ipairs({ -3.3, 3.3 }) do
		B("CrewCMulchCap", 0.35, 3.4, 3.4, cx + dx, 4.6, cz, 36, 104, 58, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	end
	B("CrewCMulchHatch", 2.6, 0.35, 2.2, cx - 0.6, 6.85, cz - 0.7, 255, 199, 64, Enum.Material.Metal, 0, -18)
	B("CrewCMulchHatchHandle", 1.1, 0.28, 0.28, cx - 0.6, 7.25, cz - 1.15, 52, 58, 68, Enum.Material.Metal)
	for i, off in ipairs({ { -1.8, 5.6 }, { 0.4, 3.7 }, { 1.9, 5.4 } }) do
		B("CrewCMulchLeafWindow", 1.05, 0.75, 0.24, cx + off[1], off[2], cz - 2.22,
			({ 255, 140, 40 })[1], 150 + i * 18, 44, Enum.Material.Neon, i * 30, 0)
	end
	-- crank wheel with spokes + handle (animation-ready separate parts)
	B("CrewCMulchCrankRim", 0.32, 3.1, 3.1, cx + 4.35, 4.6, cz, 214, 72, 40, Enum.Material.Metal, 0, 90, Enum.PartType.Cylinder)
	for i = 0, 2 do
		B("CrewCMulchCrankSpoke", 0.24, 2.9, 0.24, cx + 4.35, 4.6, cz, 240, 226, 200, Enum.Material.Metal, 0, i * 60)
	end
	B("CrewCMulchCrankGrip", 1.15, 0.42, 0.42, cx + 4.9, 6.0, cz, 122, 72, 36, Enum.Material.Wood, 0, 90, Enum.PartType.Cylinder)
	-- chute spilling finished mulch into a heap + filled bags
	B("CrewCMulchChute", 2.4, 0.3, 3.6, cx - 4.6, 2.6, cz - 1.2, 150, 162, 178, Enum.Material.Metal, 24, 0)
	for i, off in ipairs({ { -6.2, -2.6, 2.6 }, { -5.4, -3.4, 1.9 }, { -6.9, -3.2, 1.7 } }) do
		B("CrewCMulchHeap", off[3], off[3] * 0.55, off[3], cx + off[1], 0.55, cz + off[2],
			96 + i * 14, 64 + i * 8, 36, Enum.Material.Ground, i * 37, 0, Enum.PartType.Ball)
	end
	for i, off in ipairs({ { 5.4, 2.9 }, { 6.9, 2.7 }, { 6.1, 1.2 } }) do
		B("CrewCMulchBag", 1.7, 2.3, 1.7, cx + off[1], i == 3 and 2.9 or 1.2, cz + off[2],
			62, 132, 70, Enum.Material.Fabric, i * 28, 0, Enum.PartType.Ball)
		B("CrewCMulchBagTie", 0.5, 0.65, 0.5, cx + off[1], (i == 3 and 2.9 or 1.2) + 1.35, cz + off[2],
			255, 214, 80, Enum.Material.SmoothPlastic, 0, 0, Enum.PartType.Ball)
	end
	-- rake rack: two rails, three leaning rakes with tine heads
	B("CrewCRakeRail", 5.6, 0.35, 0.35, cx - 1.5, 3.1, cz + 3.6, 122, 72, 36, Enum.Material.Wood)
	for i = 0, 2 do
		local rx = cx - 3.4 + i * 1.9
		B("CrewCRakeHandle", 0.24, 5.6, 0.24, rx, 2.7, cz + 3.15, 196, 140, 84, Enum.Material.Wood, 0, 8)
		B("CrewCRakeHead", 1.7, 0.3, 0.3, rx - 0.38, 5.45, cz + 3.15, 240, 150, 52, Enum.Material.Metal)
		for t = -2, 2 do
			B("CrewCRakeTine", 0.13, 0.75, 0.13, rx - 0.38 + t * 0.36, 5.05, cz + 3.15, 240, 150, 52, Enum.Material.Metal)
		end
	end
end)()
