--!nonstrict
--[[
	Pizza Shop -- CLIENT (LocalScript, StarterPlayerScripts)
	Prep-panel verb chain: dough toss timing needle -> sauce ladle drag
	spiral -> cheese scatter drag -> topping click-place -> oven pull
	timing -> box flap sequence -> serve. The big pizza canvas is a
	procedural EditableImage (dough grain, sauce strokes, cheese shreds,
	browning) with a layered-disc fallback if Mesh/Image APIs are off.
	Server grades everything; client sends toss quality, stroke points,
	placements and timings only. No external asset IDs. Sound: central
	SOUND hook table, EMPTY placeholder IDs (silent-safe); volume/mute
	persist server-side via SetSoundPrefs.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local state = nil
local remotes = nil
local showToastRef = nil
local function fire(name, ...)
	if remotes and remotes[name] then remotes[name]:FireServer(...)
	elseif showToastRef then showToastRef("Not connected to the server yet - wait a second and try again.") end
end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
-- WAVE 3 settings/accessibility (parity with Car): persisted server-side
local settings = { uiScale = 1, calm = false, contrast = false, detail = "balanced",
	icons = true, motion = false, textScale = 1, promptKey = "E" }
local applyContrast -- defined after HUD frames exist (below)
-- round8 accessibility helpers (globals: register budget)
function reducedMotion() return settings.calm or settings.motion end
function applyPromptKey()
	-- remappable prompt display: local KeyboardKeyCode on every
	-- ProximityPrompt + future ones. Server distance checks unchanged.
	local code = Enum.KeyCode[settings.promptKey] or Enum.KeyCode.E
	pcall(function()
		for _, d in ipairs(Workspace:GetDescendants()) do
			if d:IsA("ProximityPrompt") then d.KeyboardKeyCode = code end
		end
	end)
	if not R8PromptHook then
		R8PromptHook = true
		pcall(function()
			Workspace.DescendantAdded:Connect(function(d)
				if d:IsA("ProximityPrompt") then
					d.KeyboardKeyCode = Enum.KeyCode[settings.promptKey] or Enum.KeyCode.E
				end
			end)
		end)
	end
end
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
	if applyContrast then applyContrast() end
	applyPromptKey()
	if refreshControlsText then refreshControlsText() end
end
local function pushSettings() fire("SetSettings", settings) end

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

---------------------------------------------------------------- SOUND HOOKS
-- Fill IDs from the sound spec as "rbxassetid://...". EMPTY = silent-safe.
local SOUND = {
	verb_toss = "", verb_sauce = "", verb_cheese = "", verb_topping = "",
	verb_oven_in = "", verb_oven_out = "", verb_box = "", verb_serve = "",
	ui_click = "", ui_open = "", success = "", golden = "", error = "",
	ambient_hub = "", ambient_station = "",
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
			snd = Instance.new("Sound"); snd.Name = "Hook_" .. name
			snd.Parent = playerGui; soundPool[name] = snd
		end
		snd.SoundId = id
		snd.Volume = clamp(soundVolume * (volumeScale or 1), 0, 1)
		snd:Play()
	end)
end
local function playVerbSound(name)
	local now = tick()
	if lastVerbSoundAt[name] and now - lastVerbSoundAt[name] < 0.4 then return end
	lastVerbSoundAt[name] = now
	playSound(name, 0.85)
end
local function setAmbient(name)
	if ambientName == name then return end
	ambientName = name
	if ambientSound then pcall(function() ambientSound:Stop() end) end
	local id = SOUND[name]
	if not id or id == "" or soundMuted or soundVolume <= 0 then return end
	pcall(function()
		if not ambientSound then
			ambientSound = Instance.new("Sound"); ambientSound.Name = "HookAmbient"
			ambientSound.Looped = true; ambientSound.Parent = playerGui
		end
		ambientSound.SoundId = id
		ambientSound.Volume = soundVolume * 0.5
		ambientSound:Play()
	end)
end

---------------------------------------------------------------- UI HELPERS
local gui = Instance.new("ScreenGui"); gui.Name = "PizzaShopGui"
gui.ResetOnSpawn = false; gui.IgnoreGuiInset = false; gui.Parent = playerGui -- spawn-fix topbar inset
local root = Instance.new("Frame"); root.Name = "Root"; root.Size = UDim2.new(1, 0, 1, 0); root.BackgroundTransparency = 1; root.BorderSizePixel = 0; root.Parent = gui -- uiscale-fix
local uiScale = Instance.new("UIScale"); uiScale.Parent = root
gui = root
local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do o[k] = v end
	o.Parent = parent
	return o
end
local function corner(parent, r)
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r or 10); c.Parent = parent; return c
end
local function stroke(parent, color, t)
	local s = Instance.new("UIStroke"); s.Color = color; s.Thickness = t or 2; s.Parent = parent; return s
end
local INK = Color3.fromRGB(46, 34, 28)
local CREAM = Color3.fromRGB(250, 243, 228)
local RED = Color3.fromRGB(164, 52, 42)
local GREEN = Color3.fromRGB(74, 116, 66)
local function glossify(obj, _unused)
	-- CHEESE GLOSS, unique per button/panel (no uniform overlay/stripe):
	-- melted-cheese drip arc + bubbles seeded by label/name; inset
	-- ellipses/circles only, nothing square past a pill/circle edge.
	pcall(function()
		obj.ClipsDescendants = true; obj.BorderSizePixel = 0
		local key = (obj:IsA("TextButton") and obj.Text or obj.Name or "") .. tostring(obj.Size)
		local seed = 13
		for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
		local CHEESE = { Color3.fromRGB(255, 224, 130), Color3.fromRGB(255, 200, 80),
			Color3.fromRGB(255, 240, 190), Color3.fromRGB(255, 170, 90) }
		local drip = make("Frame", { Name = "CheeseDrip",
			Size = UDim2.new(0.22 + (seed % 24) / 100, 0, 0, 7 + seed % 5),
			Position = UDim2.new(0.06 + (seed % 34) / 100, 0, 0, 3 + seed % 4),
			Rotation = -9 + seed % 19, BackgroundColor3 = CHEESE[seed % #CHEESE + 1],
			BackgroundTransparency = 0.45, BorderSizePixel = 0, Active = false,
			ZIndex = (obj.ZIndex or 1) + 1 }, obj)
		corner(drip, 99)
		for i = 1, 3 do
			local k = seed + i * 149
			local bub = make("Frame", { Name = "CheeseBubble" .. i,
				Size = UDim2.fromOffset(6 + k % 9, 6 + k % 9),
				Position = UDim2.new(0.08 + (k % 76) / 100, 0, 0, 3 + k % 9),
				BackgroundColor3 = CHEESE[k % #CHEESE + 1],
				BackgroundTransparency = 0.38 + (k % 3) * 0.12,
				BorderSizePixel = 0, Active = false, ZIndex = (obj.ZIndex or 1) + 1 }, obj)
			corner(bub, 99)
		end
	end)
	return obj
end

local function label(parent, text, size, pos, fontSize, color, align)
	local l = make("TextLabel", { Text = text, Size = size, Position = pos,
		BackgroundTransparency = 1, BorderSizePixel = 0, TextColor3 = color or INK, Font = Enum.Font.GothamBlack,
		TextSize = fontSize or 16, TextXAlignment = align or Enum.TextXAlignment.Left,
		TextWrapped = true }, parent)
	l.TextStrokeColor3 = INK; l.TextStrokeTransparency = 0.55 -- bold outlined text
	return l
end
-- detailed drawn icons (shaded, outlined): coin stack / star / pizza
local function drawIcon(parent, kind, x, y, size)
	local box = make("Frame", { Size = UDim2.new(0, size, 0, size), Position = UDim2.new(0, x, 0, y),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 12 }, parent)
	local function sh(sx, sy, px, py, col, r)
		local f = make("Frame", { Size = UDim2.new(sx, 0, sy, 0), Position = UDim2.new(px, 0, py, 0),
			BackgroundColor3 = col, BorderSizePixel = 0, ZIndex = 13 }, box)
		corner(f, r or 6); stroke(f, INK, 1.6)
		return f
	end
	if kind == "coins" then
		for i = 0, 2 do
			sh(0.80, 0.30, 0.10, 0.58 - i * 0.19, Color3.fromRGB(214,150,32), 99)
			sh(0.80, 0.24, 0.10, 0.52 - i * 0.19, Color3.fromRGB(255,205,64), 99)
			sh(0.58, 0.14, 0.21, 0.56 - i * 0.19, Color3.fromRGB(255,232,140), 99)
		end
		local t = label(box, "$", UDim2.new(0.8, 0, 0.55, 0), UDim2.new(0.1, 0, -0.04, 0), 18,
			Color3.fromRGB(160,100,20), Enum.TextXAlignment.Center)
		t.ZIndex = 14
		sh(0.16, 0.10, 0.26, 0.14, Color3.fromRGB(255,255,255), 99)
	elseif kind == "star" then
		local t = label(box, "★", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, -0.08, 0), size,
			Color3.fromRGB(255,205,64), Enum.TextXAlignment.Center)
		t.ZIndex = 14; t.TextStrokeTransparency = 0.1
		sh(0.18, 0.12, 0.30, 0.18, Color3.fromRGB(255,255,255), 99)
	elseif kind == "pizza" then
		sh(0.92, 0.92, 0.04, 0.04, Color3.fromRGB(214,150,80), 99)
		sh(0.78, 0.78, 0.11, 0.11, Color3.fromRGB(250,205,92), 99)
		for k = 0, 4 do
			local a = k * 1.26
			sh(0.20, 0.20, 0.40 + math.cos(a) * 0.24, 0.40 + math.sin(a) * 0.24,
				Color3.fromRGB(186,48,40), 99)
		end
		sh(0.22, 0.12, 0.22, 0.18, Color3.fromRGB(255,255,255), 99)
	end
	return box
end
-- BESPOKE BUTTON ART (Bobby: "dont just make something that has an
-- icon and then text, then lay the gloss. Make them all unique."):
-- every button family gets its own themed silhouette/composition,
-- layout (art left/right/top/bottom), typography and tilt. Gloss is
-- part of the artwork (wet paint, cheese, sparkle, snow, leaf
-- shine), never a uniform overlay. Shapes are inset ellipses/rounded
-- forms only -- no square outlines past pill/circle edges.
local function buttonArt(b, label, z)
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
	local CRUST = Color3.fromRGB(232, 178, 105)
	local CHEESE = Color3.fromRGB(255, 205, 85)
	local PEP = Color3.fromRGB(190, 55, 45)
	if has("TAKE") or has("SHIFT") or has("JOBS") then
		-- whole pizza filling the left end, label flows right of it
		sh(4, 3, 42, 42, CRUST, 0.03); sh(8, 7, 34, 34, CHEESE, 0.03)
		sh(14, 12, 11, 11, PEP, 0.03); sh(27, 20, 11, 11, PEP, 0.03); sh(15, 27, 10, 10, PEP, 0.03)
		sh(24, 10, 7, 7, Color3.fromRGB(80, 170, 80), 0.1); sh(11, 20, 12, 6, Color3.fromRGB(255, 255, 255), 0.55, -18)
		pad(54); b.Font = Enum.Font.FredokaOne; b.Rotation = -1
	elseif has("UPGRADE") or has("SHOP") or has("BUY") then
		-- brick oven arch at the right, fire inside
		shr(5, 5, 40, 38, Color3.fromRGB(165, 85, 60), 0.05, 0, 16)
		shr(12, 15, 26, 28, Color3.fromRGB(60, 35, 28), 0.05, 0, 12)
		shr(18, 26, 14, 14, Color3.fromRGB(255, 140, 40), 0.1, 20)
		shr(22, 20, 8, 12, Color3.fromRGB(255, 210, 80), 0.1, -15)
		b.Font = Enum.Font.Bangers; b.Rotation = 1
	elseif has("HOW") then
		-- menu card with ruled lines
		sh(7, 6, 32, 36, Color3.fromRGB(255, 248, 230), 0.03, -3, 5)
		sh(11, 11, 24, 6, PEP, 0.1, -3, 3)
		for i = 0, 2 do sh(11, 21 + i * 7, 22 - i * 4, 3, Color3.fromRGB(120, 100, 80), 0.3, -3, 2) end
		pad(48); b.Font = Enum.Font.FredokaOne
	elseif has("FINISH") or has("COLLECT") or has("SERVE") or has("BOX") then
		-- pizza box along the bottom, steam curls above it
		shb(6, 2, 64, 16, Color3.fromRGB(240, 220, 190), 0.06, 0, 4)
		shb(6, 15, 64, 5, PEP, 0.15, 0, 2)
		sh(16, 4, 8, 16, Color3.fromRGB(255, 255, 255), 0.55, 18)
		sh(34, 2, 8, 18, Color3.fromRGB(255, 255, 255), 0.6, -14)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("TOSS") then
		-- spinning dough disc top-centre with motion arcs
		sh(44, 2, 52, 18, Color3.fromRGB(250, 238, 210), 0.06, -4)
		sh(34, 8, 26, 7, Color3.fromRGB(255, 255, 255), 0.5, -16)
		shr(30, 10, 26, 7, Color3.fromRGB(255, 255, 255), 0.5, 16)
		b.Font = Enum.Font.LuckiestGuy; b.Rotation = -1
	elseif has("WORKER") or has("CREW") or has("HIRE") or has("CO-OP") or has("COOP") then
		-- chef hats bobbing along the top
		for i = 0, 2 do
			local x = 8 + i * 34
			sh(x, 4, 26, 15, Color3.fromRGB(255, 255, 255), 0.06)
			sh(x + 3, 15, 20, 7, Color3.fromRGB(235, 238, 245), 0.06, 0, 3)
		end
		b.Font = Enum.Font.FredokaOne
	elseif has("ROLE") or has("ASSIGN") then
		-- order ticket pinned at the left
		sh(8, 5, 30, 38, Color3.fromRGB(255, 252, 240), 0.04, 3, 4)
		sh(18, 2, 10, 10, PEP, 0.05)
		for i = 0, 3 do sh(13, 15 + i * 7, 20 - i * 3, 3, Color3.fromRGB(110, 95, 75), 0.3, 3, 2) end
		pad(46); b.Font = Enum.Font.GothamBold
	elseif has("MAP") or has("TRAIL") then
		-- delivery route: dotted path + pin
		for i = 0, 5 do sh(8 + i * 15, 34 - i * 4, 8, 8, Color3.fromRGB(255, 255, 255), 0.25) end
		shr(8, 4, 18, 18, PEP, 0.03); shr(13, 9, 8, 8, Color3.fromRGB(255, 255, 255), 0.03)
		b.Font = Enum.Font.GothamBold
	elseif has("TALK") or has("NEXT") or has("SKIP") then
		shr(5, 5, 36, 25, Color3.fromRGB(255, 248, 230), 0.05)
		shr(13, 28, 12, 10, Color3.fromRGB(255, 248, 230), 0.05, 35, 3)
		shr(25, 14, 7, 7, PEP, 0.15); shr(14, 14, 7, 7, CHEESE, 0.1)
		b.Font = Enum.Font.FredokaOne; b.Rotation = 1
	elseif has("LEAVE") or has("RETURN") or has("EXIT") then
		-- shop door at the right end
		shr(8, 4, 28, 42, Color3.fromRGB(150, 95, 60), 0.05, 0, 5)
		shr(13, 9, 18, 16, Color3.fromRGB(190, 230, 245), 0.15, 0, 4)
		shr(27, 27, 7, 7, Color3.fromRGB(255, 210, 80), 0.03)
		b.Font = Enum.Font.GothamBold
	elseif has("TROPH") then
		-- golden pizza on a trophy stem
		shr(9, 3, 30, 30, Color3.fromRGB(255, 205, 60), 0.04)
		shr(15, 9, 9, 9, PEP, 0.1); shr(26, 18, 9, 9, PEP, 0.1)
		shr(20, 32, 8, 9, Color3.fromRGB(200, 150, 50), 0.04, 0, 3)
		b.Font = Enum.Font.LuckiestGuy; b.Rotation = -1
	elseif has("SETTING") or has("SOUND") or has("SET") then
		-- oven dial at the right
		shr(7, 6, 34, 34, Color3.fromRGB(240, 235, 225), 0.06)
		shr(21, 10, 6, 16, PEP, 0.05, 35, 3)
		shr(20, 19, 8, 8, Color3.fromRGB(80, 70, 60), 0.05)
		b.Font = Enum.Font.GothamBold
	elseif has("UNDO") then
		for i = 0, 4 do sh(10 + i * 9, 26 - math.sin(i / 4 * 3.14) * 14, 8, 8, Color3.fromRGB(255, 255, 255), 0.2) end
		sh(4, 20, 14, 8, Color3.fromRGB(255, 255, 255), 0.08, 40, 3)
		pad(56); b.Font = Enum.Font.FredokaOne
	elseif has("TRASH") then
		sh(10, 14, 26, 30, Color3.fromRGB(120, 130, 140), 0.06, 0, 5)
		sh(7, 9, 32, 8, Color3.fromRGB(90, 100, 110), 0.06, 0, 4)
		pad(46); b.Font = Enum.Font.GothamBold
	elseif has("PULL") or has("DONE") then
		sh(10, 8, 16, 30, Color3.fromRGB(255, 140, 40), 0.1, 14)
		sh(20, 14, 12, 24, Color3.fromRGB(255, 210, 80), 0.1, -12)
		pad(46); b.Font = Enum.Font.LuckiestGuy
	elseif t == "X" or has("CLOSE") or has("DECLINE") or has("FIRE") then
		-- tomato splat X
		sh(7, 16, 28, 9, PEP, 0.1, 42, 4); sh(7, 16, 28, 9, PEP, 0.1, -42, 4)
		sh(15, 14, 12, 12, Color3.fromRGB(255, 110, 90), 0.15)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("ACCEPT") or has("SELECT") then
		-- basil leaf + check
		sh(6, 10, 30, 17, Color3.fromRGB(80, 190, 90), 0.08, -24)
		sh(12, 24, 16, 7, Color3.fromRGB(255, 255, 255), 0.05, 42, 3)
		sh(24, 12, 24, 7, Color3.fromRGB(255, 255, 255), 0.05, -48, 3)
		pad(54); b.Font = Enum.Font.FredokaOne
	elseif has("GOAL") then
		shr(6, 4, 36, 36, CRUST, 0.06); shr(11, 9, 26, 26, CHEESE, 0.06)
		shr(19, 17, 10, 10, PEP, 0.03)
		b.Font = Enum.Font.FredokaOne
	else
		local seed = 7
		for i = 1, #t do seed = (seed * 31 + string.byte(t, i)) % 997 end
		for i = 1, 3 do
			local k = seed + i * 149
			sh(8 + (k % 80), 4 + k % 10, 11, 11, i == 2 and Color3.fromRGB(80, 170, 80) or PEP, 0.3)
		end
	end
end
local function button(parent, text, size, pos, bg, fontSize)
	local seed = 17
	for i = 1, #(text or "") do seed = (seed * 31 + string.byte(text, i)) % 997 end
	local b = make("TextButton", { Text = text, Size = size, Position = pos, BorderSizePixel = 0,
		BackgroundColor3 = bg or RED, TextColor3 = CREAM, Font = Enum.Font.GothamBlack,
		TextSize = fontSize or 16, AutoButtonColor = true }, parent)
	corner(b, 14); stroke(b, INK, 2.5 + (seed % 3) * 0.5)
	b.TextStrokeColor3 = INK; b.TextStrokeTransparency = 0.18
	buttonArt(b, text)
	pcall(function() -- workb: outlined gradient button (playful chunky UI)
		local g = Instance.new("UIGradient")
		local c = bg or RED
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(math.min(c.R*1.35+0.08,1), math.min(c.G*1.35+0.08,1), math.min(c.B*1.35+0.08,1))),
			ColorSequenceKeypoint.new(1, Color3.new(c.R*0.72, c.G*0.72, c.B*0.72)) })
		g.Rotation = 70 + seed % 41; g.Parent = b
	end)
	return b
end
-- GENERATED IMAGE ICONS (Bobby redirect 2027-01-01: image-generator
-- icons, drawn UI is fallback only). ImageLabel wired to uploaded
-- IDs in ReplicatedStorage/MuseTextures/<UI_*Icon> (bare or _vN,
-- highest version wins, every same-name folder scanned so an empty
-- duplicate cannot shadow the real one). Visible ONLY when an ID
-- exists; with no textures the drawn button art underneath is the
-- complete UI. No ViewportFrame / generated-model dependence.
local function museIcon(parent, texName, pos, w, h, z, altName)
	local img = Instance.new("ImageLabel")
	img.Name = "MuseIcon_" .. texName
	img.Size = UDim2.fromOffset(w, h); img.Position = pos
	img.BackgroundTransparency = 1; img.BorderSizePixel = 0
	img.Active = false; img.Visible = false
	img.ScaleType = Enum.ScaleType.Fit; img.ZIndex = z or 30
	img.Parent = parent
	local uc = Instance.new("UICorner"); uc.CornerRadius = UDim.new(0.25, 0); uc.Parent = img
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
local function panel(title, w, h)
	local p = make("Frame", { Size = UDim2.new(0, w, 0, h), BorderSizePixel = 0,
		Position = UDim2.new(0.5, -w / 2, 0.5, -h / 2), BackgroundColor3 = CREAM,
		Visible = false, ZIndex = 20 }, gui)
	corner(p, 18); stroke(p, INK, 3.5); glossify(p, 0.92)
	-- workb: striped shop-awning header on every panel (tycoon shop look)
	-- CrewA UI detail: stripe color derived from the panel's own
	-- title, so each panel header reads differently.
	local seed = 0
	for i = 1, #title do seed = (seed * 31 + string.byte(title, i)) % 997 end
	local awningCols = { Color3.fromRGB(226, 56, 44), Color3.fromRGB(38, 140, 72),
		Color3.fromRGB(240, 160, 40), Color3.fromRGB(150, 90, 60),
		Color3.fromRGB(90, 60, 160), Color3.fromRGB(0, 150, 170) }
	local awningC = awningCols[seed % #awningCols + 1]
	for i = 0, 15 do
		local strip = make("Frame", { Size = UDim2.new(1/16, 0, 0, 20),
			Position = UDim2.new(i/16, 0, 0, 0), BorderSizePixel = 0, ZIndex = 21,
			BackgroundColor3 = i % 2 == 0 and awningC or Color3.fromRGB(255, 240, 214) }, p)
		local sc = Instance.new("UICorner"); sc.CornerRadius = UDim.new(0, 9); sc.Parent = strip
	end
	label(p, title, UDim2.new(1, -70, 0, 44), UDim2.new(0, 18, 0, 24), 26, RED)
	local close = button(p, "X", UDim2.new(0, 42, 0, 42), UDim2.new(1, -54, 0, 26), Color3.fromRGB(226, 56, 44), 20)
	close.MouseButton1Click:Connect(function() p.Visible = false end)
	local scroll = make("ScrollingFrame", { Size = UDim2.new(1, -28, 1, -88),
		Position = UDim2.new(0, 14, 0, 76), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y }, p)
	local layout = make("UIListLayout", { Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
	return p, scroll
end
local function clearList(scroll)
	for _, ch in ipairs(scroll:GetChildren()) do
		if not ch:IsA("UIListLayout") then ch:Destroy() end
	end
end

---------------------------------------------------------------- TOP BAR
local top = make("Frame", { Size = UDim2.new(1, -24, 0, 58), Position = UDim2.new(0, 12, 0, 64), BorderSizePixel = 0,
	BackgroundColor3 = Color3.fromRGB(196, 44, 36),
	BackgroundTransparency = 0, ZIndex = 10 }, gui) -- workb: inset pill bar, not full-width slab
corner(top, 20); stroke(top, Color3.fromRGB(255, 252, 240), 3)
pcall(function()
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 110, 72)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(196, 44, 36)) })
	g.Rotation = 90; g.Parent = top
end)
-- currency / level pills inside the bar
for _, pillDef in ipairs({ { 318, 196 }, { 532, 168 } }) do
	local pill = make("Frame", { Size = UDim2.new(0, pillDef[2], 0, 40), BorderSizePixel = 0,
		Position = UDim2.new(0, pillDef[1], 0, 9), ZIndex = 10,
		BackgroundColor3 = Color3.fromRGB(92, 28, 24), BackgroundTransparency = 0.15 }, top)
	corner(pill, 20); stroke(pill, INK, 2.5); glossify(pill)
end
glossify(top, 0.88)
drawIcon(top, "coins", 324, 11, 36)
drawIcon(top, "star", 538, 11, 36)
-- generated image icons over drawn icons (drawn = fallback)
museIcon(top, "UI_CoinStackIcon", UDim2.new(0, 323, 0, 10), 38, 38, 15, "UI_CoinIcon")
museIcon(top, "UI_PizzaIcon", UDim2.new(1, -614, 0, 10), 38, 38, 15)
museIcon(top, "UI_StarIcon", UDim2.new(0, 537, 0, 10), 38, 38, 15)
local titleLbl = label(top, "NONNA'S PIZZA", UDim2.new(0, 300, 0, 40), UDim2.new(0, 16, 0, 8), 26, CREAM)
local coinsLbl = label(top, "Coins: 0", UDim2.new(0, 150, 0, 40), UDim2.new(0, 362, 0, 10), 20, Color3.fromRGB(255, 220, 150))
local levelLbl = label(top, "Level 1", UDim2.new(0, 124, 0, 40), UDim2.new(0, 576, 0, 10), 20, CREAM)
local shiftsBtn = button(top, "TAKE A JOB", UDim2.new(0, 150, 0, 42), UDim2.new(1, -570, 0, 8), RED, 17)
shiftsBtn.Name = "ShiftsBtn"; shiftsBtn.Visible = true -- spawn-fix always-visible
local shopBtn = button(top, "UPGRADES", UDim2.new(0, 150, 0, 42), UDim2.new(1, -410, 0, 8), GREEN, 18)
local helpBtn = button(top, "HOW TO PLAY", UDim2.new(0, 150, 0, 42), UDim2.new(1, -250, 0, 8), Color3.fromRGB(120, 84, 56), 16)
local leaveBtn = button(top, "LEAVE", UDim2.new(0, 90, 0, 42), UDim2.new(1, -100, 0, 8), Color3.fromRGB(90, 90, 96), 16)
leaveBtn.Visible = false
museIcon(shiftsBtn, "UI_JobsClipboardIcon", UDim2.fromOffset(3, 2), 38, 38, 15)
museIcon(shopBtn, "UI_ShopAwningIcon", UDim2.fromOffset(3, 2), 38, 38, 15)
museIcon(helpBtn, "UI_HelpIcon", UDim2.fromOffset(3, 2), 38, 38, 15)
museIcon(leaveBtn, "UI_HubHouseIcon", UDim2.fromOffset(2, 2), 34, 34, 15)
-- ROUND 7 real crew panel (was: one button overlapping HELP, accept-
-- only, placeholder invite). Picker = server-judged candidates,
-- accept/decline + expiry, crew list, leave/cancel. Muted brown+gold.
-- Hidden when co-op flag OFF (solo unchanged). Panel is a toggle
-- modal (close X); on phone it overlays prep while open by design.
local GOLD = Color3.fromRGB(176, 140, 78)
local coopBtn = button(gui, "CO-OP", UDim2.new(0, 170, 0, 40),
	UDim2.new(1, -266, 0, 576), Color3.fromRGB(128, 96, 44), 16)
coopBtn.Name = "CoopBtn"; coopBtn.Visible = false; coopBtn.ZIndex = 18
local crewPanel = make("Frame", { Name = "CrewPanel", Size = UDim2.new(0, 280, 0, 344),
	Position = UDim2.new(0.5, -140, 0, 178), BackgroundColor3 = Color3.fromRGB(58, 40, 34),
	BackgroundTransparency = 0.04, BorderSizePixel = 0, Visible = false, ZIndex = 19 }, gui)
corner(crewPanel, 12); stroke(crewPanel, GOLD, 2)
label(crewPanel, "CO-OP - invite a partner, equal split", UDim2.new(0, 220, 0, 30),
	UDim2.new(0, 14, 0, 6), 17, Color3.fromRGB(240, 214, 160))
local crewClose = button(crewPanel, "X", UDim2.new(0, 38, 0, 32),
	UDim2.new(0, 230, 0, 6), Color3.fromRGB(90, 70, 54), 15)
crewClose.ZIndex = 20
crewClose.MouseButton1Click:Connect(function() crewPanel.Visible = false end)
local crewStatus = label(crewPanel, "", UDim2.new(0, 252, 0, 52),
	UDim2.new(0, 14, 0, 38), 13, CREAM)
crewStatus.TextYAlignment = Enum.TextYAlignment.Top
local crewRows = {}
for i = 1, 6 do
	local row = button(crewPanel, "", UDim2.new(0, 252, 0, 34),
		UDim2.new(0, 14, 0, 94 + (i - 1) * 38), Color3.fromRGB(90, 70, 54), 13)
	row.Name = "CrewCandidate" .. i; row.ZIndex = 20; row.Visible = false
	row.TextXAlignment = Enum.TextXAlignment.Left
	row.MouseButton1Click:Connect(function()
		local nm = row:GetAttribute("PlayerName")
		if nm then fire("CoopInvite", nm) end
	end)
	crewRows[i] = row
end
local crewAccept = button(crewPanel, "ACCEPT", UDim2.new(0, 122, 0, 40),
	UDim2.new(0, 14, 0, 296), GREEN, 15)
crewAccept.Name = "CrewAccept"; crewAccept.ZIndex = 20; crewAccept.Visible = false
crewAccept.MouseButton1Click:Connect(function()
	crewPanel.Visible = false; fire("CoopRespond", true)
end)
local crewDecline = button(crewPanel, "DECLINE", UDim2.new(0, 122, 0, 40),
	UDim2.new(0, 144, 0, 296), Color3.fromRGB(150, 62, 54), 15)
crewDecline.Name = "CrewDecline"; crewDecline.ZIndex = 20; crewDecline.Visible = false
crewDecline.MouseButton1Click:Connect(function()
	crewPanel.Visible = false; fire("CoopRespond", false)
end)
local crewLeave = button(crewPanel, "LEAVE CREW", UDim2.new(0, 252, 0, 40),
	UDim2.new(0, 14, 0, 296), Color3.fromRGB(90, 70, 54), 15)
crewLeave.Name = "CrewLeave"; crewLeave.ZIndex = 20; crewLeave.Visible = false
crewLeave.MouseButton1Click:Connect(function() fire("CoopLeave") end)
coopBtn.MouseButton1Click:Connect(function()
	local open = not crewPanel.Visible
	if settings._closeModals then settings._closeModals() end -- one modal
	crewPanel.Visible = open
end)
local lastPendingFrom = nil
local function updateCrewPanel(coop)
	local on = type(coop) == "table" and coop.enabled == true
	local relevant = on and (state.station ~= nil or coop.pendingInvite ~= nil
		or coop.outgoingInvite ~= nil or (coop.crew or 0) > 1)
	coopBtn.Visible = relevant
	if not relevant then
		crewPanel.Visible = false; lastPendingFrom = nil; return
	end
	if coop.pendingInvite then
		coopBtn.Text = "CO-OP INVITE!"
		if lastPendingFrom ~= coop.pendingInvite.from then
			lastPendingFrom = coop.pendingInvite.from
			if settings._closeModals then settings._closeModals() end -- one modal: invite never stacks
			crewPanel.Visible = true
		end
	elseif (coop.crew or 0) > 1 then
		coopBtn.Text = "CO-OP " .. coop.crew .. "/" .. (coop.maxCrew or 2)
		lastPendingFrom = nil
	elseif coop.outgoingInvite then
		coopBtn.Text = "CO-OP - INVITED"; lastPendingFrom = nil
	else
		coopBtn.Text = "INVITE CO-OP"; lastPendingFrom = nil
	end
	if coop.pendingInvite then
		crewStatus.Text = coop.pendingInvite.from .. " invites you to cook "
			.. tostring(coop.pendingInvite.jobTitle) .. " (equal split). Expires in "
			.. tostring(coop.pendingInvite.expiresIn or 0) .. "s."
	elseif (coop.crew or 0) > 1 then
		crewStatus.Text = "Crew: " .. table.concat(coop.members or {}, " + ")
			.. "\nEqual split. Station owner finishes the shift."
	elseif coop.outgoingInvite then
		crewStatus.Text = "Invite sent to " .. coop.outgoingInvite.to
			.. " - expires in " .. tostring(coop.outgoingInvite.expiresIn or 0)
			.. "s. Cancel below to pick someone else."
	elseif coop.canInvite then
		crewStatus.Text = "Pick a hub cook to share this station (equal split). Greyed = cannot join yet; tap for why."
	else
		crewStatus.Text = "Station owner invites from the station."
	end
	local cands = (coop.canInvite and not coop.outgoingInvite
		and type(coop.candidates) == "table") and coop.candidates or {}
	for i, row in ipairs(crewRows) do
		local c = cands[i]
		if c then
			row.Visible = true
			row.Text = "  " .. tostring(c.name) .. "  Lv" .. tostring(c.level)
				.. " - " .. tostring(c.reason)
			row.BackgroundColor3 = c.eligible and GREEN or Color3.fromRGB(96, 84, 72)
			row:SetAttribute("PlayerName", tostring(c.name))
		else
			row.Visible = false; row:SetAttribute("PlayerName", nil)
		end
	end
	crewAccept.Visible = coop.pendingInvite ~= nil
	crewDecline.Visible = coop.pendingInvite ~= nil
	crewLeave.Visible = coop.pendingInvite == nil
		and (coop.outgoingInvite ~= nil or coop.canLeaveCrew == true)
	crewLeave.Text = coop.outgoingInvite and "CANCEL INVITE" or "LEAVE CREW"
end

local banner = label(gui, "START: UPGRADES Counter & Queue (350 starter coins), then tap TAKE A JOB (top) to pick a shift.", UDim2.new(0.72, 0, 0, 44), UDim2.new(0.14, 0, 0, 182), 20, RED, Enum.TextXAlignment.Center) -- CREW-A lowered for next-goal ticket
-- CREW-A next-goal HUD (always visible): order-ticket stub under the
-- top bar, perforated edge + red stamp line. Own look, not a gloss pill.
do
	local ticket = make("Frame", { Name = "NextGoalTicket", Size = UDim2.new(0, 348, 0, 46),
		Position = UDim2.new(0, 12, 0, 128), BackgroundColor3 = Color3.fromRGB(255, 250, 238),
		BorderSizePixel = 0, ZIndex = 11 }, gui)
	corner(ticket, 8); stroke(ticket, Color3.fromRGB(190, 160, 120), 2)
	for i = 0, 7 do -- perforation dots down the stub edge
		local dot = make("Frame", { Name = "TicketPerf" .. i, Size = UDim2.new(0, 5, 0, 5),
			Position = UDim2.new(0, 44, 0, 4 + i * 6), BackgroundColor3 = Color3.fromRGB(190, 160, 120),
			BorderSizePixel = 0, ZIndex = 12 }, ticket)
		corner(dot, 3)
	end
	label(ticket, "NEXT", UDim2.new(0, 40, 0, 46), UDim2.new(0, 2, 0, 0), 15, RED, Enum.TextXAlignment.Center)
	settings._nextGoal = label(ticket, "Counter & Queue 350 -- READY in UPGRADES",
		UDim2.new(0, 288, 0, 26), UDim2.new(0, 54, 0, 2), 16, INK)
	settings._nextGoal.Name = "NextGoal"
	-- CrewA UI: rotated READY stamp slapped on the ticket stub when
	-- the next upgrade is affordable (Pizza-only look).
	settings._nextGoalStamp = label(ticket, "READY!", UDim2.new(0, 92, 0, 30),
		UDim2.new(1, -98, 0, 8), 19, RED, Enum.TextXAlignment.Center)
	settings._nextGoalStamp.Name = "NextGoalStamp"
	settings._nextGoalStamp.Rotation = -11
	settings._nextGoalStamp.ZIndex = 14
	settings._nextGoalStamp.Visible = true -- starter grant: Counter ready
	local track = make("Frame", { Name = "NextGoalTrack", Size = UDim2.new(0, 288, 0, 8),
		Position = UDim2.new(0, 54, 0, 32), BackgroundColor3 = Color3.fromRGB(232, 216, 188),
		BorderSizePixel = 0, ZIndex = 12 }, ticket)
	corner(track, 4)
	settings._nextGoalFill = make("Frame", { Name = "NextGoalFill", Size = UDim2.new(0, 288, 0, 8),
		Position = UDim2.new(0, 0, 0, 0), BackgroundColor3 = GREEN, BorderSizePixel = 0, ZIndex = 13 }, track)
	corner(settings._nextGoalFill, 4)
end
banner.BackgroundColor3 = Color3.fromRGB(46, 34, 28); banner.BackgroundTransparency = 0.25; banner.Name = "Objective"
local toastLbl = make("TextLabel", { Text = "", Size = UDim2.new(0, 540, 0, 48),
	Position = UDim2.new(0.5, -270, 1, -150), BackgroundColor3 = Color3.fromRGB(46, 34, 28),
	BackgroundTransparency = 0.15, TextColor3 = CREAM, Font = Enum.Font.GothamBold,
	TextSize = 19, TextWrapped = true, Visible = false, ZIndex = 30 }, gui)
corner(toastLbl, 12)
local toastUntil = 0
local popupLbl = label(gui, "", UDim2.new(0, 520, 0, 48), UDim2.new(0.5, -260, 0.36, -24), 28, RED, Enum.TextXAlignment.Center)
popupLbl.TextStrokeTransparency = 0.3; popupLbl.ZIndex = 32
local popupUntil = 0
local function showPopup(msg, color)
	popupLbl.Text = msg
	popupLbl.TextColor3 = color or RED
	popupUntil = tick() + 1.8
end
local breakdownLbl = label(gui, "", UDim2.new(0, 520, 0, 40), UDim2.new(0.5, -260, 0.36, 26), 19,
	CREAM, Enum.TextXAlignment.Center)
breakdownLbl.BackgroundColor3 = Color3.fromRGB(46, 34, 28)
breakdownLbl.BackgroundTransparency = 0.12; breakdownLbl.ZIndex = 31; breakdownLbl.Visible = false -- interior-fix: was empty dark bar mid-screen
local breakdownUntil = 0
local function showToast(msg)
	toastLbl.Text = msg; toastLbl.Visible = true; toastUntil = tick() + 4.2
end
showToastRef = showToast
-- Controls standard (always visible): Left Mouse = core verb, hold E =
-- shift/teleport prompt, mobile tap = same buttons/prompts.
local controlsLbl = label(gui,
	"LEFT MOUSE: toss / sauce / cheese / toppings / oven    TAKE A JOB: start shift    HOLD E at prompts    Scooters are parked decoration    Tap works on mobile",
	UDim2.new(0, 760, 0, 28), UDim2.new(0.5, -380, 1, -36), 13, CREAM, Enum.TextXAlignment.Center)
function refreshControlsText()
	controlsLbl.Text = "LEFT MOUSE: toss / sauce / cheese / toppings / oven    TAKE A JOB: start shift    HOLD "
		.. settings.promptKey .. " at prompts    Scooters parked, no riding    Tap works on mobile"
end
controlsLbl.BackgroundColor3 = Color3.fromRGB(46, 34, 28)
controlsLbl.BackgroundTransparency = 0.25; controlsLbl.ZIndex = 15
trophyBtn = button(gui, "* TROPHIES", UDim2.new(0, 140, 0, 40), UDim2.new(1, -156, 1, -188),
	Color3.fromRGB(128, 96, 44), 15)
trophyBtn.Name = "TrophyBtn"; trophyBtn.ZIndex = 16
local settingsBtn = button(gui, "SETTINGS", UDim2.new(0, 140, 0, 40), UDim2.new(1, -156, 1, -140),
	Color3.fromRGB(90, 70, 54), 15)
settingsBtn.ZIndex = 16
local soundBtn = button(gui, "SOUND 80%", UDim2.new(0, 140, 0, 40), UDim2.new(1, -156, 1, -92),
	Color3.fromRGB(90, 70, 54), 15)
soundBtn.ZIndex = 16
local function refreshSoundBtn()
	soundBtn.Text = soundMuted and "SOUND OFF" or ("SOUND " .. math.floor(soundVolume * 100 + 0.5) .. "%")
end
soundBtn.MouseButton1Click:Connect(function()
	if soundMuted then soundMuted = false; soundVolume = 0.8
	elseif soundVolume > 0.6 then soundVolume = 0.5
	elseif soundVolume > 0.35 then soundVolume = 0.25
	else soundMuted = true end
	refreshSoundBtn()
	ambientName = nil
	if state then setAmbient(state.station and "ambient_station" or "ambient_hub") end
	playSound("ui_click")
	fire("SetSoundPrefs", soundVolume, soundMuted)
	showToast(soundMuted and "Sound muted (saved)." or ("Sound volume " .. math.floor(soundVolume * 100) .. "% (saved)."))
end)

applyContrast = function()
	top.BackgroundColor3 = settings.contrast and Color3.fromRGB(0, 0, 0) or Color3.fromRGB(58, 38, 30)
	top.BackgroundTransparency = settings.contrast and 0 or 0.08
	controlsLbl.BackgroundTransparency = settings.contrast and 0 or 0.25
	toastLbl.BackgroundTransparency = settings.contrast and 0 or 0.15
	banner.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	banner.BackgroundTransparency = settings.contrast and 0.3 or 1
end

---------------------------------------------------------------- QUEUE TICKETS
local queueFrame = make("Frame", { Size = UDim2.new(0, 252, 0, 430),
	Position = UDim2.new(1, -266, 0, 238), BackgroundTransparency = 1, Visible = false }, gui)
label(queueFrame, "TICKETS", UDim2.new(1, 0, 0, 30), UDim2.new(0, 4, 0, 0), 20, RED)
local ticketCards = {}
for i = 1, 4 do
	local card = make("Frame", { Size = UDim2.new(1, 0, 0, 88),
		Position = UDim2.new(0, 0, 0, 34 + (i - 1) * 96), BackgroundColor3 = CREAM }, queueFrame)
	corner(card, 10); stroke(card, Color3.fromRGB(160, 130, 96), 2)
	local name = label(card, "-", UDim2.new(1, -16, 0, 34), UDim2.new(0, 10, 0, 6), 19, INK)
	local sub = label(card, "", UDim2.new(1, -16, 0, 26), UDim2.new(0, 10, 0, 38), 14, Color3.fromRGB(120, 96, 72))
	local barBg = make("Frame", { Size = UDim2.new(1, -20, 0, 12), Position = UDim2.new(0, 10, 0, 66),
		BackgroundColor3 = Color3.fromRGB(220, 206, 184) }, card)
	corner(barBg, 6)
	local barFill = make("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = GREEN }, barBg)
	corner(barFill, 6)
	ticketCards[i] = { card = card, name = name, sub = sub, fill = barFill }
end
local progressLbl = label(gui, "", UDim2.new(0, 420, 0, 36), UDim2.new(0, 16, 0, 134), 20, CREAM)
progressLbl.BackgroundColor3 = Color3.fromRGB(46, 34, 28); progressLbl.BackgroundTransparency = 0.15
progressLbl.Visible = false -- workb: was empty dark bar at spawn until first state
local finishBtn = button(gui, "FINISH SHIFT - COLLECT PAY", UDim2.new(0, 360, 0, 52),
	UDim2.new(0.5, -180, 0, 112), GREEN, 19)
finishBtn.Visible = false

---------------------------------------------------------------- PREP PANEL + CANVAS
local prep = make("Frame", { Size = UDim2.new(0, 560, 0, 690),
	Position = UDim2.new(0, 14, 0, 176), BackgroundColor3 = Color3.fromRGB(246, 238, 222),
	Visible = false, ZIndex = 5 }, gui)
corner(prep, 18); stroke(prep, Color3.fromRGB(255, 252, 240), 3.5)
for i = 0, 13 do -- workb awning header on the verb panel
	local strip = make("Frame", { Size = UDim2.new(1/14, 0, 0, 20),
		Position = UDim2.new(i/14, 0, 0, 0), BorderSizePixel = 0, ZIndex = 21,
		BackgroundColor3 = i % 2 == 0 and Color3.fromRGB(226, 56, 44) or Color3.fromRGB(255, 240, 214) }, prep)
	local sc = Instance.new("UICorner"); sc.CornerRadius = UDim.new(0, 9); sc.Parent = strip
end
local ticketLbl = label(prep, "Ticket", UDim2.new(1, -24, 0, 40), UDim2.new(0, 14, 0, 26), 24, RED)
local stageLbl = label(prep, "", UDim2.new(1, -24, 0, 58), UDim2.new(0, 14, 0, 64), 17, INK)
-- wooden board + pizza canvas
local coverageLbl = label(prep, "", UDim2.new(1, -24, 0, 26), UDim2.new(0, 14, 0, 516), 16, GREEN,
	Enum.TextXAlignment.Center)
local board = make("Frame", { Size = UDim2.new(0, 412, 0, 412), Position = UDim2.new(0, 74, 0, 104),
	BackgroundColor3 = Color3.fromRGB(176, 138, 92) }, prep)
corner(board, 206); stroke(board, Color3.fromRGB(120, 84, 48), 4)
local canvas = make("ImageLabel", { Size = UDim2.new(0, 384, 0, 384), Position = UDim2.new(0, 14, 0, 14),
	BackgroundTransparency = 1, Image = "" }, board)
corner(canvas, 192)
-- fallback discs (shown only if EditableImage unavailable)
local fbSauce = make("Frame", { Size = UDim2.new(0, 300, 0, 300), Position = UDim2.new(0.5, -150, 0.5, -150),
	BackgroundColor3 = Color3.fromRGB(176, 52, 36), Visible = false }, canvas)
corner(fbSauce, 150)
local fbCheese = make("Frame", { Size = UDim2.new(0, 286, 0, 286), Position = UDim2.new(0.5, -143, 0.5, -143),
	BackgroundColor3 = Color3.fromRGB(240, 206, 110), Visible = false }, canvas)
corner(fbCheese, 143)
local topLayer = make("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 }, canvas)
local brownOverlay = make("Frame", { Size = UDim2.new(1, 0, 1, 0),
	BackgroundColor3 = Color3.fromRGB(160, 96, 40), BackgroundTransparency = 1 }, canvas)
corner(brownOverlay, 192)

-- EditableImage painting (procedural pizza: grain, sauce, shreds)
local IMG = 256
local editImg, imgBuf = nil, nil
local function bufSet(x, y, r, g, b, a)
	if x < 0 or y < 0 or x >= IMG or y >= IMG then return end
	local i = (y * IMG + x) * 4
	buffer.writeu8(imgBuf, i, r); buffer.writeu8(imgBuf, i + 1, g)
	buffer.writeu8(imgBuf, i + 2, b); buffer.writeu8(imgBuf, i + 3, a)
end
local function flushImg()
	if editImg then
		pcall(function() editImg:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(IMG, IMG), imgBuf) end)
	end
end
local paintRng = Random.new(12345)
local function paintBase(bakeFrac)
	if not editImg then return end
	local cx, cy, R = IMG / 2, IMG / 2, IMG / 2 - 4
	for y = 0, IMG - 1 do for x = 0, IMG - 1 do
		local dx, dy = x - cx, y - cy
		local rr = math.sqrt(dx * dx + dy * dy) / R
		if rr > 1 then
			bufSet(x, y, 0, 0, 0, 0)
		else
			local n = math.sin(x * 0.55) * math.sin(y * 0.5) * 8 + paintRng:NextNumber(-9, 9)
			local brown = clamp(bakeFrac or 0, 0, 1.4)
			local r, g, b
			if rr > 0.86 then -- crust rim, browns first, leopard spots
				local spot = math.sin(x * 0.9 + y * 1.7) > 0.82 and -46 or 0
				r = 232 - brown * 66 + n + spot; g = 196 - brown * 82 + n + spot; b = 140 - brown * 76 + n
			else
				r = 240 - brown * 40 + n; g = 220 - brown * 58 + n; b = 176 - brown * 62 + n
			end
			bufSet(x, y, clamp(math.floor(r), 0, 255), clamp(math.floor(g), 0, 255), clamp(math.floor(b), 0, 255), 255)
		end
	end end
	flushImg()
end
local function paintDisc(u, v, radius, col, alpha, shred)
	if not editImg then return end
	local cx, cy = (u * 0.5 + 0.5) * IMG, (v * 0.5 + 0.5) * IMG
	local rp = radius * IMG / 2
	local r0, g0, b0 = math.floor(col.R * 255), math.floor(col.G * 255), math.floor(col.B * 255)
	for y = math.floor(cy - rp), math.ceil(cy + rp) do
		for x = math.floor(cx - rp), math.ceil(cx + rp) do
			local dx, dy = x - cx, y - cy
			local d = math.sqrt(dx * dx + dy * dy)
			if d <= rp then
				local edge = clamp(1 - (d / rp - 0.72) / 0.28, 0, 1) -- soft ladle edge, crisp line
				if shred and paintRng:NextNumber() < 0.45 then
					-- cheese shred gaps: skip, leaving sauce showing through
				else
					local n = paintRng:NextNumber(-14, 14)
					bufSet(x, y, clamp(r0 + n, 0, 255), clamp(g0 + n, 0, 255), clamp(b0 + n, 0, 255),
						math.floor(alpha * (0.35 + 0.65 * edge)))
				end
			end
		end
	end
	flushImg()
end
pcall(function()
	local AssetService = game:GetService("AssetService")
	editImg = AssetService:CreateEditableImage({ Size = Vector2.new(IMG, IMG) })
	imgBuf = buffer.create(IMG * IMG * 4)
	canvas.ImageContent = Content.fromObject(editImg)
	paintBase(0)
end)
local imgOk = editImg ~= nil

-- stage controls
local controls = make("Frame", { Size = UDim2.new(1, -24, 0, 150), Position = UDim2.new(0, 12, 1, -160),
	BackgroundTransparency = 1 }, prep)
local needleBg = make("Frame", { Size = UDim2.new(1, -20, 0, 30), Position = UDim2.new(0, 10, 0, 4),
	BackgroundColor3 = Color3.fromRGB(220, 206, 184), Visible = false }, controls)
corner(needleBg, 8)
local sweetZone = make("Frame", { Size = UDim2.new(0.22, 0, 1, 0), Position = UDim2.new(0.39, 0, 0, 0),
	BackgroundColor3 = GREEN, BackgroundTransparency = 0.25 }, needleBg)
corner(sweetZone, 8)
label(sweetZone, "SWEET", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), 13, CREAM,
	Enum.TextXAlignment.Center) -- round8: zone reads without colour
local needle = make("Frame", { Size = UDim2.new(0, 8, 1, 6), Position = UDim2.new(0, 0, 0, -3),
	BackgroundColor3 = RED }, needleBg)
corner(needle, 4)
local tossBtn = button(controls, "TOSS! (3 tosses)", UDim2.new(0, 250, 0, 54), UDim2.new(0.5, -125, 0, 48), RED, 21)
local doneBtn = button(controls, "DONE", UDim2.new(0, 280, 0, 54), UDim2.new(0.5, -140, 0, 48), GREEN, 20)
local undoBtn = button(controls, "UNDO PIECE", UDim2.new(0, 160, 0, 44), UDim2.new(0, 10, 0, 104), Color3.fromRGB(120, 84, 56), 15)
local trashBtn = button(controls, "TRASH BASE", UDim2.new(0, 160, 0, 44), UDim2.new(1, -170, 0, 104), Color3.fromRGB(90, 90, 96), 15)
local palette = make("Frame", { Size = UDim2.new(1, -20, 0, 46), Position = UDim2.new(0, 10, 0, 0),
	BackgroundTransparency = 1, Visible = false }, controls)
local TOP_COLORS = {
	pepperoni = Color3.fromRGB(150, 44, 38), basil = Color3.fromRGB(52, 110, 52),
	tomato = Color3.fromRGB(196, 62, 44), mushroom = Color3.fromRGB(196, 172, 140),
	pepper = Color3.fromRGB(58, 138, 66), onion = Color3.fromRGB(222, 206, 226),
	sausage = Color3.fromRGB(122, 78, 52), bacon = Color3.fromRGB(166, 84, 62),
	ham = Color3.fromRGB(214, 138, 140), pineapple = Color3.fromRGB(232, 190, 72),
	chicken = Color3.fromRGB(216, 184, 138), olive = Color3.fromRGB(52, 56, 44),
}
-- round8 shape glyph per topping (palette + pizza pieces)
TOP_SHAPE = { pepperoni = "o", basil = "*", tomato = "@", mushroom = "+",
	pepper = "~", onion = "=", sausage = "#", bacon = "-", ham = "%",
	pineapple = "!", chicken = "v", olive = "x" }
local selectedTopping = nil
local paletteBtns = {}

---------------------------------------------------------------- OVEN + PASS
local ovenPanel = make("Frame", { Size = UDim2.new(0, 340, 0, 300),
	Position = UDim2.new(1, -620, 0, 108), BackgroundColor3 = Color3.fromRGB(58, 40, 34),
	Visible = false }, gui)
corner(ovenPanel, 16); stroke(ovenPanel, Color3.fromRGB(30, 22, 18), 3)
label(ovenPanel, "BRICK OVEN", UDim2.new(1, -20, 0, 38), UDim2.new(0, 14, 0, 8), 23, Color3.fromRGB(255, 214, 160))
local ovenSlotsUi = {}
for slot = 1, 2 do
	local y = 52 + (slot - 1) * 118
	local card = make("Frame", { Size = UDim2.new(1, -24, 0, 108), Position = UDim2.new(0, 12, 0, y),
		BackgroundColor3 = Color3.fromRGB(38, 28, 24) }, ovenPanel)
	corner(card, 12)
	local name = label(card, "Slot " .. slot .. ": empty", UDim2.new(1, -16, 0, 32), UDim2.new(0, 10, 0, 6), 17, CREAM)
	local stage = label(card, "", UDim2.new(1, -16, 0, 24), UDim2.new(0, 10, 0, 84), 15,
		Color3.fromRGB(255, 214, 160), Enum.TextXAlignment.Center)
	local barBg = make("Frame", { Size = UDim2.new(1, -20, 0, 18), Position = UDim2.new(0, 10, 0, 36),
		BackgroundColor3 = Color3.fromRGB(90, 70, 58) }, card)
	corner(barBg, 8)
	-- golden zone marker ~62%-78% of bar (bar maps 0..1.5 bake frac)
	local golden = make("Frame", { Size = UDim2.new(0.13, 0, 1, 0), Position = UDim2.new(0.60, 0, 0, 0),
		BackgroundColor3 = Color3.fromRGB(255, 200, 80), BackgroundTransparency = 0.2 }, barBg)
	label(golden, "*", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), 14, INK,
		Enum.TextXAlignment.Center) -- round8 golden-zone star marker
	local fill = make("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Color3.fromRGB(214, 132, 74) }, barBg) -- round7 muted
	corner(fill, 8)
	local pull = button(card, "PULL IT!", UDim2.new(0, 170, 0, 30), UDim2.new(0.5, -85, 0, 56), RED, 16)
	pull.MouseButton1Click:Connect(function() fire("PizzaAction", "ovenPull", { slot = slot }) end)
	ovenSlotsUi[slot] = { card = card, name = name, fill = fill, pull = pull, stage = stage, golden = golden }
end
local passPanel = make("Frame", { Size = UDim2.new(0, 340, 0, 252),
	Position = UDim2.new(1, -620, 0, 420), BackgroundColor3 = CREAM, Visible = false }, gui)
corner(passPanel, 16); stroke(passPanel, Color3.fromRGB(120, 84, 56), 3)
label(passPanel, "PASS - BOX & SERVE", UDim2.new(1, -20, 0, 38), UDim2.new(0, 14, 0, 8), 21, RED)
local passList = make("Frame", { Size = UDim2.new(1, -24, 1, -56), Position = UDim2.new(0, 12, 0, 50),
	BackgroundTransparency = 1 }, passPanel)
-- box flap sequence overlay
local flapPanel = make("Frame", { Size = UDim2.new(0, 420, 0, 300),
	Position = UDim2.new(0.5, -210, 0.5, -150), BackgroundColor3 = CREAM, Visible = false, ZIndex = 40 }, gui)
corner(flapPanel, 16); stroke(flapPanel, Color3.fromRGB(120, 84, 56), 3)
label(flapPanel, "FOLD THE BOX - tap the >> flap next!", UDim2.new(1, -20, 0, 44), UDim2.new(0, 12, 0, 10), 20, RED, Enum.TextXAlignment.Center)
local flapBtns = {}
local flapState = nil
FLAP_NAMES = { "1 LEFT", "2 TOP", "3 RIGHT", "4 BOTTOM" }
for i, nm in ipairs(FLAP_NAMES) do
	local pos = { UDim2.new(0, 26, 0.5, -38), UDim2.new(0.5, -62, 0, 62),
		UDim2.new(1, -150, 0.5, -38), UDim2.new(0.5, -62, 1, -92) }
	local b = button(flapPanel, nm, UDim2.new(0, 124, 0, 64), pos[i], Color3.fromRGB(206, 176, 138), 18)
	b.TextColor3 = INK; b.ZIndex = 41
	flapBtns[i] = b
	b.MouseButton1Click:Connect(function()
		if not flapState then return end
		if flapState.order[flapState.step] == i then
			playVerbSound("verb_box")
			b.BackgroundColor3 = GREEN; b.TextColor3 = CREAM
			b.Text = "DONE " .. FLAP_NAMES[i]
			flapState.step += 1
			if flapState.step > 4 then
				local elapsed = tick() - flapState.started
				local q = clamp(1.15 - elapsed / 9 - flapState.mistakes * 0.18, 0.15, 1)
				fire("PizzaAction", "box", { index = flapState.index, quality = q })
				flapPanel.Visible = false; flapState = nil
			else
				local nxt = flapBtns[flapState.order[flapState.step]]
				nxt.BackgroundColor3 = Color3.fromRGB(255, 214, 120)
				nxt.Text = ">> " .. FLAP_NAMES[flapState.order[flapState.step]]
			end
		else
			flapState.mistakes += 1
			playSound("error", 0.6)
			b.BackgroundColor3 = RED
		end
	end)
end
local function startBoxing(index)
	local order = { 1, 2, 3, 4 }
	for i = 4, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
	flapState = { index = index, order = order, step = 1, mistakes = 0, started = tick() }
	for i, b in ipairs(flapBtns) do
		b.BackgroundColor3 = Color3.fromRGB(206, 176, 138); b.TextColor3 = INK
		b.Text = FLAP_NAMES[i]
	end
	flapBtns[order[1]].BackgroundColor3 = Color3.fromRGB(255, 214, 120)
	flapBtns[order[1]].Text = ">> " .. FLAP_NAMES[order[1]]
	flapPanel.Visible = true
end

---------------------------------------------------------------- INTERACTION
local localStage = nil       -- stage the canvas is currently showing
local localOrder = nil
local strokePoints = {}      -- flat u,v list for sauce/cheese
local drawing = false
local lastPoint = nil
local tossCount, tossQuality, tossBad = 0, 0, 0
local doToss
local needleT = 0
local function prepPizza()
	return state and state.station and state.station.prep or nil
end
local addToppingVisual
local coopCanvas, repaintCoopCanvas -- forward (round5 co-op)
local function resetCanvasFor(p)
	strokePoints = {}; drawing = false; lastPoint = nil
	tossCount, tossQuality, tossBad = 0, 0, 0
	for _, ch in ipairs(topLayer:GetChildren()) do ch:Destroy() end
	brownOverlay.BackgroundTransparency = 1
	fbSauce.Visible = false; fbCheese.Visible = false
	if imgOk then paintBase(0) end
	canvas.Size = UDim2.new(0, 300, 0, 300); canvas.Position = UDim2.new(0, 56, 0, 56)
	if p and p.stage ~= "dough" then
		canvas.Size = UDim2.new(0, 384, 0, 384); canvas.Position = UDim2.new(0, 14, 0, 14)
		if coopCanvas and (coopCanvas.saucePoints or coopCanvas.cheesePoints)
			and state and type(state.coop) == "table" and state.coop.enabled then
			repaintCoopCanvas() -- exact shared canvas, not procedural approx
			return
		end
		-- repaint approximate sauce/cheese if resuming mid-pizza
		if imgOk and (p.sauceCov or 0) > 0 then
			for i = 1, 90 do
				local a, rr = i * 2.4, math.sqrt(i / 90) * 0.82
				paintDisc(math.cos(a) * rr, math.sin(a) * rr, 0.17, Color3.fromRGB(176, 52, 36), 235, false)
			end
		end
		if imgOk and (p.cheeseCov or 0) > 0 then
			for i = 1, 110 do
				local a, rr = i * 2.7, math.sqrt(i / 110) * 0.8
				paintDisc(math.cos(a) * rr, math.sin(a) * rr, 0.13, Color3.fromRGB(240, 206, 110), 235, true)
			end
		end
		if not imgOk then
			fbSauce.Visible = (p.sauceCov or 0) > 0
			fbCheese.Visible = (p.cheeseCov or 0) > 0
		end
		for _, t in ipairs(p.placed or {}) do addToppingVisual(t.type, t.u, t.v) end
	end
end
addToppingVisual = function(t, u, v)
	local size = t == "pepperoni" and 44 or t == "olive" and 26 or 36
	local f = make("Frame", { Size = UDim2.new(0, size, 0, size * 0.88),
		Position = UDim2.new(0.5 + u * 0.44, -size / 2, 0.5 + v * 0.44, -size / 2),
		BackgroundColor3 = TOP_COLORS[t] or RED, Rotation = math.random(-24, 24) }, topLayer)
	corner(f, size / 2); stroke(f, Color3.fromRGB(90, 50, 36), 1)
	if t == "pepperoni" then
		local inner = make("Frame", { Size = UDim2.new(0.62, 0, 0.62, 0), Position = UDim2.new(0.19, 0, 0.19, 0),
			BackgroundColor3 = Color3.fromRGB(178, 72, 58) }, f)
		corner(inner, 16)
	end
	if settings.icons then
		local glyph = label(f, TOP_SHAPE[t] or "?", UDim2.new(1, 0, 1, 0),
			UDim2.new(0, 0, 0, 0), math.floor(size * 0.52), CREAM, Enum.TextXAlignment.Center)
		glyph.TextStrokeTransparency = 0.25
	end
	return f
end
-- ROUND 5 co-op canvas: identical quantized entries + seeded repaint
-- = identical pizza on both cooks' screens. Snapshot (late join) and
-- live batches both funnel into coopCanvas; repaint is deterministic.
coopCanvas = { saucePoints = nil, cheesePoints = nil, placed = {} }
local lastCoopSeq = 0
local pendingCoop = {}
repaintCoopCanvas = function()
	for _, ch in ipairs(topLayer:GetChildren()) do ch:Destroy() end
	if imgOk then
		paintRng = Random.new(999) -- same grain/shred sequence every repaint
		paintBase(0)
		if coopCanvas.saucePoints then
			for i = 1, #coopCanvas.saucePoints - 1, 2 do
				paintDisc(coopCanvas.saucePoints[i], coopCanvas.saucePoints[i + 1],
					0.17, Color3.fromRGB(176, 52, 36), 238, false)
			end
		end
		if coopCanvas.cheesePoints then
			for i = 1, #coopCanvas.cheesePoints - 1, 2 do
				paintDisc(coopCanvas.cheesePoints[i], coopCanvas.cheesePoints[i + 1],
					0.13, Color3.fromRGB(240, 206, 110), 238, true)
			end
		end
	else
		fbSauce.Visible = coopCanvas.saucePoints ~= nil
		fbCheese.Visible = coopCanvas.cheesePoints ~= nil
	end
	for _, t in ipairs(coopCanvas.placed or {}) do
		addToppingVisual(t.type, t.u, t.v)
	end
end
local function validPoints(pts)
	if type(pts) ~= "table" or #pts > 640 or #pts % 2 ~= 0 then return nil end
	local out = {}
	for i, v in ipairs(pts) do
		v = tonumber(v)
		if not v or v ~= v or math.abs(v) > 1.2 then return nil end
		out[i] = v
	end
	return out
end
local function applyCoopEntry(e)
	if type(e) ~= "table" or type(e[1]) ~= "number" or e[1] <= lastCoopSeq then
		return false
	end
	local kind = e[2]
	if kind == "sauce" then
		local pts = validPoints(e[3]); if not pts then return false end
		coopCanvas.saucePoints = pts
	elseif kind == "cheese" then
		local pts = validPoints(e[3]); if not pts then return false end
		coopCanvas.cheesePoints = pts
	elseif kind == "topping" then
		local u, v = tonumber(e[4]), tonumber(e[5])
		if type(e[3]) ~= "string" or not TOP_COLORS[e[3]] or not u or not v
			or u ~= u or v ~= v or math.abs(u) > 1 or math.abs(v) > 1 then
			return false
		end
		table.insert(coopCanvas.placed, { type = e[3], u = u, v = v })
	elseif kind == "undoTopping" then
		table.remove(coopCanvas.placed)
	elseif kind == "trash" or kind == "ovenInsert" then
		coopCanvas = { saucePoints = nil, cheesePoints = nil, placed = {} }
	elseif kind == "toss" or kind == "finishToppings" or kind == "ovenPull"
		or kind == "box" or kind == "serve" then
		-- stage events: state refresh carries the rest
	else
		return false
	end
	lastCoopSeq = e[1]
	repaintCoopCanvas()
	return true
end
local function applyCoopBatch(payload)
	if type(payload) ~= "table" or type(payload.strokes) ~= "table" then return end
	local n = math.min(#payload.strokes, 64) -- client cap
	for i = 1, n do applyCoopEntry(payload.strokes[i]) end
end
local lastCatchupKey = nil
local function applyCoopCatchup(coop)
	if type(coop) ~= "table" or type(coop.snapshot) ~= "table" then return end
	-- deep2: server sends catchup on 3 states; apply each snapshot once
	local catchupKey = tostring(coop.snapshotSeq) .. ":" .. tostring(coop.snapshot.served)
		.. ":" .. tostring(coop.snapshot.orderIndex)
	if catchupKey == lastCatchupKey then return end
	lastCatchupKey = catchupKey
	local snap = coop.snapshot
	coopCanvas = { saucePoints = nil, cheesePoints = nil, placed = {} }
	if type(snap.prep) == "table" then
		coopCanvas.saucePoints = validPoints(snap.prep.saucePoints)
		coopCanvas.cheesePoints = validPoints(snap.prep.cheesePoints)
		if type(snap.prep.placed) == "table" then
			for _, t in ipairs(snap.prep.placed) do
				if type(t) == "table" and TOP_COLORS[t.type]
					and tonumber(t.u) and tonumber(t.v) then
					table.insert(coopCanvas.placed,
						{ type = t.type, u = tonumber(t.u), v = tonumber(t.v) })
				end
			end
		end
	end
	lastCoopSeq = tonumber(coop.snapshotSeq) or 0
	repaintCoopCanvas()
	if type(coop.log) == "table" then
		local n = math.min(#coop.log, 640)
		for i = 1, n do applyCoopEntry(coop.log[i]) end
	end
	if tonumber(coop.seq) and coop.seq > lastCoopSeq then
		lastCoopSeq = coop.seq
	end
end
local function canvasUV(input)
	local pos, size = canvas.AbsolutePosition, canvas.AbsoluteSize
	if size.X < 10 then return nil end
	local u = ((input.Position.X - pos.X) / size.X - 0.5) * 2
	local v = ((input.Position.Y - pos.Y) / size.Y - 0.5) * 2
	return u, v
end
-- tool-fix: modeled ladle/scatter cursor; bowl centre = exact drag
-- origin (u,v) where sauce/cheese paintDisc lands. Handle up-right.
local ladleCursor = make("Frame", { Name = "LadleCursor", Size = UDim2.new(0, 54, 0, 54),
	AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Visible = false, ZIndex = 12 }, canvas)
local ladleBowl = make("Frame", { Name = "LadleBowl", Size = UDim2.new(0, 34, 0, 34),
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0),
	BackgroundColor3 = Color3.fromRGB(176, 52, 36), ZIndex = 12 }, ladleCursor)
corner(ladleBowl, 17); stroke(ladleBowl, Color3.fromRGB(120, 124, 130), 3)
local ladleHandle = make("Frame", { Name = "LadleHandle", Size = UDim2.new(0, 9, 0, 52),
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 16, 0.5, -8), Rotation = 38,
	BackgroundColor3 = Color3.fromRGB(150, 154, 160), ZIndex = 11 }, ladleCursor)
corner(ladleHandle, 4)
local function moveLadle(u, v, stage)
	ladleCursor.Visible = stage == "sauce" or stage == "cheese" or stage == "toppings"
	ladleCursor.Position = UDim2.new((u + 1) / 2, 0, (v + 1) / 2, 0)
	ladleBowl.BackgroundColor3 = stage == "cheese" and Color3.fromRGB(240, 206, 110)
		or stage == "toppings" and Color3.fromRGB(250, 243, 228) or Color3.fromRGB(176, 52, 36)
end
local strokeFullToastAt = 0
local function strokeTo(u, v)
	local p = prepPizza(); if not p then return end
	moveLadle(u, v, p.stage)
	if math.sqrt(u * u + v * v) > 1.05 then return end
	-- DEEP6: server grades only the first 640 points; client was
	-- unbounded, so a long drag painted visuals the grade ignored
	-- and shipped a huge payload. Cap under the server cap + say so.
	if #strokePoints >= 620 then
		if os.clock() - strokeFullToastAt > 4 then
			strokeFullToastAt = os.clock()
			showToast("Coverage is full - tap DONE to lock this stage in.")
		end
		return
	end
	if lastPoint then
		local du, dv = u - lastPoint[1], v - lastPoint[2]
		if du * du + dv * dv < 0.0036 then return end -- ~0.06 spacing
		-- interpolate so fast drags still paint a continuous spiral line
		local steps = math.floor(math.sqrt(du * du + dv * dv) / 0.05)
		for s = 1, steps do
			local iu, iv = lastPoint[1] + du * s / (steps + 1), lastPoint[2] + dv * s / (steps + 1)
			table.insert(strokePoints, iu); table.insert(strokePoints, iv)
		end
	end
	table.insert(strokePoints, u); table.insert(strokePoints, v)
	lastPoint = { u, v }
	playVerbSound(p.stage == "sauce" and "verb_sauce" or "verb_cheese")
	-- live coverage estimate (coarse grid, mirrors server grading idea)
	if #strokePoints % 24 == 0 then
		-- sweepA: mirror server coverageGrade exactly (26x26 grid,
		-- disc r=0.94); old covered/46 read high (cheese hit 100% at ~85% true)
		local cells, covered, totalCells = {}, 0, 0
		local radius = p.stage == "sauce" and 0.17 or 0.14
		for gy = 0, 25 do for gx = 0, 25 do
			local cx, cy = -1 + (gx + 0.5) * 2 / 26, -1 + (gy + 0.5) * 2 / 26 -- exact server cell centres
			if cx * cx + cy * cy <= 0.94 * 0.94 then
				totalCells += 1
				for i = 1, #strokePoints - 1, 2 do
					local dx, dy = strokePoints[i] - cx, strokePoints[i + 1] - cy
					if dx * dx + dy * dy <= radius * radius then covered += 1 break end
				end
			end
		end end
		local est = clamp(covered / math.max(1, totalCells), 0, 1)
		local target = p.stage == "sauce" and 0.78 or 0.72
		coverageLbl.Text = string.format("Coverage ~%.1f%% (aim %d%%)%s",
			est * 100, math.floor(target * 100),
			math.abs(est - target) <= 0.1 and " - in the zone!" or est < target and " - keep going" or " - plenty!")
		coverageLbl.TextColor3 = math.abs(est - target) <= 0.1 and GREEN or RED
	end
	if p.stage == "sauce" then
		paintDisc(u, v, 0.17, Color3.fromRGB(176, 52, 36), 238, false)
		if not imgOk then fbSauce.Visible = true end
	elseif p.stage == "cheese" then
		for _ = 1, 3 do
			paintDisc(u + (math.random() - 0.5) * 0.14, v + (math.random() - 0.5) * 0.14,
				0.11, Color3.fromRGB(240, 206, 110), 238, true)
		end
		if not imgOk then fbCheese.Visible = true end
	end
end
canvas.InputBegan:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1
		and input.UserInputType ~= Enum.UserInputType.Touch then return end
	-- Crew C: no toss/sauce/topping behind a modal (panel backgrounds
	-- do not sink clicks the way buttons do)
	if settings._modalOpen and settings._modalOpen() then return end
	local p = prepPizza(); if not p then return end
	local u, v = canvasUV(input); if not u then return end
	if p.stage == "dough" then doToss(); return end
	if p.stage == "sauce" or p.stage == "cheese" then
		drawing = true; lastPoint = nil; strokeTo(u, v)
	elseif p.stage == "toppings" then
		if not selectedTopping then showToast("Pick a topping bin first, then click the pizza to place it.")
		elseif math.sqrt(u * u + v * v) <= 1.0 then
			playVerbSound("verb_topping")
			addToppingVisual(selectedTopping, u, v)
			fire("PizzaAction", "topping", { type = selectedTopping, u = u, v = v })
		else showToast("That is off the pizza - click on the base to place the topping.") end
	end
end)
canvas.InputChanged:Connect(function(input)
	if not drawing then return end
	if input.UserInputType ~= Enum.UserInputType.MouseMovement
		and input.UserInputType ~= Enum.UserInputType.Touch then return end
	local u, v = canvasUV(input); if u then strokeTo(u, v) end
end)
-- DEEP6: fast drags leave the canvas GuiObject and its InputChanged
-- stops firing (stroke gaps / dead ladle). Track globally while
-- drawing; strokeTo itself rejects off-pizza points.
UserInputService.InputChanged:Connect(function(input)
	if not drawing then return end
	if input.UserInputType ~= Enum.UserInputType.MouseMovement
		and input.UserInputType ~= Enum.UserInputType.Touch then return end
	local u, v = canvasUV(input); if u then strokeTo(u, v) end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		drawing = false; lastPoint = nil
	end
end)
doToss = function()
	local p = prepPizza(); if not p or p.stage ~= "dough" then return end
	local needlePos = (math.sin(needleT * 3.4) + 1) / 2 -- 0..1
	local quality = clamp(1 - math.abs(needlePos - 0.5) / 0.42, 0, 1)
	playVerbSound("verb_toss")
	tossCount += 1; tossQuality += quality
	tossBtn.Text = string.format("TOSS! (%d/3)", math.min(tossCount + 1, 3))
	if quality >= 0.92 then showPopup("PERFECT TOSS!", GREEN); playSound("success", 0.6)
	elseif quality < 0.28 then showPopup("Sloppy toss...", RED) end
	if quality < 0.28 then tossBad += 1 end
	local grow = 300 + tossCount * 28
	canvas.Size = UDim2.new(0, grow, 0, grow)
	canvas.Position = UDim2.new(0, (412 - grow) / 2, 0, (412 - grow) / 2)
	if tossBad >= 2 then
		fire("PizzaAction", "toss", { quality = tossQuality / tossCount, torn = true })
		tossCount, tossQuality, tossBad = 0, 0, 0
		canvas.Size = UDim2.new(0, 300, 0, 300); canvas.Position = UDim2.new(0, 56, 0, 56)
	elseif tossCount >= 3 then
		fire("PizzaAction", "toss", { quality = tossQuality / 3, torn = false })
	end
end
tossBtn.MouseButton1Click:Connect(doToss)
doneBtn.MouseButton1Click:Connect(function()
	local p = prepPizza(); if not p then return end
	if p.stage == "sauce" then
		if #strokePoints < 10 then showToast("Drag the ladle in a spiral first - cover ~78% of the base."); return end
		fire("PizzaAction", "sauce", { points = strokePoints })
	elseif p.stage == "cheese" then
		if #strokePoints < 10 then showToast("Drag to scatter cheese - cover ~72%, avoid clumps."); return end
		fire("PizzaAction", "cheese", { points = strokePoints })
	elseif p.stage == "toppings" then
		fire("PizzaAction", "finishToppings", {})
	elseif p.stage == "ovenReady" then
		fire("PizzaAction", "ovenInsert", {})
	end
end)
undoBtn.MouseButton1Click:Connect(function()
	local kids = topLayer:GetChildren()
	if #kids > 0 then kids[#kids]:Destroy() end
	fire("PizzaAction", "undoTopping", {})
end)
trashBtn.MouseButton1Click:Connect(function() fire("PizzaAction", "trash", {}) end)
leaveBtn.MouseButton1Click:Connect(function() fire("LeaveShift") end)
finishBtn.MouseButton1Click:Connect(function() fire("FinishShift") end)

---------------------------------------------------------------- PANELS
local shiftsPanel, shiftsScroll = panel("TAKE A JOB", 720, 620)
local shopPanel, shopScroll = panel("UPGRADES", 720, 560)
local helpPanel, helpScroll = panel("HOW TO PLAY", 700, 620)
local settingsPanel, settingsScroll = panel("SETTINGS", 560, 480)
trophyPanel, trophyScroll = panel("Trophy Wall - achievements + collections", 640, 560)
trophyPanel.Name = "TrophyPanel"
-- PW lesson: one modal at a time + Escape closes (panels used to stack)
local function closeModals()
	drawing = false; lastPoint = nil -- Crew C: modal opened mid-drag stops the stroke
	shiftsPanel.Visible = false shopPanel.Visible = false helpPanel.Visible = false
	settingsPanel.Visible = false trophyPanel.Visible = false crewPanel.Visible = false
	-- one-modal: WORKERS/dialogue overlay never stacks under main panels
	for _, d in ipairs(playerGui:GetDescendants()) do
		if d.Name == "WorkBWorkerPanel" or d.Name == "WorkBDialogue" then d.Visible = false end
	end
end
settings._closeModals = closeModals
settings._modalOpen = function()
	if shiftsPanel.Visible or shopPanel.Visible or helpPanel.Visible
		or settingsPanel.Visible or trophyPanel.Visible or crewPanel.Visible then
		return true
	end
	for _, d in ipairs(playerGui:GetDescendants()) do
		if d.Visible and (d.Name == "WorkBWorkerPanel" or d.Name == "WorkBDialogue"
			or d.Name == "DeepHowToCard") then return true end
	end
	return false
end
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Escape then closeModals() drawing = false end
end)
trophySig = ""
function rebuildTrophies()
	if not state or not state.achievements then return end
	local ach = state.achievements
	local sig = ach.done .. "/" .. ach.total
	for _, a in ipairs(ach.list or {}) do sig ..= a.id .. a.progress .. (a.done and "D" or "") .. ";" end
	for _, c in ipairs(ach.collections or {}) do sig ..= c.id .. c.progress .. ";" end
	if sig == trophySig then return end
	trophySig = sig
	clearList(trophyScroll)
	local head = label(trophyScroll, string.format(
		"Goals %d/%d done - gold cup + DONE on the east-wall Trophy Wall (hold %s at lectern)",
		ach.done, ach.total, settings.promptKey), UDim2.new(1, -8, 0, 40),
		UDim2.new(0, 4, 0, 0), 16, RED)
	head.LayoutOrder = 0
	local order = 1
	local function row(shape, text, done, prog, need)
		local c = make("Frame", { Size = UDim2.new(1, -8, 0, 66),
			BackgroundColor3 = Color3.fromRGB(255, 250, 238) }, trophyScroll)
		corner(c, 12); stroke(c, Color3.fromRGB(190, 160, 120), 2)
		c.LayoutOrder = order; order += 1
		if done then c.BackgroundColor3 = Color3.fromRGB(248, 236, 200) end
		label(c, shape .. "  " .. text, UDim2.new(1, -150, 0, 32),
			UDim2.new(0, 14, 0, 6), 17, INK)
		local frac = need > 0 and clamp(prog / need, 0, 1) or 0
		local filled = math.floor(frac * 10 + 0.5)
		label(c, "[" .. string.rep("#", filled) .. string.rep("-", 10 - filled) .. "] "
			.. prog .. "/" .. need, UDim2.new(1, -150, 0, 24),
			UDim2.new(0, 14, 0, 38), 15, Color3.fromRGB(110, 88, 66))
		label(c, done and "DONE" or "OPEN", UDim2.new(0, 120, 0, 36),
			UDim2.new(1, -134, 0, 15), 19, done and GREEN or Color3.fromRGB(150, 130, 110),
			Enum.TextXAlignment.Right)
	end
	for _, a in ipairs(ach.list or {}) do
		row(a.shape or "*", a.label .. " (+" .. a.reward .. ")", a.done, a.progress, a.need)
	end
	local head2 = label(trophyScroll, "COLLECTIONS", UDim2.new(1, -8, 0, 34),
		UDim2.new(0, 4, 0, 0), 18, RED)
	head2.LayoutOrder = order; order += 1
	for _, c in ipairs(ach.collections or {}) do
		row(c.shape or "#", c.label, c.progress >= c.need, c.progress, c.need)
	end
end
trophyBtn.MouseButton1Click:Connect(function()
	playSound("ui_open"); rebuildTrophies()
	local open = not trophyPanel.Visible
	closeModals() trophyPanel.Visible = open
end)
local function cardRow(scroll, h)
	local c = make("Frame", { Size = UDim2.new(1, -8, 0, h), BackgroundColor3 = Color3.fromRGB(255, 250, 238) }, scroll)
	corner(c, 12); stroke(c, Color3.fromRGB(190, 160, 120), 2)
	return c
end
local function rebuildShifts()
	clearList(shiftsScroll)
	if not state or not state.shifts or #state.shifts == 0 then
		label(shiftsScroll, state and "No jobs listed yet -- check back in a moment."
			or "Waiting for server... (asking again automatically)",
			UDim2.new(1, 0, 0, 44), UDim2.new(0, 4, 0, 0), 17, INK,
			Enum.TextXAlignment.Center)
		return
	end
	for _, tier in ipairs({ "quick", "big" }) do
		local head = label(shiftsScroll, tier == "quick" and "QUICK SHIFTS  (~4-8 min)"
			or string.format("BIG CATERING  (~34-42 min)  (%d/%d BIG stations busy)",
				state.capacity and state.capacity.big or 0,
				state.capacity and state.capacity.bigCap or 6),
			UDim2.new(1, 0, 0, 36), UDim2.new(0, 4, 0, 0), 22, tier == "quick" and GREEN or RED)
		for _, s in ipairs(state.shifts or {}) do
			if s.tier == tier then
				local c = cardRow(shiftsScroll, 104)
				label(c, s.name .. (s.savedDone and ("   (resume: " .. s.savedDone .. "/" .. s.pizzas .. " done)") or ""),
					UDim2.new(1, -190, 0, 36), UDim2.new(0, 14, 0, 8), 21, INK)
				label(c, s.blurb, UDim2.new(1, -190, 0, 44), UDim2.new(0, 14, 0, 42), 15, Color3.fromRGB(110, 88, 66))
				label(c, string.format("%d pizzas - bonus %d - lvl %d", s.pizzas, s.pay, s.level),
					UDim2.new(1, -190, 0, 24), UDim2.new(0, 14, 0, 76), 15, RED)
				local queuedHere = state.queue and state.queue.jobId == s.id
				local bigFull = s.tier == "big" and state.capacity
					and state.capacity.big >= state.capacity.bigCap
				local b = button(c, s.locked and ("LEVEL " .. s.level)
					or queuedHere and ("QUEUED #" .. state.queue.position)
					or bigFull and "QUEUE"
					or (s.savedDone and "RESUME" or "TAKE JOB"),
					UDim2.new(0, 160, 0, 52), UDim2.new(1, -176, 0.5, -26),
					s.locked and Color3.fromRGB(150, 150, 150)
					or queuedHere and Color3.fromRGB(200, 130, 40) or GREEN, 17)
				local id = s.id
				b.MouseButton1Click:Connect(function()
					if s.locked then showToast(s.name .. " needs level " .. s.level .. " - finish shifts to level up.")
				else if not queuedHere then shiftsPanel.Visible = false end; fire("TakeShift", id) end
				end)
			end
		end
	end
end
local function rebuildShop()
	clearList(shopScroll)
	if not state then
		label(shopScroll, "Waiting for server... (asking again automatically)",
			UDim2.new(1, 0, 0, 44), UDim2.new(0, 4, 0, 0), 17, INK,
			Enum.TextXAlignment.Center)
		return
	end
	label(shopScroll, "Coins: " .. state.coins .. "   (earn by serving graded pizzas + finishing shifts)",
		UDim2.new(1, 0, 0, 34), UDim2.new(0, 4, 0, 0), 18, INK)
	for _, id in ipairs({ "counter", "oven", "prep", "scooter" }) do -- CREW-A first buy first row
		local def = state.upgradeDefs and state.upgradeDefs[id]
		if def then
			local tier = state.upgrades[id] or 0
			local c = cardRow(shopScroll, 104)
			local pips = string.rep("*", tier) .. string.rep("-", #def.prices - tier)
			label(c, def.label .. "  [" .. pips .. "]", UDim2.new(1, -200, 0, 36), UDim2.new(0, 14, 0, 8), 21, INK)
			label(c, tier >= #def.prices and "Maxed out." or def.desc[tier + 1],
				UDim2.new(1, -200, 0, 48), UDim2.new(0, 14, 0, 44), 15, Color3.fromRGB(110, 88, 66))
			if tier < #def.prices then
				local price = def.prices[tier + 1]
				local b = button(c, "BUY " .. price, UDim2.new(0, 150, 0, 52),
					UDim2.new(1, -166, 0.5, -26), state.coins >= price and GREEN or Color3.fromRGB(150, 150, 150), 17)
				b.MouseButton1Click:Connect(function() fire("BuyUpgrade", id) end)
			end
		end
	end
end
local function rebuildHelp()
	clearList(helpScroll)
	local lines = {
		"THE LINE: every pizza is toss -> sauce -> cheese -> toppings -> oven -> box -> serve. Each stage is graded; grades drive pay and tips.",
		"1. DOUGH TOSS: hit TOSS when the needle crosses the green sweet zone, 3 tosses. Two sloppy tosses tear the dough.",
		"2. SAUCE: hold and drag the ladle in a spiral. Aim ~78% coverage, keep sauce off the rim.",
		"3. CHEESE: drag to scatter. Aim ~72% coverage, even - clumps and bare patches cost grade.",
		"4. TOPPINGS: pick a bin, click-place each piece per ticket counts. Spread evenly, don't cluster, no wrong toppings. UNDO removes the last piece.",
		"5. OVEN: slide it in, then prep the NEXT pizza while it bakes. Pull at * GOLDEN NOW (star zone on the bar) - o RAW / ^ RISING is early, ! DARK / X BURNT is late. Oven tier 2 = second slot.",
		"6. BOX + SERVE: fold the >> flap next (numbered 1-4), fast and clean, then serve from the pass.",
		"QUEUE: tickets drain patience (faster in a RUSH, but tips boost). Delivery orders tip more with the hot-box upgrade. Scooters outside are parked decoration - hold E at DELIVERY PICKUP to walk a delivery to the gold ring.",
		"SHIFTS: QUICK shifts run ~4-8 min; BIG catering ~34-42 min. LEAVE saves progress - retake the same shift to resume at the exact pizza.",
		"CONTROLS: Left Mouse does everything on the pizza (toss, drag sauce/cheese, click toppings, oven buttons). Tap TAKE A JOB to choose and start a shift; hold E at prompts. Mobile: tap the same buttons and prompt.",
		"SETTINGS: sound, UI/text size, calm + reduced motion, high contrast, shape icons, prompt key (E/F/Q), detail distance - saved to your account. TROPHIES shows goals/collections; hold your prompt key at the east-wall lectern to put your cups on the Trophy Wall.",
		"Walking around does nothing to a pizza. Your hands do: aim, timing, focus.",
	}
	for _, t in ipairs(lines) do
		local c = cardRow(helpScroll, 72)
		label(c, t, UDim2.new(1, -24, 1, -12), UDim2.new(0, 12, 0, 6), 16, INK)
	end
end
local settingsBuilt, settingsRows = false, {}
local function rebuildSettings()
	if settingsBuilt then
		local labels = {
			"Sound: " .. (soundMuted and "OFF" or math.floor(soundVolume * 100 + 0.5) .. "%") .. "  (tap to cycle)",
			"UI size: " .. math.floor(settings.uiScale * 100 + 0.5) .. "%  (tap to cycle)",
			"Calm mode (less flashing/pop): " .. (settings.calm and "ON" or "OFF"),
			"High contrast HUD: " .. (settings.contrast and "ON" or "OFF"),
			"Detail (decor distance): " .. string.upper(settings.detail) .. "  (tap to cycle)",
			"Shape icons (o * @ topping marks): " .. (settings.icons and "ON" or "OFF"),
			"Reduced motion/flash: " .. (settings.motion and "ON" or "OFF"),
			"Text size: " .. math.floor(settings.textScale * 100 + 0.5) .. "%  (tap to cycle)",
			"Prompt key (hold to start): " .. settings.promptKey .. "  (tap: E/F/Q)",
		}
		for i, b in ipairs(settingsRows) do b.Text = labels[i] end
		return
	end
	settingsBuilt = true
	clearList(settingsScroll)
	local rows = {
		{ label = function() return "Sound: " .. (soundMuted and "OFF" or math.floor(soundVolume * 100 + 0.5) .. "%") .. "  (tap to cycle)" end,
			action = function()
				if soundMuted then soundMuted = false; soundVolume = 0.8
				elseif soundVolume > 0.6 then soundVolume = 0.5
				elseif soundVolume > 0.35 then soundVolume = 0.25
				else soundMuted = true end
				refreshSoundBtn(); fire("SetSoundPrefs", soundVolume, soundMuted)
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
		{ label = function() return "Shape icons (o * @ topping marks): " .. (settings.icons and "ON" or "OFF") end,
			action = function() settings.icons = not settings.icons; pushSettings() end },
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
		local b = button(settingsScroll, row.label(), UDim2.new(1, -8, 0, 58),
			UDim2.new(0, 0, 0, 0), Color3.fromRGB(120, 84, 56), 17)
		b.LayoutOrder = i
		settingsRows[i] = b
		b.MouseButton1Click:Connect(function() playSound("ui_click"); row.action(); rebuildSettings() end)
	end
	local note = label(settingsScroll, "Settings save to your account. Controls: Left Mouse / tap does the pizza work, TAKE A JOB starts a shift, hold your prompt key at prompts.",
		UDim2.new(1, -8, 0, 64), UDim2.new(0, 0, 0, 0), 15, INK)
	note.LayoutOrder = 13
end
settingsBtn.MouseButton1Click:Connect(function()
	playSound("ui_open"); rebuildSettings()
	local open = not settingsPanel.Visible
	closeModals() settingsPanel.Visible = open
end)
shiftsBtn.MouseButton1Click:Connect(function() playSound("ui_open"); rebuildShifts(); local o = not shiftsPanel.Visible; closeModals(); shiftsPanel.Visible = o end)
shopBtn.MouseButton1Click:Connect(function() playSound("ui_open"); rebuildShop(); local o = not shopPanel.Visible; closeModals(); shopPanel.Visible = o end)
helpBtn.MouseButton1Click:Connect(function() playSound("ui_open"); rebuildHelp(); local o = not helpPanel.Visible; closeModals(); helpPanel.Visible = o end)

---------------------------------------------------------------- REFRESH
local STAGE_TEXT = {
	dough = "DOUGH: LEFT CLICK the pizza (or TOSS) in the green zone, 3 tosses. Two sloppy ones tear it.",
	sauce = "SAUCE: hold LEFT MOUSE + drag a spiral. Cover ~78%, keep off the rim, then DONE.",
	cheese = "CHEESE: hold LEFT MOUSE + drag to scatter ~72%, even, no clumps, then DONE.",
	toppings = "TOPPINGS: pick a bin, LEFT CLICK the pizza to place pieces per ticket. Even spread!",
	ovenReady = "Ready! SLIDE INTO OVEN, then start the next pizza while it bakes.",
}
local function rebuildPalette(p)
	for _, b in pairs(paletteBtns) do b:Destroy() end
	paletteBtns = {}
	if not p or p.stage ~= "toppings" then palette.Visible = false; return end
	palette.Visible = true
	local x = 0
	for _, need in ipairs(p.need or {}) do
		local done = need.have >= need.need
		local b = button(palette, string.format("%s%s %s %d/%d%s",
				selectedTopping == need.type and ">> " or "",
				settings.icons and (TOP_SHAPE[need.type] or "?") or "",
				need.label, need.have, need.need, done and " DONE" or ""),
			UDim2.new(0, 128, 0, 44), UDim2.new(0, x, 0, 0),
			done and GREEN or (selectedTopping == need.type and RED or Color3.fromRGB(120, 84, 56)), 14)
		local t = need.type
		b.MouseButton1Click:Connect(function() selectedTopping = t; rebuildPalette(prepPizza()) end)
		paletteBtns[t] = b
		x += 136
		if not selectedTopping or (p.need[1] and selectedTopping == nil) then selectedTopping = t end
	end
	-- auto-advance selection to first unfinished topping
	for _, need in ipairs(p.need or {}) do
		if need.have < need.need then
			if selectedTopping == nil then selectedTopping = need.type end
			break
		end
	end
end
local function rebuildPass(st)
	for _, ch in ipairs(passList:GetChildren()) do ch:Destroy() end
	if not st then return end
	if #st.pass == 0 then
		label(passList, "Nothing at the pass yet. Pull a pizza from the oven.",
			UDim2.new(1, -8, 0, 52), UDim2.new(0, 4, 0, 6), 15, Color3.fromRGB(110, 88, 66))
		return
	end
	for i, p in ipairs(st.pass) do
		local y = (i - 1) * 64
		local card = make("Frame", { Size = UDim2.new(1, 0, 0, 58), Position = UDim2.new(0, 0, 0, y),
			BackgroundColor3 = Color3.fromRGB(255, 250, 238) }, passList)
		corner(card, 10); stroke(card, Color3.fromRGB(190, 160, 120), 2)
		label(card, "#" .. p.orderIndex .. " " .. p.recipeName .. (p.delivery and " (delivery)" or ""),
			UDim2.new(1, -170, 0, 30), UDim2.new(0, 10, 0, 4), 16, INK)
		local pg = p.grades or {}
		label(card, string.format("dough %d sauce %d cheese %d top %d bake %d",
			math.floor(pg.dough or 60), math.floor(pg.sauce or 60), math.floor(pg.cheese or 60),
			math.floor(pg.toppings or 60), math.floor(pg.bake or 0)),
			UDim2.new(1, -170, 0, 22), UDim2.new(0, 10, 0, 32), 13, Color3.fromRGB(120, 96, 72))
		local idx = i
		if not p.boxed then
			local b = button(card, "BOX IT", UDim2.new(0, 110, 0, 42), UDim2.new(1, -122, 0, 8), RED, 16)
			b.MouseButton1Click:Connect(function() startBoxing(idx) end)
		else
			local b = button(card, "SERVE!", UDim2.new(0, 110, 0, 42), UDim2.new(1, -122, 0, 8), GREEN, 16)
			b.MouseButton1Click:Connect(function() fire("PizzaAction", "serve", { index = idx }) end)
		end
	end
end
local lastStateAt = tick()
local function refresh()
	if not state then return end
	lastStateAt = tick()
	if state.sound then
		soundVolume = state.sound.volume or soundVolume
		soundMuted = state.sound.muted == true
		refreshSoundBtn()
	end
	if state.settings then applySettings(state.settings) end
	setAmbient(state.station and "ambient_station" or "ambient_hub")
	coinsLbl.Text = "Coins: " .. state.coins
	-- CREW-A next goal: cheapest next upgrade tier, always on ticket
	do
		local best, bestName = nil, nil
		for _, id in ipairs({ "oven", "prep", "counter", "scooter" }) do
			local def = state.upgradeDefs and state.upgradeDefs[id]
			local tier = state.upgrades and state.upgrades[id] or 0
			if def and tier < #def.prices then
				local p = def.prices[tier + 1]
				if not best or p < best then best, bestName = p, def.label end
			end
		end
		if settings._nextGoalStamp then
			settings._nextGoalStamp.Visible = best ~= nil and state.coins >= best
		end
		if best then
			settings._nextGoal.Text = state.coins >= best
				and (bestName .. " " .. best .. " -- READY in UPGRADES!")
				or (bestName .. "  " .. state.coins .. "/" .. best .. " coins")
			settings._nextGoalFill.Size = UDim2.new(0, math.floor(288 * clamp(state.coins / best, 0, 1)), 0, 8)
		else
			settings._nextGoal.Text = "All upgrades maxed -- Nonna legend!"
			settings._nextGoalFill.Size = UDim2.new(0, 288, 0, 8)
		end
	end
	levelLbl.Text = string.format("Level %d  (XP %d/%d)", state.level, state.xp, state.xpNext)
	local st = state.station
	leaveBtn.Visible = st ~= nil
	do
		local coop = state.coop
		if type(coop) == "table" and coop.snapshot then applyCoopCatchup(coop) end
		updateCrewPanel(coop)
	end
	prep.Visible = st ~= nil
	ovenPanel.Visible = st ~= nil
	passPanel.Visible = st ~= nil
	queueFrame.Visible = st ~= nil
	if not st then
		shiftsBtn.Text = (state.shiftsDone or 0) > 0 and "NEXT SHIFT \u{25B8}" or "TAKE A JOB" -- sweepA finish->next pull
		banner.Text = (type(state.delivery) == "table" and state.delivery.label)
			and string.format("DELIVER on foot: walk to %s and stand in the gold ring (%d runs left today) - scooters stay parked.",
				state.delivery.label, state.delivery.left or 0)
			or state.queue and string.format(
			"In line #%d for %s - QUICK shifts start instantly, or wait and we teleport you when a station opens (click it again to leave the line).",
			state.queue.position, state.queue.name)
			or ((state.shiftsDone or 0) == 0 and state.upgrades and (state.upgrades.counter or 0) == 0 and (state.coins or 0) >= 350
				and "START: UPGRADES Counter & Queue (350 starter coins), then TAKE A JOB for your first shift.")
			or "Tap TAKE A JOB to choose a shift and start. Quick ~4-8 min, Big ~34-42."
		local nextUnlock = ""
		for _, s in ipairs(state.shifts or {}) do
			if s.locked then nextUnlock = "   Next unlock: " .. s.name .. " at level " .. s.level; break end
		end
		progressLbl.Text = string.format("Pizzas made: %d   Shifts done: %d%s%s%s%s%s", state.pizzasMade or 0,
			state.shiftsDone or 0, nextUnlock,
			state.goal and string.format("   Goal: %s (%d/%d, +%d)", state.goal.label,
				state.goal.progress, state.goal.need, state.goal.reward) or "",
			state.contract and string.format("   %s (+%d%s)", state.contract.text,
				state.contract.reward or 0, state.contract.done and " DONE" or "") or "",
			state.weekly and string.format("   %s (%d/%d, +%d%s)", state.weekly.text,
				state.weekly.progress or 0, state.weekly.need or 0,
				state.weekly.reward or 0, state.weekly.done and " DONE" or "") or "",
			(state.prestige and state.prestige.title)
				and ("   " .. state.prestige.title) or "")
		finishBtn.Visible = false
		localStage, localOrder = nil, nil
		return
	end
	-- CrewA blocker fix: banner is the Objective the tutorial card
	-- mirrors; blank in-shift left stale hub text up all shift.
	-- Always name the next physical step instead.
	if st.rush then
		banner.Text = "RUSH! Patience draining fast - tips boosted!"
	elseif st.served >= st.total then
		banner.Text = "All served - FINISH SHIFT to collect pay!"
	elseif st.pass and #st.pass > 0 then
		banner.Text = "Next: BOX IT, then SERVE at the pass (right panel)."
	elseif (function() for slot = 1, 2 do local o = st.oven and st.oven[slot]
		if o and (o.bakeFrac or 0) >= (o.goldenLo or 0.94) then return true end end return false end)() then
		-- Crew D: golden/burning oven outranks prep, matching the chevron
		-- trail priority (pass > golden oven > prep); banner used to say
		-- TOSS while arrows pointed at the oven and the pizza burned.
		banner.Text = "Next: pull the oven pizza at GOLDEN, box it, serve it."
	elseif st.prep and st.prep.stage == "ovenReady" then
		banner.Text = "Next: SLIDE INTO OVEN, then start the next pizza."
	elseif st.prep then
		local shortStage = { dough = "TOSS the dough (green zone x3)",
			sauce = "SAUCE spiral, then DONE", cheese = "CHEESE scatter, then DONE",
			toppings = "TOPPINGS per ticket counts" }
		banner.Text = "Next: " .. (shortStage[st.prep.stage] or "finish this pizza")
			.. string.format("  (%d/%d served)", st.served, st.total)
	else
		banner.Text = "Next: pull the oven pizza at GOLDEN, box it, serve it."
	end
	banner.TextColor3 = RED
	progressLbl.Text = string.format("%s: %d/%d served - banked %d - avg grade %d%s",
		st.shiftName, st.served, st.total, st.banked, math.floor(st.avgGrade or 0),
		state.goal and string.format("   Goal %d/%d", state.goal.progress, state.goal.need) or "")
	finishBtn.Visible = st.served >= st.total
	shiftsBtn.Text = "TAKE A JOB" -- sweepA: in-shift label; hub NEXT SHIFT set in hub branch
	-- tickets
	for i, card in ipairs(ticketCards) do
		local q = st.queue and st.queue[i]
		card.card.Visible = q ~= nil
		if q then
			card.name.Text = "#" .. q.index .. " " .. q.recipeName
			local frac = clamp(q.patienceLeft / math.max(1, q.patience), 0, 1)
			card.sub.Text = (q.delivery and "DELIVERY - hot-box tip" or "counter pickup")
				.. (frac < 0.25 and "  - ! IMPATIENT!" or frac < 0.5 and "  - ^ getting hungry" or "  - o calm")
			card.fill.Size = UDim2.new(frac, 0, 1, 0)
			card.fill.BackgroundColor3 = frac > 0.45 and GREEN or frac > 0.2 and Color3.fromRGB(220, 160, 60) or RED
		end
	end
	-- prep pizza
	local p = st.prep
	if p then
		ticketLbl.Text = string.format("Ticket #%d: %s%s", p.orderIndex, p.recipeName, p.delivery and " (delivery)" or "")
		stageLbl.Text = STAGE_TEXT[p.stage] or p.stage
		if p.stage == "toppings" then
			local parts = {}
			for _, n in ipairs(p.need or {}) do table.insert(parts, string.format("%s %d/%d", n.label, n.have, n.need)) end
			stageLbl.Text = STAGE_TEXT.toppings .. "\n" .. table.concat(parts, "   ")
				.. "   (>> = selected bin, DONE = count met)"
		end
		if localOrder ~= p.orderIndex or (localStage ~= p.stage and p.stage == "dough") then
			selectedTopping = nil
			resetCanvasFor(p)
		elseif localStage ~= p.stage then
			strokePoints = {}; drawing = false; lastPoint = nil
			if p.stage == "toppings" then selectedTopping = nil end
		end
		localStage, localOrder = p.stage, p.orderIndex
	else
		ticketLbl.Text = "No pizza on the bench"
		stageLbl.Text = st.served >= st.total and "All served - FINISH SHIFT to collect pay!"
			or "Oven/pass work only - pull, box, serve."
		localStage = nil
	end
	if not p or (p.stage ~= "sauce" and p.stage ~= "cheese") then coverageLbl.Text = "" end
	needleBg.Visible = p ~= nil and p.stage == "dough"
	tossBtn.Visible = needleBg.Visible
	doneBtn.Visible = p ~= nil and p.stage ~= "dough"
	doneBtn.Text = p and p.stage == "sauce" and "DONE SAUCING"
		or p and p.stage == "cheese" and "DONE CHEESING"
		or p and p.stage == "toppings" and "DONE TOPPING"
		or p and p.stage == "ovenReady" and "SLIDE INTO OVEN" or "DONE"
	undoBtn.Visible = p ~= nil and p.stage == "toppings"
	trashBtn.Visible = p ~= nil
	rebuildPalette(p)
	rebuildPass(st)
	-- oven slots
	for slot = 1, 2 do
		local ui = ovenSlotsUi[slot]
		local locked = slot > (st.ovenSlots or 1)
		local o = st.oven and st.oven[slot]
		ui.card.Visible = true
		if locked then
			ui.name.Text = "Slot " .. slot .. ": LOCKED (Oven tier 2)"
			ui.stage.Text = "Buy Oven tier 2 at the hub for a second slot."
			ui.pull.Visible = false; ui.fill.Size = UDim2.new(0, 0, 1, 0)
		elseif o then
			ui.name.Text = string.format("Slot %d: #%d %s", slot, o.orderIndex, o.recipeName)
			ui.pull.Visible = true
			-- golden-zone marker matches the server window for your tier
			local lo, hi = o.goldenLo or 0.94, o.goldenHi or 1.10
			ui.golden.Position = UDim2.new(lo / 1.5, 0, 0, 0)
			ui.golden.Size = UDim2.new((hi - lo) / 1.5, 0, 1, 0)
		else
			ui.name.Text = "Slot " .. slot .. ": empty - slide a pizza in"
			ui.stage.Text = ""
			ui.pull.Visible = false; ui.fill.Size = UDim2.new(0, 0, 1, 0)
		end
	end
	-- PW lesson: rebuild open panels only when inputs changed
	-- (every StateUpdate destroyed buttons under the cursor)
	local psig = tostring(state.coins) .. "|" .. tostring(state.level)
		.. "|" .. tostring(state.shiftsDone) .. "|" .. (state.station and "st" or "hub")
		.. "|" .. tostring(state.savedShift and (tostring(state.savedShift.shiftId) .. ":" .. tostring(state.savedShift.served)) or "-")
		.. "|" .. tostring(state.queue and state.queue.position or "-")
	if type(state.upgrades) == "table" then
		local ids = {} for id in pairs(state.upgrades) do ids[#ids + 1] = id end
		table.sort(ids)
		for _, id in ipairs(ids) do psig ..= "|" .. id .. "=" .. tostring(state.upgrades[id]) end
	end
	if psig ~= settings._panelSig then
		settings._panelSig = psig
		if shiftsPanel.Visible then rebuildShifts() end
		if shopPanel.Visible then rebuildShop() end
	end
	if trophyPanel.Visible then rebuildTrophies() end -- own sig inside
end

-- WAVE 3 mobile layout: compact (portrait/small) stacks the station
-- panels vertically and wraps the top bar to two rows; no overlaps.
local compactLayout = nil
local function applyLayout(compact)
	if compact == compactLayout then return end
	compactLayout = compact
	if compact then
		titleLbl.Visible = false
		coinsLbl.Position = UDim2.new(0, 16, 0, 10)
		levelLbl.Position = UDim2.new(0, 250, 0, 10)
		shiftsBtn.Size = UDim2.new(0, 140, 0, 42); shiftsBtn.Position = UDim2.new(1, -516, 0, 128)
		shopBtn.Size = UDim2.new(0, 120, 0, 42); shopBtn.Position = UDim2.new(1, -366, 0, 128)
		helpBtn.Size = UDim2.new(0, 130, 0, 42); helpBtn.Position = UDim2.new(1, -236, 0, 128)
		leaveBtn.Size = UDim2.new(0, 80, 0, 42); leaveBtn.Position = UDim2.new(1, -96, 0, 128)
		banner.Size = UDim2.new(1, -32, 0, 44); banner.Position = UDim2.new(0, 16, 0, 176)
		progressLbl.Position = UDim2.new(0, 16, 0, 222)
		finishBtn.Position = UDim2.new(0.5, -180, 0, 260)
		prep.Position = UDim2.new(0, 14, 0, 304)
		queueFrame.Position = UDim2.new(1, -266, 0, 304)
		ovenPanel.Position = UDim2.new(0, 14, 0, 942)
		passPanel.Position = UDim2.new(0, 14, 0, 1254)
		controlsLbl.Visible = false
		coopBtn.Position = UDim2.new(0, 16, 0, 128)
		crewPanel.Position = UDim2.new(0.5, -140, 0, 304)
	else
		titleLbl.Visible = true
		coinsLbl.Position = UDim2.new(0, 330, 0, 10)
		levelLbl.Position = UDim2.new(0, 550, 0, 10)
		shiftsBtn.Size = UDim2.new(0, 150, 0, 42); shiftsBtn.Position = UDim2.new(1, -570, 0, 8)
		shopBtn.Size = UDim2.new(0, 150, 0, 42); shopBtn.Position = UDim2.new(1, -410, 0, 8)
		helpBtn.Size = UDim2.new(0, 150, 0, 42); helpBtn.Position = UDim2.new(1, -250, 0, 8)
		leaveBtn.Size = UDim2.new(0, 90, 0, 42); leaveBtn.Position = UDim2.new(1, -100, 0, 8)
		banner.Size = UDim2.new(0.72, 0, 0, 44); banner.Position = UDim2.new(0.14, 0, 0, 130)
		progressLbl.Position = UDim2.new(0, 16, 0, 134)
		finishBtn.Position = UDim2.new(0.5, -180, 0, 180)
		prep.Position = UDim2.new(0, 14, 0, 176)
		queueFrame.Position = UDim2.new(1, -266, 0, 138)
		ovenPanel.Position = UDim2.new(1, -620, 0, 176)
		passPanel.Position = UDim2.new(1, -620, 0, 488)
		controlsLbl.Visible = true
		coopBtn.Position = UDim2.new(1, -266, 0, 576) -- under queue column
		crewPanel.Position = UDim2.new(0.5, -140, 0, 178)
	end
end
-- No SHIFT BOARD distance marker: TAKE A JOB tab only (2027-01-01).
RunService.RenderStepped:Connect(function(dt)
	needleT += dt or 0.016
	local cam = workspace.CurrentCamera
	if cam then
		uiScale.Scale = math.min(clamp(math.min(cam.ViewportSize.X / 1500, cam.ViewportSize.Y / 820), 0.42, 1) * settings.uiScale * settings.textScale, 1.3) -- uiscale-fix counter-scaled root
		root.Size = UDim2.fromScale(1 / uiScale.Scale, 1 / uiScale.Scale)
		root.Position = UDim2.fromOffset(0, math.max(0, 62 - 64 * uiScale.Scale))
		applyLayout(cam.ViewportSize.X / uiScale.Scale < 1150)
		-- ultrawide: keep the prep/oven/pass cluster centred as one
		-- work surface (design width 1500) instead of splitting it
		-- across both screen edges
		if compactLayout == false then
			local effW = cam.ViewportSize.X / uiScale.Scale
			local pad = math.max(0, (effW - 1500) / 2)
			if pad > 0 then
				prep.Position = UDim2.new(0, 14 + pad, 0, 176)
				ovenPanel.Position = UDim2.new(1, -620 - pad, 0, 176)
				passPanel.Position = UDim2.new(1, -620 - pad, 0, 488)
				queueFrame.Position = UDim2.new(1, -266 - pad, 0, 138)
				coopBtn.Position = UDim2.new(1, -266 - pad, 0, 576)
			end
		end
	end
	if needleBg.Visible then
		sweetZone.BackgroundTransparency = reducedMotion() and 0.2 or 0.12 + 0.18 * (math.sin(needleT * 6) + 1) / 2
		local pos = (math.sin(needleT * 3.4) + 1) / 2
		needle.Position = UDim2.new(pos, -4, 0, -3)
		local zone = 0.11 + ((state and state.upgrades and state.upgrades.prep or 0) * 0.02)
		sweetZone.Size = UDim2.new(zone * 2, 0, 1, 0)
		sweetZone.Position = UDim2.new(0.5 - zone, 0, 0, 0)
	end
	if toastLbl.Visible and tick() > toastUntil then toastLbl.Visible = false end
	if popupLbl.Text ~= "" and tick() > popupUntil then popupLbl.Text = "" end
	if breakdownLbl.Text ~= "" and tick() > breakdownUntil then breakdownLbl.Text = ""; breakdownLbl.Visible = false end
	-- smooth bake bars between server updates
	local st = state and state.station
	if st and st.oven then
		for slot = 1, 2 do
			local o = st.oven[slot]
			if o then
				local frac = o.bakeFrac + (tick() - lastStateAt) / math.max(1, st.bakeTime)
				ovenSlotsUi[slot].fill.Size = UDim2.new(clamp(frac / 1.5, 0, 1), 0, 1, 0)
				ovenSlotsUi[slot].fill.BackgroundColor3 = frac < 0.9 and Color3.fromRGB(240, 200, 120)
					or frac <= 1.16 and Color3.fromRGB(255, 160, 60) or Color3.fromRGB(120, 60, 40)
				local lo, hi = o.goldenLo or 0.94, o.goldenHi or 1.10
				local ui = ovenSlotsUi[slot]
				-- WAVE 2 timing telegraph: stage word + seconds to golden
				if frac < 0.5 then
					ui.stage.Text = string.format("o RAW %.1f%% - golden in %ds",
						frac * 100, math.ceil((lo - frac) * st.bakeTime))
					ui.stage.TextColor3 = Color3.fromRGB(240, 200, 120)
				elseif frac < lo then
					ui.stage.Text = string.format("^ RISING %.1f%% - golden in %ds",
						frac * 100, math.ceil((lo - frac) * st.bakeTime))
					ui.stage.TextColor3 = Color3.fromRGB(255, 214, 160)
				elseif frac <= hi then
					ui.stage.Text = "* GOLDEN NOW - PULL IT!"
					ui.stage.TextColor3 = Color3.fromRGB(168, 214, 164) -- round7 muted
				elseif frac <= 1.3 then
					ui.stage.Text = "! DARK - pull before it burns!"
					ui.stage.TextColor3 = Color3.fromRGB(255, 170, 90)
				else
					ui.stage.Text = "X BURNT - pull it out!"
					ui.stage.TextColor3 = Color3.fromRGB(224, 138, 116) -- round7 muted
				end
				ui.pull.Text = frac >= lo and frac <= hi and "* PULL GOLDEN" or frac > hi and "! PULL NOW" or "PULL IT!"
				ui.pull.BackgroundColor3 = frac >= lo and frac <= hi
					and Color3.fromRGB(46, 140, 60) or RED
				if frac >= lo and not ovenSlotsUi[slot].goldenAlerted then
					ovenSlotsUi[slot].goldenAlerted = true
					playSound("golden")
					showPopup("* GOLDEN! PULL IT NOW", Color3.fromRGB(220, 140, 40))
				elseif frac < 0.5 then ovenSlotsUi[slot].goldenAlerted = false end
			end
		end
	end
end)

-- ROUND 8 WEATHER: evening rain on street/windows, client-local
-- only (zero replication, cap 48 streaks, recycled). Server flag via
-- state.ambience.weather; reduced motion = fewer, slower streaks.
R8Rain = { folder = nil, parts = {}, lastAt = 0 }
function updateRain(now)
	local want = state and state.ambience and state.ambience.weather == true
		and not state.station
	if not want then
		if R8Rain.folder then R8Rain.folder:Destroy(); R8Rain.folder = nil; R8Rain.parts = {} end
		return
	end
	if not R8Rain.folder then
		R8Rain.folder = Instance.new("Folder")
		R8Rain.folder.Name = "EveningRain"
		R8Rain.folder.Parent = Workspace
		local cap = math.min(48, (state.ambience and state.ambience.weatherCap) or 48)
		for i = 1, cap do
			local part = Instance.new("Part")
			part.Name = "RainStreak"
			part.Size = Vector3.new(0.07, 1.6, 0.07)
			part.Color = Color3.fromRGB(165, 195, 225)
			part.Material = Enum.Material.Glass
			part.Transparency = 0.45
			part.Anchored = true; part.CanCollide = false
			part.CanQuery = false; part.CanTouch = false; part.CastShadow = false
			-- street + in front of the front windows (z 36..68)
			part.CFrame = CFrame.new(-58 + (i * 41 % 116), 4 + (i * 13 % 16), 36 + (i * 29 % 32))
			part.Parent = R8Rain.folder
			R8Rain.parts[i] = part
		end
	end
	local dt = math.min(0.1, now - (R8Rain.lastAt or now))
	R8Rain.lastAt = now
	local speed = reducedMotion() and 8 or 21
	local visible = reducedMotion() and 14 or #R8Rain.parts
	for i, part in ipairs(R8Rain.parts) do
		part.Transparency = i <= visible and 0.45 or 1
		if i <= visible then
			local pos = part.Position
			local y = pos.Y - speed * dt
			if y < 0.4 then y = 15 + (i * 7 % 6) end
			part.CFrame = CFrame.new(pos.X + dt * 1.8, y, pos.Z)
		end
	end
end
RunService.RenderStepped:Connect(function() updateRain(tick()) end)

---------------------------------------------------------------- DRIVE HUD (permanently OFF)
-- Bobby Jan 1 2027: vehicles are parked decoration only. The drive
-- HUD/pedals below are hard-gated off and DriveInput is never fired,
-- whatever state arrives; kept only so old layouts cannot revive it.
local VEHICLES_DRIVEABLE = false
local driveRoot = make("Frame", { Name = "DriveRoot",
	Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
	Visible = false, ZIndex = 25 }, gui)
local drivePanel = make("Frame", { Name = "DrivePanel",
	Size = UDim2.new(0, 560, 0, 58), Position = UDim2.new(0.5, -280, 1, -176),
	BackgroundColor3 = Color3.fromRGB(46, 34, 28), BackgroundTransparency = 0.12,
	ZIndex = 26 }, driveRoot)
corner(drivePanel, 14)
local driveSpeed = label(drivePanel, "PARKED", UDim2.new(0, 120, 0, 58),
	UDim2.new(0, 14, 0, 0), 24, Color3.fromRGB(255, 220, 150))
driveSpeed.ZIndex = 27
local driveHint = label(drivePanel, "Scooters are parked decoration - walk your delivery",
	UDim2.new(0, 300, 0, 58), UDim2.new(0, 140, 0, 0), 16,
	Color3.fromRGB(250, 243, 228))
driveHint.ZIndex = 27
local driveExitBtn = button(drivePanel, "PARKED", UDim2.new(0, 104, 0, 44),
	UDim2.new(1, -116, 0, 7), Color3.fromRGB(164, 52, 42), 19)
driveExitBtn.Name = "DriveExitBtn"; driveExitBtn.ZIndex = 27
local driveExitRequested = false
driveExitBtn.MouseButton1Click:Connect(function() driveExitRequested = true end)
local driveTouch = {}
local drivePedals = {} -- ROUND 6: hidden for passengers
local function pedal(name, text, size, pos, bg, flag)
	local b = button(driveRoot, text, size, pos, bg, 20)
	b.Name = name; b.ZIndex = 26; b.BackgroundTransparency = 0.18
	b.Visible = false -- parked decoration: pedals permanently off
	drivePedals[flag] = b
	b.MouseButton1Down:Connect(function() driveTouch[flag] = true end)
	if b.MouseButton1Up then b.MouseButton1Up:Connect(function() driveTouch[flag] = false end) end
	if b.MouseLeave then b.MouseLeave:Connect(function() driveTouch[flag] = false end) end
	return b
end
pedal("DriveLeftBtn", "<", UDim2.new(0, 88, 0, 88),
	UDim2.new(0, 22, 1, -300), Color3.fromRGB(90, 70, 54), "left")
pedal("DriveRightBtn", ">", UDim2.new(0, 88, 0, 88),
	UDim2.new(0, 124, 1, -300), Color3.fromRGB(90, 70, 54), "right")
pedal("DriveGasBtn", "PARKED", UDim2.new(0, 132, 0, 132),
	UDim2.new(1, -162, 1, -330), Color3.fromRGB(74, 116, 66), "gas")
pedal("DriveBrakeBtn", "PARKED", UDim2.new(0, 132, 0, 96),
	UDim2.new(1, -162, 1, -460), Color3.fromRGB(164, 52, 42), "brakeRev")
local driveKeys = {}
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	driveKeys[input.KeyCode] = true
end)
UserInputService.InputEnded:Connect(function(input)
	driveKeys[input.KeyCode] = false
end)
pcall(function()
	UserInputService.WindowFocusReleased:Connect(function()
		driveKeys, driveTouch = {}, {} -- never drive on stuck keys
	end)
end)
local driveAcc, driveWas, driveLastKey = 0, false, nil
RunService.RenderStepped:Connect(function(dt)
	if not VEHICLES_DRIVEABLE then
		driveRoot.Visible = false
		for _, b in pairs(drivePedals) do b.Visible = false end
		return -- parked decoration: no drive HUD, no DriveInput, ever
	end
	local veh = state and state.vehicle
	local driving = type(veh) == "table" and veh.driving == true
	local riding = type(veh) == "table" and veh.passenger == true
	driveRoot.Visible = driving or riding
	for _, b in pairs(drivePedals) do b.Visible = driving end
	if (driving or riding) and not driveWas then
		driveAcc = 1; driveLastKey = nil
	end
	if not (driving or riding) and driveWas then
		driveKeys, driveTouch = {}, {}
		driveExitRequested = false
	end
	driveWas = driving or riding
	if not (driving or riding) then return end
	local mph = math.floor((tonumber(veh.speed) or 0) * 0.68 + 0.5)
	local txt = mph .. " mph"
	if driveSpeed.Text ~= txt then driveSpeed.Text = txt end
	if riding then
		local hint = "Scooters are parked decoration - walk your delivery"
		if driveHint.Text ~= hint then driveHint.Text = hint end
	elseif type(veh.delivery) == "table" and veh.delivery.label then
		local hint = "DELIVER: " .. tostring(veh.delivery.label)
		if driveHint.Text ~= hint then driveHint.Text = hint end
	end
	if driveExitRequested then
		driveExitRequested = false
		fire("DriveInput", 0, 0, "exit", false)
		return
	end
	local function keyDown(...)
		for _, k in ipairs({ ... }) do if driveKeys[k] then return true end end
		return false
	end
	local throttle, steer, brake = 0, 0, false
	if keyDown(Enum.KeyCode.W, Enum.KeyCode.Up) or driveTouch.gas then
		throttle = 1
	elseif keyDown(Enum.KeyCode.S, Enum.KeyCode.Down) or driveTouch.brakeRev then
		throttle = -1
	end
	if keyDown(Enum.KeyCode.D, Enum.KeyCode.Right) or driveTouch.right then
		steer = 1
	elseif keyDown(Enum.KeyCode.A, Enum.KeyCode.Left) or driveTouch.left then
		steer = -1
	end
	if keyDown(Enum.KeyCode.Space) then brake = true end
	if riding then throttle, steer, brake = 0, 0, false end
	local key = throttle .. "|" .. steer .. "|" .. tostring(brake)
	driveAcc += (dt or 0.016)
	if key ~= driveLastKey or driveAcc >= 0.15 then
		driveLastKey = key
		driveAcc = 0
		fire("DriveInput", throttle, steer, nil, brake)
	end
end)

---------------------------------------------------------------- REMOTES
task.spawn(function()
	local folder = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
		-- Duplicate folders (stale place / script re-run) made
		-- WaitForChild bind the wrong one and state never arrived.
		-- Poll briefly for the folder holding every required remote;
		-- fall back to the most complete one seen.
		local required = { "TakeShift", "LeaveShift", "FinishShift", "PizzaAction", "BuyUpgrade", "StateUpdate", "Toast", "PizzaFX", "OpenPanel", "SetSoundPrefs", "SetSettings", "DriveInput", "CoopInvite", "CoopRespond", "CoopLeave", "PizzaStrokeBatch" }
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
	if not folder then banner.Text = "Waiting for server..."; return end
	remotes = {}
	for _, name in ipairs({ "TakeShift", "LeaveShift", "FinishShift", "PizzaAction",
		"BuyUpgrade", "StateUpdate", "Toast", "PizzaFX", "OpenPanel", "SetSoundPrefs", "SetSettings",
		"DriveInput", "CoopInvite", "CoopRespond", "CoopLeave", "PizzaStrokeBatch" }) do
		remotes[name] = folder:WaitForChild(name, 5)
	end
	if remotes.StateUpdate then
		remotes.StateUpdate.OnClientEvent:Connect(function(payload)
			state = payload; refresh()
		end)
	end
	if remotes.Toast then
		remotes.Toast.OnClientEvent:Connect(function(msg)
			msg = tostring(msg)
			if string.find(msg, "GOAL DONE", 1, true) or string.find(msg, "Level up", 1, true)
				or string.find(msg, "complete!", 1, true) then
				playSound("success")
			elseif string.find(msg, "RAW", 1, true) or string.find(msg, "tore", 1, true)
				or string.find(msg, "not on this ticket", 1, true) then
				playSound("error", 0.8)
			end
			showToast(msg)
		end)
	end
	if remotes.PizzaFX then
		remotes.PizzaFX.OnClientEvent:Connect(function(who, kind, earned, grade, grades)
			if kind == "serve" and who == player and earned then
				playSound("verb_serve")
				showPopup(string.format("+%d coins  -  grade %d", earned, grade or 0), GREEN)
				if type(grades) == "table" then
					breakdownLbl.Visible = true; breakdownLbl.Text = string.format(
						"dough %d  sauce %d  cheese %d  toppings %d  bake %d  box %d",
						math.floor(grades.dough or 60), math.floor(grades.sauce or 60),
						math.floor(grades.cheese or 60), math.floor(grades.toppings or 60),
						math.floor(grades.bake or 60), math.floor(grades.box or 70))
					breakdownUntil = tick() + 4.5
				end
			end
			if kind == "ovenIn" and who == player then playSound("verb_oven_in") end
			if kind == "ovenOut" and who == player then playSound("verb_oven_out") end
			if kind == "serve" then banner.Text = "SERVED! Next ticket up."
			elseif kind == "ovenIn" then banner.Text = "In the oven - prep the next pizza."
			elseif kind == "ovenOut" then banner.Text = "Out of the oven - box it at the pass." end
		end)
	end
	if remotes.PizzaStrokeBatch then
		remotes.PizzaStrokeBatch.OnClientEvent:Connect(applyCoopBatch)
	end
	if remotes.OpenPanel then
		remotes.OpenPanel.OnClientEvent:Connect(function(which)
			if settings._closeModals then settings._closeModals() end
			if which == "shifts" then rebuildShifts(); shiftsPanel.Visible = true
			elseif which == "shop" then rebuildShop(); shopPanel.Visible = true
			elseif which == "trophies" then rebuildTrophies(); trophyPanel.Visible = true end
		end)
	end
end)
banner.Text = "Welcome to Nonna's. UPGRADES Counter & Queue (350 starter), then TAKE A JOB for your first shift."
if not imgOk then
	showToast("EditableImage unavailable - pizza canvas uses fallback discs. Enable Mesh/Image APIs for the crisp version.")
end

-- SPAWN-FIX: if a published place has streaming ON despite the file,
-- keep requesting the area around the player (hub + teleported site).
task.spawn(function()
	while true do
		pcall(function()
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and game:GetService("Workspace").StreamingEnabled then game:GetService("Workspace"):RequestStreamAroundAsync(hrp.Position, 8) end
		end)
		task.wait(4)
	end
end)

-- ===== REF-BAR PASS (2026-12-31, Bobby sand-sim reference) =====
-- Chunky tutorial step card (top-centre, mirrors the live objective),
-- compass pill, hold ring, objective card (no board trail),
-- floating coin gains, close-up gloved-hand viewmodel when zoomed in,
-- and a vibrant chunky restyle of existing buttons/panels.
-- No new buttons, no economy, LMB/hold-E rules untouched.
;(function()
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local Workspace = game:GetService("Workspace")
	local player = Players.LocalPlayer
	local CFG = {
		kind = "pizza", symbol = "●",
		accent = Color3.fromRGB(255, 92, 72),
		title = "Tap TAKE A JOB",
		hint = "Pick a QUICK shift - scroll in close for your peel",
		steps = 8, npc = "Nonna Rosa",
		dialogue = {
			{ "Nonna Rosa", "Benvenuto! UPGRADES Counter & Queue with your 350 starter coins, then TAKE A JOB for your first shift." },
			{ "Nonna Rosa", "Left Mouse works the prep table. Hold E at prompts. Golden oven zone = best tips." },
			{ "Nonna Rosa", "When you are rich, open CREW on the left rail and hire help. Stars and stats do not lie." },
		},
		roles = { "Prep", "Oven", "Counter" },
		workers = {
			{ id = "w1", name = "Marco the Prepper", stars = 2, speed = 55, skill = 48, stamina = 70, cost = 2000, wage = 18, earn = 26, best = "Prep" },
			{ id = "w2", name = "Sofia the Baker", stars = 3, speed = 72, skill = 78, stamina = 64, cost = 6000, wage = 42, earn = 64, best = "Oven" },
			{ id = "w3", name = "Enzo the Maestro", stars = 5, speed = 90, skill = 94, stamina = 88, cost = 18000, wage = 110, earn = 175, best = "Counter" },
		},
	}
	local pgui = player:WaitForChild("PlayerGui")
	if pgui:FindFirstChild("RefBarGui") then return end
	local gui = Instance.new("ScreenGui")
	gui.Name = "RefBarGui"; gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false; gui.DisplayOrder = 40; gui.Parent = pgui
	local WHITE = Color3.fromRGB(255, 255, 255)
	local GOLD = Color3.fromRGB(255, 205, 64)
	local function corner(parent, r)
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = parent
	end
	local function stroke(parent, color, thick)
		local s = Instance.new("UIStroke"); s.Color = color
		s.Thickness = thick; s.Parent = parent; return s
	end
	local function label(parent, text, size, pos, textSize, color, align)
		local l = Instance.new("TextLabel")
		l.Text = text; l.Size = size; l.Position = pos
		l.BackgroundTransparency = 1; l.BorderSizePixel = 0
		l.TextColor3 = color or WHITE; l.Font = Enum.Font.GothamBlack
		l.TextSize = textSize; l.TextWrapped = true
		l.TextXAlignment = align or Enum.TextXAlignment.Left
		l.TextYAlignment = Enum.TextYAlignment.Center
		l.TextStrokeTransparency = 0.45; l.Parent = parent
		return l
	end
	-- tutorial step card
	local card = Instance.new("Frame")
	card.Name = "RefBarTutorialCard"
	card.AnchorPoint = Vector2.new(1, 0)
	card.Position = UDim2.new(1, -14, 0, 128) -- workb objective card top-right
	card.Size = UDim2.new(0, 308, 0, 96)
	card.BackgroundColor3 = Color3.fromRGB(24, 34, 74)
	card.BorderSizePixel = 0; card.Parent = gui
	corner(card, 18); stroke(card, WHITE, 3.5)
	pcall(function()
		local cap = Instance.new("UISizeConstraint")
		cap.MinSize = Vector2.new(308, 96); cap.MaxSize = Vector2.new(308, 96)
		cap.Parent = card
		local grad = Instance.new("UIGradient")
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(38, 56, 118)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(24, 34, 74)),
		})
		grad.Rotation = 18; grad.Parent = card
	end)
	local stepPill = Instance.new("Frame")
	stepPill.Position = UDim2.new(0, 64, 0, -11); stepPill.Size = UDim2.new(0, 210, 0, 24)
	stepPill.BackgroundColor3 = Color3.fromRGB(255, 170, 32)
	stepPill.BorderSizePixel = 0; stepPill.Parent = card
	corner(stepPill, 12); stroke(stepPill, WHITE, 2.5)
	local stepLabel = label(stepPill, "OBJECTIVE - STEP 1 OF " .. CFG.steps, UDim2.new(1, 0, 1, 0),
		UDim2.new(0, 0, 0, 0), 13, Color3.fromRGB(70, 38, 0), Enum.TextXAlignment.Center)
	local iconCircle = Instance.new("Frame")
	iconCircle.Position = UDim2.new(0, 10, 0, 14); iconCircle.Size = UDim2.new(0, 44, 0, 44)
	iconCircle.BackgroundColor3 = CFG.accent; iconCircle.BorderSizePixel = 0
	iconCircle.Parent = card
	corner(iconCircle, 25); stroke(iconCircle, WHITE, 3)
	label(iconCircle, CFG.symbol, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
		26, WHITE, Enum.TextXAlignment.Center)
	local titleLabel = label(card, CFG.title, UDim2.new(0, 142, 0, 44),
		UDim2.new(0, 64, 0, 6), 16, WHITE)
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	local subLabel = label(card, CFG.hint, UDim2.new(0, 142, 0, 30),
		UDim2.new(0, 64, 0, 50), 11, Color3.fromRGB(190, 210, 255))
	local progPill = Instance.new("Frame")
	progPill.AnchorPoint = Vector2.new(0, 0)
	progPill.Position = UDim2.new(0, 10, 1, -30); progPill.Size = UDim2.new(0, 110, 0, 22)
	progPill.BackgroundColor3 = Color3.fromRGB(46, 204, 96)
	progPill.BorderSizePixel = 0; progPill.Parent = card
	corner(progPill, 14); stroke(progPill, WHITE, 2.5)
	local progLabel = label(progPill, "START", UDim2.new(1, -6, 1, 0),
		UDim2.new(0, 3, 0, 0), 12, WHITE, Enum.TextXAlignment.Center)
	-- compass pill (top right)
	local compass = Instance.new("Frame")
	compass.Name = "RefBarCompass"; compass.AnchorPoint = Vector2.new(0, 0)
	compass.AnchorPoint = Vector2.new(1, 0)
	compass.Position = UDim2.new(1, -336, 0, 140); compass.Size = UDim2.new(0, 168, 0, 38) -- left of objective card
	compass.BackgroundColor3 = Color3.fromRGB(28, 38, 84)
	compass.BackgroundTransparency = 0.12; compass.BorderSizePixel = 0
	compass.ClipsDescendants = true; compass.Parent = gui
	corner(compass, 16); stroke(compass, WHITE, 2.5)
	local compassLetters = {}
	local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
	for i, d in ipairs(dirs) do
		compassLetters[i] = label(compass, d, UDim2.new(0, 42, 1, 0),
			UDim2.new(0, 0, 0, 0), d == "N" and 19 or 14,
			d == "N" and GOLD or WHITE, Enum.TextXAlignment.Center)
	end
	local compassTick = label(compass, "v", UDim2.new(0, 20, 0, 14),
		UDim2.new(0.5, -10, 0, -3), 12, GOLD, Enum.TextXAlignment.Center)
	compassTick.ZIndex = 3
	-- hold ring (centre, while LMB held)
	local ring = Instance.new("Frame")
	ring.Name = "RefBarHoldRing"; ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.new(0.5, 0, 0.5, 0); ring.Size = UDim2.new(0, 86, 0, 86)
	ring.BackgroundTransparency = 1; ring.BorderSizePixel = 0
	ring.Visible = false; ring.Parent = gui
	corner(ring, 43)
	local ringStroke = stroke(ring, GOLD, 5)
	label(ring, "+", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, -2),
		22, WHITE, Enum.TextXAlignment.Center)
	local holdLabel = label(gui, "HOLD", UDim2.new(0, 120, 0, 24),
		UDim2.new(0.5, -60, 0.5, 52), 14, GOLD, Enum.TextXAlignment.Center)
	holdLabel.Visible = false
	-- objective / money mirroring
	local objectiveSrc, moneySrc = nil, nil
	local lastObjective, step, lastCoins = "", 1, nil
	local function findSources()
		objectiveSrc, moneySrc = nil, nil
		local bestObj = 0
		for _, d in ipairs(pgui:GetDescendants()) do
			if d:IsA("TextLabel") and not d:IsDescendantOf(gui) then
				local t = d.Text or ""
				if d.Name == "Objective" or string.sub(t, 1, 5) == "Next:"
					or string.sub(t, 1, 6) == "START:" then
					if #t > bestObj then bestObj = #t; objectiveSrc = d end
				end
				if string.match(t, "^%$[%d,]+") or string.match(t, "^Coins:? [%d,]+$")
					or (string.match(t, "^[%d,]+$") and d.AbsolutePosition
						and d.AbsolutePosition.Y < 130
						and d.AbsolutePosition.X < 460) then
					moneySrc = d
				end
			end
		end
	end
	local function parseCoins(t)
		local n = string.match(t or "", "[%d,]+")
		if not n then return nil end
		return tonumber((string.gsub(n, ",", "")))
	end
	-- floating gains in the world
	local gains = {}
	local function floatGain(delta)
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local anchor = Instance.new("Part")
		anchor.Name = "RefBarGain"; anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.CFrame = CFrame.new(hrp.Position + Vector3.new(0, 4.2, 0))
		anchor.Transparency = 1; anchor.Anchored = true
		anchor.CanCollide = false; anchor.CanQuery = false; anchor.CanTouch = false
		anchor.CastShadow = false; anchor.Parent = Workspace
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(240, 64); bb.AlwaysOnTop = true
		bb.MaxDistance = 120; bb.Parent = anchor
		local t = Instance.new("TextLabel")
		t.Size = UDim2.new(1, 0, 1, 0); t.BackgroundTransparency = 1
		t.Text = (delta > 0 and "+$" or "-$") .. tostring(math.abs(delta))
		t.TextColor3 = delta > 0 and GOLD or Color3.fromRGB(255, 120, 96)
		t.Font = Enum.Font.GothamBlack; t.TextSize = 40
		t.TextStrokeTransparency = 0.15; t.Parent = bb
		gains[#gains + 1] = { part = anchor, t0 = os.clock(), label = t }
	end
	-- trail parts (hub trail retired with the shift board; kept hidden)
	-- CHEVRON TRAIL (Bobby: arrows, not blocks): each marker is two
	-- angled bars forming a > that flows toward the target.
	local trailParts = {}
	for i = 1, 14 do
		local chev = {}
		for _, side in ipairs({ "l", "r" }) do
			local p = Instance.new("Part")
			p.Name = "RefBarChevron"; p.Size = Vector3.new(0.62, 0.34, 2.15)
			p.Color = Color3.fromRGB(64, 255, 110); p.Material = Enum.Material.Neon
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false
			chev[side] = p
		end
		trailParts[i] = chev
	end
	local beam = Instance.new("Part")
	beam.Name = "RefBarBeam"; beam.Shape = Enum.PartType.Cylinder
	beam.Size = Vector3.new(26, 2.6, 2.6); beam.Color = GOLD
	beam.Material = Enum.Material.Neon; beam.Transparency = 0.72
	beam.Anchored = true; beam.CanCollide = false; beam.CanQuery = false
	beam.CanTouch = false; beam.CastShadow = false
	local diamond = Instance.new("Part")
	diamond.Name = "RefBarMarker"; diamond.Size = Vector3.new(2.2, 2.2, 2.2)
	diamond.Color = Color3.fromRGB(255, 170, 32); diamond.Material = Enum.Material.Neon
	diamond.Anchored = true; diamond.CanCollide = false; diamond.CanQuery = false
	diamond.CanTouch = false; diamond.CastShadow = false
	-- close-up viewmodel: gloved hand + themed tool + carry prop
	local vm = Instance.new("Model"); vm.Name = "RefBarViewmodel"
	local vmParts = {}
	local function vmPart(name, size, color, mat, shape, lx, ly, lz, rx, ry, rz)
		local p = Instance.new(shape == "Wedge" and "WedgePart" or "Part")
		p.Name = name; p.Size = size; p.Color = color
		p.Material = mat or Enum.Material.SmoothPlastic
		if shape == "Ball" then p.Shape = Enum.PartType.Ball
		elseif shape == "Cyl" then p.Shape = Enum.PartType.Cylinder end
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false; p.Parent = vm
		vmParts[#vmParts + 1] = { p = p, off = CFrame.new(lx, ly, lz)
			* CFrame.Angles(rx or 0, ry or 0, rz or 0) }
		return p
	end
	local GLOVE = Color3.fromRGB(255, 176, 64)
	local SLEEVE = Color3.fromRGB(64, 130, 255)
	-- right gloved hand + cuff + sleeve (bottom right, big like the ref)
	vmPart("VmSleeve", Vector3.new(0.62, 0.62, 1.5), SLEEVE, Enum.Material.Fabric, "Cyl", 1.55, -1.28, -1.15, 0, 1.15, 0)
	vmPart("VmCuff", Vector3.new(0.78, 0.78, 0.5), Color3.fromRGB(214, 110, 44), Enum.Material.Fabric, "Cyl", 1.28, -1.12, -1.72, 0, 1.15, 0)
	vmPart("VmPalm", Vector3.new(0.78, 0.42, 1.05), GLOVE, Enum.Material.Fabric, "Ball", 1.08, -0.98, -2.25, -0.35, 0.15, 0)
	for i = 0, 3 do
		vmPart("VmFinger", Vector3.new(0.17, 0.17, 0.62), GLOVE, Enum.Material.Fabric, "Cyl",
			0.82 + i * 0.19, -0.88 - ((i == 0 or i == 3) and 0.07 or 0), -2.85, 0, math.pi / 2, 0)
	end
	vmPart("VmThumb", Vector3.new(0.19, 0.19, 0.55), GLOVE, Enum.Material.Fabric, "Cyl", 0.66, -0.95, -2.45, 0, 2.2, 0)
	-- left carry prop (bucket/can/bag/bowl/logs by game)
	if CFG.kind == "paint" then
		vmPart("VmCan", Vector3.new(0.95, 0.95, 0.95), Color3.fromRGB(0, 176, 168), Enum.Material.Metal, "Cyl", -1.35, -1.25, -2.1, 0, 0, math.pi / 2)
		vmPart("VmCanPaint", Vector3.new(0.16, 0.8, 0.8), Color3.fromRGB(255, 92, 72), Enum.Material.SmoothPlastic, "Cyl", -1.35, -0.82, -2.1, 0, 0, math.pi / 2)
		vmPart("VmCanBand", Vector3.new(0.4, 1.0, 1.0), Color3.fromRGB(255, 240, 214), Enum.Material.SmoothPlastic, "Cyl", -1.35, -1.3, -2.1, 0, 0, math.pi / 2)
	elseif CFG.kind == "pizza" then
		vmPart("VmBowl", Vector3.new(0.55, 1.25, 1.25), Color3.fromRGB(226, 56, 44), Enum.Material.Metal, "Cyl", -1.35, -1.3, -2.1, 0, 0, math.pi / 2)
		vmPart("VmSauce", Vector3.new(0.16, 1.05, 1.05), Color3.fromRGB(196, 52, 44), Enum.Material.SmoothPlastic, "Cyl", -1.35, -1.02, -2.1, 0, 0, math.pi / 2)
		vmPart("VmBasilLeaf", Vector3.new(0.4, 0.14, 0.55), Color3.fromRGB(64, 200, 92), Enum.Material.Grass, "Ball", -1.2, -0.9, -2.0, 0.4, 0.6, 0)
	elseif CFG.kind == "trash" then
		vmPart("VmBag", Vector3.new(1.15, 1.25, 1.15), Color3.fromRGB(38, 170, 100), Enum.Material.Fabric, "Ball", -1.35, -1.3, -2.1)
		vmPart("VmBagTie", Vector3.new(0.4, 0.45, 0.4), Color3.fromRGB(255, 214, 64), Enum.Material.Fabric, "Ball", -1.35, -0.62, -2.1)
		vmPart("VmBagCan", Vector3.new(0.5, 0.34, 0.34), Color3.fromRGB(210, 220, 228), Enum.Material.Metal, "Cyl", -1.05, -0.85, -1.95, 0, 0, 0.8)
	elseif CFG.kind == "logging" then
		for i = 0, 2 do
			vmPart("VmLog", Vector3.new(1.5, 0.42, 0.42), Color3.fromRGB(150, 96, 54), Enum.Material.Wood, "Cyl",
				-1.35, -1.45 + (i == 2 and 0.4 or 0), -2.1 + (i % 2) * 0.45, 0, 0.25, 0)
			vmPart("VmLogEnd", Vector3.new(0.1, 0.38, 0.38), Color3.fromRGB(240, 204, 150), Enum.Material.Wood, "Cyl",
				-0.62, -1.45 + (i == 2 and 0.4 or 0), -2.28 + (i % 2) * 0.45, 0, 0.25, 0)
		end
	elseif CFG.kind == "snow" then
		vmPart("VmBucket", Vector3.new(0.95, 0.95, 0.95), Color3.fromRGB(0, 176, 200), Enum.Material.Metal, "Cyl", -1.35, -1.25, -2.1, 0, 0, math.pi / 2)
		vmPart("VmSalt", Vector3.new(0.2, 0.8, 0.8), WHITE, Enum.Material.Snow, "Cyl", -1.35, -0.8, -2.1, 0, 0, math.pi / 2)
		vmPart("VmBucketBand", Vector3.new(0.36, 1.0, 1.0), Color3.fromRGB(255, 92, 72), Enum.Material.SmoothPlastic, "Cyl", -1.35, -1.32, -2.1, 0, 0, math.pi / 2)
	end
	-- themed tool in the right hand
	if CFG.kind == "paint" then
		vmPart("VmRollerHandle", Vector3.new(0.16, 0.16, 0.95), Color3.fromRGB(52, 60, 72), Enum.Material.Metal, "Cyl", 1.02, -0.82, -3.0, 0, math.pi / 2, 0)
		vmPart("VmRollerFrame", Vector3.new(0.1, 0.55, 0.1), Color3.fromRGB(190, 205, 218), Enum.Material.Metal, nil, 0.72, -0.62, -3.35)
		vmPart("VmRoller", Vector3.new(1.15, 0.52, 0.52), Color3.fromRGB(255, 244, 230), Enum.Material.Fabric, "Cyl", 0.72, -0.32, -3.35)
		vmPart("VmRollerPaint", Vector3.new(0.55, 0.56, 0.56), Color3.fromRGB(255, 92, 72), Enum.Material.Fabric, "Cyl", 0.5, -0.32, -3.35)
	elseif CFG.kind == "pizza" then
		vmPart("VmPeelHandle", Vector3.new(0.15, 0.15, 1.5), Color3.fromRGB(186, 108, 54), Enum.Material.Wood, "Cyl", 1.0, -0.85, -3.1, 0, math.pi / 2, 0)
		vmPart("VmPeel", Vector3.new(0.1, 1.35, 1.35), Color3.fromRGB(226, 168, 104), Enum.Material.Wood, "Cyl", 0.85, -0.55, -4.05, 0, 0, math.pi / 2)
		vmPart("VmMiniPizza", Vector3.new(0.14, 1.05, 1.05), Color3.fromRGB(255, 206, 84), Enum.Material.SmoothPlastic, "Cyl", 0.85, -0.46, -4.05, 0, 0, math.pi / 2)
		vmPart("VmMiniPep", Vector3.new(0.18, 0.3, 0.3), Color3.fromRGB(196, 52, 44), Enum.Material.SmoothPlastic, "Cyl", 0.65, -0.38, -3.9, 0, 0, math.pi / 2)
		vmPart("VmMiniPep", Vector3.new(0.18, 0.3, 0.3), Color3.fromRGB(196, 52, 44), Enum.Material.SmoothPlastic, "Cyl", 1.05, -0.38, -4.25, 0, 0, math.pi / 2)
	elseif CFG.kind == "trash" then
		vmPart("VmGrabShaft", Vector3.new(0.14, 0.14, 1.9), Color3.fromRGB(52, 140, 255), Enum.Material.Metal, "Cyl", 1.0, -0.82, -3.35, 0, math.pi / 2, 0)
		vmPart("VmClawL", Vector3.new(0.13, 0.13, 0.85), Color3.fromRGB(255, 170, 32), Enum.Material.Metal, "Cyl", 0.82, -0.72, -4.55, 0, math.pi / 2 - 0.42, 0)
		vmPart("VmClawR", Vector3.new(0.13, 0.13, 0.85), Color3.fromRGB(255, 170, 32), Enum.Material.Metal, "Cyl", 1.18, -0.72, -4.55, 0, math.pi / 2 + 0.42, 0)
		vmPart("VmClawCupL", Vector3.new(0.34, 0.34, 0.34), Color3.fromRGB(255, 92, 72), Enum.Material.Rubber, "Ball", 0.66, -0.72, -4.9)
		vmPart("VmClawCupR", Vector3.new(0.34, 0.34, 0.34), Color3.fromRGB(255, 92, 72), Enum.Material.Rubber, "Ball", 1.34, -0.72, -4.9)
	elseif CFG.kind == "logging" then
		vmPart("VmAxeHandle", Vector3.new(0.17, 0.17, 1.9), Color3.fromRGB(186, 108, 54), Enum.Material.Wood, "Cyl", 1.02, -0.7, -3.3, -0.5, math.pi / 2, 0)
		vmPart("VmAxeHead", Vector3.new(0.85, 0.62, 0.2), Color3.fromRGB(190, 205, 218), Enum.Material.Metal, "Wedge", 0.78, -0.08, -4.05, 0, 0.4, -0.5)
		vmPart("VmAxeEdge", Vector3.new(0.5, 0.66, 0.1), WHITE, Enum.Material.Metal, nil, 0.52, -0.02, -4.18, 0, 0.4, -0.5)
	elseif CFG.kind == "snow" then
		vmPart("VmShovelShaft", Vector3.new(0.15, 0.15, 1.7), Color3.fromRGB(186, 108, 54), Enum.Material.Wood, "Cyl", 1.0, -0.8, -3.2, 0, math.pi / 2, 0)
		vmPart("VmShovelBlade", Vector3.new(1.05, 0.16, 1.15), Color3.fromRGB(255, 196, 32), Enum.Material.Metal, nil, 0.92, -0.72, -4.35, 0.35, 0, 0)
		vmPart("VmShovelLip", Vector3.new(1.05, 0.42, 0.14), Color3.fromRGB(255, 150, 32), Enum.Material.Metal, nil, 0.92, -0.55, -4.88, 0.35, 0, 0)
		vmPart("VmSnowMound", Vector3.new(0.85, 0.42, 0.85), WHITE, Enum.Material.Snow, "Ball", 0.92, -0.5, -4.3)
	end
	-- vibrant chunky restyle of existing UI (buttons + big panels)
	local function boost(color)
		local r, g, b = color.R, color.G, color.B
		local mx = math.max(r, g, b); local mn = math.min(r, g, b)
		if mx - mn < 0.02 then
			-- grey-brown panels go warm navy/teal instead of staying sad
			return Color3.fromRGB(38, 64, 110)
		end
		local mid = (mx + mn) / 2
		local function ch(v)
			local nv = mid + (v - mid) * 1.55
			return math.clamp(nv * 1.12 + 0.03, 0, 1)
		end
		return Color3.new(ch(r), ch(g), ch(b))
	end
	local function restyle()
		for _, d in ipairs(pgui:GetDescendants()) do
			if not d:IsDescendantOf(gui) then
				pcall(function()
					if d:IsA("TextButton") and not d:GetAttribute("RefBarStyled") then
						d:SetAttribute("RefBarStyled", true)
						d.BorderSizePixel = 0
						if d.BackgroundTransparency < 0.6 then
							d.BackgroundColor3 = boost(d.BackgroundColor3)
						end
						if not d:FindFirstChildOfClass("UICorner") then corner(d, 14) end
						if not d:FindFirstChildOfClass("UIStroke") then
							stroke(d, Color3.fromRGB(255, 255, 255), 2.5)
						end
						d.TextStrokeTransparency = math.min(d.TextStrokeTransparency, 0.5)
					elseif d:IsA("Frame") and not d:GetAttribute("RefBarStyled")
						and d.BackgroundTransparency < 0.45
						and d.AbsoluteSize.X > 200 and d.AbsoluteSize.Y > 130 then
						d:SetAttribute("RefBarStyled", true)
						d.BorderSizePixel = 0
						d.BackgroundColor3 = boost(d.BackgroundColor3)
						if not d:FindFirstChildOfClass("UIStroke") then
							stroke(d, Color3.fromRGB(255, 214, 120), 2.5)
						end
					end
				end)
			end
		end
	end
	-- keeper bob (client-local, no server anim loop)
	local keepers = {}
	local function collectKeepers()
		keepers = {}
		local market = Workspace:FindFirstChild("RefBarMarket")
		if not market then
			for _, d in ipairs(Workspace:GetDescendants()) do
				if d.Name == "RefBarMarket" then market = d; break end
			end
		end
		if not market then return end
		for _, m in ipairs(market:GetChildren()) do
			if m.Name == "RefBarKeeper" then
				local parts = {}
				for _, p in ipairs(m:GetDescendants()) do
					if p:IsA("BasePart") then
						parts[#parts + 1] = { p = p, cf = p.CFrame }
					end
				end
				keepers[#keepers + 1] = { parts = parts, phase = #keepers * 1.7 }
			end
		end
	end
	local mouseDown, mouseDownAt = false, 0
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not processed then
			mouseDown = true; mouseDownAt = os.clock()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			mouseDown = false
		end
	end)
	findSources(); restyle(); collectKeepers()
	local slowT, styleT = 0, 0
	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		local cam = Workspace.CurrentCamera
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		-- compass (hidden on narrow screens: card + HUD own the top)
		compass.Visible = cam ~= nil and cam.ViewportSize.X >= 1150
		if cam then
			local look = cam.CFrame.LookVector
			local yawDeg = math.deg(math.atan2(-look.X, -look.Z))
			for i, lbl in ipairs(compassLetters) do
				local off = ((i - 1) * 45 - yawDeg + 540) % 360 - 180
				lbl.Position = UDim2.new(0.5, off * 0.92 - 21, 0, 0)
				lbl.Visible = math.abs(off) < 95
			end
		end
		-- hold ring
		ring.Visible = mouseDown; holdLabel.Visible = mouseDown
		if mouseDown then
			local held = math.min(now - mouseDownAt, 1.2)
			ringStroke.Thickness = 5 + held * 7
			local s = 86 - held * 14
			ring.Size = UDim2.new(0, s, 0, s)
		end
		-- slow polls: objective mirror, coins, restyle, keepers
		slowT += dt or 0.016; styleT += dt or 0.016
		if slowT > 0.3 then
			slowT = 0
			-- workb stuck-panel guard (tycoon black-box class): any empty
			-- text element with a visible background is an empty bar/backdrop
			-- at spawn -- hide it; restore the moment real text arrives.
			for _, d in ipairs(pgui:GetDescendants()) do
				if (d:IsA("TextLabel") or d:IsA("TextButton"))
					and not d:IsDescendantOf(gui) then
					pcall(function()
						if (d.Text or "") == "" and d.BackgroundTransparency < 0.85 and d.Visible then
							d.Visible = false; d:SetAttribute("WorkBHidden", true)
						elseif (d.Text or "") ~= "" and d:GetAttribute("WorkBHidden") and not d.Visible then
							d.Visible = true; d:SetAttribute("WorkBHidden", false)
						end
					end)
				end
			end
			if objectiveSrc and CFG.kind ~= "trash" then
				objectiveSrc.Visible = false -- tutorial card is the one objective
			end
			if not objectiveSrc or not objectiveSrc.Parent
				or not moneySrc or not moneySrc.Parent then
				findSources()
			end
			if objectiveSrc then
				local t = objectiveSrc.Text or ""
				if t ~= "" and t ~= lastObjective then
					if lastObjective ~= "" then step = math.min(step + 1, CFG.steps) end
					lastObjective = t
					local clean = string.gsub(t, "^Next:%s*", "")
					clean = string.gsub(clean, "^START:%s*", "")
					titleLabel.Text = clean
					stepLabel.Text = "OBJECTIVE - STEP " .. step .. " OF " .. CFG.steps
					local pct = string.match(t, "(%d+%%)")
					if pct then subLabel.Text = "Progress: " .. pct end
				end
			end
			if moneySrc then
				local coins = parseCoins(moneySrc.Text)
				if coins then
					if lastCoins and coins ~= lastCoins then
						floatGain(coins - lastCoins)
					end
					lastCoins = coins
				end
			end
		end
		if styleT > 2.5 then
			styleT = 0; restyle()
			if #keepers == 0 then collectKeepers() end
		end
		-- floating gains rise + fade
		for i = #gains, 1, -1 do
			local g = gains[i]
			local age = now - g.t0
			if age > 1.3 or not g.part.Parent then
				pcall(function() g.part:Destroy() end)
				table.remove(gains, i)
			else
				g.part.CFrame = g.part.CFrame + Vector3.new(0, (dt or 0.016) * 3.2, 0)
				g.label.TextTransparency = math.max(0, (age - 0.8) / 0.5)
			end
		end
		-- keeper bob
		for _, k in ipairs(keepers) do
			local dy = math.sin(now * 2.2 + k.phase) * 0.14
			for _, rec in ipairs(k.parts) do
				if rec.p.Parent then
					rec.p.CFrame = rec.cf + Vector3.new(0, dy, 0)
				end
			end
		end
		-- CHEVRON TRAIL: no hub trail (shifts are picked in the TAKE
		-- A JOB tab, no physical board). On station, chevrons flow
		-- toward the nearest unfinished stage: pass box/serve first,
		-- then a golden/burning oven slot, then the prep bench.
		-- Station-local refs mirror the server (prep 0,-11.4 /
		-- oven -16,-28.6 / pass 42,12 around state.station.pos).
		local trailTarget = nil
		local stn = state and state.station
		if not stn and state and type(state.delivery) == "table"
			and state.delivery.x and hrp then
			trailTarget = Vector3.new(state.delivery.x, 3.6, state.delivery.z)
		end
		if stn and stn.pos and hrp then
			local ox, oz = stn.pos.x or 0, stn.pos.z or 0
			if stn.pass and #stn.pass > 0 then
				trailTarget = Vector3.new(ox + 42, 3.6, oz + 12)
			else
				for slot = 1, 2 do
					local o = stn.oven and stn.oven[slot]
					if o and (o.bakeFrac or 0) >= (o.goldenLo or 0.94) then
						trailTarget = Vector3.new(ox - 16, 2.2, oz - 28.6)
						break
					end
				end
				if not trailTarget and stn.prep then
					if stn.prep.stage == "ovenReady" then
						trailTarget = Vector3.new(ox - 16, 2.2, oz - 28.6)
					else
						trailTarget = Vector3.new(ox, 3.6, oz - 11.4)
					end
				end
			end
		end
		local trailDist = trailTarget and hrp and (trailTarget - hrp.Position).Magnitude or 0
		if trailTarget and hrp and trailDist > 9 then
			local yaw = math.atan2(trailTarget.X - hrp.Position.X, trailTarget.Z - hrp.Position.Z)
			local flow = (now * 1.9) % 1
			for i, chev in ipairs(trailParts) do
				local tt = ((i - 1 + flow) / #trailParts) * 0.88 + 0.06
				local pos = hrp.Position:Lerp(trailTarget, tt)
				pos = Vector3.new(pos.X, hrp.Position.Y - 2.3 + math.sin(now * 5 + i) * 0.18, pos.Z)
				local base = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
				local pulse = 0.9 + 0.25 * math.sin(now * 5 + i)
				for _, side in ipairs({ "l", "r" }) do
					local a = chev[side]
					if a.Parent ~= Workspace then a.Parent = Workspace end
					a.Size = Vector3.new(0.58, 0.4, 2.0 * pulse)
					a.CFrame = base * CFrame.new((side == "l" and -0.62 or 0.62) * pulse, 0, -0.1)
						* CFrame.Angles(0, math.rad(side == "l" and 38 or -38), 0)
					a.Transparency = 0.08 + tt * 0.5
				end
			end
			if diamond.Parent ~= Workspace then diamond.Parent = Workspace end
			diamond.CFrame = CFrame.new(trailTarget + Vector3.new(0, 2.6 + math.sin(now * 3) * 0.35, 0))
				* CFrame.Angles(0, now * 1.6, math.rad(45))
			if beam.Parent then beam.Parent = nil end
		else
			for _, chev in ipairs(trailParts) do
				if chev.l.Parent then chev.l.Parent = nil end
				if chev.r.Parent then chev.r.Parent = nil end
			end
			if beam.Parent then beam.Parent = nil end
			if diamond.Parent then diamond.Parent = nil end
		end
		-- viewmodel when zoomed close (first-person feel, no forced camera)
		local showVm = false
		if cam and hrp then
			local camDist = (cam.CFrame.Position - hrp.Position).Magnitude
			showVm = camDist < 8.5
		end
		if showVm and cam then
			if vm.Parent ~= Workspace then vm.Parent = Workspace end
			local bob = math.sin(now * 2.1) * 0.035
			local swing = 0
			if mouseDown then
				swing = math.sin(math.min(now - mouseDownAt, 0.45) / 0.45 * math.pi) * 0.5
			end
			local base = cam.CFrame * CFrame.new(0, bob - swing * 0.22, 0)
				* CFrame.Angles(-swing * 0.55, 0, swing * 0.12)
			for _, rec in ipairs(vmParts) do
				rec.p.CFrame = base * rec.off
			end
		elseif vm.Parent then
			vm.Parent = nil
		end
	end)
	-- ============================================================
	-- WORKB frat-tycoon UI bar (idea only, own theme): objective card
	-- top-right w/ step count + minimap, dialogue box (name+text+
	-- next/skip, NO portrait), left icon rail, worker management
	-- panel (tabs/search/stat cards/hire/fire/assign).
	-- ============================================================
	local NAVY = Color3.fromRGB(24, 34, 74)
	local function chunkyBtn(parent, text, size, pos, bg, textSize)
		-- CHEESE GLOSS rail variant: drip + bubbles seeded by label,
		-- gradient angle + border weight vary per button.
		local seed = 19
		for i = 1, #(text or "") do seed = (seed * 31 + string.byte(text, i)) % 997 end
		local b = Instance.new("TextButton")
		b.Text = text; b.Size = size; b.Position = pos
		b.BackgroundColor3 = bg; b.TextColor3 = WHITE
		b.Font = Enum.Font.GothamBlack; b.TextSize = textSize or 15
		b.TextStrokeTransparency = 0.25; b.AutoButtonColor = true
		b.BorderSizePixel = 0; b.Parent = parent
		corner(b, 13); stroke(b, Color3.fromRGB(18, 24, 52), 2.5 + (seed % 3) * 0.5)
		b.ClipsDescendants = true
		buttonArt(b, text)
		pcall(function()
			local g = Instance.new("UIGradient")
			g.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.new(math.min(bg.R*1.35+0.08,1), math.min(bg.G*1.35+0.08,1), math.min(bg.B*1.35+0.08,1))),
				ColorSequenceKeypoint.new(1, Color3.new(bg.R*0.72, bg.G*0.72, bg.B*0.72)) })
			g.Rotation = 68 + seed % 45; g.Parent = b
		end)
		return b
	end
	-- minimap inside objective card
	local minimap = Instance.new("Frame")
	minimap.Name = "WorkBMinimap"
	minimap.Position = UDim2.new(1, -94, 0, 12); minimap.Size = UDim2.new(0, 82, 0, 70)
	minimap.BackgroundColor3 = Color3.fromRGB(34, 84, 52)
	minimap.BorderSizePixel = 0; minimap.ClipsDescendants = true; minimap.Parent = card
	corner(minimap, 12); stroke(minimap, WHITE, 2.5)
	for i = 1, 3 do
		local gl = Instance.new("Frame")
		gl.Size = UDim2.new(0, 2, 1, 0); gl.Position = UDim2.new(i / 4, -1, 0, 0)
		gl.BackgroundColor3 = Color3.fromRGB(52, 116, 72); gl.BorderSizePixel = 0; gl.Parent = minimap
		local gh = Instance.new("Frame")
		gh.Size = UDim2.new(1, 0, 0, 2); gh.Position = UDim2.new(0, 0, i / 4, -1)
		gh.BackgroundColor3 = Color3.fromRGB(52, 116, 72); gh.BorderSizePixel = 0; gh.Parent = minimap
	end
	label(minimap, "N", UDim2.new(0, 16, 0, 14), UDim2.new(0.5, -8, 0, 1), 11, GOLD, Enum.TextXAlignment.Center)
	local mapPlayer = Instance.new("Frame")
	mapPlayer.Size = UDim2.new(0, 10, 0, 10); mapPlayer.AnchorPoint = Vector2.new(0.5, 0.5)
	mapPlayer.Position = UDim2.new(0.5, 0, 0.5, 0)
	mapPlayer.BackgroundColor3 = WHITE; mapPlayer.BorderSizePixel = 0; mapPlayer.Parent = minimap
	corner(mapPlayer, 5); stroke(mapPlayer, NAVY, 2)
	local mapGoal = Instance.new("Frame")
	mapGoal.Size = UDim2.new(0, 12, 0, 12); mapGoal.AnchorPoint = Vector2.new(0.5, 0.5)
	mapGoal.BackgroundColor3 = GOLD; mapGoal.BorderSizePixel = 0; mapGoal.Parent = minimap
	corner(mapGoal, 3); stroke(mapGoal, WHITE, 2)
	-- dialogue box (name + typewriter + NEXT/SKIP, no portrait)
	local dlg = Instance.new("Frame")
	dlg.Name = "WorkBDialogue"; dlg.AnchorPoint = Vector2.new(0.5, 1)
	dlg.Position = UDim2.new(0.5, 0, 1, -178); dlg.Size = UDim2.new(0, 560, 0, 104)
	dlg.BackgroundColor3 = NAVY; dlg.BackgroundTransparency = 0.06
	dlg.BorderSizePixel = 0; dlg.Parent = gui
	corner(dlg, 18); stroke(dlg, WHITE, 3)
	local dlgName = Instance.new("Frame")
	dlgName.Position = UDim2.new(0, 16, 0, -13); dlgName.Size = UDim2.new(0, 190, 0, 28)
	dlgName.BackgroundColor3 = CFG.accent; dlgName.BorderSizePixel = 0; dlgName.Parent = dlg
	corner(dlgName, 12); stroke(dlgName, WHITE, 2.5)
	local dlgNameLbl = label(dlgName, CFG.npc, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
		14, WHITE, Enum.TextXAlignment.Center)
	local dlgText = label(dlg, "", UDim2.new(1, -32, 0, 52), UDim2.new(0, 16, 0, 20), 17, WHITE)
	dlgText.TextYAlignment = Enum.TextYAlignment.Top
	local dlgNext = chunkyBtn(dlg, "NEXT >", UDim2.new(0, 118, 0, 36),
		UDim2.new(1, -134, 1, -46), Color3.fromRGB(46, 190, 96), 16)
	dlgNext.Name = "WorkBDialogueNext"
	local dlgSkip = chunkyBtn(dlg, "SKIP", UDim2.new(0, 92, 0, 36),
		UDim2.new(1, -238, 1, -46), Color3.fromRGB(120, 128, 150), 15)
	dlgSkip.Name = "WorkBDialogueSkip"
	local dlgIdx, dlgShown, dlgDone = 1, 0, false
	local function dlgShow()
		local line = CFG.dialogue[dlgIdx]
		if not line then dlg.Visible = false; dlgDone = true; return end
		dlgNameLbl.Text = line[1]
		dlgShown = 0; dlgText.Text = ""
		dlgNext.Text = dlgIdx >= #CFG.dialogue and "DONE" or "NEXT >"
		dlg.Visible = true
	end
	dlgNext.MouseButton1Click:Connect(function()
		local line = CFG.dialogue[dlgIdx]
		if line and dlgShown < #line[2] then
			dlgShown = #line[2]; dlgText.Text = line[2] -- first click completes line
			return
		end
		dlgIdx += 1; dlgShow()
	end)
	dlgSkip.MouseButton1Click:Connect(function()
		dlg.Visible = false; dlgDone = true -- skip works, always
	end)
	dlgShow()
	-- worker management panel (tabs + search + stat cards)
	local wpanel = Instance.new("Frame")
	wpanel.Name = "WorkBWorkerPanel"; wpanel.AnchorPoint = Vector2.new(0.5, 0.5)
	wpanel.Position = UDim2.new(0.5, 0, 0.5, 0); wpanel.Size = UDim2.new(0, 680, 0, 540)
	wpanel.BackgroundColor3 = NAVY; wpanel.BorderSizePixel = 0
	wpanel.Visible = false; wpanel.Parent = gui -- hidden at spawn
	corner(wpanel, 20); stroke(wpanel, WHITE, 3.5)
	for i = 0, 15 do -- awning header
		local strip = Instance.new("Frame")
		strip.Size = UDim2.new(1/16, 0, 0, 20); strip.Position = UDim2.new(i/16, 0, 0, 0)
		strip.BorderSizePixel = 0
		strip.BackgroundColor3 = i % 2 == 0 and CFG.accent or Color3.fromRGB(255, 240, 214)
		strip.Parent = wpanel
		corner(strip, 9)
	end
	label(wpanel, "WORKERS - HIRE & MANAGE", UDim2.new(0, 360, 0, 40), UDim2.new(0, 20, 0, 28), 24, WHITE)
	local wClose = chunkyBtn(wpanel, "X", UDim2.new(0, 44, 0, 42), UDim2.new(1, -60, 0, 28),
		Color3.fromRGB(226, 56, 44), 19)
	wClose.Name = "WorkBWorkerClose"
	local wLeave = chunkyBtn(wpanel, "LEAVE", UDim2.new(0, 110, 0, 42),
		UDim2.new(1, -182, 0, 28), Color3.fromRGB(120, 128, 150), 16)
	wLeave.Name = "WorkBWorkerLeave"
	wLeave.MouseButton1Click:Connect(function() wpanel.Visible = false end)
	wClose.MouseButton1Click:Connect(function() wpanel.Visible = false end)
	local tabWorkers = chunkyBtn(wpanel, "HIRE", UDim2.new(0, 150, 0, 40),
		UDim2.new(0, 20, 0, 76), Color3.fromRGB(46, 190, 96), 16)
	local tabRoles = chunkyBtn(wpanel, "ASSIGN", UDim2.new(0, 130, 0, 40),
		UDim2.new(0, 182, 0, 76), Color3.fromRGB(84, 110, 180), 16)
	local search = Instance.new("TextBox")
	search.Name = "WorkBWorkerSearch"; search.PlaceholderText = "Search workers..."
	search.Text = ""; search.Size = UDim2.new(0, 240, 0, 40)
	search.Position = UDim2.new(1, -260, 0, 76)
	search.BackgroundColor3 = Color3.fromRGB(255, 250, 238)
	search.TextColor3 = Color3.fromRGB(40, 44, 60)
	search.PlaceholderColor3 = Color3.fromRGB(140, 140, 150)
	search.Font = Enum.Font.GothamBold; search.TextSize = 15
	search.BorderSizePixel = 0; search.Parent = wpanel
	corner(search, 13); stroke(search, WHITE, 2.5)
	local wScroll = Instance.new("ScrollingFrame")
	wScroll.Size = UDim2.new(1, -32, 1, -146); wScroll.Position = UDim2.new(0, 16, 0, 130)
	wScroll.BackgroundTransparency = 1; wScroll.BorderSizePixel = 0
	wScroll.ScrollBarThickness = 8; wScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	wScroll.Parent = wpanel
	local wTab = "workers"
	local function getState()
		if CFG.kind == "logging" then return lastState end
		return state
	end
	local fireArm = { id = nil, at = -9, window = 6 } -- UI13 parity: two-tap FIRE confirm
	local function fireWorker(action, id, role)
		pcall(function()
			if CFG.kind == "pizza" then fire("WorkerAction", action, id, role)
			elseif CFG.kind == "trash" then
				if R.WorkerAction then R.WorkerAction:FireServer(action, id, role) end
			elseif CFG.kind == "logging" then
				if action == "hire" then actionRemote:FireServer("hire")
				elseif action == "fire" then actionRemote:FireServer("fireHelper")
				elseif action == "assign" then actionRemote:FireServer("helperRole", role) end
			end
		end)
	end
	local function starsText(n)
		local s = ""
		for i = 1, 5 do s ..= (i <= n and "\u{2605}" or "\u{2606}") end
		return s
	end
	local function statBar(parent, name, val, y, color)
		label(parent, name, UDim2.new(0, 78, 0, 18), UDim2.new(0, 16, 0, y), 12,
			Color3.fromRGB(210, 224, 255))
		local bg = Instance.new("Frame")
		bg.Size = UDim2.new(0, 170, 0, 14); bg.Position = UDim2.new(0, 96, 0, y + 2)
		bg.BackgroundColor3 = Color3.fromRGB(16, 24, 52); bg.BorderSizePixel = 0; bg.Parent = parent
		corner(bg, 7)
		local fill = Instance.new("Frame")
		fill.Size = UDim2.new(math.clamp(val, 0, 100) / 100, 0, 1, 0)
		fill.BackgroundColor3 = color; fill.BorderSizePixel = 0; fill.Parent = bg
		corner(fill, 7)
		label(parent, tostring(math.floor(val)), UDim2.new(0, 36, 0, 18),
			UDim2.new(0, 272, 0, y), 12, WHITE)
	end
	local refreshWorkers
	refreshWorkers = function()
		for _, c in ipairs(wScroll:GetChildren()) do c:Destroy() end
		local st = getState() or {}
		local q = string.lower(search.Text or "")
		local y = 0
		if wTab == "roles" then
			for _, role in ipairs(CFG.roles) do
				local who = "nobody yet"
				if CFG.kind == "logging" then
					if (st.helper or 0) > 0 and (st.helperRole or "pine") == role then
						who = CFG.workers[1].name .. " Lv" .. st.helper
					end
				else
					for _, def in ipairs(CFG.workers) do
						local w = st.workers and st.workers[def.id]
						if w and w.hired and w.role == role then who = def.name end
					end
				end
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -12, 0, 64); row.Position = UDim2.new(0, 0, 0, y)
				row.BackgroundColor3 = Color3.fromRGB(38, 52, 104)
				row.BorderSizePixel = 0; row.Parent = wScroll
				corner(row, 16); stroke(row, WHITE, 2.5)
				label(row, role, UDim2.new(0, 220, 0, 34), UDim2.new(0, 18, 0, 6), 20, WHITE)
				label(row, "Assigned: " .. who, UDim2.new(0, 320, 0, 24),
					UDim2.new(0, 18, 0, 36), 14, Color3.fromRGB(190, 210, 255))
				y += 76
			end
			wScroll.CanvasSize = UDim2.new(0, 0, 0, y)
			return
		end
		for _, def in ipairs(CFG.workers) do
			if q == "" or string.find(string.lower(def.name), q, 1, true) then
				local hired, role, cost, wage, earn = false, def.best, def.cost, def.wage, def.earn
				local spd, skl, stm, stars = def.speed, def.skill, def.stamina, def.stars
				if CFG.kind == "logging" then
					local lv = st.helper or 0
					hired = lv > 0
					role = st.helperRole or "pine"
					cost = st.helperCost or def.cost
					stars = math.clamp(1 + math.floor(lv / 2), 1, 5)
					spd = math.min(40 + lv * 6, 98); skl = math.min(45 + lv * 6, 98)
					stm = math.min(50 + lv * 5, 98)
					local pay20 = ({ pine = 9, oak = 20, redwood = 34 })[role] or 9
					earn = math.floor(pay20 * 3 * (1.9 ^ math.max(lv - 1, 0)))
					wage = 0
				else
					local w = st.workers and st.workers[def.id]
					hired = w ~= nil and w.hired == true
					if hired then role = w.role or def.best end
				end
				local net = math.floor(earn * (role == def.best and 1.25 or 1) + 0.5) - wage
				local cardF = Instance.new("Frame")
				cardF.Name = "WorkBWorkerCard_" .. def.id
				cardF.Size = UDim2.new(1, -12, 0, 148); cardF.Position = UDim2.new(0, 0, 0, y)
				cardF.BackgroundColor3 = hired and Color3.fromRGB(30, 92, 62)
					or Color3.fromRGB(38, 52, 104)
				cardF.BorderSizePixel = 0; cardF.Parent = wScroll
				corner(cardF, 18); stroke(cardF, WHITE, 3)
				label(cardF, def.name, UDim2.new(0, 330, 0, 34), UDim2.new(0, 16, 0, 8), 21, WHITE)
				label(cardF, starsText(stars) .. "  " .. (hired and ("ON CREW - " .. role) or "candidate"),
					UDim2.new(0, 330, 0, 24), UDim2.new(0, 16, 0, 42), 15, GOLD)
				statBar(cardF, "Speed", spd, 72, Color3.fromRGB(64, 200, 255))
				statBar(cardF, "Skill", skl, 96, Color3.fromRGB(255, 170, 64))
				statBar(cardF, "Stamina", stm, 120, Color3.fromRGB(96, 230, 140))
				label(cardF, string.format("Wage $%d  Earns ~$%d  Net +%d/min on shift%s",
					wage, math.floor(earn * (role == def.best and 1.25 or 1) + 0.5), net, role == def.best and " (best)" or ""),
					UDim2.new(0, 330, 0, 22), UDim2.new(0, 330, 0, 14), 14,
					Color3.fromRGB(210, 240, 220))
				local hireBtn = chunkyBtn(cardF,
					hired and (CFG.kind == "logging" and ("UPGRADE $" .. tostring(cost)) or "HIRED")
						or ("HIRE $" .. tostring(cost)),
					UDim2.new(0, 168, 0, 44), UDim2.new(1, -356, 0, 46),
					hired and CFG.kind ~= "logging" and Color3.fromRGB(110, 118, 130)
						or (not hired and (st.coins or 0) < cost and Color3.fromRGB(200, 130, 60))
						or Color3.fromRGB(46, 190, 96), 16) -- amber = can't afford yet
				hireBtn.Name = "WorkBHire_" .. def.id
				hireBtn.MouseButton1Click:Connect(function()
					if hired and CFG.kind ~= "logging" then showToast(def.name .. " is already on your crew - FIRE lets them go, ASSIGN changes role.") return end
					fireWorker("hire", def.id, role)
					task.wait(0.45); if wpanel.Visible then refreshWorkers() end
				end)
				local fireArmed = hired and fireArm.id == def.id
					and os.clock() - fireArm.at <= fireArm.window
				local fireBtn = chunkyBtn(cardF, fireArmed and "SURE?" or "FIRE",
					UDim2.new(0, 104, 0, 44), UDim2.new(1, -178, 0, 46),
					hired and Color3.fromRGB(226, 72, 52) or Color3.fromRGB(110, 118, 130), 16) -- greyed until hired
				fireBtn.Name = "WorkBFire_" .. def.id
				fireBtn.MouseButton1Click:Connect(function()
					if not hired then showToast("Hire " .. def.name .. " first - FIRE only works on crew.") return end
					if not (fireArm.id == def.id
						and os.clock() - fireArm.at <= fireArm.window) then
						fireArm.id, fireArm.at = def.id, os.clock()
						fireBtn.Text = "SURE?" -- hire cost not refunded; tap again
						local armedId = def.id
						task.delay(fireArm.window + 0.05, function()
							if fireArm.id == armedId
								and os.clock() - fireArm.at > fireArm.window then
								fireArm.id = nil
								if wpanel.Visible then refreshWorkers() end
							end
						end)
						return
					end
					fireArm.id = nil
					fireWorker("fire", def.id, role)
					task.wait(0.45); if wpanel.Visible then refreshWorkers() end
				end)
				local assignBtn = chunkyBtn(cardF, "ASSIGN: " .. role, UDim2.new(0, 232, 0, 44),
					UDim2.new(1, -356, 0, 98),
					hired and Color3.fromRGB(84, 140, 255) or Color3.fromRGB(110, 118, 130), 15) -- greyed until hired
				assignBtn.Name = "WorkBAssign_" .. def.id
				assignBtn.MouseButton1Click:Connect(function()
					if not hired then showToast("Hire " .. def.name .. " first, then ASSIGN changes their role.") return end
					local idx = 1
					for i, r in ipairs(CFG.roles) do if r == role then idx = i end end
					local nextRole = CFG.roles[idx % #CFG.roles + 1]
					fireWorker("assign", def.id, nextRole)
					task.wait(0.45); if wpanel.Visible then refreshWorkers() end
				end)
				y += 160
			end
		end
		if y == 0 then
			label(wScroll, "No crew matches that search.", UDim2.new(1, -12, 0, 40),
				UDim2.new(0, 0, 0, 8), 16, WHITE, Enum.TextXAlignment.Center)
			y = 52
		end
		wScroll.CanvasSize = UDim2.new(0, 0, 0, y)
	end
	tabWorkers.MouseButton1Click:Connect(function() wTab = "workers"; refreshWorkers() end)
	tabRoles.MouseButton1Click:Connect(function() wTab = "roles"; refreshWorkers() end)
	search:GetPropertyChangedSignal("Text"):Connect(function()
		if wpanel.Visible then refreshWorkers() end
	end)
	-- left icon rail (chunky labeled buttons)
	local rail = Instance.new("Frame")
	rail.Name = "WorkBIconRail"; rail.Position = UDim2.new(0, 12, 0, 344)
	rail.Size = UDim2.new(0, 76, 0, 252); rail.BackgroundTransparency = 1
	rail.BorderSizePixel = 0; rail.Parent = gui
	local railDefs = {
		{ "WORKERS", Color3.fromRGB(46, 190, 96), function()
			local open = not wpanel.Visible
			if settings._closeModals then settings._closeModals() end -- one modal
			wpanel.Visible = open
			if wpanel.Visible then refreshWorkers() end
		end },
		{ "TALK", Color3.fromRGB(84, 140, 255), function()
			if settings._closeModals then settings._closeModals() end -- one modal
			dlgIdx = 1; dlgDone = false; dlgShow()
		end },
		{ "MAP", Color3.fromRGB(255, 170, 32), function()
			local off = minimap:GetAttribute("UserOff") == true
			minimap:SetAttribute("UserOff", not off)
			minimap.Visible = off
		end },
		{ "GOAL", CFG.accent, function()
			card.Visible = not card.Visible
		end },
	}
	for i, def in ipairs(railDefs) do
		local b = chunkyBtn(rail, def[1], UDim2.new(0, 76, 0, 54),
			UDim2.new(0, 0, 0, (i - 1) * 64), def[2], 15)
		b.Name = "WorkBRail_" .. def[1]
		local railIcon = ({ WORKERS = "UI_WorkersIcon", TALK = "UI_TalkBubbleIcon",
			MAP = "UI_MapPinIcon", GOAL = "UI_TrailArrowsIcon" })[def[1]]
		if railIcon then museIcon(b, railIcon, UDim2.fromOffset(20, 1), 36, 32, 30) end
		b.MouseButton1Click:Connect(def[3])
	end
	-- DEEP2 responsive fit: refbar is its own ScreenGui (no UIScale),
	-- so fixed 680px worker panel / 560px dialogue overflowed phone
	-- portrait (close X off-screen = stuck panel) and the rail fell
	-- off phone landscape. Fit every piece to the real viewport.
	local function glossPanel(obj)
		-- CHEESE DRIPS along the panel top, seeded by panel name:
		-- varied lengths/places, no uniform top band.
		obj.BorderSizePixel = 0
		local key = obj.Name or ""
		local seed = 23
		for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
		for i = 1, 5 do
			local k = seed + i * 131
			local gf = Instance.new("Frame"); gf.Name = "CheeseDrip" .. i
			gf.Size = UDim2.fromOffset(16 + k % 22, 9 + k % 14)
			gf.Position = UDim2.new(i / 6 - 0.04 + (k % 5) / 100, 0, 0, 4 + k % 4)
			gf.Rotation = -7 + k % 15
			gf.BorderSizePixel = 0; gf.Active = false
			gf.BackgroundColor3 = Color3.fromRGB(255, 224, 130)
			gf.BackgroundTransparency = 0.78; gf.ZIndex = (obj.ZIndex or 1) + 1
			gf.Parent = obj; corner(gf, 99)
		end
	end
	glossPanel(card); glossPanel(dlg); glossPanel(wpanel)
	local function fitRefBar()
		local cam = Workspace.CurrentCamera
		if not cam then return end
		local vw, vh = cam.ViewportSize.X, cam.ViewportSize.Y
		if vw <= 0 or vh <= 0 then return end
		local cardW = math.min(308, vw - 16)
		card.Size = UDim2.new(0, cardW, 0, 96)
		card.Position = UDim2.new(1, -8, 0, vh < 520 and 56 or 128)
		local cap = card:FindFirstChildOfClass("UISizeConstraint")
		if cap then
			cap.MinSize = Vector2.new(cardW, 96); cap.MaxSize = Vector2.new(cardW, 96)
		end
		local showMap = vw >= 560 and minimap:GetAttribute("UserOff") ~= true
		minimap.Visible = showMap
		local textW = showMap and 142 or math.max(120, cardW - 76)
		titleLabel.Size = UDim2.new(0, textW, 0, 44)
		subLabel.Size = UDim2.new(0, textW, 0, 30)
		stepPill.Size = UDim2.new(0, math.min(210, cardW - 70), 0, 24)
		dlg.Size = UDim2.new(0, math.min(560, vw - 16), 0, 104)
		dlg.Position = UDim2.new(0.5, 0, 1, vh < 520 and -118 or -178)
		rail.Position = UDim2.new(0, 12, 0, math.max(118, math.min(344, vh - 264)))
		local ws = wpanel:FindFirstChildOfClass("UIScale")
		if not ws then ws = Instance.new("UIScale"); ws.Parent = wpanel end
		ws.Scale = math.min(1, (vw - 12) / 680, (vh - 12) / 540)
	end
	fitRefBar()
	pcall(function()
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitRefBar)
	end)
	UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape then wpanel.Visible = false; dlg.Visible = false end
	end)
	-- dialogue typewriter + minimap dots
	local mapT, fitT, wSig = 0, 0, nil
	RunService.RenderStepped:Connect(function(dt)
		fitT += dt or 0.016
		if fitT > 0.6 then fitT = 0; fitRefBar() end
		if dlg.Visible and not dlgDone then
			local line = CFG.dialogue[dlgIdx]
			if line and dlgShown < #line[2] then
				dlgShown = math.min(#line[2], dlgShown + (dt or 0.016) * 55)
				local cut = math.floor(dlgShown)
				while cut < #line[2] do local b = string.byte(line[2], cut + 1)
					if b >= 128 and b < 192 then cut += 1 else break end end
				dlgText.Text = string.sub(line[2], 1, cut)
			end
		end
		-- PW lesson: workers rows rebuild when coins/workers change
		-- (was a fixed 0.45s delay after click; slow server = stale)
		if wpanel.Visible and state then
			local sig = tostring(state.coins)
			if type(state.workers) == "table" then
				local ids = {} for id in pairs(state.workers) do ids[#ids + 1] = id end
				table.sort(ids)
				for _, id in ipairs(ids) do
					local w = state.workers[id]
					sig ..= "|" .. id .. ":" .. tostring(type(w) == "table" and (w.hired and w.role or "-") or w)
				end
			end
			if sig ~= wSig then wSig = sig; refreshWorkers() end
		end
		mapT += dt or 0.016
		if mapT > 0.15 then
			mapT = 0
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				-- No minimap goal dot: shifts are TAKE A JOB UI only,
				-- nothing physical to point at in the hub or station.
				mapGoal.Visible = false
			end
		end
	end)
	print("REFBAR client ready: objective card, minimap, dialogue, rail, crew panel, green trail")
end)()

----------------------------------------------------------------------
-- DEEP5 procedural surface textures (Bobby: "better textures"):
-- Pizza/Trash had materials + geometry lines but no EditableImage
-- surface system (PW/Painting did). Server auto-tags large flat
-- surfaces TexKind by material; client generates a stud-space
-- pattern (brick mortar, wood planks+grain, concrete joints/cracks,
-- asphalt aggregate, grass blades, shingle tabs, metal seams,
-- marble tile) tinted by part color, Decal per big face.
-- Distance-culled (apply <380, remove >520, cap 320). No asset IDs.
-- If EditableImage APIs are off this disables itself and the
-- part-line texture remains the fallback.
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
					if TEX.dead or done >= 24 or TEX.count >= 320 then break end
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
	print("[DEEP5] procedural surface textures ready (distance-culled decals)")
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
