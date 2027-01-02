--!nonstrict
--[[
	Mining Simulator -- CLIENT (LocalScript, StarterPlayerScripts)
	Weak-point pickaxe verb: aim the mouse at a glowing crack,
	HOLD Left Mouse/touch to run the power meter, RELEASE in the gold
	sweet zone for a PERFECT chunk-cracking hit. Click ore chunks
	to pick them up, click the cart to load/send it. Drill = hold
	Left Mouse on a crack when owned. Hold E at shop/exit. Jobs: TAKE A JOB tab.
	Lighting follows location: warm dusk hub, bright quarry,
	dark foggy cave. No external asset IDs.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local player = Players.LocalPlayer
local remotes = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
	-- Duplicate folders (stale place / script re-run) made
	-- WaitForChild bind the wrong one and state never arrived.
	-- Poll briefly for the folder holding every required remote;
	-- fall back to the most complete one seen.
	local required = { "Swing", "DrillTick", "PickupOre", "DepositOre", "SendCart", "CallCart", "InstallBeam", "BuyUpgrade", "TakeJob", "FinishJob", "LeaveJob", "StateUpdate", "Toast", "SwingFX", "OpenPanel", "SetSoundPrefs", "CartInput", "CoopInvite", "CoopRespond", "CoopCancel", "CoopLeave", "Prestige", "RequestState", "WorkerAction" }
	local deadline = os.clock() + 15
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
		if not best then break end -- no folder yet: WaitForChild below does the waiting (server singleton)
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
	return best or ReplicatedStorage:WaitForChild("Remotes")
end)()
local R = {}
for _, name in ipairs({ "Swing", "DrillTick", "PickupOre", "DepositOre",
	"SendCart", "CallCart", "InstallBeam", "BuyUpgrade", "TakeJob",
	"FinishJob", "LeaveJob", "StateUpdate", "Toast", "SwingFX", "OpenPanel", "SetSoundPrefs", "CartInput", "CoopInvite", "CoopRespond", "CoopCancel", "CoopLeave", "Prestige", "RequestState", "WorkerAction" }) do
	R[name] = remotes:WaitForChild(name)
end

local state = nil
local charging = false
local chargeStart = 0
local chargePower = 0
local swingCooldownUntil = 0
local drilling = false
local lastDrillSend = 0
local hover = nil -- {kind="weak"|"chunk"|"cart", nodeId, weakIdx, chunkId, aim, pos}

---------------------------------------------------------------- GUI HELPERS
local gui = Instance.new("ScreenGui")
gui.Name = "MiningGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false -- R9 explicit: HUD sits below Roblox topbar
gui.Parent = player:WaitForChild("PlayerGui")
local rootFrame = Instance.new("Frame")
rootFrame.Name = "Root"; rootFrame.Size = UDim2.fromScale(1, 1)
rootFrame.BackgroundTransparency = 1; rootFrame.BorderSizePixel = 0
rootFrame.Parent = gui
local uiScale = Instance.new("UIScale"); uiScale.Parent = rootFrame
local function applyUiScale(s)
	uiScale.Scale = s
	rootFrame.Size = UDim2.fromScale(1 / s, 1 / s) -- counter-scale: scale-pos children stay on-screen
end
gui = rootFrame
local textScale, reducedFx, highContrast = 1, false, false -- accessibility (persisted)
local reducedMotion, promptDisplay = false, "both" -- round 8 (persisted)
local weatherOn = false -- round 8 rain/dust flag from state
local R8C = { weatherDrops = {}, envClockAt = 0 } -- round 8 state in one local (register headroom)
-- Step-aware objective target: cart ONLY when backpack/cart is full
-- (load/send steps); otherwise nearest loose chunk (pickup step) or
-- nearest glowing crack. Was always the cart, so the trail/marker
-- pointed back at the cart/entry while mining. Scan cached 1s.
R8C.mineScan = { at = -99, weak = {}, chunk = {} }
function R8C.mineTarget(root)
	if not (state and state.job and state.job.cartPos) then
		-- No job / no physical board: target = player, so trail,
		-- marker and minimap dot collapse (dist gates hide them).
		-- Objective text points at the TAKE A JOB tab instead.
		return root and root.Position or Vector3.new(0, 4, 64), "TAKE A JOB"
	end
	local job = state.job
	local cart = Vector3.new(job.cartPos.x, 4, job.cartPos.z)
	if (job.cartLoad or 0) >= (job.cartCap or 1e9)
		or (job.backpack or 0) >= (job.packCap or 1e9) then
		return cart, "Cart"
	end
	local now = os.clock()
	if now - R8C.mineScan.at >= 1 then
		R8C.mineScan.at, R8C.mineScan.weak, R8C.mineScan.chunk = now, {}, {}
		for _, d in ipairs(Workspace:GetDescendants()) do
			if d:IsA("BasePart") and d.Transparency < 0.9 then
				if d:GetAttribute("weakIdx") then
					R8C.mineScan.weak[#R8C.mineScan.weak + 1] = d.Position
				elseif d:GetAttribute("chunkId") then
					R8C.mineScan.chunk[#R8C.mineScan.chunk + 1] = d.Position
				end
			end
		end
	end
	local list = ((job.loose or 0) > 0 and (job.backpack or 0) == 0)
		and R8C.mineScan.chunk or R8C.mineScan.weak
	local label = list == R8C.mineScan.chunk and "Chunk" or "Crack"
	local best, bestD2 = nil, nil
	for _, p in ipairs(list) do
		local d2 = root and ((p.X - root.Position.X) ^ 2 + (p.Z - root.Position.Z) ^ 2) or 0
		if not bestD2 or d2 < bestD2 then best, bestD2 = p, d2 end
	end
	if best then return Vector3.new(best.X, 4, best.Z), label end
	return cart, "Cart"
end

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
---------------------------------------------------------------- SOUND HOOKS
-- Central sound config, every id EMPTY on purpose (no external
-- assets ship). Paste a full sound asset string into id to enable;
-- empty = silent no-op. Volume/mute persist server-side.
local SOUND_CONFIG = {
	verb = { swing = { id = "", vol = 0.7 }, perfect = { id = "", vol = 0.95 },
		good = { id = "", vol = 0.75 }, glance = { id = "", vol = 0.6 },
		drill = { id = "", vol = 0.55 }, pickup = { id = "", vol = 0.7 },
		cart = { id = "", vol = 0.8 } },
	ui = { click = { id = "", vol = 0.5 }, panel = { id = "", vol = 0.5 } },
	ambient = { hub = { id = "", vol = 0.35, loop = true },
		quarry = { id = "", vol = 0.3, loop = true },
		cave = { id = "", vol = 0.3, loop = true } },
	success = { finish = { id = "", vol = 1.0 }, cavein = { id = "", vol = 1.0 },
		warning = { id = "", vol = 0.85 } },
}
local soundVol, soundMuted = 0.8, false
local liveSounds, ambientSound, ambientKind = 0, nil, nil
local function playSound(cat, name)
	local cfg = SOUND_CONFIG[cat] and SOUND_CONFIG[cat][name]
	if not cfg or cfg.id == "" or soundMuted or soundVol <= 0 then return false end
	if liveSounds >= 6 then return false end
	local snd = Instance.new("Sound")
	snd.SoundId = cfg.id
	snd.Volume = math.clamp((cfg.vol or 0.7) * soundVol, 0, 1)
	snd.Looped = cfg.loop == true
	snd.Parent = game:GetService("SoundService")
	liveSounds += 1
	snd:Play()
	task.delay(4, function() liveSounds -= 1; snd:Destroy() end)
	return true
end
local function setAmbient(kind)
	if ambientKind == kind then return end
	ambientKind = kind
	if ambientSound then ambientSound:Stop(); ambientSound:Destroy(); ambientSound = nil end
	local cfg = SOUND_CONFIG.ambient[kind]
	if not cfg or cfg.id == "" or soundMuted then return end
	ambientSound = Instance.new("Sound")
	ambientSound.SoundId = cfg.id
	ambientSound.Volume = math.clamp(cfg.vol * soundVol, 0, 1)
	ambientSound.Looped = true
	ambientSound.Parent = game:GetService("SoundService")
	ambientSound:Play()
end
local PANEL = rgb(38, 32, 28)
local PANEL2 = rgb(54, 45, 38)
local GOLD = rgb(245, 196, 84)
local CREAM = rgb(246, 236, 214)
local MUTED = rgb(196, 182, 160)

local function frame(parent, x, y, w, h, color, transp)
	local f = Instance.new("Frame")
	f.Position = UDim2.new(x, 0, y, 0)
	f.Size = UDim2.new(w, 0, h, 0)
	f.BackgroundColor3 = color or PANEL
	f.BackgroundTransparency = transp or 0.08
	f.BorderSizePixel = 0
	f.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = f
	local grad = Instance.new("UIGradient") -- glossy gradient pill sheen
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1.42, 1.42, 1.42)),
		ColorSequenceKeypoint.new(0.45, Color3.new(1.05, 1.05, 1.05)),
		ColorSequenceKeypoint.new(1, Color3.new(0.60, 0.60, 0.60)) })
	grad.Rotation = 90
	grad.Parent = f
	local stroke = Instance.new("UIStroke")
	stroke.Color = rgb(24, 18, 14); stroke.Thickness = 2.6
	stroke.Parent = f
	-- Themed gloss (panel family): seeded crystal/gem motif per panel,
	-- never the same cap twice (Bobby: no uniform sheen).
	local baseCol = color or PANEL
	local seed = math.floor(baseCol.R * 255) + math.floor(baseCol.G * 149) + math.floor(baseCol.B * 71)
		+ math.floor((x or 0) * 100) + math.floor((y or 0) * 37)
	grad.Rotation = 90 -- vertical gloss; crystal/nugget/lantern motifs carry the shine
	local function shape(sx, sy, px, py, col, transp)
		local g = Instance.new("Frame")
		g.Name = "ThemedGloss"; g.Active = false; g.Selectable = false
		g.Position = UDim2.new(px, 0, py, 0); g.Size = UDim2.new(sx, 0, sy, 0)
		g.BackgroundColor3 = col; g.BackgroundTransparency = transp
		g.BorderSizePixel = 0; g.ZIndex = (f.ZIndex or 1) + 1; g.Parent = f
		local gc = Instance.new("UICorner"); gc.CornerRadius = UDim.new(0.5, 0); gc.Parent = g
	end
	local j = (seed % 8) / 100
	if seed % 3 == 0 then -- crystal shards rising at top-left
		shape(0.05, 0.34, 0.05 + j, 0.06, rgb(190, 240, 255), 0.55)
		shape(0.04, 0.24, 0.11 + j, 0.12, rgb(255, 240, 200), 0.6)
		shape(0.03, 0.16, 0.16 + j, 0.18, rgb(190, 240, 255), 0.65)
	elseif seed % 3 == 1 then -- gold nugget dots
		shape(0.07, 0.16, 0.84 - j, 0.08, rgb(255, 220, 130), 0.5)
		shape(0.05, 0.11, 0.74 - j, 0.20, rgb(255, 240, 190), 0.6)
		shape(0.04, 0.09, 0.90 - j, 0.26, rgb(255, 220, 130), 0.65)
	else -- lantern glow: dot + halo dash
		shape(0.09, 0.20, 0.07 + j, 0.08, rgb(255, 205, 110), 0.45)
		shape(0.22, 0.08, 0.18 + j, 0.14, rgb(255, 235, 190), 0.65)
	end
	return f
end
-- striped awning header for shop-style panels (reference bar)
function R8C.awning(parent, colA, colB)
	for i = 0, 11 do
		local seg = Instance.new("Frame")
		seg.Position = UDim2.new(i / 12, 0, 0, 0)
		seg.Size = UDim2.new(1 / 12, 1, 0.052, 0)
		seg.BackgroundColor3 = i % 2 == 0 and colA or colB
		seg.BorderSizePixel = 0
		seg.ZIndex = parent.ZIndex + 1
		seg.Parent = parent
		local sc = Instance.new("Frame") -- scallop
		sc.AnchorPoint = Vector2.new(0.5, 0.5)
		sc.Position = UDim2.new(0.5, 0, 1, 0)
		sc.Size = UDim2.new(1, 0, 0, 14)
		sc.BackgroundColor3 = seg.BackgroundColor3
		sc.BorderSizePixel = 0
		sc.ZIndex = seg.ZIndex
		sc.Parent = seg
		local cc = Instance.new("UICorner")
		cc.CornerRadius = UDim.new(0.5, 0); cc.Parent = sc
	end
end
local function label(parent, text, x, y, w, h, size, color, align)
	local l = Instance.new("TextLabel")
	l.Position = UDim2.new(x, 0, y, 0)
	l.Size = UDim2.new(w, 0, h, 0)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = color or CREAM
	l.Font = Enum.Font.GothamBold
	l.TextSize = size or 16
	l.TextXAlignment = align or Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextWrapped = true
	l.TextStrokeTransparency = 0.35; l.TextStrokeColor3 = rgb(24, 18, 14)
	local ls = Instance.new("UIStroke") -- bold outline
	ls.Color = rgb(24, 18, 14); ls.Thickness = 1.3; ls.Transparency = 0.45; ls.Parent = l
	l.Parent = parent
	return l
end
local function button(parent, text, x, y, w, h, color, fn)
	local b = Instance.new("TextButton")
	b.Position = UDim2.new(x, 0, y, 0)
	b.Size = UDim2.new(w, 0, h, 0)
	b.BackgroundColor3 = color or PANEL2
	b.TextColor3 = CREAM
	b.Font = Enum.Font.GothamBold
	b.TextSize = 16
	b.Text = text
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.TextStrokeTransparency = 0.12
	b.TextStrokeColor3 = rgb(20, 14, 10)
	b.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0) -- glossy pill
	corner.Parent = b
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1.5, 1.5, 1.5)),
		ColorSequenceKeypoint.new(0.45, Color3.new(1.08, 1.08, 1.08)),
		ColorSequenceKeypoint.new(1, Color3.new(0.55, 0.55, 0.55)) })
	grad.Rotation = 90
	grad.Parent = b
	local stroke = Instance.new("UIStroke")
	stroke.Color = rgb(24, 18, 14)
	stroke.Thickness = 3
	stroke.Parent = b
	-- Themed gloss (button family): seeded by label -- gem facet band,
	-- nuggets, crystal shards, or lantern dot. No identical sheen.
	local seed = 0
	for i = 1, #text do seed += string.byte(text, i) * (i + 1) end
	grad.Rotation = 90 -- vertical pill gloss; gem/nugget/crystal motifs carry the shine, no diagonal streak
	local function shape(sx, sy, px, py, col, transp)
		local g = Instance.new("Frame")
		g.Name = "ThemedGloss"; g.Active = false; g.Selectable = false
		g.Position = UDim2.new(px, 0, py, 0); g.Size = UDim2.new(sx, 0, sy, 0)
		g.BackgroundColor3 = col; g.BackgroundTransparency = transp
		g.BorderSizePixel = 0; g.ZIndex = (b.ZIndex or 1) + 1; g.Parent = b
		local gc = Instance.new("UICorner"); gc.CornerRadius = UDim.new(0.5, 0); gc.Parent = g
	end
	local j = (seed % 9) / 100
	local variant = seed % 4
	if variant == 0 then -- gem facet band
		shape(0.44 + j, 0.15, 0.10 + j, 0.08, rgb(200, 245, 255), 0.58)
		shape(0.07, 0.16, 0.60 + j, 0.10, rgb(255, 255, 255), 0.55)
	elseif variant == 1 then -- gold nuggets
		shape(0.10, 0.24, 0.06 + j, 0.08, rgb(255, 222, 130), 0.48)
		shape(0.07, 0.16, 0.17 + j, 0.20, rgb(255, 242, 195), 0.58)
		shape(0.05, 0.12, 0.25 + j, 0.08, rgb(255, 222, 130), 0.62)
	elseif variant == 2 then -- crystal shards, right
		shape(0.05, 0.36, 0.86 - j, 0.05, rgb(185, 238, 255), 0.52)
		shape(0.04, 0.25, 0.79 - j, 0.13, rgb(255, 240, 205), 0.6)
	else -- lantern glow dot + dash
		shape(0.12, 0.28, 0.80 - j, 0.07, rgb(255, 208, 115), 0.45)
		shape(0.26, 0.09, 0.48 - j, 0.15, rgb(255, 238, 195), 0.64)
	end
	if fn then b.MouseButton1Click:Connect(fn) end
	return b
end

local buildPickaxe, pickTierKey -- R9 forward (tier rebuild from state handler)
-- top bar
local topBar = frame(gui, 0.5, 0.012, 0.62, 0.052, PANEL, 0.12)
topBar.AnchorPoint = Vector2.new(0.5, 0)
local topLabel = label(topBar, "Copper Creek Mining Co.", 0.02, 0, 0.96, 1, 17, CREAM,
	Enum.TextXAlignment.Center)
topLabel.Visible = false -- replaced by currency pills below
R8C.pillLabels = {}
for i, spec in ipairs({ { "coin", rgb(245, 196, 84) }, { "level", rgb(64, 150, 235) },
		{ "timber", rgb(150, 104, 62) }, { "pick", rgb(120, 84, 190) } }) do
	local pill = frame(topBar, 0.012 + (i - 1) * 0.248, 0.14, 0.232, 0.72, spec[2], 0.05)
	local dot = frame(pill, 0.03, 0.18, 0.14, 0.64, rgb(255, 248, 220), 0)
	local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(0.5, 0); dc.Parent = dot
	label(dot, ({ "$", "\u{2605}", "\u{25A0}", "\u{25C6}" })[i], 0, 0, 1, 1, 14, rgb(84, 54, 8),
		Enum.TextXAlignment.Center) -- shaded icon glyph on glossy disc
	R8C.pillLabels[spec[1]] = label(pill, "", 0.19, 0, 0.79, 1, 15, rgb(255, 250, 238),
		Enum.TextXAlignment.Left)
	R8C.pillLabels[spec[1]].TextStrokeTransparency = 0.45
end
-- objective line
local objBar = frame(gui, 0.5, 0.07, 0.62, 0.064, Color3.fromRGB(74, 128, 216), 0.05) -- chunky tutorial card -- R9 taller: long queue objective wraps 2 lines, not cut
objBar.AnchorPoint = Vector2.new(0.5, 0)
R8C.stepChip = frame(objBar, 0.008, 0.16, 0.085, 0.68, rgb(255, 170, 40), 0)
R8C.stepLabel = label(R8C.stepChip, "STEP 1", 0, 0, 1, 1, 13, rgb(70, 40, 6),
	Enum.TextXAlignment.Center)
local objLabel = label(objBar, "Pick a contract in TAKE A JOB.", 0.10, 0, 0.89, 1, 15, GOLD,
	Enum.TextXAlignment.Center)
objLabel.TextStrokeTransparency = 0.4
-- progress bar
local progBg = frame(gui, 0.5, 0.142, 0.5, 0.02, rgb(24, 20, 18), 0.15) -- R9 below taller objective
progBg.AnchorPoint = Vector2.new(0.5, 0)
local progFill = frame(progBg, 0, 0, 0, 1, GOLD, 0)
progBg.Visible = false
-- Crew C UI: four ore-strata ticks (coal/copper/gold/gem) riding
-- the progress bar, lit as pct crosses each quarter (own motif).
R8C.strataTicks = {}
for i, col in ipairs({ rgb(70, 70, 80), rgb(220, 120, 60), rgb(255, 196, 64), rgb(90, 230, 255) }) do
	local tick = frame(progBg, (i - 0.5) / 4, 0.5, 0.035, 1.9, col, 0)
	tick.Name = "CrewCStrataTick" .. i
	tick.AnchorPoint = Vector2.new(0.5, 0.5); tick.Active = false
	R8C.strataTicks[i] = tick
end

-- side buttons
local jobsBtn = button(gui, "TAKE A JOB", 0.012, 0.16, 0.115, 0.055, rgb(34, 158, 92)) -- R9 labeled JOBS (panel still MINING CONTRACTS), always visible
local shopBtn = button(gui, "\u{25CF} SHOP", 0.012, 0.225, 0.115, 0.055, rgb(206, 102, 26))
local finishBtn = button(gui, "\u{2605} FINISH", 0.012, 0.29, 0.115, 0.055, rgb(34, 158, 92))
local leaveBtn = button(gui, "LEAVE", 0.012, 0.355, 0.115, 0.055, rgb(196, 64, 52))
local sendBtn = button(gui, "\u{25B2} SEND CART", 0.873, 0.16, 0.115, 0.055, rgb(206, 140, 26))
local beamBtn = button(gui, "\u{25A0} SHORE UP", 0.873, 0.225, 0.115, 0.055, rgb(26, 150, 150))
-- round 5 ride HUD: speed + station + mobile pedals (visible riding)
local rideBar = frame(gui, 0.5, 0.905, 0.56, 0.06, PANEL, 0.08)
rideBar.AnchorPoint = Vector2.new(0.5, 0)
rideBar.Visible = false
local rideLabel = label(rideBar, "Cart rolls itself - load + SEND CART", 0.02, 0, 0.72, 1, 17, GOLD, Enum.TextXAlignment.Center)
local rideExitBtn = button(rideBar, "EXIT", 0.76, 0.12, 0.22, 0.76, rgb(140, 60, 40))
rideExitBtn.Name = "RideExitBtn"
local rideTouch = { fwd = false, rev = false, brake = false }
local rideExitRequested = false
rideExitBtn.MouseButton1Click:Connect(function() rideExitRequested = true end)
local function pedal(name, text, x, y, color, flag)
	local b = button(gui, text, x, y, 0.11, 0.11, color)
	b.Name = name
	b.Visible = false
	b.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
			rideTouch[flag] = true
			b.BackgroundTransparency = 0.35
		end
	end)
	b.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
			rideTouch[flag] = false
			b.BackgroundTransparency = 0
		end
	end)
	return b
end
local rideFwdBtn = pedal("RideFwdBtn", "PARKED", 0.865, 0.83, rgb(20, 120, 66), "fwd")
local rideRevBtn = pedal("RideRevBtn", "PARKED", 0.025, 0.83, rgb(96, 70, 44), "rev")
local rideBrakeBtn = pedal("RideBrakeBtn", "PARKED", 0.865, 0.70, rgb(150, 60, 40), "brake")
-- Jan 1 (Bobby): cart is load/send automation only, nobody rides it.
-- Ride HUD/pedals permanently off, even on stale server state.
local function riding() return false end
local pushToastRef = nil
local settingsBtn = button(gui, "SETTINGS", 0.873, 0.29, 0.115, 0.055, rgb(72, 110, 180))
R8C.trophyBtn = button(gui, "\u{2605} TROPHIES", 0.873, 0.42, 0.115, 0.055, rgb(190, 132, 26))
R8C.trophyBtn.Name = "TrophyBtn"
-- Round 7 co-op UI (flag OFF = hidden): CREW opens a roster panel
-- (named invite, eligibility reasons, cancel, leave crew); incoming
-- invites get ACCEPT / DECLINE banner with live countdown.
local coopBtn = button(gui, "CO-OP CREW", 0.012, 0.42, 0.115, 0.055, rgb(64, 130, 220))
coopBtn.Name = "CoopBtn"; coopBtn.Visible = false
local crewPanel = frame(gui, 0.5, 0.5, 0.44, 0.74, PANEL, 0.03)
crewPanel.AnchorPoint = Vector2.new(0.5, 0.5)
crewPanel.Name = "CrewPanel"; crewPanel.Visible = false
label(crewPanel, "CO-OP CREW - invite players, pay splits equally", 0.05, 0.015, 0.72, 0.07, 19, GOLD)
local crewClose = button(crewPanel, "X", 0.86, 0.015, 0.11, 0.07, rgb(118, 74, 60))
crewClose.MouseButton1Click:Connect(function() crewPanel.Visible = false; if R8C.syncBackdrop then R8C.syncBackdrop() end end)
local crewMembersLbl = label(crewPanel, "", 0.05, 0.09, 0.9, 0.06, 15, rgb(190, 235, 200))
local crewHintLbl = label(crewPanel, "Invite a player in town:", 0.05, 0.15, 0.9, 0.05, 14, MUTED)
local rosterRows = {}
for i = 1, 6 do
	local y = 0.205 + (i - 1) * 0.088
	local rowLbl = label(crewPanel, "", 0.05, y, 0.62, 0.08, 15, CREAM)
	local rowBtn = button(crewPanel, "INVITE", 0.70, y, 0.25, 0.08, rgb(52, 116, 72))
	rowBtn.TextSize = 15
	local row = { lbl = rowLbl, btn = rowBtn, name = nil }
	rowBtn.MouseButton1Click:Connect(function()
		if row.name then R.CoopInvite:FireServer(row.name) end
	end)
	rosterRows[i] = row
end
local outgoingLbl = label(crewPanel, "", 0.05, 0.745, 0.9, 0.055, 15, GOLD,
	Enum.TextXAlignment.Center)
local cancelInviteBtn = button(crewPanel, "CANCEL INVITE", 0.05, 0.815, 0.43, 0.085,
	rgb(118, 74, 60))
cancelInviteBtn.TextSize = 15
cancelInviteBtn.MouseButton1Click:Connect(function() R.CoopCancel:FireServer() end)
local leaveCrewBtn = button(crewPanel, "LEAVE CREW", 0.52, 0.815, 0.43, 0.085,
	rgb(150, 74, 66))
leaveCrewBtn.TextSize = 15
leaveCrewBtn.MouseButton1Click:Connect(function()
	crewPanel.Visible = false; R.CoopLeave:FireServer()
end)
coopBtn.MouseButton1Click:Connect(function()
	-- Crew D one-modal: CO-OP never stacks over another panel
	local opening = not crewPanel.Visible
	if opening and R8C.closeAllPanels then R8C.closeAllPanels() end
	crewPanel.Visible = opening
	if R8C.syncBackdrop then R8C.syncBackdrop() end
end)
local inviteBanner = frame(gui, 0.5, 0.215, 0.46, 0.15, PANEL, 0.03) -- R9 below objective/progress
inviteBanner.AnchorPoint = Vector2.new(0.5, 0)
inviteBanner.Name = "CoopInviteBanner"; inviteBanner.Visible = false
local inviteLbl = label(inviteBanner, "", 0.04, 0.04, 0.92, 0.42, 16, GOLD,
	Enum.TextXAlignment.Center)
local acceptBtn = button(inviteBanner, "ACCEPT", 0.04, 0.52, 0.44, 0.42, rgb(52, 116, 72))
acceptBtn.Name = "CoopAcceptBtn"
acceptBtn.MouseButton1Click:Connect(function()
	inviteBanner.Visible = false; R.CoopRespond:FireServer(true)
end)
local declineBtn = button(inviteBanner, "DECLINE", 0.52, 0.52, 0.44, 0.42, rgb(150, 74, 66))
declineBtn.Name = "CoopDeclineBtn"
declineBtn.MouseButton1Click:Connect(function()
	inviteBanner.Visible = false; R.CoopRespond:FireServer(false)
end)
local inviteDeadline, inviteFromName, inviteJobTitle = 0, nil, nil
RunService.RenderStepped:Connect(function()
	if not inviteBanner.Visible then return end
	local left = math.ceil(inviteDeadline - os.clock())
	if left <= 0 then inviteBanner.Visible = false return end
	inviteLbl.Text = string.format("%s invites you to co-op %s - pay splits equally (%ds)",
		inviteFromName or "?", inviteJobTitle or "a contract", left)
end)
local prestigeBtn = button(gui, "\u{2605} PRESTIGE", 0.873, 0.355, 0.115, 0.055, rgb(140, 84, 200))
prestigeBtn.Name = "PrestigeBtn"; prestigeBtn.Visible = false
local prestigeArmedUntil = 0
prestigeBtn.MouseButton1Click:Connect(function() -- two-tap: prestige resets progress, never one-tap
	if os.clock() < prestigeArmedUntil then
		prestigeArmedUntil = 0; prestigeBtn.Text = "\u{2605} PRESTIGE"
		R.Prestige:FireServer()
	else
		prestigeArmedUntil = os.clock() + 4
		prestigeBtn.Text = "SURE? RESET"
		if pushToastRef then pushToastRef("Prestige resets level/upgrades for a permanent pay boost - tap SURE? RESET to confirm.") end
	end
end)
local settingsPanel = frame(gui, 0.5, 0.5, 0.42, 0.92, PANEL, 0.03)
settingsPanel.AnchorPoint = Vector2.new(0.5, 0.5)
settingsPanel.Visible = false
label(settingsPanel, "SETTINGS (saved)", 0.05, 0.02, 0.7, 0.09, 21, GOLD)
local muteBtn = button(settingsPanel, "SOUND: ON", 0.05, 0.10, 0.9, 0.09, rgb(66, 104, 84))
local volBtn = button(settingsPanel, "VOLUME: 80%", 0.05, 0.205, 0.9, 0.09, rgb(66, 104, 84))
local textBtn = button(settingsPanel, "TEXT SIZE: 100%", 0.05, 0.31, 0.9, 0.09, rgb(66, 104, 84))
local fxBtn = button(settingsPanel, "REDUCED FX: OFF", 0.05, 0.415, 0.9, 0.09, rgb(66, 104, 84))
local contrastBtn = button(settingsPanel, "HIGH CONTRAST: OFF", 0.05, 0.52, 0.9, 0.09, rgb(66, 104, 84))
local detailBtn = button(settingsPanel, "DETAIL: MEDIUM", 0.05, 0.625, 0.9, 0.09, rgb(66, 104, 84))
R8C.motionBtn = button(settingsPanel, "REDUCED MOTION: OFF", 0.05, 0.73, 0.9, 0.09, rgb(66, 104, 84))
R8C.promptBtn = button(settingsPanel, "PROMPT LABELS: E / TAP", 0.05, 0.835, 0.9, 0.09, rgb(66, 104, 84))
button(settingsPanel, "CLOSE", 0.78, 0.02, 0.18, 0.09, rgb(118, 74, 60),
	function() settingsPanel.Visible = false; if R8C.syncBackdrop then R8C.syncBackdrop() end end)

---------------------------------------------------------------- CLIENT LOD (wave 4)
-- Server tags small/thin decor with DecorLOD attribute. Locally hide it
-- beyond the Detail distance (LocalTransparencyModifier never replicates,
-- gameplay parts are never tagged) and switch far PointLights off locally.
-- Round-robin so a full server never scans everything in one frame.
local detailLevel = "medium"
local DETAIL_DIST = { low = 85, medium = 170, high = 100000 }
local DETAIL_LIGHT_DIST = { low = 70, medium = 140, high = 100000 }
local decorParts, decorLights, decorIdx = {}, {}, 1
local function lodTrack(inst)
	if inst:IsA("BasePart") and inst:GetAttribute("DecorLOD") then
		table.insert(decorParts, inst)
	elseif inst:IsA("PointLight") and inst.Name ~= "MinerLantern" then
		table.insert(decorLights, inst)
	end
end
for _, d in ipairs(Workspace:GetDescendants()) do lodTrack(d) end
Workspace.DescendantAdded:Connect(lodTrack)
local function lodStep()
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local dist = DETAIL_DIST[detailLevel] or 170
	local budget = 250
	while budget > 0 and #decorParts > 0 do
		if decorIdx > #decorParts then decorIdx = 1; break end
		local part = decorParts[decorIdx]
		decorIdx += 1; budget -= 1
		if part.Parent then
			local d = (part.Position - root.Position).Magnitude
			if d > dist then part.LocalTransparencyModifier = 1
			elseif d < dist * 0.92 then part.LocalTransparencyModifier = 0 end
		end
	end
	local lightDist = DETAIL_LIGHT_DIST[detailLevel] or 140
	for i = #decorLights, 1, -1 do
		local light = decorLights[i]
		local holder = light.Parent
		if not holder then table.remove(decorLights, i)
		elseif holder:IsA("BasePart") then
			light.Enabled = (holder.Position - root.Position).Magnitude <= lightDist
		end
	end
end
RunService.RenderStepped:Connect(lodStep)

local function refreshSoundButtons()
	muteBtn.Text = soundMuted and "SOUND: OFF" or "SOUND: ON"
	volBtn.Text = "VOLUME: " .. math.floor(soundVol * 100 + 0.5) .. "%"
	textBtn.Text = "TEXT SIZE: " .. math.floor(textScale * 100 + 0.5) .. "%"
	fxBtn.Text = reducedFx and "REDUCED FX: ON" or "REDUCED FX: OFF"
	contrastBtn.Text = highContrast and "HIGH CONTRAST: ON" or "HIGH CONTRAST: OFF"
	detailBtn.Text = "DETAIL: " .. string.upper(detailLevel) .. " (far decor)"
	R8C.motionBtn.Text = reducedMotion and "REDUCED MOTION: ON" or "REDUCED MOTION: OFF"
	R8C.promptBtn.Text = "PROMPT LABELS: " .. (promptDisplay == "key" and "HOLD E"
		or promptDisplay == "tap" and "TAP + HOLD" or "E / TAP")
end
function R8C.refreshHelp()
	if not R8C.helpLabelRef then return end
	local promptText = promptDisplay == "key" and "Hold E at signs"
		or promptDisplay == "tap" and "Tap + hold signs"
		or "Hold E (or tap + hold) at signs"
	R8C.helpLabelRef.Text = "Hold Left Mouse on a diamond crack, release in the PERFECT zone"
		.. "  |  Click chunk = pick up  |  Click cart = load / send  |  "
		.. promptText .. "  |  Shift = sprint"
		.. "  |  Ores: square Coal / disc Copper / star Gold / diamond Gem"
end
local function saveSettings()
	refreshSoundButtons()
	applyUiScale(textScale)
	R.SetSoundPrefs:FireServer(soundVol, soundMuted, textScale, reducedFx, highContrast, detailLevel, reducedMotion, promptDisplay)
	R8C.refreshHelp()
end
settingsBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	-- Crew D one-modal: SETTINGS never stacks over another panel
	local opening = not settingsPanel.Visible
	if opening and R8C.closeAllPanels then R8C.closeAllPanels() end
	settingsPanel.Visible = opening
	if R8C.syncBackdrop then R8C.syncBackdrop() end
	refreshSoundButtons()
end)
muteBtn.MouseButton1Click:Connect(function()
	soundMuted = not soundMuted
	if soundMuted and ambientSound then ambientSound:Stop() end
	if not soundMuted then ambientKind = nil end
	saveSettings()
	if pushToastRef then pushToastRef(soundMuted and "Sound muted (saved)." or "Sound on (saved).") end
end)
volBtn.MouseButton1Click:Connect(function()
	soundVol = soundVol >= 0.99 and 0.25 or math.min(1, soundVol + 0.25)
	soundMuted = false
	playSound("ui", "click")
	saveSettings()
	if pushToastRef then pushToastRef("Volume " .. math.floor(soundVol * 100 + 0.5) .. "% (saved).") end
end)
textBtn.MouseButton1Click:Connect(function()
	local steps = { 0.85, 1, 1.15, 1.3, 1.5 }
	local nxt = steps[1]
	for i, v in ipairs(steps) do
		if textScale < v - 0.01 then nxt = v; break end
		if i == #steps then nxt = steps[1] end
	end
	textScale = nxt
	saveSettings()
	if pushToastRef then pushToastRef("Text size " .. math.floor(textScale * 100 + 0.5) .. "% (saved).") end
end)
fxBtn.MouseButton1Click:Connect(function()
	reducedFx = not reducedFx
	saveSettings()
	if pushToastRef then pushToastRef(reducedFx and "Reduced FX on - no debris or camera kick (saved)." or "Reduced FX off (saved).") end
end)
contrastBtn.MouseButton1Click:Connect(function()
	highContrast = not highContrast
	saveSettings()
	if pushToastRef then pushToastRef(highContrast and "High contrast on (saved)." or "High contrast off (saved).") end
end)
detailBtn.MouseButton1Click:Connect(function()
	detailLevel = detailLevel == "medium" and "high" or detailLevel == "high" and "low" or "medium"
	decorIdx = 1
	saveSettings()
	if pushToastRef then pushToastRef("Detail " .. detailLevel .. " (saved) - far small decor " ..
		(detailLevel == "high" and "always shown." or "hidden past " .. DETAIL_DIST[detailLevel] .. " studs.")) end
end)
R8C.motionBtn.MouseButton1Click:Connect(function()
	reducedMotion = not reducedMotion
	saveSettings()
	if pushToastRef then pushToastRef(reducedMotion
		and "Reduced motion on - steady meter, no banner flash (saved)."
		or "Reduced motion off (saved).") end
end)
R8C.promptBtn.MouseButton1Click:Connect(function()
	promptDisplay = promptDisplay == "both" and "key"
		or promptDisplay == "key" and "tap" or "both"
	saveSettings()
	if pushToastRef then pushToastRef("Prompt labels: " .. R8C.promptBtn.Text .. " (saved).") end
end)
-- mobile layout: narrow screens get wider tap targets + bars, no help line
local layoutClock = 0
local function layoutForViewport()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local narrow = cam.ViewportSize.X < 700
	local short = cam.ViewportSize.Y < 500 -- landscape phone: 0.055 tall = ~21px tap target
	local bw = narrow and 0.17 or (short and 0.14 or 0.115)
	local bh = short and 0.08 or 0.055
	local step = short and 0.088 or 0.065
	local y0 = short and 0.14 or 0.16
	for _, b in ipairs({ jobsBtn, shopBtn, finishBtn, leaveBtn, sendBtn, beamBtn, settingsBtn, R8C.trophyBtn, prestigeBtn, coopBtn }) do
		b.Size = UDim2.new(bw, 0, bh, 0)
	end
	jobsBtn.Position = UDim2.new(0.012, 0, y0, 0)
	shopBtn.Position = UDim2.new(0.012, 0, y0 + step, 0)
	finishBtn.Position = UDim2.new(0.012, 0, y0 + step * 2, 0)
	leaveBtn.Position = UDim2.new(0.012, 0, y0 + step * 3, 0)
	coopBtn.Position = UDim2.new(0.012, 0, y0 + step * 4, 0)
	sendBtn.Position = UDim2.new(1 - bw - 0.012, 0, y0, 0)
	beamBtn.Position = UDim2.new(1 - bw - 0.012, 0, y0 + step, 0)
	settingsBtn.Position = UDim2.new(1 - bw - 0.012, 0, y0 + step * 2, 0)
	prestigeBtn.Position = UDim2.new(1 - bw - 0.012, 0, y0 + step * 3, 0)
	R8C.trophyBtn.Position = UDim2.new(1 - bw - 0.012, 0, y0 + step * 4, 0)
	topBar.Size = UDim2.new(narrow and 0.94 or 0.62, 0, 0.052, 0)
	objBar.Size = UDim2.new(narrow and 0.94 or 0.62, 0, 0.064, 0) -- keep 2-line height
end
finishBtn.Visible = false
leaveBtn.Visible = false
sendBtn.Visible = false
beamBtn.Visible = false

-- toast
local toastLabel = label(gui, "", 0.28, 0.8, 0.44, 0.07, 19, GOLD, Enum.TextXAlignment.Center)
toastLabel.TextStrokeTransparency = 0.35
toastLabel.BackgroundColor3 = PANEL; toastLabel.BackgroundTransparency = 0.1
toastLabel.Visible = false -- never an empty toast bar
local toastCorner = Instance.new("UICorner"); toastCorner.CornerRadius = UDim.new(0, 10)
toastCorner.Parent = toastLabel
local toastUntil = 0
local toastQueue = {}
local function pushToast(msg)
	if msg == nil or tostring(msg) == "" then return end
	if toastLabel.Text == "" then
		toastLabel.Text = msg; toastLabel.Visible = true; toastUntil = tick() + 3.4
	elseif #toastQueue < 3 and toastQueue[#toastQueue] ~= msg then table.insert(toastQueue, msg) end
end
pushToastRef = pushToast
R.Toast.OnClientEvent:Connect(pushToast)
local popupLabel = label(gui, "", 0.32, 0.68, 0.36, 0.06, 30, GOLD, Enum.TextXAlignment.Center)
popupLabel.TextStrokeTransparency = 0.35
popupLabel.BackgroundColor3 = PANEL; popupLabel.BackgroundTransparency = 0.15
popupLabel.Visible = false
local popupUntil = 0
local function popup(text, color) popupLabel.Text = text; popupLabel.Visible = text ~= ""; popupLabel.TextColor3 = color or GOLD; popupLabel.TextSize = (reducedFx or reducedMotion) and 22 or popupLabel.TextSize; popupUntil = tick() + 1.5 end

-- crosshair: 4 ticks + center dot, gold over a crack
local cross = {}
for i = 1, 4 do
	local f = Instance.new("Frame")
	f.BackgroundColor3 = CREAM
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Parent = gui
	cross[i] = f
end
local crossDot = Instance.new("Frame")
crossDot.BackgroundColor3 = GOLD
crossDot.BorderSizePixel = 0
crossDot.AnchorPoint = Vector2.new(0.5, 0.5)
crossDot.Size = UDim2.fromOffset(5, 5)
crossDot.Parent = gui
local hintLabel = label(gui, "", 0.32, 0.56, 0.36, 0.04, 15, CREAM, Enum.TextXAlignment.Center)
hintLabel.TextStrokeTransparency = 0.4
hintLabel.BackgroundColor3 = PANEL; hintLabel.BackgroundTransparency = 0.15
hintLabel.Visible = false
local hintCorner = Instance.new("UICorner"); hintCorner.CornerRadius = UDim.new(0, 9)
hintCorner.Parent = hintLabel

-- power meter: track, good zone, sweet zone, needle
local meterBg = frame(gui, 0.5, 0.865, 0.42, 0.045, rgb(24, 20, 18), 0.1)
meterBg.AnchorPoint = Vector2.new(0.5, 0)
local goodZone = frame(meterBg, 0.48, 0.12, 0.49, 0.76, rgb(150, 128, 74), 0.25)
local sweetZone = frame(meterBg, 0.72, 0.06, 0.16, 0.88, GOLD, 0)
-- round 8: zone names + boundary ticks printed on the meter itself
label(goodZone, "GOOD", 0.04, 0, 0.42, 1, 13, rgb(40, 34, 24), Enum.TextXAlignment.Center)
label(sweetZone, "PERFECT", 0, 0, 1, 1, 13, rgb(64, 44, 10), Enum.TextXAlignment.Center)
for _, tx in ipairs({ 0.48, 0.72, 0.88, 0.97 }) do
	frame(meterBg, tx, -0.22, 0.006, 1.44, rgb(255, 246, 224), 0)
end
local needle = frame(meterBg, 0, -0.18, 0.008, 1.36, rgb(255, 240, 210), 0)
local meterLabel = label(gui, "HOLD to charge -- release in the PERFECT zone", 0.29, 0.915, 0.42, 0.035,
	14, MUTED, Enum.TextXAlignment.Center)
meterBg.Visible = false
meterLabel.Visible = false
local comboLabel = label(gui, "", 0.62, 0.83, 0.2, 0.05, 22, GOLD, Enum.TextXAlignment.Left)
comboLabel.TextStrokeTransparency = 0.35
comboLabel.BackgroundColor3 = PANEL; comboLabel.BackgroundTransparency = 0.15
comboLabel.Visible = false
-- cave-in warning banner
local warnLabel = label(gui, "", 0.25, 0.2, 0.5, 0.07, 30, rgb(255, 96, 70),
	Enum.TextXAlignment.Center)
warnLabel.TextStrokeTransparency = 0.25
warnLabel.BackgroundColor3 = rgb(120, 30, 20); warnLabel.BackgroundTransparency = 0.1
warnLabel.Visible = false
-- marker (crack / chunk / cart direction + distance)
local markerLabel = label(gui, "", 0.4, 0.17, 0.2, 0.04, 15, CREAM, Enum.TextXAlignment.Center) -- R9
local objectiveRing = Instance.new("Part") -- glowing objective ring (reference bar)
objectiveRing.Name = "ObjectiveRing"; objectiveRing.Shape = Enum.PartType.Cylinder
objectiveRing.Size = Vector3.new(0.3, 7, 7); objectiveRing.Color = Color3.fromRGB(235, 191, 81)
objectiveRing.Material = Enum.Material.Neon; objectiveRing.Anchored = true
objectiveRing.CanCollide = false; objectiveRing.CanQuery = false; objectiveRing.CanTouch = false
objectiveRing.CastShadow = false; objectiveRing.Transparency = 0.25
objectiveRing.Parent = Workspace
markerLabel.TextStrokeTransparency = 0.4
markerLabel.BackgroundColor3 = PANEL; markerLabel.BackgroundTransparency = 0.2
markerLabel.Visible = false
local helpLabel = label(gui,
	"Hold Left Mouse on a glowing crack, release in the gold  |  Click chunk = pick up  |  Click cart = load / send  |  Hold E at signs  |  Shift = sprint",
	0.08, 0.958, 0.84, 0.035, 14, MUTED, Enum.TextXAlignment.Center)
helpLabel.TextStrokeTransparency = 0.4
helpLabel.BackgroundColor3 = PANEL; helpLabel.BackgroundTransparency = 0.25
R8C.helpLabelRef = helpLabel
R8C.refreshHelp()
local function localToast(msg) pushToast(msg) end

---------------------------------------------------------------- PANELS
local jobsPanel = frame(gui, 0.5, 0.5, 0.66, 0.72, PANEL, 0.04)
jobsPanel.AnchorPoint = Vector2.new(0.5, 0.5)
jobsPanel.Visible = false
label(jobsPanel, "TAKE A JOB - mining contracts", 0.03, 0.015, 0.7, 0.06, 24, GOLD)
local jobsSub = label(jobsPanel, "QUICK = surface quarry. BIG = deep cave system. Progress saves if you leave.",
	0.03, 0.075, 0.94, 0.045, 14, MUTED)
local jobsList = Instance.new("ScrollingFrame")
jobsList.Position = UDim2.new(0.03, 0, 0.13, 0)
jobsList.Size = UDim2.new(0.94, 0, 0.82, 0)
jobsList.BackgroundTransparency = 1
jobsList.BorderSizePixel = 0
jobsList.ScrollBarThickness = 6
jobsList.CanvasSize = UDim2.new(0, 0, 0, 0)
jobsList.Parent = jobsPanel
local jobsClose = button(jobsPanel, "CLOSE", 0.83, 0.015, 0.14, 0.06, rgb(118, 74, 60),
	function() jobsPanel.Visible = false; if R8C.syncBackdrop then R8C.syncBackdrop() end end)

local shopPanel = frame(gui, 0.5, 0.5, 0.6, 0.72, PANEL, 0.04)
shopPanel.AnchorPoint = Vector2.new(0.5, 0.5)
shopPanel.Visible = false
label(shopPanel, "PICK & PACK OUTFITTERS", 0.03, 0.015, 0.75, 0.06, 24, GOLD)
local shopSub = label(shopPanel, "", 0.03, 0.075, 0.94, 0.045, 14, MUTED)
local shopList = Instance.new("ScrollingFrame")
shopList.Position = UDim2.new(0.03, 0, 0.13, 0)
shopList.Size = UDim2.new(0.94, 0, 0.82, 0)
shopList.BackgroundTransparency = 1
shopList.BorderSizePixel = 0
shopList.ScrollBarThickness = 6
shopList.CanvasSize = UDim2.new(0, 0, 0, 0)
shopList.Parent = shopPanel
button(shopPanel, "CLOSE", 0.83, 0.015, 0.14, 0.06, rgb(118, 74, 60),
	function() shopPanel.Visible = false; if R8C.syncBackdrop then R8C.syncBackdrop() end end)

R8C.trophyPanel = frame(gui, 0.5, 0.5, 0.6, 0.72, PANEL, 0.04)
R8C.trophyPanel.AnchorPoint = Vector2.new(0.5, 0.5)
R8C.trophyPanel.Name = "TrophyPanel"; R8C.trophyPanel.Visible = false
label(R8C.trophyPanel, "TROPHY HALL - achievements + collections", 0.03, 0.015, 0.8, 0.06, 22, GOLD)
R8C.trophySub = label(R8C.trophyPanel, "", 0.03, 0.075, 0.94, 0.045, 14, MUTED)
R8C.trophyList = Instance.new("ScrollingFrame")
R8C.trophyList.Position = UDim2.new(0.03, 0, 0.13, 0)
R8C.trophyList.Size = UDim2.new(0.94, 0, 0.82, 0)
R8C.trophyList.BackgroundTransparency = 1
R8C.trophyList.BorderSizePixel = 0
R8C.trophyList.ScrollBarThickness = 6
R8C.trophyList.CanvasSize = UDim2.new(0, 0, 0, 0)
R8C.trophyList.Parent = R8C.trophyPanel
button(R8C.trophyPanel, "CLOSE", 0.83, 0.015, 0.14, 0.06, rgb(118, 74, 60),
	function() R8C.trophyPanel.Visible = false; if R8C.syncBackdrop then R8C.syncBackdrop() end end)
for _, spec in ipairs({ { jobsPanel, rgb(26, 150, 150) }, { shopPanel, rgb(230, 90, 60) },
		{ R8C.trophyPanel, rgb(245, 196, 84) }, { settingsPanel, rgb(72, 110, 180) },
		{ crewPanel, rgb(64, 130, 220) } }) do
	spec[1].ZIndex = 10
	R8C.awning(spec[1], spec[2], rgb(255, 248, 232))
end
-- click-away backdrop: any open panel can always be dismissed
-- (backdrop tap, CLOSE, toggle button, or Esc) - no stuck state.
do
local backdrop = Instance.new("TextButton")
backdrop.Name = "PanelBackdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = rgb(10, 8, 6)
backdrop.BackgroundTransparency = 0.45
backdrop.Text = ""
backdrop.BorderSizePixel = 0
backdrop.AutoButtonColor = false
backdrop.ZIndex = 5
backdrop.Visible = false
backdrop.Parent = gui
local function closeAllPanels()
	jobsPanel.Visible = false; shopPanel.Visible = false
	settingsPanel.Visible = false; R8C.trophyPanel.Visible = false
	crewPanel.Visible = false
	if R8C.ref and R8C.ref.workerPanel then R8C.ref.workerPanel.Visible = false end
	if R8C.ref and R8C.ref.closeDialogue then R8C.ref.closeDialogue() end
	-- Crew D one-modal: HOW-TO closes with everything else
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop" then d.Visible = false end
	end end
	backdrop.Visible = false
end
R8C.closeHowTo = function()
	if R8C.ref and R8C.ref.closeDialogue then R8C.ref.closeDialogue() end -- dialogue never stacks under a panel
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop" then d.Visible = false end
	end end
end
backdrop.MouseButton1Click:Connect(closeAllPanels)
R8C.syncBackdrop = function()
	backdrop.Visible = jobsPanel.Visible or shopPanel.Visible
		or settingsPanel.Visible or R8C.trophyPanel.Visible or crewPanel.Visible
		or (R8C.ref and R8C.ref.workerPanel and R8C.ref.workerPanel.Visible) or false
end
R8C.closeAllPanels = closeAllPanels
settingsBtn.MouseButton1Click:Connect(function()
	if settingsPanel.Visible then
		jobsPanel.Visible = false; shopPanel.Visible = false
		R8C.trophyPanel.Visible = false; crewPanel.Visible = false
	end
	R8C.syncBackdrop()
end)
coopBtn.MouseButton1Click:Connect(function()
	if crewPanel.Visible then
		jobsPanel.Visible = false; shopPanel.Visible = false
		settingsPanel.Visible = false; R8C.trophyPanel.Visible = false
	end
	R8C.syncBackdrop()
end)
-- responsive panels: phone panels were 42-66% wide (settings about
-- 164px on a 390px phone); narrow screens get near-full panels.
end
function R8C.layoutPanels()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local narrow = cam.ViewportSize.X < 700
	local short = cam.ViewportSize.Y < 500
	jobsPanel.Size = UDim2.new(narrow and 0.96 or 0.66, 0, short and 0.94 or 0.72, 0)
	shopPanel.Size = UDim2.new(narrow and 0.96 or 0.6, 0, short and 0.94 or 0.72, 0)
	R8C.trophyPanel.Size = UDim2.new(narrow and 0.96 or 0.6, 0, short and 0.94 or 0.72, 0)
	settingsPanel.Size = UDim2.new(narrow and 0.94 or 0.42, 0, 0.92, 0)
	crewPanel.Size = UDim2.new(narrow and 0.94 or 0.44, 0, short and 0.94 or 0.74, 0)
	inviteBanner.Size = UDim2.new(narrow and 0.94 or 0.46, 0, 0.15, 0)
end
function R8C.refreshTrophies()
	for _, c in ipairs(R8C.trophyList:GetChildren()) do
		if not c:IsA("UICorner") and not c:IsA("UIStroke") then c:Destroy() end
	end
	local ach = state and state.achievements
	if not ach then R8C.trophySub.Text = "Trophy data loads with your save..."; return end
	R8C.trophySub.Text = string.format("Unlocked %d / %d (display only - no coins, just bragging rights)",
		ach.unlocked or 0, ach.total or 0)
	local y = 0
	for _, a in ipairs(ach.list or {}) do
		local row = frame(R8C.trophyList, 0, 0, 1, 0, PANEL2, a.done and 0.02 or 0.18)
		row.Position = UDim2.new(0, 0, 0, y)
		row.Size = UDim2.new(1, -8, 0, 62)
		label(row, (a.done and "[DONE] " or "[    ] ") .. a.name,
			0.02, 0.05, 0.66, 0.42, 18, a.done and GOLD or CREAM)
		label(row, a.desc, 0.02, 0.5, 0.66, 0.42, 13, MUTED)
		label(row, string.format("%d / %d", a.prog or 0, a.goal or 0),
			0.72, 0.05, 0.26, 0.42, 17, CREAM, Enum.TextXAlignment.Right)
		local barBack = frame(row, 0.72, 0.58, 0.26, 0.24, rgb(24, 20, 18), 0.15)
		local frac = (a.goal or 0) > 0 and math.clamp((a.prog or 0) / a.goal, 0, 1) or 0
		frame(barBack, 0, 0, frac, 1, a.done and GOLD or rgb(84, 140, 96), 0)
		y += 70
	end
	local head = frame(R8C.trophyList, 0, 0, 1, 0, PANEL, 1)
	head.Position = UDim2.new(0, 0, 0, y); head.Size = UDim2.new(1, -8, 0, 34)
	label(head, "COLLECTIONS (lifetime sold, by ore shape)", 0.02, 0, 0.9, 1, 17, GOLD)
	y += 40
	for _, c in ipairs(ach.collections or {}) do
		local row = frame(R8C.trophyList, 0, 0, 1, 0, PANEL2, 0.1)
		row.Position = UDim2.new(0, 0, 0, y)
		row.Size = UDim2.new(1, -8, 0, 46)
		label(row, c.name, 0.02, 0, 0.66, 1, 17, CREAM)
		label(row, tostring(c.count or 0), 0.72, 0, 0.26, 1, 19, CREAM,
			Enum.TextXAlignment.Right)
		y += 54
	end
	R8C.trophyList.CanvasSize = UDim2.new(0, 0, 0, y)
end
R8C.trophyBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	if R8C.closeHowTo then R8C.closeHowTo() end -- Crew D one-modal
	jobsPanel.Visible = false; shopPanel.Visible = false; settingsPanel.Visible = false
	crewPanel.Visible = false
	if R8C.ref and R8C.ref.workerPanel then R8C.ref.workerPanel.Visible = false end
	R8C.trophyPanel.Visible = not R8C.trophyPanel.Visible
	if R8C.trophyPanel.Visible then R8C.refreshTrophies() end
	if R8C.syncBackdrop then R8C.syncBackdrop() end
end)

local function clearChildren(f)
	for _, c in ipairs(f:GetChildren()) do
		if not c:IsA("UICorner") and not c:IsA("UIStroke") then c:Destroy() end
	end
end

local function refreshPanels()
	if not state then return end
	clearChildren(jobsList)
	local y = 0
	for _, job in ipairs(state.jobs) do
		local tabOk = not R8C.jobTab or R8C.jobTab == "ALL"
			or string.upper(job.tier) == R8C.jobTab
		local searchOk = not R8C.jobSearch or R8C.jobSearch == ""
			or string.find(string.lower(job.name .. " " .. job.oreName), R8C.jobSearch, 1, true)
		if tabOk and searchOk then
		local row = frame(jobsList, 0, 0, 1, 0, PANEL2, 0.05)
		row.Position = UDim2.new(0, 0, 0, y)
		row.Size = UDim2.new(1, -8, 0, 86)
		local tierCol = job.tier == "big" and rgb(255, 150, 90) or rgb(140, 220, 160)
		label(row, string.format("%s  [%s]%s", job.name, job.tier:upper(), (state.level == 1 and job.id == "coal_quarry" and not job.savedPct) and "   <- START HERE" or ""), 0.02, 0.04, 0.72, 0.3, 19, CREAM)
		label(row, string.format("%s ore @ %d coins  -  %d faces  -  contract %d  -  Lv %d%s",
			job.oreName, job.price, job.nodes, job.pay, job.level,
			job.savedPct and string.format("  -  RESUME SAVED %.1f%% (progress kept)", job.savedPct) or ""),
			0.02, 0.34, 0.72, 0.26, 14, tierCol)
		label(row, job.desc .. (job.bigFull and "  [cave crews full - TAKE queues you]" or ""), 0.02, 0.62, 0.72, 0.34, 13, MUTED)
		local btn = button(row, job.locked and ("LV " .. job.level) or (job.bigFull and "QUEUE" or (job.savedPct and "RESUME" or "TAKE")),
			0.78, 0.22, 0.19, 0.56, job.locked and rgb(90, 84, 80) or rgb(84, 118, 66), function()
				if job.locked then
					localToast(job.name .. " needs level " .. job.level .. " - finish contracts to level up.")
				else
					jobsPanel.Visible = false
					if R8C.syncBackdrop then R8C.syncBackdrop() end
					R.TakeJob:FireServer(job.id)
				end
			end)
		y += 94
		end
	end
	if y == 0 then
		local row = frame(jobsList, 0, 0, 1, 0, PANEL2, 0.05)
		row.Position = UDim2.new(0, 0, 0, 0); row.Size = UDim2.new(1, -8, 0, 72)
		label(row, "No contracts match -- clear the search or pick ALL.", 0.03, 0.1, 0.94, 0.8, 16, GOLD,
			Enum.TextXAlignment.Center)
		y = 80
	end
	jobsList.CanvasSize = UDim2.new(0, 0, 0, y)
	clearChildren(shopList)
	shopSub.Text = string.format("Coins: %d   Timbers: %d   Pick: %s   (buy in town, near the shop)",
		state.coins, state.timber, state.pickName)
	y = 0
	for _, item in ipairs(state.shop) do
		local row = frame(shopList, 0, 0, 1, 0, PANEL2, 0.05)
		row.Position = UDim2.new(0, 0, 0, y)
		row.Size = UDim2.new(1, -8, 0, 76)
		label(row, item.name .. "  (tier " .. item.tier .. ")", 0.02, 0.05, 0.7, 0.34, 18, CREAM)
		label(row, item.desc, 0.02, 0.44, 0.7, 0.5, 13, MUTED)
		button(row, item.maxed and "MAX" or ((state.coins >= item.price and "BUY " or "") .. item.price .. " coins"), 0.76, 0.2, 0.21, 0.6,
			item.maxed and rgb(90, 84, 80) or (state.coins >= item.price and rgb(84, 118, 66) or rgb(96, 70, 44)), function()
				if item.maxed then localToast(item.name .. " is maxed.")
				elseif state.coins < item.price then
					localToast("Need " .. item.price .. " coins for " .. item.name .. " (you have " .. state.coins .. ").")
				else R.BuyUpgrade:FireServer(item.id) end
			end)
		y += 84
	end
	if y == 0 then
		local row = frame(shopList, 0, 0, 1, 0, PANEL2, 0.05)
		row.Position = UDim2.new(0, 0, 0, 0); row.Size = UDim2.new(1, -8, 0, 72)
		label(row, "No upgrades listed yet -- check back in a moment.", 0.03, 0.1, 0.94, 0.8, 16, GOLD,
			Enum.TextXAlignment.Center)
		y = 80
	end
	shopList.CanvasSize = UDim2.new(0, 0, 0, y)
end

jobsBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	if R8C.closeHowTo then R8C.closeHowTo() end -- Crew D one-modal
	shopPanel.Visible = false; settingsPanel.Visible = false; R8C.trophyPanel.Visible = false
	crewPanel.Visible = false
	if R8C.ref and R8C.ref.workerPanel then R8C.ref.workerPanel.Visible = false end
	jobsPanel.Visible = not jobsPanel.Visible
	refreshPanels(); R8C.syncBackdrop()
end)
shopBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	if R8C.closeHowTo then R8C.closeHowTo() end -- Crew D one-modal
	jobsPanel.Visible = false; settingsPanel.Visible = false; R8C.trophyPanel.Visible = false
	crewPanel.Visible = false
	if R8C.ref and R8C.ref.workerPanel then R8C.ref.workerPanel.Visible = false end
	shopPanel.Visible = not shopPanel.Visible
	refreshPanels(); R8C.syncBackdrop()
end)
local finishLooseArmedUntil = 0
finishBtn.MouseButton1Click:Connect(function()
	if state and state.job and state.job.pct < (state.job.finishPct or 90) then
		localToast(string.format("Finish at %.1f%% mined - you are at %.1f%%. Keep mining!", state.job.finishPct or 90, state.job.pct)); return
	end
	-- Crew D finish honesty: loose chunks do NOT pay at finish
	-- (backpack + cart do) - warn once, second tap settles anyway.
	if state and state.job and (state.job.loose or 0) > 0 and os.clock() >= finishLooseArmedUntil then
		finishLooseArmedUntil = os.clock() + 4
		localToast(state.job.loose .. " loose chunks on the ground won't pay - click them to pick up, or tap FINISH again to settle without them.")
		return
	end
	finishLooseArmedUntil = 0
	R.FinishJob:FireServer()
end)
leaveBtn.MouseButton1Click:Connect(function() R.LeaveJob:FireServer() end)
sendBtn.MouseButton1Click:Connect(function()
	if state and state.job and (state.job.cartLoad or 0) <= 0 then
		localToast("Cart is empty - load ore first (click chunks, then click the cart)."); return
	end
	R.SendCart:FireServer()
end)
beamBtn.MouseButton1Click:Connect(function()
	-- shore the nearest unstable zone (server validates distance)
	if state and state.job then
		for zi, zone in ipairs(state.job.zones) do
			if zone.unstable and not zone.shored then
				R.InstallBeam:FireServer(zi)
				return
			end
		end
	end
end)

---------------------------------------------------------------- LIGHTING
local function applyLighting()
	if not state then return end
	local env = state.environment
	if env and env.dayNight and not (state.location == "site" and state.job
		and state.job.kind == "cave") then
		-- interpolate the server clock locally between state pushes
		local clock = R8C.envClock or env.clock or 16.4
		local span = 19.8 - 6.2
		local travelled = (tick() - R8C.envClockAt) * span / (16 * 60)
		local t = ((clock - 6.2) + travelled) % (span * 2)
		if t > span then t = span * 2 - t end
		clock = 6.2 + t
		local sun = math.sin(math.clamp(t / span, 0, 1) * math.pi)
		Lighting.ClockTime = clock
		Lighting.Brightness = 1.15 + sun * 1.15
		local amb = 58 + math.floor(sun * 54)
		Lighting.Ambient = rgb(amb, amb - 2, amb + 8)
		Lighting.OutdoorAmbient = rgb(amb + 12, amb + 10, amb + 16)
		Lighting.FogColor = sun > 0.35 and rgb(196, 178, 158) or rgb(104, 102, 124)
		Lighting.FogStart = 260; Lighting.FogEnd = 780
	elseif state.location == "site" and state.job and state.job.kind == "cave" then
		Lighting.ClockTime = 0
		Lighting.Brightness = 0.75
		Lighting.Ambient = rgb(56, 52, 66) -- cave stays lantern-dark but readable
		Lighting.OutdoorAmbient = rgb(30, 30, 42)
		Lighting.FogColor = rgb(24, 24, 34)
		Lighting.FogStart = 26
		Lighting.FogEnd = 165
	elseif state.location == "site" then
		Lighting.ClockTime = 13.6
		Lighting.Brightness = 2.4
		Lighting.Ambient = rgb(112, 108, 112)
		Lighting.OutdoorAmbient = rgb(124, 120, 124)
		Lighting.FogColor = rgb(206, 196, 178)
		Lighting.FogStart = 300
		Lighting.FogEnd = 900
	else
		Lighting.ClockTime = 15.2
		Lighting.Brightness = 2.2
		Lighting.Ambient = rgb(132, 124, 112)
		Lighting.OutdoorAmbient = rgb(140, 134, 126)
		Lighting.FogColor = rgb(196, 178, 158)
		Lighting.FogStart = 260
		Lighting.FogEnd = 780
	end
end

---------------------------------------------------------------- STATE
R.StateUpdate.OnClientEvent:Connect(function(s)
	state = s
	if s.sound then
		soundVol = math.clamp(s.sound.vol or 0.8, 0, 1)
		soundMuted = s.sound.muted == true
	end
	if s.settings then
		textScale = math.clamp(s.settings.textScale or 1, 0.85, 1.5)
		reducedFx = s.settings.reducedFx == true
		highContrast = s.settings.highContrast == true
		reducedMotion = s.settings.reducedMotion == true
		if s.settings.promptDisplay == "key" or s.settings.promptDisplay == "tap"
			or s.settings.promptDisplay == "both" then
			promptDisplay = s.settings.promptDisplay
		end
		R8C.refreshHelp()
		if s.settings.detailLevel == "low" or s.settings.detailLevel == "medium" or s.settings.detailLevel == "high" then
			detailLevel = s.settings.detailLevel
		end
		applyUiScale(textScale)
		topBar.BackgroundTransparency = highContrast and 0 or 0.12
		objBar.BackgroundTransparency = highContrast and 0 or 0.08
	end
	refreshSoundButtons()
	setAmbient(s.job and (s.job.kind == "cave" and "cave" or "quarry") or "hub")
	if s.pickName and s.pickName ~= pickTierKey and player.Character then buildPickaxe(player.Character) end -- R9 tier swap rebuilds in-hand model
	R8C.pillLabels.coin.Text = tostring(s.coins)
	R8C.pillLabels.level.Text = string.format("Lv %d  %d/%d XP", s.level, s.xp, s.xpNext)
	R8C.pillLabels.timber.Text = tostring(s.timber) .. " timber"
	R8C.pillLabels.pick.Text = s.pickName or ""
	R8C.stepLabel.Text = not s.job and "STEP 1"
		or (s.job.cartLoad >= s.job.cartCap and "STEP 5")
		or (s.job.backpack >= s.job.packCap and "STEP 4")
		or (s.job.loose > 0 and s.job.backpack == 0 and "STEP 3") or "STEP 2"
	if s.job then
		local teach = ""
		if not (s.seen and s.seen.firstPerfect) and s.job.pct < 1 and s.job.backpack == 0 and s.job.loose == 0 then teach = "  |  HOLD Left Mouse on a glowing crack, RELEASE in the gold"
		elseif s.job.cartLoad >= s.job.cartCap then teach = "  |  Cart full - click it to send to the tipple"
		elseif s.job.loose > 0 and s.job.backpack == 0 then teach = "  |  Click loose chunks to pick them up"
		elseif s.job.backpack >= s.job.packCap then teach = "  |  Backpack full - click the cart to load it" end
		objLabel.Text = string.format("%s: %.1f%% mined (finish at %.1f%%)   Backpack %d/%d   Cart %d/%d %s   Loose %d%s%s",
			s.job.name, s.job.pct, s.job.finishPct, s.job.backpack, s.job.packCap,
			s.job.cartLoad, s.job.cartCap, s.job.cartState ~= "idle" and "(rolling)" or "",
			s.job.loose, (s.job.crewCarry or 0) > 0 and ("   Crew carrying " .. s.job.crewCarry) or "",
			(s.job.bonusMet and "   FOREMAN BONUS MET" or "") .. teach)
		local goal
		if s.job.pct < 25 then goal = "Next goal: 25% mined"
		elseif s.job.pct < 50 then goal = "Next goal: 50% mined"
		elseif s.job.pct < 75 then goal = "Next goal: 75% mined"
		elseif s.job.pct < s.job.finishPct then goal = "Next goal: " .. s.job.finishPct .. "% - finish unlocks"
		elseif not s.job.bonusMet then goal = "Next goal: foreman zone " .. "90% for +15% pay"
		elseif s.job.pct < 100 then goal = "Next goal: 100% + tip"
		else goal = "Fully mined - FINISH for full pay" end
		objLabel.Text ..= "   |   " .. goal
			.. ((s.perfects or 0) > 0 and ("   |   Perfects " .. s.perfects) or "")
		-- cart load/send only: objective above already says click cart
		progBg.Visible = true
		progFill.Size = UDim2.new(math.clamp(s.job.pct / 100, 0, 1), 0, 1, 0)
		for i, tick in ipairs(R8C.strataTicks or {}) do
			tick.BackgroundTransparency = s.job.pct >= i * 25 and 0 or 0.6
		end
		finishBtn.Visible = true
		jobsBtn.Text = "TAKE A JOB" -- sweepA in-contract
		local canFinish = s.job.pct >= (s.job.finishPct or 90)
		finishBtn.Text = canFinish and "\u{2605} FINISH" or string.format("FINISH %.1f%% (%.1f%%)", s.job.finishPct or 90, s.job.pct)
		finishBtn.BackgroundColor3 = canFinish and rgb(34, 158, 92) or rgb(95, 95, 105)
		leaveBtn.Visible = true
		leaveBtn.Text = "LEAVE"
		sendBtn.Visible = true
		sendBtn.BackgroundColor3 = (s.job.cartLoad or 0) > 0 and rgb(206, 140, 26) or rgb(95, 95, 105)
		local anyUnstable = false
		for _, zone in ipairs(s.job.zones) do
			if zone.unstable and not zone.shored then anyUnstable = true end
		end
		beamBtn.Visible = anyUnstable
		warnLabel.Text = s.job.warningZone and "!! CAVE-IN -- GET OUT OF THE RED RING !!" or ""
	else
		objLabel.Text = "Copper Creek: take a contract, mine the glowing cracks, haul ore to the tipple."
		-- Crew D first-step: fresh + starter coins unspent = SHOP
		-- first (welcome/how-to/Gus agree); saved/queue override below
		if (s.jobsDone or 0) == 0 and (s.coins or 0) >= 500 then
			objLabel.Text = "SHOP first: 600 starter coins buy a Steel Pick (or Ore Backpack 500) - then TAKE A JOB, Coal Creek Quarry."
		end
		if s.jobs then for _, j in ipairs(s.jobs) do
			if j.savedPct and j.savedPct > 0 then
				objLabel.Text = string.format("Saved contract waiting: %s at %.1f%% mined - RESUME from TAKE A JOB.", j.name, j.savedPct)
				break
			end
		end end
		if s.bigQueue and s.bigQueue.pos then
			objLabel.Text = string.format("Queued #%d for a cave crew (%d/%d caves running) - you head underground automatically. QUICK quarries are open now, LEAVE QUEUE cancels.",
				s.bigQueue.pos, s.bigQueue.active, s.bigQueue.cap)
		end
		progBg.Visible = false
		finishBtn.Visible = false
		jobsBtn.Text = (s.jobsDone or 0) > 0 and "NEXT JOB \u{25B8}" or "TAKE A JOB" -- sweepA
		leaveBtn.Visible = (s.bigQueue and s.bigQueue.pos ~= nil) or false
		leaveBtn.Text = (s.bigQueue and s.bigQueue.pos) and "LEAVE QUEUE" or "LEAVE"
		sendBtn.Visible = false
		beamBtn.Visible = false
		warnLabel.Text = ""
	end
	comboLabel.Text = (s.combo and s.combo >= 2) and ("COMBO x" .. s.combo ..
		(s.combo >= 15 and "  LEGENDARY" or s.combo >= 10 and "  BLAZING" or s.combo >= 5 and "  HOT" or "")) or ""
	comboLabel.TextSize = s.combo and s.combo >= 15 and 30 or s.combo and s.combo >= 10 and 26 or 22
	comboLabel.TextColor3 = s.combo and s.combo >= 10 and rgb(255, 170, 80) or GOLD
	comboLabel.Visible = comboLabel.Text ~= ""
	warnLabel.Visible = warnLabel.Text ~= ""
	applyLighting()
	if s.coop then
		coopBtn.Visible = s.coop.enabled and s.job ~= nil
		if not coopBtn.Visible then crewPanel.Visible = false end
		if s.coop.enabled and s.coop.pendingInvite then
			inviteFromName = s.coop.pendingInvite.from
			inviteJobTitle = s.coop.pendingInvite.jobTitle
			inviteDeadline = os.clock() + (s.coop.pendingInvite.expiresIn or 45)
			inviteBanner.Visible = true
		else
			inviteBanner.Visible = false
		end
		if s.coop.enabled and s.job then
			crewMembersLbl.Text = "Crew (" .. (s.coop.crew or 1) .. "/"
				.. (s.coop.maxCrew or 2) .. "): " .. table.concat(s.coop.members, " + ")
				.. (s.coop.isOwner and "  |  you call FINISH" or "  |  owner calls FINISH")
			crewHintLbl.Text = s.coop.isOwner
				and ((s.coop.crew or 1) >= (s.coop.maxCrew or 2)
					and "Crew is full." or "Invite a player in town:")
				or "Only the contract owner can invite."
			local roster = s.coop.roster or {}
			for i, row in ipairs(rosterRows) do
				local entry = roster[i]
				if entry and s.coop.isOwner then
					row.lbl.Visible = true
					row.btn.Visible = true
					row.name = entry.eligible and entry.name or nil
					row.lbl.Text = entry.name .. "  Lv " .. entry.level .. " - " .. entry.status
					row.btn.Text = entry.eligible and "INVITE" or "—"
					row.btn.BackgroundColor3 = entry.eligible and rgb(52, 116, 72)
						or rgb(84, 88, 92)
					row.btn.Active = entry.eligible == true
				else
					row.lbl.Visible = false
					row.btn.Visible = false
					row.name = nil
				end
			end
			if s.coop.outgoingInvite then
				outgoingLbl.Text = "Invite out to " .. s.coop.outgoingInvite.to
					.. " (" .. s.coop.outgoingInvite.expiresIn .. "s)"
				cancelInviteBtn.Visible = true
			else
				outgoingLbl.Text = #roster > 6
					and ("+" .. (#roster - 6) .. " more players online") or ""
				cancelInviteBtn.Visible = false
			end
			leaveCrewBtn.Visible = (s.coop.crew or 1) > 1
		end
		if s.job and #(s.coop.members or {}) > 1 then
			objLabel.Text ..= "   |   Crew: " .. table.concat(s.coop.members, " + ")
		end
	end
	-- next-goal HUD, always (hub + site): cheapest next gear buy,
	-- repeatable timber / cosmetic gilded excluded
	do
		local nbName, nbPrice = nil, nil
		local names = { pick = "Next Pick", pack = "Ore Backpack", lamp = "Lantern",
			boots = "Boots", cart = "Mine Cart", drill = "Pneumatic Drill" }
		for _, item in ipairs(s.shop or {}) do
			if names[item.id] and item.price and not item.maxed
				and (not nbPrice or item.price < nbPrice) then
				nbName, nbPrice = names[item.id], item.price
			end
		end
		objLabel.Text ..= nbPrice and ("   |   Next buy: " .. nbName .. " " .. nbPrice
			.. ((s.coins or 0) >= nbPrice and " - READY in SHOP"
				or " - need " .. (nbPrice - (s.coins or 0)) .. " more"))
			or "   |   Shop maxed"
	end
	if s.contracts and ((s.seen and s.seen.firstFinish) or s.level > 1) then -- round 7 first-5 declutter
		local dc, wc = s.contracts.daily, s.contracts.weekly
		objLabel.Text ..= string.format("   |   Daily: %s %d/%d%s   Weekly: %s %d/%d%s",
			dc.text, math.min(dc.prog, dc.goal), dc.goal, dc.done and " DONE" or "",
			wc.text, math.min(wc.prog, wc.goal), wc.goal, wc.done and " DONE" or "")
	end
	prestigeBtn.Visible = s.prestige ~= nil and s.prestige.enabled and not s.job
	if os.clock() >= prestigeArmedUntil and prestigeBtn.Text ~= "\u{2605} PRESTIGE" then prestigeBtn.Text = "\u{2605} PRESTIGE" end
	local isRiding = riding()
	local isPassenger = isRiding and s.job.cartRide.role == "passenger"
	rideBar.Visible = isRiding
	rideFwdBtn.Visible = isRiding and not isPassenger
	rideRevBtn.Visible = isRiding and not isPassenger
	rideBrakeBtn.Visible = isRiding and not isPassenger
	if isRiding then
		local cr = s.job.cartRide
		rideLabel.Text = string.format("Cart %d/%d - load it, then SEND CART to the tipple",
			s.job.cartLoad, s.job.cartCap)
	end
	R8C.trophyBtn.Visible = not s.job
	if s.environment then
		R8C.envClock = s.environment.clock; R8C.envClockAt = tick()
		weatherOn = s.environment.weather == true
	end
	-- PW lesson: rebuild open panels only when inputs changed
	local psig = tostring(s.coins) .. "|" .. tostring(s.level)
		.. "|" .. tostring(s.jobsDone) .. "|" .. tostring(s.location)
		.. "|" .. tostring(s.timber) .. "|" .. tostring(s.pickName)
	-- Crew D: savedPct/bigFull/locked must refresh an open TAKE A JOB
	-- panel (leaving a contract changed none of coins/level/location).
	if type(s.jobs) == "table" then
		for _, j in ipairs(s.jobs) do
			psig ..= "|" .. tostring(j.id) .. ":" .. tostring(j.savedPct)
				.. ":" .. tostring(j.bigFull) .. ":" .. tostring(j.locked)
		end
	end
	if type(s.upgrades) == "table" then
		local ids = {} for id in pairs(s.upgrades) do ids[#ids + 1] = id end
		table.sort(ids)
		for _, id in ipairs(ids) do
			local u = s.upgrades[id]
			psig ..= "|" .. id .. "=" .. tostring(type(u) == "table" and u.tier or u)
		end
	end
	if psig ~= R8C.panelSig then
		R8C.panelSig = psig
		if jobsPanel.Visible or shopPanel.Visible then refreshPanels() end
	end
	if R8C.trophyPanel.Visible then R8C.refreshTrophies() end
	-- workers cards follow server crew truth, rebuilt only on change
	if R8C.ref and R8C.ref.workerPanel and R8C.ref.workerPanel.Visible then
		local wsig = ""
		for _, w in ipairs(s.workerDefs or {}) do
			wsig ..= w.id .. ":" .. tostring(w.hired) .. ":" .. tostring(w.station)
				.. ":" .. tostring(w.worked) .. "|"
		end
		if wsig ~= R8C.workerSig then
			R8C.workerSig = wsig; R8C.ref.refreshWorkers()
		end
	end
end)

---------------------------------------------------------------- PICKAXE VIEWMODEL
local pickModel = nil
local swingAnimT = -1
buildPickaxe = function(char) -- R9 forward-declared above
	if pickModel then pickModel.model:Destroy() pickModel = nil end -- pickModel is a table {model,weld}
	-- R9 tier variants: head/handle colors follow owned pick (state.pickName)
	local pn = (state and state.pickName) or ""
	pickTierKey = pn
	local headCol, handleCol = rgb(96, 98, 106), rgb(122, 88, 56)
	if pn:find("Steel") then headCol = rgb(150, 156, 168)
	elseif pn:find("Reinforced") then headCol, handleCol = rgb(110, 130, 150), rgb(96, 66, 40)
	elseif pn:find("Carbide") then headCol, handleCol = rgb(70, 74, 92), rgb(60, 48, 44)
	elseif pn:find("Titan") then headCol, handleCol = rgb(196, 210, 226), rgb(48, 52, 64) end
	local gilded = pn:find("Gilded") ~= nil
	local hand = char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")
	if not hand then return end
	local g = Instance.new("Model")
	g.Name = "PickaxeView"
	g.Parent = char
	local function part(name, shape, sx, sy, sz, off, rot, color, mat)
		local p = Instance.new(shape == "wedge" and "WedgePart" or "Part")
		p.Name = name
		p.Size = Vector3.new(sx, sy, sz)
		p.Color = color
		p.Material = mat
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Parent = g
		local weld = Instance.new("Weld")
		weld.Part0 = hand
		weld.Part1 = p
		weld.C0 = CFrame.new(off) * CFrame.Angles(rot.X, rot.Y, rot.Z)
		weld.Parent = p
		return p, weld
	end
	local handle, handleWeld = part("Handle", "box", 0.34, 3.4, 0.34,
		Vector3.new(0, -0.6, -0.4), Vector3.new(math.rad(72), 0, 0),
		handleCol, Enum.Material.Wood) -- R9 tier handle
	part("GripWrap", "box", 0.44, 0.9, 0.44, Vector3.new(0, -0.25, -0.25),
		Vector3.new(math.rad(72), 0, 0), rgb(84, 60, 40), Enum.Material.Leather)
	for i = 0, 2 do -- round 7 verb detail: leather grip wrap rings
		part("GripRing", "box", 0.5, 0.16, 0.5,
			Vector3.new(0, -0.52 + i * 0.27, -0.16 - i * 0.085),
			Vector3.new(math.rad(72), 0, 0), rgb(62, 44, 30), Enum.Material.Leather)
	end
	part("HeadBar", "box", 3.1, 0.42, 0.42, Vector3.new(0, -1.15, -1.95),
		Vector3.new(0, 0, 0), gilded and rgb(226, 182, 70) or headCol, Enum.Material.Metal) -- R9 tier/gilded head
	part("PickPointL", "wedge", 1.5, 0.5, 0.4, Vector3.new(-1.95, -1.5, -1.95),
		Vector3.new(0, 0, math.rad(128)), rgb(120, 122, 132), Enum.Material.Metal)
	part("PickPointR", "wedge", 1.5, 0.5, 0.4, Vector3.new(1.95, -1.5, -1.95),
		Vector3.new(0, 0, math.rad(-128)), rgb(120, 122, 132), Enum.Material.Metal)
	for _, sx in ipairs({ -1.25, 1.25 }) do -- head rivets
		part("HeadRivet", "box", 0.24, 0.24, 0.5, Vector3.new(sx, -1.15, -1.95),
			Vector3.new(0, 0, 0), rgb(150, 130, 80), Enum.Material.Metal)
	end
	part("HeadBand", "box", 0.6, 0.6, 0.6, Vector3.new(0, -1.15, -1.95),
		Vector3.new(0, 0, 0), rgb(70, 70, 78), Enum.Material.Metal)
	-- R9 hit-origin marker at the pick point (debris/FX already land on
	-- the server hit pos; this names the modeled tip that reaches it)
	part("HeadEdgeL", "box", 1.5, 0.16, 0.46, Vector3.new(-1.15, -0.9, -1.95),
		Vector3.new(0, 0, math.rad(10)), rgb(255, 240, 200), Enum.Material.Metal)
	part("HeadEdgeR", "box", 1.5, 0.16, 0.46, Vector3.new(1.15, -0.9, -1.95),
		Vector3.new(0, 0, math.rad(-10)), rgb(255, 240, 200), Enum.Material.Metal)
	part("TierBand", "box", 0.56, 0.34, 0.56, Vector3.new(0, 0.62, -0.72),
		Vector3.new(math.rad(72), 0, 0), gilded and rgb(245, 196, 84) or rgb(64, 180, 200),
		Enum.Material.Metal)
	part("Pommel", "box", 0.62, 0.62, 0.62, Vector3.new(0, 0.95, -0.82),
		Vector3.new(math.rad(72), 0, 0), gilded and rgb(245, 196, 84) or headCol, Enum.Material.Metal)
	if gilded then
		part("GemInlay", "box", 0.34, 0.34, 0.2, Vector3.new(0, -1.15, -2.22),
			Vector3.new(0, 0, math.rad(45)), rgb(90, 230, 255), Enum.Material.Neon)
	end
	part("CharmChain", "box", 0.09, 0.7, 0.09, Vector3.new(0.32, 0.55, -0.7),
		Vector3.new(0, 0, math.rad(12)), rgb(70, 70, 78), Enum.Material.Metal)
	part("CharmLamp", "box", 0.42, 0.52, 0.42, Vector3.new(0.4, 0.08, -0.7),
		Vector3.new(0, 0, 0), rgb(255, 196, 90), Enum.Material.Neon)
	local tipPart = part("PickTip", "box", 0.18, 0.18, 0.18, Vector3.new(2.55, -1.95, -1.95),
		Vector3.new(0, 0, 0), rgb(255, 230, 160), Enum.Material.Neon)
	tipPart.Transparency = 0.55
	pickModel = { model = g, weld = handleWeld,
		baseC0 = handleWeld.C0, parts = g:GetChildren() }
	-- welds for non-handle parts are static; animate whole model via handle weld only
	-- (other parts welded to hand directly, so store their welds too)
	pickModel.welds = {}
	for _, p in ipairs(g:GetChildren()) do
		local w = p:FindFirstChildOfClass("Weld")
		if w then table.insert(pickModel.welds, { weld = w, base = w.C0 }) end
	end
end
local function onCharacter(char)
	task.wait(0.3)
	buildPickaxe(char)
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then task.spawn(onCharacter, player.Character) end

local function playSwingAnim()
	swingAnimT = 0
end

---------------------------------------------------------------- DEBRIS FX
local debris = {}
R.SwingFX.OnClientEvent:Connect(function(_who, pos, quality, _ore, combo)
	if typeof(pos) ~= "Vector3" then return end
	if quality == "perfect" then
		playSound("verb", "perfect")
		popup(combo and combo >= 3 and ("PERFECT!  combo x" .. combo) or "PERFECT!", GOLD)
		popupLabel.TextSize = combo and combo >= 15 and 46 or combo and combo >= 10 and 42 or combo and combo >= 5 and 38 or 30
	elseif quality == "good" then playSound("verb", "good"); popup("GOOD HIT", rgb(220, 205, 170)); popupLabel.TextSize = 24
	elseif quality == "glance" then playSound("verb", "glance"); popup("GLANCED - release in the gold", rgb(200, 170, 150)); popupLabel.TextSize = 20
	elseif quality == "drill" then playSound("verb", "drill")
	elseif quality == "pickup" then playSound("verb", "pickup"); popup("+1 CHUNK", rgb(170, 240, 180)); popupLabel.TextSize = 30
	elseif quality == "finish" then playSound("success", "finish"); popup("CONTRACT COMPLETE!", GOLD); popupLabel.TextSize = 34
	elseif quality == "cavein" then playSound("success", "cavein"); popup("CAVE-IN!", rgb(255, 120, 90)); popupLabel.TextSize = 34
	elseif quality == "warning" then playSound("success", "warning"); popup("DUST FROM THE ROOF!", rgb(255, 170, 110)); popupLabel.TextSize = 30 end
	if reducedFx or reducedMotion or #debris > 90 then return end -- FX perf cap / accessibility
	local n = quality == "perfect" and 16 or quality == "cavein" and 30 or quality == "warning" and 12 or 8
	local col = quality == "perfect" and rgb(255, 220, 140) or rgb(150, 140, 132)
	for i = 1, n do
		local p = Instance.new("Part")
		p.Name = "Debris"
		p.Size = Vector3.new(0.32, 0.32, 0.32)
		p.Shape = Enum.PartType.Ball
		p.Color = col
		p.Material = quality == "perfect" and Enum.Material.Neon or Enum.Material.Slate
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CFrame = CFrame.new(pos)
		p.Parent = Workspace
		table.insert(debris, { part = p,
			vel = Vector3.new((math.random() - 0.5) * 13, math.random() * 9 + 3, (math.random() - 0.5) * 13),
			life = 0.85 })
	end
	-- expanding hit ring at the crack (verb feel; reduced FX returned above)
	if quality == "perfect" or quality == "good" then
		local ring = Instance.new("Part")
		ring.Name = "HitRing"; ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.18, 1.2, 1.2)
		ring.Color = quality == "perfect" and rgb(255, 220, 120) or rgb(220, 230, 240)
		ring.Material = Enum.Material.Neon; ring.Transparency = 0.25
		ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
		ring.CanTouch = false; ring.CastShadow = false
		ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
		ring.Parent = Workspace
		task.spawn(function()
			for i = 1, 10 do
				local d = 1.2 + i * 0.55
				ring.Size = Vector3.new(0.18, d, d)
				ring.Transparency = 0.25 + i * 0.07
				task.wait(0.03)
			end
			ring:Destroy()
		end)
	end
	-- small camera kick on perfect (off with reduced FX)
	if quality == "perfect" and not reducedFx and not reducedMotion then
		local cam = Workspace.CurrentCamera
		if cam then cam.CFrame = cam.CFrame * CFrame.Angles(math.rad(-0.7), 0, 0) end
	end
end)

---------------------------------------------------------------- AIM + INPUT
local function raycastAim(screenPos)
	local cam = Workspace.CurrentCamera
	if not cam then return nil end
	local mouse = screenPos or UserInputService:GetMouseLocation()
	local ray = cam:ScreenPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then table.insert(exclude, p.Character) end
	end
	-- Occlusion pass (trash-click class): NPCs, translucent decor and
	-- crack dressing in front of a weak point/chunk/cart must not eat
	-- the click. Skip and re-cast; opaque rock/walls still stop the ray
	-- (face-rock fallback below then finds the nearest crack).
	local hit = nil
	for _ = 1, 8 do
		params.FilterDescendantsInstances = exclude
		hit = Workspace:Raycast(ray.Origin, ray.Direction * 60, params)
		if not hit or not hit.Instance then return nil end
		local inst0 = hit.Instance
		if inst0:GetAttribute("nodeId") or inst0:GetAttribute("chunkId")
			or (inst0.Parent and inst0.Parent.Name == "OreCart")
			or inst0.Name == "FaceRock" or inst0.Name == "Vein" then
			break
		end
		local skip = (inst0.Transparency and inst0.Transparency > 0.3)
			or inst0:GetAttribute("DecorLOD") == true -- DEEP-H opaque decor/signs ate crack clicks
			or inst0.Name == "Sign" or inst0.Name == "SignTrim" or inst0.Name == "SignBackPoster"
		local anc = inst0.Parent
		while anc and not skip do
			if anc:FindFirstChildOfClass("Humanoid") then skip = true end
			anc = anc.Parent
		end
		if not skip then break end
		table.insert(exclude, inst0)
		hit = nil
	end
	if not hit or not hit.Instance then return nil end
	local inst = hit.Instance
	local nodeId = inst:GetAttribute("nodeId")
	local weakIdx = inst:GetAttribute("weakIdx")
	local chunkId = inst:GetAttribute("chunkId")
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local dist = root and (root.Position - hit.Position).Magnitude or 999
	if nodeId and weakIdx then
		local aim = math.clamp(1 - (hit.Position - inst.Position).Magnitude / 1.7, 0, 1)
		return { kind = "weak", nodeId = nodeId, weakIdx = weakIdx, inst = inst,
			aim = math.max(0.35, aim), pos = hit.Position, dist = dist }
	end
	if chunkId then
		return { kind = "chunk", chunkId = chunkId, inst = inst, pos = hit.Position, dist = dist }
	end
	local name = inst.Name
	if inst.Parent and inst.Parent.Name == "OreCart" then
		return { kind = "cart", inst = inst, pos = hit.Position, dist = dist }
	end
	if name == "FaceRock" or name == "Vein" then
		-- hitting rock near a crack: find nearest weak core in that node model
		local model = inst.Parent
		if model then
			local best, bestD = nil, 1e9
			for _, d in ipairs(model:GetChildren()) do
				local nid = d:GetAttribute("nodeId")
				if nid then
					local dd = (d.Position - hit.Position).Magnitude
					if dd < bestD then bestD, best = dd, d end
				end
			end
			if best then
				return { kind = "weak", inst = best, nodeId = best:GetAttribute("nodeId"),
					weakIdx = best:GetAttribute("weakIdx"),
					aim = math.clamp(0.55 - bestD * 0.09, 0.05, 0.55),
					pos = hit.Position, dist = dist }
			end
		end
	end
	return nil
end

local hoverHighlight = Instance.new("Highlight")
hoverHighlight.FillTransparency = 0.55
hoverHighlight.OutlineTransparency = 0.1
hoverHighlight.FillColor = GOLD
hoverHighlight.OutlineColor = rgb(255, 220, 140)
hoverHighlight.Parent = gui
local function panelOpen()
	if jobsPanel.Visible or shopPanel.Visible or settingsPanel.Visible or R8C.trophyPanel.Visible or crewPanel.Visible
		or (R8C.ref and R8C.ref.workerPanel and R8C.ref.workerPanel.Visible)
		or (R8C.ref and R8C.ref.dlg and R8C.ref.dlg.Visible) then return true end
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then
		for _, d in ipairs(pg:GetDescendants()) do
			if d.Name == "DeepHowToCard" and d.Visible then return true end
		end
	end
	return false
end

local chargeScreenPos = nil
local hubToastAt = 0
local lmbHeld = false
local rideWas, lastRideKey, rideAcc = false, nil, 0
local function beginCharge(screenPos, isTouch)
	if riding() then return end -- LMB is cart throttle while riding
	if panelOpen() then return end
	if not state then localToast("Still loading - give it a second.") return end
	if state.location ~= "site" then
		if tick() - (hubToastAt) > 3 then
			hubToastAt = tick()
			localToast("Click TAKE A JOB (top-left) and take a contract first.")
		end
		return
	end
	if tick() < swingCooldownUntil then return end
	chargeScreenPos = screenPos
	hover = raycastAim(screenPos)
	if hover and hover.kind == "chunk" then
		R.PickupOre:FireServer(hover.chunkId)
		return
	end
	if hover and hover.kind == "cart" then
		if state.job and state.job.backpack > 0 and state.job.cartLoad < state.job.cartCap then
			R.DepositOre:FireServer()
		else
			R.SendCart:FireServer()
		end
		return
	end
	if state.drill and hover and hover.kind == "weak" then
		drilling = true -- hold Left Mouse to bore (no F key)
		return
	end
	-- mobile: a touch that is not on a crack/chunk/cart is a camera drag,
	-- not a swing - do not start charging (no whiff toast on release)
	if isTouch and not (hover and hover.kind == "weak") then return end
	charging = true
	chargeStart = tick()
	chargePower = 0
	meterBg.Visible = true
	meterLabel.Visible = true
end

local function releaseCharge()
	if drilling then drilling = false return end
	if not charging then return end
	charging = false
	meterBg.Visible = false
	meterLabel.Visible = false
	swingCooldownUntil = tick() + 0.55
	playSwingAnim()
	local aimNow = raycastAim(chargeScreenPos) or hover
	if aimNow and aimNow.kind == "weak" then
		R.Swing:FireServer(aimNow.nodeId, aimNow.weakIdx, chargePower, aimNow.aim)
	else
		localToast("Whiff! Hold Left Mouse while aiming at a glowing crack, release in the gold.")
	end
end

R.OpenPanel.OnClientEvent:Connect(function(which)
	jobsPanel.Visible = which == "jobs"; shopPanel.Visible = which == "shop"
	settingsPanel.Visible = false; R8C.trophyPanel.Visible = false; crewPanel.Visible = false
	if R8C.ref and R8C.ref.workerPanel then R8C.ref.workerPanel.Visible = false end
	if which == "jobs" or which == "shop" then refreshPanels() end
	if R8C.syncBackdrop then R8C.syncBackdrop() end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.Escape and panelOpen() then R8C.closeAllPanels() return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then lmbHeld = true end
	if processed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		beginCharge(UserInputService:GetMouseLocation())
	elseif input.UserInputType == Enum.UserInputType.Touch then
		beginCharge(Vector2.new(input.Position.X, input.Position.Y), true)
	end -- sprint handled per-frame from server walkSpeed (exact restore)
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then lmbHeld = false end
	if riding() then charging, drilling = false, false return end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		releaseCharge()
	end
end)

---------------------------------------------------------------- FRAME LOOP
RunService.RenderStepped:Connect(function(dt)
	dt = dt or 0.016
	layoutClock += dt
	if layoutClock > 1 then
		layoutClock = 0
		layoutForViewport()
		if R8C.layoutPanels then R8C.layoutPanels() end
		if R8C.syncBackdrop then R8C.syncBackdrop() end
		local cam2 = Workspace.CurrentCamera
		if cam2 then helpLabel.Visible = cam2.ViewportSize.X >= 700 end
	end
	local humS = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humS and state and state.walkSpeed then
		local okS, sprinting = pcall(function() return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) end)
		humS.WalkSpeed = (okS and sprinting) and state.walkSpeed * 1.38 or state.walkSpeed
	end
	-- toast queue drain (pay/level toasts no longer overwrite each other)
	if toastLabel.Text ~= "" and tick() > toastUntil then
		toastLabel.Text = table.remove(toastQueue, 1) or ""
		toastLabel.Visible = toastLabel.Text ~= ""
		if toastLabel.Text ~= "" then toastUntil = tick() + 3.4 end
	end
	if popupLabel.Text ~= "" and tick() > popupUntil then popupLabel.Text = ""; popupLabel.Visible = false end
	-- power meter: ping-pong sweep, sweet zone is the gold band
	if charging then
		local t = (tick() - chargeStart) / 0.92
		local cyc = t % 2
		chargePower = cyc < 1 and cyc or 2 - cyc
		needle.Position = UDim2.new(chargePower, 0, -0.18, 0)
		local inSweet = chargePower >= 0.72 and chargePower <= 0.88
		needle.BackgroundColor3 = inSweet and GOLD or rgb(255, 240, 210)
		needle.Size = UDim2.new(inSweet and 0.016 or 0.008, 0, 1.36, 0)
		sweetZone.BackgroundTransparency = inSweet and 0
			or reducedMotion and 0.25
			or 0.25 + 0.2 * math.abs(math.sin(tick() * 6))
		meterLabel.Text = inSweet and "RELEASE - PERFECT zone!" or "HOLD to charge -- release in the PERFECT zone"
		meterLabel.TextColor3 = inSweet and GOLD or MUTED
	end
	-- crosshair follows mouse, gold over cracks
	local mouse = UserInputService:GetMouseLocation()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	hover = (state and state.location == "site" and not panelOpen()) and raycastAim() or nil
	local hot = hover and hover.kind == "weak" and hover.aim >= 0.62
	local col = hot and GOLD or CREAM
	local gap = (charging and not reducedMotion) and 16 or 11
	local len = 11
	local pos = { { 0, -gap - len / 2, 3, len }, { 0, gap + len / 2, 3, len },
		{ -gap - len / 2, 0, len, 3 }, { gap + len / 2, 0, len, 3 } }
	for i, f in ipairs(cross) do
		f.Position = UDim2.fromOffset(mouse.X + pos[i][1], mouse.Y + pos[i][2])
		f.Size = UDim2.fromOffset(pos[i][3], pos[i][4])
		f.BackgroundColor3 = col
	end
	crossDot.Position = UDim2.fromOffset(mouse.X, mouse.Y)
	crossDot.BackgroundColor3 = col
	if hover and hover.kind == "weak" and hover.dist > 23 then
		hintLabel.Text = "Too far - walk closer to the face"
	elseif hover and hover.kind == "weak" then
		hintLabel.Text = hot and "Diamond crack! Hold, release in the PERFECT zone" or "Closer to the diamond crack center..."
	elseif hover and hover.kind == "chunk" then
		hintLabel.Text = "Click: pick up ore chunk"
	elseif hover and hover.kind == "cart" then
		hintLabel.Text = (state.job and state.job.backpack > 0 and state.job.cartLoad < state.job.cartCap)
			and "Click: load cart" or "Click: send cart to tipple"
	elseif state and state.location == "site" and state.drill then
		hintLabel.Text = "Hold Left Mouse on a crack: drill  (heat " .. (state.drillHeat or 0) .. "%)"
	else
		hintLabel.Text = ""
	end
	hintLabel.Visible = hintLabel.Text ~= ""
	hoverHighlight.Adornee = (hover and hover.inst) or nil
	-- DEEP-G weak-point ring: dashed segments around the crack centre,
	-- shrinking as aim quality rises, gold in the diamond zone. Pool
	-- lives on R8C (main chunk register headroom).
	do
		if not R8C.weakSegs then
			R8C.weakSegs = {}
			for i = 1, 10 do
				local seg = Instance.new("Part")
				seg.Name = "WeakSeg"; seg.Anchored = true
				seg.CanCollide = false; seg.CanQuery = false; seg.CanTouch = false
				seg.CastShadow = false; seg.Material = Enum.Material.Neon
				seg.Transparency = 1; seg.Parent = Workspace
				R8C.weakSegs[i] = seg
			end
		end
		local showRing = hover and hover.kind == "weak" and hover.pos and cam
		for i, seg in ipairs(R8C.weakSegs) do
			if showRing then
				local r = 1.75 - (hover.aim or 0) * 0.95
				local spin = reducedMotion and 0 or tick() * 2.2
				local a = spin + (i - 1) / #R8C.weakSegs * math.pi * 2
				local off = cam.CFrame.RightVector * (math.cos(a) * r)
					+ cam.CFrame.UpVector * (math.sin(a) * r)
				seg.Size = Vector3.new(0.55, 0.16, 0.16)
				seg.Color = hot and GOLD or CREAM
				seg.CFrame = CFrame.lookAt(hover.pos + off, hover.pos)
				seg.Transparency = 0.18
			else
				seg.Transparency = 1
			end
		end
	end
	-- drill ticks while Left Mouse held and aiming at a crack
	if drilling and state and state.drill and hover and hover.kind == "weak"
		and tick() - lastDrillSend > 0.32 then
		lastDrillSend = tick()
		playSwingAnim()
		R.DrillTick:FireServer(hover.nodeId, hover.weakIdx)
	end
	-- swing animation: rotate pickaxe welds through an arc
	if pickModel and swingAnimT >= 0 then
		swingAnimT += dt * 3.4
		local t = swingAnimT
		if t >= 1 then
			swingAnimT = -1
			for _, entry in ipairs(pickModel.welds) do entry.weld.C0 = entry.base end
		else
			local arc = math.sin(t * math.pi) * -1.15
			for _, entry in ipairs(pickModel.welds) do
				entry.weld.C0 = CFrame.Angles(arc, 0, 0) * entry.base
			end
		end
	end
	-- round 5 verb detail: gravel kicked up at speed while riding
	if riding() and not reducedFx and not reducedMotion and state.job.cartRide.speed > 17
		and #debris < 80 and math.random() < 0.5 then
		local cp = state.job.cartPos
		local p = Instance.new("Part")
		p.Name = "Debris"
		p.Size = Vector3.new(0.3, 0.3, 0.3)
		p.Shape = Enum.PartType.Ball
		p.Color = rgb(140, 128, 112)
		p.Material = Enum.Material.Slate
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CFrame = CFrame.new(cp.x + (math.random() - 0.5) * 3, 0.8, cp.z - 4)
		p.Parent = Workspace
		table.insert(debris, { part = p,
			vel = Vector3.new((math.random() - 0.5) * 6, math.random() * 5 + 2, -6 - math.random() * 6),
			life = 0.6 })
	end
	-- debris physics (client-local)
	for i = #debris, 1, -1 do
		local d = debris[i]
		d.life -= dt
		if d.life <= 0 then
			d.part:Destroy()
			table.remove(debris, i)
		else
			d.vel = d.vel + Vector3.new(0, -42 * dt, 0)
			d.part.CFrame = d.part.CFrame + d.vel * dt
			d.part.Transparency = 1 - d.life / 0.85
		end
	end
	-- round 5 ride input: W/S + arrows, hold LMB = to tipple,
	-- Space brake, pedals on touch. Streamed ~7/s + on change;
	-- pedal flags cleared on ride start/end so a finger lifted
	-- while the HUD was hidden can never stick the throttle.
	do
		local isRiding = riding()
		if isRiding ~= rideWas then
			rideWas = isRiding
			rideTouch = { fwd = false, rev = false, brake = false }
			rideExitRequested = false
			charging, drilling = false, false
			meterBg.Visible = false
			lastRideKey = nil
			rideAcc = 1
		end
		if isRiding then
			if rideExitRequested then
				rideExitRequested = false
				R.CartInput:FireServer(0, false, "exit")
			else
			local function keyDown(k)
				local ok, v = pcall(function() return UserInputService:IsKeyDown(k) end)
				return ok and v == true
			end
			local throttle, brake = 0, rideTouch.brake or keyDown(Enum.KeyCode.Space)
			if not panelOpen() then
				if keyDown(Enum.KeyCode.W) or keyDown(Enum.KeyCode.Up)
					or rideTouch.fwd or lmbHeld then throttle += 1 end
				if keyDown(Enum.KeyCode.S) or keyDown(Enum.KeyCode.Down)
					or rideTouch.rev then throttle -= 1 end
			end
			rideAcc = (rideAcc or 0) + dt
			local key = throttle .. "," .. tostring(brake)
			if key ~= lastRideKey or rideAcc >= 0.15 then
				lastRideKey = key
				rideAcc = 0
				R.CartInput:FireServer(throttle, brake, "")
			end
			end
		end
	end
	-- marker: nearest objective
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root and state then
		local target, text = R8C.mineTarget(root)
		-- no board marker: hub target collapses to player (above)
		local dist = math.floor((root.Position - target).Magnitude)
		markerLabel.Text = dist > 14 and string.format("%s - %d studs", text, dist) or ""
		markerLabel.Visible = markerLabel.Text ~= ""
		objectiveRing.CFrame = CFrame.new(target.X, 0.35, target.Z) * CFrame.Angles(0, 0, math.rad(90))
		-- Crew D: no job = target collapses to the player, so the ring
		-- glowed underfoot at spawn/hub pointing at nothing. Hide it
		-- until a contract gives it a real target.
		objectiveRing.Transparency = (state.job and (dist > 6 and 0.25 or 0.65)) or 1
	else
		markerLabel.Text = ""; markerLabel.Visible = false
		objectiveRing.Transparency = 1
	end
	-- warning banner pulse
	if warnLabel.Text ~= "" then
		-- reduced motion: steady warning color, no flash cycle
		warnLabel.TextColor3 = reducedMotion and rgb(255, 150, 110)
			or (math.floor(tick() * 4) % 2 == 0)
			and rgb(255, 96, 70) or rgb(255, 210, 120)
	end
end)
-- Round 8 weather: client-local visual only (server flag in state).
-- Surface = rain streaks, cave = slow dust motes. Hard cap 110
-- (40 + near-static under reduced motion); never replicates.
function R8C.weatherStep(dt)
	local cam = Workspace.CurrentCamera
	if not weatherOn or not cam then
		if R8C.weatherFolder then
			R8C.weatherFolder:Destroy(); R8C.weatherFolder = nil; R8C.weatherDrops = {}
		end
		return
	end
	if not R8C.weatherFolder then
		R8C.weatherFolder = Instance.new("Folder"); R8C.weatherFolder.Name = "LocalWeather"
		R8C.weatherFolder.Parent = Workspace
	end
	local inCave = state ~= nil and state.job ~= nil and state.job.kind == "cave"
	local cap = reducedMotion and 40 or 110
	local centre = cam.CFrame.Position
	while #R8C.weatherDrops < cap do
		local drop = Instance.new("Part")
		drop.Name = inCave and "DustMote" or "RainStreak"
		drop.Size = inCave and Vector3.new(0.28, 0.28, 0.28)
			or Vector3.new(0.06, reducedMotion and 0.5 or 1.7, 0.06)
		if inCave then drop.Shape = Enum.PartType.Ball end
		drop.Anchored = true; drop.CanCollide = false; drop.CanQuery = false
		drop.CanTouch = false; drop.CastShadow = false
		drop.Material = inCave and Enum.Material.SmoothPlastic or Enum.Material.Glass
		drop.Color = inCave and rgb(214, 196, 164) or rgb(170, 200, 225)
		drop.Transparency = inCave and 0.55 or 0.45
		drop.CFrame = CFrame.new(centre + Vector3.new(
			math.random(-42, 42), math.random(2, 30), math.random(-42, 42)))
		drop.Parent = R8C.weatherFolder
		table.insert(R8C.weatherDrops, drop)
	end
	local fall = reducedMotion and 0 or (inCave and 2.2 or 36)
	for i = #R8C.weatherDrops, 1, -1 do
		local drop = R8C.weatherDrops[i]
		if i > cap or not drop.Parent then
			drop:Destroy(); table.remove(R8C.weatherDrops, i)
		else
			local p = drop.Position
			local ny = p.Y - fall * dt
			if ny < centre.Y - 6 or math.abs(p.X - centre.X) > 55
				or math.abs(p.Z - centre.Z) > 55 then
				drop.CFrame = CFrame.new(centre + Vector3.new(
					math.random(-42, 42), math.random(16, 32), math.random(-42, 42)))
			else
				drop.CFrame = CFrame.new(p.X + dt * (inCave and 0.7 or 3), ny, p.Z)
			end
		end
	end
end
RunService.RenderStepped:Connect(function(dt)
	R8C.weatherStep(math.min(dt or 0.016, 0.05))
end)

---------------------------------------------------------------- REFERENCE UI (worker D, frat-tycoon bar, no copy/theme)
-- Top-right objective card + minimap, left icon rail, green arrow
-- trail, NPC dialogue (name+text+next/skip, NO portrait), worker
-- hire/manage cards (stars/speed/skill/stamina/wage/hire/fire/
-- assign), jobs tabs+search. All panels hidden at spawn.
-- (function scope: client chunk is at the 200-local register cap)
;(function()
	local REF = { workers = {}, dialogue = nil, lineIdx = 1,
		typeToken = 0, npcCooldown = {}, arrows = {}, arrowAt = 0 }
	R8C.ref = REF
	-- left icon rail backdrop behind the side-button column
	local rail = frame(gui, 0.004, 0.145, 0.131, 0.42, rgb(24, 20, 18), 0.35)
	rail.ZIndex = 0
	-- Crew-C declutter: ONE objective display (the top-centre bar
	-- with step/backpack/cart/next-buy). This card is minimap-only;
	-- it used to repeat a truncated copy of the same objective.
	local card = frame(gui, 0.838, 0.012, 0.15, 0.135, rgb(18, 28, 48), 0.06)
	card.Name = "ObjectiveCard"
	label(card, "MAP", 0.06, 0.02, 0.88, 0.16, 13, GOLD, Enum.TextXAlignment.Center)
	local map = frame(card, 0.06, 0.20, 0.88, 0.74, rgb(52, 96, 64), 0.05)
	map.Name = "Minimap"
	REF.mapDots = {}
	for _, spec in ipairs({ { "shop", rgb(255, 140, 70) },
			{ "player", rgb(255, 255, 255) }, { "target", rgb(90, 255, 140) } }) do
		local dot = frame(map, 0.5, 0.5, 0.09, 0.16, spec[2], 0)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0.5, 0); cc.Parent = dot
		REF.mapDots[spec[1]] = dot
	end
	local function mapPos(dot, x, z) -- hub x -90..90, z -30..90 -> map
		dot.Position = UDim2.new(math.clamp((x + 90) / 180, 0.04, 0.96), 0,
			math.clamp((z + 30) / 120, 0.08, 0.92), 0)
	end
	mapPos(REF.mapDots.shop, -34, 14)
	-- dialogue card (bottom centre): name chip + typewriter + next/skip
	local dlg = frame(gui, 0.5, 0.78, 0.52, 0.15, rgb(16, 26, 48), 0.04)
	dlg.AnchorPoint = Vector2.new(0.5, 0)
	dlg.Name = "DialogueCard"; dlg.Visible = false; dlg.ZIndex = 14
	REF.dlgName = label(dlg, "", 0.04, 0.06, 0.6, 0.24, 16, GOLD)
	REF.dlgText = label(dlg, "", 0.04, 0.32, 0.92, 0.44, 16, CREAM)
	REF.dlgText.TextYAlignment = Enum.TextYAlignment.Top
	local nextBtn = button(dlg, "NEXT >", 0.68, 0.72, 0.14, 0.24, rgb(34, 158, 92))
	local skipBtn = button(dlg, "SKIP", 0.84, 0.72, 0.13, 0.24, rgb(120, 90, 70))
	nextBtn.ZIndex = 15; skipBtn.ZIndex = 15
	local function typeLine(text)
		REF.typeToken += 1
		local token = REF.typeToken
		REF.dlgText.Text = text
		REF.dlgText.MaxVisibleGraphemes = 0
		local total = utf8.len(text) or #text
		task.spawn(function()
			for i = 1, total do
				if REF.typeToken ~= token or not dlg.Visible then return end
				REF.dlgText.MaxVisibleGraphemes = i
				task.wait(reducedMotion and 0 or 0.018)
			end
		end)
	end
	local function closeDialogue()
		dlg.Visible = false; REF.dialogue = nil; REF.typeToken += 1
	end
	REF.dlg = dlg; REF.closeDialogue = closeDialogue
	local function showDialogue(npc)
		REF.dialogue = npc; REF.lineIdx = 1
		REF.dlgName.Text = npc.name .. "  -  " .. npc.role
		dlg.Visible = true
		typeLine(npc.lines[1])
	end
	nextBtn.MouseButton1Click:Connect(function()
		if not REF.dialogue then return end
		local full = REF.dialogue.lines[REF.lineIdx]
		if (REF.dlgText.MaxVisibleGraphemes or 0) < (utf8.len(full) or #full) then
			REF.typeToken += 1; REF.dlgText.MaxVisibleGraphemes = utf8.len(full) or #full; return
		end
		REF.lineIdx += 1
		if REF.lineIdx > #REF.dialogue.lines then closeDialogue()
		else typeLine(REF.dialogue.lines[REF.lineIdx]) end
	end)
	skipBtn.MouseButton1Click:Connect(closeDialogue)
	REF.npcs = {
		{ name = "Foreman Gus", role = "Foreman", pos = Vector3.new(16, 3, 49),
			lines = { "Morning! SHOP first: 600 starter coins buy a Steel Pick. Then TAKE A JOB - QUICK quarry pays fast, BIG cave pays best.",
				"HOLD Left Mouse on a glowing crack, RELEASE in the gold. That's the whole trick.",
				"Need hands? Open WORKERS and hire a crew - FACE chops, CART hauls. Wages come out of the finish pay." } },
		{ name = "Assayer Ruth", role = "Assayer's office", pos = Vector3.new(28, 3, 17.5),
			lines = { "Ore prices swing daily - square Coal, disc Copper, star Gold, diamond Gem.",
				"Haul a full cart to the tipple and I'll pay on the spot. No credit, no tears." } },
		{ name = "Outfitter Cole", role = "Pick & Pack", pos = Vector3.new(-28, 3, 17.5),
			lines = { "Better pick, bigger pack, faster boots - that's the ladder, friend.",
				"Gilded trim if you're feeling fancy. It does nothing but shine. Shine matters." } },
	}
	-- worker hire/manage panel: tabs + search + cards
	-- fallback only until first state push; server workerDefs are truth
	REF.candidates = {
		{ id = 1, name = "Pete Alvarez", role = "Miner", stars = 3, speed = 62, skill = 74, stamina = 80, wage = 110 },
		{ id = 2, name = "June Park", role = "Hauler", stars = 4, speed = 88, skill = 66, stamina = 72, wage = 130 },
		{ id = 3, name = "Old Hank", role = "Miner", stars = 5, speed = 48, skill = 95, stamina = 58, wage = 180 },
		{ id = 4, name = "Rosa Diaz", role = "Sorter", stars = 3, speed = 70, skill = 82, stamina = 64, wage = 120 },
		{ id = 5, name = "Ben Carter", role = "Hauler", stars = 2, speed = 76, skill = 52, stamina = 90, wage = 90 },
		{ id = 6, name = "Mia Chen", role = "Sorter", stars = 4, speed = 66, skill = 90, stamina = 70, wage = 150 },
	}
	local panel = frame(gui, 0.5, 0.5, 0.68, 0.78, PANEL, 0.03)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Name = "WorkersPanel"; panel.Visible = false; panel.ZIndex = 10
	R8C.awning(panel, rgb(34, 158, 92), rgb(255, 248, 232))
	label(panel, "WORKERS - real crew, wage at finish (max 3)", 0.03, 0.015, 0.7, 0.06, 22, GOLD)
	button(panel, "CLOSE", 0.86, 0.015, 0.12, 0.06, rgb(196, 64, 52),
		function() panel.Visible = false; R8C.syncBackdrop() end)
	REF.workerTab = "ALL"; REF.workerSearch = ""
	local tabBtns = {}
	for i, tab in ipairs({ "ALL", "Miner", "Hauler", "Sorter", "HIRED" }) do
		local b = button(panel, tab:upper(), 0.03 + (i - 1) * 0.115, 0.085, 0.105, 0.055,
			tab == "ALL" and rgb(34, 158, 92) or rgb(72, 84, 96))
		tabBtns[tab] = b
		b.MouseButton1Click:Connect(function()
			REF.workerTab = tab
			for t2, b2 in pairs(tabBtns) do
				b2.BackgroundColor3 = t2 == tab and rgb(34, 158, 92) or rgb(72, 84, 96)
			end
			REF.refreshWorkers()
		end)
	end
	local search = Instance.new("TextBox")
	search.Position = UDim2.new(0.63, 0, 0.085, 0); search.Size = UDim2.new(0.34, 0, 0.055, 0)
	search.PlaceholderText = "Search workers..."
	search.Text = ""; search.Font = Enum.Font.GothamBold; search.TextSize = 15
	search.TextColor3 = CREAM; search.BackgroundColor3 = rgb(30, 26, 22)
	search.BorderSizePixel = 0; search.ZIndex = 11; search.Parent = panel
	local sc2 = Instance.new("UICorner"); sc2.CornerRadius = UDim.new(0, 10); sc2.Parent = search
	search:GetPropertyChangedSignal("Text"):Connect(function()
		REF.workerSearch = string.lower(search.Text); REF.refreshWorkers()
	end)
	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.new(0.03, 0, 0.16, 0); list.Size = UDim2.new(0.94, 0, 0.8, 0)
	list.BackgroundTransparency = 1; list.BorderSizePixel = 0
	list.ScrollBarThickness = 6; list.CanvasSize = UDim2.new(0, 0, 0, 0)
	list.ZIndex = 11; list.Parent = panel
	REF.workerPanel = panel
	-- stations cycle server-side: FACE chop / CART haul / PLAZA+SHOP rest
	function REF.refreshWorkers()
		-- server truth: state.workerDefs (hired/station/worked/wage);
		-- local candidates only before the first state push
		local defs = (state and type(state.workerDefs) == "table"
			and #state.workerDefs > 0) and state.workerDefs or REF.candidates
		for _, c in ipairs(list:GetChildren()) do
			if not c:IsA("UICorner") and not c:IsA("UIStroke") then c:Destroy() end
		end
		local y = 0
		local hiredCount = 0
		for _, w in ipairs(defs) do if w.hired then hiredCount += 1 end end
		for _, w in ipairs(defs) do
			local hired = w.hired == true
			local tabOk = REF.workerTab == "ALL"
				or (REF.workerTab == "HIRED" and hired) or w.role == REF.workerTab
			local searchOk = REF.workerSearch == ""
				or string.find(string.lower(w.name .. " " .. w.role), REF.workerSearch, 1, true)
			if tabOk and searchOk then
				local row = frame(list, 0, 0, 1, 0, PANEL2, 0.05)
				row.Position = UDim2.new(0, 0, 0, y); row.Size = UDim2.new(1, -8, 0, 104)
				row.ZIndex = 11
				local stars = string.rep("\u{2605}", w.stars) .. string.rep("\u{2606}", 5 - w.stars)
				label(row, w.name .. "  " .. stars, 0.02, 0.04, 0.5, 0.24, 18, CREAM)
				label(row, w.role .. "  -  wage " .. (w.wage or 0) .. "/QUICK, "
					.. ((w.wage or 0) * 6) .. "/BIG, only if they work"
					.. (hired and ("  -  " .. (w.station or "FACE")
						.. ((w.worked or 0) > 0 and (", worked " .. w.worked) or "")) or ""),
					0.02, 0.28, 0.56, 0.2, 13, GOLD)
				for bi, barSpec in ipairs({ { "SPEED", w.speed }, { "SKILL", w.skill }, { "STAMINA", w.stamina } }) do
					local by = 0.52 + (bi - 1) * 0.16
					label(row, barSpec[1], 0.02, by, 0.13, 0.14, 11, MUTED)
					local back = frame(row, 0.16, by + 0.02, 0.34, 0.1, rgb(24, 20, 18), 0.1)
					frame(back, 0, 0, barSpec[2] / 100, 1,
						barSpec[2] >= 80 and rgb(64, 220, 120) or barSpec[2] >= 60
						and rgb(255, 200, 70) or rgb(255, 130, 80), 0)
					label(row, tostring(barSpec[2]), 0.51, by, 0.07, 0.14, 11, CREAM)
				end
				if hired then
					button(row, "ASSIGN: " .. (w.station or "FACE"), 0.62, 0.14, 0.35, 0.34,
						rgb(64, 130, 220), function()
							R.WorkerAction:FireServer("assign", w.id)
						end)
					local armed = REF.fireArmedId == w.id and os.clock() < (REF.fireArmedUntil or 0)
					button(row, armed and "SURE?" or "FIRE", 0.62, 0.56, 0.35, 0.34, rgb(196, 64, 52), function()
						if REF.fireArmedId == w.id and os.clock() < (REF.fireArmedUntil or 0) then
							REF.fireArmedId = nil
							R.WorkerAction:FireServer("fire", w.id)
						else
							REF.fireArmedId, REF.fireArmedUntil = w.id, os.clock() + 4
							localToast("Fire " .. w.name .. "? Tap SURE? again to confirm.")
							if REF.refreshWorkers then REF.refreshWorkers() end
						end
					end)
				elseif hiredCount >= 3 then
					-- Crew D: cap was invisible here - HIRE fired into a
					-- server "crew full" toast. Say it on the button.
					button(row, "CREW FULL (3)", 0.62, 0.3, 0.35, 0.42,
						rgb(95, 95, 105), function()
							localToast("Crew full (3) - fire someone first.")
						end)
				else
					button(row, "HIRE (wage " .. (w.wage or 0) .. ")", 0.62, 0.3, 0.35, 0.42,
						rgb(34, 158, 92), function()
							R.WorkerAction:FireServer("hire", w.id)
						end)
				end
				y += 112
			end
		end
		if y == 0 then
			local row = frame(list, 0, 0, 1, 0, PANEL2, 0.05)
			row.Position = UDim2.new(0, 0, 0, 0); row.Size = UDim2.new(1, -8, 0, 72)
			row.ZIndex = 11
			label(row, REF.workerTab == "HIRED" and "No crew hired yet -- HIRE someone from ALL."
				or "No workers match -- clear the search.", 0.03, 0.1, 0.94, 0.8, 16, GOLD,
				Enum.TextXAlignment.Center)
			y = 80
		end
		list.CanvasSize = UDim2.new(0, 0, 0, y)
	end
	local workersBtn = button(gui, "\u{2605} WORKERS", 0.012, 0.485, 0.115, 0.055, rgb(34, 158, 92))
	workersBtn.Name = "WorkersBtn"
	workersBtn.MouseButton1Click:Connect(function()
	if R8C.closeHowTo then R8C.closeHowTo() end -- Crew D one-modal
		jobsPanel.Visible = false; shopPanel.Visible = false
		settingsPanel.Visible = false; R8C.trophyPanel.Visible = false
		crewPanel.Visible = false
		panel.Visible = not panel.Visible
		if panel.Visible then REF.refreshWorkers() end
		R8C.syncBackdrop()
	end)
	REF.refreshWorkers()
	-- crew rigs are SERVER-owned now (real chop/haul + wages);
	-- the client only renders cards and fires WorkerAction.
	-- Flowing chevron trail (Bobby: arrows, not blocks): two angled
	-- bars per chevron, streaming toward the objective.
	for i = 1, 10 do
		local wings = {}
		for w = 1, 2 do
			local a = Instance.new("Part"); a.Name = "ChevronTrail"
			a.Size = Vector3.new(0.5, 0.3, 1.9); a.Color = rgb(60, 255, 110)
			a.Material = Enum.Material.Neon; a.Anchored = true
			a.CanCollide = false; a.CanQuery = false; a.CanTouch = false
			a.CastShadow = false; a.Transparency = 1; a.Parent = Workspace
			wings[w] = a
		end
		REF.arrows[i] = wings
	end
	-- jobs panel tabs + search (management panel bar)
	R8C.jobTab = "ALL"; R8C.jobSearch = ""
	do
		local tabRow = {}
		for i, tab in ipairs({ "ALL", "QUICK", "BIG" }) do
			local b = button(jobsPanel, tab, 0.03 + (i - 1) * 0.13, 0.085, 0.12, 0.04,
				tab == "ALL" and rgb(26, 150, 150) or rgb(72, 84, 96))
			b.ZIndex = 11; tabRow[tab] = b
			b.MouseButton1Click:Connect(function()
				R8C.jobTab = tab
				for t2, b2 in pairs(tabRow) do
					b2.BackgroundColor3 = t2 == tab and rgb(26, 150, 150) or rgb(72, 84, 96)
				end
				refreshPanels()
			end)
		end
		local js = Instance.new("TextBox")
		js.Position = UDim2.new(0.62, 0, 0.085, 0); js.Size = UDim2.new(0.35, 0, 0.04, 0)
		js.PlaceholderText = "Search contracts..."; js.Text = ""
		js.Font = Enum.Font.GothamBold; js.TextSize = 14; js.TextColor3 = CREAM
		js.BackgroundColor3 = rgb(30, 26, 22); js.BorderSizePixel = 0
		js.ZIndex = 11; js.Parent = jobsPanel
		local jc = Instance.new("UICorner"); jc.CornerRadius = UDim.new(0, 9); jc.Parent = js
		js:GetPropertyChangedSignal("Text"):Connect(function()
			R8C.jobSearch = string.lower(js.Text); refreshPanels()
		end)
		jobsList.Position = UDim2.new(0.03, 0, 0.14, 0)
		jobsList.Size = UDim2.new(0.94, 0, 0.83, 0)
	end
	-- per-frame: card/minimap, dialogue proximity, arrows, followers
	local clock = 0
	RunService.RenderStepped:Connect(function(dt)
		clock += dt or 0.016
		if clock < 0.25 then return end
		clock = 0
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then return end
		-- minimap only (objective text lives on the top-centre bar)
		mapPos(REF.mapDots.player, root.Position.X, root.Position.Z)
		local target = R8C.mineTarget(root)
		mapPos(REF.mapDots.target, target.X, target.Z)
		-- dialogue proximity (hub only, per-NPC cooldown)
		if not dlg.Visible and not panelOpen() and state and not state.job then
			for _, npc in ipairs(REF.npcs) do
				if (root.Position - npc.pos).Magnitude < 11
					and tick() > (REF.npcCooldown[npc.name] or 0) then
					REF.npcCooldown[npc.name] = tick() + 90
					showDialogue(npc)
					break
				end
			end
		end
		-- arrow trail player -> step target (nearest crack/chunk, cart only when full)
		local from = root.Position
		local dir = target - from; dir = Vector3.new(dir.X, 0, dir.Z)
		local dist = dir.Magnitude
		local flow = (os.clock() * 1.1) % 1
		for i, wings in ipairs(REF.arrows) do
			local d = 3 + ((i - 1) + flow) * 4.5
			if dist > 8 and d < dist - 2 and not panelOpen() then
				local pos = from + dir.Unit * d
				local base = CFrame.lookAt(Vector3.new(pos.X, 0.5, pos.Z),
					Vector3.new(target.X, 0.5, target.Z))
				-- lookAt base (-Z at target): rear centres + flipped
				-- yaw = tip front-centre; old signs pointed back (PW fix)
				wings[1].CFrame = base * CFrame.new(-0.66, 0, 0.14) * CFrame.Angles(0, math.rad(-42), 0)
				wings[2].CFrame = base * CFrame.new(0.66, 0, 0.14) * CFrame.Angles(0, math.rad(42), 0)
				local tr = 0.08 + (i / #REF.arrows) * 0.4
				wings[1].Transparency = tr; wings[2].Transparency = tr
			else
				wings[1].Transparency = 1; wings[2].Transparency = 1
			end
		end
	end)
end)()

-- Self-heal: if the server's first state push was missed (join during
-- world build), keep asking until state lands. Server inits if needed.
task.spawn(function()
	for _ = 1, 5 do
		if state then break end
		R.RequestState:FireServer()
		task.wait(3)
	end
end)
print("Mining Simulator client ready.")
-- DEEP-G HOW-TO (snow/leaf parity; mining had none): glossy button +
-- hidden-default card + click-away backdrop + Esc, responsive scale.
;(function()
local Players = game:GetService("Players")
local player = Players.LocalPlayer
if not player then return end
local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
if not guiParent or guiParent:FindFirstChild("DeepUI") then return end
local gui = Instance.new("ScreenGui"); gui.Name = "DeepUI"; gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false; gui.Parent = guiParent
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
btn.Size = UDim2.fromOffset(196, 56); btn.Position = UDim2.new(0, 18, 1, -142)
btn.BackgroundColor3 = Color3.fromRGB(235, 145, 78); btn.TextColor3 = Color3.fromRGB(255,255,255)
btn.Font = Enum.Font.GothamBlack; btn.TextSize = 20; btn.Text = "HOW TO PLAY"
btn.AutoButtonColor = true; btn.BorderSizePixel = 0; btn.Parent = gui; corner(btn, 16); stroke(btn, Color3.fromRGB(24,34,52), 3)
do -- crystal-shard gloss, this button only
  for _, s in ipairs({{0.05,0.36,0.06,0.06},{0.04,0.25,0.12,0.14},{0.03,0.16,0.17,0.20}}) do
    local f = Instance.new("Frame"); f.Name = "ThemedGloss"
    f.Size = UDim2.new(s[1],0,s[2],0); f.Position = UDim2.new(s[3],0,s[4],0)
    f.BackgroundColor3 = Color3.fromRGB(200,242,255); f.BackgroundTransparency = 0.52
    f.BorderSizePixel = 0; f.Active = false; f.Parent = btn
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5,0); c.Parent = f
  end
end
local backdrop = Instance.new("TextButton"); backdrop.Name = "DeepHowToBackdrop"
backdrop.Size = UDim2.fromScale(1, 1); backdrop.Text = ""
backdrop.BackgroundColor3 = Color3.fromRGB(8, 14, 22)
backdrop.BackgroundTransparency = 0.45; backdrop.BorderSizePixel = 0
backdrop.AutoButtonColor = false; backdrop.Visible = false
backdrop.ZIndex = 1; backdrop.Parent = gui
local card = Instance.new("Frame"); card.Name = "DeepHowToCard"; card.Visible = false
card.Size = UDim2.fromOffset(460, 330); card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5); card.BackgroundColor3 = Color3.fromRGB(24,34,52)
card.ZIndex = 2; card.Parent = gui; corner(card, 20); stroke(card, Color3.fromRGB(235, 188, 85), 4)
local head = Instance.new("TextLabel"); head.Size = UDim2.new(1, -24, 0, 52)
head.Position = UDim2.fromOffset(12, 10); head.BackgroundTransparency = 1
head.Font = Enum.Font.GothamBlack; head.TextSize = 26; head.TextColor3 = Color3.fromRGB(255,214,92)
head.Text = "MINING - HOW TO PLAY"; head.Parent = card
local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 0, 196)
body.Position = UDim2.fromOffset(18, 66); body.BackgroundTransparency = 1
body.Font = Enum.Font.GothamBold; body.TextSize = 19; body.TextColor3 = Color3.fromRGB(245,240,228)
body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
body.TextYAlignment = Enum.TextYAlignment.Top
body.Text = table.concat({
    "1. SHOP: 600 starter coins buy a Steel Pick (or pack 500).",
    "2. TAKE A JOB: pick a QUICK quarry contract first.",
    "3. Hold LEFT CLICK on a GLOWING CRACK to charge,",
    "    release in the GOLD zone for a PERFECT hit.",
    "4. Click ore chunks to pick up, click cart to load.",
    "5. Send the cart to the tipple to get paid.",
    "6. WORKERS = real crew (max 3): FACE chops faces,",
    "    CART hauls chunks. Wage paid at finish if they worked."
  }, "\n")
body.Parent = card
local close = Instance.new("TextButton"); close.Name = "DeepHowToClose"
close.Size = UDim2.fromOffset(190, 56); close.AnchorPoint = Vector2.new(0.5, 1)
close.Position = UDim2.new(0.5, 0, 1, -16); close.BackgroundColor3 = Color3.fromRGB(44,190,96)
close.TextColor3 = Color3.fromRGB(255,255,255); close.Font = Enum.Font.GothamBlack
close.TextSize = 22; close.Text = "GOT IT - GO!"; close.BorderSizePixel = 0; close.Parent = card
corner(close, 16); stroke(close, Color3.fromRGB(24,34,52), 3)
do -- gold-nugget gloss, distinct from the open button
  for _, s in ipairs({{0.10,0.24,0.07,0.08},{0.07,0.16,0.18,0.20}}) do
    local f = Instance.new("Frame"); f.Name = "ThemedGloss"
    f.Size = UDim2.new(s[1],0,s[2],0); f.Position = UDim2.new(s[3],0,s[4],0)
    f.BackgroundColor3 = Color3.fromRGB(255,226,140); f.BackgroundTransparency = 0.5
    f.BorderSizePixel = 0; f.Active = false; f.Parent = close
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5,0); c.Parent = f
  end
end
local function setCard(v)
  -- Crew D one-modal: HOW-TO never stacks over a panel
  if v and R8C.closeAllPanels then R8C.closeAllPanels() end
  card.Visible = v; backdrop.Visible = v
end
btn.Activated:Connect(function() setCard(not card.Visible) end)
close.Activated:Connect(function() setCard(false) end)
backdrop.Activated:Connect(function() setCard(false) end)
local UIS2 = game:GetService("UserInputService")
if UIS2.InputBegan then UIS2.InputBegan:Connect(function(input)
  if input.KeyCode == Enum.KeyCode.Escape and card.Visible then setCard(false) end
end) end
print("[DeepUI] how-to button/card ready")
end)()

-- ============================================================
-- BESPOKE BUTTON DESIGNS (Bobby: "dont just make something that
-- has an icon and then text, then lay the gloss. Make them all
-- unique.") Every main button gets its own composition: shape,
-- silhouette artwork with the gloss integrated into the artwork,
-- border and typography treatment differ per button. Artwork is
-- click-transparent and kept to the edges so labels stay readable.
-- ============================================================
;(function()
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	if not player then return end
	local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
	if not guiParent then return end
	local function C(r, g, b) return Color3.fromRGB(r, g, b) end
	-- shape(b, w, h, x, y, colour, transparency, rotation, cornerScale)
	local function shape(b, sx, sy, px, py, col, transp, rot, rad)
		local f = Instance.new("Frame")
		f.Name = "BespokeArt"; f.Active = false; f.Selectable = false
		f.Size = UDim2.new(sx, 0, sy, 0); f.Position = UDim2.new(px, 0, py, 0)
		f.Rotation = rot or 0; f.BackgroundColor3 = col
		f.BackgroundTransparency = transp or 0; f.BorderSizePixel = 0
		f.ZIndex = (b.ZIndex or 1) + 2; f.Parent = b
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(rad or 0.5, 0); c.Parent = f
		return f
	end
	local function restyle(b, radius, strokeCol, thick, font, rot)
		b.BorderSizePixel = 0; b.ClipsDescendants = true
		local corner = b:FindFirstChildOfClass("UICorner")
		if corner then corner.CornerRadius = UDim.new(0, radius) end
		local st = b:FindFirstChildOfClass("UIStroke")
		if st and strokeCol then st.Color = strokeCol; st.Thickness = thick or 3 end
		if font then pcall(function() b.Font = font end) end
		if rot then b.Rotation = rot end
	end
	local DESIGNS = {

		{ "TAKE A JOB", function(b) -- loaded mine cart, bottom-right
			restyle(b, 12, C(24, 18, 14), 3.5, Enum.Font.GothamBlack, -1)
			shape(b, 0.34, 0.34, 0.64, 0.34, C(120, 78, 46), 0.08, 0, 0.18)
			shape(b, 0.26, 0.16, 0.68, 0.62, C(96, 60, 36), 0.08, 0, 0.25)
			shape(b, 0.10, 0.20, 0.68, 0.78, C(38, 34, 40), 0.05)
			shape(b, 0.10, 0.20, 0.86, 0.78, C(38, 34, 40), 0.05)
			shape(b, 0.09, 0.18, 0.70, 0.20, C(245, 196, 84), 0.1) -- ore
			shape(b, 0.08, 0.16, 0.80, 0.16, C(150, 220, 255), 0.1)
			shape(b, 0.04, 0.08, 0.72, 0.22, C(255, 255, 255), 0.3) -- gloss on ore
		end },
		{ "SHOP", function(b) -- cut gem, top-right
			restyle(b, 18, C(24, 18, 14), 3, Enum.Font.GothamBlack, 1)
			shape(b, 0.20, 0.44, 0.78, 0.08, C(150, 225, 255), 0.12, 45, 0.12)
			shape(b, 0.05, 0.11, 0.83, 0.16, C(255, 255, 255), 0.25)
		end },
		{ "FINISH", function(b) -- finish flag on a pole, left
			restyle(b, 12, C(24, 18, 14), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.035, 0.80, 0.06, 0.10, C(240, 240, 245), 0.15, 0, 0.4)
			shape(b, 0.20, 0.30, 0.095, 0.10, C(255, 214, 90), 0.1, 0, 0.15)
			shape(b, 0.10, 0.15, 0.095, 0.10, C(40, 40, 48), 0.1, 0, 0.15)
		end },
		{ "LEAVE", function(b) -- tunnel arch, right
			restyle(b, 16, C(24, 18, 14), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.24, 0.62, 0.74, 0.30, C(30, 26, 34), 0.18, 0, 0.12)
			shape(b, 0.24, 0.46, 0.74, 0.06, C(30, 26, 34), 0.18)
			shape(b, 0.28, 0.10, 0.72, 0.88, C(150, 110, 70), 0.2, 0, 0.4)
		end },
		{ "SEND CART", function(b) -- rails + ties along the bottom
			restyle(b, 10, C(24, 18, 14), 3.5, Enum.Font.GothamBlack, 0.8)
			shape(b, 0.92, 0.07, 0.04, 0.80, C(215, 222, 232), 0.3, 0, 0.45)
			for k = 0, 4 do shape(b, 0.07, 0.16, 0.10 + k * 0.20, 0.76, C(110, 76, 48), 0.25, 0, 0.3) end
			shape(b, 0.11, 0.22, 0.84, 0.52, C(38, 34, 40), 0.1)
		end },
		{ "SHORE UP", function(b) -- timber shoring frame across the top
			restyle(b, 10, C(24, 18, 14), 3, Enum.Font.GothamBlack, -0.8)
			shape(b, 0.90, 0.16, 0.05, 0.04, C(150, 104, 62), 0.12, 0, 0.25)
			shape(b, 0.08, 0.52, 0.06, 0.18, C(130, 88, 52), 0.15, 0, 0.3)
			shape(b, 0.08, 0.52, 0.86, 0.18, C(130, 88, 52), 0.15, 0, 0.3)
		end },
		{ "SETTINGS", function(b) -- lantern, right
			restyle(b, 14, C(24, 18, 14), 3, Enum.Font.GothamBold, 0)
			shape(b, 0.16, 0.52, 0.80, 0.30, C(60, 52, 48), 0.12, 0, 0.2)
			shape(b, 0.10, 0.34, 0.83, 0.39, C(255, 205, 110), 0.12, 0, 0.35)
			shape(b, 0.20, 0.10, 0.78, 0.20, C(60, 52, 48), 0.12, 0, 0.4)
			shape(b, 0.04, 0.09, 0.85, 0.44, C(255, 250, 230), 0.25) -- gloss in the glass
		end },
		{ "TROPHIES", function(b) -- gold cup top-centre
			restyle(b, 16, C(90, 64, 16), 3, Enum.Font.GothamBlack, 0.7)
			shape(b, 0.20, 0.32, 0.40, 0.02, C(255, 210, 80), 0.12, 0, 0.3)
			shape(b, 0.05, 0.18, 0.475, 0.32, C(230, 180, 60), 0.12, 0, 0.3)
			shape(b, 0.18, 0.10, 0.41, 0.48, C(200, 150, 44), 0.12, 0, 0.4)
		end },
		{ "CREW", function(b) -- two helmeted heads, bottom corners
			restyle(b, 20, C(24, 18, 14), 3, Enum.Font.GothamBlack, -0.7)
			shape(b, 0.15, 0.34, 0.03, 0.40, C(255, 196, 60), 0.12)
			shape(b, 0.19, 0.12, 0.01, 0.68, C(230, 170, 44), 0.12, 0, 0.45)
			shape(b, 0.15, 0.34, 0.82, 0.40, C(255, 140, 50), 0.12)
			shape(b, 0.19, 0.12, 0.80, 0.68, C(224, 116, 36), 0.12, 0, 0.45)
		end },
		{ "PRESTIGE", function(b) -- big amethyst + sparkles
			restyle(b, 22, C(52, 32, 84), 3.5, Enum.Font.GothamBlack, 1.2)
			shape(b, 0.18, 0.40, 0.80, 0.10, C(196, 150, 255), 0.1, 45, 0.12)
			shape(b, 0.05, 0.11, 0.845, 0.17, C(255, 255, 255), 0.2)
			shape(b, 0.04, 0.09, 0.72, 0.12, C(255, 240, 200), 0.3)
			shape(b, 0.04, 0.09, 0.94, 0.42, C(255, 240, 200), 0.3)
		end },
		{ "WORKERS", function(b) -- pickaxe swung across the top-right
			restyle(b, 14, C(24, 18, 14), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.05, 0.62, 0.84, 0.30, C(150, 104, 62), 0.12, 32, 0.4)
			shape(b, 0.30, 0.11, 0.70, 0.06, C(205, 214, 226), 0.12, -18, 0.45)
			shape(b, 0.05, 0.10, 0.76, 0.08, C(255, 255, 255), 0.3) -- gloss on the steel
		end },
		{ "EXIT", function(b) -- door frame, right
			restyle(b, 10, C(50, 30, 20), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.05, 0.78, 0.86, 0.11, C(255, 242, 228), 0.25, 0, 0.3)
			shape(b, 0.16, 0.09, 0.80, 0.11, C(255, 242, 228), 0.25, 0, 0.4)
			shape(b, 0.16, 0.09, 0.80, 0.80, C(255, 242, 228), 0.25, 0, 0.4)
		end },
		{ "HOW TO PLAY", function(b) -- crystal cluster, bottom-left
			restyle(b, 16, C(24, 18, 14), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.05, 0.44, 0.05, 0.50, C(185, 238, 255), 0.2, -8, 0.4)
			shape(b, 0.04, 0.32, 0.11, 0.62, C(255, 240, 205), 0.25, 6, 0.4)
			shape(b, 0.035, 0.22, 0.16, 0.72, C(185, 238, 255), 0.3, 12, 0.4)
		end },
		{ "GOT IT", function(b) -- gold nuggets, bottom-right
			restyle(b, 16, C(20, 50, 32), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.13, 0.30, 0.78, 0.62, C(255, 214, 90), 0.12)
			shape(b, 0.09, 0.21, 0.68, 0.72, C(245, 196, 84), 0.15)
			shape(b, 0.04, 0.09, 0.81, 0.66, C(255, 250, 225), 0.25)
		end },

	}
	local function scan()
		for _, d in ipairs(guiParent:GetDescendants()) do
			if d:IsA("TextButton") and not d:GetAttribute("BespokeDesign")
				and (d.BackgroundTransparency or 0) <= 0.6 then
				local text = string.upper(d.Text or "")
				for _, entry in ipairs(DESIGNS) do
					if d.Name == entry[1] or text:find(entry[1], 1, true) then
						d:SetAttribute("BespokeDesign", true)
						pcall(entry[2], d)
						break
					end
				end
			end
		end
	end
	pcall(function()
		guiParent.DescendantAdded:Connect(function(d)
			if d:IsA("TextButton") then task.defer(scan) end
		end)
	end)
	task.spawn(function()
		task.wait(0.4); scan()
		while true do task.wait(6); scan() end -- dynamic rows, any time
	end)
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
-- talk / trail + Mining game icons, over each button's own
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
		disc(0, 0, px, Color3.fromRGB(235, 196, 80))            -- face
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
	local GAME = { "UI_MineCartIcon", "UI_CartIcon", "UI_PickaxeIcon" }
	local GAME2 = { "UI_GemIcon", "UI_LanternIcon" }
	-- ordered: first match wins. side = where that button's drawn art lives.
	local RULES = {
		{ "TAKE A JOB", GAME, "right" }, { "TAKE JOB", GAME, "right" },
		{ "SHOP", GAME2, "right" }, { "SEND CART", GAME, "right" },
		{ "SHORE", { "UI_LanternIcon", "UI_GemIcon" }, "right" },
		{ "FINISH", GAME2, "right" },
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
	-- narrow phone: objective/minimap card leaves the top bar (it sat
	-- on the currency pills) and parks below the right column;
	-- WORKERS button joins the short-screen column rhythm.
	task.spawn(function()
		while true do
			task.wait(0.5)
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
			for _, d in ipairs(guiParent:GetDescendants()) do
				if d.Name == "ObjectiveCard" and d:IsA("Frame") then
					if vp.X < 700 then
						d.Position = UDim2.new(0.80, 0, 0.56, 0)
						d.Size = UDim2.new(0.19, 0, 0.17, 0)
					else
						d.Position = UDim2.new(0.838, 0, 0.012, 0)
						d.Size = UDim2.new(0.15, 0, 0.135, 0)
					end
				elseif d.Name == "WorkersBtn" and d:IsA("TextButton") then
					if vp.Y < 500 then
						d.Position = UDim2.new(0.012, 0, 0.58, 0)
						d.Size = UDim2.new(vp.X < 700 and 0.17 or 0.14, 0, 0.08, 0)
					else
						d.Position = UDim2.new(0.012, 0, 0.485, 0)
						d.Size = UDim2.new(vp.X < 700 and 0.17 or 0.115, 0, 0.055, 0)
					end
				end
			end
		end
	end)
	print("[MuseIcons] Mining icon slots wired (drawn fallback until MuseTextures IDs land)")
end)()

----------------------------------------------------------------------
-- Crew D procedural surface textures (Bobby: "better textures";
-- Mining was the last sibling with NO surface-texture system,
-- ported from Car Crew B + unique "strata" rock-layer pattern):
-- server auto-tags large flat surfaces TexKind
-- by material; client generates stud-space patterns (brick mortar,
-- wood planks+grain, bark ridges, concrete joints, asphalt, grass,
-- dirt, leaf litter, snow sparkle, shingle, metal seams, tile)
-- tinted by part color, Decal per big face, distance-culled
-- (apply <380, remove >520, cap 300 -- Mining part watch). No asset IDs; if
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
		elseif kind == "strata" then -- Crew D: wavy rock strata + flecks
			local band = v + vnoise(u, v, 3.4) * 1.6
			local layer = math.floor(band / 1.15)
			local fv = (band / 1.15) % 1
			local base = 0.68 + hash2(layer, 9) * 0.55
			local fleck = hash2(math.floor(u * 7), math.floor(v * 7))
			if fv < 0.10 then return 0.42 * base, false end
			if fleck > 0.94 then return 1.30 * base, true end
			if fleck < 0.07 then return 0.55 * base, false end
			return base * (0.90 + vnoise(u, v, 1.4) * 0.20), false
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
				and c[2] <= 400 and c[3] <= 400 then -- ground slabs (280x220) included: the surface under the player was the flattest in the game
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
					if TEX.dead or done >= 32 or TEX.count >= 300 then break end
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
	print("[Crew D] procedural surface textures ready (distance-culled decals, cap 300)")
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
