--!nonstrict
--[[
	Car Detailing Simulator v1 -- CLIENT (LocalScript, StarterPlayerScripts)

	The verb is aim-and-work per panel, stage by stage: hold mouse/touch
	and drag the selected tool over the car. Foam adds a white blanket,
	the mitt erases dirt in crisp strokes, rinse leaves a wet sheen,
	the towel dries it (miss spots and they show), clay/polish/wax
	finish paint, wheel brush + dressing do wheels, vacuum + wipe do
	interiors. Walking over a car does nothing.

	Panels render as procedural EditableImage masks (one per panel,
	built locally from PanelInit; strokes arrive via PanelStroke).
	EditableImages do not replicate -- that fits private solo sites.
	If EditableImage creation fails (published place without Mesh/Image
	APIs enabled), soft overlapping discs are the fallback and a toast
	says so. No uploaded textures or asset IDs anywhere.
	Sound: central SOUND hook table below with EMPTY placeholder IDs
	(fill from the sound spec later; empty = silent-safe, no Sound
	instance is even created). Volume/mute persist server-side.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local SEND_INTERVAL = 0.1
local MAX_RANGE = 34
local TOOL_ORDER = { "foam", "mitt", "rinse", "dry", "clay", "polish", "wax", "wheel", "vacuum", "wipe" }
-- round8: shape glyph per tool so stage/tool state reads without colour
local TOOL_LABEL = { foam = "1 o FOAM", mitt = "2 # MITT", rinse = "3 ~ RINSE", dry = "4 = DRY",
	clay = "5 + CLAY", polish = "6 * POLISH", wax = "7 ^ WAX", wheel = "8 @ WHEEL",
	vacuum = "9 v VACUUM", wipe = "0 - WIPE" }
local TOOL_COLOR = { foam = Color3.fromRGB(240, 248, 255), mitt = Color3.fromRGB(120, 190, 220),
	rinse = Color3.fromRGB(80, 170, 240), dry = Color3.fromRGB(240, 200, 70),
	clay = Color3.fromRGB(90, 150, 220), polish = Color3.fromRGB(220, 133, 81),
	wax = Color3.fromRGB(250, 238, 200), wheel = Color3.fromRGB(160, 110, 220),
	vacuum = Color3.fromRGB(214, 137, 75), wipe = Color3.fromRGB(150, 210, 235) }

---------------------------------------------------------------- SOUND HOOKS
-- Fill IDs from the sound spec (Matthew's Muse) as "rbxassetid://...".
-- EMPTY = silent-safe: playSound is a no-op and creates nothing.
local SOUND = {
	verb_foam = "", verb_mitt = "", verb_rinse = "", verb_dry = "",
	verb_clay = "", verb_polish = "", verb_wax = "", verb_wheel = "",
	verb_vacuum = "", verb_wipe = "",
	ui_click = "", ui_open = "", success = "", milestone = "",
	error = "", ambient_hub = "", ambient_site = "",
}
local soundVolume, soundMuted = 0.8, false
local soundPool, ambientSound, ambientName = {}, nil, nil
local lastVerbSoundAt = {}
local function playSound(name, volumeScale)
	local id = SOUND[name]
	if not id or id == "" or soundMuted or soundVolume <= 0 then return end
	pcall(function()
		local snd = soundPool[name]
		if not snd then
			snd = Instance.new("Sound")
			snd.Name = "Hook_" .. name
			snd.Parent = playerGui
			soundPool[name] = snd
		end
		snd.SoundId = id
		snd.Volume = math.clamp(soundVolume * (volumeScale or 1), 0, 1)
		snd:Play()
	end)
end
local function playVerbSound(toolId)
	local now = tick()
	if lastVerbSoundAt[toolId] and now - lastVerbSoundAt[toolId] < 0.45 then return end
	lastVerbSoundAt[toolId] = now
	playSound("verb_" .. toolId, 0.8)
end
local function setAmbient(name)
	if ambientName == name then return end
	ambientName = name
	if ambientSound then pcall(function() ambientSound:Stop() end) end
	local id = SOUND[name]
	if not id or id == "" or soundMuted or soundVolume <= 0 then return end
	pcall(function()
		if not ambientSound then
			ambientSound = Instance.new("Sound")
			ambientSound.Name = "HookAmbient"
			ambientSound.Looped = true
			ambientSound.Parent = playerGui
		end
		ambientSound.SoundId = id
		ambientSound.Volume = soundVolume * 0.5
		ambientSound:Play()
	end)
end

local state = nil
local remotes = {}
local remotesReady = false
local currentTool = "foam"
local working = false
local touchWorking = false
local lastAim = nil
local lastSendAt = 0
local sprinting = false
-- Round 5 vehicle + co-op client state
local driveKeys = {}
local driveTouch = { throttle = 0, steer = 0, brake = false }
local lastDriveSendAt, lastDriveSig = 0, ""
local coopSeq = 0
local coopQueue = {}
local masksReady = false
local partnerPopupAt = 0
-- Jan 1 (Bobby): vehicles are decorative parked only. Drive/ride HUD
-- is permanently off, even if a stale server state claims driving.
local function isDriving() return false end
local function isRiding() return false end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function fmt(n)
	n = math.floor(n or 0)
	local s = tostring(math.abs(n))
	local out = ""
	while #s > 3 do out = "," .. string.sub(s, -3) .. out; s = string.sub(s, 1, -4) end
	return (n < 0 and "-" or "") .. s .. out
end
local function connect(obj, eventName, fn)
	if not obj then return end
	local ok, ev = pcall(function() return obj[eventName] end)
	if ok and ev and ev.Connect then ev:Connect(fn) end
end
local function make(className, props, parent)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do inst[k] = v end
	if parent then inst.Parent = parent end
	return inst
end
local function corner(parent, radius)
	make("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, parent)
end
local function stroke(parent, color, thickness)
	make("UIStroke", { Color = color, Thickness = thickness or 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end
local NAVY = Color3.fromRGB(18, 34, 52)
local PANEL_BG = Color3.fromRGB(22, 38, 56)
local ACCENT = Color3.fromRGB(84, 140, 172) -- round7 muted
local GOLD = Color3.fromRGB(240, 196, 80)
local GREEN = Color3.fromRGB(76, 148, 104) -- round7 muted
local function label(parent, text, size, pos, fontSize, color, align)
	local l = make("TextLabel", {
		Text = text, Size = size, Position = pos, BackgroundTransparency = 1,
		TextColor3 = color or Color3.fromRGB(240, 244, 248),
		Font = Enum.Font.GothamBold, TextSize = fontSize or 16,
		TextXAlignment = align or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = true, -- Crew D: long objective/next-buy text wrapped, not clipped
	}, parent)
	return l
end
local function button(parent, text, size, pos, bg, fontSize)
	local b = make("TextButton", {
		Text = text, Size = size, Position = pos,
		BackgroundColor3 = bg or Color3.fromRGB(38, 64, 92),
		TextColor3 = Color3.fromRGB(245, 248, 252),
		Font = Enum.Font.GothamBold, TextSize = fontSize or 15,
		AutoButtonColor = true, BorderSizePixel = 0,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, b) -- GLOSS pill
	stroke(b, Color3.fromRGB(32, 28, 64), 3)
	local base = bg or Color3.fromRGB(38, 64, 92)
	local grad = make("UIGradient", { Rotation = 90 }, b)
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(math.min(1, base.R * 1.5 + 0.16), math.min(1, base.G * 1.5 + 0.16), math.min(1, base.B * 1.5 + 0.16))),
		ColorSequenceKeypoint.new(0.45, base),
		ColorSequenceKeypoint.new(1, Color3.new(base.R * 0.6, base.G * 0.6, base.B * 0.7)) })
	b.Font = Enum.Font.GothamBlack
	b.TextStrokeColor3 = Color3.fromRGB(32, 28, 64); b.TextStrokeTransparency = 0
	b.ClipsDescendants = true
	-- Themed gloss built into the button (Bobby: no uniform diagonal
	-- stripe / identical sheen). Seed = label+colour, so every button
	-- gets its own detailing motif: foam bubbles, rinse arc, sun dot
	-- + dash, or droplet pair; gradient angle varies with the seed.
	local seed = math.floor(base.R * 255) + math.floor(base.G * 131) + math.floor(base.B * 57)
	for i = 1, #text do seed += string.byte(text, i) * i end
	grad.Rotation = 90 -- vertical pill gloss; foam/rinse/sun motifs carry the shine, no diagonal streak
	local tint = Color3.new(math.min(1, base.R * 0.35 + 0.68), math.min(1, base.G * 0.35 + 0.72), math.min(1, base.B * 0.3 + 0.78))
	local function shape(sx, sy, px, py, col, transp)
		local f = make("Frame", { Name = "ThemedGloss", Size = UDim2.new(sx, 0, sy, 0),
			Position = UDim2.new(px, 0, py, 0), BackgroundColor3 = col,
			BackgroundTransparency = transp, BorderSizePixel = 0, Active = false }, b)
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
	end
	local j = (seed % 9) / 100 -- per-button placement jitter
	local variant = seed % 4
	if variant == 0 then -- foam bubbles, top-left cluster
		shape(0.16, 0.34, 0.05 + j, 0.08, tint, 0.45)
		shape(0.10, 0.22, 0.19 + j, 0.05, Color3.fromRGB(220, 245, 255), 0.55)
		shape(0.07, 0.15, 0.13 + j, 0.34, tint, 0.6)
	elseif variant == 1 then -- rinse arc: wide thin band, offset by seed
		shape(0.52 + j, 0.16, 0.08 + j, 0.07, Color3.fromRGB(190, 235, 255), 0.58)
		shape(0.08, 0.18, 0.66 + j, 0.10, tint, 0.5)
	elseif variant == 2 then -- sun dot + short dash (golden-hour hub)
		shape(0.13, 0.30, 0.78 - j, 0.07, Color3.fromRGB(255, 224, 140), 0.42)
		shape(0.24, 0.10, 0.52 - j, 0.16, tint, 0.62)
	else -- droplet pair, right side
		shape(0.09, 0.26, 0.84 - j, 0.06, Color3.fromRGB(170, 225, 255), 0.48)
		shape(0.06, 0.17, 0.74 - j, 0.20, tint, 0.58)
	end
	return b
end
local function bar(parent, size, pos, fillColor)
	local frame = make("Frame", { Size = size, Position = pos,
		BackgroundColor3 = Color3.fromRGB(16, 26, 38), BorderSizePixel = 0 }, parent)
	corner(frame, 5)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1), Position = UDim2.fromScale(0, 0),
		BackgroundColor3 = fillColor, BorderSizePixel = 0 }, frame)
	corner(fill, 5)
	return frame, fill
end
local function setBar(fill, fraction)
	fill.Size = UDim2.fromScale(clamp(fraction or 0, 0, 1), 1)
end

---------------------------------------------------------------- GUI SKELETON
local gui = make("ScreenGui", { Name = "DetailGui", ResetOnSpawn = false,
	IgnoreGuiInset = true, DisplayOrder = 5 }, playerGui)
local root = make("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1 }, gui)
local uiScale = make("UIScale", { Scale = 1 }, root)

-- top-left: coins + level
local wallet = make("Frame", { Size = UDim2.fromOffset(238, 124), Position = UDim2.fromOffset(14, 70), -- +next-buy goal line -- R9 clear of Roblox topbar (IgnoreGuiInset=true)
	BackgroundColor3 = PANEL_BG, BackgroundTransparency = 0.12, BorderSizePixel = 0 }, root)
corner(wallet, 10); stroke(wallet, Color3.fromRGB(80, 120, 155), 1.5)
local coinsLabel = label(wallet, "Coins 0", UDim2.fromOffset(218, 30), UDim2.fromOffset(12, 4), 21, GOLD)
local levelLabel = label(wallet, "Level 1", UDim2.fromOffset(110, 24), UDim2.fromOffset(12, 38), 15)
local _, xpFill = bar(wallet, UDim2.fromOffset(104, 12), UDim2.fromOffset(122, 44), ACCENT)
local goalLabel = label(wallet, "", UDim2.fromOffset(218, 54), UDim2.fromOffset(12, 64), 12,
	Color3.fromRGB(255, 220, 150))
goalLabel.TextWrapped = true
goalLabel.TextYAlignment = Enum.TextYAlignment.Top
-- top-center objective
local objective = label(root, "Click TAKE A JOB (top-right) to start work", UDim2.fromOffset(640, 52),
	UDim2.new(0.5, -320, 0, 70), 19, Color3.fromRGB(245, 248, 252), Enum.TextXAlignment.Center) -- R9 below topbar, wraps 2 lines
objective.TextWrapped = true
objective.TextStrokeTransparency = 0.45
objective.BackgroundColor3 = Color3.fromRGB(74, 128, 216) -- chunky tutorial card
objective.BackgroundTransparency = 0.05
corner(objective, 14); stroke(objective, Color3.fromRGB(235, 191, 81), 3)
-- top-right buttons
local jobsBtn = button(root, "TAKE A JOB", UDim2.fromOffset(140, 44), UDim2.new(1, -268, 0, 70), GREEN, 17) -- ONE obvious take-a-job entry -- R9 topbar-clear
local shopBtn = button(root, "SHOP", UDim2.fromOffset(104, 44), UDim2.new(1, -118, 0, 70),
	Color3.fromRGB(190, 130, 40), 18)
local showToast -- forward declaration (defined with toast UI below)
local soundBtn = button(root, "SOUND 80%", UDim2.fromOffset(104, 36), UDim2.new(1, -118, 0, 122),
	Color3.fromRGB(52, 72, 96), 14)
local function refreshSoundBtn()
	soundBtn.Text = soundMuted and "SOUND OFF" or ("SOUND " .. math.floor(soundVolume * 100 + 0.5) .. "%")
end
connect(soundBtn, "MouseButton1Click", function()
	-- cycle 80 -> 50 -> 25 -> muted -> 80; persisted server-side
	if soundMuted then soundMuted = false; soundVolume = 0.8
	elseif soundVolume > 0.6 then soundVolume = 0.5
	elseif soundVolume > 0.35 then soundVolume = 0.25
	else soundMuted = true end
	refreshSoundBtn()
	ambientName = nil -- re-evaluate ambient with new prefs
	if state then setAmbient(state.location == "site" and "ambient_site" or "ambient_hub") end
	playSound("ui_click")
	if remotes.SetSoundPrefs then remotes.SetSoundPrefs:FireServer(soundVolume, soundMuted) end
	showToast(soundMuted and "Sound muted (saved)." or ("Sound volume " .. math.floor(soundVolume * 100) .. "% (saved)."))
end)

-- WAVE 3 settings/accessibility (parity with Pizza): persisted server-side
local settings = { uiScale = 1, calm = false, contrast = false, detail = "balanced",
	icons = true, motion = false, textScale = 1, promptKey = "E" } -- round8 accessibility
local fire -- forward (defined with panels below)
local function reducedMotion() return settings.calm or settings.motion end
-- round8 remappable prompt key: applied locally to every prompt
-- (client-side property; server distance checks are unchanged) and
-- reflected in HUD text. In-world signs still print HOLD E.
local function applyPromptKey()
	local code = Enum.KeyCode[settings.promptKey] or Enum.KeyCode.E
	pcall(function()
		for _, inst in ipairs(Workspace:GetDescendants()) do
			if inst:IsA("ProximityPrompt") then inst.KeyboardKeyCode = code end
		end
	end)
end
pcall(function()
	Workspace.DescendantAdded:Connect(function(inst)
		if inst:IsA("ProximityPrompt") then
			inst.KeyboardKeyCode = Enum.KeyCode[settings.promptKey] or Enum.KeyCode.E
		end
	end)
end)
local settingsBtn = button(root, "SETTINGS", UDim2.fromOffset(104, 36), UDim2.new(0, 14, 0, 176), -- under wallet; was on top of TAKE A JOB
	Color3.fromRGB(52, 72, 96), 13)
local applyContrast -- defined after HUD frames exist (below)
local function applySettings(raw)
	if type(raw) == "table" then
		settings.uiScale = (raw.uiScale == 1.15 or raw.uiScale == 1.3) and raw.uiScale or 1
		settings.calm = raw.calm == true
		settings.contrast = raw.contrast == true
		settings.detail = (raw.detail == "high" or raw.detail == "low") and raw.detail or "balanced"
		settings.icons = raw.icons ~= false
		settings.motion = raw.motion == true
		settings.textScale = (raw.textScale == 1.15 or raw.textScale == 1.3) and raw.textScale or 1
		settings.promptKey = (raw.promptKey == "F" or raw.promptKey == "Q") and raw.promptKey or "E"
	end
	applyContrast()
	applyPromptKey()
	if refreshControlsText then refreshControlsText() end
	if refreshToolBar then refreshToolBar() end
end
local function pushSettings()
	fire("SetSettings", settings)
end

---------------------------------------------------------------- WAVE 4 CLIENT LOD
-- Server tags small/non-structural detail LodDecor. Beyond the Detail
-- radius it is hidden locally (LocalTransparencyModifier, no replication
-- cost) and stops casting; far PointLights switch off locally too.
-- Structural parts, work surfaces and other players' sites stay visible.
local DETAIL_RADIUS = { high = 100000, balanced = 150, low = 75 }
local lodParts, lodLights = {}, {}
local function lodRegister(inst)
	if inst:IsA("BasePart") then
		local ok, tagged = pcall(function() return inst:GetAttribute("LodDecor") end)
		if ok and tagged == true then lodParts[inst] = { hidden = false, shadow = inst.CastShadow } end
	elseif inst:IsA("PointLight") then
		lodLights[inst] = inst.Enabled ~= false
	end
end
local function refreshLod()
	local radius = DETAIL_RADIUS[settings.detail] or 150
	local origin = nil
	local cam = Workspace.CurrentCamera
	if cam and cam.CFrame then origin = cam.CFrame.Position end
	if not origin then
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp then origin = hrp.Position end
	end
	if not origin then return end
	for part, info in pairs(lodParts) do
		if not part.Parent then lodParts[part] = nil
		else
			local dist = (part.Position - origin).Magnitude
			local want = dist > radius + (info.hidden and 12 or 0) -- hysteresis
			if want ~= info.hidden then
				info.hidden = want
				part.LocalTransparencyModifier = want and 1 or 0
				part.CastShadow = (not want) and info.shadow
			end
		end
	end
	for light, wasOn in pairs(lodLights) do
		local host = light.Parent
		if not host then lodLights[light] = nil
		elseif host:IsA("BasePart") then
			light.Enabled = wasOn and (host.Position - origin).Magnitude <= radius * 1.6
		end
	end
end
pcall(function()
	for _, inst in ipairs(Workspace:GetDescendants()) do lodRegister(inst) end
	Workspace.DescendantAdded:Connect(lodRegister)
end)
task.spawn(function()
	while true do task.wait(0.5); pcall(refreshLod) end
end)
local banner = label(root, "Waiting for server...", UDim2.fromOffset(420, 30),
	UDim2.new(0.5, -210, 0, 130), 15, Color3.fromRGB(255, 190, 120), Enum.TextXAlignment.Center)
banner.BackgroundColor3 = PANEL_BG; banner.BackgroundTransparency = 0.1
corner(banner, 10)
-- bottom-left tank + stage hint
local tankFrame = make("Frame", { Size = UDim2.fromOffset(238, 92),
	Position = UDim2.new(0, 14, 1, -106), BackgroundColor3 = PANEL_BG,
	BackgroundTransparency = 0.12, BorderSizePixel = 0 }, root)
corner(tankFrame, 10); stroke(tankFrame, Color3.fromRGB(80, 120, 155), 1.5)
local tankLabel = label(tankFrame, "Water tank", UDim2.fromOffset(218, 24), UDim2.fromOffset(12, 4), 15, ACCENT)
local _, tankFill = bar(tankFrame, UDim2.fromOffset(214, 16), UDim2.fromOffset(12, 30),
	Color3.fromRGB(80, 170, 240))
local hintLabel = label(tankFrame, "Foam -> mitt -> rinse -> dry", UDim2.fromOffset(218, 36),
	UDim2.fromOffset(12, 50), 13, Color3.fromRGB(205, 220, 235))
hintLabel.TextWrapped = true
hintLabel.TextYAlignment = Enum.TextYAlignment.Top
-- Crew C UI: foam-bubble pips riding the water bar (own motif,
-- lit by tank fraction; non-interactive, never eats clicks).
for i = 1, 5 do
	local pip = Instance.new("Frame")
	pip.Name = "CrewCBubblePip" .. i; pip.AnchorPoint = Vector2.new(0.5, 0.5)
	pip.Position = UDim2.fromOffset(12 + (i - 0.5) * 214 / 5, 38)
	pip.Size = UDim2.fromOffset(13, 13)
	pip.BackgroundColor3 = Color3.fromRGB(214, 240, 255); pip.BorderSizePixel = 0
	pip.Active = false; pip.Parent = tankFrame
	local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0.5, 0); pc.Parent = pip
end
-- right: job card
local jobCard = make("Frame", { Size = UDim2.fromOffset(272, 330),
	Position = UDim2.new(1, -286, 0.5, -190), BackgroundColor3 = PANEL_BG,
	BackgroundTransparency = 0.1, BorderSizePixel = 0, Visible = false }, root)
corner(jobCard, 12); stroke(jobCard, Color3.fromRGB(90, 140, 180), 1.5)
local jobName = label(jobCard, "Job", UDim2.fromOffset(248, 52), UDim2.fromOffset(12, 6), 17)
jobName.TextWrapped = true
jobName.TextYAlignment = Enum.TextYAlignment.Top
local jobPct = label(jobCard, "0%", UDim2.fromOffset(248, 42), UDim2.fromOffset(12, 56), 34, GREEN)
local _, jobFill = bar(jobCard, UDim2.fromOffset(248, 15), UDim2.fromOffset(12, 102), GREEN)
local spotsLabel = label(jobCard, "", UDim2.fromOffset(248, 22), UDim2.fromOffset(12, 120), 13,
	Color3.fromRGB(255, 190, 120))
local zoneRows = {}
for i = 1, 7 do
	local y = 144 + (i - 1) * 21
	local nameL = label(jobCard, "", UDim2.fromOffset(150, 19), UDim2.fromOffset(12, y), 12)
	local _, fill = bar(jobCard, UDim2.fromOffset(62, 10), UDim2.fromOffset(164, y + 4), ACCENT)
	local pctL = label(jobCard, "", UDim2.fromOffset(36, 19), UDim2.fromOffset(230, y), 12, nil,
		Enum.TextXAlignment.Right)
	zoneRows[i] = { name = nameL, fill = fill, pct = pctL }
end
local finishBtn = button(jobCard, "FINISH JOB", UDim2.fromOffset(248, 40),
	UDim2.fromOffset(12, 296 - 44), GREEN, 17)
local leaveBtn = button(jobCard, "Return to shop", UDim2.fromOffset(248, 34),
	UDim2.fromOffset(12, 296), Color3.fromRGB(90, 70, 60), 14)
jobCard.Size = UDim2.fromOffset(272, 342)
-- bottom-center tool bar (10 tools)
local toolBar = make("Frame", { Size = UDim2.fromOffset(920, 58),
	Position = UDim2.new(0.5, -460, 1, -70), BackgroundTransparency = 1 }, root)
toolBar.Visible = false -- WorkerC spawn-clean
local toolButtons = {}
for i, id in ipairs(TOOL_ORDER) do
	local b = button(toolBar, TOOL_LABEL[id], UDim2.fromOffset(86, 52),
		UDim2.fromOffset((i - 1) * 92, 2), Color3.fromRGB(34, 54, 76), 13)
	b.TextWrapped = true
	toolButtons[id] = b
	connect(b, "MouseButton1Click", function() selectTool(id) end)
end
local controlsLbl = label(root,
	"HOLD LEFT MOUSE: foam / mitt / rinse / dry    1-0 or wheel or click: tool    CLICK TAKE A JOB: choose a job    Tap WORK on mobile",
	UDim2.fromOffset(1120, 28), UDim2.new(0.5, -560, 1, -104), 14,
	Color3.fromRGB(245, 248, 252), Enum.TextXAlignment.Center)
controlsLbl.BackgroundColor3 = NAVY; controlsLbl.BackgroundTransparency = 0.3
controlsLbl.TextStrokeTransparency = 0.4
refreshControlsText = function()
	controlsLbl.Text = "HOLD LEFT MOUSE: o foam / # mitt / ~ rinse / = dry    1-0 or wheel or click: tool    HOLD "
		.. "    CLICK TAKE A JOB: choose a job    Tap WORK on mobile"
end
-- touch WORK button
local workBtn = button(root, "WORK", UDim2.fromOffset(112, 112),
	UDim2.new(1, -132, 1, -210), Color3.fromRGB(40, 120, 90), 20)
corner(workBtn, 56)
workBtn.Visible = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
connect(workBtn, "InputBegan", function(input)
	if input.UserInputType == Enum.UserInputType.Touch
		or input.UserInputType == Enum.UserInputType.MouseButton1 then
		touchWorking = true
	end
end)
connect(workBtn, "InputEnded", function() touchWorking = false end)
-- Round 5 co-op + drive HUD (hidden unless server state says so)
local crewLabel = label(root, "", UDim2.fromOffset(640, 28), UDim2.new(0.5, -320, 0, 86), 15,
	Color3.fromRGB(196, 222, 204), Enum.TextXAlignment.Center)
crewLabel.TextStrokeTransparency = 0.4
-- ROUND 7 real crew panel: picker (server-judged candidates),
-- accept/decline with expiry, crew list, leave/cancel. Muted navy +
-- gold trim. Hidden entirely when co-op flag is OFF (solo unchanged).
local crewBtn = button(root, "CO-OP CREW", UDim2.fromOffset(160, 38),
	UDim2.new(0.5, -80, 0, 140), Color3.fromRGB(128, 96, 44), 15)
crewBtn.Name = "CrewBtn"; crewBtn.Visible = false; crewBtn.ZIndex = 18
local crewPanel = make("Frame", { Name = "CrewPanel", Size = UDim2.fromOffset(280, 344),
	Position = UDim2.new(0.5, -140, 0, 184), BackgroundColor3 = PANEL_BG,
	BackgroundTransparency = 0.05, BorderSizePixel = 0, Visible = false, ZIndex = 19 }, root)
corner(crewPanel, 12); stroke(crewPanel, GOLD, 1.5)
local crewTitle = label(crewPanel, "CREW - equal split", UDim2.fromOffset(220, 30),
	UDim2.fromOffset(14, 6), 17, GOLD)
local crewClose = button(crewPanel, "X", UDim2.fromOffset(38, 32),
	UDim2.fromOffset(230, 6), Color3.fromRGB(90, 70, 60), 15)
crewClose.ZIndex = 20
connect(crewClose, "MouseButton1Click", function() crewPanel.Visible = false; crewPanelOpen = false; if PANELSAFE then PANELSAFE.sync() end end)
local crewStatus = label(crewPanel, "", UDim2.fromOffset(252, 52),
	UDim2.fromOffset(14, 38), 13, Color3.fromRGB(205, 220, 235))
crewStatus.TextWrapped = true; crewStatus.TextYAlignment = Enum.TextYAlignment.Top
local crewRows = {}
for i = 1, 6 do
	local row = button(crewPanel, "", UDim2.fromOffset(252, 34),
		UDim2.fromOffset(14, 94 + (i - 1) * 38), Color3.fromRGB(38, 64, 92), 13)
	row.Name = "CrewCandidate" .. i; row.ZIndex = 20; row.Visible = false
	row.TextXAlignment = Enum.TextXAlignment.Left
	connect(row, "MouseButton1Click", function()
		local nm = row:GetAttribute("PlayerName")
		if nm then playSound("ui_click"); fire("CoopInvite", nm) end
	end)
	crewRows[i] = row
end
local acceptBtn = button(crewPanel, "ACCEPT", UDim2.fromOffset(122, 40),
	UDim2.fromOffset(14, 296), GREEN, 15)
acceptBtn.Name = "CrewAccept"; acceptBtn.ZIndex = 20; acceptBtn.Visible = false
connect(acceptBtn, "MouseButton1Click", function()
	playSound("ui_click"); crewPanel.Visible = false; fire("CoopRespond", true)
end)
local declineBtn = button(crewPanel, "DECLINE", UDim2.fromOffset(122, 40),
	UDim2.fromOffset(144, 296), Color3.fromRGB(128, 62, 54), 15)
declineBtn.Name = "CrewDecline"; declineBtn.ZIndex = 20; declineBtn.Visible = false
connect(declineBtn, "MouseButton1Click", function()
	playSound("ui_click"); crewPanel.Visible = false; fire("CoopRespond", false)
end)
local crewLeaveBtn = button(crewPanel, "LEAVE CREW", UDim2.fromOffset(252, 40),
	UDim2.fromOffset(14, 296), Color3.fromRGB(90, 70, 60), 15)
crewLeaveBtn.Name = "CrewLeave"; crewLeaveBtn.ZIndex = 20; crewLeaveBtn.Visible = false
connect(crewLeaveBtn, "MouseButton1Click", function()
	playSound("ui_click"); fire("CoopLeave")
end)
local crewPanelOpen = false
connect(crewBtn, "MouseButton1Click", function()
	playSound("ui_click")
	crewPanelOpen = not crewPanel.Visible
	if crewPanelOpen and PANELSAFE and PANELSAFE.closeAll then PANELSAFE.closeAll() end -- one-modal
	crewPanel.Visible = crewPanelOpen
	if PANELSAFE then PANELSAFE.sync() end
end)
local lastPendingFrom = nil
local function updateCrewPanel(coop)
	local on = coop ~= nil and coop.enabled == true
	local relevant = on and (state.job ~= nil or coop.pendingInvite ~= nil
		or coop.outgoingInvite ~= nil or (coop.crew or 0) > 1)
	crewBtn.Visible = relevant
	if not relevant then
		crewPanel.Visible = false; crewPanelOpen = false; lastPendingFrom = nil
		return
	end
	if coop.pendingInvite then
		crewBtn.Text = "CREW INVITE!"
		if lastPendingFrom ~= coop.pendingInvite.from then
			lastPendingFrom = coop.pendingInvite.from
			crewPanel.Visible = true; crewPanelOpen = true -- invite pops panel
		end
	elseif (coop.crew or 0) > 1 then
		crewBtn.Text = "CREW " .. coop.crew .. "/" .. (coop.maxCrew or 2)
		lastPendingFrom = nil
	elseif coop.outgoingInvite then
		crewBtn.Text = "CREW - INVITED"
		lastPendingFrom = nil
	else
		crewBtn.Text = "INVITE CREW"
		lastPendingFrom = nil
	end
	if coop.pendingInvite then
		crewStatus.Text = coop.pendingInvite.from .. " invites you to crew on "
			.. tostring(coop.pendingInvite.jobTitle) .. " (equal split). Expires in "
			.. tostring(coop.pendingInvite.expiresIn or 0) .. "s."
	elseif (coop.crew or 0) > 1 then
		crewStatus.Text = "Crew: " .. table.concat(coop.members or {}, " + ")
			.. "\nEqual split. Crew lead finishes the job."
	elseif coop.outgoingInvite then
		crewStatus.Text = "Invite sent to " .. coop.outgoingInvite.to
			.. " - expires in " .. tostring(coop.outgoingInvite.expiresIn or 0)
			.. "s. Cancel below to pick someone else."
	elseif coop.canInvite then
		crewStatus.Text = "Pick a hub player to share this car + masks (equal split). Greyed = cannot join yet; tap for why."
	else
		crewStatus.Text = "Crew lead invites from the site."
	end
	local cands = (coop.canInvite and not coop.outgoingInvite
		and type(coop.candidates) == "table") and coop.candidates or {}
	for i, row in ipairs(crewRows) do
		local c = cands[i]
		if c then
			row.Visible = true
			row.Text = "  " .. tostring(c.name) .. "  Lv" .. tostring(c.level)
				.. " - " .. tostring(c.reason)
			row.BackgroundColor3 = c.eligible and GREEN or Color3.fromRGB(52, 64, 78)
			row:SetAttribute("PlayerName", tostring(c.name))
		else
			row.Visible = false
			row:SetAttribute("PlayerName", nil)
		end
	end
	acceptBtn.Visible = coop.pendingInvite ~= nil
	declineBtn.Visible = coop.pendingInvite ~= nil
	crewLeaveBtn.Visible = coop.pendingInvite == nil
		and (coop.outgoingInvite ~= nil or coop.canLeaveCrew == true)
	crewLeaveBtn.Text = coop.outgoingInvite and "CANCEL INVITE" or "LEAVE CREW"
end
-- Round 6 progression: contracts line + prestige (two-tap confirm)
local progLabel = label(root, "", UDim2.fromOffset(760, 26), UDim2.new(0.5, -380, 0, 112), 14,
	Color3.fromRGB(255, 224, 170), Enum.TextXAlignment.Center)
progLabel.TextStrokeTransparency = 0.4
trophyBtn = button(root, "* TROPHIES", UDim2.fromOffset(104, 36),
	UDim2.new(1, -232, 0, 108), Color3.fromRGB(128, 96, 44), 13)
trophyBtn.Name = "TrophyBtn"
local prestigeBtn = button(root, "PRESTIGE", UDim2.fromOffset(140, 40),
	UDim2.new(1, -154, 0, 160), Color3.fromRGB(150, 110, 40), 15)
prestigeBtn.Visible = false
local prestigeArmedUntil = 0
connect(prestigeBtn, "MouseButton1Click", function()
	playSound("ui_click")
	if tick() < prestigeArmedUntil then
		prestigeArmedUntil = 0
		prestigeBtn.Text = "PRESTIGE"
		fire("PrestigeRequest", "confirm")
	else
		prestigeArmedUntil = tick() + 6
		prestigeBtn.Text = "CONFIRM? Lv->1"
		fire("PrestigeRequest", "ask")
	end
end)
local drivePanel = make("Frame", { Size = UDim2.fromOffset(430, 78),
	Position = UDim2.new(0.5, -215, 1, -196), BackgroundColor3 = PANEL_BG,
	BackgroundTransparency = 0.1, BorderSizePixel = 0, Visible = false }, root)
corner(drivePanel, 12); stroke(drivePanel, Color3.fromRGB(240, 196, 80), 1.5)
local driveLabel = label(drivePanel, "Runabout", UDim2.fromOffset(270, 34), UDim2.fromOffset(14, 4), 19, GOLD)
local driveHint = label(drivePanel, "Parked display - not driveable", UDim2.fromOffset(270, 28), UDim2.fromOffset(14, 40), 13,
	Color3.fromRGB(205, 220, 235))
local exitBtn = button(drivePanel, "EXIT", UDim2.fromOffset(118, 52), UDim2.fromOffset(298, 13),
	Color3.fromRGB(190, 80, 60), 18)
connect(exitBtn, "MouseButton1Click", function() fire("DriveInput", 0, 0, "exit", false) end)
local function pedal(text, pos, onDown, onUp)
	local b = button(root, text, UDim2.fromOffset(92, 92), pos, Color3.fromRGB(38, 64, 92), 20)
	corner(b, 46)
	b.Visible = false
	connect(b, "MouseButton1Down", onDown)
	connect(b, "MouseButton1Up", onUp)
	connect(b, "InputEnded", onUp)
	return b
end
local steerLBtn = pedal("<", UDim2.new(0, 16, 1, -330),
	function() driveTouch.steer = -1 end, function() if driveTouch.steer < 0 then driveTouch.steer = 0 end end)
local steerRBtn = pedal(">", UDim2.new(0, 118, 1, -330),
	function() driveTouch.steer = 1 end, function() if driveTouch.steer > 0 then driveTouch.steer = 0 end end)
local gasBtn = pedal("GAS", UDim2.new(1, -112, 1, -438),
	function() driveTouch.throttle = 1 end, function() if driveTouch.throttle > 0 then driveTouch.throttle = 0 end end)
local brakeBtn = pedal("BRAKE\nREV", UDim2.new(1, -112, 1, -330),
	function() driveTouch.throttle = -1; driveTouch.brake = true end,
	function() if driveTouch.throttle < 0 then driveTouch.throttle = 0 end; driveTouch.brake = false end)
brakeBtn.TextWrapped = true
-- crosshair
local cross = make("Frame", { Size = UDim2.fromOffset(10, 10),
	Position = UDim2.new(0.5, -5, 0.5, -5), BackgroundColor3 = Color3.fromRGB(255, 255, 255),
	BackgroundTransparency = 0.25, BorderSizePixel = 0 }, root)
corner(cross, 5)
stroke(cross, NAVY, 1.5)
-- toast + completion
local toastLabel = label(root, "", UDim2.fromOffset(560, 40), UDim2.new(0.5, -280, 1, -168), 17,
	Color3.fromRGB(255, 240, 200), Enum.TextXAlignment.Center)
toastLabel.TextStrokeTransparency = 0.4
toastLabel.TextWrapped = true
toastLabel.BackgroundColor3 = PANEL_BG
toastLabel.BackgroundTransparency = 0.1
corner(toastLabel, 10); stroke(toastLabel, Color3.fromRGB(90, 140, 180), 1)
toastLabel.Visible = false -- never an empty toast bar
local toastUntil = 0
local popupLabel = label(root, "", UDim2.fromOffset(420, 44), UDim2.new(0.5, -210, 0.38, -22), 26, GOLD, Enum.TextXAlignment.Center)
popupLabel.TextStrokeTransparency = 0.35
local popupUntil, lastPctSeen, neededTool = 0, nil, nil
local function showPopup(msg)
	popupLabel.Text = msg
	popupUntil = tick() + 1.6
	playSound("milestone", 0.7)
end
local completeLabel = label(root, "", UDim2.fromOffset(760, 90), UDim2.new(0.5, -380, 0.28, -45), 30,
	GOLD, Enum.TextXAlignment.Center)
completeLabel.TextStrokeTransparency = 0.35
completeLabel.TextWrapped = true
local completeUntil = 0
applyContrast = function()
	local bg = settings.contrast and Color3.fromRGB(0, 0, 0) or PANEL_BG
	local tr = settings.contrast and 0 or 0.12
	for _, f in ipairs({ wallet, tankFrame, jobCard }) do
		f.BackgroundColor3 = bg; f.BackgroundTransparency = tr
	end
	objective.BackgroundColor3 = settings.contrast and Color3.fromRGB(0, 0, 0) or PANEL_BG
	objective.BackgroundTransparency = settings.contrast and 0.05 or 0.08
	controlsLbl.BackgroundTransparency = settings.contrast and 0 or 0.3
	toastLabel.BackgroundColor3 = settings.contrast and Color3.fromRGB(0, 0, 0) or PANEL_BG
	toastLabel.BackgroundTransparency = settings.contrast and 0.05 or 0.1
end
local lastFinishSeen = nil
-- direction markers
local markers = {}
for _, name in ipairs({ "SHOP", "NEXT", "WATER" }) do -- no BOARD marker (no physical board)
	local m = label(root, name, UDim2.fromOffset(90, 26), UDim2.fromOffset(0, 0), 14,
		name == "JOB" and GOLD or ACCENT, Enum.TextXAlignment.Center)
	m.TextStrokeTransparency = 0.4
	markers[name] = m
end

---------------------------------------------------------------- PANELS (jobs/shop)
local function makePanel(title, width, height)
	local frame = make("Frame", { Size = UDim2.fromOffset(width, height),
		Position = UDim2.new(0.5, -width / 2, 0.5, -height / 2),
		BackgroundColor3 = PANEL_BG, BackgroundTransparency = 0.05,
		BorderSizePixel = 0, Visible = false, ZIndex = 10 }, root)
	corner(frame, 14); stroke(frame, Color3.fromRGB(100, 150, 190), 2)
	frame.ClipsDescendants = true
	-- Foam header band (Car was the only sibling with flat panel
	-- tops; Mining/Fishing have awning headers). Own motif, not
	-- their stripes: suds band + bubble circles, accent seeded by
	-- title so each panel differs. Behind title/close/list.
	do
		local accents = { Color3.fromRGB(70, 184, 205), Color3.fromRGB(83, 156, 235),
			Color3.fromRGB(235, 182, 85), Color3.fromRGB(240, 110, 90) }
		local seed = 0
		for i = 1, #title do seed += string.byte(title, i) * (i + 2) end
		local band = make("Frame", { Name = "FoamHeader",
			Size = UDim2.new(1, 0, 0, 54), Position = UDim2.fromOffset(0, 0),
			BackgroundColor3 = accents[(seed % #accents) + 1],
			BorderSizePixel = 0, Active = false, ZIndex = 10 }, frame)
		local grad = Instance.new("UIGradient")
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(1.35, 1.35, 1.35)),
			ColorSequenceKeypoint.new(0.55, Color3.new(1.0, 1.0, 1.0)),
			ColorSequenceKeypoint.new(1, Color3.new(0.72, 0.72, 0.72)) })
		grad.Rotation = 90; grad.Parent = band
		for k = 0, 7 do -- suds bubbles along the band, seeded sizes
			local bs = 10 + ((seed + k * 37) % 16)
			local bub = make("Frame", { Name = "FoamBubble",
				Size = UDim2.fromOffset(bs, bs),
				Position = UDim2.new(0.04 + k * 0.125, 0, 0, 6 + ((seed + k * 13) % 26)),
				BackgroundColor3 = Color3.fromRGB(235, 250, 255),
				BackgroundTransparency = 0.45, BorderSizePixel = 0,
				Active = false, ZIndex = 10 }, band)
			corner(bub, 999)
		end
	end
	local titleL = label(frame, title, UDim2.fromOffset(width - 80, 42), UDim2.fromOffset(18, 8), 24)
	titleL.ZIndex = 11
	titleL.TextStrokeColor3 = Color3.fromRGB(18, 34, 54); titleL.TextStrokeTransparency = 0.15 -- readable on foam band
	local close = button(frame, "X", UDim2.fromOffset(42, 42),
		UDim2.fromOffset(width - 56, 10), Color3.fromRGB(150, 60, 55), 18)
	close.ZIndex = 11
	local list = make("ScrollingFrame", { Size = UDim2.fromOffset(width - 28, height - 76),
		Position = UDim2.fromOffset(14, 60), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.fromOffset(0, 0),
		ZIndex = 11 }, frame)
	local layout = make("UIListLayout", { Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder }, list)
	connect(close, "MouseButton1Click", function() frame.Visible = false; if PANELSAFE then PANELSAFE.sync() end end)
	return frame, list, layout
end
local jobsPanel, jobsList = makePanel("TAKE A JOB - pick a car", 640, 560)
local shopPanel, shopList = makePanel("Gear Shop - upgrades change your tools", 620, 520)
local clearList -- forward (defined below panels)
local settingsPanel, settingsList = makePanel("Settings", 540, 470)
trophyPanel, trophyList = makePanel("Trophy Hall - achievements + collections", 620, 560)
trophyPanel.Name = "TrophyPanel"
-- DEEP-F panel safety: click-away backdrop + Esc + no spray under a
-- panel (LMB on panel buttons used to set working=true behind it).
-- Global table: main chunk is near the local-register cap.
PANELSAFE = {}
do
	local bd = make("TextButton", { Name = "PanelBackdrop", Text = "",
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(8, 14, 22),
		BackgroundTransparency = 0.45, BorderSizePixel = 0, AutoButtonColor = false,
		Visible = false, ZIndex = 9 }, root)
	PANELSAFE.backdrop = bd
	PANELSAFE.open = function()
		if jobsPanel.Visible or shopPanel.Visible or settingsPanel.Visible
			or trophyPanel.Visible or crewPanel.Visible then return true end
		for _, d in ipairs(playerGui:GetDescendants()) do -- DEEP-H: dialogue/worker card/manage too (sprayed behind them)
			if d.Visible and (d.Name == "DeepHowToCard" or d.Name == "WorkerE_Dialogue"
				or d.Name == "WorkerE_Card" or d.Name == "WorkerE_Manage") then return true end
		end
		return false
	end
	PANELSAFE.sync = function() bd.Visible = PANELSAFE.open() end
	PANELSAFE.closeAll = function()
		jobsPanel.Visible = false; shopPanel.Visible = false
		settingsPanel.Visible = false; trophyPanel.Visible = false
		crewPanel.Visible = false; crewPanelOpen = false
		-- Crew D one-modal: HOW-TO + WORKERS overlay close too
		-- (Escape/backdrop used to leave them stacked).
		for _, d in ipairs(playerGui:GetDescendants()) do
			if d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop"
				or d.Name == "WorkerE_Manage" or d.Name == "WorkerE_Card"
				or d.Name == "WorkerE_Dialogue" or d.Name == "WorkerE_Hidden" then
				d.Visible = false
			end
		end
		bd.Visible = false
	end
	connect(bd, "MouseButton1Click", function() PANELSAFE.closeAll() end)
end
local function showPanel(p)
	jobsPanel.Visible = (p == jobsPanel) and not jobsPanel.Visible or false
	shopPanel.Visible = (p == shopPanel) and not shopPanel.Visible or false
	settingsPanel.Visible = (p == settingsPanel) and not settingsPanel.Visible or false
	trophyPanel.Visible = (p == trophyPanel) and not trophyPanel.Visible or false
	crewPanel.Visible = false; crewPanelOpen = false
	-- one-modal: main panels never stack over WORKERS/card/dialogue
	for _, d in ipairs(playerGui:GetDescendants()) do
		if d.Name == "WorkerE_Manage" or d.Name == "WorkerE_Card"
			or d.Name == "WorkerE_Dialogue" or d.Name == "WorkerE_Hidden"
			or d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop" then
			d.Visible = false
		end
	end
	PANELSAFE.sync()
end
-- round8 achievements/collections UI: shape + DONE/OPEN + bar + counts
trophySig = ""
function rebuildTrophies()
	if not state or not state.achievements then return end
	local ach = state.achievements
	local sig = ach.done .. "/" .. ach.total
	for _, a in ipairs(ach.list or {}) do sig ..= a.id .. a.progress .. (a.done and "D" or "") .. ";" end
	for _, c in ipairs(ach.collections or {}) do sig ..= c.id .. c.progress .. ";" end
	if sig == trophySig then return end
	trophySig = sig
	clearList(trophyList)
	local y = 0
	local function row(shape, text, done, prog, need)
		local frame = make("Frame", { Size = UDim2.fromOffset(564, 62),
			BackgroundColor3 = done and Color3.fromRGB(74, 62, 34) or Color3.fromRGB(30, 50, 72),
			BorderSizePixel = 0, LayoutOrder = y }, trophyList)
		corner(frame, 10); y += 1
		label(frame, shape .. "  " .. text, UDim2.fromOffset(400, 30),
			UDim2.fromOffset(14, 4), 16, done and GOLD or nil)
		local frac = need > 0 and clamp(prog / need, 0, 1) or 0
		local filled = math.floor(frac * 10 + 0.5)
		label(frame, "[" .. string.rep("#", filled) .. string.rep("-", 10 - filled) .. "] "
			.. prog .. "/" .. need .. "  " .. (done and "DONE" or "OPEN"),
			UDim2.fromOffset(400, 24), UDim2.fromOffset(14, 34), 14,
			Color3.fromRGB(205, 220, 235))
		label(frame, done and "DONE" or "OPEN", UDim2.fromOffset(120, 34),
			UDim2.fromOffset(430, 14), 18, done and GOLD or Color3.fromRGB(160, 175, 195),
			Enum.TextXAlignment.Right)
	end
	local head = make("Frame", { Size = UDim2.fromOffset(564, 34), BackgroundTransparency = 1,
		LayoutOrder = y }, trophyList)
	label(head, string.format("Goals %d/%d done - gold cup + DONE in the west-plaza Trophy Hall (hold %s at lectern)",
		ach.done, ach.total, settings.promptKey), UDim2.fromOffset(564, 34),
		UDim2.fromOffset(4, 0), 15, GOLD)
	y += 1
	for _, a in ipairs(ach.list or {}) do
		row(a.shape or "*", a.label .. " (+" .. a.reward .. ")", a.done, a.progress, a.need)
	end
	local head2 = make("Frame", { Size = UDim2.fromOffset(564, 34), BackgroundTransparency = 1,
		LayoutOrder = y }, trophyList)
	label(head2, "COLLECTIONS", UDim2.fromOffset(564, 34), UDim2.fromOffset(4, 0), 17, GOLD)
	y += 1
	for _, c in ipairs(ach.collections or {}) do
		row(c.shape or "#", c.label, c.progress >= c.need, c.progress, c.need)
	end
	trophyList.CanvasSize = UDim2.fromOffset(0, y * 70 + 20)
end
connect(trophyBtn, "MouseButton1Click", function()
	playSound("ui_open"); rebuildTrophies(); showPanel(trophyPanel)
end)
local settingsRows = {}
local settingsBuilt = false
local function rebuildSettings()
	if settingsBuilt then
		-- update labels in place (no destroy/recreate churn per tap)
		local labels = {
			"Sound: " .. (soundMuted and "OFF" or math.floor(soundVolume * 100 + 0.5) .. "%") .. "  (tap to cycle)",
			"UI size: " .. math.floor(settings.uiScale * 100 + 0.5) .. "%  (tap to cycle)",
			"Calm mode (less flashing/pop): " .. (settings.calm and "ON" or "OFF"),
			"High contrast HUD: " .. (settings.contrast and "ON" or "OFF"),
			"Detail (decor distance): " .. string.upper(settings.detail) .. "  (tap to cycle)",
			"Shape icons (o # ~ = stage marks): " .. (settings.icons and "ON" or "OFF"),
			"Reduced motion/flash: " .. (settings.motion and "ON" or "OFF"),
			"Text size: " .. math.floor(settings.textScale * 100 + 0.5) .. "%  (tap to cycle)",
			"Prompt key (hold to start): " .. settings.promptKey .. "  (tap: E/F/Q)",
		}
		for i, b in ipairs(settingsRows) do b.Text = labels[i] end
		return
	end
	settingsBuilt = true
	clearList(settingsList)
	local rows = {
		{ label = function() return "Sound: " .. (soundMuted and "OFF" or math.floor(soundVolume * 100 + 0.5) .. "%") .. "  (tap to cycle)" end,
			action = function()
				if soundMuted then soundMuted = false; soundVolume = 0.8
				elseif soundVolume > 0.6 then soundVolume = 0.5
				elseif soundVolume > 0.35 then soundVolume = 0.25
				else soundMuted = true end
				refreshSoundBtn()
				if remotes.SetSoundPrefs then remotes.SetSoundPrefs:FireServer(soundVolume, soundMuted) end
			end },
		{ label = function() return "UI size: " .. math.floor(settings.uiScale * 100 + 0.5) .. "%  (tap to cycle)" end,
			action = function()
				settings.uiScale = settings.uiScale == 1 and 1.15 or settings.uiScale == 1.15 and 1.3 or 1
				pushSettings()
			end },
		{ label = function() return "Calm mode (less flashing/pop): " .. (settings.calm and "ON" or "OFF") end,
			action = function() settings.calm = not settings.calm; pushSettings() end },
		{ label = function() return "High contrast HUD: " .. (settings.contrast and "ON" or "OFF") end,
			action = function() settings.contrast = not settings.contrast; applyContrast(); pushSettings() end },
		{ label = function() return "Detail (decor distance): " .. string.upper(settings.detail) .. "  (tap to cycle)" end,
			action = function()
				settings.detail = settings.detail == "high" and "balanced"
					or settings.detail == "balanced" and "low" or "high"
				pushSettings(); pcall(refreshLod)
			end },
		{ label = function() return "Shape icons (o # ~ = stage marks): " .. (settings.icons and "ON" or "OFF") end,
			action = function() settings.icons = not settings.icons; pushSettings(); refreshToolBar() end },
		{ label = function() return "Reduced motion/flash: " .. (settings.motion and "ON" or "OFF") end,
			action = function() settings.motion = not settings.motion; pushSettings() end },
		{ label = function() return "Text size: " .. math.floor(settings.textScale * 100 + 0.5) .. "%  (tap to cycle)" end,
			action = function()
				settings.textScale = settings.textScale == 1 and 1.15 or settings.textScale == 1.15 and 1.3 or 1
				pushSettings()
			end },
		{ label = function() return "Prompt key (hold to start): " .. settings.promptKey .. "  (tap: E/F/Q)" end,
			action = function()
				settings.promptKey = settings.promptKey == "E" and "F" or settings.promptKey == "F" and "Q" or "E"
				applyPromptKey(); refreshControlsText(); pushSettings()
				showToast("Prompt key is now HOLD " .. settings.promptKey .. " (signs still print HOLD E).")
			end },
	}
	for i, row in ipairs(rows) do
		local b = button(settingsList, row.label(), UDim2.fromOffset(492, 56),
			UDim2.fromOffset(0, 0), Color3.fromRGB(38, 64, 92), 17)
		b.LayoutOrder = i
		settingsRows[i] = b
		connect(b, "MouseButton1Click", function()
			playSound("ui_click"); row.action(); rebuildSettings()
		end)
	end
	local note = label(settingsList, "Settings save to your account. Controls: hold Left Mouse to work, TAKE A JOB (top-right) starts work, tap WORK on mobile.",
		UDim2.fromOffset(492, 64), UDim2.fromOffset(0, 0), 14, Color3.fromRGB(190, 208, 226))
	note.TextWrapped = true; note.LayoutOrder = 13
	settingsList.CanvasSize = UDim2.fromOffset(0, 640)
end
connect(settingsBtn, "MouseButton1Click", function() playSound("ui_open"); rebuildSettings(); showPanel(settingsPanel) end)
connect(jobsBtn, "MouseButton1Click", function() playSound("ui_open"); showPanel(jobsPanel) end)
connect(shopBtn, "MouseButton1Click", function() playSound("ui_open"); showPanel(shopPanel) end)
clearList = function(list)
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextButton") then child:Destroy() end
	end
end
fire = function(name, ...)
	if remotes[name] then remotes[name]:FireServer(...)
	else banner.Text = "Not connected yet - wait a second and try again."; banner.Visible = true end
end
function selectTool(id)
	if isDriving() or isRiding() then return end
	currentTool = id
	fire("SetTool", id)
	refreshToolBar()
end
refreshToolBar = function()
	for id, b in pairs(toolButtons) do
		-- round8: >> = in hand, ! = most needed (text, not colour-only)
		b.Text = (id == currentTool and ">> " or id == neededTool and "! " or "")
			.. TOOL_LABEL[id]
		if id == currentTool then
			b.BackgroundColor3 = TOOL_COLOR[id]
			b.TextColor3 = NAVY
		elseif id == neededTool then
			b.BackgroundColor3 = Color3.fromRGB(122, 92, 28)
			b.TextColor3 = Color3.fromRGB(255, 240, 200)
		else
			b.BackgroundColor3 = Color3.fromRGB(34, 54, 76)
			b.TextColor3 = Color3.fromRGB(245, 248, 252)
		end
	end
end
local jobsSignature, shopSignature = "", ""
local function rebuildJobs()
	if not state or not state.jobs or #state.jobs == 0 then
		jobsSignature = ""
		clearList(jobsList)
		local h = make("Frame", { Size = UDim2.fromOffset(584, 56), BackgroundTransparency = 1, LayoutOrder = 0 }, jobsList)
		label(h, state and "No jobs listed yet -- check back in a moment." or "Waiting for server...",
			UDim2.fromOffset(584, 56), UDim2.fromOffset(4, 0), 16, GOLD, Enum.TextXAlignment.Center)
		jobsList.CanvasSize = UDim2.fromOffset(0, 80)
		return
	end
	local sig = ""
	for _, j in ipairs(state.jobs) do sig ..= j.id .. (j.savedPct and string.format("%.0f", j.savedPct) or "") .. ";" end
	sig ..= tostring(state.level) .. tostring(state.job and state.job.id or "")
	sig ..= state.queue and (state.queue.jobId .. state.queue.position) or ""
	sig ..= state.capacity and (state.capacity.big .. "/" .. state.capacity.total) or ""
	if sig == jobsSignature then return end
	jobsSignature = sig
	clearList(jobsList)
	local y = 0
	local function header(text)
		local h = make("Frame", { Size = UDim2.fromOffset(584, 30), BackgroundTransparency = 1,
			LayoutOrder = y }, jobsList)
		label(h, text, UDim2.fromOffset(584, 30), UDim2.fromOffset(4, 0), 18, GOLD)
		y += 1
	end
	for _, tier in ipairs({ "quick", "big" }) do
		header(tier == "quick" and "QUICK - one car, 4-8 min"
			or string.format("BIG - full detail / fleet, 34-42 min  (%d/%d BIG sites busy)",
				state.capacity and state.capacity.big or 0,
				state.capacity and state.capacity.bigCap or 12))
		for _, j in ipairs(state.jobs) do
			if j.tier == tier then
				local locked = state.level < j.level
				local row = make("Frame", { Size = UDim2.fromOffset(584, 74),
					BackgroundColor3 = Color3.fromRGB(30, 50, 72), BorderSizePixel = 0,
					LayoutOrder = y }, jobsList)
				corner(row, 10)
				y += 1
				label(row, j.name, UDim2.fromOffset(420, 30), UDim2.fromOffset(12, 4), 17)
				local sub = string.format("%s - %d car%s - ~%g min - %d coins - finish %.1f%%%s%s",
					j.site, j.cars, j.cars == 1 and "" or "s", j.estMinutes, j.pay, j.finishPct,
					j.savedPct and string.format(" - SAVED %.1f%%", j.savedPct) or "",
					locked and (" - LEVEL " .. j.level) or "")
				label(row, sub, UDim2.fromOffset(420, 26), UDim2.fromOffset(12, 38), 13,
					Color3.fromRGB(190, 208, 226))
				local queuedHere = state.queue and state.queue.jobId == j.id
				local bigFull = j.tier == "big" and state.capacity
					and state.capacity.big >= state.capacity.bigCap
				local take = button(row, locked and "LOCKED"
					or queuedHere and ("QUEUED #" .. state.queue.position)
					or bigFull and "QUEUE"
					or (j.savedPct and "RESUME" or "TAKE"),
					UDim2.fromOffset(128, 48), UDim2.fromOffset(440, 13),
					locked and Color3.fromRGB(90, 90, 96)
					or queuedHere and Color3.fromRGB(200, 143, 70) or GREEN, 17)
				local jobId = j.id
				local lvl = j.level
				connect(take, "MouseButton1Click", function()
					if locked then showToast("That job needs level " .. lvl .. " - finish jobs to level up.")
					else fire("TakeJob", jobId); if not queuedHere then jobsPanel.Visible = false; if PANELSAFE then PANELSAFE.sync() end end end
				end)
			end
		end
	end
	jobsList.CanvasSize = UDim2.fromOffset(0, y * 84 + 80)
end
local function rebuildShop()
	if not state or not state.upgrades or #state.upgrades == 0 then
		shopSignature = ""
		clearList(shopList)
		local h = make("Frame", { Size = UDim2.fromOffset(564, 56), BackgroundTransparency = 1, LayoutOrder = 0 }, shopList)
		label(h, state and "No upgrades listed yet -- check back in a moment." or "Waiting for server...",
			UDim2.fromOffset(564, 56), UDim2.fromOffset(4, 0), 16, GOLD, Enum.TextXAlignment.Center)
		shopList.CanvasSize = UDim2.fromOffset(0, 80)
		return
	end
	local sig = tostring(state.coins)
	for _, u in ipairs(state.upgrades) do sig ..= u.id .. u.tier .. ";" end
	if sig == shopSignature then return end
	shopSignature = sig
	clearList(shopList)
	local y = 0
	local head = make("Frame", { Size = UDim2.fromOffset(564, 32), BackgroundTransparency = 1,
		LayoutOrder = y }, shopList)
	label(head, "Coins: " .. fmt(state.coins) .. "  (upgrades visibly change the tool in your hand)",
		UDim2.fromOffset(564, 32), UDim2.fromOffset(4, 0), 15, GOLD)
	y += 1
	for _, u in ipairs(state.upgrades) do
		local row = make("Frame", { Size = UDim2.fromOffset(564, 72),
			BackgroundColor3 = Color3.fromRGB(30, 50, 72), BorderSizePixel = 0,
			LayoutOrder = y }, shopList)
		corner(row, 10)
		y += 1
		label(row, u.name .. "  tier " .. u.tier .. "/" .. u.maxTier,
			UDim2.fromOffset(400, 28), UDim2.fromOffset(12, 4), 17)
		label(row, u.desc, UDim2.fromOffset(400, 26), UDim2.fromOffset(12, 36), 13,
			Color3.fromRGB(190, 208, 226))
		local afford = u.price and (state.coins or 0) >= u.price
		local buy = button(row, u.price and ("BUY " .. fmt(u.price)) or "MAXED",
			UDim2.fromOffset(132, 46), UDim2.fromOffset(418, 13),
			afford and Color3.fromRGB(190, 130, 40) or Color3.fromRGB(90, 90, 96), 16)
		local uid, price, uname = u.id, u.price, u.name
		connect(buy, "MouseButton1Click", function()
			if not price then showToast(uname .. " is maxed.")
			elseif (state.coins or 0) < price then
				showToast("Need " .. fmt(price) .. " coins for " .. uname
					.. " (you have " .. fmt(state.coins or 0) .. ").")
			else fire("BuyUpgrade", uid) end
		end)
	end
	shopList.CanvasSize = UDim2.fromOffset(0, y * 82 + 40)
end
showToast = function(msg)
	do -- floating +gain text (reference bar), inlined: client at local limit
		local amt = tostring(msg):match("%+%$[%d,]+") or tostring(msg):match("%+%d+")
		if amt then
			local g = label(root, amt, UDim2.fromOffset(300, 44),
				UDim2.new(0.5, -150, 0.42, 0), 30, Color3.fromRGB(120, 255, 140),
				Enum.TextXAlignment.Center)
			g.TextStrokeTransparency = 0.25; g.BackgroundTransparency = 1
			task.spawn(function()
				for i = 1, 24 do
					g.Position = UDim2.new(0.5, -150, 0.42, -i * 2.4)
					g.TextTransparency = i / 24
					task.wait(0.04)
				end
				g:Destroy()
			end)
		end
	end
	if msg == nil or tostring(msg) == "" then toastLabel.Visible = false return end
	toastLabel.Text = msg
	toastLabel.Visible = true
	toastUntil = tick() + 4.5
end
local function refreshHUD()
	if not state then return end
	if state.sound then
		soundVolume = state.sound.volume or soundVolume
		soundMuted = state.sound.muted == true
		refreshSoundBtn()
	end
	if state.settings then applySettings(state.settings) end
	setAmbient(state.location == "site" and "ambient_site" or "ambient_hub")
	-- next-goal HUD, always: milestone + cheapest next buy
	local nbName, nbPrice = nil, nil
	for _, u in ipairs(state.upgrades or {}) do
		if u.price and (not nbPrice or u.price < nbPrice) then nbName, nbPrice = u.name, u.price end
	end
	goalLabel.Text = (state.goal
		and string.format("Goal: %s (%d/%d, +%d)", state.goal.label,
			state.goal.progress, state.goal.need, state.goal.reward)
		or "All goals done - detail legend.")
		.. (nbPrice and ("\nNext buy: " .. nbName .. " " .. fmt(nbPrice)
			.. ((state.coins or 0) >= nbPrice and " - READY in SHOP"
				or " - need " .. fmt(nbPrice - (state.coins or 0)) .. " more"))
			or "\nShop maxed - detail legend gear")
	banner.Visible = not remotesReady
	coinsLabel.Text = "Coins " .. fmt(state.coins)
	local prog = state.progression
	levelLabel.Text = "Level " .. state.level
		.. (prog and (prog.prestige or 0) > 0 and (" P" .. prog.prestige) or "")
	if prog then
		local parts = {}
		if (prog.prestige or 0) > 0 then
			table.insert(parts, string.format("Prestige %d (+%d%% pay)",
				prog.prestige, prog.prestigePayPct or 0))
		end
		table.insert(parts, prog.daily.claimed and "Daily contract DONE"
			or string.format("Daily %d/%d cars (+%d)", prog.daily.jobs, prog.daily.need, prog.daily.reward))
		table.insert(parts, prog.weekly.claimed and "Weekly contract DONE"
			or string.format("Weekly %d/%d (+%d)", prog.weekly.jobs, prog.weekly.need, prog.weekly.reward))
		if prog.seasonal and prog.seasonal.enabled then
			table.insert(parts, string.format("%s %d/%d (+%d)",
				prog.seasonal.name, prog.seasonal.jobs, prog.seasonal.need, prog.seasonal.reward))
		end
		progLabel.Text = table.concat(parts, "  |  ")
		prestigeBtn.Visible = prog.canPrestige == true
		if tick() >= prestigeArmedUntil then prestigeBtn.Text = "PRESTIGE" end
	else
		progLabel.Text = ""
		prestigeBtn.Visible = false
	end
	setBar(xpFill, state.xpNext and state.xp / state.xpNext or 0)
	tankLabel.Text = string.format("Water tank %d/%d", state.tank or 0, state.tankMax or 100)
	setBar(tankFill, (state.tank or 0) / math.max(1, state.tankMax or 100))
	do -- Crew C: bubble pips + bar colour read empty/low at a glance
		local frac = (state.tank or 0) / math.max(1, state.tankMax or 100)
		tankFill.BackgroundColor3 = frac <= 0 and Color3.fromRGB(235, 94, 85)
			or frac < 0.2 and Color3.fromRGB(235, 169, 84)
			or Color3.fromRGB(80, 170, 240)
		for _, pip in ipairs(tankFrame:GetChildren()) do
			local idx = tonumber(string.match(pip.Name, "^CrewCBubblePip(%d)$") or "")
			if idx then
				pip.BackgroundTransparency = frac >= idx / 5 and 0 or 0.65
			end
		end
	end
	if state.tool and state.tool ~= currentTool then
		currentTool = state.tool
		refreshToolBar()
	end
	-- Round 5 vehicle + co-op HUD
	local driving = isDriving()
	local riding = isRiding()
	drivePanel.Visible = false -- Jan 1: parked decoration only
	steerLBtn.Visible = false; steerRBtn.Visible = false
	gasBtn.Visible = false; brakeBtn.Visible = false
	exitBtn.Text = "EXIT"
	if driving or riding then
		working = false; touchWorking = false; sprinting = false
		workBtn.Visible = false
		if riding then
			driveLabel.Text = "Shop runabout"
			driveHint.Text = "Parked display - not driveable"
			objective.Text = "The shop runabout is a parked display"
		else
			driveLabel.Text = "Shop runabout"
			driveHint.Text = "Parked display - not driveable"
			objective.Text = "The shop runabout is a parked display"
		end
	else
		workBtn.Visible = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		driveTouch.throttle, driveTouch.steer, driveTouch.brake = 0, 0, false
		driveKeys = {}
	end
	local coop = state.coop
	updateCrewPanel(coop)
	if coop and coop.enabled and (coop.crew or 0) > 1 then
		crewLabel.Text = "Crew: " .. table.concat(coop.members or {}, " + ")
			.. "  |  equal split  |  crew lead finishes"
	elseif coop and coop.enabled and state.job and coop.isOwner then
		crewLabel.Text = "Co-op on: INVITE CREW shares this car + masks (equal split)"
	else
		crewLabel.Text = ""
	end
	local job = state.job
	if job then
		jobCard.Visible = true
		toolBar.Visible = true; tankFrame.Visible = true -- WorkerC
		-- Crew C blocker: tank empties ~70s into spraying (100 tank,
		-- foam/rinse drain per 0.1s tick) but objective/trail kept
		-- pointing at panels foam/rinse could no longer touch.
		local sprayNeeded = (job.nextCounts and ((job.nextCounts.foam or 0)
			+ (job.nextCounts.rinse or 0)) or 0) > 0
		objective.Text = (state.tank or 0) <= 0 and sprayNeeded
			and "Tank empty -- follow the trail to the WATER spigot, stand there to refill, then foam/rinse again"
			or job.pct >= job.finishPct and "FINISH JOB to get paid - or push to 95% for the tip!" or ("o Foam -> # mitt -> ~ rinse -> = dry  -  finish at " .. job.finishPct .. "%")
		jobName.Text = job.name .. " (" .. string.upper(job.tier) .. ")"
		jobPct.Text = string.format("%.1f%%", job.pct)
		jobPct.TextColor3 = job.pct >= job.finishPct and GREEN or Color3.fromRGB(245, 248, 252)
		setBar(jobFill, job.pct / 100)
		spotsLabel.Text = (job.spots and job.spots > 0)
			and ("! Water spots: " .. job.spots .. " nodes (dry slower)") or ""
		local zones = job.zones or {}
		-- collapse many zones: show worst 7 (multi-car jobs have per-car zones)
		local sorted = {}
		for _, z in ipairs(zones) do sorted[#sorted + 1] = z end
		table.sort(sorted, function(a, b) return a.pct < b.pct end)
		for i, row in ipairs(zoneRows) do
			local z = sorted[i]
			if z then
				row.name.Text = z.name
				row.pct.Text = z.pct >= 95 and "DONE" or string.format("%.1f%%", z.pct)
				setBar(row.fill, z.pct / 100)
				row.name.Visible = true; row.pct.Visible = true
			else
				row.name.Text = ""; row.pct.Text = ""; setBar(row.fill, 0)
			end
		end
		finishBtn.Text = job.pct >= job.finishPct and "FINISH JOB - GET PAID"
			or string.format("FINISH AT %.1f%% (now %.1f%%)", job.finishPct, job.pct)
		finishBtn.BackgroundColor3 = job.pct >= job.finishPct and GREEN or Color3.fromRGB(90, 90, 96)
		if coop and coop.enabled and not coop.isOwner and (coop.crew or 0) > 1 then
			finishBtn.Text = "CREW LEAD FINISHES"
			finishBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 96)
		end
		-- stage hint: most-needed next tool
		local bestTool, bestCount = nil, 0
		for toolId, count in pairs(job.nextCounts or {}) do
			if count > bestCount then bestTool, bestCount = toolId, count end
		end
		neededTool = bestTool
		if bestTool then
			local stageRead = { foam = "white blanket on", mitt = "erase dirt in strokes",
				rinse = "wet sheen (scrub first!)", dry = "clear the sheen, no spots",
				clay = "warm haze lifts grit", polish = "sheen deepens", wax = "gloss streaks = done",
				wheel = "brush, then dressing shine", vacuum = "crumbs out", wipe = "dash wiped clean" }
			hintLabel.Text = "Most panels need: " .. TOOL_LABEL[bestTool]
				.. (bestTool ~= currentTool and "  <- press that key!" or "  (in hand)")
				.. "\n" .. (stageRead[bestTool] or "") .. " | o># >~ >= >finish"
		end
		refreshToolBar()
		if lastPctSeen and math.floor(job.pct) > math.floor(lastPctSeen) and job.pct < 100 then
			showPopup(string.format("%.1f%%", job.pct))
		end
		lastPctSeen = job.pct
	else
		neededTool, lastPctSeen = nil, nil
		jobCard.Visible = false
		toolBar.Visible = false; tankFrame.Visible = false -- WorkerC: no empty tool/tank bars at hub
		objective.Text = state.queue and string.format(
			"In line #%d for %s - QUICK jobs start instantly, or wait and we teleport you when a spot opens (click it again to leave the line)",
			state.queue.position, state.queue.name)
			-- Crew D first-step: fresh player + affordable next buy =
			-- SHOP first (welcome/how-to agree), not straight to a job
			or (state.fresh and nbPrice and (state.coins or 0) >= nbPrice)
			and ("SHOP first (top-right): starter coins buy " .. nbName .. " "
				.. fmt(nbPrice) .. " - then TAKE A JOB for a QUICK wash")
			or state.location == "hub" and "Click TAKE A JOB (top-right) to start" or "Detailing..."
		hintLabel.Text = "HOLD LEFT MOUSE to work\no Foam -> # mitt -> ~ rinse -> = dry"
	end
	if state.lastFinish and state.lastFinish ~= lastFinishSeen then
		lastFinishSeen = state.lastFinish
		completeLabel.Text = string.format("%s\n%.1f%% - +%s coins%s",
			state.lastFinish.name, state.lastFinish.pct, fmt(state.lastFinish.pay),
			state.lastFinish.goal and ("\nGOAL: " .. state.lastFinish.goal) or "")
		completeUntil = tick() + 5
		playSound("success")
	end
	jobsBtn.Text = (not job and (state.jobsDone or 0) > 0) and "NEXT JOB \u{25B8}" or "TAKE A JOB" -- sweepA finish->next pull
	rebuildJobs()
	rebuildShop()
	if trophyPanel.Visible then rebuildTrophies() end
	updateRemainingMarkers(job)
end
connect(finishBtn, "MouseButton1Click", function()
	playSound("ui_click")
	local job = state and state.job
	if not job then return end
	if state.coop and state.coop.enabled and not state.coop.isOwner and (state.coop.crew or 0) > 1 then
		showToast("Crew lead finishes the job - keep detailing!"); return
	end
	if job.pct < job.finishPct then -- greyed button must not fire into a server refusal
		showToast(string.format("Finish at %.1f%% - you are at %.1f%%. Keep detailing!", job.finishPct, job.pct)); return
	end
	fire("FinishJob")
end)
local leaveCooldown = 0
local function requestLeave()
	if tick() - leaveCooldown < 1.5 then return end
	leaveCooldown = tick()
	fire("LeaveJob")
end
connect(leaveBtn, "MouseButton1Click", requestLeave)
refreshToolBar()

---------------------------------------------------------------- REMAINING-SPOT MARKERS
local markerFolder = nil
local markerPool = {}
function updateRemainingMarkers(job)
	if not markerFolder then
		markerFolder = Instance.new("Folder")
		markerFolder.Name = "RemainingMarkers"
		markerFolder.Parent = Workspace
	end
	local remaining = (job and job.pct >= 78 and job.remaining) or {}
	for i = 1, math.max(#remaining, #markerPool) do
		local pos = remaining[i]
		if pos then
			local part = markerPool[i]
			if not part then
				part = Instance.new("Part")
				part.Name = "RemainingSpot"
				part.Shape = Enum.PartType.Ball
				part.Size = Vector3.new(0.55, 0.55, 0.55)
				part.Color = GOLD
				part.Material = Enum.Material.SmoothPlastic
				part.Transparency = 0.35
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Parent = markerFolder
				markerPool[i] = part
			end
			part.Position = Vector3.new(pos.x, pos.y, pos.z)
			part.Transparency = 0.35
		elseif markerPool[i] then
			markerPool[i].Transparency = 1
		end
	end
end

---------------------------------------------------------------- PANEL MASKS
local AssetService = nil
pcall(function() AssetService = game:GetService("AssetService") end)
local PX_PER_STUD = 12
local maskFolder = nil
local maskRecs = {}
local maskMode = nil -- "image" | "discs"
local maskGeneration = 0
local function hash2(x, y, seed)
	local h = math.sin(x * 127.1 + y * 311.7 + seed * 0.173) * 43758.5453
	return h - math.floor(h)
end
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
	return 0.55 * vnoise(x, y, 2.6, seed) + 0.3 * vnoise(x, y, 1.15, seed + 41)
		+ 0.15 * vnoise(x, y, 0.45, seed + 97)
end
-- dirt appearance at panel-local (du,dv): r,g,b,alpha
local function dirtAt(def, du, dv)
	local n = fbm(du + def.seed % 37, dv + def.seed % 53, def.seed)
	local fine = vnoise(du, dv, 0.22, def.seed + 7)
	local edge = math.max(math.abs(du) / (def.w / 2), math.abs(dv) / (def.h / 2))
	local edgeBoost = 0.18 * math.max(0, edge - 0.72) / 0.28
	-- lower panels / rocker grime + drip streaks on vertical panels
	local lowBoost = 0
	if def.kind == "exterior" or def.kind == "wheel" then
		lowBoost = 0.22 * clamp((-dv / (def.h / 2)) * 0.5 + 0.5, 0, 1)
	end
	local streak = 0
	if def.kind == "exterior" or def.kind == "glass" then
		streak = 0.16 * math.max(0, vnoise(du, 0, 0.5, def.seed + 13) - 0.62) / 0.38
	end
	local alpha = clamp((0.27 + 0.62 * n + edgeBoost + lowBoost + streak) * (def.dirt or 1), 0, 0.9)
	local r, g, b
	if def.kind == "glass" then
		local v = 150 + 55 * fine
		r, g, b = v * 0.92, v * 0.98, v * 1.05
		alpha *= 0.62
	elseif def.kind == "wheel" then
		local v = 26 + 42 * n + 26 * fine
		r, g, b = v * 1.12, v * 0.94, v * 0.78
	elseif def.kind == "interior" then
		local v = 52 + 58 * n
		r, g, b = v * 1.08, v * 0.92, v * 0.76
		if fine > 0.86 then r, g, b = 196, 178, 140 end -- crumbs
		alpha = clamp(alpha + 0.12, 0, 0.97)
	elseif def.kind == "engine" then
		local v = 20 + 34 * n + 18 * fine
		r, g, b = v * 1.15, v * 0.98, v * 0.82
		alpha = clamp(alpha + 0.18, 0, 0.98)
	else
		-- road film: brown-grey with muddy patches low, dusty patches high
		local mud = clamp(n * 1.25 - 0.25, 0, 1)
		r = 118 - 44 * mud + 26 * fine
		g = 104 - 40 * mud + 20 * fine
		b = 88 - 34 * mud + 14 * fine
	end
	return r, g, b, alpha
end
-- pixel colour for a stage (last completed tool = seq[stage])
local function stageColor(rec, stage, spot, du, dv)
	local def = rec.def
	if stage <= 0 then return dirtAt(def, du, dv) end
	local last = def.seq[stage]
	local n = fbm(du + 11, dv + 7, def.seed + 201)
	local fine = vnoise(du, dv, 0.16, def.seed + 211)
	if spot and (last == "rinse" or last == "clay") then
		-- water spots: pale mineral rings over the wet sheen
		local ring = math.abs(fine - 0.5) < 0.09 and 1 or 0.25
		return 232, 230, 218, clamp(0.34 + 0.5 * ring * n, 0, 0.88)
	end
	if last == "foam" then
		local bubble = fine > 0.78 and 6 or 0
		-- round8 icon pattern: dotted blanket reads without colour
		local dots = settings.icons and (math.sin(du * 9) * math.sin(dv * 9) > 0.55 and -0.16 or 0) or 0
		return 244 + bubble, 248, 252, clamp(0.78 + 0.22 * n + dots, 0, 0.97)
	elseif last == "mitt" or last == "wheel" and stage < #def.seq then
		-- scrubbed: dirt gone, soapy film left; diagonal stroke pattern
		local diag = settings.icons and (math.sin((du + dv) * 7) > 0.45 and 0.14 or 0) or 0
		return 226, 238, 244, clamp(0.2 + 0.3 * n + diag, 0, 0.6)
	elseif last == "rinse" then
		local drop = fine > 0.82 and 0.22 or 0
		-- vertical drip streaks pattern
		local streak = settings.icons and (math.sin(du * 11) > 0.6 and 0.16 or 0) or 0
		return 52, 74, 92, clamp(0.24 + 0.16 * n + drop + streak, 0, 0.66)
	elseif last == "clay" then
		return 210, 222, 232, clamp(0.08 + 0.14 * n, 0, 0.26)
	elseif last == "dry" then
		return 255, 255, 255, 0
	elseif last == "polish" then
		return 255, 244, 220, clamp(0.05 + 0.1 * n, 0, 0.18)
	elseif last == "wax" then
		local streak = 0.5 + 0.5 * math.sin((du + dv * 0.35) * 5.2 + def.seed)
		-- crosshatch gloss pattern
		local cross = settings.icons
			and (math.sin(du * 8) * math.sin(dv * 8) > 0.5 and 0.1 or 0) or 0
		return 255, 248, 226, clamp(0.08 + 0.11 * streak * n + cross, 0, 0.32)
	elseif last == "wheel" then
		-- tyre dressing: dark gloss
		return 18, 18, 22, clamp(0.2 + 0.16 * n, 0, 0.4)
	elseif last == "vacuum" then
		local r, g, b, a = dirtAt(def, du, dv)
		return r + 26, g + 24, b + 20, a * 0.34
	elseif last == "wipe" then
		return 255, 255, 255, 0
	end
	return 255, 255, 255, 0
end
local function ensureMaskFolder()
	if maskFolder and maskFolder.Parent then return maskFolder end
	maskFolder = Instance.new("Folder")
	maskFolder.Name = "PanelMasks"
	maskFolder.Parent = Workspace
	return maskFolder
end
local function clearMasks()
	maskGeneration += 1
	masksReady = false
	for _, rec in ipairs(maskRecs) do
		if rec.img then pcall(function() rec.img:Destroy() end) end
		if rec.part then rec.part:Destroy() end
		for _, d in ipairs(rec.discs or {}) do d.part:Destroy() end
	end
	maskRecs = {}
	maskMode = nil
end
local function writePixel(rec, px, py)
	local du = ((px + 0.5) / rec.W - 0.5) * rec.def.w
	local dv = (0.5 - (py + 0.5) / rec.H) * rec.def.h
	local idx = py * rec.W + px + 1
	local packed = rec.stage[idx] or 0
	local stage = packed % 16
	local spot = packed >= 16
	local r, g, b, a = stageColor(rec, stage, spot, du, dv)
	if rec.def.kind == "wheel" and math.sqrt(du * du + dv * dv) > rec.def.w * 0.47 then a = 0 end -- sweepA: no dirt sheet corners over arch/air (disc fallback already skipped these)
	local o = (py * rec.W + px) * 4
	buffer.writeu8(rec.buf, o, clamp(math.floor(r), 0, 255))
	buffer.writeu8(rec.buf, o + 1, clamp(math.floor(g), 0, 255))
	buffer.writeu8(rec.buf, o + 2, clamp(math.floor(b), 0, 255))
	buffer.writeu8(rec.buf, o + 3, clamp(math.floor(a * 255), 0, 255))
end
local function buildImagePanel(rec)
	local W = clamp(math.floor(rec.def.w * PX_PER_STUD + 0.5), 8, 360)
	local H = clamp(math.floor(rec.def.h * PX_PER_STUD + 0.5), 8, 360)
	rec.W, rec.H = W, H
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
	rec.stage = {}
	rec.prog = {}
	-- seed stage from server node grid (resume-accurate)
	local def = rec.def
	for py = 0, H - 1 do
		local dv = (0.5 - (py + 0.5) / H) * def.h
		local row = clamp(math.floor((dv + def.h / 2) / def.h * def.rows), 0, def.rows - 1)
		for px = 0, W - 1 do
			local du = ((px + 0.5) / W - 0.5) * def.w
			local col = clamp(math.floor((du + def.w / 2) / def.w * def.cols), 0, def.cols - 1)
			local ch = string.sub(def.stages or "", row * def.cols + col + 1, row * def.cols + col + 1)
			local packed = 0
			local byte = string.byte(ch or "0") or 48
			if byte >= 48 and byte <= 57 then packed = byte - 48
			elseif byte >= 65 and byte <= 74 then packed = (byte - 65) + 16 end
			local idx = py * W + px + 1
			rec.stage[idx] = packed
			rec.prog[idx] = 0
			writePixel(rec, px, py)
		end
	end
	local okWrite = pcall(function()
		img:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(W, H), rec.buf)
	end)
	if not okWrite then return false end
	local part = Instance.new("Part")
	part.Name = "PanelMask"
	part.Size = Vector3.new(def.w, def.h, 0.05)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = CFrame.fromMatrix(rec.center + rec.normal * 0.07, rec.right, rec.up, rec.normal)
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
local function buildDiscPanel(rec)
	-- soft-disc fallback: overlapping flattened cylinders, no squares
	rec.discs = {}
	local def = rec.def
	local pitch = 1.05
	local cols = math.max(1, math.floor(def.w / pitch))
	local rows = math.max(1, math.floor(def.h / pitch))
	for i = 0, cols - 1 do
		for j = 0, rows - 1 do
			local du = -def.w / 2 + (i + 0.5) * (def.w / cols)
			local dv = -def.h / 2 + (j + 0.5) * (def.h / rows)
			if def.kind == "wheel" and math.sqrt(du * du + dv * dv) > def.w * 0.47 then
				continue
			end
			local r, g, b, a = dirtAt(def, du, dv)
			local ch = string.sub(def.stages or "", j * def.cols + i + 1, j * def.cols + i + 1)
			local byte = string.byte(ch or "0") or 48
			local stage = 0
			if byte >= 48 and byte <= 57 then stage = byte - 48
			elseif byte >= 65 and byte <= 74 then stage = byte - 65 end
			local part = Instance.new("Part")
			part.Name = "PanelDisc"
			part.Shape = Enum.PartType.Cylinder
			local rad = pitch * (0.74 + hash2(i, j, def.seed) * 0.3)
			part.Size = Vector3.new(0.06, rad * 2, rad * 2)
			part.Material = Enum.Material.SmoothPlastic
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.CFrame = CFrame.fromMatrix(
				rec.center + rec.right * du + rec.up * dv + rec.normal * 0.06,
				rec.normal, rec.up, rec.right)
			part.Parent = ensureMaskFolder()
			local disc = { part = part, du = du, dv = dv, stage = stage, prog = 0, rad = rad }
			local sr, sg, sb, sa = stageColor(rec, stage, false, du, dv)
			if stage == 0 then sr, sg, sb, sa = r, g, b, a end
			part.Color = Color3.fromRGB(clamp(math.floor(sr), 0, 255),
				clamp(math.floor(sg), 0, 255), clamp(math.floor(sb), 0, 255))
			part.Transparency = 1 - sa
			table.insert(rec.discs, disc)
		end
	end
	rec.built = true
	return true
end
local function strokePanel(rec, du, dv, radius, toolId, power)
	if not rec.built then return end
	local seq = rec.def.seq
	if maskMode == "discs" then
		for _, disc in ipairs(rec.discs or {}) do
			local dist = math.sqrt((disc.du - du) ^ 2 + (disc.dv - dv) ^ 2)
			if dist < radius + disc.rad * 0.5 then
				local nxt = seq[disc.stage + 1]
				local regress = toolId == "rinse" and disc.stage == 1 and (seq[2] == "mitt" or seq[2] == "wheel") -- sweepA = server
				if nxt == toolId or regress then
					disc.prog += power * (1 - 0.5 * dist / radius) -- sweepA = server falloff
					if disc.prog >= 1 then
						disc.prog = 0
						disc.stage = regress and 0 or math.min(#seq, disc.stage + 1)
						local r, g, b, a = stageColor(rec, disc.stage, false, disc.du, disc.dv)
						disc.part.Color = Color3.fromRGB(clamp(math.floor(r), 0, 255),
							clamp(math.floor(g), 0, 255), clamp(math.floor(b), 0, 255))
						disc.part.Transparency = 1 - a
					end
				end
			end
		end
		return
	end
	-- image mode: pixel loop over the stroke disc
	local W, H, def = rec.W, rec.H, rec.def
	local cx = (du / def.w + 0.5) * W
	local cy = (0.5 - dv / def.h) * H
	local rPx = radius / def.w * W
	local x0 = clamp(math.floor(cx - rPx), 0, W - 1)
	local x1 = clamp(math.ceil(cx + rPx), 0, W - 1)
	local y0 = clamp(math.floor(cy - rPx * def.w / def.h * (def.h / def.w)), 0, H - 1)
	local rPy = radius / def.h * H
	y0 = clamp(math.floor(cy - rPy), 0, H - 1)
	local y1 = clamp(math.ceil(cy + rPy), 0, H - 1)
	if x1 < x0 or y1 < y0 then return end
	local contact = toolId ~= "foam" and toolId ~= "rinse"
	local dirty = false
	for py = y0, y1 do
		local pdv = (0.5 - (py + 0.5) / H) * def.h
		for px = x0, x1 do
			local pdu = ((px + 0.5) / W - 0.5) * def.w
			local dist = math.sqrt((pdu - du) ^ 2 + (pdv - dv) ^ 2)
			if dist <= radius then
				local idx = py * W + px + 1
				local packed = rec.stage[idx] or 0
				local stage = packed % 16
				local spot = packed >= 16
				local nxt = seq[stage + 1]
				local regress = toolId == "rinse" and stage == 1 and (seq[2] == "mitt" or seq[2] == "wheel") -- sweepA = server
				if nxt == toolId or regress then
					local t = dist / radius
					-- sweepA: server node falloff is 1-0.5t for every tool;
					-- old contact edge (1.0 to .78r) flipped pixels ~1.6x
					-- before nodes counted. Crisp line comes from mask edge.
					local falloff = 1 - 0.5 * t
					local p = power * falloff
					if spot and toolId == "dry" then p *= 0.45 end
					rec.prog[idx] = (rec.prog[idx] or 0) + p
					if rec.prog[idx] >= 1 then
						rec.prog[idx] = 0
						local newStage = regress and 0 or math.min(#seq, stage + 1)
						local newSpot = spot and not (toolId == "dry" or toolId == "clay")
						rec.stage[idx] = newStage + (newSpot and 16 or 0)
						writePixel(rec, px, py)
						dirty = true
					end
				end
			end
		end
	end
	if dirty and rec.img then
		-- rewrite only the touched region
		local rw, rh = x1 - x0 + 1, y1 - y0 + 1
		local region = buffer.create(rw * rh * 4)
		for row = 0, rh - 1 do
			buffer.copy(region, row * rw * 4, rec.buf, ((y0 + row) * W + x0) * 4, rw * 4)
		end
		pcall(function()
			rec.img:WritePixelsBuffer(Vector2.new(x0, y0), Vector2.new(rw, rh), region)
		end)
	end
end
local function finiteClientNum(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function applyStroke(data)
	if type(data) ~= "table" or type(data.tool) ~= "string" then return end
	-- WAVE 2 verb feel: panel-complete pop + stage-transition celebration
	if data.stageDone then
		showPopup(string.upper(data.stageDone) .. " STAGE DONE!")
		playSound("success", 0.8)
	elseif data.panelPop then
		showPopup(data.panelPop .. " panel done!")
	end
	if data.tool == "__spots" then
		if type(data.spots) ~= "table" then return end
		local spotN = 0
		for _, s in ipairs(data.spots) do
			spotN += 1
			if spotN > 160 then break end
			if type(s) ~= "table" or not finiteClientNum(s.x) or not finiteClientNum(s.y)
				or not finiteClientNum(s.z) or math.abs(s.x) > 1e6 or math.abs(s.z) > 1e6 then
				continue
			end
			local hit = Vector3.new(s.x, s.y, s.z)
			for _, rec in ipairs(maskRecs) do
				local rel = hit - rec.center
				local du = rel:Dot(rec.right)
				local dv = rel:Dot(rec.up)
				if math.abs(du) <= rec.def.w / 2 and math.abs(dv) <= rec.def.h / 2 then
					-- mark wet pixels in a small disc as spotted
					if maskMode == "image" and rec.stage then
						local W, H, def = rec.W, rec.H, rec.def
						local cx = (du / def.w + 0.5) * W
						local cy = (0.5 - dv / def.h) * H
						local rPx = 0.8 / def.w * W
						for py = clamp(math.floor(cy - rPx), 0, H - 1), clamp(math.ceil(cy + rPx), 0, H - 1) do
							for px = clamp(math.floor(cx - rPx), 0, W - 1), clamp(math.ceil(cx + rPx), 0, W - 1) do
								local idx = py * W + px + 1
								local packed = rec.stage[idx] or 0
								if packed < 16 and packed > 0 then
									rec.stage[idx] = packed + 16
									writePixel(rec, px, py)
								end
							end
						end
						pcall(function()
							rec.img:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(W, H), rec.buf)
						end)
					end
				end
			end
		end
		return
	end
	if not finiteClientNum(data.x) or not finiteClientNum(data.y) or not finiteClientNum(data.z)
		or math.abs(data.x) > 1e6 or math.abs(data.z) > 1e6 then return end
	local radius = finiteClientNum(data.radius) and clamp(data.radius, 0.1, 4) or 1
	local power = finiteClientNum(data.power) and clamp(data.power, 0, 2) or 0.45
	local hit = Vector3.new(data.x, data.y, data.z)
	for _, rec in ipairs(maskRecs) do
		local rel = hit - rec.center
		local dn = rel:Dot(rec.normal)
		if math.abs(dn) < 2.6 then
			local du = rel:Dot(rec.right)
			local dv = rel:Dot(rec.up)
			if math.abs(du) <= rec.def.w / 2 + radius
				and math.abs(dv) <= rec.def.h / 2 + radius then
				strokePanel(rec, du, dv, radius, data.tool, power)
			end
		end
	end
end
-- Round 5 co-op batch apply: validate, dedupe by sequence, queue
-- batches that race PanelInit, replay snapshot log in order.
local COOP_TOOLS = { foam = true, mitt = true, rinse = true, dry = true, clay = true,
	polish = true, wax = true, wheel = true, vacuum = true, wipe = true, __spots = true }
local function applyCoopEntry(entry)
	if type(entry) ~= "table" or not finiteClientNum(entry.seq) then return false end
	local seq = math.floor(entry.seq)
	if seq <= coopSeq or seq > coopSeq + 100000 then return false end
	if type(entry.tool) ~= "string" or not COOP_TOOLS[entry.tool] then
		coopSeq = seq -- consume garbage seq so the stream cannot wedge
		return false
	end
	coopSeq = seq
	applyStroke(entry)
	if entry.actor and state and entry.actor ~= player.Name
		and tick() - partnerPopupAt > 2.5 and entry.tool ~= "__spots" then
		partnerPopupAt = tick()
		showPopup(entry.actor .. " is detailing with you")
	end
	return true
end
local function applyCoopBatch(batch)
	if type(batch) ~= "table" then return end
	if not masksReady then
		if #coopQueue < 32 then coopQueue[#coopQueue + 1] = batch end
		return
	end
	local applied = 0
	for _, entry in ipairs(batch) do
		applied += 1
		if applied > 64 then break end
		applyCoopEntry(entry)
	end
end
local function onPanelInit(data)
	clearMasks()
	if not data or not data.panels then return end
	local gen = maskGeneration
	local first = true
	for _, def in ipairs(data.panels) do
		if gen ~= maskGeneration then return end
		local right = Vector3.new(def.rx, def.ry, def.rz)
		local up = Vector3.new(def.ux, def.uy, def.uz)
		local normal = right:Cross(up)
		if normal.Magnitude > 0 then normal = normal.Unit end
		local rec = { def = def, center = Vector3.new(def.cx, def.cy, def.cz),
			right = right, up = up, normal = normal, built = false }
		table.insert(maskRecs, rec)
		if first then
			maskMode = buildImagePanel(rec) and "image" or "discs"
			if maskMode == "discs" then
				buildDiscPanel(rec)
				showToast("EditableImage unavailable (enable Mesh/Image APIs) - soft-disc fallback on.")
			end
			first = false
		elseif maskMode == "image" then
			if not buildImagePanel(rec) then
				maskMode = "discs"
				buildDiscPanel(rec)
				showToast("Panel masks hit the image limit - soft-disc fallback on for the rest.")
			end
		else
			buildDiscPanel(rec)
		end
	end
	-- co-op snapshot + log replay, then any queued live batches
	if type(data.coop) == "table" then
		coopSeq = finiteClientNum(data.coop.snapshotSeq) and math.floor(data.coop.snapshotSeq) or 0
		masksReady = true
		if type(data.coop.log) == "table" then
			local replayed = 0
			for _, entry in ipairs(data.coop.log) do
				replayed += 1
				if replayed > 700 then break end
				applyCoopEntry(entry)
			end
		end
	else
		coopSeq = 0
		masksReady = true
	end
	local queued = coopQueue
	coopQueue = {}
	for _, batch in ipairs(queued) do applyCoopBatch(batch) end
end

---------------------------------------------------------------- TOOL FX (client-local)
local fxFolder = Instance.new("Folder")
fxFolder.Name = "DetailFX"
fxFolder.Parent = Workspace
local function fxPart(name)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Parent = fxFolder
	return p
end
local streamBeam = fxPart("Stream")
streamBeam.Shape = Enum.PartType.Cylinder
streamBeam.Material = Enum.Material.Glass
local contactDisc = fxPart("ContactDisc")
contactDisc.Shape = Enum.PartType.Cylinder
contactDisc.Material = Enum.Material.SmoothPlastic
local splash = fxPart("Splash")
splash.Shape = Enum.PartType.Ball
splash.Material = Enum.Material.Glass
local emitterPart = fxPart("Emitter")
emitterPart.Size = Vector3.new(0.4, 0.4, 0.4)
local emitter = Instance.new("ParticleEmitter")
emitter.Rate = 0
emitter.Lifetime = NumberRange.new(0.25, 0.55)
emitter.Speed = NumberRange.new(6, 13)
emitter.SpreadAngle = Vector2.new(28, 28)
emitter.Size = NumberSequence.new(0.32)
emitter.Transparency = NumberSequence.new(0.35)
emitter.Parent = emitterPart
local function hideFX()
	streamBeam.Transparency = 1
	contactDisc.Transparency = 1
	splash.Transparency = 1
	emitter.Rate = 0
end
local function toolTip()
	local char = player.Character
	if char then
		local tool = char:FindFirstChild("DetailTool")
		local handle = tool and tool:FindFirstChild("Handle")
		-- R9: spray/contact origin = modeled lance/mitt tip (server
		-- Attachment), not the grip. Fallback keeps old behaviour.
		local att = handle and handle:FindFirstChild("Tip")
		if att and att:IsA("Attachment") then return att.WorldPosition end
		if handle then return handle.Position + Vector3.new(0, 0.2, 0) end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp then return hrp.Position + Vector3.new(0, 1.2, 0) end
	end
	return Vector3.new(0, 3, 0)
end
local function drawFX(hitPos, toolId)
	local color = TOOL_COLOR[toolId] or Color3.fromRGB(255, 255, 255)
	local from = toolTip()
	local spray = toolId == "foam" or toolId == "rinse"
	if spray then
		local mid = (from + hitPos) / 2
		local len = (hitPos - from).Magnitude
		streamBeam.Size = Vector3.new(len, toolId == "foam" and 0.85 or 0.5,
			toolId == "foam" and 0.85 or 0.5)
		streamBeam.CFrame = CFrame.lookAt(mid, hitPos) * CFrame.Angles(0, math.rad(90), 0)
		streamBeam.Color = color
		streamBeam.Transparency = toolId == "foam" and 0.25 or 0.45
		contactDisc.Transparency = 1
	else
		streamBeam.Transparency = 1
		-- contact patch disc hugging the aim point, sized per tool
		local r = ({ mitt = 1.15, dry = 1.3, clay = 0.95, polish = 1.05, wax = 1.25,
			wheel = 0.85, vacuum = 1.05, wipe = 1.05 })[toolId] or 1.1
		contactDisc.Size = Vector3.new(0.14, r * 2, r * 2)
		local cam = Workspace.CurrentCamera
		local look = cam and cam.CFrame.LookVector or Vector3.new(0, 0, -1)
		contactDisc.CFrame = CFrame.lookAt(hitPos - look * 0.12, hitPos - look)
			* CFrame.Angles(0, math.rad(90), 0)
		contactDisc.Color = color
		contactDisc.Transparency = 0.55
	end
	splash.Position = hitPos
	local pulse = 0.8 + 0.25 * math.sin(tick() * 18)
	splash.Size = Vector3.new(pulse, pulse, pulse)
	splash.Color = color
	splash.Transparency = spray and 0.4 or 0.65
	emitterPart.Position = hitPos
	emitter.Color = ColorSequence.new(color)
	emitter.Rate = spray and 64 or (toolId == "vacuum" and 20 or 30) -- FX cap
	emitter.Speed = toolId == "vacuum" and NumberRange.new(2, 5) or NumberRange.new(6, 13)
end
-- other players' work (simple splash pulse pool)
local otherFx = {}
local function onOtherTool(otherPlayer, hitPos, toolId)
	if otherPlayer == player then return end
	local key = tostring(otherPlayer)
	local part = otherFx[key]
	if not part then
		local count = 0
		for _ in pairs(otherFx) do count += 1 end
		if count >= 16 then return end -- perf cap on other-player FX pool
	end
	if not part then
		part = fxPart("OtherWork")
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.Glass
		otherFx[key] = part
	end
	part.Position = hitPos
	part.Size = Vector3.new(1.4, 1.4, 1.4)
	part.Color = TOOL_COLOR[toolId] or Color3.fromRGB(255, 255, 255)
	part.Transparency = 0.45
	task.delay(0.35, function() if part then part.Transparency = 1 end end)
end

---------------------------------------------------------------- AIM / INPUT
local function aimPoint(centerScreen)
	local cam = Workspace.CurrentCamera
	if not cam then return nil end
	local screenPos
	if centerScreen then
		screenPos = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
	else
		screenPos = UserInputService:GetMouseLocation()
	end
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude = { fxFolder, markerFolder }
	if maskFolder then table.insert(exclude, maskFolder) end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then table.insert(exclude, p.Character) end
	end
	-- Occlusion pass (trash-click class): NPCs and translucent decor in
	-- front of the panel must not shorten the aim point; opaque stops.
	for _ = 1, 6 do
		params.FilterDescendantsInstances = exclude
		local result = Workspace:Raycast(ray.Origin, ray.Direction * MAX_RANGE, params)
		if not result then break end
		local inst = result.Instance
		local skip = false
		if inst then
			if inst.Transparency and inst.Transparency > 0.35 then skip = true end
			if inst:GetAttribute("LodDecor") then skip = true end -- DEEP-H opaque thin decor must not shorten aim
			local anc = inst.Parent
			while anc and not skip do
				if anc:FindFirstChildOfClass("Humanoid") then skip = true end
				anc = anc.Parent
			end
		end
		if not skip then return result.Position, true end
		table.insert(exclude, inst)
	end
	return ray.Origin + ray.Direction * MAX_RANGE, false
end
local KEY_TOOL = { One = "foam", Two = "mitt", Three = "rinse", Four = "dry", Five = "clay",
	Six = "polish", Seven = "wax", Eight = "wheel", Nine = "vacuum", Zero = "wipe" }
connect(UserInputService, "InputBegan", function(input, processed)
	if input.KeyCode == Enum.KeyCode.Escape and PANELSAFE and PANELSAFE.open() then
		PANELSAFE.closeAll(); working = false; touchWorking = false; return
	end
	if processed then return end
	if PANELSAFE and PANELSAFE.open() then working = false; touchWorking = false; return end
	if isDriving() or isRiding() then
		local kn = input.KeyCode and input.KeyCode.Name
		if kn and isDriving() then driveKeys[kn] = true end
		working = false; touchWorking = false; sprinting = false
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		working = true
	elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		sprinting = true
	elseif input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.Q
		or input.KeyCode == Enum.KeyCode.F then
		-- E is reserved for hold-E prompts; no core verb on F/Q.
		-- Tools: 1-0, mouse wheel, or click the toolbar.
		return
	else
		local toolId = KEY_TOOL[input.KeyCode.Name]
		if toolId then selectTool(toolId) end
	end
end)
connect(UserInputService, "InputChanged", function(input)
	if PANELSAFE and PANELSAFE.open() then return end
	if isDriving() or isRiding() then return end
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		local idx = 1
		for i, id in ipairs(TOOL_ORDER) do if id == currentTool then idx = i end end
		idx = idx + (input.Position.Z > 0 and -1 or 1)
		if idx > #TOOL_ORDER then idx = 1 end
		if idx < 1 then idx = #TOOL_ORDER end
		selectTool(TOOL_ORDER[idx])
	end
end)
connect(UserInputService, "WindowFocusReleased", function()
	driveKeys = {}
	driveTouch.throttle, driveTouch.steer, driveTouch.brake = 0, 0, false
	working = false; touchWorking = false; sprinting = false
	if isDriving() then fire("DriveInput", 0, 0, nil, false) end
end)
connect(UserInputService, "InputEnded", function(input)
	local kn = input.KeyCode and input.KeyCode.Name
	if kn then driveKeys[kn] = nil end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		working = false
		if lastAim then fire("ToolAim", lastAim, false, currentTool) end
	elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		sprinting = false
	end
end)

---------------------------------------------------------------- REMOTES
local function bindRemotes(folder)
	for _, name in ipairs({ "ToolAim", "SetTool", "BuyUpgrade", "TakeJob", "FinishJob",
		"LeaveJob", "StateUpdate", "Toast", "ToolFX", "PanelInit", "PanelStroke", "PanelClear", "OpenPanel",
		"SetSoundPrefs", "SetSettings", "DriveInput", "CoopInvite", "CoopRespond", "CoopLeave", "PanelStrokeBatch", "PrestigeRequest", "WorkerAction" }) do
		remotes[name] = folder:FindFirstChild(name)
	end
	if remotes.StateUpdate then
		connect(remotes.StateUpdate, "OnClientEvent", function(data)
			state = data
			refreshHUD()
		end)
	end
	if remotes.Toast then
		connect(remotes.Toast, "OnClientEvent", function(msg)
			msg = tostring(msg)
			if string.find(msg, "GOAL DONE", 1, true) or string.find(msg, "Level up", 1, true) then
				playSound("success")
			elseif string.find(msg, "won't work", 1, true) or string.find(msg, "Tank empty", 1, true)
				or string.find(msg, "Not yet", 1, true) or string.find(msg, "spots formed", 1, true) then
				playSound("error", 0.8)
			end
			showToast(msg)
		end)
	end
	if remotes.PanelInit then
		connect(remotes.PanelInit, "OnClientEvent", function(data) onPanelInit(data) end)
	end
	if remotes.PanelStroke then
		connect(remotes.PanelStroke, "OnClientEvent", function(data) applyStroke(data) end)
	end
	if remotes.PanelStrokeBatch then
		connect(remotes.PanelStrokeBatch, "OnClientEvent", function(batch) applyCoopBatch(batch) end)
	end
	if remotes.PanelClear then
		connect(remotes.PanelClear, "OnClientEvent", function()
			clearMasks()
			coopSeq = 0
			coopQueue = {}
			updateRemainingMarkers(nil)
		end)
	end
	if remotes.ToolFX then
		connect(remotes.ToolFX, "OnClientEvent", onOtherTool)
	end
	if remotes.OpenPanel then
		connect(remotes.OpenPanel, "OnClientEvent", function(which)
			jobsPanel.Visible = which == "jobs"; shopPanel.Visible = which == "shop"
			settingsPanel.Visible = false; trophyPanel.Visible = which == "trophies"
			crewPanel.Visible = false; crewPanelOpen = false
			if which == "jobs" then rebuildJobs()
			elseif which == "shop" then rebuildShop()
			elseif which == "trophies" then rebuildTrophies() end
			if PANELSAFE then PANELSAFE.sync() end
		end)
	end
	remotesReady = remotes.ToolAim ~= nil
	banner.Visible = not remotesReady
	if remotesReady then fire("SetTool", currentTool) end -- forces a StateUpdate
end
task.spawn(function()
	local folder = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
		-- Duplicate folders (stale place / script re-run) made
		-- WaitForChild bind the wrong one and state never arrived.
		-- Poll briefly for the folder holding every required remote;
		-- fall back to the most complete one seen.
		local required = { "ToolAim", "SetTool", "BuyUpgrade", "TakeJob", "FinishJob", "LeaveJob", "StateUpdate", "Toast", "ToolFX", "PanelInit", "PanelStroke", "PanelClear", "OpenPanel", "SetSoundPrefs", "SetSettings", "DriveInput", "CoopInvite", "CoopRespond", "CoopLeave", "PanelStrokeBatch", "PrestigeRequest" }
		local deadline = os.clock() + 20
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
	if folder then bindRemotes(folder) end
end)

-- ROUND 8 WEATHER: plaza drizzle, client-local only (zero replication,
-- cap 48 streaks, recycled). Server CONFIG/attribute decides via
-- state.ambience.weather; reduced motion = fewer, slower streaks.
-- Visual only: no tank/job/economy effect. Globals: register budget.
R8Rain = { folder = nil, parts = {}, lastAt = 0 }
function updateRain(now)
	local want = state and state.ambience and state.ambience.weather == true
		and state.location == "hub"
	if not want then
		if R8Rain.folder then R8Rain.folder:Destroy(); R8Rain.folder = nil; R8Rain.parts = {} end
		return
	end
	if not R8Rain.folder then
		R8Rain.folder = Instance.new("Folder")
		R8Rain.folder.Name = "PlazaDrizzle"
		R8Rain.folder.Parent = Workspace
		local cap = math.min(48, (state.ambience and state.ambience.weatherCap) or 48)
		for i = 1, cap do
			local part = Instance.new("Part")
			part.Name = "RainStreak"
			part.Size = Vector3.new(0.07, 1.5, 0.07)
			part.Color = Color3.fromRGB(170, 205, 235)
			part.Material = Enum.Material.Glass
			part.Transparency = 0.45
			part.Anchored = true; part.CanCollide = false
			part.CanQuery = false; part.CanTouch = false; part.CastShadow = false
			part.CFrame = CFrame.new(-42 + (i * 37 % 84), 4 + (i * 13 % 16), 38 + (i * 29 % 44))
			part.Parent = R8Rain.folder
			R8Rain.parts[i] = part
		end
	end
	local dt = math.min(0.1, now - (R8Rain.lastAt or now))
	R8Rain.lastAt = now
	local speed = reducedMotion() and 7 or 19
	local visible = reducedMotion() and 14 or #R8Rain.parts
	for i, part in ipairs(R8Rain.parts) do
		part.Transparency = i <= visible and 0.45 or 1
		if i <= visible then
			local pos = part.Position
			local y = pos.Y - speed * dt
			if y < 0.4 then y = 15 + (i * 7 % 6) end
			part.CFrame = CFrame.new(pos.X + dt * 1.6, y, pos.Z)
		end
	end
end

---------------------------------------------------------------- MARKERS / LOOP
local function updateMarkers()
	local cam = Workspace.CurrentCamera
	if not cam or not state then
		for _, m in pairs(markers) do m.Visible = false end
		return
	end
	local targets = {}
	if state.location == "site" and state.job then
		-- nearest unfinished node, never job.pos (entry sign)
		local hrp0 = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local best, bestD2 = nil, nil
		for _, r in ipairs(state.job.remaining or {}) do
			local d2 = hrp0 and ((r.x - hrp0.Position.X) ^ 2 + (r.z - hrp0.Position.Z) ^ 2) or 0
			if not bestD2 or d2 < bestD2 then best, bestD2 = r, d2 end
		end
		if best then targets.NEXT = Vector3.new(best.x, 7, best.z) end
		if state.spigotPos and (state.tank or 100) < 35 then
			targets.WATER = Vector3.new(state.spigotPos.x, 6, state.spigotPos.z)
		end
	else
		if state.shopPos then targets.SHOP = Vector3.new(state.shopPos.x, 12, state.shopPos.z) end
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	for name, m in pairs(markers) do
		local target = targets[name]
		if target and hrp then
			local dist = (hrp.Position - target).Magnitude
			local screen, onScreen = cam:WorldToViewportPoint(target)
			local vw, vh = cam.ViewportSize.X / uiScale.Scale, cam.ViewportSize.Y / uiScale.Scale
			local x = clamp(screen.X / uiScale.Scale - 45, 8, vw - 98)
			local y = clamp(screen.Y / uiScale.Scale - 13, 140, vh - 120) -- below objective/banner
			if screen.Z < 0 then x = vw - x - 90 end
			m.Position = UDim2.fromOffset(x, y)
			m.Text = string.format("%s %dm", name, math.floor(dist))
			m.Visible = dist > 16
		else
			m.Visible = false
		end
	end
end
local compactLayout = nil
local function applyLayout(compact)
	if compact == compactLayout then return end
	compactLayout = compact
	if compact then
		-- phone/portrait: objective under the top row, toolbar 2 rows,
		-- job card top-right, WORK above the toolbar (no overlaps)
		objective.Size = UDim2.fromOffset(520, 54)
		objective.Position = UDim2.fromOffset(14, 178) -- R9 below wallet (70+100)
		objective.TextXAlignment = Enum.TextXAlignment.Left
		objective.TextWrapped = true
		banner.Position = UDim2.fromOffset(14, 238) -- R9
		controlsLbl.Visible = false
		toolBar.Size = UDim2.fromOffset(460, 116)
		toolBar.Position = UDim2.new(0.5, -230, 1, -128)
		for i, id in ipairs(TOOL_ORDER) do
			local col = (i - 1) % 5
			local row = math.floor((i - 1) / 5)
			toolButtons[id].Position = UDim2.fromOffset(col * 92, 2 + row * 58)
		end
		tankFrame.Position = UDim2.new(0, 14, 1, -252)
		jobCard.Position = UDim2.new(1, -286, 0, 116)
		workBtn.Position = UDim2.new(1, -132, 1, -384)
		toastLabel.Position = UDim2.new(0.5, -280, 1, -300)
		crewBtn.Position = UDim2.fromOffset(14, 232)
		crewPanel.Position = UDim2.fromOffset(14, 276)
		trophyBtn.Position = UDim2.fromOffset(14, 628) -- round8: clear of jobCard
	else
		objective.Size = UDim2.fromOffset(640, 52)
		objective.Position = UDim2.new(0.5, -320, 0, 70) -- R9
		objective.TextXAlignment = Enum.TextXAlignment.Center
		banner.Position = UDim2.new(0.5, -210, 0, 130) -- R9 below objective
		controlsLbl.Visible = true
		toolBar.Size = UDim2.fromOffset(920, 58)
		toolBar.Position = UDim2.new(0.5, -460, 1, -70)
		for i, id in ipairs(TOOL_ORDER) do
			toolButtons[id].Position = UDim2.fromOffset((i - 1) * 92, 2)
		end
		tankFrame.Position = UDim2.new(0, 14, 1, -106)
		jobCard.Position = UDim2.new(1, -286, 0.5, -190)
		workBtn.Position = UDim2.new(1, -132, 1, -210)
		toastLabel.Position = UDim2.new(0.5, -280, 1, -168)
		crewBtn.Position = UDim2.new(0.5, -80, 0, 190) -- R9 below banner
		crewPanel.Position = UDim2.new(0.5, -140, 0, 234) -- R9
		trophyBtn.Position = UDim2.new(1, -232, 0, 122) -- R9 below JOBS
	end
end
local function updateScale()
	local cam = Workspace.CurrentCamera
	if cam then
		local s = clamp(math.min(cam.ViewportSize.X / 1280, cam.ViewportSize.Y / 760), 0.45, 1.15)
		uiScale.Scale = math.min(s * settings.uiScale * settings.textScale, 1.55) -- round8 text size
		-- Counter-scale Root (PW ultrawide root cause): UIScale multiplies
		-- scale-position children; 1x1 Root pushes right/bottom HUD
		-- off-screen at scale > 1, top row (y70) under topbar on phones.
		local pad = math.max(0, 64 - 70 * uiScale.Scale)
		root.Position = UDim2.fromOffset(0, pad)
		root.Size = UDim2.new(1 / uiScale.Scale, 0,
			math.max(0.1, (cam.ViewportSize.Y - pad) / (cam.ViewportSize.Y * uiScale.Scale)), 0)
		local effW = cam.ViewportSize.X / uiScale.Scale
		local effH = cam.ViewportSize.Y / uiScale.Scale
		applyLayout(effW < 1400 or effH < 640)
	end
end
connect(RunService, "RenderStepped", function()
	updateScale()
	updateMarkers()
	updateRain(tick())
	local now = tick()
	if now > toastUntil and toastLabel.Text ~= "" then
		toastLabel.Text = ""; toastLabel.Visible = false
	end
	if now > popupUntil and popupLabel.Text ~= "" then popupLabel.Text = "" end
	if now > completeUntil and completeLabel.Text ~= "" then completeLabel.Text = "" end
	-- sprint
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and not isDriving() and not isRiding() then hum.WalkSpeed = sprinting and 26 or 16 end
	if isDriving() and remotesReady then
		local throttle = driveTouch.throttle
		local steer = driveTouch.steer
		local brake = driveTouch.brake
		if driveKeys.W or driveKeys.Up then throttle = 1 end
		if driveKeys.S or driveKeys.Down then throttle = -1 end
		if driveKeys.A or driveKeys.Left then steer = -1 end
		if driveKeys.D or driveKeys.Right then steer = 1 end
		if driveKeys.Space then brake = true end
		local sig = throttle .. "/" .. steer .. "/" .. tostring(brake)
		if sig ~= lastDriveSig or now - lastDriveSendAt >= 0.15 then
			lastDriveSig = sig
			lastDriveSendAt = now
			fire("DriveInput", throttle, steer, nil, brake)
		end
		working = false; touchWorking = false
		hideFX()
		return
	end
	-- crosshair follows mouse (PC) or centres while touch-working
	local cam = Workspace.CurrentCamera
	if cam then
		if touchWorking then
			cross.Position = UDim2.new(0.5, -5, 0.5, -5)
		else
			local mp = UserInputService:GetMouseLocation()
			cross.Position = UDim2.fromOffset(mp.X / uiScale.Scale - 5, mp.Y / uiScale.Scale - 5)
		end
	end
	cross.BackgroundColor3 = TOOL_COLOR[currentTool] or Color3.fromRGB(255, 255, 255)
	local crossSize = (not reducedMotion() and (working or touchWorking)) and 16 or 10
	cross.Size = UDim2.fromOffset(crossSize, crossSize)
	if popupLabel.Text ~= "" then
		local left = popupUntil - now
		popupLabel.TextSize = (not reducedMotion() and left > 1.35) and 34 or 26 -- pop-in juice (calm/reduced: steady)
	end
	local active = working or touchWorking
	if active and remotesReady then
		local hitPos, hitSurface = aimPoint(touchWorking)
		if hitPos then
			lastAim = hitPos
			drawFX(hitPos, currentTool)
			if hitSurface then playVerbSound(currentTool) end
			if hitSurface and now - lastSendAt >= SEND_INTERVAL then
				lastSendAt = now
				fire("ToolAim", hitPos, true, currentTool)
			end
		end
	elseif state and state.job and not (PANELSAFE and PANELSAFE.open()) then
		-- DEEP-G aim preview: faint disc at the true tool radius so the
		-- work patch size reads before pressing (crosshair dot only).
		local hitPos, hitSurface = aimPoint(false)
		if hitPos and hitSurface then
			local r = ({ foam = 1.9, mitt = 1.15, rinse = 1.6, dry = 1.3,
				clay = 0.95, polish = 1.05, wax = 1.25, wheel = 0.85,
				vacuum = 1.05, wipe = 1.05 })[currentTool] or 1.1
			contactDisc.Size = Vector3.new(0.12, r * 2, r * 2)
			local look = cam and cam.CFrame.LookVector or Vector3.new(0, 0, -1)
			contactDisc.CFrame = CFrame.lookAt(hitPos - look * 0.12, hitPos - look)
				* CFrame.Angles(0, math.rad(90), 0)
			contactDisc.Color = TOOL_COLOR[currentTool] or Color3.fromRGB(255, 255, 255)
			contactDisc.Transparency = 0.78
			streamBeam.Transparency = 1; splash.Transparency = 1; emitter.Rate = 0
		else
			hideFX()
		end
	else
		hideFX()
	end
end)
banner.Text = "Waiting for server..."
refreshHUD()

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
		accent = {139, 92, 246},
		accent2 = {190, 140, 255},
		objY = 212,
		railY = 222, -- below SETTINGS under the wallet
		tab1 = "TRACK JOBS", -- management list, NOT where you take a job (that is TAKE A JOB)
		tab2 = "WORKERS",
		tab3 = "STATS",
		panelTitle = "CREW - track jobs, hire workers",
		panelFoot = "Click a card for stats • TRACK points the arrows • ASSIGN cycles crew roles • M opens/closes",
		npcName = "Maya — Detail Shop Owner",
		npcShort = "Maya",
		npcSeed = 41,
		roles = {"Washer", "Polisher", "Interior Pro", "Finisher"},
		objStart = "Pick a job in TAKE A JOB",
		objSub = "QUICK one-car jobs first — TAKE A JOB (top-right)", -- Crew D: hub has no trail target, so "follow the arrows" pointed at nothing
		objWork = "Detail",
		careerName = "Detailing career",
		crewHint = "Invite players with CO-OP CREW. Hire helpers in WORKERS.",
		landmarks = {"DetailShop", "Customer", "NPC", "ShopTech"},
		npcParts = {["Customer"] = true, ["NPC"] = true, ["ShopTech"] = true},
		lines = {"Hey, Maya here. SHOP first: spend your 350 starter coins, then TAKE A JOB for a QUICK one-car detail.", "Foam, mitt, rinse, dry — in that order. Hold LMB with each tool on the dirty panels.", "The objective card shows your step and how clean the car is. Hit the finish % to collect.", "TAKE A JOB (top-right) starts work. Left rail TRACK JOBS just tracks them; WORKERS hires and assigns your crew."}
	}
	local Players = game:GetService("Players")
	local UIS = game:GetService("UserInputService")
	local RunService = game:GetService("RunService")
	local plr = Players.LocalPlayer
	local INK = Color3.fromRGB(32, 28, 64)
	local WHITE = Color3.fromRGB(255, 255, 255)
	local CREAM = Color3.fromRGB(255, 244, 214)
	local GREEN = Color3.fromRGB(73, 205, 126)
	local GOLD = Color3.fromRGB(235, 196, 80)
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
	local function grad(p, a, b) -- GLOSS: 3-stop pill gradient
		mk("UIGradient", { Rotation = 90, Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(0.45, b),
			ColorSequenceKeypoint.new(1, Color3.new(b.R * 0.62, b.G * 0.62, b.B * 0.72)) }) }, p)
	end
	-- Themed gloss (overlay family): seeded motif per button/card --
	-- wax swirl dots, foam scallops, polish arc, or chrome dash.
	-- No uniform stripe/sheen (Bobby). Shapes inset + rounded.
	local function gloss(p, z, seedText)
		p.ClipsDescendants = true
		local base = p.BackgroundColor3
		local seed = math.floor(base.R * 211) + math.floor(base.G * 97) + math.floor(base.B * 53)
		for i = 1, #(seedText or "") do seed += string.byte(seedText, i) * (i + 2) end
		local tint = Color3.new(math.min(1, base.R * 0.3 + 0.72), math.min(1, base.G * 0.3 + 0.74), math.min(1, base.B * 0.3 + 0.76))
		local function shape(sx, sy, px, py, col, transp)
			local f = mk("Frame", { Name = "ThemedGloss", Size = UDim2.new(sx, 0, sy, 0),
				Position = UDim2.new(px, 0, py, 0), BackgroundColor3 = col,
				BackgroundTransparency = transp, BorderSizePixel = 0, Active = false,
				ZIndex = z or 46 }, p)
			corner(f, 99)
		end
		local j = (seed % 8) / 100
		local variant = seed % 4
		if variant == 0 then -- wax swirl: shrinking dots arc
			shape(0.11, 0.24, 0.06 + j, 0.10, tint, 0.5)
			shape(0.08, 0.17, 0.17 + j, 0.06, WHITE, 0.6)
			shape(0.05, 0.11, 0.26 + j, 0.14, tint, 0.65)
		elseif variant == 1 then -- foam scallops along the top
			for k = 0, 3 do shape(0.13, 0.20, 0.10 + k * 0.19 + j, 0.04, Color3.fromRGB(225, 248, 255), 0.62) end
		elseif variant == 2 then -- polish arc band
			shape(0.46 + j, 0.14, 0.30 - j, 0.08, tint, 0.55)
			shape(0.07, 0.15, 0.16 - j, 0.12, WHITE, 0.55)
		else -- chrome dash + dot
			shape(0.28, 0.09, 0.62 - j, 0.12, Color3.fromRGB(235, 242, 250), 0.5)
			shape(0.09, 0.20, 0.88 - j, 0.07, tint, 0.48)
		end
	end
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
		gloss(f, z or 40, tostring(color))
		return f
	end
	local function txt(parent, s, size, pos, px, color, align, z)
		return mk("TextLabel", { Text = s, Size = size, Position = pos,
			BackgroundTransparency = 1, Font = Enum.Font.GothamBlack, TextSize = px or 15,
			TextColor3 = color or WHITE, TextXAlignment = align or Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center, TextWrapped = true,
			TextStrokeColor3 = INK, TextStrokeTransparency = 0.08, ZIndex = z or 45 }, parent)
	end
	local function btn(parent, s, size, pos, color, color2, px, z)
		local b = mk("TextButton", { Text = s, Size = size, Position = pos,
			BackgroundColor3 = color, BorderSizePixel = 0, Font = Enum.Font.GothamBlack,
			TextSize = px or 15, TextColor3 = WHITE, TextStrokeColor3 = INK,
			TextStrokeTransparency = 0, AutoButtonColor = true, ZIndex = z or 46 }, parent)
		mk("UICorner", { CornerRadius = UDim.new(0.5, 0) }, b); stroke(b, INK, 3) -- GLOSS pill
		if color2 then grad(b, color2, color) end
		gloss(b, z or 46, s)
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
		Color3.fromRGB(14, 70, 96), Color3.fromRGB(65, 193, 200), 18, 40) -- foam-teal chip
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
		txt(b, glyph, UDim2.fromOffset(54, 28), UDim2.fromOffset(0, 4), 21, INK, Enum.TextXAlignment.Center, 46)
		txt(b, glyph, UDim2.fromOffset(54, 28), UDim2.fromOffset(0, 2), 20, WHITE, Enum.TextXAlignment.Center, 47)
		txt(b, labelText, UDim2.fromOffset(54, 16), UDim2.fromOffset(0, 32), 10, WHITE, Enum.TextXAlignment.Center, 47)
		railBtns[labelText] = b
		return b
	end
	railBtn(1, "", CFG.tab1, GREEN, Color3.fromRGB(120, 255, 170))
	railBtn(2, "", CFG.tab2, Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255))
	railBtn(3, "", "MAP", Color3.fromRGB(85, 188, 235), Color3.fromRGB(150, 230, 255))
	railBtn(4, "", "TALK", Color3.fromRGB(255, 110, 199), Color3.fromRGB(255, 170, 225))
	railBtn(5, "", "TRAIL", Color3.fromRGB(235, 180, 70), Color3.fromRGB(255, 215, 90))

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
	local mapPlayer = mapDot(Color3.fromRGB(85, 188, 235), 18, "▲")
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
				note = "Tracking follows your active job. Start work with TAKE A JOB (top-right).",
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
				{ "Stamina", stamina / 5 }, { "Wage", clamp(wage / 90, 0.06, 1) } },
			match = isHired and 100 or clamp(70 + starsN * 5 + lvl, 30, 98),
			matchLabel = isHired and "On your crew" or "Acceptance",
			action = isHired and "FIRE" or "HIRE", action2 = "ASSIGN",
			note = soapSlot and "HIRE/FIRE runs through the factory (real cost + auto rate). ASSIGN sets their station role."
				or string.format("Real crew: saved to your account, details at your job site as %s (Washer foam/mitt/rinse, Polisher clay/polish/wax, Interior Pro vacuum/wipe/wheels, Finisher dry/wax; off-stage they help at reduced power). Wage $%d/QUICK, $%d/BIG, paid at finish only if they detailed panels (crew total capped at 35%% of your pay). ASSIGN cycles role. They rest on stamina and stop at 92%% so you land the finish.", role, wage, wage * 6),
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
	local fireArmedKey, fireArmedUntil = nil, 0 -- FIRE two-tap SURE? (PW lesson)
	local function fireKey(row) return tostring(row.id or row.soapSlot or row.name) end
	local function fireArmed(row) return row.hired and fireArmedKey == fireKey(row) and os.clock() < fireArmedUntil end
	local function showOnly(which) -- which: "panel" | "card" | "dlg" | nil
		hidden.Visible = which ~= nil
		panel.Visible = which == "panel"
		card.Visible = which == "card"
		dlg.Visible = which == "dlg"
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
		offerBtn.Text = fireArmed(row) and "SURE?" or (row.action or "TRACK")
		offerBtn.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92) or GREEN
		assignBtn.Visible = row.worker == true
		showOnly("card")
	end
	local function doAction(row, which)
		if not row then return end
		if row.worker and which == "assign" then
			if remotes.WorkerAction then remotes.WorkerAction:FireServer("assign", row.id) end
			objSub.Text = row.hired and (row.name .. " role cycling - server confirms")
				or ("Hire " .. row.name .. " first, then ASSIGN")
			objFeedbackUntil = os.clock() + 3
			return
		end
		if row.worker and row.hired and which ~= "assign" and not fireArmed(row) then
			fireArmedKey, fireArmedUntil = fireKey(row), os.clock() + 4
			offerBtn.Text = "SURE?"
			objSub.Text = "Fire " .. row.name .. "? Tap SURE? again to confirm."
			return "armed"
		end
		if row.worker then
			fireArmedKey = nil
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
		objSub.Text = "Tracking: " .. row.name .. " — follow the green arrows"; objFeedbackUntil = os.clock() + 3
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
				slot.act.Text = fireArmed(row) and "SURE?" or row.action
				slot.act.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92) or GREEN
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
		-- one-modal: WORKERS never stacks over TAKE A JOB/SHOP/etc
		if PANELSAFE and PANELSAFE.closeAll then PANELSAFE.closeAll() end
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
	offerBtn.MouseButton1Click:Connect(function() if doAction(curRow) ~= "armed" then showOnly(nil) end end)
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
		railBtns["TRAIL"].BackgroundColor3 = trailOn and Color3.fromRGB(235, 180, 70) or Color3.fromRGB(120, 125, 145)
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
			-- Crew C: verb blocked (empty tank + foam/rinse still
			-- needed) -> trail to the spigot, the only place work
			-- can resume; otherwise nearest unfinished (below).
			local nc = state.job.nextCounts or {}
			if (state.tank or 0) <= 0 and state.spigotPos
				and ((nc.foam or 0) + (nc.rinse or 0)) > 0 then
				return Vector3.new(state.spigotPos.x, 4, state.spigotPos.z)
			end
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
		if state and state.job then
			local p = state.job.pos
			if type(p) == "table" and p.x then return Vector3.new(p.x, p.y or 4, p.z) end
			if typeof(p) == "Vector3" then return p end
			return nil
		end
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
				string.format("%.1f%% done — finish at %.1f%%", pct, finish), clamp(pct / 100, 0.03, 1)
		end
		-- Crew D first-step: fresh + starter coins unspent = SHOP
		-- first (welcome/how-to agree); objective used to say TAKE A
		-- JOB while the welcome toast said SHOP. Once bought/short,
		-- TAKE A JOB is the step again.
		if state.fresh and (state.coins or 0) >= 300 then
			return 1, 3, "SHOP first - spend starter coins",
				"350 starter coins: tank/mitt/hose in SHOP (top-right), then TAKE A JOB", 0.08
		end
		return 1, 3, CFG.objStart,
			trackedName and ("Tracking: " .. trackedName) or CFG.objSub, 0.08
	end

	-- Flowing chevron trail (Bobby: arrows, not blocks): each chevron
	-- is two angled bars forming a > that streams toward the target.
	local arrows = {}
	local arrowFolder = mk("Folder", { Name = "WorkerE_Trail" }, workspace)
	for i = 1, 9 do
		local wings = {}
		for w = 1, 2 do
			wings[w] = mk("Part", { Name = "Chevron" .. i .. "_" .. w, Size = Vector3.new(0.55, 0.35, 2.1),
				Color = GREEN, Material = Enum.Material.Neon, Anchored = true, CastShadow = false,
				CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1 }, arrowFolder)
		end
		arrows[i] = wings
	end
	local function placeChevron(wings, p, tgt, transp)
		local base = CFrame.lookAt(p, Vector3.new(tgt.X, p.Y, tgt.Z))
		-- lookAt base: -Z at target, +Z back at player. Wing centres
		-- sit +Z (rear) and yaw signs put the meeting tip at ~(0,-0.62)
		-- front-centre; the old -0.16/+42 pairing met at the rear and
		-- the chevron pointed BACK at the player (PW fix, same class).
		wings[1].CFrame = base * CFrame.new(-0.74, 0, 0.16) * CFrame.Angles(0, math.rad(-42), 0)
		wings[2].CFrame = base * CFrame.new(0.74, 0, 0.16) * CFrame.Angles(0, math.rad(42), 0)
		wings[1].Transparency = transp; wings[2].Transparency = transp
	end
	local eHeldAt, nearNpc = nil, nil
	if UIS.InputBegan then UIS.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.E then eHeldAt = os.clock() end
		if input.KeyCode == Enum.KeyCode.M then
			if panel.Visible then showOnly(nil) else openPanel(curTab) end
		end
		if input.KeyCode == Enum.KeyCode.T then openDlg() end
		if input.KeyCode == Enum.KeyCode.Escape then showOnly(nil) end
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
			local flow = (os.clock() * 1.1) % 1 -- chevrons stream to target
			for i, wings in ipairs(arrows) do
				if trailOn and dist > minD then
					local t = ((i - 1) + flow) / #arrows
					local p = hrp.Position:Lerp(tgt, 0.06 + t * 0.88)
					p = Vector3.new(p.X, hrp.Position.Y - 2.2 + math.sin(os.clock() * 5 + i) * 0.18, p.Z)
					placeChevron(wings, p, tgt, 0.05 + t * 0.45)
				else
					wings[1].Transparency = 1; wings[2].Transparency = 1
				end
			end
		else
			objDist.Text = ""
			for _, wings in ipairs(arrows) do wings[1].Transparency = 1; wings[2].Transparency = 1 end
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
		-- Crew D signature refresh (was fixed-delay rebuild): open
		-- WORKERS/JOBS list rebuilds only when crew/job inputs change.
		if panel.Visible and tickN % 12 == 0 then
			local sig = tostring(state and (state.coins or state.cash) or 0)
				.. "|" .. tostring(state and state.level or 0)
				.. "|" .. tostring(state and state.workers or "")
			if state and state.workerDefs then
				for _, w in ipairs(state.workerDefs) do
					sig ..= "|" .. tostring(w.id) .. ":" .. tostring(w.hired) .. ":" .. tostring(w.role)
				end
			end
			if state and state.jobs then
				for _, j in ipairs(state.jobs) do sig ..= "|" .. tostring(j.id) .. ":" .. tostring(j.savedPct) end
			end
			if sig ~= panel._crewSig then panel._crewSig = sig; rebuildList() end
		end
	end
	if RunService.Heartbeat then
		RunService.Heartbeat:Connect(onTick)
	else
		task.spawn(function() while true do task.wait(0.1); onTick() end end)
	end
	print("[WorkerE] UI overlay ready: objective/dialogue/card/panel/rail/trail/minimap")
end)()

-- DEEP-G HOW-TO (snow/leaf parity; car had none): glossy button +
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
btn.Size = UDim2.fromOffset(196, 56); btn.Position = UDim2.new(0, 14, 0, 404) -- below minimap, clear of water tank
btn.BackgroundColor3 = Color3.fromRGB(139, 92, 246); btn.TextColor3 = Color3.fromRGB(255,255,255)
btn.Font = Enum.Font.GothamBlack; btn.TextSize = 20; btn.Text = "HOW TO PLAY"
btn.AutoButtonColor = true; btn.BorderSizePixel = 0; btn.Parent = gui; corner(btn, 16); stroke(btn, Color3.fromRGB(24,34,52), 3)
do -- foam-bubble gloss, this button only
  for _, s in ipairs({{0.14,0.30,0.05,0.08},{0.09,0.20,0.18,0.05},{0.06,0.13,0.12,0.36}}) do
    local f = Instance.new("Frame"); f.Name = "ThemedGloss"
    f.Size = UDim2.new(s[1],0,s[2],0); f.Position = UDim2.new(s[3],0,s[4],0)
    f.BackgroundColor3 = Color3.fromRGB(230,215,255); f.BackgroundTransparency = 0.5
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
head.Text = "CAR DETAILING - HOW TO PLAY"; head.Parent = card
local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 0, 196)
body.Position = UDim2.fromOffset(18, 66); body.BackgroundTransparency = 1
body.Font = Enum.Font.GothamBold; body.TextSize = 19; body.TextColor3 = Color3.fromRGB(245,240,228)
body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
body.TextYAlignment = Enum.TextYAlignment.Top
body.Text = table.concat({
    "1. SHOP (top-right): spend your 350 starter coins.",
    "2. Then TAKE A JOB (top-right): QUICK wash first, BIG later.",
    "3. Hold LEFT CLICK + drag each tool on the car:",
    "    FOAM > MITT > RINSE > DRY, in that order.",
    "4. Keys 1-0 / wheel swap tools. Hold E = prompts.",
    "5. WORKERS: real crew detail beside you at the site.",
    "    HIRE / ASSIGN / FIRE - wage paid at finish if they worked."
  }, "\n")
body.Parent = card
local close = Instance.new("TextButton"); close.Name = "DeepHowToClose"
close.Size = UDim2.fromOffset(190, 56); close.AnchorPoint = Vector2.new(0.5, 1)
close.Position = UDim2.new(0.5, 0, 1, -16); close.BackgroundColor3 = Color3.fromRGB(44,190,96)
close.TextColor3 = Color3.fromRGB(255,255,255); close.Font = Enum.Font.GothamBlack
close.TextSize = 22; close.Text = "GOT IT - GO!"; close.BorderSizePixel = 0; close.Parent = card
corner(close, 16); stroke(close, Color3.fromRGB(24,34,52), 3)
do -- rinse-arc gloss, distinct from the open button
  local f = Instance.new("Frame"); f.Name = "ThemedGloss"
  f.Size = UDim2.new(0.48,0,0.15,0); f.Position = UDim2.new(0.34,0,0.08,0)
  f.BackgroundColor3 = Color3.fromRGB(200,255,225); f.BackgroundTransparency = 0.55
  f.BorderSizePixel = 0; f.Active = false; f.Parent = close
  local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5,0); c.Parent = f
end
local function setCard(v)
  -- Crew D one-modal: HOW-TO never stacks over a panel
  if v and PANELSAFE and PANELSAFE.closeAll then PANELSAFE.closeAll() end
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

		{ "TAKE A JOB", function(b) -- wheel rolling out of the bottom-right corner
			restyle(b, 14, C(24, 34, 52), 3.5, Enum.Font.GothamBlack, -1)
			shape(b, 0.30, 0.72, 0.74, 0.42, C(26, 28, 36), 0.08)
			shape(b, 0.19, 0.46, 0.795, 0.55, C(198, 208, 220), 0.05)
			shape(b, 0.07, 0.17, 0.855, 0.695, C(40, 48, 64), 0)
			shape(b, 0.05, 0.12, 0.79, 0.50, C(255, 255, 255), 0.35) -- gloss on the rim
		end },
		{ "SHOP", function(b) -- license plate bolted across the top
			restyle(b, 10, C(24, 34, 52), 3, Enum.Font.GothamBlack, 1)
			shape(b, 0.62, 0.30, 0.19, 0.04, C(246, 248, 240), 0.12, 0, 0.25)
			shape(b, 0.62, 0.09, 0.19, 0.04, C(52, 110, 190), 0.1, 0, 0.4)
			shape(b, 0.045, 0.11, 0.22, 0.20, C(120, 130, 145), 0)
			shape(b, 0.045, 0.11, 0.735, 0.20, C(120, 130, 145), 0)
		end },
		{ "SOUND", function(b) -- speaker cone + sound arcs on the right
			restyle(b, 18, C(24, 34, 52), 2.5, Enum.Font.GothamBold, 0)
			shape(b, 0.10, 0.34, 0.80, 0.33, C(240, 244, 250), 0.15, 0, 0.2)
			shape(b, 0.13, 0.52, 0.845, 0.24, C(240, 244, 250), 0.3, 45, 0.2)
			shape(b, 0.05, 0.30, 0.93, 0.35, C(190, 230, 255), 0.45)
		end },
		{ "SETTINGS", function(b) -- gear peeking from the top-right
			restyle(b, 12, C(24, 34, 52), 3, Enum.Font.GothamBold, 0)
			for k = 0, 5 do
				local a = k * math.pi / 3
				shape(b, 0.07, 0.20, 0.855 + math.cos(a) * 0.075, 0.16 + math.sin(a) * 0.20,
					C(210, 220, 232), 0.18, math.deg(a), 0.3)
			end
			shape(b, 0.17, 0.42, 0.805, 0.06, C(226, 234, 244), 0.12)
			shape(b, 0.07, 0.17, 0.855, 0.185, C(70, 90, 120), 0.1)
		end },
		{ "WORK", function(b) -- foam gauge ring + bubbles (big round verb)
			restyle(b, 30, C(24, 34, 52), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.72, 0.72, 0.14, 0.30, C(190, 235, 255), 0.72)
			shape(b, 0.56, 0.56, 0.22, 0.38, C(120, 200, 240), 0.78)
			shape(b, 0.16, 0.16, 0.10, 0.06, C(240, 252, 255), 0.3)
			shape(b, 0.11, 0.11, 0.26, 0.03, C(220, 248, 255), 0.4)
			shape(b, 0.08, 0.08, 0.76, 0.10, C(240, 252, 255), 0.35)
		end },
		{ "CREW", function(b) -- two crew heads along the bottom edge
			restyle(b, 20, C(24, 34, 52), 3, Enum.Font.GothamBlack, -0.7)
			shape(b, 0.13, 0.52, 0.04, 0.52, C(255, 205, 160), 0.15)
			shape(b, 0.17, 0.30, 0.02, 0.84, C(52, 110, 190), 0.15, 0, 0.4)
			shape(b, 0.13, 0.52, 0.83, 0.52, C(198, 140, 95), 0.15)
			shape(b, 0.17, 0.30, 0.81, 0.84, C(76, 148, 104), 0.15, 0, 0.4)
		end },
		{ "TROPHIES", function(b) -- gold cup, stem and base top-centre
			restyle(b, 16, C(90, 64, 16), 3, Enum.Font.GothamBlack, 0.7)
			shape(b, 0.22, 0.34, 0.39, 0.02, C(255, 210, 80), 0.12, 0, 0.3)
			shape(b, 0.06, 0.20, 0.47, 0.34, C(230, 180, 60), 0.12, 0, 0.3)
			shape(b, 0.20, 0.10, 0.40, 0.52, C(200, 150, 44), 0.12, 0, 0.4)
			shape(b, 0.05, 0.12, 0.43, 0.06, C(255, 246, 210), 0.3) -- gloss on the cup
		end },
		{ "PRESTIGE", function(b) -- starburst of gold dots, top-right
			restyle(b, 22, C(70, 40, 110), 3.5, Enum.Font.GothamBlack, 1.2)
			for k = 0, 7 do
				local a = k * math.pi / 4
				shape(b, 0.045, 0.13, 0.865 + math.cos(a) * 0.07, 0.20 + math.sin(a) * 0.22,
					C(255, 222, 130), 0.2)
			end
			shape(b, 0.09, 0.26, 0.845, 0.13, C(255, 240, 190), 0.1)
		end },
		{ "EXIT", function(b) -- open door frame on the right
			restyle(b, 10, C(60, 24, 20), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.05, 0.78, 0.86, 0.11, C(255, 240, 230), 0.25, 0, 0.3)
			shape(b, 0.16, 0.09, 0.80, 0.11, C(255, 240, 230), 0.25, 0, 0.4)
			shape(b, 0.16, 0.09, 0.80, 0.80, C(255, 240, 230), 0.25, 0, 0.4)
			shape(b, 0.04, 0.10, 0.83, 0.45, C(255, 210, 120), 0.1)
		end },
		{ "GAS", function(b) -- pedal ridges across the bottom
			restyle(b, 30, C(20, 40, 28), 3.5, Enum.Font.GothamBlack, 0)
			for k = 0, 3 do shape(b, 0.09, 0.30, 0.16 + k * 0.19, 0.68, C(220, 245, 228), 0.35, 0, 0.35) end
		end },
		{ "BRAKE", function(b) -- brake disc + caliper, left
			restyle(b, 30, C(60, 24, 20), 3.5, Enum.Font.GothamBlack, 0)
			shape(b, 0.34, 0.34, 0.04, 0.04, C(205, 212, 222), 0.18)
			shape(b, 0.16, 0.16, 0.13, 0.13, C(90, 100, 118), 0.15)
			shape(b, 0.12, 0.22, 0.28, 0.06, C(230, 70, 55), 0.1, 0, 0.3)
		end },
		{ "HOW TO PLAY", function(b) -- road dashes along the bottom
			restyle(b, 16, C(24, 34, 52), 3, Enum.Font.GothamBlack, 0)
			for k = 0, 3 do shape(b, 0.14, 0.09, 0.08 + k * 0.24, 0.86, C(255, 240, 190), 0.25, 0, 0.45) end
		end },
		{ "GOT IT", function(b) -- big check mark, right
			restyle(b, 16, C(20, 50, 32), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.16, 0.13, 0.74, 0.52, C(240, 255, 244), 0.12, 40, 0.4)
			shape(b, 0.26, 0.13, 0.80, 0.34, C(240, 255, 244), 0.12, -48, 0.4)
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
-- talk / trail + Car game icons, over each button's own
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
	local GAME = { "UI_CarWheelIcon", "UI_WheelIcon", "UI_CarIcon" }
	local GAME2 = { "UI_LicensePlateIcon", "UI_CarIcon", "UI_ShopAwningIcon" }
	-- ordered: first match wins. side = where that button's drawn art lives.
	local RULES = {
		{ "TAKE A JOB", GAME, "right" }, { "TAKE JOB", GAME, "right" },
		{ "SHOP", GAME2, "left" }, { "WORK", GAME, "left" },
		{ "FINISH", GAME, "right" },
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
					and UDim2.new(1, -612, 0, 212) or UDim2.new(1, -306, 0, 212)
			end
		end
	end)
	print("[MuseIcons] Car icon slots wired (drawn fallback until MuseTextures IDs land)")
end)()

----------------------------------------------------------------------
-- Crew B procedural surface textures (Bobby: "better textures";
-- Car was the last sibling with NO surface-texture system, ported
-- from Logging DEEP-H + unique "carbon" weave pattern),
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
		elseif kind == "carbon" then -- Crew B: carbon-fibre 2x2 weave
			local cx, cy = math.floor(u * 3), math.floor(v * 3)
			local over = (cx + cy) % 2 == 0
			local fx, fy = (u * 3) % 1, (v * 3) % 1
			local sheen = over and (0.55 + fx * 0.85) or (0.55 + fy * 0.85)
			return sheen, over and fx > 0.82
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

----------------------------------------------------------------------
-- Crew B unique UI motif: shine-star chip. Shaped icon chip, bottom-left,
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
	chip.BackgroundColor3 = Color3.fromRGB(30, 44, 72); chip.BorderSizePixel = 0
	chip.Active = false; chip.Parent = gui
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 14); corner.Parent = chip
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(75, 223, 235); stroke.Thickness = 3; stroke.Parent = chip
	local function F(x, y, w, h, rot, r, g, b)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.new(0, x, 0, y); f.Size = UDim2.new(0, w, 0, h)
		f.Rotation = rot or 0; f.BackgroundColor3 = Color3.fromRGB(r, g, b)
		f.BorderSizePixel = 0; f.Active = false; f.Parent = chip
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = f
		return f
	end

	F(26, 23, 9, 36, 0, 255, 244, 170)
	F(26, 23, 36, 9, 0, 255, 244, 170)
	F(26, 23, 13, 13, 45, 255, 255, 255)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0, 0.5); label.Position = UDim2.new(0, 52, 0.5, 0)
	label.Size = UDim2.new(0, 114, 0, 34); label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack; label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "SHINE CREW"; label.Active = false; label.Parent = chip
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
