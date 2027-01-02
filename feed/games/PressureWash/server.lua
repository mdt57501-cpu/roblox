--!nonstrict
--[[
	Pressure Wash Simulator v9 -- SERVER (single Script, ServerScriptService)
	v6: HUB + PRIVATE JOB SITES (Bobby: "it doesnt need to be a town. i
	think it might be better to just send people to their own job sites";
	hub err LARGE: "dont make the hub too small... better too big then
	too small"). One generous company-yard hub (~520x420 at the origin:
	shop, plaza, truck yard, reserved future lots, park,
	fountain plaza, wide streets) and NO town/job properties in it.
	Taking a job builds that property ON DEMAND as a private site in a
	slot thousands of studs away (16 base slots, auto-expanding to 32;
	fog hides every other site), teleports only the owner there, and
	tears the whole site down on finish/leave/quit. Two players on the
	same job get two independent sites/dirt. All v5 systems stay: 7
	whole-property BIG PROJECTS + 6 QUICK JOBS (either tier removable
	via CONFIG.EnabledTiers), save/resume (same DataStore,
	SaveSurfaceVersion = 2 -- template surfaces are unchanged and dirt
	specs are generated with the identical seeded RNG sequence, so
	patch order/count are identical; instances only TRANSLATE them),
	shop, spray, gates, movables, scaffolds, spigots, homeowner bonus.
	Work trucks: PARKED DECORATION ONLY (Bobby, Jan 1 2027 -- every
	vehicle in every game is decorative, never driveable/rideable).
	Solid glossy glass, no seats, no cab prompt; the stationary refill
	point beside each truck is the only interaction. The round-4 drive
	system below is HARD-DISABLED at registration/entry/input (dead
	code kept only to avoid a risky excision): no call site, config
	flip, or DriveInput remote can create a seat/prompt/driver. No
	external asset IDs: parts, materials, SurfaceGuis only.

	Remote contract (ReplicatedStorage/Remotes):
	  SprayAim(hitPos: Vector3, spraying: boolean)   client -> server (~10/sec)
	  BuyUpgrade(id: string)                          client -> server
	  TakeJob(jobId: string) / FinishJob()            client -> server
	  LeaveJob()  abandon/return to hub, progress saved   client -> server
	  SetNozzle(id: string) / ToggleFoam()            client -> server
	  DriveInput(...)  legacy remote, kept for old-client compat;
	                             server handler is a hard no-op (parked
	                             decoration only, Jan 1 2027)
	  RequestState()  client self-heal: init me if needed + resend state
  StateUpdate(table)                              server -> client
	    v5 fields plus location="hub"|"site",
	    site={slot=number,jobId=string}|nil, hubPos={x,z};
	    job.pos = site sign world pos on site; jobs[].savedPct on the saved row;
	    shopPos = hub shop; truck = parked truck {x,z,driving=false,
	                             speed=0} (refill marker pos only)
	  SetSettings({volume,muted,particles,shake})     client -> server (round 3, persisted)
	  Toast(string)                                   server -> client
	  SprayFX(player, hitPos, nozzleId)               server -> all clients
	  CO-OP (round 4, CONFIG.Coop.Enabled=false default; see COOP-DESIGN.md):
	  CoopInvite(targetName?) / CoopRespond(accept)   client -> server
	  DirtStrokeBatch{table}                          server -> site members
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	SprayMinInterval = 0.09,                  -- rate limit (client sends ~10/sec)
	SprayTickDamage = 9,                      -- base HP per accepted tick, fan, pressure 0
	FoamDuration = 20, FoamDamageMult = 2,
	ShopPos = Vector3.new(0, 4, -24), ShopBuyRadius = 90, -- spawn (0,58) is 82 from shop (0,-24): starter Longer Hose buyable at spawn (<60s first buy); job sites are far beyond 90, mid-job buys still blocked
	JobResetCooldown = 45,                    -- legacy field; private sites re-dirty by rebuilding fresh
	-- TIER REMOVAL (v4.1): flip a flag to false and that whole tier is
	-- gone -- its jobs are never built from JOB_DEFS (no dirt, no signs,
	-- not in StateUpdate), and quick-tier set-piece geometry (the marked
	-- QUICK-JOB SET PIECES section) never builds. Nothing else branches
	-- on tier except per-job finish/bonus thresholds and sign label/color.
	-- Saved progress for a disabled tier's job is discarded on load
	-- (validateSavedJob finds no such job); re-enabling restores the tier
	-- exactly, big-job saves untouched either way. (Disabling BIG instead
	-- shifts quick dirt seeds, since seeding is by job order; a saved
	-- quick job then fails the dirtTotal check and is discarded safely.)
	-- Deleting the defs (and
	-- the set-piece section) also works if removal becomes permanent.
	EnabledTiers = { big = true, quick = true },
	-- WAVE4 perf guard: at most this many BIG private sites built at
	-- once (streaming stays OFF -- far sites must load on teleport --
	-- so part count is bounded here instead). Beyond the cap a BIG
	-- take joins a queue and gets a clear toast; QUICK jobs are
	-- never blocked by it. 16 big x ~2.1k parts + hub ~5.2k = ~39k
	-- parts worst case. Server scripts may override live via
	-- Workspace:SetAttribute("MaxConcurrentBigSites", n).
	MaxConcurrentBigSites = 16,
	MaxPointLightsPerScene = 12, -- per hub/site root, see pointLight()
	FinishMinPct = 70,                        -- DEFAULT finish % (big jobs; per-job finishPct overrides)
	BonusAtPct = 45,                          -- DEFAULT bonus-request % (big jobs; per-job bonusAtPct overrides)
	BonusExtrasPct = 80,                      -- Extras zone % needed for the bonus
	BonusPayMult = 1.15,                      -- +15% pay when the bonus is met
	-- THRESHOLD LABELS (proof round 4, checklist gap 9): ONE
	-- "clean enough" number per job = its finishPct (QUICK 80,
	-- BIG 70). Every other % is a different, named thing and is
	-- labelled as such in payload + toasts, never bare: a zone
	-- CHECKS OFF at ZoneDonePct, the tip tiers pay at TipPct1/2,
	-- the bonus needs the EXTRAS zone at BonusExtrasPct, and the
	-- spotless daily contract wants ContractSpotlessPct overall.
	-- Values unchanged from the old magic numbers (no economy move).
	ZoneDonePct = 95,
	TipPct1 = 85, TipMult1 = 1.10,
	TipPct2 = 95, TipMult2 = 1.25,
	ContractSpotlessPct = 95,
	-- Career rank ladder (rank points). achievementsFor's
	-- "Career ranks" collection and careerFor's CAREER rank both
	-- read THIS list, so they can never disagree again.
	RankPointsLadder = { 0, 3, 8, 15, 25, 40, 75, 120 },
	AutosaveInterval = 120,
	DataStoreName = "PressureWashV4_v1",
	-- Save/resume: cleaned patch indices are only valid for this surface
	-- layout. Bump when job surfaces change; stale saves are discarded.
	SaveSurfaceVersion = 5, -- pw-fix4: fence dirt segmented to rails/pickets + quick-site spread; v4 saved indices invalid, discarded safely
	ProgressSaveMinInterval = 8, -- throttle DataStore writes from spray triggers
	SaveMinInterval = 6, -- min seconds between DataStore writes per player (saveData coalesces; leave/BindToClose flush at once)
	-- ROUND 4 CO-OP (optional, OFF by default: solo behaviour is
	-- byte-for-byte the old path -- immediate DirtStroke to the owner,
	-- no log, no batching, no members). Flip Enabled (or set Workspace
	-- attribute CoopEnabled=true in Studio/a server script) to allow
	-- a second player onto the SAME private site: shared authoritative
	-- dirt, batched+quantized stroke sync to every member's mask,
	-- checkpoint-snapshot + bounded stroke-log late-join catch-up.
	-- PaySplit: "equal" (default) or "contribution" (cells killed).
	-- Full design + queued Bobby decisions: COOP-DESIGN.md.
	Coop = {
		Enabled = false,
		MaxMembers = 2,          -- owner + 1 partner (perf guardrail)
		PaySplit = "equal",
		StrokeBatchInterval = 0.12, -- sec; <=~8 batch remotes/sec/member
		StrokeBatchMax = 24,        -- strokes per batch remote
		StrokeLogMax = 600,         -- then checkpoint-compact (see below)
		SnapshotDamagedMax = 2000,  -- damaged-cell entries per checkpoint
		InviteExpireSeconds = 60,
		InviteCooldown = 3,         -- sec between invites per inviter
		DeclineCooldown = 30,       -- round 7: after a decline, that inviter waits
		RosterMax = 12,             -- round 7: invite-picker rows sent to owner
	},
	-- Vehicles are parked decoration ONLY (Bobby, Jan 1 2027). This is
	-- NOT a feature toggle: truck.register/enter/input hard-return
	-- regardless of these values or any driveOpts a call site passes.
	Vehicle = { PassengerSeat = false, AutoReturnSeconds = 0 },
	Prestige = { Enabled = false, MinLevel = 12, PayMultPer = 0.05, MaxMult = 1.5 },
	-- ROUND 7 first season: "Spring Wash" (blossom garlands/tulips/
	-- lanterns, fresh-green lighting tint). OFF default; Workspace
	-- attribute SeasonalEnabled overrides live (runtime toggle, decor
	-- folder built/destroyed whole, lighting restored exactly).
	Seasons = { Enabled = false, Variant = "spring", Name = "Spring Wash", PartBudget = 300 },
	-- ROUND 8 second season "Summer Splash" + day/night + weather.
	-- All OFF by default; Workspace attributes Seasonal2Enabled /
	-- DayNightEnabled / WeatherEnabled (+ DayNightClock override)
	-- toggle live. Decor/weather/day-night are visual only: no
	-- gameplay, pay, dirt or economy effect, ever.
	Seasons2 = { Enabled = false, Variant = "summer", Name = "Summer Splash", PartBudget = 300 },
	DayNight = { Enabled = false, CycleSeconds = 720, StartClock = 15.9 },
	Weather = { Enabled = false, Kind = "drizzle", Name = "Light drizzle / mist" },
	WeeklyContract = { Goal = 5, Reward = 900 },
}

-- Tip multiplier for an overall clean % (single source: sendState
-- estimate and finishJob pay both call this, so they cannot drift).
function CONFIG.tipMultFor(pct)
	pct = tonumber(pct) or 0
	if pct >= CONFIG.TipPct2 then return CONFIG.TipMult2 end
	if pct >= CONFIG.TipPct1 then return CONFIG.TipMult1 end
	return 1.0
end

-- Labelled threshold bundle for StateUpdate (nested inside job /
-- jobs[], which the client replaces wholesale, so no client merge
-- change is needed for these to arrive).
function CONFIG.thresholdsFor(finishPct, bonusAtPct)
	return {
		cleanEnoughPct = finishPct, -- THE finish number for this job
		bonusAskPct = bonusAtPct, -- overall % where the bonus is asked
		bonusExtrasPct = CONFIG.BonusExtrasPct,
		bonusPayMult = CONFIG.BonusPayMult,
		zoneDonePct = CONFIG.ZoneDonePct,
		tip1Pct = CONFIG.TipPct1, tip1Mult = CONFIG.TipMult1,
		tip2Pct = CONFIG.TipPct2, tip2Mult = CONFIG.TipMult2,
		contractSpotlessPct = CONFIG.ContractSpotlessPct,
	}
end

-- Bonus request text with its numbers labelled against the
-- clean-enough finish, so "80%" can never be read as the finish
-- line. Numbers come from CONFIG, not the per-job template text.
function CONFIG.bonusTextFor(job)
	local base = (job and job.bonusText) or "Customer bonus available!"
	return string.format("%s [Bonus = Extras zone %d%%+ for +%d%% pay. Clean-enough finish: %d%%.]",
		base, CONFIG.BonusExtrasPct,
		math.floor((CONFIG.BonusPayMult - 1) * 100 + 0.5),
		(job and job.finishPct) or CONFIG.FinishMinPct)
end

-- Nozzles: radius (studs), damage mult, per-dirt-type effectiveness.
-- Gear/geometry balance (QA duration sim, calibrated to Bobby's v3 play):
-- the old fan (radius 3.6) + old pressure/nozzle mults made a house ~22 min
-- at starter gear and ~5.7 min upgraded (4.7x spray speedup) against
-- targets of 30-40 / 15-20. The starter fan is now a focused 2.8-radius
-- spray (area rate ~0.60x of the 3.6 fan, more aiming), and pressure /
-- nozzle damage are compressed so full upgraded gear (surface+turbo+jet+
-- foam+pressure3) is ~2.3x starter spray speed, not 4.7x. Dirt HP is
-- unchanged -- no spongy dirt. Surface cleaner keeps the huge flat swath
-- (radius 3.8, walls weak via the spray wall penalty); jet keeps its
-- pinpoint oil/rust effectiveness; foam stays 2x for 20s. NOTE for the
-- QA sim: its starter RATE was calibrated at fan radius 3.6, so it must
-- scale RATE by (fanRadius/3.6)^2 (and gear factors are absolute vs that
-- calibration) or it will keep reporting the old ~22/~5.7 numbers.
local NOZZLES = {
	fan     = { radius = 1.7, dmg = 1.0, eff = { mud = 1.0, algae = 1.6, oil = 0.45, rust = 0.65 } }, -- v7 stripe width ~3.4
	jet     = { radius = 0.65, dmg = 1.75, eff = { mud = 1.2, algae = 0.7, oil = 1.7, rust = 1.3 } }, -- pinpoint line
	turbo   = { radius = 1.15, dmg = 1.35, eff = { mud = 1.25, algae = 1.1, oil = 1.45, rust = 1.35 } },
	surface = { radius = 2.6, dmg = 0.72, eff = { mud = 1.3, algae = 1.25, oil = 0.85, rust = 0.75 } }, -- wide clean swath -- flat surfaces full, walls weak
}
-- XP per patch is fractional (a full house is now ~1,100 patches): patch XP
-- halved in the retune so a whole first job still lands ~2 levels and level
-- gates track job order. Dirt HP is UNCHANGED -- longer jobs come from more
-- surface, never spongier dirt.
-- v7 FINE DIRT CELLS: ~0.95-stud pitch cells (was 1.95 patches 1.5-2.35
-- wide). Spray damage falls off with distance from stream center, so a
-- sweep leaves a clean LINE with dirty edges; pointing at one spot only
-- cleans a small circle. HP is per-cell (dwell ~2-4 ticks center-stream
-- for mud/algae at starter fan; oil/rust want jet/turbo/foam).
local DIRT_TYPES = {
	-- grime tones: grey-brown mud, grey-green algae film (darker +
	-- less transparent so it reads as growth ON a surface, not a
	-- translucent green sheet), muted rust. HP/XP unchanged.
	mud   = { hp = 15, xp = 0.02, color = Color3.fromRGB(86, 66, 46), mat = Enum.Material.Ground, transp = 0.08, refl = 0 },
	algae = { hp = 19, xp = 0.02, color = Color3.fromRGB(56, 78, 48), mat = Enum.Material.Grass, transp = 0.22, refl = 0 },
	oil   = { hp = 36, xp = 0.03, color = Color3.fromRGB(24, 22, 24), mat = Enum.Material.SmoothPlastic, transp = 0.05, refl = 0.45 },
	rust  = { hp = 46, xp = 0.035, color = Color3.fromRGB(140, 78, 48), mat = Enum.Material.Slate, transp = 0.12, refl = 0.05 },
}
-- Tiered upgrades: index = tier reached (1..n). Tier 0 = starter gear.
-- Retune prices scale with the doubled house pay (1400..9000). Starting
-- coins are 0 and there is no partial pay, so nothing (jet included) is
-- buyable before the first job finishes; Maple House pay (~1400 at 100%,
-- ~1260 at 90%+tip) then covers pressure1+tank1 (650) with room for hose1
-- or the jet -- a real choice, not the whole shop.
-- Pressure tiers are deliberately modest (+12%ish each): with the old
-- 1.5/2.2/3.2/4.6 ladder, pressure alone blew the upgraded-duration
-- target. Progression feel now comes from nozzle width/specialization
-- and foam as much as raw PSI. (Prices unchanged -- see SERVER-NOTES.)
local PRESSURE_MULT = { [0] = 1.0, 1.12, 1.24, 1.36, 1.52 }
local PRESSURE_PRICE = { 350, 1100, 2600, 5500 }
local TANK_MAX = { [0] = 100, 160, 240, 360, 520 }
local TANK_PRICE = { 300, 900, 2200, 4800 }
local HOSE_RANGE = { [0] = 28, 38, 50, 65 }
local HOSE_PRICE = { 250, 700, 1600 } -- WAVE3: hose is QoL-only (no $/min payback); repriced off the dead zone
local ONE_TIME_PRICE = { nozzle_jet = 450, nozzle_turbo = 2200, nozzle_surface = 3600, foam = 2800 }
-- WAVE3 late-game sink: repeatable Crew Fund, price x1.6/level forever.
-- Whole gear shop totals ~29.4k; one late big cycle pays ~22k, so without
-- a sink money dies right after max gear. Fund is cosmetic/prestige only.
local function fundPrice(level) return math.min(1000000000, math.floor(4000 * (1.6 ^ math.min(level or 0, 40)) / 50 + 0.5) * 50) end
-- Drain: starter tank = ~67s of continuous spray (0.22 -> 0.17 when
-- houses doubled, -> 0.15 with the focused fan: at the slower starter
-- pace a 34-38 min house needs ~16-18 refill trips, inside the 12-18
-- budget; every lot has a toggleable spigot + hydrants nearby, so trips
-- are short). Foam drains at half rate.
local TANK_DRAIN_PER_TICK = 0.09 -- CODE+PLAYABILITY Jan2: ~111s continuous (was 0.12/~83s); sim documented in SPECIALIST-CODE.md, refill chore after hook not before
local FOAM_DRAIN_PER_TICK = 0.075

local function xpForNext(level) return 45 + (level - 1) * 28 end

---------------------------------------------------------------- SERVICES / REMOTES
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

-- DEEP5 streaming guard parity: serialized false in .rbxlx, but paste
-- scripts into a place with streaming ON would teleport players into
-- unloaded private sites. Attempt runtime off + warn loudly.
pcall(function() Workspace.StreamingEnabled = false end)
-- pcall the read too: nothing before Remotes/early-join-queue below may
-- error, or the client sits on "Waiting for server..." forever.
CONFIG._streamingOn = false -- on CONFIG: main chunk is at the 200-local cap
pcall(function() CONFIG._streamingOn = Workspace.StreamingEnabled end)
if CONFIG._streamingOn then warn("[spawn-fix] StreamingEnabled is ON - hub/site parts may not replicate; turn it OFF in Workspace properties") end

-- DUPLICATE-SCRIPT FIX (Bobby Studio: jobs still never load after the
-- join-race fix; headless single-copy harness passes). Suspect: the
-- .rbxlx place's untagged Pressure-Wash-Simulator-v9Server/Client AND
-- the plugin's tagged Muse_PressureWash_Server/Client both run. Each
-- server copy used to create its OWN ReplicatedStorage/Remotes folder;
-- the client bound whichever folder WaitForChild returned first
-- (possibly the old copy's, whose handlers/state are stale or error),
-- while the new copy's StateUpdate went to the other folder. Fixes:
-- (a) singleton guard: a second copy of THIS script returns at once;
-- (b) this copy's Remotes folder is canonical (MusePWRemotes
-- attribute, which replicates so the client can prefer it) and every
-- other Remotes folder is destroyed, at startup and if a duplicate
-- server creates one later -- whichever copy runs second, the newest
-- complete folder wins and the client rebinds to it. An OLD copy
-- (no guard) running first or second therefore cannot strand the
-- client: its folder is destroyed and its remotes die with it.
-- (Stashed on CONFIG: main chunk is at Luau's 200-local limit.)
-- Guard state: _G (shared across server scripts in Roblox; pcall --
-- readonly in some Luau contexts) plus a ReplicatedStorage attribute
-- (plugin install clears it, so a saved place can never carry a
-- stale guard into Play; runtime sets live only in the Play copy).
CONFIG._pwAlreadyRunning = false
pcall(function() CONFIG._pwAlreadyRunning = _G.__MusePWServerRunning == true end)
if not CONFIG._pwAlreadyRunning then
	pcall(function()
		CONFIG._pwAlreadyRunning =
			ReplicatedStorage:GetAttribute("MusePWServerRunning") == true
	end)
end
if CONFIG._pwAlreadyRunning then
	warn("[Muse PW] duplicate Pressure Wash server script ignored (singleton guard); "
		.. "delete the extra copy in ServerScriptService")
	print("[Muse PW] duplicate server ignored")
	return
end
pcall(function() _G.__MusePWServerRunning = true end)
pcall(function() ReplicatedStorage:SetAttribute("MusePWServerRunning", true) end)
CONFIG._pwRemotes = nil -- canonical folder, set below
CONFIG._pwDestroyDupRemotes = function(keep)
	local destroyed = 0
	for _, child in ipairs(ReplicatedStorage:GetChildren()) do
		if child ~= keep and child.Name == "Remotes" then
			warn("[Muse PW] destroying duplicate Remotes folder (duplicate game script?)")
			pcall(function() child:Destroy() end)
			destroyed += 1
		end
	end
	return destroyed
end
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
pcall(function() remotes:SetAttribute("MusePWRemotes", true) end)
remotes.Parent = ReplicatedStorage
CONFIG._pwRemotes = remotes
local R = {}
for _, name in ipairs({ "SprayAim", "BuyUpgrade", "TakeJob", "FinishJob", "SetNozzle", "ToggleFoam", "DriveInput", "LeaveJob", "StateUpdate", "Toast", "SprayFX", "DirtInit", "DirtStroke", "DirtClear", "OpenPanel", "SetSettings", "CoopInvite", "CoopRespond", "CoopLeave", "DirtStrokeBatch", "Prestige", "WorkerAction", "RequestState" }) do
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = remotes
	R[name] = ev
end
-- Destroy pre-existing duplicate folders only AFTER ours is complete,
-- so a client rebind always has a complete folder to land on. Then
-- watch for a duplicate server creating another one later; only
-- PW-looking folders (SprayAim) are destroyed by the watcher, so a
-- different game's Remotes is never nuked by a stray PW copy.
CONFIG._pwDupRemotesDestroyed = CONFIG._pwDestroyDupRemotes(remotes)
print("[Muse PW] version 2027-01-02-pw-fix6-big-hub")
print("[Muse PW] remotes ready dupDestroyed=" .. CONFIG._pwDupRemotesDestroyed)
ReplicatedStorage.ChildAdded:Connect(function(child)
	if child ~= remotes and child.Name == "Remotes" then
		task.defer(function()
			if child.Parent == ReplicatedStorage
				and child:FindFirstChild("SprayAim") then
				warn("[Muse PW] destroying late duplicate Remotes folder")
				pcall(function() child:Destroy() end)
				print("[Muse PW] remotes late-duplicate destroyed")
			end
		end)
	end
end)

-- JOIN-RACE FIX (Bobby Play 2026-12-31: JOBS "Waiting for server..."
-- forever). The real initPlayer is defined in JOIN/LEAVE ~10k lines
-- down, AFTER the long hub build. In Studio the player can already be
-- in Players before this chunk reaches that connect -- PlayerAdded
-- then never fires for them, playerData is never created, sendState()
-- returns early forever, and the 5s broadcast cannot help. So connect
-- PlayerAdded HERE, the moment Remotes exist: anyone who joins during
-- the build is queued and initialised when initPlayer is defined;
-- after that this same connection routes straight to it. Belt and
-- braces in JOIN/LEAVE: a GetPlayers() catch-up loop, a broadcast
-- self-heal, and the client's RequestState remote. (Stashed on CONFIG:
-- main chunk is at Luau's 200-local limit.)
CONFIG._earlyJoins = {}
CONFIG._initPlayer = nil -- assigned in JOIN/LEAVE
CONFIG._initing = {} -- player -> true while initPlayer is in flight
CONFIG._requestStateAt = {} -- player -> os.clock() of last RequestState
Players.PlayerAdded:Connect(function(player)
	if CONFIG._initPlayer then
		CONFIG._initPlayer(player)
	else
		table.insert(CONFIG._earlyJoins, player)
	end
end)
Players.PlayerRemoving:Connect(function(player)
	-- left before init was defined: drop them from the queue so the
	-- catch-up never initialises a gone player. (The real removing
	-- handler in JOIN/LEAVE does save/teardown; both connections run.)
	for i = #CONFIG._earlyJoins, 1, -1 do
		if CONFIG._earlyJoins[i] == player then table.remove(CONFIG._earlyJoins, i) end
	end
	CONFIG._requestStateAt[player] = nil
	if CONFIG._stateLogged then CONFIG._stateLogged[player] = nil end
end)

local worldRoot = Instance.new("Folder")
worldRoot.Name = "PressureWashWorld"
worldRoot.Parent = Workspace
-- Builders parent into `world`; site builds swap it to the site folder
-- (and restore it after), so every model(world,...) in the reused v5
-- builders lands inside the instance and dies with it on teardown.
local world = worldRoot
local HUB_SPAWN = Vector3.new(0, 3.2, 58)
local HUB_TRUCK_POS = Vector3.new(34, 0, -22) -- parked prop by the shop
local currentSiteOwner = nil -- player whose site is being built (prompt ownership)
local siteHomeowners = {}
local npcs = {} -- all NPC people (hub cast + site homeowners) -- per-instance homeowner NPC entries (pruned on teardown)
local activeInstances = {} -- instance job tables currently built
local spawnSiteHomeowner -- function(instance), assigned in NPC section
local leaveJobFn -- function(player), assigned in JOB FLOW (site sign prompt)

-- Forward declarations: interactable prompts are built with the world but
-- their handlers need player data / toasts, which are defined further down.
local playerData = {} -- Player -> data table (filled in PLAYER DATA section)
local toast -- function(player, msg), defined in PLAYER DATA section
local updatePatchVisual -- v8: no-op (dirt visual is client EditableImage masks)
local sendDirtInit -- function(player, job), defined in JOB FLOW section
local refillPoints = {} -- { pos, on, owner? }: hub points owner=nil; site points pruned on teardown
local broadcastState -- function(), defined in JOB FLOW
local sendState -- function(player), defined in JOB FLOW (round 7 sweep uses it early)
-- Parked-truck registry (round-4 drive system, HARD-DISABLED Jan 1
-- 2027): list/byPlayer/hub stay empty forever because register()
-- hard-returns nil; pos only mirrors the hub truck refill marker.
local truck = { pos = HUB_TRUCK_POS, driver = nil, list = {}, byPlayer = {}, hub = nil }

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
-- Dirt specs stay in template-local coords and are translated by the
-- same instance offset when the site's dirt parts are created.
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
	-- Declutter/texture pass: client procedural EditableImage texture
	-- (brick mortar / siding / wood / concrete cracks / shingles /
	-- metal / grass) applied as a decal on the named faces, distance-
	-- culled client-side. No parts, no asset IDs; part lines remain
	-- as the fallback if EditableImage APIs are off.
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
	if opts.mesh == "cone" or opts.mesh == "cylinder" then
		-- Enum.MeshType has NO Cone member (Head/Torso/Wedge/Sphere/
		-- Cylinder/FileMesh/Brick only) -- assigning it errored the
		-- whole site build (Bobby Output: quick_car_detail failed).
		-- "cone" callers (pine tiers, traffic cones, umbrellas,
		-- nozzle tips, trophy cups) get a Cylinder mesh: symmetric
		-- in every orientation the callers use, reads as the tapered
		-- tip/cone at gameplay scale. Unknown mesh strings are
		-- ignored, so this helper can never assign an invalid enum.
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Cylinder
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
	-- Round 2 perf: speckle was 1,304 of 6,103 hub parts. Half density
	-- keeps the near-field texture read; savings reinvested in spawn/
	-- arrival dressing the player actually looks at.
	count = math.max(4, math.floor(count * 0.16)) -- 2026-12-31: 0.30->0.20 funds modeled hub detail wave (flat speckle -> models)
	for _ = 1, count do
		local sx = r:NextNumber(sMin or 0.25, sMax or 0.8) * 1.45
		box(parent, cx + r:NextNumber(-w / 2, w / 2), y, cz + r:NextNumber(-d / 2, d / 2),
			sx, 0.05, sx * r:NextNumber(0.5, 1.4), colors[r:NextInteger(1, #colors)],
			material, r:NextNumber(0, 180), { name = "TexSpeckle", query = false })
	end
end
-- mow bands: SUBTLE broken tone patches, not perfect neon stripes
-- (Jan 1: full-length opaque bands read as a kid's drawing). Same
-- part count: each band is shortened/offset deterministically and
-- mostly transparent, so the lawn reads as mowed-with-variation.
local function mowStripes(parent, cx, cz, w, d, y, bandW)
	-- Crew A: no straight-edged bands at all -- each mow pass is 2-3
	-- overlapping rotated ellipse patches with soft alpha, tones
	-- alternating light/dark/dry, so tone breaks up organically
	local r = Random.new(math.floor(cx * 13 + cz * 7 + w))
	local tones = { Color3.fromRGB(96, 150, 72), Color3.fromRGB(60, 110, 54),
		Color3.fromRGB(112, 158, 78), Color3.fromRGB(132, 160, 86) } -- MAP r2 wider spread + dry tone
	local n = math.floor(w / bandW)
	for i = 0, n - 1 do
		local bx = cx - w / 2 + bandW * (i + 0.5)
		for seg = 1, 3 do
			local pw = bandW * r:NextNumber(1.15, 1.7)
			P(parent, Vector3.new(pw, 0.07, d * r:NextNumber(0.3, 0.46)),
				CFrame.new(bx + r:NextNumber(-2.5, 2.5), y + seg * 0.004,
					cz + (seg - 2) * d * 0.3 + r:NextNumber(-3, 3))
					* CFrame.Angles(0, r:NextNumber(-0.16, 0.16), 0),
				tones[(i + seg) % 4 + 1], Enum.Material.Grass,
				{ name = "MowPatch", shape = Enum.PartType.Ball, query = false,
					transp = r:NextNumber(0.3, 0.55) }) -- MAP r2 patches actually read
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

---------------------------------------------------------------- HERO MODELS
-- Optional generated mesh models in ServerStorage/MuseModels.
-- Base-name, version-agnostic lookup: caller may pass the bare base
-- or any _vN name; bare, _v1, _v2, _v3, _v4 (any _v<number>) all
-- match, highest version present wins. Absent/error -> nil and the
-- part-built fallback is left completely unchanged. pcall-guarded.
-- BLANK/GRAY VERDICT (Bobby Play 2027-01-01: gray blank humanoids in
-- the hub, white part-built-looking held gun). A generated model is
-- only used when it is provably textured or vividly part-coloured.
-- MeshParts with an empty TextureID and the default gray/white Color
-- (the classic untextured generation) FAIL, as do empty-MeshId
-- placeholders. Callers then build their detailed part-built
-- fallback (coloured NPC / teal-orange gun) -- a gray placeholder
-- figure is never shown. requireMesh (guns) also demands a real
-- MeshId, per Bobby's bar. Returns ok, reason.
function CONFIG.heroVerdict(root, requireMesh)
	local ok, res, reason = pcall(function()
		local parts, meshN, texN, vividN, opaqueN = 0, 0, 0, 0, 0
		local distinct = {}
		local function asset(v)
			return type(v) == "string" and v ~= "" and v ~= "rbxassetid://0"
				and not string.match(v, "id=0$")
		end
		local function visit(d)
			if d:IsA("BasePart") then
				parts += 1
				if (d.Transparency or 0) < 0.9 then opaqueN += 1 end
				local c = d.Color
				local mx = math.max(c.R, c.G, c.B)
				local mn = math.min(c.R, c.G, c.B)
				if mx - mn >= 0.18 and mx >= 0.15 then
					vividN += 1
					distinct[math.floor(c.R * 4) .. "," .. math.floor(c.G * 4)
						.. "," .. math.floor(c.B * 4)] = true
				end
				if d:IsA("MeshPart") then
					if asset(d.MeshId) then meshN += 1 end
					if asset(d.TextureID) then texN += 1 end
				end
			elseif d:IsA("SpecialMesh") then
				if asset(d.MeshId) then meshN += 1 end
				if asset(d.TextureId) then texN += 1 end
			elseif d:IsA("Decal") or d:IsA("Texture") then
				if asset(d.Texture) then texN += 1 end
			elseif d:IsA("SurfaceAppearance") then
				if asset(d.ColorMap) then texN += 1 end
			elseif d:IsA("Shirt") then
				if asset(d.ShirtTemplate) then texN += 1 end
			elseif d:IsA("Pants") then
				if asset(d.PantsTemplate) then texN += 1 end
			elseif d:IsA("ShirtGraphic") then
				if asset(d.Graphic) then texN += 1 end
			end
		end
		visit(root)
		for _, d in ipairs(root:GetDescendants()) do visit(d) end
		local distinctN = 0
		for _ in pairs(distinct) do distinctN += 1 end
		local stats = string.format("parts=%d mesh=%d tex=%d vivid=%d distinct=%d",
			parts, meshN, texN, vividN, distinctN)
		if parts == 0 or opaqueN == 0 then return false, "no visible parts (" .. stats .. ")" end
		if requireMesh and meshN == 0 then return false, "empty MeshId (" .. stats .. ")" end
		if texN > 0 then return true, "textured (" .. stats .. ")" end
		if vividN >= 3 and vividN / parts >= 0.35 and distinctN >= 3 then
			return true, "vivid part colours (" .. stats .. ")"
		end
		if parts <= 2 and vividN == parts and meshN > 0 then
			return true, "mesh-coloured (" .. stats .. ")"
		end
		return false, "blank/gray untextured (" .. stats .. ")"
	end)
	if ok then return res, reason end
	return false, "verdict error: " .. tostring(res)
end

CONFIG._heroVerdictCache = {} -- source name -> ok (print once per blank model, never orange warn)
function CONFIG.cloneHeroModel(name, requireMeshOverride) -- on CONFIG: 200-local cap
	local ok, clone = pcall(function()
		local folder = game:GetService("ServerStorage"):FindFirstChild("MuseModels")
		if not folder then return nil end
		local base = string.gsub(name, "_v%d+$", "")
		local candidates = {}
		for _, child in ipairs(folder:GetChildren()) do
			local ver = nil
			if child.Name == base then ver = 0
			elseif string.sub(child.Name, 1, #base + 2) == base .. "_v" then
				local digits = string.sub(child.Name, #base + 3)
				if string.match(digits, "^%d+$") then ver = tonumber(digits) end
			end
			if ver then table.insert(candidates, { child = child, ver = ver }) end
		end
		table.sort(candidates, function(a, b) return a.ver > b.ver end)
		local requireMesh = requireMeshOverride
			or string.find(base, "Gun", 1, true) ~= nil
			or string.find(base, "Wand", 1, true) ~= nil
		for _, cand in ipairs(candidates) do
			local src = cand.child
			if CONFIG._heroVerdictCache[src.Name] == false then
				-- known blank/gray: skip without re-cloning or re-printing
			else
				pcall(function() src.Archivable = true end)
				local c = src:Clone()
				local pass, why = CONFIG.heroVerdict(c, requireMesh)
				CONFIG._heroVerdictCache[src.Name] = pass
				if pass then return c end
				print("[Muse PW] hero model " .. src.Name .. " rejected: " .. tostring(why)
					.. " -- using detailed part-built fallback")
				pcall(function() c:Destroy() end)
				-- fall through: an older _vN may still be textured
			end
		end
		return nil
	end)
	if ok then return clone end
	return nil
end

-- PREVIEW QUARANTINE (Bobby Play 2027-01-01: floating roof/building
-- top-right + gray figures). Workspace/MuseGenerated (and any
-- Workspace/MuseModels copy) are Edit-mode previews: in Play they
-- render wherever the plugin parked them, floating included. On
-- server start move them to ServerStorage (invisible, preserved --
-- Bobby's canonical ServerStorage/MuseModels is never touched).
-- One exception: a hero gun that PASSES the textured/mesh verdict
-- is moved to ReplicatedStorage/MuseModels, where the client held-
-- gun code looks first; a blank/white gun is quarantined with the
-- rest, so the client falls back to the part-built gun. Blank guns
-- already sitting in ReplicatedStorage are quarantined the same
-- way. Edit mode is unaffected (this script only runs in Play).
function CONFIG.hideGeneratedPreviews()
	local ok, moved, keptGun, quarantined = pcall(function()
		local ServerStorage = game:GetService("ServerStorage")
		local hidden = ServerStorage:FindFirstChild("MuseGeneratedHidden")
		if not hidden then
			hidden = Instance.new("Folder")
			hidden.Name = "MuseGeneratedHidden"
			hidden.Parent = ServerStorage
		end
		local gunBases = { "Hero_PressureWasherGun", "Hero_PWGun",
			"MuseGenTest_PressureWasherGun" }
		local function isGun(childName)
			for _, base in ipairs(gunBases) do
				if childName == base
					or string.match(childName, "^" .. base .. "_v%d+$") then
					return true
				end
			end
			return false
		end
		local movedN, keptN, quarN = 0, 0, 0
		CONFIG._quarantineLogged = CONFIG._quarantineLogged or {}
		local function quarantine(child, why)
			child.Parent = hidden
			quarN += 1
			if not CONFIG._quarantineLogged[child.Name] then -- print once per model name, no orange spam
				CONFIG._quarantineLogged[child.Name] = true
				print("[Muse PW] quarantined generated preview " .. child.Name
					.. " to ServerStorage/MuseGeneratedHidden (" .. why .. ")")
			end
		end
		-- blank guns in ReplicatedStorage would still be cloned by
		-- the client as the held tool: quarantine failures, keep passes
		local function scanReplicated(container)
			for _, child in ipairs(container:GetChildren()) do
				if isGun(child.Name) and (child:IsA("Model") or child:IsA("BasePart")) then
					local pass, why = CONFIG.heroVerdict(child, true)
					if not pass then quarantine(child, "blank held gun: " .. tostring(why)) end
				end
			end
		end
		scanReplicated(ReplicatedStorage)
		for _, folder in ipairs(ReplicatedStorage:GetChildren()) do
			if folder.Name == "MuseModels" or folder.Name == "MuseIconModels" then
				scanReplicated(folder)
			end
		end
		-- Workspace preview folders: extract a passing gun to
		-- ReplicatedStorage/MuseModels, move the rest out of sight
		for _, folder in ipairs(Workspace:GetChildren()) do
			if folder.Name == "MuseGenerated" or folder.Name == "MuseModels" then
				for _, child in ipairs(folder:GetChildren()) do
					if isGun(child.Name) and (child:IsA("Model") or child:IsA("BasePart")) then
						local pass, why = CONFIG.heroVerdict(child, true)
						if pass then
							local rsModels = ReplicatedStorage:FindFirstChild("MuseModels")
							if not rsModels then
								rsModels = Instance.new("Folder")
								rsModels.Name = "MuseModels"
								rsModels.Parent = ReplicatedStorage
							end
							if rsModels:FindFirstChild(child.Name) then
								quarantine(child, "duplicate of ReplicatedStorage gun")
							else
								child.Parent = rsModels
								keptN += 1
								print("[Muse PW] hero gun " .. child.Name
									.. " passed verdict (" .. tostring(why)
									.. ") -> ReplicatedStorage/MuseModels")
							end
						else
							quarantine(child, "blank preview gun: " .. tostring(why))
						end
					end
				end
				local n = #folder:GetChildren()
				folder.Parent = hidden
				movedN += n
				print("[Muse PW] hid Workspace/" .. folder.Name .. " preview folder ("
					.. n .. " models) -> ServerStorage/MuseGeneratedHidden")
			end
		end
		return movedN, keptN, quarN
	end)
	if ok then
		if (moved or 0) + (keptGun or 0) + (quarantined or 0) > 0 then
			print(string.format("[Muse PW] preview quarantine: moved=%d keptGun=%d quarantined=%d",
				moved or 0, keptGun or 0, quarantined or 0))
		end
	else
		warn("[Muse PW] preview quarantine failed (continuing): " .. tostring(moved))
	end
end
CONFIG.hideGeneratedPreviews()
-- a preview folder dropped into Workspace mid-Play gets hidden too
Workspace.ChildAdded:Connect(function(child)
	if child.Name == "MuseGenerated" or child.Name == "MuseModels" then
		task.defer(CONFIG.hideGeneratedPreviews)
	end
end)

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

-- QUEUE HERO HOOKS (MODELS round2, Jan 2): generation-queue names
-- actually land. tryQueueHero tries each alias name in
-- ServerStorage/MuseModels (bare or any _vN, highest wins, real
-- MeshId + textured/vivid verdict required -- blank/gray rejected),
-- scale-normalizes longest bbox side to targetMax, sits bbox bottom
-- on baseY at builder-local (cx, cz) (OFF applied like box()/P()),
-- non-collide display. Absent/blank -> false, caller builds its
-- part-built fallback unchanged. Generated fronts face -Z.
CONFIG._heroLandedLogged = {}
function CONFIG.tryQueueHero(names, parent, cx, baseY, cz, targetMax, yawRad)
	for _, name in ipairs(names) do
		local clone = CONFIG.cloneHeroModel(name, true)
		if clone and CONFIG.placeHeroModel(clone, parent,
			cx + OFF.x, baseY, cz + OFF.z, targetMax, yawRad) then
			if not CONFIG._heroLandedLogged[name] then
				CONFIG._heroLandedLogged[name] = true
				print("[Muse PW] queue hero landed: " .. name
					.. " (scale-normalized, target " .. tostring(targetMax) .. " studs)")
			end
			return true
		end
	end
	return false
end

-- Harvested texture IDs (plugin adopt -> ReplicatedStorage/
-- MuseTextures/<name> StringValue, bare or _vN highest wins; value
-- may be rbxassetid://NNN or bare digits). Cached: adoption happens
-- in Edit mode, Play rebuilds the world, so a build-time lookup is
-- the whole contract. Absent -> nil, procedural texture stays.
CONFIG._museTexCache = {}
function CONFIG.museTextureId(name)
	if CONFIG._museTexCache[name] ~= nil then
		return CONFIG._museTexCache[name] or nil
	end
	local found = nil
	pcall(function()
		local folder = ReplicatedStorage:FindFirstChild("MuseTextures")
		if not folder then return end
		local bestVer = -1
		for _, child in ipairs(folder:GetChildren()) do
			local ver = nil
			if child.Name == name then ver = 0
			elseif string.sub(child.Name, 1, #name + 2) == name .. "_v" then
				local digits = string.sub(child.Name, #name + 3)
				if string.match(digits, "^%d+$") then ver = tonumber(digits) end
			end
			if ver and ver > bestVer then
				local v = nil
				if child:IsA("StringValue") then v = child.Value
				elseif child:IsA("Decal") or child:IsA("Texture") then v = child.Texture end
				if type(v) == "string" then
					local digits = string.match(v, "(%d+)%s*$")
					if digits and digits ~= "0" then
						found, bestVer = "rbxassetid://" .. digits, ver
					end
				end
			end
		end
	end)
	CONFIG._museTexCache[name] = found or false
	if found and not CONFIG._heroLandedLogged[name] then
		CONFIG._heroLandedLogged[name] = true
		print("[Muse PW] queue texture landed: " .. name)
	end
	return found
end

-- Apply a harvested texture to named faces ("Top", "Back,Front"...),
-- tiling every tileU x tileV studs. Harvested texture wins over the
-- client procedural EditableImage decal (TexKind cleared).
function CONFIG.applyMuseTexture(part, name, faces, tileU, tileV)
	if not part then return false end
	local id = CONFIG.museTextureId(name)
	if not id then return false end
	local ok = pcall(function()
		for faceName in string.gmatch(faces or "Top", "[^,]+") do
			local t = Instance.new("Texture")
			t.Name = "MuseTex_" .. name
			t.Texture = id
			t.Face = Enum.NormalId[faceName]
			t.StudsPerTileU = tileU or 12
			t.StudsPerTileV = tileV or tileU or 12
			t.Parent = part
		end
		part:SetAttribute("TexKind", nil)
	end)
	return ok
end

-- WAVE4 lighting cap: every PointLight funnels through here. Cap is
-- per scene root (hub folder / one private site folder) so a future
-- dressing pass cannot quietly stack dozens of dynamic lights into
-- one view. Over-cap bulbs stay as emissive-looking glass, unlit.
do
local lightCounts = {}
function CONFIG.pointLight(parentPart, color, brightness, range)
	local root = parentPart
	-- scene root = hub/site folder (direct child of worldRoot);
	-- walking to Workspace shared ONE counter across hub+sites,
	-- so site work lights silently went unlit (round 8 fix)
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
	-- round 5: sign backs were blank slabs from behind (spawn eye);
	-- faded poster + battens so the back reads as built, not flat.
	-- Large signs only (perf: hub part budget, round 5 audit).
	if w * h >= 24 then
	box(parent, x - fx * 0.18, y, z - fz * 0.18, w * 0.88, h * 0.82, 0.08,
		Color3.fromRGB(238, 230, 208), Enum.Material.SmoothPlastic, yawDeg,
		{ name = "SignBackPoster", query = false })
	for _, t in ipairs({ -0.36, 0.36 }) do
		local px2 = x + math.cos(rad) * w * t - fx * 0.26
		local pz2 = z - math.sin(rad) * w * t - fz * 0.26
		box(parent, px2, y, pz2, 0.42, h * 0.94, 0.14, frameC, Enum.Material.Wood, yawDeg,
			{ name = "SignBackBatten", query = false })
	end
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
	label.TextWrapped = true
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
	-- Jan 1 visual pass: natural muted palette (was neon: grass
	-- 74,168,62 / leaf 44,150,62 under +0.30 saturation). Warm-grey
	-- concrete/asphalt, weathered wood, deep natural greens.
	-- Crew A foliage pass: deeper/richer greens (screenshot lawn read
	-- flat lime under bright light); warmth comes from lighting now.
	grass = Color3.fromRGB(86, 142, 64), grassDark = Color3.fromRGB(62, 112, 54),
	asphalt = Color3.fromRGB(60, 61, 65), concrete = Color3.fromRGB(180, 175, 166),
	concreteDark = Color3.fromRGB(138, 133, 124), curb = Color3.fromRGB(198, 194, 186),
	white = Color3.fromRGB(242, 240, 234), trim = Color3.fromRGB(246, 244, 238),
	glass = Color3.fromRGB(82, 116, 134), wood = Color3.fromRGB(152, 112, 74),
	woodDark = Color3.fromRGB(102, 74, 48), trunk = Color3.fromRGB(90, 65, 44),
	leaf = Color3.fromRGB(58, 122, 58), leafDark = Color3.fromRGB(40, 92, 48),
	yellow = Color3.fromRGB(238, 188, 64), red = Color3.fromRGB(210, 64, 52),
	black = Color3.fromRGB(30, 30, 32), metal = Color3.fromRGB(146, 150, 154),
}

---------------------------------------------------------------- WORLD MOTION (Map+Animation slice, Jan 2)
-- Registered decor parts get subtle idle motion in the NPC heartbeat
-- (hubNear-gated, 30Hz): fountain jets pulse/rise, awning valances
-- flutter, wash-bay boom/hose sway, pendant bulbs swing a touch.
-- Base CFrame captured at registration; motion is offset-only, so
-- nothing drifts and colliders are never registered.
CONFIG.worldMotion = {}
function CONFIG.motion(part, kind, amp, phase)
	if not part then return part end
	CONFIG.worldMotion[#CONFIG.worldMotion + 1] =
		{ part = part, base = part.CFrame, baseSize = part.Size, kind = kind,
			baseTransp = part.Transparency,
			amp = amp or 1, phase = phase or (#CONFIG.worldMotion * 0.37) }
	return part
end
-- Reduced-motion gate (Animation round 2): world motion is shared
-- server decor, so it cannot be per-player. If ANY hub-near player
-- has reducedMotion on, amplitude eases to 15% for everyone nearby
-- (fountain stays barely alive, flutter/sway effectively still);
-- the scale itself is eased in the heartbeat so toggling the
-- setting or walking into the hub never pops a part.
function CONFIG.stepWorldMotion(t, ampScale)
	local scale = math.clamp(ampScale or 1, 0, 1)
	for _, e in ipairs(CONFIG.worldMotion) do
		if e.part.Parent then
			local a = e.amp * scale
			if e.kind == "jet" then
				local k = 0.82 + 0.18 * math.sin(t * 3.1 + e.phase)
				e.part.CFrame = e.base * CFrame.new(0, (k - 1) * 1.6 * a, 0)
				e.part.Transparency = e.baseTransp
					+ (0.14 * math.sin(t * 4.3 + e.phase)) * scale
			elseif e.kind == "flutter" then
				e.part.CFrame = e.base * CFrame.Angles(
					math.sin(t * 2.2 + e.phase) * 0.045 * a, 0,
					math.sin(t * 1.7 + e.phase * 1.3) * 0.02 * a)
			elseif e.kind == "sway" then
				e.part.CFrame = e.base * CFrame.Angles(0,
					math.sin(t * 0.55 + e.phase) * 0.05 * a,
					math.sin(t * 0.8 + e.phase) * 0.025 * a)
			elseif e.kind == "swing" then
				e.part.CFrame = e.base * CFrame.new(
					math.sin(t * 1.4 + e.phase) * 0.07 * a, 0,
					math.cos(t * 1.1 + e.phase) * 0.05 * a)
			elseif e.kind == "ripple" then
				local k = 1 + math.sin(t * 1.9 + e.phase) * 0.035 * a
				e.part.Size = Vector3.new(e.baseSize.X * k, e.baseSize.Y, e.baseSize.Z * k)
			end
		end
	end
end

-- Shaped sweep (Animation round 2): pure sin() sweeps are the
-- metronome tell -- same width, same speed, forever. sweepWave
-- dwells a beat at each extreme (flattened sine), breathes its
-- width on a slow per-worker envelope (not every pass is full
-- width), and returns lift on the same phase so body, wand,
-- stream and dirt target always agree (callers must use BOTH
-- returns from the SAME call, never re-derive one side).
function CONFIG.sweepWave(t, phase, rate)
	local x = t * (rate or 1.7) + (phase or 0)
	local sn, cs = math.sin(x), math.cos(x)
	local function dwell(v) return v / (0.74 + 0.26 * math.abs(v)) end
	local width = 0.82 + 0.18 * math.sin(t * 0.23 + (phase or 0) * 2.7)
	return dwell(sn) * width, dwell(cs) * width
end
-- Greeter wave envelope: per-person period (13/17/19s, not one
-- shared 14s clock) with a soft in/out; 0 outside the wave.
function CONFIG.waveEnv(t, period, offset)
	local cyc = (t + (offset or 0)) % period
	if cyc >= 1.9 then return 0 end
	return math.sin(cyc / 1.9 * math.pi)
end

---------------------------------------------------------------- SCENERY BUILDERS
local function makeTree(parent, x, z, scale, pine)
	scale = scale or 1
	local t = model(parent, "Tree")
	-- MODELS round2 P0: adopted PW_TreeLeafy replaces broadleaf part
	-- trees (scale-normalized; yaw/scale varied per position so clones
	-- do not read stamped). Pine + absent/blank -> part tree below.
	if not pine and CONFIG.tryQueueHero({ "PW_TreeLeafy", "Hero_TreeRound" },
		t, x, 0, z,
		15.5 * scale * (0.92 + (math.floor(math.abs(x + z)) % 5) * 0.04),
		math.rad(math.floor(x * 7 + z * 13) % 360)) then
		P(t, Vector3.new(1.7 * scale, 7 * scale, 1.7 * scale),
			CFrame.new(x, 3.5 * scale, z), C.trunk, Enum.Material.Wood,
			{ name = "TreeTrunkCollider", shape = Enum.PartType.Cylinder,
				collide = true, query = false, transp = 1 })
		return t
	end
	-- Crew A: every tree is its own shape now (Bobby: lollipops).
	-- Broadleaf variant 1 = wide oak, 2 = round, 3 = tall/columnar;
	-- trunk is 3 tapered segments following a gentle bend, canopy
	-- is layered rotated clumps (dark core -> mid ring -> sunlit
	-- outer), never the same fixed blob arrangement twice.
	local variant = rng:NextInteger(1, 3)
	local trunkH = (pine and rng:NextNumber(6.5, 8.2)
		or variant == 3 and rng:NextNumber(7.0, 8.4)
		or rng:NextNumber(5.4, 6.9)) * scale
	local bendA = rng:NextNumber(0, 6.283)
	local bend = rng:NextNumber(0.03, 0.15)
	local bendX, bendZ = math.cos(bendA) * bend, math.sin(bendA) * bend
	local girth = (pine and rng:NextNumber(1.0, 1.25) or rng:NextNumber(1.5, 1.9)) * scale -- MAP r2: chunkier trunk, no lollipop stick
	local bark = ({ C.trunk, Color3.fromRGB(78, 55, 37), Color3.fromRGB(104, 78, 52) })[rng:NextInteger(1, 3)]
	local barkDark = Color3.fromRGB(66, 47, 32)
	for seg = 0, 2 do
		local f = seg / 3 + 1 / 6
		local dia = girth * (1.3 - f * 0.75)
		P(t, Vector3.new(trunkH / 3 * 1.18, dia, dia),
			CFrame.new(x + bendX * trunkH * f * f, trunkH * f, z + bendZ * trunkH * f * f)
				* CFrame.Angles(bendZ * (0.5 + f), 0, math.rad(90) - bendX * (0.5 + f)),
			seg == 0 and barkDark or bark, Enum.Material.Wood,
			{ name = "Trunk", shape = Enum.PartType.Cylinder, collide = seg == 0, shadow = true })
	end
	local topX, topZ = x + bendX * trunkH, z + bendZ * trunkH
	for i = 0, 3 do
		local a = i * math.pi / 2 + rng:NextNumber(-0.45, 0.45)
		local rl = rng:NextNumber(1.5, 2.3) * scale
		P(t, Vector3.new(rl, 0.6 * scale, 0.6 * scale),
			CFrame.new(x + math.cos(a) * rl * 0.42, 0.3 * scale, z + math.sin(a) * rl * 0.42)
				* CFrame.Angles(0, -a, math.rad(rng:NextNumber(64, 78))),
			barkDark, Enum.Material.Wood, { name = "RootFlare", shape = Enum.PartType.Cylinder, query = false })
	end
	-- irregular mulch bed: two overlapping offset discs + stones,
	-- not one perfect coin under the trunk
	local mulchA = rng:NextNumber(0, 6.283)
	P(t, Vector3.new(0.22, 5.4 * scale, 5.4 * scale),
		CFrame.new(x, 0.11, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(72, 52, 35), Enum.Material.Ground,
		{ name = "MulchRing", shape = Enum.PartType.Cylinder, query = false })
	P(t, Vector3.new(0.2, 3.7 * scale, 3.7 * scale),
		CFrame.new(x + math.cos(mulchA) * 1.7 * scale, 0.13, z + math.sin(mulchA) * 1.7 * scale)
			* CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(84, 62, 40), Enum.Material.Ground,
		{ name = "MulchRing", shape = Enum.PartType.Cylinder, query = false })
	for i = 1, 3 do
		local a = mulchA + i * 2.1 + rng:NextNumber(-0.4, 0.4)
		local ss = rng:NextNumber(0.55, 0.95) * scale
		P(t, Vector3.new(ss, ss * 0.55, ss * 0.8),
			CFrame.new(x + math.cos(a) * 2.55 * scale, ss * 0.22, z + math.sin(a) * 2.55 * scale)
				* CFrame.Angles(0, rng:NextNumber(0, 3.14), 0),
			Color3.fromRGB(138, 134, 126), Enum.Material.Slate,
			{ name = "MulchStone", shape = Enum.PartType.Ball, query = false })
	end
	-- branch from a base point at yaw/elevation; returns the tip so
	-- twigs and canopy clumps can sit where branches actually end
	local function branch(bx, by, bz, ang, elevDeg, len, dia)
		local elev = math.rad(elevDeg)
		local dx, dy, dz = math.cos(ang) * math.cos(elev), math.sin(elev), math.sin(ang) * math.cos(elev)
		P(t, Vector3.new(len, dia, dia),
			CFrame.new(bx + dx * len / 2, by + dy * len / 2, bz + dz * len / 2)
				* CFrame.Angles(0, -ang, elev),
			bark, Enum.Material.Wood, { name = "Branch", shape = Enum.PartType.Cylinder, query = false })
		return bx + dx * len, by + dy * len, bz + dz * len
	end
	if pine then
		-- drooping flattened tiers (the old "cone" mesh is really a
		-- cylinder: stacked wedding-cake discs). Each tier is a
		-- tilted ellipsoid + an offset rim clump, deep blue-green
		-- with a sunlit rim, whorl branches showing under the skirt.
		local pineGreens = { Color3.fromRGB(44, 102, 58), Color3.fromRGB(56, 118, 64),
			Color3.fromRGB(36, 88, 52) } -- MAP r2: lifted out of near-black
		local pineSun = Color3.fromRGB(96, 152, 78)
		for i = 0, 3 do
			local a = i * 1.7 + rng:NextNumber(-0.4, 0.4)
			branch(topX, trunkH * rng:NextNumber(0.78, 0.95), topZ, a,
				rng:NextNumber(-6, 10), rng:NextNumber(2.6, 3.6) * scale, 0.34 * scale)
		end
		for i = 0, 5 do
			local w = (8.8 - i * 1.28) * scale * rng:NextNumber(0.92, 1.08)
			local ty = trunkH + (0.7 + i * 1.95) * scale
			local tx = topX + rng:NextNumber(-0.35, 0.35) * scale
			local tz = topZ + rng:NextNumber(-0.35, 0.35) * scale
			P(t, Vector3.new(w, w * rng:NextNumber(0.2, 0.3), w * rng:NextNumber(0.82, 0.98)), -- MAP r2: thin drooping tier pad
				CFrame.new(tx, ty, tz)
					* CFrame.Angles(rng:NextNumber(-0.09, 0.09), rng:NextNumber(0, 3.14), rng:NextNumber(-0.09, 0.09)),
				pineGreens[(i % 3) + 1], Enum.Material.Grass,
				{ name = "PineTier", shape = Enum.PartType.Ball, shadow = true, query = false })
			local ra = rng:NextNumber(0, 6.283)
			local rw = w * rng:NextNumber(0.42, 0.58)
			P(t, Vector3.new(rw, rw * 0.42, rw * 0.85),
				CFrame.new(tx + math.cos(ra) * w * 0.3, ty - 0.35 * scale, tz + math.sin(ra) * w * 0.3)
					* CFrame.Angles(rng:NextNumber(-0.16, 0.16), rng:NextNumber(0, 3.14), rng:NextNumber(-0.16, 0.16)),
				i % 2 == 0 and pineSun or pineGreens[rng:NextInteger(1, 3)], Enum.Material.Grass,
				{ name = "PineRim", shape = Enum.PartType.Ball, shadow = true, query = false })
		end
		P(t, Vector3.new(1.7 * scale, 3.4 * scale, 1.7 * scale),
			CFrame.new(topX, trunkH + 12.1 * scale, topZ)
				* CFrame.Angles(bendZ, 0, -bendX),
			pineGreens[2], Enum.Material.Grass,
			{ name = "PineTop", shape = Enum.PartType.Ball, shadow = true, query = false })
	else
		local spread = variant == 1 and 1.24 or variant == 3 and 0.76 or 1.0
		local rise = variant == 3 and 1.32 or variant == 1 and 0.8 or 1.0
		local cy = trunkH + 3.3 * scale * rise
		-- 6 primary branches from staggered heights/angles (wide oak
		-- reaches out flatter, columnar reaches up), twigs off 3 tips
		local tips = {}
		local phase = rng:NextNumber(0, 6.283)
		for i = 0, 5 do
			local a = phase + i * 1.047 + rng:NextNumber(-0.35, 0.35)
			local hf = rng:NextNumber(0.7, 1.0)
			local elev = variant == 1 and rng:NextNumber(24, 42)
				or variant == 3 and rng:NextNumber(48, 66) or rng:NextNumber(34, 54)
			local tx2, ty2, tz2 = branch(x + bendX * trunkH * hf * hf, trunkH * hf,
				z + bendZ * trunkH * hf * hf, a, elev,
				rng:NextNumber(3.6, 5.4) * scale * spread, rng:NextNumber(0.36, 0.52) * scale)
			tips[#tips + 1] = { tx2, ty2, tz2, a }
			if i % 2 == 0 then
				branch(tx2, ty2, tz2, a + rng:NextNumber(-0.7, 0.7),
					elev + rng:NextNumber(8, 26), rng:NextNumber(1.8, 2.8) * scale, 0.22 * scale)
			end
		end
		-- layered canopy: dark interior core, mid ring sitting on the
		-- branch tips, smaller sunlit clumps on the west/south face
		-- (afternoon sun), two drooping skirt clumps low on one side.
		-- Every clump is a rotated ellipsoid of its own size/tone, so
		-- the silhouette is irregular with notches, not a smooth ball.
		-- MAP r2 (v0540: dark ball lollipops): canopy is now layered
		-- LEAF PADS -- thin flattened ellipsoids tilted outward at
		-- branch tips with sky gaps between them, tones running
		-- deep core -> mid -> sunlit yellow-green rim (sand-game
		-- stylized, vibrant not neon). No single round silhouette.
		local core = { Color3.fromRGB(46, 100, 54), Color3.fromRGB(54, 110, 58) }
		local mid = { Color3.fromRGB(70, 134, 64), Color3.fromRGB(82, 146, 68),
			Color3.fromRGB(62, 124, 60) }
		local sun = { Color3.fromRGB(118, 170, 84), Color3.fromRGB(136, 182, 92) }
		local function pad(cx2, cy2, cz2, w, color, name, tilt)
			P(t, Vector3.new(w, w * rng:NextNumber(0.3, 0.44), w * rng:NextNumber(0.72, 0.98)),
				CFrame.new(cx2, cy2, cz2)
					* CFrame.Angles(rng:NextNumber(-0.34, 0.34) + (tilt or 0),
						rng:NextNumber(0, 3.14), rng:NextNumber(-0.34, 0.34)),
				color, Enum.Material.Grass,
				{ name = name, shape = Enum.PartType.Ball, shadow = true, query = false })
		end
		for i = 1, 2 do -- small deep interior, mostly hidden by pads
			pad(topX + rng:NextNumber(-1.2, 1.2) * scale * spread,
				cy + rng:NextNumber(-0.4, 1.2) * scale * rise,
				topZ + rng:NextNumber(-1.2, 1.2) * scale * spread,
				rng:NextNumber(4.8, 6.0) * scale * (variant == 3 and 0.85 or 1),
				core[i], "CanopyCore")
		end
		for i, tip in ipairs(tips) do
			-- two offset pads per branch tip: inner mid tone, outer
			-- smaller sunlit pad drooping past the branch end
			local bx = tip[1] + rng:NextNumber(-0.5, 0.5) * scale
			local by = math.max(tip[2], cy + rng:NextNumber(-1.6, 1.2) * scale * rise)
			local bz = tip[3] + rng:NextNumber(-0.5, 0.5) * scale
			pad(bx, by, bz, rng:NextNumber(3.4, 4.6) * scale, mid[(i % 3) + 1], "LeafPad")
			pad(bx + math.cos(tip[4]) * 1.7 * scale, by - rng:NextNumber(0.3, 0.9) * scale,
				bz + math.sin(tip[4]) * 1.7 * scale,
				rng:NextNumber(2.3, 3.2) * scale,
				i % 2 == 0 and sun[(i % 2) + 1] or mid[rng:NextInteger(1, 3)], "LeafPadSun", 0.22)
		end
		for i = 1, 4 do -- sunlit crown pads, west/south face
			local a = rng:NextNumber(2.2, 4.4)
			local rr = rng:NextNumber(2.2, 3.8) * scale * spread
			pad(topX + math.cos(a) * rr, cy + rng:NextNumber(1.2, 3.2) * scale * rise,
				topZ + math.sin(a) * rr, rng:NextNumber(2.4, 3.4) * scale,
				sun[(i % 2) + 1], "LeafPadSun")
		end
		local skirtA = rng:NextNumber(0, 6.283)
		for i = 1, 2 do -- low drooping skirt + hanging leaf strand
			local a = skirtA + (i - 1) * rng:NextNumber(0.8, 1.4)
			local sx2 = topX + math.cos(a) * 3.8 * scale * spread
			local sz2 = topZ + math.sin(a) * 3.8 * scale * spread
			local sy2 = cy - rng:NextNumber(2.4, 3.2) * scale
			pad(sx2, sy2, sz2, rng:NextNumber(2.7, 3.5) * scale,
				mid[rng:NextInteger(1, 3)], "LeafPadSkirt", 0.3)
			P(t, Vector3.new(0.85 * scale, rng:NextNumber(1.5, 2.2) * scale, 0.85 * scale),
				CFrame.new(sx2 + math.cos(a) * 1.1 * scale, sy2 - 0.9 * scale,
					sz2 + math.sin(a) * 1.1 * scale)
					* CFrame.Angles(rng:NextNumber(-0.18, 0.18), 0, rng:NextNumber(-0.18, 0.18)),
				sun[rng:NextInteger(1, 2)], Enum.Material.Grass,
				{ name = "LeafStrand", shape = Enum.PartType.Ball, shadow = true, query = false })
		end
	end
	return t
end

local function makeBush(parent, x, z, s, noFlowers)
	s = s or 1
	-- Crew A: no two bushes alike -- offset mulch discs, 7 rotated
	-- clumps (dark base ring, mid body, sunlit top), flowers in one
	-- drift on one face instead of sprinkled evenly like confetti
	local driftA = rng:NextNumber(0, 6.283)
	P(parent, Vector3.new(0.2, 4.3 * s, 4.3 * s),
		CFrame.new(x, 0.1, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(72, 52, 35), Enum.Material.Ground,
		{ name = "MulchDisc", shape = Enum.PartType.Cylinder, query = false })
	P(parent, Vector3.new(0.18, 3.0 * s, 3.0 * s),
		CFrame.new(x + math.cos(driftA) * 1.3 * s, 0.12, z + math.sin(driftA) * 1.3 * s)
			* CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(84, 62, 40), Enum.Material.Ground,
		{ name = "MulchDisc", shape = Enum.PartType.Cylinder, query = false })
	local greens = { Color3.fromRGB(52, 112, 56), Color3.fromRGB(70, 134, 64), Color3.fromRGB(84, 148, 70), Color3.fromRGB(118, 170, 84) } -- MAP r2 lifted
	for i = 1, 7 do
		local a = driftA + i * 0.9 + rng:NextNumber(-0.4, 0.4)
		local layer = i <= 3 and 0 or i <= 5 and 1 or 2
		local rr = (layer == 0 and rng:NextNumber(0.9, 1.35)
			or layer == 1 and rng:NextNumber(0.4, 0.9) or rng:NextNumber(0, 0.5)) * s
		local w = rng:NextNumber(1.9, 2.9) * s * (layer == 2 and 0.8 or 1)
		P(parent, Vector3.new(w, w * rng:NextNumber(0.48, 0.68), w * rng:NextNumber(0.8, 1.05)), -- MAP r2 flattened pad
			CFrame.new(x + math.cos(a) * rr, (0.75 + layer * 0.62 + rng:NextNumber(-0.15, 0.25)) * s,
				z + math.sin(a) * rr)
				* CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(0, 3.14), rng:NextNumber(-0.25, 0.25)),
			greens[math.min(layer + rng:NextInteger(1, 2), 4)], Enum.Material.Grass,
			{ name = "Bush", shape = Enum.PartType.Ball, shadow = true })
	end
	local flowerCols = { Color3.fromRGB(214, 120, 150), Color3.fromRGB(232, 226, 200),
		Color3.fromRGB(238, 196, 92) }
	local faceA = driftA + rng:NextNumber(-0.6, 0.6)
	for i = 1, (noFlowers and 0 or 5) do
		local a = faceA + rng:NextNumber(-0.7, 0.7)
		P(parent, Vector3.new(0.3, 0.3, 0.3),
			CFrame.new(x + math.cos(a) * rng:NextNumber(1.1, 1.6) * s,
				rng:NextNumber(1.1, 2.2) * s, z + math.sin(a) * rng:NextNumber(1.1, 1.6) * s),
			flowerCols[(i % 3) + 1], Enum.Material.SmoothPlastic,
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
	LP(car, base, 0, 4.0, -0.6, 5.2, 2.0, 6.4, C.glass, Enum.Material.Glass, 0, 0, 0, { name = "CabinGlass", collide = true, shadow = true, refl = 0.55 }) -- solid glossy glass (Bobby)
	-- sloped hood + trunk wedges and raked windshield/rear glass
	LP(car, base, 0, 3.15, 4.9, 5.7, 1.15, 3.6, bodyColor, Enum.Material.Metal, 0, 0, 0, { name = "Hood", wedge = true, shadow = true })
	LP(car, base, 0, 3.2, -5.3, 5.7, 1.0, 2.6, bodyColor, Enum.Material.Metal, 0, 180, 0, { name = "TrunkDeck", wedge = true, shadow = true })
	LP(car, base, 0, 4.25, 2.95, 5.0, 0.16, 2.3, C.glass, Enum.Material.Glass, -32, 0, 0, { name = "Windshield", collide = true, refl = 0.55 })
	LP(car, base, 0, 4.3, -4.05, 5.0, 0.16, 2.0, C.glass, Enum.Material.Glass, 30, 0, 0, { name = "RearGlass", collide = true, refl = 0.55 })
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
	-- PW-SERVER: no cabin interior. CabinGlass is solid glossy
	-- (Bobby: no see-through, vehicles decorative parked only, no
	-- seats/steering), so the old seat/dash/wheel parts sat inside
	-- a solid glass block -- invisible parts on every parked car.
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
	for _, ry in ipairs({ 1.5, 3.4 }) do -- 0.62-tall boards (dirt strip exact-matches)
		LP(f, base, 0, ry, 0, 0.26, 0.62, len, color or C.white, Enum.Material.WoodPlanks, 0, 0, 0, { name = "Rail", collide = true })
	end
	local n = math.floor(len / 2.1)
	for i = 0, n do
		local lz = -len / 2 + i * 2.1
		LP(f, base, 0, 2.2, lz, 0.28, 4.4, 0.85, color or C.white, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "Picket", collide = true, shadow = true })
		LP(f, base, 0, 4.65, lz, 0.3, 0.55, 0.85, color or C.white, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "PicketTip", mesh = "cone", query = false })
	end
	local posts = math.max(1, math.floor(len / 10.5))
	for i = 0, posts do -- chunky posts + caps break the run at eye level
		local lz = -len / 2 + len * i / posts
		LP(f, base, 0, 2.45, lz, 0.62, 4.9, 0.62, C.woodDark, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "FencePost", collide = true, shadow = true })
		LP(f, base, 0, 5.1, lz, 0.95, 0.45, 0.95, C.woodDark, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "PostCap", mesh = "cone", query = false })
	end
	return f
end

---------------------------------------------------------------- HOUSE BUILDER
-- opts: w,d,h, wall, roof, style "siding"|"brick", garage bool, porch bool, stories
-- Local space: front faces +Z, garage on local +X side, door near local x=-w/4.
local function makeWindow(parent, base, lx, ly, lz, yawLocal, shutterColor)
	local g = model(parent, "Window")
	local wb = base * CFrame.new(lx, ly, lz) * CFrame.Angles(0, math.rad(yawLocal or 0), 0)
	LP(g, wb, 0, 0, 0, 3.7, 4.9, 0.45, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Frame", shadow = true })
	LP(g, wb, 0, 0, 0.14, 2.9, 4.1, 0.2, Color3.fromRGB(64, 112, 140), Enum.Material.Glass, 0, 0, 0, { name = "Glass", transp = 0.16, refl = 0.45 })
	LP(g, wb, 0, 2.68, 0.28, 4.5, 0.65, 0.85, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Header", shadow = true })
	LP(g, wb, -1.5, -2.95, 0.18, 0.4, 0.55, 0.5, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	LP(g, wb, 1.5, -2.95, 0.18, 0.4, 0.55, 0.5, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	LP(g, wb, 0, 0, 0.28, 0.3, 4.1, 0.14, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Mullion", shadow = true })
	LP(g, wb, 0, 0, 0.28, 2.9, 0.3, 0.14, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Mullion", shadow = true })
	LP(g, wb, 0, -2.62, 0.32, 4.4, 0.5, 0.95, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { name = "Sill", shadow = true })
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
			LP(g, wb, sx * 2.55, 0, 0.08, 1.35, 4.9, 0.3, shutterColor, Enum.Material.WoodPlanks, 0, 0, 0,
				{ name = "Shutter", shadow = true, tex = "siding" })
			for i = 0, 4 do -- louver slats
				LP(g, wb, sx * 2.55, -1.85 + i * 0.92, 0.27, 1.15, 0.26, 0.12,
					Color3.new(shutterColor.R * 0.62, shutterColor.G * 0.62, shutterColor.B * 0.62),
					Enum.Material.Wood, 0, 0, 0, { name = "ShutterLouver", shadow = true })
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
	local wallsPart = LP(house, base, 0, h / 2 + 1, 0, w, h, d, wall, opts.style == "brick" and Enum.Material.Brick or Enum.Material.WoodPlanks,
		0, 0, 0, { name = "Walls", collide = true, shadow = true,
		tex = opts.style == "brick" and "brick" or "siding", texFaces = "Back,Front,Left,Right" })
	if opts.heroTex then -- MODELS round2 P1: deco neighbor houses only, washable job houses untouched
		if opts.style == "brick" then
			CONFIG.applyMuseTexture(wallsPart, "Mat_BrickWall", "Back,Front,Left,Right", 8, 8)
		else
			CONFIG.applyMuseTexture(wallsPart, "PW_DirtySidingWall", "Back,Front,Left,Right", 12, 9)
		end
	end
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			LP(house, base, sx * (w / 2 - 0.1), h / 2 + 1, sz * (d / 2 - 0.1), 0.7, h, 0.7, C.trim, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		end
	end
	-- siding lines / brick courses on front + both sides
	local lineColor = opts.style == "brick" and Color3.fromRGB(196, 178, 164)
		or Color3.new(wall.R * 0.82, wall.G * 0.82, wall.B * 0.82)
	local step = opts.style == "brick" and 1.25 or 1.5 -- v7 denser courses/siding
	for y = 2.2, h, step do
		LP(house, base, 0, y, d / 2 + 0.06, w, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
		LP(house, base, 0, y, -d / 2 - 0.06, w, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false }) -- crew4: back face gets siding courses too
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
		for gi = 1, 7 do -- v7 plank grain lines on porch deck
			LP(house, base, -w / 8, 1.33, d / 2 + 0.6 + gi * 0.8, pw - 1, 0.05, 0.1,
				C.woodDark, Enum.Material.Wood, 0, 0, 0, { name = "WoodGrain", query = false, transp = 0.3 })
		end
		LP(house, base, -w / 8, 9.6, d / 2 + 3.4, pw + 1.6, 0.5, 7.4, roofC, Enum.Material.Slate, 6, 0, 0,
			{ name = "PorchRoof", collide = true, shadow = true })
		LP(house, base, -w / 8 - pw / 2 + 0.3, 2.6, d / 2 + 5.9, 0.3, 0.35, 0.3, C.trim, Enum.Material.Wood)
		LP(house, base, -w / 8, 3.1, d / 2 + 6.15, pw, 0.3, 0.3, C.trim, Enum.Material.Wood, 0, 0, 0, { name = "PorchRail" })
	end

	-- attached garage on local +X: volume, panelled door, small roof
	if opts.garage then
		local gx, gw, gd, gh = w / 2 + 8.5, 17, d - 4, 10
		LP(house, base, gx, gh / 2 + 0.5, 1, gw, gh, gd, wall, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "Garage", collide = true, shadow = true })
		for y = 2.2, gh, 2.3 do
			LP(house, base, gx, y, 1 + gd / 2 + 0.06, gw, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
			LP(house, base, gx + gw / 2 + 0.06, y, 1, 0.1, 0.14, gd, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false }) -- crew4: garage outer wall
			LP(house, base, gx, y, 1 - gd / 2 - 0.06, gw, 0.14, 0.1, lineColor, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false }) -- crew4: garage back wall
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
		local drivePart = LP(house, base, gx, 0.16, gz + driveLen / 2, 13, 0.32, driveLen, C.concrete, Enum.Material.Concrete, 0, 0, 0,
			{ name = "Driveway", collide = true, tex = "concrete", texFaces = "Top" })
		if opts.heroTex then -- MODELS round2 P1
			CONFIG.applyMuseTexture(drivePart, "PW_DirtyDrivewayPanel", "Top", 12, 12)
		end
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
			{ name = "WalkwaySlab", collide = true, tex = "concrete", texFaces = "Top" })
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
	-- Crew A: core sunk + darkened so it never shows as a flat wall
	-- between blobs; silhouette is all varied clumps (same count)
	box(parent, (x1 + x2) / 2, height * 0.4, (z1 + z2) / 2, 2.3, height * 0.8, len,
		Color3.fromRGB(32, 70, 40), Enum.Material.Grass, yaw, { name = "HedgeCore", collide = true })
	local greens = { C.leaf, C.leafDark, Color3.fromRGB(62, 118, 58),
		Color3.fromRGB(44, 96, 50), Color3.fromRGB(88, 142, 70) }
	local dirX, dirZ = (x2 - x1) / len, (z2 - z1) / len
	local perpX, perpZ = -dirZ, dirX
	local n = math.max(1, math.floor(len / 11.5)) -- 2026-12-31: 8.6->11.5 spacing funds detail wave; blobs already oversized
	for row = 0, 1 do
		for i = 0, n do
			local t = (i + row * 0.5) / (n + 0.5)
			if t <= 1 then
				local off = (row == 0 and -1.15 or 1.15) + rng:NextNumber(-0.7, 0.7)
				local hx = x1 + (x2 - x1) * t + perpX * off + rng:NextNumber(-1.1, 1.1)
				local hz = z1 + (z2 - z1) * t + perpZ * off + rng:NextNumber(-1.1, 1.1)
				-- occasional small/low clump = notch in the skyline;
				-- clumps elongated along the run, rotated, sunlit tops
				local notch = rng:NextNumber() < 0.18
				local s = notch and rng:NextNumber(3.6, 5.0) or rng:NextNumber(5.6, 9.6)
				local topRow = row == 1
				P(parent, Vector3.new(s * rng:NextNumber(0.72, 0.95), s * rng:NextNumber(0.55, 0.95), s * rng:NextNumber(1.0, 1.35)),
					CFrame.new(hx, height - 1.3 + rng:NextNumber(-1.3, 1.2) - (notch and 1.1 or 0), hz)
						* CFrame.Angles(rng:NextNumber(-0.2, 0.2), math.rad(yaw) + rng:NextNumber(-0.4, 0.4), rng:NextNumber(-0.2, 0.2)),
					greens[topRow and rng:NextInteger(1, 5) or rng:NextInteger(1, 4)], Enum.Material.Grass,
					{ name = "HedgeBlob", shape = Enum.PartType.Ball, shadow = true, query = false })
			end
		end
	end
end

-- grass tufts: small cone clusters breaking hard lawn/concrete edges
local function grassTufts(parent, x1, z1, x2, z2, count, seed)
	count = math.max(4, math.floor(count * 0.6)) -- wave2 perf: 0.7->0.6, tufts taller below
	local r = Random.new(seed or 4242)
	-- Crew A: wider tone range incl. dry blades, stronger lean and
	-- size spread so tufts read as grass clumps, not green pegs
	local greens = { Color3.fromRGB(70, 128, 60), Color3.fromRGB(96, 152, 72),
		Color3.fromRGB(54, 106, 54), Color3.fromRGB(138, 164, 88), Color3.fromRGB(82, 142, 68) } -- MAP r2
	for _ = 1, count do
		local t = r:NextNumber()
		local x = x1 + (x2 - x1) * t + r:NextNumber(-0.9, 0.9)
		local z = z1 + (z2 - z1) * t + r:NextNumber(-0.9, 0.9)
		local h = r:NextNumber(0.8, 1.5)
		-- MAP r2: flattened leafy clump (cone mesh is a cylinder peg)
		P(parent, Vector3.new(r:NextNumber(1.3, 2.1), h, r:NextNumber(1.3, 2.1)),
			CFrame.new(x, h / 2, z) * CFrame.Angles(r:NextNumber(-0.24, 0.24), r:NextNumber(0, 3.14), r:NextNumber(-0.24, 0.24)),
			greens[r:NextInteger(1, 5)], Enum.Material.Grass,
			{ name = "GrassTuft", shape = Enum.PartType.Ball, query = false })
	end
end

---------------------------------------------------------------- INTERACTABLES
-- ProximityPrompt helper. Server validates HRP distance <= 16 on trigger
-- (prompt itself shows at 9, line-of-sight OFF so gate/fence prompts
-- stay reachable from both sides; engine shows one prompt per key).
-- Headless stub note: the mock runtime's
-- Instance proxy has no "Triggered" event, so the connect is guarded --
-- prompts still build headless, handlers just never fire there.
-- Controls standard (Bobby): core verb = Left Mouse hold; every
-- prompt = hold E (tap on mobile). Teleport prompts (climb, leave,
-- shop) hold longer so a stray tap never moves you.
local function addPrompt(anchor, actionText, objectText, handler, holdSeconds)
	local owner = currentSiteOwner -- site prompts belong to the site owner only
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = actionText
	pr.ObjectText = objectText
	-- SWEEP-B: teleport prompts (climb/return) hold longer so a
	-- stray tap while spraying/moving never moves you; the comment
	-- above always claimed this, the default never did it.
	local actLower = string.lower(actionText or "")
	pr.HoldDuration = holdSeconds or ((string.find(actLower, "climb", 1, true)
		or string.find(actLower, "return to hub", 1, true)) and 0.5 or 0.3)
	pr.MaxActivationDistance = 9 -- declutter: prompts stop stacking through walls at range
	pr.RequiresLineOfSight = false
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pcall(function() pr.ClickablePrompt = true end)
	pr.Parent = anchor
	if pr.Triggered then
		pr.Triggered:Connect(function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			-- PW round 8: a dead character's root still sits by the
			-- prompt, so corpse triggers toggled gates/movables and
			-- ladder prompts teleported the corpse. Prompts are for
			-- living players; respawn lands at entry/hub as before.
			if root and hum and hum.Health > 0
				and (root.Position - anchor.Position).Magnitude <= 16 then
				if owner and player ~= owner then
					-- co-op partner on the same site may use its prompts
					local pd = playerData[player]
					-- membership in the CURRENT site is the test: the
					-- build-time owner may have left and promoted this
					-- player (members[oldOwner] is then nil, which used
					-- to lock the new owner out of gate/spigot/ladder/
					-- leave prompts on their own site). Distance <=16
					-- already pins the prompt to this site (slots are
				-- 1000 studs apart).
					-- Tie membership to THIS prompt's site, not just
					-- any site: a player who is a member of their OWN
					-- job elsewhere (fly/teleport exploit onto this
					-- site) passed the old check and could toggle
					-- this site's gates/spigots/movables.
					local shared = pd and pd.job and pd.job.members
						and pd.job.members[player]
						and pd.job.folder ~= nil
						and anchor:IsDescendantOf(pd.job.folder)
					if not shared then
						if toast then toast(player, "This is someone else's private job site.") end
						return
					end
				end
				-- Round 4: while driving, only the truck's own prompt
				-- works. Ladder/gate/leave prompts must never
				-- teleport or tear down a site under a seated driver.
				if truck.byPlayer[player]
					and not string.find(string.lower(actionText or ""), "truck", 1, true) then
					if toast then toast(player, "Trucks are parked decoration -- refill standing beside one.") end
					return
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

-- Movable prop group: prompt slides every part by `slide` and back,
-- revealing the dirt underneath. Anchor rides along with the group.
local function makeMovable(parent, parts, slide, actionText, objectText, toastText)
	local orig = {}
	for i, p in ipairs(parts) do orig[i] = p.CFrame end
	local moved = false
	addPrompt(parts[1], actionText, objectText, function(player)
		-- PW round 8: sliding a set INTO the player (or back onto
		-- the spot they are standing in to spray the revealed
		-- dirt) wedged the character inside collide crates/bins.
		-- Refuse while any solid part's destination overlaps the
		-- character span; the toast says how to unblock it.
		local root = player.Character
			and player.Character:FindFirstChild("HumanoidRootPart")
		if root then
			for i, p in ipairs(parts) do
				if p.Parent and p.CanCollide then
					local dest = moved and orig[i].Position
						or (orig[i].Position + slide)
					local dx, dz = dest.X - root.Position.X, dest.Z - root.Position.Z
					local reach = math.max(p.Size.X, p.Size.Z) / 2 + 1.1
					if dx * dx + dz * dz < reach * reach
						and dest.Y + p.Size.Y / 2 > root.Position.Y - 2.5
						and dest.Y - p.Size.Y / 2 < root.Position.Y + 2.5 then
						if toast then
							toast(player, "Step clear first -- that would slide right into you.")
						end
						return
					end
				end
			end
		end
		moved = not moved
		for i, p in ipairs(parts) do
			if p.Parent then p.CFrame = moved and (orig[i] + slide) or orig[i] end
		end
		if toast then
			local pd = playerData[player]
			local pk = pd and pd.settings and pd.settings.promptKey or "E"
			toast(player, moved and toastText
				or ("Moved back into place - hold " .. pk .. " again to slide it aside."))
		end
	end)
end

-- Work truck (hub + every site curb): detailed cab/flatbed/tank,
-- free stationary refill point, PARKED DECORATION ONLY. driveOpts is
-- accepted for call-site compat and IGNORED -- it can never register
-- a driveable/rideable truck (hard-disabled, Jan 1 2027).
local function buildWorkTruckProp(parent, pos, yawDeg, subText, driveOpts) -- OFF must be 0; pos is world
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
		{ name = "Windshield", collide = true, refl = 0.55 }, CFrame.Angles(math.rad(-14), 0, 0))
	tp(Vector3.new(6.2, 1.5, 2.6), 0, 3.6, 8.3, blue, Enum.Material.Metal,
		{ name = "Hood", wedge = true, shadow = true })
	tp(Vector3.new(0.4, 2.0, 4.6), -3.25, 5.3, 5.4, C.glass, Enum.Material.Glass, { name = "SideGlassL", collide = true, refl = 0.55 })
	tp(Vector3.new(0.4, 2.0, 4.6), 3.25, 5.3, 5.4, C.glass, Enum.Material.Glass, { name = "SideGlassR", collide = true, refl = 0.55 })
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
	for _, cz2 in ipairs({ -7.85, 1.45 }) do -- tank end caps (spheres)
		tp(Vector3.new(5.3, 5.3, 2.2), 0, 5.6, cz2, Color3.fromRGB(232, 238, 244), Enum.Material.Metal,
			{ name = "TankCap", shape = Enum.PartType.Ball, shadow = true })
	end
	tp(Vector3.new(6.4, 0.35, 0.35), 3.45, 6.4, 1.6, C.metal, Enum.Material.Metal,
		{ name = "ExhaustStack", shape = Enum.PartType.Cylinder }, CFrame.Angles(0, 0, math.rad(90)))
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.25, 1.7, 2.6), sx * 3.05, 1.15, -6.6, Color3.fromRGB(22, 22, 25),
			Enum.Material.Rubber, { name = "Mudflap", query = false })
		tp(Vector3.new(0.5, 0.35, 1.6), sx * 3.35, 4.9, -0.5, C.metal, Enum.Material.Metal,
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
		label.Text = "PRESSURE PRO"
		label.TextColor3 = C.white
		label.Font = Enum.Font.GothamBold
		label.TextScaled = true
		label.Parent = gui
		local sub = label:Clone()
		sub.Position = UDim2.fromScale(0, 0.68)
		sub.Size = UDim2.fromScale(1, 0.32)
		sub.Text = subText or "free refill - stand here to fill your tank"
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
	-- v9 truck detail: cab interior, seams, steps, tanks, bed gear
	-- PW-SERVER: cab interior removed (solid glossy glass, parked
	-- decoration only -- no seats/steering); exterior door detail stays.
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.18, 3.4, 0.14), sx * 3.22, 4.6, 3.1, Color3.fromRGB(30, 80, 150), Enum.Material.Metal,
			{ name = "DoorSeam", query = false })
		tp(Vector3.new(0.2, 0.35, 1.5), sx * 3.28, 5.0, 4.1, C.black, Enum.Material.Metal,
			{ name = "DoorHandle", query = false })
		tp(Vector3.new(1.1, 0.3, 3.4), sx * 3.55, 1.55, 4.6, C.metal, Enum.Material.Metal,
			{ name = "SideStep", collide = true })
		tp(Vector3.new(0.16, 2.2, 0.16), sx * 1.5, 5.9, 8.18, C.black, Enum.Material.SmoothPlastic,
			{ name = "Wiper", query = false }, CFrame.Angles(math.rad(-14), 0, math.rad(sx * 24)))
	end
	tp(Vector3.new(0.14, 3.2, 0.14), 2.9, 8.6, 2.6, C.black, Enum.Material.Metal,
		{ name = "Antenna", shape = Enum.PartType.Cylinder, query = false })
	tp(Vector3.new(1.5, 0.45, 1.5), 0, 7.05, 5.2, C.black, Enum.Material.Metal,
		{ name = "BeaconBase", shape = Enum.PartType.Cylinder, query = false })
	for _, sx in ipairs({ -1, 1 }) do -- saddle fuel tanks + straps
		tp(Vector3.new(1.5, 4.6, 1.5), sx * 3.1, 1.9, 0.6, C.metal, Enum.Material.Metal,
			{ name = "FuelTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true },
			CFrame.Angles(math.rad(90), 0, 0))
	end
	-- bed gear: hose coils, cone, spare tire, ladder rack, plates
	for i, cz3 in ipairs({ -0.6, -1.9 }) do
		tp(Vector3.new(0.85, 2.5, 2.5), -2.3, 3.9, cz3, Color3.fromRGB(52, 140, 80), Enum.Material.Plastic,
			{ name = "BedHoseCoil", shape = Enum.PartType.Cylinder, query = false })
	end
	tp(Vector3.new(1.5, 2.3, 1.5), 2.4, 4.15, -5.2, Color3.fromRGB(240, 110, 40), Enum.Material.Plastic,
		{ name = "BedCone", mesh = "cone", query = false })
	tp(Vector3.new(1.0, 2.9, 2.9), 0, 3.6, -8.35, Color3.fromRGB(30, 30, 34), Enum.Material.Rubber,
		{ name = "SpareTire", shape = Enum.PartType.Cylinder, query = false })
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.28, 3.6, 0.28), sx * 3.0, 5.2, 1.9, C.metal, Enum.Material.Metal,
			{ name = "LadderRackPost", shape = Enum.PartType.Cylinder, query = false })
	end
	tp(Vector3.new(6.2, 0.3, 0.3), 0, 7.0, 1.9, C.metal, Enum.Material.Metal,
		{ name = "LadderRackBar", shape = Enum.PartType.Cylinder, query = false })
	tp(Vector3.new(2.2, 1.05, 0.14), 0, 1.95, 8.78, C.white, Enum.Material.SmoothPlastic,
		{ name = "PlateFront", query = false })
	tp(Vector3.new(2.2, 1.05, 0.14), 0, 1.95, -9.08, C.white, Enum.Material.SmoothPlastic,
		{ name = "PlateRear", query = false })
	-- ROUND 6 cab interior + livery wave (procedural, query=false)
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.16, 0.5, 11.4), sx * 3.42, 4.35, -2.8, Color3.fromRGB(238, 226, 198),
			Enum.Material.Metal, { name = "LiveryStripe", query = false })
		tp(Vector3.new(0.16, 0.42, 5.4), sx * 3.28, 3.15, 5.2, Color3.fromRGB(238, 226, 198),
			Enum.Material.Metal, { name = "LiveryCabStripe", query = false })
		for ci = -1, 1 do
			tp(Vector3.new(0.16, 0.55, 1.3), sx * 3.44, 2.75, -2.8 + ci * 2.6,
				Color3.fromRGB(40, 110, 200), Enum.Material.Metal,
				{ name = "LiveryChevron", query = false }, CFrame.Angles(math.rad(32), 0, 0))
		end
	end
	-- PW-SERVER modeled detail (funded by the removed cab interior,
	-- net part count down): REFILL STATION on both bed sides, so the
	-- stationary-refill verb reads at a glance -- outlet panel on the
	-- bed rail, red valve wheel, coiled fill hose, sight gauge with
	-- liquid level, drip tray. Decor query=false (never blocks spray
	-- LOS or walking); vibrant teal/orange/navy, textured metal panel.
	for _, sx in ipairs({ -1, 1 }) do
		tp(Vector3.new(0.28, 2.3, 3.0), sx * 3.42, 3.55, -0.7, Color3.fromRGB(20, 60, 110),
			Enum.Material.Metal, { name = "RefillPanel", query = false, tex = "metal" })
		tp(Vector3.new(0.34, 2.5, 3.2), sx * 3.36, 3.55, -0.7, Color3.fromRGB(0, 150, 160),
			Enum.Material.Metal, { name = "RefillPanelTrim", query = false })
		-- valve wheel: rim disc + hub + spokes, axis out from the panel
		tp(Vector3.new(0.32, 1.25, 1.25), sx * 3.78, 4.25, -1.55, Color3.fromRGB(220, 60, 50),
			Enum.Material.Metal, { name = "RefillValveWheel", shape = Enum.PartType.Cylinder, query = false },
			CFrame.Angles(0, 0, math.rad(90)))
		tp(Vector3.new(0.5, 0.42, 0.42), sx * 3.72, 4.25, -1.55, C.metal,
			Enum.Material.Metal, { name = "RefillValveHub", shape = Enum.PartType.Cylinder, query = false },
			CFrame.Angles(0, 0, math.rad(90)))
		for _, ang in ipairs({ 0, 60, 120 }) do
			tp(Vector3.new(0.14, 1.15, 0.2), sx * 3.86, 4.25, -1.55, Color3.fromRGB(160, 40, 36),
				Enum.Material.Metal, { name = "RefillValveSpoke", query = false },
				CFrame.Angles(math.rad(ang), 0, 0))
		end
		-- coiled fill hose: layered rubber discs + brass outlet nozzle
		for i = 0, 2 do
			tp(Vector3.new(0.3, 1.7 - i * 0.28, 1.7 - i * 0.28), sx * (3.62 + i * 0.16), 3.15, 0.15,
				Color3.fromRGB(36, 92, 140), Enum.Material.Rubber,
				{ name = "RefillHoseCoil", shape = Enum.PartType.Cylinder, query = false },
				CFrame.Angles(0, 0, math.rad(90)))
		end
		tp(Vector3.new(0.42, 0.85, 0.42), sx * 3.85, 2.35, 0.15, Color3.fromRGB(255, 170, 40),
			Enum.Material.Metal, { name = "RefillOutlet", shape = Enum.PartType.Cylinder, query = false })
		-- sight gauge: glass tube, liquid column, end caps
		tp(Vector3.new(0.3, 2.6, 0.3), sx * 3.62, 4.1, -2.45, Color3.fromRGB(150, 220, 250),
			Enum.Material.Glass, { name = "RefillSightTube", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
		tp(Vector3.new(0.2, 1.7, 0.2), sx * 3.62, 3.7, -2.45, Color3.fromRGB(64, 170, 230),
			Enum.Material.SmoothPlastic, { name = "RefillSightLiquid", shape = Enum.PartType.Cylinder, query = false })
		for _, gy in ipairs({ 2.75, 5.45 }) do
			tp(Vector3.new(0.48, 0.34, 0.48), sx * 3.62, gy, -2.45, C.metal,
				Enum.Material.Metal, { name = "RefillSightCap", shape = Enum.PartType.Cylinder, query = false })
		end
		-- drip tray under the outlet, on the bed edge
		tp(Vector3.new(1.15, 0.18, 2.2), sx * 3.15, 3.08, -0.2, Color3.fromRGB(52, 56, 64),
			Enum.Material.Metal, { name = "RefillDripTray", query = false, tex = "metal" })
		tp(Vector3.new(0.95, 0.1, 1.9), sx * 3.15, 3.2, -0.2, Color3.fromRGB(120, 205, 240),
			Enum.Material.Glass, { name = "RefillDripWater", query = false, transp = 0.3 })
	end
	-- PW detail: modeled wheel chocks (wedge + rubber tread ribs +
	-- reflective stripe) wedged at all four wheels -- the parked
	-- state reads physically, no sign needed. Inside the truck
	-- footprint, query/collide off: corridor-clear, never blocks
	-- walking, spray LOS, or the refill stand-beside spot.
	for _, wx in ipairs({ -3.15, 3.15 }) do
		for _, ch in ipairs({ { 7.55, 0 }, { -7.75, 180 } }) do
			tp(Vector3.new(1.35, 0.95, 1.5), wx, 0.48, ch[1],
				Color3.fromRGB(240, 170, 40), Enum.Material.Rubber,
				{ name = "WheelChock", wedge = true, query = false, shadow = true },
				CFrame.Angles(0, math.rad(ch[2]), 0))
			for rib = -1, 1 do
				tp(Vector3.new(1.42, 0.16, 0.22), wx, 0.62 + rib * 0.24,
					ch[1] + (ch[2] == 0 and -1 or 1) * (0.42 - rib * 0.18),
					Color3.fromRGB(36, 38, 44), Enum.Material.Rubber,
					{ name = "WheelChockTread", query = false })
			end
			tp(Vector3.new(1.42, 0.2, 0.1), wx, 0.32,
				ch[1] + (ch[2] == 0 and 0.72 or -0.72),
				Color3.fromRGB(250, 250, 245), Enum.Material.SmoothPlastic,
				{ name = "WheelChockStripe", query = false, refl = 0.45 })
		end
	end
	local refill = { pos = Vector3.new(pos.X, 2, pos.Z), on = true }
	table.insert(refillPoints, refill)
	-- HARD-DISABLED: never register, whatever driveOpts says.
	return refill, nil
end

-- DEAD CODE -- round-4 drive system, HARD-DISABLED Jan 1 2027
-- (Bobby: all vehicles decorative parked only). register/enter/
-- enterPassenger/toggle/togglePassenger/DriveInput all hard-return
-- before any prompt/seat/driver can exist; stateFor always reports
-- driving=false. Kept gated instead of excised to avoid destabilising
-- the 14k-line chunk; do not re-enable without Bobby reversing Jan 1.
-- (Historical design:) server-authoritative KINEMATIC arcade driving, deliberately not a
-- physics VehicleSeat: every world part in this game is anchored and
-- both hub/site are flat, so Heartbeat moves the anchored model along
-- a capped-speed bicycle model. That guarantees no flipping, no
-- wheelies, no falling through site slabs, and headless-harness
-- verifiability (enter -> DriveInput -> displacement -> exit). The
-- driver HRP is anchored in the cab and re-seated every step; exit
-- unanchors beside the truck. Collision is an overlap query against
-- collidable scenery (low curbs/roads/pads pass under, cones are
-- knock-through dressing, NPCs/players block). Bounds clamp the
-- truck inside the hub / its private site, so it can never drive
-- into another slot or break the teleport flow. Refill rides along.
do
	local MAX_F, MAX_R = 36, 14 -- studs/s caps (~25 mph / ~10 mph)
	local ACCEL, BRAKE, REV_ACCEL, DRAG, TURN = 24, 52, 16, 9, 0.95
	local KNOCK_THROUGH = { WorkCone = true, TrafficCone = true }

	local function originCF(entry)
		return CFrame.new(entry.pos) * CFrame.Angles(0, entry.yaw, 0)
			* CFrame.Angles(entry.pitch or 0, 0, entry.roll or 0)
	end

	local function applyTransform(entry)
		local origin = originCF(entry)
		for _, rec in ipairs(entry.parts) do
			if rec.part.Parent then rec.part.CFrame = origin * rec.localCF end
		end
		for _, rec in ipairs(entry.wheels) do
			if rec.part.Parent then
				rec.part.CFrame = origin * rec.localCF
					* CFrame.Angles(0, rec.front and -(entry.steerVis or 0) or 0, 0)
					* CFrame.Angles(entry.spin or 0, 0, 0)
			end
		end
		if entry.refill then
			entry.refill.pos = Vector3.new(entry.pos.X, 2, entry.pos.Z)
		end
		if entry == truck.hub then
			truck.pos, truck.driver = entry.pos, entry.driver
		end
		local driver = entry.driver
		local root = driver and driver.Character
			and driver.Character:FindFirstChild("HumanoidRootPart")
		if root then
			-- driver seat (local -1.6, cab front +Z); character
			-- forward is HRP -Z, so yaw + pi faces the truck front
			root.CFrame = origin * CFrame.new(-1.6, 4.95, 4.6)
				* CFrame.Angles(0, math.pi, 0)
		end
		local passenger = entry.passenger
		local proot = passenger and passenger.Character
			and passenger.Character:FindFirstChild("HumanoidRootPart")
		if proot then
			proot.CFrame = origin * CFrame.new(1.6, 4.95, 4.6)
				* CFrame.Angles(0, math.pi, 0)
		end
	end
	truck.applyTransform = applyTransform

	-- Overlap collision at a candidate pose. Headless stub returns {}
	-- (no physics), so harness displacement is unobstructed; the
	-- harness instead audits the drive corridor geometrically.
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
			local cf = CFrame.new(pos.X, 3, pos.Z) * CFrame.Angles(0, yaw, 0)
			return Workspace:GetPartBoundsInBox(cf,
				sizeOverride or Vector3.new(6.9, 6, 17.2), params)
		end)
		if not ok or type(parts) ~= "table" then return false end
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and not KNOCK_THROUGH[part.Name]
				and (part.Transparency or 0) < 0.55 then
				local top = part.Position.Y + part.Size.Y / 2
				local bottom = part.Position.Y - part.Size.Y / 2
				-- curbs/sidewalks/roads/pads pass under the chassis;
				-- wires/canopy/sign caps pass overhead
				if top > 1.7 and bottom < 8.4 then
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
	truck.blockedAt = blockedAt

	local function promptText(entry)
		if entry.prompt then
			entry.prompt.ActionText = "Parked truck"
			entry.prompt.ObjectText = entry.driver
				and ("Work truck - parked")
				or "Work truck - free refill"
		end
		if entry.passPrompt then
			entry.passPrompt.ActionText = "Parked truck"
			entry.passPrompt.ObjectText = entry.passenger
				and ("Parked truck - " .. entry.passenger.Name)
				or "Work truck - parked, free refill"
		end
	end

	function truck.register(model, pos, yaw, refill, opts)
		if true then return nil end -- HARD-DISABLED (Jan 1 2027): no entry, prompt, or seat is ever created; dead code below gated
		opts = opts or {}
		local entry = {
			model = model, pos = Vector3.new(pos.X, 0, pos.Z), yaw = yaw,
			homePos = Vector3.new(pos.X, 0, pos.Z), homeYaw = yaw,
			speed = 0, steerVis = 0, spin = 0, pitch = 0, roll = 0,
			throttle = 0, steer = 0, brake = false, driver = nil,
			refill = refill, bounds = opts.bounds, owner = opts.owner,
			instance = nil, parts = {}, wheels = {},
			lastInputAt = 0, stateAcc = 0, blockedToastAt = 0,
		}
		local inv = (CFrame.new(pos) * CFrame.Angles(0, yaw, 0)):Inverse()
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") then
				local localCF = inv * part.CFrame
				if part.Name == "TruckWheel" or part.Name == "TruckHub" then
					table.insert(entry.wheels, { part = part, localCF = localCF,
						front = localCF.Position.Z > 0 })
				else
					table.insert(entry.parts, { part = part, localCF = localCF })
				end
			end
		end
		-- cab-door prompt anchor rides with the model
		local anchor = P(model, Vector3.new(1, 1, 1),
			CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(-4.3, 3.2, 5.2),
			C.white, Enum.Material.SmoothPlastic,
			{ name = "TruckPromptAnchor", transp = 1, query = false })
		table.insert(entry.parts, { part = anchor,
			localCF = CFrame.new(-4.3, 3.2, 5.2) })
		entry.anchor = anchor
		entry.prompt = addPrompt(anchor, "Parked truck", "Work truck - free refill",
			function(player) truck.toggle(player, entry) end, 0.45)
		entry.idleSince = os.clock()
		if CONFIG.Vehicle.PassengerSeat then
			local panchor = P(model, Vector3.new(1, 1, 1),
				CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new(4.3, 3.2, 5.2),
				C.white, Enum.Material.SmoothPlastic,
				{ name = "TruckPassengerAnchor", transp = 1, query = false })
			table.insert(entry.parts, { part = panchor,
				localCF = CFrame.new(4.3, 3.2, 5.2) })
			entry.passPrompt = addPrompt(panchor, "Parked truck", "Work truck - parked, free refill",
				function(player) truck.togglePassenger(player, entry) end, 0.45)
		end
		pcall(function() model:SetAttribute("DriveableTruck", false) end)
		table.insert(truck.list, entry)
		if opts.hub then
			truck.hub = entry
			truck.pos, truck.driver = entry.pos, nil
		end
		return entry
	end

	function truck.enter(player, entry)
		if true then return false end -- HARD-DISABLED: parked decoration only (Jan 1 2027)
		if entry.dead or not entry.model or not entry.model.Parent then
			return false -- stale prompt from a torn-down site
		end
		if truck.byPlayer[player] then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		if entry.driver then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		if entry.owner and entry.owner ~= player
			and not (entry.instance and entry.instance.members
				and entry.instance.members[player]) then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - entry.pos).Magnitude > 18 then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		if math.abs(entry.speed) > 2 then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		entry.driver = player
		entry.autoReturn = false
		truck.byPlayer[player] = entry
		entry.throttle, entry.steer, entry.brake = 0, 0, false
		entry.lastInputAt = os.clock()
		pcall(function() hum:UnequipTools() end)
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			entry.diedConn = hum.Died:Connect(function()
				truck.exit(player, false, true)
			end)
		end
		promptText(entry)
		applyTransform(entry)
		if toast then
			toast(player, "Parked truck - refill standing beside it. "
				.. "Refill is automatic.")
		end
		if broadcastState then broadcastState() end
		return true
	end

	function truck.exit(player, place, force)
		local entry = truck.byPlayer[player]
		if not entry then return false end
		local isPassenger = entry.passenger == player
		if not force and math.abs(entry.speed) > 6 then
			if toast and os.clock() - (entry.exitToastAt or -9) > 2.5 then
				entry.exitToastAt = os.clock()
				toast(player, "Brake to a stop first (S / Space), then exit.")
			end
			return false
		end
		truck.byPlayer[player] = nil
		if isPassenger then
			entry.passenger = nil
			if entry.passDiedConn then
				pcall(function() entry.passDiedConn:Disconnect() end)
				entry.passDiedConn = nil
			end
		else
			entry.driver = nil
			entry.throttle, entry.steer, entry.brake = 0, 0, false
			entry.idleSince = os.clock()
			if entry.diedConn then
				pcall(function() entry.diedConn:Disconnect() end)
				entry.diedConn = nil
			end
		end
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
			-- driver door first, then passenger side, rear, front;
			-- first spot that is in-bounds and not inside scenery
			local cy, sy = math.cos(entry.yaw), math.sin(entry.yaw)
			local placed = false
			local offs = isPassenger and { { 5.8, 5.2 }, { -5.8, 5.2 }, { 0, -11.5 }, { 0, 11.5 } }
				or { { -5.8, 5.2 }, { 5.8, 5.2 }, { 0, -11.5 }, { 0, 11.5 } }
			for _, off in ipairs(offs) do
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
					placed = true
					break
				end
			end
			if not placed then
				-- round 5: boxed in on every side -- drop from the
				-- cab roof instead of stranding the driver in the seat
				root.CFrame = CFrame.new(entry.pos.X, 11, entry.pos.Z)
					* CFrame.Angles(0, entry.yaw + math.pi, 0)
				pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
			end
		end
		applyTransform(entry)
		if broadcastState then broadcastState() end
		return true
	end

	function truck.toggle(player, entry)
		if true then return end -- HARD-DISABLED: parked decoration only (Jan 1 2027)
		-- round 5 adversarial: enter/exit spam (prompt + EXIT button)
		-- broadcast state to everyone each flip; cap flips per player
		entry.toggleAt = entry.toggleAt or {}
		if os.clock() - (entry.toggleAt[player] or -9) < 0.7 then return end
		entry.toggleAt[player] = os.clock()
		if entry.driver == player then
			truck.exit(player, true, false)
		elseif entry.driver then
			if toast then toast(player, "Trucks are parked decoration.") end
		else
			truck.enter(player, entry)
		end
	end

	function truck.enterPassenger(player, entry)
		if true then return false end -- HARD-DISABLED: no rideable seat (Jan 1 2027)
		if entry.dead or not entry.model or not entry.model.Parent then return false end
		if truck.byPlayer[player] then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		if entry.passenger then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		if entry.owner and entry.owner ~= player
			and not (entry.instance and entry.instance.members
				and entry.instance.members[player]) then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 then return false end
		if (root.Position - entry.pos).Magnitude > 18 then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		if math.abs(entry.speed) > 6 then
			if toast then toast(player, "Trucks are parked decoration.") end
			return false
		end
		entry.passenger = player
		entry.autoReturn = false
		truck.byPlayer[player] = entry
		pcall(function() hum:UnequipTools() end)
		pcall(function() hum.Sit = true end)
		pcall(function() hum.AutoRotate = false end)
		pcall(function() hum.WalkSpeed = 0 end)
		root.Anchored = true
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
		pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
		if hum.Died then
			entry.passDiedConn = hum.Died:Connect(function()
				truck.exit(player, false, true)
			end)
		end
		promptText(entry)
		applyTransform(entry)
		if toast then toast(player, "Trucks are parked decoration.") end
		if broadcastState then broadcastState() end
		return true
	end

	function truck.togglePassenger(player, entry)
		if true then return end -- HARD-DISABLED: no rideable seat (Jan 1 2027)
		entry.toggleAt = entry.toggleAt or {}
		if os.clock() - (entry.toggleAt[player] or -9) < 0.7 then return end
		entry.toggleAt[player] = os.clock()
		if entry.passenger == player then
			truck.exit(player, true, false)
		elseif entry.passenger then
			if toast then toast(player, "Trucks are parked decoration.") end
		else
			truck.enterPassenger(player, entry)
		end
	end

	function truck.unregister(entry)
		if not entry then return end
		if entry.driver then truck.exit(entry.driver, false, true) end
		if entry.passenger then truck.exit(entry.passenger, false, true) end
		entry.dead = true
		for i = #truck.list, 1, -1 do
			if truck.list[i] == entry then table.remove(truck.list, i) end
		end
		if truck.hub == entry then truck.hub = nil end
	end

	-- StateUpdate truck field: parked-truck refill marker pos only.
	-- driving/role/speed are hard-coded parked values (Jan 1 2027),
	-- so even a stale client can never show a drive HUD from this.
	function truck.stateFor(player, d)
		local entry = (d and d.job and d.job.truck) or truck.hub
		if entry and entry.pos then
			return { x = entry.pos.X, z = entry.pos.Z,
				driving = false, speed = 0 }
		end
		return { x = truck.pos.X, z = truck.pos.Z, driving = false, speed = 0 }
	end

	local function step(entry, dt)
		if entry.dead then return end
		if entry.driver then
			local char = entry.driver.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				truck.exit(entry.driver, false, true)
				return
			end
			if os.clock() - entry.lastInputAt > 0.7 then
				-- input stream died (focus loss / disconnect): coast
				entry.throttle, entry.steer, entry.brake = 0, 0, false
			end
		elseif entry.autoReturn and not entry.passenger then
			-- round 6 auto-return (hub truck, OFF default): drive
			-- home at capped speed; any occupant cancels (enter).
			local dx, dz = entry.homePos.X - entry.pos.X, entry.homePos.Z - entry.pos.Z
			local dist = math.sqrt(dx * dx + dz * dz)
			if dist < 2.5 then
				entry.pos, entry.yaw, entry.speed = entry.homePos, entry.homeYaw, 0
				entry.autoReturn = false
				entry.idleSince = os.clock()
				entry.throttle, entry.steer, entry.brake = 0, 0, false
				applyTransform(entry)
				return
			end
			local wantYaw = math.atan2(dx, dz)
			local dyaw = wantYaw - entry.yaw
			while dyaw > math.pi do dyaw -= math.pi * 2 end
			while dyaw < -math.pi do dyaw += math.pi * 2 end
			entry.steer = math.clamp(-dyaw * 1.6, -1, 1)
			entry.throttle = math.abs(dyaw) > 1.2 and 0.25 or 0.45
			if entry.speed > 12 then entry.throttle = 0 end
			entry.brake = false
			entry.lastInputAt = os.clock()
		else
			-- round 5: handbrake -- an exited truck stops where it
			-- was left instead of rolling driverless into the street
			entry.throttle, entry.steer = 0, 0
			entry.brake = math.abs(entry.speed) > 0.05
		end
		if entry.passenger then
			local pchar = entry.passenger.Character
			local proot = pchar and pchar:FindFirstChild("HumanoidRootPart")
			local phum = pchar and pchar:FindFirstChildOfClass("Humanoid")
			if not proot or not phum or phum.Health <= 0 then
				truck.exit(entry.passenger, false, true)
			end
		end
		local prevSpeed = entry.speed
		if entry.brake then
			local dec = BRAKE * dt
			entry.speed = entry.speed > 0 and math.max(0, entry.speed - dec)
				or math.min(0, entry.speed + dec)
		elseif entry.throttle > 0 then
			local rate = entry.speed < 0 and BRAKE or ACCEL
			entry.speed = math.min(MAX_F, entry.speed + rate * entry.throttle * dt)
		elseif entry.throttle < 0 then
			if entry.speed > 0.5 then
				entry.speed = math.max(0, entry.speed - BRAKE * -entry.throttle * dt)
			else
				entry.speed = math.max(-MAX_R,
					entry.speed + REV_ACCEL * entry.throttle * dt)
			end
		else
			local dec = DRAG * dt
			entry.speed = entry.speed > 0 and math.max(0, entry.speed - dec)
				or math.min(0, entry.speed + dec)
			if math.abs(entry.speed) < 0.15 then entry.speed = 0 end
		end
		-- smoothed visual steer; effective steer drives the yaw so
		-- turn-in is progressive, never a snap spin
		local steerTarget = entry.steer * 0.52
		entry.steerVis += (steerTarget - entry.steerVis)
			* math.clamp(dt * 8, 0, 1)
		local moved = 0
		if entry.speed ~= 0 then
			local effSteer = entry.steerVis / 0.52
			local turnFactor = math.clamp(math.abs(entry.speed) / 9, 0, 1)
				* (1 - 0.42 * math.clamp(math.abs(entry.speed) / MAX_F, 0, 1))
			local yawDelta = -effSteer * TURN * turnFactor
				* (entry.speed >= 0 and 1 or -1) * dt
			local candYaw = entry.yaw + yawDelta
			local fwd = Vector3.new(math.sin(candYaw), 0, math.cos(candYaw))
			local candPos = entry.pos + fwd * (entry.speed * dt)
			-- bounds clamp (hub / private site): the truck can never
			-- leave its slab, reach another slot, or break teleports
			local b = entry.bounds
			if b then
				local hx = math.abs(math.sin(candYaw)) * 8.8
					+ math.abs(math.cos(candYaw)) * 3.8
				local hz = math.abs(math.cos(candYaw)) * 8.8
					+ math.abs(math.sin(candYaw)) * 3.8
				candPos = Vector3.new(
					math.clamp(candPos.X, b[1] + hx, b[3] - hx), 0,
					math.clamp(candPos.Z, b[2] + hz, b[4] - hz))
			end
			if not blockedAt(entry, entry.pos, entry.yaw)
				and blockedAt(entry, candPos, candYaw) then
				-- slide: translation without yaw, else yaw without
				-- translation (steer clear), else full stop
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
						and os.clock() - entry.blockedToastAt > 4 then
						entry.blockedToastAt = os.clock()
						toast(entry.driver,
							"Parked truck.")
					end
				end
			end
			moved = (candPos - entry.pos).Magnitude
				* (entry.speed >= 0 and 1 or -1)
			entry.pos, entry.yaw = candPos, candYaw
			entry.spin += moved / 1.55
		end
		-- subtle body pitch/roll only (kinematic: never flips)
		local accel = (entry.speed - prevSpeed) / math.max(dt, 0.001)
		local pitchT = math.clamp(-accel * 0.0009, -0.035, 0.035)
		local rollT = math.clamp((entry.steerVis / 0.52)
			* math.clamp(math.abs(entry.speed) / MAX_F, 0, 1) * 0.045,
			-0.05, 0.05)
		local blend = math.clamp(dt * 6, 0, 1)
		entry.pitch += (pitchT - entry.pitch) * blend
		entry.roll += (rollT - entry.roll) * blend
		applyTransform(entry)
		if entry.driver or entry.passenger then
			entry.stateAcc += dt
			if entry.stateAcc >= 0.5 then
				entry.stateAcc = 0
				if truck.sendState then
					if entry.driver then truck.sendState(entry.driver) end
					if entry.passenger then truck.sendState(entry.passenger) end
				end
			end
		end
	end

	RunService.Heartbeat:Connect(function(dt)
		dt = tonumber(dt) or 0.016
		if dt ~= dt or dt == math.huge or dt <= 0 then dt = 0.016 end
		if dt > 0.25 then dt = 0.25 end
		-- substep so a lag spike / harness round can never tunnel
		-- the truck through a fence in one integration step
		local steps = math.max(1, math.ceil(dt / 0.034))
		local sub = dt / steps
		local snapshot = {}
		for _, entry in ipairs(truck.list) do table.insert(snapshot, entry) end
		for _, entry in ipairs(snapshot) do
			if entry == truck.hub and CONFIG.Vehicle.AutoReturnSeconds > 0
				and not entry.driver and not entry.passenger and not entry.autoReturn
				and entry.speed == 0 and entry.idleSince
				and os.clock() - entry.idleSince >= CONFIG.Vehicle.AutoReturnSeconds
				and (entry.pos - entry.homePos).Magnitude > 6 then
				entry.autoReturn = true
			end
			if entry.driver or entry.passenger or entry.autoReturn or entry.speed ~= 0 then
				for _ = 1, steps do step(entry, sub) end
			end
		end
	end)

	R.DriveInput.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		if true then return end -- HARD-DISABLED no-op: trucks are parked decoration (Jan 1 2027)
		local entry = truck.byPlayer[player]
		if not entry then return end
		if entry.passenger == player and action ~= "exit" then return end -- no controls
		if action == "exit" then
			entry.toggleAt = entry.toggleAt or {}
			if os.clock() - (entry.toggleAt[player] or -9) < 0.7 then return end
			entry.toggleAt[player] = os.clock()
			truck.exit(player, true, false)
			return
		end
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not throttle or throttle ~= throttle or throttle == math.huge or throttle == -math.huge then throttle = 0 end
		if not steer or steer ~= steer or steer == math.huge or steer == -math.huge then steer = 0 end
		entry.throttle = math.clamp(throttle, -1, 1)
		entry.steer = math.clamp(steer, -1, 1)
		entry.brake = brake == true
		entry.lastInputAt = os.clock()
	end)
end


---------------------------------------------------------------- JOB LOTS
-- Lot space (template-local coords; lots build at instance OFF, dirt specs translate by the same OFF): a = studs along the street from house center (world x = cx + a),
-- b = studs toward the street from house center (world z = cz + fz * b).
-- fz = front direction (-1 south row, +1 north row); gs = garage side sign.
local LOT_SPECS = {
	maple = { cx = -88, cz = 58, fz = -1, gs = -1, w = 30, d = 26, h = 13, porch = true, kind = "dog_garden",
		fence = Color3.fromRGB(168, 132, 96), shed = Color3.fromRGB(120, 140, 110) },
	blue = { cx = -88, cz = -58, fz = 1, gs = 1, w = 30, d = 26, h = 13, porch = false, kind = "court",
		fence = Color3.fromRGB(190, 184, 172), shed = Color3.fromRGB(104, 122, 152),
		patio = { a = 6, b = -19, w = 16, h = 10 } },
	brick = { cx = -28, cz = 58, fz = -1, gs = -1, w = 30, d = 26, h = 13, porch = true, kind = "pool",
		fence = Color3.fromRGB(150, 110, 80), shed = Color3.fromRGB(160, 120, 90),
		patio = { a = 2, b = -19, w = 16, h = 10 } },
	green = { cx = -28, cz = -58, fz = 1, gs = 1, w = 30, d = 26, h = 13, porch = false, kind = "greenhouse",
		fence = Color3.fromRGB(138, 150, 124), shed = Color3.fromRGB(126, 144, 118) },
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
	-- WAVE5: plank lines wider/darker + two protruding rails so the
	-- panel reads as built boards at eye level, not one flat slab
	-- (arrival-eye critique: fence filled the frame as plain brown).
	local planks = math.floor(len / 1.9)
	for i = 1, planks do
		local t = i / (planks + 1)
		local x, z = lotXZ(spec, a1 + (a2 - a1) * t, b1 + (b2 - b1) * t)
		local dark = Color3.new(color.R * 0.58, color.G * 0.58, color.B * 0.58)
		if math.abs(a2 - a1) > math.abs(b2 - b1) then
			box(parent, x, 2.3, z, 0.24, 4.6, 0.5, dark, Enum.Material.Wood, 0, { name = "FencePlankLine", query = false })
		else
			box(parent, x, 2.3, z, 0.5, 4.6, 0.24, dark, Enum.Material.Wood, 0, { name = "FencePlankLine", query = false })
		end
	end
	for i = 0, segs - 1 do
		local t0, t1 = i / segs, (i + 1) / segs
		local ma, mb = a1 + (a2 - a1) * (t0 + t1) / 2, b1 + (b2 - b1) * (t0 + t1) / 2
		local x, z = lotXZ(spec, ma, mb)
		local segLen = len / segs
		local railC = Color3.new(color.R * 0.82, color.G * 0.82, color.B * 0.82)
		for _, ry in ipairs({ 1.25, 3.55 }) do
			if math.abs(a2 - a1) > math.abs(b2 - b1) then
				box(parent, x, ry, z, segLen, 0.34, 0.52, railC, Enum.Material.WoodPlanks, 0, { name = "FenceRail", query = false })
			else
				box(parent, x, ry, z, 0.52, 0.34, segLen, railC, Enum.Material.WoodPlanks, 0, { name = "FenceRail", query = false })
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
		LP(parent, base, 0, ry, 0, 0.28, 0.5, len, color or C.wood, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "Rail", collide = true })
	end
	local n = math.max(1, math.floor(len / 9))
	for i = 0, n do
		local lz = -len / 2 + len * i / n
		LP(parent, base, 0, 2.1, lz, 0.55, 4.2, 0.55, C.woodDark, Enum.Material.WoodPlanks,
			0, 0, 0, { name = "RailPost", collide = true, shadow = true })
		LP(parent, base, 0, 4.4, lz, 0.85, 0.4, 0.85, C.woodDark, Enum.Material.WoodPlanks,
			0, 0, 0, { name = "PostCap", mesh = "cone", query = false })
	end
end

---------------------------------------------------------------- V9 DETAIL LAYER
-- v9 continues the v8 detail loop on the thinner areas: shop interior,
-- enterable screened-patio + open garage-bay interiors on BIG house
-- jobs (washable Extras surfaces), mansion/storefront/farm dressing to
-- Maple standard, non-Maple parity dressing, built-out hub lots
-- (garage/showroom/training), truck detail. All procedural parts /
-- materials / SurfaceGuis -- no uploaded textures or asset IDs.
-- Screen/glass panels are query=false + non-colliding so spray and
-- movement pass; furniture collides only where it should block.

local V9 = {
	cream = Color3.fromRGB(238, 230, 214), sage = Color3.fromRGB(140, 164, 138),
	terra = Color3.fromRGB(214, 116, 78), navy = Color3.fromRGB(44, 84, 132),
	rust = Color3.fromRGB(192, 92, 58), olive = Color3.fromRGB(116, 146, 76),
	sand = Color3.fromRGB(238, 206, 156), charcoal = Color3.fromRGB(52, 54, 58),
	teal = Color3.fromRGB(36, 140, 138), mustard = Color3.fromRGB(232, 176, 72),
}

-- Small furniture/props in a local frame (front = local -Z).
local function v9Sofa(parent, base, w, color)
	LP(parent, base, 0, 1.15, 0, w, 1.1, 2.6, color, Enum.Material.Fabric, 0, 0, 0,
		{ name = "SofaSeat", collide = true, shadow = true })
	LP(parent, base, 0, 2.6, 1.15, w, 2.2, 0.7, color, Enum.Material.Fabric, -8, 0, 0,
		{ name = "SofaBack", shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		LP(parent, base, sx * (w / 2 - 0.45), 2.0, 0, 0.9, 1.9, 2.7, color, Enum.Material.Fabric, 0, 0, 0,
			{ name = "SofaArm", shadow = true })
		LP(parent, base, sx * w / 4, 1.95, 0.55, w / 2 - 1.1, 0.55, 1.5,
			Color3.new(color.R * 1.12, color.G * 1.12, color.B * 1.12), Enum.Material.Fabric, -10, 0, 0,
			{ name = "SofaCushion", query = false })
	end
	LP(parent, base, -w / 4, 2.5, 0.75, 1.5, 1.5, 0.45, V9.mustard, Enum.Material.Fabric, -12, 0, 8,
		{ name = "ThrowPillow", query = false })
	LP(parent, base, w / 4, 2.5, 0.75, 1.5, 1.5, 0.45, V9.terra, Enum.Material.Fabric, -12, 0, -8,
		{ name = "ThrowPillow", query = false })
end

local function v9Chair(parent, base, color)
	LP(parent, base, 0, 1.5, 0, 2.0, 0.35, 2.0, color, Enum.Material.Fabric, 0, 0, 0,
		{ name = "ChairSeat", collide = true, shadow = true })
	LP(parent, base, 0, 3.0, 0.95, 2.0, 2.8, 0.35, color, Enum.Material.Fabric, -7, 0, 0,
		{ name = "ChairBack", shadow = true })
	for _, sx in ipairs({ -0.8, 0.8 }) do
		for _, sz in ipairs({ -0.8, 0.8 }) do
			LP(parent, base, sx, 0.7, sz, 0.28, 1.4, 0.28, C.woodDark, Enum.Material.Wood, 0, 0, 0,
				{ name = "ChairLeg" })
		end
	end
end

local function v9Table(parent, base, w, d, topC)
	LP(parent, base, 0, 2.05, 0, w, 0.35, d, topC or C.wood, Enum.Material.WoodPlanks, 0, 0, 0,
		{ name = "TableTop", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			LP(parent, base, sx * (w / 2 - 0.4), 0.95, sz * (d / 2 - 0.4), 0.35, 1.9, 0.35,
				C.woodDark, Enum.Material.Wood, 0, 0, 0, { name = "TableLeg" })
		end
	end
end

local function v9Plant(parent, x, z, s, potC)
	s = s or 1
	P(parent, Vector3.new(1.5 * s, 1.7 * s, 1.7 * s), CFrame.new(x, 0.75 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
		potC or V9.terra, Enum.Material.Brick, { name = "PlantPot", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(parent, Vector3.new(0.28 * s, 1.8 * s, 0.28 * s), CFrame.new(x, 2.2 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.trunk, Enum.Material.Wood, { name = "PlantStem", shape = Enum.PartType.Cylinder, query = false })
	local greens = { C.leaf, C.leafDark, Color3.fromRGB(84, 140, 76) }
	for i = 0, 5 do
		local ang = i / 6 * math.pi * 2
		P(parent, Vector3.new(1.5 * s, 0.85 * s, 1.5 * s),
			CFrame.new(x + math.cos(ang) * 0.75 * s, (3.3 + (i % 2) * 0.55) * s, z + math.sin(ang) * 0.75 * s),
			greens[i % 3 + 1], Enum.Material.Grass, { name = "PlantLeaf", shape = Enum.PartType.Ball, query = false, shadow = true })
	end
	P(parent, Vector3.new(1.7 * s, 1.1 * s, 1.7 * s), CFrame.new(x, 4.1 * s, z),
		greens[1], Enum.Material.Grass, { name = "PlantTop", shape = Enum.PartType.Ball, query = false, shadow = true })
end

local function v9FloorLamp(parent, x, z)
	P(parent, Vector3.new(0.35, 1.5, 1.5), CFrame.new(x, 0.18, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "LampBase", shape = Enum.PartType.Cylinder, collide = true })
	P(parent, Vector3.new(4.6, 0.22, 0.22), CFrame.new(x, 2.5, z) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "LampPole", shape = Enum.PartType.Cylinder, query = false })
	P(parent, Vector3.new(1.9, 1.7, 1.9), CFrame.new(x, 5.2, z),
		Color3.fromRGB(246, 232, 198), Enum.Material.Fabric, { name = "LampShade", mesh = "cone", query = false })
	CONFIG.pointLight(box(parent, x, 4.9, z, 0.4, 0.4, 0.4, Color3.fromRGB(255, 244, 214),
		Enum.Material.Glass, 0, { name = "LampBulb", query = false, transp = 0.3 }), Color3.fromRGB(255, 238, 205), 0.55, 16)
end

local function v9Rug(parent, x, z, w, d, color, yaw)
	box(parent, x, 0.66, z, w, 0.1, d, color, Enum.Material.Fabric, yaw or 0, { name = "Rug", query = false })
	box(parent, x, 0.72, z, w - 1.4, 0.06, d - 1.4,
		Color3.new(color.R * 1.18, color.G * 1.18, color.B * 1.18), Enum.Material.Fabric, yaw or 0,
		{ name = "RugInner", query = false })
end

-- Shelf unit with stocked rows (bottles/boxes/cans), front = local -Z.
local function v9Shelf(parent, base, w, levels, frameC, seed)
	local r = Random.new(seed or 99)
	local cols = { Color3.fromRGB(210, 90, 70), Color3.fromRGB(80, 140, 190), Color3.fromRGB(240, 200, 90),
		Color3.fromRGB(110, 170, 110), Color3.fromRGB(235, 235, 240), Color3.fromRGB(170, 110, 180) }
	LP(parent, base, 0, 3.6, 0.75, w, 7.2, 0.35, frameC, Enum.Material.Wood, 0, 0, 0,
		{ name = "ShelfBack", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		LP(parent, base, sx * (w / 2 - 0.2), 3.6, 0, 0.4, 7.2, 1.9, frameC, Enum.Material.Wood, 0, 0, 0,
			{ name = "ShelfSide", shadow = true })
	end
	LP(parent, base, 0, 7.35, 0, w + 0.4, 0.35, 2.1, frameC, Enum.Material.Wood, 0, 0, 0,
		{ name = "ShelfTop", shadow = true })
	for lvl = 0, levels - 1 do
		local y = 0.7 + lvl * 1.85
		LP(parent, base, 0, y, 0, w, 0.28, 1.9, C.wood, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "ShelfBoard" })
		local n = math.floor(w / 1.35)
		for i = 0, n - 1 do
			if r:NextNumber() < 0.78 then
				local ix = -w / 2 + 0.85 + i * 1.35
				local c = cols[r:NextInteger(1, #cols)]
				if r:NextNumber() < 0.55 then -- bottle: body + neck + cap
					LP(parent, base, ix, y + 0.75, r:NextNumber(-0.3, 0.25), 0.72, 1.2, 0.72, c,
						Enum.Material.SmoothPlastic, 0, 0, 90, { name = "ShelfBottle", shape = Enum.PartType.Cylinder, query = false })
					LP(parent, base, ix, y + 1.5, 0, 0.3, 0.4, 0.3, C.white,
						Enum.Material.SmoothPlastic, 0, 0, 0, { name = "BottleCap", query = false })
					LP(parent, base, ix, y + 1.72, -0.28, 0.24, 0.22, 0.85, C.black,
						Enum.Material.SmoothPlastic, 0, 0, 0, { name = "SprayerHead", query = false })
					LP(parent, base, ix, y + 1.45, -0.62, 0.16, 0.5, 0.16, C.black,
						Enum.Material.SmoothPlastic, -18, 0, 0, { name = "SprayerTrigger", query = false })
					LP(parent, base, ix, y + 0.75, -0.34, 0.6, 0.55, 0.1, C.white,
						Enum.Material.SmoothPlastic, 0, 0, 0, { name = "BottleLabel", query = false })
				else -- detergent can: body + lid + label band, not a bare block
					local cz2 = r:NextNumber(-0.3, 0.25)
					LP(parent, base, ix, y + 0.7, cz2, 0.9, 1.15, 0.9, c,
						Enum.Material.Metal, 0, 0, 90, { name = "ShelfCan", shape = Enum.PartType.Cylinder, query = false })
					LP(parent, base, ix, y + 1.32, cz2, 0.94, 0.14, 0.94, C.metal,
						Enum.Material.Metal, 0, 0, 90, { name = "CanLid", shape = Enum.PartType.Cylinder, query = false })
					LP(parent, base, ix, y + 0.7, cz2 - 0.46, 0.62, 0.55, 0.08, C.white,
						Enum.Material.SmoothPlastic, 0, 0, 0, { name = "CanLabel", query = false })
				end
			end
		end
	end
end

-- Pegboard tool wall: board + hanging wands/tools, front = local -Z.
local function v9ToolWall(parent, base, w)
	LP(parent, base, 0, 4.4, 0.3, w, 6.4, 0.3, Color3.fromRGB(150, 118, 84), Enum.Material.WoodPlanks, 0, 0, 0,
		{ name = "Pegboard", shadow = true })
	for i = 0, math.floor(w / 1.6) do -- peg holes read as texture rows
		LP(parent, base, -w / 2 + 0.8 + i * 1.6, 6.9, 0.12, 0.16, 0.16, 0.1, C.woodDark,
			Enum.Material.Wood, 0, 0, 0, { name = "PegHole", query = false })
	end
	local cols = { Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
		Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120), Color3.fromRGB(250, 210, 60) }
	local n = math.floor(w / 2.6)
	for i = 0, n - 1 do
		local ix = -w / 2 + 1.6 + i * 2.6
		LP(parent, base, ix, 4.6, -0.25, 0.32, 3.6, 0.32, cols[i % #cols + 1], Enum.Material.Metal, 0, 0, 7,
			{ name = "HangingWand", shape = Enum.PartType.Cylinder, query = false })
		LP(parent, base, ix + 0.45, 6.15, -0.25, 0.85, 1.0, 0.85, cols[i % #cols + 1], Enum.Material.Metal, 0, 0, 0,
			{ name = "WandTip", mesh = "cone", query = false })
		LP(parent, base, ix - 0.7, 3.1, -0.2, 0.9, 1.5, 0.5, C.red, Enum.Material.Metal, 0, 0, 0,
			{ name = "ToolBox", query = false })
	end
end

-- String lights: sagging spans with warm bulbs (visual only, no light
-- instances except where a lamp already provides one).
local function v9StringLights(parent, x1, y1, z1, x2, y2, z2, bulbs)
	for i = 0, bulbs do
		local t = i / bulbs
		local x = x1 + (x2 - x1) * t
		local z = z1 + (z2 - z1) * t
		local y = y1 + (y2 - y1) * t - math.sin(t * math.pi) * 0.85
		if i < bulbs then
			local t2 = (i + 1) / bulbs
			local mx = x1 + (x2 - x1) * (t + t2) / 2
			local mz = z1 + (z2 - z1) * (t + t2) / 2
			local my = y1 + (y2 - y1) * (t + t2) / 2 - math.sin((t + t2) / 2 * math.pi) * 0.85
			local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2) / bulbs
			P(parent, Vector3.new(len, 0.07, 0.07),
				CFrame.lookAt(Vector3.new(mx, my + 0.22, mz), Vector3.new(x2, y2, z2)) * CFrame.Angles(0, math.rad(90), 0),
				C.black, Enum.Material.SmoothPlastic, { name = "StringWire", shape = Enum.PartType.Cylinder, query = false })
		end
		P(parent, Vector3.new(0.42, 0.55, 0.42), CFrame.new(x, y, z),
			Color3.fromRGB(255, 226, 170), Enum.Material.Glass,
			{ name = "StringBulb", shape = Enum.PartType.Ball, query = false, transp = 0.15 })
	end
end

local function v9Barrel(parent, x, z, color)
	P(parent, Vector3.new(2.9, 2.3, 2.3), CFrame.new(x, 1.45, z) * CFrame.Angles(0, 0, math.rad(90)),
		color, Enum.Material.Metal, { name = "Barrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for _, ry in ipairs({ 0.7, 1.45, 2.2 }) do
		P(parent, Vector3.new(0.32, 2.45, 2.45), CFrame.new(x, ry, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.new(color.R * 0.75, color.G * 0.75, color.B * 0.75), Enum.Material.Metal,
			{ name = "BarrelRib", shape = Enum.PartType.Cylinder, query = false })
	end
end

local function v9TireStack(parent, x, z, n)
	for i = 0, n - 1 do
		P(parent, Vector3.new(1.05, 3.0, 3.0), CFrame.new(x, 0.6 + i * 1.08, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(30, 30, 34), Enum.Material.Rubber,
			{ name = "Tire", shape = Enum.PartType.Cylinder, collide = i == 0, shadow = true })
		P(parent, Vector3.new(1.1, 1.35, 1.35), CFrame.new(x, 0.6 + i * 1.08, z) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "TireHub", shape = Enum.PartType.Cylinder, query = false })
	end
end

local function v9Crate(parent, x, y, z, s, yaw)
	box(parent, x, y, z, s, s * 0.82, s, C.wood, Enum.Material.WoodPlanks, yaw or 0,
		{ name = "Crate", collide = true, shadow = true })
	box(parent, x, y + s * 0.2, z, s + 0.14, 0.32, s + 0.14, C.woodDark, Enum.Material.Wood, yaw or 0,
		{ name = "CrateBand", query = false })
	box(parent, x, y - s * 0.28, z, s + 0.14, 0.32, s + 0.14, C.woodDark, Enum.Material.Wood, yaw or 0,
		{ name = "CrateBand", query = false })
end

-- Modeled pressure-washer unit: frame, finned motor, pump, wheels,
-- handle, hose coil, clipped wand, detergent tank, gauge. Front = -Z
-- (wand/label face the approach). ~24 parts, query off except body.
function CONFIG.v9WasherUnit(parent, base, color) -- on CONFIG: 200-local cap
	local m = model(parent, "WasherUnit")
	local dark = Color3.fromRGB(34, 38, 44)
	LP(m, base, 0, 1.55, 0, 2.5, 2.1, 3.1, color, Enum.Material.Metal, 0, 0, 0,
		{ name = "WasherBody", collide = true, shadow = true })
	LP(m, base, 0, 2.75, 0.35, 2.0, 0.5, 2.2, dark, Enum.Material.Metal, 0, 0, 0, { name = "WasherTop", shadow = true })
	for i = -2, 2 do -- motor cooling fins
		LP(m, base, i * 0.42, 2.05, -1.62, 0.16, 1.5, 0.14, dark, Enum.Material.Metal, 0, 0, 0, { query = false })
	end
	LP(m, base, 0, 1.15, -1.68, 1.5, 0.85, 0.18, C.white, Enum.Material.SmoothPlastic, 0, 0, 0,
		{ name = "WasherLabel", query = false })
	LP(m, base, -0.45, 2.15, -1.7, 0.16, 0.55, 0.55, C.yellow, Enum.Material.Metal, 0, 90, 0,
		{ name = "WasherGauge", shape = Enum.PartType.Cylinder, query = false })
	LP(m, base, 0.55, 2.15, -1.68, 0.2, 0.34, 0.34, C.red, Enum.Material.SmoothPlastic, 0, 90, 0,
		{ name = "WasherDial", shape = Enum.PartType.Cylinder, query = false })
	for _, sx in ipairs({ -1, 1 }) do -- wheels + hubs + frame rails + handle uprights
		LP(m, base, sx * 1.45, 0.85, 0.9, 0.5, 1.7, 1.7, dark, Enum.Material.Rubber, 0, 0, 0,
			{ name = "WasherWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		LP(m, base, sx * 1.72, 0.85, 0.9, 0.18, 0.8, 0.8, C.metal, Enum.Material.Metal, 0, 0, 0,
			{ name = "WasherHub", shape = Enum.PartType.Cylinder, query = false })
		LP(m, base, sx * 1.15, 0.45, -0.4, 0.22, 0.22, 3.4, dark, Enum.Material.Metal, 0, 0, 0, { query = false })
		LP(m, base, sx * 1.05, 3.1, 1.55, 0.2, 2.4, 0.2, dark, Enum.Material.Metal, 18, 0, 0, { query = false })
		LP(m, base, sx * 0.95, 0.35, -1.35, 0.5, 0.7, 0.5, dark, Enum.Material.Rubber, 0, 0, 0, { query = false })
	end
	LP(m, base, 0, 4.15, 1.95, 2.3, 0.28, 0.28, dark, Enum.Material.Rubber, 0, 0, 0,
		{ name = "WasherHandle", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 2 do -- hose coil rings on the back
		LP(m, base, 0, 2.5, 1.78 + i * 0.22, 0.2, 1.9 - i * 0.28, 1.9 - i * 0.28,
			Color3.fromRGB(24, 70, 130), Enum.Material.Rubber, 0, 90, 0,
			{ name = "HoseCoil", shape = Enum.PartType.Cylinder, query = false })
	end
	LP(m, base, 1.55, 2.5, -0.5, 3.6, 0.2, 0.2, C.metal, Enum.Material.Metal, 0, 0, 84,
		{ name = "ClippedWand", shape = Enum.PartType.Cylinder, query = false })
	LP(m, base, 1.72, 4.35, -0.5, 0.55, 0.8, 0.55, C.red, Enum.Material.Metal, 0, 0, 0,
		{ name = "WandNozzle", mesh = "cone", query = false })
	LP(m, base, -1.5, 1.7, -0.7, 1.7, 0.85, 0.85, Color3.fromRGB(150, 205, 240), Enum.Material.Glass, 0, 0, 90,
		{ name = "DetergentTank", shape = Enum.PartType.Cylinder, query = false, transp = 0.3 })
	LP(m, base, -1.5, 2.7, -0.7, 0.5, 0.35, 0.5, C.white, Enum.Material.SmoothPlastic, 0, 0, 0, { query = false })
	return m
end

-- Half-clean demo panel: dirty half with speckle + crisp clean stripe,
-- the showroom/training/shop visual signature (not a dirt job surface).
local function v9DemoPanel(parent, base, w, h)
	LP(parent, base, 0, h / 2 + 0.6, 0, w, h, 0.4, Color3.fromRGB(196, 188, 172), Enum.Material.Concrete, 0, 0, 0,
		{ name = "DemoPanel", collide = true, shadow = true })
	LP(parent, base, -w / 4, h / 2 + 0.6, -0.26, w / 2, h - 0.4, 0.12, Color3.fromRGB(104, 88, 62),
		Enum.Material.Ground, 0, 0, 0, { name = "DemoDirt", query = false, transp = 0.18 })
	LP(parent, base, -w / 4 + 0.4, h / 2 + 0.6, -0.34, 1.5, h - 0.6, 0.1, Color3.fromRGB(232, 226, 210),
		Enum.Material.Concrete, 0, 0, 4, { name = "DemoStripe", query = false })
	for _, sx in ipairs({ -1, 1 }) do
		LP(parent, base, sx * (w / 2 - 0.3), 0.5, 0.5, 0.5, 1.0, 1.6, C.woodDark, Enum.Material.Wood, 0, 0, 0,
			{ name = "DemoFoot", collide = true })
	end
end

---------------------------------------------------------------- SHOP INTERIOR (v9)
-- buildShop local coords: shop center (cx,cz), front +Z, shelves on the
-- back wall, counter east. v9 fills the empty middle/walls/ceiling.
local function buildShopInteriorV9(shop, cx, cz)
	local m = model(shop, "ShopInteriorV9")
	-- ceiling beams + hanging shop lamps over the sales floor
	for i = -2, 2 do
		box(m, cx + i * 8, 15.2, cz, 0.7, 0.9, 29, C.woodDark, Enum.Material.Wood, 0,
			{ name = "CeilingBeam", shadow = true })
	end
	for _, lx in ipairs({ -12, 0, 12 }) do
		P(m, Vector3.new(2.6, 0.22, 0.22), CFrame.new(cx + lx, 13.9, cz + 2) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "LampCord", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(2.6, 1.6, 2.6), CFrame.new(cx + lx, 12.2, cz + 2),
			Color3.fromRGB(255, 170, 40), Enum.Material.Metal, { name = "PendantShade", mesh = "cone", query = false })
		CONFIG.pointLight(box(m, cx + lx, 11.6, cz + 2, 0.5, 0.5, 0.5, Color3.fromRGB(255, 244, 214),
			Enum.Material.Glass, 0, { name = "PendantBulb", query = false, transp = 0.25 }), Color3.fromRGB(255, 240, 214), 1.1, 30)
	end
	v9Rug(m, cx - 1, cz + 8, 30, 5, Color3.fromRGB(220, 70, 60), 0)
	box(m, cx, 5.2, cz - 14.6, 40, 1.1, 0.25, Color3.fromRGB(255, 196, 40), Enum.Material.SmoothPlastic, 0,
		{ name = "WallStripe", query = false })
	-- gondola shelves down the middle (stocked, both faces via two units)
	v9Shelf(m, CFrame.new(cx - 9, 0.6, cz - 1), 13, 3, V9.navy, 4101)
	v9Shelf(m, CFrame.new(cx - 9, 0.6, cz + 1.6) * CFrame.Angles(0, math.rad(180), 0), 13, 3, V9.navy, 4102)
	v9Shelf(m, CFrame.new(cx + 7, 0.6, cz + 6) * CFrame.Angles(0, math.rad(180), 0), 11, 3, C.woodDark, 4103)
	-- pegboard tool wall on the west wall + demo wash bay in the SW corner
	v9ToolWall(m, CFrame.new(cx - 19.2, 0.6, cz + 6) * CFrame.Angles(0, math.rad(-90), 0), 14)
	box(m, cx - 14, 0.72, cz + 10.5, 10, 0.24, 7, Color3.fromRGB(150, 168, 178), Enum.Material.Marble, 0,
		{ name = "DemoBayFloor", collide = true })
	for tx = -1, 1 do
		box(m, cx - 14 + tx * 3.3, 0.86, cz + 10.5, 0.16, 0.05, 7, C.concreteDark, Enum.Material.Concrete, 0,
			{ query = false })
	end
	v9DemoPanel(m, CFrame.new(cx - 14, 0.6, cz + 13.6), 9, 6.5)
	sign(m, cx - 14, 9.6, cz + 13.4, 9, 1.9, 0, "TRY BEFORE YOU BUY", "demo wall - feel the stripe", V9.teal, C.white)
	P(m, Vector3.new(0.3, 2.2, 2.2), CFrame.new(cx - 10.5, 0.9, cz + 8.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "DemoDrain", shape = Enum.PartType.Cylinder, query = false })
	-- waiting corner: rug, bench sofa, plant, lamp, water cooler, clock
	v9Rug(m, cx + 13.5, cz + 9, 11, 8, V9.sage)
	v9Sofa(m, CFrame.new(cx + 13.5, 0.6, cz + 11.6), 8.5, V9.teal)
	v9Table(m, CFrame.new(cx + 13.5, 0.6, cz + 8.2), 4.6, 2.4, C.woodDark)
	box(m, cx + 12.6, 2.55, cz + 8.2, 1.5, 0.22, 1.1, V9.terra, Enum.Material.SmoothPlastic, 14,
		{ name = "Magazine", query = false })
	box(m, cx + 14.6, 2.55, cz + 8.0, 1.3, 0.2, 1.0, V9.navy, Enum.Material.SmoothPlastic, -9,
		{ name = "Magazine", query = false })
	v9Plant(m, cx + 18.2, cz + 12.6, 1.15)
	v9FloorLamp(m, cx + 8.6, cz + 12.4)
	box(m, cx + 18.4, 2.2, cz + 4.5, 1.7, 3.2, 1.7, C.white, Enum.Material.SmoothPlastic, 0,
		{ name = "WaterCooler", collide = true, shadow = true })
	P(m, Vector3.new(1.7, 1.25, 1.25), CFrame.new(cx + 18.4, 4.6, cz + 4.5) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(140, 200, 235), Enum.Material.Glass,
		{ name = "CoolerBottle", shape = Enum.PartType.Cylinder, transp = 0.35, query = false })
	P(m, Vector3.new(0.35, 3.4, 3.4), CFrame.new(cx - 6, 12.6, cz - 14.2) * CFrame.Angles(math.rad(90), 0, 0),
		C.white, Enum.Material.SmoothPlastic, { name = "WallClock", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx - 6, 13.3, cz - 14.0, 0.16, 1.3, 0.1, C.black, Enum.Material.SmoothPlastic, 0, { query = false })
	box(m, cx - 5.55, 12.6, cz - 14.0, 0.95, 0.16, 0.1, C.black, Enum.Material.SmoothPlastic, 0, { query = false })
	-- counter dressing: card reader, bell, brochure rack, queue rope
	box(m, cx + 10.2, 4.75, cz - 5.2, 1.1, 1.0, 1.4, C.black, Enum.Material.SmoothPlastic, -18,
		{ name = "CardReader", query = false })
	P(m, Vector3.new(0.8, 0.8, 0.8), CFrame.new(cx + 6.2, 4.55, cz - 5.4),
		C.yellow, Enum.Material.Metal, { name = "ServiceBell", shape = Enum.PartType.Ball, query = false })
	for i = 0, 3 do
		box(m, cx + 2.2 + i * 0.85, 5.0, cz - 6.8, 0.7, 1.5, 0.12,
			({ V9.terra, V9.teal, V9.mustard, V9.navy })[i + 1], Enum.Material.SmoothPlastic, 0,
			{ name = "Brochure", query = false })
	end
	for _, qx in ipairs({ cx + 3, cx + 13 }) do
		P(m, Vector3.new(3.4, 0.32, 0.32), CFrame.new(qx, 2.3, cz - 1.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "QueuePost", shape = Enum.PartType.Cylinder, collide = true })
		P(m, Vector3.new(0.55, 0.55, 0.55), CFrame.new(qx, 4.15, cz - 1.5),
			C.yellow, Enum.Material.Metal, { name = "QueueKnob", shape = Enum.PartType.Ball, query = false })
	end
	P(m, Vector3.new(10, 0.28, 0.28), CFrame.new(cx + 8, 3.55, cz - 1.5),
		V9.navy, Enum.Material.Fabric, { name = "QueueRope", shape = Enum.PartType.Cylinder, query = false })
	-- entrance mat, window stripe decals, trash bin, poster signs
	box(m, cx, 0.68, cz + 13.2, 9, 0.14, 3.4, V9.charcoal, Enum.Material.Fabric, 0,
		{ name = "DoorMat", query = false })
	for _, sx in ipairs({ -14.5, 14.5 }) do
		box(m, cx + sx, 3.4, cz + 14.75, 10.6, 1.1, 0.08, V9.teal, Enum.Material.SmoothPlastic, 0,
			{ name = "WindowStripe", query = false, transp = 0.25 })
	end
	P(m, Vector3.new(2.6, 1.9, 1.9), CFrame.new(cx - 3.5, 1.9, cz + 13.4) * CFrame.Angles(0, 0, math.rad(90)),
		V9.charcoal, Enum.Material.Metal, { name = "TrashBin", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	-- TASK-C declutter: FOAM/SURFACE poster boards removed (SHOP owns
	-- the words); modeled gear on marble plinths reads instead.
	for _, d in ipairs({ { 19.3, V9.terra, "foam" }, { -19.3, V9.navy, "disc" } }) do
		local px = cx + d[1]
		box(m, px, 1.6, cz - 6, 2.6, 3.2, 5.2, C.white, Enum.Material.Marble, 0,
			{ name = "GearPlinth", collide = true, shadow = true, tex = "marble" })
		box(m, px, 3.35, cz - 6, 3.0, 0.3, 5.6, d[2], Enum.Material.Metal, 0,
			{ name = "GearPlinthCap", query = false, tex = "metal" })
		if d[3] == "foam" then -- foam cannon: bottle, neck, fan nozzle, foam blobs
			P(m, Vector3.new(2.4, 1.7, 1.7), CFrame.new(px, 4.7, cz - 6) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(250, 250, 246), Enum.Material.SmoothPlastic,
				{ name = "FoamBottle", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(1.1, 0.8, 0.8), CFrame.new(px, 6.35, cz - 6) * CFrame.Angles(0, 0, math.rad(90)),
				V9.terra, Enum.Material.Metal, { name = "FoamNeck", shape = Enum.PartType.Cylinder, query = false })
			box(m, px, 7.15, cz - 6, 1.9, 0.55, 0.5, C.black, Enum.Material.Metal, 0,
				{ name = "FoamNozzle", query = false })
			for i = 0, 4 do
				P(m, Vector3.new(0.75, 0.75, 0.75),
					CFrame.new(px - 1.1 + i * 0.55, 3.85 + (i % 2) * 0.35, cz - 4.1),
					Color3.fromRGB(255, 255, 255), Enum.Material.SmoothPlastic,
					{ name = "FoamBlob", shape = Enum.PartType.Ball, query = false })
			end
		else -- surface cleaner: wide disc, twin jets, handle bar, clean stripe
			P(m, Vector3.new(0.55, 4.4, 4.4), CFrame.new(px, 3.8, cz - 6),
				V9.navy, Enum.Material.Metal, { name = "SurfaceDisc", shape = Enum.PartType.Cylinder, query = false })
			for _, s in ipairs({ -1.5, 1.5 }) do
				P(m, Vector3.new(0.5, 0.55, 0.55), CFrame.new(px, 3.45, cz - 6 + s),
					C.yellow, Enum.Material.Metal, { name = "SurfaceJet", shape = Enum.PartType.Ball, query = false })
			end
			P(m, Vector3.new(3.6, 0.28, 0.28), CFrame.new(px, 6.1, cz - 6) * CFrame.Angles(0, 0, math.rad(55)),
				C.metal, Enum.Material.Metal, { name = "SurfaceHandle", shape = Enum.PartType.Cylinder, query = false })
			box(m, px, 3.56, cz - 6, 2.2, 0.1, 4.6, Color3.fromRGB(150, 220, 235),
				Enum.Material.SmoothPlastic, 0, { name = "CleanStripe", query = false })
		end
	end
	-- modeled washer lineup flanking the entrance (front faces +Z/south
	-- approach: builder front is -Z, so yaw 180) + nozzle display rack
	CONFIG.v9WasherUnit(m, CFrame.new(cx - 7.5, 0.6, cz + 11.5) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(196, 64, 48))
	CONFIG.v9WasherUnit(m, CFrame.new(cx + 7.5, 0.6, cz + 11.5) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(36, 104, 170))
	box(m, cx + 16.5, 2.4, cz + 7.5, 0.35, 4.8, 3.6, C.woodDark, Enum.Material.Wood, 0,
		{ name = "NozzleRack", collide = true, shadow = true })
	for i, nc in ipairs({ Color3.fromRGB(220, 60, 60), Color3.fromRGB(240, 200, 60),
		Color3.fromRGB(80, 190, 110), Color3.fromRGB(90, 160, 230) }) do
		P(m, Vector3.new(0.85, 1.1, 0.85), CFrame.new(cx + 16.1, 1.5 + i * 1.05, cz + 7.5),
			nc, Enum.Material.Metal, { name = "RackNozzle", mesh = "cone", query = false })
		P(m, Vector3.new(1.5, 0.16, 0.16), CFrame.new(cx + 16.1, 1.05 + i * 1.05, cz + 7.5),
			C.metal, Enum.Material.Metal, { name = "RackPeg", shape = Enum.PartType.Cylinder, query = false })
	end
	-- CrewA detail: hose-reel refill station mirroring the nozzle
	-- rack footprint (west wall, clear of the entrance lane). Named
	-- separate parts (ReelDrum/ReelCrank/HoseCoil*) so the crank/drum
	-- can animate later; decor query=false, base collide like rack.
	do
		local rx, rz = cx - 16.5, cz + 7.5
		box(m, rx, 0.35, rz, 1.6, 0.7, 4.6, C.metal, Enum.Material.Metal, 0,
			{ name = "ReelBase", collide = true, shadow = true, tex = "metal" })
		for _, sz in ipairs({ -1.9, 1.9 }) do
			box(m, rx, 2.6, rz + sz, 0.35, 4.6, 0.35, V9.navy, Enum.Material.Metal, 0,
				{ name = "ReelFramePost", query = false, tex = "metal" })
			P(m, Vector3.new(0.3, 3.9, 3.9),
				CFrame.new(rx, 3.1, rz + sz * 0.82) * CFrame.Angles(math.rad(90), 0, 0),
				V9.terra, Enum.Material.Metal,
				{ name = "ReelFlange", shape = Enum.PartType.Cylinder, query = false, tex = "metal" })
		end
		P(m, Vector3.new(0.5, 2.5, 2.5),
			CFrame.new(rx, 3.1, rz) * CFrame.Angles(math.rad(90), 0, 0),
			C.metal, Enum.Material.Metal,
			{ name = "ReelDrum", shape = Enum.PartType.Cylinder, query = false, tex = "metal" })
		for i = 1, 4 do -- coiled hose wraps on the drum
			P(m, Vector3.new(0.42, 3.15 - i * 0.12, 3.15 - i * 0.12),
				CFrame.new(rx, 3.1, rz - 1.05 + i * 0.52) * CFrame.Angles(math.rad(90), 0, 0),
				i % 2 == 0 and Color3.fromRGB(36, 104, 170) or Color3.fromRGB(24, 78, 132),
				Enum.Material.Rubber,
				{ name = "HoseCoil" .. i, shape = Enum.PartType.Cylinder, query = false })
		end
		P(m, Vector3.new(1.5, 0.22, 0.22),
			CFrame.new(rx + 0.55, 4.35, rz + 1.95) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal,
			{ name = "ReelCrank", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.85, 0.3, 0.3),
			CFrame.new(rx + 1.15, 4.35, rz + 1.95) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood,
			{ name = "ReelCrankGrip", shape = Enum.PartType.Cylinder, query = false })
		-- loose hose end dropping to a holstered wand + drip tray
		P(m, Vector3.new(2.6, 0.3, 0.3),
			CFrame.new(rx + 0.9, 1.9, rz - 1.4) * CFrame.Angles(0, 0, math.rad(38)),
			Color3.fromRGB(36, 104, 170), Enum.Material.Rubber,
			{ name = "HoseTail", shape = Enum.PartType.Cylinder, query = false })
		box(m, rx + 1.7, 1.15, rz - 1.4, 0.32, 1.9, 0.32, C.black, Enum.Material.Metal, 0,
			{ name = "HolsterWand", query = false })
		box(m, rx + 1.7, 2.25, rz - 1.4, 0.55, 0.35, 0.4, C.yellow, Enum.Material.Metal, 0,
			{ name = "HolsterNozzle", query = false })
		box(m, rx + 0.7, 0.12, rz, 3.2, 0.24, 4.4, Color3.fromRGB(90, 100, 110),
			Enum.Material.Metal, 0, { name = "ReelDripTray", query = false, tex = "metal" })
		P(m, Vector3.new(0.22, 0.95, 0.95),
			CFrame.new(rx + 0.45, 5.35, rz) * CFrame.Angles(0, 0, math.rad(90)),
			C.white, Enum.Material.SmoothPlastic,
			{ name = "ReelGauge", shape = Enum.PartType.Cylinder, query = false })
		box(m, rx + 0.58, 5.5, rz + 0.12, 0.08, 0.55, 0.1, C.red, Enum.Material.SmoothPlastic, 0,
			{ name = "ReelGaugeNeedle", query = false })
	end
	-- stock corner by the counter: crates + detergent barrels
	v9Crate(m, cx + 17.5, 1.5, cz - 11.5, 3.4, 8)
	v9Crate(m, cx + 17.2, 4.3, cz - 11.8, 3.0, -6)
	v9Barrel(m, cx + 13.8, cz - 12.2, Color3.fromRGB(52, 110, 180))
	v9Barrel(m, cx + 10.9, cz - 12.4, Color3.fromRGB(240, 240, 245))
	-- round 3 interior: back-office nook behind a half partition
	-- (desk, monitor, chair, filing cabinets, rug, task lamp, corkboard)
	box(m, cx - 13.5, 2.6, cz - 7.6, 11, 4.0, 0.45, V9.sage, Enum.Material.WoodPlanks, 0,
		{ name = "OfficePartition", collide = true, shadow = true })
	box(m, cx - 13.5, 4.75, cz - 7.6, 11.3, 0.3, 0.7, C.woodDark, Enum.Material.Wood, 0,
		{ name = "PartitionCap", query = false })
	v9Rug(m, cx - 13.5, cz - 11, 10, 6, V9.navy)
	v9Table(m, CFrame.new(cx - 14.5, 0.6, cz - 12.2), 7.5, 3, C.woodDark)
	box(m, cx - 15.6, 3.9, cz - 12.6, 3.4, 2.2, 0.22, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "Monitor", query = false })
	box(m, cx - 15.6, 3.9, cz - 12.45, 3.05, 1.85, 0.08, Color3.fromRGB(120, 200, 235),
		Enum.Material.Glass, 0, { name = "MonitorScreen", query = false, transp = 0.15, refl = 0.4 })
	box(m, cx - 15.6, 2.95, cz - 11.7, 3.2, 0.16, 1.15, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "Keyboard", query = false })
	v9Chair(m, CFrame.new(cx - 15.4, 0.6, cz - 10.2) * CFrame.Angles(0, math.pi, 0), V9.charcoal)
	for i = 0, 2 do
		box(m, cx - 8.6, 1.9, cz - 12.9 + i * 0.02, 2.6, 3.8 - i * 0.0, 1.6,
			Color3.fromRGB(150, 156, 162), Enum.Material.Metal, 0,
			{ name = "FilingCabinet", collide = true, shadow = true })
		box(m, cx - 8.6, 3.1 - i * 1.05, cz - 12.02, 1.5, 0.16, 0.1, C.black,
			Enum.Material.Metal, 0, { name = "DrawerPull", query = false })
	end
	box(m, cx - 17.5, 7.6, cz - 14.1, 6.4, 4.2, 0.25, Color3.fromRGB(196, 158, 110),
		Enum.Material.Wood, 0, { name = "Corkboard", query = false })
	for i = 0, 5 do
		box(m, cx - 19.8 + (i % 3) * 2.1, 8.3 - math.floor(i / 3) * 1.7, cz - 13.9,
			1.5, 1.25, 0.08, ({ V9.terra, V9.mustard, C.white })[i % 3 + 1],
			Enum.Material.SmoothPlastic, (i * 7) % 13 - 6, { name = "CorkNote", query = false })
	end
	v9Plant(m, cx - 18.6, cz - 8.8, 0.95)
end

---------------------------------------------------------------- HOUSE INTERIORS (v9)
-- Screened patio room over the existing patio + open garage lean-to bay
-- behind the garage. Washable Extras surfaces are declared in
-- houseSurfaces (bay floor + tool-wall panel + patio-room floor strip);
-- geometry here must match those coordinates.
local function buildHouseInteriorV9(parent, spec)
	local gs, fz = spec.gs, spec.fz
	local m = model(parent, "HouseInteriorV9")
	local pat = lotPatio(spec)
	local patX, patZ = lotXZ(spec, pat.a, pat.b)
	local hw, hd = pat.w / 2 - 0.6, pat.h / 2 - 0.6
	-- pergola posts + beams over the patio (above the movable umbrella)
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			box(m, patX + sx * hw, 4.6, patZ + sz * hd, 0.65, 9.2, 0.65, C.woodDark, Enum.Material.Wood, 0,
				{ name = "PergolaPost", collide = true, shadow = true })
			box(m, patX + sx * hw, 0.85, patZ + sz * hd, 1.15, 0.6, 1.15, C.concrete, Enum.Material.Concrete, 0,
				{ name = "PostFoot" })
		end
	end
	for i = 0, 6 do
		box(m, patX - hw + i * (2 * hw / 6), 9.45, patZ, 0.5, 0.55, pat.h + 1.6, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "PergolaBeam", shadow = true })
	end
	for _, sz in ipairs({ -1, 1 }) do
		box(m, patX, 9.0, patZ + sz * hd, pat.w + 1.2, 0.6, 0.55, C.woodDark, Enum.Material.Wood, 0,
			{ name = "PergolaRail", shadow = true })
	end
	-- screen panels (spray/movement pass): back + outer halves of sides,
	-- entry gap toward the yard
	local screenC = Color3.fromRGB(120, 140, 138)
	box(m, patX, 4.4, patZ - fz * hd, pat.w - 1.2, 7.6, 0.14, screenC, Enum.Material.Glass, 0,
		{ name = "PatioScreen", transp = 0.62, query = false })
	for _, sx in ipairs({ -1, 1 }) do
		box(m, patX + sx * hw, 4.4, patZ - fz * hd / 2, 0.14, 7.6, pat.h / 2, screenC, Enum.Material.Glass, 0,
			{ name = "PatioScreen", transp = 0.62, query = false })
		box(m, patX + sx * hw, 8.35, patZ, 0.3, 0.4, pat.h, C.woodDark, Enum.Material.Wood, 0,
			{ name = "ScreenRail", query = false })
	end
	box(m, patX, 8.35, patZ - fz * hd, pat.w, 0.4, 0.3, C.woodDark, Enum.Material.Wood, 0,
		{ name = "ScreenRail", query = false })
	-- interior furnishing along the house wall + corners (walkway kept)
	local sofaZ = patZ + fz * (hd - 1.9)
	v9Sofa(m, CFrame.new(patX - gs * 3.4, 0.55, sofaZ) * CFrame.Angles(0, fz == 1 and math.pi or 0, 0),
		8, spec.kind == "pool" and V9.teal or V9.sage)
	v9Rug(m, patX - gs * 3.4, patZ + fz * (hd - 5.2), 9.5, 5.5, V9.sand)
	v9Plant(m, patX + hw - 1.6, patZ + fz * (hd - 1.6), 1.05)
	v9Plant(m, patX - hw + 1.6, patZ - fz * (hd - 1.6), 0.9, V9.navy)
	v9FloorLamp(m, patX + gs * (hw - 1.8), sofaZ)
	-- round 3: coffee table set + side chairs so the room reads lived-in
	v9Table(m, CFrame.new(patX - gs * 3.4, 0.55, patZ + fz * (hd - 5.4)), 4.4, 2.3, C.woodDark)
	box(m, patX - gs * 4.2, 2.45, patZ + fz * (hd - 5.4), 1.4, 0.22, 1.0, V9.terra,
		Enum.Material.SmoothPlastic, 11, { name = "PatioBook", query = false })
	P(m, Vector3.new(0.55, 0.65, 0.55),
		CFrame.new(patX - gs * 2.6, 2.6, patZ + fz * (hd - 5.2)) * CFrame.Angles(0, 0, math.rad(90)),
		C.white, Enum.Material.SmoothPlastic, { name = "PatioMug", shape = Enum.PartType.Cylinder, query = false })
	v9Chair(m, CFrame.new(patX + gs * (hw - 2.6), 0.55, patZ - fz * (hd - 2.6))
		* CFrame.Angles(0, fz == 1 and math.pi * 0.78 or math.pi * 0.22, 0), V9.mustard)
	v9Chair(m, CFrame.new(patX - gs * (hw - 2.6), 0.55, patZ - fz * (hd - 2.6))
		* CFrame.Angles(0, fz == 1 and -math.pi * 0.78 or -math.pi * 0.22, 0), V9.teal)
	-- sliding-door frame + wall art on the house back wall
	local wallZ = spec.cz + fz * (-spec.d / 2 - 0.55)
	local doorX = spec.cx - gs * 3.4
	box(m, doorX, 4.4, wallZ, 7.6, 8.4, 0.35, C.trim, Enum.Material.SmoothPlastic, 0,
		{ name = "SlidingDoorFrame", query = false })
	box(m, doorX - 1.85, 4.3, wallZ - fz * 0.12, 3.4, 7.8, 0.18, C.glass, Enum.Material.Glass, 0,
		{ name = "SlidingDoorGlass", transp = 0.32, query = false })
	box(m, doorX + 1.85, 4.3, wallZ - fz * 0.12, 3.4, 7.8, 0.18, C.glass, Enum.Material.Glass, 0,
		{ name = "SlidingDoorGlass", transp = 0.32, query = false })
	for i, artC in ipairs({ V9.terra, V9.teal, V9.mustard }) do
		local ax = spec.cx + gs * (4.5 + i * 3.4)
		box(m, ax, 6.4, wallZ - fz * 0.1, 2.7, 3.4, 0.22, C.woodDark, Enum.Material.Wood, 0,
			{ name = "WallArtFrame", query = false })
		box(m, ax, 6.4, wallZ - fz * 0.24, 2.3, 3.0, 0.1, artC, Enum.Material.Fabric, 0,
			{ name = "WallArt", query = false })
	end
	-- side deck strip off the patio room (washable Extras surface)
	local deckX = patX + gs * (pat.w / 2 + 2.2)
	box(m, deckX, 0.34, patZ, 4.4, 0.68, pat.h - 0.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "PatioDeckStrip", collide = true, shadow = true })
	for i = 0, 4 do
		box(m, deckX, 0.71, patZ - pat.h / 2 + 1.2 + i * (pat.h - 2.4) / 4, 4.4, 0.06, 0.3,
			C.woodDark, Enum.Material.Wood, 0, { name = "DeckPlankLine", query = false })
	end
	box(m, deckX + gs * 2.6, 0.18, patZ, 1.2, 0.36, 5.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "DeckStep", collide = true })
	v9StringLights(m, patX - hw, 8.7, patZ - fz * hd, patX + hw, 8.7, patZ + fz * hd, 9)
	v9StringLights(m, patX + hw, 8.7, patZ - fz * hd, patX - hw, 8.7, patZ + fz * hd, 9)
	-- ceiling fan under the pergola (static blades, hub + drop rod)
	P(m, Vector3.new(1.6, 0.3, 0.3), CFrame.new(patX + gs * 5.5, 8.6, patZ) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "FanRod", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.7, 1.5, 1.5), CFrame.new(patX + gs * 5.5, 7.7, patZ) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "FanHub", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 4 do
		local ang = i / 5 * math.pi * 2
		box(m, patX + gs * 5.5 + math.cos(ang) * 2.3, 7.75, patZ + math.sin(ang) * 2.3,
			3.6, 0.14, 1.05, C.wood, Enum.Material.WoodPlanks, -math.deg(ang),
			{ name = "FanBlade", query = false })
	end

	-- open garage lean-to bay behind the garage (a = gs*23.5, b = -16)
	local bayA, bayB = gs * 23.5, -16
	local bayX, bayZ = lotXZ(spec, bayA, bayB)
	box(m, bayX, 0.3, bayZ, 16.5, 0.6, 10.5, Color3.fromRGB(168, 168, 170), Enum.Material.Concrete, 0,
		{ name = "GarageBayFloor", collide = true, shadow = true })
	for i = 1, 3 do
		box(m, bayX - 8.25 + i * 4.1, 0.63, bayZ, 0.22, 0.06, 10.5, C.concreteDark, Enum.Material.Concrete, 0,
			{ query = false })
	end
	speckle(m, bayX, bayZ, 15, 9, 0.64, 30,
		{ Color3.fromRGB(120, 118, 116), Color3.fromRGB(196, 196, 198) }, Enum.Material.Concrete, 5150, 0.3, 0.9)
	-- oil stains on the bay floor (visual; dirt mask is the washable part)
	for _, off in ipairs({ { -3.5, 1.5 }, { 2.8, -2.2 }, { 5.6, 2.6 } }) do
		P(m, Vector3.new(0.08, 3.4, 2.6), CFrame.new(bayX + off[1], 0.65, bayZ + fz * off[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(38, 36, 40), Enum.Material.SmoothPlastic,
			{ name = "OilStain", shape = Enum.PartType.Cylinder, query = false, transp = 0.35, refl = 0.4 })
	end
	for _, sx in ipairs({ -1, 1 }) do
		box(m, bayX + sx * 7.8, 4.6, bayZ - fz * 4.6, 0.65, 9.2, 0.65, C.woodDark, Enum.Material.Wood, 0,
			{ name = "BayPost", collide = true, shadow = true })
	end
	local bayRoof = box(m, bayX, 9.7, bayZ, 17.5, 0.45, 12.2, Color3.fromRGB(96, 100, 108), Enum.Material.Slate, 0,
		{ name = "BayRoof", collide = true, shadow = true })
	bayRoof.CFrame = CFrame.new(bayX + OFF.x, 9.7, bayZ + OFF.z) * CFrame.Angles(math.rad(-fz * 9), 0, 0)
	for i = 0, 7 do -- corrugated roof ribs
		local rib = box(m, bayX - 7.7 + i * 2.2, 10.0, bayZ, 0.4, 0.3, 12.2, C.metal, Enum.Material.Metal, 0,
			{ name = "BayRoofRib", query = false })
		rib.CFrame = CFrame.new(bayX - 7.7 + i * 2.2 + OFF.x, 10.0, bayZ + OFF.z) * CFrame.Angles(math.rad(-fz * 9), 0, 0)
	end
	-- tool wall on the garage back wall (washable lower panel declared
	-- in houseSurfaces at b = -10.55) + workbench + storage
	local toolBase = CFrame.new(bayX, 0.6, bayZ + fz * 4.9) * CFrame.Angles(0, fz == 1 and 0 or math.pi, 0)
	v9ToolWall(m, toolBase, 13)
	v9Table(m, CFrame.new(bayX - 3.6, 0.6, bayZ + fz * 3.4) * CFrame.Angles(0, fz == 1 and math.pi or 0, 0),
		7.5, 2.6, C.woodDark)
	box(m, bayX - 5.6, 3.1, bayZ + fz * 3.4, 1.8, 1.1, 1.4, C.red, Enum.Material.Metal, 12,
		{ name = "BenchToolbox", query = false })
	P(m, Vector3.new(1.5, 1.5, 1.5), CFrame.new(bayX - 2.2, 3.3, bayZ + fz * 3.2),
		C.metal, Enum.Material.Metal, { name = "BenchVice", shape = Enum.PartType.Ball, query = false })
	v9Shelf(m, CFrame.new(bayX + 5.9, 0.6, bayZ + fz * 3.9) * CFrame.Angles(0, fz == 1 and 0 or math.pi, 0),
		5.5, 3, C.woodDark, 6201)
	v9TireStack(m, bayX + 6.9, bayZ - fz * 2.8, 3)
	v9Barrel(m, bayX - 6.9, bayZ - fz * 3.1, Color3.fromRGB(52, 110, 180))
	v9Crate(m, bayX - 6.6, 1.6, bayZ + fz * 0.6, 3.2, 10)
	v9Crate(m, bayX - 6.3, 4.2, bayZ + fz * 0.4, 2.7, -7)
	-- bike leaning on the bay post: wheels + frame (simple, readable)
	local bikeX, bikeZ = bayX + 4.6, bayZ - fz * 4.1
	for _, off in ipairs({ -1.7, 1.7 }) do
		P(m, Vector3.new(0.22, 2.6, 2.6), CFrame.new(bikeX + off, 1.9, bikeZ),
			C.black, Enum.Material.Rubber, { name = "BayBikeWheel", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(3.4, 0.24, 0.24), CFrame.new(bikeX, 2.9, bikeZ) * CFrame.Angles(0, 0, math.rad(90)),
		V9.teal, Enum.Material.Metal, { name = "BayBikeFrame", shape = Enum.PartType.Cylinder, query = false })
	box(m, bikeX - 1.5, 3.7, bikeZ, 1.0, 0.28, 0.7, C.black, Enum.Material.SmoothPlastic, 0,
		{ name = "BayBikeSeat", query = false })
	-- hanging shop light in the bay
	CONFIG.pointLight(box(m, bayX, 8.2, bayZ, 2.6, 0.4, 0.9, Color3.fromRGB(255, 244, 214),
		Enum.Material.Glass, 0, { name = "BayLight", query = false, transp = 0.2 }), Color3.fromRGB(255, 240, 214), 0.6, 20)
end

---------------------------------------------------------------- BIG-SITE DRESSING (v9)
-- Mansion: conservatory annex on the terrace east end + carriage bay
-- dressing + formal garden detail. Washable Extras declared in JOB_DEFS.
local function buildMansionDressingV9(parent)
	local m = model(parent, "MansionDressingV9")
	-- conservatory: glass annex over terrace east (x 156..170, z 76..88)
	local cx, cz = 163, 82
	box(m, cx, 0.72, cz, 14.5, 0.3, 12.5, Color3.fromRGB(206, 198, 182), Enum.Material.Marble, 0,
		{ name = "ConservatoryFloor", collide = true })
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			P(m, Vector3.new(9.6, 0.6, 0.6), CFrame.new(cx + sx * 6.9, 5.4, cz + sz * 5.9) * CFrame.Angles(0, 0, math.rad(90)),
				C.trim, Enum.Material.Marble, { name = "ConservatoryPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		end
	end
	box(m, cx, 5.2, cz + 6.0, 14.2, 8.8, 0.18, C.glass, Enum.Material.Glass, 0,
		{ name = "ConservatoryGlass", transp = 0.5, query = false })
	for _, sx in ipairs({ -1, 1 }) do
		box(m, cx + sx * 7.0, 5.2, cz, 0.18, 8.8, 12.2, C.glass, Enum.Material.Glass, 0,
			{ name = "ConservatoryGlass", transp = 0.5, query = false })
		for i = -1, 1 do
			box(m, cx + i * 4.6, 5.2, cz + 6.05, 0.35, 8.8, 0.3, C.trim, Enum.Material.Marble, 0,
				{ name = "ConservatoryMullion", query = false })
		end
	end
	for _, s in ipairs({ -1, 1 }) do
		local roofPart = box(m, cx, 11.6, cz + s * 3.1, 15.2, 0.22, 7.4, C.glass, Enum.Material.Glass, 0,
			{ name = "ConservatoryRoof", transp = 0.45, shadow = true })
		roofPart.CFrame = CFrame.new(cx + OFF.x, 11.6, cz + s * 3.1 + OFF.z) * CFrame.Angles(math.rad(s * 30), 0, 0)
	end
	box(m, cx, 13.5, cz, 15.4, 0.5, 0.9, C.trim, Enum.Material.Marble, 0, { name = "ConservatoryRidge", shadow = true })
	for i = -2, 2 do
		box(m, cx + i * 2.9, 5.2, cz + 6.08, 0.3, 8.8, 0.24, C.trim, Enum.Material.Marble, 0,
			{ name = "ConservatoryMullionS", query = false })
	end
	box(m, cx, 8.6, cz + 6.08, 14.2, 0.35, 0.24, C.trim, Enum.Material.Marble, 0,
		{ name = "ConservatoryTransom", query = false })
	P(m, Vector3.new(0.9, 1.6, 0.9), CFrame.new(cx, 14.6, cz),
		C.trim, Enum.Material.Marble, { name = "ConservatoryFinial", mesh = "cone", query = false })
	v9Sofa(m, CFrame.new(cx - 2.5, 0.85, cz + 3.4), 7.5, V9.cream)
	v9Rug(m, cx - 2.5, cz + 0.4, 9, 6, V9.terra)
	v9Table(m, CFrame.new(cx - 2.5, 0.85, cz + 0.2), 4.2, 2.2, C.trim)
	v9Plant(m, cx + 5.6, cz - 4.2, 1.35)
	v9Plant(m, cx + 5.6, cz + 4.4, 1.15, V9.navy)
	v9Plant(m, cx - 6.0, cz - 4.4, 1.0)
	v9Chair(m, CFrame.new(cx + 3.8, 0.85, cz - 1.5) * CFrame.Angles(0, math.rad(-35), 0), V9.sage)
	CONFIG.pointLight(box(m, cx, 9.8, cz, 0.6, 0.6, 0.6, Color3.fromRGB(255, 244, 214),
		Enum.Material.Glass, 0, { name = "ConservatoryLight", query = false, transp = 0.25 }), Color3.fromRGB(255, 238, 205), 0.55, 22)
	-- carriage bay dressing west of the garage (x 104..116, z 44..56):
	-- open lean-to, washable floor declared in JOB_DEFS
	box(m, 110, 0.3, 50, 12.5, 0.6, 12.5, Color3.fromRGB(172, 166, 156), Enum.Material.Concrete, 0,
		{ name = "CarriageBayFloor", collide = true })
	for _, sz in ipairs({ -1, 1 }) do
		box(m, 104.6, 4.6, 50 + sz * 5.6, 0.65, 9.2, 0.65, C.trim, Enum.Material.Marble, 0,
			{ name = "CarriagePost", collide = true, shadow = true })
	end
	local croof = box(m, 110, 9.8, 50, 13.5, 0.5, 13.5, Color3.fromRGB(52, 56, 72), Enum.Material.Slate, 0,
		{ name = "CarriageRoof", collide = true, shadow = true })
	croof.CFrame = CFrame.new(110 + OFF.x, 9.8, 50 + OFF.z) * CFrame.Angles(0, 0, math.rad(8))
	v9Shelf(m, CFrame.new(114.8, 0.6, 50) * CFrame.Angles(0, math.rad(90), 0), 9, 3, C.woodDark, 7101)
	v9TireStack(m, 106.5, 54.5, 3)
	v9Crate(m, 106.8, 1.6, 45.8, 3.2, 12)
	v9Barrel(m, 112.5, 44.6, V9.navy)
	-- formal garden: urn planters flanking paths + statue plinth
	for _, p in ipairs({ { 128, 76 }, { 172, 76 }, { 128, 104 }, { 118, 90 } }) do
		P(m, Vector3.new(1.8, 2.2, 2.2), CFrame.new(p[1], 0.9, p[2]) * CFrame.Angles(0, 0, math.rad(90)),
			C.trim, Enum.Material.Marble, { name = "GardenUrn", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(2.3, 1.7, 2.3), CFrame.new(p[1], 2.6, p[2]),
			C.leafDark, Enum.Material.Grass, { name = "UrnTopiary", shape = Enum.PartType.Ball, query = false, shadow = true })
	end
	box(m, 122, 1.6, 104, 2.6, 3.2, 2.6, C.trim, Enum.Material.Marble, 0,
		{ name = "StatuePlinth", collide = true, shadow = true })
	P(m, Vector3.new(1.5, 3.4, 1.5), CFrame.new(122, 5.0, 104),
		Color3.fromRGB(226, 222, 212), Enum.Material.Marble, { name = "Statue", shape = Enum.PartType.Ball, shadow = true })
	P(m, Vector3.new(1.0, 1.0, 1.0), CFrame.new(122, 7.2, 104),
		Color3.fromRGB(226, 222, 212), Enum.Material.Marble, { name = "StatueHead", shape = Enum.PartType.Ball, query = false })
	-- motor court: lantern posts + hedge balls breaking the flat lawn
	for _, p in ipairs({ { 128, 22 }, { 174, 22 }, { 128, 38 }, { 174, 38 } }) do
		P(m, Vector3.new(6.4, 0.4, 0.4), CFrame.new(p[1], 3.2, p[2]) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "LanternPost", shape = Enum.PartType.Cylinder, collide = true })
		box(m, p[1], 6.9, p[2], 1.15, 1.5, 1.15, Color3.fromRGB(246, 236, 205), Enum.Material.Glass, 0,
			{ name = "Lantern", transp = 0.25, query = false })
		P(m, Vector3.new(1.7, 0.8, 1.7), CFrame.new(p[1], 7.95, p[2]),
			C.black, Enum.Material.Metal, { name = "LanternCap", mesh = "cone", query = false })
	end
	for _, p in ipairs({ { 118, 30 }, { 184, 30 }, { 118, 66 }, { 184, 66 } }) do
		makeBush(m, p[1], p[2], 1.25, false)
	end
	-- WAVE2 D2: mansion grounds second layer -- conservatory tea set +
	-- books, carriage-bay spare wheel/ropes, garden benches + birdbath,
	-- motor-court planters. Visual only; no new wash surfaces.
	v9Table(m, CFrame.new(cx - 2.5, 0.85, cz - 3.6), 3.4, 2.0, C.woodDark)
	for i, cc in ipairs({ V9.terra, V9.teal, V9.mustard }) do
		box(m, cx - 3.6 + i * 0.85, 2.15, cz - 3.6, 0.7, 0.35, 1.3, cc, Enum.Material.SmoothPlastic, i * 9,
			{ name = "Wave2Book", query = false })
	end
	P(m, Vector3.new(0.55, 0.7, 0.55), CFrame.new(cx - 1.4, 2.15, cz - 3.2),
		C.white, Enum.Material.SmoothPlastic, { name = "Wave2Teacup", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.8, 3.6, 3.6), CFrame.new(115.6, 2.4, 45.2),
		C.black, Enum.Material.Rubber, { name = "Wave2SpareWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(0.9, 2.2, 2.2), CFrame.new(114.6, 1.6, 54.6),
		Color3.fromRGB(196, 170, 120), Enum.Material.Fabric, { name = "Wave2RopeCoil", shape = Enum.PartType.Cylinder, query = false })
	for _, p in ipairs({ { 140, 92 }, { 162, 92 } }) do
		box(m, p[1], 1.35, p[2], 7, 0.4, 2.1, C.trim, Enum.Material.Marble, 0,
			{ name = "Wave2GardenBench", collide = true, shadow = true })
		box(m, p[1], 2.6, p[2] + 0.95, 7, 1.5, 0.3, C.trim, Enum.Material.Marble, 0, { query = false })
	end
	P(m, Vector3.new(0.7, 3.4, 0.7), CFrame.new(151, 1.7, 92) * CFrame.Angles(0, 0, math.rad(90)),
		C.trim, Enum.Material.Marble, { name = "Wave2BirdbathStem", shape = Enum.PartType.Cylinder, collide = true })
	P(m, Vector3.new(0.7, 4.6, 4.6), CFrame.new(151, 3.7, 92) * CFrame.Angles(0, 0, math.rad(90)),
		C.trim, Enum.Material.Marble, { name = "Wave2BirdbathBowl", shape = Enum.PartType.Cylinder, shadow = true })
	P(m, Vector3.new(0.25, 3.9, 3.9), CFrame.new(151, 4.05, 92) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(110, 170, 210), Enum.Material.Glass,
		{ name = "Wave2BirdbathWater", shape = Enum.PartType.Cylinder, query = false, transp = 0.3, refl = 0.5 })
	for i = 0, 5 do -- WAVE2 D3 stone path motor court -> garden
		box(m, 151, 0.16, 40 + i * 8.5, 5.2, 0.2, 6.8, Color3.fromRGB(206, 198, 182),
			Enum.Material.Marble, (i % 2) * 4 - 2, { name = "Wave2StonePath", collide = true })
	end
	for _, p in ipairs({ { 136, 30 }, { 166, 30 } }) do
		P(m, Vector3.new(1.5, 3.8, 3.8), CFrame.new(p[1], 0.75, p[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(150, 96, 72), Enum.Material.Brick,
			{ name = "Wave2CourtPlanter", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		makeBush(m, p[1], p[2], 1.0, false)
	end
end

-- Storefront: interior visible through glass + side/back dressing.
-- Washable Extras: stockroom bay floor declared in JOB_DEFS.
local function buildStorefrontDressingV9(parent)
	local m = model(parent, "StorefrontDressingV9")
	local cx, cz = 152, -58
	-- interior behind the glass: gondola shelves, checkout, coolers,
	-- hanging aisle signs (seen through the storefront windows)
	for i = 0, 2 do
		v9Shelf(m, CFrame.new(cx - 13 + i * 13, 0.4, cz + 6) * CFrame.Angles(0, math.pi, 0), 10.5, 3, C.white, 8100 + i)
	end
	for i = 0, 1 do
		box(m, cx - 8 + i * 16, 2.0, cz + 11.5, 9, 3.4, 2.6, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "Checkout", collide = true, shadow = true })
		box(m, cx - 8 + i * 16, 3.9, cz + 11.5, 9.4, 0.35, 3.0, C.woodDark, Enum.Material.Wood, 0,
			{ name = "CheckoutTop" })
		box(m, cx - 5.4 + i * 16, 4.9, cz + 11.2, 1.8, 1.5, 0.25, C.black, Enum.Material.SmoothPlastic, 0,
			{ name = "CheckoutScreen", query = false })
	end
	for i = 0, 3 do -- drink coolers along the east interior wall
		box(m, cx + 19.5, 4.6, cz - 8 + i * 6.4, 2.6, 9.2, 5.6, Color3.fromRGB(210, 228, 238), Enum.Material.Metal, 0,
			{ name = "Cooler", collide = true, shadow = true })
		box(m, cx + 18.1, 4.8, cz - 8 + i * 6.4, 0.25, 7.6, 4.8, C.glass, Enum.Material.Glass, 0,
			{ name = "CoolerGlass", transp = 0.35, query = false })
		for lvl = 0, 2 do
			box(m, cx + 18.0, 2.6 + lvl * 2.2, cz - 8 + i * 6.4, 0.2, 1.5, 4.4,
				({ Color3.fromRGB(220, 90, 70), Color3.fromRGB(90, 170, 220), Color3.fromRGB(240, 200, 90) })[lvl + 1],
				Enum.Material.SmoothPlastic, 0, { name = "CoolerStock", query = false })
		end
	end
	for i, aisle in ipairs({ "AISLE 1 - SNACKS", "AISLE 2 - DRINKS", "AISLE 3 - CLEANING" }) do
		sign(m, cx - 13 + (i - 1) * 13, 11.6, cz + 6, 10, 1.9, 180, aisle, nil,
			Color3.fromRGB(120, 44, 44), C.white)
	end
	CONFIG.pointLight(box(m, cx, 13.2, cz + 4, 6, 0.4, 1.2, Color3.fromRGB(255, 248, 232),
		Enum.Material.Glass, 0, { name = "StoreCeilingLight", query = false, transp = 0.2 }), Color3.fromRGB(255, 246, 226), 0.8, 40)
	-- side walls: brick pilasters, poster cases, vents (blank beige fix)
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 3 do
			box(m, cx + sx * 22.25, 7.5, cz - 10.5 + i * 7, 0.7, 15, 1.6,
				Color3.fromRGB(176, 148, 120), Enum.Material.Brick, 0, { name = "Pilaster", shadow = true })
		end
		for i = 0, 2 do
			box(m, cx + sx * 22.3, 6.2, cz - 7 + i * 7, 0.3, 5.6, 4.2, C.trim, Enum.Material.Metal, 0,
				{ name = "PosterCase", query = false })
			box(m, cx + sx * 22.5, 6.2, cz - 7 + i * 7, 0.14, 5.0, 3.6,
				({ V9.terra, V9.teal, V9.mustard })[i + 1], Enum.Material.SmoothPlastic, 0,
				{ name = "Poster", query = false })
		end
		P(m, Vector3.new(0.5, 2.6, 2.6), CFrame.new(cx + sx * 22.4, 12.4, cz + 8) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "WallVent", shape = Enum.PartType.Cylinder, query = false })
	end
	-- stockroom lean-to bay at the back (washable floor in JOB_DEFS)
	box(m, cx + 14, 0.32, cz - 26.5, 17, 0.64, 10, Color3.fromRGB(160, 160, 162), Enum.Material.Concrete, 0,
		{ name = "StockroomFloor", collide = true })
	for _, sx in ipairs({ -1, 1 }) do
		box(m, cx + 14 + sx * 8.1, 4.4, cz - 30.8, 0.6, 8.8, 0.6, C.metal, Enum.Material.Metal, 0,
			{ name = "StockPost", collide = true, shadow = true })
	end
	local sroof = box(m, cx + 14, 9.2, cz - 26.5, 17.8, 0.45, 11.4, Color3.fromRGB(110, 96, 88), Enum.Material.Slate, 0,
		{ name = "StockRoof", collide = true, shadow = true })
	sroof.CFrame = CFrame.new(cx + 14 + OFF.x, 9.2, cz - 26.5 + OFF.z) * CFrame.Angles(math.rad(8), 0, 0)
	v9Shelf(m, CFrame.new(cx + 8.5, 0.6, cz - 29.6) * CFrame.Angles(0, math.pi, 0), 8, 3, C.metal, 8201)
	v9Crate(m, cx + 19.5, 1.7, cz - 28.5, 3.6, 9)
	v9Crate(m, cx + 19.2, 4.6, cz - 28.8, 3.1, -5)
	v9Barrel(m, cx + 15.8, cz - 29.8, Color3.fromRGB(52, 110, 74))
	v9Barrel(m, cx + 12.9, cz - 30.0, Color3.fromRGB(70, 90, 120))
	-- pallet jack + stacked pallets by the dock
	box(m, cx - 18, 0.75, cz - 20, 1.1, 0.35, 5.2, V9.mustard, Enum.Material.Metal, 24,
		{ name = "PalletJackFork", collide = true })
	box(m, cx - 19.6, 1.6, cz - 22.2, 1.3, 2.0, 1.6, V9.mustard, Enum.Material.Metal, 24,
		{ name = "PalletJackBody", shadow = true })
	for i = 0, 3 do
		box(m, cx - 24, 0.85 + i * 0.62, cz - 26, 5.8, 0.5, 5.8, C.wood, Enum.Material.WoodPlanks, i * 4,
			{ name = "PalletStack", collide = i == 0, shadow = true })
	end
	-- front: bench, bike rack with bikes, newspaper boxes, flag pole
	v9Table(m, CFrame.new(cx - 17, 0.3, cz + 18.5), 6.5, 2.0, C.wood)
	box(m, cx - 17, 2.9, cz + 19.6, 6.5, 1.6, 0.3, C.wood, Enum.Material.WoodPlanks, 0, { name = "BenchBack" })
	for i = 0, 2 do
		box(m, cx + 14.5 + i * 2.3, 1.9, cz + 18.2, 1.9, 3.4, 1.6,
			({ Color3.fromRGB(52, 96, 190), Color3.fromRGB(220, 160, 50), Color3.fromRGB(70, 160, 90) })[i + 1],
			Enum.Material.Metal, 0, { name = "NewsBox", collide = true, shadow = true })
		box(m, cx + 14.5 + i * 2.3, 2.9, cz + 17.35, 1.5, 1.2, 0.14, C.glass, Enum.Material.Glass, 0,
			{ name = "NewsBoxGlass", transp = 0.3, query = false })
	end
	P(m, Vector3.new(26, 0.4, 0.4), CFrame.new(cx - 26, 13, cz + 24) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "FlagPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	box(m, cx - 22.6, 23.6, cz + 24, 6.4, 3.6, 0.14, Color3.fromRGB(120, 44, 44), Enum.Material.Fabric, 0,
		{ name = "StoreFlag", query = false })
	box(m, cx - 22.6, 23.6, cz + 24.1, 6.4, 1.1, 0.1, C.white, Enum.Material.Fabric, 0,
		{ name = "StoreFlagStripe", query = false })
	-- WAVE2 D2: plaza second layer -- interior queue rope + floor
	-- arrows, stockroom hand truck + shrink-wrap rolls, front planter
	-- pair + A-frame sign. Visual only; no new wash surfaces.
	for i = 0, 3 do
		P(m, Vector3.new(0.35, 3.2, 0.35), CFrame.new(cx - 12 + i * 8, 1.6, cz + 13) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "Wave2QueuePost", shape = Enum.PartType.Cylinder, collide = true })
		if i < 3 then
			box(m, cx - 8 + i * 8, 2.9, cz + 13, 8, 0.28, 0.28, V9.terra, Enum.Material.Fabric, 0,
				{ name = "Wave2QueueRope", query = false })
		end
	end
	for i = 0, 2 do
		box(m, cx - 10 + i * 10, 0.52, cz + 9, 3.4, 0.07, 1.1, V9.teal, Enum.Material.SmoothPlastic, 0,
			{ name = "Wave2FloorArrow", query = false })
	end
	box(m, cx + 20.5, 3.4, cz - 24.5, 0.5, 6.8, 2.6, V9.mustard, Enum.Material.Metal, 0,
		{ name = "Wave2HandTruck", collide = true, shadow = true })
	for _, dz in ipairs({ -0.9, 0.9 }) do
		P(m, Vector3.new(0.4, 1.6, 1.6), CFrame.new(cx + 20.5, 0.85, cz - 24.5 + dz),
			C.black, Enum.Material.Rubber, { name = "Wave2HandTruckWheel", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 2 do
		P(m, Vector3.new(0.9, 4.2, 0.9), CFrame.new(cx + 6.5 + i * 1.4, 2.1, cz - 29.8) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(235, 240, 244), Enum.Material.SmoothPlastic,
			{ name = "Wave2WrapRoll", shape = Enum.PartType.Cylinder, collide = true })
	end
	for _, sx in ipairs({ -1, 1 }) do
		P(m, Vector3.new(1.5, 4.0, 4.0), CFrame.new(cx + sx * 21, 0.75, cz + 19) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(150, 96, 72), Enum.Material.Brick,
			{ name = "Wave2FrontPlanter", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		makeBush(m, cx + sx * 21, cz + 19, 1.05, false)
	end
	local aframe = box(m, cx + 8, 2.2, cz + 21, 4.6, 4.4, 0.3, V9.charcoal, Enum.Material.Wood, 0,
		{ name = "Wave2AFrame", collide = true, shadow = true })
	aframe.CFrame = CFrame.new(cx + 8 + OFF.x, 2.2, cz + 21 + OFF.z) * CFrame.Angles(math.rad(-14), 0, 0)
	sign(m, cx + 8, 2.5, cz + 21.6, 4.2, 3.4, 180, "SALE", "clean glass, happy shoppers", V9.terra, C.white)
end

-- Farm: barn interior visible through open bay + yard dressing.
-- Washable Extras: equipment-bay floor declared in JOB_DEFS.
local function buildFarmDressingV9(parent)
	local m = model(parent, "FarmDressingV9")
	-- equipment lean-to bay east of the barn pad (x 330..346, z 104..118)
	box(m, 338, 0.32, 111, 16.5, 0.64, 14.5, Color3.fromRGB(164, 158, 148), Enum.Material.Concrete, 0,
		{ name = "EquipBayFloor", collide = true })
	for _, p in ipairs({ { 330.6, 104.6 }, { 345.4, 104.6 }, { 330.6, 117.4 }, { 345.4, 117.4 } }) do
		box(m, p[1], 5.0, p[2], 0.7, 10, 0.7, C.woodDark, Enum.Material.Wood, 0,
			{ name = "EquipPost", collide = true, shadow = true })
	end
	for _, s in ipairs({ -1, 1 }) do
		local roofPart = box(m, 338, 11.4, 111 + s * 3.8, 17.5, 0.45, 8.6,
			Color3.fromRGB(150, 62, 52), Enum.Material.Slate, 0,
			{ name = "EquipRoof", collide = true, shadow = true })
		roofPart.CFrame = CFrame.new(338 + OFF.x, 11.4, 111 + s * 3.8 + OFF.z) * CFrame.Angles(math.rad(s * 24), 0, 0)
	end
	v9Shelf(m, CFrame.new(338, 0.6, 116.8), 11, 3, C.woodDark, 9101)
	v9TireStack(m, 333.5, 114.5, 4)
	v9Barrel(m, 343.5, 115.5, Color3.fromRGB(150, 62, 52))
	v9Barrel(m, 340.8, 115.8, Color3.fromRGB(52, 110, 180))
	v9Crate(m, 334, 1.7, 107.5, 3.6, 14)
	v9Crate(m, 334.3, 4.6, 107.2, 3.0, -8)
	-- hay bales: cylinders with wrap bands (not cubes) in the yard
	for _, p in ipairs({ { 282, 96, 20 }, { 288.5, 92, 65 }, { 276, 90, -30 }, { 318, 84, 40 } }) do
		P(m, Vector3.new(4.6, 4.8, 4.8), CFrame.new(p[1], 2.45, p[2]) * CFrame.Angles(0, math.rad(p[3]), 0),
			Color3.fromRGB(216, 188, 110), Enum.Material.Ground,
			{ name = "HayBaleRound", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		for _, off in ipairs({ -1.5, 0, 1.5 }) do
			P(m, Vector3.new(0.35, 4.95, 4.95),
				CFrame.new(p[1], 2.45, p[2]) * CFrame.Angles(0, math.rad(p[3]), 0) * CFrame.new(off, 0, 0),
				Color3.fromRGB(190, 160, 84), Enum.Material.Ground,
				{ name = "HayWrap", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- farmhouse porch dressing: swing, planters, rocking chairs
	v9Plant(m, 252, 96, 1.1)
	v9Plant(m, 268, 96, 1.1, V9.navy)
	v9Chair(m, CFrame.new(256, 0.4, 99) * CFrame.Angles(0, math.rad(160), 0), C.wood)
	v9Chair(m, CFrame.new(264, 0.4, 99) * CFrame.Angles(0, math.rad(200), 0), C.wood)
	-- yard: clothesline, wood pile, water pump, scarecrow in the crops
	for _, px in ipairs({ 258, 274 }) do
		P(m, Vector3.new(8.4, 0.35, 0.35), CFrame.new(px, 4.2, 78) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "ClothesPost", shape = Enum.PartType.Cylinder, collide = true })
	end
	P(m, Vector3.new(16, 0.08, 0.08), CFrame.new(266, 8.2, 78),
		C.white, Enum.Material.SmoothPlastic, { name = "Clothesline", shape = Enum.PartType.Cylinder, query = false })
	for i, cc in ipairs({ V9.terra, C.white, V9.teal, V9.mustard }) do
		box(m, 261 + i * 3.4, 6.7, 78, 2.6, 2.9, 0.14, cc, Enum.Material.Fabric, (i % 2) * 6 - 3,
			{ name = "Laundry", query = false })
	end
	for row = 0, 2 do
		for i = 0, 4 - row do
			P(m, Vector3.new(3.6, 1.05, 1.05),
				CFrame.new(322 + i * 1.15 + row * 0.55, 0.6 + row * 1.0, 96) * CFrame.Angles(0, 0, math.rad(90)),
				C.trunk, Enum.Material.Wood, { name = "Firewood", shape = Enum.PartType.Cylinder, collide = row == 0, shadow = true })
		end
	end
	P(m, Vector3.new(4.4, 0.55, 0.55), CFrame.new(296, 2.2, 84) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(150, 62, 52), Enum.Material.Metal, { name = "HandPump", shape = Enum.PartType.Cylinder, collide = true })
	P(m, Vector3.new(2.4, 0.35, 0.35), CFrame.new(296, 4.3, 82.9) * CFrame.Angles(math.rad(38), 0, 0),
		C.metal, Enum.Material.Metal, { name = "PumpHandle", shape = Enum.PartType.Cylinder, query = false })
	-- scarecrow
	P(m, Vector3.new(9, 0.4, 0.4), CFrame.new(344, 4.5, 76) * CFrame.Angles(0, 0, math.rad(90)),
		C.woodDark, Enum.Material.Wood, { name = "ScarecrowPost", shape = Enum.PartType.Cylinder, collide = true })
	box(m, 344, 7.0, 76, 5.6, 0.4, 0.4, C.woodDark, Enum.Material.Wood, 0, { name = "ScarecrowArms" })
	box(m, 344, 6.2, 76, 2.2, 3.2, 1.1, Color3.fromRGB(190, 90, 60), Enum.Material.Fabric, 0,
		{ name = "ScarecrowShirt", shadow = true })
	P(m, Vector3.new(1.5, 1.5, 1.5), CFrame.new(344, 8.6, 76),
		Color3.fromRGB(226, 196, 150), Enum.Material.Fabric, { name = "ScarecrowHead", shape = Enum.PartType.Ball, query = false })
	P(m, Vector3.new(2.9, 0.22, 2.9), CFrame.new(344, 9.5, 76) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(232, 196, 110), Enum.Material.Fabric, { name = "ScarecrowHat", shape = Enum.PartType.Cylinder, query = false })
	-- barn front dressing: lanterns, flower boxes, wagon
	for _, lx in ipairs({ 288, 316 }) do
		box(m, lx, 8.6, 106.2, 1.1, 1.5, 0.8, Color3.fromRGB(246, 236, 205), Enum.Material.Glass, 0,
			{ name = "BarnLantern", transp = 0.25, query = false })
		box(m, lx, 3.2, 106.4, 4.6, 1.1, 1.2, C.woodDark, Enum.Material.Wood, 0,
			{ name = "FlowerBox", collide = true })
		for i = 0, 3 do
			P(m, Vector3.new(0.95, 0.8, 0.95), CFrame.new(lx - 1.7 + i * 1.15, 4.15, 106.4),
				i % 2 == 0 and Color3.fromRGB(220, 110, 130) or C.leaf, Enum.Material.Grass,
				{ name = "FlowerBoxBloom", shape = Enum.PartType.Ball, query = false })
		end
	end
	box(m, 284, 2.2, 112, 8.5, 0.5, 4.6, C.wood, Enum.Material.WoodPlanks, 18,
		{ name = "WagonBed", collide = true, shadow = true })
	for _, off in ipairs({ { -3.2, -2.0 }, { 3.2, -2.0 }, { -3.2, 2.0 }, { 3.2, 2.0 } }) do
		P(m, Vector3.new(0.4, 3.4, 3.4),
			CFrame.new(284 + off[1], 1.75, 112 + off[2]) * CFrame.Angles(0, math.rad(18), 0),
			C.woodDark, Enum.Material.Wood, { name = "WagonWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	-- WAVE2 D2: farm second layer -- equip-bay workbench + vise + lamp,
	-- feed sacks, egg crates, porch milk cans, yard gate sign.
	-- Visual only; no new wash surfaces (farm duration already at edge).
	v9Table(m, CFrame.new(343, 0.6, 108) * CFrame.Angles(0, math.rad(90), 0), 8, 2.8, C.woodDark)
	box(m, 343, 3.6, 105.6, 1.6, 1.2, 1.2, C.metal, Enum.Material.Metal, 0,
		{ name = "Wave2BenchVise", shadow = true })
	P(m, Vector3.new(0.3, 3.2, 0.3), CFrame.new(343, 4.6, 110.4) * CFrame.Angles(math.rad(30), 0, 0),
		C.black, Enum.Material.Metal, { name = "Wave2BenchLampArm", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.2, 1.5, 1.2), CFrame.new(343, 6.0, 109.6),
		Color3.fromRGB(255, 240, 205), Enum.Material.Glass, { name = "Wave2BenchLamp", mesh = "cone", query = false, transp = 0.2 })
	for i, p in ipairs({ { 331.5, 108.5 }, { 333.2, 109.6 }, { 332.2, 107.2 } }) do
		P(m, Vector3.new(2.4, 2.0, 2.8), CFrame.new(p[1], 1.15 + (i == 3 and 1.5 or 0), p[2]),
			Color3.fromRGB(196, 176, 140), Enum.Material.Fabric,
			{ name = "Wave2FeedSack", shape = Enum.PartType.Ball, collide = i < 3, shadow = true })
	end
	for i = 0, 2 do
		box(m, 306, 0.9 + i * 1.55, 103, 4.6, 1.45, 3.4, C.wood, Enum.Material.WoodPlanks, i * 5,
			{ name = "Wave2EggCrate", collide = i == 0, shadow = true })
	end
	for _, px in ipairs({ 249.5, 270.5 }) do
		P(m, Vector3.new(1.5, 3.2, 1.5), CFrame.new(px, 1.6, 93.5),
			C.metal, Enum.Material.Metal, { name = "Wave2MilkCan", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(1.0, 0.8, 1.0), CFrame.new(px, 3.6, 93.5),
			C.metal, Enum.Material.Metal, { name = "Wave2MilkCanLid", mesh = "cone", query = false })
	end
	for i = 0, 7 do -- WAVE2 D3 gravel path sign -> barn, breaks flat lawn
		box(m, 262 + i * 7.5, 0.18, 76 + math.sin(i * 0.9) * 2.2, 6.4, 0.22, 4.6,
			Color3.fromRGB(196, 182, 158), Enum.Material.Ground, math.sin(i) * 7,
			{ name = "Wave2GravelPath", collide = true })
	end
	sign(m, 292, 5.2, 72, 15, 3.0, 180, "SUNNY ACRES", "mind the hens - wash the barn", Color3.fromRGB(150, 62, 52), C.white)
	for _, px in ipairs({ 285.5, 298.5 }) do
		box(m, px, 2.4, 72, 0.55, 4.8, 0.55, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
end

-- Non-Maple quick-site parity dressing (visual only, no new surfaces):
-- each quick template gets the same furniture/prop density as Maple.
local function buildQuickDressingV9(parent, id)
	local m = model(parent, "QuickDressingV9")
	if id == "quick_car_detail" then
		v9TireStack(m, 70, -44, 3)
		v9Shelf(m, CFrame.new(42, 0.4, -46) * CFrame.Angles(0, math.pi, 0), 9, 3, C.woodDark, 11101)
		v9Barrel(m, 66, -46, Color3.fromRGB(52, 110, 180))
		v9Plant(m, 40, -20, 1.0)
		v9DemoPanel(m, CFrame.new(72, 0.4, -30) * CFrame.Angles(0, math.rad(-90), 0), 8, 5.5)
	elseif id == "quick_playground" then
		v9Table(m, CFrame.new(36, 0.4, 54), 6.5, 3.2, C.wood)
		v9Chair(m, CFrame.new(32.5, 0.4, 54) * CFrame.Angles(0, math.rad(90), 0), V9.teal)
		v9Chair(m, CFrame.new(39.5, 0.4, 54) * CFrame.Angles(0, math.rad(-90), 0), V9.terra)
		v9Plant(m, 70, 52, 1.1)
		v9Plant(m, 38, 58, 0.95, V9.navy)
		for i, cc in ipairs({ V9.terra, V9.mustard, V9.teal }) do
			P(m, Vector3.new(1.5, 1.5, 1.5), CFrame.new(70 + i * 2.2, 0.95, 66),
				cc, Enum.Material.Rubber, { name = "PlayBall", shape = Enum.PartType.Ball, collide = true, shadow = true })
		end
	elseif id == "quick_fence_patio" then
		v9Sofa(m, CFrame.new(82.5, 0.4, -33.5) * CFrame.Angles(0, math.rad(-90), 0), 7.5, V9.sage)
		v9Rug(m, 86, -33.5, 5.5, 9, V9.sand)
		v9Plant(m, 108.5, -27.5, 1.05)
		v9FloorLamp(m, 82, -39.5)
		v9StringLights(m, 86, 7.6, -42, 112, 7.6, -26, 8)
	elseif id == "quick_food_truck" then
		v9Table(m, CFrame.new(-106, 0.4, -22), 6.5, 3.0, C.white)
		v9Chair(m, CFrame.new(-109.5, 0.4, -22) * CFrame.Angles(0, math.rad(90), 0), V9.terra)
		v9Chair(m, CFrame.new(-102.5, 0.4, -22) * CFrame.Angles(0, math.rad(-90), 0), V9.teal)
		v9Barrel(m, -142, -30, Color3.fromRGB(70, 160, 90))
		v9Plant(m, -96, -28, 1.0)
		v9StringLights(m, -132, 8.6, -24, -104, 8.6, -24, 9)
	elseif id == "quick_pool_deck" then
		v9Plant(m, 52, -52, 1.15)
		v9Plant(m, 88, -52, 1.15, V9.navy)
		v9Table(m, CFrame.new(62, 0.4, -62), 5.5, 2.6, C.white) -- pw-fix4: was on the basin, now west margin
		for i, cc in ipairs({ V9.teal, V9.mustard, V9.terra }) do
			P(m, Vector3.new(1.6, 1.6, 1.6), CFrame.new(48 + i * 3.2, 1.0, -48),
				cc, Enum.Material.Rubber, { name = "PoolBall", shape = Enum.PartType.Ball, collide = true, shadow = true })
		end
	elseif id == "quick_shed_pad" then
		v9Shelf(m, CFrame.new(260, 0.4, 40) * CFrame.Angles(0, math.pi, 0), 8, 3, C.woodDark, 11601)
		v9TireStack(m, 296, 38, 3)
		v9Barrel(m, 288, 14, Color3.fromRGB(150, 62, 52))
		v9Plant(m, 258, 16, 1.0)
		v9Crate(m, 260, 1.6, 46, 3.4, 10)
	end
end

---------------------------------------------------------------- HUB LOTS BUILT OUT (v9)
-- The three reserved lots become real company buildings: garage,
-- showroom, training lot. Hub coords (OFF=0), lot footprint 86x64.
local function v9LotBase(parent, cx, cz, padC)
	box(parent, cx, 0.24, cz, 86, 0.48, 64, padC, Enum.Material.Concrete, 0,
		{ name = "LotPad", collide = true })
	for i = 1, 5 do
		box(parent, cx - 43 + i * 14.3, 0.51, cz, 0.28, 0.06, 64, C.concreteDark, Enum.Material.Concrete, 0,
			{ query = false })
	end
	speckle(parent, cx, cz, 82, 60, 0.52, 60,
		{ Color3.fromRGB(150, 152, 154), Color3.fromRGB(205, 207, 209) }, Enum.Material.Concrete,
		math.floor(cx * 3 + cz + 7000), 0.3, 0.9)
end

local function buildHubGarage(parent, cx, cz)
	local m = model(parent, "HubGarage")
	v9LotBase(m, cx, cz, Color3.fromRGB(168, 168, 170))
	-- open-front workshop: back + side walls, roof, half-open roll door
	box(m, cx, 8, cz - 18, 56, 16, 1.4, Color3.fromRGB(196, 188, 176), Enum.Material.Brick, 0,
		{ name = "GarageBackWall", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		box(m, cx + sx * 28, 8, cz - 4, 1.4, 16, 29, Color3.fromRGB(196, 188, 176), Enum.Material.Brick, 0,
			{ name = "GarageSideWall", collide = true, shadow = true })
		for i = 0, 2 do
			box(m, cx + sx * 28.8, 10.5, cz - 13 + i * 9, 0.3, 4.6, 5.4, C.glass, Enum.Material.Glass, 0,
				{ name = "GarageWindow", transp = 0.35, query = false })
			box(m, cx + sx * 28.8, 10.5, cz - 13 + i * 9, 0.36, 0.35, 5.4, C.trim, Enum.Material.Metal, 0,
				{ query = false })
		end
	end
	box(m, cx, 16.6, cz - 4, 60, 1.1, 33, Color3.fromRGB(84, 88, 98), Enum.Material.Slate, 0,
		{ name = "GarageRoof", collide = true, shadow = true })
	box(m, cx, 14.6, cz + 10.5, 56, 3.4, 1.2, V9.navy, Enum.Material.SmoothPlastic, 0,
		{ name = "GarageFascia", shadow = true })
	sign(m, cx, 18.6, cz + 10.2, 34, 4.6, 180, "COMPANY GARAGE", "fleet service - lifts - tools", V9.navy, C.yellow)
	for i = 0, 4 do -- roll door slats, half open on the east bay
		box(m, cx + 16, 12.4 - i * 1.15, cz + 10.2, 20, 1.05, 0.35, C.metal, Enum.Material.Metal, 0,
			{ name = "RollDoorSlat", shadow = true })
	end
	box(m, cx - 16, 14.9, cz + 10.2, 20, 0.8, 0.5, C.metal, Enum.Material.Metal, 0, { name = "RollDoorDrum" })
	-- interior: lifts, tool cabinets, workbenches, tire racks, truck
	for _, lx in ipairs({ cx - 16, cx + 16 }) do
		for _, sx in ipairs({ -1, 1 }) do
			box(m, lx + sx * 5.6, 5.2, cz - 2, 1.1, 10.4, 1.1, Color3.fromRGB(240, 190, 60), Enum.Material.Metal, 0,
				{ name = "LiftPost", collide = true, shadow = true })
		end
		box(m, lx, 10.7, cz - 2, 12.4, 0.7, 1.0, Color3.fromRGB(240, 190, 60), Enum.Material.Metal, 0,
			{ name = "LiftBeam", shadow = true })
	end
	makeCar(m, cx - 16, cz - 2, 0, Color3.fromRGB(196, 52, 48), "GarageCar")
	v9ToolWall(m, CFrame.new(cx - 8, 0.5, cz - 16.9) * CFrame.Angles(0, math.pi, 0), 18)
	v9Shelf(m, CFrame.new(cx + 14, 0.5, cz - 16.2) * CFrame.Angles(0, math.pi, 0), 14, 3, C.red, 12101)
	for i = 0, 2 do
		box(m, cx - 24 + i * 4.6, 2.6, cz - 15.6, 4.2, 4.4, 2.2, C.red, Enum.Material.Metal, 0,
			{ name = "ToolCabinet", collide = true, shadow = true })
		for d = 0, 2 do
			box(m, cx - 24 + i * 4.6, 1.5 + d * 1.3, cz - 14.45, 3.6, 0.22, 0.14, C.metal, Enum.Material.Metal, 0,
				{ name = "CabinetHandle", query = false })
		end
	end
	v9Table(m, CFrame.new(cx + 24, 0.5, cz - 8) * CFrame.Angles(0, math.rad(90), 0), 9, 2.8, C.woodDark)
	v9TireStack(m, cx + 25, cz + 4, 4)
	v9TireStack(m, cx - 25, cz + 5, 3)
	v9Barrel(m, cx - 25, cz - 8, Color3.fromRGB(52, 110, 180))
	v9Barrel(m, cx + 25, cz - 14, Color3.fromRGB(240, 240, 245))
	for i = 0, 4 do
		P(m, Vector3.new(1.6, 2.5, 1.6), CFrame.new(cx - 20 + i * 10, 1.75, cz + 20),
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true })
	end
	for _, lx in ipairs({ cx - 14, cx + 14 }) do
		CONFIG.pointLight(box(m, lx, 14.6, cz - 4, 5, 0.4, 1.1, Color3.fromRGB(255, 248, 232),
			Enum.Material.Glass, 0, { name = "GarageCeilingLight", query = false, transp = 0.2 }), Color3.fromRGB(255, 242, 220), 0.75, 34)
	end
	-- back wall: stripe, high windows, banner; floor bay markings
	box(m, cx, 11.8, cz - 17.25, 56, 1.1, 0.16, V9.navy, Enum.Material.SmoothPlastic, 0,
		{ name = "GarageWallStripe", query = false })
	for i = -2, 2 do
		box(m, cx + i * 10.5, 13.6, cz - 17.25, 7.5, 2.4, 0.2, C.glass, Enum.Material.Glass, 0,
			{ name = "GarageBackWindow", transp = 0.3, query = false })
	end
	sign(m, cx, 9.6, cz - 17.1, 26, 2.6, 180, "WASH - SERVICE - REPEAT", nil, V9.terra, C.white)
	for _, lx in ipairs({ cx - 16, cx + 16 }) do
		for _, sx in ipairs({ -1, 1 }) do
			box(m, lx + sx * 7.6, 0.56, cz - 1, 0.45, 0.07, 24, C.yellow, Enum.Material.SmoothPlastic, 0,
				{ name = "BayLine", query = false })
		end
	end

	-- WAVE2 D1: garage interior second layer -- creeper under the car,
	-- parts washer, floor jack, wall clock/calendar, hose reels, oil
	-- drain, stacked crates; bay middles no longer read as empty slab.
	box(m, cx - 16, 0.72, cz - 2, 2.2, 0.35, 5.6, C.red, Enum.Material.Plastic, 8,
		{ name = "Wave2Creeper", query = false })
	for _, off in ipairs({ { -0.9, -2.3 }, { 0.9, -2.3 }, { -0.9, 2.3 }, { 0.9, 2.3 } }) do
		P(m, Vector3.new(0.45, 0.45, 0.45), CFrame.new(cx - 16 + off[1], 0.45, cz - 2 + off[2]),
			C.black, Enum.Material.Rubber, { name = "Wave2CreeperWheel", shape = Enum.PartType.Ball, query = false })
	end
	box(m, cx + 24, 2.4, cz - 14, 5.2, 4.8, 3.2, Color3.fromRGB(70, 110, 150), Enum.Material.Metal, 0,
		{ name = "Wave2PartsWasher", collide = true, shadow = true })
	box(m, cx + 24, 4.95, cz - 14, 4.6, 0.3, 2.6, Color3.fromRGB(40, 60, 80), Enum.Material.Metal, 0,
		{ name = "Wave2WasherLid", query = false })
	box(m, cx + 9, 1.15, cz + 6, 2.6, 1.4, 8.2, V9.mustard, Enum.Material.Metal, -18,
		{ name = "Wave2FloorJack", collide = true, shadow = true })
	P(m, Vector3.new(0.35, 5.2, 0.35), CFrame.new(cx + 7.2, 3.0, cz + 10.6) * CFrame.Angles(math.rad(42), 0, 0),
		C.metal, Enum.Material.Metal, { name = "Wave2JackHandle", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.3, 3.4, 3.4), CFrame.new(cx - 4, 12.6, cz - 17.2) * CFrame.Angles(0, 0, math.rad(90)),
		C.white, Enum.Material.SmoothPlastic, { name = "Wave2WallClock", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx - 4, 12.6, cz - 17.0, 0.16, 1.5, 0.1, C.black, Enum.Material.SmoothPlastic, 0, { query = false })
	box(m, cx + 6, 9.8, cz - 17.15, 6.4, 4.6, 0.16, Color3.fromRGB(250, 246, 232), Enum.Material.SmoothPlastic, 0,
		{ name = "Wave2Calendar", query = false })
	for i = 0, 2 do
		box(m, cx + 6, 10.9 - i * 1.15, cz - 17.02, 5.4, 0.5, 0.08,
			({ V9.terra, V9.teal, V9.mustard })[i + 1], Enum.Material.SmoothPlastic, 0, { query = false })
	end
	for _, sx in ipairs({ -1, 1 }) do
		P(m, Vector3.new(0.8, 3.2, 3.2), CFrame.new(cx + sx * 27.2, 6.8, cz - 11),
			Color3.fromRGB(36, 92, 140), Enum.Material.Rubber,
			{ name = "Wave2HoseReel", shape = Enum.PartType.Cylinder, shadow = true })
		P(m, Vector3.new(0.3, 2.6, 2.6), CFrame.new(cx + sx * 26.7, 3.4, cz - 11) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal, { name = "Wave2OilDrain", shape = Enum.PartType.Cylinder, collide = true })
	end
	v9Crate(m, cx - 24, 1.7, cz + 8, 3.4, -7)
	v9Crate(m, cx - 23.6, 4.6, cz + 8.3, 2.9, 11)
	box(m, cx, 0.58, cz + 8, 44, 0.08, 1.1, Color3.fromRGB(240, 200, 70), Enum.Material.SmoothPlastic, 0,
		{ name = "Wave2WalkwayLine", query = false })
	makeTree(m, cx - 38, cz + 24, 1.15, false)
	makeBush(m, cx + 36, cz + 22, 1.1, true)
end

local function buildHubShowroom(parent, cx, cz, fz)
	fz = fz or 1
	local m = model(parent, "HubShowroom")
	v9LotBase(m, cx, cz, Color3.fromRGB(206, 200, 188))
	-- glass-front showroom, front faces +Z (toward hub center street)
	box(m, cx, 8, cz - fz * 16, 52, 16, 1.4, V9.cream, Enum.Material.Brick, 0,
		{ name = "ShowroomBackWall", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		box(m, cx + sx * 26, 8, cz - fz * 2, 1.4, 16, 29, V9.cream, Enum.Material.Brick, 0,
			{ name = "ShowroomSideWall", collide = true, shadow = true })
	end
	for i = -2, 2 do
		if i ~= 0 then
			box(m, cx + i * 10.2, 6.2, cz + fz * 12.5, 9.2, 11.6, 0.4, C.glass, Enum.Material.Glass, 0,
				{ name = "ShowroomGlass", transp = 0.32, collide = true })
			box(m, cx + i * 10.2, 6.2, cz + fz * 12.75, 0.4, 11.6, 0.25, C.trim, Enum.Material.Metal, 0,
				{ query = false })
		end
	end
	box(m, cx, 13.6, cz + fz * 12.5, 52, 3.2, 1.2, V9.teal, Enum.Material.SmoothPlastic, 0,
		{ name = "ShowroomFascia", shadow = true })
	box(m, cx, 16.2, cz - fz * 2, 56, 1.0, 32, Color3.fromRGB(84, 88, 98), Enum.Material.Slate, 0,
		{ name = "ShowroomRoof", collide = true, shadow = true })
	sign(m, cx, 18.4, cz + fz * 12.2, 36, 4.4, (fz == 1 and 180 or 0), "PRESSURE PRO SHOWROOM", "see the stripe before you buy", V9.teal, C.white)
	-- interior: pedestal wands, demo facade, sofa corner, counter
	local cols = { Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
		Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120), Color3.fromRGB(250, 210, 60) }
	local names = { "FAN", "JET", "TURBO", "SURFACE", "FOAM" }
	for i = 0, 4 do
		local px = cx - 18 + i * 9
		P(m, Vector3.new(3.6, 2.6, 2.6), CFrame.new(px, 2.3, cz + fz * 8.6) * CFrame.Angles(0, 0, math.rad(90)),
			C.trim, Enum.Material.Marble, { name = "Pedestal", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.35, 3.4, 0.35), CFrame.new(px, 6.2, cz + fz * 8.6) * CFrame.Angles(0, 0, math.rad(58)),
			cols[i + 1], Enum.Material.Metal, { name = "ShowWand", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.0, 1.25, 1.0), CFrame.new(px + 1.35, 7.35, cz + fz * 8.6),
			cols[i + 1], Enum.Material.Metal, { name = "ShowTip", mesh = "cone", query = false })
		sign(m, px, 3.1, cz + fz * 10.2, 5.6, 1.5, (fz == 1 and 180 or 0), names[i + 1], nil, V9.navy, C.white)
	end
	v9DemoPanel(m, CFrame.new(cx - 14, 0.5, cz - fz * 12.5) * CFrame.Angles(0, fz == 1 and math.pi or 0, 0), 15, 8.5)
	sign(m, cx - 14, 11.2, cz - fz * 12.3, 13, 2.0, (fz == 1 and 180 or 0), "ONE PASS. CRISP LINE.", nil, V9.terra, C.white)
	v9Sofa(m, CFrame.new(cx + 14, 0.5, cz - fz * 10.5) * CFrame.Angles(0, fz == 1 and 0 or math.pi, 0), 9, V9.sage)
	v9Rug(m, cx + 14, cz - fz * 6.5, 11, 7, V9.sand)
	v9Table(m, CFrame.new(cx + 14, 0.5, cz - fz * 6.8), 4.6, 2.4, C.woodDark)
	v9Plant(m, cx + 22.5, cz - fz * 12.5, 1.25)
	v9Plant(m, cx - 23.5, cz + fz * 9.5, 1.1, V9.navy)
	v9Shelf(m, CFrame.new(cx + 23.8, 0.5, cz + fz * 2) * CFrame.Angles(0, math.rad(90), 0), 12, 3, C.woodDark, 13101)
	box(m, cx + 2, 2.1, cz - fz * 12.8, 10, 3.4, 2.8, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "ShowroomCounter", collide = true, shadow = true })
	CONFIG.pointLight(box(m, cx, 14.2, cz, 6, 0.4, 1.2, Color3.fromRGB(255, 248, 232),
		Enum.Material.Glass, 0, { name = "ShowroomLight", query = false, transp = 0.2 }), Color3.fromRGB(255, 242, 220), 0.75, 38)
	-- forecourt: demo driveway strip + planters + bench
	box(m, cx - 12, 0.62, cz + fz * 22, 20, 0.28, 10, C.concrete, Enum.Material.Concrete, 0,
		{ name = "DemoDriveway", collide = true })
	box(m, cx - 17, 0.8, cz + fz * 22, 9.6, 0.1, 9.6, Color3.fromRGB(104, 88, 62), Enum.Material.Ground, 0,
		{ name = "DemoDriveDirt", query = false, transp = 0.2 })
	box(m, cx - 12.4, 0.86, cz + fz * 22, 1.7, 0.08, 9.6, Color3.fromRGB(232, 226, 210), Enum.Material.Concrete, 0,
		{ name = "DemoDriveStripe", query = false })
	v9Plant(m, cx + 18, cz + fz * 21, 1.15)
	v9Table(m, CFrame.new(cx + 8, 0.5, cz + fz * 22), 6.5, 2.0, C.wood)
	v9Plant(m, cx - 7.5, cz + fz * 15.5, 1.1)
	v9Plant(m, cx + 7.5, cz + fz * 15.5, 1.1, V9.navy)
	for i = 0, 3 do
		local awn = box(m, cx - 6 + i * 4, 11.9, cz + fz * 14.6, 4, 0.28, 4.6,
			i % 2 == 0 and V9.teal or C.white, Enum.Material.Fabric, 0, { name = "ShowroomAwning", shadow = true })
		awn.CFrame = CFrame.new(cx - 6 + i * 4, 11.9, cz + fz * 14.6) * CFrame.Angles(math.rad(fz * 22), 0, 0)
	end

	-- WAVE2 D1: showroom second layer -- runner rug to the demo wall,
	-- brochure rack, price-tag stands, wall banner stripes, track
	-- lights; entrance no longer reads as bare slab + dark counter.
	box(m, cx - 7, 0.56, cz, 8.6, 0.1, 26, V9.teal, Enum.Material.Fabric, 0,
		{ name = "Wave2RunnerRug", query = false })
	box(m, cx - 7, 0.62, cz, 6.8, 0.06, 24.4, Color3.fromRGB(210, 224, 220), Enum.Material.Fabric, 0,
		{ name = "Wave2RunnerInner", query = false })
	for i = 0, 4 do
		box(m, cx - 18 + i * 9, 1.15, cz + fz * 11.6, 2.4, 2.3, 0.5, C.woodDark, Enum.Material.Wood, 0,
			{ name = "Wave2PriceStand", collide = true })
		box(m, cx - 18 + i * 9, 2.05, cz + fz * 11.95, 2.0, 0.9, 0.12, C.white, Enum.Material.SmoothPlastic, 0,
			{ name = "Wave2PriceCard", query = false })
	end
	box(m, cx + 24.5, 3.2, cz - fz * 6, 1.2, 6.4, 7.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "Wave2BrochureRack", collide = true, shadow = true })
	for i = 0, 3 do
		box(m, cx + 23.8, 1.8 + i * 1.5, cz - fz * 6, 0.5, 1.1, 6.6,
			({ V9.terra, V9.mustard, V9.teal, V9.sage })[i + 1], Enum.Material.SmoothPlastic, 0,
			{ name = "Wave2Brochure", query = false })
	end
	for i, cc in ipairs({ V9.teal, V9.mustard, V9.terra }) do
		box(m, cx - 16 + i * 16, 13.4, cz - fz * 15.2, 13, 1.1, 0.16, cc, Enum.Material.Fabric, 0,
			{ name = "Wave2BannerStripe", query = false })
	end
	for i = -1, 1 do
		box(m, cx + i * 14, 15.3, cz + fz * 6, 8, 0.35, 0.8, C.black, Enum.Material.Metal, 0,
			{ name = "Wave2TrackLight", query = false })
		for k = -1, 1 do
			P(m, Vector3.new(0.9, 1.3, 0.9), CFrame.new(cx + i * 14 + k * 2.8, 14.5, cz + fz * 6),
				Color3.fromRGB(255, 244, 214), Enum.Material.Glass,
				{ name = "Wave2TrackHead", mesh = "cone", query = false, transp = 0.2 })
		end
	end
	v9Plant(m, cx + 5.5, cz + fz * 13.5, 1.0, V9.terra)
	v9Plant(m, cx - 5.5, cz + fz * 13.5, 1.0, V9.teal)
	makeTree(m, cx - 38, cz + fz * 24, 1.1, true)
	makeTree(m, cx + 38, cz + fz * 24, 1.15, false)
end

local function buildHubTraining(parent, cx, cz, fz)
	fz = fz or 1
	local m = model(parent, "HubTraining")
	v9LotBase(m, cx, cz, Color3.fromRGB(178, 176, 170))
	sign(m, cx - 27, 9.2, cz + fz * 27, 24, 4.0, (fz == 1 and 180 or 0), "TRAINING LOT", "practice surfaces - no pay, all pride", V9.olive, C.white)
	for _, px in ipairs({ cx - 37, cx - 17 }) do
		box(m, px, 3.6, cz + fz * 27, 0.65, 7.2, 0.65, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	-- practice wall run: siding / brick / fence / garage-door panels
	local panels = {
		{ Color3.fromRGB(168, 198, 226), Enum.Material.WoodPlanks, "SIDING" },
		{ Color3.fromRGB(176, 96, 74), Enum.Material.Brick, "BRICK" },
		{ Color3.fromRGB(226, 228, 230), Enum.Material.Metal, "GARAGE DOOR" },
		{ Color3.fromRGB(150, 110, 80), Enum.Material.WoodPlanks, "FENCE" },
	}
	for i, p in ipairs(panels) do
		local px = cx - 27 + (i - 1) * 18
		local panelPart = box(m, px, 5.6, cz - fz * 20, 15, 11.2, 0.9, p[1], p[2], 0,
			{ name = "PracticePanel", collide = true, shadow = true,
			tex = ({ "siding", "brick", "metal", "wood" })[i], texFaces = fz == 1 and "Back" or "Front" })
		if i == 1 then -- MODELS round2 P1: harvested dirty-siding texture
			CONFIG.applyMuseTexture(panelPart, "PW_DirtySidingWall",
				fz == 1 and "Back" or "Front", 15, 11.2)
		end
		box(m, px - 3.7, 5.6, cz - fz * 19.45, 7.4, 10.6, 0.14, Color3.fromRGB(104, 92, 64), Enum.Material.Ground, 0,
			{ name = "PracticeDirt", query = false, transp = 0.22 })
		box(m, px - 0.4, 5.6, cz - fz * 19.36, 1.6, 10.6, 0.1, Color3.fromRGB(238, 234, 222), Enum.Material.Concrete, 0,
			{ name = "PracticeStripe", query = false })
		for _, sx in ipairs({ -1, 1 }) do
			box(m, px + sx * 6.8, 2.2, cz - fz * 18.2, 0.55, 4.4, 2.6, C.woodDark, Enum.Material.Wood, 0,
				{ name = "PanelBrace", collide = true })
		end
		sign(m, px, 12.6, cz - fz * 19.6, 11, 1.9, fz == 1 and 180 or 0, p[3], nil, V9.charcoal, C.white)
	end
	-- roof-slope mock + scaffold
	local slope = box(m, cx - 24, 6.4, cz + fz * 8, 20, 0.55, 15, Color3.fromRGB(96, 84, 78), Enum.Material.Slate, 0,
		{ name = "PracticeRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
	slope.CFrame = CFrame.new(cx - 24, 6.4, cz + fz * 8) * CFrame.Angles(math.rad(26 * fz), 0, 0)
	for i = 1, 5 do
		local row = box(m, cx - 24, 3.4 + i * 1.35, cz + fz * 13.6 - i * 2.45, 20, 0.2, 1.1,
			Color3.fromRGB(78, 68, 62), Enum.Material.Slate, 0, { name = "PracticeShingle", query = false })
		row.CFrame = CFrame.new(cx - 24, 3.4 + i * 1.35, cz + fz * 13.6 - i * 2.45) * CFrame.Angles(math.rad(26 * fz), 0, 0)
	end
	for _, off in ipairs({ { -3, -4 }, { 3, -4 }, { -3, 4 }, { 3, 4 } }) do
		P(m, Vector3.new(0.45, 9.6, 0.45), CFrame.new(cx - 8 + off[1], 4.8, cz + fz * 8 + off[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 190, 60), Enum.Material.Metal,
			{ name = "TrainingScaffoldPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	end
	box(m, cx - 8, 9.75, cz + fz * 8, 7.4, 0.45, 9.4, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "TrainingScaffoldDeck", collide = true, shadow = true })
	-- driveway pad with expansion joints + oil demo + cones course
	CONFIG.applyMuseTexture(box(m, cx + 18, 0.66, cz + fz * 10, 30, 0.32, 20, C.concrete, Enum.Material.Concrete, 0,
		{ name = "PracticeDriveway", collide = true, tex = "concrete", texFaces = "Top" }),
		"PW_DirtyDrivewayPanel", "Top", 12, 12) -- MODELS round2 P1
	for i = 1, 3 do
		box(m, cx + 18, 0.85, cz + fz * 2.5 + i * 5, 30, 0.06, 0.35, C.concreteDark, Enum.Material.Concrete, 0,
			{ query = false })
	end
	P(m, Vector3.new(0.08, 6.5, 5), CFrame.new(cx + 12, 0.86, cz + fz * 12) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(38, 36, 40), Enum.Material.SmoothPlastic,
		{ name = "PracticeOil", shape = Enum.PartType.Cylinder, query = false, transp = 0.3, refl = 0.4 })
	for i = 0, 5 do
		P(m, Vector3.new(1.6, 2.5, 1.6), CFrame.new(cx + 6 + i * 5.2, 1.75, cz + fz * 23.5),
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true })
	end
	-- spigot + hose reel + bench + shade pergola
	makeHydrant(m, cx + 34, cz - fz * 6)
	table.insert(refillPoints, { pos = Vector3.new(cx + 34, 2, cz - fz * 6), on = true })
	P(m, Vector3.new(1.1, 3.6, 3.6), CFrame.new(cx + 33, 2.4, cz - fz * 12),
		C.red, Enum.Material.Metal, { name = "TrainingHoseReel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			box(m, cx + 30 + sx * 7, 4.4, cz + fz * 16 + sz * 5, 0.6, 8.8, 0.6, C.woodDark, Enum.Material.Wood, 0,
				{ name = "ShadePost", collide = true, shadow = true })
		end
	end
	for i = 0, 5 do
		box(m, cx + 24.5 + i * 2.2, 9.1, cz + fz * 16, 0.5, 0.5, 12.4, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "ShadeBeam", shadow = true })
	end
	v9Table(m, CFrame.new(cx + 30, 0.5, cz + fz * 16), 7, 3.0, C.wood)
	v9Plant(m, cx - 36, cz + fz * 20, 1.15)
	v9Plant(m, cx + 38, cz - fz * 22, 1.05, V9.navy)

	-- WAVE2 D1: training lot second layer -- scoreboard, water cooler,
	-- clipboard stand, stacked buckets, ladder rack under the pergola.
	-- CrewA declutter: STRIPE SCOREBOARD board removed (stats live
	-- in the CAREER tab). Footprint is now a modeled stripe demo:
	-- dirty / foam / clean panels on a low plinth, no text board.
	box(m, cx + 30, 0.6, cz - fz * 24, 17, 1.2, 3.2, C.concrete,
		Enum.Material.Concrete, 0, { name = "StripeDemoPlinth", collide = true, shadow = true, tex = "concrete" })
	for i, panel in ipairs({ { Color3.fromRGB(96, 74, 52), "stucco" },
		{ Color3.fromRGB(238, 246, 250), "stucco" },
		{ Color3.fromRGB(196, 224, 238), "marble" } }) do
		box(m, cx + 24.6 + (i - 1) * 5.4, 4.6, cz - fz * 24, 5.0, 6.8, 0.7,
			panel[1], Enum.Material.Concrete, 0,
			{ name = "StripeDemoPanel", collide = true, shadow = true, tex = panel[2] })
	end
	for i = 0, 5 do -- foam edge down the middle panel + dirt streaks left
		P(m, Vector3.new(0.95, 0.95, 0.95),
			CFrame.new(cx + 27.9, 2.2 + i * 1.05, cz - fz * 24 + fz * 0.55),
			C.white, Enum.Material.SmoothPlastic,
			{ name = "StripeDemoFoam", shape = Enum.PartType.Ball, query = false, transp = 0.18, refl = 0.4 })
		box(m, cx + 23.2 + (i % 3) * 1.5, 5.4 - (i % 2) * 1.6, cz - fz * 24 + fz * 0.42,
			0.7, 3.4 - (i % 3) * 0.7, 0.12, Color3.fromRGB(70, 54, 36),
			Enum.Material.Ground, 0, { name = "StripeDemoStreak", query = false })
	end
	P(m, Vector3.new(1.7, 4.6, 1.7), CFrame.new(cx + 36, 2.3, cz + fz * 11),
		C.white, Enum.Material.SmoothPlastic, { name = "Wave2WaterCooler", shape = Enum.PartType.Cylinder, collide = true })
	P(m, Vector3.new(1.3, 2.2, 1.3), CFrame.new(cx + 36, 5.6, cz + fz * 11),
		Color3.fromRGB(120, 190, 235), Enum.Material.Glass,
		{ name = "Wave2CoolerBottle", shape = Enum.PartType.Cylinder, query = false, transp = 0.3 })
	box(m, cx - 34, 2.6, cz + fz * 2, 0.5, 5.2, 0.5, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	box(m, cx - 34, 5.6, cz + fz * 2, 3.2, 4.2, 0.24, Color3.fromRGB(250, 246, 232), Enum.Material.SmoothPlastic, 0,
		{ name = "Wave2Clipboard", query = false })
	for i = 0, 2 do
		P(m, Vector3.new(1.9, 2.4, 1.9), CFrame.new(cx + 24, 1.2 + i * 1.7, cz - fz * 14),
			({ V9.teal, V9.mustard, V9.terra })[i + 1], Enum.Material.Plastic,
			{ name = "Wave2BucketStack", mesh = "cone", collide = i == 0, shadow = true })
	end
	for i = 0, 2 do
		box(m, cx - 38 + i * 1.6, 5.4, cz - fz * 8, 0.45, 10.8, 1.6, C.metal, Enum.Material.Metal, 0,
			{ name = "Wave2LadderRack", collide = true, shadow = true })
	end
	makeTree(m, cx - 38, cz - fz * 24, 1.2, false)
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
	local gateOpen, gateAngle, gateGen = false, 0, 0 -- pw-fix4 swing gen guard
	local gateAnchorX, gateAnchorZ = lotXZ(spec, aFree, 8)
	addPrompt(promptAnchor(lot, gateAnchorX, 3, gateAnchorZ, "GatePrompt"), "Open / close gate", "Side gate",
		function(player)
			gateOpen = not gateOpen
			local target = gateOpen and (-gs * fz * math.rad(102)) or 0
			local from = gateAngle
			gateGen += 1
			local myGen = gateGen
			task.spawn(function()
				for i = 1, 20 do -- pw-fix4: 20x0.03 ease-out (~0.6s, was 0.3s linear)
					if myGen ~= gateGen then return end
					local t = i / 20
					gateAngle = from + (target - from) * (1 - (1 - t) ^ 3)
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
	-- concrete pad strip along the garage outer wall (retune dirt surface)
	local gpX, gpZ = lotXZ(spec, gs * 34, 0)
	box(lot, gpX, 0.16, gpZ, 3.4, 0.32, 44, C.concrete, Enum.Material.Concrete, 0,
		{ name = "GarageSidePad", collide = true })
	-- low retaining wall inside the back fence (retune dirt surface)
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
	-- movable patio set (table, chairs, umbrella) - dirt hides underneath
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
		"Patio set slid aside - look at the dirt under there!")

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
	addPrompt(promptAnchor(lot, ladX, 2.4, ladZ, "LadderPrompt"), "Climb ladder", "Scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(topX + ox, 12.6, topZ + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "Up on the scaffold - upper wall and roofline dirt is in reach.") end
		end)
	addPrompt(promptAnchor(lot, topX, 12.4, topZ, "LadderDownPrompt"), "Climb down", "Scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local gx, gz = lotXZ(spec, -gs * 18.5, 12)
			if root then root.CFrame = CFrame.new(gx + ox, 3.2, gz + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)
	-- roof access (retune: roof slopes + garage roof are dirt now). From the
	-- scaffold deck, climb onto the free-side roof edge; the ridge prompt
	-- climbs back down. Roof slabs collide and the slope is walkable, and
	-- the garage roof is a drop from the main roof's garage-side edge.
	local roofX, roofZ = lotXZ(spec, -gs * 12, 0)
	addPrompt(promptAnchor(lot, topX, 12.4, topZ - fz * 9, "RoofPrompt"), "Climb onto roof", "Roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(roofX + ox, 23.4, roofZ + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "On the roof - shingle algae on both slopes, garage roof too. Mind the edge!") end
		end)
	addPrompt(promptAnchor(lot, roofX, 22.6, roofZ, "RoofDownPrompt"), "Climb down to scaffold", "Roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(topX + ox, 12.6, topZ + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)

	-- wall spigot on the back wall: toggles a local refill point
	local spX, spZ = lotXZ(spec, gs * 10, -spec.d / 2 - 0.7)
	P(lot, Vector3.new(0.55, 1.8, 0.55), CFrame.new(spX, 2.6, spZ) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "SpigotPipe", shape = Enum.PartType.Cylinder, collide = true })
	local wheel = P(lot, Vector3.new(1.5, 0.35, 1.5), CFrame.new(spX, 3.7, spZ) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(60, 190, 90), Enum.Material.Metal, { name = "SpigotWheel", shape = Enum.PartType.Cylinder, shadow = true }) -- green = on
	P(lot, Vector3.new(2.6, 0.8, 2.6), CFrame.new(spX + 2.4, 1.9, spZ),
		Color3.fromRGB(52, 140, 80), Enum.Material.Plastic, { name = "HoseCoil", shape = Enum.PartType.Cylinder, shadow = true })
	local spigotEntry = { pos = Vector3.new(spX + ox, 2, spZ - fz * 2 + oz), on = true } -- CREW-A: spigots start ON; empty-tank first-timers must not need a hidden toggle before refill works
	table.insert(refillPoints, spigotEntry)
	addPrompt(promptAnchor(lot, spX, 3.2, spZ, "SpigotPrompt"), "Refill here (spigot on)", "Wall spigot",
		function(player)
			-- One-way ON: spigots start on and can never be toggled
			-- off -- an empty-tank player mashing E here used to
			-- disable their own refill and not know why it stopped.
			spigotEntry.on = true
			wheel.Color = Color3.fromRGB(60, 190, 90)
			if toast then
				toast(player, "Spigot is on - stand here and your tank refills by itself.")
			end
		end)

	-- movable bins beside the garage (dirt pad underneath)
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
		railFence(lot, dhX - 7, dhZ + fz * 7, dhX + 7, dhZ + fz * 7, C.wood)
		railFence(lot, dhX - 7, dhZ + fz * 7, dhX - 7, dhZ - fz * 4, C.wood)
		railFence(lot, dhX + 7, dhZ + fz * 7, dhX + 7, dhZ - fz * 4, C.wood)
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
	buildHouseInteriorV9(lot, spec) -- v9 screened patio + garage bay interiors
	return lot
end

---------------------------------------------------------------- WORLD LAYOUT (v6 hub + private sites)
-- Street helpers shared by the hub and every site frontage.
local function roadEW(parent, x1, x2, z, w)
	local len = x2 - x1
	-- DEEP4: segmented <=65-stud slabs so asphalt tex stays crisp
	local nseg = math.max(1, math.ceil(len / 65))
	for i = 0, nseg - 1 do
		box(parent, x1 + len * (i + 0.5) / nseg, 0.08, z, len / nseg, 0.16, w, C.asphalt, Enum.Material.Asphalt, 0,
			{ name = "Road", collide = true, tex = "asphalt", texFaces = "Top" })
	end
	for _, s in ipairs({ -1, 1 }) do
		box(parent, (x1 + x2) / 2, 0.2, z + s * (w / 2 - 1.2), len, 0.06, 0.55,
			C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	for x = x1 + 18, x2 - 10, 36 do
		box(parent, x, 0.2, z, 6, 0.06, 0.7, C.yellow, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	speckle(parent, (x1 + x2) / 2, z, len - 4, w - 3, 0.19, math.min(90, math.floor(len / 5)),
		{ Color3.fromRGB(82, 84, 90), Color3.fromRGB(44, 45, 50), Color3.fromRGB(104, 106, 112) },
		Enum.Material.Asphalt, math.floor(z * 3 + len), 0.3, 1.1)
	for x = x1 + 26, x2 - 16, 52 do -- patched-asphalt rectangles, worn not flat
		box(parent, x, 0.17, z + ((x * 7) % 3 - 1) * w * 0.18, 15, 0.04, w * 0.42,
			Color3.fromRGB(70, 71, 76), Enum.Material.Asphalt, 0, { query = false, transp = 0.35 })
	end
end

local function roadNS(parent, x, z1, z2, w)
	local len = z2 - z1
	local nseg = math.max(1, math.ceil(len / 65)) -- DEEP4 segmented
	for i = 0, nseg - 1 do
		box(parent, x, 0.08, z1 + len * (i + 0.5) / nseg, w, 0.16, len / nseg, C.asphalt, Enum.Material.Asphalt, 0,
			{ name = "Road", collide = true, tex = "asphalt", texFaces = "Top" })
	end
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
	local len = x2 - x1
	local nseg = math.max(1, math.ceil(len / 65)) -- DEEP4 segmented
	for i = 0, nseg - 1 do
		box(parent, x1 + len * (i + 0.5) / nseg, 0.22, z, len / nseg, 0.44, 6.5, C.concrete, Enum.Material.Concrete, 0,
			{ name = "Sidewalk", collide = true, tex = "concrete", texFaces = "Top" })
	end
	for x = x1 + 6, x2 - 3, 12 do -- expansion joints every 12 studs
		box(parent, x, 0.47, z, 0.32, 0.05, 6.5, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	box(parent, (x1 + x2) / 2, 0.46, z, len, 0.04, 0.28, C.concreteDark,
		Enum.Material.Concrete, 0, { query = false }) -- longitudinal joint
	speckle(parent, (x1 + x2) / 2, z, x2 - x1 - 4, 5.6, 0.47, math.min(60, math.floor((x2 - x1) / 7)),
		{ Color3.fromRGB(152, 148, 140), Color3.fromRGB(202, 198, 190), Color3.fromRGB(168, 160, 148) },
		Enum.Material.Concrete, math.floor(z * 5 + x2), 0.25, 0.7)
end

local function parkingPad(parent, x, z, w, d)
	box(parent, x, 0.12, z, w, 0.24, d, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "ParkingPad", collide = true, tex = "asphalt", texFaces = "Top" })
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
	-- Crew A: golden-angle grove, not a 4-wide grid -- big anchor
	-- tree near centre, smaller/younger toward the edge, understory
	-- bush between trunks so the cluster reads as a planted grove
	local phase = rng:NextNumber(0, 6.283)
	for i = 1, n do
		local a = phase + i * 2.39996
		local rr = spread * math.sqrt(i / math.max(n, 1)) * rng:NextNumber(0.75, 1.15)
		local gx, gz = cx + math.cos(a) * rr, cz + math.sin(a) * rr
		local age = 1.55 - 0.55 * (i / math.max(n, 1))
		makeTree(parent, gx, gz, age * rng:NextNumber(0.85, 1.1), rng:NextNumber() < 0.4)
		if i % 3 == 0 then
			makeBush(parent, gx + rng:NextNumber(-7, 7), gz + rng:NextNumber(-7, 7),
				rng:NextNumber(0.8, 1.2), rng:NextNumber() < 0.5)
		end
	end
end

local function buildShop()
	local ox, oz = OFF.x, OFF.z
	local shop = model(world, "Shop")
	local cx, cz = -152, -58 -- built at OFF(+152,0) -> hub shop (0,-58), front +Z
	-- floor, back + side walls, open storefront with glass wings
	box(shop, cx, 0.3, cz, 40, 0.6, 30, Color3.fromRGB(196, 200, 204), Enum.Material.Marble, 0, { name = "ShopFloor", collide = true, tex = "concrete", texFaces = "Top" })
	for tx = -3, 3 do -- v7 floor tile grid
		box(shop, cx + tx * 5.7, 0.63, cz, 0.18, 0.05, 30, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	for tz = -2, 2 do
		box(shop, cx, 0.63, cz + tz * 6, 40, 0.05, 0.18, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	speckle(shop, cx, cz, 38, 28, 0.64, 40,
		{ Color3.fromRGB(170, 176, 182), Color3.fromRGB(220, 224, 228) }, Enum.Material.Marble, 4242, 0.3, 0.9)
	CONFIG.applyMuseTexture(box(shop, cx, 8, cz - 15, 40, 16, 1.2, Color3.fromRGB(70, 98, 124), Enum.Material.Brick, 0, { name = "BackWall", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front" }), "Mat_BrickWall", "Back,Front", 8, 8) -- MODELS round2: harvested brick wins
	CONFIG.applyMuseTexture(box(shop, cx - 20, 8, cz, 1.2, 16, 30, Color3.fromRGB(70, 98, 124), Enum.Material.Brick, 0, { name = "SideWallW", collide = true, shadow = true, tex = "brick", texFaces = "Left,Right" }), "Mat_BrickWall", "Left,Right", 8, 8)
	CONFIG.applyMuseTexture(box(shop, cx + 20, 8, cz, 1.2, 16, 30, Color3.fromRGB(70, 98, 124), Enum.Material.Brick, 0, { name = "SideWallE", collide = true, shadow = true, tex = "brick", texFaces = "Left,Right" }), "Mat_BrickWall", "Left,Right", 8, 8)
	for _, sx in ipairs({ -14.5, 14.5 }) do -- glass storefront wings, 11-wide open entrance in middle
		-- CrewB facade: deep teal glass + dark bronze mullions (pale
		-- glass/white frames washed out to a blank slab from spawn)
		box(shop, cx + sx, 6.8, cz + 15, 11, 10.4, 0.5, Color3.fromRGB(52, 104, 132),
			Enum.Material.Glass, 0, { name = "StoreGlass", transp = 0.24, collide = true, refl = 0.35 })
		box(shop, cx + sx, 12.6, cz + 15, 11.4, 1.2, 0.95, Color3.fromRGB(34, 48, 62), Enum.Material.Metal)
		-- brick/stone base course under the glass + stone sill cap
		box(shop, cx + sx, 0.95, cz + 15.15, 11.4, 1.9, 1.1, Color3.fromRGB(154, 84, 62),
			Enum.Material.Brick, 0, { name = "StoreBaseBrick", collide = true, shadow = true, tex = "brick", texFaces = "Back" })
		box(shop, cx + sx, 2.05, cz + 15.3, 11.8, 0.45, 1.45, Color3.fromRGB(232, 222, 200),
			Enum.Material.Marble, 0, { name = "StoreBaseSill", shadow = true })
		for i = -1, 1 do
			box(shop, cx + sx + i * 3.6, 6.8, cz + 15.05, 0.62, 10.6, 0.85,
				Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0, { name = "StoreMullion", shadow = true })
		end
		-- diagonal sheen streaks so the panes read as glass at distance
		for _, gx in ipairs({ -2.6, 2.2 }) do
			P(shop, Vector3.new(1.15, 9.6, 0.12),
				CFrame.new(cx + sx + gx, 6.9, cz + 15.42) * CFrame.Angles(0, 0, math.rad(18)),
				Color3.fromRGB(205, 235, 250), Enum.Material.Glass,
				{ name = "StoreGlassSheen", query = false, transp = 0.55, refl = 0.5 })
		end
		-- window display behind the glass: plinth, colour back panel,
		-- three oversized products (nozzle cones / foam bottles / coil)
		box(shop, cx + sx, 1.15, cz + 12.7, 10.4, 2.3, 2.6, C.woodDark, Enum.Material.WoodPlanks, 0,
			{ name = "WindowDisplayPlinth", collide = true, shadow = true, tex = "wood", texFaces = "Back,Top" })
		box(shop, cx + sx, 6.4, cz + 11.15, 10.4, 8.6, 0.4,
			sx < 0 and Color3.fromRGB(18, 96, 110) or Color3.fromRGB(146, 52, 44),
			Enum.Material.WoodPlanks, 0, { name = "WindowDisplayBack", shadow = true, tex = "siding", texFaces = "Back" })
		local dispCols = { Color3.fromRGB(240, 150, 36), Color3.fromRGB(220, 60, 60), Color3.fromRGB(64, 180, 220) }
		for i = 1, 3 do
			local dx = cx + sx - 3.5 + (i - 1) * 3.5
			box(shop, dx, 2.75, cz + 12.7, 2.5, 0.9, 2.2, Color3.fromRGB(232, 222, 200),
				Enum.Material.Marble, 0, { name = "WindowDisplayStand", shadow = true })
			P(shop, Vector3.new(1.7, 3.1, 1.7), CFrame.new(dx, 4.8, cz + 12.7),
				dispCols[i], Enum.Material.Metal,
				{ name = "WindowDisplayNozzle", mesh = "cone", query = false, refl = 0.3 })
			P(shop, Vector3.new(0.55, 2.2, 0.55), CFrame.new(dx, 3.55, cz + 12.7),
				C.black, Enum.Material.Metal, { name = "WindowDisplayStem", shape = Enum.PartType.Cylinder, query = false })
			P(shop, Vector3.new(1.05, 1.05, 1.05), CFrame.new(dx, 6.75, cz + 12.7),
				Color3.fromRGB(255, 244, 214), Enum.Material.Glass,
				{ name = "WindowDisplayLamp", shape = Enum.PartType.Ball, query = false, transp = 0.15 })
		end
	end
	-- stone corner + bay pilasters with bases/capitals: vertical
	-- articulation that survives the 73-stud spawn read
	for _, px in ipairs({ -20.1, -8.35, 8.35, 20.1 }) do
		box(shop, cx + px, 6.4, cz + 15.35, 2.1, 12.8, 1.7, Color3.fromRGB(226, 214, 192),
			Enum.Material.Marble, 0, { name = "ShopPilaster", collide = true, shadow = true, tex = "marble", texFaces = "Back" })
		box(shop, cx + px, 13.15, cz + 15.45, 2.9, 0.85, 2.1, Color3.fromRGB(196, 182, 156),
			Enum.Material.Marble, 0, { name = "ShopPilasterCapital", shadow = true })
		box(shop, cx + px, 0.75, cz + 15.45, 2.9, 1.5, 2.1, Color3.fromRGB(154, 84, 62),
			Enum.Material.Brick, 0, { name = "ShopPilasterBase", collide = true, shadow = true, tex = "brick", texFaces = "Back" })
	end
	-- round 5 detail: side walls were flat navy slabs from spawn;
	-- exterior windows with frames/mullions, battens, mural sign
	for _, sx in ipairs({ -1, 1 }) do
		for wz = -9, 9, 9 do
			box(shop, cx + sx * 20.7, 9.5, cz + wz, 0.5, 7.0, 7.0, Color3.fromRGB(232, 222, 200), Enum.Material.Marble, 0,
				{ name = "ShopSideWindowFrame", shadow = true })
			box(shop, cx + sx * 20.9, 9.5, cz + wz, 0.35, 6.0, 6.0, Color3.fromRGB(52, 104, 132), Enum.Material.Glass, 0,
				{ name = "ShopSideWindow", transp = 0.24, refl = 0.35 })
			box(shop, cx + sx * 21.1, 9.5, cz + wz, 0.3, 6.0, 0.5, Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0,
				{ name = "ShopSideMullion", shadow = true })
			box(shop, cx + sx * 21.1, 9.5, cz + wz, 0.3, 0.5, 6.0, Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0,
				{ name = "ShopSideMullion", shadow = true })
			box(shop, cx + sx * 20.95, 13.25, cz + wz, 0.9, 0.7, 7.8, Color3.fromRGB(196, 182, 156), Enum.Material.Marble, 0,
				{ name = "ShopSideWindowHeader", shadow = true })
			box(shop, cx + sx * 21.0, 5.85, cz + wz, 1.15, 0.85, 7.4, Color3.fromRGB(154, 84, 62), Enum.Material.Brick, 0,
				{ name = "ShopSidePlanter", shadow = true, tex = "brick" })
			P(shop, Vector3.new(1.1, 1.15, 7.0), CFrame.new(cx + sx * 21.0, 6.65, cz + wz),
				Color3.fromRGB(58, 122, 62), Enum.Material.Grass,
				{ name = "ShopSidePlanterGreenery", shape = Enum.PartType.Ball, shadow = true })
		end
		for bz = -13.5, 13.5, 4.5 do
			box(shop, cx + sx * 20.65, 8, cz + bz, 0.3, 16, 0.55, Color3.fromRGB(40, 74, 116),
				Enum.Material.Brick, 0, { name = "ShopSideBatten", query = false })
		end
	end
	-- pw-fix4: WASH-RINSE-SHINE side sign removed (one sign per building)
	box(shop, cx, 14.2, cz + 15, 40, 3.6, 1.2, Color3.fromRGB(0, 128, 140), Enum.Material.Brick, 0, { name = "Fascia", collide = true, shadow = true, tex = "brick", texFaces = "Back" }) -- MAP r2 teal facade band
	box(shop, cx, 16.6, cz, 43, 1.0, 33, Color3.fromRGB(70, 74, 84), Enum.Material.Slate, 0, { name = "ShopRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
	-- CrewB: parapet + layered stone cornice so the shop has a real
	-- silhouette and the venue sign mounts ON the building (below),
	-- not on floating posts. Side returns give it depth at an angle.
	box(shop, cx, 18.35, cz + 15.1, 41.5, 4.7, 1.6, Color3.fromRGB(0, 128, 140),
		Enum.Material.Brick, 0, { name = "ShopParapet", collide = true, shadow = true, tex = "brick", texFaces = "Back" })
	for _, sx in ipairs({ -1, 1 }) do
		box(shop, cx + sx * 20.1, 18.35, cz, 1.6, 4.7, 31, Color3.fromRGB(44, 72, 102),
			Enum.Material.Brick, 0, { name = "ShopParapetSide", shadow = true, tex = "brick", texFaces = "Left,Right" })
		box(shop, cx + sx * 20.1, 20.95, cz, 2.4, 0.8, 32.5, Color3.fromRGB(232, 222, 200),
			Enum.Material.Marble, 0, { name = "ShopCorniceSide", shadow = true })
	end
	box(shop, cx, 20.35, cz + 15.35, 42.5, 0.65, 2.2, Color3.fromRGB(196, 182, 156),
		Enum.Material.Marble, 0, { name = "ShopDentilBand", shadow = true })
	box(shop, cx, 20.95, cz + 15.45, 43.5, 0.85, 2.6, Color3.fromRGB(238, 230, 210),
		Enum.Material.Marble, 0, { name = "ShopCornice", shadow = true })
	box(shop, cx, 15.85, cz + 15.5, 42, 0.7, 2.0, Color3.fromRGB(232, 222, 200),
		Enum.Material.Marble, 0, { name = "ShopStringCourse", shadow = true })
	-- rooftop vent stack + tank peeking over the parapet (silhouette)
	P(shop, Vector3.new(4.6, 2.6, 2.6), CFrame.new(cx - 13, 19.4, cz - 6) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "ShopRoofVent", shape = Enum.PartType.Cylinder, shadow = true })
	P(shop, Vector3.new(1.6, 3.6, 3.6), CFrame.new(cx - 13, 22.2, cz - 6),
		Color3.fromRGB(154, 84, 62), Enum.Material.Slate, { name = "ShopRoofVentCap", mesh = "cone", shadow = true })
	box(shop, cx + 12.5, 18.9, cz - 7, 9, 3.6, 6.5, Color3.fromRGB(120, 128, 136),
		Enum.Material.Metal, 0, { name = "ShopRoofHVAC", shadow = true, tex = "metal", texFaces = "Back" })
	-- striped awning across the WHOLE storefront (was entrance-only),
	-- sloped, thick stripes + hanging scalloped valance + front bar
	for i = 0, 13 do
		local awnC = i % 2 == 0 and Color3.fromRGB(0, 150, 150) or Color3.fromRGB(250, 246, 236) -- reference teal/cream awning
		P(shop, Vector3.new(3.05, 0.42, 8.8), -- MAP r2 deeper awning reaches toward spawn
			CFrame.new(cx - 19.8 + i * 3.05, 12.55, cz + 19.3) * CFrame.Angles(math.rad(17), 0, 0),
			awnC, Enum.Material.Fabric, { name = "Awning", shadow = true })
		CONFIG.motion(box(shop, cx - 19.8 + i * 3.05, 11.05, cz + 23.3, 3.05, 1.7, 0.32, awnC,
			Enum.Material.Fabric, 0, { name = "AwningValance", shadow = true }), "flutter", 1, i * 0.55)
		P(shop, Vector3.new(3.05, 1.55, 0.5),
			CFrame.new(cx - 19.8 + i * 3.05, 10.3, cz + 23.3), awnC, Enum.Material.Fabric,
			{ name = "AwningScallop", shape = Enum.PartType.Ball, shadow = true })
	end
	box(shop, cx, 11.9, cz + 23.3, 42.5, 0.5, 0.5, C.woodDark, Enum.Material.Wood, 0,
		{ name = "AwningBar", shadow = true })
	-- warm under-awning light strips (reference storefront glow;
	-- emissive only, no extra PointLights against the cap)
	for _, lx in ipairs({ -15, -5, 5, 15 }) do
		box(shop, cx + lx, 11.45, cz + 21.4, 7.5, 0.22, 0.5,
			Color3.fromRGB(255, 214, 150), Enum.Material.Neon, 0,
			{ name = "AwningLightStrip", query = false })
	end
	for _, sx in ipairs({ -19, -11, -3.7, 3.7, 11, 19 }) do
		P(shop, Vector3.new(0.24, 6.6, 0.24),
			CFrame.new(cx + sx, 12.0, cz + 19.4) * CFrame.Angles(math.rad(58), 0, 0),
			C.metal, Enum.Material.Metal, { name = "AwningRod", shape = Enum.PartType.Cylinder, query = false })
	end
	-- storefront transom bars + entrance door frame/handles/OPEN sign
	for _, sx in ipairs({ -14.5, 14.5 }) do
		box(shop, cx + sx, 9.2, cz + 15.4, 11, 0.55, 0.45, Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0,
			{ name = "StoreTransom", shadow = true })
		box(shop, cx + sx, 4.6, cz + 15.4, 11, 0.55, 0.45, Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0,
			{ name = "StoreTransom", shadow = true })
	end
	for _, sx in ipairs({ -5.7, 5.7 }) do
		box(shop, cx + sx, 5.6, cz + 15.1, 0.85, 11.2, 1.05, Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0,
			{ name = "DoorFrame", collide = true, shadow = true })
	end
	box(shop, cx, 11.35, cz + 15.1, 12.4, 0.95, 1.05, Color3.fromRGB(34, 48, 62), Enum.Material.Metal, 0,
		{ name = "DoorHeader", shadow = true })
	-- CrewB entrance: sliding glass doors parked open behind the
	-- wings (handles had no door panels), coloured transom panes,
	-- stone threshold + entry mat; centre corridor stays clear
	for _, sx in ipairs({ -1, 1 }) do
		box(shop, cx + sx * 7.6, 5.45, cz + 14.35, 4.6, 10.5, 0.32, Color3.fromRGB(52, 104, 132),
			Enum.Material.Glass, 0, { name = "SlidingDoorGlass", transp = 0.28, refl = 0.35 })
		box(shop, cx + sx * 7.6, 10.85, cz + 14.5, 4.9, 0.6, 0.55, Color3.fromRGB(34, 48, 62),
			Enum.Material.Metal, 0, { name = "SlidingDoorRail", shadow = true })
		box(shop, cx + sx * 7.6, 0.55, cz + 14.5, 4.9, 0.9, 0.55, Color3.fromRGB(34, 48, 62),
			Enum.Material.Metal, 0, { name = "SlidingDoorKick", shadow = true })
		P(shop, Vector3.new(0.28, 3.6, 0.28), CFrame.new(cx + sx * 5.55, 5.2, cz + 14.85)
			* CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(238, 188, 64), Enum.Material.Metal,
			{ name = "DoorHandle", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 3 do
		box(shop, cx - 4.35 + i * 2.9, 12.55, cz + 15.25, 2.65, 1.35, 0.3,
			({ Color3.fromRGB(240, 150, 36), Color3.fromRGB(64, 180, 220),
				Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120) })[i + 1],
			Enum.Material.Glass, 0, { name = "DoorTransomPane", transp = 0.3, refl = 0.3 })
	end
	box(shop, cx, 0.22, cz + 16.6, 13.5, 0.45, 3.4, Color3.fromRGB(196, 186, 166),
		Enum.Material.Marble, 0, { name = "ShopThreshold", collide = true, shadow = true })
	box(shop, cx, 0.5, cz + 16.4, 9.5, 0.14, 2.6, Color3.fromRGB(36, 64, 88),
		Enum.Material.Fabric, 0, { name = "ShopEntryMat", query = false })
	-- pw-fix4: OPEN sign removed (one sign per building)
	-- CrewB: the one venue sign, enlarged and mounted flat on the
	-- parapet between string course and cornice (integrated, not
	-- floating on posts over the roof)
	-- MAP r2 (v0540: shop distant/small from spawn): raised sign
	-- tower on the parapet -- taller silhouette against sky, bigger
	-- letters, orange cap trim. Still ONE sign, mounted, not floating.
	box(shop, cx, 22.3, cz + 15.7, 36.5, 7.9, 1.1, Color3.fromRGB(0, 104, 118),
		Enum.Material.Brick, 0, { name = "ShopSignTower", collide = true, shadow = true, tex = "brick", texFaces = "Back" })
	box(shop, cx, 26.45, cz + 15.9, 37.5, 0.7, 1.7, Color3.fromRGB(255, 140, 40),
		Enum.Material.Metal, 0, { name = "ShopSignTowerCap", shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		box(shop, cx + sx * 17.6, 22.3, cz + 15.9, 1.4, 7.9, 1.5, Color3.fromRGB(232, 222, 200),
			Enum.Material.Marble, 0, { name = "ShopSignTowerPost", shadow = true })
	end
	sign(shop, cx, 22.3, cz + 16.45, 33, 6.3, 180, "PRESSURE PRO SHOP", "nozzles - pumps - tanks - foam", Color3.fromRGB(0, 110, 124), Color3.fromRGB(255, 170, 60))
	-- Crew 1 facade depth: corner quoins, dentil row under the
	-- cornice, gutter + side downspouts, pleated curtains behind
	-- the storefront glass, door lanterns, hanging baskets under
	-- the awning bar (integrated dressing, no new signs)
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 6 do
			box(shop, cx + sx * 20.25, 2.2 + i * 1.95, cz + 15.15,
				i % 2 == 0 and 2.5 or 1.9, 1.55, 1.9,
				i % 2 == 0 and Color3.fromRGB(232, 222, 200) or Color3.fromRGB(210, 198, 172),
				Enum.Material.Marble, 0, { name = "ShopQuoin", shadow = true })
		end
		P(shop, Vector3.new(19, 0.5, 0.5),
			CFrame.new(cx + sx * 20.85, 9.5, cz + 13.2) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(70, 76, 84), Enum.Material.Metal,
			{ name = "ShopDownspout", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 15 do
		box(shop, cx - 18 + i * 2.4, 19.62, cz + 16.25, 1.25, 0.72, 0.75,
			Color3.fromRGB(226, 214, 192), Enum.Material.Marble, 0,
			{ name = "ShopDentil", query = false })
	end
	P(shop, Vector3.new(43, 0.55, 0.55),
		CFrame.new(cx, 20.18, cz + 16.75),
		Color3.fromRGB(70, 76, 84), Enum.Material.Metal,
		{ name = "ShopGutter", shape = Enum.PartType.Cylinder, query = false })
	for _, sx in ipairs({ -14.5, 14.5 }) do
		for i = 0, 4 do
			box(shop, cx + sx - 4 + i * 2, 9.9, cz + 14.15 + (i % 2) * 0.22,
				1.7, 4.6, 0.28,
				i % 2 == 0 and Color3.fromRGB(238, 230, 210) or Color3.fromRGB(168, 186, 158),
				Enum.Material.Fabric, 0, { name = "ShopCurtain", query = false })
		end
	end
	for _, sx in ipairs({ -7.3, 7.3 }) do
		box(shop, cx + sx, 9.35, cz + 15.9, 0.35, 0.35, 1.5, C.black,
			Enum.Material.Metal, 0, { name = "LanternBracket", query = false })
		P(shop, Vector3.new(1.5, 0.8, 1.5), CFrame.new(cx + sx, 9.05, cz + 16.55),
			Color3.fromRGB(34, 48, 62), Enum.Material.Metal,
			{ name = "LanternCap", mesh = "cone", query = false })
		P(shop, Vector3.new(0.95, 1.25, 0.95), CFrame.new(cx + sx, 8.25, cz + 16.55),
			Color3.fromRGB(255, 226, 170), Enum.Material.Glass,
			{ name = "LanternGlass", shape = Enum.PartType.Ball, query = false, transp = 0.18 })
	end
	for _, bx in ipairs({ -15, -5, 5, 15 }) do
		P(shop, Vector3.new(1.5, 0.16, 0.16), CFrame.new(cx + bx, 10.9, cz + 23.3) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal,
			{ name = "BasketChain", shape = Enum.PartType.Cylinder, query = false })
		P(shop, Vector3.new(1.9, 1.1, 1.9), CFrame.new(cx + bx, 9.85, cz + 23.3),
			Color3.fromRGB(150, 84, 58), Enum.Material.Brick,
			{ name = "BasketPot", mesh = "cone", query = false })
		P(shop, Vector3.new(2.3, 1.5, 2.3), CFrame.new(cx + bx, 10.55, cz + 23.3),
			Color3.fromRGB(70, 128, 62), Enum.Material.Grass,
			{ name = "BasketGreenery", shape = Enum.PartType.Ball, shadow = true, query = false })
		for _, fo in ipairs({ { -0.8, 0.4 }, { 0.75, -0.35 } }) do
			P(shop, Vector3.new(0.42, 0.42, 0.42),
				CFrame.new(cx + bx + fo[1], 10.95, cz + 21.05 + fo[2]),
				Color3.fromRGB(222, 110, 140), Enum.Material.SmoothPlastic,
				{ name = "BasketFlower", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- MAP r2 hero pressure washers flanking the entrance (modeled,
	-- off the |x|<8 walk corridor) + painted forecourt border so
	-- the shop destination reads from spawn, sand-stall style.
	for _, sx in ipairs({ -1, 1 }) do
		local hx, hz = cx + sx * 13.5, cz + 19.5
		box(shop, hx, 1.5, hz, 3.4, 3.0, 2.6, Color3.fromRGB(0, 150, 150),
			Enum.Material.Metal, 0, { name = "HeroWasherBody", collide = true, shadow = true })
		P(shop, Vector3.new(2.2, 2.4, 2.4), CFrame.new(hx, 4.1, hz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 140, 40), Enum.Material.Metal,
			{ name = "HeroWasherTank", shape = Enum.PartType.Cylinder, shadow = true })
		box(shop, hx, 3.15, hz + 1.35, 3.0, 0.5, 0.3, Color3.fromRGB(34, 48, 62),
			Enum.Material.Metal, 0, { name = "HeroWasherPanel", query = false })
		for _, wx in ipairs({ -1.25, 1.25 }) do
			P(shop, Vector3.new(0.55, 1.5, 1.5), CFrame.new(hx + wx, 0.75, hz + 0.9),
				C.black, Enum.Material.Rubber,
				{ name = "HeroWasherWheel", shape = Enum.PartType.Cylinder, shadow = true })
		end
		P(shop, Vector3.new(0.3, 5.2, 0.3),
			CFrame.new(hx - sx * 1.2, 4.6, hz + 1.1) * CFrame.Angles(math.rad(38), 0, sx * 0.3),
			C.metal, Enum.Material.Metal, { name = "HeroWasherLance", shape = Enum.PartType.Cylinder, query = false })
		P(shop, Vector3.new(0.65, 1.1, 0.65),
			CFrame.new(hx - sx * 2.0, 6.6, hz + 2.6) * CFrame.Angles(math.rad(38), 0, sx * 0.3),
			Color3.fromRGB(255, 140, 40), Enum.Material.Metal, { name = "HeroWasherNozzle", mesh = "cone", query = false })
		for ring = 0, 2 do -- coiled orange hose on the ground beside it
			P(shop, Vector3.new(0.32, 2.5 - ring * 0.45, 2.5 - ring * 0.45),
				CFrame.new(hx + sx * 2.9, 0.35 + ring * 0.3, hz + 0.6) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(240, 120, 36), Enum.Material.Rubber,
				{ name = "HeroWasherHoseCoil", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	box(shop, cx, 0.24, cz + 33.2, 44, 0.1, 0.9, Color3.fromRGB(0, 150, 150),
		Enum.Material.SmoothPlastic, 0, { name = "ShopForecourtLine", query = false })
	box(shop, cx, 0.24, cz + 32.2, 44, 0.1, 0.45, Color3.fromRGB(255, 140, 40),
		Enum.Material.SmoothPlastic, 0, { name = "ShopForecourtLine", query = false })
	-- interior: counter, register, shelves with nozzle display models + price signs
	box(shop, cx + 8, 2.2, cz - 6, 16, 3.4, 3, C.wood, Enum.Material.WoodPlanks, 0, { name = "Counter", collide = true, shadow = true, tex = "wood", texFaces = "Back,Top" })
	box(shop, cx + 8, 4.05, cz - 6, 16.6, 0.35, 3.6, C.woodDark, Enum.Material.Wood, 0, { name = "CounterTop" })
	box(shop, cx + 13, 5.0, cz - 6, 2.2, 1.6, 1.8, C.black, Enum.Material.SmoothPlastic, 0, { name = "Register" })
	box(shop, cx + 13, 6.1, cz - 6.4, 2.0, 1.0, 0.2, Color3.fromRGB(120, 230, 160), Enum.Material.Neon, 0, { name = "RegisterScreen" })
	local displays = {
		{ "FAN NOZZLE", "starter - wide spray", Color3.fromRGB(120, 200, 240) },
		{ "JET NOZZLE", "450 coins - oil killer", Color3.fromRGB(240, 160, 60) },
		{ "TURBO NOZZLE", "2200 coins - spinning power", Color3.fromRGB(220, 60, 60) },
		{ "SURFACE CLEANER", "3600 coins - huge flat swath", Color3.fromRGB(90, 200, 120) },
		{ "FOAM CANNON", "2800 coins - 2x dirt damage", Color3.fromRGB(240, 240, 250) },
		{ "PUMP UPGRADES", "more pressure, more clean", Color3.fromRGB(250, 210, 60) },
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
	-- pw-fix4: FREE REFILL sign removed; tank + refill point stay
	table.insert(refillPoints, { pos = Vector3.new(cx + 26 + ox, 2, cz + 12 + oz), on = true })
	-- parking stripes in front
	for i = 0, 4 do
		box(shop, cx - 16 + i * 8, 0.14, cz + 26, 0.5, 0.08, 13, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(shop, cx, 0.1, cz + 26, 44, 0.2, 15, C.asphalt, Enum.Material.Asphalt, 0, { name = "ShopLot", collide = true, tex = "asphalt", texFaces = "Top" })
	CONFIG.pointLight(box(shop, cx, 13, cz, 1, 0.5, 1, Color3.fromRGB(255, 244, 210), Enum.Material.Neon, 0, { name = "ShopLight" }), Color3.fromRGB(255, 240, 210), 1.8, 44)
	-- MODELS round2 P1: adopted Hero_PwShopFacade = modeled storefront
	-- inset framed by the glass wings/pilasters, venue sign above it.
	-- Hero parts are non-collide, so entrance/Wanda can never block.
	-- Generated fronts face -Z, shop front faces +Z: yaw pi.
	CONFIG.tryQueueHero({ "Hero_PwShopFacade" }, shop, cx, 0.6, cz + 11, 26, math.pi)
	buildShopInteriorV9(shop, cx, cz) -- v9 full interior detail
end

local function buildSpawnPlaza()
	local ox, oz = OFF.x, OFF.z
	local plaza = model(world, "SpawnPlaza")
	local cx, cz = -152, 58 -- built at OFF(+152,0) -> hub plaza (0,58)
	P(plaza, Vector3.new(0.5, 46, 46), CFrame.new(cx, 0.25, cz) * CFrame.Angles(0, 0, math.rad(90)),
		C.concrete, Enum.Material.Concrete, { name = "PlazaSlab", shape = Enum.PartType.Cylinder, collide = true })
	P(plaza, Vector3.new(0.56, 36, 36), CFrame.new(cx, 0.28, cz) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(98, 140, 152), Enum.Material.Concrete, { name = "PlazaRing", shape = Enum.PartType.Cylinder, collide = true })
	speckle(plaza, cx, cz, 30, 30, 0.56, 44,
		{ Color3.fromRGB(150, 152, 154), Color3.fromRGB(70, 140, 200), Color3.fromRGB(208, 210, 212) },
		Enum.Material.Concrete, 777, 0.3, 0.9)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = CFrame.new(cx + ox, 0.8, cz + oz)
	spawn.Color = Color3.fromRGB(64, 132, 150)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Parent = plaza
	partCount += 1
	sign(plaza, cx, 10, cz + 26, 30, 5.5, 0, "PRESSURE WASH SIMULATOR", "tap TAKE A JOB - hold click and aim to spray", Color3.fromRGB(0, 150, 200), C.white)
	box(plaza, cx - 14, 5, cz + 26, 0.8, 10, 0.8, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	box(plaza, cx + 14, 5, cz + 26, 0.8, 10, 0.8, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	-- pw-fix4: 3 tutorial billboards REMOVED from the spawn view.
	-- 2027-01-01 (Bobby): physical JOB BOARD removed -- TAKE A JOB tab
	-- is the only job picker. Its footprint is now an open plaza
	-- medallion (flat inlay rings, walk-over) so spawn reads clean.
	for _, ring in ipairs({ { 13, Color3.fromRGB(196, 188, 172) },
		{ 10.2, Color3.fromRGB(120, 140, 128) }, { 7.4, Color3.fromRGB(212, 172, 84) } }) do
		P(plaza, Vector3.new(0.14, ring[1], ring[1]),
			CFrame.new(cx + 17, 0.32, cz - 6) * CFrame.Angles(0, 0, math.rad(90)),
			ring[2], Enum.Material.Concrete,
			{ name = "PlazaMedallion", shape = Enum.PartType.Cylinder, query = false })
	end
	-- benches, planters, fountain-ish water feature
	for _, off in ipairs({ { -25, 10 }, { 25, 10 } }) do -- benches 27 studs from spawn
		box(plaza, cx + off[1], 1.2, cz + off[2], 6, 0.4, 1.8, C.wood, Enum.Material.WoodPlanks, 0, { name = "Bench", collide = true, tex = "wood", texFaces = "Top,Back" })
		box(plaza, cx + off[1], 2.4, cz + off[2] + 0.9, 6, 1.6, 0.3, C.wood, Enum.Material.WoodPlanks)
		box(plaza, cx + off[1] - 2.4, 0.6, cz + off[2], 0.5, 1.2, 1.6, C.black, Enum.Material.Metal)
		box(plaza, cx + off[1] + 2.4, 0.6, cz + off[2], 0.5, 1.2, 1.6, C.black, Enum.Material.Metal)
	end
	for _, off in ipairs({ { -27, -6 }, { 27, -2 }, { -25, 18 }, { 25, 18 } }) do -- planters at plaza edge
		P(plaza, Vector3.new(1.6, 4.4, 4.4), CFrame.new(cx + off[1], 0.8, cz + off[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(170, 90, 60), Enum.Material.Brick, { name = "Planter", shape = Enum.PartType.Cylinder, collide = true })
		makeBush(plaza, cx + off[1], cz + off[2], 0.85)
	end
	-- pw-fix4: YOUR JOB SITE billboard REMOVED; bike rack stays.
	for i = 0, 3 do
		P(plaza, Vector3.new(2.6, 0.3, 0.3), CFrame.new(cx + 22, 1.3, cz - 30 + i * 1.8) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "BikeRack", shape = Enum.PartType.Cylinder, collide = true })
	end
end
local function buildStorefront()
	local ox, oz = OFF.x, OFF.z
	local s = model(world, "Storefront")
	local cx, cz = 152, -58 -- front faces +Z
	-- v9 hollow shell (was one solid box; interior now real + visible)
	local storeWallC = Color3.fromRGB(196, 170, 140)
	box(s, cx, 7.5, cz - 13.7, 44, 15, 0.6, storeWallC, Enum.Material.Brick, 0,
		{ name = "StoreBackWall", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front" })
	for _, sx in ipairs({ -1, 1 }) do
		box(s, cx + sx * 21.7, 7.5, cz, 0.6, 15, 28, storeWallC, Enum.Material.Brick, 0,
			{ name = "StoreSideWall", collide = true, shadow = true })
		box(s, cx + sx * 20.2, 7.5, cz + 13.7, 3.6, 15, 0.6, storeWallC, Enum.Material.Brick, 0,
			{ name = "StoreFrontPier", collide = true, shadow = true })
	end
	box(s, cx, 12.9, cz + 13.7, 44, 4.2, 0.6, storeWallC, Enum.Material.Brick, 0,
		{ name = "StoreHeader", collide = true, shadow = true })
	box(s, cx, 0.35, cz, 43.4, 0.7, 27.4, Color3.fromRGB(206, 208, 210), Enum.Material.Concrete, 0,
		{ name = "StoreFloor", collide = true, tex = "concrete", texFaces = "Top" })
	box(s, cx, 14.85, cz, 43.4, 0.4, 27.4, C.white, Enum.Material.SmoothPlastic, 0,
		{ name = "StoreCeiling", collide = true })
	for y = 11.4, 14.6, 1.4 do -- brick courses on header only
		box(s, cx, y, cz + 14.06, 44, 0.14, 0.1, Color3.fromRGB(214, 196, 172), Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(s, cx, 15.8, cz, 47, 1.2, 31, Color3.fromRGB(84, 78, 72), Enum.Material.Slate, 0, { name = "StoreRoof", collide = true, shadow = true })
	box(s, cx, 13.4, cz + 14.4, 44, 2.6, 1.0, Color3.fromRGB(120, 44, 44), Enum.Material.SmoothPlastic, 0, { name = "StoreFascia", shadow = true })
	sign(s, cx, 17.8, cz + 13.5, 36, 4.6, 180, "MAPLE MART", "groceries - coffee - open late", Color3.fromRGB(120, 44, 44), C.white)
	-- glass front with mullions + double doors (dirt surface)
	for i = -2, 2 do
		if i ~= 0 then
			box(s, cx + i * 8.4, 5.6, cz + 14.25, 7.4, 9.6, 0.4, C.glass, Enum.Material.Glass, 0,
				{ name = "StoreWindow", transp = 0.35, collide = true })
			box(s, cx + i * 8.4, 5.6, cz + 14.5, 0.35, 9.6, 0.2, C.trim, Enum.Material.Metal, 0, { query = false })
			box(s, cx + i * 8.4, 5.6, cz + 14.5, 7.4, 0.35, 0.2, C.trim, Enum.Material.Metal, 0, { query = false })
		end
	end
	box(s, cx - 2.1, 5.2, cz + 14.3, 3.8, 10.4, 0.4, C.glass, Enum.Material.Glass, 0, { name = "StoreDoorL", transp = 0.3, collide = false, query = false })
	box(s, cx + 2.1, 5.2, cz + 14.3, 3.8, 10.4, 0.4, C.glass, Enum.Material.Glass, 0, { name = "StoreDoorR", transp = 0.3, collide = false, query = false })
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
	-- movable crate stack (dirt hides underneath)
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
	-- bigger parking lot (dirt surface) + stripes + cart corral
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
	-- rear service yard behind the alley (retune dirt surface)
	box(s, cx, 0.12, cz - 31, 58, 0.24, 14, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "RearServiceYard", collide = true })
	for i = 0, 5 do
		box(s, cx - 22 + i * 9, 0.27, cz - 31, 0.5, 0.06, 11, C.yellow, Enum.Material.SmoothPlastic, 0, { query = false })
	end
	-- roof parapet (retune: flat roof + parapet faces are dirt; roof access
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
	local spEntry = { pos = Vector3.new(cx + 18 + ox, 2, cz - 17 + oz), on = true } -- CREW-A: starts ON (see lot spigot)
	table.insert(refillPoints, spEntry)
	P(s, Vector3.new(0.55, 1.8, 0.55), CFrame.new(cx + 18, 2.6, cz - 14.7) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "StoreSpigot", shape = Enum.PartType.Cylinder, collide = true })
	local spWheel = P(s, Vector3.new(1.5, 0.35, 1.5), CFrame.new(cx + 18, 3.7, cz - 14.7) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(60, 190, 90), Enum.Material.Metal, { name = "StoreSpigotWheel", shape = Enum.PartType.Cylinder, shadow = true }) -- green = on
	addPrompt(promptAnchor(s, cx + 18, 3.2, cz - 15.4, "StoreSpigotPrompt"), "Refill here (spigot on)", "Wall spigot",
		function(player)
			-- One-way ON (see lot spigot): never toggle a refill off.
			spEntry.on = true
			spWheel.Color = Color3.fromRGB(60, 190, 90)
			if toast then toast(player, "Spigot is on - stand here and your tank refills by itself.") end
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
	addPrompt(promptAnchor(s, ladX, 2.4, ladZ + 1, "StoreLadderPrompt"), "Climb ladder", "Fascia scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 15.4, ladZ + 1.8 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "Up by the fascia - roofline grime is in reach.") end
		end)
	addPrompt(promptAnchor(s, ladX, 14.6, ladZ + 1.8, "StoreLadderDownPrompt"), "Climb down", "Fascia scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 3.2, ladZ + 3.4 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)
	addPrompt(promptAnchor(s, ladX - 2.2, 14.6, ladZ + 1.8, "StoreRoofPrompt"), "Climb onto roof", "Store roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(cx + 16 + ox, 19.6, cz + 10 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "On the store roof - flat roof and parapet grime. Ladder deck is back at the front-east corner.") end
		end)
	addPrompt(promptAnchor(s, cx + 16, 18.8, cz + 10, "StoreRoofDownPrompt"), "Climb down to ladder deck", "Store roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 15.4, ladZ + 1.8 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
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
		-- crew4: posts + caps at segment joints so the run reads as
		-- built panels, not one flat slab. Posts sit on the fence
		-- line; dirt rectangles end inside the run (no gap span).
		for i = 0, segs do
			local t = i / segs
			local px, pz = run[1] + (run[3] - run[1]) * t, run[2] + (run[4] - run[2]) * t
			box(m, px, 3.2, pz, 0.85, 6.4, 0.85, Color3.fromRGB(38, 42, 50),
				Enum.Material.Metal, 0, { name = "EstateFencePost", collide = true, shadow = true })
			P(m, Vector3.new(1.25, 0.8, 1.25), CFrame.new(px, 6.8, pz),
				C.trim, Enum.Material.Marble, { name = "PostCap", mesh = "cone", query = false })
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
	local gateOpen, gateAngle, gateGen = false, 0, 0 -- pw-fix4 swing gen guard
	addPrompt(promptAnchor(m, 108, 3.4, 81, "EstateGatePrompt"), "Open / close gate", "Estate gate",
		function(player)
			gateOpen = not gateOpen
			local target = gateOpen and math.rad(100) or 0
			local from = gateAngle
			gateGen += 1
			local myGen = gateGen
			task.spawn(function()
				for i = 1, 20 do -- pw-fix4: 20x0.03 ease-out (~0.6s, was 0.3s linear)
					if myGen ~= gateGen then return end
					local t = i / 20
					gateAngle = from + (target - from) * (1 - (1 - t) ^ 3)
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
			if root then root.CFrame = CFrame.new(scX + ox, 16.6, 56 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "Up on the estate scaffold - roofline dirt is in reach.") end
		end)
	addPrompt(promptAnchor(m, scX, 16.4, 56, "EstateLadderDownPrompt"), "Climb down", "Estate scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(scX + ox, 3.2, ladZ + 3.4 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)
	-- roof access (retune: mansion roof slopes + garage roof are dirt)
	addPrompt(promptAnchor(m, scX, 16.4, 49, "EstateRoofPrompt"), "Climb onto roof", "Mansion roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(164 + ox, 32.6, 60 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "On the mansion roof - both slopes, and the garage roof below the west edge.") end
		end)
	addPrompt(promptAnchor(m, 164, 31.8, 60, "EstateRoofDownPrompt"), "Climb down to scaffold", "Mansion roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(scX + ox, 16.6, 56 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)
	-- spigot on the back wall
	local spEntry = { pos = Vector3.new(162 + ox, 2, 78 + oz), on = true } -- CREW-A: starts ON (see lot spigot)
	table.insert(refillPoints, spEntry)
	P(m, Vector3.new(0.55, 1.8, 0.55), CFrame.new(162, 2.6, 75.7) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "EstateSpigot", shape = Enum.PartType.Cylinder, collide = true })
	local spWheel = P(m, Vector3.new(1.5, 0.35, 1.5), CFrame.new(162, 3.7, 75.7) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(60, 190, 90), Enum.Material.Metal, { name = "EstateSpigotWheel", shape = Enum.PartType.Cylinder, shadow = true }) -- green = on
	addPrompt(promptAnchor(m, 162, 3.2, 76.4, "EstateSpigotPrompt"), "Refill here (spigot on)", "Wall spigot",
		function(player)
			-- One-way ON (see lot spigot): never toggle a refill off.
			spEntry.on = true
			spWheel.Color = Color3.fromRGB(60, 190, 90)
			if toast then toast(player, "Spigot is on - stand here and your tank refills by itself.") end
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
		{ name = "TractorCab", collide = true, shadow = true, refl = 0.55 })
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
	-- pens: pig pen west with mud, chicken coop + run east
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
	railFence(f, 326, 72, 352, 72, C.wood)
	railFence(f, 352, 72, 352, 96, C.wood)
	railFence(f, 326, 96, 352, 96, C.wood)
	railFence(f, 326, 72, 326, 84, C.wood)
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
				j % 2 == 0 and C.leaf or Color3.fromRGB(96, 142, 76), Enum.Material.Grass,
				{ name = "CropPlant", mesh = "cone", query = false })
		end
	end
	-- hay bales (one stack movable - dirt underneath)
	local baleParts = { promptAnchor(f, 314, 6.4, 86, "HayPrompt") }
	for _, bp in ipairs({ { 311.5, 2.2, 86 }, { 316.5, 2.2, 86 }, { 314, 6.0, 86 } }) do
		table.insert(baleParts, P(f, Vector3.new(4.4, 4.4, 4.4),
			CFrame.new(bp[1], bp[2], bp[3]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(232, 196, 110), Enum.Material.Fabric,
			{ name = "HayBale", shape = Enum.PartType.Cylinder, collide = true, shadow = true }))
	end
	makeMovable(f, baleParts, Vector3.new(0, 0, -9), "Roll hay bales aside", "Hay bales",
		"Bales rolled aside - matted dirt underneath.")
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
	-- farm gate on the dirt road + perimeter rail fence chunks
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
	local gateOpen, gateAngle, gateGen = false, 0, 0 -- pw-fix4 swing gen guard
	addPrompt(promptAnchor(f, 300, 3.2, 62, "FarmGatePrompt"), "Open / close gate", "Farm gate",
		function(player)
			gateOpen = not gateOpen
			local target = gateOpen and math.rad(-96) or 0
			local from = gateAngle
			gateGen += 1
			local myGen = gateGen
			task.spawn(function()
				for i = 1, 20 do -- pw-fix4: 20x0.03 ease-out (~0.6s, was 0.3s linear)
					if myGen ~= gateGen then return end
					local t = i / 20
					gateAngle = from + (target - from) * (1 - (1 - t) ^ 3)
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
			if root then root.CFrame = CFrame.new(ladX + ox, 19.8, ladZ - 1.6 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "Up by the loft - roofline dirt is in reach.") end
		end)
	addPrompt(promptAnchor(f, ladX, 19.6, ladZ - 1.6, "BarnLadderDownPrompt"), "Climb down", "Barn loft scaffold",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 3.2, ladZ - 3.6 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)
	-- barn roof access (retune: gambrel slopes are dirt; ridge is walkable,
	-- slopes are sprayed from the ridge / ladder deck / ground with hose2+)
	addPrompt(promptAnchor(f, ladX - 2.2, 19.6, ladZ - 1.6, "BarnRoofPrompt"), "Climb onto barn roof", "Barn roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(314 + ox, 32.6, 122 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
			if toast then toast(player, "On the barn ridge - spray both gambrel slopes from up here.") end
		end)
	addPrompt(promptAnchor(f, 314, 31.8, 122, "BarnRoofDownPrompt"), "Climb down to loft scaffold", "Barn roof",
		function(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then root.CFrame = CFrame.new(ladX + ox, 19.8, ladZ - 1.6 + oz) pcall(function() root.AssemblyLinearVelocity = Vector3.zero end) end
		end)
	-- spigot on the barn front + hydrant refill in the yard
	local spEntry = { pos = Vector3.new(286 + ox, 2, 103 + oz), on = true } -- CREW-A: starts ON (see lot spigot)
	table.insert(refillPoints, spEntry)
	P(f, Vector3.new(0.55, 1.8, 0.55), CFrame.new(286, 2.6, 106.3) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "BarnSpigot", shape = Enum.PartType.Cylinder, collide = true })
	local spWheel = P(f, Vector3.new(1.5, 0.35, 1.5), CFrame.new(286, 3.7, 106.3) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(60, 190, 90), Enum.Material.Metal, { name = "BarnSpigotWheel", shape = Enum.PartType.Cylinder, shadow = true }) -- green = on
	addPrompt(promptAnchor(f, 286, 3.2, 105.6, "BarnSpigotPrompt"), "Refill here (spigot on)", "Barn spigot",
		function(player)
			-- One-way ON (see lot spigot): never toggle a refill off.
			spEntry.on = true
			spWheel.Color = Color3.fromRGB(60, 190, 90)
			if toast then toast(player, "Spigot is on - stand here and your tank refills by itself.") end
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
		{ name = "DecoWalls", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front,Left,Right" })
	-- brick courses on the front face
	for y = 2.2, 13, 1.6 do
		box(s, cx, y, cz + face * 13.06, 36, 0.13, 0.1,
			Color3.new(wallC.R * 0.84, wallC.G * 0.84, wallC.B * 0.84),
			Enum.Material.SmoothPlastic, 0, { query = false })
	end
	box(s, cx, 14.6, cz, 38, 1.2, 28, Color3.fromRGB(70, 74, 84), Enum.Material.Slate, 0,
		{ name = "DecoRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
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
	-- v9 back + side dressing (backs faced the hub lawns blank)
	for i = -1, 1 do
		box(s, cx + i * 10, 9.8, cz - face * 13.15, 4.2, 4.2, 0.35, C.trim, Enum.Material.SmoothPlastic, 0,
			{ name = "BackFrame", query = false })
		box(s, cx + i * 10, 9.8, cz - face * 13.3, 3.6, 3.6, 0.2, C.glass, Enum.Material.Glass, 0,
			{ name = "BackGlass", transp = 0.25, query = false })
	end
	box(s, cx - 12, 4.2, cz - face * 13.25, 4.4, 8.4, 0.4, C.woodDark, Enum.Material.Wood, 0,
		{ name = "BackDoor", collide = true })
	box(s, cx + 10, 3.4, cz - face * 14.6, 6.5, 5.2, 2.8, C.metal, Enum.Material.Metal, 0,
		{ name = "BackAC", collide = true, shadow = true })
	P(s, Vector3.new(3.4, 0.3, 3.4), CFrame.new(cx + 10, 6.15, cz - face * 14.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "BackACFan", shape = Enum.PartType.Cylinder, query = false })
	box(s, cx + 16.5, 2.4, cz - face * 14.2, 3.6, 4.8, 2.4, Color3.fromRGB(52, 110, 74), Enum.Material.Metal, 0,
		{ name = "BackDumpster", collide = true, shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		for i = 0, 1 do
			box(s, cx + sx * 18.15, 9.8, cz - 6 + i * 12, 0.35, 4.2, 4.2, C.trim, Enum.Material.SmoothPlastic, 0,
				{ name = "SideFrame", query = false })
			box(s, cx + sx * 18.3, 9.8, cz - 6 + i * 12, 0.2, 3.6, 3.6, C.glass, Enum.Material.Glass, 0,
				{ name = "SideGlass", transp = 0.25, query = false })
		end
	end
	parkingPad(s, cx, cz + face * 27, 34, 14)
	makeBush(s, cx - 16, cz + face * 15, 0.9, true)
	makeBush(s, cx + 16, cz + face * 15, 0.9, true)
end

local function setupLighting()
	-- Warm sunny afternoon, vibrant but NOT neon (Jan 1 verdict:
	-- +0.30 saturation over neon greens = kid's-game look). Colour
	-- now comes from natural materials; grade stays gentle.
	-- Technology serialized in .rbxlx (Future=4), not scriptable;
	-- these are its Unified Lighting successors.
	pcall(function() Lighting.LightingStyle = Enum.LightingStyle.Realistic end)
	pcall(function() Lighting.PrioritizeLightingQuality = true end)
	-- Crew A: later golden afternoon (15.8) so trees/buildings throw
	-- long readable shadows across the lawn; deeper, cooler shadow
	-- ambient for contrast instead of flat wash; saturation pulled
	-- back so greens stay natural. Base values mirrored in
	-- CONFIG.baseLighting/applyLighting below -- keep in sync.
	Lighting.ClockTime = 16.35 -- Crew 1: golden afternoon, long tree shadows
	pcall(function() Lighting.GeographicLatitude = 41.7 end)
	Lighting.Brightness = 2.3
	Lighting.Ambient = Color3.fromRGB(58, 70, 72)
	Lighting.OutdoorAmbient = Color3.fromRGB(96, 110, 104)
	pcall(function() Lighting.ExposureCompensation = 0.02 end)
	Lighting.FogColor = Color3.fromRGB(214, 224, 226)
	Lighting.FogStart = 520 -- bigger hub reads clear; slots 1000+ away fogged out
	Lighting.FogEnd = 1150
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
	atm.Density = 0.16
	atm.Offset = 0.08
	atm.Color = Color3.fromRGB(214, 232, 244)
	atm.Decay = Color3.fromRGB(168, 190, 196)
	atm.Glare = 0.14
	atm.Haze = 0.22
	atm.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.16
	cc.Contrast = 0.18
	cc.Brightness = 0
	pcall(function() cc.TintColor = Color3.fromRGB(255, 240, 218) end)
	cc.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.14
	bloom.Size = 18
	bloom.Threshold = 0.98
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	pcall(function() rays.Intensity = 0.12; rays.Spread = 0.8 end)
	rays.Parent = Lighting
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
function CONFIG.season2Enabled() return CONFIG.envAttr("Seasonal2Enabled", CONFIG.Seasons2.Enabled) end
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
	-- warm daylight base, identical to setupLighting (was cool
	-- grey-blue, which silently overwrote the warm setup values)
	amb = Color3.fromRGB(58, 70, 72), out = Color3.fromRGB(96, 110, 104),
	fog = Color3.fromRGB(214, 224, 226) }
function CONFIG.applyLighting()
	local amb, out, fog = CONFIG.baseLighting.amb, CONFIG.baseLighting.out, CONFIG.baseLighting.fog
	local bright, fogStart, fogEnd = 2.3, 520, 1150
	if CONFIG.seasonalEnabled() then -- Spring Wash tint (round 7)
		amb, out = Color3.fromRGB(104, 118, 104), Color3.fromRGB(128, 144, 122)
		fog, bright = Color3.fromRGB(208, 234, 216), 2.35
	end
	if CONFIG.season2Enabled() then -- Summer Splash tint wins
		amb, out = Color3.fromRGB(112, 116, 100), Color3.fromRGB(142, 148, 124)
		fog, bright = Color3.fromRGB(214, 238, 244), 2.45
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
		Lighting.ClockTime = 16.35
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
-- Mask readability model: relative-luminance contrast of each dirt
-- type against light concrete + dark asphalt, at night ambient
-- floor with work-light boost. Uniform dimming preserves ratio;
-- the absolute luminance gap is what work lights protect.
function CONFIG.readability()
	local function lum(c) return 0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B end
	local nightScale = 0.45 -- ambient floor factor at full night
	local boost = 0.65 -- work-light contribution (lamp Brightness 3.0, Range 58) on site surfaces
	local total = nightScale + boost -- diffuse contrast scales with total light
	local worstRatio, worstGap, worstDist = 99, 99, 99
	for _, dt in pairs(DIRT_TYPES) do
		for _, surf in ipairs({ 0.78, 0.16 }) do
			local a = lum(dt.color) * total
			local b = surf * total
			local hi, lo = math.max(a, b), math.min(a, b)
			worstRatio = math.min(worstRatio, (hi + 0.05) / (lo + 0.05))
			worstGap = math.min(worstGap, hi - lo)
			local dc = dt.color
			worstDist = math.min(worstDist, total * math.sqrt(
				(dc.R - surf) ^ 2 + (dc.G - surf) ^ 2 + (dc.B - surf) ^ 2))
		end
	end
	return { minRatio = worstRatio, minGap = worstGap, minColorDist = worstDist,
		workLights = #CONFIG.workLights, night = CONFIG.nightFactor(CONFIG.envClock) }
end
function CONFIG.envState()
	local phase = CONFIG.npcPhase()
	return { season2 = { enabled = CONFIG.season2Enabled(), name = CONFIG.Seasons2.Name,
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
	local light = CONFIG.pointLight(head, Color3.fromRGB(255, 240, 210), 0.35, 58)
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
	local owned = 0
	for _, k in ipairs({ "jet", "turbo", "surface", "foam" }) do
		if d.owned and d.owned[k] then owned += 1 end
	end
	local defs = {
		{ id = "first_wash", icon = "*", name = "First Wash", desc = "Finish your first job", cur = d.jobsDone or 0, need = 1 },
		{ id = "ten_jobs", icon = "#", name = "Regular", desc = "Finish 10 jobs", cur = d.jobsDone or 0, need = 10 },
		{ id = "fifty_jobs", icon = "@", name = "Site Veteran", desc = "Finish 50 jobs", cur = d.jobsDone or 0, need = 50 },
		{ id = "spotless", icon = "O", name = "Spotless", desc = "Finish a job at 98%+", cur = math.floor(d.bestPct or 0), need = 98 },
		{ id = "earn_50k", icon = "$", name = "Big Earner", desc = "Earn 50,000 lifetime coins", cur = d.totalEarned or 0, need = 50000 },
		{ id = "earn_400k", icon = "$", name = "Pressure Tycoon", desc = "Earn 400,000 lifetime coins", cur = d.totalEarned or 0, need = 400000 },
		{ id = "rank_chief", icon = "^", name = "Crew Chief", desc = "Reach 40 rank points", cur = d.rankPoints or 0, need = 40 },
		{ id = "rank_legend", icon = "^", name = "Pressure Legend", desc = "Reach 120 rank points", cur = d.rankPoints or 0, need = 120 },
		{ id = "gear_collector", icon = "+", name = "Gear Collector", desc = "Own all 4 nozzle/foam unlocks", cur = owned, need = 4 },
		{ id = "fund_5", icon = "%", name = "Crew Patron", desc = "Crew Fund level 5", cur = d.fundLevel or 0, need = 5 },
		{ id = "level_10", icon = "!", name = "Seasoned", desc = "Reach level 10", cur = d.level or 1, need = 10 },
		{ id = "weekly_done", icon = "~", name = "Weekly Contract", desc = "Complete a weekly contract", cur = (d.weeklyEver or d.weekDone) and CONFIG.WeeklyContract.Goal or (CONFIG.weeklyFor and CONFIG.weeklyFor(d).prog or (d.weekProg or 0)), need = CONFIG.WeeklyContract.Goal },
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
			{ name = "Nozzles & foam", icon = "+", cur = owned, need = 4 },
			{ name = "Pressure tiers", icon = ">", cur = tiers.pressure or 0, need = #PRESSURE_PRICE },
			{ name = "Tank tiers", icon = "U", cur = tiers.tank or 0, need = #TANK_PRICE },
			{ name = "Hose tiers", icon = "S", cur = tiers.hose or 0, need = #HOSE_PRICE },
			-- SAME ladder careerFor uses (CONFIG.RankPointsLadder):
			-- collection cur == CAREER rankIndex, by construction
			{ name = "Career ranks", icon = "^", cur = (function()
				local pts, idx = d.rankPoints or 0, 1
				for i, need in ipairs(CONFIG.RankPointsLadder) do
					if pts >= need then idx = i end
				end
				return idx
			end)(), need = #CONFIG.RankPointsLadder },
		} }
end

-- PW proof round 3 (checklist gap 10): achievements used to earn
-- silently -- TROPHIES changed with no moment. Baseline-seeded at
-- load (returning players are not spammed for old earns); call
-- after finish/buy/crew-net, the three places the inputs move.
-- One combined delayed toast so it never buries the pay toast.
function CONFIG.achCheck(player, d)
	if not player or not d then return end
	local list = CONFIG.achievementsFor(d).list
	if not d._achSeen then
		d._achSeen = {}
		for _, a in ipairs(list) do if a.earned then d._achSeen[a.id] = true end end
		return
	end
	local fresh = {}
	for _, a in ipairs(list) do
		if a.earned and not d._achSeen[a.id] then
			d._achSeen[a.id] = true
			table.insert(fresh, a)
		end
	end
	if #fresh > 0 then
		-- Name the achievement AND its reward: achievements pay no
		-- coins (display only), the reward is the TROPHIES entry +
		-- the gold Trophy Hall lamp. Say so, or players wait for
		-- coins that never come. Single earn also names the deed.
		local names = {}
		for i = 1, math.min(#fresh, 3) do names[i] = fresh[i].name end
		local msg
		if #fresh == 1 then
			msg = string.format("Achievement earned: %s (%s) -- see TROPHIES; your Trophy Hall lamp for it is gold now.",
				fresh[1].name, fresh[1].desc)
		else
			msg = "Achievements earned: " .. table.concat(names, ", ")
				.. (#fresh > 3 and string.format(" (+%d more)", #fresh - 3) or "")
				.. " -- see TROPHIES; your Trophy Hall lamps for them are gold now."
		end
		task.delay(3.5, function()
			if playerData[player] == d then toast(player, msg) end
		end)
	end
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
-- First season "Spring Wash": detailed hub decor (garland swags of
-- blossom/leaf clusters + ribbon wedges, tulip planters, wreaths,
-- paper lanterns, blossom drifts) + fresh lighting tint. Runtime
-- toggle via Workspace attribute SeasonalEnabled (or CONFIG at boot):
-- decor lives in ONE folder, built/destroyed whole (no leaked parts,
-- partCount reconciled), lighting base captured + restored exactly.
-- All decor query/collide OFF (overhead or flat/off-lane): walk grid,
-- truck lanes and spray rays are untouched. Budget <= PartBudget.
CONFIG.seasonalDecor = { folder = nil, count = 0, base = nil }
function CONFIG.seasonalEnabled()
	local o = Workspace:GetAttribute("SeasonalEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Seasons.Enabled == true
end
function CONFIG.seasonalState()
	return { enabled = CONFIG.seasonalEnabled(), name = CONFIG.Seasons.Name,
		variant = CONFIG.Seasons.Variant, decorParts = CONFIG.seasonalDecor.count }
end
function CONFIG.seasonalClear() -- on CONFIG: 200-local limit
	local sd = CONFIG.seasonalDecor
	if sd.folder then sd.folder:Destroy() sd.folder = nil end
	partCount -= sd.count
	sd.count = 0
	sd.base = nil
	CONFIG.applyLighting() -- round 8: one lighting authority
end
function CONFIG.seasonalBuild()
	local sd = CONFIG.seasonalDecor
	if sd.folder then return end -- idempotent: rapid toggle-on never stacks
	local before = partCount
	local f = Instance.new("Folder")
	f.Name = "SeasonalDecor"
	f.Parent = worldRoot
	sd.folder = f
	local blossom = { Color3.fromRGB(232, 178, 196), Color3.fromRGB(240, 214, 204),
		Color3.fromRGB(244, 230, 200), Color3.fromRGB(196, 214, 168) }
	local leafC = Color3.fromRGB(92, 140, 82)
	local goldC = Color3.fromRGB(212, 172, 84)
	-- garland swag between two points: sagging strand of blossom/leaf
	-- clusters + ribbon wedges (no blocks, no sign boards)
	local function swag(x0, y0, z0, x1, y1, z1, n, seed)
		for i = 0, n do
			local t = i / n
			local x = x0 + (x1 - x0) * t
			local y = y0 + (y1 - y0) * t - math.sin(t * math.pi) * 1.5
			local z = z0 + (z1 - z0) * t
			P(f, Vector3.new(0.72, 0.72, 0.72), CFrame.new(x, y, z),
				blossom[(i + seed) % #blossom + 1], Enum.Material.Grass,
				{ name = "SpringBlossom", shape = Enum.PartType.Ball, query = false })
			if i % 2 == 0 then
				P(f, Vector3.new(0.55, 0.9, 0.12),
					CFrame.new(x, y - 0.62, z) * CFrame.Angles(math.pi, 0, math.rad(i % 4 == 0 and 9 or -9)),
					i % 4 == 0 and goldC or leafC, Enum.Material.Fabric,
					{ name = "SpringRibbon", wedge = true, query = false })
			end
		end
	end
	-- spawn path + plaza + shop approach swags (overhead)
	swag(-15.5, 11.2, 46, 15.5, 11.2, 46, 16, 0)
	swag(-12, 10.6, 66, 26, 10.6, 40, 18, 1)
	swag(-20, 11.4, -34, 20, 11.4, -34, 16, 2)
	swag(-34, 10.8, 20, 34, 10.8, 20, 18, 3)
	-- paper lanterns hanging under the spawn swag (emissive, no lights)
	for i = -3, 3 do
		local lx = i * 4.2
		local ly = 11.2 - math.sin((i + 3) / 6 * math.pi) * 1.5
		P(f, Vector3.new(0.08, 0.8, 0.08), CFrame.new(lx, ly - 0.4, 46),
			C.woodDark, Enum.Material.Wood, { name = "LanternCord", query = false })
		P(f, Vector3.new(1.05, 1.25, 1.05), CFrame.new(lx, ly - 1.45, 46),
			i % 2 == 0 and Color3.fromRGB(246, 226, 196) or Color3.fromRGB(236, 196, 196),
			Enum.Material.SmoothPlastic, { name = "SpringLantern", shape = Enum.PartType.Ball, query = false, refl = 0.1 })
		P(f, Vector3.new(0.5, 0.18, 0.5), CFrame.new(lx, ly - 2.12, 46),
			goldC, Enum.Material.Metal, { name = "LanternCap", shape = Enum.PartType.Cylinder, query = false })
	end
	-- tulip planters flanking entry walk + plaza (stem + petal cup + leaf)
	local tulipCols = { Color3.fromRGB(214, 110, 120), Color3.fromRGB(232, 196, 104),
		Color3.fromRGB(240, 226, 208), Color3.fromRGB(196, 140, 180) }
	for _, base in ipairs({ { -8, 62 }, { 8, 68 }, { 24, 62 }, { 30, 44 }, { -16, 38 }, { 40, 38 } }) do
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
				leafC, Enum.Material.Grass, { name = "TulipStem", shape = Enum.PartType.Cylinder, query = false })
			P(f, Vector3.new(0.62, 0.8, 0.62), CFrame.new(tx, 2.85, tz),
				tulipCols[(k + math.abs(base[1])) % #tulipCols + 1], Enum.Material.Fabric,
				{ name = "TulipCup", shape = Enum.PartType.Ball, query = false })
			P(f, Vector3.new(0.16, 0.9, 0.4),
				CFrame.new(tx + 0.3, 1.7, tz) * CFrame.Angles(0, a, math.rad(38)),
				leafC, Enum.Material.Grass, { name = "TulipLeaf", wedge = true, query = false })
		end
	end
	-- blossom wreaths on the plaza/shop signs (ring of clusters)
	for _, wb in ipairs({ { -24, 34 }, { 24, -34 } }) do
		for k = 0, 11 do
			local a = k / 12 * math.pi * 2
			P(f, Vector3.new(0.66, 0.66, 0.66),
				CFrame.new(wb[1] + math.cos(a) * 2.1, 8.6 + math.sin(a) * 2.1, wb[2] + 0.6),
				k % 3 == 0 and leafC or blossom[k % #blossom + 1], Enum.Material.Grass,
				{ name = "SpringWreath", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- blossom drifts under entry trees / lawn edges (flat, walk-over)
	for i = -3, 3 do
		P(f, Vector3.new(6.5, 0.5, 3.6), CFrame.new(i * 11, 0.32, 74 + (i % 2) * 4),
			Color3.fromRGB(240, 206, 216), Enum.Material.Grass,
			{ name = "BlossomDrift", shape = Enum.PartType.Ball, query = false })
		P(f, Vector3.new(4.2, 0.4, 2.6), CFrame.new(i * 13 + 5, 0.3, 30),
			Color3.fromRGB(236, 216, 196), Enum.Material.Grass,
			{ name = "BlossomDrift", shape = Enum.PartType.Ball, query = false })
	end
	sign(f, 0, 8.4, 46, 17, 2.6, 180, "SPRING WASH", "blossom season - fresh dirt everywhere",
		Color3.fromRGB(52, 96, 78), C.white)
	for _, d in ipairs(f:GetDescendants()) do if d:IsA("BasePart") then d.CanQuery = false end end
	sd.count = partCount - before
	CONFIG.applyLighting() -- round 8: spring tint via central manager
end
function CONFIG.applySeasonal()
	if CONFIG.seasonalEnabled() then CONFIG.seasonalBuild() else CONFIG.seasonalClear() end
end
pcall(function()
	Workspace:GetAttributeChangedSignal("SeasonalEnabled"):Connect(function()
		CONFIG.applySeasonal()
		if broadcastState then broadcastState() end
	end)
end)


---------------------------------------------------------------- SEASON 2 (round 8, flag OFF) "Summer Splash"
-- Beach-umbrella / inflatable-ring / lemonade-stand / misting-arch
-- hub dressing. Same contract as season 1: ONE folder built and
-- destroyed whole, 0 collidable/query, budget <= 300, lighting via
-- CONFIG.applyLighting, zero gameplay/economy effect.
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
	local stripeCols = { Color3.fromRGB(232, 110, 84), Color3.fromRGB(246, 238, 220),
		Color3.fromRGB(64, 160, 190), Color3.fromRGB(246, 238, 220) }
	-- striped beach umbrellas (pole + cone canopy + wedge stripes + finial)
	for _, u in ipairs({ { -18, 66 }, { 26, 66 }, { -30, 30 }, { 44, 26 }, { -14, -30 }, { 30, -30 } }) do
		P(f, Vector3.new(0.34, 8.6, 0.34), CFrame.new(u[1], 4.3, u[2]) * CFrame.Angles(math.rad(6), 0, math.rad(-4)),
			C.woodDark, Enum.Material.Wood, { name = "SummerUmbrellaPole", shape = Enum.PartType.Cylinder, query = false })
		P(f, Vector3.new(9.5, 3.0, 9.5), CFrame.new(u[1] - 0.3, 8.6, u[2] + 0.45),
			stripeCols[2], Enum.Material.Fabric, { name = "SummerUmbrella", mesh = "cone", query = false })
		for k = 0, 5 do
			local a = k / 6 * math.pi * 2
			P(f, Vector3.new(1.5, 2.6, 0.16),
				CFrame.new(u[1] - 0.3 + math.cos(a) * 3.1, 8.35, u[2] + 0.45 + math.sin(a) * 3.1)
					* CFrame.Angles(math.sin(a) * 0.62, -a, -math.cos(a) * 0.62),
				stripeCols[k % #stripeCols + 1], Enum.Material.Fabric,
				{ name = "SummerUmbrellaStripe", wedge = true, query = false })
		end
		P(f, Vector3.new(0.55, 0.55, 0.55), CFrame.new(u[1] - 0.3, 10.35, u[2] + 0.45),
			Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
			{ name = "SummerUmbrellaFinial", shape = Enum.PartType.Ball, query = false })
		-- towel under each umbrella (striped flat wedges, walk-over)
		for k = 0, 2 do
			box(f, u[1] - 1.6 + k * 1.6, 0.34, u[2] + 3.4, 1.5, 0.1, 4.6,
				stripeCols[(k + 1) % #stripeCols + 1], Enum.Material.Fabric, 12,
				{ name = "SummerTowel", query = false })
		end
	end
	-- inflatable rings leaning by the plaza + shop (ball-segment torus)
	for _, r in ipairs({ { 12, 58, 0 }, { 34, 40, 1 }, { -22, -22, 2 } }) do
		for k = 0, 9 do
			local a = k / 10 * math.pi * 2
			P(f, Vector3.new(1.05, 1.05, 1.05),
				CFrame.new(r[1] + math.cos(a) * 1.85, 2.15 + math.sin(a) * 1.85, r[2]),
				k % 2 == 0 and stripeCols[r[3] % #stripeCols + 1] or stripeCols[2],
				Enum.Material.SmoothPlastic,
				{ name = "SummerRing", shape = Enum.PartType.Ball, query = false, refl = 0.2 })
		end
	end
	-- beach balls with stripe bands
	for _, b in ipairs({ { -8, 52 }, { 20, 34 }, { 6, -18 } }) do
		P(f, Vector3.new(2.3, 2.3, 2.3), CFrame.new(b[1], 1.45, b[2]),
			stripeCols[3], Enum.Material.SmoothPlastic,
			{ name = "SummerBeachBall", shape = Enum.PartType.Ball, query = false, refl = 0.25 })
		for k = 0, 2 do
			P(f, Vector3.new(2.42, 0.55, 2.42),
				CFrame.new(b[1], 1.45, b[2]) * CFrame.Angles(0, k * 1.05, 0),
				stripeCols[k % #stripeCols + 1], Enum.Material.SmoothPlastic,
				{ name = "SummerBallBand", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- misting arch over the entry walk (posts, arc segments, nozzle dots)
	for _, sx in ipairs({ -7, 7 }) do
		P(f, Vector3.new(0.5, 11, 0.5), CFrame.new(sx, 5.5, 46),
			Color3.fromRGB(64, 160, 190), Enum.Material.Metal,
			{ name = "SummerMistPost", shape = Enum.PartType.Cylinder, query = false })
	end
	for k = 0, 8 do
		local a = k / 8 * math.pi
		local ax, ay = math.cos(a) * 7, 11 + math.sin(a) * 2.6
		P(f, Vector3.new(1.9, 0.42, 0.42), CFrame.new(ax, ay, 46) * CFrame.Angles(0, 0, a + math.pi / 2),
			Color3.fromRGB(64, 160, 190), Enum.Material.Metal,
			{ name = "SummerMistArc", shape = Enum.PartType.Cylinder, query = false })
		P(f, Vector3.new(0.3, 0.3, 0.3), CFrame.new(ax, ay - 0.45, 46),
			Color3.fromRGB(180, 225, 245), Enum.Material.Glass,
			{ name = "SummerMistNozzle", shape = Enum.PartType.Ball, query = false, transp = 0.3 })
	end
	-- lemonade stand: counter, awning wedges, cups, lemon crate
	do
		local lx, lz = -34, 52
		box(f, lx, 1.7, lz, 8.5, 3.4, 3.2, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "SummerStand", query = false, shadow = true })
		box(f, lx, 3.55, lz, 9.2, 0.3, 3.9, C.trim, Enum.Material.Wood, 0,
			{ name = "SummerStandTop", query = false })
		for _, sx in ipairs({ -4, 4 }) do
			P(f, Vector3.new(0.3, 4.6, 0.3), CFrame.new(lx + sx, 5.6, lz - 1.4),
				C.woodDark, Enum.Material.Wood,
				{ name = "SummerStandPost", shape = Enum.PartType.Cylinder, query = false })
		end
		for k = 0, 4 do
			P(f, Vector3.new(1.9, 0.18, 4.6),
				CFrame.new(lx - 3.8 + k * 1.9, 8.0, lz) * CFrame.Angles(math.rad(-14), 0, 0),
				stripeCols[k % #stripeCols + 1], Enum.Material.Fabric,
				{ name = "SummerAwning", wedge = true, query = false })
		end
		for k = 0, 4 do
			P(f, Vector3.new(0.55, 0.8, 0.55), CFrame.new(lx - 3 + k * 1.5, 4.1, lz + 0.8),
				Color3.fromRGB(246, 222, 130), Enum.Material.Glass,
				{ name = "SummerCup", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
		end
		for k = 0, 5 do
			P(f, Vector3.new(0.72, 0.72, 0.72),
				CFrame.new(lx + 5.6 + (k % 3) * 0.85, 0.75 + math.floor(k / 3) * 0.7, lz + 1.5),
				Color3.fromRGB(240, 210, 80), Enum.Material.SmoothPlastic,
				{ name = "SummerLemon", shape = Enum.PartType.Ball, query = false })
		end
		sign(f, lx, 6.4, lz + 2.1, 9, 1.9, 180, "LEMONADE", "summer splash special",
			Color3.fromRGB(64, 140, 170), C.white)
	end
	-- palm planters flanking the plaza (trunk rings + frond wedges)
	for _, pp in ipairs({ { -26, 66 }, { 38, 58 }, { -38, -14 }, { 48, -14 } }) do
		P(f, Vector3.new(3.0, 1.1, 3.0), CFrame.new(pp[1], 0.55, pp[2]),
			Color3.fromRGB(170, 120, 84), Enum.Material.Brick,
			{ name = "SummerPalmPot", shape = Enum.PartType.Cylinder, query = false, shadow = true })
		for k = 0, 3 do
			P(f, Vector3.new(0.85 - k * 0.13, 2.1, 0.85 - k * 0.13),
				CFrame.new(pp[1] + k * 0.28, 2.0 + k * 1.95, pp[2]),
				Color3.fromRGB(140, 108, 76), Enum.Material.Wood,
				{ name = "SummerPalmTrunk", shape = Enum.PartType.Cylinder, query = false })
		end
		for k = 0, 6 do
			local a = k / 7 * math.pi * 2
			P(f, Vector3.new(0.5, 4.6, 0.14),
				CFrame.new(pp[1] + 1.1 + math.cos(a) * 1.9, 10.6, pp[2] + math.sin(a) * 1.9)
					* CFrame.Angles(math.sin(a) * 1.05, -a, -math.cos(a) * 1.05),
				Color3.fromRGB(74, 150, 84), Enum.Material.Grass,
				{ name = "SummerPalmFrond", wedge = true, query = false })
		end
	end
	sign(f, 0, 8.4, 38, 17, 2.6, 180, "SUMMER SPLASH", "umbrellas up - dirt down",
		Color3.fromRGB(44, 120, 160), C.white)
	for _, d in ipairs(f:GetDescendants()) do if d:IsA("BasePart") then d.CanQuery = false end end
	sd.count = partCount - before
	CONFIG.applyLighting()
end
function CONFIG.applySeasonal2()
	if CONFIG.season2Enabled() then CONFIG.seasonal2Build() else CONFIG.seasonal2Clear() end
end
function CONFIG.pollEnv(seconds)
	-- called ~1x/sec from the coop poll loop: toggle decor, advance
	-- the day/night clock, keep lighting/work lights current.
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
			if broadcastState then broadcastState() end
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
	-- CrewB facade: warmer textured brick + stone base course; the
	-- exterior side walls (spawn-facing east side) were blank brick
	box(hall, cx, 7.5, cz - 15, 48, 15, 1.2, Color3.fromRGB(172, 106, 80),
		Enum.Material.Brick, 0, { name = "TrophyBackWall", collide = true, shadow = true, tex = "brick", texFaces = "Back,Front" })
	box(hall, cx, 2.2, cz - 14.3, 48, 4.4, 0.35, C.woodDark, Enum.Material.WoodPlanks, 0,
		{ name = "TrophyWainscot", query = false })
	box(hall, cx, 14.6, cz - 14.3, 48, 0.9, 0.5, C.trim, Enum.Material.Marble, 0,
		{ name = "TrophyCornice", query = false })
	for _, sx in ipairs({ -1, 1 }) do
		box(hall, cx + sx * 24, 7.5, cz - 4, 1.2, 15, 23, Color3.fromRGB(172, 106, 80),
			Enum.Material.Brick, 0, { name = "TrophySideWall", collide = true, shadow = true, tex = "brick", texFaces = "Left,Right" })
		box(hall, cx + sx * 24.55, 1.15, cz - 4, 1.1, 2.3, 23.6, Color3.fromRGB(214, 202, 180),
			Enum.Material.Marble, 0, { name = "TrophyStoneBase", collide = true, shadow = true, tex = "marble" })
		box(hall, cx + sx * 24.55, 14.35, cz - 4, 1.1, 1.0, 23.6, Color3.fromRGB(232, 222, 200),
			Enum.Material.Marble, 0, { name = "TrophySideCornice", shadow = true })
		-- exterior windows: stone frame, deep glass, mullions, shutters
		for k = 0, 1 do
			local wz = cz - 10 + k * 11
			box(hall, cx + sx * 24.75, 9.3, wz, 0.55, 8.4, 5.8, Color3.fromRGB(232, 222, 200),
				Enum.Material.Marble, 0, { name = "TrophyExtWindowFrame", shadow = true })
			box(hall, cx + sx * 24.95, 9.3, wz, 0.4, 7.5, 4.9, Color3.fromRGB(58, 104, 132),
				Enum.Material.Glass, 0, { name = "TrophyExtWindow", transp = 0.22, refl = 0.35 })
			box(hall, cx + sx * 25.15, 9.3, wz, 0.3, 7.5, 0.5, Color3.fromRGB(40, 44, 50),
				Enum.Material.Wood, 0, { name = "TrophyExtMullion", shadow = true })
			box(hall, cx + sx * 25.15, 9.3, wz, 0.3, 0.5, 4.9, Color3.fromRGB(40, 44, 50),
				Enum.Material.Wood, 0, { name = "TrophyExtMullion", shadow = true })
			for _, sz in ipairs({ -1, 1 }) do
				box(hall, cx + sx * 24.8, 9.3, wz + sz * 3.85, 0.45, 7.6, 1.7, Color3.fromRGB(44, 92, 72),
					Enum.Material.WoodPlanks, 0, { name = "TrophyShutter", shadow = true, tex = "siding" })
			end
			box(hall, cx + sx * 24.9, 13.85, wz, 0.95, 0.75, 7.2, Color3.fromRGB(196, 182, 156),
				Enum.Material.Marble, 0, { name = "TrophyExtWindowHeader", shadow = true })
			box(hall, cx + sx * 25.0, 4.85, wz, 1.25, 0.9, 6.8, Color3.fromRGB(154, 84, 62),
				Enum.Material.Brick, 0, { name = "TrophyExtPlanter", shadow = true, tex = "brick" })
		end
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
		P(hall, Vector3.new(11.5, 2.05, 2.05), CFrame.new(px, 6.4, cz + 13.5) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 234, 220), Enum.Material.Marble,
			{ name = "TrophyColumn", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(hall, px, 12.5, cz + 13.5, 3.1, 0.9, 3.1, Color3.fromRGB(232, 222, 200), Enum.Material.Marble, 0,
			{ name = "TrophyCapital", shadow = true })
		box(hall, px, 0.95, cz + 13.5, 3.3, 0.9, 3.3, Color3.fromRGB(214, 202, 180), Enum.Material.Marble, 0,
			{ name = "TrophyColumnBase", collide = true, shadow = true })
		for _, ry in ipairs({ 2.1, 11.35 }) do
			P(hall, Vector3.new(0.55, 2.45, 2.45), CFrame.new(px, ry, cz + 13.5) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
				{ name = "TrophyColumnCollar", shape = Enum.PartType.Cylinder, shadow = true })
		end
	end
	-- layered entablature: dentil band + frieze (sign) + architrave,
	-- then raking pediment cornice up to the ridge medallion
	box(hall, cx, 12.62, cz + 13.6, 51, 0.75, 2.7, Color3.fromRGB(196, 182, 156), Enum.Material.Marble, 0,
		{ name = "TrophyDentilBand", shadow = true })
	box(hall, cx, 13.6, cz + 13.5, 50, 1.5, 2.2, C.trim, Enum.Material.Marble, 0,
		{ name = "TrophyEntablature", shadow = true })
	box(hall, cx, 14.62, cz + 13.6, 51.5, 0.8, 2.9, Color3.fromRGB(238, 230, 210), Enum.Material.Marble, 0,
		{ name = "TrophyArchitrave", shadow = true })
	for _, sx in ipairs({ -1, 1 }) do
		P(hall, Vector3.new(25.4, 1.15, 2.6),
			CFrame.new(cx + sx * 12.1, 17.45, cz + 13.7) * CFrame.Angles(0, 0, math.rad(sx * -13.5)),
			Color3.fromRGB(238, 230, 210), Enum.Material.Marble,
			{ name = "TrophyPedimentCornice", shadow = true })
		box(hall, cx + sx * 24.6, 15.35, cz + 13.6, 2.6, 1.6, 2.9, Color3.fromRGB(214, 202, 180),
			Enum.Material.Marble, 0, { name = "TrophyPedimentFoot", shadow = true })
	end
	sign(hall, cx, 13.6, cz + 14.9, 30, 2.2, 180, "TROPHY HALL",
		"hold the prompt key inside - your earned lamps light up", Color3.fromRGB(52, 44, 38), C.white)
	-- wedge roof + ridge + finials + ceiling beams
	for _, sx in ipairs({ -1, 1 }) do
		P(hall, Vector3.new(27.5, 1.05, 34.5),
			CFrame.new(cx + sx * 12.2, 17.6, cz - 1) * CFrame.Angles(0, 0, math.rad(sx * -17)),
			Color3.fromRGB(60, 74, 98), Enum.Material.Slate,
			{ name = "TrophyRoof", collide = true, shadow = true, tex = "shingle", texFaces = "Top" })
		box(hall, cx + sx * 25.35, 14.15, cz - 1, 1.25, 1.25, 34.8, Color3.fromRGB(238, 230, 210),
			Enum.Material.Marble, 0, { name = "TrophyEaveFascia", shadow = true })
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
		rankPoints = 0, fundLevel = 0, level = 1, owned = {}, tiers = {}, weekProg = 0 }).list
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
	-- modeled graduated nozzle display on a marble plinth.
	box(hall, cx - 23.2, 1.1, cz + 8, 2.6, 2.2, 13, C.trim,
		Enum.Material.Marble, 0, { name = "CollectionPlinth", collide = true, shadow = true, tex = "marble" })
	for i, c in ipairs({ Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
		Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120),
		Color3.fromRGB(240, 204, 96) }) do
		local nz = cz + 3.2 + (i - 1) * 2.4
		P(hall, Vector3.new(1.1 + i * 0.22, 1.9 + i * 0.4, 1.1 + i * 0.22),
			CFrame.new(cx - 23.2, 3.1 + i * 0.2, nz), c, Enum.Material.Metal,
			{ name = "CollectionNozzle", mesh = "cone", query = false, refl = 0.45 })
		P(hall, Vector3.new(0.5, 1.0, 1.0),
			CFrame.new(cx - 23.2, 2.45, nz) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood,
			{ name = "CollectionNozzleStem", shape = Enum.PartType.Cylinder, query = false })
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
			P(hall, Vector3.new(1.7, 0.42, 34.6),
				CFrame.new(cx + sx * (2.5 + t * 20), 20.3 - t * 5.9, cz - 1)
					* CFrame.Angles(0, 0, math.rad(sx * -17)),
				row % 2 == 0 and Color3.fromRGB(96, 112, 140) or Color3.fromRGB(44, 56, 78),
				Enum.Material.Slate, { name = "TrophyShingleStripe", shadow = true })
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

-- Bobby reference bar: dense modeled market stalls on the main-street
-- south sidewalk (striped scalloped awnings, counters, crates,
-- barrels, hanging lanterns, pennant banners, one-word signs facing
-- the plaza approach). Vibrant saturated colors, no copied layout.
function CONFIG.buildMarketStalls(hub)
	local m = model(hub, "MarketStalls")
	local defs = {
		{ x = -42, c = Color3.fromRGB(232, 64, 84), label = "NOZZLES" },
		{ x = -14, c = Color3.fromRGB(20, 168, 168), label = "FOAM" },
		{ x = 14, c = Color3.fromRGB(255, 150, 36), label = "TANKS" },
		{ x = 42, c = Color3.fromRGB(140, 84, 220), label = "SNACKS" },
	}
	for _, d in ipairs(defs) do
		local x, z = d.x, 26
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				box(m, x + sx * 5.4, 4.4, z + sz * 3.2, 0.55, 8.8, 0.55, C.woodDark,
					Enum.Material.Wood, 0, { name = "StallPost", collide = true, shadow = true })
			end
		end
		box(m, x, 2.0, z + 2.6, 12, 3.4, 2.2, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "StallCounter", collide = true, shadow = true, tex = "wood", texFaces = "Back,Top" })
		box(m, x, 3.85, z + 2.6, 12.6, 0.35, 2.8, d.c, Enum.Material.Wood, 0,
			{ name = "StallCounterTop", shadow = true })
		box(m, x, 4.6, z - 3.0, 11.4, 6.8, 0.4, Color3.fromRGB(250, 240, 220),
			Enum.Material.Fabric, 0, { name = "StallBack", shadow = true })
		for lvl = 0, 1 do -- back shelves with bottles/nozzle cones
			box(m, x, 3.2 + lvl * 2.4, z - 2.4, 10.6, 0.3, 1.4, C.woodDark,
				Enum.Material.Wood, 0, { name = "StallShelf", query = false })
			for i = 0, 5 do
				local px = x - 4.4 + i * 1.75
				if (i + lvl) % 2 == 0 then
					P(m, Vector3.new(1.15, 0.72, 0.72), CFrame.new(px, 3.95 + lvl * 2.4, z - 2.4) * CFrame.Angles(0, 0, math.rad(90)),
						({ d.c, C.yellow, Color3.fromRGB(70, 190, 110) })[(i % 3) + 1],
						Enum.Material.SmoothPlastic, { name = "StallBottle", shape = Enum.PartType.Cylinder, query = false })
				else
					P(m, Vector3.new(0.8, 1.05, 0.8), CFrame.new(px, 3.9 + lvl * 2.4, z - 2.4),
						d.c, Enum.Material.Metal, { name = "StallNozzle", mesh = "cone", query = false })
				end
			end
		end
		for i = 0, 7 do -- striped sloped awning + scalloped front edge
			local ax = x - 5.6 + i * 1.6
			local stripe = box(m, ax, 9.6, z + 0.6, 1.6, 0.22, 9.2,
				i % 2 == 0 and d.c or Color3.fromRGB(255, 248, 236),
				Enum.Material.Fabric, 0, { name = "StallAwning", shadow = true })
			stripe.CFrame = CFrame.new(ax, 9.6, z + 0.6) * CFrame.Angles(math.rad(16), 0, 0)
			P(m, Vector3.new(1.5, 1.5, 1.5), CFrame.new(ax, 8.35, z + 4.9),
				i % 2 == 0 and d.c or Color3.fromRGB(255, 248, 236),
				Enum.Material.Fabric, { name = "AwningScallop", shape = Enum.PartType.Ball, query = false })
		end
		for i = -1, 1 do -- hanging warm lanterns under the awning
			P(m, Vector3.new(1.5, 0.14, 0.14), CFrame.new(x + i * 3.6, 8.7, z + 3.4) * CFrame.Angles(0, 0, math.rad(90)),
				C.black, Enum.Material.Metal, { name = "LanternCord", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(1.05, 1.35, 1.05), CFrame.new(x + i * 3.6, 7.55, z + 3.4),
				Color3.fromRGB(255, 196, 92), Enum.Material.Neon,
				{ name = "StallLantern", shape = Enum.PartType.Ball, query = false })
		end
		sign(m, x, 11.3, z + 3.4, 9, 2.0, 180, d.label, nil, d.c, C.white)
		v9Crate(m, x - 7.6, 1.5, z + 3.4, 3.2, 9)
		v9Barrel(m, x + 7.6, z + 3.2, d.c)
		CONFIG.v9WasherUnit(m, CFrame.new(x + 8.6, 0.1, z - 1.5) * CFrame.Angles(0, math.pi - 0.5, 0), d.c)
	end
	-- pennant banners strung between stall roofs
	for _, pair in ipairs({ { -42, -14 }, { -14, 14 }, { 14, 42 } }) do
		v9StringLights(m, pair[1] + 5, 12.6, 29.5, pair[2] - 5, 12.6, 29.5, 7)
		for i = 0, 5 do
			local t = (i + 0.5) / 6
			local px = pair[1] + 5 + (pair[2] - pair[1] - 10) * t
			local py = 12.6 - math.sin(t * math.pi) * 0.85 - 0.75
			P(m, Vector3.new(1.35, 1.7, 0.12), CFrame.new(px, py, 29.5) * CFrame.Angles(math.pi, 0, math.rad(i % 2 == 0 and 6 or -6)),
				({ Color3.fromRGB(232, 64, 84), Color3.fromRGB(255, 196, 40),
					Color3.fromRGB(20, 168, 168), Color3.fromRGB(140, 84, 220) })[(i % 4) + 1],
				Enum.Material.Fabric, { name = "StallPennant", wedge = true, query = false })
		end
	end
end

---------------------------------------------------------------- HUB (v6, generous: Bobby "better too big then too small")
-- ~520x420 company yard at the origin. Shop north-center, job-board
-- plaza south-center, wide main street between them, truck yard west,
-- leaderboard/fountain plaza east, reserved future lots NE/NW,
-- park SW, deco storefronts lining both streets. NO job properties.
local HUB_W, HUB_D = 360, 300 -- Jan 2: BIG hub (Bobby: map tiny/cluttered); was 230x200 compact

local function reservedLot(parent, cx, cz, name, sub)
	-- grassed-over future lot with stacked materials: intentional, not
	-- an empty slab with a giant sign
	box(parent, cx, 0.24, cz, 86, 0.35, 64, Color3.fromRGB(80, 124, 62), Enum.Material.Grass, 0,
		{ name = "ReservedGrass", collide = true, tex = "grass", texFaces = "Top" })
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

-- DETAIL WAVE 2026-12-31 (Bobby Play: "hub sparse/flat, isolated shop
-- on huge flat grass, empty horizon... I want most of the stuff to be
-- models"). Modeled helpers existed, but the CENTER cross (shop /
-- plaza / main-street quadrants, exactly Bobby's screenshot) was lawn
-- + path and the horizon was hedge + hills. This wave fills quadrants
-- with modeled pocket parks / work-yard dressing, a planted median,
-- curb-parked cars, shop-front depth, neighboring-building skyline.
-- Funded by trimming flat filler (speckle, hedge blobs, bush flowers).
-- Walk lanes clear: center path, entry diagonal, board, lot, truck pad.
function CONFIG.buildHubDetailWave(hub) -- on CONFIG: 200-local cap
	local dw = model(hub, "HubDetailWave")
	local function bench(x, z, yaw)
		local b = model(dw, "Bench")
		local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw), 0)
		for i = -1, 1 do
			LP(b, base, 0, 1.45, i * 0.62, 7.2, 0.28, 0.52, C.wood, Enum.Material.WoodPlanks, 0, 0, 0,
				{ name = "BenchSlat", collide = i == 0, shadow = true })
			LP(b, base, 0, 2.5 + i * 0.55, 1.05 + i * 0.14, 7.2, 0.42, 0.22, C.wood, Enum.Material.WoodPlanks, -14, 0, 0,
				{ name = "BenchBack", query = false })
		end
		for _, sx in ipairs({ -3.1, 3.1 }) do
			LP(b, base, sx, 0.7, 0, 0.42, 1.4, 1.9, C.black, Enum.Material.Metal, 0, 0, 0,
				{ name = "BenchLeg", collide = true })
			LP(b, base, sx, 2.15, 0.55, 0.36, 0.24, 2.3, C.black, Enum.Material.Metal, 0, 0, 0,
				{ name = "BenchArm", query = false })
		end
	end
	local function lamp(x, z)
		local l = model(dw, "ParkLamp")
		P(l, Vector3.new(0.5, 9.5, 0.5), CFrame.new(x, 4.75, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(44, 58, 66), Enum.Material.Metal,
			{ name = "LampPost", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(l, Vector3.new(1.5, 0.8, 1.5), CFrame.new(x, 0.4, z) * CFrame.Angles(0, 0, math.rad(90)),
			C.concreteDark, Enum.Material.Concrete, { name = "LampBase", shape = Enum.PartType.Cylinder, collide = true })
		P(l, Vector3.new(1.25, 1.5, 1.25), CFrame.new(x, 10.1, z),
			Color3.fromRGB(246, 226, 196), Enum.Material.Glass,
			{ name = "LampGlobe", shape = Enum.PartType.Ball, query = false, refl = 0.15 })
		P(l, Vector3.new(1.9, 0.5, 1.9), CFrame.new(x, 11.05, z),
			Color3.fromRGB(44, 58, 66), Enum.Material.Metal,
			{ name = "LampCap", mesh = "cone", query = false })
	end
	local function planter(x, z, yaw)
		local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
		LP(dw, base, 0, 0.85, 0, 7.5, 1.7, 3.0, Color3.fromRGB(150, 96, 72), Enum.Material.Brick, 0, 0, 0,
			{ name = "PlanterBox", collide = true, shadow = true })
		LP(dw, base, 0, 1.78, 0, 7.9, 0.28, 3.4, C.concrete, Enum.Material.Concrete, 0, 0, 0,
			{ name = "PlanterRim", query = false })
		LP(dw, base, 0, 1.85, 0, 7.0, 0.2, 2.5, Color3.fromRGB(74, 54, 36), Enum.Material.Ground, 0, 0, 0,
			{ name = "PlanterSoil", query = false })
		makeBush(dw, x, z, 0.85)
		for _, fx in ipairs({ -2.8, 2.8 }) do
			LP(dw, base, fx, 2.15, 0, 0.85, 0.85, 0.85,
				fx < 0 and Color3.fromRGB(214, 96, 110) or Color3.fromRGB(240, 196, 80),
				Enum.Material.SmoothPlastic, 0, 0, 0,
				{ name = "PlanterFlowers", shape = Enum.PartType.Ball, query = false })
		end
	end
	local function flowerBed(x, z, yaw)
		local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
		LP(dw, base, 0, 0.32, 0, 10, 0.64, 3.6, Color3.fromRGB(92, 66, 44), Enum.Material.Ground, 0, 0, 0,
			{ name = "FlowerBed", collide = true })
		for i = -2, 2 do
			for _, sz in ipairs({ -1.95, 1.95 }) do
				LP(dw, base, i * 2.3, 0.36, sz, 1.7, 0.6, 0.6, C.concreteDark, Enum.Material.Concrete,
					0, (i % 3) * 7 - 7, 0, { name = "BedStone", query = false })
			end
		end
		local cols = { Color3.fromRGB(214, 96, 110), Color3.fromRGB(240, 196, 80),
			Color3.fromRGB(232, 226, 200), Color3.fromRGB(160, 110, 200) }
		local r = Random.new(math.floor(x * 7 + z * 13 + 500))
		for i = 1, 10 do
			local fx, fz = r:NextNumber(-4.5, 4.5), r:NextNumber(-1.3, 1.3)
			LP(dw, base, fx, 0.95, fz, 0.16, 0.7, 0.16, C.leafDark, Enum.Material.Grass, 0, 0, 0,
				{ name = "FlowerStem", query = false })
			LP(dw, base, fx, 1.42, fz, 0.46, 0.46, 0.46, cols[(i % 4) + 1], Enum.Material.SmoothPlastic, 0, 0, 0,
				{ name = "FlowerHead", shape = Enum.PartType.Ball, query = false })
		end
	end
	local function hoseReel(x, z, yaw)
		local base = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
		for _, sx in ipairs({ -0.95, 0.95 }) do
			LP(dw, base, sx, 2.0, 0, 0.35, 3.8, 3.8, C.woodDark, Enum.Material.Wood, 0, 0, 90,
				{ name = "ReelDisc", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		end
		LP(dw, base, 0, 2.0, 0, 1.7, 3.0, 3.0, Color3.fromRGB(36, 92, 140), Enum.Material.Rubber, 0, 0, 90,
			{ name = "ReelHose", shape = Enum.PartType.Cylinder, shadow = true })
		for _, sx in ipairs({ -1.1, 1.1 }) do
			LP(dw, base, sx, 0.8, 0.9, 0.35, 2.2, 0.35, C.metal, Enum.Material.Metal, 24, 0, 0,
				{ name = "ReelLeg", collide = true })
		end
		LP(dw, base, 1.35, 2.9, 0, 0.5, 0.22, 0.22, C.red, Enum.Material.SmoothPlastic, 0, 0, 90,
			{ name = "ReelCrank", shape = Enum.PartType.Cylinder, query = false })
	end
	local function paverPath(x1, z1, x2, z2, w)
		local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
		local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
		box(dw, (x1 + x2) / 2, 0.16, (z1 + z2) / 2, w, 0.32, len,
			Color3.fromRGB(188, 176, 158), Enum.Material.Concrete, yaw,
			{ name = "PaverPath", collide = true })
		local n = math.floor(len / 4.2)
		for i = 1, n - 1 do
			local t = i / n
			box(dw, x1 + (x2 - x1) * t, 0.34, z1 + (z2 - z1) * t, w, 0.05, 0.32,
				C.concreteDark, Enum.Material.Concrete, yaw, { name = "PaverJoint", query = false })
		end
		grassTufts(dw, x1, z1 - w / 2 - 0.6, x2, z2 - w / 2 - 0.6, 14, math.floor(x1 + z1 + 700))
		grassTufts(dw, x1, z1 + w / 2 + 0.6, x2, z2 + w / 2 + 0.6, 14, math.floor(x1 - z1 + 900))
	end

	-- QUADRANT POCKETS (the lawn Bobby saw)
	paverPath(-8, -32, -44, -32, 6)
	paverPath(-8, 32, -44, 32, 6)
	paverPath(8, 32, 44, 32, 6)
	-- NW work-yard pocket
	makeTree(dw, -52, -38, 1.25, false)
	makeTree(dw, -34, -26, 1.0, true)
	bench(-44, -28.5, 180)
	planter(-44, -37, 0)
	lamp(-30, -36)
	lamp(-58, -33)
	flowerBed(-38, -41.5, 0)
	v9Crate(dw, -27, 1.5, -39, 3.4, 12)
	v9Crate(dw, -27.4, 4.1, -38.6, 2.7, -8)
	v9Barrel(dw, -31.5, -40.5, Color3.fromRGB(52, 110, 170))
	v9Barrel(dw, -29.2, -42.5, Color3.fromRGB(200, 120, 44))
	hoseReel(-24.5, -27, 24)
	makeFence(dw, -64, -43.5, -48, -43.5, Color3.fromRGB(214, 196, 170))
	hedgeRun(dw, -64, -23.5, -50, -23.5, 3.4)
	-- NE strip east/south of truck pad
	makeTree(dw, 61, -38, 1.15, false)
	makeTree(dw, 58, -26, 0.95, true)
	bench(61, -31, -90)
	planter(60, -42.5, 0)
	lamp(55, -24.5)
	v9TireStack(dw, 64, -24, 3)
	v9Barrel(dw, 52, -41, Color3.fromRGB(70, 150, 90))
	flowerBed(38, -22.8, 0)
	-- SW park pocket
	makeTree(dw, -52, 38, 1.3, false)
	makeTree(dw, -34, 27, 1.0, false)
	bench(-44, 28.5, 0)
	planter(-44, 42, 0)
	lamp(-30, 37)
	lamp(-58, 33)
	flowerBed(-38, 23.2, 0)
	hedgeRun(dw, -64, 44, -50, 44, 3.4)
	-- SE park pocket (clear of board/entry diagonal)
	makeTree(dw, 52, 38, 1.25, false)
	makeTree(dw, 61, 27, 1.05, true)
	bench(44, 28.5, 0)
	planter(46, 36, 0)
	lamp(58, 34)
	lamp(30, 26)
	flowerBed(44, 23.2, 0)
	hoseReel(63, 42, -30)
	v9Crate(dw, 28, 1.4, 40, 3.2, -14)

	-- MAIN STREET median + curb cars + sidewalk trees
	for _, mx in ipairs({ -105, -63, -28, 28, 63, 105 }) do
		box(dw, mx, 0.32, 0, 26, 0.64, 4.6, C.concrete, Enum.Material.Concrete, 0,
			{ name = "MedianCurb", collide = true })
		box(dw, mx, 0.68, 0, 25, 0.22, 3.9, C.grassDark, Enum.Material.Grass, 0,
			{ name = "MedianPlanting", query = false })
		makeBush(dw, mx - 7, 0, 1.0, true)
		makeBush(dw, mx + 7, 0, 1.0, true)
		for fi = -2, 2 do
			P(dw, Vector3.new(0.5, 0.5, 0.5), CFrame.new(mx + fi * 2.6, 1.15, (fi % 2) * 1.4 - 0.7),
				fi % 2 == 0 and Color3.fromRGB(214, 96, 110) or Color3.fromRGB(240, 196, 80),
				Enum.Material.SmoothPlastic, { name = "MedianFlower", shape = Enum.PartType.Ball, query = false })
		end
	end
	for _, tx in ipairs({ -84, -45, 45, 84 }) do makeTree(dw, tx, 0, 0.92, tx > 0) end
	for _, lx in ipairs({ -63, 63 }) do lamp(lx, 0) end
	makeCar(dw, -58, -10.6, 90, Color3.fromRGB(70, 120, 170), "CurbCarA")
	makeCar(dw, 58, 10.6, -90, Color3.fromRGB(210, 180, 90), "CurbCarB")
	for _, tx in ipairs({ -96, 96 }) do
		makeTree(dw, tx, -23.5, 1.0, false)
		makeTree(dw, tx + 14, 23.5, 1.0, true)
	end
	bench(-20, -23, 180)
	-- path edging: grass tufts (stone blocks read cheap in iter2 render)
	grassTufts(dw, -4.4, -30, -4.4, 40, 26, 1234)
	grassTufts(dw, 4.4, -30, 4.4, 40, 26, 2345)
	grassTufts(dw, -62, -40, -28, -25, 22, 3456)
	grassTufts(dw, -62, 25, -28, 42, 22, 4567)
	grassTufts(dw, 28, 25, 62, 42, 22, 5678)
	flowerBed(-9.5, -12, 90)
	flowerBed(9.5, 12, 90)

	-- SHOP FRONT depth
	box(dw, 0, 0.13, -22.6, 42, 0.26, 3.4, C.asphalt, Enum.Material.Asphalt, 0,
		{ name = "ShopApron", collide = true })
	for i = 0, 4 do
		box(dw, -16 + i * 8, 0.55, -37.5, 4.6, 0.7, 0.7, C.concrete, Enum.Material.Concrete, 0,
			{ name = "WheelStop", collide = true })
	end
	makeCar(dw, -12, -31, 0, Color3.fromRGB(96, 140, 190), "ShopLotCar")
	planter(-9.5, -41.5, 0)
	planter(9.5, -41.5, 0)
	v9Crate(dw, -18.5, 1.4, -41, 3.2, 10)
	v9Barrel(dw, 18.5, -41.5, Color3.fromRGB(52, 110, 170))
	hoseReel(16.5, -38.5, -18)
	for i = 0, 3 do
		P(dw, Vector3.new(2.6, 0.3, 0.3), CFrame.new(-16, 1.3, -36 + i * 1.8)
			* CFrame.Angles(0, 0, math.rad(90)), C.metal, Enum.Material.Metal,
			{ name = "BikeRack", shape = Enum.PartType.Cylinder, collide = true })
	end
	box(dw, 6, 0.3, -24.8, 3.2, 0.12, 1.6, C.black, Enum.Material.Metal, 0,
		{ name = "LotDrain", query = false })
	for k = 0, 4 do
		box(dw, 4.9 + k * 0.55, 0.38, -24.8, 0.28, 0.06, 1.3, C.metal, Enum.Material.Metal, 0,
			{ name = "DrainBar", query = false })
	end

	-- HORIZON skyline outside hedge (baseplate top y=-5) + tree clusters
	local function skyline(x, z, w, h, d, wallC, roofC, faceYaw)
		local b = model(dw, "NeighborBuilding")
		local base = CFrame.new(x, -5, z) * CFrame.Angles(0, math.rad(faceYaw), 0)
		LP(b, base, 0, h / 2, 0, w, h, d, wallC, Enum.Material.Brick, 0, 0, 0,
			{ name = "NeighborWalls", shadow = true })
		LP(b, base, 0, h + 1.1, 0, w + 2.5, 2.2, d + 2.5, roofC, Enum.Material.Slate, 0, 0, 0,
			{ name = "NeighborRoof", shadow = true })
		LP(b, base, 0, h + 3.4, 0, w * 0.4, 2.6, d * 0.4, wallC, Enum.Material.Brick, 0, 0, 0,
			{ name = "NeighborPenthouse", query = false })
		local rows = math.max(2, math.floor(h / 11))
		for ry = 1, rows do
			for seg = -1, 1 do
				local lit = (seg * 7 + ry * 13 + math.floor(math.abs(x))) % 4 == 0
				LP(b, base, seg * w * 0.3, ry * (h / (rows + 1)), d / 2 + 0.18,
					w * 0.24, 5.2, 0.3, lit and Color3.fromRGB(246, 220, 160) or C.glass,
					Enum.Material.Glass, 0, 0, 0, { name = "NeighborWindow", query = false, refl = 0.3 })
			end
		end
		LP(b, base, 0, 0.4, d / 2 + 7, w + 14, 0.8, 14, C.grassDark, Enum.Material.Grass, 0, 0, 0,
			{ name = "NeighborApron", query = false })
	end
	skyline(-190, -305, 74, 46, 40, Color3.fromRGB(196, 176, 152), Color3.fromRGB(84, 78, 72), 0)
	skyline(-60, -320, 60, 62, 42, Color3.fromRGB(172, 186, 202), Color3.fromRGB(70, 74, 84), 0)
	skyline(80, -308, 82, 38, 40, Color3.fromRGB(206, 190, 170), Color3.fromRGB(96, 70, 58), 0)
	skyline(205, -318, 64, 54, 42, Color3.fromRGB(188, 202, 190), Color3.fromRGB(74, 84, 78), 0)
	skyline(-150, 312, 78, 42, 40, Color3.fromRGB(202, 184, 164), Color3.fromRGB(88, 76, 66), 180)
	skyline(30, 322, 66, 58, 42, Color3.fromRGB(178, 190, 208), Color3.fromRGB(72, 78, 88), 180)
	skyline(185, 310, 72, 36, 40, Color3.fromRGB(210, 196, 176), Color3.fromRGB(100, 80, 62), 180)
	skyline(-322, -90, 70, 48, 40, Color3.fromRGB(192, 180, 162), Color3.fromRGB(80, 74, 68), 90)
	skyline(-318, 110, 62, 34, 40, Color3.fromRGB(184, 198, 206), Color3.fromRGB(76, 82, 90), 90)
	skyline(322, -110, 72, 52, 40, Color3.fromRGB(200, 188, 168), Color3.fromRGB(86, 72, 60), -90)
	for _, t in ipairs({ { -238, -178 }, { 238, -178 }, { -238, 178 }, { 238, 178 },
		{ -120, -196 }, { 120, -196 }, { -120, 196 }, { 120, 196 } }) do
		makeTree(dw, t[1], t[2], rng:NextNumber(1.25, 1.6), rng:NextNumber() < 0.4)
	end
	return dw
end


-- DEEP3 (2026-12-31 work-mode): spawn read + horizon. Render critique:
-- foreground practice bins dominated, centre shop read dark/flat, north
-- horizon thin. Adds chevron guide diamonds spawn->board, nozzle-rainbow
-- totem, two washer units flanking the path (off-lane), shop-front
-- scalloped awning + poster stripes, water tower + north house row.
-- Visual only: query=false decor, collide only on off-lane masses.
function CONFIG.buildDeep3(hub)
	local m = model(hub, "Deep3")
	local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
		Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
		Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
	for i = 0, 7 do -- chevrons spawn (0,58) -> board (17,52)
		local t = i / 7
		box(m, 1 + 15 * t, 0.52, 57 - 4.4 * t, 2.9, 0.1, 2.9,
			i % 2 == 0 and Color3.fromRGB(255,196,40) or Color3.fromRGB(0,190,180),
			Enum.Material.SmoothPlastic, 45, { name = "Deep3Chevron", query = false, refl = 0.2 })
	end
	CONFIG.v9WasherUnit(m, CFrame.new(-11, 0.1, 36) * CFrame.Angles(0, math.rad(35), 0), cols[5])
	CONFIG.v9WasherUnit(m, CFrame.new(31, 0.1, 64) * CFrame.Angles(0, math.rad(-140), 0), cols[1])
	-- nozzle rainbow totem west of spawn path
	box(m, -17, 5.5, 54, 0.7, 11, 0.7, C.woodDark, Enum.Material.Wood, 0,
		{ name = "Deep3TotemPost", collide = true, shadow = true })
	for i, c in ipairs(cols) do
		P(m, Vector3.new(1.7, 2.6, 1.7), CFrame.new(-17, 1.6 + i * 1.55, 54),
			c, Enum.Material.SmoothPlastic, { name = "Deep3NozzleCone", mesh = "cone", query = false, refl = 0.25 })
	end
	sign(m, -17, 12.6, 54, 11, 2.2, 180, "NOZZLE RAINBOW", "every tip in the shop", Color3.fromRGB(90,50,160), C.white)
	-- shop front (0,-43): scalloped awning + poster stripes on glass
	for i = 0, 11 do
		local c = i % 2 == 0 and Color3.fromRGB(0,180,200) or C.white
		box(m, -18.7 + i * 3.4, 13.4, -41.6, 3.4, 0.25, 3.6, c,
			Enum.Material.Fabric, 0, { name = "Deep3ShopAwning", query = false })
		P(m, Vector3.new(1.7, 1.7, 1.7), CFrame.new(-18.7 + i * 3.4, 13.0, -39.9),
			c, Enum.Material.Fabric, { name = "Deep3ShopScallop", shape = Enum.PartType.Ball, query = false })
	end
	for i, c in ipairs(cols) do
		box(m, -15 + (i - 1) * 6, 5.2, -42.6, 4.2, 6.4, 0.15, c,
			Enum.Material.SmoothPlastic, 0, { name = "Deep3Poster", query = false, transp = 0.15 })
		box(m, -15 + (i - 1) * 6, 7.6, -42.5, 4.2, 1.1, 0.16, C.white,
			Enum.Material.SmoothPlastic, 0, { name = "Deep3PosterBand", query = false })
	end
	-- LOOP2: wand pedestals (z=47) read as grey bins in spawn render:
	-- rainbow cap + front stripe per pedestal so they read as a display
	for i, px in ipairs({ -13, -8.4, -3.8, 0.8 }) do
		box(m, px, 2.55, 47, 2.85, 0.35, 2.85, cols[i], Enum.Material.SmoothPlastic, 0,
			{ name = "Deep3PedestalCap", query = false, refl = 0.25 })
		box(m, px, 1.5, 48.36, 2.2, 0.8, 0.12, cols[i], Enum.Material.SmoothPlastic, 0,
			{ name = "Deep3PedestalStripe", query = false })
		P(m, Vector3.new(0.95, 1.3, 0.95), CFrame.new(px, 7.15, 47), cols[i],
			Enum.Material.SmoothPlastic, { name = "Deep3WandTip", mesh = "cone", query = false, refl = 0.3 })
	end
	-- water tower NW horizon
	for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
		box(m, -195 + sx * 7, 16, -185 + sz * 7, 1.2, 32, 1.2, C.woodDark,
			Enum.Material.Wood, 0, { name = "Deep3TowerLeg", shadow = true })
	end end
	P(m, Vector3.new(17, 19, 19), CFrame.new(-195, 40, -185) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(40,150,210), Enum.Material.Metal,
		{ name = "Deep3TowerTank", shape = Enum.PartType.Cylinder, shadow = true, refl = 0.2 })
	P(m, Vector3.new(13, 13, 13), CFrame.new(-195, 52, -185),
		Color3.fromRGB(226,80,50), Enum.Material.Slate, { name = "Deep3TowerRoof", mesh = "cone", shadow = true })
	sign(m, -195, 40, -174.5, 17, 3.4, 180, "PRESSURE PRO", nil, Color3.fromRGB(20,60,110), C.white)
	-- north horizon house row (roofs/windows/doors, not slabs)
	for i, hx in ipairs({ 70, 118, 166 }) do
		local wall = ({ Color3.fromRGB(250,220,170), Color3.fromRGB(190,230,205), Color3.fromRGB(245,205,215) })[i]
		box(m, hx, 7, -192, 34, 14, 26, wall, Enum.Material.WoodPlanks, 0,
			{ name = "Deep3House", collide = true, shadow = true, tex = "siding", texFaces = "Back,Front" })
		for _, s in ipairs({ -1, 1 }) do
			local r = box(m, hx, 16.5, -192 + s * 6.5, 37, 0.7, 16, cols[i + 2],
				Enum.Material.Slate, 0, { name = "Deep3HouseRoof", shadow = true, tex = "shingle", texFaces = "Top" })
			r.CFrame = CFrame.new(hx, 16.5, -192 + s * 6.5) * CFrame.Angles(math.rad(s * 28), 0, 0)
		end
		for w = -1, 1 do
			box(m, hx + w * 10, 8.5, -178.7, 5, 6, 0.3, Color3.fromRGB(170,220,245),
				Enum.Material.Glass, 0, { name = "Deep3HouseWindow", query = false, refl = 0.4 })
			box(m, hx + w * 10, 12, -178.6, 5.6, 0.7, 0.35, C.white,
				Enum.Material.Wood, 0, { name = "Deep3WindowTrim", query = false })
		end
		box(m, hx, 4.5, -178.7, 5.5, 9, 0.4, cols[i], Enum.Material.Wood, 0,
			{ name = "Deep3HouseDoor", query = false })
		makeTree(m, hx - 22, -178, 1.15, false)
	end
end


-- DEEP5 detail loop: spawn read. Render critique (deep4 spawn):
-- foreground pedestals/planters dominate, board sits at frame edge,
-- no focal gateway, horizon balloons absent. Adds spawn medallion,
-- wash-arch gateway over the spawn->board path, foam bubbles,
-- rainbow balloons on the horizon. Visual only, off-lane collide.
function CONFIG.buildDeep5(hub)
  local m = model(hub, "Deep5")
  local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
    Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
    Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
  local teal = Color3.fromRGB(0,190,200)
  -- spawn medallion: concentric rings + droplet centre (flat, walk-over)
  for i, r in ipairs({ 6, 4.7, 3.4 }) do -- LOOP3 in-frame medallion
    P(m, Vector3.new(0.14, r * 2, r * 2),
      CFrame.new(6, 0.5 + i * 0.02, 54) * CFrame.Angles(0, 0, math.rad(90)),
      ({ teal, C.white, Color3.fromRGB(255,196,40) })[i],
      Enum.Material.SmoothPlastic,
      { name = "Deep5Medallion", shape = Enum.PartType.Cylinder, query = false, refl = 0.25 })
  end
  P(m, Vector3.new(2.2, 3.4, 2.2), CFrame.new(6, 0.62, 54),
    Color3.fromRGB(70,190,255), Enum.Material.SmoothPlastic,
    { name = "Deep5Droplet", mesh = "cone", query = false, refl = 0.35, transp = 0.15 })
  -- wash arch over spawn(0,58)->board(17,52) path, midpoint (8,55)
  local pillars = { { 15.2, 59.6 }, { 10.8, 47.4 } } -- LOOP3 narrower arch
  for pi, pp in ipairs(pillars) do
    box(m, pp[1], 0.6, pp[2], 3.4, 1.2, 3.4, C.concrete, Enum.Material.Concrete, 0,
      { name = "Deep5ArchBase", collide = true, shadow = true })
    box(m, pp[1], 6.4, pp[2], 1.7, 10.6, 1.7,
      pi == 1 and Color3.fromRGB(20,110,200) or teal, Enum.Material.Metal, 0,
      { name = "Deep5ArchPillar", collide = true, shadow = true, refl = 0.2 })
    for i, c in ipairs(cols) do -- rainbow nozzle stack on pillar face
      P(m, Vector3.new(0.95, 1.35, 0.95),
        CFrame.new(pp[1], 2.6 + i * 1.45, pp[2] + 1.15),
        c, Enum.Material.SmoothPlastic,
        { name = "Deep5ArchNozzle", mesh = "cone", query = false, refl = 0.3 })
    end
    P(m, Vector3.new(2.6, 2.6, 2.6), CFrame.new(pp[1], 12.6, pp[2]),
      Color3.fromRGB(255,196,40), Enum.Material.SmoothPlastic,
      { name = "Deep5ArchCap", shape = Enum.PartType.Ball, query = false, refl = 0.3 })
  end
  local a = Vector3.new(pillars[1][1], 11.9, pillars[1][2])
  local b = Vector3.new(pillars[2][1], 11.9, pillars[2][2])
  P(m, Vector3.new(1.1, 1.1, (b - a).Magnitude),
    CFrame.lookAt((a + b) / 2, b), Color3.fromRGB(20,60,130),
    Enum.Material.Metal, { name = "Deep5ArchBar", shadow = true, refl = 0.2 })
  for i = 0, 6 do -- foam bubbles hanging off the arch bar
    local t = i / 6
    local pos = a:Lerp(b, t)
    P(m, Vector3.new(1.1, 1.1, 1.1), -- LOOP2 foam smaller
      CFrame.new(pos.X, pos.Y - 1.15 - (i % 2) * 0.5, pos.Z),
      C.white, Enum.Material.SmoothPlastic,
      { name = "Deep5ArchFoam", shape = Enum.PartType.Ball, query = false, transp = 0.25, refl = 0.4 })
  end
  -- CrewA declutter: WASH CREW board removed (jobs/shop/upgrades
  -- are tabs). Arch keeps modeled droplet ornaments instead.
  for i = 0, 4 do
    P(m, Vector3.new(1.15, 1.7, 1.15),
      CFrame.new(9.2 + i * 1.9, 12.15 - math.abs(i - 2) * 0.28, 53.5),
      ({ Color3.fromRGB(0,190,200), Color3.fromRGB(255,196,40),
        Color3.fromRGB(226,52,44), Color3.fromRGB(64,180,90),
        Color3.fromRGB(150,90,220) })[i + 1],
      Enum.Material.Glass,
      { name = "CrewADroplet", mesh = "cone", query = false, transp = 0.22, refl = 0.45 })
  end
  -- foam bubble clusters at medallion edge
  for i = 1, 10 do
    local ang = i / 10 * math.pi * 2
    local r = 7.2 + (i % 3) * 0.8
    local s = 0.9 + (i % 4) * 0.35
    P(m, Vector3.new(s, s, s),
      CFrame.new(6 + math.cos(ang) * r, 0.6 + s / 2, 54 + math.sin(ang) * r),
      C.white, Enum.Material.SmoothPlastic,
      { name = "Deep5Foam", shape = Enum.PartType.Ball, query = false, transp = 0.3, refl = 0.4 })
  end
  -- rainbow balloons, NW + NE horizon (modeled: envelope stripes,
  -- basket, ropes) -- vibrant focal points, not slabs
  for bi, bp in ipairs({ { -130, 58, -150, 15 }, { 150, 70, -170, 11 } }) do
    local bx, by, bz, br = bp[1], bp[2], bp[3], bp[4]
    for i = 0, 5 do
      local ang = i / 6 * math.pi * 2
      P(m, Vector3.new(br * 1.15, br * 1.7, br * 0.62),
        CFrame.new(bx + math.cos(ang) * br * 0.42, by, bz + math.sin(ang) * br * 0.42)
          * CFrame.Angles(0, -ang, 0),
        cols[(i + bi) % 6 + 1], Enum.Material.Fabric,
        { name = "Deep5Balloon", shape = Enum.PartType.Ball, query = false })
    end
    box(m, bx, by - br * 1.25, bz, 4.6, 3.6, 4.6, C.woodDark, Enum.Material.Wood, 0,
      { name = "Deep5Basket", query = false, shadow = true })
    for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
      local top = Vector3.new(bx + sx * br * 0.5, by - br * 0.55, bz + sz * br * 0.5)
      local bot = Vector3.new(bx + sx * 2.1, by - br * 1.25 + 1.8, bz + sz * 2.1)
      P(m, Vector3.new(0.22, 0.22, (bot - top).Magnitude),
        CFrame.lookAt((top + bot) / 2, bot), C.woodDark, Enum.Material.Wood,
        { name = "Deep5BalloonRope", query = false })
    end end
  end
end


-- DEEP6 detail loop L1: spawn critique (deep5 render) = foreground
-- cluttered, board at frame edge, no readable demo of the verb.
-- Adds a modeled BEFORE/AFTER demo bay on the LEFT lane edge (never
-- in the walk lane), nozzle rack, hose reel, gauge, mist rainbow,
-- and flat lane dots spawn->board. Visual only; masses collide.
function CONFIG.buildDeep6(hub)
  local m = model(hub, "Deep6")
  local cols = { Color3.fromRGB(226,52,44), Color3.fromRGB(240,140,40),
    Color3.fromRGB(255,196,40), Color3.fromRGB(64,180,90),
    Color3.fromRGB(40,140,220), Color3.fromRGB(150,90,220) }
  local teal = Color3.fromRGB(0,190,200)
  -- demo wall at (-34,42), face toward spawn (south-east read)
  local wx, wz = -22, 34 -- LOOP3 -- LOOP2: in spawn FOV (was -34,42 off-frame)
  box(m, wx, 0.5, wz, 22, 1, 3, C.concrete, Enum.Material.Concrete, 0,
    { name = "Deep6DemoBase", collide = true, shadow = true, tex = "concrete" })
  box(m, wx - 5.5, 6.5, wz, 11, 11, 1.2, Color3.fromRGB(112,98,76),
    Enum.Material.Concrete, 0, { name = "Deep6DirtyWall", collide = true, shadow = true, tex = "stucco" })
  box(m, wx + 5.5, 6.5, wz, 11, 11, 1.2, Color3.fromRGB(228,224,212),
    Enum.Material.Concrete, 0, { name = "Deep6CleanWall", collide = true, shadow = true, tex = "stucco" })
  for i = 0, 7 do -- dirt streaks + algae/rust blotches, dirty half only
    box(m, wx - 10 + i * 1.35, 8.6 - (i % 3) * 1.7, wz + 0.68, 0.85,
      4.6 - (i % 3), 0.12, ({ Color3.fromRGB(70,54,36), Color3.fromRGB(74,104,58),
      Color3.fromRGB(138,78,42) })[i % 3 + 1], Enum.Material.Ground, 0,
      { name = "Deep6DirtStreak", query = false })
  end
  for i = 0, 5 do -- crisp clean line: foam edge diagonal at the split
    P(m, Vector3.new(1.15, 1.15, 1.15),
      CFrame.new(wx + 0.4 + i * 0.35, 2.2 + i * 1.75, wz + 0.95),
      C.white, Enum.Material.SmoothPlastic,
      { name = "Deep6FoamEdge", shape = Enum.PartType.Ball, query = false, transp = 0.18, refl = 0.4 })
  end
  for _, sx in ipairs({ -1, 1 }) do -- frame posts + scalloped awning
    box(m, wx + sx * 11.4, 7, wz, 0.9, 14, 0.9, Color3.fromRGB(20,110,200),
      Enum.Material.Metal, 0, { name = "Deep6DemoPost", collide = true, shadow = true, refl = 0.2 })
  end
  for i = 0, 9 do
    box(m, wx - 10 + i * 2.2, 13.1, wz + 1.1, 2.2, 0.35, 3.6,
      i % 2 == 0 and teal or C.white, Enum.Material.Fabric, 0,
      { name = "Deep6Awning", query = false })
    P(m, Vector3.new(1.05, 1.05, 1.05), CFrame.new(wx - 10 + i * 2.2, 12.75, wz + 2.75),
      i % 2 == 0 and teal or C.white, Enum.Material.Fabric,
      { name = "Deep6AwningScallop", shape = Enum.PartType.Ball, query = false })
  end
  -- CrewA declutter: BEFORE/AFTER board removed (verb is in
  -- HOW TO PLAY + objective). Droplet ornaments hang off the awning.
  for i = 0, 6 do
    P(m, Vector3.new(0.85, 1.35, 0.85),
      CFrame.new(wx - 8.4 + i * 2.8, 14.15, wz + 1.6),
      i % 2 == 0 and teal or Color3.fromRGB(255,196,40),
      Enum.Material.Glass,
      { name = "CrewADemoDrop", mesh = "cone", query = false, transp = 0.2, refl = 0.45 })
  end
  -- modeled wand on a stand spraying the split: handle, lance, grip,
  -- translucent fan cone to the foam edge, impact foam + puddle
  local tip = Vector3.new(wx + 4.5, 6.2, wz + 9.5)
  local grip = Vector3.new(wx + 7.5, 3.4, wz + 14.5)
  P(m, Vector3.new(0.42, 0.42, (tip - grip).Magnitude),
    CFrame.lookAt((tip + grip) / 2, tip), Color3.fromRGB(52,54,58),
    Enum.Material.Metal, { name = "Deep6WandLance", query = false, refl = 0.3 })
  P(m, Vector3.new(0.85, 0.85, 2.6), CFrame.lookAt(grip, tip),
    Color3.fromRGB(226,52,44), Enum.Material.SmoothPlastic,
    { name = "Deep6WandGrip", query = false, refl = 0.25 })
  P(m, Vector3.new(1.1, 1.1, 1.6), CFrame.lookAt(tip, Vector3.new(wx, 6.5, wz)),
    Color3.fromRGB(255,196,40), Enum.Material.Metal,
    { name = "Deep6WandNozzle", mesh = "cone", query = false, refl = 0.35 })
  local hitP = Vector3.new(wx + 1.2, 6.6, wz + 0.9)
  P(m, Vector3.new(3.4, 3.4, (hitP - tip).Magnitude),
    CFrame.lookAt((tip + hitP) / 2, hitP), Color3.fromRGB(150,220,255),
    Enum.Material.Glass, { name = "Deep6SprayCone", mesh = "cone", query = false, transp = 0.55 })
  for i = 1, 9 do
    local ang = i / 9 * math.pi * 2
    P(m, Vector3.new(0.8, 0.8, 0.8),
      CFrame.new(hitP.X + math.cos(ang) * 1.5, hitP.Y + math.sin(ang) * 1.5, wz + 1.15),
      C.white, Enum.Material.SmoothPlastic,
      { name = "Deep6ImpactFoam", shape = Enum.PartType.Ball, query = false, transp = 0.25, refl = 0.4 })
  end
  P(m, Vector3.new(0.16, 13, 7), CFrame.new(wx + 3, 0.32, wz + 7) * CFrame.Angles(0, 0, math.rad(90)),
    Color3.fromRGB(90,180,235), Enum.Material.Glass,
    { name = "Deep6Puddle", shape = Enum.PartType.Cylinder, query = false, transp = 0.35, refl = 0.5 })
  box(m, grip.X, 1.6, grip.Z, 0.7, 3.2, 0.7, C.woodDark, Enum.Material.Wood, 0,
    { name = "Deep6WandStand", collide = true })
  -- hose reel: twin discs + coiled hose rings + crank
  local hx, hz = wx + 15.5, wz + 10
  for _, dx in ipairs({ -1.1, 1.1 }) do
    P(m, Vector3.new(0.5, 5.4, 5.4), CFrame.new(hx + dx, 3.1, hz) * CFrame.Angles(0, 0, math.rad(90)),
      Color3.fromRGB(20,110,200), Enum.Material.Metal,
      { name = "Deep6ReelDisc", shape = Enum.PartType.Cylinder, collide = true, shadow = true, refl = 0.25 })
  end
  for i = 0, 3 do
    P(m, Vector3.new(1.7, 4.5 - i * 0.35, 4.5 - i * 0.35),
      CFrame.new(hx, 3.1, hz) * CFrame.Angles(0, 0, math.rad(90)),
      Color3.fromRGB(36,38,44), Enum.Material.Rubber,
      { name = "Deep6HoseCoil", shape = Enum.PartType.Cylinder, query = false })
  end
  box(m, hx, 0.7, hz, 4.4, 1.4, 3.4, C.woodDark, Enum.Material.Wood, 0,
    { name = "Deep6ReelBase", collide = true })
  -- pressure gauge totem: post, dial, needle, colored zones
  local gx, gz = wx - 15, wz + 9
  box(m, gx, 3.4, gz, 0.8, 6.8, 0.8, Color3.fromRGB(52,54,58), Enum.Material.Metal, 0,
    { name = "Deep6GaugePost", collide = true })
  P(m, Vector3.new(0.7, 4.6, 4.6), CFrame.new(gx, 8.6, gz) * CFrame.Angles(0, 0, math.rad(90)),
    C.white, Enum.Material.SmoothPlastic,
    { name = "Deep6GaugeDial", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
  for i, c in ipairs(cols) do
    local ang = math.rad(210 - i * 36)
    P(m, Vector3.new(0.8, 0.85, 0.85),
      CFrame.new(gx + math.cos(ang) * 1.75, 8.6 + math.sin(ang) * 1.75, gz + 0.42),
      c, Enum.Material.SmoothPlastic,
      { name = "Deep6GaugeZone", shape = Enum.PartType.Ball, query = false })
  end
  box(m, gx + 0.75, 9.35, gz + 0.45, 0.22, 2.1, 0.14, Color3.fromRGB(226,52,44),
    Enum.Material.SmoothPlastic, -38, { name = "Deep6GaugeNeedle", query = false })
  -- CrewA declutter: PSI board removed (pressure tiers live in
  -- the SHOP tab); the modeled gauge dial already reads in-world.
  -- nozzle rack: 4 modeled nozzles (fan/jet/turbo/surface) + label bars
  local rx, rz = -13, 50 -- LOOP2: was behind camera
  box(m, rx, 2.2, rz, 11, 0.6, 2.2, C.woodDark, Enum.Material.Wood, 18,
    { name = "Deep6RackShelf", collide = true, shadow = true })
  for _, dx in ipairs({ -4.8, 4.8 }) do
    box(m, rx + dx, 1.1, rz, 0.6, 2.2, 1.8, C.woodDark, Enum.Material.Wood, 18,
      { name = "Deep6RackLeg", collide = true })
  end
  local nozzleCols = { Color3.fromRGB(120,200,240), Color3.fromRGB(240,160,60),
    Color3.fromRGB(220,60,60), Color3.fromRGB(90,200,120) }
  for i, c in ipairs(nozzleCols) do
    local nx = rx - 4.05 + (i - 1) * 2.7
    P(m, Vector3.new(1.5, 2.3, 1.5), CFrame.new(nx, 3.8, rz),
      c, Enum.Material.Metal, { name = "Deep6RackNozzle", mesh = "cone", query = false, refl = 0.35 })
    P(m, Vector3.new(0.55, 1.15, 1.15), CFrame.new(nx, 2.75, rz) * CFrame.Angles(0, 0, math.rad(90)),
      Color3.fromRGB(52,54,58), Enum.Material.Metal,
      { name = "Deep6RackCollar", shape = Enum.PartType.Cylinder, query = false })
    box(m, nx, 1.55, rz + 1.25, 2.1, 0.75, 0.14, c, Enum.Material.SmoothPlastic, 18,
      { name = "Deep6RackLabel", query = false })
  end
  -- CrewA declutter: NOZZLES board removed (1-4 keys are in
  -- HOW TO PLAY); the modeled rack + color label bars stay.
  -- mist rainbow over the demo bay (arc segments, translucent)
  for band, c in ipairs(cols) do
    local r = 17 - band * 1.15
    for i = 0, 10 do
      local ang = math.rad(18 + i * 14.4)
      P(m, Vector3.new(2.6, 1.05, 1.05),
        CFrame.new(wx + math.cos(ang) * r, 3 + math.sin(ang) * r * 0.72, wz - 4)
          * CFrame.Angles(0, 0, ang + math.pi / 2),
        c, Enum.Material.Glass,
        { name = "Deep6Rainbow", shape = Enum.PartType.Ball, query = false, transp = 0.42 })
    end
  end
  -- flat lane dots spawn(0,58) -> board(17,52), south edge of lane
  for i = 0, 7 do
    local t = i / 7
    P(m, Vector3.new(0.14, 1.7, 1.7),
      CFrame.new(1.5 + 15 * t, 0.42, 61.5 - 5.5 * t) * CFrame.Angles(0, 0, math.rad(90)),
      i % 2 == 0 and teal or Color3.fromRGB(255,196,40), Enum.Material.SmoothPlastic,
      { name = "Deep6LaneDot", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
  end
  -- flower beds flanking the demo bay
  for _, fx in ipairs({ wx - 16, wx + 17 }) do
    box(m, fx, 0.65, wz + 3, 9, 1.3, 3.2, Color3.fromRGB(120,82,54), Enum.Material.Wood, 0,
      { name = "Deep6FlowerBed", collide = true })
    for i = 0, 9 do
      local px = fx - 3.8 + (i % 5) * 1.9
      local pz = wz + 2.3 + math.floor(i / 5) * 1.5
      P(m, Vector3.new(0.95, 0.95, 0.95), CFrame.new(px, 1.75, pz),
        Color3.fromRGB(64,150,80), Enum.Material.Grass,
        { name = "Deep6Shrub", shape = Enum.PartType.Ball, query = false })
      P(m, Vector3.new(0.55, 0.55, 0.55), CFrame.new(px + 0.3, 2.25, pz + 0.25),
        cols[i % 6 + 1], Enum.Material.SmoothPlastic,
        { name = "Deep6Flower", shape = Enum.PartType.Ball, query = false, refl = 0.2 })
    end
  end
end

-- DEEP7 detail: right foreground was empty vs demo bay left.
-- FOAM LAB hero: cannon on tripod, bubble columns, refill tank,
-- foam mound + drip tray. Off walk lane (x>=24), masses collide.
function CONFIG.buildDeep7(hub)
  local m = model(hub, "Deep7")
  local cx, cz = 34, 44 -- LOOP3 clear of lane/board
  local pink = Color3.fromRGB(240,90,170)
  local teal = Color3.fromRGB(0,190,200)
  box(m, cx, 0.5, cz, 20, 1, 14, C.concrete, Enum.Material.Concrete, 0,
    { name = "Deep7FoamBase", collide = true, shadow = true, tex = "concrete" })
  for i = 0, 7 do -- checker drip-tray inlay
    box(m, cx - 8.75 + i * 2.5, 1.08, cz + 5.2, 2.3, 0.16, 2.3,
      i % 2 == 0 and pink or C.white, Enum.Material.SmoothPlastic, 0,
      { name = "Deep7TrayCheck", query = false, refl = 0.3 })
  end
  -- foam cannon: barrel, cone muzzle, tank, handles, tripod
  P(m, Vector3.new(7.5, 2.6, 2.6), CFrame.new(cx - 2, 7.2, cz) * CFrame.Angles(0, 0, math.rad(90)),
    pink, Enum.Material.Metal, { name = "Deep7CannonBarrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true, refl = 0.35 })
  P(m, Vector3.new(3.2, 3.6, 3.6), CFrame.new(cx - 7.2, 7.2, cz) * CFrame.Angles(0, math.rad(90), 0),
    Color3.fromRGB(255,196,40), Enum.Material.Metal, { name = "Deep7CannonMuzzle", mesh = "cone", query = false, refl = 0.4 })
  P(m, Vector3.new(4.6, 4.6, 4.6), CFrame.new(cx + 3.4, 7.4, cz),
    teal, Enum.Material.Metal, { name = "Deep7FoamTank", shape = Enum.PartType.Ball, collide = true, shadow = true, refl = 0.3 })
  box(m, cx + 3.4, 10.1, cz, 1.2, 1.1, 1.2, Color3.fromRGB(52,54,58), Enum.Material.Metal, 0,
    { name = "Deep7TankCap", query = false })
  for _, a in ipairs({ -0.7, 0, 0.7 }) do
    box(m, cx - 1 + a * 4, 3.2, cz + a * 3.4, 0.65, 6.4, 0.65, Color3.fromRGB(52,54,58),
      Enum.Material.Metal, a * 18, { name = "Deep7TripodLeg", collide = true })
  end
  -- foam stream + mound where it lands (left, toward lane edge)
  for i = 0, 11 do
    local t = i / 11
    P(m, Vector3.new(1.1 + t * 1.6, 1.1 + t * 1.6, 1.1 + t * 1.6),
      CFrame.new(cx - 9 - t * 5, 7.2 - t * t * 5.4, cz),
      C.white, Enum.Material.SmoothPlastic,
      { name = "Deep7FoamStream", shape = Enum.PartType.Ball, query = false, transp = 0.15, refl = 0.45 })
  end
  for i = 1, 14 do
    local ang = i * 2.4
    P(m, Vector3.new(2.2, 1.7, 2.2),
      CFrame.new(cx - 14.5 + math.cos(ang) * (i % 4), 1.7 + (i % 3) * 0.7, cz + math.sin(ang) * (i % 4)),
      i % 3 == 0 and Color3.fromRGB(255,214,236) or C.white, Enum.Material.SmoothPlastic,
      { name = "Deep7FoamMound", shape = Enum.PartType.Ball, query = false, refl = 0.4 })
  end
  -- bubble columns flanking (glass tube + bubbles + cap)
  for _, bx in ipairs({ cx - 8.5, cx + 8.5 }) do
    P(m, Vector3.new(9.5, 2.7, 2.7), CFrame.new(bx, 5.8, cz - 5) * CFrame.Angles(0, 0, math.rad(90)),
      Color3.fromRGB(170,225,255), Enum.Material.Glass,
      { name = "Deep7BubbleTube", shape = Enum.PartType.Cylinder, collide = true, transp = 0.45 })
    for i = 0, 8 do
      P(m, Vector3.new(1.15, 1.15, 1.15),
        CFrame.new(bx + ((i % 3) - 1) * 0.55, 2 + i * 0.95, cz - 5 + ((i % 2) - 0.5) * 0.7),
        ({ pink, teal, Color3.fromRGB(255,196,40) })[i % 3 + 1], Enum.Material.SmoothPlastic,
        { name = "Deep7Bubble", shape = Enum.PartType.Ball, query = false, transp = 0.2, refl = 0.5 })
    end
    box(m, bx, 10.9, cz - 5, 3.4, 0.7, 3.4, pink, Enum.Material.Metal, 0,
      { name = "Deep7BubbleCap", query = false, refl = 0.3 })
  end
  sign(m, cx, 13.4, cz - 4.2, 18, 2.8, 180, "FOAM LAB",
    "coat it pink - rinse for 2x", pink, C.white)
  for _, sx in ipairs({ -8.5, 8.5 }) do
    box(m, cx + sx, 6, cz - 4.6, 0.7, 12, 0.7, Color3.fromRGB(52,54,58),
      Enum.Material.Metal, 0, { name = "Deep7SignPost", collide = true })
  end
end

-- HUB FACADE WAVE (Bobby 2026-12-31: buildings look like 2000s
-- Roblox next to the UI). Detailed-LOOKING, not part spam: ~400
-- small parts total across 11 hub buildings, nearly all query=false
-- (client LOD fades them at distance), no new lights, no collision
-- changes. What sells a facade at gameplay distance is articulation:
-- pilasters breaking up flat walls, a stone base course, dentils
-- under the cornice, scalloped awning valances, window planters,
-- blade signs sticking out perpendicular (readable down the street),
-- parapet caps + rooftop HVAC/vents so roofs aren't blank slabs,
-- and gutters/downspouts. Materials vary per element (marble trim,
-- brick base, metal gutters, fabric valance, wood planters).
function CONFIG.buildHubFacadeWave(hub)
	local dw = model(hub, "HubFacadeWave")
	local stone = Color3.fromRGB(232, 226, 212)
	local stoneDark = Color3.fromRGB(196, 188, 170)
	-- one storefront front: cx,cz centre, face = +1 front toward +Z,
	-- w/h wall size, frontOff = front wall offset from centre
	local function dressFront(cx, cz, face, w, h, frontOff, accent, bladeText)
		local fz = cz + face * frontOff
		-- stone base course along the front
		box(dw, cx, 0.8, fz + face * 0.32, w + 0.4, 1.6, 0.65, stoneDark, Enum.Material.Marble, 0,
			{ name = "FacadeBase", query = false })
		-- pilasters: corners + bays, with capitals
		for _, px in ipairs({ -w / 2 + 0.7, -w / 6, w / 6, w / 2 - 0.7 }) do
			box(dw, cx + px, h / 2, fz + face * 0.3, 1.1, h - 0.6, 0.6, stone, Enum.Material.Marble, 0,
				{ name = "FacadePilaster", query = false })
			box(dw, cx + px, h - 0.9, fz + face * 0.38, 1.7, 0.7, 0.8, stoneDark, Enum.Material.Marble, 0,
				{ name = "FacadeCapital", query = false })
		end
		-- dentil row under the cornice
		local n = math.floor(w / 5)
		for i = 0, n - 1 do
			box(dw, cx - w / 2 + 2.5 + i * 5, h - 1.55, fz + face * 1.02, 1.5, 0.65, 0.5,
				stone, Enum.Material.Marble, 0, { name = "FacadeDentil", query = false })
		end
		-- gutter + corner downspouts
		box(dw, cx, h + 0.15, fz + face * 0.55, w + 0.6, 0.4, 0.55, C.metal, Enum.Material.Metal, 0,
			{ name = "FacadeGutter", query = false })
		for _, sx in ipairs({ -1, 1 }) do
			P(dw, Vector3.new(0.42, h, 0.42),
				CFrame.new(cx + sx * (w / 2 - 0.4), h / 2, fz + face * 0.62)
					* CFrame.Angles(0, 0, math.rad(90)),
				C.metal, Enum.Material.Metal,
				{ name = "FacadeDownspout", shape = Enum.PartType.Cylinder, query = false })
		end
		-- pw-fix4: blade signs OFF (duplicate of each building's own
		-- sign = overlapping billboards). Facade articulation stays.
		if false and bladeText then
			sign(dw, cx + w / 2 + 0.4, h - 3.2, fz + face * 2.2, 6, 2.0,
				90, bladeText, nil, accent, C.white)
			box(dw, cx + w / 2 + 0.4, h - 1.7, fz + face * 1.3, 0.3, 0.3, 2.8,
				C.black, Enum.Material.Metal, 0, { name = "BladeSignArm", query = false })
		end
	end
	local function roofDress(cx, cz, w, d, roofY, seed)
		-- parapet caps on back + sides (front already has cornice)
		box(dw, cx, roofY + 0.55, cz - d / 2 + 0.4, w, 0.7, 0.8, stone, Enum.Material.Marble, 0,
			{ name = "ParapetCapBack", query = false })
		for _, sx in ipairs({ -1, 1 }) do
			box(dw, cx + sx * (w / 2 - 0.4), roofY + 0.55, cz, 0.8, 0.7, d, stone, Enum.Material.Marble, 0,
				{ name = "ParapetCapSide", query = false })
		end
		-- rooftop HVAC box + vent stack (roofs stop being blank slabs)
		local hx = cx + ((seed % 3) - 1) * w * 0.22
		box(dw, hx, roofY + 1.5, cz - d * 0.18, 6.5, 3, 5, C.metal, Enum.Material.Metal, 0,
			{ name = "RoofHVAC", shadow = true })
		P(dw, Vector3.new(2.6, 0.35, 2.6), CFrame.new(hx, roofY + 3.15, cz - d * 0.18)
			* CFrame.Angles(0, 0, math.rad(90)), C.black, Enum.Material.Metal,
			{ name = "RoofHVACFan", shape = Enum.PartType.Cylinder, query = false })
		P(dw, Vector3.new(3.6, 1.1, 1.1), CFrame.new(cx - w * 0.3, roofY + 1.8, cz + d * 0.2)
			* CFrame.Angles(0, 0, math.rad(90)), C.metal, Enum.Material.Metal,
			{ name = "RoofVent", shape = Enum.PartType.Cylinder, query = false })
	end
	local function awningValance(cx, cz, face, w, y, accent)
		-- scalloped valance along the awning front edge
		local n = math.floor(w / 3.6)
		for i = 0, n - 1 do
			P(dw, Vector3.new(3.4, 1.5, 0.45),
				CFrame.new(cx - w / 2 + 1.8 + i * 3.6, y, cz),
				i % 2 == 0 and accent or C.white, Enum.Material.Fabric,
				{ name = "AwningScallop", shape = Enum.PartType.Ball, query = false })
		end
	end
	local function windowPlanters(cx, cz, face, ys)
		for i = -1, 1 do
			box(dw, cx + i * 6.8, ys, cz, 3.8, 0.9, 1.1, C.woodDark, Enum.Material.Wood, 0,
				{ name = "WindowPlanter", query = false })
			P(dw, Vector3.new(3.5, 1.0, 1.0), CFrame.new(cx + i * 6.8, ys + 0.7, cz),
				C.leaf, Enum.Material.Grass,
				{ name = "PlanterGreenery", shape = Enum.PartType.Ball, query = false })
		end
	end
	-- 8 deco storefronts (36x14 walls, front offset 13)
	local deco = {
		{ -86, -62, 1, "BAKERY", Color3.fromRGB(170, 90, 50) },
		{ 86, -62, 1, "HARDWARE", Color3.fromRGB(52, 92, 140) },
		{ -86, 62, -1, "FLORIST", Color3.fromRGB(190, 90, 130) },
		{ 86, 62, -1, "DINER", Color3.fromRGB(200, 60, 50) },
		{ -86, -168, 1, "CAFE", Color3.fromRGB(90, 60, 44) },
		{ 86, -168, 1, "BOOKS", Color3.fromRGB(52, 110, 74) },
		{ -86, 168, -1, "PHARMACY", Color3.fromRGB(40, 140, 160) },
		{ 86, 168, -1, "BARBER", Color3.fromRGB(60, 64, 78) },
	}
	for i, d in ipairs(deco) do
		dressFront(d[1], d[2], d[3], 36, 14, 13, d[5], d[4])
		awningValance(d[1], d[2] + d[3] * 17.7, d[3], 34, 8.35, d[5])
		windowPlanters(d[1], d[2] + d[3] * 13.7, d[3], 8.15)
		roofDress(d[1], d[2], 38, 28, 15.2, i)
	end
	-- Pressure Pro Shop (0,-58; front +Z at z=-43, walls 40x16)
	dressFront(0, -58, 1, 40, 16, 15, Color3.fromRGB(220, 70, 60), "SHOP")
	awningValance(0, -58 + 20.4, 1, 23, 10.55, Color3.fromRGB(220, 70, 60))
	roofDress(0, -58, 43, 33, 17.1, 2)
	-- Company Garage (205,-168; front +Z) + Showroom (-205,168; front -Z)
	dressFront(205, -168, 1, 56, 16, 10.5, V9.navy, "GARAGE")
	roofDress(205, -168, 60, 33, 17.2, 3)
	dressFront(-205, 168, -1, 52, 16, 12.5, V9.teal, "SHOWROOM")
	roofDress(-205, 168, 56, 32, 16.7, 1)
end


-- SPAWN DENSITY (Bobby Play 2027-01-01: striped flat grass sparse
-- near spawn, shop tiny/distant). Paved market aprons over the mow
-- stripes either side of the centre path, a supported gateway arch
-- naming the shop, a tall grounded SHOP pylon at the shop forecourt
-- so the destination reads from spawn, crate/barrel/hose-reel/
-- planter clusters along the path, a grounded wash-bay canopy east
-- of the path, and ground aprons outside the hedge so the skyline
-- buildings sit on visible ground (no floating roofs). Walk lanes
-- kept clear: centre path |x|<6, entry diagonal, board approach.
-- 241 parts (hub 9,325 -> 9,566 in harness census).
function CONFIG.buildSpawnDensity(hub)
	local m = model(hub, "SpawnDensity")
	local teal = Color3.fromRGB(0, 168, 168)
	local orange = Color3.fromRGB(255, 122, 26)
	local navy = Color3.fromRGB(20, 60, 110)
	-- pw-fix4: gateway arch + PRESSURE PRO SHOP sign, SHOP pylon and
	-- path-side crate/barrel/reel clusters REMOVED (overlapping
	-- billboards + mini props in the spawn view). Aprons above stay
	-- as open paved plaza/parking pads either side of the path.
	-- wash-bay canopy east of the path (4 posts, beams, striped roof
	-- resting ON the beams, demo back wall, drain, washer unit)
	local bx, bz = 42, 38 -- hub-compact: wash bay close to spawn/board
	-- CrewB dimensional pass: posts get stone plinths, collars, caps
	-- and knee braces; roof gets thick beams, purlins, fascia boards
	-- and a raised monitor so it stops reading as a flat sheet
	for _, dx in ipairs({ -8, 8 }) do for _, dz in ipairs({ -6, 6 }) do
		box(m, bx + dx, 5.5, bz + dz, 1.15, 11, 1.15, teal, Enum.Material.Metal, 0,
			{ name = "WashBayPost", collide = true, shadow = true, tex = "metal" })
		box(m, bx + dx, 0.65, bz + dz, 3.1, 1.3, 3.1, Color3.fromRGB(196, 188, 172), Enum.Material.Concrete, 0,
			{ name = "WashBayFoot", collide = true, shadow = true, tex = "concrete" })
		box(m, bx + dx, 1.55, bz + dz, 2.2, 0.55, 2.2, navy, Enum.Material.Metal, 0,
			{ name = "WashBayPostBase", collide = true, shadow = true })
		box(m, bx + dx, 10.55, bz + dz, 2.0, 0.85, 2.0, navy, Enum.Material.Metal, 0,
			{ name = "WashBayPostCap", shadow = true })
		for _, cy in ipairs({ 3.4, 7.6 }) do
			box(m, bx + dx, cy, bz + dz, 1.45, 0.55, 1.45, orange, Enum.Material.Metal, 0,
				{ name = "WashBayPostCollar", shadow = true })
		end
		-- knee brace post -> front/back beam (in the X-Y plane)
		P(m, Vector3.new(4.6, 0.55, 0.55),
			CFrame.new(bx + dx - (dx > 0 and 1.55 or -1.55), 9.55, bz + dz)
				* CFrame.Angles(0, 0, math.rad(dx > 0 and 42 or -42)),
			navy, Enum.Material.Metal, { name = "WashBayBrace", shadow = true })
	end end
	for _, dz in ipairs({ -6, 6 }) do
		box(m, bx, 11.15, bz + dz, 19, 1.35, 1.45, navy, Enum.Material.Metal, 0,
			{ name = "WashBayBeam", shadow = true, tex = "metal" })
	end
	for _, dx in ipairs({ -8, 8 }) do
		box(m, bx + dx, 11.15, bz, 1.35, 1.2, 13.5, navy, Enum.Material.Metal, 0,
			{ name = "WashBaySideBeam", shadow = true })
	end
	for _, pz in ipairs({ -4, 0, 4 }) do
		box(m, bx, 11.72, bz + pz, 18.5, 0.5, 0.75, C.woodDark, Enum.Material.Wood, 0,
			{ name = "WashBayPurlin", shadow = true })
	end
	for i = 0, 7 do
		box(m, bx - 9.45 + i * 2.7, 12.25, bz, 2.7, 0.6, 16.5,
			i % 2 == 0 and orange or Color3.fromRGB(255, 248, 236),
			Enum.Material.Fabric, 0, { name = "WashBayRoof", shadow = true })
	end
	-- fascia boards with thickness on all four roof edges
	box(m, bx, 12.0, bz + 8.35, 21.6, 1.6, 0.55, teal, Enum.Material.Metal, 0,
		{ name = "WashBayFasciaFront", shadow = true })
	box(m, bx, 12.0, bz - 8.35, 21.6, 1.6, 0.55, teal, Enum.Material.Metal, 0,
		{ name = "WashBayFasciaBack", shadow = true })
	for _, dx in ipairs({ -10.55, 10.55 }) do
		box(m, bx + dx, 12.0, bz, 0.55, 1.6, 17.2, teal, Enum.Material.Metal, 0,
			{ name = "WashBayFasciaSide", shadow = true })
	end
	box(m, bx, 11.15, bz + 8.45, 21.6, 0.45, 0.4, orange, Enum.Material.Metal, 0,
		{ name = "WashBayFasciaStripe", shadow = true })
	-- warm under-canopy light strips (reference wash bay glow)
	for _, lz in ipairs({ -4, 0, 4 }) do
		box(m, bx, 10.72, bz + lz, 17.5, 0.2, 0.55,
			Color3.fromRGB(255, 214, 150), Enum.Material.Neon, 0,
			{ name = "WashBayLightStrip", query = false })
	end
	-- raised centre monitor: short posts + mini striped cap
	for _, dx in ipairs({ -4.5, 4.5 }) do for _, dz in ipairs({ -3, 3 }) do
		box(m, bx + dx, 13.15, bz + dz, 0.6, 1.6, 0.6, navy, Enum.Material.Metal, 0,
			{ name = "WashBayMonitorPost", shadow = true })
	end end
	for i = 0, 3 do
		box(m, bx - 4.05 + i * 2.7, 14.2, bz, 2.7, 0.55, 8.6,
			i % 2 == 0 and Color3.fromRGB(255, 248, 236) or orange,
			Enum.Material.Fabric, 0, { name = "WashBayMonitorRoof", shadow = true })
	end
	box(m, bx, 13.85, bz + 4.4, 11.2, 0.95, 0.45, navy, Enum.Material.Metal, 0,
		{ name = "WashBayMonitorFascia", shadow = true })
	sign(m, bx, 9.6, bz + 7.2, 14, 2.6, 180, "WASH BAY",
		"TRY IT: spray the dirty half - free", navy, C.white)
	for _, dx in ipairs({ -5, 5 }) do -- sign hangers up to the beam
		box(m, bx + dx, 11.0, bz + 6.6, 0.28, 1.6, 0.28, C.black, Enum.Material.Metal, 0,
			{ name = "WashBaySignHanger", query = false })
	end
	box(m, bx, 4.2, bz - 6.4, 16, 8.4, 0.5, Color3.fromRGB(196, 188, 172),
		Enum.Material.Concrete, 0, { name = "WashBayBackWall", collide = true, shadow = true, tex = "concrete", texFaces = "Back" })
	box(m, bx - 4, 4.2, bz - 6.05, 8, 7.6, 0.18, Color3.fromRGB(238, 240, 242),
		Enum.Material.Concrete, 0, { name = "WashBayDirtHalf", query = false, tex = "concrete", texFaces = "Back" })
	-- CODE+PLAYABILITY round2: player-cleanable demo dirt over the
	-- clean backing. NOT blocky cells: 192 fine overlapping discs
	-- (0.5 pitch, jittered, varied shade/alpha/diameter) that fade
	-- AND shrink as hp falls, so a sweep leaves a crisp line with a
	-- feathered edge -- same read as the job dirt masks. Free, no
	-- pay. Goal 110 discs (~57% of wall): sim 4.3s spray sweeping
	-- rows, 6.4s slow, holding one point caps at 32 and can never
	-- finish -- the demo teaches SWEEP, not point-and-hold.
	-- First disc clears ~0.3s after aim (centre falloff, hp ~3).
	CONFIG.demoCells = {}
	CONFIG.demoGoal = 110
	CONFIG.demoPos = { x = bx - 4, z = bz - 5.9 }
	for ix = 0, 15 do for iy = 0, 11 do
		local h1 = math.sin(ix * 12.9898 + iy * 78.233) * 43758.5453
		h1 = h1 - math.floor(h1)
		local h2 = math.sin(ix * 3.7 + iy * 9.1) * 24634.6
		h2 = h2 - math.floor(h2)
		local shade = 66 + math.floor(h1 * 42)
		local dia = 0.62 + h2 * 0.16
		local edge = (ix == 0 or ix == 15 or iy == 0 or iy == 11)
		local transp = edge and (0.34 + h1 * 0.14) or (0.08 + h1 * 0.14)
		local cell = P(m, Vector3.new(0.14, dia, dia),
			CFrame.new(bx - 7.75 + ix * 0.5 + (h1 - 0.5) * 0.14,
				1.2 + iy * 0.56 + (h2 - 0.5) * 0.12, bz - 5.9)
				* CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(shade + 24, shade, math.max(shade - 26, 30)),
			Enum.Material.Ground,
			{ name = "DemoCell", query = false, shape = Enum.PartType.Cylinder, transp = transp })
		local hp = 2.6 + h1 * 0.8
		table.insert(CONFIG.demoCells, { part = cell, pos = cell.Position,
			hp = hp, maxHp = hp, dia = dia, baseTransp = transp, shown = 4 })
	end end
	-- Respawn the wall for the next new player, but never under a
	-- player still spraying it: re-arm while demo spray is recent.
	CONFIG._demoScheduleReset = function()
		if CONFIG._demoResetAt then return end
		CONFIG._demoResetAt = true
		task.delay(25, function()
			CONFIG._demoResetAt = nil
			if os.clock() - (CONFIG._demoLastSpray or 0) < 12 then
				CONFIG._demoScheduleReset()
				return
			end
			for _, c in ipairs(CONFIG.demoCells or {}) do
				c.hp = c.maxHp; c.shown = 4
				c.part.Transparency = c.baseTransp
				c.part.Size = Vector3.new(0.14, c.dia, c.dia)
			end
		end)
	end
	box(m, bx + 4, 4.2, bz - 6.05, 8, 7.6, 0.18, Color3.fromRGB(238, 240, 242),
		Enum.Material.Concrete, 0, { name = "WashBayCleanHalf", query = false, tex = "concrete", texFaces = "Back" })
	-- back-wall panel frame: jambs, header, curb, centre seam strip
	for _, dx in ipairs({ -8.15, 8.15 }) do
		box(m, bx + dx, 4.4, bz - 6.1, 0.95, 8.8, 0.85, teal, Enum.Material.Metal, 0,
			{ name = "WashBayWallJamb", collide = true, shadow = true })
	end
	box(m, bx, 8.75, bz - 6.1, 17.2, 0.95, 0.9, teal, Enum.Material.Metal, 0,
		{ name = "WashBayWallHeader", shadow = true })
	box(m, bx, 0.55, bz - 5.95, 17.2, 1.1, 1.0, Color3.fromRGB(150, 144, 132), Enum.Material.Concrete, 0,
		{ name = "WashBayWallCurb", collide = true, shadow = true, tex = "concrete" })
	box(m, bx, 4.2, bz - 5.9, 0.55, 7.6, 0.3, orange, Enum.Material.Metal, 0,
		{ name = "WashBayDemoSeam", shadow = true })
	-- translucent splash screens on both sides (back half, entry open)
	for _, dx in ipairs({ -8.35, 8.35 }) do
		box(m, bx + dx, 3.6, bz - 3.1, 0.28, 6.4, 6.2, Color3.fromRGB(90, 190, 205),
			Enum.Material.Glass, 0, { name = "WashBaySplashScreen", transp = 0.42, refl = 0.3 })
		box(m, bx + dx, 6.95, bz - 3.1, 0.55, 0.55, 6.6, navy, Enum.Material.Metal, 0,
			{ name = "WashBaySplashRail", shadow = true })
		box(m, bx + dx, 3.6, bz - 0.15, 0.55, 6.8, 0.55, navy, Enum.Material.Metal, 0,
			{ name = "WashBaySplashPost", collide = true, shadow = true })
	end
	-- wet concrete slab: darker, reflective sheen sheet + puddles,
	-- expansion joints, two slatted drain grates
	box(m, bx, 0.16, bz, 18.5, 0.32, 14.5, Color3.fromRGB(132, 140, 148),
		Enum.Material.Concrete, 0, { name = "WashBaySlab", collide = true, refl = 0.3, tex = "concrete", texFaces = "Top" })
	box(m, bx, 0.36, bz + 0.4, 17.5, 0.07, 13, Color3.fromRGB(96, 128, 150),
		Enum.Material.Glass, 0, { name = "WashBayWetSheen", query = false, transp = 0.42, refl = 0.65 })
	for _, pd in ipairs({ { -4.5, 4.6, 5.2 }, { 3.8, 0.8, 6.4 }, { -1.5, -3.8, 4.4 } }) do
		P(m, Vector3.new(0.09, pd[3], pd[3] * 0.72),
			CFrame.new(bx + pd[1], 0.42, bz + pd[2]) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(120, 175, 205), Enum.Material.Glass,
			{ name = "WashBayPuddle", shape = Enum.PartType.Cylinder, query = false, transp = 0.3, refl = 0.7 })
	end
	for _, jx in ipairs({ -4.5, 4.5 }) do
		box(m, bx + jx, 0.41, bz, 0.3, 0.06, 14, Color3.fromRGB(70, 76, 84), Enum.Material.Concrete, 0,
			{ name = "WashBaySlabJoint", query = false })
	end
	for _, dz in ipairs({ 4.9, -3.4 }) do
		box(m, bx, 0.42, bz + dz, 13, 0.14, 1.7, Color3.fromRGB(34, 38, 44), Enum.Material.Metal, 0,
			{ name = "WashBayDrain", query = false })
		for i = 0, 10 do
			box(m, bx - 6 + i * 1.2, 0.52, bz + dz, 0.62, 0.12, 1.5, C.metal, Enum.Material.Metal, 0,
				{ name = "WashBayDrainSlat", query = false })
		end
	end
	-- hose reels on the back wall (flanges + wound hose + bracket)
	for _, dx in ipairs({ -6.3, 6.3 }) do
		-- MODELS round2 P1: adopted PW_HoseReelWallMount replaces the
		-- part reel (front -Z -> yaw pi to face the bay); else part reel
		if not CONFIG.tryQueueHero({ "PW_HoseReelWallMount" }, m,
			bx + dx, 4.1, bz - 4.9, 4, math.pi) then
		box(m, bx + dx, 7.9, bz - 5.7, 0.55, 1.7, 1.3, navy, Enum.Material.Metal, 0,
			{ name = "WashBayReelBracket", shadow = true })
		for _, fz in ipairs({ -5.15, -4.35 }) do
			P(m, Vector3.new(0.42, 3.7, 3.7), CFrame.new(bx + dx, 6.1, bz + fz) * CFrame.Angles(0, math.rad(90), 0),
				orange, Enum.Material.Metal, { name = "WashBayReelFlange", shape = Enum.PartType.Cylinder, shadow = true })
		end
		P(m, Vector3.new(0.95, 3.0, 3.0), CFrame.new(bx + dx, 6.1, bz - 4.75) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber, { name = "WashBayReelHose", shape = Enum.PartType.Cylinder, shadow = true })
		P(m, Vector3.new(0.3, 3.4, 0.3), CFrame.new(bx + dx + 1.35, 4.3, bz - 4.6),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber, { name = "WashBayHoseDrop", shape = Enum.PartType.Cylinder, query = false })
		end -- hose-reel hero / part fallback
	end
	-- overhead swivel boom + hanging hose/wand (classic wash bay)
	box(m, bx, 9.9, bz - 5.9, 1.5, 1.5, 1.1, navy, Enum.Material.Metal, 0,
		{ name = "WashBayBoomMount", shadow = true })
	CONFIG.motion(P(m, Vector3.new(0.5, 0.5, 10.5), CFrame.new(bx, 10.15, bz - 0.6),
		teal, Enum.Material.Metal, { name = "WashBayBoom", shape = Enum.PartType.Cylinder, shadow = true }), "sway", 0.6, 0.4)
	CONFIG.motion(P(m, Vector3.new(0.34, 4.6, 0.34), CFrame.new(bx, 7.9, bz + 4.35),
		Color3.fromRGB(30, 34, 40), Enum.Material.Rubber, { name = "WashBayBoomHose", shape = Enum.PartType.Cylinder, query = false }), "sway", 1, 0.4)
	P(m, Vector3.new(0.42, 2.6, 0.42), CFrame.new(bx, 4.9, bz + 4.35) * CFrame.Angles(math.rad(24), 0, 0),
		orange, Enum.Material.Metal, { name = "WashBayBoomWand", shape = Enum.PartType.Cylinder, query = false })
	-- coin/control box on the front-right post + detergent drums
	box(m, bx + 8, 4.6, bz + 7.05, 1.9, 2.9, 0.85, navy, Enum.Material.Metal, 0,
		{ name = "WashBayControlBox", collide = true, shadow = true })
	box(m, bx + 8, 5.35, bz + 7.55, 1.35, 1.0, 0.18, Color3.fromRGB(120, 230, 190), Enum.Material.Neon, 0,
		{ name = "WashBayControlScreen", query = false })
	for i = 0, 2 do
		P(m, Vector3.new(0.42, 0.42, 0.42), CFrame.new(bx + 7.45 + i * 0.55, 4.15, bz + 7.55),
			({ Color3.fromRGB(220, 60, 60), Color3.fromRGB(255, 196, 40), Color3.fromRGB(64, 180, 90) })[i + 1],
			Enum.Material.SmoothPlastic, { name = "WashBayControlButton", shape = Enum.PartType.Ball, query = false })
	end
	CONFIG.v9WasherUnit(m, CFrame.new(bx - 5.5, 0.32, bz + 2.5)
		* CFrame.Angles(0, math.pi, 0), orange)
	v9Barrel(m, bx + 6.2, bz + 3.8, teal)
	v9Barrel(m, bx + 6.2, bz + 0.9, orange)
	v9Crate(m, bx + 6.4, 1.5, bz - 3.6, 3.0, -11)
	-- Crew 1 wash-bay finish: pendant work lights under the roof,
	-- front gutter + downspout, back-wall panel seams, striped
	-- safety curb + corner bollards, coiled hose on the wet slab
	for _, px in ipairs({ -5.5, 0, 5.5 }) do
		P(m, Vector3.new(1.7, 0.16, 0.16), CFrame.new(bx + px, 10.9, bz + 1.5) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Metal,
			{ name = "WashBayPendantRod", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.9, 1.0, 1.9), CFrame.new(bx + px, 9.85, bz + 1.5),
			navy, Enum.Material.Metal,
			{ name = "WashBayPendantShade", mesh = "cone", query = false })
		CONFIG.motion(P(m, Vector3.new(0.8, 0.8, 0.8), CFrame.new(bx + px, 9.35, bz + 1.5),
			Color3.fromRGB(255, 230, 180), Enum.Material.Glass,
			{ name = "WashBayPendantBulb", shape = Enum.PartType.Ball, query = false, transp = 0.15 }), "swing", 1, px)
	end
	P(m, Vector3.new(21.6, 0.45, 0.45),
		CFrame.new(bx, 11.05, bz + 8.75),
		navy, Enum.Material.Metal,
		{ name = "WashBayGutter", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(10.6, 0.42, 0.42),
		CFrame.new(bx + 10.4, 5.6, bz + 8.75) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal,
		{ name = "WashBayDownspout", shape = Enum.PartType.Cylinder, query = false })
	for _, px in ipairs({ -6, -2, 2, 6 }) do
		box(m, bx + px, 4.2, bz - 5.82, 0.22, 7.6, 0.14,
			Color3.fromRGB(120, 114, 102), Enum.Material.Concrete, 0,
			{ name = "WashBayPanelSeam", query = false })
	end
	for i = 0, 9 do
		box(m, bx - 8.1 + i * 1.8, 0.3, bz + 7.55, 1.8, 0.6, 0.7,
			i % 2 == 0 and Color3.fromRGB(238, 188, 64) or Color3.fromRGB(36, 38, 44),
			Enum.Material.Concrete, 0, { name = "WashBaySafetyCurb", collide = true })
	end
	for _, dx in ipairs({ -9.6, 9.6 }) do for _, dz in ipairs({ -7.6, 7.6 }) do
		P(m, Vector3.new(2.6, 0.85, 0.85),
			CFrame.new(bx + dx, 1.3, bz + dz) * CFrame.Angles(0, 0, math.rad(90)),
			orange, Enum.Material.Metal,
			{ name = "WashBayBollard", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.35, 0.95, 0.95),
			CFrame.new(bx + dx, 2.35, bz + dz) * CFrame.Angles(0, 0, math.rad(90)),
			C.white, Enum.Material.Metal,
			{ name = "WashBayBollardBand", shape = Enum.PartType.Cylinder, query = false })
	end end
	for i = 0, 2 do
		P(m, Vector3.new(0.34, 3.4 - i * 0.55, 3.4 - i * 0.55),
			CFrame.new(bx - 6.8, 0.55 + i * 0.3, bz + 5.2) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber,
			{ name = "WashBayHoseCoil", shape = Enum.PartType.Cylinder, query = false })
	end
	return m
end

-- Hero gun display: only if a generated gun model is present in
-- ServerStorage/MuseModels; absent -> nothing built, shop/demo
-- part-built dressing unchanged. Pedestal on the shop forecourt
-- (-12,-35), clear of the x=0 path, planters (-14,-28) and the
-- hub truck (38,-34); gun scaled to ~3 studs, angled to the path.
function CONFIG.buildHeroGunDisplay(hub)
	local cloneHeroModel = CONFIG.cloneHeroModel
	local gun = cloneHeroModel("Hero_PressureWasherGun")
		or cloneHeroModel("MuseGenTest_PressureWasherGun")
		or cloneHeroModel("Hero_PWGun")
	if not gun then return end
	local m = model(hub, "HeroGunDisplay")
	if not CONFIG.placeHeroModel(gun, m, -14, 3.35, -7, 3, math.rad(-35)) then
		m:Destroy(); return
	end
	P(m, Vector3.new(3.2, 4.6, 4.6), CFrame.new(-14, 1.6, -7) * CFrame.Angles(0, 0, math.rad(90)),
		C.trim, Enum.Material.Marble, { name = "HeroGunPedestal", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(0.35, 5.4, 5.4), CFrame.new(-14, 3.18, -7) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(0, 180, 200), Enum.Material.SmoothPlastic, { name = "HeroGunPedestalCap", shape = Enum.PartType.Cylinder, query = false })
	sign(m, -14, 1.7, -4.4, 6.4, 1.6, 180, "PRO WAND", "see it in the shop", Color3.fromRGB(20, 60, 110), C.white)
end

-- SPAWN VISTA (Crew 1 visible pass, Bobby Jan 1: map tiny / ugly /
-- cluttered, distant small buildings, flat grass, lollipop trees).
-- The first 30 seconds at player height: a tree-lined promenade
-- (big varied canopies overhead at the edges, centre sightline to
-- the shop kept completely clear), designed flower beds flanking
-- the walk, patterned plaza paving underfoot, mow-tone lawns with
-- tuft drifts in the quadrants, and stepping-stone spurs to the
-- wash bay / west lawn. Landscaping masses, not prop/sign spam:
-- everything sits off the |x|<7 walk corridor and off the wash-bay
-- slab (x 32..52, z 30..46) and truck pad.
function CONFIG.buildSpawnVista(hub)
	local m = model(hub, "SpawnVista")
	local r = Random.new(20270102)
	-- avenue framing trees: staggered pairs down the promenade and
	-- flanking the shop, mixed broadleaf/pine at varied scale so the
	-- canopy line is irregular; two quadrant anchors for depth
	for _, t in ipairs({
		{ -21, 46, 1.5, false }, { 21, 44, 1.3, true }, -- MAP r2 out of shop sightline
		{ -23, 27, 1.3, false }, { 24, 23, 1.45, false },
		{ -31, -19, 1.4, false }, { 31, -19, 1.35, false }, -- MAP r2 shop flankers
		{ -36, -27, 1.4, false }, { 57, -28, 1.25, true },
		{ -64, 34, 1.55, false }, { 68, 60, 1.4, false },
		{ 64, -56, 1.5, false },
	}) do
		makeTree(m, t[1], t[2], t[3], t[4])
	end
	-- promenade flower beds: segmented mulch beds with stone
	-- edging, layered shrub clumps and single-colour flower drifts
	-- per segment (designed planting, not confetti)
	local driftCols = { Color3.fromRGB(222, 110, 140), Color3.fromRGB(240, 196, 92),
		Color3.fromRGB(238, 232, 214), Color3.fromRGB(196, 120, 200) }
	local shrubGreens = { C.leafDark, C.leaf, Color3.fromRGB(70, 128, 62),
		Color3.fromRGB(96, 148, 74) }
	for _, sx in ipairs({ -1, 1 }) do
		for seg = 0, 3 do
			local bz = 21 + seg * 10
			box(m, sx * 10.7, 0.22, bz, 3.7, 0.44, 8.8,
				seg % 2 == 0 and Color3.fromRGB(76, 56, 38) or Color3.fromRGB(86, 64, 42),
				Enum.Material.Ground, 0, { name = "BedMulch", collide = true, tex = "stucco", texFaces = "Top" })
			for _, ex in ipairs({ 8.75, 12.65 }) do
				box(m, sx * ex, 0.34, bz, 0.45, 0.68, 8.8,
					Color3.fromRGB(158, 152, 140), Enum.Material.Slate, 0,
					{ name = "BedEdging", query = false })
			end
			-- shrub clump: dark base, mid body, sunlit top, offset
			local shx, shz = sx * (10.7 + r:NextNumber(-0.5, 0.5)), bz + r:NextNumber(-2.4, 2.4)
			for layer = 0, 2 do
				local w = (2.9 - layer * 0.55) * r:NextNumber(0.9, 1.12)
				P(m, Vector3.new(w, w * 0.66, w * 0.92),
					CFrame.new(shx + r:NextNumber(-0.35, 0.35), 0.85 + layer * 0.62,
						shz + r:NextNumber(-0.35, 0.35))
						* CFrame.Angles(r:NextNumber(-0.2, 0.2), r:NextNumber(0, 3.14), r:NextNumber(-0.2, 0.2)),
					shrubGreens[layer + 1], Enum.Material.Grass,
					{ name = "BedShrub", shape = Enum.PartType.Ball, shadow = true })
			end
			-- flower drift on the walk-facing half of the segment
			local fc = driftCols[(seg + (sx > 0 and 1 or 0)) % 4 + 1]
			for _ = 1, 7 do
				P(m, Vector3.new(0.44, 0.44, 0.44),
					CFrame.new(sx * r:NextNumber(9.3, 11.4), r:NextNumber(0.62, 1.05),
						bz + r:NextNumber(-3.6, 3.6)),
					fc, Enum.Material.SmoothPlastic,
					{ name = "BedFlower", shape = Enum.PartType.Ball, query = false })
			end
		end
		grassTufts(m, sx * 13.6, 18, sx * 13.6, 54, 20, sx > 0 and 7301 or 7302)
	end
	-- patterned plaza paving: radial joints + two segmented stone
	-- inlay rings around spawn (flat, walk-over) so the ground at
	-- the player's feet reads as laid pavement, not a flat disc
	for i = 0, 15 do
		local a = i * math.pi / 8
		P(m, Vector3.new(9.5, 0.1, 0.32),
			CFrame.new(math.cos(a) * 16.5, 0.6, 58 + math.sin(a) * 16.5)
				* CFrame.Angles(0, -a, 0),
			Color3.fromRGB(110, 116, 118), Enum.Material.Concrete,
			{ name = "PlazaJoint", query = false })
	end
	for _, ring in ipairs({ { 13.2, 20 }, { 20.6, 26 } }) do
		local rad, n = ring[1], ring[2]
		for i = 0, n - 1 do
			local a = (i + 0.5) * 2 * math.pi / n
			P(m, Vector3.new(2 * math.pi * rad / n * 0.92, 0.12, 1.5),
				CFrame.new(math.cos(a) * rad, 0.62, 58 + math.sin(a) * rad)
					* CFrame.Angles(0, -a - math.pi / 2, 0),
				i % 2 == 0 and Color3.fromRGB(214, 198, 168) or Color3.fromRGB(96, 140, 148),
				Enum.Material.Slate, { name = "PlazaInlay", query = false })
		end
	end
	-- stepping-stone spurs: promenade -> wash bay, plaza -> west lawn
	for i = 0, 5 do
		local t = i / 5
		box(m, 13 + t * 17, 0.18, 49 - t * 6, 3.4, 0.36, 2.6,
			i % 2 == 0 and Color3.fromRGB(196, 188, 170) or Color3.fromRGB(178, 170, 152),
			Enum.Material.Slate, -18 + r:NextNumber(-4, 4),
			{ name = "SpurStone", collide = true })
	end
	for i = 0, 4 do
		local t = i / 4
		box(m, -13 - t * 14, 0.18, 53 + t * 9, 3.4, 0.36, 2.6,
			i % 2 == 0 and Color3.fromRGB(196, 188, 170) or Color3.fromRGB(178, 170, 152),
			Enum.Material.Slate, 32 + r:NextNumber(-4, 4),
			{ name = "SpurStone", collide = true })
	end
	-- mow-tone lawns in the two south quadrants the player faces,
	-- plus tuft drifts breaking the lawn/street edges
	mowStripes(m, -52, 58, 72, 62, 0.05, 10)
	mowStripes(m, 56, 74, 64, 44, 0.05, 10)
	grassTufts(m, -84, 30, -30, 30, 20, 7303)
	grassTufts(m, -30, 88, -84, 88, 18, 7304)
	grassTufts(m, 58, 88, 92, 88, 18, 7305)
	-- low clipped hedges closing the plaza SW corner and flanking
	-- the shop forecourt west side (sightline stays open centre)
	hedgeRun(m, -32, 80, -15, 80, 3.4)
	hedgeRun(m, -26, -14, -26, -32, 3.6)
	-- plaza fountain west of the promenade (kids toss a ball by it;
	-- detailed stone basin, animated jets + rippling water disc).
	-- Off the walk corridor, clear of beds (x -12.6) and kids (-14,28).
	do
		local fx, fz = -30, 40
		P(m, Vector3.new(1.5, 15, 15), CFrame.new(fx, 0.75, fz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(186, 178, 162), Enum.Material.Concrete,
			{ name = "FountainBasin", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "concrete" })
		P(m, Vector3.new(0.7, 16.2, 16.2), CFrame.new(fx, 1.55, fz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(210, 200, 180), Enum.Material.Marble,
			{ name = "FountainRim", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "marble" })
		CONFIG.motion(P(m, Vector3.new(0.35, 13.6, 13.6), CFrame.new(fx, 1.62, fz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(96, 176, 214), Enum.Material.Glass,
			{ name = "FountainWater", shape = Enum.PartType.Cylinder, query = false, transp = 0.28, refl = 0.55 }), "ripple", 1, 0)
		P(m, Vector3.new(5.6, 2.4, 2.4), CFrame.new(fx, 3.6, fz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(196, 188, 172), Enum.Material.Concrete,
			{ name = "FountainStem", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.8, 6.4, 6.4), CFrame.new(fx, 6.2, fz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(210, 200, 180), Enum.Material.Marble,
			{ name = "FountainBowl", shape = Enum.PartType.Cylinder, shadow = true, tex = "marble" })
		for i = 0, 7 do
			local a = i * math.pi / 4
			CONFIG.motion(P(m, Vector3.new(0.34, 3.6, 0.34),
				CFrame.new(fx + math.cos(a) * 3.4, 5.2, fz + math.sin(a) * 3.4)
					* CFrame.Angles(math.sin(a) * 0.5, 0, -math.cos(a) * 0.5),
				Color3.fromRGB(170, 220, 245), Enum.Material.Glass,
				{ name = "FountainJet", shape = Enum.PartType.Cylinder, query = false, transp = 0.38 }), "jet", 1, i * 0.8)
		end
		CONFIG.motion(P(m, Vector3.new(0.5, 4.6, 0.5), CFrame.new(fx, 8.6, fz),
			Color3.fromRGB(185, 230, 250), Enum.Material.Glass,
			{ name = "FountainJetCentre", shape = Enum.PartType.Cylinder, query = false, transp = 0.34 }), "jet", 1.3, 0.2)
		for i = 0, 5 do
			local a = i * math.pi / 3 + 0.4
			P(m, Vector3.new(1.5, 1.1, 1.5),
				CFrame.new(fx + math.cos(a) * 9.6, 0.55, fz + math.sin(a) * 9.6),
				Color3.fromRGB(150, 146, 138), Enum.Material.Slate,
				{ name = "FountainStone", shape = Enum.PartType.Ball, collide = true, shadow = true })
		end
	end
	return m
end

local function buildHub()
	local hub = model(world, "Hub")
	local prevWorld = world
	world = hub -- shop/plaza builders parent into the hub model
	-- ground slab (collide) + mow stripes + field patches
	-- DEEP4: ground in <=65-stud tiles (crisp client grass texture)
	-- Crew A lawn: per-tile tone drift (zero extra parts) under soft
	-- rotated ellipse tone patches -- no straight mow bands, no
	-- uniform lime slab. Patches sit at y=0.03, under roads/paths,
	-- so they only ever show on grass.
	local tileTones = { C.grass, Color3.fromRGB(72, 124, 60),
		Color3.fromRGB(84, 134, 66), Color3.fromRGB(74, 126, 58) }
	for ix = 0, 9 do
		for iz = 0, 7 do
			CONFIG.applyMuseTexture(box(hub, -HUB_W / 2 + HUB_W * (ix + 0.5) / 10, -0.5, -HUB_D / 2 + HUB_D * (iz + 0.5) / 8,
				HUB_W / 10, 1, HUB_D / 8, tileTones[(ix * 3 + iz * 7) % 4 + 1], Enum.Material.Grass, 0,
				{ name = "HubGround", collide = true, tex = "grass", texFaces = "Top" }),
				"Mat_Grass", "Top", 18, 18) -- MODELS round2 P1
		end
	end
	do
		local r = Random.new(90210)
		local patchTones = { Color3.fromRGB(96, 150, 72), Color3.fromRGB(60, 110, 54),
			Color3.fromRGB(112, 158, 78), Color3.fromRGB(134, 162, 88),
			Color3.fromRGB(54, 102, 52) } -- MAP r2
		for i = 1, 84 do
			P(hub, Vector3.new(r:NextNumber(10, 24), 0.08, r:NextNumber(8, 18)), -- MAP r2 smaller = texture, not blobs
				CFrame.new(r:NextNumber(-HUB_W / 2 + 14, HUB_W / 2 - 14), 0.03 + (i % 5) * 0.004,
					r:NextNumber(-HUB_D / 2 + 12, HUB_D / 2 - 12))
					* CFrame.Angles(0, r:NextNumber(0, 3.14), 0),
				patchTones[r:NextInteger(1, 5)], Enum.Material.Grass,
				{ name = "LawnPatch", shape = Enum.PartType.Ball, query = false,
					transp = r:NextNumber(0.28, 0.5) }) -- MAP r2
		end
		-- flower drifts + scattered stones in the lawn quadrants the
		-- player actually sees; kept off the path (|x| > 12), off the
		-- wash-bay slab and out of the shop forecourt
		local flowerCols = { Color3.fromRGB(240, 236, 220), Color3.fromRGB(238, 196, 92),
			Color3.fromRGB(224, 150, 170) }
		local placed = 0
		while placed < 10 do
			local fx = r:NextNumber(14, 105) * (r:NextNumber() < 0.5 and -1 or 1)
			local fz = r:NextNumber() < 0.62 and r:NextNumber(30, 88) or r:NextNumber(-88, -34)
			if not (fx > 28 and fx < 56 and fz > 26 and fz < 50)
				and not (math.abs(fx) < 26 and fz < -28) then
				placed += 1
				for _ = 1, 4 do
					P(hub, Vector3.new(0.3, 0.3, 0.3),
						CFrame.new(fx + r:NextNumber(-2.2, 2.2), 0.34, fz + r:NextNumber(-2.2, 2.2)),
						flowerCols[r:NextInteger(1, 3)], Enum.Material.SmoothPlastic,
						{ name = "LawnFlower", shape = Enum.PartType.Ball, query = false })
				end
			end
		end
		for _ = 1, 16 do
			local sx = r:NextNumber(12, 115) * (r:NextNumber() < 0.5 and -1 or 1)
			local sz = r:NextNumber() < 0.6 and r:NextNumber(29, 90) or r:NextNumber(-90, -33)
			if not (sx > 28 and sx < 56 and sz > 26 and sz < 50) then
				local ss = r:NextNumber(0.5, 1.1)
				P(hub, Vector3.new(ss, ss * 0.5, ss * 0.8),
					CFrame.new(sx, ss * 0.18, sz) * CFrame.Angles(0, r:NextNumber(0, 3.14), 0),
					Color3.fromRGB(140, 136, 128), Enum.Material.Slate,
					{ name = "LawnStone", shape = Enum.PartType.Ball, query = false })
			end
		end
	end
	-- tuft fringes along the promenade lawn edges + quadrant drifts
	-- (outside the |x|<6 walk corridor, clear of the wash bay)
	grassTufts(hub, -7.8, 26, -7.8, 56, 24, 7101)
	grassTufts(hub, 7.8, 56, 24, 62, 20, 7102)
	grassTufts(hub, -58, 34, -20, 72, 24, 7103)
	grassTufts(hub, -58, -36, -24, -72, 20, 7104)
	-- BIG street grid: 34-wide main EW, south EW, two NS avenues.
	-- Buildings/props set back behind sidewalks + lawns; the centre
	-- (spawn -> path -> street -> shop) stays completely clear.
	roadEW(hub, -170, 170, 0, 34)
	sidewalkEW(hub, -170, 170, -23)
	sidewalkEW(hub, -170, 170, 23)
	roadEW(hub, -170, 170, 112, 24)
	sidewalkEW(hub, -170, 170, 96)
	sidewalkEW(hub, -170, 170, 128)
	roadNS(hub, -128, -140, 140, 22)
	roadNS(hub, 128, -140, 140, 22)
	for _, c in ipairs({ -17.6, 17.6 }) do
		box(hub, 0, 0.35, c, 340, 0.7, 1.2, C.curb, Enum.Material.Concrete, 0,
			{ name = "Curb", collide = true })
	end
	for _, cx in ipairs({ 0 }) do -- crosswalk over main street
		for i = -6, 6 do
			box(hub, cx, 0.2, i * 2.7, 7, 0.06, 1.6, C.white, Enum.Material.SmoothPlastic, 0, { query = false })
		end
	end
	-- shop + spawn plaza (reused builders at hub offset)
	setOff(152, 28) -- hub-compact: shop centre (0,-30), front z=-15, clear of street
	buildShop()
	setOff(152, 0)
	buildSpawnPlaza()
	setOff(0, 0)
	-- paved paths spawn -> board -> shop (foreground
	-- detail where the player actually stands)
	box(hub, 0, 0.14, 24, 10, 0.28, 58, C.concrete, Enum.Material.Concrete, 0,
		{ name = "HubPath", collide = true, tex = "concrete", texFaces = "Top" })
	for i = 0, 9 do -- expansion joints across the promenade
		box(hub, 0, 0.31, -3 + i * 6.2, 10, 0.06, 0.35, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	for _, sx in ipairs({ -5.4, 5.4 }) do -- stone edging, flush and walk-over
		box(hub, sx, 0.2, 24, 0.7, 0.4, 58, Color3.fromRGB(150, 144, 134), Enum.Material.Slate, 0,
			{ name = "PathEdging", query = false })
	end
	buildWorkTruckProp(hub, HUB_TRUCK_POS, 90, "parked truck - free refill here",
		{ driveable = false, hub = true, bounds = { -250, -200, 250, 200 } }) -- Jan 1: parked decoration only, no driving
	parkingPad(hub, HUB_TRUCK_POS.X, HUB_TRUCK_POS.Z, 30, 18)
	-- streetlights, hydrants (refill), parked cars, mailboxes, signs
	for _, x in ipairs({ -140, -70, 35, 105 }) do -- spaced along the wide main street
		makeStreetlight(hub, x, -21, 1)
		makeStreetlight(hub, x + 35, 21, -1)
	end
	for _, hp in ipairs({ { -56, -24 }, { 64, 24 } }) do -- refill hydrants on the sidewalks
		makeHydrant(hub, hp[1], hp[2])
		table.insert(refillPoints, { pos = Vector3.new(hp[1], 2, hp[2]), on = true })
	end
	-- pw-fix4 declutter (Bobby: overlapping BEFORE/AFTER / NOZZLE
	-- RAINBOW / TANKS / FOAM LAB / WASH CREW signs, mini toy trucks,
	-- clutter): market stalls + Deep3/5/6/7 sign/prop waves OFF.
	-- Kept: shop, plaza, wash bay (in buildSpawnDensity, thinned
	-- to aprons+wash bay), parking + full-size decorative truck,
	-- paths, HubDetailWave spaced landscaping, facade articulation.
	-- One sign per building; spawn view clear. Builders stay defined
	-- (dead code) so re-enabling is one line if Bobby asks.
	-- hub-compact: HubDetailWave OFF (planter/bench/skyline clutter)
	-- hub-compact: HubFacadeWave OFF (extra signs/planters)
	CONFIG.buildSpawnDensity(hub) -- thinned pw-fix4: paved aprons + wash bay + skyline ground only
	CONFIG.buildSpawnVista(hub) -- Crew 1: avenue trees, flower beds, plaza paving, lawn tone
	-- power poles along the north sidewalk + sagging wire spans
	local poleXs = { -108, -54, 54, 108 } -- set back on the north lawn (z=-27), clear of avenues
	for pi, x in ipairs(poleXs) do
		P(hub, Vector3.new(24, 0.8, 0.8), CFrame.new(x, 12, -27) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "PowerPole", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		box(hub, x, 22.4, -27, 0.55, 0.55, 7.5, C.woodDark, Enum.Material.Wood, 0, { name = "Crossarm", shadow = true })
		for _, iz in ipairs({ -30.2, -27, -23.8 }) do
			P(hub, Vector3.new(0.55, 0.5, 0.5), CFrame.new(x, 22.95, iz) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(120, 150, 160), Enum.Material.Glass,
				{ name = "Insulator", shape = Enum.PartType.Cylinder, query = false })
		end
		if pi % 3 == 1 then
			P(hub, Vector3.new(3.6, 2.3, 2.3), CFrame.new(x + 1.9, 19.5, -27) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(96, 104, 110), Enum.Material.Metal,
				{ name = "Transformer", shape = Enum.PartType.Cylinder, shadow = true })
		end
		if pi > 1 then
			local x0 = poleXs[pi - 1]
			if x - x0 <= 60 then
				for _, wz in ipairs({ -30.2, -27, -23.8 }) do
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
	-- Spawn foreground DECLUTTERED (Jan 2): entry slabs, flower beds,
	-- streetlights and lantern posts that crowded spawn are GONE.
	-- Only flat walk-over medallion rings + brass guide discs remain,
	-- in a straight line down the promenade toward the shop.
	do
		local entry = model(hub, "EntryWalk")
		for _, ring in ipairs({ { 11, Color3.fromRGB(196, 188, 172) },
			{ 8.4, Color3.fromRGB(120, 140, 128) }, { 5.6, Color3.fromRGB(212, 172, 84) } }) do
			P(entry, Vector3.new(0.14, ring[1], ring[1]),
				CFrame.new(0, 0.3, 58) * CFrame.Angles(0, 0, math.rad(90)),
				ring[2], Enum.Material.Concrete,
				{ name = "SpawnMedallion", shape = Enum.PartType.Cylinder, query = false })
		end
		for i = 0, 6 do
			P(entry, Vector3.new(0.14, 1.25, 1.25),
				CFrame.new(3.4, 0.56, 50 - i * 7) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(212, 172, 84), Enum.Material.Metal,
				{ name = "GuideDisc", shape = Enum.PartType.Cylinder, query = false, refl = 0.3 })
		end
	end
	-- Benches set well back from spawn (30+ studs), flanking the plaza
	for _, b in ipairs({ { -30, 64 }, { 30, 64 } }) do
		box(hub, b[1], 1.5, b[2], 8, 0.4, 2.2, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "EntryBench", collide = true, shadow = true, tex = "wood", texFaces = "Top,Back" })
		box(hub, b[1], 2.9, b[2] + 1.1, 8, 1.6, 0.35, C.wood, Enum.Material.WoodPlanks, 0,
			{ query = false })
		for _, sx in ipairs({ -1, 1 }) do
			box(hub, b[1] + sx * 3.4, 0.7, b[2], 0.5, 1.4, 1.8, C.black,
				Enum.Material.Metal, 0, { collide = true })
		end
	end
	-- Spawn midground DECLUTTERED (Jan 2): puddles, hose reel, crates,
	-- bucket and drain grates that littered the first view are GONE.
	-- Two framing trees at 58+ studs and open lawn either side of the
	-- promenade; wash bay (east) and shop (north) are the landmarks.
	do
		local fg = model(hub, "SpawnForeground")
		makeTree(fg, 62, 30, 1.1, false)
		makeTree(fg, -62, 28, 1.2, false)
	end
	-- hub interactables (owner=nil prompts): shop / truck yard.
	-- No physical job board (Bobby 2027-01-01): TAKE A JOB tab only.
	addPrompt(promptAnchor(hub, 0, 3, -12, "ShopPrompt"),
		"Open shop", "Upgrades", function(player)
			R.OpenPanel:FireClient(player, "shop")
		end, 0.45)
	-- trees / bushes / fences / perimeter hedge (keeps players on the slab)
	for _, t in ipairs({ { -158, -128 }, { 158, -84 }, { -158, 128 }, { 158, 128 },
		{ -84, -128 }, { 84, 137 }, { -158, 0 }, { 158, 44 }, { -84, 84 }, { 40, -128 },
		{ -44, -128 }, { 44, 137 } }) do -- spaced perimeter trees, none in the centre
		makeTree(hub, t[1], t[2], rng:NextNumber(1.1, 1.55), rng:NextNumber() < 0.35)
	end
	for _, b in ipairs({ { -150, 64 }, { 150, -44 }, { -60, 137 }, { 52, -128 } }) do
		makeBush(hub, b[1], b[2], 1.2, true)
	end
	hedgeRun(hub, -174, -144, 174, -144, 6.5)
	hedgeRun(hub, -174, 144, 174, 144, 6.5)
	hedgeRun(hub, -174, -144, -174, 144, 6.5)
	hedgeRun(hub, 174, -144, 174, 144, 6.5)
	-- distant hills + clouds (fog silhouettes around the hub)
	for _, hill in ipairs({ { -520, -520, 420, 90 }, { 0, -580, 520, 110 }, { 520, -520, 420, 90 },
		{ -520, 520, 460, 100 }, { 100, 580, 540, 115 }, { 560, 500, 420, 90 },
		{ -720, 0, 420, 100 }, { 720, 0, 420, 100 } }) do
		P(hub, Vector3.new(hill[3], hill[4], hill[3] * 0.8), CFrame.new(hill[1], -hill[4] * 0.32, hill[2]),
			Color3.fromRGB(92, 150, 84), Enum.Material.Grass, { name = "Hill", shape = Enum.PartType.Ball, query = false })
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

-- Each hub-build step is pcall'd: a build error here must never kill
-- the chunk before JOIN/LEAVE connects initPlayer -- that orphaned
-- every join (Remotes existed, client bound, no state ever sent,
-- JOBS stuck on "Waiting for server..."). Partial hub + playable
-- jobs beats a dead server; the warn names the failed step.
for _, step in ipairs({
	{ "buildHub", buildHub },
	{ "setupLighting", setupLighting },
	{ "buildTrophyHall", function() CONFIG.buildTrophyHall(worldRoot, -84, -64) end }, -- Jan 2: set back NW, out of spawn view
	{ "buildWorkLight plaza", function() CONFIG.buildWorkLight(worldRoot, 32, 86, 180) end },
	{ "buildWorkLight shop", function() CONFIG.buildWorkLight(worldRoot, 16, -16, 0) end },
	{ "applySeasonal", function() CONFIG.applySeasonal() end }, -- round 7: OFF default
	{ "pollEnv", function() CONFIG.pollEnv(0) end }, -- round 8: OFF = base lighting
}) do
	local ok, err = pcall(step[2])
	if not ok then warn("[join-fix] hub build step " .. step[1] .. " failed (continuing so joins/state still work): " .. tostring(err)) end
end
---------------------------------------------------------------- QUICK-JOB SET PIECES (v4.1)
-- ALL quick-tier geometry lives in this one section and only builds when
-- CONFIG.EnabledTiers.quick is true (see CONFIG for tier removal). The
-- quick JOB_DEFS at the end of JOB_DEFS describe dirt on this geometry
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
	local open, angle, gateGen = false, 0, 0 -- pw-fix4 swing gen guard
	addPrompt(promptAnchor(parent, bx, 3, bz, "QuickGatePrompt"), "Open / close gate", objectText,
		function(player)
			open = not open
			local target = open and math.rad(100) or 0
			local from = angle
			gateGen += 1
			local myGen = gateGen
			task.spawn(function()
				for i = 1, 20 do -- pw-fix4: 20x0.03 ease-out (~0.6s, was 0.3s linear)
					if myGen ~= gateGen then return end
					local t = i / 20
					angle = from + (target - from) * (1 - (1 - t) ^ 3)
					for j, p in ipairs(parts) do
						if p.Parent then p.CFrame = hingeCF * CFrame.Angles(0, angle, 0) * offsets[j] end
					end
					task.wait(0.03)
				end
			end)
			if toast then toast(player, open and toastText or "Gate closed.") end
		end)
end

-- Low rail fence run (playground / pool): posts + two rails, axis-aligned.
local function quickRailFence(parent, x1, z1, x2, z2, color)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	if len < 0.5 then return end
	local yaw = math.deg(math.atan2(x2 - x1, z2 - z1))
	local base = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0)
	-- Wood material (grain + per-part shade jitter): painted-wood /
	-- vinyl-look rails, not flat blue metal (Jan 1 screenshot).
	for _, ry in ipairs({ 1.1, 2.5, 3.3 }) do -- 0.62-tall boards, open gaps between
		LP(parent, base, 0, ry, 0, 0.28, 0.62, len, color, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "QuickFenceRail", collide = true })
	end
	local n = math.max(1, math.floor(len / 6))
	for i = 0, n do
		local lz = -len / 2 + len * i / n
		LP(parent, base, 0, 1.8, lz, 0.4, 3.6, 0.4,
			Color3.new(color.R * 0.88, color.G * 0.88, color.B * 0.88), Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "QuickFencePost", collide = true, shadow = true })
		LP(parent, base, 0, 3.8, lz, 0.7, 0.4, 0.7, C.woodDark, Enum.Material.WoodPlanks, 0, 0, 0,
			{ name = "PostCap", mesh = "cone", query = false })
	end
end

-- 1. Car Detail props on the N3 driveway (yellow coupe + driveway already
-- exist at 55.5,-33): movable bins on the west edge, bucket, cones, cart.
local function buildQuickCarDetail()
	local q = model(world, "QuickCarDetail")
	-- pw-fix4 spread: 20-wide driveway pad (dirt surface 12.5 wide
	-- centred on it, wash area unchanged) = ~6.8-stud walk lane each
	-- side of the coupe; props pushed to the pad edges / grass.
	box(q, 55.5, 0.15, -32, 20, 0.3, 34, C.concrete, Enum.Material.Concrete, 0,
		{ name = "QuickDriveway", collide = true, tex = "concrete", texFaces = "Top" })
	for i = 1, 4 do
		box(q, 55.5, 0.32, -46 + i * 7, 20, 0.05, 0.3, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	local binParts = { promptAnchor(q, 46.5, 4.6, -25.8, "QuickBinsPrompt") }
	for i, binColor in ipairs({ Color3.fromRGB(70, 74, 80), Color3.fromRGB(52, 110, 180) }) do
		local bz = -24 - (i - 1) * 3.6
		table.insert(binParts, box(q, 46.5, 2.1, bz, 2.5, 4.2, 2.5, binColor, Enum.Material.Plastic, 0,
			{ name = "QuickBin", collide = true, shadow = true }))
		table.insert(binParts, box(q, 46.5, 4.35, bz, 2.7, 0.35, 2.7, C.black, Enum.Material.Plastic, 0,
			{ name = "QuickBinLid" }))
	end
	makeMovable(q, binParts, Vector3.new(-6, 0, 0), "Slide bins aside", "Trash bins",
		"Bins slid aside - oil-stained pad underneath.")
	-- wash bucket + suds, traffic cones, detailing cart
	P(q, Vector3.new(1.7, 1.9, 1.9), CFrame.new(63, 0.85, -23) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(220, 70, 60), Enum.Material.Plastic, { name = "WashBucket", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(q, Vector3.new(0.4, 1.7, 1.7), CFrame.new(63, 1.75, -23) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(245, 248, 255), Enum.Material.SmoothPlastic, { name = "BucketSuds", shape = Enum.PartType.Cylinder, query = false })
	for _, cp in ipairs({ { 45, -42 }, { 66, -19 } }) do
		P(q, Vector3.new(1.5, 2.2, 1.5), CFrame.new(cp[1], 1.1, cp[2]),
			Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true, shadow = true })
		box(q, cp[1], 0.12, cp[2], 1.7, 0.24, 1.7, Color3.fromRGB(240, 110, 40), Enum.Material.Plastic)
	end
	box(q, 66.5, 1.6, -36.5, 2.6, 2.6, 3.6, Color3.fromRGB(52, 92, 140), Enum.Material.Metal, 0,
		{ name = "DetailCart", collide = true, shadow = true, tex = "metal", texFaces = "Back,Front,Left,Right" })
	box(q, 66.5, 3.05, -36.5, 2.9, 0.3, 3.9, C.woodDark, Enum.Material.Wood, 0, { name = "DetailCartTop", tex = "wood", texFaces = "Top" })
	for i = 0, 2 do
		P(q, Vector3.new(0.55, 1.1, 0.55), CFrame.new(65.9 + i * 0.7, 3.75, -37.4) * CFrame.Angles(0, 0, math.rad(90)),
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
	-- entry path slab (Extras, 12 wide) + bike rack off-lane west
	box(q, cx, 0.18, 34, 12, 0.36, 15, C.concrete, Enum.Material.Concrete, 0,
		{ name = "PlayPath", collide = true })
	for i = 0, 3 do
		P(q, Vector3.new(2.6, 0.3, 0.3), CFrame.new(41.5, 1.3, 30.5 + i * 1.6) * CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "BikeRack", shape = Enum.PartType.Cylinder, collide = true })
	end
	-- perimeter low fence + openable front gate (gap x51.5..56.5 at z=41)
	-- pw-fix4: fence spread x42..66 (was 48.5..59.5)
	local fenceC = Color3.fromRGB(148, 114, 80) -- natural wood (was saturated blue metal)
	quickRailFence(q, 42, 41, 42, 79, fenceC)
	quickRailFence(q, 66, 41, 66, 79, fenceC)
	quickRailFence(q, 42, 79, 66, 79, fenceC)
	quickRailFence(q, 42, 41, 51.5, 41, fenceC)
	quickRailFence(q, 56.5, 41, 66, 41, fenceC)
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
	-- Extras: movable picnic table WEST of the path (path lane stays
	-- fully clear) + two benches east. pw-fix4 human scale: top
	-- 5x2.6 at y2.2 (was 6x3.2 at y2.5, player-sized on the path).
	local tableParts = { promptAnchor(q, 45.5, 3.2, 34.5, "QuickPicnicPrompt") }
	table.insert(tableParts, box(q, 45.5, 2.2, 34.5, 5, 0.35, 2.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "PicnicTop", collide = true, shadow = true }))
	for _, oz in ipairs({ -1.95, 1.95 }) do
		table.insert(tableParts, box(q, 45.5, 1.35, 34.5 + oz, 5, 0.3, 0.95, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "PicnicBench", collide = true }))
	end
	for _, ox in ipairs({ -2.0, 2.0 }) do
		table.insert(tableParts, box(q, 45.5 + ox, 1.1, 34.5, 0.4, 2.2, 4.6, C.woodDark, Enum.Material.Wood, 0,
			{ name = "PicnicLeg", collide = true }))
	end
	makeMovable(q, tableParts, Vector3.new(0, 0, -5), "Slide picnic table", "Picnic table",
		"Picnic table slid - crumbs and mud underneath.")
	for _, bz in ipairs({ 31.5, 37.5 }) do
		box(q, 62.5, 1.35, bz, 1.7, 0.35, 5.2, C.wood, Enum.Material.WoodPlanks, 0,
			{ name = "PlayBench", collide = true, shadow = true })
		box(q, 63.3, 2.5, bz, 0.3, 1.7, 5.2, C.wood, Enum.Material.WoodPlanks, 0, { name = "PlayBenchBack" })
		for _, oz in ipairs({ -2.1, 2.1 }) do
			box(q, 62.5, 0.65, bz + oz, 1.4, 1.3, 0.4, C.black, Enum.Material.Metal, 0, { name = "PlayBenchLeg" })
		end
	end
end

-- 3. Fence Line + Patio: patio slab behind the existing north deco picket
-- fence (78..106, z=-24), east of N4's walkway (x~84.5). New side fence
-- + gate at x=106.2 by the driveway; movable patio set on the slab.
local function buildQuickFencePatio()
	local q = model(world, "QuickFencePatio")
	-- pw-fix4 spread: patio 24x18 (dirt 17.4x14.4 centred, unchanged),
	-- side fence pushed east to x112, props to the corners.
	box(q, 95, 0.26, -35, 24, 0.52, 18, Color3.fromRGB(206, 178, 150), Enum.Material.Concrete, 0,
		{ name = "QuickPatio", collide = true })
	for i = 1, 3 do
		box(q, 83 + i * 6, 0.55, -35, 0.3, 0.06, 18, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
	end
	-- side privacy fence with a gate gap z-31..-36 (gate swings to driveway)
	local fenceC = Color3.fromRGB(188, 182, 170) -- weathered warm grey boards
	for _, seg in ipairs({ { -27.5, 7 }, { -39, 6 } }) do
		box(q, 112, 2.3, seg[1], 0.35, 4.6, seg[2], fenceC, Enum.Material.WoodPlanks, 0,
			{ name = "QuickSideFence", collide = true, shadow = true })
		box(q, 112, 4.75, seg[1], 0.55, 0.35, seg[2], C.woodDark, Enum.Material.Wood, 0, { name = "QuickSideFenceRail" })
		-- crew4: board lines + posts/caps so it reads as built fence,
		-- not a flat slab (matches fenceRun). Lines protrude both
		-- faces; dirt plane sits just proud of them.
		local dark = Color3.new(fenceC.R * 0.58, fenceC.G * 0.58, fenceC.B * 0.58)
		for pz = seg[1] - seg[2] / 2 + 0.95, seg[1] + seg[2] / 2 - 0.5, 1.9 do
			box(q, 112, 2.3, pz, 0.5, 4.6, 0.24, dark, Enum.Material.Wood, 0,
				{ name = "QuickSideFencePlankLine", query = false })
		end
		for _, pz in ipairs({ seg[1] - seg[2] / 2, seg[1] + seg[2] / 2 }) do
			box(q, 112, 2.55, pz, 0.6, 5.1, 0.6, C.woodDark, Enum.Material.Wood, 0,
				{ name = "QuickSideFencePost", collide = true, shadow = true })
			P(q, Vector3.new(0.95, 0.7, 0.95), CFrame.new(112, 5.45, pz),
				C.woodDark, Enum.Material.Wood,
				{ name = "PostCap", mesh = "cone", query = false })
		end
	end
	makeSwingGate(q, 112, -31, 5, 0, -1, fenceC, { 1.2, 2.6, 4.0 }, "Patio side gate",
		"Side gate open - patio this way.")
	-- movable patio set (table, chairs, umbrella) - dirt underneath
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
		"Patio set slid aside - look at the dirt under there!")
	-- Extras props: planters along the fence, storage box, grill
	for _, px in ipairs({ 86, 104 }) do
		box(q, px, 1.0, -27.5, 6, 2.0, 2.2, Color3.fromRGB(150, 84, 56), Enum.Material.Brick, 0,
			{ name = "QuickPlanter", collide = true, shadow = true })
		makeBush(q, px, -27.5, 0.85, true)
	end
	box(q, 109, 1.6, -41, 5, 3.2, 2.6, Color3.fromRGB(110, 130, 110), Enum.Material.Plastic, 0,
		{ name = "QuickStorageBox", collide = true, shadow = true })
	box(q, 109, 3.35, -41, 5.3, 0.3, 2.9, Color3.fromRGB(90, 110, 90), Enum.Material.Plastic, 0,
		{ name = "QuickStorageLid" })
	P(q, Vector3.new(1.6, 2.6, 2.6), CFrame.new(85, 2.6, -41) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "QuickGrill", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for _, off in ipairs({ { -0.9, -0.9 }, { 0.9, -0.9 }, { -0.9, 0.9 }, { 0.9, 0.9 } }) do
		box(q, 85 + off[1], 0.9, -41 + off[2], 0.25, 1.8, 0.25, C.metal, Enum.Material.Metal, 0, { name = "QuickGrillLeg" })
	end
end

-- 4. Food Truck Wash: roadside pad between the shop lot (ends x=-130) and
-- the blue house lot fence (x=-112). Truck faces the road (serving side
-- south, z=-30.5); movable crates at the west end.
local function buildQuickFoodTruck()
	local ox, oz = OFF.x, OFF.z
	local q = model(world, "QuickFoodTruck")
	local cx, cz = -122.5, -34
	box(q, cx, 0.14, cz, 30, 0.28, 24, C.asphalt, Enum.Material.Asphalt, 0, -- pw-fix4 pad spread (dirt pad unchanged)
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
		{ name = "FoodTruckWindshield", transp = 0.35, collide = true })
	box(q, cx + 9.25, 1.6, cz, 0.5, 1.1, 6.4, C.metal, Enum.Material.Metal, 0, { name = "FoodTruckBumper" })
	for _, lz in ipairs({ -2.2, 2.2 }) do
		box(q, cx + 9.2, 2.9, cz + lz, 0.25, 0.8, 1.5, Color3.fromRGB(238, 232, 205), Enum.Material.Glass, 0,
			{ name = "FoodTruckHeadlight" })
	end
	-- wheels + mud flaps + exhaust + propane tank (north side)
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
		box(q, cx - 8.7, 7.2, cz + dz, 0.14, 2.0, 2.2, C.glass, Enum.Material.Glass, 0, { transp = 0.35, collide = true })
	end
	-- Extras: menu board by the serving side + movable crate stack
	box(q, cx + 8.5, 2.4, cz + 6.2, 0.5, 4.8, 0.5, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	sign(q, cx + 8.5, 5.9, cz + 6.2, 4.6, 4.4, 180, "MENU", "taco 3 - burrito 6\nelote 4 - soda 2", Color3.fromRGB(40, 44, 52), C.white)
	local crateParts = { promptAnchor(q, cx - 12.5, 6.4, cz + 5.6, "QuickCratesPrompt") }
	for i = 0, 2 do
		table.insert(crateParts, box(q, cx - 12.5, 1.1 + i * 2.1, cz + 5.6, 3.4, 2.0, 3.4, C.wood,
			Enum.Material.WoodPlanks, i * 13, { name = "QuickCrate", collide = true, shadow = true }))
	end
	makeMovable(q, crateParts, Vector3.new(0, 0, -6), "Slide crates aside", "Supply crates",
		"Crates slid aside - grease trap underneath.")
	-- grease barrel + traffic cone by the rear
	P(q, Vector3.new(3.4, 2.2, 2.2), CFrame.new(cx - 13, 1.7, cz - 5.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(70, 90, 120), Enum.Material.Metal, { name = "GreaseBarrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(q, Vector3.new(1.5, 2.2, 1.5), CFrame.new(cx + 12, 1.1, cz + 10),
		Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, { name = "TrafficCone", mesh = "cone", collide = true, shadow = true })
end

-- 5. Pool Deck Only: community lap pool in the north gap between N3's
-- garage (x<=64) and N4 (x>=77). Deck x65.5..75.5, z-85..-40; entry
-- path z-39..-28 (tree at 74,-36 stays east of the path).
local function buildQuickPoolDeck()
	local offX, offZ = OFF.x, OFF.z
	local q = model(world, "QuickPoolDeck")
	local cx = 70.5
	box(q, 69.5, 0.18, -33.5, 9, 0.36, 11, C.concrete, Enum.Material.Concrete, 0, -- pw-fix4 path widened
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
	local fenceC = Color3.fromRGB(230, 226, 216)
	-- pw-fix4: fence spread x59..82 (was 65..76); warm-white vinyl
	quickRailFence(q, 59, -39, 59, -86, fenceC)
	quickRailFence(q, 82, -39, 82, -86, fenceC)
	quickRailFence(q, 59, -86, 82, -86, fenceC)
	quickRailFence(q, 59, -39, 68, -39, fenceC)
	quickRailFence(q, 73, -39, 82, -39, fenceC)
	makeSwingGate(q, 68, -39, 5, 1, 0, fenceC, { 0.9, 1.9, 2.9 }, "Pool gate",
		"Pool gate open - deck's all yours.")
	for _, px in ipairs({ 66, 75 }) do
		box(q, px, 2.8, -38.6, 0.45, 5.6, 0.45, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	sign(q, cx, 5.6, -38.6, 11, 2.4, 180, "MAPLE POOL", "deck wash wanted", Color3.fromRGB(30, 110, 160), C.white)
	-- movable lounge pair on the north deck end (dirt underneath)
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
		"Chairs wheeled out the gate - algae ring underneath.")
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
		box(q, 62, 1.0, pz, 1.8, 2.0, 4.5, Color3.fromRGB(150, 84, 56), Enum.Material.Brick, 0,
			{ name = "PoolPlanter", collide = true, shadow = true })
		makeBush(q, 62, pz, 0.8, true)
	end
end

-- 6. Equipment Shed + Pad: roadside at the farm edge west of the dirt
-- road (x293..307); crop rows start x330, windmill at (256,44), hay bale
-- at (268,52) -- pad x263..289, z27..47 clears all of them.
local function buildQuickShed()
	local ox, oz = OFF.x, OFF.z
	local q = model(world, "QuickShed")
	local cx, cz = 276, 41
	box(q, cx, 0.16, 37, 36, 0.32, 26, C.concrete, Enum.Material.Concrete, 0, -- pw-fix4 pad spread (dirt pad unchanged)
		{ name = "ShedPad", collide = true })
	for i = 1, 3 do
		box(q, cx - 18 + i * 9, 0.35, 37, 0.3, 0.06, 26, C.concreteDark, Enum.Material.Concrete, 0, { query = false })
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
	box(q, cx - 11, 2.2, 31.5, 6, 0.4, 2.6, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "Workbench", collide = true, shadow = true })
	for _, off in ipairs({ { -2.6, -1 }, { 2.6, -1 }, { -2.6, 1 }, { 2.6, 1 } }) do
		box(q, cx - 11 + off[1], 1.1, 31.5 + off[2], 0.4, 2.2, 0.4, C.woodDark, Enum.Material.Wood, 0,
			{ name = "WorkbenchLeg" })
	end
	for i = 0, 2 do
		P(q, Vector3.new(4.6, 0.16, 0.16), CFrame.new(cx - 13.1 + i * 1.1, 2.3, 29.6) * CFrame.Angles(0, 0, math.rad(90)),
			C.woodDark, Enum.Material.Wood, { name = "ToolHandle", shape = Enum.PartType.Cylinder })
	end
	-- Extras: movable barrels (east pad edge), trough, crate stack
	local barrelParts = { promptAnchor(q, 290.5, 4.6, 33, "QuickBarrelsPrompt") }
	for i, bp in ipairs({ { 290.5, 30.5 }, { 290.5, 33.2 }, { 288.2, 31.8 } }) do
		table.insert(barrelParts, P(q, Vector3.new(3.5, 2.3, 2.3),
			CFrame.new(bp[1], 1.95, bp[2]) * CFrame.Angles(0, 0, math.rad(90)),
			({ Color3.fromRGB(70, 90, 120), Color3.fromRGB(160, 60, 50), Color3.fromRGB(90, 130, 80) })[i],
			Enum.Material.Metal, { name = "EquipBarrel", shape = Enum.PartType.Cylinder, collide = true, shadow = true }))
	end
	makeMovable(q, barrelParts, Vector3.new(0, 0, 7), "Roll barrels aside", "Equipment barrels",
		"Barrels rolled aside - rust rings on the pad.")
	box(q, 262, 1.1, 31, 8, 2.2, 3.2, C.metal, Enum.Material.Metal, 0,
		{ name = "ShedTrough", collide = true, shadow = true })
	box(q, 262, 2.25, 31, 7.4, 0.25, 2.6, Color3.fromRGB(96, 150, 186), Enum.Material.Glass, 0,
		{ name = "ShedTroughWater", transp = 0.3 })
	for i = 0, 1 do
		box(q, 290.8, 1.1 + i * 2.1, 43.5, 3.4, 2.0, 3.4, C.wood, Enum.Material.WoodPlanks, i * 12,
			{ name = "ShedCrate", collide = true, shadow = true })
	end
end

---------------------------------------------------------------- JOBS + DIRT
-- Dirt surfaces per zone. facing "up": w=x extent, h=z extent.
-- "south"/"north": w=x, h=y. "east"/"west": w=z extent, h=y.
-- Zones: Front / Sides / Backyard / Extras (+ Roofline on mansion & farm).
local W = {
	drive = { mud = 0.5, oil = 0.3, algae = 0.2 },
	walk = { mud = 0.55, algae = 0.45 },
	frontWall = { algae = 0.45, mud = 0.4, rust = 0.15 },
	garageDoor = { oil = 0.35, rust = 0.3, mud = 0.35 },
	sideWall = { algae = 0.6, mud = 0.4 },
	backWall = { algae = 0.65, mud = 0.35 },
	patio = { mud = 0.55, algae = 0.45 },
	fence = { algae = 0.7, mud = 0.3 },
	shed = { algae = 0.5, rust = 0.25, mud = 0.25 },
	upper = { algae = 0.55, rust = 0.25, mud = 0.2 },
	flat = { mud = 0.6, algae = 0.25, oil = 0.15 },
	roof = { algae = 0.6, mud = 0.3, rust = 0.1 }, -- shingle algae streaks
	-- v4.1 quick-job mixes
	vehicle = { oil = 0.4, rust = 0.3, mud = 0.3 }, -- coupe: oil/rust matchup
	play = { mud = 0.55, algae = 0.45 },
	grease = { oil = 0.35, mud = 0.45, rust = 0.2 }, -- food truck
	deck = { algae = 0.55, mud = 0.45 },
}
-- tilt (optional, facing "up" only): { deg = pitch around world X for the
-- patch part, upZ = world-Z sign toward the ridge }. v offsets run up-slope.
local function S(zone, c, w, h, facing, weights, spacing, tilt)
	return { zone = zone, c = c, w = w, h = h, facing = facing, weights = weights, spacing = spacing, tilt = tilt }
end
-- pw-fix4: gapped fences (rail / picket) must not carry one big dirt
-- rectangle -- the mask floated across the gaps. F() marks a fence
-- run; the expansion pass after JOB_DEFS replaces it with segmented
-- strips that sit only on solid geometry: one strip per rail
-- (quickRailFence rails y1.1/2.5/3.3; picket rails y1.5/3.4) plus,
-- for pickets, one vertical strip per picket at its exact x.
-- Strip spacing is raised so dirt-node count (finish % / wash time)
-- stays approx the old rectangle's. Solid privacy/estate fences
-- keep plain S() rectangles (their panels are solid).
function CONFIG.F(zone, c, len, facing, weights, kind, picketFirst) -- on CONFIG: 200-local cap
	local surf = S(zone, c, len, kind == "picket" and 3.8 or 2.6, facing, weights, 2.1)
	surf.fenceSeg = kind
	surf.picketFirst = picketFirst -- picket: first picket offset from centre (exact makeFence x)
	return surf
end

-- Full-property surfaces for a job house, generated from its lot spec so
-- dirt always matches the built geometry. RETUNE: roughly double the v4
-- area (~2,900 -> ~5,600-6,000 sq studs) with real surfaces -- full-height
-- walls, both roof slopes, garage roof, fence inside AND outside faces,
-- driveway apron + sidewalk + curb, shed walls+roof, kind extras. Spacing
-- stays 1.95; dirt HP unchanged. Roof access: scaffold -> roof prompt.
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
		-- front roof slope (algae shingles; scaffold/roof prompt access)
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
		S("Sides", C(aFree + gs * 0.24, 2.2, 21), 20, 3.2, freeFace, W.fence), -- crew4: dirt plane tight to panel face (was 0.3, floated at angles)
		S("Sides", C(aGarage - gs * 0.24, 2.2, 17), 28, 3.2, garageFace, W.fence),
		S("Sides", C(aFree - gs * 0.24, 2.2, -17), 34, 3.2, freeFace, W.fence),
		S("Sides", C(aGarage + gs * 0.24, 2.2, -17), 34, 3.2, garageFace, W.fence),
		-- BACKYARD: full back wall, back roof slope, patio, garage back
		-- wall, retaining wall, back + side fences inside AND outside
		S("Backyard", C(0, 7.4, -spec.d / 2 - 0.3), 29, 12.4, backFace, W.backWall),
		S("Backyard", C(0, 17.8, -7.05), 30, 10.5, "up", W.roof, nil, { deg = -fz * 25.6, upZ = fz }),
		S("Backyard", C(pat.a, 0.7, pat.b), pat.w - 1, pat.h - 1, "up", W.patio),
		S("Backyard", C(gs * 23.5, 5.2, -10.3), 16, 8.6, backFace, W.sideWall),
		S("Backyard", C(gs * 6, 1.0, -34.0), 44, 1.7, frontFace, W.shed, 1.5),
		S("Backyard", C(gs * 6, 2.2, -35.76), 54, 3.2, frontFace, W.fence),
		S("Backyard", C(gs * 6, 2.2, -36.24), 54, 3.2, backFace, W.fence),
		S("Backyard", C(aFree + gs * 0.24, 2.2, -17), 34, 3.2, garageFace, W.fence),
		S("Backyard", C(aGarage - gs * 0.24, 2.2, -17), 34, 3.2, freeFace, W.fence),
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
	-- dirt floats across the openings.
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
	frontSegments("Front", 2.2, 31.76, 3.2, backFace, W.fence, nil, fenceGaps)
	frontSegments("Front", 2.2, 32.24, 3.2, frontFace, W.fence, nil, fenceGaps)
	local walkGaps = { { doorA - 2.4, doorA + 2.4 }, { driveA - 7, driveA + 7 } }
	frontSegments("Front", 0.52, 41.5, 5.2, "up", W.walk, nil, walkGaps)
	frontSegments("Front", 0.8, 45.4, 1.1, "up", W.walk, 1.3, walkGaps)
	if spec.porch then
		table.insert(surfs, S("Front", C(-gs * 3.75, 1.44, spec.d / 2 + 3.2), 17.6, 5.6, "up", W.patio))
	else
		table.insert(surfs, S("Front", C(doorA, 0.74, 16.5), 14, 5.5, "up", W.patio))
	end
	-- v9 interiors: garage lean-to bay floor + tool-wall panel +
	-- patio-room side deck strip (geometry in buildHouseInteriorV9)
	table.insert(surfs, S("Extras", C(gs * 23.5, 0.72, -16), 15.5, 9.5, "up", W.drive, 1.9))
	table.insert(surfs, S("Extras", C(gs * 23.5, 3.6, -11.05), 12, 3.8, backFace, W.shed, 1.7))
	table.insert(surfs, S("Extras", C(pat.a + gs * (pat.w / 2 + 2.2), 0.76, pat.b), 4.2, pat.h - 1.2, "up", W.patio, 1.7))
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
	return surfs
end

local JOB_DEFS = {
	{ id = "maple_house", tier = "big", name = "Maple House - Whole Property", level = 1, pay = 1400, gearFactor = 1.0,
		sizeLabel = "Full house", signPos = { -104, 20 }, signYaw = 0,
		bonusText = "Homeowner bonus: get the Extras (dog house, garden beds, bird bath, shed, mailbox, garage bay + patio deck) 80% clean for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.maple) },
	{ id = "blue_house", tier = "big", name = "Blue House - Whole Property", level = 2, pay = 1700, gearFactor = 1.0,
		sizeLabel = "Full house", signPos = { -72, -20 }, signYaw = 180,
		bonusText = "Homeowner bonus: get the Extras (trampoline, backboard, shed + shed roof, mailbox) 80% clean for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.blue) },
	{ id = "brick_pool", tier = "big", name = "Brick House & Pool", level = 4, pay = 2100, gearFactor = 1.0,
		sizeLabel = "Full house + pool", signPos = { -44, 20 }, signYaw = 0,
		bonusText = "Homeowner bonus: get the Extras (pool coping, diving board, shed + shed roof, mailbox) 80% clean for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.brick) },
	{ id = "green_cars", tier = "big", name = "Green House & Two Cars", level = 5, pay = 2400, gearFactor = 1.0,
		sizeLabel = "Full house + cars", signPos = { 5, -20 }, signYaw = 180,
		bonusText = "Homeowner bonus: get the Extras (both cars, bird bath, shed + shed roof, mailbox) 80% clean for +15% pay!",
		surfaces = houseSurfaces(LOT_SPECS.green) },
	{ id = "mansion_estate", tier = "big", name = "Mansion Estate", level = 7, pay = 6000, gearFactor = 1.44,
		sizeLabel = "Estate", signPos = { 128, 20 }, signYaw = 0,
		bonusText = "Estate bonus: get the Extras (fountain, gazebo, coping, mailbox, conservatory + carriage bay) 80% clean for +15% pay!",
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
			S("Backyard", { 145, 3, 111.74 }, 68, 5, "north", W.fence, 2.25),
			S("Backyard", { 181.74, 3, 82 }, 52, 5, "west", W.fence, 2.25),
			S("Backyard", { 108.26, 3, 98 }, 24, 5, "east", W.fence, 2.25), -- z86..110, gate gap 78..84 excluded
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
			S("Backyard", { 145, 2.8, 112.26 }, 68, 4.4, "south", W.fence, 2.25),
			S("Sides", { 182.26, 2.8, 73 }, 78, 4.4, "east", W.fence, 2.25),
			S("Sides", { 107.74, 2.8, 98 }, 24, 4.4, "west", W.fence, 2.25), -- z86..110 only; was 68..112 across the gate
			S("Front", { 143, 0.52, 16.5 }, 29, 5.2, "up", W.walk, 2.25),
			S("Front", { 172, 0.52, 16.5 }, 19.6, 5.2, "up", W.walk, 2.25),
			S("Front", { 143, 0.8, 12.6 }, 29, 1.1, "up", W.walk, 1.3),
			S("Front", { 172, 0.8, 12.6 }, 19.6, 1.1, "up", W.walk, 1.3),
			S("Extras", { 151, 1.2, 22.6 }, 12, 1.4, "north", W.backWall, 1.3),
			-- v9 conservatory floor + carriage bay floor (interiors)
			S("Extras", { 163, 0.95, 82 }, 13.5, 11.5, "up", W.patio, 1.9),
			S("Extras", { 110, 0.72, 50 }, 11.5, 11.5, "up", W.drive, 1.9),
			-- roof slopes + gables + garage roof (estate scaffold roof prompt)
			S("Roofline", { 150, 25.8, 52.1 }, 38, 12, "up", W.roof, 2.25, { deg = -28.5, upZ = 1 }),
			S("Roofline", { 150, 25.8, 67.9 }, 38, 12, "up", W.roof, 2.25, { deg = 28.5, upZ = -1 }),
			S("Roofline", { 170.3, 22.8, 60 }, 17, 3.6, "east", W.upper, 1.8),
			S("Roofline", { 129.7, 22.8, 60 }, 17, 3.6, "west", W.upper, 1.8),
			S("Sides", { 121.5, 12.05, 59 }, 16, 24, "up", W.roof, 2.25),
		} },
	{ id = "storefront_plaza", tier = "big", name = "Maple Mart Plaza", level = 9, pay = 7200, gearFactor = 1.28,
		sizeLabel = "Plaza", signPos = { 126, -18 }, signYaw = 180,
		bonusText = "Manager bonus: get the Extras (dumpsters, crates, cart corral, menu board, fascia, stockroom bay) 80% clean for +15% pay!",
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
			-- v9 stockroom lean-to bay floor (interior)
			S("Extras", { 166, 0.72, -84.5 }, 16, 9, "up", W.flat, 1.9),
			-- retune: rear service yard, dumpster enclosure both faces,
			-- drive-thru canopy, sidewalk/curb, flat roof + parapet
			S("Backyard", { 152, 0.4, -89 }, 56, 13, "up", W.flat, 2.25),
			S("Backyard", { 140, 3.9, -73.5 }, 16, 1.2, "up", W.flat, 1.5),
			S("Sides", { 117.24, 2.4, -56 }, 20, 4.4, "west", W.fence, 2.25),
			S("Sides", { 118.76, 2.4, -56 }, 20, 4.4, "east", W.fence, 2.25),
			S("Sides", { 125, 2.4, -66.26 }, 15, 4.4, "north", W.fence, 2.25),
			S("Sides", { 125, 2.4, -65.74 }, 15, 4.4, "south", W.fence, 2.25),
			S("Sides", { 121, 2.4, -45.74 }, 7, 4.4, "south", W.fence, 2.25),
			S("Sides", { 121, 2.4, -46.26 }, 7, 4.4, "north", W.fence, 2.25),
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
	{ id = "farm", tier = "big", name = "Sunny Acres Farm", level = 11, pay = 9000, gearFactor = 1.32,
		sizeLabel = "Farm", signPos = { 292, 52 }, signYaw = 0,
		bonusText = "Farmer bonus: get the Extras (tractor, hay pad, trough, coop, mailbox) 80% clean for +15% pay!",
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
			-- v9 equipment lean-to bay floor (interior)
			S("Extras", { 338, 0.72, 111 }, 13, 11, "up", W.drive, 1.9),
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
	-- Appended AFTER the big defs on purpose: dirt specs seed by job order,
	-- so big-job dirt (and saved cleaned indices) are bit-identical to v4.
	-- Quick jobs: finish 80%, bonus request at 40%, estZoneMinutes 0.35
	-- (compact sites, less zone-to-zone walking than a whole property).
	-- Dirt spacing 2.1 to hold the part budget. Gear assumed = starter.
	{ id = "quick_car_detail", name = "Car Detail - Yellow Coupe", level = 1, pay = 180, gearFactor = 0.68,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick detail", signPos = { 65, -19 }, signYaw = 180,
		bonusText = "Owner bonus: get the Extras (bins pad, mailbox, hoop backboard, detail cart) 80% clean for +15% pay!",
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
			S("Extras", { 46.5, 0.46, -25.8 }, 4, 7.6, "up", W.drive, 2.1),
			S("Extras", { 44, 3.5, -18.7 }, 2.4, 1.8, "south", W.shed, 1.2),
			S("Extras", { 61, 12.6, -38.25 }, 5.4, 3.6, "south", W.upper, 2.1),
			S("Extras", { 66.5, 3.35, -36.5 }, 2.7, 3.7, "up", W.shed, 1.4),
		} },
	{ id = "quick_playground", name = "Playground Cleanup", level = 1, pay = 200, gearFactor = 1.17,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick cleanup", signPos = { 53.5, 25 }, signYaw = 0,
		bonusText = "Parent bonus: get the Extras (entry path, picnic table, benches) 80% clean for +15% pay!",
		surfaces = {
			-- Playset: rubber mat, fence inside faces, slide chute/platform/
			-- canopy, swing seats, climber top grid
			S("Playset", { 54, 0.55, 60 }, 10.5, 37, "up", W.play, 2.1),
			CONFIG.F("Playset", { 42.18, 1.9, 60 }, 36, "east", W.fence, "rail"),
			CONFIG.F("Playset", { 65.82, 1.9, 60 }, 36, "west", W.fence, "rail"),
			CONFIG.F("Playset", { 54, 1.9, 78.82 }, 22, "north", W.fence, "rail"),
			CONFIG.F("Playset", { 46.75, 1.9, 41.18 }, 8, "south", W.fence, "rail"),
			CONFIG.F("Playset", { 61.25, 1.9, 41.18 }, 8, "south", W.fence, "rail"),
			S("Playset", { 52.5, 3.15, 53 }, 2.4, 7.2, "up", W.play, 2.1, { deg = 32, upZ = -1 }),
			S("Playset", { 52.5, 5.65, 46.5 }, 5.6, 5.6, "up", W.play, 2.1),
			S("Playset", { 52.5, 10.0, 46.5 }, 6.6, 6.6, "up", W.roof, 2.1),
			S("Playset", { 51.8, 2.55, 63 }, 2.1, 1.0, "up", W.play, 1.2),
			S("Playset", { 56.2, 2.55, 63 }, 2.1, 1.0, "up", W.play, 1.2),
			S("Playset", { 54, 5.6, 73.5 }, 7.4, 6.8, "up", W.play, 2.1),
			-- Extras: entry path (picnic table slides off it), table + benches
			S("Extras", { 54, 0.42, 34.5 }, 8.6, 12.4, "up", W.walk, 2.1),
			S("Extras", { 45.5, 2.55, 34.5 }, 4.8, 2.4, "up", W.patio, 2.1),
			S("Extras", { 62.5, 1.65, 31.5 }, 1.6, 5.0, "up", W.patio, 2.1),
			S("Extras", { 62.5, 1.65, 37.5 }, 1.6, 5.0, "up", W.patio, 2.1),
		} },
	{ id = "quick_fence_patio", name = "Fence Line + Patio", level = 2, pay = 210, gearFactor = 1.10,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick fence + patio", signPos = { 96, -18.5 }, signYaw = 180,
		bonusText = "Homeowner bonus: get the Extras (planters, storage box, grill) 80% clean for +15% pay!",
		surfaces = {
			-- Fence: deco picket fence BOTH faces, new side fence both
			-- faces, patio slab, sidewalk strip in front of the fence
			CONFIG.F("Fence", { 92, 2.2, -23.82 }, 37, "south", W.fence, "picket", -17.9),
			CONFIG.F("Fence", { 92, 2.2, -24.18 }, 37, "north", W.fence, "picket", -17.9),
			S("Fence", { 111.77, 2.3, -27.5 }, 7, 3.8, "west", W.fence, 2.1),
			S("Fence", { 112.23, 2.3, -27.5 }, 7, 3.8, "east", W.fence, 2.1),
			S("Fence", { 111.77, 2.3, -39 }, 6, 3.8, "west", W.fence, 2.1),
			S("Fence", { 112.23, 2.3, -39 }, 6, 3.8, "east", W.fence, 2.1),
			S("Fence", { 97, 0.58, -33.5 }, 17.4, 14.4, "up", W.patio, 2.1),
			S("Fence", { 92, 0.52, -16.5 }, 27, 5.2, "up", W.walk, 2.1),
			-- Extras: planter fronts, storage box top/front, grill top
			S("Extras", { 86, 1.0, -26.25 }, 5.8, 1.8, "south", W.shed, 2.1),
			S("Extras", { 104, 1.0, -26.25 }, 5.8, 1.8, "south", W.shed, 2.1),
			S("Extras", { 109, 3.6, -41 }, 5.1, 2.7, "up", W.shed, 2.1),
			S("Extras", { 109, 1.6, -39.55 }, 4.8, 3.0, "south", W.shed, 2.1),
			S("Extras", { 85, 3.55, -41 }, 2.4, 2.4, "up", W.garageDoor, 1.4),
		} },
	{ id = "quick_food_truck", name = "Food Truck Wash", level = 3, pay = 300, gearFactor = 0.51,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick truck wash", signPos = { -118, -22 }, signYaw = 180,
		bonusText = "Owner bonus: get the Extras (menu board, crates pad, awning, grease barrel) 80% clean for +15% pay!",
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
			S("Extras", { -114, 5.9, -27.55 }, 4.4, 4.2, "south", W.upper, 2.1),
			S("Extras", { -135, 0.4, -28.4 }, 4.2, 4.2, "up", W.grease, 2.1),
			S("Extras", { -125, 9.0, -29.4 }, 9.6, 3.0, "up", W.grease, 2.1),
			S("Extras", { -135.5, 3.55, -39.4 }, 2.0, 2.0, "up", W.grease, 1.2),
		} },
	{ id = "quick_pool_deck", name = "Pool Deck Only", level = 4, pay = 280, gearFactor = 1.18,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick deck wash", signPos = { 67, -26 }, signYaw = 180,
		bonusText = "Manager bonus: get the Extras (entry path, lounge chairs, umbrella, shower wall) 80% clean for +15% pay!",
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
			CONFIG.F("Deck", { 59.18, 1.9, -62.5 }, 45, "east", W.fence, "rail"),
			CONFIG.F("Deck", { 81.82, 1.9, -62.5 }, 45, "west", W.fence, "rail"),
			CONFIG.F("Deck", { 70.5, 1.9, -85.82 }, 21, "north", W.fence, "rail"),
			CONFIG.F("Deck", { 63.5, 1.9, -38.18 }, 7.5, "south", W.fence, "rail"),
			CONFIG.F("Deck", { 77.5, 1.9, -38.18 }, 7.5, "south", W.fence, "rail"),
			-- Extras: entry path, lounge tops, umbrella, shower wall face
			S("Extras", { 69.5, 0.42, -33.5 }, 6.1, 10.4, "up", W.walk, 2.1),
			S("Extras", { 68.1, 1.35, -42.5 }, 2.3, 5.4, "up", W.patio, 2.1),
			S("Extras", { 72.9, 1.35, -42.5 }, 2.3, 5.4, "up", W.patio, 2.1),
			S("Extras", { 74.6, 10.2, -82.5 }, 7.5, 7.5, "up", W.roof, 2.1),
			S("Extras", { 67.35, 3.4, -83.5 }, 6.4, 1.5, "east", W.backWall, 2.1),
		} },
	{ id = "quick_shed_pad", name = "Equipment Shed + Pad", level = 6, pay = 460, gearFactor = 0.89,
		tier = "quick", finishPct = 80, bonusAtPct = 40, estZoneMinutes = 0.35,
		sizeLabel = "Quick shed + pad", signPos = { 276, 22 }, signYaw = 0,
		bonusText = "Farmer bonus: get the Extras (barrels pad, trough, crates, workbench) 80% clean for +15% pay!",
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
			S("Extras", { 289.8, 0.42, 31.8 }, 5.4, 5.4, "up", W.drive, 2.1),
			S("Extras", { 262, 2.45, 31 }, 7.6, 2.9, "up", W.backWall, 2.1),
			S("Extras", { 290.8, 3.35, 43.5 }, 3.2, 3.2, "up", W.shed, 1.6),
			S("Extras", { 265, 2.5, 31.5 }, 5.8, 2.4, "up", W.patio, 2.1),
		} },
}

-- pw-fix4 fence-dirt expansion (see CONFIG.F above): segmented
-- rail/picket strips, no dirt in the gaps. Runs once at load,
-- before templates build dirt specs, so DirtInit sends only strips.
do -- do-block: expansion locals must not eat the 200-local budget
for _, def in ipairs(JOB_DEFS) do
	local expanded = {}
	for _, surf in ipairs(def.surfaces) do
		if surf.fenceSeg == "rail" then
			-- EXACT clip: strip height = board height. Rails are
			-- real 0.62-tall boards now (quickRailFence y1.1/2.5/3.3);
			-- the old 0.6 strip on a 0.3 rail left a translucent dirt
			-- halo floating in every gap (Bobby Jan 1 screenshot) --
			-- mask part is w x h, so any overhang IS a sheet across
			-- the opening. Rows stay 1 so cell count/order unchanged.
			for _, rail in ipairs({ { 1.1, 0.62 }, { 2.5, 0.62 }, { 3.3, 0.62 } }) do
				table.insert(expanded, S(surf.zone, { surf.c[1], rail[1], surf.c[3] },
					surf.w, rail[2], surf.facing, surf.weights, 4.0))
			end
		elseif surf.fenceSeg == "picket" then
			-- picket rails are 0.62-tall boards (makeFence y1.5/3.4).
			for _, rail in ipairs({ { 1.5, 0.62 }, { 3.4, 0.62 } }) do
				table.insert(expanded, S(surf.zone, { surf.c[1], rail[1], surf.c[3] },
					surf.w, rail[2], surf.facing, surf.weights, 3.2))
			end
			local off = surf.picketFirst or (-surf.w / 2 + 1.1)
			while off <= surf.w / 2 - 0.4 do
				-- picket is 0.85 wide, y0..4.4: strip 0.85 x 3.6 sits
				-- wholly on the board (was 0.95 wide = 0.05 halo/side).
				table.insert(expanded, S(surf.zone, { surf.c[1] + off, 2.2, surf.c[3] },
					0.85, 3.6, surf.facing, surf.weights, 4.4))
				off += 2.1 -- makeFence picket pitch
			end
		else
			table.insert(expanded, surf)
		end
	end
	def.surfaces = expanded
end
end

local jobs = {}       -- id -> job runtime table
local jobOrder = {}


---------------------------------------------------------------- JOB TEMPLATES + PRIVATE SITES (v6)
-- jobs[id] is now a TEMPLATE (surfaces, dirt specs, stats). A player's
-- active job is an INSTANCE cloned from the template with its own
-- dirt parts, built on demand in a far-away slot and torn down on
-- finish/leave/quit. Dirt specs are generated once per template with
-- the identical seeded RNG sequence v5 used in buildDirt (same call
-- order incl. the yaw roll), so patch order/count/types/hp are
-- bit-identical and saved cleaned indices stay valid:
-- SaveSurfaceVersion stays 2, same DataStore. Instances only
-- TRANSLATE spec positions by (slotCenter - templateCenter).
local jobs = {}       -- id -> template
local jobOrder = {}   -- templates in def order (enabled tiers only)

local function pickDirtType(weights, r)
	local acc = 0
	for _, t in ipairs({ "mud", "algae", "oil", "rust" }) do
		acc += weights[t] or 0
		if r <= acc then return t end
	end
	return "mud"
end

local ZONE_ORDER = { "Front", "Sides", "Backyard",
	"Vehicle", "Playset", "Fence", "Truck", "Deck", "Shed",
	"Extras", "Roofline" }

-- v7 fine-cell dirt generation. Cells ~0.95 pitch (surf.spacing is the
-- v6 patch spacing; halved here, clamped for tiny surfaces). Density is
-- blotchy (coarse value-noise), heavier at edges/corners, streaked on
-- walls, tire-track bands on oil-bearing flats; type choice is regional
-- so mud/algae/oil/rust form patches, not confetti. Deterministic seed.
local function dirtNoise(x, y, seed)
	local h = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
	return h - math.floor(h)
end
local function buildDirtSpecs(job, seedIndex)
	job.dirtSpecs = {}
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
				local blotch = dirtNoise(math.floor((u0 + surf.w / 2) / 4.5), math.floor((v0 + surf.h / 2) / 4.5), si * 7 + seedIndex)
				local edge = math.max(math.abs(u0) / (surf.w / 2 + 0.01), math.abs(v0) / (surf.h / 2 + 0.01))
				local streak = 0
				if surf.facing ~= "up" then
					streak = math.max(0, math.sin(u0 * 1.7 + si * 2.3)) ^ 3 -- drip columns
				end
				local keepP = 0.36 + blotch * 0.44 + math.max(0, edge - 0.78) * 0.55 + streak * 0.18
				if jrng:NextNumber() < keepP then
					local u = u0 + jrng:NextNumber(-0.22, 0.22) * cw
					local v = v0 + jrng:NextNumber(-0.22, 0.22) * ch
					-- regional type: blotch-biased roll; tire tracks force oil
					local roll = math.clamp(blotch * 0.55 + jrng:NextNumber() * 0.45, 0, 0.999)
					local dtype = pickDirtType(surf.weights, roll)
					if surf.facing == "up" and (surf.weights.oil or 0) >= 0.25
						and math.abs(math.abs(u) - surf.w * 0.24) < 1.1 and jrng:NextNumber() < 0.65 then
						dtype = "oil" -- tire-track bands down driveways/lots
					end
					if streak > 0.55 and jrng:NextNumber() < 0.5 and (surf.weights.rust or surf.weights.algae) then
						dtype = (surf.weights.rust or 0) > 0.12 and "rust" or "algae"
					end
					local def = DIRT_TYPES[dtype]
					-- irregular cell footprint per type (never a uniform square)
					local s = pitch * jrng:NextNumber(0.78, 1.18)
					local s2 = s * jrng:NextNumber(0.62, 1.25)
					if dtype == "algae" then s *= 1.18; s2 *= 1.1 -- film spreads
					elseif dtype == "oil" then s *= 1.12; s2 *= 0.72 -- puddle ellipse
					elseif dtype == "rust" and surf.facing ~= "up" then s *= 0.55; s2 *= 1.9 -- drip streak
					elseif dtype == "mud" then s2 *= jrng:NextNumber(0.8, 1.3) end -- clumps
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
					table.insert(job.dirtSpecs, {
						pos = pos, size = size, color = color, rot = rot,
						dtype = dtype, hp = hp, facing = surf.facing,
						zone = surf.zone, tiltDeg = surf.tilt and surf.tilt.deg or nil,
						surfIndex = si, u = u, v = v,
					})
				end
			end
		end
	end
	job.dirtTotal = #job.dirtSpecs
	local zoneCount = 0
	for _ in pairs(job.zoneTotal) do zoneCount += 1 end
	job.estMinutes = math.floor((job.area / (180 * (job.gearFactor or 1)) + zoneCount * (job.estZoneMinutes or 0.7)) * 2 + 0.5) / 2
end

-- pw-fix4: quick bounds expanded 150x136 -> 210x196 (same centres):
-- bigger lawn/hedge/deco spread around each quick property; dirt
-- surfaces/sizes unchanged except fence segmentation + moved props.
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
		hint = "Whole property, please - driveway, both sides, backyard, the lot! Gate's on the east side, spigot's on the back wall. Mind the dog house, he earned that mud. Garage bay and screened patio count too!" },
	blue_house = { bounds = { -185, -102, -5, 78 }, frontDir = 1, streetZ = 0,
		entry = { -76, -16 }, ownerPos = { -100, -42 },
		hint = "Kids tracked mud over the court and trampoline all summer. Scaffold's on the west wall for the upper siding, spigot out back." },
	brick_pool = { bounds = { -125, -78, 55, 102 }, frontDir = -1, streetZ = 0,
		entry = { -40, 16 }, ownerPos = { -40, 42 },
		hint = "Pool party Saturday! Deck, coping and diving board need to sparkle. Slide the patio set - you will see why." },
	green_cars = { bounds = { -125, -102, 55, 78 }, frontDir = 1, streetZ = 0,
		entry = { 0, -16 }, ownerPos = { -40, -42 },
		hint = "Both cars too, please - and go gentle on the greenhouse glass. Bird bath out front is my pride and joy." },
	mansion_estate = { bounds = { 55, -78, 235, 122 }, frontDir = -1, streetZ = 0,
		entry = { 132, 16 }, ownerPos = { 138, 36 },
		hint = "The whole estate, darling - motor court, terrace, pool, gazebo, and the roofline. Scaffold is on the east wall. Conservatory and carriage bay too, darling." },
	storefront_plaza = { bounds = { 60, -106, 240, 78 }, frontDir = 1, streetZ = 0,
		entry = { 130, -16 }, ownerPos = { 140, -36 },
		hint = "Lot, glass, drive-thru, dumpster pad, back alley - the health inspector comes Monday. Ladder by the fascia, spigot out back. Stockroom bay round the back!" },
	farm = { bounds = { 210, -44, 390, 162 }, frontDir = -1, streetZ = 30,
		entry = { 296, 48 }, ownerPos = { 296, 74 },
		hint = "Barn, silo, farmhouse, pens, tractor - whole farm, friend. Roll the hay bales aside and check under them. Spigot's on the barn. Equipment bay east of the barn counts!" },
	quick_car_detail = { bounds = { -50, -88, 160, 108 }, frontDir = 1, streetZ = 0,
		entry = { 62, -16 }, ownerPos = { 62, -22 },
		hint = "She's my baby - coupe, driveway pad, the lot. Slide the bins, there's oil under there. Jet nozzle loves this stuff." },
	quick_playground = { bounds = { -51, -88, 159, 122 }, frontDir = -1, streetZ = 10,
		entry = { 54, 30 }, ownerPos = { 58, 36 },
		hint = "Playset, mat, fences, slide - kids are back Monday. Slide the picnic table off the entry path, please." },
	quick_fence_patio = { bounds = { -13, -88, 197, 108 }, frontDir = 1, streetZ = 0,
		entry = { 92, -16 }, ownerPos = { 90, -29 },
		hint = "Fence both faces and the patio. Side gate swings open - planters and grill are the extras." },
	quick_food_truck = { bounds = { -227, -88, -17, 108 }, frontDir = 1, streetZ = 0,
		entry = { -118, -18 }, ownerPos = { -114, -27 },
		hint = "Grease everywhere, friend. Both faces, roof, rear doors. Slide the crates - pad underneath is nasty." },
	quick_pool_deck = { bounds = { -34, -128, 176, 98 }, frontDir = 1, streetZ = -8,
		entry = { 69.5, -30 }, ownerPos = { 73, -36 },
		hint = "Deck ring, coping, inner walls, fence faces. Wheel the lounge chairs out the gate - algae underneath." },
	quick_shed_pad = { bounds = { 171, -102, 381, 92 }, frontDir = -1, streetZ = 4,
		entry = { 276, 20 }, ownerPos = { 284, 28 },
		hint = "Shed walls, both roof slopes, and the pad. Roll the barrels aside and check under them." },
}

for _, def in ipairs(JOB_DEFS) do
	-- Tier removal gate: a disabled tier's templates build nothing.
	if CONFIG.EnabledTiers[def.tier or "big"] then
		local job = {
			id = def.id, name = def.name, level = def.level, pay = def.pay, surfaces = def.surfaces,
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
		buildDirtSpecs(job, #jobOrder)
		local zoneParts = {}
		for _, zone in ipairs(ZONE_ORDER) do
			if job.zoneTotal[zone] then
				table.insert(zoneParts, zone .. ":" .. job.zoneTotal[zone])
			end
		end
		print(string.format("JOBSTATS %s patches=%d area=%d zones=%s",
			job.id, job.dirtTotal, math.floor(job.area + 0.5), table.concat(zoneParts, ",")))
	end
end

local function jobPct(job)
	if job.dirtTotal == 0 then return 100 end
	return math.floor((1 - job.dirtLeft / job.dirtTotal) * 1000) / 10
end

local function zonePct(job, zone)
	local total = job.zoneTotal[zone] or 0
	if total == 0 then return 100 end
	return math.floor((1 - (job.zoneLeft[zone] or 0) / total) * 1000) / 10
end

-- fromPos (optional, world Vector3): each unfinished zone also
-- carries pos = its NEAREST remaining dirt cell to that point.
-- The client trail/objective already prefers zones[].pos over its
-- mask-centroid guess, so arrows aim at real nearest unfinished
-- dirt (not a surface centre that may already be clean / behind a
-- fence). One pass over dirt cells; done zones (>=95%, the client
-- checklist rule) carry no pos so the trail moves on.
local function jobZones(job, fromPos)
	local nearest = nil
	if fromPos and job.dirt then
		-- PW round 12 perf: this ran a full dirt scan (up to ~4.6k
		-- cells on a BIG site) inside EVERY sendState -- and spray
		-- sendStates fire up to 10x/sec while killing, per member.
		-- Cache the per-zone nearest CELL: dirt only ever dies, so
		-- while the cached cell is alive it stays the nearest alive
		-- cell for that origin (killing other cells cannot make a
		-- farther cell nearer). Rescan only when a cached cell died
		-- (or a zone gained its first cache entry) or the player
		-- moved >6 studs from the cache origin (trail re-aims).
		-- pos is therefore always a real remaining dirt cell, at
		-- most a few studs off strict-nearest mid-sweep.
		-- Keep up to 4 origin caches, not one: co-op sendStates
		-- alternate between two members standing far apart, and a
		-- single-entry cache thrashed -- every payload rescanned
		-- all ~4.6k cells because the other member's origin had
		-- just evicted this one's. Solo still hits entry 1.
		local caches = job._zonesNearestList
		if not caches then caches = {} job._zonesNearestList = caches end
		local cache = nil
		for _, c in ipairs(caches) do
			if (fromPos - c.origin).Magnitude <= 6 then
				local alive = true
				for zone in pairs(job.zoneTotal) do
					local cell = c.cells[zone]
					if (job.zoneLeft[zone] or 0) > 0
						and (not cell or cell.hp <= 0) then
						alive = false
						break
					end
				end
				if alive then cache = c break end
			end
		end
		if cache then
			nearest = {}
			for zone, cell in pairs(cache.cells) do
				if cell.hp > 0 then
					nearest[zone] = { x = cell.pos.X, y = cell.pos.Y, z = cell.pos.Z }
				end
			end
		else
			nearest = {}
			local cells = {}
			for _, cell in ipairs(job.dirt) do
				if cell.hp > 0 then
					-- 3D distance: XZ-only aimed the trail at roof dirt
					-- directly overhead instead of reachable ground dirt
					-- a few studs away (scaffold/roof players still win:
					-- their Y is already up there).
					local dx, dy, dz = cell.pos.X - fromPos.X, cell.pos.Y - fromPos.Y, cell.pos.Z - fromPos.Z
					local d2 = dx * dx + dy * dy + dz * dz
					local cur = nearest[cell.zone]
					if not cur or d2 < cur.d2 then
						nearest[cell.zone] = { d2 = d2, x = cell.pos.X, y = cell.pos.Y, z = cell.pos.Z }
						cells[cell.zone] = cell
					end
				end
			end
			table.insert(caches, 1, { origin = fromPos, cells = cells })
			while #caches > 4 do table.remove(caches) end
		end
	end
	local zones = {}
	for _, zone in ipairs(ZONE_ORDER) do
		if job.zoneTotal[zone] then
			local pct = zonePct(job, zone)
			local near = nearest and nearest[zone] or nil
			table.insert(zones, {
				name = zone, pct = pct,
				-- checklist rule, labelled: done = checked off at
				-- ZoneDonePct, which is NOT the clean-enough finish
				done = pct >= CONFIG.ZoneDonePct, donePct = CONFIG.ZoneDonePct,
				left = job.zoneLeft[zone] or 0, total = job.zoneTotal[zone],
				-- always send the nearest remaining dirt, even in a
				-- >=95% zone: hunting the last % for tip/100% still
				-- needs a trail target (client gate is separate).
				-- y rides along (round 9): the server pick above is
				-- already 3D, but dropping y forced the client's
				-- cross-zone pick back to XZ-only, so roof dirt
				-- overhead could outrank reachable ground dirt in
				-- another zone. Additive field; old clients ignore it.
				pos = near and { x = near.x, y = near.y, z = near.z } or nil,
			})
		end
	end
	return zones
end

---------------------------------------------------------------- SITE SLOTS
-- 16 base slots on a 1000-stud grid far from the hub; expands
-- dynamically to 32 if a big server fills them, then TakeJob queues
-- with a toast. Fog (200..700) hides every neighboring site.
local SLOT_MAX = 32 -- WAVE4: unused SLOT_BASE dropped (200-local limit)
local slotOwner = {} -- slot -> instance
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
			wall = Color3.fromRGB(226, 206, 172), roof = Color3.fromRGB(104, 72, 56), style = "siding",
			door = Color3.fromRGB(40, 90, 60), shutter = Color3.fromRGB(40, 90, 60) } },
	blue_house = { cx = -88, cz = -58, yaw = 0, spec = LOT_SPECS.blue,
		opts = { name = "House_N1_BlueHouse", w = 30, d = 26, h = 13, garage = true, porch = false,
			wall = Color3.fromRGB(148, 170, 188), roof = Color3.fromRGB(66, 72, 86), style = "siding",
			door = Color3.fromRGB(36, 54, 110), shutter = Color3.fromRGB(250, 250, 248) } },
	brick_pool = { cx = -28, cz = 58, yaw = 180, spec = LOT_SPECS.brick,
		opts = { name = "House_S2_BrickPool", w = 30, d = 26, h = 13, garage = true, porch = true,
			wall = Color3.fromRGB(164, 92, 72), roof = Color3.fromRGB(80, 60, 50), style = "brick",
			door = Color3.fromRGB(70, 44, 30), shutter = Color3.fromRGB(60, 60, 64) } },
	green_cars = { cx = -28, cz = -58, yaw = 0, spec = LOT_SPECS.green,
		opts = { name = "House_N2_GreenCars", w = 30, d = 26, h = 13, garage = true, porch = false,
			wall = Color3.fromRGB(178, 196, 168), roof = Color3.fromRGB(92, 68, 52), style = "siding",
			door = Color3.fromRGB(150, 44, 44), shutter = Color3.fromRGB(90, 120, 84) } },
}

local DECO_WALLS = {
	{ Color3.fromRGB(240, 226, 200), Color3.fromRGB(60, 64, 78) },
	{ Color3.fromRGB(222, 190, 170), Color3.fromRGB(120, 80, 60) },
	{ Color3.fromRGB(176, 194, 210), Color3.fromRGB(70, 80, 98) },
	{ Color3.fromRGB(236, 204, 196), Color3.fromRGB(100, 66, 56) },
	{ Color3.fromRGB(232, 220, 196), Color3.fromRGB(96, 70, 54) },
	{ Color3.fromRGB(188, 204, 218), Color3.fromRGB(66, 72, 86) },
}

-- Template geometry dispatch (all in template-local coords, OFF set).
local function buildTemplateGeometry(template, folder)
	local id = template.id
	local house = HOUSE_OPTS[id]
	if house then
		makeHouse(folder, house.cx, house.cz, house.yaw, house.opts)
		buildLot(house.spec)
		-- mailbox exactly under its dirt surface (v5 brick/green were offset)
		makeMailbox(folder, house.spec.cx + 12, house.spec.cz + house.spec.fz * 38,
			house.spec.fz == -1 and 180 or 0)
		if id == "green_cars" then
			makeCar(folder, -4.5, -33, 0, Color3.fromRGB(196, 52, 48), "JobCarRed")
			makeCar(folder, -4.5, -19.5, 0, Color3.fromRGB(52, 96, 190), "JobCarBlue")
		end
	elseif id == "mansion_estate" then
		buildMansionGrounds()
		buildMansionHouse(folder)
		buildMansionDressingV9(folder) -- v9 conservatory + carriage bay
	elseif id == "storefront_plaza" then
		buildStorefront()
		buildStorefrontDressingV9(folder) -- v9 interior + stockroom bay
	elseif id == "farm" then
		buildFarm()
		buildFarmDressingV9(folder) -- v9 equipment bay + yard dressing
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
		makeFence(folder, 72, -24, 112, -24, Color3.fromRGB(234, 228, 216)) -- pw-fix4 lengthened with the patio spread
	elseif id == "quick_food_truck" then
		buildQuickFoodTruck()
	elseif id == "quick_pool_deck" then
		buildQuickPoolDeck()
	elseif id == "quick_shed_pad" then
		buildQuickShed()
	end
	if template.tier == "quick" then buildQuickDressingV9(folder, id) end -- v9 parity dressing
end

-- Build one private site instance. owner=nil only for the startup
-- SITESTATS measurement builds (torn down immediately after).
local function buildSiteInstance(owner, template, slot)
	local site = template.site
	local minX, minZ, maxX, maxZ = site.bounds[1], site.bounds[2], site.bounds[3], site.bounds[4]
	local w, d = maxX - minX, maxZ - minZ
	local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local slotX, slotZ = slotCenter(slot)
	local offX, offZ = slotX - cx, slotZ - cz

	-- Arrival facing = dirt centroid, not bounds centre: bounds centre
	-- faced quick-car arrivals AWAY from the car (round 2 arrival-eye
	-- render showed neighbour houses, no target). Dirt centroid is
	-- always the property you came to clean.
	local lookX, lookZ, lookN = 0, 0, 0
	for _, spec in ipairs(template.dirtSpecs) do
		lookX += spec.pos.X lookZ += spec.pos.Z lookN += 1
	end
	if lookN > 0 then lookX, lookZ = lookX / lookN, lookZ / lookN
	else lookX, lookZ = cx, cz end
	local folder = Instance.new("Folder")
	folder.Name = string.format("Site_%d_%s", slot, template.id)
	folder.Parent = worldRoot

	local instance = {
		id = template.id, name = template.name, level = template.level, pay = template.pay,
		tier = template.tier, finishPct = template.finishPct, bonusAtPct = template.bonusAtPct,
		bonusText = template.bonusText, sizeLabel = template.sizeLabel,
		estMinutes = template.estMinutes, template = template,
		dirtTotal = template.dirtTotal, dirtLeft = template.dirtTotal,
		zoneTotal = {}, zoneLeft = {}, dirt = {},
		zoneDoneAnnounced = {}, -- zones already toasted as checked off
		bonusAnnounced = false, owner = owner, slot = slot, folder = folder,
		signWorldPos = { x = template.signPos[1] + offX, z = template.signPos[2] + offZ },
		entryPos = Vector3.new(site.entry[1] + offX, 3.2, site.entry[2] + offZ),
		lookPos = Vector3.new(lookX + offX, 3.2, lookZ + offZ),
		refillEntries = {}, partCountSite = 0, siteW = w, siteD = d,
		-- co-op (round 4): members set+list (owner first); stroke log is
		-- only recorded when co-op is enabled, so solo pays nothing.
		members = owner and { [owner] = true } or {},
		memberList = owner and { owner } or {},
		coopSeq = 0, coopLog = {}, coopPending = {},
		coopSnapshot = { seq = 0, cleaned = {}, damaged = {} },
		coopCompactions = 0, coopContrib = {}, crewNetPaid = 0, -- crew-net cap ledger (see minute loop)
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
	-- round 8: site work lights flanking the entry (night mask
	-- readability; part of the site folder, die on teardown)
	CONFIG.buildWorkLight(folder, instance.entryPos.X - offX - 9, instance.entryPos.Z - offZ + 4, 180)
	CONFIG.buildWorkLight(folder, instance.entryPos.X - offX + 9, instance.entryPos.Z - offZ + 4, 180)

	-- ground slab + street frontage (road, sidewalks, curbs)
	-- DEEP4: site ground in <=65-stud grass-textured tiles
	local gnx, gnz = math.max(1, math.ceil(w / 65)), math.max(1, math.ceil(d / 65))
	local tileTones = { C.grass, Color3.fromRGB(72, 124, 60),
		Color3.fromRGB(84, 134, 66), Color3.fromRGB(74, 126, 58) }
	for ix = 0, gnx - 1 do
		for iz = 0, gnz - 1 do
			CONFIG.applyMuseTexture(box(folder, cx - w / 2 + w * (ix + 0.5) / gnx, -0.5, cz - d / 2 + d * (iz + 0.5) / gnz,
				w / gnx, 1, d / gnz, tileTones[(ix * 3 + iz * 7 + slot) % 4 + 1], Enum.Material.Grass, 0,
				{ name = "SiteGround", collide = true, tex = "grass", texFaces = "Top" }),
				"Mat_Grass", "Top", 18, 18) -- MODELS round2 P1
		end
	end
	mowStripes(folder, cx, cz, w - 8, d - 8, 0.03, 13) -- Crew A ellipse patches, no bands
	speckle(folder, cx, cz, w - 14, d - 14, 0.07, 130,
		{ Color3.fromRGB(72, 112, 60), Color3.fromRGB(98, 136, 78), Color3.fromRGB(118, 146, 86) },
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
			h = i == 1 and 17 or 13, garage = false, porch = true, heroTex = true,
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
		minX + 34, site.streetZ - site.frontDir * 21, Color3.fromRGB(234, 228, 216))
	makeFence(folder, maxX - 34, site.streetZ - site.frontDir * 21,
		maxX - 6, site.streetZ - site.frontDir * 21, Color3.fromRGB(214, 196, 170))

	-- the property itself (reused v5 builders, template-local coords)
	buildTemplateGeometry(template, folder)

	-- job sign at the template sign pos + return-to-hub prompt
	local sx, sz = template.signPos[1], template.signPos[2]
	-- crew4: small yard sign (was an 11.5x3.1 billboard at eye
	-- level filling the arrival frame -- JOB-marker clutter).
	-- Same spot/prompt, a third of the visual weight.
	for _, px in ipairs({ -2.4, 2.4 }) do
		local yawR = math.rad(template.signYaw or 0)
		box(folder, sx + px * math.cos(yawR), 1.7, sz - px * math.sin(yawR),
			0.45, 3.4, 0.45, C.woodDark, Enum.Material.Wood, 0, { collide = true })
	end
	sign(folder, sx, 3.9, sz, 6.4, 1.8, template.signYaw,
		(template.tier == "quick" and "QUICK JOB: " or "BIG PROJECT: ") .. template.name,
		string.format("~%g min - %d base coins - level %d+ - finish %d%%",
			template.estMinutes, template.pay, template.level, template.finishPct),
		template.tier == "quick" and Color3.fromRGB(176, 104, 44) or Color3.fromRGB(44, 102, 62), C.white)
	addPrompt(promptAnchor(folder, sx, 2.4, sz, "LeaveSitePrompt"),
		"Return to hub", "Progress saves", function(player)
			if leaveJobFn then leaveJobFn(player) end
		end, 0.5)

	-- v8: NO dirt parts. Authoritative coverage nodes only (invisible,
	-- server-side); the owner client renders pixel dirt masks
	-- (EditableImage decals) from DirtInit surfaces and erases alpha
	-- along DirtStroke paths -- crisp lines, zero blocks, and ~4k
	-- fewer parts per big site reinvested in world detail.
	instance.dirtGrid = {}
	instance.offX, instance.offZ = offX, offZ
	for idx, spec in ipairs(template.dirtSpecs) do
		local wp = spec.pos + Vector3.new(offX, 0, offZ)
		local cell = {
			pos = wp, dtype = spec.dtype, hp = spec.hp, maxHp = spec.hp,
			facing = spec.facing, zone = spec.zone, foamUntil = 0,
			surfIndex = spec.surfIndex, u = spec.u, v = spec.v, idx = idx,
		}
		table.insert(instance.dirt, cell)
		local key = math.floor(wp.X / 6) .. ":" .. math.floor(wp.Y / 6) .. ":" .. math.floor(wp.Z / 6)
		local bucket = instance.dirtGrid[key]
		if not bucket then bucket = {}; instance.dirtGrid[key] = bucket end
		table.insert(bucket, cell)
	end

	-- homeowner NPC (spawned by NPC section; world/OFF still site-local)
	if spawnSiteHomeowner then spawnSiteHomeowner(instance) end

	setOff(0, 0)
	-- parked work truck at the curb (decoration + stationary refill) + hydrant (world coords,
	-- OFF=0 so the prop builder does not double-offset)
	local truckLocalX = site.entry[1] + (site.entry[1] < cx and 26 or -26)
	truckLocalX = math.clamp(truckLocalX, minX + 14, maxX - 14)
	local truckPos = Vector3.new(truckLocalX + offX, 0,
		site.streetZ - site.frontDir * 7 + offZ)
	local _, siteTruck = buildWorkTruckProp(folder, truckPos, 90,
		"parked truck - free refill here",
		{ driveable = false, owner = owner, -- Jan 1: parked decoration only; refill stays stationary
			bounds = { minX + offX + 2, minZ + offZ + 2,
				maxX + offX - 2, maxZ + offZ - 2 } })
	instance.truck = siteTruck
	if siteTruck then siteTruck.instance = instance end
	local hydrantLocalX = math.clamp(site.entry[1] - 12, minX + 8, maxX - 8)
	local hydrantZ = site.streetZ - site.frontDir * 16.5
	-- hydrant geometry in local coords needs OFF; refill entry is world
	setOff(offX, offZ)
	makeHydrant(folder, hydrantLocalX, hydrantZ)
	setOff(0, 0)
	table.insert(refillPoints, {
		pos = Vector3.new(hydrantLocalX + offX, 2, hydrantZ + offZ), on = true })

	-- DETAIL R1: visible collidable arrival pad at the entry (world
	-- coords; OFF is 0 here) so landing reads "site loaded"
	do
		local ex, ez = instance.entryPos.X, instance.entryPos.Z
		box(folder, ex, 0.16, ez, 11, 0.32, 11, Color3.fromRGB(58, 62, 68),
			Enum.Material.Concrete, 0, { name = "ArrivalSlab", collide = true, shadow = true })
		box(folder, ex, 0.36, ez, 9.4, 0.1, 9.4, Color3.fromRGB(44, 102, 62),
			Enum.Material.Fabric, 0, { name = "ArrivalMat", collide = true, query = false })
		box(folder, ex, 0.44, ez, 9.4, 0.06, 1.1, C.white,
			Enum.Material.SmoothPlastic, 0, { query = false })
		for _, sx in ipairs({ -1, 1 }) do
			box(folder, ex + sx * 5.2, 2.6, ez - 5.2, 0.45, 5.2, 0.45,
				C.woodDark, Enum.Material.Wood, 0,
				{ name = "ArrivalPost", collide = true, shadow = true })
			P(folder, Vector3.new(1.15, 1.15, 1.15),
				CFrame.new(ex + sx * 5.2, 5.5, ez - 5.2),
				Color3.fromRGB(246, 236, 205), Enum.Material.Glass,
				{ name = "ArrivalLamp", shape = Enum.PartType.Ball, transp = 0.15, query = false })
		end
	end
	-- DETAIL R2: flower beds flanking the arrival pad
	for _, sx in ipairs({ -1, 1 }) do
		local bx = instance.entryPos.X + sx * 9.5
		local bz = instance.entryPos.Z
		box(folder, bx, 0.35, bz, 5.5, 0.7, 8, Color3.fromRGB(92, 66, 44),
			Enum.Material.Ground, 0, { name = "ArrivalBed", collide = true })
		makeBush(folder, bx, bz - 2.2, 0.8)
		makeBush(folder, bx, bz + 2.2, 0.7)
	end
	-- DETAIL D3 (round 2): arrival read as a pad in a lawn. Work-zone
	-- dressing tells the verb story on landing: cones marking the
	-- work area, toolbox + bucket + coiled hose by the pad.
	do
		local ex, ez = instance.entryPos.X, instance.entryPos.Z
		for _, cp in ipairs({ { -7, -7 }, { 7, -7 }, { -7, 7 }, { 7, 7 } }) do
			P(folder, Vector3.new(1.4, 2.1, 1.4), CFrame.new(ex + cp[1], 1.05, ez + cp[2]),
				Color3.fromRGB(240, 110, 40), Enum.Material.Plastic,
				{ name = "WorkCone", mesh = "cone", collide = true, shadow = true })
			box(folder, ex + cp[1], 0.12, ez + cp[2], 1.6, 0.24, 1.6,
				Color3.fromRGB(240, 110, 40), Enum.Material.Plastic, 0, { query = false })
			P(folder, Vector3.new(1.05, 0.5, 1.05), CFrame.new(ex + cp[1], 1.25, ez + cp[2]),
				C.white, Enum.Material.SmoothPlastic, { name = "ConeBand", mesh = "cone", query = false })
		end
		box(folder, ex + 6.2, 0.85, ez + 3.4, 3.2, 1.7, 1.8, Color3.fromRGB(196, 52, 48),
			Enum.Material.Metal, 18, { name = "Toolbox", collide = true, shadow = true })
		box(folder, ex + 6.2, 1.95, ez + 3.4, 2.2, 0.5, 0.5, C.black, Enum.Material.Metal, 18, { query = false })
		P(folder, Vector3.new(1.7, 2.0, 2.0), CFrame.new(ex - 6.2, 0.9, ez + 3.6) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(52, 110, 180), Enum.Material.Plastic, { name = "ArrivalBucket", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(folder, Vector3.new(0.35, 1.8, 1.8), CFrame.new(ex - 6.2, 1.85, ez + 3.6) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(245, 248, 255), Enum.Material.SmoothPlastic, { name = "BucketSuds", shape = Enum.PartType.Cylinder, query = false })
		for ring = 0, 2 do
			P(folder, Vector3.new(0.32, 3.4 - ring * 0.55, 3.4 - ring * 0.55),
				CFrame.new(ex + 6.4, 0.22 + ring * 0.34, ez - 3.8) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(36, 92, 140), Enum.Material.Rubber, { name = "HoseCoil", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	-- WAVE4 arrival-eye detail: first-5-seconds read was fence/sign
	-- slabs + flat lawn. A low stepping-stone lead from the pad
	-- toward the property (the look direction), lawn speckle around
	-- it, and two planters flanking the lead give the eye a path.
	-- Flat/query-off/non-colliding: never blocks walking or spray.
	do
		local ex, ez = instance.entryPos.X, instance.entryPos.Z
		local dx, dz = instance.lookPos.X - ex, instance.lookPos.Z - ez
		local len = math.max(math.sqrt(dx * dx + dz * dz), 1)
		dx, dz = dx / len, dz / len
		local yaw = math.deg(math.atan2(dx, dz))
		for i = 1, 7 do
			local dist = 8 + i * 3.6
			local side = (i % 2 == 0) and 1.1 or -1.1
			-- WAVE5: dark border underlay + inset top (was plain grey slab)
			box(folder, ex + dx * dist - dz * side, 0.08, ez + dz * dist + dx * side,
				3.9, 0.14, 2.9, C.concreteDark, Enum.Material.Slate, yaw,
				{ name = "Wave5ArrivalStoneBorder", query = false })
			box(folder, ex + dx * dist - dz * side, 0.16, ez + dz * dist + dx * side,
				3.3, 0.18, 2.3, C.concrete, Enum.Material.Concrete, yaw,
				{ name = "Wave4ArrivalStone", query = false })
			box(folder, ex + dx * dist - dz * side, 0.27, ez + dz * dist + dx * side,
				2.5, 0.06, 1.6, Color3.fromRGB(196, 198, 196), Enum.Material.Concrete, yaw,
				{ name = "Wave5ArrivalStoneInset", query = false })
			box(folder, ex + dx * dist - dz * (side + 2.2), 0.1, ez + dz * dist + dx * (side + 2.2),
				1.1, 0.14, 1.1, C.concreteDark, Enum.Material.Slate, yaw + 20,
				{ name = "Wave4ArrivalStoneChip", query = false })
		end
		speckle(folder, ex + dx * 22, ez + dz * 22, 34, 34, 0.09, 90,
			{ Color3.fromRGB(70, 116, 58), Color3.fromRGB(104, 152, 78), Color3.fromRGB(150, 170, 96) },
			Enum.Material.Grass, slot * 991 + 3, 0.25, 0.6)
		for _, sx in ipairs({ -1, 1 }) do
			local bx, bz = ex + dx * 11 - dz * sx * 5.5, ez + dz * 11 + dx * sx * 5.5
			box(folder, bx, 0.35, bz, 4.6, 0.7, 3.2, Color3.fromRGB(92, 66, 44),
				Enum.Material.Ground, yaw, { name = "Wave4ArrivalPlanter", collide = true })
			box(folder, bx, 0.78, bz, 5.0, 0.22, 3.6, C.woodDark, Enum.Material.Wood, yaw,
				{ name = "Wave5ArrivalPlanterRim", query = false })
			box(folder, bx, 0.86, bz, 4.2, 0.14, 2.8, Color3.fromRGB(64, 48, 34), Enum.Material.Ground, yaw,
				{ name = "Wave5ArrivalPlanterSoil", query = false })
			makeBush(folder, bx, bz, 0.75)
		end
	end
	world = prevWorld
	currentSiteOwner = prevOwner

	-- tag every refill point this build registered as owner-only;
	-- teardown prunes exactly these entries (no leaks)
	for i = refillBefore + 1, #refillPoints do
		refillPoints[i].owner = owner
		refillPoints[i].instance = instance
		table.insert(instance.refillEntries, refillPoints[i])
	end
	instance.partCountSite = partCount - partsBefore
	slotOwner[slot] = instance
	table.insert(activeInstances, instance)
	return instance
end

-- Full teardown: prune refill/NPC registries, destroy folder (prompts
-- die with it), free the slot, return the part count to baseline.
local function teardownInstance(instance)
	if not instance or instance.tornDown then return end
	instance.tornDown = true
	CONFIG.pruneWorkLights(instance.folder)
	-- round 4: a seated driver is force-exited before the folder
	-- (and the truck model in it) is destroyed -- never stranded
	if instance.truck then
		truck.unregister(instance.truck)
		instance.truck = nil
	end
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
	instance.dirt = {}
	instance.coopLog, instance.coopPending = {}, {}
	instance.members, instance.memberList = {}, {}
	if CONFIG.notifyBigQueue then CONFIG.notifyBigQueue() end -- WAVE4: a BIG spot may have opened
end
---------------------------------------------------------------- PLAYER DATA
-- (playerData forward-declared near the top for prompt handlers)


-- DEEP5 real workers (was: client-only session helpers, wage never
-- charged, no benefit -- a fake HIRE button). Server-authoritative,
-- persisted, bounded passive net (payback ~2h, well under active
-- play); best-role assignment +25%. Same pattern as Pizza/Trash.
CONFIG.WORKER_ROLES = { "Lead Washer", "Nozzle Pro", "Finisher", "Foam Hand" } -- DEEP6: braces (was string: ASSIGN errored, rejoin w/ hired crew died in loadData)
CONFIG.WORKERS = {
	{ id = "w1", name = "Dex the Rinse Hand", stars = 2, speed = 55, skill = 48, stamina = 70,
		cost = 1500, wage = 14, earn = 21, best = "Foam Hand" },
	{ id = "w2", name = "Mara the Nozzle Pro", stars = 3, speed = 72, skill = 78, stamina = 64,
		cost = 5000, wage = 34, earn = 53, best = "Nozzle Pro" },
	{ id = "w3", name = "Vince the Lead Washer", stars = 5, speed = 90, skill = 94, stamina = 88,
		cost = 15000, wage = 88, earn = 146, best = "Lead Washer" },
}
function CONFIG.workerNet(def, role)
	local earn = def.earn * (role == def.best and 1.25 or 1)
	return math.floor(earn + 0.5) - def.wage
end
-- PW proof round 3: what each role visibly DOES on site (the crew
-- system near the NPC section sprays real dirt by role). Toasts and
-- the name tag quote this so ASSIGN is a real choice, not a label.
CONFIG.WORKER_ROLE_DESC = {
	["Lead Washer"] = "fans the dirtiest zone first",
	["Nozzle Pro"] = "jets oil and rust spots",
	["Finisher"] = "closes out zones nearest done",
	["Foam Hand"] = "foam-coats, then rinses",
}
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
	-- Constant table, rebuilt inside every sendState (up to
	-- 10x/sec while spraying). Cache it: FireClient serializes a
	-- copy, so sharing the server-side table is safe.
	if CONFIG._workerDefsCache then return CONFIG._workerDefsCache end
	local out = {}
	for _, def in ipairs(CONFIG.WORKERS) do
		out[#out + 1] = { id = def.id, name = def.name, stars = def.stars,
			speed = def.speed, skill = def.skill, stamina = def.stamina,
			cost = def.cost, wage = def.wage, earn = def.earn, best = def.best,
			netBest = CONFIG.workerNet(def, def.best) }
	end
	CONFIG._workerDefsCache = out
	return out
end

local function defaultData()
	return {
		coins = 250, level = 1, xp = 0, -- CREW-A first buy: starter grant = hose tier 1, buyable in minute 1
		tank = TANK_MAX[0],
		nozzle = "fan", foamOn = false,
		owned = { jet = false, turbo = false, surface = false, foam = false },
		tiers = { pressure = 0, tank = 0, hose = 0 },
		jobId = nil,               -- active job id
		job = nil,                 -- active private-site instance (v6)
		savedJob = nil,            -- persisted in-progress job (see DATASTORE)
		saveBucket = 0,            -- last saved 5%-progress bucket
		lastProgressSave = 0, progressSavePending = false,
		lastSpray = 0, lastToast = {}, refillToastAt = 0,
		canSave = false, loaded = false, _loadSettled = false, -- mutating remotes gate on this (load race)
		jobsDone = 0, demoDone = false, demoCleared = 0, contractDay = 0, contractDone = false, lastTakeAt = -99,
		-- round 3: persisted client settings + career totals
		settings = { volume = 0.8, muted = false, particles = true, shake = true, hints = true, detail = "high",
			textScale = 1, reducedMotion = false, colorblind = false, promptKey = "E", hoseRing = true }, -- round 8 a11y + reach ring
		totalEarned = 0, bestPct = 0, lastBuyAt = -99, rankPoints = 0, fundLevel = 0,
		prestige = 0, weekIdx = 0, weekProg = 0, weekDone = false, weeklyEver = false,
		workers = {}, -- DEEP5 real crew (persisted)
		-- Achievement baseline: a FRESH player has earned nothing,
		-- so start seeded-empty and the first earn toasts. loadData
		-- resets this to nil for a real save so achCheck re-seeds
		-- from the loaded fields instead of toasting old earns.
		-- (No-store / session-locked loads keep the empty seed:
		-- before this, their first earn was swallowed as baseline.)
		_achSeen = {},
	}
end

function toast(player, msg)
	R.Toast:FireClient(player, msg)
end

-- WAVE4 concurrency guard (see CONFIG.MaxConcurrentBigSites).
CONFIG.bigQueue = {} -- { player, jobId, name } waiting for a BIG spot (on CONFIG: 200-local limit)
function CONFIG.bigQueue.cap()
	local o = Workspace:GetAttribute("MaxConcurrentBigSites")
	if type(o) == "number" and o == o and o >= 1 then
		return math.clamp(math.floor(o), 1, 32)
	end
	return CONFIG.MaxConcurrentBigSites or 16
end
function CONFIG.bigQueue.active()
	local n = 0
	for _, inst in ipairs(activeInstances) do
		if inst.tier == "big" and not inst.tornDown then n += 1 end
	end
	return n
end
function CONFIG.bigQueue.pos(player)
	for i, q in ipairs(CONFIG.bigQueue) do if q.player == player then return i end end
	return nil
end
function CONFIG.notifyBigQueue()
	-- CREW-A: a queued player who took a QUICK job while waiting used
	-- to be popped + silently dropped here when a BIG spot opened
	-- mid-quick. Keep them queued (finish/leave re-notifies via
	-- teardown); only prune players who left.
	-- PW-SERVER: the old loop also toasted EVERY eligible waiter for
	-- ONE open spot (active count does not change until someone
	-- takes the job), so the whole queue raced and losers re-queued
	-- at the back. Now a spot is RESERVED for the first eligible
	-- waiter (notifiedAt mark, entry stays queued until they take a
	-- BIG job or the 120s hold lapses and they move to the back);
	-- reserved spots count against the cap, so one spot = one toast.
	-- Called on teardown and from the 5s broadcast (hold expiry /
	-- cap raised live), so a lapsed hold frees the next waiter even
	-- when no site tears down.
	local now = os.clock()
	for i = #CONFIG.bigQueue, 1, -1 do
		local q = CONFIG.bigQueue[i]
		if not playerData[q.player] then
			table.remove(CONFIG.bigQueue, i) -- left the server
		elseif q.notifiedAt and now - q.notifiedAt > 120 then
			-- PW proof round 5: a lapsed hold used to be re-offered
			-- to the same (possibly AFK) player on the very next
			-- notify pass -- sole waiter = spot held forever in
			-- 2-minute loops, toast spam included. Lapsed entries
			-- are skipped until the player taps a BIG job again
			-- (TakeJob clears q.lapsed), so the spot can pass on.
			q.notifiedAt = nil
			q.lapsed = true
			table.remove(CONFIG.bigQueue, i)
			table.insert(CONFIG.bigQueue, q) -- lapsed hold: back of the line
			toast(q.player, "Your held BIG PROJECT spot lapsed after 2 minutes -- you are back in line for " .. q.name .. ". Tap it in TAKE A JOB when you are ready and we will hold the next spot for you.")
		end
	end
	local reserved = CONFIG.bigQueue.active()
	for _, q in ipairs(CONFIG.bigQueue) do
		if q.notifiedAt and playerData[q.player] and not playerData[q.player].job then
			reserved += 1
		end
	end
	while reserved < CONFIG.bigQueue.cap() do
		local nxt = nil
		for _, q in ipairs(CONFIG.bigQueue) do
			if not q.notifiedAt and not q.lapsed and playerData[q.player]
				and not playerData[q.player].job then nxt = q break end
		end
		if not nxt then return end
		nxt.notifiedAt = now
		reserved += 1
		toast(nxt.player, "A BIG PROJECT spot opened -- take " .. nxt.name
			.. " in TAKE A JOB now and your site will build. (Spot held 2 minutes.)")
	end
end

---------------------------------------------------------------- CO-OP (round 4, flag OFF by default)
-- Helpers live on CONFIG (200-local limit, same pattern as bigQueue).
-- Stroke sync model: the server already owns coverage; the only thing
-- that does not replicate is each client's EditableImage mask. Every
-- accepted spray tick becomes ONE quantized stroke entry; ALL members
-- (sender included -- no local prediction) apply the identical entry,
-- so masks converge exactly. Entries batch at StrokeBatchInterval.
-- Late join: checkpoint snapshot (cleaned indices + damaged fractions,
-- captured at compaction) + replay of the bounded log since that
-- checkpoint. Compaction = capture snapshot, drop log. See COOP-DESIGN.md.
function CONFIG.coopEnabled()
	local o = Workspace:GetAttribute("CoopEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Coop.Enabled == true
end
function CONFIG.coopIsMember(job, player)
	return job ~= nil and job.members ~= nil and job.members[player] == true
end
function CONFIG.coopMemberList(job)
	local out, seen = {}, {}
	if job and job.memberList then
		for _, m in ipairs(job.memberList) do
			if playerData[m] and job.members[m] and not seen[m] then
				seen[m] = true
				table.insert(out, m)
			end
		end
	end
	return out
end

-- ROUND 7 invite-picker state: roster only for a site owner who can
-- still invite (crew not full); everyone else gets an empty roster.
-- Status per player: hub (eligible) | site | pending | cooldown |
-- level. Self and current members never appear. Invite popup data
-- (from/job/expiresIn) rides here too; inviteFrom kept for compat.
function CONFIG.coopStateFor(player, d, job)
	local enabled = CONFIG.coopEnabled()
	local names, crew = {}, {}
	if job then
		for _, m in ipairs(CONFIG.coopMemberList(job)) do
			table.insert(names, m.Name)
			table.insert(crew, { name = m.Name, owner = job.owner == m })
		end
	end
	local inv = d.coopInvite
	local invite = nil
	if enabled and inv and inv.expires > os.clock() and inv.from then
		invite = { from = inv.from.Name, job = inv.job and inv.job.name or "co-op job",
			expiresIn = math.max(0, math.ceil(inv.expires - os.clock())),
			paySplit = CONFIG.Coop.PaySplit }
	end
	local roster = {}
	local canInvite = enabled and job ~= nil and job.owner == player
		and #names < CONFIG.Coop.MaxMembers
	if canInvite then
		local now = os.clock()
		for _, p in ipairs(Players:GetPlayers()) do
			local pd = playerData[p]
			if p ~= player and pd and not CONFIG.coopIsMember(job, p) then
				local status, note = "hub", nil
				if pd.job then status = "site"
				elseif pd.coopInvite and pd.coopInvite.expires > now then status = "pending"
				elseif pd.coopDeclined and (pd.coopDeclined[player] or 0) > now then
					status = "cooldown"
					note = math.ceil(pd.coopDeclined[player] - now)
				elseif pd.level < job.level then
					status = "level"
					note = job.level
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
	return { enabled = enabled, isOwner = job ~= nil and job.owner == player,
		members = names, crew = crew, roster = roster, canInvite = canInvite,
		crewFull = #names >= CONFIG.Coop.MaxMembers,
		paySplit = CONFIG.Coop.PaySplit, invite = invite,
		inviteFrom = invite and invite.from or nil }
end
-- ROUND 7 expiry sweep + roster refresh (called ~1x/sec): expired
-- invites clear with toasts to both sides; owners/invite-holders get
-- fresh state so picker statuses + popup countdown never go stale.
function CONFIG.coopSweep()
	if not CONFIG.coopEnabled() then return end
	local now = os.clock()
	for p, pd in pairs(playerData) do
		local inv = pd.coopInvite
		if inv and inv.expires <= now then
			pd.coopInvite = nil
			toast(p, "That co-op invite expired -- ask for a fresh one.")
			if inv.from and playerData[inv.from] then
				toast(inv.from, p.Name .. " let the co-op invite expire.")
				sendState(inv.from)
			end
			sendState(p)
		end
	end
end
function CONFIG.prestigeEnabled() -- Workspace attribute overrides live (coop/seasonal pattern); default stays OFF
	local o = Workspace:GetAttribute("PrestigeEnabled")
	if type(o) == "boolean" then return o end
	return CONFIG.Prestige.Enabled == true
end
function CONFIG.prestigeMaxCount()
	return math.max(0, math.floor((CONFIG.Prestige.MaxMult - 1) / CONFIG.Prestige.PayMultPer + 0.5))
end
function CONFIG.prestigeMult(d)
	if not CONFIG.prestigeEnabled() then return 1 end
	return math.min(CONFIG.Prestige.MaxMult, 1 + (d.prestige or 0) * CONFIG.Prestige.PayMultPer)
end
-- PW proof round 6 (checklist gap 10): daily/weekly contracts used
-- to flip at UTC midnight = 6-7pm Central, mid-evening play: the
-- "daily" goal changed under the player and a finished contract
-- re-armed the same evening. Boundary is midnight Central.
-- Round 9: round 6 used a fixed UTC-6, so all summer (CDT, UTC-5)
-- the boundary actually flipped at 1:00 AM Central, not midnight
-- -- a contract finished 12:30 AM CDT counted as yesterday's and
-- re-armed an hour later. Offset is now DST-aware (US rule: DST
-- 2nd Sunday of March 2 AM CST = 08:00 UTC to 1st Sunday of
-- November 2 AM CDT = 07:00 UTC), pure civil-date math so it does
-- not depend on the server's local timezone. Index values match
-- the fixed-offset ones except 12-1 AM CDT, so no save migration:
-- the only one-time effect is a contract finished in that hour
-- under the old code re-arming once after this update.
-- Legacy saves stored the UTC index, which is at most +1 ahead of
-- the Central index (only 6pm-midnight Central), so index+1 still
-- counts as current: an update can never wipe weekly progress or
-- re-arm a contract finished earlier that Central day.
function CONFIG.centralOffset(at) -- seconds west of UTC at epoch `at`
	local t = at or os.time()
	local year = tonumber(os.date("!%Y", t)) or 2027
	local function daysFromCivil(y, m, d) -- Howard Hinnant's algorithm
		if m <= 2 then y -= 1 end
		local era = math.floor((y >= 0 and y or y - 399) / 400)
		local yoe = y - era * 400
		local mp = (m + 9) % 12
		local doy = math.floor((153 * mp + 2) / 5) + d - 1
		local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
		return era * 146097 + doe - 719468
	end
	local function nthSunday(y, m, n) -- day-of-month; epoch day 0 = Thu
		local wday = (daysFromCivil(y, m, 1) + 4) % 7 -- 0 = Sunday
		return 1 + (7 - wday) % 7 + (n - 1) * 7
	end
	local dstStart = daysFromCivil(year, 3, nthSunday(year, 3, 2)) * 86400 + 8 * 3600
	local dstEnd = daysFromCivil(year, 11, nthSunday(year, 11, 1)) * 86400 + 7 * 3600
	return (t >= dstStart and t < dstEnd) and 18000 or 21600
end
function CONFIG.dayIndex(at)
	local t = at or os.time()
	return math.floor((t - CONFIG.centralOffset(t)) / 86400)
end
function CONFIG.weekIndex(at)
	local t = at or os.time()
	return math.floor((t - CONFIG.centralOffset(t)) / 604800)
end
function CONFIG.weeklyFor(d)
	local week = CONFIG.weekIndex()
	local current = d.weekIdx == week or d.weekIdx == week + 1
	return { text = "Weekly contract: finish " .. CONFIG.WeeklyContract.Goal .. " jobs",
		reward = CONFIG.WeeklyContract.Reward, goal = CONFIG.WeeklyContract.Goal,
		prog = current and (d.weekProg or 0) or 0,
		done = current and d.weekDone == true }
end
-- Capture authoritative node state as the late-join snapshot.
function CONFIG.coopCheckpoint(job)
	if not job or not job.dirt then return end
	local cleaned, damaged = {}, {}
	for i, cell in ipairs(job.dirt) do
		if cell.hp <= 0 then
			table.insert(cleaned, i)
		elseif cell.hp < cell.maxHp and #damaged < CONFIG.Coop.SnapshotDamagedMax then
			table.insert(damaged, { i, math.floor((1 - cell.hp / cell.maxHp) * 100 + 0.5) })
		end
	end
	job.coopSnapshot = { seq = job.coopSeq or 0, cleaned = cleaned, damaged = damaged }
	job.coopLog = {}
end
function CONFIG.coopFlush(job)
	if not job or not job.coopPending or #job.coopPending == 0 then return end
	local batch = job.coopPending
	job.coopPending = {}
	-- split defensively: a batch remote never carries > StrokeBatchMax
	for start = 1, #batch, CONFIG.Coop.StrokeBatchMax do
		local slice = {}
		for i = start, math.min(#batch, start + CONFIG.Coop.StrokeBatchMax - 1) do
			table.insert(slice, batch[i])
		end
		for _, member in ipairs(CONFIG.coopMemberList(job)) do
			R.DirtStrokeBatch:FireClient(member,
				{ jobId = job.id, slot = job.slot, strokes = slice })
		end
	end
end
-- Record one accepted spray tick. Returns true when co-op handled
-- delivery (batched); false = caller uses the legacy immediate path.
function CONFIG.coopRecordStroke(job, hitPos, nozzleId, radius, pressureMult)
	if not CONFIG.coopEnabled() or not job then return false end
	job.coopSeq = (job.coopSeq or 0) + 1
	local function q(v) return math.floor(v * 20 + 0.5) / 20 end -- 0.05-stud grid
	local entry = { job.coopSeq, q(hitPos.X), q(hitPos.Y), q(hitPos.Z),
		nozzleId, radius, pressureMult }
	table.insert(job.coopLog, entry)
	table.insert(job.coopPending, entry)
	if #job.coopLog > CONFIG.Coop.StrokeLogMax then
		-- bounded log: fold everything so far into the node snapshot.
		-- Pending (undelivered) strokes stay pending for live members;
		-- a later joiner gets snapshot(seq) + log-after-seq, no double-apply.
		CONFIG.coopCheckpoint(job)
		job.coopCompactions = (job.coopCompactions or 0) + 1
	end
	if #job.coopPending >= CONFIG.Coop.StrokeBatchMax then
		CONFIG.coopFlush(job)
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
			for _, job in ipairs(activeInstances) do CONFIG.coopFlush(job) end
			if tick % 8 == 0 then CONFIG.coopSweep() end -- ~1s expiry sweep
			if tick % 40 == 0 and sendState then -- ~5s roster/countdown refresh
				for pl, pd in pairs(playerData) do
					if pd.coopInvite or (pd.job and pd.job.owner == pl) then sendState(pl) end
				end
			end
		end
	end
end)

local function toastThrottled(player, key, msg, seconds)
	local d = playerData[player]
	if not d then return end
	local now = os.clock()
	if now - (d.lastToast[key] or 0) >= (seconds or 3) then
		d.lastToast[key] = now
		toast(player, msg)
	end
end

-- Load-race gate: loadData yields on the DataStore with default
-- data already in playerData, so a fast/scripted client could buy,
-- take a job, or hire against the 250-coin defaults and then watch
-- the finishing load overwrite coins/tiers/workers/savedJob (buy
-- toast said success, state reverted). Mutating remotes wait for
-- the load to settle; no-store/locked loads settle immediately.
function CONFIG.loadGate(player, d)
	if d._loadSettled then return false end
	toastThrottled(player, "loading",
		"Loading your save -- give it a second, then tap again.", 4)
	return true
end

local function tankMax(d) return TANK_MAX[d.tiers.tank] end
local function hoseRange(d) return HOSE_RANGE[d.tiers.hose] end

local function nextPrices(d)
	local p = {}
	if not d.owned.jet then p.nozzle_jet = ONE_TIME_PRICE.nozzle_jet end
	if not d.owned.turbo then p.nozzle_turbo = ONE_TIME_PRICE.nozzle_turbo end
	if not d.owned.surface then p.nozzle_surface = ONE_TIME_PRICE.nozzle_surface end
	if not d.owned.foam then p.foam = ONE_TIME_PRICE.foam end
	if PRESSURE_PRICE[d.tiers.pressure + 1] then p.pressure = PRESSURE_PRICE[d.tiers.pressure + 1] end
	if TANK_PRICE[d.tiers.tank + 1] then p.tank = TANK_PRICE[d.tiers.tank + 1] end
	if HOSE_PRICE[d.tiers.hose + 1] then p.hose = HOSE_PRICE[d.tiers.hose + 1] end
	p.fund = fundPrice(d.fundLevel or 0) -- WAVE3 repeatable sink, always buyable
	-- aliases so either naming convention on the client resolves
	p.jet, p.turbo, p.surface = p.nozzle_jet, p.nozzle_turbo, p.nozzle_surface
	return p
end

-- Next-goal line for finish/hire toasts: cheapest thing the player
-- cannot yet / can now afford, so pay always points at a goal.
function CONFIG.nextGoalNote(d)
	local labels = { hose = "Longer Hose", pressure = "Pressure Pump",
		tank = "Bigger Tank", nozzle_jet = "Jet Nozzle",
		nozzle_turbo = "Turbo Nozzle", nozzle_surface = "Surface Cleaner",
		foam = "Foam Cannon", fund = "Crew Fund" }
	local bestId, bestPrice = nil, nil
	-- SWEEP-B: Crew Fund (4,000) undercut late gear (Pressure 4 =
	-- 5,500), so the finish toast pointed at the cosmetic sink
	-- before max gear. Fund is the goal only when no gear remains
	-- (client NEXT already worked this way; server now mirrors).
	local prices = nextPrices(d)
	local gearLeft = false
	for id in pairs(prices) do
		if labels[id] and id ~= "fund" then gearLeft = true end
	end
	for id, price in pairs(prices) do
		if labels[id] and (id ~= "fund" or not gearLeft)
			and (not bestPrice or price < bestPrice) then
			bestId, bestPrice = id, price
		end
	end
	if not bestId then return "" end
	if d.coins >= bestPrice then
		return string.format(" Next goal READY: %s (%d) in SHOP at the hub.",
			labels[bestId], bestPrice)
	end
	return string.format(" Next goal: %s (%d coins, %d to go).",
		labels[bestId], bestPrice, bestPrice - d.coins)
end

-- Daily crew contract (round 2 engaging): one rotating goal per UTC
-- day, claimed automatically on finish. Types cycle quick / 95%+ /
-- bonus-request so the goal teaches a different system each day.
local function contractFor(d)
	local day = CONFIG.dayIndex() -- midnight Central, not UTC (see weeklyFor)
	local kind = day % 3
	local defs = {
		[0] = { text = "Crew contract: finish any QUICK job", reward = 150 },
		[1] = { text = string.format("Crew contract: finish a job at %d%%+ clean (spotless)", CONFIG.ContractSpotlessPct), reward = 200 },
		[2] = { text = "Crew contract: earn a customer BONUS", reward = 200 },
	}
	local c = defs[kind]
	return { text = c.text, reward = c.reward, kind = kind,
		-- +1 = legacy UTC index from before the Central boundary
		done = (d.contractDay == day or d.contractDay == day + 1)
			and d.contractDone == true }
end

-- Round 3 career ranks: mid/late-game goal ladder beyond the next
-- upgrade. Rank from finished jobs; next rank is the stated goal.
local RANKS = {
	{ jobs = 0, name = "Rookie" }, { jobs = 3, name = "Washer" },
	{ jobs = 8, name = "Pro Washer" }, { jobs = 15, name = "Crew Lead" },
	{ jobs = 25, name = "Pressure Pro" }, { jobs = 40, name = "Crew Chief" },
	-- round 5 late-game ladder past Crew Chief (was the cap at
	-- ~2-6h; Crew Fund sink + these ranks are the long goals)
	{ jobs = 75, name = "Master Washer" }, { jobs = 120, name = "Pressure Legend" },
}
-- Rank thresholds come from CONFIG.RankPointsLadder (the same list
-- the TROPHIES "Career ranks" collection reads): overwrite the
-- literal jobs= values above so the two can never drift apart.
do -- scoped: main chunk is at the 200-local cap
	for i, r in ipairs(RANKS) do
		if CONFIG.RankPointsLadder[i] then r.jobs = CONFIG.RankPointsLadder[i] end
	end
end
local function careerFor(d)
	-- WAVE3: rank points, not raw job count (quick=1, big=3) -- counting
	-- jobs made Crew Chief a 40x5min quick-farm vs 40x35min of big work.
	local pts = d.rankPoints or d.jobsDone or 0
	local cur, nxt, curIdx = RANKS[1], nil, 1
	for i, r in ipairs(RANKS) do
		if pts >= r.jobs then cur, nxt, curIdx = r, RANKS[i + 1], i end
	end
	return { rank = cur.name, nextRank = nxt and nxt.name or nil, rankPoints = pts,
		-- rankIndex/rankTotal == the collections "Career ranks" cur/need
		rankIndex = curIdx, rankTotal = #RANKS,
		jobsToNext = nxt and (nxt.jobs - pts) or 0,
		totalEarned = d.totalEarned, bestPct = d.bestPct }
end

-- Full payload builder. NEVER call directly: sendState below pcalls
-- this and falls back to a minimal jobs payload on any error, so one
-- broken optional field (truck/coop/workers/season/...) can no longer
-- silently kill the whole StateUpdate and strand JOBS on "Waiting
-- for server..." (the duplicate-copy suspect's sibling).
CONFIG._sendStateFull = function(player)
	local d = playerData[player]
	if not d then return 0 end
	local jobState = nil
	if d.job then
		local job = d.job
		local pct = jobPct(job)
		local tip = CONFIG.tipMultFor(pct)
		local bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct
		local rootPart = player.Character
			and player.Character:FindFirstChild("HumanoidRootPart")
		-- SWEEP-B: estPay omitted the personal bonuses finishJob
		-- actually adds (first-job +250, daily contract, weekly),
		-- so "Pay now" on job 1 understated the real finish by
		-- 250-450. Mirror finishJob's met-checks exactly.
		local contractNow = contractFor(d)
		local contractMet = not contractNow.done and (
			(contractNow.kind == 0 and job.tier == "quick")
			or (contractNow.kind == 1 and pct >= CONFIG.ContractSpotlessPct)
			or (contractNow.kind == 2 and bonusDone))
		local weekNow = CONFIG.weekIndex()
		local weeklyMet = not d.weekDone
			and ((d.weekIdx == weekNow or d.weekIdx == weekNow + 1)
				and (d.weekProg or 0) + 1 >= CONFIG.WeeklyContract.Goal
				or (d.weekIdx ~= weekNow and d.weekIdx ~= weekNow + 1
					and 1 >= CONFIG.WeeklyContract.Goal))
		local bonusCoins = (d.jobsDone == 0 and 250 or 0)
			+ (contractMet and contractNow.reward or 0)
			+ (weeklyMet and CONFIG.WeeklyContract.Reward or 0)
		jobState = {
			id = job.id, name = job.name, pct = pct, pay = job.pay,
			-- prestigeMult included so the estimate matches finish pay
		-- if prestige is ever enabled (it is 1 while OFF: no change)
		estPay = math.floor(job.pay * pct / 100 * tip
				* (bonusDone and CONFIG.BonusPayMult or 1)
				* CONFIG.prestigeMult(d) + 0.5) + bonusCoins,
			dirtLeft = job.dirtLeft, dirtTotal = job.dirtTotal,
			zones = jobZones(job, rootPart and rootPart.Position or nil),
			thresholds = CONFIG.thresholdsFor(job.finishPct, job.bonusAtPct),
			estPayBreakdown = { tipMult = tip,
				bonusMult = bonusDone and CONFIG.BonusPayMult or 1,
				prestigeMult = CONFIG.prestigeMult(d),
				bonusCoins = bonusCoins },
			bonus = { text = CONFIG.bonusTextFor(job), active = job.bonusAnnounced,
				done = bonusDone, askPct = job.bonusAtPct,
				extrasPct = CONFIG.BonusExtrasPct, payMult = CONFIG.BonusPayMult },
			estMinutes = job.estMinutes,
			tier = job.tier, finishPct = job.finishPct, bonusAtPct = job.bonusAtPct,
			pos = { x = job.signWorldPos.x, z = job.signWorldPos.z },
		}
	end
	local jobList = {}
	for _, job in ipairs(jobOrder) do
		local row = {
			id = job.id, name = job.name, level = job.level, pay = job.pay,
			estMinutes = job.estMinutes, sizeLabel = job.sizeLabel,
			tier = job.tier, finishPct = job.finishPct, bonusAtPct = job.bonusAtPct,
			thresholds = CONFIG.thresholdsFor(job.finishPct, job.bonusAtPct),
			locked = d.level < job.level,
			taken = false, -- private sites: another player never blocks you
			cooldown = 0,  -- sites rebuild fresh; no shared-property cooldown
		}
		if d.savedJob and d.savedJob.jobId == job.id and job.dirtTotal > 0 then
			row.savedPct = math.floor(#d.savedJob.cleaned / job.dirtTotal * 1000) / 10
		end
		table.insert(jobList, row)
	end
	R.StateUpdate:FireClient(player, {
		coins = d.coins, level = d.level, xp = math.floor(d.xp), xpNext = xpForNext(d.level),
		tank = math.floor(d.tank), tankMax = tankMax(d),
		nozzle = d.nozzle, foamOn = d.foamOn,
		owned = { jet = d.owned.jet, turbo = d.owned.turbo, surface = d.owned.surface, foam = d.owned.foam },
		tiers = { pressure = d.tiers.pressure, tank = d.tiers.tank, hose = d.tiers.hose },
		hoseRange = hoseRange(d),
		location = d.job and "site" or "hub",
		site = d.job and { slot = d.job.slot, jobId = d.job.id } or nil,
		hubPos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z }, -- spawn centre; jobs are UI-only (TAKE A JOB)
		shopPos = { x = CONFIG.ShopPos.X, z = CONFIG.ShopPos.Z },
		truck = truck.stateFor(player, d),
		job = jobState, jobs = jobList, prices = nextPrices(d),
		jobsDone = d.jobsDone, contract = contractFor(d),
		demoDone = d.demoDone == true, demoCleared = d.demoCleared or 0,
		demoGoal = CONFIG.demoGoal or 110, demoPos = CONFIG.demoPos,
		lastFinish = d.lastFinish, -- SWEEP-B explicit finish stamp (client banner/NEXT JOB)
		settings = { volume = d.settings.volume, muted = d.settings.muted,
			particles = d.settings.particles, shake = d.settings.shake, hints = d.settings.hints,
			detail = d.settings.detail or "high", textScale = d.settings.textScale or 1,
			reducedMotion = d.settings.reducedMotion == true,
			colorblind = d.settings.colorblind == true, promptKey = d.settings.promptKey or "E",
			hoseRing = d.settings.hoseRing ~= false },
		trophies = CONFIG.achievementsFor(d), env = CONFIG.envState(),
		coop = CONFIG.coopStateFor(player, d, d.job),
		bigSites = { active = CONFIG.bigQueue.active(), cap = CONFIG.bigQueue.cap(), queued = #CONFIG.bigQueue },
		fundLevel = d.fundLevel or 0,
		weekly = CONFIG.weeklyFor(d),
		prestige = { enabled = CONFIG.prestigeEnabled(), count = d.prestige or 0,
			minLevel = CONFIG.Prestige.MinLevel },
		season = CONFIG.seasonalState(), -- round 7 table (was variant string/nil)
		career = careerFor(d),
		workers = d.workers or {}, workerDefs = CONFIG.workerDefsPayload(),
	})
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Coins.Value = d.coins
		ls.Level.Value = d.level
	end
	return #jobList
end

function sendState(player)
	truck.sendState = sendState -- drive loop speedometer updates
	local d = playerData[player]
	if not d then return end
	local ok, jobCount = pcall(CONFIG._sendStateFull, player)
	if ok then
		-- info-once per player+jobCount: sendState fires on spray
		-- ticks + the 5s broadcast, printing every time flooded Play
		-- output and buried real errors.
		CONFIG._stateLogged = CONFIG._stateLogged or {}
		if CONFIG._stateLogged[player] ~= jobCount then
			CONFIG._stateLogged[player] = jobCount
			print("[Muse PW] state sent jobs=" .. tostring(jobCount)
				.. " player=" .. tostring(player.Name))
		end
		return
	end
	warn("[Muse PW] full sendState failed, sending minimal jobs fallback: "
		.. tostring(jobCount))
	-- Minimal fallback: built only from fields that cannot error
	-- (plain data + jobOrder templates). jobs ALWAYS load.
	local ok2, err2 = pcall(function()
		local jobList = {}
		for _, job in ipairs(jobOrder) do
			table.insert(jobList, {
				id = job.id, name = job.name, level = job.level,
				pay = job.pay, estMinutes = job.estMinutes,
				sizeLabel = job.sizeLabel, tier = job.tier,
				finishPct = job.finishPct, bonusAtPct = job.bonusAtPct,
				thresholds = CONFIG.thresholdsFor(job.finishPct, job.bonusAtPct),
					locked = (d.level or 1) < (job.level or 1),
				taken = false, cooldown = 0,
			})
		end
		R.StateUpdate:FireClient(player, {
			coins = d.coins or 0, level = d.level or 1,
			demoDone = d.demoDone == true, demoCleared = d.demoCleared or 0,
			demoGoal = CONFIG.demoGoal or 110, demoPos = CONFIG.demoPos,
			jobs = jobList, job = nil,
			location = d.job and "site" or "hub",
		})
		print("[Muse PW] state fallback sent jobs=" .. #jobList
			.. " player=" .. tostring(player.Name))
	end)
	if not ok2 then
		warn("[Muse PW] minimal sendState fallback ALSO failed: " .. tostring(err2))
	end
end

local function addXP(player, amount)
	local d = playerData[player]
	if not d or type(amount) ~= "number" or amount ~= amount
		or amount == math.huge or amount < 0 then return end
	d.xp += amount
	local guard = 0 -- WAVE3: corrupt xp must never spin this loop forever
	local leveled = false
	while d.xp >= xpForNext(d.level) and d.level < 99 and guard < 120 do
		guard += 1
		d.xp -= xpForNext(d.level)
		d.level += 1
		leveled = true
		toast(player, "Level up! You are now level " .. d.level)
	end
	-- At the level cap xp used to accumulate without bound
	-- (payload xpNext stayed finite, load clamp silently cut it
	-- to 5000 on rejoin). Pin it at the cap threshold instead.
	if d.level >= 99 then d.xp = math.min(d.xp, xpForNext(99)) end
	-- Level is an achievement input (Seasoned = level 10) and spray
	-- XP is the only path that moves it outside finish/buy/crew-net,
	-- which already achCheck. Only on an actual level-up: addXP
	-- itself fires per dirt cell killed.
	if leveled and CONFIG.achCheck then CONFIG.achCheck(player, d) end
end

---------------------------------------------------------------- DATASTORE (session-locked, no-wipe on load failure)
local store = nil
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)

local function serialize(d, releasing)
	-- Snapshot-copy every nested table: _writeSave yields inside
	-- UpdateAsync, and a buy/hire/settings change landing during
	-- that yield used to mutate the in-flight payload through the
	-- shared reference (new tier/worker in the write, old coins
	-- beside it -- a crash then banked the upgrade for free).
	-- The payload must be exactly the state at write start; the
	-- coalesced trailing write carries anything newer.
	local function copyFlat(t)
		local out = {}
		if type(t) == "table" then for k, v in pairs(t) do out[k] = v end end
		return out
	end
	local workers = {}
	for id, w in pairs(d.workers or {}) do workers[id] = copyFlat(w) end
	local savedJob = nil
	if d.savedJob then
		savedJob = copyFlat(d.savedJob)
		local cleaned = {}
		for i, idx in ipairs(d.savedJob.cleaned or {}) do cleaned[i] = idx end
		savedJob.cleaned = cleaned
	end
	return {
		coins = d.coins, level = d.level, xp = d.xp,
		nozzle = d.nozzle, foamOn = d.foamOn,
		owned = copyFlat(d.owned), tiers = copyFlat(d.tiers), jobsDone = d.jobsDone, demoDone = d.demoDone == true,
		settings = copyFlat(d.settings), totalEarned = d.totalEarned, bestPct = d.bestPct,
		contractDay = d.contractDay, contractDone = d.contractDone,
		rankPoints = d.rankPoints, fundLevel = d.fundLevel,
		prestige = d.prestige, weekIdx = d.weekIdx,
		weekProg = d.weekProg, weekDone = d.weekDone, weeklyEver = d.weeklyEver == true,
		savedJob = savedJob, workers = workers,
		lock = (not releasing and game.JobId ~= "") and { jobId = game.JobId, time = os.time() } or nil,
	}
end

-- SAVE/RESUME in-progress job (35-min projects must survive leaving).
-- Persisted shape: { v, jobId, dirtTotal, cleaned = {patch indices},
-- bonusActive, bonusDone }. Patch index = position in job.dirt, which is
-- deterministic across servers (seeded build, static surfaces); v +
-- dirtTotal guard against surface-layout changes between versions.
-- One saved slot per player. Taking a different job warns, and the slot is
-- only overwritten once the new job actually saves cleaned progress, so
-- peeking at another job never destroys saved work. Finishing clears it.
-- Sites are private and rebuild fresh; the saved cleaned set
-- applies to the fresh dirt when the player retakes the job.
local function validateSavedJob(raw)
	if type(raw) ~= "table" or type(raw.jobId) ~= "string" then return nil end
	local job = jobs[raw.jobId]
	if not job then return nil end
	if raw.v ~= CONFIG.SaveSurfaceVersion then return nil end
	if raw.dirtTotal ~= job.dirtTotal then return nil end
	if type(raw.cleaned) ~= "table" then return nil end
	local seen, cleaned, scanned = {}, {}, 0
	for _, idx in pairs(raw.cleaned) do
		scanned += 1
		if scanned > job.dirtTotal * 2 then return nil end -- corrupt/huge: discard
		if type(idx) == "number" and idx == math.floor(idx)
			and idx >= 1 and idx <= job.dirtTotal and not seen[idx] then
			seen[idx] = true
			table.insert(cleaned, idx)
		end
	end
	if #cleaned == 0 then return nil end
	table.sort(cleaned)
	local crewNetPaid = tonumber(raw.crewNetPaid) or 0
	if crewNetPaid ~= crewNetPaid then crewNetPaid = 0 end
	return {
		v = CONFIG.SaveSurfaceVersion, jobId = raw.jobId, dirtTotal = job.dirtTotal,
		cleaned = cleaned,
		bonusActive = raw.bonusActive == true, bonusDone = raw.bonusDone == true,
		crewNetPaid = math.clamp(math.floor(crewNetPaid), 0, job.pay),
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
	-- PW round 12 perf: every saveData call (nozzle switch, foam,
	-- settings, crew minute, autosave...) rescanned all dirt to
	-- rebuild the cleaned list. Cells only die, so an unchanged
	-- dirtLeft means the snapshot list is identical; only the
	-- cheap scalar fields can have moved -- refresh those.
	if d.savedJob and d.savedJob.jobId == job.id
		and job._snapLeft == job.dirtLeft
		and job._snapFor == d.savedJob then
		d.savedJob.bonusActive = job.bonusAnnounced
		d.savedJob.bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct
		d.savedJob.crewNetPaid = job.crewNetPaid or 0
		return
	end
	local cleaned = {}
	for i, patch in ipairs(job.dirt) do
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
		v = CONFIG.SaveSurfaceVersion, jobId = job.id, dirtTotal = job.dirtTotal,
		cleaned = cleaned,
		bonusActive = job.bonusAnnounced,
		bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct,
		crewNetPaid = job.crewNetPaid or 0, -- cap survives leave/resume (no reset farm)
	}
	job._snapLeft, job._snapFor = job.dirtLeft, d.savedJob
end

local function loadData(player)
	local d = defaultData()
	playerData[player] = d
	if not store then
		d._loadSettled = true -- no-store (Studio API off): play on defaults at once
		task.delay(2, function()
			if player.Parent and playerData[player] == d then
				toast(player, "Could not reach your save -- progress in this session will not save. Rejoin to try again.")
			end
		end)
		return d
	end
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
		d._loadSettled = true -- failed/locked load: defaults, never save, but playable
		task.delay(2, function()
			if player.Parent and playerData[player] == d then
				toast(player, (ok and saved == nil)
					and "Your save is locked in another server - progress here will not save."
					or "Could not load your save -- progress in this session will not save. Rejoin to try again.")
			end
		end)
		return d
	end
	d.canSave = true
	d.loaded = true
	-- WAVE3 save fuzz: finite-only, hard caps. NaN/inf/1e308 in a corrupt
	-- or old save must never grant infinite money or hang addXP.
	local function sane(v, lo, hi, fallback)
		if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
			return fallback
		end
		return math.clamp(v, lo, hi)
	end
	d.coins = math.floor(sane(saved.coins, 0, 100000000, 0)) -- was 10M: a legit late save above it silently lost coins on reload
	d.level = math.floor(sane(saved.level, 1, 99, 1))
	d.xp = sane(saved.xp, 0, 5000, 0)
	-- A legit save always has xp < xpForNext(level) (addXP
	-- subtracts on level-up; cap pins at 99). Anything above is
	-- corrupt/legacy and overflowed the client xp bar until the
	-- next gain -- clamp to just under the threshold.
	d.xp = math.min(d.xp, xpForNext(d.level) - (d.level >= 99 and 0 or 0.01))
	if type(saved.owned) == "table" then
		for k in pairs(d.owned) do d.owned[k] = saved.owned[k] == true end
	end
	if type(saved.tiers) == "table" then
		d.tiers.pressure = math.floor(sane(saved.tiers.pressure, 0, #PRESSURE_PRICE, 0))
		d.tiers.tank = math.floor(sane(saved.tiers.tank, 0, #TANK_PRICE, 0))
		d.tiers.hose = math.floor(sane(saved.tiers.hose, 0, #HOSE_PRICE, 0))
	end
	if type(saved.nozzle) == "string" and NOZZLES[saved.nozzle]
		and (saved.nozzle == "fan" or d.owned[saved.nozzle]) then
		d.nozzle = saved.nozzle
	end
	d.foamOn = saved.foamOn == true and d.owned.foam
	d.jobsDone = math.floor(sane(saved.jobsDone, 0, 100000, 0))
	d.demoDone = saved.demoDone == true or d.jobsDone > 0 -- old saves skip demo
	d.rankPoints = math.floor(sane(saved.rankPoints, 0, 300000, d.jobsDone)) -- old saves: count as points
	d.fundLevel = math.floor(sane(saved.fundLevel, 0, 999, 0))
	d.prestige = math.floor(sane(saved.prestige, 0, 50, 0))
	d.weekIdx = math.floor(sane(saved.weekIdx, 0, 100000, 0))
	d.weekProg = math.floor(sane(saved.weekProg, 0, 1000, 0))
	d.weekDone = saved.weekDone == true
	d.weeklyEver = saved.weeklyEver == true or d.weekDone -- old saves: a done week stays earned
	d.contractDay = math.floor(sane(saved.contractDay, 0, 100000, 0))
	d.contractDone = saved.contractDone == true
	if type(saved.settings) == "table" then
		local v = tonumber(saved.settings.volume)
		if v and v == v then d.settings.volume = math.clamp(v, 0, 1) end
		d.settings.muted = saved.settings.muted == true
		d.settings.particles = saved.settings.particles ~= false
		d.settings.shake = saved.settings.shake ~= false
		d.settings.hints = saved.settings.hints ~= false
		d.settings.detail = saved.settings.detail == "balanced" and "balanced" or "high"
		-- round 8 a11y fuzz: whitelist/clamp, garbage -> defaults
		local ts = tonumber(saved.settings.textScale)
		d.settings.textScale = (ts and ts == ts) and math.clamp(ts, 0.85, 1.45) or 1
		d.settings.reducedMotion = saved.settings.reducedMotion == true
		d.settings.colorblind = saved.settings.colorblind == true
		d.settings.promptKey = ({ E = true, F = true, Q = true, R = true })[saved.settings.promptKey]
			and saved.settings.promptKey or "E"
		d.settings.hoseRing = saved.settings.hoseRing ~= false
	end
	d.totalEarned = math.floor(sane(saved.totalEarned, 0, 100000000, 0))
	d.bestPct = sane(saved.bestPct, 0, 100, 0)
	d.savedJob = validateSavedJob(saved.savedJob)
	-- PW proof round 3 (checklist gap 8): a saved job that no
	-- longer validates (surface-version bump / dirt layout change
	-- after an update) used to vanish silently -- the player just
	-- found their 60% house gone. Say so once, by name.
	-- Any discarded slot that held real progress gets the toast:
	-- version bump, dirt-layout change, removed/disabled job, or a
	-- corrupt cleaned list. An empty slot (no cleaned cells) is
	-- not progress and stays silent. Only the saved job is ever
	-- discarded here -- coins/level/gear/crew load as normal.
	local rawSaved = saved.savedJob
	local hadProgress = type(rawSaved) == "table"
		and type(rawSaved.jobId) == "string"
		and ((type(rawSaved.cleaned) == "table" and #rawSaved.cleaned > 0)
			or (rawSaved.cleaned ~= nil and type(rawSaved.cleaned) ~= "table"))
	if not d.savedJob and hadProgress then
		local gone = jobs[rawSaved.jobId]
		local lostNote = ""
		if gone and type(rawSaved.cleaned) == "table" and gone.dirtTotal > 0 then
			lostNote = string.format(" (%.1f%% clean)",
				math.min(100, #rawSaved.cleaned / gone.dirtTotal * 100))
		end
		task.delay(4, function()
			if playerData[player] == d then
				toast(player, string.format(
					"Your saved progress on %s%s expired after a game update and could not be restored -- sorry! Coins, level, gear and crew are untouched; retake it fresh in TAKE A JOB.",
					gone and gone.name or "a saved job", lostNote))
			end
		end)
	end
	d.workers = CONFIG.sanitizeWorkers(saved.workers)
	d._achSeen = nil -- real save: re-seed baseline from loaded fields
	CONFIG.achCheck(player, d) -- seed achievement baseline (no toast)
	-- CREW-A first buy: pre-grant saves (no job done, nothing bought)
	-- top up to the cheapest upgrade so minute 1 always has a buy.
	-- Round 9: hired crew counts as "bought" too -- without it, a
	-- save that somehow held crew + <250 coins (old balance, admin
	-- grant) would re-top-up on every rejoin.
	local hasCrew = false
	for _, w in pairs(d.workers or {}) do if w.hired then hasCrew = true end end
	if d.jobsDone == 0 and d.tiers.pressure == 0 and d.tiers.tank == 0
		and d.tiers.hose == 0 and not d.owned.jet and not d.owned.turbo
		and not d.owned.surface and not d.owned.foam and (d.fundLevel or 0) == 0
		and not hasCrew then
		d.coins = math.max(d.coins, HOSE_PRICE[1])
	end
	d.tank = tankMax(d)
	d._loadSettled = true
	return d
end

-- Save coalescing (PW server round): alternating real changes
-- (nozzle fan<->jet, foam on/off, crew role A<->B, settings flips)
-- each called saveData, i.e. an UpdateAsync every 0.3-0.35s per
-- player -- DataStore throttling territory, and concurrent writes
-- could land out of order and roll coins/gear back. Now: leading
-- edge writes at once, further requests inside SaveMinInterval
-- coalesce into ONE trailing write that serializes the LATEST
-- state at write time; a write in flight marks dirty instead of
-- racing a second write. Releasing saves (PlayerRemoving /
-- BindToClose) flush synchronously, waiting out any in-flight
-- write first, so leaving never loses the coalesced tail.
-- Non-releasing writes run spawned: callers (finish/buy/spray)
-- no longer yield on the DataStore mid-handler.
function CONFIG._writeSave(player, d, releasing) -- on CONFIG: 200-local cap
	if d._saveWriting then
		d._saveDirty = true
		if releasing then d._saveReleasing = true end
		return false
	end
	d._saveWriting = true
	d._saveDirty = false
	d._lastSaveWriteAt = os.clock()
	if playerData[player] == d then refreshSavedJob(player) end
	local payload = serialize(d, releasing or d._saveReleasing)
	local key = "Player_" .. player.UserId
	local ok, result = pcall(function()
		return store:UpdateAsync(key, function(old)
			if type(old) == "table" and type(old.lock) == "table"
				and game.JobId ~= "" and old.lock.jobId ~= game.JobId
				and os.time() - (old.lock.time or 0) < 180 then
				return nil -- another session took the lock; do not overwrite
			end
			return payload
		end)
	end)
	d._saveWriting = false
	-- Round 9 save-safety: an aborted save (transform returned nil
	-- = another live session now holds the lock, e.g. this server
	-- missed an autosave cycle and the 180s lock lapsed) used to
	-- fail silently and RETRY every autosave -- and once the other
	-- session's lock aged past 180s, this stale session would
	-- overwrite its newer progress. Stop saving here for good and
	-- say so; the other session's save is the surviving one.
	if ok and result == nil and game.JobId ~= "" then
		d.canSave = false
		d._saveDirty = false
		toast(player, "Your save is now active in another server -- progress here will not save. Rejoin to keep playing on your saved progress.")
		return true
	end
	if not ok then
		-- Transient DataStore error: stay dirty; the trailing
		-- timer (or leave/BindToClose flush) retries with the
		-- latest state instead of dropping this save silently.
		-- Backoff streak: a DataStore outage otherwise retried
		-- every SaveMinInterval per player, feeding the throttle
		-- that caused the failures.
		d._saveDirty = true
		d._saveFailStreak = (d._saveFailStreak or 0) + 1
		if playerData[player] == d then CONFIG._scheduleSaveFlush(player, d) end
		return false
	end
	d._saveFailStreak = 0
	if releasing then d._saveReleasing = false end
	return true
end

function CONFIG._scheduleSaveFlush(player, d)
	if d._saveFlushQueued then return end
	d._saveFlushQueued = true
	local wait = math.max(0.1, CONFIG.SaveMinInterval
		- (os.clock() - (d._lastSaveWriteAt or -99)) + 0.05)
	local streak = d._saveFailStreak or 0
	if streak > 0 then -- error backoff, capped at a minute
		wait = math.max(wait, math.min(60, CONFIG.SaveMinInterval * 2 ^ streak))
	end
	task.delay(wait, function()
		d._saveFlushQueued = false
		-- Dropped if the player left (their releasing flush
		-- already wrote, or failed and must not let a stale
		-- table overwrite a rejoined session's newer save).
		if not d._saveDirty or not d.canSave or not store then return end
		if playerData[player] ~= d then return end
		if d._saveWriting
			or os.clock() - (d._lastSaveWriteAt or -99) < CONFIG.SaveMinInterval then
			CONFIG._scheduleSaveFlush(player, d) -- still busy/early: re-arm
			return
		end
		task.spawn(CONFIG._writeSave, player, d, false)
	end)
end

local function saveData(player, releasing)
	local d = playerData[player]
	if not d then return end
	-- PW proof round 5: snapshot the in-progress job into memory
	-- BEFORE the persistence gate. With no DataStore (Studio API
	-- access off) or a session-locked save, refreshSavedJob never
	-- ran, so leave -> retake in the SAME session resumed at 0%
	-- while the leave toast claimed "progress saved". The slot
	-- now always snapshots; only the DataStore write stays gated
	-- (load-failure no-wipe rule unchanged).
	refreshSavedJob(player) -- persist in-progress job with every save
	d.lastProgressSave = os.clock()
	d.progressSavePending = false
	if not d.canSave or not store then return end
	d._saveDirty = true
	if releasing then
		-- Flush NOW, in this thread (PlayerRemoving teardown and
		-- BindToClose accounting both rely on completion), but
		-- never race an in-flight coalesced write: wait it out
		-- (capped well inside the BindToClose window) so the
		-- releasing payload is the last one to land.
		local waited = 0
		while d._saveWriting and waited < 20 do
			task.wait(0.1)
			waited += 0.1
		end
		-- One retry on a transient write error: the trailing
		-- flush drops once playerData clears on leave, so a
		-- single failed releasing write used to lose the tail
		-- (last buy / finish pay / saved %) with no second try.
		if not CONFIG._writeSave(player, d, true)
			and not d._saveWriting and d.canSave and store then
			task.wait(1)
			CONFIG._writeSave(player, d, true)
		end
		return
	end
	if d._saveWriting
		or os.clock() - (d._lastSaveWriteAt or -99) < CONFIG.SaveMinInterval then
		CONFIG._scheduleSaveFlush(player, d) -- coalesce into the trailing write
		return
	end
	task.spawn(CONFIG._writeSave, player, d, false) -- leading edge, no caller yield
end

---------------------------------------------------------------- WAND TOOL (5 visual tiers by pressure)
local TIER_COLORS = {
	-- tier 0 was gray (140,146,154): Bobby's held gun read white/
	-- part-built. Starter gun is now teal/orange like the brand.
	[0] = Color3.fromRGB(0, 168, 168), Color3.fromRGB(52, 130, 220), Color3.fromRGB(64, 190, 110),
	Color3.fromRGB(240, 130, 40), Color3.fromRGB(250, 196, 40),
}
local NOZZLE_TIP_COLORS = {
	fan = Color3.fromRGB(120, 200, 240), jet = Color3.fromRGB(240, 160, 60),
	turbo = Color3.fromRGB(220, 60, 60), surface = Color3.fromRGB(90, 200, 120),
}

local function toolPart(tool, handle, size, offset, color, material, shape, mesh, name)
	local p = Instance.new("Part")
	if name then p.Name = name end
	p.Size = size
	p.CFrame = offset
	p.Color = color
	p.Material = material
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.Massless = true
	if shape then p.Shape = shape end
	if mesh then
		-- never assign an invalid MeshType (there is no Cone member);
		-- anything unrecognised falls back to Cylinder
		local valid = mesh == Enum.MeshType.Cylinder or mesh == Enum.MeshType.Wedge
			or mesh == Enum.MeshType.Sphere or mesh == Enum.MeshType.Brick
			or mesh == Enum.MeshType.Head or mesh == Enum.MeshType.Torso
			or mesh == Enum.MeshType.FileMesh
		local m = Instance.new("SpecialMesh")
		m.MeshType = valid and mesh or Enum.MeshType.Cylinder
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
	-- Preserve equipped state: buying / switching nozzle used to dump
	-- the wand back in the backpack, forcing a re-equip every time.
	local wasEquipped = player.Character
		and player.Character:FindFirstChild("PressureWand") ~= nil
	for _, loc in ipairs({ backpack, player.Character }) do
		if loc then
			local old = loc:FindFirstChild("PressureWand")
			if old then old:Destroy() end
		end
	end
	local tier = d.tiers.pressure
	local color = TIER_COLORS[tier]
	local tool = Instance.new("Tool")
	tool.Name = "PressureWand"
	tool.ToolTip = "Pressure Wand - hold click and aim"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.45, 1.7, 0.45)
	handle.Color = C.black
	handle.Material = Enum.Material.Rubber
	handle.Anchored = false
	handle.CanCollide = false
	handle.CanQuery = false
	handle.Massless = true
	handle.Parent = tool
	-- PRESSURE GUN (Bobby 2026-12-31: "add a pressure washing gun...
	-- make the water come from the pressure washer nozzle"). Modeled
	-- gun: ribbed grip, trigger + guard, pump body w/ vents + gauge,
	-- fore-grip, shrouded lance, nozzle head per type, hose inlet at
	-- the grip base. The NozzleTip attachment sits EXACTLY at the
	-- nozzle face; the client stream/particles originate there (the
	-- old fallback origin was handle + LookVector*1.4, i.e. inside
	-- the barrel near the hand). Water rate/mask math untouched.
	local barrelLen = 2.6 + tier * 0.55
	local tipColor = NOZZLE_TIP_COLORS[d.nozzle] or NOZZLE_TIP_COLORS.fan
	local darkMetal = Color3.fromRGB(52, 56, 64)
	-- grip ribs + pommel + hose inlet coupler at grip base
	for i = 0, 2 do
		toolPart(tool, handle, Vector3.new(0.56, 0.16, 0.56),
			CFrame.new(0, -0.45 + i * 0.42, 0) * CFrame.Angles(0, 0, math.rad(90)),
			darkMetal, Enum.Material.Rubber, Enum.PartType.Cylinder, nil, "GripRib")
	end
	toolPart(tool, handle, Vector3.new(0.62, 0.3, 0.62), CFrame.new(0, -0.95, 0.08),
		Color3.fromRGB(255, 122, 26), Enum.Material.Metal, Enum.PartType.Cylinder, nil, "Pommel")
	toolPart(tool, handle, Vector3.new(0.58, 0.22, 0.58), CFrame.new(0, 0.62, 0)
		* CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(255, 122, 26), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, nil, "GripBand")
	toolPart(tool, handle, Vector3.new(0.34, 0.7, 0.34),
		CFrame.new(0, -1.25, 0.28) * CFrame.Angles(math.rad(38), 0, 0),
		C.metal, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "HoseInlet")
	-- pump body + top rail + side panels/vents
	toolPart(tool, handle, Vector3.new(0.85 + tier * 0.12, 1.1, 2.1), CFrame.new(0, 1.05, -0.55),
		color, Enum.Material.Metal, nil, nil, "GunBody")
	toolPart(tool, handle, Vector3.new(0.4, 0.22, 1.9), CFrame.new(0, 1.7, -0.55),
		darkMetal, Enum.Material.Metal, nil, nil, "TopRail")
	for _, sx in ipairs({ -1, 1 }) do
		toolPart(tool, handle, Vector3.new(0.1, 0.7, 1.5),
			CFrame.new(sx * (0.46 + tier * 0.06), 1.0, -0.5),
			Color3.fromRGB(255, 122, 26), Enum.Material.Metal, nil, nil, "SidePanel")
		for v = 0, 2 do
			toolPart(tool, handle, Vector3.new(0.08, 0.12, 0.7),
				CFrame.new(sx * (0.52 + tier * 0.06), 1.28 - v * 0.26, -0.15),
				C.black, Enum.Material.SmoothPlastic, nil, nil, "Vent")
		end
	end
	-- trigger + guard (in front of the grip, under the body)
	toolPart(tool, handle, Vector3.new(0.16, 0.85, 0.3),
		CFrame.new(0, 0.42, -0.52) * CFrame.Angles(math.rad(-18), 0, 0),
		C.red, Enum.Material.SmoothPlastic, nil, nil, "Trigger")
	toolPart(tool, handle, Vector3.new(0.14, 0.14, 1.05), CFrame.new(0, 0.02, -0.55),
		darkMetal, Enum.Material.Metal, nil, nil, "TriggerGuard")
	toolPart(tool, handle, Vector3.new(0.14, 0.62, 0.14),
		CFrame.new(0, 0.28, -1.02) * CFrame.Angles(math.rad(16), 0, 0),
		darkMetal, Enum.Material.Metal, nil, nil, "TriggerGuardFront")
	-- detergent/foam canister under the body (foam = bigger, white)
	toolPart(tool, handle, Vector3.new(0.8, 1.3, 0.8),
		CFrame.new(0, 0.18, -1.25) * CFrame.Angles(0, 0, math.rad(90)),
		d.owned.foam and Color3.fromRGB(120, 220, 240) or Color3.fromRGB(90, 170, 230),
		Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, nil, "FoamBottle")
	toolPart(tool, handle, Vector3.new(0.34, 0.3, 0.34),
		CFrame.new(0, 0.78, -1.25) * CFrame.Angles(0, 0, math.rad(90)),
		darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "BottleCap")
	-- fore-grip under the lance root
	toolPart(tool, handle, Vector3.new(0.42, 1.15, 0.42),
		CFrame.new(0, 0.62, -1.95) * CFrame.Angles(math.rad(14), 0, 0),
		C.black, Enum.Material.Rubber, Enum.PartType.Cylinder, nil, "ForeGrip")
	toolPart(tool, handle, Vector3.new(0.5, 0.35, 0.7), CFrame.new(0, 1.18, -1.9),
		darkMetal, Enum.Material.Metal, nil, nil, "ForeGripMount")
	-- shrouded lance: fat shroud at root, slim lance to the nozzle
	toolPart(tool, handle, Vector3.new(0.52, 1.7, 0.52),
		CFrame.new(0, 1.25, -2.15) * CFrame.Angles(math.rad(90), 0, 0),
		color, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "LanceShroud")
	local lance = toolPart(tool, handle, Vector3.new(0.3, barrelLen, 0.3),
		CFrame.new(0, 1.25, -1.6 - barrelLen / 2) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(214, 220, 228), Enum.Material.Metal, Enum.PartType.Cylinder, nil, "Lance")
	lance.Reflectance = 0.45 -- bright silver lance, never white/gray
	toolPart(tool, handle, Vector3.new(0.56, 0.42, 0.56),
		CFrame.new(0, 1.25, -1.72 - barrelLen) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(198, 152, 66), Enum.Material.Metal, Enum.PartType.Cylinder, nil, "BrassNozzleCollar")
	for i = 0, 1 do -- muzzle rings
		toolPart(tool, handle, Vector3.new(0.44, 0.22, 0.44),
			CFrame.new(0, 1.25, -1.78 - barrelLen + i * 0.34) * CFrame.Angles(math.rad(90), 0, 0),
			darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "MuzzleRing")
	end
	-- nozzle head per type; tipZ = exact water origin (handle-local)
	local tipZ = -2.05 - barrelLen
	if d.nozzle == "jet" then -- long narrow cone + pinhole face
		toolPart(tool, handle, Vector3.new(0.52, 1.15, 0.52),
			CFrame.new(0, 1.25, -1.95 - barrelLen) * CFrame.Angles(math.rad(-90), 0, 0),
			tipColor, Enum.Material.Metal, nil, Enum.MeshType.Cylinder, "NozzleHead") -- cylinder nozzle tip (Roblox has no cone MeshType)
		tipZ = -2.55 - barrelLen
	elseif d.nozzle == "turbo" then -- bulbous rotating head, angled side jets
		toolPart(tool, handle, Vector3.new(0.95, 0.95, 0.95),
			CFrame.new(0, 1.25, -1.95 - barrelLen),
			tipColor, Enum.Material.Metal, Enum.PartType.Ball, nil, "NozzleHead")
		for _, a in ipairs({ 35, 155, 275 }) do
			local rad = math.rad(a)
			toolPart(tool, handle, Vector3.new(0.3, 0.55, 0.3),
				CFrame.new(math.cos(rad) * 0.42, 1.25 + math.sin(rad) * 0.42, -2.2 - barrelLen)
					* CFrame.Angles(math.rad(-90), 0, rad),
				darkMetal, Enum.Material.Metal, nil, Enum.MeshType.Cylinder, "TurboJet")
		end
		tipZ = -2.5 - barrelLen
	elseif d.nozzle == "surface" then -- wide flat cleaner disc + skirt
		toolPart(tool, handle, Vector3.new(0.45, 0.8, 0.45),
			CFrame.new(0, 1.25, -1.9 - barrelLen) * CFrame.Angles(math.rad(90), 0, 0),
			darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "SurfaceNeck")
		toolPart(tool, handle, Vector3.new(0.42, 3.1, 3.1),
			CFrame.new(0, 1.25, -2.35 - barrelLen) * CFrame.Angles(0, math.rad(90), 0),
			tipColor, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "NozzleHead")
		toolPart(tool, handle, Vector3.new(0.3, 3.35, 3.35),
			CFrame.new(0, 1.25, -2.58 - barrelLen) * CFrame.Angles(0, math.rad(90), 0),
			darkMetal, Enum.Material.Rubber, Enum.PartType.Cylinder, nil, "SurfaceSkirt")
		tipZ = -2.75 - barrelLen
	else -- fan: flat wide wedge tip (fan spray reads from the shape)
		toolPart(tool, handle, Vector3.new(0.62, 0.62, 0.62),
			CFrame.new(0, 1.25, -1.85 - barrelLen) * CFrame.Angles(math.rad(90), 0, 0),
			darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "NozzleCollar")
		local fan = toolPart(tool, handle, Vector3.new(1.25, 0.34, 0.85),
			CFrame.new(0, 1.25, -2.25 - barrelLen),
			tipColor, Enum.Material.Metal, nil, nil, "NozzleHead")
		fan.Shape = Enum.PartType.Block
		tipZ = -2.7 - barrelLen
	end
	-- THE origin: client stream + particles start exactly here
	local tipAtt = Instance.new("Attachment")
	tipAtt.Name = "NozzleTip"
	tipAtt.Position = Vector3.new(0, 1.25, tipZ)
	tipAtt.Parent = handle
	local inletAtt = Instance.new("Attachment")
	inletAtt.Name = "HoseInlet"
	inletAtt.Position = Vector3.new(0, -1.45, 0.48)
	inletAtt.Parent = handle
	if tier >= 2 then -- side pressure tanks appear from tier 2
		for _, sx in ipairs({ -0.78, 0.78 }) do
			toolPart(tool, handle, Vector3.new(0.55, 1.7, 0.55),
				CFrame.new(sx, 0.9, -0.4) * CFrame.Angles(0, 0, math.rad(90)),
				color, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "SideTank")
			toolPart(tool, handle, Vector3.new(0.6, 0.22, 0.6),
				CFrame.new(sx, 1.82, -0.4) * CFrame.Angles(0, 0, math.rad(90)),
				darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, nil, "SideTankCap")
		end
	end
	if tier >= 4 then -- gold crown ring on the max pump
		toolPart(tool, handle, Vector3.new(1.15, 0.4, 1.15),
			CFrame.new(0, 1.85, -0.5) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 220, 90), Enum.Material.Neon, Enum.PartType.Cylinder, nil, "CrownRing")
	end
	-- hose coil on the body grows/recolors with hose tier (the live
	-- hose to the backpack tank is drawn client-side, sagging)
	local hoseColors = { [0] = Color3.fromRGB(70, 74, 82), Color3.fromRGB(52, 130, 220),
		Color3.fromRGB(64, 190, 110), Color3.fromRGB(250, 196, 40) }
	for i = 0, 1 + d.tiers.hose do
		toolPart(tool, handle, Vector3.new(0.85 + i * 0.16, 0.22, 0.85 + i * 0.16),
			CFrame.new(0, 0.62, 0.52) * CFrame.Angles(math.rad(90), 0, 0),
			hoseColors[d.tiers.hose], Enum.Material.Rubber, Enum.PartType.Cylinder, nil, "HoseCoil")
	end
	if tier >= 1 then -- pressure gauge dial + needle
		toolPart(tool, handle, Vector3.new(0.55, 0.18, 0.55),
			CFrame.new(0, 1.9, -0.15) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(240, 244, 248), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder, nil, "Gauge")
		toolPart(tool, handle, Vector3.new(0.08, 0.34, 0.08),
			CFrame.new(0, 2.0, -0.15) * CFrame.Angles(0, 0, math.rad(-30 - tier * 28)),
			C.red, Enum.Material.SmoothPlastic, nil, nil, "GaugeNeedle")
	end
	-- WAVE2 cosmetic tiers by career rank: stripe rings climb the
	-- lance (1 per rank past Rookie), gold finial at Crew Chief.
	local rankIdx = 1
	for i, r in ipairs(RANKS) do if (d.rankPoints or 0) >= r.jobs then rankIdx = i end end
	local rankCols = { Color3.fromRGB(150, 156, 164), Color3.fromRGB(196, 138, 82),
		Color3.fromRGB(198, 204, 212), Color3.fromRGB(64, 190, 160),
		Color3.fromRGB(90, 160, 240), Color3.fromRGB(255, 220, 90) }
	for i = 2, rankIdx do
		toolPart(tool, handle, Vector3.new(0.46, 0.26, 0.46),
			CFrame.new(0, 1.25, -2.35 - (i - 2) * 0.5) * CFrame.Angles(math.rad(90), 0, 0),
			rankCols[i], Enum.Material.Metal, Enum.PartType.Cylinder, nil, "RankRing")
	end
	if rankIdx >= 6 then
		toolPart(tool, handle, Vector3.new(0.7, 0.9, 0.7),
			CFrame.new(0, 2.3, -0.5), rankCols[6], Enum.Material.Metal, Enum.PartType.Ball, nil, "RankFinial") -- gold ball finial (Roblox has no cone MeshType)
	end
	tool.Parent = (wasEquipped and player.Character) or backpack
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
		tankPart.Color = Color3.fromRGB(70, 150, 220)
		tankPart.Material = Enum.Material.Metal
		tankPart.Shape = Enum.PartType.Cylinder
		tankPart.Anchored = false
		tankPart.CanCollide = false
		tankPart.CanQuery = false
		tankPart.Massless = true
		tankPart.CFrame = torso.CFrame * CFrame.new(0, 0.1, 1.05) * CFrame.Angles(0, 0, math.rad(90))
		tankPart.Parent = tankModel
		-- tank cap + level stripe + hose port (client hose ends here)
		local function tankExtra(name, size, off, color, shape)
			local q = Instance.new("Part")
			q.Name = name; q.Size = size; q.Color = color
			q.Material = Enum.Material.Metal; q.Anchored = false
			q.CanCollide = false; q.CanQuery = false; q.Massless = true
			if shape then q.Shape = shape end
			q.CFrame = torso.CFrame * off
			q.Parent = tankModel
			local w = Instance.new("WeldConstraint")
			w.Part0 = torso; w.Part1 = q; w.Parent = q
			return q
		end
		tankExtra("TankCap", Vector3.new(0.7, 0.45, 0.7),
			CFrame.new(0, 1.45 * tankScale, 1.05) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(52, 56, 64), Enum.PartType.Cylinder)
		tankExtra("TankStripe", Vector3.new(1.78 * tankScale, 0.35, 1.78 * tankScale),
			CFrame.new(0, -0.5, 1.05) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(245, 245, 250), Enum.PartType.Cylinder)
		tankExtra("TankValve", Vector3.new(0.4, 0.65, 0.4),
			CFrame.new(0.75 * tankScale, -0.9, 1.25) * CFrame.Angles(math.rad(50), 0, math.rad(-30)),
			Color3.fromRGB(52, 56, 64), Enum.PartType.Cylinder)
		local oldPort = torso:FindFirstChild("TankPort")
		if oldPort then oldPort:Destroy() end
		local port = Instance.new("Attachment")
		port.Name = "TankPort"
		port.Position = Vector3.new(0.95 * tankScale, -1.15, 1.45)
		port.Parent = torso
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = torso
		weld.Part1 = tankPart
		weld.Parent = tankPart
		tankModel.Parent = char
	end
end

---------------------------------------------------------------- JOB FLOW
function broadcastState()
	for _, p in ipairs(Players:GetPlayers()) do
		if playerData[p] then
			sendState(p)
		elseif CONFIG._initPlayer and not CONFIG._initing[p] then
			-- Self-heal: a player in Players with no data missed every
			-- join path (early queue + catch-up). The 5s broadcast
			-- initialises them instead of sendState() no-oping forever.
			-- Spawned: init may yield on the DataStore load.
			task.spawn(CONFIG._initPlayer, p)
		end
	end
end

local function teleportPlayer(player, pos, lookPos)
	-- round 4: never teleport a seated driver (anchored HRP would
	-- snap back into the cab on the next drive step)
	if truck.byPlayer[player] then truck.exit(player, false, true) end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then return end
	-- DEEP6: kill velocity so a fall/sprint/drive exit cannot fling
	-- the character through the arrival floor after teleport.
	pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
	pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
	if lookPos then
		root.CFrame = CFrame.lookAt(pos, Vector3.new(lookPos.X, pos.Y, lookPos.Z))
	else
		root.CFrame = CFrame.new(pos)
	end
end

-- v8: send the owner client everything needed to build pixel dirt
-- masks for this site: washable surfaces (world coords), dirt-type
-- weights, deterministic seed, and already-cleaned node positions
-- (resume: client pre-erases discs there; exact % stays server-side).
function sendDirtInit(player, job)
	local template = job.template
	local surfaces = {}
	for i, surf in ipairs(template.surfaces) do
		surfaces[i] = {
			cx = surf.c[1] + job.offX, cy = surf.c[2], cz = surf.c[3] + job.offZ,
			w = surf.w, h = surf.h, facing = surf.facing,
			mud = surf.weights.mud or 0, algae = surf.weights.algae or 0,
			oil = surf.weights.oil or 0, rust = surf.weights.rust or 0,
			tiltDeg = surf.tilt and surf.tilt.deg or 0,
			upZ = surf.tilt and surf.tilt.upZ or 0,
		}
	end
	local seed = 7000
	for i, t in ipairs(jobOrder) do if t.id == job.id then seed = 7000 + i * 131 end end
	if CONFIG.coopEnabled() then
		-- Late-join catch-up: checkpoint snapshot (cleaned + damaged
		-- node positions at snapshot.seq) then replay the bounded
		-- stroke log after it. Live batches carry seq > job.coopSeq
		-- at send time; the client dedupes by seq, so a batch that
		-- races this init can never double-erase.
		-- co-op switched on mid-job (or resumed): first coop init
		-- checkpoints current node state so pre-enable strokes are
		-- in the snapshot, not lost to the joining partner.
		if (job.coopSeq or 0) == 0 and #(job.coopLog or {}) == 0 then
			CONFIG.coopCheckpoint(job)
		end
		local snap = job.coopSnapshot or { seq = 0, cleaned = {}, damaged = {} }
		local cleaned, damaged = {}, {}
		for _, idx in ipairs(snap.cleaned) do
			local cell = job.dirt[idx]
			if cell then table.insert(cleaned, { cell.surfIndex, cell.u, cell.v }) end
		end
		for _, e in ipairs(snap.damaged) do
			local cell = job.dirt[e[1]]
			if cell then table.insert(damaged, { cell.surfIndex, cell.u, cell.v, e[2] }) end
		end
		R.DirtInit:FireClient(player, { jobId = job.id, seed = seed,
			surfaces = surfaces, cleaned = cleaned, damaged = damaged,
			entryX = job.entryPos.X, entryZ = job.entryPos.Z,
			coop = { snapshotSeq = snap.seq, seq = job.coopSeq or 0,
				log = job.coopLog, compactions = job.coopCompactions or 0 } })
		return
	end
	local cleaned = {}
	for _, cell in ipairs(job.dirt) do
		if cell.hp <= 0 then
			table.insert(cleaned, { cell.surfIndex, cell.u, cell.v })
		end
	end
	R.DirtInit:FireClient(player, { jobId = job.id, seed = seed,
		surfaces = surfaces, cleaned = cleaned,
		entryX = job.entryPos.X, entryZ = job.entryPos.Z })
end

-- Zone checked-off moment (proof round 4): the checklist flips a
-- zone to DONE at ZoneDonePct, but the server only ever toasted a
-- worker finishing a zone at 100% -- the player's own 95% crossing
-- was silent, and "done" read as the finish line. Spray paths pass
-- touched = { zone -> pct before this tick's kills }; each zone
-- toasts once per site instance, labelled checked-off vs fully
-- clean, and never confused with the clean-enough finish %.
function CONFIG.announceZoneCrossings(job, touched, actorName)
	if not job or not touched then return end
	job.zoneDoneAnnounced = job.zoneDoneAnnounced or {}
	for zone, before in pairs(touched) do
		if not job.zoneDoneAnnounced[zone] then
			local after = zonePct(job, zone)
			if after >= CONFIG.ZoneDonePct then
				job.zoneDoneAnnounced[zone] = true
				if before < CONFIG.ZoneDonePct then
					local msg
					if after >= 100 then
						msg = actorName
							and string.format("%s fully cleaned the %s zone (100%%)!", actorName, zone)
							or string.format("Zone fully clean: %s (100%%)!", zone)
					else
						msg = string.format("Zone checked off: %s at %.1f%% (checklist done at %d%%+ -- clean enough to finish is %d%% overall).",
							zone, after, CONFIG.ZoneDonePct, job.finishPct)
					end
					for _, m in ipairs(CONFIG.coopMemberList(job)) do toast(m, msg) end
				end
			end
		end
	end
end

local function finishJob(player, auto)
	local d = playerData[player]
	if not d or not d.job then return end
	if truck.byPlayer[player] then
		if not auto then
			toast(player, "Trucks are parked decoration -- refill standing beside one.")
			return
		end
		truck.exit(player, false, true) -- auto-finish: never strand driver
	end
	local job = d.job
	if job.finished then return end -- settled exactly once (spam/race guard)
	local members = CONFIG.coopMemberList(job)
	if #members == 0 then members = { player } end
	-- co-op: only the site owner finishes (partner griefing guard);
	-- auto-finish at 100% is server-triggered and always allowed.
	if not auto and #members > 1 and job.owner ~= player then
		toast(player, "Only the site owner (" .. job.owner.Name
			.. ") can finish this co-op job -- keep spraying!")
		return
	end
	local pct = jobPct(job)
	if auto or pct >= job.finishPct then job.finished = true end
	if not auto and pct < job.finishPct then
		local worstName, worstPct = nil, 101
		for zone in pairs(job.zoneTotal) do
			local zp = zonePct(job, zone)
			if zp < worstPct then worstName, worstPct = zone, zp end
		end
		toast(player, string.format("Not clean enough yet: %.1f%% clean - clean enough to finish at %d%%.%s Follow the trail arrows to the nearest dirt.",
			pct, job.finishPct,
			worstName and string.format(" Dirtiest zone: %s at %.1f%%.", worstName, worstPct) or ""))
		return
	end
	local tipMult = CONFIG.tipMultFor(pct)
	local bonusDone = zonePct(job, "Extras") >= CONFIG.BonusExtrasPct
	local jobPay = math.floor(job.pay * pct / 100 * tipMult
		* (bonusDone and CONFIG.BonusPayMult or 1) + 0.5)
	-- Pay split (co-op): jobPay is shared; first-job bonus and the
	-- daily contract stay personal. Default equal; "contribution"
	-- weights by cells killed (falls back to equal at zero kills).
	-- Remainder coins go to the owner so shares sum to jobPay exactly.
	local shares, totalContrib = {}, 0
	for _, m in ipairs(members) do totalContrib += (job.coopContrib[m] or 0) end
	local assigned = 0
	for _, m in ipairs(members) do
		if #members == 1 then
			shares[m] = jobPay
		elseif CONFIG.Coop.PaySplit == "contribution" and totalContrib > 0 then
			shares[m] = math.floor(jobPay * (job.coopContrib[m] or 0) / totalContrib)
		else
			shares[m] = math.floor(jobPay / #members)
		end
		assigned += shares[m]
	end
	if #members > 1 then shares[job.owner] = (shares[job.owner] or 0) + (jobPay - assigned) end
	CONFIG.coopFlush(job) -- final strokes land before masks clear
	for _, m in ipairs(members) do
		local md = playerData[m]
		if md then
			-- Round 2 pacing: first finished job pays a new-hire bonus
			local firstBonus = md.jobsDone == 0 and 250 or 0
			local contract = contractFor(md)
			local contractPay = 0
			if not contract.done then
				local met = (contract.kind == 0 and job.tier == "quick")
					or (contract.kind == 1 and pct >= CONFIG.ContractSpotlessPct)
					or (contract.kind == 2 and bonusDone)
				if met then
					contractPay = contract.reward
					md.contractDay = CONFIG.dayIndex()
					md.contractDone = true
				end
			end
			local rankBefore = careerFor(md).rank
			md.jobsDone += 1
			local week = CONFIG.weekIndex()
			-- week+1 = legacy UTC index: keep prog, just normalize
			if md.weekIdx == week + 1 then md.weekIdx = week end
			if md.weekIdx ~= week then md.weekIdx, md.weekProg, md.weekDone = week, 0, false end
			local weeklyPay = 0
			if not md.weekDone then
				md.weekProg = (md.weekProg or 0) + 1
				if md.weekProg >= CONFIG.WeeklyContract.Goal then
					md.weekDone = true
					md.weeklyEver = true -- achievement survives week rollover
					weeklyPay = CONFIG.WeeklyContract.Reward
				end
			end
			md.rankPoints = (md.rankPoints or 0) + (job.tier == "big" and 3 or 1)
			local pay = math.floor(shares[m] * CONFIG.prestigeMult(md)) + firstBonus + contractPay + weeklyPay
			md.coins += pay
			-- round 5 lifetime earnings milestones (goal, not a farm:
			-- bonuses are ~1-3% of the earnings that unlock them)
			local earnedBefore = md.totalEarned
			md.totalEarned += pay
			for _, ms in ipairs({ { 50000, 1000 }, { 150000, 3000 },
				{ 400000, 8000 }, { 1000000, 20000 } }) do
				if earnedBefore < ms[1] and md.totalEarned >= ms[1] then
					md.coins += ms[2]
					toast(m, string.format("EARNINGS MILESTONE: %d lifetime coins earned! +%d bonus coins.", ms[1], ms[2]))
				end
			end
			if pct > md.bestPct then md.bestPct = pct end
			local rankAfter = careerFor(md).rank
			if rankAfter ~= rankBefore then
				task.delay(2.5, function()
					if m.Parent then toast(m, "Rank up! You are now a " .. rankAfter .. ".") end
				end)
			end
			addXP(m, job.pay / 36)
			md.job = nil
			md.jobId = nil
			md.lastFinish = { jobId = job.id, pay = pay, at = os.time() }
			if md.savedJob and md.savedJob.jobId == job.id then md.savedJob = nil end
			saveData(m, false) -- bank pay + clear saved progress immediately
			R.DirtClear:FireClient(m)
			teleportPlayer(m, HUB_SPAWN, Vector3.new(0, 3.2, 20))
			local tipNote = tipMult > 1 and string.format(" (includes %d%% tip for %d%%+ clean!)",
				math.floor((tipMult - 1) * 100 + 0.5),
				pct >= CONFIG.TipPct2 and CONFIG.TipPct2 or CONFIG.TipPct1) or ""
			if bonusDone then
				tipNote ..= string.format(" Extras bonus earned: +%d%% pay (Extras zone %d%%+)!",
					math.floor((CONFIG.BonusPayMult - 1) * 100 + 0.5), CONFIG.BonusExtrasPct)
			end
			if #members > 1 then
				tipNote ..= string.format(" Co-op split: your share of %d (%s).",
					jobPay, CONFIG.Coop.PaySplit)
			end
			if firstBonus > 0 then
				tipNote ..= " Includes +" .. firstBonus .. " new-hire bonus"
					.. ((md.tiers.hose or 0) == 0
						and " -- SHOP at the hub for your first upgrade!" or "!")
			end
			if contractPay > 0 then
				tipNote ..= " Crew contract done: +" .. contractPay .. "!"
			end
			if weeklyPay > 0 then
				tipNote ..= " Weekly contract done: +" .. weeklyPay .. "!"
			end
			-- SWEEP-B: NEXT JOB only exists when an unlocked QUICK
			-- (or saved) job does; promising the button otherwise
			-- sent players hunting for UI that never appeared.
			local nextExists = md.savedJob ~= nil
			if not nextExists then
				for _, t in ipairs(jobOrder) do
					if t.tier == "quick" and md.level >= t.level then
						nextExists = true break
					end
				end
			end
			tipNote ..= CONFIG.nextGoalNote(md)
				.. (nextExists and " Tap NEXT JOB to keep the streak going!"
					or " Tap TAKE A JOB for the next job!")
			if auto then
				toast(m, string.format("100%% clean! %s complete: +%d coins%s Back at the hub.", job.name, pay, tipNote))
			else
				toast(m, string.format("%s finished at %.1f%%: +%d coins%s Back at the hub.", job.name, pct, pay, tipNote))
			end
			CONFIG.achCheck(m, md) -- earn toast, delayed past the pay toast
		end
	end
	teardownInstance(job)
	broadcastState()
end

-- Co-op detach: remove one member without tearing the site down.
-- Owner leaving/disconnecting promotes the partner (site, dirt, log
-- and refill points carry over; progress becomes theirs to save).
-- Returns "promoted" | "left" | nil (was solo / not a member).
function CONFIG.coopDetach(player) -- on CONFIG: 200-local limit
	local d = playerData[player]
	if not d or not d.job then return nil end
	local job = d.job
	local members = CONFIG.coopMemberList(job)
	if #members <= 1 or not CONFIG.coopIsMember(job, player) then return nil end
	job.members[player] = nil
	for i = #job.memberList, 1, -1 do
		if job.memberList[i] == player then table.remove(job.memberList, i) end
	end
	-- shared progress now belongs to whoever stays: the leaver must
	-- not also resume a duplicate copy of the same site later.
	if d.savedJob and d.savedJob.jobId == job.id then d.savedJob = nil end
	d.job = nil
	d.jobId = nil
	if job.owner == player then
		local newOwner = CONFIG.coopMemberList(job)[1]
		job.owner = newOwner
		for _, entry in ipairs(job.refillEntries) do entry.owner = newOwner end
		if job.truck then job.truck.owner = newOwner end
		if newOwner then
			toast(newOwner, player.Name .. " left -- you own this site now. "
				.. "Progress saves to you; finish or return to hub as usual.")
		end
		return "promoted"
	end
	if job.owner and playerData[job.owner] then
		toast(job.owner, player.Name .. " left the co-op site -- solo from here, progress kept.")
	end
	return "left"
end

-- LeaveJob: abandon the site, progress saved, return to hub.
-- Co-op partner: just detaches (site stays up for the owner).
-- Co-op owner: partner is promoted, site stays up for them.
local function leaveJob(player)
	local d = playerData[player]
	if not d then return end
	if truck.byPlayer[player] then
		toast(player, "Trucks are parked decoration -- refill standing beside one.")
		return
	end
	-- WAVE2 adversarial: rapid leave/take/leave -- second leave in
	-- 0.8s is ignored (first already saved + tore down + teleported).
	if os.clock() - (d.lastLeaveAt or -99) < 0.8 then return end
	d.lastLeaveAt = os.clock()
	if not d.job then
		toast(player, "You are already at the hub. Tap TAKE A JOB to pick work!")
		return
	end
	local job = d.job
	local pct = jobPct(job)
	local detached = CONFIG.coopDetach(player)
	if detached then
		saveData(player, false)
		R.DirtClear:FireClient(player)
		teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20))
		toast(player, string.format("Left the co-op site %s at %.1f%% -- your partner keeps the site and its progress.", job.name, pct))
		broadcastState()
		return
	end
	saveData(player, false) -- snapshots cleaned indices before teardown
	R.DirtClear:FireClient(player)
	d.job = nil
	d.jobId = nil
	teardownInstance(job)
	teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20))
	if pct > 0 then
		-- SWEEP-B: with no DataStore / locked save the slot only
		-- lives this session; "progress saved" overclaimed.
		local saveNote = (d.canSave and store) and "progress saved"
			or "progress kept for this session only (save unavailable)"
		toast(player, string.format("Left %s at %.1f%% - %s. Retake it in TAKE A JOB to resume your site.", job.name, pct, saveNote))
	else
		toast(player, string.format("Left %s - back at the hub.", job.name))
	end
	broadcastState()
end
leaveJobFn = leaveJob
R.LeaveJob.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if d and CONFIG.loadGate(player, d) then return end -- load race: defaults have no job to leave
	leaveJob(player) -- DEEP7: internal 0.8s guard already; remote pre-arm broke it
end)


-- DEEP5 worker hire/fire/assign (server-authoritative, persisted)
function CONFIG.workerAction(player, action, id, role) -- CONFIG: 200-local cap
	local d = playerData[player]; if not d then return end
	if CONFIG.loadGate(player, d) then return end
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
		-- PW proof round 3: crew now visibly spray dirt on site
		-- (server models, role behaviour, real cleaning) -- say so,
		-- and say where they are headed based on current state.
		toast(player, string.format("%s hired! Net +%d coins/min on %s (after wage) while you are on a job site, capped at the job pay per job. %s %s -- %s.",
			def.name, CONFIG.workerNet(def, def.best), def.best,
			string.match(def.name, "^%S+") or def.name,
			CONFIG.WORKER_ROLE_DESC[def.best] or "sprays dirt beside you",
			d.job and "heading onto your site now" or "they will meet you on your next job site"))
	elseif action == "fire" then
		if not (cur and cur.hired) then toast(player, def.name .. " does not work for you."); return end
		d.workers[def.id] = nil
		toast(player, def.name .. " let go" .. (d.job and " and leaves the site" or "")
			.. ". No refund on the hire fee.")
	elseif action == "assign" then
		if not (cur and cur.hired) then toast(player, "Hire " .. def.name .. " first."); return end
		local ok = false
		for _, r in ipairs(CONFIG.WORKER_ROLES) do if role == r then ok = true end end
		if not ok then toast(player, "Pick a crew role from the card."); return end
		if cur.role == role then
			-- No-op assign (card re-tap / scripted repeat) must not
			-- toast + DataStore-write every 0.35s for zero change.
			toast(player, string.format("%s is already on %s (net +%d/min).",
				def.name, role, CONFIG.workerNet(def, role)))
			sendState(player)
			return
		end
		cur.role = role
		toast(player, string.format("%s assigned to %s (net +%d/min) -- %s%s.",
			def.name, role, CONFIG.workerNet(def, role),
			CONFIG.WORKER_ROLE_DESC[role] or "sprays dirt beside you",
			role == def.best and " (best role: +25% pay and spray power)" or ""))
	else return end
	saveData(player); sendState(player)
end
R.WorkerAction.OnServerEvent:Connect(function(player, action, id, role)
	CONFIG.workerAction(player, tostring(action), tostring(id), tostring(role))
end)
task.spawn(function() -- worker net, 1/min, ONLY while on a job site
	-- CREW-A: crew used to earn at the hub forever (AFK farm: all
	-- three = +139/min idle, inflating totalEarned milestones too).
	-- PW proof round 3: crew visibly spray dirt on site and clean
	-- real cells (counted in d._crewCells by the crew system), so
	-- the minute toast reports coins AND cells -- the net is tied
	-- to work the player can watch, not a passive drip.
	while true do
		task.wait(60)
		for player, d in pairs(playerData) do
			local total = 0
			if d.job then -- at hub: crew is off the clock, earns nothing
				for _, def in ipairs(CONFIG.WORKERS) do
					local w = d.workers and d.workers[def.id]
					if w and w.hired then total += CONFIG.workerNet(def, w.role) end
				end
			end
			local cells = d._crewCells or 0
			d._crewCells = 0
			-- PW round 7 anti-farm: net used to pay every minute
			-- spent standing on a site, forever -- park at
			-- finish-ready (or with only roof dirt left the crew
			-- cannot reach) and +139/min dripped with zero work.
			-- Now a minute pays only while the job is still below
			-- its clean-enough finish % (crew visibly working it)
			-- or the crew cleaned cells that minute, and total
			-- crew net on one job is capped at the job's headline
			-- pay (ledger on the instance, shared in co-op,
			-- persisted in savedJob so leave/resume cannot reset
			-- it). Parking at finish-ready stops the drip; the
			-- cap bounds every other idle cycle.
			if total > 0 and d.job
				and (cells > 0 or jobPct(d.job) < d.job.finishPct) then
				local job = d.job
				local room = math.max(0, job.pay - (job.crewNetPaid or 0))
				local pay = math.min(total, room)
				if pay > 0 then
					job.crewNetPaid = (job.crewNetPaid or 0) + pay
					d.coins += pay
					d.totalEarned = (d.totalEarned or 0) + pay
					local crewMsg = cells > 0
						and string.format("Crew earned +%d on site (after wages) and cleaned %d dirt cells.", pay, cells)
						or string.format("Crew earned +%d on site (after wages).", pay)
					toast(player, crewMsg .. (
						pay < total and string.format(
							" Crew net capped at this job's %d-coin pay -- finish it for the job pay.", job.pay) or ""))
					if CONFIG.achCheck then CONFIG.achCheck(player, d) end
					saveData(player, false) -- coalesced; bounds crash loss to this minute
					sendState(player)
				elseif not job.crewCapToasted then
					job.crewCapToasted = true
					toast(player, (cells > 0
						and string.format("Crew cleaned %d dirt cells. ", cells) or "")
						.. string.format(
							"Crew net is capped at this job's %d-coin pay -- finish it for the job pay.",
							job.pay))
				end
			end
		end
	end
end)

R.Prestige.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
	if not CONFIG.prestigeEnabled() then toastThrottled(player, "prestigeoff", "Prestige is off on this server.", 6) return end
	if os.clock() - (d.lastPrestigeAt or -99) < 1 then return end
	d.lastPrestigeAt = os.clock()
	if d.job then toast(player, "Finish or leave your job before prestiging.") return end
	if truck.byPlayer[player] then toast(player, "Trucks are parked decoration.") return end
	if (d.prestige or 0) >= CONFIG.prestigeMaxCount() then
		toast(player, string.format("Prestige maxed at %d (+%d%% job pay) -- no reset needed, keep washing!",
			d.prestige, math.floor((CONFIG.prestigeMult(d) - 1) * 100 + 0.5)))
		return
	end
	if d.level < CONFIG.Prestige.MinLevel then
		toast(player, "Prestige needs level " .. CONFIG.Prestige.MinLevel .. " (you are " .. d.level .. ").")
		return
	end
	d.prestige = (d.prestige or 0) + 1
	d.level, d.xp = 1, 0
	toast(player, string.format("PRESTIGE %d! Level reset to 1 (level-gated jobs re-lock until you re-level), job pay +%d%% forever. Gear, coins and crew kept.%s",
		d.prestige, math.floor((CONFIG.prestigeMult(d) - 1) * 100 + 0.5),
		d.savedJob and " Your saved job progress is kept, but retaking it needs its level again." or ""))
	saveData(player, false)
	sendState(player)
end)

---------------------------------------------------------------- CO-OP INVITES (round 7 picker)
-- Owner on site picks from the roster (StateUpdate.coop.roster);
-- CoopInvite(name) is server-validated: self / on-a-job / pending /
-- decline-cooldown / level-gate / full-crew all reject with a reason.
-- No name = first eligible hub player (legacy fallback, UI sends names).
R.CoopInvite.OnServerEvent:Connect(function(player, targetName)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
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
	if not d.job or d.job.owner ~= player then
		toast(player, "Take a job first -- the site owner invites a partner onto their site.")
		return
	end
	local job = d.job
	if #CONFIG.coopMemberList(job) >= CONFIG.Coop.MaxMembers then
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
			elseif not pd.job and not (pd.coopInvite and pd.coopInvite.expires > os.clock())
				and not (pd.coopDeclined and (pd.coopDeclined[player] or 0) > os.clock())
				and pd.level >= job.level then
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
	if td.job then
		toast(player, target.Name .. " is already on a job -- they need to be at the hub.")
		sendState(player)
		return
	end
	if td.coopInvite and td.coopInvite.expires > os.clock() then
		toast(player, target.Name .. " already has a co-op invite pending -- give them a moment.")
		sendState(player)
		return
	end
	if td.coopDeclined and (td.coopDeclined[player] or 0) > os.clock() then
		toast(player, target.Name .. " declined recently -- try again in "
			.. math.ceil(td.coopDeclined[player] - os.clock()) .. "s.")
		sendState(player)
		return
	end
	if td.level < job.level then
		toast(player, target.Name .. " needs level " .. job.level .. " for " .. job.name .. ".")
		sendState(player)
		return
	end
	td.coopInvite = { from = player, job = job,
		expires = os.clock() + CONFIG.Coop.InviteExpireSeconds }
	toast(player, "Co-op invite sent to " .. target.Name .. " for " .. job.name .. ".")
	toast(target, player.Name .. " invites you to co-op " .. job.name
		.. " -- ACCEPT or DECLINE in the popup within " .. CONFIG.Coop.InviteExpireSeconds
		.. "s. Pay splits " .. CONFIG.Coop.PaySplit .. ".")
	sendState(target)
	sendState(player)
end)

R.CoopRespond.OnServerEvent:Connect(function(player, accept)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
	if type(accept) ~= "boolean" then return end -- garbage must not read as a decline + cooldown
	if os.clock() - (d.lastCoopRespondAt or -99) < 0.8 then return end
	d.lastCoopRespondAt = os.clock()
	local inv = d.coopInvite
	-- round 5 adversarial: accepting while driving the hub truck
	-- used to force-exit + teleport mid-drive, abandoning the truck
	-- rolling in the street. Block and keep the invite alive.
	if accept == true and truck.byPlayer[player] then
		toast(player, "Trucks are parked decoration -- tap ACCEPT CO-OP again, invite kept.")
		sendState(player)
		return
	end
	d.coopInvite = nil
	if not CONFIG.coopEnabled() or not inv or inv.expires <= os.clock() then
		toast(player, "That co-op invite expired -- ask for a fresh one.")
		if inv and inv.from and playerData[inv.from] then sendState(inv.from) end
		sendState(player)
		return
	end
	local job = inv.job
	if accept ~= true then
		-- round 7 decline cooldown: this inviter waits before re-asking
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
	if d.job or job.tornDown or not CONFIG.coopIsMember(job, inv.from)
		or #CONFIG.coopMemberList(job) >= CONFIG.Coop.MaxMembers then
		toast(player, "That co-op site is no longer open -- tap TAKE A JOB instead.")
		sendState(player)
		return
	end
	-- join: shared dirt/log, own tank/nozzle/gear, snapshot+log masks
	job.members[player] = true
	table.insert(job.memberList, player)
	job.coopContrib[player] = job.coopContrib[player] or 0
	d.job = job
	d.jobId = job.id
	d.tank = tankMax(d) -- arrive ready (see TakeJob)
	d.saveBucket = math.floor(jobPct(job) / 5)
	sendDirtInit(player, job) -- snapshot + stroke-log replay builds masks
	teleportPlayer(player, job.entryPos + Vector3.new(4, 0, 0), job.lookPos)
	toast(player, string.format("Joined %s's site: %s at %.1f%% clean. Spray together -- pay splits %s!%s",
		inv.from.Name, job.name, jobPct(job), CONFIG.Coop.PaySplit,
		-- finishing/leaving this shared site clears a saved slot
		-- for the same job (anti double-pay); say so up front
		-- instead of silently eating their solo progress.
		(d.savedJob and d.savedJob.jobId == job.id)
			and " Note: your own saved progress on this job is replaced by this shared site." or ""))
	toast(inv.from, player.Name .. " joined your site -- co-op " .. job.name .. "!")
	broadcastState()
end)


-- ROUND 7 leave-crew button: same detach/promote path as LeaveJob,
-- but only meaningful in a crew of 2+ (solo gets a clear toast).
R.CoopLeave.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end -- load race: defaults are in no crew
	if os.clock() - (d.lastCoopLeaveAt or -99) < 0.8 then return end
	d.lastCoopLeaveAt = os.clock()
	if not CONFIG.coopEnabled() or not d.job
		or #CONFIG.coopMemberList(d.job) <= 1 then
		toast(player, "You're not in a co-op crew right now.")
		return
	end
	leaveJob(player) -- partner detaches; owner leaving promotes partner
end)

-- Apply saved cleaned indices to the fresh private site. Exact %:
-- dirt starts untouched, so counts decrement once per saved index.
local function applySavedProgress(player, job)
	local d = playerData[player]
	local saved = d and d.savedJob
	if not saved or saved.jobId ~= job.id then return false end
	for _, idx in ipairs(saved.cleaned) do
		local patch = job.dirt[idx]
		if patch and patch.hp > 0 then
			patch.hp = 0
			patch.foamUntil = 0
			job.dirtLeft -= 1
			job.zoneLeft[patch.zone] = (job.zoneLeft[patch.zone] or 1) - 1
			updatePatchVisual(patch)
		end
	end
	job.crewNetPaid = saved.crewNetPaid or 0
	-- Cap already reached before leaving: do not re-toast it as
	-- new news on the first crew minute after resume.
	job.crewCapToasted = job.crewNetPaid >= job.pay
	job.bonusAnnounced = saved.bonusActive or jobPct(job) >= job.bonusAtPct
	-- zones already checked off in the saved progress must not
	-- re-toast as newly done on the first spray after resume
	job.zoneDoneAnnounced = job.zoneDoneAnnounced or {}
	for zone in pairs(job.zoneTotal) do
		if zonePct(job, zone) >= CONFIG.ZoneDonePct then
			job.zoneDoneAnnounced[zone] = true
		end
	end
	if CONFIG.coopEnabled() then CONFIG.coopCheckpoint(job) end -- snapshot = resumed state
	d.saveBucket = math.floor(jobPct(job) / 5)
	if job.dirtLeft <= 0 then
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
	local pct = template.dirtTotal > 0
		and math.floor(#d.savedJob.cleaned / template.dirtTotal * 1000) / 10 or 0
	task.delay(2, function()
		if player.Parent and playerData[player] == d and not d.job then
			toast(player, string.format("Saved job waiting: %s at %.1f%% - retake it in TAKE A JOB to resume your site.", template.name, pct))
		end
	end)
end

R.TakeJob.OnServerEvent:Connect(function(player, jobId)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
	if truck.byPlayer[player] then
		toast(player, "Trucks are parked decoration -- TAKE A JOB when ready.")
		return
	end
	-- Double-click spam guard, scoped: only a successful take / a
	-- send-back starts the cooldown. A failed attempt (unknown job,
	-- level gate) must never block the next legitimate click.
	if d.job and os.clock() - d.lastTakeAt < 1.5 then return end
	if d.job and type(jobId) == "string" and jobId ~= d.job.id then
		-- SWEEP-B: tapping a DIFFERENT row on site teleported you
		-- back to your current site entry (position lost) under a
		-- GO TO JOB SITE label. One site at a time, said plainly.
		toastThrottled(player, "alreadyjob", "You're already on " .. d.job.name
			.. " -- FINISH it or RETURN TO HUB before taking another job. Progress saves.", 4)
		return
	end
	if d.job then
		-- Send-back flood guard: DirtInit carries the cleaned-cell
		-- list and broadcastState rebuilds every player's payload,
		-- so scripted TakeJob taps every 1.5s were a bandwidth/CPU
		-- lever. Full refresh at most every 10s; repeat taps still
		-- teleport (masks from the take are already on the client).
		local fullRefresh = os.clock() - d.lastTakeAt >= 10
		d.lastTakeAt = os.clock()
		-- never a silent/stranding no-op: send them back to their site
		toast(player, "You're already on " .. d.job.name
			.. " -- sending you back to your site. RETURN TO HUB or hold "
			.. (d.settings and d.settings.promptKey or "E")
			.. " at the job sign to leave.")
		if fullRefresh then sendDirtInit(player, d.job) end
		teleportPlayer(player, d.job.entryPos, d.job.lookPos)
		if fullRefresh then broadcastState() else sendState(player) end
		return
	end
	local template = type(jobId) == "string" and jobs[jobId] or nil
	if not template then
		toastThrottled(player, "badjob",
			"That job isn't listed anymore -- pick another in TAKE A JOB.", 4)
		return
	end
	if d.level < template.level then
		toastThrottled(player, "joblevel", string.format(
			"%s needs level %d (you are %d). Finish quick jobs to level up.",
			template.name, template.level, d.level), 4)
		return
	end
	-- WAVE4 concurrency guard: BIG sites are the part-count driver
	-- (streaming off), so they cap + queue; QUICK always builds.
	-- PW proof round 5 fairness: the gate used to check ONLY the
	-- active count, so a spot RESERVED for the head waiter (toast:
	-- "Spot held 2 minutes") could be sniped by any newcomer who
	-- clicked BIG first -- the holder then re-queued and lost the
	-- promised spot. Held spots and eligible waiters ahead of the
	-- clicker now count against the cap; the holder themselves
	-- (and only they) may build into their held spot. A lapsed
	-- waiter never blocks anyone until they tap BIG again (this
	-- click clears their own lapse: they are here and ready).
	if template.tier == "big" then
		local myPos = CONFIG.bigQueue.pos(player)
		local mine = myPos and CONFIG.bigQueue[myPos] or nil
		if mine then mine.lapsed = nil end
		local blockers = 0
		for i, q in ipairs(CONFIG.bigQueue) do
			local qd = playerData[q.player]
			if q.player ~= player and qd and not qd.job and not q.lapsed
				and (q.notifiedAt or not myPos or i < myPos) then
				blockers += 1 -- held spot, or eligible waiter ahead in line
			end
		end
		local heldForMe = mine ~= nil and mine.notifiedAt ~= nil
		-- a hold bypasses other waiters, never the active-site cap
		if CONFIG.bigQueue.active() >= CONFIG.bigQueue.cap()
			or (not heldForMe
				and CONFIG.bigQueue.active() + blockers >= CONFIG.bigQueue.cap()) then
			local pos = myPos
			if pos then CONFIG.bigQueue[pos].jobId, CONFIG.bigQueue[pos].name = template.id, template.name
			else table.insert(CONFIG.bigQueue, { player = player, jobId = template.id, name = template.name }) pos = #CONFIG.bigQueue end
			-- Repeat queue taps update the entry above but must not
			-- toast + broadcastState (all payloads) per click.
			if os.clock() - (d.lastQueueToastAt or -99) < 2 then return end
			d.lastQueueToastAt = os.clock()
			toast(player, CONFIG.bigQueue.active() >= CONFIG.bigQueue.cap()
				and string.format(
					"BIG PROJECT sites are full (%d/%d running) -- you're #%d in line for %s. "
					.. "QUICK jobs are still open, and we'll toast you the moment a BIG spot opens.",
					CONFIG.bigQueue.active(), CONFIG.bigQueue.cap(), pos, template.name)
				or string.format(
					"The next BIG PROJECT spot is held for the player ahead of you -- you're #%d in line for %s. "
					.. "QUICK jobs are still open, and we'll toast you the moment your spot opens.",
					pos, template.name))
			CONFIG.notifyBigQueue() -- offer any open spot to the head waiter now, not in 5s
			broadcastState()
			return
		end
	end
	toast(player, "Building your private site for " .. template.name .. "...")
	-- Build + VERIFY before teleporting (same fix class as Painting
	-- 2026-12-31): a build error used to escape the handler, leaving a
	-- partial folder, swapped world/OFF globals, and no house. Retry
	-- once in a fresh slot; only a verified site receives the player.
	local job = nil
	for attempt = 1, 2 do
		local slot = allocSlot()
		if not slot then
			toast(player, "All job sites are busy right now - hang out at the hub and try again in a minute.")
			return
		end
		local partsSnapshot, refillSnapshot = partCount, #refillPoints
		local npcSnapshot, homeSnapshot = #npcs, #siteHomeowners
		local foldersBefore = {}
		for _, c in ipairs(worldRoot:GetChildren()) do foldersBefore[c] = true end
		local ok, built = pcall(buildSiteInstance, player, template, slot)
		if ok and built and (built.partCountSite or 0) >= 300
			and (built.dirtTotal or 0) > 0 and built.entryPos then
			job = built
			break
		end
		warn("site build failed", template.id, "attempt", attempt, built)
		-- restore every global/registry the partial build may have touched
		world = worldRoot
		currentSiteOwner = nil
		setOff(0, 0)
		for _, c in ipairs(worldRoot:GetChildren()) do
			if not foldersBefore[c] then c:Destroy() end
		end
		for i = #refillPoints, refillSnapshot + 1, -1 do table.remove(refillPoints, i) end
		-- round 4: unregister any driveable truck the partial build made
		for i = #truck.list, 1, -1 do
			local entry = truck.list[i]
			if entry ~= truck.hub and entry.model
				and not entry.model:IsDescendantOf(worldRoot) then
				truck.unregister(entry)
			end
		end
		for i = #npcs, npcSnapshot + 1, -1 do table.remove(npcs, i) end
		for i = #siteHomeowners, homeSnapshot + 1, -1 do table.remove(siteHomeowners, i) end
		if ok and built then teardownInstance(built) end
		partCount = partsSnapshot
		if attempt == 1 then
			toast(player, "That site hit a snag building -- rebuilding it for you...")
		else
			toast(player, "ERROR: " .. template.name .. " failed to build twice. "
				.. "You are still at the hub -- pick another job or try again.")
			return
		end
	end
	d.job = job
	d.jobId = job.id
	-- PW proof round 6: arrive ready. Finishing/leaving on an empty
	-- tank then retaking (or resuming) used to land the player on
	-- site unable to spray until they found a refill -- the first
	-- spray of the job read as broken. Refill at the hub is free
	-- anyway; the crew rigs a full tank before sending you out.
	d.tank = tankMax(d)
	-- PW-SERVER queue lifecycle: taking a BIG job consumes the queue
	-- entry (a stale entry used to re-toast "spot opened" after the
	-- job they queued for was already done); taking a QUICK job
	-- keeps the place but releases any held-spot reservation.
	do
		local qpos = CONFIG.bigQueue.pos(player)
		if qpos then
			if job.tier == "big" then table.remove(CONFIG.bigQueue, qpos)
			else CONFIG.bigQueue[qpos].notifiedAt = nil end
		end
	end
	d.lastTakeAt = os.clock()
	d.saveBucket = 0
	job.bonusAnnounced = false
	local resumed = false
	if d.savedJob and d.savedJob.jobId == job.id then
		resumed = applySavedProgress(player, job)
		if d.job ~= job then return end -- auto-finished at 100%, already back at hub
	end
	sendDirtInit(player, job) -- client builds dirt masks while arriving
	teleportPlayer(player, job.entryPos, job.lookPos)
	task.delay(0.8, function()
		if d.job ~= job then return end
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and (root.Position - job.entryPos).Magnitude > 80 then
			teleportPlayer(player, job.entryPos, job.lookPos)
			toast(player, "Sending you back to your site -- " .. job.name .. " is built and waiting.")
		end
	end)
	if resumed then
		toast(player, string.format("Resumed %s at %.1f%% (clean enough to finish at %d%%+) - tank full, your private site is ready.",
			job.name, jobPct(job), job.finishPct))
	else
		if d.savedJob then
			toast(player, string.format("Heads up: your saved progress on %s will be replaced once you start cleaning %s.",
				jobs[d.savedJob.jobId].name, job.name))
		end
		local zoneNames = {}
		for _, z in ipairs(jobZones(job)) do table.insert(zoneNames, z.name) end
		-- PW proof round 3: Maple House is Lv1, so a brand-new
		-- player can take a ~36-min whole property as job 1 with
		-- nothing saying it is the long one. Warn in the same
		-- toast (state-aware: only before their first finish),
		-- and name the save/leave escape so it never feels like
		-- a trap.
		local longNote = (job.tier == "big" and d.jobsDone == 0)
			and string.format(" Heads up: this is the LONG whole-property job (~%g min; QUICK jobs are ~5 min). Progress saves -- RETURN TO HUB any time and resume later.", job.estMinutes)
			or ""
		toast(player, string.format("Job taken: %s (%s, ~%g min) - %d base coins (~%d at 100%% with tip). Your private site: clean %s - clean enough to finish at %d%%+ (zones check off at %d%%; tip +%d%% at %d%%+, +%d%% at %d%%+)!",
			job.name, job.sizeLabel, job.estMinutes, job.pay,
			math.floor(job.pay * CONFIG.TipMult2 + 0.5),
			table.concat(zoneNames, ", "), job.finishPct,
			CONFIG.ZoneDonePct, math.floor((CONFIG.TipMult1 - 1) * 100 + 0.5), CONFIG.TipPct1,
			math.floor((CONFIG.TipMult2 - 1) * 100 + 0.5), CONFIG.TipPct2)
			.. " Tank full; refill free at the parked truck / hydrant. Follow the trail arrows to the nearest dirt."
			.. longNote)
	end
	broadcastState()
end)

R.FinishJob.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end -- load race: defaults have no job to finish
	-- WAVE2 adversarial: finish/leave spam can't double-pay or
	-- double-teardown (job nils on first success; this also stops
	-- toast flooding from a held/spammed FINISH button).
	if os.clock() - (d.lastFinishAt or -99) < 0.8 then return end
	d.lastFinishAt = os.clock()
	if not d.job then
		toast(player, "You have no active job. Tap TAKE A JOB to pick one!")
		return
	end
	finishJob(player, false)
end)

---------------------------------------------------------------- SHOP
R.BuyUpgrade.OnServerEvent:Connect(function(player, id)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
	if truck.byPlayer[player] then
		toast(player, "Trucks are parked decoration -- the shop is at the hub.")
		return
	end
	if type(id) ~= "string" then
		toastThrottled(player, "badbuy", "That item isn't in the shop catalogue.", 4)
		return
	end
	-- spam-click guard: a double-click must not buy two tiers by accident
	if os.clock() - d.lastBuyAt < 0.4 then return end
	d.lastBuyAt = os.clock()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or (root.Position - CONFIG.ShopPos).Magnitude > CONFIG.ShopBuyRadius then
		toast(player, d.job and "Shop is back at the hub -- finish or RETURN TO HUB to buy. Your site progress saves." or "Visit the Pressure Pro Shop at the hub (north side of Main St) to buy upgrades.")
		return
	end
	-- Radius alone let a player who reached the hub mid-job
	-- (teleport exploit; death respawn returns to the site)
	-- buy gear without leaving, then TakeJob straight back to
	-- the site. Shop is hub-between-jobs, as the toast says.
	if d.job then
		toast(player, "Finish or RETURN TO HUB to buy -- your site progress saves, then SHOP at the hub.")
		return
	end
	local price, apply, label
	if id == "fund" then
		price = fundPrice(d.fundLevel or 0)
		label = "Crew Fund level " .. ((d.fundLevel or 0) + 1)
		apply = function() d.fundLevel = (d.fundLevel or 0) + 1 end
	elseif id == "nozzle_jet" or id == "nozzle_turbo" or id == "nozzle_surface" then
		local key = string.sub(id, 8) -- jet / turbo / surface
		if d.owned[key] then toast(player, "You already own that nozzle.") return end
		price = ONE_TIME_PRICE[id]
		label = ({ jet = "Jet Nozzle (pinpoint oil/rust)", turbo = "Turbo Nozzle (all-round power)",
			surface = "Surface Cleaner (wide flat swath)" })[key]
		apply = function() d.owned[key] = true; d.nozzle = key; d.foamOn = false end
	elseif id == "foam" then
		if d.owned.foam then toast(player, "You already own the foam cannon.") return end
		price = ONE_TIME_PRICE.foam
		label = "Foam Cannon (coat, then rinse for 2x)"
		apply = function() d.owned.foam = true; d.foamOn = true end
	elseif id == "pressure" or id == "tank" or id == "hose" then
		local prices = id == "pressure" and PRESSURE_PRICE or (id == "tank" and TANK_PRICE or HOSE_PRICE)
		local nextTier = d.tiers[id] + 1
		if not prices[nextTier] then toast(player, "That upgrade is already maxed out.") return end
		price = prices[nextTier]
		if id == "hose" then
			label = string.format("Longer Hose tier %d (reach %d -> %d studs)",
				nextTier, HOSE_RANGE[d.tiers.hose], HOSE_RANGE[nextTier])
		elseif id == "tank" then
			label = string.format("Bigger Tank tier %d (%d -> %d water, refilled now)",
				nextTier, TANK_MAX[d.tiers.tank], TANK_MAX[nextTier])
		else
			label = string.format("Pressure Pump tier %d (spray power +%d%%)",
				nextTier, math.floor((PRESSURE_MULT[nextTier] - 1) * 100 + 0.5))
		end
		apply = function()
			d.tiers[id] = nextTier
			if id == "tank" then d.tank = tankMax(d) end
		end
	else
		toast(player, "That item isn't in the shop catalogue.")
		return
	end
	if d.coins < price then
		toast(player, string.format("Need %d coins for %s (you have %d).", price, label, d.coins))
		return
	end
	d.coins -= price
	apply()
	-- PW proof round 6: a first-ever buy (the 250 starter hose)
	-- used to end at "Bought..." with no next step on screen from
	-- the server. Name it while they have finished nothing.
	local equipNote = ""
	if id == "nozzle_jet" then equipNote = " Jet equipped (key 2)."
	elseif id == "nozzle_turbo" then equipNote = " Turbo equipped (key 3)."
	elseif id == "nozzle_surface" then equipNote = " Surface equipped (key 4)."
	elseif id == "foam" then equipNote = " Foam mode ON -- coat dirt, then toggle FOAM off and rinse for 2x."
	end
	toast(player, string.format("Bought %s for %d coins!%s%s", label, price, equipNote,
		d.jobsDone == 0 and " Now tap TAKE A JOB and pick a QUICK job -- we send you to your own site." or ""))
	CONFIG.achCheck(player, d) -- gear-collector / crew-patron earns
	giveTool(player) -- refresh wand visuals / backpack tank
	saveData(player, false) -- DEEP7: purchase persists now (Paint/Pizza parity; was autosave-only)
	sendState(player)
end)

R.SetNozzle.OnServerEvent:Connect(function(player, id)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
	if os.clock() - (d.lastNozzleAt or -99) < 0.3 then return end -- DEEP7 giveTool rebuild spam
	d.lastNozzleAt = os.clock()
	if type(id) ~= "string" or not NOZZLES[id] then
		toastThrottled(player, "badnozzle", "That nozzle doesn't exist -- pick one from the nozzle bar.", 4)
		return
	end
	if d.nozzle == id and not d.foamOn then sendState(player); return end -- no-op: no rebuild, but refresh state
	if id ~= "fan" and not d.owned[id] then
		toast(player, "You don't own the " .. id .. " nozzle yet - check the shop.")
		return
	end
	d.nozzle = id
	d.foamOn = false
	giveTool(player); saveData(player, false) -- DEEP7 persist choice
	sendState(player)
end)

R.ToggleFoam.OnServerEvent:Connect(function(player)
	local d = playerData[player]
	if not d then return end
	if CONFIG.loadGate(player, d) then return end
	if os.clock() - (d.lastFoamAt or -99) < 0.3 then return end -- DEEP7 toast/state spam
	d.lastFoamAt = os.clock()
	if not d.owned.foam then
		toast(player, "Foam cannon is " .. ONE_TIME_PRICE.foam .. " coins at the shop.")
		return
	end
	d.foamOn = not d.foamOn
	toast(player, d.foamOn and "Foam mode ON - coat dirt, then rinse for 2x damage." or "Foam mode off - rinsing.")
	saveData(player, false); sendState(player) -- DEEP7 persist
end)

-- Round 3: persisted settings (sound volume/mute + particles/shake).
-- Validated + clamped; only saves when something actually changed so
-- slider drags cannot spam DataStore writes.
R.SetSettings.OnServerEvent:Connect(function(player, incoming)
	local d = playerData[player]
	if not d or type(incoming) ~= "table" then return end
	if CONFIG.loadGate(player, d) then return end
	-- WAVE2 adversarial: settings spam (slider drag / scripted flood)
	-- applies at most 4x/sec; values still validated/clamped below.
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
	-- round 8 a11y: clamped text scale + whitelisted prompt key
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
	if type(incoming.hoseRing) == "boolean" and d.settings.hoseRing ~= incoming.hoseRing then
		d.settings.hoseRing = incoming.hoseRing changed = true
	end
	if changed then
		saveData(player, false)
		sendState(player)
	end
end)

---------------------------------------------------------------- SPRAY (core verb)
function updatePatchVisual(patch)
	-- v8: dirt has no server parts; visual state lives in the owner
	-- client's EditableImage masks, driven by DirtInit/DirtStroke.
end

R.SprayAim.OnServerEvent:Connect(function(player, hitPos, spraying)
	local d = playerData[player]
	if not d then return end
	-- Load race: defaults are in playerData while the DataStore
	-- load yields. Spraying then toasted "Take a job first" and
	-- sendState'd the fresh-player defaults over the real state
	-- about to land. Silent (held trigger; the load toast paths
	-- already explain), stream FX is client-local anyway.
	if not d._loadSettled then return end
	if typeof(hitPos) ~= "Vector3" or type(spraying) ~= "boolean" then return end
	if not spraying then return end
	if hitPos.X ~= hitPos.X or hitPos.Y ~= hitPos.Y or hitPos.Z ~= hitPos.Z then return end -- NaN guard
	if hitPos.X < -400 or hitPos.X > 8000 or hitPos.Z < -400 or hitPos.Z > 8000 or hitPos.Y < -5 or hitPos.Y > 90 then return end
	local now = os.clock()
	if now - d.lastSpray < CONFIG.SprayMinInterval then return end -- rate limit
	-- Arm the limiter BEFORE the blocked-tick branches below: an
	-- empty-tank / out-of-reach / no-LOS tick used to return without
	-- arming it, so a held trigger (or scripted flood) re-ran the
	-- LOS raycast + full sendState on every packet, unthrottled.
	d.lastSpray = now
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return end
	if truck.byPlayer[player] then
		toastThrottled(player, "drivespray", "Trucks are parked decoration -- spray the dirt!", 4)
		return
	end
	-- PW proof round 6: empty tank is THE blocker -- it must win
	-- over hose-reach/LOS, or an empty player aiming at far dirt
	-- is told to move closer and still cannot spray.
	if d.job and d.tank <= 0 then
		toastThrottled(player, "tank", "Tank empty! Stand by the parked truck, a hydrant, or a wall spigot - refill is automatic and free.", 4)
		-- Held trigger on empty used to full-sendState every tick
		-- (10x/sec, dirt rescan included) to re-send tank=0. The
		-- HUD already shows 0 from the first one; 1x/sec is plenty
		-- (refill loop sendStates the moment water actually moves).
		if now - (d._tankEmptyStateAt or -99) >= 1 then
			d._tankEmptyStateAt = now
			sendState(player)
		end
		return
	end
	if (root.Position - hitPos).Magnitude > hoseRange(d) + 4 then
		toastThrottled(player, "hose", "Out of hose reach -- move closer (hose upgrades reach farther).", 4)
		return
	end

	-- CREW-A line-of-sight: hitPos is client-supplied and was only
	-- range-checked, so dirt cleaned through house walls / under
	-- movable furniture without sliding it. Block only when a solid
	-- queryable part sits well before the claimed hit (>3 studs of
	-- slack for fences/gutters/camera-vs-head offset); no hit at
	-- all (query=false surface, headless stub) always passes.
	if d.job then
		local origin = root.Position + Vector3.new(0, 1.6, 0)
		local delta = hitPos - origin
		local dist = delta.Magnitude
		if dist > 4 then
			local okRay, result = pcall(function()
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				-- exclude EVERY character: a co-op partner (or anyone
				-- standing on the site) between you and the dirt used
				-- to read as a wall and block the spray. NPC/worker
				-- parts are already CanQuery=false.
				local exclude = { char }
				for _, other in ipairs(Players:GetPlayers()) do
					if other.Character and other.Character ~= char then
						table.insert(exclude, other.Character)
					end
				end
				params.FilterDescendantsInstances = exclude
				return Workspace:Raycast(origin, delta, params)
			end)
			if okRay and result and result.Distance < dist - 3 then
				toastThrottled(player, "los", "No clear line to that dirt -- move around the obstacle (slide movable furniture aside with hold "
				.. (d.settings and d.settings.promptKey or "E") .. ").", 4)
				return
			end
		end
	end
	local foamMode = d.foamOn and d.owned.foam
	-- Practice spraying at the hub is free: draining the tank before
	-- the first job just teaches that spraying is punished.
	if d.job then
		d.tank = math.max(0, d.tank - (foamMode and FOAM_DRAIN_PER_TICK or TANK_DRAIN_PER_TICK))
	end
	-- PW round 12 perf: SprayFX went to ALL clients every tick
	-- (10x/sec per sprayer), including the sender (client ignores
	-- self) and players on private sites 1,000+ studs away who
	-- cannot see the stream through fog. Relay only to nearby
	-- others: 320 studs covers the whole hub (230x200) and any
	-- co-op partner anywhere on the same site (180x206 diag ~273).
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player then
			local oroot = other.Character
				and other.Character:FindFirstChild("HumanoidRootPart")
			if oroot and (oroot.Position - hitPos).Magnitude <= 320 then
				R.SprayFX:FireClient(other, player, hitPos,
					foamMode and "foam" or d.nozzle)
			end
		end
	end

	-- Dirt only cleans on the player's own site instance (co-op:
	-- any member of that site; solo: the owner, as before).
	local job = d.job
	if job and (job.owner == player or CONFIG.coopIsMember(job, player)) then
		local nozzle = NOZZLES[d.nozzle]
		local radius2 = nozzle.radius * nozzle.radius
		local baseDmg = CONFIG.SprayTickDamage * PRESSURE_MULT[d.tiers.pressure] * nozzle.dmg
		local killedAny, zoneCompleted = false, false
		local touchedZones = {} -- zone -> pct before this tick (zone toast)
		-- candidates from spatial buckets overlapped by the stream radius
		local candidates = job.dirt
		if job.dirtGrid then
			candidates = {}
			local r = nozzle.radius
			for bx = math.floor((hitPos.X - r) / 6), math.floor((hitPos.X + r) / 6) do
				for by = math.floor((hitPos.Y - r) / 6), math.floor((hitPos.Y + r) / 6) do
					for bz = math.floor((hitPos.Z - r) / 6), math.floor((hitPos.Z + r) / 6) do
						local bucket = job.dirtGrid[bx .. ":" .. by .. ":" .. bz]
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
					if foamMode then
						patch.foamUntil = now + CONFIG.FoamDuration
					else
						local eff = nozzle.eff[patch.dtype] or 1
						if d.nozzle == "surface" and patch.facing ~= "up" then eff *= 0.3 end
						-- v7 stream falloff: center cleans fast, edges fade --
						-- sweeping leaves a line, a held point only a small circle
						local falloff = math.clamp(1.22 - (math.sqrt(dist2) / nozzle.radius) ^ 1.35, 0.16, 1) -- crew4 feel: wider clean line, less edge dwell
						local dmg = baseDmg * eff * falloff
						if patch.foamUntil > now then dmg *= CONFIG.FoamDamageMult end
						patch.hp -= dmg
						if patch.hp <= 0 then
							patch.hp = 0
							if touchedZones[patch.zone] == nil then
								touchedZones[patch.zone] = zonePct(job, patch.zone)
							end
							job.dirtLeft -= 1
							job.zoneLeft[patch.zone] = (job.zoneLeft[patch.zone] or 1) - 1
							if job.zoneLeft[patch.zone] <= 0 then zoneCompleted = true end
							killedAny = true
						job.coopContrib[player] = (job.coopContrib[player] or 0) + 1
							addXP(player, DIRT_TYPES[patch.dtype].xp)
						end
						updatePatchVisual(patch)
					end
				end
			end
		end
		-- v8: erase stroke for the client dirt masks. Client
		-- recomputes per-pixel erase from nozzle/type/pressure so oil
		-- and rust resist exactly like the authoritative nodes do.
		-- Co-op ON: quantized entry logged + batched to ALL members
		-- (sender included, identical entry = exact convergence).
		-- Co-op OFF: legacy immediate stroke to the owner only.
		if not CONFIG.coopRecordStroke(job, hitPos, foamMode and "foam" or d.nozzle,
			nozzle.radius, PRESSURE_MULT[d.tiers.pressure]) then
			R.DirtStroke:FireClient(player, hitPos, foamMode and "foam" or d.nozzle,
				nozzle.radius, PRESSURE_MULT[d.tiers.pressure])
		end
		if killedAny then CONFIG.announceZoneCrossings(job, touchedZones, nil) end
		if not job.bonusAnnounced and jobPct(job) >= job.bonusAtPct then
			job.bonusAnnounced = true
			for _, m in ipairs(CONFIG.coopMemberList(job)) do
				toast(m, CONFIG.bonusTextFor(job))
				sendState(m)
			end
		end
		-- save/resume triggers: every 5% of progress, and zone completion.
		-- Throttled; a pending flag flushes from the refill loop so a fast
		-- surface-cleaner sweep cannot spam DataStore writes.
		if killedAny then
			local bucket = math.floor(jobPct(job) / 5)
			if bucket > d.saveBucket or zoneCompleted then
				d.saveBucket = math.max(d.saveBucket, bucket)
				-- shared progress persists under the site OWNER, whoever sprayed
				local ownerData = playerData[job.owner]
				if ownerData and os.clock() - ownerData.lastProgressSave >= CONFIG.ProgressSaveMinInterval then
					saveData(job.owner, false)
				elseif ownerData then
					ownerData.progressSavePending = true
				end
			end
		end
		if job.dirtLeft <= 0 then
			finishJob(player, true) -- auto-complete at 100%
			return
		end
		d.sprayCount = (d.sprayCount or 0) + 1
		if killedAny or d.sprayCount % 2 == 0 then
			for _, m in ipairs(CONFIG.coopMemberList(job)) do sendState(m) end
		end
	else
		if not d.job then
			-- CODE+PLAYABILITY round2 demo: hub spray cleans the
			-- fine demo discs (free, no pay) with the SAME falloff
			-- as job dirt -- centre fast, edge feather -- and each
			-- disc fades+shrinks through hp steps, so the sweep
			-- leaves a crisp line, never square pops. Goal discs
			-- = demoDone, objective advances to the hose buy.
			-- Progress sendState every 10 discs (client popups at
			-- first/25/50/75/done); wall respawns once spraying
			-- stops (see _demoScheduleReset).
			local nozzle = NOZZLES[d.nozzle]
			local clearedNow, damagedAny = false, false
			local prevCleared = d.demoCleared or 0
			for _, cell in ipairs(CONFIG.demoCells or {}) do
				if cell.hp > 0 then
					local dist = (cell.pos - hitPos).Magnitude
					if dist <= nozzle.radius then
						damagedAny = true
						local falloff = math.clamp(1.22 - (dist / nozzle.radius) ^ 1.35, 0.16, 1)
						cell.hp -= falloff * nozzle.dmg * PRESSURE_MULT[d.tiers.pressure]
						if cell.hp <= 0 then
							cell.hp = 0
							cell.part.Transparency = 1
							clearedNow = true
							d.demoCleared = (d.demoCleared or 0) + 1
						else
							local frac = cell.hp / cell.maxHp
							local bucket = math.floor(frac * 4)
							if bucket ~= cell.shown then
								cell.shown = bucket
								cell.part.Transparency = cell.baseTransp
									+ (1 - cell.baseTransp) * (1 - frac) * 0.85
								local dia = cell.dia * (0.45 + 0.55 * frac)
								cell.part.Size = Vector3.new(0.14, dia, dia)
							end
						end
					end
				end
			end
			if damagedAny then CONFIG._demoLastSpray = os.clock() end
			if clearedNow then
				if CONFIG._demoScheduleReset then CONFIG._demoScheduleReset() end
				if not d.demoDone and (d.demoCleared or 0) >= (CONFIG.demoGoal or 110) then
					d.demoDone = true
					toast(player, "Crisp line! Now buy the Longer Hose in SHOP -- starter coins cover it.")
					sendState(player)
				elseif not d.demoDone
					and math.floor((d.demoCleared or 0) / 10) > math.floor(prevCleared / 10) then
					sendState(player) -- progress bucket: objective % + popups
				end
			elseif not damagedAny then
				toastThrottled(player, "nojob", d.demoDone
					and "Practice spray is free -- TAKE A JOB for pay!"
					or "Follow the arrows to the WASH BAY wall -- hold LMB and sweep the dirt!", 12)
			end
		end
		-- No per-tick sendState here: demo progress sends on buckets only.
		-- (tank free, no job), so the old every-2nd-tick full
		-- payload re-sent identical state 5x/sec for as long as
		-- the trigger was held. The 5s broadcast still heals.
		d.sprayCount = (d.sprayCount or 0) + 1
	end
end)

---------------------------------------------------------------- LOOPS: refill, foam expiry, autosave, heartbeat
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
					teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20))
				end
			end
			local hum = player.Character
				and player.Character:FindFirstChildOfClass("Humanoid")
			if d and root and hum and hum.Health > 0 and d.tank < tankMax(d) then
				for _, point in ipairs(refillPoints) do
					if point.on and (point.owner == nil or point.owner == player
						or (point.instance and CONFIG.coopIsMember(point.instance, player)))
						and (root.Position - point.pos).Magnitude <= 13 then
						d.tank = math.min(tankMax(d), d.tank + 18)
						if d.tank >= tankMax(d) then
							toastThrottled(player, "refill", "Tank full!", 5)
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
				for _, patch in ipairs(job.dirt) do
					if patch.foamUntil > 0 and patch.foamUntil <= now then
						patch.foamUntil = 0
					end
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
		broadcastState() -- keeps job list/state fresh on clients
		CONFIG.notifyBigQueue() -- expire held BIG spots / offer freed ones
	end
end)

---------------------------------------------------------------- JOIN / LEAVE
-- initPlayer is THE join path, idempotent and reachable four ways:
-- (1) the early PlayerAdded connection by the Remotes (queued while
--     the hub builds, direct after), (2) the GetPlayers() catch-up
--     below for anyone already in Players, (3) broadcastState's 5s
--     self-heal, (4) the client's RequestState remote. Double-init is
--     guarded twice: playerData presence (done) and _initing (loadData
--     yields on the DataStore, so a second path can arrive mid-init).
CONFIG._initPlayer = function(player)
	if playerData[player] then
		sendState(player) -- already in: just refresh, never re-init
		return
	end
	if CONFIG._initing[player] then return end -- init in flight; it sends state when done
	print("[Muse PW] init player=" .. tostring(player.Name)) -- once per real init
	CONFIG._initing[player] = true
	local ok, err = pcall(function()
		if not player:FindFirstChild("leaderstats") then
			local ls = Instance.new("Folder")
			ls.Name = "leaderstats"
			local coins = Instance.new("IntValue"); coins.Name = "Coins"; coins.Parent = ls
			local level = Instance.new("IntValue"); level.Name = "Level"; level.Value = 1; level.Parent = ls
			ls.Parent = player
		end
		local d = loadData(player)
		player.CharacterAdded:Connect(function()
			if truck.byPlayer[player] then truck.exit(player, false, true) end
			task.wait(0.2)
			-- spawn/respawn: hub normally; if they died on their site,
			-- back to the site entry with the job kept. Read the CURRENT
			-- data, not the init-time table, so a rejoin-safe respawn
			-- never acts on a stale job.
			local cd = playerData[player] or d
			if cd.job then
				teleportPlayer(player, cd.job.entryPos, cd.job.lookPos)
			else
				teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20))
			end
			giveTool(player)
			sendState(player)
		end)
		if player.Character then
			-- Character already exists = missed-join catch-up (they
			-- spawned while the hub was still building). Put them at
			-- the hub spawn properly instead of leaving them wherever
			-- the raw SpawnLocation dropped them.
			teleportPlayer(player, HUB_SPAWN, Vector3.new(0, 3.2, 20))
			giveTool(player)
		end
		notifySavedJob(player) -- stays at hub; saved site resumes on TakeJob
		sendState(player)
		task.delay(1.5, function()
			if player.Parent and playerData[player] == d then
				if not d.job and (d.jobsDone or 0) == 0 and not d.savedJob then
					if d.tiers.hose == 0 and d.coins >= HOSE_PRICE[1] then
						toast(player, string.format("Welcome to Pressure Pro HQ! You have %d starter coins: open SHOP right here for a Longer Hose (first buy, under a minute), or tap TAKE A JOB and pick a QUICK job. Hold LEFT MOUSE and aim to spray!", d.coins))
					else
						toast(player, "Welcome to Pressure Pro HQ! Tap TAKE A JOB and pick a QUICK job to earn your first pay. Hold LEFT MOUSE and aim to spray; refill free at the parked truck or a hydrant!")
					end
				elseif not d.job and not d.savedJob then
					local c = careerFor(d)
					toast(player, "Welcome back, " .. c.rank .. "! TAKE A JOB for work, SHOP for gear, WORKERS/CAREER on the left rail"
						.. (c.nextRank and (" -- " .. c.jobsToNext .. " rank point(s) to " .. c.nextRank .. " (big job = 3).") or "."))
				end
				sendState(player)
			end
		end)
	end)
	CONFIG._initing[player] = nil
	if not ok then
		-- A load that threw mid-way must not gate every mutating
		-- remote forever: play on whatever fields landed.
		if playerData[player] then playerData[player]._loadSettled = true end
		-- Never leave a half-init wedged: clear the guard (above) so
		-- RequestState/broadcast can retry, and say so in Output.
		warn("[join-fix] initPlayer failed for " .. tostring(player.Name) .. " (will retry on RequestState/broadcast): " .. tostring(err))
	end
end

-- Drain the early-join queue + catch up anyone already in Players
-- (Studio Play puts the player in before this chunk finishes; their
-- PlayerAdded fired before any connection existed). Spawned per
-- player: init may yield on the DataStore and must not stall the
-- rest of startup (NPCs/SITESTATS below).
for _, player in ipairs(CONFIG._earlyJoins) do
	task.spawn(CONFIG._initPlayer, player)
end
CONFIG._earlyJoins = {}
for _, player in ipairs(Players:GetPlayers()) do
	if not playerData[player] and not CONFIG._initing[player] then
		task.spawn(CONFIG._initPlayer, player)
	end
end

-- Client self-heal: fired on bind, on a no-state watchdog, and when
-- JOBS opens with no jobs. Init if needed, else resend. Rate-limited
-- per player so a spamming client cannot farm StateUpdates.
R.RequestState.OnServerEvent:Connect(function(player)
	local now = os.clock()
	if now - (CONFIG._requestStateAt[player] or -10) < 2 then return end
	CONFIG._requestStateAt[player] = now
	if playerData[player] then
		sendState(player)
	else
		CONFIG._initPlayer(player) -- sends state itself when done
	end
end)

Players.PlayerRemoving:Connect(function(player)
	if truck.byPlayer[player] then truck.exit(player, false, true) end
	for i = #CONFIG.bigQueue, 1, -1 do if CONFIG.bigQueue[i].player == player then table.remove(CONFIG.bigQueue, i) end end
	local d = playerData[player]
	-- co-op disconnect: partner keeps the site (promoted if owner
	-- left); rejoining later needs a fresh invite from the new owner.
	local detached = d and CONFIG.coopDetach(player) or nil
	saveData(player, true) -- snapshots in-progress job before teardown
	if d and d.job and not detached then
		teardownInstance(d.job)
		d.job = nil
		d.jobId = nil
	end
	playerData[player] = nil
	CONFIG._initing[player] = nil
	CONFIG._requestStateAt[player] = nil
end)

game:BindToClose(function()
	-- Round 9: save everyone in PARALLEL. Sequential saves each
	-- yield on UpdateAsync, so a full server could burn the whole
	-- BindToClose window (~30s) on the first players and the tail
	-- of the roster never saved at shutdown. Spawn all, then wait
	-- for completion (capped well inside the window).
	local roster = Players:GetPlayers()
	if #roster == 0 then return end
	local done = 0
	for _, player in ipairs(roster) do
		task.spawn(function()
			saveData(player, true)
			done += 1
		end)
	end
	local waited = 0
	while done < #roster and waited < 25 do
		task.wait(0.1)
		waited += 0.1
	end
end)


---------------------------------------------------------------- NPC PEOPLE (vertical-slice detail pass)
-- Part-built people with varied skin/hair/clothing, animated server-side on
-- Heartbeat: idle sway, walk cycles, waves, a dog walk, a kid on a bike,
-- a jogger, a mail carrier, a porch sitter, kids tossing a ball.
-- Local space: forward = -Z (matches CFrame.lookAt). Parts are anchored,
-- non-colliding, non-queryable so spray passes through them.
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
	p.CastShadow = math.max(size.X, size.Y, size.Z) >= 1.0 -- WAVE4 tiny-decor shadow cut
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then p.Shape = shape end
	p.Parent = parent
	partCount += 1
	return p
end

-- Near-only name/role plate (Bobby Jan 1: no label clutter across
-- the hub). MaxDistance 22: invisible until you are close enough to
-- talk; speech bubbles sit above it. Server-side BillboardGui only.
function CONFIG.npcNameplate(headPart, text, s)
	if not headPart or not text or text == "" then return nil end
	local gui = Instance.new("BillboardGui")
	gui.Name = "Nameplate"
	gui.Size = UDim2.fromOffset(154, 34)
	gui.StudsOffset = Vector3.new(0, 1.38 * (s or 1), 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 22
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 52, 74)
	lbl.BackgroundTransparency = 0.22
	lbl.BorderSizePixel = 0
	lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	lbl.Font = Enum.Font.FredokaOne
	lbl.TextSize = 14
	lbl.Text = text
	-- UI specialist: reference-style plate (rounded, teal rim),
	-- not a raw rectangle; npcSay hides it while the bubble shows
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = lbl
	local rim = Instance.new("UIStroke")
	rim.Color = Color3.fromRGB(0, 150, 160)
	rim.Thickness = 2
	rim.Parent = lbl
	lbl.Parent = gui
	gui.Parent = headPart
	return gui
end

-- GENERATED NPC CHARACTERS (Bobby: block-figure walkers -> actual
-- characters, detailed Roblox AI generation). Queue Char_* models (any _vN)
-- are articulated: segmentParts head/torso/arm_l/arm_r/hand_l/hand_r/
-- leg_l/leg_r/foot_l/foot_r with gaps at the joints. When the model
-- exists in ServerStorage/MuseModels, makePerson clones it and
-- posePerson swings the named limbs around shoulder/hip/neck/wrist/
-- ankle pivots (walk cycle, wave, seated pedal, celebrate...).
-- Absent/error/single-mesh-with-no-parts -> nil and the part-built
-- block figure below is built exactly as before (fallback).
CONFIG.heroSeg = { -- on CONFIG: 200-local cap head = "head", torso = "torso", body = "torso",
	arml = "arm_l", leftarm = "arm_l", armr = "arm_r", rightarm = "arm_r",
	handl = "hand_l", lefthand = "hand_l", handr = "hand_r", righthand = "hand_r",
	legl = "leg_l", leftleg = "leg_l", legr = "leg_r", rightleg = "leg_r",
	footl = "foot_l", leftfoot = "foot_l", shoel = "foot_l",
	footr = "foot_r", rightfoot = "foot_r", shoer = "foot_r" }
function CONFIG.heroSegOf(part)
	-- plugin tags exact segment names as MuseAnimPart; generated part
	-- names may carry prefixes/suffixes, so match normalized contains
	local tag = nil
	pcall(function() tag = part:GetAttribute("MuseAnimPart") end)
	if type(tag) == "string" and CONFIG.heroSeg[string.lower(string.gsub(tag, "[^%a]", ""))] then
		return CONFIG.heroSeg[string.lower(string.gsub(tag, "[^%a]", ""))]
	end
	local n = string.lower(string.gsub(part.Name or "", "[^%a]", ""))
	if CONFIG.heroSeg[n] then return CONFIG.heroSeg[n] end
	for key, seg in pairs(CONFIG.heroSeg) do
		if string.find(n, key, 1, true) then return seg end
	end
	return "extra" -- hair/satchel/Body1 rigid mesh: follows the root
end

function CONFIG.makeHeroPerson(name, opts)
	if not opts.character then return nil end
	local clone = CONFIG.cloneHeroModel(opts.character)
	if not clone then return nil end
	local ok, npc = pcall(function()
		local parts = {}
		if clone:IsA("BasePart") then table.insert(parts, clone) end
		for _, d in ipairs(clone:GetDescendants()) do
			if d:IsA("BasePart") then table.insert(parts, d)
			elseif d:IsA("Script") or d:IsA("LocalScript") then d:Destroy() end
		end
		if #parts == 0 then error("character model has no parts") end
		-- BLOCK VERDICT (Bobby Jan 1 10:26 PM: "The other NPCs are
		-- still blocks"): a vivid but Block-segment generation still
		-- reads as stacked cubes at player height. Only shaped
		-- (MeshPart / Ball / Cylinder) characters may replace the
		-- rounded part-built rig below.
		local shapedN = 0
		for _, part in ipairs(parts) do
			if part:IsA("MeshPart") or part.Shape ~= Enum.PartType.Block then
				shapedN += 1
			end
		end
		if shapedN / #parts < 0.4 then
			error("character model is block segments (" .. shapedN .. "/" .. #parts .. " shaped)")
		end
		-- bbox of the clone as generated
		local lo = Vector3.new(math.huge, math.huge, math.huge)
		local hi = -lo
		for _, p in ipairs(parts) do
			local h = p.Size / 2
			for _, sx in ipairs({ -1, 1 }) do for _, sy in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
				local c = p.CFrame:PointToWorldSpace(Vector3.new(sx * h.X, sy * h.Y, sz * h.Z))
				lo = Vector3.new(math.min(lo.X, c.X), math.min(lo.Y, c.Y), math.min(lo.Z, c.Z))
				hi = Vector3.new(math.max(hi.X, c.X), math.max(hi.Y, c.Y), math.max(hi.Z, c.Z))
			end end end
		end
		local size, center = hi - lo, (hi + lo) / 2
		if size.Y < 0.5 then error("character model degenerate") end
		-- normalize: height = part-built height (6.0 * scale), feet at
		-- root y=0, centred on x/z; front faces -Z like posePerson
		local sc = opts.scale or 1
		local factor = math.clamp(6.0 * sc / size.Y, 0.001, 1000)
		local yaw = CFrame.Angles(0, opts.characterYaw or 0, 0)
		local hero = { parts = {}, pivots = {}, height = 6.0 * sc }
		local m = model(world, "NPC_" .. name)
		clone.Name = "Character_" .. opts.character
		for _, p in ipairs(parts) do
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = true
			local relPos = yaw:VectorToWorldSpace(Vector3.new(
				(p.Position.X - center.X) * factor,
				(p.Position.Y - lo.Y) * factor,
				(p.Position.Z - center.Z) * factor))
			p.Size = p.Size * factor
			local relCF = CFrame.new(relPos) * yaw * (p.CFrame - p.Position)
			p.CFrame = relCF
			local seg = CONFIG.heroSegOf(p)
			table.insert(hero.parts, { part = p, rel = relCF, seg = seg })
			-- joint pivot: top-centre of the segment (shoulder/hip/
			-- wrist/ankle); neck = bottom-centre of head
			local topY = relPos.Y + p.Size.Y / 2
			local botY = relPos.Y - p.Size.Y / 2
			if seg == "head" then
				hero.pivots.head = Vector3.new(relPos.X, botY, relPos.Z)
			elseif seg ~= "torso" and seg ~= "extra" then
				local cur = hero.pivots[seg]
				if not cur or topY > cur.Y then
					hero.pivots[seg] = Vector3.new(relPos.X, topY, relPos.Z)
				end
			end
		end
		clone.Parent = m
		partCount += #parts -- PW-SERVER: hero clones were uncounted; crew destroyEntry subtracts them, drifting partCount down
		local person = { model = m, scale = sc, phase = rng:NextNumber(0, 6.28),
			parts = {}, opts = opts, hero = hero }
		-- speech bubble on the head segment (or tallest part if the
		-- generation came back as one rigid mesh)
		local headPart, headY = nil, -1
		for _, e in ipairs(hero.parts) do
			if e.seg == "head" then headPart = e.part break end
			if e.rel.Position.Y > headY then headY, headPart = e.rel.Position.Y, e.part end
		end
		person.parts.head = headPart
		local gui = Instance.new("BillboardGui")
		gui.Name = "SpeechBubble"
		gui.Size = UDim2.fromOffset(150, 36)
		gui.StudsOffset = Vector3.new(0, 2.3 * sc, 0)
		gui.AlwaysOnTop = false
		gui.MaxDistance = 30
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundColor3 = Color3.fromRGB(248, 250, 252)
		lbl.BackgroundTransparency = 0.08
		lbl.TextColor3 = Color3.fromRGB(28, 36, 48)
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 13
		lbl.TextWrapped = true
		lbl.Text = ""
		lbl.Parent = gui
		gui.Parent = headPart
		person.bubble, person.bubbleLabel, person.bubbleText = gui, lbl, ""
		gui.Enabled = false
		person.nameplate = CONFIG.npcNameplate(headPart, opts.label, sc)
		table.insert(npcs, person)
		return person
	end)
	if ok and npc then return npc end
	pcall(function() clone:Destroy() end)
	return nil
end

-- opts: skin, shirt, pants, shoes, hairColor, hairStyle, scale, apron,
-- glasses, hatColor, vest, scarf, shorts, longSleeves, label (near-only
-- name/role plate), character (MuseModels Char_* name; cloned +
-- limb-posed when present AND shaped, rounded rig below otherwise)
-- ROUNDED RIG (Bobby Jan 1 10:26 PM: "The other NPCs are still
-- blocks"): the old fallback was ~35 flat slabs (cube head, slab
-- torso/limbs) so it read as Minecraft figures at player height no
-- matter the colours. Now every mass is a Ball/Cylinder: round head
-- with hair cap + fringe, elliptical cylinder torso with chest/
-- pelvis, cylinder thigh/shin + knee ball, sleeve-cap shoulder +
-- cylinder upper/forearm + elbow ball + ball hand, rounded shoes.
-- Human proportions ~5.7 studs, narrower than the old slab figure.
local function makePerson(name, opts)
	-- hero clone only when textured/vivid AND shaped (verdicts in
	-- cloneHeroModel/makeHeroPerson); blank/gray/block generations
	-- fall through to the rounded part-built person below
	local heroNpc = CONFIG.makeHeroPerson(name, opts)
	if heroNpc then return heroNpc end
	opts.skin = opts.skin or Color3.fromRGB(240, 190, 150)
	opts.shirt = opts.shirt or Color3.fromRGB(0, 168, 168)
	opts.pants = opts.pants or Color3.fromRGB(52, 84, 140)
	opts.hairColor = opts.hairColor or Color3.fromRGB(60, 40, 24)
	opts.hairStyle = opts.hairStyle or "short"
	local s = opts.scale or 1
	-- ALIVE-FIRST CLOSE-UP PASS: build/eye/shoe variety per character
	-- so a row of NPCs is not one figure recolored. Proportions are
	-- adult (head ~1/5.3 of height), every visible part Ball/Cylinder.
	local build = math.clamp(opts.build or 1, 0.82, 1.18)
	local seed = 0
	for i = 1, #name do seed += string.byte(name, i) * i end
	local eyePalette = { Color3.fromRGB(92, 58, 34), Color3.fromRGB(150, 96, 44),
		Color3.fromRGB(96, 128, 72), Color3.fromRGB(64, 112, 160),
		Color3.fromRGB(110, 118, 128), Color3.fromRGB(58, 44, 36) }
	local eyeC = opts.eyeColor or eyePalette[seed % #eyePalette + 1]
	local shoePalette = { Color3.fromRGB(245, 246, 248), Color3.fromRGB(44, 46, 54),
		Color3.fromRGB(255, 122, 26), Color3.fromRGB(20, 168, 168),
		Color3.fromRGB(190, 70, 60), Color3.fromRGB(120, 84, 54) }
	opts.shoes = opts.shoes or shoePalette[seed % #shoePalette + 1]
	local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
	local m = model(world, "NPC_" .. name)
	local npc = { model = m, scale = s, build = build, phase = rng:NextNumber(0, 6.28), parts = {}, opts = opts }
	local P_ = npc.parts
	local function shade(c, f)
		return Color3.new(math.clamp(c.R * f, 0, 1), math.clamp(c.G * f, 0, 1), math.clamp(c.B * f, 0, 1))
	end
	local jacketC = opts.jacket or shade(opts.shirt, 0.58)
	local soleC = (opts.shoes.R + opts.shoes.G + opts.shoes.B < 1.25)
		and Color3.fromRGB(245, 246, 248) or Color3.fromRGB(40, 38, 42)
	-- legs: tapered thigh/knee/shin, front crease, ankle cuff (or
	-- shorts hem), slanted front pocket, rounded shoe/toe-cap/sole
	for _, side in ipairs({ "L", "R" }) do
		local sx = side == "L" and -0.35 or 0.35
		P_["leg" .. side] = npcPart(m, Vector3.new(1.30 * s, 0.58 * build * s, 0.62 * s), opts.pants, Enum.Material.Fabric, CYL)
		P_["knee" .. side] = npcPart(m, Vector3.new(0.48 * s, 0.50 * s, 0.52 * s),
			opts.shorts and opts.skin or opts.pants, Enum.Material.Fabric, BALL)
		P_["shin" .. side] = npcPart(m, Vector3.new(1.18 * s, 0.42 * build * s, 0.46 * s),
			opts.shorts and opts.skin or opts.pants,
			opts.shorts and Enum.Material.SmoothPlastic or Enum.Material.Fabric, CYL)
		P_["crease" .. side] = npcPart(m, Vector3.new(0.09 * s, 1.08 * s, 0.07 * s),
			shade(opts.pants, 0.66), Enum.Material.Fabric, BALL)
		P_["cuffLeg" .. side] = npcPart(m, Vector3.new(0.20 * s,
			(opts.shorts and 0.64 or 0.52) * build * s, (opts.shorts and 0.68 or 0.56) * s),
			shade(opts.pants, 1.16), Enum.Material.Fabric, CYL)
		P_["pocket" .. side] = npcPart(m, Vector3.new(0.32 * s, 0.44 * s, 0.12 * s),
			shade(opts.pants, 0.74), Enum.Material.Fabric, BALL)
		P_["shoe" .. side] = npcPart(m, Vector3.new(0.58 * s, 0.34 * s, 1.14 * s), opts.shoes, Enum.Material.SmoothPlastic, BALL)
		P_["toe" .. side] = npcPart(m, Vector3.new(0.52 * s, 0.24 * s, 0.46 * s),
			shade(opts.shoes, 1.20), Enum.Material.SmoothPlastic, BALL)
		P_["sole" .. side] = npcPart(m, Vector3.new(0.62 * s, 0.16 * s, 1.22 * s), soleC, Enum.Material.Rubber, BALL)
		npc["hip" .. side] = Vector3.new(sx * math.sqrt(build) * s, 2.62 * s, 0)
	end
	-- pelvis + tapered elliptical torso + chest + sloped shoulders
	-- + visible neck; narrow shirt placket, belt + metal buckle
	P_.pelvis = npcPart(m, Vector3.new(1.18 * build * s, 0.82 * s, 0.86 * s), opts.pants, Enum.Material.Fabric, BALL)
	P_.torso = npcPart(m, Vector3.new(1.94 * s, 1.36 * build * s, 0.90 * s), opts.shirt, Enum.Material.Fabric, CYL)
	P_.chest = npcPart(m, Vector3.new(1.42 * build * s, 0.76 * s, 0.94 * s), opts.shirt, Enum.Material.Fabric, BALL)
	P_.stripe = npcPart(m, Vector3.new(0.30 * s, 1.42 * build * s, 0.94 * s), opts.stripe or C.white, Enum.Material.Fabric, CYL)
	P_.shirtFront = npcPart(m, Vector3.new(0.22 * s, 1.52 * s, 0.16 * s),
		opts.stripe or shade(opts.shirt, 1.35), Enum.Material.Fabric, BALL)
	P_.collar = npcPart(m, Vector3.new(0.24 * s, 0.86 * s, 0.74 * s), opts.stripe or C.white, Enum.Material.Fabric, CYL)
	P_.neck = npcPart(m, Vector3.new(0.62 * s, 0.36 * s, 0.40 * s), shade(opts.skin, 0.94), Enum.Material.SmoothPlastic, CYL)
	P_.belt = npcPart(m, Vector3.new(0.24 * s, 1.30 * build * s, 0.92 * s), Color3.fromRGB(66, 48, 34), Enum.Material.Leather, CYL)
	P_.buckle = npcPart(m, Vector3.new(0.32 * s, 0.22 * s, 0.10 * s), Color3.fromRGB(212, 172, 84), Enum.Material.Metal, BALL)
	for _, side in ipairs({ "L", "R" }) do
		P_["slope" .. side] = npcPart(m, Vector3.new(0.76 * s, 0.40 * s, 0.76 * s),
			opts.vest and opts.shirt or jacketC, Enum.Material.Fabric, BALL)
	end
	-- open jacket: angled front panels + lapels + back panel, so
	-- the character reads clothed from behind too (vest covers it)
	if not opts.vest then
		for _, side in ipairs({ "L", "R" }) do
			P_["jacket" .. side] = npcPart(m, Vector3.new(0.54 * s, 1.88 * s, 0.30 * s), jacketC, Enum.Material.Fabric, BALL)
			P_["lapel" .. side] = npcPart(m, Vector3.new(0.28 * s, 0.86 * s, 0.15 * s),
				shade(jacketC, 1.24), Enum.Material.Fabric, BALL)
		end
		P_.jacketBack = npcPart(m, Vector3.new(1.22 * build * s, 1.86 * s, 0.28 * s), jacketC, Enum.Material.Fabric, BALL)
	end
	if opts.apron then
		P_.apron = npcPart(m, Vector3.new(1.08 * s, 1.92 * s, 0.22 * s), Color3.fromRGB(240, 240, 235), Enum.Material.Fabric, BALL)
		P_.apronStrap = npcPart(m, Vector3.new(1.12 * s, 0.24 * s, 0.24 * s), Color3.fromRGB(52, 92, 140), Enum.Material.Fabric, BALL)
		P_.apronPocket = npcPart(m, Vector3.new(0.58 * s, 0.50 * s, 0.13 * s), Color3.fromRGB(52, 92, 140), Enum.Material.Fabric, BALL)
	end
	if opts.vest then
		P_.vest = npcPart(m, Vector3.new(1.56 * build * s, 1.52 * s, 1.00 * s), opts.vest, Enum.Material.Fabric, CYL)
		P_.vestStripe = npcPart(m, Vector3.new(0.22 * s, 1.54 * build * s, 1.04 * s),
			Color3.fromRGB(225, 232, 238), Enum.Material.SmoothPlastic, CYL)
		for _, side in ipairs({ "L", "R" }) do
			P_["vestPocket" .. side] = npcPart(m, Vector3.new(0.40 * s, 0.46 * s, 0.15 * s),
				shade(opts.vest, 0.76), Enum.Material.Fabric, BALL)
		end
	end
	if opts.scarf then
		P_.scarf = npcPart(m, Vector3.new(1.02 * s, 0.40 * s, 0.98 * s), opts.scarf, Enum.Material.Fabric, BALL)
		P_.scarfTail = npcPart(m, Vector3.new(0.42 * s, 1.02 * s, 0.19 * s), opts.scarf, Enum.Material.Fabric, BALL)
	end
	-- role accessories readable at talking distance: mail satchel
	-- (diagonal strap + hip bag + flap), crew towel over shoulder
	local roleLabel = opts.label or ""
	if string.find(roleLabel, "Mail", 1, true) then
		P_.satchel = npcPart(m, Vector3.new(0.76 * s, 0.90 * s, 0.35 * s), Color3.fromRGB(96, 66, 40), Enum.Material.Leather, BALL)
		P_.satchelFlap = npcPart(m, Vector3.new(0.80 * s, 0.40 * s, 0.39 * s), Color3.fromRGB(70, 48, 30), Enum.Material.Leather, BALL)
		P_.satchelStrap = npcPart(m, Vector3.new(0.15 * s, 1.92 * s, 0.10 * s), Color3.fromRGB(70, 48, 30), Enum.Material.Leather, BALL)
	elseif string.find(roleLabel, "Crew", 1, true) or string.find(roleLabel, "Guide", 1, true) then
		P_.towel = npcPart(m, Vector3.new(0.50 * s, 1.02 * s, 0.15 * s), Color3.fromRGB(245, 248, 250), Enum.Material.Fabric, BALL)
		P_.towelFold = npcPart(m, Vector3.new(0.52 * s, 0.26 * s, 0.70 * s), Color3.fromRGB(0, 168, 168), Enum.Material.Fabric, BALL)
	end
	-- arms: sleeve-cap shoulder, tapered upper/forearm, elbow ball.
	-- Cuff is a wrist cuff with long sleeves, a sleeve hem without;
	-- work gloves colour the whole hand (crew/guide/vendor).
	local foreC = opts.longSleeves and (opts.vest and opts.shirt or jacketC) or opts.skin
	local foreM = opts.longSleeves and Enum.Material.Fabric or Enum.Material.SmoothPlastic
	local handC = opts.gloves or opts.skin
	local handM = opts.gloves and Enum.Material.Fabric or Enum.Material.SmoothPlastic
	for _, side in ipairs({ "L", "R" }) do
		P_["shoulder" .. side] = npcPart(m, Vector3.new(0.60 * build * s, 0.62 * s, 0.62 * s),
			opts.vest and opts.shirt or jacketC, Enum.Material.Fabric, BALL)
		P_["arm" .. side] = npcPart(m, Vector3.new(1.12 * s, 0.48 * build * s, 0.52 * s),
			opts.vest and opts.shirt or jacketC, Enum.Material.Fabric, CYL)
		P_["elbow" .. side] = npcPart(m, Vector3.new(0.42 * s, 0.42 * s, 0.44 * s), foreC, foreM, BALL)
		P_["fore" .. side] = npcPart(m, Vector3.new(1.02 * s, 0.40 * build * s, 0.44 * s), foreC, foreM, CYL)
		P_["cuff" .. side] = npcPart(m, Vector3.new(0.20 * s, 0.48 * s, 0.52 * s),
			opts.longSleeves and (opts.stripe or C.white) or shade(jacketC, 1.18), Enum.Material.Fabric, CYL)
		-- flattened palm + finger lobe + angled thumb (not a ball)
		P_["hand" .. side] = npcPart(m, Vector3.new(0.44 * s, 0.54 * s, 0.30 * s), handC, handM, BALL)
		P_["fingers" .. side] = npcPart(m, Vector3.new(0.42 * s, 0.34 * s, 0.28 * s), shade(handC, 0.96), handM, BALL)
		P_["thumb" .. side] = npcPart(m, Vector3.new(0.16 * s, 0.38 * s, 0.18 * s), handC, handM, BALL)
		npc["shoulder" .. side] = Vector3.new((side == "L" and -0.90 or 0.90) * build * s, 4.46 * s, 0)
	end
	-- adult head + jaw + face that can act: white/iris/pupil/glint
	-- eyes (blink + talk animated in posePerson), brows, nose,
	-- subtle cheeks, ears, three-part smile
	P_.head = npcPart(m, Vector3.new(0.94 * s, 1.14 * s, 0.94 * s), opts.skin, Enum.Material.SmoothPlastic, BALL)
	P_.jaw = npcPart(m, Vector3.new(0.66 * s, 0.50 * s, 0.68 * s), shade(opts.skin, 0.98), Enum.Material.SmoothPlastic, BALL)
	P_.nose = npcPart(m, Vector3.new(0.18 * s, 0.26 * s, 0.22 * s), shade(opts.skin, 0.94), Enum.Material.SmoothPlastic, BALL)
	for _, side in ipairs({ "L", "R" }) do
		P_["eye" .. side] = npcPart(m, Vector3.new(0.23 * s, 0.29 * s, 0.13 * s), C.white, Enum.Material.SmoothPlastic, BALL)
		P_["iris" .. side] = npcPart(m, Vector3.new(0.15 * s, 0.20 * s, 0.08 * s), eyeC, Enum.Material.SmoothPlastic, BALL)
		P_["pupil" .. side] = npcPart(m, Vector3.new(0.07 * s, 0.12 * s, 0.07 * s), C.black, Enum.Material.SmoothPlastic, BALL)
		P_["glint" .. side] = npcPart(m, Vector3.new(0.045 * s, 0.045 * s, 0.04 * s), C.white, Enum.Material.Neon, BALL)
		P_["brow" .. side] = npcPart(m, Vector3.new(0.29 * s, 0.08 * s, 0.08 * s), opts.hairColor, Enum.Material.SmoothPlastic, BALL)
		P_["ear" .. side] = npcPart(m, Vector3.new(0.16 * s, 0.38 * s, 0.30 * s), shade(opts.skin, 0.94), Enum.Material.SmoothPlastic, BALL)
	end
	local cheekC = Color3.new(math.clamp(opts.skin.R * 0.94 + 0.06, 0, 1),
		math.clamp(opts.skin.G * 0.80, 0, 1), math.clamp(opts.skin.B * 0.80, 0, 1))
	P_.cheekL = npcPart(m, Vector3.new(0.26 * s, 0.14 * s, 0.10 * s), cheekC, Enum.Material.SmoothPlastic, BALL)
	P_.cheekR = npcPart(m, Vector3.new(0.26 * s, 0.14 * s, 0.10 * s), cheekC, Enum.Material.SmoothPlastic, BALL)
	P_.mouth = npcPart(m, Vector3.new(0.26 * s, 0.08 * s, 0.08 * s), Color3.fromRGB(150, 80, 80), Enum.Material.SmoothPlastic, BALL)
	P_.mouthL = npcPart(m, Vector3.new(0.16 * s, 0.07 * s, 0.08 * s), Color3.fromRGB(150, 80, 80), Enum.Material.SmoothPlastic, BALL)
	P_.mouthR = npcPart(m, Vector3.new(0.16 * s, 0.07 * s, 0.08 * s), Color3.fromRGB(150, 80, 80), Enum.Material.SmoothPlastic, BALL)
	if opts.glasses then
		-- two light lenses + bridge (the old single dark slab hid
		-- the eyes it was meant to frame)
		for _, side in ipairs({ "L", "R" }) do
			P_["glasses" .. side] = npcPart(m, Vector3.new(0.34 * s, 0.30 * s, 0.06 * s),
				Color3.fromRGB(40, 60, 90), Enum.Material.Glass, BALL)
			P_["glasses" .. side].Transparency = 0.72
		end
		P_.glassesBridge = npcPart(m, Vector3.new(0.18 * s, 0.06 * s, 0.06 * s), C.black, Enum.Material.SmoothPlastic, BALL)
	end
	-- hair volume: crown + fringe above the brows + back mass +
	-- sides behind the ears + two strand locks; cap/hat get a
	-- strap/seam or band/knot instead of a plain shell
	local hc = opts.hairColor
	if opts.hairStyle == "short" then
		P_.hair = npcPart(m, Vector3.new(1.06 * s, 0.72 * s, 1.02 * s), hc, Enum.Material.SmoothPlastic, BALL)
		P_.hairExtra = npcPart(m, Vector3.new(0.96 * s, 0.30 * s, 0.40 * s), shade(hc, 1.12), Enum.Material.SmoothPlastic, BALL) -- fringe
		P_.hairBack = npcPart(m, Vector3.new(0.98 * s, 0.86 * s, 0.38 * s), shade(hc, 0.88), Enum.Material.SmoothPlastic, BALL)
	elseif opts.hairStyle == "bun" then
		P_.hair = npcPart(m, Vector3.new(1.06 * s, 0.74 * s, 1.02 * s), hc, Enum.Material.SmoothPlastic, BALL)
		P_.hairExtra = npcPart(m, Vector3.new(0.54 * s, 0.54 * s, 0.54 * s), shade(hc, 1.08), Enum.Material.SmoothPlastic, BALL)
		P_.hairBack = npcPart(m, Vector3.new(0.96 * s, 0.82 * s, 0.38 * s), shade(hc, 0.88), Enum.Material.SmoothPlastic, BALL)
	elseif opts.hairStyle == "long" then
		P_.hair = npcPart(m, Vector3.new(1.08 * s, 0.74 * s, 1.04 * s), hc, Enum.Material.SmoothPlastic, BALL)
		P_.hairExtra = npcPart(m, Vector3.new(1.02 * s, 1.95 * s, 0.36 * s), shade(hc, 0.92), Enum.Material.SmoothPlastic, BALL)
	elseif opts.hairStyle == "cap" then
		P_.hair = npcPart(m, Vector3.new(1.08 * s, 0.62 * s, 1.04 * s), opts.hatColor or C.red, Enum.Material.Fabric, BALL)
		P_.hairExtra = npcPart(m, Vector3.new(0.94 * s, 0.11 * s, 0.78 * s), shade(opts.hatColor or C.red, 0.82), Enum.Material.Fabric, BALL)
		P_.hairBack = npcPart(m, Vector3.new(0.22 * s, 0.22 * s, 0.22 * s), shade(opts.hatColor or C.red, 0.82), Enum.Material.Fabric, BALL) -- cap button
		P_.hairSideL = npcPart(m, Vector3.new(0.84 * s, 0.52 * s, 0.32 * s), hc, Enum.Material.SmoothPlastic, BALL)
	elseif opts.hairStyle == "hat" then
		P_.hair = npcPart(m, Vector3.new(0.15 * s, 1.78 * s, 1.78 * s), opts.hatColor or Color3.fromRGB(230, 210, 160), Enum.Material.Fabric, CYL)
		P_.hairExtra = npcPart(m, Vector3.new(0.66 * s, 1.04 * s, 1.04 * s), opts.hatColor or Color3.fromRGB(230, 210, 160), Enum.Material.Fabric, CYL)
	elseif opts.hairStyle == "mohawk" then
		P_.hair = npcPart(m, Vector3.new(0.30 * s, 0.88 * s, 1.04 * s), hc, Enum.Material.SmoothPlastic, BALL)
		P_.hairBack = npcPart(m, Vector3.new(0.88 * s, 0.50 * s, 0.88 * s), shade(hc, 0.75), Enum.Material.SmoothPlastic, BALL) -- buzzed sides
	elseif opts.hairStyle == "greybun" then
		P_.hair = npcPart(m, Vector3.new(1.06 * s, 0.70 * s, 1.02 * s), Color3.fromRGB(215, 215, 218), Enum.Material.SmoothPlastic, BALL)
		P_.hairExtra = npcPart(m, Vector3.new(0.52 * s, 0.52 * s, 0.52 * s), Color3.fromRGB(228, 228, 232), Enum.Material.SmoothPlastic, BALL)
		P_.hairBack = npcPart(m, Vector3.new(0.96 * s, 0.78 * s, 0.38 * s), Color3.fromRGB(198, 198, 204), Enum.Material.SmoothPlastic, BALL)
	end
	if opts.hairStyle == "long" or opts.hairStyle == "bun" or opts.hairStyle == "short" then
		for _, side in ipairs({ "L", "R" }) do
			P_["hairSide" .. side] = npcPart(m, Vector3.new(0.26 * s,
				(opts.hairStyle == "long" and 1.70 or 0.84) * s, 0.62 * s), shade(hc, 0.94), Enum.Material.SmoothPlastic, BALL)
		end
	end
	do
		local strandC = opts.hairStyle == "greybun" and Color3.fromRGB(232, 232, 236)
			or (opts.hairStyle == "cap" or opts.hairStyle == "hat")
				and shade(opts.hatColor or C.red, 0.68) or shade(hc, 1.10)
		for _, side in ipairs({ "L", "R" }) do
			if opts.hairStyle == "hat" and side == "L" then
				P_.hairStrandL = npcPart(m, Vector3.new(0.20 * s, 1.10 * s, 1.10 * s), strandC, Enum.Material.Fabric, CYL) -- hat band
			elseif opts.hairStyle == "cap" and side == "L" then
				P_.hairStrandL = npcPart(m, Vector3.new(0.70 * s, 0.18 * s, 0.16 * s), strandC, Enum.Material.Fabric, BALL) -- back strap
			elseif opts.hairStyle == "cap" then
				P_.hairStrandR = npcPart(m, Vector3.new(0.11 * s, 0.50 * s, 0.90 * s), strandC, Enum.Material.Fabric, BALL) -- centre seam
			else
				P_["hairStrand" .. side] = npcPart(m, Vector3.new(0.24 * s, 0.62 * s, 0.30 * s),
					strandC, Enum.Material.SmoothPlastic, BALL)
			end
		end
	end
	-- speech bubble above the nameplate; both distance-gated so the
	-- hub never fills with floating labels
	do
		local gui = Instance.new("BillboardGui")
		gui.Name = "SpeechBubble"
		gui.Size = UDim2.fromOffset(150, 36)
		gui.StudsOffset = Vector3.new(0, 2.3 * s, 0)
		gui.AlwaysOnTop = false
		gui.MaxDistance = 30 -- bubbles only when near enough to read
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundColor3 = Color3.fromRGB(248, 250, 252)
		lbl.BackgroundTransparency = 0.08
		lbl.TextColor3 = Color3.fromRGB(28, 36, 48)
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 13
		lbl.TextWrapped = true
		lbl.Text = ""
		lbl.Parent = gui
		gui.Parent = P_.head
		npc.bubble, npc.bubbleLabel, npc.bubbleText = gui, lbl, ""
		gui.Enabled = false
	end
	npc.nameplate = CONFIG.npcNameplate(P_.head, opts.label, s)
	table.insert(npcs, npc)
	return npc
end

local function npcSay(npc, text)
	if not npc or npc.bubbleText == text then return end
	npc.bubbleText = text
	if npc.bubbleLabel then npc.bubbleLabel.Text = text end
	if npc.bubble then npc.bubble.Enabled = text ~= "" end
	-- one floating label at a time: bubble replaces the nameplate
	-- (Bobby screenshot: dialogue + Crew Guide + nameplate stacked)
	if npc.nameplate then npc.nameplate.Enabled = text == "" end
end

-- Pose a person at rootCF. pose: walkPhase (radians, nil=idle), swing,
-- armSwing, jogging, wave (0..1), gesture (talking hands), armsCrossed,
-- handsOnHips, thumbsUp, holdBars, seated, pedal, celebrate, lean,
-- twist (torso yaw), headTilt, armRaiseL/R (negative = raise forward,
-- the callers' long-standing convention).
-- SIGN FIX (Jan 1 audit): front is -Z, so a limb hanging -Y swings
-- FORWARD (-Z) under a POSITIVE X rotation. The old code used
-- negative angles for raises/seated/thumbs-up, so spraying arms,
-- bike hands and seated legs all pointed BACKWARD through the body,
-- and lean tilted people backward. All pose angles below are now
-- positive-forward; armRaise* is negated at use to keep callers.
local function posePerson(npc, rootCF, t, pose)
	pose = pose or {}
	-- Pose blending (Animation slice): boolean pose vocabularies
	-- used to snap in one 30Hz step (celebrate arms teleport,
	-- gesture<->wave pop). Blend the continuous drivers toward
	-- their targets with a frame-rate independent exponential;
	-- walkPhase is never blended (it is a phase, not a pose).
	do
		local b = npc._poseBlend
		if not b then b = {}; npc._poseBlend = b end
		local now = os.clock()
		local dtb = math.clamp(now - (b._t or now), 0, 0.25)
		b._t = now
		local k = 1 - math.exp(-dtb / 0.14) -- ~0.35s settle
		local function blendField(name, target)
			local cur = b[name]
			if cur == nil then cur = target end
			cur = cur + (target - cur) * k
			if math.abs(target - cur) < 0.003 then cur = target end
			b[name] = cur
			return cur
		end
		-- gesture/work/celebrate become weights the arm/head code
		-- can ease through via attention/sweep/lean drivers
		pose.attention = blendField("attention",
			pose.attention or (pose.gesture and 1 or 0))
		if pose.sweep ~= nil then
			pose.sweep = blendField("sweep", pose.sweep)
		end
		if pose.lean ~= nil then
			pose.lean = blendField("lean", pose.lean)
		end
		if pose.wave ~= nil then
			pose.wave = blendField("wave", pose.wave)
		end
		-- celebrate entry: ramp armRaise through blend instead of
		-- snapping overhead; full celebrate flag only near weight 1
		local cel = blendField("celebrate", pose.celebrate and 1 or 0)
		if pose.celebrate and cel < 0.92 then
			pose.celebrate = nil
			pose.armRaiseL = -2.9 * cel
			pose.armRaiseR = -2.9 * cel
		elseif not pose.celebrate and cel > 0.08 then
			pose.armRaiseL = pose.armRaiseL or -2.9 * cel
			pose.armRaiseR = pose.armRaiseR or -2.9 * cel
		end
		local ges = blendField("gesture", pose.gesture and 1 or 0)
		npc._gestureWeight = ges
	end
	-- Gesture phrasing (Animation round 2): talking hands used to
	-- be sin(t*2.7) on both arms forever. Now each person has
	-- their own tempo, phrases swell and settle (energy envelope
	-- with holds), and the dominant hand trades sides phrase to
	-- phrase -- realistic with a tad of cartoon, not semaphore.
	local gesFreq = 2.3 + 0.55 * (0.5 + 0.5 * math.sin(npc.phase * 12.9898))
	local gesEnergy = math.clamp(0.68
		+ 0.42 * math.sin(t * 0.83 + npc.phase * 3.1)
			* math.sin(t * 0.47 + npc.phase * 1.7), 0.28, 1)
	local gesDomR = 0.5 + 0.5 * math.sin(t * 0.41 + npc.phase * 2.3) -- 1=R leads
	npc._gesFreq, npc._gesEnergy, npc._gesDomR = gesFreq, gesEnergy, gesDomR
	local sweep = math.clamp(pose.sweep or 0, -1, 1)
	local attention = math.clamp(pose.attention or (pose.gesture and 1 or 0), 0, 1)
	-- ALIVE-FIRST: idle gaze holds a target, then glances to the
	-- next (deterministic per person) instead of metronome sway;
	-- attention (player near) pulls the face back to the player.
	local lookCycle = t * 0.16 + npc.phase
	local lookIdx = math.floor(lookCycle)
	local lookFrac = lookCycle - lookIdx
	local function lookVal(i) return math.sin(i * 12.9898 + npc.phase * 7.13) end
	local blend = math.clamp((lookFrac - 0.68) / 0.32, 0, 1)
	blend = blend * blend * (3 - 2 * blend)
	local idleYaw = (lookVal(lookIdx) * (1 - blend) + lookVal(lookIdx + 1) * blend) * 0.42
	local idlePitch = (math.sin(lookIdx * 4.7 + npc.phase) * (1 - blend)
		+ math.sin((lookIdx + 1) * 4.7 + npc.phase) * blend) * 0.07
	local headYaw, headPitch
	if pose.work then
		headYaw, headPitch = sweep * 0.30, -0.10 - math.abs(sweep) * 0.04 -- eyes on the dirt
	elseif pose.walkPhase then
		headYaw, headPitch = idleYaw * 0.22, idlePitch * 0.5
	else
		headYaw = idleYaw * (1 - attention) + math.sin(t * 1.7 + npc.phase) * 0.05 * attention
		headPitch = idlePitch * (1 - attention)
			+ (pose.gesture and math.sin(t * 2.6 + npc.phase) * 0.055 or 0)
	end
	if npc.hero then
		-- articulated generated character: same pose vocabulary,
		-- rotations of the named segmentParts around joint pivots
		local s = npc.scale
		local bob = pose.celebrate and math.abs(math.sin(t * 7 + npc.phase)) * 0.34 * s
			or pose.walkPhase and math.abs(math.sin(pose.walkPhase)) * 0.12 * s
			or math.sin(t * 1.6 + npc.phase) * 0.04 * s
		local shift = pose.work and sweep * 0.07 * s
			or pose.walkPhase and math.sin(pose.walkPhase) * 0.05 * s
			or math.sin(t * 0.55 + npc.phase) * 0.07 * s
		local base = rootCF * CFrame.new(shift, bob, 0)
			* CFrame.Angles(-(pose.lean or 0) - (pose.work and 0.05 or 0),
				(pose.twist or 0) + (pose.work and sweep * 0.20 or 0)
					+ (pose.walkPhase and -math.sin(pose.walkPhase) * 0.09 or idleYaw * 0.16),
				pose.walkPhase and math.sin(pose.walkPhase) * 0.045
					or math.sin(t * 0.55 + npc.phase) * 0.025)
		local swing = pose.swing or 0.55
		local function joint(seg, angX, angY, angZ)
			local piv = npc.hero.pivots[seg]
			if not piv then return CFrame.new() end
			return CFrame.new(piv) * CFrame.Angles(angX or 0, angY or 0, angZ or 0)
				* CFrame.new(-piv)
		end
		local legAng, armAng, armZ = {}, {}, {}
		for _, side in ipairs({ "L", "R" }) do
			local sign = side == "L" and 1 or -1
			if pose.seated then
				legAng[side] = 1.32 + (pose.pedal and pose.walkPhase
					and math.sin(pose.walkPhase + (side == "L" and 0 or math.pi)) * 0.5 or 0)
			elseif pose.work then legAng[side] = side == "L" and 0.30 or -0.24
			elseif pose.walkPhase then legAng[side] = math.sin(pose.walkPhase) * swing * sign
			else legAng[side] = 0.03 * sign end
			local aX, aZ = 0.05 * sign + math.sin(t * 1.3 + npc.phase + sign) * 0.05, 0.12 * -sign
			if pose.celebrate then
				aX, aZ = 2.9, 0.5 * -sign + math.sin(t * 8 + npc.phase) * 0.22
			elseif pose.work then
				if side == "R" then aX, aZ = 1.16 + sweep * 0.16, -0.10 + sweep * 0.08
				else aX, aZ = 0.94 + sweep * 0.20, 0.50 - sweep * 0.10 end
			elseif pose.handsOnHips then aX, aZ = 0.35, 0.9 * -sign
			elseif pose.thumbsUp and side == "R" then aX, aZ = 1.35, 0.15
			elseif pose.armsCrossed then aX, aZ = 0.62, 0.55 * sign
			elseif pose.holdBars then aX = 1.02
			elseif pose.gesture then
				local dom = side == "R" and gesDomR or (1 - gesDomR)
				local baseA = 0.42 + 0.40 * dom
				aX = (baseA + math.sin(t * gesFreq + npc.phase
					+ (side == "R" and 0 or 2.2)) * (0.16 + 0.20 * dom)
					* gesEnergy) * (npc._gestureWeight or 1)
				aZ = 0.20 * -sign + math.cos(t * gesFreq + npc.phase + sign) * 0.10 * gesEnergy
			elseif pose.walkPhase then
				aX = -math.sin(pose.walkPhase) * (pose.armSwing or 0.6) * sign
			end
			if side == "R" and pose.wave and pose.wave > 0 then
				aX = 2.8 * pose.wave
				aZ = math.sin(t * 9) * 0.4 * pose.wave - 0.15
			end
			if side == "L" and pose.armRaiseL then aX = -pose.armRaiseL end
			if side == "R" and pose.armRaiseR then aX = -pose.armRaiseR end
			armAng[side], armZ[side] = aX, aZ
		end
		local segCF = {
			head = joint("head", -(pose.headTilt or 0) + headPitch, headYaw,
				math.sin(t * 0.7 + npc.phase) * 0.035),
			arm_l = joint("arm_l", armAng.L, 0, armZ.L),
			arm_r = joint("arm_r", armAng.R, 0, armZ.R),
			leg_l = joint("leg_l", legAng.L, 0, 0),
			leg_r = joint("leg_r", legAng.R, 0, 0),
		}
		segCF.hand_l = segCF.arm_l * joint("hand_l", armAng.L * -0.15, 0, 0)
		segCF.hand_r = segCF.arm_r * joint("hand_r", armAng.R * -0.15, 0, 0)
		-- ankle roll heel-strike -> toe-off on walk (was a fixed
		-- -0.25 fraction, which read as a stiff pendulum foot)
		local function ankle(sideSign, legA)
			if not pose.walkPhase then return legA * -0.25 end
			return -legA * 0.55 + 0.16 * math.max(0, math.sin(pose.walkPhase) * sideSign)
				- 0.30 * math.max(0, -math.sin(pose.walkPhase) * sideSign)
		end
		segCF.foot_l = segCF.leg_l * joint("foot_l", ankle(1, legAng.L), 0, 0)
		segCF.foot_r = segCF.leg_r * joint("foot_r", ankle(-1, legAng.R), 0, 0)
		for _, e in ipairs(npc.hero.parts) do
			e.part.CFrame = base * (segCF[e.seg] or CFrame.new()) * e.rel
			if e.seg == "hand_r" then npc.handRCF = e.part.CFrame end
			if e.seg == "hand_l" then npc.handLCF = e.part.CFrame end
		end
		return
	end
	local s = npc.scale
	local build = npc.build or 1
	local P_ = npc.parts
	local breath = math.sin(t * 1.6 + npc.phase)
	local bob = pose.celebrate and math.abs(math.sin(t * 7 + npc.phase)) * 0.34 * s
		or pose.walkPhase and (math.abs(math.sin(pose.walkPhase)) * 0.11
			+ math.sin(pose.walkPhase * 2) * 0.015) * s
		or breath * 0.038 * s -- breathing
	-- weight: idle shift onto one leg, walk hip sway, spray stance
	-- leans into the sweep; pelvis roll follows the weight
	local shift = pose.work and sweep * 0.07 * s
		or pose.walkPhase and math.sin(pose.walkPhase) * 0.055 * s
		or (not pose.seated) and math.sin(t * 0.55 + npc.phase) * 0.08 * s or 0
	local pelvisRoll = pose.walkPhase and math.sin(pose.walkPhase) * 0.05
		or pose.work and sweep * 0.04
		or math.sin(t * 0.55 + npc.phase) * 0.028
	local base = rootCF * CFrame.new(shift, bob, 0)
		* CFrame.Angles(-(pose.lean or 0), 0, pelvisRoll)
	-- upper body counter-rotates against the pelvis when walking,
	-- twists into the wand sweep when working, turns a little
	-- toward wherever the idle gaze is looking
	local torsoYaw = (pose.twist or 0)
		+ (pose.walkPhase and -math.sin(pose.walkPhase) * 0.11 or 0)
		+ (pose.work and sweep * 0.22 or 0)
		+ (not pose.walkPhase and not pose.work and idleYaw * 0.18 or 0)
		+ (pose.gesture and math.sin(t * 1.3 + npc.phase) * 0.045 or 0)
	local torsoPitch = (pose.walkPhase and -0.03 or 0)
		+ (pose.work and -0.06 - math.abs(sweep) * 0.02 or 0)
		+ (pose.gesture and -0.04 or 0)
	local upper = base * CFrame.new(0, 2.86 * s, 0)
		* CFrame.Angles(torsoPitch, torsoYaw, -pelvisRoll * 0.55)
		* CFrame.new(0, -2.86 * s, 0)
	local swing = pose.swing or 0.55
	local ROLL = CFrame.Angles(0, 0, math.pi / 2) -- cylinder X axis -> vertical
	-- legs: thigh swings at the hip, shin bends at the knee through
	-- swing-through, ankle rolls heel-strike -> toe-off; spray
	-- stance staggers the feet and bends both knees
	for _, side in ipairs({ "L", "R" }) do
		local sign = side == "L" and 1 or -1
		local thigh, knee, ankle, footYaw = 0, -0.05, 0, 0.07 * -sign
		if pose.seated then
			thigh = 1.32 + (pose.pedal and pose.walkPhase
				and math.sin(pose.walkPhase + (side == "L" and 0 or math.pi)) * 0.5 or 0)
			knee = -1.28 + (pose.pedal and pose.walkPhase
				and math.cos(pose.walkPhase + (side == "L" and 0 or math.pi)) * 0.45 or 0)
		elseif pose.work then
			if side == "L" then thigh, knee = 0.30 + sweep * 0.05, -0.38
			else thigh, knee = -0.24 + sweep * 0.05, -0.16 end
			footYaw = side == "L" and -0.10 or 0.16
		elseif pose.walkPhase then
			local ph = pose.walkPhase
			thigh = math.sin(ph) * swing * sign + 0.04
			local flex = math.max(0, math.cos(ph + 0.35) * sign)
			knee = -(0.08 + (pose.jogging and 1.05 or 0.68) * flex)
			ankle = 0.16 * math.max(0, math.sin(ph) * sign)
				- 0.30 * math.max(0, -math.sin(ph) * sign)
		else
			-- standing leg straight, free leg soft, follows the shift
			local free = (shift * sign) < 0
			thigh, knee = 0.03 * sign, free and -0.17 or -0.04
		end
		local hip = npc["hip" .. side]
		local hipCF = base * CFrame.new(hip) * CFrame.Angles(thigh, 0, 0.02 * -sign)
		P_["leg" .. side].CFrame = hipCF * CFrame.new(0, -0.62 * s, 0) * ROLL
		P_["crease" .. side].CFrame = hipCF * CFrame.new(0, -0.62 * s, -0.30 * s)
		local kneeCF = hipCF * CFrame.new(0, -1.30 * s, 0)
		P_["knee" .. side].CFrame = kneeCF
		local shinCF = kneeCF * CFrame.Angles(knee, 0, 0)
		P_["shin" .. side].CFrame = shinCF * CFrame.new(0, -0.56 * s, 0) * ROLL
		if npc.opts.shorts then -- shorts hem above the knee
			P_["cuffLeg" .. side].CFrame = hipCF * CFrame.new(0, -1.16 * s, 0) * ROLL
		else -- trouser cuff at the ankle
			P_["cuffLeg" .. side].CFrame = shinCF * CFrame.new(0, -1.02 * s, 0) * ROLL
		end
		local ankleCF = shinCF * CFrame.new(0, -1.14 * s, 0)
		local shoeCF = ankleCF * CFrame.Angles(-(thigh + knee) * 0.88 + ankle, footYaw, 0)
			* CFrame.new(0, -0.28 * s, -0.20 * s)
		P_["shoe" .. side].CFrame = shoeCF
		P_["toe" .. side].CFrame = shoeCF * CFrame.new(0, 0.02 * s, -0.40 * s)
		P_["sole" .. side].CFrame = shoeCF * CFrame.new(0, -0.19 * s, 0)
		P_["pocket" .. side].CFrame = base
			* CFrame.new((side == "L" and -0.56 or 0.56) * build * s, 2.84 * s, -0.18 * s)
			* CFrame.Angles(0, (side == "L" and 0.70 or -0.70), (side == "L" and -0.38 or 0.38))
	end
	-- torso stack on the counter-rotating upper frame; chest
	-- swells a touch with the breath, shoulders ride it
	P_.pelvis.CFrame = base * CFrame.new(0, 2.72 * s, 0)
		* CFrame.Angles(0, pose.walkPhase and math.sin(pose.walkPhase) * 0.08
			or pose.work and sweep * 0.08 or 0, 0)
	P_.torso.CFrame = upper * CFrame.new(0, 3.66 * s, 0) * ROLL
	P_.chest.Size = Vector3.new((1.42 * build + breath * 0.025) * s, 0.76 * s,
		(0.94 + breath * 0.02) * s)
	P_.chest.CFrame = upper * CFrame.new(0, (4.46 + breath * 0.018) * s, 0)
	P_.stripe.CFrame = upper * CFrame.new(0, 3.04 * s, 0) * ROLL
	P_.shirtFront.CFrame = upper * CFrame.new(0, 3.70 * s, -0.44 * s)
	P_.belt.CFrame = base * CFrame.new(0, 2.80 * s, 0) * ROLL
	P_.buckle.CFrame = base * CFrame.new(0, 2.80 * s, -0.47 * s)
	P_.collar.CFrame = upper * CFrame.new(0, 4.76 * s, 0) * ROLL
	P_.neck.CFrame = upper * CFrame.new(0, 4.90 * s, 0) * ROLL
	P_.slopeL.CFrame = upper * CFrame.new(-0.58 * build * s, 4.60 * s, 0) * CFrame.Angles(0, 0, 0.48)
	P_.slopeR.CFrame = upper * CFrame.new(0.58 * build * s, 4.60 * s, 0) * CFrame.Angles(0, 0, -0.48)
	if P_.jacketL then
		P_.jacketL.CFrame = upper * CFrame.new(-0.42 * build * s, 3.62 * s, -0.40 * s) * CFrame.Angles(0, 0.22, 0.04)
		P_.jacketR.CFrame = upper * CFrame.new(0.42 * build * s, 3.62 * s, -0.40 * s) * CFrame.Angles(0, -0.22, -0.04)
		P_.lapelL.CFrame = upper * CFrame.new(-0.28 * s, 4.22 * s, -0.50 * s) * CFrame.Angles(0, 0.30, 0.28)
		P_.lapelR.CFrame = upper * CFrame.new(0.28 * s, 4.22 * s, -0.50 * s) * CFrame.Angles(0, -0.30, -0.28)
		P_.jacketBack.CFrame = upper * CFrame.new(0, 3.62 * s, 0.42 * s)
	end
	if P_.vest then
		P_.vest.CFrame = upper * CFrame.new(0, 3.78 * s, 0) * ROLL
		P_.vestStripe.CFrame = upper * CFrame.new(0, 3.58 * s, 0) * ROLL
		P_.vestPocketL.CFrame = upper * CFrame.new(-0.36 * build * s, 3.28 * s, -0.50 * s)
		P_.vestPocketR.CFrame = upper * CFrame.new(0.36 * build * s, 3.28 * s, -0.50 * s)
	end
	if P_.scarf then
		P_.scarf.CFrame = upper * CFrame.new(0, 4.78 * s, 0)
		P_.scarfTail.CFrame = upper * CFrame.new(0.30 * s, 4.10 * s, -0.50 * s) * CFrame.Angles(0.08, 0, 0.10)
	end
	if P_.apron then
		P_.apron.CFrame = upper * CFrame.new(0, 3.45 * s, -0.46 * s)
		P_.apronStrap.CFrame = upper * CFrame.new(0, 4.26 * s, -0.48 * s)
		P_.apronPocket.CFrame = upper * CFrame.new(0, 3.02 * s, -0.59 * s)
	end
	if P_.satchel then
		P_.satchel.CFrame = upper * CFrame.new(-0.92 * build * s, 2.92 * s, 0.08 * s)
		P_.satchelFlap.CFrame = upper * CFrame.new(-0.92 * build * s, 3.30 * s, 0.08 * s)
		P_.satchelStrap.CFrame = upper * CFrame.new(0.08 * s, 3.86 * s, -0.54 * s) * CFrame.Angles(0, 0, 0.62)
	end
	if P_.towel then
		P_.towel.CFrame = upper * CFrame.new(-0.62 * build * s, 4.00 * s, -0.40 * s) * CFrame.Angles(0.06, 0, 0.08)
		P_.towelFold.CFrame = upper * CFrame.new(-0.70 * build * s, 4.58 * s, -0.05 * s) * CFrame.Angles(0, 0, 0.42)
	end
	-- idle life beat: every ~9s an unoccupied person lifts a hand
	-- (check a watch / adjust a cap) instead of freezing
	local idlePulse = 0
	if not pose.walkPhase and not pose.gesture and not pose.work
		and not pose.seated and not pose.armsCrossed and not pose.celebrate then
		local cyc = (t * 0.11 + npc.phase * 0.37) % 1
		if cyc < 0.12 then idlePulse = math.sin(cyc / 0.12 * math.pi) end
	end
	-- arms: counter-swing against the legs, talk with alternating
	-- open hands, two-handed wand grip with recoil when working
	for _, side in ipairs({ "L", "R" }) do
		local sign = side == "L" and 1 or -1
		local shoulder = npc["shoulder" .. side]
		local angX = 0.04 * sign + math.sin(t * 1.15 + npc.phase + sign * 1.7) * 0.045 + breath * 0.02
		local angZ = (0.11 + breath * 0.015) * -sign
		local elbow = (side == "R" and 0.40 or 0.28) + math.sin(t * 1.1 + npc.phase + sign) * 0.05
		local elbowZ, handPitch = 0, 0.10
		if pose.celebrate then
			angX, angZ, elbow = 2.9, 0.5 * -sign + math.sin(t * 8 + npc.phase) * 0.22, 0.25
		elseif pose.work then
			local recoil = math.sin(t * 17 + npc.phase) * 0.012
			if side == "R" then
				angX, angZ, elbow, elbowZ = 1.16 + sweep * 0.16 + recoil, -0.10 + sweep * 0.08, 0.42, -0.12
			else
				angX, angZ, elbow, elbowZ = 0.94 + sweep * 0.20 + recoil, 0.50 - sweep * 0.10, 0.62, 0.18
			end
			handPitch = 0.55 -- wrapped around the wand grip
		elseif pose.handsOnHips then
			angX, angZ, elbow, elbowZ = 0.35, 0.90 * -sign, 1.65, 0.75 * sign
		elseif pose.thumbsUp and side == "R" then
			angX, angZ, elbow, handPitch = 1.35, 0.15, 0.50, -0.4
		elseif pose.armsCrossed then
			angX, angZ, elbow, elbowZ = 0.62, 0.55 * sign, 1.85, 0.90 * sign
		elseif pose.holdBars then
			angX, elbow, handPitch = 1.02, 0.32, 0.5
		elseif pose.gesture then
			local gw = npc._gestureWeight or 1
			local dom = side == "R" and gesDomR or (1 - gesDomR)
			local ph = t * gesFreq + npc.phase + (side == "R" and 0 or 2.2)
			angX = ((0.40 + 0.42 * dom)
				+ math.sin(ph) * (0.15 + 0.21 * dom) * gesEnergy) * gw
			elbow = (side == "R" and 0.40 or 0.28)
				+ ((0.30 + 0.38 * (1 - dom))
					+ math.cos(ph) * (0.14 + 0.22 * dom) * gesEnergy) * gw
			elbowZ = (side == "R" and -0.18 or 0.22) * gw
			angZ = 0.20 * -sign + math.cos(ph + sign) * 0.10 * gesEnergy
			handPitch = -0.5 -- open palm up, talking
		elseif pose.walkPhase then
			angX = -math.sin(pose.walkPhase) * (pose.armSwing or 0.55) * sign
			elbow = pose.jogging and 1.15 + math.sin(pose.walkPhase * 2) * 0.16
				or 0.34 + 0.28 * math.max(0, -math.sin(pose.walkPhase) * sign)
		elseif side == "R" and idlePulse > 0 then
			angX = angX + idlePulse * 0.55
			elbow = elbow + idlePulse * 0.85
			handPitch = -0.3 * idlePulse
		end
		if side == "R" and pose.wave and pose.wave > 0 then
			angX = 2.8 * pose.wave
			angZ = math.sin(t * 9) * 0.4 * pose.wave - 0.15
			elbow = 0.22 + math.sin(t * 9 + 1.2) * 0.18 * pose.wave
			handPitch = 0.2
		end
		if side == "L" and pose.armRaiseL then angX, elbow = -pose.armRaiseL, 0.35 end
		if side == "R" and pose.armRaiseR then angX, elbow = -pose.armRaiseR, 0.35 end
		local lift = (pose.gesture or pose.work) and 0.04 * s
			or pose.walkPhase and math.sin(pose.walkPhase) * 0.035 * s * sign
			or breath * 0.015 * s -- walk: shoulders seesaw against pelvis
		local shPos = Vector3.new(shoulder.X, shoulder.Y + lift, shoulder.Z)
		local shCF = upper * CFrame.new(shPos) * CFrame.Angles(angX, 0, angZ)
		P_["shoulder" .. side].CFrame = upper * CFrame.new(shPos)
		P_["arm" .. side].CFrame = shCF * CFrame.new(0, -0.54 * s, 0) * ROLL
		local elbowCF = shCF * CFrame.new(0, -1.10 * s, 0)
		P_["elbow" .. side].CFrame = elbowCF
		local foreCF = elbowCF * CFrame.Angles(elbow, 0, elbowZ)
		P_["fore" .. side].CFrame = foreCF * CFrame.new(0, -0.49 * s, 0) * ROLL
		if npc.opts.longSleeves then
			P_["cuff" .. side].CFrame = foreCF * CFrame.new(0, -0.92 * s, 0) * ROLL
		else -- sleeve hem at the end of the upper arm
			P_["cuff" .. side].CFrame = shCF * CFrame.new(0, -1.02 * s, 0) * ROLL
		end
		local wristCF = foreCF * CFrame.new(0, -1.02 * s, 0)
			* CFrame.Angles(handPitch, 0, elbowZ * 0.4)
		P_["hand" .. side].CFrame = wristCF * CFrame.new(0, -0.14 * s, 0)
		P_["fingers" .. side].CFrame = wristCF * CFrame.new(0, -0.46 * s, -0.01 * s)
		P_["thumb" .. side].CFrame = wristCF
			* CFrame.new((side == "L" and 0.23 or -0.23) * s, -0.22 * s, -0.10 * s)
			* CFrame.Angles(0, 0, (side == "L" and -0.5 or 0.5))
		if side == "R" then npc.handRCF = P_["hand" .. side].CFrame end
		if side == "L" then npc.handLCF = P_["hand" .. side].CFrame end
	end
	-- head + acting face: blink, talking mouth, brows that raise
	-- in greeting and lower in spray-focus, smile with attention
	local blinkCycle = (t * 0.31 + npc.phase * 0.37) % 1
	local blink = blinkCycle < 0.035 and math.sin(blinkCycle / 0.035 * math.pi) or 0
	local eyeScale = 1 - blink * 0.88
	local talk = pose.gesture and math.clamp(0.35 + 0.65 * math.abs(
		math.sin(t * 6.3 + npc.phase) + 0.35 * math.sin(t * 11.7 + npc.phase)), 0, 1) or 0
	local smile = pose.celebrate and 1 or pose.gesture and 0.55
		or attention * 0.35 + (pose.work and 0.1 or 0)
	local browRaise = (pose.celebrate and 0.05 or pose.gesture and 0.03
		or pose.work and -0.035 or attention * 0.02) * s
	local headCF = upper * CFrame.new(0, 5.40 * s, 0)
		* CFrame.Angles(-(pose.headTilt or 0) + headPitch, headYaw,
			-pelvisRoll * 0.6 + math.sin(t * 0.7 + npc.phase) * 0.03)
	P_.head.CFrame = headCF
	P_.jaw.CFrame = headCF * CFrame.new(0, -0.40 * s, -0.07 * s)
	P_.nose.CFrame = headCF * CFrame.new(0, -0.07 * s, -0.48 * s)
	for _, side in ipairs({ "L", "R" }) do
		local ex = (side == "L" and -0.23 or 0.23) * s
		P_["eye" .. side].Size = Vector3.new(0.23 * s, 0.29 * eyeScale * s, 0.13 * s)
		P_["eye" .. side].CFrame = headCF * CFrame.new(ex, 0.14 * s, -0.42 * s)
		P_["iris" .. side].Size = Vector3.new(0.15 * s, 0.20 * eyeScale * s, 0.08 * s)
		P_["iris" .. side].CFrame = headCF * CFrame.new(ex, 0.14 * s, -0.46 * s)
		P_["pupil" .. side].Size = Vector3.new(0.07 * s, 0.12 * eyeScale * s, 0.07 * s)
		P_["pupil" .. side].CFrame = headCF * CFrame.new(ex, 0.14 * s, -0.49 * s)
		P_["glint" .. side].Size = Vector3.new(0.045 * s, 0.045 * eyeScale * s, 0.04 * s)
		P_["glint" .. side].CFrame = headCF * CFrame.new(ex + 0.04 * s, 0.20 * s, -0.525 * s)
		local browAng = pose.work and (side == "L" and -0.30 or 0.30)
			or (side == "L" and -0.10 or 0.10) * (1 - smile * 0.6)
		P_["brow" .. side].CFrame = headCF
			* CFrame.new(ex, 0.34 * s + browRaise, -0.34 * s)
			* CFrame.Angles(0, 0, browAng)
		P_["ear" .. side].CFrame = headCF * CFrame.new((side == "L" and -0.47 or 0.47) * s, -0.02 * s, 0)
	end
	P_.cheekL.CFrame = headCF * CFrame.new(-0.32 * s, -0.20 * s, -0.33 * s)
	P_.cheekR.CFrame = headCF * CFrame.new(0.32 * s, -0.20 * s, -0.33 * s)
	P_.mouth.Size = Vector3.new((0.26 + talk * 0.05) * s, (0.07 + talk * 0.13) * s, 0.08 * s)
	P_.mouth.CFrame = headCF * CFrame.new(0, (-0.37 - talk * 0.02) * s, -0.44 * s)
	P_.mouthL.CFrame = headCF
		* CFrame.new((-0.17 - smile * 0.03) * s, (-0.33 + smile * 0.035 - talk * 0.01) * s, -0.38 * s)
		* CFrame.Angles(0, 0, -0.55)
	P_.mouthR.CFrame = headCF
		* CFrame.new((0.17 + smile * 0.03) * s, (-0.33 + smile * 0.035 - talk * 0.01) * s, -0.38 * s)
		* CFrame.Angles(0, 0, 0.55)
	if P_.glassesL then
		P_.glassesL.CFrame = headCF * CFrame.new(-0.23 * s, 0.14 * s, -0.52 * s)
		P_.glassesR.CFrame = headCF * CFrame.new(0.23 * s, 0.14 * s, -0.52 * s)
		P_.glassesBridge.CFrame = headCF * CFrame.new(0, 0.20 * s, -0.53 * s)
	end
	if P_.hairSideL and P_.hairSideR then
		local drop = npc.opts.hairStyle == "long" and -0.34 or 0.12
		P_.hairSideL.CFrame = headCF * CFrame.new(-0.48 * s, drop * s, 0.24 * s)
		P_.hairSideR.CFrame = headCF * CFrame.new(0.48 * s, drop * s, 0.24 * s)
	elseif P_.hairSideL then -- cap: hair mass showing at the back
		P_.hairSideL.CFrame = headCF * CFrame.new(0, 0.02 * s, 0.38 * s)
	end
	if P_.hair then
		local style = npc.opts.hairStyle
		if style == "hat" then
			P_.hair.CFrame = headCF * CFrame.new(0, 0.48 * s, 0) * ROLL
			P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.76 * s, 0) * ROLL
			P_.hairStrandL.CFrame = headCF * CFrame.new(0, 0.52 * s, 0) * ROLL -- band
			P_.hairStrandR.CFrame = headCF * CFrame.new(0.42 * s, 0.60 * s, -0.18 * s) -- knot
		elseif style == "cap" then
			P_.hair.CFrame = headCF * CFrame.new(0, 0.42 * s, 0.06 * s)
			P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.32 * s, -0.72 * s) * CFrame.Angles(-0.14, 0, 0)
			P_.hairBack.CFrame = headCF * CFrame.new(0, 0.74 * s, 0.06 * s) -- button
			P_.hairStrandL.CFrame = headCF * CFrame.new(0, 0.30 * s, 0.48 * s) -- back strap
			P_.hairStrandR.CFrame = headCF * CFrame.new(0, 0.68 * s, 0.04 * s) -- centre seam
		elseif style == "mohawk" then
			P_.hairBack.CFrame = headCF * CFrame.new(0, 0.32 * s, 0.06 * s)
			P_.hair.CFrame = headCF * CFrame.new(0, 0.76 * s, 0)
			P_.hairStrandL.CFrame = headCF * CFrame.new(0, 0.92 * s, -0.28 * s) * CFrame.Angles(0.25, 0, 0)
			P_.hairStrandR.CFrame = headCF * CFrame.new(0, 0.92 * s, 0.28 * s) * CFrame.Angles(-0.25, 0, 0)
		elseif style == "short" then
			P_.hair.CFrame = headCF * CFrame.new(0, 0.38 * s, 0.08 * s)
			P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.50 * s, -0.36 * s) * CFrame.Angles(0.35, 0, 0)
			P_.hairBack.CFrame = headCF * CFrame.new(0, 0.04 * s, 0.38 * s)
			P_.hairStrandL.CFrame = headCF * CFrame.new(-0.34 * s, 0.46 * s, -0.40 * s) * CFrame.Angles(0.2, 0, -0.35)
			P_.hairStrandR.CFrame = headCF * CFrame.new(0.34 * s, 0.46 * s, -0.40 * s) * CFrame.Angles(0.2, 0, 0.35)
		else
			P_.hair.CFrame = headCF * CFrame.new(0, 0.38 * s, 0.08 * s)
			if P_.hairBack then P_.hairBack.CFrame = headCF * CFrame.new(0, 0.02 * s, 0.38 * s) end
			if P_.hairExtra then
				if style == "long" then
					P_.hairExtra.CFrame = headCF * CFrame.new(0, -0.58 * s, 0.44 * s)
				else -- bun / greybun
					P_.hairExtra.CFrame = headCF * CFrame.new(0, 0.72 * s, 0.36 * s)
				end
			end
			local lockY = style == "long" and -0.16 or 0.28
			P_.hairStrandL.CFrame = headCF * CFrame.new(-0.44 * s, lockY * s, -0.34 * s) * CFrame.Angles(0, 0, -0.12)
			P_.hairStrandR.CFrame = headCF * CFrame.new(0.44 * s, lockY * s, -0.34 * s) * CFrame.Angles(0, 0, 0.12)
		end
	end
end

local SKIN = { Color3.fromRGB(255, 214, 178), Color3.fromRGB(240, 190, 150), Color3.fromRGB(198, 140, 100),
	Color3.fromRGB(150, 102, 70), Color3.fromRGB(110, 72, 48), Color3.fromRGB(84, 54, 38) }

-- The cast
local shopkeeper = makePerson("Shopkeeper", { label = "Wanda - Shop Owner", longSleeves = true, character = "Char_Shopkeeper", skin = SKIN[4], shirt = Color3.fromRGB(52, 92, 140),
	stripe = Color3.fromRGB(250, 200, 40), pants = Color3.fromRGB(60, 60, 70), hairColor = C.black,
	hairStyle = "short", apron = true, glasses = true, build = 1.02,
	jacket = Color3.fromRGB(34, 62, 104), shoes = Color3.fromRGB(52, 44, 48) })
local dogWalker = makePerson("DogWalker", { label = "Neighbor - Dog Walker", character = "Char_HomeownerWoman", skin = SKIN[5], shirt = Color3.fromRGB(250, 190, 60),
	stripe = Color3.fromRGB(200, 90, 40), pants = Color3.fromRGB(70, 80, 140), hairColor = C.black, hairStyle = "bun", shorts = true,
	build = 0.94, jacket = Color3.fromRGB(0, 140, 140), shoes = Color3.fromRGB(245, 246, 248) })
local bikeKid = makePerson("BikeKid", { character = "Char_Kid", skin = SKIN[3], shirt = Color3.fromRGB(70, 190, 120),
	stripe = C.white, pants = Color3.fromRGB(220, 90, 60), hairColor = Color3.fromRGB(40, 28, 20),
	hairStyle = "mohawk", scale = 0.72, build = 0.88, jacket = Color3.fromRGB(34, 120, 74),
	shoes = Color3.fromRGB(220, 60, 50) })
local jogger = makePerson("Jogger", { label = "Jogger", character = "Char_Jogger", skin = SKIN[1], shirt = Color3.fromRGB(240, 110, 170),
	stripe = C.white, pants = Color3.fromRGB(40, 40, 48), hairColor = Color3.fromRGB(220, 180, 90),
	hairStyle = "long", shoes = Color3.fromRGB(250, 120, 60), build = 0.92,
	jacket = Color3.fromRGB(196, 72, 128) })
local mailCarrier = makePerson("MailCarrier", { label = "Mail Carrier", longSleeves = true, character = "Char_MailCarrier", skin = SKIN[6], shirt = Color3.fromRGB(90, 130, 200),
	stripe = Color3.fromRGB(40, 60, 120), pants = Color3.fromRGB(50, 66, 110), hairColor = C.black,
	hairStyle = "cap", hatColor = Color3.fromRGB(40, 60, 120), vest = Color3.fromRGB(240, 150, 40),
	shoes = Color3.fromRGB(40, 42, 50) })
local porchSitter = makePerson("PorchSitter", { label = "Neighbor", longSleeves = true, character = "Char_HomeownerWoman", skin = SKIN[2], shirt = Color3.fromRGB(160, 130, 200),
	stripe = C.white, pants = Color3.fromRGB(120, 110, 140), hairColor = Color3.fromRGB(215, 215, 218),
	hairStyle = "greybun", glasses = true, scale = 0.94, scarf = Color3.fromRGB(190, 70, 90),
	build = 0.96, jacket = Color3.fromRGB(104, 84, 140), shoes = Color3.fromRGB(96, 64, 84) })
local kidA = makePerson("KidA", { character = "Char_Kid", skin = SKIN[4], shirt = Color3.fromRGB(240, 140, 50), stripe = C.white,
	pants = Color3.fromRGB(60, 90, 160), hairColor = C.black, hairStyle = "short", scale = 0.68,
	build = 0.86, jacket = Color3.fromRGB(196, 96, 30), shoes = Color3.fromRGB(245, 246, 248) })
local plazaCrew = makePerson("PlazaCrew", { label = "Crew Guide", longSleeves = true, character = "Char_Worker", skin = SKIN[3], shirt = Color3.fromRGB(44, 92, 104),
	stripe = Color3.fromRGB(212, 172, 84), pants = Color3.fromRGB(62, 66, 72), hairColor = Color3.fromRGB(40, 28, 20),
	hairStyle = "cap", hatColor = Color3.fromRGB(52, 96, 78), vest = Color3.fromRGB(212, 172, 84),
	build = 1.08, gloves = Color3.fromRGB(255, 122, 26), shoes = Color3.fromRGB(84, 60, 40) }) -- round 7
CONFIG.stallVendor = makePerson("StallVendor", { label = "Stall Vendor", character = "Char_Worker", skin = SKIN[2], shirt = Color3.fromRGB(232, 112, 64),
	stripe = C.white, pants = Color3.fromRGB(52, 84, 140), hairColor = Color3.fromRGB(60, 40, 24),
	hairStyle = "cap", hatColor = Color3.fromRGB(20, 168, 168), apron = true, build = 1.04,
	jacket = Color3.fromRGB(168, 72, 36), gloves = Color3.fromRGB(20, 168, 168),
	shoes = Color3.fromRGB(245, 246, 248) })
local kidB = makePerson("KidB", { character = "Char_Kid", skin = SKIN[1], shirt = Color3.fromRGB(110, 170, 240), stripe = C.white,
	pants = Color3.fromRGB(240, 200, 220), hairColor = Color3.fromRGB(160, 100, 50), hairStyle = "bun", scale = 0.66,
	build = 0.84, jacket = Color3.fromRGB(70, 120, 190), shoes = Color3.fromRGB(240, 110, 170) })
-- CREW-A visible workers: Dex + Mara (the hireable crew) actually
-- washing the hub wash-bay demo wall, animated in the NPC loop below
-- (wand + spray stream + shrinking dirt / foam blobs), not cards only.
CONFIG.crewWash = makePerson("CrewDex", { label = "Dex - Demo Crew", character = "Char_Worker", skin = SKIN[3],
	shirt = Color3.fromRGB(0, 168, 168), stripe = C.white, pants = Color3.fromRGB(38, 52, 72),
	hairColor = Color3.fromRGB(40, 28, 20), hairStyle = "cap", hatColor = Color3.fromRGB(255, 122, 26),
	vest = Color3.fromRGB(212, 172, 84), build = 1.12,
	gloves = Color3.fromRGB(255, 122, 26), shoes = Color3.fromRGB(40, 42, 50) })
CONFIG.crewFoam = makePerson("CrewMara", { label = "Mara - Demo Crew", character = "Char_Worker", skin = SKIN[5],
	shirt = Color3.fromRGB(250, 190, 60), stripe = C.white, pants = Color3.fromRGB(52, 84, 140),
	hairColor = C.black, hairStyle = "bun", vest = Color3.fromRGB(0, 168, 168), build = 0.96,
	gloves = Color3.fromRGB(20, 168, 168), shoes = Color3.fromRGB(245, 246, 248) })
do -- crew tools + wash-bay facade depth (framed demo wall, puddles,
	-- hose coil; no new sign -- WASH BAY already names it)
	local m = model(world, "CrewWashProps")
	local P_ = {}
	CONFIG.crewProps = P_
	P_.wand = npcPart(m, Vector3.new(0.22, 2.6, 0.22), Color3.fromRGB(255, 122, 26), Enum.Material.Metal, Enum.PartType.Cylinder)
	P_.wandTip = npcPart(m, Vector3.new(0.42, 0.5, 0.42), C.black, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	P_.stream = npcPart(m, Vector3.new(1, 0.32, 0.32), Color3.fromRGB(140, 225, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
	P_.stream.Transparency = 0.45
	P_.splash = npcPart(m, Vector3.new(2.6, 2.6, 0.16), Color3.fromRGB(220, 248, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
	P_.splash.Transparency = 0.55
	P_.cleanStripe = npcPart(m, Vector3.new(0.2, 7.6, 0.14), Color3.fromRGB(238, 240, 242), Enum.Material.Concrete, Enum.PartType.Ball)
	P_.foamGun = npcPart(m, Vector3.new(0.5, 1.7, 0.5), Color3.fromRGB(250, 250, 252), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	P_.foamBlobs = {}
	for i = 1, 6 do
		local b = npcPart(m, Vector3.new(1.3, 1.3, 0.5), Color3.fromRGB(252, 254, 255), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		b.Transparency = 0.15
		P_.foamBlobs[i] = b
	end
	for _, fx in ipairs({ 33.8, 42, 50.2 }) do -- demo-wall frame posts
		local post = npcPart(m, Vector3.new(0.55, 8.8, 0.55), Color3.fromRGB(0, 140, 150), Enum.Material.Metal)
		post.CFrame = CFrame.new(fx, 4.4, 32.15); post.CanCollide = true
	end
	local rail = npcPart(m, Vector3.new(17.2, 0.55, 0.55), Color3.fromRGB(20, 60, 110), Enum.Material.Metal)
	rail.CFrame = CFrame.new(42, 8.75, 32.15)
	for i, px in ipairs({ 36.5, 41, 46.5 }) do -- wet sheen puddles on the slab
		local pud = npcPart(m, Vector3.new(3.4 - i * 0.4, 0.08, 2.2), Color3.fromRGB(120, 200, 235), Enum.Material.Glass, Enum.PartType.Cylinder)
		pud.CFrame = CFrame.new(px, 0.38, 36.2) * CFrame.Angles(0, 0, math.pi / 2)
		pud.Transparency = 0.35
	end
	for i = 0, 2 do -- coiled hose rings by the washer unit
		local ring = npcPart(m, Vector3.new(0.34, 2.5 - i * 0.45, 2.5 - i * 0.45), Color3.fromRGB(30, 34, 40), Enum.Material.Rubber, Enum.PartType.Cylinder)
		ring.CFrame = CFrame.new(35.2, 0.55 + i * 0.36, 41.6) * CFrame.Angles(0, 0, math.pi / 2)
	end
end
-- v6: one homeowner per PRIVATE SITE, spawned with the instance and
-- torn down with it. Looks per job; pos/hint come from the template.
local HOMEOWNER_LOOKS = {
	maple_house = { character = "Char_HomeownerMan", skin = SKIN[2], shirt = Color3.fromRGB(190, 70, 60), stripe = C.white,
		pants = Color3.fromRGB(90, 100, 120), hairColor = Color3.fromRGB(90, 60, 36),
		hairStyle = "cap", hatColor = Color3.fromRGB(40, 90, 60), build = 1.06,
		jacket = Color3.fromRGB(140, 48, 40), shoes = Color3.fromRGB(120, 84, 54) },
	blue_house = { character = "Char_HomeownerMan", skin = SKIN[3], shirt = Color3.fromRGB(70, 110, 200), stripe = C.white,
		pants = Color3.fromRGB(50, 54, 70), hairColor = C.black, hairStyle = "short",
		jacket = Color3.fromRGB(44, 74, 140), shoes = Color3.fromRGB(245, 246, 248) },
	brick_pool = { character = "Char_HomeownerWoman", skin = SKIN[1], shirt = Color3.fromRGB(240, 180, 60), stripe = C.white,
		pants = Color3.fromRGB(240, 240, 245), hairColor = Color3.fromRGB(220, 180, 90), hairStyle = "long", shorts = true, build = 0.92,
		jacket = Color3.fromRGB(196, 140, 36), shoes = Color3.fromRGB(20, 168, 168) },
	green_cars = { character = "Char_HomeownerWoman", skin = SKIN[5], shirt = Color3.fromRGB(80, 160, 90), stripe = Color3.fromRGB(250, 220, 120),
		pants = Color3.fromRGB(90, 70, 50), hairColor = C.black, hairStyle = "bun",
		jacket = Color3.fromRGB(52, 116, 64), shoes = Color3.fromRGB(245, 246, 248) },
	mansion_estate = { character = "Char_HomeownerWoman", skin = SKIN[2], shirt = Color3.fromRGB(52, 56, 72), stripe = Color3.fromRGB(250, 200, 40),
		pants = Color3.fromRGB(240, 238, 228), hairColor = Color3.fromRGB(215, 215, 218),
		hairStyle = "greybun", glasses = true, build = 0.94,
		jacket = Color3.fromRGB(38, 40, 56), shoes = Color3.fromRGB(52, 44, 48) },
	storefront_plaza = { character = "Char_Shopkeeper", skin = SKIN[4], shirt = Color3.fromRGB(160, 44, 44), stripe = C.white,
		pants = Color3.fromRGB(40, 44, 52), hairColor = Color3.fromRGB(40, 28, 20),
		hairStyle = "cap", hatColor = Color3.fromRGB(120, 44, 44), apron = true, build = 1.08,
		jacket = Color3.fromRGB(116, 32, 32), shoes = Color3.fromRGB(40, 42, 50) },
	farm = { character = "Char_HomeownerMan", skin = SKIN[2], shirt = Color3.fromRGB(190, 60, 50), stripe = Color3.fromRGB(250, 220, 160),
		pants = Color3.fromRGB(70, 90, 150), hairColor = Color3.fromRGB(120, 90, 60),
		hairStyle = "hat", hatColor = Color3.fromRGB(232, 196, 110), vest = Color3.fromRGB(220, 200, 60),
		build = 1.10, gloves = Color3.fromRGB(120, 84, 54), shoes = Color3.fromRGB(84, 60, 40) },
}
local QUICK_OWNER_LOOK = { character = "Char_HomeownerMan", skin = SKIN[3], shirt = Color3.fromRGB(90, 140, 180), stripe = C.white,
	pants = Color3.fromRGB(70, 74, 84), hairColor = Color3.fromRGB(60, 44, 30), hairStyle = "short" }

-- Called by buildSiteInstance while world/OFF point at the site, so
-- the model + talk prompt land in the site folder (owner-validated).
-- WAVE2 homeowner personality lines by job type: {near, 30%, 65%, 90%}
local HOMEOWNER_LINES = {
	maple_house = { "Mind the flower beds!", "The siding's waking up...", "Wow, look at that shine!", "Nearly perfect -- porch lemonade's on me!" },
	blue_house = { "Garage door sticks -- spray gentle there.", "Blue's coming back!", "Neighbors are slowing down to stare.", "Best the house has looked in years!" },
	brick_pool = { "Pool deck gets slippery -- careful!", "Algae's losing, finally.", "That coping sparkles now.", "Pool party this weekend, you're invited!" },
	green_cars = { "Both cars, please -- no favorites.", "Paint's showing under the grime!", "Chrome! I forgot it had chrome.", "Showroom fresh. Both of them!" },
	mansion_estate = { "The conservatory glass is delicate, dear.", "The motor court approves.", "Simply radiant, darling.", "The estate has not gleamed like this since '98." },
	storefront_plaza = { "Inspector comes Monday -- no pressure!", "Lot lines are showing again.", "Customers will think we remodeled.", "Health inspector? Bring him on!" },
	farm = { "Mind the hens, they mind you.", "Barn's red again under there!", "Silo shines clear to the road.", "Finest-looking farm in the county!" },
	_quick = { "Mind the flower beds!", "Getting there...", "Wow, look at that shine!", "Nearly perfect!" },
}
spawnSiteHomeowner = function(instance)
	local site = instance.template.site
	local look = HOMEOWNER_LOOKS[instance.id] or QUICK_OWNER_LOOK
	look.label = look.label or "Homeowner"
	local person = makePerson("Homeowner_" .. instance.id, look)
	local pos = Vector3.new(site.ownerPos[1] + OFF.x, 0, site.ownerPos[2] + OFF.z)
	local entry = { npc = person, pos = pos, jobId = instance.id, instance = instance }
	instance.homeownerEntry = entry
	table.insert(siteHomeowners, entry)
	posePerson(person, CFrame.new(pos) * CFrame.Angles(0, math.pi, 0), 0, { armsCrossed = true })
	local hint = site.hint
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
	local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
	dog.parts.body = npcPart(m, Vector3.new(1.10, 1.10, 2.30), fur, Enum.Material.Fabric, BALL)
	dog.parts.head = npcPart(m, Vector3.new(0.98, 0.92, 1.02), fur, Enum.Material.Fabric, BALL)
	dog.parts.snout = npcPart(m, Vector3.new(0.58, 0.52, 0.80), furDark, Enum.Material.Fabric, BALL)
	dog.parts.nose = npcPart(m, Vector3.new(0.32, 0.28, 0.24), C.black, Enum.Material.SmoothPlastic, BALL)
	dog.parts.eyeL = npcPart(m, Vector3.new(0.15, 0.17, 0.12), C.black, Enum.Material.SmoothPlastic, BALL)
	dog.parts.eyeR = npcPart(m, Vector3.new(0.15, 0.17, 0.12), C.black, Enum.Material.SmoothPlastic, BALL)
	dog.parts.tongue = npcPart(m, Vector3.new(0.30, 0.10, 0.52), Color3.fromRGB(240, 130, 150), Enum.Material.SmoothPlastic, BALL)
	dog.parts.earL = npcPart(m, Vector3.new(0.30, 0.92, 0.58), furDark, Enum.Material.Fabric, BALL)
	dog.parts.earR = npcPart(m, Vector3.new(0.30, 0.92, 0.58), furDark, Enum.Material.Fabric, BALL)
	dog.parts.collar = npcPart(m, Vector3.new(0.36, 1.06, 1.06), C.red, Enum.Material.Fabric, CYL)
	dog.parts.tail = npcPart(m, Vector3.new(1.30, 0.30, 0.30), furDark, Enum.Material.Fabric, CYL)
	for _, leg in ipairs({ "FL", "FR", "BL", "BR" }) do
		dog.parts["leg" .. leg] = npcPart(m, Vector3.new(1.25, 0.44, 0.44), fur, Enum.Material.Fabric, CYL)
	end
	dog.parts.leash = npcPart(m, Vector3.new(1, 0.09, 0.09), C.red, Enum.Material.Fabric, Enum.PartType.Cylinder)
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
	{ npc = dogWalker, from = Vector3.new(-85, 0.45, 18), to = Vector3.new(85, 0.45, 18), speed = 7, dist = 40, dir = 1, dog = true },
	{ npc = jogger, from = Vector3.new(85, 0.45, -18), to = Vector3.new(-85, 0.45, -18), speed = 13, dist = 60, dir = 1, jogging = true },
	{ npc = mailCarrier, from = Vector3.new(-85, 0.45, 16.8), to = Vector3.new(85, 0.45, 16.8), speed = 6, dist = 60, dir = 1, mail = true },
	{ npc = bikeKid, from = Vector3.new(-85, 0, -8.6), to = Vector3.new(85, 0, -8.6), speed = 17, dist = 20, dir = 1, bike = true },
}

local npcTime = 0
RunService.Heartbeat:Connect(function(dt)
	dt = math.min(dt or 0.016, 0.1)
	-- Perf: hub NPCs posed at full Heartbeat rate (~60Hz),
	-- ~15 people x ~30 anchored parts of CFrame writes that
	-- replicate to every client -- including players on private
	-- sites 3,000+ studs away who cannot see the hub through
	-- fog. Pose at 30Hz, and skip hub posing entirely while
	-- nobody is near the hub (sites start at x=3000; hub is
	-- 230x200 around the origin). Site homeowners below still
	-- run every step (milestones/bubbles), walkers freeze
	-- while unseen and resume where they left off.
	CONFIG._npcAcc = (CONFIG._npcAcc or 0) + dt -- on CONFIG: 200-local cap
	if CONFIG._npcAcc < 1 / 30 then return end
	dt = CONFIG._npcAcc
	CONFIG._npcAcc = 0
	npcTime += dt
	local t = npcTime
	local hubNear = false
	for _, p in ipairs(Players:GetPlayers()) do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if root and math.abs(root.Position.X) < 400
			and math.abs(root.Position.Z) < 400 then
			hubNear = true
			break
		end
	end

	if hubNear then
	-- reduced-motion: any hub-near player with it on eases shared
	-- world motion to 15% (see stepWorldMotion); scale eased, no pop
	local wantScale = 1
	for _, p in ipairs(Players:GetPlayers()) do
		local pd = playerData[p]
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if pd and pd.settings and pd.settings.reducedMotion and root
			and math.abs(root.Position.X) < 400
			and math.abs(root.Position.Z) < 400 then
			wantScale = 0.15
			break
		end
	end
	CONFIG._worldScale = (CONFIG._worldScale or 1)
		+ (wantScale - (CONFIG._worldScale or 1)) * (1 - math.exp(-dt / 0.4))
	CONFIG.stepWorldMotion(t, CONFIG._worldScale)
	-- Shopkeeper behind the counter; waves when a player is near.
	local skPos = Vector3.new(8, 0.6, -40) -- hub-compact shop counter
	local near = nearestPlayerPos(skPos, 26)
	local skCF = near and CFrame.lookAt(skPos, Vector3.new(near.X, skPos.Y, near.Z))
		or CFrame.new(skPos) * CFrame.Angles(0, math.pi + math.sin(t * 0.4) * 0.3, 0)
	posePerson(shopkeeper, skCF, t, { gesture = near ~= nil, attention = near and 1 or 0,
		wave = near and CONFIG.waveEnv(t, 13, 0) or 0 }) -- Wanda greets + talks with her hands
	npcSay(shopkeeper, near and "Gear's inside -- foam is 2x clean!" or "")
	-- round 7 plaza crew: rotating first-5-minutes guidance
	local bcPos = Vector3.new(8.6, 0.45, 43) -- promenade right edge, clear of the 10-wide path; seen from spawn (0,58)
	local bcNear = nearestPlayerPos(bcPos, 30)
	local bcCF = bcNear and CFrame.lookAt(bcPos, Vector3.new(bcNear.X, bcPos.Y, bcNear.Z))
		or CFrame.new(bcPos) * CFrame.Angles(0, math.pi * 0.8 + math.sin(t * 0.35) * 0.3, 0)
	posePerson(plazaCrew, bcCF, t, { gesture = bcNear ~= nil, attention = bcNear and 1 or 0,
		wave = bcNear and CONFIG.waveEnv(t, 17, 5) or 0 })
	local bcLines = { "Tap TAKE A JOB -- START HERE quick job first, ~5 min!",
		"Contracts on your job card pay extra.",
		"Trucks are parked decoration -- refill free beside one.",
		"Co-op on? CO-OP CREW invites a partner." }
	npcSay(plazaCrew, bcNear and (CONFIG.npcPhase() == "night" and "Night shift -- work lights keep the dirt readable." or bcLines[math.floor(t / 6) % #bcLines + 1]) or "")

	local svPos = Vector3.new(-8.6, 0.45, 35) -- promenade left edge, clear of the path; second hero face on the walk in
	local svNear = nearestPlayerPos(svPos, 24)
	local svCF = svNear and CFrame.lookAt(svPos, Vector3.new(svNear.X, svPos.Y, svNear.Z))
		or CFrame.new(svPos) * CFrame.Angles(0, math.pi + math.sin(t * 0.45) * 0.3, 0)
	posePerson(CONFIG.stallVendor, svCF, t, { gesture = svNear ~= nil, attention = svNear and 1 or 0,
		wave = svNear and CONFIG.waveEnv(t, 19, 9) or 0 })
	npcSay(CONFIG.stallVendor, svNear and "Foam first, rinse second!" or "")
	-- CREW-A: Dex pressure-washes the demo dirt half (sweeping wand,
	-- live stream + splash, clean stripe eats the dirt on a 24s loop);
	-- Mara foam-coats the clean half beside him.
	do
		local P_ = CONFIG.crewProps
		local sweep, sweepLift = CONFIG.sweepWave(t, 0, 0.85)
		local hitX, hitY = 38 + sweep * 3.1, 4.3 + sweepLift * 1.9
		posePerson(CONFIG.crewWash, CFrame.new(38, 0.32, 39.2), t,
			{ work = true, sweep = sweep, lean = 0.1 }) -- staggered two-hand grip, torso/eyes follow the sweep
		local hand = CONFIG.crewWash.handRCF and CONFIG.crewWash.handRCF.Position
			or Vector3.new(39.3, 3.6, 38.4)
		local tip = Vector3.new(hand.X + sweep * 0.7, hand.Y + 0.55, hand.Z - 2.3)
		P_.wand.CFrame = CFrame.lookAt((hand + tip) / 2, tip) * CFrame.Angles(math.pi / 2, 0, 0)
		P_.wandTip.CFrame = CFrame.lookAt(tip, Vector3.new(hitX, hitY, 32)) * CFrame.Angles(math.pi / 2, 0, 0)
		local hit = Vector3.new(hitX, hitY, 32.05)
		P_.stream.Size = Vector3.new((hit - tip).Magnitude, 0.32, 0.32)
		P_.stream.CFrame = CFrame.lookAt((tip + hit) / 2, hit) * CFrame.Angles(0, math.pi / 2, 0)
		P_.splash.CFrame = CFrame.new(hitX, hitY, 32.12) * CFrame.Angles(0, 0, math.pi / 2)
		local k = (t % 24) / 24
		local wdt = 0.2 + 7.6 * k
		P_.cleanStripe.Size = Vector3.new(wdt, 7.6, 0.14)
		P_.cleanStripe.CFrame = CFrame.new(34.1 + wdt / 2, 4.2, 32.1)
		local crewNear = nearestPlayerPos(Vector3.new(42, 0, 38), 34)
		npcSay(CONFIG.crewWash, crewNear and "Dex on the wand -- watch the dirt stripe vanish!" or "")
		local foamSweep = CONFIG.sweepWave(t, 2, 1.1)
		posePerson(CONFIG.crewFoam, CFrame.new(46.5, 0.32, 39.6), t,
			{ work = true, sweep = foamSweep, lean = 0.08 })
		local fhand = CONFIG.crewFoam.handRCF and CONFIG.crewFoam.handRCF.Position
			or Vector3.new(47.8, 3.6, 38.8)
		P_.foamGun.CFrame = CFrame.lookAt(fhand + Vector3.new(0, 0.2, -0.8),
			Vector3.new(46.5 + foamSweep * 2.6, 4.4, 32)) * CFrame.Angles(math.pi / 2, 0, 0)
		for i, b in ipairs(P_.foamBlobs) do
			local bx = 43.4 + ((i - 1) % 3) * 2.9 + math.sin(t * 0.7 + i * 1.7) * 0.35
			local by = 2.4 + math.floor((i - 1) / 3) * 3.1 + math.sin(t * 1.3 + i) * 0.22
			b.CFrame = CFrame.new(bx, by, 32.18)
		end
		npcSay(CONFIG.crewFoam, crewNear and "Mara foams first -- rinse does double work." or "")
	end
	end -- hubNear (shop/plaza/demo crew)
	-- Site homeowners watch their property, arms crossed; wave near
	-- the end. Entries are pruned by teardownInstance.
	for _, ho in ipairs(siteHomeowners) do
		local hoNear = nearestPlayerPos(ho.pos, 52)
		-- perf: far-away site homeowners (other players' sites, empty
		-- servers) skip posing entirely; milestone logic below is cheap
		-- and owner-gated, bubble text only changes on state change.
		local hoVisible = hoNear ~= nil
		local pct = (ho.instance ~= nil and not ho.instance.tornDown) and jobPct(ho.instance) or 0
		-- v9 reactions: skeptical -> hands on hips -> thumbs up -> party
		local pose = { armsCrossed = true }
		if pct >= 90 then pose = { celebrate = true }
		elseif pct >= 65 then pose = { thumbsUp = true }
		elseif pct >= 30 then pose = { handsOnHips = true }
		elseif hoNear and (ho.pos - hoNear).Magnitude < 16 then pose = { wave = 1, attention = 1 } end
		-- round 3 inspect walk: at each milestone band the homeowner
		-- steps out toward the property and back (walk cycle), instead
		-- of standing frozen for a 35-minute job.
		ho.inspectT = ho.inspectT or 0
		local band = pct >= 90 and 3 or pct >= 65 and 2 or pct >= 30 and 1 or 0
		if ho.band ~= band then ho.band, ho.inspectT = band, 6 end
		if ho.inspectT > 0 then ho.inspectT -= dt end
		local hoPos = ho.pos
		local walking = false
		if ho.inspectT > 0 and hoNear then
			local phase = 1 - ho.inspectT / 6 -- 0..1 out-and-back
			local out = math.sin(phase * math.pi) * 7
			local dir = (hoNear - ho.pos)
			dir = Vector3.new(dir.X, 0, dir.Z)
			if dir.Magnitude > 1 then
				hoPos = ho.pos + dir.Unit * out
				walking = math.cos(phase * math.pi) ~= 0
				-- face travel (out = toward player, back = home),
				-- phase from distance so feet match ground speed
				ho.faceBack = math.cos(phase * math.pi) < 0
				pose = { walkPhase = out * 1.2, swing = 0.5, armSwing = 0.45 }
				if pct >= 90 and phase > 0.5 then pose = { celebrate = true } end
			end
		end
		local hoCF
		if hoNear and ho.inspectT > 0 and ho.faceBack then
			hoCF = CFrame.lookAt(hoPos, Vector3.new(ho.pos.X, hoPos.Y, ho.pos.Z))
		elseif hoNear then
			hoCF = CFrame.lookAt(hoPos, Vector3.new(hoNear.X, hoPos.Y, hoNear.Z))
		else
			hoCF = CFrame.new(hoPos) * CFrame.Angles(0, math.pi, 0)
		end
		if hoVisible then posePerson(ho.npc, hoCF, t, pose) end
		-- WAVE2 personality: each job's owner talks like themselves;
		-- lines still track the same % bands, bubble only on change.
		local pers = HOMEOWNER_LINES[ho.jobId] or HOMEOWNER_LINES._quick
		local lineIdx = pct >= 90 and 4 or pct >= 65 and 3 or pct >= 30 and 2
			or (hoNear and (ho.pos - hoNear).Magnitude < 16) and 1 or 0
		-- reaction timing polish: hold each new line a beat before the
		-- bubble swaps, so crossing a band mid-spray doesn't flicker.
		if ho.lineIdx ~= lineIdx then ho.lineIdx, ho.lineAt = lineIdx, t + 0.8 end
		if t >= (ho.lineAt or 0) then npcSay(ho.npc, lineIdx > 0 and pers[lineIdx] or "") end
		-- milestone toasts to the site owner (once each per instance)
		local owner = ho.instance and ho.instance.owner
		if owner and toast then
			ho.milestone = ho.milestone or 0
			local lines = { [50] = "Homeowner: Halfway there - it is already looking like a new place!",
				[75] = "Homeowner: Wow. The neighbors are going to be jealous.",
				[90] = "Homeowner: Nearly perfect! Finish strong and the bonus is yours." }
			for _, mark in ipairs({ 50, 75, 90 }) do
				if pct >= mark and ho.milestone < mark then
					ho.milestone = mark
					toast(owner, lines[mark])
				end
			end
		end
	end
	if hubNear then
	props.mug.CFrame = CFrame.new(4, 4.6, -36) -- parked on the shop counter
	-- WAVE2 hub pair conversations: kids trade lines on a slow cycle,
	-- porch sitter comments when a player is near. Cached bubble text,
	-- only changes on cycle turn (no per-frame string churn).
	local convoStep = math.floor(t / 4.5) % 4
	local kidLines = { { "Bet I can hit the fountain!", "" }, { "", "You said that yesterday." },
		{ "Today's the day. Watch.", "" }, { "", "Throw it already!" } }
	if nearestPlayerPos(Vector3.new(-9, 0, 44), 42) then
		npcSay(kidA, kidLines[convoStep + 1][1])
		npcSay(kidB, kidLines[convoStep + 1][2])
	else
		npcSay(kidA, ""); npcSay(kidB, "")
	end
	if nearestPlayerPos(Vector3.new(-16, 0, 66), 24) then
		local porchLines = { "That wand stripe? Pure satisfaction.",
			"Crew Chief rank takes forty jobs. Forty!",
			"Foam first on oil, youngster. Always foam first." }
		npcSay(porchSitter, porchLines[math.floor(t / 6) % 3 + 1])
	else
		npcSay(porchSitter, "")
	end

	-- Porch sitter rocking by the hub plaza bench.
	local rock = math.sin(t * 1.5) * 0.07
	local chairCF = CFrame.new(-16, 1.3, 66) * CFrame.Angles(0, math.pi, 0) * CFrame.Angles(rock, 0, 0)
	props.chairSeat.CFrame = chairCF * CFrame.new(0, 1.7, 0)
	props.chairBack.CFrame = chairCF * CFrame.new(0, 3.1, 1.05) * CFrame.Angles(math.rad(10), 0, 0)
	props.chairLegL.CFrame = chairCF * CFrame.new(-1.0, 0.85, 0)
	props.chairLegR.CFrame = chairCF * CFrame.new(1.0, 0.85, 0)
	posePerson(porchSitter, chairCF * CFrame.new(0, -0.35, 0.15), t, { seated = true, headTilt = 0.12 }) -- pelvis on the seat (was floating ~0.9 studs above it)
	props.cane.CFrame = chairCF * CFrame.new(1.7, 1.8, -0.6) * CFrame.Angles(math.rad(14), 0, math.rad(-10))

	-- Kids tossing a ball on the hub plaza grass.
	local aPos, bPos = Vector3.new(-14, 0, 28), Vector3.new(-9.5, 0, 28) -- left lawn off the promenade (kidB was standing on the path)
	-- warped toss clock: period breathes 2.2-2.7s instead of a
	-- perfect 2.4s loop; arm raises key off the same toss value
	local tossClock = t / 2.4 + 0.09 * math.sin(t * 0.31)
	local toss = tossClock % 1
	local fromA = math.floor(tossClock) % 2 == 0
	local p0, p1 = fromA and aPos or bPos, fromA and bPos or aPos
	local ballPos = p0:Lerp(p1, toss) + Vector3.new(0, 3.4 + math.sin(toss * math.pi) * 4.2, 0)
	props.ball.CFrame = CFrame.new(ballPos)
	-- thrower follows through; receiver reaches up as ball arrives
	posePerson(kidA, CFrame.lookAt(aPos, bPos), t,
		{ armRaiseR = fromA and (-2.6 + toss * 1.8) or -(1.7 + toss * 0.9), headTilt = -0.25 })
	posePerson(kidB, CFrame.lookAt(bPos, aPos), t,
		{ armRaiseR = (not fromA) and (-2.6 + toss * 1.8) or -(1.7 + toss * 0.9), headTilt = -0.25 })

	-- Sidewalk / street walkers.
	for _, w in ipairs(walkers) do
		local pathLen = (w.to - w.from).Magnitude
		-- Stride/turn fix (Animation slice): ease speed near path
		-- ends and arc the heading through the turn instead of an
		-- instant 180 flip at full speed; phase advances from
		-- distance travelled with stride length matched to swing
		-- amplitude so feet plant instead of skating.
		local endDist = math.min(w.dist, pathLen - w.dist)
		local ease = math.clamp(endDist / 9, 0.18, 1)
		ease = ease * ease * (3 - 2 * ease)
		local stepDist = w.speed * (0.25 + 0.75 * ease) * dt
			* select(2, CONFIG.npcPhase())
		w.dist += stepDist * w.dir
		if w.dist > pathLen then w.dist, w.dir = pathLen, -1 end
		if w.dist < 0 then w.dist, w.dir = 0, 1 end
		local pos = w.from:Lerp(w.to, w.dist / pathLen)
		local pathDir = (w.to - w.from).Unit
		-- heading blends toward travel dir; near ends it pre-turns
		local wantYaw = math.atan2(-pathDir.X * w.dir, -pathDir.Z * w.dir)
		if w.yaw == nil then w.yaw = wantYaw end
		local dyaw = (wantYaw - w.yaw + math.pi) % (2 * math.pi) - math.pi
		w.yaw += dyaw * (1 - math.exp(-dt / 0.45))
		local cf = CFrame.new(pos) * CFrame.Angles(0, w.yaw, 0)
		-- stride: leg length ~2.5 studs, swing 0.55 rad walk /
		-- 0.85 jog -> step length 2*L*sin(swing); phase = dist /
		-- stepLength * pi (half cycle per step). Bike pedal gear.
		local strideK = w.bike and 1.5
			or math.pi / (2 * 2.5 * math.sin(w.jogging and 0.85 or 0.55))
		w.phase = (w.phase or 0) + stepDist * strideK
		local phase = w.phase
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
			dp.eyeL.CFrame = dogCF * CFrame.new(-0.30, 2.32 + trot, -1.78)
			dp.eyeR.CFrame = dogCF * CFrame.new(0.30, 2.32 + trot, -1.78)
			dp.tongue.CFrame = dogCF * CFrame.new(0, 1.72 + trot, -2.25) * CFrame.Angles(0.35, 0, 0)
			dp.collar.CFrame = dogCF * CFrame.new(0, 2.0 + trot, -0.95) * CFrame.Angles(0, math.pi / 2, 0)
			dp.tail.CFrame = dogCF * CFrame.new(0, 2.15 + trot, 1.25)
				* CFrame.Angles(math.rad(48), math.sin(t * 11) * 0.55, 0) * CFrame.new(0, 0.55, 0)
				* CFrame.Angles(0, 0, math.pi / 2)
			for _, leg in ipairs({ "FL", "FR", "BL", "BR" }) do
				local lx = (leg == "FL" or leg == "BL") and -0.36 or 0.36
				local lz = (leg == "FL" or leg == "FR") and -0.78 or 0.78
				local diag = (leg == "FL" or leg == "BR") and 1 or -1
				dp["leg" .. leg].CFrame = dogCF * CFrame.new(lx, 1.15, lz)
					* CFrame.Angles(math.sin(phase * 2) * 0.6 * diag, 0, 0) * CFrame.new(0, -0.55, 0)
					* CFrame.Angles(0, 0, math.pi / 2)
			end
			-- leash stretched hand -> collar
			if dogWalker.handRCF then
				local handPos = dogWalker.handRCF.Position
				local collarPos = dp.collar.CFrame.Position
				local mid = (handPos + collarPos) / 2
				local len = (handPos - collarPos).Magnitude
				dog.parts.leash.Size = Vector3.new(len, 0.09, 0.09)
				dog.parts.leash.CFrame = CFrame.lookAt(mid, collarPos) * CFrame.Angles(0, math.pi / 2, 0)
			end
		end
	end
	end -- hubNear (kids/porch/ball/walkers)
end)


---------------------------------------------------------------- CREW VISIBLE WORK (PW proof round 3)
-- Top ranked gap (PW-PROOF-CHECKLIST #2): hired workers were a
-- client-only model that followed + bobbed while the hire toast
-- said "watch them work" -- there was no work to watch. Now the
-- crew is server-built (everyone on the site sees them), stands
-- at real remaining dirt, faces it, sweeps a wand with a visible
-- stream + splash, walks between zones as dirt clears, and the
-- spray does REAL cleaning: same falloff/effectiveness math as
-- the player's SprayAim, scaled by skill + role (+25% best role,
-- mirroring the net-pay bonus), erased on the owner's mask via
-- DirtStroke with pressureMult = that same power factor so the
-- mask and the authoritative cells agree. Net coins/min are
-- unchanged; the minute toast now also reports cells cleaned.
-- Roles differ: Lead fans the dirtiest zone, Nozzle Pro jets
-- oil/rust, Finisher closes zones nearest done, Foam Hand
-- alternates foam-coat / rinse strokes. Ground crew: high dirt
-- (roof/scaffold) is strongly deprioritised, not forbidden.
-- Perf: max 3 per player (the defs), pose at 20Hz, target search
-- only on retarget (cluster dead / 5s / role change), stand
-- point kept while the cluster stays local, all parts
-- query=false + non-colliding (npcPart), props reused.
-- NOTE for the client crew: the old client-side CrewHelper
-- follower should be retired now that the server crew exists,
-- or hired workers will appear twice (server worker at the dirt
-- + client follower at the player).
do
	local CW = {} -- single local: main chunk is at the 200-register cap
	CW.crew = {} -- [player] = { [workerId] = entry }
	CW.LOOKS = {
		w1 = { character = "Char_Worker", skin = SKIN[3], shirt = Color3.fromRGB(0, 168, 168),
			stripe = C.white, pants = Color3.fromRGB(38, 52, 72), hairColor = Color3.fromRGB(40, 28, 20),
			hairStyle = "cap", hatColor = Color3.fromRGB(255, 122, 26), vest = Color3.fromRGB(212, 172, 84),
			build = 1.12, gloves = Color3.fromRGB(255, 122, 26), shoes = Color3.fromRGB(40, 42, 50) },
		w2 = { character = "Char_Worker", skin = SKIN[5], shirt = Color3.fromRGB(250, 190, 60),
			stripe = C.white, pants = Color3.fromRGB(52, 84, 140), hairColor = C.black,
			hairStyle = "bun", vest = Color3.fromRGB(0, 168, 168), build = 0.96,
			gloves = Color3.fromRGB(20, 168, 168), shoes = Color3.fromRGB(245, 246, 248) },
		w3 = { character = "Char_Worker", skin = SKIN[2], shirt = Color3.fromRGB(20, 60, 110),
			stripe = Color3.fromRGB(255, 122, 26), pants = Color3.fromRGB(34, 36, 44),
			hairColor = Color3.fromRGB(70, 48, 30), hairStyle = "cap",
			hatColor = Color3.fromRGB(220, 60, 50), vest = Color3.fromRGB(255, 122, 26),
			build = 1.04, gloves = Color3.fromRGB(220, 60, 50), shoes = Color3.fromRGB(40, 42, 50) },
	}
	CW.ROLE_SPEC = {
		["Lead Washer"] = { nozzle = "fan", radius = 1.7, power = 1.15,
			stream = Color3.fromRGB(140, 225, 255) },
		["Nozzle Pro"] = { nozzle = "jet", radius = 0.9, power = 1.1,
			stream = Color3.fromRGB(170, 235, 255) },
		["Finisher"] = { nozzle = "turbo", radius = 1.15, power = 1.05,
			stream = Color3.fromRGB(120, 215, 255) },
		["Foam Hand"] = { nozzle = "fan", radius = 1.9, power = 0.9,
			stream = Color3.fromRGB(245, 250, 255) },
	}
	CW.NORMALS = {
		south = Vector3.new(0, 0, 1), north = Vector3.new(0, 0, -1),
		east = Vector3.new(1, 0, 0), west = Vector3.new(-1, 0, 0),
	}
	CW.rayParams = RaycastParams.new()
	CW.rayParams.FilterType = Enum.RaycastFilterType.Exclude
	CW.rayParams.FilterDescendantsInstances = {}

	function CW.shortName(def) return string.match(def.name, "^%S+") or def.name end
	function CW.specOf(entry) return CW.ROLE_SPEC[entry.role] or CW.ROLE_SPEC["Lead Washer"] end
	function CW.powerOf(entry)
		-- 0.38 tuned headless: at 0.55 a full 3-crew cleaned
		-- ~44 cells/min on a QUICK (full player pace) and would
		-- halve BIG jobs; 0.38 lands the full crew near ~70% of
		-- a player's rate -- real help, the job is still yours.
		return (entry.def.skill / 100) * 0.38 * CW.specOf(entry).power
			* (entry.role == entry.def.best and 1.25 or 1)
	end

	function CW.destroyEntry(player, id)
		local entry = CW.crew[player] and CW.crew[player][id]
		if not entry then return end
		CW.crew[player][id] = nil
		for i = #npcs, 1, -1 do
			if npcs[i] == entry.person then table.remove(npcs, i) end
		end
		for _, m in ipairs({ entry.person.model, entry.props }) do
			if m then
				local n = 0
				for _, dsc in ipairs(m:GetDescendants()) do
					if dsc:IsA("BasePart") then n += 1 end
				end
				partCount = math.max(0, partCount - n)
				m:Destroy()
			end
		end
	end

	function CW.setTag(entry)
		if entry.tag then
			entry.tag.Text = CW.shortName(entry.def) .. " - " .. entry.role
		end
	end

	function CW.makeEntry(player, def, role, job, slotIdx)
		local prevWorld = world
		world = worldRoot -- never parent crew into a site folder mid-build
		local person = makePerson("Crew_" .. tostring(player.UserId) .. "_" .. def.id,
			CW.LOOKS[def.id] or CW.LOOKS.w1)
		world = prevWorld
		local m = model(worldRoot, "CrewProps_" .. tostring(player.UserId) .. "_" .. def.id)
		local parts = {}
		parts.wand = npcPart(m, Vector3.new(0.22, 2.6, 0.22),
			Color3.fromRGB(255, 122, 26), Enum.Material.Metal, Enum.PartType.Cylinder)
		parts.wandTip = npcPart(m, Vector3.new(0.44, 0.55, 0.44),
			C.black, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		parts.stream = npcPart(m, Vector3.new(1, 0.30, 0.30),
			Color3.fromRGB(140, 225, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
		parts.stream.Transparency = 1
		parts.splash = npcPart(m, Vector3.new(2.3, 2.3, 0.55),
			Color3.fromRGB(220, 248, 255), Enum.Material.Neon, Enum.PartType.Ball)
		parts.splash.Transparency = 1
		parts.tank = npcPart(m, Vector3.new(1.35, 2.1, 0.8),
			Color3.fromRGB(0, 150, 160), Enum.Material.Metal, Enum.PartType.Ball)
		parts.tankCap = npcPart(m, Vector3.new(0.6, 0.45, 0.6),
			Color3.fromRGB(255, 122, 26), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		parts.hose = npcPart(m, Vector3.new(1, 0.16, 0.16),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber, Enum.PartType.Cylinder)
		local entry = {
			def = def, role = role, person = person, props = m, parts = parts,
			job = job, target = nil, stand = nil, waypoint = nil,
			pos = Vector3.new(job.entryPos.X + (slotIdx - 2) * 4.5, 0.05, job.entryPos.Z + 3),
			facePos = job.lookPos, walkPhase = 0, sprayT = 0, tickCount = 0,
			retargetAt = 0, lastStateAt = 0, announced = false, phase = slotIdx * 2.1,
		}
		-- name/role tag (visible identity, not a sign/board)
		local head = person.parts and person.parts.head
		if head then
			local gui = Instance.new("BillboardGui")
			gui.Name = "CrewTag"
			gui.Size = UDim2.fromOffset(190, 30) -- dialogue-overlap: single-line crew tag
			gui.StudsOffset = Vector3.new(0, 2.35, 0)
			gui.AlwaysOnTop = false
			gui.MaxDistance = 26 -- near-only: no crew labels across the site
			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.BackgroundColor3 = Color3.fromRGB(20, 60, 110)
			lbl.BackgroundTransparency = 0.15
			lbl.BorderSizePixel = 0
			lbl.TextColor3 = C.white
			lbl.Font = Enum.Font.GothamBlack
			lbl.TextSize = 16
			lbl.TextStrokeTransparency = 0.4
			lbl.Parent = gui
			gui.Parent = head
			entry.tag = lbl
			CW.setTag(entry)
		end
		return entry
	end

	-- Ground height at a stand candidate. Returns y, ok. A hit
	-- well above ground (fence/hedge/prop top) rejects the
	-- candidate; no hit at all (headless stub) accepts y=0.
	function CW.groundY(x, z)
		local ok, result = pcall(function()
			return Workspace:Raycast(Vector3.new(x, 36, z), Vector3.new(0, -72, 0), CW.rayParams)
		end)
		if ok and result then
			local y = result.Position.Y
			if y >= -2 and y <= 4 then return y + 0.05, true end
			return 0, false
		end
		return 0.05, true
	end

	function CW.losClear(stand, cellPos)
		local eye = stand + Vector3.new(0, 4.2, 0)
		local delta = cellPos - eye
		if delta.Magnitude < 3 then return true end
		local ok, result = pcall(function()
			return Workspace:Raycast(eye, delta, CW.rayParams)
		end)
		if ok and result and result.Distance < delta.Magnitude - 2.5 then
			return false -- solid part well before the dirt (wall/fence)
		end
		return true
	end

	function CW.standFor(job, cell)
		local n = CW.NORMALS[cell.facing]
		if not n then -- "up" surface: stand entry-side of the cell
			local dir = Vector3.new(job.entryPos.X - cell.pos.X, 0,
				job.entryPos.Z - cell.pos.Z)
			n = dir.Magnitude > 1 and dir.Unit or Vector3.new(0, 0, 1)
		end
		local side = Vector3.new(-n.Z, 0, n.X)
		-- PW-SERVER: no fallback stand. The old code returned the
		-- first candidate even when every candidate failed ground/
		-- LOS, planting the worker inside a wall/fence spraying
		-- through it. nil = unreachable cell; caller blocks it and
		-- retargets (wider candidate fan first, so nil is rare).
		for _, cand in ipairs({ { 6.5, 0 }, { 5, 2.5 }, { 5, -2.5 },
			{ 8, 0 }, { 4, 0 }, { 6.5, 4 }, { 6.5, -4 },
			{ 9.5, 3 }, { 9.5, -3 }, { 5, 6 }, { 5, -6 }, { 11, 0 } }) do
			local x = cell.pos.X + n.X * cand[1] + side.X * cand[2]
			local z = cell.pos.Z + n.Z * cand[1] + side.Z * cand[2]
			local y, okGround = CW.groundY(x, z)
			local p = Vector3.new(x, y, z)
			if okGround and CW.losClear(p, cell.pos) then return p end
		end
		return nil
	end

	function CW.pickTarget(player, d, entry)
		local job = d.job
		if not job or not job.dirt then return nil end
		local zonePcts = {}
		for zone in pairs(job.zoneTotal) do zonePcts[zone] = zonePct(job, zone) end
		local others = {}
		for _, e in pairs(CW.crew[player] or {}) do
			if e ~= entry and e.target then table.insert(others, e.target.pos) end
		end
		local root = player.Character
			and player.Character:FindFirstChild("HumanoidRootPart")
		local rootPos = root and root.Position or nil
		local best, bestScore = nil, math.huge
		local nowC = os.clock()
		for _, cell in ipairs(job.dirt) do
			if cell.hp > 0 and not (entry.blocked and (entry.blocked[cell] or 0) > nowC) then
				local zp = zonePcts[cell.zone] or 0
				local score
				if entry.role == "Finisher" then
					score = zp >= CONFIG.ZoneDonePct and 400 or (CONFIG.ZoneDonePct - zp) * 2.2
				elseif entry.role == "Nozzle Pro" then
					score = ((cell.dtype == "oil" or cell.dtype == "rust") and 0 or 60)
						+ zp * 0.35
				else -- Lead / Foam: dirtiest zone first
					score = zp * 0.9
				end
				local dx, dz = cell.pos.X - entry.pos.X, cell.pos.Z - entry.pos.Z
				score += math.sqrt(dx * dx + dz * dz) * 0.55 -- prefer local work
				if cell.pos.Y > 10 then score += (cell.pos.Y - 10) * 6 end
				if cell.pos.Y > 16 then score += 120 end -- roof dirt is the player's
				for _, op in ipairs(others) do
					local ox, oz = cell.pos.X - op.X, cell.pos.Z - op.Z
					if ox * ox + oz * oz < 144 then score += 45 end -- spread out
				end
				if rootPos then
					local px, pz = cell.pos.X - rootPos.X, cell.pos.Z - rootPos.Z
					if px * px + pz * pz < 49 then score += 18 end -- not under the player
				end
				if score < bestScore then best, bestScore = cell, score end
			end
		end
		return best
	end

	-- One real cleaning tick at the aim point. Mirrors SprayAim:
	-- falloff, per-type effectiveness, foam 2x, zone/dirt counts,
	-- bonus announce, progress-save buckets, auto-finish. The
	-- mask stroke carries pressureMult = power so client erase
	-- matches server damage. No XP (crew work; net coins already
	-- pay) and no tank drain (their own backpack tank).
	function CW.sprayTick(player, d, entry, aim, now)
		local job = d.job
		if not job or job.finished or job.tornDown then return end
		-- PW-SERVER: crew spray obeys the same physics as the
		-- player's (range + line of sight from where they stand);
		-- a stale stand must never clean through a wall.
		if (aim - entry.pos).Magnitude > 30 or not CW.losClear(entry.pos, aim) then return end
		local spec = CW.specOf(entry)
		local power = CW.powerOf(entry)
		entry.tickCount += 1
		local foamTick = entry.role == "Foam Hand" and entry.tickCount % 2 == 0
		local nozzle = NOZZLES[spec.nozzle]
		local radius = spec.radius
		local candidates = job.dirt
		if job.dirtGrid then
			candidates = {}
			for bx = math.floor((aim.X - radius) / 6), math.floor((aim.X + radius) / 6) do
				for by = math.floor((aim.Y - radius) / 6), math.floor((aim.Y + radius) / 6) do
					for bz = math.floor((aim.Z - radius) / 6), math.floor((aim.Z + radius) / 6) do
						local bucket = job.dirtGrid[bx .. ":" .. by .. ":" .. bz]
						if bucket then
							for _, c in ipairs(bucket) do table.insert(candidates, c) end
						end
					end
				end
			end
		end
		local killed, zoneDone = 0, nil
		local touchedZones = {} -- zone -> pct before this tick (zone toast)
		for _, patch in ipairs(candidates) do
			if patch.hp > 0 then
				local delta = patch.pos - aim
				local dist2 = delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
				if dist2 <= radius * radius then
					if foamTick then
						patch.foamUntil = now + CONFIG.FoamDuration
					else
						local eff = nozzle.eff[patch.dtype] or 1
						local falloff = math.clamp(
							1.22 - (math.sqrt(dist2) / radius) ^ 1.35, 0.16, 1) -- crew4: mirror player falloff
						local dmg = CONFIG.SprayTickDamage * nozzle.dmg * eff
							* falloff * power
						if patch.foamUntil > now then dmg *= CONFIG.FoamDamageMult end
						patch.hp -= dmg
						if patch.hp <= 0 then
							patch.hp = 0
							if touchedZones[patch.zone] == nil then
								touchedZones[patch.zone] = zonePct(job, patch.zone)
							end
							job.dirtLeft -= 1
							job.zoneLeft[patch.zone] =
								(job.zoneLeft[patch.zone] or 1) - 1
							if job.zoneLeft[patch.zone] <= 0 then
								zoneDone = patch.zone
							end
							killed += 1
							job.coopContrib[player] =
								(job.coopContrib[player] or 0) + 1
						end
					end
				end
			end
		end
		local strokeNozzle = foamTick and "foam" or spec.nozzle
		if not CONFIG.coopRecordStroke(job, aim, strokeNozzle, radius, power) then
			for _, m in ipairs(CONFIG.coopMemberList(job)) do
				R.DirtStroke:FireClient(m, aim, strokeNozzle, radius, power)
			end
		end
		if killed > 0 then
			d._crewCells = (d._crewCells or 0) + killed
			-- same labelled zone moment as the player's own spray
			-- (checked off at ZoneDonePct, fully clean at 100%)
			CONFIG.announceZoneCrossings(job, touchedZones, CW.shortName(entry.def))
			if not job.bonusAnnounced and jobPct(job) >= job.bonusAtPct then
				job.bonusAnnounced = true
				for _, m in ipairs(CONFIG.coopMemberList(job)) do
					toast(m, CONFIG.bonusTextFor(job))
					sendState(m)
				end
			end
			local bucket = math.floor(jobPct(job) / 5)
			if bucket > (d.saveBucket or 0) or zoneDone then
				d.saveBucket = math.max(d.saveBucket or 0, bucket)
				-- Pending only, never saveData here: this runs in
				-- the crew Heartbeat, and UpdateAsync yields -- a
				-- yielded heartbeat re-enters next frame and crew
				-- entries double-update. The refill loop flushes
				-- pending progress within 0.25s of the throttle.
				local ownerData = playerData[job.owner]
				if ownerData then ownerData.progressSavePending = true end
			end
			if job.dirtLeft <= 0 then
				-- Spawned for the same reason: finishJob saves
				-- (yields) per member and must not yield the
				-- crew Heartbeat mid-loop.
				task.spawn(finishJob, player, true) -- crew can land the 100% finish
				return
			end
			-- Per-owner 1s throttle, not per worker: three crew
			-- killing in the same second used to sendState the
			-- owner (and partner) three identical full payloads.
			if now - (d._crewStateAt or -99) >= 1 then
				d._crewStateAt = now
				entry.lastStateAt = now
				for _, m in ipairs(CONFIG.coopMemberList(job)) do sendState(m) end
			end
		end
	end

	function CW.aimPoint(entry, now)
		local cell = entry.target
		-- same shaped wave the pose uses (entry.phase is the seed;
		-- rate varies a touch per worker so three crew never sync)
		local sweep, lift = CONFIG.sweepWave(now, entry.phase,
			1.55 + 0.12 * (entry.phase % 3))
		if cell.facing == "up" then
			return cell.pos + Vector3.new(sweep * 1.15, 0, lift * 1.15)
		end
		local n = CW.NORMALS[cell.facing] or Vector3.new(0, 0, 1)
		local side = Vector3.new(-n.Z, 0, n.X)
		return cell.pos + side * (sweep * 1.15) + Vector3.new(0, lift * 0.75, 0)
	end

	function CW.updateEntry(player, d, entry, step, now)
		local job = d.job
		-- Crew landed the 100% finish earlier in this same
		-- heartbeat loop: d.job is nil (or finished) for the
		-- remaining entries, and the retarget else-branch below
		-- indexed job.entryPos -- erroring the heartbeat and
		-- skipping every other player's crew that tick.
		if not job or job.finished or job.tornDown then return end
		-- retarget: no target, cluster cleaned, timer, role change
		if not entry.target or entry.target.hp <= 0 or now >= entry.retargetAt then
			local old = entry.target
			local cell = CW.pickTarget(player, d, entry)
			entry.target = cell
			entry.retargetAt = now + 5
			if cell then
				-- keep the stand point while work stays local:
				-- planted sweeping reads as work, shuffling doesn't
				local keepStand = entry.stand and old
					and (cell.pos - old.pos).Magnitude < 7
					and cell.facing == old.facing
					and CW.losClear(entry.stand, cell.pos)
				if not keepStand then
					entry.stand = CW.standFor(job, cell)
					if not entry.stand then
						-- unreachable dirt (no ground/LOS stand): block
						-- this cell briefly and pick other work instead
						-- of standing in a wall spraying through it
						entry.blocked = entry.blocked or {}
						entry.blocked[cell] = now + 20
						entry.target = nil
						-- Backoff, not next heartbeat: each retry is a
						-- full dirt scan + stand raycasts, and a site
						-- whose remaining dirt is all unreachable
						-- (roof-only tail) otherwise re-scans at
						-- 20Hz per worker blocking one cell a tick.
						entry.retargetAt = now + 0.4
						entry.stand = entry.pos
						entry.waypoint = nil
						entry.parts.stream.Transparency = 1
						entry.parts.splash.Transparency = 1
						return
					end
					-- long relocations route via the arrival pad
					-- instead of straight-lining through the house
					local dist = entry.stand
						and (entry.stand - entry.pos).Magnitude or 0
					entry.waypoint = dist > 38
						and Vector3.new(job.entryPos.X, 0.05, job.entryPos.Z) or nil
				end
				if not entry.announced then
					entry.announced = true
					toast(player, string.format("%s (%s) is on the %s zone -- %s.",
						CW.shortName(entry.def), entry.role, cell.zone,
						CONFIG.WORKER_ROLE_DESC[entry.role] or "spraying dirt"))
				end
			else
				entry.stand = Vector3.new(job.entryPos.X, 0.05, job.entryPos.Z + 4)
				entry.waypoint = nil
			end
		end

		local goal = entry.waypoint or entry.stand or entry.pos
		local toGoal = Vector3.new(goal.X - entry.pos.X, 0, goal.Z - entry.pos.Z)
		local dist = toGoal.Magnitude
		local moving = dist > 0.9
		if moving then
			local speed = math.min(9, entry.def.speed / 9)
			local move = math.min(dist, speed * step)
			entry.pos = entry.pos + toGoal.Unit * move
			entry.pos = Vector3.new(entry.pos.X,
				entry.pos.Y + (goal.Y - entry.pos.Y) * math.min(1, step * 4),
				entry.pos.Z)
			entry.facePos = entry.pos + toGoal.Unit * 6
			entry.walkPhase += step * speed * 1.2 -- stride-matched (was 1.35, feet skated)
			if entry.waypoint and dist < 2.5 then entry.waypoint = nil end
		elseif entry.target then
			entry.facePos = entry.target.pos
		end

		local spraying = not moving and entry.target ~= nil
			and entry.target.hp > 0
		local aim = spraying and CW.aimPoint(entry, now) or nil
		if spraying then
			entry.sprayT += step
			if entry.sprayT >= 0.2 then
				entry.sprayT = 0
				CW.sprayTick(player, d, entry, aim, now)
				if not playerData[player] or playerData[player].job ~= job then
					return -- crew landed the finish; entry is being torn down
				end
			end
		else
			entry.sprayT = 0
		end

		-- pose + props (skipped when the owner is far across a BIG
		-- site: cleaning continues, nobody can see the pose)
		local root = player.Character
			and player.Character:FindFirstChild("HumanoidRootPart")
		if root and (root.Position - entry.pos).Magnitude > 185 then return end
		local rootCF = CFrame.lookAt(entry.pos,
			Vector3.new(entry.facePos.X, entry.pos.Y, entry.facePos.Z))
		if spraying then
			posePerson(entry.person, rootCF, now, {
				work = true, lean = 0.09,
				sweep = CONFIG.sweepWave(now, entry.phase,
					1.55 + 0.12 * (entry.phase % 3)),
			})
		elseif moving then
			posePerson(entry.person, rootCF, now, {
				walkPhase = entry.walkPhase, swing = 0.55, armSwing = 0.5,
				lean = 0.04,
			})
		elseif entry.target then
			posePerson(entry.person, rootCF, now, { armRaiseR = -0.7, armRaiseL = -0.4 })
		else
			posePerson(entry.person, rootCF, now, { celebrate = true })
		end
		local parts = entry.parts
		local hand = entry.person.handRCF and entry.person.handRCF.Position
			or (entry.pos + Vector3.new(1.3, 3.4, 0))
		local tipGoal = aim or (hand + rootCF.LookVector * 2.2
			+ Vector3.new(0, -0.9, 0))
		local tip = hand + (tipGoal - hand).Unit * 2.3
		parts.wand.CFrame = CFrame.lookAt((hand + tip) / 2, tip)
			* CFrame.Angles(math.pi / 2, 0, 0)
		parts.wandTip.CFrame = CFrame.lookAt(tip, tipGoal)
			* CFrame.Angles(math.pi / 2, 0, 0)
		parts.tank.CFrame = rootCF * CFrame.new(0, 3.55, 0.88)
		parts.tankCap.CFrame = rootCF * CFrame.new(0, 4.8, 0.88)
		local tankTop = (rootCF * CFrame.new(0.4, 4.4, 0.8)).Position
		parts.hose.Size = Vector3.new((hand - tankTop).Magnitude, 0.16, 0.16)
		parts.hose.CFrame = CFrame.lookAt((hand + tankTop) / 2, hand) * CFrame.Angles(0, math.pi / 2, 0)
		if spraying and aim then
			parts.stream.Color = CW.specOf(entry).stream
			parts.stream.Transparency = 0.42
			parts.stream.Size = Vector3.new((aim - tip).Magnitude, 0.30, 0.30)
			parts.stream.CFrame = CFrame.lookAt((tip + aim) / 2, aim) * CFrame.Angles(0, math.pi / 2, 0)
			parts.splash.Transparency = 0.5
			local pulse = 2.1 + math.sin(now * 11 + entry.phase) * 0.35
			parts.splash.Size = Vector3.new(pulse, pulse, 0.55)
			parts.splash.CFrame = CFrame.lookAt(aim, tip)
		else
			parts.stream.Transparency = 1
			parts.splash.Transparency = 1
		end
	end

	CW.acc = 0
	RunService.Heartbeat:Connect(function(dt)
		dt = math.min(dt or 0.016, 0.1)
		CW.acc += dt
		if CW.acc < 0.05 then return end -- 20Hz crew update
		local step = CW.acc
		CW.acc = 0
		local now = os.clock()
		for player, d in pairs(playerData) do
			local want = {}
			if d.job and not d.job.finished and not d.job.tornDown then
				for _, def in ipairs(CONFIG.WORKERS) do
					local w = d.workers and d.workers[def.id]
					if w and w.hired then
						want[def.id] = { def = def, role = w.role or def.best }
					end
				end
			end
			CW.crew[player] = CW.crew[player] or {}
			for id, entry in pairs(CW.crew[player]) do
				if not want[id] or entry.job ~= d.job then
					CW.destroyEntry(player, id)
				end
			end
			local slotIdx = 0
			for _, def in ipairs(CONFIG.WORKERS) do
				local w = want[def.id]
				if w then
					slotIdx += 1
					local entry = CW.crew[player][def.id]
					if not entry then
						CW.crew[player][def.id] =
							CW.makeEntry(player, def, w.role, d.job, slotIdx)
					elseif entry.role ~= w.role then
						entry.role = w.role
						entry.target = nil
						entry.retargetAt = 0
						CW.setTag(entry)
					end
				end
			end
			for _, entry in pairs(CW.crew[player]) do
				CW.updateEntry(player, d, entry, step, now)
			end
		end
		for player in pairs(CW.crew) do
			if not playerData[player] then
				for id in pairs(CW.crew[player]) do CW.destroyEntry(player, id) end
				CW.crew[player] = nil
			end
		end
	end)
end

---------------------------------------------------------------- DETAIL WAVE (2027-01-01 crew audit)
-- Modeled hose-reel + surface-cleaner cart on the open west apron
-- (-42,38), mirroring the wash bay east: wound hose drum with crank
-- and pressure gauge, docked wand, surface-cleaner disc with skirt
-- and bristles, translucent detergent tank with liquid level, casters.
-- One readable hero prop, no sign/board (SHOP tab owns gear info),
-- collide on the cart base only, everything else query=false decor.
do
	local m = model(worldRoot, "HoseReelCart")
	local cx, cz = -104, 72
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	-- textured pad + painted ring so the cart sits in a place, not on grass
	CONFIG.applyMuseTexture(box(m, cx, 0.16, cz, 13, 0.32, 10, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "ReelPad", collide = true, tex = "concrete", texFaces = "Top" }),
		"PW_DirtyDrivewayPanel", "Top", 12, 12) -- MODELS round2 P1 live hub pad
	P(m, Vector3.new(0.14, 8.6, 8.6), CFrame.new(cx, 0.36, cz) * CFrame.Angles(0, 0, math.rad(90)),
		teal, Enum.Material.SmoothPlastic, { name = "ReelPadRing", shape = Enum.PartType.Cylinder, query = false, transp = 0.35 })
	-- MODELS round2 P0: adopted PW_WasherCartUnit replaces part cart
	if not CONFIG.tryQueueHero({ "PW_WasherCartUnit" }, m, cx, 0.32, cz, 7, math.rad(18)) then
	-- cart frame: base, uprights, handle bar, casters
	box(m, cx, 1.15, cz, 7.6, 0.5, 4.6, navy, Enum.Material.Metal, 0,
		{ name = "ReelCartBase", collide = true, shadow = true, tex = "metal" })
	for _, sx in ipairs({ -3.2, 3.2 }) do
		box(m, cx + sx, 3.6, cz - 1.6, 0.55, 5.4, 0.55, teal, Enum.Material.Metal, 0,
			{ name = "ReelUpright", collide = true, shadow = true })
		box(m, cx + sx, 3.6, cz + 1.9, 0.55, 5.4, 0.55, teal, Enum.Material.Metal, 0,
			{ name = "ReelUpright", query = false })
		for _, sz in ipairs({ -1.7, 1.7 }) do
			P(m, Vector3.new(0.55, 1.5, 1.5), CFrame.new(cx + sx, 0.75, cz + sz) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(34, 36, 42), Enum.Material.Rubber,
				{ name = "ReelCaster", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(0.62, 0.6, 0.6), CFrame.new(cx + sx, 0.75, cz + sz) * CFrame.Angles(0, 0, math.rad(90)),
				orange, Enum.Material.Metal, { name = "ReelCasterHub", shape = Enum.PartType.Cylinder, query = false })
		end
	end
	P(m, Vector3.new(7.0, 0.42, 0.42), CFrame.new(cx, 6.5, cz + 1.9) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "ReelHandleBar", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 4 do -- grip ribs on the handle
		P(m, Vector3.new(0.5, 0.62, 0.62), CFrame.new(cx - 2 + i, 6.5, cz + 1.9) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(34, 36, 42), Enum.Material.Rubber, { name = "ReelGripRib", shape = Enum.PartType.Cylinder, query = false })
	end
	-- hose drum: flanges, wound hose rings (alternating shade = wound read), axle, crank
	for _, sx in ipairs({ -2.5, 2.5 }) do
		P(m, Vector3.new(0.45, 5.6, 5.6), CFrame.new(cx + sx, 4.1, cz - 0.4) * CFrame.Angles(0, 0, math.rad(90)),
			orange, Enum.Material.Metal, { name = "ReelFlange", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(0.5, 1.5, 1.5), CFrame.new(cx + sx, 4.1, cz - 0.4) * CFrame.Angles(0, 0, math.rad(90)),
			navy, Enum.Material.Metal, { name = "ReelHub", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 6 do
		P(m, Vector3.new(0.62, 4.9 - (i % 2) * 0.35, 4.9 - (i % 2) * 0.35),
			CFrame.new(cx - 1.95 + i * 0.65, 4.1, cz - 0.4) * CFrame.Angles(0, 0, math.rad(90)),
			i % 2 == 0 and Color3.fromRGB(30, 34, 40) or Color3.fromRGB(52, 58, 68),
			Enum.Material.Rubber, { name = "ReelHoseRing", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(1.6, 0.34, 0.34), CFrame.new(cx + 3.6, 4.1, cz - 0.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(160, 166, 174), Enum.Material.Metal, { name = "ReelCrankArm", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.3, 0.5, 0.5), CFrame.new(cx + 4.3, 3.35, cz - 0.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(34, 36, 42), Enum.Material.Rubber, { name = "ReelCrankGrip", shape = Enum.PartType.Cylinder, query = false })
	-- loose hose tail from drum to the docked wand
	for i = 0, 4 do
		local t = i / 4
		P(m, Vector3.new(0.4, 0.4, 1.7),
			CFrame.new(cx + 1.8 + t * 2.2, 5.9 - t * 2.6, cz + 1.5 + math.sin(t * math.pi) * 0.7)
				* CFrame.Angles(math.rad(52), math.rad(-24), 0),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber, { name = "ReelHoseTail", shape = Enum.PartType.Cylinder, query = false })
	end
	-- docked wand with nozzle tip + trigger guard
	P(m, Vector3.new(0.3, 4.6, 0.3), CFrame.new(cx + 4.15, 3.9, cz + 1.9) * CFrame.Angles(math.rad(14), 0, math.rad(-8)),
		orange, Enum.Material.Metal, { name = "ReelWand", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.55, 0.9, 0.55), CFrame.new(cx + 4.55, 6.25, cz + 1.35),
		Color3.fromRGB(34, 36, 42), Enum.Material.SmoothPlastic, { name = "ReelWandTip", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx + 3.85, 2.6, cz + 2.25, 0.7, 1.5, 0.5, navy, Enum.Material.SmoothPlastic, 0,
		{ name = "ReelWandGrip", query = false })
	-- pressure gauge on the left upright: bezel, face, needle, tick marks
	P(m, Vector3.new(0.4, 2.0, 2.0), CFrame.new(cx - 3.2, 6.9, cz + 0.4) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "ReelGaugeBezel", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.44, 1.65, 1.65), CFrame.new(cx - 3.2, 6.9, cz + 0.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic, { name = "ReelGaugeFace", shape = Enum.PartType.Cylinder, query = false, noJitter = true })
	box(m, cx - 3.45, 7.15, cz + 0.4, 0.1, 0.85, 0.16, Color3.fromRGB(220, 60, 50),
		Enum.Material.SmoothPlastic, 0, { name = "ReelGaugeNeedle", query = false })
	for i = 0, 4 do
		local a = math.rad(-60 + i * 30)
		box(m, cx - 3.45, 6.9 + math.cos(a) * 0.68, cz + 0.4 + math.sin(a) * 0.68,
			0.1, 0.22, 0.12, navy, Enum.Material.SmoothPlastic, 0, { name = "ReelGaugeTick", query = false })
	end
	-- detergent tank: translucent shell, liquid level, cap, label band
	box(m, cx - 1.9, 2.5, cz + 1.55, 2.2, 2.3, 1.5, Color3.fromRGB(190, 230, 245),
		Enum.Material.Glass, 0, { name = "ReelSoapTank", query = false, transp = 0.45 })
	box(m, cx - 1.9, 2.05, cz + 1.55, 1.95, 1.35, 1.25, Color3.fromRGB(64, 190, 220),
		Enum.Material.SmoothPlastic, 0, { name = "ReelSoapLiquid", query = false, transp = 0.2 })
	P(m, Vector3.new(0.8, 0.55, 0.8), CFrame.new(cx - 1.9, 3.9, cz + 1.55),
		orange, Enum.Material.SmoothPlastic, { name = "ReelSoapCap", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx - 1.9, 2.85, cz + 2.32, 1.7, 0.8, 0.08, Color3.fromRGB(248, 250, 252),
		Enum.Material.SmoothPlastic, 0, { name = "ReelSoapLabel", query = false })
	end -- cart hero / part fallback
	-- MODELS round2 P0: adopted PW_SurfaceCleanerDisc sits flat on pad
	if not CONFIG.tryQueueHero({ "PW_SurfaceCleanerDisc" }, m, cx - 4.6, 0.32, cz + 2.6, 3.5, math.rad(-20)) then
	-- surface cleaner leaning on the cart front: disc, skirt, bristles, handle
	P(m, Vector3.new(0.5, 4.4, 4.4), CFrame.new(cx - 4.6, 2.5, cz + 2.6) * CFrame.Angles(math.rad(72), 0, math.rad(90)),
		teal, Enum.Material.Metal, { name = "SurfaceCleanerDisc", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(0.65, 4.7, 4.7), CFrame.new(cx - 4.6, 2.35, cz + 2.75) * CFrame.Angles(math.rad(72), 0, math.rad(90)),
		Color3.fromRGB(34, 36, 42), Enum.Material.Rubber, { name = "SurfaceCleanerSkirt", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		box(m, cx - 4.6 + math.cos(a) * 2.05, 2.5 + math.sin(a) * 1.95, cz + 2.95,
			0.28, 0.7, 0.28, Color3.fromRGB(240, 200, 90), Enum.Material.Fabric, 0,
			{ name = "SurfaceCleanerBristle", query = false })
	end
	P(m, Vector3.new(0.32, 5.2, 0.32), CFrame.new(cx - 3.4, 4.6, cz + 2.2) * CFrame.Angles(math.rad(38), 0, math.rad(-32)),
		Color3.fromRGB(160, 166, 174), Enum.Material.Metal, { name = "SurfaceCleanerHandle", shape = Enum.PartType.Cylinder, query = false })
	end -- disc hero / part fallback
end

-- CREW-A modeled improvement: detergent IBC tote + foam-cannon skid
-- west of the shop (-27,-24), mirroring the refill tank east of it.
-- The shop approach read empty on the west side; this is one readable
-- work prop (caged tote with liquid level, valve, hose run, cannon on
-- a tripod), no sign/board, clear of the x=0 shop path and the shop
-- wall (x=-20). Collide on pad/tote only; decor query=false.
-- Hero hook: a textured Hero_FoamCannon in ServerStorage/MuseModels
-- replaces the part-built cannon; absent/blank -> part-built stays.
do
	local m = model(worldRoot, "FoamCannonSkid")
	local cx, cz = 72, -130
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	CONFIG.applyMuseTexture(box(m, cx, 0.16, cz, 11.5, 0.32, 9.5, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "FoamSkidPad", collide = true, tex = "concrete", texFaces = "Top" }),
		"PW_DirtyDrivewayPanel", "Top", 12, 12) -- MODELS round2 P1 live hub pad
	box(m, cx, 0.36, cz + 4.2, 11.5, 0.1, 0.7, teal,
		Enum.Material.SmoothPlastic, 0, { name = "FoamSkidPadStripe", query = false })
	-- pallet slats under the tote
	for i = -2, 2 do
		box(m, cx - 1.6 + i * 1.35, 0.55, cz - 1.2, 1.05, 0.45, 6.4, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "FoamSkidPallet", query = false })
	end
	-- IBC tote: translucent shell, detergent liquid level, cage frame
	box(m, cx - 1.6, 3.35, cz - 1.2, 5.6, 5.2, 5.6, Color3.fromRGB(205, 232, 242),
		Enum.Material.Glass, 0, { name = "FoamToteShell", collide = true, shadow = true, transp = 0.42 })
	box(m, cx - 1.6, 2.45, cz - 1.2, 5.15, 3.4, 5.15, Color3.fromRGB(64, 190, 220),
		Enum.Material.SmoothPlastic, 0, { name = "FoamToteLiquid", query = false, transp = 0.15 })
	for i = 0, 5 do -- foam head on the liquid
		P(m, Vector3.new(0.95, 0.95, 0.95),
			CFrame.new(cx - 3.6 + (i % 3) * 1.9, 4.35, cz - 2.9 + math.floor(i / 3) * 3.2),
			Color3.fromRGB(248, 252, 255), Enum.Material.SmoothPlastic,
			{ name = "FoamToteBubbles", shape = Enum.PartType.Ball, query = false, transp = 0.2 })
	end
	for _, sx in ipairs({ -4.55, -1.6, 1.35 }) do
		for _, sz in ipairs({ -4.15, 1.75 }) do
			box(m, cx + sx, 3.35, cz + sz, 0.32, 5.5, 0.32, C.metal,
				Enum.Material.Metal, 0, { name = "FoamToteCagePost", query = false })
		end
	end
	for _, ry in ipairs({ 1.15, 3.35, 5.55 }) do
		for _, sz in ipairs({ -4.15, 1.75 }) do
			box(m, cx - 1.6, ry, cz + sz, 6.1, 0.3, 0.3, C.metal,
				Enum.Material.Metal, 0, { name = "FoamToteCageRail", query = false })
		end
		for _, sx in ipairs({ -4.55, 1.35 }) do
			box(m, cx + sx, ry, cz - 1.2, 0.3, 0.3, 6.1, C.metal,
				Enum.Material.Metal, 0, { name = "FoamToteCageRail", query = false })
		end
	end
	P(m, Vector3.new(1.5, 0.7, 1.5), CFrame.new(cx - 1.6, 6.25, cz - 1.2),
		orange, Enum.Material.SmoothPlastic,
		{ name = "FoamToteCap", shape = Enum.PartType.Cylinder, query = false })
	-- outlet valve + wheel on the path-facing side
	P(m, Vector3.new(0.55, 1.5, 0.55), CFrame.new(cx + 1.55, 1.35, cz - 1.2)
		* CFrame.Angles(0, 0, math.rad(90)), C.metal, Enum.Material.Metal,
		{ name = "FoamToteValve", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.35, 1.35, 1.35), CFrame.new(cx + 1.55, 2.25, cz - 1.2)
		* CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(220, 60, 50),
		Enum.Material.Metal, { name = "FoamToteValveWheel", shape = Enum.PartType.Cylinder, query = false })
	-- hose run tote -> cannon (segmented sag, query-off)
	for i = 0, 4 do
		local t = i / 4
		P(m, Vector3.new(0.38, 0.38, 1.85),
			CFrame.new(cx + 2.1 + t * 2.3, 1.25 - math.sin(t * math.pi) * 0.55 + t * 1.5,
				cz - 1.0 + t * 3.1) * CFrame.Angles(math.rad(-32), math.rad(-36), 0),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber,
			{ name = "FoamSkidHose", shape = Enum.PartType.Cylinder, query = false })
	end
	-- foam cannon on tripod (hero clone if present, else part-built)
	local gunX, gunZ = cx + 4.6, cz + 2.6
	-- MODELS round2 P1: queue name PW_FoamCannonBottle lands here
	if not CONFIG.tryQueueHero({ "PW_FoamCannonBottle", "Hero_FoamCannon" },
		m, gunX, 1.15, gunZ, 3.6, math.rad(-38)) then
		local base = CFrame.new(gunX, 0, gunZ) * CFrame.Angles(0, math.rad(-38), 0)
		for i = 0, 2 do
			local a = i / 3 * math.pi * 2
			LP(m, base, math.cos(a) * 1.05, 1.15, math.sin(a) * 1.05, 0.3, 2.6, 0.3,
				navy, Enum.Material.Metal, math.sin(a) * 26, 0, -math.cos(a) * 26,
				{ name = "FoamCannonLeg", query = false })
		end
		LP(m, base, 0, 2.75, 0, 1.15, 1.15, 3.4, orange, Enum.Material.Metal, 90, 0, 0,
			{ name = "FoamCannonBarrel", shape = Enum.PartType.Cylinder, shadow = true })
		LP(m, base, 0, 2.85, -2.15, 1.45, 1.5, 1.45, navy, Enum.Material.SmoothPlastic, -90, 0, 0,
			{ name = "FoamCannonNozzle", mesh = "cone", query = false })
		LP(m, base, 0, 1.75, 0.55, 1.5, 1.9, 1.5, Color3.fromRGB(190, 230, 245),
			Enum.Material.Glass, 0, 0, 0,
			{ name = "FoamCannonBottle", shape = Enum.PartType.Cylinder, query = false, transp = 0.35 })
		LP(m, base, 0, 0.95, 0.55, 1.25, 0.85, 1.25, Color3.fromRGB(64, 190, 220),
			Enum.Material.SmoothPlastic, 0, 0, 0,
			{ name = "FoamCannonLiquid", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
		LP(m, base, 0, 3.55, 1.15, 0.35, 0.35, 1.9, C.black, Enum.Material.Rubber, 0, 0, 0,
			{ name = "FoamCannonHandle", query = false })
		for i = 0, 2 do -- foam blobs at the muzzle: it just fired
			LP(m, base, (i - 1) * 0.55, 2.7 + (i % 2) * 0.5, -3.15 - i * 0.35,
				0.8, 0.8, 0.8, Color3.fromRGB(248, 252, 255), Enum.Material.SmoothPlastic,
				0, 0, 0, { name = "FoamCannonFoam", shape = Enum.PartType.Ball, query = false, transp = 0.15 })
		end
	end
	-- small detergent drum beside the tote
	P(m, Vector3.new(2.1, 3.1, 2.1), CFrame.new(cx - 4.9, 1.9, cz + 2.9),
		teal, Enum.Material.Plastic,
		{ name = "FoamSkidDrum", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(2.25, 0.4, 2.25), CFrame.new(cx - 4.9, 2.9, cz + 2.9),
		navy, Enum.Material.Plastic,
		{ name = "FoamSkidDrumBand", shape = Enum.PartType.Cylinder, query = false })
end

-- CREW-A modeled improvement: parked wash trailer on the open SE
-- lawn (76,52), clear of spawn->shop path (x=0), wash bay (42,38),
-- hydrant (58,20) and the street. Decorative only (no drive/seats,
-- Bobby Jan 1): twin water tanks with liquid levels, pump skid with
-- gauge + pull cord, hose reels, wand rack, detergent drums, spare
-- wheel, hitch + jack, tail lights. No sign/board. Collide on pad/
-- deck/tanks only, decor query=false. Hero hook: a textured
-- Hero_WashTrailer in ServerStorage/MuseModels replaces the
-- part-built trailer; absent/blank -> part-built stays.
function CONFIG.buildWashTrailer() -- on CONFIG: main chunk at 200-local cap
	local m = model(worldRoot, "WashTrailer")
	local cx, cz = 156, -130
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 19, 0.32, 11, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, -18, { name = "TrailerPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz + 4.6, 19, 0.1, 0.7, orange,
		Enum.Material.SmoothPlastic, -18, { name = "TrailerPadStripe", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_WashTrailer")
	if not (hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 15, math.rad(-18))) then
		local base = CFrame.new(cx, 0, cz) * CFrame.Angles(0, math.rad(-18), 0)
		-- deck + frame rails + fenders
		LP(m, base, 0, 1.55, 0, 13.5, 0.45, 6.4, navy, Enum.Material.Metal, 0, 0, 0,
			{ name = "TrailerDeck", collide = true, shadow = true, tex = "metal" })
		for _, sz in ipairs({ -2.9, 2.9 }) do
			LP(m, base, 0, 1.15, sz, 13.5, 0.5, 0.45, teal, Enum.Material.Metal, 0, 0, 0,
				{ name = "TrailerRail", query = false })
			LP(m, base, -0.5, 2.05, sz * 1.08, 5.6, 0.35, 1.1, orange, Enum.Material.Metal, 0, 0, 0,
				{ name = "TrailerFender", collide = true, shadow = true })
		end
		-- wheels: tire, hub, lug dots; spare on the rear rack
		for _, sz in ipairs({ -3.35, 3.35 }) do
			LP(m, base, -0.5, 1.35, sz, 2.7, 2.7, 0.85, Color3.fromRGB(34, 36, 42),
				Enum.Material.Rubber, 90, 0, 0, { name = "TrailerWheel", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			LP(m, base, -0.5, 1.35, sz * 1.04, 1.25, 1.25, 0.9, C.metal,
				Enum.Material.Metal, 90, 0, 0, { name = "TrailerHub", shape = Enum.PartType.Cylinder, query = false })
		end
		LP(m, base, -7.1, 2.6, 0, 2.4, 2.4, 0.7, Color3.fromRGB(34, 36, 42),
			Enum.Material.Rubber, 0, 0, 90, { name = "TrailerSpare", shape = Enum.PartType.Cylinder, query = false })
		-- twin water tanks: shell, liquid level, caps, straps, sight tube
		for _, tx in ipairs({ -4.3, -0.9 }) do
			LP(m, base, tx, 3.9, 0, 3.1, 4.3, 5.2, Color3.fromRGB(205, 232, 242),
				Enum.Material.Glass, 0, 0, 0, { name = "TrailerTankShell", collide = true, shadow = true, transp = 0.4 })
			LP(m, base, tx, 3.25, 0, 2.8, 3.0, 4.9, Color3.fromRGB(64, 170, 230),
				Enum.Material.SmoothPlastic, 0, 0, 0, { name = "TrailerTankLiquid", query = false, transp = 0.15 })
			LP(m, base, tx, 6.3, 0, 1.1, 0.55, 1.1, orange,
				Enum.Material.SmoothPlastic, 0, 0, 0, { name = "TrailerTankCap", shape = Enum.PartType.Cylinder, query = false })
			for _, sy in ipairs({ 2.4, 5.2 }) do
				LP(m, base, tx, sy, 0, 3.3, 0.32, 5.4, navy, Enum.Material.Metal, 0, 0, 0,
					{ name = "TrailerTankStrap", query = false })
			end
		end
		LP(m, base, -2.6, 3.9, 2.85, 0.32, 3.6, 0.32, Color3.fromRGB(150, 220, 250),
			Enum.Material.Glass, 0, 0, 0, { name = "TrailerSightTube", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
		-- pump skid: block, head, vents, gauge, pull cord, exhaust
		LP(m, base, 2.6, 2.9, -1.2, 3.6, 2.3, 3.2, orange, Enum.Material.Metal, 0, 0, 0,
			{ name = "TrailerPump", collide = true, shadow = true, tex = "metal" })
		LP(m, base, 2.6, 4.35, -1.2, 2.6, 0.6, 2.4, navy, Enum.Material.Metal, 0, 0, 0,
			{ name = "TrailerPumpHead", query = false })
		for i = 0, 3 do
			LP(m, base, 1.5 + i * 0.75, 3.1, 0.45, 0.4, 1.3, 0.12, C.black,
				Enum.Material.SmoothPlastic, 0, 0, 0, { name = "TrailerPumpVent", query = false })
		end
		LP(m, base, 4.55, 4.15, -1.2, 0.35, 1.15, 1.15, Color3.fromRGB(248, 250, 252),
			Enum.Material.SmoothPlastic, 0, 0, 90, { name = "TrailerGauge", shape = Enum.PartType.Cylinder, query = false, noJitter = true })
		LP(m, base, 4.75, 4.35, -1.2, 0.1, 0.55, 0.12, Color3.fromRGB(220, 60, 50),
			Enum.Material.SmoothPlastic, 0, 0, -35, { name = "TrailerGaugeNeedle", query = false })
		LP(m, base, 3.4, 5.15, -2.2, 0.42, 1.1, 0.42, C.metal,
			Enum.Material.Metal, 0, 0, 0, { name = "TrailerExhaust", shape = Enum.PartType.Cylinder, query = false })
		-- hose reels on the front rack: flanges + wound hose + crank
		for _, rz in ipairs({ 1.7, -0.2 }) do
			for _, rx in ipairs({ 5.15, 6.35 }) do
				LP(m, base, rx, 3.6, rz, 0.32, 2.5, 2.5, teal, Enum.Material.Metal, 0, 0, 90,
					{ name = "TrailerReelFlange", shape = Enum.PartType.Cylinder, query = false })
			end
			LP(m, base, 5.75, 3.6, rz, 1.0, 2.05, 2.05, Color3.fromRGB(36, 92, 140),
				Enum.Material.Rubber, 0, 0, 90, { name = "TrailerReelHose", shape = Enum.PartType.Cylinder, query = false })
		end
		-- wand rack: two docked wands with tips + trigger grips
		for _, wz in ipairs({ 2.55, 2.95 }) do
			LP(m, base, 3.9, 3.3, wz, 0.24, 4.4, 0.24, C.metal, Enum.Material.Metal, 18, 0, 0,
				{ name = "TrailerWand", shape = Enum.PartType.Cylinder, query = false })
			LP(m, base, 3.9, 5.35, wz - 0.68, 0.42, 0.7, 0.42, orange, Enum.Material.Metal, 18, 0, 0,
				{ name = "TrailerWandTip", shape = Enum.PartType.Cylinder, query = false })
		end
		-- detergent drums + bucket at the rear corner
		for i, dc in ipairs({ teal, Color3.fromRGB(64, 190, 110) }) do
			LP(m, base, -6.1, 2.95, -2.2 + (i - 1) * 2.3, 1.9, 2.4, 1.9, dc,
				Enum.Material.Plastic, 0, 0, 0, { name = "TrailerDrum", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			LP(m, base, -6.1, 3.75, -2.2 + (i - 1) * 2.3, 2.0, 0.32, 2.0, navy,
				Enum.Material.Plastic, 0, 0, 0, { name = "TrailerDrumBand", shape = Enum.PartType.Cylinder, query = false })
		end
		-- hitch A-frame, coupler, jack stand + wheel, safety chains
		for _, sz in ipairs({ -1.5, 1.5 }) do
			LP(m, base, 8.3, 1.25, sz * 0.55, 3.6, 0.38, 0.38, navy, Enum.Material.Metal, 0, sz * 14, 0,
				{ name = "TrailerHitchBar", query = false })
		end
		LP(m, base, 10.1, 1.35, 0, 1.1, 0.6, 0.8, C.metal, Enum.Material.Metal, 0, 0, 0,
			{ name = "TrailerCoupler", query = false })
		LP(m, base, 8.9, 1.15, 0.9, 0.34, 2.3, 0.34, C.metal, Enum.Material.Metal, 0, 0, 0,
			{ name = "TrailerJack", shape = Enum.PartType.Cylinder, query = false })
		LP(m, base, 8.9, 0.45, 0.9, 0.9, 0.9, 0.4, Color3.fromRGB(34, 36, 42),
			Enum.Material.Rubber, 90, 0, 0, { name = "TrailerJackWheel", shape = Enum.PartType.Cylinder, query = false })
		-- tail lights + reflectors (solid glossy, no see-through)
		for _, sz in ipairs({ -2.7, 2.7 }) do
			LP(m, base, -6.85, 1.7, sz, 0.3, 0.65, 1.0, Color3.fromRGB(220, 50, 45),
				Enum.Material.SmoothPlastic, 0, 0, 0, { name = "TrailerTailLight", query = false, refl = 0.4 })
		end
	end
end
CONFIG.buildWashTrailer()

-- PW proof round 3 modeled detail: rinse-water cistern on the
-- open west lawn (-72,56), clear of the spawn->shop path (x=0),
-- trophy hall (-44,30), hose-reel cart (-42,38), plaza kids and
-- porch. Timber stand + banded tank with liquid level + sight
-- tube, valve wheel, hose run down to a rinse trough, ladder,
-- detergent barrels. No sign/board (SHOP/WORKERS tabs own the
-- info); collide on pad/legs/tank/trough only, decor query=false.
do
	local m = model(worldRoot, "RinseCistern")
	local cx, cz = -140, 72
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 15, 0.32, 12, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "CisternPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz + 5.2, 15, 0.1, 0.7, teal,
		Enum.Material.SmoothPlastic, 0, { name = "CisternPadStripe", query = false })
	-- timber stand: legs, cross braces, deck planks
	for _, sx in ipairs({ -3.4, 3.4 }) do
		for _, sz in ipairs({ -3.4, 3.4 }) do
			box(m, cx + sx, 3.4, cz + sz, 0.85, 6.8, 0.85, C.woodDark,
				Enum.Material.Wood, 0, { name = "CisternLeg", collide = true, shadow = true, tex = "wood" })
		end
		box(m, cx + sx, 3.2, cz, 0.4, 7.6, 0.4, C.wood,
			Enum.Material.Wood, 0, { name = "CisternBrace", query = false })
		-- rotate braces in the YZ plane via P directly
		P(m, Vector3.new(0.4, 8.6, 0.4),
			CFrame.new(cx + sx, 3.2, cz) * CFrame.Angles(math.rad(42), 0, 0),
			C.wood, Enum.Material.Wood, { name = "CisternBraceDiag", query = false })
		P(m, Vector3.new(0.4, 8.6, 0.4),
			CFrame.new(cx + sx, 3.2, cz) * CFrame.Angles(math.rad(-42), 0, 0),
			C.wood, Enum.Material.Wood, { name = "CisternBraceDiag", query = false })
	end
	for i = -3, 3 do
		box(m, cx + i * 1.35, 6.95, cz, 1.2, 0.35, 8.6, C.wood,
			Enum.Material.WoodPlanks, 0, { name = "CisternDeckPlank", collide = true, tex = "wood", texFaces = "Top" })
	end
	-- tank: shell, liquid level, steel bands, rivet ring, roof, cap
	P(m, Vector3.new(6.4, 7.6, 7.6), CFrame.new(cx, 10.3, cz) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(205, 232, 242), Enum.Material.Glass,
		{ name = "CisternTankShell", shape = Enum.PartType.Cylinder, collide = true, shadow = true, transp = 0.38 })
	P(m, Vector3.new(5.0, 7.15, 7.15), CFrame.new(cx, 9.6, cz) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(64, 170, 230), Enum.Material.SmoothPlastic,
		{ name = "CisternLiquid", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
	for _, by in ipairs({ 7.6, 10.3, 13.0 }) do
		P(m, Vector3.new(0.55, 7.85, 7.85), CFrame.new(cx, by, cz) * CFrame.Angles(0, 0, math.rad(90)),
			navy, Enum.Material.Metal, { name = "CisternBand", shape = Enum.PartType.Cylinder, query = false, tex = "metal" })
	end
	for i = 0, 11 do -- rivets around the middle band
		local a = i / 12 * math.pi * 2
		P(m, Vector3.new(0.34, 0.34, 0.34),
			CFrame.new(cx + math.cos(a) * 3.95, 10.3, cz + math.sin(a) * 3.95),
			C.metal, Enum.Material.Metal, { name = "CisternRivet", shape = Enum.PartType.Ball, query = false })
	end
	P(m, Vector3.new(2.6, 8.6, 8.6), CFrame.new(cx, 14.6, cz) * CFrame.Angles(0, 0, math.rad(90)),
		orange, Enum.Material.Metal, { name = "CisternRoof", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "metal" })
	P(m, Vector3.new(1.1, 1.5, 1.5), CFrame.new(cx, 16.2, cz) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "CisternVent", shape = Enum.PartType.Cylinder, query = false })
	-- sight tube with float ball + tick marks on the path side
	P(m, Vector3.new(0.34, 5.6, 0.34), CFrame.new(cx + 4.15, 10.1, cz + 1.8),
		Color3.fromRGB(150, 220, 250), Enum.Material.Glass,
		{ name = "CisternSightTube", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
	P(m, Vector3.new(0.55, 0.55, 0.55), CFrame.new(cx + 4.15, 11.4, cz + 1.8),
		Color3.fromRGB(220, 60, 50), Enum.Material.SmoothPlastic,
		{ name = "CisternSightFloat", shape = Enum.PartType.Ball, query = false })
	for i = 0, 4 do
		box(m, cx + 4.15, 7.9 + i * 1.1, cz + 2.25, 0.12, 0.16, 0.55, navy,
			Enum.Material.SmoothPlastic, 0, { name = "CisternSightTick", query = false })
	end
	-- outlet pipe + valve wheel (disc + spokes) feeding the trough
	P(m, Vector3.new(0.55, 0.55, 3.4), CFrame.new(cx + 2.2, 6.4, cz + 4.6),
		C.metal, Enum.Material.Metal, { name = "CisternOutlet", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.35, 2.0, 2.0), CFrame.new(cx + 2.2, 7.6, cz + 5.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(220, 60, 50), Enum.Material.Metal,
		{ name = "CisternValveWheel", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 2 do
		box(m, cx + 2.2, 7.6, cz + 5.4, 0.18, 1.9, 0.3, Color3.fromRGB(160, 40, 36),
			Enum.Material.Metal, i * 60, { name = "CisternValveSpoke", query = false })
	end
	-- hose run tank -> trough (segmented sag)
	for i = 0, 4 do
		local t = i / 4
		P(m, Vector3.new(0.38, 0.38, 1.9),
			CFrame.new(cx + 2.2 + t * 2.6, 6.2 - t * 4.4, cz + 5.6 + t * 1.2)
				* CFrame.Angles(math.rad(58), math.rad(-18), 0),
			Color3.fromRGB(36, 92, 140), Enum.Material.Rubber,
			{ name = "CisternHose", shape = Enum.PartType.Cylinder, query = false })
	end
	-- rinse trough: walls, water, foam blobs, drain grate
	box(m, cx + 5.6, 0.85, cz + 6.4, 6.4, 1.7, 3.2, navy,
		Enum.Material.Metal, 0, { name = "CisternTrough", collide = true, shadow = true, tex = "metal" })
	box(m, cx + 5.6, 1.62, cz + 6.4, 5.9, 0.22, 2.7, Color3.fromRGB(120, 205, 240),
		Enum.Material.Glass, 0, { name = "CisternTroughWater", query = false, transp = 0.3 })
	for i = 0, 4 do
		P(m, Vector3.new(0.85, 0.6, 0.85),
			CFrame.new(cx + 3.6 + i * 1.05, 1.85, cz + 6.1 + (i % 2) * 0.7),
			Color3.fromRGB(248, 252, 255), Enum.Material.SmoothPlastic,
			{ name = "CisternTroughFoam", shape = Enum.PartType.Ball, query = false, transp = 0.15 })
	end
	for i = 0, 3 do
		box(m, cx + 5.6, 0.4, cz + 8.35, 2.2, 0.12, 0.28, C.black,
			Enum.Material.Metal, 0, { name = "CisternDrain", query = false })
		box(m, cx + 4.9 + i * 0.45, 0.46, cz + 8.35, 0.2, 0.1, 0.5, C.metal,
			Enum.Material.Metal, 0, { name = "CisternDrainBar", query = false })
	end
	-- ladder up the south face: rails + rungs
	for _, sx in ipairs({ -0.85, 0.85 }) do
		box(m, cx - 2.6 + sx, 3.9, cz + 4.35, 0.32, 7.8, 0.32, teal,
			Enum.Material.Metal, 0, { name = "CisternLadderRail", query = false })
	end
	for i = 0, 6 do
		P(m, Vector3.new(1.7, 0.26, 0.26), CFrame.new(cx - 2.6, 0.9 + i * 1.05, cz + 4.35)
			* CFrame.Angles(0, 0, math.rad(90)),
			C.metal, Enum.Material.Metal, { name = "CisternLadderRung", shape = Enum.PartType.Cylinder, query = false })
	end
	-- detergent barrels + bucket at the stand foot
	for i, dc in ipairs({ teal, Color3.fromRGB(64, 190, 110) }) do
		P(m, Vector3.new(2.1, 3.1, 2.1), CFrame.new(cx - 5.6, 1.9, cz - 2.4 + (i - 1) * 2.7),
			dc, Enum.Material.Plastic, { name = "CisternDrum", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(2.25, 0.4, 2.25), CFrame.new(cx - 5.6, 2.9, cz - 2.4 + (i - 1) * 2.7),
			navy, Enum.Material.Plastic, { name = "CisternDrumBand", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(1.6, 2.2, 1.6), CFrame.new(cx + 4.9, 1.25, cz - 4.2),
		orange, Enum.Material.Plastic, { name = "CisternBucket", mesh = "cone", collide = true, shadow = true })
end

-- PW proof round 4 modeled detail: filter / backwash skid on the
-- open NE lawn (68,-58), mirroring the rinse cistern SW. Clear of
-- the street (z -14..14), shop (0,-30), parked-truck pad
-- (34,-22), foam skid (-27,-24), pole (50,-21) and bush (90,-60):
-- pad spans x 60..76, z -64..-52, no corridor crosses it. Twin
-- sand-filter tanks with domed tops, multiport valve heads +
-- handle wheels, pressure gauges, pipe manifold with elbows,
-- sight glass with liquid level, backwash hose to a drain grate,
-- spare filter cartridges. No sign/board (tabs own the info);
-- collide on pad/tanks only, decor query=false. Hero hook: a
-- textured Hero_FilterSkid in ServerStorage/MuseModels replaces
-- the part-built unit; absent/blank -> part-built stays.
function CONFIG.buildFilterSkid() -- on CONFIG: main chunk at 200-local cap
	local m = model(worldRoot, "FilterSkid")
	local cx, cz = 104, -68
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 16, 0.32, 12, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "FilterPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz + 5.2, 16, 0.1, 0.7, orange,
		Enum.Material.SmoothPlastic, 0, { name = "FilterPadStripe", query = false })
	-- gravel bed strip behind the tanks
	box(m, cx, 0.42, cz - 4.4, 14, 0.5, 2.6, Color3.fromRGB(150, 140, 126),
		Enum.Material.Ground, 0, { name = "FilterGravel", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_FilterSkid")
	if not (hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 14, math.rad(12))) then
		-- twin filter tanks: body, dome, base ring, bands, label band
		for _, tx in ipairs({ -3.6, 1.2 }) do
			P(m, Vector3.new(4.4, 6.8, 4.4), CFrame.new(cx + tx, 3.9, cz - 1.4),
				teal, Enum.Material.Metal,
				{ name = "FilterTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "metal" })
			P(m, Vector3.new(4.4, 1.9, 4.4), CFrame.new(cx + tx, 7.5, cz - 1.4),
				navy, Enum.Material.Metal,
				{ name = "FilterTankDome", shape = Enum.PartType.Ball, query = false })
			P(m, Vector3.new(4.9, 0.7, 4.9), CFrame.new(cx + tx, 0.85, cz - 1.4),
				navy, Enum.Material.Metal,
				{ name = "FilterTankBase", shape = Enum.PartType.Cylinder, collide = true })
			for _, by in ipairs({ 2.2, 5.6 }) do
				P(m, Vector3.new(4.62, 0.34, 4.62), CFrame.new(cx + tx, by, cz - 1.4),
					orange, Enum.Material.Metal,
					{ name = "FilterTankBand", shape = Enum.PartType.Cylinder, query = false })
			end
			box(m, cx + tx, 4.1, cz + 0.86, 2.2, 1.1, 0.1, Color3.fromRGB(248, 250, 252),
				Enum.Material.SmoothPlastic, 0, { name = "FilterLabelBand", query = false })
			-- multiport valve head + handle wheel on the dome
			P(m, Vector3.new(1.7, 1.1, 1.7), CFrame.new(cx + tx, 8.55, cz - 1.4),
				Color3.fromRGB(34, 36, 42), Enum.Material.SmoothPlastic,
				{ name = "FilterValveHead", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(0.32, 2.3, 2.3), CFrame.new(cx + tx, 9.35, cz - 1.4)
				* CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(220, 60, 50),
				Enum.Material.Metal, { name = "FilterValveWheel", shape = Enum.PartType.Cylinder, query = false })
			for i = 0, 2 do
				box(m, cx + tx, 9.35, cz - 1.4, 0.16, 2.15, 0.28, Color3.fromRGB(160, 40, 36),
					Enum.Material.Metal, i * 60, { name = "FilterValveSpoke", query = false })
			end
			-- pressure gauge on the front of each tank
			P(m, Vector3.new(1.15, 1.15, 0.34), CFrame.new(cx + tx + 1.35, 6.3, cz + 0.55)
				* CFrame.Angles(math.rad(90), 0, 0), navy, Enum.Material.Metal,
				{ name = "FilterGaugeBezel", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(0.92, 0.92, 0.38), CFrame.new(cx + tx + 1.35, 6.3, cz + 0.55)
				* CFrame.Angles(math.rad(90), 0, 0), Color3.fromRGB(248, 250, 252),
				Enum.Material.SmoothPlastic,
				{ name = "FilterGaugeFace", shape = Enum.PartType.Cylinder, query = false, noJitter = true })
			box(m, cx + tx + 1.35, 6.48, cz + 0.78, 0.1, 0.55, 0.08, Color3.fromRGB(220, 60, 50),
				Enum.Material.SmoothPlastic, -30, { name = "FilterGaugeNeedle", query = false })
		end
		-- pipe manifold linking the tanks, with elbow joints + drops
		P(m, Vector3.new(0.55, 6.4, 0.55), CFrame.new(cx - 1.2, 7.9, cz - 3.6)
			* CFrame.Angles(0, 0, math.rad(90)), C.metal, Enum.Material.Metal,
			{ name = "FilterManifold", shape = Enum.PartType.Cylinder, query = false })
		for _, tx in ipairs({ -3.6, 1.2 }) do
			P(m, Vector3.new(0.55, 0.55, 2.4), CFrame.new(cx + tx, 7.9, cz - 2.6)
				* CFrame.Angles(math.rad(90), 0, 0), C.metal, Enum.Material.Metal,
				{ name = "FilterManifoldDrop", shape = Enum.PartType.Cylinder, query = false })
			P(m, Vector3.new(0.85, 0.85, 0.85), CFrame.new(cx + tx, 7.9, cz - 3.6),
				navy, Enum.Material.Metal,
				{ name = "FilterElbow", shape = Enum.PartType.Ball, query = false })
		end
		-- sight glass with liquid level + tick marks, front right
		P(m, Vector3.new(0.4, 4.6, 0.4), CFrame.new(cx + 4.6, 3.4, cz + 0.6),
			Color3.fromRGB(150, 220, 250), Enum.Material.Glass,
			{ name = "FilterSightTube", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
		P(m, Vector3.new(0.3, 2.9, 0.3), CFrame.new(cx + 4.6, 2.6, cz + 0.6),
			Color3.fromRGB(64, 170, 230), Enum.Material.SmoothPlastic,
			{ name = "FilterSightLiquid", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
		for i = 0, 4 do
			box(m, cx + 4.6, 1.6 + i * 0.95, cz + 1.02, 0.55, 0.14, 0.1, navy,
				Enum.Material.SmoothPlastic, 0, { name = "FilterSightTick", query = false })
		end
		for _, fy in ipairs({ 1.05, 5.75 }) do
			P(m, Vector3.new(0.75, 0.5, 0.75), CFrame.new(cx + 4.6, fy, cz + 0.6),
				orange, Enum.Material.Metal,
				{ name = "FilterSightFitting", shape = Enum.PartType.Cylinder, query = false })
		end
		-- backwash hose: segmented sag from the manifold to the drain
		for i = 0, 4 do
			local t = i / 4
			P(m, Vector3.new(0.38, 0.38, 2.0),
				CFrame.new(cx + 2.6 + t * 3.4, 6.4 - t * 5.2, cz - 3.4 + t * 5.6)
					* CFrame.Angles(math.rad(52), math.rad(-30), 0),
				Color3.fromRGB(36, 92, 140), Enum.Material.Rubber,
				{ name = "FilterBackwashHose", shape = Enum.PartType.Cylinder, query = false })
		end
		box(m, cx + 6.2, 0.42, cz + 2.6, 2.6, 0.16, 2.6, C.black,
			Enum.Material.Metal, 0, { name = "FilterDrain", query = false })
		for i = 0, 3 do
			box(m, cx + 5.45 + i * 0.5, 0.52, cz + 2.6, 0.18, 0.08, 2.3, C.metal,
				Enum.Material.Metal, 0, { name = "FilterDrainBar", query = false })
		end
		-- spare filter cartridges leaning on the left tank: ribbed cores
		for i = 0, 2 do
			local px = cx - 6.3 + i * 1.15
			P(m, Vector3.new(0.95, 4.6, 0.95),
				CFrame.new(px, 2.55, cz + 1.6) * CFrame.Angles(math.rad(14), 0, 0),
				Color3.fromRGB(240, 244, 248), Enum.Material.Fabric,
				{ name = "FilterCartridge", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
			for r = 0, 4 do
				P(m, Vector3.new(1.05, 0.22, 1.05),
					CFrame.new(px, 1.15 + r * 0.85, cz + 1.6 - (r - 2) * 0.21)
						* CFrame.Angles(math.rad(14), 0, 0),
					Color3.fromRGB(190, 205, 220), Enum.Material.Fabric,
					{ name = "FilterCartridgeRib", shape = Enum.PartType.Cylinder, query = false })
			end
			P(m, Vector3.new(1.0, 0.4, 1.0),
				CFrame.new(px, 4.85, cz + 1.05) * CFrame.Angles(math.rad(14), 0, 0),
				teal, Enum.Material.Plastic,
				{ name = "FilterCartridgeCap", shape = Enum.PartType.Cylinder, query = false })
		end
		-- sample tap + bucket at the front corner
		P(m, Vector3.new(0.34, 1.3, 0.34), CFrame.new(cx + 4.6, 1.35, cz + 2.1)
			* CFrame.Angles(math.rad(90), 0, 0), C.metal, Enum.Material.Metal,
			{ name = "FilterSampleTap", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.6, 2.2, 1.6), CFrame.new(cx + 4.6, 1.25, cz + 3.3),
			orange, Enum.Material.Plastic,
			{ name = "FilterBucket", mesh = "cone", collide = true, shadow = true })
	end
end
CONFIG.buildFilterSkid()

-- PW proof round 5 detail: reclaim-water separator on the open NW
-- lawn (-72,-58), mirroring the filter skid NE (68,-58) so the
-- north side reads as one water plant: settling tank with visible
-- liquid + oil layer, inclined plate pack, skimmer belt lifting
-- oil to a drum, weir outlet, inlet pipe + valve, sight tube,
-- gauge, control box with lamps, walkway + ladder. No sign/board.
-- Corridor math: pad x[-80,-64] z[-64,-52]; street z>=-18 (34
-- clear), shop x>=-20 (44 clear), hydrant (-40,-20), power pole
-- (-50,-21), perimeter tree (-60,-85) 21 clear, hedges x=-114 /
-- z=-99, spawn->shop path x=0. Hero hook: Hero_ReclaimSeparator
-- in ServerStorage/MuseModels replaces the part-built unit;
-- absent/blank -> part-built stays. Collide on pad/tank/drums
-- only, decor query=false.
function CONFIG.buildReclaimSeparator() -- on CONFIG: main chunk at 200-local cap
	local m = model(worldRoot, "ReclaimSeparator")
	local cx, cz = 156, -68
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 16, 0.32, 12, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "ReclaimPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz + 5.2, 16, 0.1, 0.7, teal,
		Enum.Material.SmoothPlastic, 0, { name = "ReclaimPadStripe", query = false })
	box(m, cx, 0.42, cz - 4.4, 14, 0.5, 2.6, Color3.fromRGB(150, 140, 126),
		Enum.Material.Ground, 0, { name = "ReclaimGravel", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_ReclaimSeparator")
	if hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 14, math.rad(-12)) then return end
	-- settling tank: legs, sloped hopper bottom, banded body, rim
	for _, lx in ipairs({ -4.6, 2.6 }) do
		for _, lz in ipairs({ -2.9, 1.9 }) do
			box(m, cx + lx, 0.85, cz + lz, 0.6, 1.7, 0.6, navy,
				Enum.Material.Metal, 0, { name = "ReclaimLeg", collide = true })
		end
	end
	for _, sx in ipairs({ -1, 1 }) do -- hopper slopes meeting at the drain
		P(m, Vector3.new(4.6, 1.9, 5.6),
			CFrame.new(cx - 1 + sx * 2.25, 1.55, cz - 0.5)
				* CFrame.Angles(0, sx > 0 and math.pi or 0, 0),
			navy, Enum.Material.Metal,
			{ name = "ReclaimHopper", wedge = true, collide = true, shadow = true })
	end
	P(m, Vector3.new(0.7, 1.1, 0.7), CFrame.new(cx - 1, 0.75, cz - 0.5),
		C.metal, Enum.Material.Metal,
		{ name = "ReclaimDrainValve", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx - 1, 4.15, cz - 0.5, 9.2, 3.5, 6.0, teal,
		Enum.Material.Metal, 0, { name = "ReclaimTank", collide = true, shadow = true, tex = "metal" })
	for _, by in ipairs({ 2.9, 5.35 }) do
		box(m, cx - 1, by, cz - 0.5, 9.45, 0.38, 6.25, orange,
			Enum.Material.Metal, 0, { name = "ReclaimTankBand", query = false })
	end
	box(m, cx - 1, 5.95, cz - 0.5, 9.6, 0.35, 6.4, navy,
		Enum.Material.Metal, 0, { name = "ReclaimTankRim", collide = true, shadow = true })
	-- open top: liquid surface, amber oil layer gathered at the weir end
	box(m, cx - 1, 5.78, cz - 0.5, 8.7, 0.22, 5.5, Color3.fromRGB(64, 170, 230),
		Enum.Material.Glass, 0, { name = "ReclaimLiquid", query = false, transp = 0.25, refl = 0.5 })
	box(m, cx + 2.2, 5.92, cz - 0.5, 2.6, 0.14, 5.5, Color3.fromRGB(146, 96, 32),
		Enum.Material.SmoothPlastic, 0, { name = "ReclaimOilLayer", query = false, refl = 0.45 })
	-- inclined plate pack rising out of the liquid (the separator read)
	for i = 0, 4 do
		P(m, Vector3.new(0.22, 3.4, 5.0),
			CFrame.new(cx - 4.1 + i * 1.05, 6.15, cz - 0.5)
				* CFrame.Angles(0, 0, math.rad(-32)),
			i % 2 == 0 and Color3.fromRGB(190, 205, 220) or teal,
			Enum.Material.Metal, { name = "ReclaimPlate", query = false })
	end
	-- skimmer belt: inclined run + paddles + rollers, oil drum below
	P(m, Vector3.new(6.8, 0.28, 1.7),
		CFrame.new(cx + 4.15, 5.35, cz + 1.9) * CFrame.Angles(0, 0, math.rad(-26)),
		Color3.fromRGB(34, 36, 42), Enum.Material.Rubber,
		{ name = "ReclaimSkimmerBelt", query = false })
	for i = 0, 4 do
		local t = i / 4
		box(m, cx + 1.6 + t * 5.1, 6.55 - t * 2.5, cz + 1.9, 0.34, 0.62, 1.7,
			orange, Enum.Material.Metal, 0, { name = "ReclaimSkimmerPaddle", query = false })
	end
	for _, r in ipairs({ { 1.35, 6.75 }, { 6.95, 4.0 } }) do
		P(m, Vector3.new(0.65, 0.65, 2.0),
			CFrame.new(cx + r[1], r[2], cz + 1.9) * CFrame.Angles(math.rad(90), 0, 0),
			C.metal, Enum.Material.Metal,
			{ name = "ReclaimSkimmerRoller", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(2.2, 3.2, 2.2), CFrame.new(cx + 6.3, 1.9, cz + 1.9),
		Color3.fromRGB(52, 56, 64), Enum.Material.Metal,
		{ name = "ReclaimOilDrum", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(2.35, 0.45, 2.35), CFrame.new(cx + 6.3, 2.85, cz + 1.9),
		Color3.fromRGB(146, 96, 32), Enum.Material.Metal,
		{ name = "ReclaimOilDrumBand", shape = Enum.PartType.Cylinder, query = false })
	-- inlet pipe west: riser, elbow, run into the tank, red valve wheel
	P(m, Vector3.new(0.62, 4.6, 0.62), CFrame.new(cx - 6.9, 2.6, cz - 0.5),
		C.metal, Enum.Material.Metal,
		{ name = "ReclaimInletRiser", shape = Enum.PartType.Cylinder, collide = true })
	P(m, Vector3.new(0.95, 0.95, 0.95), CFrame.new(cx - 6.9, 4.95, cz - 0.5),
		navy, Enum.Material.Metal, { name = "ReclaimInletElbow", shape = Enum.PartType.Ball, query = false })
	P(m, Vector3.new(0.62, 2.6, 0.62),
		CFrame.new(cx - 5.85, 4.95, cz - 0.5) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal,
		{ name = "ReclaimInletRun", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.34, 2.1, 2.1),
		CFrame.new(cx - 6.9, 3.6, cz + 0.55) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(220, 60, 50), Enum.Material.Metal,
		{ name = "ReclaimValveWheel", shape = Enum.PartType.Cylinder, query = false })
	-- weir outlet east: clear-water pipe down to a sample bucket
	P(m, Vector3.new(0.5, 2.4, 0.5),
		CFrame.new(cx + 4.55, 5.2, cz - 2.2) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal,
		{ name = "ReclaimWeirPipe", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.5, 3.4, 0.5), CFrame.new(cx + 5.65, 3.6, cz - 2.2),
		C.metal, Enum.Material.Metal,
		{ name = "ReclaimWeirDrop", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.7, 2.3, 1.7), CFrame.new(cx + 5.65, 1.45, cz - 2.2),
		teal, Enum.Material.Plastic,
		{ name = "ReclaimSampleBucket", mesh = "cone", collide = true, shadow = true })
	-- sight tube + liquid + ticks on the front face
	P(m, Vector3.new(0.4, 3.6, 0.4), CFrame.new(cx - 4.9, 4.1, cz + 2.85),
		Color3.fromRGB(150, 220, 250), Enum.Material.Glass,
		{ name = "ReclaimSightTube", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
	P(m, Vector3.new(0.3, 2.5, 0.3), CFrame.new(cx - 4.9, 3.65, cz + 2.85),
		Color3.fromRGB(64, 170, 230), Enum.Material.SmoothPlastic,
		{ name = "ReclaimSightLiquid", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
	for i = 0, 3 do
		box(m, cx - 4.9, 2.7 + i * 0.95, cz + 3.22, 0.55, 0.14, 0.1, navy,
			Enum.Material.SmoothPlastic, 0, { name = "ReclaimSightTick", query = false })
	end
	-- pressure gauge front-right of the tank
	P(m, Vector3.new(1.15, 1.15, 0.34),
		CFrame.new(cx + 2.6, 4.7, cz + 2.62) * CFrame.Angles(math.rad(90), 0, 0),
		navy, Enum.Material.Metal,
		{ name = "ReclaimGaugeBezel", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.92, 0.92, 0.38),
		CFrame.new(cx + 2.6, 4.7, cz + 2.62) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic,
		{ name = "ReclaimGaugeFace", shape = Enum.PartType.Cylinder, query = false, noJitter = true })
	box(m, cx + 2.6, 4.88, cz + 2.85, 0.1, 0.55, 0.08, Color3.fromRGB(220, 60, 50),
		Enum.Material.SmoothPlastic, -30, { name = "ReclaimGaugeNeedle", query = false })
	-- walkway grate + rails along the front, ladder rungs at the west end
	box(m, cx - 1, 2.35, cz + 3.85, 9.2, 0.22, 1.7, Color3.fromRGB(96, 104, 110),
		Enum.Material.Metal, 0, { name = "ReclaimWalkway", collide = true, tex = "metal" })
	for _, px in ipairs({ -5.3, -1, 3.3 }) do
		box(m, cx + px, 3.9, cz + 4.6, 0.28, 3.1, 0.28, navy,
			Enum.Material.Metal, 0, { name = "ReclaimRailPost", query = false })
	end
	for _, ry in ipairs({ 4.35, 5.35 }) do
		box(m, cx - 1, ry, cz + 4.6, 9.2, 0.24, 0.24, orange,
			Enum.Material.Metal, 0, { name = "ReclaimRail", query = false })
	end
	for i = 0, 3 do
		box(m, cx - 5.85, 0.8 + i * 0.85, cz + 3.85, 0.24, 0.24, 1.5, C.metal,
			Enum.Material.Metal, 0, { name = "ReclaimLadderRung", query = false })
	end
	-- control box on legs with run lamps + cable to the skimmer motor
	box(m, cx + 6.1, 2.9, cz - 4.3, 2.3, 3.0, 1.1, navy,
		Enum.Material.Metal, 0, { name = "ReclaimControlBox", collide = true, shadow = true, tex = "metal" })
	for i, lamp in ipairs({ Color3.fromRGB(64, 220, 110),
		Color3.fromRGB(255, 190, 60), Color3.fromRGB(230, 70, 60) }) do
		P(m, Vector3.new(0.42, 0.42, 0.42),
			CFrame.new(cx + 5.45 + (i - 1) * 0.65, 3.75, cz - 3.68),
			lamp, Enum.Material.Neon,
			{ name = "ReclaimLamp", shape = Enum.PartType.Ball, query = false })
	end
	box(m, cx + 6.1, 2.55, cz - 3.68, 1.7, 1.15, 0.1, Color3.fromRGB(16, 42, 72),
		Enum.Material.Glass, 0, { name = "ReclaimControlScreen", query = false, refl = 0.4 })
	for i = 0, 2 do
		local t = i / 2
		P(m, Vector3.new(0.3, 0.3, 2.1),
			CFrame.new(cx + 6.0 - t * 0.6, 4.35 - t * 0.4, cz - 3.2 + t * 2.6)
				* CFrame.Angles(math.rad(78), 0, 0),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber,
			{ name = "ReclaimCable", shape = Enum.PartType.Cylinder, query = false })
	end
end
CONFIG.buildReclaimSeparator()

-- PW proof round 6 modeled detail: wand service bench on the open
-- east lawn (72,28) -- where lances/nozzles get swapped and seals
-- replaced. Corridor-clear by math: pad x[65,79] z[23,33]; wash
-- bay x[34,50] z[31,45] (15 clear), trailer pad centred (76,52)
-- 19x11 rotated -18deg reaches z~43 (10 clear), hydrant (58,20)
-- is 7.6 from the pad corner, street curb z=14.6 (8.4 clear),
-- spawn->shop path x=0. No sign/board (SHOP tab owns gear info);
-- collide on pad/bench only, decor query=false. Hero hook: a
-- textured Hero_WandServiceBench replaces the part-built bench.
function CONFIG.buildWandServiceBench() -- on CONFIG: 200-local cap
	local m = model(worldRoot, "WandServiceBench")
	local cx, cz = 104, -130
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 14, 0.32, 10, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "BenchPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz + 4.4, 14, 0.1, 0.7, teal,
		Enum.Material.SmoothPlastic, 0, { name = "BenchPadStripe", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_WandServiceBench")
	if hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 12, math.rad(180)) then return end
	-- bench: wood top, steel legs, lower shelf, drawer bank
	box(m, cx, 3.1, cz, 10.5, 0.55, 4.2, C.wood, Enum.Material.WoodPlanks, 0,
		{ name = "BenchTop", collide = true, shadow = true, tex = "wood", texFaces = "Top" })
	for _, sx in ipairs({ -4.7, 4.7 }) do
		for _, sz in ipairs({ -1.7, 1.7 }) do
			box(m, cx + sx, 1.55, cz + sz, 0.55, 2.8, 0.55, navy, Enum.Material.Metal, 0,
				{ name = "BenchLeg", collide = true, shadow = true })
		end
	end
	box(m, cx, 0.85, cz, 9.6, 0.3, 3.6, C.woodDark, Enum.Material.WoodPlanks, 0,
		{ name = "BenchShelf", query = false, tex = "wood", texFaces = "Top" })
	box(m, cx + 3.4, 1.95, cz + 1.55, 3.4, 1.7, 0.9, teal, Enum.Material.Metal, 0,
		{ name = "BenchDrawers", query = false, tex = "metal" })
	for i = 0, 1 do
		box(m, cx + 3.4, 1.6 + i * 0.75, cz + 2.05, 1.6, 0.18, 0.12, C.black,
			Enum.Material.Metal, 0, { name = "BenchDrawerPull", query = false })
	end
	-- peg rail with hanging spare lances (modeled, no text/board)
	box(m, cx, 6.6, cz - 1.95, 10.5, 0.4, 0.35, navy, Enum.Material.Metal, 0,
		{ name = "BenchPegRail", query = false })
	for _, sx in ipairs({ -4.7, 4.7 }) do
		box(m, cx + sx, 4.9, cz - 1.95, 0.4, 3.4, 0.4, navy, Enum.Material.Metal, 0,
			{ name = "BenchRailPost", query = false })
	end
	for i, tipC in ipairs({ Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
		Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120) }) do
		local lx = cx - 3.9 + (i - 1) * 2.6
		P(m, Vector3.new(0.24, 3.1, 0.24), CFrame.new(lx, 4.9, cz - 1.7),
			C.metal, Enum.Material.Metal, { name = "BenchLance", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.5, 0.8, 0.5), CFrame.new(lx, 3.25, cz - 1.7),
			tipC, Enum.Material.SmoothPlastic, { name = "BenchLanceTip", shape = Enum.PartType.Cylinder, query = false })
		box(m, lx, 6.35, cz - 1.82, 0.18, 0.5, 0.5, C.black, Enum.Material.Metal, 0,
			{ name = "BenchPegHook", query = false })
	end
	-- vise with a wand clamped in it (the verb: mid-repair)
	box(m, cx - 3.6, 3.75, cz + 0.9, 1.7, 0.8, 1.3, navy, Enum.Material.Metal, 0,
		{ name = "BenchViseBase", query = false, tex = "metal" })
	box(m, cx - 3.6, 4.45, cz + 0.45, 1.7, 0.7, 0.35, C.metal, Enum.Material.Metal, 0,
		{ name = "BenchViseJaw", query = false })
	box(m, cx - 3.6, 4.45, cz + 1.35, 1.7, 0.7, 0.35, C.metal, Enum.Material.Metal, 0,
		{ name = "BenchViseJaw", query = false })
	P(m, Vector3.new(0.3, 4.4, 0.3),
		CFrame.new(cx - 3.6, 4.6, cz + 0.9) * CFrame.Angles(0, 0, math.rad(90)),
		orange, Enum.Material.Metal, { name = "BenchClampedWand", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.5, 0.22, 0.22),
		CFrame.new(cx - 2.55, 4.0, cz + 1.9) * CFrame.Angles(0, math.rad(30), math.rad(90)),
		C.black, Enum.Material.Metal, { name = "BenchViseHandle", shape = Enum.PartType.Cylinder, query = false })
	-- nozzle-tip tray: the four tip colours in a parts tray
	box(m, cx + 0.4, 3.55, cz + 1.2, 3.4, 0.35, 1.7, Color3.fromRGB(196, 52, 48),
		Enum.Material.Plastic, 0, { name = "BenchTipTray", query = false })
	for i, tipC in ipairs({ Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
		Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120) }) do
		P(m, Vector3.new(0.55, 0.7, 0.55),
			CFrame.new(cx - 0.8 + (i - 1) * 0.8, 3.95, cz + 1.2),
			tipC, Enum.Material.SmoothPlastic, { name = "BenchTrayTip", shape = Enum.PartType.Cylinder, query = false })
	end
	-- seal kit: o-ring stack + thread-tape roll + small oil bottle
	for i = 0, 2 do
		P(m, Vector3.new(0.22, 0.85, 0.85),
			CFrame.new(cx + 2.9, 3.6 + i * 0.24, cz - 0.9) * CFrame.Angles(0, 0, math.rad(90)),
			C.black, Enum.Material.Rubber, { name = "BenchOring", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(0.7, 1.0, 1.0),
		CFrame.new(cx + 4.1, 3.9, cz - 0.9) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic,
		{ name = "BenchTapeRoll", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.75, 1.5, 0.75), CFrame.new(cx + 4.9, 4.15, cz + 0.6),
		Color3.fromRGB(64, 190, 220), Enum.Material.Plastic,
		{ name = "BenchOilBottle", shape = Enum.PartType.Cylinder, query = false, transp = 0.25 })
	-- stool + bucket beside the bench (human scale)
	P(m, Vector3.new(0.35, 2.3, 2.3),
		CFrame.new(cx - 1.8, 2.35, cz + 3.6) * CFrame.Angles(0, 0, math.rad(90)),
		orange, Enum.Material.Plastic, { name = "BenchStoolSeat", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(0.35, 2.2, 0.35), CFrame.new(cx - 1.8, 1.1, cz + 3.6),
		C.metal, Enum.Material.Metal, { name = "BenchStoolPost", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.7, 2.0, 2.0),
		CFrame.new(cx + 5.6, 1.0, cz + 3.4) * CFrame.Angles(0, 0, math.rad(90)),
		teal, Enum.Material.Plastic, { name = "BenchBucket", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
end
CONFIG.buildWandServiceBench()

-- PW round 7 modeled detail: nozzle test rig on the open west lawn
-- (-72,28), mirroring the wand bench east (72,28) -- where the four
-- nozzle types get pattern-tested against target discs over a catch
-- trough. Corridor-clear by math: pad x[-79,-65] z[23,33]; street
-- curb z=14.6 (8.4 clear), trophy hall/hose cart x~-44 (21 clear),
-- rinse cistern pad z>=48 (15 clear), spawn->shop path x=0. No
-- sign/board (SHOP tab owns nozzle info); collide on pad/frame/
-- trough only, decor query=false. Hero hook: a textured
-- Hero_NozzleTestRig replaces the part-built rig; absent -> part-built.
function CONFIG.buildNozzleTestRig() -- on CONFIG: 200-local cap
	local m = model(worldRoot, "NozzleTestRig")
	local cx, cz = 104, -100
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 14, 0.32, 10, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "RigPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz - 4.4, 14, 0.1, 0.7, orange,
		Enum.Material.SmoothPlastic, 0, { name = "RigPadStripe", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_NozzleTestRig")
	if hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 12, math.rad(180)) then return end
	-- test frame: posts, top rail, back panel the patterns hit
	for _, sx in ipairs({ -5.2, 5.2 }) do
		box(m, cx + sx, 4.2, cz - 3.2, 0.55, 8.4, 0.55, navy,
			Enum.Material.Metal, 0, { name = "RigPost", collide = true, shadow = true })
		box(m, cx + sx, 0.55, cz - 3.2, 1.6, 0.5, 1.6, navy,
			Enum.Material.Metal, 0, { name = "RigPostFoot", query = false })
	end
	box(m, cx, 8.55, cz - 3.2, 11.4, 0.55, 0.55, navy,
		Enum.Material.Metal, 0, { name = "RigTopRail", query = false, shadow = true })
	box(m, cx, 5.4, cz - 3.55, 10.6, 5.6, 0.35, Color3.fromRGB(226, 232, 238),
		Enum.Material.Metal, 0, { name = "RigTestPanel", collide = true, shadow = true, tex = "metal" })
	-- four target discs in the nozzle-tip colours (fan/jet/turbo/surface)
	local tipCols = { Color3.fromRGB(120, 200, 240), Color3.fromRGB(240, 160, 60),
		Color3.fromRGB(220, 60, 60), Color3.fromRGB(90, 200, 120) }
	for i, col in ipairs(tipCols) do
		local tx = cx - 3.9 + (i - 1) * 2.6
		P(m, Vector3.new(1.9, 1.9, 0.22), CFrame.new(tx, 5.9, cz - 3.3),
			col, Enum.Material.SmoothPlastic,
			{ name = "RigTarget", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.8, 0.8, 0.26), CFrame.new(tx, 5.9, cz - 3.28),
			Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic,
			{ name = "RigTargetCore", shape = Enum.PartType.Cylinder, query = false })
		-- docked nozzle head on a manifold stub, aimed at its disc
		P(m, Vector3.new(0.42, 1.5, 0.42),
			CFrame.new(tx, 3.1, cz - 0.6) * CFrame.Angles(math.rad(90), 0, 0),
			col, Enum.Material.Metal,
			{ name = "RigNozzleHead", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.2, 2.4, 0.2),
			CFrame.new(tx, 2.2, cz + 0.4) * CFrame.Angles(math.rad(38), 0, 0),
			Color3.fromRGB(30, 34, 40), Enum.Material.Rubber,
			{ name = "RigHose", shape = Enum.PartType.Cylinder, query = false })
	end
	-- manifold pipe feeding the four heads + valve wheels
	P(m, Vector3.new(0.5, 9.6, 0.5),
		CFrame.new(cx, 3.1, cz + 0.35) * CFrame.Angles(0, 0, math.rad(90)),
		teal, Enum.Material.Metal, { name = "RigManifold", shape = Enum.PartType.Cylinder, query = false })
	for _, sx in ipairs({ -4.6, 4.6 }) do
		P(m, Vector3.new(1.15, 0.24, 1.15),
			CFrame.new(cx + sx, 3.95, cz + 0.35) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(60, 190, 90), Enum.Material.Metal,
			{ name = "RigValveWheel", shape = Enum.PartType.Cylinder, query = false })
	end
	-- catch trough under the panel: walls, water, drain grate slats
	box(m, cx, 0.85, cz - 2.2, 10.8, 1.1, 2.6, teal,
		Enum.Material.Metal, 0, { name = "RigTrough", collide = true, shadow = true })
	box(m, cx, 1.32, cz - 2.2, 10.2, 0.16, 2.0, Color3.fromRGB(90, 190, 240),
		Enum.Material.Glass, 0, { name = "RigTroughWater", query = false, transp = 0.3 })
	for i = 0, 6 do
		box(m, cx - 4.5 + i * 1.5, 1.44, cz - 2.2, 0.5, 0.08, 1.9,
			Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ name = "RigDrainSlat", query = false })
	end
	-- pump skid beside the trough: body, motor, gauge + needle, pull cord
	box(m, cx - 4.4, 1.35, cz + 2.6, 3.6, 1.7, 2.4, orange,
		Enum.Material.Metal, 0, { name = "RigPump", collide = true, shadow = true })
	P(m, Vector3.new(1.5, 2.2, 1.5),
		CFrame.new(cx - 4.4, 2.9, cz + 2.6) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "RigMotor", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.85, 0.24, 0.85),
		CFrame.new(cx - 3.1, 2.5, cz + 1.55) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(240, 244, 248), Enum.Material.SmoothPlastic,
		{ name = "RigGauge", shape = Enum.PartType.Cylinder, query = false })
	box(m, cx - 3.1, 2.62, cz + 1.42, 0.09, 0.5, 0.06, C.red,
		Enum.Material.SmoothPlastic, 0, { name = "RigGaugeNeedle", query = false })
	-- detergent drums + rinse bucket (human scale, vibrant)
	for i, col in ipairs({ teal, Color3.fromRGB(250, 190, 60) }) do
		local dx = cx + 3.6 + (i - 1) * 2.1
		P(m, Vector3.new(1.7, 2.6, 1.7), CFrame.new(dx, 1.65, cz + 2.8),
			col, Enum.Material.Metal,
			{ name = "RigDrum", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
		P(m, Vector3.new(1.78, 0.3, 1.78), CFrame.new(dx, 2.6, cz + 2.8),
			navy, Enum.Material.Metal,
			{ name = "RigDrumBand", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(1.6, 1.9, 1.6), CFrame.new(cx + 0.6, 1.3, cz + 3.2),
		Color3.fromRGB(64, 190, 220), Enum.Material.Plastic,
		{ name = "RigBucket", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
end
CONFIG.buildNozzleTestRig()

-- PW round 8 modeled detail: hot-water boiler skid ("hot box") on
-- the open NW lawn (-46,-42), between the reclaim separator
-- (-72,-58) and the foam skid (-27,-24) so the north side reads
-- as one water plant. Corridor-clear by dump math: pad
-- x[-54,-38] z[-48,-36]; nearest existing ground prop ~10 studs
-- (foam tote cage), street z>=-18 (18 clear), shop x>=-20,
-- spawn->shop path x=0. No sign/board (SHOP tab owns gear info);
-- collide on pad/vessel/burner/tank only, decor query=false.
-- Hero hook: Hero_HotBoxBoiler replaces the part-built skid.
function CONFIG.buildHotBoxBoiler() -- on CONFIG: 200-local cap
	local m = model(worldRoot, "HotBoxBoiler")
	local cx, cz = 72, -100
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	local red = Color3.fromRGB(214, 48, 40)
	box(m, cx, 0.16, cz, 16, 0.32, 12, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "HotBoxPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx, 0.36, cz + 5.4, 16, 0.1, 0.7, red,
		Enum.Material.SmoothPlastic, 0, { name = "HotBoxPadStripe", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_HotBoxBoiler")
	if hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 14, math.rad(180)) then return end
	-- skid rails + feet
	for _, sz in ipairs({ -2.6, 2.6 }) do
		box(m, cx - 0.5, 0.75, cz + sz, 12.5, 0.7, 0.8, navy,
			Enum.Material.Metal, 0, { name = "HotBoxSkidRail", collide = true, shadow = true, tex = "metal" })
	end
	for _, sx in ipairs({ -5.8, 4.8 }) do
		for _, sz in ipairs({ -2.6, 2.6 }) do
			box(m, cx + sx, 0.45, cz + sz, 1.5, 0.35, 1.5, C.black,
				Enum.Material.Rubber, 0, { name = "HotBoxFoot", query = false })
		end
	end
	-- boiler vessel: horizontal drum, end caps, insulation bands
	P(m, Vector3.new(9.5, 5.6, 5.6), CFrame.new(cx - 1.2, 4.6, cz - 0.6) * CFrame.Angles(0, 0, math.rad(90)),
		red, Enum.Material.Metal, { name = "HotBoxVessel", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "metal" })
	for _, sx in ipairs({ -5.9, 3.5 }) do
		P(m, Vector3.new(1.4, 5.2, 5.2), CFrame.new(cx + sx, 4.6, cz - 0.6),
			Color3.fromRGB(232, 238, 244), Enum.Material.Metal,
			{ name = "HotBoxEndCap", shape = Enum.PartType.Ball, query = false })
	end
	for i = 0, 3 do
		P(m, Vector3.new(0.55, 5.85, 5.85),
			CFrame.new(cx - 4.6 + i * 2.3, 4.6, cz - 0.6) * CFrame.Angles(0, 0, math.rad(90)),
			navy, Enum.Material.Metal, { name = "HotBoxBand", shape = Enum.PartType.Cylinder, query = false })
	end
	-- saddle supports under the drum
	for _, sx in ipairs({ -4.2, 1.8 }) do
		box(m, cx + sx, 1.9, cz - 0.6, 1.1, 2.4, 4.6, teal,
			Enum.Material.Metal, 0, { name = "HotBoxSaddle", collide = true, shadow = true })
	end
	-- burner box on the east end: fan intake, fuel line, sight flame
	box(m, cx + 5.3, 3.6, cz - 0.6, 2.6, 4.6, 4.4, navy,
		Enum.Material.Metal, 0, { name = "HotBoxBurner", collide = true, shadow = true, tex = "metal" })
	P(m, Vector3.new(0.35, 2.6, 2.6), CFrame.new(cx + 6.7, 3.9, cz - 0.6) * CFrame.Angles(0, 0, math.rad(90)),
		C.black, Enum.Material.Metal, { name = "HotBoxFanIntake", shape = Enum.PartType.Cylinder, query = false })
	for _, off in ipairs({ -0.75, 0, 0.75 }) do
		box(m, cx + 6.9, 3.9, cz - 0.6 + off, 0.12, 2.3, 0.22, C.metal,
			Enum.Material.Metal, 0, { name = "HotBoxFanGrille", query = false })
		box(m, cx + 6.9, 3.9 + off, cz - 0.6, 0.12, 0.22, 2.3, C.metal,
			Enum.Material.Metal, 0, { name = "HotBoxFanGrille", query = false })
	end
	P(m, Vector3.new(0.9, 0.9, 0.9), CFrame.new(cx + 5.3, 5.6, cz + 1.75),
		Color3.fromRGB(255, 170, 40), Enum.Material.Neon,
		{ name = "HotBoxFlameSight", shape = Enum.PartType.Ball, query = false })
	-- exhaust stack with heat bands + rain cap
	P(m, Vector3.new(1.5, 4.6, 1.5), CFrame.new(cx - 4.4, 9.2, cz - 0.6),
		C.metal, Enum.Material.Metal, { name = "HotBoxStack", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	for i = 0, 2 do
		P(m, Vector3.new(1.75, 0.4, 1.75), CFrame.new(cx - 4.4, 7.9 + i * 1.3, cz - 0.6),
			orange, Enum.Material.Metal, { name = "HotBoxStackBand", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(2.5, 1.1, 2.5), CFrame.new(cx - 4.4, 11.9, cz - 0.6),
		navy, Enum.Material.Metal, { name = "HotBoxRainCap", mesh = "cone", query = false })
	-- pressure gauge on the path-facing side: bezel, face, needle, ticks
	P(m, Vector3.new(1.9, 1.9, 0.35), CFrame.new(cx - 1.2, 5.6, cz + 2.35) * CFrame.Angles(math.rad(90), 0, 0),
		navy, Enum.Material.Metal, { name = "HotBoxGaugeBezel", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.55, 1.55, 0.4), CFrame.new(cx - 1.2, 5.6, cz + 2.38) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic,
		{ name = "HotBoxGaugeFace", shape = Enum.PartType.Cylinder, query = false, noJitter = true })
	P(m, Vector3.new(0.14, 0.8, 0.08),
		CFrame.new(cx - 0.95, 5.85, cz + 2.62) * CFrame.Angles(0, 0, math.rad(-35)),
		red, Enum.Material.SmoothPlastic, { name = "HotBoxGaugeNeedle", query = false })
	for i = 0, 4 do
		local a = math.rad(-60 + i * 30)
		box(m, cx - 1.2 + math.sin(a) * 0.62, 5.6 + math.cos(a) * 0.62, cz + 2.6,
			0.12, 0.22, 0.08, navy, Enum.Material.SmoothPlastic, 0,
			{ name = "HotBoxGaugeTick", query = false })
	end
	-- sight tube with hot-water level + guard rods
	P(m, Vector3.new(0.42, 3.4, 0.42), CFrame.new(cx + 2.9, 4.4, cz + 2.2),
		Color3.fromRGB(190, 230, 245), Enum.Material.Glass,
		{ name = "HotBoxSightTube", shape = Enum.PartType.Cylinder, query = false, transp = 0.3 })
	P(m, Vector3.new(0.3, 2.2, 0.3), CFrame.new(cx + 2.9, 3.8, cz + 2.2),
		Color3.fromRGB(255, 150, 60), Enum.Material.SmoothPlastic,
		{ name = "HotBoxSightLevel", shape = Enum.PartType.Cylinder, query = false, transp = 0.15 })
	for _, sx in ipairs({ -0.45, 0.45 }) do
		P(m, Vector3.new(0.14, 3.7, 0.14), CFrame.new(cx + 2.9 + sx, 4.4, cz + 2.35),
			C.metal, Enum.Material.Metal, { name = "HotBoxSightGuard", shape = Enum.PartType.Cylinder, query = false })
	end
	-- inlet (cold, teal) + outlet (hot, red) pipes with valve wheels
	for _, spec in ipairs({ { -5.2, teal }, { 2.2, red } }) do
		P(m, Vector3.new(0.55, 3.4, 0.55), CFrame.new(cx + spec[1], 2.4, cz + 3.4),
			spec[2], Enum.Material.Metal, { name = "HotBoxPipe", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(0.55, 0.55, 2.6), CFrame.new(cx + spec[1], 4.0, cz + 2.2) * CFrame.Angles(math.rad(90), 0, 0),
			spec[2], Enum.Material.Metal, { name = "HotBoxPipeElbow", shape = Enum.PartType.Cylinder, query = false })
		P(m, Vector3.new(1.25, 0.24, 1.25), CFrame.new(cx + spec[1], 3.35, cz + 3.95) * CFrame.Angles(math.rad(90), 0, 0),
			Color3.fromRGB(60, 190, 90), Enum.Material.Metal,
			{ name = "HotBoxValveWheel", shape = Enum.PartType.Cylinder, query = false })
	end
	-- diesel tank west end: shell, cap, fuel gauge, feed line to burner
	P(m, Vector3.new(3.0, 3.6, 3.0), CFrame.new(cx - 6.3, 2.9, cz + 3.1),
		Color3.fromRGB(250, 190, 60), Enum.Material.Metal,
		{ name = "HotBoxFuelTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(3.15, 0.4, 3.15), CFrame.new(cx - 6.3, 4.15, cz + 3.1),
		navy, Enum.Material.Metal, { name = "HotBoxFuelBand", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.9, 0.6, 0.9), CFrame.new(cx - 6.3, 5.0, cz + 3.1),
		red, Enum.Material.SmoothPlastic, { name = "HotBoxFuelCap", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 3 do
		local t = i / 3
		P(m, Vector3.new(0.3, 0.3, 3.4),
			CFrame.new(cx - 4.6 + t * 8.6, 1.35 - math.sin(t * math.pi) * 0.35, cz + 2.9 - t * 1.6)
				* CFrame.Angles(0, math.rad(78), 0),
			C.black, Enum.Material.Rubber, { name = "HotBoxFuelLine", shape = Enum.PartType.Cylinder, query = false })
	end
	-- control box: lamps, screen, cable down to the burner
	box(m, cx + 5.3, 6.9, cz + 1.9, 2.2, 2.4, 0.7, teal,
		Enum.Material.Metal, 0, { name = "HotBoxControlBox", query = false, shadow = true })
	box(m, cx + 5.3, 7.35, cz + 2.3, 1.5, 0.95, 0.1, Color3.fromRGB(40, 220, 200),
		Enum.Material.Neon, 0, { name = "HotBoxScreen", query = false })
	for i, col in ipairs({ Color3.fromRGB(60, 220, 90), Color3.fromRGB(255, 190, 50), red }) do
		P(m, Vector3.new(0.42, 0.42, 0.42), CFrame.new(cx + 4.65 + (i - 1) * 0.65, 6.35, cz + 2.3),
			col, Enum.Material.Neon, { name = "HotBoxLamp", shape = Enum.PartType.Ball, query = false })
	end
	P(m, Vector3.new(0.22, 2.6, 0.22), CFrame.new(cx + 5.9, 5.2, cz + 1.9) * CFrame.Angles(math.rad(12), 0, 0),
		C.black, Enum.Material.Rubber, { name = "HotBoxCable", shape = Enum.PartType.Cylinder, query = false })
	-- coiled hot hose on a side hook + docked wand
	for i = 0, 2 do
		P(m, Vector3.new(0.4, 3.1 - i * 0.45, 3.1 - i * 0.45),
			CFrame.new(cx - 3.4, 3.6, cz + 3.15 + i * 0.42) * CFrame.Angles(math.rad(90), 0, 0),
			i % 2 == 0 and Color3.fromRGB(30, 34, 40) or Color3.fromRGB(52, 58, 68),
			Enum.Material.Rubber, { name = "HotBoxHoseCoil", shape = Enum.PartType.Cylinder, query = false })
	end
	P(m, Vector3.new(0.28, 4.2, 0.28), CFrame.new(cx + 6.9, 3.4, cz + 3.3) * CFrame.Angles(math.rad(10), 0, math.rad(-8)),
		orange, Enum.Material.Metal, { name = "HotBoxWand", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.5, 0.8, 0.5), CFrame.new(cx + 7.25, 5.6, cz + 3.0),
		C.black, Enum.Material.SmoothPlastic, { name = "HotBoxWandTip", shape = Enum.PartType.Cylinder, query = false })
	-- drip tray + drain grate under the valves
	box(m, cx - 1.5, 0.5, cz + 4.3, 9.5, 0.35, 1.9, navy,
		Enum.Material.Metal, 0, { name = "HotBoxDripTray", collide = true })
	for i = 0, 6 do
		box(m, cx - 5.4 + i * 1.3, 0.72, cz + 4.3, 0.5, 0.08, 1.6,
			Color3.fromRGB(52, 56, 64), Enum.Material.Metal, 0,
			{ name = "HotBoxDrainSlat", query = false })
	end
	-- lifting eyes on the drum top
	for _, sx in ipairs({ -3.6, 1.2 }) do
		P(m, Vector3.new(0.3, 1.15, 1.15), CFrame.new(cx + sx, 7.9, cz - 0.6) * CFrame.Angles(0, 0, math.rad(90)),
			navy, Enum.Material.Metal, { name = "HotBoxLiftEye", shape = Enum.PartType.Cylinder, query = false })
	end
end
CONFIG.buildHotBoxBoiler()

-- PW round 9 modeled detail: generator skid on the open east lawn
-- (94,0) -- the power plant for the pump skids, between the two
-- sidewalks (z=+-18). Corridor-clear by dump math: pad x[86,102]
-- z[-6,6]; nearest ground props are the sidewalk slabs (edges
-- z=+-14.75, ~9 clear) and the (105,17) streetlight (~12 clear);
-- spawn->shop path x=0 and every shop/truck lane are far west.
-- Deliberately lean (~42 parts; hub count is creeping, perf watch)
-- -- silhouette + colour blocks over micro-detail. No sign/board;
-- collide on pad/canopy/fuel tank only, decor query=false.
-- Hero hook: Hero_GeneratorSkid replaces the part-built skid.
function CONFIG.buildGeneratorSkid() -- on CONFIG: 200-local cap
	local m = model(worldRoot, "GeneratorSkid")
	local cx, cz = 72, -68
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	local yellow = Color3.fromRGB(250, 190, 60)
	box(m, cx, 0.16, cz, 16, 0.32, 12, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "GenPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx - 7.6, 0.36, cz, 0.7, 0.1, 12, orange,
		Enum.Material.SmoothPlastic, 0, { name = "GenPadStripe", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_GeneratorSkid")
	if hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 14, math.rad(-90)) then return end
	-- skid rails + feet
	for _, sz in ipairs({ -2.4, 2.4 }) do
		box(m, cx - 0.5, 0.7, cz + sz, 12, 0.7, 0.8, navy,
			Enum.Material.Metal, 0, { name = "GenSkidRail", collide = true, shadow = true, tex = "metal" })
	end
	for _, sx in ipairs({ -5.6, 4.6 }) do
		for _, sz in ipairs({ -2.4, 2.4 }) do
			box(m, cx + sx, 0.42, cz + sz, 1.5, 0.35, 1.5, C.black,
				Enum.Material.Rubber, 0, { name = "GenFoot", query = false })
		end
	end
	-- sound canopy: teal shell, roof lip, louvered west intake
	box(m, cx - 1.5, 4.3, cz, 8.6, 6.4, 6.2, teal,
		Enum.Material.Metal, 0, { name = "GenCanopy", collide = true, shadow = true, tex = "metal" })
	box(m, cx - 1.5, 7.75, cz, 9.4, 0.5, 7.0, navy,
		Enum.Material.Metal, 0, { name = "GenRoofLip", query = false, shadow = true })
	for i = 0, 4 do
		box(m, cx - 5.95, 2.6 + i * 0.85, cz, 0.18, 0.5, 4.6, navy,
			Enum.Material.Metal, 0, { name = "GenLouver", query = false })
	end
	-- side service doors (path-facing south): seams + handles + vents
	for _, sx in ipairs({ -3.6, 0.6 }) do
		box(m, cx + sx, 4.1, cz + 3.16, 3.6, 5.4, 0.14, Color3.fromRGB(0, 128, 138),
			Enum.Material.Metal, 0, { name = "GenDoor", query = false })
		P(m, Vector3.new(0.22, 1.1, 0.22), CFrame.new(cx + sx + 1.35, 4.1, cz + 3.45),
			C.black, Enum.Material.Metal, { name = "GenDoorHandle", shape = Enum.PartType.Cylinder, query = false })
	end
	for i = 0, 2 do
		box(m, cx - 3.6, 6.3 - i * 0.55, cz + 3.28, 2.8, 0.3, 0.1, navy,
			Enum.Material.Metal, 0, { name = "GenDoorVent", query = false })
	end
	-- control panel on the south-east corner: screen + lamps + stop
	box(m, cx + 2.9, 5.2, cz + 3.2, 1.9, 2.6, 0.5, navy,
		Enum.Material.Metal, 0, { name = "GenControlBox", query = false, shadow = true })
	box(m, cx + 2.9, 5.85, cz + 3.5, 1.3, 0.9, 0.1, Color3.fromRGB(40, 220, 200),
		Enum.Material.Neon, 0, { name = "GenScreen", query = false })
	for i, col in ipairs({ Color3.fromRGB(60, 220, 90), yellow }) do
		P(m, Vector3.new(0.4, 0.4, 0.4), CFrame.new(cx + 2.5 + (i - 1) * 0.8, 4.95, cz + 3.5),
			col, Enum.Material.Neon, { name = "GenLamp", shape = Enum.PartType.Ball, query = false })
	end
	P(m, Vector3.new(0.62, 0.35, 0.62), CFrame.new(cx + 2.9, 4.25, cz + 3.55) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(214, 48, 40), Enum.Material.SmoothPlastic,
		{ name = "GenStopButton", shape = Enum.PartType.Cylinder, query = false })
	-- exhaust stack + muffler + rain cap on the roof
	P(m, Vector3.new(1.7, 2.6, 1.7), CFrame.new(cx - 4.2, 9.0, cz - 1.2) * CFrame.Angles(0, 0, math.rad(90)),
		C.metal, Enum.Material.Metal, { name = "GenMuffler", shape = Enum.PartType.Cylinder, query = false, shadow = true })
	P(m, Vector3.new(0.85, 3.2, 0.85), CFrame.new(cx - 2.6, 9.6, cz - 1.2),
		C.black, Enum.Material.Metal, { name = "GenStack", shape = Enum.PartType.Cylinder, collide = true, shadow = true })
	P(m, Vector3.new(1.7, 0.9, 1.7), CFrame.new(cx - 2.6, 11.5, cz - 1.2),
		orange, Enum.Material.Metal, { name = "GenRainCap", mesh = "cone", query = false })
	-- radiator fan grille on the east end: ring + hub + blades
	P(m, Vector3.new(0.35, 4.6, 4.6), CFrame.new(cx + 2.95, 4.3, cz) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "GenFanRing", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.5, 1.1, 1.1), CFrame.new(cx + 3.05, 4.3, cz) * CFrame.Angles(0, 0, math.rad(90)),
		orange, Enum.Material.Metal, { name = "GenFanHub", shape = Enum.PartType.Cylinder, query = false })
	for i = 0, 3 do
		local a = math.rad(45 + i * 90)
		box(m, cx + 3.0, 4.3 + math.sin(a) * 1.35, cz + math.cos(a) * 1.35,
			0.16, 1.9, 0.7, Color3.fromRGB(52, 58, 68),
			Enum.Material.Metal, 0, { name = "GenFanBlade", query = false })
	end
	-- belly fuel tank east end + cap + gauge + feed line into canopy
	P(m, Vector3.new(3.2, 4.2, 3.2), CFrame.new(cx + 5.6, 3.1, cz + 1.4),
		yellow, Enum.Material.Metal, { name = "GenFuelTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "metal" })
	P(m, Vector3.new(3.35, 0.4, 3.35), CFrame.new(cx + 5.6, 4.5, cz + 1.4),
		navy, Enum.Material.Metal, { name = "GenFuelBand", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.9, 0.6, 0.9), CFrame.new(cx + 5.6, 5.45, cz + 1.4),
		Color3.fromRGB(214, 48, 40), Enum.Material.SmoothPlastic,
		{ name = "GenFuelCap", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.3, 0.3, 3.2), CFrame.new(cx + 4.1, 1.5, cz + 1.4) * CFrame.Angles(math.rad(90), 0, 0),
		C.black, Enum.Material.Rubber, { name = "GenFuelLine", shape = Enum.PartType.Cylinder, query = false })
	-- power cable leaving west across the pad toward the pump skids
	for i = 0, 2 do
		P(m, Vector3.new(0.34, 3.4, 0.34),
			CFrame.new(cx - 6.4 - i * 0.2, 0.55, cz - 2.2 + i * 1.1) * CFrame.Angles(0, math.rad(90), math.rad(90)),
			i == 1 and orange or C.black, Enum.Material.Rubber,
			{ name = "GenCable", shape = Enum.PartType.Cylinder, query = false })
	end
	-- lifting eye on the roof
	P(m, Vector3.new(0.3, 1.15, 1.15), CFrame.new(cx - 1.5, 8.55, cz + 1.6) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "GenLiftEye", shape = Enum.PartType.Cylinder, query = false })
end
CONFIG.buildGeneratorSkid()

-- PW round 10 modeled detail: air-compressor skid on the open
-- west street end (-96,0), mirroring the generator east -- the
-- west end was bare road/lawn in the hub read. Corridor-clear by
-- dump math: pad x[-103,-89] z[-5.5,5.5]; bike-kid lane z=-8.6
-- ends x=-85, walker lanes z=16.8/18 and jogger z=-18, hedge
-- x=-114, nozzle rig pad x[-79,-65] z[23,33] -- every lane and
-- the spawn->shop path (x=0) stay clear. Lean on purpose (hub
-- count creeping): one big receiver tank + pump/motor blocks,
-- silhouette over micro-detail, no sign/board, collide on pad/
-- tank/motor only, decor query=false.
-- Hero hook: Hero_AirCompressor replaces the part-built skid.
function CONFIG.buildAirCompressorSkid() -- on CONFIG: 200-local cap
	local m = model(worldRoot, "AirCompressorSkid")
	local cx, cz = 156, -100
	local teal = Color3.fromRGB(0, 150, 160)
	local navy = Color3.fromRGB(20, 60, 110)
	local orange = Color3.fromRGB(255, 122, 26)
	box(m, cx, 0.16, cz, 14, 0.32, 11, Color3.fromRGB(172, 176, 182),
		Enum.Material.Concrete, 0, { name = "CompPad", collide = true, tex = "concrete", texFaces = "Top" })
	box(m, cx + 6.6, 0.36, cz, 0.7, 0.1, 11, orange,
		Enum.Material.SmoothPlastic, 0, { name = "CompPadStripe", query = false })
	local hero = CONFIG.cloneHeroModel("Hero_AirCompressor")
	if hero and CONFIG.placeHeroModel(hero, m, cx, 0.35, cz, 13, math.rad(-90)) then return end
	-- skid rails + tank saddles
	for _, sz in ipairs({ -2.2, 2.2 }) do
		box(m, cx, 0.65, cz + sz, 11, 0.65, 0.8, navy,
			Enum.Material.Metal, 0, { name = "CompSkidRail", collide = true, shadow = true, tex = "metal" })
	end
	for _, sx in ipairs({ -3.4, 3.4 }) do
		box(m, cx + sx, 1.35, cz, 1.1, 1.5, 4.6, navy,
			Enum.Material.Metal, 0, { name = "CompSaddle", query = false })
	end
	-- receiver tank: one big orange cylinder along X + navy bands
	P(m, Vector3.new(9.6, 3.7, 3.7), CFrame.new(cx, 3.1, cz) * CFrame.Angles(0, 0, math.rad(90)),
		orange, Enum.Material.Metal, { name = "CompTank", shape = Enum.PartType.Cylinder, collide = true, shadow = true, tex = "metal" })
	for _, sx in ipairs({ -3.4, 3.4 }) do
		P(m, Vector3.new(0.55, 3.9, 3.9), CFrame.new(cx + sx, 3.1, cz) * CFrame.Angles(0, 0, math.rad(90)),
			navy, Enum.Material.Metal, { name = "CompTankBand", shape = Enum.PartType.Cylinder, query = false })
	end
	-- top plate + teal motor block with cooling fins + end bell
	box(m, cx - 0.6, 5.15, cz, 8.2, 0.4, 4.4, navy,
		Enum.Material.Metal, 0, { name = "CompTopPlate", query = false, shadow = true })
	box(m, cx - 2.9, 6.6, cz - 0.7, 3.8, 2.6, 2.9, teal,
		Enum.Material.Metal, 0, { name = "CompMotor", collide = true, shadow = true, tex = "metal" })
	for i = 0, 2 do
		box(m, cx - 4.2 + i * 1.3, 6.6, cz + 0.85, 0.35, 2.2, 0.35, navy,
			Enum.Material.Metal, 0, { name = "CompMotorFin", query = false })
	end
	P(m, Vector3.new(1.1, 2.2, 2.2), CFrame.new(cx - 5.2, 6.6, cz - 0.7) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "CompMotorBell", shape = Enum.PartType.Cylinder, query = false })
	-- pump head east of the motor: block, twin angled cylinders,
	-- flywheel ring + hub facing the hub (the read from spawn side)
	box(m, cx + 1.8, 6.3, cz - 0.7, 2.6, 2.1, 2.7, navy,
		Enum.Material.Metal, 0, { name = "CompPump", collide = true, shadow = true, tex = "metal" })
	for _, sz in ipairs({ -1.5, 0.1 }) do
		P(m, Vector3.new(1.15, 2.3, 1.15),
			CFrame.new(cx + 1.8, 7.9, cz + sz) * CFrame.Angles(math.rad(sz < -0.7 and -24 or 24), 0, 0),
			teal, Enum.Material.Metal, { name = "CompPumpCylinder", shape = Enum.PartType.Cylinder, query = false, shadow = true })
	end
	P(m, Vector3.new(0.4, 3.5, 3.5), CFrame.new(cx + 3.5, 6.3, cz - 0.7) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(214, 48, 40), Enum.Material.Metal, { name = "CompFlywheel", shape = Enum.PartType.Cylinder, query = false, shadow = true })
	P(m, Vector3.new(0.55, 1.0, 1.0), CFrame.new(cx + 3.6, 6.3, cz - 0.7) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "CompFlywheelHub", shape = Enum.PartType.Cylinder, query = false })
	-- control box + gauge on the south face (walker-lane read)
	box(m, cx + 0.4, 4.6, cz + 2.15, 2.2, 2.8, 0.55, navy,
		Enum.Material.Metal, 0, { name = "CompControlBox", query = false, shadow = true })
	box(m, cx + 0.4, 5.35, cz + 2.48, 1.4, 0.95, 0.1, Color3.fromRGB(40, 220, 200),
		Enum.Material.Neon, 0, { name = "CompScreen", query = false })
	P(m, Vector3.new(0.45, 0.45, 0.45), CFrame.new(cx + 0.4, 4.35, cz + 2.5),
		Color3.fromRGB(60, 220, 90), Enum.Material.Neon, { name = "CompLamp", shape = Enum.PartType.Ball, query = false })
	P(m, Vector3.new(1.5, 0.4, 1.5), CFrame.new(cx + 3.3, 4.9, cz + 1.9) * CFrame.Angles(math.rad(90), 0, 0),
		navy, Enum.Material.Metal, { name = "CompGaugeBezel", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(1.22, 0.44, 1.22), CFrame.new(cx + 3.3, 4.9, cz + 1.95) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(248, 250, 252), Enum.Material.SmoothPlastic, { name = "CompGaugeFace", shape = Enum.PartType.Cylinder, query = false, noJitter = true })
	box(m, cx + 3.3, 5.15, cz + 2.2, 0.14, 0.8, 0.1, Color3.fromRGB(220, 60, 50),
		Enum.Material.SmoothPlastic, 0, { name = "CompGaugeNeedle", query = false })
	-- outlet pipe + valve wheel + coiled air hose + drain valve
	P(m, Vector3.new(0.42, 0.42, 3.4), CFrame.new(cx + 4.9, 2.2, cz + 1.6) * CFrame.Angles(math.rad(90), 0, 0),
		C.metal, Enum.Material.Metal, { name = "CompOutletPipe", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.32, 1.3, 1.3), CFrame.new(cx + 4.9, 3.15, cz + 2.6) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(214, 48, 40), Enum.Material.Metal, { name = "CompValveWheel", shape = Enum.PartType.Cylinder, query = false })
	P(m, Vector3.new(0.5, 2.7, 2.7), CFrame.new(cx - 5.6, 2.1, cz + 2.9) * CFrame.Angles(math.rad(90), 0, 0),
		Color3.fromRGB(250, 190, 60), Enum.Material.Rubber, { name = "CompHoseCoil", shape = Enum.PartType.Cylinder, query = false, shadow = true })
	P(m, Vector3.new(0.34, 1.1, 0.34), CFrame.new(cx, 0.95, cz + 1.9),
		C.metal, Enum.Material.Metal, { name = "CompDrainValve", shape = Enum.PartType.Cylinder, query = false })
	-- lifting eye on the top plate
	P(m, Vector3.new(0.3, 1.1, 1.1), CFrame.new(cx - 0.6, 5.9, cz + 1.6) * CFrame.Angles(0, 0, math.rad(90)),
		navy, Enum.Material.Metal, { name = "CompLiftEye", shape = Enum.PartType.Cylinder, query = false })
end
CONFIG.buildAirCompressorSkid()

---------------------------------------------------------------- STARTUP STATS
-- SITESTATS: build each template once in a scratch slot, report its
-- site dims + part count (geometry + dirt + dressing + homeowner),
-- then tear it down. Teardown must return part/refill/NPC counts to
-- the hub baseline -- printed below so QA can verify no leaks.
local hubPartCount = partCount
local hubRefillCount = #refillPoints
local hubNpcCount = #npcs
print(string.format("HUBSTATS dims=%dx%d parts=%d refill=%d npcs=%d",
	HUB_W, HUB_D, hubPartCount, hubRefillCount, hubNpcCount))
for _, template in ipairs(jobOrder) do
	local slot = allocSlot()
	local instance = buildSiteInstance(nil, template, slot)
	print(string.format("SITESTATS %s dims=%dx%d parts=%d dirt=%d slot=%d",
		template.id, instance.siteW, instance.siteD,
		instance.partCountSite, template.dirtTotal, slot))
	teardownInstance(instance)
end
print(string.format("[PressureWashV6] hub built: %d parts (baseline %d), %d jobs, %d refill points (baseline %d), %d npcs (baseline %d), %d active sites",
	partCount, hubPartCount, #jobOrder, #refillPoints, hubRefillCount,
	#npcs, hubNpcCount, #activeInstances))
