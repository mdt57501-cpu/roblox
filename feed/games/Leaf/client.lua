--[[
	Leaf Blower Simulator -- CLIENT (LocalScript, StarterPlayerScripts)

	Core verb: HOLD + AIM. Hold LEFT MOUSE (PC) or the BLOW button
	(touch), aim the crosshair at leaves, the wind cone herds them
	toward a tarp. No walk-over tiles. Controls standard: core verb =
	left mouse, hold-to-teleport prompts = hold E, no core F/Q.

	v7: HUB + PRIVATE JOB SITES (Bobby: "it doesnt need to be a town.
	i think it might be better to just send people to their own job
	sites"). No town, no minimap, no teleport stops, no driving --
	the truck is parked at the hub as dressing. You spawn at the hub
	(shop), pick a QUICK JOB (~5 min) or BIG PROJECT
	(~35 min) in TAKE A JOB, and taking it travels you to your own
	private site. "Return to hub (progress saved)" brings you back
	any time; TAKE A JOB shows your saved % so you can resume. The
	shop only works at the hub. Screen-edge markers point at the
	shop at the hub and at the job sign on site. Shift sprints.

	Remote contract (ReplicatedStorage/Remotes, RemoteEvents):
	  Client -> Server : BlowAim(hitPos: Vector3, blowing: boolean) ~10/sec
	                     BuyUpgrade(id)  ids: nozzle_jet, nozzle_turbo,
	                       nozzle_surface, pressure, tank, hose, rake
	                     TakeJob(jobId)  -- also travels you to the site
	                     FinishJob() / LeaveJob()  -- LeaveJob returns
	                       to the hub with progress saved
	                     SetNozzle("fan"|"jet"|"turbo"|"surface") / ToggleRake()
	                     (DriveInput is unused in v7 -- truck parked)
	  Server -> Client : StateUpdate(stateTable)  -- see defaultState below
	                     Toast(message: string)
	                     BlowFX(player, hitPos, nozzleId) -- other players
	                     StateUpdate also carries location="hub"|"site",
	                       site={slot,jobId}|nil, hubPos={x,z},
	                       shopPos={x,z}, truck={x,z,driving=false},
	                       job.pos (site sign on site),
	                       -- every one of these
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

local MAX_RANGE = 40          -- studs; aim point is clamped to this

local NOZZLES = {
	{ id = "fan",     name = "Cone",    key = "1", ownedKey = nil,       rate = 150, spread = 16, thickness = 0.7, blurb = "Standard cone" },
	{ id = "jet",     name = "Jet",     key = "2", ownedKey = "jet",     rate = 110, spread = 4,  thickness = 0.34, blurb = "Wet clumps" },
	{ id = "turbo",   name = "Turbo",   key = "3", ownedKey = "turbo",   rate = 230, spread = 9,  thickness = 0.55, blurb = "Backpack power" },
	{ id = "surface", name = "Wide",    key = "4", ownedKey = "surface", rate = 190, spread = 24, thickness = 1.0, blurb = "Huge flat cone" },
	{ id = "vacuum",  name = "Vac",     key = "5", ownedKey = "vacuum",  rate = 90,  spread = 10, thickness = 0.6, blurb = "Mulch + bag" },
}

local SHOP_ITEMS = {
	{ id = "nozzle_jet",     name = "Concentrator",       kind = "nozzle", ownedKey = "jet",     effect = "Unlocks nozzle 2: narrow jet for wet clumps and twigs, up close." },
	{ id = "nozzle_turbo",   name = "Backpack Turbo",     kind = "nozzle", ownedKey = "turbo",   effect = "Unlocks nozzle 3: big power, big cone - scatters piles if you stand too close." },
	{ id = "nozzle_surface", name = "Wide Sweep",  kind = "nozzle", ownedKey = "surface", effect = "Unlocks nozzle 4: huge flat cone for driveways, patios and open lawn." },
	{ id = "rake",           name = "Leaf Rake",      kind = "nozzle", ownedKey = "rake",    effect = "Toggle rake (6 / RAKE button): short precise pulls, no scatter, straight to the pile." },
	{ id = "pressure",       name = "Motor Power",    kind = "tier",   tierKey = "pressure", effect = "More airflow: every nozzle herds faster." },
	{ id = "tank",           name = "Bigger Fuel Tank", kind = "tier",   tierKey = "tank",     effect = "Blow longer between fuel-can refills." },
	{ id = "hose",           name = "Longer Tube",      kind = "tier",   tierKey = "hose",     effect = "Aim the cone farther before the wind gives out." },
	{ id = "nozzle_vacuum",  name = "Vacuum Mulcher",   kind = "nozzle", ownedKey = "vacuum",  effect = "Unlocks nozzle 5 (late game): sucks leaves up and bags them directly - no pile, no scatter." },
}

-- Palette: deep navy glass, water cyan, money green, warning amber/red.
local COL = {
	panel = Color3.fromRGB(38, 26, 18),
	panelLight = Color3.fromRGB(58, 40, 26),
	stroke = Color3.fromRGB(196, 116, 44),
	text = Color3.fromRGB(240, 248, 255),
	muted = Color3.fromRGB(214, 186, 158),
	cyan = Color3.fromRGB(240, 166, 64),
	teal = Color3.fromRGB(35, 215, 195),  -- quick-job accent
	water = Color3.fromRGB(238, 232, 220),
	rake = Color3.fromRGB(220, 140, 52),
	green = Color3.fromRGB(70, 220, 120),
	gold = Color3.fromRGB(255, 205, 70),
	amber = Color3.fromRGB(255, 170, 60),
	red = Color3.fromRGB(255, 80, 80),
	grey = Color3.fromRGB(90, 105, 120),
	dark = Color3.fromRGB(10, 18, 30),
}


----------------------------------------------------------------------
-- State (merged from StateUpdate; every field may be nil early)
----------------------------------------------------------------------

local state = {
	coins = 0, level = 1, xp = 0, xpNext = 100,
	settings = { particles = true, shake = true },
	tank = 0, tankMax = 100,
	nozzle = "fan", rakeOn = false,
	owned = { jet = false, turbo = false, surface = false, rake = false, vacuum = false },
	tiers = { pressure = 0, tank = 0, hose = 0 },
	job = nil,          -- {id,name,pct,pay,estPay,leafLeft,leafTotal,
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
	truck = nil,        -- {x,z,driving=false} parked at hub; unused by UI
	savedJob = nil,
	saved = nil,        -- alias holder, same shape as savedJob     -- {jobId, pct} if the server sends it (board
	                    -- saved-% badge; also read per-row, see below)
	prices = {},        -- {[buyId] = number | {price=, ...}}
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
	if not pct or pct <= 0 then return 70 end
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

-- Saved progress % for a TAKE A JOB row, if the server provides it.
-- Checked in order: per-row fields, a top-level savedJob/saved
-- table naming this job, and (job kept active while back at the
-- hub) the active job's own pct. Nil = show nothing, never guess.
local function savedPctOf(row)
	if type(row) ~= "table" then return nil end
	for _, k in ipairs({ "savedPct", "savedProgress", "progressPct", "resumePct" }) do
		local v = tonumber(row[k])
		if v then return clamp(math.floor(v + 0.5), 0, 100) end
	end
	if type(row.saved) == "number" then
		return clamp(math.floor(row.saved + 0.5), 0, 100)
	end
	if type(row.saved) == "table" then
		local v = tonumber(row.saved.pct or row.saved.progressPct)
		if v then return clamp(math.floor(v + 0.5), 0, 100) end
	end
	for _, holder in ipairs({ state.savedJob, state.saved }) do
		if type(holder) == "table" and holder.jobId ~= nil
			and tostring(holder.jobId) == tostring(row.id) then
			local v = tonumber(holder.pct or holder.savedPct or holder.progressPct)
			if v then return clamp(math.floor(v + 0.5), 0, 100) end
		end
	end
	if atHub() and state.job and tostring(state.job.id) == tostring(row.id) then
		local v = tonumber(state.job.pct)
		if v then return clamp(math.floor(v + 0.5), 0, 100) end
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
		Size = size,
		Position = pos or UDim2.fromOffset(0, 0),
		Font = Enum.Font.GothamBold,
		TextSize = fontSize or 16,
		TextColor3 = color or COL.text,
		Text = text or "",
		TextXAlignment = align or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = true,
	}, parent)
	return l
end

-- BESPOKE BUTTON ART (Bobby: "dont just make something that has an
-- icon and then text, then lay the gloss. Make them all unique."):
-- every button family gets its own themed silhouette/composition,
-- layout (art left/right/top/bottom), typography and tilt. Gloss is
-- part of the artwork (wet paint, cheese, sparkle, snow, leaf
-- shine), never a uniform overlay. Shapes are inset ellipses/rounded
-- forms only -- no square outlines past pill/circle edges.
COL.buttonArt = function(b, label, z) -- in COL: chunk is at the 200-local limit
	if b:GetAttribute("BespokeArt") then return end
	b:SetAttribute("BespokeArt", true)
	local t = string.upper(label or "")
	local zz = z or ((b.ZIndex or 1) + 1)
	local function sh(x, y, w, h, c, tr, rot, rad)
		local f = Instance.new("Frame")
		f.Name = "BespokeArt"; f.Size = UDim2.fromOffset(w, h)
		f.Position = UDim2.fromOffset(x, y); f.Rotation = rot or 0
		f.BackgroundColor3 = c; f.BackgroundTransparency = tr or 0.2
		f.BorderSizePixel = 0; f.Active = false; f.ZIndex = zz; f.Parent = b
		local u = Instance.new("UICorner"); u.CornerRadius = UDim.new(0, rad or 99); u.Parent = f
		return f
	end
	local function shr(x, y, w, h, c, tr, rot, rad) -- x = inset from right edge
		local f = sh(0, y, w, h, c, tr, rot, rad)
		f.Position = UDim2.new(1, -x - w, 0, y); return f
	end
	local function shb(x, y, w, h, c, tr, rot, rad) -- y = inset from bottom edge
		local f = sh(x, 0, w, h, c, tr, rot, rad)
		f.Position = UDim2.new(0, x, 1, -y - h); return f
	end
	local function pad(px)
		local p = Instance.new("UIPadding"); p.PaddingLeft = UDim.new(0, px); p.Parent = b
		b.TextXAlignment = Enum.TextXAlignment.Left
	end
	local function has(k) return t:find(k, 1, true) ~= nil end
	local ORANGE = Color3.fromRGB(255, 140, 40)
	local REDL = Color3.fromRGB(230, 80, 55)
	local GOLDL = Color3.fromRGB(255, 195, 70)
	if has("TAKE") or has("JOBS") or has("RESUME") then
		-- leaf pile spilling from the left end
		sh(2, 22, 34, 20, ORANGE, 0.05, -14); sh(16, 14, 34, 20, REDL, 0.05, 10)
		sh(8, 6, 30, 17, GOLDL, 0.06, -24); sh(30, 26, 28, 16, ORANGE, 0.1, 18)
		sh(20, 12, 22, 4, Color3.fromRGB(140, 80, 40), 0.2, -20, 2)
		pad(64); b.Font = Enum.Font.FredokaOne; b.Rotation = -1
	elseif has("SHOP") or has("BUY") then
		-- blower nozzle + wind lines at the right
		shr(4, 14, 34, 20, Color3.fromRGB(70, 75, 85), 0.04, -8, 8)
		shr(30, 8, 16, 32, ORANGE, 0.05, 0, 8)
		sh(8, 10, 30, 6, Color3.fromRGB(200, 240, 255), 0.4, -6)
		sh(12, 24, 26, 6, Color3.fromRGB(200, 240, 255), 0.5, 4)
		b.Font = Enum.Font.Bangers; b.Rotation = 1
	elseif has("BLOW") then
		-- wind swirl taking the right half
		shr(6, 6, 44, 13, Color3.fromRGB(210, 245, 255), 0.25, -8)
		shr(14, 20, 38, 12, Color3.fromRGB(210, 245, 255), 0.35, 6)
		shr(4, 32, 30, 11, Color3.fromRGB(210, 245, 255), 0.45, -4)
		shr(40, 12, 16, 10, ORANGE, 0.15, 24)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("FINISH") then
		-- tied leaf bag at the right end
		shr(7, 14, 34, 32, Color3.fromRGB(190, 160, 115), 0.04, 0, 13)
		shr(16, 5, 16, 12, Color3.fromRGB(170, 140, 95), 0.04, 12, 6)
		shr(14, 24, 20, 13, ORANGE, 0.18, -16)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("RETURN") or has("HUB") or has("LEAVE") or has("EXIT") then
		-- house under a leaf roof
		shr(8, 20, 30, 24, Color3.fromRGB(255, 242, 220), 0.05, 0, 4)
		shr(6, 6, 34, 18, REDL, 0.05, -8)
		shr(19, 30, 9, 14, Color3.fromRGB(130, 85, 55), 0.05, 0, 3)
		b.Font = Enum.Font.GothamBold
	elseif has("TROPH") then
		-- golden leaf trophy
		shr(8, 4, 34, 24, GOLDL, 0.04, -24)
		shr(14, 24, 24, 5, Color3.fromRGB(170, 120, 45), 0.08, -24, 2)
		shr(16, 36, 20, 6, Color3.fromRGB(140, 95, 50), 0.05, 0, 3)
		b.Font = Enum.Font.LuckiestGuy; b.Rotation = -1
	elseif has("ACCESS") then
		-- stepping-stone path of leaves
		sh(6, 30, 24, 13, ORANGE, 0.1, -14); sh(24, 18, 24, 13, GOLDL, 0.1, 10)
		sh(42, 6, 24, 13, REDL, 0.1, -18)
		pad(74); b.Font = Enum.Font.FredokaOne
	elseif has("CONTRACT") or has("TRACK") then
		sh(8, 6, 30, 40, Color3.fromRGB(252, 246, 228), 0.04, -3, 5)
		sh(16, 3, 14, 8, ORANGE, 0.04, -3, 3)
		for i = 0, 3 do sh(13, 16 + i * 7, 20 - i * 3, 3, Color3.fromRGB(140, 110, 75), 0.28, -3, 2) end
		pad(46); b.Font = Enum.Font.GothamBold
	elseif has("WORKER") or has("CREW") or has("HIRE") then
		-- two work caps along the top
		sh(8, 10, 34, 17, Color3.fromRGB(70, 160, 90), 0.05, -5)
		sh(28, 22, 22, 7, Color3.fromRGB(55, 135, 75), 0.05, -5, 3)
		sh(54, 10, 34, 17, ORANGE, 0.05, 5)
		sh(46, 22, 22, 7, Color3.fromRGB(230, 115, 30), 0.05, 5, 3)
		b.Font = Enum.Font.FredokaOne
	elseif has("MAP") or has("TRAIL") then
		-- park tree + path
		sh(18, 2, 30, 28, ORANGE, 0.07); sh(26, 26, 8, 18, Color3.fromRGB(130, 85, 55), 0.05, 0, 3)
		for i = 0, 3 do sh(52 + i * 14, 36 - i * 5, 9, 9, GOLDL, 0.2) end
		pad(58); b.Font = Enum.Font.GothamBold
	elseif has("TALK") or has("NEXT") or has("SKIP") then
		shr(5, 7, 36, 24, Color3.fromRGB(255, 250, 235), 0.05)
		shr(13, 29, 12, 10, Color3.fromRGB(255, 250, 235), 0.05, 35, 3)
		shr(16, 12, 18, 11, ORANGE, 0.12, -20)
		b.Font = Enum.Font.FredokaOne; b.Rotation = 1
	elseif has("HOW") or has("GOT IT") then
		sh(8, 6, 32, 36, Color3.fromRGB(252, 246, 228), 0.04, -3, 5)
		sh(13, 12, 22, 13, ORANGE, 0.1, -20)
		for i = 0, 1 do sh(13, 29 + i * 7, 20 - i * 4, 3, Color3.fromRGB(140, 110, 75), 0.3, -3, 2) end
		pad(50); b.Font = Enum.Font.FredokaOne
	elseif has("RAKE") or has("NOZZLE") then
		-- rake teeth along the bottom
		shb(6, 12, 64, 7, Color3.fromRGB(150, 155, 165), 0.08, 0, 3)
		for i = 0, 6 do shb(8 + i * 10, 1, 5, 13, Color3.fromRGB(150, 155, 165), 0.08, 0, 2) end
		b.Font = Enum.Font.GothamBlack
	elseif has("STAT") then
		shb(8, 3, 12, 16, ORANGE, 0.12, 0, 3); shb(24, 3, 12, 26, GOLDL, 0.12, 0, 3)
		shb(40, 3, 12, 36, REDL, 0.12, 0, 3)
		pad(60); b.Font = Enum.Font.GothamBlack
	elseif t == "X" or has("CLOSE") or has("DECLINE") or has("FIRE") or has("CLR") then
		-- crossed twigs
		sh(7, 16, 28, 7, Color3.fromRGB(140, 95, 55), 0.06, 42, 3)
		sh(7, 16, 28, 7, Color3.fromRGB(160, 110, 65), 0.06, -42, 3)
		sh(16, 8, 13, 9, ORANGE, 0.12, -24)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("ACCEPT") or has("ASSIGN") or has("SELECT") then
		sh(6, 9, 32, 19, Color3.fromRGB(120, 220, 130), 0.1, -22)
		sh(13, 24, 16, 7, Color3.fromRGB(255, 255, 255), 0.05, 42, 3)
		sh(25, 13, 24, 7, Color3.fromRGB(255, 255, 255), 0.05, -48, 3)
		pad(56); b.Font = Enum.Font.FredokaOne
	elseif has("SET") then
		-- leaf gear at the right
		for i = 0, 5 do shr(15, 11, 9, 26, Color3.fromRGB(215, 200, 170), 0.14, i * 30, 3) end
		shr(12, 12, 21, 21, Color3.fromRGB(245, 238, 220), 0.07)
		shr(17, 16, 11, 8, ORANGE, 0.1, -22)
		b.Font = Enum.Font.GothamBold
	elseif has("GOAL") then
		shr(6, 4, 36, 36, Color3.fromRGB(255, 250, 235), 0.08)
		shr(12, 10, 24, 24, ORANGE, 0.1, -18); shr(19, 17, 10, 10, GOLDL, 0.05)
		b.Font = Enum.Font.FredokaOne
	else
		local seed = 7
		for i = 1, #t do seed = (seed * 31 + string.byte(t, i)) % 997 end
		sh(6 + seed % 30, 4 + seed % 8, 30, 17,
			seed % 3 == 0 and ORANGE or (seed % 3 == 1 and REDL or GOLDL), 0.3, -30 + seed % 45)
	end
end
local function button(parent, text, size, pos, bg, fontSize)
	local b = make("TextButton", {
		BackgroundColor3 = bg or COL.panelLight,
		BackgroundTransparency = 0.08,
		Size = size,
		Position = pos or UDim2.fromOffset(0, 0),
		Font = Enum.Font.GothamBold,
		TextSize = fontSize or 16,
		TextColor3 = COL.text,
		Text = text or "",
		AutoButtonColor = true,
		TextWrapped = true,
		BorderSizePixel = 0,
	}, parent)
	corner(b, 10)
	stroke(b, COL.stroke, 1.5)
	COL.buttonArt(b, text)
	return b
end

local function panelFrame(parent, size, pos)
	local f = make("Frame", {
		BackgroundColor3 = COL.panel,
		BackgroundTransparency = 0.12,
		Size = size,
		Position = pos,
		BorderSizePixel = 0,
	}, parent)
	corner(f, 14)
	stroke(f, COL.stroke, 2)
	return f
end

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
	stroke(back, COL.stroke, 1)
	local fill = make("Frame", {
		BackgroundColor3 = fillColor,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
	}, back)
	corner(fill, 8)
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

---------------------------------------------------------------- SOUND
-- Central sound config, EMPTY placeholder IDs (no invented IDs,
-- nothing uploaded): fill id with a licensed rbxassetid and the
-- hook works; empty = silent-safe. Volume/mute persist server-side.
local SOUND = {
	cfg = {
		blow = { id = "", vol = 0.55 }, rake = { id = "", vol = 0.45 },
		vacuum = { id = "", vol = 0.5 }, bag = { id = "", vol = 0.7 },
		uiClick = { id = "", vol = 0.5 }, uiOpen = { id = "", vol = 0.45 },
		success = { id = "", vol = 0.75 }, complete = { id = "", vol = 0.9 },
		error = { id = "", vol = 0.55 }, levelUp = { id = "", vol = 0.85 },
		gust = { id = "", vol = 0.6 },
		ambientHub = { id = "", vol = 0.32, loop = true },
		ambientSite = { id = "", vol = 0.28, loop = true },
	},
	vol = 0.7, mute = false, pool = {}, lastSend = 0, dragging = false,
	detailLevel = "high", decorParts = {},
	-- Round 8 accessibility prefs (persisted via SetSoundPrefs
	-- trailing table; defaults preserve LMB/E + 100% text).
	a11y = { textScale = 1, reduceMotion = false,
		colorblind = true, promptKey = "E" },
	weatherIntensity = 0,
}
SOUND.folder = make("Folder", { Name = "LeafSounds" }, gui)
function SOUND.play(name)
	local cfg = SOUND.cfg[name]
	if not cfg or cfg.id == "" or SOUND.mute or SOUND.vol <= 0 then return false end
	return pcall(function()
		local snd = SOUND.pool[name]
		if not snd then
			snd = Instance.new("Sound")
			snd.Name = name
			snd.SoundId = cfg.id
			snd.Looped = cfg.loop == true
			snd.Parent = SOUND.folder
			SOUND.pool[name] = snd
		end
		snd.Volume = clamp(cfg.vol * SOUND.vol, 0, 1)
		if cfg.loop then
			if not snd.Playing then snd:Play() end
		else
			snd.TimePosition = 0
			snd:Play()
		end
	end)
end
function SOUND.stop(name)
	local snd = SOUND.pool[name]
	if snd then pcall(function() snd:Stop() end) end
end
-- Wave 4 detail LOD: server tags decor-only parts DetailDecor.
-- Client hides them past a radius via LocalTransparencyModifier
-- (local only, reversible; collision/prompts/gameplay untouched).
-- HIGH 340 studs, BALANCED 150, 12-stud hysteresis vs flicker.
function SOUND.trackDecor(inst)
	if inst:IsA("BasePart") then
		local ok, tagged = pcall(function()
			return inst:GetAttribute("DetailDecor") end)
		if ok and tagged == true then SOUND.decorParts[inst] = true end
	end
end
function SOUND.sweepDetail()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local radius = SOUND.detailLevel == "balanced" and 150 or 340
	local origin = hrp.Position
	for part in pairs(SOUND.decorParts) do
		if not part.Parent then
			SOUND.decorParts[part] = nil
		else
			local d = (part.Position - origin).Magnitude
			if d > radius then
				part.LocalTransparencyModifier = 1
			elseif d < radius - 12 then
				part.LocalTransparencyModifier = 0
			end
		end
	end
end
;(function()
	for _, inst in ipairs(workspace:GetDescendants()) do
		SOUND.trackDecor(inst)
	end
	workspace.DescendantAdded:Connect(SOUND.trackDecor)
	task.spawn(function()
		while true do
			task.wait(0.8)
			pcall(SOUND.sweepDetail)
		end
	end)
end)()
-- crew ranks (mid/late goals) + goal label in the status card
SOUND.ranks = {
	{ jobs = 0, name = "Rookie" }, { jobs = 1, name = "Crew" },
	{ jobs = 3, name = "Regular" }, { jobs = 6, name = "Pro" },
	{ jobs = 10, name = "Veteran" }, { jobs = 16, name = "Foreman" },
	{ jobs = 25, name = "Leaf Legend" },
}
function SOUND.rankFor(jobsDone)
	local cur, nxt = SOUND.ranks[1], nil
	for i, r in ipairs(SOUND.ranks) do
		if (jobsDone or 0) >= r.jobs then cur, nxt = r, SOUND.ranks[i + 1] end
	end
	return cur, nxt
end
-- herd readability: ground ring at aim + direction verdict label
SOUND.herdLabel = label(root, "", UDim2.fromOffset(560, 28),
	UDim2.new(0.5, -280, 1, -152), 17, COL.text, Enum.TextXAlignment.Center)
SOUND.herdLabel.TextStrokeTransparency = 0.35
SOUND.herdLabel.TextStrokeColor3 = COL.dark
SOUND.herdLabel.BackgroundColor3 = COL.panel
SOUND.herdLabel.BackgroundTransparency = 0.12
corner(SOUND.herdLabel, 10)
SOUND.herdLabel.Visible = false
SOUND.gustLabel = label(root, "", UDim2.fromOffset(560, 30),
	UDim2.new(0.5, -280, 0, 214), 19, COL.amber, Enum.TextXAlignment.Center) -- R9: below topbar+objective
SOUND.gustLabel.TextStrokeTransparency = 0.3
SOUND.gustLabel.TextStrokeColor3 = COL.dark
SOUND.gustLabel.BackgroundColor3 = COL.panel
SOUND.gustLabel.BackgroundTransparency = 0.12
corner(SOUND.gustLabel, 10)
SOUND.gustLabel.Visible = false
SOUND.gustWarnUntil = 0
SOUND.coneRadii = { fan = 2.0, jet = 1.05, turbo = 2.1, surface = 3.6,
	vacuum = 2.2, rake = 1.7 }

-- Top-left: coins + level/XP ---------------------------------------
local topLeft = panelFrame(root, UDim2.fromOffset(252, 134), UDim2.fromOffset(14, 72)) -- +next-buy goal line -- R9: clear of Roblox topbar (~58px, IgnoreGuiInset=true)
local coinsLabel = label(topLeft, "Coins  0", UDim2.fromOffset(228, 34), UDim2.fromOffset(12, 4), 24, COL.gold)
local levelLabel = label(topLeft, "Level 1", UDim2.fromOffset(110, 24), UDim2.fromOffset(12, 40), 16, COL.cyan)
local xpText = label(topLeft, "0 / 100 XP", UDim2.fromOffset(118, 24), UDim2.fromOffset(122, 40), 13, COL.muted, Enum.TextXAlignment.Right)
local _, xpFill = bar(topLeft, UDim2.fromOffset(228, 12), UDim2.fromOffset(12, 66), COL.cyan)
SOUND.goalLabel = label(topLeft, "", UDim2.fromOffset(228, 44),
	UDim2.fromOffset(12, 84), 13, COL.muted)
SOUND.goalLabel.TextWrapped = true
SOUND.goalLabel.TextYAlignment = Enum.TextYAlignment.Top

-- Top-center: objective --------------------------------------------
local objective = label(root, "At the hub -- TAKE A JOB for a site, SHOP for gear, WORKERS (left rail) for crew",
	UDim2.fromOffset(620, 52), UDim2.new(0.5, -310, 0, 72), 19, COL.text, Enum.TextXAlignment.Center) -- R9: below topbar, 2-line wrap fits longest objective
objective.TextStrokeTransparency = 0.4
objective.TextStrokeColor3 = COL.dark
objective.BackgroundColor3 = Color3.fromRGB(36, 104, 216) -- chunky tutorial card
objective.BackgroundTransparency = 0.05
corner(objective, 14)
stroke(objective, Color3.fromRGB(255, 196, 48), 3)

-- Top-right: JOBS / SHOP / settings --------------------------------
local jobsBtn = button(root, "TAKE A JOB", UDim2.fromOffset(168, 46), UDim2.new(1, -396, 0, 72), Color3.fromRGB(24, 196, 96), 19) -- R9 topbar-clear, always visible; wide enough for leaf-pile art + label
local shopBtn = button(root, "SHOP", UDim2.fromOffset(104, 46), UDim2.new(1, -218, 0, 72), Color3.fromRGB(255, 150, 32), 19)
local settingsBtn = button(root, "SET", UDim2.fromOffset(64, 46), UDim2.new(1, -104, 0, 72), COL.panelLight, 15)

-- Server-missing banner (hidden once remotes resolve) ---------------
local banner = panelFrame(root, UDim2.fromOffset(520, 54), UDim2.new(0.5, -260, 0, 132)) -- R9 below objective
banner.BackgroundColor3 = Color3.fromRGB(90, 30, 30)
local bannerText = label(banner, "Connecting to server...",
	UDim2.fromOffset(496, 54), UDim2.fromOffset(12, 0), 17, COL.text, Enum.TextXAlignment.Center)
banner.Visible = false

-- Bottom-left: tank --------------------------------------------------
local tankPanel = panelFrame(root, UDim2.fromOffset(252, 74), UDim2.new(0, 14, 1, -88))
local tankTitle = label(tankPanel, "FUEL TANK", UDim2.fromOffset(110, 24), UDim2.fromOffset(12, 4), 15, COL.cyan)
local tankText = label(tankPanel, "0 / 0", UDim2.fromOffset(128, 24), UDim2.fromOffset(112, 4), 15, COL.muted, Enum.TextXAlignment.Right)
local tankBack, tankFill = bar(tankPanel, UDim2.fromOffset(228, 20), UDim2.fromOffset(12, 30), COL.water)
local tankHint = label(tankPanel, "", UDim2.fromOffset(228, 20), UDim2.fromOffset(12, 52), 13, COL.red, Enum.TextXAlignment.Center)
-- Crew C UI: five tilted leaf pips riding the fuel bar (own motif,
-- lit by fuel fraction in refreshHUD; non-interactive).
SOUND.tankPips = {}
for i = 1, 5 do
	local pip = Instance.new("Frame")
	pip.Name = "CrewCLeafPip" .. i; pip.AnchorPoint = Vector2.new(0.5, 0.5)
	pip.Position = UDim2.fromOffset(12 + (i - 0.5) * 228 / 5, 40)
	pip.Size = UDim2.fromOffset(17, 10); pip.Rotation = -28
	pip.BackgroundColor3 = COL.amber; pip.BorderSizePixel = 0
	pip.Active = false; pip.Parent = tankPanel
	local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0.5, 0); pc.Parent = pip
	SOUND.tankPips[i] = pip
end

-- Tutorial hint card (above tank) ------------------------------------
local tutPanel = panelFrame(root, UDim2.fromOffset(308, 108), UDim2.new(0, 14, 1, -206))
tutPanel.Visible = false -- WorkerC: refreshTutorial shows it with text
tutPanel.BackgroundColor3 = Color3.fromRGB(24, 52, 84)
local tutTitle = label(tutPanel, "HOW TO PLAY", UDim2.fromOffset(220, 22), UDim2.fromOffset(12, 4), 13, COL.cyan)
local tutText = label(tutPanel, "", UDim2.fromOffset(284, 58), UDim2.fromOffset(12, 24), 15, COL.text)
tutText.TextYAlignment = Enum.TextYAlignment.Top
local tutNext = button(tutPanel, "Next", UDim2.fromOffset(72, 26), UDim2.fromOffset(224, 76), COL.panelLight, 14)
local tutClose = button(tutPanel, "X", UDim2.fromOffset(30, 26), UDim2.fromOffset(266, 4), COL.panelLight, 14)

-- Right: active job card + zone checklist + bonus banner -------------
-- Anchored right-middle so it grows/shrinks around its centre and
-- never reaches the SPRAY button (bottom-right) or JOBS/SHOP (top).
-- Whole-property % stays prominent; zones collapse to one line via
-- the +/- button so the card never blocks aim for long.
local JOB_CARD_W = 284
local jobCard = panelFrame(root, UDim2.fromOffset(JOB_CARD_W, 196), UDim2.new(1, -14, 0.5, -30))
jobCard.Name = "JobCard"
jobCard.Visible = false -- WorkerC: no "No active job --%" card stuck at spawn
jobCard.AnchorPoint = Vector2.new(1, 0.5)
local jobName = label(jobCard, "No active job", UDim2.fromOffset(216, 22), UDim2.fromOffset(12, 2), 17, COL.text)
-- Tier + time + finish threshold, one line under the name. The name
-- shrank 30->22 and the % moved 34->36 to pay for it, so every
-- measured card height below (detail at 106, cursor 148) is unchanged.
local jobTier = label(jobCard, "", UDim2.fromOffset(216, 16), UDim2.fromOffset(12, 22), 12, COL.muted)
jobTier.Name = "JobTier"
local zonesToggle = button(jobCard, "-", UDim2.fromOffset(36, 28), UDim2.fromOffset(JOB_CARD_W - 48, 6), COL.panelLight, 18)
zonesToggle.Name = "ZonesToggle"
zonesToggle.Visible = false
local jobPct = label(jobCard, "--%", UDim2.fromOffset(260, 50), UDim2.fromOffset(12, 36), 44, COL.cyan, Enum.TextXAlignment.Center)
local _, jobFill = bar(jobCard, UDim2.fromOffset(260, 14), UDim2.fromOffset(12, 90), COL.green)
local jobDetail = label(jobCard, "Open TAKE A JOB and pick one -- we send you to your own site.", UDim2.fromOffset(260, 40), UDim2.fromOffset(12, 106), 14, COL.muted, Enum.TextXAlignment.Center)
jobDetail.TextYAlignment = Enum.TextYAlignment.Top

-- Zone rows (pool of 6; contract sends 4-5). Row = name+left, mini
-- bar, %/check. A check replaces the % at >=95% ("done enough").
local zoneHeader = label(jobCard, "ZONES", UDim2.fromOffset(260, 20), UDim2.fromOffset(12, 148), 13, COL.cyan)
zoneHeader.Visible = false
local zoneRows = {}
for i = 1, 6 do
	local row = make("Frame", {
		Name = "ZoneRow" .. i,
		BackgroundColor3 = COL.green,
		BackgroundTransparency = 1, -- flashes briefly on zone-complete
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(260, 24),
		Position = UDim2.fromOffset(12, 168 + (i - 1) * 24),
	}, jobCard)
	corner(row, 6)
	local zName = label(row, "", UDim2.fromOffset(128, 24), UDim2.fromOffset(2, 0), 14, COL.text)
	local _, zFill = bar(row, UDim2.fromOffset(64, 9), UDim2.fromOffset(132, 8), COL.green)
	local zPct = label(row, "", UDim2.fromOffset(62, 24), UDim2.fromOffset(198, 0), 14, COL.muted, Enum.TextXAlignment.Right)
	row.Visible = false
	zoneRows[i] = { frame = row, name = zName, fill = zFill, pct = zPct, zoneName = nil, flashUntil = 0 }
end

-- Bonus request banner (gold while active, green check briefly when
-- done, then hides). Lives inside the card so collapse keeps it.
local bonusBanner = panelFrame(jobCard, UDim2.fromOffset(260, 38), UDim2.fromOffset(12, 168))
bonusBanner.Name = "BonusBanner"
bonusBanner.BackgroundColor3 = Color3.fromRGB(84, 62, 14)
bonusBanner.Visible = false
local bonusText = label(bonusBanner, "", UDim2.fromOffset(240, 38), UDim2.fromOffset(10, 0), 14, COL.gold, Enum.TextXAlignment.Center)

local finishBtn = button(jobCard, "FINISH JOB", UDim2.fromOffset(260, 42), UDim2.fromOffset(12, 146), COL.grey, 17)
-- v7: prominent way home from a private site. Progress is saved
-- server-side; leaving is never punished. Hidden at the hub.
local leaveBtn = button(jobCard, "Return to hub (progress saved)",
	UDim2.fromOffset(260, 38), UDim2.fromOffset(12, 194),
	Color3.fromRGB(28, 78, 120), 15)
leaveBtn.Name = "LeaveBtn"
leaveBtn.Visible = false

-- Bottom-center: nozzle bar + rake -----------------------------------
local nozzleBar = panelFrame(root, UDim2.fromOffset(616, 76), UDim2.new(0.5, -308, 1, -90))
local nozzleButtons = {}
for i, def in ipairs(NOZZLES) do
	local b = button(nozzleBar, def.key .. "  " .. def.name, UDim2.fromOffset(104, 56),
		UDim2.fromOffset(10 + (i - 1) * 112, 10), COL.panelLight, 15)
	nozzleButtons[def.id] = b
end
local foamBtn = button(nozzleBar, "6 RAKE\nOFF", UDim2.fromOffset(48, 56), UDim2.fromOffset(558, 10), COL.panelLight, 12)
foamBtn.Visible = false

-- Controls line (always visible, Bobby's standard). Scoped in a do
-- block: this client is at Luau's 200-local register limit.
do
	local controlsLabel = label(root,
		"Left mouse hold: blow / rake-pull  -  1-5 nozzles  -  6 rake  -  hold E: bag/gate/ladder/leave  -  Shift sprint",
		UDim2.fromOffset(760, 24), UDim2.new(0.5, -380, 1, -118), 14, COL.muted,
		Enum.TextXAlignment.Center)
	controlsLabel.TextStrokeTransparency = 0.35
	controlsLabel.TextStrokeColor3 = COL.dark
end

-- Touch BLOW button (bottom-right, big thumb target) ----------------
local sprayBtn = button(root, "BLOW\n(hold)", UDim2.fromOffset(132, 132), UDim2.new(1, -156, 1, -170),
	Color3.fromRGB(15, 120, 190), 22)
for _, c in ipairs(sprayBtn:GetChildren()) do
	if c:IsA("UICorner") then c.CornerRadius = UDim.new(0.5, 0) end
end
sprayBtn.Visible = false

-- Crosshair: dot + ring. Tracks the mouse on PC (that is where the ray
-- goes), sits center-screen while the touch SPRAY button is held.
local crosshair = make("Frame", {
	Name = "Crosshair",
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(28, 28),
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
local ringStroke = stroke(ring, COL.cyan, 2)
ringStroke.Transparency = 0.1
local dot = make("Frame", {
	BackgroundColor3 = COL.cyan,
	Size = UDim2.fromOffset(5, 5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	BorderSizePixel = 0,
}, crosshair)
corner(dot, 999)

-- Toasts + popups ------------------------------------------------------
local toastHolder = make("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(520, 150),
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -104),
	BorderSizePixel = 0,
}, root)
make("UIListLayout", {
	Padding = UDim.new(0, 6),
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Bottom,
	SortOrder = Enum.SortOrder.LayoutOrder,
}, toastHolder)

local popupHolder = make("Frame", {
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	BorderSizePixel = 0,
}, root)

-- Completion banner ----------------------------------------------------
local completeBanner = label(root, "JOB 100% CLEARED!",
	UDim2.fromOffset(640, 70), UDim2.new(0.5, -320, 0.28, -35), 48, COL.green, Enum.TextXAlignment.Center)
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

local V6 = { sprayBtnBase = false, sprintHeld = false, bannerToken = 0 }

do
	-- Marker pill: nearest leaves on site (gold) / SHOP at the
	-- hub (cyan). No board marker (no physical job board). Dark text on a bright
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
	V6.jobMarker, V6.jobMarkerText = markerPill("JobMarker", 124, 32, 16)
	-- (Jan 1 Bobby: no BOARD marker -- no physical job board)

	-- Arrival banner: brief, subtle overlay when location flips
	-- hub <-> site ("Arriving at Maple House -- your site" / "Back
	-- at the hub"). Frames + text only, no external assets. Fades
	-- itself out; a newer flip replaces it immediately.
	local bannerFrame = panelFrame(root, UDim2.fromOffset(520, 76),
		UDim2.new(0.5, -260, 0, 132))
	bannerFrame.Name = "LocationBanner"
	bannerFrame.BackgroundTransparency = 0.08
	bannerFrame.ZIndex = 9
	bannerFrame.Visible = false
	V6.locationBanner = bannerFrame
	for _, c in ipairs(bannerFrame:GetChildren()) do
		if c:IsA("UIStroke") then V6.locationBannerStroke = c end
	end
	V6.locationTitle = label(bannerFrame, "", UDim2.fromOffset(492, 38),
		UDim2.fromOffset(14, 6), 25, COL.text, Enum.TextXAlignment.Center)
	V6.locationTitle.ZIndex = 10
	V6.locationSub = label(bannerFrame, "", UDim2.fromOffset(492, 24),
		UDim2.fromOffset(14, 44), 14, COL.muted, Enum.TextXAlignment.Center)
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
end

----------------------------------------------------------------------
-- Panels: jobs, shop, settings (one open at a time)
----------------------------------------------------------------------

local function makePanel(title, width, height)
	local p = panelFrame(root, UDim2.fromOffset(width, height),
		UDim2.new(0.5, -width / 2, 0.5, -height / 2))
	p.Visible = false
	p.ZIndex = 10
	-- Detail round: autumn leaf-drift row under the panel header --
	-- Leaf's own motif (Trash has awning/tabs, Snow icicles).
	-- Sits above the list (y=92), never eats clicks.
	for i = 0, 11 do
		local leaf = make("Frame", { Name = "PanelLeafDrift",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, 26 + i * (width - 52) / 11, 0, 83),
			Size = UDim2.new(0, 23, 0, 13),
			Rotation = -34 + (i % 5) * 17,
			BackgroundColor3 = ({ Color3.fromRGB(255, 140, 40),
				Color3.fromRGB(226, 72, 44), Color3.fromRGB(255, 196, 64),
				Color3.fromRGB(150, 200, 70) })[i % 4 + 1],
			BorderSizePixel = 0, Active = false, ZIndex = 10 }, p)
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, leaf)
	end
	local t = label(p, title, UDim2.fromOffset(width - 70, 40), UDim2.fromOffset(16, 6), 24, COL.text)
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
		ScrollBarThickness = 6,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, p)
	list.ZIndex = 11
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	return p, list, close
end

-- 520 tall (was 470): 13 rows + 2 section headers scroll in the
-- list either way, this just shows ~4.5 rows before scrolling.
local jobsPanel, jobsList, jobsClose = makePanel("TAKE A JOB", 560, 520)
jobsPanel.Name = "JobsPanel" -- one-modal scan target (overlay)
local jobsHint = label(jobsPanel, "Pick a job and we send you to your own private site. QUICK JOBS (~5 min) up top, BIG PROJECTS (~35 min) below. Leaving saves your progress -- resume any time.",
	UDim2.fromOffset(528, 36), UDim2.fromOffset(16, 48), 14, COL.muted)
jobsHint.TextYAlignment = Enum.TextYAlignment.Top

local shopPanel, shopList, shopClose = makePanel("SHOP", 600, 500)
shopPanel.Name = "ShopPanel"
local shopHint = label(shopPanel, "The shop is here at the hub -- walk in to buy. On a job site you can look, but buying waits until you are back.",
	UDim2.fromOffset(568, 36), UDim2.fromOffset(16, 48), 15, COL.amber)
shopHint.TextYAlignment = Enum.TextYAlignment.Top

local settingsPanel, settingsList, settingsClose = makePanel("SETTINGS", 420, 480)
settingsPanel.Name = "SettingsPanel"
local settingsHint = label(settingsPanel, "Sound volume/mute save to your profile.",
	UDim2.fromOffset(388, 30), UDim2.fromOffset(16, 48), 14, COL.muted)

local openPanel = nil
local function showPanel(p)
	-- Visible check: overlay one-modal may have hidden p while
	-- openPanel still points at it; next click must reopen, not toggle off
	if openPanel == p and p.Visible then
		p.Visible = false
		openPanel = nil
		return
	end
	jobsPanel.Visible = false
	shopPanel.Visible = false
	settingsPanel.Visible = false
	for _, rp in ipairs(SOUND.r8Panels or {}) do rp.Visible = false end
	-- one-modal: WORKERS/dialogue overlay + how-to never stack under main
	local pg = game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Name == "WorkerE_Hidden" or d.Name == "WorkerE_Manage"
			or d.Name == "WorkerE_Card" or d.Name == "WorkerE_Dialogue"
			or d.Name == "DeepHowToCard"
			or d.Name == "DeepHowToBackdrop" then d.Visible = false end
	end end
	p.Visible = true
	openPanel = p
end
local function closePanels()
	jobsPanel.Visible = false
	shopPanel.Visible = false
	settingsPanel.Visible = false
	for _, rp in ipairs(SOUND.r8Panels or {}) do rp.Visible = false end
	local pg = game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Name == "WorkerE_Hidden" or d.Name == "WorkerE_Manage"
			or d.Name == "WorkerE_Card" or d.Name == "WorkerE_Dialogue"
			or d.Name == "DeepHowToCard"
			or d.Name == "DeepHowToBackdrop" then d.Visible = false end
	end end
	openPanel = nil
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

-- Forward declarations (defined below, used by remote handlers).
local refreshHUD, rebuildJobs, rebuildShop, showToast, coinPopup, onOtherBlow
local onLeafInit, applyStroke, clearMasks -- leaf masks, defined below
local onLeafGust -- gust flutter burst, defined in FX section

local function bindRemotes(folder)
	for _, name in ipairs({ "BlowAim", "BuyUpgrade", "TakeJob", "FinishJob",
		"SetNozzle", "ToggleRake", "StateUpdate", "Toast", "BlowFX",
		"DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "PrestigeRequest", "LeafStrokeBatch" }) do
		remotes[name] = folder:WaitForChild(name, 5)
	end
	-- LeaveJob is v7-new: never let a missing one (lagging server)
	-- stall binding the rest. fire() nil-guards until it resolves,
	-- and the return button explains itself if it never does.
	for _, name in ipairs({ "LeafInit", "LeafStroke", "LeafClear", "LeafGust" }) do
		remotes[name] = folder:FindFirstChild(name)
		if remotes[name] then
			if name == "LeafInit" then
				connect(remotes[name], "OnClientEvent", function(data) onLeafInit(data) end)
			elseif name == "LeafStroke" then
				connect(remotes[name], "OnClientEvent", function(hitPos, nozzleId, radius, pressureMult)
					if typeof(hitPos) == "Vector3" then
						applyStroke(hitPos, nozzleId, radius or 1.7, pressureMult or 1)
					end
				end)
			elseif name == "LeafGust" then
					connect(remotes[name], "OnClientEvent", function(dx, dz, positions, kind)
					if kind == "scatter" then -- sweepA: quiet repaint, no gust banner/FX
						if type(positions) == "table" then
							for _, pos in ipairs(positions) do
								if type(pos) == "table" and pos[1] then
									applyStroke(Vector3.new(pos[1], pos[2] or 0.4, pos[3]), "gust", 2.4, 1)
								end
							end
						end
						return
					end
					if kind == "warn" then
						SOUND.gustWarnUntil = os.clock() + 10
						if onLeafGust then onLeafGust(dx or 1, dz or 0, true) end
						return
					end
					SOUND.gustWarnUntil = 0
						if type(positions) == "table" then
							for _, pos in ipairs(positions) do
								if type(pos) == "table" and pos[1] then
									applyStroke(Vector3.new(pos[1], pos[2] or 0.4, pos[3]), "gust", 2.4, 1)
								end
							end
						end
						if onLeafGust then onLeafGust(dx or 1, dz or 0) end
					end)
				else
					connect(remotes[name], "OnClientEvent", function() clearMasks() end)
				end
		end
	end
	remotes.OpenPanel = folder:FindFirstChild("OpenPanel")
	if remotes.OpenPanel then
		connect(remotes.OpenPanel, "OnClientEvent", function(which)
			if which == "jobs" then rebuildJobs() showPanel(jobsPanel)
			elseif which == "shop" then rebuildShop() showPanel(shopPanel)
			elseif which == "trophies" and SOUND.openTrophies then
				SOUND.openTrophies()
			end
		end)
	end
	remotes.SetSoundPrefs = folder:FindFirstChild("SetSoundPrefs")
	remotes.WorkerAction = folder:FindFirstChild("WorkerAction")
	if not remotes.WorkerAction then
		task.spawn(function()
			remotes.WorkerAction = folder:WaitForChild("WorkerAction", 10)
		end)
	end
	remotes.LeaveJob = folder:FindFirstChild("LeaveJob")
	if not remotes.LeaveJob then
		task.spawn(function()
			remotes.LeaveJob = folder:WaitForChild("LeaveJob", 10)
		end)
	end
	remotesReady = remotes.BlowAim ~= nil
	if not remotesReady then return false end
	banner.Visible = false

	connect(remotes.StateUpdate, "OnClientEvent", function(incoming)
		if type(incoming) ~= "table" then return end
		local prevCoins = state.coins
		local hadJob = state.job ~= nil
		local prevLocation = state.location

		for _, k in ipairs({ "coins", "level", "xp", "xpNext", "tank", "tankMax", "nozzle", "rakeOn", "hoseRange", "jobsDone", "bigQueuePos", "bigSitesActive", "maxConcurrentBigSites" }) do
			if incoming[k] ~= nil then state[k] = incoming[k] end
		end
		if type(incoming.soundVol) == "number" and not SOUND.dragging
			and math.abs(incoming.soundVol - SOUND.vol) > 0.01 then
			SOUND.vol = clamp(incoming.soundVol, 0, 1)
			if SOUND.refreshUI then SOUND.refreshUI() end
		end
		if type(incoming.soundMute) == "boolean" and incoming.soundMute ~= SOUND.mute then
			SOUND.mute = incoming.soundMute
			if SOUND.refreshUI then SOUND.refreshUI() end
		end
		if type(incoming.fxParticles) == "boolean" then
			state.settings.particles = incoming.fxParticles
		end
		if type(incoming.fxShake) == "boolean" then
			state.settings.shake = incoming.fxShake
		end
		if incoming.seenIntro == true then state.seenIntro = true end
		if (incoming.detailLevel == "high"
			or incoming.detailLevel == "balanced")
			and incoming.detailLevel ~= SOUND.detailLevel then
			SOUND.detailLevel = incoming.detailLevel
			if SOUND.refreshDetail then SOUND.refreshDetail() end
			pcall(SOUND.sweepDetail)
		end
		for k, b in pairs(SOUND.settingsButtons or {}) do
			b.Text = state.settings[k] and "ON" or "OFF"
			b.BackgroundColor3 = state.settings[k]
				and Color3.fromRGB(20, 130, 85) or COL.grey
		end
		for _, k in ipairs({}) do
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
		for _, k in ipairs({ "site", "hubPos", "shopPos", "truck", "coop",
			"savedJob", "saved", "progression", "crew", "workerDefs" }) do
			if type(incoming[k]) == "table" then
				state[k] = incoming[k]
			elseif incoming.coins ~= nil or incoming.jobs ~= nil then
				state[k] = nil
			end
		end
		if type(incoming.prices) == "table" then state.prices = incoming.prices end
		if type(incoming.a11y) == "table" then
			local a, changed = incoming.a11y, false
			if type(a.textScale) == "number"
				and math.abs(a.textScale - SOUND.a11y.textScale) > 0.01 then
				SOUND.a11y.textScale = a.textScale changed = true
			end
			if type(a.reduceMotion) == "boolean"
				and a.reduceMotion ~= SOUND.a11y.reduceMotion then
				SOUND.a11y.reduceMotion = a.reduceMotion changed = true
			end
			if type(a.colorblind) == "boolean"
				and a.colorblind ~= SOUND.a11y.colorblind then
				SOUND.a11y.colorblind = a.colorblind changed = true
			end
			if (a.promptKey == "E" or a.promptKey == "F" or a.promptKey == "R")
				and a.promptKey ~= SOUND.a11y.promptKey then
				SOUND.a11y.promptKey = a.promptKey changed = true
			end
			if changed and SOUND.applyA11y then SOUND.applyA11y(false) end
		end
		if SOUND.rebuildTrophies then SOUND.rebuildTrophies() end
		-- job=nil cannot ride in a table, so a full update (one carrying
		-- coins or the job list) with no job field means "no active job".
		-- A bare partial (e.g. tank only) leaves the job alone.
		if incoming.job ~= nil then
			state.job = incoming.job
		elseif incoming.coins ~= nil or incoming.jobs ~= nil then
			state.job = nil
		end

		if not gotFirstState then
			gotFirstState = true
			displayedCoins = state.coins or 0
		elseif (state.coins or 0) > (prevCoins or 0) then
			SOUND.play("complete")
		coinPopup((state.coins or 0) - (prevCoins or 0))
		end
		if hadJob and state.job == nil and not atHub() then
			-- Job cleared while still on site = finished there.
			-- Cleared by returning to the hub is a pause, not a finish.
			tutorialJobFinished = true
		end
		-- Arrival banner only on a real flip between two known
		-- places -- first state (spawn/resume) stays quiet.
		if prevLocation ~= nil and state.location ~= nil
			and prevLocation ~= state.location then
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
					"Shop is here; TAKE A JOB (top-right) starts work. Progress is saved.",
					COL.cyan)
				closePanels()
			end
		end
		refreshHUD()
		rebuildJobs()
		rebuildShop()
	end)

	connect(remotes.Toast, "OnClientEvent", function(msg)
		if msg ~= nil then showToast(tostring(msg)) end
	end)

	connect(remotes.BlowFX, "OnClientEvent", function(otherPlayer, hitPos, nozzleId)
		onOtherBlow(otherPlayer, hitPos, nozzleId)
	end)
	return true
end

task.spawn(function()
	banner.Visible = true
	bannerText.Text = "Connecting to server..."
	local waited = 0
	while true do
		local folder = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
			-- Duplicate folders (stale place / script re-run) made
			-- WaitForChild bind the wrong one and state never arrived.
			-- Poll briefly for the folder holding every required remote;
			-- fall back to the most complete one seen.
			local required = { "BlowAim", "BuyUpgrade", "TakeJob", "FinishJob", "SetNozzle", "ToggleRake", "StateUpdate", "Toast", "BlowFX", "DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "PrestigeRequest", "LeafStrokeBatch" }
			local deadline = os.clock() + 3
			local best, bestScore, polls = nil, -1, 0
			while true do
				polls += 1
				for _, c in ipairs(ReplicatedStorage:GetChildren()) do
					if c.Name == "Remotes" and c:IsA("Folder") then
						local score = 0
						for _, n in ipairs(required) do if c:FindFirstChild(n) then score += 1 end end
						if score > bestScore then best, bestScore = c, score end
					end
				end
				-- Complete folder: bind now. Folder with the state remote
				-- but missing optional remotes: brief grace for a more
				-- complete duplicate to replicate, then bind (server reuses
				-- and tops up this folder; never stall the HUD on optionals).
				if bestScore >= #required or os.clock() >= deadline or polls >= 80 then break end
				if polls >= 4 and best and best:FindFirstChild("StateUpdate") then break end
				-- no folder yet: keep polling (background bind)
				task.wait(0.25)
			end
			if best and not best.Parent then
				-- chosen folder was destroyed by server dedupe: rescan once
				best, bestScore = nil, -1
				for _, c in ipairs(ReplicatedStorage:GetChildren()) do
					if c.Name == "Remotes" and c:IsA("Folder") then
						local score = 0
						for _, n in ipairs(required) do if c:FindFirstChild(n) then score += 1 end end
						if score > bestScore then best, bestScore = c, score end
					end
				end
			end
			return best
		end)()
		if folder and bindRemotes(folder) then
			break
		end
		waited = waited + 10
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
end)

----------------------------------------------------------------------
-- Toasts, coin popup, completion banner
----------------------------------------------------------------------

local toastCount = 0
function showToast(msg)
	if msg == nil or tostring(msg) == "" then return end -- no empty toast bar
	local low = string.lower(tostring(msg))
	if string.find(low, "scattered") or string.find(low, "out of fuel")
		or string.find(low, "locked") or string.find(low, "not enough")
		or string.find(low, "first") or string.find(low, "wet clump") then
		SOUND.play("error")
	elseif string.find(low, "level up") then
		SOUND.play("levelUp")
	elseif string.find(low, "gust") then
		SOUND.play("gust")
	elseif string.find(low, "bagged") or string.find(low, "bag ") then
		SOUND.play("bag")
		if SOUND.onBag then SOUND.onBag() end
	end
	toastCount = toastCount + 1
	local order = toastCount
	local children = toastHolder:GetChildren()
	local labels = 0
	for _, c in ipairs(children) do
		if c:IsA("TextLabel") then labels = labels + 1 end
	end
	if labels >= 3 then
		for _, c in ipairs(children) do
			if c:IsA("TextLabel") then c:Destroy() break end
		end
	end
	local t = label(toastHolder, msg, UDim2.fromOffset(440, 36), nil, 17, COL.text, Enum.TextXAlignment.Center)
	t.BackgroundColor3 = COL.panel
	t.BackgroundTransparency = 0.15
	t.LayoutOrder = order
	t.TextStrokeTransparency = 0.5
	t.TextStrokeColor3 = COL.dark
	corner(t, 10)
	stroke(t, COL.stroke, 1)
	task.delay(3.4, function()
		if t and t.Parent then
			local ok = pcall(function()
				TweenService:Create(t, TweenInfo.new(0.5), { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
			end)
			task.wait(ok and 0.55 or 0)
			if t.Parent then t:Destroy() end
		end
	end)
end

function coinPopup(amount)
	if not amount or amount <= 0 then return end
	SOUND.play("success")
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
local function maybeCompletionBanner()
	local job = state.job
	if not job then
		bannerJobKey = nil
		return
	end
	local pct = tonumber(job.pct) or 0
	local key = tostring(job.id) .. ":" .. tostring(job.leafTotal)
	if pct >= 100 and bannerJobKey ~= key then
		bannerJobKey = key
		completeBanner.Visible = true
		completeBanner.TextTransparency = 0
		task.delay(2.6, function()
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
local tutorialDone = false
local tutorialSprayed = false
local TUTORIAL = {
	"1. You start at the hub. Open TAKE A JOB (top right, or press J): QUICK JOBS (~5 min) and BIG PROJECTS (~35 min) -- check size, time and pay. Picking one sends you to your own private job site.",
	"2. Hold LEFT MOUSE (or BLOW) and aim the wind cone. HERD leaves toward a blue tarp -- blowing away from tarps scatters them back. Bag the pile at the tarp (hold E).",
	"3. Wet clumps barely move from range -- get close and blast, or rake them loose (6, once owned). Too close with Turbo/Wide blasts piles apart. Shift sprints.",
	"4. Watch fuel (bottom left). Empty? Refill at a fuel can / truck. Wind gusts push loose leaves back -- bagged piles are safe, so bag as you go.",
	"5. Need gear, or just a break? RETURN TO HUB (right, or H) any time -- progress is saved, and TAKE A JOB shows your % so you can resume. The SHOP only works at the hub.",
	"6. A gold BONUS banner is a customer request -- do it for extra pay. FINISH JOB unlocks at that job's finish % (on its card); 100% pays full.",
}

local function refreshTutorial()
	if state.seenIntro or (state.jobsDone or 0) > 0 then tutorialDone = true end
	if tutorialDone or tutorialStep > #TUTORIAL then
		tutPanel.Visible = false
		return
	end
	-- Auto-advance on progress so it never nags about done things.
	if tutorialStep == 1 and state.job then tutorialStep = 2 end
	if tutorialStep == 2 and tutorialSprayed and state.job and (tonumber(state.job.pct) or 0) > 0 then
		tutorialStep = 3
	end
	local jobPctNow = state.job and (tonumber(state.job.pct) or 0) or 0
	if tutorialStep == 3 and state.job and jobPctNow >= 5 then
		tutorialStep = 4
	end
	if tutorialStep == 4 and state.job and jobPctNow >= 25 then
		tutorialStep = 5
	end
	if tutorialStep == 5 and state.job and jobPctNow >= finishPctOf(state.job) then
		tutorialStep = 6
	end
	if tutorialStep == 6 and tutorialJobFinished then
		tutorialDone = true
		tutPanel.Visible = false
		showToast("Nice work -- back at the hub, TAKE A JOB for another.")
		return
	end
	tutPanel.Visible = true
	tutText.Text = TUTORIAL[tutorialStep] or ""
	tutNext.Text = tutorialStep >= #TUTORIAL and "Got it" or "Next"
end

connect(tutNext, "MouseButton1Click", function()
	tutorialStep = tutorialStep + 1
	if tutorialStep > #TUTORIAL then tutorialDone = true end
	refreshTutorial()
end)
connect(tutClose, "MouseButton1Click", function()
	tutorialDone = true
	state.seenIntro = true
	if SOUND.sendPrefs then SOUND.sendPrefs(true) end
	tutPanel.Visible = false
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
			if string.find(n, "wand") or string.find(n, "blow")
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
			if string.find(n, "wand") or string.find(n, "blow")
				or string.find(n, "wash") or string.find(n, "pressure") then
				return child
			end
		end
	end
	return backpack:FindFirstChildWhichIsA("Tool")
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

	local cursor = 148 -- just under jobDetail
	zonesToggle.Visible = job ~= nil and #zones > 0
	zonesToggle.Text = zonesCollapsed and "+" or "-"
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
			row.frame.Position = UDim2.fromOffset(12, cursor + (i - 1) * 24)
			row.zoneName = zname
			row.name.Text = zname .. (left ~= nil and zpct < 95
				and ("  (" .. fmt(left) .. " left)") or "")
			row.name.TextColor3 = zpct >= 95 and COL.green or COL.text
			setBar(row.fill, zpct / 100)
			row.fill.BackgroundColor3 = zpct >= 95 and COL.green
				or (zpct >= 50 and COL.cyan or COL.amber)
			row.pct.Text = zpct >= 95 and "✓ DONE" or string.format("%.1f%%", zpct)
			row.pct.TextColor3 = zpct >= 95 and COL.green or COL.muted
			-- Brief flash the moment a zone crosses 95% (server Toast
			-- may also fire; this is the in-card confirmation).
			local key = tostring(job.id) .. ":" .. zname
			local prev = zonePrevPct[key]
			if prev ~= nil and prev < 95 and zpct >= 95
				and not SOUND.a11y.reduceMotion then
				row.flashUntil = os.clock() + 2.5
				row.frame.BackgroundTransparency = 0.6
			end
			zonePrevPct[key] = zpct
		else
			row.frame.Visible = false
			row.zoneName = nil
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
		cursor = cursor + #zones * 24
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
				bonusText.Text = "✓ BONUS DONE: " .. tostring(bonus.text)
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
			bonusText.Text = "★ BONUS: " .. tostring(bonus.text)
		end
	end
	bonusBanner.Visible = bonusVisible
	if bonusVisible then
		bonusBanner.Position = UDim2.fromOffset(12, cursor + 4)
		cursor = cursor + 42
	end

	local finishY = cursor + 6
	finishBtn.Position = UDim2.fromOffset(12, finishY)
	-- Return-to-hub under FINISH, only while on a site (or location
	-- unknown with a job -- never strand the player without it).
	-- No job but still on site (just finished) keeps it too.
	local showLeave = atSite() or (state.location == nil and job ~= nil)
	jobCard.Visible = job ~= nil or showLeave -- WorkerC
	leaveBtn.Visible = showLeave
	leaveBtn.Text = job and "Return to hub (progress saved)"
		or "Return to hub"
	if showLeave then
		leaveBtn.Position = UDim2.fromOffset(12, finishY + 50)
		jobCard.Size = UDim2.fromOffset(JOB_CARD_W, finishY + 100)
	else
		jobCard.Size = UDim2.fromOffset(JOB_CARD_W, finishY + 54)
	end
	return zones
end

function refreshHUD()
	local coins = state.coins or 0
	coinsLabel.Text = "Coins  " .. fmt(displayedCoins)
	local rank, nextRank = SOUND.rankFor(state.jobsDone or 0)
	levelLabel.Text = "Level " .. tostring(state.level or 1) .. " - " .. rank.name
	-- next-goal HUD, always: rank + cheapest next buy (READY = shop now)
	local nbName, nbPrice = nil, nil
	for _, it in ipairs({ { "tank", "Tank" }, { "pressure", "Pressure" },
		{ "hose", "Hose" }, { "nozzle_jet", "Jet nozzle" }, { "rake", "Rake" },
		{ "nozzle_turbo", "Turbo nozzle" }, { "nozzle_surface", "Wide nozzle" },
		{ "nozzle_vacuum", "Vacuum" } }) do
		local pr = state.prices and tonumber(state.prices[it[1]])
		if pr and (not nbPrice or pr < nbPrice) then nbName, nbPrice = it[2], pr end
	end
	SOUND.goalLabel.Text = (nextRank
		and ("Next rank: " .. nextRank.name .. " at " .. nextRank.jobs
			.. " jobs (" .. tostring(state.jobsDone or 0) .. " done)")
		or "Top rank - chase 95%+ tips and bag streaks")
		.. (nbPrice and ("\nNext buy: " .. nbName .. " " .. fmt(nbPrice)
			.. (coins >= nbPrice and " - READY in SHOP"
				or " - need " .. fmt(nbPrice - coins) .. " more")) or "\nShop maxed - Leaf Legend gear")
	SOUND.play(state.location == "site" and "ambientSite" or "ambientHub")
	SOUND.stop(state.location == "site" and "ambientHub" or "ambientSite")
	local xp, xpNext = state.xp or 0, state.xpNext or 0
	xpText.Text = fmt(xp) .. " / " .. fmt(xpNext) .. " XP"
	setBar(xpFill, xpNext > 0 and (xp / xpNext) or 1)

	local tank, tankMax = state.tank or 0, state.tankMax or 0
	local tankFrac = tankMax > 0 and clamp(tank / tankMax, 0, 1) or 0
	-- Percent too: on a 30-min property "how many refills left" is
	-- the question, and a bare fraction of a big tank hides it.
	tankText.Text = fmt(tank) .. " / " .. fmt(tankMax)
		.. (tankMax > 0 and ("  " .. math.floor(tankFrac * 100 + 0.5) .. "%") or "")
	setBar(tankFill, tankFrac)
	for i, pip in ipairs(SOUND.tankPips or {}) do
		pip.BackgroundColor3 = tankFrac >= i / 5 and COL.amber or COL.panelLight
		pip.BackgroundTransparency = tankFrac >= i / 5 and 0 or 0.55
	end
	if tank <= 0 and tankMax > 0 then
		tankHint.Text = "OUT OF FUEL -- fuel can / truck!"
		tankHint.TextColor3 = COL.red
		tankFill.BackgroundColor3 = COL.red
	elseif tankFrac < 0.2 then
		tankHint.Text = "Low fuel -- plan a refill stop"
		tankHint.TextColor3 = COL.amber
		tankFill.BackgroundColor3 = COL.amber
	elseif tankFrac < 0.4 then
		tankHint.Text = "Under half -- refill when passing"
		tankHint.TextColor3 = COL.muted
		tankFill.BackgroundColor3 = state.rakeOn and COL.rake or COL.water
	else
		tankHint.Text = ""
		tankFill.BackgroundColor3 = state.rakeOn and COL.rake or COL.water
	end

	-- Job card + objective
	local job = state.job
	local equipped = wandEquipped()
	local zones = refreshJobCardExtras(job)
	if job then
		local pct = clamp(tonumber(job.pct) or 0, 0, 100)
		local finishPct = finishPctOf(job)
		local quick = tierOf(job) == "quick"
		jobName.Text = tostring(job.name or "Job")
		local tierBits = { quick and "QUICK JOB" or "BIG PROJECT" }
		local tierEst = fmtMinutes(job.estMinutes)
		if tierEst then table.insert(tierBits, tierEst) end
		table.insert(tierBits, "finish " .. finishPct .. "%+")
		jobTier.Text = table.concat(tierBits, "  ·  ")
		jobTier.TextColor3 = quick and COL.teal or COL.gold
		jobPct.Text = string.format("%.1f%%", pct) -- exact: %.0f showed 90% below a 90 gate
		jobPct.TextColor3 = pct >= 100 and COL.green or (pct >= finishPct and COL.gold or COL.cyan)
		setBar(jobFill, pct / 100)
		local dirtStr = ""
		if job.leafLeft ~= nil and job.leafTotal ~= nil then
			dirtStr = "Leaves left: " .. fmt(job.leafLeft) .. " / " .. fmt(job.leafTotal)
		elseif job.leafLeft ~= nil then
			dirtStr = "Leaves left: " .. fmt(job.leafLeft)
		end
		-- estPay = what finishing right now would pay (if sent);
		-- pay = the 100% figure. Show both so quitting early on a
		-- long property is an informed call, not a guess.
		local payStr
		if tonumber(job.estPay) ~= nil and pct < 100 then
			payStr = "Pay now ~" .. fmt(job.estPay) .. "  ·  100%: " .. fmt(job.pay or 0) .. " coins"
		else
			payStr = "Pay at 100%: " .. fmt(job.pay or 0) .. " coins"
		end
		local pileStr = ""
		if job.piled ~= nil or job.bagged ~= nil then
			pileStr = string.format("\nPile on tarp: %s  ·  Bagged: %s",
				fmt(job.piled or 0), fmt(job.bagged or 0))
			if (job.piled or 0) > 60 then pileStr ..= "  (bag it!)" end
		end
		jobDetail.Text = payStr .. (dirtStr ~= "" and ("\n" .. dirtStr) or "") .. pileStr
		if pct >= finishPct then
			finishBtn.BackgroundColor3 = Color3.fromRGB(25, 150, 80)
			finishBtn.Text = pct >= 100 and "FINISH JOB -- FULL PAY!" or "FINISH JOB"
		else
			finishBtn.BackgroundColor3 = COL.grey
			finishBtn.Text = "FINISH JOB (" .. finishPct .. "%+)"
		end
	else
		jobName.Text = atSite() and "Job done" or "No active job"
		jobTier.Text = atSite() and "ON YOUR SITE"
			or "AT THE HUB  ·  QUICK ~5 min  ·  BIG ~35 min"
		jobTier.TextColor3 = COL.muted
		jobPct.Text = "--%"
		jobPct.TextColor3 = COL.muted
		setBar(jobFill, 0)
		jobDetail.Text = atSite()
			and "Head back to the hub for the\nshop and the next job."
			or "Quick jobs ~5 min, big projects ~35 min.\nOpen TAKE A JOB -- we send you to your site."
		finishBtn.BackgroundColor3 = COL.grey
		finishBtn.Text = "FINISH JOB"
	end
	-- Shop button reads greyed on site (still opens to browse;
	-- buying is hub-only, enforced server-side too).
	jobsBtn.Text = (not atSite() and state and (state.jobsDone or 0) > 0) and "NEXT JOB \u{25B8}" or "TAKE A JOB" -- sweepA
	shopBtn.BackgroundColor3 = atSite() and Color3.fromRGB(70, 62, 48)
		or Color3.fromRGB(140, 90, 20)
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
		objective.Text = "Connecting..."
	elseif not equipped and wandInBackpack() then
		objective.Text = "Equip your leaf blower (tool slot / number key for tools)"
	elseif not job and state.bigQueuePos then
		objective.Text = string.format(
			"BIG sites busy (%d/%d) -- you are #%d in line, you will travel "
				.. "automatically. QUICK jobs open now (taking one leaves the line)",
			state.bigSitesActive or 0, state.maxConcurrentBigSites or 8,
			state.bigQueuePos)
	elseif not job and atSite() then
		objective.Text = "Job done -- Return to hub (button, right)"
	elseif not job and (function() for _, j in ipairs(state.jobs or {}) do
			if (savedPctOf(j) or 0) > 0 then return j end end return nil end)() then
		objective.Text = "RESUME: a job is saved part-done -- TAKE A JOB shows its % and jumps you back in"
	elseif not job and (state.jobsDone or 0) == 0 and state.tiers
		and (state.tiers.tank or 0) == 0 and (state.coins or 0) >= 300 then
		-- starter grant first buy (Tank 300) -- was hidden behind the
		-- seenIntro job-first branch, contradicting READY next-buy HUD
		objective.Text = "START: SHOP Tank (300 starter coins), then TAKE A JOB - QUICK job (~5 min)"
	elseif not job and (state.jobsDone or 0) == 0 and not state.seenIntro then
		objective.Text = "START: open TAKE A JOB, take a QUICK job (~5 min) -- first finish pays a +150 bonus"
	elseif not job and (function() -- honest afford check: cheapest next price, not a fixed 300
			local best = nil
			for _, price in pairs(state.prices or {}) do
				local n = tonumber(price)
				if n and (not best or n < best) then best = n end
			end
			return best ~= nil and (state.coins or 0) >= best
		end)() then
		objective.Text = "At the hub -- you can afford gear at the SHOP, then TAKE A JOB for the next site"
	elseif not job then
		objective.Text = "At the hub -- TAKE A JOB for a site, SHOP for gear, truck is a parked display"
	elseif atHub() then
		objective.Text = "Progress saved -- TAKE A JOB to return to your site"
	elseif tank <= 0 and tankMax > 0 then
		objective.Text = "Out of fuel -- fuel can / truck (rake still works, 6)"
	elseif (tonumber(job.pct) or 0) >= 100 then
		objective.Text = "100% cleared! Bag any pile, then FINISH JOB"
	elseif (tonumber(job.pct) or 0) >= 85 and worstZone then
		objective.Text = "Last spots glow -- weakest: "
			.. worstZone .. " " .. string.format("%.1f%%", worstPct)
	elseif (tonumber(job.pct) or 0) >= finishPctOf(job) then
		objective.Text = "Cleared enough to finish -- bag piles first, or keep herding"
	elseif (tonumber(job.piled) or 0) > 60 then
		objective.Text = "Big pile on the tarp -- bag it (hold E) before a gust takes it!"
	else
		objective.Text = "Herd leaves toward a tarp, then bag the pile (E)"
	end

	-- Nozzle bar
	for _, def in ipairs(NOZZLES) do
		local b = nozzleButtons[def.id]
		local owned = nozzleOwned(def)
		local selected = state.nozzle == def.id
		if selected then
			b.BackgroundColor3 = Color3.fromRGB(15, 120, 190)
			b.TextColor3 = COL.text
			b.Text = def.key .. "  " .. def.name .. "\n" .. def.blurb
		elseif owned then
			b.BackgroundColor3 = COL.panelLight
			b.TextColor3 = COL.text
			b.Text = def.key .. "  " .. def.name .. "\n" .. def.blurb
		else
			b.BackgroundColor3 = Color3.fromRGB(35, 45, 58)
			b.TextColor3 = COL.grey
			b.Text = def.key .. "  " .. def.name .. "\nLOCKED"
		end
	end
	foamBtn.Visible = state.owned and state.owned.rake == true
	foamBtn.Text = state.rakeOn and "6 RAKE\nOUT" or "6 RAKE\nOFF"
	foamBtn.BackgroundColor3 = state.rakeOn and Color3.fromRGB(226, 150, 70) or COL.panelLight
	foamBtn.TextColor3 = state.rakeOn and COL.dark or COL.text

	maybeCompletionBanner()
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
	local parts = { tostring(state.level), tostring(state.location), tostring(state.jobsDone),
		state.job and tostring(state.job.id) or "-",
		state.job and tostring(math.floor(tonumber(state.job.pct) or 0)) or "-" }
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
			tostring(savedPctOf(j)),
		}, ":"))
	end
	local sig = table.concat(parts, "|")
	if sig == jobsSignature then return end
	jobsSignature = sig
	clearList(jobsList)

	if not state.jobs or #state.jobs == 0 then
		local l = label(jobsList, remotesReady and "No jobs listed yet -- check back in a moment."
			or "Waiting for server...", UDim2.fromOffset(520, 44), nil, 16, COL.muted)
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
		{ tier = "quick", title = "QUICK JOBS  (~5 min)",
			sub = "short jobs, your own site",
			bg = Color3.fromRGB(10, 62, 72), accent = COL.teal, jobs = {} },
		{ tier = "big", title = "BIG PROJECTS  (~35 min)",
			sub = "whole properties, big payouts",
			bg = Color3.fromRGB(52, 62, 16), accent = COL.gold, jobs = {} },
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

	local order = 0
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
				local startHere = (state.jobsDone or 0) == 0 and quick
					and not locked and not savedPct
				local title = label(row, (startHere and "START HERE: " or "")
					.. tostring(job.name or ("Job " .. tostring(job.id))),
					UDim2.fromOffset(350, 30), UDim2.fromOffset(14, 4), 19,
					locked and COL.grey or (startHere and COL.green or COL.text))
				title.ZIndex = 12
				-- Scale line: tier tag + size + time + pay, legible
				-- before committing. All newer fields guarded.
				local scaleBits = { quick and "QUICK" or "BIG" }
				if job.sizeLabel ~= nil and tostring(job.sizeLabel) ~= "" then
					table.insert(scaleBits, tostring(job.sizeLabel))
				end
				local estStr = fmtMinutes(job.estMinutes)
				if estStr then table.insert(scaleBits, estStr) end
				table.insert(scaleBits, fmt(job.pay or 0) .. " coins")
				local sub = label(row, table.concat(scaleBits, "   ·   "),
					UDim2.fromOffset(356, 26), UDim2.fromOffset(14, 34), 14,
					locked and COL.grey or section.accent)
				sub.ZIndex = 12
				local gateBits = {}
				if locked then
					table.insert(gateBits, "LOCKED Lv " .. tostring(job.level or 1))
				else
					table.insert(gateBits, "Lv " .. tostring(job.level or 1) .. "+")
				end
				local mins, pay = tonumber(job.estMinutes), tonumber(job.pay)
				if mins and mins > 0 and pay and pay > 0 then
					table.insert(gateBits, "~" .. fmt(pay / mins) .. " coins/min")
				end
				table.insert(gateBits, "finish " .. finishPctOf(job) .. "%+")
				if savedPct ~= nil and savedPct > 0 and not (active and atSite()) then
					table.insert(gateBits, "saved " .. savedPct .. "% -- resume")
				elseif active then
					table.insert(gateBits, atSite() and "on site" or "active")
				elseif taken then
					table.insert(gateBits, "taken")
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
					takeText = "RESUME SITE\n" .. savedPct .. "% saved"
				else
					takeText = "GO TO\nJOB SITE"
				end
				local take = button(row, takeText,
					UDim2.fromOffset(132, 56), UDim2.fromOffset(378, 16),
					unavailable and COL.grey or Color3.fromRGB(20, 130, 85), 15)
				take.ZIndex = 12
				local jobId = job.id
				connect(take, "MouseButton1Click", function()
					if locked then
						showToast("Reach level " .. tostring(job.level or "?") .. " to take that job.")
					elseif active and not pausedHere then
						showToast("You are already on that site -- go blow it.")
					elseif taken then
						showToast("Someone else is on that job -- pick another.")
					elseif cooling then
						showToast("That property is resetting -- ready soon.")
					else
						fire("TakeJob", jobId)
						closePanels()
					end
				end)
			end
		end
	end
end

function rebuildShop()
	local parts = { tostring(state.coins), tostring(state.location) }
	for _, item in ipairs(SHOP_ITEMS) do
		table.insert(parts, item.id .. "=" .. tostring(priceOf(item.id))
			.. ":" .. tostring(item.ownedKey and state.owned[item.ownedKey])
			.. ":" .. tostring(item.tierKey and state.tiers[item.tierKey]))
	end
	local sig = table.concat(parts, "|")
	if sig == shopSignature then return end
	shopSignature = sig
	clearList(shopList)
	-- Hub-only shop: on site the panel is a catalogue, not a till.
	shopHint.Text = atSite()
		and "Shop is back at the hub -- return there to buy. Browsing is fine."
		or "The shop is here at the hub -- walk in to buy. On a job site you can look, but buying waits until you are back."
	shopHint.TextColor3 = atSite() and COL.red or COL.amber

	for i, item in ipairs(SHOP_ITEMS) do
		local price = priceOf(item.id)
		local owned = item.ownedKey and state.owned and state.owned[item.ownedKey] == true
		local tier = item.tierKey and (tonumber(state.tiers[item.tierKey]) or 0) or nil
		local maxed = (item.kind == "tier" and price == nil and tier ~= nil and tier >= 5)
		local afford = price == nil or (state.coins or 0) >= price
		local shopHere = not atSite()

		local row = panelFrame(shopList, UDim2.fromOffset(564, 84), nil)
		row.LayoutOrder = i
		row.BackgroundColor3 = owned and Color3.fromRGB(20, 60, 55) or COL.panelLight

		local titleText = item.name
		if item.kind == "tier" then
			local pips = ""
			for t = 1, 5 do
				pips = pips .. (t <= tier and "●" or "○")
			end
			titleText = titleText .. "   " .. pips .. "  (tier " .. tier
				.. (maxed and ", MAX" or " -> " .. (tier + 1)) .. ")"
		end
		local title = label(row, titleText .. ((price and afford and not owned and not maxed)
				and "  - YOU CAN AFFORD THIS" or ""),
			UDim2.fromOffset(390, 28), UDim2.fromOffset(14, 4), 18,
			(price and afford and not owned and not maxed) and COL.green or COL.text)
		title.ZIndex = 12
		local sub = label(row, item.effect, UDim2.fromOffset(390, 44), UDim2.fromOffset(14, 32), 13, COL.muted)
		sub.TextYAlignment = Enum.TextYAlignment.Top
		sub.ZIndex = 12

		local buyText, buyColor
		if owned then
			buyText, buyColor = "OWNED", COL.grey
		elseif maxed then
			buyText, buyColor = "MAXED", COL.grey
		elseif not shopHere and price ~= nil then
			buyText = fmt(price) .. " coins\nat the hub"
			buyColor = COL.grey
		elseif price ~= nil then
			buyText = "BUY\n" .. fmt(price) .. " coins"
			buyColor = afford and Color3.fromRGB(160, 110, 20) or Color3.fromRGB(110, 55, 55)
		else
			buyText = shopHere and "BUY" or "AT THE HUB"
			buyColor = shopHere and Color3.fromRGB(160, 110, 20) or COL.grey
		end
		local buy = button(row, buyText, UDim2.fromOffset(132, 58), UDim2.fromOffset(418, 13), buyColor, 15)
		buy.ZIndex = 12
		local itemId = item.id
		connect(buy, "MouseButton1Click", function()
			if atSite() and not owned and not maxed then
				showToast("Shop is back at the hub -- Return to hub to buy.")
			elseif owned then
				showToast("Already owned.")
			elseif maxed then
				showToast("Already at max tier.")
			elseif price ~= nil and (state.coins or 0) < price then
				showToast("Not enough coins -- finish more jobs.")
			else
				-- Server checks shop proximity; its Toast explains a refusal.
				fire("BuyUpgrade", itemId)
			end
		end)
	end
end

-- Settings rows --------------------------------------------------------
local settingsButtons = {}
SOUND.settingsButtons = settingsButtons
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
		state.settings[key] = not state.settings[key]
		b.Text = state.settings[key] and "ON" or "OFF"
		b.BackgroundColor3 = state.settings[key] and Color3.fromRGB(20, 130, 85) or COL.grey
		if SOUND.sendPrefs then SOUND.sendPrefs(true) end -- persisted server-side
	end)
	b.BackgroundColor3 = Color3.fromRGB(20, 130, 85)
end
settingsRow(1, "Leaf particles", "particles")
settingsRow(2, "Camera shake", "shake")
-- sound volume slider + mute (persisted via SetSoundPrefs)
;(function() -- IIFE: do-block locals held main-chunk registers (200 limit)
	local row = panelFrame(settingsList, UDim2.fromOffset(384, 88), nil)
	row.LayoutOrder = 3
	row.BackgroundColor3 = COL.panelLight
	SOUND.volLabel = label(row, "Sound volume 70%", UDim2.fromOffset(300, 28),
		UDim2.fromOffset(14, 6), 17, COL.text)
	SOUND.volLabel.ZIndex = 12
	local minus = button(row, "-", UDim2.fromOffset(44, 44), UDim2.fromOffset(10, 38), COL.panel, 20)
	minus.ZIndex = 12
	local track = button(row, "", UDim2.fromOffset(238, 26), UDim2.fromOffset(62, 47), COL.panel, 14)
	track.ZIndex = 12
	SOUND.volTrack = track
	SOUND.volFill = make("Frame", { BackgroundColor3 = COL.cyan, BorderSizePixel = 0,
		Size = UDim2.fromScale(0.7, 1), ZIndex = 13 }, track)
	corner(SOUND.volFill, 13)
	local plus = button(row, "+", UDim2.fromOffset(44, 44), UDim2.fromOffset(304, 38), COL.panel, 20)
	plus.ZIndex = 12
	local function refresh()
		SOUND.volFill.Size = UDim2.fromScale(SOUND.vol, 1)
		SOUND.volLabel.Text = "Sound volume " .. math.floor(SOUND.vol * 100 + 0.5) .. "%"
			.. (SOUND.mute and "  (muted)" or "")
		if SOUND.muteBtn then
			SOUND.muteBtn.Text = SOUND.mute and "ON" or "OFF"
			SOUND.muteBtn.BackgroundColor3 = SOUND.mute
				and Color3.fromRGB(150, 60, 52) or COL.grey
		end
	end
	SOUND.refreshUI = refresh
	local function send(force)
		if not force and os.clock() - SOUND.lastSend < 0.3 then return end
		SOUND.lastSend = os.clock()
		fire("SetSoundPrefs", SOUND.vol, SOUND.mute,
			state.settings.particles, state.settings.shake,
			state.seenIntro == true, SOUND.detailLevel, SOUND.a11y)
	end
	SOUND.sendPrefs = send
	local function setVol(v, doSend)
		SOUND.vol = clamp(v, 0, 1)
		if SOUND.vol > 0 then SOUND.mute = false end
		refresh()
		if doSend ~= false then send() end
	end
	SOUND.setVol = setVol
	connect(minus, "MouseButton1Click", function() setVol(SOUND.vol - 0.1) SOUND.play("uiClick") end)
	connect(plus, "MouseButton1Click", function() setVol(SOUND.vol + 0.1) SOUND.play("uiClick") end)
	connect(track, "InputBegan", function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			SOUND.dragging = true
		end
	end)
	refresh()
end)()
;(function()
	local row = panelFrame(settingsList, UDim2.fromOffset(384, 64), nil)
	row.LayoutOrder = 4
	row.BackgroundColor3 = COL.panelLight
	local t = label(row, "Mute all sound", UDim2.fromOffset(240, 64), UDim2.fromOffset(14, 0), 17, COL.text)
	t.ZIndex = 12
	local b = button(row, "OFF", UDim2.fromOffset(96, 44), UDim2.fromOffset(272, 10), COL.grey, 16)
	b.ZIndex = 12
	SOUND.muteBtn = b
	connect(b, "MouseButton1Click", function()
		SOUND.mute = not SOUND.mute
		if SOUND.refreshUI then SOUND.refreshUI() end
		if SOUND.sendPrefs then SOUND.sendPrefs() end
		SOUND.play("uiClick")
	end)
end)()
;(function() -- wave 4 detail LOD setting (persisted server-side)
	local row = panelFrame(settingsList, UDim2.fromOffset(384, 64), nil)
	row.LayoutOrder = 5
	row.BackgroundColor3 = COL.panelLight
	local t = label(row, "Detail distance", UDim2.fromOffset(240, 64),
		UDim2.fromOffset(14, 0), 17, COL.text)
	t.ZIndex = 12
	local b = button(row, "HIGH", UDim2.fromOffset(116, 44),
		UDim2.fromOffset(252, 10), COL.panel, 15)
	b.ZIndex = 12
	SOUND.detailBtn = b
	function SOUND.refreshDetail()
		b.Text = SOUND.detailLevel == "balanced" and "BALANCED" or "HIGH"
		b.BackgroundColor3 = SOUND.detailLevel == "balanced"
			and Color3.fromRGB(20, 130, 85) or COL.grey
	end
	connect(b, "MouseButton1Click", function()
		SOUND.detailLevel = SOUND.detailLevel == "balanced"
			and "high" or "balanced"
		SOUND.refreshDetail()
		if SOUND.sendPrefs then SOUND.sendPrefs(true) end
		pcall(SOUND.sweepDetail)
		SOUND.play("uiClick")
	end)
	SOUND.refreshDetail()
end)()
local settingsNote = label(settingsList,
	"Left mouse hold: blow / rake-pull. Keys: 1-5 nozzle, 6 rake, J jobs, B shop, H return to hub, hold E prompts, "
		.. "Shift sprint. Hold mouse / BLOW to herd leaves to a tarp.\n\n"
		.. "Hub + private sites: you start at the hub (shop + job "
		.. "tab). Picking a job sends you to your own site -- nobody "
		.. "else's leaf, nobody waiting on you. Return to hub any time; "
		.. "progress is saved and TAKE A JOB shows your % to resume.\n\n"
		.. "TAKE A JOB mixes QUICK JOBS (~5 min) and BIG PROJECTS "
		.. "(~35 min); each job's finish % is on its row and card, 100% "
		.. "pays full. Zones check off at 95%; a gold banner is a bonus "
		.. "request. The SHOP only works at the hub. E / tap on site: "
		.. "tarps (bag piles), gates, furniture, ladders, fuel cans.",
	UDim2.fromOffset(384, 220), nil, 14, COL.muted)
settingsNote.LayoutOrder = 5
settingsNote.TextYAlignment = Enum.TextYAlignment.Top

connect(jobsBtn, "MouseButton1Click", function() SOUND.play("uiOpen") rebuildJobs() showPanel(jobsPanel) end)
connect(shopBtn, "MouseButton1Click", function() SOUND.play("uiOpen") rebuildShop() showPanel(shopPanel) end)
connect(settingsBtn, "MouseButton1Click", function() SOUND.play("uiOpen") showPanel(settingsPanel) end)
connect(jobsClose, "MouseButton1Click", closePanels)
connect(shopClose, "MouseButton1Click", closePanels)
connect(settingsClose, "MouseButton1Click", closePanels)

local finishCooldownUntil = 0
connect(finishBtn, "MouseButton1Click", function()
	local job = state.job
	if not job then
		showToast("No active job -- take one from TAKE A JOB.")
		return
	end
	local pct = tonumber(job.pct) or 0
	local finishPct = finishPctOf(job)
	if pct < finishPct then
		showToast(string.format("Keep blowing -- finish unlocks at %d%% (now %.1f%%).", finishPct, pct))
		return
	end
	if os.clock() < finishCooldownUntil then return end
	finishCooldownUntil = os.clock() + 2
	fire("FinishJob")
end)

-- Return to hub (button + H key). Cooldown so a double-tap can't
-- fire LeaveJob twice while the server is moving us.
local leaveCooldownUntil = 0
local function requestLeave()
	if atHub() then
		showToast("You are already at the hub.")
		return
	end
	if os.clock() < leaveCooldownUntil then return end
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
	if state.owned and state.owned.rake then
		fire("ToggleRake")
	end
end)

----------------------------------------------------------------------
-- Blow FX: a readable stream (translucent cylinder) + particle cone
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

local function makeEmitter(parent, rate, spread)
	local e = make("ParticleEmitter", {
		Rate = rate,
		Enabled = false,
		Lifetime = NumberRange.new(0.25, 0.4),
		Speed = NumberRange.new(30, 40),
		SpreadAngle = Vector2.new(spread, spread),
		EmissionDirection = Enum.NormalId.Front,
		LightEmission = 0.35,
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
			ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 245, 255)),
		}),
	}, parent)
	return e
end

-- One reusable stream rig (beam + emitter + splash). Local player gets
-- one; other players share a small pool driven by BlowFX.
local function makeStreamRig()
	local beam = fxPart("StreamBeam")
	beam.Shape = Enum.PartType.Cylinder
	beam.Material = Enum.Material.SmoothPlastic
	beam.Color = COL.water
	beam.Transparency = 0.55
	local emitterPart = fxPart("StreamEmitter")
	local emitter = makeEmitter(emitterPart, 190, 14)
	local splashPart = fxPart("Splash")
	local splash = makeEmitter(splashPart, 0, 55)
	splash.Speed = NumberRange.new(4, 10)
	splash.Lifetime = NumberRange.new(0.25, 0.55)
	splash.Acceleration = Vector3.new(0, -28, 0)
	splash.EmissionDirection = Enum.NormalId.Top
	splash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 0.4),
	})
	return {
		beam = beam, emitterPart = emitterPart, emitter = emitter,
		splashPart = splashPart, splash = splash,
		active = false, expires = 0, target = nil, owner = nil, nozzleId = "fan",
	}
end

local localRig = makeStreamRig()
local otherRigs = {}
for _ = 1, 8 do
	table.insert(otherRigs, makeStreamRig())
end

local function hideRig(rig)
	rig.active = false
	rig.beam.Transparency = 1
	rig.emitter.Enabled = false
end

local function drawRig(rig, fromPos, toPos, nozzleId, rake, sputter)
	local def = nozzleDef(nozzleId)
	local delta = toPos - fromPos
	local dist = delta.Magnitude
	if dist < 0.1 then
		hideRig(rig)
		return
	end
	rig.active = true
	-- Beam: cylinder axis is X, so lookAt then roll 90 degrees.
	local mid = fromPos + delta * 0.5
	local thick = def.thickness * (rake and 1.35 or 1)
	rig.beam.Size = Vector3.new(dist, thick, thick)
	rig.beam.CFrame = CFrame.lookAt(mid, toPos) * CFrame.Angles(0, math.rad(90), 0)
	rig.beam.Color = rake and COL.rake or COL.water
	rig.beam.Transparency = sputter and 0.92 or 0.82 -- wind cone: barely-there air, leaves do the talking

	rig.emitterPart.CFrame = CFrame.lookAt(fromPos, toPos)
	rig.emitter.Rate = sputter and 25 or def.rate
	rig.emitter.SpreadAngle = Vector2.new(def.spread, def.spread)
	local speed = clamp(dist * 2.6, 25, 110)
	rig.emitter.Speed = NumberRange.new(speed * 0.85, speed * 1.1)
	local life = clamp(dist / speed, 0.12, 0.6)
	rig.emitter.Lifetime = NumberRange.new(life * 0.8, life * 1.05)
	rig.emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, rake and COL.rake or COL.water),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(225, 246, 255)),
	})
	rig.emitter.Enabled = state.settings.particles

	rig.splashPart.Position = toPos
	if state.settings.particles and not sputter then
		-- impact burst is LEAVES, not water: orange/red/gold flecks
		rig.splash.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(220, 130, 44)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(188, 72, 34)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 176, 72)),
		})
		pcall(function() rig.splash:Emit(rake and 4 or 9) end)
	end
end

-- Nozzle tip for any character: Tool > Handle > Nozzle/Tip/Muzzle
-- attachment, else Handle front, else in front of the root part.
local function nozzleTip(character)
	if not character then return nil end
	local tool = nil
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then tool = child break end
	end
	if tool then
		local handle = tool:FindFirstChild("Handle")
		if handle then
			for _, name in ipairs({ "Nozzle", "Tip", "Muzzle", "Barrel" }) do
				local att = handle:FindFirstChild(name, true)
				if att and att:IsA("Attachment") then
					return att.WorldPosition
				end
			end
			local cf = handle.CFrame
			return cf.Position + cf.LookVector * 1.4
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

-- Other players' blow (server relays via BlowFX).
function onOtherBlow(otherPlayer, hitPos, nozzleId)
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
-- LEAF FX: fluttering leaf quads kicked up by the cone (tumble, swirl
-- in the vortex, settle), ambient falling leaves around the camera,
-- gust bursts. Pooled thin parts, client-local, no assets.
----------------------------------------------------------------------
local LEAFFX = { colors = {
	Color3.fromRGB(220, 130, 44), Color3.fromRGB(188, 72, 34),
	Color3.fromRGB(232, 176, 72), Color3.fromRGB(168, 84, 36),
	Color3.fromRGB(204, 104, 40),
}, flutter = {}, ambient = {}, cursor = 1, rng = Random.new(777) }
local function makeLeafQuad(pool) -- uses LEAFFX table (200-local limit)
	local part = fxPart("LeafQuad")
	part.Size = Vector3.new(0.55, 0.04, 0.4)
	part.Material = Enum.Material.Ground
	part.Color = LEAFFX.colors[math.floor(LEAFFX.rng:NextNumber(1, 5.99))]
	part.Transparency = 1
	local q = { part = part, pos = Vector3.new(0, -50, 0), vel = Vector3.zero,
		spin = Vector3.zero, rot = Vector3.zero, life = 0, phase = LEAFFX.rng:NextNumber(0, 6.28) }
	table.insert(pool, q)
	return q
end
for _ = 1, 56 do makeLeafQuad(LEAFFX.flutter) end
for _ = 1, 32 do makeLeafQuad(LEAFFX.ambient) end -- FX cap trim
function LEAFFX.spawn(origin, dir, count, power)
	if not state.settings.particles then return end
	for _ = 1, count do
		local q = LEAFFX.flutter[LEAFFX.cursor]
		LEAFFX.cursor = LEAFFX.cursor % #LEAFFX.flutter + 1
		q.pos = origin + Vector3.new(LEAFFX.rng:NextNumber(-1.6, 1.6), LEAFFX.rng:NextNumber(0.1, 0.9),
			LEAFFX.rng:NextNumber(-1.6, 1.6))
		-- kicked along the cone, up in the vortex, sideways swirl
		local side = Vector3.new(-dir.Z, 0, dir.X)
		q.vel = dir * LEAFFX.rng:NextNumber(6, 13) * (power or 1)
			+ Vector3.new(0, LEAFFX.rng:NextNumber(3.5, 8), 0)
			+ side * LEAFFX.rng:NextNumber(-4.5, 4.5)
		q.spin = Vector3.new(LEAFFX.rng:NextNumber(-9, 9), LEAFFX.rng:NextNumber(-7, 7), LEAFFX.rng:NextNumber(-9, 9))
		q.life = LEAFFX.rng:NextNumber(0.9, 1.9)
		q.part.Transparency = 0
	end
end
onLeafGust = function(dx, dz, warn)
	local cam = workspace.CurrentCamera
	if not cam then return end
	local origin = cam.CFrame.Position + cam.CFrame.LookVector * 14
	-- warn = stirring leaves telegraph; gust = full burst
	LEAFFX.spawn(origin, Vector3.new(dx, 0, dz), warn and 9 or 26,
		warn and 0.55 or 1.5)
end
-- bagging satisfaction: leaf burst at the nearest tarp
SOUND.onBag = function()
	local tarps = state.job and state.job.tarps
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if type(tarps) ~= "table" or not root then return end
	local best, bestD = nil, math.huge
	for _, t in ipairs(tarps) do
		local dx, dz = t.x - root.Position.X, t.z - root.Position.Z
		local d2 = dx * dx + dz * dz
		if d2 < bestD then best, bestD = t, d2 end
	end
	if best then
		LEAFFX.spawn(Vector3.new(best.x, 1.6, best.z),
			Vector3.new(0, 0.4, -1).Unit, 18, 0.8)
	end
end
function LEAFFX.update(dt, blowingNow, hitPos, tipPos)
	-- flutter physics: drag, gravity, tumble, swirl wobble, settle+fade
	for _, q in ipairs(LEAFFX.flutter) do
		if q.life > 0 then
			q.life -= dt
			q.vel = q.vel * math.max(0, 1 - dt * 1.6)
				+ Vector3.new(math.sin(os.clock() * 7 + q.phase) * 6 * dt,
					-13 * dt, math.cos(os.clock() * 6 + q.phase) * 6 * dt)
			q.pos += q.vel * dt
			if q.pos.Y < 0.25 then q.pos = Vector3.new(q.pos.X, 0.25, q.pos.Z) end
			q.rot += q.spin * dt
			q.part.CFrame = CFrame.new(q.pos)
				* CFrame.Angles(q.rot.X, q.rot.Y, q.rot.Z)
			q.part.Transparency = q.life < 0.35 and (1 - q.life / 0.35) or 0
			if q.life <= 0 then q.part.Transparency = 1 end
		end
	end
	if blowingNow and hitPos and tipPos and not state.rakeOn then
		local dir = hitPos - tipPos
		if dir.Magnitude > 0.1 then
			LEAFFX.spawn(hitPos, Vector3.new(dir.X, 0, dir.Z).Unit,
				state.nozzle == "vacuum" and 1 or 3,
				state.nozzle == "turbo" and 1.35 or 1)
		end
	end
	-- ambient falling leaves drifting around the camera (autumn air)
	local cam = workspace.CurrentCamera
	if cam and state.settings.particles and not SOUND.a11y.reduceMotion then
		for qi, q in ipairs(LEAFFX.ambient) do
			-- weather wind: more/faster ambient leaves (visual only)
			if qi > #LEAFFX.ambient * (0.45 + SOUND.weatherIntensity * 0.55)
				and q.life > 0 then
				q.part.Transparency = 1
			end
			if q.life <= 0 then
				local c = cam.CFrame.Position
				q.pos = c + Vector3.new(LEAFFX.rng:NextNumber(-46, 46),
					LEAFFX.rng:NextNumber(9, 22), LEAFFX.rng:NextNumber(-46, 46))
				q.vel = Vector3.new(LEAFFX.rng:NextNumber(-1.6, 0.4) * (1 + SOUND.weatherIntensity * 1.6), LEAFFX.rng:NextNumber(-2.6, -1.5),
					LEAFFX.rng:NextNumber(-0.8, 0.8))
				q.spin = Vector3.new(LEAFFX.rng:NextNumber(-3, 3), LEAFFX.rng:NextNumber(-2, 2), LEAFFX.rng:NextNumber(-3, 3))
				q.life = LEAFFX.rng:NextNumber(6, 11)
				q.part.Transparency = 0.08
			else
				q.life -= dt
				local sway = math.sin(os.clock() * 1.7 + q.phase) * 1.5
				q.pos += (q.vel + Vector3.new(sway * dt * 2, 0, sway * dt)) * dt
				q.rot += q.spin * dt
				q.part.CFrame = CFrame.new(q.pos)
					* CFrame.Angles(q.rot.X, q.rot.Y, q.rot.Z)
				if q.pos.Y < cam.CFrame.Position.Y - 14 then q.life = 0 end
			end
		end
	end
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
-- surface was hit. Touch blowing aims center-screen.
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

	local hitPos, didHit = nil, false
	if rayParams and workspace.Raycast then
		local filter = { fxFolder }
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Character then table.insert(filter, p.Character) end
		end
		-- Occlusion pass (trash-click class): NPCs/other characters and
		-- translucent decor in front of the leaves must not shorten the
		-- aim point. Skip them and re-cast; opaque surfaces still stop.
		for _ = 1, 6 do
			rayParams.FilterDescendantsInstances = filter
			local ok2, result = pcall(function()
				return workspace:Raycast(origin, direction * MAX_RANGE, rayParams)
			end)
			if not (ok2 and result and result.Position) then break end
			local inst = result.Instance
			local skip = false
			if inst then
				if inst.Transparency and inst.Transparency > 0.35 then skip = true end
				local anc = inst.Parent
				while anc and not skip do
					if anc:FindFirstChildOfClass("Humanoid") then skip = true end
					anc = anc.Parent
				end
			end
			if not skip then
				hitPos, didHit = result.Position, true
				break
			end
			table.insert(filter, inst)
		end
	end
	if not hitPos then
		hitPos = origin + direction * MAX_RANGE
	end
	-- Hard clamp regardless of what the ray returned.
	local fromCam = hitPos - origin
	if fromCam.Magnitude > MAX_RANGE then
		hitPos = origin + fromCam.Unit * MAX_RANGE
	end
	return hitPos, didHit
end


----------------------------------------------------------------------
-- v8 DIRT MASKS: pixel leaf, crisp lines, no blocks.
-- Server owns coverage/pay (invisible nodes). This client renders
-- each washable surface as a procedurally generated EditableImage
-- decal (noise blotches, streaks, tire tracks, per-type color) and
-- ERASES alpha along blow strokes with falloff, so a sweep leaves a
-- genuinely crisp clean line. EditableImages do not replicate, so
-- masks are built locally for the site owner from LeafInit data;
-- strokes arrive via LeafStroke. If EditableImage creation fails
-- (published place without Mesh/Image APIs enabled, or client
-- memory budget), fall back to overlapping soft discs (flattened
-- cylinders, heavy overlap, transparency-graded) -- still no squares.
----------------------------------------------------------------------
local AssetService = nil
pcall(function() AssetService = game:GetService("AssetService") end)

local DIRT = { -- leaf coverage palette (autumn)
	dry   = { hp = 16, r = 196, g = 104, b = 34,  alpha = 0.94 },
	drift = { hp = 24, r = 152, g = 62,  b = 30,  alpha = 0.97 },
	wet   = { hp = 42, r = 92,  g = 54,  b = 30,  alpha = 0.98 },
	twig  = { hp = 33, r = 120, g = 82,  b = 44,  alpha = 0.92 },
}
-- alpha removed per tick at stream centre (proof-tuned, mask_proof.py)
local ERASE_RATE = { -- per leaf type {dry, drift, wet, twig}
	fan     = { 0.50, 0.38, 0.06, 0.10 },
	jet     = { 0.62, 0.55, 0.50, 0.44 },
	turbo   = { 0.58, 0.55, 0.24, 0.22 },
	surface = { 0.40, 0.34, 0.03, 0.05 },
	vacuum  = { 0.34, 0.30, 0.16, 0.18 },
	rake    = { 0.42, 0.40, 0.38, 0.44 },
}
local LEAF_ORDER = { "dry", "drift", "wet", "twig" }
-- mirrors server NOZZLES dmg/eff so visual erase matches node death
local SPRAY = { -- mirrors server NOZZLES
	fan     = { dmg = 1.0,  eff = { dry = 1.15, drift = 0.85, wet = 0.35, twig = 0.55 } },
	jet     = { dmg = 1.9,  eff = { dry = 1.0, drift = 0.9, wet = 1.8,  twig = 1.5 } },
	turbo   = { dmg = 1.45, eff = { dry = 1.3, drift = 1.2, wet = 1.1, twig = 1.1 } },
	surface = { dmg = 0.72, eff = { dry = 1.25, drift = 1.0, wet = 0.3, twig = 0.45 } },
	vacuum  = { dmg = 0.62, eff = { dry = 1.1, drift = 0.95, wet = 0.7, twig = 0.8 } },
	rake    = { dmg = 0.85, eff = { dry = 1.1, drift = 1.0, wet = 1.25, twig = 1.4 } },
}
local BASE_DMG = 9 -- server BlowTickDamage

local maskFolder = nil
local maskSurfaces = {} -- array of surface records
local maskJobId = nil
local maskGeneration = 0 -- increments per LeafInit/Clear; stale builds abort
local maskMode = nil -- "image" | "discs"
local pendingStrokes = {} -- strokes arriving before their surface built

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

-- Leaf appearance at surface-local (du, dv) in studs, du in
-- [-w/2,w/2], dv in [-h/2,h/2]. Returns r,g,b,alpha(0..1),typeIndex.
local function dirtAt(def, seed, du, dv)
	local w, h = def.w, def.h
	local blotch = fbm(du + w / 2, dv + h / 2, seed)
	local detail = vnoise(du, dv, 0.42, seed + 103) * 0.6
		+ vnoise(du, dv, 0.16, seed + 109) * 0.4
	local edge = math.max(math.abs(du) / (w / 2 + 0.01), math.abs(dv) / (h / 2 + 0.01))
	local cover = 0.58 * blotch + 0.34 * detail + 0.30
		+ math.max(0, edge - 0.8) * 0.35 -- leaf blanket, drifts at edges/corners
	local streak = 0
	if def.facing ~= "up" then
		-- drip columns: narrow in du, stronger toward the bottom
		local col = vnoise(du, 0, 0.9, seed + 41)
		streak = smoothstep(0.62, 0.9, col) * (0.35 + 0.65 * (0.5 - dv / h))
		cover += streak * 0.28
		-- grime gradient at wall base
		cover += smoothstep(0.25, 0.5, -dv / h) * 0.22
	end
	-- regional type selection (types form patches, not confetti)
	local region = fbm(du * 0.7 + 40, dv * 0.7, seed + 57)
	local roll = math.clamp(region * 0.75 + blotch * 0.25, 0, 0.999)
	local dtype, acc = "dry", 0
	for _, t in ipairs(LEAF_ORDER) do
		acc += def[t] or 0
		if roll <= acc then dtype = t break end
	end
	-- tire-track wet bands on wet-bearing flat surfaces
	if def.facing == "up" and (def.wet or 0) >= 0.25 and w >= 8 then
		local band = math.abs(math.abs(du) - w * 0.24)
		if band < 1.15 then
			local broken = vnoise(du * 0.6, dv, 1.7, seed + 71)
			local track = smoothstep(1.15, 0.4, band)
				* smoothstep(0.32, 0.62, broken)
			if track > 0.3 then
				dtype = "wet"
				cover = math.max(cover, 0.38 + track * 0.42)
			end
		end
	end
	if streak > 0.45 and (def.twig or 0) > 0.12 then dtype = "twig"
	elseif streak > 0.45 and (def.drift or 0) > 0.3 then dtype = "drift" end
	local spec = DIRT[dtype]
	local alpha = smoothstep(0.32, 0.60, cover) * spec.alpha
	if alpha <= 0.004 then return 0, 0, 0, 0, 1 end
	-- speckle + wet/dry variation so it never reads as flat fill
	-- individual-leaf cells (~0.45 stud): per-leaf tint + vein darkening
	-- so coverage reads as thousands of leaves, never flat fill
	local leafCell = hash2(math.floor(du * 3.4), math.floor(dv * 3.4), seed + 83)
	local speck = 0.80 + leafCell * 0.42
	local wet = 0.88 + vnoise(du, dv, 2.2, seed + 97) * 0.3
	local shade = speck * wet * (0.82 + blotch * 0.4)
	local ti = 1
	for i, t in ipairs(LEAF_ORDER) do if t == dtype then ti = i end end
	-- hue wander per leaf: some leaves redder, some more gold
	local hue = hash2(math.floor(du * 3.4) + 31, math.floor(dv * 3.4), seed + 91)
	return math.clamp(spec.r * shade * (0.92 + hue * 0.22), 0, 255),
		math.clamp(spec.g * shade * (0.88 + hue * 0.26), 0, 255),
		math.clamp(spec.b * shade, 0, 255), alpha, ti
end

function clearMasks()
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
	if maskFolder then pcall(function() maskFolder:Destroy() end) maskFolder = nil end
end

local function ensureMaskFolder()
	if maskFolder and maskFolder.Parent then return maskFolder end
	maskFolder = Instance.new("Folder")
	maskFolder.Name = "LeafMasks"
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
	for py = 0, H - 1 do
		local dv = (0.5 - (py + 0.5) / H) * def.h
		for px = 0, W - 1 do
			local du = ((px + 0.5) / W - 0.5) * def.w
			local r, g, b, a, ti = dirtAt(def, seed, du, dv)
			local o = (py * W + px) * 4
			buffer.writeu8(rec.buf, o, math.floor(r))
			buffer.writeu8(rec.buf, o + 1, math.floor(g))
			buffer.writeu8(rec.buf, o + 2, math.floor(b))
			buffer.writeu8(rec.buf, o + 3, math.floor(a * 255))
			buffer.writeu8(rec.typeBuf, py * W + px, ti)
		end
	end
	local okWrite = pcall(function()
		img:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(W, H), rec.buf)
	end)
	if not okWrite then return false end
	local part = Instance.new("Part")
	part.Name = "LeafMask"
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
	local okContent = pcall(function()
		decal.ColorMapContent = Content.fromObject(img)
	end)
	if not okContent then
		-- image exists but cannot display: discs, not invisible leaves
		pcall(function() part:Destroy() end)
		pcall(function() img:Destroy() end)
		rec.img, rec.buf, rec.typeBuf = nil, nil, nil
		return false
	end
	decal.Parent = part
	rec.part = part
	rec.built = true
	return true
end

-- Fallback: overlapping soft discs (only if EditableImage unavailable).
local function buildDiscSurface(rec, seed)
	local def = rec.def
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
				part.Name = "LeafDisc"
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
	rec.built = true
	return true
end

-- Erase (or rake-coat) a disc on one built surface. du/dv = stroke
-- centre in surface studs, radius in studs, strength = per-type
-- erase fraction table (or "rake").
local function strokeSurface(rec, du, dv, radius, strength, rake)
	if not rec.built then return end
	if rec.discs then
		for _, d in ipairs(rec.discs) do
			local dist = math.sqrt((d.du - du) ^ 2 + (d.dv - dv) ^ 2)
			if dist < radius + d.rad then
				local fall = math.clamp(1.18 - (dist / radius) ^ 1.5, 0.12, 1)
				if rake then
					d.part.Color = d.part.Color:Lerp(Color3.fromRGB(204, 112, 36), 0.5 * fall)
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
	if not rec.img or not rec.buf then return end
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
				local fall = math.clamp(1.18 - dist ^ 1.5, 0.12, 1)
				local o = (py * W + px) * 4
				local a = buffer.readu8(rec.buf, o + 3)
				if rake then
					if a > 4 then
						buffer.writeu8(rec.buf, o, math.floor(buffer.readu8(rec.buf, o) + (204 - buffer.readu8(rec.buf, o)) * 0.55 * fall))
						buffer.writeu8(rec.buf, o + 1, math.floor(buffer.readu8(rec.buf, o + 1) + (112 - buffer.readu8(rec.buf, o + 1)) * 0.55 * fall))
						buffer.writeu8(rec.buf, o + 2, math.floor(buffer.readu8(rec.buf, o + 2) + (36 - buffer.readu8(rec.buf, o + 2)) * 0.55 * fall))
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
	if #maskSurfaces == 0 then return end
	local rake = nozzleId == "gust" -- gust repaints; rake erases like a nozzle
	local blow = SPRAY[nozzleId] or SPRAY.fan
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
				-- sweepA: server cuts wet dmg x0.12 beyond 13 studs (non-rake);
				-- visual erase must slow too or wet looks cleared while counted
				local wetFar = false
				if nozzleId ~= "rake" and nozzleId ~= "gust" then
					local ch = player.Character
					local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
					wetFar = hrp ~= nil and (hrp.Position - hitPos).Magnitude > 13
				end
				for i = 1, 4 do
					local r = rates[i] * (pressureMult or 1)
					if nozzleId == "surface" and rec.def.facing ~= "up" then
						r *= 0.3
					end
					if wetFar and i == 3 then r *= 0.12 end -- wet index
					strength[i] = r
				end
				strokeSurface(rec, du, dv, radius, strength, rake)
			end
		end
	end
end

function onLeafInit(data)
	if type(data) ~= "table" or type(data.surfaces) ~= "table"
		or #data.surfaces == 0 then
		showToast("Leaf layer data did not arrive - Return to hub and retake the job.")
		return
	end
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
	-- build nearest-to-entry first so leaf is there when you arrive;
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
		local fallbackCount, failedCount = 0, 0
		for _, i in ipairs(order) do
			if gen ~= maskGeneration then return end
			local rec = recs[i]
			-- guarded per surface: one bad surface must not kill the
			-- loop and leave the rest of the site bare/silent
			local okImg = false
			if maskMode ~= "discs" then
				local ok, res = pcall(buildImageSurface, rec, seed + i * 7)
				okImg = ok and res == true
				if okImg and maskMode == nil then maskMode = "image" end
			end
			if not okImg then
				if maskMode == nil then maskMode = "discs" end
				fallbackCount += 1
				local okDisc = pcall(buildDiscSurface, rec, seed + i * 7)
				if not okDisc or not rec.built then
					failedCount += 1
					rec.built = true
					rec.discs = rec.discs or {}
				end
			end
			task.wait()
		end
		if gen ~= maskGeneration then return end
		if failedCount > 0 then
			showToast(string.format(
				"Leaf layer failed on %d surface(s) - the job still counts; "
				.. "Return to hub and retake if it looks bare.", failedCount))
		elseif fallbackCount > 0 then
			showToast("Leaf detail fallback on (image APIs off) - enable Mesh/Image APIs for crisp lines.")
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
		local queued = pendingStrokes
		pendingStrokes = {}
		for _, s in ipairs(queued) do
			applyStroke(s.hitPos, s.nozzleId, s.radius, s.pressureMult)
		end
		if type(data.coop) == "table" and state.__r5c then
			state.__r5c.replayLog(data.coop.log, data.coop.snapshotSeq)
		end
	end)
end

----------------------------------------------------------------------
-- v7 markers + sprint.
-- Marker: project the target to screen; off-screen (or behind the
-- camera) it clamps to the screen edge so it always points the way.
-- At the hub: SHOP (cyan) only. On site: nearest leaves /
-- homeowner area (gold, via job.pos). Sprint: Shift, as v5.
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
		-- Clamp inside the HUD-safe area (below top, above nozzle bar).
		x = clamp(x, 76, math.max(76, vp.X - 76))
		y = clamp(y, 140, math.max(140, vp.Y - 84)) -- below objective/banner
		local scale = uiScale.Scale
		if scale <= 0 then scale = 1 end
		pill.Position = UDim2.fromOffset(x / scale, y / scale)
		pill.BackgroundColor3 = color
		local shown = labelText .. " " .. math.floor(dist + 0.5) .. "m"
		if text.Text ~= shown then text.Text = shown end
		pill.Visible = not (openPanel and openPanel.Visible)
	end

	function V6.updateMarkers()
		if atSite() then
			-- On site: nearest uncleared leaf cell, NEVER job.pos
			-- (entry sign -- pointing back at it was the bug).
			local job = state.job
			local root0 = player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			local best, bestD2 = nil, nil
			for _, r in ipairs(job and job.remaining or {}) do
				local d2 = root0 and ((r.x - root0.Position.X) ^ 2
					+ (r.z - root0.Position.Z) ^ 2) or 0
				if not bestD2 or d2 < bestD2 then best, bestD2 = r, d2 end
			end
			if best then
				placeMarker(V6.jobMarker, V6.jobMarkerText, best.x,
					best.z, "LEAVES", COL.gold, 12)
			else
				V6.jobMarker.Visible = false
			end
			return
		end
		-- Hub: SHOP marker only. Jobs start in TAKE A JOB (tab),
		-- never a physical board (Bobby Jan 1).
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
-- Blow input state
----------------------------------------------------------------------

local mouseHeld, touchHeld = false, false
local blowing = false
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
	-- No wand anywhere: server may run wand-less; blowing still works
	-- (FX falls back to the root part) rather than dead-ending the game.
	return tool == nil
end

local function stopSpraying()
	if blowing then
		blowing = false
		-- Exactly one release message with the last aim point.
		if lastAim then fire("BlowAim", lastAim, false) end
	end
	hideRig(localRig)
end

local function updateSprayHeld()
	local want = mouseHeld or touchHeld
	if want and not blowing then
		-- DEEP-G: no blowing behind HOW-TO card / WorkerE overlay
		-- (inlined: main chunk is at the local-register cap)
		if openPanel and openPanel.Visible then return end -- overlay may have hidden it; stale pointer must not block the verb
		for _, d in ipairs(playerGui:GetDescendants()) do
			if (d.Name == "DeepHowToCard" or d.Name == "WorkerE_Hidden") and d.Visible then return end
		end
		if not tryEquipWand() then
			showToast("Equip your leaf blower first (tool slot).")
			mouseHeld, touchHeld = false, false
			return
		end
		blowing = true
		tutorialSprayed = true
		sendAccumulator = 0.1 -- send immediately on press
	elseif not want and blowing then
		stopSpraying()
	end
end

connect(UserInputService, "InputBegan", function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.Escape then closePanels() return end -- PW lesson: Escape before processed (core menu eats it)
	if gameProcessed then return end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 then
		mouseHeld = true
		updateSprayHeld()
	elseif t == Enum.UserInputType.Keyboard then
		local k = input.KeyCode
		if k == Enum.KeyCode.LeftShift or k == Enum.KeyCode.RightShift then
			V6.sprintHeld = true
		end
		if k == Enum.KeyCode.One or k == Enum.KeyCode.Two
			or k == Enum.KeyCode.Three or k == Enum.KeyCode.Four or k == Enum.KeyCode.Five then
			local idx = ({ [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2,
				[Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4, [Enum.KeyCode.Five] = 5 })[k]
			local def = NOZZLES[idx]
			if def and nozzleOwned(def) then
				fire("SetNozzle", def.id)
				state.nozzle = def.id
				refreshHUD()
			elseif def then
				showToast(def.name .. " nozzle is locked -- buy it in the SHOP.")
			end
		elseif k == Enum.KeyCode.Six then
			if state.owned and state.owned.rake then fire("ToggleRake")
			else showToast("The rake is in the SHOP at the hub.") end
		elseif k == Enum.KeyCode.J then
			mouseHeld, touchHeld = false, false; stopSpraying() -- DEEP-H: no blowing behind panel
			rebuildJobs() showPanel(jobsPanel)
		elseif k == Enum.KeyCode.B then
			mouseHeld, touchHeld = false, false; stopSpraying()
			rebuildShop() showPanel(shopPanel)
		elseif k == Enum.KeyCode.H then
			requestLeave()
		end
	end
end)

connect(UserInputService, "InputEnded", function(input)
	local t = input.UserInputType
	if (t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch)
		and SOUND.dragging then
		SOUND.dragging = false
		if SOUND.sendPrefs then SOUND.sendPrefs() end
	end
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
		if k == Enum.KeyCode.LeftShift or k == Enum.KeyCode.RightShift then
			V6.sprintHeld = false
		end
	end
end)

connect(UserInputService, "WindowFocusReleased", function()
	mouseHeld, touchHeld = false, false
	V6.sprintHeld = false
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

connect(player, "CharacterAdded", function(char)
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
				if string.find(n, "wand") or string.find(n, "blow") or string.find(n, "wash") then
					pcall(function() hum:EquipTool(tool) end)
				end
			end
		end
		refreshHUD()
	end)
end)

----------------------------------------------------------------------
-- Recoil: kick the shoulder (and grip) motors while blowing.
-- R15: UpperTorso/RightShoulder. R6: Torso/"Right Shoulder".
----------------------------------------------------------------------

local recoil = 0
local recoilMotors = {}

local function findRecoilMotors()
	recoilMotors = {}
	local char = player.Character
	if not char then return end
	local upper = char:FindFirstChild("UpperTorso")
	local torso = char:FindFirstChild("Torso")
	local shoulder = (upper and upper:FindFirstChild("RightShoulder"))
		or (torso and torso:FindFirstChild("Right Shoulder"))
	if shoulder and shoulder:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = shoulder, strength = 1 })
	end
	local rUpper = char:FindFirstChild("RightUpperArm")
	local elbow = rUpper and rUpper:FindFirstChild("RightElbow")
	if elbow and elbow:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = elbow, strength = 0.5 })
	end
	local rHand = char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")
	local grip = rHand and (rHand:FindFirstChild("RightGrip") or rHand:FindFirstChild("Right Grip"))
	if grip and grip:IsA("Motor6D") then
		table.insert(recoilMotors, { motor = grip, strength = 0.7 })
	end
end

connect(RunService, "Stepped", function(timeArg, dtArg)
	-- Real signature is (time, deltaTime); tolerate either being absent.
	local dt = dtArg or 0.016
	if dt > 1 then dt = 0.016 end
	local target = blowing and 1 or 0
	recoil = lerp(recoil, target, clamp(dt * 14, 0, 1))
	if recoil < 0.003 and not blowing then
		if #recoilMotors > 0 then
			for _, entry in ipairs(recoilMotors) do
				pcall(function() entry.motor.Transform = CFrame.new() end)
			end
			recoilMotors = {}
		end
		return
	end
	if #recoilMotors == 0 then findRecoilMotors() end
	local t = os.clock()
	for _, entry in ipairs(recoilMotors) do
		local s = entry.strength * recoil
		local kick = math.rad(4.5) * s
			+ math.sin(t * 47) * math.rad(0.7) * s
		local sway = math.sin(t * 31) * math.rad(0.9) * s
		pcall(function()
			entry.motor.Transform = CFrame.Angles(-kick, sway, math.rad(1.5) * s)
		end)
	end
end)

----------------------------------------------------------------------
-- Per-frame: aim, FX, throttled BlowAim, crosshair, HUD animation,
-- other players' streams, responsive scale.
----------------------------------------------------------------------

local ringSize = 28
local lastViewport = Vector2.new(0, 0)

local function updateScale()
	local cam = camera()
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X == lastViewport.X and vp.Y == lastViewport.Y
		and SOUND._lastTextScale == SOUND.a11y.textScale then return end
	lastViewport = vp
	SOUND._lastTextScale = SOUND.a11y.textScale
	-- Design at 1280x720; shrink for phones, cap growth on big screens.
	-- Landscape-safe: scale off the smaller constraint.
	local s = math.min(vp.X / 1280, vp.Y / 720)
	uiScale.Scale = clamp(s, 0.45, 1.15) * SOUND.a11y.textScale
	-- Counter-scale Root: UIScale multiplies scale-position children, so
	-- a 1x1 Root pushes right/bottom HUD off-screen at scale > 1
	-- (ultrawide) and top row (y72) under the topbar at phone scale.
	-- Root absolute = viewport minus a top pad that keeps y72 >= 64px.
	local pad = math.max(0, 64 - 72 * uiScale.Scale)
	root.Position = UDim2.fromOffset(0, pad)
	root.Size = UDim2.new(1 / uiScale.Scale, 0,
		math.max(0.1, (vp.Y - pad) / (vp.Y * uiScale.Scale)), 0)
	local touch = false
	pcall(function() touch = UserInputService.TouchEnabled == true end)
	V6.sprayBtnBase = touch or vp.X < 760
	sprayBtn.Visible = V6.sprayBtnBase
end

connect(RunService, "RenderStepped", function(dt)
	dt = dt or 0.016
	updateScale()
	V6.updateSprint()
	V6.updateMarkers()

	-- Crosshair follows the mouse on PC, centers for touch blow.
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
	-- sound slider drag (settings)
	if SOUND.dragging and SOUND.volTrack and SOUND.volTrack.AbsoluteSize.X > 0 then
		local mp = mousePos()
		SOUND.setVol((mp.X - SOUND.volTrack.AbsolutePosition.X)
			/ SOUND.volTrack.AbsoluteSize.X, false)
	end
	local targetRing = blowing and 44 or 28
	ringSize = lerp(ringSize, targetRing, clamp(dt * 12, 0, 1))
	crosshair.Size = UDim2.fromOffset(ringSize, ringSize)
	local tankEmpty = (state.tank or 0) <= 0 and (state.tankMax or 0) > 0
	local ringColor = tankEmpty and COL.red or (blowing and COL.water or COL.cyan)
	ringStroke.Color = ringColor
	dot.BackgroundColor3 = ringColor
	crosshair.Visible = not (openPanel and openPanel.Visible)

	-- modal opened mid-blow (shop prompt): stop, never blow behind it
	if blowing and openPanel and openPanel.Visible then
		mouseHeld, touchHeld = false, false
		stopSpraying()
	end
	if blowing then
		if sprayTime == 0 then
			SOUND.play(state.rakeOn and "rake"
				or state.nozzle == "vacuum" and "vacuum" or "blow")
		end
		sprayTime = sprayTime + dt
		local hitPos = aimPoint(touchHeld)
		-- HERD READABILITY: verdict vs nearest tarp (server scatter
		-- rules mirrored: green toward, amber sideways-safe, red
		-- away / point-blank big nozzle). Ring colour follows.
		do
			local char2 = player.Character
			local root2 = char2 and char2:FindFirstChild("HumanoidRootPart")
			local tarps = state.job and state.job.tarps
			if hitPos and root2 and type(tarps) == "table" and #tarps > 0
				and not state.rakeOn and state.nozzle ~= "vacuum" then
				local best, bestD = nil, math.huge
				for _, t in ipairs(tarps) do
					local dx, dz = t.x - hitPos.X, t.z - hitPos.Z
					local d2 = dx * dx + dz * dz
					if d2 < bestD then best, bestD = t, d2 end
				end
				local aimDx, aimDz = hitPos.X - root2.Position.X, hitPos.Z - root2.Position.Z
				local aimLen = math.max(0.001, math.sqrt(aimDx * aimDx + aimDz * aimDz))
				local tx, tz = best.x - hitPos.X, best.z - hitPos.Z
				local tl = math.max(0.001, math.sqrt(tx * tx + tz * tz))
				local toward = (aimDx * tx + aimDz * tz) / (aimLen * tl)
				local playerDist = (root2.Position - hitPos).Magnitude
				local tooClose = playerDist < 5.5
					and (state.nozzle == "turbo" or state.nozzle == "surface")
				if tooClose then
					SOUND.herdLabel.Text = "[!] TOO CLOSE - big nozzle will scatter the pile!"
					SOUND.herdLabel.TextColor3 = COL.red
					ringStroke.Color = COL.red
					dot.BackgroundColor3 = COL.red
				elseif toward >= 0.1 then
					SOUND.herdLabel.Text = "[OK] Herding toward the tarp - pile grows there"
					SOUND.herdLabel.TextColor3 = COL.green
					ringStroke.Color = COL.green
					dot.BackgroundColor3 = COL.green
				elseif toward >= -0.4 then
					SOUND.herdLabel.Text = "[~] Sideways - safe, angle more toward a tarp"
					SOUND.herdLabel.TextColor3 = COL.amber
					ringStroke.Color = COL.amber
					dot.BackgroundColor3 = COL.amber
				else
					SOUND.herdLabel.Text = "[X] Blowing AWAY from tarps - leaves will scatter!"
					SOUND.herdLabel.TextColor3 = COL.red
					ringStroke.Color = COL.red
					dot.BackgroundColor3 = COL.red
				end
			elseif state.rakeOn then
				SOUND.herdLabel.Text = "Rake: precise pulls, no scatter"
				SOUND.herdLabel.TextColor3 = COL.rake
			elseif state.nozzle == "vacuum" then
				SOUND.herdLabel.Text = "Vacuum: bags directly, no pile"
				SOUND.herdLabel.TextColor3 = COL.teal
			else
				SOUND.herdLabel.Text = ""
			end
		end
		-- cone-edge ground ring: true nozzle radius at the aim point,
		-- coloured by the herd verdict. Dashed outline segments (a
		-- solid disc hid the leaves being herded) + marching herd
		-- chevrons from the aim point toward the nearest tarp, so the
		-- push direction reads on the ground, not just in the label.
		do
			if not SOUND.coneSegs then
				SOUND.coneSegs = {}
				for i = 1, 12 do
					local seg = Instance.new("Part")
					seg.Name = "ConeSeg"
					seg.Anchored = true
					seg.CanCollide = false
					seg.CanQuery = false
					seg.CanTouch = false
					seg.CastShadow = false
					seg.Material = Enum.Material.Neon
					seg.Transparency = 1
					seg.Parent = workspace
					SOUND.coneSegs[i] = seg
				end
				SOUND.herdChevs = {}
				for i = 1, 3 do
					local chev = {}
					for _, side in ipairs({ "l", "r" }) do
						local ch = Instance.new("Part")
						ch.Name = "HerdChevron"
						ch.Size = Vector3.new(0.5, 0.36, 1.7)
						ch.Anchored = true
						ch.CanCollide = false
						ch.CanQuery = false
						ch.CanTouch = false
						ch.CastShadow = false
						ch.Material = Enum.Material.Neon
						ch.Transparency = 1
						ch.Parent = workspace
						chev[side] = ch
					end
					SOUND.herdChevs[i] = chev
				end
			end
			if hitPos and state.job then
				local rad = state.rakeOn and SOUND.coneRadii.rake
					or SOUND.coneRadii[state.nozzle] or 2.0
				local spin = SOUND.a11y.reduceMotion and 0 or os.clock() * 2.2
				for i, seg in ipairs(SOUND.coneSegs) do
					local a = spin + (i - 1) / #SOUND.coneSegs * math.pi * 2
					seg.Color = SOUND.herdLabel.TextColor3
					seg.Size = Vector3.new(math.max(0.55, rad * 0.4), 0.16, 0.3)
					seg.CFrame = CFrame.new(hitPos.X + math.cos(a) * rad,
						hitPos.Y + 0.3, hitPos.Z + math.sin(a) * rad)
						* CFrame.Angles(0, -a, 0)
					seg.Transparency = 0.15
				end
				-- herd chevrons aim -> nearest tarp (hidden for rake/
				-- vacuum, which do not herd)
				local tarps = state.job.tarps
				local showChev = type(tarps) == "table" and #tarps > 0
					and not state.rakeOn and state.nozzle ~= "vacuum"
				if showChev then
					local best, bestD = nil, math.huge
					for _, t in ipairs(tarps) do
						local dx, dz = t.x - hitPos.X, t.z - hitPos.Z
						local d2 = dx * dx + dz * dz
						if d2 < bestD then best, bestD = t, d2 end
					end
					local dx, dz = best.x - hitPos.X, best.z - hitPos.Z
					local dist = math.sqrt(dx * dx + dz * dz)
					local march = SOUND.a11y.reduceMotion and 0.5
						or (os.clock() * 1.4) % 1
					for i, chev in ipairs(SOUND.herdChevs) do
						local d = 2.6 + (i - 1 + march) * 2.6
						if dist > 4 and d < dist - 1.5 then
							local px = hitPos.X + dx / dist * d
							local pz = hitPos.Z + dz / dist * d
							local yaw = math.atan2(dx, dz)
							local base = CFrame.new(px, hitPos.Y + 0.55, pz)
								* CFrame.Angles(0, yaw, 0)
							for _, side in ipairs({ "l", "r" }) do
								local ch = chev[side]
								ch.Color = SOUND.herdLabel.TextColor3
								ch.CFrame = base
									* CFrame.new(side == "l" and -0.55 or 0.55, 0, -0.1)
									* CFrame.Angles(0, math.rad(side == "l" and 38 or -38), 0)
								ch.Transparency = 0.2
							end
						else
							chev.l.Transparency = 1; chev.r.Transparency = 1
						end
					end
				else
					for _, chev in ipairs(SOUND.herdChevs) do chev.l.Transparency = 1; chev.r.Transparency = 1 end
				end
			else
				for _, seg in ipairs(SOUND.coneSegs) do seg.Transparency = 1 end
				for _, chev in ipairs(SOUND.herdChevs) do chev.l.Transparency = 1; chev.r.Transparency = 1 end
			end
		end
		if hitPos then
			lastAim = hitPos
			local tip = nozzleTip(player.Character)
			if tip then
				drawRig(localRig, tip, hitPos, state.nozzle, state.rakeOn, tankEmpty)
			end
			sendAccumulator = sendAccumulator + dt
			if sendAccumulator >= 0.1 then
				sendAccumulator = 0
				fire("BlowAim", hitPos, true)
			end
		end
		-- Slight camera shake while the wand kicks.
		if state.settings.shake and not SOUND.a11y.reduceMotion and cam then
			local a = 0.0016
			pcall(function()
				cam.CFrame = cam.CFrame * CFrame.Angles(
					(math.random() - 0.5) * 2 * a,
					(math.random() - 0.5) * 2 * a, 0)
			end)
		end
	else
		sprayTime = 0
		SOUND.herdLabel.Text = ""
		if SOUND.coneSegs then
			for _, seg in ipairs(SOUND.coneSegs) do seg.Transparency = 1 end
		end
		if SOUND.herdChevs then
			for _, chev in ipairs(SOUND.herdChevs) do chev.l.Transparency = 1; chev.r.Transparency = 1 end
		end
	end
	-- bag-ready tarp pulse: a tarp holding a big pile (>60, the
	-- objective threshold) gets a pulsing gold dashed ring so the
	-- bag-it-now spot reads from across the yard, blowing or not
	do
		if not SOUND.tarpSegs then
			SOUND.tarpSegs = {}
			for i = 1, 12 do
				local seg = Instance.new("Part")
				seg.Name = "TarpPulseSeg"
				seg.Size = Vector3.new(2.6, 0.18, 0.4)
				seg.Anchored = true
				seg.CanCollide = false
				seg.CanQuery = false
				seg.CanTouch = false
				seg.CastShadow = false
				seg.Material = Enum.Material.Neon
				seg.Color = Color3.fromRGB(255, 196, 64)
				seg.Transparency = 1
				seg.Parent = workspace
				SOUND.tarpSegs[i] = seg
			end
		end
		local tarps = state.job and state.job.tarps
		local big = nil
		if type(tarps) == "table" then
			for _, t in ipairs(tarps) do
				if (t.piled or 0) > 60 and (not big or t.piled > big.piled) then
					big = t
				end
			end
		end
		if big then
			local pulse = SOUND.a11y.reduceMotion and 7.6
				or 7.6 + math.sin(os.clock() * 4) * 0.7
			for i, seg in ipairs(SOUND.tarpSegs) do
				local a = (i - 1) / #SOUND.tarpSegs * math.pi * 2
				seg.CFrame = CFrame.new(big.x + math.cos(a) * pulse, 0.5,
					big.z + math.sin(a) * pulse) * CFrame.Angles(0, -a, 0)
				seg.Transparency = 0.2
			end
		else
			for _, seg in ipairs(SOUND.tarpSegs) do seg.Transparency = 1 end
		end
	end
	-- gust telegraph countdown banner
	if SOUND.gustWarnUntil > os.clock() then
		SOUND.gustLabel.Text = string.format(
			"GUST IN ~%ds - bag piles at a tarp (hold E)!",
			math.max(1, math.ceil(SOUND.gustWarnUntil - os.clock())))
	elseif SOUND.gustLabel.Text ~= "" then
		SOUND.gustLabel.Text = ""
	end
	SOUND.herdLabel.Visible = SOUND.herdLabel.Text ~= ""
	SOUND.gustLabel.Visible = SOUND.gustLabel.Text ~= ""

	-- Other players' streams follow their wand until BlowFX goes stale.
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

	LEAFFX.update(dt, blowing, lastAim,
		blowing and nozzleTip(player.Character) or nil)

	-- Coins counter counts toward the real value.
	local targetCoins = state.coins or 0
	if math.abs(displayedCoins - targetCoins) > 0.5 then
		displayedCoins = lerp(displayedCoins, targetCoins, clamp(dt * 6, 0, 1))
		if math.abs(displayedCoins - targetCoins) <= 1 then
			displayedCoins = targetCoins
		end
		coinsLabel.Text = "Coins  " .. fmt(displayedCoins)
	end

	-- Empty-tank flash.
	if tankEmpty then
		local pulse = SOUND.a11y.reduceMotion and 0.85
			or 0.5 + 0.5 * math.sin(now * 9)
		tankBack.BackgroundColor3 = Color3.fromRGB(
			math.floor(lerp(10, 140, pulse)), 18, 30)
		tankHint.TextColor3 = pulse > 0.5 and COL.red or COL.amber
	else
		tankBack.BackgroundColor3 = COL.dark
	end

	-- Finish button pulse at 100%.
	if state.job and (tonumber(state.job.pct) or 0) >= 100 then
		local pulse = 0.5 + 0.5 * math.sin(now * 7)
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
		local pulse = 0.5 + 0.5 * math.sin(now * 3.5)
		bonusBanner.BackgroundColor3 = Color3.fromRGB(
			math.floor(lerp(70, 105, pulse)),
			math.floor(lerp(50, 78, pulse)), 14)
	end

	-- JOBS button pulse during tutorial step 1.
	if not tutorialDone and tutorialStep == 1 and not state.job then
		local pulse = 0.5 + 0.5 * math.sin(now * 5)
		jobsBtn.BackgroundColor3 = Color3.fromRGB(
			20, math.floor(lerp(110, 190, pulse)), 80)
	else
		jobsBtn.BackgroundColor3 = Color3.fromRGB(20, 110, 80)
	end
end)

----------------------------------------------------------------------
-- "Last spots" assist (missed-leaf finder). Client-only visuals.
-- v3 rule kept: at >=85% whole-property, outline the nearest
-- remaining patches. v4 adds a zone rule: a zone at >=90% (but not
-- checked off) outlines ITS remaining patches even when the whole
-- property is far from 85% -- on a 600-patch estate you finish zones
-- one at a time, and the last 5% of a zone is the pixel hunt.
-- A patch's zone is read defensively, in order: a "Zone" attribute,
-- an ancestor folder named like the zone, a "Dirt_<id>_<Zone>" root.
-- Unknown-zone patches only join under the whole-property rule, so
-- an untouched backyard never glows just because the Front is at 92%.
-- Leaf roots are cached per job (big map: no recursive workspace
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

-- wrapped in a function: main chunk is at Luau's 200-local limit
;(function()
---------------------------------------------------------------- ROUND 5
-- Drive HUD (speed/EXIT/mobile pedals) + co-op invite/accept +
-- batched stroke replay. Server owns movement + mask truth; strokes
-- are applied only from the server batch (no local prediction), in
-- seq order with dedupe, so every member's mask converges.
do
	local R5C = { keys = {}, touch = {}, acc = 0, lastKey = nil,
		wasDriving = false, exitReq = false, lastSeq = 0, queued = {} }
	local function r5state() return state end
	local function r5fire(name, ...)
fire(name, ...)
	end
	local function mkBtn(text, size, pos, bg)
		local b = Instance.new("TextButton")
		b.Name = "R5_" .. text
		b.Text = text
		b.Size = size
		b.Position = pos
		b.BackgroundColor3 = bg
		b.TextColor3 = Color3.fromRGB(245, 248, 255)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 18
		b.AutoButtonColor = true
		b.ZIndex = 9
		b.Parent = root
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 10)
		c.Parent = b
		return b
	end
	local speedLabel = Instance.new("TextLabel")
	speedLabel.Name = "R5_Speed"
	speedLabel.Size = UDim2.new(0, 300, 0, 44)
	speedLabel.Position = UDim2.new(0.5, -150, 1, -64)
	speedLabel.BackgroundColor3 = Color3.fromRGB(18, 30, 48)
	speedLabel.BackgroundTransparency = 0.15
	speedLabel.TextColor3 = Color3.fromRGB(245, 248, 255)
	speedLabel.Font = Enum.Font.GothamBold
	speedLabel.TextSize = 17
	speedLabel.Text = "0 mph"
	speedLabel.Visible = false
	speedLabel.ZIndex = 9
	speedLabel.Parent = root
	local exitBtn = mkBtn("EXIT", UDim2.new(0, 104, 0, 44),
		UDim2.new(0.5, 160, 1, -64), Color3.fromRGB(150, 60, 50))
	exitBtn.Visible = false
	if exitBtn.MouseButton1Click then exitBtn.MouseButton1Click:Connect(function() R5C.exitReq = true end) end
	local pedals = {}
	local function pedal(name, text, size, pos, flag)
		local b = mkBtn(text, size, pos, Color3.fromRGB(30, 48, 72))
		b.Name = "R5_" .. name
		b.Visible = false
		if b.MouseButton1Down then
			b.MouseButton1Down:Connect(function() R5C.touch[flag] = true end)
		end
		if b.MouseButton1Up then
			b.MouseButton1Up:Connect(function() R5C.touch[flag] = false end)
		end
		if b.MouseLeave then
			b.MouseLeave:Connect(function() R5C.touch[flag] = false end)
		end
		pedals[#pedals + 1] = b
		return b
	end
	pedal("DriveLeftBtn", "<", UDim2.new(0, 88, 0, 88),
		UDim2.new(0, 24, 1, -190), "left")
	pedal("DriveRightBtn", ">", UDim2.new(0, 88, 0, 88),
		UDim2.new(0, 124, 1, -190), "right")
	pedal("DriveGasBtn", "GAS", UDim2.new(0, 132, 0, 132),
		UDim2.new(1, -156, 1, -300), "gas")
	pedal("DriveBrakeBtn", "BRAKE/REV", UDim2.new(0, 132, 0, 88),
		UDim2.new(1, -156, 1, -160), "brakeRev")
	-- ROUND 7 co-op UI: invite list panel + accept/decline banner +
	-- crew HUD. Everything hides when the server flag is OFF, so the
	-- solo HUD is unchanged. Palette: muted navy/teal + gold accent
	-- (recorded in DETAIL-LOG); rows/buttons >=44px for touch.
	local coopBtn = mkBtn("CO-OP CREW", UDim2.new(0, 170, 0, 48),
		UDim2.new(1, -190, 0, 104), Color3.fromRGB(36, 78, 96))
	coopBtn.Visible = false
	if coopBtn.MouseButton1Click then
		coopBtn.MouseButton1Click:Connect(function()
			R5C.panelOpen = not R5C.panelOpen
		end)
	end
	local leaveCrewBtn = mkBtn("LEAVE CREW", UDim2.new(0, 170, 0, 48),
		UDim2.new(1, -372, 0, 104), Color3.fromRGB(120, 72, 52))
	leaveCrewBtn.Visible = false
	if leaveCrewBtn.MouseButton1Click then
		leaveCrewBtn.MouseButton1Click:Connect(function()
			r5fire("LeaveJob") -- server detach/promote rules apply
		end)
	end
	local crewLabel = Instance.new("TextLabel")
	crewLabel.Name = "R7_CrewHUD"
	crewLabel.Size = UDim2.new(0, 352, 0, 42)
	crewLabel.Position = UDim2.new(1, -372, 0, 56)
	crewLabel.BackgroundColor3 = Color3.fromRGB(24, 34, 52)
	crewLabel.BackgroundTransparency = 0.12
	crewLabel.TextColor3 = Color3.fromRGB(245, 240, 228)
	crewLabel.Font = Enum.Font.GothamBold
	crewLabel.TextSize = 15
	crewLabel.Text = ""
	crewLabel.Visible = false
	crewLabel.ZIndex = 9
	crewLabel.Parent = root
	local crewCorner = Instance.new("UICorner")
	crewCorner.CornerRadius = UDim.new(0, 10)
	crewCorner.Parent = crewLabel
	local panel = Instance.new("Frame")
	panel.Name = "R7_InvitePanel"
	panel.Size = UDim2.new(0, 352, 0, 372)
	panel.Position = UDim2.new(1, -372, 0, 160)
	panel.BackgroundColor3 = Color3.fromRGB(24, 34, 52)
	panel.BackgroundTransparency = 0.06
	panel.Visible = false
	panel.ZIndex = 10
	panel.Parent = root
	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 12)
	panelCorner.Parent = panel
	local panelTitle = Instance.new("TextLabel")
	panelTitle.Size = UDim2.new(1, -56, 0, 34)
	panelTitle.Position = UDim2.new(0, 14, 0, 8)
	panelTitle.BackgroundTransparency = 1
	panelTitle.Text = "Invite to your job"
	panelTitle.TextColor3 = Color3.fromRGB(232, 196, 120)
	panelTitle.Font = Enum.Font.GothamBold
	panelTitle.TextSize = 19
	panelTitle.TextXAlignment = Enum.TextXAlignment.Left
	panelTitle.ZIndex = 11
	panelTitle.Parent = panel
	local panelSub = Instance.new("TextLabel")
	panelSub.Size = UDim2.new(1, -28, 0, 40)
	panelSub.Position = UDim2.new(0, 14, 0, 40)
	panelSub.BackgroundTransparency = 1
	panelSub.Text = "Partner joins your site. Pay splits equally, owner finishes. They must be at the hub."
	panelSub.TextColor3 = Color3.fromRGB(205, 214, 228)
	panelSub.Font = Enum.Font.Gotham
	panelSub.TextSize = 14
	panelSub.TextWrapped = true
	panelSub.TextXAlignment = Enum.TextXAlignment.Left
	panelSub.ZIndex = 11
	panelSub.Parent = panel
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "R7_PanelClose"
	closeBtn.Text = "X"
	closeBtn.Size = UDim2.new(0, 44, 0, 44)
	closeBtn.Position = UDim2.new(1, -52, 0, 6)
	closeBtn.BackgroundColor3 = Color3.fromRGB(52, 62, 78)
	closeBtn.TextColor3 = Color3.fromRGB(245, 248, 255)
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 18
	closeBtn.ZIndex = 11
	closeBtn.Parent = panel
	if closeBtn.MouseButton1Click then
		closeBtn.MouseButton1Click:Connect(function() R5C.panelOpen = false end)
	end
	R5C.rowNames = {}
	local rows = {}
	for i = 1, 6 do
		local row = Instance.new("TextButton")
		row.Name = "R7_InviteRow" .. i
		row.Size = UDim2.new(1, -28, 0, 48)
		row.Position = UDim2.new(0, 14, 0, 84 + (i - 1) * 54)
		row.BackgroundColor3 = Color3.fromRGB(44, 84, 64)
		row.TextColor3 = Color3.fromRGB(245, 248, 255)
		row.Font = Enum.Font.GothamBold
		row.TextSize = 16
		row.AutoButtonColor = true
		row.Visible = false
		row.ZIndex = 11
		row.Parent = panel
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0, 9)
		rc.Parent = row
		local idx = i
		if row.MouseButton1Click then
			row.MouseButton1Click:Connect(function()
				local name = R5C.rowNames[idx]
				if name then r5fire("CoopInvite", name) end
			end)
		end
		rows[i] = row
	end
	local pendingLabel = Instance.new("TextLabel")
	pendingLabel.Size = UDim2.new(1, -28, 0, 30)
	pendingLabel.Position = UDim2.new(0, 14, 1, -78)
	pendingLabel.BackgroundTransparency = 1
	pendingLabel.Text = ""
	pendingLabel.TextColor3 = Color3.fromRGB(232, 196, 120)
	pendingLabel.Font = Enum.Font.GothamBold
	pendingLabel.TextSize = 15
	pendingLabel.ZIndex = 11
	pendingLabel.Parent = panel
	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "R7_CancelInvite"
	cancelBtn.Text = "CANCEL INVITE"
	cancelBtn.Size = UDim2.new(1, -28, 0, 44)
	cancelBtn.Position = UDim2.new(0, 14, 1, -48)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(120, 72, 52)
	cancelBtn.TextColor3 = Color3.fromRGB(245, 248, 255)
	cancelBtn.Font = Enum.Font.GothamBold
	cancelBtn.TextSize = 16
	cancelBtn.Visible = false
	cancelBtn.ZIndex = 11
	cancelBtn.Parent = panel
	if cancelBtn.MouseButton1Click then
		cancelBtn.MouseButton1Click:Connect(function() r5fire("CoopCancel") end)
	end
	-- accept / decline banner with live countdown
	local banner = Instance.new("Frame")
	banner.Name = "R7_InviteBanner"
	banner.Size = UDim2.new(0, 470, 0, 118)
	banner.Position = UDim2.new(0.5, -235, 0, 132) -- R9
	banner.BackgroundColor3 = Color3.fromRGB(24, 34, 52)
	banner.BackgroundTransparency = 0.05
	banner.Visible = false
	banner.ZIndex = 12
	banner.Parent = root
	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 12)
	bannerCorner.Parent = banner
	local bannerLabel = Instance.new("TextLabel")
	bannerLabel.Size = UDim2.new(1, -24, 0, 52)
	bannerLabel.Position = UDim2.new(0, 12, 0, 6)
	bannerLabel.BackgroundTransparency = 1
	bannerLabel.Text = ""
	bannerLabel.TextColor3 = Color3.fromRGB(245, 240, 228)
	bannerLabel.Font = Enum.Font.GothamBold
	bannerLabel.TextSize = 17
	bannerLabel.TextWrapped = true
	bannerLabel.ZIndex = 13
	bannerLabel.Parent = banner
	local acceptBtn = Instance.new("TextButton")
	acceptBtn.Name = "R7_AcceptCoop"
	acceptBtn.Text = "ACCEPT"
	acceptBtn.Size = UDim2.new(0, 210, 0, 50)
	acceptBtn.Position = UDim2.new(0, 14, 1, -60)
	acceptBtn.BackgroundColor3 = Color3.fromRGB(44, 110, 76)
	acceptBtn.TextColor3 = Color3.fromRGB(245, 248, 255)
	acceptBtn.Font = Enum.Font.GothamBold
	acceptBtn.TextSize = 19
	acceptBtn.ZIndex = 13
	acceptBtn.Parent = banner
	if acceptBtn.MouseButton1Click then
		acceptBtn.MouseButton1Click:Connect(function()
			r5fire("CoopRespond", true)
		end)
	end
	local declineBtn = Instance.new("TextButton")
	declineBtn.Name = "R7_DeclineCoop"
	declineBtn.Text = "DECLINE"
	declineBtn.Size = UDim2.new(0, 210, 0, 50)
	declineBtn.Position = UDim2.new(1, -224, 1, -60)
	declineBtn.BackgroundColor3 = Color3.fromRGB(140, 64, 56)
	declineBtn.TextColor3 = Color3.fromRGB(245, 248, 255)
	declineBtn.Font = Enum.Font.GothamBold
	declineBtn.TextSize = 19
	declineBtn.ZIndex = 13
	declineBtn.Parent = banner
	if declineBtn.MouseButton1Click then
		declineBtn.MouseButton1Click:Connect(function()
			r5fire("CoopRespond", false)
		end)
	end
	-- round 6: prestige (two-click confirm server-side) + contracts.
	-- r7 palette: saturated purple was the HUD outlier -> muted plum;
	-- contracts move under the label, clear of the co-op panel.
	local prestigeBtn = mkBtn("PRESTIGE", UDim2.new(0, 170, 0, 44),
		UDim2.new(0, 16, 0, 164), Color3.fromRGB(96, 74, 120))
	prestigeBtn.Visible = false
	if prestigeBtn.MouseButton1Click then
		prestigeBtn.MouseButton1Click:Connect(function() r5fire("PrestigeRequest") end)
	end
	local contractLabel = Instance.new("TextLabel")
	contractLabel.Name = "R6_Contracts"
	contractLabel.Size = UDim2.new(0, 360, 0, 36)
	contractLabel.Position = UDim2.new(0, 16, 0, 120)
	contractLabel.BackgroundColor3 = Color3.fromRGB(24, 34, 52)
	contractLabel.BackgroundTransparency = 0.25
	contractLabel.TextColor3 = Color3.fromRGB(245, 240, 228)
	contractLabel.Font = Enum.Font.GothamBold
	contractLabel.TextSize = 15
	contractLabel.Text = ""
	contractLabel.Visible = false
	contractLabel.ZIndex = 9
	contractLabel.Parent = root
	UserInputService.InputBegan:Connect(function(input, gp)
		if gp then return end
		R5C.keys[input.KeyCode] = true
	end)
	UserInputService.InputEnded:Connect(function(input)
		R5C.keys[input.KeyCode] = false
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		R5C.keys, R5C.touch = {}, {}
	end)
	local function keyDown(...)
		for _, k in ipairs({ ... }) do
			if R5C.keys[k] then return true end
		end
		return false
	end
	-- batched strokes: validate, dedupe by seq, apply in order
	local function applyEntry(e)
		if type(e) ~= "table" or type(e[1]) ~= "number" then return end
		if e[1] <= R5C.lastSeq then return end
		R5C.lastSeq = e[1]
		if type(e[2]) == "number" and type(e[3]) == "number"
			and type(e[4]) == "number" and type(e[6]) == "number"
			and e[6] > 0 and e[6] < 12 then
			applyStroke(Vector3.new(e[2], e[3], e[4]),
				tostring(e[5] or "fan"), e[6], e[7] or 1)
		end
	end
	local batchRemote = remotes.LeafStrokeBatch
	if batchRemote then
		batchRemote.OnClientEvent:Connect(function(payload)
			if type(payload) ~= "table"
				or type(payload.strokes) ~= "table" then return end
			local n = math.min(#payload.strokes, 64)
			for i = 1, n do applyEntry(payload.strokes[i]) end
		end)
	end
	-- Init catch-up: replay log after snapshot (called via StateUpdate
	-- coop.seq reset is not enough, so also expose for init handlers)
	R5C.replayLog = function(log, snapshotSeq)
		R5C.lastSeq = snapshotSeq or 0
		if type(log) == "table" then
			for i = 1, math.min(#log, 600) do applyEntry(log[i]) end
		end
	end
	state.__r5c = R5C
	RunService.RenderStepped:Connect(function(dt)
		local st = r5state()
		-- Jan 1 (Bobby): vehicles are parked decoration only.
		-- Drive HUD/pedals permanently off, even on stale state.
		local driving, riding = false, false
		speedLabel.Visible = false
		exitBtn.Visible = false
		for _, b in ipairs(pedals) do b.Visible = false end
		local coop = st and st.coop
		-- round 7 co-op UI state (all hidden when flag OFF / driving)
		local coopOn = coop ~= nil and coop.enabled == true
			and not driving and not riding
		local memberCount = coop and #(coop.members or {}) or 0
		coopBtn.Visible = coopOn and coop.isOwner == true
			and memberCount < (coop.crewCap or 2)
		if not coopBtn.Visible then R5C.panelOpen = false end
		panel.Visible = coopBtn.Visible and R5C.panelOpen == true
		leaveCrewBtn.Visible = coopOn and memberCount > 1
		crewLabel.Visible = coopOn and memberCount > 1
		if crewLabel.Visible then
			local txt = "CREW: " .. table.concat(coop.members, " + ")
				.. " - equal split"
				.. (coop.isOwner and " - you finish"
					or " - " .. tostring(coop.ownerName or "owner") .. " finishes")
			if crewLabel.Text ~= txt then crewLabel.Text = txt end
		end
		if panel.Visible then
			local cands = coop.candidates or {}
			local sig = tostring(coop.pendingTo) .. "|"
			for i = 1, math.min(#cands, 6) do
				local c = cands[i]
				sig = sig .. c.name .. ":" .. tostring(c.level) .. ":"
					.. tostring(c.reason) .. ";"
			end
			if sig ~= R5C.panelSig then
				R5C.panelSig = sig
				for i = 1, 6 do
					local c = cands[i]
					local row = rows[i]
					if c then
						row.Visible = true
						if c.eligible and not coop.pendingTo then
							row.Text = "Invite " .. c.name .. "  (Lv " .. c.level .. ")"
							row.BackgroundColor3 = Color3.fromRGB(44, 84, 64)
							R5C.rowNames[i] = c.name
						else
							row.Text = c.name .. "  (Lv " .. c.level .. ") - "
								.. (coop.pendingTo and "invite pending"
									or tostring(c.reason or "unavailable"))
							row.BackgroundColor3 = Color3.fromRGB(52, 58, 68)
							R5C.rowNames[i] = nil
						end
					else
						row.Visible = false
						R5C.rowNames[i] = nil
					end
				end
				if #cands == 0 then
					rows[1].Visible = true
					rows[1].Text = "No other players in this server yet"
					rows[1].BackgroundColor3 = Color3.fromRGB(52, 58, 68)
					R5C.rowNames[1] = nil
				end
			end
			local ptxt = coop.pendingTo
				and ("Waiting on " .. coop.pendingTo .. " - "
					.. tostring(coop.pendingExpiresIn or 0) .. "s")
				or ""
			if pendingLabel.Text ~= ptxt then pendingLabel.Text = ptxt end
			cancelBtn.Visible = coop.pendingTo ~= nil
		end
		banner.Visible = coop ~= nil and coop.inviteFrom ~= nil
			and not driving and not riding
		if banner.Visible then
			local key = tostring(coop.inviteFrom) .. "|"
				.. tostring(coop.inviteJob)
			if R5C.bannerKey ~= key then
				R5C.bannerKey = key
				R5C.bannerDeadline = os.clock()
					+ (tonumber(coop.inviteExpiresIn) or 60)
			end
			local left = math.max(0, math.ceil(
				(R5C.bannerDeadline or os.clock()) - os.clock()))
			local txt = coop.inviteFrom .. " invited you to co-op "
				.. tostring(coop.inviteJob or "their job")
				.. " - equal pay split (" .. left .. "s)"
			if bannerLabel.Text ~= txt then bannerLabel.Text = txt end
		else
			R5C.bannerKey = nil
		end
		local prog = st and st.progression
		prestigeBtn.Visible = prog ~= nil and prog.prestigeReady == true
			and not driving and not riding
		if prog and prog.contract and (st.jobsDone or 0) >= 1 then
			local c = prog.contract
			local txt = string.format("Daily %d/%d (+%d)  Weekly %d/%d (+%d)%s%s",
				math.min(c.dailyDone, c.dailyGoal), c.dailyGoal, c.dailyReward,
				math.min(c.weeklyDone, c.weeklyGoal), c.weeklyGoal, c.weeklyReward,
				(prog.prestige or 0) > 0 and ("  Prestige " .. prog.prestige) or "",
				prog.seasonal and ("  " .. tostring(prog.seasonal)) or "")
			if contractLabel.Text ~= txt then contractLabel.Text = txt end
			contractLabel.Visible = true
		else
			contractLabel.Visible = false
		end
		if driving and not R5C.wasDriving then
			R5C.acc, R5C.lastKey = 1, nil
		end
		if not driving and R5C.wasDriving then
			R5C.keys, R5C.touch, R5C.exitReq = {}, {}, false
		end
		R5C.wasDriving = driving
		if not driving and not riding then return end
		local mph = math.floor(((st.truck.speed or 0) / 36) * 25 + 0.5)
		local txt = "Parked display - decoration only"
		if speedLabel.Text ~= txt then speedLabel.Text = txt end
		if R5C.exitReq then
			R5C.exitReq = false
			r5fire("DriveInput", 0, 0, "exit", false)
			return
		end
		if not driving then return end -- passenger: EXIT only, no pedals
		local throttle, steer, brake = 0, 0, false
		if keyDown(Enum.KeyCode.W, Enum.KeyCode.Up) or R5C.touch.gas then
			throttle = 1
		elseif keyDown(Enum.KeyCode.S, Enum.KeyCode.Down)
			or R5C.touch.brakeRev then
			throttle = -1
		end
		if keyDown(Enum.KeyCode.D, Enum.KeyCode.Right)
			or R5C.touch.right then
			steer = 1
		elseif keyDown(Enum.KeyCode.A, Enum.KeyCode.Left)
			or R5C.touch.left then
			steer = -1
		end
		if keyDown(Enum.KeyCode.Space) then brake = true end
		R5C.acc += dt or 0.016
		local key = throttle .. "/" .. steer .. "/" .. tostring(brake)
		if key ~= R5C.lastKey or R5C.acc >= 0.15 then
			R5C.lastKey, R5C.acc = key, 0
			r5fire("DriveInput", throttle, steer, "", brake)
		end
	end)
end

end)()

---------------------------------------------------------------- ROUND 8 CLIENT
-- Achievements/collections panel + accessibility settings (text
-- scale, reduced motion, shape labels, prompt-key remap) +
-- day/night clock + headlamp + weather wind-leaf intensity.
-- Display/settings only; LMB/E defaults preserved.
;(function()
	local trophiesPanel, trophiesList, trophiesClose =
		makePanel("TROPHY HALL - ACHIEVEMENTS", 560, 540)
	local accessPanel, accessList, accessClose =
		makePanel("ACCESSIBILITY", 520, 520)
	trophiesPanel.Name = "R8_TrophiesPanel" -- one-modal scan target
	accessPanel.Name = "R8_AccessPanel"
	local trophiesBtn = button(root, "TROPHY", UDim2.fromOffset(104, 46),
		UDim2.new(1, -332, 0, 68), Color3.fromRGB(120, 84, 44), 16)
	local accessBtn = button(root, "ACCESS", UDim2.fromOffset(104, 46),
		UDim2.new(1, -218, 0, 68), COL.panelLight, 16)
	SOUND.r8Panels = { trophiesPanel, accessPanel }
	local clockLabel = label(root, "", UDim2.fromOffset(460, 24),
		UDim2.new(0.5, -230, 0, 84), 14, COL.muted,
		Enum.TextXAlignment.Center)
	clockLabel.Name = "R8_ClockLabel"

	local function applyPromptKey()
		local key = SOUND.a11y.promptKey
		local kc = Enum.KeyCode.E
		if key == "F" then kc = Enum.KeyCode.F
		elseif key == "R" then kc = Enum.KeyCode.R end
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				pcall(function() d.KeyboardKeyCode = kc end)
			end
		end
	end
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") and SOUND.a11y.promptKey ~= "E" then
			task.defer(applyPromptKey)
		end
	end)
	function SOUND.applyA11y(send)
		applyPromptKey()
		if send and SOUND.sendPrefs then SOUND.sendPrefs(true) end
	end
	local function clearList(list)
		for _, child in ipairs(list:GetChildren()) do
			if child:IsA("Frame") then child:Destroy() end
		end
	end
	local function rebuildTrophies()
		clearList(trophiesList)
		local prog = state and state.progression
		local ach = prog and prog.r8 and prog.r8.achievements
		local order = 0
		local function head(text)
			order += 1
			local card = panelFrame(trophiesList, UDim2.fromOffset(524, 38), nil)
			card.LayoutOrder = order
			local l = label(card, text, UDim2.fromOffset(496, 38),
				UDim2.fromOffset(14, 0), 17, COL.gold)
			l.ZIndex = 12
		end
		if not ach then
			head("Achievements load with your profile...")
			return
		end
		head(string.format("Earned %d / %d - display only, no rewards",
			ach.earned or 0, ach.total or 0))
		for _, col in ipairs(ach.collections or {}) do
			order += 1
			local card = panelFrame(trophiesList, UDim2.fromOffset(524, 54), nil)
			card.LayoutOrder = order
			local done = (col.cur or 0) >= (col.goal or 1)
			local l = label(card, string.format("[%s] %s - %d / %d%s",
				done and "DONE" or "...", col.name, col.cur or 0,
				col.goal or 0, done and "  COMPLETE" or ""),
				UDim2.fromOffset(496, 24), UDim2.fromOffset(14, 4), 16, COL.text)
			l.ZIndex = 12
			local back, fill = bar(card, UDim2.fromOffset(496, 10),
				UDim2.fromOffset(14, 34), COL.gold)
			back.ZIndex = 12
			setBar(fill, (col.cur or 0) / math.max(col.goal or 1, 1))
		end
		head("Achievements (shape + text, never colour alone)")
		for _, a in ipairs(ach.list or {}) do
			order += 1
			local card = panelFrame(trophiesList, UDim2.fromOffset(524, 58), nil)
			card.LayoutOrder = order
			local l = label(card, string.format("%s [%s] %s - %s",
				a.earned and "EARNED" or "LOCKED", a.icon or "*",
				a.name, a.desc), UDim2.fromOffset(496, 26),
				UDim2.fromOffset(14, 4), 16,
				a.earned and COL.green or COL.muted)
			l.ZIndex = 12
			local l2 = label(card, string.format("Progress %d / %d",
				a.cur or 0, a.goal or 0), UDim2.fromOffset(496, 22),
				UDim2.fromOffset(14, 30), 14, COL.muted)
			l2.ZIndex = 12
		end
	end
	function SOUND.rebuildTrophies()
		if trophiesPanel.Visible then rebuildTrophies() end
	end
	local function rebuildAccess()
		clearList(accessList)
		local order = 0
		local function row(title, value, onClick)
			order += 1
			local card = panelFrame(accessList, UDim2.fromOffset(484, 64), nil)
			card.LayoutOrder = order
			local l = label(card, title, UDim2.fromOffset(300, 64),
				UDim2.fromOffset(14, 0), 16, COL.text)
			l.ZIndex = 12
			local b = button(card, value, UDim2.fromOffset(140, 44),
				UDim2.fromOffset(330, 10), COL.panel, 16)
			b.ZIndex = 12
			connect(b, "MouseButton1Click", function()
				SOUND.play("uiClick") onClick() rebuildAccess()
			end)
		end
		row("Text size (whole HUD scales)",
			math.floor(SOUND.a11y.textScale * 100 + 0.5) .. "%", function()
				local scales = { 0.85, 1, 1.15, 1.3 }
				local idx = 2
				for i, s in ipairs(scales) do
					if math.abs(s - SOUND.a11y.textScale) < 0.01 then idx = i end
				end
				SOUND.a11y.textScale = scales[idx % #scales + 1]
				SOUND.applyA11y(true)
			end)
		row("Reduced motion / flash (no shake, calm leaves)",
			SOUND.a11y.reduceMotion and "ON" or "OFF", function()
				SOUND.a11y.reduceMotion = not SOUND.a11y.reduceMotion
				SOUND.applyA11y(true)
			end)
		row("Shape labels (icons + text, not colour alone)",
			SOUND.a11y.colorblind and "ON" or "OFF", function()
				SOUND.a11y.colorblind = not SOUND.a11y.colorblind
				SOUND.applyA11y(true)
			end)
		row("Prompt key (hold to interact; E is default)",
			"HOLD " .. SOUND.a11y.promptKey, function()
				SOUND.a11y.promptKey = SOUND.a11y.promptKey == "E" and "F"
					or SOUND.a11y.promptKey == "F" and "R" or "E"
				SOUND.applyA11y(true)
			end)
		order += 1
		local card = panelFrame(accessList, UDim2.fromOffset(484, 196), nil)
		card.LayoutOrder = order
		local l = label(card,
			"Leaf legend (shape + pattern + words):\n"
			.. "[o] DRY leaves - light speckle, fan moves them\n"
			.. "[^] DRIFT - deep piles at edges, slower\n"
			.. "[#] WET clumps - dark + glossy, jet up close\n"
			.. "[x] TWIGS - streaky lines, jet or rake\n"
			.. "[!] GUST warning is written out, bag piles first\n"
			.. "Zone rows read DONE in text at 95%.\n"
			.. "Settings save to your profile.",
			UDim2.fromOffset(456, 180), UDim2.fromOffset(14, 8), 15, COL.muted)
		l.ZIndex = 12
		l.TextYAlignment = Enum.TextYAlignment.Top
	end
	connect(trophiesBtn, "MouseButton1Click", function()
		SOUND.play("uiOpen") rebuildTrophies() showPanel(trophiesPanel)
	end)
	connect(accessBtn, "MouseButton1Click", function()
		SOUND.play("uiOpen") rebuildAccess() showPanel(accessPanel)
	end)
	connect(trophiesClose, "MouseButton1Click", closePanels)
	connect(accessClose, "MouseButton1Click", closePanels)
	function SOUND.openTrophies()
		rebuildTrophies() showPanel(trophiesPanel)
	end
	SOUND.applyA11y(false)

	local headlamp = nil
	task.spawn(function()
		while true do
			task.wait(0.5)
			local phase, clock, weather = nil, nil, 0
			pcall(function()
				phase = workspace:GetAttribute("R8Phase")
				clock = workspace:GetAttribute("R8Clock")
				weather = workspace:GetAttribute("R8Weather") or 0
			end)
			SOUND.weatherIntensity = type(weather) == "number" and weather or 0
			if phase and phase ~= "off" and type(clock) == "number" then
				local h = math.floor(clock)
				local m = math.floor((clock - h) * 60)
				clockLabel.Text = string.format("%02d:%02d - %s%s",
					h, m, phase,
					SOUND.weatherIntensity > 0.05
						and string.format(" - wind leaves %d%%",
							math.floor(SOUND.weatherIntensity * 100)) or "")
			elseif SOUND.weatherIntensity > 0.05 then
				clockLabel.Text = string.format(
					"Wind leaves %d%% (visual only)",
					math.floor(SOUND.weatherIntensity * 100))
			else
				clockLabel.Text = ""
			end
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local wantLamp = hrp and (phase == "night" or phase == "dawn")
			if wantLamp and not headlamp then
				headlamp = Instance.new("SpotLight")
				headlamp.Name = "R8Headlamp"
				headlamp.Brightness = 2.2
				headlamp.Range = 55
				headlamp.Angle = 70
				headlamp.Color = Color3.fromRGB(255, 228, 185)
				headlamp.Parent = hrp
			elseif not wantLamp and headlamp then
				headlamp:Destroy() headlamp = nil
			elseif headlamp and hrp and headlamp.Parent ~= hrp then
				headlamp.Parent = hrp
			end
		end
	end)
end)()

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
		accent = {255, 150, 32},
		accent2 = {255, 200, 90},
		objY = 128,
		railY = 206,
		tab1 = "CONTRACTS", -- management/track list; taking work is TAKE A JOB only
		tab2 = "WORKERS",
		tab3 = "STATS",
		panelTitle = "WORKERS & CONTRACTS",
		panelFoot = "CONTRACTS = track work • WORKERS = hire/manage crew • STATS = career • M opens/closes",
		npcName = "Lena — Yard Shop Owner",
		npcShort = "Lena",
		npcSeed = 31,
		roles = {"Blower", "Raker", "Bagger", "Mulcher"},
		objStart = "Tap TAKE A JOB to start",
		objSub = "QUICK yards first — TAKE A JOB (top-right)",
		objWork = "Clear",
		careerName = "Leaf career",
		crewHint = "Invite crew from the hub co-op panel.",
		landmarks = {"Shopkeeper", "Homeowner", "Shop"},
		npcParts = {["Shopkeeper"] = true, ["Homeowner"] = true},
		lines = {"Lena! SHOP Tank (300 starter coins) first, then grab a QUICK job in TAKE A JOB — autumn dropped a whole forest.", "Hold LMB to blow leaves into piles and tarps. The rake gathers what the blower scatters.", "The objective up top shows your step. Green arrows and the distance chip point the way.", "Left rail: CONTRACTS tracks work, WORKERS hires/manages your crew, STATS is your career. TAKE A JOB starts work."}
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
	local function grad(p, a, b) mk("UIGradient", { Color = ColorSequence.new(a, b), Rotation = 90 }, p) end
	-- chunky frame: shadow is a CHILD, never a sibling (black-box class)
	local function chunky(parent, size, pos, color, color2, radius, z)
		local f = mk("Frame", { Size = size, Position = pos, BackgroundColor3 = color,
			BorderSizePixel = 0, ZIndex = z or 40 }, parent)
		corner(f, radius or 16); stroke(f, INK, 3)
		if color2 then grad(f, color2, color) end
		local sh = mk("Frame", { Name = "InnerShade", Size = UDim2.new(1, -8, 0, 10),
			Position = UDim2.new(0, 4, 1, -12), BackgroundColor3 = INK,
			BackgroundTransparency = 0.82, BorderSizePixel = 0, ZIndex = (z or 40) }, f)
		corner(sh, 8)
		return f
	end
	local function txt(parent, s, size, pos, px, color, align, z)
		return mk("TextLabel", { Text = s, Size = size, Position = pos,
			BackgroundTransparency = 1, Font = Enum.Font.GothamBlack, TextSize = px or 15,
			TextColor3 = color or WHITE, TextXAlignment = align or Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center, TextWrapped = true,
			TextStrokeColor3 = INK, TextStrokeTransparency = 0.55, ZIndex = z or 45 }, parent)
	end
	local function btn(parent, s, size, pos, color, color2, px, z)
		local b = mk("TextButton", { Text = s, Size = size, Position = pos,
			BackgroundColor3 = color, BorderSizePixel = 0, Font = Enum.Font.GothamBlack,
			TextSize = px or 15, TextColor3 = WHITE, TextStrokeColor3 = INK,
			TextStrokeTransparency = 0.4, AutoButtonColor = true, ZIndex = z or 46 }, parent)
		corner(b, 14); stroke(b, INK, 3)
		if color2 then grad(b, color2, color) end
		if s ~= "" then COL.buttonArt(b, s, (z or 46) + 1) end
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
		local s = clamp(math.min(vp.X / 1280, vp.Y / 720), 0.42, 1.12)
		uiScale.Scale = s
		return vp, s
	end
	fitScale()

	-- ===== slim distance/feedback chip (Crew D declutter: the
	-- top-centre objective is the ONE objective; this card used to
	-- duplicate step/title/sub/bar under TAKE A JOB/SHOP) =====
	local objCard = chunky(root, UDim2.fromOffset(292, 38), UDim2.new(1, -306, 0, CFG.objY),
		Color3.fromRGB(30, 92, 46), Color3.fromRGB(255, 150, 32), 18, 40) -- leaf-green/autumn chip
	objCard.Name = "WorkerE_Objective"
	local objStep = txt(objCard, "STEP 1/3", UDim2.fromOffset(104, 24), UDim2.fromOffset(12, 6), 14, GOLD)
	local objDist = txt(objCard, "", UDim2.fromOffset(78, 26), UDim2.fromOffset(202, 6), 13,
		Color3.fromRGB(160, 255, 200), Enum.TextXAlignment.Right)
	local objTitle = txt(objCard, CFG.objStart, UDim2.fromOffset(268, 30), UDim2.fromOffset(12, 28), 17, WHITE)
	local objSub = txt(objCard, "", UDim2.fromOffset(186, 26), UDim2.fromOffset(12, 6), 13,
		Color3.fromRGB(205, 220, 245))
	local objBarBack = mk("Frame", { Size = UDim2.fromOffset(268, 10), Position = UDim2.fromOffset(12, 78),
		BackgroundColor3 = Color3.fromRGB(20, 26, 54), BorderSizePixel = 0, ZIndex = 44 }, objCard)
	corner(objBarBack, 5)
	local objBar = mk("Frame", { Size = UDim2.new(0.05, 0, 1, 0), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = GREEN,
		BorderSizePixel = 0, ZIndex = 45 }, objBarBack)
	corner(objBar, 5)
	local objHit = mk("TextButton", { Text = "", Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1, ZIndex = 47 }, objCard)
	objStep.Visible = false; objTitle.Visible = false; objBarBack.Visible = false
	objSub.TextTruncate = Enum.TextTruncate.AtEnd -- Crew D: feedback line truncates cleanly, never spills the chip
	local objFeedbackUntil = 0 -- hire/fire/tracking feedback hold (tick used to overwrite it in ~0.1s)

	-- ===== left icon rail =====
	local railPos = CFG.railSide == "right" and UDim2.new(1, -68, 0, CFG.railY) or UDim2.fromOffset(10, CFG.railY)
	local rail = mk("Frame", { Name = "WorkerE_Rail", Size = UDim2.fromOffset(58, 5 * 58),
		Position = railPos, BackgroundTransparency = 1, ZIndex = 40 }, root)
	local railBtns = {}
	local function railBtn(i, glyph, labelText, color, color2)
		local b = btn(rail, "", UDim2.fromOffset(54, 54), UDim2.fromOffset(0, (i - 1) * 58), color, color2, 15, 41)
		b.Name = "Rail_" .. labelText
		COL.buttonArt(b, labelText, 47)
		txt(b, labelText, UDim2.fromOffset(54, 16), UDim2.fromOffset(0, 36), #labelText > 7 and 8 or 10, WHITE, Enum.TextXAlignment.Center, 48)
		railBtns[labelText] = b
		return b
	end
	railBtn(1, "", CFG.tab1, GREEN, Color3.fromRGB(120, 255, 170))
	railBtn(2, "", CFG.tab2, Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255))
	railBtn(3, "", "MAP", Color3.fromRGB(64, 196, 255), Color3.fromRGB(150, 230, 255))
	railBtn(4, "…", "TALK", Color3.fromRGB(255, 110, 199), Color3.fromRGB(255, 170, 225))
	railBtn(5, "", "TRAIL", Color3.fromRGB(255, 170, 0), Color3.fromRGB(255, 215, 90))

	-- ===== minimap (next to rail; landmarks from real workspace parts) =====
	local mapPos = CFG.railSide == "right" and UDim2.new(1, -236, 0, CFG.railY) or UDim2.fromOffset(72, CFG.railY)
	local mapCard = chunky(root, UDim2.fromOffset(152, 168), mapPos,
		Color3.fromRGB(24, 60, 44), Color3.fromRGB(36, 92, 64), 18, 40)
	mapCard.Name = "WorkerE_Minimap"
	txt(mapCard, "MAP", UDim2.fromOffset(60, 20), UDim2.fromOffset(10, 4), 13, GOLD)
	local mapRange = txt(mapCard, "220m", UDim2.fromOffset(70, 20), UDim2.fromOffset(72, 4), 11,
		Color3.fromRGB(190, 240, 210), Enum.TextXAlignment.Right)
	local mapPlot = mk("Frame", { Size = UDim2.fromOffset(136, 132), Position = UDim2.fromOffset(8, 28),
		BackgroundColor3 = Color3.fromRGB(52, 130, 84), BorderSizePixel = 0, ZIndex = 42,
		ClipsDescendants = true }, mapCard)
	corner(mapPlot, 12); stroke(mapPlot, INK, 2)
	for i = 1, 3 do -- road grid
		mk("Frame", { Size = UDim2.fromOffset(136, 7), Position = UDim2.fromOffset(0, i * 33),
			BackgroundColor3 = Color3.fromRGB(90, 92, 105), BorderSizePixel = 0, ZIndex = 42 }, mapPlot)
		mk("Frame", { Size = UDim2.fromOffset(7, 132), Position = UDim2.fromOffset(i * 34, 0),
			BackgroundColor3 = Color3.fromRGB(90, 92, 105), BorderSizePixel = 0, ZIndex = 42 }, mapPlot)
	end
	local function mapDot(color, size, glyph)
		local d = mk("Frame", { Size = UDim2.fromOffset(size, size), Position = UDim2.fromOffset(68, 66), BackgroundColor3 = color,
			BorderSizePixel = 0, ZIndex = 46, AnchorPoint = Vector2.new(0.5, 0.5) }, mapPlot)
		corner(d, 99); stroke(d, INK, 2)
		if glyph then txt(d, glyph, UDim2.fromScale(1, 1), UDim2.fromOffset(0, -1), 11, WHITE, Enum.TextXAlignment.Center, 47) end
		return d
	end
	local mapPlayer = mapDot(Color3.fromRGB(64, 196, 255), 18, "▲")
	local mapTarget = mapDot(GREEN, 16, "★")
	local mapMarks = {}
	for i = 1, 8 do mapMarks[i] = mapDot(GOLD, 11, nil) end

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
	local tabs = { CFG.tab1, CFG.tab2, CFG.tab3 }
	for i, t in ipairs(tabs) do
		tabBtns[t] = btn(panel, t, UDim2.fromOffset(140, 44), UDim2.fromOffset(18 + (i - 1) * 150, 82),
			ACCENT, ACCENT2, 16, 64)
	end
	local search = mk("TextBox", { Name = "WorkerE_Search", Text = "", PlaceholderText = "Search…",
		Size = UDim2.fromOffset(128, 44), Position = UDim2.fromOffset(468, 82),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 15,
		TextColor3 = INK, PlaceholderColor3 = Color3.fromRGB(150, 145, 170), ZIndex = 64,
		ClearTextOnFocus = false }, panel)
	corner(search, 14); stroke(search, INK, 3)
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
	local cardPortrait = portrait(card, UDim2.fromOffset(18, 18), 104, 7, 71)
	local cardName = txt(card, "—", UDim2.fromOffset(196, 52), UDim2.fromOffset(136, 16), 21, INK, Enum.TextXAlignment.Left, 72)
	local cardRole = txt(card, "—", UDim2.fromOffset(196, 24), UDim2.fromOffset(136, 66), 14, ACCENT, Enum.TextXAlignment.Left, 72)
	local cardStars = stars(card, UDim2.fromOffset(136, 92), 3, 20, 72)
	local cardBars = mk("Frame", { Size = UDim2.fromOffset(312, 96), Position = UDim2.fromOffset(18, 140),
		BackgroundTransparency = 1, ZIndex = 71 }, card)
	local cardMatch = txt(card, "Match 0%", UDim2.fromOffset(312, 30), UDim2.fromOffset(18, 244), 19,
		Color3.fromRGB(24, 150, 80), Enum.TextXAlignment.Center, 72)
	local matchBack = mk("Frame", { Size = UDim2.fromOffset(312, 16), Position = UDim2.fromOffset(18, 278),
		BackgroundColor3 = Color3.fromRGB(225, 218, 200), BorderSizePixel = 0, ZIndex = 71 }, card)
	corner(matchBack, 8); stroke(matchBack, INK, 2)
	local matchFill = mk("Frame", { Size = UDim2.new(0.5, 0, 1, 0), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = GREEN,
		BorderSizePixel = 0, ZIndex = 72 }, matchBack)
	corner(matchFill, 8)
	local cardNote = txt(card, "", UDim2.fromOffset(312, 44), UDim2.fromOffset(18, 304), 13,
		Color3.fromRGB(90, 85, 120), Enum.TextXAlignment.Center, 72)
	local offerBtn = btn(card, "TRACK", UDim2.fromOffset(104, 54), UDim2.fromOffset(18, 382), GREEN,
		Color3.fromRGB(120, 255, 170), 17, 73)
	local assignBtn = btn(card, "ASSIGN", UDim2.fromOffset(104, 54), UDim2.fromOffset(130, 382),
		Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255), 17, 73)
	local leaveBtn = btn(card, "LEAVE", UDim2.fromOffset(104, 54), UDim2.fromOffset(242, 382),
		Color3.fromRGB(255, 92, 92), Color3.fromRGB(255, 150, 120), 17, 73)

	-- dialogue box
	local dlg = chunky(hidden, UDim2.fromOffset(740, 158), UDim2.new(0.5, -370, 1, -178),
		Color3.fromRGB(30, 34, 78), Color3.fromRGB(52, 62, 130), 20, 70)
	dlg.Name = "WorkerE_Dialogue"; dlg.Visible = false
	local nameTag = chunky(dlg, UDim2.fromOffset(340, 40), UDim2.fromOffset(18, 14), ACCENT, ACCENT2, 12, 72)
	txt(nameTag, CFG.npcName, UDim2.fromOffset(324, 40), UDim2.fromOffset(12, 0), 18, WHITE, Enum.TextXAlignment.Left, 73)
	local dlgText = txt(dlg, "", UDim2.fromOffset(700, 64), UDim2.fromOffset(22, 60), 19, WHITE, Enum.TextXAlignment.Left, 72)
	dlgText.TextYAlignment = Enum.TextYAlignment.Top
	local skipBtn = btn(dlg, "SKIP ▸▸", UDim2.fromOffset(130, 44), UDim2.fromOffset(444, 106),
		Color3.fromRGB(90, 100, 160), Color3.fromRGB(140, 155, 220), 14, 73)
	local nextBtn = btn(dlg, "NEXT ▸", UDim2.fromOffset(150, 44), UDim2.fromOffset(584, 106), GREEN,
		Color3.fromRGB(120, 255, 170), 15, 73)
	local dlgHit = mk("TextButton", { Text = "", Size = UDim2.new(1, -40, 0, 96),
		Position = UDim2.fromOffset(16, 8), BackgroundTransparency = 1, ZIndex = 71 }, dlg)

	-- proximity talk chip (HUD, hidden until near an NPC)
	local chip = chunky(root, UDim2.fromOffset(300, 46), UDim2.new(0.5, -150, 1, -238),
		Color3.fromRGB(38, 48, 92), Color3.fromRGB(64, 84, 150), 16, 40)
	chip.Name = "WorkerE_TalkChip"; chip.Visible = false
	local chipText = txt(chip, "Hold E — Talk", UDim2.fromOffset(284, 46), UDim2.fromOffset(8, 0), 16,
		WHITE, Enum.TextXAlignment.Center, 45)

	-- ===== data adapters (real state; CFG.kind = "jobs" | "soap") =====
	local trackedName, roleOf, trailOn = nil, {}, true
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
				note = "CONTRACTS only tracks work. To start, use TAKE A JOB (top-right).",
				role = j.tier == "big" and "Big project" or "Quick job" }
		end
		return rows
	end
	-- hiring board: named candidates, stars/speed/skill/stamina/wage,
	-- HIRE / FIRE / ASSIGN. REAL server crew: hires persist in the
	-- DataStore, server models work at your job site, wage is paid
	-- at job finish only for crew who actually worked (QUICK = wage,
	-- BIG = wage x6, total capped 35% of your share).
	local CANDIDATES = { "Alex R.", "Jordan M.", "Sam K.", "Riley T.",
		"Casey L.", "Jamie P.", "Taylor W.", "Morgan D." }
	local hired = {} -- legacy name map, rebuilt from server state in crewRows()
	local function candStats(i)
		local h = (i * 37 + CFG.npcSeed * 11) % 97
		local speed = 2 + (h % 4)
		local skill = 2 + (math.floor(h / 4) % 4)
		local stamina = 2 + (math.floor(h / 16) % 4)
		local starsN = clamp(math.floor((speed + skill + stamina) / 3 + 0.5), 1, 5)
		return speed, skill, stamina, starsN
	end
	local function workerRow(i, isHired, soapSlot)
		local name = CANDIDATES[i]
		local speed, skill, stamina, starsN = candStats(i)
		local wage = soapSlot and (WORKER_COST[soapSlot] or 0) or (speed + skill + stamina) * 5
		local role = (hired[name] and hired[name].role) or roleOf[name]
			or CFG.roles[(i - 1) % #CFG.roles + 1]
		local srv = (not soapSlot) and state and state.workerDefs and state.workerDefs[i]
		if srv then -- server is truth: stats, wage, hired, assigned role
			name, speed, skill, stamina = srv.name or name, srv.speed or speed,
				srv.skill or skill, srv.stamina or stamina
			wage, role, isHired = srv.wage or wage, srv.role or role, srv.hired == true
			starsN = clamp(math.floor((speed + skill + stamina) / 3 + 0.5), 1, 5)
		end
		local lvl = state and tonumber(state.level) or 1
		return { name = name, id = i, seed = i * 7 + 3, worker = true, hired = isHired,
			soapSlot = soapSlot, wage = wage,
			sub = (isHired and "HIRED" or "Candidate") .. "  •  " .. role ..
				(soapSlot and ("  •  hire $" .. fmtN(wage)) or ("  •  wage $" .. wage .. "/job")),
			mini = string.format("SPD %d/5   SKL %d/5   STA %d/5", speed, skill, stamina),
			stars = starsN,
			bars = { { "Speed", speed / 5 }, { "Skill", skill / 5 },
				{ "Stamina", stamina / 5 }, { "Wage", clamp(wage / (soapSlot and 140000 or 90), 0.06, 1) } },
			match = isHired and 100 or clamp(96 - math.floor(wage / (soapSlot and 4000 or 4)) + lvl, 30, 98),
			matchLabel = isHired and "On your crew" or "Acceptance",
			action = isHired and "FIRE" or "HIRE", action2 = "ASSIGN",
			note = soapSlot and "HIRE/FIRE runs through the factory (real cost + auto rate). ASSIGN sets their station role."
				or string.format("Real crew: saved to your account, works at your job site as %s (Blower herds to tarp, Raker pulls wet/twig, Bagger bags piles, Mulcher bags directly). Wage $%d/QUICK, $%d/BIG, paid at finish only if they cleared or bagged leaves (crew total capped at 35%% of your pay). ASSIGN cycles role. They rest on stamina and stop clearing at 92%% so you land the finish.", role, wage, wage * 6),
			role = role }
	end
	local function crewRows()
		local rows = {}
		if CFG.kind == "soap" then
			if not state then return rows end
			local n = tonumber(state.workers) or 0
			for i = 1, 5 do rows[#rows + 1] = workerRow(i, i <= n, i) end
			return rows
		end
		hired = {}
		local hiredCount = 0
		if state and state.workerDefs then
			for _, def in ipairs(state.workerDefs) do
				if def.hired then hired[def.name] = { role = def.role }; hiredCount += 1 end
			end
		end
		for i = 1, #CANDIDATES do
			local srv = state and state.workerDefs and state.workerDefs[i]
			local isH = srv and srv.hired == true
			if isH or hiredCount < 3 then rows[#rows + 1] = workerRow(i, isH, nil) end
		end
		return rows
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
			sub = "Lv " .. lvl .. "  •  " .. (state and state.jobsDone or 0) .. " jobs done  •  $" ..
				fmtN(state and state.coins or 0),
			stars = clamp(1 + math.floor(lvl / 3), 1, 5),
			bars = { { "XP", clamp(xp / math.max(xpNext, 1), 0.03, 1) },
				{ "Level", clamp(lvl / 20, 0.08, 1) },
				{ "Jobs", clamp((state and tonumber(state.jobsDone) or 0) / 40, 0.05, 1) } },
			match = clamp(math.floor(100 * xp / math.max(xpNext, 1)), 0, 100), matchLabel = "To next level",
			action = "TRACK", note = "Bars read live from your saved progress.", role = CFG.roles[1] }
		return rows
	end
	local function rowsFor(tab)
		if tab == CFG.tab1 then return jobRows()
		elseif tab == CFG.tab2 then return crewRows()
		else return statRows() end
	end

	-- ===== panel / card / dialogue behaviour =====
	local curRow = nil
	local function showOnly(which) -- which: "panel" | "card" | "dlg" | nil
		-- one-modal: WORKERS/card/dialogue never stack over main panels
		if which ~= nil then
			local pg = plr:FindFirstChildOfClass("PlayerGui")
			if pg then for _, d in ipairs(pg:GetDescendants()) do
				if d.Name == "JobsPanel" or d.Name == "ShopPanel"
					or d.Name == "SettingsPanel" or d.Name == "DeepHowToCard"
					or d.Name == "R8_TrophiesPanel" or d.Name == "R8_AccessPanel"
					or d.Name == "DeepHowToBackdrop" then d.Visible = false end
			end end
		end
		hidden.Visible = which ~= nil
		panel.Visible = which == "panel"
		card.Visible = which == "card"
		dlg.Visible = which == "dlg"
	end
	-- UI13 parity (PW proof game): FIRE is one tap next to ASSIGN and
	-- forfeits the hire cost -- two-tap SURE? confirm, 6s window,
	-- armed label on card + list row, visibly expires (rebuild).
	local fireArm = { id = nil, at = -9, window = 6 }
	local function fireArmedFor(row)
		return row and row.worker and row.hired
			and fireArm.id == (row.workerId or row.id)
			and os.clock() - fireArm.at <= fireArm.window
	end
	local function armFire(row)
		fireArm.id, fireArm.at = (row.workerId or row.id), os.clock()
		objSub.Text = "Fire " .. row.name .. "? Wages for leaves they already cleared are still due at finish. Tap SURE? to confirm."; objFeedbackUntil = os.clock() + 3
		if card.Visible and curRow
			and (curRow.workerId or curRow.id) == fireArm.id then
			offerBtn.Text = "SURE?"
		end
		local armedId = fireArm.id
		task.delay(fireArm.window + 0.05, function()
			if fireArm.id ~= armedId
				or os.clock() - fireArm.at <= fireArm.window then return end
			fireArm.id = nil
			if card.Visible and curRow
				and (curRow.workerId or curRow.id) == armedId then
				offerBtn.Text = curRow.action or "FIRE"
			end
			if panel.Visible and fireArm.rebuild then fireArm.rebuild() end
		end)
		return true -- armed only: caller keeps the card open
	end
	local function openCard(row)
		curRow = row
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
		offerBtn.Text = fireArmedFor(row) and "SURE?" or (row.action or "TRACK")
		offerBtn.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92) or GREEN
		assignBtn.Visible = row.worker == true
		assignBtn.BackgroundColor3 = (row.worker and not row.hired)
			and Color3.fromRGB(120, 125, 145) or Color3.fromRGB(139, 92, 246) -- greyed until hired (PW parity)
		showOnly("card")
	end
	local function doAction(row, which)
		if not row then return end
		if row.worker and which == "assign" then
			if row.hired and remotes.WorkerAction then remotes.WorkerAction:FireServer("assign", row.id) end -- was firing assign for candidates
			objSub.Text = row.hired and (row.name .. " role cycling - server confirms")
				or ("Hire " .. row.name .. " first, then ASSIGN")
			objFeedbackUntil = os.clock() + 3
			return
		end
		if row.worker then
			if row.hired and not fireArmedFor(row) then return armFire(row) end
			fireArm.id = nil
			if CFG.kind == "soap" then
				ActionR:FireServer(row.hired and "fire" or "hire")
				objSub.Text = row.hired and ("Fired " .. row.name) or ("Hiring " .. row.name .. "…"); objFeedbackUntil = os.clock() + 3
				return
			end
			if remotes.WorkerAction then
				remotes.WorkerAction:FireServer(row.hired and "fire" or "hire", row.id)
			end
			objSub.Text = row.hired and ("Firing " .. row.name .. " - server confirms")
				or ("Hiring " .. row.name .. " (" .. row.role .. ", $" .. row.wage
					.. "/QUICK, $" .. (row.wage * 6) .. "/BIG at finish)")
			objFeedbackUntil = os.clock() + 3
			return
		end
		trackedName = row.name
		objSub.Text = "Tracking: " .. row.name .. " — tap TAKE A JOB to start it (arrows guide you on site)"; objFeedbackUntil = os.clock() + 3
	end
	-- row pool: buttons are created ONCE and reused (rebuilds never
	-- spawn new buttons -- perf + click-sweep safety)
	local rowPool, emptyRow, emptyLabel = {}, nil, nil
	local rebuildList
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
		slot.mini = txt(r, "", UDim2.fromOffset(240, 22), UDim2.fromOffset(208, 58), 13, ACCENT, Enum.TextXAlignment.Left, 64)
		local hit = mk("TextButton", { Text = "", Size = UDim2.new(1, -250, 1, 0), Position = UDim2.fromOffset(0, 0),
			BackgroundTransparency = 1, ZIndex = 65 }, r)
		hit.MouseButton1Click:Connect(function() if slot.row then openCard(slot.row) end end)
		slot.act = btn(r, "", UDim2.fromOffset(104, 52), UDim2.new(1, -226, 0, 17), GREEN,
			Color3.fromRGB(120, 255, 170), 16, 66)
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
		fireArm.rebuild = rebuildList -- FIRE arm expiry refresh
		local q = string.lower(search.Text or "")
		local rows = rowsFor(curTab)
		local shown = {}
		for _, row in ipairs(rows) do
			if q == "" or string.find(string.lower(row.name .. " " .. row.sub), q, 1, true) then
				shown[#shown + 1] = row
			end
		end
		for i = 1, math.max(#shown, #rowPool) do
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
				slot.act.Text = fireArmedFor(row) and "SURE?" or row.action
				slot.act.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92) or GREEN
				slot.act.Size = UDim2.fromOffset(row.action2 and 104 or 158, 52)
				slot.act.Position = UDim2.new(1, row.action2 and -226 or -172, 0, 17)
				slot.act2.Visible = row.action2 ~= nil
				slot.act2.BackgroundColor3 = (row.worker and not row.hired)
					and Color3.fromRGB(120, 125, 145) or Color3.fromRGB(139, 92, 246)
			end
		end
		if #shown == 0 then
			if not emptyRow then
				emptyRow = chunky(list, UDim2.new(1, -14, 0, 64), UDim2.fromOffset(0, 0), WHITE, nil, 16, 62)
				emptyRow.LayoutOrder = 1
				emptyLabel = txt(emptyRow, "", UDim2.new(1, -32, 0, 64), UDim2.fromOffset(16, 0), 16, INK, Enum.TextXAlignment.Center, 64)
			end
			emptyRow.Visible = true
			emptyLabel.Text = #rows == 0 and "Waiting for server…" or "No matches — clear the search."
		elseif emptyRow then
			emptyRow.Visible = false
		end
		for t, b in pairs(tabBtns) do
			b.BackgroundColor3 = (t == curTab) and GREEN or ACCENT
		end
	end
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
	offerBtn.MouseButton1Click:Connect(function() if not doAction(curRow) then showOnly(nil) end end) -- armed FIRE keeps card open
	assignBtn.MouseButton1Click:Connect(function()
		doAction(curRow, "assign")
		if curRow then cardRole.Text = curRow.role end
	end)
	leaveBtn.MouseButton1Click:Connect(function() showOnly(nil) end)
	objHit.MouseButton1Click:Connect(function() openPanel(CFG.tab1) end)
	railBtns[CFG.tab1].MouseButton1Click:Connect(function() openPanel(CFG.tab1) end)
	railBtns[CFG.tab2].MouseButton1Click:Connect(function() openPanel(CFG.tab2) end)
	railBtns["MAP"].MouseButton1Click:Connect(function() mapCard.Visible = not mapCard.Visible end)
	railBtns["TRAIL"].MouseButton1Click:Connect(function()
		trailOn = not trailOn
		railBtns["TRAIL"].BackgroundColor3 = trailOn and Color3.fromRGB(255, 170, 0) or Color3.fromRGB(120, 125, 145)
	end)

	-- dialogue typewriter
	local dlgIdx, dlgShown, dlgFull, dlgLen = 1, 0, "", 0
	local function dlgLine(i)
		dlgIdx = i
		dlgFull = CFG.lines[clamp(i, 1, #CFG.lines)]
		dlgLen = utf8.len(dlgFull) or #dlgFull
		dlgShown = 0
		dlgText.Text = dlgFull
		dlgText.MaxVisibleGraphemes = 0
		nextBtn.Text = (i >= #CFG.lines) and "DONE ✓" or "NEXT ▸"
	end
	local function openDlg()
		showOnly("dlg")
		dlgLine(1)
	end
	local function dlgAdvance()
		if dlgShown < dlgLen then
			dlgShown = dlgLen
			dlgText.MaxVisibleGraphemes = dlgLen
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
			if dlg.Visible and dlgShown < dlgLen then
				dlgShown = math.min(dlgLen, dlgShown + 2)
				dlgText.MaxVisibleGraphemes = dlgShown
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
		if os.clock() - lmAt < 3 then return end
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
			if #landmarks >= 8 then break end
		end
	end
	-- No physical job board (Bobby Jan 1): at the hub with no job
	-- there is no trail target -- the objective card points at the
	-- TAKE A JOB tab. Trail only ever aims at unfinished work.
	local function hubTrailTarget() return nil end
	local function targetPos()
		if CFG.kind == "soap" then
			if not state then return nil end
			local ox = state.plotX or 0
			if state.stage == "carry" then return Vector3.new(ox, 4, 30) end
			return Vector3.new(ox - 6, 5, -2)
		end
		if state and state.job and state.location == "site" then
			-- On site: nearest unfinished task (server-sampled
			-- job.remaining), NEVER job.pos -- that is the entry sign
			-- and pointing back at it while working was the bug (PW
			-- parity). None left = no trail/distance/minimap dot.
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local best, bestD2 = nil, nil
			for _, r in ipairs(state.job.remaining or {}) do
				if type(r) == "table" and r.x and r.z then
					local d2 = hrp and ((r.x - hrp.Position.X) ^ 2
						+ (r.z - hrp.Position.Z) ^ 2) or 0
					if not bestD2 or d2 < bestD2 then best, bestD2 = r, d2 end
				end
			end
			if best then return Vector3.new(best.x, best.y or 4, best.z) end
			return nil
		end
		-- CrewA: no job.pos fallback -- that is the entry sign;
		-- off-site there is no trail target (Painting parity).
		-- Trail only ever aims forward at nearest unfinished work.
		return hubTrailTarget()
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
		if not state then return 1, 3, CFG.objStart, "Waiting for server…", 0.05 end
		if state.job then
			local pct = tonumber(state.job.pct) or 0
			local finish = tonumber(state.job.finishPct) or 90
			if pct >= finish then
				return 3, 3, "FINISH the job!", string.format("%.1f%% clean — collect your pay", pct), 1
			end
			return 2, 3, CFG.objWork .. " " .. tostring(state.job.name or "the job"),
				string.format("%.1f%% done — finish at %.0f%%", pct, finish), clamp(pct / 100, 0.03, 1)
		end
		-- starter-buy step first, matching the top objective line
		if (state.jobsDone or 0) == 0 and state.tiers
			and (state.tiers.tank or 0) == 0 and (state.coins or 0) >= 300 then
			return 1, 3, "SHOP: Tank (300)",
				"Starter coins — then TAKE A JOB, QUICK yard", 0.08
		end
		return 1, 3, CFG.objStart,
			trackedName and ("Tracking: " .. trackedName .. " — TAKE A JOB to start") or CFG.objSub, 0.08
	end

	-- CHEVRON TRAIL: two angled bars per marker forming a >, flowing
	-- toward the tracked target (client-only, non-collide/query/touch)
	local arrows = {}
	local arrowFolder = mk("Folder", { Name = "WorkerE_Trail" }, workspace)
	for i = 1, 9 do
		local chev = {}
		for _, side in ipairs({ "l", "r" }) do
			chev[side] = mk("Part", { Name = "Chevron" .. i .. side,
				Size = Vector3.new(0.58, 0.4, 2.0),
				Color = GREEN, Material = Enum.Material.Neon, Anchored = true,
				CanCollide = false, CanQuery = false, CanTouch = false,
				CastShadow = false, Transparency = 1 }, arrowFolder)
		end
		arrows[i] = chev
	end
	local eHeldAt, nearNpc = nil, nil
	if UIS.InputBegan then UIS.InputBegan:Connect(function(input, processed)
		if input.KeyCode == Enum.KeyCode.Escape and hidden.Visible then showOnly(nil) return end -- Escape before processed
		if processed then return end
		if input.KeyCode == Enum.KeyCode.E then eHeldAt = os.clock() end
		if input.KeyCode == Enum.KeyCode.M then
			if panel.Visible then showOnly(nil) else openPanel(curTab) end
		end
		if input.KeyCode == Enum.KeyCode.T then openDlg() end
	end) end
	if UIS.InputEnded then UIS.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.E then eHeldAt = nil end
	end) end

	local tickN = 0
	local function onTick()
		tickN += 1
		if tickN % 6 ~= 0 then return end -- ~10 Hz UI refresh
		fitScale()
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local _step, _total, _title, sub, _frac = objective()
		-- Crew D: chip shows sub/feedback + distance only (one objective)
		if os.clock() >= objFeedbackUntil
			and (not trackedName or (state and state.job)) then objSub.Text = sub end
		objCard.Size = UDim2.fromOffset(292, 38)
		objSub.Visible = true
		local tgt = targetPos()
		scanLandmarks()
		-- trail + distance
		if hrp and tgt then
			local dist = (tgt - hrp.Position).Magnitude
			local minD = (state and state.location == "site") and 7 or 14
			objDist.Text = dist > minD and (math.floor(dist) .. "m ▸") or "HERE ✓"
			local flow = (os.clock() * 1.9) % 1
			-- chevron tip meets at local +Z (wing ends ~(0,+0.69) vs
			-- tails (+-1.24,-0.89)); yaw=atan2(dx,dz) maps +Z onto
			-- (dx,dz)/dist, so the tip points AT the target. Verified
			-- Crew-C round (Car/Mining use lookAt with tip at -Z).
			local yaw = math.atan2(tgt.X - hrp.Position.X, tgt.Z - hrp.Position.Z)
			for i, chev in ipairs(arrows) do
				if trailOn and dist > minD then
					local t = ((i - 1 + flow) / #arrows) * 0.9 + 0.05
					local p = hrp.Position:Lerp(tgt, t)
					p = Vector3.new(p.X, hrp.Position.Y - 2.2
						+ math.sin(os.clock() * 5 + i) * 0.2, p.Z)
					local base = CFrame.new(p) * CFrame.Angles(0, yaw, 0)
					local pulse = 0.9 + 0.25 * math.sin(os.clock() * 5 + i)
					for _, side in ipairs({ "l", "r" }) do
						local a = chev[side]
						a.Size = Vector3.new(0.58, 0.4, 2.0 * pulse)
						a.CFrame = base * CFrame.new((side == "l" and -0.62 or 0.62) * pulse, 0, -0.1)
							* CFrame.Angles(0, math.rad(side == "l" and 38 or -38), 0)
						a.Transparency = 0.08 + t * 0.5
					end
				else
					chev.l.Transparency = 1; chev.r.Transparency = 1
				end
			end
		else
			objDist.Text = ""
			for _, chev in ipairs(arrows) do chev.l.Transparency = 1; chev.r.Transparency = 1 end
		end
		-- minimap (player-centred, north-up, 220 stud range)
		if hrp and mapCard.Visible then
			local range = 220
			local function plot(pos)
				local dx = clamp((pos.X - hrp.Position.X) / range, -0.5, 0.5)
				local dz = clamp((pos.Z - hrp.Position.Z) / range, -0.5, 0.5)
				return UDim2.fromOffset(68 + dx * 132, 66 + dz * 128)
			end
			mapPlayer.Position = UDim2.fromOffset(68, 66)
			local cam = workspace.CurrentCamera
			if cam then
				local lv = cam.CFrame.LookVector
				mapPlayer.Rotation = math.deg(math.atan(lv.X, -lv.Z))
			end
			if tgt then
				mapTarget.Visible = true
				mapTarget.Position = plot(tgt)
			else
				mapTarget.Visible = false
			end
			for i, d in ipairs(mapMarks) do
				local lm = landmarks[i]
				if lm then
					d.Visible = true
					d.Position = plot(lm.pos)
				else
					d.Visible = false
				end
			end
		end
		-- proximity talk (hold E)
		nearNpc = nil
		if hrp then
			for _, lm in ipairs(landmarks) do
				if CFG.npcParts[lm.name] and (lm.pos - hrp.Position).Magnitude < 16 then
					nearNpc = lm.name
					break
				end
			end
		end
		chip.Visible = nearNpc ~= nil and not hidden.Visible
		if nearNpc then
			chipText.Text = "Hold E — Talk to " .. CFG.npcShort
			if eHeldAt and os.clock() - eHeldAt > 0.4 then
				eHeldAt = nil
				openDlg()
			end
		end
		if panel.Visible and tickN % 60 == 0 then rebuildList() end
	end
	if RunService.Heartbeat then
		RunService.Heartbeat:Connect(onTick)
	else
		task.spawn(function() while true do task.wait(0.1); onTick() end end)
	end
	print("[WorkerE] UI overlay ready: objective/dialogue/card/panel/rail/trail/minimap")
end)()

-- DEEP-UI leaf (2026-12-31): playful clear HOW-TO button + card
-- (hidden default, no black box), brighter objective chevron trail.
-- Worker cards/dialogue/objective card already in WorkerE overlay above.
;(function()
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
if not player then return end
local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
if not guiParent or guiParent:FindFirstChild("DeepUI") then return end
local gui = Instance.new("ScreenGui"); gui.Name = "DeepUI"; gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false; gui.Parent = guiParent
-- responsive: unscaled 460px card overflowed phone widths
local uiScale = Instance.new("UIScale"); uiScale.Parent = gui
local function fitDeepUI()
  local cam = workspace.CurrentCamera
  if cam then
    local vp = cam.ViewportSize
    uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.52, 1)
  end
end
fitDeepUI()
pcall(function()
  workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitDeepUI)
end)
local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o end
local function stroke(o, col, th) local s = Instance.new("UIStroke"); s.Color = col; s.Thickness = th or 3; s.Parent = o end
local btn = Instance.new("TextButton"); btn.Name = "DeepHowToBtn"
btn.Size = UDim2.fromOffset(196, 56); btn.Position = UDim2.new(0, 72, 0, 384) -- under minimap, clear of tutorial card + fuel tank
btn.BackgroundColor3 = Color3.fromRGB(255,128,32); btn.TextColor3 = Color3.fromRGB(255,255,255)
btn.Font = Enum.Font.GothamBlack; btn.TextSize = 20; btn.Text = "HOW TO PLAY"
btn.AutoButtonColor = true; btn.BorderSizePixel = 0; btn.Parent = gui; corner(btn, 16); stroke(btn, Color3.fromRGB(24,34,52), 3)
local card = Instance.new("Frame"); card.Name = "DeepHowToCard"; card.Visible = false
card.Size = UDim2.fromOffset(460, 330); card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5); card.BackgroundColor3 = Color3.fromRGB(24,34,52)
card.BorderSizePixel = 0; card.Parent = gui; corner(card, 20); stroke(card, Color3.fromRGB(255,196,64), 4)
local head = Instance.new("TextLabel"); head.Size = UDim2.new(1, -24, 0, 52)
head.Position = UDim2.fromOffset(12, 10); head.BackgroundTransparency = 1
head.Font = Enum.Font.GothamBlack; head.TextSize = 26; head.TextColor3 = Color3.fromRGB(255,214,92)
head.Text = "LEAF BLOWER - HOW TO PLAY"; head.Parent = card
local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 0, 196)
body.Position = UDim2.fromOffset(18, 66); body.BackgroundTransparency = 1
body.Font = Enum.Font.GothamBold; body.TextSize = 19; body.TextColor3 = Color3.fromRGB(245,240,228)
body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
body.TextYAlignment = Enum.TextYAlignment.Top
body.Text = table.concat({
    "1. SHOP Tank (300 starter coins) first.",
    "2. Then TAKE A JOB (top-right): QUICK yard, BIG later.",
    "3. Hold LEFT CLICK: herd leaves onto a TARP, then bag it.",
    "4. Hold E to talk / use prompts. T = dialogue.",
    "5. WORKERS button: hire helpers, check stars + stats,",
    "    then HIRE / ASSIGN with the big clear buttons."
  }, "\n")
body.Parent = card
local close = Instance.new("TextButton"); close.Name = "DeepHowToClose"
close.Size = UDim2.fromOffset(190, 56); close.AnchorPoint = Vector2.new(0.5, 1)
close.Position = UDim2.new(0.5, 0, 1, -16); close.BackgroundColor3 = Color3.fromRGB(44,190,96)
close.TextColor3 = Color3.fromRGB(255,255,255); close.Font = Enum.Font.GothamBlack
close.TextSize = 22; close.Text = "GOT IT - GO!"; close.BorderSizePixel = 0; close.Parent = card
corner(close, 16); stroke(close, Color3.fromRGB(24,34,52), 3)
local backdrop = Instance.new("TextButton"); backdrop.Name = "DeepHowToBackdrop"
backdrop.Size = UDim2.fromScale(1, 1); backdrop.Text = ""
backdrop.BackgroundColor3 = Color3.fromRGB(8, 14, 22)
backdrop.BackgroundTransparency = 0.45; backdrop.BorderSizePixel = 0
backdrop.AutoButtonColor = false; backdrop.Visible = false
backdrop.ZIndex = 1; backdrop.Parent = gui
card.ZIndex = 2
local function setCard(v) card.Visible = v; backdrop.Visible = v end
btn.Activated:Connect(function() local open = not card.Visible; if open then local pg = player:FindFirstChildOfClass("PlayerGui"); if pg then for _, d in ipairs(pg:GetDescendants()) do if d.Name == "JobsPanel" or d.Name == "ShopPanel" or d.Name == "SettingsPanel" or d.Name == "WorkerE_Hidden" or d.Name == "R8_TrophiesPanel" or d.Name == "R8_AccessPanel" then d.Visible = false end end end end; setCard(open) end) -- one modal
close.Activated:Connect(function() setCard(false) end)
backdrop.Activated:Connect(function() setCard(false) end)
local UIS2 = game:GetService("UserInputService")
if UIS2.InputBegan then UIS2.InputBegan:Connect(function(input)
  if input.KeyCode == Enum.KeyCode.Escape and card.Visible then setCard(false) end
end) end
-- bright green objective chevrons (client-only, non-collide)
local chevs = {}
for i = 1, 8 do
  local p = Instance.new("Part"); p.Name = "DeepTrailChevron"
  p.Size = Vector3.new(2.6, 0.5, 1.7); p.Shape = Enum.PartType.Wedge
  p.Color = Color3.fromRGB(64, 255, 130); p.Material = Enum.Material.Neon
  p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
  p.Transparency = 0.12; p.Parent = workspace; chevs[i] = p
end
local target = Vector3.new(17, 3, 52)
local function tick()
  local char = player.Character
  local hrp = char and char:FindFirstChild("HumanoidRootPart")
  if not hrp then return end
  local from = hrp.Position
  local dist = (target - from).Magnitude
  -- Disabled duplicate: this wedge trail always aimed at the
  -- hub, including from inside a job site (pointing back
  -- at entry). WorkerE chevrons cover hub + nearest-task on site.
  local show = false
  for i, p in ipairs(chevs) do
    p.Transparency = show and 0.12 or 1
    if show then
      local t = (i / (#chevs + 1))
      local pos = from:Lerp(target, t)
      local bob = math.abs(math.sin(os.clock() * 4 - i * 0.7)) * 0.7
      p.CFrame = CFrame.lookAt(Vector3.new(pos.X, 1.6 + bob, pos.Z),
        Vector3.new(target.X, 1.6 + bob, target.Z)) * CFrame.Angles(0, math.pi, 0)
    end
  end
end
if RunService.Heartbeat then RunService.Heartbeat:Connect(tick) end
print("[DeepUI] how-to button/card + objective chevron trail ready")
end)()

-- GLOSSY-UI leaf (2026-12-31, RoCode bar: glossy gradient pills,
-- detailed shaded icons, bold outlined text, gloss highlight).
-- Restyles existing + dynamically-created buttons/labels in place;
-- no layout/economy/verb changes. Re-scans for worker-card rows.
;(function()
local Players = game:GetService("Players")
local player = Players.LocalPlayer
if not player then return end
local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
if not guiParent then return end
local INK = Color3.fromRGB(18, 24, 44)
local ICONS = {
  { "JOBS", "▦" }, { "WORKER", "★" }, { "CREW", "★" }, { "MAP", "◎" },
  { "TALK", "…" }, { "TRAIL", "➤" }, { "SHOP", "$" }, { "START", "▶" },
  { "HIRE", "✓" }, { "FIRE", "✕" }, { "ASSIGN", "➜" }, { "SELL", "$" },
  { "HOW TO", "?" }, { "GOT IT", "✓" }, { "NEXT", "▶" }, { "SKIP", "»" },
  { "CLOSE", "✕" }, { "QUEST", "!" }, { "UPGRADE", "⬆" }, { "LEAVE", "↩" },
}
local function lighten(c, f, add)
  return Color3.new(math.min(c.R * f + add, 1), math.min(c.G * f + add, 1), math.min(c.B * f + add, 1))
end
local function darken(c, f) return Color3.new(c.R * f, c.G * f, c.B * f) end
local function styleButton(b)
  if b:GetAttribute("Glossy") then return end
  b:SetAttribute("Glossy", true)
  b.BorderSizePixel = 0
  local seed = 47
  local key = (b.Text or "") .. (b.Name or "")
  for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
  local base = b.BackgroundColor3 or Color3.fromRGB(52, 140, 255)
  -- skip near-transparent / backdrop buttons
  if (b.BackgroundTransparency or 0) > 0.6 then return end
  if not b:FindFirstChildOfClass("UIGradient") then
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new({
      ColorSequenceKeypoint.new(0, lighten(base, 1.45, 0.14)),
      ColorSequenceKeypoint.new(0.48, lighten(base, 1.12, 0.03)),
      ColorSequenceKeypoint.new(0.52, darken(base, 0.92)),
      ColorSequenceKeypoint.new(1, darken(base, 0.66)),
    })
    g.Rotation = 90; g.Parent = b -- vertical pill gloss; leaf art carries the shine, no diagonal streak
  end
  if not b:FindFirstChildOfClass("UICorner") then
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = b
  end
  if not b:FindFirstChildOfClass("UIStroke") then
    local s = Instance.new("UIStroke"); s.Color = INK; s.Thickness = 2.5 + (seed % 3) * 0.5
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; s.Parent = b
  end
  COL.buttonArt(b, b.Text)
  -- bold outlined text
  pcall(function()
    -- keep bespoke per-button font (leaf pile / blower / bag families differ)
    b.TextStrokeColor3 = INK; b.TextStrokeTransparency = 0.25
  end)
end
local function styleLabel(l)
  if l:GetAttribute("Glossy") then return end
  l:SetAttribute("Glossy", true)
  pcall(function()
    if (l.TextSize or 0) >= 14 then
      l.TextStrokeColor3 = INK
      l.TextStrokeTransparency = math.min(l.TextStrokeTransparency or 1, 0.35)
    end
  end)
end
local function scan()
  for _, d in ipairs(guiParent:GetDescendants()) do
    if d:IsA("TextButton") then pcall(styleButton, d)
    elseif d:IsA("TextLabel") and d.Name ~= "GlossIcon" then pcall(styleLabel, d) end
  end
end
scan()
-- style buttons created later too (worker rows hired after 60s were
-- plain): listen for additions, keep a slow rescan as backstop
pcall(function()
  guiParent.DescendantAdded:Connect(function(d)
    if d:IsA("TextButton") then pcall(styleButton, d)
    elseif d:IsA("TextLabel") and d.Name ~= "GlossIcon" then pcall(styleLabel, d) end
  end)
end)
task.spawn(function()
  for _ = 1, 40 do task.wait(1.5); scan() end
  while true do task.wait(20); scan() end
end)
print("[GlossyUI] gradient pills + shaded icons + outlined text applied")
end)()

----------------------------------------------------------------------
-- DEEP-H procedural surface textures (Bobby: "better textures",
-- overdo > underdo): server auto-tags large flat surfaces TexKind
-- by material; client generates stud-space patterns (brick mortar,
-- wood planks+grain, bark ridges, concrete joints, asphalt, grass,
-- dirt, leaf litter, snow sparkle, shingle, metal seams, tile)
-- tinted by part color, Decal per big face, distance-culled
-- (apply <380, remove >520, cap 380). No asset IDs; if
-- EditableImage APIs are off this disables itself and material +
-- geometry lines remain the fallback.
----------------------------------------------------------------------
;(function()
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	local TEX = { cache = {}, applied = {}, count = 0, dead = false }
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
		elseif kind == "wood" then
			local col = math.floor(u / 1.35)
			local fu = (u / 1.35) % 1
			local grain = 0.88 + 0.16 * math.sin(u * 19 + vnoise(u, v, 1.6) * 7)
				+ hash2(col, 4) * 0.14
			if fu < 0.07 then return 0.55, false end
			if hash2(col, math.floor(v / 3.1)) > 0.86
				and math.abs(fu - 0.5) < 0.13 and (v % 3.1) < 0.35 then
				return 0.62 * grain, false
			end
			return grain, false
		elseif kind == "concrete" then
			local joint = (u % 6) < 0.10 or (v % 6) < 0.10
			local agg = 0.90 + hash2(math.floor(u * 6), math.floor(v * 6)) * 0.20
			local stain = 0.88 + vnoise(u, v, 4.5) * 0.24
			if joint then return 0.62 * agg, false end
			if math.abs(vnoise(u, v, 1.35) - 0.5) < 0.006 then return 0.60 * agg, false end
			return agg * stain, false
		elseif kind == "asphalt" then
			local agg = 0.82 + hash2(math.floor(u * 7), math.floor(v * 7)) * 0.36
			local patch = 0.90 + vnoise(u, v, 5.0) * 0.20
			if math.abs(vnoise(u, v, 1.6) - 0.5) < 0.006 then return 0.55 * agg, false end
			return agg * patch, false
		elseif kind == "grass" then
			local patch = 0.78 + vnoise(u, v, 5.5) * 0.5
			local blade = hash2(math.floor(u * 9), math.floor(v * 9))
			if blade > 0.82 then return 1.28 * patch, false end
			if blade < 0.14 then return 0.70 * patch, false end
			return patch, false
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
			local rivet = ((u % 3) < 0.34 or (u % 3) > 2.66) and ((v % 1.7) < 0.20)
			if rivet then return 0.68 * brush, false end
			if seam then return 0.70 * brush, false end
			return brush, false
		elseif kind == "tile" then
			local fu, fv = (u / 2) % 1, (v / 2) % 1
			local vein = math.abs(vnoise(u, v, 2.2) - 0.5) < 0.02 and 0.82 or 1
			if fu < 0.045 or fv < 0.045 then return 0.68, true end
			return (0.96 + hash2(math.floor(u / 2), math.floor(v / 2)) * 0.08) * vein, false
		elseif kind == "stucco" then
			local grain = 0.88 + hash2(math.floor(u * 8), math.floor(v * 8)) * 0.22
			local blotch = 0.92 + vnoise(u, v, 3.2) * 0.16
			return grain * blotch, false
		elseif kind == "bark" then
			local ridge = 0.72 + 0.34 * math.abs(math.sin(u * 5.2 + vnoise(u, v, 2.4) * 6))
			local crack = math.abs(vnoise(u, v, 0.9) - 0.5) < 0.02 and 0.48 or 1
			local knot = hash2(math.floor(u / 2.4), math.floor(v / 3.4)) > 0.9
				and math.abs((u % 2.4) - 1.2) < 0.3 and math.abs((v % 3.4) - 1.7) < 0.4
			return ridge * crack * (knot and 0.55 or 1), false
		elseif kind == "dirt" then
			local clump = 0.74 + vnoise(u, v, 1.7) * 0.52
			local peb = hash2(math.floor(u * 5), math.floor(v * 5))
			if peb > 0.93 then return 1.25 * clump, true end
			if peb < 0.08 then return 0.58 * clump, false end
			return clump, false
		elseif kind == "leaf" then
			local cell = hash2(math.floor(u / 1.5), math.floor(v / 1.5))
			local fu, fv = (u / 1.5) % 1, (v / 1.5) % 1
			local vein = math.abs(fu - fv) < 0.05 and 0.62 or 1
			local edge = (fu < 0.06 or fv < 0.06) and 0.7 or 1
			return (0.72 + cell * 0.62) * vein * edge, cell > 0.86
		elseif kind == "autumn" then -- Crew B: overlapping leaf silhouettes
			local cell = hash2(math.floor(u / 1.9), math.floor(v / 1.9))
			local fu, fv = (u / 1.9) % 1 - 0.5, (v / 1.9) % 1 - 0.5
			local body = (fu * fu) / 0.16 + (fv * fv) / 0.07
			local vein = math.abs(fv) < 0.03 and math.abs(fu) < 0.42 and 0.6 or 1
			if body < 1 then return (0.72 + cell * 0.7) * vein, cell > 0.82 end
			return 0.62 + vnoise(u, v, 2.2) * 0.3, false
		elseif kind == "hazard" then -- DEEP-I: diagonal warning stripes
			local band = ((u + v) % 2.2) < 1.1
			local wear = 0.9 + hash2(math.floor(u * 8), math.floor(v * 8)) * 0.18
			if band then return 0.16 * wear, false end
			return 1.12 * wear, false
		elseif kind == "snow" then
			local drift = 0.9 + vnoise(u, v, 3.6) * 0.18
			local spark = hash2(math.floor(u * 11), math.floor(v * 11))
			if spark > 0.965 then return 1.12, true end
			if spark < 0.05 then return 0.82 * drift, false end
			return drift, false
		end
		return 1, false
	end
	local function imageFor(kind, tint, fw, fh)
		local key = string.format("%s|%d,%d,%d|%d|%d", kind,
			math.floor(tint.R * 255), math.floor(tint.G * 255),
			math.floor(tint.B * 255), math.floor(fw + 0.5), math.floor(fh + 0.5))
		if TEX.cache[key] then return TEX.cache[key] end
		local W = math.clamp(math.floor(fw * 9 / 64 + 0.5) * 64, 64, 512)
		local H = math.clamp(math.floor(fh * 9 / 64 + 0.5) * 64, 64, 512)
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
				local shade, mortar = pattern(kind, u, v)
				local r, g, b
				if mortar then
					r, g, b = 208 * shade, 200 * shade, 188 * shade
				else
					r, g, b = tr * shade, tg * shade, tb * shade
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
	local function bigFaces(part)
		local s = part.Size
		local cand = {
			{ "Front", s.X, s.Y }, { "Back", s.X, s.Y },
			{ "Left", s.Z, s.Y }, { "Right", s.Z, s.Y },
			{ "Top", s.X, s.Z },
		}
		local out = {}
		for _, c in ipairs(cand) do
			if c[2] >= 3.5 and c[3] >= 3.5 and c[2] * c[3] >= 20
				and c[2] <= 110 and c[3] <= 110 then
				out[#out + 1] = c
			end
		end
		table.sort(out, function(a, b) return a[2] * a[3] > b[2] * b[3] end)
		while #out > 3 do table.remove(out) end
		return out
	end
	task.spawn(function()
		local ws = game:GetService("Workspace")
		while not TEX.dead do
			task.wait(2)
			local okRoot, root = pcall(function()
				return player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			end)
			if okRoot and root then
				for part in pairs(TEX.applied) do
					if not part.Parent
						or (part.Position - root.Position).Magnitude > 520 then
						if part.Parent then stripDecals(part) end
						TEX.applied[part] = nil
						TEX.count -= 1
					end
				end
				local cand = {}
				for _, d in ipairs(ws:GetDescendants()) do
					if d:IsA("Part") and not TEX.applied[d] then
						local kind = d:GetAttribute("TexKind")
						if kind and d.Shape == Enum.PartType.Block
							and not d:FindFirstChildOfClass("SurfaceGui") then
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
					if TEX.dead or done >= 32 or TEX.count >= 380 then break end
					local part, kind = e[1], e[2]
					local made = false
					for _, f in ipairs(bigFaces(part)) do
						if not part:FindFirstChild("TexDecal_" .. f[1]) then
							local img = imageFor(kind, part.Color, f[2], f[3])
							if img then
								local decal = Instance.new("Decal")
								decal.Name = "TexDecal_" .. f[1]
								decal.Face = Enum.NormalId[f[1]]
								decal.Transparency = 0.06
								pcall(function()
									decal.ColorMapContent = Content.fromObject(img)
								end)
								decal.Parent = part
								made = true
							end
						end
					end
					if made or #bigFaces(part) == 0 then
						TEX.applied[part] = true
						TEX.count += 1
					done += 1
					end
				end
			end
		end
	end)
	print("[DEEP-H] procedural surface textures ready (distance-culled decals)")
end)()

-- ============================================================
-- GENERATED IMAGE ICONS (Bobby redirect: image-generator icons,
-- drawn UI is fallback only). ImageLabels wired to uploaded IDs
-- in ReplicatedStorage/MuseTextures/<UI_*Icon> (bare or _vN,
-- highest version wins; EVERY same-name folder scanned so an
-- empty duplicate cannot shadow the real one). An icon shows
-- ONLY when an ID exists; with no textures uploaded the drawn
-- button art underneath is the complete UI. No generated
-- model/texture dependency, nothing uploaded from here.
-- Slots: coin / clipboard / awning / gear / workers / pin /
-- talk / trail + Leaf game icons, over each button's own
-- themed art (gloss stays in the artwork, no overlay streak).
-- ============================================================
;(function()
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local player = Players.LocalPlayer
	if not player then return end
	local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
	if not guiParent then return end
	local ICONS = {} -- { img=, names={candidate,...} }
	local function texValue(child)
		local v = nil
		pcall(function()
			if child:IsA("StringValue") then v = child.Value
			elseif child:IsA("Decal") or child:IsA("Texture") then v = child.Texture
			elseif child:IsA("ImageLabel") or child:IsA("ImageButton") then v = child.Image
			end
			if (not v or v == "") then v = child:GetAttribute("TextureId") or child:GetAttribute("Image") end
		end)
		if type(v) == "string" and v ~= "" then return v end
		return nil
	end
	local function bestTex(name)
		local best, bestVer = nil, -1
		for _, folder in ipairs(ReplicatedStorage:GetChildren()) do
			if folder.Name == "MuseTextures" then
				for _, child in ipairs(folder:GetChildren()) do
					local ver = nil
					if child.Name == name then ver = 0
					elseif string.sub(child.Name, 1, #name + 2) == name .. "_v" then
						local digits = string.sub(child.Name, #name + 3)
						if string.match(digits, "^%d+$") then ver = tonumber(digits) end
					end
					if ver and ver > bestVer then
						local v = texValue(child)
						if v then best, bestVer = v, ver end
					end
				end
			end
		end
		return best
	end
	local function applyIcons()
		for _, rec in ipairs(ICONS) do
			if rec.img.Parent then
				local found = nil
				for _, name in ipairs(rec.names) do
					found = bestTex(name)
					if found then break end
				end
				if found then rec.img.Image = found; rec.img.Visible = true
				else rec.img.Visible = false end
			end
		end
	end
	-- slot: "left" | "right" | "top" (rail) | "corner" (minimap)
	local function museIcon(parent, names, slot, px, z)
		local img = Instance.new("ImageLabel")
		img.Name = "MuseIcon_" .. names[1]
		img.BackgroundTransparency = 1; img.BorderSizePixel = 0
		img.Active = false; img.Selectable = false
		img.ScaleType = Enum.ScaleType.Fit
		img.Size = UDim2.fromOffset(px, px)
		if slot == "right" then
			img.AnchorPoint = Vector2.new(1, 0.5); img.Position = UDim2.new(1, -4, 0.5, 0)
		elseif slot == "top" then
			img.AnchorPoint = Vector2.new(0.5, 0); img.Position = UDim2.new(0.5, 0, 0, 1)
		elseif slot == "corner" then
			img.AnchorPoint = Vector2.new(1, 1); img.Position = UDim2.new(1, -4, 1, -4)
		else
			img.AnchorPoint = Vector2.new(0, 0.5); img.Position = UDim2.new(0, 4, 0.5, 0)
		end
		img.ZIndex = z or ((parent.ZIndex or 1) + 6)
		img.Visible = false
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.22, 0); c.Parent = img
		img.Parent = parent
		ICONS[#ICONS + 1] = { img = img, names = names }
		return img
	end
	-- drawn fallback shapes (only where no drawn icon existed: coin, pin)
	local function drawnCoin(parent, x, y, px, z)
		local function disc(dx, dy, w, col, tr)
			local f = Instance.new("Frame")
			f.Name = "DrawnCoinFallback"; f.Active = false; f.BorderSizePixel = 0
			f.Size = UDim2.fromOffset(w, w); f.Position = UDim2.fromOffset(x + dx, y + dy)
			f.BackgroundColor3 = col; f.BackgroundTransparency = tr or 0
			f.ZIndex = z; f.Parent = parent
			local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0.5, 0); cc.Parent = f
			return f
		end
		disc(0, 2, px, Color3.fromRGB(176, 118, 20))            -- rim shade
		disc(0, 0, px, Color3.fromRGB(255, 201, 40))            -- face
		disc(px * 0.18, px * 0.18, px * 0.64, Color3.fromRGB(255, 226, 130))
		disc(px * 0.24, px * 0.12, px * 0.26, Color3.fromRGB(255, 250, 220), 0.25) -- gloss in the coin
	end
	local function drawnPin(parent, px, z)
		local f = Instance.new("Frame")
		f.Name = "DrawnPinFallback"; f.Active = false; f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(1, 1); f.Position = UDim2.new(1, -7, 1, -7)
		f.Size = UDim2.fromOffset(px, px); f.Rotation = 45
		f.BackgroundColor3 = Color3.fromRGB(255, 92, 92); f.ZIndex = z; f.Parent = parent
		local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0.5, 0); cc.Parent = f
		local dot = Instance.new("Frame")
		dot.Name = "DrawnPinFallback"; dot.Active = false; dot.BorderSizePixel = 0
		dot.AnchorPoint = Vector2.new(0.5, 0.5); dot.Position = UDim2.fromScale(0.42, 0.42)
		dot.Size = UDim2.fromOffset(px * 0.42, px * 0.42)
		dot.BackgroundColor3 = Color3.fromRGB(255, 248, 235); dot.ZIndex = z + 1; dot.Parent = f
		local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(0.5, 0); dc.Parent = dot
	end
	local COIN = { "UI_CoinStackIcon", "UI_CoinIcon" }
	local CLIP = { "UI_JobsClipboardIcon" }
	local AWNING = { "UI_ShopAwningIcon" }
	local GEAR = { "UI_GearIcon" }
	local WORKERS = { "UI_WorkersIcon" }
	local PIN = { "UI_MapPinIcon" }
	local TALK = { "UI_TalkBubbleIcon" }
	local TRAIL = { "UI_TrailArrowsIcon" }
	local GAME = { "UI_LeafBlowerIcon", "UI_LeafIcon" }
	local GAME2 = { "UI_LeafIcon", "UI_LeafBlowerIcon" }
	-- ordered: first match wins. side = where that button's drawn art lives.
	local RULES = {
		{ "TAKE A JOB", GAME, "left" }, { "TAKE A JOB", GAME, "left" },
		{ "SHOP", AWNING, "right" }, { "BLOW", GAME, "right" },
		{ "RAKE", GAME2, "left" }, { "FINISH", GAME2, "right" },
		{ "SET", GEAR, "right" },
		{ "CONTRACT", CLIP, "left" }, { "TRACK", CLIP, "left" },
		{ "WORKER", WORKERS, "left" }, { "CREW", WORKERS, "left" },
		{ "HIRE", WORKERS, "left" }, { "FIRE", WORKERS, "left" },
		{ "ASSIGN", WORKERS, "left" },
		{ "SETTING", GEAR, "right" }, { "ACCESS", GEAR, "left" },
		{ "MAP", PIN, "top" }, { "TALK", TALK, "top" },
		{ "TRAIL", TRAIL, "top" },
		{ "NEXT", TALK, "right" }, { "SKIP", TALK, "right" },
		{ "HOW TO", GAME, "left" }, { "GOT IT", GAME, "left" },
		{ "LEAVE", PIN, "right" }, { "RETURN", PIN, "right" },
		{ "BUY", COIN, "left" }, { "STAT", CLIP, "left" },
	}
	local function wireButton(b)
		if b:GetAttribute("MuseIconWired") then return end
		if (b.BackgroundTransparency or 0) > 0.6 then return end
		local key = string.upper((b.Name or "") .. " " .. (b.Text or ""))
		if key:find("BACKDROP", 1, true) or key:find("CLOSE", 1, true) then return end
		local rail = string.sub(b.Name or "", 1, 5) == "Rail_"
		for _, rule in ipairs(RULES) do
			if key:find(rule[1], 1, true) then
				b:SetAttribute("MuseIconWired", true)
				local h, w = b.AbsoluteSize.Y, b.AbsoluteSize.X
				if not rail and h > 0 and h < 34 then return end -- tiny buttons keep drawn art only
				local px = rail and 34 or math.clamp(h > 0 and h - 8 or 38, 26, 42)
				if w > 0 then px = math.min(px, math.max(22, w * 0.45)) end
				local slot = rail and "top" or rule[3]
				museIcon(b, rule[2], slot, px)
				-- keep label clear of the icon slot (only if art pad absent)
				if not rail and #(b.Text or "") > 6 then
					local pad = b:FindFirstChildOfClass("UIPadding")
					if not pad then
						pad = Instance.new("UIPadding"); pad.Parent = b
					end
					if slot == "left" and pad.PaddingLeft.Offset < px + 6 then
						pad.PaddingLeft = UDim.new(0, px + 6)
						if b.TextXAlignment == Enum.TextXAlignment.Center then
							b.TextXAlignment = Enum.TextXAlignment.Left
						end
					elseif slot == "right" and pad.PaddingRight.Offset < px + 6 then
						pad.PaddingRight = UDim.new(0, px + 6)
						if b.TextXAlignment == Enum.TextXAlignment.Center then
							b.TextXAlignment = Enum.TextXAlignment.Right
						end
					end
				end
				return
			end
		end
	end
	local function wireCoinLabel(l)
		if l:GetAttribute("MuseCoinWired") then return end
		local parent = l.Parent
		if not parent or not parent:IsA("Frame") then return end
		l:SetAttribute("MuseCoinWired", true)
		local y = l.Position.Y.Offset
		drawnCoin(parent, 8, y + 1, 30, (l.ZIndex or 1) + 2)
		local img = museIcon(parent, COIN, "left", 32, (l.ZIndex or 1) + 4)
		img.AnchorPoint = Vector2.new(0, 0); img.Position = UDim2.fromOffset(7, y)
		if l.Position.X.Offset < 46 then
			l.Position = UDim2.new(l.Position.X.Scale, 46, l.Position.Y.Scale, y)
			l.Size = UDim2.new(l.Size.X.Scale, l.Size.X.Offset - 34, l.Size.Y.Scale, l.Size.Y.Offset)
		end
	end
	local function scan()
		for _, d in ipairs(guiParent:GetDescendants()) do
			if d:IsA("TextButton") then pcall(wireButton, d)
			elseif d:IsA("TextLabel") and string.match(d.Text or "", "^Coins") then
				pcall(wireCoinLabel, d)
			elseif d:IsA("TextLabel") and d.Text == "$" and d.Parent and d.Parent:IsA("Frame")
				and not d.Parent:GetAttribute("MuseCoinWired") then
				-- mining coin pill: generated coin covers the glyph disc
				d.Parent:SetAttribute("MuseCoinWired", true)
				local img = museIcon(d.Parent, COIN, "left", 30, (d.ZIndex or 1) + 4)
				img.AnchorPoint = Vector2.new(0.5, 0.5)
				img.Position = UDim2.fromScale(0.5, 0.5)
				img.Size = UDim2.fromScale(1.15, 1.15)
			elseif d:IsA("Frame") and (d.Name == "WorkerE_Minimap" or d.Name == "Minimap")
				and not d:GetAttribute("MusePinWired") then
				d:SetAttribute("MusePinWired", true)
				drawnPin(d, 24, (d.ZIndex or 1) + 6)
				museIcon(d, PIN, "corner", 28, (d.ZIndex or 1) + 8)
			end
		end
		applyIcons()
	end
	scan()
	pcall(function()
		guiParent.DescendantAdded:Connect(function(d)
			if d:IsA("TextButton") then task.defer(function() pcall(wireButton, d); applyIcons() end) end
		end)
		ReplicatedStorage.ChildAdded:Connect(function(c)
			if c.Name == "MuseTextures" then
				c.ChildAdded:Connect(applyIcons); applyIcons()
			end
		end)
		for _, folder in ipairs(ReplicatedStorage:GetChildren()) do
			if folder.Name == "MuseTextures" then folder.ChildAdded:Connect(applyIcons) end
		end
	end)
	task.spawn(function()
		while true do task.wait(5); scan() end -- late rows + late texture replication
	end)
	-- objective card steps left while the job card owns the right edge
	task.spawn(function()
		while true do
			task.wait(0.5)
			local obj, job = nil, nil
			for _, d in ipairs(guiParent:GetDescendants()) do
				if d.Name == "WorkerE_Objective" then obj = d
				elseif d.Name == "JobCard" and d:IsA("Frame") then job = d end
			end
			if obj then
				obj.Position = (job and job.Visible)
					and UDim2.new(1, -612, 0, 128) or UDim2.new(1, -306, 0, 128)
			end
		end
	end)
	print("[MuseIcons] Leaf icon slots wired (drawn fallback until MuseTextures IDs land)")
end)()

----------------------------------------------------------------------
-- Crew B unique UI motif: leaf chip. Shaped icon chip, bottom-left,
-- non-interactive (Frame/TextLabel only, never eats clicks/panel
-- input), game-specific colours + silhouette -- not the shared
-- icon+text+gloss template.
----------------------------------------------------------------------
;(function()
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "CrewBMotifGui"; gui.ResetOnSpawn = false
	gui.DisplayOrder = 4; gui.IgnoreGuiInset = false
	local chip = Instance.new("Frame")
	chip.Name = "CrewBMotif"; chip.AnchorPoint = Vector2.new(0, 1)
	chip.Position = UDim2.new(0, 14, 1, -14); chip.Size = UDim2.new(0, 172, 0, 46)
	chip.BackgroundColor3 = Color3.fromRGB(122, 62, 28); chip.BorderSizePixel = 0
	chip.Active = false; chip.Parent = gui
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 14); corner.Parent = chip
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 170, 60); stroke.Thickness = 3; stroke.Parent = chip
	local function F(x, y, w, h, rot, r, g, b)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.new(0, x, 0, y); f.Size = UDim2.new(0, w, 0, h)
		f.Rotation = rot or 0; f.BackgroundColor3 = Color3.fromRGB(r, g, b)
		f.BorderSizePixel = 0; f.Active = false; f.Parent = chip
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = f
		return f
	end

	F(27, 22, 30, 19, -32, 255, 140, 40)
	F(27, 22, 27, 4, -32, 255, 214, 110)
	F(15, 33, 13, 5, 38, 140, 200, 90)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0, 0.5); label.Position = UDim2.new(0, 52, 0.5, 0)
	label.Size = UDim2.new(0, 114, 0, 34); label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack; label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "LEAF CREW"; label.Active = false; label.Parent = chip
	local pg = player:WaitForChild("PlayerGui", 10)
	if pg then gui.Parent = pg end
end)()


-- DIALOGUE-OVERLAP GUARD (Bobby screenshot: dialogue box + 'Crew
-- Guide' + 'Dex - Demo Crew' nameplate stacked unreadable at NPC
-- close-up). Mechanism: dialogue is screen-space, nameplates/bubbles
-- are world-space BillboardGuis, and nothing suppressed either while
-- the other was up -- at close range both claim the same pixels, and
-- clustered NPCs stack their plates on each other. While any dialogue
-- is open this hides every BillboardGui within 34 studs of the
-- character (speaking + nearby NPC plates/bubbles/signs), hides the
-- objective/tutorial HUD card so it cannot stack over the scene, and
-- keeps the dialogue bottom-anchored clear of the NPC's head (several
-- games floated it 250-294px up, into head height at close-up).
-- Nameplate-class plates (named, or parented to a head part) are also
-- capped to 30 studs and forced single-line locally, so no plate
-- reads across the hub or wraps into a two-line block. Speech bubbles
-- keep their wrapping. Everything is client-local; originals are
-- restored when the dialogue closes.
;(function() -- function scope: several clients sit at the 200-local chunk cap
	local player = game:GetService("Players").LocalPlayer
	local DLG = { WorkerE_Dialogue = true, DialogueCard = true, WorkBDialogue = true }
	local HUD = { WorkerE_Objective = true, ObjectiveCard = true, ObjectivePanel = true,
		RefBarTutorialCard = true, ObjectivePill = true }
	local PLATE = { Nameplate = true, CrewTag = true, SpeechBubble = true, NpcBubble = true }
	local BUBBLE = { SpeechBubble = true, NpcBubble = true }
	local hiddenBB, hiddenHud, tick = {}, {}, 0
	local function shown(o)
		while o and not o:IsA("ScreenGui") do
			if o:IsA("GuiObject") and not o.Visible then return false end
			o = o.Parent
		end
		return o ~= nil and o.Enabled
	end
	local function restore()
		for bb in pairs(hiddenBB) do
			if bb.Parent then
				-- never resurrect an empty bubble the game switched off
				-- while we held it hidden
				local hasText = false
				for _, d in ipairs(bb:GetDescendants()) do
					if d:IsA("TextLabel") and d.Text ~= "" then hasText = true break end
				end
				if hasText then bb.Enabled = true end
			end
		end
		hiddenBB = {}
		for o in pairs(hiddenHud) do if o.Parent then o.Visible = true end end
		hiddenHud = {}
	end
	local function step()
		local pg = player and player:FindFirstChildOfClass("PlayerGui")
		if not pg then return end
		tick += 1
		local dlgOpen = false
		for _, d in ipairs(pg:GetDescendants()) do
			if DLG[d.Name] and d:IsA("GuiObject") and shown(d) then
				dlgOpen = true
				-- bottom-anchor: clear of the NPC head at close-up
				if d.AnchorPoint ~= Vector2.new(0.5, 1) then d.AnchorPoint = Vector2.new(0.5, 1) end
				local want = UDim2.new(0.5, 0, 1, -18)
				if d.Position ~= want then d.Position = want end
			elseif HUD[d.Name] and d:IsA("GuiObject") and d.Visible and shown(d) then
				hiddenHud[d] = true -- applied below only if dialogue open
			end
		end
		if not dlgOpen then
			-- HUD entries collected above were never hidden; drop them
			if next(hiddenBB) or next(hiddenHud) then
				local keep = hiddenHud; hiddenHud = {}
				-- restore only what a previous open actually hid: those
				-- are exactly the currently-invisible ones
				for o in pairs(keep) do if o.Parent and not o.Visible then hiddenHud[o] = true end end
				restore()
			end
			hiddenHud = {}
		end
		-- plate cap/single-line pass: every ~2s, and on dialogue open
		if dlgOpen or tick % 13 == 0 then
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local cam = workspace.CurrentCamera
			local origin = (root and root.Position) or (cam and cam.CFrame.Position)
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
					end
					if dlgOpen and origin and bb.Enabled and not hiddenBB[bb] then
						local adornee = bb.Adornee or parent
						if adornee and adornee:IsA("BasePart")
							and (adornee.Position - origin).Magnitude <= 34 then
							hiddenBB[bb] = true
							bb.Enabled = false
						end
					end
				end
			end
		end
		if dlgOpen then
			for o in pairs(hiddenHud) do if o.Parent and o.Visible then o.Visible = false end end
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.15)
			pcall(step)
		end
	end)
end)()
