--[[
	Pressure Wash Simulator v9 -- CLIENT (LocalScript, StarterPlayerScripts)

	Core verb: HOLD + AIM. Hold mouse (PC) or the SPRAY button (touch),
	aim the crosshair at dirt, water streams from the wand nozzle to the
	hit point, dirt comes off. No walk-over tiles.

	v7: HUB + PRIVATE JOB SITES (Bobby: "it doesnt need to be a town.
	i think it might be better to just send people to their own job
	sites"). No town, no minimap, no teleport stops. You spawn at the hub
	(shop + plaza), pick a QUICK JOB (~5 min) or BIG PROJECT
	(35-40 min) in the TAKE A JOB tab (no physical job board), and
	taking it travels you to your own private site. "Return to hub
	(progress saved)" brings you back any time; TAKE A JOB shows
	your saved % so you can resume. The shop only works at the hub.
	Screen-edge marker points at the shop. Shift sprints.
	Trucks are parked decoration only (Jan 1 decision): refill free
	beside one, no driving. First buy: 250 starter coins = Longer
	Hose, buyable at spawn; reticle + near-limit hose tag show reach.

	Remote contract (ReplicatedStorage/Remotes, RemoteEvents):
	  Client -> Server : SprayAim(hitPos: Vector3, spraying: boolean) ~10/sec
	                     BuyUpgrade(id)  ids: nozzle_jet, nozzle_turbo,
	                       nozzle_surface, pressure, tank, hose, foam
	                     TakeJob(jobId)  -- also travels you to the site
	                     FinishJob() / LeaveJob()  -- LeaveJob returns
	                       to the hub with progress saved
	                     SetNozzle("fan"|"jet"|"turbo"|"surface") / ToggleFoam()
	                     (DriveInput is legacy/dead: trucks are parked
	                       decoration only, Jan 1 2027 -- never sent)
	  Server -> Client : StateUpdate(stateTable)  -- see defaultState below
	                     Toast(message: string)
	                     SprayFX(player, hitPos, nozzleId) -- other players
	                     StateUpdate also carries location="hub"|"site",
	                       site={slot,jobId}|nil, hubPos={x,z},
	                       shopPos={x,z}, truck={x,z,driving,speed},
	                       job.pos (site sign on site) -- every one of these
	                       nil-guarded so a lagging server still runs

	The client is presentation + input only. Cleaning, pay, tank drain,
	shop proximity and every price are server-authoritative; this script
	never decides an outcome, it only asks and draws.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

----------------------------------------------------------------------
-- Constants / tuning
----------------------------------------------------------------------

local MAX_RANGE = 40          -- floor; aim range grows with hose tier (below)
local SEND_INTERVAL = 0.1     -- SprayAim throttle (~10/sec while holding)
local DEFAULT_FINISH_PCT = 70 -- per-job finishPct fallback (old state)
local MAX_TIER = 5            -- display pips only; server owns the real cap

local NOZZLES = {
	{ id = "fan",     name = "Fan",     key = "1", ownedKey = nil,       rate = 190, spread = 14, thickness = 0.55, blurb = "Wide, gentle" },
	{ id = "jet",     name = "Jet",     key = "2", ownedKey = "jet",     rate = 130, spread = 3,  thickness = 0.30, blurb = "Narrow, strong" },
	{ id = "turbo",   name = "Turbo",   key = "3", ownedKey = "turbo",   rate = 280, spread = 6,  thickness = 0.42, blurb = "Fast spinner" },
	{ id = "surface", name = "Surface", key = "4", ownedKey = "surface", rate = 230, spread = 20, thickness = 0.80, blurb = "Huge flat fan" },
}

local SHOP_ITEMS = {
	{ id = "hose",           name = "Longer Hose",      kind = "tier",   tierKey = "hose",     maxTier = 3,     effect = "FIRST BUY (starter coins): reach farther from the hydrant / van before pressure drops." },
	{ id = "nozzle_jet",     name = "Jet Nozzle",       kind = "nozzle", ownedKey = "jet",     effect = "Unlocks nozzle 2: narrow jet that strips stubborn dirt fast." },
	{ id = "nozzle_turbo",   name = "Turbo Nozzle",     kind = "nozzle", ownedKey = "turbo",   effect = "Unlocks nozzle 3: spinning stream, stronger than fan, narrower swath." },
	{ id = "nozzle_surface", name = "Surface Cleaner",  kind = "nozzle", ownedKey = "surface", effect = "Unlocks nozzle 4: huge flat fan for driveways and patios." },
	{ id = "foam",           name = "Foam Cannon",      kind = "nozzle", ownedKey = "foam",    effect = "FOAM button: soapy coat, then rinse for 2x dirt damage." },
	{ id = "pressure",       name = "Pressure Pump",    kind = "tier",   tierKey = "pressure", maxTier = 4, effect = "More PSI: every nozzle cleans faster." },
	{ id = "tank",           name = "Bigger Tank",      kind = "tier",   tierKey = "tank",     maxTier = 4,     effect = "Carry more water between hydrant refills." },
	{ id = "fund",           name = "Crew Fund",        kind = "fund",   effect = "Late-game coin sink: fund the crew, level it forever (x1.6 price each level). Cosmetic only, no gameplay effect." },
}

-- Palette: deep navy glass, water cyan, money green, warning amber/red.
local COL = {
	panel = Color3.fromRGB(16, 56, 92), -- UI16 visible redesign: deep teal-navy
	panelLight = Color3.fromRGB(24, 94, 128), -- UI16: saturated wash-blue rows
	stroke = Color3.fromRGB(255, 196, 40), -- chunky gold trim
	text = Color3.fromRGB(240, 248, 255),
	muted = Color3.fromRGB(178, 216, 238),
	cyan = Color3.fromRGB(56, 178, 214), -- Jan 2: vibrant sky, was neon 40,210,255
	teal = Color3.fromRGB(32, 184, 168),  -- quick-job accent (was neon 35,215,195)
	water = Color3.fromRGB(150, 206, 233), -- pale natural water (was neon 120,220,255)
	sky = Color3.fromRGB(128, 190, 228), -- CREW-B: was referenced 8x, never defined (grey art)
	foam = Color3.fromRGB(250, 252, 255),
	green = Color3.fromRGB(72, 204, 110), -- was neon 64,235,110
	gold = Color3.fromRGB(255, 200, 36),
	amber = Color3.fromRGB(255, 170, 60),
	red = Color3.fromRGB(255, 80, 80),
	grey = Color3.fromRGB(90, 105, 120),
	dark = Color3.fromRGB(10, 18, 30),
}

local settings = { particles = true, shake = true, volume = 0.8, muted = false, hints = true, detail = "high",
	textScale = 1, reducedMotion = false, colorblind = false, promptKey = "E", hoseRing = true } -- round 8 a11y + reach ring

----------------------------------------------------------------------
-- Round 3 sound hooks. Central config: asset IDs are EMPTY by
-- default (no invented IDs, nothing uploaded). Fill an ID in and the
-- hook starts working; empty = silent-safe (no Sound instance is
-- even created, no errors, no broken loops). Categories: verb /
-- ui / ambient / success / error. Volume + mute live in SETTINGS
-- and persist server-side via SetSettings.
-- (stored on settings: main chunk is at Luau's 200-local limit)
settings.R3 = { spraying = false, streak = 0, streakMark = 0, lastPct = nil }
settings.R3.SOUND = {
	verb = { start = "", loop = "", stop = "" },
	ui = { click = "", open = "" },
	ambient = { hub = "", site = "" },
	success = { milestone = "", complete = "", buy = "", levelup = "" },
	error = { toast = "" },
	vehicle = { engine = "" }, -- round 4 truck loop (empty = silent)
}
settings.R3.CAT_VOL = { verb = 0.9, ui = 0.5, ambient = 0.35, success = 0.8, error = 0.6, vehicle = 0.7 }
settings.R3.sounds, settings.R3.loops, settings.R3.lastClick = {}, {}, 0
function settings.R3.sound(cat, name, looped)
	local id = settings.R3.SOUND[cat] and settings.R3.SOUND[cat][name]
	if not id or id == "" then return nil end
	local key = cat .. ":" .. name
	if settings.R3.sounds[key] then return settings.R3.sounds[key] end
	local ok, snd = pcall(function()
		local s2 = Instance.new("Sound")
		s2.Name = "R3_" .. cat .. "_" .. name
		s2.SoundId = id
		s2.Looped = looped == true
		s2.Volume = (settings.R3.CAT_VOL[cat] or 0.7) * (settings.muted and 0 or settings.volume)
		s2.Parent = playerGui
		return s2
	end)
	if ok and snd then settings.R3.sounds[key] = snd return snd end
	return nil
end
function settings.R3.play(cat, name)
	if settings.muted then return end
	local snd = settings.R3.sound(cat, name, false)
	if snd then pcall(function() snd:Play() end) end
end
function settings.R3.loopStart(cat, name)
	local snd = settings.R3.sound(cat, name, true)
	if not snd then return end
	settings.R3.loops[cat] = snd
	if not settings.muted then pcall(function() if not snd.Playing then snd:Play() end end) end
end
function settings.R3.loopStop(cat)
	local snd = settings.R3.loops[cat]
	settings.R3.loops[cat] = nil
	if snd then pcall(function() snd:Stop() end) end
end
function settings.R3.applyVolume()
	for key, snd in pairs(settings.R3.sounds) do
		local cat = string.match(key, "^([^:]+):")
		pcall(function()
			snd.Volume = (settings.R3.CAT_VOL[cat] or 0.7) * (settings.muted and 0 or settings.volume)
		end)
	end
	if settings.muted then
		for cat in pairs(settings.R3.loops) do
			local snd = settings.R3.loops[cat]
			if snd then pcall(function() snd:Stop() end) end
		end
	else
		for _, snd in pairs(settings.R3.loops) do
			pcall(function() if not snd.Playing then snd:Play() end end)
		end
	end
end
-- toast classification for error/success hooks
function settings.R3.toastSound(msg)
	local m = string.lower(tostring(msg))
	if string.find(m, "error", 1, true) or string.find(m, "didn't load", 1, true)
		or string.find(m, "tank empty", 1, true) or string.find(m, "locked", 1, true)
		or string.find(m, "not enough", 1, true) or string.find(m, "out of hose", 1, true)
		or string.find(m, "only ", 1, true) then
		settings.R3.play("error", "toast")
	elseif string.find(m, "level up", 1, true) or string.find(m, "rank up", 1, true) then
		settings.R3.play("success", "levelup")
	elseif string.find(m, "bought", 1, true) then
		settings.R3.play("success", "buy")
	elseif string.find(m, "finished", 1, true) or string.find(m, "complete", 1, true)
		or string.find(m, "clean!", 1, true) then
		settings.R3.play("success", "complete")
	end
end

-- WAVE4 client detail LOD: server tags small non-colliding decor
-- (speckle/tufts/flowers/grain) with LODDecor; fade it out with
-- LocalTransparencyModifier beyond a radius so distant hub/site
-- dressing costs no fill. Never tagged: gameplay, collision,
-- signs, canopies, NPCs. Detail High = 210 studs, Balanced = 95.
function settings.R3.startLOD()
	task.spawn(function()
		local ws = game:GetService("Workspace")
		local parts, cycle = {}, 0
		while true do
			task.wait(0.5)
			cycle += 1
			if cycle % 6 == 1 or #parts == 0 then
				parts = {}
				for _, d in ipairs(ws:GetDescendants()) do
					if d:IsA("BasePart") and d.CanCollide == false
						and d:GetAttribute("LODDecor") == true then
						table.insert(parts, d)
					end
				end
			end
			local root = player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			if root then
				local radius = settings.detail == "balanced" and 95 or 210
				local feather = 35
				for _, part in ipairs(parts) do
					if part.Parent then
						local dist = (part.Position - root.Position).Magnitude
						local m = math.clamp((dist - (radius - feather)) / feather, 0, 1)
						if math.abs((part.LocalTransparencyModifier or 0) - m) > 0.02 then
							part.LocalTransparencyModifier = m
						end
					end
				end
			end
		end
	end)
end
settings.R3.startLOD()

-- confetti burst (frames only, respects the particles setting)
function settings.R3.confetti(holder, makeFn, colors)
	if not settings.particles or settings.reducedMotion or not holder then return end
	-- WAVE2 FX cap: never stack bursts (death/rejoin/double-finish
	-- during celebrate) -- one burst at a time, pieces hard-capped.
	if settings.R3.confettiUntil and os.clock() < settings.R3.confettiUntil then return end
	settings.R3.confettiUntil = os.clock() + 1.7
	for i = 1, 26 do
		local piece = makeFn(holder, colors[(i % #colors) + 1], i)
		if piece then
			task.delay(1.6, function() if piece.Parent then piece:Destroy() end end)
		end
	end
end

----------------------------------------------------------------------
-- State (merged from StateUpdate; every field may be nil early)
----------------------------------------------------------------------

local state = {
	coins = 0, level = 1, xp = 0, xpNext = 100,
	tank = 0, tankMax = 100,
	nozzle = "fan", foamOn = false,
	owned = { jet = false, turbo = false, surface = false, foam = false },
	tiers = { pressure = 0, tank = 0, hose = 0 },
	job = nil,          -- {id,name,pct,pay,estPay,dirtLeft,dirtTotal,
	                    --  zones={{name,pct,left,total}}, estMinutes,
	                    --  tier="quick"|"big", finishPct,
	                    --  bonus={text,active,done} or nil}  (newer fields
	                    --  may all be nil on old state -- always guarded)
	jobs = {},          -- {{id,name,level,pay,locked,taken,cooldown,
	                    --   sizeLabel,estMinutes,tier,finishPct}}
	hoseRange = nil,    -- merged if sent; aim clamp stays MAX_RANGE
	location = nil,     -- v7 "hub" | "site"; nil until first state lands
	site = nil,         -- v7 {slot, jobId} while on a private site
	hubPos = nil,       -- v7 {x,z} hub spawn centre
	shopPos = nil,      -- {x,z} shop sign (hub marker); may be nil
	truck = nil,        -- {x,z,driving=false,speed=0} parked-truck refill marker only
	savedJob = nil,
	saved = nil,        -- alias holder, same shape as savedJob     -- {jobId, pct} if the server sends it (TAKE A JOB
	                    -- saved-% badge; also read per-row, see below)
	prices = {},        -- {[buyId] = number | {price=, ...}}
	jobsDone = nil,     -- round 2: first-job pacing + START HERE tag
	demoDone = false, demoCleared = 0, demoGoal = 110, demoPos = nil, -- round2 demo progress
	contract = nil,     -- {text, reward, done} daily crew contract
	career = nil,       -- round 3 {rank,nextRank,jobsToNext,totalEarned,bestPct}
}
local gotFirstState = false
local displayedCoins = 0
local tutorialJobFinished = false

----------------------------------------------------------------------
-- Small helpers
----------------------------------------------------------------------

local function clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function lerp(a, b, t)
	return a + (b - a) * t
end

local function fmt(n)
	n = math.floor(tonumber(n) or 0)
	local s = tostring(math.abs(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	if n < 0 then out = "-" .. out end
	return out
end

-- "~15 min" / "~1h 05m"; nil when the server sent no estimate.
local function fmtMinutes(mins)
	mins = tonumber(mins)
	if not mins or mins <= 0 then return nil end
	mins = math.floor(mins + 0.5)
	if mins < 60 then return "~" .. mins .. " min" end
	return string.format("~%dh %02dm", math.floor(mins / 60), mins % 60)
end

-- v4.1 job tier / finish threshold. Nil or unknown tier reads as
-- "big" (old state was all big properties); nil finishPct falls
-- back to the big-job 70% so the button never unlocks early.
local function tierOf(job)
	return (type(job) == "table" and job.tier == "quick") and "quick" or "big"
end

local function finishPctOf(job)
	local pct = type(job) == "table" and tonumber(job.finishPct) or nil
	if not pct or pct <= 0 then return DEFAULT_FINISH_PCT end
	return clamp(math.floor(pct + 0.5), 1, 100)
end

-- v7 location. Unknown/nil location (server state lagging) reads as
-- "not on site": the shop stays usable and no banner fires, but the
-- return button still shows next to an active job (see job card).
local function atSite()
	return state.location == "site"
end

local function atHub()
	return state.location == "hub"
end

-- CREW-PW-CLIENT first-action: ONE canonical first step, worded
-- IDENTICALLY in the objective pill, WorkerE objective card,
-- tutorial step 1, NEXT-goal HUD, SHOP/TAKE A JOB hints, Wanda's
-- first line and the (rewritten) welcome toast. State-aware: it
-- advances buy -> take-a-job the moment the hose tier lands, and
-- disappears once a job is active or the first job is done, so no
-- surface ever tells a returning player to buy the hose again.
-- Returns {phase="buy"|"job", line=two-line string} or nil.
function state._firstStep()
	-- CREW-PW-UI11: pre-state used to return nil, so the pill said
	-- "At the hub", NEXT said "connecting", the tutorial/SHOP hint
	-- said buy-the-hose and WorkerE said "Connecting..." -- four
	-- different first steps before the first StateUpdate landed.
	-- Connecting is the one canonical line until real state arrives.
	if not gotFirstState then
		return { phase = "connecting",
			line = "STEP 1: Connecting...\nwaiting for the shop prices" }
	end
	if state.job then return nil end
	if (tonumber(state.jobsDone) or 0) > 0 then return nil end
	local hoseTier = tonumber(state.tiers and state.tiers.hose) or 0
	-- CREW-PW-UI10: the minimal fallback state (coins+jobs, no
	-- prices) defaulted the hose price to 250, so every surface
	-- said "STEP 1: Buy Longer Hose (250)" while SHOP rows read
	-- CONNECTING and could not sell it. Same words everywhere:
	-- connecting until the real price lands.
	local hosePrice = tonumber(state.prices and state.prices.hose)
	if not hosePrice and type(state.prices and state.prices.hose) == "table" then
		-- UI14: priceOf() tolerates {price=n}; this read did not,
		-- so a table-form price read as "connecting" forever.
		local hp = state.prices.hose
		hosePrice = tonumber(hp.price or hp.cost or hp.amount)
	end
	if not hosePrice then
		return { phase = "connecting",
			line = "STEP 1: Connecting...\nwaiting for the shop prices" }
	end
	-- CODE+PLAYABILITY: ONE instruction at a time. Demo spray
	-- first (fun verb <15s), then hose, then job. No stacked steps.
	if not state.demoDone and hoseTier == 0 then
		local goal = math.max(tonumber(state.demoGoal) or 110, 1)
		local pct = math.floor(math.min(tonumber(state.demoCleared) or 0, goal) / goal * 100)
		return { phase = "demo",
			line = "STEP 1: Follow the arrows -- spray the WASH BAY wall"
				.. (pct > 0 and (" (" .. pct .. "%)") or "")
				.. "\nhold LMB and sweep -- free practice, crisp line" }
	end
	if hoseTier == 0 and (tonumber(state.coins) or 0) >= hosePrice then
		return { phase = "buy",
			line = "STEP 2: Buy Longer Hose (" .. fmt(hosePrice) .. ") in SHOP" }
	elseif hoseTier >= 1 then
		return { phase = "job",
			line = "STEP 3: TAKE A JOB -> QUICK\nfirst finish pays +250 bonus" }
	else -- hose unbought and starter coins spent elsewhere: earn it
		return { phase = "job", price = hosePrice,
			line = "STEP 2: TAKE A JOB -> QUICK\nto earn Longer Hose (" .. fmt(hosePrice) .. ")" }
	end
end

-- CREW-PW-CLIENT threshold labels: one phrasing everywhere the
-- finish/bonus gates are named (job card, FINISH button, objective
-- pill + card, TAKE A JOB rows, tutorial, settings note), always
-- from the job's own server-sent finishPct/bonusAtPct.
function state._finishLine(job)
	return "FINISH unlocks at " .. finishPctOf(job) .. "%"
end
function state._bonusLine(job)
	local at = type(job) == "table" and tonumber(job.bonusAtPct) or nil
	if not at then return nil end
	return "BONUS request at " .. math.floor(at + 0.5) .. "%"
end

-- Saved progress % for a TAKE A JOB row, if the server provides it.
-- Checked in order: per-row fields, a top-level savedJob/saved
-- table naming this job, and (job kept active while back at the
-- hub) the active job's own pct. Nil = show nothing, never guess.
-- CREW-PW-UI9: exact one-decimal saved % (server savedPct is
-- floored to 0.1 and its leave/resume toasts print %.1f%%; the
-- client used to round to a whole %, so the row disagreed with
-- the toast the player just read -- 6.4% saved showed "6%").
local function savedPctOf(row)
	if type(row) ~= "table" then return nil end
	local function exact(v)
		v = tonumber(v)
		if v then return clamp(math.floor(v * 10 + 0.5) / 10, 0, 100) end
		return nil
	end
	for _, k in ipairs({ "savedPct", "savedProgress", "progressPct", "resumePct" }) do
		local v = exact(row[k])
		if v then return v end
	end
	if type(row.saved) == "number" then
		return exact(row.saved)
	end
	if type(row.saved) == "table" then
		local v = exact(row.saved.pct or row.saved.progressPct)
		if v then return v end
	end
	for _, holder in ipairs({ state.savedJob, state.saved }) do
		if type(holder) == "table" and holder.jobId ~= nil
			and tostring(holder.jobId) == tostring(row.id) then
			local v = exact(holder.pct or holder.savedPct or holder.progressPct)
			if v then return v end
		end
	end
	if atHub() and state.job and tostring(state.job.id) == tostring(row.id) then
		local v = exact(state.job.pct)
		if v then return v end
	end
	return nil
end

-- Connect if the event exists (guards odd rigs / early frames).
local function connect(obj, eventName, fn)
	if not obj then return nil end
	local ok, ev = pcall(function() return obj[eventName] end)
	if ok and ev and ev.Connect then
		local ok2, conn = pcall(function() return ev:Connect(fn) end)
		if ok2 then return conn end
	end
	return nil
end

local function make(className, props, parent)
	local inst = Instance.new(className)
	if props then
		for k, v in pairs(props) do
			inst[k] = v
		end
	end
	if parent then inst.Parent = parent end
	return inst
end

local function corner(parent, radius)
	return make("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end

local function stroke(parent, color, thickness)
	return make("UIStroke", {
		Color = color or COL.stroke,
		Thickness = thickness or 1.5,
		Transparency = 0.25,
	}, parent)
end

local function label(parent, text, size, pos, fontSize, color, align)
	local l = make("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = size,
		Position = pos or UDim2.fromOffset(0, 0),
		Font = Enum.Font.Nunito, -- UI16 rounded tycoon type
		TextSize = fontSize or 16,
		TextColor3 = color or COL.text,
		Text = text or "",
		TextXAlignment = align or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = true,
		TextScaled = false,
	}, parent)
	return l
end

-- BESPOKE BUTTONS (Bobby 2026-12-31: "dont just make something that
-- has an icon and then text, then lay the gloss. Make them all
-- unique."). There is NO shared gloss overlay any more: every button
-- is its own little composition -- silhouette (corner radius), layout
-- (where the words sit), artwork built from frames, gradient
-- direction, border colour/weight and typeface are chosen per button
-- below. TAKE A JOB is a clipboard with a checklist, SHOP wears a
-- striped awning, SET is a gear, SPRAY is a droplet burst, FINISH
-- flies a chequered flag... Repeatable rows (take/buy/toggles) get a
-- deterministic design from their own text/colour/position so no two
-- neighbours match either. All artwork is inset >=3px and rounded:
-- ClipsDescendants clips the rectangle, not the corner radius, so a
-- flush square-cornered shape would poke a square outline outside a
-- pill/circle silhouette (the old sheen/streak bug). BorderSizePixel
-- is 0 everywhere for the same reason.
local function button(parent, text, size, pos, bg, fontSize)
	local base = bg or COL.panelLight
	local w = (size and size.X.Offset > 0) and size.X.Offset or 120
	local h = (size and size.Y.Offset > 0) and size.Y.Offset or 44
	local key = string.upper(text or "")
	-- design: art, radius(scale), gradient rotation, border, font
	local D = { art = "hash", radius = 0.5, rot = 90, stroke = COL.stroke,
		thick = 3, font = Enum.Font.GothamBlack, mid = 0.45 }
	if key == "TAKE A JOB" or key == "JOBS" then
		D = { art = "clipboard", radius = 0.16, rot = 100, stroke = COL.gold, thick = 3, font = Enum.Font.GothamBlack, mid = 0.4 }
	elseif key == "SHOP" then
		D = { art = "awning", radius = 0.26, rot = 78, stroke = Color3.fromRGB(255, 244, 214), thick = 3, font = Enum.Font.FredokaOne, mid = 0.55 }
	elseif key == "SET" then
		D = { art = "gear", radius = 0.5, rot = 45, stroke = COL.sky, thick = 3, font = Enum.Font.Michroma, mid = 0.5 }
	elseif key == "CO-OP CREW" then
		D = { art = "crew", radius = 0.5, rot = 115, stroke = COL.teal, thick = 3, font = Enum.Font.Nunito, mid = 0.42 }
	elseif key == "PRESTIGE" then
		D = { art = "crown", radius = 0.3, rot = 65, stroke = COL.gold, thick = 4, font = Enum.Font.LuckiestGuy, mid = 0.38 }
	elseif key == "TROPHIES" then
		D = { art = "trophy", radius = 0.34, rot = 125, stroke = Color3.fromRGB(255, 220, 120), thick = 3, font = Enum.Font.FredokaOne, mid = 0.5 }
	elseif string.find(key, "SPRAY", 1, true) then
		D = { art = "droplet", radius = 0.5, rot = 55, stroke = COL.foam, thick = 4, font = Enum.Font.Bangers, mid = 0.42 }
	elseif string.find(key, "FOAM", 1, true) then
		D = { art = "bubbles", radius = 0.3, rot = 105, stroke = COL.foam, thick = 3, font = Enum.Font.FredokaOne, mid = 0.5 }
	elseif string.find(key, "FAN", 1, true) then
		D = { art = "fan", radius = 0.24, rot = 70, stroke = COL.cyan, thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	elseif string.find(key, "JET", 1, true) then
		D = { art = "jet", radius = 0.24, rot = 20, stroke = Color3.fromRGB(150, 230, 255), thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	elseif string.find(key, "TURBO", 1, true) then
		D = { art = "turbo", radius = 0.24, rot = 140, stroke = Color3.fromRGB(255, 170, 0), thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	elseif string.find(key, "SURFACE", 1, true) then
		D = { art = "surface", radius = 0.24, rot = 90, stroke = COL.teal, thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	elseif string.find(key, "FINISH JOB", 1, true) then
		D = { art = "flag", radius = 0.28, rot = 85, stroke = COL.gold, thick = 3, font = Enum.Font.GothamBlack, mid = 0.5 }
	elseif string.find(key, "RETURN TO HUB", 1, true) then
		D = { art = "house", radius = 0.36, rot = 110, stroke = COL.sky, thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	elseif key == "EXIT" then
		D = { art = "door", radius = 0.22, rot = 60, stroke = Color3.fromRGB(255, 180, 140), thick = 3, font = Enum.Font.Oswald, mid = 0.45 }
	elseif key == "ACCEPT" then
		D = { art = "check", radius = 0.5, rot = 95, stroke = COL.green, thick = 4, font = Enum.Font.FredokaOne, mid = 0.42 }
	elseif key == "DECLINE" then
		D = { art = "cross", radius = 0.2, rot = 130, stroke = COL.red, thick = 3, font = Enum.Font.Oswald, mid = 0.5 }
	elseif string.find(key, "LEAVE CREW", 1, true) then
		D = { art = "leave", radius = 0.3, rot = 75, stroke = Color3.fromRGB(255, 170, 150), thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	elseif string.find(key, "MUTE", 1, true) then
		D = { art = "speaker", radius = 0.22, rot = 100, stroke = COL.sky, thick = 3, font = Enum.Font.Nunito, mid = 0.5 }
	elseif key == "X" or key == "-" then
		D = { art = key == "X" and "cross" or "minus", radius = 0.32, rot = 45, stroke = Color3.fromRGB(255, 200, 190), thick = 3, font = Enum.Font.GothamBlack, mid = 0.5 }
	elseif key == "NEXT" then
		D = { art = "chevrons", radius = 0.5, rot = 90, stroke = COL.teal, thick = 3, font = Enum.Font.FredokaOne, mid = 0.45 }
	elseif string.find(key, "GO TO", 1, true) then
		D = { art = "path", radius = 0.3, rot = 80, stroke = COL.green, thick = 3, font = Enum.Font.GothamBlack, mid = 0.42 }
	elseif string.find(key, "RESUME", 1, true) then
		D = { art = "resume", radius = 0.3, rot = 120, stroke = COL.cyan, thick = 3, font = Enum.Font.GothamBlack, mid = 0.42 }
	elseif key == "LOCKED" then
		D = { art = "padlock", radius = 0.18, rot = 90, stroke = Color3.fromRGB(170, 180, 200), thick = 3, font = Enum.Font.Oswald, mid = 0.55 }
	elseif key == "ON SITE" then
		D = { art = "pin", radius = 0.3, rot = 70, stroke = COL.gold, thick = 3, font = Enum.Font.GothamBlack, mid = 0.42 }
	elseif key == "TAKEN" or key == "COOLDOWN" then
		D = { art = key == "TAKEN" and "slash" or "clock", radius = 0.18, rot = 110, stroke = Color3.fromRGB(170, 180, 200), thick = 3, font = Enum.Font.Oswald, mid = 0.55 }
	elseif string.find(key, "BUY", 1, true) then
		D = { art = "coins", radius = 0.3, rot = 65, stroke = COL.gold, thick = 3, font = Enum.Font.FredokaOne, mid = 0.42 }
	elseif key == "MAXED" then
		D = { art = "star", radius = 0.3, rot = 45, stroke = COL.gold, thick = 4, font = Enum.Font.LuckiestGuy, mid = 0.5 }
	elseif string.find(key, "AT THE HUB", 1, true) then
		D = { art = "house", radius = 0.3, rot = 95, stroke = Color3.fromRGB(170, 180, 200), thick = 3, font = Enum.Font.Nunito, mid = 0.5 }
	elseif key == "GAS" then
		D = { art = "pedalgas", radius = 0.28, rot = 90, stroke = COL.green, thick = 4, font = Enum.Font.Bangers, mid = 0.42 }
	elseif string.find(key, "BRAKE", 1, true) then
		D = { art = "pedalbrake", radius = 0.2, rot = 90, stroke = COL.red, thick = 4, font = Enum.Font.Bangers, mid = 0.5 }
	elseif key == "<" or key == ">" then
		D = { art = key == "<" and "steerleft" or "steerright", radius = 0.5, rot = key == "<" and 135 or 45, stroke = COL.sky, thick = 4, font = Enum.Font.GothamBlack, mid = 0.45 }
	elseif key == "ON" or key == "OFF" or key == "HIGH" or key == "BALANCED"
		or string.find(key, "%%") or string.find(key, "HOLD", 1, true) then
		D = { art = "switch", radius = 0.5, rot = 90, stroke = COL.teal, thick = 3, font = Enum.Font.Nunito, mid = 0.45 }
	end
	local b = make("TextButton", {
		BackgroundColor3 = base,
		BackgroundTransparency = 0, -- UI16 solid chunky buttons
		BorderSizePixel = 0,
		Size = size,
		Position = pos or UDim2.fromOffset(0, 0),
		Font = D.font,
		TextSize = fontSize or 16,
		TextColor3 = COL.text,
		Text = text or "",
		AutoButtonColor = true,
		TextWrapped = true,
		TextScaled = false,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(D.radius, 0) }, b)
	stroke(b, D.stroke, D.thick + 1) -- UI16 chunkier outline
	-- gradient is part of each design (direction + stops vary), not a
	-- gloss layer laid over the top
	local grad = make("UIGradient", { Rotation = D.rot }, b)
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(math.min(1, base.R * 1.5 + 0.16), math.min(1, base.G * 1.5 + 0.16), math.min(1, base.B * 1.5 + 0.16))),
		ColorSequenceKeypoint.new(D.mid, base),
		ColorSequenceKeypoint.new(1, Color3.new(base.R * 0.6, base.G * 0.6, base.B * 0.7)) })
	b.TextStrokeColor3 = Color3.fromRGB(32, 28, 64); b.TextStrokeTransparency = 0
	b.ClipsDescendants = true
	-- artwork primitives (inset + rounded, always)
	local function fr(part, x, y, fw, fh, color, transp, rot, rad)
		local f = make("Frame", { Name = "BtnHighlight_" .. D.art .. "_" .. part,
			Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(fw, fh),
			BackgroundColor3 = color, BackgroundTransparency = transp or 0,
			BorderSizePixel = 0, Rotation = rot or 0 }, b)
		make("UICorner", { CornerRadius = UDim.new(rad or 0.5, 0) }, f)
		return f
	end
	local function ring(part, x, y, d, color, thick)
		local f = fr(part, x, y, d, d, color, 1)
		make("UIStroke", { Color = color, Thickness = thick or 3, Transparency = 0.1 }, f)
		return f
	end
	local function pad(left, right, top, bottom)
		make("UIPadding", { PaddingLeft = UDim.new(0, left or 0),
			PaddingRight = UDim.new(0, right or 0), PaddingTop = UDim.new(0, top or 0),
			PaddingBottom = UDim.new(0, bottom or 0) }, b)
	end
	local INK = Color3.fromRGB(32, 28, 64)
	local CREAM = Color3.fromRGB(255, 244, 214)
	if D.art == "clipboard" then
		-- paper sheet on the left with checklist rows; words right
		fr("paper", 7, 8, 32, h - 16, CREAM, 0.05, 0, 0.18)
		fr("clip", 16, 3, 14, 9, COL.gold, 0, 0, 0.4)
		fr("clipHole", 21, 5, 4, 4, INK, 0.25)
		for i = 0, 2 do
			local y = 16 + i * 12
			ring("box" .. i, 11, y, 7, Color3.fromRGB(20, 110, 80), 2)
			if i < 2 then fr("tick" .. i, 12, y + 2, 5, 3, COL.green, 0, -18, 0.5) end
			fr("line" .. i, 21, y + 2, 14 - i * 3, 3, Color3.fromRGB(90, 110, 140), 0.35)
		end
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(46, 6, 4, 0)
	elseif D.art == "awning" then
		-- striped shop awning scallops across the top; words below
		local n = 5
		for i = 0, n - 1 do
			local x = 6 + i * ((w - 12) / n)
			fr("scallop" .. i, x, 3, (w - 12) / n - 2, 15,
				i % 2 == 0 and CREAM or Color3.fromRGB(200, 60, 60), 0.08)
		end
		ring("tagHole", w - 17, h - 17, 9, CREAM, 2)
		pad(4, 4, 16, 2)
	elseif D.art == "gear" then
		-- gear teeth around the rim, hub behind the word
		for i = 0, 7 do
			local a = i * math.pi / 4
			local cx, cy = w / 2 + math.cos(a) * (w / 2 - 11), h / 2 + math.sin(a) * (h / 2 - 11)
			fr("tooth" .. i, cx - 5, cy - 5, 10, 10, COL.sky, 0.35, math.deg(a), 0.3)
		end
		ring("hub", w / 2 - 17, h / 2 - 17, 34, Color3.fromRGB(180, 225, 255), 3)
	elseif D.art == "crew" then
		for i = 0, 1 do
			local x = 9 + i * 19
			fr("head" .. i, x + 3, 8, 11, 11, i == 0 and Color3.fromRGB(255, 205, 160) or Color3.fromRGB(198, 140, 95), 0)
			fr("shoulders" .. i, x, 21, 17, 13, i == 0 and COL.teal or COL.gold, 0.1, 0, 0.45)
		end
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(50, 6, 0, 0)
	elseif D.art == "crown" then
		for i = 0, 2 do
			fr("point" .. i, w / 2 - 22 + i * 16, 4 + (i == 1 and 0 or 4), 11, 11, COL.gold, 0, 45, 0.25)
		end
		fr("band", w / 2 - 24, 15, 48, 6, Color3.fromRGB(255, 220, 120), 0, 0, 0.5)
		pad(4, 4, 18, 0)
	elseif D.art == "trophy" then
		fr("cup", 10, 7, 20, 16, COL.gold, 0, 0, 0.35)
		ring("handleL", 5, 10, 10, COL.gold, 3)
		ring("handleR", 25, 10, 10, COL.gold, 3)
		fr("stem", 17, 24, 6, 8, Color3.fromRGB(220, 170, 40), 0, 0, 0.3)
		fr("base", 11, 33, 18, 5, Color3.fromRGB(160, 110, 30), 0, 0, 0.4)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(42, 4, 0, 0)
	elseif D.art == "droplet" then
		fr("drop", w / 2 - 13, 12, 26, 26, COL.water, 0.15)
		fr("dropTip", w / 2 - 7, 4, 14, 14, COL.water, 0.15, 45, 0.3)
		fr("dropShine", w / 2 - 8, 18, 7, 10, COL.foam, 0.35, -15)
		for i = 0, 4 do
			local a = math.rad(-50 + i * 25)
			fr("sprayDot" .. i, w / 2 + math.cos(a) * 42 - 3, 34 + math.sin(a) * 30 - 3,
				6, 6, COL.cyan, 0.3)
		end
		ring("ripple", w / 2 - 34, h - 30, 68, Color3.fromRGB(150, 225, 255), 3)
		pad(6, 6, 34, 4)
	elseif D.art == "bubbles" then
		ring("bub1", 4, 4, 15, COL.foam, 2)
		ring("bub2", 13, 15, 10, Color3.fromRGB(200, 240, 255), 2)
		ring("bub3", w - 18, h - 18, 13, COL.foam, 2)
		fr("bubDot", w - 13, 5, 6, 6, COL.foam, 0.4)
	elseif D.art == "fan" then
		for i = 0, 2 do
			fr("ray" .. i, 5, 5 + i * 7, 22, 4, COL.cyan, 0.45, -18 + i * 18)
		end
		fr("nozzleDot", 4, 10, 7, 7, COL.foam, 0.2)
	elseif D.art == "jet" then
		fr("beam", 4, 6, w - 18, 5, Color3.fromRGB(180, 235, 255), 0.35)
		fr("beamTip", w - 15, 4, 9, 9, COL.foam, 0.2, 45, 0.3)
	elseif D.art == "turbo" then
		for i = 0, 4 do
			local a = i * 1.25
			fr("swirl" .. i, w - 24 + math.cos(a) * 9, 13 + math.sin(a) * 8, 7, 7,
				Color3.fromRGB(255, 190, 80), 0.3)
		end
	elseif D.art == "surface" then
		fr("deck", 8, h - 13, w - 16, 6, COL.teal, 0.25, 0, 0.5)
		for i = 0, 5 do
			fr("bristle" .. i, 12 + i * ((w - 24) / 5), h - 8, 3, 5, CREAM, 0.4, 0, 0.5)
		end
	elseif D.art == "flag" then
		local n = math.floor((w - 16) / 13)
		for i = 0, n - 1 do
			for j = 0, 1 do
				fr("sq" .. i .. "_" .. j, 8 + i * 13, 4 + j * 7, 12, 6,
					(i + j) % 2 == 0 and INK or CREAM, 0.15, 0, 0.15)
			end
		end
		pad(4, 4, 15, 0)
	elseif D.art == "house" then
		fr("roof", 9, 9, 18, 18, Color3.fromRGB(220, 90, 70), 0.05, 45, 0.2)
		fr("walls", 10, 20, 16, h - 27, CREAM, 0.1, 0, 0.15)
		fr("door", 15, h - 17, 7, 10, Color3.fromRGB(120, 80, 50), 0, 0, 0.3)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(36, 6, 0, 0)
	elseif D.art == "door" then
		fr("doorFrame", w - 30, 7, 20, h - 14, CREAM, 0.25, 0, 0.2)
		fr("arrowShaft", w - 26, h / 2 - 3, 14, 6, COL.gold, 0)
		fr("arrowHead", w - 16, h / 2 - 7, 10, 10, COL.gold, 0, 45, 0.25)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 36, 0, 0)
	elseif D.art == "check" then
		fr("tickShort", 12, h / 2, 16, 7, COL.foam, 0, 40)
		fr("tickLong", 22, h / 2 - 13, 26, 7, COL.foam, 0, -42)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(54, 6, 0, 0)
	elseif D.art == "cross" then
		local s = math.min(w, h)
		fr("barA", w / 2 - s * 0.26, h / 2 - 3, s * 0.52, 6, Color3.fromRGB(255, 220, 210), 0.1, 45)
		fr("barB", w / 2 - s * 0.26, h / 2 - 3, s * 0.52, 6, Color3.fromRGB(255, 220, 210), 0.1, -45)
		if key == "X" then b.TextTransparency = 1 end
	elseif D.art == "minus" then
		fr("bar", w / 2 - 9, h / 2 - 3, 18, 6, CREAM, 0.1)
		b.TextTransparency = 1
	elseif D.art == "leave" then
		fr("figHead", 12, 9, 11, 11, Color3.fromRGB(255, 205, 160), 0)
		fr("figBody", 9, 22, 17, 13, COL.red, 0.15, 0, 0.45)
		fr("awayArrow", 30, h / 2 - 3, 14, 6, CREAM, 0.2, 180)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(52, 6, 0, 0)
	elseif D.art == "speaker" then
		fr("cabinet", 12, h / 2 - 8, 10, 16, CREAM, 0.1, 0, 0.25)
		fr("cone", 20, h / 2 - 11, 15, 15, COL.sky, 0.15, 45, 0.2)
		ring("wave", 30, h / 2 - 10, 20, Color3.fromRGB(180, 225, 255), 3)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(58, 6, 0, 0)
	elseif D.art == "chevrons" then
		for i = 0, 1 do
			fr("chevTop" .. i, w - 30 + i * 12, h / 2 - 11, 14, 6, COL.foam, 0.15, 40)
			fr("chevBot" .. i, w - 30 + i * 12, h / 2 + 4, 14, 6, COL.foam, 0.15, -40)
		end
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(12, 34, 0, 0)
	elseif D.art == "path" then
		for i = 0, 3 do
			fr("step" .. i, w - 34 + i * 8, h - 16 - i * 8, 6, 6, COL.foam, 0.25)
		end
		fr("pinHead", w - 16, 5, 11, 11, COL.gold, 0)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 38, 0, 0)
	elseif D.art == "resume" then
		ring("loop", w - 34, h / 2 - 14, 28, COL.cyan, 4)
		fr("loopHead", w - 14, 6, 10, 10, COL.foam, 0, 45, 0.25)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 40, 0, 0)
	elseif D.art == "padlock" then
		ring("shackle", w - 32, 8, 20, Color3.fromRGB(200, 210, 230), 4)
		fr("body", w - 35, 22, 26, 24, Color3.fromRGB(150, 160, 185), 0.1, 0, 0.25)
		fr("keyhole", w - 25, 30, 6, 10, INK, 0.2)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 42, 0, 0)
	elseif D.art == "pin" then
		fr("pinHead", w - 30, 8, 20, 20, COL.gold, 0)
		fr("pinTip", w - 25, 24, 10, 10, COL.gold, 0, 45, 0.25)
		fr("pinDot", w - 24, 14, 8, 8, INK, 0.15)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 38, 0, 0)
	elseif D.art == "slash" then
		ring("disc", w - 36, h / 2 - 14, 28, Color3.fromRGB(200, 210, 230), 4)
		fr("slashBar", w - 34, h / 2 - 3, 24, 6, COL.red, 0.1, -45)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 42, 0, 0)
	elseif D.art == "clock" then
		ring("face", w - 36, h / 2 - 14, 28, CREAM, 4)
		fr("handH", w - 23, h / 2 - 11, 4, 11, INK, 0.1, 0, 0.5)
		fr("handM", w - 22, h / 2 - 2, 10, 4, INK, 0.1, 0, 0.5)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(10, 42, 0, 0)
	elseif D.art == "coins" then
		for i = 0, 2 do
			fr("coin" .. i, 8 + (i % 2) * 4, h - 18 - i * 8, 24, 10, COL.gold, 0.05)
		end
		fr("coinShine", 13, h - 34, 8, 4, CREAM, 0.3, -12)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(40, 6, 0, 0)
	elseif D.art == "star" then
		fr("starA", w / 2 - 11, 5, 22, 22, COL.gold, 0.1, 0, 0.3)
		fr("starB", w / 2 - 11, 5, 22, 22, Color3.fromRGB(255, 220, 120), 0.1, 45, 0.3)
		pad(4, 4, 24, 0)
	elseif D.art == "pedalgas" then
		for i = 0, 3 do
			fr("rib" .. i, 18 + i * 26, h - 30, 12, 22, Color3.fromRGB(140, 255, 180), 0.4, 0, 0.4)
		end
		pad(6, 6, 0, 30)
	elseif D.art == "pedalbrake" then
		for i = 0, 2 do
			fr("rib" .. i, 16, h - 24 - i * 16, w - 32, 9, Color3.fromRGB(255, 180, 150), 0.4, 0, 0.5)
		end
		pad(6, 6, 0, 44)
	elseif D.art == "steerleft" or D.art == "steerright" then
		local dir = D.art == "steerleft" and -1 or 1
		ring("wheel", w / 2 - 30, h / 2 - 30, 60, Color3.fromRGB(180, 225, 255), 5)
		fr("spoke", w / 2 - 26, h / 2 - 3, 52, 6, COL.sky, 0.35, dir * 24)
		fr("hub", w / 2 - 8, h / 2 - 8, 16, 16, CREAM, 0.15)
		b.TextTransparency = 1
	elseif D.art == "switch" then
		fr("track", w - 42, h / 2 - 11, 36, 22, INK, 0.45)
		local on = key == "ON" or key == "HIGH"
		fr("knob", on and (w - 26) or (w - 39), h / 2 - 8, 16, 16,
			on and COL.green or CREAM, 0.05)
		b.TextXAlignment = Enum.TextXAlignment.Left
		pad(12, 48, 0, 0)
	end
	-- CREW3 hover/press: white inner ring on hover, ink shade on
	-- press. Feedback only (transparent at rest), so each button's
	-- own art/silhouette stays the design; no gloss template.
	do
		local ringF = make("Frame", { Name = "HoverRing", Active = false,
			Position = UDim2.fromOffset(3, 3), Size = UDim2.new(1, -6, 1, -6),
			BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 8 }, b)
		make("UICorner", { CornerRadius = UDim.new(D.radius, 0) }, ringF)
		local rs = make("UIStroke", { Color = COL.foam, Thickness = 3, Transparency = 1 }, ringF)
		local shade = make("Frame", { Name = "PressShade", Active = false,
			Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8),
			BackgroundColor3 = Color3.fromRGB(10, 16, 40), BackgroundTransparency = 1,
			BorderSizePixel = 0, ZIndex = 9 }, b)
		make("UICorner", { CornerRadius = UDim.new(D.radius, 0) }, shade)
		connect(b, "MouseEnter", function() rs.Transparency = 0.15 end)
		connect(b, "MouseLeave", function() rs.Transparency = 1; shade.BackgroundTransparency = 1 end)
		connect(b, "MouseButton1Down", function() shade.BackgroundTransparency = 0.72 end)
		connect(b, "MouseButton1Up", function() shade.BackgroundTransparency = 1 end)
	end
	if D.art == "hash" then
		-- deterministic one-off for repeatable rows: shape, tint,
		-- gradient direction, radius and border all derive from this
		-- button's own text/colour/position/size, so neighbours differ
		local seed = w * 3 + h * 7 + math.floor(base.R * 255) + math.floor(base.G * 255) * 2
			+ math.floor(base.B * 255) * 3
			+ (pos and (math.abs(pos.X.Offset) + math.abs(pos.Y.Offset) * 5) or 0)
		for i = 1, #key do seed += string.byte(key, i) * i end
		local tints = { COL.cyan, COL.gold, COL.teal, Color3.fromRGB(255, 170, 220),
			Color3.fromRGB(170, 255, 190), Color3.fromRGB(190, 180, 255), COL.sky, CREAM }
		local tint = tints[seed % #tints + 1]
		grad.Rotation = 35 + (seed % 10) * 11
		local cornerInst = b:FindFirstChildWhichIsA("UICorner")
		if cornerInst then cornerInst.CornerRadius = UDim.new(0.18 + (seed % 4) * 0.09, 0) end
		local shape = seed % 8
		if shape == 0 then -- bubble trio, corner varies with seed
			local cx = (seed % 2 == 0) and 5 or (w - 26)
			ring("bubA", cx, 4, 14, tint, 2)
			ring("bubB", cx + 9, 14, 9, tint, 2)
			fr("bubC", cx + 3, h - 11, 6, 6, tint, 0.4)
		elseif shape == 1 then -- wave along the bottom
			for i = 0, 3 do
				fr("wave" .. i, 8 + i * ((w - 16) / 4), h - 11 + (i % 2) * 3, (w - 16) / 4 - 3, 6, tint, 0.45)
			end
		elseif shape == 2 then -- dotted path to a pin
			for i = 0, 3 do
				fr("dot" .. i, 8 + i * 9, h - 13 - i * 6, 5, 5, tint, 0.35)
			end
			fr("pin", w - 17, 5, 10, 10, tint, 0.15, 45, 0.3)
		elseif shape == 3 then -- corner arc
			ring("arc", (seed % 2 == 0) and 4 or (w - 30), 4, 26, tint, 3)
			fr("arcDot", w / 2 - 3, h - 10, 6, 6, tint, 0.4)
		elseif shape == 4 then -- side pill
			fr("side", (seed % 2 == 0) and 5 or (w - 13), 8, 8, h - 16, tint, 0.45)
		elseif shape == 5 then -- sparkle + dot
			fr("spark", w - 20, 6, 11, 11, tint, 0.2, 45, 0.25)
			fr("sparkDot", 7, h - 13, 6, 6, tint, 0.35)
		elseif shape == 6 then -- underline ribbon
			fr("ribbon", 12, h - 10, w - 24, 5, tint, 0.4)
			fr("ribbonNotch", w / 2 - 5, h - 14, 10, 10, tint, 0.4, 45, 0.25)
		else -- ring + centre dot, offset by seed
			ring("ring", 6 + (seed % 3) * 4, h / 2 - 11, 22, tint, 3)
			fr("ringDot", 14 + (seed % 3) * 4, h / 2 - 3, 6, 6, tint, 0.25)
		end
	end
	return b
end

local function panelFrame(parent, size, pos)
	local f = make("Frame", {
		BackgroundColor3 = COL.panel,
		BackgroundTransparency = 0.03, -- UI16 near-solid panels
		Size = size,
		Position = pos,
		BorderSizePixel = 0,
	}, parent)
	corner(f, 20) -- UI16 rounder chunky panels
	stroke(f, COL.stroke, 4)
	local grad = make("UIGradient", { Rotation = 90 }, f)
	grad.Color = ColorSequence.new(Color3.fromRGB(28, 146, 196), Color3.fromRGB(14, 62, 112)) -- CREW3 vibrant wash
	-- CREW3 layered plate: inset lighter deck + bottom shade +
	-- corner bolts, tinted/placed from this panel's own size so
	-- coins/objective/tank/hotbar/rows/panels each read built, not
	-- flat. Created before any content, so content stays on top.
	do
		local pw = size.X.Offset > 0 and size.X.Offset or 200
		local ph = size.Y.Offset > 0 and size.Y.Offset or 100
		local plate = make("Frame", { Name = "PanelPlate", Active = false,
			Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 1, -12),
			BackgroundColor3 = Color3.fromRGB(120, 210, 250), BackgroundTransparency = 0.86,
			BorderSizePixel = 0, ZIndex = 0 }, f)
		corner(plate, 16)
		local shade = make("Frame", { Name = "PanelShade", Active = false,
			Position = UDim2.new(0, 10, 1, -16), Size = UDim2.new(1, -20, 0, 9),
			BackgroundColor3 = Color3.fromRGB(6, 20, 44), BackgroundTransparency = 0.55,
			BorderSizePixel = 0, ZIndex = 0 }, f)
		corner(shade, 5)
		for i, bx in ipairs({ 11, pw - 19 }) do
			local bolt = make("Frame", { Name = "PanelBolt" .. i, Active = false,
				Position = UDim2.fromOffset(bx, ph > 70 and 11 or 8),
				Size = UDim2.fromOffset(8, 8), BackgroundColor3 = COL.gold,
				BackgroundTransparency = 0.25, BorderSizePixel = 0, ZIndex = 0 }, f)
			corner(bolt, 4)
		end
	end
	return f
end

-- UI specialist cream/teal conversion (reference art): cream card,
-- thick teal rim, ink text, orange accents. Strips panelFrame's
-- navy gradient/plate/shade/bolts so cream reads clean. Applied
-- surface by surface: objective (done), coins/level, tank, hotbar,
-- rail tray. Every label on a cream surface must be ink/teal/orange
-- (gold/foam/muted-on-navy are unreadable on cream).
function state._creamify(f)
	f.BackgroundColor3 = Color3.fromRGB(255, 250, 238)
	f.BackgroundTransparency = 0
	for _, c in ipairs(f:GetChildren()) do
		if c:IsA("UIGradient") or c.Name == "PanelPlate"
			or c.Name == "PanelShade" or string.sub(c.Name, 1, 9) == "PanelBolt" then
			c:Destroy()
		elseif c:IsA("UIStroke") then
			c.Color = Color3.fromRGB(0, 150, 160); c.Thickness = 4; c.Transparency = 0
		end
	end
	return f
end
state._ink = Color3.fromRGB(16, 52, 74)
state._tealInk = Color3.fromRGB(0, 110, 120)
state._orangeInk = Color3.fromRGB(214, 96, 0)

-- A labelled fill bar. Returns frame, fill.
local function bar(parent, size, pos, fillColor)
	local back = make("Frame", {
		BackgroundColor3 = COL.dark,
		BackgroundTransparency = 0.25,
		Size = size,
		Position = pos,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, parent)
	corner(back, 8)
	stroke(back, COL.foam, 2) -- CREW3 crisp white rim on every bar
	local fill = make("Frame", {
		BackgroundColor3 = fillColor,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
	}, back)
	corner(fill, 8)
	-- CREW3: gradient + top shine inside the fill itself (scales
	-- with the fill, so XP/tank/job bars read glossy at any %)
	local fg = make("UIGradient", { Rotation = 90 }, fill)
	fg.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(math.min(1, fillColor.R * 1.45 + 0.14), math.min(1, fillColor.G * 1.45 + 0.14), math.min(1, fillColor.B * 1.45 + 0.14))),
		ColorSequenceKeypoint.new(0.55, fillColor),
		ColorSequenceKeypoint.new(1, Color3.new(fillColor.R * 0.62, fillColor.G * 0.62, fillColor.B * 0.72)) })
	local shine = make("Frame", { Name = "BarShine", Active = false,
		Position = UDim2.new(0, 3, 0, 2), Size = UDim2.new(1, -6, 0.34, 0),
		BackgroundColor3 = COL.foam, BackgroundTransparency = 0.55,
		BorderSizePixel = 0, ZIndex = 2 }, fill)
	corner(shine, 6)
	return back, fill
end

local function setBar(fill, fraction)
	fill.Size = UDim2.fromScale(clamp(fraction or 0, 0, 1), 1)
end

----------------------------------------------------------------------
-- GUI skeleton. UIScale lives under Root (a Frame), NOT the ScreenGui:
-- parenting it to the ScreenGui was the v2 scaling bug.
----------------------------------------------------------------------

for _, oldName in ipairs({ "PW3Gui", "PW4Gui" }) do
	local old = playerGui:FindFirstChild(oldName)
	if old then old:Destroy() end
end

local gui = make("ScreenGui", {
	Name = "PW4Gui",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 5,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local root = make("Frame", {
	Name = "Root",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	BorderSizePixel = 0,
}, gui)
local uiScale = make("UIScale", { Scale = 1 }, root)
-- UI version stamp (Bobby verify-the-update): print + tiny corner label
-- bottom-left under the tank (tank bottom is H-14, nozzle bar bottom
-- H-14 too, so H-13..H-1 never overlaps either at any width).
print("[Muse PW client] version 2027-01-02-ui19-dialogue")
state._versionLabel = label(root, "PW client 2027-01-02-ui19-dialogue", UDim2.fromOffset(200, 12),
	UDim2.new(0, 14, 1, -13), 11, COL.muted)
state._versionLabel.Name = "VersionLabel"
state._versionLabel.Visible = false -- UI specialist: dev stamp out of player view (print + SET panel keep it)
state._versionLabel.ZIndex = 99
-- Default Roblox backpack hotbar clipped the tool name ("Pressure
-- W nd" in Bobby's shot) and cannot be resized from here: turn it
-- off and use our own wide Pressure Wand slot in the nozzle bar
-- (below). Auto-equip on spawn already exists; the slot tap
-- equips/unequips. pcall: CoreGui may not be ready this frame.
pcall(function()
	game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
end)
-- Bobby Play 2026-12-31 root cause (ultrawide 2905x881, scale capped
-- 1.15): UIScale multiplies the WHOLE root incl. scale-based child
-- positions, so right/bottom-anchored HUD (JOBS/SHOP/SET, job card,
-- tank, nozzle bar) landed 15% past the screen edge -- JOBS x was
-- (2905-332)*1.15 = 2959, off-screen; objective centre shifted right
-- the same way. Fix in updateScale: root Size = 1/scale so the scaled
-- root exactly fills the screen and anchors land where designed.
-- IgnoreGuiInset stays true (crosshair/marker math is in viewport px),
-- so the top row sits 64 design units down (~64px at scale 1;
-- topbar pills are ~58px tall). Literal, not a local: 200-local cap.

-- Top-left: coins + level/XP ---------------------------------------
local topLeft = panelFrame(root, UDim2.fromOffset(252, 84), UDim2.fromOffset(14, 64)) -- UI16 compact coins/level pill (next-goal folded into objective card)
topLeft.Name = "CoinsPanel"
state._creamify(topLeft)
-- DEEP4 drawn coin stack (shaded ellipses, RoCode-bar icon): three
-- stacked coins with ink outline + gloss dot, no image asset.
do
	for i = 0, 2 do
		local coin = make("Frame", { Name = "CoinStack" .. i,
			Size = UDim2.fromOffset(30, 13),
			Position = UDim2.fromOffset(10 + (i % 2) * 3, 24 - i * 8),
			BackgroundColor3 = Color3.fromRGB(255, 196, 40 - i * 4),
			BorderSizePixel = 0, ZIndex = 8 }, topLeft)
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, coin)
		make("UIStroke", { Thickness = 2, Color = Color3.fromRGB(122, 74, 10) }, coin)
		local glossDot = make("Frame", { Name = "CoinGloss",
			Size = UDim2.fromOffset(9, 4), Position = UDim2.fromOffset(5, 2),
			BackgroundColor3 = Color3.fromRGB(255, 244, 190),
			BackgroundTransparency = 0.25, BorderSizePixel = 0, ZIndex = 9 }, coin)
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, glossDot)
	end
end
-- GENERATED IMAGE ICONS (Bobby redirect 2027-01-01: image-generator
-- icons, drawn UI is fallback only). ImageLabel wired to uploaded
-- IDs in ReplicatedStorage/MuseTextures/<UI_*Icon> (bare or _vN,
-- highest version wins, every same-name folder scanned). Visible
-- ONLY when an ID exists; drawn art underneath is complete without.
-- ViewportFrame / MuseIconModels dependence REMOVED.
function state._museIcon(parent, texName, x, y, w, h, z, altName)
	local img = make("ImageLabel", { Name = "MuseIcon_" .. texName,
		Size = UDim2.fromOffset(w, h), Position = UDim2.fromOffset(x, y),
		BackgroundTransparency = 1, BorderSizePixel = 0, Active = false,
		ScaleType = Enum.ScaleType.Fit, ZIndex = z or 90, Visible = false }, parent)
	make("UICorner", { CornerRadius = UDim.new(0.25, 0) }, img)
	local function bestId(base)
		local best, bestVer = nil, -1
		for _, folder in ipairs(ReplicatedStorage:GetChildren()) do
			if folder.Name == "MuseTextures" then
				for _, child in ipairs(folder:GetChildren()) do
					local ver = nil
					if child.Name == base then ver = 0
					elseif string.sub(child.Name, 1, #base + 2) == base .. "_v" then
						local digits = string.sub(child.Name, #base + 3)
						if string.match(digits, "^%d+$") then ver = tonumber(digits) end
					end
					if ver and ver > bestVer and type(child.Value) == "string" and child.Value ~= "" then
						best, bestVer = child.Value, ver
					end
				end
			end
		end
		return best
	end
	local function apply()
		local id = bestId(string.gsub(texName, "_v%d+$", ""))
		if not id and altName then id = bestId(string.gsub(altName, "_v%d+$", "")) end
		if id then img.Image = id; img.Visible = true else img.Visible = false end
	end
	apply()
	ReplicatedStorage.ChildAdded:Connect(function(c)
		if c.Name == "MuseTextures" then c.ChildAdded:Connect(apply); apply() end
	end)
	for _, folder in ipairs(ReplicatedStorage:GetChildren()) do
		if folder.Name == "MuseTextures" then folder.ChildAdded:Connect(apply) end
	end
	return img
end
-- Coin stack image icon over the drawn stack (drawn = fallback).
state._museIcon(topLeft, "UI_CoinStackIcon", 2, 0, 44, 44, 10, "UI_CoinIcon")
local coinsLabel = label(topLeft, "Coins  0", UDim2.fromOffset(192, 34), UDim2.fromOffset(48, 2), 26, state._ink)
coinsLabel.Font = Enum.Font.FredokaOne -- UI16
local levelLabel = label(topLeft, "Level 1", UDim2.fromOffset(140, 22), UDim2.fromOffset(12, 38), 16, state._tealInk)
local xpText = label(topLeft, "0 / 100 XP", UDim2.fromOffset(88, 22), UDim2.fromOffset(152, 38), 13, state._ink, Enum.TextXAlignment.Right)
local _, xpFill = bar(topLeft, UDim2.fromOffset(228, 12), UDim2.fromOffset(12, 62), COL.cyan)
-- CREW3 coins/level layering: dark coin pill + level pill behind
-- the words (Z0, under labels), gold ring round the coin stack,
-- star badge by the XP text; type hierarchy up a notch.
do
	local function pill(x, y, w, h, col, transp)
		local f = make("Frame", { Name = "CoinsPill", Active = false,
			Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
			BackgroundColor3 = col, BackgroundTransparency = transp,
			BorderSizePixel = 0, ZIndex = 0 }, topLeft)
		corner(f, math.floor(h / 2)); return f
	end
	pill(44, 3, 200, 31, Color3.fromRGB(255, 255, 255), 0.35)
	pill(8, 39, 128, 20, Color3.fromRGB(190, 235, 230), 0.25)
	local ringF = make("Frame", { Name = "CoinRing", Active = false,
		Position = UDim2.fromOffset(4, 2), Size = UDim2.fromOffset(40, 34),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 7 }, topLeft)
	corner(ringF, 17)
	make("UIStroke", { Color = COL.gold, Thickness = 2.5, Transparency = 0.2 }, ringF)
	for i = 0, 1 do
		local st = make("Frame", { Name = "XpStar" .. i, Active = false,
			Position = UDim2.fromOffset(138 + i * 2, 42), Size = UDim2.fromOffset(11, 11),
			BackgroundColor3 = i == 0 and COL.gold or Color3.fromRGB(255, 230, 150),
			BorderSizePixel = 0, Rotation = i * 45, ZIndex = 3 }, topLeft)
		corner(st, 3)
	end
	coinsLabel.TextSize = 28
	levelLabel.Font = Enum.Font.FredokaOne; levelLabel.TextSize = 17
	xpText.Font = Enum.Font.GothamBold; xpText.TextSize = 14
end
-- CREW-A next-goal HUD (always visible): spray-chevron tag + cheapest
-- unowned upgrade + coin progress. Own look: angled water chevrons.
do
	state._nextGoalChevs = {}
	for i = 0, 2 do
		local ch = make("Frame", { Name = "NextGoalChevron" .. i,
			Size = UDim2.fromOffset(7, 16), Position = UDim2.fromOffset(12 + i * 11, 88),
			BackgroundColor3 = COL.cyan, BorderSizePixel = 0, Rotation = 32, ZIndex = 8 }, topLeft)
		make("UICorner", { CornerRadius = UDim.new(0.4, 0) }, ch)
		state._nextGoalChevs[i + 1] = ch
	end
	state._nextGoal = label(topLeft, "STEP 1: Connecting...\nwaiting for the shop prices",
		UDim2.fromOffset(196, 30), UDim2.fromOffset(48, 82), 13, COL.gold) -- TASK-C: 2-line wrap height (was clipping)
	state._nextGoal.Name = "NextGoal"
	state._nextGoal.TextWrapped = true
	-- UI16: next-goal is no longer its own HUD row; the objective
	-- card subline mirrors this text (state._syncObjectiveSub).
	state._nextGoal.Visible = false
	for _, ch in ipairs(state._nextGoalChevs) do ch.Visible = false end
	local _, ngFill = bar(topLeft, UDim2.fromOffset(228, 10), UDim2.fromOffset(12, 62), COL.gold)
	ngFill.Parent.Visible = false -- UI16 folded into objective
	state._nextGoalFill = ngFill
end

-- Top-center: objective (pill bg + 2-line wrap box; the old 460x34
-- single-line box clipped "First finish pays..." in Bobby's shot) ----
-- UI16 VISIBLE REDESIGN: this is the ONE objective card. The old
-- spawn stack (this pill + WorkerE objective card + tutorial card
-- + next-goal row + job card + minimap) is gone: STEP/tutorial and
-- next-goal/distance live in this card's gold subline, WorkerE card
-- and tutorial card never show, job card only on a job/site, and
-- the minimap starts hidden behind its MAP toggle.
local objective = label(panelFrame(root, UDim2.fromOffset(420, 116), UDim2.new(0.5, -210, 0, 64)), "STEP 1: Connecting...\nwaiting for the shop prices",
	UDim2.fromOffset(344, 60), UDim2.fromOffset(64, 2), 17, COL.text, Enum.TextXAlignment.Center)
objective.Parent.Name = "ObjectivePill"
objective.Parent.ZIndex = 6
-- UI specialist vs reference art: cream card + teal rim + ink
-- text (was dark navy slab); strip panelFrame gradient/plate so
-- the cream reads clean, keep chunky corner
state._creamify(objective.Parent)
objective.TextColor3 = Color3.fromRGB(16, 52, 74)
objective.Font = Enum.Font.FredokaOne
objective.Name = "Objective"
objective.ZIndex = 7
objective.TextWrapped = true
do -- gold subline: tutorial STEP / next-goal / dirt distance
	local sub = label(objective.Parent, "", UDim2.fromOffset(344, 24),
		UDim2.fromOffset(64, 60), 13, Color3.fromRGB(214, 96, 0), Enum.TextXAlignment.Center) -- orange on cream (gold was unreadable)
	sub.Name = "ObjectiveSub"
	sub.ZIndex = 7
	state._objectiveSub = sub
	function state._syncObjectiveSub()
		local tut = state._tutLine
		local line = tut or ""
		if not tut and state._nextGoal and state._nextGoal.Text ~= ""
			and not string.find(objective.Text, state._nextGoal.Text, 1, true) then
			line = state._nextGoal.Text:gsub("\n", " -- ")
		end
		if state._objDistText and state._objDistText ~= "" then
			line = (line ~= "" and (line .. "  ·  ") or "") .. state._objDistText
		end
		if sub.Text ~= line then sub.Text = line end
		-- tutorial Next/X ride the card's bottom-right (see tutPanel)
		sub.Size = UDim2.fromOffset(tut and 244 or 344, 22)
		sub.Position = UDim2.fromOffset(64, 60)
		sub.TextXAlignment = tut and Enum.TextXAlignment.Left
			or Enum.TextXAlignment.Center
	end
end

-- CREW3 objective dressing: target badge (rings + gold centre +
-- flag) left of the words, gold divider over the subline. One
-- card, layered -- no extra spawn cards.
do
	local card = objective.Parent
	local badge = make("Frame", { Name = "ObjectiveBadge", Active = false,
		Position = UDim2.fromOffset(10, 12), Size = UDim2.fromOffset(46, 46),
		BackgroundColor3 = Color3.fromRGB(255, 170, 40), BorderSizePixel = 0, ZIndex = 7 }, card)
	corner(badge, 23)
	make("UIStroke", { Color = COL.foam, Thickness = 3, Transparency = 0.1 }, badge)
	local inner = make("Frame", { Name = "ObjectiveBadgeInner", Active = false,
		Position = UDim2.fromOffset(9, 9), Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = Color3.fromRGB(230, 70, 60), BorderSizePixel = 0, ZIndex = 8 }, badge)
	corner(inner, 14)
	local dot = make("Frame", { Name = "ObjectiveBadgeDot", Active = false,
		Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = COL.foam, BorderSizePixel = 0, ZIndex = 9 }, inner)
	corner(dot, 4)
	local tag = label(card, "GOAL", UDim2.fromOffset(46, 16), UDim2.fromOffset(10, 62), 12, COL.gold, Enum.TextXAlignment.Center)
	tag.TextColor3 = Color3.fromRGB(214, 96, 0)
	tag.Font = Enum.Font.FredokaOne; tag.ZIndex = 8
	local div = make("Frame", { Name = "ObjectiveDivider", Active = false,
		Position = UDim2.fromOffset(64, 57), Size = UDim2.fromOffset(344, 3),
		BackgroundColor3 = Color3.fromRGB(0, 170, 180), BackgroundTransparency = 0.25,
		BorderSizePixel = 0, ZIndex = 6 }, card)
	corner(div, 2)
end

-- Objective progress bar + reward chip (reference: bar + % +
-- REWARD coin chip). Job: clean % / pay-now~full. Hub: coins
-- toward next goal / goal price. Tutorial Next/X replace chip.
do
	local card = objective.Parent
	local back, fill = bar(card, UDim2.fromOffset(176, 14), UDim2.fromOffset(64, 89), COL.teal)
	back.Name = "ObjectiveProgress"; back.ZIndex = 7
	back.BackgroundColor3 = Color3.fromRGB(226, 238, 232); back.BackgroundTransparency = 0
	for _, c in ipairs(back:GetChildren()) do
		if c:IsA("UIStroke") then c.Color = Color3.fromRGB(0, 150, 160); c.Thickness = 2 end
	end
	fill.ZIndex = 8
	local pct = label(card, "", UDim2.fromOffset(46, 18), UDim2.fromOffset(244, 86), 15,
		state._tealInk, Enum.TextXAlignment.Left)
	pct.Name = "ObjectivePct"; pct.Font = Enum.Font.FredokaOne; pct.ZIndex = 8
	local chip = make("Frame", { Name = "ObjectiveReward", Active = false,
		Position = UDim2.fromOffset(294, 83), Size = UDim2.fromOffset(114, 28),
		BackgroundColor3 = Color3.fromRGB(255, 243, 214), BorderSizePixel = 0, ZIndex = 7 }, card)
	corner(chip, 14)
	make("UIStroke", { Color = Color3.fromRGB(244, 140, 26), Thickness = 2.5 }, chip)
	local chipText = label(chip, "", UDim2.fromOffset(110, 28), UDim2.fromOffset(2, 0), 13,
		state._orangeInk, Enum.TextXAlignment.Center)
	chipText.Name = "ObjectiveRewardText"; chipText.Font = Enum.Font.FredokaOne; chipText.ZIndex = 8
	state._objProgFill, state._objPct, state._objRewardChip, state._objRewardText = fill, pct, chip, chipText
	local baseSync = state._syncObjectiveSub
	function state._syncObjectiveSub()
		baseSync()
		local job = state.job
		local frac, reward
		if type(job) == "table" and tonumber(job.pct) ~= nil then
			frac = clamp((tonumber(job.pct) or 0) / 100, 0, 1)
			local pay = tonumber(job.estPay) or math.floor((tonumber(job.pay) or 0) * 1.25 + 0.5)
			reward = pay > 0 and ("~" .. fmt(pay)) or ""
		else
			frac = state._nextGoalFill and state._nextGoalFill.Size.X.Scale or 0
			reward = state._objRewardHub or ""
		end
		setBar(fill, frac)
		fill.BackgroundColor3 = frac >= 0.95 and Color3.fromRGB(46, 205, 110) or COL.teal
		pct.Text = math.floor(frac * 100 + 0.5) .. "%"
		chipText.Text = reward ~= "" and ("REWARD " .. reward) or ""
		chip.Visible = reward ~= "" and not state._tutLine
	end
end

-- Top-right: TAKE A JOB / SHOP / settings ---------------------------
-- NAVIGATION (Bobby 2026-12-31: two different "JOBS" tabs confused
-- him): there is exactly ONE take-a-job entry in the whole UI -- this
-- clipboard pill. The left rail no longer has a JOBS button at all;
-- it is WORKERS (hire/manage crew) + CAREER (rank/contracts/stats)
-- + MAP/TALK/TRAIL. No label does two different things.
-- TAKE A JOB is ALWAYS visible (never gated on job state): the
-- objective tells a fresh spawn to open it, so it must be on screen.
local jobsBtn = button(root, "TAKE A JOB", UDim2.fromOffset(196, 62), UDim2.new(1, -420, 0, 64), Color3.fromRGB(14, 168, 96), 20) -- CREW3
jobsBtn.Name = "JobsBtn"
jobsBtn.Visible = true
jobsBtn.ZIndex = 10
local shopBtn = button(root, "SHOP", UDim2.fromOffset(128, 62), UDim2.new(1, -214, 0, 64), Color3.fromRGB(244, 140, 26), 22) -- CREW3 orange shop
shopBtn.Name = "ShopBtn"
shopBtn.ZIndex = 10
local settingsBtn = button(root, "SET", UDim2.fromOffset(62, 62), UDim2.new(1, -76, 0, 64), Color3.fromRGB(74, 84, 196), 15) -- UI16 indigo gear
settingsBtn.Name = "SettingsBtn"
settingsBtn.ZIndex = 10
-- generated icons over the drawn clipboard/awning/gear art (drawn
-- art remains the fallback until the queue items are generated)
state._museIcon(jobsBtn, "UI_JobsClipboardIcon", 4, 5, 52, 52)
do -- words clear of the bigger icon slot
	local pad = jobsBtn:FindFirstChildOfClass("UIPadding")
	if pad then pad.PaddingLeft = UDim.new(0, 60) end
end
state._museIcon(shopBtn, "UI_ShopAwningIcon", 6, 6, 50, 50)
do -- shop words move right of the icon slot (drawn awning was on top)
	local pad = shopBtn:FindFirstChildOfClass("UIPadding")
	if pad then pad.PaddingLeft = UDim.new(0, 56); pad.PaddingTop = UDim.new(0, 0) end
	shopBtn.TextXAlignment = Enum.TextXAlignment.Left
end
state._museIcon(settingsBtn, "UI_GearIcon", 11, 2, 40, 40)
settingsBtn.TextYAlignment = Enum.TextYAlignment.Bottom
-- Co-op (round 4): hidden unless server StateUpdate.coop.enabled.
-- Owner on site: INVITE CO-OP. Invited at hub: ACCEPT CO-OP.
state._coopBtn = button(root, "CO-OP CREW", UDim2.fromOffset(164, 44), UDim2.new(1, -596, 0, 132), Color3.fromRGB(44, 92, 104), 15)
state._coopBtn.Name = "CoopBtn"
state._coopBtn.Visible = false

-- ROUND 7 co-op UI (all hidden/inert unless server coop.enabled):
-- crew pill (always-on crew list HUD), picker panel (roster rows),
-- invite popup (accept/decline + countdown). Fields on state:
-- 200-local limit. Rows rebuild only on signature change so a
-- StateUpdate never destroys a button under the cursor.
do
	local ui = { rows = {}, sig = "", inviteSig = "", deadline = 0, open = false }
	state._coopUI = ui
	ui.pill = panelFrame(root, UDim2.fromOffset(320, 32), UDim2.new(0.5, -160, 0, 238))
	ui.pill.Name = "CoopCrewPill"
	ui.pill.ZIndex = 9
	ui.pill.Visible = false
	ui.pillText = label(ui.pill, "", UDim2.fromOffset(296, 32), UDim2.fromOffset(12, 0), 15, COL.gold, Enum.TextXAlignment.Center)
	ui.pillText.ZIndex = 10
	ui.panel = panelFrame(root, UDim2.fromOffset(342, 424), UDim2.new(1, -362, 0, 184))
	ui.panel.Active = true -- UI10: no click-through to the job card/tutorial behind
	ui.panel.Name = "CoopPanel"
	ui.panel.ZIndex = 20
	ui.panel.Visible = false
	ui.title = label(ui.panel, "CO-OP CREW", UDim2.fromOffset(240, 28), UDim2.fromOffset(14, 8), 19, COL.gold)
	ui.title.ZIndex = 21
	ui.close = button(ui.panel, "X", UDim2.fromOffset(44, 36), UDim2.fromOffset(284, 6), COL.panelLight, 15)
	ui.close.ZIndex = 21
	ui.crewText = label(ui.panel, "", UDim2.fromOffset(314, 44), UDim2.fromOffset(14, 38), 15, COL.text)
	ui.crewText.ZIndex = 21
	ui.crewText.TextYAlignment = Enum.TextYAlignment.Top
	ui.hint = label(ui.panel, "", UDim2.fromOffset(314, 36), UDim2.fromOffset(14, 82), 13, COL.muted)
	ui.hint.ZIndex = 21
	ui.hint.TextYAlignment = Enum.TextYAlignment.Top
	for i = 1, 6 do
		local row = button(ui.panel, "", UDim2.fromOffset(314, 38),
			UDim2.fromOffset(14, 116 + (i - 1) * 42), COL.panelLight, 15)
		row.Name = "CoopRosterRow" .. i
		row.ZIndex = 21
		row.Visible = false
		ui.rows[i] = row
	end
	ui.empty = label(ui.panel, "No one else in this server yet -- solo sites always work.",
		UDim2.fromOffset(314, 44), UDim2.fromOffset(14, 128), 14, COL.muted, Enum.TextXAlignment.Center)
	ui.empty.ZIndex = 21
	ui.empty.Visible = false
	ui.leave = button(ui.panel, "LEAVE CREW (partner keeps site)", UDim2.fromOffset(314, 42),
		UDim2.fromOffset(14, 372), Color3.fromRGB(120, 62, 52), 15)
	ui.leave.Name = "CoopLeaveBtn"
	ui.leave.ZIndex = 21
	ui.leave.Visible = false
	-- invite popup: accept/decline, never steals spray (buttons only)
	ui.popup = panelFrame(root, UDim2.fromOffset(420, 158), UDim2.new(0.5, -210, 0, 282))
	ui.popup.Active = true -- UI10: missing ACCEPT used to start spraying through the popup
	ui.popup.Name = "CoopInvitePopup"
	ui.popupScale = make("UIScale", { Scale = 1 }, ui.popup) -- UI11 portrait fit
	ui.popup.ZIndex = 24
	ui.popup.Visible = false
	ui.popupTitle = label(ui.popup, "CO-OP INVITE", UDim2.fromOffset(392, 28), UDim2.fromOffset(14, 8), 18, COL.gold, Enum.TextXAlignment.Center)
	ui.popupTitle.ZIndex = 25
	ui.popupText = label(ui.popup, "", UDim2.fromOffset(392, 56), UDim2.fromOffset(14, 38), 16, COL.text, Enum.TextXAlignment.Center)
	ui.popupText.ZIndex = 25
	ui.accept = button(ui.popup, "ACCEPT", UDim2.fromOffset(184, 48), UDim2.fromOffset(14, 100), Color3.fromRGB(38, 110, 72), 18)
	ui.accept.Name = "CoopAcceptBtn"
	ui.accept.ZIndex = 25
	ui.decline = button(ui.popup, "DECLINE", UDim2.fromOffset(184, 48), UDim2.fromOffset(222, 100), Color3.fromRGB(96, 78, 70), 18)
	ui.decline.Name = "CoopDeclineBtn"
	ui.decline.ZIndex = 25
	function ui.refresh()
		local coop = state.coop
		local on = type(coop) == "table" and coop.enabled == true
		if not on then
			ui.pill.Visible, ui.panel.Visible, ui.popup.Visible = false, false, false
			ui.open, ui.sig, ui.inviteSig = false, "", ""
			state._coopBtn.Visible = false
			return
		end
		local crew = type(coop.crew) == "table" and coop.crew or {}
		local members = type(coop.members) == "table" and coop.members or {}
		local inv = type(coop.invite) == "table" and coop.invite or nil
		-- crew pill: visible whenever a crew of 2+ shares the site
		if #members > 1 then
			local parts = {}
			for _, c in ipairs(crew) do
				table.insert(parts, tostring(c.name) .. (c.owner and " (owner)" or ""))
			end
			ui.pillText.Text = "CREW: " .. table.concat(parts, " + ")
			ui.pill.Visible = true
		else
			ui.pill.Visible = false
		end
		-- invite popup + countdown deadline (reset only on new invite)
		if inv then
			local isig = tostring(inv.from) .. "|" .. tostring(inv.job)
			if isig ~= ui.inviteSig then
				ui.inviteSig = isig
				ui.deadline = os.clock() + (tonumber(inv.expiresIn) or 60)
			end
			ui.popupText.Text = tostring(inv.from) .. " invites you to co-op "
				.. tostring(inv.job) .. "\nPay splits " .. tostring(inv.paySplit or "equal")
				.. " -- expires in " .. math.max(0, math.ceil(ui.deadline - os.clock())) .. "s"
			-- never stack over a main/WorkerE modal (closePanels refreshes us);
			-- UI11: nor over our own picker panel
			-- UI14: past the deadline the ticker hid it, then the
			-- next refresh re-showed it (same inviteSig, deadline
			-- never reset) -- flicker until the server cleared it.
			ui.popup.Visible = not state._mainPanelOpen and not state._workerEOpen
				and not ui.open and os.clock() < ui.deadline
		else
			ui.inviteSig, ui.popup.Visible = "", false
		end
		-- picker panel content (signature-guarded row rebuild)
		local roster = type(coop.roster) == "table" and coop.roster or {}
		local sigParts = { table.concat(members, ","), tostring(coop.canInvite) }
		for _, r in ipairs(roster) do
			table.insert(sigParts, tostring(r.name) .. ":" .. tostring(r.status) .. ":" .. tostring(r.note))
		end
		local sig = table.concat(sigParts, "|")
		if sig ~= ui.sig then
			ui.sig = sig
			if #members > 1 then
				local parts = {}
				for _, c in ipairs(crew) do
					table.insert(parts, tostring(c.name) .. (c.owner and " (owner)" or ""))
				end
				ui.crewText.Text = "Crew: " .. table.concat(parts, "\n")
			elseif coop.isOwner then
				ui.crewText.Text = "Solo on this site. Invite someone at the hub:"
			else
				ui.crewText.Text = "Take a job, then invite a partner onto your site."
			end
			ui.hint.Text = coop.crewFull and "Crew full -- pay splits " .. tostring(coop.paySplit or "equal") .. "."
				or ("Pay splits " .. tostring(coop.paySplit or "equal") .. ". Owner finishes; partner keeps own gear/tank.")
			local statusText = { hub = "INVITE", site = "on a job", pending = "invite pending" }
			for i, row in ipairs(ui.rows) do
				local r = roster[i]
				if r then
					local tail = statusText[r.status]
						or (r.status == "cooldown" and ("declined - " .. tostring(r.note or "?") .. "s")
						or (r.status == "level" and ("needs Lv " .. tostring(r.note or "?")) or tostring(r.status)))
					row.Text = tostring(r.name) .. "  Lv " .. tostring(r.level or "?") .. "  --  " .. tail
					row.BackgroundColor3 = r.status == "hub" and Color3.fromRGB(38, 110, 72) or COL.panelLight
					row.TextColor3 = r.status == "hub" and COL.text or COL.muted
					row.Visible = true
				else
					row.Visible = false
				end
			end
			ui.empty.Visible = coop.canInvite == true and #roster == 0
			ui.leave.Visible = #members > 1
		end
		ui.panel.Visible = ui.open and (coop.isOwner == true or #members > 1)
		-- UI11 invisible-modal trap: tapping CO-OP INVITE (invited, not
		-- owner, solo) set ui.open=true while the picker could not show,
		-- and every spray/nozzle/FINISH/leave gate reads ui.open -- the
		-- player was modal-blocked by a panel that did not exist on
		-- screen. Open only ever means a visible panel.
		if ui.open and not ui.panel.Visible then ui.open = false end
		if ui.open or ui.popup.Visible then ui.pill.Visible = false end
		-- main button: invite > owner/partner crew toggle > hidden solo
		if inv then
			state._coopBtn.Text = "CO-OP INVITE"
			state._coopBtn.Visible = true
		elseif coop.isOwner or #members > 1 then
			state._coopBtn.Text = "CO-OP CREW"
			state._coopBtn.Visible = true
		else
			state._coopBtn.Visible = false
			ui.open, ui.panel.Visible = false, false
		end
	end
	-- countdown ticker: popup text only, cheap, no state churn
	task.spawn(function()
		while true do
			task.wait(0.5)
			if ui.popup.Visible and ui.deadline > 0 then
				local left = math.ceil(ui.deadline - os.clock())
				if left <= 0 then ui.popup.Visible = false
				elseif state.coop and type(state.coop.invite) == "table" then
					local inv = state.coop.invite
					ui.popupText.Text = tostring(inv.from) .. " invites you to co-op "
						.. tostring(inv.job) .. "\nPay splits " .. tostring(inv.paySplit or "equal")
						.. " -- expires in " .. left .. "s"
				end
			end
		end
	end)
end
state._prestigeBtn = button(root, "PRESTIGE", UDim2.fromOffset(164, 44), UDim2.new(1, -596, 0, 184), Color3.fromRGB(150, 110, 40), 15)
state._prestigeBtn.Name = "PrestigeBtn"
state._prestigeBtn.Visible = false

-- Server-missing banner (hidden once remotes resolve) ---------------
local banner = panelFrame(root, UDim2.fromOffset(520, 54), UDim2.new(0.5, -260, 0, 160))
banner.BackgroundColor3 = Color3.fromRGB(90, 30, 30)
local bannerText = label(banner, "Connecting to server...",
	UDim2.fromOffset(496, 54), UDim2.fromOffset(12, 0), 17, COL.text, Enum.TextXAlignment.Center)
banner.Visible = false

-- Bottom-left: tank --------------------------------------------------
local tankPanel = panelFrame(root, UDim2.fromOffset(252, 84), UDim2.new(0, 14, 1, -98)) -- UI16 bottom bar, hotbar height/baseline
tankPanel.Name = "TankPanel"
state._creamify(tankPanel)
local tankTitle = label(tankPanel, "WATER TANK", UDim2.fromOffset(110, 24), UDim2.fromOffset(12, 6), 16, state._tealInk)
tankTitle.Font = Enum.Font.FredokaOne -- UI16
local tankText = label(tankPanel, "0 / 0", UDim2.fromOffset(128, 24), UDim2.fromOffset(112, 6), 17, state._ink, Enum.TextXAlignment.Right)
tankText.Font = Enum.Font.FredokaOne -- CREW3
tankTitle.TextSize = 18
local tankBack, tankFill = bar(tankPanel, UDim2.fromOffset(228, 22), UDim2.fromOffset(12, 34), COL.water)
local tankHint = label(tankPanel, "", UDim2.fromOffset(228, 20), UDim2.fromOffset(12, 60), 13, Color3.fromRGB(200, 40, 40), Enum.TextXAlignment.Center)
-- CrewA UI: PSI-gauge ticks on the tank bar (PW-only look): quarter
-- ticks + a red low-water zone segment at the empty end, so "plan a
-- refill" reads off the bar itself, not just the hint text.
do
	local redZone = Instance.new("Frame")
	redZone.Name = "TankRedZone"; redZone.Size = UDim2.new(0.2, 0, 1, 0)
	redZone.BackgroundColor3 = COL.red; redZone.BackgroundTransparency = 0.55
	redZone.BorderSizePixel = 0; redZone.ZIndex = 3; redZone.Parent = tankBack
	for i = 1, 3 do
		local tick = Instance.new("Frame")
		tick.Name = "TankGaugeTick" .. i
		tick.Size = UDim2.fromOffset(2, 22); tick.Position = UDim2.new(i / 4, -1, 0, 0)
		tick.BackgroundColor3 = Color3.fromRGB(20, 30, 44)
		tick.BackgroundTransparency = 0.35; tick.BorderSizePixel = 0
		tick.ZIndex = 4; tick.Parent = tankBack
	end
end

-- Tutorial hint card (above tank) ------------------------------------
-- CREW-PW-UI9: landscape x=84 (right of the rail, under the
-- minimap) at 400 wide -- at x=242 it sat in the centre-bottom
-- stack and overlapped every toast + the talk chip at 1280 design
-- width. Portrait keeps x=222/360; the toast stacks above it
-- (state._stackLayout, left column). Bottom-anchored either way.
-- Height is sized to the step text in refreshTutorial -- the old
-- fixed 308x108 / 284x58 text box clipped step 1 (~280 chars,
-- ~7 lines) to ~3 visible lines in Bobby's shot.
local tutPanel = panelFrame(root, UDim2.fromOffset(400, 150), UDim2.new(0, 84, 1, -100))
tutPanel.AnchorPoint = Vector2.new(0, 1)
tutPanel.BackgroundColor3 = Color3.fromRGB(30, 96, 200) -- chunky tutorial step card (ref bar)
local tutTitle = label(tutPanel, "TUTORIAL", UDim2.fromOffset(264, 22), UDim2.fromOffset(12, 4), 15, COL.gold)
local tutText = label(tutPanel, "", UDim2.fromOffset(336, 72), UDim2.fromOffset(12, 26), 14, COL.text)
tutText.TextYAlignment = Enum.TextYAlignment.Top
local tutNext = button(tutPanel, "Next", UDim2.fromOffset(84, 32), UDim2.fromOffset(264, 110), COL.panelLight, 14)
local tutClose = button(tutPanel, "X", UDim2.fromOffset(44, 36), UDim2.fromOffset(308, 2), COL.panelLight, 14)
-- UI16: tutorial card is retired as a spawn element. Its STEP line
-- lives in the objective card subline; Next/X live on that card.
tutPanel.Visible = false
tutNext.Parent = objective.Parent
tutNext.Name = "TutorialNext"
tutNext.Size = UDim2.fromOffset(64, 24)
tutNext.Position = UDim2.fromOffset(312, 86)
tutNext.ZIndex = 8
tutNext.Visible = false
tutClose.Parent = objective.Parent
tutClose.Name = "TutorialClose"
tutClose.Size = UDim2.fromOffset(30, 24)
tutClose.Position = UDim2.fromOffset(380, 86)
tutClose.ZIndex = 8
tutClose.Visible = false

-- Right: active job card + zone checklist + bonus banner -------------
-- Anchored right-middle so it grows/shrinks around its centre and
-- never reaches the SPRAY button (bottom-right) or JOBS/SHOP (top).
-- Whole-property % stays prominent; zones collapse to one line via
-- the +/- button so the card never blocks aim for long.
local JOB_CARD_W = 300
-- Right inset 20 design units; top-anchored under the WorkerE
-- objective card (exact top set in refreshHUD: it depends on
-- portrait + whether that card is compact). Centre-anchoring let
-- a tall card grow up over the objective/TAKE A JOB row.
local jobCard = panelFrame(root, UDim2.fromOffset(JOB_CARD_W, 196), UDim2.new(1, -20, 0, 284))
jobCard.Name = "JobCard"
jobCard.AnchorPoint = Vector2.new(1, 0)
local jobName = label(jobCard, "No active job", UDim2.fromOffset(228, 22), UDim2.fromOffset(12, 2), 16, COL.text)
-- Tier + time + finish threshold, one line under the name. The name
-- shrank 30->22 and the % moved 34->36 to pay for it, so every
-- measured card height below (detail at 106, cursor 148) is unchanged.
local jobTier = label(jobCard, "", UDim2.fromOffset(228, 16), UDim2.fromOffset(12, 22), 12, COL.muted)
jobTier.Name = "JobTier"
local zonesToggle = button(jobCard, "-", UDim2.fromOffset(36, 28), UDim2.fromOffset(JOB_CARD_W - 48, 6), COL.panelLight, 18)
zonesToggle.Name = "ZonesToggle"
zonesToggle.Visible = false
do -- CREW-PW-UI10: "-" button art hides its text, so collapsed
	-- still showed a minus. Vertical bar completes the plus.
	local plusBar = make("Frame", { Name = "ZonesPlusBar",
		Size = UDim2.fromOffset(6, 18), Position = UDim2.fromOffset(15, 5),
		BackgroundColor3 = Color3.fromRGB(255, 220, 210),
		BorderSizePixel = 0, ZIndex = 6, Visible = false }, zonesToggle)
	corner(plusBar, 3)
	state._zonesPlus = plusBar
end
local jobPct = label(jobCard, "--%", UDim2.fromOffset(276, 50), UDim2.fromOffset(12, 36), 44, COL.cyan, Enum.TextXAlignment.Center)
local jobBarBack, jobFill = bar(jobCard, UDim2.fromOffset(276, 14), UDim2.fromOffset(12, 90), COL.green)
-- CREW-PW-UI8 unique detail: dirt grit in the job bar. Speckles of
-- mud/rust/algae sit in the uncleaned stretch ahead of the foam
-- clean-line; each one disappears as your clean % passes it, so the
-- bar reads dirty-then-washed like the property itself.
do
	state._dirtSpecks = {}
	local grit = { Color3.fromRGB(122, 84, 48), Color3.fromRGB(150, 74, 40),
		Color3.fromRGB(84, 120, 62), Color3.fromRGB(96, 78, 58),
		Color3.fromRGB(70, 60, 52) }
	for i = 1, 16 do
		local frac = (i - 0.5) / 16 + ((i * 37) % 5 - 2) * 0.006
		local sz = 3 + (i * 29) % 4
		local sp = make("Frame", { Name = "DirtSpeck" .. i,
			Size = UDim2.fromOffset(sz, sz - 1),
			Position = UDim2.fromOffset(frac * 276 - sz / 2, 2 + (i * 41) % 8),
			BackgroundColor3 = grit[(i - 1) % #grit + 1],
			BackgroundTransparency = 0.15, BorderSizePixel = 0, ZIndex = 3,
		}, jobBarBack)
		corner(sp, 99)
		state._dirtSpecks[i] = { frame = sp, frac = frac }
	end
end
-- CREW-B unique detail: foam clean-line. A little row of foam
-- bubbles rides the exact edge between clean (green) and dirty on
-- the job bar -- the squeegee line you make with the wand, in the
-- HUD. No shared gloss/template; position is the job % itself.
do
	local edge = make("Frame", { Name = "FoamCleanLine",
		Size = UDim2.fromOffset(12, 20), Position = UDim2.fromOffset(7, 87),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 5,
		Visible = false }, jobCard)
	for i, spec in ipairs({ { 0, 6, 9 }, { 5, 1, 7 }, { 3, 12, 6 } }) do
		local bub = make("Frame", { Name = "FoamBubble" .. i,
			Size = UDim2.fromOffset(spec[3], spec[3]),
			Position = UDim2.fromOffset(spec[1], spec[2]),
			BackgroundColor3 = COL.foam, BackgroundTransparency = 0.12,
			BorderSizePixel = 0, ZIndex = 6 }, edge)
		corner(bub, 99)
		stroke(bub, COL.cyan, 1)
	end
	state._foamEdge = edge
end
-- CREW2 unique detail: gold finish-line tick on the job % bar. The
-- foam bubbles ride your clean %; this little chequered-flag post
-- stands at the finish % so "how far to FINISH" is a distance you
-- can SEE closing, not two numbers to subtract. Position set in
-- refreshHUD from the job's own finishPct (70 BIG / 80 QUICK).
do
	local tick = make("Frame", { Name = "FinishLineTick",
		Size = UDim2.fromOffset(4, 22), Position = UDim2.fromOffset(12, 86),
		BackgroundColor3 = COL.gold, BorderSizePixel = 0, ZIndex = 6,
		Visible = false }, jobCard)
	corner(tick, 2)
	local flag = make("Frame", { Name = "FinishLineFlag",
		Size = UDim2.fromOffset(11, 8), Position = UDim2.fromOffset(3, 0),
		BackgroundColor3 = Color3.fromRGB(20, 24, 36), BorderSizePixel = 0,
		ZIndex = 7 }, tick)
	corner(flag, 2)
	for i = 0, 2 do
		local sq = make("Frame", { Name = "FinishFlagSq" .. i,
			Size = UDim2.fromOffset(3, 3),
			Position = UDim2.fromOffset(1 + i * 3, i % 2 == 0 and 1 or 4),
			BackgroundColor3 = COL.foam, BorderSizePixel = 0, ZIndex = 8 }, flag)
		corner(sq, 1)
	end
	state._finishTick = tick
end
-- Detail height is sized to its text in refreshHUD (contract/rank
-- lines made it 4-5 lines in the old fixed 40px box = clipped).
local jobDetail = label(jobCard, "Tap TAKE A JOB (top right) and pick one -- we send you to your own site.", UDim2.fromOffset(276, 36), UDim2.fromOffset(12, 106), 13, COL.muted, Enum.TextXAlignment.Center)
jobDetail.TextYAlignment = Enum.TextYAlignment.Top

-- Zone rows (pool of 6; contract sends 4-5). Row = name+left, mini
-- bar, %/check. A check replaces the % at >=95% ("done enough").
local zoneHeader = label(jobCard, "ZONES", UDim2.fromOffset(276, 20), UDim2.fromOffset(12, 148), 13, COL.cyan)
zoneHeader.Visible = false
local zoneRows = {}
for i = 1, 6 do
	local row = make("Frame", {
		Name = "ZoneRow" .. i,
		BackgroundColor3 = COL.green,
		BackgroundTransparency = 1, -- flashes briefly on zone-complete
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(276, 24),
		Position = UDim2.fromOffset(12, 168 + (i - 1) * 24),
	}, jobCard)
	corner(row, 6)
	local zName = label(row, "", UDim2.fromOffset(148, 24), UDim2.fromOffset(2, 0), 13, COL.text)
	local _, zFill = bar(row, UDim2.fromOffset(56, 9), UDim2.fromOffset(154, 8), COL.green)
	local zPct = label(row, "", UDim2.fromOffset(68, 24), UDim2.fromOffset(208, 0), 11, COL.muted, Enum.TextXAlignment.Right) -- UI10: "[ ] 79.6%" needs the width
	row.Visible = false
	zoneRows[i] = { frame = row, name = zName, fill = zFill, pct = zPct, zoneName = nil, flashUntil = 0 }
end

-- Bonus request banner (gold while active, green check briefly when
-- done, then hides). Lives inside the card so collapse keeps it.
local bonusBanner = panelFrame(jobCard, UDim2.fromOffset(276, 44), UDim2.fromOffset(12, 168))
bonusBanner.Name = "BonusBanner"
bonusBanner.BackgroundColor3 = Color3.fromRGB(84, 62, 14)
bonusBanner.Visible = false
local bonusText = label(bonusBanner, "", UDim2.fromOffset(252, 44), UDim2.fromOffset(12, 0), 13, COL.gold, Enum.TextXAlignment.Center)

local finishBtn = button(jobCard, "FINISH JOB", UDim2.fromOffset(276, 42), UDim2.fromOffset(12, 146), COL.grey, 17)
-- v7: prominent way home from a private site. Progress is saved
-- server-side; leaving is never punished. Hidden at the hub.
-- CREW2 unique detail: foam bloom on FINISH. Soap bubbles
-- sit on the button's top edge and only appear once the job is
-- clean enough to finish -- the button itself foams up when it's
-- ready, readable without reading the % (shape, not colour only).
do
	local bloom = make("Frame", { Name = "FinishFoamBloom",
		Size = UDim2.fromOffset(64, 18), Position = UDim2.fromOffset(212, -9),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 6,
		Visible = false }, jobCard) -- not finishBtn: it clips descendants
	for i, spec in ipairs({ { 0, 6, 13 }, { 16, 0, 17 }, { 38, 5, 12 }, { 52, 8, 9 } }) do
		local bub = make("Frame", { Name = "FinishFoamBubble" .. i,
			Size = UDim2.fromOffset(spec[3], spec[3]),
			Position = UDim2.fromOffset(spec[1], spec[2]),
			BackgroundColor3 = COL.foam, BackgroundTransparency = 0.15,
			BorderSizePixel = 0, ZIndex = 7 }, bloom)
		corner(bub, 99)
		stroke(bub, COL.cyan, 1)
	end
	state._finishFoam = bloom
end
local leaveBtn = button(jobCard, "Return to hub (progress saved)",
	UDim2.fromOffset(276, 38), UDim2.fromOffset(12, 194),
	Color3.fromRGB(28, 78, 120), 15)
leaveBtn.Name = "LeaveBtn"
leaveBtn.Visible = false

-- Bottom-center hotbar: Pressure Wand slot (replaces the clipped
-- default backpack slot) + nozzle slots + foam. 688 wide centred:
-- portrait design width is 700, so margins are 6/side there and
-- grow with screen width. Labels wrap, TextScaled off, full words.
-- CREW-D visible pass (Bobby Jan 1: "UI hasn't changed", dark empty
-- bottom-bar slots): every slot is now a filled, readable tile --
-- big per-slot icon art, name, and a state line. Locked nozzles
-- show their icon as a pale silhouette on a slate tint of their
-- own hue + padlock badge + gold coin price (never a black box);
-- FOAM is always present (locked silhouette + price until owned,
-- it used to hide and leave an empty gap); the selected nozzle /
-- equipped wand wears a thick gold ring + check disc; a tank
-- strip runs along the bar's bottom edge mirroring the tank panel.
-- Slots strip button()'s baked gradient (it multiplied the locked
-- near-black bg even darker) and its tiny corner art; each slot's
-- icon/layout/colours are its own, no shared gloss template.
local nozzleBar = panelFrame(root, UDim2.fromOffset(688, 84), UDim2.new(0.5, -344, 1, -98))
nozzleBar.Name = "Hotbar"
state._creamify(nozzleBar)
state._wandBtn = button(nozzleBar, "Pressure\nWand", UDim2.fromOffset(124, 64),
	UDim2.fromOffset(10, 5), Color3.fromRGB(25, 168, 88), 15)
state._wandBtn.Name = "WandSlot"
connect(state._wandBtn, "MouseButton1Click", function()
	if state._toggleWand then state._toggleWand() end
end)
local nozzleButtons = {}
for i, def in ipairs(NOZZLES) do
	local b = button(nozzleBar, def.key .. "  " .. def.name .. "\n" .. def.blurb,
		UDim2.fromOffset(112, 64), UDim2.fromOffset(142 + (i - 1) * 120, 5),
		COL.panelLight, 13)
	b.Name = "NozzleSlot_" .. def.id
	nozzleButtons[def.id] = b
end
local foamBtn = button(nozzleBar, "FOAM\nOFF", UDim2.fromOffset(56, 64), UDim2.fromOffset(622, 5), COL.panelLight, 12)
foamBtn.Name = "FoamSlot"
-- Slot dressing. Records live on state (200-local cap); refreshHUD
-- repaints bg/stroke/icon colours/labels from these records.
do
	local INK = Color3.fromRGB(18, 30, 52)
	local slots = {}
	state._hotbarSlots = slots
	local function clean(b)
		-- exact flat colour from here on; button text stays set by
		-- refresh for audits but invisible -- child labels show
		for _, c in ipairs(b:GetChildren()) do
			if c:IsA("UIGradient") or c:IsA("UIPadding")
				or string.sub(c.Name, 1, 13) == "BtnHighlight_" then
				c:Destroy()
			end
		end
		b.TextTransparency = 1
		b.TextStrokeTransparency = 1
		return b:FindFirstChildWhichIsA("UIStroke")
	end
	local function fr(parent, x, y, w, h, color, rot, rad, transp)
		local f = make("Frame", { Name = "SlotArt",
			Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
			BackgroundColor3 = color, BackgroundTransparency = transp or 0,
			BorderSizePixel = 0, Rotation = rot or 0, ZIndex = 5 }, parent)
		make("UICorner", { CornerRadius = UDim.new(rad or 0.5, 0) }, f)
		return f
	end
	local function ring(parent, x, y, d, color, thick)
		local f = fr(parent, x, y, d, d, color, 0, 0.5, 1)
		make("UIStroke", { Color = color, Thickness = thick or 3, Transparency = 0 }, f)
		f.ZIndex = 5
		return f
	end
	-- register an icon piece with its owned / locked-silhouette colour
	local function art(slot, f, owned, locked)
		f.BackgroundColor3 = owned
		table.insert(slot.art, { f = f, owned = owned, locked = locked or owned })
		return f
	end
	local function artRing(slot, f, owned, locked)
		local st = f:FindFirstChildWhichIsA("UIStroke")
		table.insert(slot.art, { f = f, stroke = st, owned = owned, locked = locked or owned })
		return f
	end
	local function txt(parent, text, x, y, w, h, size, color, font, align)
		local l = label(parent, text, UDim2.fromOffset(w, h),
			UDim2.fromOffset(x, y), size, color, align or Enum.TextXAlignment.Center)
		l.Font = font or Enum.Font.FredokaOne
		l.ZIndex = 6
		l.TextStrokeColor3 = INK
		l.TextStrokeTransparency = 0.85 -- cream slots: ink halo off
		return l
	end
	local function keyBadge(parent, key)
		local bd = fr(parent, 5, 5, 22, 22, INK, 0, 0.32, 0.05)
		bd.ZIndex = 6
		make("UIStroke", { Color = COL.gold, Thickness = 2, Transparency = 0.1 }, bd)
		txt(parent, key, 5, 5, 22, 22, 14, COL.gold, Enum.Font.GothamBlack).ZIndex = 7
	end
	-- padlock disc (locked) / gold check disc (selected), top-right
	local function lockBadge(parent, x)
		local g = make("Frame", { Name = "LockBadge", BackgroundTransparency = 1,
			BorderSizePixel = 0, Size = UDim2.fromOffset(22, 22),
			Position = UDim2.fromOffset(x, 4), ZIndex = 7, Visible = false }, parent)
		local disc = fr(g, 0, 0, 22, 22, INK, 0, 0.5, 0.08)
		disc.ZIndex = 7
		make("UIStroke", { Color = COL.gold, Thickness = 2, Transparency = 0.1 }, disc)
		local sh = ring(g, 6, 3, 10, Color3.fromRGB(220, 228, 240), 2.5)
		sh.ZIndex = 8
		local body = fr(g, 5, 9, 12, 10, COL.gold, 0, 0.28)
		body.ZIndex = 8
		local hole = fr(g, 9.5, 12, 3, 5, INK, 0, 0.5)
		hole.ZIndex = 9
		return g
	end
	local function checkBadge(parent, x)
		local g = make("Frame", { Name = "CheckBadge", BackgroundTransparency = 1,
			BorderSizePixel = 0, Size = UDim2.fromOffset(22, 22),
			Position = UDim2.fromOffset(x, 4), ZIndex = 7, Visible = false }, parent)
		local disc = fr(g, 0, 0, 22, 22, COL.gold, 0, 0.5)
		disc.ZIndex = 7
		make("UIStroke", { Color = INK, Thickness = 2, Transparency = 0.15 }, disc)
		local a = fr(g, 4, 11, 7, 3.5, INK, 42, 0.5)
		a.ZIndex = 8
		local b2 = fr(g, 9, 7, 11, 3.5, INK, -46, 0.5)
		b2.ZIndex = 8
		return g
	end
	local function newSlot(b, nameText, nameX, nameW)
		local slot = { btn = b, art = {}, stroke = clean(b), basePos = b.Position }
		-- CREW3 inner deck + bottom lip in the slot's own button:
		-- filled tile depth, never a dark empty box. Z4 = under
		-- icon art (5) and labels (6), over the slot colour.
		local deck = fr(b, 4, 4, b.Size.X.Offset - 8, 52, COL.foam, 0, 0.22, 0.45)
		deck.Name = "SlotDeck"; deck.ZIndex = 4
		local lip = fr(b, 8, 57, b.Size.X.Offset - 16, 5, Color3.fromRGB(0, 150, 160), 0, 0.5, 0.35)
		lip.Name = "SlotLip"; lip.ZIndex = 4
		slot.name = txt(b, nameText, nameX, 33, nameW, 18, 17, state._ink)
		slot.sub = txt(b, "", nameX, 50, nameW, 13, 13, state._tealInk, Enum.Font.GothamBold)
		return slot
	end

	-- Wand: diagonal lance + spray dots, words right of the icon
	do
		local b = state._wandBtn
		local slot = newSlot(b, "", 0, 124)
		slot.name.Visible = false
		slot.sub.Position = UDim2.fromOffset(50, 47)
		slot.sub.Size = UDim2.fromOffset(70, 13)
		txt(b, "Pressure", 50, 5, 70, 17, 15, state._ink, Enum.Font.FredokaOne, Enum.TextXAlignment.Left)
		txt(b, "Wand", 50, 21, 70, 17, 15, state._ink, Enum.Font.FredokaOne, Enum.TextXAlignment.Left)
		local SIL = Color3.fromRGB(165, 190, 210)
		art(slot, fr(b, 6, 26, 40, 7, COL.foam, -48, 0.5), Color3.fromRGB(90, 140, 180), SIL)
		art(slot, fr(b, 4, 38, 18, 9, COL.foam, -48, 0.45), Color3.fromRGB(30, 60, 90), Color3.fromRGB(80, 105, 130))
		art(slot, fr(b, 34, 7, 11, 11, COL.foam, 45, 0.3), COL.gold, Color3.fromRGB(190, 175, 140))
		for i, p in ipairs({ { 44, 3 }, { 46, 11 }, { 44, 19 } }) do
			art(slot, fr(b, p[1], p[2], 4, 4, COL.foam), COL.cyan, SIL)
		end
		slot.check = checkBadge(b, 98)
		slots.wand = slot
	end

	-- Nozzles: one icon language each (fan wedge / jet beam /
	-- turbo swirl / surface deck), key badge left, lock/check right
	-- cream slots, own hue as rim/tint (reference filled tool slots)
	local HUES = {
		fan = { bg = Color3.fromRGB(232, 246, 255), sel = Color3.fromRGB(255, 255, 255),
			lockBg = Color3.fromRGB(238, 240, 238), rim = Color3.fromRGB(22, 146, 224) },
		jet = { bg = Color3.fromRGB(238, 240, 255), sel = Color3.fromRGB(255, 255, 255),
			lockBg = Color3.fromRGB(238, 240, 238), rim = Color3.fromRGB(66, 96, 240) },
		turbo = { bg = Color3.fromRGB(255, 243, 226), sel = Color3.fromRGB(255, 255, 255),
			lockBg = Color3.fromRGB(240, 238, 234), rim = Color3.fromRGB(238, 116, 22) },
		surface = { bg = Color3.fromRGB(230, 250, 246), sel = Color3.fromRGB(255, 255, 255),
			lockBg = Color3.fromRGB(238, 240, 238), rim = Color3.fromRGB(14, 172, 156) },
	}
	for _, def in ipairs(NOZZLES) do
		local b = nozzleButtons[def.id]
		local hue = HUES[def.id]
		local slot = newSlot(b, def.name, 4, 104)
		slot.sub.Text = def.blurb -- pre-refresh default; refresh repaints
		slot.bg, slot.sel, slot.lockBg, slot.rim = hue.bg, hue.sel, hue.lockBg, hue.rim
		keyBadge(b, def.key)
		local SIL = Color3.fromRGB(168, 192, 214)
		if def.id == "fan" then
			art(slot, fr(b, 31, 12, 9, 9, COL.foam), COL.gold, Color3.fromRGB(190, 175, 140))
			for i = -2, 2 do
				art(slot, fr(b, 40, 14 + i * 2, 38, 4, COL.foam, i * 15, 0.5),
					i == 0 and Color3.fromRGB(22, 146, 224) or COL.cyan, SIL)
			end
			for _, p in ipairs({ { 80, 2 }, { 84, 9 }, { 85, 16 }, { 84, 23 } }) do
				art(slot, fr(b, p[1], p[2], 5, 5, COL.foam), COL.water, SIL)
			end
		elseif def.id == "jet" then
			art(slot, fr(b, 28, 13, 34, 7, COL.foam, 0, 0.5), Color3.fromRGB(66, 96, 240), SIL)
			art(slot, fr(b, 60, 10, 13, 13, COL.foam, 45, 0.3), Color3.fromRGB(120, 160, 255), SIL)
			art(slot, fr(b, 76, 14, 16, 4, COL.foam, 38, 0.5), COL.gold, Color3.fromRGB(190, 175, 140))
			art(slot, fr(b, 76, 14, 16, 4, COL.foam, -38, 0.5), COL.gold, Color3.fromRGB(190, 175, 140))
			art(slot, fr(b, 81, 13, 6, 6, COL.foam), Color3.fromRGB(66, 96, 240), SIL)
		elseif def.id == "turbo" then
			artRing(slot, ring(b, 42, 2, 28, COL.foam, 4), Color3.fromRGB(255, 196, 90), SIL)
			for i = 0, 2 do
				art(slot, fr(b, 46, 13, 20, 6, COL.foam, i * 60, 0.5), Color3.fromRGB(238, 116, 22), SIL)
			end
			art(slot, fr(b, 52, 12, 8, 8, COL.foam), Color3.fromRGB(255, 150, 40), Color3.fromRGB(190, 165, 140))
		else -- surface
			art(slot, fr(b, 34, 4, 26, 5, COL.foam, -24, 0.5), Color3.fromRGB(30, 60, 90), Color3.fromRGB(80, 105, 130))
			art(slot, fr(b, 28, 12, 56, 9, COL.foam, 0, 0.45), Color3.fromRGB(14, 150, 140), SIL)
			for i = 0, 5 do
				art(slot, fr(b, 33 + i * 9, 21, 4, 6, COL.foam, 0, 0.5), COL.teal, SIL)
			end
			art(slot, fr(b, 26, 15, 9, 9, COL.foam), INK, Color3.fromRGB(70, 92, 112))
			art(slot, fr(b, 77, 15, 9, 9, COL.foam), INK, Color3.fromRGB(70, 92, 112))
		end
		slot.lock = lockBadge(b, 86)
		slot.check = checkBadge(b, 86)
		slots[def.id] = slot
	end

	-- Foam: bubble cluster; always visible so the bar never has a
	-- hole -- locked shows silhouette + price until the cannon is owned
	do
		local slot = newSlot(foamBtn, "FOAM", 2, 52)
		slot.sub.Text = "OFF"
		local SIL = Color3.fromRGB(168, 192, 214)
		artRing(slot, ring(foamBtn, 5, 3, 19, COL.foam, 3), Color3.fromRGB(22, 146, 224), SIL)
		artRing(slot, ring(foamBtn, 27, 9, 14, COL.foam, 3), Color3.fromRGB(56, 178, 214), SIL)
		artRing(slot, ring(foamBtn, 14, 16, 11, COL.foam, 2.5), COL.foam, SIL)
		art(slot, fr(foamBtn, 11, 8, 5, 5, COL.foam), COL.foam, SIL)
		art(slot, fr(foamBtn, 40, 4, 5, 5, COL.foam), COL.water, SIL)
		slot.lock = lockBadge(foamBtn, 32)
		slot.check = checkBadge(foamBtn, 32)
		slots.foam = slot
	end

	-- Tank strip along the bar's bottom edge: the tank, integrated
	-- into the hotbar (mirrors the tank panel; refreshHUD fills it)
	local stripBack = make("Frame", { Name = "HotbarTankStrip",
		Position = UDim2.fromOffset(10, 72), Size = UDim2.fromOffset(668, 7),
		BackgroundColor3 = INK, BackgroundTransparency = 0.25,
		BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 3 }, nozzleBar)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, stripBack)
	local stripFill = make("Frame", { Name = "HotbarTankFill",
		Size = UDim2.fromScale(0, 1), BackgroundColor3 = COL.water,
		BorderSizePixel = 0, ZIndex = 4 }, stripBack)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, stripFill)
	for i = 1, 3 do
		local tick = make("Frame", { Name = "HotbarTankTick" .. i,
			Position = UDim2.new(i / 4, -1, 0, 0), Size = UDim2.fromOffset(2, 7),
			BackgroundColor3 = INK, BackgroundTransparency = 0.45,
			BorderSizePixel = 0, ZIndex = 5 }, stripBack)
		tick.ZIndex = 5
	end
	slots.tankFill = stripFill
end

-- Touch SPRAY button (bottom-right, big thumb target) ----------------
local sprayBtn = button(root, "SPRAY\n(hold)", UDim2.fromOffset(132, 132), UDim2.new(1, -156, 1, -170),
	Color3.fromRGB(15, 120, 190), 22)
for _, c in ipairs(sprayBtn:GetChildren()) do
	if c:IsA("UICorner") then c.CornerRadius = UDim.new(0.5, 0) end
end
sprayBtn.Visible = false

-- Crosshair: SMALL clean reticle only (Jan 2, Bobby: the big
-- segmented sunburst read confusing/gamey -- the 12 tank ticks
-- around it and the 24-dash hose ring around the player are both
-- gone; tank lives in its panel, hose reach in the near-limit tag
-- below). Thin semi-transparent ring + centre dot at the aim
-- point. Tracks the mouse on PC (that is where the ray goes),
-- sits center-screen while the touch SPRAY button is held.
local crosshair = make("Frame", {
	Name = "Crosshair",
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(20, 20),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	BorderSizePixel = 0,
}, root)
local ring = make("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	BorderSizePixel = 0,
}, crosshair)
corner(ring, 999)
local ringStroke = stroke(ring, COL.foam, 1.5)
ringStroke.Transparency = 0.3
local dot = make("Frame", {
	BackgroundColor3 = COL.foam,
	BackgroundTransparency = 0.15,
	Size = UDim2.fromOffset(3, 3),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	BorderSizePixel = 0,
}, crosshair)
corner(dot, 999)
-- Hose-reach tag (Jan 2 redesign): NO always-on readout -- Bobby
-- asked what the "14m / 28m hose" label was. It now appears ONLY
-- near/past the limit (aim > 80% of hose range, see per-frame),
-- small under the reticle: "24m / 28m hose" in pale text, flipping
-- amber "OUT OF HOSE 34m > 28m" past reach+4 (server reject), when
-- spray sputters. In range at a glance = no label + pale reticle;
-- out = amber reticle + label. Text+shape, not colour-only.
do
	local tag = make("Frame", { Name = "HoseReachTag",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromOffset(140, 18), AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 1, 6), Visible = false }, crosshair)
	local drop = make("Frame", { Name = "HoseDrop",
		BackgroundColor3 = COL.cyan, BorderSizePixel = 0,
		Size = UDim2.fromOffset(7, 9), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(8, 9), Rotation = 45 }, tag)
	corner(drop, 4)
	state._hoseTag = tag
	state._hoseDrop = drop
	state._hoseText = label(tag, "", UDim2.fromOffset(124, 18),
		UDim2.fromOffset(16, 0), 11, COL.text, Enum.TextXAlignment.Left)
	state._hoseText.TextStrokeTransparency = 0.35
	state._hoseText.TextStrokeColor3 = COL.dark
end

-- Toasts + popups ------------------------------------------------------
-- UI12: toasts live in their own counter-scaled layer ABOVE the
-- WorkerE root (Z40, Sibling behaviour: the main root is Z1, so a
-- toast inside it could never surface over the WORKERS panel --
-- the FIRE two-tap confirm drained unseen behind it and the
-- second tap confirmed blind). Same design space as root:
-- updateScale mirrors Size=1/s + UIScale=s onto this wrapper.
state._toastWrap = make("Frame", { -- on state: 200-local cap
	Name = "ToastLayer", BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ZIndex = 60,
}, gui)
state._toastScale = make("UIScale", { Scale = 1 }, state._toastWrap)
local toastHolder = make("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(392, 76),
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -104),
	BorderSizePixel = 0,
}, state._toastWrap)
make("UIListLayout", {
	Padding = UDim.new(0, 6),
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Bottom,
	SortOrder = Enum.SortOrder.LayoutOrder,
}, toastHolder)

-- CREW-PW-UI9 centre-bottom stack layout (known ui8 leftovers:
-- tutorial x toast/talk-chip, portrait toast x tank corner).
-- One owner for toast/tutorial/chip/env/location vertical order:
-- landscape tutorial lives in the left column, toast centre+24
-- (clear of tutorial right edge 484 and the job card), chip rides
-- above the live toast height; portrait toast stacks above the
-- tutorial (or above the tank when no tutorial), chip above that,
-- env pill + location/connecting banners above the chip. Chip is
-- in the WorkerE closure: it reads state._chipTopOffset per tick.
state._toastH = 0
function state._stackLayout()
	local tutH = 0 -- UI16 tutorial card retired (STEP in objective)
	if state._portrait then
		state._tutCoverMap = false
		state._chipLeft = false
		-- left column: the job card owns the right (x380..680),
		-- so tutorial/toast/chip/env all stack left of it
		tutPanel.Position = UDim2.new(0, 14, 1, -200)
		local toastBottom = tutH > 0 and (208 + tutH) or 198
		if state._dlgOpen then toastBottom = math.max(toastBottom, 288) end -- UI19 above dialogue
		toastHolder.Position = UDim2.new(0.5, -164, 1, -toastBottom)
		local toastTop = (state._toastH or 0) > 0
			and (toastBottom + state._toastH) or (200 + tutH)
		local chipBottom = math.max(200 + tutH, toastTop) + 8
		state._chipTopOffset = -(chipBottom + 46)
		-- env/location only reserve chip space while it is up
		local envBottom = chipBottom + (state._chipVisible and 54 or 8)
		if settings.R8 and settings.R8.pill then
			settings.R8.pill.Position = UDim2.new(0.5, -336, 1, -(envBottom + 28))
		end
		local locBottom = envBottom + 36
		-- UI10: 440/520-wide banners at x=14 ran under the portrait
		-- job card (x380..680). Left column is 360 wide; shrink to it.
		if state._locationBanner then
			state._locationBanner.Size = UDim2.fromOffset(360, 64)
			for _, c in ipairs(state._locationBanner:GetChildren()) do
				if c:IsA("TextLabel") then c.Size = UDim2.fromOffset(332, c.Size.Y.Offset) end
			end
			state._locationBanner.Position = UDim2.new(0.5, -336, 1, -(locBottom + 64))
		end
		banner.Size = UDim2.fromOffset(360, 54)
		bannerText.Size = UDim2.fromOffset(332, 54)
		banner.Position = UDim2.new(0.5, -336, 1, -(locBottom + 54))
	else
		if state._locationBanner then
			state._locationBanner.Size = UDim2.fromOffset(440, 64)
			for _, c in ipairs(state._locationBanner:GetChildren()) do
				if c:IsA("TextLabel") then c.Size = UDim2.fromOffset(412, c.Size.Y.Offset) end
			end
		end
		banner.Size = UDim2.fromOffset(520, 54)
		bannerText.Size = UDim2.fromOffset(496, 54)
		tutPanel.Position = UDim2.new(0, 84, 1, -100)
		-- UI15: at 130-145% text on a short landscape screen the
		-- tutorial card grows up under the minimap (WE root outranks
		-- main, so the map ate the card's top lines). The map hides
		-- while the card would cover it; it returns after.
		state._tutCoverMap = tutH > 0
			and (state._designH or 720) - 100 - tutH < (state._topY or 64) + 308
		-- UI15: an urgent toast over WorkerE (FIRE confirm) sat
		-- centre-bottom exactly over the card's SURE?/ASSIGN/LEAVE
		-- row at 720p -- visible feedback, invisible button. It
		-- rides the left column instead (clear of card + panel).
		local urgentWE = settings._toast and settings._toast.showingUrgent
			and state._workerEOpen
		toastHolder.Position = urgentWE and UDim2.new(0, 276, 1, -104) -- UI16 clear of slim rail
			or UDim2.new(0.5, 34, 1, state._dlgOpen and -288 or -104) -- UI19 above dialogue
		-- UI15: a tall (145% text) toast pushed the talk chip up
		-- into the objective pill on phone landscape. Chip rides
		-- above the tutorial in the left column instead.
		if (state._toastH or 0) > 190 then
			state._chipLeft = true
			state._chipTopOffset = -(100 + tutH + 54)
		else
			state._chipLeft = false
			state._chipTopOffset = -(104 + (state._toastH or 0) + 54)
		end
	end
end

local popupHolder = make("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	BorderSizePixel = 0,
}, root)

-- Completion banner ----------------------------------------------------
local completeBanner = label(root, "JOB 100% CLEAN!",
	UDim2.fromOffset(480, 56), UDim2.new(0.5, -240, 0.28, -28), 36, COL.green, Enum.TextXAlignment.Center)
completeBanner.TextStrokeTransparency = 0.3
completeBanner.TextStrokeColor3 = COL.dark
completeBanner.Visible = false

----------------------------------------------------------------------
-- v7 hub/site GUI: direction markers + arrival banner.
-- Everything v7 lives in one V6 table: the main chunk is at Luau's
-- 200-local limit, so new systems get fields, not locals.
-- Logic lives further down (needs state + character); this is layout.
-- (v5's minimap, district dots, drive pedals and truck marker are
-- gone -- there is no town to navigate any more.)
----------------------------------------------------------------------

local V6 = { sprayBtnBase = false, sprintHeld = false, bannerToken = 0,
	keys = {}, driveTouch = {}, driveAcc = 0, wasDriving = false }

do
	-- Marker pill: SHOP at the hub (cyan), the one physical hub
	-- destination (jobs are TAKE A JOB UI only, no board marker).
	-- Dark text on a bright
	-- pill reads at a glance; AnchorPoint centre so placement is
	-- just "put the centre here".
	local function markerPill(name, w, h, fontSize)
		local pill = make("Frame", {
			Name = name,
			BackgroundColor3 = COL.gold,
			BackgroundTransparency = 0.08,
			Size = UDim2.fromOffset(w, h),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BorderSizePixel = 0,
			ZIndex = 8,
		}, root)
		corner(pill, math.floor(h / 2))
		stroke(pill, COL.dark, 1.5)
		local text = label(pill, "", UDim2.fromScale(1, 1), nil, fontSize, COL.dark,
			Enum.TextXAlignment.Center)
		text.ZIndex = 9
		pill.Visible = false
		return pill, text
	end
	V6.jobMarker, V6.jobMarkerText = markerPill("JobMarker", 106, 27, 14)

	-- Arrival banner: brief, subtle overlay when location flips
	-- hub <-> site ("Arriving at Maple House -- your site" / "Back
	-- at the hub"). Frames + text only, no external assets. Fades
	-- itself out; a newer flip replaces it immediately.
	local bannerFrame = panelFrame(root, UDim2.fromOffset(440, 64),
		UDim2.new(0.5, -220, 0, 164))
	bannerFrame.Name = "LocationBanner"
	bannerFrame.BackgroundTransparency = 0.08
	bannerFrame.ZIndex = 9
	bannerFrame.Visible = false
	V6.locationBanner = bannerFrame
	state._locationBanner = bannerFrame -- stack layout (portrait)
	for _, c in ipairs(bannerFrame:GetChildren()) do
		if c:IsA("UIStroke") then V6.locationBannerStroke = c end
	end
	V6.locationTitle = label(bannerFrame, "", UDim2.fromOffset(412, 34),
		UDim2.fromOffset(14, 6), 25, COL.text, Enum.TextXAlignment.Center)
	V6.locationTitle.ZIndex = 10
	V6.locationSub = label(bannerFrame, "", UDim2.fromOffset(412, 22),
		UDim2.fromOffset(14, 38), 13, COL.muted, Enum.TextXAlignment.Center)
	V6.locationSub.ZIndex = 10

	function V6.showLocationBanner(title, sub, accent)
		V6.bannerToken = V6.bannerToken + 1
		local token = V6.bannerToken
		V6.locationTitle.Text = title
		V6.locationTitle.TextColor3 = accent or COL.text
		V6.locationTitle.TextTransparency = 0
		V6.locationSub.Text = sub or ""
		V6.locationSub.TextTransparency = 0
		bannerFrame.BackgroundTransparency = 0.08
		if V6.locationBannerStroke then
			V6.locationBannerStroke.Color = accent or COL.stroke
			V6.locationBannerStroke.Transparency = 0.25
		end
		bannerFrame.Visible = true
		task.delay(2.6, function()
			if token ~= V6.bannerToken then return end
			local ok = pcall(function()
				local info = TweenInfo.new(0.6)
				TweenService:Create(bannerFrame, info,
					{ BackgroundTransparency = 1 }):Play()
				TweenService:Create(V6.locationTitle, info,
					{ TextTransparency = 1 }):Play()
				TweenService:Create(V6.locationSub, info,
					{ TextTransparency = 1 }):Play()
				if V6.locationBannerStroke then
					TweenService:Create(V6.locationBannerStroke, info,
						{ Transparency = 1 }):Play()
				end
			end)
			task.wait(ok and 0.65 or 0)
			if token == V6.bannerToken then bannerFrame.Visible = false end
		end)
	end

	-- Round 4 drive HUD: HARD-DISABLED Jan 1 2027 (Bobby: all
	-- vehicles decorative parked only). The `if false` gate means the
	-- speedometer/EXIT/pedals are never even created; dead code kept
	-- gated rather than excised from this 8k-line chunk.
	if false then
	local driveRoot = make("Frame", {
		Name = "DriveRoot", BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ZIndex = 7,
	}, root)
	driveRoot.Visible = false
	V6.driveRoot = driveRoot
	local drivePanel = panelFrame(driveRoot, UDim2.fromOffset(520, 56),
		UDim2.new(0.5, -260, 1, -166))
	drivePanel.ZIndex = 7
	V6.driveSpeed = label(drivePanel, "0 mph", UDim2.fromOffset(110, 56),
		UDim2.fromOffset(12, 0), 26, COL.cyan)
	V6.driveSpeed.ZIndex = 8
	local driveHint = label(drivePanel,
		"Parked truck - free refill",
		UDim2.fromOffset(270, 56), UDim2.fromOffset(126, 0), 15,
		COL.muted, Enum.TextXAlignment.Center)
	driveHint.ZIndex = 8
	V6.driveExitBtn = button(drivePanel, "EXIT", UDim2.fromOffset(104, 42),
		UDim2.fromOffset(404, 7), Color3.fromRGB(140, 60, 40), 18)
	V6.driveExitBtn.Name = "DriveExitBtn"
	V6.driveExitBtn.ZIndex = 8
	connect(V6.driveExitBtn, "MouseButton1Click", function()
		V6.driveExitRequested = true
	end)
	local function pedal(name, text, size, pos, bg, flag)
		local b = button(driveRoot, text, size, pos, bg, 20)
		b.Name = name
		b.ZIndex = 7
		-- round 5: count held inputs per pedal (multi-touch: one
		-- finger lifting must not clear another still holding, and
		-- a finger lifted off-button must not stick the pedal --
		-- counts are also cleared on every drive start/stop below)
		V6.driveTouchCount = V6.driveTouchCount or {}
		connect(b, "InputBegan", function(input)
			local t = input.UserInputType
			if t == Enum.UserInputType.Touch
				or t == Enum.UserInputType.MouseButton1 then
				V6.driveTouchCount[flag] = (V6.driveTouchCount[flag] or 0) + 1
				V6.driveTouch[flag] = true
				b.BackgroundTransparency = 0.35
			end
		end)
		connect(b, "InputEnded", function(input)
			local t = input.UserInputType
			if t == Enum.UserInputType.Touch
				or t == Enum.UserInputType.MouseButton1 then
				V6.driveTouchCount[flag] = math.max(0, (V6.driveTouchCount[flag] or 0) - 1)
				V6.driveTouch[flag] = V6.driveTouchCount[flag] > 0
				if not V6.driveTouch[flag] then b.BackgroundTransparency = 0.08 end
			end
		end)
		return b
	end
	-- steer: bottom-left thumb; gas/brake-rev: bottom-right thumb
	-- (gas sits in the SPRAY button's spot, hidden while driving)
	V6.driveLeftBtn = pedal("DriveLeftBtn", "<", UDim2.fromOffset(88, 88),
		UDim2.new(0, 14, 1, -330), COL.panelLight, "left")
	V6.driveRightBtn = pedal("DriveRightBtn", ">", UDim2.fromOffset(88, 88),
		UDim2.new(0, 112, 1, -330), COL.panelLight, "right")
	V6.driveGasBtn = pedal("DriveGasBtn", "GAS", UDim2.fromOffset(132, 132),
		UDim2.new(1, -156, 1, -170), Color3.fromRGB(20, 130, 70), "gas")
	V6.driveBrakeBtn = pedal("DriveBrakeBtn", "BRAKE\n/ REV",
		UDim2.fromOffset(132, 104), UDim2.new(1, -156, 1, -288),
		Color3.fromRGB(150, 60, 40), "brakeRev")
	end -- if false: drive HUD never built
end

----------------------------------------------------------------------
-- Panels: jobs, shop, settings (one open at a time)
----------------------------------------------------------------------

local function makePanel(title, width, height)
	local p = panelFrame(root, UDim2.fromOffset(width, height),
		UDim2.new(0.5, -width / 2, 0.5, -height / 2))
	p.Active = true -- CREW-PW-UI10: inactive frame let clicks fall through to HUD buttons behind the modal
	-- CREW-PW-UI8: updateScale clamps modal tops below the topbar
	-- (centred panels on short screens slid under it, close X buried).
	state._modalPanels = state._modalPanels or {}
	table.insert(state._modalPanels, p)
	p.Visible = false
	p.ZIndex = 10
	-- CrewA UI detail: per-panel accent droplets derived from the
	-- panel's own title (no shared template; neighbors differ).
	do
		local seed = 0
		for i = 1, #title do seed = (seed * 31 + string.byte(title, i)) % 997 end
		local cols = { Color3.fromRGB(0, 190, 200), Color3.fromRGB(255, 196, 40),
			Color3.fromRGB(226, 52, 44), Color3.fromRGB(64, 180, 90),
			Color3.fromRGB(150, 90, 220), Color3.fromRGB(240, 140, 40) }
		for i = 0, 4 do
			local d = make("Frame", {
				Name = "CrewAAccent", BorderSizePixel = 0, ZIndex = 11,
				Size = UDim2.fromOffset(11 - (i + seed) % 3 * 2, 11 - (i + seed) % 3 * 2),
				Position = UDim2.fromOffset(width - 132 + i * 17, 16 + (i * 7 + seed) % 9),
				BackgroundColor3 = cols[(i + seed) % #cols + 1],
			}, p)
			corner(d, 99)
		end
	end
	-- UI16 header band, colour by panel (SHOP orange / TAKE A JOB
	-- green / SETTINGS indigo / TROPHY gold) so opening a panel
	-- visibly matches its button.
	do
		local bandCol = title == "SHOP" and Color3.fromRGB(214, 110, 24)
			or title == "TAKE A JOB" and Color3.fromRGB(14, 130, 84)
			or title == "SETTINGS" and Color3.fromRGB(64, 74, 178)
			or Color3.fromRGB(150, 110, 28)
		local band = make("Frame", { Name = "PanelHeaderBand",
			Size = UDim2.fromOffset(width - 8, 46), Position = UDim2.fromOffset(4, 4),
			BackgroundColor3 = bandCol, BorderSizePixel = 0, ZIndex = 10 }, p)
		corner(band, 16)
		-- CREW3 header dressing: gradient band, icon disc with the
		-- panel's own glyph, gold underline stripe.
		local bg2 = make("UIGradient", { Rotation = 90 }, band)
		bg2.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(math.min(1, bandCol.R * 1.4 + 0.12), math.min(1, bandCol.G * 1.4 + 0.12), math.min(1, bandCol.B * 1.4 + 0.12))),
			ColorSequenceKeypoint.new(1, Color3.new(bandCol.R * 0.66, bandCol.G * 0.66, bandCol.B * 0.74)) })
		local glyph = title == "SHOP" and "$" or title == "TAKE A JOB" and "✓"
			or title == "SETTINGS" and "⚙" or "★"
		local disc = make("Frame", { Name = "PanelHeaderDisc", Active = false,
			Position = UDim2.fromOffset(10, 5), Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = COL.foam, BorderSizePixel = 0, ZIndex = 11 }, band)
		corner(disc, 18)
		local gl = label(disc, glyph, UDim2.fromOffset(36, 36), UDim2.fromOffset(0, 0), 22, bandCol, Enum.TextXAlignment.Center)
		gl.Font = Enum.Font.FredokaOne; gl.ZIndex = 12
		local stripe = make("Frame", { Name = "PanelHeaderStripe", Active = false,
			Position = UDim2.fromOffset(14, 41), Size = UDim2.fromOffset(width - 36, 4),
			BackgroundColor3 = COL.gold, BackgroundTransparency = 0.15,
			BorderSizePixel = 0, ZIndex = 11 }, band)
		corner(stripe, 2)
	end
	local t = label(p, title, UDim2.fromOffset(width - 118, 40), UDim2.fromOffset(64, 6), 28, COL.text)
	t.Font = Enum.Font.FredokaOne -- UI16
	t.ZIndex = 11
	local close = button(p, "X", UDim2.fromOffset(40, 36), UDim2.fromOffset(width - 52, 8), Color3.fromRGB(120, 40, 40), 17)
	close.ZIndex = 11
	local list = make("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(width - 24, height - 104),
		Position = UDim2.fromOffset(12, 92),
		CanvasSize = UDim2.fromOffset(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 8,
		ScrollBarImageColor3 = COL.gold,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, p)
	list.ZIndex = 11
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	return p, list, close
end

-- 520 tall (was 470): 13 rows + 2 section headers scroll in the
-- list either way, this just shows ~4.5 rows before scrolling.
local jobsPanel, jobsList, jobsClose = makePanel("TAKE A JOB", 560, 520)
local jobsHint = label(jobsPanel, "Pick a job -- we send you to your own private site. QUICK (5-8 min) up top, BIG (35-40 min) below. Leaving saves progress.",
	UDim2.fromOffset(528, 36), UDim2.fromOffset(16, 48), 14, COL.muted)
jobsHint.TextYAlignment = Enum.TextYAlignment.Top

local shopPanel, shopList, shopClose = makePanel("SHOP", 600, 500)
local shopHint = label(shopPanel, "STEP 1: Connecting... -- waiting for the shop prices.",
	UDim2.fromOffset(568, 36), UDim2.fromOffset(16, 48), 15, COL.amber)
shopHint.TextYAlignment = Enum.TextYAlignment.Top

local settingsPanel, settingsList, settingsClose = makePanel("SETTINGS", 420, 480)
local settingsHint = label(settingsPanel, "Saved to your account. TROPHIES row below opens the Trophy Hall.",
	UDim2.fromOffset(388, 30), UDim2.fromOffset(16, 48), 14, COL.muted)
-- dev version stamp lives here now, not in player view
label(settingsPanel, "PW client 2027-01-02-ui19-dialogue",
	UDim2.fromOffset(388, 16), UDim2.fromOffset(16, 456), 11, COL.muted)

local openPanel = nil
local function showPanel(p)
	if openPanel == p then
		p.Visible = false
		openPanel = nil
		state._mainPanelOpen = false
		-- CREW-PW-UI9: toggling a panel shut left the co-op invite
		-- popup hidden until the next StateUpdate (closePanels
		-- refreshed it, this path did not)
		if state._coopUI and state._coopUI.refresh then state._coopUI.refresh() end
		return
	end
	if settings._hideNextJob then settings._hideNextJob() end -- never float over a modal
	-- CREW-PW-CLIENT: opening a main panel mid-spray (shop prompt
	-- hold-E while LMB held) kept spraying behind the modal --
	-- tank drained and dirt cleaned unseen. WorkerE already
	-- stopped it; main panels + co-op now do the same.
	if state._stopSpraying then state._stopSpraying() end
	if state._closeCoop then state._closeCoop() end
	-- CREW-PW-CLIENT: invite popup (Z24) stacked over SHOP/TAKE A
	-- JOB when it arrived mid-panel; hide it under any main modal
	-- (closePanels re-runs coop refresh so it returns if still live)
	if state._coopUI and state._coopUI.popup then state._coopUI.popup.Visible = false end
	-- CREW-B: one modal at a time. The WorkerE overlay (WORKERS/
	-- CAREER/card/dialogue) renders above these panels, so opening
	-- SHOP under it left two stacked panels eating each other's
	-- clicks. Opening either side now closes the other.
	if state._closeWorkerE then state._closeWorkerE() end
	jobsPanel.Visible = false
	shopPanel.Visible = false
	settingsPanel.Visible = false
	if settings.R8 and settings.R8.panel then settings.R8.panel.Visible = false end
	p.Visible = true
	openPanel = p
	state._mainPanelOpen = true
end
local function closePanels()
	jobsPanel.Visible = false
	shopPanel.Visible = false
	settingsPanel.Visible = false
	if settings.R8 and settings.R8.panel then settings.R8.panel.Visible = false end
	openPanel = nil
	state._mainPanelOpen = false
	if state._closeCoop then state._closeCoop() end
	if state._coopUI and state._coopUI.refresh then state._coopUI.refresh() end -- invite popup back if still live
	-- guard: showOnly() calls closePanels() to clear main panels;
	-- without it that call would bounce back and close WorkerE itself
	if state._closeWorkerE and not state._inShowOnly then state._closeWorkerE() end
end

----------------------------------------------------------------------
-- Remotes (resolved in background so the HUD appears immediately;
-- a banner explains itself if the server side is missing)
----------------------------------------------------------------------

local remotes = {}
local remotesReady = false

local function fire(name, ...)
	local r = remotes[name]
	if r and r.FireServer then
		r:FireServer(...)
		return true
	end
	return false
end

-- JOIN-RACE SELF-HEAL (Bobby Play 2026-12-31: JOBS stuck on "Waiting
-- for server..." forever). The server may have sent its first
-- StateUpdate before this client connected OnClientEvent, or missed
-- our join entirely during its long hub build. Either way: ask.
-- Fired on bind, by a watchdog until state lands, and when TAKE A
-- JOB opens with no jobs. Client-rate-limited; server rate-limits too
-- and inits us if it never did.
settings._lastStateAt = 0
settings._lastRequestAt = -10
settings._requestState = function()
	if os.clock() - settings._lastRequestAt < 3 then return false end
	settings._lastRequestAt = os.clock()
	return fire("RequestState")
end

-- Forward declarations (defined below, used by remote handlers).
local refreshHUD, rebuildJobs, rebuildShop, showToast, coinPopup, onOtherSpray
local onDirtInit, applyStroke, clearMasks -- v8 dirt masks, defined below (co-op batch on state: 200-local limit)

-- DUPLICATE-REMOTES FIX (Bobby Studio: jobs never load; headless
-- single-copy harness passes). Duplicate server scripts (untagged
-- .rbxlx copy + plugin tagged copy) each create a Remotes folder;
-- WaitForChild("Remotes") bound whichever came first, possibly the
-- stale copy's, and StateUpdate from the live copy went elsewhere.
-- Now: score every Remotes folder (canonical MusePWRemotes attribute
-- set by the current server wins, then RequestState+StateUpdate
-- completeness), bind the best, and REBIND if a better folder
-- appears later (ChildAdded + watchdog poll until jobs land).
-- Handlers guard on the bound folder, so a stale folder's events are
-- ignored even if its connections could not be disconnected.
settings._boundFolder = nil
settings._boundScore = -1
settings._remoteConns = {}
settings._remotesScore = function(folder)
	if not folder or folder.Name ~= "Remotes" then return -1 end
	local score = 0
	local ok, canonical = pcall(function()
		return folder:GetAttribute("MusePWRemotes") end)
	if ok and canonical == true then score += 100 end
	if folder:FindFirstChild("StateUpdate") then score += 10 end
	if folder:FindFirstChild("SprayAim") then score += 10 end
	if folder:FindFirstChild("RequestState")
		and folder:FindFirstChild("StateUpdate") then score += 40 end
	local ok2, kids = pcall(function() return folder:GetChildren() end)
	if ok2 and type(kids) == "table" then
		score += math.min(#kids, 30)
	end
	return score
end
settings._bestRemotes = function()
	local best, bestScore = nil, -1
	for _, child in ipairs(ReplicatedStorage:GetChildren()) do
		if child.Name == "Remotes" then
			local score = settings._remotesScore(child)
			if score > bestScore then best, bestScore = child, score end
		end
	end
	return best, bestScore
end

local function bindRemotes(folder)
	-- Never stall on WaitForChild against a stale/incomplete folder:
	-- require the two remotes jobs depend on, resolve the rest by
	-- FindFirstChild (fire() nil-guards; async fills below).
	if not folder:FindFirstChild("StateUpdate")
		or not folder:FindFirstChild("SprayAim") then
		return false
	end
	for _, conn in ipairs(settings._remoteConns) do
		pcall(function() conn:Disconnect() end)
	end
	settings._remoteConns = {}
	settings._boundFolder = folder
	settings._boundScore = settings._remotesScore(folder)
	local function track(conn)
		if conn then table.insert(settings._remoteConns, conn) end
		return conn
	end
	settings._trackConn = track
	for _, name in ipairs({ "SprayAim", "BuyUpgrade", "TakeJob", "FinishJob",
		"SetNozzle", "ToggleFoam", "StateUpdate", "Toast", "SprayFX" }) do
		remotes[name] = folder:FindFirstChild(name)
	end
	-- LeaveJob is v7-new: never let a missing one (lagging server)
	-- stall binding the rest. fire() nil-guards until it resolves,
	-- and the return button explains itself if it never does.
	for _, name in ipairs({ "DirtInit", "DirtStroke", "DirtClear" }) do
		remotes[name] = folder:FindFirstChild(name)
		if remotes[name] then
			if name == "DirtInit" then
				track(connect(remotes[name], "OnClientEvent", function(data) onDirtInit(data) end))
			elseif name == "DirtStroke" then
				track(connect(remotes[name], "OnClientEvent", function(hitPos, nozzleId, radius, pressureMult)
					if typeof(hitPos) == "Vector3" then
						applyStroke(hitPos, nozzleId, radius or 1.7, pressureMult or 1)
					end
				end))
			else
				track(connect(remotes[name], "OnClientEvent", function() clearMasks() end))
			end
		end
	end
	remotes.DirtStrokeBatch = folder:FindFirstChild("DirtStrokeBatch")
	if remotes.DirtStrokeBatch then
		track(connect(remotes.DirtStrokeBatch, "OnClientEvent", function(data)
			if state._applyStrokeBatch then state._applyStrokeBatch(data) end
		end))
	end
	remotes.CoopInvite = folder:FindFirstChild("CoopInvite")
	remotes.Prestige = folder:FindFirstChild("Prestige")
	remotes.CoopRespond = folder:FindFirstChild("CoopRespond")
	remotes.CoopLeave = folder:FindFirstChild("CoopLeave") -- round 7 leave-crew
	remotes.OpenPanel = folder:FindFirstChild("OpenPanel")
	if remotes.OpenPanel then
		track(connect(remotes.OpenPanel, "OnClientEvent", function(which)
			if which == "shop" then rebuildShop() showPanel(shopPanel)
			elseif which == "trophies" and settings.R8 then settings.R8.openTrophies()
			else rebuildJobs() showPanel(jobsPanel) end
		end))
	end
	remotes.RequestState = folder:FindFirstChild("RequestState") -- join-race self-heal
	if not remotes.RequestState then
		task.spawn(function()
			local found = folder:WaitForChild("RequestState", 10)
			if found and settings._boundFolder == folder then
				remotes.RequestState = found
				if not gotFirstState then settings._requestState() end
			end
		end)
	end
	remotes.SetSettings = folder:FindFirstChild("SetSettings") -- round 3 persisted settings
	-- DriveInput intentionally never bound: parked decoration only (Jan 1 2027)
	remotes.LeaveJob = folder:FindFirstChild("LeaveJob")
	if not remotes.LeaveJob then
		task.spawn(function()
			local found = folder:WaitForChild("LeaveJob", 10)
			if found and settings._boundFolder == folder then
				remotes.LeaveJob = found
			end
		end)
	end
	remotesReady = remotes.SprayAim ~= nil
	if not remotesReady then return false end
	banner.Visible = false

	track(connect(remotes.StateUpdate, "OnClientEvent", function(incoming)
		if settings._boundFolder ~= folder then return end -- stale duplicate
		if type(incoming) ~= "table" then return end
		settings._lastStateAt = os.clock()
		local prevCoins = state.coins
		local hadJob = state.job ~= nil
		local prevJobId = state.job and state.job.id or nil -- crew4 next-job pick
		local prevLocation = state.location
		local prevDemoDone, prevDemoCleared = state.demoDone, tonumber(state.demoCleared) or 0
		local demoWasFirstState = not gotFirstState

		for _, k in ipairs({ "coins", "level", "xp", "xpNext", "tank", "tankMax", "nozzle", "foamOn", "hoseRange" }) do
			if incoming[k] ~= nil then state[k] = incoming[k] end
		end
		if type(incoming.owned) == "table" then
			for k, v in pairs(incoming.owned) do state.owned[k] = v end
		end
		if type(incoming.tiers) == "table" then
			for k, v in pairs(incoming.tiers) do state.tiers[k] = v end
		end
		if type(incoming.jobs) == "table" then state.jobs = incoming.jobs end
		-- v7 location: only ever "hub"/"site", never intentionally
		-- nil, so a partial without it keeps the last known place
		-- instead of flapping the UI. Junk values are ignored.
		if incoming.location == "hub" or incoming.location == "site" then
			state.location = incoming.location
		end
		-- site/hubPos/shopPos/truck/saved*: same full/partial rule as
		-- job below -- a table sets them, a full update (coins/jobs)
		-- without them clears them, a bare partial leaves them alone.
		-- UI12: the server's minimal fallback payload (full builder
		-- errored) carries coins+jobs+location only -- it used to
		-- read as "full update, no job" and wipe the job card /
		-- objective / site while standing on site. A real full
		-- update always carries prices; only it (or a hub update,
		-- where no-job is genuine) may clear job/site fields.
		local clearable = type(incoming.prices) == "table"
			or ((incoming.coins ~= nil or incoming.jobs ~= nil)
				and incoming.location == "hub")
		for _, k in ipairs({ "site", "hubPos", "shopPos", "truck",
			"savedJob", "saved" }) do
			if type(incoming[k]) == "table" then
				state[k] = incoming[k]
				if k == "truck" then
					-- Parked decoration only (Jan 1 2027): even a stale
					-- server claiming driving can never light drive UI.
					state.truck.driving = false
					state.truck.role = nil
					state.truck.speed = 0
				end
			elseif clearable then
				state[k] = nil
			end
		end
		if type(incoming.prices) == "table" then state.prices = incoming.prices end
		-- round 3 fix: jobsDone/contract were sent but never merged,
		-- so the hub objective was stuck on "Start here" forever and
		-- the crew contract never displayed.
		if tonumber(incoming.jobsDone) ~= nil then state.jobsDone = incoming.jobsDone end
		if incoming.demoDone ~= nil then state.demoDone = incoming.demoDone == true end
		if tonumber(incoming.demoCleared) ~= nil then state.demoCleared = incoming.demoCleared end
		if tonumber(incoming.demoGoal) ~= nil and incoming.demoGoal > 0 then state.demoGoal = incoming.demoGoal end
		if type(incoming.demoPos) == "table" then state.demoPos = incoming.demoPos end
		-- CODE+PLAYABILITY round2 demo feedback: first dirt / half /
		-- done popups + sound hooks + confetti, so the verb pays off
		-- instantly (inspiration: +gain popups, bar filling). Never
		-- on the first state (returning player, no fake celebration).
		if not demoWasFirstState and settings.gainPopup then
			local goal = math.max(tonumber(state.demoGoal) or 110, 1)
			local nowCleared = tonumber(state.demoCleared) or 0
			if state.demoDone and not prevDemoDone then
				settings.R3.play("success", "complete")
				settings.gainPopup("DEMO DONE -- crisp line! Buy the Longer Hose", COL.gold)
				settings.R3.confetti(popupHolder, function(holder, col, i)
					local piece = make("Frame", {
						BackgroundColor3 = col, BorderSizePixel = 0,
						Size = UDim2.fromOffset(9, 14),
						Position = UDim2.new(0.5, -260 + (i * 41) % 520, 0.22, -(i * 17) % 60),
						Rotation = (i * 53) % 180,
					}, holder)
					pcall(function()
						TweenService:Create(piece, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
							{ Position = piece.Position + UDim2.fromOffset((i % 5 - 2) * 30, 340),
								Rotation = piece.Rotation + 260, BackgroundTransparency = 1 }):Play()
					end)
					return piece
				end, { COL.cyan, COL.gold, COL.green, COL.teal })
			elseif not state.demoDone and prevDemoCleared == 0 and nowCleared > 0 then
				settings.R3.play("success", "milestone")
				settings.gainPopup("FIRST DIRT CLEAN -- keep sweeping!", COL.green)
			elseif not state.demoDone and prevDemoCleared < goal * 0.5 and nowCleared >= goal * 0.5 then
				settings.R3.play("success", "milestone")
				settings.gainPopup("DEMO HALF CLEAN -- nice line!", COL.cyan)
			end
		end
		if type(incoming.contract) == "table" then state.contract = incoming.contract end
	if type(incoming.weekly) == "table" then state.weekly = incoming.weekly end
	if type(incoming.prestige) == "table" then state.prestige = incoming.prestige end
	if type(incoming.season) == "table" then state.season = incoming.season end -- round 7 seasonal table
		if type(incoming.career) == "table" then state.career = incoming.career end
		if type(incoming.coop) == "table" then state.coop = incoming.coop end
		-- CREW-B: these rode every full StateUpdate but were never merged,
		-- so WORKERS sat on "Waiting for server..." forever (crewRows saw
		-- workerDefs=nil), Crew Fund level read 0, and the trophy hall /
		-- env pill / drizzle never saw their data. Merge them all.
		if type(incoming.workers) == "table" then state.workers = incoming.workers end
		if type(incoming.workerDefs) == "table" then state.workerDefs = incoming.workerDefs end
		if tonumber(incoming.fundLevel) ~= nil then state.fundLevel = incoming.fundLevel end
		if type(incoming.trophies) == "table" then state.trophies = incoming.trophies end
		if type(incoming.env) == "table" then state.env = incoming.env end
		if type(incoming.bigSites) == "table" then state.bigSites = incoming.bigSites end
		if type(incoming.settings) == "table" and not settings.R3.settingsDirty then
			local sv = incoming.settings
			if tonumber(sv.volume) ~= nil then settings.volume = clamp(sv.volume, 0, 1) end
			if type(sv.muted) == "boolean" then settings.muted = sv.muted end
			if type(sv.particles) == "boolean" then settings.particles = sv.particles end
			if type(sv.shake) == "boolean" then settings.shake = sv.shake end
			if type(sv.hints) == "boolean" then settings.hints = sv.hints end
			if sv.detail == "high" or sv.detail == "balanced" then settings.detail = sv.detail end
			if tonumber(sv.textScale) then settings.textScale = clamp(sv.textScale, 0.85, 1.45) end
			if type(sv.reducedMotion) == "boolean" then settings.reducedMotion = sv.reducedMotion end
			if type(sv.colorblind) == "boolean" then settings.colorblind = sv.colorblind end
			if ({ E = true, F = true, Q = true, R = true })[sv.promptKey] then settings.promptKey = sv.promptKey end
			-- hose-ring persistence: merge + send wired, server
			-- stores hoseRing in settings save/load (cross-fix).
			if type(sv.hoseRing) == "boolean" then settings.hoseRing = sv.hoseRing end
			if settings.R8 then settings.R8.applyA11y() end
			settings.R3.applyVolume()
			if settings.R3.refreshSettingsUI then settings.R3.refreshSettingsUI() end
		end
		-- job=nil cannot ride in a table, so a full update (one carrying
		-- coins or the job list) with no job field means "no active job".
		-- A bare partial (e.g. tank only) leaves the job alone.
		if incoming.job ~= nil then
			state.job = incoming.job
		elseif clearable then
			state.job = nil
		end

		-- Jan 2: hose-buy ring-grow show removed with the ring;
		-- the shop row + toast state the new reach in studs.
		if not gotFirstState then
			gotFirstState = true
			displayedCoins = state.coins or 0
		elseif (state.coins or 0) > (prevCoins or 0) then
			coinPopup((state.coins or 0) - (prevCoins or 0))
		end
		-- SWEEP-B: finish payoff keys off the server's explicit
		-- lastFinish stamp, not "job cleared + coins rose" -- a
		-- crew-wage minute landing with a LEAVE used to fire the
		-- JOB DONE banner, and a finish whose net coin delta was
		-- masked never showed NEXT JOB at all.
		local lf = type(incoming.lastFinish) == "table" and incoming.lastFinish or nil
		local lfKey = lf and (tostring(lf.jobId) .. ":" .. tostring(lf.at)) or nil
		if lf and lfKey ~= settings._lastFinishKey then
			settings._lastFinishKey = lfKey
			settings.R3.play("success", "complete")
			local gained = tonumber(lf.pay) or 0
			completeBanner.Text = gained > 0
				and ("JOB DONE!  +" .. fmt(gained) .. " coins") or "JOB DONE!"
			completeBanner.TextTransparency = 0
			completeBanner.Visible = true
			settings._finishBannerUntil = os.clock() + 3.2
			settings._bannerToken = (settings._bannerToken or 0) + 1
			local bToken = settings._bannerToken
			task.delay(3.2, function()
				if bToken ~= settings._bannerToken then return end
				completeBanner.Visible = false
				completeBanner.Text = "JOB 100% CLEAN!"
			end)
			if settings._showNextJob then settings._showNextJob(lf.jobId or prevJobId) end
			settings.R3.confetti(popupHolder, function(holder, col, i)
				local piece = make("Frame", {
					BackgroundColor3 = col, BorderSizePixel = 0,
					Size = UDim2.fromOffset(9, 14),
					Position = UDim2.new(0.5, -260 + (i * 41) % 520, 0.22, -(i * 17) % 60),
					Rotation = (i * 53) % 180,
				}, holder)
				pcall(function()
					TweenService:Create(piece, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
						{ Position = piece.Position + UDim2.fromOffset((i % 5 - 2) * 30, 340),
							Rotation = piece.Rotation + 260, BackgroundTransparency = 1 }):Play()
				end)
				return piece
			end, { COL.cyan, COL.gold, COL.green, COL.teal })
		end
		if hadJob and state.job == nil and not atHub() then
			-- Job cleared while still on site = finished there.
			-- Cleared by returning to the hub is a pause, not a finish.
			tutorialJobFinished = true
		end
		-- Arrival banner only on a real flip between two known
		-- places -- first state (spawn/resume) stays quiet.
		if atSite() then settings._takeSawSite = true end
		if prevLocation ~= nil and state.location ~= nil
			and prevLocation ~= state.location then
			-- SWEEP-B: teleporting (finish/leave/take) while LMB was
			-- held kept spraying at the destination -- hub toast spam
			-- or a stream already running on arrival. Fresh press.
			if state._stopSpraying then state._stopSpraying() end
			if atSite() and settings._hideNextJob then settings._hideNextJob() end
			settings.R3.loopStart("ambient", atSite() and "site" or "hub")
			if atSite() then
				local name = state.job and state.job.name
				if not name and type(state.site) == "table" then
					for _, j in ipairs(state.jobs or {}) do
						if tostring(j.id) == tostring(state.site.jobId) then
							name = j.name break
						end
					end
				end
				name = tostring(name or "your job"):gsub(" %- .*$", "")
				V6.showLocationBanner("Arriving at " .. name .. " -- your site",
					"Your private job site. Progress saves if you head back.",
					COL.gold)
				closePanels()
			else
				V6.showLocationBanner("Back at the hub",
					"Tap TAKE A JOB for work; SHOP for gear.",
					COL.cyan)
				closePanels()
			end
		end
		refreshHUD()
		rebuildJobs()
		rebuildShop()
	end))

	track(connect(remotes.Toast, "OnClientEvent", function(msg)
		if settings._boundFolder ~= folder then return end
		if msg ~= nil then showToast(tostring(msg)) end
	end))

	track(connect(remotes.SprayFX, "OnClientEvent", function(otherPlayer, hitPos, nozzleId)
		if settings._boundFolder ~= folder then return end
		onOtherSpray(otherPlayer, hitPos, nozzleId)
	end))
	print("[Muse PW] client bound Remotes score=" .. settings._boundScore
		.. " requestState=" .. tostring(remotes.RequestState ~= nil))
	return true
end

-- Rebind if a strictly better Remotes folder exists (canonical
-- folder from the current server appearing after a stale one), or
-- the bound folder was destroyed by the server's dedupe.
settings._maybeRebindRemotes = function()
	local best, bestScore = settings._bestRemotes()
	if not best then return false end
	local boundGone = settings._boundFolder == nil
		or settings._boundFolder.Parent == nil
	if best ~= settings._boundFolder
		and (boundGone or bestScore > settings._boundScore) then
		warn("[Muse PW] rebinding Remotes score " .. settings._boundScore
			.. " -> " .. bestScore)
		if bindRemotes(best) then
			settings._lastRequestAt = -10 -- ask the new folder at once
			settings._requestState()
			return true
		end
	end
	return false
end
connect(ReplicatedStorage, "ChildAdded", function(child)
	if child.Name == "Remotes" then
		task.defer(function() settings._maybeRebindRemotes() end)
	end
end)

task.spawn(function()
	banner.Visible = true
	bannerText.Text = "Connecting to server..."
	local waited = 0
	while true do
		local folder = settings._bestRemotes()
		if folder and bindRemotes(folder) then
			break
		end
		waited = waited + 2
		banner.Visible = true
		bannerText.Text = "Waiting for server (Remotes not found, " .. waited .. "s). "
			.. "If this never clears, the server script is not running."
		task.wait(2)
	end
	-- Remotes may resolve before the UI functions below are defined
	-- (task.spawn runs immediately); boot code at the bottom covers
	-- that case, so only refresh here if they exist yet.
	if refreshHUD then refreshHUD() end
	if rebuildJobs then rebuildJobs() end
	if rebuildShop then rebuildShop() end
	-- Ask for state immediately (the server's first send may have
	-- raced past our OnClientEvent connect), then keep asking every
	-- few seconds until a jobs list actually lands. Stops for good
	-- once it does -- normal play never fires this again.
	settings._requestState()
	while not gotFirstState or not state.jobs or #state.jobs == 0 do
		task.wait(4)
		if gotFirstState and state.jobs and #state.jobs > 0 then break end
		settings._maybeRebindRemotes() -- better folder may have appeared
		settings._requestState()
	end
end)

----------------------------------------------------------------------
-- Toasts, coin popup, completion banner
----------------------------------------------------------------------

-- Declutter: ONE compact toast visible at a time (was up to three
-- 500-wide bars stacked over the nozzle bar/job card). FIFO queue,
-- consecutive duplicates dropped, queue capped at 3 pending.
settings._toast = { queue = {}, busy = false, last = "" } -- table: 200-local cap
-- CREW-PW-CLIENT achievement earn toast: the server already sends
-- "Achievement earned: <names> -- see TROPHIES." as a plain Toast
-- (delayed 3.5s so it never buries the pay toast). It used to
-- render as one more blue bar; now it gets its own gold trophy
-- banner in the SAME toast slot (no new screen rect to overlap
-- the objective/tutorial/job card at any aspect), a longer hold,
-- and it defers while a modal is open instead of draining unseen
-- behind SHOP. Unknown formats fall through to the generic toast.
settings._toast.pump = function()
	if settings._toast.busy then return end
	-- CREW-PW-UI10: a deferred achievement at the head blocked
	-- every generic toast behind it for as long as SHOP stayed
	-- open (buy/pay feedback queued unseen, then cap-dropped).
	-- Pump the first entry that is not deferred; the achievement
	-- keeps its place and shows when the modal closes.
	local entry, entryIdx = nil, nil
	-- UI13: urgent first, not just non-deferred. A generic toast
	-- queued a beat before the FIRE tap used to win the slot, so
	-- the confirm sat behind it while the 3s arm window drained
	-- (second tap re-armed instead of confirming, in a loop).
	for pass = 1, 2 do
		for i, e in ipairs(settings._toast.queue) do
			local eAch = type(e) == "table" and e.kind == "achievement"
			-- UI12: urgent toasts (FIRE confirm, hire-first, crew
			-- connecting -- raised FROM inside WorkerE) show over it
			-- on the toast layer instead of deferring unseen; the
			-- player is looking at that panel right now.
			local eUrgent = type(e) == "table" and e.urgent == true
			if pass == 1 and not eUrgent then continue end
			local deferred = (state._workerEOpen and not eUrgent)
				or (eAch and (openPanel or (state._coopUI and state._coopUI.open)))
			if not deferred then entry, entryIdx = e, i break end
		end
		if entry then break end
	end
	if not entry then
		-- UI12: one retry chain only (every showToast while
		-- deferred used to spawn another 1s pump loop)
		if #settings._toast.queue > 0 and not settings._toast.retrying then
			settings._toast.retrying = true
			task.delay(1, function()
				settings._toast.retrying = false
				settings._toast.pump()
			end)
		end
		return
	end
	local isAch = type(entry) == "table" and entry.kind == "achievement"
	-- CREW-PW-UI9: generic toasts used to drain unseen behind the
	-- WorkerE backdrop/dialogue (its root outranks the main root,
	-- so no ZIndex on the toast can surface it). Defer ALL toasts
	-- while WorkerE is open; achievement also defers behind main/
	-- co-op modals. Main-panel toasts show over the panel (Z90
	-- below) -- buy feedback in SHOP stays immediate.
	table.remove(settings._toast.queue, entryIdx)
	settings._toast.showing = type(entry) == "table" and entry.msg or entry
	settings._toast.showingEntry = entry -- UI15: preempt requeue
	settings._toast.showingAt = os.clock()
	settings._toast.showingUrgent = type(entry) == "table" and entry.urgent == true
	settings._toast.token = (settings._toast.token or 0) + 1
	local myToken = settings._toast.token
	settings._toast.busy = true
	local holdFor
	local t
	local toastW = state._portrait and 360 or 380
	if isAch then
		settings.R3.play("success", "levelup")
		-- UI12: fixed 78px clipped the names at 145% text scale
		-- (and on multi-achievement bursts); grow with both.
		local aScale = clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
		local aCpl = math.max(10, math.floor((toastW - 92) / (8.6 * aScale)))
		local aLines = math.max(1, math.min(4,
			math.ceil(#(entry.names .. "  -- see TROPHIES") / aCpl)))
		local aH = math.max(78, math.floor((34 + aLines * 21) * aScale + 0.5))
		t = make("Frame", { Name = "AchievementToast",
			Size = UDim2.fromOffset(toastW, aH), BorderSizePixel = 0,
			BackgroundColor3 = Color3.fromRGB(84, 58, 10),
			BackgroundTransparency = 0.05, ClipsDescendants = true }, toastHolder)
		corner(t, 14)
		stroke(t, COL.gold, 3)
		local grad = make("UIGradient", { Rotation = 115 }, t)
		grad.Color = ColorSequence.new(Color3.fromRGB(140, 96, 18),
			Color3.fromRGB(64, 42, 8))
		-- drawn trophy with ribbon tails (this banner's own art,
		-- not the TROPHIES button's cup): cup, ring handles, stem,
		-- plinth, two ribbon tails under the plinth
		do
			local function part(name, x, y, w, h, color, rot, rad)
				local f = make("Frame", { Name = name, BorderSizePixel = 0,
					Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
					BackgroundColor3 = color, Rotation = rot or 0, ZIndex = 3 }, t)
				corner(f, rad or 4)
				return f
			end
			part("AchRibbonL", 26, 56, 12, 20, Color3.fromRGB(200, 52, 60), 18, 3)
			part("AchRibbonR", 46, 56, 12, 20, Color3.fromRGB(40, 110, 200), -18, 3)
			local cup = part("AchCup", 24, 10, 36, 28, COL.gold, 0, 9)
			stroke(cup, Color3.fromRGB(122, 74, 10), 2)
			part("AchCupShine", 30, 14, 8, 16, Color3.fromRGB(255, 244, 190), -10, 4)
			for _, hx in ipairs({ 12, 56 }) do
				local handle = part("AchHandle", hx, 14, 16, 16, COL.gold, 0, 99)
				handle.BackgroundTransparency = 1
				stroke(handle, COL.gold, 4)
			end
			part("AchStem", 38, 38, 8, 12, Color3.fromRGB(220, 170, 40), 0, 3)
			part("AchPlinth", 28, 50, 28, 8, Color3.fromRGB(160, 110, 30), 0, 3)
		end
		local title = label(t, "\u{2605} ACHIEVEMENT EARNED",
			UDim2.fromOffset(toastW - 92, 26), UDim2.fromOffset(82, 6), 18, COL.gold)
		title.ZIndex = 3
		local names = label(t, entry.names .. "  -- see TROPHIES",
			UDim2.fromOffset(toastW - 92, aH - 36), UDim2.fromOffset(82, 32), 15, COL.text)
		-- UI14: banner height grew with text scale (ui12) but the
		-- glyphs stayed 18/15 until an applyA11y walk happened by.
		if settings.R8 and settings.R8.baseText then
			settings.R8.baseText[title] = 18
			settings.R8.baseText[names] = 15
		end
		title.TextSize = math.floor(18 * aScale + 0.5)
		names.TextSize = math.floor(15 * aScale + 0.5)
		names.ZIndex = 3
		names.TextYAlignment = Enum.TextYAlignment.Top
		holdFor = 4.6
		if not settings.reducedMotion then
			settings.R3.confetti(t, function(holder, col, i)
				local piece = make("Frame", { BackgroundColor3 = col,
					BorderSizePixel = 0, Size = UDim2.fromOffset(7, 10),
					Position = UDim2.fromOffset(90 + (i * 37) % 270, -8),
					Rotation = (i * 53) % 180, ZIndex = 4 }, holder)
				pcall(function()
					TweenService:Create(piece, TweenInfo.new(1.2,
						Enum.EasingStyle.Quad, Enum.EasingDirection.In),
						{ Position = piece.Position + UDim2.fromOffset(0, 84),
							Rotation = piece.Rotation + 220,
							BackgroundTransparency = 1 }):Play()
				end)
				return piece
			end, { COL.gold, COL.cyan, COL.green })
		end
	else
		local msg = type(entry) == "table" and entry.msg or entry
		settings.R3.toastSound(msg)
		-- CREW2: finish-pay toast clipped at 4 lines; CREW-PW-UI9:
		-- portrait toast is 360 wide, so estimate chars/line from
		-- the actual width (stack layout moves chip/env up by the
		-- real height either way). UI11: estimate ignored the a11y
		-- text scale (145% text in a 100% box clipped the pay toast)
		-- and explicit newlines (short lines each wrap separately).
		local tScale = clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
		local cpl = math.max(12, math.floor(toastW / (8.6 * tScale)))
		local lines = 0
		for seg in string.gmatch(msg .. "\n", "([^\n]*)\n") do
			lines += math.max(1, math.ceil(#seg / cpl))
		end
		lines = math.max(1, math.min(8, lines))
		t = label(toastHolder, msg, UDim2.fromOffset(toastW,
			math.floor(30 * lines * tScale + 0.5)), nil, 15, COL.text, Enum.TextXAlignment.Center)
		-- UI14: box height scaled (ui11), glyphs did not.
		if settings.R8 and settings.R8.baseText then settings.R8.baseText[t] = 15 end
		t.TextSize = math.floor(15 * tScale + 0.5)
		t.BackgroundColor3 = COL.panel
		t.BackgroundTransparency = 0.12
		t.TextStrokeTransparency = 0.5
		t.TextStrokeColor3 = COL.dark
		corner(t, 9)
		stroke(t, COL.stroke, 1)
		holdFor = 2.3 + lines * 0.5
	end
	settings._toast.showingHold = holdFor
	t.ZIndex = 90 -- over main panels, under the version stamp
	t.Active = false -- never eats a SPRAY/button click it overlaps
	settings._toast.showingInst = t
	state._toastH = t.Size.Y.Offset
	if state._stackLayout then state._stackLayout() end
	task.delay(holdFor, function()
		if settings._toast.token ~= myToken then return end -- UI14: preempted
		state._toastH = 0
		if state._stackLayout then state._stackLayout() end
		if t and t.Parent then
			local ok = pcall(function()
				local props = { BackgroundTransparency = 1 }
				if t:IsA("TextLabel") then props.TextTransparency = 1 end
				TweenService:Create(t, TweenInfo.new(0.4), props):Play()
			end)
			task.wait(ok and 0.45 or 0)
			if t.Parent then t:Destroy() end
		end
		settings._toast.busy = false
		settings._toast.showing = nil
		settings._toast.showingEntry = nil
		settings._toast.showingUrgent = nil
		settings._toast.showingInst = nil
		settings._toast.pump()
	end)
end
function showToast(msg, urgent)
	if type(msg) ~= "string" or msg == "" then return end -- no empty toast bars
	-- CREW-PW-CLIENT: server welcome offered a choice ("SHOP ... or
	-- TAKE A JOB") while every other surface said buy-first. Rewrite
	-- it to the one canonical first step (state-aware; a returning
	-- player with no first step keeps the server's words untouched).
	if string.sub(msg, 1, 27) == "Welcome to Pressure Pro HQ!" then
		local fs = state._firstStep and state._firstStep() or nil
		if fs then
			msg = "Welcome to Pressure Pro HQ!\n" .. fs.line
				.. "\nHold LEFT MOUSE (or SPRAY) and aim to spray!"
		end
	end
	-- UI15: server crew-action feedback (hired/let go/assigned/
	-- refusals) is a plain Toast, so it deferred behind the very
	-- WORKERS panel that raised it and drained stale on close --
	-- UI12 fixed the client-raised confirms, not these. While
	-- WorkerE is open they are urgent, like FIRE.
	-- Jan 2 cross-fix: server's on-site buy refusal ("Finish or
	-- RETURN TO HUB to buy -- ...") must surface NOW over the open
	-- SHOP panel, not queue behind a showing toast. Generic toasts
	-- already render above main panels (ToastLayer Z60) and only
	-- achievements defer behind openPanel, so urgent (queue-jump +
	-- preempt) is the missing piece. Both server wordings covered.
	if not urgent and (string.find(msg, "RETURN TO HUB to buy", 1, true)
		or string.find(msg, "Shop is back at the hub", 1, true)) then
		urgent = true
	end
	if not urgent and state._workerEOpen then
		for _, pat in ipairs({ " hired! Net ", " let go", " assigned to ",
			" is already on ", " already works for you%.",
			" does not work for you%.", "^Hire .* first%.$",
			"^Hiring .* costs ", "^Pick a crew role",
			"^That worker does not exist%." }) do
			if string.find(msg, pat) then urgent = true break end
		end
	end
	local achNames = string.match(msg, "^Achievement earned: (.+)$")
	if achNames then
		achNames = string.gsub(achNames, " %-%- see TROPHIES%.$", "")
	end
	-- UI13: urgent feedback (FIRE re-arm after the window lapses,
	-- hire-first) must not die in the 4s dedupe window -- the tap
	-- that re-armed used to get no toast at all. Showing/queued
	-- checks below still stop a true double.
	if msg == settings._toast.last and not urgent then return end -- dedupe spam (finish/zone bursts)
	settings._toast.last = msg
	task.delay(4, function() if settings._toast.last == msg then settings._toast.last = "" end end)
	if settings._toast.showing == msg then return end -- UI10: on screen now (dedupe window is shorter than a 6-line hold)
	for _, queued in ipairs(settings._toast.queue) do
		local qmsg = type(queued) == "table" and queued.msg or queued
		if qmsg == msg then return end -- already waiting; don't show twice
	end
	-- CREW2: a full queue used to drop the OLDEST pending toast --
	-- exactly the finish-pay / first-buy message a burst follows.
	-- Drop the newest pending instead; first news wins.
	-- UI13: never drop an urgent pending (a generic burst after a
	-- FIRE tap deleted the confirm unseen); drop the newest
	-- non-urgent, and if all three are urgent an incoming generic
	-- is the one that goes.
	if #settings._toast.queue >= 3 then
		local dropIdx = nil
		for i = #settings._toast.queue, 1, -1 do
			local q = settings._toast.queue[i]
			if not (type(q) == "table" and q.urgent) then dropIdx = i break end
		end
		if dropIdx then
			table.remove(settings._toast.queue, dropIdx)
		elseif not urgent then
			return
		else
			table.remove(settings._toast.queue)
		end
	end
	table.insert(settings._toast.queue,
		achNames and { kind = "achievement", names = achNames, msg = msg }
			or (urgent and { msg = msg, urgent = true } or msg))
	-- UI14: urgent jumps the QUEUE (ui13) but a toast already SHOWING
	-- held the slot up to ~6.3s (8-line generic) / 4.6s (achievement)
	-- -- longer than the FIRE 6s / PRESTIGE 5s confirm windows, so
	-- the confirm could still drain unseen. Urgent preempts a
	-- showing non-urgent toast outright (its delay is token-dead).
	if urgent and settings._toast.busy and not settings._toast.showingUrgent then
		settings._toast.token = (settings._toast.token or 0) + 1
		if settings._toast.showingInst and settings._toast.showingInst.Parent then
			settings._toast.showingInst:Destroy()
		end
		-- UI15: preempting destroyed the showing toast for good --
		-- a finish-pay / achievement toast raised just before a
		-- FIRE tap was simply lost. If it had barely shown, it
		-- requeues at the front and replays after the urgent one.
		local pre = settings._toast.showingEntry
		if pre and os.clock() - (settings._toast.showingAt or 0)
			< (settings._toast.showingHold or 3) * 0.6 then
			table.insert(settings._toast.queue, 1, pre)
			-- UI16: requeue could push pending to 4, past the cap
			-- every other path enforces; trim newest non-urgent.
			if #settings._toast.queue > 3 then
				for i = #settings._toast.queue, 1, -1 do
					local q = settings._toast.queue[i]
					if not (type(q) == "table" and q.urgent) then
						table.remove(settings._toast.queue, i)
						break
					end
				end
			end
		end
		settings._toast.busy = false
		settings._toast.showing = nil
		settings._toast.showingEntry = nil
		settings._toast.showingInst = nil
		state._toastH = 0
		if state._stackLayout then state._stackLayout() end
	end
	settings._toast.pump()
end

function coinPopup(amount)
	if not amount or amount <= 0 then return end
	local p = label(popupHolder, "+" .. fmt(amount) .. " coins",
		UDim2.fromOffset(220, 40), UDim2.fromOffset(150, 92), 26, COL.gold, Enum.TextXAlignment.Left)
	p.TextStrokeTransparency = 0.35
	p.TextStrokeColor3 = COL.dark
	local ok = pcall(function()
		TweenService:Create(p, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = UDim2.fromOffset(150, 44), TextTransparency = 1 }):Play()
	end)
	task.delay(ok and 1.45 or 1.2, function()
		if p and p.Parent then p:Destroy() end
	end)
end

local bannerJobKey = nil
settings._bannerToken = 0 -- UI14 (on settings: 200-local cap)
local function maybeCompletionBanner()
	local job = state.job
	if not job and settings._finishBannerUntil
		and os.clock() < settings._finishBannerUntil then
		return -- crew4: finish-pay banner owns the slot briefly
	end
	if not job then
		-- UI14: banner floated over the hub / next site until its
		-- delay ran out; job gone = banner gone.
		bannerJobKey = nil
		settings._bannerToken = settings._bannerToken + 1
		completeBanner.Visible = false
		return
	end
	local pct = tonumber(job.pct) or 0
	local key = tostring(job.id) .. ":" .. tostring(job.dirtTotal)
	if pct >= 100 and bannerJobKey ~= key then
		completeBanner.Text = "JOB 100% CLEAN!" -- crew4: finish banner reuses this label
		bannerJobKey = key
		settings._bannerToken = settings._bannerToken + 1
		local token = settings._bannerToken
		completeBanner.Visible = true
		completeBanner.TextTransparency = 0
		task.delay(2.6, function()
			if token ~= settings._bannerToken then return end -- UI14: newer banner owns it
			local ok = pcall(function()
				TweenService:Create(completeBanner, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
			end)
			task.wait(ok and 0.65 or 0)
			completeBanner.Visible = false
		end)
	elseif pct < 100 and bannerJobKey == key then
		bannerJobKey = nil
	end
end

----------------------------------------------------------------------
-- Prices: tolerate number, {price=n}, {cost=n}, {amount=n}
----------------------------------------------------------------------

local function priceOf(id)
	local p = state.prices and state.prices[id]
	if type(p) == "number" then return p end
	if type(p) == "table" then
		return tonumber(p.price or p.cost or p.amount)
	end
	return nil
end

local function nozzleDef(id)
	for _, d in ipairs(NOZZLES) do
		if d.id == id then return d end
	end
	return NOZZLES[1]
end

local function nozzleOwned(def)
	if not def.ownedKey then return true end
	return state.owned and state.owned[def.ownedKey] == true
end

----------------------------------------------------------------------
-- Tutorial (first run, this session; advances on real progress)
----------------------------------------------------------------------

tutorialJobFinished = false
local tutorialStep = 1
settings._tutStepAt = 0 -- UI14: dwell clock (on settings: 200-local cap)
local tutorialDone = false
local tutorialSprayed = false
local TUTORIAL = {
	"1. You start at the hub with 250 coins. First: SHOP (top right) -> Longer Hose (250) -- it buys right where you stand. Then TAKE A JOB (clipboard): QUICK JOBS (5-8 min) first, BIG PROJECTS (35-40 min) later. Picking one sends you to your own private job site. (Left rail: WORKERS hires crew, CAREER tracks rank + contracts.)",
	"2. Hold mouse (or SPRAY) and aim the reticle at dirt. Keep holding -- scrub it clean. Work zone by zone: the checklist (right) checks a zone off at 95%. Dark oil / rust barely moves with the starter fan -- wash mud and algae first, strip oil later with the Jet nozzle.",
	"3. Hold E (or tap) prompts on site: gates, furniture, ladders, return to hub. Tank low? Just stand by the parked truck, a hydrant, or a wall spigot - refill is automatic. Hold Shift to sprint. Nozzle buttons are bottom-center; the FOAM slot beside them unlocks with the Foam Cannon.",
	"4. Watch your tank (bottom left). Empty? Stand beside a hydrant or the parked truck -- it refills on its own. Wall spigots are always ON (green wheel) -- just stand beside one. Big houses take a few refills -- plan the walk.",
	"5. Need gear, or just a break? RETURN TO HUB button (or hold E at the job sign) any time -- progress is saved, TAKE A JOB shows your %. SHOP is hub-only. Trucks are parked decoration -- refill free beside one.",
	"6. Gold BONUS banner = customer request, extra pay. Daily/weekly contracts live in CAREER (left rail) and on the job card. FINISH unlocks at the card's % (QUICK 80%, BIG 70%); 100% = full pay. If co-op is on, CO-OP CREW invites a partner.",
}

local function refreshTutorial()
	-- WAVE3 once-only: dismissed (hints off, persisted) or already
	-- finished a job in a past session -> card never comes back.
	if settings.hints == false or (tonumber(state.jobsDone) or 0) > 0 then
		tutorialDone = true
	end
	if tutorialDone or tutorialStep > #TUTORIAL then
		tutPanel.Visible = false
		state._tutLine, state._tutActive = nil, false
		tutNext.Visible, tutClose.Visible = false, false
		if state._syncObjectiveSub then state._syncObjectiveSub() end
		if state._stackLayout then state._stackLayout() end
		return
	end
	-- Auto-advance on progress so it never nags about done things.
	-- UI14: resuming a saved 80% job cascaded 2->3->4->5->6 in ONE
	-- refresh (every threshold already passed), so steps 3-5
	-- (prompts/tank/return) were never readable. One advance per
	-- refresh, and each step dwells ~4s before auto-advancing
	-- (manual Next is never gated; step 1->2 stays instant).
	local tutDwell = os.clock() - settings._tutStepAt >= 4
	local tutFrom = tutorialStep
	if tutorialStep == 1 and state.job then tutorialStep = 2 end
	if tutorialStep == 2 and tutFrom == 2 and tutDwell and tutorialSprayed and state.job and (tonumber(state.job.pct) or 0) > 0 then
		tutorialStep = 3
	end
	local jobPctNow = state.job and (tonumber(state.job.pct) or 0) or 0
	if tutorialStep == 3 and tutFrom == 3 and tutDwell and state.job and jobPctNow >= 5 then
		tutorialStep = 4
	end
	if tutorialStep == 4 and tutFrom == 4 and tutDwell and state.job and jobPctNow >= 25 then
		tutorialStep = 5
	end
	if tutorialStep == 5 and tutFrom == 5 and tutDwell and state.job and jobPctNow >= finishPctOf(state.job) then
		tutorialStep = 6
	end
	if tutorialStep == 6 and tutorialJobFinished then
		tutorialDone = true
		tutPanel.Visible = false
		state._tutLine, state._tutActive = nil, false
		tutNext.Visible, tutClose.Visible = false, false
		if state._syncObjectiveSub then state._syncObjectiveSub() end
		if state._stackLayout then state._stackLayout() end
		showToast("Nice work -- back at the hub, tap TAKE A JOB for another.")
		return
	end
	if tutorialStep ~= tutFrom then settings._tutStepAt = os.clock() end
	tutPanel.Visible = false -- UI16 STEP line is in the objective card
	tutTitle.Text = "TUTORIAL  STEP " .. tutorialStep .. "/" .. #TUTORIAL .. "  " .. string.rep("●", tutorialStep) .. string.rep("○", #TUTORIAL - tutorialStep)
	local tutBody = TUTORIAL[tutorialStep] or ""
	-- CREW-PW-CLIENT: step 1 is the canonical first step, advancing
	-- buy -> take-a-job in place (it used to keep saying "buy the
	-- hose" after the buy until a job was taken). Step 6 names this
	-- job's actual finish/bonus thresholds, same words as the card.
	if tutorialStep == 1 then
		local fs = state._firstStep and state._firstStep() or nil
		if fs and fs.phase == "buy" then
			tutBody = "1. " .. fs.line .. "\nYou start at the hub with 250 coins; the hose buys right where you stand; your spray reach grows 28 -> 38 studs. QUICK JOBS (5-8 min) first, BIG PROJECTS (35-40 min) later. Picking one sends you to your own private job site."
		elseif fs and fs.phase == "job"
				and (tonumber(state.tiers and state.tiers.hose) or 0) >= 1 then
			tutBody = "1. " .. fs.line .. "\nHose reach is now " .. tostring(state.hoseRange or 38) .. " studs. Picking a QUICK job sends you to your own private job site; BIG PROJECTS (35-40 min) come later."
		elseif fs and fs.phase == "connecting" then
			tutBody = "1. " .. fs.line .. "\nWaiting for the server to send your coins and the shop prices."
		elseif fs then
			-- earn-it: hose NOT bought yet, do not claim longer reach
			tutBody = "1. " .. fs.line .. "\nPicking a QUICK job sends you to your own private job site; BIG PROJECTS (35-40 min) come later."
		end
	elseif tutorialStep == 6 and state.job then
		tutBody = tutBody .. "\nThis job: " .. state._finishLine(state.job)
			.. (state._bonusLine(state.job) and (", " .. state._bonusLine(state.job) .. " (Extras 80% clean = +15% pay)") or "")
			.. "; 100% = full pay."
	end
	tutBody = tutBody:gsub("Hold E", "Hold " .. (settings.promptKey or "E")):gsub("hold E", "hold " .. (settings.promptKey or "E"))
	tutText.Text = tutBody
	-- Size the card to the text: 14px font wraps at ~7.3px/char
	-- (conservative), 18px/line, + title + Next row. Landscape
	-- card is 400 wide (left column), portrait 360. Bottom-
	-- anchored, so a taller card grows up, never off-screen.
	local tutW = state._portrait and 360 or 400
	-- UI11: 145% a11y text in the 100%-sized card clipped step text
	local tutScale = clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
	local tutLines = math.max(2, math.ceil(#tutBody
		/ math.floor((tutW - 24) / (7.3 * tutScale))))
	local tutTextH = math.floor(tutLines * 18 * tutScale + 0.5)
	local tutH = 26 + tutTextH + 44
	tutText.Size = UDim2.fromOffset(tutW - 24, tutTextH)
	tutPanel.Size = UDim2.fromOffset(tutW, tutH)
	tutTitle.Size = UDim2.fromOffset(tutW - 96, 22)
	tutNext.Position = UDim2.fromOffset(312, 68) -- UI16 objective card
	tutClose.Position = UDim2.fromOffset(380, 68) -- UI16 objective card
	if state._stackLayout then state._stackLayout() end
	tutNext.Text = tutorialStep >= #TUTORIAL and "Got it" or "Next"
	-- UI16 short STEP line for the objective subline (full text
	-- stays in tutText for anyone re-enabling the card).
	local SHORT = {
		"Tutorial 1/6 · buys where you stand",
		"Tutorial 2/6 · hold LMB / SPRAY on dirt",
		"Tutorial 3/6 · hold E · refill at truck",
		"Tutorial 4/6 · tank refills by truck",
		"Tutorial 5/6 · hub return saves progress",
		"Tutorial 6/6 · BONUS = extra pay",
	}
	state._tutLine = (SHORT[tutorialStep] or ""):gsub("hold E", "hold " .. (settings.promptKey or "E"))
	state._tutActive = true
	tutNext.Visible, tutClose.Visible = true, true
	if state._syncObjectiveSub then state._syncObjectiveSub() end
end

connect(tutNext, "MouseButton1Click", function()
	tutorialStep = tutorialStep + 1
	settings._tutStepAt = os.clock()
	if tutorialStep > #TUTORIAL then tutorialDone = true end
	refreshTutorial()
end)
connect(tutClose, "MouseButton1Click", function()
	tutorialDone = true
	tutPanel.Visible = false
	state._tutLine, state._tutActive = nil, false
	tutNext.Visible, tutClose.Visible = false, false
	if state._syncObjectiveSub then state._syncObjectiveSub() end
	if state._stackLayout then state._stackLayout() end
	settings.hints = false -- WAVE3: dismiss persists (re-enable in SET)
	if settings.R3.pushSettings then settings.R3.pushSettings() end
end)

----------------------------------------------------------------------
-- HUD refresh
----------------------------------------------------------------------

local function wandEquipped()
	local char = player.Character
	if not char then return false, nil end
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") then
			local n = string.lower(child.Name)
			if string.find(n, "wand") or string.find(n, "spray")
				or string.find(n, "wash") or string.find(n, "pressure") then
				return true, child
			end
		end
	end
	-- Any tool at all counts (server may name it something else).
	local any = char:FindFirstChildWhichIsA("Tool")
	if any then return true, any end
	return false, nil
end

local function wandInBackpack()
	local backpack = player:FindFirstChild("Backpack")
	if not backpack then return nil end
	for _, child in ipairs(backpack:GetChildren()) do
		if child:IsA("Tool") then
			local n = string.lower(child.Name)
			if string.find(n, "wand") or string.find(n, "spray")
				or string.find(n, "wash") or string.find(n, "pressure") then
				return child
			end
		end
	end
	return backpack:FindFirstChildWhichIsA("Tool")
end

-- Hotbar wand slot tap: equip from backpack / unequip to backpack.
function state._toggleWand()
	if openPanel or state._workerEOpen
		or (state._coopUI and state._coopUI.open) then
		showToast("Close the open panel first (X or Escape).")
		return
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local equipped = wandEquipped()
	if equipped then
		pcall(function() hum:UnequipTools() end)
	else
		local tool = wandInBackpack()
		if tool then pcall(function() hum:EquipTool(tool) end)
		else showToast("No wand in your backpack -- spraying still works; it returns on respawn.") end
	end
	if refreshHUD then refreshHUD() end
end

----------------------------------------------------------------------
-- Zone checklist + bonus banner (v4). All fields guarded: old state
-- without zones/bonus/estPay/estMinutes renders exactly like v3.
----------------------------------------------------------------------

local zonesCollapsed = false
local zonePrevPct = {}       -- "jobId:zone" -> last pct (complete flash)
local zonePrevJobId = nil
local bonusSeenKey = nil     -- bonus whose done-check already showed
local bonusDismissedKey = nil
local bonusHideToken = 0
local milestoneJobId, milestonePrevPct = nil, nil -- 25/50/75/90 popups

connect(zonesToggle, "MouseButton1Click", function()
	zonesCollapsed = not zonesCollapsed
	if refreshHUD then refreshHUD() end
end)

-- Lays out header/rows/bonus/finish inside the card and sizes it.
-- Returns the valid zone list ({} when the server sent none).
local function refreshJobCardExtras(job)
	local zones = {}
	if job and type(job.zones) == "table" then
		for _, z in ipairs(job.zones) do
			if type(z) == "table" and #zones < #zoneRows then
				table.insert(zones, z)
			end
		end
	end

	if not job or tostring(job.id) ~= tostring(zonePrevJobId) then
		zonePrevPct = {}
		zonePrevJobId = job and job.id or nil
	end

	local cursor = 112 + (state._detailH or 36) -- just under jobDetail
	-- CREW-PW-UI8: short design height (phone landscape / 720p window)
	-- compacts zone rows 24->19 and the bonus banner 44->36 so the
	-- whole card (FINISH + Return) fits above the bottom edge.
	local zonePitch = (state._designH or 720) <= 760 and 19 or 24
	zonesToggle.Visible = job ~= nil and #zones > 0
	zonesToggle.Text = zonesCollapsed and "+" or "-"
	if state._zonesPlus then state._zonesPlus.Visible = zonesCollapsed end
	if #zones > 0 then
		local doneCount = 0
		for _, z in ipairs(zones) do
			if (tonumber(z.pct) or 0) >= 95 then doneCount = doneCount + 1 end
		end
		zoneHeader.Visible = true
		zoneHeader.Position = UDim2.fromOffset(12, cursor)
		zoneHeader.Text = "ZONES  " .. doneCount .. "/" .. #zones .. " done"
			.. (zonesCollapsed and "   (tap + to expand)" or "")
		zoneHeader.TextColor3 = doneCount == #zones and COL.green or COL.cyan
		cursor = cursor + 22
	else
		zoneHeader.Visible = false
	end

	for i, row in ipairs(zoneRows) do
		local z = zones[i]
		if z and not zonesCollapsed then
			local zpct = clamp(tonumber(z.pct) or 0, 0, 100)
			local zname = tostring(z.name or ("Zone " .. i))
			local left = tonumber(z.left)
			row.frame.Visible = true
			row.frame.Size = UDim2.fromOffset(276, zonePitch)
			row.frame.Position = UDim2.fromOffset(12, cursor + (i - 1) * zonePitch)
			row.zoneName = zname
			row.baseName = zname .. (left ~= nil and zpct < 95
				and ("  (" .. fmt(left) .. " left)") or "")
			row.name.Text = row.baseName
			row.name.TextColor3 = zpct >= 95 and COL.green or COL.text
			setBar(row.fill, zpct / 100)
			row.fill.BackgroundColor3 = zpct >= 95 and COL.green
				or (zpct >= 50 and COL.cyan or COL.amber)
			row.pct.Text = zpct >= 95 and "[OK] DONE" or string.format("%s%.1f%%", zpct >= 50 and "[~] " or "[ ] ", zpct) -- CREW-PW-UI10 exact tenth (79.6 read "80%" beside a locked FINISH); shape+text, never color-only
			row.pct.TextColor3 = zpct >= 95 and COL.green or COL.muted
			-- Brief flash the moment a zone crosses 95% (server Toast
			-- may also fire; this is the in-card confirmation).
			local key = tostring(job.id) .. ":" .. zname
			local prev = zonePrevPct[key]
			if prev ~= nil and prev < 95 and zpct >= 95 and not settings.reducedMotion then
				row.flashUntil = os.clock() + 2.5
				row.frame.BackgroundTransparency = 0.6
			end
			zonePrevPct[key] = zpct
		else
			row.frame.Visible = false
			row.zoneName = nil
			row.baseName = nil
			row.flashUntil = 0
			row.frame.BackgroundTransparency = 1
			-- Keep prev-pct fresh while collapsed so expanding later
			-- doesn't flash zones that finished ages ago.
			if z and job then
				zonePrevPct[tostring(job.id) .. ":" .. tostring(z.name or ("Zone " .. i))]
					= clamp(tonumber(z.pct) or 0, 0, 100)
			end
		end
	end
	if #zones > 0 and not zonesCollapsed then
		cursor = cursor + #zones * zonePitch
	end

	-- Bonus: gold while active; green check for ~4s once done, then
	-- it gets out of the way (even if the server keeps sending done).
	local bonus = job and type(job.bonus) == "table" and job.bonus or nil
	local bonusVisible = false
	if bonus and (bonus.active or bonus.done) and bonus.text ~= nil then
		local key = tostring(job.id) .. ":" .. tostring(bonus.text)
		if bonus.done then
			if bonusDismissedKey ~= key then
				bonusVisible = true
				bonusBanner.BackgroundColor3 = Color3.fromRGB(18, 74, 44)
				bonusText.TextColor3 = COL.green
				bonusText.Text = "✓ BONUS DONE (+15% pay): " .. tostring(bonus.text)
				if bonusSeenKey ~= key then
					bonusSeenKey = key
					bonusHideToken = bonusHideToken + 1
					local token = bonusHideToken
					task.delay(4, function()
						if token == bonusHideToken then
							bonusDismissedKey = key
							if refreshHUD then refreshHUD() end
						end
					end)
				end
			end
		else
			-- (Re)activated: a future done gets its check shown again.
			if bonusDismissedKey == key then
				bonusDismissedKey = nil
				bonusSeenKey = nil
			end
			bonusVisible = true
			bonusBanner.BackgroundColor3 = Color3.fromRGB(84, 62, 14)
			bonusText.TextColor3 = COL.gold
			bonusText.Text = "★ BONUS REQUEST: " .. tostring(bonus.text)
		end
	end
	bonusBanner.Visible = bonusVisible
	if bonusVisible then
		local bonusH = zonePitch < 24 and 36 or 44
		bonusBanner.Size = UDim2.fromOffset(276, bonusH)
		bonusText.Size = UDim2.fromOffset(252, bonusH)
		bonusBanner.Position = UDim2.fromOffset(12, cursor + 4)
		cursor = cursor + bonusH + 4
	end

	local finishY = cursor + 6
	finishBtn.Position = UDim2.fromOffset(12, finishY)
	if state._finishFoam then -- bloom rides the button's top edge
		state._finishFoam.Position = UDim2.fromOffset(224, finishY - 9)
	end
	-- CREW-B: no grey FINISH button when there is no job -- it only
	-- made the hub card taller (into the phone SPRAY button).
	finishBtn.Visible = job ~= nil
	-- Return-to-hub under FINISH, only while on a site (or location
	-- unknown with a job -- never strand the player without it).
	-- No job but still on site (just finished) keeps it too.
	local showLeave = atSite() or (state.location == nil and job ~= nil)
	leaveBtn.Visible = showLeave
	leaveBtn.Text = job and "Return to hub (progress saved)"
		or "Return to hub"
	local leaveY = job and (finishY + 50) or finishY
	if showLeave then
		leaveBtn.Position = UDim2.fromOffset(12, leaveY)
		jobCard.Size = UDim2.fromOffset(JOB_CARD_W, leaveY + 50)
	elseif job then
		jobCard.Size = UDim2.fromOffset(JOB_CARD_W, finishY + 54)
	else
		jobCard.Size = UDim2.fromOffset(JOB_CARD_W, finishY + 12)
	end
	return zones
end

function refreshHUD()
	local coins = state.coins or 0
	coinsLabel.Text = "Coins  " .. fmt(displayedCoins)
	levelLabel.Text = "Level " .. tostring(state.level or 1)
		.. (type(state.career) == "table" and state.career.rank
			and ("  ·  " .. tostring(state.career.rank)) or "")
	local xp, xpNext = state.xp or 0, state.xpNext or 0
	xpText.Text = fmt(xp) .. " / " .. fmt(xpNext) .. " XP"
	setBar(xpFill, xpNext > 0 and (xp / xpNext) or 1)
	-- CREW-A next goal: cheapest unowned shop item (fund last)
	do
		local best, bestName = nil, nil
		for _, item in ipairs(SHOP_ITEMS) do
			-- UI16: owned/maxed items can still carry a price in the
			-- payload; NEXT pointed at gear already in hand forever.
			local doneItem = (item.ownedKey and state.owned
					and state.owned[item.ownedKey] == true)
				or (item.tierKey and (tonumber(state.tiers
					and state.tiers[item.tierKey]) or 0)
					>= (item.maxTier or MAX_TIER))
			if item.id ~= "fund" and not doneItem then
				local p = priceOf(item.id)
				if p and (not best or p < best) then best, bestName = p, item.name end
			end
		end
		if not best then best, bestName = priceOf("fund"), "Crew Fund" end
		local fsGoal = state._firstStep and state._firstStep() or nil
		state._fsCache = fsGoal -- RenderStepped pulse reads this, no per-frame alloc
		local ngFrac = 0
		-- UI15: refreshHUD set NEXT TextSize raw (12/13) after
		-- applyA11y had scaled it, so the first-buy/next-goal line
		-- stayed 100% at the 145% setting forever.
		local ngScale = clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
		local function ngSize(base)
			if settings.R8 and settings.R8.baseText then
				settings.R8.baseText[state._nextGoal] = base
			end
			state._nextGoal.TextSize = math.floor(base * ngScale + 0.5)
		end
		if not gotFirstState or type(state.prices) ~= "table" then
			-- prices have not landed yet: "all maxed" here was a lie
			-- shown on every join until the first StateUpdate (and on
			-- the minimal fallback state, which carries no prices).
			-- UI11: same STEP 1 connecting words as every other surface.
			ngSize(12)
			state._nextGoal.Text = (fsGoal and fsGoal.phase == "connecting")
				and fsGoal.line or "NEXT: connecting..."
			ngFrac = 0
		elseif fsGoal then
			-- CREW-PW-CLIENT: before the first job the NEXT goal IS
			-- the canonical first step (cheapest-item logic pointed
			-- at Bigger Tank right after the hose buy, contradicting
			-- the objective's TAKE A JOB step).
			ngSize(12)
			state._nextGoal.Text = fsGoal.line
			-- UI14: earn-it (phase job, hose unbought) showed a full
			-- gold bar + lit chevrons = READY while still saving up.
			ngFrac = fsGoal.price
				and clamp(coins / math.max(fsGoal.price, 1), 0, 1)
				or (fsGoal.phase == "buy"
					and clamp(coins / math.max(priceOf("hose") or 250, 1), 0, 1) or 1)
		elseif best then
			ngSize(13)
			-- CREW2: SHOP only sells at the hub, so READY mid-job
			-- must not read as "buy it now" on site.
			state._nextGoal.Text = coins >= best
				and ("NEXT: " .. bestName .. " " .. fmt(best)
					.. (atSite() and " -- READY back at hub" or " -- READY in SHOP!"))
				or ("NEXT: " .. bestName .. "  " .. fmt(coins) .. "/" .. fmt(best))
			ngFrac = clamp(coins / best, 0, 1)
		else
			ngSize(13)
			state._nextGoal.Text = "NEXT: all gear maxed -- Crew Chief!"
			ngFrac = 1
		end
		setBar(state._nextGoalFill, ngFrac)
		state._objRewardHub = best and fmt(best) or ""
		-- CREW-PW-UI9 unique detail: the three spray chevrons beside
		-- NEXT light up one by one as your coins close on the goal
		-- (dim -> cyan -> gold when READY), so progress reads as
		-- spray pressure building, not only as a bar + numbers.
		if state._nextGoalChevs then
			for i, ch in ipairs(state._nextGoalChevs) do
				local lit = ngFrac >= i / 3
				ch.BackgroundColor3 = ngFrac >= 1 and COL.gold or COL.cyan
				ch.BackgroundTransparency = lit and 0 or 0.78
			end
		end
	end

	local tank, tankMax = state.tank or 0, state.tankMax or 0
	local tankFrac = tankMax > 0 and clamp(tank / tankMax, 0, 1) or 0
	-- Percent too: on a 30-min property "how many refills left" is
	-- the question, and a bare fraction of a big tank hides it.
	tankText.Text = fmt(tank) .. " / " .. fmt(tankMax)
		.. (tankMax > 0 and ("  " .. math.floor(tankFrac * 100 + 0.5) .. "%") or "")
	setBar(tankFill, tankFrac)
	if tank <= 0 and tankMax > 0 then
		tankHint.Text = "EMPTY -- stand by hydrant/truck/spigot"
		tankHint.TextColor3 = COL.red
		tankFill.BackgroundColor3 = COL.red
	elseif tankFrac < 0.2 then
		tankHint.Text = "Low water -- plan a refill stop"
		tankHint.TextColor3 = COL.amber
		tankFill.BackgroundColor3 = COL.amber
	elseif tankFrac < 0.4 then
		tankHint.Text = "Under half -- refill when passing"
		tankHint.TextColor3 = COL.muted
		tankFill.BackgroundColor3 = state.foamOn and COL.foam or COL.water
	else
		tankHint.Text = ""
		tankFill.BackgroundColor3 = state.foamOn and COL.foam or COL.water
	end

	-- Job card + objective
	local job = state.job
	jobCard.Visible = job ~= nil or atSite() -- UI16 no empty card at hub spawn
	local equipped = wandEquipped()
	local zones = refreshJobCardExtras(job)
	if job then
		local pct = clamp(tonumber(job.pct) or 0, 0, 100)
		-- Milestone popups: crossing (not resuming past) 25/50/75/90.
		if tostring(job.id) ~= tostring(milestoneJobId) then
			milestoneJobId, milestonePrevPct = job.id, pct
		elseif milestonePrevPct ~= nil then
			for _, mark in ipairs({ 10, 25, 50, 75, 90 }) do -- crew4: first payoff inside minute one
				if milestonePrevPct < mark and pct >= mark then
					settings.R3.play("success", "milestone")
					settings.gainPopup(mark .. "% CLEAN" .. (mark <= 10 and " -- keep going!" or "")
						.. ((tonumber(job.pct) or 0) >= finishPctOf(job)
							and ("  pay now ~" .. fmt(job.estPay or 0) .. " coins") or ""), COL.gold)
					if mark >= 90 then -- WAVE2 milestone celebration tuning
						settings.R3.confetti(popupHolder, function(holder, col, i)
							local piece = make("Frame", {
								BackgroundColor3 = col, BorderSizePixel = 0,
								Size = UDim2.fromOffset(8, 12),
								Position = UDim2.new(0.5, -200 + (i * 37) % 400, 0.18, -(i * 13) % 50),
								Rotation = (i * 47) % 180,
							}, holder)
							pcall(function()
								TweenService:Create(piece, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
									{ Position = piece.Position + UDim2.fromOffset((i % 5 - 2) * 26, 300),
										Rotation = piece.Rotation + 240, BackgroundTransparency = 1 }):Play()
							end)
							return piece
						end, { COL.cyan, COL.gold, COL.green, COL.teal })
					end
				end
			end
			milestonePrevPct = pct
		end
		-- round 3 clean streak: continuous spraying that keeps
		-- removing dirt earns streak popups (feedback, not pay)
		local R3 = settings.R3
		if R3.spraying and R3.lastPct ~= nil and pct > R3.lastPct then
			if not R3.streakStart then R3.streakStart, R3.streakMark = os.clock(), 0 end
			local held = os.clock() - R3.streakStart
			for _, mark in ipairs({ 8, 15, 30, 45, 60 }) do -- crew4: streak feedback at 8s
				if held >= mark and R3.streakMark < mark then
					R3.streakMark = mark
					settings.gainPopup("CLEAN STREAK +" .. mark .. "s", COL.green)
					settings.R3.play("success", "milestone")
				end
			end
		elseif not R3.spraying then
			R3.streakStart, R3.streakMark = nil, 0
		end
		R3.lastPct = pct
		local finishPct = finishPctOf(job)
		local quick = tierOf(job) == "quick"
		jobName.Text = tostring(job.name or "Job")
		local tierBits = { quick and "QUICK" or "BIG" }
		local tierEst = fmtMinutes(job.estMinutes)
		if tierEst then table.insert(tierBits, tierEst) end
		table.insert(tierBits, "finish " .. finishPct .. "%")
		local bonusAt = tonumber(job.bonusAtPct)
		if bonusAt then table.insert(tierBits, "bonus at " .. math.floor(bonusAt + 0.5) .. "%") end
		jobTier.Text = table.concat(tierBits, "  ·  ")
		jobTier.TextColor3 = quick and COL.teal or COL.gold
		jobPct.Text = string.format("%.1f%%", pct) -- UI10: 79.6% showed "80%" while FINISH said 1% to go
		jobPct.TextColor3 = pct >= 100 and COL.green or (pct >= finishPct and COL.gold or COL.cyan)
		setBar(jobFill, pct / 100)
		if state._dirtSpecks then
			for _, sp in ipairs(state._dirtSpecks) do
				sp.frame.Visible = sp.frac * 100 > pct
			end
		end
		if state._foamEdge then
			state._foamEdge.Visible = pct > 0 and pct < 100
			state._foamEdge.Position = UDim2.fromOffset(
				12 + 276 * pct / 100 - 6, 87)
		end
		local dirtStr = ""
		if job.dirtLeft ~= nil and job.dirtTotal ~= nil then
			dirtStr = "Dirt left: " .. fmt(job.dirtLeft) .. " / " .. fmt(job.dirtTotal)
		elseif job.dirtLeft ~= nil then
			dirtStr = "Dirt left: " .. fmt(job.dirtLeft)
		end
		-- estPay = what finishing right now would pay (if sent);
		-- pay = the 100% figure. Show both so quitting early on a
		-- long property is an informed call, not a guess.
		local payStr
		-- SWEEP-B pay/% honesty: headline pay is BASE pay. At 100%
		-- the tip (x1.25) and any earned Extras bonus (x1.15) pay
		-- on top, so "100%: <base>" understated full pay by ~25%.
		-- Below the finish gate there is no "pay now" -- name the
		-- gate figure instead. estPay (server) includes first-job /
		-- contract / weekly bonuses; say so when they are in it.
		local bonusDoneCard = type(job.bonus) == "table" and job.bonus.done == true
		local fullPay = math.floor((tonumber(job.pay) or 0) * 1.25
			* (bonusDoneCard and 1.15 or 1) + 0.5)
		local bonusCoins = type(job.estPayBreakdown) == "table"
			and tonumber(job.estPayBreakdown.bonusCoins) or 0
		if pct >= 100 then
			payStr = "Pay at 100% ~" .. fmt(tonumber(job.estPay) or fullPay)
				.. " coins (tip included)"
		elseif pct >= finishPct and tonumber(job.estPay) ~= nil then
			payStr = "Pay now ~" .. fmt(job.estPay) .. "  ·  100% ~" .. fmt(fullPay)
				.. " coins" .. (bonusCoins > 0
					and (" (pay-now incl. +" .. fmt(bonusCoins) .. " bonuses)") or "")
		else
			payStr = "Pay at " .. finishPct .. "% ~"
				.. fmt(math.floor((tonumber(job.pay) or 0) * finishPct / 100 + 0.5))
				.. "  ·  100% ~" .. fmt(fullPay) .. " coins (tip incl.)"
		end
		jobDetail.Text = payStr .. (dirtStr ~= "" and ("\n" .. dirtStr) or "")
		if state._finishTick then
			state._finishTick.Visible = true
			state._finishTick.Position = UDim2.fromOffset(
				12 + 276 * finishPct / 100 - 2, 86)
		end
		if state._finishFoam then
			state._finishFoam.Visible = pct >= finishPct
		end
		if pct >= finishPct then
			finishBtn.BackgroundColor3 = Color3.fromRGB(25, 150, 80)
			finishBtn.Text = pct >= 100 and "FINISH JOB -- FULL PAY!"
				or "FINISH JOB \u{2713} -- or spray to 100% for full pay"
		else
			finishBtn.BackgroundColor3 = COL.grey
			-- CREW2: name the gap, not just the gate -- "80%+" alone
			-- made players guess how much spraying was left.
			finishBtn.Text = state._finishLine(job) .. " \u{00b7} "
				.. math.max(1, math.ceil(finishPct - pct)) .. "% to go"
		end
	else
		jobName.Text = atSite() and "Job done" or "No active job"
		jobTier.Text = atSite() and "ON YOUR SITE"
			or "AT THE HUB  ·  QUICK 5-8 min  ·  BIG 35-40 min"
		jobTier.TextColor3 = COL.muted
		jobPct.Text = "--%"
		jobPct.TextColor3 = COL.muted
		setBar(jobFill, 0)
		if state._dirtSpecks then
			for _, sp in ipairs(state._dirtSpecks) do sp.frame.Visible = true end
		end
		if state._foamEdge then state._foamEdge.Visible = false end
		if state._finishTick then state._finishTick.Visible = false end
		if state._finishFoam then state._finishFoam.Visible = false end
		local contractLine = ""
		if type(state.contract) == "table" and state.contract.text then
			contractLine = "\n" .. tostring(state.contract.text)
				.. (state.contract.done and " -- DONE today"
					or (" (+" .. fmt(state.contract.reward or 0) .. ")"))
		end
		if type(state.weekly) == "table" and state.weekly.text and (tonumber(state.jobsDone) or 0) > 0 then -- round 7: weekly waits until after job 1
			contractLine ..= "\n" .. tostring(state.weekly.text) .. " "
				.. tostring(state.weekly.prog or 0) .. "/" .. tostring(state.weekly.goal or 0)
				.. (state.weekly.done and " -- DONE this week"
					or (" (+" .. fmt(state.weekly.reward or 0) .. ")"))
		end
		local fsCard = state._firstStep and state._firstStep() or nil
		jobDetail.Text = atSite()
			and "Head back to the hub for the\nshop and the next job."
			or (fsCard and fsCard.line
				or ("Quick jobs 5-8 min, big projects 35-40 min.\nTAKE A JOB (top right) -- we send you to your site." .. contractLine
						.. (type(state.career) == "table" and state.career.nextRank
							and ("\nRank: " .. tostring(state.career.rank) .. " -- "
								.. tostring(state.career.jobsToNext) .. " rank point(s) to "
								.. tostring(state.career.nextRank)) or "")))
		finishBtn.BackgroundColor3 = COL.grey
		finishBtn.Text = "FINISH JOB"
	end
	-- Size jobDetail to its lines (276px at 13px wraps ~40
	-- chars/line, 16px/line) and re-lay the card extras under it;
	-- then place the card top below the WorkerE objective card
	-- (landscape: full 140+128=268 -> top 284; compact with a job
	-- 140+76=216 -> top 232. Portrait objective at 276: 420/368),
	-- centred-ish on tall screens, clamped inside the bottom edge.
	do
		-- UI11: chars/line + line height follow the a11y text scale
		local dScale = clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
		local lines = 0
		for seg in string.gmatch(jobDetail.Text .. "\n", "([^\n]*)\n") do
			lines = lines + math.max(1, math.ceil(#seg / math.max(16, 40 / dScale)))
		end
		local detailH = math.floor(math.clamp(lines, 2, 6) * 16 * dScale + 0.5)
		if detailH ~= state._detailH then
			state._detailH = detailH
			jobDetail.Size = UDim2.fromOffset(276, detailH)
			refreshJobCardExtras(job)
		end
		local designH = state._designH or 720
		-- CREW-B: minTop rides topY (phone landscape topY~114 pushed
		-- the objective card under TAKE A JOB; portrait stack grew).
		-- Objective card: landscape topY+76 (compact 76 / full 128),
		-- portrait topY+218; job card sits 12-16 below it.
		local ty = state._topY or 64
		local minTop = state._portrait and (ty + 196) -- UI16 below objective card
			or (ty + 122) -- UI18 below 116-tall objective card
		local top = math.max(minTop, designH / 2 - 240)
		-- CREW-PW-UI8: floor is the objective card's bottom +6, not
		-- minTop -- on short screens the card rises those last units
		-- instead of pushing FINISH/Return off the bottom edge.
		local riseFloor = state._portrait and minTop or (ty + 114) -- UI18
		top = math.min(top, math.max(riseFloor, designH - 14 - jobCard.Size.Y.Offset))
		jobCard.Position = UDim2.new(1, -20, 0, top)
		-- Wand slot state (CREW-D: equipped = green + gold ring +
		-- check; backpack = wash-blue "tap to equip"; absent =
		-- readable slate silhouette, never a dark empty box)
		local wandSlot = state._hotbarSlots and state._hotbarSlots.wand
		if equipped then
			state._wandBtn.BackgroundColor3 = Color3.fromRGB(230, 250, 236)
			if wandSlot then state._wandBtn.Position = UDim2.new(wandSlot.basePos.X.Scale, wandSlot.basePos.X.Offset, wandSlot.basePos.Y.Scale, wandSlot.basePos.Y.Offset - 4) end -- CREW3 equipped lift
			state._wandBtn.Text = "Pressure\nWand ✓"
			if wandSlot then
				wandSlot.sub.Text = "IN HAND ✓"
				wandSlot.sub.TextColor3 = Color3.fromRGB(20, 140, 70)
				wandSlot.check.Visible = true
				if wandSlot.stroke then
					wandSlot.stroke.Color = COL.gold
					wandSlot.stroke.Thickness = 5
					wandSlot.stroke.Transparency = 0
				end
				for _, a in ipairs(wandSlot.art) do a.f.BackgroundColor3 = a.owned end
			end
		elseif wandInBackpack() then
			state._wandBtn.BackgroundColor3 = Color3.fromRGB(232, 246, 255)
			if wandSlot then state._wandBtn.Position = wandSlot.basePos end
			state._wandBtn.Text = "Pressure\nWand (tap)"
			if wandSlot then
				wandSlot.sub.Text = "TAP: EQUIP"
				wandSlot.sub.TextColor3 = state._orangeInk
				wandSlot.check.Visible = false
				if wandSlot.stroke then
					wandSlot.stroke.Color = COL.foam
					wandSlot.stroke.Thickness = 3
					wandSlot.stroke.Transparency = 0.15
				end
				for _, a in ipairs(wandSlot.art) do a.f.BackgroundColor3 = a.owned end
			end
		else
			state._wandBtn.BackgroundColor3 = Color3.fromRGB(238, 240, 238)
			if wandSlot then state._wandBtn.Position = wandSlot.basePos end
			state._wandBtn.Text = "Pressure\nWand"
			if wandSlot then
				wandSlot.sub.Text = "MISSING"
				wandSlot.sub.TextColor3 = state._ink
				wandSlot.check.Visible = false
				if wandSlot.stroke then
					wandSlot.stroke.Color = Color3.fromRGB(150, 175, 200)
					wandSlot.stroke.Thickness = 3
					wandSlot.stroke.Transparency = 0.2
				end
				for _, a in ipairs(wandSlot.art) do a.f.BackgroundColor3 = a.locked end
			end
		end
	end
	-- Shop button reads greyed on site (still opens to browse;
	-- buying is hub-only, enforced server-side too).
	-- round 7 co-op UI: pill/panel/popup/button, all inert when off
	if state._coopUI then state._coopUI.refresh() end
	state._prestigeBtn.Visible = type(state.prestige) == "table"
		and state.prestige.enabled == true and not state.job
	shopBtn.BackgroundColor3 = atSite() and Color3.fromRGB(96, 84, 70)
		or Color3.fromRGB(232, 132, 24) -- UI16
	shopBtn.TextColor3 = atSite() and COL.muted or COL.text

	-- Lagging zone, for the late-job objective ("where's the rest?").
	local worstZone, worstPct = nil, nil
	for _, z in ipairs(zones) do
		local zp = tonumber(z.pct) or 0
		if zp < 95 and (worstPct == nil or zp < worstPct) then
			worstZone, worstPct = tostring(z.name or "a zone"), zp
		end
	end

	if not remotesReady then
		-- UI11: canonical connecting line, not a second wording
		local fsPill = state._firstStep and state._firstStep() or nil
		objective.Text = fsPill and fsPill.line or "Connecting..."
	elseif type(state.coop) == "table" and state.coop.enabled and type(state.coop.invite) == "table" then
		objective.Text = "Co-op invite from " .. tostring(state.coop.invite.from) .. " -- ACCEPT or DECLINE in the popup"
	elseif not job and state._firstStep and state._firstStep() then
		-- UI11: wand-in-backpack used to outrank STEP 1 here while
		-- NEXT/tutorial/Wanda said buy/take-a-job. Buying needs no
		-- wand; equip guidance returns once the first step is done.
		objective.Text = state._firstStep().line
	elseif not equipped and wandInBackpack()
		-- UI14: equip guidance outranked FINISH-ready / 100% / the
		-- return-to-hub step -- none of those need the wand in hand.
		and not (job and (tonumber(job.pct) or 0) >= finishPctOf(job))
		and not (not job and atSite()) then
		objective.Text = "Equip your pressure wand (tap it in the hotbar if it is not in hand)"
	elseif not job and atSite() then
		objective.Text = "Job done -- Return to hub (button, right)"
	elseif not job and (function()
		for _, j in ipairs(state.jobs or {}) do
			if (savedPctOf(j) or 0) > 0 then return j end
		end
		return nil
	end)() then
		-- SWEEP-B: a saved site outranks the cheapest upgrade --
		-- rejoining/returning players were pointed at SHOP while
		-- their 60% house waited in TAKE A JOB (toast only, 2s).
		local savedRow = nil
		for _, j in ipairs(state.jobs or {}) do
			if (savedPctOf(j) or 0) > 0 then savedRow = j break end
		end
		objective.Text = string.format("Resume %s at %.1f%% -- TAKE A JOB, then RESUME SITE",
			tostring(savedRow.name or "your saved job"):gsub(" %- .*$", ""),
			savedPctOf(savedRow) or 0)
	elseif not job then
		-- Goal-directed hub objective (round 2 first-5 audit): a new
		-- player needs ONE next step, not a menu description.
		local cheapest, cheapestName = nil, nil
		for _, item in ipairs(SHOP_ITEMS) do
			local p = priceOf(item.id)
			-- UI16: same owned/maxed skip as NEXT (above)
			if (item.ownedKey and state.owned
					and state.owned[item.ownedKey] == true)
				or (item.tierKey and (tonumber(state.tiers
					and state.tiers[item.tierKey]) or 0)
					>= (item.maxTier or MAX_TIER)) then
				p = nil
			end
			-- WAVE3: Crew Fund is the endgame sink, not an upgrade --
			-- only point at it once real gear is maxed (cheapest nil).
			if p and item.id ~= "fund" and (not cheapest or p < cheapest) then
				cheapest, cheapestName = p, item.name
			end
		end
		if not cheapest and priceOf("fund") then
			cheapest, cheapestName = priceOf("fund"), "Crew Fund"
		end
		local fsObj = state._firstStep and state._firstStep() or nil
		if fsObj then
			-- CREW-PW-CLIENT: the canonical first step, identical
			-- words to tutorial/NEXT/Wanda/welcome; advances on buy.
			objective.Text = fsObj.line
		elseif cheapest and (tonumber(state.coins) or 0) >= cheapest then
			objective.Text = "You can afford " .. cheapestName .. " (" .. fmt(cheapest) .. ") -- SHOP at the hub, or TAKE A JOB for more work"
		elseif cheapest then
			objective.Text = "Next upgrade: " .. cheapestName .. " needs " .. fmt(cheapest - (tonumber(state.coins) or 0)) .. " more coins -- TAKE A JOB to earn"
		else
			objective.Text = "At the hub -- TAKE A JOB for a site, SHOP for gear"
		end
	elseif atHub() then
		objective.Text = "Progress saved -- TAKE A JOB to return to your site"
	elseif tank <= 0 and tankMax > 0
		and (tonumber(job.pct) or 0) < finishPctOf(job) then
		-- CREW2: tank-empty used to outrank finish-ready/100% here
		-- (WorkerE card already guarded this; the pill did not), and
		-- hydrant/truck refill is proximity, not a prompt.
		objective.Text = "Tank empty -- follow the trail to the parked truck (or stand by a hydrant / wall spigot)"
	elseif (tonumber(job.pct) or 0) >= 100 then
		objective.Text = "100% clean! Hit FINISH JOB for full pay"
	elseif (tonumber(job.pct) or 0) >= 85 and worstZone then
		-- SWEEP-B: at 85%+ the finish option vanished from the
		-- objective (only "hunt"), so FINISH read as not-ready.
		objective.Text = "Hunt the last dirt -- weakest zone: "
			.. string.format("%s %.1f%%", worstZone, worstPct)
			.. ((tonumber(job.pct) or 0) >= finishPctOf(job)
				and "; or FINISH now, spray to 100% for full pay" or "")
	elseif (tonumber(job.pct) or 0) >= finishPctOf(job) then
		objective.Text = state._finishLine(job) .. string.format(" -- you are at %.1f%%; FINISH, or spray to 100%% for full pay", tonumber(job.pct) or 0)
	else
		objective.Text = "Spray the dirt -- " .. state._finishLine(job) .. ", 100% = full pay (zones, right)"
	end

	-- Nozzle bar (CREW-D: selected = bright hue + thick gold ring
	-- + check disc; owned = own hue, blurb line; locked = slate
	-- tint of its hue, pale silhouette icon, padlock badge, gold
	-- coin price -- green when affordable. No dark empty slots.)
	for _, def in ipairs(NOZZLES) do
		local b = nozzleButtons[def.id]
		local slot = state._hotbarSlots and state._hotbarSlots[def.id]
		local owned = nozzleOwned(def)
		local selected = owned and state.nozzle == def.id
		b.TextColor3 = COL.text
		if slot then b.Position = UDim2.new(slot.basePos.X.Scale, slot.basePos.X.Offset, slot.basePos.Y.Scale, slot.basePos.Y.Offset + (selected and -4 or 0)) end -- CREW3 selected lift
		if not owned then
			local price = priceOf("nozzle_" .. def.id)
			b.BackgroundColor3 = slot and slot.lockBg or Color3.fromRGB(58, 82, 112)
			b.Text = def.key .. "  " .. def.name .. "\nLOCKED"
				.. (price and (" " .. fmt(price) .. " coins") or "")
			if slot then
				slot.name.TextColor3 = state._ink
				slot.sub.Text = price and (fmt(price) .. " coins") or "LOCKED"
				slot.sub.TextColor3 = (price and (tonumber(state.coins) or 0) >= price)
					and Color3.fromRGB(20, 140, 70) or state._orangeInk
				slot.lock.Visible = true
				slot.check.Visible = false
				if slot.stroke then
					slot.stroke.Color = Color3.fromRGB(150, 175, 200)
					slot.stroke.Thickness = 3
					slot.stroke.Transparency = 0.2
				end
				for _, a in ipairs(slot.art) do
					a.f.BackgroundColor3 = a.locked
					if a.stroke then a.stroke.Color = a.locked end
				end
			end
		else
			b.BackgroundColor3 = slot and (selected and slot.sel or slot.bg)
				or Color3.fromRGB(28, 130, 196)
			b.Text = def.key .. "  " .. def.name .. "\n" .. def.blurb
			if slot then
				slot.name.TextColor3 = selected and state._orangeInk or state._ink
				slot.sub.Text = def.blurb
slot.sub.TextColor3 = selected and state._orangeInk or state._tealInk
				slot.lock.Visible = false
				slot.check.Visible = selected
				if slot.stroke then
					slot.stroke.Color = selected and Color3.fromRGB(244, 140, 26) or slot.rim
					slot.stroke.Thickness = selected and 5 or 3
					slot.stroke.Transparency = selected and 0 or 0.15
				end
				for _, a in ipairs(slot.art) do
					a.f.BackgroundColor3 = a.owned
					if a.stroke then a.stroke.Color = a.owned end
				end
			end
		end
	end
	-- Foam slot: always on the bar. Locked = silhouette + price;
	-- owned OFF = wash-blue bubbles; ON = pale foam + gold ring.
	do
		local slot = state._hotbarSlots and state._hotbarSlots.foam
		local foamOwned = state.owned and state.owned.foam == true
		foamBtn.Visible = true
		if not foamOwned then
			local price = priceOf("foam")
			foamBtn.Text = "FOAM\nLOCKED" .. (price and (" " .. fmt(price)) or "")
			foamBtn.BackgroundColor3 = Color3.fromRGB(238, 240, 238)
			if slot then foamBtn.Position = slot.basePos end
			foamBtn.TextColor3 = COL.text
			if slot then
				slot.name.TextColor3 = state._ink
				slot.sub.Text = price and fmt(price) or "SHOP"
				slot.sub.TextColor3 = (price and (tonumber(state.coins) or 0) >= price)
					and Color3.fromRGB(20, 140, 70) or state._orangeInk
				slot.lock.Visible = true
				slot.check.Visible = false
				if slot.stroke then
					slot.stroke.Color = Color3.fromRGB(150, 175, 200)
					slot.stroke.Thickness = 3
					slot.stroke.Transparency = 0.2
				end
				for _, a in ipairs(slot.art) do
					a.f.BackgroundColor3 = a.locked
					if a.stroke then a.stroke.Color = a.locked end
				end
			end
		elseif state.foamOn then
			foamBtn.Text = "FOAM\nON"
			foamBtn.BackgroundColor3 = Color3.fromRGB(224, 244, 255)
			if slot then foamBtn.Position = UDim2.new(slot.basePos.X.Scale, slot.basePos.X.Offset, slot.basePos.Y.Scale, slot.basePos.Y.Offset - 4) end -- CREW3 foam-on lift
			foamBtn.TextColor3 = COL.dark
			if slot then
				slot.name.TextColor3 = Color3.fromRGB(16, 70, 110)
				slot.sub.Text = "ON ✓"
				slot.sub.TextColor3 = Color3.fromRGB(16, 110, 70)
				slot.lock.Visible = false
				slot.check.Visible = true
				if slot.stroke then
					slot.stroke.Color = COL.gold
					slot.stroke.Thickness = 5
					slot.stroke.Transparency = 0
				end
				for _, a in ipairs(slot.art) do
					-- bubbles go deep-water blue on the pale foam bg
					local c = Color3.fromRGB(28, 130, 196)
					a.f.BackgroundColor3 = c
					if a.stroke then a.stroke.Color = c end
				end
			end
		else
			foamBtn.Text = "FOAM\nOFF"
			foamBtn.BackgroundColor3 = Color3.fromRGB(232, 246, 255)
			if slot then foamBtn.Position = slot.basePos end
			foamBtn.TextColor3 = COL.text
			if slot then
				slot.name.TextColor3 = state._ink
				slot.sub.Text = "OFF"
				slot.sub.TextColor3 = state._tealInk
				slot.lock.Visible = false
				slot.check.Visible = false
				if slot.stroke then
					slot.stroke.Color = COL.foam
					slot.stroke.Thickness = 3
					slot.stroke.Transparency = 0.15
				end
				for _, a in ipairs(slot.art) do
					a.f.BackgroundColor3 = a.owned
					if a.stroke then a.stroke.Color = a.owned end
				end
			end
		end
	end
	-- Hotbar tank strip mirrors the tank panel (same colours/rules)
	if state._hotbarSlots and state._hotbarSlots.tankFill then
		local fill = state._hotbarSlots.tankFill
		fill.Size = UDim2.fromScale(tankFrac, 1)
		fill.BackgroundColor3 = (tank <= 0 and tankMax > 0) and COL.red
			or tankFrac < 0.2 and COL.amber
			or state.foamOn and COL.foam or COL.water
	end

	maybeCompletionBanner()
	if state._syncObjectiveSub then state._syncObjectiveSub() end -- UI16
	refreshTutorial()
end

----------------------------------------------------------------------
-- TAKE A JOB + shop lists (rebuilt when their inputs change)
----------------------------------------------------------------------

local jobsSignature, shopSignature = nil, nil

local function clearList(list)
	for _, c in ipairs(list:GetChildren()) do
		if not c:IsA("UIListLayout") then c:Destroy() end
	end
end

function rebuildJobs()
	local parts = { tostring(state.level), tostring(state.location), tostring(gotFirstState),
		tostring(state.coins), -- UI10: first-step hint flips buy/job at the hose price
		tostring(state.prices and state.prices.hose), -- UI10: connecting -> STEP 1
		tostring(state.jobsDone), -- CREW2: START HERE row clears on jobsDone
		state.job and tostring(state.job.id) or "-",
		-- pct only feeds the row at the hub (saved %); on site it
		-- rebuilt every row each % the crew cleaned, eating clicks
		state.job and atHub()
			and tostring(math.floor((tonumber(state.job.pct) or 0) * 10 + 0.5)) or "-", -- UI16: sig bucket rounds like the %.1f display (floor left 80.0 up at 80.09)
		tostring(state.tiers and state.tiers.hose), -- hint follows first-step phase
		-- UI12: BIG header capacity line/pips read bigSites
		state.bigSites and (tostring(state.bigSites.active) .. "/"
			.. tostring(state.bigSites.cap) .. "/"
			.. tostring(state.bigSites.queued)) or "-" }
	for _, j in ipairs(state.jobs or {}) do
		-- Cooldown bucketed to 10s in the signature: the server
		-- rebroadcasts it ticking down, and rebuilding every row
		-- each second would eat clicks. Display is "~" anyway.
		local cd = tonumber(j.cooldown) or 0
		table.insert(parts, table.concat({
			tostring(j.id), tostring(j.name), tostring(j.level),
			tostring(j.pay), tostring(j.locked), tostring(j.taken),
			tostring(math.ceil(cd / 10)),
			tostring(j.sizeLabel), tostring(j.estMinutes),
			tostring(j.tier), tostring(j.finishPct),
			tostring(j.bonusAtPct), -- UI13: gate line reads it, sig didn't
			tostring(savedPctOf(j)),
		}, ":"))
	end
	local sig = table.concat(parts, "|")
	if sig == jobsSignature then return end
	jobsSignature = sig
	-- CREW-PW-CLIENT: panel hint repeats the canonical first step
	-- while it applies (opening TAKE A JOB before buying the hose
	-- used to contradict every other surface).
	do
		local fsJobs = state._firstStep and state._firstStep() or nil
		jobsHint.Text = (state.job and atSite())
			and ("You're on " .. tostring(state.job.name or "a job"):gsub(" %- .*$", "")
				.. " -- FINISH it or RETURN TO HUB before taking another job.")
			or (fsJobs and (fsJobs.line:gsub("\n", " -- ")
			.. (fsJobs.phase == "buy" and ". Buy it first, then pick QUICK below."
				or fsJobs.phase == "job" and ". Pick a QUICK job below." or "."))
			or "Pick a job -- we send you to your own private site. QUICK (5-8 min) up top, BIG (35-40 min) below. Leaving saves progress.")
	end
	-- signature rebuilds (cooldown bucket, saved %) destroyed the
	-- rows and snapped a scrolled-to-BIG list back to the top
	local keepScroll = jobsList.CanvasPosition
	clearList(jobsList)

	if not state.jobs or #state.jobs == 0 then
		local l = label(jobsList, gotFirstState and "No jobs listed yet -- check back in a moment."
			or "Waiting for server... (asking again automatically)", UDim2.fromOffset(520, 44), nil, 16, COL.muted)
		l.LayoutOrder = 1
		return
	end

	-- v7: two sections, QUICK first then BIG. Taking a row travels
	-- you to your private site; a saved row resumes where you left. A tier with no jobs
	-- (removed server-side, or old state where everything is big)
	-- renders no header at all. Within a section: level gate, then
	-- shortest first, then pay. Copies sorted; state.jobs untouched.
	-- The list is a ScrollingFrame (AutomaticCanvasSize.Y), so
	-- 13 rows + 2 headers just scrolls inside the 470px panel.
	local sections = {
		{ tier = "quick", title = "QUICK JOBS  (5-8 min)",
			sub = "short jobs, your own site",
			bg = Color3.fromRGB(12, 96, 86), accent = COL.teal, jobs = {} },
		{ tier = "big", title = "BIG PROJECTS  (35-40 min)",
			sub = "whole properties, big payouts",
			bg = Color3.fromRGB(104, 78, 18), accent = COL.gold, jobs = {} },
	}
	for _, j in ipairs(state.jobs) do
		local bucket = tierOf(j) == "quick" and sections[1].jobs or sections[2].jobs
		table.insert(bucket, j)
	end
	for _, section in ipairs(sections) do
		table.sort(section.jobs, function(a, b)
			local la, lb = tonumber(a.level) or 1, tonumber(b.level) or 1
			if la ~= lb then return la < lb end
			local ma, mb = tonumber(a.estMinutes) or 999, tonumber(b.estMinutes) or 999
			if ma ~= mb then return ma < mb end
			return (tonumber(a.pay) or 0) < (tonumber(b.pay) or 0)
		end)
	end

	-- SWEEP-B: which row (if any) holds the one saved slot, so
	-- every OTHER row can warn before replacing it (the server
	-- warning only fired after teleporting to the new site).
	local savedSlotRow = nil
	for _, j in ipairs(state.jobs or {}) do
		if (savedPctOf(j) or 0) > 0 then savedSlotRow = j break end
	end
	local order = 0
	local startHereShown = false
	for _, section in ipairs(sections) do
		if #section.jobs > 0 then
			order = order + 1
			local header = panelFrame(jobsList, UDim2.fromOffset(524, 38), nil)
			header.Name = "Section_" .. section.tier
			header.LayoutOrder = order
			header.BackgroundColor3 = section.bg
			header.BackgroundTransparency = 0.05
			for _, c in ipairs(header:GetChildren()) do
				if c:IsA("UIStroke") then c.Color = section.accent end
			end
			local hTitle = label(header, section.title,
				UDim2.fromOffset(300, 38), UDim2.fromOffset(14, 0), 19, section.accent)
			hTitle.ZIndex = 12
			local hSub = label(header, section.sub,
				UDim2.fromOffset(260, 38), UDim2.fromOffset(250, 0), 13, COL.muted,
				Enum.TextXAlignment.Right)
			hSub.ZIndex = 12
			-- UI12 unique detail: BIG header wears the live site
			-- capacity as a roofline -- one little roof diamond per
			-- BIG site slot (gold = washing now, hollow = open),
			-- queue named in words when full. bigSites rode every
			-- StateUpdate and was displayed nowhere; a full server
			-- only explained itself after tapping a BIG row.
			if section.tier == "big" and type(state.bigSites) == "table" then
				local cap = math.floor(tonumber(state.bigSites.cap) or 0)
				local active = math.floor(tonumber(state.bigSites.active) or 0)
				local queued = math.floor(tonumber(state.bigSites.queued) or 0)
				if cap > 0 then
					hSub.Text = active >= cap
						and ("BIG sites FULL " .. active .. "/" .. cap
							.. (queued > 0 and (" -- " .. queued .. " in line, tap to queue")
								or " -- tap a BIG job to queue"))
						or ("whole properties, big payouts -- sites "
							.. active .. "/" .. cap .. " washing")
					hSub.TextColor3 = active >= cap and COL.amber or COL.muted
					local pips = math.min(cap, 8)
					for i = 1, pips do
						local roof = make("Frame", {
							Name = "BigSiteRoof" .. i, BorderSizePixel = 0,
							Size = UDim2.fromOffset(11, 11), Rotation = 45,
							Position = UDim2.fromOffset(510 - i * 17, 24),
							BackgroundColor3 = COL.gold,
							BackgroundTransparency = i <= active and 0.05 or 0.88,
							ZIndex = 12 }, header)
						corner(roof, 3)
						stroke(roof, COL.gold, 1.5)
					end
					hSub.Size = UDim2.fromOffset(260, 24)
					hSub.Position = UDim2.fromOffset(250, 0)
				end
			end

			for _, job in ipairs(section.jobs) do
				order = order + 1
				local quick = section.tier == "quick"
				local locked = job.locked == true
					or ((tonumber(job.level) or 1) > (tonumber(state.level) or 1))
				local active = state.job and tostring(state.job.id) == tostring(job.id)
				local savedPct = savedPctOf(job)
				-- Active but back at the hub = paused: the row is the
				-- way back to the site, not a dead "ACTIVE" label.
				local pausedHere = active and atHub()
				local taken = job.taken == true and not active
				local cooldown = tonumber(job.cooldown) or 0
				local cooling = cooldown > 0 and not active
				local unavailable = locked or (active and not pausedHere) or taken or cooling
				local row = panelFrame(jobsList, UDim2.fromOffset(524, 88), nil)
				row.LayoutOrder = order
				row.BackgroundColor3 = active and Color3.fromRGB(20, 70, 60)
					or ((savedPct or 0) > 0 and Color3.fromRGB(24, 58, 66) or COL.panelLight)
				local startHere = quick and not locked and not taken and not cooling
					and not active and not startHereShown
					and (tonumber(state.jobsDone) or 0) == 0
				if startHere then startHereShown = true end
				local title = label(row, (startHere and "START HERE: " or "")
					.. tostring(job.name or ("Job " .. tostring(job.id))),
					UDim2.fromOffset(350, 30), UDim2.fromOffset(14, 4), 19,
					startHere and COL.green or (locked and COL.grey or COL.text))
				title.ZIndex = 12
				-- Scale line: tier tag + size + time + pay, legible
				-- before committing. All newer fields guarded.
				local scaleBits = { quick and "QUICK" or "BIG" }
				if job.sizeLabel ~= nil and tostring(job.sizeLabel) ~= "" then
					table.insert(scaleBits, tostring(job.sizeLabel))
				end
				local estStr = fmtMinutes(job.estMinutes)
				if estStr then table.insert(scaleBits, estStr) end
				table.insert(scaleBits, fmt(job.pay or 0) .. " base coins")
				local sub = label(row, table.concat(scaleBits, "   ·   "),
					UDim2.fromOffset(356, 26), UDim2.fromOffset(14, 34), 14,
					locked and COL.grey or section.accent)
				sub.ZIndex = 12
				local gateBits = {}
				if not quick and (tonumber(state.jobsDone) or 0) == 0 and not locked then
					-- BIG trap: pay teaches louder than objective.
					table.insert(gateBits, "WARNING: ~35-40 min, starter gear = hard -- do a QUICK first")
				end
				if locked then
					table.insert(gateBits, "LOCKED Lv " .. tostring(job.level or 1))
				else
					table.insert(gateBits, "Lv " .. tostring(job.level or 1) .. "+")
				end
				local mins, pay = tonumber(job.estMinutes), tonumber(job.pay)
				if mins and mins > 0 and pay and pay > 0 then
					-- coins/min at the FINISH gate, not headline/est:
					-- finishing at 80% pays 80% of base.
					table.insert(gateBits, "~" .. fmt(pay * finishPctOf(job) / 100 / mins) .. " coins/min at finish")
				end
				table.insert(gateBits, "finish " .. finishPctOf(job) .. "%")
				if tonumber(job.bonusAtPct) then
					table.insert(gateBits, "bonus at " .. math.floor(job.bonusAtPct + 0.5) .. "%")
				end
				if savedPct ~= nil and savedPct > 0 and not (active and atSite()) then
					table.insert(gateBits, string.format("saved %.1f%% -- resume", savedPct))
				elseif active then
					table.insert(gateBits, atSite() and "on site" or "active")
				elseif taken then
					table.insert(gateBits, "taken")
				elseif savedSlotRow and tostring(savedSlotRow.id) ~= tostring(job.id)
					and not active then
					table.insert(gateBits, string.format(
						"cleaning this replaces saved %.1f%% on %s",
						savedPctOf(savedSlotRow) or 0,
						tostring(savedSlotRow.name or "saved job"):gsub(" %- .*$", "")))
				elseif cooling then
					table.insert(gateBits, cooldown >= 60
						and ("ready ~" .. math.ceil(cooldown / 60) .. " min")
						or ("ready ~" .. math.ceil(cooldown) .. "s"))
				end
				local gate = label(row, table.concat(gateBits, "   ·   "),
					UDim2.fromOffset(356, 24), UDim2.fromOffset(14, 60), 12, locked and COL.amber or COL.muted)
				gate.ZIndex = 12
				local takeText
				if pausedHere then
					takeText = "RETURN\nTO SITE"
				elseif active then
					takeText = "ON SITE"
				elseif locked then
					takeText = "LOCKED"
				elseif taken then
					takeText = "TAKEN"
				elseif cooling then
					takeText = "COOLDOWN"
				elseif savedPct ~= nil and savedPct > 0 then
					takeText = string.format("RESUME SITE\n%.1f%% saved", savedPct)
				else
					takeText = "GO TO\nJOB SITE"
				end
				local take = button(row, takeText,
					UDim2.fromOffset(132, 56), UDim2.fromOffset(378, 16),
					unavailable and COL.grey or Color3.fromRGB(20, 130, 85), 15)
				take.ZIndex = 12
				local jobId = job.id
				connect(take, "MouseButton1Click", function()
					-- UI16: double-tap fired TakeJob twice (two site
					-- builds / two 9s fail timers); BUY/FINISH/LEAVE
					-- all had guards, this row did not.
					if not locked and not taken and not cooling
						and os.clock() - (settings._takeAt or -9) < 2 then
						showToast("One sec -- your last tap is already loading.")
						return
					end
					if state.job and atSite() and not active then
						-- SWEEP-B: this row read GO TO JOB SITE but the
						-- server sent you back to your CURRENT site entry
						-- (roof/backyard position lost). Refuse here.
						showToast("Finish this job or RETURN TO HUB first -- one site at a time. Progress saves.")
						return
					end
					if locked then
						showToast("Reach level " .. tostring(job.level or "?") .. " to take that job.")
					elseif active and not pausedHere then
						settings._takeAt = os.clock()
						-- server sends us back to the site (never stranded)
						showToast("Sending you back to your site...")
						fire("TakeJob", jobId)
						closePanels()
					elseif taken then
						showToast("Someone else is on that job -- pick another.")
					elseif cooling then
						showToast("That property is resetting -- ready soon.")
					else
						settings._takeAt = os.clock()
						showToast("Building your site...")
						fire("TakeJob", jobId)
						closePanels()
						settings._takeSawSite = false
						task.delay(9, function()
							-- CREW-B: a paused OTHER job used to mask
							-- a failed take (state.job non-nil).
							-- CREW-PW-CLIENT: arriving then leaving
							-- inside 9s also read as "didn't load".
							if not settings._takeSawSite and not (state and state.job
								and tostring(state.job.id) == tostring(jobId)
								and atSite()) then
								showToast("Site didn't load -- tap TAKE A JOB and take it again. If it keeps failing, tell the crew chief.")
							end
						end)
					end
				end)
			end
		end
	end
	pcall(function() jobsList.CanvasPosition = keepScroll end)
	if settings.textScale ~= 1 and settings.R8 then settings.R8.applyA11y() end -- UI12
end

function rebuildShop()
	-- Server buys only within ShopBuyRadius (90) of ShopPos; mirror
	-- that here so a BUY button on a job site never looks live then gets
	-- rejected. nearShop is in the signature: the 5s state broadcast
	-- (or reopening SHOP) refreshes the buttons once you walk in.
	local nearShop = false
	do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root and type(state.shopPos) == "table"
			and tonumber(state.shopPos.x) and tonumber(state.shopPos.z) then
			local dx = root.Position.X - state.shopPos.x
			local dz = root.Position.Z - state.shopPos.z
			local dy = root.Position.Y - 4 -- server ShopPos.Y
			nearShop = (dx * dx + dy * dy + dz * dz) <= 90 * 90
		elseif not state.shopPos then
			nearShop = not atSite() -- old state: never lock the till
		end
	end
	local parts = { tostring(state.coins), tostring(state.location), tostring(state.fundLevel),
		tostring(state.jobsDone), state.job and tostring(state.job.id) or "-", -- UI12: STEP 1 hint phase
		tostring(state.hoseRange), -- UI10: hose row reach text
		tostring(nearShop), tostring(type(state.prices) == "table") } -- CREW-PW-UI8
	for _, item in ipairs(SHOP_ITEMS) do
		table.insert(parts, item.id .. "=" .. tostring(priceOf(item.id))
			.. ":" .. tostring(item.ownedKey and state.owned[item.ownedKey])
			.. ":" .. tostring(item.tierKey and state.tiers[item.tierKey]))
	end
	local sig = table.concat(parts, "|") .. tostring(gotFirstState)
	if sig == shopSignature then return end
	shopSignature = sig
	local keepScroll = shopList.CanvasPosition -- coin ticks rebuilt + unscrolled
	clearList(shopList)
	if not gotFirstState then
		local l = label(shopList, "Waiting for server... (asking again automatically)",
			UDim2.fromOffset(540, 44), nil, 16, COL.muted)
		l.LayoutOrder = 1
		return
	end
	-- Hub-only shop: on site the panel is a catalogue, not a till.
	-- CREW2: the first-buy line used to show forever, even after the
	-- hose was bought/maxed. Only say it while it's actually true.
	local hoseTier = tonumber(state.tiers and state.tiers.hose) or 0
	local fsShop = state._firstStep and state._firstStep() or nil
	-- UI11: earn-it (phase job, hose unbought) and buy-but-far-from-shop
	-- fell through to generic shop copy, so SHOP contradicted the
	-- STEP 1 line on the pill/NEXT/tutorial. Canonical line first,
	-- location detail after, in every phase.
	shopHint.Text = atSite()
		and "Shop is back at the hub -- return there to buy. Browsing is fine."
		or (fsShop
			and (fsShop.line:gsub("\n", " -- ") .. ". "
				.. (fsShop.phase == "buy" and nearShop
					and "BUY works right where you spawn."
					or fsShop.phase == "buy"
					and "Walk north to the Pressure Pro Shop (follow the SHOP marker) to buy."
					or fsShop.phase == "job" and hoseTier >= 1
					and ("Hose reach is now " .. tostring(state.hoseRange or 38) .. " studs.")
					or fsShop.phase == "job"
					and "Pick a QUICK job in TAKE A JOB to earn it."
					or ""))
			or (nearShop
				and "You're at the shop -- BUY works here. Your NEXT goal is in the objective card up top."
				or "Walk north to the Pressure Pro Shop (follow the SHOP marker) to buy -- browsing here is fine."))
	shopHint.TextColor3 = atSite() and COL.red or COL.amber

	for i, item in ipairs(SHOP_ITEMS) do
		local price = priceOf(item.id)
		local owned = item.ownedKey and state.owned and state.owned[item.ownedKey] == true
		local tier = item.tierKey and (tonumber(state.tiers[item.tierKey]) or 0) or nil
		local pricesIn = type(state.prices) == "table"
		local maxed = item.kind == "tier" and pricesIn
			and (tier or 0) >= (item.maxTier or MAX_TIER) -- CREW-PW-UI8: was price==nil (fallback state read MAXED)
		local afford = price == nil or (state.coins or 0) >= price
		local shopHere = nearShop and not atSite()

		local row = panelFrame(shopList, UDim2.fromOffset(564, 84), nil)
		row.LayoutOrder = i
		row.BackgroundColor3 = owned and Color3.fromRGB(20, 60, 55) or COL.panelLight

		local titleText = item.name
		if item.kind == "fund" then
			titleText = titleText .. "   (level " .. (tonumber(state.fundLevel) or 0) .. ")"
		end
		if item.kind == "tier" then
			local pips = ""
			for t = 1, (item.maxTier or MAX_TIER) do
				pips = pips .. (t <= tier and "●" or "○")
			end
			titleText = titleText .. "   " .. pips .. "  (tier " .. tier
				.. (maxed and ", MAX" or " -> " .. (tier + 1)) .. ")"
		end
		local title = label(row, titleText, UDim2.fromOffset(390, 28), UDim2.fromOffset(14, 4), 18, COL.text)
		title.ZIndex = 12
		-- CREW-PW-CLIENT: hose row names the actual reach change
		-- (was "FIRST BUY ... from the hydrant" forever, even at
		-- tier 2; reach is measured from you, ring shows it)
		local effectText = item.effect
		if item.id == "pressure" then
			-- SWEEP-B: hose row named its numbers; pressure/tank
			-- rows were vibes ("cleans faster"). Same principle.
			local mults = { [0] = 100, 112, 124, 136, 152 }
			local curM = mults[tier or 0] or 100
			local nxtM = mults[(tier or 0) + 1]
			effectText = nxtM and ("Spray power " .. curM .. "% -> " .. nxtM
				.. "% on every nozzle.") or ("Max spray power: " .. curM .. "%.")
		elseif item.id == "tank" then
			local caps = { [0] = 100, 160, 240, 360, 520 }
			local curC = caps[tier or 0] or 100
			local nxtC = caps[(tier or 0) + 1]
			effectText = nxtC and ("Tank " .. curC .. " -> " .. nxtC
				.. " water (refills free at truck/hydrant/spigot).")
				or ("Max tank: " .. curC .. " water.")
		elseif item.id == "hose" then
			local ranges = { [0] = 28, 38, 50, 65 }
			local cur = tonumber(state.hoseRange) or ranges[tier or 0] or 28
			local nxt = ranges[(tier or 0) + 1]
			effectText = nxt and ((tier or 0) == 0
				and ((fsShop and fsShop.phase == "buy" and "STEP 1 first buy: " or "First buy: ")
					.. "spray reach " .. cur .. " -> " .. nxt .. " studs.")
				or ("Spray reach " .. cur .. " -> " .. nxt .. " studs."))
				or ("Max reach: " .. cur .. " studs.")
		end
		local sub = label(row, effectText, UDim2.fromOffset(390, 44), UDim2.fromOffset(14, 32), 13, COL.muted)
		sub.TextYAlignment = Enum.TextYAlignment.Top
		sub.ZIndex = 12

		local buyText, buyColor
		if owned then
			buyText, buyColor = "OWNED", COL.grey
		elseif maxed then
			buyText, buyColor = "MAXED", COL.grey
		elseif price == nil then
			-- CREW-PW-UI9: prices table present but this item's
			-- price missing used to fall through to a bare live
			-- "BUY" with no price (click only toasted). No price,
			-- no BUY -- CONNECTING until the price lands.
			buyText, buyColor = "CONNECTING\n...", COL.grey
		elseif not shopHere and price ~= nil then
			buyText = fmt(price) .. " coins\n" .. (atSite() and "at the hub" or "walk to shop")
			buyColor = COL.grey
		elseif price ~= nil and afford then
			buyText = "BUY\n" .. fmt(price) .. " coins"
			buyColor = Color3.fromRGB(235, 150, 24)
		elseif price ~= nil then
			-- CREW2: unaffordable BUY names the shortfall on the button
			-- itself, not only in a toast after clicking it.
			buyText = "BUY " .. fmt(price) .. "\nneed "
				.. fmt(price - (state.coins or 0)) .. " more"
			buyColor = Color3.fromRGB(150, 64, 64)
		else
			buyText, buyColor = "CONNECTING\n...", COL.grey
		end
		local buy = button(row, buyText, UDim2.fromOffset(132, 58), UDim2.fromOffset(418, 13), buyColor, 15)
		buy.ZIndex = 12
		local itemId = item.id
		connect(buy, "MouseButton1Click", function()
			if owned then
				showToast("Already owned.")
			elseif maxed then
				showToast("Already at max tier.")
			elseif price == nil then
				showToast("Shop prices still connecting -- try again in a sec.")
			elseif atSite() or state.job then
				showToast("Shop is back at the hub -- finish or Return to hub to buy. Progress saves.")
			elseif not nearShop then
				showToast("Walk north to the Pressure Pro Shop (follow the SHOP marker), then BUY.")
			elseif (state.coins or 0) < price then
				showToast("Not enough coins -- need " .. fmt(price - (state.coins or 0)) .. " more. Finish more jobs.")
			else
				-- CREW-PW-UI9 double-buy guard: a fast double-tap
				-- fired BuyUpgrade twice before the StateUpdate
				-- rebuilt the row -- two tiers bought, one meant.
				settings._buyAt = settings._buyAt or {}
				if os.clock() - (settings._buyAt[itemId] or -9) < 1.2 then
					showToast("One sec -- that buy is still going through.")
					return
				end
				settings._buyAt[itemId] = os.clock()
				-- Server checks shop proximity; its Toast explains a refusal.
				fire("BuyUpgrade", itemId)
			end
		end)
	end
	pcall(function() shopList.CanvasPosition = keepScroll end)
	if settings.textScale ~= 1 and settings.R8 then settings.R8.applyA11y() end -- UI12
end

-- Settings rows --------------------------------------------------------
local settingsButtons = {}
-- CREW-PW-UI10: switch art is built once from the initial ON
-- text; toggling OFF changed the word but the knob stayed right
-- and green. Move/recolour the knob with the state.
function settings._syncSwitch(b, on)
	local knob = b and b:FindFirstChild("BtnHighlight_switch_knob")
	if not knob then return end
	local w = b.Size.X.Offset
	knob.Position = UDim2.fromOffset(on and (w - 26) or (w - 39), b.Size.Y.Offset / 2 - 8)
	knob.BackgroundColor3 = on and COL.green or Color3.fromRGB(255, 244, 214)
end
local function settingsRow(order, title, key)
	local row = panelFrame(settingsList, UDim2.fromOffset(384, 64), nil)
	row.LayoutOrder = order
	row.BackgroundColor3 = COL.panelLight
	local t = label(row, title, UDim2.fromOffset(240, 64), UDim2.fromOffset(14, 0), 17, COL.text)
	t.ZIndex = 12
	local b = button(row, "ON", UDim2.fromOffset(96, 44), UDim2.fromOffset(272, 10), COL.panel, 16)
	b.ZIndex = 12
	settingsButtons[key] = b
	connect(b, "MouseButton1Click", function()
		settings[key] = not settings[key]
		if settings.R8 then settings.R8.applyA11y() end
		b.Text = settings[key] and "ON" or "OFF"
		b.BackgroundColor3 = settings[key] and Color3.fromRGB(20, 130, 85) or COL.grey
		settings._syncSwitch(b, settings[key])
		settings.R3.pushSettings()
	end)
	b.BackgroundColor3 = Color3.fromRGB(20, 130, 85)
end
settingsRow(1, "Spray particles", "particles")
settingsRow(2, "Camera shake", "shake")
settingsRow(5, "Hint cards", "hints") -- WAVE3 accessibility parity
-- Jan 2: "Hose reach ring" row removed with the ring (setting still persisted, inert)
settingsRow(8, "Reduced motion/flash", "reducedMotion") -- round 8
settingsRow(9, "Colorblind labels", "colorblind") -- round 8
do -- WAVE4 detail LOD toggle (High/Balanced, persisted)
	local row = panelFrame(settingsList, UDim2.fromOffset(384, 64), nil)
	row.LayoutOrder = 6
	row.BackgroundColor3 = COL.panelLight
	local t = label(row, "Detail (distant decor)", UDim2.fromOffset(240, 64), UDim2.fromOffset(14, 0), 17, COL.text)
	t.ZIndex = 12
	local b = button(row, "HIGH", UDim2.fromOffset(110, 44), UDim2.fromOffset(258, 10), COL.panel, 16)
	b.ZIndex = 12
	settings.R3.detailBtn = b
	connect(b, "MouseButton1Click", function()
		settings.detail = settings.detail == "balanced" and "high" or "balanced"
		b.Text = string.upper(settings.detail)
		settings._syncSwitch(b, settings.detail == "high")
		settings.R3.pushSettings()
	end)
end
-- round 3: sound volume slider + mute (persisted via SetSettings)
function settings.R3.pushSettings()
	settings.R3.settingsDirty = true
	-- UI14: rapid toggles each spawned a 1.2s clear; the FIRST
	-- clear un-dirtied while the second push was still in flight,
	-- so the echo of toggle 1 overwrote toggle 2 in the UI.
	settings.R3._pushToken = (settings.R3._pushToken or 0) + 1
	local pushToken = settings.R3._pushToken
	fire("SetSettings", { volume = settings.volume, muted = settings.muted,
		particles = settings.particles, shake = settings.shake, hints = settings.hints,
		detail = settings.detail, textScale = settings.textScale,
		reducedMotion = settings.reducedMotion, colorblind = settings.colorblind,
		promptKey = settings.promptKey, hoseRing = settings.hoseRing }) -- UI12: see merge note
	task.delay(1.2, function()
		if settings.R3._pushToken == pushToken then
			settings.R3.settingsDirty = false
		end
	end)
end
do
	local row = panelFrame(settingsList, UDim2.fromOffset(384, 64), nil)
	row.LayoutOrder = 3
	row.BackgroundColor3 = COL.panelLight
	local t = label(row, "Sound volume", UDim2.fromOffset(150, 64), UDim2.fromOffset(14, 0), 17, COL.text)
	t.ZIndex = 12
	local track = button(row, "", UDim2.fromOffset(150, 22), UDim2.fromOffset(164, 21), COL.dark, 12)
	track.ZIndex = 12
	local fill = make("Frame", { BackgroundColor3 = COL.cyan, BorderSizePixel = 0,
		Size = UDim2.fromScale(settings.volume, 1), ZIndex = 13 }, track)
	corner(fill, 6)
	-- CREW-PW-UI10 unique detail: a water droplet thumb rides the
	-- volume fill's leading edge (this slider's own motif -- the
	-- tank tick-ring / foam line family, not a shared gloss).
	local volDrop = make("Frame", { Name = "VolumeDroplet",
		BackgroundColor3 = COL.water, BorderSizePixel = 0, Rotation = 45,
		Size = UDim2.fromOffset(13, 13), ZIndex = 14,
		Position = UDim2.new(settings.volume, -7, 0.5, -7) }, track)
	corner(volDrop, 5)
	settings.R3._volDrop = volDrop
	local pctLbl = label(row, "80%", UDim2.fromOffset(52, 64), UDim2.fromOffset(322, 0), 15, COL.muted)
	pctLbl.ZIndex = 12
	local muteBtn = button(settingsList, "MUTE: OFF", UDim2.fromOffset(384, 48), nil, COL.panelLight, 16)
	muteBtn.LayoutOrder = 4
	muteBtn.ZIndex = 12
	local dragging = false
	local function setVolumeFromX(x)
		local ok, frac = pcall(function()
			return clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		end)
		if not ok or frac == nil then return end
		settings.volume = frac
		settings.muted = false
		fill.Size = UDim2.fromScale(frac, 1)
		volDrop.Position = UDim2.new(frac, -7, 0.5, -7)
		pctLbl.Text = math.floor(frac * 100 + 0.5) .. "%"
		muteBtn.Text = "MUTE: OFF"
		settings.R3.applyVolume()
	end
	connect(track, "InputBegan", function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setVolumeFromX(input.Position.X)
		end
	end)
	connect(UserInputService, "InputChanged", function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			setVolumeFromX(input.Position.X)
		end
	end)
	connect(UserInputService, "InputEnded", function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			settings.R3.pushSettings()
		end
	end)
	connect(muteBtn, "MouseButton1Click", function()
		settings.muted = not settings.muted
		muteBtn.Text = settings.muted and "MUTE: ON" or "MUTE: OFF"
		muteBtn.BackgroundColor3 = settings.muted and Color3.fromRGB(150, 60, 54) or COL.panelLight
		settings.R3.applyVolume()
		settings.R3.pushSettings()
	end)
	function settings.R3.refreshSettingsUI()
		fill.Size = UDim2.fromScale(settings.volume, 1)
		volDrop.Position = UDim2.new(settings.volume, -7, 0.5, -7)
		pctLbl.Text = math.floor(settings.volume * 100 + 0.5) .. "%"
		muteBtn.Text = settings.muted and "MUTE: ON" or "MUTE: OFF"
		muteBtn.BackgroundColor3 = settings.muted and Color3.fromRGB(150, 60, 54) or COL.panelLight
		for key, b in pairs(settingsButtons) do
			b.Text = settings[key] and "ON" or "OFF"
			b.BackgroundColor3 = settings[key] and Color3.fromRGB(20, 130, 85) or COL.grey
			settings._syncSwitch(b, settings[key])
		end
		if settings.R3.detailBtn then
			settings.R3.detailBtn.Text = string.upper(settings.detail or "high")
			settings._syncSwitch(settings.R3.detailBtn, (settings.detail or "high") == "high")
		end
	end
end
local settingsNote = label(settingsList,
	"Controls: LEFT MOUSE hold + aim = spray (SPRAY button on touch). "
		.. "Hold E / tap = prompts. 1-4 nozzle, FOAM/TAKE A JOB/SHOP/RETURN "
		.. "are buttons, Shift sprint. M = WORKERS/CAREER panel, T = talk to Wanda. Trucks are parked decoration; refill free beside one.\n\n"
		.. "Hub + private sites: you start at the hub. TAKE A JOB (top "
		.. "right) is the only job list; picking one sends you to your own site -- nobody "
		.. "else's dirt, nobody waiting on you. Return to hub any time; "
		.. "progress is saved and TAKE A JOB shows your % to resume.\n\n"
		.. "TAKE A JOB mixes QUICK JOBS (5-8 min) and BIG PROJECTS "
		.. "(35-40 min); FINISH unlocks at 80% on QUICK / 70% on BIG, "
		.. "100% = full pay. BONUS request at 40% QUICK / 45% BIG; get "
		.. "Extras 80% clean for +15% pay. Zones check off at 95%. The "
		.. "reticle turns amber with an OUT OF HOSE tag when you aim "
		.. "past your hose reach. The SHOP only works at the hub. E / tap on site: "
		.. "gates, furniture, ladders. Trucks are parked decoration; refill is automatic standing beside one, a hydrant, or a wall spigot. Left rail: WORKERS = hire/manage crew, CAREER = rank, contracts + stats. Co-op (when enabled): CO-OP CREW button picks a hub player; invites pop up with ACCEPT/DECLINE.",
	UDim2.fromOffset(384, 470), nil, 14, COL.muted) -- UI10: 1155 chars needs ~28 lines; 372 clipped the last rows
	settings.R3._settingsNote = settingsNote -- UI14: applyA11y resizes it
settings.R3._settingsNoteBase = settingsNote.Text
	settingsNote.LayoutOrder = 12 -- round 8: a11y rows take 8-11
settingsNote.TextYAlignment = Enum.TextYAlignment.Top

-- CREW-B: an open SHOP/TAKE A JOB panel went stale -- walk into
-- the shop with SHOP open and BUY stayed grey "walk to shop" until
-- the next 5s broadcast; job cooldowns froze too. Signature guards
-- inside both rebuilds make this 1s check cheap.
task.spawn(function()
	while true do
		task.wait(1)
		if shopPanel.Visible then rebuildShop() end
		if jobsPanel.Visible then rebuildJobs() end
	end
end)
connect(jobsBtn, "MouseButton1Click", function()
	if not state.jobs or #state.jobs == 0 then settings._requestState() end
	rebuildJobs() showPanel(jobsPanel)
end)
-- crew4 NEXT JOB pull: after a finish, one tap straight into the
-- best available QUICK job (unlocked, not cooling/taken, prefer a
-- different site than the one just finished, best coins/min).
-- Shows for 15s at the hub; the full TAKE A JOB list is unchanged.
do
	local nextBtn = button(root, "NEXT JOB",
		UDim2.fromOffset(340, 64), UDim2.new(0.5, -170, 0.36, 0),
		Color3.fromRGB(20, 150, 85), 19)
	nextBtn.Name = "NextJobBtn"
	nextBtn.ZIndex = 30
	nextBtn.Visible = false
	local pickId, showToken = nil, 0
	local function pickNext(prevJobId)
		-- SWEEP-B: a saved site is the next job. Picking a fresh
		-- QUICK here would replace the saved slot once cleaning
		-- starts -- the one-tap button must never do that silently.
		for _, j in ipairs(state.jobs or {}) do
			local locked = j.locked == true
				or ((tonumber(j.level) or 1) > (tonumber(state.level) or 1))
			if not locked and (savedPctOf(j) or 0) > 0 then return j, true end
		end
		local best, bestScore = nil, -1
		for _, j in ipairs(state.jobs or {}) do
			local locked = j.locked == true
				or ((tonumber(j.level) or 1) > (tonumber(state.level) or 1))
			local cooling = (tonumber(j.cooldown) or 0) > 0
			if tierOf(j) == "quick" and not locked and not cooling
				and j.taken ~= true then
				local mins = math.max(tonumber(j.estMinutes) or 6, 1)
				-- rank by pay at the finish gate, like the rows
				local score = (tonumber(j.pay) or 0) * finishPctOf(j) / 100 / mins
				if tostring(j.id) == tostring(prevJobId) then
					score *= 0.55 -- variety: prefer a fresh site
				end
				if score > bestScore then best, bestScore = j, score end
			end
		end
		return best, false
	end
	function settings._hideNextJob()
		showToken += 1
		nextBtn.Visible = false
	end
	function settings._showNextJob(prevJobId)
		if state.job or atSite() then nextBtn.Visible = false return end
		local j, isResume = pickNext(prevJobId)
		if not j then nextBtn.Visible = false return end
		pickId = j.id
		showToken += 1
		local token = showToken
		if isResume then
			nextBtn.Text = string.format("RESUME: %s  ·  %.1f%% saved",
				tostring(j.name or "Saved job"):gsub(" %- .*$", ""),
				savedPctOf(j) or 0)
		else
			nextBtn.Text = "NEXT JOB: " .. tostring(j.name or "Quick job"):gsub(" %- .*$", "")
				.. "  ·  ~" .. fmt(math.floor((tonumber(j.pay) or 0)
					* finishPctOf(j) / 100 + 0.5)) .. " coins at finish"
		end
		nextBtn.Visible = true
		task.delay(20, function()
			if token == showToken then nextBtn.Visible = false end
		end)
	end
	connect(nextBtn, "MouseButton1Click", function()
		if openPanel or state._workerEOpen
			or (state._coopUI and state._coopUI.open) then
			nextBtn.Visible = false
			showToast("Close the open panel first (X or Escape).")
			return
		end
		if not pickId or state.job or atSite() then nextBtn.Visible = false return end
		if os.clock() - (settings._takeAt or -9) < 2 then
			showToast("One sec -- your last tap is already loading.")
			return
		end
		settings._takeAt = os.clock()
		nextBtn.Visible = false
		showToast("Building your site...")
		fire("TakeJob", pickId)
		closePanels()
		settings._takeSawSite = false
	end)
end
connect(shopBtn, "MouseButton1Click", function() rebuildShop() showPanel(shopPanel) end)
connect(settingsBtn, "MouseButton1Click", function() showPanel(settingsPanel) end)
connect(state._prestigeBtn, "MouseButton1Click", function()
	if openPanel or state._workerEOpen
		or (state._coopUI and state._coopUI.open) then
		showToast("Close the open panel first (X or Escape).")
		return
	end
	-- CREW-PW-UI10: one stray tap reset the level. Two-tap arm.
	-- UI13: 5s window (3s lapsed while reading the toast on phone).
	if os.clock() - (settings._prestigeArmAt or -9) > 5 then
		settings._prestigeArmAt = os.clock()
		state._prestigeBtn.Text = "SURE?"
		showToast("Prestige resets your level to 1 (gear + coins kept). Tap PRESTIGE again to confirm.", true) -- UI14: urgent like FIRE
		task.delay(5.1, function()
			if os.clock() - (settings._prestigeArmAt or -9) > 5 then
				state._prestigeBtn.Text = "PRESTIGE"
			end
		end)
		return
	end
	settings._prestigeArmAt = -9
	state._prestigeBtn.Text = "PRESTIGE"
	if not fire("Prestige") then showToast("Prestige is still connecting...") end
end)
state._closeCoop = function()
	local ui = state._coopUI
	if ui and ui.open then ui.open = false ui.refresh() end
end
connect(state._coopBtn, "MouseButton1Click", function()
	local ui = state._coopUI
	if not ui then return end
	ui.open = not ui.open
	if ui.open then
		-- one modal at a time, same rule as every other panel:
		-- co-op used to stack over SHOP/WORKERS and spray ran on
		-- behind it (no gate anywhere read ui.open).
		if state._stopSpraying then state._stopSpraying() end
		local keepCoop = state._closeCoop
		state._closeCoop = nil -- closePanels would close us too
		closePanels()
		state._closeCoop = keepCoop
	end
	ui.refresh()
end)
do
	local ui = state._coopUI
	connect(ui.close, "MouseButton1Click", function() ui.open = false ui.refresh() end)
	connect(ui.accept, "MouseButton1Click", function()
		if not fire("CoopRespond", true) then showToast("Co-op is still connecting...") end
	end)
	connect(ui.decline, "MouseButton1Click", function()
		if not fire("CoopRespond", false) then showToast("Co-op is still connecting...") end
	end)
	connect(ui.leave, "MouseButton1Click", function()
		if not fire("CoopLeave") then showToast("Co-op is still connecting...") end
		ui.open = false
	end)
	for i, row in ipairs(ui.rows) do
		connect(row, "MouseButton1Click", function()
			local roster = state.coop and type(state.coop.roster) == "table" and state.coop.roster or {}
			local r = roster[i]
			if not r then return end
			if r.status == "hub" then
				if not fire("CoopInvite", r.name) then showToast("Co-op is still connecting...") end
			elseif r.status == "site" then showToast(r.name .. " is already on a job.")
			elseif r.status == "pending" then showToast(r.name .. " already has an invite pending.")
			elseif r.status == "cooldown" then showToast(r.name .. " declined recently -- wait for the cooldown.")
			elseif r.status == "level" then showToast(r.name .. " needs Lv " .. tostring(r.note or "?") .. " for this job.")
			end
		end)
	end
end
connect(jobsClose, "MouseButton1Click", closePanels)
connect(shopClose, "MouseButton1Click", closePanels)
connect(settingsClose, "MouseButton1Click", closePanels)

local finishCooldownUntil = 0
connect(finishBtn, "MouseButton1Click", function()
	if openPanel or state._workerEOpen
		or (state._coopUI and state._coopUI.open) then
		showToast("Close the open panel first (X or Escape), then FINISH.")
		return
	end
	local job = state.job
	if not job then
		showToast("No active job -- tap TAKE A JOB (top right).")
		return
	end
	local pct = tonumber(job.pct) or 0
	local finishPct = finishPctOf(job)
	if pct < finishPct then
		showToast("Keep spraying -- " .. state._finishLine(job)
			.. string.format(" (now %.1f%%).", pct))
		return
	end
	if os.clock() < finishCooldownUntil then
		showToast("Finishing -- one sec.")
		return
	end
	finishCooldownUntil = os.clock() + 2
	fire("FinishJob")
end)

-- Return to hub (button + H key). Cooldown so a double-tap can't
-- fire LeaveJob twice while the server is moving us.
local leaveCooldownUntil = 0
local function requestLeave()
	if openPanel or state._workerEOpen
		or (state._coopUI and state._coopUI.open) then
		showToast("Close the open panel first (X or Escape), then Return to hub.")
		return
	end
	if atHub() then
		showToast("You are already at the hub.")
		return
	end
	if os.clock() < leaveCooldownUntil then
		showToast("Heading back -- one sec.")
		return
	end
	leaveCooldownUntil = os.clock() + 2
	if fire("LeaveJob") then
		closePanels()
	else
		showToast("Return is not available yet -- server still connecting.")
	end
end
connect(leaveBtn, "MouseButton1Click", requestLeave)

for _, def in ipairs(NOZZLES) do
	connect(nozzleButtons[def.id], "MouseButton1Click", function()
		if openPanel or state._workerEOpen
			or (state._coopUI and state._coopUI.open) then
			showToast("Close the open panel first (X or Escape).")
			return
		end
		if nozzleOwned(def) then
			fire("SetNozzle", def.id)
			state.nozzle = def.id -- optimistic; StateUpdate confirms
			refreshHUD()
		else
			showToast(def.name .. " nozzle is locked -- buy it in the SHOP.")
		end
	end)
end
connect(foamBtn, "MouseButton1Click", function()
	if openPanel or state._workerEOpen
		or (state._coopUI and state._coopUI.open) then
		showToast("Close the open panel first (X or Escape).")
		return
	end
	if state.owned and state.owned.foam then
		fire("ToggleFoam")
	else
		-- CREW-D: foam slot is always visible now; locked tap explains
		showToast("Foam Cannon is locked -- buy it in the SHOP.")
	end
end)

----------------------------------------------------------------------
-- Spray FX: a readable stream (translucent cylinder) + particle cone
-- from the nozzle tip to the hit point + splash at impact.
-- Everything here is client-local; it never replicates.
----------------------------------------------------------------------

local fxFolder = make("Folder", { Name = "PW_ClientFX" }, workspace)

local function fxPart(name)
	local p = make("Part", {
		Name = name,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
	}, fxFolder)
	return p
end

-- Water lifetimes cut 35% (x0.65) across stream/splash/mist/bubbles:
-- fewer particles alive at once, less lingering haze. Stream speed
-- scales up by 1/0.65 in drawRig so the jet still reaches the hit
-- point (same travel distance, shorter-lived particles); the solid
-- beam cylinder is unchanged, so the stream still reads continuous.
local function makeEmitter(parent, rate, spread)
	local e = make("ParticleEmitter", {
		Rate = rate,
		Enabled = false,
		Lifetime = NumberRange.new(0.16, 0.26), -- was 0.25-0.4
		Speed = NumberRange.new(30, 40),
		SpreadAngle = Vector2.new(spread, spread),
		EmissionDirection = Enum.NormalId.Front,
		LightEmission = 0.12, -- Jan 2: was 0.35 (glowing neon stream)
		Drag = 0.5,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.28),
			NumberSequenceKeypoint.new(1, 0.55),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 0.9),
		}),
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, COL.water),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 244, 250)),
		}),
	}, parent)
	return e
end

-- One reusable stream rig (beam + emitter + splash). Local player gets
-- one; other players share a small pool driven by SprayFX.
local function makeStreamRig()
	local beam = fxPart("StreamBeam")
	beam.Shape = Enum.PartType.Cylinder
	beam.Material = Enum.Material.SmoothPlastic
	beam.Color = COL.water
	beam.Transparency = 0.68 -- soft water core, particles carry it (was 0.55 solid cyan)
	-- crew4: two more segments so the stream TAPERS -- tight at
	-- the nozzle, flaring as it travels (a uniform cylinder read
	-- as a plastic rod). Segments fade as they widen.
	local beam2 = fxPart("StreamBeamMid")
	beam2.Shape = Enum.PartType.Cylinder
	beam2.Material = Enum.Material.SmoothPlastic
	beam2.Color = COL.water
	beam2.Transparency = 1
	local beam3 = fxPart("StreamBeamFlare")
	beam3.Shape = Enum.PartType.Cylinder
	beam3.Material = Enum.Material.SmoothPlastic
	beam3.Color = COL.water
	beam3.Transparency = 1
	local emitterPart = fxPart("StreamEmitter")
	local emitter = makeEmitter(emitterPart, 190, 14)
	local splashPart = fxPart("Splash")
	local splash = makeEmitter(splashPart, 0, 55)
	splash.Speed = NumberRange.new(4, 10)
	splash.Lifetime = NumberRange.new(0.16, 0.36) -- was 0.25-0.55 (x0.65)
	splash.Acceleration = Vector3.new(0, -28, 0)
	splash.EmissionDirection = Enum.NormalId.Front -- crew4: rebound off the surface (rig orients splashPart)
	splash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 0.4),
	})
	-- v9: slow mist cloud at impact + foam bubbles that cling and pop
	local mist = makeEmitter(splashPart, 0, 80)
	mist.Speed = NumberRange.new(1.2, 3.2)
	mist.Lifetime = NumberRange.new(0.36, 0.65) -- was 0.55-1.0 (x0.65)
	mist.Acceleration = Vector3.new(0, 1.6, 0)
	mist.EmissionDirection = Enum.NormalId.Front -- crew4: rebound
	mist.LightEmission = 0.05
	mist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.7),
		NumberSequenceKeypoint.new(1, 2.1),
	})
	mist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	local bubbles = makeEmitter(splashPart, 0, 65)
	bubbles.Speed = NumberRange.new(1.5, 4.5)
	bubbles.Lifetime = NumberRange.new(0.46, 0.98) -- was 0.7-1.5 (x0.65)
	bubbles.Acceleration = Vector3.new(0, -6, 0)
	bubbles.EmissionDirection = Enum.NormalId.Front -- crew4: rebound
	bubbles.LightEmission = 0.08
	bubbles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(0.6, 0.62),
		NumberSequenceKeypoint.new(1, 0.18),
	})
	bubbles.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	bubbles.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(252, 253, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(214, 236, 250)),
	})
	return {
		beam = beam, beam2 = beam2, beam3 = beam3,
		emitterPart = emitterPart, emitter = emitter,
		splashPart = splashPart, splash = splash, mist = mist, bubbles = bubbles,
		active = false, expires = 0, target = nil, owner = nil, nozzleId = "fan",
	}
end

local localRig = makeStreamRig()
local otherRigs = {}
for _ = 1, 8 do
	table.insert(otherRigs, makeStreamRig())
end

-- v9 wet sheen: pooled translucent discs laid on the washed surface
-- plane. crew4: ~3.2s linger (was ~7s of hard-edged discs reading
-- as blobs), subtler and smaller -- a wet flash that dries.
local WET = { pool = {}, next = 1 }
for _ = 1, 56 do
	local d = fxPart("WetSheen")
	d.Shape = Enum.PartType.Cylinder
	d.Material = Enum.Material.SmoothPlastic
	d.Color = Color3.fromRGB(96, 128, 150)
	d.Reflectance = 0.55
	d.Transparency = 1
	table.insert(WET.pool, { part = d, born = -99 })
end
function WET.spawn(rec, du, dv, radius, foam)
	if not settings.particles then return end
	local slot = WET.pool[WET.next]
	WET.next = WET.next % #WET.pool + 1
	local pos = rec.center + rec.right * du + rec.upv * dv + rec.normal * 0.02 -- crew4: tight to surface
	local dia = math.max(radius * 1.7, 1.0)
	slot.part.Size = Vector3.new(0.07, dia, dia)
	slot.part.CFrame = CFrame.lookAt(pos, pos + rec.normal) * CFrame.Angles(0, math.rad(90), 0)
	slot.part.Color = foam and Color3.fromRGB(238, 246, 252) or Color3.fromRGB(96, 128, 150)
	slot.part.Transparency = foam and 0.55 or 0.72
	slot.born = os.clock()
	slot.foam = foam
end
function WET.update(now)
	for _, slot in ipairs(WET.pool) do
		local age = now - slot.born
		if age < 3.2 then
			local base = slot.foam and 0.55 or 0.72
			slot.part.Transparency = base + (1 - base) * (age / 3.2) ^ 1.6
		elseif slot.part.Transparency < 1 then
			slot.part.Transparency = 1
		end
	end
end

function WET.clear()
	for _, slot in ipairs(WET.pool) do slot.born = -99 slot.part.Transparency = 1 end
end

-- Jan 2 (Bobby): the dashed hose-reach ring around the player is
-- REMOVED -- a big segmented circle on the lawn read confusing/
-- gamey ("what is it?"). Reach feedback is now only the reticle
-- colour + the near-limit hose tag at the aim point. settings.
-- hoseRing still round-trips in SetSettings (server compat, no
-- contract change) but drives nothing; its SETTINGS row is gone.
state._updateHoseRing = function() end

local function hideRig(rig)
	rig.active = false
	rig.beam.Transparency = 1
	if rig.beam2 then rig.beam2.Transparency = 1 end
	if rig.beam3 then rig.beam3.Transparency = 1 end
	rig.emitter.Enabled = false
end

local function drawRig(rig, fromPos, toPos, nozzleId, foam, sputter)
	local def = nozzleDef(nozzleId)
	local delta = toPos - fromPos
	local dist = delta.Magnitude
	if dist < 0.1 then
		hideRig(rig)
		return
	end
	rig.active = true
	-- Beam: cylinder axis is X, so lookAt then roll 90 degrees.
	-- crew4 taper: three overlapping segments, thin+solid at the
	-- nozzle to wide+faint at impact; fan/surface flare most,
	-- jet stays a tight lance. Overlap hides the joints.
	local thick = def.thickness * (foam and 1.35 or 1)
	local flare = (nozzleId == "jet" and 1.5)
		or (nozzleId == "surface" and 3.4)
		or (nozzleId == "turbo" and 2.4) or 2.8
	local beamCol = foam and COL.foam or COL.water
	local segs = {
		{ part = rig.beam, t0 = 0, t1 = 0.45, w = 0.72, tr = sputter and 0.88 or 0.62 },
		{ part = rig.beam2, t0 = 0.38, t1 = 0.78, w = 0.72 + (flare - 0.72) * 0.45, tr = sputter and 0.92 or 0.74 },
		{ part = rig.beam3, t0 = 0.70, t1 = 1.0, w = flare, tr = sputter and 0.95 or 0.84 },
	}
	for _, sg in ipairs(segs) do
		if sg.part then
			local a = fromPos + delta * sg.t0
			local b = fromPos + delta * sg.t1
			local segLen = math.max((b - a).Magnitude, 0.05)
			sg.part.Size = Vector3.new(segLen, thick * sg.w, thick * sg.w)
			sg.part.CFrame = CFrame.lookAt(a + (b - a) * 0.5, b)
				* CFrame.Angles(0, math.rad(90), 0)
			sg.part.Color = beamCol
			sg.part.Transparency = sg.tr
		end
	end

	rig.emitterPart.CFrame = CFrame.lookAt(fromPos, toPos)
	rig.emitter.Rate = sputter and 25 or def.rate
	rig.emitter.SpreadAngle = Vector2.new(def.spread, def.spread)
	-- x0.65 lifetime, speed /0.65 (2.6->4.0, caps 25/110->38/170):
	-- speed*life (travel distance) is unchanged at every range, so
	-- particles still reach the splash point, they just live 35%
	-- less long (and ~35% fewer are alive at any moment).
	local speed = clamp(dist * 4.0, 38, 170)
	rig.emitter.Speed = NumberRange.new(speed * 0.85, speed * 1.1)
	local life = clamp(dist / speed, 0.08, 0.39) -- was clamp(..., 0.12, 0.6)
	rig.emitter.Lifetime = NumberRange.new(life * 0.8, life * 1.05)
	rig.emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, foam and COL.foam or COL.water),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(235, 246, 251)),
	})
	rig.emitter.Enabled = settings.particles

	-- crew4: orient the splash rig so droplets/mist/foam rebound
	-- back off the surface (toward the nozzle, lifted) instead of
	-- spraying straight up off walls. On flat ground the rebound
	-- is mostly up, as before.
	rig.splashPart.CFrame = CFrame.lookAt(toPos,
		fromPos + Vector3.new(0, dist * 0.45, 0))
	if settings.particles and not sputter then
		rig.splash.Color = rig.emitter.Color
		-- impact feedback scales with nozzle character: jet kicks
		-- droplets, fan/surface throw mist, foam clings.
		local dropN = nozzleId == "jet" and 10 or 7
		local mistN = (nozzleId == "fan" or nozzleId == "surface") and 3 or 2
		pcall(function() rig.splash:Emit(foam and 6 or dropN) end)
		if rig.mist then pcall(function() rig.mist:Emit(foam and 1 or mistN) end) end
		if foam and rig.bubbles then pcall(function() rig.bubbles:Emit(9) end) end
	end
end

-- Nozzle tip for any character: Tool > Handle > Nozzle/Tip/Muzzle
-- attachment, else Handle front, else in front of the root part.
local function nozzleTip(character)
	if not character then return nil end
	-- Generated hero gun (local player only): stream starts at the
	-- hero model's nozzle tip, wherever the aim pose put it.
	if character == player.Character and state._heroGunTipPos then
		local heroTip = state._heroGunTipPos()
		if heroTip then return heroTip end
	end
	local tool = nil
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then tool = child break end
	end
	if tool then
		local handle = tool:FindFirstChild("Handle")
		if handle then
			-- Bobby 2026-12-31: water must come FROM the nozzle.
			-- Server puts a NozzleTip attachment exactly at the
			-- nozzle face; stream beam + emitter both start there.
			for _, name in ipairs({ "NozzleTip", "Nozzle", "Tip", "Muzzle" }) do
				local att = handle:FindFirstChild(name, true)
				if att and att:IsA("Attachment") then
					return att.WorldPosition
				end
			end
			-- fallback only for a foreign tool: gun-local tip spot,
			-- NOT handle+LookVector*1.4 (that was inside the barrel)
			return handle.CFrame * Vector3.new(0, 1.25, -5.3)
		end
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp then
		return hrp.Position + hrp.CFrame.LookVector * 1.6 + Vector3.new(0, 0.4, 0)
	end
	local head = character:FindFirstChild("Head")
	if head then return head.Position end
	return nil
end

-- Live hose gun->backpack tank (client-local segments, sagging
-- catenary; local player + up to 4 others). Origin/visual only.
do
	local hoses = {}
	local function hoseRig(char)
		local rig = hoses[char]
		if rig then return rig end
		local n = 0
		for _ in pairs(hoses) do n += 1 end
		if n >= 5 then return nil end
		rig = { segs = {}, seen = 0 }
		for i = 1, 9 do
			local seg = fxPart("HoseSeg")
			seg.Shape = Enum.PartType.Cylinder
			seg.Material = Enum.Material.Rubber
			seg.Color = Color3.fromRGB(36, 92, 140)
			seg.Transparency = 0
			rig.segs[i] = seg
		end
		hoses[char] = rig
		return rig
	end
	local function attPos(char, name)
		-- Hero gun hose inlet (rear connector) beats the part-built
		-- grip-base inlet for the local player when the hero is held.
		if name == "HoseInlet" and char == player.Character
			and state._heroGunInletPos then
			local heroInlet = state._heroGunInletPos()
			if heroInlet then return heroInlet end
		end
		for _, d in ipairs(char:GetDescendants()) do
			if d.Name == name and d:IsA("Attachment") then return d.WorldPosition end
		end
		return nil
	end
	function state._updateHoses()
		local now = os.clock()
		for _, p in ipairs(Players:GetPlayers()) do
			local char = p.Character
			local inlet = char and attPos(char, "HoseInlet")
			local port = char and attPos(char, "TankPort")
			if char and inlet and port then
				local rig = hoseRig(char)
				if rig then
					rig.seen = now
					local dist = (port - inlet).Magnitude
					local sag = clamp(dist * 0.32, 0.5, 2.2)
					local prev = inlet
					for i = 1, 9 do
						local t = i / 9
						local pt = inlet:Lerp(port, t)
							- Vector3.new(0, sag * 4 * t * (1 - t), 0)
						local seg = rig.segs[i]
						local delta = pt - prev
						seg.Size = Vector3.new(delta.Magnitude + 0.12, 0.3, 0.3)
						seg.CFrame = CFrame.lookAt(prev + delta * 0.5, pt)
							* CFrame.Angles(0, math.rad(90), 0)
						seg.Transparency = 0
						prev = pt
					end
				end
			end
		end
		for char, rig in pairs(hoses) do
			if now - rig.seen > 0.25 then
				for _, seg in ipairs(rig.segs) do seg.Transparency = 1 end
			end
			if now - rig.seen > 10 then -- respawned/left: free the rig
				for _, seg in ipairs(rig.segs) do seg:Destroy() end
				hoses[char] = nil
			end
		end
	end
end

-- Other players' spray (server relays via SprayFX).
function onOtherSpray(otherPlayer, hitPos, nozzleId)
	if not otherPlayer or otherPlayer == player then return end
	if typeof(hitPos) ~= "Vector3" then return end
	local rig = nil
	for _, r in ipairs(otherRigs) do
		if r.owner == otherPlayer then rig = r break end
	end
	if not rig then
		for _, r in ipairs(otherRigs) do
			if not r.active or os.clock() > r.expires then rig = r break end
		end
	end
	if not rig then rig = otherRigs[1] end
	rig.owner = otherPlayer
	rig.target = hitPos
	rig.nozzleId = type(nozzleId) == "string" and nozzleId or "fan"
	rig.expires = os.clock() + 0.45
end

----------------------------------------------------------------------
-- Aiming
----------------------------------------------------------------------

local function camera()
	return workspace.CurrentCamera
end

local function mousePos()
	local ok, pos = pcall(function() return UserInputService:GetMouseLocation() end)
	if ok and pos and pos.X then return pos end
	local cam = camera()
	if cam then
		return Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
	end
	return Vector2.new(0, 0)
end

local rayParams = nil
pcall(function()
	rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true
end)

-- Returns hit position (clamped to MAX_RANGE) and whether a real
-- surface was hit. Touch spraying aims center-screen.
local function aimPoint(centerScreen)
	local cam = camera()
	if not cam then return nil, false end
	local origin, direction
	local vp = cam.ViewportSize
	local sx, sy = vp.X / 2, vp.Y / 2
	if not centerScreen then
		local m = mousePos()
		sx, sy = m.X, m.Y
	end
	local ok, ray = pcall(function() return cam:ViewportPointToRay(sx, sy) end)
	if ok and ray and ray.Origin and ray.Direction then
		origin, direction = ray.Origin, ray.Direction
	else
		origin = cam.CFrame.Position
		direction = cam.CFrame.LookVector
	end
	if direction.Magnitude < 0.001 then direction = cam.CFrame.LookVector end
	direction = direction.Unit

	-- CREW-PW-CLIENT: hose tiers reach 28/38/50/65 server-side,
	-- but this ray clamped at 40 from the CAMERA, so tier 2/3
	-- hose could never actually spray past ~40. Range now tracks
	-- the server-sent hoseRange + camera headroom.
	local aimRange = clamp((tonumber(state.hoseRange) or 28) + 12, MAX_RANGE, 80)
	local hitPos, didHit = nil, false
	if rayParams and workspace.Raycast then
		local filter = { fxFolder }
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Character then table.insert(filter, p.Character) end
		end
		rayParams.FilterDescendantsInstances = filter
		local ok2, result = pcall(function()
			return workspace:Raycast(origin, direction * aimRange, rayParams)
		end)
		if ok2 and result and result.Position then
			hitPos, didHit = result.Position, true
		end
	end
	if not hitPos then
		hitPos = origin + direction * aimRange
	end
	-- Hard clamp regardless of what the ray returned.
	local fromCam = hitPos - origin
	if fromCam.Magnitude > aimRange then
		hitPos = origin + fromCam.Unit * aimRange
	end
	return hitPos, didHit
end


----------------------------------------------------------------------
-- v8 DIRT MASKS: pixel dirt, crisp lines, no blocks.
-- Server owns coverage/pay (invisible nodes). This client renders
-- each washable surface as a procedurally generated EditableImage
-- decal (noise blotches, streaks, tire tracks, per-type color) and
-- ERASES alpha along spray strokes with falloff, so a sweep leaves a
-- genuinely crisp clean line. EditableImages do not replicate, so
-- masks are built locally for the site owner from DirtInit data;
-- strokes arrive via DirtStroke. If EditableImage creation fails
-- (published place without Mesh/Image APIs enabled, or client
-- memory budget), fall back to overlapping soft discs (flattened
-- cylinders, heavy overlap, transparency-graded) -- still no squares.
----------------------------------------------------------------------
local AssetService = nil
pcall(function() AssetService = game:GetService("AssetService") end)

local DIRT = {
	mud   = { hp = 15, r = 92,  g = 64,  b = 38,  alpha = 0.92 },
	algae = { hp = 19, r = 58,  g = 96,  b = 48,  alpha = 0.75 },
	oil   = { hp = 36, r = 26,  g = 23,  b = 20,  alpha = 0.93 },
	rust  = { hp = 46, r = 150, g = 74,  b = 32,  alpha = 0.85 },
}
-- alpha removed per tick at stream centre (proof-tuned, mask_proof.py)
-- crew4: derived from node kill time (0.9*9*dmg*eff/hp per type),
-- so visual clean lands the same tick the server counts it clean.
-- Old fan oil/rust rates erased ~2x slower than nodes died, so
-- already-counted dirt stayed dark and spraying felt spongy.
local ERASE_RATE = {
	fan     = { 0.54, 0.68, 0.10, 0.11 },
	jet     = { 0.85, 0.52, 0.67, 0.40 },
	turbo   = { 0.73, 0.64, 0.44, 0.32 },
	surface = { 0.51, 0.38, 0.14, 0.10 },
}
local DIRT_ORDER = { "mud", "algae", "oil", "rust" }
-- mirrors server NOZZLES dmg/eff so visual erase matches node death
local SPRAY = {
	fan     = { dmg = 1.0,  eff = { mud = 1.0, algae = 1.6, oil = 0.45, rust = 0.65 } },
	jet     = { dmg = 1.75, eff = { mud = 1.2, algae = 0.7, oil = 1.7,  rust = 1.3 } },
	turbo   = { dmg = 1.35, eff = { mud = 1.25, algae = 1.1, oil = 1.45, rust = 1.35 } },
	surface = { dmg = 0.72, eff = { mud = 1.3, algae = 1.25, oil = 0.85, rust = 0.75 } },
}
local BASE_DMG = 9 -- server SprayTickDamage

local maskFolder = nil
local maskSurfaces = {} -- array of surface records
local maskJobId = nil
local maskGeneration = 0 -- increments per DirtInit/Clear; stale builds abort
local maskMode = nil -- "image" | "discs"
local pendingStrokes = {} -- strokes arriving before their surface built
state._lastCoopSeq = 0 -- co-op stroke dedupe (snapshot/log/batch share seq; on state: 200-local limit)

local function hash2(x, y, seed)
	local h = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
	return h - math.floor(h)
end
-- smooth value noise, coords in studs, cell = feature size in studs
local function vnoise(x, y, cell, seed)
	local gx, gy = x / cell, y / cell
	local ix, iy = math.floor(gx), math.floor(gy)
	local fx, fy = gx - ix, gy - iy
	local sx = fx * fx * (3 - 2 * fx)
	local sy = fy * fy * (3 - 2 * fy)
	local a = hash2(ix, iy, seed)
	local b = hash2(ix + 1, iy, seed)
	local c = hash2(ix, iy + 1, seed)
	local d = hash2(ix + 1, iy + 1, seed)
	return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy
end
local function fbm(x, y, seed)
	return vnoise(x, y, 4.5, seed) * 0.55
		+ vnoise(x, y, 1.6, seed + 13) * 0.30
		+ vnoise(x, y, 0.55, seed + 29) * 0.15
end
local function smoothstep(a, b, x)
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Surface basis: normal (outward), upv (+dv direction), right (+du).
-- cross(right, upv) = normal, so CFrame.fromMatrix(c, right, upv,
-- normal) is a proper rotation and the outward face is local +Z
-- (Decal Face = Back). Pixel x grows with du, pixel y shrinks with dv.
local function surfaceBasis(def)
	local n, upv
	if def.facing == "up" and def.tiltDeg ~= 0 then
		local pitch = math.rad(math.abs(def.tiltDeg))
		n = Vector3.new(0, math.cos(pitch), -def.upZ * math.sin(pitch))
		upv = Vector3.new(0, math.sin(pitch), def.upZ * math.cos(pitch))
	elseif def.facing == "up" then
		n, upv = Vector3.new(0, 1, 0), Vector3.new(0, 0, -1)
	elseif def.facing == "south" then
		n, upv = Vector3.new(0, 0, 1), Vector3.new(0, 1, 0)
	elseif def.facing == "north" then
		n, upv = Vector3.new(0, 0, -1), Vector3.new(0, 1, 0)
	elseif def.facing == "east" then
		n, upv = Vector3.new(1, 0, 0), Vector3.new(0, 1, 0)
	else -- west
		n, upv = Vector3.new(-1, 0, 0), Vector3.new(0, 1, 0)
	end
	local right = upv:Cross(n)
	return n, upv, right
end

-- Dirt appearance at surface-local (du, dv) in studs, du in
-- [-w/2,w/2], dv in [-h/2,h/2]. Returns r,g,b,alpha(0..1),typeIndex.
local function dirtAt(def, seed, du, dv)
	local w, h = def.w, def.h
	local blotch = fbm(du + w / 2, dv + h / 2, seed)
	local detail = vnoise(du, dv, 0.42, seed + 103) * 0.6
		+ vnoise(du, dv, 0.16, seed + 109) * 0.4
	local mid = vnoise(du, dv, 1.1, seed + 131)
	local edge = math.max(math.abs(du) / (w / 2 + 0.01), math.abs(dv) / (h / 2 + 0.01))
	-- crew4: patchier cover (surface texture shows through the
	-- thin spots, dark patches carry the read) and the old solid
	-- edge-darkening -- which drew a rectangle outline around
	-- every dirt surface, the "sheet" look -- is now broken up
	-- by detail noise so grime gathers irregularly at borders.
	local cover = 0.50 * blotch + 0.30 * detail + 0.20 * mid + 0.02
		+ math.max(0, edge - 0.8) * 0.30 * (0.25 + detail)
	local streak = 0
	if def.facing ~= "up" then
		-- drip columns: broad + fine, stronger toward the bottom
		local col = vnoise(du, 0, 0.9, seed + 41) * 0.65
			+ vnoise(du, 0, 0.34, seed + 43) * 0.35
		streak = smoothstep(0.58, 0.88, col) * (0.35 + 0.65 * (0.5 - dv / h))
		cover += streak * 0.30
		-- grime gradient at wall base
		cover += smoothstep(0.25, 0.5, -dv / h) * 0.24
	end
	-- regional type selection (types form patches, not confetti)
	local region = fbm(du * 0.7 + 40, dv * 0.7, seed + 57)
	local roll = math.clamp(region * 0.75 + blotch * 0.25, 0, 0.999)
	local dtype, acc = "mud", 0
	for _, t in ipairs(DIRT_ORDER) do
		acc += def[t] or 0
		if roll <= acc then dtype = t break end
	end
	-- tire-track oil bands on oil-bearing flat surfaces
	if def.facing == "up" and (def.oil or 0) >= 0.25 and w >= 8 then
		local band = math.abs(math.abs(du) - w * 0.24)
		if band < 1.15 then
			local broken = vnoise(du * 0.6, dv, 1.7, seed + 71)
			local track = smoothstep(1.15, 0.4, band)
				* smoothstep(0.32, 0.62, broken)
			if track > 0.3 then
				dtype = "oil"
				cover = math.max(cover, 0.38 + track * 0.42)
			end
		end
	end
	if streak > 0.45 and (def.rust or 0) > 0.12 then dtype = "rust"
	elseif streak > 0.45 and (def.algae or 0) > 0.3 then dtype = "algae" end
	local spec = DIRT[dtype]
	local alpha = smoothstep(0.30, 0.66, cover) * spec.alpha
	-- crew4: feather the last ~0.14 studs at the rectangle border
	-- so dirt dies into the surface instead of ending in a hard
	-- sheet edge (on fence strips this insets grime from board
	-- edges; geometry was already board-exact).
	local border = math.min(w / 2 - math.abs(du), h / 2 - math.abs(dv))
	alpha *= smoothstep(0, 0.14, border)
	if alpha <= 0.004 then return 0, 0, 0, 0, 1 end
	-- speckle + wet/dry variation so it never reads as flat fill;
	-- streaks shade darker (wet drip) for gradient depth
	local speck = 0.64 + hash2(math.floor(du * 14), math.floor(dv * 14), seed + 83) * 0.62
	local wet = 0.82 + vnoise(du, dv, 2.2, seed + 97) * 0.38
	local shade = speck * wet * (0.78 + blotch * 0.48) * (1 - streak * 0.22)
	local ti = 1
	for i, t in ipairs(DIRT_ORDER) do if t == dtype then ti = i end end
	return math.clamp(spec.r * shade, 0, 255),
		math.clamp(spec.g * shade, 0, 255),
		math.clamp(spec.b * shade, 0, 255), alpha, ti
end

function clearMasks()
	WET.clear()
	maskGeneration += 1
	for _, s in ipairs(maskSurfaces) do
		if s.img then pcall(function() s.img:Destroy() end) end
		if s.part then pcall(function() s.part:Destroy() end) end
		if s.discs then
			for _, d in ipairs(s.discs) do pcall(function() d.part:Destroy() end) end
		end
	end
	maskSurfaces = {}
	maskJobId = nil
	maskMode = nil
	pendingStrokes = {}
	state._lastCoopSeq = 0
	if maskFolder then pcall(function() maskFolder:Destroy() end) maskFolder = nil end
end

local function ensureMaskFolder()
	if maskFolder and maskFolder.Parent then return maskFolder end
	maskFolder = Instance.new("Folder")
	maskFolder.Name = "DirtMasks"
	maskFolder.Parent = workspace
	return maskFolder
end

-- Build one surface's EditableImage + decal part.
local function buildImageSurface(rec, seed)
	local def = rec.def
	local W, H = rec.W, rec.H
	local img = nil
	if AssetService then
		local ok, res = pcall(function()
			return AssetService:CreateEditableImage({ Size = Vector2.new(W, H) })
		end)
		if ok then img = res end
	end
	if not img then return false end
	rec.img = img
	rec.buf = buffer.create(W * H * 4)
	rec.typeBuf = buffer.create(W * H)
	local dirtyPx = 0 -- baseline dirt coverage, for trail targeting
	for py = 0, H - 1 do
		local dv = (0.5 - (py + 0.5) / H) * def.h
		for px = 0, W - 1 do
			local du = ((px + 0.5) / W - 0.5) * def.w
			local r, g, b, a, ti = dirtAt(def, seed, du, dv)
			if a > 0.1 then dirtyPx += 1 end
			local o = (py * W + px) * 4
			buffer.writeu8(rec.buf, o, math.floor(r))
			buffer.writeu8(rec.buf, o + 1, math.floor(g))
			buffer.writeu8(rec.buf, o + 2, math.floor(b))
			buffer.writeu8(rec.buf, o + 3, math.floor(a * 255))
			buffer.writeu8(rec.typeBuf, py * W + px, ti)
		end
	end
	-- Pre-erase (resume/co-op) runs after build, so this baseline is
	-- the untouched dirt; remaining/base = unfinished fraction.
	rec._dirtBase = dirtyPx / math.max(W * H, 1)
	local okWrite = pcall(function()
		img:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(W, H), rec.buf)
	end)
	if not okWrite then return false end
	local part = Instance.new("Part")
	part.Name = "DirtMask"
	part.Size = Vector3.new(def.w, def.h, 0.05)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = CFrame.fromMatrix(rec.center + rec.normal * 0.045,
		rec.right, rec.upv, rec.normal)
	part.Parent = ensureMaskFolder()
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Back -- local +Z = outward normal
	decal.Transparency = 0
	pcall(function() decal.ColorMapContent = Content.fromObject(img) end)
	decal.Parent = part
	rec.part = part
	rec.built = true
	return true
end

-- Fallback: overlapping soft discs (only if EditableImage unavailable).
local function buildDiscSurface(rec, seed)
	local def = rec.def
	rec.buf = nil -- image build may have failed after allocating it;
	-- trail scan must read discs (its _dirtBase units), not stale buf
	rec.discs = {}
	local pitch = 0.85
	local cols = math.max(1, math.floor(def.w / pitch))
	local rows = math.max(1, math.floor(def.h / pitch))
	for i = 0, cols - 1 do
		for j = 0, rows - 1 do
			local du = -def.w / 2 + (i + 0.5) * (def.w / cols)
			local dv = -def.h / 2 + (j + 0.5) * (def.h / rows)
			local r, g, b, a, ti = dirtAt(def, seed, du, dv)
			if a > 0.05 then
				local part = Instance.new("Part")
				part.Name = "DirtDisc"
				part.Shape = Enum.PartType.Cylinder
				local rad = pitch * (0.72 + hash2(i, j, seed) * 0.3)
				part.Size = Vector3.new(0.06, rad * 2, rad * 2)
				part.Color = Color3.fromRGB(math.floor(r), math.floor(g), math.floor(b))
				part.Material = Enum.Material.SmoothPlastic
				part.Transparency = 1 - a
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				-- cylinder axis is local X; rotate so axis = normal
				local cf = CFrame.fromMatrix(
					rec.center + rec.right * du + rec.upv * dv + rec.normal * 0.04,
					rec.normal, rec.upv, rec.right)
				part.CFrame = cf
				part.Parent = ensureMaskFolder()
				table.insert(rec.discs, { part = part, du = du, dv = dv,
					alpha = a, ti = ti, rad = rad })
			end
		end
	end
	-- Baseline mean disc alpha (same units the trail scan re-reads).
	local alphaSum = 0
	for _, d in ipairs(rec.discs) do alphaSum += d.alpha end
	rec._dirtBase = alphaSum / math.max(#rec.discs, 1)
	rec.built = true
	return true
end

-- Erase (or foam-coat) a disc on one built surface. du/dv = stroke
-- centre in surface studs, radius in studs, strength = per-type
-- erase fraction table (or "foam").
local function strokeSurface(rec, du, dv, radius, strength, foam)
	if not rec.built then return end
	if maskMode == "discs" then
		for _, d in ipairs(rec.discs or {}) do
			local dist = math.sqrt((d.du - du) ^ 2 + (d.dv - dv) ^ 2)
			if dist < radius + d.rad then
				local fall = math.clamp(1.22 - (dist / radius) ^ 1.35, 0.16, 1) -- crew4: mirror server falloff
				if foam then
					d.part.Color = d.part.Color:Lerp(Color3.fromRGB(245, 248, 255), 0.5 * fall)
					d.alpha = math.min(0.95, d.alpha + 0.4 * fall)
				else
					local frac = strength[d.ti] * fall
					d.alpha *= (1 - frac)
					local s = 0.35 + 0.65 * math.clamp(d.alpha / 0.9, 0, 1)
					d.part.Size = Vector3.new(0.06, d.rad * 2 * s, d.rad * 2 * s)
				end
				d.part.Transparency = 1 - math.clamp(d.alpha, 0, 1)
			end
		end
		return
	end
	local def, W, H = rec.def, rec.W, rec.H
	local cx = (du / def.w + 0.5) * W
	local cy = (0.5 - dv / def.h) * H
	local rx = radius / def.w * W
	local ry = radius / def.h * H
	local x0 = math.max(0, math.floor(cx - rx - 1))
	local x1 = math.min(W - 1, math.ceil(cx + rx + 1))
	local y0 = math.max(0, math.floor(cy - ry - 1))
	local y1 = math.min(H - 1, math.ceil(cy + ry + 1))
	if x1 < x0 or y1 < y0 then return end
	for py = y0, y1 do
		for px = x0, x1 do
			local ddx = (px - cx) / math.max(rx, 0.001)
			local ddy = (py - cy) / math.max(ry, 0.001)
			local dist = math.sqrt(ddx * ddx + ddy * ddy)
			if dist < 1.12 then
				local fall = math.clamp(1.22 - dist ^ 1.35, 0.16, 1) -- crew4: mirror server falloff
				local o = (py * W + px) * 4
				local a = buffer.readu8(rec.buf, o + 3)
				if foam then
					if a > 4 then
						buffer.writeu8(rec.buf, o, math.floor(buffer.readu8(rec.buf, o) + (245 - buffer.readu8(rec.buf, o)) * 0.55 * fall))
						buffer.writeu8(rec.buf, o + 1, math.floor(buffer.readu8(rec.buf, o + 1) + (248 - buffer.readu8(rec.buf, o + 1)) * 0.55 * fall))
						buffer.writeu8(rec.buf, o + 2, math.floor(buffer.readu8(rec.buf, o + 2) + (255 - buffer.readu8(rec.buf, o + 2)) * 0.55 * fall))
						buffer.writeu8(rec.buf, o + 3, math.min(242, math.floor(a + (242 - a) * 0.5 * fall)))
					end
				elseif a > 0 then
					local ti = buffer.readu8(rec.typeBuf, py * W + px)
					local feather = smoothstep(0, 1, (1.12 - dist) * math.min(rx, ry) / 2.5)
					local remove = strength[ti] * (fall ^ 1.35) * feather * 255
					local na = math.floor(a - remove)
					if na < 6 then na = 0 end
					buffer.writeu8(rec.buf, o + 3, na)
				end
			end
		end
	end
	-- write back just the touched region
	local rw, rh = x1 - x0 + 1, y1 - y0 + 1
	local region = buffer.create(rw * rh * 4)
	for row = 0, rh - 1 do
		buffer.copy(region, row * rw * 4, rec.buf, ((y0 + row) * W + x0) * 4, rw * 4)
	end
	pcall(function()
		rec.img:WritePixelsBuffer(Vector2.new(x0, y0), Vector2.new(rw, rh), region)
	end)
end

function applyStroke(hitPos, nozzleId, radius, pressureMult)
	if #maskSurfaces == 0 then
		-- co-op batch can race DirtInit: queue (bounded) instead of dropping
		if #pendingStrokes < 512 then
			table.insert(pendingStrokes, { hitPos = hitPos, nozzleId = nozzleId,
				radius = radius, pressureMult = pressureMult })
		end
		return
	end
	local foam = nozzleId == "foam"
	local spray = SPRAY[nozzleId] or SPRAY.fan
	for _, rec in ipairs(maskSurfaces) do
		local delta = hitPos - rec.center
		local planeDist = delta:Dot(rec.normal)
		if math.abs(planeDist) < 2.2 then
			local du = delta:Dot(rec.right)
			local dv = delta:Dot(rec.upv)
			if math.abs(du) < rec.def.w / 2 + radius
				and math.abs(dv) < rec.def.h / 2 + radius then
				if not rec.built then
					table.insert(pendingStrokes,
						{ hitPos = hitPos, nozzleId = nozzleId,
							radius = radius, pressureMult = pressureMult })
					return
				end
				local rates = ERASE_RATE[nozzleId] or ERASE_RATE.fan
				local strength = {}
				for i = 1, 4 do
					local r = rates[i] * (pressureMult or 1)
					if nozzleId == "surface" and rec.def.facing ~= "up" then
						r *= 0.3
					end
					strength[i] = r
				end
				strokeSurface(rec, du, dv, radius, strength, foam)
				WET.spawn(rec, du, dv, radius, foam)
			end
		end
	end
end

-- Co-op stroke batch: identical quantized entries on every member.
-- Validate hard (types/ranges/nozzle whitelist/seq monotonic) and cap
-- the batch so a malformed payload can never hitch the client.
function state._applyStrokeBatch(data)
	local COOP_NOZZLES = { fan = true, jet = true, turbo = true, surface = true, foam = true }
	if type(data) ~= "table" or type(data.strokes) ~= "table" then return end
	local n = 0
	for _, e in ipairs(data.strokes) do
		n += 1
		if n > 64 then break end
		if type(e) == "table" and type(e[1]) == "number" and e[1] > state._lastCoopSeq
			and type(e[2]) == "number" and type(e[3]) == "number" and type(e[4]) == "number"
			and e[2] == e[2] and e[3] == e[3] and e[4] == e[4]
			and math.abs(e[2]) < 9000 and math.abs(e[3]) < 200 and math.abs(e[4]) < 9000
			and COOP_NOZZLES[e[5]]
			and type(e[6]) == "number" and e[6] >= 0.2 and e[6] <= 4
			and type(e[7]) == "number" and e[7] >= 0.5 and e[7] <= 2 then
			state._lastCoopSeq = e[1]
			applyStroke(Vector3.new(e[2], e[3], e[4]), e[5], e[6], e[7])
		end
	end
end

function onDirtInit(data)
	if type(data) ~= "table" or type(data.surfaces) ~= "table" then return end
	clearMasks()
	local gen = maskGeneration
	maskJobId = data.jobId
	local seed = data.seed or 7000
	-- pixel budget: ~1.6M px total (~6.4MB raw), px/stud from area
	local totalArea = 0
	for _, def in ipairs(data.surfaces) do totalArea += def.w * def.h end
	local pxPerStud = math.clamp(math.sqrt(1600000 / math.max(totalArea, 1)), 7, 22)
	local recs = {}
	for i, def in ipairs(data.surfaces) do
		local n, upv, right = surfaceBasis(def)
		local rec = {
			def = def, index = i,
			center = Vector3.new(def.cx, def.cy, def.cz),
			normal = n, upv = upv, right = right,
			W = math.clamp(math.floor(def.w * pxPerStud + 0.5), 24, 768),
			H = math.clamp(math.floor(def.h * pxPerStud + 0.5), 24, 768),
			built = false,
		}
		recs[i] = rec
		maskSurfaces[i] = rec
	end
	-- build nearest-to-entry first so dirt is there when you arrive;
	-- yield between surfaces (generation is the expensive part)
	local order = {}
	for i in ipairs(recs) do order[i] = i end
	local ex, ez = data.entryX or 0, data.entryZ or 0
	table.sort(order, function(a, b)
		local ca, cb = recs[a].center, recs[b].center
		return (ca.X - ex) ^ 2 + (ca.Z - ez) ^ 2
			< (cb.X - ex) ^ 2 + (cb.Z - ez) ^ 2
	end)
	task.spawn(function()
		for _, i in ipairs(order) do
			if gen ~= maskGeneration then return end
			local rec = recs[i]
			if maskMode == nil then
				-- first surface decides: EditableImage or disc fallback
				if buildImageSurface(rec, seed + i * 7) then
					maskMode = "image"
				else
					maskMode = "discs"
					buildDiscSurface(rec, seed + i * 7)
					showToast("Dirt detail fallback on (image APIs off) - enable Mesh/Image APIs for crisp lines.")
				end
			elseif maskMode == "image" then
				if not buildImageSurface(rec, seed + i * 7) then
					-- budget exhausted mid-site: discs for the rest
					buildDiscSurface(rec, seed + i * 7)
				end
			else
				buildDiscSurface(rec, seed + i * 7)
			end
			task.wait()
		end
		if gen ~= maskGeneration then return end
		-- resume: pre-erase discs at already-cleaned node positions.
		-- Node u/v are spec coords; convert to du/dv per facing.
		if type(data.cleaned) == "table" and #data.cleaned > 0 then
			local full = { 1.2, 1.2, 1.2, 1.2 }
			for _, c in ipairs(data.cleaned) do
				local rec = recs[c[1]]
				if rec and rec.built then
					local du, dv = c[2], c[3]
					if rec.def.facing == "up" and rec.def.tiltDeg == 0 then
						dv = -c[3] -- upv is -Z, spec v is +Z
					elseif rec.def.facing == "north" then
						du = -c[2]
					elseif rec.def.facing == "east" then
						du = -c[2]
					elseif rec.def.facing == "up" then
						du = -rec.def.upZ * c[2] -- tilted roof right = -upZ*X
					end
					strokeSurface(rec, du, dv, 0.85, full, false)
					strokeSurface(rec, du, dv, 0.85, full, false)
				end
			end
		end
		-- co-op checkpoint: partially-damaged nodes pre-erase scaled
		-- by damage fraction (visual approximation; % is server-exact)
		if type(data.damaged) == "table" then
			for _, c in ipairs(data.damaged) do
				local rec = recs[c[1]]
				if rec and rec.built then
					local du, dv = c[2], c[3]
					if rec.def.facing == "up" and rec.def.tiltDeg == 0 then
						dv = -c[3]
					elseif rec.def.facing == "north" then
						du = -c[2]
					elseif rec.def.facing == "east" then
						du = -c[2]
					elseif rec.def.facing == "up" then
						du = -rec.def.upZ * c[2]
					end
					local f = math.clamp((tonumber(c[4]) or 0) / 100, 0, 1) * 1.2
					strokeSurface(rec, du, dv, 0.85, { f, f, f, f }, false)
				end
			end
		end
		-- co-op late-join: replay bounded stroke log since checkpoint,
		-- then any live strokes queued during the build (seq deduped)
		if type(data.coop) == "table" then
			state._lastCoopSeq = tonumber(data.coop.snapshotSeq) or 0
			if type(data.coop.log) == "table" then
				-- replay in batch-sized slices (log can hold 600)
				for start = 1, #data.coop.log, 64 do
					local slice = {}
					for i = start, math.min(#data.coop.log, start + 63) do
						table.insert(slice, data.coop.log[i])
					end
					state._applyStrokeBatch({ strokes = slice })
				end
			end
			if (tonumber(data.coop.seq) or 0) > state._lastCoopSeq then
				state._lastCoopSeq = tonumber(data.coop.seq)
			end
		end
		local queued = pendingStrokes
		pendingStrokes = {}
		for _, s in ipairs(queued) do
			applyStroke(s.hitPos, s.nozzleId, s.radius, s.pressureMult)
		end
	end)
end

----------------------------------------------------------------------
-- Nearest unfinished wash target (on site only). The server sends
-- checklist zones as {name,pct,left,total} with NO position, and
-- DirtInit surfaces with NO zone name, so the trail/objective cannot
-- aim at a named zone from state alone. What the client does know:
-- every dirt surface's geometry and its remaining dirt (mask alpha
-- vs the untouched baseline captured at build). So: prefer an
-- explicit zone position if the server ever sends one (z.pos/z.x,z.z,
-- pct < 95 = not checked off); otherwise aim at the remaining-dirt
-- centroid of the nearest surface that is still >5% dirty (the
-- checklist's 95% rule, mirrored visually). The checklist still
-- gates: all zones >= 95 (or job 100%) = no target. NEVER job.pos:
-- on site that is the entry sign, and pointing back at it while
-- working was the bug. Scan is cached 1s (updateMarkers runs every
-- frame; ~400 alpha samples/surface/sec is trivial). Returns
-- {x, z, name?} or nil (hub, no job, done, or dirt not built yet).
----------------------------------------------------------------------
settings._washScan = { at = -99, jobId = nil, list = {}, tail = {} }
settings._nearestWashTarget = function()
	if not atSite() or not state.job then return nil end
	local job = state.job
	if (tonumber(job.pct) or 0) >= 100 then return nil end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return nil end
	local px, py, pz = root.Position.X, root.Position.Y, root.Position.Z
	local zones = type(job.zones) == "table" and job.zones or nil
	local anyUnfinished = zones == nil
	local best, bestD2 = nil, nil
	local tailBest, tailD2 = nil, nil
	if zones then
		for _, z in ipairs(zones) do
			if type(z) == "table" and (tonumber(z.pct) or 0) < 100 then
				anyUnfinished = true
				local zp = type(z.pos) == "table" and z.pos or z
				local zx, zz = tonumber(zp.x), tonumber(zp.z)
				if zx and zz then
					-- server round 9 sends pos.y: 3D pick so roof dirt
					-- overhead no longer outranks reachable ground dirt
					local zy = tonumber(zp.y)
					local d2 = (zx - px) ^ 2 + (zz - pz) ^ 2 + (zy and (zy - py) ^ 2 or 0)
					if (tonumber(z.pct) or 0) < 95 then
						if not bestD2 or d2 < bestD2 then
							-- UI13: carry y out (was dropped here, so
							-- trail/objective read roof dirt as HERE
							-- from the ground underneath it)
							best, bestD2 = { x = zx, y = zy, z = zz, name = z.name }, d2
						end
					elseif not tailD2 or d2 < tailD2 then
						-- >=95% zone: server still sends remaining-dirt pos;
						-- use it for the last-% hunt when nothing dirtier.
						tailBest, tailD2 = { x = zx, y = zy, z = zz, name = z.name }, d2
					end
				end
			end
		end
	end
	if not best then best = tailBest end
	if best then return best end
	if not anyUnfinished then return nil end
	local scan = settings._washScan
	local now = os.clock()
	if scan.jobId ~= maskJobId or now - scan.at >= 1 then
		scan.at, scan.jobId, scan.list, scan.tail = now, maskJobId, {}, {}
		for _, rec in ipairs(maskSurfaces) do
			if rec.built and (rec._dirtBase or 0) > 0.01 then
				local dirty, sumDu, sumDv, ratio = 0, 0, 0, 0
				if rec.buf and rec.W and rec.H then
					local samples = 0
					local step = math.max(1,
						math.floor(math.sqrt(rec.W * rec.H / 400)))
					for py = 0, rec.H - 1, step do
						local dv = (0.5 - (py + 0.5) / rec.H) * rec.def.h
						for pxx = 0, rec.W - 1, step do
							samples += 1
							if buffer.readu8(rec.buf,
								(py * rec.W + pxx) * 4 + 3) > 26 then
								dirty += 1
								sumDu += ((pxx + 0.5) / rec.W - 0.5) * rec.def.w
								sumDv += dv
							end
						end
					end
					ratio = (samples > 0 and dirty / samples or 0) / rec._dirtBase
				elseif rec.discs and #rec.discs > 0 then
					local alphaSum = 0
					for _, d in ipairs(rec.discs) do
						alphaSum += d.alpha
						if d.alpha > 0.1 then
							dirty += 1
							sumDu += d.du
							sumDv += d.dv
						end
					end
					ratio = (alphaSum / #rec.discs) / rec._dirtBase
				end
				if dirty > 0 then
					local c = rec.center + rec.right * (sumDu / dirty)
						+ rec.upv * (sumDv / dirty)
					-- UI16: <=5%-dirty surfaces were dropped outright,
					-- so with no server zone pos the trail vanished
					-- for exactly the last-% hunt it exists for.
					-- They are the tail tier, used only when nothing
					-- dirtier remains (mirrors the zone-pos pick).
					table.insert(ratio > 0.05 and scan.list or scan.tail,
						{ x = c.X, y = c.Y, z = c.Z }) -- UI13: y kept
				end
			end
		end
	end
	for _, tier in ipairs({ scan.list, scan.tail or {} }) do
		for _, t in ipairs(tier) do
			-- UI13: 3D like the zone pick (XZ-only let a roof surface
			-- overhead outrank reachable ground dirt in the fallback)
			local d2 = (t.x - px) ^ 2 + (t.z - pz) ^ 2
				+ (t.y and (t.y - py) ^ 2 or 0)
			if not bestD2 or d2 < bestD2 then best, bestD2 = t, d2 end
		end
		if best then break end -- UI16: tail only when nothing dirtier
	end
	return best
end

----------------------------------------------------------------------
-- v7 markers + sprint.
-- Marker: project the target to screen; off-screen (or behind the
-- camera) it clamps to the screen edge so it always points the way.
-- At the hub: SHOP (cyan) only. On site: NO distance
-- marker at all (the old gold JOB pill pointed back at the entry
-- sign); the chevron trail + objective aim at the nearest
-- unfinished wash surface instead. Sprint: Shift, as v5.
----------------------------------------------------------------------

do
	local function hrp()
		local char = player.Character
		return char and char:FindFirstChild("HumanoidRootPart") or nil
	end

	local function humanoid()
		local char = player.Character
		return char and char:FindFirstChildOfClass("Humanoid") or nil
	end

	-- Place one marker pill toward world (tx, tz). Hides inside
	-- minDist. Distance is flat (XZ) studs from the HRP, "240m".
	local function placeMarker(pill, text, tx, tz, labelText, color, minDist)
		local rootPart = hrp()
		local cam = camera()
		if not rootPart or not cam or tonumber(tx) == nil or tonumber(tz) == nil then
			pill.Visible = false
			return
		end
		local dx, dz = tx - rootPart.Position.X, tz - rootPart.Position.Z
		local dist = math.sqrt(dx * dx + dz * dz)
		if dist < minDist then
			pill.Visible = false
			return
		end
		local vp = cam.ViewportSize
		if not vp or vp.X <= 0 or vp.Y <= 0 then
			pill.Visible = false
			return
		end
		-- Project at head height so the pill sits over the sign/door,
		-- not buried in the ground plane. pcall: headless stub / rigs.
		local ok, vec, onScreen = pcall(function()
			return cam:WorldToViewportPoint(
				Vector3.new(tx, rootPart.Position.Y + 3, tz))
		end)
		if not ok or not vec or tonumber(vec.X) == nil or tonumber(vec.Y) == nil then
			pill.Visible = false
			return
		end
		local x, y = vec.X, vec.Y
		if (tonumber(vec.Z) or 0) < 0 then
			-- Behind the camera: projection flips, so mirror through
			-- the screen centre before clamping or it points wrong.
			x, y = vp.X - x, vp.Y - y
			onScreen = false
		end
		if onScreen then
			y = y - 46 -- float above the target, not covering it
		end
		-- Clamp inside the HUD-safe area: below objective+env stack
		-- (declutter: markers never sit on the objective), above nozzle.
		x = clamp(x, 64, math.max(64, vp.X - 64))
		y = clamp(y, 168, math.max(168, vp.Y - 84))
		-- De-overlap: the two hub pills never stack unreadably; the
		-- second one placed steps down until clear of the first.
		if V6._markerRect and pill ~= V6._markerPill
			and math.abs(x - V6._markerRect[1]) < 112
			and math.abs(y - V6._markerRect[2]) < 34 then
			y = math.min(y + 36, math.max(168, vp.Y - 84))
		end
		V6._markerRect, V6._markerPill = { x, y }, pill
		local scale = uiScale.Scale
		if scale <= 0 then scale = 1 end
		pill.Position = UDim2.fromOffset(x / scale, y / scale)
		pill.BackgroundColor3 = color
		local shown = labelText .. " " .. math.floor(dist + 0.5) .. "m"
		if text.Text ~= shown then text.Text = shown end
		pill.Visible = openPanel == nil and not state._workerEOpen
			and not (state._coopUI and state._coopUI.open) -- UI14
	end

	function V6.updateMarkers()
		-- Glowing trail target. On site: nearest unfinished wash
		-- surface/zone, never job.pos (the entry sign). At the hub:
		-- no trail -- jobs are picked in the TAKE A JOB tab, there
		-- is no physical board to walk to. minDist 7 on site (the
		-- next dirty surface is often <16 studs away).
		if settings.TRAIL then
			if atSite() and state.job and (tonumber(state.tank) or 0) <= 0
				and (tonumber(state.tankMax) or 0) > 0
				and (tonumber(state.job.pct) or 0) < finishPctOf(state.job)
				and type(state.truck) == "table" and tonumber(state.truck.x) then
				-- SWEEP-B: empty tank, the trail still pointed at dirt
				-- while the objective said refill. Trail = next action:
				-- the parked truck (free refill) until water moves.
				settings.TRAIL.target = { state.truck.x, state.truck.z, 2 }
				state._washTargetName = nil
				settings.TRAIL.minDist = 10
			elseif atSite() then
				local t = settings._nearestWashTarget
					and settings._nearestWashTarget() or nil
				settings.TRAIL.target = t and { t.x, t.z, t.y } or nil -- UI13: y for climbing chevrons
				state._washTargetName = t and t.name or nil -- UI14 zone-row marker
				settings.TRAIL.minDist = 7
			else
				-- CODE+PLAYABILITY round2: STEP 1 demo gets the trail
				-- (spawn->wall is 46 studs; first dirt <15s needs the
				-- arrows, not a SHOP marker pointing elsewhere).
				local fs = state._firstStep and state._firstStep() or nil
				if fs and fs.phase == "demo" and type(state.demoPos) == "table"
					and tonumber(state.demoPos.x) and tonumber(state.demoPos.z) then
					settings.TRAIL.target = { state.demoPos.x, state.demoPos.z, 4 }
					settings.TRAIL.minDist = 7
				else
					settings.TRAIL.target = nil
					settings.TRAIL.minDist = 16
				end
				state._washTargetName = nil
			end
		end
		if atSite() then
			-- On site: no distance marker. Guidance is the trail /
			-- objective to remaining dirt; nothing points back at
			-- the entry.
			V6.jobMarker.Visible = false
			return
		end
		-- Hub: WASH BAY marker during STEP 1 demo, else SHOP marker
		-- (first-buy flow). No BOARD marker -- TAKE A JOB is UI.
		local fsM = state._firstStep and state._firstStep() or nil
		if fsM and fsM.phase == "demo" and type(state.demoPos) == "table"
			and tonumber(state.demoPos.x) and tonumber(state.demoPos.z) then
			placeMarker(V6.jobMarker, V6.jobMarkerText, state.demoPos.x,
				state.demoPos.z, "WASH BAY", COL.gold, 9)
		elseif type(state.shopPos) == "table" then
			placeMarker(V6.jobMarker, V6.jobMarkerText, state.shopPos.x,
				state.shopPos.z, "SHOP", COL.cyan, 9)
		else
			V6.jobMarker.Visible = false
		end
	end

	-- Sprint: only touch WalkSpeed while Shift is held (or to undo
	-- our own change), so server speeds are never fought.
	local sprintManaged = false
	function V6.updateSprint()
		local hum = humanoid()
		if not hum then return end
		if V6.sprintHeld then
			if hum.WalkSpeed ~= 26 then
				pcall(function() hum.WalkSpeed = 26 end)
			end
			sprintManaged = true
		elseif sprintManaged then
			if hum.WalkSpeed ~= 16 then
				pcall(function() hum.WalkSpeed = 16 end)
			end
			sprintManaged = false
		end
	end
end

----------------------------------------------------------------------
-- Spray input state
----------------------------------------------------------------------

local mouseHeld, touchHeld = false, false
local spraying = false
local lastAim = nil
local sendAccumulator = 0
local sprayTime = 0

local function tryEquipWand()
	local equipped = wandEquipped()
	if equipped then return true end
	local tool = wandInBackpack()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if tool and hum then
		pcall(function() hum:EquipTool(tool) end)
		return wandEquipped()
	end
	-- No wand anywhere: server may run wand-less; spraying still works
	-- (FX falls back to the root part) rather than dead-ending the game.
	return tool == nil
end

local function stopSpraying()
	-- (hook assigned below; showPanel/co-op call it before this
	-- local exists in source order)
	if spraying then
		spraying = false
		settings.R3.spraying = false
		settings.R3.loopStop("verb")
		settings.R3.play("verb", "stop")
		-- Exactly one release message with the last aim point.
		if lastAim then fire("SprayAim", lastAim, false) end
	end
	hideRig(localRig)
end
state._stopSpraying = function()
	mouseHeld, touchHeld = false, false
	if spraying then stopSpraying() end
end

local function updateSprayHeld()
	if state.truck and state.truck.driving then
		mouseHeld, touchHeld = false, false
		if spraying then stopSpraying() end
		return
	end
	local want = mouseHeld or touchHeld
	if want and not spraying then
		if openPanel or state._workerEOpen
			or (state._coopUI and state._coopUI.open) then return end
		if not tryEquipWand() then
			showToast("Equip your pressure wand first.")
			mouseHeld, touchHeld = false, false
			return
		end
		spraying = true
		settings.R3.spraying = true
		settings.R3.play("verb", "start")
		settings.R3.loopStart("verb", "loop")
		tutorialSprayed = true
		sendAccumulator = SEND_INTERVAL -- send immediately on press
	elseif not want and spraying then
		stopSpraying()
	end
end

connect(UserInputService, "InputBegan", function(input, gameProcessed)
	-- CREW-PW-UI9: Escape is core-processed (Roblox menu), so the
	-- gameProcessed gate below could swallow it and panels never
	-- closed on Escape. Close first, then honour the gate.
	if input.UserInputType == Enum.UserInputType.Keyboard
		and input.KeyCode == Enum.KeyCode.Escape then
		-- UI13: Escape while typing in crew search only leaves
		-- the search box (panel stays, focus released cleanly);
		-- a second Escape closes the modal as before.
		local okF, focused = pcall(function()
			return state._weSearch and state._weSearch:IsFocused()
		end)
		if okF and focused then
			pcall(function() state._weSearch:ReleaseFocus() end)
			return
		end
		closePanels()
		return
	end
	if gameProcessed then return end
	-- UI13: digits/letters typed into crew search are text, not
	-- nozzle hotkeys (1-4 below) or drive keys.
	do
		local okF, focused = pcall(function()
			return state._weSearch and state._weSearch:IsFocused()
		end)
		if okF and focused then return end
	end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 then
		mouseHeld = true
		updateSprayHeld()
	elseif t == Enum.UserInputType.Keyboard then
		local k = input.KeyCode
		V6.keys[k] = true -- round 4 drive keys (WASD/arrows/Space)
		if k == Enum.KeyCode.LeftShift or k == Enum.KeyCode.RightShift then
			V6.sprintHeld = true
		end
		if k == Enum.KeyCode.Escape then
			closePanels() -- CREW-B: also closes WORKERS/dialogue (was main panels only)
		elseif openPanel or state._workerEOpen
			or (state._coopUI and state._coopUI.open) then
			-- CREW-B: 1-4 behind an open panel changed nozzles unseen
		elseif k == Enum.KeyCode.One or k == Enum.KeyCode.Two
			or k == Enum.KeyCode.Three or k == Enum.KeyCode.Four then
			local idx = ({ [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2,
				[Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4 })[k]
			local def = NOZZLES[idx]
			if def and nozzleOwned(def) then
				fire("SetNozzle", def.id)
				state.nozzle = def.id
				refreshHUD()
			elseif def then
				showToast(def.name .. " nozzle is locked -- buy it in the SHOP.")
			end
		end
	end
end)

connect(UserInputService, "InputEnded", function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 then
		mouseHeld = false
		updateSprayHeld()
	elseif t == Enum.UserInputType.Touch then
		if touchHeld then
			touchHeld = false
			updateSprayHeld()
		end
	elseif t == Enum.UserInputType.Keyboard then
		local k = input.KeyCode
		V6.keys[k] = false
		if k == Enum.KeyCode.LeftShift or k == Enum.KeyCode.RightShift then
			V6.sprintHeld = false
		end
	end
end)

-- WAVE2 mobile hold-drag: dragging the aim finger while SPRAY is held
-- keeps the verb on (touch end of the AIM finger must not cancel spray;
-- only SPRAY-button release / focus loss / death stops it).
connect(UserInputService, "TouchMoved", function(input)
	if touchHeld and input.UserInputType == Enum.UserInputType.Touch then
		settings.R3.touchAim = input.Position
	end
end)
connect(UserInputService, "WindowFocusReleased", function()
	mouseHeld, touchHeld = false, false
	V6.sprintHeld = false
	V6.keys, V6.driveTouch = {}, {} -- round 4: never drive on stuck keys
	updateSprayHeld()
end)

-- Touch SPRAY button: hold semantics via InputBegan/InputEnded on the
-- button itself, with MouseButton1Down as a fallback press signal.
connect(sprayBtn, "InputBegan", function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
		touchHeld = true
		sprayBtn.BackgroundColor3 = Color3.fromRGB(40, 180, 255)
		updateSprayHeld()
	end
end)
connect(sprayBtn, "InputEnded", function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
		touchHeld = false
		sprayBtn.BackgroundColor3 = Color3.fromRGB(15, 120, 190)
		updateSprayHeld()
	end
end)
connect(sprayBtn, "MouseButton1Down", function()
	if not touchHeld then
		touchHeld = true
		updateSprayHeld()
	end
end)


----------------------------------------------------------------------
-- Round 4 drive input: WASD/arrows + Space brake (PC), pedals/steer
-- buttons (touch). Streams DriveInput ~7/sec while driving (plus on
-- change); the server validates, caps speed, and owns movement.
-- Entering the cab closes panels and kills any held spray.
----------------------------------------------------------------------
do
	local function keyDown(...)
		for _, k in ipairs({ ... }) do
			if V6.keys[k] then return true end
		end
		return false
	end
	function V6.driving()
		return false -- parked decoration only (Jan 1 2027)
	end
	function V6.inTruck()
		return false -- no rideable seat exists
	end
	function V6.updateDrive(dt)
		if V6.driveRoot then V6.driveRoot.Visible = false end
		if true then return end -- HARD-DISABLED: no drive HUD, pedals, or DriveInput ever
		local driving = V6.driving()
		local inTruck = V6.inTruck()
		if V6.driveRoot then V6.driveRoot.Visible = inTruck end
		for _, b in ipairs({ V6.driveLeftBtn, V6.driveRightBtn, V6.driveGasBtn, V6.driveBrakeBtn }) do
			if b then b.Visible = driving end
		end
		if driving and not V6.wasDriving then
			closePanels()
			mouseHeld, touchHeld = false, false
			V6.driveTouch, V6.driveTouchCount = {}, {} -- no stuck pedals
			V6.driveAcc = 1 -- send immediately
			V6.lastDriveKey = nil
			settings.R3.loopStart("vehicle", "engine") -- silent until ID set
		end
		if not driving and V6.wasDriving then
			settings.R3.loopStop("vehicle")
			V6.driveTouch, V6.driveTouchCount = {}, {}
		end
		V6.wasDriving = driving
		if not inTruck then
			V6.driveExitRequested = false
			return
		end
		local eng = settings.R3.loops.vehicle
		if eng then
			pcall(function()
				eng.PlaybackSpeed = 0.8
					+ math.min(1, (state.truck.speed or 0) / 36) * 0.7
			end)
		end
		-- round 5 verb detail: exhaust puffs while rolling (client
		-- local, capped, rate follows speed; silent engine hook
		-- still waits on Bobby's sound decision)
		V6.exhaustAcc = (V6.exhaustAcc or 0) + dt
		local spd = (state.truck and state.truck.speed) or 0
		if spd > 4 and V6.exhaustAcc > 0.22 and (V6.exhaustLive or 0) < 14 then
			V6.exhaustAcc = 0
			V6.exhaustLive = (V6.exhaustLive or 0) + 1
			local puff = Instance.new("Part")
			puff.Name = "ExhaustPuff"
			puff.Shape = Enum.PartType.Ball
			local sz = 0.9 + math.random() * 0.7
			puff.Size = Vector3.new(sz, sz * 0.8, sz)
			puff.Color = Color3.fromRGB(168, 172, 178)
			puff.Material = Enum.Material.SmoothPlastic
			puff.Transparency = 0.55
			puff.Anchored = true
			puff.CanCollide = false
			puff.CanQuery = false
			puff.CanTouch = false
			puff.CastShadow = false
			puff.CFrame = CFrame.new(state.truck.x + (math.random() - 0.5) * 2,
				1.1, state.truck.z + (math.random() - 0.5) * 2)
			puff.Parent = game:GetService("Workspace")
			task.delay(0.9, function()
				V6.exhaustLive = math.max(0, (V6.exhaustLive or 1) - 1)
				puff:Destroy()
			end)
		end
		if V6.driveSpeed then
			local mph = math.floor(((state.truck and state.truck.speed) or 0)
				* 0.7 + 0.5)
			local txt = mph .. " mph"
			if V6.driveSpeed.Text ~= txt then V6.driveSpeed.Text = txt end
		end
		if V6.driveExitRequested then
			V6.driveExitRequested = false
			fire("DriveInput", 0, 0, "exit", false)
			return
		end
		if not driving then return end -- passenger: speedometer + EXIT only
		local throttle, steer, brake = 0, 0, false
		if not openPanel then
			if keyDown(Enum.KeyCode.W, Enum.KeyCode.Up) or V6.driveTouch.gas then
				throttle += 1
			end
			if keyDown(Enum.KeyCode.S, Enum.KeyCode.Down)
				or V6.driveTouch.brakeRev then
				throttle -= 1
			end
			if keyDown(Enum.KeyCode.D, Enum.KeyCode.Right)
				or V6.driveTouch.right then
				steer += 1
			end
			if keyDown(Enum.KeyCode.A, Enum.KeyCode.Left)
				or V6.driveTouch.left then
				steer -= 1
			end
			brake = keyDown(Enum.KeyCode.Space)
		end
		V6.driveAcc = (V6.driveAcc or 0) + (dt or 0.016)
		local key = throttle .. "," .. steer .. "," .. tostring(brake)
		if key ~= V6.lastDriveKey or V6.driveAcc >= 0.15 then
			V6.lastDriveKey = key
			V6.driveAcc = 0
			fire("DriveInput", throttle, steer, "", brake)
		end
	end
end

-- round 3: UI click hook on every button (present + future)
do
	local function hookButton(obj)
		if obj:IsA("GuiButton") then
			connect(obj, "MouseButton1Click", function()
				local now = os.clock()
				if now - settings.R3.lastClick > 0.05 then
					settings.R3.lastClick = now
					settings.R3.play("ui", "click")
				end
			end)
		end
	end
	for _, d in ipairs(gui:GetDescendants()) do hookButton(d) end
	connect(gui, "DescendantAdded", hookButton)
	settings.R3.loopStart("ambient", "hub")
end

connect(player, "CharacterAdded", function(char)
	if state._stopSpraying then state._stopSpraying() end -- SWEEP-B: no held spray across respawn
	pcall(function()
		game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
	V6.keys, V6.driveTouch = {}, {}
	-- WAVE2 adversarial: death mid-spray/celebrate must not leave the
	-- verb stuck on or the streak running across respawn.
	mouseHeld, touchHeld = false, false
	if settings.R3 then settings.R3.spraying, settings.R3.streakStart, settings.R3.streakMark = false, nil, 0 end
	pcall(updateSprayHeld)
	mouseHeld, touchHeld = false, false
	V6.sprintHeld = false
	stopSpraying()
	task.delay(0.6, function()
		-- QoL: wand in hand on spawn, no hunting through the hotbar.
		if player.Character == char and not wandEquipped() then
			local tool = wandInBackpack()
			local hum = char:FindFirstChildOfClass("Humanoid")
			if tool and hum then
				local n = string.lower(tool.Name)
				if string.find(n, "wand") or string.find(n, "spray") or string.find(n, "wash") then
					pcall(function() hum:EquipTool(tool) end)
				end
			end
		end
		refreshHUD()
	end)
end)

----------------------------------------------------------------------
-- GENERATED HERO GUN as the actual held tool (Bobby: "use generated
-- stuff, start spray gun"). Client-local clone of
-- Hero_PressureWasherGun (any _vN, highest wins) from
-- ReplicatedStorage/MuseModels -- ServerStorage is invisible to the
-- client, so the model must also live in ReplicatedStorage; a
-- Workspace/MuseGenerated preview clone is accepted as a last
-- resort. The clone is welded part-by-part to the server tool's
-- Handle, so equip/unequip, hub/job travel, driving (server
-- unequips) and respawn all follow the real tool with no extra
-- state machine. The part-built gun is hidden locally while the
-- hero is attached; absent/failed hero = part-built gun completely
-- unchanged (fallback). Other players still see the part-built
-- server gun; only the local player's held/viewmodel gun, stream
-- origin (hero nozzle tip) and hose inlet (hero rear connector)
-- change. Spray feel preserved: same input, same stream rig, same
-- shoulder recoil below; hero adds aim-to-mouse/camera, trigger
-- squeeze + nozzle twist when segmented, recoil kick and walk bob.
----------------------------------------------------------------------
do
	local G = {
		source = nil, sourceName = nil, sourceVer = -1, failedSource = nil,
		tool = nil, handle = nil, clone = nil, parts = {}, hidden = {},
		active = false, aimCF = CFrame.new(), tipLocal = nil,
		inletLocal = nil, cap = nil, capLocal = nil, capKey = nil,
		yaw = 0, pitch = 0, roll = 0, recoilAmt = 0, triggerAmt = 0,
		spin = 0, bobPhase = 0, scanAcc = 99, rescanAcc = 0,
		firstPerson = false, liftY = 0,
	}
	state._heroGun = G -- QA/debug introspection (source, segments, tip)
	local TIP_COLORS = { -- mirrors server NOZZLE_TIP_COLORS
		fan = Color3.fromRGB(120, 200, 240), jet = Color3.fromRGB(240, 160, 60),
		turbo = Color3.fromRGB(220, 60, 60), surface = Color3.fromRGB(90, 200, 120),
	}
	local BASES = { "Hero_PressureWasherGun", "Hero_PWGun",
		"MuseGenTest_PressureWasherGun" }

	local function versionOf(childName, base)
		if childName == base then return 0 end
		if string.sub(childName, 1, #base + 2) == base .. "_v" then
			local digits = string.sub(childName, #base + 3)
			if string.match(digits, "^%d+$") then return tonumber(digits) end
		end
		return nil
	end

	-- Highest _vN across RS/MuseModels (every duplicate folder),
	-- RS direct children, then Workspace/MuseGenerated preview.
	local function findSource()
		local best, bestVer, bestRank = nil, -1, -1
		local function consider(child, rank)
			if not (child:IsA("Model") or child:IsA("BasePart")) then return end
			for bi, base in ipairs(BASES) do
				local ver = versionOf(child.Name, base)
				if ver then
					local r = rank * 10 - bi
					if ver > bestVer or (ver == bestVer and r > bestRank) then
						best, bestVer, bestRank = child, ver, r
					end
					return
				end
			end
		end
		for _, folder in ipairs(ReplicatedStorage:GetChildren()) do
			if folder.Name == "MuseModels" or folder.Name == "MuseIconModels" then
				for _, child in ipairs(folder:GetChildren()) do consider(child, 3) end
			else
				consider(folder, 2)
			end
		end
		local preview = workspace:FindFirstChild("MuseGenerated")
		if preview then
			for _, child in ipairs(preview:GetChildren()) do consider(child, 1) end
		end
		return best, bestVer
	end

	-- Segment of a part: MuseAnimPart attribute or name, walking up
	-- through group Models (segmented generation returns a Model per
	-- group holding a generically-named MeshPart; the plugin tags
	-- both, but a hand-copied model may only carry group names).
	local function segmentOf(part, root)
		local node = part
		while node do
			local tag = nil
			pcall(function() tag = node:GetAttribute("MuseAnimPart") end)
			local name = string.lower(tostring(tag or node.Name))
			for _, seg in ipairs({ "nozzle", "trigger", "lance", "body",
				"grip", "hose", "connector" }) do
				if string.find(name, seg, 1, true) then return seg end
			end
			if node == root then break end
			node = node.Parent
		end
		return nil
	end

	local function teardown()
		for _, h in ipairs(G.hidden) do
			pcall(function()
				if h.part.Parent then
					h.part.Transparency = h.transp
					h.part.CastShadow = h.shadow
				end
			end)
		end
		G.hidden = {}
		if G.clone then pcall(function() G.clone:Destroy() end) end
		for _, att in ipairs(G.attachments or {}) do
			pcall(function() att:Destroy() end)
		end
		G.attachments = {}
		G.clone, G.parts, G.cap, G.capLocal, G.capKey = nil, {}, nil, nil, nil
		G.tipLocal, G.inletLocal, G.active = nil, nil, false
	end

	-- Hide every non-hero part of the tool (part-built gun + handle);
	-- rescanned periodically in case the server adds parts in place.
	local function hidePartBuilt()
		if not G.tool or not G.clone then return end
		local heroSet = {}
		for _, rec in ipairs(G.parts) do heroSet[rec.part] = true end
		if G.cap then heroSet[G.cap] = true end
		local already = {}
		for _, h in ipairs(G.hidden) do already[h.part] = true end
		for _, d in ipairs(G.tool:GetDescendants()) do
			if d:IsA("BasePart") and not heroSet[d] and not already[d] then
				table.insert(G.hidden, { part = d,
					transp = d.Transparency, shadow = d.CastShadow })
				d.Transparency = 1
				pcall(function() d.CastShadow = false end)
			end
		end
	end

	-- Build the hero clone onto the current tool. Returns true on
	-- success; any failure leaves the part-built gun untouched.
	local function build(source, tool, handle)
		teardown()
		local ok, err = pcall(function()
			local clone = source:Clone()
			clone.Name = "HeroGun"
			pcall(function() clone:SetAttribute("MuseHeroGun", true) end)
			local parts = {}
			if clone:IsA("BasePart") then table.insert(parts, clone) end
			for _, d in ipairs(clone:GetDescendants()) do
				if d:IsA("BasePart") then
					table.insert(parts, d)
				elseif d:IsA("Script") or d:IsA("LocalScript") then
					d:Destroy()
				end
			end
			if #parts == 0 then error("hero gun has no parts") end

			-- Segment centres + stored-space corners.
			local segSum, segCount, corners = {}, {}, {}
			local tipAttPos = nil
			for _, p in ipairs(parts) do
				local seg = segmentOf(p, clone)
				if seg then
					segSum[seg] = (segSum[seg] or Vector3.zero) + p.CFrame.Position
					segCount[seg] = (segCount[seg] or 0) + 1
				end
				local s = p.Size / 2
				for _, sx in ipairs({ -1, 1 }) do
					for _, sy in ipairs({ -1, 1 }) do
						for _, sz in ipairs({ -1, 1 }) do
							table.insert(corners, p.CFrame:PointToWorldSpace(
								Vector3.new(sx * s.X, sy * s.Y, sz * s.Z)))
						end
					end
				end
			end
			for _, d in ipairs(clone:GetDescendants()) do
				if d:IsA("Attachment") and (d.Name == "NozzleTip"
					or d.Name == "Tip" or d.Name == "Muzzle") then
					tipAttPos = d.WorldPosition
					break
				end
			end
			local function segCenter(seg)
				if segSum[seg] then return segSum[seg] / segCount[seg] end
				return nil
			end
			local bodyC, nozzleC = segCenter("body"), segCenter("nozzle")
			local lanceC, triggerC = segCenter("lance"), segCenter("trigger")
			local gripC = segCenter("grip")
			local hoseC = segCenter("hose") or segCenter("connector")

			-- Forward: nozzle/lance/tip relative to body, else the
			-- longest stored bbox axis (single-mesh fallback).
			local forward = nil
			local function dirTo(a, b)
				if a and b and (a - b).Magnitude > 0.05 then
					return (a - b).Unit
				end
				return nil
			end
			forward = dirTo(tipAttPos, bodyC) or dirTo(nozzleC, bodyC)
				or dirTo(lanceC, bodyC) or dirTo(nozzleC, triggerC)
				or dirTo(tipAttPos, triggerC)
			if not forward then
				local lo = Vector3.new(math.huge, math.huge, math.huge)
				local hi = -lo
				for _, c in ipairs(corners) do
					lo = Vector3.new(math.min(lo.X, c.X),
						math.min(lo.Y, c.Y), math.min(lo.Z, c.Z))
					hi = Vector3.new(math.max(hi.X, c.X),
						math.max(hi.Y, c.Y), math.max(hi.Z, c.Z))
				end
				local size = hi - lo
				if size.X >= size.Y and size.X >= size.Z then
					forward = Vector3.new(1, 0, 0)
				elseif size.Z >= size.Y then
					forward = Vector3.new(0, 0, -1)
				else
					forward = Vector3.new(0, 0, -1)
				end
			end
			-- Up: trigger hangs below the body; else world up.
			local up = nil
			if triggerC and bodyC then
				local down = triggerC - bodyC
				down = down - forward * down:Dot(forward)
				if down.Magnitude > 0.05 then up = -down.Unit end
			end
			if not up then
				local hint = Vector3.new(0, 1, 0)
				hint = hint - forward * hint:Dot(forward)
				if hint.Magnitude < 0.05 then hint = Vector3.new(0, 0, 1)
					- forward * forward.Z end
				up = hint.Unit
			end
			local right = up:Cross(-forward).Unit
			up = (-forward):Cross(right).Unit

			-- Extents along the gun axes.
			local function projRange(axis)
				local lo, hi = math.huge, -math.huge
				for _, c in ipairs(corners) do
					local v = c:Dot(axis)
					lo, hi = math.min(lo, v), math.max(hi, v)
				end
				return lo, hi
			end
			local fLo, fHi = projRange(forward)
			local uLo, uHi = projRange(up)
			local rLo, rHi = projRange(right)
			local len, height, width = fHi - fLo, uHi - uLo, rHi - rLo
			if len < 0.05 then error("hero gun degenerate") end
			-- Scale to held-gun size (part-built tip sits ~5.3 studs
			-- ahead of the hand; hero chunkier/shorter reads better
			-- in first person and pokes through walls less).
			local scale = math.min(4.8 / len, 2.1 / math.max(height, 0.05),
				2.4 / math.max(width, 0.05))
			scale = clamp(scale, 0.05, 20)

			-- Grip anchor: grip segment, else just behind the
			-- trigger low on the body, else rear-quarter bottom.
			local anchorF = fLo + len * 0.26
			if triggerC then
				anchorF = clamp(triggerC:Dot(forward) - len * 0.10,
					fLo + len * 0.12, fLo + len * 0.45)
			end
			local anchor = right * ((rLo + rHi) / 2)
				+ up * (uLo + height * 0.16) + forward * anchorF
			if gripC then anchor = gripC end

			local function toLocal(point)
				local d = point - anchor
				return Vector3.new(d:Dot(right), d:Dot(up),
					-d:Dot(forward)) * scale
			end
			-- Nozzle tip: attachment, else nozzle segment front face,
			-- else model front tip at bbox centre height.
			local tipPoint = tipAttPos
			if not tipPoint and nozzleC then
				local nfHi = -math.huge
				for _, p in ipairs(parts) do
					if segmentOf(p, clone) == "nozzle" then
						local s = p.Size / 2
						for _, sx in ipairs({ -1, 1 }) do
							for _, sy in ipairs({ -1, 1 }) do
								for _, sz in ipairs({ -1, 1 }) do
									local c = p.CFrame:PointToWorldSpace(
										Vector3.new(sx * s.X, sy * s.Y, sz * s.Z))
									nfHi = math.max(nfHi, c:Dot(forward))
								end
							end
						end
					end
				end
				tipPoint = nozzleC + forward * (nfHi - nozzleC:Dot(forward))
			end
			if not tipPoint then
				tipPoint = right * ((rLo + rHi) / 2)
					+ up * ((uLo + uHi) / 2) + forward * fHi
			end
			G.tipLocal = toLocal(tipPoint)
			-- Hose inlet: hose/connector segment, else low rear face.
			local inletPoint = hoseC or (right * ((rLo + rHi) / 2)
				+ up * (uLo + height * 0.22) + forward * fLo)
			G.inletLocal = toLocal(inletPoint)
			-- Barrel axis ~1.15 above the hand like the part-built gun.
			G.liftY = clamp(1.15 - G.tipLocal.Y, -0.35, 0.65)
			G.segments = {}
			for seg in pairs(segCount) do G.segments[seg] = segCount[seg] end
			G.scale = scale

			-- Weld every part to the Handle in gun-local space
			-- (forward = -Z, up = +Y, anchor/grip at origin).
			local basis = CFrame.fromMatrix(anchor, right, up, -forward)
			local basisInv = basis:Inverse()
			clone.Parent = tool
			G.clone, G.parts = clone, {}
			for _, p in ipairs(parts) do
				local localCF = basisInv * p.CFrame
				local scaledCF = CFrame.new(localCF.Position * scale)
					* localCF.Rotation
				p.Size = p.Size * scale
				p.Anchored = false
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				pcall(function() p.Massless = true end)
				local weld = Instance.new("Weld")
				weld.Name = "HeroGunWeld"
				weld.Part0 = handle
				weld.Part1 = p
				weld.C0 = scaledCF
				weld.C1 = CFrame.new()
				weld.Parent = p
				local rec = { part = p, weld = weld, localCF = scaledCF,
					seg = segmentOf(p, clone), transp = p.Transparency }
				-- Animation pivots in gun-local space.
				if rec.seg == "trigger" and triggerC then
					rec.pivot = toLocal(triggerC + up * (height * 0.18))
				elseif rec.seg == "nozzle" and nozzleC then
					rec.pivot = toLocal(nozzleC)
				end
				table.insert(G.parts, rec)
			end
			-- Nozzle-upgrade tip cap: shape + colour per nozzle
			-- (fan wedge / jet cone / turbo ball / surface disc),
			-- foam-white while the foam cannon is on. The generated
			-- nozzle segment itself keeps its texture/colours.
			local cap = Instance.new("Part")
			cap.Name = "HeroNozzleCap"
			cap.Anchored = false
			cap.CanCollide = false
			cap.CanQuery = false
			cap.CanTouch = false
			pcall(function() cap.Massless = true end)
			cap.Material = Enum.Material.Metal
			cap.Parent = clone
			local capWeld = Instance.new("Weld")
			capWeld.Name = "HeroGunWeld"
			capWeld.Part0 = handle
			capWeld.Part1 = cap
			capWeld.C1 = CFrame.new()
			capWeld.Parent = cap
			G.cap, G.capWeld, G.capKey = cap, capWeld, nil
			-- Mirror attachments for inspection/other systems.
			for _, spec in ipairs({ { "HeroNozzleTip", G.tipLocal },
				{ "HeroHoseInlet", G.inletLocal } }) do
				local att = Instance.new("Attachment")
				att.Name = spec[1]
				att.Position = spec[2]
				att.Parent = handle
				G.attachments = G.attachments or {}
				table.insert(G.attachments, att)
				if spec[1] == "HeroNozzleTip" then G.tipAtt = att
				else G.inletAtt = att end
			end
			hidePartBuilt()
		end)
		if not ok then
			teardown()
			G.failedSource = source
			G.buildError = tostring(err)
			return false
		end
		G.failedSource = nil
		G.buildError = nil
		return true
	end

	local function refreshCap()
		if not G.cap or not G.tipLocal then return end
		local key = tostring(state.nozzle) .. (state.foamOn and ":foam" or "")
		if key == G.capKey then return end
		G.capKey = key
		local color = state.foamOn and COL.foam
			or (TIP_COLORS[state.nozzle] or TIP_COLORS.fan)
		G.cap.Color = color
		local tip = G.tipLocal
		if state.nozzle == "jet" then
			G.cap.Shape = Enum.PartType.Cylinder
			G.cap.Size = Vector3.new(0.6, 0.34, 0.34)
			G.capLocal = CFrame.new(tip + Vector3.new(0, 0, -0.18))
				* CFrame.Angles(0, math.rad(90), 0)
		elseif state.nozzle == "turbo" then
			G.cap.Shape = Enum.PartType.Ball
			G.cap.Size = Vector3.new(0.62, 0.62, 0.62)
			G.capLocal = CFrame.new(tip + Vector3.new(0, 0, -0.1))
		elseif state.nozzle == "surface" then
			G.cap.Shape = Enum.PartType.Cylinder
			G.cap.Size = Vector3.new(0.26, 1.45, 1.45)
			G.capLocal = CFrame.new(tip + Vector3.new(0, 0, -0.16))
				* CFrame.Angles(0, math.rad(90), 0)
		else -- fan wedge
			G.cap.Shape = Enum.PartType.Block
			G.cap.Size = Vector3.new(0.68, 0.24, 0.44)
			G.capLocal = CFrame.new(tip + Vector3.new(0, 0, -0.14))
		end
	end

	function state._heroGunTipPos()
		if G.active and G.handle and G.tipLocal then
			return G.handle.CFrame * (G.aimCF * G.tipLocal)
		end
		return nil
	end
	function state._heroGunInletPos()
		if G.active and G.handle and G.inletLocal then
			return G.handle.CFrame * (G.aimCF * G.inletLocal)
		end
		return nil
	end

	function state._updateHeroGun(dt)
		dt = dt or 0.016
		-- Source scan (throttled): a higher _vN appearing in
		-- ReplicatedStorage swaps the held gun live.
		G.scanAcc = G.scanAcc + dt
		if G.scanAcc >= 1.5 then
			G.scanAcc = 0
			local src, ver = findSource()
			if src and src ~= G.source then
				G.source, G.sourceName, G.sourceVer = src, src.Name, ver
				G.failedSource = nil
				if G.clone then teardown() end
			end
		end
		if not G.source or G.source == G.failedSource then
			G.active = false
			return
		end
		local equipped, tool = wandEquipped()
		if not tool then tool = wandInBackpack() end
		local handle = tool and tool:FindFirstChild("Handle")
		if tool ~= G.tool or handle ~= G.handle then
			teardown()
			G.tool, G.handle = tool, handle
			G.yaw, G.pitch, G.roll = 0, 0, 0
		end
		if not tool or not handle then
			G.active = false
			return
		end
		if not G.clone then
			if not build(G.source, tool, handle) then
				G.active = false
				return
			end
		end
		G.rescanAcc = G.rescanAcc + dt
		if G.rescanAcc >= 0.75 then
			G.rescanAcc = 0
			hidePartBuilt()
		end
		refreshCap()

		local driving = state.truck and state.truck.driving
		local wasActive = G.active
		G.active = equipped and not driving
		if G.active ~= wasActive then
			-- Driving with the tool somehow still equipped: hide
			-- the hero too (part-built already hidden) for a clean
			-- cab view; restore on exit.
			for _, rec in ipairs(G.parts) do
				rec.part.Transparency = G.active and rec.transp or 1
			end
			if G.cap then G.cap.Transparency = G.active and 0 or 1 end
		end
		if not G.active then return end

		-- First vs third person (camera at the head = first).
		local cam = camera()
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		G.firstPerson = cam ~= nil and head ~= nil
			and (cam.CFrame.Position - head.Position).Magnitude < 1.6

		-- Aim: gun tracks the mouse ray (touch / centre-screen ray
		-- while spraying on touch), clamped and smoothed. Full
		-- strength spraying, relaxed at the hub / idle on site,
		-- neutral while a panel is open.
		local targetYaw, targetPitch = 0, 0
		if cam and not openPanel then
			local vp = cam.ViewportSize
			local sx, sy = vp.X / 2, vp.Y / 2
			local touchDevice = false
			pcall(function() touchDevice = UserInputService.TouchEnabled == true end)
			if not touchHeld and not touchDevice then
				local m = mousePos()
				sx, sy = m.X, m.Y
			end
			local dir = cam.CFrame.LookVector
			local okRay, ray = pcall(function()
				return cam:ViewportPointToRay(sx, sy)
			end)
			if okRay and ray and ray.Origin and ray.Direction then
				local target = ray.Origin + ray.Direction * 35
				local delta = target - handle.CFrame.Position
				if delta.Magnitude > 0.1 then dir = delta.Unit end
			end
			local localDir = handle.CFrame:VectorToObjectSpace(dir)
			if localDir.Magnitude > 0.01 then
				localDir = localDir.Unit
				targetYaw = clamp(math.atan2(-localDir.X, -localDir.Z),
					-0.55, 0.55)
				targetPitch = clamp(math.asin(clamp(localDir.Y, -1, 1)),
					-0.5, 0.65)
			end
			local strength = spraying and 1
				or (state.location == "hub" and 0.35 or 0.55)
			targetYaw, targetPitch = targetYaw * strength,
				targetPitch * strength
		end
		local aimLerp = clamp(dt * (spraying and 11 or 6), 0, 1)
		G.yaw = lerp(G.yaw, targetYaw, aimLerp)
		G.pitch = lerp(G.pitch, targetPitch, aimLerp)

		-- Walk bob + strafe roll + idle breathing; recoil kick
		-- while spraying (shoulder recoil below still runs too).
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local vel = hrp and hrp.AssemblyLinearVelocity
		if typeof(vel) ~= "Vector3" then vel = Vector3.zero end
		local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
		local moveFrac = clamp(speed / 16, 0, 1.4)
		G.bobPhase = G.bobPhase + dt * (4 + speed * 0.85)
		local bobAmp = (G.firstPerson and 0.6 or 1)
			* (settings.reducedMotion and 0.1 or 1)
		local bobY = math.sin(G.bobPhase * 2) * 0.04 * moveFrac * bobAmp
			+ math.sin(os.clock() * 1.6) * 0.012 * bobAmp
		local bobX = math.cos(G.bobPhase) * 0.03 * moveFrac * bobAmp
		local localVel = hrp and hrp.CFrame:VectorToObjectSpace(vel)
			or Vector3.zero
		G.roll = lerp(G.roll,
			clamp(-localVel.X * 0.006, -0.07, 0.07), clamp(dt * 6, 0, 1))
		G.recoilAmt = lerp(G.recoilAmt, spraying and 1 or 0,
			clamp(dt * 14, 0, 1))
		-- 47Hz jitter aliases at 60fps and is exactly what
		-- reduced-motion exists to remove: off, not scaled
		local jitter = (spraying and not settings.reducedMotion)
			and math.sin(os.clock() * 47) * 0.008 * G.recoilAmt or 0
		G.aimCF = CFrame.new(bobX, G.liftY + bobY, 0.1 + G.recoilAmt * 0.09)
			* CFrame.Angles(G.pitch + G.recoilAmt * 0.045 + jitter,
				G.yaw, G.roll)

		if G.tipAtt and G.tipLocal then
			G.tipAtt.Position = G.aimCF * G.tipLocal
		end
		if G.inletAtt and G.inletLocal then
			G.inletAtt.Position = G.aimCF * G.inletLocal
		end

		-- Trigger squeeze + turbo nozzle twist (segmented models).
		G.triggerAmt = lerp(G.triggerAmt, spraying and 1 or 0,
			clamp(dt * 18, 0, 1))
		if spraying and state.nozzle == "turbo" then
			G.spin = G.spin + dt * 22
		end
		for _, rec in ipairs(G.parts) do
			local extra = nil
			if rec.seg == "trigger" and rec.pivot
				and G.triggerAmt > 0.003 then
				extra = CFrame.new(rec.pivot)
					* CFrame.Angles(-0.32 * G.triggerAmt, 0, 0)
					* CFrame.new(-rec.pivot)
			elseif rec.seg == "nozzle" and rec.pivot and G.spin ~= 0 then
				extra = CFrame.new(rec.pivot)
					* CFrame.Angles(0, 0, G.spin)
					* CFrame.new(-rec.pivot)
			end
			rec.weld.C0 = extra and (G.aimCF * extra * rec.localCF)
				or (G.aimCF * rec.localCF)
		end
		if G.cap and G.capWeld and G.capLocal then
			if state.nozzle == "turbo" and G.spin ~= 0 and G.tipLocal then
				local spinCF = CFrame.new(G.tipLocal)
					* CFrame.Angles(0, 0, G.spin)
					* CFrame.new(-G.tipLocal)
				G.capWeld.C0 = G.aimCF * spinCF * G.capLocal
			else
				G.capWeld.C0 = G.aimCF * G.capLocal
			end
		end
	end
end

----------------------------------------------------------------------
-- Recoil: kick the shoulder (and grip) motors while spraying.
-- R15: UpperTorso/RightShoulder. R6: Torso/"Right Shoulder".
----------------------------------------------------------------------

local recoil = 0
local recoilMotors = {}
local recoilChar = nil

local function findRecoilMotors()
	recoilMotors = {}
	local char = player.Character
	recoilChar = char
	if not char then return end
	local upper = char:FindFirstChild("UpperTorso")
	local torso = char:FindFirstChild("Torso")
	local shoulder = (upper and upper:FindFirstChild("RightShoulder"))
		or (torso and torso:FindFirstChild("Right Shoulder"))
	if shoulder and shoulder:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = shoulder, strength = 1, role = "shoulder" })
	end
	local rUpper = char:FindFirstChild("RightUpperArm")
	local elbow = rUpper and rUpper:FindFirstChild("RightElbow")
	if elbow and elbow:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = elbow, strength = 0.5, role = "elbow" })
	end
	local rHand = char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")
	local grip = rHand and (rHand:FindFirstChild("RightGrip") or rHand:FindFirstChild("Right Grip"))
	if grip and grip:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = grip, strength = 0.7, role = "grip" })
	end
	-- Two-hand brace (Animation round 2): left arm comes up to
	-- the fore-grip while the wand is equipped instead of hanging
	-- in default idle. Fixed Motor6D offsets, NOT IK -- the hand
	-- will not land exactly on the lance on every avatar scale,
	-- so angles stay modest (brace, not a locked grip) and the
	-- whole pose blends in/out. Sign follows the right-arm aim
	-- convention above (-X raises forward); QC must Play-check
	-- hand-vs-lance at player height before calling this done.
	local lShoulder = (upper and upper:FindFirstChild("LeftShoulder"))
		or (torso and torso:FindFirstChild("Left Shoulder"))
	if lShoulder and lShoulder:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = lShoulder, strength = 1, role = "lshoulder" })
	end
	local lUpper = char:FindFirstChild("LeftUpperArm")
	local lElbow = lUpper and lUpper:FindFirstChild("LeftElbow")
	if lElbow and lElbow:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = lElbow, strength = 1, role = "lelbow" })
	end
end

connect(RunService, "Stepped", function(timeArg, dtArg)
	-- Real signature is (time, deltaTime); tolerate either being absent.
	local dt = dtArg or 0.016
	if dt > 1 then dt = 0.016 end
	local target = spraying and 1 or 0
	recoil = lerp(recoil, target, clamp(dt * 14, 0, 1))
	-- crew4 aim pose: the part-built gun now tracks the camera
	-- pitch (relaxed idle, full while spraying) instead of hanging
	-- at the default tool angle. The hero gun aims itself via its
	-- aimCF, so it only gets recoil here.
	local equipped = wandEquipped()
	local heroActive = state._heroGun and state._heroGun.active
	local aimAmt = (equipped and not heroActive and not openPanel)
		and (spraying and 1 or 0.55) or 0
	state._gunAimAmt = lerp(state._gunAimAmt or 0, aimAmt, clamp(dt * 8, 0, 1))
	-- grip brace: full while spraying, relaxed hold equipped,
	-- released for panels/driving; pose itself is not motion, so
	-- reduced-motion keeps the brace and only kills jitter/sway
	local driving = state.truck and state.truck.driving
	local gripTarget = (equipped and not openPanel and not driving)
		and (spraying and 1 or 0.55) or 0
	state._gripAmt = lerp(state._gripAmt or 0, gripTarget, clamp(dt * 7, 0, 1))
	local camPitch = 0
	local cam = camera()
	if cam then
		camPitch = clamp(math.asin(clamp(cam.CFrame.LookVector.Y, -1, 1)), -0.65, 0.65)
	end
	state._gunAimPitch = lerp(state._gunAimPitch or 0, camPitch, clamp(dt * 10, 0, 1))
	if recoil < 0.003 and not spraying and state._gunAimAmt < 0.01
		and (state._gripAmt or 0) < 0.01 then
		if #recoilMotors > 0 then
			for _, entry in ipairs(recoilMotors) do
				pcall(function() entry.motor.Transform = CFrame.new() end)
			end
			recoilMotors = {}
		end
		return
	end
	if #recoilMotors == 0 or recoilChar ~= player.Character then
		findRecoilMotors() -- respawn: old motors belong to old char
	end
	local t = os.clock()
	local aimShare = { shoulder = 0.55, elbow = 0.25, grip = 0.35 }
	local gripAmt = state._gripAmt or 0
	for _, entry in ipairs(recoilMotors) do
		if entry.role == "lshoulder" or entry.role == "lelbow" then
			-- brace toward the fore-grip + follow aim pitch a
			-- share, so the left hand tracks the lance up/down
			local pitch = -(state._gunAimPitch or 0) * 0.45 * gripAmt
			local rx, rz
			if entry.role == "lshoulder" then
				rx, rz = -0.78 * gripAmt + pitch, 0.38 * gripAmt
			else
				rx, rz = -0.62 * gripAmt + pitch * 0.5, 0.16 * gripAmt
			end
			pcall(function()
				entry.motor.Transform = CFrame.Angles(rx, 0, rz)
			end)
		else
			local s = entry.strength * recoil
			-- reduced-motion: jitter/sway off, steady kick halved
			local rm = settings.reducedMotion
			local kick = math.rad(4.5) * s * (rm and 0.4 or 1)
				+ (rm and 0 or math.sin(t * 47) * math.rad(0.7) * s)
			local sway = rm and 0 or math.sin(t * 31) * math.rad(0.9) * s
			local aim = -(state._gunAimPitch or 0)
				* (aimShare[entry.role] or 0.3) * state._gunAimAmt
			pcall(function()
				entry.motor.Transform = CFrame.Angles(
					aim - kick - (state._aimPitch or 0) * 0.8 * s, sway, math.rad(1.5) * s)
			end)
		end
	end
end)

----------------------------------------------------------------------
-- Per-frame: aim, FX, throttled SprayAim, crosshair, HUD animation,
-- other players' streams, responsive scale.
----------------------------------------------------------------------

local ringSize = 20
local lastViewport = Vector2.new(0, 0)

local function updateScale()
	local cam = camera()
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X == lastViewport.X and vp.Y == lastViewport.Y then return end
	lastViewport = vp
	-- Design at 1280x720; shrink for phones, cap growth on big screens.
	-- Landscape-safe: scale off the smaller constraint.
	-- DEEP4 portrait: 0.30 scale made JOBS a 35x17px target and the
	-- objective text ~5px on a 390px phone. Narrow screens scale to a
	-- 700-unit design width instead (panels are <=660 wide, so they
	-- still fit) and the centre stack drops below the top row.
	local portrait = vp.X < 760 and vp.Y > vp.X
	local s
	if portrait then
		s = clamp(vp.X / 700, 0.35, 0.85) -- UI10: 0.42 floor clipped <294px portrait (design <700)
	else
		s = clamp(math.min(vp.X / 1280, vp.Y / 720), 0.25, 1.15) -- UI10: 0.30 floor clipped <384px-wide windows
	end
	state._portrait = portrait
	state._designH = vp.Y / s
	uiScale.Scale = s
	-- Counter-scale the root (see 64 note): UIScale multiplies
	-- scale-based positions too, so a 1x1 root at scale 1.15 pushes
	-- every right/bottom anchor 15% off-screen (Bobby's missing JOBS).
	-- Root at 1/s makes the scaled root exactly viewport-sized.
	root.Size = UDim2.fromScale(1 / s, 1 / s)
	if state._toastWrap then -- UI12 toast layer: same counter-scale
		state._toastWrap.Size = UDim2.fromScale(1 / s, 1 / s)
		state._toastScale.Scale = s
	end
	-- Top row clears the Roblox topbar in SCREEN px at any scale:
	-- 64 design units is 74px at ultrawide scale but only 20px on a
	-- portrait phone (scale 0.30), so grow the offset as scale shrinks.
	local topY = math.max(64, 62 / s)
	state._topY = topY
	topLeft.Position = UDim2.fromOffset(14, topY)
	-- CREW-B portrait stack: coins panel is 134 tall, so stackY=96
	-- laid the objective pill over its NEXT-goal row. 146 clears it;
	-- env/location/coop centre pieces move to the portrait bottom
	-- stack / below the minimap instead of piling onto the
	-- objective card + minimap (geometry-audited 390x844/360x800).
	local stackY = portrait and 96 or 0 -- UI16 objective below compact coins/JOBS row
	objective.Parent.Position = UDim2.new(0.5, -210, 0, topY + stackY)
	-- Declutter: whole centre stack rides topY so small viewports
	-- (topY grows as scale shrinks) never overlap objective/env/
	-- location/coop pills into one unreadable pile.
	if settings.R8 and settings.R8.pill then
		-- landscape env pill sits left of centre: centred, it ran
		-- under the CO-OP button at 1280 design width (now that the
		-- env merge fix makes it actually appear)
		settings.R8.pill.Position = portrait
			and UDim2.new(0.5, -180, 1, -436)
			or UDim2.new(0.5, -360, 0, topY + 124) -- UI18 below 116-tall objective card
	end
	if settings.R8 and settings.R8.btn then
		-- TROPHIES was at right-214/top132: the WorkerE objective
		-- card (right-328..-20, top140) covered ~90% of it and ate
		-- its clicks. It joins the CO-OP/PRESTIGE column landscape,
		-- and sits under the minimap portrait.
		settings.R8.btn.Position = portrait
			and UDim2.fromOffset(80, topY + 398)
			or UDim2.new(1, -596, 0, topY + 204) -- UI16 below coop/prestige
	end
	if V6.locationBanner then
		V6.locationBanner.Position = portrait
			and UDim2.new(0.5, -220, 1, -510) -- above env pill/tutorial
			-- landscape: below env/coop pills, clear of the
			-- CO-OP/PRESTIGE/TROPHIES column (was topY+108, on top
			-- of prestige for its whole 2.6s at 1280 design)
			or UDim2.new(0.5, -220, 0, topY + 252) -- UI16 clear of trophies column
	end
	if state._coopUI and state._coopUI.pill then
		if portrait then
			-- UI11: pill at (350, topY+649) sat ON the job card
			-- (x380..680 portrait) for the whole job, and the centred
			-- popup covered its FINISH half. Pill now rides under the
			-- card (right column, above SPRAY); popup scales to the
			-- 360-wide left column so it never crosses the card.
			state._coopUI.pill.Size = UDim2.fromOffset(300, 32)
			state._coopUI.pillText.Size = UDim2.fromOffset(276, 32)
			state._coopUI.pill.Position = UDim2.new(1, -320, 1, -280)
			state._coopUI.popup.Position = UDim2.fromOffset(14, topY + 626)
			if state._coopUI.popupScale then
				state._coopUI.popupScale.Scale = 360 / 420
			end
			-- picker panel: left column under minimap (its close X
			-- was under the objective card at right-362)
			state._coopUI.panel.Position = UDim2.fromOffset(8, topY + 398)
		else
			-- left of centre, clear of TROPHIES at 1280 design
			state._coopUI.pill.Size = UDim2.fromOffset(320, 32)
			state._coopUI.pillText.Size = UDim2.fromOffset(296, 32)
			state._coopUI.pill.Position = UDim2.fromOffset(14, topY + 384) -- UI18 left column under rail, clear of talk chip/objective
			state._coopUI.popup.Position = UDim2.new(0.5, -210, 0, topY + 242)
			if state._coopUI.popupScale then
				state._coopUI.popupScale.Scale = 1
			end
			-- CREW-PW-UI8: clamp inside the bottom edge (phone
			-- landscape topY+220+424 ran 38 units off, LEAVE clipped)
			state._coopUI.panel.Position = UDim2.new(1, -702, 0,
				math.min(topY + 220, state._designH - 438))
		end
	end
	-- CREW-PW-UI8: modal tops never under the topbar. Centred on tall
	-- screens; on short ones (phone landscape DH=720, topY~114) the
	-- 520/540-tall panels shift down so title + close X stay tappable
	-- (bottom still clears: 114+540=654 < 720).
	for _, p in ipairs(state._modalPanels or {}) do
		local pw, ph = p.Size.X.Offset, p.Size.Y.Offset
		p.Position = UDim2.new(0.5, -pw / 2, 0,
			math.max(state._designH / 2 - ph / 2, topY))
	end
	if state._wePanel then -- WORKERS/CAREER manage panel, same clamp
		local pw, ph = state._wePanel.Size.X.Offset, state._wePanel.Size.Y.Offset
		state._wePanel.Position = UDim2.new(0.5, -pw / 2, 0,
			math.max(state._designH / 2 - ph / 2, topY))
	end
	if state._weCard then
		-- UI11: worker card stayed centred on short screens, sliding
		-- under the Roblox topbar (ui_audit modelled the clamp the
		-- client never applied -- audit passed, card clipped).
		local cw, ch = state._weCard.Size.X.Offset, state._weCard.Size.Y.Offset
		state._weCard.Position = UDim2.new(0.5, -cw / 2, 0,
			math.max(state._designH / 2 - ch / 2, topY))
	end
	jobsBtn.Position = UDim2.new(1, -420, 0, topY) -- UI16
	shopBtn.Position = UDim2.new(1, -214, 0, topY)
	settingsBtn.Position = UDim2.new(1, -76, 0, topY)
	-- CO-OP/PRESTIGE sit LEFT of TAKE A JOB (landscape) or under the
	-- minimap (portrait) -- never under the objective card, which
	-- owns the right column below the button row.
	if portrait then
		-- below the rail, which now rides topY (ends topY+470)
		state._coopBtn.Position = UDim2.fromOffset(14, topY + 482)
		state._prestigeBtn.Position = UDim2.fromOffset(14, topY + 534)
	else
		state._coopBtn.Position = UDim2.new(1, -596, 0, topY + 100) -- UI16 below objective
		state._prestigeBtn.Position = UDim2.new(1, -596, 0, topY + 152)
	end
	banner.Position = portrait
		and UDim2.new(0.5, -260, 1, -510)
		or UDim2.new(0.5, -260, 0, topY + 252) -- UI16
	-- DEEP4 portrait bottom stack: tank/tutorial lift above the nozzle
	-- bar instead of overlapping it on a 700-unit-wide design space.
	tankPanel.Position = UDim2.new(0, 14, 1, portrait and -196 or -98) -- UI16 bottom bar
	-- CREW-PW-UI9: tutorial/toast/chip/env/location stack is owned
	-- by state._stackLayout (portrait env/location/banner positions
	-- set above are overwritten there; landscape ones stand).
	if state._stackLayout then state._stackLayout() end
	-- CREW-PW-UI9 job-card/hotbar kiss: centred 688 hotbar right
	-- edge (DW/2+344) crossed the job card left edge (DW-320) by
	-- 24 units at 1280 design width, covering the FOAM button's
	-- right end under the card corner. Shift left just enough to
	-- touch, never into the tank (right edge 266, so x >= 272).
	nozzleBar.Position = portrait and UDim2.new(0.5, -344, 1, -98)
		or UDim2.new(0, math.max(272,
			math.min(vp.X / s / 2 - 344, vp.X / s - 1008)), 1, -98)
	if refreshHUD then pcall(refreshHUD) end -- job-card top for this viewport
	local touch = false
	pcall(function() touch = UserInputService.TouchEnabled == true end)
	V6.sprayBtnBase = touch or vp.X < 760
	-- portrait: SPRAY shrinks and sits above the hotbar's right end
	-- (the 688-wide hotbar leaves no room beside it at 700 design)
	if portrait then
		sprayBtn.Size = UDim2.fromOffset(104, 104)
		sprayBtn.Position = UDim2.new(1, -118, 1, -214)
	else
		-- CREW-PW-UI9: 132 SPRAY at bottom-right sat ON the job
		-- card on phone landscape (touch), covering the right
		-- half of FINISH/Return. Mid-right 104, left of the card
		-- (right edge touches card left DW-320), above the toast
		-- stack top (DH-284 at 6 lines) and the hotbar.
		sprayBtn.Size = UDim2.fromOffset(104, 104)
		sprayBtn.Position = UDim2.new(1, -424, 1, -388)
	end
	sprayBtn.Visible = V6.sprayBtnBase
		and not (state.truck and state.truck.driving)
end

connect(RunService, "RenderStepped", function(dt)
	dt = dt or 0.016
	updateScale()
	V6.updateSprint()
	V6.updateMarkers()
	-- UI14 unique detail: the checklist row the chevron trail is
	-- actually heading to wears a ▸, so card and trail agree at a
	-- glance (nearest remaining dirt's zone, not just weakest).
	for _, row in ipairs(zoneRows) do
		if row.baseName then
			local want = (state._washTargetName ~= nil
				and row.zoneName == state._washTargetName)
				and ("\u{25b8} " .. row.baseName) or row.baseName
			if row.name.Text ~= want then row.name.Text = want end
		end
	end
	if V6.updateDrive then V6.updateDrive(dt) end
	-- Hero gun pose before spray FX reads the nozzle tip this frame.
	if state._updateHeroGun then pcall(state._updateHeroGun, dt) end

	-- Crosshair follows the mouse on PC, centers for touch spray.
	local cam = camera()
	if cam then
		local vp = cam.ViewportSize
		local cx, cy = vp.X / 2, vp.Y / 2
		if not touchHeld then
			local m = mousePos()
			cx, cy = m.X, m.Y
		end
		-- Root is UIScaled; convert screen px to root units.
		local s = uiScale.Scale
		crosshair.Position = UDim2.fromOffset(cx / s, cy / s)
	end
	local targetRing = spraying and 24 or 20 -- Jan 2: was 44/28 + tick sunburst
	if cam then
		local wantFov = (spraying and not settings.reducedMotion) and 73 or 70
		if math.abs((cam.FieldOfView or 70) - wantFov) > 0.05 then
			pcall(function() cam.FieldOfView = lerp(cam.FieldOfView, wantFov, clamp(dt * 8, 0, 1)) end)
		end
	end
	ringSize = settings.reducedMotion and targetRing
		or lerp(ringSize, targetRing, clamp(dt * 12, 0, 1))
	crosshair.Size = UDim2.fromOffset(ringSize, ringSize)
	local tankEmpty = (state.tank or 0) <= 0 and (state.tankMax or 0) > 0
	-- hose reach (mirrors server: root->hit > hoseRange+4 rejects).
	-- Idle aim sampled at 10Hz; spraying reuses its hit below.
	state._hoseAcc = (state._hoseAcc or 0) + dt
	if not spraying and state._hoseAcc >= 0.1 then
		state._hoseAcc = 0
		if atSite() and state.job and crosshair.Visible then
			local idleHit = aimPoint(touchHeld)
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			state._aimDist = (idleHit and hrp)
				and (hrp.Position - idleHit).Magnitude or nil
		else
			state._aimDist = nil
		end
	end
	local hoseRange = tonumber(state.hoseRange)
	local outOfHose = atSite() and state.job ~= nil and hoseRange ~= nil
		and state._aimDist ~= nil and state._aimDist > hoseRange + 4
	if state._hoseTag then
		-- Jan 2: label ONLY near/past limit (>80% of range);
		-- comfortable in-range aim shows no numbers at all.
		local showTag = atSite() and state.job ~= nil and hoseRange ~= nil
			and state._aimDist ~= nil and state._aimDist > hoseRange * 0.8
			and crosshair.Visible
		state._hoseTag.Visible = showTag == true
		if showTag then
			-- keep the tag on-screen when aiming at the right edge
			local designW = cam and (cam.ViewportSize.X / math.max(uiScale.Scale, 0.01)) or 1280
			local cxDesign = crosshair.Position.X.Offset
			state._hoseTag.AnchorPoint = Vector2.new(
				cxDesign > designW - 90 and 1
				or (cxDesign < 90 and 0 or 0.5), 0) -- UI14: left edge too
			state._hoseText.Text = outOfHose
				and ("OUT OF HOSE " .. math.floor(state._aimDist + 0.5)
					.. "m > " .. hoseRange .. "m")
				or (math.floor(state._aimDist + 0.5) .. "m / "
					.. hoseRange .. "m hose")
			state._hoseText.TextColor3 = outOfHose and COL.amber or COL.text
			state._hoseDrop.BackgroundColor3 = outOfHose and COL.amber or COL.cyan
		end
	end
	-- Reticle state at a glance (Jan 2): pale white-teal in range
	-- (firmer while spraying), amber out of hose, red empty tank,
	-- gold on a clean streak. No ticks, no numbers in range.
	local streakOn = settings.R3.streakStart ~= nil
	local ringColor = tankEmpty and COL.red or (outOfHose and COL.amber
		or (streakOn and COL.gold
			or (spraying and Color3.fromRGB(190, 232, 238) or COL.foam)))
	ringStroke.Color = ringColor
	ringStroke.Transparency = (outOfHose or tankEmpty) and 0
		or (spraying and 0.12 or 0.3)
	dot.BackgroundColor3 = ringColor
	dot.BackgroundTransparency = (outOfHose or tankEmpty) and 0 or 0.15
	crosshair.Visible = openPanel == nil and not state._workerEOpen
		and not (state._coopUI and state._coopUI.open)
		and not (state.truck and state.truck.driving)
	if state._updateHoseRing then
		state._updateHoseRing(os.clock(), dt,
			openPanel ~= nil or state._workerEOpen == true
				or (state._coopUI and state._coopUI.open) == true
				or (state.truck and state.truck.driving) == true,
			spraying)
	end

	if spraying then
		sprayTime = sprayTime + dt
		local hitPos = aimPoint(touchHeld)
		if hitPos then
			lastAim = hitPos
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then state._aimDist = (hrp.Position - hitPos).Magnitude end
			local tip = nozzleTip(player.Character)
			if tip then
				drawRig(localRig, tip, hitPos, state.nozzle, state.foamOn, tankEmpty or outOfHose)
				-- gun pitches toward the mouse aim (recoil block reads
				-- this; subtle, clamped, visual only)
				local dir = hitPos - tip
				if dir.Magnitude > 0.1 then
					state._aimPitch = clamp(math.asin(clamp(dir.Unit.Y, -1, 1)), -0.6, 0.6)
				end
			end
			sendAccumulator = sendAccumulator + dt
			if sendAccumulator >= SEND_INTERVAL then
				sendAccumulator = 0
				fire("SprayAim", hitPos, true)
			end
		end
		-- Slight camera shake while the wand kicks.
		if settings.shake and not settings.reducedMotion and cam then
			local a = 0.0016
			pcall(function()
				cam.CFrame = cam.CFrame * CFrame.Angles(
					(math.random() - 0.5) * 2 * a,
					(math.random() - 0.5) * 2 * a, 0)
			end)
		end
	else
		sprayTime = 0
	end

	-- Other players' streams follow their wand until SprayFX goes stale.
	local now = os.clock()
	for _, rig in ipairs(otherRigs) do
		if rig.owner and rig.target and now <= rig.expires then
			local char = rig.owner.Character
			local tip = char and nozzleTip(char)
			if tip then
				drawRig(rig, tip, rig.target, rig.nozzleId, false, false)
			end
		elseif rig.active then
			hideRig(rig)
			rig.owner = nil
			rig.target = nil
		end
	end

	WET.update(now)
	if state._updateHoses then pcall(state._updateHoses) end
	if not spraying then state._aimPitch = 0 end

	-- Coins counter counts toward the real value.
	local targetCoins = state.coins or 0
	if math.abs(displayedCoins - targetCoins) > 0.5 then
		displayedCoins = settings.reducedMotion and targetCoins
			or lerp(displayedCoins, targetCoins, clamp(dt * 6, 0, 1))
		if math.abs(displayedCoins - targetCoins) <= 1 then
			displayedCoins = targetCoins
		end
		coinsLabel.Text = "Coins  " .. fmt(displayedCoins)
	end

	-- Empty-tank flash (UI14: steady red under reduced motion --
	-- a 9 rad/s flash is exactly what that setting exists to stop).
	if tankEmpty then
		local pulse = settings.reducedMotion and 1
			or (0.5 + 0.5 * math.sin(now * 9))
		tankBack.BackgroundColor3 = Color3.fromRGB(
			math.floor(lerp(10, 140, pulse)), 18, 30)
		tankHint.TextColor3 = pulse > 0.5 and COL.red or COL.amber
	else
		tankBack.BackgroundColor3 = COL.dark
	end

	-- Finish button pulse at 100%.
	if state.job and (tonumber(state.job.pct) or 0) >= 100 then
		local pulse = settings.reducedMotion and 0.5
			or (0.5 + 0.5 * math.sin(now * 7))
		finishBtn.BackgroundColor3 = Color3.fromRGB(
			math.floor(lerp(25, 60, pulse)),
			math.floor(lerp(150, 230, pulse)), 80)
	end

	-- Zone-complete flash expiry (set in refreshJobCardExtras).
	for _, row in ipairs(zoneRows) do
		if row.flashUntil > 0 and now > row.flashUntil then
			row.flashUntil = 0
			row.frame.BackgroundTransparency = 1
		end
	end

	-- Gentle bonus-banner pulse while a request is active (not done).
	if bonusBanner.Visible and state.job and type(state.job.bonus) == "table"
		and state.job.bonus.active and not state.job.bonus.done then
		local pulse = settings.reducedMotion and 0.5
			or (0.5 + 0.5 * math.sin(now * 3.5))
		bonusBanner.BackgroundColor3 = Color3.fromRGB(
			math.floor(lerp(70, 105, pulse)),
			math.floor(lerp(50, 78, pulse)), 14)
	end

	-- CREW-PW-CLIENT: the pulsing button IS the current first
	-- step -- SHOP while the hose is unbought (JOBS used to pulse
	-- first, contradicting buy-first), TAKE A JOB after the buy.
	-- Bases restored exactly (SHOP greys on site, see refreshHUD).
	do
		local fsPulse = state._fsCache
		local pulse = settings.reducedMotion and 0.65
			or (0.5 + 0.5 * math.sin(now * 5))
		local shopBase = atSite() and Color3.fromRGB(70, 62, 48)
			or Color3.fromRGB(140, 90, 20)
		if fsPulse and fsPulse.phase == "buy" and not openPanel then
			shopBtn.BackgroundColor3 = Color3.fromRGB(
				math.floor(lerp(140, 240, pulse)),
				math.floor(lerp(90, 170, pulse)), 24)
			jobsBtn.BackgroundColor3 = Color3.fromRGB(20, 110, 80)
		elseif fsPulse and fsPulse.phase == "job" and not openPanel then
			jobsBtn.BackgroundColor3 = Color3.fromRGB(
				20, math.floor(lerp(110, 200, pulse)), 80)
			shopBtn.BackgroundColor3 = shopBase
		else
			jobsBtn.BackgroundColor3 = Color3.fromRGB(20, 110, 80)
			shopBtn.BackgroundColor3 = shopBase
		end
	end
end)

----------------------------------------------------------------------
-- "Last spots" assist (missed-dirt finder). Client-only visuals.
-- v3 rule kept: at >=85% whole-property, outline the nearest
-- remaining patches. v4 adds a zone rule: a zone at >=90% (but not
-- checked off) outlines ITS remaining patches even when the whole
-- property is far from 85% -- on a 600-patch estate you finish zones
-- one at a time, and the last 5% of a zone is the pixel hunt.
-- A patch's zone is read defensively, in order: a "Zone" attribute,
-- an ancestor folder named like the zone, a "Dirt_<id>_<Zone>" root.
-- Unknown-zone patches only join under the whole-property rule, so
-- an untouched backyard never glows just because the Front is at 92%.
-- Dirt roots are cached per job (big map: no recursive workspace
-- search every half second) and scanned with GetDescendants, so
-- zone subfolders work. ~600 parts twice a second is trivial.
----------------------------------------------------------------------
local ASSIST_BOXES = 16
local assistBoxes = {}
for i = 1, ASSIST_BOXES do
	local sb = Instance.new("SelectionBox")
	sb.Color3 = Color3.fromRGB(255, 220, 60)
	sb.LineThickness = 0.08
	sb.SurfaceTransparency = 0.75
	sb.SurfaceColor3 = Color3.fromRGB(255, 220, 60)
	sb.Parent = workspace
	assistBoxes[i] = sb
end

local assistRoots, assistRootsJobId = nil, nil
local function dirtRoots(jobId)
	if assistRoots and tostring(assistRootsJobId) == tostring(jobId) then
		-- Drop roots the server has since removed.
		local alive = {}
		for _, r in ipairs(assistRoots) do
			if r.Parent then table.insert(alive, r) end
		end
		if #alive > 0 then
			assistRoots = alive
			return alive
		end
		assistRoots = nil
	end
	local roots = {}
	local exact = workspace:FindFirstChild("Dirt_" .. tostring(jobId), true)
	if exact then table.insert(roots, exact) end
	-- Sibling roots like Dirt_<id>_Front, wherever they sit shallowly.
	local prefix = "Dirt_" .. tostring(jobId) .. "_"
	for _, child in ipairs(workspace:GetChildren()) do
		if child ~= exact and string.sub(child.Name, 1, #prefix) == prefix then
			table.insert(roots, child)
		end
	end
	if #roots > 0 then
		assistRoots, assistRootsJobId = roots, jobId
	end
	return roots
end

local function patchZone(part, root, hotZones)
	local ok, attr = pcall(function() return part:GetAttribute("Zone") end)
	if ok and attr ~= nil and hotZones[tostring(attr)] ~= nil then
		return tostring(attr)
	end
	local node = part.Parent
	while node and node ~= root.Parent do
		if hotZones[node.Name] ~= nil then return node.Name end
		node = node.Parent
	end
	-- Root named Dirt_<id>_<Zone>: suffix after the last underscore.
	local suffix = string.match(root.Name, "_([^_]+)$")
	if suffix and hotZones[suffix] ~= nil then return suffix end
	return nil
end

task.spawn(function()
	while true do
		task.wait(0.5)
		local shown = 0
		local job = state.job
		local pct = job and (tonumber(job.pct) or 0) or 0
		-- Zones in the 90-100 window (95+ is checked off, but its
		-- last patches still count until the zone is truly done).
		local hotZones = {}
		if job and type(job.zones) == "table" then
			for _, z in ipairs(job.zones) do
				if type(z) == "table" and z.name ~= nil then
					local zp = tonumber(z.pct) or 0
					if zp >= 90 and zp < 100 then hotZones[tostring(z.name)] = true end
				end
			end
		end
		local wholeHot = pct >= 85 and pct < 100
		if job and job.id and pct < 100 and (wholeHot or next(hotZones) ~= nil) then
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				local cands = {}
				for _, root in ipairs(dirtRoots(job.id)) do
					for _, part in ipairs(root:GetDescendants()) do
						if part:IsA("BasePart") and part.Transparency < 0.98
							and (wholeHot or patchZone(part, root, hotZones) ~= nil) then
							table.insert(cands, {
								part = part,
								d = (part.Position - hrp.Position).Magnitude,
							})
						end
					end
				end
				table.sort(cands, function(a, b) return a.d < b.d end)
				for i = 1, math.min(ASSIST_BOXES, #cands) do
					assistBoxes[i].Adornee = cands[i].part
					shown = i
				end
			end
		end
		for i = shown + 1, ASSIST_BOXES do assistBoxes[i].Adornee = nil end
	end
end)

----------------------------------------------------------------------
-- Boot
----------------------------------------------------------------------

updateScale()
refreshHUD()
rebuildJobs()
rebuildShop()
refreshTutorial()


---------------------------------------------------------------- ROUND 8: trophies / a11y / weather FX / env pill
-- Achievements panel (display only, from StateUpdate.trophies),
-- accessibility apply (text scale, prompt-key remap display+local
-- keycode, reduced motion gates above), local drizzle parts when
-- server weather is on (visual only, capped, reduced-motion off),
-- env pill naming season/clock/weather in text (never color-only).
do
	settings.R8 = { baseText = {}, sig = "", drops = {}, envText = "" }
	-- CREW-B: not right-214/top132 (objective card covered it);
	-- updateScale owns this position after resizes, seed it here
	-- because updateScale early-outs on an unchanged viewport.
	settings.R8.btn = button(root, "TROPHIES", UDim2.fromOffset(110, 44),
		state._portrait and UDim2.fromOffset(80, (state._topY or 111) + 398)
			or UDim2.new(1, -596, 0, (state._topY or 64) + 172),
		Color3.fromRGB(96, 76, 36), 15)
	settings.R8.btn.Name = "TrophiesBtn"
-- UI16: no floating TROPHIES button at spawn; it is a row in
-- SETTINGS (SET -> TROPHIES), same panel, same click handler.
settings.R8.btn.Parent = settingsList
settings.R8.btn.Size = UDim2.fromOffset(384, 52)
settings.R8.btn.LayoutOrder = 7
settings.R8.btn.BackgroundColor3 = Color3.fromRGB(150, 110, 28)
	settings.R8.panel, settings.R8.list, settings.R8.closeBtn = makePanel("TROPHY HALL", 520, 540)
		settings.R8.hint = label(settings.R8.panel, "Earned = [OK] + gold. Locked shows progress. "
		.. "The hall east of the rank plaza lights your earned lamps (hold " .. (settings.promptKey or "E") .. " inside).",
		UDim2.fromOffset(488, 36), UDim2.fromOffset(16, 48), 14, COL.muted)
	settings.R8.hint.TextYAlignment = Enum.TextYAlignment.Top
	function settings.R8.openTrophies()
		settings.R8.rebuild()
		showPanel(settings.R8.panel)
	end
	connect(settings.R8.btn, "MouseButton1Click", function() settings.R8.openTrophies() end)
	connect(settings.R8.closeBtn, "MouseButton1Click", function() closePanels() end)
	function settings.R8.rebuild()
		local t = state.trophies
		if type(t) ~= "table" or type(t.list) ~= "table" then
			-- UI10: opening TROPHIES before state landed showed a
			-- blank hall with no explanation.
			if settings.R8.sig ~= "waiting" then
				settings.R8.sig = "waiting"
				for _, c in ipairs(settings.R8.list:GetChildren()) do
					if not c:IsA("UIListLayout") then c:Destroy() end
				end
				local wait = label(settings.R8.list,
					"Waiting for server... (asking again automatically)",
					UDim2.fromOffset(488, 44), nil, 16, COL.muted)
				wait.LayoutOrder = 1
				wait.ZIndex = 12
			end
			return
		end
		local sigParts = { tostring(t.earned), tostring(t.total) }
		for _, a in ipairs(t.list) do
			table.insert(sigParts, a.id .. ":" .. tostring(a.cur) .. ":"
				.. tostring(a.need) .. ":" .. tostring(a.earned))
		end
		for _, c in ipairs(t.collections or {}) do -- UI10: collections were not in the sig
			table.insert(sigParts, "col:" .. tostring(c.name) .. ":"
				.. tostring(c.cur) .. ":" .. tostring(c.need))
		end
		local sig = table.concat(sigParts, "|")
		if sig == settings.R8.sig and #settings.R8.list:GetChildren() > 1 then return end
		settings.R8.sig = sig
		local keepScroll = settings.R8.list.CanvasPosition
		for _, c in ipairs(settings.R8.list:GetChildren()) do
			if not c:IsA("UIListLayout") then c:Destroy() end
		end
		local order = 0
		local function header(text)
			order += 1
			local h = label(settings.R8.list, text, UDim2.fromOffset(488, 28), nil, 17, COL.gold)
			h.LayoutOrder = order
			h.ZIndex = 12
		end
		header(string.format("ACHIEVEMENTS  %d / %d earned", t.earned or 0, t.total or #t.list))
		for _, a in ipairs(t.list) do
			order += 1
			local row = panelFrame(settings.R8.list, UDim2.fromOffset(488, 58), nil)
			row.LayoutOrder = order
			row.BackgroundColor3 = a.earned and Color3.fromRGB(64, 54, 28) or COL.panelLight
			local title = label(row, string.format("%s %s  %s", a.icon or "*",
				a.name or a.id, a.earned and "[OK] EARNED" or "[ ] LOCKED"),
				UDim2.fromOffset(330, 26), UDim2.fromOffset(12, 4), 16,
				a.earned and COL.gold or COL.text)
			title.ZIndex = 12
			local desc = label(row, a.desc or "", UDim2.fromOffset(330, 22),
				UDim2.fromOffset(12, 30), 13, COL.muted)
			desc.ZIndex = 12
			local _, fill = bar(row, UDim2.fromOffset(120, 12), UDim2.fromOffset(352, 14),
				a.earned and COL.gold or COL.cyan)
			setBar(fill, (tonumber(a.need) or 1) > 0 and (a.cur or 0) / a.need or 0)
			local prog = label(row, string.format("%s / %s", fmt(a.cur or 0), fmt(a.need or 0)),
				UDim2.fromOffset(120, 20), UDim2.fromOffset(352, 30), 13, COL.muted,
				Enum.TextXAlignment.Right)
			prog.ZIndex = 12
		end
		header("COLLECTIONS")
		for _, c in ipairs(t.collections or {}) do
			order += 1
			local row = panelFrame(settings.R8.list, UDim2.fromOffset(488, 44), nil)
			row.LayoutOrder = order
			row.BackgroundColor3 = COL.panelLight
			local done = (c.cur or 0) >= (c.need or 1)
			local title = label(row, string.format("%s %s  %s", c.icon or "+",
				c.name or "", done and "[OK] COMPLETE" or "[ ] IN PROGRESS"),
				UDim2.fromOffset(330, 44), UDim2.fromOffset(12, 0), 15,
				done and COL.gold or COL.text)
			title.ZIndex = 12
			local prog = label(row, string.format("%s / %s", fmt(c.cur or 0), fmt(c.need or 0)),
				UDim2.fromOffset(120, 44), UDim2.fromOffset(352, 0), 14, COL.muted,
				Enum.TextXAlignment.Right)
			prog.ZIndex = 12
		end
		pcall(function() settings.R8.list.CanvasPosition = keepScroll end)
		if settings.textScale ~= 1 then settings.R8.applyA11y() end -- UI14: jobs/shop did, trophies didn't
	end
	settings.R8.pill = panelFrame(root, UDim2.fromOffset(360, 28),
		state._portrait and UDim2.new(0.5, -180, 1, -290)
			or UDim2.new(0.5, -360, 0, (state._topY or 64) + 68))
	settings.R8.pill.Name = "EnvPill"
	if state._stackLayout then state._stackLayout() end
	settings.R8.pill.Visible = false
	settings.R8.pillText = label(settings.R8.pill, "", UDim2.fromOffset(336, 28), UDim2.fromOffset(12, 0),
		14, COL.text, Enum.TextXAlignment.Center)
	function settings.R8.refreshEnv()
		local env = state.env
		if type(env) ~= "table" then settings.R8.pill.Visible = false return end
		local bits = {}
		if env.season2 and env.season2.enabled then table.insert(bits, env.season2.name) end
		if state.season and state.season.enabled then table.insert(bits, state.season.name) end
		if env.dayNight then
			local clock = tonumber(env.clock) or 15.9
			local hh = math.floor(clock) % 24
			local mm = math.floor((clock - math.floor(clock)) * 60)
			table.insert(bits, string.format("%s %02d:%02d", env.phase or "day", hh, mm))
		end
		if env.weather then table.insert(bits, env.weatherName or "drizzle") end
		local text = table.concat(bits, "  |  ")
		settings.R8.pill.Visible = text ~= ""
		if text ~= settings.R8.envText then settings.R8.envText = text settings.R8.pillText.Text = text end
	end
	function settings.R8.applyA11y()
		local scale = clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
		-- UI12: text scale never reached the WorkerE overlay (its
		-- own root, built after this) -- WORKERS/CAREER/card/
		-- dialogue/objective stayed 100% at the 145% setting.
		-- Walk both roots; TextBox too (crew search).
		local roots = { root }
		local weRoot = gui and gui:FindFirstChild("WorkerE_Root")
		if weRoot then roots[#roots + 1] = weRoot end
		if state._toastWrap then roots[#roots + 1] = state._toastWrap end -- UI12
		for _, r in ipairs(roots) do
			for _, d in ipairs(r:GetDescendants()) do
				if (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox"))
					and not d.TextScaled then
					if settings.R8.baseText[d] == nil then settings.R8.baseText[d] = tonumber(d.TextSize) or 16 end
					local want = math.floor(settings.R8.baseText[d] * scale + 0.5)
					if d.TextSize ~= want then d.TextSize = want end
				end
			end
		end
		local key = Enum.KeyCode[settings.promptKey or "E"] or Enum.KeyCode.E
		-- CREW-B: this scanned every workspace descendant on EVERY
		-- StateUpdate (5s broadcast, ~47k parts = frame hitch).
		-- Remap only when the key actually changed; the 2.5s loop
		-- below still catches prompts spawned later on a site.
		if settings._appliedPromptKey ~= key then
			settings._appliedPromptKey = key
			local ws = game:GetService("Workspace")
			for _, d in ipairs(ws:GetDescendants()) do
				if d:IsA("ProximityPrompt") then
					pcall(function() d.KeyboardKeyCode = key end)
				end
			end
		end
		if settings.R3.refreshSettingsUI then settings.R3.refreshSettingsUI() end
		if settings.R8.textBtn then
			settings.R8.textBtn.Text = string.format("%d%%", math.floor((settings.textScale or 1) * 100 + 0.5))
		end
		if settings.R8.keyBtn then settings.R8.keyBtn.Text = "HOLD " .. (settings.promptKey or "E") end
		-- UI14: the settings help note is fixed-height in a scroll
		-- list; at 145% text it needs ~scale^2 the height (fewer
		-- chars/line AND taller lines) or the last rows clip.
		if settings.R3._settingsNote and settings.R3._settingsNoteBase then
			-- SWEEP-B: help copy said Hold E even after remapping
			-- the prompt key to F/Q/R. Rewrite from the base text.
			local pk = settings.promptKey or "E"
			settings.R3._settingsNote.Text = settings.R3._settingsNoteBase
				:gsub("Hold E", "Hold " .. pk):gsub("E / tap", pk .. " / tap")
		end
		if settings.R3._settingsNote then
			settings.R3._settingsNote.Size = UDim2.fromOffset(384,
				math.floor(470 * scale * scale + 0.5))
		end
		-- UI14: baseText held destroyed row labels forever (jobs/
		-- shop/trophy/card rebuilds) -- prune dead entries.
		for d in pairs(settings.R8.baseText) do
			if not d.Parent then settings.R8.baseText[d] = nil end
		end
	end
	settings.R8.cycleRow = function(order, title, getText, onClick)
		local row = panelFrame(settingsList, UDim2.fromOffset(384, 64), nil)
		row.LayoutOrder = order
		row.BackgroundColor3 = COL.panelLight
		local t = label(row, title, UDim2.fromOffset(230, 64), UDim2.fromOffset(14, 0), 17, COL.text)
		t.ZIndex = 12
		local b = button(row, getText(), UDim2.fromOffset(120, 44), UDim2.fromOffset(250, 10), COL.panel, 16)
		b.ZIndex = 12
		-- UI10: "100%"/"HOLD E" matched the switch design, so cycle
		-- buttons wore a fake toggle knob that never moved. Hide it.
		for _, artName in ipairs({ "BtnHighlight_switch_track", "BtnHighlight_switch_knob" }) do
			local artFrame = b:FindFirstChild(artName)
			if artFrame then artFrame.Visible = false end
		end
		connect(b, "MouseButton1Click", function()
			onClick()
			b.Text = getText()
			settings.R8.applyA11y()
			-- UI11: toast/tutorial/job-card heights are text-sized;
			-- refresh now instead of clipping until the next broadcast
			refreshHUD()
			refreshTutorial()
			settings.R3.pushSettings()
		end)
		return b
	end
	settings.R8.textBtn = settings.R8.cycleRow(10, "Text size",
		function() return string.format("%d%%", math.floor((settings.textScale or 1) * 100 + 0.5)) end,
		function()
			local steps = { 0.85, 1, 1.15, 1.3, 1.45 }
			local cur = settings.textScale or 1
			for i, v in ipairs(steps) do
				if math.abs(v - cur) < 0.01 then settings.textScale = steps[i % #steps + 1] return end
			end
			settings.textScale = 1
		end)
	settings.R8.keyBtn = settings.R8.cycleRow(11, "Prompt key (hold)",
		function() return "HOLD " .. (settings.promptKey or "E") end,
		function()
			local keys = { "E", "F", "Q", "R" }
			for i, k in ipairs(keys) do
				if k == settings.promptKey then settings.promptKey = keys[i % #keys + 1] return end
			end
			settings.promptKey = "E"
		end)
	task.spawn(function()
		local ws = game:GetService("Workspace")
		local folder = Instance.new("Folder")
		folder.Name = "DrizzleFX"
		folder.Parent = ws
		for i = 1, 60 do
			local drop = Instance.new("Part")
			drop.Name = "DrizzleDrop"
			drop.Size = Vector3.new(0.07, 1.5, 0.07)
			drop.Color = Color3.fromRGB(190, 220, 245)
			drop.Material = Enum.Material.Glass
			drop.Transparency = 0.45
			drop.Anchored = true
			drop.CanCollide = false
			drop.CanQuery = false
			drop.CanTouch = false
			drop.CastShadow = false
			drop.Parent = folder
			settings.R8.drops[i] = { part = drop, ox = math.random(-26, 26),
				oz = math.random(-26, 26), y = math.random(0, 30) }
		end
		while true do
			task.wait(0.06)
			local env = state.env
			local on = type(env) == "table" and env.weather == true
				and not settings.reducedMotion
			local rootPart = player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			for _, d in ipairs(settings.R8.drops) do
				if on and rootPart then
					d.y -= 2.6
					if d.y < 0 then
						d.y = 26 + math.random(0, 8)
						d.ox, d.oz = math.random(-26, 26), math.random(-26, 26)
					end
					d.part.Transparency = 0.45
					d.part.CFrame = CFrame.new(rootPart.Position.X + d.ox,
						rootPart.Position.Y + d.y, rootPart.Position.Z + d.oz)
						* CFrame.Angles(0.1, 0, 0.06)
				else
					d.part.Transparency = 1
				end
			end
			settings.R8.refreshEnv()
			if settings.R8.panel.Visible then settings.R8.rebuild() end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(2.5)
			if (settings.promptKey or "E") ~= "E" then
				settings._appliedPromptKey = nil -- force prompt rescan
				settings.R8.applyA11y()
			end
		end
	end)
	settings.R8.applyA11y()
end

----------------------------------------------------------------------
-- Procedural surface textures (Bobby: "better textures"): server tags
-- large flat surfaces TexKind/TexFaces; client generates a readable
-- EditableImage pattern in stud space (brick mortar courses, siding
-- shadow lines, wood planks+grain, concrete joints/cracks/aggregate,
-- shingle tabs, metal panel seams/rivets, grass blades) tinted by the
-- part color, applied as a Decal per face. Distance-culled (apply
-- <380 studs, remove >520, cap 240) so far private sites cost
-- nothing. No asset IDs. If EditableImage APIs are off, this disables
-- itself and the server part-line texture remains the fallback.
-- Dirt masks sit 0.045 studs proud of the face, above these decals,
-- so washing reveals the textured clean surface.
----------------------------------------------------------------------
settings.TEX = { cache = {}, applied = {}, count = 0, dead = false }
settings.TEX.start = function() -- function scope: 200-local cap
	local TEX = settings.TEX
	local function hash2(x, y)
		local h = math.sin(x * 127.1 + y * 311.7) * 43758.5453
		return h - math.floor(h)
	end
	local function vnoise(x, y, scale)
		local gx, gy = x / scale, y / scale
		local ix, iy = math.floor(gx), math.floor(gy)
		local fx, fy = gx - ix, gy - iy
		fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
		local a, b = hash2(ix, iy), hash2(ix + 1, iy)
		local cc, d = hash2(ix, iy + 1), hash2(ix + 1, iy + 1)
		return a + (b - a) * fx + (cc - a) * fy + (a - b - cc + d) * fx * fy
	end
	-- pattern in stud coords (u right, v up from face bottom-left);
	-- returns shade multiplier + optional mortar override flag
	local function pattern(kind, u, v)
		if kind == "brick" then
			local rowH, bw = 0.85, 2.6
			local row = math.floor(v / rowH)
			local uu = u + (row % 2) * bw / 2
			local col = math.floor(uu / bw)
			local fu, fv = (uu / bw) % 1, (v / rowH) % 1
			if fv < 0.16 or fu < 0.055 then return 0.92 + hash2(col, row) * 0.14, true end
			local speck = 0.92 + hash2(math.floor(u * 7), math.floor(v * 7)) * 0.16
			return (0.80 + hash2(col * 3, row * 7) * 0.38) * speck, false
		elseif kind == "siding" then
			local row = math.floor(v / 1.05)
			local fv = (v / 1.05) % 1
			local seam = ((u + (row % 3) * 2.3) % 7) < 0.09
			local grain = 0.94 + hash2(math.floor(u * 2.5), math.floor(v * 9)) * 0.12
			if fv < 0.10 then return 0.58 * grain, false end
			if fv > 0.90 then return 1.10 * grain, false end
			if seam then return 0.72 * grain, false end
			return grain, false
		elseif kind == "wood" then
			local col = math.floor(u / 1.35)
			local fu = (u / 1.35) % 1
			local grain = 0.88 + 0.16 * math.sin(u * 19 + vnoise(u, v, 1.6) * 7)
				+ hash2(col, 4) * 0.14
			if fu < 0.07 then return 0.55, false end
			if hash2(col, math.floor(v / 3.1)) > 0.86
				and math.abs(fu - 0.5) < 0.13 and (v % 3.1) < 0.35 then
				return 0.62 * grain, false -- knot
			end
			return grain, false
		elseif kind == "concrete" then
			local joint = (u % 6) < 0.10 or (v % 6) < 0.10
			local agg = 0.90 + hash2(math.floor(u * 6), math.floor(v * 6)) * 0.20
			local stain = 0.88 + vnoise(u, v, 4.5) * 0.24
			if joint then return 0.62 * agg, false end
			if math.abs(vnoise(u, v, 1.35) - 0.5) < 0.006 then
				return 0.60 * agg, false -- crack ridge
			end
			return agg * stain, false
		elseif kind == "shingle" then
			local row = math.floor(v / 1.0)
			local uu = u + (row % 2) * 1.1
			local fu, fv = (uu / 2.2) % 1, (v / 1.0) % 1
			local gran = 0.88 + hash2(math.floor(u * 8), math.floor(v * 8)) * 0.24
			if fv < 0.15 then return 0.50 * gran, false end
			if fu < 0.05 then return 0.66 * gran, false end
			return (0.84 + hash2(math.floor(uu / 2.2), row) * 0.30) * gran, false
		elseif kind == "metal" then
			local seam = (u % 3) < 0.09 or (v % 3.4) < 0.09
			local brush = 0.94 + hash2(math.floor(u * 13), 8) * 0.11
			local rivet = ((u % 3) < 0.34 or (u % 3) > 2.66)
				and ((v % 1.7) < 0.20)
			if rivet then return 0.68 * brush, false end
			if seam then return 0.70 * brush, false end
			return brush, false
		elseif kind == "grass" then
			-- MAP r2 (v0540 flat lawn): multi-scale + hue shift, not
			-- just shade. Big lush/dry patches, medium clumps,
			-- elongated blade streaks, soil flecks. Returns tint
			-- multipliers (r,g,b) as extra values.
			local patch = 0.72 + vnoise(u, v, 7.0) * 0.58
			local clump = 0.86 + vnoise(u, v, 1.7) * 0.3
			local blade = hash2(math.floor(u * 15), math.floor(v * 2.4))
			local dry = vnoise(u + 31, v + 17, 9.0)
			local shade = patch * clump
			if blade > 0.84 then shade = shade * 1.3
			elseif blade < 0.13 then shade = shade * 0.68 end
			if hash2(math.floor(u * 6), math.floor(v * 6)) > 0.972 then
				return shade * 0.62, false, 1.35, 1.02, 0.6 -- soil fleck
			end
			if dry > 0.63 then -- sun-dried yellow-green drift
				local k = math.min(1, (dry - 0.63) * 3.2)
				return shade * (1 + k * 0.14), false,
					1 + k * 0.34, 1 + k * 0.1, 1 - k * 0.42
			end
			if dry < 0.36 then -- lush deep drift
				local k = math.min(1, (0.36 - dry) * 3.0)
				return shade * (1 - k * 0.1), false,
					1 - k * 0.2, 1 + k * 0.06, 1 - k * 0.14
			end
			return shade, false
		elseif kind == "stucco" then
			local grain = 0.88 + hash2(math.floor(u * 8), math.floor(v * 8)) * 0.22
			local blotch = 0.92 + vnoise(u, v, 3.2) * 0.16
			return grain * blotch, false
		elseif kind == "asphalt" then
			local agg = 0.82 + hash2(math.floor(u * 7), math.floor(v * 7)) * 0.36
			local patch = 0.90 + vnoise(u, v, 5.0) * 0.20
			if math.abs(vnoise(u, v, 1.6) - 0.5) < 0.006 then
				return 0.55 * agg, false -- tar crack
			end
			return agg * patch, false
		elseif kind == "marble" then
			-- DETAIL R10: server tagged tex="marble" (plinths/counters)
			-- but no client pattern existed, so it fell through to a
			-- flat opaque decal. Veined stone: soft cloud + two vein
			-- ridges + faint tile seams, tinted by the part colour.
			local cloud = 0.94 + vnoise(u, v, 3.4) * 0.12
			local vein1 = math.abs(vnoise(u * 0.7 + 9, v * 0.7, 2.6) - 0.5)
			local vein2 = math.abs(vnoise(u * 1.6, v * 1.6 + 4, 1.7) - 0.5)
			local fu, fv = (u / 4) % 1, (v / 4) % 1
			if fu < 0.03 or fv < 0.03 then return 0.72 * cloud, false end
			if vein1 < 0.012 then return 0.58 * cloud, false end
			if vein2 < 0.02 then return 0.78 * cloud, false end
			return cloud, false
		end
		return 1, false
	end
	local function faceDims(part, face)
		local s = part.Size
		if face == "Front" or face == "Back" then return s.X, s.Y end
		if face == "Left" or face == "Right" then return s.Z, s.Y end
		return s.X, s.Z
	end
	local function imageFor(kind, tint, fw, fh, off) -- MAP r2 off breaks tile repetition
		off = off or 0
		local key = string.format("%s|%d,%d,%d|%d|%d|%d", kind,
			math.floor(tint.R * 255), math.floor(tint.G * 255),
			math.floor(tint.B * 255), math.floor(fw + 0.5), math.floor(fh + 0.5),
			math.floor(off * 10))
		if TEX.cache[key] then return TEX.cache[key] end
		local pps = kind == "grass" and 14 or 9 -- MAP r2 crisper blades
		local W = math.clamp(math.floor(fw * pps / 64 + 0.5) * 64, 64, 512)
		local H = math.clamp(math.floor(fh * pps / 64 + 0.5) * 64, 64, 512)
		local img = nil
		local okSvc, svc = pcall(function() return game:GetService("AssetService") end)
		if okSvc and svc then
			local ok, res = pcall(function()
				return svc:CreateEditableImage({ Size = Vector2.new(W, H) })
			end)
			if ok then img = res end
		end
		if not img then TEX.dead = true return nil end
		local buf = buffer.create(W * H * 4)
		local tr, tg, tb = tint.R * 255, tint.G * 255, tint.B * 255
		for py = 0, H - 1 do
			local v = (1 - (py + 0.5) / H) * fh
			for px = 0, W - 1 do
				local u = (px + 0.5) / W * fw
				local shade, mortar, kr, kg, kb = pattern(kind, u + off, v + off * 0.7)
				local r, g, b
				if mortar then
					r, g, b = 208 * shade, 200 * shade, 188 * shade
				else
					r, g, b = tr * shade * (kr or 1), tg * shade * (kg or 1),
						tb * shade * (kb or 1)
				end
				local o = (py * W + px) * 4
				buffer.writeu8(buf, o, math.clamp(math.floor(r), 0, 255))
				buffer.writeu8(buf, o + 1, math.clamp(math.floor(g), 0, 255))
				buffer.writeu8(buf, o + 2, math.clamp(math.floor(b), 0, 255))
				buffer.writeu8(buf, o + 3, 255)
			end
		end
		local okWrite = pcall(function()
			img:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(W, H), buf)
		end)
		if not okWrite then TEX.dead = true return nil end
		TEX.cache[key] = img
		return img
	end
	local function stripDecals(part)
		for _, ch in ipairs(part:GetChildren()) do
			if ch:IsA("Decal") and string.sub(ch.Name, 1, 9) == "TexDecal_" then
				ch:Destroy()
			end
		end
	end
	task.spawn(function()
		local ws = game:GetService("Workspace")
		while not TEX.dead do
			task.wait(2)
			local root = player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			if root then
				-- remove far / dead
				for part in pairs(TEX.applied) do
					if not part.Parent
						or (part.Position - root.Position).Magnitude > 520 then
						if part.Parent then stripDecals(part) end
						TEX.applied[part] = nil
						TEX.count -= 1
					end
				end
				-- nearest untextured candidates first, bounded work/cycle
				local cand = {}
				for _, d in ipairs(ws:GetDescendants()) do
					if d:IsA("BasePart") and not TEX.applied[d] then
						local kind = d:GetAttribute("TexKind")
						if kind then
							local dist = (d.Position - root.Position).Magnitude
							if dist < 380 then
								table.insert(cand, { d, kind, dist })
							end
						end
					end
				end
				table.sort(cand, function(a, b) return a[3] < b[3] end)
				local done = 0
				for _, e in ipairs(cand) do
					if TEX.dead or done >= 24 or TEX.count >= 320 then break end -- DEEP4 cap up: grass/road tiles
					local part, kind = e[1], e[2]
					local faces = tostring(part:GetAttribute("TexFaces") or "Back")
					if faces == "Auto" then
						-- DETAIL R10: server auto-tagged large flat surface;
						-- decal its three biggest faces (never Bottom).
						local s = part.Size
						local candF = { { "Front", s.X, s.Y }, { "Back", s.X, s.Y },
							{ "Left", s.Z, s.Y }, { "Right", s.Z, s.Y }, { "Top", s.X, s.Z } }
						local picked = {}
						for _, c in ipairs(candF) do
							if c[2] >= 3.5 and c[3] >= 3.5 and c[2] * c[3] >= 20
								and c[2] <= 110 and c[3] <= 110 then
								picked[#picked + 1] = c
							end
						end
						table.sort(picked, function(a, b) return a[2] * a[3] > b[2] * b[3] end)
						local names = {}
						for i = 1, math.min(3, #picked) do names[i] = picked[i][1] end
						faces = table.concat(names, ",")
					end
					local made = false
					for face in string.gmatch(faces, "[^,]+") do
						if not part:FindFirstChild("TexDecal_" .. face) then
							local fw, fh = faceDims(part, face)
							local img = nil
							if fw <= 110 and fh <= 110 then
								img = imageFor(kind, part.Color, fw, fh,
								kind == "grass" and ((math.floor(part.Position.X / 36)
									+ math.floor(part.Position.Z / 36) * 3) % 4) * 13.7 or 0)
							else
								made = true -- too big to texture crisply; do not retry
							end
							if img then
								local decal = Instance.new("Decal")
								decal.Name = "TexDecal_" .. face
								decal.Face = Enum.NormalId[face]
								decal.Transparency = 0
								pcall(function()
									decal.ColorMapContent = Content.fromObject(img)
								end)
								decal.Parent = part
								made = true
							end
						end
					end
					if made then
						TEX.applied[part] = true
						TEX.count += 1
						done += 1
					end
				end
			end
		end
	end)
end
settings.TEX.start()

-- DEEP5 SPAWN-FIX parity: if a published place has streaming ON
-- despite the file, keep requesting the area around the player
-- (hub + teleported private site) so it can never arrive empty.
task.spawn(function()
	while true do
		pcall(function()
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and game:GetService("Workspace").StreamingEnabled then
				game:GetService("Workspace"):RequestStreamAroundAsync(hrp.Position, 8)
			end
		end)
		task.wait(4)
	end
end)

-- Bobby reference bar: floating +gain popups, glowing objective
-- trail, close viewmodel feel (FOV kick while spraying).
settings.gainPopup = function(text, color)
	local p = label(popupHolder, text, UDim2.fromOffset(340, 42),
		UDim2.new(0.5, -170, 0.42, 0), 26, color or COL.gold, Enum.TextXAlignment.Center)
	p.TextStrokeTransparency = 0.25
	p.TextStrokeColor3 = COL.dark
	p.ZIndex = 15
	local ok = pcall(function()
		TweenService:Create(p, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.5, -170, 0.42, -92), TextTransparency = 1 }):Play()
	end)
	task.delay(ok and 1.55 or 1.2, function() if p.Parent then p:Destroy() end end)
end
-- ONE trail system (Bobby: "trail arrows instead of block one"):
-- animated glowing CHEVRONS flowing toward the target. This replaces
-- both old trails (gold cylinder dots here + green wedges in the
-- WorkerE overlay, which pointed at the same place simultaneously).
-- Each chevron is two angled bars forming a > lying flat on the
-- (Jan 2: SmoothPlastic soft gold, was Neon -- vibrant, not gamey-neon)
-- ground, tip toward the target; chevrons stream forward (phase
-- advances, wrapping), pulse in a wave travelling toward the target,
-- and bob gently. The rail TRAIL button toggles settings.TRAIL.enabled.
-- Reduced motion: chevrons hold still (no flow/bob) but stay visible.
settings.TRAIL = { chevrons = {}, target = nil, enabled = true, minDist = 16 }
settings.TRAIL.start = function()
	local ws = game:GetService("Workspace")
	local folder = Instance.new("Folder")
	folder.Name = "ObjectiveTrail"
	folder.Parent = ws
	for i = 1, 10 do
		local bars = {}
		for side = -1, 1, 2 do
			local b = Instance.new("Part")
			b.Name = "TrailChevron" .. i .. (side < 0 and "L" or "R")
			b.Size = Vector3.new(0.38, 0.14, 1.5)
			b.Color = Color3.fromRGB(240, 190, 72)
			b.Material = Enum.Material.SmoothPlastic
			b.Anchored = true
			b.CanCollide = false
			b.CanQuery = false
			b.CanTouch = false
			b.CastShadow = false
			b.Transparency = 1
			b.Parent = folder
			bars[side] = b
		end
		settings.TRAIL.chevrons[i] = bars
	end
	-- one soft light riding the lead chevron (glow without 10 lights)
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 210, 90)
	glow.Brightness = 0.3
	glow.Range = 6
	glow.Parent = settings.TRAIL.chevrons[1][-1]
	task.spawn(function()
		while true do
			task.wait(0.05)
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local tgt = settings.TRAIL.target
			-- UI15: colourblind labels toggle was a no-op; the gold
			-- chevrons turn cyan under it (see minimap note).
			local cbTrail = settings.colorblind == true
			if settings.TRAIL._cb ~= cbTrail then
				settings.TRAIL._cb = cbTrail
				local c = cbTrail and Color3.fromRGB(84, 196, 232)
					or Color3.fromRGB(240, 190, 72)
				for _, bars in ipairs(settings.TRAIL.chevrons) do
					bars[-1].Color = c bars[1].Color = c
				end
				glow.Color = cbTrail and Color3.fromRGB(110, 205, 238)
					or Color3.fromRGB(255, 210, 90)
			end
			if root and tgt and settings.TRAIL.enabled then
				local from = root.Position
				local dx, dz = tgt[1] - from.X, tgt[2] - from.Z
				local dist = math.sqrt(dx * dx + dz * dz)
				local now = os.clock()
				local flow = settings.reducedMotion and 0 or ((now * 0.85) % 1)
				for i, bars in ipairs(settings.TRAIL.chevrons) do
					-- stream: each chevron advances toward the target
					-- and wraps back near the player (flow, not blocks)
					local step = 4 + ((i - 1 + flow) % 10) * 3.4
					if dist > (settings.TRAIL.minDist or 16) and step < dist - 3 then
						local t = step / dist
						local bob = settings.reducedMotion and 0
							or math.sin(now * 6 - i * 0.9) * 0.08
						-- CrewA blocker fix: chevrons were pinned to world
					-- Y=0.45, so on a scaffold deck (12.4) or roof (22.6)
					-- the trail ran UNDER the deck/roof and vanished
					-- exactly when hunting upper-wall dirt. Ride at
					-- foot height like Painting's trail instead.
					-- UI13 unique detail: when the dirt itself is well
					-- above/below (roof from the yard, yard from the
					-- roof), chevrons CLIMB -- each step rises toward
					-- the target height (t^2, so they hug the ground
					-- near you and lift near the wall), reading as
					-- "up there" instead of a flat trail ending at a
					-- blank wall base. Near-level dirt: unchanged.
					local footY = math.max(0.45, from.Y - 2.2)
					local climb = 0
					if tgt[3] and math.abs(tgt[3] - from.Y) > 8 then
						climb = (tgt[3] - 1 - footY) * t * t
					end
					local pos = Vector3.new(from.X + dx * t,
						footY + climb + bob, from.Z + dz * t)
						local base = CFrame.lookAt(pos, Vector3.new(tgt[1], pos.Y, tgt[2]))
						-- pulse wave travelling toward the target +
						-- fade with distance from the player
						local pulse = settings.reducedMotion and 0.5
							or (0.5 + 0.5 * math.sin(now * 7 - step * 0.55))
						local transp = math.clamp(0.38 + (step / 38) * 0.45 - pulse * 0.12, 0.28, 0.85) -- Jan 2: softer
						for side = -1, 1, 2 do
							local b = bars[side]
							-- ORIENTATION (verified by endpoints):
							-- base = lookAt(pos, target), so local
							-- -Z points AT the target, +Z back at
							-- the player. Bar is 1.5 long in Z,
							-- centre (side*0.52, 0, 0.32). Yaw
							-- +side*42 swings the bar's +Z (rear)
							-- end outward: right bar ends land at
							-- ~(0.02,-0.24) tip, centre-front, and
							-- ~(1.02,0.88) rear-right -- apex
							-- toward the target, wings trailing.
							-- The old -side*42 put the meeting
							-- point at ~(0,0.88), i.e. the chevron
							-- pointed BACK at the player (that
							-- sign is only right when the base
							-- orients +Z at the target, atan2-style).
							b.CFrame = base * CFrame.new(side * 0.52, 0, 0.32)
								* CFrame.Angles(0, math.rad(side * 42), 0)
							b.Transparency = transp
						end
					else
						bars[-1].Transparency = 1
						bars[1].Transparency = 1
					end
				end
			else
				for _, bars in ipairs(settings.TRAIL.chevrons) do
					bars[-1].Transparency = 1
					bars[1].Transparency = 1
				end
			end
		end
	end)
end
settings.TRAIL.start()

-- ===== WORKER-E UI OVERLAY v1 =====
-- Reference-pattern pass (idea only): objective card top-right with step
-- count, dialogue box (drawn portrait + name + typewriter + skip), NPC /
-- worker stat card (stars, stat bars, match %, offer/leave), management
-- panel (tabs + search + role list + assign/track), left icon rail,
-- green arrow trail, minimap. Vibrant chunky, LMB + hold-E, no external
-- assets. BLACK-BOX RULE: every panel/card/dialogue/backdrop lives inside
-- ONE container that starts Visible=false, so nothing can strand on
-- screen at spawn. HUD (objective/rail/minimap) is intentional at spawn.
;(function()
	local CFG = {
		kind = "jobs",
		accent = {18, 168, 150}, -- UI16 vibrant not neon
		accent2 = {120, 220, 200},
		objY = 140, -- 20 below TAKE A JOB row (64+56=120)
		railY = 196,
		-- NAVIGATION: no JOBS tab here any more (that was the second,
		-- different "JOBS" Bobby hit). Taking a job lives ONLY on the
		-- TAKE A JOB clipboard pill (top right). This panel is crew +
		-- career: WORKERS = hire/manage, CAREER = rank/contracts/stats.
		tab1 = "WORKERS",
		tab2 = "CAREER",
		panelTitle = "CREW & CAREER",
		panelFoot = "WORKERS = hire/manage crew • CAREER = rank, contracts, stats • Jobs: TAKE A JOB (top right)",
		npcName = "Wanda — Wash Shop Owner",
		npcShort = "Wanda",
		npcSeed = 12,
		roles = {"Lead Washer", "Nozzle Pro", "Finisher", "Foam Hand"},
		objStart = "STEP 2: TAKE A JOB -> QUICK",
		objSub = "first finish pays +250 bonus",
		objWork = "Wash",
		careerName = "Pressure wash career",
		crewHint = "Invite crew from the CO-OP panel at the hub.",
		landmarks = {"Shopkeeper", "Homeowner", "Shop"},
		npcParts = {["Shopkeeper"] = true, ["Homeowner"] = true},
		lines = {"Well hey! Wanda here.\nSTEP 1: Buy Longer Hose (250)\nthen TAKE A JOB -> QUICK\nIt buys right where you stand.", "Hold LMB to spray. The objective card up top tracks your step and how clean the job is.", "Foam loosens stubborn dirt, the surface cleaner eats flat ground. Upgrade in the SHOP.", "Left rail: WORKERS hires your crew, CAREER tracks rank and contracts. MAP starts hidden -- tap it to show the map. TALK works beside me (M opens crew)."}
	}
	local Players = game:GetService("Players")
	local UIS = game:GetService("UserInputService")
	local RunService = game:GetService("RunService")
	local plr = Players.LocalPlayer
	local INK = Color3.fromRGB(32, 28, 64)
	local WHITE = Color3.fromRGB(255, 255, 255)
	local CREAM = Color3.fromRGB(255, 244, 214)
	local GREEN = Color3.fromRGB(46, 205, 110)
	local GOLD = Color3.fromRGB(255, 201, 40)
	local ACCENT = Color3.fromRGB(CFG.accent[1], CFG.accent[2], CFG.accent[3])
	local ACCENT2 = Color3.fromRGB(CFG.accent2[1], CFG.accent2[2], CFG.accent2[3])
	local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
	local function mk(class, props, parent)
		local o = Instance.new(class)
		for k, v in pairs(props or {}) do o[k] = v end
		o.Parent = parent
		return o
	end
	local function corner(p, r) mk("UICorner", { CornerRadius = UDim.new(0, r or 14) }, p) end
	local function stroke(p, c, t) mk("UIStroke", { Color = c or INK, Thickness = t or 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, p) end
	local function grad(p, a, b, rot, mid) -- per-design gradient direction/stops
		mk("UIGradient", { Rotation = rot or 90, Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(mid or 0.45, b),
			ColorSequenceKeypoint.new(1, Color3.new(b.R * 0.62, b.G * 0.62, b.B * 0.72)) }) }, p)
	end
	-- BESPOKE ART (Bobby: "Make them all unique" -- no icon+text+gloss
	-- template). Every rail button is its own silhouette/composition:
	-- WORKERS = two crew figures, CAREER = medal with ribbons, MAP =
	-- folded map panels with a route, TALK = speech bubble with tail,
	-- TRAIL = dotted path to an arrowhead. Panel buttons each get
	-- their own composition too. Artwork is inset >=3px and rounded
	-- (ClipsDescendants clips the rectangle, not the corner radius,
	-- so flush square corners would outline pills/circles in squares).
	local function art(p, name, x, y, w, h, color, transp, rot, rad, z)
		local f = mk("Frame", { Name = "BtnHighlight_" .. name,
			Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
			BackgroundColor3 = color, BackgroundTransparency = transp or 0,
			BorderSizePixel = 0, Rotation = rot or 0, ZIndex = z or 46 }, p)
		mk("UICorner", { CornerRadius = UDim.new(rad or 0.5, 0) }, f)
		return f
	end
	local function artRing(p, name, x, y, d, color, thick, z)
		local f = art(p, name, x, y, d, d, color, 1, 0, 0.5, z)
		mk("UIStroke", { Color = color, Thickness = thick or 3, Transparency = 0.1 }, f)
		return f
	end
	-- chunky frame: shadow is a CHILD, never a sibling (black-box class).
	-- Each panel/card gets a one-off accent from its own size+colour
	-- (corner blob / offset arc / side pill / dot row / ribbon), and
	-- its gradient direction varies the same way -- no shared sheen.
	local function chunky(parent, size, pos, color, color2, radius, z)
		local f = mk("Frame", { Size = size, Position = pos, BackgroundColor3 = color,
			BorderSizePixel = 0, ZIndex = z or 40 }, parent)
		corner(f, radius or 16); stroke(f, INK, 3)
		local w = size.X.Offset > 0 and size.X.Offset or 200
		local h = size.Y.Offset > 0 and size.Y.Offset or 100
		local seed = w * 3 + h * 7 + math.floor(color.R * 255) + math.floor(color.G * 255) * 2
			+ math.floor(color.B * 255) * 3
		if color2 then grad(f, color2, color, 40 + (seed % 9) * 12, 0.35 + (seed % 4) * 0.08) end
		local sh = mk("Frame", { Name = "InnerShade", Size = UDim2.new(1, -8, 0, 10),
			Position = UDim2.new(0, 4, 1, -12), BackgroundColor3 = INK,
			BackgroundTransparency = 0.82, BorderSizePixel = 0, ZIndex = (z or 40) }, f)
		corner(sh, 8)
		f.ClipsDescendants = true
		local tint = color2 or WHITE
		local shape = seed % 5
		if shape == 0 then
			art(f, "chunky_blob", w - 34, 5, 26, 16, tint, 0.72, 0, 0.5, z or 40)
			art(f, "chunky_blobDot", w - 44, 8, 7, 7, tint, 0.6, 0, 0.5, z or 40)
		elseif shape == 1 then
			artRing(f, "chunky_arc", 5, 5, 30, tint, 3, z or 40)
		elseif shape == 2 then
			art(f, "chunky_side", 5, 14, 7, math.max(h - 28, 10), tint, 0.72, 0, 0.5, z or 40)
		elseif shape == 3 then
			for i = 0, 2 do
				art(f, "chunky_dot" .. i, w - 52 + i * 16, 6, 8, 8, tint, 0.65, 0, 0.5, z or 40)
			end
		else
			art(f, "chunky_ribbon", 14, 5, math.min(w - 28, 120), 6, tint, 0.72, 0, 0.5, z or 40)
		end
		return f
	end
	local function txt(parent, s, size, pos, px, color, align, z)
		return mk("TextLabel", { Text = s, Size = size, Position = pos,
			BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.GothamBlack, TextSize = px or 15,
			TextColor3 = color or WHITE, TextXAlignment = align or Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center, TextWrapped = true, TextScaled = false,
			TextStrokeColor3 = INK, TextStrokeTransparency = 0.08, ZIndex = z or 45 }, parent)
	end
	-- btn: design chosen by styleKey (rail) or its own label. Silhouette
	-- (corner radius), gradient direction, typeface and artwork all
	-- differ per button; rail art sits above the rail label, panel
	-- buttons compose art + words side by side or stacked.
	local function btn(parent, s, size, pos, color, color2, px, z, styleKey)
		local key = styleKey or s or ""
		local w = size.X.Offset > 0 and size.X.Offset or 100
		local h = size.Y.Offset > 0 and size.Y.Offset or 44
		local D = { radius = 0.5, rot = 90, font = Enum.Font.GothamBlack, art = "hash" }
		if key == "WORKERS" then D = { radius = 0.32, rot = 115, font = Enum.Font.Nunito, art = "workers" }
		elseif key == "CAREER" then D = { radius = 0.5, rot = 55, font = Enum.Font.LuckiestGuy, art = "career" }
		elseif key == "MAP" then D = { radius = 0.18, rot = 80, font = Enum.Font.Nunito, art = "map" }
		elseif key == "TALK" then D = { radius = 0.42, rot = 100, font = Enum.Font.FredokaOne, art = "talk" }
		elseif key == "TRAIL" then D = { radius = 0.28, rot = 65, font = Enum.Font.Bangers, art = "trail" }
		elseif key == "TRACK" then D = { radius = 0.34, rot = 75, font = Enum.Font.FredokaOne, art = "track" }
		elseif key == "ASSIGN" then D = { radius = 0.22, rot = 120, font = Enum.Font.Nunito, art = "assign" }
		elseif key == "LEAVE" then D = { radius = 0.3, rot = 95, font = Enum.Font.Oswald, art = "leave" }
		elseif string.find(key, "SKIP", 1, true) then D = { radius = 0.5, rot = 90, font = Enum.Font.Nunito, art = "skip" }
		elseif string.find(key, "NEXT", 1, true) or string.find(key, "DONE", 1, true) then D = { radius = 0.5, rot = 70, font = Enum.Font.FredokaOne, art = "next" }
		elseif key == "CLR" then D = { radius = 0.26, rot = 130, font = Enum.Font.Oswald, art = "eraser" }
		elseif key == "✕" then D = { radius = 0.36, rot = 45, font = Enum.Font.GothamBlack, art = "cross" }
		elseif key == "ACT" then D = { radius = 0.3, rot = 85, font = Enum.Font.FredokaOne, art = "offer" }
		end
		local b = mk("TextButton", { Text = s, Size = size, Position = pos,
			BackgroundColor3 = color, BorderSizePixel = 0, Font = D.font,
			TextSize = px or 15, TextColor3 = WHITE, TextStrokeColor3 = INK,
			TextStrokeTransparency = 0, AutoButtonColor = true, TextWrapped = true,
			TextScaled = false, ZIndex = z or 46 }, parent)
		mk("UICorner", { CornerRadius = UDim.new(D.radius, 0) }, b); stroke(b, INK, 3)
		if color2 then grad(b, color2, color, D.rot, 0.42) end
		b.ClipsDescendants = true
		local zz = (z or 46) + 1
		local rail = h >= 50 and w <= 60 -- rail buttons: art over label
		if D.art == "workers" then
			local fx = rail and 8 or 10
			for i = 0, 1 do
				local x = fx + i * 20
				art(b, "workers_head" .. i, x + 3, 5, 12, 12,
					i == 0 and Color3.fromRGB(255, 205, 160) or Color3.fromRGB(150, 100, 65), 0, 0, 0.5, zz)
				art(b, "workers_cap" .. i, x + 2, 4, 14, 6, i == 0 and ACCENT or GOLD, 0, 0, 0.5, zz)
				art(b, "workers_body" .. i, x, 19, 18, 13, i == 0 and ACCENT or Color3.fromRGB(255, 170, 0), 0.08, 0, 0.45, zz)
			end
			if not rail then b.TextXAlignment = Enum.TextXAlignment.Left
				mk("UIPadding", { PaddingLeft = UDim.new(0, 54) }, b) end
		elseif D.art == "career" then
			local cx = rail and (w / 2) or 26
			art(b, "career_ribbonL", cx - 13, 20, 10, 16, Color3.fromRGB(220, 60, 80), 0.05, 18, 0.3, zz)
			art(b, "career_ribbonR", cx + 3, 20, 10, 16, Color3.fromRGB(64, 140, 255), 0.05, -18, 0.3, zz)
			art(b, "career_medal", cx - 12, 4, 24, 24, GOLD, 0, 0, 0.5, zz)
			art(b, "career_starA", cx - 7, 9, 14, 14, Color3.fromRGB(255, 240, 180), 0, 0, 0.3, zz)
			art(b, "career_starB", cx - 7, 9, 14, 14, CREAM, 0.15, 45, 0.3, zz)
			if not rail then b.TextXAlignment = Enum.TextXAlignment.Left
				mk("UIPadding", { PaddingLeft = UDim.new(0, 54) }, b) end
		elseif D.art == "map" then
			-- folded map: three panels, route dots, pin
			local shades = { Color3.fromRGB(220, 245, 220), Color3.fromRGB(180, 230, 200), Color3.fromRGB(220, 245, 220) }
			for i = 0, 2 do
				art(b, "map_fold" .. i, 6 + i * 15, 5, 14, 26, shades[i + 1], 0.12, 0, 0.18, zz)
			end
			for i = 0, 3 do
				art(b, "map_route" .. i, 9 + i * 10, 24 - i * 5, 5, 5, Color3.fromRGB(220, 60, 80), 0.1, 0, 0.5, zz)
			end
			art(b, "map_pin", 40, 4, 9, 9, Color3.fromRGB(220, 60, 80), 0, 0, 0.5, zz)
		elseif D.art == "talk" then
			art(b, "talk_bubble", 8, 5, w - 16, 24, WHITE, 0.12, 0, 0.42, zz)
			art(b, "talk_tail", 13, 26, 11, 11, WHITE, 0.12, 45, 0.25, zz)
			for i = 0, 2 do
				art(b, "talk_dot" .. i, w / 2 - 14 + i * 11, 14, 7, 7,
					Color3.fromRGB(255, 110, 199), 0.05, 0, 0.5, zz)
			end
		elseif D.art == "trail" then
			for i = 0, 4 do
				art(b, "trail_step" .. i, 7 + i * 8, 28 - math.floor(math.sin(i * 1.4) * 7) - i * 3,
					6, 6, CREAM, 0.2, 0, 0.5, zz)
			end
			art(b, "trail_head", w - 19, 4, 13, 13, Color3.fromRGB(46, 205, 110), 0, 45, 0.25, zz)
			art(b, "trail_flag", 6, 6, 12, 8, Color3.fromRGB(220, 60, 80), 0.05, 0, 0.25, zz)
		elseif D.art == "track" then
			art(b, "track_pinHead", 10, 7, 18, 18, Color3.fromRGB(220, 60, 80), 0, 0, 0.5, zz)
			art(b, "track_pinTip", 14, 21, 10, 10, Color3.fromRGB(220, 60, 80), 0, 45, 0.25, zz)
			art(b, "track_pinDot", 15, 12, 8, 8, WHITE, 0, 0, 0.5, zz)
			b.TextXAlignment = Enum.TextXAlignment.Left
			mk("UIPadding", { PaddingLeft = UDim.new(0, 36) }, b)
		elseif D.art == "assign" then
			art(b, "assign_tag", 8, h / 2 - 11, 24, 22, CREAM, 0.08, -12, 0.25, zz)
			art(b, "assign_hole", 12, h / 2 - 7, 7, 7, INK, 0.25, 0, 0.5, zz)
			art(b, "assign_line", 15, h / 2 + 2, 13, 4, ACCENT, 0.2, -12, 0.5, zz)
			b.TextXAlignment = Enum.TextXAlignment.Left
			mk("UIPadding", { PaddingLeft = UDim.new(0, 38) }, b)
		elseif D.art == "leave" then
			art(b, "leave_door", 9, 8, 18, h - 16, CREAM, 0.3, 0, 0.2, zz)
			art(b, "leave_arrow", 13, h / 2 - 3, 15, 6, GOLD, 0, 0, 0.5, zz)
			art(b, "leave_head", 24, h / 2 - 7, 10, 10, GOLD, 0, 45, 0.25, zz)
			b.TextXAlignment = Enum.TextXAlignment.Left
			mk("UIPadding", { PaddingLeft = UDim.new(0, 36) }, b)
		elseif D.art == "skip" then
			for i = 0, 1 do
				art(b, "skip_chevT" .. i, w - 34 + i * 12, h / 2 - 11, 14, 6, WHITE, 0.2, 40, 0.5, zz)
				art(b, "skip_chevB" .. i, w - 34 + i * 12, h / 2 + 4, 14, 6, WHITE, 0.2, -40, 0.5, zz)
			end
			art(b, "skip_bar", w - 12, h / 2 - 11, 5, 22, WHITE, 0.2, 0, 0.5, zz)
			b.TextXAlignment = Enum.TextXAlignment.Left
			mk("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 36) }, b)
		elseif D.art == "next" then
			for i = 0, 1 do
				art(b, "next_chevT" .. i, w - 32 + i * 12, h / 2 - 11, 14, 6, WHITE, 0.1, 40, 0.5, zz)
				art(b, "next_chevB" .. i, w - 32 + i * 12, h / 2 + 4, 14, 6, WHITE, 0.1, -40, 0.5, zz)
			end
			b.TextXAlignment = Enum.TextXAlignment.Left
			mk("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 34) }, b)
		elseif D.art == "eraser" then
			art(b, "eraser_body", 7, 8, w - 14, 16, Color3.fromRGB(255, 180, 210), 0.1, -14, 0.3, zz)
			art(b, "eraser_sleeve", 7, 8, 14, 16, Color3.fromRGB(90, 140, 255), 0.1, -14, 0.3, zz)
			mk("UIPadding", { PaddingTop = UDim.new(0, 20) }, b)
		elseif D.art == "cross" then
			art(b, "cross_barA", w / 2 - 11, h / 2 - 3, 22, 6, WHITE, 0.05, 45, 0.5, zz)
			art(b, "cross_barB", w / 2 - 11, h / 2 - 3, 22, 6, WHITE, 0.05, -45, 0.5, zz)
			b.TextTransparency = 1
		elseif D.art == "offer" then
			for i = 0, 1 do
				art(b, "offer_coin" .. i, 7 + i * 3, h - 17 - i * 8, 20, 9, GOLD, 0.08, 0, 0.5, zz)
			end
			b.TextXAlignment = Enum.TextXAlignment.Left
			mk("UIPadding", { PaddingLeft = UDim.new(0, 32) }, b)
		end
		-- CREW3 hover/press (same feedback language as main HUD)
		do
			local ringF = art(b, "hoverRing", 3, 3, w - 6, h - 6, WHITE, 1, 0, D.radius, zz + 2)
			ringF.Active = false
			local rs = mk("UIStroke", { Color = WHITE, Thickness = 3, Transparency = 1 }, ringF)
			local shade = art(b, "pressShade", 4, 4, w - 8, h - 8, INK, 1, 0, D.radius, zz + 3)
			shade.Active = false
			if b.MouseEnter then b.MouseEnter:Connect(function() rs.Transparency = 0.15 end) end
			if b.MouseLeave then b.MouseLeave:Connect(function() rs.Transparency = 1; shade.BackgroundTransparency = 1 end) end
			if b.MouseButton1Down then b.MouseButton1Down:Connect(function() shade.BackgroundTransparency = 0.72 end) end
			if b.MouseButton1Up then b.MouseButton1Up:Connect(function() shade.BackgroundTransparency = 1 end) end
		end
		if D.art == "hash" then
			local seed = w * 3 + h * 7 + (pos and (math.abs(pos.X.Offset) + math.abs(pos.Y.Offset) * 5) or 0)
			for i = 1, #key do seed += string.byte(key, i) * i end
			art(b, "hash_dot", 6 + (seed % 3) * 5, 5, 8, 8, WHITE, 0.55, 0, 0.5, zz)
			art(b, "hash_arc", w - 24, h - 18, 16, 10, WHITE, 0.65, 0, 0.5, zz)
		end
		return b
	end
	-- drawn portrait (frames only): bg disc, shoulders, head, hair, eyes, smile, cap
	local SKINS = { {255,205,160},{240,180,130},{198,140,95},{150,100,65} }
	local HAIRS = { {60,40,25},{25,25,30},{150,95,45},{220,180,90},{180,60,60} }
	local function portrait(parent, pos, size, seed, z)
		seed = math.abs(math.floor(seed or 1))
		local box = chunky(parent, UDim2.fromOffset(size, size), pos, ACCENT, ACCENT2, math.floor(size * 0.22), z or 45)
		box.ClipsDescendants = true
		local skin = SKINS[seed % #SKINS + 1]
		local hair = HAIRS[math.floor(seed / 3) % #HAIRS + 1]
		local function part(sx, sy, px, py, c, r, zz)
			local f = mk("Frame", { Size = UDim2.new(sx, 0, sy, 0), Position = UDim2.new(px, 0, py, 0),
				BackgroundColor3 = Color3.fromRGB(c[1], c[2], c[3]), BorderSizePixel = 0,
				ZIndex = zz or ((z or 45) + 1) }, box)
			corner(f, r or 99)
			return f
		end
		part(0.86, 0.5, 0.07, 0.68, CFG.accent, 18)              -- shoulders / shirt
		part(0.86, 0.14, 0.07, 0.68, CFG.accent2, 8)             -- collar stripe
		part(0.52, 0.56, 0.24, 0.16, skin, 99)                   -- head
		part(0.56, 0.24, 0.22, 0.10, hair, 99)                   -- hair cap
		part(0.60, 0.10, 0.20, 0.24, CFG.accent2, 99)            -- cap brim band
		part(0.09, 0.11, 0.36, 0.42, {32,28,64}, 99, (z or 45) + 2) -- eye L
		part(0.09, 0.11, 0.56, 0.42, {32,28,64}, 99, (z or 45) + 2) -- eye R
		part(0.13, 0.07, 0.30, 0.55, {255,150,160}, 99, (z or 45) + 2) -- cheek L
		part(0.13, 0.07, 0.59, 0.55, {255,150,160}, 99, (z or 45) + 2) -- cheek R
		local smile = part(0.24, 0.07, 0.39, 0.60, {120,60,50}, 99, (z or 45) + 2)
		smile.Rotation = 0
		return box
	end
	local function stars(parent, pos, n, px, z)
		local s = ""
		for i = 1, 5 do s ..= (i <= n and "★" or "☆") end
		return txt(parent, s, UDim2.fromOffset(120, 24), pos, px or 18, GOLD, Enum.TextXAlignment.Left, z)
	end
	local function statBar(parent, labelText, frac, y, w, color, z)
		txt(parent, labelText, UDim2.fromOffset(86, 18), UDim2.fromOffset(0, y), 12, INK, Enum.TextXAlignment.Left, z)
		local back = mk("Frame", { Size = UDim2.fromOffset(w, 14), Position = UDim2.fromOffset(88, y + 2),
			BackgroundColor3 = Color3.fromRGB(225, 218, 200), BorderSizePixel = 0, ZIndex = z or 45 }, parent)
		corner(back, 7); stroke(back, INK, 2)
		local fill = mk("Frame", { Size = UDim2.new(clamp(frac, 0.03, 1), 0, 1, 0), Position = UDim2.fromOffset(0, 0),
			BackgroundColor3 = color or GREEN, BorderSizePixel = 0, ZIndex = (z or 45) + 1 }, back)
		corner(fill, 7)
		return fill
	end

	-- root overlay (own UIScale: ultrawide capped, phone shrinks)
	local root = mk("Frame", { Name = "WorkerE_Root", Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 40 }, gui)
	local uiScale = mk("UIScale", { Scale = 1 }, root)
	local function fitScale()
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		-- design space 1280x720; cap growth on ultrawide, shrink on phone
		-- DEEP4 BLOCKER FIX: root was NOT counter-scaled, so at any
		-- viewport wider than 1280 (s>1) right/bottom-anchored cards
		-- (objective, minimap, manage panel) slid off-screen -- the
		-- same trap as Bobby's missing JOBS. Root Size=1/s makes the
		-- scaled root exactly viewport-sized. Narrow screens scale
		-- to a 700-unit design width (manage panel is 660 wide).
		local s
		if vp.X < 760 and vp.Y > vp.X then
			s = clamp(vp.X / 700, 0.35, 0.85) -- UI10: match main root floors
		else
			s = clamp(math.min(vp.X / 1280, vp.Y / 720), 0.25, 1.15) -- same as main root: one design space
		end
		uiScale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
		return vp, s
	end
	fitScale()

	-- ===== objective card (top-right, below existing JOBS/SHOP row) =====
	local objCard = chunky(root, UDim2.fromOffset(308, 128), UDim2.new(1, -328, 0, CFG.objY),
		Color3.fromRGB(38, 48, 92), Color3.fromRGB(64, 84, 150), 18, 40)
	objCard.Name = "WorkerE_Objective"
	objCard.Visible = false -- UI16 merged into the one objective card (top-centre)
	local objStep = txt(objCard, "STEP 1/3", UDim2.fromOffset(104, 24), UDim2.fromOffset(12, 6), 14, GOLD)
	local objDist = txt(objCard, "", UDim2.fromOffset(92, 24), UDim2.fromOffset(118, 6), 13,
		Color3.fromRGB(160, 255, 200), Enum.TextXAlignment.Right)
	local objTitle = txt(objCard, CFG.objStart, UDim2.fromOffset(284, 40), UDim2.fromOffset(12, 28), 16, WHITE)
	local objSub = txt(objCard, "", UDim2.fromOffset(284, 34), UDim2.fromOffset(12, 70), 13,
		Color3.fromRGB(205, 220, 245))
	local objBarBack = mk("Frame", { Size = UDim2.fromOffset(284, 10), Position = UDim2.fromOffset(12, 108),
		BackgroundColor3 = Color3.fromRGB(20, 26, 54), BorderSizePixel = 0, ZIndex = 44 }, objCard)
	corner(objBarBack, 5)
	local objBar = mk("Frame", { Size = UDim2.new(0.05, 0, 1, 0), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = GREEN,
		BorderSizePixel = 0, ZIndex = 45 }, objBarBack)
	corner(objBar, 5)
	local objHit = mk("TextButton", { Text = "", Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 47 }, objCard)
	-- CREW-B: the card was secretly a CAREER button. Say so.
	txt(objCard, "CAREER ▸", UDim2.fromOffset(84, 20), UDim2.fromOffset(214, 4), 11,
		Color3.fromRGB(160, 255, 200), Enum.TextXAlignment.Right, 46)

	-- ===== left icon rail =====
	-- WORKERS (hire/manage crew) + CAREER (rank/contracts/stats) +
	-- MAP/TALK/TRAIL. No JOBS button here: taking a job is only the
	-- TAKE A JOB pill, top right. Each rail button is its own
	-- silhouette (see btn art): figures / medal / folded map /
	-- speech bubble / dotted trail.
	local railPos = CFG.railSide == "right" and UDim2.new(1, -68, 0, CFG.railY) or UDim2.fromOffset(10, CFG.railY)
	local rail = mk("Frame", { Name = "WorkerE_Rail", Size = UDim2.fromOffset(58, 5 * 56), -- UI16 slim rail
		Position = railPos, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 40 }, root)
	-- CREW3 rail tray: one chunky dock behind the five buttons so
	-- the rail reads as a designed dock, not floating icons.
	do
		local tray = mk("Frame", { Name = "RailTray", Size = UDim2.fromOffset(58, 280),
			Position = UDim2.fromOffset(0, 0), BackgroundColor3 = Color3.fromRGB(255, 250, 238),
			BackgroundTransparency = 0, BorderSizePixel = 0, ZIndex = 40 }, rail)
		corner(tray, 18); stroke(tray, Color3.fromRGB(0, 150, 160), 3)
	end
	local railBtns = {}
	local function railBtn(i, labelText, color, color2, bw, bh)
		local b = btn(rail, "", UDim2.fromOffset(bw or 52, bh or 52),
			UDim2.fromOffset((58 - (bw or 52)) / 2, (i - 1) * 56 + (52 - (bh or 52)) / 2), -- UI16
			color, color2, 15, 41, labelText)
		b.Name = "Rail_" .. labelText
		local lab = txt(b, labelText, UDim2.fromOffset(bw or 52, 16), UDim2.fromOffset(0, (bh or 52) - 17),
			12, INK, Enum.TextXAlignment.Center, 47)
		lab.Font = Enum.Font.FredokaOne -- CREW3 rail type
		railBtns[labelText] = b
		return b
	end
	railBtn(1, CFG.tab1, Color3.fromRGB(255, 255, 255), Color3.fromRGB(240, 232, 255), 56, 54) -- WORKERS figures
	railBtn(2, CFG.tab2, Color3.fromRGB(255, 255, 255), Color3.fromRGB(226, 250, 238), 56, 54) -- CAREER medal
	railBtn(3, "MAP", Color3.fromRGB(255, 255, 255), Color3.fromRGB(232, 246, 255), 56, 52) -- UI16 grey = map hidden at spawn -- folded map
	railBtn(4, "TALK", Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 238, 248), 56, 52) -- speech bubble
	railBtn(5, "TRAIL", Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 243, 214), 56, 54) -- dotted trail
	-- generated image icons over the drawn rail art (drawn = fallback)
	if state._museIcon then
		-- icons fill the button above the label (62 wide: 50x42 icon,
		-- label strip 44..62); drawn art stays as fallback underneath
		state._museIcon(railBtns[CFG.tab1], "UI_WorkersIcon", 7, 1, 42, 36, 45)
		state._museIcon(railBtns[CFG.tab2], "UI_CareerMedalIcon", 7, 1, 42, 36, 45, "UI_CareerIcon")
		state._museIcon(railBtns["MAP"], "UI_MapPinIcon", 7, 0, 42, 34, 45)
		state._museIcon(railBtns["TALK"], "UI_TalkBubbleIcon", 7, 0, 42, 34, 45)
		state._museIcon(railBtns["TRAIL"], "UI_TrailArrowsIcon", 7, 1, 42, 36, 45)
	end

	-- ===== minimap (next to rail; landmarks from real workspace parts) =====
	local mapPos = CFG.railSide == "right" and UDim2.new(1, -236, 0, CFG.railY) or UDim2.fromOffset(74, CFG.railY) -- UI16 beside slim rail
	local mapCard = chunky(root, UDim2.fromOffset(124, 136), mapPos, -- UI16 smaller minimap
		Color3.fromRGB(24, 60, 44), Color3.fromRGB(36, 92, 64), 18, 40)
	mapCard.Name = "WorkerE_Minimap"
	mapCard.Visible = false -- UI16 hidden at spawn, MAP toggles it
	txt(mapCard, "MAP", UDim2.fromOffset(60, 20), UDim2.fromOffset(10, 4), 13, GOLD)
	-- CREW2: plot clamps at 110 studs; label said 220
	local mapRange = txt(mapCard, "±110m", UDim2.fromOffset(56, 20), UDim2.fromOffset(58, 4), 11,
		Color3.fromRGB(190, 240, 210), Enum.TextXAlignment.Right)
	local mapPlot = mk("Frame", { Size = UDim2.fromOffset(108, 104), Position = UDim2.fromOffset(8, 26), -- UI16
		BackgroundColor3 = Color3.fromRGB(52, 130, 84), BorderSizePixel = 0, ZIndex = 42,
		ClipsDescendants = true }, mapCard)
	corner(mapPlot, 12); stroke(mapPlot, INK, 2)
	for i = 1, 3 do -- road grid
		mk("Frame", { Size = UDim2.fromOffset(108, 6), Position = UDim2.fromOffset(0, i * 26),
			BackgroundColor3 = Color3.fromRGB(90, 92, 105), BorderSizePixel = 0, ZIndex = 42 }, mapPlot)
		mk("Frame", { Size = UDim2.fromOffset(6, 104), Position = UDim2.fromOffset(i * 27, 0),
			BackgroundColor3 = Color3.fromRGB(90, 92, 105), BorderSizePixel = 0, ZIndex = 42 }, mapPlot)
	end
	local function mapDot(color, size, glyph)
		local d = mk("Frame", { Size = UDim2.fromOffset(size, size), Position = UDim2.fromOffset(54, 52), -- UI16 BackgroundColor3 = color,
			BorderSizePixel = 0, ZIndex = 46, AnchorPoint = Vector2.new(0.5, 0.5) }, mapPlot)
		corner(d, 99); stroke(d, INK, 2)
		if glyph then txt(d, glyph, UDim2.fromScale(1, 1), UDim2.fromOffset(0, -1), 11, WHITE, Enum.TextXAlignment.Center, 47) end
		return d
	end
	local mapPlayer = mapDot(Color3.fromRGB(64, 196, 255), 18, "▲")
	local mapTarget = mapDot(GREEN, 16, "★")
	-- UI16 unique detail: height chevron pinned to the dirt star --
	-- roof dirt and ground dirt plotted identically, so the map
	-- said "here" while the dirt was a scaffold above you. Shape
	-- (▲ up / ▼ down), shown only past the same 8-stud gap the
	-- objective readout names; this star's own badge, no template.
	local mapHeight = txt(mapTarget, "", UDim2.fromOffset(14, 14),
		UDim2.fromOffset(10, -8), 12, GOLD, Enum.TextXAlignment.Center, 48)
	mapHeight.TextStrokeTransparency = 0.2
	-- CREW-PW-UI11 unique detail: sonar ripple around the dirt star.
	-- Rings expand off the target dot; gold + slow while the dot is
	-- pinned to the map edge (dirt beyond +-110m, keep walking),
	-- green + quick once it is really plotted (dirt in range).
	-- Shape/motion, not colour-only; reduced motion holds one ring.
	local mapRipple = mk("Frame", { Name = "MapTargetRipple",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.6, 1.6), ZIndex = 45 }, mapTarget)
	corner(mapRipple, 99)
	-- (WorkerE-local stroke() returns nil; mk the UIStroke directly)
	local mapRippleStroke = mk("UIStroke", { Color = GREEN, Thickness = 2,
		Transparency = 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, mapRipple)
	local mapMarks, mapMarkLabels = {}, {}
	for i = 1, 8 do
		mapMarks[i] = mapDot(GOLD, 11, nil)
		-- UI15 unique detail: landmark dots wore no label (three
		-- identical gold dots; colour was the only read). W = Wanda
		-- (shopkeeper), H = homeowner, $ = shop.
		mapMarkLabels[i] = txt(mapMarks[i], "", UDim2.fromScale(1, 1),
			UDim2.fromOffset(0, -1), 8, INK, Enum.TextXAlignment.Center, 47)
	end
	local mapUserOn = false -- UI16: minimap hidden at spawn, MAP toggles it on

	-- ===== hidden-at-spawn container: backdrop + panels + card + dialogue =====
	local hidden = mk("Frame", { Name = "WorkerE_Hidden", Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 60, Visible = false }, root)
	local backdrop = mk("TextButton", { Name = "WorkerE_Backdrop", Text = "",
		Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = Color3.fromRGB(16, 14, 40),
		BackgroundTransparency = 0.45, BorderSizePixel = 0, ZIndex = 60, AutoButtonColor = false }, hidden)

	-- management panel
	local panel = chunky(hidden, UDim2.fromOffset(660, 500), UDim2.new(0.5, -330, 0.5, -250),
		CREAM, Color3.fromRGB(255, 255, 255), 22, 61)
	panel.Name = "WorkerE_Manage"
	panel.Active = true -- UI10: panel-background clicks reached the backdrop and closed it
	state._wePanel = panel -- CREW-PW-UI8: topbar clamp in updateScale
	-- seed the clamp now: this panel is built after boot's updateScale,
	-- which early-outs until the viewport changes.
	if state._designH and state._topY then
		panel.Position = UDim2.new(0.5, -330, 0,
			math.max(state._designH / 2 - 250, state._topY))
	end
	for i = 0, 11 do -- awning header
		local c = (i % 2 == 0) and ACCENT or WHITE
		local st = mk("Frame", { Size = UDim2.new(1 / 12, 0, 0, 34), Position = UDim2.new(i / 12, 0, 0, 0),
			BackgroundColor3 = c, BorderSizePixel = 0, ZIndex = 62 }, panel)
		corner(st, 8)
		local sc = mk("Frame", { Size = UDim2.new(1 / 12, 0, 0, 18), Position = UDim2.new(i / 12, 0, 0, 26),
			BackgroundColor3 = c, BorderSizePixel = 0, ZIndex = 62 }, panel)
		corner(sc, 99)
	end
	txt(panel, CFG.panelTitle, UDim2.fromOffset(420, 34), UDim2.fromOffset(18, 40), 24, INK, Enum.TextXAlignment.Left, 63)
	local panelClose = btn(panel, "✕", UDim2.fromOffset(44, 40), UDim2.fromOffset(600, 38),
		Color3.fromRGB(255, 92, 92), Color3.fromRGB(255, 150, 120), 18, 64)
	local tabBtns, curTab = {}, CFG.tab1
	local tabs = { CFG.tab1, CFG.tab2 } -- WORKERS | CAREER only
	for i, t in ipairs(tabs) do
		-- UI16 tabs wear their rail colours: WORKERS purple, CAREER green
		tabBtns[t] = btn(panel, t, UDim2.fromOffset(212, 44), UDim2.fromOffset(18 + (i - 1) * 222, 82),
			t == CFG.tab1 and Color3.fromRGB(139, 92, 246) or Color3.fromRGB(20, 150, 110),
			t == CFG.tab1 and Color3.fromRGB(190, 140, 255) or Color3.fromRGB(90, 230, 180), 16, 64, t)
	end
	local search = mk("TextBox", { Name = "WorkerE_Search", Text = "", PlaceholderText = "Search…",
		Size = UDim2.fromOffset(128, 44), Position = UDim2.fromOffset(468, 82),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 15,
		TextColor3 = INK, PlaceholderColor3 = Color3.fromRGB(150, 145, 170), ZIndex = 64,
		ClearTextOnFocus = false }, panel)
	corner(search, 14); stroke(search, INK, 3)
	state._weSearch = search -- UI13: key handlers check focus
	local searchClear = btn(panel, "CLR", UDim2.fromOffset(46, 44), UDim2.fromOffset(602, 82),
		Color3.fromRGB(255, 92, 92), Color3.fromRGB(255, 150, 120), 13, 64)

	local list = mk("ScrollingFrame", { Name = "WorkerE_List", Size = UDim2.fromOffset(624, 348),
		Position = UDim2.fromOffset(18, 136), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 8, ScrollBarImageColor3 = ACCENT, CanvasSize = UDim2.fromOffset(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 62 }, panel)
	mk("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	txt(panel, CFG.panelFoot, UDim2.fromOffset(624, 20), UDim2.fromOffset(18, 472), 12,
		Color3.fromRGB(110, 105, 140), Enum.TextXAlignment.Center, 63)

	-- NPC / worker stat card
	local card = chunky(hidden, UDim2.fromOffset(348, 452), UDim2.new(0.5, -174, 0.5, -226),
		CREAM, WHITE, 22, 70)
	card.Name = "WorkerE_Card"; card.Visible = false
	state._weCard = card -- UI11: topbar clamp in updateScale, like the manage panel
	if state._designH and state._topY then
		card.Position = UDim2.new(0.5, -174, 0,
			math.max(state._designH / 2 - 226, state._topY))
	end
	card.Active = true -- UI10: same backdrop click-through as the panel
	local cardPortrait = portrait(card, UDim2.fromOffset(18, 18), 104, 7, 71)
	local cardName = txt(card, "—", UDim2.fromOffset(196, 52), UDim2.fromOffset(136, 16), 21, INK, Enum.TextXAlignment.Left, 72)
	local cardRole = txt(card, "—", UDim2.fromOffset(196, 24), UDim2.fromOffset(136, 66), 14, ACCENT, Enum.TextXAlignment.Left, 72)
	local cardStars = stars(card, UDim2.fromOffset(136, 92), 3, 20, 72)
	local cardBars = mk("Frame", { Size = UDim2.fromOffset(312, 96), Position = UDim2.fromOffset(18, 140),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 71 }, card)
	local cardMatch = txt(card, "Match 0%", UDim2.fromOffset(312, 30), UDim2.fromOffset(18, 252), 19, -- CREW-B: 4 worker bars end 248, was 244
		Color3.fromRGB(24, 150, 80), Enum.TextXAlignment.Center, 72)
	local matchBack = mk("Frame", { Size = UDim2.fromOffset(312, 16), Position = UDim2.fromOffset(18, 286),
		BackgroundColor3 = Color3.fromRGB(225, 218, 200), BorderSizePixel = 0, ZIndex = 71 }, card)
	corner(matchBack, 8); stroke(matchBack, INK, 2)
	local matchFill = mk("Frame", { Size = UDim2.new(0.5, 0, 1, 0), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = GREEN,
		BorderSizePixel = 0, ZIndex = 72 }, matchBack)
	corner(matchFill, 8)
	local cardNote = txt(card, "", UDim2.fromOffset(312, 64), UDim2.fromOffset(18, 310), 12, -- UI10: 237-char note clipped in 44px
		Color3.fromRGB(90, 85, 120), Enum.TextXAlignment.Center, 72)
	local offerBtn = btn(card, "TRACK", UDim2.fromOffset(104, 54), UDim2.fromOffset(18, 382), GREEN,
		Color3.fromRGB(120, 255, 170), 17, 73)
	local assignBtn = btn(card, "ASSIGN", UDim2.fromOffset(104, 54), UDim2.fromOffset(130, 382),
		Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255), 17, 73)
	local leaveBtn = btn(card, "LEAVE", UDim2.fromOffset(104, 54), UDim2.fromOffset(242, 382),
		Color3.fromRGB(255, 92, 92), Color3.fromRGB(255, 150, 120), 17, 73)

	-- dialogue box
	-- UI10: 158 tall clipped Wanda's 4-line first line; bottom
	-- still clears hotbar, 680 fits 700 portrait
	-- UI19 declutter: cream like the HUD (was a dark navy slab, a
	-- second game), 620 wide with breathing room, bottom-anchored
	-- ABOVE the hotbar (bottom edge DH-108) so Wanda + objective
	-- stay visible; no portrait, name tag + line dots only.
	local dlg = chunky(hidden, UDim2.fromOffset(620, 172), UDim2.new(0.5, 0, 1, -108),
		Color3.fromRGB(255, 250, 238), Color3.fromRGB(255, 255, 255), 20, 70)
	dlg.AnchorPoint = Vector2.new(0.5, 1)
	dlg.Active = true -- UI10: backdrop click-through
	dlg.Name = "WorkerE_Dialogue"; dlg.Visible = false
	local nameTag = chunky(dlg, UDim2.fromOffset(320, 38), UDim2.fromOffset(18, 14), ACCENT, ACCENT2, 12, 72)
	local nameTxt = txt(nameTag, CFG.npcName, UDim2.fromOffset(304, 38), UDim2.fromOffset(12, 0), 18, WHITE, Enum.TextXAlignment.Left, 73)
	nameTxt.TextStrokeTransparency = 1
	local dlgText = txt(dlg, "", UDim2.fromOffset(576, 66), UDim2.fromOffset(22, 58), 19, INK, Enum.TextXAlignment.Left, 72)
	dlgText.TextYAlignment = Enum.TextYAlignment.Top
	dlgText.TextStrokeTransparency = 1 -- ink on cream needs no stroke halo
	-- line dots: how much talk is left, at a glance (no counter card)
	local dlgDots = {}
	for i = 1, #CFG.lines do
		dlgDots[i] = art(dlg, "dlgDot" .. i, 22 + (i - 1) * 18, 140, 11, 11, ACCENT, 0.75, 0, 0.5, 73)
	end
	local skipBtn = btn(dlg, "SKIP ▸▸", UDim2.fromOffset(124, 42), UDim2.fromOffset(330, 120),
		Color3.fromRGB(90, 100, 160), Color3.fromRGB(140, 155, 220), 14, 73)
	local nextBtn = btn(dlg, "NEXT ▸", UDim2.fromOffset(140, 42), UDim2.fromOffset(462, 120), GREEN,
		Color3.fromRGB(120, 255, 170), 15, 73)
	local dlgHit = mk("TextButton", { Text = "", Size = UDim2.new(1, -40, 0, 104),
		Position = UDim2.fromOffset(16, 8), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 71 }, dlg)

	-- proximity talk chip (HUD, hidden until near an NPC)
	local chip = chunky(root, UDim2.fromOffset(300, 46), UDim2.new(0.5, -150, 1, -238),
		Color3.fromRGB(38, 48, 92), Color3.fromRGB(64, 84, 150), 16, 40)
	chip.Name = "WorkerE_TalkChip"; chip.Visible = false
	local chipText = txt(chip, "Hold E — Talk", UDim2.fromOffset(284, 46), UDim2.fromOffset(8, 0), 16,
		WHITE, Enum.TextXAlignment.Center, 45)

	-- ===== data adapters (real state; CFG.kind = "jobs" | "soap") =====
	local trackedName, roleOf, trailOn = nil, {}, true
	local nearNpc = nil -- UI16 declared early: openDlg guards on it
	local function fmtN(n)
		n = math.floor(tonumber(n) or 0)
		local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
		return (n < 0 and "-" or "") .. s
	end
	local function jobRows()
		local rows = {}
		if CFG.kind == "soap" then
			if not state then return rows end
			local prev = true
			for i, st in ipairs(STATIONS) do
				local owned = state.owned and state.owned[st.id]
				rows[#rows + 1] = { name = st.name, seed = i * 3,
					sub = owned and "BUILT — running" or (prev and ("Next build  $" .. fmtN(st.cost)) or "Locked — build in order"),
					stars = clamp(1 + math.floor(i / 3), 1, 5),
					bars = { { "Power", clamp(i / #STATIONS, 0.1, 1) },
						{ "Value", clamp(math.log10(st.cost) / 6, 0.1, 1) },
						{ "Ready", owned and 1 or (prev and clamp((state.cash or 0) / st.cost, 0.05, 1) or 0.05) } },
					match = owned and 100 or clamp(math.floor(100 * (state.cash or 0) / st.cost), 3, 99),
					matchLabel = owned and "Built" or "Affordability",
					action = owned and "TRACK" or "TRACK BUILD",
					note = st.desc .. "  •  Tracking points the green arrows at your plot.",
					role = owned and "Running" or "Planned" }
				prev = prev and owned
			end
			return rows
		end
		if not state or not state.jobs then return rows end
		for i, j in ipairs(state.jobs) do
			local lvl = tonumber(j.level or j.levelReq) or 1
			local est = tonumber(j.estMinutes) or 6
			local pay = tonumber(j.pay) or 0
			local locked = (tonumber(state.level) or 1) < lvl
			rows[#rows + 1] = { name = tostring(j.name or ("Job " .. i)), seed = i * 5 + lvl,
				sub = (j.tier == "big" and "BIG" or "QUICK") .. "  •  $" .. fmtN(pay) ..
					"  •  ~" .. est .. " min  •  Lv " .. lvl .. (locked and "  (locked)" or "") ..
					(j.savedPct and string.format("  •  SAVED %.1f%%", j.savedPct) or ""),
				stars = clamp(1 + math.floor(lvl / 2) + (j.tier == "big" and 1 or 0), 1, 5),
				bars = { { "Pay", clamp(pay / 4000, 0.08, 1) },
					{ "Speed", clamp(8 / math.max(est, 1), 0.08, 1) },
					{ "Finish", clamp((tonumber(j.finishPct) or 90) / 100, 0.1, 1) } },
				match = locked and clamp(70 - (lvl - (state.level or 1)) * 12, 8, 65)
					or clamp(78 + math.floor(pay / 500) - math.floor(est / 6), 60, 98),
				matchLabel = "Customer match", action = "TRACK JOB",
				note = "Tracking just marks it in TAKE A JOB. Tap TAKE A JOB (top right) to start.",
				role = j.tier == "big" and "Big project" or "Quick job" }
		end
		return rows
	end
	-- DEEP5 hiring panel: REAL server workers (hire cost charged,
	-- wage/net per minute, persisted). Defs + hired state come from
	-- the server payload; server crew models work on your job site.
	local hired = {} -- name -> { role=, helper=, id= } (synced from state)
	local function workerRemote()
		-- CREW-B: was FindFirstChild("Remotes") -- with duplicate
		-- server copies that can be the stale folder, so HIRE/FIRE/
		-- ASSIGN fired into a dead folder and silently did nothing.
		-- Use the folder the rest of the client bound (best score).
		local ok, ev = pcall(function()
			local folder = settings._boundFolder
			if not folder or not folder.Parent then
				local rs = game:GetService("ReplicatedStorage")
				folder = rs and rs:FindFirstChild("Remotes")
			end
			return folder and folder:FindFirstChild("WorkerAction")
		end)
		return ok and ev or nil
	end
	local function workerRow(def, i)
		local w = state and state.workers and state.workers[def.id]
		local isHired = type(w) == "table" and w.hired == true
		local role = (isHired and w.role) or def.best
		local coins = state and tonumber(state.coins) or 0
		-- CREW-B: net for the CURRENT role (server math mirrored:
		-- floor(earn*1.25+0.5)-wage on best, floor(earn+0.5)-wage
		-- otherwise). The row used to quote best-role net even
		-- after ASSIGN moved them off it.
		local netNow = math.floor((def.earn or 0) * (role == def.best and 1.25 or 1) + 0.5) - def.wage
		return { name = def.name, seed = i * 7 + 3, worker = true, hired = isHired,
			workerId = def.id, wage = def.wage, cost = def.cost, role = role,
			afford = coins >= def.cost,
			-- one line at 13px in the 310px row slot (hire cost
			-- lives on the HIRE button label now)
			sub = (isHired and ("HIRED " .. role .. "  \u{2022}  +" .. netNow .. " coins/min"
					.. (role == def.best and " (best role)" or " (best " .. def.best .. ")"))
				or ("Candidate  \u{2022}  best " .. def.best
					.. "  \u{2022}  +" .. (def.netBest or 0) .. " coins/min net")),
			mini = string.format("SPD%d SKL%d STA%d %d coins/m", def.speed, def.skill, def.stamina, def.wage),
			stars = def.stars,
			bars = { { "Speed", def.speed / 100 }, { "Skill", def.skill / 100 },
				{ "Stamina", def.stamina / 100 }, { "Wage", clamp(def.wage / 120, 0.06, 1) } },
			match = isHired and 100 or clamp(math.floor(100 * coins / math.max(def.cost, 1)), 3, 99),
			matchLabel = isHired and "On your crew" or "Affordability",
			action = isHired and "FIRE" or "HIRE", action2 = "ASSIGN",
			actionLabel = isHired and "FIRE" or ("HIRE\n" .. fmtN(def.cost) .. " coins"),
			note = isHired and ("On site they spray real dirt beside you (role sets where). Net after wages each minute on site, capped at the job pay per job. Best: " .. def.best .. " (+25%). ASSIGN cycles roles.")
				or ("One-time hire " .. fmtN(def.cost) .. " coins, then they spray dirt beside you on site, net +" .. (def.netBest or 0) .. " coins/min on " .. def.best .. " after wages."
					.. (coins < def.cost and (" Need " .. fmtN(def.cost - coins) .. " more coins.") or " Saved to your crew.")) }
	end
	local function crewRows()
		local rows = {}
		if not state or not state.workerDefs then return rows end
		for i, def in ipairs(state.workerDefs) do rows[#rows + 1] = workerRow(def, i) end
		return rows
	end
	-- PW proof round 3: hired crew are SERVER-built models that
	-- spawn on the owner's job site and visibly spray dirt there.
	-- The old client-side CrewHelper follower is retired -- spawning
	-- it too showed every worker twice. syncHelpers now only
	-- destroys any leftover client helper from an older session.
	local function syncHelpers()
		for name, h in pairs(hired) do
			if h.helper then h.helper.model:Destroy() end
			hired[name] = nil
		end
		for _, inst in ipairs(workspace:GetChildren()) do
			if inst.Name:sub(1, 11) == "CrewHelper_" then inst:Destroy() end
		end
	end
	local function statRows()
		local rows = {}
		if CFG.kind == "soap" then
			if not state then return rows end
			local built = 0
			for _, st in ipairs(STATIONS) do if state.owned and state.owned[st.id] then built += 1 end end
			rows[1] = { name = "Soap empire", seed = 4,
				sub = "Lv " .. (state.level or 1) .. "  •  Prestige " .. (state.prestige or 0) ..
					"  •  $" .. fmtN(state.cash or 0),
				stars = clamp(1 + math.floor(built / 3), 1, 5),
				bars = { { "Stations", built / #STATIONS }, { "Workers", (state.workers or 0) / 5 },
					{ "Auto", clamp((state.auto or 0) / 4, 0.05, 1) } },
				match = clamp(math.floor(100 * built / #STATIONS), 0, 100), matchLabel = "Factory built",
				action = "TRACK", note = "Bars read live from your factory state.", role = "Owner" }
			for i, q in ipairs(QUESTS) do
				local prog = tonumber(state[q.field]) or 0
				rows[#rows + 1] = { name = q.name, seed = i * 6,
					sub = fmtN(math.min(prog, q.goal)) .. " / " .. fmtN(q.goal) .. "  •  reward $" .. fmtN(q.reward),
					stars = clamp(1 + i, 1, 5),
					bars = { { "Progress", clamp(prog / q.goal, 0.03, 1) } },
					match = clamp(math.floor(100 * prog / q.goal), 0, 100), matchLabel = "Quest progress",
					action = "TRACK", note = "Claim finished quests in the QUESTS panel.", role = "Quest" }
			end
			return rows
		end
		local lvl = state and tonumber(state.level) or 1
		local xp = state and tonumber(state.xp) or 0
		local xpNext = state and tonumber(state.xpNext) or 100
		rows[1] = { name = CFG.careerName, seed = 6,
			sub = "Lv " .. lvl .. "  •  " .. (state and state.jobsDone or 0) .. " jobs done  •  " ..
				fmtN(state and state.coins or 0) .. " coins",
			stars = clamp(1 + math.floor(lvl / 3), 1, 5),
			bars = { { "XP", clamp(xp / math.max(xpNext, 1), 0.03, 1) },
				{ "Level", clamp(lvl / 20, 0.08, 1) },
				{ "Jobs", clamp((state and tonumber(state.jobsDone) or 0) / 40, 0.05, 1) } },
			match = clamp(math.floor(100 * xp / math.max(xpNext, 1)), 0, 100), matchLabel = "To next level",
			action = "JOBS \u{25B8}", note = "Bars read live from your saved progress. Taking a job: TAKE A JOB (top right).", role = CFG.roles[1] }
		-- contracts live in CAREER (daily + weekly), not a jobs tab
		if state and type(state.contract) == "table" and state.contract.text then
			local c = state.contract
			rows[#rows + 1] = { name = "Daily contract", seed = 21,
				sub = tostring(c.text) .. "  •  reward " .. fmtN(c.reward or 0) .. " coins"
					.. (c.done and "  •  DONE today" or ""),
				stars = 3, bars = { { "Today", c.done and 1 or 0.15 } },
				match = c.done and 100 or 0, matchLabel = c.done and "Complete" or "In progress",
				action = "JOBS \u{25B8}", note = "Finish it by washing jobs -- TAKE A JOB (top right).", role = "Contract" }
		end
		if state and type(state.weekly) == "table" and state.weekly.text then
			local wk = state.weekly
			local goal = math.max(tonumber(wk.goal) or 1, 1)
			rows[#rows + 1] = { name = "Weekly contract", seed = 33,
				sub = tostring(wk.text) .. "  •  " .. tostring(wk.prog or 0) .. "/" .. tostring(goal)
					.. "  •  reward " .. fmtN(wk.reward or 0) .. " coins" .. (wk.done and "  •  DONE" or ""),
				stars = 4, bars = { { "Week", clamp((tonumber(wk.prog) or 0) / goal, 0.03, 1) } },
				match = clamp(math.floor(100 * (tonumber(wk.prog) or 0) / goal), 0, 100),
				matchLabel = "Weekly progress",
				action = "JOBS \u{25B8}", note = "Every finished job counts. TAKE A JOB (top right).", role = "Contract" }
		end
		return rows
	end
	local function rowsFor(tab)
		-- WORKERS = hire/manage crew only. CAREER = rank + contracts
		-- + stats (the old JOBS/STATS management tabs, merged).
		if tab == CFG.tab1 then return crewRows()
		else return statRows() end
	end

	-- ===== panel / card / dialogue behaviour =====
	local curRow = nil
	local function showOnly(which) -- which: "panel" | "card" | "dlg" | nil
		hidden.Visible = which ~= nil
		panel.Visible = which == "panel"
		card.Visible = which == "card"
		dlg.Visible = which == "dlg"
		state._workerEOpen = which ~= nil
		state._dlgOpen = which == "dlg" -- UI19 toast stack + guard read this
		backdrop.Visible = which == "panel" or which == "card" -- dialogue: no dim over the NPC
		if state._stackLayout then state._stackLayout() end
		if which ~= nil and settings._hideNextJob then settings._hideNextJob() end
		if which ~= nil then
			-- CREW-B: one modal at a time (close SHOP/TAKE A JOB/
			-- SET/TROPHIES under us) and never keep spraying
			-- behind the panel -- M/T could open this mid-spray.
			state._inShowOnly = true
			closePanels() -- also closes co-op via state._closeCoop
			state._inShowOnly = false
			if spraying then
				mouseHeld, touchHeld = false, false
				stopSpraying()
			end
		end
	end
	state._closeWorkerE = function() showOnly(nil) end
	-- UI14: closing WorkerE (X/backdrop/LEAVE/SKIP/Escape) left a
	-- live co-op invite popup hidden until the next StateUpdate
	-- (up to 5s) while the objective said ACCEPT in the popup.
	-- Main-panel toggle-close got this refresh in ui9; WE did not.
	local _showOnly = showOnly
	showOnly = function(which)
		_showOnly(which)
		if which == nil and state._coopUI and state._coopUI.refresh then
			state._coopUI.refresh()
		end
	end
	local cardRefreshHoldUntil = 0
	-- UI13: FIRE arm state lives in a table declared before
	-- openCard/rebuildList (both read it; the old fireArmId local
	-- sat after openCard, so the card could not show the arm).
	-- Window 6s: the confirm toast itself holds ~3.3s, so the old
	-- 3s window lapsed while reading it and the next tap silently
	-- re-armed. Armed FIRE reads SURE? on card + list row, with a
	-- draining fuse strip on the card button (this button's own
	-- pressure-gauge motif, no shared gloss) so the deadline is
	-- visible, not guessed.
	local fireArm = { id = nil, at = -9, window = 6 }
	local fireFuse = mk("Frame", { Name = "FireFuse", BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 7), BackgroundColor3 = GOLD,
		ZIndex = 76, Visible = false }, offerBtn)
	local function fireArmedFor(row)
		return row and row.worker and row.hired
			and fireArm.id == row.workerId
			and os.clock() - fireArm.at <= fireArm.window
	end
	local function syncFireFuse(row)
		local left = fireArm.window - (os.clock() - fireArm.at)
		if not fireArm.id or left <= 0
			or (row and not fireArmedFor(row)) then
			fireFuse.Visible = false
			return
		end
		fireFuse.Visible = true
		fireFuse.Size = UDim2.new(clamp(left / fireArm.window, 0, 1), 0, 0, 7)
		if not settings.reducedMotion then
			pcall(function()
				TweenService:Create(fireFuse, TweenInfo.new(left,
					Enum.EasingStyle.Linear),
					{ Size = UDim2.new(0, 0, 0, 7) }):Play()
			end)
		end
	end
	local function openCard(row)
		curRow = row
		row._coinsAtOpen = state and tonumber(state.coins) or 0
		cardPortrait:Destroy()
		cardPortrait = portrait(card, UDim2.fromOffset(18, 18), 104, row.seed, 71)
		cardName.Text = row.name
		cardRole.Text = row.role or ""
		local s = ""
		for i = 1, 5 do s ..= (i <= row.stars and "★" or "☆") end
		cardStars.Text = s
		for _, c in ipairs(cardBars:GetChildren()) do c:Destroy() end
		for i, b in ipairs(row.bars) do
			statBar(cardBars, b[1], b[2], (i - 1) * 30, 200, i == 1 and GREEN or (i == 2 and ACCENT or GOLD), 72)
		end
		cardMatch.Text = (row.matchLabel or "Match") .. "  " .. math.floor(row.match) .. "%"
		matchFill.Size = UDim2.new(clamp(row.match / 100, 0.02, 1), 0, 1, 0)
		cardNote.Text = row.note or ""
		offerBtn.Text = fireArmedFor(row) and "SURE?"
			or (row.actionLabel or row.action or "TRACK") -- UI13
		syncFireFuse(row)
		offerBtn.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92)
			or (row.worker and not row.hired and row.afford == false
				and Color3.fromRGB(200, 130, 60) or GREEN)
		assignBtn.Visible = row.worker == true
		assignBtn.BackgroundColor3 = (row.worker and not row.hired)
			and Color3.fromRGB(120, 125, 145) or Color3.fromRGB(139, 92, 246)
		if settings.textScale ~= 1 and settings.R8 then settings.R8.applyA11y() end -- UI12 stat bars
		showOnly("card")
	end
	local workerActionAt = {} -- UI13: fire arm state is fireArm above
	local function doAction(row, which)
		if not row then return end
		if row.worker and which == "assign" then
			if not row.hired then showToast("Hire " .. row.name .. " first, then ASSIGN a role.", true); return end
			-- UI16: a double-tap cycled two roles and fired twice,
			-- skipping the role the player meant to land on.
			if os.clock() - (workerActionAt["assign:" .. tostring(row.workerId)] or -9) < 0.4 then
				showToast("One sec -- that role change is still going through.", true)
				return
			end
			workerActionAt["assign:" .. tostring(row.workerId)] = os.clock()
			local idx = 1
			for i, r in ipairs(CFG.roles) do if r == row.role then idx = i end end
			local newRole = CFG.roles[idx % #CFG.roles + 1]
			local ev = workerRemote()
			-- UI10: no remote used to advance the role locally anyway
			if not ev then showToast("Crew panel is still connecting - try again in a sec.", true); return end
			ev:FireServer("assign", row.workerId, newRole)
			-- CREW-B: advance the row itself, or every ASSIGN click
			-- recomputed the same "next" role from the stale row and
			-- the card kept showing the old role.
			row.role = newRole
			objSub.Text = row.name .. " \u{2192} " .. newRole .. " (best role earns +25%)"
			return
		end
		if row.worker then
			-- UI10: FIRE is one tap next to ASSIGN and forfeits the
			-- hire cost -- two-tap confirm. Hire/fire also get a
			-- 1s guard so a double-tap cannot re-fire before the
			-- StateUpdate rebuilds the row.
			if row.hired and not fireArmedFor(row) then
				fireArm.id, fireArm.at = row.workerId, os.clock()
				showToast("Fire " .. row.name .. "? Hire cost is not refunded. Tap FIRE again to confirm.", true) -- UI12: was deferred unseen behind WorkerE
				-- UI13: arm is visible where the tap lands (card
				-- SURE? + fuse; list row via rebuildList), and it
				-- visibly expires instead of lapsing in silence.
				if card.Visible and curRow
					and curRow.workerId == row.workerId then
					offerBtn.Text = "SURE?"
					syncFireFuse(row)
				end
				local armedId = row.workerId
				task.delay(fireArm.window + 0.05, function()
					if fireArm.id ~= armedId
						or os.clock() - fireArm.at <= fireArm.window then
						return
					end
					fireArm.id = nil
					fireFuse.Visible = false
					if card.Visible and curRow
						and curRow.workerId == armedId then
						offerBtn.Text = curRow.actionLabel
							or curRow.action or "FIRE"
					end
					if panel.Visible and state._weRebuild then
						state._weRebuild()
					end
				end)
				return
			end
			-- UI16: orange unaffordable HIRE still fired at the
			-- server and waited for its refusal; the client already
			-- knows the shortfall -- say it here, fire nothing.
			if not row.hired and row.afford == false then
				showToast("Hiring " .. row.name .. " costs " .. fmtN(row.cost or 0) .. " coins"
					.. " -- need " .. fmtN(math.max(0, (row.cost or 0)
						- (state and tonumber(state.coins) or 0))) .. " more.", true)
				return
			end
			fireArm.id = nil
			fireFuse.Visible = false
			if os.clock() - (workerActionAt[row.workerId] or -9) < 1 then
				showToast("One sec -- that crew change is still going through.", true)
				return
			end
			workerActionAt[row.workerId] = os.clock()
			local ev = workerRemote()
			if not ev then showToast("Crew panel is still connecting - try again in a sec.", true); return end
			ev:FireServer(row.hired and "fire" or "hire", row.workerId, row.role)
			objSub.Text = row.hired and ("Letting " .. row.name .. " go\u{2026}")
				or ("Hiring " .. row.name .. " for " .. fmtN(row.cost or 0) .. " coins" .. "\u{2026}")
			return
		end
		-- SWEEP-B: TRACK wrote to the retired (hidden) WorkerE
		-- objective card and promised green arrows that never
		-- came -- a dead button. It now opens the one job list.
		trackedName = nil
		showOnly(nil)
		if rebuildJobs then rebuildJobs() end
		if showPanel and jobsPanel then showPanel(jobsPanel) end
		showToast("Pick a job -- QUICK up top, BIG below. Leaving saves progress.", true)
	end
	-- row pool: buttons are created ONCE and reused (rebuilds never
	-- spawn new buttons -- perf + click-sweep safety)
	local rowPool, emptyRow, emptyLabel = {}, nil, nil
	local rebuildList
	-- CREW-B: panel used to rebuild only on a ~6s tick, so after
	-- HIRE/FIRE/ASSIGN (or first state landing) it kept showing the
	-- stale row -- HIRE again on a hired worker, "Waiting for
	-- server…" over a loaded roster. Signature-guard instead:
	-- rebuild the moment the inputs the rows read actually change.
	local lastPanelSig = nil
	local function panelSig()
		local parts = { curTab, search.Text or "",
			tostring(state.coins), tostring(state.level),
			tostring(state.xp), tostring(state.jobsDone),
			tostring(state.prestige), -- UI13: CAREER row reads it
			-- UI16: SURE? arm lives on the row; sig must flip on
			-- arm/expiry or the list kept a stale FIRE/SURE?
			tostring(fireArm.id) }
		if type(state.workerDefs) == "table" then
			for _, def in ipairs(state.workerDefs) do
				local w = state.workers and state.workers[def.id]
				-- UI13: row reads def cost/wage/best/net too; a
				-- balance change mid-panel left stale prices up
				-- UI16: row also reads name/stats/stars/earn (net
				-- math); a server rebalance left stale cards up.
				parts[#parts + 1] = def.id .. ":"
					.. tostring(type(w) == "table" and w.hired)
					.. ":" .. tostring(type(w) == "table" and w.role)
					.. ":" .. tostring(def.cost) .. ":" .. tostring(def.wage)
					.. ":" .. tostring(def.best) .. ":" .. tostring(def.netBest)
					.. ":" .. tostring(def.name) .. ":" .. tostring(def.speed)
					.. ":" .. tostring(def.skill) .. ":" .. tostring(def.stamina)
					.. ":" .. tostring(def.stars) .. ":" .. tostring(def.earn)
			end
		else
			parts[#parts + 1] = "nodefs"
		end
		parts[#parts + 1] = tostring(state.xpNext) -- UI10: career match/bar
		if type(state.contract) == "table" then
			parts[#parts + 1] = "c:" .. tostring(state.contract.done)
				.. ":" .. tostring(state.contract.text)
				.. ":" .. tostring(state.contract.reward)
		end
		if type(state.weekly) == "table" then
			parts[#parts + 1] = "w:" .. tostring(state.weekly.prog)
				.. ":" .. tostring(state.weekly.done)
				.. ":" .. tostring(state.weekly.text)
				.. ":" .. tostring(state.weekly.goal)
				.. ":" .. tostring(state.weekly.reward)
		end
		return table.concat(parts, "|")
	end
	local function makeSlot(i)
		local r = chunky(list, UDim2.new(1, -14, 0, 86), UDim2.fromOffset(0, 0), WHITE,
			Color3.fromRGB(255, 250, 238), 16, 62)
		r.LayoutOrder = i
		local slot = { frame = r, row = nil }
		slot.portrait = portrait(r, UDim2.fromOffset(10, 10), 66, i, 63)
		slot.name = txt(r, "", UDim2.new(1, -300, 0, 28), UDim2.fromOffset(88, 8), 18, INK, Enum.TextXAlignment.Left, 64)
		slot.sub = txt(r, "", UDim2.new(1, -300, 0, 24), UDim2.fromOffset(88, 36), 13,
			Color3.fromRGB(100, 95, 130), Enum.TextXAlignment.Left, 64)
		slot.stars = stars(r, UDim2.fromOffset(88, 58), 3, 15, 64)
		slot.mini = txt(r, "", UDim2.fromOffset(172, 22), UDim2.fromOffset(208, 58), 13, ACCENT, Enum.TextXAlignment.Left, 64) -- CREW-B: 240 wide ran under HIRE
		local hit = mk("TextButton", { Text = "", Size = UDim2.new(1, -250, 1, 0), Position = UDim2.fromOffset(0, 0),
			BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 65 }, r)
		hit.MouseButton1Click:Connect(function() if slot.row then openCard(slot.row) end end)
		slot.act = btn(r, "", UDim2.fromOffset(104, 52), UDim2.new(1, -226, 0, 17), GREEN,
			Color3.fromRGB(120, 255, 170), 16, 66, "ACT")
		slot.act.MouseButton1Click:Connect(function()
			if slot.row then doAction(slot.row); rebuildList() end
		end)
		slot.act2 = btn(r, "ASSIGN", UDim2.fromOffset(104, 52), UDim2.new(1, -114, 0, 17),
			Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255), 16, 66)
		slot.act2.MouseButton1Click:Connect(function()
			if slot.row then doAction(slot.row, "assign"); rebuildList() end
		end)
		rowPool[i] = slot
		return slot
	end
	rebuildList = function()
		lastPanelSig = panelSig()
		local q = string.lower(search.Text or "")
		local rows = rowsFor(curTab)
		local shown = {}
		for _, row in ipairs(rows) do
			if q == "" or string.find(string.lower(row.name .. " " .. row.sub), q, 1, true) then
				shown[#shown + 1] = row
			end
		end
		local madeSlot = false
		for i = 1, math.max(#shown, #rowPool) do
			if not rowPool[i] then madeSlot = true end
			local slot = rowPool[i] or makeSlot(i)
			local row = shown[i]
			slot.row = row
			slot.frame.Visible = row ~= nil
			if row then
				slot.portrait:Destroy()
				slot.portrait = portrait(slot.frame, UDim2.fromOffset(10, 10), 66, row.seed, 63)
				slot.name.Text = row.name
				slot.sub.Text = row.sub
				local st = ""
				for k = 1, 5 do st ..= (k <= row.stars and "★" or "☆") end
				slot.stars.Text = st
				slot.mini.Text = row.mini or (row.role or "")
				slot.act.Text = fireArmedFor(row) and "SURE?" -- UI13
					or (row.actionLabel or row.action)
				slot.act.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92)
					or (row.worker and not row.hired and row.afford == false
						and Color3.fromRGB(200, 130, 60) or GREEN)
				slot.act2.BackgroundColor3 = (row.worker and not row.hired)
					and Color3.fromRGB(120, 125, 145) or Color3.fromRGB(139, 92, 246)
				slot.act.Size = UDim2.fromOffset(row.action2 and 104 or 158, 52)
				slot.act.Position = UDim2.new(1, row.action2 and -226 or -172, 0, 17)
				slot.act2.Visible = row.action2 ~= nil
			end
		end
		if #shown == 0 then
			if not emptyRow then
				emptyRow = chunky(list, UDim2.new(1, -14, 0, 64), UDim2.fromOffset(0, 0), WHITE, nil, 16, 62)
				emptyRow.LayoutOrder = 1
				emptyLabel = txt(emptyRow, "", UDim2.new(1, -32, 0, 64), UDim2.fromOffset(16, 0), 16, INK, Enum.TextXAlignment.Center, 64)
			end
			emptyRow.Visible = true
			-- CREW-B: distinguish "defs not landed yet" from a
			-- genuinely empty roster / a search with no hits.
			emptyLabel.Text = #rows > 0 and "No matches — clear the search."
				or (curTab == CFG.tab1 and type(state.workerDefs) == "table"
					and "No crew for hire yet — check back after your first jobs."
					or "Waiting for server…")
		elseif emptyRow then
			emptyRow.Visible = false
		end
		for t, b in pairs(tabBtns) do
			-- UI16 active tab saturated own colour, inactive muted own colour
			b.BackgroundColor3 = t == CFG.tab1
				and ((t == curTab) and Color3.fromRGB(139, 92, 246) or Color3.fromRGB(170, 150, 205))
				or ((t == curTab) and Color3.fromRGB(20, 150, 110) or Color3.fromRGB(130, 185, 165))
		end
		-- UI14: a slot created after the text-scale change sat at
		-- 100% beside scaled neighbours until the next broadcast.
		if madeSlot and settings.textScale ~= 1 and settings.R8 then
			settings.R8.applyA11y()
		end
	end
	state._weRebuild = rebuildList -- UI13: FIRE arm expiry refresh
	local function openPanel(tab)
		curTab = tab or curTab
		rebuildList()
		showOnly("panel")
	end
	for t, b in pairs(tabBtns) do
		b.MouseButton1Click:Connect(function() curTab = t; rebuildList() end)
	end
	local okSig, sig = pcall(function() return search:GetPropertyChangedSignal("Text") end)
	if okSig and sig then sig:Connect(rebuildList) end
	searchClear.MouseButton1Click:Connect(function() search.Text = ""; rebuildList() end)
	panelClose.MouseButton1Click:Connect(function() showOnly(nil) end)
	backdrop.MouseButton1Click:Connect(function() showOnly(nil) end)
	-- CREW-PW-CLIENT: HIRE/FIRE used to close the card instantly,
	-- so you never saw the hired state (or the refusal) and ASSIGN
	-- was unreachable without reopening. Worker actions keep the
	-- card up and re-read the row once StateUpdate lands; only
	-- TRACK (career) closes, as before.
	local function refreshCardSoon()
		local id = curRow and curRow.workerId
		if not id then return end
		task.delay(0.7, function()
			if not card.Visible then return end -- player left; don't reopen
			for _, row in ipairs(rowsFor(curTab)) do
				if row.workerId == id then openCard(row) return end
			end
		end)
	end
	offerBtn.MouseButton1Click:Connect(function()
		local wasWorker = curRow and curRow.worker
		doAction(curRow)
		if wasWorker then refreshCardSoon() else showOnly(nil) end
	end)
	assignBtn.MouseButton1Click:Connect(function()
		cardRefreshHoldUntil = os.clock() + 2 -- optimistic role; let server land
		doAction(curRow, "assign")
		if curRow then cardRole.Text = curRow.role end
		refreshCardSoon()
	end)
	leaveBtn.MouseButton1Click:Connect(function() showOnly(nil) end)
	objHit.MouseButton1Click:Connect(function() openPanel(CFG.tab2) end) -- objective -> CAREER
	railBtns[CFG.tab1].MouseButton1Click:Connect(function() openPanel(CFG.tab1) end) -- WORKERS
	railBtns[CFG.tab2].MouseButton1Click:Connect(function() openPanel(CFG.tab2) end) -- CAREER
	railBtns["MAP"].MouseButton1Click:Connect(function()
		if state._mainPanelOpen then return end -- UI11: toggled unseen behind SHOP/JOBS
		mapUserOn = not mapUserOn -- UI15: tick owns Visible (tutorial cover)
		showToast(mapUserOn and "Minimap ON (left rail)." or "Minimap OFF -- tap MAP to show it again.", true)
		mapCard.Visible = mapUserOn -- UI16
		railBtns["MAP"].BackgroundColor3 = mapUserOn
			and Color3.fromRGB(64, 196, 255) or Color3.fromRGB(92, 140, 190) -- CREW3 off = muted blue, still readable
	end)
	railBtns["TRAIL"].MouseButton1Click:Connect(function()
		if state._mainPanelOpen then return end -- UI11: same unseen-toggle trap
		trailOn = not trailOn
		if settings.TRAIL then settings.TRAIL.enabled = trailOn end
		showToast(trailOn and "Trail arrows ON -- they point to the nearest dirt on a job site (to the truck when your tank is empty)."
			or "Trail arrows OFF -- tap TRAIL to bring them back.", true)
		railBtns["TRAIL"].BackgroundColor3 = trailOn and Color3.fromRGB(255, 176, 0) or Color3.fromRGB(168, 148, 110)
	end)

	-- dialogue typewriter
	local dlgIdx, dlgShown, dlgFull = 1, 0, ""
	local function dlgLine(i)
		dlgIdx = i
		dlgFull = CFG.lines[clamp(i, 1, #CFG.lines)]
		-- CREW-PW-CLIENT: Wanda's first line follows the canonical
		-- first step (post-buy she says STEP 2, veterans get neither)
		if i == 1 and state and state._firstStep then
			local fsD = state._firstStep()
			if fsD and fsD.phase == "job"
					and (tonumber(state.tiers and state.tiers.hose) or 0) >= 1 then
				dlgFull = "Well hey! Wanda here.\n" .. fsD.line
					.. "\nHose reach is " .. tostring(state.hoseRange or 38)
					.. " studs now."
			elseif fsD then
				-- UI11: buy phase used the hard-coded CFG line (250),
				-- so a price change made Wanda contradict every other
				-- surface. All phases speak the canonical line; only
				-- the post-buy branch above adds reach detail.
				dlgFull = "Well hey! Wanda here.\n" .. fsD.line
					.. (fsD.phase == "buy" and "\nIt buys right where you stand." or "")
			elseif not fsD and (tonumber(state.jobsDone) or 0) > 0 then
				dlgFull = "Well hey! Wanda here. TAKE A JOB (top right) for work, SHOP for gear -- your NEXT goal is in the objective card up top."
			end
		end
		-- UI15: typewriter ignored reduced-motion; show it whole.
		dlgShown = settings.reducedMotion and #dlgFull or 0
		dlgText.Text = settings.reducedMotion and dlgFull or ""
		nextBtn.Text = (i >= #CFG.lines) and "DONE ✓" or "NEXT ▸"
		for di, dot in ipairs(dlgDots) do
			dot.BackgroundTransparency = di == i and 0 or 0.75
			dot.BackgroundColor3 = di < i and GREEN or ACCENT
		end
	end
	local function openDlg()
		-- UI16 dialogue only beside Wanda (hold-E chip / TALK / T
		-- all route here), never stacked over the spawn objective.
		if not nearNpc then
			showToast("Walk up to Wanda at the shop to talk.")
			return
		end
		showOnly("dlg")
		dlgLine(1)
	end
	local function dlgAdvance()
		if dlgShown < #dlgFull then
			dlgShown = #dlgFull
			dlgText.Text = dlgFull
		elseif dlgIdx >= #CFG.lines then
			showOnly(nil)
		else
			dlgLine(dlgIdx + 1)
		end
	end
	nextBtn.MouseButton1Click:Connect(dlgAdvance)
	dlgHit.MouseButton1Click:Connect(dlgAdvance)
	skipBtn.MouseButton1Click:Connect(function() showOnly(nil) end)
	railBtns["TALK"].MouseButton1Click:Connect(openDlg)
	task.spawn(function()
		while true do
			task.wait(0.03)
			if dlg.Visible and dlgShown < #dlgFull then
				dlgShown = settings.reducedMotion and #dlgFull
					or math.min(#dlgFull, dlgShown + 2)
				-- utf8-safe cut: extend past continuation bytes, never split a char
				local cut = dlgShown
				while cut < #dlgFull do local b = string.byte(dlgFull, cut + 1)
					if b >= 128 and b < 192 then cut += 1 else break end end
				dlgText.Text = string.sub(dlgFull, 1, cut)
			end
		end
	end)

	-- ===== world targets: landmarks, trail arrows, objective =====
	local landmarks, lmAt = {}, 0
	local function partPos(inst)
		if not inst then return nil end
		if inst:IsA("BasePart") then return inst.Position end
		local ok, piv = pcall(function() return inst:GetPivot() end)
		if ok and piv then return piv.Position end
		local bp = inst:FindFirstChildWhichIsA("BasePart", true)
		return bp and bp.Position or nil
	end
	local function scanLandmarks()
		-- CREW-B: landmarks are static hub parts, but this rescanned
		-- every workspace descendant (~47k) every 3s forever -- the
		-- old break needed 8 hits, only 3 keys exist. Once all are
		-- found, rescan rarely (streaming/rebuild safety only).
		local interval = (#landmarks >= #CFG.landmarks) and 30 or 3
		if os.clock() - lmAt < interval then return end
		lmAt = os.clock()
		landmarks = {}
		local seen = {}
		for _, d in ipairs(workspace:GetDescendants()) do
			for _, key in ipairs(CFG.landmarks) do
				if d.Name == key and not seen[key] then
					local p = partPos(d)
					if p then
						seen[key] = true
						landmarks[#landmarks + 1] = { name = key, pos = p }
					end
				end
			end
			if #landmarks >= #CFG.landmarks then break end
		end
	end
	local function targetPos()
		if CFG.kind == "soap" then
			if not state then return nil end
			local ox = state.plotX or 0
			if state.stage == "carry" then return Vector3.new(ox, 4, 30) end
			return Vector3.new(ox - 6, 5, -2)
		end
		if atSite() then
			-- On site the objective (distance + minimap dot) aims
			-- at the nearest unfinished wash surface/zone, same
			-- as the chevron trail -- never state.job.pos (entry
			-- sign). Nil when the
			-- checklist is done: no distance readout, no dot.
			local t = settings._nearestWashTarget
				and settings._nearestWashTarget() or nil
			if t then return Vector3.new(t.x, t.y or 4, t.z) end -- UI13: real height
			return nil
		end
		-- Hub: no objective target -- jobs are picked in the
		-- TAKE A JOB tab, nothing physical to point at.
		return nil
	end
	local function objective()
		if CFG.kind == "soap" then
			if not state then return 1, 4, CFG.objStart, "Waiting for your plot…", 0.05 end
			local stageStep = { mix = 1, pour = 2, cut = 3, carry = 4 }
			local step = stageStep[state.stage] or 4
			local titles = { "MIX the bowl", "POUR into the mold", "CUT the bars", "SELL your soap" }
			if state.owned and state.owned.press and state.stage == "carry" then
				return 4, 4, "SELL or click the PRESS", "Grow: buy the next station in SHOP", 1
			end
			return step, 4, titles[step], trackedName and ("Tracking: " .. trackedName) or CFG.objSub,
				clamp(step / 4, 0.05, 1)
		end
		if not state or not gotFirstState then
			-- UI11: same STEP 1 connecting words as pill/NEXT/tutorial
			local fsC = state and state._firstStep and state._firstStep() or nil
			if fsC then
				local tC, sC = string.match(fsC.line, "^([^\n]+)\n(.+)$")
				return 1, 3, tC or fsC.line, sC or "", 0.05
			end
			return 1, 3, "Connecting…", "Waiting for server…", 0.05
		end
		if state.job then
			local pct = tonumber(state.job.pct) or 0
			if atHub() then
				return 2, 3, "Return to " .. tostring(state.job.name or "your site"),
					string.format("%.1f%% saved — TAKE A JOB, then RETURN TO SITE", pct),
					clamp(pct / 100, 0.03, 1)
			end
			if (tonumber(state.tank) or 0) <= 0 and (tonumber(state.tankMax) or 0) > 0
				and pct < finishPctOf(state.job) then
				return 2, 3, "Tank empty — refill!",
					"Stand by a hydrant, parked truck, or wall spigot - refill is automatic",
					clamp(pct / 100, 0.03, 1)
			end
			-- same fallback as the FINISH button (was 90 here, so the
			-- card could say "finish at 90%" after FINISH unlocked)
			local finish = finishPctOf(state.job)
			if pct >= finish then
				return 3, 3, "FINISH the job!",
					string.format("%.1f%% clean — %s, 100%% = full pay", pct, state._finishLine(state.job)), 1
			end
			return 2, 3, CFG.objWork .. " " .. tostring(state.job.name or "the job"),
				string.format("%.1f%% done — %s", pct, state._finishLine(state.job)), clamp(pct / 100, 0.03, 1)
		end
		if atSite() then
			-- CREW2: job cleared while still on site read as
			-- "Tap TAKE A JOB" -- the way home is the next step.
			return 3, 3, "Job done — return to hub",
				"Return to hub button (right), then TAKE A JOB again", 1
		end
		-- CREW-PW-CLIENT: canonical first step, title/sub are its
		-- two lines verbatim; advances buy -> TAKE A JOB on purchase
		-- (before, post-buy fell back to generic objStart and the
		-- card disagreed with the pill). Tracking never hides it.
		local fsW = state._firstStep and state._firstStep() or nil
		if fsW then
			trackedName = nil
			local title, sub = string.match(fsW.line, "^([^\n]+)\n(.+)$")
			return fsW.phase == "job" and 2 or 1, 3, title or fsW.line,
				sub or "", fsW.phase == "job" and 0.3 or 0.08
		end
		return 1, 3, CFG.objStart,
			trackedName and ("Tracking: " .. trackedName) or CFG.objSub, 0.08
	end

	-- Trail: ONE animated chevron system (settings.TRAIL, gold Neon
	-- chevrons flowing to the target). The old green wedge arrows here
	-- duplicated it -- removed; the rail TRAIL button toggles it.
	local eHeldAt = nil -- nearNpc declared above (UI16)
	if UIS.InputBegan then UIS.InputBegan:Connect(function(input, processed)
		if processed then return end
		-- UI13: typing in crew search must not toggle M/T panels
		-- (processed flag alone is not guaranteed for TextBoxes)
		local okFocus, focused = pcall(function() return search:IsFocused() end)
		if okFocus and focused then return end
		if input.KeyCode == (Enum.KeyCode[settings.promptKey or "E"] or Enum.KeyCode.E) then eHeldAt = os.clock() end
		if state.truck and state.truck.driving then return end
		if input.KeyCode == Enum.KeyCode.M then
			if panel.Visible then showOnly(nil) else openPanel(curTab) end
		end
		if input.KeyCode == Enum.KeyCode.T then
			if dlg.Visible then showOnly(nil) else openDlg() end
		end
	end) end
	if UIS.InputEnded then UIS.InputEnded:Connect(function(input)
		if input.KeyCode == (Enum.KeyCode[settings.promptKey or "E"] or Enum.KeyCode.E) then eHeldAt = nil end
	end) end

	local tickN = 0
	local function onTick()
		tickN += 1
		if tickN % 6 ~= 0 then return end -- ~10 Hz UI refresh
		fitScale()
		-- CREW-B geometry (audited 3440x1440/1280x720/844x390/
		-- 390x844): rail+minimap were pinned at y=196 and the
		-- objective card at y=140/276, but the main HUD top row
		-- rides topY=max(64,62/scale) -- on phones topY~111-119,
		-- so the coins panel (134 tall) covered the rail/minimap
		-- top by ~50 design units and TAKE A JOB covered the
		-- objective card top. Everything now derives from topY:
		-- rail/minimap below coins (topY+140), objective card
		-- below the button row landscape (topY+76; desktop 140,
		-- unchanged) and below the portrait objective pill
		-- (topY+218). Portrait minimap drops below the pill too.
		do
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize
			local portrait = vp and vp.X < 760 and vp.Y > vp.X
			local ty = state._topY or 64
			objCard.Visible = false -- UI16 merged into objective pill
			rail.Position = UDim2.fromOffset(10, ty + (portrait and 140 or 96)) -- UI16 below compact coins
			mapCard.Position = UDim2.fromOffset(74,
				portrait and (ty + 218) or (ty + 96)) -- UI16
		end
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if state and state.job then trackedName = nil end -- CREW-B: stale tracking sub after finish
		local step, total, title, sub, frac = objective()
		objStep.Text = "STEP " .. step .. "/" .. total
		objTitle.Text = title
		if not trackedName or (state and state.job) then objSub.Text = sub end
		objBar.Size = UDim2.new(clamp(frac, 0.03, 1), 0, 1, 0)
		-- compact objective while a job card is already on screen
		local compact = CFG.kind == "jobs" and state and state.job ~= nil
		objCard.Size = UDim2.fromOffset(308, compact and 76 or 128)
		objSub.Visible = not compact
		objBarBack.Visible = not compact
		mapCard.Visible = mapUserOn -- UI16 toggle only (tutorial card gone)
		local tgt = targetPos()
		scanLandmarks()
		-- distance readout (chevron trail itself is settings.TRAIL);
		-- on site "HERE" only within 4 studs of remaining dirt,
		-- hub keeps the old 14-stud arrival radius
		if hrp and tgt then
			-- XZ distance like the trail/minimap, but UI13: tgt.Y is
			-- the dirt's real height now, so standing UNDER roof
			-- dirt no longer reads HERE -- it names the climb.
			local dist = math.sqrt((tgt.X - hrp.Position.X) ^ 2
				+ (tgt.Z - hrp.Position.Z) ^ 2)
			local dy = tgt.Y - hrp.Position.Y
			if dist <= (atSite() and 4 or 14) and math.abs(dy) > 8 then
				objDist.Text = (dy > 0 and "▲ " or "▼ ")
					.. math.ceil(math.abs(dy)) .. "m "
					.. (dy > 0 and "up" or "down")
			elseif dist > (atSite() and 4 or 14) then
				objDist.Text = math.floor(dist) .. "m ▸"
					.. (dy > 8 and " ▲" or (dy < -8 and " ▼" or ""))
			else
				objDist.Text = "HERE ✓"
			end
		else
			objDist.Text = ""
		end
		-- UI16 distance lives in the one objective card subline
		if state._objDistText ~= objDist.Text then
			state._objDistText = objDist.Text
			if state._syncObjectiveSub then state._syncObjectiveSub() end
		end
		-- minimap (player-centred, north-up, 220 stud range)
		if hrp and mapCard.Visible then
			local range = 220
			local function plot(pos)
				local rawX = (pos.X - hrp.Position.X) / range
				local rawZ = (pos.Z - hrp.Position.Z) / range
				local dx = clamp(rawX, -0.5, 0.5)
				local dz = clamp(rawZ, -0.5, 0.5)
				-- CREW2: second return = pinned to the map edge
				-- (farther than the ±110-stud plot). Edge dots shrink
				-- so a clamped landmark/dirt target doesn't read as
				-- "right here at the fence".
				return UDim2.fromOffset(54 + dx * 104, 52 + dz * 100), -- UI16 plot
					math.abs(rawX) > 0.5 or math.abs(rawZ) > 0.5
			end
			mapPlayer.Position = UDim2.fromOffset(54, 52) -- UI16
			local cam = workspace.CurrentCamera
			if cam then
				local lv = cam.CFrame.LookVector
				mapPlayer.Rotation = math.deg(math.atan(lv.X, -lv.Z))
			end
			if tgt then
				mapTarget.Visible = true
				local pos, pinned = plot(tgt)
				-- UI15: colourblind toggle did nothing at all. It now
				-- names the pinned-star state in words here and turns
				-- the chevron trail cyan (gold/green reads alike).
				local rangeText = (pinned and settings.colorblind)
					and "★ FAR" or "±110m"
				if mapRange.Text ~= rangeText then mapRange.Text = rangeText end
				mapTarget.Position = pos
				local sz = pinned and 10 or 16
				mapTarget.Size = UDim2.fromOffset(sz, sz)
				-- UI11 ripple: phase from the tick clock (onTick ~10Hz)
				local phase = settings.reducedMotion and 0.45
					or ((os.clock() * (pinned and 0.7 or 1.4)) % 1)
				local ringScale = 1.25 + phase * 1.15
				mapRipple.Size = UDim2.fromScale(ringScale, ringScale)
				mapRippleStroke.Color = pinned and GOLD or GREEN
				mapRippleStroke.Transparency = 0.25 + phase * 0.65
				local mDy = tgt.Y - hrp.Position.Y
				mapHeight.Text = mDy > 8 and "▲" or (mDy < -8 and "▼" or "")
			else
				mapTarget.Visible = false
				mapHeight.Text = ""
				if mapRange.Text ~= "±110m" then mapRange.Text = "±110m" end
			end
			for i, d in ipairs(mapMarks) do
				local lm = landmarks[i]
				if lm then
					d.Visible = true
					mapMarkLabels[i].Text = lm.name == "Shopkeeper" and "W"
						or lm.name == "Homeowner" and "H" or "$" -- UI15
					local pos, pinned = plot(lm.pos)
					d.Position = pos
					local sz = pinned and 7 or 11
					d.Size = UDim2.fromOffset(sz, sz)
				else
					d.Visible = false
				end
			end
		end
		-- proximity talk (hold E)
		nearNpc = nil
		if hrp then
			for _, lm in ipairs(landmarks) do
				-- SWEEP-B: Homeowner counted as "near Wanda": on a job
			-- site the chip said Talk to Wanda and hold-E opened her
			-- dialogue over the homeowner prompt. Wanda is hub-only;
			-- the homeowner keeps their own server Talk prompt.
			if lm.name == "Shopkeeper" and not atSite()
				and (lm.pos - hrp.Position).Magnitude < 16 then
					nearNpc = lm.name
					break
				end
			end
		end
		-- CREW-PW-CLIENT: `openPanel == nil` here read the WorkerE
		-- openPanel() FUNCTION (never nil), so the talk chip floated
		-- over SHOP/TAKE A JOB and hold-E opened dialogue under them
		-- CREW-PW-UI9: chip rides the centre-bottom stack (above
		-- the live toast/tutorial), never under the co-op invite
		-- UI15: tall-toast landscape chip rides the left column
		-- (stackLayout sets _chipLeft); x from the live design width.
		local camNow = workspace.CurrentCamera
		local dwNow = camNow and camNow.ViewportSize.X / uiScale.Scale or 1280
		local chipX = state._portrait and -272
			or (state._chipLeft and (84 - dwNow / 2) or -150)
		chip.Position = UDim2.new(0.5, chipX, -- UI10: -266 kissed the job card by 4
			1, state._chipTopOffset or -238)
		chip.Visible = nearNpc ~= nil and not hidden.Visible
			and not state._mainPanelOpen
			and not (state._coopUI and state._coopUI.open)
			and not (state._coopUI and state._coopUI.popup
				and state._coopUI.popup.Visible)
			and not (state.truck and state.truck.driving)
		if chip.Visible ~= state._chipVisible then
			state._chipVisible = chip.Visible
			if state._stackLayout then state._stackLayout() end
		end
		if nearNpc then
			chipText.Text = "Hold " .. (settings.promptKey or "E") .. " — Talk to " .. CFG.npcShort
			if eHeldAt and os.clock() - eHeldAt > 0.4
				and not state._mainPanelOpen and not hidden.Visible
				and not (state._coopUI and state._coopUI.open) then
				eHeldAt = nil
				openDlg()
			end
		end
		if tickN % 60 == 0 then syncHelpers() end
		if panel.Visible and panelSig() ~= lastPanelSig then rebuildList() end
		-- CREW-PW-UI9: worker card live refresh. It only re-read
		-- once 0.7s after HIRE/FIRE (refreshCardSoon); a slower
		-- StateUpdate left HIRE $ on a hired worker (re-click
		-- re-fired hire) and stale need-$ notes. Re-read the row
		-- whenever hired/role/afford/coins actually changed.
		if card.Visible and curRow and curRow.worker
			and os.clock() > cardRefreshHoldUntil then
			for _, row in ipairs(rowsFor(curTab)) do
				if row.workerId == curRow.workerId then
					if row.hired ~= curRow.hired or row.role ~= curRow.role
						or row.afford ~= curRow.afford
						or (state and tonumber(state.coins) or 0) ~= curRow._coinsAtOpen then
						openCard(row)
					end
					break
				end
			end
		end
	end
	if RunService.Heartbeat then
		RunService.Heartbeat:Connect(onTick)
	else
		task.spawn(function() while true do task.wait(0.1); onTick() end end)
	end
	if settings.R8 and settings.R8.applyA11y then settings.R8.applyA11y() end -- UI12
	print("[WorkerE] UI overlay ready: objective/dialogue/card/panel/rail/trail/minimap")
end)()


-- DIALOGUE-OVERLAP GUARD ui19 (Bobby screenshot + v0540 QC: dialogue
-- centre clutter over objective/NPCs). One floating label at a time,
-- everywhere: while dialogue is open it IS the label (every nearby
-- nameplate/bubble hides, objective card hides, dialogue sits
-- bottom-anchored ABOVE the hotbar -- the old guard shoved it to
-- DH-18, covering the hotbar, while ui_audit modelled DH-294 and
-- passed). Outside dialogue, the nearest speech bubble with text
-- wins its cluster; clustered plates keep only the nearest, so
-- NPCs never stack plates (spread-out crew tags still read). Client-local only; restores
-- respect server state (a plate whose sibling bubble is speaking
-- stays hidden). Billboard list is cached (workspace scan ~2s, not
-- every 0.15s tick over ~47k descendants).
;(function() -- function scope: several clients sit at the 200-local chunk cap
	local player = game:GetService("Players").LocalPlayer
	local DLG = { WorkerE_Dialogue = true, DialogueCard = true, WorkBDialogue = true }
	local HUD = { WorkerE_Objective = true, ObjectiveCard = true, ObjectivePanel = true,
		RefBarTutorialCard = true, ObjectivePill = true }
	local PLATE = { Nameplate = true, CrewTag = true, SpeechBubble = true, NpcBubble = true }
	local BUBBLE = { SpeechBubble = true, NpcBubble = true }
	local ourHidden, hiddenHud, plates, tick = {}, {}, {}, 0
	local function bbText(bb)
		for _, d in ipairs(bb:GetDescendants()) do
			if d:IsA("TextLabel") and d.Text ~= "" then return true end
		end
		return false
	end
	local function siblingSpeaking(bb) -- plate beside a live bubble stays off
		local parent = bb.Parent
		if not parent then return false end
		for _, sib in ipairs(parent:GetChildren()) do
			if sib ~= bb and BUBBLE[sib.Name] and sib:IsA("BillboardGui")
				and sib.Enabled and bbText(sib) then return true end
		end
		return false
	end
	local function setBB(bb, on)
		if on then
			if ourHidden[bb] then
				ourHidden[bb] = nil
				if bb.Parent and (not BUBBLE[bb.Name] or bbText(bb))
					and not siblingSpeaking(bb) then bb.Enabled = true end
			end
		elseif bb.Enabled then
			ourHidden[bb] = true
			bb.Enabled = false
		end
	end
	local function shown(o)
		while o and not o:IsA("ScreenGui") do
			if o:IsA("GuiObject") and not o.Visible then return false end
			o = o.Parent
		end
		return o ~= nil and o.Enabled
	end
	local function step()
		local pg = player and player:FindFirstChildOfClass("PlayerGui")
		if not pg then return end
		tick += 1
		local dlgOpen = false
		for _, d in ipairs(pg:GetDescendants()) do
			if DLG[d.Name] and d:IsA("GuiObject") and shown(d) then
				dlgOpen = true
				-- bottom edge above the hotbar (DH-108), never over it
				if d.AnchorPoint ~= Vector2.new(0.5, 1) then d.AnchorPoint = Vector2.new(0.5, 1) end
				local want = UDim2.new(0.5, 0, 1, -108)
				if d.Position ~= want then d.Position = want end
			elseif HUD[d.Name] and d:IsA("GuiObject") then
				if dlgOpen or shown(d) then hiddenHud[d] = hiddenHud[d] or d.Visible end
			end
		end
		for o, was in pairs(hiddenHud) do
			if not o.Parent then hiddenHud[o] = nil
			elseif dlgOpen then o.Visible = false
			else o.Visible = was; hiddenHud[o] = nil end
		end
		-- refresh cached plate list ~2s (new NPCs/crew appear)
		if tick % 13 == 1 or #plates == 0 then
			plates = {}
			for _, bb in ipairs(workspace:GetDescendants()) do
				if bb:IsA("BillboardGui") then
					local parent = bb.Parent
					local headPlate = parent and parent:IsA("BasePart")
						and string.lower(parent.Name) == "head"
					if PLATE[bb.Name] or headPlate then
						if bb.MaxDistance == 0 or bb.MaxDistance > 30 then bb.MaxDistance = 30 end
						if not BUBBLE[bb.Name] then
							for _, d in ipairs(bb:GetDescendants()) do
								if d:IsA("TextLabel") and d.TextWrapped then
									d.TextWrapped = false
									d.TextTruncate = Enum.TextTruncate.AtEnd
								end
							end
						end
						plates[#plates + 1] = bb
					end
				end
			end
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local cam = workspace.CurrentCamera
		local origin = (root and root.Position) or (cam and cam.CFrame.Position)
		if not origin then return end
		-- one label per cluster: a speaking bubble suppresses plates
		-- near it; clustered plates keep only the nearest (spread-out
		-- crew tags still read). Dialogue open suppresses everything.
		local cands = {}
		if not dlgOpen then
			for _, bb in ipairs(plates) do
				if bb.Parent and (bb.Enabled or ourHidden[bb]) then
					local adornee = bb.Adornee or bb.Parent
					if adornee and adornee:IsA("BasePart") then
						local dist = (adornee.Position - origin).Magnitude
						local speaking = BUBBLE[bb.Name] and bbText(bb)
						if speaking or dist <= 26 then
							cands[#cands + 1] = { bb = bb, pos = adornee.Position,
								dist = dist, speaking = speaking }
						end
					end
				end
			end
			table.sort(cands, function(a, b)
				if a.speaking ~= b.speaking then return a.speaking end
				return a.dist < b.dist
			end)
		end
		local kept = {}
		for _, c in ipairs(cands) do
			local clash = false
			for _, k in ipairs(kept) do
				if (c.pos - k.pos).Magnitude < (k.speaking and 11 or 7) then
					clash = true; break
				end
			end
			if not clash then kept[#kept + 1] = c end
			setBB(c.bb, not clash)
		end
		-- anything not a candidate (far plate, empty bubble, dialogue
		-- open) that WE hid stays hid until it qualifies again; server
		-- state for the rest is untouched
		if dlgOpen then
			for _, bb in ipairs(plates) do if bb.Parent then setBB(bb, false) end end
		end
		for bb in pairs(ourHidden) do if not bb.Parent then ourHidden[bb] = nil end end
	end
	task.spawn(function()
		while true do
			task.wait(0.15)
			pcall(step)
		end
	end)
end)()
