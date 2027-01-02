--!nonstrict
--[[
	Trash Cleanup Simulator -- SERVER (single Script, ServerScriptService)
	Hub depot (~520x420) + PRIVATE job sites thousands of studs away.
	Unique verb: GRABBER AIM. Click DIRECTLY on one piece of trash with
	the mouse (raycast through the mouse, generous radius, hover
	highlight) to claw-grab that detailed
	trash item at a time, carry it in the claw (heavy items drag behind
	you on a strap), and click-deposit it into the CORRECT sorting bin
	(recycle / trash / compost / hazard). Wrong bin rejects the item and
	costs sorting accuracy, which prices the pay. Walking over trash
	does nothing. Hidden trash sits under bushes/benches; a magnet
	upgrade pulls small metal to the claw; every BIG site ends with a
	compactor-truck finale (load the bagged piles, pull the lever,
	watch the ram crush them).

	Mixed tiers: QUICK lot/playground (~4-8 min) + BIG park/street/
	beach/alley/festival (~34-42 min starter). Either tier removable
	via CONFIG.EnabledTiers. Save/resume exact (collected indices +
	accuracy + finale loads). Two players on the same job get fully
	independent sites. No uploaded textures, no external asset IDs:
	parts, materials, SurfaceGuis, procedural shade/speckle only.

	Remotes (ReplicatedStorage/Remotes):
  GrabAttempt(hitPos, itemIndex?)  mouse-click grab that exact item
  DepositAttempt(hitPos, binCat?)  mouse-click deposit into that bin
  OpenPanel("jobs"|"shop") server -> client (tab / hold-E kiosk)
  DropCarried() / TakeJob(id) / FinishJob() / LeaveJob()
	  BuyUpgrade(id) / PullCompactor() / Ping() (forces StateUpdate)
	  StateUpdate(table) / Toast(string) server -> client
  DriveInput(throttle, steer, action?, brake?)  hub crew truck (round 5)
	  CoopInvite(targetName) / CoopRespond(accept) / CoopCancel() /
    CoopLeave() / CoopItemBatch(batch)
	    co-op shared-site item sync, CONFIG.Coop.Enabled OFF by default.
    Round 7: real roster picker (named target required), decline +
    pair cooldown, 45s expiry sweep, cancel, leave-crew.
	  PrestigeRequest("confirm")  rebirth at level cap gate (round 6)
	Round 6: passenger seat + auto-return on the crew truck, co-op
	claim-race hardening, prestige + daily/weekly contracts, seasonal
	Park Cleanup Day framework (flag OFF), detail waves.
]]

---------------------------------------------------------------- CONFIG
local CONFIG = {
	EnabledTiers = { big = true, quick = true },
	DataStoreName = "TrashCleanupV1",
	SaveVersion = 1,
	AutosaveInterval = 120,
	FinishMinPct = 80,        -- can finish here; full pay needs ~100 + finale (big)
	FinaleAtPct = 88,         -- compactor truck finale unlocks (big only)
	FinaleLoads = 8,
	BaseWalkSpeed = 16,
	GrabCooldown = 0.18,
	MaxNPCs = 24,            -- perf cap: hub crew + one host per live site
	MaxInteriorLights = 3,   -- sorting-hall PointLights (Future lighting cost)
	MaxOfficeLights = 2,     -- dispatch-office PointLights (wave 2 interior)
	MaxConcurrentBigSites = 8, -- wave 4 perf cap: BIG sites ~3.4-4.8k parts each (round-9 sampled);
	                         -- beyond this, BIG takes queue FIFO (QUICK always allowed)
	MaxBigQueue = 16,        -- queue bound; beyond it, toast to run QUICK meanwhile
	-- Round 5 co-op (COOP-DESIGN pattern): shared private site, item
	-- claimed/sorted relay, equal pay split. OFF by default; solo is
	-- byte-for-byte the old flow. Workspace attribute CoopEnabled=true
	-- overrides (harness + Bobby playtest switch).
	Coop = { Enabled = false, PaySplit = "equal", MaxCrew = 2,
		InviteExpireSeconds = 45, InviteCooldown = 5, DeclineCooldown = 20 },
	-- Round 6 vehicle: passenger seat + auto-return defaults (queued
	-- for Bobby). Auto-return only fires empty + parked far from bay.
	Vehicle = { PassengerEnabled = true, AutoReturnEnabled = true,
		AutoReturnSeconds = 120, AutoReturnMinDist = 18 },
	-- Round 6 progression. Prestige: level 20 gate, resets level/XP
	-- only, +2% pay per prestige (cap 10 = +20%). Contracts: daily
	-- (3 jobs, +300) / weekly (12 jobs, +1500), UTC periods, claimed
	-- once per period. Seasonal Spring Cleanup - Earth Week ships OFF.
	Progression = { PrestigeEnabled = true, PrestigeLevel = 20,
		PrestigeMax = 10, PrestigePayPer = 0.02, ContractsEnabled = true,
		SeasonalEnabled = false, SeasonalName = "Spring Cleanup - Earth Week",
		SeasonalPartCap = 300 },
	-- Round 8. Second season ships OFF like the first (independent
	-- toggle: Workspace attribute Seasonal2Enabled). Day/night and
	-- drizzle ship OFF: the shipped look stays the readable afternoon;
	-- attributes DayNightEnabled / WeatherEnabled flip them live.
	-- Day/night never goes fully dark (clock clamped 6.2-19.8, ambient
	-- floor) and work lights come on at dusk. Weather is visual-only,
	-- rendered client-side around the camera, part-capped.
	SecondSeason = { Enabled = false,
		Name = "Autumn Cleanup - Harvest Week", PartCap = 300 },
	DayNight = { Enabled = false, CycleMinutes = 16,
		MinClock = 6.2, MaxClock = 19.8 },
	Weather = { Enabled = false, Kind = "drizzle", ClientPartCap = 110 },
	TrophyHall = { PartCap = 420 },
}
local CATEGORIES = { "recycle", "trash", "compost", "hazard" }
-- Round 8 accessibility: every category carries a letter + a shape
-- name + label text, so sorting never depends on color alone.
-- recycle = R/triangle, trash = T/square, compost = C/leaf,
-- hazard = !/diamond. Bins get matching 3D shape badges.
local CAT_INFO = {
	recycle = { label = "RECYCLE", symbol = "R", shape = "triangle", color = Color3.fromRGB(46, 110, 160), dark = Color3.fromRGB(30, 74, 110) },
	trash   = { label = "TRASH",   symbol = "T", shape = "square",   color = Color3.fromRGB(84, 88, 92),   dark = Color3.fromRGB(56, 59, 63) },
	compost = { label = "COMPOST", symbol = "C", shape = "leaf",     color = Color3.fromRGB(74, 122, 62),  dark = Color3.fromRGB(50, 86, 42) },
	hazard  = { label = "HAZARD",  symbol = "!", shape = "diamond",  color = Color3.fromRGB(176, 92, 40),  dark = Color3.fromRGB(128, 64, 28) },
}
local function catTag(cat) -- "R-triangle RECYCLE" for text surfaces
	local i = CAT_INFO[cat]
	return i and (i.symbol .. "-" .. i.shape .. " " .. i.label) or string.upper(tostring(cat))
end
-- Upgrades: reach (claw length), boots (walk speed), magnet (pulls small
-- metal), scanner (reveals hidden + correct-bin hint), strength (heavy
-- drag penalty shrinks, grab heavy faster).
local UPGRADES = {
	reach    = { label = "Longer Grabber", prices = { 50, 900, 2200 }, values = { [0] = 16, 20, 25, 31 }, blurb = "Grab from farther away" }, -- crewB first-buy: starter-priced, reach 16->20 visible
	boots    = { label = "Work Boots",     prices = { 300, 1000, 2400 }, values = { [0] = 16, 17.5, 19, 20.5 }, blurb = "Walk faster, even loaded" },
	magnet   = { label = "Magnet Claw",    prices = { 1200, 3200 }, values = { [0] = 0, 7, 12 }, blurb = "Small metal flies to the claw" },
	scanner  = { label = "Litter Scanner", prices = { 800, 2400 }, values = { [0] = 0, 26, 60 }, blurb = "Reveals hidden trash + sorting hint" },
	strength = { label = "Grip Strength",  prices = { 500, 1500, 3600 }, values = { [0] = 0.55, 0.68, 0.8, 0.92 }, blurb = "Drag heavy junk at near-full speed" },
	-- late-game coin sink (wave 3 economy): cosmetic claw polish tiers,
	-- escalating prices, no power. Total sink 77,500 coins.
	polish   = { label = "Golden Grabber Polish", prices = { 2500, 5000, 10000, 20000, 40000 }, values = { [0] = 0, 1, 2, 3, 4, 5 }, blurb = "Cosmetic: your claw shines gold. Pure depot flex" },
}
-- wave 3: steeper curve (was 60+40/lv: one QUICK job jumped to lv3
-- and level gates were meaningless). First QUICK (~175 XP) -> lv2.
local function xpForNext(level) return 90 + (level - 1) * 70 end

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
for _, name in ipairs({ "GrabAttempt", "DepositAttempt", "DropCarried", "TakeJob", "FinishJob",
	"LeaveJob", "BuyUpgrade", "PullCompactor", "Ping", "StateUpdate", "Toast", "GrabFX", "OpenPanel", "SetSoundPrefs", "WorkerAction",
	"DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "CoopLeave",
	"CoopItemBatch", "PrestigeRequest" }) do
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
local worldRoot = Instance.new("Folder"); worldRoot.Name = "TrashCleanupWorld"; worldRoot.Parent = Workspace
local world = worldRoot
local HUB_SPAWN = Vector3.new(0, 3.2, 62)
local HUB_BOARD = { x = -18, z = 44 }
local HUB_SHOP = { x = 34, z = 30 }
local playerData = {}
local toast, broadcastState, sendState, leaveSite, hostSay
local npcs = {}
local activeSites = {} -- player -> site table (co-op: two players, ONE site)
local bigQueue = {} -- wave 4 FIFO {player=, jobId=} waiting for a BIG slot
local function bigSiteCount() -- distinct sites: a co-op crew counts once
	local seen, n = {}, 0
	for _, st in pairs(activeSites) do
		if st.def.tier == "big" and not seen[st] then seen[st] = true; n += 1 end
	end
	return n
end
-- Round 5 registries (methods filled in below, after build helpers).
local vehicle = { list = {}, byPlayer = {}, hub = nil }
local coopInvites = {} -- target player -> { from=, site=, expires= }
local coopDeclines = {} -- target player -> { [inviter]=os.clock until }
local seasonalModel, seasonalParent = nil, nil -- round 7 decor toggle
-- Round 8 registry: second-season model, work-light heads (dusk),
-- day/night phase + NPC schedule speed, weather flag for state.
local R8 = { season2Model = nil, workLights = {}, clock = 15.7,
	phase = "day", npcSpeed = 1, dayNightOn = false, weatherOn = false,
	pollAt = 0, litApplied = nil, phaseApplied = nil }
local coopLeave -- fwd: shared-site leave/promote/finish (defined with actions)
local function coopEnabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("CoopEnabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Coop.Enabled == true
end
local function siteMembers(site)
	local out = {}
	if site and site.members then
		for m in pairs(site.members) do table.insert(out, m) end
	elseif site and site.player then
		out[1] = site.player
	end
	return out
end
local function coopSnapshotOf(site)
	local collected = {}
	for _, e in ipairs(site.items) do
		if e.state == "gone" then table.insert(collected, e.index) end
	end
	return { collected = collected, collectedCount = site.collectedCount,
		correct = site.correct, attempts = site.attempts,
		finaleDone = site.finaleDone, crushed = site.crushed == true,
		goldenClaimed = site.goldenClaimed == true }
end
local function coopInit(site)
	if site.coopLog then return end
	site.coopSeq, site.coopLog, site.coopPending = 0, {}, {}
	site.coopSnapshotSeq, site.coopCompactions = 0, 0
	site.coopSnapshot = coopSnapshotOf(site)
end
local function coopFlush(site)
	if not site.coopPending or #site.coopPending == 0 then return end
	local batch = site.coopPending
	site.coopPending = {}
	-- Round 6: fire only to players still on this site (a leaver who
	-- detached between relay and flush must not get crew events).
	for _, m in ipairs(siteMembers(site)) do
		local md = playerData[m]
		if md and md.site == site then R.CoopItemBatch:FireClient(m, batch) end
	end
end
-- Sequenced item-event relay. Entry: {seq, kind, index, cat, name,
-- collected, pctX10, finaleDone}. Identical batch to every member
-- (sender included, no local prediction), max 24, flush 0.12s/full.
-- Log bounded at 600 with snapshot compaction for late joiners.
local function coopRelay(site, kind, entry, actor)
	if not site or not coopEnabled() then return end
	coopInit(site)
	site.coopSeq += 1
	local pct = site.total > 0 and site.collectedCount / site.total * 100 or 0
	local ev = { site.coopSeq, kind, entry and entry.index or 0,
		entry and entry.cat or "", actor and actor.Name or "",
		site.collectedCount, math.floor(pct * 10 + 0.5), site.finaleDone }
	table.insert(site.coopLog, ev)
	table.insert(site.coopPending, ev)
	if #site.coopLog > 600 then
		site.coopSnapshot = coopSnapshotOf(site)
		site.coopSnapshotSeq = site.coopSeq
		site.coopLog = {}
		site.coopCompactions += 1
	end
	if #site.coopPending >= 24 then
		coopFlush(site)
	elseif not site.coopFlushQueued then
		site.coopFlushQueued = true
		task.delay(0.12, function()
			site.coopFlushQueued = false
			coopFlush(site)
		end)
	end
end
local function queuePosOf(player) for i, q in ipairs(bigQueue) do if q.player == player then return i end end; return nil end

---------------------------------------------------------------- BUILD HELPERS
local rng = Random.new(20261231)
local OFF = { x = 0, z = 0 }
local function setOff(x, z) OFF.x, OFF.z = x, z end
local TEXTURED = {}
for _, m in ipairs({ "Concrete", "Asphalt", "Brick", "Wood", "WoodPlanks", "Grass", "Slate",
	"Ground", "Sand", "Marble", "Fabric", "Metal", "Rubber", "Cobblestone", "Pebble" }) do
	TEXTURED[Enum.Material[m]] = true
end
-- P(parent,size,cf,color,material,opts) opts: name,transp,collide,query,shadow,
-- shape("Ball"|"Cylinder"|"Block"), wedge, corner, refl, noJitter
local function P(parent, size, cf, color, material, opts)
	opts = opts or {}
	if OFF.x ~= 0 or OFF.z ~= 0 then cf = CFrame.new(OFF.x, 0, OFF.z) * cf end
	local p = Instance.new(opts.wedge and "WedgePart" or opts.corner and "CornerWedgePart" or "Part")
	p.Name = opts.name or "Part"
	p.Size = size
	p.CFrame = cf
	if opts.shape then p.Shape = Enum.PartType[opts.shape] end
	local mat = material or Enum.Material.SmoothPlastic
	if not opts.noJitter and (TEXTURED[mat] or mat == Enum.Material.SmoothPlastic) then
		local pos = cf.Position
		local h = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719) * 43758.5453
		local f = (h - math.floor(h) - 0.5) * (TEXTURED[mat] and 0.17 or 0.08)
		color = Color3.new(math.clamp(color.R + f, 0, 1), math.clamp(color.G + f, 0, 1), math.clamp(color.B + f, 0, 1))
	end
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.CanCollide = opts.collide == true
	p.CanQuery = opts.query ~= false
	p.CanTouch = false
	p.CastShadow = opts.shadow ~= false and not opts.decor
	-- wave 4 client LOD: tag small/thin non-collide detail (speckle, tufts,
	-- mulch, joints, trim) so clients can hide it at distance per Detail
	-- setting. Gameplay cores (collide / Neon glow / near-invisible) excluded.
	local mx = math.max(size.X, size.Y, size.Z)
	local mn = math.min(size.X, size.Y, size.Z)
	if opts.decor or (opts.shadow == false and not p.CanCollide and mx <= 7 and mn <= 0.65
		and mat ~= Enum.Material.Neon and (opts.transp or 0) < 0.85) then
		p:SetAttribute("DecorLOD", true)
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
			[Enum.Material.Ground] = "dirt", [Enum.Material.Fabric] = "stucco",
			[Enum.Material.DiamondPlate] = "metal", [Enum.Material.CorrodedMetal] = "metal",
			[Enum.Material.Cobblestone] = "concrete", [Enum.Material.LeafyGrass] = "leaf",
		}
		local kind = kindByMat[mat]
		local dims = { size.X, size.Y, size.Z }
		table.sort(dims)
		local nm = p.Name
		if kind and not opts.wedge and not opts.corner and not opts.shape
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

	p.Transparency = opts.transp or 0
	p.Reflectance = opts.refl or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local function V(x, y, z) return Vector3.new(x, y, z) end
local function CF(x, y, z, ry) return CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0) end
local function box(parent, sx, sy, sz, x, y, z, color, mat, opts)
	opts = opts or {}; return P(parent, V(sx, sy, sz), CF(x, y, z, opts.ry), color, mat, opts)
end
-- cylinder: Roblox cylinder axis is X; lay it along dir by rotating.
local function cyl(parent, len, dia, x, y, z, color, mat, opts)
	opts = opts or {}; opts.shape = "Cylinder"
	local cf = CFrame.new(x, y, z) * CFrame.Angles(opts.rx or 0, opts.ry or 0, opts.rz or math.rad(90))
	return P(parent, V(len, dia, dia), cf, color, mat, opts)
end
local function post(parent, h, dia, x, y, z, color, mat, opts) -- vertical cylinder, y=center
	return cyl(parent, h, dia, x, y, z, color, mat, opts)
end
local function ball(parent, sx, sy, sz, x, y, z, color, mat, opts)
	opts = opts or {}; opts.shape = "Ball"
	return P(parent, V(sx, sy, sz), CF(x, y, z, opts.ry), color, mat, opts)
end
local function disc(parent, dia, thick, x, y, z, color, mat, opts)
	return post(parent, thick, dia, x, y, z, color, mat, opts)
end
local function wedge(parent, sx, sy, sz, x, y, z, color, mat, opts)
	opts = opts or {}; opts.wedge = true
	local cf = CFrame.new(x, y, z) * CFrame.Angles(opts.rx or 0, opts.ry or 0, opts.rz or 0)
	return P(parent, V(sx, sy, sz), cf, color, mat, opts)
end
-- beam between two points (wires, chains, rails, straps): thin cylinder
local function beam(parent, a, b, dia, color, mat, opts)
	opts = opts or {}; opts.shape = "Cylinder"
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	local cf = CFrame.lookAt(mid, b) * CFrame.Angles(0, math.rad(90), 0)
	return P(parent, V(len, dia, dia), cf, color, mat, opts)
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
CONFIG._heroFallbackLogged = {} -- crewB: orange warn spam -> white info, once per model/session
function CONFIG.heroFallbackInfo(name, why)
	local base = string.gsub(tostring(name or "hero"), "_v%d+$", "")
	if CONFIG._heroFallbackLogged[base] then return end
	CONFIG._heroFallbackLogged[base] = true
	print("[hero] " .. base .. " " .. tostring(why or "unavailable")
		.. " - part-built fallback in use (info only, once per session)")
end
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
	if ok and clone then return clone end
	CONFIG.heroFallbackInfo(name, "not in ServerStorage/MuseModels")
	return nil
end

-- Scale a hero clone so its longest bbox side is targetMax studs,
-- yaw it, sit its bbox bottom on baseY centred at (cx, cz), anchor
-- every part (display only: no collide/query, scripts stripped).
-- Returns the clone, or nil (clone destroyed) on any failure.
function CONFIG.placeHeroModel(clone, parent, cx, baseY, cz, targetMax, yawRad, opts)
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
		-- Non-uniform proportions (Bobby: truck size good but smashed
		-- rear / needs longer): opts.lengthStretch stretches ONLY the
		-- length axis (larger horizontal bbox axis) by that factor
		-- over the height/width fit, capped at opts.targetLength.
		-- Truck target box: 24 long x 9 high x 7.5 wide studs.
		local fx, fy, fz
		if opts and opts.lengthStretch then
			local lengthIsX = size.X >= size.Z
			local rawLen = lengthIsX and size.X or size.Z
			local rawWid = lengthIsX and size.Z or size.X
			local base = math.min((opts.targetHeight or 9) / math.max(size.Y, 0.001),
				(opts.targetWidth or 7.5) / math.max(rawWid, 0.001))
			base = math.clamp(base, 0.001, 1000)
			local lenF = math.clamp(math.min(base * opts.lengthStretch,
				(opts.targetLength or 24) / math.max(rawLen, 0.001)), 0.001, 1000)
			fy = base
			if lengthIsX then fx, fz = lenF, base else fx, fz = base, lenF end
		else
			local factor = math.clamp(targetMax / math.max(size.X, size.Y, size.Z, 0.001), 0.001, 1000)
			fx, fy, fz = factor, factor, factor
		end
		local rot = CFrame.Angles(0, yawRad or 0, 0)
		for _, p in ipairs(parts) do
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			local off = p.Position - center
			local scaledOff = Vector3.new(off.X * fx, off.Y * fy, off.Z * fz)
			local pos = center + rot:VectorToWorldSpace(scaledOff)
			-- map world-axis factors onto part-local axes (rotated parts)
			local cf = p.CFrame
			local function axisF(v)
				return math.sqrt((v.X * fx) ^ 2 + (v.Y * fy) ^ 2 + (v.Z * fz) ^ 2)
			end
			p.Size = Vector3.new(p.Size.X * axisF(cf.RightVector),
				p.Size.Y * axisF(cf.UpVector), p.Size.Z * axisF(cf.LookVector))
			p.CFrame = CFrame.new(pos) * rot * (p.CFrame - p.Position)
		end
		local lo2, hi2 = bbox()
		local delta = Vector3.new(cx - (lo2.X + hi2.X) / 2, baseY - lo2.Y, cz - (lo2.Z + hi2.Z) / 2)
		for _, p in ipairs(parts) do p.CFrame = p.CFrame + delta end
		clone.Parent = parent
	end)
	if ok then return clone end
	CONFIG.heroFallbackInfo(clone.Name, "rejected at placement")
	pcall(function() clone:Destroy() end)
	return nil
end

-- Hero truck compactor-plate animation proof. The segmented part is
-- the descendant named compactor_plate / tagged MuseAnimPart=
-- "compactor_plate" (genqueue v3 convention). No segmented part (or
-- no hero truck) -> every call is a no-op. Slide is along the
-- display truck's forward (toward the cab), pivot restored after.
CONFIG._heroTruck = { plate = nil, forward = Vector3.new(0, 0, -1), busy = false } -- on CONFIG: 200-local cap
function CONFIG.animateHeroCompactor()
	local heroTruck = CONFIG._heroTruck
	if heroTruck.busy or not heroTruck.plate then return end
	pcall(function()
		local plate = heroTruck.plate
		if not plate.Parent then return end
		heroTruck.busy = true
		local isModel = plate:IsA("Model")
		local home = isModel and plate:GetPivot() or plate.CFrame
		task.spawn(function()
			pcall(function()
				for i = 1, 24 do
					local cf = home + heroTruck.forward * (math.sin(i / 24 * math.pi) * 2.2)
					if isModel then plate:PivotTo(cf) else plate.CFrame = cf end
					task.wait(0.09)
				end
			end)
			pcall(function()
				if isModel then plate:PivotTo(home) else plate.CFrame = home end
			end)
			heroTruck.busy = false
		end)
	end)
end
local function jitterColor(c, amt)
	local f = (rng:NextNumber() - 0.5) * (amt or 0.1)
	return Color3.new(math.clamp(c.R + f, 0, 1), math.clamp(c.G + f, 0, 1), math.clamp(c.B + f, 0, 1))
end
local function sign(parent, w, h, x, y, z, ry, text, bg, fg, opts)
	opts = opts or {}
	local g = model(parent, opts.name or "Sign")
	box(g, w + 0.35, h + 0.35, 0.28, x, y, z, opts.frame or jitterColor(bg, 0.35), Enum.Material.Metal, { ry = ry })
	local trimDir = V(math.sin(ry or 0), 0, math.cos(ry or 0))
	for _, sy in ipairs({ -1, 1 }) do
		local tp = box(g, w + 0.7, 0.42, 0.44, x, y + sy * (h / 2 + 0.2), z, Color3.fromRGB(112, 84, 58), Enum.Material.Wood, { ry = ry, name = "SignTrim" })
		tp.CFrame = tp.CFrame + trimDir * 0.02
	end
	-- Round 4: sign backs were blank slabs (spawn/arrival eye). Timber
	-- battens + cream poster on the back, same treatment as Snow/Car.
	local backDir = V(-math.sin(ry or 0), 0, -math.cos(ry or 0))
	local poster = box(g, w * 0.92, h * 0.88, 0.1, x, y, z,
		Color3.fromRGB(238, 232, 216), Enum.Material.SmoothPlastic,
		{ ry = ry, shadow = false, name = "SignBackPoster" })
	poster.CFrame = poster.CFrame + backDir * 0.2
	for _, t in ipairs({ -0.44, 0.44 }) do
		local bx = x + math.cos(ry or 0) * w * t
		local bz = z - math.sin(ry or 0) * w * t
		local bat = box(g, 0.42, h + 0.15, 0.16, bx, y, bz,
			Color3.fromRGB(112, 84, 58), Enum.Material.Wood,
			{ ry = ry, shadow = false, name = "SignBackBatten" })
		bat.CFrame = bat.CFrame + backDir * 0.28
	end
	local face = box(g, w, h, 0.16, x, y, z, bg, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
	-- push face slightly toward viewer side
	local dir = V(math.sin(ry or 0), 0, math.cos(ry or 0))
	face.CFrame = face.CFrame + dir * 0.12 + V(OFF.x * 0, 0, 0)
	local gui = Instance.new("SurfaceGui"); gui.Face = Enum.NormalId.Back; gui.Parent = face -- viewer side (+Z local); Front was blank from approach
	local lab = Instance.new("TextLabel"); lab.Size = UDim2.fromScale(1, 1)
	lab.BackgroundTransparency = 1; lab.Text = text; lab.TextScaled = true
	lab.Font = Enum.Font.GothamBold; lab.TextColor3 = fg or Color3.fromRGB(245, 245, 240)
	lab.Parent = gui
	if opts.double then
		local gui2 = Instance.new("SurfaceGui"); gui2.Face = Enum.NormalId.Front; gui2.Parent = face
		local l2 = lab:Clone(); l2.Parent = gui2
	end
	return g
end
local function prompt(parentPart, action, object, dist, onTrigger, hold)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = action; pr.ObjectText = object
	pr.MaxActivationDistance = dist or 10; pr.HoldDuration = hold or 0
	pr.KeyboardKeyCode = Enum.KeyCode.E
	pr.RequiresLineOfSight = false
	pr.Parent = parentPart
	if onTrigger then pr.Triggered:Connect(onTrigger) end
	return pr
end
local function jitterColor(c, amt)
	local f = (rng:NextNumber() - 0.5) * (amt or 0.1)
	return Color3.new(math.clamp(c.R + f, 0, 1), math.clamp(c.G + f, 0, 1), math.clamp(c.B + f, 0, 1))
end
local function pick(t) return t[rng:NextInteger(1, #t)] end

-- palette (muted, late-afternoon)
local C = {
	grass = Color3.fromRGB(96, 138, 78), grassDark = Color3.fromRGB(78, 118, 64),
	leaf1 = Color3.fromRGB(70, 116, 62), leaf2 = Color3.fromRGB(88, 134, 70), leaf3 = Color3.fromRGB(58, 98, 54),
	bark = Color3.fromRGB(92, 70, 52), mulch = Color3.fromRGB(84, 62, 44),
	concrete = Color3.fromRGB(168, 166, 160), concreteDark = Color3.fromRGB(138, 136, 132),
	asphalt = Color3.fromRGB(66, 67, 72), asphaltLight = Color3.fromRGB(82, 83, 88),
	brick = Color3.fromRGB(150, 96, 78), brickDark = Color3.fromRGB(128, 80, 66),
	cream = Color3.fromRGB(226, 216, 196), white = Color3.fromRGB(238, 238, 234),
	steel = Color3.fromRGB(140, 146, 152), steelDark = Color3.fromRGB(88, 92, 98),
	iron = Color3.fromRGB(52, 54, 58), wood = Color3.fromRGB(146, 112, 78),
	woodDark = Color3.fromRGB(112, 84, 58), sand = Color3.fromRGB(216, 196, 152),
	water = Color3.fromRGB(84, 138, 160), glass = Color3.fromRGB(150, 190, 205),
	depotGreen = Color3.fromRGB(62, 104, 84), depotCream = Color3.fromRGB(222, 214, 192),
	amber = Color3.fromRGB(196, 142, 62), redMuted = Color3.fromRGB(160, 74, 66),
	blueMuted = Color3.fromRGB(84, 116, 152), tealMuted = Color3.fromRGB(78, 132, 126),
}
local function setupLighting()
	Lighting.ClockTime = 14.7 -- ref-bar bright warm
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(168, 152, 130)
	Lighting.OutdoorAmbient = Color3.fromRGB(192, 176, 152)
	Lighting.FogColor = Color3.fromRGB(255, 218, 178)
	Lighting.FogStart = 380; Lighting.FogEnd = 1100
	Lighting.GlobalShadows = true
	-- Lighting.Technology=Future is serialized in the .rbxlx (token 4);
	-- it is not script-writable, setting it here did nothing.
	local function add(class, props)
		local ok, inst = pcall(function() return Instance.new(class) end)
		if not ok or not inst then return end
		for k, v in pairs(props) do pcall(function() inst[k] = v end) end
		inst.Parent = Lighting
	end
	add("Atmosphere", { Density = 0.16, Offset = 0.22, Color = Color3.fromRGB(255, 226, 190), Decay = Color3.fromRGB(216, 154, 112), Glare = 0.35, Haze = 1.0 })
	add("Sky", { CelestialBodiesShown = true })
	add("ColorCorrectionEffect", { Brightness = 0.02, Contrast = 0.12, Saturation = 0.42, TintColor = Color3.fromRGB(255, 246, 232) })
	add("BloomEffect", { Intensity = 0.32, Size = 28, Threshold = 1.05 })
	add("SunRaysEffect", { Intensity = 0.06, Spread = 0.7 })
end
setupLighting()

---------------------------------------------------------------- SHARED SCENERY
local function groundSlab(parent, w, d, x, z, color, mat, y)
	return box(parent, w, 2, d, x, (y or 0) - 1, z, color, mat, { collide = true, name = "Ground", shadow = false })
end
local function speckle(parent, cx, cz, w, d, n, colors, y, smin, smax, mat)
	for _ = 1, n do
		local s = rng:NextNumber(smin or 0.5, smax or 1.4)
		disc(parent, s, 0.07, cx + rng:NextNumber(-w / 2, w / 2), (y or 0) + 0.04,
			cz + rng:NextNumber(-d / 2, d / 2), pick(colors), mat or Enum.Material.Ground, { shadow = false, decor = true })
	end
end
local function grassTufts(parent, cx, cz, w, d, n, y)
	for _ = 1, n do
		local x, z = cx + rng:NextNumber(-w / 2, w / 2), cz + rng:NextNumber(-d / 2, d / 2)
		for k = 1, 2 do
			wedge(parent, 0.16, rng:NextNumber(0.7, 1.3), 0.5, x + (k - 1.5) * 0.3, (y or 0) + 0.45, z,
				pick({ C.leaf1, C.leaf2, C.grassDark }), Enum.Material.Grass, { ry = rng:NextNumber(0, 3), rz = rng:NextNumber(-0.25, 0.25), shadow = false, decor = true })
		end
	end
end
local function tree(parent, x, z, scale, y)
	scale = scale or 1; y = y or 0
	local g = model(parent, "Tree")
	disc(g, 5.2 * scale, 0.22, x, y + 0.1, z, C.mulch, Enum.Material.Ground, { shadow = false })
	for i = 1, 5 do -- root flares
		local a = i / 5 * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		wedge(g, 0.7 * scale, 1.1 * scale, 1.8 * scale, x + math.cos(a) * 0.9 * scale, y + 0.5 * scale,
			z + math.sin(a) * 0.9 * scale, C.bark, Enum.Material.Wood, { ry = -a })
	end
	local lean = rng:NextNumber(-0.06, 0.06)
	cyl(g, 7.5 * scale, 1.25 * scale, x, y + 3.7 * scale, z, C.bark, Enum.Material.Wood, { rz = math.rad(90) + lean, collide = true })
	cyl(g, 5.5 * scale, 0.85 * scale, x + lean * 6, y + 8.6 * scale, z, C.bark, Enum.Material.Wood, { rz = math.rad(90) - lean })
	for i = 1, 4 do -- branches
		local a = rng:NextNumber(0, math.pi * 2)
		beam(g, V(x, y + 8 * scale, z), V(x + math.cos(a) * 3.4 * scale, y + 11 * scale, z + math.sin(a) * 3.4 * scale),
			0.42 * scale, C.bark, Enum.Material.Wood)
	end
	-- DEEP ROUND canopy: dark underside / mid / sunlit top layers,
	-- flattened ellipsoids + fringe clusters (was 7 big spheres)
	ball(g, 10.2 * scale, 3.6 * scale, 10.2 * scale, x, y + 11.2 * scale, z, C.leaf3, Enum.Material.Grass)
	ball(g, 9.0 * scale, 4.0 * scale, 9.0 * scale, x - 0.3 * scale, y + 12.8 * scale, z - 0.3 * scale, C.leaf1, Enum.Material.Grass)
	ball(g, 6.6 * scale, 3.4 * scale, 6.6 * scale, x + 0.4 * scale, y + 14.4 * scale, z + 0.2 * scale, C.leaf2, Enum.Material.Grass)
	for i = 1, 6 do
		local a = (i - 1) / 6 * math.pi * 2 + rng:NextNumber(-0.25, 0.25)
		local fx, fz = x + math.cos(a) * 4.3 * scale, z + math.sin(a) * 4.3 * scale
		ball(g, 3.8 * scale, 2.3 * scale, 3.8 * scale, fx, y + rng:NextNumber(11.6, 12.8) * scale, fz,
			i % 2 == 0 and C.leaf1 or C.leaf2, Enum.Material.Grass)
		ball(g, 2.8 * scale, 1.8 * scale, 2.8 * scale, fx * 0.92 + x * 0.08, y + 10.6 * scale, fz * 0.92 + z * 0.08,
			C.leaf3, Enum.Material.Grass)
	end
	return g
end
local function pine(parent, x, z, scale, y)
	scale = scale or 1; y = y or 0
	local g = model(parent, "Pine")
	disc(g, 4.4 * scale, 0.2, x, y + 0.1, z, C.mulch, Enum.Material.Ground, { shadow = false })
	post(g, 5 * scale, 0.9 * scale, x, y + 2.5 * scale, z, C.bark, Enum.Material.Wood, { collide = true })
	for i = 1, 6 do
		local w = (8.2 - i * 1.15) * scale
		ball(g, w, 1.9 * scale, w, x, y + (4.2 + i * 1.95) * scale, z,
			i % 2 == 0 and C.leaf3 or C.leaf1, Enum.Material.Grass)
		for k = 1, 4 do
			local a = k / 4 * math.pi * 2 + i * 0.7
			ball(g, 2.0 * scale, 1.1 * scale, 2.0 * scale,
				x + math.cos(a) * w * 0.42, y + (3.9 + i * 1.95) * scale, z + math.sin(a) * w * 0.42,
				C.leaf3, Enum.Material.Grass)
		end
	end
	ball(g, 1.6 * scale, 2.6 * scale, 1.6 * scale, x, y + 16.6 * scale, z, C.leaf1, Enum.Material.Grass)
	return g
end
local function bush(parent, x, z, scale, y, flowers)
	scale = scale or 1; y = y or 0
	local g = model(parent, "Bush")
	disc(g, 3.6 * scale, 0.18, x, y + 0.09, z, C.mulch, Enum.Material.Ground, { shadow = false })
	ball(g, 4.4 * scale, 2.2 * scale, 4.4 * scale, x, y + 1.35 * scale, z, C.leaf3, Enum.Material.Grass)
	ball(g, 3.6 * scale, 2.0 * scale, 3.6 * scale, x - 0.3 * scale, y + 2.15 * scale, z, C.leaf1, Enum.Material.Grass)
	ball(g, 2.5 * scale, 1.6 * scale, 2.5 * scale, x + 0.5 * scale, y + 2.9 * scale, z + 0.3 * scale, C.leaf2, Enum.Material.Grass)
	for i = 1, 4 do
		local a = (i - 1) / 4 * math.pi * 2 + 0.6
		ball(g, 1.9 * scale, 1.25 * scale, 1.9 * scale,
			x + math.cos(a) * 1.9 * scale, y + 1.5 * scale, z + math.sin(a) * 1.9 * scale,
			i % 2 == 0 and C.leaf1 or C.leaf2, Enum.Material.Grass)
	end
	if flowers then
		for _ = 1, 7 do
			local a = rng:NextNumber(0, math.pi * 2)
			ball(g, 0.34, 0.3, 0.34, x + math.cos(a) * 1.7 * scale, y + rng:NextNumber(1.2, 2.2) * scale,
				z + math.sin(a) * 1.7 * scale, pick({ Color3.fromRGB(196, 150, 160), Color3.fromRGB(214, 190, 130), C.white }),
				Enum.Material.SmoothPlastic, { shadow = false })
		end
	end
	return g
end
local function bench(parent, x, z, ry, y)
	y = y or 0
	local g = model(parent, "Bench")
	local function L(lx, ly, lz) -- local -> world (ry rotation)
		local c, s = math.cos(ry), math.sin(ry)
		return x + lx * c + lz * s, y + ly, z - lx * s + lz * c
	end
	for _, sx in ipairs({ -2.6, 2.6 }) do -- cast-iron ends: leg, arm curve, back post
		local px, py, pz = L(sx, 0.9, 0.55); box(g, 0.32, 1.8, 0.32, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry, collide = true })
		px, py, pz = L(sx, 0.9, -0.75); box(g, 0.32, 1.8, 0.32, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
		px, py, pz = L(sx, 2.55, -0.15); box(g, 0.3, 0.28, 1.9, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
		px, py, pz = L(sx, 2.6, -0.95); box(g, 0.3, 2.2, 0.3, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
		px, py, pz = L(sx, 0.16, -0.1); box(g, 0.5, 0.3, 2.1, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	end
	for i = 0, 3 do -- seat slats with gaps
		local px, py, pz = L(0, 1.85, 0.72 - i * 0.52)
		box(g, 6.2, 0.22, 0.42, px, py, pz, C.wood, Enum.Material.WoodPlanks, { ry = ry, collide = i == 1 })
	end
	for i = 0, 2 do -- back slats, slight recline via stepped z
		local px, py, pz = L(0, 2.75 + i * 0.62, -1.0 - i * 0.14)
		box(g, 6.2, 0.44, 0.2, px, py, pz, C.wood, Enum.Material.WoodPlanks, { ry = ry })
	end
	return g
end
local function lampPost(parent, x, z, y, armDir)
	y = y or 0
	local g = model(parent, "Lamp")
	disc(g, 1.5, 0.5, x, y + 0.25, z, C.concreteDark, Enum.Material.Concrete, { collide = true })
	post(g, 0.9, 0.85, x, y + 0.9, z, C.iron, Enum.Material.Metal)
	post(g, 9.5, 0.42, x, y + 5.6, z, C.iron, Enum.Material.Metal, { collide = true })
	post(g, 0.5, 0.62, x, y + 10.2, z, C.iron, Enum.Material.Metal)
	local ax, az = x + (armDir and armDir[1] or 0), z + (armDir and armDir[2] or 0)
	if armDir then beam(g, V(x, y + 10.4, z), V(ax, y + 11.0, az), 0.3, C.iron, Enum.Material.Metal) end
	ball(g, 1.15, 0.95, 1.15, ax, y + 10.75, az, Color3.fromRGB(240, 234, 210), Enum.Material.Glass, { transp = 0.25 })
	disc(g, 1.7, 0.22, ax, y + 11.35, az, C.iron, Enum.Material.Metal)
	ball(g, 0.4, 0.5, 0.4, ax, y + 11.7, az, C.iron, Enum.Material.Metal)
	return g
end
local function picnicTable(parent, x, z, ry, y)
	y = y or 0
	local g = model(parent, "PicnicTable")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, y + ly, z - lx * s + lz * c end
	for i = -2, 2 do local px, py, pz = L(0, 2.6, i * 0.78) box(g, 7.6, 0.24, 0.66, px, py, pz, C.wood, Enum.Material.WoodPlanks, { ry = ry, collide = i == 0 }) end
	for _, side in ipairs({ -2.5, 2.5 }) do
		for i = -1, 1 do local px, py, pz = L(0, 1.55, side + i * 0.5) box(g, 7.6, 0.22, 0.42, px, py, pz, C.wood, Enum.Material.WoodPlanks, { ry = ry }) end
	end
	for _, sx in ipairs({ -3.1, 3.1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			local a = { L(sx, 0.1, sz * 2.9) }; local b = { L(sx, 2.6, sz * 0.7) }
			beam(g, V(a[1], a[2], a[3]), V(b[1], b[2], b[3]), 0.42, C.woodDark, Enum.Material.Wood)
		end
		local px, py, pz = L(sx, 1.35, 0) box(g, 0.4, 0.4, 5.6, px, py, pz, C.woodDark, Enum.Material.Wood, { ry = ry })
	end
	return g
end
local function fenceRun(parent, x1, z1, x2, z2, h, style, y)
	y = y or 0; h = h or 4
	local g = model(parent, "Fence")
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local ry = math.atan2(x2 - x1, z2 - z1)
	local mx, mz = (x1 + x2) / 2, (z1 + z2) / 2
	if style == "chain" then
		local n = math.max(2, math.floor(len / 12.5))
		for i = 0, n do
			local t = i / n
			post(g, h, 0.32, x1 + (x2 - x1) * t, y + h / 2, z1 + (z2 - z1) * t, C.steel, Enum.Material.Metal, { collide = i % 3 == 0 })
			ball(g, 0.44, 0.4, 0.44, x1 + (x2 - x1) * t, y + h + 0.15, z1 + (z2 - z1) * t, C.steel, Enum.Material.Metal)
		end
		beam(g, V(x1, y + h - 0.15, z1), V(x2, y + h - 0.15, z2), 0.16, C.steel, Enum.Material.Metal)
		-- diamond mesh suggestion: diagonal thin beams
		local steps = math.floor(len / 7.6)
		for i = 0, steps - 1 do
			local t0, t1 = i / steps, (i + 1) / steps
			beam(g, V(x1 + (x2 - x1) * t0, y + 0.3, z1 + (z2 - z1) * t0),
				V(x1 + (x2 - x1) * t1, y + h - 0.3, z1 + (z2 - z1) * t1), 0.055, C.steel, Enum.Material.Metal, { shadow = false })
			beam(g, V(x1 + (x2 - x1) * t0, y + h - 0.3, z1 + (z2 - z1) * t0),
				V(x1 + (x2 - x1) * t1, y + 0.3, z1 + (z2 - z1) * t1), 0.055, C.steel, Enum.Material.Metal, { shadow = false })
		end
	elseif style == "picket" then
		local n = math.floor(len / 2.35)
		for i = 0, n do
			local t = n == 0 and 0 or i / n
			local px, pz = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
			box(g, 0.72, h, 0.16, px, y + h / 2, pz, C.white, Enum.Material.WoodPlanks, { ry = ry + math.pi / 2 })
			wedge(g, 0.72, 0.55, 0.16, px, y + h + 0.27, pz, C.white, Enum.Material.WoodPlanks, { ry = ry + math.pi / 2 })
		end
		for _, hy in ipairs({ 0.35, 0.78 }) do
			box(g, 0.14, 0.5, len, mx, y + h * hy, mz, C.white, Enum.Material.WoodPlanks, { ry = ry })
		end
	else -- wood privacy: planks + shadow lines + post caps
		local n = math.floor(len / 1.5)
		for i = 0, n do
			local t = n == 0 and 0 or i / n
			local px, pz = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
			box(g, 1.02, h, 0.22, px, y + h / 2, pz, jitterColor(C.wood, 0.14), Enum.Material.WoodPlanks, { ry = ry + math.pi / 2, collide = i % 6 == 0 })
		end
		for _, hy in ipairs({ 0.3, 0.72 }) do box(g, 0.16, 0.55, len, mx, y + h * hy, mz, C.woodDark, Enum.Material.Wood, { ry = ry }) end
	end
	return g
end
local function crate(parent, x, y, z, s, ry)
	local g = model(parent, "Crate")
	box(g, s, s, s, x, y + s / 2, z, C.wood, Enum.Material.WoodPlanks, { ry = ry, collide = true })
	for _, e in ipairs({ -1, 1 }) do
		box(g, s + 0.12, 0.34, 0.2, x, y + s / 2 + e * (s / 2 - 0.2), z + (s / 2) * math.cos(ry or 0), C.woodDark, Enum.Material.Wood, { ry = ry })
	end
	box(g, s + 0.14, 0.3, s + 0.14, x, y + s - 0.15, z, C.woodDark, Enum.Material.Wood, { ry = ry })
	return g
end
local function palletStack(parent, x, z, ry, levels, y)
	y = y or 0
	local g = model(parent, "Pallets")
	for lv = 0, (levels or 3) - 1 do
		local yy = y + lv * 0.85
		for i = -2, 2 do box(g, 5.2, 0.22, 0.8, x, yy + 0.72, z + i * 1.15, C.wood, Enum.Material.WoodPlanks, { ry = ry, collide = lv == 0 and i == 0 }) end
		for _, sx in ipairs({ -2.3, 0, 2.3 }) do box(g, 0.7, 0.62, 5.2, x + sx, yy + 0.32, z, C.woodDark, Enum.Material.Wood, { ry = ry }) end
	end
	return g
end
local function barrel(parent, x, z, color, y)
	y = y or 0
	local g = model(parent, "Barrel")
	post(g, 3.1, 2.05, x, y + 1.55, z, color, Enum.Material.Metal, { collide = true })
	for _, hy in ipairs({ 0.7, 1.55, 2.4 }) do disc(g, 2.18, 0.24, x, y + hy, z, jitterColor(color, 0.2), Enum.Material.Metal) end
	disc(g, 1.9, 0.14, x, y + 3.16, z, C.steelDark, Enum.Material.Metal)
	return g
end
local function cone(parent, x, z, y) -- traffic cone: base, tapered body rings, stripe
	y = y or 0
	local g = model(parent, "Cone")
	-- named parts: round-5 vehicle collision knocks cones through
	box(g, 1.5, 0.22, 1.5, x, y + 0.11, z, Color3.fromRGB(190, 96, 52), Enum.Material.Rubber,
		{ ry = rng:NextNumber(0, 3), name = "ConeBase" })
	for i = 0, 3 do
		local d = 1.15 - i * 0.24
		local ring = post(g, 0.62, d, x, y + 0.5 + i * 0.58, z,
			i == 1 and C.white or Color3.fromRGB(198, 102, 54), Enum.Material.Rubber)
		ring.Name = i == 1 and "ConeStripe" or "ConeBody"
	end
	return g
end
local function hydrant(parent, x, z, y)
	y = y or 0
	local g = model(parent, "Hydrant")
	local red = C.redMuted
	disc(g, 1.5, 0.35, x, y + 0.18, z, red, Enum.Material.Metal, { collide = true })
	post(g, 1.9, 0.95, x, y + 1.25, z, red, Enum.Material.Metal)
	ball(g, 1.05, 0.8, 1.05, x, y + 2.35, z, red, Enum.Material.Metal)
	post(g, 0.5, 0.4, x, y + 2.85, z, C.steelDark, Enum.Material.Metal)
	for _, a in ipairs({ 0, math.pi / 2, math.pi }) do
		cyl(g, 0.55, 0.52, x + math.cos(a) * 0.62, y + 1.6, z + math.sin(a) * 0.62, C.steel, Enum.Material.Metal, { ry = -a, rz = 0 })
	end
	return g
end
local function powerPole(parent, x, z, y)
	y = y or 0
	local g = model(parent, "PowerPole")
	post(g, 26, 0.85, x, y + 13, z, C.woodDark, Enum.Material.Wood, { collide = true })
	box(g, 8.5, 0.55, 0.55, x, y + 24.6, z, C.woodDark, Enum.Material.Wood)
	box(g, 6.5, 0.5, 0.5, x, y + 22.4, z, C.woodDark, Enum.Material.Wood)
	for _, sx in ipairs({ -3.8, -1.3, 1.3, 3.8 }) do
		post(g, 0.8, 0.42, x + sx, y + 25.25, z, Color3.fromRGB(120, 150, 140), Enum.Material.Glass)
	end
	cyl(g, 3.6, 1.9, x + 1.6, y + 19.5, z, C.steelDark, Enum.Material.Metal, { collide = false })
	for i = 0, 4 do disc(g, 2.05, 0.18, x + 1.6, y + 18.2 + i * 0.65, z, C.steel, Enum.Material.Metal) end
	return g
end
local function wireSpan(parent, a, b, sag)
	local mid = (a + b) / 2 - V(0, sag or 2.2, 0)
	beam(parent, a, mid, 0.09, C.iron, Enum.Material.Metal, { shadow = false })
	beam(parent, mid, b, 0.09, C.iron, Enum.Material.Metal, { shadow = false })
end
local function stringLights(parent, a, b, sag, bulbs)
	sag = sag or 2.4; bulbs = bulbs or 9
	local prev = a
	for i = 1, bulbs do
		local t = i / (bulbs + 1)
		local p = a:Lerp(b, t) - V(0, math.sin(t * math.pi) * sag, 0)
		beam(parent, prev, p, 0.07, C.iron, Enum.Material.Metal, { shadow = false })
		post(parent, 0.42, 0.14, p.X, p.Y - 0.2, p.Z, C.iron, Enum.Material.Metal, { shadow = false })
		ball(parent, 0.42, 0.52, 0.42, p.X, p.Y - 0.62, p.Z, Color3.fromRGB(242, 220, 170), Enum.Material.Glass, { transp = 0.15, shadow = false })
		prev = p
	end
	beam(parent, prev, b, 0.07, C.iron, Enum.Material.Metal, { shadow = false })
end

local function wheel(parent, x, y, z, dia, ry)
	local g = model(parent, "Wheel")
	-- named for the round-5 vehicle transform (spin/steer orbit).
	-- Lugs sit in the wheel's YZ face plane, yaw-transformed (they used
	-- to be placed in world XY, floating off yawed wheels).
	local tire = cyl(g, 0.85, dia, x, y, z, Color3.fromRGB(34, 34, 38), Enum.Material.Rubber,
		{ ry = ry, rz = 0, collide = false }); tire.Name = "VehicleWheel"
	local hub = cyl(g, 0.92, dia * 0.52, x, y, z, C.steel, Enum.Material.Metal,
		{ ry = ry, rz = 0 }); hub.Name = "VehicleHub"
	local c, s = math.cos(ry or 0), math.sin(ry or 0)
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		local ly, lz = math.sin(a) * dia * 0.17, math.cos(a) * dia * 0.17
		local lug = ball(g, 0.3, 0.3, 0.3, x + lz * s, y + ly, z + lz * c,
			C.steelDark, Enum.Material.Metal, { shadow = false })
		lug.Name = "VehicleLug"
	end
	return g
end
local function car(parent, x, z, ry, color, y)
	y = y or 0
	local g = model(parent, "Car")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, y + ly, z - lx * s + lz * c end
	local px, py, pz = L(0, 1.55, 0)
	box(g, 6.4, 1.7, 13.5, px, py, pz, color, Enum.Material.Metal, { ry = ry, collide = true, refl = 0.12 })
	px, py, pz = L(0, 1.15, 6.9); wedge(g, 6.2, 1.15, 2.6, px, py, pz, color, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 1.35, -6.9); wedge(g, 6.2, 1.5, 2.2, px, py, pz, color, Enum.Material.Metal, { ry = ry + math.pi })
	px, py, pz = L(0, 3.15, -0.5); box(g, 5.7, 1.75, 6.8, px, py, pz, C.glass, Enum.Material.Glass, { ry = ry, refl = 0.55 })
	px, py, pz = L(0, 4.18, -0.5); box(g, 5.9, 0.34, 7.0, px, py, pz, color, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 3.5, 3.15); wedge(g, 5.7, 1.7, 1.6, px, py, pz, C.glass, Enum.Material.Glass, { ry = ry, refl = 0.55 })
	px, py, pz = L(0, 3.5, -4.15); wedge(g, 5.7, 1.7, 1.6, px, py, pz, C.glass, Enum.Material.Glass, { ry = ry + math.pi, refl = 0.55 })
	for _, sx in ipairs({ -2.95, 2.95 }) do
		px, py, pz = L(sx, 3.15, -0.5); box(g, 0.28, 1.8, 0.5, px, py, pz, color, Enum.Material.Metal, { ry = ry })
		px, py, pz = L(sx, 2.05, 0); box(g, 0.22, 0.5, 12.6, px, py, pz, jitterColor(color, 0.25), Enum.Material.Metal, { ry = ry })
		for _, hz in ipairs({ 1.6, -2.4 }) do px, py, pz = L(sx * 1.02, 2.45, hz) box(g, 0.18, 0.2, 1.1, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry }) end
		px, py, pz = L(sx * 1.12, 3.35, 2.9); box(g, 0.85, 0.62, 0.28, px, py, pz, color, Enum.Material.Metal, { ry = ry })
	end
	for _, sx in ipairs({ -2.2, 2.2 }) do
		px, py, pz = L(sx, 1.75, 7.85); ball(g, 1.25, 0.72, 0.4, px, py, pz, Color3.fromRGB(238, 232, 200), Enum.Material.Glass, { ry = ry })
		px, py, pz = L(sx, 1.9, -7.85); box(g, 1.5, 0.55, 0.3, px, py, pz, Color3.fromRGB(150, 52, 48), Enum.Material.Glass, { ry = ry })
	end
	px, py, pz = L(0, 1.05, 7.9); box(g, 4.6, 0.75, 0.3, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 0.72, 8.05); box(g, 6.5, 0.62, 0.55, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 0.72, -8.05); box(g, 6.5, 0.62, 0.55, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry })
	for _, sx in ipairs({ -3.05, 3.05 }) do for _, sz in ipairs({ 4.6, -4.6 }) do
		px, py, pz = L(sx, 1.45, sz)
		disc(g, 3.5, 0.3, px, py, pz, Color3.fromRGB(30, 30, 34), Enum.Material.Rubber, { ry = ry })
		local wx, wy, wz = L(sx, 1.42, sz); wheel(g, wx, wy, wz, 2.85, ry)
	end end
	return g
end
-- compactor truck: cab + ribbed body + rear hopper + ram plate (finale)
local function compactorTruck(parent, x, z, ry, y, label)
	y = y or 0
	local g = model(parent, "CompactorTruck")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, y + ly, z - lx * s + lz * c end
	local body = C.depotGreen
	local px, py, pz = L(0, 2.1, 10.5); box(g, 7.6, 3.4, 6.4, px, py, pz, C.white, Enum.Material.Metal, { ry = ry, collide = true })
	px, py, pz = L(0, 5.1, 10.2); box(g, 7.4, 2.9, 5.6, px, py, pz, C.glass, Enum.Material.Glass, { ry = ry, refl = 0.55 })
	px, py, pz = L(0, 6.75, 10.2); box(g, 7.7, 0.4, 6.0, px, py, pz, C.white, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 3.1, 13.95); box(g, 6.4, 1.7, 0.4, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	for _, sx in ipairs({ -2.7, 2.7 }) do
		px, py, pz = L(sx, 2.5, 14.05); ball(g, 1.35, 0.85, 0.4, px, py, pz, Color3.fromRGB(238, 232, 200), Enum.Material.Glass, { ry = ry })
		px, py, pz = L(sx * 1.42, 5.5, 12.4); box(g, 0.3, 1.6, 0.9, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	end
	px, py, pz = L(0, 1.15, 14.1); box(g, 7.9, 0.9, 0.6, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry })
	-- ribbed compactor body
	px, py, pz = L(0, 5.6, -2.5); box(g, 8.2, 8.6, 19, px, py, pz, body, Enum.Material.Metal, { ry = ry, collide = true })
	for i = 0, 8 do
		px, py, pz = L(0, 5.6, -10.6 + i * 2.05)
		box(g, 8.55, 8.85, 0.55, px, py, pz, jitterColor(body, 0.22), Enum.Material.Metal, { ry = ry })
	end
	px, py, pz = L(0, 10.15, -2.5); box(g, 8.5, 0.5, 19.4, px, py, pz, jitterColor(body, 0.15), Enum.Material.Metal, { ry = ry })
	px, py, pz = L(4.16, 6.4, -2.5)
	local side = box(g, 0.18, 4.6, 13, px, py, pz, C.depotCream, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
	local gui = Instance.new("SurfaceGui"); gui.Face = Enum.NormalId.Right; gui.Parent = side
	local lab = Instance.new("TextLabel"); lab.Size = UDim2.fromScale(1, 1); lab.BackgroundTransparency = 1
	lab.Text = label or "CITY CLEANUP"; lab.TextScaled = true; lab.Font = Enum.Font.GothamBold
	lab.TextColor3 = C.depotGreen; lab.Parent = gui
	-- rear hopper (open mouth) + ram plate that animates in the finale
	px, py, pz = L(0, 3.4, -13.6); wedge(g, 8.2, 4.6, 4.6, px, py, pz, jitterColor(body, 0.18), Enum.Material.Metal, { ry = ry + math.pi, collide = true })
	px, py, pz = L(0, 6.9, -13.2); box(g, 8.2, 3.2, 4.2, px, py, pz, jitterColor(body, 0.12), Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 5.1, -15.35)
	local mouth = box(g, 6.6, 3.6, 0.35, px, py, pz, Color3.fromRGB(26, 28, 30), Enum.Material.Metal, { ry = ry, name = "HopperMouth" })
	px, py, pz = L(0, 5.1, -14.7)
	local ram = box(g, 6.3, 3.3, 0.5, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry, name = "RamPlate" })
	for i = -2, 2 do px, py, pz = L(i * 1.25, 5.1, -14.98) box(g, 0.4, 3.3, 0.22, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry }) end
	for _, sx in ipairs({ -3.5, 3.5 }) do
		px, py, pz = L(sx, 7.9, -14.6); ball(g, 0.62, 0.62, 0.4, px, py, pz, C.amber, Enum.Material.Glass, { ry = ry })
		px, py, pz = L(sx, 2.2, -15.5); box(g, 1.1, 0.7, 0.3, px, py, pz, Color3.fromRGB(150, 52, 48), Enum.Material.Glass, { ry = ry })
		px, py, pz = L(sx, 0.95, -11.2); box(g, 1.7, 1.9, 0.24, px, py, pz, Color3.fromRGB(36, 36, 40), Enum.Material.Rubber, { ry = ry })
	end
	px, py, pz = L(3.9, 4.4, 6.2); post(g, 7.5, 0.55, px, py, pz, C.steel, Enum.Material.Metal)
	px, py, pz = L(0, 1.35, -0.6); box(g, 6.8, 0.9, 25, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	-- CrewA: fabric cab seats/headrests/dash/steering disc/console
	-- behind solid glass removed (invisible, parked decor). Parts
	-- reinvested in exterior functional detail at the end of this
	-- builder (wipers/pillars/grab handles/markers/ladder/panels).
	-- Door seams/handles/steps/stripe/mudflaps below are exterior.
	for _, sx in ipairs({ -3.86, 3.86 }) do -- door seams, handles, steps, stripe
		px, py, pz = L(sx, 4.6, 12.9); box(g, 0.14, 5.6, 0.3, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, shadow = false })
		px, py, pz = L(sx, 4.6, 8.1); box(g, 0.14, 5.6, 0.3, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, shadow = false })
		px, py, pz = L(sx, 4.55, 8.85); box(g, 0.2, 0.32, 1.25, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry, name = "DoorHandle" })
		px, py, pz = L(sx * 1.06, 1.55, 10.5); box(g, 0.9, 0.32, 3.6, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, name = "CabStep" })
		px, py, pz = L(sx * 1.03, 2.5, 10.5); box(g, 0.7, 0.28, 3.2, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry })
		px, py, pz = L(sx * 1.08, 3.15, -2.5); box(g, 0.16, 0.85, 18.6, px, py, pz, C.amber, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true, shadow = false, name = "SideStripe" })
		px, py, pz = L(sx * 0.96, 1.5, -12.6); box(g, 1.8, 2.1, 0.26, px, py, pz, Color3.fromRGB(36, 36, 40), Enum.Material.Rubber, { ry = ry, name = "Mudflap" })
		px, py, pz = L(sx * 0.96, 1.5, 8.2); box(g, 1.8, 1.9, 0.26, px, py, pz, Color3.fromRGB(36, 36, 40), Enum.Material.Rubber, { ry = ry, name = "Mudflap" })
	end
	for i = -2, 2 do -- reflective rear chevrons (read from behind)
		px, py, pz = L(i * 1.55, 8.6, -15.45)
		local ch = box(g, 0.85, 2.6, 0.18, px, py, pz,
			i % 2 == 0 and Color3.fromRGB(216, 84, 52) or Color3.fromRGB(240, 236, 220),
			Enum.Material.SmoothPlastic, { ry = ry, noJitter = true, shadow = false, name = "RearChevron" })
		ch.CFrame = ch.CFrame * CFrame.Angles(0, 0, (i < 0 and -1 or 1) * 0.6)
	end
	px, py, pz = L(-3.4, 1.9, 4.6); cyl(g, 5.2, 2.1, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry, rx = math.rad(90), name = "FuelTank" })
	for i = 0, 3 do px, py, pz = L(3.9, 2.6 + i * 1.5, 6.2); disc(g, 0.78, 0.3, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry }) end
	px, py, pz = L(0, 7.15, 10.2); box(g, 2.6, 0.35, 1.5, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry, name = "BeaconBase" })
	px, py, pz = L(0, 7.75, 10.2)
	local beacon = box(g, 1.7, 0.85, 0.6, px, py, pz, C.amber, Enum.Material.Neon,
		{ ry = ry, noJitter = true, shadow = false, name = "VehicleBeacon" })
	px, py, pz = L(0, 3.35, 14.35); box(g, 3.4, 0.95, 0.16, px, py, pz, C.white, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true, name = "Plate" })
	-- Round 5 detail iter 2 (yard re-render: cab/body still merged into
	-- one green mass at distance): pale wheel-arch trims, roof marker
	-- lights, cream cab band and dark body skirt break the silhouette.
	for _, sx in ipairs({ -4.18, 4.18 }) do
		for _, sz in ipairs({ 10.8, -6.4, -10.2 }) do
			px, py, pz = L(sx, 3.95, sz); box(g, 0.22, 0.55, 4.7, px, py, pz, C.depotCream, Enum.Material.Metal, { ry = ry, shadow = false, name = "WheelArchTrim" })
			px, py, pz = L(sx, 2.15, sz - 2.25); box(g, 0.22, 3.4, 0.5, px, py, pz, C.depotCream, Enum.Material.Metal, { ry = ry, shadow = false })
			px, py, pz = L(sx, 2.15, sz + 2.25); box(g, 0.22, 3.4, 0.5, px, py, pz, C.depotCream, Enum.Material.Metal, { ry = ry, shadow = false })
		end
		px, py, pz = L(sx * 0.94, 1.15, -2.5); box(g, 0.18, 1.15, 18.8, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry, shadow = false, name = "BodySkirt" })
	end
	for i = -2, 2 do px, py, pz = L(i * 1.35, 7.05, 13.15); ball(g, 0.48, 0.42, 0.3, px, py, pz, C.amber, Enum.Material.Neon, { ry = ry, noJitter = true, shadow = false, name = "RoofMarker" }) end
	px, py, pz = L(0, 3.72, 10.5); box(g, 7.85, 0.55, 6.55, px, py, pz, C.depotCream, Enum.Material.Metal, { ry = ry, shadow = false, name = "CabBand" })
	for _, sx in ipairs({ -3.55, 3.55 }) do for _, sz in ipairs({ 8.6, -3.6, -7.4 }) do
		local wx, wy, wz = L(sx, 1.7, sz); wheel(g, wx, wy, wz, 3.4, ry)
	end end
	-- Round 6 livery wave (exterior kept below): grille slats,
	-- indicators, livery swoosh, reflective strip, hopper
	-- hydraulics + warning stripes. CrewA removed the matching
	-- cab-interior dressing (belts/armrests/mats/door cards/
	-- visors/dash vents/clipboard/cupholders/pedals/mirror).
	-- grille slats + indicators + livery swoosh segments both sides
	for i = 0, 3 do
		px, py, pz = L(0, 2.62 + i * 0.42, 14.18)
		box(g, 5.9, 0.2, 0.16, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry, shadow = false, name = "GrilleSlat" })
	end
	for _, sx in ipairs({ -3.35, 3.35 }) do
		px, py, pz = L(sx, 2.5, 14.12)
		box(g, 0.85, 0.55, 0.3, px, py, pz, C.amber, Enum.Material.Glass, { ry = ry, shadow = false })
	end
	for _, sx in ipairs({ -4.22, 4.22 }) do
		for i = 0, 5 do
			px, py, pz = L(sx, 4.35 + i * 0.34, 4.6 - i * 2.55)
			local seg = box(g, 0.16, 0.72, 2.9, px, py, pz,
				(i % 2 == 0) and C.amber or C.depotCream, Enum.Material.SmoothPlastic,
				{ ry = ry, noJitter = true, shadow = false, name = "LiverySwoosh" })
			seg.CFrame = seg.CFrame * CFrame.Angles(math.rad(-7.5), 0, 0)
		end
		px, py, pz = L(sx, 8.72, -2.5)
		box(g, 0.16, 0.5, 18.4, px, py, pz, Color3.fromRGB(238, 240, 232), Enum.Material.SmoothPlastic,
			{ ry = ry, noJitter = true, shadow = false, name = "ReflectiveStrip" })
		-- hopper hydraulics: ram cylinders + hose runs + warning stripes
		px, py, pz = L(sx * 0.92, 6.4, -12.2)
		cyl(g, 4.6, 0.62, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry, rx = math.rad(58), name = "HydraulicRam" })
		px, py, pz = L(sx * 0.98, 5.2, -11.4)
		cyl(g, 3.6, 0.3, px, py, pz, C.iron, Enum.Material.Rubber, { ry = ry, rx = math.rad(72), name = "HydraulicHose" })
		for i = 0, 3 do
			px, py, pz = L(sx, 2.6 + i * 0.9, -14.9)
			local ws = box(g, 0.16, 0.55, 1.5, px, py, pz,
				(i % 2 == 0) and C.amber or C.iron, Enum.Material.SmoothPlastic,
				{ ry = ry, noJitter = true, shadow = false, name = "HopperWarning" })
			ws.CFrame = ws.CFrame * CFrame.Angles(math.rad(38), 0, 0)
		end
	end
	-- CrewA exterior reinvestment of the removed cab interior:
	-- wipers + arms on the solid windshield, glass pillar trims,
	-- rain gutters, door window frames, grab handles, fuel cap,
	-- side markers, rear access ladder, hopper top rails, low
	-- hydraulic access panels. All on the vehicle skin,
	-- shadow=false, no sign/board added.
	for _, sx in ipairs({ -1.9, 1.9 }) do
		px, py, pz = L(sx, 5.6, 13.15)
		local wiper = box(g, 0.18, 2.3, 0.14, px, py, pz, C.iron,
			Enum.Material.Rubber, { ry = ry, shadow = false, name = "ExtWiper" })
		wiper.CFrame = wiper.CFrame * CFrame.Angles(0, 0, sx < 0 and 0.28 or -0.28)
		px, py, pz = L(sx, 4.35, 13.2)
		box(g, 0.14, 0.8, 0.12, px, py, pz, C.steelDark,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtWiperArm" })
	end
	for _, sx in ipairs({ -3.78, 3.78 }) do
		px, py, pz = L(sx, 5.1, 12.95)
		box(g, 0.3, 3.1, 0.35, px, py, pz, C.white,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtGlassPillar" })
		px, py, pz = L(sx, 6.85, 10.2)
		box(g, 0.35, 0.28, 6.1, px, py, pz, C.steelDark,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtRainGutter" })
		for _, fy in ipairs({ 6.62, 3.78 }) do -- door window frame rails
			px, py, pz = L(sx * 1.02, fy, 10.4)
			box(g, 0.16, 0.3, 5.0, px, py, pz, C.steelDark,
				Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtWindowFrame" })
		end
		px, py, pz = L(sx * 1.04, 4.9, 7.55) -- vertical grab handle aft of door
		box(g, 0.2, 2.6, 0.24, px, py, pz, C.steel,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtGrabHandle" })
		for _, mz in ipairs({ 6.5, -2.5, -11.5 }) do -- side markers
			px, py, pz = L(sx * 1.1, 2.15, mz)
			box(g, 0.16, 0.42, 0.85, px, py, pz,
				mz > 0 and C.amber or Color3.fromRGB(190, 50, 44),
				Enum.Material.Glass, { ry = ry, shadow = false, name = "ExtSideMarker" })
		end
		-- low hydraulic access panel + hinges + latch (below stripe)
		px, py, pz = L(sx * 1.1, 2.0, 4.6)
		box(g, 0.16, 1.25, 3.6, px, py, pz, jitterColor(body, 0.3),
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtAccessPanel" })
		for _, hz in ipairs({ 3.3, 5.9 }) do
			px, py, pz = L(sx * 1.12, 2.68, hz)
			box(g, 0.18, 0.3, 0.55, px, py, pz, C.steelDark,
				Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtPanelHinge" })
		end
		px, py, pz = L(sx * 1.12, 1.55, 4.6)
		box(g, 0.18, 0.35, 0.6, px, py, pz, C.iron,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtPanelLatch" })
	end
	px, py, pz = L(-4.22, 2.6, 2.2)
	disc(g, 0.95, 0.18, px, py, pz, C.iron, Enum.Material.Metal,
		{ ry = ry + math.pi / 2, shadow = false, name = "ExtFuelCap" })
	for _, lx in ipairs({ -3.95, -2.85 }) do -- rear access ladder rails
		px, py, pz = L(lx, 4.6, -15.75)
		box(g, 0.22, 8.6, 0.22, px, py, pz, C.steel,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtLadderRail" })
	end
	for i = 0, 4 do
		px, py, pz = L(-3.4, 1.3 + i * 1.65, -15.75)
		box(g, 1.25, 0.2, 0.2, px, py, pz, C.steel,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtLadderRung" })
	end
	for i = -1, 1 do -- hopper top safety rails
		px, py, pz = L(i * 2.6, 8.85, -13.4)
		box(g, 0.22, 0.9, 0.22, px, py, pz, C.steelDark,
			Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtHopperRailPost" })
	end
	px, py, pz = L(0, 9.32, -13.4)
	box(g, 7.6, 0.22, 0.22, px, py, pz, C.steelDark,
		Enum.Material.Metal, { ry = ry, shadow = false, name = "ExtHopperRail" })
	return g, mouth, ram
end

-- HYBRID TRASH TRUCK: generated Hero_TrashTruck body (looks) +
-- code part-built functional rear (open hopper cavity, animated
-- compactor ram plate, sill, hydraulics, chevrons), part wheels
-- (VehicleWheel spin/steer via vehicle.register), chassis rails,
-- beacon. Front = local +Z (cab), rear hopper = local -Z, same
-- convention as compactorTruck. No hero model -> full part-built
-- compactorTruck fallback, unchanged. Returns model, mouth, ram.
function CONFIG.hybridTruck(parent, x, z, ry, y, label)
	y = y or 0
	local hero = CONFIG.cloneHeroModel("Hero_TrashTruck")
	if not hero then return compactorTruck(parent, x, z, ry, y, label) end
	local g = model(parent, "HybridTrashTruck")
	local placed = CONFIG.placeHeroModel(hero, g, x, y, z, 24, ry,
		{ lengthStretch = 1.4, targetLength = 24, targetHeight = 9, targetWidth = 7.5 })
	if not placed then
		pcall(function() g:Destroy() end)
		return compactorTruck(parent, x, z, ry, y, label)
	end
	placed.Name = "HeroTrashTruckBody"
	-- Bobby Jan 1: generated truck is DECORATION ONLY, not driveable.
	-- Anchor every hero part; mesh collision off (chassis/hopper
	-- boxes below provide sensible solid collision, no snagging).
	pcall(function()
		g:SetAttribute("DecorativeTruck", true)
		g:SetAttribute("DriveableVehicle", false)
		for _, d in ipairs(placed:GetDescendants()) do
			if d:IsA("BasePart") then d.Anchored = true; d.CanCollide = false end
			if d:IsA("ProximityPrompt") or d:IsA("VehicleSeat") or d:IsA("Seat") then d:Destroy() end
		end
		if placed:IsA("BasePart") then placed.Anchored = true; placed.CanCollide = false end
	end)
	local c, sn = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * sn, y + ly, z - lx * sn + lz * c end
	local px, py, pz
	-- chassis rails + underbody (parked decoration collision mass)
	px, py, pz = L(0, 1.35, 0); box(g, 7.2, 0.9, 30, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry, collide = true, name = "HybridChassis" })
	for _, sx in ipairs({ -3.7, 3.7 }) do for _, sz in ipairs({ 10.8, -6.4, -10.2 }) do
		local wx, wy, wz = L(sx, 1.85, sz); wheel(g, wx, wy, wz, 3.7, ry)
	end end
	-- beacon (static decoration)
	px, py, pz = L(0, 9.45, 7.8)
	box(g, 1.7, 0.85, 0.6, px, py, pz, C.amber, Enum.Material.Neon,
		{ ry = ry, noJitter = true, shadow = false, name = "VehicleBeacon" })
	-- OPEN REAR HOPPER overlay: generated bodies come flat-backed,
	-- so the functional cavity is built proud of the rear face.
	-- Side walls + top lip frame a dark cavity; ram plate inside
	-- slides forward (+Z local, compacting) on load/finale/demo.
	local body = C.depotGreen
	for _, sx in ipairs({ -3.75, 3.75 }) do
		px, py, pz = L(sx, 5.35, -11.7)
		box(g, 0.55, 7.3, 3.4, px, py, pz, jitterColor(body, 0.15), Enum.Material.Metal,
			{ ry = ry, collide = true, name = "HopperSideWall" })
		px, py, pz = L(sx * 0.92, 6.2, -10.9)
		cyl(g, 4.6, 0.62, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry, rx = math.rad(58), name = "HydraulicRam" })
		px, py, pz = L(sx, 7.7, -13.35); ball(g, 0.62, 0.62, 0.4, px, py, pz, C.amber, Enum.Material.Glass, { ry = ry })
		px, py, pz = L(sx, 2.2, -13.45); box(g, 1.1, 0.7, 0.3, px, py, pz, Color3.fromRGB(150, 52, 48), Enum.Material.Glass, { ry = ry, name = "TailLight" })
		px, py, pz = L(sx * 0.94, 1.5, -9.9); box(g, 1.8, 2.1, 0.26, px, py, pz, Color3.fromRGB(36, 36, 40), Enum.Material.Rubber, { ry = ry, name = "Mudflap" })
		-- grab rails + rear step (crew ride-along look)
		px, py, pz = L(sx * 1.05, 4.6, -13.25); post(g, 5.2, 0.28, px, py, pz, C.steel, Enum.Material.Metal)
	end
	px, py, pz = L(0, 9.15, -11.7); box(g, 8.05, 0.65, 3.6, px, py, pz, jitterColor(body, 0.1), Enum.Material.Metal, { ry = ry, name = "HopperTopLip" })
	-- dark cavity back + floor: reads as a real open mouth
	px, py, pz = L(0, 5.25, -10.05)
	local mouth = box(g, 7.0, 6.9, 0.35, px, py, pz, Color3.fromRGB(22, 24, 26), Enum.Material.Metal, { ry = ry, name = "HopperMouth" })
	px, py, pz = L(0, 1.95, -11.7); box(g, 7.3, 0.4, 3.4, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, name = "HopperFloor" })
	-- loading sill wedge at the mouth bottom (throw trash over it)
	px, py, pz = L(0, 2.6, -13.55); wedge(g, 7.7, 1.7, 1.5, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry + math.pi, collide = true, name = "LoadingSill" })
	px, py, pz = L(0, 1.15, -13.65); box(g, 7.9, 0.7, 0.55, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, name = "RearBumper" })
	-- compactor ram plate (animated): ribbed steel, home inside cavity
	px, py, pz = L(0, 5.15, -12.35)
	local ram = box(g, 6.6, 5.9, 0.5, px, py, pz, C.steel, Enum.Material.Metal, { ry = ry, name = "RamPlate" })
	for i = -2, 2 do
		px, py, pz = L(i * 1.3, 5.15, -12.67)
		local rib = box(g, 0.42, 5.9, 0.2, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, name = "RamRib" })
		rib:SetAttribute("RamRib", true)
	end
	for i = -2, 2 do -- reflective chevrons on top lip, read from behind
		px, py, pz = L(i * 1.5, 9.15, -13.6)
		local ch = box(g, 0.85, 0.6, 0.18, px, py, pz,
			i % 2 == 0 and Color3.fromRGB(216, 84, 52) or Color3.fromRGB(240, 236, 220),
			Enum.Material.SmoothPlastic, { ry = ry, noJitter = true, shadow = false, name = "RearChevron" })
		ch.CFrame = ch.CFrame * CFrame.Angles(0, 0, (i < 0 and -1 or 1) * 0.6)
	end
	pcall(function() g:SetAttribute("HybridTruck", true) end)
	return g, mouth, ram
end

-- Compact cycle: ram plate + ribs slide forward (local +Z of the
-- truck = world dir from ram toward mouth centre) and return.
-- Used on every finale load (trash thrown in -> compact), the
-- PullCompactor finale, and the depot demo. Re-entry guarded.
CONFIG._ramBusy = false
function CONFIG.compactCycle(ram, mouth, dist, dur)
	if not ram or CONFIG._ramBusy then return end
	CONFIG._ramBusy = true
	task.spawn(function()
		pcall(function()
			local parts = { ram }
			local parent = ram.Parent
			if parent then
				for _, d in ipairs(parent:GetDescendants()) do
					if d:GetAttribute("RamRib") then table.insert(parts, d) end
				end
			end
			local homes = {}
			for i, part in ipairs(parts) do homes[i] = part.CFrame end
			local dir = Vector3.new(0, 0, 1)
			if mouth then
				local d = Vector3.new(mouth.Position.X - ram.Position.X, 0,
					mouth.Position.Z - ram.Position.Z)
				if d.Magnitude > 0.3 then dir = d.Unit end
			end
			local steps = 26
			for i = 1, steps do
				local push = math.sin(i / steps * math.pi) * (dist or 2.0)
				for j, part in ipairs(parts) do
					if part.Parent then part.CFrame = homes[j] + dir * push end
				end
				task.wait((dur or 2.2) / steps)
			end
			for j, part in ipairs(parts) do
				if part.Parent then part.CFrame = homes[j] end
			end
		end)
		CONFIG._ramBusy = false
	end)
end

-- Thrown-bag visual: dark bag arcs from player into hopper mouth.
function CONFIG.throwBagVisual(fromPos, mouth)
	if not mouth then return end
	task.spawn(function()
		pcall(function()
			local bag = Instance.new("Part")
			bag.Name = "ThrownBag"; bag.Shape = Enum.PartType.Ball
			bag.Size = Vector3.new(1.7, 1.9, 1.7)
			bag.Color = Color3.fromRGB(38, 42, 40); bag.Material = Enum.Material.Fabric
			bag.Anchored = true; bag.CanCollide = false; bag.CanQuery = false
			bag.CFrame = CFrame.new(fromPos + Vector3.new(0, 2.5, 0))
			bag.Parent = Workspace
			local target = mouth.Position + Vector3.new(0, 0.6, 0)
			local start = bag.Position
			for i = 1, 18 do
				local t = i / 18
				local pos = start:Lerp(target, t)
					+ Vector3.new(0, math.sin(t * math.pi) * 4.5, 0)
				bag.CFrame = CFrame.new(pos) * CFrame.Angles(t * 5, t * 3, 0)
				task.wait(0.035)
			end
			bag:Destroy()
		end)
	end)
end

-- Round 8: 3D category shape badge (white geometry, readable in
-- grayscale). Front-plane badge at (x,y,z) facing ry, scale ~1.
local function catShapeBadge(parent, cat, x, y, z, ry, sc)
	sc = sc or 1
	local c, sn = math.cos(ry), math.sin(ry)
	local function L(lx, ly) return x + lx * c, y + ly, z - lx * sn end
	local white = C.white
	local function bar(lx, ly, len, ang)
		local px, py, pz = L(lx * sc, ly * sc)
		local b = box(parent, len * sc, 0.24 * sc, 0.16, px, py, pz, white,
			Enum.Material.SmoothPlastic,
			{ ry = ry, noJitter = true, shadow = false, name = "CatShape_" .. cat })
		b.CFrame = b.CFrame * CFrame.Angles(0, 0, ang)
		return b
	end
	if cat == "recycle" then -- triangle outline
		bar(0, -0.62, 1.7, 0); bar(-0.42, 0.05, 1.55, 1.05); bar(0.42, 0.05, 1.55, -1.05)
	elseif cat == "trash" then -- square outline
		bar(0, 0.68, 1.5, 0); bar(0, -0.68, 1.5, 0)
		bar(-0.68, 0, 1.5, math.pi / 2); bar(0.68, 0, 1.5, math.pi / 2)
	elseif cat == "compost" then -- leaf: flattened ball + stem vein
		local px, py, pz = L(0, 0.1 * sc)
		local leaf = ball(parent, 1.5 * sc, 1.9 * sc, 0.22, px, py, pz, white,
			Enum.Material.SmoothPlastic,
			{ ry = ry, noJitter = true, shadow = false, name = "CatShape_" .. cat })
		leaf.CFrame = leaf.CFrame * CFrame.Angles(0, 0, 0.6)
		bar(0, -0.15, 1.9, 1.05)
	else -- hazard: diamond outline + exclamation bar/dot
		bar(-0.42, 0.42, 1.25, -0.78); bar(0.42, 0.42, 1.25, 0.78)
		bar(-0.42, -0.42, 1.25, 0.78); bar(0.42, -0.42, 1.25, -0.78)
		bar(0, 0.28, 0.85, math.pi / 2)
		local px, py, pz = L(0, -0.42 * sc)
		ball(parent, 0.3 * sc, 0.3 * sc, 0.18, px, py, pz, white,
			Enum.Material.SmoothPlastic,
			{ ry = ry, noJitter = true, shadow = false, name = "CatShape_" .. cat })
	end
end
-- sorting bin: tapered body, rim, lid ajar, label, wheels, slot glow strip
local function sortingBin(parent, x, z, ry, cat, y)
	y = y or 0
	local info = CAT_INFO[cat]
	local g = model(parent, "Bin_" .. cat)
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, y + ly, z - lx * s + lz * c end
	local px, py, pz = L(0, 2.15, 0)
	box(g, 4.3, 4.3, 3.7, px, py, pz, info.color, Enum.Material.Metal, { ry = ry, collide = true, name = "BinBody" })
	px, py, pz = L(0, 0.55, 0); box(g, 3.7, 1.1, 3.1, px, py, pz, info.dark, Enum.Material.Metal, { ry = ry })
	for i = -1, 1 do px, py, pz = L(i * 1.35, 2.3, 1.88) box(g, 0.34, 3.5, 0.18, px, py, pz, info.dark, Enum.Material.Metal, { ry = ry }) end
	px, py, pz = L(0, 4.45, 0); box(g, 4.65, 0.42, 4.05, px, py, pz, info.dark, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, 4.72, -0.25)
	local mouth = box(g, 3.8, 0.3, 3.1, px, py, pz, Color3.fromRGB(30, 32, 34), Enum.Material.Metal, { ry = ry, name = "BinMouth" })
	px, py, pz = L(0, 5.5, -2.15) -- lid propped open behind
	local lid = box(g, 4.4, 0.3, 3.4, px, py, pz, info.dark, Enum.Material.Metal, { ry = ry })
	lid.CFrame = lid.CFrame * CFrame.Angles(math.rad(-62), 0, 0)
	px, py, pz = L(0, 3.35, 1.93)
	local lab = box(g, 3.5, 1.25, 0.14, px, py, pz, C.white, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true, name = "BinLabel" })
	local gui = Instance.new("SurfaceGui"); gui.Face = Enum.NormalId.Back; gui.Parent = lab -- label plate faces +Z local
	local tl = Instance.new("TextLabel"); tl.Size = UDim2.fromScale(1, 1); tl.BackgroundTransparency = 1
	tl.Text = info.symbol .. " " .. info.label; tl.TextScaled = true; tl.Font = Enum.Font.GothamBold; tl.TextColor3 = info.dark; tl.Parent = gui
	px, py, pz = L(0, 4.05, 1.94)
	box(g, 3.9, 0.34, 0.12, px, py, pz, C.white, Enum.Material.Neon, { ry = ry, noJitter = true, name = "BinGlow" })
	for i = -2, 2 do -- workb hazard band
		px, py, pz = L(i * 0.82, 0.95, 1.9)
		box(g, 0.62, 0.5, 0.12, px, py, pz,
			i % 2 == 0 and Color3.fromRGB(255, 196, 64) or Color3.fromRGB(40, 42, 46),
			Enum.Material.SmoothPlastic, { ry = ry + (i % 2 == 0 and 0.5 or -0.5), noJitter = true, name = "BinHazard" })
	end
	px, py, pz = L(0, 4.9, -0.25)
	box(g, 3.95, 0.16, 3.25, px, py, pz, info.color, Enum.Material.Neon, { ry = ry, noJitter = true, name = "BinMouthRim" })
	for _, sx in ipairs({ -1.55, 1.55 }) do
		local wx, wy, wz = L(sx, 0.62, -1.55); wheel(g, wx, wy, wz, 1.25, ry)
		px, py, pz = L(sx, 0.35, 1.55); box(g, 0.5, 0.7, 0.5, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	end
	px, py, pz = L(0, 3.9, -2.05); cyl(g, 3.4, 0.3, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, rz = 0 })
	px, py, pz = L(0, 0.42, 2.15); box(g, 1.7, 0.22, 0.85, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry, name = "BinPedal" })
	for _, sx in ipairs({ -2.18, 2.18 }) do px, py, pz = L(sx, 2.3, 0) box(g, 0.16, 3.4, 0.5, px, py, pz, info.dark, Enum.Material.Metal, { ry = ry }) end
	px, py, pz = L(1.42, 1.55, 1.98)
	catShapeBadge(g, cat, px, py, pz, ry, 0.95) -- shape, not just color
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.fromOffset(120, 34)
	bb.StudsOffset = V(0, 3.4, 0); bb.AlwaysOnTop = false; bb.MaxDistance = 45; bb.Parent = mouth
	local bl = Instance.new("TextLabel"); bl.Size = UDim2.fromScale(1, 1); bl.BackgroundTransparency = 0.25
	bl.BackgroundColor3 = info.dark; bl.Text = info.symbol .. "-" .. info.shape .. " " .. info.label; bl.TextScaled = true
	bl.Font = Enum.Font.GothamBold; bl.TextColor3 = C.white; bl.Parent = bb
	return g, mouth
end
local function dumpster(parent, x, z, ry, color, y)
	y = y or 0
	local g = model(parent, "Dumpster")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, y + ly, z - lx * s + lz * c end
	local px, py, pz = L(0, 2.7, 0); box(g, 11, 5.4, 5.6, px, py, pz, color, Enum.Material.Metal, { ry = ry, collide = true })
	for i = -3, 3 do px, py, pz = L(i * 1.5, 2.7, 2.85) box(g, 0.4, 4.8, 0.2, px, py, pz, jitterColor(color, 0.3), Enum.Material.Metal, { ry = ry }) end
	for _, sx in ipairs({ -2.8, 2.8 }) do
		px, py, pz = L(sx, 5.75, -0.4); box(g, 5.3, 0.4, 4.6, px, py, pz, jitterColor(color, 0.2), Enum.Material.Metal, { ry = ry })
		px, py, pz = L(sx, 6.05, -0.4); box(g, 4.6, 0.28, 0.5, px, py, pz, C.iron, Enum.Material.Metal, { ry = ry })
	end
	for _, sx in ipairs({ -4.6, 4.6 }) do for _, sz in ipairs({ -2.1, 2.1 }) do
		local wx, wy, wz = L(sx, 0.62, sz); wheel(g, wx, wy, wz, 1.25, ry)
	end end
	px, py, pz = L(0, 3.6, 2.92)
	local lab = box(g, 5.5, 1.5, 0.14, px, py, pz, C.white, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
	local gui = Instance.new("SurfaceGui"); gui.Face = Enum.NormalId.Back; gui.Parent = lab -- label plate faces +Z local
	local tl = Instance.new("TextLabel"); tl.Size = UDim2.fromScale(1, 1); tl.BackgroundTransparency = 1
	tl.Text = "CITY CLEANUP"; tl.TextScaled = true; tl.Font = Enum.Font.GothamBold; tl.TextColor3 = C.depotGreen; tl.Parent = gui
	return g
end
-- window with header/sill/mullions/reflective glass, on a wall facing +Z local
local function windowUnit(parent, x, y, z, ry, w, h, lit)
	local g = model(parent, "Window")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, y + ly, z - lx * s + lz * c end
	local px, py, pz = L(0, 0, 0.12)
	box(g, w, h, 0.24, px, py, pz, lit and Color3.fromRGB(226, 204, 160) or C.glass, Enum.Material.Glass,
		{ ry = ry, transp = lit and 0.05 or 0.3, refl = 0.35, noJitter = true })
	px, py, pz = L(0, h / 2 + 0.28, 0.22); box(g, w + 0.7, 0.55, 0.5, px, py, pz, C.concrete, Enum.Material.Concrete, { ry = ry })
	px, py, pz = L(0, -h / 2 - 0.22, 0.3); box(g, w + 0.7, 0.42, 0.72, px, py, pz, C.concrete, Enum.Material.Concrete, { ry = ry })
	for _, sx in ipairs({ -w / 2 - 0.18, w / 2 + 0.18 }) do px, py, pz = L(sx, 0, 0.2) box(g, 0.4, h + 0.4, 0.44, px, py, pz, C.concrete, Enum.Material.Concrete, { ry = ry }) end
	px, py, pz = L(0, 0, 0.28); box(g, 0.22, h, 0.2, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry })
	px, py, pz = L(0, h * 0.18, 0.28); box(g, w, 0.22, 0.2, px, py, pz, C.steelDark, Enum.Material.Metal, { ry = ry })
	return g
end
local function npc(parent, x, z, ry, shirt, pants, skin, hat)
	if #npcs >= CONFIG.MaxNPCs then -- perf cap: reuse a hidden dummy entry
		return { model = model(parent, "NPC_CAPPED"), parts = {}, x = x, z = z, ry = ry,
			phase = 0, patrol = nil, baseOff = { x = OFF.x, z = OFF.z }, role = "capped",
			reaction = nil, reactionUntil = 0, waveAt = 0 }
	end
	local g = model(parent, "NPC")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, ly, lz) return x + lx * c + lz * s, ly, z - lx * s + lz * c end
	local parts = {}
	local function add(name, sx, sy, sz, lx, ly, lz, color, mat, shape)
		local px, py, pz = L(lx, ly, lz)
		local p
		if shape == "ball" then p = ball(g, sx, sy, sz, px, py, pz, color, mat, { ry = ry })
		elseif shape == "cyl" then p = cyl(g, sy, sx, px, py, pz, color, mat, {})
		else p = box(g, sx, sy, sz, px, py, pz, color, mat, { ry = ry }) end
		p.Name = name; parts[name] = { p = p, lx = lx, ly = ly, lz = lz }
		return p
	end
	add("LegL", 0.78, 2.5, 0.85, -0.55, 1.45, 0, pants, Enum.Material.Fabric)
	add("LegR", 0.78, 2.5, 0.85, 0.55, 1.45, 0, pants, Enum.Material.Fabric)
	add("ShoeL", 0.85, 0.42, 1.35, -0.55, 0.21, 0.22, C.iron, Enum.Material.Rubber)
	add("ShoeR", 0.85, 0.42, 1.35, 0.55, 0.21, 0.22, C.iron, Enum.Material.Rubber)
	add("Torso", 2.15, 2.7, 1.15, 0, 4.05, 0, shirt, Enum.Material.Fabric)
	add("VestStripe", 2.22, 0.42, 1.22, 0, 3.85, 0, Color3.fromRGB(206, 198, 120), Enum.Material.Fabric)
	add("VestFront", 1.9, 2.2, 0.18, 0, 4.25, 0.62, Color3.fromRGB(216, 150, 62), Enum.Material.Fabric)
	add("VestBack", 1.9, 2.2, 0.18, 0, 4.25, -0.62, Color3.fromRGB(216, 150, 62), Enum.Material.Fabric)
	add("VestStripeF", 1.92, 0.34, 0.2, 0, 3.85, 0.64, Color3.fromRGB(240, 236, 210), Enum.Material.Fabric)
	add("Belt", 2.2, 0.4, 1.2, 0, 2.82, 0, C.iron, Enum.Material.Leather)
	add("Buckle", 0.55, 0.34, 0.14, 0, 2.82, 0.64, C.amber, Enum.Material.Metal)
	add("Collar", 1.15, 0.42, 0.95, 0, 5.55, 0, shirt, Enum.Material.Fabric)
	add("ArmL", 0.66, 2.5, 0.72, -1.45, 4.0, 0, shirt, Enum.Material.Fabric)
	add("ArmR", 0.66, 2.5, 0.72, 1.45, 4.0, 0, shirt, Enum.Material.Fabric)
	add("HandL", 0.64, 0.74, 0.64, -1.45, 2.55, 0, Color3.fromRGB(196, 150, 62), Enum.Material.Fabric, "ball") -- work gloves
	add("HandR", 0.64, 0.74, 0.64, 1.45, 2.55, 0, Color3.fromRGB(196, 150, 62), Enum.Material.Fabric, "ball")
	add("SleeveL", 0.78, 0.8, 0.84, -1.45, 3.05, 0, shirt, Enum.Material.Fabric)
	add("SleeveR", 0.78, 0.8, 0.84, 1.45, 3.05, 0, shirt, Enum.Material.Fabric)
	add("Head", 1.35, 1.45, 1.3, 0, 6.15, 0, skin, Enum.Material.SmoothPlastic, "ball")
	add("EyeL", 0.17, 0.22, 0.1, -0.32, 6.32, 0.64, C.iron, Enum.Material.SmoothPlastic, "ball")
	add("EyeR", 0.17, 0.22, 0.1, 0.32, 6.32, 0.64, C.iron, Enum.Material.SmoothPlastic, "ball")
	add("BrowL", 0.34, 0.09, 0.1, -0.32, 6.52, 0.64, C.iron, Enum.Material.Fabric)
	add("BrowR", 0.34, 0.09, 0.1, 0.32, 6.52, 0.64, C.iron, Enum.Material.Fabric)
	add("EarL", 0.18, 0.34, 0.3, -0.7, 6.12, 0, skin, Enum.Material.SmoothPlastic, "ball")
	add("EarR", 0.18, 0.34, 0.3, 0.7, 6.12, 0, skin, Enum.Material.SmoothPlastic, "ball")
	add("Mouth", 0.5, 0.1, 0.1, 0, 5.78, 0.64, Color3.fromRGB(150, 92, 80), Enum.Material.SmoothPlastic)
	add("Nose", 0.22, 0.3, 0.22, 0, 6.05, 0.68, skin, Enum.Material.SmoothPlastic, "ball")
	-- round 3 depth: deterministic variant per NPC (no two crew alike)
	local variant = math.floor(math.abs(x * 7 + z * 13)) % 4
	local hairCol = ({ Color3.fromRGB(70, 52, 40), Color3.fromRGB(36, 32, 30),
		Color3.fromRGB(150, 116, 82), Color3.fromRGB(110, 62, 44) })[variant + 1]
	add("CheekL", 0.3, 0.22, 0.1, -0.48, 5.95, 0.6, Color3.fromRGB(214, 150, 128), Enum.Material.SmoothPlastic, "ball")
	add("CheekR", 0.3, 0.22, 0.1, 0.48, 5.95, 0.6, Color3.fromRGB(214, 150, 128), Enum.Material.SmoothPlastic, "ball")
	add("JacketL", 0.62, 2.3, 0.16, -0.72, 4.2, 0.66, shirt, Enum.Material.Fabric) -- open jacket panels over vest
	add("JacketR", 0.62, 2.3, 0.16, 0.72, 4.2, 0.66, shirt, Enum.Material.Fabric)
	add("Badge", 0.42, 0.3, 0.1, -0.72, 4.95, 0.78, C.white, Enum.Material.SmoothPlastic)
	add("PocketL", 0.55, 0.6, 0.14, -0.6, 2.15, 0.48, pants, Enum.Material.Fabric)
	add("PocketR", 0.55, 0.6, 0.14, 0.6, 2.15, 0.48, pants, Enum.Material.Fabric)
	add("KneeL", 0.84, 0.7, 0.2, -0.55, 1.35, 0.48, C.iron, Enum.Material.Rubber)
	add("KneeR", 0.84, 0.7, 0.2, 0.55, 1.35, 0.48, C.iron, Enum.Material.Rubber)
	add("BootCuffL", 0.9, 0.5, 0.95, -0.55, 0.62, 0.05, C.iron, Enum.Material.Leather)
	add("BootCuffR", 0.9, 0.5, 0.95, 0.55, 0.62, 0.05, C.iron, Enum.Material.Leather)
	add("PouchL", 0.62, 0.85, 0.4, -0.95, 2.45, 0.45, C.woodDark, Enum.Material.Leather)
	add("PouchR", 0.62, 0.85, 0.4, 0.95, 2.45, 0.45, C.woodDark, Enum.Material.Leather)
	add("AnkleBandL", 0.86, 0.3, 0.94, -0.55, 0.98, 0.02, Color3.fromRGB(240, 236, 210), Enum.Material.Fabric)
	add("AnkleBandR", 0.86, 0.3, 0.94, 0.55, 0.98, 0.02, Color3.fromRGB(240, 236, 210), Enum.Material.Fabric)
	add("NameStripe", 0.7, 0.16, 0.1, -0.72, 4.95, 0.84, C.depotGreen, Enum.Material.Fabric)
	add("CuffL", 0.76, 0.42, 0.82, -1.45, 2.95, 0, C.depotGreen, Enum.Material.Fabric)
	add("CuffR", 0.76, 0.42, 0.82, 1.45, 2.95, 0, C.depotGreen, Enum.Material.Fabric)
	if variant == 1 then -- beard
		add("Beard", 0.95, 0.7, 0.3, 0, 5.62, 0.58, hairCol, Enum.Material.Fabric, "ball")
	elseif variant == 2 then -- bun / ponytail
		add("HairBun", 0.62, 0.62, 0.62, 0, 6.95, -0.62, hairCol, Enum.Material.Fabric, "ball")
		add("HairBack", 1.2, 1.5, 0.35, 0, 6.0, -0.62, hairCol, Enum.Material.Fabric, "ball")
	elseif variant == 3 then -- glasses (site hosts read the clipboard)
		add("GlassL", 0.44, 0.36, 0.08, -0.32, 6.32, 0.7, C.glass, Enum.Material.Glass)
		add("GlassR", 0.44, 0.36, 0.08, 0.32, 6.32, 0.7, C.glass, Enum.Material.Glass)
		add("GlassBridge", 0.3, 0.08, 0.08, 0, 6.4, 0.7, C.iron, Enum.Material.Metal)
	end
	add("SideburnL", 0.2, 0.8, 0.5, -0.68, 6.35, -0.1, hairCol, Enum.Material.Fabric)
	add("SideburnR", 0.2, 0.8, 0.5, 0.68, 6.35, -0.1, hairCol, Enum.Material.Fabric)
	if hat == "hard" then -- site host: clipboard
		add("Clipboard", 1.15, 1.55, 0.14, -1.45, 2.7, 0.55, C.woodDark, Enum.Material.Wood)
		add("ClipPaper", 0.95, 1.3, 0.16, -1.45, 2.72, 0.57, C.white, Enum.Material.Fabric)
	else -- crew: mini grabber in right hand
		add("GrabPole", 0.18, 0.18, 3.4, 1.45, 2.2, 1.5, C.steel, Enum.Material.Metal)
		add("GrabHead", 0.55, 0.45, 0.7, 1.45, 1.55, 3.1, C.redMuted, Enum.Material.Metal)
	end
	if hat == "cap" then
		add("Cap", 1.5, 0.55, 1.45, 0, 6.85, 0, C.depotGreen, Enum.Material.Fabric, "ball")
		add("Brim", 1.35, 0.16, 0.95, 0, 6.62, 0.95, C.depotGreen, Enum.Material.Fabric)
	elseif hat == "hard" then
		add("HardHat", 1.65, 0.8, 1.6, 0, 6.9, 0, C.amber, Enum.Material.SmoothPlastic, "ball")
		add("HatBrim", 1.95, 0.16, 1.9, 0, 6.62, 0, C.amber, Enum.Material.SmoothPlastic, "cyl")
	else
		add("Hair", 1.45, 0.75, 1.4, 0, 6.75, -0.08, pick({ Color3.fromRGB(70, 52, 40), Color3.fromRGB(40, 36, 34), Color3.fromRGB(140, 110, 80) }), Enum.Material.Fabric, "ball")
	end
	local entry = { model = g, parts = parts, x = x, z = z, ry = ry, phase = rng:NextNumber(0, 6),
		patrol = nil, baseOff = { x = OFF.x, z = OFF.z },
		role = hat == "hard" and "host" or "crew", reaction = nil, reactionUntil = 0, waveAt = 0,
		reactAt = 0, sayText = nil, sayUntil = 0, sayShown = nil, chatterAt = 0, variant = variant }
	-- wave 2: speech bubble (personality lines). BillboardGui on the head,
	-- MaxDistance caps render cost; server toggles Enabled only on change.
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "SpeechBubble"; bubble.Size = UDim2.fromOffset(230, 56)
	bubble.StudsOffset = Vector3.new(0, 2.9, 0); bubble.MaxDistance = 45
	bubble.AlwaysOnTop = false; bubble.Enabled = false
	bubble.Parent = parts.Head.p
	local bl = Instance.new("TextLabel")
	bl.Name = "Line"; bl.Size = UDim2.fromScale(1, 1)
	bl.BackgroundColor3 = Color3.fromRGB(250, 246, 236); bl.BackgroundTransparency = 0.08
	bl.TextColor3 = Color3.fromRGB(38, 44, 40); bl.Font = Enum.Font.GothamBold
	bl.TextSize = 15; bl.TextWrapped = true; bl.Text = ""
	bl.Parent = bubble
	entry.bubble = bubble; entry.bubbleLabel = bl
	table.insert(npcs, entry)
	return entry
end

---------------------------------------------------------------- TRASH ITEMS
-- Every item is a small detailed model (never a plain block): crumpled
-- cans are dented cylinders with rims, bottles have necks/caps/labels,
-- bags are squashed spheres with tied knots, tires are segmented treads.
local function itemFrame(x, z, ry)
	local c, s = math.cos(ry), math.sin(ry)
	return function(lx, ly, lz) return x + lx * c + lz * s, ly, z - lx * s + lz * c end
end
local TRASH_TYPES = {}
local function defType(id, label, cat, opts, build)
	opts = opts or {}
	TRASH_TYPES[id] = { id = id, label = label, cat = cat, heavy = opts.heavy or false,
		metal = opts.metal or false, small = opts.small ~= false, build = build }
end
defType("can", "Soda can", "recycle", { metal = true }, function(g, L, ry)
	local col = pick({ Color3.fromRGB(172, 70, 62), Color3.fromRGB(70, 110, 158), Color3.fromRGB(84, 140, 96), C.steel })
	local x, y, z = L(0, 0.62, 0)
	cyl(g, 1.15, 0.78, x, y, z, col, Enum.Material.Metal, { rz = math.rad(90) + rng:NextNumber(-0.35, 0.35), ry = ry, refl = 0.25 })
	x, y, z = L(0.18, 0.55, 0.12) -- crumple dent: squashed second segment
	ball(g, 0.72, 0.62, 0.72, x, y, z, jitterColor(col, 0.3), Enum.Material.Metal, { refl = 0.2 })
	x, y, z = L(0, 1.22, 0); disc(g, 0.62, 0.1, x, y, z, C.steel, Enum.Material.Metal, { refl = 0.35 })
	x, y, z = L(0, 0.68, 0); disc(g, 0.84, 0.34, x, y, z, C.white, Enum.Material.SmoothPlastic, { noJitter = true })
end)
defType("bottle", "Glass bottle", "recycle", {}, function(g, L, ry)
	local col = pick({ Color3.fromRGB(84, 132, 96), Color3.fromRGB(120, 92, 60), Color3.fromRGB(96, 140, 160) })
	local x, y, z = L(0, 0.85, 0)
	post(g, 1.7, 0.82, x, y, z, col, Enum.Material.Glass, { transp = 0.28, refl = 0.3 })
	x, y, z = L(0, 1.95, 0); ball(g, 0.8, 0.62, 0.8, x, y, z, col, Enum.Material.Glass, { transp = 0.28 })
	x, y, z = L(0, 2.42, 0); post(g, 0.75, 0.4, x, y, z, col, Enum.Material.Glass, { transp = 0.28 })
	x, y, z = L(0, 2.86, 0); post(g, 0.22, 0.46, x, y, z, C.amber, Enum.Material.Metal)
	x, y, z = L(0, 0.95, 0); disc(g, 0.88, 0.72, x, y, z, C.cream, Enum.Material.Fabric)
end)
defType("plastic_bottle", "Plastic bottle", "recycle", {}, function(g, L, ry)
	local x, y, z = L(0, 0.8, 0)
	post(g, 1.6, 0.85, x, y, z, Color3.fromRGB(196, 220, 228), Enum.Material.Glass, { transp = 0.45, refl = 0.2 })
	for i = 0, 2 do x, y, z = L(0, 0.45 + i * 0.5, 0) disc(g, 0.92, 0.14, x, y, z, Color3.fromRGB(180, 208, 220), Enum.Material.Glass, { transp = 0.4 }) end
	x, y, z = L(0, 1.85, 0); ball(g, 0.82, 0.6, 0.82, x, y, z, Color3.fromRGB(196, 220, 228), Enum.Material.Glass, { transp = 0.45 })
	x, y, z = L(0, 2.28, 0); post(g, 0.4, 0.42, x, y, z, C.blueMuted, Enum.Material.SmoothPlastic)
	x, y, z = L(0, 0.95, 0); disc(g, 0.9, 0.62, x, y, z, C.blueMuted, Enum.Material.Fabric)
end)
defType("cardboard", "Cardboard box", "recycle", {}, function(g, L, ry)
	local col = Color3.fromRGB(178, 146, 106)
	local x, y, z = L(0, 0.85, 0)
	box(g, 2.3, 1.7, 2.0, x, y, z, col, Enum.Material.Fabric, { ry = ry })
	x, y, z = L(-0.62, 1.92, 0); wedge(g, 1.15, 0.5, 2.0, x, y, z, jitterColor(col, 0.18), Enum.Material.Fabric, { ry = ry, rz = 0.35 })
	x, y, z = L(0.72, 1.85, 0); wedge(g, 1.15, 0.45, 2.0, x, y, z, jitterColor(col, 0.18), Enum.Material.Fabric, { ry = ry + math.pi, rz = -0.2 })
	x, y, z = L(0, 1.74, 0); box(g, 0.55, 0.1, 2.02, x, y, z, Color3.fromRGB(200, 186, 158), Enum.Material.Fabric, { ry = ry })
	x, y, z = L(0, 0.9, 1.03); box(g, 1.1, 0.75, 0.06, x, y, z, C.white, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
end)
defType("newspaper", "Newspaper stack", "recycle", {}, function(g, L, ry)
	for i = 0, 4 do
		local x, y, z = L(rng:NextNumber(-0.14, 0.14), 0.14 + i * 0.17, rng:NextNumber(-0.12, 0.12))
		box(g, 2.1, 0.15, 1.55, x, y, z, i % 2 == 0 and C.white or Color3.fromRGB(216, 214, 206),
			Enum.Material.Fabric, { ry = ry + rng:NextNumber(-0.16, 0.16) })
	end
	local x, y, z = L(0, 0.98, 0); box(g, 2.16, 0.1, 0.4, x, y, z, C.amber, Enum.Material.Fabric, { ry = ry })
	x, y, z = L(-0.45, 0.92, 0); box(g, 0.85, 0.06, 1.1, x, y, z, C.steelDark, Enum.Material.SmoothPlastic, { ry = ry })
end)
defType("bag", "Trash bag", "trash", {}, function(g, L, ry)
	local col = pick({ Color3.fromRGB(52, 54, 60), Color3.fromRGB(66, 72, 80), Color3.fromRGB(58, 66, 58) })
	local x, y, z = L(0, 1.0, 0)
	ball(g, 2.35, 2.05, 2.25, x, y, z, col, Enum.Material.SmoothPlastic, { ry = ry, refl = 0.14 })
	x, y, z = L(0.55, 0.62, 0.5); ball(g, 1.25, 1.05, 1.2, x, y, z, jitterColor(col, 0.25), Enum.Material.SmoothPlastic)
	x, y, z = L(-0.5, 1.35, -0.4); ball(g, 1.1, 0.95, 1.05, x, y, z, jitterColor(col, 0.25), Enum.Material.SmoothPlastic)
	x, y, z = L(0, 2.2, 0); wedge(g, 0.62, 0.85, 0.62, x, y, z, col, Enum.Material.SmoothPlastic, { ry = ry + 0.6, rz = 0.3 })
	x, y, z = L(0, 2.02, 0); disc(g, 0.55, 0.24, x, y, z, C.amber, Enum.Material.SmoothPlastic)
end)
defType("paper_ball", "Crumpled paper", "trash", {}, function(g, L, ry)
	local x, y, z = L(0, 0.55, 0)
	ball(g, 1.15, 1.05, 1.1, x, y, z, C.white, Enum.Material.Fabric, { ry = ry })
	x, y, z = L(0.38, 0.78, 0.3); ball(g, 0.68, 0.6, 0.66, x, y, z, Color3.fromRGB(222, 220, 212), Enum.Material.Fabric)
	x, y, z = L(-0.4, 0.4, -0.28); ball(g, 0.6, 0.55, 0.58, x, y, z, Color3.fromRGB(230, 228, 220), Enum.Material.Fabric)
end)
defType("wrapper", "Food wrapper", "trash", {}, function(g, L, ry)
	local col = pick({ C.redMuted, C.amber, C.tealMuted })
	local x, y, z = L(0, 0.32, 0)
	ball(g, 1.5, 0.62, 1.05, x, y, z, col, Enum.Material.SmoothPlastic, { ry = ry, refl = 0.3 })
	x, y, z = L(0.72, 0.3, 0.2); wedge(g, 0.7, 0.4, 0.8, x, y, z, jitterColor(col, 0.3), Enum.Material.SmoothPlastic, { ry = ry + 0.7, rz = 0.4 })
	x, y, z = L(-0.68, 0.28, -0.15); wedge(g, 0.65, 0.36, 0.75, x, y, z, C.steel, Enum.Material.Metal, { ry = ry - 0.5, refl = 0.4 })
end)
defType("cup", "Coffee cup", "trash", {}, function(g, L, ry)
	local x, y, z = L(0, 0.75, 0)
	post(g, 1.5, 0.95, x, y, z, C.white, Enum.Material.Fabric, { ry = ry })
	x, y, z = L(0, 0.42, 0); post(g, 0.55, 0.82, x, y, z, Color3.fromRGB(196, 172, 140), Enum.Material.Fabric)
	x, y, z = L(0, 0.95, 0); disc(g, 1.0, 0.55, x, y, z, Color3.fromRGB(150, 112, 80), Enum.Material.Fabric)
	x, y, z = L(0, 1.58, 0); disc(g, 1.02, 0.18, x, y, z, C.cream, Enum.Material.SmoothPlastic)
	x, y, z = L(0.55, 0.16, 0.45); disc(g, 1.25, 0.07, x, y, z, Color3.fromRGB(110, 82, 58), Enum.Material.Ground, { shadow = false })
end)
defType("couch", "Old couch", "trash", { heavy = true, small = false }, function(g, L, ry)
	local col = pick({ Color3.fromRGB(126, 110, 96), Color3.fromRGB(104, 118, 110), Color3.fromRGB(138, 104, 96) })
	local x, y, z = L(0, 1.25, 0); box(g, 7.4, 1.9, 3.1, x, y, z, col, Enum.Material.Fabric, { ry = ry, collide = true })
	for i = -1, 1 do x, y, z = L(i * 2.35, 2.35, 0.25) ball(g, 2.3, 0.95, 2.6, x, y, z, jitterColor(col, 0.16), Enum.Material.Fabric, { ry = ry }) end
	x, y, z = L(0, 3.5, -1.25); box(g, 7.4, 2.7, 0.95, x, y, z, col, Enum.Material.Fabric, { ry = ry })
	for i = -1, 1 do x, y, z = L(i * 2.35, 3.65, -0.72) ball(g, 2.25, 2.2, 0.8, x, y, z, jitterColor(col, 0.16), Enum.Material.Fabric, { ry = ry }) end
	for _, sx in ipairs({ -3.85, 3.85 }) do
		x, y, z = L(sx, 2.5, 0); ball(g, 1.25, 2.6, 3.2, x, y, z, col, Enum.Material.Fabric, { ry = ry })
		x, y, z = L(sx, 3.85, 0); cyl(g, 3.1, 1.15, x, y, z, jitterColor(col, 0.14), Enum.Material.Fabric, { ry = ry, rz = 0 })
	end
	x, y, z = L(1.4, 2.95, 0.9); ball(g, 1.5, 0.55, 1.4, x, y, z, C.cream, Enum.Material.Fabric, { ry = ry + 0.5 }) -- stray cushion
	for _, sx in ipairs({ -3.2, 3.2 }) do for _, sz in ipairs({ -1.2, 1.2 }) do
		x, y, z = L(sx, 0.3, sz); post(g, 0.6, 0.42, x, y, z, C.woodDark, Enum.Material.Wood)
	end end
end)
defType("mattress", "Old mattress", "trash", { heavy = true, small = false }, function(g, L, ry)
	local x, y, z = L(0, 2.6, 0)
	box(g, 6.4, 5.2, 1.15, x, y, z, Color3.fromRGB(214, 208, 196), Enum.Material.Fabric, { ry = ry, collide = true })
	for i = -2, 2 do x, y, z = L(i * 1.25, 2.6, 0.62) box(g, 0.34, 4.9, 0.14, x, y, z, Color3.fromRGB(188, 182, 168), Enum.Material.Fabric, { ry = ry }) end
	for i = -1, 1 do x, y, z = L(0, 2.6 + i * 1.6, 0.62) box(g, 6.1, 0.3, 0.14, x, y, z, Color3.fromRGB(188, 182, 168), Enum.Material.Fabric, { ry = ry }) end
	x, y, z = L(1.6, 1.5, 0.66); disc(g, 1.9, 0.1, x, y, z, Color3.fromRGB(176, 162, 132), Enum.Material.Fabric)
	x, y, z = L(-2.9, 5.0, 0.3); wedge(g, 1.1, 1.4, 0.7, x, y, z, Color3.fromRGB(226, 220, 206), Enum.Material.Fabric, { ry = ry, rz = 0.5 })
end)
defType("apple_core", "Apple core + scraps", "compost", {}, function(g, L, ry)
	local x, y, z = L(0, 0.55, 0); ball(g, 0.85, 1.0, 0.85, x, y, z, Color3.fromRGB(232, 222, 196), Enum.Material.SmoothPlastic)
	x, y, z = L(0, 1.12, 0); ball(g, 0.95, 0.45, 0.95, x, y, z, Color3.fromRGB(168, 66, 58), Enum.Material.SmoothPlastic)
	x, y, z = L(0, 0.14, 0); ball(g, 0.9, 0.4, 0.9, x, y, z, Color3.fromRGB(168, 66, 58), Enum.Material.SmoothPlastic)
	x, y, z = L(0.08, 1.5, 0); cyl(g, 0.55, 0.13, x, y, z, C.bark, Enum.Material.Wood, { rz = math.rad(65) })
	x, y, z = L(0.75, 0.22, 0.4); ball(g, 0.8, 0.42, 0.75, x, y, z, Color3.fromRGB(196, 150, 84), Enum.Material.SmoothPlastic)
end)
defType("banana", "Banana peel", "compost", {}, function(g, L, ry)
	local col = Color3.fromRGB(214, 188, 92)
	for i = 0, 3 do
		local a = i / 4 * math.pi * 2 + ry
		local x, y, z = L(math.cos(a) * 0.62, 0.34, math.sin(a) * 0.62)
		wedge(g, 0.42, 0.5, 1.5, x, y, z, i == 2 and jitterColor(col, 0.3) or col, Enum.Material.SmoothPlastic,
			{ ry = -a + math.pi / 2, rx = 0.5 })
	end
	local x, y, z = L(0, 0.62, 0); ball(g, 0.62, 0.72, 0.62, x, y, z, Color3.fromRGB(238, 228, 190), Enum.Material.SmoothPlastic)
	x, y, z = L(0, 1.08, 0); post(g, 0.4, 0.2, x, y, z, C.bark, Enum.Material.Wood)
end)
defType("leaf_pile", "Leaf pile", "compost", {}, function(g, L, ry)
	local cols = { Color3.fromRGB(168, 116, 62), Color3.fromRGB(150, 96, 54), Color3.fromRGB(120, 128, 70), Color3.fromRGB(182, 138, 74) }
	local x, y, z = L(0, 0.55, 0); ball(g, 2.9, 1.15, 2.7, x, y, z, pick(cols), Enum.Material.Grass, { ry = ry })
	for _ = 1, 6 do
		x, y, z = L(rng:NextNumber(-1.1, 1.1), rng:NextNumber(0.75, 1.15), rng:NextNumber(-1, 1))
		wedge(g, 0.55, 0.16, 0.8, x, y, z, pick(cols), Enum.Material.Grass, { ry = rng:NextNumber(0, 3), rz = rng:NextNumber(-0.4, 0.4), shadow = false })
	end
	x, y, z = L(0.4, 0.95, -0.3); cyl(g, 1.7, 0.16, x, y, z, C.bark, Enum.Material.Wood, { ry = ry + 0.7, rz = math.rad(80) })
end)
defType("food_scraps", "Food scraps", "compost", {}, function(g, L, ry)
	local x, y, z = L(0, 0.4, 0); ball(g, 1.9, 0.8, 1.7, x, y, z, Color3.fromRGB(150, 124, 84), Enum.Material.Ground, { ry = ry })
	for _ = 1, 5 do
		x, y, z = L(rng:NextNumber(-0.7, 0.7), rng:NextNumber(0.65, 0.95), rng:NextNumber(-0.6, 0.6))
		ball(g, 0.5, 0.42, 0.5, x, y, z, pick({ Color3.fromRGB(196, 140, 70), Color3.fromRGB(120, 150, 80), Color3.fromRGB(220, 210, 180) }),
			Enum.Material.SmoothPlastic, { shadow = false })
	end
	x, y, z = L(0.85, 0.35, 0.55); cyl(g, 1.1, 0.2, x, y, z, C.white, Enum.Material.SmoothPlastic, { ry = ry, rz = math.rad(78) })
end)
defType("battery", "Car battery", "hazard", { metal = true, small = false }, function(g, L, ry)
	local x, y, z = L(0, 1.05, 0); box(g, 2.6, 2.1, 1.8, x, y, z, Color3.fromRGB(44, 46, 52), Enum.Material.SmoothPlastic, { ry = ry, collide = true })
	x, y, z = L(0, 2.22, 0); box(g, 2.4, 0.3, 1.6, x, y, z, Color3.fromRGB(58, 60, 66), Enum.Material.SmoothPlastic, { ry = ry })
	for _, sx in ipairs({ -0.85, 0.85 }) do
		x, y, z = L(sx, 2.55, 0); post(g, 0.5, 0.42, x, y, z, C.steel, Enum.Material.Metal, { refl = 0.3 })
		x, y, z = L(sx, 2.42, 0); disc(g, 0.62, 0.2, x, y, z, sx < 0 and C.iron or C.redMuted, Enum.Material.SmoothPlastic)
	end
	x, y, z = L(0, 1.15, 0.93); box(g, 1.7, 1.0, 0.08, x, y, z, C.amber, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
	x, y, z = L(0, 2.75, 0); cyl(g, 1.9, 0.18, x, y, z, C.iron, Enum.Material.Metal, { ry = ry, rz = 0 })
end)
defType("paint_can", "Paint can", "hazard", { metal = true }, function(g, L, ry)
	local col = pick({ C.blueMuted, C.redMuted, C.tealMuted })
	local x, y, z = L(0, 0.85, 0); post(g, 1.7, 1.35, x, y, z, C.steel, Enum.Material.Metal, { refl = 0.2 })
	x, y, z = L(0, 0.85, 0); disc(g, 1.42, 0.85, x, y, z, col, Enum.Material.SmoothPlastic)
	x, y, z = L(0, 1.76, 0); disc(g, 1.28, 0.14, x, y, z, jitterColor(col, 0.2), Enum.Material.SmoothPlastic, { refl = 0.25 })
	x, y, z = L(0.68, 1.15, 0.2); ball(g, 0.34, 1.05, 0.3, x, y, z, col, Enum.Material.SmoothPlastic) -- drip
	x, y, z = L(0.95, 0.1, 0.55); disc(g, 1.5, 0.08, x, y, z, jitterColor(col, 0.15), Enum.Material.SmoothPlastic, { refl = 0.3, shadow = false })
end)
defType("oil_bottle", "Motor oil bottle", "hazard", {}, function(g, L, ry)
	local x, y, z = L(0, 1.0, 0); box(g, 1.25, 2.0, 0.95, x, y, z, Color3.fromRGB(70, 74, 84), Enum.Material.SmoothPlastic, { ry = ry })
	x, y, z = L(0.32, 2.28, 0); wedge(g, 0.75, 0.62, 0.95, x, y, z, Color3.fromRGB(70, 74, 84), Enum.Material.SmoothPlastic, { ry = ry })
	x, y, z = L(0.52, 2.72, 0); post(g, 0.34, 0.46, x, y, z, C.redMuted, Enum.Material.SmoothPlastic)
	x, y, z = L(-0.28, 1.95, 0); box(g, 0.55, 0.32, 0.7, x, y, z, Color3.fromRGB(40, 42, 48), Enum.Material.SmoothPlastic, { ry = ry })
	x, y, z = L(0, 1.05, 0.5); box(g, 1.0, 1.15, 0.07, x, y, z, C.amber, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
	x, y, z = L(0.8, 0.09, 0.5); disc(g, 1.35, 0.07, x, y, z, Color3.fromRGB(30, 28, 30), Enum.Material.SmoothPlastic, { refl = 0.5, shadow = false })
end)
defType("tire", "Old tire", "hazard", { heavy = true, small = false }, function(g, L, ry)
	local rubber = Color3.fromRGB(38, 38, 42)
	for i = 0, 13 do -- segmented tread ring, leaning against nothing
		local a = i / 14 * math.pi * 2
		local x, y, z = L(math.cos(a) * 1.55, 1.85 + math.sin(a) * 1.55, 0)
		box(g, 0.95, 0.78, 1.05, x, y, z, jitterColor(rubber, 0.22), Enum.Material.Rubber, { ry = ry, rz = a + math.pi / 2 })
	end
	local x, y, z = L(0, 1.85, 0)
	cyl(g, 0.7, 1.7, x, y, z, C.steelDark, Enum.Material.Metal, { ry = ry, rz = 0 })
	x, y, z = L(0, 1.85, 0.42); disc(g, 1.15, 0.18, x, y, z, C.steel, Enum.Material.Metal, { ry = ry })
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		x, y, z = L(math.cos(a) * 0.42, 1.85 + math.sin(a) * 0.42, 0.55)
		ball(g, 0.3, 0.3, 0.3, x, y, z, C.iron, Enum.Material.Metal)
	end
end)
defType("fridge", "Old fridge", "hazard", { heavy = true, small = false }, function(g, L, ry)
	local col = Color3.fromRGB(206, 208, 204)
	local x, y, z = L(0, 3.4, 0); box(g, 3.6, 6.8, 3.2, x, y, z, col, Enum.Material.Metal, { ry = ry, collide = true, refl = 0.1 })
	x, y, z = L(0, 5.55, 1.66); box(g, 3.35, 2.3, 0.16, x, y, z, jitterColor(col, 0.12), Enum.Material.Metal, { ry = ry })
	x, y, z = L(0, 2.5, 1.66); box(g, 3.35, 3.6, 0.16, x, y, z, jitterColor(col, 0.12), Enum.Material.Metal, { ry = ry })
	for _, hy in ipairs({ 5.2, 3.9 }) do x, y, z = L(1.45, hy, 1.95) post(g, 1.25, 0.2, x, y, z, C.steel, Enum.Material.Metal) end
	x, y, z = L(-1.1, 0.75, 1.68); box(g, 1.5, 0.85, 0.1, x, y, z, C.steelDark, Enum.Material.Metal, { ry = ry })
	for i = 0, 3 do x, y, z = L(-1.1, 0.48 + i * 0.2, 1.75) box(g, 1.35, 0.09, 0.06, x, y, z, C.iron, Enum.Material.Metal, { ry = ry }) end
	x, y, z = L(0.9, 6.1, 1.78); box(g, 0.8, 0.55, 0.06, x, y, z, C.amber, Enum.Material.SmoothPlastic, { ry = ry, noJitter = true })
end)
defType("drum", "Oil drum", "hazard", { heavy = true, small = false }, function(g, L, ry)
	local col = pick({ Color3.fromRGB(96, 110, 124), Color3.fromRGB(128, 92, 66) })
	local x, y, z = L(0, 1.75, 0)
	cyl(g, 3.5, 2.25, x, y, z, col, Enum.Material.Metal, { ry = ry, rz = math.rad(88), collide = true })
	for i = -1, 1 do x, y, z = L(0, 1.75 + i * 1.05, 0) disc(g, 2.38, 0.26, x, y, z, jitterColor(col, 0.25), Enum.Material.Metal) end
	x, y, z = L(0.7, 3.35, 0.5); post(g, 0.35, 0.5, x, y, z, C.steelDark, Enum.Material.Metal)
	x, y, z = L(1.25, 0.1, 0.8); disc(g, 1.9, 0.08, x, y, z, Color3.fromRGB(32, 30, 32), Enum.Material.SmoothPlastic, { refl = 0.5, shadow = false })
end)
defType("bagged_load", "Bagged load", "trash", { small = false }, function(g, L, ry)
	for i, off in ipairs({ { -0.85, 0.95, 0 }, { 0.85, 0.95, 0.25 }, { 0, 2.35, -0.1 } }) do
		local col = pick({ Color3.fromRGB(52, 54, 60), Color3.fromRGB(66, 72, 80) })
		local x, y, z = L(off[1], off[2], off[3])
		ball(g, 2.15, 1.9, 2.05, x, y, z, col, Enum.Material.SmoothPlastic, { ry = ry + i, refl = 0.14 })
		x, y, z = L(off[1], off[2] + 1.05, off[3]); wedge(g, 0.55, 0.75, 0.55, x, y, z, col, Enum.Material.SmoothPlastic, { ry = ry + i, rz = 0.3 })
	end
	local x, y, z = L(0, 0.32, 0); box(g, 3.6, 0.5, 3.2, x, y, z, C.wood, Enum.Material.WoodPlanks, { ry = ry })
end)
-- weighted pools per site flavour
local POOLS = {
	generic = { { "can", 16 }, { "bottle", 9 }, { "plastic_bottle", 13 }, { "cardboard", 8 }, { "newspaper", 6 },
		{ "bag", 12 }, { "paper_ball", 11 }, { "wrapper", 12 }, { "cup", 11 }, { "apple_core", 7 }, { "banana", 6 },
		{ "leaf_pile", 7 }, { "food_scraps", 6 }, { "battery", 3 }, { "paint_can", 4 }, { "oil_bottle", 4 } },
	park = { { "can", 14 }, { "plastic_bottle", 14 }, { "wrapper", 14 }, { "cup", 12 }, { "bag", 10 }, { "paper_ball", 9 },
		{ "apple_core", 11 }, { "banana", 10 }, { "leaf_pile", 13 }, { "food_scraps", 10 }, { "bottle", 7 }, { "cardboard", 6 }, { "paint_can", 2 } },
	street = { { "can", 17 }, { "cup", 15 }, { "wrapper", 15 }, { "paper_ball", 12 }, { "bag", 12 }, { "cardboard", 11 },
		{ "newspaper", 10 }, { "plastic_bottle", 11 }, { "bottle", 8 }, { "oil_bottle", 5 }, { "battery", 4 }, { "apple_core", 5 } },
	beach = { { "can", 16 }, { "plastic_bottle", 16 }, { "bottle", 11 }, { "wrapper", 13 }, { "cup", 10 }, { "bag", 11 },
		{ "paper_ball", 7 }, { "apple_core", 8 }, { "banana", 7 }, { "food_scraps", 8 }, { "cardboard", 6 }, { "paint_can", 3 } },
	alley = { { "bag", 17 }, { "cardboard", 15 }, { "can", 13 }, { "bottle", 11 }, { "newspaper", 9 }, { "paper_ball", 10 },
		{ "battery", 7 }, { "paint_can", 8 }, { "oil_bottle", 8 }, { "wrapper", 9 }, { "cup", 8 }, { "food_scraps", 6 } },
	festival = { { "cup", 18 }, { "wrapper", 17 }, { "can", 16 }, { "plastic_bottle", 14 }, { "paper_ball", 11 },
		{ "bag", 12 }, { "food_scraps", 12 }, { "apple_core", 8 }, { "banana", 7 }, { "cardboard", 8 }, { "bottle", 6 } },
}
local HEAVY_POOL = { "couch", "mattress", "tire", "fridge", "drum", "tire", "couch", "drum" }

---------------------------------------------------------------- HUB DEPOT
local function perimeter(parent, w, d, style, h)
	fenceRun(parent, -w / 2, -d / 2, w / 2, -d / 2, h, style)
	fenceRun(parent, -w / 2, d / 2, -26, d / 2, h, style)
	fenceRun(parent, 26, d / 2, w / 2, d / 2, h, style)
	fenceRun(parent, -w / 2, -d / 2, -w / 2, d / 2, h, style)
	fenceRun(parent, w / 2, -d / 2, w / 2, d / 2, h, style)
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
	local WHEEL_NAMES = { VehicleWheel = true, VehicleHub = true, VehicleLug = true }
	local TIRE_NAME = "VehicleWheel"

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
		-- Round 6: driver + passenger both re-seated every step.
		for _, occ in ipairs({ { entry.driver, entry.seat },
				{ entry.passenger, entry.passengerSeat } }) do
			local root = occ[1] and occ[1].Character
				and occ[1].Character:FindFirstChild("HumanoidRootPart")
			if root and occ[2] then
				-- character forward is HRP -Z; yaw + pi faces vehicle front (+Z local)
				root.CFrame = origin * CFrame.new(occ[2])
					* CFrame.Angles(0, math.pi, 0)
			end
		end
	end
	vehicle.applyTransform = applyTransform

	local function blockedAt(entry, pos, yaw, sizeOverride)
		local ok, parts = pcall(function()
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local excl = { entry.model }
			for _, occ in ipairs({ entry.driver, entry.passenger }) do
				if occ and occ.Character then table.insert(excl, occ.Character) end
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
						if nm == "NPC" or nm == "Person" or string.sub(nm, 1, 4) == "NPC_" then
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
		-- Parked decoration: prompts (never created now) would only
		-- ever read as parked, never drive/ride.
		if entry.prompt then
			entry.prompt.ActionText = "Parked " .. entry.shortLabel
			entry.prompt.ObjectText = entry.label .. " - parked decoration"
		end
		if entry.passengerPrompt then
			entry.passengerPrompt.ActionText = "Parked " .. entry.shortLabel
			entry.passengerPrompt.ObjectText = entry.label .. " - parked decoration"
		end
	end

	-- register(model, pos, yaw, opts): pos/yaw = model build origin.
	-- opts: label, shortLabel, bounds {x0,z0,x1,z1}, halfW, halfL,
	-- halfH, seat Vector3, promptAt Vector3, maxF, maxR, accel,
	-- driveable (default true), autopilot table, canEnter(player)->ok,msg
	function vehicle.register(model, pos, yaw, opts)
		-- Bobby Jan 1: vehicles are decorative parked assets only.
		-- Registration disabled: no seat/prompt/drive path can be created.
		do return nil end -- (dead code below kept for reference)
		opts = opts or {}
		local entry = {
			model = model, pos = Vector3.new(pos.X, 0, pos.Z), yaw = yaw,
			homePos = Vector3.new(pos.X, 0, pos.Z), homeYaw = yaw,
			speed = 0, steerVis = 0, spin = 0, pitch = 0, roll = 0,
			throttle = 0, steer = 0, brake = false, driver = nil,
			bounds = opts.bounds, label = opts.label or "Vehicle",
			shortLabel = opts.shortLabel or "vehicle",
			halfW = opts.halfW or 3.4, halfL = opts.halfL or 7.5,
			halfH = opts.halfH or 3, seat = opts.seat,
			maxF = opts.maxF or 32, maxR = opts.maxR or 13,
			accel = opts.accel or 22, wheelR = opts.wheelR or 1.4,
			driveable = opts.driveable ~= false,
			autopilot = opts.autopilot, canEnter = opts.canEnter,
			parts = {}, lastInputAt = 0, stateAcc = 0, blockedToastAt = 0,
			beaconAngle = 0,
			-- Round 6 passenger + auto-return
			passenger = nil, passengerSeat = opts.passengerSeat,
			emptySince = os.clock(), lastDriveRemoteAt = {},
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
		if entry.driveable and opts.promptAt then
			local anchor = (function()
				local lp = opts.promptAt
				local cy, sy = math.cos(yaw), math.sin(yaw)
				return box(model, 2, 2, 2,
					pos.X + lp.X * cy + lp.Z * sy, lp.Y,
					pos.Z - lp.X * sy + lp.Z * cy, C.white,
					Enum.Material.SmoothPlastic,
					{ transp = 1, shadow = false, query = false,
						name = "VehiclePromptAnchor" })
			end)()
			table.insert(entry.parts, { part = anchor,
				localCF = CFrame.new(opts.promptAt) })
			entry.anchor = anchor
			entry.prompt = prompt(anchor,
				"Parked " .. entry.shortLabel,
				entry.label .. " - parked decoration", 14,
				function(player) vehicle.toggle(player, entry) end, 0.6)
			pcall(function() model:SetAttribute("DriveableVehicle", true) end)
			-- Round 6 passenger prompt on the opposite door.
			if CONFIG.Vehicle.PassengerEnabled and opts.passengerSeat
					and opts.passengerPromptAt then
				local lp = opts.passengerPromptAt
				local cy, sy = math.cos(yaw), math.sin(yaw)
				local panchor = box(model, 2, 2, 2,
					pos.X + lp.X * cy + lp.Z * sy, lp.Y,
					pos.Z - lp.X * sy + lp.Z * cy, C.white,
					Enum.Material.SmoothPlastic,
					{ transp = 1, shadow = false, query = false,
						name = "VehiclePassengerPromptAnchor" })
				table.insert(entry.parts, { part = panchor,
					localCF = CFrame.new(opts.passengerPromptAt) })
				entry.passengerAnchor = panchor
				entry.passengerPrompt = prompt(panchor,
					"Parked " .. entry.shortLabel,
					entry.label .. " - parked decoration", 14,
					function(player) vehicle.togglePassenger(player, entry) end, 0.6)
			end
		end
		table.insert(vehicle.list, entry)
		if opts.hub then vehicle.hub = entry end
		return entry
	end

	-- Round 6 shared occupant seat/unseat (driver + passenger).
	local function seatOccupant(player, entry, isPassenger)
		do return false end -- parked decoration only: seating hard-disabled
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if isPassenger then entry.passenger = player else entry.driver = player end
		vehicle.byPlayer[player] = entry
		entry.emptySince = nil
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
			if isPassenger then entry.passengerDiedConn = conn
			else entry.diedConn = conn end
		end
		promptText(entry)
		applyTransform(entry)
		if broadcastState then broadcastState() end
	end
	local function unseatOccupant(player, entry, place, isPassenger)
		vehicle.byPlayer[player] = nil
		if isPassenger then entry.passenger = nil else entry.driver = nil end
		local connKey = isPassenger and "passengerDiedConn" or "diedConn"
		if entry[connKey] then
			pcall(function() entry[connKey]:Disconnect() end)
			entry[connKey] = nil
		end
		if not entry.driver and not entry.passenger then
			entry.emptySince = os.clock() -- auto-return clock starts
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
			local cy, sy = math.cos(entry.yaw), math.sin(entry.yaw)
			local seatVec = isPassenger and entry.passengerSeat or entry.seat
			local seatZ = seatVec and seatVec.Z or 0
			local side = (seatVec and seatVec.X < 0) and -1 or 1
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
	end
	local function occupantGuards(player, entry)
		if entry.dead or not entry.model or not entry.model.Parent then
			return false
		end
		if vehicle.byPlayer[player] then
			if toast then toast(player, "Vehicles are parked decoration -- head there on foot.") end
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
			if toast then toast(player, "The truck is parked decoration -- walk on past it.") end
			return false
		end
		if math.abs(entry.speed) > 2 then
			if toast then toast(player, "The truck is parked decoration.") end
			return false
		end
		return true
	end

	function vehicle.enter(player, entry)
		do return false end -- parked decoration only: entry hard-disabled, no seat/prompt/HUD
		if entry.driver then
			if toast then toast(player, entry.driver.Name .. " is beside that parked " .. entry.shortLabel .. ".") end
			return false
		end
		if not occupantGuards(player, entry) then return false end
		entry.throttle, entry.steer, entry.brake = 0, 0, false
		entry.lastInputAt = os.clock()
		seatOccupant(player, entry, false)
		if toast then
			toast(player, "Parked decoration -- the crew truck stays in the depot. Walk your route.")
		end
		return true
	end

	function vehicle.enterPassenger(player, entry)
		do return false end -- parked decoration only: passenger entry hard-disabled
		if not CONFIG.Vehicle.PassengerEnabled or not entry.passengerSeat then
			if toast then toast(player, "Parked decoration -- no passenger seat on that " .. entry.shortLabel .. ".") end
			return false
		end
		if entry.passenger then
			if toast then toast(player, entry.passenger.Name .. " is already beside that parked truck.") end
			return false
		end
		if not occupantGuards(player, entry) then return false end
		seatOccupant(player, entry, true)
		if toast then
			toast(player, "Parked decoration -- walk your route.")
		end
		return true
	end

	function vehicle.exit(player, place, force)
		local entry = vehicle.byPlayer[player]
		if not entry then return false end
		local isPassenger = entry.passenger == player
		if not isPassenger and entry.driver ~= player then
			vehicle.byPlayer[player] = nil -- stale mapping, self-heal
			return false
		end
		if not force and math.abs(entry.speed) > 6 then
			if toast then toast(player, "Parked decoration -- stepping out.") end
			return false
		end
		if not isPassenger then
			entry.throttle, entry.steer, entry.brake = 0, 0, false
		end
		unseatOccupant(player, entry, place, isPassenger)
		return true
	end

	function vehicle.toggle(player, entry)
		if entry and (entry.driver == player or entry.passenger == player) then vehicle.exit(player, true, true) end
		do return false end -- parked decoration: never enter; exit-cleanup only
		if entry.driver == player then
			vehicle.exit(player, true, false)
		elseif entry.passenger == player then
			if toast then toast(player, "Parked decoration -- walk your route.") end
		elseif entry.driver then
			if toast then toast(player, entry.driver.Name .. " is beside that parked " .. entry.shortLabel .. ".") end
		else
			vehicle.enter(player, entry)
		end
	end

	function vehicle.togglePassenger(player, entry)
		if entry and entry.passenger == player then vehicle.exit(player, true, true) end
		do return false end -- parked decoration: never enter; exit-cleanup only
		if entry.passenger == player then
			vehicle.exit(player, true, false)
		elseif entry.driver == player then
			if toast then toast(player, "Parked decoration -- walk your route.") end
		else
			vehicle.enterPassenger(player, entry)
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
		do return nil end -- parked decoration: no vehicle state, client drive HUD stays off
		local entry = vehicle.byPlayer[player] or vehicle.hub
		if entry then
			return { x = entry.pos.X, z = entry.pos.Z,
				driving = entry.driver == player,
				passenger = entry.passenger == player,
				driverName = entry.driver and entry.driver.Name or nil,
				passengerName = entry.passenger and entry.passenger.Name or nil,
				speed = math.floor(math.abs(entry.speed) * 10 + 0.5) / 10,
				label = entry.label }
		end
		return nil
	end

	local function autopilotInput(entry, dt)
		local ap = entry.autopilot
		if not ap then return end
		local now = os.clock()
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
			if os.clock() - entry.lastInputAt > 0.7 then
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
						and os.clock() - entry.blockedToastAt > 4 then
						entry.blockedToastAt = os.clock()
						toast(entry.driver, "Parked decoration -- walk around it.")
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
		-- passenger death/disconnect cleanup (driver checked above)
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
			if entry.driver or entry.passenger or entry.autopilot or entry.speed ~= 0 then
				for _ = 1, steps do step(entry, sub) end
			end
			-- Round 6 auto-return: empty + parked far from bay for the
			-- configured idle time -> back to its bay (never with anyone
			-- aboard, never while rolling, hub vehicles only).
			if CONFIG.Vehicle.AutoReturnEnabled and entry == vehicle.hub
					and not entry.driver and not entry.passenger
					and not entry.autopilot and entry.speed == 0
					and entry.emptySince
					and os.clock() - entry.emptySince >= CONFIG.Vehicle.AutoReturnSeconds then
				local dx = entry.pos.X - entry.homePos.X
				local dz = entry.pos.Z - entry.homePos.Z
				if math.sqrt(dx * dx + dz * dz) > CONFIG.Vehicle.AutoReturnMinDist then
					entry.pos = Vector3.new(entry.homePos.X, 0, entry.homePos.Z)
					entry.yaw = entry.homeYaw
					entry.throttle, entry.steer, entry.brake = 0, 0, false
					entry.emptySince = os.clock()
					applyTransform(entry)
					if broadcastState then broadcastState() end
				end
			end
		end
	end)

	R.DriveInput.OnServerEvent:Connect(function(player, throttle, steer, action, brake)
		-- Parked decoration: drive input ignored; only exit-cleanup
		-- for a legacy seated state can never trap a player.
		if action == "exit" then vehicle.exit(player, true, true) end
		do return end
		local entry = vehicle.byPlayer[player]
		if not entry then return end
		-- Round 6 spam gate: client streams at ~7Hz; faster is dropped
		-- (exit always allowed so nobody gets trapped by the gate).
		local nowIn = os.clock()
		if action ~= "exit"
				and nowIn - (entry.lastDriveRemoteAt[player] or -9) < 0.03 then
			return
		end
		entry.lastDriveRemoteAt[player] = nowIn
		if action == "exit" then
			vehicle.exit(player, true, false)
			return
		end
		if entry.passenger == player then return end -- shotgun has no pedals
		throttle, steer = tonumber(throttle), tonumber(steer)
		if not throttle or throttle ~= throttle
			or throttle == math.huge or throttle == -math.huge then throttle = 0 end
		if not steer or steer ~= steer
			or steer == math.huge or steer == -math.huge then steer = 0 end
		entry.throttle = math.clamp(throttle, -1, 1)
		entry.steer = math.clamp(steer, -1, 1)
		entry.brake = brake == true
		entry.lastInputAt = os.clock()
	end)
end


---------------------------------------------------------------- SEASONAL
-- Round 7 first-season decor: Spring Cleanup / Earth Week. Flag OFF
-- by default (CONFIG.Progression.SeasonalEnabled); Workspace attribute
-- SeasonalEnabled=true/false overrides live (Bobby/harness toggle).
-- Whole set is ONE model, built/destroyed as a unit, part-capped.
local function seasonalEnabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("SeasonalEnabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.Progression.SeasonalEnabled == true
end
local function buildSeasonalDecor(parent)
	local sg = model(parent, "SeasonalSpringCleanup")
	local blossom = Color3.fromRGB(240, 170, 190)
	local tulipCols = { Color3.fromRGB(216, 96, 92), Color3.fromRGB(238, 196, 92),
		blossom, Color3.fromRGB(244, 240, 230), Color3.fromRGB(196, 120, 180) }
	-- arch over the plaza entry, vine-wrapped posts, blossom clusters
	for _, sx in ipairs({ -17, 17 }) do
		post(sg, 17, 1.1, sx, 8.5, 86, C.depotGreen, Enum.Material.Metal,
			{ collide = true, name = "SeasonalArchPost" })
		ball(sg, 2.1, 2.1, 2.1, sx, 17.6, 86, C.amber, Enum.Material.SmoothPlastic,
			{ name = "SeasonalFinial" })
		for i = 0, 5 do
			local side = i % 2 == 0 and 1.05 or -1.05
			ball(sg, 1.45, 1.25, 1.45, sx + side, 2.6 + i * 2.7, 86,
				i % 3 == 0 and blossom or (i % 2 == 0 and C.leaf1 or C.leaf2),
				Enum.Material.Grass, { shadow = false, name = "SeasonalVine" })
		end
	end
	box(sg, 37, 1.3, 1.6, 0, 16.6, 86, C.depotGreen, Enum.Material.Metal,
		{ name = "SeasonalArchBeam" })
	sign(sg, 30, 5.5, 0, 13.2, 86, 0, "SPRING CLEANUP - EARTH WEEK",
		C.depotGreen, C.white, { double = true, name = "SeasonalSign" })
	for i = 0, 11 do
		local t = i / 11
		wedge(sg, 2.1, 2.9, 0.16, -16 + 32 * t, 15.0 - math.sin(t * math.pi) * 1.7, 87.1,
			({ C.amber, C.tealMuted, blossom, C.depotCream })[1 + i % 4],
			Enum.Material.Fabric, { rz = math.pi, shadow = false, name = "SeasonalBunting" })
	end
	-- recycling wreath on the arch face: leaf ring + category discs
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		ball(sg, 1.05, 1.05, 0.7, math.cos(a) * 3.1, 8.6 + math.sin(a) * 3.1, 87.3,
			i % 2 == 0 and C.leaf1 or C.leaf2, Enum.Material.Grass,
			{ shadow = false, name = "SeasonalWreath" })
	end
	for i, cat in ipairs(CATEGORIES) do
		local a = (i - 1) / 4 * math.pi * 2 + math.pi / 4
		disc(sg, 1.5, 0.3, math.cos(a) * 3.1, 8.6 + math.sin(a) * 3.1, 87.55,
			CAT_INFO[cat].color, Enum.Material.SmoothPlastic,
			{ rx = math.rad(90), shadow = false, name = "SeasonalWreathDisc" })
	end
	-- tulip barrel planters flanking the entry lane
	for _, pp in ipairs({ { -25, 76 }, { 25, 76 }, { -25, 94 }, { 25, 94 } }) do
		cyl(sg, 3.0, 4.4, pp[1], 1.8, pp[2], C.woodDark, Enum.Material.Wood,
			{ rz = math.rad(90), name = "SeasonalPlanter" })
		disc(sg, 4.7, 0.4, pp[1], 3.35, pp[2], C.wood, Enum.Material.Wood,
			{ shadow = false, name = "SeasonalPlanterRim" })
		disc(sg, 4.1, 0.3, pp[1], 3.5, pp[2], C.mulch, Enum.Material.Ground,
			{ shadow = false, name = "SeasonalSoil" })
		for i = 0, 4 do
			local a = i / 5 * math.pi * 2
			local tx, tz = pp[1] + math.cos(a) * 1.25, pp[2] + math.sin(a) * 1.25
			post(sg, 1.7, 0.22, tx, 4.4, tz, C.leaf1, Enum.Material.Grass,
				{ shadow = false, name = "SeasonalTulipStem" })
			ball(sg, 0.85, 1.1, 0.85, tx, 5.6, tz, tulipCols[i + 1],
				Enum.Material.SmoothPlastic, { shadow = false, name = "SeasonalTulip" })
			wedge(sg, 0.5, 1.2, 0.14, tx + 0.4, 4.3, tz, C.leaf2, Enum.Material.Grass,
				{ rz = 0.5, shadow = false, name = "SeasonalLeaf" })
		end
	end
	-- seedling crates + watering cans by the west planter row
	for ci = 0, 2 do
		local cx, cz = -31, 72 + ci * 5.5
		box(sg, 4.2, 1.5, 3.2, cx, 1.05, cz, C.wood, Enum.Material.WoodPlanks,
			{ name = "SeasonalCrate" })
		box(sg, 4.4, 0.35, 3.4, cx, 1.95, cz, C.mulch, Enum.Material.Ground,
			{ shadow = false, name = "SeasonalCrateSoil" })
		for i = 0, 3 do
			local sx2 = cx - 1.5 + i
			post(sg, 0.9, 0.16, sx2, 2.55, cz, C.leaf2, Enum.Material.Grass,
				{ shadow = false, name = "SeasonalSeedling" })
			ball(sg, 0.55, 0.4, 0.55, sx2, 3.1, cz, C.leaf1, Enum.Material.Grass,
				{ shadow = false, name = "SeasonalSeedlingTop" })
		end
	end
	for _, wp in ipairs({ { -27.5, 69 }, { 27.5, 99 } }) do
		cyl(sg, 2.2, 2.4, wp[1], 1.4, wp[2], C.tealMuted, Enum.Material.Metal,
			{ rz = math.rad(90), name = "SeasonalWateringCan" })
		beam(sg, V(wp[1] + 0.8, 1.6, wp[2]), V(wp[1] + 3.0, 2.6, wp[2]), 0.42,
			C.tealMuted, Enum.Material.Metal, { name = "SeasonalCanSpout" })
		disc(sg, 1.1, 0.35, wp[1] + 3.15, 2.7, wp[2], C.steelDark, Enum.Material.Metal,
			{ shadow = false, name = "SeasonalCanRose" })
		beam(sg, V(wp[1] - 1.0, 2.2, wp[2]), V(wp[1] + 0.4, 3.4, wp[2]), 0.3,
			C.steelDark, Enum.Material.Metal, { name = "SeasonalCanHandle" })
	end
	-- birdhouses on posts + banner poles, south grass
	for _, bp in ipairs({ { -19, 98 }, { 19, 98 } }) do
		post(sg, 7.5, 0.55, bp[1], 3.75, bp[2], C.woodDark, Enum.Material.Wood,
			{ name = "SeasonalBirdPost" })
		box(sg, 2.4, 2.8, 2.4, bp[1], 8.9, bp[2], C.depotCream, Enum.Material.WoodPlanks,
			{ name = "SeasonalBirdhouse" })
		wedge(sg, 3.2, 1.6, 3.2, bp[1], 11.0, bp[2], C.redMuted, Enum.Material.Metal,
			{ name = "SeasonalBirdRoof" })
		disc(sg, 0.95, 0.25, bp[1], 9.5, bp[2] - 1.25, C.iron, Enum.Material.SmoothPlastic,
			{ rx = math.rad(90), shadow = false, name = "SeasonalBirdHole" })
		post(sg, 0.25, 0.9, bp[1], 8.55, bp[2] - 1.6, C.wood, Enum.Material.Wood,
			{ rx = math.rad(90), shadow = false, name = "SeasonalBirdPerch" })
	end
	for _, bp in ipairs({ { -15, 68 }, { 15, 68 } }) do
		post(sg, 13, 0.5, bp[1], 6.5, bp[2], C.steelDark, Enum.Material.Metal,
			{ name = "SeasonalBannerPole" })
		ball(sg, 0.9, 0.9, 0.9, bp[1], 13.3, bp[2], C.amber, Enum.Material.SmoothPlastic,
			{ shadow = false, name = "SeasonalBannerFinial" })
		for i = 0, 2 do
			wedge(sg, 3.4, 1.7, 0.14, bp[1] + (bp[1] < 0 and 1.8 or -1.8), 11.6 - i * 2.0, bp[2],
				({ C.leaf2, blossom, C.tealMuted })[i + 1], Enum.Material.Fabric,
				{ rz = bp[1] < 0 and -math.pi / 2 or math.pi / 2, shadow = false,
					name = "SeasonalBanner" })
		end
	end
	-- spring puddles + fresh tufts (flat, non-collide, off the lane)
	for _, pp in ipairs({ { -9, 74 }, { 10, 98 }, { -12, 100 }, { 8, 70 } }) do
		disc(sg, 5.2, 0.12, pp[1], 0.42, pp[2], C.water, Enum.Material.Glass,
			{ shadow = false, refl = 0.5, name = "SeasonalPuddle" })
	end
	for i = 0, 11 do
		local tx = -28 + (i % 6) * 11 + (i % 2) * 2
		local tz = i < 6 and 66 or 102
		ball(sg, 1.5, 0.85, 1.5, tx, 0.7, tz, i % 2 == 0 and C.leaf2 or C.grass,
			Enum.Material.Grass, { shadow = false, name = "SeasonalTuft" })
	end
	local n = 0
	for _, d in ipairs(sg:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
	print(string.format("SEASONALSTATS parts=%d cap=%d", n, CONFIG.Progression.SeasonalPartCap))
	if n > CONFIG.Progression.SeasonalPartCap then
		sg:Destroy() -- cap is a hard budget: never ship an over-cap set
		return nil
	end
	return sg
end
local function syncSeasonal()
	if not seasonalParent then return end
	if seasonalEnabled() and not seasonalModel then
		seasonalModel = buildSeasonalDecor(seasonalParent)
	elseif not seasonalEnabled() and seasonalModel then
		seasonalModel:Destroy()
		seasonalModel = nil
	end
end

---------------------------------------------------------------- ROUND 8
-- Second season: Autumn Cleanup / Harvest Week. Same contract as
-- spring: one model, OFF by default, attribute Seasonal2Enabled,
-- hard part cap (over-cap build destroys itself). Placed flanking
-- the entry road south of the plaza so both seasons can run at once
-- without overlapping (spring owns the plaza arch).
local function season2Enabled()
	local ok, attr = pcall(function() return Workspace:GetAttribute("Seasonal2Enabled") end)
	if ok and type(attr) == "boolean" then return attr end
	return CONFIG.SecondSeason.Enabled == true
end
local function buildSeason2Decor(parent)
	local sg = model(parent, "SeasonalAutumnHarvest")
	local leafCols = { Color3.fromRGB(198, 110, 52), Color3.fromRGB(216, 150, 62),
		Color3.fromRGB(172, 74, 48), Color3.fromRGB(226, 190, 96) }
	local pumpkin = Color3.fromRGB(204, 116, 44)
	-- harvest arch over the entry road (road runs x -22..22 at z 118)
	for _, sx in ipairs({ -24, 24 }) do
		post(sg, 16, 1.15, sx, 8, 118, C.woodDark, Enum.Material.Wood,
			{ collide = true, name = "Seasonal2ArchPost" })
		ball(sg, 2.0, 1.8, 2.0, sx, 16.7, 118, pumpkin, Enum.Material.SmoothPlastic,
			{ name = "Seasonal2PumpkinFinial" })
		post(sg, 1.1, 0.4, sx, 17.9, 118, C.leaf3, Enum.Material.Grass,
			{ shadow = false, name = "Seasonal2Stem" })
		for i = 0, 4 do -- leaf garland spiralling the post
			local a = i * 1.35
			ball(sg, 1.35, 0.85, 1.35, sx + math.cos(a) * 1.05, 3 + i * 2.9,
				118 + math.sin(a) * 1.05, leafCols[1 + i % 4],
				Enum.Material.Grass, { shadow = false, name = "Seasonal2Garland" })
		end
	end
	box(sg, 51, 1.25, 1.5, 0, 15.9, 118, C.woodDark, Enum.Material.Wood,
		{ name = "Seasonal2ArchBeam" })
	sign(sg, 34, 5, 0, 12.6, 118, 0, "AUTUMN CLEANUP - HARVEST WEEK",
		Color3.fromRGB(146, 78, 40), C.white, { double = true, name = "Seasonal2Sign" })
	for i = 0, 13 do -- string lights under the beam (emissive, no PointLights)
		local t = i / 13
		ball(sg, 0.62, 0.78, 0.62, -22 + 44 * t, 14.6 - math.sin(t * math.pi) * 1.5,
			119.1, Color3.fromRGB(255, 214, 140), Enum.Material.Neon,
			{ shadow = false, name = "Seasonal2StringLight" })
	end
	-- pumpkin patch rows west, hay bales + scarecrow east
	for row = 0, 2 do for i = 0, 4 do
		local px, pz = -44 + i * 4.6, 106 + row * 6
		ball(sg, 2.7, 2.1, 2.7, px, 1.15, pz, pumpkin, Enum.Material.SmoothPlastic,
			{ name = "Seasonal2Pumpkin" })
		for rib = -1, 1 do
			ball(sg, 0.5, 1.9, 2.5, px + rib * 0.85, 1.15, pz,
				Color3.fromRGB(184, 100, 38), Enum.Material.SmoothPlastic,
				{ shadow = false, name = "Seasonal2PumpkinRib" })
		end
		post(sg, 0.9, 0.38, px, 2.5, pz, C.leaf3, Enum.Material.Grass,
			{ shadow = false, name = "Seasonal2Stem" })
	end end
	for _, hp in ipairs({ { 38, 106 }, { 45, 112 }, { 38, 118 } }) do
		cyl(sg, 4.6, 4.2, hp[1], 2.2, hp[2], Color3.fromRGB(216, 186, 110),
			Enum.Material.Grass, { rz = math.rad(90), ry = 0.4, name = "Seasonal2HayBale" })
		for band = -1, 1 do
			cyl(sg, 0.35, 4.35, hp[1] + band * 1.4, 2.2, hp[2],
				Color3.fromRGB(150, 104, 54), Enum.Material.Fabric,
				{ rz = math.rad(90), ry = 0.4, shadow = false, name = "Seasonal2HayBand" })
		end
	end
	do -- scarecrow in depot overalls, grabber in hand
		local cx, cz = 48, 126
		post(sg, 9, 0.55, cx, 4.5, cz, C.woodDark, Enum.Material.Wood,
			{ collide = true, name = "Seasonal2ScarePost" })
		box(sg, 6.4, 0.5, 0.5, cx, 7.4, cz, C.woodDark, Enum.Material.Wood,
			{ name = "Seasonal2ScareArms" })
		box(sg, 2.5, 3.6, 1.3, cx, 5.9, cz, C.blueMuted, Enum.Material.Fabric,
			{ name = "Seasonal2ScareBody" })
		box(sg, 2.7, 0.7, 1.45, cx, 4.35, cz, C.amber, Enum.Material.Fabric,
			{ shadow = false, name = "Seasonal2ScareBelt" })
		for _, sx in ipairs({ -3.1, 3.1 }) do
			ball(sg, 1.15, 1.5, 1.15, cx + sx, 7.1, cz,
				Color3.fromRGB(226, 200, 130), Enum.Material.Grass,
				{ shadow = false, name = "Seasonal2StrawHand" })
		end
		ball(sg, 2.15, 2.15, 2.15, cx, 8.9, cz, Color3.fromRGB(232, 206, 150),
			Enum.Material.Fabric, { name = "Seasonal2ScareHead" })
		disc(sg, 3.6, 0.3, cx, 9.95, cz, Color3.fromRGB(216, 186, 110),
			Enum.Material.Grass, { name = "Seasonal2HatBrim" })
		ball(sg, 2.0, 1.15, 2.0, cx, 10.45, cz, Color3.fromRGB(202, 168, 96),
			Enum.Material.Grass, { name = "Seasonal2Hat" })
		beam(sg, V(cx + 3.1, 7.4, cz), V(cx + 5.4, 3.4, cz + 1), 0.32,
			C.steel, Enum.Material.Metal, { name = "Seasonal2Grabber" })
	end
	-- leaf piles + leaf-blower cones along the road verges
	for i = 0, 7 do
		local lx = (i % 2 == 0 and -29 or 29) + (i % 3) * 2
		local lz = 98 + i * 7.5
		ball(sg, 5.6, 1.7, 4.6, lx, 0.75, lz, leafCols[1 + i % 4],
			Enum.Material.Grass, { shadow = false, name = "Seasonal2LeafPile" })
		ball(sg, 3.4, 1.25, 3.0, lx + 1.2, 1.15, lz - 0.8, leafCols[1 + (i + 1) % 4],
			Enum.Material.Grass, { shadow = false, name = "Seasonal2LeafPileTop" })
	end
	-- cider stand west verge: counter, barrels, mugs, awning stripes
	do
		local cx, cz = -36, 132
		box(sg, 11, 3.4, 4.2, cx, 1.9, cz, C.wood, Enum.Material.WoodPlanks,
			{ collide = true, name = "Seasonal2CiderCounter" })
		box(sg, 11.6, 0.45, 4.8, cx, 3.8, cz, C.woodDark, Enum.Material.Wood,
			{ name = "Seasonal2CiderTop" })
		for _, sx in ipairs({ -5.2, 5.2 }) do
			post(sg, 8.6, 0.55, cx + sx, 4.3, cz - 1.8, C.woodDark,
				Enum.Material.Wood, { collide = true, name = "Seasonal2CiderPost" })
		end
		for i = 0, 5 do
			local awn = box(sg, 2.05, 0.28, 6.4, cx - 5 + i * 2, 8.9, cz - 0.4,
				i % 2 == 0 and Color3.fromRGB(172, 74, 48) or C.depotCream,
				Enum.Material.Fabric, { shadow = false, name = "Seasonal2Awning" })
			awn.CFrame = awn.CFrame * CFrame.Angles(math.rad(-14), 0, 0)
		end
		sign(sg, 10, 2.2, cx, 6.9, cz + 2.3, 0, "HOT CIDER - CREW FREE",
			Color3.fromRGB(146, 78, 40), C.white, { double = true, name = "Seasonal2CiderSign" })
		for i = 0, 2 do
			cyl(sg, 3.1, 2.3, cx - 3.6 + i * 3.6, 5.6, cz - 0.9, C.woodDark,
				Enum.Material.Wood, { rz = math.rad(90), name = "Seasonal2CiderBarrel" })
			disc(sg, 0.85, 0.3, cx - 3.6 + i * 3.6, 4.25, cz + 1.4, C.white,
				Enum.Material.SmoothPlastic, { shadow = false, name = "Seasonal2Mug" })
		end
	end
	local n = 0
	for _, d in ipairs(sg:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
	print(string.format("SEASONAL2STATS parts=%d cap=%d", n, CONFIG.SecondSeason.PartCap))
	if n > CONFIG.SecondSeason.PartCap then sg:Destroy(); return nil end
	return sg
end
local function syncSeason2()
	if not seasonalParent then return end
	if season2Enabled() and not R8.season2Model then
		R8.season2Model = buildSeason2Decor(seasonalParent)
	elseif not season2Enabled() and R8.season2Model then
		R8.season2Model:Destroy(); R8.season2Model = nil
	end
end

-- Trophy pavilion (east plaza edge, open front facing west/spawn):
-- achievement plaques, category collection pedestals with shape
-- badges, golden grabber replica. Static plaques show the goals;
-- the TROPHIES panel shows the player's own save progress.
local TROPHY_PLAQUES = {
	{ "FIRST ROUTE", "finish 1 route" }, { "CREW REGULAR", "finish 10 routes" },
	{ "ROUTE LEGEND", "finish 50 routes" }, { "SHARP EYE", "sort 100 pieces" },
	{ "DEPOT PRO", "sort 1,000 pieces" }, { "CLEAN CITY", "sort 5,000 pieces" },
	{ "ALL FOUR BINS", "25 sorted in every category" },
	{ "GOLDEN FINDER", "find 5 golden pieces" },
}
local function buildTrophyHall(g)
	local th = model(g, "TrophyHall")
	local cx, cz = 86, 58 -- pavilion centre; back wall east at x=102
	box(th, 38, 0.55, 30, cx, 0.55, cz, C.concrete, Enum.Material.Concrete,
		{ collide = true, name = "TrophyPad" })
	for i = -3, 3 do
		box(th, 0.28, 0.6, 29, cx + i * 5.2, 0.58, cz, C.concreteDark,
			Enum.Material.Concrete, { shadow = false, name = "TrophyPadJoint" })
	end
	for i, cat in ipairs(CATEGORIES) do -- category rug strips to pedestals
		box(th, 26, 0.18, 2.1, cx - 3, 0.92, cz - 10.5 + (i - 1) * 7,
			CAT_INFO[cat].dark, Enum.Material.Fabric,
			{ shadow = false, name = "TrophyRug_" .. cat })
	end
	-- back + side walls (ribbed depot cream, green wainscot)
	box(th, 1.2, 17, 30, 102, 9.3, cz, C.depotCream, Enum.Material.Concrete,
		{ collide = true, name = "TrophyBackWall" })
	for i = 0, 7 do
		box(th, 0.7, 16.4, 0.8, 101.3, 9.3, cz - 13 + i * 3.7,
			jitterColor(C.depotCream, 0.2), Enum.Material.Concrete,
			{ shadow = false, name = "TrophyWallRib" })
	end
	box(th, 0.5, 4.2, 30, 101.2, 2.9, cz, C.depotGreen, Enum.Material.Metal,
		{ shadow = false, name = "TrophyWainscot" })
	for _, sz in ipairs({ -15, 15 }) do
		box(th, 20, 13, 1.1, 92, 7.3, cz + sz, C.depotCream,
			Enum.Material.Concrete, { collide = true, name = "TrophySideWall" })
		box(th, 20, 0.8, 1.7, 92, 14.1, cz + sz, C.depotGreen,
			Enum.Material.Metal, { name = "TrophySideTrim" })
		for wi = 0, 2 do -- clerestory glass on side walls
			box(th, 4.4, 3.2, 0.35, 86 + wi * 6, 11.2, cz + sz * 0.985,
				C.glass, Enum.Material.Glass,
				{ transp = 0.25, refl = 0.35, shadow = false, name = "TrophyGlass" })
		end
	end
	-- roof: twin wedges + ridge + fascia sign facing spawn
	wedge(th, 40, 5.5, 17, cx, 20.2, cz - 7.6, C.depotGreen,
		Enum.Material.Metal, { ry = math.pi / 2, name = "TrophyRoof" })
	wedge(th, 40, 5.5, 17, cx, 20.2, cz + 7.6, C.depotGreen,
		Enum.Material.Metal, { ry = -math.pi / 2, name = "TrophyRoof" })
	box(th, 40, 0.9, 2.0, cx, 23.1, cz, C.steelDark, Enum.Material.Metal,
		{ name = "TrophyRidge" })
	sign(th, 26, 4.6, 68.5, 16.8, cz, -math.pi / 2, "TROPHY HALL",
		C.depotGreen, C.white, { double = true, name = "TrophySign" })
	sign(th, 26, 2.4, 68.5, 13.6, cz, -math.pi / 2,
		"your routes, sorted counts + golden finds - open TROPHIES",
		C.white, C.iron, { double = true, name = "TrophySubSign" })
	for _, pz in ipairs({ cz - 13, cz - 4.5, cz + 4.5, cz + 13 }) do
		post(th, 15.5, 1.05, 69.5, 8.4, pz, C.steelDark, Enum.Material.Metal,
			{ collide = true, name = "TrophyColumn" })
		disc(th, 2.3, 0.55, 69.5, 1.15, pz, C.concreteDark,
			Enum.Material.Concrete, { name = "TrophyColumnBase" })
		ball(th, 1.5, 1.5, 1.5, 69.5, 16.5, pz, C.amber,
			Enum.Material.SmoothPlastic, { shadow = false, name = "TrophyFinial" })
	end
	-- achievement plaques on the back wall (2 rows of 4)
	for i, pl in ipairs(TROPHY_PLAQUES) do
		local row = i <= 4 and 0 or 1
		local col = (i - 1) % 4
		sign(th, 6.4, 3.6, 101.1, 13.2 - row * 4.6, cz - 10.5 + col * 7,
			-math.pi / 2, pl[1] .. "\n" .. pl[2],
			row == 0 and C.depotGreen or Color3.fromRGB(138, 98, 32), C.white,
			{ name = "TrophyPlaque" })
	end
	-- collection pedestals: one per category, shape badge + mini bin
	for i, cat in ipairs(CATEGORIES) do
		local pz = cz - 10.5 + (i - 1) * 7
		box(th, 4.6, 3.4, 4.6, 94, 2.5, pz, C.concreteDark,
			Enum.Material.Concrete, { collide = true, name = "TrophyPedestal_" .. cat })
		box(th, 5.1, 0.5, 5.1, 94, 4.45, pz, CAT_INFO[cat].color,
			Enum.Material.Metal, { name = "TrophyPedestalCap_" .. cat })
		sortingBin(th, 94, pz, -math.pi / 2, cat, 4.7)
		catShapeBadge(th, cat, 91.2, 2.6, pz, -math.pi / 2, 1.25)
		sign(th, 6.2, 1.9, 91.4, 6.1, pz, -math.pi / 2, catTag(cat),
			C.white, CAT_INFO[cat].dark, { name = "TrophyCatSign" })
	end
	-- golden grabber replica on a centre plinth
	box(th, 6.5, 2.2, 6.5, 80, 1.9, cz, C.woodDark, Enum.Material.Wood,
		{ collide = true, name = "TrophyPlinth" })
	disc(th, 5.2, 0.4, 80, 3.2, cz, Color3.fromRGB(245, 205, 90),
		Enum.Material.Metal, { name = "TrophyPlinthDisc" })
	beam(th, V(77.6, 3.4, cz - 2.2), V(80.6, 9.6, cz + 1.6), 0.55,
		Color3.fromRGB(245, 205, 90), Enum.Material.Metal, { name = "TrophyGrabberPole" })
	box(th, 1.5, 1.15, 1.7, 80.9, 10.0, cz + 1.9, Color3.fromRGB(232, 186, 70),
		Enum.Material.Metal, { ry = 0.5, name = "TrophyGrabberHead" })
	for _, sx in ipairs({ -0.7, 0.7 }) do
		beam(th, V(80.9 + sx, 9.6, cz + 2.4), V(81.2 + sx * 0.5, 7.6, cz + 3.4),
			0.36, C.steelDark, Enum.Material.Metal, { name = "TrophyClaw" })
	end
	cyl(th, 2.0, 1.1, 81.2, 6.7, cz + 3.4, Color3.fromRGB(190, 70, 60),
		Enum.Material.Metal, { rz = math.rad(90), name = "TrophyCan" })
	sign(th, 13, 2.6, 76.4, 5.6, cz, -math.pi / 2, "THE GOLDEN GRABBER",
		Color3.fromRGB(138, 98, 32), C.white, { double = true, name = "TrophyGoldenSign" })
	-- benches, planters, string lights (emissive only)
	for _, bz in ipairs({ cz - 11, cz + 11 }) do
		box(th, 2.2, 0.45, 9, 73, 2.1, bz, C.wood, Enum.Material.WoodPlanks,
			{ collide = true, name = "TrophyBench" })
		for _, lz in ipairs({ -3.6, 3.6 }) do
			box(th, 1.9, 1.5, 0.6, 73, 1.25, bz + lz, C.iron,
				Enum.Material.Metal, { name = "TrophyBenchLeg" })
		end
		box(th, 3.4, 2.2, 3.4, 70.5, 1.9, bz + (bz < cz and -6 or 6), C.brick,
			Enum.Material.Brick, { collide = true, name = "TrophyPlanter" })
		ball(th, 3.0, 1.7, 3.0, 70.5, 3.6, bz + (bz < cz and -6 or 6), C.leaf2,
			Enum.Material.Grass, { shadow = false, name = "TrophyPlanterTop" })
	end
	for i = 0, 11 do
		local t = i / 11
		ball(th, 0.55, 0.7, 0.55, 69.5, 15.2 - math.sin(t * math.pi) * 1.3,
			cz - 13 + 26 * t, Color3.fromRGB(255, 226, 170), Enum.Material.Neon,
			{ shadow = false, name = "TrophyStringLight" })
	end
	-- wave 2 (render read: roof read as one flat slab): shingle strips
	-- down both slopes, category banners under the front beam, notice
	-- board + bike rack at the front corners.
	for i = 0, 4 do
		local shade = jitterColor(C.depotGreen, 0.16)
		box(th, 16.5, 0.35, 3.4, cx, 18.4 + i * 0.95, cz - 14 + i * 3.2, shade,
			Enum.Material.Metal, { rx = -0.31, shadow = false, name = "TrophyShingle" })
		box(th, 16.5, 0.35, 3.4, cx, 18.4 + i * 0.95, cz + 14 - i * 3.2, shade,
			Enum.Material.Metal, { rx = 0.31, shadow = false, name = "TrophyShingle" })
	end
	for i, cat in ipairs({ "recycle", "trash", "compost", "hazard" }) do
		local bz = cz - 12 + (i - 1) * 8
		cyl(th, 4.8, 0.22, 69.8, 14.9, bz, C.steelDark, Enum.Material.Metal,
			{ rx = math.pi / 2, name = "TrophyBannerRod" })
		box(th, 0.3, 5.2, 4.4, 69.8, 12.1, bz, CAT_INFO[cat].color,
			Enum.Material.Fabric, { shadow = false, name = "TrophyBanner_" .. cat })
		catShapeBadge(th, cat, 69.55, 12.1, bz, -math.pi / 2, 1.15)
	end
	for _, px in ipairs({ -2.6, 2.6 }) do
		box(th, 0.5, 5.4, 0.5, 71, 3.4, cz - 18 + px, C.woodDark,
			Enum.Material.Wood, { name = "TrophyNoticePost" })
	end
	box(th, 0.4, 4.6, 6.4, 71, 5.6, cz - 18, C.wood, Enum.Material.WoodPlanks,
		{ name = "TrophyNoticeBoard" })
	for i = 0, 5 do
		box(th, 0.25, 1.1, 1.4, 70.7, 6.6 - (i % 2) * 1.9, cz - 20 + math.floor(i / 2) * 2,
			jitterColor(Color3.fromRGB(244, 238, 220), 0.1), Enum.Material.SmoothPlastic,
			{ shadow = false, name = "TrophyNoticeCard" })
	end
	for i = 0, 3 do
		beam(th, V(69.5, 0.8, cz + 16 + i * 1.8), V(69.5, 3.4, cz + 16 + i * 1.8),
			0.28, C.steel, Enum.Material.Metal, { name = "TrophyBikeRack" })
		beam(th, V(69.5, 3.4, cz + 16 + i * 1.8), V(71.8, 3.4, cz + 16 + i * 1.8),
			0.28, C.steel, Enum.Material.Metal, { name = "TrophyBikeRack" })
		beam(th, V(71.8, 3.4, cz + 16 + i * 1.8), V(71.8, 0.8, cz + 16 + i * 1.8),
			0.28, C.steel, Enum.Material.Metal, { name = "TrophyBikeRack" })
	end
	local n = 0
	for _, d in ipairs(th:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
	print(string.format("TROPHYSTATS parts=%d cap=%d", n, CONFIG.TrophyHall.PartCap))
	return th
end

-- Work-light poles (plaza/yard/trophy): emissive heads only, no new
-- PointLights. Heads register in R8.workLights; dusk turns them Neon
-- bright, day leaves them pale glass.
local function buildWorkLights(g)
	local spots = { { -58, 84 }, { 58, 84 }, { -58, 20 }, { 64, 14 },
		{ -120, -6 }, { 120, -6 }, { 66, 58 } }
	for _, sp in ipairs(spots) do
		local wl = model(g, "WorkLight")
		disc(wl, 2.6, 0.7, sp[1], 0.7, sp[2], C.concreteDark,
			Enum.Material.Concrete, { name = "WorkLightBase" })
		post(wl, 15, 0.65, sp[1], 8.2, sp[2], C.steelDark,
			Enum.Material.Metal, { collide = true, name = "WorkLightPole" })
		box(wl, 3.4, 0.5, 0.5, sp[1], 15.9, sp[2], C.steelDark,
			Enum.Material.Metal, { name = "WorkLightArm" })
		for _, sx in ipairs({ -1.35, 1.35 }) do
			local head = box(wl, 1.5, 0.85, 1.1, sp[1] + sx, 15.35, sp[2],
				Color3.fromRGB(226, 230, 224), Enum.Material.Glass,
				{ noJitter = true, shadow = false, name = "WorkLightHead" })
			table.insert(R8.workLights, head)
		end
	end
end


-- SPAWN-FIX model density: trees/lamps/benches/dumpsters/crates/truck/
-- horizon warehouses (was flat asphalt + blank sign slabs + empty sky).
local function spawnDensity(g)
	-- TEXTURE PASS: asphalt cracks, concrete stains, metal seams, grass
	for i = 0, 11 do
		box(g, 6 + (i % 3) * 3, 0.1, 5, -55 + (i * 37) % 110, 0.16, 30 + (i * 23) % 50, i % 2 == 0 and Color3.fromRGB(96, 148, 74) or Color3.fromRGB(74, 128, 62), Enum.Material.Grass, { name = "GrassPatch" })
		box(g, 4.2, 0.06, 0.3, -34 + (i * 17) % 68, 0.34, 34 + (i * 13) % 40, Color3.fromRGB(58, 58, 60), Enum.Material.Asphalt, { name = "AsphaltCrack", ry = i * 0.6 })
		box(g, 3.0, 0.06, 2.0, -28 + (i * 19) % 56, 0.33, 38 + (i * 11) % 34, Color3.fromRGB(126, 122, 114), Enum.Material.Concrete, { name = "ConcreteStain" })
	end
	for i = 0, 9 do box(g, 0.22, 9, 0.22, -45 + i * 10, 4.5, 24, Color3.fromRGB(90, 96, 102), Enum.Material.Metal, { name = "MetalSeam" }) end
	for r = 0, 5 do box(g, 64, 0.16, 0.18, 0, 2.2 + r * 1.35, 28, Color3.fromRGB(216, 204, 188), Enum.Material.Concrete, { name = "BrickMortar" }) end

	local m = model(g, "SpawnDensity")
	tree(m, -36, 68, 1.1, 0); tree(m, 38, 72, 1.05, 0); tree(m, -60, 42, 1.25, 0); tree(m, 68, 60, 1.2, 0)
	pine(m, -72, 66, 1.1, 0); pine(m, 84, 40, 1.15, 0)
	lampPost(m, -14, 58, 0, { 2.2, 0 }); lampPost(m, 22, 50, 0, { -2.2, 0 }); lampPost(m, -46, 52, 0, { 2.2, 0 })
	bench(m, 16, 60, 0.3, 0); bench(m, -32, 36, -0.4, 0)
	bush(m, -10, 70, 1.2, 0, true); bush(m, 30, 64, 1.1, 0, true); bush(m, -52, 58, 1.3, 0, false)
	local function dumpster(x, z, ry, col)
		local d = model(m, "Dumpster")
		box(d, 9, 4.6, 5.4, x, 2.9, z, col, Enum.Material.Metal, { ry = ry, collide = true, name = "DumpsterBody" })
		box(d, 9.4, 0.55, 2.9, x, 5.45, z - 1.35, C.steelDark, Enum.Material.Metal, { ry = ry, name = "DumpsterLid" })
		box(d, 9.4, 0.55, 2.9, x, 5.45, z + 1.35, C.steelDark, Enum.Material.Metal, { ry = ry, name = "DumpsterLid" })
		for _, sx in ipairs({ -3.6, 3.6 }) do for _, sz in ipairs({ -2, 2 }) do
			cyl(d, 0.7, 1.25, x + sx, 0.62, z + sz, C.iron, Enum.Material.Rubber, { rz = 0, name = "DumpsterWheel" })
		end end
		box(d, 7.6, 0.4, 0.3, x, 3.8, z + 2.85, C.depotCream, Enum.Material.Metal, { ry = ry, name = "DumpsterStripe", shadow = false })
	end
	dumpster(-46, 56, 0.2, C.depotGreen); dumpster(60, 38, -0.3, Color3.fromRGB(84, 104, 130))
	for i = 0, 7 do box(m, 28 + (i % 4) * 2.7, 1.15 + math.floor(i / 4) * 2.3, 56, 2.5, 2.2, 2.5,
		C.wood, Enum.Material.WoodPlanks, { ry = i * 0.14, collide = i < 4, name = "Crate" }) end
	for i = 0, 4 do cyl(m, 3.4, 2.3, -24 + i * 2.9, 1.7, 68, ({ C.amber, C.tealMuted, C.steel })[i % 3 + 1],
		Enum.Material.Metal, { collide = true, name = "Barrel" }) end
	-- parked depot truck right foreground
	local tr = model(m, "ParkedTruck")
	box(tr, 15, 7.5, 7, 48, 5.2, 66, C.depotCream, Enum.Material.Metal, { collide = true, name = "TruckBox" })
	box(tr, 6.4, 5.4, 6.6, 58.5, 3.9, 66, C.depotGreen, Enum.Material.Metal, { collide = true, name = "TruckCab" })
	box(tr, 0.4, 2.6, 5.6, 61.8, 5.1, 66, Color3.fromRGB(170, 205, 225), Enum.Material.Glass, { name = "TruckWindshield" })
	for _, wx in ipairs({ 44, 54, 59.5 }) do for _, wz in ipairs({ 62.3, 69.7 }) do
		-- axle along Z (truck length is X): yaw the cylinder, was rz=0
		-- which left discs facing east/west like rolling sideways.
		cyl(tr, 1, 3, wx, 1.5, wz, C.iron, Enum.Material.Rubber,
			{ ry = math.pi / 2, rz = 0, name = "TruckWheel" })
		cyl(tr, 1.12, 1.35, wx, 1.5, wz, C.steel, Enum.Material.Metal,
			{ ry = math.pi / 2, rz = 0, query = false, shadow = false, name = "TruckHub" })
	end end
	sign(tr, 11, 3.4, 48, 6.4, 69.65, 0, "CITY CLEANUP", C.depotGreen, C.white)
	-- Detail round: spawn-foreground truck was a flat cream box with a
	-- blank rear. Open hopper mouth + ram plate + hazard stripes at
	-- the rear, body ribs/stripe, solid glossy cab side glass, grille.
	-- Parked decoration only; detail parts never collide/query.
	do
		local function D(sx, sy, sz, x, y, z, col, mat, opts)
			opts = opts or {}; opts.query = false; opts.shadow = false
			return box(tr, sx, sy, sz, x, y, z, col, mat, opts)
		end
		D(0.35, 4.8, 5.6, 40.35, 5.5, 66, Color3.fromRGB(24, 28, 30),
			Enum.Material.Metal, { name = "ParkedHopperMouth" })
		D(0.3, 3.5, 4.5, 40.12, 5.05, 66, C.steel, Enum.Material.Metal,
			{ name = "ParkedRamPlate" })
		for _, rz2 in ipairs({ 64.55, 66, 67.45 }) do
			D(0.22, 3.5, 0.45, 39.92, 5.05, rz2, C.steelDark, Enum.Material.Metal,
				{ name = "ParkedRamRib" })
		end
		D(0.55, 0.75, 6.4, 40.3, 8.25, 66, C.depotGreen, Enum.Material.Metal,
			{ name = "ParkedHopperFrame" })
		for _, fz in ipairs({ 62.85, 69.15 }) do
			D(0.55, 5.4, 0.75, 40.3, 5.5, fz, C.depotGreen, Enum.Material.Metal,
				{ name = "ParkedHopperFrame" })
		end
		for i = 0, 3 do -- hazard stripes under the mouth
			D(0.22, 1.7, 0.85, 40.15, 2.15, 63.85 + i * 1.45,
				i % 2 == 0 and Color3.fromRGB(238, 92, 52) or C.depotCream,
				Enum.Material.SmoothPlastic, { noJitter = true, name = "ParkedHazard" })
		end
		for i = 0, 5 do -- body ribs on the sign-free north face
			D(0.55, 6.9, 0.22, 42.6 + i * 2.35, 5.2, 62.38, C.depotGreen,
				Enum.Material.Metal, { name = "ParkedBodyRib" })
		end
		for _, sz2 in ipairs({ 62.4, 69.6 }) do
			D(14.6, 0.9, 0.18, 48, 2.95, sz2, C.amber, Enum.Material.Metal,
				{ noJitter = true, name = "ParkedSideStripe" })
			D(4.6, 2.2, 0.25, 58.3, 5.15, sz2 == 62.4 and 62.6 or 69.4,
				Color3.fromRGB(120, 195, 230), Enum.Material.Glass,
				{ transp = 0.15, refl = 0.45, name = "ParkedCabGlass" })
			D(0.2, 0.35, 1.2, 59.6, 4.35, sz2 == 62.4 and 62.55 or 69.45,
				C.iron, Enum.Material.Metal, { name = "ParkedDoorHandle" })
			D(0.85, 1.5, 0.3, 61.35, 5.7, sz2 == 62.4 and 62.15 or 69.85,
				C.iron, Enum.Material.SmoothPlastic, { name = "ParkedMirror" })
		end
		D(0.3, 1.7, 4.7, 61.85, 2.55, 66, C.iron, Enum.Material.Metal,
			{ name = "ParkedGrille" })
		for _, lz in ipairs({ 63.85, 68.15 }) do
			D(0.32, 0.85, 1.15, 61.9, 3.65, lz, Color3.fromRGB(255, 240, 190),
				Enum.Material.Glass, { noJitter = true, name = "ParkedHeadlight" })
		end
		D(0.75, 0.95, 6.9, 61.95, 1.15, 66, C.steelDark, Enum.Material.Metal,
			{ name = "ParkedBumper" })
	end
	for _, s in ipairs({ -1, 1 }) do -- horizon warehouses
		local x = s * 128
		box(m, 52, 26, 40, x, 13, -36, s < 0 and Color3.fromRGB(196, 188, 172) or Color3.fromRGB(176, 188, 196),
			Enum.Material.Concrete, { collide = true, name = "HorizonWarehouse" })
		wedge(m, 54, 8, 22, x, 30, -46, C.depotGreen, Enum.Material.Metal, { name = "WarehouseRoof" })
		wedge(m, 54, 8, 22, x, 30, -26, C.depotGreen, Enum.Material.Metal, { ry = math.pi, name = "WarehouseRoof" })
		for i = -2, 2 do box(m, 6, 7, 0.4, x + i * 10, 16, -15.7, Color3.fromRGB(190, 220, 235),
			Enum.Material.Glass, { name = "WarehouseWindow", shadow = false }) end
		box(m, 14, 11, 0.5, x, 5.5, -15.7, C.steelDark, Enum.Material.Metal, { name = "WarehouseDoor" })
	end
	for i = 0, 11 do -- side fence posts+rails east
		post(m, 4.4, 0.5, 76, 2.2, 18 + i * 5, C.steelDark, Enum.Material.Metal, { collide = i % 3 == 0, name = "FencePost" })
	end
	beam(m, V(76, 4.1, 16), V(76, 4.1, 76), 0.22, C.steel, Enum.Material.Metal, { name = "FenceRail" })
	beam(m, V(76, 2.2, 16), V(76, 2.2, 76), 0.18, C.steel, Enum.Material.Metal, { name = "FenceRail" })
end

local function buildHub()
	local g = model(world, "Hub")
	local _dok, _derr = pcall(spawnDensity, g); if not _dok then warn('[spawn-fix] density failed, hub continues', _derr) end
	groundSlab(g, 560, 460, 0, 0, C.grass, Enum.Material.Grass)
	-- mow bands + speckle so the lawn is not a flat sheet
	for i = -10, 10 do
		if i % 2 == 0 then box(g, 26, 0.09, 456, i * 26, 0.045, 0, C.grassDark, Enum.Material.Grass, { shadow = false }) end
	end
	speckle(g, 0, 0, 540, 440, 28, { C.grassDark, C.leaf2, Color3.fromRGB(126, 150, 92) }, 0.06, 0.7, 2.0, Enum.Material.Grass)
	-- depot yard asphalt apron (north half) with expansion joints + stains
	box(g, 430, 0.32, 215, 0, 0.16, -78, C.asphalt, Enum.Material.Asphalt, { collide = true, name = "Yard" })
	for i = -7, 7 do box(g, 0.35, 0.36, 212, i * 28, 0.18, -78, C.asphaltLight, Enum.Material.Asphalt, { shadow = false }) end
	for i = -3, 3 do box(g, 428, 0.36, 0.35, 0, 0.18, -78 + i * 30, C.asphaltLight, Enum.Material.Asphalt, { shadow = false }) end
	speckle(g, 0, -78, 420, 205, 14, { Color3.fromRGB(52, 53, 58), Color3.fromRGB(92, 93, 98) }, 0.34, 1.2, 4.2, Enum.Material.Asphalt)
	for _ = 1, 9 do -- oil stains, reflective
		disc(g, rng:NextNumber(2.5, 6), 0.06, rng:NextNumber(-200, 200), 0.36, rng:NextNumber(-175, 15),
			Color3.fromRGB(34, 33, 38), Enum.Material.SmoothPlastic, { refl = 0.45, shadow = false })
	end
	-- entry road + plaza paving south
	box(g, 44, 0.3, 190, 0, 0.15, 118, C.asphalt, Enum.Material.Asphalt, { collide = true })
	for i = 0, 9 do box(g, 0.9, 0.36, 7, 0, 0.18, 42 + i * 17, Color3.fromRGB(214, 200, 150), Enum.Material.Concrete, { shadow = false }) end
	box(g, 190, 0.34, 78, 0, 0.17, 52, C.concrete, Enum.Material.Concrete, { collide = true, name = "Plaza" })
	for _, q in ipairs({ { -47, 33 }, { 47, 71 } }) do box(g, 94, 0.36, 38, q[1], 0.18, q[2], jitterColor(C.concrete, 0.3), Enum.Material.Concrete, { shadow = false }) end
	box(g, 192, 0.5, 2.2, 0, 0.25, 13.5, C.brick, Enum.Material.Brick, { shadow = false })
	box(g, 192, 0.5, 2.2, 0, 0.25, 90.5, C.brick, Enum.Material.Brick, { shadow = false })
	for i = -6, 6 do box(g, 0.2, 0.35, 76, i * 15, 0.175, 52, jitterColor(C.concrete, 0.22), Enum.Material.Concrete, { shadow = false }) end
	for i = -2, 2 do box(g, 188, 0.35, 0.2, 0, 0.175, 52 + i * 15, jitterColor(C.concrete, 0.22), Enum.Material.Concrete, { shadow = false }) end
	-- main depot warehouse: ribbed walls, sawtooth-ish roof, rollup doors
	local wh = model(g, "Depot")
	box(wh, 190, 34, 74, -62, 17.3, -128, C.depotCream, Enum.Material.Concrete, { collide = true })
	for i = 0, 15 do box(wh, 0.9, 33, 0.7, -152 + i * 12, 17.3, -90.6, jitterColor(C.depotCream, 0.2), Enum.Material.Concrete) end
	box(wh, 194, 2.2, 78, -62, 35.4, -128, C.depotGreen, Enum.Material.Metal)
	wedge(wh, 194, 7, 40, -62, 39.8, -108, Color3.fromRGB(96, 104, 108), Enum.Material.Metal, { ry = math.pi })
	wedge(wh, 194, 7, 40, -62, 39.8, -148, Color3.fromRGB(88, 96, 100), Enum.Material.Metal, {})
	box(wh, 194, 0.8, 2.2, -62, 43.6, -128, C.steelDark, Enum.Material.Metal)
	for i = 0, 5 do -- roof vents + skylight strips
		post(wh, 3.2, 2.4, -140 + i * 31, 42.5, -128, C.steel, Enum.Material.Metal)
		disc(wh, 3.4, 0.5, -140 + i * 31, 44.3, -128, C.steelDark, Enum.Material.Metal)
	end
	sign(wh, 74, 9, -62, 29.5, -90.2, 0, "CITY CLEANUP DEPOT", C.depotGreen, C.white, { double = false })
	for i = 0, 11 do box(wh, 11, 4.6, 0.4, -146 + i * 15.2, 23.6, -90.5, i % 3 == 0 and Color3.fromRGB(226, 204, 160) or C.glass, Enum.Material.Glass, { transp = 0.22, refl = 0.35, name = "Clerestory" }) end
	for _, dx in ipairs({ -154, -62, 30 }) do post(wh, 33, 0.65, dx, 16.8, -90.1, C.steelDark, Enum.Material.Metal, { name = "Downspout" }) end
	disc(wh, 10, 0.5, 22, 29.5, -90.3, C.depotCream, Enum.Material.SmoothPlastic, { rx = math.rad(90), name = "DepotLogo" })
	disc(wh, 6.4, 0.56, 22, 29.5, -90.25, C.depotGreen, Enum.Material.SmoothPlastic, { rx = math.rad(90), name = "DepotLogoCore" })
	for d = 0, 3 do -- rollup doors with slats, bumpers, dock lights
		local dx = -132 + d * 46
		box(wh, 24, 19, 1.0, dx, 9.8, -90.4, C.steel, Enum.Material.Metal, { collide = true })
		for i = 0, 9 do box(wh, 24.2, 0.5, 0.4, dx, 1.6 + i * 1.85, -89.85, C.steelDark, Enum.Material.Metal, { shadow = false }) end
		for i = 0, 3 do box(wh, 4.4, 2.6, 0.3, dx - 8.2 + i * 5.5, 16.2, -89.8, C.glass, Enum.Material.Glass, { transp = 0.3, refl = 0.3 }) end
		box(wh, 27, 1.6, 7, dx, 0.8, -86.5, C.concrete, Enum.Material.Concrete, { collide = true })
		for _, sx in ipairs({ -9, 9 }) do box(wh, 2.2, 2.6, 1.2, dx + sx, 1.6, -82.8, C.iron, Enum.Material.Rubber) end
		ball(wh, 0.8, 0.8, 0.6, dx + 13.4, 20.6, -90.2, C.amber, Enum.Material.Glass)
		sign(wh, 7, 3.2, dx, 21.8, -90.1, 0, "BAY " .. (d + 1), C.iron, C.white)
	end
	-- office wing east with windows, awning, door. WAVE 2: enterable
	-- dispatch office (was a solid brick box): real walls with a doorway
	-- in the south face at x=66, interior below. Brick banding is now
	-- exterior-only strips so it cannot slice through the room.
	local office = model(wh, "DispatchOffice")
	box(office, 62, 22, 1.2, 66, 11.3, -148.4, C.brick, Enum.Material.Brick, { collide = true, name = "OfficeWallN" })
	box(office, 1.2, 22, 58, 35.6, 11.3, -120, C.brick, Enum.Material.Brick, { collide = true, name = "OfficeWallW" })
	box(office, 1.2, 22, 58, 96.4, 11.3, -120, C.brick, Enum.Material.Brick, { collide = true, name = "OfficeWallE" })
	box(office, 28.6, 22, 1.2, 49.3, 11.3, -91.6, C.brick, Enum.Material.Brick, { collide = true, name = "OfficeWallSL" })
	box(office, 28.6, 22, 1.2, 82.7, 11.3, -91.6, C.brick, Enum.Material.Brick, { collide = true, name = "OfficeWallSR" })
	box(office, 5.2, 9.4, 1.2, 66, 17.6, -91.6, C.brick, Enum.Material.Brick, { collide = true, name = "OfficeLintel" })
	for i = 0, 9 do -- exterior brick courses (S/E/W faces only)
		local by = 2.4 + i * 2.15
		box(office, 62.4, 0.5, 0.5, 66, by, -90.85, C.brickDark, Enum.Material.Brick, { shadow = false })
		box(office, 0.5, 0.5, 58.4, 34.85, by, -120, C.brickDark, Enum.Material.Brick, { shadow = false })
		box(office, 0.5, 0.5, 58.4, 97.15, by, -120, C.brickDark, Enum.Material.Brick, { shadow = false })
	end
	box(wh, 66, 1.8, 62, 66, 23.2, -120, C.concreteDark, Enum.Material.Concrete)
	wedge(wh, 66, 5.5, 32, 66, 26.8, -104.5, Color3.fromRGB(92, 100, 104), Enum.Material.Metal, { ry = math.pi })
	wedge(wh, 66, 5.5, 32, 66, 26.8, -135.5, Color3.fromRGB(86, 94, 98), Enum.Material.Metal, {})
	for r = 0, 1 do for i = 0, 3 do
		windowUnit(wh, 45 + i * 14, 8.5 + r * 9.5, -90.9, 0, 7.5, 6, r == 1 and i % 2 == 0)
	end end
	-- door swung open flat inside the west jamb; doorway itself stays clear
	box(office, 0.6, 12.5, 6.8, 62.9, 6.6, -95.2, C.depotGreen, Enum.Material.Metal, { collide = true, name = "OfficeDoorOpen" })
	box(office, 0.3, 7.5, 5.2, 63.3, 8.6, -95.2, C.glass, Enum.Material.Glass, { transp = 0.3, refl = 0.3 })
	box(office, 8, 0.55, 3.4, 66, 0.55, -89.2, C.concrete, Enum.Material.Concrete, { collide = true, name = "OfficeStep" })
	wedge(wh, 30, 1.0, 8, 66, 14.2, -86.5, C.depotGreen, Enum.Material.Fabric, { ry = math.pi })
	for i = 0, 5 do wedge(wh, 5, 1.06, 8, 53.5 + i * 5, 14.22, -86.5, i % 2 == 0 and C.depotCream or C.depotGreen, Enum.Material.Fabric, { ry = math.pi, shadow = false }) end
	sign(wh, 34, 5.5, 66, 19.6, -90.4, 0, "DISPATCH OFFICE", C.depotGreen, C.white)
	-- WAVE 2 dispatch interior: floor, route-map wall, dispatcher desks
	-- with radio + monitors, break couch/fridge, crew-goals board with a
	-- golden-grabber trophy case (goal rewards live in-world), capped
	-- lights. Walk path: door (66,-91) -> open floor -> desks north.
	box(office, 60, 0.5, 56, 66, 0.55, -120, Color3.fromRGB(168, 152, 128), Enum.Material.WoodPlanks, { collide = true, name = "OfficeFloor" })
	for i = -4, 4 do box(office, 0.18, 0.52, 55, 66 + i * 6.6, 0.55, -120, Color3.fromRGB(156, 140, 116), Enum.Material.Wood, { shadow = false }) end
	box(office, 60, 4.4, 0.4, 66, 2.9, -147.5, C.depotGreen, Enum.Material.Metal, { shadow = false }) -- wainscot
	box(office, 0.4, 4.4, 56, 36.5, 2.9, -120, C.depotGreen, Enum.Material.Metal, { shadow = false })
	box(office, 0.4, 4.4, 56, 95.5, 2.9, -120, C.depotGreen, Enum.Material.Metal, { shadow = false })
	box(office, 22, 0.22, 13, 66, 0.92, -116, Color3.fromRGB(120, 84, 72), Enum.Material.Fabric, { shadow = false, name = "OfficeRug" })
	box(office, 19.4, 0.24, 10.6, 66, 0.94, -116, Color3.fromRGB(148, 106, 88), Enum.Material.Fabric, { shadow = false })
	for i = -2, 2 do box(office, 1.1, 0.26, 10.6, 66 + i * 4.2, 0.95, -116, Color3.fromRGB(120, 84, 72), Enum.Material.Fabric, { shadow = false }) end
	-- cream upper-wall liners + ceiling panel: interior must not read as
	-- the inside of a brick box / grey slab (render critique, wave 2)
	local liner = Color3.fromRGB(226, 216, 196)
	box(office, 60, 16.6, 0.3, 66, 13.4, -147.6, liner, Enum.Material.Concrete, { shadow = false, name = "OfficeLinerN" })
	box(office, 0.3, 16.6, 56, 36.35, 13.4, -120, liner, Enum.Material.Concrete, { shadow = false })
	box(office, 0.3, 16.6, 56, 95.65, 13.4, -120, liner, Enum.Material.Concrete, { shadow = false })
	box(office, 28.6, 16.6, 0.3, 49.3, 13.4, -92.35, liner, Enum.Material.Concrete, { shadow = false })
	box(office, 28.6, 16.6, 0.3, 82.7, 13.4, -92.35, liner, Enum.Material.Concrete, { shadow = false })
	box(office, 60, 0.4, 56, 66, 22.05, -120, Color3.fromRGB(214, 204, 182), Enum.Material.Concrete, { shadow = false, name = "OfficeCeiling" })
	-- wall clock + category posters on the east liner
	disc(office, 4.6, 0.35, 95.4, 16.5, -128, C.white, Enum.Material.SmoothPlastic, { rz = math.rad(90), name = "OfficeClock" })
	box(office, 0.2, 1.9, 0.28, 95.2, 17.2, -128, C.iron, Enum.Material.Metal, { shadow = false })
	box(office, 0.2, 0.28, 1.5, 95.2, 16.5, -127.3, C.iron, Enum.Material.Metal, { shadow = false })
	for i, cat in ipairs(CATEGORIES) do
		box(office, 0.25, 6.4, 4.6, 95.45, 11.5, -142 + i * 6.2, CAT_INFO[cat].color, Enum.Material.Fabric, { shadow = false, name = "CatPoster_" .. cat })
		box(office, 0.28, 1.5, 3.6, 95.4, 13.6, -142 + i * 6.2, C.white, Enum.Material.Fabric, { shadow = false })
	end
	-- route map on the north wall: board, parchment, route lines, pins
	box(office, 34, 13, 0.5, 58, 12.5, -146.2, C.woodDark, Enum.Material.Wood, { name = "RouteMapBoard" })
	box(office, 32, 11.4, 0.35, 58, 12.5, -145.9, Color3.fromRGB(236, 224, 196), Enum.Material.Fabric, { shadow = false })
	for i, cat in ipairs(CATEGORIES) do
		box(office, 26 - i * 2.5, 0.5, 0.25, 58, 8.6 + i * 2.1, -145.65, CAT_INFO[cat].color, Enum.Material.SmoothPlastic, { shadow = false, name = "RouteLine_" .. cat })
		ball(office, 0.85, 0.85, 0.5, 46 + i * 6.5, 8.6 + i * 2.1, -145.6, CAT_INFO[cat].dark, Enum.Material.SmoothPlastic, { shadow = false })
	end
	-- CrewA declutter: TODAY'S ROUTES board removed (routes live
	-- in the TAKE A JOB tab). The modeled route map stays, now
	-- with a brass compass rose in its corner.
	for i = 0, 3 do
		box(office, 0.28, 3.4 - (i % 2) * 1.4, 0.5, 70.5, 16.4, -145.6,
			C.amber, Enum.Material.Metal, { ry = i * math.pi / 4, shadow = false, name = "RouteCompass" })
	end
	ball(office, 0.9, 0.9, 0.5, 70.5, 16.4, -145.55, C.amber,
		Enum.Material.Metal, { shadow = false, name = "RouteCompassHub" })
	-- dispatcher desks (two), monitors, radio shelf, chairs
	for _, dx in ipairs({ 48, 68 }) do
		box(office, 15, 0.55, 5, dx, 3.6, -140, C.woodDark, Enum.Material.Wood, { collide = true, name = "DispatchDesk" })
		for _, sx in ipairs({ -6.8, 6.8 }) do box(office, 0.7, 3.1, 4.4, dx + sx, 1.9, -140, C.woodDark, Enum.Material.Wood, { collide = true }) end
		box(office, 4.6, 2.9, 0.35, dx - 2.5, 5.6, -141.6, C.iron, Enum.Material.Metal, { name = "DispatchMonitor" })
		box(office, 4.2, 2.5, 0.18, dx - 2.5, 5.6, -141.35, Color3.fromRGB(160, 214, 196), Enum.Material.Neon, { noJitter = true, shadow = false })
		box(office, 3.6, 1.7, 2.6, dx + 3.6, 4.7, -140.6, C.iron, Enum.Material.Metal, { name = "DispatchRadio" })
		ball(office, 0.4, 0.4, 0.4, dx + 2.6, 4.9, -139.2, C.amber, Enum.Material.Neon, { noJitter = true, shadow = false })
		disc(office, 2.4, 0.4, dx, 2.3, -135.6, C.iron, Enum.Material.Fabric, { collide = true, name = "DispatchChair" })
		post(office, 2.1, 0.45, dx, 1.15, -135.6, C.steelDark, Enum.Material.Metal)
	end
	-- break corner east: couch, fridge, counter + microwave, plant
	box(office, 4.2, 2.2, 15, 92.5, 1.9, -122, C.tealMuted, Enum.Material.Fabric, { collide = true, name = "BreakCouch" })
	box(office, 1.6, 4.6, 15, 94.6, 3.1, -122, C.tealMuted, Enum.Material.Fabric, { collide = true })
	for _, cz in ipairs({ -127.5, -122, -116.5 }) do box(office, 3.8, 0.7, 4.6, 92.3, 3.2, cz, jitterColor(C.tealMuted, 0.2), Enum.Material.Fabric, { shadow = false }) end
	box(office, 4.6, 8.6, 4.2, 93, 5.1, -104, C.white, Enum.Material.SmoothPlastic, { collide = true, name = "BreakFridge" })
	box(office, 0.25, 5.6, 3.4, 90.6, 6.2, -104, C.steel, Enum.Material.Metal, { shadow = false })
	box(office, 10, 3.4, 3.6, 89, 2.5, -97.5, C.wood, Enum.Material.WoodPlanks, { collide = true, name = "BreakCounter" })
	box(office, 4.2, 2.6, 3.0, 87, 5.5, -97.5, C.iron, Enum.Material.Metal, { name = "Microwave" })
	box(office, 2.8, 1.8, 0.25, 87, 5.5, -95.9, C.glass, Enum.Material.Glass, { transp = 0.35, refl = 0.3 })
	disc(office, 3.4, 2.2, 41, 1.9, -98, C.brick, Enum.Material.Brick, { collide = true, name = "OfficePlantPot" })
	bush(office, 41, -98, 1.35, 2.6, true)
	-- CrewA declutter: CREW GOALS board + goal cards removed
	-- (goals/contracts live in the panels). West wall now carries
	-- modeled reward shelves: graduated grabbers + category bins.
	for row = 0, 1 do
		local sy = 8.6 + row * 5.2
		box(office, 2.2, 0.45, 30, 37.6, sy, -124, C.woodDark,
			Enum.Material.WoodPlanks, { collide = true, shadow = true, name = "RewardShelf" })
		for i = 1, 5 do
			local gz = -135.5 + i * 4.6
			local metal = i >= 4 and Color3.fromRGB(240, 204, 96)
				or i >= 3 and Color3.fromRGB(198, 204, 212)
				or Color3.fromRGB(196, 138, 82)
			cyl(office, 2.4 + i * 0.3, 0.32, 37.6, sy + 1.5, gz, metal,
				Enum.Material.Metal, { rz = math.rad(18), shadow = false, name = "RewardGrabber" })
			ball(office, 0.85, 0.85, 0.85, 37.6, sy + 2.85 + i * 0.15, gz, metal,
				Enum.Material.Metal, { shadow = false, name = "RewardGrabberClaw" })
			box(office, 1.7, 1.9, 1.7, 37.6, sy + 1.18, gz + 2.1,
				CAT_INFO[CATEGORIES[(i + row) % #CATEGORIES + 1]].color,
				Enum.Material.SmoothPlastic, { collide = true, shadow = true, name = "RewardBin" })
		end
	end
	box(office, 3.4, 9.5, 12, 38.6, 5.5, -104, C.woodDark, Enum.Material.Wood, { collide = true, name = "TrophyCase" })
	box(office, 0.3, 7.6, 10.6, 40.4, 6.2, -104, C.glass, Enum.Material.Glass, { transp = 0.4, refl = 0.4, shadow = false })
	cyl(office, 5.6, 0.4, 39.2, 6.4, -104, Color3.fromRGB(245, 205, 90), Enum.Material.Metal, { rz = math.rad(64), name = "GoldenGrabber" })
	ball(office, 1.15, 0.9, 1.15, 40.6, 8.6, -104, Color3.fromRGB(245, 205, 90), Enum.Material.Neon, { noJitter = true, shadow = false })
	-- ceiling beams + capped hanging lights
	for i = 0, 3 do box(office, 59, 1.0, 1.2, 66, 21.4, -142 + i * 14.5, C.steelDark, Enum.Material.Metal, { name = "OfficeBeam" }) end
	for i = 0, CONFIG.MaxOfficeLights - 1 do
		local lx = 52 + i * 28
		post(office, 4.2, 0.22, lx, 19.6, -120, C.iron, Enum.Material.Metal)
		local shade = disc(office, 4.2, 1.3, lx, 17.2, -120, C.depotGreen, Enum.Material.Metal, { name = "OfficeLampShade" })
		ball(office, 1.25, 1.25, 1.25, lx, 16.5, -120, Color3.fromRGB(255, 232, 180), Enum.Material.Neon, { noJitter = true, shadow = false })
		local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 226, 175)
		pl.Range = 30; pl.Brightness = 1.1; pl.Shadows = false; pl.Parent = shade -- wave4 range trim (was 40)
	end
	npc(office, 58, -134, math.pi, C.blueMuted, C.iron, Color3.fromRGB(220, 180, 150), "cap") -- dispatcher
	-- sorting hall annex west: open canopy over bin row
	local sh = model(g, "SortingHall")
	for _, sx in ipairs({ -196, -160 }) do for _, sz in ipairs({ -58, -18 }) do
		post(sh, 17, 1.1, sx, 8.8, sz, C.steelDark, Enum.Material.Metal, { collide = true })
	end end
	wedge(sh, 48, 3.4, 52, -178, 18.6, -38, Color3.fromRGB(100, 108, 112), Enum.Material.Metal, { ry = math.pi })
	for i = 0, 7 do box(sh, 48.4, 0.5, 1.2, -178, 17.4 + i * 0.32, -60 + i * 6.3, C.steelDark, Enum.Material.Metal, { shadow = false }) end
	sign(sh, 40, 6, -178, 14.6, -11.4, 0, "SORTING HALL", C.depotGreen, C.white)
	for i, cat in ipairs(CATEGORIES) do
		sortingBin(sh, -192 + (i - 1) * 9.5, -30, 0, cat, 0.32)
		sortingBin(sh, -192 + (i - 1) * 9.5, -46, math.pi, cat, 0.32)
	end
	dumpster(sh, -178, -70, 0, C.depotGreen, 0.32)
	-- ROUND 3 INTERIOR: sorting hall is now a real enterable room.
	-- Walls N/W/E + south segments leaving a 22-stud open entrance
	-- (bins stay reachable); conveyor, lockers, break corner, office
	-- nook, catwalk, hanging lights (capped). Collision-safe: every
	-- wall/furniture piece that should block is collide=true, the
	-- entrance and bin approach lanes stay clear.
	local hall = model(sh, "DepotInterior")
	local wallCol, ribCol = Color3.fromRGB(214, 206, 188), Color3.fromRGB(168, 160, 140)
	box(hall, 46, 15, 1.0, -178, 7.8, -60, wallCol, Enum.Material.Metal, { collide = true, name = "InteriorWallN" })
	box(hall, 1.0, 15, 44, -200.5, 7.8, -38, wallCol, Enum.Material.Metal, { collide = true, name = "InteriorWallW" })
	box(hall, 1.0, 15, 44, -155.5, 7.8, -38, wallCol, Enum.Material.Metal, { collide = true, name = "InteriorWallE" })
	box(hall, 11, 15, 1.0, -195, 7.8, -16, wallCol, Enum.Material.Metal, { collide = true, name = "InteriorWallSL" })
	box(hall, 11, 15, 1.0, -161, 7.8, -16, wallCol, Enum.Material.Metal, { collide = true, name = "InteriorWallSR" })
	for i = 0, 11 do box(hall, 0.7, 14.6, 0.5, -198 + i * 3.7, 7.8, -59.3, ribCol, Enum.Material.Metal, { shadow = false }) end
	-- two-tone wainscot + clerestory glass + ceiling fascia/beams (no sky gap, no flat slab)
	box(hall, 46, 4.2, 0.4, -178, 2.4, -59.4, C.depotGreen, Enum.Material.Metal, { shadow = false })
	box(hall, 0.4, 4.2, 44, -199.9, 2.4, -38, C.depotGreen, Enum.Material.Metal, { shadow = false })
	box(hall, 0.4, 4.2, 44, -156.1, 2.4, -38, C.depotGreen, Enum.Material.Metal, { shadow = false })
	for i = 0, 5 do box(hall, 6.2, 3.4, 0.3, -195 + i * 7, 12.6, -59.4, C.glass, Enum.Material.Glass,
		{ transp = 0.25, refl = 0.35, shadow = false, name = "HallClerestory" }) end
	box(hall, 47, 2.6, 1.2, -178, 16.4, -60, C.depotGreen, Enum.Material.Metal, { name = "HallFasciaN" })
	box(hall, 1.2, 2.6, 45, -200.5, 16.4, -38, C.depotGreen, Enum.Material.Metal)
	box(hall, 1.2, 2.6, 45, -155.5, 16.4, -38, C.depotGreen, Enum.Material.Metal)
	for i = 0, 4 do box(hall, 45, 0.9, 1.1, -178, 15.9, -56 + i * 9.5, C.steelDark, Enum.Material.Metal, { name = "HallBeam" }) end
	box(hall, 45, 0.18, 43, -178, 0.35, -38, C.concrete, Enum.Material.Concrete, { collide = true, name = "InteriorFloor" })
	for i = 0, 7 do box(hall, 45, 0.2, 0.35, -178, 0.36, -57 + i * 5.6, C.concreteDark, Enum.Material.Concrete, { shadow = false }) end
	for i = 0, 7 do box(hall, 0.35, 0.2, 43, -197 + i * 5.6, 0.36, -38, C.concreteDark, Enum.Material.Concrete, { shadow = false }) end
	for i, cat in ipairs(CATEGORIES) do -- painted category lanes on the floor
		box(hall, 3.1, 0.1, 34, -192 + (i - 1) * 9.5, 0.5, -33, CAT_INFO[cat].dark,
			Enum.Material.SmoothPlastic, { shadow = false, name = "InteriorLane_" .. cat })
	end
	-- conveyor along the north wall: belt, rollers, rails, legs, piles
	box(hall, 34, 0.5, 3.6, -178, 3.1, -55.5, C.iron, Enum.Material.Rubber, { collide = true, name = "ConveyorBelt" })
	for i = 0, 11 do cyl(hall, 3.4, 0.55, -193 + i * 2.8, 2.75, -55.5, C.steel, Enum.Material.Metal, { rx = math.rad(90) }) end
	for _, sz in ipairs({ -57.5, -53.5 }) do box(hall, 34, 0.8, 0.35, -178, 3.8, sz, C.steelDark, Enum.Material.Metal) end
	for i = 0, 4 do for _, sz in ipairs({ -57, -54 }) do
		box(hall, 0.6, 2.9, 0.6, -192 + i * 7, 1.45, sz, C.steelDark, Enum.Material.Metal, { collide = true }) end end
	for i, cat in ipairs(CATEGORIES) do
		ball(hall, 3.4, 1.7, 2.8, -190 + (i - 1) * 8, 3.9, -55.5, CAT_INFO[cat].color, Enum.Material.Fabric, { name = "SortedPile_" .. cat })
		ball(hall, 2.2, 1.2, 2.0, -188.6 + (i - 1) * 8, 4.4, -55.2, CAT_INFO[cat].dark, Enum.Material.Fabric)
	end
	wedge(hall, 5, 4.5, 4.6, -159.5, 5.2, -55.5, C.amber, Enum.Material.Metal, { ry = math.pi / 2, name = "ConveyorHopper" })
	-- lockers on the east wall (vents, handles, bench)
	for i = 0, 5 do
		local lz = -52 + i * 3.1
		box(hall, 1.6, 7.6, 2.8, -157.6, 4.1, lz, i % 2 == 0 and C.depotGreen or C.tealMuted, Enum.Material.Metal, { collide = true, name = "Locker" })
		for v = 0, 2 do box(hall, 0.2, 0.28, 1.8, -156.7, 6.6 - v * 0.55, lz, C.iron, Enum.Material.Metal, { shadow = false }) end
		ball(hall, 0.32, 0.32, 0.32, -156.7, 4.2, lz + 0.9, C.steel, Enum.Material.Metal)
	end
	box(hall, 2.2, 0.45, 17, -159.6, 1.5, -44.5, C.wood, Enum.Material.WoodPlanks, { collide = true, name = "LockerBench" })
	-- break corner SW: table, stools, cooler, corkboard with route cards
	disc(hall, 5.4, 0.4, -194, 2.9, -22, C.wood, Enum.Material.WoodPlanks, { collide = true, name = "BreakTable" })
	post(hall, 2.7, 0.7, -194, 1.35, -22, C.steelDark, Enum.Material.Metal, { collide = true })
	for i = 0, 3 do local a = i * math.pi / 2 + 0.4
		disc(hall, 1.9, 0.35, -194 + math.cos(a) * 3.6, 1.9, -22 + math.sin(a) * 3.6, C.redMuted, Enum.Material.SmoothPlastic, { collide = true })
		post(hall, 1.8, 0.4, -194 + math.cos(a) * 3.6, 0.9, -22 + math.sin(a) * 3.6, C.steelDark, Enum.Material.Metal) end
	box(hall, 3.2, 4.6, 2.2, -198.2, 2.6, -27, C.white, Enum.Material.SmoothPlastic, { collide = true, name = "BreakCooler" })
	box(hall, 3.0, 1.6, 0.3, -198.2, 4.2, -25.8, C.glass, Enum.Material.Glass, { transp = 0.3, refl = 0.3 })
	box(hall, 0.35, 5.5, 11, -199.7, 7.5, -24, C.mulch, Enum.Material.Wood, { name = "RouteBoard" })
	for i = 0, 5 do box(hall, 0.2, 1.7, 1.3, -199.4, 8.4 - math.floor(i / 3) * 2.2, -27.5 + (i % 3) * 3.4,
		pick({ C.white, C.amber, C.tealMuted }), Enum.Material.Fabric, { shadow = false }) end
	-- office nook SE: desk, monitor glow, chair, shelf of binders
	box(hall, 8.5, 0.5, 3.4, -161, 3.0, -21, C.woodDark, Enum.Material.Wood, { collide = true, name = "OfficeDesk" })
	for _, sx in ipairs({ -164.6, -157.4 }) do box(hall, 0.6, 2.8, 3.0, sx, 1.4, -21, C.woodDark, Enum.Material.Wood, { collide = true }) end
	box(hall, 3.4, 2.2, 0.3, -161, 4.7, -22.2, C.iron, Enum.Material.Metal, { name = "OfficeMonitor" })
	box(hall, 3.1, 1.9, 0.16, -161, 4.7, -22.0, Color3.fromRGB(170, 220, 200), Enum.Material.Neon, { noJitter = true, shadow = false })
	disc(hall, 2.1, 0.4, -161, 2.0, -18.6, C.iron, Enum.Material.Fabric, { collide = true, name = "OfficeChair" })
	post(hall, 1.9, 0.45, -161, 0.95, -18.6, C.steelDark, Enum.Material.Metal)
	box(hall, 2.1, 2.4, 0.35, -161, 3.6, -17.7, C.iron, Enum.Material.Fabric)
	for sh2 = 0, 2 do
		box(hall, 9, 0.4, 1.8, -161, 5.6 + sh2 * 2.3, -17.2, C.woodDark, Enum.Material.Wood)
		for i = 0, 6 do box(hall, 0.95, 1.9, 1.4, -164.4 + i * 1.15, 6.7 + sh2 * 2.3, -17.2,
			pick({ C.depotGreen, C.amber, C.blueMuted, C.redMuted }), Enum.Material.Fabric, { shadow = false }) end
	end
	-- catwalk along west wall + stairs (collide, railed)
	box(hall, 4.2, 0.45, 38, -197.6, 10.6, -38, C.steelDark, Enum.Material.Metal, { collide = true, name = "Catwalk" })
	for i = 0, 9 do post(hall, 2.6, 0.32, -195.7, 12.1, -55 + i * 3.9, C.steel, Enum.Material.Metal) end
	cyl(hall, 37, 0.3, -195.7, 13.4, -38, C.steel, Enum.Material.Metal, { rx = math.rad(90) })
	for i = 0, 6 do box(hall, 4.0, 0.45, 2.2, -197.6, 1.2 + i * 1.45, -12.5 - i * 1.9, C.steelDark, Enum.Material.Metal, { collide = true, name = "CatwalkStair" }) end
	-- hanging work lights (capped PointLights) + shades + cords
	for i = 0, CONFIG.MaxInteriorLights - 1 do
		local lx = -190 + i * 12
		post(hall, 3.4, 0.22, lx, 15.2, -38, C.iron, Enum.Material.Metal)
		local shade = disc(hall, 3.6, 1.1, lx, 13.4, -38, C.depotGreen, Enum.Material.Metal, { name = "HallLampShade" })
		ball(hall, 1.1, 1.1, 1.1, lx, 12.8, -38, Color3.fromRGB(255, 232, 180), Enum.Material.Neon, { noJitter = true, shadow = false })
		local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 226, 175)
		pl.Range = 28; pl.Brightness = 1.15; pl.Shadows = false; pl.Parent = shade -- wave4 range trim (was 34)
	end
	sign(hall, 26, 4.2, -178, 9.6, -59.2, 0, "SORT RIGHT - ACCURACY PAYS", C.depotGreen, C.white)
	npc(hall, -170, -49.5, math.pi, C.tealMuted, C.iron, Color3.fromRGB(172, 124, 92), "cap") -- hall sorter at the belt
	-- truck yard: parked compactors, wash bay, fuel island
	-- Yard truck: parked decorative asset (Bobby Jan 1, not driveable).
	local crewTruck, crewMouth, crewRam = CONFIG.hybridTruck(g, 128, -52, 0.12, 0.32, "CITY CLEANUP")
	compactorTruck(g, 158, -52, -0.06, 0.32, "RECYCLE CREW")
	compactorTruck(g, 128, -96, math.pi + 0.05, 0.32, "CITY CLEANUP")
	-- Hybrid crew truck demo: ram plate compact cycle in the bay
	-- (only when generated body present; part fallback stays still).
	if crewTruck:GetAttribute("HybridTruck") then
		CONFIG._heroTruck.plate = crewRam
		task.spawn(function()
			while crewRam and crewRam.Parent do
				task.wait(14)
				CONFIG.compactCycle(crewRam, crewMouth, 2.0, 2.2)
			end
		end)
	end
	-- Bobby Jan 1: truck is parked decoration only -- NO vehicle
	-- registration, seat, or enter/exit prompts. Stationary
	-- hopper/ram demo above stays; finale compactor unchanged.
	-- parked display bay: painted lines, wheel stops, sign
	for _, bx in ipairs({ 120.5, 135.5 }) do
		box(g, 0.55, 0.1, 38, bx, 0.4, -52, Color3.fromRGB(232, 204, 110),
			Enum.Material.SmoothPlastic, { shadow = false, name = "TruckBayLine" })
	end
	box(g, 15.5, 0.1, 0.55, 128, 0.4, -71.5, Color3.fromRGB(232, 204, 110),
		Enum.Material.SmoothPlastic, { shadow = false, name = "TruckBayLine" })
	for _, bx in ipairs({ 124.3, 131.7 }) do
		box(g, 3.4, 0.85, 0.9, bx, 0.72, -69.5, C.concreteDark, Enum.Material.Concrete,
			{ collide = true, name = "WheelStop" })
	end
	sign(g, 24, 5, 114, 8.6, -34, 0.35,
		"CREW TRUCK\nParked - depot display", C.amber, C.iron, { double = true })
	for _, sp in ipairs({ { 106, -34 }, { 122, -34 } }) do
		post(g, 8.6, 0.6, sp[1], 4.3, sp[2], C.steelDark, Enum.Material.Metal, { collide = true })
	end
	for i = 0, 5 do cone(g, 108 + i * 7.5, -30 + (i % 2) * 2.2, 0.32) end
	-- Round 5 detail iter 1 (sorting-hall eye: bins boxy, lanes flat,
	-- ceiling dark): hanging category signs over the bin rows, floor
	-- drain channel down the hall centre, conveyor side guards.
	for i, cat in ipairs(CATEGORIES) do
		local bx = -192 + (i - 1) * 9.5
		sign(hall, 7.5, 2.6, bx, 10.8, -30, 0, CAT_INFO[cat].label,
			CAT_INFO[cat].color, C.white, { double = true })
		for _, sx in ipairs({ -3.2, 3.2 }) do
			post(hall, 4.6, 0.18, bx + sx, 13.6, -30, C.iron, Enum.Material.Metal, { shadow = false })
		end
	end
	box(hall, 1.5, 0.14, 40, -178, 0.52, -38, C.iron, Enum.Material.Metal,
		{ shadow = false, name = "HallDrain" })
	for i = 0, 11 do
		box(hall, 1.7, 0.16, 0.35, -178, 0.54, -56 + i * 3.3, C.steelDark,
			Enum.Material.Metal, { shadow = false, name = "HallDrainGrate" })
	end
	for _, sz in ipairs({ -57.9, -53.1 }) do
		box(hall, 34, 1.7, 0.22, -178, 4.6, sz, Color3.fromRGB(196, 150, 62),
			Enum.Material.Metal, { shadow = false, name = "ConveyorGuard" })
	end
	for i = 0, 7 do
		box(hall, 0.4, 1.1, 0.26, -193 + i * 4.3, 4.6, -53.05, C.iron,
			Enum.Material.Metal, { shadow = false })
	end
	local wb = model(g, "WashBay")
	for _, sx in ipairs({ 186, 222 }) do for _, sz in ipairs({ -118, -82 }) do post(wb, 15, 1.0, sx, 7.8, sz, C.steelDark, Enum.Material.Metal, { collide = true }) end end
	box(wb, 44, 1.2, 44, 204, 15.9, -100, Color3.fromRGB(104, 112, 116), Enum.Material.Metal)
	box(wb, 40, 0.5, 40, 204, 0.55, -100, C.concreteDark, Enum.Material.Concrete, { collide = true })
	for i = 0, 4 do box(wb, 1.2, 0.56, 38, 190 + i * 7, 0.6, -100, C.steelDark, Enum.Material.Metal, { shadow = false }) end
	sign(wb, 30, 5, 204, 12.8, -79.6, 0, "TRUCK WASH", C.blueMuted, C.white)
	for i = 0, 3 do barrel(wb, 188 + i * 4.2, -76, pick({ C.blueMuted, C.depotGreen, C.steel }), 0.32) end
	-- Bobby Jan 1: NO physical job board (clutter next to the
	-- TAKE A JOB tab). Jobs open from the tab / J key only; the
	-- plaza west of spawn stays open. Demo sorting bins below
	-- are the verb tutorial, not a board.
	local shopAnchor = box(g, 2, 2, 2, HUB_SHOP.x, 4, HUB_SHOP.z + 12, C.white,
		Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false, name = "GearShopAnchor" })
	prompt(shopAnchor, "Open gear shop", "Gear shop", 16, function(p)
		R.OpenPanel:FireClient(p, "shop")
	end, 0.6)
	-- CrewA declutter: HOW IT WORKS board + posts removed (verb
	-- is in HOW TO PLAY + objective; demo bins west already show
	-- it). Footprint is open plaza: category-color paving inlay
	-- discs (walk-over) + two planters framing the shop lane.
	for i, cat in ipairs(CATEGORIES) do
		disc(g, 5.2, 0.16, 11.6 + i * 4.2, 0.58, 52, CAT_INFO[cat].color,
			Enum.Material.Concrete, { shadow = false, name = "SortInlay" })
		disc(g, 3.4, 0.18, 11.6 + i * 4.2, 0.60, 52, C.concrete,
			Enum.Material.Concrete, { shadow = false, name = "SortInlayCore" })
	end
	for _, px in ipairs({ 7.5, 32.5 }) do
		disc(g, 3.6, 1.7, px, 1.35, 52, C.brick, Enum.Material.Brick,
			{ collide = true, shadow = true, name = "SortPlanter" })
		bush(g, px, 52, 1.15, 3.1, true)
	end
	-- painted ground arrows: spawn -> gear shop (right); jobs = TAKE A JOB tab
	local function chevron(cx, cz, ang, col, nm)
		for _, s in ipairs({ -1, 1 }) do
			box(g, 0.55, 0.12, 2.2, cx + math.cos(ang) * s * 0.75, 0.58, cz - math.sin(ang) * s * 0.75, col,
				Enum.Material.SmoothPlastic, { ry = ang + s * 0.72, shadow = false, name = nm })
		end
	end
	for i = 0, 3 do
		chevron(8 + i * 6.5, 58 - i * 5.5, math.rad(-140), C.tealMuted, "SpawnArrowShop")
	end
	-- plaza medallion: concentric paving rings + category inlay spokes at spawn
	for i, r in ipairs({ 17, 13.5, 10 }) do
		disc(g, r * 2, 0.14, 0, 0.52 + i * 0.02, 62,
			i % 2 == 0 and C.concreteDark or jitterColor(C.concrete, 0.12),
			Enum.Material.Concrete, { shadow = false, name = "PlazaMedallion" })
	end
	for i, cat in ipairs(CATEGORIES) do
		local a = (i - 1) * math.pi / 2 + math.pi / 4
		box(g, 0.9, 0.12, 2.6, math.sin(a) * 11.8, 0.58, 62 + math.cos(a) * 11.8,
			CAT_INFO[cat].color, Enum.Material.SmoothPlastic, { ry = a, shadow = false, name = "PlazaSpoke_" .. cat })
	end
	for i = 1, 8 do local a = i / 8 * math.pi * 2 -- reflective bollards ring the medallion
		local bx, bz = math.sin(a) * 20, 62 + math.cos(a) * 20
		post(g, 2.7, 0.85, bx, 1.65, bz, C.steelDark, Enum.Material.Metal, { collide = true, name = "Bollard" })
		disc(g, 0.92, 0.42, bx, 2.55, bz, C.amber, Enum.Material.SmoothPlastic, { name = "BollardBand" })
	end
	disc(g, 7.5, 0.22, 0, 0.68, 62, C.depotGreen, Enum.Material.Concrete, { shadow = false, name = "MedallionCenter" })
	disc(g, 4.6, 0.26, 0, 0.7, 62, C.depotCream, Enum.Material.Concrete, { shadow = false, name = "MedallionCore" })
	-- demo sorting bins by the tutorial sign (decorative, not Bin_ models)
	for i, cat in ipairs(CATEGORIES) do
		local bx = 12.5 + (i - 1) * 5.2
		box(g, 3.6, 3.6, 3.2, bx, 2.2, 47, CAT_INFO[cat].color, Enum.Material.Metal, { collide = true, name = "DemoBin_" .. cat })
		box(g, 3.9, 0.4, 3.5, bx, 4.2, 47, CAT_INFO[cat].dark, Enum.Material.Metal, { name = "DemoBinLid_" .. cat })
		local dl = box(g, 2.8, 1.0, 0.16, bx, 2.9, 48.68, C.white, Enum.Material.SmoothPlastic, { noJitter = true, name = "DemoBinLabel_" .. cat })
		local dgui = Instance.new("SurfaceGui"); dgui.Face = Enum.NormalId.Back; dgui.Parent = dl
		local dtl = Instance.new("TextLabel"); dtl.Size = UDim2.fromScale(1, 1); dtl.BackgroundTransparency = 1
		dtl.Text = CAT_INFO[cat].symbol .. " " .. CAT_INFO[cat].label; dtl.TextScaled = true; dtl.Font = Enum.Font.GothamBold
		catShapeBadge(g, cat, bx + 1.15, 1.45, 48.72, 0, 0.72)
		dtl.TextColor3 = CAT_INFO[cat].dark; dtl.Parent = dgui
		box(g, 3.6, 0.5, 3.2, bx, 0.75, 47, CAT_INFO[cat].dark, Enum.Material.Metal, { name = "DemoBinBase_" .. cat })
		for _, wx in ipairs({ -1.3, 1.3 }) do wheel(g, bx + wx, 0.55, 45.7, 1.1, 0) end
	end
	-- flower planters flanking spawn
	for _, sx in ipairs({ -9, 9 }) do
		box(g, 7, 1.6, 2.6, sx, 0.9, 68, C.brick, Enum.Material.Brick, { collide = true })
		box(g, 6.6, 0.5, 2.2, sx, 1.85, 68, C.mulch, Enum.Material.Ground, { shadow = false })
		for i = -2, 2 do
			ball(g, 1.15, 0.9, 1.15, sx + i * 1.35, 2.5, 68, pick({ C.leaf1, C.leaf2 }), Enum.Material.Grass, { shadow = false })
			ball(g, 0.42, 0.42, 0.42, sx + i * 1.35 + 0.3, 3.05, 67.7,
				pick({ Color3.fromRGB(206, 120, 140), Color3.fromRGB(232, 196, 110), Color3.fromRGB(240, 240, 235) }),
				Enum.Material.SmoothPlastic, { shadow = false })
		end
	end
	for i, cat in ipairs(CATEGORIES) do sortingBin(g, -36 + (i - 1) * 8.6, 30, 0, cat, 0.34) end -- demo bins, board gone
	-- reclaimed board footprint: flat category-colour paving inlay
	-- (procedural detail at ankle height, walk-over, no structure)
	for i, cat in ipairs(CATEGORIES) do
		box(g, 6.4, 0.1, 2.0, -30 + (i - 1) * 8, 0.56, 44,
			CAT_INFO[cat].color, Enum.Material.Concrete,
			{ shadow = false, name = "PlazaCategoryInlay" })
	end
	box(g, 34, 0.08, 0.7, -18, 0.55, 41.6, C.depotCream,
		Enum.Material.Concrete, { shadow = false, name = "PlazaInlayEdge" })
	box(g, 34, 0.08, 0.7, -18, 0.55, 46.4, C.depotCream,
		Enum.Material.Concrete, { shadow = false, name = "PlazaInlayEdge" })
	-- shop kiosk east of plaza
	local shop = model(g, "ShopKiosk")
	box(shop, 34, 13, 24, HUB_SHOP.x, 6.8, HUB_SHOP.z - 4, C.depotCream, Enum.Material.Concrete, { collide = true })
	for i = 0, 5 do box(shop, 34.4, 0.45, 24.4, HUB_SHOP.x, 2.2 + i * 2.1, HUB_SHOP.z - 4, jitterColor(C.depotCream, 0.18), Enum.Material.Concrete, { shadow = false }) end
	wedge(shop, 38, 4.6, 15, HUB_SHOP.x, 15.6, HUB_SHOP.z + 3.4, C.depotGreen, Enum.Material.Metal, { ry = math.pi })
	wedge(shop, 38, 4.6, 15, HUB_SHOP.x, 15.6, HUB_SHOP.z - 11.4, jitterColor(C.depotGreen, 0.15), Enum.Material.Metal, {})
	sign(shop, 30, 5.6, HUB_SHOP.x, 11.6, HUB_SHOP.z + 8.2, 0, "GEAR SHOP", C.amber, C.iron)
	box(shop, 26, 5.6, 0.5, HUB_SHOP.x, 5.6, HUB_SHOP.z + 8.1, C.glass, Enum.Material.Glass, { transp = 0.32, refl = 0.35 })
	for i = 0, 4 do box(shop, 0.45, 5.6, 0.4, HUB_SHOP.x - 10.4 + i * 5.2, 5.6, HUB_SHOP.z + 8.25, C.steelDark, Enum.Material.Metal) end
	box(shop, 28, 1.1, 3.2, HUB_SHOP.x, 2.6, HUB_SHOP.z + 9.6, C.wood, Enum.Material.WoodPlanks, { collide = true })
	for sh2 = 0, 2 do -- interior shelves visible through shop glass
		box(shop, 24, 0.45, 2.2, HUB_SHOP.x, 3.4 + sh2 * 2.6, HUB_SHOP.z + 4.6, C.woodDark, Enum.Material.Wood)
		for i = 0, 7 do box(shop, 1.9, 1.9, 1.7, HUB_SHOP.x - 10 + i * 2.9, 4.6 + sh2 * 2.6, HUB_SHOP.z + 4.6,
			pick({ C.amber, C.tealMuted, C.blueMuted, C.redMuted, C.depotGreen }), Enum.Material.SmoothPlastic, { shadow = false }) end
	end
	box(shop, 26, 7.5, 0.4, HUB_SHOP.x, 6.2, HUB_SHOP.z + 2.8, Color3.fromRGB(240, 226, 196), Enum.Material.SmoothPlastic, { shadow = false })
	for i = 0, 3 do -- grabber tools displayed on counter
		local gx = HUB_SHOP.x - 9 + i * 6
		cyl(shop, 5.2, 0.32, gx, 5.4, HUB_SHOP.z + 9.4, C.steel, Enum.Material.Metal, { rz = math.rad(72) })
		ball(shop, 0.85, 0.7, 0.85, gx + 2.3, 7.6, HUB_SHOP.z + 9.4, C.redMuted, Enum.Material.Metal)
	end
	-- plaza dressing: planters, benches, lamps, trees, flag poles
	for _, px in ipairs({ -70, -52, 62, 80 }) do
		disc(g, 11, 1.5, px, 1.05, 66, C.brick, Enum.Material.Brick, { collide = true })
		disc(g, 9.6, 0.5, px, 1.95, 66, C.mulch, Enum.Material.Ground)
		bush(g, px, 66, 1.5, 1.9, true)
	end
	for _, bx in ipairs({ -64, 58 }) do bench(g, bx, 44, 0, 0.34) bench(g, bx, 76, math.pi, 0.34) end
	for _, lx in ipairs({ -84, -44, 44, 84 }) do lampPost(g, lx, 88, 0.34) lampPost(g, lx, 18, 0.34) end
	for _, lx in ipairs({ -180, -110, -40, 40, 110, 180 }) do lampPost(g, lx, -8, 0.32, { 0, -4 }) end
	for _, t in ipairs({ { -120, 96 }, { -96, 60 }, { 104, 84 }, { 128, 52 }, { -150, 30 }, { 160, 20 }, { -210, 90 }, { 215, 96 } }) do
		tree(g, t[1], t[2], rng:NextNumber(0.95, 1.25))
	end
	for _, t in ipairs({ { -228, -30 }, { 232, -40 }, { -228, 130 }, { 232, 140 } }) do pine(g, t[1], t[2], 1.15) end
	for _, fx in ipairs({ -24, 0, 24 }) do
		post(g, 30, 0.42, fx, 15.3, 92, C.steel, Enum.Material.Metal, { collide = true })
		ball(g, 0.85, 0.85, 0.85, fx, 30.7, 92, C.amber, Enum.Material.Metal)
		for seg = 0, 2 do
			local flag = box(g, 2.7, 4.0 - seg * 0.35, 0.16, fx + 1.5 + seg * 2.55, 27.7 - seg * 0.28, 92 + seg * 0.55,
				fx == 0 and C.depotGreen or C.amber, Enum.Material.Fabric, { noJitter = true })
			flag.CFrame = flag.CFrame * CFrame.Angles(0, 0.22 + seg * 0.3, 0.04 * seg)
			local stripe = box(g, 2.7, 0.85, 0.18, fx + 1.5 + seg * 2.55, 26.9 - seg * 0.28, 92 + seg * 0.55, C.white, Enum.Material.Fabric, { noJitter = true, shadow = false })
			stripe.CFrame = stripe.CFrame * CFrame.Angles(0, 0.22 + seg * 0.3, 0.04 * seg)
		end
		box(g, 0.5, 4.2, 0.3, fx + 0.4, 27.6, 92, C.white, Enum.Material.Fabric, { noJitter = true })
	end
	-- crates / pallets / barrels clusters, scale pad, reserved lot
	palletStack(g, -96, -52, 0.2, 4, 0.32); palletStack(g, -88, -44, -0.15, 3, 0.32)
	crate(g, 92, 0.32, -34, 4.6, 0.3); crate(g, 97.5, 0.32, -36, 3.8, -0.2); crate(g, 94, 4.9, -35, 3.4, 0.55)
	for i = 0, 4 do barrel(g, -118 + i * 4.4, -64, pick({ C.depotGreen, C.blueMuted, C.steelDark }), 0.32) end
	box(g, 52, 0.7, 15, 0, 0.62, -24, C.steelDark, Enum.Material.Metal, { collide = true, name = "ScalePad" })
	for i = 0, 6 do box(g, 0.6, 0.78, 14.6, -21 + i * 7, 0.66, -24, C.steel, Enum.Material.Metal, { shadow = false }) end
	sign(g, 22, 4.4, 34, 4.6, -24, math.pi / 2, "WEIGH SCALE", C.iron, C.white, { double = true })
	post(g, 4.4, 0.5, 34, 2.2, -24, C.steelDark, Enum.Material.Metal, { collide = true })
	local lot = model(g, "ReservedLot")
	box(lot, 120, 0.26, 84, -168, 0.13, 128, Color3.fromRGB(150, 140, 118), Enum.Material.Ground, { collide = true })
	speckle(lot, -168, 128, 112, 76, 16, { Color3.fromRGB(132, 122, 102), Color3.fromRGB(166, 156, 134) }, 0.28, 0.8, 2.4, Enum.Material.Ground)
	grassTufts(lot, -168, 128, 110, 74, 7, 0.26)
	palletStack(lot, -196, 108, 0.4, 3, 0.26); crate(lot, -142, 0.26, 146, 5, 0.2); crate(lot, -136, 0.26, 142, 4, -0.3)
	sign(lot, 30, 7, -168, 6.4, 92, 0, "FUTURE CREW YARD", C.concreteDark, C.iron, { double = true })
	for _, sx in ipairs({ -182, -154 }) do post(lot, 6.4, 0.6, sx, 3.2, 92, C.woodDark, Enum.Material.Wood, { collide = true }) end
	-- power poles + sagging wires along yard edge
	local poleTops = {}
	for i = 0, 5 do
		local px = -210 + i * 84
		powerPole(g, px, -196)
		table.insert(poleTops, px)
	end
	for i = 1, #poleTops - 1 do
		for _, off in ipairs({ -3.8, 0, 3.8 }) do
			wireSpan(g, V(poleTops[i] + off, 25.6, -196), V(poleTops[i + 1] + off, 25.6, -196), 2.6)
		end
	end
	perimeter(g, 540, 440, "chain", 6.5)
	-- entry gate posts + arch sign
	for _, sx in ipairs({ -26, 26 }) do
		box(g, 2.6, 13, 2.6, sx, 6.5, 220, C.brick, Enum.Material.Brick, { collide = true })
		ball(g, 2.2, 1.6, 2.2, sx, 13.7, 220, C.concrete, Enum.Material.Concrete)
	end
	sign(g, 46, 7.5, 0, 15.5, 220, math.pi, "CITY CLEANUP", C.depotGreen, C.white, { double = true })
	-- hub cast
	npc(g, HUB_SHOP.x - 6, HUB_SHOP.z + 13, math.pi, C.amber, C.iron, Color3.fromRGB(196, 150, 116), "cap")
	npc(g, -40, 52, 1.2, C.depotGreen, C.steelDark, Color3.fromRGB(140, 100, 76), "hard")
	local walker = npc(g, -70, -20, 1.57, C.blueMuted, C.iron, Color3.fromRGB(220, 180, 150), "cap")
	walker.patrol = { { -64, -8 }, { 64, -8 }, { 64, 22 }, { -64, 22 } }
	local walker2 = npc(g, 70, 70, -1.57, C.tealMuted, C.steelDark, Color3.fromRGB(160, 116, 88), nil)
	walker2.patrol = { { 56, 76 }, { -64, 76 }, { -64, 30 }, { 56, 30 } }
	-- crewB: sorting demo station east of spawn path - modelled table,
	-- 4 category mini-bins with shape badges, cans to sort, and two
	-- crew visibly doing the verb (grab-dip cycle, see NPC anim).
	box(g, 3.2, 0.35, 11, 14.5, 2.6, 52, C.wood, Enum.Material.WoodPlanks, { collide = true, name = "SortDemoTable" })
	for _, lz in ipairs({ 47.4, 56.6 }) do for _, lx in ipairs({ 13.2, 15.8 }) do
		box(g, 0.35, 2.5, 0.35, lx, 1.25, lz, C.steelDark, Enum.Material.Metal, { name = "SortDemoLeg" })
	end end
	for i, cat in ipairs(CATEGORIES) do
		local bz = 47.8 + (i - 1) * 2.85
		box(g, 2.1, 2.3, 2.3, 11.6, 1.15, bz, CAT_INFO[cat].color, Enum.Material.Metal, { collide = true, name = "SortDemoBin_" .. cat })
		box(g, 2.3, 0.3, 2.5, 11.6, 2.45, bz, CAT_INFO[cat].dark, Enum.Material.Metal, { name = "SortDemoBinRim" })
		box(g, 0.18, 1.0, 1.0, 12.72, 1.5, bz, C.white, Enum.Material.SmoothPlastic, { ry = math.pi / 4, shadow = false, name = "SortDemoBadge_" .. cat })
		ball(g, 0.62, 0.85, 0.62, 14.5, 3.25, bz, CAT_INFO[cat].color, Enum.Material.Metal, { name = "SortDemoCan" })
	end
	local sorter1 = npc(g, 17.6, 49.6, -math.pi / 2, C.depotGreen, C.iron, Color3.fromRGB(196, 150, 116), "cap")
	sorter1.verb = "sort"
	local sorter2 = npc(g, 17.6, 54.6, -math.pi / 2, C.amber, C.steelDark, Color3.fromRGB(140, 100, 76), nil)
	sorter2.verb = "sort"
	-- hired-crew stations (west side): role-colour floor mats so an
	-- empty slot reads as a workstation, filled when that worker hired
	for i, col in ipairs({ Color3.fromRGB(196, 90, 70), Color3.fromRGB(70, 130, 220), Color3.fromRGB(150, 80, 200) }) do
		disc(g, 3.4, 0.14, 8.4, 0.62, 44.2 + i * 4, col, Enum.Material.Rubber,
			{ shadow = false, name = "HiredWorkerMat" })
		disc(g, 2.2, 0.16, 8.4, 0.64, 44.2 + i * 4, C.cream, Enum.Material.Rubber,
			{ shadow = false, name = "HiredWorkerMatCore" })
	end

	-- WAVE 5 final detail (spawn eye: flat plaza foreground; sorting-hall
	-- eye: bare side walls): category paver discs flanking the entry road,
	-- flower balls along the plaza brick edge, category banners + hanging
	-- lamp shades inside the sorting hall. Non-collidable, off walk lanes.
	for i, cat in ipairs(CATEGORIES) do
		for _, sx in ipairs({ -7.5, 7.5 }) do
			disc(g, 2.4, 0.16, sx * 1.7, 0.42, 30 + i * 7, CAT_INFO[cat].color,
				Enum.Material.SmoothPlastic, { shadow = false, name = "EntryDisc_" .. cat })
		end
	end
	for i = -5, 5 do
		ball(g, 1.15, 0.95, 1.15, i * 6, 0.85, 15.2,
			({ Color3.fromRGB(250, 130, 150), Color3.fromRGB(255, 214, 90),
				Color3.fromRGB(170, 210, 250) })[i % 3 + 1],
			Enum.Material.SmoothPlastic, { shadow = false, name = "PlazaBloom" })
		ball(g, 1.7, 0.8, 1.7, i * 6, 0.5, 15.2, C.leaf2,
			Enum.Material.Grass, { shadow = false, name = "PlazaBloomLeaf" })
	end
	for _, sx in ipairs({ -200.3, -155.7 }) do
		for i, cat in ipairs(CATEGORIES) do
			box(g, 0.3, 7.2, 4.6, sx, 9.2, -56 + i * 9.5, CAT_INFO[cat].color,
				Enum.Material.Fabric, { shadow = false, name = "HallBanner_" .. cat })
			box(g, 0.34, 1.3, 3.6, sx, 11.6, -56 + i * 9.5, C.white,
				Enum.Material.Fabric, { shadow = false, name = "HallBannerStripe" })
		end
	end
	-- Round 4 iter2: hall upper side walls still bare between banners;
	-- long category-green bands + cream stripe give them a surface.
	for _, sx in ipairs({ -200.35, -155.65 }) do
		box(g, 0.22, 1.5, 62, sx, 12.9, -31, C.depotGreen, Enum.Material.Metal,
			{ shadow = false, name = "HallWallBand" })
		box(g, 0.24, 0.42, 62, sx, 11.95, -31, C.cream, Enum.Material.Metal,
			{ shadow = false, name = "HallWallStripe" })
		box(g, 0.22, 2.8, 62, sx, 2.2, -31, C.concreteDark, Enum.Material.Concrete,
			{ shadow = false, name = "HallWallSkirt" })
	end
	for _, zz in ipairs({ -52, -40, -28 }) do
		post(g, 2.6, 0.22, -178, 14.6, zz, C.iron, Enum.Material.Metal, { shadow = false })
		ball(g, 2.5, 1.5, 2.5, -178, 12.9, zz, Color3.fromRGB(255, 226, 170),
			Enum.Material.Neon, { shadow = false, name = "HallLampShade" })
	end
	-- Round 5 detail iter 2 (sorting-hall/spawn/yard re-render): hall
	-- ceiling was a dark beam grid and bin fronts flat; spawn signs read
	-- as blank green slabs in part-data (text faces away), planters as
	-- brown boxes. Add pale ceiling lenses (no new PointLights), wall
	-- panel seams, bin-front ribs + category floor arrows, sign frame
	-- stripes on both faces, planter brick courses + rim, yard asphalt
	-- patches and a painted drive arrow so the crew-truck lane reads.
	for _, zz in ipairs({ -52, -40, -28 }) do
		box(g, 30, 0.18, 1.7, -178, 15.15, zz, Color3.fromRGB(238, 240, 232), Enum.Material.Neon, { shadow = false, noJitter = true, name = "HallCeilingLens" })
	end
	for i = 0, 6 do
		box(g, 0.24, 11.5, 0.35, -200.15, 7.4, -57 + i * 6.4, C.concreteDark, Enum.Material.Concrete, { shadow = false, name = "HallWallSeam" })
		box(g, 0.24, 11.5, 0.35, -155.85, 7.4, -57 + i * 6.4, C.concreteDark, Enum.Material.Concrete, { shadow = false, name = "HallWallSeam" })
	end
	for i, cat in ipairs(CATEGORIES) do
		local bx = -192 + (i - 1) * 9.5
		for r = -2, 2 do box(g, 0.34, 2.0, 0.18, bx + r * 1.25, 2.15, -26.32, CAT_INFO[cat].dark, Enum.Material.Metal, { shadow = false, name = "BinFrontRib" }) end
		box(g, 4.8, 0.14, 1.1, bx, 0.62, -22.5, CAT_INFO[cat].color, Enum.Material.SmoothPlastic, { shadow = false, noJitter = true, name = "BinFloorArrow" })
		box(g, 1.7, 0.15, 1.7, bx, 0.63, -21.2, CAT_INFO[cat].color, Enum.Material.SmoothPlastic, { ry = math.pi / 4, shadow = false, noJitter = true })
	end
	for _, sx in ipairs({ -9, 9 }) do
		box(g, 7.35, 0.42, 2.95, sx, 1.78, 68, Color3.fromRGB(196, 168, 140), Enum.Material.Brick, { shadow = false, name = "PlanterRim" })
		for r = 0, 2 do box(g, 7.08, 0.22, 2.68, sx, 0.45 + r * 0.5, 68, Color3.fromRGB(96, 62, 46), Enum.Material.Brick, { shadow = false, name = "PlanterCourse" }) end
	end
	for _, ap in ipairs({ { 96, -34, 18, 9 }, { 154, -74, 22, 11 }, { 112, -118, 16, 8 }, { 178, -28, 14, 7 } }) do
		box(g, ap[3], 0.1, ap[4], ap[1], 0.5, ap[2], Color3.fromRGB(58, 60, 64), Enum.Material.Asphalt, { ry = ap[1] % 7 * 0.04, shadow = false, name = "YardAsphaltPatch" })
	end
	for i = 0, 3 do
		box(g, 1.1, 0.12, 5.2, 104 + i * 7, 0.56, -30, C.amber, Enum.Material.SmoothPlastic, { shadow = false, noJitter = true, name = "YardDriveArrow" })
		box(g, 2.6, 0.13, 2.6, 107.5 + i * 7, 0.57, -30, C.amber, Enum.Material.SmoothPlastic, { ry = math.pi / 4, shadow = false, noJitter = true })
	end
	-- Round 6 detail wave B (spawn foreground flat / hall + office
	-- walls bare at eye level / verb not shown in-world): contracts +
	-- prestige board by the job board, grabber demo stand at spawn,
	-- sorting-hall safety dressing, dispatch prestige shelf, and the
	-- seasonal Park Cleanup Day arch (built only when the flag is on).
	-- CrewA declutter: DAILY+WEEKLY CONTRACTS + PRESTIGE boards
	-- removed at source (both live in the panels; hub-compact was
	-- already killing them). Footprint: modeled coin-crate stack.
	for i, crate in ipairs({ { 38, 1.7, 46, 0 }, { 44.5, 1.7, 46, 12 },
		{ 41.2, 4.9, 46, -8 }, { 41.2, 8.0, 46, 20 } }) do
		box(g, 5.6, 3.2, 5.6, crate[1], crate[2], crate[3], C.wood,
			Enum.Material.WoodPlanks, { ry = math.rad(crate[4]), collide = true,
			shadow = true, name = "ContractCrate" })
		for k = 0, 3 do
			disc(g, 1.15, 0.28, crate[1] - 1.5 + (k % 2) * 3, crate[2] + 1.75,
				crate[3] - 1.5 + math.floor(k / 2) * 3, Color3.fromRGB(240, 204, 96),
				Enum.Material.Metal, { shadow = false, name = "ContractCoin" })
		end
	end
	do -- grabber demo stand: pedestal, angled pole, claw prongs, demo can
		local dg = model(g, "GrabberDemo")
		box(dg, 4.6, 2.6, 4.6, -30, 1.65, 58, C.concrete, Enum.Material.Concrete, { collide = true, name = "DemoPedestal" })
		box(dg, 5.1, 0.5, 5.1, -30, 3.15, 58, C.depotGreen, Enum.Material.Metal, { name = "DemoPedestalCap" })
		disc(dg, 3.4, 0.24, -30, 3.52, 58, C.amber, Enum.Material.SmoothPlastic, { shadow = false, name = "DemoRing" })
		beam(dg, V(-32.2, 3.6, 55.6), V(-29.2, 8.6, 59.6), 0.42, C.steel, Enum.Material.Metal)
		box(dg, 1.15, 0.9, 1.3, -29.0, 8.95, 59.9, C.redMuted, Enum.Material.Metal, { ry = 0.6, name = "DemoClawHead" })
		for _, sx in ipairs({ -0.55, 0.55 }) do
			beam(dg, V(-29.0 + sx, 8.6, 60.4), V(-28.7 + sx * 0.5, 6.9, 61.3), 0.3, C.steelDark, Enum.Material.Metal)
			ball(dg, 0.5, 0.42, 0.62, -28.7 + sx * 0.5, 6.75, 61.45, C.iron, Enum.Material.Rubber, { shadow = false })
		end
		cyl(dg, 1.7, 0.95, -28.7, 5.9, 61.3, Color3.fromRGB(190, 70, 60), Enum.Material.Metal, { rz = math.rad(90), name = "DemoCan" })
		disc(dg, 0.98, 0.2, -28.7, 6.78, 61.3, C.steel, Enum.Material.Metal, { shadow = false })
		sign(dg, 13, 3.4, -30, 6.4, 53.2, 0, "CLICK trash - CLICK its bin", C.depotGreen, C.white, { double = true })
	end
	do -- sorting-hall safety dressing (eye-level walls were bare)
		local hall2 = model(g, "HallSafety")
		disc(hall2, 3.6, 0.3, -178, 12.6, -59.1, C.white, Enum.Material.SmoothPlastic, { rx = math.rad(90), name = "HallClock" })
		disc(hall2, 3.0, 0.34, -178, 12.6, -59.05, C.depotCream, Enum.Material.SmoothPlastic, { rx = math.rad(90), shadow = false })
		box(hall2, 0.22, 1.5, 0.2, -178, 13.15, -58.85, C.iron, Enum.Material.Metal, { shadow = false })
		local minHand = box(hall2, 0.18, 2.1, 0.2, -177.55, 12.35, -58.85, C.iron, Enum.Material.Metal, { shadow = false })
		minHand.CFrame = minHand.CFrame * CFrame.Angles(0, 0, 0.9)
		for i, px in ipairs({ -196, -160 }) do
			sign(hall2, 9, 5, px, 8.6, -59.2, 0,
				i == 1 and "GLOVES ON\nWATCH THE BELT" or "WRONG BIN = CLANG\nACCURACY PAYS",
				i == 1 and C.amber or C.blueMuted, C.white)
		end
		box(hall2, 3.2, 2.4, 1.1, -152.5, 6.2, -44, Color3.fromRGB(238, 238, 234), Enum.Material.Metal, { name = "FirstAidBox" })
		box(hall2, 1.7, 0.55, 0.24, -152.5, 6.2, -43.4, C.redMuted, Enum.Material.SmoothPlastic, { shadow = false })
		box(hall2, 0.55, 1.7, 0.24, -152.5, 6.2, -43.4, C.redMuted, Enum.Material.SmoothPlastic, { shadow = false })
		for i = 0, 1 do -- fire extinguishers by the hall door
			cyl(hall2, 2.6, 0.95, -151.5 + i * 1.6, 2.1, -24, Color3.fromRGB(186, 52, 44), Enum.Material.Metal, { rz = math.rad(90), name = "Extinguisher" })
			disc(hall2, 0.5, 0.4, -151.5 + i * 1.6, 3.6, -24, C.iron, Enum.Material.Metal, { shadow = false })
		end
		for i = 0, 3 do -- broom + grabber rack along the east wall
			beam(hall2, V(-154.5, 1.0, -52 + i * 3.2), V(-153.6, 6.4, -52 + i * 3.2), 0.3, C.wood, Enum.Material.Wood)
			box(hall2, 0.9, 1.6, 0.7, -154.6, 1.1, -52 + i * 3.2,
				i % 2 == 0 and Color3.fromRGB(204, 178, 116) or C.redMuted, Enum.Material.Fabric, { shadow = false })
		end
	end
	do -- dispatch prestige shelf + contract clipboards (office eye)
		local off2 = model(g, "DispatchPrestige")
		box(off2, 20, 0.55, 2.6, 66, 10.4, -146.6, C.woodDark, Enum.Material.Wood, { name = "PrestigeShelf" })
		for i = 0, 4 do
			disc(off2, 2.3, 0.4, 58.5 + i * 3.8, 11.9, -146.6,
				Color3.fromRGB(212 + i * 8, 168 + i * 10, 60), Enum.Material.Metal,
				{ rx = math.rad(90), name = "PrestigeMedal" })
			box(off2, 0.55, 1.6, 0.24, 58.5 + i * 3.8, 13.4, -146.6, C.redMuted, Enum.Material.Fabric, { shadow = false })
		end
		for i = 0, 2 do
			local cb = box(off2, 3.4, 4.6, 0.3, 44 + i * 5.2, 8.8, -147.2,
				Color3.fromRGB(238, 234, 222), Enum.Material.SmoothPlastic, { shadow = false, name = "ContractClipboard" })
			box(off2, 1.5, 0.6, 0.42, 44 + i * 5.2, 11.25, -147.2, C.steel, Enum.Material.Metal, { shadow = false })
			for r = 0, 3 do
				box(off2, 2.6, 0.34, 0.36, 44 + i * 5.2, 10.1 - r * 0.95, -147.15,
					r == 0 and C.depotGreen or C.steelDark, Enum.Material.SmoothPlastic, { shadow = false })
			end
		end
	end
	-- Round 7 detail iter1 (spawn): contracts board read as a blank
	-- green slab in the spawn render - cream frame trim + category
	-- discs on its face, category welcome strips at the spawn pad.
	do
		local trim = model(g, "SpawnBoardTrim")
		for _, sy in ipairs({ -1, 1 }) do
			box(trim, 20.8, 0.55, 0.5, 42, 8.6 + sy * 2.75, 46.35, C.depotCream,
				Enum.Material.Wood, { shadow = false, name = "BoardTrimH" })
			box(trim, 17.8, 0.5, 0.5, 42, 4.4 + sy * 2.25, 46.35, C.depotCream,
				Enum.Material.Wood, { shadow = false, name = "BoardTrimH2" })
		end
		for i, cat in ipairs(CATEGORIES) do
			disc(trim, 1.45, 0.35, 36.2 + (i - 1) * 3.9, 6.35, 46.55, CAT_INFO[cat].color,
				Enum.Material.SmoothPlastic, { rx = math.rad(90), shadow = false,
					name = "SpawnCatDisc" })
			-- iter2: strips read as flat slabs; narrow + dark variant
			box(trim, 1.15, 0.16, 6.2, -4.05 + (i - 1) * 2.7, 0.45, 66,
				CAT_INFO[cat].dark, Enum.Material.SmoothPlastic,
				{ shadow = false, name = "SpawnMatStrip" })
		end
	end
	-- Round 7 detail iter1 (interior): sorting-hall wall fan, hanging
	-- scale over the conveyor end, strapped sorted bales.
	do
		local hallD = model(g, "HallDetailR7")
		disc(hallD, 6.4, 0.5, -190, 11.5, -58.9, C.steelDark, Enum.Material.Metal,
			{ rx = math.rad(90), name = "HallFanRing" })
		disc(hallD, 5.6, 0.55, -190, 11.5, -58.85, C.iron, Enum.Material.Metal,
			{ rx = math.rad(90), shadow = false, name = "HallFanWell" })
		disc(hallD, 1.3, 0.8, -190, 11.5, -58.6, C.steel, Enum.Material.Metal,
			{ rx = math.rad(90), shadow = false, name = "HallFanHub" })
		for i = 0, 2 do
			local blade = box(hallD, 1.1, 4.6, 0.22, -190, 11.5, -58.65, C.cream,
				Enum.Material.Metal, { shadow = false, name = "HallFanBlade" })
			blade.CFrame = blade.CFrame * CFrame.Angles(0, 0, i * math.pi * 2 / 3 + 0.4)
		end
		post(hallD, 6.5, 0.3, -164, 12.2, -50, C.steelDark, Enum.Material.Metal,
			{ shadow = false, name = "HallScaleChain" })
		box(hallD, 2.2, 1.5, 0.7, -164, 8.6, -50, C.amber, Enum.Material.Metal,
			{ name = "HallScaleDial" })
		disc(hallD, 1.5, 0.3, -164, 8.6, -49.6, C.white, Enum.Material.SmoothPlastic,
			{ rx = math.rad(90), shadow = false, name = "HallScaleFace" })
		disc(hallD, 4.6, 0.4, -164, 7.2, -50, C.steel, Enum.Material.Metal,
			{ shadow = false, name = "HallScalePan" })
		for bi = 0, 1 do
			local bx2, by2 = -196, 1.9 + bi * 3.1
			box(hallD, 5.2, 3.0, 4.2, bx2, by2, -40, bi == 0 and C.tealMuted or C.blueMuted,
				Enum.Material.Fabric, { collide = true, name = "SortedBale" })
			for _, so in ipairs({ -1.6, 0, 1.6 }) do
				box(hallD, 0.4, 3.15, 4.35, bx2 + so, by2, -40, C.iron,
					Enum.Material.Metal, { shadow = false, name = "BaleStrap" })
			end
			disc(hallD, 1.9, 0.3, bx2, by2, -37.8,
				bi == 0 and CAT_INFO.recycle.color or CAT_INFO.trash.color,
				Enum.Material.SmoothPlastic, { rx = math.rad(90), shadow = false,
					name = "BaleLabel" })
		end
	end
	buildTrophyHall(g) -- round 8 detail wave 1
	buildWorkLights(g)
	seasonalParent = g
	syncSeasonal() -- round 7: spring decor, flag OFF default
	syncSeason2() -- round 8: autumn decor, flag OFF default
	return g
end

---------------------------------------------------------------- SITE SHELL
local hideSpots = {}   -- filled by site builders: {x,z} under bush/bench
local avoidZones = {}  -- {x,z,r} keep scatter out (pond, stage, water...)
local function hide(x, z) table.insert(hideSpots, { x = x, z = z }) end
local function avoid(x, z, r) table.insert(avoidZones, { x = x, z = z, r = r }) end
local function sortingStation(parent, x, z, ry)
	local g = model(parent, "SortingStation")
	local c, s = math.cos(ry), math.sin(ry)
	local function L(lx, lz) return x + lx * c + lz * s, z - lx * s + lz * c end
	local px, pz = L(0, 0)
	box(g, 30, 0.4, 15, px, 0.2, pz, C.concrete, Enum.Material.Concrete, { ry = ry, collide = true, name = "StationPad" })
	for i = -3, 3 do local jx, jz = L(i * 4.4, 0) box(g, 0.24, 0.42, 14.6, jx, 0.21, jz, C.concreteDark, Enum.Material.Concrete, { ry = ry, shadow = false }) end
	local bins = {}
	for i, cat in ipairs(CATEGORIES) do
		local bx, bz = L(-11.4 + (i - 1) * 7.6, -2.2)
		local _, mouth = sortingBin(g, bx, bz, ry, cat, 0.4)
		table.insert(bins, { cat = cat, x = bx, z = bz, mouth = mouth })
		-- painted approach arrow + category disc on the pad, pointing at the bin
		for _, sgn in ipairs({ -1, 1 }) do
			local ax, az = L(-11.4 + (i - 1) * 7.6 + sgn * 0.95, 3.6)
			box(g, 0.8, 0.14, 2.9, ax, 0.48, az, CAT_INFO[cat].color, Enum.Material.SmoothPlastic,
				{ ry = ry + sgn * 0.72, shadow = false, name = "BinArrow_" .. cat })
		end
		local dx2, dz2 = L(-11.4 + (i - 1) * 7.6, 6.2)
		disc(g, 2.2, 0.44, dx2, 0.42, dz2, CAT_INFO[cat].color, Enum.Material.SmoothPlastic,
			{ shadow = false, name = "BinDisc_" .. cat })
	end
	for _, sx in ipairs({ -14, 14 }) do
		local qx, qz = L(sx, -5.5); post(g, 12.5, 0.75, qx, 6.6, qz, C.steelDark, Enum.Material.Metal, { collide = true })
		qx, qz = L(sx, 5.5); post(g, 12.5, 0.75, qx, 6.6, qz, C.steelDark, Enum.Material.Metal, { collide = true })
	end
	px, pz = L(0, 0)
	wedge(g, 32, 2.6, 15, px, 13.6, pz, C.depotGreen, Enum.Material.Metal, { ry = ry + math.pi })
	for i = 0, 6 do local qx, qz = L(-13.5 + i * 4.5, 0) box(g, 1.1, 0.45, 14.6, qx, 12.1, qz, C.steelDark, Enum.Material.Metal, { ry = ry, shadow = false }) end
	for i, cat in ipairs(CATEGORIES) do -- category fascia stripes + pennants under canopy edge
		local fx, fz = L(-11.4 + (i - 1) * 7.6, 7.35)
		box(g, 7.4, 1.15, 0.3, fx, 12.35, fz, CAT_INFO[cat].color, Enum.Material.Metal, { ry = ry, name = "Fascia_" .. cat })
		wedge(g, 1.5, 2.1, 0.14, fx, 10.6, fz, CAT_INFO[cat].color, Enum.Material.Fabric, { ry = ry, rz = math.pi, name = "Pennant_" .. cat })
		local lx2, lz2 = L(-11.4 + (i - 1) * 7.6, -2.2)
		box(g, 4.6, 0.22, 0.7, lx2, 11.85, lz2, Color3.fromRGB(255, 232, 180), Enum.Material.Neon, { ry = ry, shadow = false, name = "CanopyLight" })
	end
	for i = -7, 7 do local hx, hz = L(i * 2.05, 7.35) box(g, 1.05, 0.14, 0.5, hx, 0.47, hz, i % 2 == 0 and C.amber or C.iron, Enum.Material.SmoothPlastic, { ry = ry, shadow = false }) end
	-- TASK-C declutter: SORT IT RIGHT board removed (legend below +
	-- HOW TO PLAY own the words); modeled category mini-bins on the
	-- canopy beam read as the verb instead.
	for i, cat in ipairs(CATEGORIES) do
		local bx2, bz2 = L(-11.4 + (i - 1) * 7.6, 7.2)
		box(g, 3.4, 3.6, 2.6, bx2, 10.2, bz2, CAT_INFO[cat].color, Enum.Material.Metal,
			{ ry = ry, name = "MiniBin_" .. cat, shadow = false })
		box(g, 3.7, 0.45, 2.9, bx2, 12.2, bz2, C.iron, Enum.Material.Metal,
			{ ry = ry, name = "MiniBinLid_" .. cat, shadow = false })
		disc(g, 1.5, 0.22, bx2, 10.4, bz2, C.white, Enum.Material.SmoothPlastic,
			{ rx = math.rad(90), ry = ry, name = "MiniBinBadge_" .. cat, shadow = false })
	end
	px, pz = L(0, 7.45)
	sign(g, 27, 2.2, px, 7.3, pz, ry,
		"R-triangle RECYCLE   T-square TRASH   C-leaf COMPOST   !-diamond HAZARD",
		C.white, C.iron, { double = true, name = "CatLegend" })
	-- Round 6 detail wave C (station canopy/pad read flat from arrival):
	-- solar panel + gutter/downspouts, bin foot rails, pad reflectors,
	-- hose reel + station clock. Non-collidable, off the deposit lane.
	do
		local sx2, sz2 = L(-8, -1)
		local panel = box(g, 11, 0.35, 7.5, sx2, 15.6, sz2, Color3.fromRGB(38, 62, 96),
			Enum.Material.Glass, { ry = ry, refl = 0.5, name = "StationSolarPanel" })
		panel.CFrame = panel.CFrame * CFrame.Angles(math.rad(-16), 0, 0)
		for i = -2, 2 do
			local gx, gz = L(-8 + i * 2.2, -1)
			box(g, 0.22, 0.42, 7.5, gx, 15.72, gz, C.steel, Enum.Material.Metal, { ry = ry, shadow = false })
		end
		local gx2, gz2 = L(0, 7.6)
		box(g, 32, 0.55, 0.8, gx2, 11.9, gz2, C.steelDark, Enum.Material.Metal, { ry = ry, name = "StationGutter" })
		for _, sx3 in ipairs({ -15.2, 15.2 }) do
			local dx3, dz3 = L(sx3, 7.6)
			post(g, 11.6, 0.5, dx3, 6.1, dz3, C.steelDark, Enum.Material.Metal, { name = "StationDownspout" })
			disc(g, 1.7, 0.3, dx3, 0.55, dz3 + 0.8, Color3.fromRGB(96, 122, 140), Enum.Material.Glass,
				{ refl = 0.5, transp = 0.25, shadow = false })
		end
		for i, cat in ipairs(CATEGORIES) do
			local fx2, fz2 = L(-11.4 + (i - 1) * 7.6, 1.15)
			box(g, 5.6, 0.42, 0.55, fx2, 0.72, fz2, CAT_INFO[cat].dark, Enum.Material.Metal,
				{ ry = ry, shadow = false, name = "BinFootRail" })
		end
		for _, co in ipairs({ { -14.4, 6.9 }, { 14.4, 6.9 }, { -14.4, -6.9 }, { 14.4, -6.9 } }) do
			local rx2, rz2 = L(co[1], co[2])
			ball(g, 0.72, 0.72, 0.72, rx2, 0.85, rz2, C.amber, Enum.Material.Glass,
				{ shadow = false, name = "PadReflector" })
		end
		local hx, hz = L(16.8, -3)
		disc(g, 3.1, 0.9, hx, 3.4, hz, Color3.fromRGB(36, 60, 90), Enum.Material.Rubber,
			{ ry = ry + math.pi / 2, name = "StationHoseReel" })
		disc(g, 1.0, 1.15, hx, 3.4, hz, C.steel, Enum.Material.Metal, { ry = ry + math.pi / 2, shadow = false })
		post(g, 3.4, 0.55, hx, 1.7, hz, C.steelDark, Enum.Material.Metal, { collide = true })
		local cx3, cz3 = L(13.8, 5.4)
		disc(g, 2.7, 0.3, cx3, 10.6, cz3, C.white, Enum.Material.SmoothPlastic,
			{ ry = ry, rx = math.rad(90), name = "StationClock" })
		box(g, 0.18, 1.15, 0.2, cx3, 11.0, cz3, C.iron, Enum.Material.Metal, { ry = ry, shadow = false })
	end
	avoid(x, z, 17)
	return bins
end
local function siteSign(parent, x, z, ry, title, sub)
	local g = model(parent, "SiteSign")
	for _, sx in ipairs({ -7.5, 7.5 }) do
		local c, s = math.cos(ry), math.sin(ry)
		post(g, 9.5, 0.65, x + sx * c, 4.75, z - sx * s, C.woodDark, Enum.Material.Wood, { collide = true })
	end
	sign(g, 19, 6.4, x, 8.6, z, ry, title .. "\n" .. sub, C.depotGreen, C.depotCream, { double = true })

	-- WAVE 5: pennant string + category discs under the board so the
	-- arrival sign reads as a dressed gate, not a blank green slab.
	for i, cat in ipairs(CATEGORIES) do
		local c2, s2 = math.cos(ry), math.sin(ry)
		local lx = -6.8 + (i - 1) * 4.55
		disc(g, 1.9, 0.24, x + lx * c2, 4.35, z - lx * s2, CAT_INFO[cat].color,
			Enum.Material.SmoothPlastic, { ry = ry, rx = math.rad(90), shadow = false,
				name = "SignCatDisc_" .. cat })
		wedge(g, 1.6, 2.2, 0.14, x + (lx + 2.25) * c2, 10.9, z - (lx + 2.25) * s2,
			CAT_INFO[cat].color, Enum.Material.Fabric,
			{ ry = ry, rz = math.pi, shadow = false, name = "SignPennant_" .. cat })
	end
	for _, sx in ipairs({ -7.5, 7.5 }) do
		local c2, s2 = math.cos(ry), math.sin(ry)
		ball(g, 1.5, 1.15, 1.5, x + sx * c2, 0.75, z - sx * s2,
			Color3.fromRGB(250, 150, 170), Enum.Material.SmoothPlastic,
			{ shadow = false, name = "SignPostBloom" })
	end
	bush(g, x - 11, z + 1, 1.0, 0, true); bush(g, x + 11, z + 1, 1.0, 0, true)
	return g
end
local function hedgePerimeter(parent, w, d)
	local g = model(parent, "Hedge")
	local function run(x1, z1, x2, z2)
		local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
		local n = math.floor(len / 7.9)
		for i = 0, n do
			local t = n == 0 and 0 or i / n
			local x, z = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
			ball(g, rng:NextNumber(5.4, 7.2), rng:NextNumber(4.6, 6.2), rng:NextNumber(5.4, 7.2),
				x + rng:NextNumber(-0.8, 0.8), 2.7, z + rng:NextNumber(-0.8, 0.8),
				pick({ C.leaf1, C.leaf2, C.leaf3 }), Enum.Material.Grass)
			if i % 4 == 0 then ball(g, 4.4, 3.6, 4.4, x, 5.6, z, pick({ C.leaf2, C.leaf3 }), Enum.Material.Grass) end
		end
	end
	run(-w / 2, -d / 2, w / 2, -d / 2); run(-w / 2, d / 2, w / 2, d / 2)
	run(-w / 2, -d / 2, -w / 2, d / 2); run(w / 2, -d / 2, w / 2, d / 2)
	return g
end
local function pathStrip(parent, x1, z1, x2, z2, width, color, mat, y)
	local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
	local ry = math.atan2(x2 - x1, z2 - z1)
	box(parent, width, 0.24, len, (x1 + x2) / 2, (y or 0) + 0.12, (z1 + z2) / 2, color, mat,
		{ ry = ry, collide = true, shadow = false })
	return ry
end
local function curvedPath(parent, cx, cz, radius, a0, a1, width, color, mat)
	local steps = 14
	local prev = nil
	for i = 0, steps do
		local a = a0 + (a1 - a0) * i / steps
		local p = { cx + math.cos(a) * radius, cz + math.sin(a) * radius }
		if prev then pathStrip(parent, prev[1], prev[2], p[1], p[2], width, color, mat) end
		prev = p
	end
end

local SITE_BUILDERS = {}
SITE_BUILDERS.lot = function(g, W, D)
	groundSlab(g, W + 60, D + 60, 0, 0, C.grass, Enum.Material.Grass)
	box(g, W, 0.34, D, 0, 0.17, 0, C.asphalt, Enum.Material.Asphalt, { collide = true, name = "Lot" })
	for i = -4, 4 do box(g, 0.35, 0.38, D - 4, i * 17, 0.19, 0, C.asphaltLight, Enum.Material.Asphalt, { shadow = false }) end
	speckle(g, 0, 0, W - 8, D - 8, 55, { Color3.fromRGB(54, 55, 60), Color3.fromRGB(94, 95, 100) }, 0.36, 1, 3.6, Enum.Material.Asphalt)
	for _ = 1, 22 do -- cracks: thin angled dark strips, branching
		local x, z, a = rng:NextNumber(-W / 2 + 8, W / 2 - 8), rng:NextNumber(-D / 2 + 8, D / 2 - 8), rng:NextNumber(0, 3)
		for k = 1, 3 do
			box(g, 0.28, 0.4, rng:NextNumber(3, 6.5), x, 0.2, z, Color3.fromRGB(40, 40, 44), Enum.Material.Asphalt,
				{ ry = a + (k - 2) * 0.5, shadow = false })
			x += math.sin(a) * 3.4; z += math.cos(a) * 3.4
		end
	end
	for _ = 1, 10 do disc(g, rng:NextNumber(3, 7), 0.06, rng:NextNumber(-W / 2 + 10, W / 2 - 10), 0.38,
		rng:NextNumber(-D / 2 + 10, D / 2 - 10), Color3.fromRGB(96, 122, 140), Enum.Material.Glass, { refl = 0.55, transp = 0.25, shadow = false }) end
	-- worn parking stall lines, two rows + wheel stops
	for row, rz in ipairs({ -D / 2 + 17, D / 2 - 17 }) do
		for i = 0, 11 do
			local x = -W / 2 + 12 + i * 11.5
			for seg = 0, 3 do
				if rng:NextNumber() > 0.22 then
					box(g, 0.55, 0.4, 3.6, x, 0.2, rz + (row == 1 and 1 or -1) * (seg * 4 - 6),
						Color3.fromRGB(216, 212, 198), Enum.Material.Concrete, { shadow = false })
				end
			end
			box(g, 5.6, 0.85, 0.9, x + 5.7, 0.55, rz + (row == 1 and -7.4 or 7.4), C.concrete, Enum.Material.Concrete, { collide = true })
		end
	end
	box(g, W - 16, 0.42, 1.1, 0, 0.21, 0, Color3.fromRGB(206, 182, 110), Enum.Material.Concrete, { shadow = false })
	-- retail facade along north edge
	local fac = model(g, "Storefront")
	box(fac, W - 24, 21, 8, 0, 10.5, -D / 2 - 6, C.cream, Enum.Material.Concrete, { collide = true })
	for i = 0, 8 do box(fac, W - 23, 0.5, 8.4, 0, 2.6 + i * 2.3, -D / 2 - 6, jitterColor(C.cream, 0.16), Enum.Material.Concrete, { shadow = false }) end
	box(fac, W - 18, 2.0, 10, 0, 22, -D / 2 - 6, C.depotGreen, Enum.Material.Metal)
	sign(fac, 52, 6.5, -18, 17.6, -D / 2 - 1.6, 0, "FRESH MART", C.depotGreen, C.white)
	sign(fac, 34, 5.5, 38, 17.6, -D / 2 - 1.6, 0, "AUTO PARTS", C.blueMuted, C.white)
	for i = 0, 6 do
		windowUnit(fac, -W / 2 + 22 + i * 19, 7.2, -D / 2 - 1.9, 0, 13, 10, i % 3 == 0)
		wedge(fac, 15, 1.1, 6.5, -W / 2 + 22 + i * 19, 13.4, -D / 2 + 0.6, i % 2 == 0 and C.depotGreen or C.cream, Enum.Material.Fabric, { ry = math.pi })
		-- awning stripes + window sale posters
		for st = -3, 3 do
			if st % 2 == 0 then
				wedge(fac, 2.1, 1.16, 6.6, -W / 2 + 22 + i * 19 + st * 2.1, 13.42, -D / 2 + 0.6,
					C.white, Enum.Material.Fabric, { ry = math.pi, shadow = false })
			end
		end
		box(fac, 3.4, 4.6, 0.18, -W / 2 + 18 + i * 19, 6.8, -D / 2 - 1.55,
			pick({ C.amber, C.redMuted, C.tealMuted, C.blueMuted }), Enum.Material.SmoothPlastic,
			{ noJitter = true, shadow = false, name = "WindowPoster" })
		box(fac, 2.6, 0.7, 0.2, -W / 2 + 18 + i * 19, 8.2, -D / 2 - 1.5, C.white,
			Enum.Material.SmoothPlastic, { noJitter = true, shadow = false })
	end
	-- entrance: recessed glass doors, canopy, bollards, welcome mat
	box(fac, 16, 11, 0.8, -18, 5.9, -D / 2 - 1.7, C.iron, Enum.Material.Metal, { collide = true })
	for _, sx in ipairs({ -3.9, 3.9 }) do
		box(fac, 7.2, 10, 0.35, -18 + sx, 5.4, -D / 2 - 1.2, C.glass, Enum.Material.Glass, { transp = 0.28, refl = 0.4 })
		cyl(fac, 3.4, 0.22, -18 + sx * 0.28, 5.2, -D / 2 - 0.85, C.steel, Enum.Material.Metal, {})
	end
	wedge(fac, 22, 1.4, 9, -18, 12.6, -D / 2 + 2.2, C.depotGreen, Enum.Material.Metal, { ry = math.pi })
	sign(fac, 15, 2.8, -18, 14.6, -D / 2 - 0.8, 0, "ENTRANCE", C.amber, C.iron)
	box(fac, 14, 0.3, 5, -18, 0.5, -D / 2 + 2.5, C.redMuted, Enum.Material.Fabric, { collide = true, shadow = false })
	for _, bx in ipairs({ -27, -22.5, -13.5, -9 }) do
		post(fac, 3.2, 0.85, bx, 1.9, -D / 2 + 5.5, C.steelDark, Enum.Material.Metal, { collide = true })
		ball(fac, 0.95, 0.95, 0.95, bx, 3.7, -D / 2 + 5.5, C.amber, Enum.Material.Glass, { shadow = false })
	end
	box(fac, 15, 10, 0.4, -18, 5.6, -D / 2 - 2.6, Color3.fromRGB(248, 232, 196), Enum.Material.Neon, { transp = 0.35, shadow = false, name = "MartInteriorGlow" })
	for i = 0, 4 do box(fac, 2.2, 5.5, 0.5, -24 + i * 3.1, 3.4, -D / 2 - 2.2, pick({ C.amber, C.tealMuted, C.redMuted }), Enum.Material.SmoothPlastic, { shadow = false }) end
	for _, px in ipairs({ -38, -34.5, 2, 5.5 }) do crate(fac, px, 0.36, -D / 2 + 4.5, 3.1, rng:NextNumber(-0.2, 0.2))
		ball(fac, 2.5, 1.1, 2.5, px, 3.9, -D / 2 + 4.5, pick({ Color3.fromRGB(214, 140, 62), Color3.fromRGB(110, 160, 80), Color3.fromRGB(196, 84, 72) }), Enum.Material.SmoothPlastic) end
	-- parked cars, cart corral with wire carts, dumpster enclosure, planters
	car(g, -52, -D / 2 + 17, 0.03, C.blueMuted, 0.34); car(g, -18, -D / 2 + 17, -0.02, C.redMuted, 0.34)
	car(g, 30, D / 2 - 17, math.pi + 0.04, Color3.fromRGB(196, 198, 200), 0.34); car(g, 58, D / 2 - 17, math.pi - 0.03, C.tealMuted, 0.34)
	local corral = model(g, "CartCorral")
	for _, sx in ipairs({ -7, 7 }) do
		beam(corral, V(52 + sx, 0.4, -6), V(52 + sx, 3.6, -6), 0.22, C.steel, Enum.Material.Metal)
		beam(corral, V(52 + sx, 0.4, 8), V(52 + sx, 3.6, 8), 0.22, C.steel, Enum.Material.Metal)
		beam(corral, V(52 + sx, 3.6, -6), V(52 + sx, 3.6, 8), 0.2, C.steel, Enum.Material.Metal)
	end
	sign(corral, 11, 2.6, 52, 5.1, 8.4, 0, "CARTS", C.blueMuted, C.white, { double = true })
	for ci = 0, 3 do
		local cx, cz = 49.5 + (ci % 2) * 5, -3.5 + math.floor(ci / 2) * 7
		local cart = model(corral, "Cart")
		for lvl = 0, 2 do
			box(cart, 3.4 - lvl * 0.35, 0.14, 4.6 - lvl * 0.4, cx, 1.7 + lvl * 0.85, cz, C.steel, Enum.Material.Metal, { shadow = false })
		end
		for i = 0, 5 do beam(cart, V(cx - 1.6 + i * 0.64, 1.7, cz + 2.2), V(cx - 1.35 + i * 0.54, 3.5, cz + 1.85), 0.07, C.steel, Enum.Material.Metal, { shadow = false }) end
		beam(cart, V(cx - 1.7, 3.9, cz - 2.5), V(cx + 1.7, 3.9, cz - 2.5), 0.16, C.redMuted, Enum.Material.SmoothPlastic)
		for _, sx in ipairs({ -1.3, 1.3 }) do for _, sz in ipairs({ -1.8, 1.8 }) do
			ball(cart, 0.55, 0.55, 0.55, cx + sx, 0.62, cz + sz, C.iron, Enum.Material.Rubber)
		end end
	end
	avoid(52, 1, 12)
	fenceRun(g, -W / 2 + 4, D / 2 - 4, -W / 2 + 34, D / 2 - 4, 6, "wood")
	fenceRun(g, -W / 2 + 4, D / 2 - 22, -W / 2 + 4, D / 2 - 4, 6, "wood")
	dumpster(g, -W / 2 + 17, D / 2 - 12, 0, C.depotGreen, 0.34)
	avoid(-W / 2 + 17, D / 2 - 12, 10)
	for _, px in ipairs({ -58, -34, 8, 66 }) do
		disc(g, 8.5, 1.4, px, 0.9, -D / 2 + 6, C.brick, Enum.Material.Brick, { collide = true })
		bush(g, px, -D / 2 + 6, 1.25, 1.5, true); hide(px, -D / 2 + 9.5)
		tree(g, px + 11, -D / 2 + 5, 0.9)
	end
	for _, lx in ipairs({ -44, 0, 44 }) do lampPost(g, lx, -14, 0.34, { 0, 4 }) lampPost(g, lx, 16, 0.34, { 0, -4 }) end
	bench(g, -8, -D / 2 + 8, 0, 0.34); hide(-8, -D / 2 + 11)
	bench(g, 22, D / 2 - 8, math.pi, 0.34); hide(22, D / 2 - 11)
	hedgePerimeter(g, W + 26, D + 26)
end
SITE_BUILDERS.playground = function(g, W, D)
	groundSlab(g, W + 60, D + 60, 0, 0, C.grass, Enum.Material.Grass)
	for i = -6, 6 do if i % 2 == 0 then box(g, 13, 0.09, D + 56, i * 13, 0.045, 0, C.grassDark, Enum.Material.Grass, { shadow = false }) end end
	-- rubber mulch play surface: speckled tiles in muted colors
	box(g, W - 34, 0.34, D - 30, -8, 0.17, 0, Color3.fromRGB(146, 104, 84), Enum.Material.Rubber, { collide = true, name = "PlaySurface" })
	local tileCols = { Color3.fromRGB(152, 110, 88), Color3.fromRGB(144, 104, 84), Color3.fromRGB(138, 112, 92), Color3.fromRGB(146, 118, 96) }
	for ix = 0, 9 do for iz = 0, 6 do
		box(g, 10.6, 0.4, 10.6, -8 - (W - 34) / 2 + 5.5 + ix * 11, 0.2, -(D - 30) / 2 + 5.5 + iz * 11,
			pick(tileCols), Enum.Material.Rubber, { shadow = false })
	end end
	speckle(g, -8, 0, W - 40, D - 36, 70, tileCols, 0.42, 0.5, 1.3, Enum.Material.Rubber)
	pathStrip(g, W / 2 - 4, 26, 30, 26, 7, C.concrete, Enum.Material.Concrete)
	pathStrip(g, 30, 26, 30, -20, 7, C.concrete, Enum.Material.Concrete)
	-- slide tower: platform, roof, ladder, wavy slide (segmented wedges), rails
	local tw = model(g, "SlideTower")
	for _, sx in ipairs({ -5, 5 }) do for _, sz in ipairs({ -5, 5 }) do
		post(tw, 11, 0.85, -34 + sx, 5.9, -16 + sz, C.blueMuted, Enum.Material.Metal, { collide = true })
	end end
	box(tw, 12.5, 0.7, 12.5, -34, 11.2, -16, C.amber, Enum.Material.Metal, { collide = true })
	for i = 0, 5 do box(tw, 12.6, 0.76, 0.5, -34, 11.2, -21.5 + i * 2.2, jitterColor(C.amber, 0.2), Enum.Material.Metal, { shadow = false }) end
	wedge(tw, 15, 4.5, 8, -34, 16.4, -19.8, C.redMuted, Enum.Material.Metal, { ry = math.pi })
	wedge(tw, 15, 4.5, 8, -34, 16.4, -12.2, jitterColor(C.redMuted, 0.15), Enum.Material.Metal, {})
	for _, sx in ipairs({ -5.6, 5.6 }) do post(tw, 5.5, 0.6, -34 + sx, 14.2, -16, C.steelDark, Enum.Material.Metal) end
	for _, side in ipairs({ -6, 6 }) do -- guard rails
		beam(tw, V(-34 + side, 14.2, -22), V(-34 + side, 14.2, -10), 0.18, C.steel, Enum.Material.Metal)
		beam(tw, V(-34 + side, 12.8, -22), V(-34 + side, 12.8, -10), 0.14, C.steel, Enum.Material.Metal)
		for i = 0, 5 do beam(tw, V(-34 + side, 11.5, -21.5 + i * 2.2), V(-34 + side, 14.2, -21.5 + i * 2.2), 0.11, C.steel, Enum.Material.Metal, { shadow = false }) end
	end
	for i = 0, 6 do -- slide chute segments curving down + side lips
		local t = i / 6
		local sx, sy = -27.5 + t * 17, 10.6 - t * t * 9.4
		local pitch = math.atan2(2 * t * 9.4 / 17, 1)
		local seg = box(tw, 3.4, 0.42, 4.4, sx, sy, -16, C.amber, Enum.Material.SmoothPlastic, { refl = 0.15 })
		seg.CFrame = CFrame.new(sx + OFF.x, sy, -16 + OFF.z) * CFrame.Angles(0, 0, -pitch)
		for _, lz in ipairs({ -2.05, 2.05 }) do
			local lip = box(tw, 3.4, 1.0, 0.4, sx, sy + 0.45, -16 + lz, jitterColor(C.amber, 0.2), Enum.Material.SmoothPlastic)
			lip.CFrame = CFrame.new(sx + OFF.x, sy + 0.45, -16 + lz + OFF.z) * CFrame.Angles(0, 0, -pitch)
		end
	end
	for i = 0, 6 do -- ladder rungs up the back
		cyl(tw, 4.6, 0.24, -41.5, 1.6 + i * 1.55, -16, C.steel, Enum.Material.Metal, { ry = math.pi / 2, rz = 0 })
	end
	avoid(-34, -16, 13); avoid(-18, -16, 10)
	-- swing set: A-frames, top bar, chains, belt seats, toddler bucket
	local sw = model(g, "Swings")
	for _, sx in ipairs({ -17, 17 }) do
		beam(sw, V(14 + sx, 0.3, -34), V(14 + sx, 11.5, -27), 0.5, C.tealMuted, Enum.Material.Metal)
		beam(sw, V(14 + sx, 0.3, -20), V(14 + sx, 11.5, -27), 0.5, C.tealMuted, Enum.Material.Metal)
		beam(sw, V(14 + sx, 4.2, -32.4), V(14 + sx, 4.2, -21.6), 0.28, C.tealMuted, Enum.Material.Metal)
	end
	cyl(sw, 36, 0.55, 14, 11.6, -27, C.tealMuted, Enum.Material.Metal, { rz = 0 })
	for i, sx in ipairs({ -11, -3.5, 4, 11.5 }) do
		local sway = (i % 2 == 0) and 0.7 or -0.4
		for _, cx in ipairs({ -1.5, 1.5 }) do
			beam(sw, V(14 + sx + cx, 11.5, -27), V(14 + sx + cx, 3.1, -27 + sway), 0.09, C.steelDark, Enum.Material.Metal, { shadow = false })
		end
		if i == 4 then
			box(sw, 3.6, 2.4, 3.2, 14 + sx, 2.6, -27 + sway, C.redMuted, Enum.Material.SmoothPlastic, { collide = true })
			box(sw, 3.7, 0.8, 0.5, 14 + sx, 3.6, -25.6 + sway, jitterColor(C.redMuted, 0.2), Enum.Material.SmoothPlastic)
		else
			local seat = box(sw, 3.8, 0.35, 1.7, 14 + sx, 2.95, -27 + sway, C.iron, Enum.Material.Rubber, { collide = true })
			seat.CFrame = seat.CFrame * CFrame.Angles(sway * 0.12, 0, 0)
		end
	end
	avoid(14, -27, 13)
	-- merry-go-round + climber dome (bar arcs) + spring riders + sandbox
	local mg = model(g, "MerryGoRound")
	disc(mg, 15, 0.65, -30, 1.15, 22, C.redMuted, Enum.Material.Metal, { collide = true })
	disc(mg, 13.4, 0.72, -30, 1.2, 22, jitterColor(C.redMuted, 0.18), Enum.Material.Metal)
	post(mg, 4.6, 0.7, -30, 3.2, 22, C.steel, Enum.Material.Metal)
	ball(mg, 1.1, 1.0, 1.1, -30, 5.7, 22, C.amber, Enum.Material.Metal)
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		beam(mg, V(-30, 4.6, 22), V(-30 + math.cos(a) * 6.4, 4.6, 22 + math.sin(a) * 6.4), 0.17, C.steel, Enum.Material.Metal)
		beam(mg, V(-30 + math.cos(a) * 6.4, 4.6, 22 + math.sin(a) * 6.4), V(-30 + math.cos(a) * 6.4, 1.6, 22 + math.sin(a) * 6.4), 0.17, C.steel, Enum.Material.Metal)
	end
	avoid(-30, 22, 10)
	local dome = model(g, "ClimberDome")
	for ring = 0, 3 do
		local rr = 9.5 - ring * 2.5; local yy = 1 + ring * 2.7
		local prev = nil
		for i = 0, 10 do
			local a = i / 10 * math.pi * 2
			local p = V(26 + math.cos(a) * rr, yy, 14 + math.sin(a) * rr)
			if prev then beam(dome, prev, p, 0.2, C.blueMuted, Enum.Material.Metal) end
			prev = p
		end
	end
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		beam(dome, V(26 + math.cos(a) * 9.5, 0.4, 14 + math.sin(a) * 9.5), V(26, 10.6, 14), 0.2, C.blueMuted, Enum.Material.Metal)
	end
	avoid(26, 14, 12)
	for i, rp in ipairs({ { -2, 30 }, { 8, 34 } }) do
		local sr = model(g, "SpringRider")
		disc(sr, 2.6, 0.4, rp[1], 0.55, rp[2], C.steelDark, Enum.Material.Metal, { collide = true })
		for k = 0, 4 do disc(sr, 1.5 - k * 0.12, 0.3, rp[1] + (k % 2) * 0.3 - 0.15, 1.1 + k * 0.42, rp[2], C.steel, Enum.Material.Metal) end
		ball(sr, 3.6, 1.9, 1.7, rp[1], 3.9, rp[2], i == 1 and C.amber or C.tealMuted, Enum.Material.SmoothPlastic)
		ball(sr, 1.5, 1.6, 1.3, rp[1] + 2.1, 4.9, rp[2], i == 1 and C.amber or C.tealMuted, Enum.Material.SmoothPlastic)
		cyl(sr, 2.2, 0.22, rp[1] + 1.2, 4.7, rp[2], C.steelDark, Enum.Material.Metal, { ry = math.pi / 2, rz = 0 })
	end
	local sb = model(g, "Sandbox")
	for _, e in ipairs({ { 0, -8.5, 18, 1.1 }, { 0, 8.5, 18, 1.1 }, { -8.5, 0, 1.1, 18 }, { 8.5, 0, 1.1, 18 } }) do
		box(sb, e[3], 1.5, e[4], -52 + e[1], 0.95, 26 + e[2], C.wood, Enum.Material.WoodPlanks, { collide = true })
	end
	box(sb, 16.4, 0.7, 16.4, -52, 0.75, 26, C.sand, Enum.Material.Sand, { collide = true })
	for _ = 1, 7 do ball(sb, rng:NextNumber(2.4, 4.4), rng:NextNumber(0.9, 1.6), rng:NextNumber(2.4, 4.2),
		-52 + rng:NextNumber(-6, 6), 1.25, 26 + rng:NextNumber(-6, 6), jitterColor(C.sand, 0.14), Enum.Material.Sand) end
	ball(sb, 1.1, 0.9, 1.1, -48, 1.7, 22, C.redMuted, Enum.Material.SmoothPlastic) -- forgotten ball
	avoid(-52, 26, 12)
	for _, bp in ipairs({ { -58, -34, 0.6 }, { 44, -38, -0.4 }, { -6, 44, math.pi }, { 52, 40, math.pi + 0.3 } }) do
		bench(g, bp[1], bp[2], bp[3], 0.34); hide(bp[1], bp[2] + 2.6)
	end
	for _, tp in ipairs({ { -64, -6 }, { 58, -8 }, { -64, 48 }, { 62, 52 }, { 6, -48 } }) do
		tree(g, tp[1], tp[2], rng:NextNumber(0.95, 1.2)); bush(g, tp[1] + 6, tp[2] + 3, 1.1, 0, true); hide(tp[1] + 6, tp[2] + 5.5)
	end
	lampPost(g, -44, 44, 0.34); lampPost(g, 44, -44, 0.34)
	fenceRun(g, -W / 2, -D / 2, W / 2, -D / 2, 4.2, "chain")
	fenceRun(g, -W / 2, D / 2, W / 2, D / 2, 4.2, "chain")
	fenceRun(g, -W / 2, -D / 2, -W / 2, D / 2, 4.2, "chain")
	fenceRun(g, W / 2, -D / 2, W / 2, 18, 4.2, "chain")
	fenceRun(g, W / 2, 34, W / 2, D / 2, 4.2, "chain")
	grassTufts(g, 0, 0, W - 10, D - 10, 26, 0.1)
end
SITE_BUILDERS.park = function(g, W, D)
	groundSlab(g, W + 70, D + 70, 0, 0, C.grass, Enum.Material.Grass)
	for i = -9, 9 do if i % 2 == 0 then box(g, 15, 0.09, D + 66, i * 15, 0.045, 0, Color3.fromRGB(87, 127, 71), Enum.Material.Grass, { shadow = false }) end end
	speckle(g, 0, 0, W, D, 110, { C.grassDark, C.leaf2, Color3.fromRGB(128, 152, 94) }, 0.07, 0.7, 2.2, Enum.Material.Grass)
	curvedPath(g, 0, 0, 74, 0, math.pi * 2, 8.5, Color3.fromRGB(196, 182, 152), Enum.Material.Ground)
	pathStrip(g, -W / 2 + 6, 0, W / 2 - 6, 0, 8.5, Color3.fromRGB(196, 182, 152), Enum.Material.Ground)
	pathStrip(g, 0, -D / 2 + 6, 0, D / 2 - 6, 8.5, Color3.fromRGB(196, 182, 152), Enum.Material.Ground)
	speckle(g, 0, 0, W - 20, D - 20, 45, { Color3.fromRGB(182, 168, 138), Color3.fromRGB(208, 194, 164) }, 0.26, 0.5, 1.4, Enum.Material.Ground)
	-- pond with rocks, reeds, lily pads, little dock
	local pond = model(g, "Pond")
	disc(pond, 62, 0.5, -72, 0.1, -52, Color3.fromRGB(150, 138, 112), Enum.Material.Ground, { collide = true })
	disc(pond, 56, 0.42, -72, 0.32, -52, C.water, Enum.Material.Glass, { transp = 0.32, refl = 0.5 })
	for i = 0, 17 do
		local a = i / 18 * math.pi * 2 + rng:NextNumber(-0.12, 0.12)
		local rr = rng:NextNumber(28.5, 31.5)
		ball(pond, rng:NextNumber(2.6, 4.6), rng:NextNumber(1.6, 2.8), rng:NextNumber(2.4, 4.2),
			-72 + math.cos(a) * rr, 0.8, -52 + math.sin(a) * rr, pick({ C.concreteDark, Color3.fromRGB(126, 124, 118) }), Enum.Material.Slate)
	end
	for _ = 1, 26 do
		local a = rng:NextNumber(0, math.pi * 2); local rr = rng:NextNumber(24, 28)
		local x, z = -72 + math.cos(a) * rr, -52 + math.sin(a) * rr
		for k = 1, 3 do wedge(pond, 0.18, rng:NextNumber(2.4, 3.8), 0.55, x + (k - 2) * 0.3, 1.7, z,
			pick({ C.leaf1, C.leaf2 }), Enum.Material.Grass, { ry = rng:NextNumber(0, 3), rz = rng:NextNumber(-0.2, 0.2), shadow = false }) end
	end
	for _ = 1, 9 do disc(pond, rng:NextNumber(1.8, 3), 0.14, -72 + rng:NextNumber(-20, 20), 0.58, -52 + rng:NextNumber(-20, 20),
		C.leaf1, Enum.Material.Grass, { shadow = false }) end
	for i = 0, 5 do box(pond, 7.5, 0.4, 2.1, -44 - i * 0.2, 1.15, -34 + i * 2.25, C.wood, Enum.Material.WoodPlanks, { ry = 0.5, collide = i == 2 }) end
	for _, dp in ipairs({ { -47, -32 }, { -41, -24 } }) do post(pond, 2.2, 0.55, dp[1], 0.6, dp[2], C.woodDark, Enum.Material.Wood) end
	avoid(-72, -52, 34)
	-- gazebo: octagon deck, posts, railing, shingled cone roof, finial
	local gz = model(g, "Gazebo")
	disc(gz, 30, 1.1, 66, 0.55, -58, C.wood, Enum.Material.WoodPlanks, { collide = true })
	disc(gz, 26, 1.25, 66, 0.62, -58, jitterColor(C.wood, 0.14), Enum.Material.WoodPlanks)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2 + 0.39
		local x, z = 66 + math.cos(a) * 12.6, -58 + math.sin(a) * 12.6
		post(gz, 10.5, 0.85, x, 6.3, z, C.white, Enum.Material.Wood, { collide = true })
		local a2 = (i + 1) / 8 * math.pi * 2 + 0.39
		local x2, z2 = 66 + math.cos(a2) * 12.6, -58 + math.sin(a2) * 12.6
		if i ~= 2 then
			beam(gz, V(x, 4.6, z), V(x2, 4.6, z2), 0.34, C.white, Enum.Material.Wood)
			beam(gz, V(x, 2.4, z), V(x2, 2.4, z2), 0.26, C.white, Enum.Material.Wood)
			for k = 1, 4 do
				local t = k / 5
				beam(gz, V(x + (x2 - x) * t, 1.2, z + (z2 - z) * t), V(x + (x2 - x) * t, 4.6, z + (z2 - z) * t), 0.16, C.white, Enum.Material.Wood, { shadow = false })
			end
		end
	end
	for i = 0, 3 do
		local rr = 17.5 - i * 3.6
		disc(gz, rr * 2, 1.7, 66, 12.4 + i * 1.85, -58, i % 2 == 0 and Color3.fromRGB(112, 96, 84) or Color3.fromRGB(100, 86, 76), Enum.Material.Slate)
	end
	post(gz, 3.4, 0.4, 66, 20.6, -58, C.steelDark, Enum.Material.Metal)
	ball(gz, 1.15, 1.15, 1.15, 66, 22.6, -58, C.amber, Enum.Material.Metal)
	bench(gz, 66, -64, 0, 1.1); picnicTable(gz, 66, -52, 0.4, 1.1)
	avoid(66, -58, 19)
	-- fountain plaza centre
	local ft = model(g, "Fountain")
	disc(ft, 30, 0.5, 0, 0.25, 0, C.concrete, Enum.Material.Concrete, { collide = true })
	disc(ft, 21, 1.9, 0, 1.15, 0, C.concrete, Enum.Material.Concrete, { collide = true })
	disc(ft, 18.6, 0.5, 0, 1.95, 0, C.water, Enum.Material.Glass, { transp = 0.3, refl = 0.5 })
	post(ft, 5.5, 1.7, 0, 4.2, 0, C.concreteDark, Enum.Material.Concrete)
	disc(ft, 8.5, 0.8, 0, 7.2, 0, C.concrete, Enum.Material.Concrete)
	disc(ft, 7.2, 0.4, 0, 7.7, 0, C.water, Enum.Material.Glass, { transp = 0.3, refl = 0.5 })
	ball(ft, 1.5, 1.9, 1.5, 0, 8.9, 0, C.concreteDark, Enum.Material.Concrete)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		beam(ft, V(0, 9.4, 0), V(math.cos(a) * 4.6, 7.9, math.sin(a) * 4.6), 0.2, Color3.fromRGB(190, 220, 232), Enum.Material.Glass, { shadow = false })
		beam(ft, V(math.cos(a) * 3.4, 7.5, math.sin(a) * 3.4), V(math.cos(a) * 8.2, 2.3, math.sin(a) * 8.2), 0.17, Color3.fromRGB(190, 220, 232), Enum.Material.Glass, { shadow = false })
	end
	avoid(0, 0, 17)
	-- flower beds, picnic grove, benches along paths, trees, lamps
	for _, fb in ipairs({ { -38, 44 }, { 42, 40 }, { -44, -8 }, { 48, -6 }, { 8, 78 } }) do
		disc(g, 15, 0.85, fb[1], 0.42, fb[2], C.mulch, Enum.Material.Ground, { collide = true })
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2
			ball(g, 1.5, 1.1, 1.5, fb[1] + math.cos(a) * 6.9, 0.95, fb[2] + math.sin(a) * 6.9, C.concreteDark, Enum.Material.Slate)
		end
		for _ = 1, 16 do
			local a, rr = rng:NextNumber(0, 6.28), rng:NextNumber(1, 5.8)
			local x, z = fb[1] + math.cos(a) * rr, fb[2] + math.sin(a) * rr
			post(g, 1.15, 0.14, x, 1.35, z, C.leaf1, Enum.Material.Grass, { shadow = false })
			ball(g, 0.62, 0.55, 0.62, x, 2.05, z, pick({ Color3.fromRGB(196, 130, 148), Color3.fromRGB(216, 190, 120), Color3.fromRGB(172, 150, 196), C.white }),
				Enum.Material.SmoothPlastic, { shadow = false })
		end
		bush(g, fb[1], fb[2], 1.15, 0.7, true); hide(fb[1] + 3.4, fb[2] + 3.4)
	end
	for _, pt in ipairs({ { -86, 52, 0.4 }, { -64, 68, -0.3 }, { 84, 58, 0.9 }, { 96, 30, 0.1 }, { -96, -6, 1.2 } }) do
		picnicTable(g, pt[1], pt[2], pt[3], 0.1); hide(pt[1] + 4.5, pt[2] + 3)
	end
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2 + 0.39
		local x, z = math.cos(a) * 66, math.sin(a) * 66
		bench(g, x, z, -a + math.pi / 2, 0.24); hide(x + math.cos(a) * 3, z + math.sin(a) * 3)
		lampPost(g, math.cos(a) * 82, math.sin(a) * 82, 0.1)
	end
	for _, tp in ipairs({ { -118, 84 }, { -92, 22 }, { -110, -88 }, { -30, -92 }, { 26, -96 }, { 112, -88 }, { 118, 8 }, { 104, 88 }, { 30, 96 }, { -34, 98 } }) do
		tree(g, tp[1], tp[2], rng:NextNumber(1.0, 1.35))
		bush(g, tp[1] + 7, tp[2] + 4, 1.2, 0, true); hide(tp[1] + 7, tp[2] + 6.6)
	end
	for _, tp in ipairs({ { -126, -30 }, { 126, -34 }, { -126, 44 }, { 126, 48 } }) do pine(g, tp[1], tp[2], 1.25) end
	for _, sx in ipairs({ -11, 11 }) do
		post(g, 15, 0.95, sx, 7.5, 96, C.woodDark, Enum.Material.Wood, { collide = true })
		ball(g, 1.5, 1.3, 1.5, sx, 15.6, 96, C.woodDark, Enum.Material.Wood)
		bush(g, sx + (sx < 0 and -5 or 5), 99, 1.25, 0, true); hide(sx + (sx < 0 and -5 or 5), 101.6)
	end
	beam(g, V(-11, 14.6, 96), V(11, 14.6, 96), 0.75, C.woodDark, Enum.Material.Wood)
	sign(g, 20, 4.6, 0, 12.2, 96, math.pi, "RIVERSIDE PARK", C.depotGreen, C.white, { double = true })
	for _, fb in ipairs({ { -26, 88 }, { 26, 88 }, { -52, 76 }, { 58, 74 } }) do
		disc(g, 12, 0.8, fb[1], 0.4, fb[2], C.mulch, Enum.Material.Ground, { collide = true })
		for _ = 1, 12 do
			local a, rr = rng:NextNumber(0, 6.28), rng:NextNumber(1, 4.6)
			local x, z = fb[1] + math.cos(a) * rr, fb[2] + math.sin(a) * rr
			post(g, 1.1, 0.14, x, 1.3, z, C.leaf1, Enum.Material.Grass, { shadow = false })
			ball(g, 0.6, 0.52, 0.6, x, 1.95, z, pick({ Color3.fromRGB(196, 130, 148), Color3.fromRGB(216, 190, 120), C.white }),
				Enum.Material.SmoothPlastic, { shadow = false })
		end
		bush(g, fb[1], fb[2], 1.05, 0.65, true); hide(fb[1] + 3.2, fb[2] + 3.2)
	end
	grassTufts(g, 0, 0, W - 16, D - 16, 44, 0.1)
	hedgePerimeter(g, W + 30, D + 30)
end

SITE_BUILDERS.street = function(g, W, D)
	groundSlab(g, W + 70, D + 70, 0, 0, C.concreteDark, Enum.Material.Concrete)
	-- main road east-west + cross street, sidewalks with joints/curbs
	box(g, W, 0.34, 44, 0, 0.17, 0, C.asphalt, Enum.Material.Asphalt, { collide = true, name = "Road" })
	box(g, 40, 0.36, D, 58, 0.18, 0, C.asphalt, Enum.Material.Asphalt, { collide = true })
	for i = -8, 8 do if i ~= 3 and i ~= 4 then box(g, 7, 0.42, 0.95, i * 15, 0.21, 0, Color3.fromRGB(214, 200, 150), Enum.Material.Concrete, { shadow = false }) end end
	for i = -6, 6 do if math.abs(i) > 1 then box(g, 0.95, 0.44, 7, 58, 0.22, i * 15, Color3.fromRGB(214, 200, 150), Enum.Material.Concrete, { shadow = false }) end end
	for _, cz in ipairs({ -24.5, 24.5 }) do
		box(g, W, 0.85, 15, 0, 0.42, cz + (cz < 0 and -7.5 or 7.5), C.concrete, Enum.Material.Concrete, { collide = true, name = "Sidewalk" })
		box(g, W, 0.95, 1.1, 0, 0.47, cz, C.concreteDark, Enum.Material.Concrete, { collide = true })
		for i = -12, 12 do box(g, 0.4, 0.9, 14.6, i * 11, 0.45, cz + (cz < 0 and -7.5 or 7.5), C.concreteDark, Enum.Material.Concrete, { shadow = false }) end
	end
	-- crosswalks (worn stripes), manholes, drains, cracks, puddles
	for _, cx in ipairs({ 30, 86 }) do for i = 0, 6 do
		box(g, 4.6, 0.42, 3.4, cx, 0.21, -18 + i * 6, Color3.fromRGB(222, 220, 210), Enum.Material.Concrete, { shadow = false })
	end end
	for _, mp in ipairs({ { -70, 8 }, { -12, -10 }, { 58, 52 }, { 104, 6 }, { -104, -6 } }) do
		disc(g, 3.6, 0.44, mp[1], 0.22, mp[2], C.iron, Enum.Material.Metal, { shadow = false })
		disc(g, 2.7, 0.48, mp[1], 0.24, mp[2], C.steelDark, Enum.Material.Metal, { shadow = false })
	end
	for _, dp in ipairs({ { -84, -21 }, { 6, 21 }, { 96, -21 } }) do
		box(g, 6.5, 0.46, 2.2, dp[1], 0.23, dp[2], C.iron, Enum.Material.Metal, { shadow = false })
		for i = 0, 5 do box(g, 0.5, 0.5, 1.9, dp[1] - 2.6 + i * 1.05, 0.25, dp[2], C.steelDark, Enum.Material.Metal, { shadow = false }) end
	end
	speckle(g, 0, 0, W - 10, 40, 45, { Color3.fromRGB(54, 55, 60), Color3.fromRGB(94, 95, 100) }, 0.37, 1, 3.4, Enum.Material.Asphalt)
	for _ = 1, 8 do disc(g, rng:NextNumber(3, 6.5), 0.06, rng:NextNumber(-W / 2 + 12, W / 2 - 12), 0.4,
		rng:NextNumber(-17, 17), Color3.fromRGB(96, 122, 140), Enum.Material.Glass, { refl = 0.55, transp = 0.25, shadow = false }) end
	-- storefront rows both sides: varied facades, parapets, awnings, signs
	local shops = {
		{ -104, -1, "BAKERY", C.amber, C.brick }, { -66, -1, "BOOKS", C.tealMuted, C.cream },
		{ -28, -1, "CAFE LUNA", C.redMuted, C.brickDark }, { 104, -1, "HARDWARE", C.blueMuted, C.cream },
		{ -96, 1, "FLORIST", C.depotGreen, C.cream }, { -54, 1, "DINER", C.redMuted, C.brick },
		{ -12, 1, "TOYS", C.amber, C.cream }, { 108, 1, "PHARMACY", C.tealMuted, C.brickDark },
	}
	for _, sh in ipairs(shops) do
		local x, side, name, accent, wall = sh[1], sh[2], sh[3], sh[4], sh[5]
		local zc = side * 58; local face = side * 40.5; local ry = side < 0 and 0 or math.pi
		local b = model(g, "Shop_" .. name)
		local hgt = rng:NextNumber(24, 33)
		box(b, 36, hgt, 34, x, hgt / 2, zc, wall, wall == C.cream and Enum.Material.Concrete or Enum.Material.Brick, { collide = true })
		for i = 0, 8 do box(b, 36.4, 0.5, 34.4, x, 3 + i * (hgt - 5) / 8, zc, jitterColor(wall, 0.18), Enum.Material.Brick, { shadow = false }) end
		box(b, 37.5, 1.9, 35.5, x, hgt + 0.9, zc, C.concreteDark, Enum.Material.Concrete)
		box(b, 38, 0.9, 2.2, x, hgt - 1.2, face - side * 0.6, accent, Enum.Material.Metal)
		sign(b, 27, 5.2, x, hgt - 5.2, face + side * 0.4, ry, name, accent, C.white)
		for i = 0, 2 do windowUnit(b, x - 11 + i * 11, hgt - 12.5, face + side * 0.3, ry, 6.5, 7.5, i == 1) end
		-- shopfront glass + mullions + door + striped awning
		box(b, 29, 10.5, 0.6, x - 1.5, 6.1, face + side * 0.35, C.glass, Enum.Material.Glass, { transp = 0.32, refl = 0.35 })
		for i = 0, 5 do box(b, 0.5, 10.5, 0.5, x - 15 + i * 5.4, 6.1, face + side * 0.55, C.steelDark, Enum.Material.Metal) end
		box(b, 29.4, 0.7, 0.7, x - 1.5, 11.6, face + side * 0.5, C.steelDark, Enum.Material.Metal)
		box(b, 29.4, 1.5, 0.7, x - 1.5, 1.55, face + side * 0.5, accent, Enum.Material.Metal)
		box(b, 5.6, 11.5, 0.7, x + 14.8, 6.6, face + side * 0.4, accent, Enum.Material.Metal, { collide = true })
		box(b, 4.2, 7.6, 0.35, x + 14.8, 8.2, face + side * 0.8, C.glass, Enum.Material.Glass, { transp = 0.3, refl = 0.3 })
		for i = 0, 6 do
			wedge(b, 4.6, 1.05, 7.5, x - 14.2 + i * 4.55, 13.1, face - side * 3.4,
				i % 2 == 0 and accent or C.cream, Enum.Material.Fabric, { ry = side < 0 and math.pi or 0 })
		end
		-- crates / planters / A-frame by the door
		crate(b, x + 11, 0.85, face - side * 4.5, 3.4, rng:NextNumber(-0.3, 0.3))
		disc(b, 5.6, 1.25, x - 15.5, 1.45, face - side * 4.2, C.brick, Enum.Material.Brick, { collide = true })
		bush(b, x - 15.5, face - side * 4.2, 1.05, 1.95, true); hide(x - 15.5, face - side * 7.2)
		local af = box(b, 3.4, 4.6, 0.3, x + 7.5, 3.1, face - side * 6.5, C.cream, Enum.Material.WoodPlanks, { ry = ry + 0.4 })
		af.CFrame = af.CFrame * CFrame.Angles(0.28 * side, 0, 0)
		avoid(x, zc, 24)
	end
	-- parked cars along curbs, bus stop, bike rack, hydrants, lamps, trees in pits
	car(g, -84, -15.5, math.pi / 2 + 0.02, C.blueMuted, 0.34); car(g, -46, -15.5, math.pi / 2, C.redMuted, 0.34)
	car(g, 8, 15.5, -math.pi / 2 - 0.02, Color3.fromRGB(196, 198, 200), 0.34); car(g, -30, 15.5, -math.pi / 2, C.tealMuted, 0.34)
	car(g, 58, -64, 0.02, C.amber, 0.36); car(g, 58, 68, math.pi, C.steelDark, 0.36)
	local bs = model(g, "BusStop")
	for _, sx in ipairs({ -8, 8 }) do post(bs, 9.5, 0.55, 24 + sx, 5.6, 33, C.steelDark, Enum.Material.Metal, { collide = true }) end
	wedge(bs, 20, 1.6, 7.5, 24, 10.9, 33, C.tealMuted, Enum.Material.Metal, { ry = math.pi })
	box(bs, 19, 7.5, 0.35, 24, 5.4, 36.2, C.glass, Enum.Material.Glass, { transp = 0.45, refl = 0.3 })
	bench(bs, 24, 34.4, math.pi, 0.85); hide(24, 31.6)
	sign(bs, 12, 3.6, 24, 8.6, 29.4, math.pi, "BUS STOP", C.tealMuted, C.white, { double = true })
	avoid(24, 34, 9)
	for i = 0, 4 do -- bike rack hoops + one bike
		local x = -70 + i * 4.2
		beam(g, V(x, 0.85, -33), V(x, 3.6, -33), 0.2, C.steel, Enum.Material.Metal)
		beam(g, V(x, 3.6, -33), V(x, 3.6, -29.5), 0.2, C.steel, Enum.Material.Metal)
		beam(g, V(x, 3.6, -29.5), V(x, 0.85, -29.5), 0.2, C.steel, Enum.Material.Metal)
	end
	local bike = model(g, "Bike")
	for _, bx in ipairs({ -63.5, -58.5 }) do
		for i = 0, 9 do
			local a = i / 10 * math.pi * 2
			ball(bike, 0.32, 0.32, 0.32, bx + math.cos(a) * 1.55, 2.35 + math.sin(a) * 1.55, -31.2, C.iron, Enum.Material.Rubber, { shadow = false })
		end
	end
	beam(bike, V(-63.5, 2.35, -31.2), V(-61, 4.5, -31.2), 0.2, C.redMuted, Enum.Material.Metal)
	beam(bike, V(-61, 4.5, -31.2), V(-58.8, 4.7, -31.2), 0.2, C.redMuted, Enum.Material.Metal)
	beam(bike, V(-58.5, 2.35, -31.2), V(-58.8, 4.7, -31.2), 0.2, C.redMuted, Enum.Material.Metal)
	box(bike, 1.7, 0.35, 0.8, -61.4, 4.95, -31.2, C.iron, Enum.Material.Rubber)
	hydrant(g, -18, -30, 0.85); hydrant(g, 92, 30, 0.85)
	for _, lx in ipairs({ -108, -60, -12, 96, 120 }) do
		lampPost(g, lx, -27.5, 0.85, { 0, 4.5 }); lampPost(g, lx + 20, 27.5, 0.85, { 0, -4.5 })
	end
	for _, tp in ipairs({ { -88, 31 }, { -36, -31 }, { 14, -31 }, { 112, 31 }, { -116, -31 } }) do
		box(g, 7.5, 0.95, 7.5, tp[1], 0.88, tp[2], C.mulch, Enum.Material.Ground, { collide = true })
		tree(g, tp[1], tp[2], 0.92, 0.85); hide(tp[1] + 4.6, tp[2])
	end
	for _, bp in ipairs({ { -44, 32, math.pi }, { 44, -32, 0 } }) do bench(g, bp[1], bp[2], bp[3], 0.85) hide(bp[1], bp[2] + (bp[3] == 0 and 2.8 or -2.8)) end
	hedgePerimeter(g, W + 30, D + 30)
end
SITE_BUILDERS.beach = function(g, W, D)
	groundSlab(g, W + 80, D + 80, 0, 0, C.sand, Enum.Material.Sand)
	box(g, W, 0.34, D - 58, 0, 0.17, 29, C.sand, Enum.Material.Sand, { collide = true, name = "Sand" })
	speckle(g, 0, 29, W - 10, D - 66, 100, { Color3.fromRGB(202, 180, 138), Color3.fromRGB(228, 210, 168), Color3.fromRGB(188, 166, 126) },
		0.36, 0.8, 2.6, Enum.Material.Sand)
	for _ = 1, 26 do ball(g, rng:NextNumber(5, 11), rng:NextNumber(0.9, 1.9), rng:NextNumber(4, 8),
		rng:NextNumber(-W / 2 + 12, W / 2 - 12), 0.42, rng:NextNumber(-D / 2 + 66, D / 2 - 10),
		jitterColor(C.sand, 0.12), Enum.Material.Sand, { ry = rng:NextNumber(0, 3) }) end
	-- water north with foam edge strips + gentle wave bands
	box(g, W + 76, 0.5, 62, 0, 0.05, -D / 2 + 2, C.water, Enum.Material.Glass, { transp = 0.28, refl = 0.55, name = "Water" })
	for i = 0, 4 do
		for seg = 0, 11 do
			box(g, rng:NextNumber(9, 17), 0.34, 1.5 + i * 0.3, -W / 2 + 12 + seg * 22 + rng:NextNumber(-3, 3),
				0.38, -D / 2 + 30 - i * 6.5 + math.sin(seg * 1.7 + i) * 1.6,
				Color3.fromRGB(238, 244, 242), Enum.Material.SmoothPlastic, { transp = 0.18 + i * 0.14, shadow = false, ry = rng:NextNumber(-0.06, 0.06) })
		end
	end
	avoid(0, -D / 2 + 8, 999) -- placeholder replaced below by scatter z-clamp via avoid circles
	table.remove(avoidZones)
	for x = -W / 2, W / 2, 26 do avoid(x, -D / 2 + 12, 24) end
	-- boardwalk south: planks, rails, ramps, lamps, signs
	local bw = model(g, "Boardwalk")
	box(bw, W - 8, 1.1, 17, 0, 1.15, D / 2 - 11, C.wood, Enum.Material.WoodPlanks, { collide = true })
	for i = 0, 34 do box(bw, 0.5, 1.18, 16.6, -W / 2 + 10 + i * 7.2, 1.18, D / 2 - 11, jitterColor(C.wood, 0.2), Enum.Material.WoodPlanks, { shadow = false }) end
	for _, rz in ipairs({ D / 2 - 19.2, D / 2 - 2.8 }) do
		beam(bw, V(-W / 2 + 6, 4.6, rz), V(W / 2 - 6, 4.6, rz), 0.3, C.woodDark, Enum.Material.Wood)
		beam(bw, V(-W / 2 + 6, 3.2, rz), V(W / 2 - 6, 3.2, rz), 0.22, C.woodDark, Enum.Material.Wood)
		for i = 0, 16 do post(bw, 3.4, 0.42, -W / 2 + 8 + i * 15, 3.1, rz, C.woodDark, Enum.Material.Wood, { collide = i % 4 == 0 }) end
	end
	for _, rx in ipairs({ -70, 0, 70 }) do
		wedge(bw, 13, 1.7, 12, rx, 0.85, D / 2 - 25.5, C.wood, Enum.Material.WoodPlanks, { collide = true })
	end
	for _, lx in ipairs({ -100, -50, 50, 100 }) do lampPost(bw, lx, D / 2 - 5, 1.7) end
	sign(bw, 34, 6, -34, 7.6, D / 2 - 3.4, math.pi, "SUNNY COVE BEACH", C.blueMuted, C.white, { double = true })
	for _, sx in ipairs({ -49, -19 }) do post(bw, 7.6, 0.6, sx, 5.2, D / 2 - 3.4, C.woodDark, Enum.Material.Wood, { collide = true }) end
	-- pier into the water: planks, pilings, rails, end platform, crates
	local pier = model(g, "Pier")
	for i = 0, 13 do box(pier, 11, 0.55, 3.1, 76, 2.6, -D / 2 + 44 - i * 3.3, jitterColor(C.wood, 0.18), Enum.Material.WoodPlanks, { collide = i % 3 == 0 }) end
	for i = 0, 6 do for _, sx in ipairs({ 71.2, 80.8 }) do
		post(pier, 5.5, 0.8, sx, 0.4, -D / 2 + 42 - i * 6.6, C.woodDark, Enum.Material.Wood)
	end end
	for _, sx in ipairs({ 70.8, 81.2 }) do
		beam(pier, V(sx, 5.9, -D / 2 + 45), V(sx, 5.9, -D / 2 + 2), 0.26, C.woodDark, Enum.Material.Wood)
		for i = 0, 7 do post(pier, 3.1, 0.36, sx, 4.4, -D / 2 + 44 - i * 6, C.woodDark, Enum.Material.Wood) end
	end
	box(pier, 19, 0.6, 15, 76, 2.6, -D / 2 + 1, C.wood, Enum.Material.WoodPlanks, { collide = true })
	crate(pier, 70, 2.9, -D / 2 - 1, 3.6, 0.3); barrel(pier, 82, -D / 2 + 4, C.blueMuted, 2.9)
	avoid(76, -D / 2 + 22, 16)
	-- lifeguard tower
	local lg = model(g, "Lifeguard")
	for _, sx in ipairs({ -4.4, 4.4 }) do for _, sz in ipairs({ -4.4, 4.4 }) do
		beam(lg, V(-52 + sx * 1.35, 0.3, -6 + sz * 1.35), V(-52 + sx, 11, -6 + sz), 0.55, C.white, Enum.Material.Wood)
	end end
	box(lg, 12, 0.7, 12, -52, 11.3, -6, C.white, Enum.Material.WoodPlanks, { collide = true })
	box(lg, 10.5, 6.5, 9.5, -52, 15, -6, C.cream, Enum.Material.WoodPlanks, { collide = true })
	box(lg, 9, 3.6, 0.5, -52, 16.2, -10.9, C.glass, Enum.Material.Glass, { transp = 0.3, refl = 0.35 })
	wedge(lg, 13.5, 3.4, 7, -52, 20.1, -9.4, C.redMuted, Enum.Material.Metal, { ry = math.pi })
	wedge(lg, 13.5, 3.4, 7, -52, 20.1, -2.6, jitterColor(C.redMuted, 0.15), Enum.Material.Metal, {})
	sign(lg, 10.5, 3, -52, 13.2, -10.85, math.pi, "LIFEGUARD", C.redMuted, C.white)
	for i = 0, 7 do box(lg, 6.5, 0.45, 2.2, -52, 1.2 + i * 1.35, 3.5 + (7 - i) * 1.7, C.wood, Enum.Material.WoodPlanks, { collide = i == 3 }) end
	local ring = model(lg, "LifeRing")
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		ball(ring, 0.85, 0.85, 0.6, -45.6 + math.cos(a) * 1.7, 13.6 + math.sin(a) * 1.7, -6,
			i % 3 == 0 and C.redMuted or C.white, Enum.Material.SmoothPlastic, { shadow = false })
	end
	avoid(-52, -6, 13)
	-- umbrellas + striped towels + coolers
	for _, up in ipairs({ { -92, 30 }, { -30, 44 }, { 18, 26 }, { 52, 48 }, { -66, 62 }, { 96, 34 } }) do
		local um = model(g, "Umbrella")
		cyl(um, 9.5, 0.34, up[1], 4.9, up[2], C.woodDark, Enum.Material.Wood, { rz = math.rad(96), collide = true })
		local col = pick({ C.redMuted, C.blueMuted, C.amber, C.tealMuted })
		for i = 0, 3 do disc(um, 13.5 - i * 3.1, 0.85, up[1] + 0.8, 8.6 + i * 0.82, up[2], i % 2 == 0 and col or C.cream, Enum.Material.Fabric) end
		ball(um, 0.7, 0.9, 0.7, up[1] + 0.8, 12.3, up[2], C.woodDark, Enum.Material.Wood)
		for i = 0, 4 do box(um, 6.8, 0.16, 1.55, up[1] + 6.5, 0.48, up[2] + 3.4 - i * 1.6,
			i % 2 == 0 and col or C.white, Enum.Material.Fabric, { ry = 0.35, shadow = false }) end
		box(um, 2.7, 2.1, 1.9, up[1] - 5.2, 1.35, up[2] + 2.6, C.white, Enum.Material.SmoothPlastic, { ry = 0.4, collide = true })
		box(um, 2.85, 0.55, 2.05, up[1] - 5.2, 2.62, up[2] + 2.6, col, Enum.Material.SmoothPlastic, { ry = 0.4 })
		hide(up[1] + 3.2, up[2] - 3.4)
	end
	-- volleyball net + ball, dune grass, rocks, snack shack
	local vb = model(g, "Volleyball")
	for _, sx in ipairs({ -17, 17 }) do post(vb, 10.5, 0.6, 8 + sx, 5.6, 66, C.steelDark, Enum.Material.Metal, { collide = true }) end
	box(vb, 34, 0.55, 0.3, 8, 10.2, 66, C.white, Enum.Material.Fabric)
	for i = 0, 12 do beam(vb, V(-8.5 + i * 2.75, 10, 66), V(-8.5 + i * 2.75, 6.2, 66), 0.06, C.white, Enum.Material.Fabric, { shadow = false }) end
	for i = 0, 3 do beam(vb, V(-9, 9.1 - i * 0.95, 66), V(25, 9.1 - i * 0.95, 66), 0.06, C.white, Enum.Material.Fabric, { shadow = false }) end
	ball(vb, 1.7, 1.7, 1.7, 15, 1.15, 59, C.white, Enum.Material.SmoothPlastic)
	ball(vb, 1.72, 0.7, 1.72, 15, 1.5, 59, C.blueMuted, Enum.Material.SmoothPlastic)
	avoid(8, 66, 15)
	grassTufts(g, 0, 58, W - 30, 34, 36, 0.36)
	for _ = 1, 12 do ball(g, rng:NextNumber(2.6, 5.2), rng:NextNumber(1.6, 3), rng:NextNumber(2.4, 4.6),
		rng:NextNumber(-W / 2 + 10, W / 2 - 10), 0.8, rng:NextNumber(-D / 2 + 36, -D / 2 + 48),
		pick({ C.concreteDark, Color3.fromRGB(132, 128, 120) }), Enum.Material.Slate) end
	local shack = model(g, "SnackShack")
	box(shack, 30, 12.5, 20, -104, 6.6, 62, C.cream, Enum.Material.WoodPlanks, { collide = true })
	for i = 0, 5 do box(shack, 30.4, 0.45, 20.4, -104, 2.4 + i * 2.1, 62, jitterColor(C.cream, 0.16), Enum.Material.WoodPlanks, { shadow = false }) end
	wedge(shack, 34, 4.2, 13, -104, 15, 56.8, C.tealMuted, Enum.Material.Metal, { ry = math.pi })
	wedge(shack, 34, 4.2, 13, -104, 15, 67.2, jitterColor(C.tealMuted, 0.15), Enum.Material.Metal, {})
	sign(shack, 25, 4.8, -104, 11.2, 51.7, math.pi, "SNACK SHACK", C.tealMuted, C.white)
	box(shack, 20, 5.2, 0.5, -104, 6.4, 51.8, C.glass, Enum.Material.Glass, { transp = 0.32, refl = 0.3 })
	box(shack, 22, 0.9, 3.4, -104, 3.4, 50.2, C.wood, Enum.Material.WoodPlanks, { collide = true })
	picnicTable(g, -84, 50, 0.3, 0.36); picnicTable(g, -124, 48, -0.2, 0.36); hide(-84, 54.5)
	avoid(-104, 62, 20)
	hedgePerimeter(g, W + 34, D + 34)
end

SITE_BUILDERS.alley = function(g, W, D)
	groundSlab(g, W + 70, D + 70, 0, 0, C.concreteDark, Enum.Material.Concrete)
	-- alley floor: concrete slabs, center drain channel, puddles, stains
	box(g, 52, 0.36, D, 0, 0.18, 0, Color3.fromRGB(128, 126, 120), Enum.Material.Concrete, { collide = true, name = "AlleyFloor" })
	for i = -7, 7 do box(g, 51, 0.42, 0.45, 0, 0.21, i * 14, C.concreteDark, Enum.Material.Concrete, { shadow = false }) end
	box(g, 2.6, 0.44, D - 6, 0, 0.22, 0, Color3.fromRGB(96, 98, 96), Enum.Material.Concrete, { shadow = false })
	for i = -6, 6 do box(g, 2.2, 0.48, 1.1, 0, 0.24, i * 15, C.iron, Enum.Material.Metal, { shadow = false }) end
	speckle(g, 0, 0, 48, D - 10, 65, { Color3.fromRGB(104, 102, 98), Color3.fromRGB(146, 144, 138), Color3.fromRGB(88, 86, 84) },
		0.38, 0.8, 3.2, Enum.Material.Concrete)
	for _ = 1, 12 do disc(g, rng:NextNumber(3.5, 8), 0.06, rng:NextNumber(-20, 20), 0.42, rng:NextNumber(-D / 2 + 12, D / 2 - 12),
		Color3.fromRGB(88, 112, 128), Enum.Material.Glass, { refl = 0.6, transp = 0.22, shadow = false }) end
	for _ = 1, 10 do disc(g, rng:NextNumber(2.5, 5.5), 0.06, rng:NextNumber(-21, 21), 0.42, rng:NextNumber(-D / 2 + 12, D / 2 - 12),
		Color3.fromRGB(36, 35, 38), Enum.Material.SmoothPlastic, { refl = 0.45, shadow = false }) end
	-- side yards (gravel) behind gates at both ends
	for _, ez in ipairs({ -D / 2 + 16, D / 2 - 16 }) do
		box(g, W - 20, 0.3, 30, 0, 0.15, ez, Color3.fromRGB(150, 140, 120), Enum.Material.Ground, { collide = true })
		speckle(g, 0, ez, W - 30, 26, 60, { Color3.fromRGB(132, 122, 102), Color3.fromRGB(166, 156, 134) }, 0.32, 0.7, 2.2, Enum.Material.Ground)
	end
	-- brick warehouse walls both sides with windows, pipes, AC, fire escapes
	for _, side in ipairs({ -1, 1 }) do
		local wallX = side * 42; local faceX = side * 26.5; local ry = side < 0 and math.pi / 2 or -math.pi / 2
		local wall = model(g, side < 0 and "WestWall" or "EastWall")
		local wallCol = side < 0 and C.brick or C.brickDark
		box(wall, 31, 46, D - 44, wallX, 23, 0, wallCol, Enum.Material.Brick, { collide = true })
		for i = 0, 15 do box(wall, 31.4, 0.55, D - 43, wallX, 3 + i * 2.85, 0, jitterColor(wallCol, 0.2), Enum.Material.Brick, { shadow = false }) end
		box(wall, 33, 2.2, D - 40, wallX, 47, 0, C.concreteDark, Enum.Material.Concrete)
		box(wall, 2.2, 1.6, D - 44, faceX + side * 0.4, 44.6, 0, jitterColor(wallCol, 0.25), Enum.Material.Brick)
		for r = 0, 2 do for i = 0, 5 do
			local wz = -D / 2 + 48 + i * 26
			windowUnit(wall, faceX, 15 + r * 12.5, wz, ry, 7.5, 9, (r + i) % 4 == 0)
		end end
		-- ground doors, vents, conduit pipes with elbows, AC units with fans
		for i = 0, 3 do
			local dz = -D / 2 + 58 + i * 42
			box(wall, 0.8, 13, 8.5, faceX - side * 0.2, 6.9, dz, C.depotGreen, Enum.Material.Metal, { collide = true })
			for k = 0, 5 do box(wall, 0.4, 0.45, 8.6, faceX - side * 0.7, 2.2 + k * 2, dz, jitterColor(C.depotGreen, 0.25), Enum.Material.Metal, { shadow = false }) end
			sign(wall, 8, 2.8, faceX - side * 0.9, 15.2, dz, ry, "DOCK " .. (i + 1), C.cream, C.iron)
		end
		for i = 0, 4 do
			local pz = -D / 2 + 40 + i * 38
			post(wall, 40, 0.85, faceX - side * 1.3, 20.4, pz, C.steelDark, Enum.Material.Metal)
			for k = 0, 5 do disc(wall, 1.05, 0.4, faceX - side * 1.3, 4 + k * 6.5, pz, C.steel, Enum.Material.Metal) end
			beam(wall, V(faceX - side * 1.3, 1.2, pz), V(faceX - side * 4.6, 0.7, pz), 0.75, C.steelDark, Enum.Material.Metal)
		end
		for i = 0, 2 do
			local az = -D / 2 + 66 + i * 56; local ay = 24 + (i % 2) * 9
			box(wall, 3.4, 5.2, 7.5, faceX - side * 1.9, ay, az, C.steel, Enum.Material.Metal, { collide = true })
			cyl(wall, 0.5, 4.4, faceX - side * 3.75, ay, az, C.iron, Enum.Material.Metal, { rz = 0, ry = math.pi / 2 })
			for k = 0, 4 do
				local a = k / 5 * math.pi * 2
				box(wall, 0.3, 1.9, 0.65, faceX - side * 3.95, ay + math.sin(a) * 1.25, az + math.cos(a) * 1.25,
					C.steelDark, Enum.Material.Metal, { rx = a })
			end
			beam(wall, V(faceX - side * 1.9, ay - 2.6, az - 3), V(faceX + side * 0.4, ay - 6.5, az - 3), 0.3, C.steelDark, Enum.Material.Metal)
			beam(wall, V(faceX - side * 1.9, ay - 2.6, az + 3), V(faceX + side * 0.4, ay - 6.5, az + 3), 0.3, C.steelDark, Enum.Material.Metal)
		end
		-- fire escape: platforms, rails, diagonal stairs, ladder
		local fe = model(wall, "FireEscape")
		for lvl = 0, 1 do
			local fy = 17.5 + lvl * 12.5; local fz = side < 0 and -34 or 30
			box(fe, 6.5, 0.5, 30, faceX - side * 3.6, fy, fz, C.iron, Enum.Material.Metal, { collide = true })
			for i = 0, 9 do box(fe, 6.6, 0.56, 0.5, faceX - side * 3.6, fy, fz - 14 + i * 3.1, C.steelDark, Enum.Material.Metal, { shadow = false }) end
			beam(fe, V(faceX - side * 6.7, fy + 3.6, fz - 15), V(faceX - side * 6.7, fy + 3.6, fz + 15), 0.2, C.iron, Enum.Material.Metal)
			beam(fe, V(faceX - side * 6.7, fy + 1.9, fz - 15), V(faceX - side * 6.7, fy + 1.9, fz + 15), 0.15, C.iron, Enum.Material.Metal)
			for i = 0, 8 do post(fe, 3.6, 0.18, faceX - side * 6.7, fy + 1.8, fz - 14.5 + i * 3.6, C.iron, Enum.Material.Metal, { shadow = false }) end
			for i = 0, 8 do
				box(fe, 4.6, 0.4, 2.4, faceX - side * 3.6, fy + 1.4 + i * 1.38, fz + 16.5 + i * 2.35, C.iron, Enum.Material.Metal)
			end
			beam(fe, V(faceX - side * 5.9, fy + 4.6, fz + 15.5), V(faceX - side * 5.9, fy + 15.4, fz + 35), 0.18, C.iron, Enum.Material.Metal)
		end
		-- graffiti: abstract color shapes (no text, no assets)
		for i = 0, 5 do
			local gz2 = -D / 2 + 52 + i * 30 + rng:NextNumber(-5, 5)
			local col = pick({ C.tealMuted, C.amber, C.redMuted, C.blueMuted, Color3.fromRGB(150, 120, 170) })
			ball(wall, 0.5, rng:NextNumber(4.5, 7.5), rng:NextNumber(7, 12), faceX - side * 0.55, rng:NextNumber(4, 7), gz2,
				col, Enum.Material.SmoothPlastic, { transp = 0.12, shadow = false })
			ball(wall, 0.5, rng:NextNumber(2.5, 4.5), rng:NextNumber(3.5, 6.5), faceX - side * 0.6, rng:NextNumber(3.5, 6), gz2 + rng:NextNumber(-4, 4),
				jitterColor(col, 0.35), Enum.Material.SmoothPlastic, { transp = 0.15, shadow = false })
		end
		avoid(wallX, 0, 30)
	end
	-- dumpsters, crate/barrel clusters, pallets, string lights overhead
	dumpster(g, -17, -62, math.pi / 2, C.depotGreen, 0.36); dumpster(g, 17, 44, -math.pi / 2, C.steelDark, 0.36)
	dumpster(g, -17, 78, math.pi / 2, Color3.fromRGB(96, 110, 124), 0.36)
	avoid(-17, -62, 10); avoid(17, 44, 10); avoid(-17, 78, 10)
	for _, cp in ipairs({ { 16, -84 }, { -15, -26 }, { 16, 8 }, { -16, 34 }, { 15, 88 }, { -52, -D / 2 + 16 }, { 54, D / 2 - 16 } }) do
		crate(g, cp[1], 0.36, cp[2], 4.4, rng:NextNumber(0, 3))
		crate(g, cp[1] + 4.6, 0.36, cp[2] + 1.5, 3.6, rng:NextNumber(0, 3))
		crate(g, cp[1] + 1.8, 4.7, cp[2] + 0.6, 3.2, rng:NextNumber(0, 3))
		hide(cp[1] - 4.2, cp[2] + 3.6)
	end
	for _, bp in ipairs({ { -18, -44 }, { 18, -58 }, { -18, 58 }, { 18, 70 } }) do
		barrel(g, bp[1], bp[2], pick({ C.blueMuted, C.steelDark, C.depotGreen }), 0.36)
		barrel(g, bp[1] + 3.4, bp[2] + 2.2, pick({ C.steel, C.amber }), 0.36)
		hide(bp[1], bp[2] + 4.4)
	end
	palletStack(g, 14, -34, 0.15, 4, 0.36); palletStack(g, -14, 12, -0.1, 3, 0.36)
	for i = 0, 4 do
		local z = -72 + i * 36
		stringLights(g, V(-25, 26, z), V(25, 26, z + 7), 3.2, 11)
	end
	for _, bp in ipairs({ { -19, -8, math.pi / 2 }, { 19, 24, -math.pi / 2 } }) do
		bench(g, bp[1], bp[2], bp[3], 0.36); hide(bp[1] + (bp[3] > 0 and -3 or 3), bp[2])
	end
	lampPost(g, -21, -92, 0.36, { 4, 0 }); lampPost(g, 21, 92, 0.36, { -4, 0 })
	-- end gates (chain) + signs
	fenceRun(g, -W / 2, -D / 2, -28, -D / 2, 7, "chain"); fenceRun(g, 28, -D / 2, W / 2, -D / 2, 7, "chain")
	fenceRun(g, -W / 2, D / 2, -28, D / 2, 7, "chain"); fenceRun(g, 28, D / 2, W / 2, D / 2, 7, "chain")
	sign(g, 26, 5.5, 0, 11.5, -D / 2, 0, "SERVICE ALLEY", C.iron, C.white, { double = true })
end
SITE_BUILDERS.festival = function(g, W, D)
	groundSlab(g, W + 70, D + 70, 0, 0, C.grass, Enum.Material.Grass)
	for i = -9, 9 do if i % 2 == 0 then box(g, 15, 0.09, D + 66, i * 15, 0.045, 0, Color3.fromRGB(87, 127, 71), Enum.Material.Grass, { shadow = false }) end end
	speckle(g, 0, 0, W, D, 100, { C.grassDark, Color3.fromRGB(150, 138, 96), Color3.fromRGB(128, 152, 94) }, 0.07, 0.7, 2.4, Enum.Material.Grass)
	-- worn dirt midway cross
	pathStrip(g, -W / 2 + 8, 6, W / 2 - 8, 6, 17, Color3.fromRGB(168, 148, 112), Enum.Material.Ground)
	pathStrip(g, -6, -D / 2 + 8, -6, D / 2 - 8, 15, Color3.fromRGB(168, 148, 112), Enum.Material.Ground)
	speckle(g, 0, 6, W - 24, 15, 40, { Color3.fromRGB(150, 130, 96), Color3.fromRGB(184, 164, 126) }, 0.26, 0.6, 1.8, Enum.Material.Ground)
	-- main stage north: deck, truss towers, speaker stacks, light bar, banner
	local st = model(g, "Stage")
	box(st, 78, 4.5, 34, 0, 2.25, -D / 2 + 26, C.iron, Enum.Material.Metal, { collide = true })
	for i = 0, 12 do box(st, 78.4, 0.5, 0.6, 0, 4.6, -D / 2 + 11 + i * 2.6, C.steelDark, Enum.Material.Metal, { shadow = false }) end
	box(st, 70, 26, 1.6, 0, 17.5, -D / 2 + 10.5, Color3.fromRGB(58, 60, 72), Enum.Material.Fabric, { collide = true })
	for i = 0, 6 do box(st, 4.5, 24, 0.5, -30 + i * 10, 17.5, -D / 2 + 11.6, pick({ C.tealMuted, C.amber, C.redMuted, C.blueMuted }),
		Enum.Material.Fabric, { shadow = false }) end
	sign(st, 56, 9, 0, 26.5, -D / 2 + 11.8, 0, "SUMMERFEST", C.iron, Color3.fromRGB(240, 220, 170))
	for _, sx in ipairs({ -42, 42 }) do
		for _, ox in ipairs({ -2.2, 2.2 }) do for _, oz in ipairs({ -2.2, 2.2 }) do
			post(st, 36, 0.55, sx + ox, 18, -D / 2 + 26 + oz, C.steel, Enum.Material.Metal, { collide = ox < 0 and oz < 0 })
		end end
		for lvl = 0, 7 do
			local y = 3 + lvl * 4.6
			beam(st, V(sx - 2.2, y, -D / 2 + 23.8), V(sx + 2.2, y + 4.6, -D / 2 + 23.8), 0.2, C.steel, Enum.Material.Metal, { shadow = false })
			beam(st, V(sx + 2.2, y, -D / 2 + 28.2), V(sx - 2.2, y + 4.6, -D / 2 + 28.2), 0.2, C.steel, Enum.Material.Metal, { shadow = false })
		end
		for sp = 0, 3 do
			box(st, 7.5, 5.6, 6, sx, 8 + sp * 5.9, -D / 2 + 26, C.iron, Enum.Material.Metal, { collide = sp == 0 })
			disc(st, 4.2, 0.5, sx, 8 + sp * 5.9, -D / 2 + 29.2, Color3.fromRGB(40, 40, 46), Enum.Material.Rubber)
			disc(st, 2.2, 0.55, sx, 8 + sp * 5.9, -D / 2 + 29.3, C.steelDark, Enum.Material.Metal)
		end
	end
	beam(st, V(-42, 36.5, -D / 2 + 26), V(42, 36.5, -D / 2 + 26), 0.6, C.steel, Enum.Material.Metal)
	for i = 0, 9 do
		local lx = -36 + i * 8
		box(st, 2.6, 2.6, 3, lx, 34.6, -D / 2 + 27, C.iron, Enum.Material.Metal)
		ball(st, 1.7, 1.7, 0.7, lx, 34.6, -D / 2 + 28.7, pick({ Color3.fromRGB(240, 220, 170), C.tealMuted, C.amber }),
			Enum.Material.Glass, { transp = 0.1 })
	end
	for i = 0, 4 do -- drum kit + mic stands silhouettes on deck
		disc(st, 4.6 - i * 0.5, 1.6, -8 + i * 4.2, 6.2 + (i % 2), -D / 2 + 17, pick({ C.redMuted, C.blueMuted, C.cream }), Enum.Material.Metal)
	end
	avoid(0, -D / 2 + 26, 46)
	-- ferris wheel west: rim segments, spokes, gondolas, supports
	local fw = model(g, "FerrisWheel")
	local fcx, fcy, fcz, fr = -96, 27, -44, 24
	for i = 0, 23 do
		local a0, a1 = i / 24 * math.pi * 2, (i + 1) / 24 * math.pi * 2
		beam(fw, V(fcx + math.cos(a0) * fr, fcy + math.sin(a0) * fr, fcz),
			V(fcx + math.cos(a1) * fr, fcy + math.sin(a1) * fr, fcz), 0.55, C.steel, Enum.Material.Metal)
		beam(fw, V(fcx + math.cos(a0) * (fr - 4), fcy + math.sin(a0) * (fr - 4), fcz),
			V(fcx + math.cos(a1) * (fr - 4), fcy + math.sin(a1) * (fr - 4), fcz), 0.35, C.steel, Enum.Material.Metal, { shadow = false })
	end
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		beam(fw, V(fcx, fcy, fcz), V(fcx + math.cos(a) * fr, fcy + math.sin(a) * fr, fcz), 0.32, C.steel, Enum.Material.Metal, { shadow = false })
		local gx, gy = fcx + math.cos(a) * fr, fcy + math.sin(a) * fr
		beam(fw, V(gx, gy, fcz), V(gx, gy - 2.6, fcz), 0.24, C.steelDark, Enum.Material.Metal)
		local col = pick({ C.redMuted, C.amber, C.tealMuted, C.blueMuted })
		box(fw, 5.4, 4.4, 4.6, gx, gy - 5.1, fcz, col, Enum.Material.Metal, { collide = gy < 12 })
		wedge(fw, 6.1, 1.7, 5.3, gx, gy - 2.1, fcz, jitterColor(col, 0.2), Enum.Material.Metal, { ry = math.pi })
		box(fw, 4.6, 2.2, 0.35, gx, gy - 4.6, fcz + 2.35, C.glass, Enum.Material.Glass, { transp = 0.35, refl = 0.3 })
	end
	disc(fw, 4.6, 2.6, fcx, fcy, fcz, C.amber, Enum.Material.Metal, { ry = math.pi / 2 })
	for _, sx in ipairs({ -13, 13 }) do
		beam(fw, V(fcx + sx, 0.3, fcz - 7), V(fcx, fcy, fcz), 0.85, C.steelDark, Enum.Material.Metal)
		beam(fw, V(fcx + sx, 0.3, fcz + 7), V(fcx, fcy, fcz), 0.85, C.steelDark, Enum.Material.Metal)
	end
	box(fw, 20, 1.2, 14, fcx, 0.6, fcz + 13, C.wood, Enum.Material.WoodPlanks, { collide = true })
	avoid(fcx, fcz, 30)
	-- booths / tents rows east + south: striped roofs, counters, prizes
	local boothNames = { "RING TOSS", "LEMONADE", "CORN DOGS", "FACE PAINT", "DARTS", "POPCORN", "TICKETS", "PRIZES" }
	local boothPos = { { 74, -62, -math.pi / 2 }, { 74, -28, -math.pi / 2 }, { 74, 6, -math.pi / 2 }, { 74, 40, -math.pi / 2 },
		{ -58, 72, math.pi }, { -20, 72, math.pi }, { 30, 72, math.pi }, { 68, 72, math.pi } }
	for bi, bp in ipairs(boothPos) do
		local bx, bz, ry = bp[1], bp[2], bp[3]
		local col = pick({ C.redMuted, C.tealMuted, C.amber, C.blueMuted })
		local b = model(g, "Booth")
		local c, s = math.cos(ry), math.sin(ry)
		local function L(lx, ly, lz) return bx + lx * c + lz * s, ly, bz - lx * s + lz * c end
		local px, py, pz = L(0, 5.5, -3.5); box(b, 17, 11, 1.2, px, py, pz, C.cream, Enum.Material.Fabric, { ry = ry, collide = true })
		for i = 0, 5 do px, py, pz = L(-7.1 + i * 2.85, 5.5, -4.25)
			box(b, 1.5, 10.6, 0.35, px, py, pz, i % 2 == 0 and col or C.cream, Enum.Material.Fabric, { ry = ry, shadow = false }) end
		px, py, pz = L(0, 9.2, -4.5); sign(b, 13, 3.2, px, py, pz, ry + math.pi, boothNames[bi], col, C.white)
		for _, sx in ipairs({ -8.2, 8.2 }) do px, py, pz = L(sx, 5.5, 0) box(b, 1.1, 11, 8.2, px, py, pz, jitterColor(C.cream, 0.14), Enum.Material.Fabric, { ry = ry }) end
		px, py, pz = L(0, 3.4, 3.6); box(b, 17.4, 1.0, 3.4, px, py, pz, C.wood, Enum.Material.WoodPlanks, { ry = ry, collide = true })
		px, py, pz = L(0, 1.7, 3.4); box(b, 16.6, 3.4, 2.6, px, py, pz, col, Enum.Material.Fabric, { ry = ry })
		for i = 0, 5 do
			px, py, pz = L(-7.5 + i * 3, 12.6, 1.6)
			wedge(b, 3.05, 3.6, 10.5, px, py, pz, i % 2 == 0 and col or C.cream, Enum.Material.Fabric, { ry = ry + math.pi })
		end
		px, py, pz = L(0, 10.1, 4.6); sign(b, 14.5, 3.4, px, py, pz, ry, boothNames[bi], col, C.white)
		for i = 0, 4 do -- prize plush row
			px, py, pz = L(-6 + i * 3, 8.6, -2.6)
			ball(b, 1.7, 1.9, 1.5, px, py, pz, pick({ C.amber, C.tealMuted, Color3.fromRGB(196, 150, 160), C.blueMuted }), Enum.Material.Fabric)
			ball(b, 0.55, 0.7, 0.4, px - 0.55, py + 1.05, pz, C.cream, Enum.Material.Fabric, { shadow = false })
			ball(b, 0.55, 0.7, 0.4, px + 0.55, py + 1.05, pz, C.cream, Enum.Material.Fabric, { shadow = false })
		end
		avoid(bx, bz, 14)
		hide(bx + 11, bz + 6)
	end
	-- food truck, picnic grove, hay bales, string-light poles, banner flags
	local ft2 = model(g, "FoodTruck")
	box(ft2, 30, 11, 11, 96, 7.6, 76, C.cream, Enum.Material.Metal, { ry = 0.5, collide = true })
	box(ft2, 16, 5.4, 0.6, 91.5, 9.2, 70.2, C.glass, Enum.Material.Glass, { ry = 0.5, transp = 0.3, refl = 0.3 })
	box(ft2, 18, 0.8, 4.2, 90.6, 12.3, 68.6, C.redMuted, Enum.Material.Metal, { ry = 0.5 })
	sign(ft2, 22, 4.4, 96, 14.6, 72.4, 0.5 + math.pi, "TASTY TRUCK", C.redMuted, C.white)
	for _, wp in ipairs({ { 86, 82 }, { 106, 70 } }) do wheel(ft2, wp[1], 1.9, wp[2], 3.8, 0.5) end
	avoid(96, 76, 19)
	for _, pt in ipairs({ { -84, 34, 0.3 }, { -60, 52, -0.4 }, { 34, 40, 0.8 }, { 52, -52, 0.1 }, { -38, -38, 1.1 } }) do
		picnicTable(g, pt[1], pt[2], pt[3], 0.1); hide(pt[1] + 4.5, pt[2] + 3)
	end
	for _, hb in ipairs({ { -104, 66 }, { -98, 58 }, { 112, -20 }, { 104, 24 } }) do
		cyl(g, 4.6, 4.4, hb[1], 2.3, hb[2], Color3.fromRGB(204, 178, 116), Enum.Material.Grass, { ry = rng:NextNumber(0, 3), rz = 0, collide = true })
		disc(g, 3.2, 0.3, hb[1], 2.3, hb[2], Color3.fromRGB(188, 162, 102), Enum.Material.Grass, { ry = rng:NextNumber(0, 3) })
		hide(hb[1] + 4.4, hb[2] + 2)
	end
	local polePts = {}
	for _, pp in ipairs({ { -52, -18 }, { 44, -18 }, { -52, 30 }, { 44, 30 }, { -4, 52 } }) do
		post(g, 17, 0.55, pp[1], 8.5, pp[2], C.woodDark, Enum.Material.Wood, { collide = true })
		table.insert(polePts, pp)
	end
	stringLights(g, V(-52, 16.8, -18), V(44, 16.8, -18), 3.4, 13)
	stringLights(g, V(-52, 16.8, 30), V(44, 16.8, 30), 3.4, 13)
	stringLights(g, V(-52, 16.8, -18), V(-52, 16.8, 30), 3, 9)
	stringLights(g, V(44, 16.8, -18), V(44, 16.8, 30), 3, 9)
	for i = 0, 15 do -- pennant flags on the midway lines
		local t = i / 15
		local x = -52 + 96 * t; local y = 16.8 - math.sin(t * math.pi) * 3.4
		wedge(g, 1.7, 2.3, 0.14, x, y - 1.25, -18, pick({ C.redMuted, C.amber, C.tealMuted, C.blueMuted }),
			Enum.Material.Fabric, { rz = math.pi, shadow = false })
	end
	for _, tp in ipairs({ { -122, 88 }, { 122, 88 }, { -122, -88 }, { 122, -80 }, { -20, 92 } }) do -- wave4: was {0,96} = tree trunk on the spawn pad
		tree(g, tp[1], tp[2], rng:NextNumber(1.0, 1.3)); bush(g, tp[1] + 7, tp[2] - 4, 1.2, 0, true); hide(tp[1] + 7, tp[2] - 6.6)
	end
	grassTufts(g, 0, 0, W - 20, D - 20, 36, 0.1)
	fenceRun(g, -W / 2, -D / 2, W / 2, -D / 2, 4.6, "picket")
	fenceRun(g, -W / 2, D / 2, -24, D / 2, 4.6, "picket"); fenceRun(g, 24, D / 2, W / 2, D / 2, 4.6, "picket")
	fenceRun(g, -W / 2, -D / 2, -W / 2, D / 2, 4.6, "picket"); fenceRun(g, W / 2, -D / 2, W / 2, D / 2, 4.6, "picket")
end

---------------------------------------------------------------- JOBS
-- counts tuned by duration_sim.py: QUICK 4-8 min, BIG 34-42 min starter
local JOB_DEFS = {
	{ id = "lot", tier = "quick", title = "Fresh Mart Lot", sub = "QUICK - parking lot sweep",
		W = 150, D = 112, count = 72, heavy = 2, hidden = 8, pool = "generic", pay = 500, level = 1,
		stations = { { 34, 34, math.pi } }, spawn = { 0, 40 } },
	{ id = "playground", tier = "quick", title = "Sunny Playground", sub = "QUICK - after-school mess",
		W = 150, D = 118, count = 68, heavy = 1, hidden = 9, pool = "park", pay = 540, level = 1,
		stations = { { 48, 44, math.pi } }, spawn = { 62, 26 }, face = { -1, 0 } },
	{ id = "park", tier = "big", title = "Riverside Park", sub = "BIG PROJECT - whole park",
		W = 272, D = 216, count = 358, heavy = 9, hidden = 42, pool = "park", pay = 2900, level = 2,
		stations = { { -96, 84, math.pi }, { 96, -84, 0 } }, spawn = { 0, 92 }, truck = { 34, 96, math.pi } },
	{ id = "street", tier = "big", title = "Main Street", sub = "BIG PROJECT - parade aftermath",
		W = 272, D = 196, count = 350, heavy = 8, hidden = 36, pool = "street", pay = 2700, level = 3,
		stations = { { -104, 62, math.pi }, { 104, -62, 0 } }, spawn = { -120, 0 }, face = { 1, 0 }, truck = { -112, -62, 0 } },
	{ id = "beach", tier = "big", title = "Sunny Cove Beach", sub = "BIG PROJECT - holiday weekend",
		W = 272, D = 216, count = 354, heavy = 7, hidden = 34, pool = "beach", pay = 2750, level = 4,
		stations = { { -96, 84, math.pi }, { 96, 84, math.pi } }, spawn = { 0, 88 }, truck = { 40, 92, math.pi } },
	{ id = "alley", tier = "big", title = "Service Alley", sub = "BIG PROJECT - dumpster row",
		W = 150, D = 232, count = 368, heavy = 11, hidden = 38, pool = "alley", pay = 2900, level = 5,
		stations = { { 0, -98, 0 }, { -36, 98, math.pi } }, -- wave4: south station offset (was 6 ahead of spawn)
		 spawn = { 0, 104 }, signSpread = 15, truck = { 44, 100, math.pi } },
	{ id = "festival", tier = "big", title = "Summerfest Grounds", sub = "BIG PROJECT - festival teardown",
		W = 272, D = 216, count = 372, heavy = 8, hidden = 40, pool = "festival", pay = 3100, level = 6,
		stations = { { -96, 88, math.pi }, { 96, -70, 0 } }, spawn = { 0, 96 }, truck = { -40, 96, math.pi } },
}
local JOBS = {}
for i, def in ipairs(JOB_DEFS) do
	if CONFIG.EnabledTiers[def.tier] then def.order = i; JOBS[def.id] = def end
end
for _, def in ipairs(JOB_DEFS) do
	print(string.format("JOBSTATS %s tier=%s count=%d heavy=%d hidden=%d pay=%d size=%dx%d",
		def.id, def.tier, def.count, def.heavy, def.hidden, def.pay, def.W, def.D))
end
-- deterministic layout: same seed -> same items/positions every build,
-- so saved collected-indices resume EXACTLY.
local function generateLayout(def)
	local lrng = Random.new(77000 + def.order * 131)
	local pool = POOLS[def.pool]
	local totalW = 0
	for _, e in ipairs(pool) do totalW += e[2] end
	local function rollType()
		local r = lrng:NextNumber(0, totalW)
		for _, e in ipairs(pool) do r -= e[2]; if r <= 0 then return e[1] end end
		return pool[1][1]
	end
	local items = {}
	local function clearOf(x, z, minGap)
		for _, az in ipairs(avoidZones) do
			local dx, dz = x - az.x, z - az.z
			if dx * dx + dz * dz < az.r * az.r then return false end
		end
		for _, it in ipairs(items) do
			local dx, dz = x - it.x, z - it.z
			if dx * dx + dz * dz < minGap * minGap then return false end
		end
		return true
	end
	-- hidden items first, tucked at hide spots (bushes/benches/crates)
	local hs = {}
	for i, h in ipairs(hideSpots) do hs[i] = h end
	lrng:Shuffle(hs)
	for i = 1, math.min(def.hidden, #hs) do
		local h = hs[i]
		table.insert(items, { type = rollType(), x = h.x + lrng:NextNumber(-0.8, 0.8),
			z = h.z + lrng:NextNumber(-0.8, 0.8), ry = lrng:NextNumber(0, 6.28), hidden = true })
	end
	-- heavy items: spread out, away from stations
	for i = 1, def.heavy do
		for _ = 1, 60 do
			local x = lrng:NextNumber(-def.W / 2 + 14, def.W / 2 - 14)
			local z = lrng:NextNumber(-def.D / 2 + 14, def.D / 2 - 14)
			if clearOf(x, z, 17) then
				table.insert(items, { type = HEAVY_POOL[((i - 1) % #HEAVY_POOL) + 1], x = x, z = z,
					ry = lrng:NextNumber(0, 6.28), hidden = false })
				break
			end
		end
	end
	-- the rest: clustered litter (wind piles) + uniform scatter
	local clusters = {}
	for i = 1, math.max(6, math.floor(def.count / 26)) do
		table.insert(clusters, { lrng:NextNumber(-def.W / 2 + 16, def.W / 2 - 16),
			lrng:NextNumber(-def.D / 2 + 16, def.D / 2 - 16) })
	end
	local guard = 0
	while #items < def.count and guard < def.count * 40 do
		guard += 1
		local x, z
		if lrng:NextNumber() < 0.55 then
			local cl = clusters[lrng:NextInteger(1, #clusters)]
			x = cl[1] + (lrng:NextNumber() + lrng:NextNumber() - 1) * 13
			z = cl[2] + (lrng:NextNumber() + lrng:NextNumber() - 1) * 13
		else
			x = lrng:NextNumber(-def.W / 2 + 9, def.W / 2 - 9)
			z = lrng:NextNumber(-def.D / 2 + 9, def.D / 2 - 9)
		end
		x = math.clamp(x, -def.W / 2 + 7, def.W / 2 - 7)
		z = math.clamp(z, -def.D / 2 + 7, def.D / 2 - 7)
		if clearOf(x, z, 2.6) then
			table.insert(items, { type = rollType(), x = x, z = z, ry = lrng:NextNumber(0, 6.28), hidden = false })
		end
	end
	return items
end
---------------------------------------------------------------- SITE INSTANCE
local slotUsed = {}
local function allocSlot()
	for i = 1, 32 do if not slotUsed[i] then slotUsed[i] = true; return i end end
	return nil
end
local function slotCenter(slot)
	local col = (slot - 1) % 6; local row = math.floor((slot - 1) / 6)
	return 4000 + col * 900, 4000 + row * 900
end
local function buildSite(player, def, saved)
	local slot = allocSlot()
	if not slot then return nil end
	local ox, oz = slotCenter(slot)
	local folder = model(world, "Site_" .. slot .. "_" .. def.id)
	hideSpots = {}; avoidZones = {}
	setOff(ox, oz)
	local ok, err = pcall(SITE_BUILDERS[def.id], folder, def.W, def.D)
	if not ok then warn("site build failed " .. def.id .. ": " .. tostring(err)) end
	disc(folder, 11, 0.3, def.spawn[1], 0.42, def.spawn[2], C.concreteDark, Enum.Material.Concrete, { shadow = false, name = "ArrivalPad" })
	disc(folder, 8.4, 0.34, def.spawn[1], 0.44, def.spawn[2], C.depotGreen, Enum.Material.Concrete, { shadow = false, name = "ArrivalRing" })
	disc(folder, 5.6, 0.38, def.spawn[1], 0.46, def.spawn[2], C.depotCream, Enum.Material.Concrete, { shadow = false, name = "ArrivalCore" })
	for _, co in ipairs({ { -6.5, -6.5 }, { 6.5, -6.5 }, { -6.5, 6.5 }, { 6.5, 6.5 } }) do cone(folder, def.spawn[1] + co[1], def.spawn[2] + co[2], 0.36) end
	-- Round 6 detail wave D (arrival pad was three flat discs):
	-- category disc ring + welcome strip + pennant line to the exit.
	for i, cat in ipairs(CATEGORIES) do
		local a = (i - 1) / 4 * math.pi * 2 + 0.4
		disc(folder, 2.5, 0.4, def.spawn[1] + math.cos(a) * 7.6, 0.48,
			def.spawn[2] + math.sin(a) * 7.6, CAT_INFO[cat].color,
			Enum.Material.SmoothPlastic, { shadow = false, name = "ArrivalCatDisc_" .. cat })
		disc(folder, 1.15, 0.46, def.spawn[1] + math.cos(a) * 7.6, 0.5,
			def.spawn[2] + math.sin(a) * 7.6, C.white,
			Enum.Material.SmoothPlastic, { shadow = false })
	end
	box(folder, 9.5, 0.3, 2.4, def.spawn[1], 0.5, def.spawn[2] + 5.6,
		C.depotGreen, Enum.Material.Fabric, { shadow = false, name = "ArrivalWelcomeMat" })
	for i = -2, 2 do
		box(folder, 1.15, 0.34, 2.0, def.spawn[1] + i * 1.9, 0.52, def.spawn[2] + 5.6,
			C.depotCream, Enum.Material.Fabric, { shadow = false })
	end
	-- wave 4 arrival framing (eye renders): signs were 6 studs ahead and
	-- filled the whole first view. Now face-aware, 17 ahead, spread to the
	-- frame edges, tutorial smaller -- the site itself is the first read.
	local face = def.face or { 0, -1 }
	local perp = { -face[2], face[1] }
	local spread = def.signSpread or 19
	local signRy = math.atan2(-face[1], -face[2]) -- viewer side back toward spawn
	local function arrivalAt(ahead, side)
		return def.spawn[1] + face[1] * ahead + perp[1] * side,
			def.spawn[2] + face[2] * ahead + perp[2] * side
	end
	local ssx, ssz = arrivalAt(17, spread)
	siteSign(folder, ssx, ssz, signRy, def.title, def.sub)
	local tsx, tsz = arrivalAt(17, -spread)
	sign(folder, 16, 4.6, tsx, 6.8, tsz, signRy,
		"CLICK trash to grab it\nCLICK the right bin to sort it", C.depotGreen, C.white, { double = true })
	local exx, exz = arrivalAt(-6, 0)
	local exitAnchor = box(folder, 2, 2, 2, exx, 4, exz, C.white,
		Enum.Material.SmoothPlastic, { transp = 1, shadow = false, query = false, name = "SiteExitAnchor" })
	prompt(exitAnchor, "Return to depot (progress saved)", "Crew exit", 14, function(p)
		-- any crew member may leave (co-op partner detaches, owner
		-- leaving promotes the partner); strangers are ignored
		local d = playerData[p]
		if d and d.site and d.site.folder == folder and leaveSite then
			toast(p, "Progress saved. The site will be waiting.")
			leaveSite(p, false)
		end
	end, 0.6)
	sign(folder, 12, 3.4, exx, 7.6, exz, math.atan2(face[1], face[2]), "CREW EXIT", C.redMuted, C.white, { double = true })
	local e1x, e1z = arrivalAt(-6, -5); local e2x, e2z = arrivalAt(-6, 5)
	post(folder, 8.6, 0.7, e1x, 4.3, e1z, C.steelDark, Enum.Material.Metal, { collide = true })
	post(folder, 8.6, 0.7, e2x, 4.3, e2z, C.steelDark, Enum.Material.Metal, { collide = true })
	local bins = {}
	for _, st in ipairs(def.stations) do
		for _, b in ipairs(sortingStation(folder, st[1], st[2], st[3])) do table.insert(bins, b) end
	end
	-- compactor truck finale (big) / parked crew truck (quick flavour)
	local truck, mouth, ram, lever
	if def.truck then
		truck, mouth, ram = CONFIG.hybridTruck(folder, def.truck[1], def.truck[2], def.truck[3], 0.36, "CITY CLEANUP")
		avoid(def.truck[1], def.truck[2], 20)
		local lx, lz = def.truck[1] + 9, def.truck[2] - 12
		post(folder, 4.2, 0.7, lx, 2.1, lz, C.steelDark, Enum.Material.Metal, { collide = true, name = "CompactorLeverPost" })
		lever = ball(folder, 1.15, 1.15, 1.15, lx, 4.7, lz, C.redMuted, Enum.Material.SmoothPlastic, { name = "CompactorLever" })
		cyl(folder, 2.4, 0.3, lx, 3.9, lz, C.steel, Enum.Material.Metal, { rz = math.rad(55) })
		sign(folder, 15, 3.6, lx, 7.4, lz, math.pi, "COMPACTOR", C.amber, C.iron, { double = true })
	end
	local layout = generateLayout(def)
	local collected = {}
	if saved and saved.collected then for _, idx in ipairs(saved.collected) do collected[idx] = true end end
	local trashFolder = model(folder, "Trash")
	local items = {}
	local partBefore = #folder:GetDescendants()
	for i, spec in ipairs(layout) do
		local tdef = TRASH_TYPES[spec.type]
		local m = model(trashFolder, "Trash_" .. i .. "_" .. spec.type)
		m:SetAttribute("Index", i); m:SetAttribute("Type", spec.type)
		m:SetAttribute("Category", tdef.cat); m:SetAttribute("Heavy", tdef.heavy)
		m:SetAttribute("Hidden", spec.hidden)
		local L = itemFrame(spec.x, spec.z, spec.ry)
		tdef.build(m, L, spec.ry)
		box(m, 5.5, 4.5, 5.5, spec.x, 2.0, spec.z, C.cream, Enum.Material.SmoothPlastic, { transp = 1, shadow = false, collide = false, name = "ClickHitbox" }) -- click-fix large invisible target
		if spec.hidden then -- faint glint so a careful eye can spot it
			ball(m, 0.42, 0.42, 0.42, spec.x, 1.7, spec.z, Color3.fromRGB(245, 238, 200),
				Enum.Material.Glass, { transp = 0.35, shadow = false, name = "Glint" })
		end
		local entry = { index = i, type = spec.type, cat = tdef.cat, heavy = tdef.heavy,
			metal = tdef.metal, small = tdef.small, hidden = spec.hidden, model = m,
			x = spec.x + ox, z = spec.z + oz, lx = spec.x, lz = spec.z, ry = spec.ry,
			state = collected[i] and "gone" or "ground" }
		if collected[i] then m:Destroy() end
		items[i] = entry
	end
	setOff(0, 0)
	local site = { player = player, members = { [player] = true },
		def = def, slot = slot, ox = ox, oz = oz, folder = folder,
		items = items, bins = bins, total = #layout, truck = truck, mouth = mouth, ram = ram,
		lever = lever, finaleLoads = {}, finaleSpawned = false,
		correct = saved and saved.correct or 0, attempts = saved and saved.attempts or 0,
		finaleDone = saved and saved.finaleDone or 0, startedAt = os.clock() }
	local gone = 0
	for _, e in ipairs(items) do if e.state == "gone" then gone += 1 end end
	-- golden find: one glinting item per CONTRACT pays +25 when sorted.
	-- Wave 3 exploit fix: the index + claimed flag persist in the save.
	-- Before, leaving/rejoining re-rolled a fresh golden item every time
	-- (sort golden -> leave -> rejoin -> new golden = repeat +25 farm).
	site.goldenIndex = nil
	site.goldenClaimed = saved and saved.goldenClaimed == true or false
	if not site.goldenClaimed then
		local cand = saved and saved.goldenIndex and items[saved.goldenIndex] or nil
		if not (cand and cand.state == "ground" and not cand.heavy) then
			cand = nil
			if not (saved and saved.goldenIndex) then -- fresh contract only: pick once
				for _ = 1, 40 do local c2 = items[rng:NextInteger(1, #items)]
					if c2 and c2.state == "ground" and not c2.heavy then cand = c2 break end end
			end
		end
		if cand then site.goldenIndex = cand.index
			setOff(ox, oz); disc(cand.model, 2.6, 0.16, cand.lx, 0.5, cand.lz, Color3.fromRGB(245, 205, 90), Enum.Material.Neon, { shadow = false, name = "GoldenRing" }); setOff(0, 0)
		end
	end
	site.collectedCount = gone
	if def.tier == "big" and site.finaleDone >= CONFIG.FinaleLoads then site.finaleSpawned = true end
	site.crushed = saved and saved.crushed == true or false
	if site.crushed and site.mouth then -- bale already crushed before leaving: show it
		setOff(ox, oz)
		local mp = site.mouth.Position
		box(folder, 7.5, 4.2, 5.5, mp.X - ox, 3.4, mp.Z - oz, Color3.fromRGB(150, 148, 140),
			Enum.Material.Metal, { collide = true, name = "CrushedBale" })
		setOff(0, 0)
	end
	if site.lever and site.finaleDone >= CONFIG.FinaleLoads and not site.crushed then
		site.lever.Material = Enum.Material.Neon -- lever glows when the hopper is full
	end
	local parts = 0
	for _, d in ipairs(folder:GetDescendants()) do if d:IsA("BasePart") then parts += 1 end end
	print(string.format("SITESTATS %s slot=%d parts=%d trash=%d collected=%d pct=%.2f",
		def.id, slot, parts, site.total, gone, site.total > 0 and gone / site.total * 100 or 0))
	-- site host NPC by the sign
	setOff(ox, oz)
	local hface = def.face or { 0, -1 }
	local host = npc(folder, def.spawn[1] + hface[1] * 3 - hface[2] * 8, def.spawn[2] + hface[2] * 3 + hface[1] * 8, math.atan2(-hface[1], -hface[2]), C.depotGreen, C.iron,
		Color3.fromRGB(196, 150, 116), "hard")
	host.site = site
	setOff(0, 0)
	return site
end
local function teardownSite(site)
	slotUsed[site.slot] = nil
	for i = #npcs, 1, -1 do if npcs[i].site == site then table.remove(npcs, i) end end
	site.folder:Destroy()
end
local function sitePct(site)
	return site.total > 0 and site.collectedCount / site.total * 100 or 0
end
local function spawnFinaleLoads(site)
	if site.finaleSpawned then return end
	site.finaleSpawned = true
	local def = site.def
	local trashFolder = site.folder:FindFirstChild("Trash")
	setOff(site.ox, site.oz)
	local base = def.stations[1]
	for i = 1, CONFIG.FinaleLoads - site.finaleDone do
		local lx = base[1] - 18 + (i - 1) * 5.2
		local lz = base[2] + (base[3] == 0 and 13 or -13)
		local m = model(trashFolder, "FinaleLoad_" .. i)
		m:SetAttribute("Finale", true)
		TRASH_TYPES.bagged_load.build(m, itemFrame(lx, lz, i * 0.7), i * 0.7)
		table.insert(site.finaleLoads, { index = 10000 + i, type = "bagged_load", cat = "compactor",
			heavy = false, metal = false, small = false, hidden = false, model = m,
			x = lx + site.ox, z = lz + site.oz, lx = lx, lz = lz, ry = i * 0.7, state = "ground", finale = true })
	end
	setOff(0, 0)
	for _, m in ipairs(siteMembers(site)) do
		toast(m, "Compactor truck is ready! Load the bagged piles into the hopper, then pull the red lever.")
	end
	coopRelay(site, "finaleReady", nil, site.player)
	hostSay(site, "finale")
end

---------------------------------------------------------------- PLAYER DATA
local store = nil
pcall(function() store = DataStoreService:GetDataStore(CONFIG.DataStoreName) end)
local SEEN_KEYS = { welcome = true, firstJob = true, firstGrab = true, firstSort = true,
	firstWrong = true, firstFinish = true, firstHeavy = true, firstFinale = true }
local function defaultContracts()
	return { dailyDay = -1, dailyJobs = 0, dailyClaimed = false,
		weeklyWeek = -1, weeklyJobs = 0, weeklyClaimed = false }
end

-- WORKB workers: hire/fire/assign stat-card crew. Bounded passive net
-- (payback ~4h, well under active play); wage shown, net = earn - wage,
-- best-role assignment +25 pct. Server-authoritative, persisted.
WORKERS = { -- global: register budget
	{ id = "w1", name = "Dee the Sorter", stars = 2, speed = 55, skill = 48, stamina = 70,
		cost = 2000, wage = 18, earn = 26, best = "Sorting" },
	{ id = "w2", name = "Ray the Hauler", stars = 3, speed = 72, skill = 78, stamina = 64,
		cost = 6000, wage = 42, earn = 64, best = "Hauling" },
	{ id = "w3", name = "Vera the Spotter", stars = 5, speed = 90, skill = 94, stamina = 88,
		cost = 18000, wage = 110, earn = 175, best = "Spotting" },
}
WORKER_ROLES = { "Sorting", "Hauling", "Spotting" }
function workerNet(def, role)
	local earn = def.earn * (role == def.best and 1.25 or 1)
	return math.floor(earn + 0.5) - def.wage
end
function sanitizeWorkers(raw)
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
	return { coins = 60, level = 1, xp = 0, upgrades = {}, saved = {}, totalSorted = 0, jobsDone = 0, -- crewB starter coins: Longer Grabber (50) buyable in first minute
		catSorted = { recycle = 0, trash = 0, compost = 0, hazard = 0 }, goldenFinds = 0,
		soundVol = 0.8, soundMuted = false, textScale = 1, reducedFx = false, highContrast = false,
		reducedMotion = false, promptDisplay = "both",
		detailLevel = "medium", seen = {},
		prestige = 0, contracts = defaultContracts(),
		seasonal = { id = "", jobs = 0, claimed = false }, workers = {} }
end
-- Wave 3 save fuzz hardening: a corrupt/old/huge/NaN save must degrade to
-- sane values, never crash or grant absurd state. Old-version tables are
-- migrated field-by-field instead of wiped; non-tables become fresh saves.
local function cleanNum(v, default, lo, hi)
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return default end
	return math.clamp(v, lo, hi)
end
local function cleanInt(v, default, lo, hi) return math.floor(cleanNum(v, default, lo, hi)) end
local function sanitizeSave(saved)
	local d = defaultData()
	if type(saved) ~= "table" then return d end
	d.coins = cleanInt(saved.coins, 0, 0, 1000000000)
	d.level = cleanInt(saved.level, 1, 1, 200)
	d.xp = cleanNum(saved.xp, 0, 0, xpForNext(d.level) - 1)
	d.totalSorted = cleanInt(saved.totalSorted, 0, 0, 10000000)
	d.jobsDone = cleanInt(saved.jobsDone, 0, 0, 1000000)
	d.soundVol = cleanNum(saved.soundVol, 0.8, 0, 1)
	d.soundMuted = saved.soundMuted == true
	d.textScale = cleanNum(saved.textScale, 1, 0.85, 1.5)
	d.reducedFx = saved.reducedFx == true
	d.highContrast = saved.highContrast == true
	d.reducedMotion = saved.reducedMotion == true
	d.promptDisplay = (saved.promptDisplay == "key" or saved.promptDisplay == "tap")
		and saved.promptDisplay or "both"
	d.goldenFinds = cleanInt(saved.goldenFinds, 0, 0, 100000)
	if type(saved.catSorted) == "table" then
		for _, cat in ipairs(CATEGORIES) do
			d.catSorted[cat] = cleanInt(saved.catSorted[cat], 0, 0, 10000000)
		end
	end
	d.detailLevel = (saved.detailLevel == "low" or saved.detailLevel == "high") and saved.detailLevel or "medium"
	if type(saved.upgrades) == "table" then
		for id, u in pairs(UPGRADES) do
			local tier = cleanInt(saved.upgrades[id], 0, 0, #u.prices)
			if tier > 0 then d.upgrades[id] = tier end
		end
	end
	if type(saved.seen) == "table" then
		for k in pairs(SEEN_KEYS) do if saved.seen[k] == true then d.seen[k] = true end end
	end
	-- Round 6 progression fuzz: prestige/contracts/seasonal sanitize
	-- field-by-field; corrupt values degrade, never mint bonuses.
	d.workers = sanitizeWorkers(saved.workers)
	d.prestige = cleanInt(saved.prestige, 0, 0, CONFIG.Progression.PrestigeMax)
	if type(saved.contracts) == "table" then
		local c = saved.contracts
		d.contracts = {
			dailyDay = cleanInt(c.dailyDay, -1, -1, 1000000),
			dailyJobs = cleanInt(c.dailyJobs, 0, 0, 1000),
			dailyClaimed = c.dailyClaimed == true,
			weeklyWeek = cleanInt(c.weeklyWeek, -1, -1, 1000000),
			weeklyJobs = cleanInt(c.weeklyJobs, 0, 0, 1000),
			weeklyClaimed = c.weeklyClaimed == true }
	end
	if type(saved.seasonal) == "table" then
		d.seasonal = {
			id = (type(saved.seasonal.id) == "string"
				and #saved.seasonal.id <= 48) and saved.seasonal.id or "",
			jobs = cleanInt(saved.seasonal.jobs, 0, 0, 1000),
			claimed = saved.seasonal.claimed == true }
	end
	if type(saved.saved) == "table" then
		for _, def in ipairs(JOB_DEFS) do
			local sv = saved.saved[def.id]
			if type(sv) == "table" then
				local collected, seenIdx = {}, {}
				if type(sv.collected) == "table" then
					for _, idx in ipairs(sv.collected) do
						-- reject out-of-range indices outright (clamping 999 -> last item would invent progress)
						local i = (type(idx) == "number" and idx == idx and idx >= 1 and idx <= def.count)
							and math.floor(idx) or 0
						if i >= 1 and not seenIdx[i] then seenIdx[i] = true; table.insert(collected, i) end
						if #collected >= def.count then break end
					end
				end
				local attempts = cleanInt(sv.attempts, 0, 0, 100000)
				d.saved[def.id] = { collected = collected,
					correct = math.min(cleanInt(sv.correct, 0, 0, 100000), attempts),
					attempts = attempts,
					finaleDone = (type(sv.finaleDone) == "number" and sv.finaleDone >= 0
						and sv.finaleDone <= CONFIG.FinaleLoads) and math.floor(sv.finaleDone) or 0,
					crushed = sv.crushed == true,
					goldenIndex = (type(sv.goldenIndex) == "number" and sv.goldenIndex >= 1
						and sv.goldenIndex <= def.count) and math.floor(sv.goldenIndex) or nil,
					goldenClaimed = sv.goldenClaimed == true }
			end
		end
	end
	return d
end
local function loadData(player)
	local d = defaultData()
	if store then
		local ok, saved = pcall(function() return store:GetAsync("p_" .. player.UserId) end)
		if ok then d = sanitizeSave(saved) end
	end
	d.carried = nil; d.site = nil; d.lastGrab = 0; d.dirty = false; d.streak = 0
	playerData[player] = d
	return d
end
local saveData -- fwd (defined below)
-- once-only onboarding hints: mark + persist, returns true first time
local function markSeen(player, key)
	local d = playerData[player]
	if not d or d.seen[key] then return false end
	d.seen[key] = true
	saveData(player)
	return true
end
saveData = function(player)
	local d = playerData[player]
	if not d or not store then return end
	-- fold live site progress into saved before writing (co-op: only
	-- the site owner folds shared progress; a partner's own saved
	-- copy for this route is stashed on join and restored on leave)
	if d.site and d.site.player == player then
		local idx = {}
		for _, e in ipairs(d.site.items) do if e.state == "gone" then table.insert(idx, e.index) end end
		d.saved[d.site.def.id] = { collected = idx, correct = d.site.correct,
			attempts = d.site.attempts, finaleDone = d.site.finaleDone, crushed = d.site.crushed == true,
			goldenIndex = d.site.goldenIndex, goldenClaimed = d.site.goldenClaimed == true }
	end
	local payload = { version = CONFIG.SaveVersion, coins = d.coins, level = d.level, xp = d.xp,
		upgrades = d.upgrades, saved = d.saved, totalSorted = d.totalSorted, jobsDone = d.jobsDone,
		soundVol = d.soundVol, soundMuted = d.soundMuted, textScale = d.textScale,
		reducedFx = d.reducedFx, highContrast = d.highContrast,
		reducedMotion = d.reducedMotion, promptDisplay = d.promptDisplay,
		catSorted = d.catSorted, goldenFinds = d.goldenFinds or 0,
		detailLevel = d.detailLevel, seen = d.seen,
		prestige = d.prestige or 0, contracts = d.contracts, seasonal = d.seasonal, workers = d.workers }
	pcall(function() store:SetAsync("p_" .. player.UserId, payload) end)
	d.dirty = false
end
toast = function(player, msg) R.Toast:FireClient(player, msg) end
local function upVal(d, id)
	local tier = d.upgrades[id] or 0
	return UPGRADES[id].values[tier], tier
end
local function hrpOf(player)
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end
local function teleport(player, pos)
	local hrp = hrpOf(player)
	if hrp then hrp.CFrame = CFrame.new(pos) end
end
local function applySpeed(player)
	local d = playerData[player]; if not d then return end
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local speed = upVal(d, "boots")
	if d.carried and d.carried.heavy then
		speed *= upVal(d, "strength")
	elseif d.carried then
		speed *= 0.94
	end
	hum.WalkSpeed = speed
end
vehicle.restoreSpeed = applySpeed
vehicle.sendState = function(player) if sendState then sendState(player) end end
---------------------------------------------------------------- PROGRESSION (round 6)
-- Prestige (rebirth): level gate, resets level/XP only, permanent
-- +2% finish pay per prestige (cap 10). Contracts: daily 3 jobs
-- +300 / weekly 12 jobs +1500, UTC periods, once per period.
-- Seasonal Park Cleanup Day: framework only, flag OFF by default;
-- when enabled, 10 jobs in the season pays +2000 once.
local CONTRACTS = { dailyNeed = 3, dailyReward = 300,
	weeklyNeed = 12, weeklyReward = 1500,
	seasonalNeed = 10, seasonalReward = 2000 }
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
	if CONFIG.Progression.SeasonalEnabled
			and d.seasonal.id ~= CONFIG.Progression.SeasonalName then
		d.seasonal = { id = CONFIG.Progression.SeasonalName, jobs = 0, claimed = false }
	end
end
local function prestigeMult(d)
	if not CONFIG.Progression.PrestigeEnabled then return 1 end
	return 1 + math.min(d.prestige or 0, CONFIG.Progression.PrestigeMax)
		* CONFIG.Progression.PrestigePayPer
end
-- Round 8 achievements/collections: pure display derived from
-- existing lifetime stats + per-category counts. No coins, no XP:
-- unlocking can never be farmed for economy.
local ACHIEVEMENTS = {
	{ id = "first_route", name = "First Route", desc = "Finish 1 route", goal = 1,
		prog = function(d) return d.jobsDone or 0 end },
	{ id = "routes_10", name = "Crew Regular", desc = "Finish 10 routes", goal = 10,
		prog = function(d) return d.jobsDone or 0 end },
	{ id = "routes_50", name = "Route Legend", desc = "Finish 50 routes", goal = 50,
		prog = function(d) return d.jobsDone or 0 end },
	{ id = "sorted_100", name = "Sharp Eye", desc = "Sort 100 pieces", goal = 100,
		prog = function(d) return d.totalSorted or 0 end },
	{ id = "sorted_1000", name = "Depot Pro", desc = "Sort 1,000 pieces", goal = 1000,
		prog = function(d) return d.totalSorted or 0 end },
	{ id = "sorted_5000", name = "Clean City", desc = "Sort 5,000 pieces", goal = 5000,
		prog = function(d) return d.totalSorted or 0 end },
	{ id = "all_cats", name = "All Four Bins", desc = "25 sorted in every category", goal = 25,
		prog = function(d)
			local m = math.huge
			for _, cat in ipairs(CATEGORIES) do
				m = math.min(m, (d.catSorted and d.catSorted[cat]) or 0)
			end
			return m
		end },
	{ id = "golden_5", name = "Golden Finder", desc = "Find 5 golden pieces", goal = 5,
		prog = function(d) return d.goldenFinds or 0 end },
	{ id = "level_10", name = "Seasoned Sorter", desc = "Reach level 10", goal = 10,
		prog = function(d) return d.level or 1 end },
	{ id = "prestige_1", name = "Depot Legend", desc = "Prestige once", goal = 1,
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
	for _, cat in ipairs(CATEGORIES) do
		table.insert(collections, { id = cat, name = catTag(cat),
			count = (d.catSorted and d.catSorted[cat]) or 0 })
	end
	table.insert(collections, { id = "golden", name = "Golden finds",
		count = d.goldenFinds or 0 })
	return { list = list, unlocked = unlocked, total = #ACHIEVEMENTS,
		collections = collections }
end
-- one toast per newly-unlocked achievement per session (runtime set
-- seeded on first check so old unlocks never re-toast on join)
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
local function progressionState(d)
	ensureContracts(d)
	return {
		prestige = d.prestige or 0, prestigeMax = CONFIG.Progression.PrestigeMax,
		prestigeLevel = CONFIG.Progression.PrestigeLevel,
		prestigePayPct = math.floor((prestigeMult(d) - 1) * 100 + 0.5),
		canPrestige = CONFIG.Progression.PrestigeEnabled
			and d.level >= CONFIG.Progression.PrestigeLevel
			and (d.prestige or 0) < CONFIG.Progression.PrestigeMax
			and not d.site,
		daily = { jobs = d.contracts.dailyJobs, need = CONTRACTS.dailyNeed,
			reward = CONTRACTS.dailyReward, claimed = d.contracts.dailyClaimed },
		weekly = { jobs = d.contracts.weeklyJobs, need = CONTRACTS.weeklyNeed,
			reward = CONTRACTS.weeklyReward, claimed = d.contracts.weeklyClaimed },
		seasonal = { enabled = CONFIG.Progression.SeasonalEnabled,
			name = CONFIG.Progression.SeasonalName,
			jobs = d.seasonal.jobs, need = CONTRACTS.seasonalNeed,
			reward = CONTRACTS.seasonalReward, claimed = d.seasonal.claimed },
	}
end
-- Called once per finished job per crew member. Claims are one-shot
-- per period (claimed flag set before coins move: no double-pay).
local function recordContractJob(player)
	local d = playerData[player]
	if not d or not CONFIG.Progression.ContractsEnabled then return 0 end
	ensureContracts(d)
	local bonus = 0
	d.contracts.dailyJobs += 1
	d.contracts.weeklyJobs += 1
	if not d.contracts.dailyClaimed
			and d.contracts.dailyJobs >= CONTRACTS.dailyNeed then
		d.contracts.dailyClaimed = true
		bonus += CONTRACTS.dailyReward
		toast(player, string.format("DAILY CONTRACT DONE: %d routes today (+%d coins).",
			CONTRACTS.dailyNeed, CONTRACTS.dailyReward))
	end
	if not d.contracts.weeklyClaimed
			and d.contracts.weeklyJobs >= CONTRACTS.weeklyNeed then
		d.contracts.weeklyClaimed = true
		bonus += CONTRACTS.weeklyReward
		toast(player, string.format("WEEKLY CONTRACT DONE: %d routes this week (+%d coins).",
			CONTRACTS.weeklyNeed, CONTRACTS.weeklyReward))
	end
	if CONFIG.Progression.SeasonalEnabled and not d.seasonal.claimed then
		d.seasonal.jobs += 1
		if d.seasonal.jobs >= CONTRACTS.seasonalNeed then
			d.seasonal.claimed = true
			bonus += CONTRACTS.seasonalReward
			toast(player, string.format("%s COMPLETE: %d routes (+%d coins)!",
				string.upper(CONFIG.Progression.SeasonalName),
				CONTRACTS.seasonalNeed, CONTRACTS.seasonalReward))
		end
	end
	if bonus > 0 then d.coins += bonus end
	return bonus
end
---------------------------------------------------------------- GRABBER TOOL
-- visible claw on a pole, rebuilt per character; prongs open/close.
local function buildClaw(player)
	local ch = player.Character; if not ch then return end
	local old = ch:FindFirstChild("GrabberClaw"); if old then old:Destroy() end
	local d = playerData[player]
	local g = model(ch, "GrabberClaw")
	local hrp = hrpOf(player)
	local base = hrp and hrp.Position or V(0, 3, 0)
	local function part(sx, sy, sz, off, color, mat, shape)
		local p = Instance.new("Part"); p.Name = "ClawPart"; p.Size = V(sx, sy, sz)
		if shape then p.Shape = Enum.PartType[shape] end
		p.Color = color; p.Material = mat; p.Anchored = false; p.CanCollide = false
		p.CanQuery = false; p.CanTouch = false; p.CastShadow = true
		p.CFrame = CFrame.new(base + off); p.Parent = g
		local weld = Instance.new("WeldConstraint"); weld.Part0 = hrp; weld.Part1 = p; weld.Parent = p
		return p
	end
	-- angled pole from right hand forward-down, grip, trigger, claw head
	local pole = part(0.3, 0.3, 5.6, V(1.7, -0.4, -2.6), C.steel, Enum.Material.Metal, "Cylinder")
	pole.CFrame = CFrame.new(base + V(1.7, -0.4, -2.6)) * CFrame.Angles(math.rad(78), 0, 0)
	local gripPart = part(0.55, 1.7, 0.7, V(1.7, 0.75, 0.35), C.iron, Enum.Material.Rubber); gripPart.Name = "GrabberGrip"
	part(0.34, 0.34, 2.4, V(0.85, 0.75, 0.35), C.iron, Enum.Material.Rubber).Name = "WristStrap" -- tool-fix: grip reaches toward hand, not floating
	part(0.3, 0.9, 0.35, V(1.7, 0.15, -0.25), C.redMuted, Enum.Material.SmoothPlastic)
	local polishTier = d and (d.upgrades.polish or 0) or 0
	local clawCol = polishTier > 0 and Color3.fromRGB(212 + polishTier * 8, 168 + polishTier * 10, 60) or C.redMuted
	local clawHead = part(1.05, 0.8, 1.15, V(1.7, -1.55, -5.15), clawCol, Enum.Material.Metal); clawHead.Name = "ClawHead"
	local tip = Instance.new("Attachment"); tip.Name = "ToolTip"; tip.Position = V(0, -1.05, -2.45); tip.Parent = clawHead -- grab point between prong tips
	for _, sx in ipairs({ -0.62, 0.62 }) do -- hinge discs the prongs pivot on
		local hinge = part(0.24, 0.85, 0.85, V(1.7 + sx, -1.72, -5.6), C.steelDark, Enum.Material.Metal, "Cylinder")
		hinge.CFrame = CFrame.new(base + V(1.7 + sx, -1.72, -5.6)) * CFrame.Angles(0, 0, math.rad(90))
	end
	for i = 0, 2 do -- grip ridges on the handle
		part(0.62, 0.16, 0.78, V(1.7, 0.28 + i * 0.42, 0.35), C.iron, Enum.Material.Rubber)
	end
	if d and (d.upgrades.magnet or 0) > 0 then
		local mag = part(1.35, 0.42, 1.35, V(1.7, -1.05, -5.15), Color3.fromRGB(90, 100, 130), Enum.Material.Metal, "Cylinder")
		mag.CFrame = CFrame.new(base + V(1.7, -1.05, -5.15)) * CFrame.Angles(0, 0, math.rad(90))
	end
	for _, sx in ipairs({ -0.42, 0.42 }) do -- curved prongs: 3 segments each
		local p1 = part(0.24, 0.24, 1.5, V(1.7 + sx, -1.75, -6.15), C.steelDark, Enum.Material.Metal)
		p1.CFrame = CFrame.new(base + V(1.7 + sx, -1.75, -6.15)) * CFrame.Angles(math.rad(18), sx * 0.5, 0)
		local p2 = part(0.2, 0.2, 1.25, V(1.7 + sx * 0.72, -2.2, -7.15), C.steelDark, Enum.Material.Metal)
		p2.CFrame = CFrame.new(base + V(1.7 + sx * 0.72, -2.2, -7.15)) * CFrame.Angles(math.rad(-32), -sx * 0.4, 0)
		part(0.34, 0.3, 0.5, V(1.7 + sx * 0.5, -2.62, -7.55), C.iron, Enum.Material.Rubber)
	end
	return g
end
local function moveModelTo(entry, pos, ry)
	-- translate every part of the trash model so its origin sits at pos
	local dx, dy, dz = pos.X - entry.x, pos.Y - (entry.y or 0), pos.Z - entry.z
	for _, p in ipairs(entry.model:GetDescendants()) do
		if p:IsA("BasePart") then p.CFrame = p.CFrame + V(dx, dy, dz) end
	end
	entry.x += dx; entry.z += dz; entry.y = pos.Y
end
---------------------------------------------------------------- STATE
sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local d = playerData[player]; if not d then return end
	if not d.achToasted then maybeAchievementToast(player) end -- seed unlocks
	local jobs = {}
	for _, def in ipairs(JOB_DEFS) do
		if JOBS[def.id] then
			local sv = d.saved[def.id]
			local savedPct = nil
			if sv and sv.collected then savedPct = #sv.collected / def.count * 100 end
			if d.site and d.site.def.id == def.id then savedPct = sitePct(d.site) end
			table.insert(jobs, { id = def.id, title = def.title, sub = def.sub, tier = def.tier,
				pay = def.pay, level = def.level, count = def.count, savedPct = savedPct,
				bigFull = def.tier == "big" and bigSiteCount() >= CONFIG.MaxConcurrentBigSites,
				pos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z } })
		end
	end
	local ups = {}
	for id, u in pairs(UPGRADES) do
		local tier = d.upgrades[id] or 0
		ups[id] = { label = u.label, blurb = u.blurb, tier = tier, maxTier = #u.prices,
			price = u.prices[tier + 1], value = u.values[tier], nextValue = u.values[tier + 1] }
	end
	local job = nil
	if d.site then
		local s = d.site
		local remaining = {}
		for _, cat in ipairs(CATEGORIES) do remaining[cat] = 0 end
		for _, e in ipairs(s.items) do
			if e.state == "ground" then remaining[e.cat] += 1 end
		end
		local binPos = {}
		for _, b in ipairs(s.bins) do table.insert(binPos, { cat = b.cat, x = b.x + s.ox, z = b.z + s.oz }) end
		-- finale trail target: carrying a bagged load (cat "compactor")
		-- matched no bin, so chevrons vanished exactly when the hopper
		-- became the objective. Mouth pos is already world coords.
		if s.finaleSpawned and s.mouth then
			table.insert(binPos, { cat = "compactor", x = s.mouth.Position.X, z = s.mouth.Position.Z })
		end
		job = { id = s.def.id, title = s.def.title, tier = s.def.tier, pct = sitePct(s), bins = binPos,
			collected = s.collectedCount, total = s.total, remaining = remaining,
			accuracy = s.attempts > 0 and (s.correct / s.attempts * 100) or 100,
			attempts = s.attempts, correct = s.correct,
			finaleAt = CONFIG.FinaleAtPct, finaleSpawned = s.finaleSpawned,
			finaleDone = s.finaleDone, finaleTotal = CONFIG.FinaleLoads,
			finaleCrushed = s.crushed == true,
			finishMin = CONFIG.FinishMinPct,
			pos = { x = s.ox + s.def.spawn[1], z = s.oz + s.def.spawn[2] } }
	end
	local coopState = nil
	if coopEnabled() then
		local members, pending, outgoing, roster = {}, nil, nil, {}
		if d.site then
			for _, m in ipairs(siteMembers(d.site)) do table.insert(members, m.Name) end
		end
		local inv = coopInvites[player]
		if inv and os.clock() < inv.expires then
			pending = { from = inv.from.Name, jobTitle = inv.site.def.title,
				expiresIn = math.max(0, math.ceil(inv.expires - os.clock())) }
		end
		for target, oinv in pairs(coopInvites) do
			if oinv.from == player and os.clock() < oinv.expires then
				outgoing = { to = target.Name,
					expiresIn = math.max(0, math.ceil(oinv.expires - os.clock())) }
			end
		end
		-- round 7 roster for the picker: every other player with an
		-- eligibility reason, so the UI never invites blind.
		if d.site and d.site.player == player then
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= player then
					local pd = playerData[p]
					local status, eligible = "at the depot", true
					if not pd then status, eligible = "joining...", false
					elseif pd.site then status, eligible = "on a route", false
					elseif pd.level < d.site.def.level then
						status, eligible = "needs Lv " .. d.site.def.level, false
					elseif coopInvites[p] and os.clock() < coopInvites[p].expires then
						status, eligible = "invite pending", false
					elseif coopDeclines[p] and (coopDeclines[p][player] or 0) > os.clock() then
						status, eligible = "declined - cooling down", false
					end
					table.insert(roster, { name = p.Name,
						level = pd and pd.level or 1, status = status, eligible = eligible })
				end
			end
			table.sort(roster, function(a, b) return a.name < b.name end)
		end
		local checksum = 0
		if d.site then
			for _, e in ipairs(d.site.items) do
				if e.state == "gone" then checksum += e.index end
			end
		end
		coopState = { enabled = true, paySplit = CONFIG.Coop.PaySplit,
			isOwner = d.site ~= nil and d.site.player == player,
			members = members, crew = #members, maxCrew = CONFIG.Coop.MaxCrew,
			pendingInvite = pending, outgoingInvite = outgoing, roster = roster,
			seq = d.site and d.site.coopSeq or 0,
			snapshotSeq = d.site and d.site.coopSnapshotSeq or 0,
			logSize = d.site and d.site.coopLog and #d.site.coopLog or 0,
			compactions = d.site and d.site.coopCompactions or 0,
			collectedChecksum = checksum }
	end
	local carried = nil
	if d.carried then
		carried = { label = TRASH_TYPES[d.carried.type].label, cat = d.carried.cat,
			heavy = d.carried.heavy, finale = d.carried.finale or false }
	end
	R.StateUpdate:FireClient(player, {
		version = "trash-v1", coins = d.coins, level = d.level, xp = d.xp, xpNext = xpForNext(d.level),
		location = d.site and "site" or "hub",
		site = d.site and { slot = d.site.slot, jobId = d.site.def.id } or nil,
		hubPos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z },
		shopPos = { x = HUB_SHOP.x, z = HUB_SHOP.z },
		jobs = jobs, upgrades = ups, job = job, carried = carried,
		scanner = upVal(d, "scanner"), magnet = upVal(d, "magnet"), reach = upVal(d, "reach"),
		walkSpeed = upVal(d, "boots") * (d.carried and (d.carried.heavy and upVal(d, "strength") or 0.94) or 1),
		jobsDone = d.jobsDone, totalSorted = d.totalSorted, streak = d.streak or 0, workers = d.workers,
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
		progression = progressionState(d),
		vehicle = vehicle.stateFor(player), coop = coopState,
		seen = d.seen,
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
			warn("[state-safety] Trash sendState failed, minimal state fallback: " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				R.StateUpdate:FireClient(player, { _minimal = true, coins = 0, level = 1, xp = 0, xpNext = 100, xpNeed = 100,
				jobs = (function() local ok, rows = pcall(function() local rows = {} for _, def in ipairs(JOB_DEFS) do rows[#rows+1] = { id = def.id, title = def.title, sub = def.sub, tier = def.tier, pay = def.pay, level = def.level, count = def.count, pos = { x = HUB_SPAWN.X, z = HUB_SPAWN.Z } } end return rows end) if ok and type(rows) == "table" then return rows end return {} end)(), shifts = {}, job = nil, location = "hub", jobsDone = 0,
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
	for p in pairs(playerData) do sendState(p) end
end
local function stateToMembers(site)
	for _, m in ipairs(siteMembers(site)) do sendState(m) end
end

-- spam gate: one toast per burst, silent drops inside the window
local function remoteGate(player, key, interval)
	local d = playerData[player]; if not d then return false end
	d.lastRemote = d.lastRemote or {}
	local now = os.clock()
	if now - (d.lastRemote[key] or -9) < interval then
		if now - (d.lastRemote[key .. "Toast"] or -9) > 2.5 then
			d.lastRemote[key .. "Toast"] = now
			toast(player, "Easy - one click at a time, the crew is on it.")
		end
		return false
	end
	d.lastRemote[key] = now
	return true
end
-- NPC reactions: site host / hub crew cheer, wince, or point. Wave 2:
-- reactions stagger per NPC (not a synchronized chorus) and carry a
-- personality line in the speech bubble, chosen by progress band.
local function npcSay(n, text, dur)
	if not n or n.role == "capped" then return end
	n.sayText = text; n.sayAt = 0; n.sayUntil = os.clock() + (dur or 3.4)
end
local HOST_LINES = {
	early = { "Fresh route! Click a piece, click its bin.", "Mind the hidden stuff under the bushes." },
	mid = { "Halfway there - pace is looking good.", "Bins are hungry. Keep feeding them right." },
	late = { "Nearly spotless. Don't rush the last sorts!", "Crew chief is going to love this one." },
	wrong = { "Clang! Read the label, then bin it.", "Nope - that one lives in a different bin." },
	heavy = { "Heavy one! Drag it, don't fight it.", "Mind your back on that haul." },
	streak = { "On fire! Streak's climbing!", "That's the rhythm - clean sorts, no clangs." },
	golden = { "Golden find! The depot owes you one.", "Shiny! Bonus coins, nice eye." },
	finale = { "Compactor time - load those bagged piles!", "Hopper's waiting. Lever when it's full!" },
	crush = { "FLAT! That's a proper bale.", "Crushed it. Literally." },
	milestone = { "Look at that ground coming back!", "That's real progress. Keep going!" },
}
hostSay = function(site, band)
	if not site then return end
	local pct = sitePct(site)
	if band == "progress" then band = pct < 35 and "early" or pct < 75 and "mid" or "late" end
	local lines = HOST_LINES[band]
	if not lines then return end
	for _, n in ipairs(npcs) do
		if n.site == site then npcSay(n, lines[1 + (math.floor(os.clock()) + (n.variant or 0)) % #lines]) return end
	end
end
local HUB_LINES = {
	"Routes are up - grab one in TAKE A JOB.",
	"Sorting hall's open if you want to see the belt.",
	"Dispatch office has today's route map up.",
	"Accuracy pays. Wrong bins clang for a reason.",
	"Golden trash glints if you look close.",
}
local function npcReact(site, kind, dur, lineBand)
	local now = os.clock()
	local idx = 0
	for _, n in ipairs(npcs) do
		if (site and n.site == site) or (not site and not n.site and not n.patrol) then
			idx += 1
			n.reaction = kind
			n.reactAt = now + (idx - 1) * 0.22 -- stagger: crew reacts in a ripple
			n.reactionUntil = n.reactAt + (dur or 2.2)
			if site then
				if lineBand then hostSay(site, lineBand) end
				return
			elseif kind == "cheer" then
				npcSay(n, HUB_LINES[1 + (idx + math.floor(now)) % #HUB_LINES], 3.2)
			end
		end
	end
end
---------------------------------------------------------------- ACTIONS
local function gainXP(player, amount)
	local d = playerData[player]
	d.xp += amount
	while d.xp >= xpForNext(d.level) do
		d.xp -= xpForNext(d.level); d.level += 1
		toast(player, "Level up! You are now level " .. d.level .. ".")
	end
end
local function dropCarried(player, silent)
	local d = playerData[player]
	if not d or not d.carried then return end
	local e = d.carried
	local hrp = hrpOf(player)
	if hrp and e.model and e.model.Parent then
		moveModelTo(e, V(hrp.Position.X + 3, 0, hrp.Position.Z), e.ry)
	end
	e.state = "ground"
	e.claimedBy = nil
	d.carried = nil
	applySpeed(player)
	if d.site then coopRelay(d.site, "dropped", e, player) end
	if not silent then toast(player, "Dropped the " .. TRASH_TYPES[e.type].label .. ".") end
end
local function allItems(site)
	local out = {}
	for _, e in ipairs(site.items) do table.insert(out, e) end
	for _, e in ipairs(site.finaleLoads) do table.insert(out, e) end
	return out
end
R.GrabAttempt.OnServerEvent:Connect(function(player, hitPos, itemIndex)
	local d = playerData[player]
	if not d then return end
	if not d.site then toast(player, "Take a job from TAKE A JOB first, then click trash to grab it.") return end
	if d.carried then toast(player, "Your claw is full - click a bin to sort it, or DROP it first.") return end
	-- Round 4: a table hitPos with string/nil/NaN X,Z errored the handler
	-- silently; validate finite numbers before any arithmetic.
	if (type(hitPos) ~= "userdata" and type(hitPos) ~= "table")
		or type(hitPos.X) ~= "number" or type(hitPos.Z) ~= "number"
		or hitPos.X ~= hitPos.X or hitPos.Z ~= hitPos.Z
		or math.abs(hitPos.X) >= 1e6 or math.abs(hitPos.Z) >= 1e6 then
		toast(player, "Click directly on a piece of trash to grab it.") return
	end
	local now = os.clock()
	if now - d.lastGrab < CONFIG.GrabCooldown then
		if now - (d.lastGrabToast or 0) > 2 then d.lastGrabToast = now; toast(player, "Claw is still swinging - click again in a beat.") end
		return end
	local hrp = hrpOf(player)
	if not hrp then toast(player, "No character yet - wait a second and click again.") return end
	local reach = upVal(d, "reach")
	local magnetR = upVal(d, "magnet")
	local best, bestDist, exactLocked = nil, 6, false -- click capture, not vacuum
	local nearest, nearestPlayerDist = nil, 1e9
	local claimedExact = nil -- round 6 claim race: partner beat you to it
	for _, e in ipairs(allItems(d.site)) do
		if e.state == "carried" and type(itemIndex) == "number"
				and e.index == itemIndex and e.claimedBy and e.claimedBy ~= player then
			claimedExact = e
		end
		if e.state == "ground" then
			local dx, dz = e.x - hitPos.X, e.z - hitPos.Z
			local dist = math.sqrt(dx * dx + dz * dz)
			local pdx, pdz = e.x - hrp.Position.X, e.z - hrp.Position.Z
			local pdist = math.sqrt(pdx * pdx + pdz * pdz)
			if pdist < nearestPlayerDist then nearest, nearestPlayerDist = e, pdist end
			local capture = 6
			if e.metal and e.small and magnetR > 0 then capture = math.max(capture, magnetR) end
			local maxReach = reach + 4 + ((e.metal and e.small and magnetR > 0) and magnetR or 0) -- click-fix generous reach
			-- exact item the mouse clicked wins over mere proximity
			if type(itemIndex) == "number" and e.index == itemIndex then
				if dist <= 12 and pdist <= maxReach then best, bestDist, exactLocked = e, dist, true -- ray hit the model; player reach is the real gate
				elseif pdist > maxReach then
					toast(player, "Too far to grab that - walk closer, then click it.")
					return
				end
			elseif not exactLocked and dist < capture and dist < bestDist and pdist <= maxReach then
				best, bestDist = e, dist
			end
		end
	end
	if not best then
		if claimedExact then
			toast(player, claimedExact.claimedBy.Name .. " just grabbed that one - click another piece!")
		elseif nearest and nearestPlayerDist > reach + 6 then
			toast(player, "No trash in reach there - walk closer and click directly on a piece of trash.")
		else
			toast(player, "No trash there - click directly on a piece of trash to grab it.")
		end
		return
	end
	d.lastGrab = now
	best.state = "carried"
	best.claimedBy = player -- round 6: single-claim stamp, cleared on drop/sort
	d.carried = best
	coopRelay(d.site, "claimed", best, player)
	applySpeed(player)
	R.GrabFX:FireAllClients(player, V(best.x, 1.5, best.z), best.heavy and "heavy" or "grab")
	if markSeen(player, "firstGrab") then
		toast(player, "Grabbed! Now click the matching sorting bin - wrong bins clang and cost accuracy.")
	end
	if best.heavy then
		markSeen(player, "firstHeavy")
		npcReact(d.site, "point", 2, "heavy")
		if not d.site.heavyHint then d.site.heavyHint = true
			toast(player, "Heavy drag slows you down - Grip Strength at the gear shop fixes that.") end
		toast(player, "Dragging the " .. TRASH_TYPES[best.type].label .. " - haul it to the " ..
			(CAT_INFO[best.cat] and CAT_INFO[best.cat].label or "COMPACTOR") .. " bin and click the bin.")
	elseif best.finale then
		toast(player, "Bagged load in the claw - carry it to the compactor hopper and click the hopper!")
	else
		toast(player, "Grabbed: " .. TRASH_TYPES[best.type].label .. ". Click the bin it belongs in.")
	end
	sendState(player)
end)
local function depositInto(player, cat)
	local d = playerData[player]
	local e = d.carried
	local site = d.site
	if not e or not site then return false end
	if e.claimedBy and e.claimedBy ~= player then
		toast(player, "That item is in your partner's claw.")
		return false
	end
	if e.finale then
		if site.finaleDone >= CONFIG.FinaleLoads then
			toast(player, "Hopper is already full - click the red lever to CRUSH!")
			return false
		end
		if cat ~= "compactor" then toast(player, "That load goes in the compactor hopper!") return false end
		e.state = "gone"
		e.claimedBy = nil
		if e.model then e.model:Destroy() end
		d.carried = nil
		site.finaleDone = math.min(CONFIG.FinaleLoads, site.finaleDone + 1)
		-- trash thrown in -> bag arcs into hopper, ram compacts it
		local thrower = hrpOf(player)
		if thrower then CONFIG.throwBagVisual(thrower.Position, site.mouth) end
		CONFIG.compactCycle(site.ram, site.mouth, 1.6, 1.8)
		coopRelay(site, "finale", e, player)
		applySpeed(player)
		local left = CONFIG.FinaleLoads - site.finaleDone
		if left <= 0 and site.lever then site.lever.Material = Enum.Material.Neon end
		R.GrabFX:FireAllClients(player, site.mouth and site.mouth.Position or V(e.x, 3, e.z), "load", nil, site.finaleDone)
		stateToMembers(site)
		toast(player, left <= 0 and "Hopper FULL - the lever is glowing. Click it to CRUSH!"
			or left == 1 and string.format("Load in (%d/%d) - ONE more, then the lever!", site.finaleDone, CONFIG.FinaleLoads)
			or left <= 3 and string.format("Load in (%d/%d) - nearly there, %d to go.", site.finaleDone, CONFIG.FinaleLoads, left)
			or string.format("Load in the hopper (%d/%d) - %d to go.", site.finaleDone, CONFIG.FinaleLoads, left))
		if left == 3 then hostSay(site, "finale") end
		stateToMembers(site)
		return true
	end
	site.attempts += 1
	if cat ~= e.cat then
		coopRelay(site, "rejected", e, player)
		markSeen(player, "firstWrong")
		d.streak = 0
		toast(player, "CLANG! The " .. catTag(cat) .. " bin rejects the " ..
			TRASH_TYPES[e.type].label .. " - that one is " .. catTag(e.cat) ..
			". Click the " .. catTag(e.cat) .. " bin.")
		R.GrabFX:FireAllClients(player, V(e.x, 2, e.z), "reject", e.cat)
		npcReact(site, "wince", 1.6, "wrong")
		sendState(player)
		return false
	end
	site.correct += 1
	if markSeen(player, "firstSort") then
		toast(player, "Sorted! Accuracy prices your pay - keep the streak clean.")
	end
	if site.goldenIndex == e.index and not site.goldenClaimed then site.goldenClaimed = true; d.coins += 25; d.goldenFinds = (d.goldenFinds or 0) + 1; toast(player, "GOLDEN FIND! +25 bonus coins."); npcReact(site, "cheer", 2.6, "golden") end
	d.streak = (d.streak or 0) + 1
	if d.streak % 10 == 0 then gainXP(player, 8); toast(player, d.streak .. " sorted in a row! Streak bonus XP."); npcReact(site, "cheer", 2.6, "streak")
	elseif d.streak == 5 then toast(player, "Streak x5 - clean sorting! Keep the rhythm.")
	elseif d.streak == 15 then toast(player, "Streak x15! The host is impressed.")
	elseif d.streak == 25 then gainXP(player, 15); toast(player, "Streak x25 - depot legend pace. Bonus XP!"); npcReact(site, "cheer", 3, "streak") end
	e.state = "gone"
	e.claimedBy = nil
	if e.model then e.model:Destroy() end
	d.carried = nil
	site.collectedCount += 1
	coopRelay(site, "sorted", e, player)
	d.totalSorted += 1
	d.catSorted = d.catSorted or { recycle = 0, trash = 0, compost = 0, hazard = 0 }
	d.catSorted[e.cat] = (d.catSorted[e.cat] or 0) + 1
	maybeAchievementToast(player)
	gainXP(player, e.heavy and 6 or 1.6)
	applySpeed(player)
	local pct = sitePct(site)
	for _, m in ipairs({ 25, 50, 75 }) do
		if pct >= m and not site["milestone" .. m] then site["milestone" .. m] = true
			toast(player, m .. "% clean - " .. (m == 75 and "nearly there, finish unlocks at " .. CONFIG.FinishMinPct .. "%!" or "keep going!"))
			npcReact(site, "cheer", 2.4, "milestone") end
	end
	if pct >= CONFIG.FinishMinPct and not site.finishReadyToast then site.finishReadyToast = true
		toast(player, "Clean enough to sign off (FINISH JOB) - or push to 100% for full pay + tip.") end
	if site.def.tier == "big" and pct >= CONFIG.FinaleAtPct and not site.finaleSpawned then
		spawnFinaleLoads(site)
	end
	R.GrabFX:FireAllClients(player, V(e.x, 2.5, e.z), e.heavy and "heavySort" or "sort", e.cat, d.streak)
	stateToMembers(site)
	return true
end
R.DepositAttempt.OnServerEvent:Connect(function(player, hitPos, binCat)
	if not remoteGate(player, "deposit", 0.12) then return end
	local d = playerData[player]
	if not d then return end
	if not d.site then toast(player, "You are at the depot - take a job first.") return end
	if not d.carried then toast(player, "Claw is empty - click a piece of trash to grab it first.") return end
	if (type(hitPos) ~= "userdata" and type(hitPos) ~= "table")
		or type(hitPos.X) ~= "number" or type(hitPos.Z) ~= "number"
		or hitPos.X ~= hitPos.X or hitPos.Z ~= hitPos.Z
		or math.abs(hitPos.X) >= 1e6 or math.abs(hitPos.Z) >= 1e6 then
		toast(player, "Click a sorting bin to sort what you are carrying.") return
	end
	local hrp = hrpOf(player)
	if not hrp then toast(player, "No character yet - wait a second and click again.") return end
	local site = d.site
	-- compactor hopper (clicked directly, or by category tag)
	if d.carried.finale and site.mouth then
		local mp = site.mouth.Position
		local dx, dz = mp.X - hitPos.X, mp.Z - hitPos.Z
		local pdx, pdz = mp.X - hrp.Position.X, mp.Z - hrp.Position.Z
		if binCat == "compactor" or dx * dx + dz * dz < 144 then
			if pdx * pdx + pdz * pdz > 900 then
				toast(player, "Walk closer to the compactor hopper, then click it.")
			else
				depositInto(player, "compactor")
			end
			return
		end
		toast(player, "That bagged load goes in the compactor hopper - click the truck mouth.")
		return
	end
	local best, bestDist, exactLocked = nil, 10, false -- generous click radius
	local clickedTooFar = false
	for _, b in ipairs(site.bins) do
		local bx, bz = b.x + site.ox, b.z + site.oz
		local dx, dz = bx - hitPos.X, bz - hitPos.Z
		local dist = math.sqrt(dx * dx + dz * dz)
		local pdx, pdz = bx - hrp.Position.X, bz - hrp.Position.Z
		local pdist2 = pdx * pdx + pdz * pdz
		if type(binCat) == "string" and b.cat == binCat and dist <= 18 then
			if pdist2 <= 676 then best, bestDist, exactLocked = b, dist, true else clickedTooFar = true end
		elseif not exactLocked and dist < bestDist then
			if pdist2 <= 676 then best, bestDist = b, dist else clickedTooFar = true end
		end
	end
	if best then depositInto(player, best.cat)
	elseif clickedTooFar then toast(player, "Too far from that bin - walk closer, then click the bin.")
	else toast(player, "No bin there - click directly on a sorting bin.") end
end)
R.DropCarried.OnServerEvent:Connect(function(player)
	if not remoteGate(player, "drop", 0.25) then return end
	local d = playerData[player]
	if not d then return end
	if d and not d.carried then toast(player, "Claw is empty - nothing to drop.") return end
	dropCarried(player)
	sendState(player)
end)
R.PullCompactor.OnServerEvent:Connect(function(player)
	if not remoteGate(player, "lever", 0.6) then return end
	local d = playerData[player]
	if not d or not d.site then toast(player, "No compactor here - take a BIG job first.") return end
	local site = d.site
	if site.def.tier ~= "big" then toast(player, "No compactor on a quick job.") return end
	local hrp2 = hrpOf(player)
	if site.lever and hrp2 and (site.lever.Position - hrp2.Position).Magnitude > 32 then
		toast(player, "Walk to the red compactor lever, then click it.")
		return
	end
	if site.finaleDone < CONFIG.FinaleLoads then
		toast(player, string.format("Hopper not full yet: %d/%d loads. Keep loading!",
			site.finaleDone, CONFIG.FinaleLoads))
		return
	end
	if site.crushed then toast(player, "Already crushed flat. Finish the job to collect pay!") return end
	if site.crushing then toast(player, "Ram is already moving - stand clear!") return end
	site.crushing = true
	site.crushed = true -- bonus locked now; bale visual lands when the ram returns
	-- ram animation: plate + ribs drive in and back over ~2.4s
	if site.ram then
		CONFIG._ramBusy = false -- finale overrides a load cycle
		CONFIG.compactCycle(site.ram, site.mouth, 2.6, 2.4)
		task.spawn(function()
			task.wait(2.4)
			site.crushing = false
			if site.mouth and site.folder.Parent then
				setOff(site.ox, site.oz)
				local mp = site.mouth.Position
				box(site.folder, 7.5, 4.2, 5.5, mp.X - site.ox, 3.4, mp.Z - site.oz,
					Color3.fromRGB(150, 148, 140), Enum.Material.Metal,
					{ collide = true, name = "CrushedBale" })
				setOff(0, 0)
			end
		end)
	else
		site.crushing = false
	end
	gainXP(player, 40)
	coopRelay(site, "crush", nil, player)
	toast(player, "CRUSH! The whole load is one flat bale. Finale complete - finish for full pay!")
	R.GrabFX:FireAllClients(player, site.mouth and site.mouth.Position or V(0, 4, 0), "crush")
	npcReact(site, "cheer", 3, "crush")
	stateToMembers(site)
end)
-- wave 4: BIG concurrency cap + FIFO queue. QUICK is never capped;
-- taking a QUICK route (or RETURN) cancels a queued BIG request.
local startJob -- fwd
local function removeFromBigQueue(player)
	for i = #bigQueue, 1, -1 do if bigQueue[i].player == player then table.remove(bigQueue, i); return true end end
	return false
end
local function promoteBigQueue()
	while bigSiteCount() < CONFIG.MaxConcurrentBigSites and #bigQueue > 0 do
		local q = table.remove(bigQueue, 1)
		local d = playerData[q.player]
		local def = JOBS[q.jobId]
		if d and def and not d.site and d.level >= def.level then
			toast(q.player, "A BIG crew slot opened - " .. def.title .. " is yours. Heading out!")
			if startJob(q.player, def) then
				for i, w in ipairs(bigQueue) do
					toast(w.player, string.format("BIG queue: you are #%d of %d waiting.", i, #bigQueue))
				end
				return
			end
		end
		-- stale entry (left / already on a route / level changed): drop, try next
	end
end
startJob = function(player, def)
	local d = playerData[player]
	if not d or d.site then return false end
	local site = buildSite(player, def, d.saved[def.id])
	if not site then toast(player, "All crew slots are busy - try again in a moment.") return false end
	d.site = site
	activeSites[player] = site
	if coopEnabled() then coopInit(site) end
	teleport(player, V(site.ox + def.spawn[1], 4, site.oz + def.spawn[2]))
	applySpeed(player)
	local pct = sitePct(site)
	if pct > 0 then
		local acc = site.attempts > 0 and (site.correct / site.attempts * 100) or 100
		toast(player, string.format("Resuming %s at %.1f%% clean - %d items left, %.1f%% accuracy. RETURN saves, FINISH unlocks at %d%%.",
			def.title, pct, site.total - site.collectedCount, acc, CONFIG.FinishMinPct))
		if def.tier == "big" and site.crushed then
			toast(player, "Compactor bale is already crushed - finish for full pay.")
		elseif def.tier == "big" and site.finaleDone >= CONFIG.FinaleLoads then
			toast(player, "Hopper is full from before - click the glowing red lever to crush!")
		elseif def.tier == "big" and pct >= CONFIG.FinaleAtPct and site.finaleDone < CONFIG.FinaleLoads then
			spawnFinaleLoads(site)
			if site.finaleDone > 0 then
				toast(player, string.format("Finale resumed: %d/%d loads already in the hopper.", site.finaleDone, CONFIG.FinaleLoads))
			end
		end
	else
		toast(player, def.title .. ": CLICK trash with your mouse to grab it, then CLICK the right bin!")
		if markSeen(player, "firstJob") then
			toast(player, "First route: the carried card (bottom) names the bin while you learn. RETURN saves progress any time.")
		end
	end
	sendState(player)
	return true
end
R.TakeJob.OnServerEvent:Connect(function(player, jobId)
	if not remoteGate(player, "take", 0.8) then return end
	local d = playerData[player]
	-- type guard (Painting/Snow/Leaf parity): a non-string id must
	-- toast, never index-error or silently no-op the TAKE A JOB card
	local def = type(jobId) == "string" and JOBS[jobId] or nil
	if not d then return end
	if not def then toast(player, "That route does not exist - pick one from TAKE A JOB.") return end
	if d.site then toast(player, "Finish or RETURN from your current route first.") return end
	if d.level < def.level then
		toast(player, def.title .. " needs level " .. def.level .. ". Finish easier routes first!")
		return
	end
	if def.tier == "big" and bigSiteCount() >= CONFIG.MaxConcurrentBigSites then
		local pos = queuePosOf(player)
		if pos then
			bigQueue[pos].jobId = def.id -- re-pick updates the queued route, keeps place
			toast(player, string.format("BIG crews are full (%d/%d). You are #%d in queue for %s - QUICK routes are open now (taking one leaves the queue), RETURN cancels.",
				CONFIG.MaxConcurrentBigSites, CONFIG.MaxConcurrentBigSites, pos, def.title))
		elseif #bigQueue >= CONFIG.MaxBigQueue then
			toast(player, "BIG crews and the queue are full right now - run a QUICK route and try BIG again shortly.")
		else
			table.insert(bigQueue, { player = player, jobId = def.id })
			toast(player, string.format("BIG crews are full (%d/%d) - queued #%d for %s. You will head out automatically when a crew finishes. QUICK routes are open now (taking one leaves the queue).",
				CONFIG.MaxConcurrentBigSites, CONFIG.MaxConcurrentBigSites, #bigQueue, def.title))
		end
		sendState(player)
		return
	end
	if def.tier == "quick" and removeFromBigQueue(player) then
		toast(player, "Left the BIG queue - QUICK route it is.")
	end
	startJob(player, def)
end)
leaveSite = function(player, finished, pay)
	local d = playerData[player]
	local site = d and d.site
	if not site then return end
	if coopLeave and (site.player ~= player or #siteMembers(site) > 1) then
		coopLeave(player, finished)
		return
	end
	dropCarried(player, true)
	if finished then
		d.saved[site.def.id] = nil
	else
		local idx = {}
		for _, e in ipairs(site.items) do if e.state == "gone" then table.insert(idx, e.index) end end
		d.saved[site.def.id] = { collected = idx, correct = site.correct,
			attempts = site.attempts, finaleDone = site.finaleDone, crushed = site.crushed == true,
			goldenIndex = site.goldenIndex, goldenClaimed = site.goldenClaimed == true }
	end
	local wasBig = site.def.tier == "big"
	teardownSite(site)
	d.site = nil
	activeSites[player] = nil
	teleport(player, V(HUB_SPAWN.X, 4, HUB_SPAWN.Z))
	applySpeed(player)
	saveData(player)
	sendState(player)
	if wasBig then promoteBigQueue() end -- wave 4: freed BIG slot goes to queue head
end

---------------------------------------------------------------- CO-OP
-- Shared-site leave/promote/finish + invite/respond. Flag OFF: invites
-- are refused and every site has exactly one member, so leaveSite
-- never routes here and solo flow is unchanged.
coopLeave = function(player, finished)
	local d = playerData[player]
	local site = d and d.site
	if not site then return end
	local members = siteMembers(site)
	if finished and site.player == player then
		-- owner sign-off: tear down ONCE, everyone back to the depot
		for _, m in ipairs(members) do
			local md = playerData[m]
			if md then
				dropCarried(m, true)
				md.saved[site.def.id] = nil
				md.coopStash = nil
				md.site = nil
			end
			activeSites[m] = nil
		end
		local wasBig = site.def.tier == "big"
		teardownSite(site)
		for _, m in ipairs(members) do
			teleport(m, V(HUB_SPAWN.X, 4, HUB_SPAWN.Z))
			applySpeed(m)
			saveData(m)
			sendState(m)
		end
		if wasBig then promoteBigQueue() end
		return
	end
	-- unfinished leave (partner detach, or owner leaves -> promote)
	dropCarried(player, true)
	coopRelay(site, "left", nil, player)
	coopFlush(site)
	site.members[player] = nil
	activeSites[player] = nil
	d.site = nil
	if site.player == player then
		-- promote the partner; shared progress becomes theirs to save,
		-- the leaver's saved copy is cleared (no duplicate progress)
		local partner = nil
		for _, m in ipairs(members) do if m ~= player then partner = m end end
		d.saved[site.def.id] = nil
		if partner then
			site.player = partner
			local pd = playerData[partner]
			if pd then pd.coopStash = nil end
			toast(partner, player.Name .. " left - you are crew lead now. "
				.. "Progress saves under you; FINISH is yours to call.")
			sendState(partner)
		end
	else
		-- partner detach: restore their own pre-join saved copy
		if d.coopStash then
			d.saved[site.def.id] = d.coopStash.saved
			d.coopStash = nil
		end
		if site.player and playerData[site.player] then
			toast(site.player, player.Name .. " left the crew. The route is yours again.")
			sendState(site.player)
		end
	end
	teleport(player, V(HUB_SPAWN.X, 4, HUB_SPAWN.Z))
	applySpeed(player)
	saveData(player)
	sendState(player)
end
-- Round 7 invite validation. Named target REQUIRED (the roster picker
-- is the UI; no blind first-eligible auto-pick). Anti-spam layers:
-- 5s invite gate, one outgoing invite per lead, one pending invite
-- per target, 20s pair cooldown after a decline, 45s expiry sweep
-- that notifies both sides and refreshes both HUDs.
local function coopExpireSweep(target, inv)
	task.spawn(function()
		while os.clock() < inv.expires do
			task.wait(math.min(5, inv.expires - os.clock()))
		end
		if coopInvites[target] == inv then
			coopInvites[target] = nil
			if playerData[target] then
				toast(target, "That crew invite expired.")
				sendState(target)
			end
			if playerData[inv.from] then
				toast(inv.from, target.Name .. " did not answer the crew invite (expired).")
				sendState(inv.from)
			end
		end
	end)
end
R.CoopInvite.OnServerEvent:Connect(function(player, targetName)
	if not coopEnabled() then
		if remoteGate(player, "coopInvite", 3) then
			toast(player, "Co-op is switched off right now - routes are solo.")
		end
		return
	end
	if not remoteGate(player, "coopInvite", CONFIG.Coop.InviteCooldown) then return end
	local d = playerData[player]
	if not d or not d.site or d.site.player ~= player then
		toast(player, "Take a route first - the crew lead invites from the site.")
		return
	end
	local site = d.site
	if site.finishing then toast(player, "This route is wrapping up - invite on the next one.") return end
	if #siteMembers(site) >= CONFIG.Coop.MaxCrew then
		toast(player, "Crew is full (" .. CONFIG.Coop.MaxCrew .. ").")
		return
	end
	if type(targetName) ~= "string" or #targetName == 0 or #targetName > 40 then
		toast(player, "Pick a player from the CREW roster to invite.")
		return
	end
	if targetName == player.Name then
		toast(player, "You cannot invite yourself - you are already crew lead.")
		return
	end
	local target = nil
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Name == targetName then target = p end
	end
	if not target then toast(player, "No player named " .. targetName .. " here.") return end
	local td = playerData[target]
	if not td then toast(player, target.Name .. " is still joining - try again in a moment.") return end
	if td.site then toast(player, target.Name .. " is already on a route.") return end
	if td.level < site.def.level then
		toast(player, target.Name .. " needs level " .. site.def.level .. " for this route.")
		return
	end
	local existing = coopInvites[target]
	if existing and os.clock() < existing.expires then
		toast(player, target.Name .. " already has a crew invite pending.")
		return
	end
	for _, oinv in pairs(coopInvites) do
		if oinv.from == player and os.clock() < oinv.expires then
			toast(player, "You already have an invite out - cancel it first (CREW panel).")
			return
		end
	end
	local declines = coopDeclines[target]
	if declines and (declines[player] or 0) > os.clock() then
		toast(player, target.Name .. " declined recently - give them "
			.. math.ceil(declines[player] - os.clock()) .. "s before re-inviting.")
		return
	end
	local inv = { from = player, site = site,
		expires = os.clock() + CONFIG.Coop.InviteExpireSeconds }
	coopInvites[target] = inv
	coopExpireSweep(target, inv)
	toast(player, "Crew invite sent to " .. target.Name .. " for " .. site.def.title .. ".")
	toast(target, player.Name .. " invites you to crew " .. site.def.title
		.. " - pay splits equally. ACCEPT or DECLINE (" .. CONFIG.Coop.InviteExpireSeconds .. "s).")
	sendState(target)
	sendState(player)
end)
R.CoopCancel.OnServerEvent:Connect(function(player)
	if not remoteGate(player, "coopCancel", 1) then return end
	for target, inv in pairs(coopInvites) do
		if inv.from == player then
			coopInvites[target] = nil
			toast(player, "Crew invite to " .. target.Name .. " cancelled.")
			if playerData[target] then
				toast(target, player.Name .. " cancelled the crew invite.")
				sendState(target)
			end
			sendState(player)
			return
		end
	end
	toast(player, "No outgoing crew invite to cancel.")
end)
R.CoopLeave.OnServerEvent:Connect(function(player)
	if not remoteGate(player, "coopLeave", 1) then return end
	if not coopEnabled() then
		toast(player, "Co-op is switched off - this route is solo (RETURN saves progress).")
		return
	end
	local d = playerData[player]
	if not d or not d.site then toast(player, "You are not on a crew route.") return end
	if #siteMembers(d.site) <= 1 then
		toast(player, "Solo crew - RETURN saves your progress and heads to the depot.")
		return
	end
	-- partner detach / owner promotes partner (existing coopLeave)
	toast(player, "Leaving the crew - heading back to the depot.")
	coopLeave(player, false)
end)
R.CoopRespond.OnServerEvent:Connect(function(player, accept)
	if not remoteGate(player, "coopRespond", 0.8) then return end
	if type(accept) ~= "boolean" then
		toast(player, "Use ACCEPT or DECLINE on the crew invite.")
		return
	end
	local inv = coopInvites[player]
	if not inv then
		toast(player, "No crew invite pending.")
		sendState(player)
		return
	end
	coopInvites[player] = nil -- one-shot either way
	if os.clock() >= inv.expires then
		toast(player, "That crew invite expired - ask for a fresh one.")
		if playerData[inv.from] then sendState(inv.from) end
		sendState(player)
		return
	end
	local owner, site = inv.from, inv.site
	if accept ~= true then
		coopDeclines[player] = coopDeclines[player] or {}
		coopDeclines[player][owner] = os.clock() + CONFIG.Coop.DeclineCooldown
		toast(player, "Invite declined.")
		if playerData[owner] then
			toast(owner, player.Name .. " declined the crew invite.")
			sendState(owner)
		end
		sendState(player)
		return
	end
	if site.finishing then
		toast(player, "That crew just finished - ask for a fresh invite.")
		sendState(player)
		return
	end
	local d, od = playerData[player], playerData[owner]
	if not coopEnabled() or not d or not od or od.site ~= site
		or site.player ~= owner or activeSites[owner] ~= site then
		toast(player, "That crew is gone - the route already ended.")
		sendState(player)
		return
	end
	if d.site then toast(player, "Finish or RETURN from your current route first.") sendState(player) return end
	if d.level < site.def.level then
		toast(player, "This route needs level " .. site.def.level .. ".")
		sendState(player)
		return
	end
	if #siteMembers(site) >= CONFIG.Coop.MaxCrew then
		toast(player, "That crew just filled up.")
		sendState(player)
		return
	end
	coopInit(site)
	d.coopStash = { saved = d.saved[site.def.id] }
	d.site = site
	activeSites[player] = site
	site.members[player] = true
	removeFromBigQueue(player)
	teleport(player, V(site.ox + site.def.spawn[1] + 4, 4, site.oz + site.def.spawn[2] + 4))
	applySpeed(player)
	-- late-join sync: checkpoint snapshot + bounded event log after it
	R.CoopItemBatch:FireClient(player, {
		snapshot = site.coopSnapshot, snapshotSeq = site.coopSnapshotSeq,
		log = site.coopLog, seq = site.coopSeq })
	coopRelay(site, "joined", nil, player)
	toast(player, "Crewing " .. site.def.title .. " with " .. owner.Name
		.. " - shared progress, pay splits equally, crew lead calls FINISH.")
	toast(owner, player.Name .. " joined your crew!")
	stateToMembers(site)
end)

R.LeaveJob.OnServerEvent:Connect(function(player)
	if not remoteGate(player, "leave", 0.8) then return end
	local d = playerData[player]
	if d and not d.site and removeFromBigQueue(player) then
		toast(player, "Left the BIG queue. Pick any route from TAKE A JOB.")
		sendState(player)
		return
	end
	if d and not d.site then toast(player, "You are already at the depot.") return end
	if d and d.site then
		toast(player, string.format("Progress saved at %.1f%%. The site will be waiting.", sitePct(d.site)))
		leaveSite(player, false)
	end
end)
R.FinishJob.OnServerEvent:Connect(function(player)
	if not remoteGate(player, "finish", 0.8) then return end
	local d = playerData[player]
	if not d then return end
	if not d.site then toast(player, "Take a job from TAKE A JOB first.") return end
	local site = d.site
	if site.finishing then return end -- round 6: double-finish cannot double-pay
	if site.player ~= player then
		toast(player, "Crew lead " .. site.player.Name .. " calls FINISH - keep sorting, pay splits equally.")
		return
	end
	local pct = sitePct(site)
	if pct < CONFIG.FinishMinPct then
		toast(player, string.format("Only %.1f%% clean - the crew chief wants at least %d%% before sign-off.",
			pct, CONFIG.FinishMinPct))
		return
	end
	local accuracy = site.attempts > 0 and site.correct / site.attempts or 1
	local finaleBonus = 0
	if site.def.tier == "big" then
		if site.crushed then finaleBonus = 0.18
		elseif site.finaleDone >= CONFIG.FinaleLoads then finaleBonus = 0.08 end
	end
	local cleanMult = 0.55 + 0.45 * (pct / 100)
	local accMult = 0.7 + 0.3 * accuracy
	local pay = math.floor(site.def.pay * cleanMult * accMult * (1 + finaleBonus))
	local tip = 0
	if pct >= 99 and accuracy >= 0.95 then tip = math.floor(site.def.pay * 0.15) end
	-- Round 5 co-op: total pay is unchanged, split EQUALLY among crew
	-- present (remainder to the crew lead so shares sum exactly).
	-- Solo: one member, share == total, identical to before.
	site.finishing = true -- locked before any coins move
	local members = siteMembers(site)
	local totalPay = pay + tip
	local share = math.floor(totalPay / #members)
	local remainder = totalPay - share * #members
	for _, m in ipairs(members) do
		local md = playerData[m]
		if md then
			-- prestige bonus applies per member on their equal share
			local myPay = math.floor((share + (m == player and remainder or 0))
				* prestigeMult(md))
			md.coins += myPay
			md.jobsDone += 1
			recordContractJob(m)
			-- Round 4 late game: crew ranks with one-time bonuses
			local rankInfo = ({ [1] = { "Crew", 50 }, [3] = { "Regular", 100 },
				[6] = { "Pro", 200 }, [10] = { "Veteran", 350 },
				[16] = { "Foreman", 600 }, [25] = { "Depot Legend", 1000 },
				[40] = { "Clean Sweep", 1750 }, [60] = { "City Keeper", 3000 },
				[100] = { "Spotless", 6000 } })[md.jobsDone]
			if rankInfo then
				md.coins += rankInfo[2]
				task.delay(1.2, function()
					if playerData[m] == md then
						toast(m, string.format("RANK UP: %s! +%d bonus coins. Goals + contracts are in your panels.",
							rankInfo[1], rankInfo[2]))
					end
				end)
			end
			gainXP(m, site.def.tier == "big" and 120 or 35)
			if m == player then
				toast(m, string.format("%s signed off! %.1f%% clean, %.1f%% sorting accuracy. Pay %d coins%s.",
					site.def.title, pct, accuracy * 100, pay,
					tip > 0 and (" + " .. tip .. " tip") or ""))
				if #members > 1 then
					toast(m, string.format("Crew split: %d coins to you (equal split of %d).", myPay, totalPay))
				end
			else
				toast(m, string.format("%s signed off! %.1f%% clean. Your equal crew share: %d coins.",
					site.def.title, pct, myPay))
			end
			if markSeen(m, "firstFinish") then
				toast(m, "Coins banked! GEAR SHOP (hold E at the kiosk): Longer Grabber + Work Boots are the first buys.")
			else
				toast(m, "Coins banked! GEAR SHOP (hold E at the kiosk) has upgrades and Golden Grabber Polish.")
			end
		end
	end
	leaveSite(player, true, pay + tip)
	npcReact(nil, "cheer", 3)
	R.GrabFX:FireAllClients(player, V(HUB_SPAWN.X, 4, HUB_SPAWN.Z), "finish")
end)

do -- scoped: register budget
-- Hired crew are VISIBLE: rig at the sorting-demo station (west side,
-- ambient sorters east), verb="sort" grab-dip cycle, name bubble.
-- One rig per worker id server-wide (first owner); fire/leave frees it.
local workerRigs = {} -- id -> {entry=, owner=}
local WORKER_SPOTS = { w1 = { 8.4, 48.2, 196, 90, 70 }, w2 = { 8.4, 52.2, 70, 130, 220 },
	w3 = { 8.4, 56.2, 150, 80, 200 } }
local function refreshWorkerRigs(player)
	local d = playerData[player]; if not d then return end
	for _, def in ipairs(WORKERS) do
		local hired = d.workers and d.workers[def.id] and d.workers[def.id].hired
		local rig = workerRigs[def.id]
		if hired and not rig then
			local s = WORKER_SPOTS[def.id]
			local e = npc(worldRoot, s[1], s[2], math.pi / 2,
				Color3.fromRGB(s[3], s[4], s[5]), C.iron,
				Color3.fromRGB(210, 165, 125), "cap")
			e.verb = "sort"; e.workerId = def.id
			e.model.Name = "HiredWorker_" .. def.id
			workerRigs[def.id] = { entry = e, owner = player }
			npcSay(e, def.name .. " on sorting duty!", 3.5)
		elseif not hired and rig and rig.owner == player then
			for i, n in ipairs(npcs) do if n == rig.entry then table.remove(npcs, i) break end end
			if rig.entry.model then rig.entry.model:Destroy() end
			workerRigs[def.id] = nil
			-- rehome: another player still has this hire -- rig must not vanish for them
			for other, od in pairs(playerData) do
				if other ~= player and od.workers and od.workers[def.id]
					and od.workers[def.id].hired then
					refreshWorkerRigs(other) break
				end
			end
		end
	end
end
CONFIG.refreshWorkerRigs = refreshWorkerRigs
local function workerAction(player, action, id, role)
	local d = playerData[player]; if not d then return end
	if tick() - (d.lastWorkerAt or 0) < 0.35 then return end
	d.lastWorkerAt = tick()
	local def
	for _, w in ipairs(WORKERS) do if w.id == id then def = w end end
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
		toast(player, string.format("%s hired! Net +%d/min on %s while on a route.", def.name, workerNet(def, def.best), def.best))
	elseif action == "fire" then
		if not (cur and cur.hired) then toast(player, def.name .. " does not work for you."); return end
		d.workers[def.id] = nil
		toast(player, def.name .. " let go. No refund on the hire fee.")
	elseif action == "assign" then
		if not (cur and cur.hired) then toast(player, "Hire " .. def.name .. " first."); return end
		local ok = false
		for _, r in ipairs(WORKER_ROLES) do if role == r then ok = true end end
		if not ok then toast(player, "Pick Sorting, Hauling or Spotting."); return end
		cur.role = role
		toast(player, string.format("%s assigned to %s (net +%d/min on a route).", def.name, role, workerNet(def, role)))
	else return end
	refreshWorkerRigs(player)
	saveData(player); sendState(player)
end
task.spawn(function() -- worker net, 1/min, ONLY while on a route site (PW lesson: no depot AFK farm)
	while true do
		task.wait(60)
		for player, d in pairs(playerData) do
			local total = 0
			for _, def in ipairs(WORKERS) do
				local w = d.workers and d.workers[def.id]
				if w and w.hired and d.site then total += workerNet(def, w.role) end -- depot = idle
			end
			if total > 0 then
				d.coins += total
				toast(player, string.format("Crew earned +%d (after wages).", total))
				sendState(player)
			end
		end
	end
end)
R.WorkerAction.OnServerEvent:Connect(function(player, action, id, role) workerAction(player, tostring(action), tostring(id), tostring(role)) end)
end
R.BuyUpgrade.OnServerEvent:Connect(function(player, id)
	if not remoteGate(player, "buy", 0.35) then return end
	local d = playerData[player]
	if not d then return end
	local u = type(id) == "string" and UPGRADES[id] or nil -- UPGRADES[NaN] throws
	if not u then toast(player, "That gear does not exist.") return end
	if d.site then toast(player, "Gear shop is back at the depot hub.") return end
	local hrp = hrpOf(player)
	if hrp then
		local dx, dz = hrp.Position.X - HUB_SHOP.x, hrp.Position.Z - HUB_SHOP.z
		if dx * dx + dz * dz > 60 * 60 then toast(player, "Walk to the gear shop kiosk to buy.") return end
	end
	local tier = d.upgrades[id] or 0
	local price = u.prices[tier + 1]
	if not price then toast(player, u.label .. " is already maxed.") return end
	if d.coins < price then toast(player, "Need " .. price .. " coins for " .. u.label .. ".") return end
	d.coins -= price
	d.upgrades[id] = tier + 1
	applySpeed(player)
	buildClaw(player)
	toast(player, u.label .. " upgraded to tier " .. (tier + 1) .. "!")
	saveData(player)
	sendState(player)
end)
R.PrestigeRequest.OnServerEvent:Connect(function(player, confirm)
	if not remoteGate(player, "prestige", 1) then return end
	local d = playerData[player]
	if not d then return end
	if not CONFIG.Progression.PrestigeEnabled then
		toast(player, "Prestige is switched off right now.")
		return
	end
	if confirm ~= "confirm" then
		toast(player, string.format(
			"Prestige resets your level to 1 (coins/gear/routes kept) for +%d%% pay forever. Tap PRESTIGE again to confirm.",
			math.floor(CONFIG.Progression.PrestigePayPer * 100 + 0.5)))
		return
	end
	if d.site then toast(player, "RETURN to the depot first, then prestige.") return end
	if (d.prestige or 0) >= CONFIG.Progression.PrestigeMax then
		toast(player, "Prestige maxed (" .. CONFIG.Progression.PrestigeMax .. ") - depot legend status locked in.")
		return
	end
	if d.level < CONFIG.Progression.PrestigeLevel then
		toast(player, string.format("Prestige needs level %d (you are %d). Keep sorting!",
			CONFIG.Progression.PrestigeLevel, d.level))
		return
	end
	d.prestige = (d.prestige or 0) + 1
	d.level = 1
	d.xp = 0
	saveData(player)
	sendState(player)
	npcReact(nil, "cheer", 3.5)
	R.GrabFX:FireAllClients(player, V(HUB_SPAWN.X, 4, HUB_SPAWN.Z), "finish")
	toast(player, string.format(
		"PRESTIGE %d! Level reset to 1, finish pay now +%d%% forever. Coins, gear and saved routes kept.",
		d.prestige, math.floor((prestigeMult(d) - 1) * 100 + 0.5)))
end)
R.Ping.OnServerEvent:Connect(function(player)
	local d = playerData[player]; if not d then return end
	local now = os.clock() -- silent gate: state rebuilds are not free
	if now - (d.lastPing or -9) < 0.5 then return end
	d.lastPing = now; sendState(player)
end)
-- settings (remote keeps its wave-3 name): sound + accessibility, all
-- finite-checked and clamped server-side, persisted in the save.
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
	saveData(player)
	sendState(player)
end)

---------------------------------------------------------------- LOOPS
-- carried items ride in the claw (light) or drag behind on the ground (heavy)
local strapParts = {}
local function updateCarried()
	for player, d in pairs(playerData) do
		local e = d.carried
		local hrp = hrpOf(player)
		if e and hrp and e.model and e.model.Parent then
			local look = hrp.CFrame.LookVector
			local target
			if e.heavy then
				target = V(hrp.Position.X - look.X * 6.5, 0, hrp.Position.Z - look.Z * 6.5)
			else
				target = V(hrp.Position.X + look.X * 4.6, 2.1, hrp.Position.Z + look.Z * 4.6)
			end
			local dx, dz = target.X - e.x, target.Z - e.z
			if dx * dx + dz * dz > 0.04 or math.abs((e.y or 0) - target.Y) > 0.05 then
				moveModelTo(e, target, e.ry)
			end
		end
	end
end
local npcClock = 0
local npcFrame = 0
local HEAD_PARTS = { Head = true, EyeL = true, EyeR = true, BrowL = true, BrowR = true,
	EarL = true, EarR = true, Mouth = true, Nose = true, CheekL = true, CheekR = true,
	Cap = true, Brim = true, HardHat = true, HatBrim = true, Hair = true, Beard = true,
	HairBun = true, HairBack = true, GlassL = true, GlassR = true, GlassBridge = true,
	SideburnL = true, SideburnR = true }
local function updateNPCs(dt)
	npcClock += dt
	npcFrame += 1
	local now = os.clock()
	-- player positions once per frame (head-look / wave / far-skip)
	local ppos = {}
	for player in pairs(playerData) do
		local hrp = hrpOf(player)
		if hrp then table.insert(ppos, hrp.Position) end
	end
	for ni, n in ipairs(npcs) do
		local wx0, wz0 = n.baseOff.x + n.x, n.baseOff.z + n.z
		local nearDist = 1e9
		for _, pp in ipairs(ppos) do
			local dd = math.sqrt((pp.X - wx0) ^ 2 + (pp.Z - wz0) ^ 2)
			if dd < nearDist then nearDist = dd end
		end
		-- perf: far idle NPCs animate at 1/4 rate; reactions always run
		local reacting = n.reaction and now >= (n.reactAt or 0) and now < n.reactionUntil
		if not reacting and not n.patrol and nearDist > 200 and (npcFrame + ni) % 4 ~= 0 then
			continue
		end
		if n.patrol then
			local pts = n.patrol
			n.seg = n.seg or 1; n.t = n.t or 0
			local a = pts[n.seg]; local b = pts[n.seg % #pts + 1]
			local segLen = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
			-- round 8 schedule: hub crew slows at dusk/night
			n.t += dt * 5.2 * (n.site and 1 or R8.npcSpeed) / math.max(segLen, 1)
			if n.t >= 1 then n.t = 0; n.seg = n.seg % #pts + 1; a = pts[n.seg]; b = pts[n.seg % #pts + 1] end
			n.x = a[1] + (b[1] - a[1]) * n.t
			n.z = a[2] + (b[2] - a[2]) * n.t
			n.ry = math.atan2(b[1] - a[1], b[2] - a[2])
			n.moving = true
		end
		-- greeting wave when a player walks up (crew + host, cooldown)
		if not reacting and nearDist < 11 and now - (n.waveAt or 0) > 14 then
			n.waveAt = now; n.reaction = "wave"; n.reactAt = now; n.reactionUntil = now + 1.8; reacting = true
			npcSay(n, n.site and "Hey! Route's going well?" or "Hey! TAKE A JOB has fresh routes.", 2.8)
		end
		-- speech bubble: show only near players, toggle only on change
		if n.bubble then
			local show = n.sayText and now >= (n.sayAt or 0) and now < (n.sayUntil or 0) and nearDist < 95
			local key = show and n.sayText or nil
			if key ~= n.sayShown then
				n.sayShown = key
				n.bubble.Enabled = key ~= nil
				if key then n.bubbleLabel.Text = key end
			end
		end
		local kind = reacting and n.reaction or nil
		local bob = n.moving and math.abs(math.sin(npcClock * 7 + n.phase)) * 0.22 or math.sin(npcClock * 1.6 + n.phase) * 0.05
		if kind == "cheer" then bob += math.abs(math.sin(npcClock * 9 + n.phase)) * 0.55 end
		local swing = n.moving and math.sin(npcClock * 7 + n.phase) * 0.85 or 0
		-- head-look: turn head group toward nearest player within 20
		local lookYaw = 0
		if nearDist < 20 then
			for _, pp in ipairs(ppos) do
				local dd = math.sqrt((pp.X - wx0) ^ 2 + (pp.Z - wz0) ^ 2)
				if dd == nearDist then
					local want = math.atan2(pp.X - wx0, pp.Z - wz0) - n.ry
					while want > math.pi do want -= math.pi * 2 end
					while want < -math.pi do want += math.pi * 2 end
					lookYaw = math.clamp(want, -0.85, 0.85)
				end
			end
		end
		local c, s = math.cos(n.ry), math.sin(n.ry)
		for name, rec in pairs(n.parts) do
			local lx, ly, lz = rec.lx, rec.ly, rec.lz
			if name == "LegL" or name == "ShoeL" or name == "KneeL" or name == "BootCuffL" then lz += swing
			elseif name == "LegR" or name == "ShoeR" or name == "KneeR" or name == "BootCuffR" then lz -= swing
			elseif name == "ArmL" or name == "HandL" or name == "CuffL" then lz -= swing * 0.7
			elseif name == "ArmR" or name == "HandR" or name == "CuffR" or name == "GrabPole" or name == "GrabHead" then lz += swing * 0.7 end
			if n.verb == "sort" and not kind and not n.moving then
			-- crewB verb cycle: reach down to table, lift can, swing to bin
			local cyc = (npcClock * 0.55 + n.phase) % 1
			local dip = cyc < 0.45 and math.sin(cyc / 0.45 * math.pi) or 0
			local swingSide = cyc >= 0.45 and math.sin((cyc - 0.45) / 0.55 * math.pi) or 0
			if name == "ArmR" or name == "HandR" or name == "CuffR" or name == "GrabPole" or name == "GrabHead" then
				lz += dip * 1.5; ly -= dip * 0.9; lx -= swingSide * 0.8; ly += swingSide * 0.5
			elseif name == "ArmL" or name == "HandL" or name == "CuffL" then
				lz += dip * 0.5; ly -= dip * 0.3
			elseif HEAD_PARTS[name] then ly -= dip * 0.22; lz += dip * 0.3 end
		end
		if kind == "cheer" and (name == "ArmL" or name == "HandL" or name == "CuffL"
				or name == "ArmR" or name == "HandR" or name == "CuffR") then
				ly += 2.3; lx += (lx < 0 and -0.55 or 0.55)
			elseif kind == "wave" and (name == "ArmR" or name == "HandR" or name == "CuffR") then
				ly += 2.2; lx += 0.7 + math.sin(npcClock * 11) * 0.35
			elseif kind == "point" and (name == "ArmR" or name == "HandR" or name == "CuffR") then
				ly += 0.9; lz += 1.7
			elseif kind == "wince" and HEAD_PARTS[name] then
				lx += math.sin(npcClock * 26) * 0.14; ly -= 0.18
			end
			if HEAD_PARTS[name] and lookYaw ~= 0 then
				local lc, ls = math.cos(lookYaw), math.sin(lookYaw)
				lx, lz = lx * lc + lz * ls, -lx * ls + lz * lc
			end
			local wx = n.baseOff.x + n.x + lx * c + lz * s
			local wz = n.baseOff.z + n.z - lx * s + lz * c
			rec.p.CFrame = CFrame.new(wx, ly + bob, wz) * CFrame.Angles(0, n.ry + (HEAD_PARTS[name] and lookYaw or 0), 0)
		end
	end
end
-- pair chatter: the two patrol crew swap lines when their routes cross
local CHATTER = {
	{ "Festival route still pays best.", "Only if your accuracy holds up." },
	{ "Saw a golden can by the park bench.", "You sort it or just admire it?" },
	{ "Compactor ram's been oiled.", "Good - last bale came out lopsided." },
	{ "Dispatch put the new route map up.", "About time. I got lost Tuesday." },
}
local chatterIdx = 0
local function updateChatter(now)
	local walkers = {}
	for _, n in ipairs(npcs) do if n.patrol and not n.site then table.insert(walkers, n) end end
	if #walkers < 2 then return end
	local a, b = walkers[1], walkers[2]
	local dx, dz = a.x - b.x, a.z - b.z
	if dx * dx + dz * dz < 18 * 18 and now - (a.chatterAt or 0) > 30 then
		a.chatterAt = now; b.chatterAt = now
		chatterIdx += 1
		local pair = CHATTER[1 + (chatterIdx - 1) % #CHATTER]
		npcSay(a, pair[1], 3.6)
		b.sayText = pair[2]; b.sayUntil = now + 7.4 -- reply lands after a beat (bubble shows when its window opens below)
		b.sayAt = now + 3.8
	end
end
local fallClock = 0
RunService.Heartbeat:Connect(function(dt)
	fallClock += dt or 0.016
	if fallClock > 1 then fallClock = 0
		for player, d in pairs(playerData) do
			local hrp = hrpOf(player)
			if hrp and hrp.Position.Y < -25 then
				teleport(player, d.site and V(d.site.ox + d.site.def.spawn[1], 4, d.site.oz + d.site.def.spawn[2]) or V(HUB_SPAWN.X, 4, HUB_SPAWN.Z))
				toast(player, "Back on solid ground - progress is saved.")
			end
		end
	end
	updateCarried()
	updateNPCs(math.min(dt or 0.016, 0.1))
	updateChatter(os.clock())
end)
task.spawn(function()
	while true do
		task.wait(CONFIG.AutosaveInterval)
		for p in pairs(playerData) do saveData(p) end
	end
end)
---------------------------------------------------------------- JOIN / LEAVE
local function onCharacter(player)
	task.wait(0.1)
	if vehicle.byPlayer[player] then vehicle.exit(player, false, true) end
	local d = playerData[player]
	if d and d.site and d.diedOnce and ((d.streak or 0) > 0 or (d.carried and d.carried.heavy)) then
		d.streak = 0
		toast(player, d.carried and d.carried.heavy
			and "Back on your feet - still dragging the heavy load. Streak reset."
			or "Back on your feet at the crew spawn. Streak reset, progress kept.")
	end
	if d then d.diedOnce = true end
	if d and d.site then
		teleport(player, V(d.site.ox + d.site.def.spawn[1], 4, d.site.oz + d.site.def.spawn[2]))
	else
		teleport(player, V(HUB_SPAWN.X, 4, HUB_SPAWN.Z))
	end
	applySpeed(player)
	buildClaw(player)
	sendState(player)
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
	loadData(player)
	local ls = Instance.new("Folder"); ls.Name = "leaderstats"; ls.Parent = player
	local coins = Instance.new("IntValue"); coins.Name = "Coins"; coins.Parent = ls
	local level = Instance.new("IntValue"); level.Name = "Level"; level.Parent = ls
	task.spawn(function()
		while playerData[player] do
			local d = playerData[player]
			coins.Value = d.coins; level.Value = d.level
			task.wait(1)
		end
	end)
	player.CharacterAdded:Connect(function() onCharacter(player) end)
	if player.Character then onCharacter(player) end
	if CONFIG.refreshWorkerRigs then CONFIG.refreshWorkerRigs(player) end
	sendState(player)
	local d0 = playerData[player]
	if d0 and not d0.seen.welcome then
		markSeen(player, "welcome")
		toast(player, "Welcome! Starter coins: GEAR SHOP Longer Grabber (50), then TAKE A JOB - Fresh Mart Lot.")
	else
		-- resume clarity on rejoin: name any saved route waiting
		local waiting = nil
		if d0 then for _, def in ipairs(JOB_DEFS) do
			local sv = d0.saved[def.id]
			if sv and sv.collected and #sv.collected > 0 then
				waiting = string.format("%s saved at %.1f%% - RESUME it from TAKE A JOB.", def.title, #sv.collected / def.count * 100)
				break
			end
		end end
		toast(player, waiting or "Welcome back to City Cleanup! TAKE A JOB has your routes.")
	end
end
Players.PlayerAdded:Connect(onPlayerJoined)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(onPlayerJoined, player) end
Players.PlayerRemoving:Connect(function(player) joinedPlayers[player] = nil end)
end
Players.PlayerRemoving:Connect(function(player)
	local d = playerData[player]
	if d and CONFIG.refreshWorkerRigs then local keep = d.workers; d.workers = {}; CONFIG.refreshWorkerRigs(player); d.workers = keep end
	removeFromBigQueue(player)
	coopInvites[player] = nil
	coopDeclines[player] = nil
	for t, inv in pairs(coopInvites) do
		if inv.from == player then coopInvites[t] = nil end
	end
	for _, row in pairs(coopDeclines) do row[player] = nil end
	if vehicle.byPlayer[player] then vehicle.exit(player, false, true) end
	local freedBig = false
	if d then
		if d.site and (d.site.player ~= player or #siteMembers(d.site) > 1) then
			-- co-op disconnect: partner detaches / owner promotes partner
			coopLeave(player, false)
		elseif d.site then
			freedBig = d.site.def.tier == "big"
			dropCarried(player, true)
			local idx = {}
			for _, e in ipairs(d.site.items) do if e.state == "gone" then table.insert(idx, e.index) end end
			d.saved[d.site.def.id] = { collected = idx, correct = d.site.correct,
				attempts = d.site.attempts, finaleDone = d.site.finaleDone, crushed = d.site.crushed == true,
			goldenIndex = d.site.goldenIndex, goldenClaimed = d.site.goldenClaimed == true }
			teardownSite(d.site)
			activeSites[player] = nil
		end
		saveData(player)
		playerData[player] = nil
	end
	if freedBig then promoteBigQueue() end
end)
game:BindToClose(function()
	for p in pairs(playerData) do saveData(p) end
end)
local _hok, _herr = pcall(buildHub); if not _hok then warn('[spawn-fix] buildHub FAILED', _herr) end
-- Round 8 environment loop (1s poll + smooth clock): seasonal
-- toggles, day/night lighting with readability floor, work lights,
-- NPC schedule phases, weather flag broadcast. All OFF by default;
-- turning day/night off restores the shipped afternoon exactly.
do
	local function attrBool(name, fallback)
		local ok, v = pcall(function() return Workspace:GetAttribute(name) end)
		if ok and type(v) == "boolean" then return v end
		return fallback
	end
	local function phaseFor(clock)
		if clock < 8 then return "morning"
		elseif clock < 17 then return "day"
		elseif clock < 18.8 then return "evening"
		else return "night" end
	end
	local function applyLighting(clock)
		-- sun factor 0..1 across the clamped clock; ambient floor
		-- keeps bins/signs readable at the darkest point.
		local t = (clock - CONFIG.DayNight.MinClock)
			/ (CONFIG.DayNight.MaxClock - CONFIG.DayNight.MinClock)
		local sun = math.sin(math.clamp(t, 0, 1) * math.pi)
		Lighting.ClockTime = clock
		Lighting.Brightness = 1.5 + sun * 1.1
		local amb = 92 + math.floor(sun * 62)
		Lighting.Ambient = Color3.fromRGB(amb + 22, amb + 8, amb - 12)
		Lighting.OutdoorAmbient = Color3.fromRGB(amb + 36, amb + 24, amb + 2)
		Lighting.FogColor = sun > 0.35 and Color3.fromRGB(255, 218, 178)
			or Color3.fromRGB(214, 168, 150)
		local lit = clock >= 17.4 or clock <= 7.2
		if R8.litApplied ~= lit then
			R8.litApplied = lit
			for _, head in ipairs(R8.workLights) do
				head.Material = lit and Enum.Material.Neon or Enum.Material.Glass
				head.Color = lit and Color3.fromRGB(255, 226, 170)
					or Color3.fromRGB(226, 230, 224)
			end
		end
	end
	local function restoreLighting()
		Lighting.ClockTime = 14.7; Lighting.Brightness = 2.6
		Lighting.Ambient = Color3.fromRGB(168, 152, 130)
		Lighting.OutdoorAmbient = Color3.fromRGB(192, 176, 152)
		Lighting.FogColor = Color3.fromRGB(255, 218, 178)
		if R8.litApplied then
			R8.litApplied = false
			for _, head in ipairs(R8.workLights) do
				head.Material = Enum.Material.Glass
				head.Color = Color3.fromRGB(226, 230, 224)
			end
		end
	end
	local function applySchedule(phase)
		if R8.phaseApplied == phase then return end
		R8.phaseApplied = phase
		R8.npcSpeed = phase == "night" and 0.45
			or phase == "evening" and 0.75 or 1
		-- hub walkers change routes by phase: yard by day, plaza +
		-- trophy hall in the evening, short spawn loop at night.
		local routes = {
			day = nil, -- restore each walker's own day patrol
			morning = { { -60, 40 }, { 60, 40 }, { 60, 78 }, { -60, 78 } },
			evening = { { -40, 52 }, { 62, 52 }, { 62, 72 }, { -40, 72 } },
			night = { { -26, 58 }, { 26, 58 }, { 26, 76 }, { -26, 76 } },
		}
		for _, n in ipairs(npcs) do
			if n.patrol and not n.site then
				n.patrolDay = n.patrolDay or n.patrol
				n.patrol = routes[phase] or n.patrolDay
				n.seg, n.t = 1, 0
			end
		end
	end
	local lastBeat = os.clock()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local dt = math.min(now - lastBeat, 0.25); lastBeat = now
		-- smooth clock advance between 1s polls
		if R8.dayNightOn then
			local span = CONFIG.DayNight.MaxClock - CONFIG.DayNight.MinClock
			local rate = span / (CONFIG.DayNight.CycleMinutes * 60)
			R8.clock += rate * dt * R8.clockDir
			if R8.clock >= CONFIG.DayNight.MaxClock then
				R8.clock = CONFIG.DayNight.MaxClock; R8.clockDir = -1
			elseif R8.clock <= CONFIG.DayNight.MinClock then
				R8.clock = CONFIG.DayNight.MinClock; R8.clockDir = 1
			end
			applyLighting(R8.clock)
			R8.phase = phaseFor(R8.clock)
			applySchedule(R8.phase)
		end
		if now - R8.pollAt < 1 then return end
		R8.pollAt = now
		syncSeasonal(); syncSeason2()
		local dn = attrBool("DayNightEnabled", CONFIG.DayNight.Enabled)
		local wx = attrBool("WeatherEnabled", CONFIG.Weather.Enabled)
		if dn ~= R8.dayNightOn then
			R8.dayNightOn = dn
			if dn then
				R8.clockDir = R8.clockDir or 1
				applyLighting(R8.clock)
			else
				R8.phase = "day"; applySchedule("day"); restoreLighting()
			end
			broadcastState()
		end
		if dn then -- harness/Bobby can pin the clock for a look
			local ok, pin = pcall(function()
				return Workspace:GetAttribute("DayNightClock") end)
			if ok and type(pin) == "number" and pin == pin then
				R8.clock = math.clamp(pin, CONFIG.DayNight.MinClock,
					CONFIG.DayNight.MaxClock)
				applyLighting(R8.clock)
				R8.phase = phaseFor(R8.clock)
				applySchedule(R8.phase)
			end
		end
		if wx ~= R8.weatherOn then
			R8.weatherOn = wx
			broadcastState() -- clients start/stop local drizzle
		end
	end)
end
local hubParts = 0
for _, d in ipairs(world:GetDescendants()) do if d:IsA("BasePart") then hubParts += 1 end end
print(string.format("HUBSTATS parts=%d jobs=%d", hubParts, #JOB_DEFS))
broadcastState()

-- ===== REF-BAR PASS (2026-12-31, Bobby sand-sim reference) =====
-- Vibrant saturated warm market dressing at spawn: striped-awning
-- stalls, banners, lanterns, crates/sacks/coin stacks, NPC keeper,
-- sell scale, patterned plaza tiles, pennant string. Visual only:
-- no prompts, no PointLights, no collision/query/touch, no economy.
;(function()
	local WS = game:GetService("Workspace")
	if not WS:FindFirstChild("RefBarMarket") then
		local root = Instance.new("Model"); root.Name = "RefBarMarket"
		root.Parent = WS:FindFirstChild("TrashCleanupWorld") or WS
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
				stall(43, 54, -1.337, GREEN, CREAM, BLUE, "SORT + SELL", "trash", GREEN, YELLOW)
		stall(-43, 63, 1.594, BLUE, CREAM, GREEN, "GEAR UP", "trash", BLUE, GREEN)
		sellScale(37, 65, -1.65, "trash")
				plaza(13, 60, 0.1, 3, 2, 3.6); plaza(-16, 63, 0.1, 3, 2, 3.6) -- workb side strips
				pennantString(-30, 37, -6, 37, 12)
				lanternPole(12, 58)
		lanternPole(-12, 66)
		lanternPole(-24, 40)
		lanternPole(-4, 40)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("REFBAR market parts=%d", n))
	end
end)()

-- ============================================================
-- WORKB detail loops (visual-only, non-collide/query/touch):
-- 1) job-board awning + route easel (spawn read)
-- 2) modeled forklift / recycling truck / tires / barrels / pallets
-- 3) skyline + crane horizon, practice target, tree puffs
-- ============================================================
do
	local WS = workspace
	local parent = WS:FindFirstChild("TrashCleanupWorld") or WS
	if not parent:FindFirstChild("WorkBDressing") then
		local root = Instance.new("Model"); root.Name = "WorkBDressing"; root.Parent = parent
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
		local GREEN = Color3.fromRGB(30, 170, 100)
		local CREAM = Color3.fromRGB(255, 240, 214)
		local GOLD = Color3.fromRGB(255, 196, 64)
		local BLUE = Color3.fromRGB(52, 140, 230)
		local RED = Color3.fromRGB(226, 72, 52)
		local STEEL = Color3.fromRGB(96, 104, 112)
		local DARK = Color3.fromRGB(44, 48, 52)
		-- (board awning/easel removed Jan 1 with the job board)
		-- 2) forklift (east yard, clear of shop anchor lane)
		local fx, fz = 52, 38
		B("ForkBody", Vector3.new(7.5, 3.2, 4.2), fx, 2.6, fz, GOLD, Enum.Material.Metal)
		B("ForkCounter", Vector3.new(2.2, 3.6, 4.2), fx + 4.4, 2.8, fz, Color3.fromRGB(232, 160, 40), Enum.Material.Metal)
		B("ForkSeat", Vector3.new(2.4, 0.7, 2.6), fx + 1.2, 4.6, fz, DARK, Enum.Material.SmoothPlastic)
		B("ForkSeatBack", Vector3.new(0.6, 2.6, 2.6), fx + 2.5, 5.9, fz, DARK, Enum.Material.SmoothPlastic)
		for _, cx in ipairs({ -1.8, 3.2 }) do for _, cz in ipairs({ -1.8, 1.8 }) do
			B("ForkCagePost", Vector3.new(8.6, 0.4, 0.4), fx + cx, 6.4, fz + cz, DARK, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end end
		B("ForkCageRoof", Vector3.new(6.4, 0.4, 4.4), fx + 0.7, 10.9, fz, DARK, Enum.Material.Metal)
		for _, mz in ipairs({ -1.7, 1.7 }) do
			B("ForkMast", Vector3.new(11.5, 0.55, 0.55), fx - 4.6, 6.2, fz + mz, STEEL, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			B("ForkTine", Vector3.new(5.2, 0.32, 0.8), fx - 7.2, 0.55, fz + mz, STEEL, Enum.Material.Metal)
		end
		B("ForkCarriage", Vector3.new(0.5, 3.4, 4.4), fx - 4.9, 2.6, fz, STEEL, Enum.Material.Metal)
		B("ForkPallet", Vector3.new(4.6, 0.5, 4.4), fx - 7.4, 1.0, fz, Color3.fromRGB(172, 134, 88), Enum.Material.WoodPlanks)
		for i = 0, 3 do
			B("ForkCrate", Vector3.new(2.0, 2.0, 2.0), fx - 8.2 + (i % 2) * 2.2, 2.3 + math.floor(i / 2) * 2.1, fz - 1 + (i % 2) * 2,
				({ GREEN, BLUE, CREAM, GOLD })[i + 1], Enum.Material.SmoothPlastic, nil, 0, i * 0.3, 0)
		end
		for _, wx in ipairs({ -2.8, 3.4 }) do for _, wz in ipairs({ -2.3, 2.3 }) do
			B("ForkWheel", Vector3.new(0.9, 2.5, 2.5), fx + wx, 1.25, fz + wz, DARK, Enum.Material.Rubber, "Cyl", math.pi / 2, 0, 0)
			B("ForkHub", Vector3.new(1.0, 1.1, 1.1), fx + wx, 1.25, fz + wz, GOLD, Enum.Material.Metal, "Cyl", math.pi / 2, 0, 0)
		end end
		B("ForkBeacon", Vector3.new(0.8, 0.8, 0.8), fx + 0.7, 11.6, fz, RED, Enum.Material.Neon, "Ball")
		-- recycling truck (west yard)
		local tx, tz = -56, 34
		B("TruckBed", Vector3.new(17, 6.4, 7.2), tx - 2, 5.2, tz, GREEN, Enum.Material.Metal)
		B("TruckBedStripe", Vector3.new(17.2, 1.3, 7.4), tx - 2, 6.9, tz, CREAM, Enum.Material.SmoothPlastic)
		B("TruckCab", Vector3.new(6.4, 5.6, 7.0), tx + 10.4, 4.6, tz, Color3.fromRGB(24, 140, 84), Enum.Material.Metal)
		B("TruckGlass", Vector3.new(0.5, 2.8, 6.2), tx + 13.7, 6.0, tz, Color3.fromRGB(170, 220, 240), Enum.Material.Glass)
		B("TruckBumper", Vector3.new(1.2, 1.6, 7.2), tx + 14.1, 1.9, tz, STEEL, Enum.Material.Metal)
		for i = 0, 3 do
			B("TruckBin", Vector3.new(3.4, 3.0, 3.2), tx - 7.5 + i * 3.9, 9.9, tz,
				({ BLUE, GOLD, RED, GREEN })[i + 1], Enum.Material.Metal, nil, 0, i * 0.16, 0)
		end
		for _, wx in ipairs({ -8, -2.5, 10.5 }) do for _, wz in ipairs({ -3.8, 3.8 }) do
			B("TruckWheel", Vector3.new(1.1, 3.3, 3.3), tx + wx, 1.65, tz + wz, DARK, Enum.Material.Rubber, "Cyl", math.pi / 2, 0, 0)
		end end
		B("TruckLight", Vector3.new(0.7, 0.9, 1.1), tx + 14.2, 3.4, tz - 2.4, Color3.fromRGB(255, 240, 190), Enum.Material.Neon)
		B("TruckLight", Vector3.new(0.7, 0.9, 1.1), tx + 14.2, 3.4, tz + 2.4, Color3.fromRGB(255, 240, 190), Enum.Material.Neon)
		-- tire stacks, barrels, pallets
		for s = 0, 2 do
			for i = 0, 2 do
				B("Tire", Vector3.new(1.15, 3.1, 3.1), 24 + s * 4.2, 0.75 + i * 1.2, 30,
					DARK, Enum.Material.Rubber, "Cyl", 0, 0, math.pi / 2)
			end
		end
		for i = 0, 4 do
			B("Barrel", Vector3.new(3.4, 2.5, 2.5), 13 + (i % 3) * 3.1, 1.9, 34 + math.floor(i / 3) * 3.1,
				({ BLUE, GREEN, GOLD, RED, STEEL })[i + 1], Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
			B("BarrelBand", Vector3.new(0.4, 2.65, 2.65), 13 + (i % 3) * 3.1, 2.6, 34 + math.floor(i / 3) * 3.1,
				CREAM, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		end
		for i = 0, 2 do
			B("Pallet", Vector3.new(5.2, 0.55, 5.2), -36, 0.55 + i * 0.75, 30,
				Color3.fromRGB(172, 134, 88), Enum.Material.WoodPlanks, nil, 0, i * 0.22, 0)
		end
		-- practice target: can on crate + gold ring (verb tease, off path)
		B("PracticeCrate", Vector3.new(3.2, 3.2, 3.2), 9, 1.8, 68, Color3.fromRGB(172, 134, 88), Enum.Material.WoodPlanks, nil, 0, 0.4, 0)
		B("PracticeCan", Vector3.new(1.7, 1.15, 1.15), 9, 4.3, 68, BLUE, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		B("PracticeRing", Vector3.new(0.18, 6.4, 6.4), 9, 0.62, 68, GOLD, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
		-- 3) skyline + crane
		local skyCols = { Color3.fromRGB(170, 205, 225), Color3.fromRGB(240, 200, 150),
			Color3.fromRGB(190, 225, 200), Color3.fromRGB(245, 215, 175), Color3.fromRGB(205, 190, 230) }
		for i = 0, 6 do
			local bx, bh = -105 + i * 35, 24 + (i * 11) % 20
			B("Skyline", Vector3.new(26, bh, 20), bx, bh / 2, -118, skyCols[i % 5 + 1], Enum.Material.Concrete)
			B("SkylineCornice", Vector3.new(28, 1.4, 22), bx, bh + 0.7, -118, CREAM, Enum.Material.Marble)
			B("SkylineParapet", Vector3.new(27, 2.0, 1.1), bx, bh + 2.2, -108.2, skyCols[i % 5 + 1], Enum.Material.Brick)
			B("SkylineRoofBox", Vector3.new(7, 3.2, 6), bx - 6, bh + 3.0, -120, STEEL, Enum.Material.Metal)
			B("SkylinePlinth", Vector3.new(27.5, 2.2, 21.5), bx, 1.1, -118, Color3.fromRGB(196, 186, 170), Enum.Material.Slate)
			for r = 0, math.floor(bh / 7.5) - 1 do
				B("SkylineBand", Vector3.new(26.7, 0.6, 20.7), bx, 5.6 + r * 7.5, -118, CREAM, Enum.Material.Marble)
				for wx = -1, 1 do
					local lit = (r * 3 + wx + i) % 3 ~= 0
					B("SkylineWinFrame", Vector3.new(4.6, 5.4, 0.55), bx + wx * 7.6, 8.9 + r * 7.5, -107.85, CREAM, Enum.Material.Marble)
					B("SkylineWindow", Vector3.new(3.8, 4.6, 0.45), bx + wx * 7.6, 8.9 + r * 7.5, -107.7,
						lit and Color3.fromRGB(255, 232, 175) or Color3.fromRGB(140, 195, 225),
						lit and Enum.Material.Neon or Enum.Material.Glass)
					B("SkylineMullion", Vector3.new(0.32, 4.6, 0.55), bx + wx * 7.6, 8.9 + r * 7.5, -107.62, CREAM, Enum.Material.Marble)
					B("SkylineSill", Vector3.new(5.2, 0.55, 1.0), bx + wx * 7.6, 6.05 + r * 7.5, -107.7, CREAM, Enum.Material.Marble)
				end
			end
			B("SkylineShopGlass", Vector3.new(15, 5.2, 0.5), bx - 3, 4.2, -107.8, Color3.fromRGB(170, 220, 240), Enum.Material.Glass)
		end
		B("CraneMast", Vector3.new(38, 1.6, 1.6), 84, 19, -52, GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		B("CraneJib", Vector3.new(34, 1.3, 1.3), 70, 37.5, -52, GOLD, Enum.Material.Metal)
		B("CraneCounter", Vector3.new(9, 3.4, 3.4), 90, 36.4, -52, STEEL, Enum.Material.Metal)
		B("CraneCable", Vector3.new(17, 0.22, 0.22), 58, 28.5, -52, DARK, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		B("CraneLoad", Vector3.new(5.5, 4.2, 5.5), 58, 17.5, -52, GREEN, Enum.Material.Metal, nil, 0, 0.4, 0)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKB trash dressing parts=%d", n))
	end
end

-- WORKB frat-reference street/interior texture detail (visual only)
do
	local WS = workspace
	local parent = (WS:FindFirstChild("TrashCleanupWorld") or WS)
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
				B("GrassTuft", Vector3.new(0.5, 1.5, 1.1),
					cx + math.cos(a) * r, 1.0, cz + math.sin(a) * r,
					i % 2 == 0 and TUFT or Color3.fromRGB(64, 172, 76),
					Enum.Material.Grass, "Wedge", 0, a, 0.18)
			end
		end

		brickWalk(-18, 52, 30, 0); brickWalk(20, 62, 26, 0.5)
		pickets(-40, 70, 26, 0); pickets(38, 70, 22, 0)
		tufts(-30, 60, 16, 10); tufts(28, 56, 14, 9); tufts(0, 76, 12, 15)
		-- mailbox + hydrant (street furniture)
		B("MailboxPost", Vector3.new(3.2, 0.5, 0.5), -8, 1.9, 70, Color3.fromRGB(90, 64, 44), Enum.Material.Wood, "Cyl", 0, 0, math.pi / 2)
		B("Mailbox", Vector3.new(3.4, 2.0, 2.0), -8, 4.2, 70, Color3.fromRGB(52, 110, 200), Enum.Material.Metal)
		B("MailboxTop", Vector3.new(3.4, 1.0, 2.0), -8, 5.5, 70, Color3.fromRGB(64, 130, 220), Enum.Material.Metal, "Ball")
		B("MailboxFlag", Vector3.new(0.24, 1.6, 0.7), -6.2, 5.4, 70, Color3.fromRGB(226, 56, 44), Enum.Material.Metal)
		B("HydrantBody", Vector3.new(2.4, 1.3, 1.3), 14, 1.5, 70, Color3.fromRGB(226, 72, 52), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
		B("HydrantCap", Vector3.new(1.1, 1.1, 1.1), 14, 3.1, 70, Color3.fromRGB(255, 196, 64), Enum.Material.Metal, "Ball")
		B("HydrantSide", Vector3.new(0.8, 0.8, 2.2), 14, 2.0, 70, Color3.fromRGB(200, 60, 44), Enum.Material.Metal, "Cyl", math.pi / 2, 0, 0)
		-- cobble patches on depot apron
		for i = 0, 17 do
			B("Cobble", Vector3.new(2.6, 0.2, 2.0), -30 + (i % 6) * 5.4, 0.5, 30 + math.floor(i / 6) * 4.2,
				i % 2 == 0 and Color3.fromRGB(150, 152, 158) or Color3.fromRGB(132, 136, 144),
				Enum.Material.Cobblestone, nil, 0, i * 0.37, 0)
		end

		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("WORKB frat dressing parts=%d", n))
	end
end

-- ============================================================
-- DEEP ROUND: depot apron texture (expansion joints, painted
-- walkways/bays, stains), hedges/planters, crane lattice.
-- Visual only, non-collide/query/touch.
-- ============================================================
do
	local WS = workspace
	local parent = (WS:FindFirstChild("TrashCleanupWorld") or WS)
	if not parent:FindFirstChild("DeepRoundDressing") then
		local root = Instance.new("Model"); root.Name = "DeepRoundDressing"; root.Parent = parent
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
		local function beam(name, x1, y1, z1, x2, y2, z2, thick, color, mat)
			local a, b = Vector3.new(x1, y1, z1), Vector3.new(x2, y2, z2)
			local p = Instance.new("Part")
			p.Name = name; p.Size = Vector3.new(thick, thick, (b - a).Magnitude)
			p.CFrame = CFrame.lookAt((a + b) / 2, b)
			p.Color = color; p.Material = mat or Enum.Material.Metal
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
			p.CastShadow = false; p.Parent = root
			return p
		end
		local JOINT = Color3.fromRGB(120, 122, 126)
		local PAINT = Color3.fromRGB(250, 205, 92)
		local GREEN = Color3.fromRGB(52, 150, 76)
		local GREEN2 = Color3.fromRGB(76, 182, 96)
		-- apron expansion joints + stains (flat grey -> textured concrete)
		for i = 0, 10 do
			B("ApronJoint", Vector3.new(0.32, 0.1, 64), -50 + i * 10, 0.56, 44, JOINT, Enum.Material.Concrete)
			B("ApronJoint", Vector3.new(104, 0.1, 0.32), 0, 0.56, 14 + i * 6.4, JOINT, Enum.Material.Concrete)
		end
		for i = 1, 26 do
			local sx, sz = -46 + (i * 37) % 94, 16 + (i * 29) % 56
			B("ApronStain", Vector3.new(0.08, 2.6 + (i % 4), 2.6 + (i % 4)), sx, 0.58, sz,
				i % 2 == 0 and Color3.fromRGB(150, 152, 156) or Color3.fromRGB(168, 166, 160),
				Enum.Material.Concrete, "Cyl", 0, 0, math.pi / 2)
		end
		-- painted pedestrian walkway spawn->board + truck bays
		for i = 0, 9 do
			B("WalkwayStripe", Vector3.new(5.5, 0.12, 1.1), 0, 0.6, 74 - i * 4.6, PAINT, Enum.Material.SmoothPlastic)
		end
		for _, sx in ipairs({ -3.4, 3.4 }) do
			B("WalkwayEdge", Vector3.new(0.55, 0.12, 46), sx, 0.6, 53, PAINT, Enum.Material.SmoothPlastic)
		end
		for bIdx = 0, 2 do
			local bx = 26 + bIdx * 15
			B("BayLine", Vector3.new(0.6, 0.12, 20), bx - 6, 0.6, 22, Color3.fromRGB(245, 245, 240), Enum.Material.SmoothPlastic)
			B("BayLine", Vector3.new(0.6, 0.12, 20), bx + 6, 0.6, 22, Color3.fromRGB(245, 245, 240), Enum.Material.SmoothPlastic)
			B("BayStop", Vector3.new(8, 0.9, 1.1), bx, 0.95, 13.5, Color3.fromRGB(250, 205, 92), Enum.Material.Concrete)
		end
		-- hedges + planters along depot edges
		for _, sx in ipairs({ -1, 1 }) do
			B("DepotHedge", Vector3.new(3, 2.4, 52), sx * 54, 1.2, 44, Color3.fromRGB(44, 138, 70), Enum.Material.Grass)
			for i = 0, 6 do
				B("DepotHedgeTop", Vector3.new(3.5, 1.6, 7.4), sx * 54, 2.9, 22 + i * 7.4,
					i % 2 == 0 and GREEN2 or GREEN, Enum.Material.Grass, "Ball")
			end
			for i = 0, 2 do
				local px, pz = sx * (16 + i * 15), 76
				B("PlanterBox", Vector3.new(7, 1.7, 3.2), px, 0.85, pz, Color3.fromRGB(196, 110, 84), Enum.Material.Brick)
				B("PlanterSoil", Vector3.new(6.6, 0.4, 2.8), px, 1.8, pz, Color3.fromRGB(110, 72, 44), Enum.Material.Ground)
				for f = 1, 5 do
					B("PlanterFlower", Vector3.new(1.05, 0.6, 1.05), px - 2.6 + f * 1.3, 3.2, pz,
						({ Color3.fromRGB(226, 72, 52), PAINT, Color3.fromRGB(244, 130, 170), Color3.fromRGB(255,244,224) })[f % 4 + 1],
						Enum.Material.SmoothPlastic, "Ball")
					B("PlanterLeaf", Vector3.new(1.5, 0.9, 1.5), px - 3.2 + f * 1.3, 2.5, pz, GREEN, Enum.Material.Grass, "Ball")
				end
			end
		end
		-- crane lattice mast + jib ties (was single poles)
		for i = 0, 6 do
			local y0, y1 = 1 + i * 5.4, 1 + (i + 1) * 5.4
			beam("CraneLattice", 82.4, y0, -53.6, 85.6, y1, -53.6, 0.34, Color3.fromRGB(250, 205, 92))
			beam("CraneLattice", 85.6, y0, -53.6, 82.4, y1, -53.6, 0.34, Color3.fromRGB(250, 205, 92))
			beam("CraneLatticeSide", 85.6, y0, -53.6, 85.6, y1, -50.4, 0.34, Color3.fromRGB(240, 190, 80))
			B("CraneRing", Vector3.new(4.2, 0.5, 4.2), 84, y0, -52, Color3.fromRGB(120, 90, 40), Enum.Material.Metal)
		end
		beam("CraneTie", 84, 39.5, -52, 55, 37.8, -52, 0.3, Color3.fromRGB(70, 74, 82))
		beam("CraneTie", 84, 39.5, -52, 93, 37.8, -52, 0.3, Color3.fromRGB(70, 74, 82))
		B("CraneCab", Vector3.new(4.4, 4.2, 4.4), 84, 35.2, -48.6, Color3.fromRGB(64, 170, 160), Enum.Material.Metal)
		B("CraneCabGlass", Vector3.new(3.6, 2.2, 0.4), 84, 35.9, -46.3, Color3.fromRGB(170, 220, 240), Enum.Material.Glass)
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("DEEP trash dressing parts=%d", n))
	end
end

-- DEEP2 surface loop: plaza paving joints (foreground read as one pale
-- slab) + painted category walkway bands spawn->board / spawn->shop.
do
	local parent = workspace:FindFirstChild("TrashCleanupWorld") or workspace
	if not parent:FindFirstChild("Deep2Dressing") then
		local root = Instance.new("Model"); root.Name = "Deep2Dressing"; root.Parent = parent
		local function B(name, size, x, y, z, color, mat, ry)
			local p = Instance.new("Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, ry or 0, 0)
			p.Color = color; p.Material = mat or Enum.Material.Concrete
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false; p.Parent = root
			return p
		end
		local joint = Color3.fromRGB(120, 124, 118)
		for gx = -40, 40, 8 do -- joints, split around the spawn medallion
			B("PlazaJoint", Vector3.new(0.28, 0.07, 18), gx, 0.57, 40, joint)
			B("PlazaJoint", Vector3.new(0.28, 0.07, 14), gx, 0.57, 72, joint)
		end
		for gz = 36, 76, 8 do
			B("PlazaJoint", Vector3.new(26, 0.07, 0.28), -31, 0.57, gz, joint)
			B("PlazaJoint", Vector3.new(26, 0.07, 0.28), 31, 0.57, gz, joint)
		end
		local n = 0
		for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		print(string.format("DEEP2 trash dressing parts=%d", n))
	end
end

-- ============================================================
-- DEEP5 detail loop: spawn read. Render critique (eye-spawn):
-- board cards float in front of a blank slab, foreground parking
-- stripes confuse the path, no gateway. Adds recycling medallion,
-- modeled sorting-bin arch over the walkway, giant bin trio,
-- horizon wind turbines. Visual only, non-collide/query/touch.
-- ============================================================
do
  local parent = workspace:FindFirstChild("TrashCleanupWorld") or workspace
  if not parent:FindFirstChild("Deep5Dressing") then
    local root = Instance.new("Model"); root.Name = "Deep5Dressing"; root.Parent = parent
    local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, transp, collide)
      local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
      p.Name = name; p.Size = size
      p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
      p.Color = color; p.Material = mat or Enum.Material.SmoothPlastic
      if shape == "Ball" then p.Shape = Enum.PartType.Ball
      elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
      p.Anchored = true; p.CanCollide = collide == true; p.CanQuery = collide == true; p.CanTouch = false
      p.Transparency = transp or 0
      p.CastShadow = false; p.Parent = root
      return p
    end
    local function beam(name, x1, y1, z1, x2, y2, z2, thick, color, mat)
      local a, b = Vector3.new(x1, y1, z1), Vector3.new(x2, y2, z2)
      local p = Instance.new("Part")
      p.Name = name; p.Size = Vector3.new(thick, thick, (b - a).Magnitude)
      p.CFrame = CFrame.lookAt((a + b) / 2, b)
      p.Color = color; p.Material = mat or Enum.Material.Metal
      p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
      p.CastShadow = false; p.Parent = root
      return p
    end
    local GREEN = Color3.fromRGB(46, 180, 90)
    local BLUE = Color3.fromRGB(40, 140, 220)
    local GOLD = Color3.fromRGB(255, 196, 40)
    local CREAM = Color3.fromRGB(255, 246, 224)
    -- recycling medallion at spawn (0,62), flat walk-over
    for i, r in ipairs({ 7, 5.5, 4 }) do -- LOOP2 smaller, ahead of spawn
      B("Deep5Medallion", Vector3.new(0.14, r * 2, r * 2), 0, 0.6 + i * 0.02, 57,
        ({ GREEN, CREAM, GOLD })[i], Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
    end
    for i = 0, 2 do -- three chasing arrows (wedge + shaft) on medallion
      local ang = i / 3 * math.pi * 2
      local ax, az = math.cos(ang) * 2.6, 57 + math.sin(ang) * 2.6
      B("Deep5RecycleArrow", Vector3.new(2.6, 0.18, 1.3), ax, 0.7, az,
        GREEN, Enum.Material.SmoothPlastic, "Wedge", 0, -ang, 0)
    end
    -- modeled sorting bin (body ribs, lid, wheels, label, glow strip)
    local function bigBin(x, z, ry, bodyC, labelC)
      local c, s = math.cos(ry), math.sin(ry)
      local function at(dx, dz) return x + dx * c - dz * s, z + dx * s + dz * c end
      B("Deep5BinBody", Vector3.new(4.6, 6.4, 4.2), x, 3.7, z, bodyC,
        Enum.Material.SmoothPlastic, nil, 0, ry, 0, nil, true) -- solid: no walk-through
      for i = -1, 1 do
        local rx2, rz2 = at(i * 1.5, 2.16)
        B("Deep5BinRib", Vector3.new(0.5, 5.6, 0.24), rx2, 3.7, rz2,
          Color3.new(bodyC.R * 0.75, bodyC.G * 0.75, bodyC.B * 0.75),
          Enum.Material.SmoothPlastic, nil, 0, ry, 0)
      end
      B("Deep5BinLid", Vector3.new(5.0, 0.8, 4.6), x, 7.3, z,
        Color3.new(bodyC.R * 0.8, bodyC.G * 0.8, bodyC.B * 0.8),
        Enum.Material.SmoothPlastic, nil, 0, ry, 0)
      B("Deep5BinLidHandle", Vector3.new(2.6, 0.5, 0.6), x, 7.95, z, CREAM,
        Enum.Material.Metal, nil, 0, ry, 0)
      local lx, lz = at(0, 2.22)
      B("Deep5BinLabel", Vector3.new(3.2, 2.2, 0.16), lx, 4.6, lz, CREAM,
        Enum.Material.SmoothPlastic, nil, 0, ry, 0)
      B("Deep5BinLabelBar", Vector3.new(2.6, 0.55, 0.2), lx, 5.15, lz, labelC,
        Enum.Material.SmoothPlastic, nil, 0, ry, 0)
      B("Deep5BinLabelBar", Vector3.new(2.0, 0.4, 0.2), lx, 4.35, lz,
        Color3.fromRGB(90, 95, 105), Enum.Material.SmoothPlastic, nil, 0, ry, 0)
      B("Deep5BinGlow", Vector3.new(4.7, 0.4, 4.3), x, 6.55, z, labelC,
        Enum.Material.Neon, nil, 0, ry, 0)
      for _, dx in ipairs({ -1.7, 1.7 }) do
        local wx, wz = at(dx, -1.9)
        B("Deep5BinWheel", Vector3.new(0.6, 1.7, 1.7), wx, 0.85, wz,
          Color3.fromRGB(38, 38, 44), Enum.Material.Rubber, "Cyl", 0, ry, math.pi / 2)
      end
    end
    -- bin arch over the walkway (z=44): pillars + crossbar + discs
    bigBin(-15, 48, 0.35, GREEN, GOLD) -- LOOP3b off board sightline
    bigBin(15, 48, -0.35, BLUE, CREAM)
    beam("Deep5ArchBar", -15, 10.4, 48, 15, 10.4, 48, 0.7,
      Color3.fromRGB(24, 90, 60), Enum.Material.Metal)
    for i, c in ipairs({ GREEN, BLUE, GOLD, Color3.fromRGB(226, 72, 52), Color3.fromRGB(150, 90, 220) }) do
      local x = -6.4 + (i - 1) * 3.2
      beam("Deep5ArchDrop", x, 10.4, 48, x, 9.2, 48, 0.16, Color3.fromRGB(60, 60, 66))
      B("Deep5ArchDisc", Vector3.new(0.35, 1.9, 1.9), x, 8.1, 48, c,
        Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
      B("Deep5ArchDiscCore", Vector3.new(0.4, 0.95, 0.95), x, 8.1, 48, CREAM,
        Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
    end
    -- giant bin trio east of spawn (sorting read at a glance)
    bigBin(24, 66, -0.5, GREEN, CREAM)
    bigBin(30.5, 62, -0.5, BLUE, GOLD)
    bigBin(36, 57, -0.5, GOLD, GREEN)
    -- horizon wind turbines, west (tapered mast, nacelle, 3 blades)
    for ti, tp in ipairs({ { -170, -60, 46 }, { -195, 10, 56 }, { -165, 80, 40 } }) do
      local tx, tz, th = tp[1], tp[2], tp[3]
      B("Deep5TurbineMast", Vector3.new(th, 2.2, 2.2), tx, th / 2, tz,
        CREAM, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
      B("Deep5TurbineNacelle", Vector3.new(3.2, 3.2, 8), tx, th + 1, tz,
        Color3.fromRGB(230, 236, 240), Enum.Material.Metal, "Ball")
      B("Deep5TurbineHub", Vector3.new(2.4, 2.4, 2.4), tx + 4.6, th + 1, tz,
        GOLD, Enum.Material.SmoothPlastic, "Ball")
      for i = 0, 2 do
        local ang = ti * 0.7 + i / 3 * math.pi * 2
        local bl = th * 0.42
        beam("Deep5TurbineBlade", tx + 4.6, th + 1, tz,
          tx + 4.6, th + 1 + math.cos(ang) * bl, tz + math.sin(ang) * bl,
          0.85, CREAM, Enum.Material.SmoothPlastic)
      end
    end
    local n = 0
    for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
    print(string.format("DEEP5 trash dressing parts=%d", n))
  end
end

-- ============================================================
-- DEEP-H detail loop: west spawn read was empty vs bin trio east.
-- Modeled bottle-return machines (screen, slot, bottle chute,
-- coin tray, glow strip), sorting conveyor with cans/bottles,
-- solar canopy on posts, crate stacks. Big bodies solid, rest
-- visual-only non-query. Clear of spawn (0,62) -> board path.
-- ============================================================
do
  local parent = workspace:FindFirstChild("TrashCleanupWorld") or workspace
  if not parent:FindFirstChild("DeepHDressing") then
    local root = Instance.new("Model"); root.Name = "DeepHDressing"; root.Parent = parent
    local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, transp, collide)
      local q = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
      q.Name = name; q.Size = size
      q.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
      q.Color = color; q.Material = mat or Enum.Material.SmoothPlastic
      if shape == "Ball" then q.Shape = Enum.PartType.Ball
      elseif shape == "Cyl" then q.Shape = Enum.PartType.Cylinder end
      q.Anchored = true; q.CanCollide = collide == true; q.CanQuery = collide == true
      q.CanTouch = false; q.Transparency = transp or 0; q.CastShadow = false
      q.Parent = root; return q
    end
    local TEAL = Color3.fromRGB(18, 170, 170); local NAVY = Color3.fromRGB(24, 44, 72)
    local CREAM = Color3.fromRGB(255, 246, 224); local GOLD = Color3.fromRGB(255, 196, 40)
    local cols = { Color3.fromRGB(46, 190, 96), Color3.fromRGB(40, 140, 220), Color3.fromRGB(255, 150, 40) }
    for i = 0, 2 do -- bottle-return machines facing spawn (east)
      local x, z, c = -30, 46 + i * 11, cols[i + 1]
      B("DeepHReturnBody", Vector3.new(4.4, 8.6, 6.4), x, 4.3, z, c, Enum.Material.Metal, nil, 0, 0, 0, nil, true)
      B("DeepHReturnRoof", Vector3.new(5.2, 0.7, 7.2), x, 8.95, z, NAVY, Enum.Material.Metal)
      B("DeepHReturnScreen", Vector3.new(0.25, 2.6, 3.6), x + 2.3, 6.7, z, Color3.fromRGB(140, 240, 255), Enum.Material.Neon)
      B("DeepHReturnScreenBar", Vector3.new(0.28, 0.5, 2.8), x + 2.32, 6.1, z, GOLD, Enum.Material.Neon)
      B("DeepHReturnSlot", Vector3.new(0.3, 1.9, 1.9), x + 2.3, 4.2, z - 1.4, NAVY, Enum.Material.SmoothPlastic, "Cyl", 0, 0, math.pi / 2)
      B("DeepHReturnSlotRing", Vector3.new(0.34, 2.3, 2.3), x + 2.28, 4.2, z - 1.4, CREAM, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
      B("DeepHReturnTray", Vector3.new(1.4, 0.4, 2.6), x + 2.7, 2.2, z + 1.5, Color3.fromRGB(190, 200, 214), Enum.Material.Metal)
      for j = 0, 2 do
        B("DeepHReturnCoin", Vector3.new(0.18, 0.85, 0.85), x + 2.7, 2.55, z + 0.8 + j * 0.7, GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
      end
      B("DeepHReturnGlow", Vector3.new(4.5, 0.45, 6.5), x, 8.35, z, c, Enum.Material.Neon)
      B("DeepHReturnStripe", Vector3.new(0.28, 7.6, 0.9), x + 2.3, 4.3, z + 2.7, CREAM, Enum.Material.SmoothPlastic)
      B("DeepHReturnBottle", Vector3.new(0.9, 2.2, 0.9), x + 3.4, 1.1, z - 2.6, Color3.fromRGB(90, 220, 160), Enum.Material.Glass, "Cyl", 0, 0, math.pi / 2, 0.25)
      B("DeepHReturnBottleNeck", Vector3.new(0.45, 0.9, 0.45), x + 3.4, 2.6, z - 2.6, Color3.fromRGB(90, 220, 160), Enum.Material.Glass, "Cyl", 0, 0, math.pi / 2, 0.25)
    end
    -- sorting conveyor south-west: frame, belt, rollers, cans, hopper
    do local x, z = -26, 78
      B("DeepHConvFrame", Vector3.new(16, 0.7, 3.6), x, 3.1, z, NAVY, Enum.Material.Metal, nil, 0, 0, 0, nil, true)
      B("DeepHConvBelt", Vector3.new(15.4, 0.35, 3.0), x, 3.6, z, Color3.fromRGB(38, 40, 48), Enum.Material.Rubber)
      for i = 0, 7 do
        B("DeepHConvRoller", Vector3.new(3.2, 0.55, 0.55), x - 7 + i * 2, 3.35, z, Color3.fromRGB(170, 180, 196), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
      end
      for _, dx in ipairs({ -7, 7 }) do for _, dz in ipairs({ -1.4, 1.4 }) do
        B("DeepHConvLeg", Vector3.new(0.5, 3.1, 0.5), x + dx, 1.55, z + dz, NAVY, Enum.Material.Metal)
      end end
      local canCols = { Color3.fromRGB(226, 72, 52), TEAL, GOLD, Color3.fromRGB(150, 90, 220), Color3.fromRGB(46, 190, 96) }
      for i = 0, 4 do
        B("DeepHConvCan", Vector3.new(1.0, 1.7, 1.0), x - 5.6 + i * 2.8, 4.65, z + (i % 2 == 0 and -0.6 or 0.6), canCols[i + 1], Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
        B("DeepHConvCanTop", Vector3.new(0.85, 0.2, 0.85), x - 5.6 + i * 2.8, 5.6, z + (i % 2 == 0 and -0.6 or 0.6), CREAM, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
      end
      B("DeepHConvHopper", Vector3.new(4.6, 3.4, 4.6), x - 10.5, 5.6, z, TEAL, Enum.Material.Metal, "Wedge", 0, math.pi / 2, 0)
      B("DeepHConvMotor", Vector3.new(2.2, 2.2, 2.2), x + 8.6, 2.6, z, GOLD, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
    end
    -- solar canopy over the return row: posts + tilted panel grid
    for _, dz in ipairs({ -14, 14 }) do
      B("DeepHSolarPost", Vector3.new(0.7, 13, 0.7), -30, 6.5, 57 + dz, NAVY, Enum.Material.Metal)
    end
    for i = 0, 3 do for j = 0, 2 do
      B("DeepHSolarPanel", Vector3.new(6.4, 0.35, 8.6), -33 + j * 3.2, 13.4 + j * 0.9, 43 + i * 9.4,
        Color3.fromRGB(28, 70, 160), Enum.Material.Glass, nil, 0, 0, -0.28, 0.12)
      B("DeepHSolarFrame", Vector3.new(6.7, 0.22, 8.9), -33 + j * 3.2, 13.05 + j * 0.9, 43 + i * 9.4,
        CREAM, Enum.Material.Metal, nil, 0, 0, -0.28)
    end end
    -- crate stacks with bottles, foreground-west
    for i = 0, 2 do
      local x, z = -20 + (i % 2) * 3.4, 84 + math.floor(i / 2) * 3.4
      B("DeepHCrate", Vector3.new(3.1, 2.2, 3.1), x, 1.1 + (i == 2 and 2.25 or 0), z, cols[i + 1], Enum.Material.SmoothPlastic, nil, 0, i * 0.22, 0, nil, i < 2)
      for j = 0, 3 do
        B("DeepHCrateBottle", Vector3.new(0.7, 1.6, 0.7), x - 0.8 + (j % 2) * 1.6, 2.9 + (i == 2 and 2.25 or 0), z - 0.8 + math.floor(j / 2) * 1.6,
          Color3.fromRGB(140, 230, 255), Enum.Material.Glass, "Cyl", 0, 0, math.pi / 2, 0.3)
      end
    end
    local n = 0
    for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
    print(string.format("DEEP-H trash dressing parts=%d", n))
  end
end

-- ============================================================
-- DEEP-I detail: magnet crane + scrap pile + tire stacks on the
-- empty north plaza (0,-45 occupancy-audited empty in dump).
-- Tall silhouette from spawn; big bodies solid, rest visual.
-- Crane base carries TexKind=hazard (DEEP-I stripe pattern).
-- ============================================================
do
  local parent = workspace:FindFirstChild("TrashCleanupWorld") or workspace
  if not parent:FindFirstChild("DeepIDressing") then
    local root = Instance.new("Model"); root.Name = "DeepIDressing"; root.Parent = parent
    local function B(name, size, x, y, z, color, mat, shape, rx, ry, rz, transp, collide)
      local q = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
      q.Name = name; q.Size = size
      q.CFrame = CFrame.new(x, y, z) * CFrame.Angles(rx or 0, ry or 0, rz or 0)
      q.Color = color; q.Material = mat or Enum.Material.SmoothPlastic
      if shape == "Ball" then q.Shape = Enum.PartType.Ball
      elseif shape == "Cyl" then q.Shape = Enum.PartType.Cylinder end
      q.Anchored = true; q.CanCollide = collide == true; q.CanQuery = collide == true
      q.CanTouch = false; q.Transparency = transp or 0; q.CastShadow = false
      q.Parent = root; return q
    end
    local YEL = Color3.fromRGB(255, 196, 40); local NAVY = Color3.fromRGB(24, 44, 72)
    local TEAL = Color3.fromRGB(18, 170, 170); local RED = Color3.fromRGB(226, 72, 52)
    local CREAM = Color3.fromRGB(255, 246, 224); local STEEL = Color3.fromRGB(150, 162, 178)
    local x, z = -16, -46 -- DEEP-I loop2: magnet clear of east building
    local base = B("DeepICraneBase", Vector3.new(11, 3.2, 11), x, 1.6, z, YEL, Enum.Material.Metal, nil, 0, 0, 0, nil, true)
    base:SetAttribute("TexKind", "hazard")
    B("DeepICraneTrackL", Vector3.new(12.5, 1.6, 2.2), x, 0.8, z - 4.4, NAVY, Enum.Material.Rubber, nil, 0, 0, 0, nil, true)
    B("DeepICraneTrackR", Vector3.new(12.5, 1.6, 2.2), x, 0.8, z + 4.4, NAVY, Enum.Material.Rubber, nil, 0, 0, 0, nil, true)
    for i = -2, 2 do
      B("DeepICraneWheel", Vector3.new(0.5, 1.3, 1.3), x + i * 2.6, 0.8, z - 5.6, STEEL, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
      B("DeepICraneWheel", Vector3.new(0.5, 1.3, 1.3), x + i * 2.6, 0.8, z + 5.6, STEEL, Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
    end
    B("DeepICraneCab", Vector3.new(6.4, 5.2, 6.4), x - 1, 5.8, z, TEAL, Enum.Material.Metal, nil, 0, 0, 0, nil, true)
    B("DeepICraneGlass", Vector3.new(0.3, 2.6, 4.6), x + 2.3, 6.6, z, Color3.fromRGB(140, 230, 255), Enum.Material.Glass, nil, 0, 0, 0, 0.25)
    B("DeepICraneRoof", Vector3.new(7.2, 0.6, 7.2), x - 1, 8.7, z, NAVY, Enum.Material.Metal)
    B("DeepICraneStripe", Vector3.new(6.5, 0.8, 6.5), x - 1, 3.9, z, YEL, Enum.Material.Neon)
    B("DeepICraneCounter", Vector3.new(3.4, 4.4, 5.6), x - 5.6, 5.4, z, NAVY, Enum.Material.Metal, nil, 0, 0, 0, nil, true)
    for _, dz in ipairs({ -1.5, 1.5 }) do
      B("DeepICraneBoom", Vector3.new(30, 0.7, 0.7), x + 12, 17.5, z + dz, YEL, Enum.Material.Metal, nil, 0, 0, 0.62)
      B("DeepICraneBoomLow", Vector3.new(30, 0.55, 0.55), x + 12, 15.6, z + dz, YEL, Enum.Material.Metal, nil, 0, 0, 0.62)
    end
    for i = 0, 7 do
      local t = i / 7
      B("DeepICraneRung", Vector3.new(0.45, 2.2, 3.4), x + 0.5 + t * 23, 10.6 + t * 13.4, z, RED, Enum.Material.Metal, nil, 0, 0, 0.62)
    end
    B("DeepICraneBeacon", Vector3.new(1.1, 1.1, 1.1), x + 24.2, 25.6, z, RED, Enum.Material.Neon, "Ball")
    B("DeepICraneCable", Vector3.new(0.22, 15, 0.22), x + 23.4, 17.8, z, NAVY, Enum.Material.Metal)
    B("DeepICraneMagnet", Vector3.new(1.5, 5.6, 5.6), x + 23.4, 9.6, z, Color3.fromRGB(70, 76, 92), Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
    B("DeepICraneMagnetRing", Vector3.new(1.6, 4.2, 4.2), x + 23.4, 9.55, z, RED, Enum.Material.Neon, "Cyl", 0, 0, math.pi / 2)
    B("DeepIScrapFridge", Vector3.new(3.4, 6.2, 3.2), x + 23.4, 5.4, z, CREAM, Enum.Material.Metal, nil, 0.12, 0.4, 0.1, nil, true)
    B("DeepIScrapFridgeStripe", Vector3.new(3.5, 0.7, 3.3), x + 23.4, 7.6, z, TEAL, Enum.Material.SmoothPlastic, nil, 0.12, 0.4, 0.1)
    local scrapCols = { RED, TEAL, YEL, Color3.fromRGB(150, 90, 220), Color3.fromRGB(46, 190, 96), STEEL }
    for i = 0, 11 do
      local a = i * 2.4; local rr = 3 + (i % 4) * 1.9
      B("DeepIScrapCube", Vector3.new(2.6, 2.0, 2.6), x + 23.4 + math.cos(a) * rr, 1.0 + (i % 3) * 0.9,
        z + math.sin(a) * rr, scrapCols[i % 6 + 1], Enum.Material.Metal, nil, i * 0.2, i * 0.55, 0.15, nil, i < 4)
    end
    for i = 0, 3 do
      B("DeepIScrapPipe", Vector3.new(7, 0.9, 0.9), x + 16 + i * 2.2, 0.7, z + 9.5, STEEL, Enum.Material.Metal, "Cyl", 0, i * 0.3, math.pi / 2)
    end
    local pad = B("DeepICranePad", Vector3.new(44, 0.35, 20), x + 9, 0.18, z, YEL, Enum.Material.Concrete)
    pad:SetAttribute("TexKind", "hazard")
    for i = 0, 5 do
      B("DeepICone", Vector3.new(1.5, 2.4, 1.5), x - 8 + i * 7, 1.2, z + 12.5, Color3.fromRGB(245, 124, 32), Enum.Material.SmoothPlastic, "Wedge", 0, i * 0.4, 0)
      B("DeepIConeStripe", Vector3.new(1.55, 0.5, 1.55), x - 8 + i * 7, 1.35, z + 12.5, CREAM, Enum.Material.Neon, nil, 0, i * 0.4, 0)
      B("DeepIConeBase", Vector3.new(2.0, 0.3, 2.0), x - 8 + i * 7, 0.15, z + 12.5, NAVY, Enum.Material.Rubber)
    end
    for s = 0, 2 do for i = 0, 3 - (s == 2 and 1 or 0) do
      B("DeepITire", Vector3.new(1.15, 3.3, 3.3), x - 13 + s * 4.4, 0.65 + i * 1.22, z + 8,
        Color3.fromRGB(38, 40, 48), Enum.Material.Rubber, "Cyl", 0, 0, math.pi / 2, nil, i == 0)
      B("DeepITireHub", Vector3.new(1.2, 1.1, 1.1), x - 13 + s * 4.4, 0.65 + i * 1.22, z + 8,
        scrapCols[s + 1], Enum.Material.Metal, "Cyl", 0, 0, math.pi / 2)
    end end
    local n = 0
    for _, d in ipairs(root:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
    print(string.format("DEEP-I trash dressing parts=%d", n))
  end
end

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
	local GREEN = Color3.fromRGB(46, 140, 92)
	local CREAM = Color3.fromRGB(244, 240, 226)
	local STEEL = Color3.fromRGB(120, 130, 140)
	-- depot front z=-90 (x -157..33), office x 35..97
	box("FacadeCornice2", -62, 34.2, -89.8, 196, 0.7, 1.6, CREAM, Enum.Material.Marble)
	for i = 0, 24 do
		box("FacadeDentil", -150 + i * 7.4, 33.5, -89.85, 3.0, 0.7, 1.1, GREEN, Enum.Material.Metal)
	end
	for d = 0, 3 do -- bay door surrounds + hazard bases + wall packs
		local dx = -132 + d * 46
		box("BaySurroundTop", dx, 20.1, -89.7, 27, 1.1, 0.9, CREAM, Enum.Material.Concrete)
		for _, sx in ipairs({ -1, 1 }) do
			box("BaySurroundSide", dx + sx * 13.1, 10, -89.7, 1.1, 20, 0.9,
				CREAM, Enum.Material.Concrete)
		end
		for i = 0, 5 do
			box("BayHazard", dx - 10 + i * 4, 0.75, -89.55, 2.4, 1.5, 0.5,
				i % 2 == 0 and Color3.fromRGB(255, 200, 50) or Color3.fromRGB(45, 48, 52),
				Enum.Material.SmoothPlastic)
		end
		box("WallPack", dx + 16.5, 22.6, -89.6, 2.2, 1.1, 0.8,
			Color3.fromRGB(255, 224, 150), Enum.Material.Neon)
	end
	-- clerestory mullions (windows at y 23.6)
	for i = 0, 11 do
		box("ClerestoryMullion", -146 + i * 15.2, 23.6, -90.15, 0.45, 4.6, 0.35,
			STEEL, Enum.Material.Metal)
		box("ClerestorySill", -146 + i * 15.2, 21.1, -90.1, 11.6, 0.55, 0.8,
			CREAM, Enum.Material.Concrete)
	end
	-- roof seam strips on the front slope + ridge caps
	for i = 0, 12 do
		local p = box("RoofSeam", -150 + i * 14.6, 39.9, -108, 0.55, 0.35, 41,
			STEEL, Enum.Material.Metal)
		p.CFrame = CFrame.new(-150 + i * 14.6, 39.9, -108)
			* CFrame.Angles(math.rad(10), 0, 0)
	end
	for i = 0, 13 do
		part("RidgeCap", Vector3.new(2.2, 12, 2.2),
			CFrame.new(-150 + i * 13.6, 44.2, -128) * CFrame.Angles(0, 0, math.pi / 2),
			GREEN, Enum.Material.Metal, "Cyl")
	end
	-- office: awning over door, sign bracket, conduit + junction boxes
	for i = 0, 5 do
		box("OfficeAwning", 54 + i * 4.8, 13.6, -88.6, 4.8, 0.35, 5.6,
			i % 2 == 0 and GREEN or CREAM, Enum.Material.Fabric)
	end
	box("SignBracket", 66, 19.5, -89.2, 0.5, 0.5, 4.4, STEEL, Enum.Material.Metal)
	box("HangingSign", 66, 16.8, -87.2, 9, 4.6, 0.45, GREEN, Enum.Material.Metal)
	box("HangingSignStripe", 66, 15.2, -86.9, 9, 0.9, 0.3, CREAM, Enum.Material.SmoothPlastic)
	for _, cx in ipairs({ 40, 92 }) do
		part("Conduit", Vector3.new(0.5, 21, 0.5),
			CFrame.new(cx, 11, -90.7), STEEL, Enum.Material.Metal, "Cyl")
		box("JunctionBox", cx, 15.5, -90.6, 1.8, 2.4, 0.8, STEEL, Enum.Material.Metal)
	end
	print(string.format("FACADE pass parts=%d", n))
end)()

-- Crew C detail: bottle-return crate stack by spawn (modeled
-- slats + bottles with necks/caps; decor only, no prompt/sign).
do
	local g = model(worldRoot, "CrewCBottleCrates")
	local crateC = Color3.fromRGB(38, 110, 180)
	local glassC = { Color3.fromRGB(70, 160, 90), Color3.fromRGB(150, 100, 50),
		Color3.fromRGB(120, 190, 220) }
	for lvl = 0, 1 do
		local cx, cz, cy = -13 + lvl * 0.4, 57, 0.9 + lvl * 1.75
		for _, sgn in ipairs({ -1, 1 }) do
			box(g, 4.4, 0.35, 0.3, cx, cy - 0.7, cz + sgn * 1.55, crateC,
				Enum.Material.SmoothPlastic, { name = "CrateSlat", query = false, shadow = true })
			box(g, 4.4, 0.35, 0.3, cx, cy + 0.55, cz + sgn * 1.55, crateC,
				Enum.Material.SmoothPlastic, { name = "CrateSlat", query = false })
			box(g, 0.3, 0.35, 3.4, cx + sgn * 2.05, cy - 0.7, cz, crateC,
				Enum.Material.SmoothPlastic, { name = "CrateSlat", query = false })
		end
		box(g, 4.4, 0.25, 3.4, cx, cy - 0.85, cz, crateC,
			Enum.Material.SmoothPlastic, { name = "CrateBase", query = false })
		for i = 0, 5 do
			local bx, bz = cx - 1.5 + (i % 3) * 1.5, cz - 0.8 + math.floor(i / 3) * 1.6
			cyl(g, 1.5, 0.72, bx, cy + 0.1, bz, glassC[(i + lvl) % 3 + 1],
				Enum.Material.Glass, { name = "ReturnBottle", query = false, transp = 0.25 })
			cyl(g, 0.55, 0.3, bx, cy + 1.05, bz, glassC[(i + lvl) % 3 + 1],
				Enum.Material.Glass, { name = "BottleNeck", query = false, transp = 0.25 })
			disc(g, 0.36, 0.16, bx, cy + 1.4, bz, Color3.fromRGB(220, 60, 50),
				Enum.Material.Metal, { name = "BottleCap", query = false })
		end
	end
end


-- Crew C detail: hand truck west of the bottle-return crates
-- (-18.6,57; spawn corridor x~0 clear). Modeled frame rails,
-- crossbars, toe plate, axle + wheels/hubs, one strapped crate;
-- decor only, no prompt/sign.
do
	local g = model(worldRoot, "CrewCHandTruck")
	local frameC = Color3.fromRGB(214, 120, 40)
	local darkC = Color3.fromRGB(52, 54, 60)
	for _, sgn in ipairs({ -1, 1 }) do
		box(g, 0.28, 5.6, 0.28, -18.6 + sgn * 1.05, 3.1, 57, frameC,
			Enum.Material.Metal, { name = "DollyRail", query = false, shadow = true })
		cyl(g, 0.42, 1.5, -18.6 + sgn * 1.35, 0.78, 57.35, darkC,
			Enum.Material.Rubber, { name = "DollyWheel", query = false, shadow = true, rz = 0 })
		cyl(g, 0.5, 0.55, -18.6 + sgn * 1.35, 0.78, 57.35, Color3.fromRGB(200, 205, 212),
			Enum.Material.Metal, { name = "DollyHub", query = false, rz = 0 })
	end
	for i = 0, 3 do
		box(g, 2.4, 0.26, 0.22, -18.6, 1.5 + i * 1.35, 57, frameC,
			Enum.Material.Metal, { name = "DollyCrossbar", query = false })
	end
	box(g, 2.5, 0.22, 1.9, -18.6, 0.32, 56.15, Color3.fromRGB(120, 126, 134),
		Enum.Material.Metal, { name = "DollyToePlate", query = false, shadow = true })
	box(g, 2.3, 0.3, 0.3, -18.6, 6.05, 57, darkC,
		Enum.Material.Rubber, { name = "DollyGrip", query = false })
	box(g, 3.4, 2.5, 2.6, -18.6, 1.75, 55.9, Color3.fromRGB(38, 110, 180),
		Enum.Material.SmoothPlastic, { name = "DollyCrate", query = false, shadow = true })
	box(g, 3.5, 0.35, 2.7, -18.6, 2.6, 55.9, Color3.fromRGB(28, 84, 142),
		Enum.Material.SmoothPlastic, { name = "DollyCrateRim", query = false })
	box(g, 0.5, 2.7, 2.8, -18.6, 1.8, 55.9, Color3.fromRGB(240, 196, 60),
		Enum.Material.Fabric, { name = "DollyStrap", query = false })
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
		slab("CompactGround", cx, -0.62, cz, w + 4, 1, d + 4, groundColor, 0, Enum.Material.Concrete, "concrete")
		slab("HedgeN", cx, 1.1, rect[2], w, 2.2, 2, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		slab("HedgeS", cx, 1.1, rect[4], w, 2.2, 2, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		slab("HedgeW", rect[1], 1.1, cz, 2, 2.2, d, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		slab("HedgeE", rect[3], 1.1, cz, 2, 2.2, d, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf")
		for _, cap in ipairs({
			slab("HedgeTopN", cx, 2.05, rect[2], w, 2.1, 2.1, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf", Enum.PartType.Cylinder),
			slab("HedgeTopS", cx, 2.05, rect[4], w, 2.1, 2.1, hedgeColor, 0, Enum.Material.LeafyGrass, "leaf", Enum.PartType.Cylinder),
			slab("HedgeTopW", rect[1], 2.05, cz, d, 2.1, 2.1, hedgeColor, math.pi / 2, Enum.Material.LeafyGrass, "leaf", Enum.PartType.Cylinder),
			slab("HedgeTopE", rect[3], 2.05, cz, d, 2.1, 2.1, hedgeColor, math.pi / 2, Enum.Material.LeafyGrass, "leaf", Enum.PartType.Cylinder),
		}) do cap.CanCollide = false; cap.CanQuery = false; cap.CastShadow = false end
		for _, seg in ipairs(paths) do
			local ax, az, bx, bz = seg[1], seg[2], seg[3], seg[4]
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			if len > 4 then
				local p = slab("CompactPath", (ax + bx) / 2, 0.07, (az + bz) / 2,
					6, 0.14, len, pathColor, math.atan2(bx - ax, bz - az),
					Enum.Material.Concrete, "concrete")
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
	-- TRASH: spawn (0,62) board (-18,44) gear shop (34,30);
	-- sorting hall was (-178,-42), wash bay (204,-80), trophy
	-- (85,58), depot city block north. Rect 180x140.
	local RECT = { -88, -52, 92, 88 }
	local hub = findPath("TrashCleanupWorld/Hub")
	killPath("TrashCleanupWorld/RefBarMarket")
	for _, n in ipairs({ "WorkBDressing", "WorkBFratDressing", "DeepRoundDressing",
		"DeepHDressing", "DeepIDressing", "Deep5Dressing", "Deep2Dressing" }) do
		killPath("TrashCleanupWorld/" .. n)
	end
	killRoot("FacadePass")
	for _, n in ipairs({ "Depot", "ReservedLot", "PowerPole", "Pallets",
		"HallDetailR7", "DemoBinLabel_recycle", "DemoBinLabel_trash",
		"DemoBinLabel_compost", "DemoBinLabel_hazard" }) do
		killPath("TrashCleanupWorld/Hub/" .. n)
	end
	-- sorting hall (wash/sort equivalent) west of the board
	shiftNpcsInRect(npcs, { -205, -75, -150, -5 }, 118, 62)
	movePath("TrashCleanupWorld/Hub/SortingHall", 118, 62)
	-- truck wash north-center, by the weigh scale
	movePath("TrashCleanupWorld/Hub/WashBay", -190, 86)
	moveSignTexts(hub, { ["WEIGH SCALE"] = true }, -48, 26)
	movePath("TrashCleanupWorld/Hub/ScalePad", -14, 26)
	-- trophy hall east of spawn
	movePath("TrashCleanupWorld/Hub/TrophyHall", -30, 2)
	-- compactor truck parked north-east inside the yard
	movePath("TrashCleanupWorld/Hub/CompactorTruck", -75, 62)
	-- one sign per building/station; bin surface labels stay,
	-- billboard duplicates go
	killSignClutter(hub)
	killSignTexts(hub, {
		["CREW TRUCK Parked - depot display"] = true,
		["FUTURE CREW YARD"] = true, ["CITY CLEANUP"] = true,
		["your routes, sorted counts + golden finds - open TROPHIES"] = true,
		["THE GOLDEN GRABBER"] = true,
		["SORT RIGHT - ACCURACY PAYS"] = true,
		["GLOVES ON WATCH THE BELT"] = true,
		["WRONG BIN = CLANG ACCURACY PAYS"] = true,
		["RECYCLE"] = true, ["TRASH"] = true, ["COMPOST"] = true, ["HAZARD"] = true,
	})
	killNamed(hub, { TrophyCatSign = true, TrophySubSign = true })
	cullOutside(hub, RECT)
	thin(hub, { TexSpeckle = true, GrassTuft = true, Bush = true }, 2)
	thinModels(hub, { Tree = 2, Pine = 2, Lamp = 2, Bench = 2 })
	clearCorridor(hub, 0, 62, -18, 46, 4.5)
	clearCorridor(hub, 0, 62, 34, 42, 4.5)
	clearCorridor(hub, 0, 62, 38, 60, 4.5)
	clearCorridor(hub, 0, 62, -52, 48, 4.5)
	clampNpcs(npcs, RECT)
	compactVehicles(vehicle.list, RECT)
	clampSlabs(hub, RECT)
	finishHub(RECT, Color3.fromRGB(158, 172, 164), Color3.fromRGB(44, 148, 88),
		Color3.fromRGB(236, 230, 214),
		{ { 0, 62, -18, 48 }, { 0, 62, 34, 44 }, { 0, 62, 38, 60 },
			{ -18, 48, -52, 50 }, { 0, 62, 10, 10 } })
	report("trash", RECT)
end)()

----------------------------------------------------------------------
-- Crew B detail: compost tumbler (SW plaza, off spawn/shop corridors)
-- Hero hook: ServerStorage/MuseModels/CompostTumbler replaces the
-- part-built fallback. Decorative only: no seat/prompt/collide/query.
----------------------------------------------------------------------
;(function()
	local ws = game:GetService("Workspace")
	local hero = CONFIG.cloneHeroModel("CompostTumbler")
	if hero and CONFIG.placeHeroModel(hero, ws, -38, 0, 74, 13, 0.4) then return end
	local m = Instance.new("Model"); m.Name = "CrewBCompostTumbler"; m.Parent = ws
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
	local cx, cz = -38, 74
	B("CrewBTumblerPad", 13, 0.45, 8.5, cx, 0.35, cz, 92, 96, 100, Enum.Material.Concrete, 0, 0, nil, "hazard")
	for _, dx in ipairs({ -4.6, 4.6 }) do
		B("CrewBTumblerLeg", 0.65, 5.4, 0.65, cx + dx, 2.7, cz - 2.2, 52, 118, 72, Enum.Material.Metal, 0, 10)
		B("CrewBTumblerLeg", 0.65, 5.4, 0.65, cx + dx, 2.7, cz + 2.2, 52, 118, 72, Enum.Material.Metal, 0, -10)
		B("CrewBTumblerFoot", 1.7, 0.4, 5.6, cx + dx, 0.65, cz, 38, 88, 56, Enum.Material.Metal)
		B("CrewBTumblerBearing", 0.8, 1.5, 1.5, cx + dx, 5.5, cz, 255, 176, 48, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	end
	-- rotating drum (separate named part, animation-ready pivot centre)
	B("CrewBTumblerDrum", 9.2, 5.6, 5.6, cx, 5.5, cz, 64, 168, 92, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	for i = -3, 3 do
		B("CrewBTumblerRib", 0.42, 6.05, 6.05, cx + i * 1.25, 5.5, cz,
			i % 2 == 0 and 255 or 38, i % 2 == 0 and 196 or 128, i % 2 == 0 and 64 or 72,
			Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	end
	B("CrewBTumblerHatch", 3.4, 0.35, 2.6, cx - 1.2, 8.15, cz + 1.15, 255, 122, 69, Enum.Material.Metal, 0, -18)
	B("CrewBTumblerHatchHandle", 1.6, 0.3, 0.3, cx - 1.2, 8.55, cz + 1.7, 52, 58, 66, Enum.Material.Metal)
	for i = 0, 7 do -- vent holes read as dark studs around the drum
		local a = i / 8 * math.pi * 2
		B("CrewBTumblerVent", 0.5, 0.55, 0.55, cx + 3.4, 5.5 + math.sin(a) * 2.45, cz + math.cos(a) * 2.45,
			30, 64, 44, Enum.Material.Metal, 0, 0, Enum.PartType.Ball)
	end
	-- crank wheel + handle (separate named moving parts)
	B("CrewBTumblerCrankAxle", 1.8, 0.55, 0.55, cx + 5.6, 5.5, cz, 170, 180, 192, Enum.Material.Metal, 0, 0, Enum.PartType.Cylinder)
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		B("CrewBTumblerCrankSpoke", 0.32, 2.5, 0.32, cx + 6.5, 5.5 + math.sin(a) * 1.15, cz + math.cos(a) * 1.15,
			255, 92, 60, Enum.Material.Metal, 0, math.deg(a))
	end
	B("CrewBTumblerCrankGrip", 1.5, 0.55, 0.55, cx + 7.0, 7.65, cz, 214, 48, 72, Enum.Material.Rubber, 0, 0, Enum.PartType.Cylinder)
	-- output chute + finished compost + leaf pile
	B("CrewBTumblerChute", 3.6, 0.35, 2.8, cx - 2.4, 2.0, cz + 3.4, 150, 162, 178, Enum.Material.Metal, 0, 22)
	for i = 0, 6 do
		local a = i / 7 * math.pi * 2
		B("CrewBCompostMound", 1.5, 0.95, 1.5, cx - 2.4 + math.cos(a) * 1.1, 0.95, cz + 5.0 + math.sin(a) * 0.8,
			92, 64, 40, Enum.Material.Ground, 0, 0, Enum.PartType.Ball)
	end
	for i, col in ipairs({ { 46, 110, 160 }, { 84, 88, 92 }, { 74, 168, 84 }, { 230, 128, 48 } }) do
		B("CrewBTumblerCatDisc", 0.3, 1.25, 1.25, cx - 4.5 + (i - 1) * 3, 1.35, cz - 3.9,
			col[1], col[2], col[3], Enum.Material.Neon, 0, 0, Enum.PartType.Cylinder)
	end
end)()
