-- Lumberjack / Sawmill Simulator (client) -- ONE LocalScript in StarterPlayerScripts.
-- v2: HUD (coins/level/combo/capacity/XP/quest tracker), shop cards with
-- helper + prestige, quests/achievements/wood-collection panel, settings,
-- objective marker, fx particles + popups, procedural axe-chop animation.
-- Auto-chop fallback near trees + timed manual swing at the notch (CHOP
-- button / E, needle centre = crit, fall follows facing) + sawmill
-- slice-drag bonus. Server owns all currency and felling.
-- Client sends Action("swing", needle)/("slice", quality)/buy/unlock/...

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local TOUCH_RAISE = UserInputService.TouchEnabled and 70 or 0 -- clear mobile hotbar/thumbstick band

local player = Players.LocalPlayer
local remotes = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
	-- Duplicate folders (stale place / script re-run) made
	-- WaitForChild bind the wrong one and state never arrived.
	-- Poll briefly for the folder holding every required remote;
	-- fall back to the most complete one seen.
	local required = { "Action", "State", "DriveInput" }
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
		if polls >= 4 and best and best:FindFirstChild("State") then break end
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
local actionRemote = remotes:WaitForChild("Action")
local stateRemote = remotes:WaitForChild("State")
local driveRemote = remotes:WaitForChild("DriveInput") -- round 5 log truck

local UPGRADES = {
	{ id = "axe", name = "Axe Power", desc = "+1 chop damage, +4% log value / level. New axe look every 3 levels!", base = 40, scale = 2.4, max = 12 },
	{ id = "capacity", name = "Log Capacity", desc = "+8 logs carried / level", base = 35, scale = 2.3, max = 12 },
	{ id = "speed", name = "Boots (Speed)", desc = "Walk faster", base = 50, scale = 2.4, max = 10 },
	{ id = "value", name = "Sawmill Value", desc = "+15% sell value / level", base = 75, scale = 2.6, max = 12 },
	{ id = "luck", name = "Golden Timber", desc = "+1% golden log chance (10x) / level", base = 100, scale = 2.5, max = 10 },
	{ id = "mill", name = "Sawmill Line", desc = "Slice bonus cap +3% and +3s window / level (max +44%)", base = 2500, scale = 2.8, max = 8 }, -- R5, matches server
}
local AREAS = {
	{ id = "oak", name = "Oak Grove", desc = "Oak, Maple & Birch - 5 logs x 8 coins", cost = 1800 },
	{ id = "redwood", name = "Redwood Ridge", desc = "Giant redwoods - 12 logs x 14 coins", cost = 24000 },
}
local RARITY_COLORS = {
	Pine = Color3.fromRGB(120, 210, 130), Oak = Color3.fromRGB(150, 225, 140),
	Redwood = Color3.fromRGB(255, 190, 120),
}
local SPECIES = {
	{ "Pine", "Pine" }, { "Spruce", "Pine" }, { "Fir", "Pine" },
	{ "Oak", "Oak" }, { "Maple", "Oak" }, { "Birch", "Oak" },
	{ "Redwood", "Redwood" }, { "Sequoia", "Redwood" }, { "Cedar", "Redwood" },
}
local ACHIEVEMENT_NAMES = {
	"Timber! (first tree)", "Lumberjack (100 trees)", "Forest Pro (500 trees)",
	"Legend of the Woods (2,000)", "Golden Touch", "Chop Streak (15 in a row)",
	"Wood Collector (all 9 types)", "Giant Slayer (25 redwoods)",
	"Crew Boss (helper Lv3)", "Lumber Legend", "Timber Tycoon (50K lifetime)",
	"Whole Forest Open", "Notch Master (25 CRITs)", "Sawmill Hand (10 slices)",
	"Mill Master (50 slices)",
}
local settings = { particles = true, popups = true, combo = true, reducedFlash = false, bigText = false, detail = "High", soundVolume = 70, soundMuted = false,
	reducedMotion = false, colorblindIcons = true, textScale = "Normal", promptKey = "E" } -- W3/W4/R8, persisted server-side

---------------------------------------------------------------- W4 client LOD
-- Detail setting (High/Balanced/Low, persisted): beyond the radius, tiny
-- non-collidable decor is hidden LOCALLY (LocalTransparencyModifier) and
-- static PointLights are disabled LOCALLY. Server state, collision and
-- other players are untouched; gameplay parts are never classified decor
-- (name whitelist + non-collidable + small volume). High = no culling.
local LOD = { acc = 0, decor = {}, lights = {}, collected = false, radius = { High = math.huge, Balanced = 170, Low = 100 },
patterns = { "LeafSpeckle", "GrassBlade", "Twig", "Flower", "PineCone",
	"Berry", "BarkStrip", "StumpRing", "PathCobble", "LampCage", "GrassTuft",
	"FernTop", "MushroomCap", "Speckle", "Season", "R7", "R8", "Season2", "Weather" } }
function LOD.collect()
	-- R7: re-collect when the seasonal decor folder toggles on/off
	local rootNow = Workspace:FindFirstChild("LumberWorld")
	local seasonNow = rootNow and rootNow:FindFirstChild("SeasonalDecor") or nil
	local season2Now = rootNow and rootNow:FindFirstChild("SeasonalDecor2") or nil
	local weatherNow = rootNow and rootNow:FindFirstChild("WeatherFX") or nil
	if LOD.collected and seasonNow == LOD.seasonFolder
		and season2Now == LOD.season2Folder and weatherNow == LOD.weatherFolder then return end
	LOD.seasonFolder, LOD.season2Folder, LOD.weatherFolder = seasonNow, season2Now, weatherNow
	LOD.decor, LOD.lights = {}, {}
	local ok = pcall(function()
		local root = Workspace:FindFirstChild("LumberWorld")
		if not root then return end
		for _, obj in ipairs(root:GetDescendants()) do
			if obj:IsA("PointLight") and obj.Parent and obj.Parent:IsA("BasePart") then
				table.insert(LOD.lights, { light = obj, pos = obj.Parent.Position })
			elseif obj:IsA("BasePart") and not obj.CanCollide then
				local vol = obj.Size.X * obj.Size.Y * obj.Size.Z
				if vol < 3 then
					for _, pat in ipairs(LOD.patterns) do
						if string.find(obj.Name, pat, 1, true) then
							table.insert(LOD.decor, { part = obj, pos = obj.Position, hidden = false })
							break
						end
					end
				end
			end
		end
		LOD.collected = #LOD.decor > 0
	end)
	if not ok then LOD.decor, LOD.lights = {}, {} end
end
function LOD.tick(dt)
	LOD.acc = LOD.acc + (dt or 0)
	if LOD.acc < 0.5 then return end -- 2Hz is plenty for decor
	LOD.acc = 0
	LOD.collect()
	local radius = LOD.radius[settings.detail] or math.huge
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local camPos = cam.CFrame.Position
	for _, e in ipairs(LOD.decor) do
		local hide = (e.pos - camPos).Magnitude > radius
		if hide ~= e.hidden and e.part.Parent then
			e.hidden = hide
			e.part.LocalTransparencyModifier = hide and 1 or 0
		end
	end
	for _, e in ipairs(LOD.lights) do
		if e.light.Parent then
			e.light.Enabled = (e.pos - camPos).Magnitude <= radius * 0.9
		end
	end
end
pcall(function() RunService.Heartbeat:Connect(LOD.tick) end)
function LOD.paintRow()
	if LOD.row then
		LOD.row.button.Text = string.upper(settings.detail or "High")
		LOD.row.button.BackgroundColor3 = Color3.fromRGB(72, 142, 200)
	end
end


---------------------------------------------------------------- sound hooks
-- CENTRAL SOUND CONFIG (round 3). Every id is an EMPTY placeholder on
-- purpose: no asset ids are invented here. Paste a real sound asset id
-- (numeric id string) into any row to make it live; empty = silent no-op,
-- so the game is fully playable silent. Volume/mute persist server-side
-- (Options panel). Ambient rows loop. Pool capped at 12 voices.
local SND = { pool = {}, ambient = {}, maxVoices = 12, config = {
	verb = {
		swing = { id = "", volume = 0.5, pitch = 1.0 },
		clean = { id = "", volume = 0.6, pitch = 1.1 },
		crit = { id = "", volume = 0.8, pitch = 1.0 },
		fell = { id = "", volume = 0.8, pitch = 0.9 },
		sliceStart = { id = "", volume = 0.5, pitch = 1.0 },
		slice = { id = "", volume = 0.7, pitch = 1.0 },
		slicePerfect = { id = "", volume = 0.85, pitch = 1.15 },
	},
	ui = {
		click = { id = "", volume = 0.45, pitch = 1.0 },
		toast = { id = "", volume = 0.4, pitch = 1.1 },
		buy = { id = "", volume = 0.6, pitch = 1.0 },
		error = { id = "", volume = 0.5, pitch = 0.85 },
	},
	ambient = {
		birds = { id = "", volume = 0.35, pitch = 1.0, loop = true },
		breeze = { id = "", volume = 0.3, pitch = 1.0, loop = true },
		stream = { id = "", volume = 0.35, pitch = 1.0, loop = true },
		mill = { id = "", volume = 0.3, pitch = 1.0, loop = true },
	},
	success = {
		sell = { id = "", volume = 0.7, pitch = 1.0 },
		golden = { id = "", volume = 0.85, pitch = 1.0 },
		levelup = { id = "", volume = 0.8, pitch = 1.0 },
		banner = { id = "", volume = 0.75, pitch = 1.0 },
		achievement = { id = "", volume = 0.8, pitch = 1.05 },
		unlock = { id = "", volume = 0.8, pitch = 1.0 },
	},
} }
SND.service = game:GetService("SoundService")
local function soundGain(def)
	if settings.soundMuted then return 0 end
	return (def.volume or 0.5) * (settings.soundVolume / 100)
end
function SND.play(category, key)
	local cat = SND.config[category]
	local def = cat and cat[key]
	if not def or def.id == "" or settings.soundMuted then return false end
	local ok = pcall(function()
		local snd
		if #SND.pool >= SND.maxVoices then
			snd = table.remove(SND.pool, 1)
			snd:Stop()
		else
			snd = Instance.new("Sound")
			snd.Parent = SND.service
		end
		snd.SoundId = def.id
		snd.Volume = soundGain(def)
		snd.PlaybackSpeed = def.pitch or 1
		snd.Looped = false
		table.insert(SND.pool, snd)
		snd:Play()
	end)
	return ok
end
function SND.refreshAmbient()
	for key, def in pairs(SND.config.ambient) do
		if def.id ~= "" then
			pcall(function()
				local snd = SND.ambient[key]
				if not snd then
					snd = Instance.new("Sound")
					snd.SoundId = def.id
					snd.Looped = true
					snd.Parent = SND.service
					SND.ambient[key] = snd
				end
				snd.Volume = soundGain(def)
				snd.PlaybackSpeed = def.pitch or 1
				if settings.soundMuted then snd:Stop()
				elseif not snd.IsPlaying then snd:Play() end
			end)
		end
	end
end
SND.lastSendAt = 0
function SND.sendSettings()
	if os.clock() - SND.lastSendAt < 0.15 then return end -- spam guard
	SND.lastSendAt = os.clock()
	actionRemote:FireServer("soundSettings",
		{ volume = settings.soundVolume, muted = settings.soundMuted })
	SND.refreshAmbient()
end

local lastState = nil
local refresh = nil -- forward declaration (defined below)
local showToast = nil -- forward declaration (defined below)

local function fmt(n)
	n = math.floor(tonumber(n) or 0)
	if n >= 1000000 then return string.format("%.2fM", n / 1000000) end
	if n >= 1000 then return string.format("%.1fK", n / 1000) end
	return tostring(n)
end
local function fmtFull(n)
	n = math.floor(tonumber(n) or 0)
	local text = tostring(math.abs(n))
	local out = ""
	while #text > 3 do
		out = "," .. text:sub(-3) .. out
		text = text:sub(1, -4)
	end
	return (n < 0 and "-" or "") .. text .. out
end
local PRESTIGE_LEVEL, PRESTIGE_COINS = 12, 90000
local function upgradeCost(def, level)
	if level >= def.max then return nil end
	return math.floor(def.base * (def.scale ^ level) + 0.5)
end
local function helperCostOf(level)
	if level >= 10 then return nil end
	return math.floor(5000 * (3.0 ^ level) + 0.5)
end

---------------------------------------------------------------- UI helpers
local gui = Instance.new("ScreenGui")
gui.Name = "LumberUI"
gui.IgnoreGuiInset = false -- spawn-fix topbar inset
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

-- responsive root: UIScale must parent to a GuiObject (a UIScale directly
-- under ScreenGui is ignored), so all HUD lives in a transparent root frame;
-- root size compensates 1/k so scale-sized elements keep their screen share
-- while offset-sized pills/buttons/text shrink on small screens.
local root = Instance.new("Frame")
root.Name = "Root"
root.Size = UDim2.fromScale(1, 1)
root.BackgroundTransparency = 1
root.BorderSizePixel = 0
root.Parent = gui
gui = root
local hudScale = Instance.new("UIScale")
hudScale.Parent = root
local layoutFn = nil -- applyLayout, defined once all UI exists (below)
function updateHudScale() -- global: W3 settings toggle calls it
	local cam = workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local k = math.clamp(math.min(vp.X / 1050, vp.Y / 620), 0.62, 1) -- phone shrinks, ultrawide capped at 1
	local textK = settings.textScale == "XLarge" and 1.32 or settings.textScale == "Large" and 1.18 or 1
	if settings.bigText then textK = math.max(textK, 1.18) end -- legacy Large Text
	if textK > 1 then k = math.min(k * textK, textK) end -- R8 text scaling
	hudScale.Scale = k
	root.Size = UDim2.fromScale(1 / k, 1 / k)
	root.Position = UDim2.fromOffset(0, math.max(0, 62 - 64 * k)) -- uiscale-fix topbar
	if layoutFn then layoutFn() end
end
updateHudScale()
task.spawn(function()
	local cam = workspace.CurrentCamera
	while not cam do
		task.wait(0.25)
		cam = workspace.CurrentCamera
	end
	updateHudScale()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateHudScale)
end)

local NAVY = Color3.fromRGB(26, 42, 28)
local NAVY2 = Color3.fromRGB(40, 62, 40)
local GOLD = Color3.fromRGB(255, 215, 90)
local WOOD_DARK_CLIENT = Color3.fromRGB(102, 72, 44)
local SKY = Color3.fromRGB(170, 235, 170)

local function rounded(obj, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 10)
	c.Parent = obj
	return obj
end
local function stroke(obj, color, thickness)
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.fromRGB(120, 190, 110)
	s.Thickness = thickness or 1.5
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Transparency = 0.35
	s.Parent = obj
	return s -- R2: callers may flash the stroke
end
local function makeLabel(parent, name, size, pos, text, textSize, color, align)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Size = size
	l.Position = pos
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = textSize or 16
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = color or Color3.fromRGB(255, 255, 255)
	l.TextXAlignment = align or Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end
local function panel(parent, name, size, pos, color, transparency)
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency or 0.12
	f.BorderSizePixel = 0
	f.Parent = parent
	rounded(f, 12)
	return f
end
local function bar(parent, name, size, pos, fillColor)
	local back = panel(parent, name, size, pos, Color3.fromRGB(24, 42, 62), 0.05)
	stroke(back, Color3.fromRGB(95, 150, 90), 1)
	local fill = panel(back, "Fill", UDim2.new(0, 0, 1, 0), UDim2.new(0, 0, 0, 0), fillColor, 0)
	return back, fill
end

---------------------------------------------------------------- HUD
-- top-left: coins + level badge; quest tracker under it
local coinsPanel = panel(gui, "CoinsPanel", UDim2.new(0, 238, 0, 52), UDim2.new(0, 12, 0, 64), NAVY, 0.08)
stroke(coinsPanel)
local coinDot = panel(coinsPanel, "CoinDot", UDim2.new(0, 26, 0, 26), UDim2.new(0, 12, 0, 13), GOLD, 0)
makeLabel(coinDot, "C", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), "$", 16,
	Color3.fromRGB(120, 84, 20), Enum.TextXAlignment.Center)
local coinsLabel = makeLabel(coinsPanel, "Coins", UDim2.new(0, 130, 0, 30), UDim2.new(0, 46, 0, 4),
	"0", 23, GOLD)
local toolLabel = makeLabel(coinsPanel, "Tool", UDim2.new(0, 128, 0, 20), UDim2.new(0, 46, 0, 30),
	"Stone Axe", 14, SKY)
toolLabel.TextTruncate = Enum.TextTruncate.AtEnd
local levelBadge = panel(coinsPanel, "LevelBadge", UDim2.new(0, 52, 0, 52), UDim2.new(1, -58, 0, 0),
	Color3.fromRGB(70, 150, 70), 0)
local levelLabel = makeLabel(levelBadge, "Level", UDim2.new(1, 0, 0, 30), UDim2.new(0, 0, 0, 2),
	"1", 22, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
makeLabel(levelBadge, "LvText", UDim2.new(1, 0, 0, 16), UDim2.new(0, 0, 0, 32),
	"LEVEL", 14, Color3.fromRGB(210, 235, 255), Enum.TextXAlignment.Center)

local questPanel = panel(gui, "QuestTracker", UDim2.new(0, 238, 0, 62), UDim2.new(0, 12, 0, 124), NAVY, 0.18)
stroke(questPanel, Color3.fromRGB(240, 190, 90))
makeLabel(questPanel, "QuestHead", UDim2.new(1, -16, 0, 18), UDim2.new(0, 10, 0, 4),
	"QUEST", 14, GOLD)
local questText = makeLabel(questPanel, "QuestText", UDim2.new(1, -16, 0, 22), UDim2.new(0, 10, 0, 20),
	"Fell 5 trees", 15, Color3.fromRGB(255, 255, 255))
questText.TextTruncate = Enum.TextTruncate.AtEnd
local questBarBg, questFill = bar(questPanel, "QuestBar", UDim2.new(1, -20, 0, 10), UDim2.new(0, 10, 0, 45), GOLD)
for qi = 1, 4 do -- log-ring ticks at 20/40/60/80%
	local tick = Instance.new("Frame"); tick.Name = "QuestTick" .. qi
	tick.Size = UDim2.new(0, 3, 1, 4); tick.Position = UDim2.new(qi / 5, -1, 0, -2)
	tick.BackgroundColor3 = Color3.fromRGB(96, 58, 30); tick.BorderSizePixel = 0
	tick.ZIndex = 6; tick.Parent = questBarBg
end
local questProg = makeLabel(questPanel, "QuestProg", UDim2.new(0, 90, 0, 18), UDim2.new(1, -98, 0, 2),
	"0/5", 14, SKY, Enum.TextXAlignment.Right)

-- objective line, top centre
local objectiveLabel = makeLabel(gui, "Objective", UDim2.new(0.4, 0, 0, 44), UDim2.new(0.32, 0, 0, 64),
	"START: SHOP (right) Axe Power 40 or Log Capacity 35, then chop a pine", 17, Color3.fromRGB(255, 244, 205), Enum.TextXAlignment.Center)
local objStroke = Instance.new("UIStroke")
objStroke.Thickness = 1.6
objStroke.Color = Color3.fromRGB(14, 26, 40)
objStroke.Transparency = 0.25
objStroke.Parent = objectiveLabel
objectiveLabel.TextWrapped = true
objectiveLabel.BackgroundColor3 = NAVY; objectiveLabel.BackgroundTransparency = 0.25
objectiveLabel.Visible = false -- workb: tutorial card mirrors it, no duplicate bar
local bonusLabel = makeLabel(gui, "BonusInfo", UDim2.new(0.4, 0, 0, 22), UDim2.new(0.32, 0, 0, 112),
	"", 14, GOLD, Enum.TextXAlignment.Center)
bonusLabel.BackgroundColor3 = NAVY
bonusLabel.BackgroundTransparency = 0.3
bonusLabel.Visible = false -- workb ROOT CAUSE: empty dark bar at spawn
bonusLabel.Position = UDim2.new(0.32, 0, 0, 208)
rounded(bonusLabel, 8)
local bonusStroke = Instance.new("UIStroke")
bonusStroke.Thickness = 1.4
bonusStroke.Color = Color3.fromRGB(14, 26, 40)
bonusStroke.Transparency = 0.3
bonusStroke.Parent = bonusLabel

-- bottom centre stack: combo, capacity, XP
local comboPanel = panel(gui, "ComboPanel", UDim2.new(0.8, 0, 0, 40), UDim2.new(0.1, 0, 1, -132 - TOUCH_RAISE), NAVY, 0.15)
stroke(comboPanel, Color3.fromRGB(235, 167, 86))
local comboLabel = makeLabel(comboPanel, "Combo", UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 2),
	"", 16, Color3.fromRGB(255, 205, 110), Enum.TextXAlignment.Center)
local _, comboFill = bar(comboPanel, "ComboBar", UDim2.new(1, -20, 0, 9), UDim2.new(0, 10, 0, 26),
	Color3.fromRGB(235, 169, 84))
comboPanel.Visible = false

local carryBack, carryFill = bar(gui, "CarryBar", UDim2.new(0.84, 0, 0, 26), UDim2.new(0.08, 0, 1, -86 - TOUCH_RAISE),
	Color3.fromRGB(190, 150, 90))
local carryLabel = makeLabel(carryBack, "Carry", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
	"Logs 0/15", 15, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
carryLabel.ZIndex = 7
for ci = 1, 9 do -- log-stack segment ticks (unique to Logging)
	local tick = Instance.new("Frame"); tick.Name = "CarryTick" .. ci
	tick.Size = UDim2.new(0, 3, 1, 0); tick.Position = UDim2.new(ci / 10, -1, 0, 0)
	tick.BackgroundColor3 = Color3.fromRGB(96, 58, 30); tick.BackgroundTransparency = 0.35
	tick.BorderSizePixel = 0; tick.ZIndex = 6; tick.Parent = carryBack
end
local xpBack, xpFill = bar(gui, "XpBar", UDim2.new(0.84, 0, 0, 13), UDim2.new(0.08, 0, 1, -54 - TOUCH_RAISE),
	Color3.fromRGB(140, 235, 150))
local xpLabel = makeLabel(gui, "XpText", UDim2.new(0.84, 0, 0, 16), UDim2.new(0.08, 0, 1, -38 - TOUCH_RAISE),
	"", 14, SKY, Enum.TextXAlignment.Center)

for _, fr in ipairs({ comboPanel, carryBack, xpBack }) do
	fr.AnchorPoint = Vector2.new(0.5, 0)
	fr.Position = UDim2.new(0.5, 0, 1, fr.Position.Y.Offset)
	local cap = Instance.new("UISizeConstraint")
	cap.MaxSize = Vector2.new(380, 60)
	cap.Parent = fr
end

local hintLabel = makeLabel(gui, "Hint", UDim2.new(0, 240, 0, 44), UDim2.new(0, 12, 1, -56 - TOUCH_RAISE),
	"Left Mouse = swing at the notch (centre = CRIT) - Hold E at gates - Sell + slice at the SAWMILL",
	14, Color3.fromRGB(235, 244, 250))
hintLabel.TextWrapped = true -- workb: was overflowing full-width in Bobby screenshot

-- right-side round buttons
local function sideButton(name, text, y, color)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = UDim2.new(0, 92, 0, 56)
	b.Position = UDim2.new(1, -104, 0, y)
	b.BackgroundColor3 = color
	b.Text = text
	b.TextSize = 16
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.AutoButtonColor = true
	b.Parent = gui
	rounded(b, 16)
	stroke(b, Color3.fromRGB(255, 252, 240), 2.5)
	b.Font = Enum.Font.GothamBlack; b.TextStrokeTransparency = 0.45
	pcall(function()
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(math.min(color.R*1.35+0.08,1), math.min(color.G*1.35+0.08,1), math.min(color.B*1.35+0.08,1))),
			ColorSequenceKeypoint.new(1, Color3.new(color.R*0.72, color.G*0.72, color.B*0.72)) })
		g.Rotation = 90; g.Parent = b
	end)
	return b
end
local startButton = sideButton("StartButton", "TAKE A JOB", 238, Color3.fromRGB(46, 150, 70)) -- Crew D: real job entry (Daily/Weekly/Open contracts), no physical board
startButton.Visible = true
startButton.TextWrapped = true; startButton.TextSize = 14 -- one obvious start-work entry
local shopButton = sideButton("ShopButton", "SHOP", 302, Color3.fromRGB(32, 132, 72))
local questsButton = sideButton("QuestsButton", "GOALS", 366, Color3.fromRGB(140, 100, 62)) -- R7 palette: wood brown, rewards keeps amber
local settingsButton = sideButton("SettingsButton", "OPTIONS", 430, Color3.fromRGB(80, 105, 140))
local rewardsButton = sideButton("RewardsButton", "REWARDS", 494, Color3.fromRGB(196, 118, 28))
rewardsButton.TextSize = 15
local rewardsBadge = panel(rewardsButton, "DailyBadge", UDim2.new(0, 22, 0, 22),
	UDim2.new(1, -20, 0, -8), Color3.fromRGB(230, 84, 84), 0)
rewardsBadge.Visible = false
makeLabel(rewardsBadge, "BadgeText", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
	"!", 15, Color3.new(1, 1, 1), Enum.TextXAlignment.Center)
updateHudScale()

---------------------------------------------------------------- panels
local panelCaps = {}
local function makePanel(name, title, w, h)
	local p = panel(gui, name, UDim2.new(0.94, 0, 0.9, 0), UDim2.new(0.5, 0, 0.5, 0), NAVY, 0.04)
	p.AnchorPoint = Vector2.new(0.5, 0.5)
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(w, h)
	constraint.MinSize = Vector2.new(290, 300)
	constraint.Parent = p
	table.insert(panelCaps, { panel = p, cap = constraint, max = Vector2.new(w, h) })
	stroke(p, Color3.fromRGB(255, 252, 240), 3)
	p.Visible = false
	p.ZIndex = 10
	-- workb: striped shop-awning header
	for i = 0, 11 do
		local strip = panel(p, "AwningStrip", UDim2.new(1/12, 0, 0, 20),
			UDim2.new(i/12, 0, 0, 0),
			i % 2 == 0 and Color3.fromRGB(235, 154, 78) or Color3.fromRGB(255, 240, 214), 0)
		strip.ZIndex = 11
	end
	makeLabel(p, "Title", UDim2.new(1, -70, 0, 38), UDim2.new(0, 16, 0, 26), title, 22, GOLD).ZIndex = 11
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Size = UDim2.new(0, 50, 0, 50)
	close.Position = UDim2.new(1, -62, 0, 26)
	close.BackgroundColor3 = Color3.fromRGB(190, 65, 60)
	close.Text = "X"
	close.TextSize = 18
	close.Font = Enum.Font.GothamBold
	close.TextColor3 = Color3.fromRGB(255, 255, 255)
	close.ZIndex = 11
	close.Parent = p
	rounded(close, 9)
	close.MouseButton1Click:Connect(function() p.Visible = false end)
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Scroll"
	scroll.Size = UDim2.new(1, -20, 1, -82)
	scroll.Position = UDim2.new(0, 10, 0, 74)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 7
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ZIndex = 11
	scroll.Parent = p
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll
	return p, scroll
end

local jobsPanel, jobsScroll = makePanel("Jobs", "Take a Job - Contracts", 452, 470)
local shop, shopScroll = makePanel("Shop", "Upgrades & Areas", 452, 540)
local questsPanel, questsScroll = makePanel("Quests", "Goals · Achievements · Wood Collection", 452, 540)
local settingsPanel, settingsScroll = makePanel("Settings", "Options", 360, 320)

-- REWARDS panel (Round 5): daily streak, playtime milestone, codes.
-- Server owns all amounts; the client only displays state + sends actions.
local rewardsPanel, rewardsScroll = makePanel("Rewards", "REWARDS", 452, 440)
local function rewardCard(order, height)
	local card = panel(rewardsScroll, "RewardCard" .. order,
		UDim2.new(1, -8, 0, height), UDim2.new(0, 0, 0, 0), NAVY2, 0.08)
	card.LayoutOrder = order
	card.ZIndex = 11
	stroke(card, GOLD, 1.2)
	return card
end
local dailyCard = rewardCard(1, 134)
makeLabel(dailyCard, "DailyTitle", UDim2.new(0.5, -12, 0, 26),
	UDim2.new(0, 12, 0, 6), "Daily reward", 18, GOLD).ZIndex = 12
local dailyStreakLabel = makeLabel(dailyCard, "DailyStreak",
	UDim2.new(0.5, -12, 0, 26), UDim2.new(0.5, 0, 0, 6), "Streak: 0", 15,
	SKY, Enum.TextXAlignment.Right)
dailyStreakLabel.ZIndex = 12
local dayBoxes, dayLabels = {}, {}
for i = 1, 7 do
	local box = panel(dailyCard, "Day" .. i, UDim2.new(1 / 7, -12, 0, 40),
		UDim2.new((i - 1) / 7, 6, 0, 36), NAVY, 0.05)
	box.ZIndex = 12
	stroke(box, GOLD, 1)
	dayBoxes[i] = box
	dayLabels[i] = makeLabel(box, "DayLabel", UDim2.new(1, 0, 1, 0),
		UDim2.new(0, 0, 0, 0), "D" .. i, 15,
		Color3.fromRGB(160, 175, 190), Enum.TextXAlignment.Center)
	dayLabels[i].ZIndex = 13
end
local claimDailyButton = Instance.new("TextButton")
claimDailyButton.Name = "ClaimDaily"
claimDailyButton.Size = UDim2.new(1, -24, 0, 50)
claimDailyButton.Position = UDim2.new(0, 12, 0, 82)
claimDailyButton.BackgroundColor3 = Color3.fromRGB(32, 132, 72)
claimDailyButton.Text = "CLAIM DAILY"
claimDailyButton.TextSize = 16
claimDailyButton.Font = Enum.Font.GothamBold
claimDailyButton.TextColor3 = Color3.new(1, 1, 1)
claimDailyButton.AutoButtonColor = true
claimDailyButton.ZIndex = 12
claimDailyButton.Parent = dailyCard
rounded(claimDailyButton, 10)
claimDailyButton.MouseButton1Click:Connect(function()
	actionRemote:FireServer("claimDaily")
end)
local playCard = rewardCard(2, 78)
makeLabel(playCard, "PlayTitle", UDim2.new(1, -24, 0, 24),
	UDim2.new(0, 12, 0, 6), "Playtime rewards", 18, GOLD).ZIndex = 12
local playBack, playFill = bar(playCard, "PlayBar", UDim2.new(1, -24, 0, 22),
	UDim2.new(0, 12, 0, 32), GOLD)
playBack.ZIndex = 12
playFill.ZIndex = 13
local playBarText = makeLabel(playBack, "PlayBarText", UDim2.new(1, 0, 1, 0),
	UDim2.new(0, 0, 0, 0), "", 14, Color3.new(1, 1, 1),
	Enum.TextXAlignment.Center)
playBarText.ZIndex = 14
local playLabel = makeLabel(playCard, "PlayNext", UDim2.new(1, -24, 0, 22),
	UDim2.new(0, 12, 0, 56), "", 14, SKY)
playLabel.ZIndex = 12
local codesCard = rewardCard(3, 110)
makeLabel(codesCard, "CodesTitle", UDim2.new(1, -24, 0, 24),
	UDim2.new(0, 12, 0, 6), "Codes", 18, GOLD).ZIndex = 12
local codeBox = Instance.new("TextBox")
codeBox.Name = "CodeBox"
codeBox.Size = UDim2.new(1, -156, 0, 50)
codeBox.Position = UDim2.new(0, 12, 0, 32)
codeBox.BackgroundColor3 = NAVY
codeBox.TextColor3 = Color3.new(1, 1, 1)
codeBox.PlaceholderText = "Enter code"
codeBox.PlaceholderColor3 = Color3.fromRGB(160, 175, 190)
codeBox.Text = ""
codeBox.Font = Enum.Font.GothamBold
codeBox.TextSize = 17
codeBox.ClearTextOnFocus = false
codeBox.ZIndex = 12
codeBox.Parent = codesCard
rounded(codeBox, 10)
stroke(codeBox, GOLD, 1)
local redeemButton = Instance.new("TextButton")
redeemButton.Name = "Redeem"
redeemButton.Size = UDim2.new(0, 120, 0, 50)
redeemButton.Position = UDim2.new(1, -132, 0, 32)
redeemButton.BackgroundColor3 = Color3.fromRGB(196, 118, 28)
redeemButton.Text = "REDEEM"
redeemButton.TextSize = 16
redeemButton.Font = Enum.Font.GothamBold
redeemButton.TextColor3 = Color3.new(1, 1, 1)
redeemButton.AutoButtonColor = true
redeemButton.ZIndex = 12
redeemButton.Parent = codesCard
rounded(redeemButton, 10)
local function submitCode()
	if codeBox.Text ~= "" then
		actionRemote:FireServer("redeemCode", codeBox.Text)
		codeBox.Text = ""
	end
end
redeemButton.MouseButton1Click:Connect(submitCode)
codeBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then submitCode() end
end)
makeLabel(codesCard, "CodesHint", UDim2.new(1, -24, 0, 22),
	UDim2.new(0, 12, 0, 84),
	"Codes are shared by the developer!", 14, SKY).ZIndex = 12
local MILESTONE_AT = { 600, 1800, 3600, 7200, 14400, 28800 }
local function fmtPlayTime(secs)
	secs = math.max(0, math.floor(tonumber(secs) or 0))
	if secs >= 3600 then return string.format("%.1fh", secs / 3600) end
	return math.floor(secs / 60) .. "m"
end
local function refreshRewards(data)
	local canClaim = data.dailyCanClaim == true
	rewardsBadge.Visible = canClaim
	local streak = math.max(1, math.floor(tonumber(data.dailyStreak) or 1))
	local todayIdx = ((streak - 1) % 7) + 1
	dailyStreakLabel.Text = "Streak: " .. streak
		.. (canClaim and " (claim today!)" or " (claimed)")
	for i = 1, 7 do
		if i == todayIdx then
			dayBoxes[i].BackgroundColor3 = canClaim
				and Color3.fromRGB(32, 132, 72) or GOLD
			dayLabels[i].TextColor3 = Color3.fromRGB(20, 40, 20)
			dayLabels[i].Text = canClaim and ("D" .. i) or ("D" .. i .. " x")
		elseif i < todayIdx then
			dayBoxes[i].BackgroundColor3 = Color3.fromRGB(196, 118, 28)
			dayLabels[i].TextColor3 = Color3.new(1, 1, 1)
			dayLabels[i].Text = "D" .. i .. " x"
		else
			dayBoxes[i].BackgroundColor3 = NAVY
			dayLabels[i].TextColor3 = Color3.fromRGB(160, 175, 190)
			dayLabels[i].Text = "D" .. i
		end
	end
	if canClaim then
		claimDailyButton.Text = "CLAIM +" .. fmt(data.dailyReward) .. " COINS"
		claimDailyButton.BackgroundColor3 = Color3.fromRGB(32, 132, 72)
	else
		claimDailyButton.Text = "Claimed today - come back tomorrow"
		claimDailyButton.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
	end
	local secs = math.max(0, tonumber(data.playSeconds) or 0)
	local nextAt = tonumber(data.nextMilestoneAt)
	if nextAt and nextAt > 0 then
		local prevAt = 0
		for _, at in ipairs(MILESTONE_AT) do
			if at < nextAt then prevAt = at end
		end
		local frac = math.clamp((secs - prevAt) / math.max(1, nextAt - prevAt), 0, 1)
		playFill.Size = UDim2.new(frac, 0, 1, 0)
		playBarText.Text = fmtPlayTime(secs) .. " / " .. fmtPlayTime(nextAt)
		playLabel.Text = "Next playtime reward: +" .. fmt(data.nextMilestoneReward)
			.. " coins at " .. fmtPlayTime(nextAt) .. " played"
	else
		playFill.Size = UDim2.new(1, 0, 1, 0)
		playBarText.Text = fmtPlayTime(secs) .. " played"
		playLabel.Text = "All playtime rewards claimed - legend!"
	end
end

local function togglePanel(p)
	local was = p.Visible
	jobsPanel.Visible = false
	shop.Visible = false
	questsPanel.Visible = false
	settingsPanel.Visible = false
	rewardsPanel.Visible = false
	-- one-modal: WORKERS (RefBarGui, defined later) never stacks under these
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then
		for _, d in ipairs(pg:GetDescendants()) do
			if d.Name == "WorkBWorkerPanel" or d.Name == "DeepHowToCard" or d.Name == "WorkBDialogue" then d.Visible = false end -- Crew D one-modal (dialogue too)
		end
	end
	p.Visible = not was
end
-- Crew D TAKE A JOB cards: server-tracked contract pick. Progress
-- reads lastState.r6; refresh is signature-gated in the state handler.
local JOBS = { cards = {} } -- one local: chunk is at register limit
local function makeJobCard(order, kind, title, desc, accent)
	local card = panel(jobsScroll, "JobCard_" .. kind, UDim2.new(1, -8, 0, 92), UDim2.new(0, 0, 0, 0), NAVY2, 0.08)
	card.LayoutOrder = order; card.ZIndex = 11; stroke(card, accent, 1.4)
	makeLabel(card, "Name", UDim2.new(1, -158, 0, 26), UDim2.new(0, 12, 0, 7), title, 18, accent).ZIndex = 12
	local descLbl = makeLabel(card, "Desc", UDim2.new(1, -158, 0, 44), UDim2.new(0, 12, 0, 36), desc, 14, Color3.fromRGB(190, 212, 228))
	descLbl.ZIndex = 12; descLbl.TextWrapped = true; descLbl.TextYAlignment = Enum.TextYAlignment.Top
	local btn = Instance.new("TextButton")
	btn.Name = "Take"; btn.Size = UDim2.new(0, 132, 0, 56); btn.Position = UDim2.new(1, -144, 0.5, -28)
	btn.BackgroundColor3 = Color3.fromRGB(32, 132, 72); btn.Text = "TAKE"
	btn.TextSize = 17; btn.Font = Enum.Font.GothamBold; btn.TextColor3 = Color3.new(1, 1, 1)
	btn.TextWrapped = true; btn.AutoButtonColor = true; btn.ZIndex = 12; btn.Parent = card
	rounded(btn, 10)
	btn.MouseButton1Click:Connect(function()
		local c = JOBS.cards[kind]
		if c and c.done then return end -- DONE is greyed: honest, no server fire
		SND.play("ui", "click")
		if not (c and c.tracking) then actionRemote:FireServer("takeJob", kind) end
		jobsPanel.Visible = false -- trail/objective now carry the tracked job
	end)
	JOBS.cards[kind] = { desc = descLbl, btn = btn, baseDesc = desc }
end
makeJobCard(1, "daily", "DAILY JOB - fell 15 trees", "Bonus +45 coins when the 15th tree falls. Progress rides the objective line.", GOLD)
makeJobCard(2, "weekly", "WEEKLY JOB - fell 90 trees", "Bonus +270 coins when the 90th tree falls. Progress rides the objective line.", Color3.fromRGB(140, 220, 255))
makeJobCard(3, "open", "OPEN CHOP - no contract", "Chop, slice and sell at your pace. Daily/weekly still count in the background.", Color3.fromRGB(150, 235, 170))
do local jobsHint = makeLabel(jobsScroll, "JobsHint", UDim2.new(1, -8, 0, 40), UDim2.new(0, 4, 0, 0),
	"First time? SHOP (right): Axe Power 40 or Log Capacity 35 with starter coins, then follow the green arrows to a pine.",
	14, SKY, Enum.TextXAlignment.Center)
jobsHint.LayoutOrder = 4; jobsHint.ZIndex = 11; jobsHint.TextWrapped = true end
function JOBS.refresh(data)
	local r = (data and data.r6) or {}
	local tracked = (data and data.trackedJob) or "open"
	local sig = tracked .. "|" .. tostring(r.dailyProg) .. "|" .. tostring(r.dailyDone)
		.. "|" .. tostring(r.weeklyProg) .. "|" .. tostring(r.weeklyDone)
	if sig == JOBS.sig then return end
	JOBS.sig = sig
	local function paint(kind, prog, goal, done, reward)
		local c = JOBS.cards[kind]; if not c then return end
		c.done, c.tracking = done == true, tracked == kind and not done
		if done then
			c.desc.Text = "DONE - +" .. reward .. " bonus paid. Resets next period."
			c.btn.Text = "DONE"; c.btn.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
		elseif tracked == kind then
			c.desc.Text = c.baseDesc .. "  Progress: " .. prog .. "/" .. goal .. " trees."
			c.btn.Text = "TRACKING"; c.btn.BackgroundColor3 = Color3.fromRGB(196, 118, 28)
		else
			c.desc.Text = c.baseDesc .. "  Progress: " .. prog .. "/" .. goal .. " trees."
			c.btn.Text = "TAKE"; c.btn.BackgroundColor3 = Color3.fromRGB(32, 132, 72)
		end
	end
	paint("daily", r.dailyProg or 0, r.dailyGoal or 15, r.dailyDone == true, r.dailyReward or 45)
	paint("weekly", r.weeklyProg or 0, r.weeklyGoal or 90, r.weeklyDone == true, r.weeklyReward or 270)
	local oc = JOBS.cards.open
	oc.done, oc.tracking = false, tracked == "open"
	oc.btn.Text = tracked == "open" and "TRACKING" or "TAKE"
	oc.btn.BackgroundColor3 = tracked == "open" and Color3.fromRGB(196, 118, 28) or Color3.fromRGB(32, 132, 72)
end
startButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); JOBS.refresh(lastState); togglePanel(jobsPanel) end)
shopButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(shop) end)
questsButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(questsPanel) end)
settingsButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(settingsPanel) end)
rewardsButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(rewardsPanel) end)

-- shop cards
local rows = {}
local function pips(level, max)
	local filled = math.floor(level / max * 10 + 0.5)
	return string.rep("●", filled) .. string.rep("○", 10 - filled)
end
local function makeCard(parent, order, id, name, desc, accent)
	local card = panel(parent, "Card_" .. id, UDim2.new(1, -8, 0, 66), UDim2.new(0, 0, 0, 0), NAVY2, 0.08)
	card.LayoutOrder = order
	card.ZIndex = 11
	stroke(card, accent or Color3.fromRGB(95, 150, 90), 1.2)
	local nameLbl = makeLabel(card, "Name", UDim2.new(1, -150, 0, 24), UDim2.new(0, 12, 0, 5), name, 17,
		accent or Color3.fromRGB(255, 255, 255))
	nameLbl.ZIndex = 12
	local descLbl = makeLabel(card, "Desc", UDim2.new(1, -150, 0, 20), UDim2.new(0, 12, 0, 28), desc, 14.5,
		Color3.fromRGB(190, 212, 228))
	descLbl.ZIndex = 12
	descLbl.TextWrapped = true
	local pipLbl = makeLabel(card, "Pips", UDim2.new(1, -150, 0, 16), UDim2.new(0, 12, 0, 47), "", 14, SKY)
	pipLbl.ZIndex = 12
	local button = Instance.new("TextButton")
	button.Name = "Buy"
	button.Size = UDim2.new(0, 128, 0, 54)
	button.Position = UDim2.new(1, -140, 0.5, -27)
	button.BackgroundColor3 = Color3.fromRGB(32, 132, 72)
	button.Text = "..."
	button.TextSize = 15
	button.Font = Enum.Font.GothamBold
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.TextWrapped = true
	button.ZIndex = 12
	button.Parent = card
	rounded(button, 10)
	rows[id] = { card = card, button = button, nameLbl = nameLbl, descLbl = descLbl, pipLbl = pipLbl }
	return rows[id]
end
local order = 0
for _, def in ipairs(UPGRADES) do
	order = order + 1
	local row = makeCard(shopScroll, order, def.id, def.name, def.desc)
	row.button.MouseButton1Click:Connect(function()
		if row.button.Text == "MAX" then return end -- Crew D: label, not a server refusal + buy sound
		SND.play("ui", "buy"); actionRemote:FireServer("buy", def.id) end)
end
order = order + 1
local sep1 = makeLabel(shopScroll, "SepAreas", UDim2.new(1, -8, 0, 26), UDim2.new(0, 0, 0, 0),
	"— AREAS —", 15, GOLD, Enum.TextXAlignment.Center)
sep1.LayoutOrder = order
sep1.ZIndex = 11
for _, def in ipairs(AREAS) do
	order = order + 1
	local row = makeCard(shopScroll, order, def.id, def.name, def.desc, Color3.fromRGB(255, 205, 150))
	row.button.MouseButton1Click:Connect(function()
		if row.button.Text == "Unlocked" then return end
		SND.play("success", "unlock"); actionRemote:FireServer("unlock", def.id) end)
end
order = order + 1
local sep2 = makeLabel(shopScroll, "SepCrew", UDim2.new(1, -8, 0, 26), UDim2.new(0, 0, 0, 0),
	"— CREW & LEGEND —", 15, GOLD, Enum.TextXAlignment.Center)
sep2.LayoutOrder = order
sep2.ZIndex = 11
order = order + 1
local helperRow = makeCard(shopScroll, order, "helper", "Lumberjack Helper",
	"Chops and sells logs while you chop", Color3.fromRGB(130, 240, 205))
helperRow.button.MouseButton1Click:Connect(function()
	if helperRow.button.Text == "MAX" then return end
	actionRemote:FireServer("hire") end)
order = order + 1
local prestigeRow = makeCard(shopScroll, order, "prestige", "Prestige: Lumber Legend",
	"Reset coins/upgrades/areas/level for +25% permanent log value forever. "
		.. "Keeps helper, quests, achievements, collection, rewards. Needs Lv " .. PRESTIGE_LEVEL
		.. " or " .. fmtFull(PRESTIGE_COINS) .. " earned since last prestige (you: 0)",
	Color3.fromRGB(255, 215, 90))
prestigeRow.card.Size = UDim2.new(1, -8, 0, 96) -- template needs the room
prestigeRow.descLbl.Size = UDim2.new(1, -150, 0, 44)
prestigeRow.pipLbl.Position = UDim2.new(0, 12, 0, 74)
prestigeRow.button.Text = "PRESTIGE"
prestigeRow.button.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
local prestigeArmedAt = 0
prestigeRow.button.MouseButton1Click:Connect(function()
	local pEligible = lastState and (lastState.prestigeNeed or 0) > 0
		and ((lastState.level or 1) >= PRESTIGE_LEVEL
		or (lastState.prestigeProgress or 0) >= lastState.prestigeNeed)
	if not pEligible then -- exact need locally, no server fire / fake confirm arm
		if showToast then showToast("Prestige needs Lv " .. PRESTIGE_LEVEL .. " or " .. PRESTIGE_COINS
			.. " earned since last prestige (you: Lv" .. ((lastState and lastState.level) or 1)
			.. ", " .. ((lastState and lastState.prestigeProgress) or 0) .. " earned)") end
		return end
	if prestigeArmedAt > 0 and os.clock() - prestigeArmedAt < 4 then
		prestigeArmedAt = 0
		prestigeRow.button.Text = "Prestiging..."
		showToast("Prestiging... helper, quests, achievements, collection and rewards are kept.")
		actionRemote:FireServer("prestige")
	else
		prestigeArmedAt = os.clock()
		prestigeRow.button.Text = "Tap again to CONFIRM reset!"
		prestigeRow.button.BackgroundColor3 = Color3.fromRGB(210, 70, 60)
		task.delay(4, function()
			if prestigeArmedAt ~= 0 and os.clock() - prestigeArmedAt >= 4 then
				prestigeArmedAt = 0
				if lastState then refresh(lastState) end
			end
		end)
	end
end)

-- quests panel content (labels prebuilt, text refreshed)
local function panelLine(parent, orderIdx, text, size, color, h)
	local l = makeLabel(parent, "Line" .. orderIdx, UDim2.new(1, -8, 0, h or 24), UDim2.new(0, 4, 0, 0),
		text, size or 15, color or Color3.fromRGB(255, 255, 255))
	l.LayoutOrder = orderIdx
	l.ZIndex = 11
	l.TextWrapped = true
	return l
end
local qOrder = 0
qOrder = qOrder + 1
local questDetail = panelLine(questsScroll, qOrder, "Current quest: —", 16, GOLD, 52)
qOrder = qOrder + 1
settings._achHead = panelLine(questsScroll, qOrder, "— ACHIEVEMENTS —", 15, GOLD, 26)
local achievementLabels = {}
for i, name in ipairs(ACHIEVEMENT_NAMES) do
	qOrder = qOrder + 1
	achievementLabels[i] = panelLine(questsScroll, qOrder, "○ " .. name, 14, Color3.fromRGB(160, 175, 190), 22)
end
qOrder = qOrder + 1
local collectionHead = panelLine(questsScroll, qOrder, "— WOOD COLLECTION 0/9 —", 15, GOLD, 26)
local speciesLabels = {}
for i, sp in ipairs(SPECIES) do
	qOrder = qOrder + 1
	speciesLabels[i] = panelLine(questsScroll, qOrder, "? ? ?", 14, Color3.fromRGB(140, 155, 170), 22)
end

qOrder = qOrder + 1
settings._trophyLine = panelLine(questsScroll, qOrder,
	"Trophy wall: collect to mount trophies in the world.", 14, Color3.fromRGB(255, 226, 160), 44)

-- Round 7: contracts/season line + REAL crew invite UI (QUESTS roster
-- picker + invite popup). Server validates everything; this is a view.
-- Flag OFF: roster empty, popup never shows, solo HUD unchanged.
qOrder = qOrder + 1
panelLine(questsScroll, qOrder, "— GOALS · SEASON · CO-OP CREW —", 15, GOLD, 26)
qOrder = qOrder + 1
settings._r6Line = panelLine(questsScroll, qOrder,
	"Daily/weekly contracts progress as you play.", 14, Color3.fromRGB(190, 220, 240), 64)
qOrder = qOrder + 1
settings._crewRow = makeCard(questsScroll, qOrder, "crew", "Crew (co-op alpha)",
	"Pick a player below: shared rare bonuses, equal split. Flag OFF by default.")
settings._crewRow.button.Text = "PICK BELOW"
settings._crewRow.button.MouseButton1Click:Connect(function()
	if settings._crewed then actionRemote:FireServer("coopLeave") end
end)
settings._rosterRows = {}
settings._rosterNames = {}
for i = 1, 8 do
	qOrder = qOrder + 1
	local row = makeCard(questsScroll, qOrder, "roster" .. i, "—", "Crew roster")
	row.card.Size = UDim2.new(1, -8, 0, 58)
	row.card.Visible = false
	local idx = i
	row.button.Text = "INVITE"
	row.button.MouseButton1Click:Connect(function()
		local name = settings._rosterNames[idx]
		if name then actionRemote:FireServer("coopInvite", name) end
	end)
	settings._rosterRows[i] = row
end
qOrder = qOrder + 1
settings._crewAcceptRow = makeCard(questsScroll, qOrder, "crewAccept", "Crew invite",
	"Accept a waiting crew invite (60 seconds).")
settings._crewAcceptRow.button.Text = "ACCEPT CREW"
settings._crewAcceptRow.button.MouseButton1Click:Connect(function()
	actionRemote:FireServer("coopAccept")
end)
qOrder = qOrder + 1
settings._crewDeclineRow = makeCard(questsScroll, qOrder, "crewDecline", "Decline invite",
	"Decline a waiting crew invite (sender is told).")
settings._crewDeclineRow.button.Text = "DECLINE"
settings._crewDeclineRow.button.BackgroundColor3 = Color3.fromRGB(150, 70, 62)
settings._crewDeclineRow.button.MouseButton1Click:Connect(function()
	actionRemote:FireServer("coopDecline")
end)
-- Invite popup: top-centre, scale width capped for phones, 48px buttons
-- (touch targets), never blocks the verb buttons at the bottom.
settings._invitePopup = panel(gui, "CrewInvitePopup", UDim2.new(0.92, 0, 0, 118),
	UDim2.new(0.5, 0, 0, 86), NAVY, 0.03)
settings._invitePopup.AnchorPoint = Vector2.new(0.5, 0)
settings._invitePopup.ZIndex = 20
settings._invitePopup.Visible = false
stroke(settings._invitePopup, GOLD, 2)
local inviteCap = Instance.new("UISizeConstraint")
inviteCap.MaxSize = Vector2.new(420, 118)
inviteCap.MinSize = Vector2.new(280, 118)
inviteCap.Parent = settings._invitePopup
settings._inviteText = makeLabel(settings._invitePopup, "InviteText",
	UDim2.new(1, -24, 0, 52), UDim2.new(0, 12, 0, 8),
	"Crew invite", 17, Color3.fromRGB(255, 244, 205), Enum.TextXAlignment.Center)
settings._inviteText.TextWrapped = true
settings._inviteText.ZIndex = 21
local function inviteButton(name, text, xScale, color, action)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = UDim2.new(0.44, 0, 0, 48)
	b.Position = UDim2.new(xScale, 0, 1, -56)
	b.BackgroundColor3 = color
	b.Text = text
	b.TextSize = 16
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.AutoButtonColor = true
	b.ZIndex = 21
	b.Parent = settings._invitePopup
	rounded(b, 10)
	b.MouseButton1Click:Connect(function()
		settings._invitePopup.Visible = false
		actionRemote:FireServer(action)
	end)
	return b
end
settings._inviteAcceptBtn = inviteButton("InviteAccept", "ACCEPT CREW", 0.04,
	Color3.fromRGB(32, 138, 76), "coopAccept")
settings._inviteDeclineBtn = inviteButton("InviteDecline", "DECLINE", 0.52,
	Color3.fromRGB(150, 70, 62), "coopDecline")


-- settings toggles
local settingRows = {}
local settingOrder = 0
local function makeToggle(key, label, desc)
	settingOrder = settingOrder + 1
	local row = makeCard(settingsScroll, settingOrder, "set_" .. key, label, desc)
	row.button.MouseButton1Click:Connect(function()
		settings[key] = not settings[key]
		row.button.Text = settings[key] and "ON" or "OFF"
		row.button.BackgroundColor3 = settings[key] and Color3.fromRGB(32, 132, 72) or Color3.fromRGB(110, 110, 120)
		if key == "combo" then comboPanel.Visible = settings.combo and lastState ~= nil and (lastState.combo or 0) > 0 end
		if key == "bigText" and updateHudScale then updateHudScale() end
		actionRemote:FireServer("settings", { key = key, value = settings[key] })
	end)
	row.button.Text = settings[key] and "ON" or "OFF"
	settingRows[key] = row
end
makeToggle("particles", "Particles", "Splashes, sparkles and confetti")
makeToggle("popups", "Coin Popups", "Floating +N text in the world")
makeToggle("combo", "Combo Meter", "Show your chop-streak meter")
makeToggle("reducedFlash", "Reduced Flash", "No confetti bursts or banner pop animation")
makeToggle("bigText", "Large Text", "Bigger HUD and buttons (saved)")
-- W4 Detail cycle row (persisted; LOD radius High=inf Balanced/Low culled)
LOD.row = makeCard(settingsScroll, 6, "set_detail", "Detail",
	"Decor + lamp distance: High / Balanced / Low (saved)")
LOD.row.button.MouseButton1Click:Connect(function()
	local order = { High = "Balanced", Balanced = "Low", Low = "High" }
	settings.detail = order[settings.detail] or "High"
	LOD.paintRow(); LOD.acc = 1 -- apply on next heartbeat tick
	actionRemote:FireServer("settings", { key = "detail", value = settings.detail })
end)
LOD.paintRow()
-- round 3 sound rows (persisted server-side; silent until ids are filled)
SND.muteRow = makeCard(settingsScroll, 7, "set_soundMute", "Sound",
	"Mute or unmute all game sound (saved)")
SND.volRow = makeCard(settingsScroll, 8, "set_soundVol", "Sound Volume",
	"Tap to cycle volume (saved)")
function SND.paintRows()
	SND.muteRow.button.Text = settings.soundMuted and "MUTED" or "ON"
	SND.muteRow.button.BackgroundColor3 = settings.soundMuted
		and Color3.fromRGB(110, 110, 120) or Color3.fromRGB(32, 132, 72)
	SND.volRow.button.Text = tostring(settings.soundVolume) .. "%"
	SND.volRow.button.BackgroundColor3 = Color3.fromRGB(72, 142, 200)
end
SND.muteRow.button.MouseButton1Click:Connect(function()
	settings.soundMuted = not settings.soundMuted
	SND.paintRows(); SND.sendSettings(); SND.play("ui", "click")
end)
SND.volRow.button.MouseButton1Click:Connect(function()
	local steps = { 0, 25, 50, 75, 100 }
	local nxt = 70
	for _, v in ipairs(steps) do
		if v > settings.soundVolume then nxt = v break end
		nxt = 0
	end
	settings.soundVolume = nxt
	if nxt > 0 then settings.soundMuted = false end
	SND.paintRows(); SND.sendSettings(); SND.play("ui", "click")
end)
SND.paintRows()

do -- R8 block scoped: client main chunk is at the Luau local limit
-- R8 accessibility rows: reduced motion, colourblind icons/tags,
-- text scaling (Normal/Large/XLarge), remappable prompt key (E/F/G).
-- All persisted server-side via the settings whitelist.
local function r8Toggle(order, key, label, desc)
	local row = makeCard(settingsScroll, order, "set_" .. key, label, desc)
	row.button.MouseButton1Click:Connect(function()
		settings[key] = not settings[key]
		row.button.Text = settings[key] and "ON" or "OFF"
		row.button.BackgroundColor3 = settings[key] and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(110, 110, 120)
		actionRemote:FireServer("settings", { key = key, value = settings[key] })
	end)
	row.button.Text = settings[key] and "ON" or "OFF"
	row.button.BackgroundColor3 = settings[key] and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(110, 110, 120)
	settingRows[key] = row
	return row
end
r8Toggle(9, "reducedMotion", "Reduced Motion", "Calmer banners, fewer particles, no pulsing")
r8Toggle(10, "colorblindIcons", "Icons + Tags", "Rarity/zone shown as shapes + text, not colour alone")
settings._textScaleRow = makeCard(settingsScroll, 11, "set_textScale", "Text Scale",
	"HUD text size: Normal / Large / XLarge (saved)")
function settings._paintTextScale()
	settings._textScaleRow.button.Text = string.upper(settings.textScale or "Normal")
	settings._textScaleRow.button.BackgroundColor3 = Color3.fromRGB(72, 142, 200)
end
settings._textScaleRow.button.MouseButton1Click:Connect(function()
	local order = { Normal = "Large", Large = "XLarge", XLarge = "Normal" }
	settings.textScale = order[settings.textScale] or "Normal"
	settings._paintTextScale()
	if updateHudScale then updateHudScale() end
	actionRemote:FireServer("settings", { key = "textScale", value = settings.textScale })
end)
settings._paintTextScale()
settings._promptKeyRow = makeCard(settingsScroll, 12, "set_promptKey", "Prompt Key",
	"Hold-key for gates: E / F / G (saved; touch unchanged)")
function settings._paintPromptKey()
	settings._promptKeyRow.button.Text = "HOLD " .. (settings.promptKey or "E")
	settings._promptKeyRow.button.BackgroundColor3 = Color3.fromRGB(72, 142, 200)
end
settings._promptKeyRow.button.MouseButton1Click:Connect(function()
	local order = { E = "F", F = "G", G = "E" }
	settings.promptKey = order[settings.promptKey] or "E"
	settings._paintPromptKey()
	actionRemote:FireServer("settings", { key = "promptKey", value = settings.promptKey })
end)
settings._paintPromptKey()
-- Remapped prompt key: F/G hold the nearest enabled ProximityPrompt
-- via InputHoldBegin/End (E stays native). Display text follows too.
do
	local heldPrompt = nil
	local function nearestPrompt()
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then return nil end
		local best, bestDist = nil, math.huge
		for _, obj in ipairs(Workspace:GetDescendants()) do
			if obj:IsA("ProximityPrompt") and obj.Enabled and obj.Parent
				and obj.Parent:IsA("BasePart") then
				local dist = (obj.Parent.Position - root.Position).Magnitude
				if dist <= (obj.MaxActivationDistance or 10) and dist < bestDist then
					best, bestDist = obj, dist
				end
			end
		end
		return best
	end
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or settings.promptKey == "E" then return end
		if input.KeyCode == Enum.KeyCode[settings.promptKey or "E"] then
			heldPrompt = nearestPrompt()
			if heldPrompt then pcall(function() heldPrompt:InputHoldBegin() end) end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if heldPrompt and input.KeyCode == Enum.KeyCode[settings.promptKey or "E"] then
			pcall(function() heldPrompt:InputHoldEnd() end)
			heldPrompt = nil
		end
	end)
end
end -- R8 accessibility block

local layoutMode = nil -- set by applyLayout below; banner tween reads it
---------------------------------------------------------------- toasts / banner
local toastFrame = Instance.new("Frame")
toastFrame.Name = "Toasts"
toastFrame.Size = UDim2.new(0, 440, 0, 84) -- workb compact, below tutorial card
toastFrame.Position = UDim2.new(0.5, -220, 0, 238)
toastFrame.BackgroundTransparency = 1
toastFrame.Parent = gui
local toastLayout = Instance.new("UIListLayout")
toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
toastLayout.Padding = UDim.new(0, 6)
toastLayout.Parent = toastFrame

local lastToastText, lastToastAt = nil, -10
showToast = function(text)
	if text == lastToastText and os.clock() - lastToastAt < 2.5 then return end
	lastToastText, lastToastAt = text, os.clock()
	SND.play("ui", (string.find(text, "locked") or string.find(text, "Not enough")) and "error" or "toast")
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(0.96, 0, 0, 36)
	label.BackgroundColor3 = NAVY
	label.BackgroundTransparency = 0.15
	label.Text = text
	label.TextSize = 15
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(242, 248, 255)
	label.TextWrapped = true
	label.Parent = toastFrame
	rounded(label, 10)
	stroke(label, Color3.fromRGB(120, 190, 110), 1)
	local labels = {}
	for _, child in ipairs(toastFrame:GetChildren()) do
		if child:IsA("TextLabel") then table.insert(labels, child) end
	end
	while #labels > 2 do -- declutter max 2 toasts
		labels[1]:Destroy()
		table.remove(labels, 1)
	end
	task.delay(3.4, function()
		if label.Parent then
			TweenService:Create(label, TweenInfo.new(0.5), { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
			task.wait(0.55)
			label:Destroy()
		end
	end)
end

local bannerFrame = panel(gui, "Banner", UDim2.new(0.86, 0, 0, 96), UDim2.new(0.5, 0, 0, 150),
	Color3.fromRGB(24, 20, 44), 0.12)
stroke(bannerFrame, GOLD, 2)
bannerFrame.AnchorPoint = Vector2.new(0.5, 0)
local bannerCap = Instance.new("UISizeConstraint")
bannerCap.MaxSize = Vector2.new(620, 96)
bannerCap.Parent = bannerFrame
bannerFrame.Visible = false
bannerFrame.ZIndex = 20
local bannerText = makeLabel(bannerFrame, "BannerText", UDim2.new(1, -20, 0, 48), UDim2.new(0, 10, 0, 8),
	"", 34, GOLD, Enum.TextXAlignment.Center)
bannerText.ZIndex = 21
bannerText.TextScaled = true
local bannerTextCap = Instance.new("UITextSizeConstraint")
bannerTextCap.MaxTextSize = 34
bannerTextCap.Parent = bannerText
local bannerSub = makeLabel(bannerFrame, "BannerSub", UDim2.new(1, -20, 0, 30), UDim2.new(0, 10, 0, 58),
	"", 17, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
bannerSub.ZIndex = 21
local bannerQueue = {}
local bannerBusy = false
local function showBanner(text, sub)
	while #bannerQueue >= 3 do table.remove(bannerQueue, 1) end
	table.insert(bannerQueue, { text = text, sub = sub or "" })
	if bannerBusy then return end
	bannerBusy = true
	task.spawn(function()
		while #bannerQueue > 0 do
			local item = table.remove(bannerQueue, 1)
			bannerText.Text = item.text
			bannerSub.Text = item.sub
			bannerFrame.Visible = true
			if settings.reducedFlash or settings.reducedMotion then -- W3/R8: appear, don't pop
				bannerFrame.Size = UDim2.new(0.86, 0, 0, 96)
				bannerFrame.Position = UDim2.new(0.5, 0, 0, 150)
			elseif layoutMode == "compact" then
				bannerFrame.Size = UDim2.new(0.54, 0, 0, 72)
				bannerFrame.Position = UDim2.new(0.5, 0, 0, 92)
				TweenService:Create(bannerFrame, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
					{ Size = UDim2.new(0.62, 0, 0, 84), Position = UDim2.new(0.5, 0, 0, 86) }):Play()
			else
				bannerFrame.Size = UDim2.new(0.72, 0, 0, 80)
				bannerFrame.Position = UDim2.new(0.5, 0, 0, 158)
				TweenService:Create(bannerFrame, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
						{ Size = UDim2.new(0.86, 0, 0, 96), Position = UDim2.new(0.5, 0, 0, 150) }):Play()
			end
			task.wait(2.3)
			bannerFrame.Visible = false
			task.wait(0.15)
		end
		bannerBusy = false
	end)
end


-- ---------- landscape-phone layout (e.g. 844x390) ----------
-- Compact (ViewportSize.Y < 500) is a real rearrangement, not just scale:
-- objective/bonus move beside the left stack, side buttons shrink into a
-- 4-high right column, the bottom stack drops to the screen edge, the hint
-- tucks bottom-left clear of the bars, banner/toasts shrink and re-centre,
-- and panel caps shorten so every panel (incl. REWARDS) fits the height.
-- Desktop/narrow layouts are restored exactly above the breakpoint.
local function applyLayout()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize
	if not vp then return end
	local mode = vp.Y < 500 and "compact" or (vp.X < 700 and "narrow" or "desktop")
	if mode == layoutMode then return end
	layoutMode = mode
	if mode == "compact" then
		coinsPanel.Position = UDim2.new(0, 12, 0, 64)
		questPanel.Position = UDim2.new(0, 12, 0, 124)
		questPanel.Size = UDim2.new(0, 238, 0, 58)
		objectiveLabel.Size = UDim2.new(0, 430, 0, 44)
		objectiveLabel.Position = UDim2.new(0, 262, 0, 64)
		bonusLabel.Size = UDim2.new(0, 430, 0, 22)
		bonusLabel.Position = UDim2.new(0, 262, 0, 112)
		local ys = { 238, 294, 350, 406, 462 } -- below objective card
		for i, b in ipairs({ startButton, shopButton, questsButton, settingsButton, rewardsButton }) do
			b.Size = UDim2.new(0, 92, 0, 52)
			b.Position = UDim2.new(1, -104, 0, ys[i])
		end
		comboPanel.Position = UDim2.new(0.5, 0, 1, -118)
		carryBack.Position = UDim2.new(0.5, 0, 1, -72)
		xpBack.Position = UDim2.new(0.5, 0, 1, -40)
		xpLabel.Size = UDim2.new(0, 380, 0, 16)
		xpLabel.Position = UDim2.new(0.5, -190, 1, -22)
		hintLabel.TextWrapped = true
	hintLabel.Text = TOUCH_RAISE > 0 and "Tap CHOP at the notch = CRIT!\nHold prompts at gates - sell at SAWMILL" or "Left Mouse = CHOP at notch = CRIT!\nHold E at gates - sell at SAWMILL"
		hintLabel.Size = UDim2.new(0, 230, 0, 44)
		hintLabel.Position = UDim2.new(0, 12, 1, -58)
		toastFrame.Size = UDim2.new(0, 440, 0, 84)
		toastFrame.Position = UDim2.new(0.5, -220, 0, 238)
		bannerFrame.Size = UDim2.new(0.62, 0, 0, 84)
		bannerFrame.Position = UDim2.new(0.5, 0, 0, 86)
		bannerCap.MaxSize = Vector2.new(540, 84)
		for _, entry in ipairs(panelCaps) do
			entry.cap.MinSize = Vector2.new(280, 260)
			entry.cap.MaxSize = Vector2.new(entry.max.X, math.min(entry.max.Y, 410))
		end
	else
		local narrow = mode == "narrow"
		coinsPanel.Position = UDim2.new(0, 12, 0, 64)
		questPanel.Position = UDim2.new(0, 12, 0, 124)
		questPanel.Size = UDim2.new(0, 238, 0, 62)
		if narrow then
			objectiveLabel.Size = UDim2.new(0, 300, 0, 44)
			objectiveLabel.Position = UDim2.new(0.5, -150, 0, 196)
			bonusLabel.Size = UDim2.new(0, 300, 0, 22)
			bonusLabel.Position = UDim2.new(0.5, -150, 0, 244)
			hintLabel.Position = UDim2.new(0, 12, 1, -196 - TOUCH_RAISE)
		else
			objectiveLabel.Size = UDim2.new(0.4, 0, 0, 44)
			objectiveLabel.Position = UDim2.new(0.32, 0, 0, 64)
			bonusLabel.Size = UDim2.new(0.4, 0, 0, 22)
			bonusLabel.Position = UDim2.new(0.32, 0, 0, 112)
			hintLabel.Position = UDim2.new(0, 12, 1, -56 - TOUCH_RAISE)
		end
		hintLabel.Text = TOUCH_RAISE > 0 and "Tap CHOP at the notch (centre = CRIT) - hold prompts at gates - Sell + slice at the SAWMILL" or "Left Mouse = swing at the notch (centre = CRIT) - Hold E at gates - Sell + slice at the SAWMILL"
		hintLabel.Size = UDim2.new(0, 240, 0, 44)
		local ys = { 238, 302, 366, 430, 494 } -- below objective card
		for i, b in ipairs({ startButton, shopButton, questsButton, settingsButton, rewardsButton }) do
			b.Size = UDim2.new(0, 92, 0, 56)
			b.Position = UDim2.new(1, -104, 0, ys[i])
		end
		comboPanel.Position = UDim2.new(0.5, 0, 1, -132 - TOUCH_RAISE)
		carryBack.Position = UDim2.new(0.5, 0, 1, -86 - TOUCH_RAISE)
		xpBack.Position = UDim2.new(0.5, 0, 1, -54 - TOUCH_RAISE)
		xpLabel.Size = UDim2.new(0.84, 0, 0, 16)
		xpLabel.Position = UDim2.new(0.08, 0, 1, -38 - TOUCH_RAISE)
		toastFrame.Size = UDim2.new(0, 440, 0, 84)
		toastFrame.Position = UDim2.new(0.5, -220, 0, 238)
		bannerFrame.Size = UDim2.new(0.86, 0, 0, 96)
		bannerFrame.Position = UDim2.new(0.5, 0, 0, 150)
		bannerCap.MaxSize = Vector2.new(620, 96)
		for _, entry in ipairs(panelCaps) do
			entry.cap.MinSize = Vector2.new(290, 300)
			entry.cap.MaxSize = entry.max
		end
	end
end
layoutFn = applyLayout
applyLayout()

---------------------------------------------------------------- fx: particles + popups
local popups = {}
local function popup(pos, text, color, big)
	if not settings.popups then return end
	while #popups >= 24 do
		local old = table.remove(popups, 1)
		if old and old.Parent then old:Destroy() end
	end
	local anchor = Instance.new("Part")
	anchor.Name = "PopupAnchor"
	anchor.Size = Vector3.new(0.4, 0.4, 0.4)
	anchor.CFrame = CFrame.new(pos)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Parent = Workspace
	local gui2 = Instance.new("BillboardGui")
	gui2.Size = UDim2.new(0, big and 170 or 120, 0, big and 44 or 32)
	gui2.AlwaysOnTop = true
	gui2.MaxDistance = 45 -- declutter
	gui2.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextSize = big and 34 or 24
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = color
	label.Parent = gui2
	local st = Instance.new("UIStroke")
	st.Thickness = 2
	st.Color = Color3.fromRGB(12, 22, 34)
	st.Transparency = 0.3
	st.Parent = label
	table.insert(popups, anchor)
	task.spawn(function()
		local start = os.clock()
		while os.clock() - start < 0.95 and anchor.Parent do
			local t = (os.clock() - start) / 0.95
			anchor.CFrame = CFrame.new(pos + Vector3.new(0, t * 3.2, 0))
			label.TextTransparency = t * t
			task.wait(0.03)
		end
		anchor:Destroy()
	end)
end
local function burst(pos, color, count, speed, confetti)
	if not settings.particles or settings.reducedFlash then return end -- W3
	if settings.reducedMotion then count = math.min(count or 0, 8); speed = (speed or 10) * 0.5 end -- R8
	local anchor = Instance.new("Part")
	anchor.Name = "FxAnchor"
	anchor.Size = Vector3.new(0.4, 0.4, 0.4)
	anchor.CFrame = CFrame.new(pos)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Parent = Workspace
	local att = Instance.new("Attachment")
	att.Parent = anchor
	local pe = Instance.new("ParticleEmitter")
	if confetti then
		pe.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 90)),
			ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 215, 90)),
			ColorSequenceKeypoint.new(0.66, Color3.fromRGB(110, 220, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 130, 255)),
		})
	else
		pe.Color = ColorSequence.new(color)
	end
	pe.Size = NumberSequence.new(confetti and 0.42 or 0.5)
	pe.Lifetime = NumberRange.new(0.45, confetti and 1.15 or 0.8)
	pe.Rate = 0
	pe.Speed = NumberRange.new(speed * 0.6, speed)
	pe.SpreadAngle = Vector2.new(70, 70)
	pe.Acceleration = Vector3.new(0, confetti and -16 or -22, 0)
	pe.Parent = att
	pe:Emit(count)
	task.delay(1.7, function() anchor:Destroy() end)
end
local function playerPos()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root and (root.Position + Vector3.new(0, 3, 0)) or Vector3.new(0, 4, 0)
end
local function handleFx(msg)
	local pos = Vector3.new(tonumber(msg.x) or 0, tonumber(msg.y) or 0, tonumber(msg.z) or 0)
	local amount = tonumber(msg.amount) or 0
	if msg.fx == "sell" then
		SND.play("success", "sell")
		burst(pos, GOLD, 18, 11, false)
		if amount > 0 then popup(pos, "+" .. fmt(amount), GOLD, amount >= 400) end
	elseif msg.fx == "golden" then
		SND.play("success", "golden")
		burst(pos, GOLD, 42, 15, true)
		if amount > 0 then popup(pos, "+" .. fmt(amount), Color3.fromRGB(235, 195, 86), true) end
	elseif msg.fx == "complete" then
		burst(pos, Color3.fromRGB(130, 255, 170), 26, 12, true)
		if amount > 0 then popup(pos, "+" .. fmt(amount), Color3.fromRGB(160, 255, 190), false) end
	elseif msg.fx == "levelup" then
		SND.play("success", "levelup")
		burst(pos, SKY, 36, 14, true)
		if amount > 0 then popup(pos, "+" .. fmt(amount), SKY, true) end
	else -- work
		burst(pos, Color3.fromRGB(216, 178, 116), 13, 9, false)
		if amount > 0 then popup(pos, "+" .. fmt(amount), Color3.fromRGB(255, 232, 190), false) end
	end
end

---------------------------------------------------------------- chop state (from server fx/state)
local lastWorkAt = -10

---------------------------------------------------------------- swing + slice verb UI
local chopButton = Instance.new("TextButton")
chopButton.Name = "ChopButton"
chopButton.Size = UDim2.new(0, 168, 0, 80)
chopButton.Position = UDim2.new(1, -192, 1, -216 - TOUCH_RAISE)
chopButton.BackgroundColor3 = Color3.fromRGB(196, 118, 28)
chopButton.Text = "CHOP!\n(Left Mouse)"
chopButton.TextSize = 30
chopButton.Font = Enum.Font.GothamBold
chopButton.TextColor3 = Color3.fromRGB(255, 255, 255)
chopButton.AutoButtonColor = true
chopButton.ZIndex = 8
chopButton.Parent = gui
rounded(chopButton, 18)
stroke(chopButton, Color3.fromRGB(255, 255, 255), 1.6)
-- swing meter: needle sweeps, gold centre = notch crit
local swingFrame = panel(gui, "SwingMeter", UDim2.new(0.92, 0, 0, 62), UDim2.new(0.5, 0, 1, -292 - TOUCH_RAISE), NAVY, 0.08)
swingFrame.AnchorPoint = Vector2.new(0.5, 0)
local swingCap = Instance.new("UISizeConstraint")
swingCap.MaxSize = Vector2.new(440, 62)
swingCap.Parent = swingFrame
local swingStroke = stroke(swingFrame, GOLD, 1.6)
swingFrame.ZIndex = 8
settings._swingTitle = makeLabel(swingFrame, "SwingTitle", UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 3),
	"LEFT MOUSE to swing at the notch - gold centre = CRIT", 14,
	Color3.fromRGB(255, 232, 165), Enum.TextXAlignment.Center)
settings._swingTitle.ZIndex = 9
local swingTrack = panel(swingFrame, "SwingTrack", UDim2.new(1, -24, 0, 20), UDim2.new(0, 12, 0, 30),
	Color3.fromRGB(58, 72, 52), 0)
swingTrack.ZIndex = 9
local goodZone = panel(swingTrack, "GoodZone", UDim2.new(0.34, 0, 1, 0), UDim2.new(0.33, 0, 0, 0),
	Color3.fromRGB(120, 205, 90), 0.3)
goodZone.ZIndex = 9
local critZone = panel(swingTrack, "CritZone", UDim2.new(0.14, 0, 1, 0), UDim2.new(0.43, 0, 0, 0),
	Color3.fromRGB(255, 215, 90), 0.05)
critZone.ZIndex = 9
local swingNeedle = panel(swingTrack, "SwingNeedle", UDim2.new(0, 7, 1, 8), UDim2.new(0, -3, 0, -4),
	Color3.fromRGB(255, 255, 255), 0)
swingNeedle.ZIndex = 10
stroke(swingNeedle, Color3.fromRGB(20, 30, 20), 1.2)
local swingPhase = 0 -- 0..1 ping-pong phase, accumulated (no jumps)
local swingNeedleNow = 0
local function swingNeedlePos() return swingNeedleNow end
task.spawn(function()
	local lastTick = os.clock()
	while true do
		local nowTick = os.clock()
		local dt = math.min(nowTick - lastTick, 0.1)
		lastTick = nowTick
		-- W2 escalation: streak x3+ speeds the needle (1.7s -> 1.22s floor)
		local streak = (lastState and lastState.swingStreak) or 0
		local period = math.max(1.22, 1.7 - math.max(0, streak - 2) * 0.09)
		swingPhase = (swingPhase + dt / period) % 1
		swingNeedleNow = swingPhase <= 0.5 and swingPhase * 2 or 2 - swingPhase * 2
		local np = swingNeedleNow
		swingNeedle.Position = UDim2.new(np, -3, 0, -4)
		local zone = math.abs(np - 0.5) <= 0.07 and "crit"
			or math.abs(np - 0.5) <= 0.17 and "clean" or "wait"
		if settings._swingZone ~= zone then
			settings._swingZone = zone
			local streakNow = (lastState and lastState.swingStreak) or 0
			local streakTag = streakNow >= 3 and ("  ·  STREAK x" .. streakNow .. " - needle faster!") or ""
			settings._swingTitle.Text = (zone == "crit" and "CRIT ZONE - SWING NOW!"
				or zone == "clean" and "Clean zone - good swing"
				or "LEFT MOUSE to swing at the notch - gold centre = CRIT") .. streakTag
			settings._swingTitle.TextColor3 = zone == "crit" and Color3.fromRGB(255, 215, 90)
				or zone == "clean" and Color3.fromRGB(150, 240, 160)
				or Color3.fromRGB(255, 232, 165)
		end
		-- meter only matters near trees / while working; dim otherwise
		local streakPulse = (lastState and lastState.swingStreak) or 0
		critZone.BackgroundTransparency = (streakPulse >= 3 and not settings.reducedMotion)
			and (0.05 + math.abs(math.sin(nowTick * 6)) * 0.35) or 0.05 -- R8 reduced motion
		local nearWork = (lastState and (lastState.working or lastState.nearTree)) or (os.clock() - lastWorkAt < 2.5)
		swingFrame.Visible = nearWork == true
		task.wait(0.03)
	end
end)
local sliceFrameRef = nil
local lastSwingSentAt = 0
local function pressSwing()
	if settings._drive and settings._drive.driving then return end -- R5: no swinging from the cab
	if shop.Visible or questsPanel.Visible or settingsPanel.Visible or rewardsPanel.Visible or jobsPanel.Visible then return end
	-- DEEP-H: dialogue / worker cards / HOW-TO were not guarded -- LMB
	-- swung the axe behind them (panel-background clicks are unprocessed).
	for _, d in ipairs(player:WaitForChild("PlayerGui"):GetDescendants()) do
		if d.Visible and (d.Name == "WorkBDialogue" or d.Name == "WorkBWorkerPanel"
			or d.Name == "DeepHowToCard") then return end
	end
	if os.clock() - lastSwingSentAt < 0.42 then return end
	lastSwingSentAt = os.clock()
	lastWorkAt = os.clock()
	local needleAt = swingNeedlePos()
	SND.play("verb", math.abs(needleAt - 0.5) <= 0.07 and "crit"
		or math.abs(needleAt - 0.5) <= 0.17 and "clean" or "swing")
	if swingStroke then
		swingStroke.Color = math.abs(needleAt - 0.5) <= 0.07 and Color3.fromRGB(255, 215, 90)
			or math.abs(needleAt - 0.5) <= 0.17 and Color3.fromRGB(140, 255, 160)
			or Color3.fromRGB(255, 120, 90)
		task.delay(0.35, function() if swingStroke then swingStroke.Color = GOLD end end)
	end
	actionRemote:FireServer("swing", needleAt)
end
chopButton.MouseButton1Click:Connect(pressSwing) -- mobile tap
-- Bobby standard: hitting = Left Mouse. E is only for hold prompts (gates).
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if sliceFrameRef and sliceFrameRef.Visible then return end -- slicing drag owns LMB there
		pressSwing()
	end
end)

-- sawmill slice drag: appears near the mill with logs; drag the log handle
-- through the blade zone, straighter + fuller drag = bigger sell bonus
local sliceFrame = panel(gui, "SlicePanel", UDim2.new(0.92, 0, 0, 92), UDim2.new(0.5, 0, 1, -386 - TOUCH_RAISE), NAVY, 0.05)
sliceFrame.AnchorPoint = Vector2.new(0.5, 0)
local sliceCap = Instance.new("UISizeConstraint")
sliceCap.MaxSize = Vector2.new(480, 92)
sliceCap.Parent = sliceFrame
stroke(sliceFrame, Color3.fromRGB(255, 190, 90), 1.8)
sliceFrame.Visible = false
sliceFrame.ZIndex = 9
sliceFrameRef = sliceFrame
local sliceTitle = makeLabel(sliceFrame, "SliceTitle", UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 0, 4),
	"SAWMILL SLICE - drag the log through the blade for a sell bonus!", 15,
	Color3.fromRGB(255, 232, 180), Enum.TextXAlignment.Center)
sliceTitle.ZIndex = 10
settings._sliceTitle = sliceTitle -- R5 dynamic cap text in refresh

---------------------------------------------------------------- drive HUD (round 5 log truck)
-- One table (client local budget). Server owns movement + gate bounds;
-- this streams WASD/arrows + Space brake and touch pedals at ~7/sec.
local DRIVE = { driving = false, riding = false, speed = 0, keys = {}, touch = {}, acc = 1,
	lastKey = nil, exitRequested = false }
do
	local rootFrame = panel(gui, "DriveRoot", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), NAVY, 1)
	rootFrame.Visible = false
	rootFrame.ZIndex = 7
	DRIVE.root = rootFrame
	local drivePanel = panel(rootFrame, "DrivePanel", UDim2.new(0, 460, 0, 52), UDim2.new(0.5, -230, 0, 12), NAVY, 0.08)
	drivePanel.ZIndex = 7
	stroke(drivePanel, GOLD, 1.4)
	DRIVE.speedLabel = makeLabel(drivePanel, "DriveSpeed", UDim2.new(0, 104, 1, 0), UDim2.new(0, 8, 0, 0),
		"0 mph", 20, GOLD, Enum.TextXAlignment.Center)
	DRIVE.speedLabel.ZIndex = 8
	local driveHint = makeLabel(drivePanel, "DriveHint", UDim2.new(0, 238, 1, 0), UDim2.new(0, 112, 0, 0),
		"Log truck is parked decoration\nSell logs on foot at the mill pad", 13,
		Color3.fromRGB(235, 244, 230), Enum.TextXAlignment.Center)
	driveHint.ZIndex = 8
	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "DriveExitBtn"
	exitBtn.Size = UDim2.new(0, 96, 0, 40)
	exitBtn.Position = UDim2.new(1, -104, 0, 6)
	exitBtn.BackgroundColor3 = Color3.fromRGB(190, 65, 60)
	exitBtn.Text = "EXIT"
	exitBtn.TextSize = 18
	exitBtn.Font = Enum.Font.GothamBold
	exitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	exitBtn.ZIndex = 8
	exitBtn.Parent = drivePanel
	rounded(exitBtn, 10)
	exitBtn.MouseButton1Click:Connect(function() DRIVE.exitRequested = true end)
	local function pedal(name, text, size, pos, color, flag)
		local b = Instance.new("TextButton")
		b.Name = name
		b.Size = size
		b.Position = pos
		b.BackgroundColor3 = color
		b.BackgroundTransparency = 0.18
		b.Text = text
		b.TextSize = 20
		b.Font = Enum.Font.GothamBold
		b.TextColor3 = Color3.fromRGB(255, 255, 255)
		b.ZIndex = 8
		b.Parent = rootFrame
		rounded(b, 16)
		stroke(b, Color3.fromRGB(255, 255, 255), 1.2)
		b.MouseButton1Down:Connect(function() DRIVE.touch[flag] = true end)
		if b.MouseButton1Up then b.MouseButton1Up:Connect(function() DRIVE.touch[flag] = false end) end
		if b.MouseLeave then b.MouseLeave:Connect(function() DRIVE.touch[flag] = false end) end
		return b
	end
	pedal("DriveLeftBtn", "PARKED", UDim2.new(0, 84, 0, 84), UDim2.new(0, 16, 1, -196), NAVY2, "left")
	pedal("DriveRightBtn", "PARKED", UDim2.new(0, 84, 0, 84), UDim2.new(0, 112, 1, -196), NAVY2, "right")
	pedal("DriveGasBtn", "PARKED", UDim2.new(0, 104, 0, 84), UDim2.new(1, -228, 1, -196), Color3.fromRGB(46, 165, 95), "gas")
	pedal("DriveBrakeBtn", "PARKED", UDim2.new(0, 104, 0, 84), UDim2.new(1, -116, 1, -196), Color3.fromRGB(196, 118, 28), "brakeRev")
end
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode then DRIVE.keys[input.KeyCode] = true end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode then DRIVE.keys[input.KeyCode] = false end
end)
pcall(function()
	if UserInputService.WindowFocusReleased then
		UserInputService.WindowFocusReleased:Connect(function()
			DRIVE.keys, DRIVE.touch = {}, {} -- never drive on stuck keys
		end)
	end
end)
function DRIVE.update(dt)
	-- Jan 1 (Bobby): truck is parked decoration -- drive HUD hard off,
	-- never stream DriveInput; chop button always stays available.
	DRIVE.driving, DRIVE.riding, DRIVE.speed = false, false, 0
	if DRIVE.root then DRIVE.root.Visible = false end
	chopButton.Visible = true
	do return end
	if DRIVE.riding and not DRIVE.driving then -- passenger: EXIT only
		if DRIVE.exitRequested then
			DRIVE.exitRequested = false
			driveRemote:FireServer(0, 0, "exit", false)
		end
		return
	end
	if not DRIVE.driving then
		DRIVE.acc = 1
		DRIVE.lastKey = nil
		return
	end
	if DRIVE.speedLabel then
		local txt = math.floor((DRIVE.speed or 0) * 0.68 + 0.5) .. " mph"
		if DRIVE.speedLabel.Text ~= txt then DRIVE.speedLabel.Text = txt end
	end
	if DRIVE.exitRequested then
		DRIVE.exitRequested = false
		driveRemote:FireServer(0, 0, "exit", false)
		return
	end
	local function keyDown(...)
		for _, k in ipairs({ ... }) do if DRIVE.keys[k] then return true end end
		return false
	end
	local throttle, steer, brake = 0, 0, false
	if keyDown(Enum.KeyCode.W, Enum.KeyCode.Up) or DRIVE.touch.gas then throttle = 1 end
	if keyDown(Enum.KeyCode.S, Enum.KeyCode.Down) or DRIVE.touch.brakeRev then throttle = -1 end
	if keyDown(Enum.KeyCode.D, Enum.KeyCode.Right) or DRIVE.touch.right then steer = 1 end
	if keyDown(Enum.KeyCode.A, Enum.KeyCode.Left) or DRIVE.touch.left then steer = -1 end
	if keyDown(Enum.KeyCode.Space) then brake = true end
	DRIVE.acc = DRIVE.acc + (dt or 0.016)
	local key = throttle .. "/" .. steer .. "/" .. tostring(brake)
	if key ~= DRIVE.lastKey or DRIVE.acc >= 0.15 then
		DRIVE.lastKey = key
		DRIVE.acc = 0
		driveRemote:FireServer(throttle, steer, "", brake)
	end
end
pcall(function()
	local RunService = game:GetService("RunService")
	RunService.Heartbeat:Connect(function(dt) DRIVE.update(dt) end)
end)
settings._drive = DRIVE -- refresh() below feeds vehicle state in

local sliceTrack = panel(sliceFrame, "SliceTrack", UDim2.new(1, -36, 0, 34), UDim2.new(0, 18, 0, 40),
	Color3.fromRGB(120, 86, 52), 0)
sliceTrack.ZIndex = 10
local bladeZone = panel(sliceTrack, "BladeZone", UDim2.new(0.1, 0, 1, 6), UDim2.new(0.45, 0, 0, -3),
	Color3.fromRGB(220, 228, 240), 0.25)
bladeZone.ZIndex = 10
makeLabel(bladeZone, "BladeLabel", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), "|||", 16,
	Color3.fromRGB(60, 66, 80), Enum.TextXAlignment.Center).ZIndex = 11
local sliceHandle = Instance.new("TextButton")
sliceHandle.Name = "SliceHandle"
sliceHandle.Size = UDim2.new(0, 74, 0, 30)
sliceHandle.Position = UDim2.new(0, 2, 0, 2)
sliceHandle.BackgroundColor3 = Color3.fromRGB(178, 132, 84)
sliceHandle.Text = "LOG >>"
sliceHandle.TextSize = 15
sliceHandle.Font = Enum.Font.GothamBold
sliceHandle.TextColor3 = Color3.fromRGB(255, 244, 220)
sliceHandle.AutoButtonColor = false
sliceHandle.ZIndex = 11
sliceHandle.Parent = sliceTrack
rounded(sliceHandle, 12)
stroke(sliceHandle, WOOD_DARK_CLIENT, 1.4)
for i = 1, 3 do -- wood-grain stripes on the log handle
	local grain = panel(sliceHandle, "SliceGrain", UDim2.new(1, -14, 0, 3),
		UDim2.new(0, 7, 0, 5 + i * 6), Color3.fromRGB(140, 98, 58), 0.35)
	grain.ZIndex = 12
end
local slicing, sliceStartX, sliceMaxFrac, sliceWobble, sliceLastY = false, 0, 0, 0, 0
local sliceWasInBlade, sliceLastDustAt = false, 0
local function sliceFracFromX(x)
	local absPos = sliceTrack.AbsolutePosition
	local absSize = sliceTrack.AbsoluteSize
	if not absPos or not absSize or absSize.X <= 0 then return 0 end
	return math.clamp((x - absPos.X) / absSize.X, 0, 1)
end
sliceHandle.MouseButton1Down:Connect(function(x, y)
	SND.play("verb", "sliceStart")
	slicing = true
	sliceStartX = x or 0
	sliceMaxFrac = 0
	sliceWobble = 0
	sliceLastY = y or 0
	sliceWasInBlade = false
end)
if UserInputService.InputChanged then
	UserInputService.InputChanged:Connect(function(input)
		if not slicing then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local pos = input.Position
		if not pos then return end
		local frac = sliceFracFromX(pos.X)
		sliceMaxFrac = math.max(sliceMaxFrac, frac)
		local inBlade = frac >= 0.43 and frac <= 0.57
		sliceHandle.BackgroundColor3 = inBlade
			and Color3.fromRGB(255, 205, 80) or Color3.fromRGB(178, 132, 84)
		bladeZone.BackgroundTransparency = inBlade and 0.02 or 0.25
		-- W2 slice feel: sawdust puffs while the log crosses the blade
		if inBlade and (not sliceWasInBlade or os.clock() - sliceLastDustAt > 0.18) then
			sliceLastDustAt = os.clock()
			burst(playerPos(), Color3.fromRGB(232, 204, 150), 7, 7, false)
		end
		sliceWasInBlade = inBlade
		local estQ = math.clamp(sliceMaxFrac * 1.05 - sliceWobble / 900, 0, 1)
		local millCapPct = 20 + 3 * ((lastState and lastState.upgrades and lastState.upgrades.mill) or 0)
		sliceTitle.Text = string.format("Slicing... %.1f%% through - bonus about +%.1f%%",
			sliceMaxFrac * 100, estQ * millCapPct)
		sliceWobble = sliceWobble + math.abs(pos.Y - sliceLastY)
		sliceLastY = pos.Y
		sliceHandle.Position = UDim2.new(frac, -37, 0, 2)
	end)
end
UserInputService.InputEnded:Connect(function(input)
	if not slicing then return end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1
		and input.UserInputType ~= Enum.UserInputType.Touch then return end
	slicing = false
	local quality = math.clamp(sliceMaxFrac * 1.05 - sliceWobble / 900, 0, 1)
	if sliceMaxFrac > 0.25 then
		actionRemote:FireServer("slice", quality)
		SND.play("verb", quality > 0.8 and "slicePerfect" or "slice")
		-- W2 tiered slice celebration: perfect = confetti + second wave
		burst(playerPos(), Color3.fromRGB(232, 204, 150), quality > 0.8 and 34 or 16, 10, quality > 0.8)
		if quality > 0.8 then
			task.delay(0.3, function() burst(playerPos(), GOLD, 24, 12, true) end)
		end
		local millCapPct = 20 + 3 * ((lastState and lastState.upgrades and lastState.upgrades.mill) or 0)
		sliceTitle.Text = string.format(quality > 0.8 and "PERFECT SLICE! +%.1f%% bonus - walk onto the pad to sell"
			or "Sliced! +%.1f%% bonus - walk onto the pad to sell", quality * millCapPct)
	else
		sliceTitle.Text = "Drag further through the blade to slice"
	end
	sliceHandle.Position = UDim2.new(0, 2, 0, 2)
	sliceHandle.BackgroundColor3 = Color3.fromRGB(178, 132, 84)
	bladeZone.BackgroundTransparency = 0.25
end)
-- W2 adversarial: death / panel-open / touch-cancel mid-slice cancels the
-- drag cleanly (no phantom slice fires on respawn or panel close).
local function cancelSlice()
	if not slicing then return end
	slicing = false
	sliceMaxFrac = 0
	sliceHandle.Position = UDim2.new(0, 2, 0, 2)
	sliceHandle.BackgroundColor3 = Color3.fromRGB(178, 132, 84)
	bladeZone.BackgroundTransparency = 0.25
	sliceTitle.Text = "Slice cancelled - drag the log through the blade"
end
pcall(function()
	if UserInputService.TouchEnded then
		UserInputService.TouchEnded:Connect(function()
			-- InputEnded handles the normal release; this is the cancel path
			if slicing and sliceMaxFrac <= 0.25 then cancelSlice() end
		end)
	end
end)
local function hookSliceDeath(character)
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if hum and hum.Died then hum.Died:Connect(cancelSlice) end
end
hookSliceDeath(player.Character)
player.CharacterAdded:Connect(hookSliceDeath)
player.CharacterRemoving:Connect(cancelSlice)
task.spawn(function()
	while true do
		task.wait(0.4)
		local show = false
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and lastState and (lastState.carry or 0) > 0 then
			local dx, dz = root.Position.X + 118, root.Position.Z
			show = (dx * dx + dz * dz) < 34 * 34
		end
		local modalOpen = shop.Visible or questsPanel.Visible or settingsPanel.Visible
			or rewardsPanel.Visible or jobsPanel.Visible -- TAKE A JOB too (was stacking)
		if slicing and modalOpen then cancelSlice() end
		sliceFrame.Visible = show and not modalOpen
		if show and not slicing then
			local millCapPct = 20 + 3 * ((lastState and lastState.upgrades and lastState.upgrades.mill) or 0)
			sliceTitle.Text = string.format("SAWMILL SLICE - drag the log through the blade for up to +%.1f%%!", millCapPct)
		end
	end
end)

---------------------------------------------------------------- objective marker
local marker = Instance.new("WedgePart")
marker.Name = "ObjectiveMarker"
marker.Size = Vector3.new(1.6, 2.6, 1.6)
marker.Color = GOLD
marker.Material = Enum.Material.Neon
marker.Anchored = true
marker.CanCollide = false
marker.CanQuery = false
marker.Transparency = 1
marker.Parent = Workspace
local markerRing = Instance.new("Part")
markerRing.Name = "ObjectiveRing"
markerRing.Shape = Enum.PartType.Cylinder
markerRing.Size = Vector3.new(0.12, 5.4, 5.4) -- sweepA thin outline disc, not a pad
markerRing.Color = GOLD
markerRing.Material = Enum.Material.Neon
markerRing.Anchored = true
markerRing.CanCollide = false
markerRing.CanQuery = false
markerRing.Transparency = 1
markerRing.Parent = Workspace
---------------------------------------------------------------- gates
local function unlockedSet(unlocked)
	local set = {}
	if type(unlocked) == "table" then
		for k, v in pairs(unlocked) do
			if type(k) == "number" then set[v] = true
			elseif v then set[k] = true end
		end
	end
	return set
end
local function applyGates(unlocked)
	local gates = Workspace:FindFirstChild("Gates")
	if not gates then return end
	unlocked = unlockedSet(unlocked)
	for _, def in ipairs(AREAS) do
		local gate = gates:FindFirstChild("Gate_" .. def.id)
		if gate then
			local isOpen = unlocked and unlocked[def.id]
			if isOpen then
				gate.CanCollide = false
				gate.CanQuery = false
				gate.Transparency = 1
				gate.Color = Color3.fromRGB(80, 255, 150)
			else
				gate.CanCollide = true
				gate.CanQuery = true
				gate.Transparency = 0.38
				gate.Color = Color3.fromRGB(235, 119, 86)
			end
			for _, child in ipairs(gate:GetChildren()) do
				if child:IsA("SurfaceGui") or child:IsA("BillboardGui") then
					child.Enabled = not isOpen -- LOCKED signs hide once unlocked
				end
			end
		end
	end
end

---------------------------------------------------------------- refresh
refresh = function(data)
	lastState = data
	-- Jan 1 (Bobby): truck decorative only -- drive HUD permanently off
	if settings._drive then settings._drive.driving = false; settings._drive.riding = false; settings._drive.speed = 0 end
	if settings._sliceTitle and type(data.upgrades) == "table" then settings._sliceTitle.Text = string.format("SAWMILL SLICE - drag the log through the blade for up to +%.1f%%!", 20 + 3 * (data.upgrades.mill or 0)) end
	coinsLabel.Text = fmt(data.coins)
	levelLabel.Text = tostring(data.level or 1)
	toolLabel.Text = (data.toolName or "Axe")
		.. ((data.prestige or 0) > 0 and ("  · Legend x" .. data.prestige) or "")
	local capacity = data.capacity or data.cap or 15
	local carry = data.carry or 0
	carryLabel.Text = "Logs " .. carry .. "/" .. capacity .. "  (worth " .. fmt(data.carryValue) .. ")"
	local carryFrac = capacity > 0 and math.clamp(carry / capacity, 0, 1) or 0
	carryFill.Size = UDim2.new(carryFrac, 0, 1, 0)
	carryFill.BackgroundColor3 = carryFrac >= 1 and Color3.fromRGB(255, 85, 85) or carryFrac >= 0.8 and Color3.fromRGB(235, 169, 84) or Color3.fromRGB(190, 150, 90) -- amber warns before full
	local xpNext = data.xpNext or data.xpNeed or 50
	local xpFrac = xpNext > 0 and math.clamp((data.xp or 0) / xpNext, 0, 1) or 0
	xpFill.Size = UDim2.new(xpFrac, 0, 1, 0)
	xpLabel.Text = "XP " .. fmt(data.xp) .. " / " .. fmt(xpNext)
		.. "   ·   Logs sold: " .. fmt(data.total)
		.. "   ·   Lifetime: " .. fmt(data.lifetime) .. " coins"

	-- combo meter
	local combo = data.combo or 0
	comboPanel.Visible = settings.combo and combo > 0
	if combo > 0 then
		comboLabel.Text = combo .. " TREE STREAK  x" .. string.format("%.2f", data.comboMult or 1)
		comboFill.Size = UDim2.new(math.clamp(data.comboFrac or 0, 0, 1), 0, 1, 0)
		comboFill.BackgroundColor3 = combo >= 25 and Color3.fromRGB(235, 119, 86)
			or (combo >= 10 and Color3.fromRGB(235, 169, 84) or Color3.fromRGB(255, 205, 110))
	end

	-- quest tracker + detail
	if type(data.quest) == "table" then
		questPanel.Visible = true
		questText.Text = data.quest.text or ""
		questProg.Text = fmt(data.quest.prog) .. "/" .. fmt(data.quest.goal)
			.. "  +" .. fmt(data.quest.reward)
		local frac = (data.quest.goal or 1) > 0 and math.clamp((data.quest.prog or 0) / data.quest.goal, 0, 1) or 0
		questFill.Size = UDim2.new(frac, 0, 1, 0)
		questFill.BackgroundColor3 = frac >= 0.8 and Color3.fromRGB(92, 220, 130) or GOLD
		questDetail.Text = "Quest " .. (data.quest.idx or 1) .. ": " .. (data.quest.text or "")
			.. "\nProgress " .. fmt(data.quest.prog) .. "/" .. fmt(data.quest.goal)
			.. "  ·  Reward " .. fmt(data.quest.reward) .. " coins"
	else
		questPanel.Visible = false
		questDetail.Text = "All quests complete - you are a true Lumber Legend!"
	end


	-- round 7 contracts/season/crew line + roster + invite popup state
	if settings._r6Line and type(data.r6) == "table" then
		local r = data.r6
		settings._crewed = r.partner ~= nil
		settings._r6Line.Text = "Daily contract " .. (r.dailyProg or 0) .. "/" .. (r.dailyGoal or 0)
			.. " (+" .. (r.dailyReward or 0) .. (r.dailyDone and ", done" or "") .. ")"
			.. "\nWeekly contract " .. (r.weeklyProg or 0) .. "/" .. (r.weeklyGoal or 0)
			.. " (+" .. (r.weeklyReward or 0) .. (r.weeklyDone and ", done" or "") .. ")"
			.. "\n" .. (r.seasonalName or "Season") .. ": "
			.. (r.seasonalEnabled and ((r.seasonalPoints or 0) .. " points") or "season OFF")
			.. (r.seasonalDecorEnabled and " · festival decor ON" or "")
			.. "\nCrew: " .. (r.partner and ("with " .. r.partner .. " (cap " .. (r.crewCap or 2) .. ")")
				or r.inviteFrom and ("invite from " .. r.inviteFrom
					.. " (" .. (r.inviteExpiresIn or 0) .. "s) - ACCEPT or DECLINE")
				or r.outgoingTo and ("invite sent to " .. r.outgoingTo
					.. " (" .. (r.outgoingExpiresIn or 0) .. "s)")
				or r.coopEnabled and "not crewed - pick a player below" or "co-op alpha OFF")
		if settings._crewRow then
			settings._crewRow.button.Text = r.partner and "LEAVE CREW"
				or r.outgoingTo and "INVITE SENT" or "PICK BELOW"
			settings._crewRow.button.BackgroundColor3 = r.partner
				and Color3.fromRGB(150, 70, 62) or Color3.fromRGB(95, 95, 105)
			settings._crewRow.descLbl.Text = r.partner
				and ("Crewed with " .. r.partner .. ": shared bonuses, equal split.")
				or "Pick a player below: shared rare bonuses, equal split."
		end
		-- roster picker rows (server-sorted, capped; junk-safe)
		if settings._rosterRows then
			local roster = type(r.roster) == "table" and r.roster or {}
			for i, row in ipairs(settings._rosterRows) do
				local entry = roster[i]
				if type(entry) == "table" and type(entry.name) == "string" then
					row.card.Visible = true
					settings._rosterNames[i] = entry.name
					row.nameLbl.Text = entry.name .. "  Lv" .. tostring(entry.level or 1)
					local status = entry.status or "available"
					row.descLbl.Text = status == "crewed" and "Already crewed (full)"
						or status == "invited" and "Invite pending…"
						or status == "busy" and "Has a pending invite"
						or status == "lowlevel" and "Level too low to crew"
						or "Available to crew"
					row.button.Text = status == "available" and "INVITE"
						or string.upper(status)
					row.button.BackgroundColor3 = status == "available" and not r.partner
						and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(95, 95, 105)
				else
					row.card.Visible = false
					settings._rosterNames[i] = nil
				end
			end
		end
		if settings._invitePopup then
			if r.inviteFrom and not r.partner then
				settings._invitePopup.Visible = true
				settings._inviteText.Text = r.inviteFrom .. " invited you to crew up!\n"
					.. "Shared rare bonuses, equal split · expires in "
					.. (r.inviteExpiresIn or 0) .. "s"
			else
				settings._invitePopup.Visible = false
			end
		end
	end
	objectiveLabel.Text = data.objective or ""
	if settings.promptKey and settings.promptKey ~= "E" then -- R8 remap display
		objectiveLabel.Text = objectiveLabel.Text:gsub("Hold E", "Hold " .. settings.promptKey)
	end
	if UserInputService.TouchEnabled then -- R7 first-5: no mouse on phones
		objectiveLabel.Text = objectiveLabel.Text
			:gsub("Left Mouse swing", "Tap CHOP"):gsub("Left Mouse", "CHOP button")
	end
	objectiveLabel.TextWrapped = true -- spawn-fix: was truncate/cut off
	local zoneNames = { pine = "Pine Forest", oak = "Oak Grove", redwood = "Redwood Ridge" }
	local bits = {}
	if data.bonusArea then
		table.insert(bits, "Bonus x2: " .. (zoneNames[data.bonusArea] or tostring(data.bonusArea)))
	end
	if data.eventActive == true then
		table.insert(bits, "GOLDEN GROVE +50% pay")
	end
	bonusLabel.Text = table.concat(bits, "   ")
	bonusLabel.Visible = bonusLabel.Text ~= "" -- workb empty-bar guard
	bonusLabel.TextColor3 = GOLD
	bonusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	refreshRewards(data)
	if jobsPanel.Visible then JOBS.refresh(data) end -- Crew D sig-gated

	-- shop cards
	for _, def in ipairs(UPGRADES) do
		local row = rows[def.id]
		local level = (data.upgrades and data.upgrades[def.id]) or 0
		local cost = upgradeCost(def, level)
		row.pipLbl.Text = "Lv " .. level .. "/" .. def.max .. "  " .. pips(level, def.max)
		if not cost then
			row.button.Text = "MAX"
			row.button.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
		else
			row.button.Text = fmt(cost) .. " coins"
			row.button.BackgroundColor3 = (data.coins or 0) >= cost
				and Color3.fromRGB(32, 132, 72) or Color3.fromRGB(125, 72, 62)
		end
	end
	for _, def in ipairs(AREAS) do
		local row = rows[def.id]
		if unlockedSet(data.unlocked)[def.id] then
			row.pipLbl.Text = "OPEN - walk through the gate!"
			row.button.Text = "Unlocked"
			row.button.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
		else
			row.pipLbl.Text = "LOCKED"
			row.button.Text = fmt(def.cost) .. " coins"
			row.button.BackgroundColor3 = (data.coins or 0) >= def.cost
				and Color3.fromRGB(196, 118, 28) or Color3.fromRGB(125, 72, 62)
		end
	end
	local helperLevel = data.helper or 0
	local hCost = data.helperCost or helperCostOf(helperLevel)
	helperRow.pipLbl.Text = helperLevel > 0 and ("Lv " .. helperLevel .. "/10  " .. pips(helperLevel, 10))
		or "Not hired yet - he chops while you chop"
	if not hCost then
		helperRow.button.Text = "MAX"
		helperRow.button.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
	else
		helperRow.button.Text = (helperLevel > 0 and "Upgrade " or "Hire ") .. fmt(hCost)
		helperRow.button.BackgroundColor3 = (data.coins or 0) >= hCost
			and Color3.fromRGB(32, 132, 72) or Color3.fromRGB(125, 72, 62)
	end
	prestigeRow.descLbl.Text = "Reset coins/upgrades/areas/level for +25% permanent log value forever. "
		.. "Keeps helper, quests, achievements, collection, rewards. Needs Lv " .. PRESTIGE_LEVEL
		.. " or " .. fmtFull(data.prestigeNeed or PRESTIGE_COINS)
		.. " earned since last prestige (you: " .. fmtFull(data.prestigeProgress or 0) .. ")"
	if prestigeArmedAt == 0 then
		local prestige = data.prestigeLevel or data.prestige or 0
		prestigeRow.pipLbl.Text = "Legend x" .. prestige .. " · log value x"
			.. string.format("%.2f", data.prestigeMult or 1)
		local eligible = (data.level or 1) >= PRESTIGE_LEVEL
			or (data.prestigeProgress or 0) >= (data.prestigeNeed or PRESTIGE_COINS)
		prestigeRow.button.Text = "PRESTIGE"
		prestigeRow.button.BackgroundColor3 = eligible
			and Color3.fromRGB(165, 80, 190) or Color3.fromRGB(95, 95, 105)
	end

	-- achievements + collection
	local earned = {}
	if type(data.achievements) == "table" then
		for _, id in ipairs(data.achievements) do earned[id] = true end
	end
	local achIds = { "first_fell", "fell_100", "fell_500", "fell_2000", "first_golden",
		"streak_15", "species_9", "redwood_25", "helper_3",
		"prestige_1", "lifetime_50k", "unlocks_2", "crit_25", "slice_10", "slice_50" } -- R8: slice_50 was missing client-side
	for i, name in ipairs(ACHIEVEMENT_NAMES) do
		local got = earned[achIds[i]] == true
		achievementLabels[i].Text = (got and "★ DONE  " or "○ LOCKED  ") .. name
		achievementLabels[i].TextColor3 = got and GOLD or Color3.fromRGB(160, 175, 190)
	end
	if settings._achHead then
		local achN = data.achievementCount or 0
		local bar = string.rep("█", math.floor(achN / #ACHIEVEMENT_NAMES * 10))
			.. string.rep("░", 10 - math.floor(achN / #ACHIEVEMENT_NAMES * 10))
		settings._achHead.Text = "— ACHIEVEMENTS " .. achN .. "/" .. #ACHIEVEMENT_NAMES .. "  " .. bar .. " —"
	end
	if settings._trophyLine and type(data.r8) == "table" then
		local r8 = data.r8
		settings._trophyLine.Text = "TROPHY WALL: " .. (r8.trophySpecies or 0) .. "/" .. (r8.trophySpeciesTotal or 9)
			.. " wood types · " .. (r8.trophyAch or 0) .. "/" .. (r8.trophyAchTotal or 15) .. " achievements"
			.. "\nGolden x" .. (r8.trophyGolden or 0) .. " · Redwood x" .. (r8.trophyRedwood or 0)
			.. " · Slices x" .. (r8.trophySlices or 0) .. " · " .. string.upper(r8.dayPhase or "golden")
	end
	local collection = type(data.collection) == "table" and data.collection or {}
	local ct = data.collectionTotal or 0
	-- W2 in-world collection reward: mounted wood discs appear on the mill
	-- front wall at 2/4/6/9 wood types. Client-local (your trophies).
	if settings._trophyCount ~= ct then
		settings._trophyCount = ct
		local folder = Workspace:FindFirstChild("ClientTrophies")
		if not folder then
			folder = Instance.new("Folder"); folder.Name = "ClientTrophies"; folder.Parent = Workspace
		end
		for _, child in ipairs(folder:GetChildren()) do child:Destroy() end
		local thresholds = { 2, 4, 6, 9 }
		local discCols = { Color3.fromRGB(196, 160, 104), Color3.fromRGB(150, 116, 78),
			Color3.fromRGB(112, 82, 54), Color3.fromRGB(235, 188, 80) }
		for i, need in ipairs(thresholds) do
			if ct >= need then
				local tx = -112.5 + i * 2.6
				local disc = Instance.new("Part")
				disc.Name = "TrophyDisc"; disc.Shape = Enum.PartType.Cylinder
				disc.Size = Vector3.new(0.35, 2.1, 2.1)
				disc.CFrame = CFrame.new(tx, 6.4, -15.85) * CFrame.Angles(0, 0, math.pi / 2)
				disc.Color = discCols[i]; disc.Material = Enum.Material.Wood
				disc.Anchored = true; disc.CanCollide = false; disc.CanQuery = false
				disc.Parent = folder
				local ring = Instance.new("Part")
				ring.Name = "TrophyRing"; ring.Shape = Enum.PartType.Cylinder
				ring.Size = Vector3.new(0.4, 1.25, 1.25)
				ring.CFrame = CFrame.new(tx, 6.4, -15.8) * CFrame.Angles(0, 0, math.pi / 2)
				ring.Color = Color3.fromRGB(226, 196, 146); ring.Material = Enum.Material.Wood
				ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
				ring.Parent = folder
			end
		end
	end
	-- R8 trophy mounts: every wood type (found = area colour, locked =
	-- grey silhouette) + one cup per achievement, inside the server
	-- trophy-wall frame on the mill front. Client-local only.
	local trophyKey8 = ct .. "/" .. (data.achievementCount or 0)
	if settings._trophyKey8 ~= trophyKey8 then
		settings._trophyKey8 = trophyKey8
		local folder = Workspace:FindFirstChild("ClientTrophies")
		if not folder then
			folder = Instance.new("Folder"); folder.Name = "ClientTrophies"; folder.Parent = Workspace
		end
		for _, child in ipairs(folder:GetChildren()) do
			if string.sub(child.Name, 1, 7) == "R8Mount" then child:Destroy() end
		end
		local function mount(name, size, pos, color, shape, transp, rotZ)
			local p = Instance.new("Part")
			p.Name = name; p.Size = size
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, rotZ or 0)
			p.Color = color; p.Material = Enum.Material.Wood
			if shape then p.Shape = shape end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false; p.Transparency = transp or 0
			p.Parent = folder
			return p
		end
		for i, sp in ipairs(SPECIES) do
			local mx = -112.2 + (i - 1) * 1.32
			local found = (collection[sp[1]] or 0) > 0
			local colr = found and RARITY_COLORS[sp[2]] or Color3.fromRGB(90, 100, 112)
			mount("R8MountDisc", Vector3.new(0.32, 1.15, 1.15),
				Vector3.new(mx, 5.0, -15.85), colr, Enum.PartType.Cylinder,
				found and 0 or 0.45, math.pi / 2)
			mount("R8MountRing", Vector3.new(0.36, 0.68, 0.68),
				Vector3.new(mx, 5.0, -15.8), Color3.fromRGB(226, 196, 146),
				Enum.PartType.Cylinder, found and 0 or 0.45, math.pi / 2)
		end
		for i = 1, math.min(data.achievementCount or 0, 15) do
			local mx = -112.2 + (i - 1) * 0.82
			mount("R8MountCup", Vector3.new(0.55, 0.6, 0.55),
				Vector3.new(mx, 7.55, -15.85), Color3.fromRGB(235, 190, 85), Enum.PartType.Ball)
			mount("R8MountCupStem", Vector3.new(0.2, 0.42, 0.2),
				Vector3.new(mx, 7.12, -15.85), Color3.fromRGB(196, 156, 84))
		end
	end
	collectionHead.Text = "— WOOD COLLECTION " .. ct .. "/9 —"
		.. (ct < 3 and "  (next goal: 3 types)" or ct < 6 and "  (next goal: 6 types)"
			or ct < 9 and "  (next goal: all 9!)" or "  COMPLETE!")
	for i, sp in ipairs(SPECIES) do
		local count = collection[sp[1]] or 0
		local tag = ({ Pine = "[PINE]", Oak = "[OAK] *", Redwood = "[REDWOOD] **" })[sp[2]] or ""
		if count > 0 then
			speciesLabels[i].Text = (settings.colorblindIcons and (tag .. " ") or "")
				.. sp[1] .. " (" .. sp[2] .. ")  x" .. count
			speciesLabels[i].TextColor3 = RARITY_COLORS[sp[2]]
		else
			speciesLabels[i].Text = "? ? ? " .. (settings.colorblindIcons and (tag .. " ") or "")
				.. "(" .. sp[2] .. ") - not found yet"
			speciesLabels[i].TextColor3 = Color3.fromRGB(140, 155, 170)
		end
	end
	if type(data.settings) == "table" then -- W3 persisted toggles restore + repaint
		for k, row in pairs(settingRows) do
			if type(data.settings[k]) == "boolean" and settings[k] ~= data.settings[k] then
				settings[k] = data.settings[k]
				row.button.Text = settings[k] and "ON" or "OFF"
				row.button.BackgroundColor3 = settings[k] and Color3.fromRGB(32, 132, 76) or Color3.fromRGB(110, 110, 120)
				if k == "bigText" and updateHudScale then updateHudScale() end
			end
		end
	end
	if type(data.settings) == "table" and type(data.settings.detail) == "string"
		and LOD.radius[data.settings.detail] ~= nil then
		settings.detail = data.settings.detail -- W4 persisted LOD detail
		LOD.paintRow(); LOD.acc = 1
	end
	if type(data.soundVolume) == "number" then settings.soundVolume = data.soundVolume end
	if type(data.soundMuted) == "boolean" then settings.soundMuted = data.soundMuted end

	if type(data.settings) == "table" then -- R8 enum restore + repaint
		local tv = data.settings.textScale
		if tv == "Normal" or tv == "Large" or tv == "XLarge" then
			if settings.textScale ~= tv then
				settings.textScale = tv
				if updateHudScale then updateHudScale() end
			end
			if settings._paintTextScale then settings._paintTextScale() end
		end
		local pv = data.settings.promptKey
		if pv == "E" or pv == "F" or pv == "G" then
			settings.promptKey = pv
			if settings._paintPromptKey then settings._paintPromptKey() end
		end
	end
	SND.paintRows()
	SND.refreshAmbient()
	applyGates(data.unlocked)
end

stateRemote.OnClientEvent:Connect(function(msg)
	if type(msg) ~= "table" then return end
	if msg.kind == "state" and type(msg.data) == "table" then
		refresh(msg.data)
	elseif msg.kind == "toast" and type(msg.text) == "string" then
		showToast(msg.text)
	elseif msg.kind == "banner" and type(msg.text) == "string" then
		SND.play("success", "banner")
		showBanner(msg.text, msg.sub)
		burst(playerPos(), GOLD, 30, 13, true)
	elseif msg.kind == "achievement" then
		SND.play("success", "achievement")
		burst(playerPos(), GOLD, 36, 14, true)
	elseif msg.kind == "levelup" then
		SND.play("success", "levelup")
		burst(playerPos(), SKY, 36, 14, true)
	elseif msg.kind == "fx" then
		handleFx(msg)
		if msg.fx == "work" or msg.fx == "golden" then lastWorkAt = os.clock() end
	end
end)

---------------------------------------------------------------- arm animation + marker/line
local curR = { x = 0, z = 0 }
local curL = { x = 0, z = 0 }
local curWaist = 0
local animCharacter = nil
local motors = {}
local function findMotors(character)
	motors = {}
	if not character then return end
	local upper = character:FindFirstChild("UpperTorso")
	local torso = character:FindFirstChild("Torso")
	local lower = character:FindFirstChild("LowerTorso")
	local hrp = character:FindFirstChild("HumanoidRootPart")
	motors.right = (upper and upper:FindFirstChild("RightShoulder"))
		or (torso and torso:FindFirstChild("Right Shoulder"))
	motors.left = (upper and upper:FindFirstChild("LeftShoulder"))
		or (torso and torso:FindFirstChild("Left Shoulder"))
	motors.waist = (lower and lower:FindFirstChild("Waist"))
		or (hrp and hrp:FindFirstChild("RootJoint"))
	motors.humanoid = character:FindFirstChildOfClass("Humanoid")
end
local function resetTransforms()
	for _, m in pairs(motors) do
		if m and m:IsA("Motor6D") then
			pcall(function() m.Transform = CFrame.new() end)
		end
	end
end
player.CharacterRemoving:Connect(function()
	resetTransforms()
	animCharacter = nil
	motors = {}
end)

RunService.Stepped:Connect(function(stepTime, stepDt)
	local dt = math.min(stepDt or stepTime or 0.016, 0.1)
	local t = os.clock()
	local character = player.Character
	if character ~= animCharacter then
		animCharacter = character
		findMotors(character)
		curR, curL, curWaist = { x = 0, z = 0 }, { x = 0, z = 0 }, 0
	end
	-- target arm poses (x = raise forward negative, z = sideways)
	local targetR = { x = math.sin(t * 1.6) * 0.07 - 0.18, z = 0.08 }
	local targetL = { x = math.sin(t * 1.6 + 1) * 0.07 - 0.1, z = -0.08 }
	local targetWaist = math.sin(t * 1.6) * 0.02
	local humanoid = motors.humanoid
	local walking = humanoid and humanoid.MoveDirection and humanoid.MoveDirection.Magnitude > 0.1
	if walking and (t - lastWorkAt >= 0.85) then
		local swing = math.sin(t * 9) * 0.34
		targetR.x = -0.3 + swing * 0.6 -- axe hand swings less
		targetL.x = -swing
		targetWaist = math.sin(t * 9) * 0.045
	end
	local data = lastState
	local working = (data and data.working) or (t - lastWorkAt < 0.85)
	if working then
		-- overhead chop cycle synced to the 0.85s auto-chop interval (manual swings share it):
		-- raise slow, strike fast, brief pause. Both arms drive the axe.
		local cycle = (t / 0.85) % 1
		local swing
		if cycle < 0.55 then
			local p = cycle / 0.55
			swing = -0.4 - p * p * 1.9
		elseif cycle < 0.74 then
			local p = (cycle - 0.55) / 0.19
			swing = -2.3 + p * p * 2.05
		else
			swing = -0.25 + math.sin((cycle - 0.74) / 0.26 * math.pi) * -0.12
		end
		targetR.x = swing
		targetR.z = 0.12
		targetL.x = swing * 0.82 - 0.12
		targetL.z = -0.28
		targetWaist = 0.05 + (swing + 0.25) * -0.055
	end
	local k = math.clamp(dt * 11, 0, 1)
	curR.x = curR.x + (targetR.x - curR.x) * k
	curR.z = curR.z + (targetR.z - curR.z) * k
	curL.x = curL.x + (targetL.x - curL.x) * k
	curL.z = curL.z + (targetL.z - curL.z) * k
	curWaist = curWaist + (targetWaist - curWaist) * k
	if motors.right then motors.right.Transform = CFrame.Angles(curR.x, 0, curR.z) end
	if motors.left then motors.left.Transform = CFrame.Angles(curL.x, 0, curL.z) end
	if motors.waist then motors.waist.Transform = CFrame.Angles(curWaist, 0, 0) end

	-- objective marker bob/spin
	if data and type(data.objectivePos) == "table" then
		local op = data.objectivePos
		local pos = Vector3.new(tonumber(op.x) or 0, tonumber(op.y) or 0, tonumber(op.z) or 0)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local dist = root and (root.Position - pos).Magnitude or 999
		local show = dist > 7
		marker.Transparency = show and 0.12 or 1
		markerRing.Transparency = show and 0.82 or 1 -- sweepA: faint ground cue only; floating marker carries the objective (solid neon disc read as stand-here pad)
		if show then
			marker.CFrame = CFrame.new(pos + Vector3.new(0, 4.6 + math.sin(t * 2.6) * 0.55, 0))
				* CFrame.Angles(math.pi, t * 1.8, 0)
			local rs = 5.4 + math.sin(t * 3.2) * 0.7
			markerRing.Size = Vector3.new(0.12, rs, rs)
			markerRing.CFrame = CFrame.new(pos + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		end
	else
		marker.Transparency = 1
		markerRing.Transparency = 1
	end

end)

task.spawn(function()
	for i = 1, 6 do
		task.wait(1)
		if lastState then applyGates(lastState.unlocked) end
	end
end)

-- server's first state push can fire before this client connects; ask again
task.spawn(function()
	actionRemote:FireServer("claimQuest")
	task.wait(2.5)
	if not lastState then actionRemote:FireServer("claimQuest") end
end)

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
-- compass pill, hold ring, glowing objective trail to the board,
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
		kind = "logging", symbol = "▲",
		accent = Color3.fromRGB(64, 200, 92),
		title = "Chop a pine, sell at the mill",
		hint = "Follow the green arrows - scroll in close for your axe",
		steps = 9, npc = "Old Man Cedar",
		dialogue = {
			{ "Old Man Cedar", "Morning. Follow the green arrows to a pine and swing with Left Mouse." },
			{ "Old Man Cedar", "Hit the gold centre of the notch for a crit. Carry logs to the SAWMILL pad to sell." },
			{ "Old Man Cedar", "CREW on the left rail hires a helper. Assign his forest focus as you unlock new woods." },
		},
		roles = { "pine", "oak", "redwood" },
		workers = {
			{ id = "helper", name = "Gus the Lumberjack", stars = 1, speed = 40, skill = 45, stamina = 50, cost = 5000, wage = 0, earn = 27, best = "pine" },
		},
	}
	local pgui = player:WaitForChild("PlayerGui")
	if pgui:FindFirstChild("RefBarGui") then return end
	local gui = Instance.new("ScreenGui")
	gui.Name = "RefBarGui"; gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false; gui.DisplayOrder = 40; gui.Parent = pgui
	-- responsive root: fixed-offset card/panel/dialogue scale down on
	-- phones and stay capped on ultrawide (720p = design size)
	local refRoot = Instance.new("Frame")
	refRoot.Name = "RefBarRoot"; refRoot.Size = UDim2.fromScale(1, 1)
	refRoot.BackgroundTransparency = 1; refRoot.BorderSizePixel = 0; refRoot.Parent = gui
	local refScale = Instance.new("UIScale"); refScale.Parent = refRoot
	local function fitRef()
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		local k = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.45, 1)
		refScale.Scale = k
		refRoot.Size = UDim2.fromScale(1 / k, 1 / k)
	end
	fitRef()
	task.spawn(function()
		local cam = workspace.CurrentCamera
		while not cam do task.wait(0.25); cam = workspace.CurrentCamera end
		fitRef(); cam:GetPropertyChangedSignal("ViewportSize"):Connect(fitRef)
	end)
	gui = refRoot
	local WHITE = Color3.fromRGB(255, 255, 255)
	local GOLD = Color3.fromRGB(235, 195, 85)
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
	stepPill.BackgroundColor3 = Color3.fromRGB(235, 175, 78)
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
	progPill.BackgroundColor3 = Color3.fromRGB(73, 204, 114)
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
	-- glowing trail to the board + marker beam
	local trailParts = {}
	for i = 1, 14 do
		local p = Instance.new("WedgePart")
		p.Name = "RefBarTrail"; p.Size = Vector3.new(2.3, 0.4, 3.0)
			p.Color = Color3.fromRGB(85, 235, 121); p.Material = Enum.Material.Neon -- green arrow trail
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		trailParts[i] = p
	end
	local beam = Instance.new("Part")
	beam.Name = "RefBarBeam"; beam.Shape = Enum.PartType.Cylinder
	beam.Size = Vector3.new(26, 2.6, 2.6); beam.Color = GOLD
	beam.Material = Enum.Material.Neon; beam.Transparency = 0.72
	beam.Anchored = true; beam.CanCollide = false; beam.CanQuery = false
	beam.CanTouch = false; beam.CastShadow = false
	local diamond = Instance.new("Part")
	diamond.Name = "RefBarMarker"; diamond.Size = Vector3.new(2.2, 2.2, 2.2)
	diamond.Color = Color3.fromRGB(235, 175, 78); diamond.Material = Enum.Material.Neon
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
	local GLOVE = Color3.fromRGB(235, 173, 85)
	local SLEEVE = Color3.fromRGB(85, 137, 235)
	-- right gloved hand + cuff + sleeve (bottom right, big like the ref)
	vmPart("VmSleeve", Vector3.new(0.62, 0.62, 1.5), SLEEVE, Enum.Material.Fabric, "Cyl", 1.55, -1.28, -1.15, 0, 1.15, 0)
	vmPart("VmCuff", Vector3.new(0.78, 0.78, 0.5), Color3.fromRGB(214, 129, 75), Enum.Material.Fabric, "Cyl", 1.28, -1.12, -1.72, 0, 1.15, 0)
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
		vmPart("VmBowl", Vector3.new(0.55, 1.25, 1.25), Color3.fromRGB(226, 89, 79), Enum.Material.Metal, "Cyl", -1.35, -1.3, -2.1, 0, 0, math.pi / 2)
		vmPart("VmSauce", Vector3.new(0.16, 1.05, 1.05), Color3.fromRGB(196, 52, 44), Enum.Material.SmoothPlastic, "Cyl", -1.35, -1.02, -2.1, 0, 0, math.pi / 2)
		vmPart("VmBasilLeaf", Vector3.new(0.4, 0.14, 0.55), Color3.fromRGB(64, 200, 92), Enum.Material.Grass, "Ball", -1.2, -0.9, -2.0, 0.4, 0.6, 0)
	elseif CFG.kind == "trash" then
		vmPart("VmBag", Vector3.new(1.15, 1.25, 1.15), Color3.fromRGB(38, 170, 100), Enum.Material.Fabric, "Ball", -1.35, -1.3, -2.1)
		vmPart("VmBagTie", Vector3.new(0.4, 0.45, 0.4), Color3.fromRGB(235, 203, 85), Enum.Material.Fabric, "Ball", -1.35, -0.62, -2.1)
		vmPart("VmBagCan", Vector3.new(0.5, 0.34, 0.34), Color3.fromRGB(210, 220, 228), Enum.Material.Metal, "Cyl", -1.05, -0.85, -1.95, 0, 0, 0.8)
	elseif CFG.kind == "logging" then
		for i = 0, 2 do
			vmPart("VmLog", Vector3.new(1.5, 0.42, 0.42), Color3.fromRGB(150, 96, 54), Enum.Material.Wood, "Cyl",
				-1.35, -1.45 + (i == 2 and 0.4 or 0), -2.1 + (i % 2) * 0.45, 0, 0.25, 0)
			vmPart("VmLogEnd", Vector3.new(0.1, 0.38, 0.38), Color3.fromRGB(240, 204, 150), Enum.Material.Wood, "Cyl",
				-0.62, -1.45 + (i == 2 and 0.4 or 0), -2.28 + (i % 2) * 0.45, 0, 0.25, 0)
		end
	elseif CFG.kind == "snow" then
		vmPart("VmBucket", Vector3.new(0.95, 0.95, 0.95), Color3.fromRGB(60, 183, 200), Enum.Material.Metal, "Cyl", -1.35, -1.25, -2.1, 0, 0, math.pi / 2)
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
		vmPart("VmGrabShaft", Vector3.new(0.14, 0.14, 1.9), Color3.fromRGB(82, 148, 235), Enum.Material.Metal, "Cyl", 1.0, -0.82, -3.35, 0, math.pi / 2, 0)
		vmPart("VmClawL", Vector3.new(0.13, 0.13, 0.85), Color3.fromRGB(235, 175, 78), Enum.Material.Metal, "Cyl", 0.82, -0.72, -4.55, 0, math.pi / 2 - 0.42, 0)
		vmPart("VmClawR", Vector3.new(0.13, 0.13, 0.85), Color3.fromRGB(235, 175, 78), Enum.Material.Metal, "Cyl", 1.18, -0.72, -4.55, 0, math.pi / 2 + 0.42, 0)
		vmPart("VmClawCupL", Vector3.new(0.34, 0.34, 0.34), Color3.fromRGB(255, 92, 72), Enum.Material.Rubber, "Ball", 0.66, -0.72, -4.9)
		vmPart("VmClawCupR", Vector3.new(0.34, 0.34, 0.34), Color3.fromRGB(255, 92, 72), Enum.Material.Rubber, "Ball", 1.34, -0.72, -4.9)
	elseif CFG.kind == "logging" then
		vmPart("VmAxeHandle", Vector3.new(0.17, 0.17, 1.9), Color3.fromRGB(186, 108, 54), Enum.Material.Wood, "Cyl", 1.02, -0.7, -3.3, -0.5, math.pi / 2, 0)
		vmPart("VmAxeHead", Vector3.new(0.85, 0.62, 0.2), Color3.fromRGB(190, 205, 218), Enum.Material.Metal, "Wedge", 0.78, -0.08, -4.05, 0, 0.4, -0.5)
		vmPart("VmAxeEdge", Vector3.new(0.5, 0.66, 0.1), WHITE, Enum.Material.Metal, nil, 0.52, -0.02, -4.18, 0, 0.4, -0.5)
	elseif CFG.kind == "snow" then
		vmPart("VmShovelShaft", Vector3.new(0.15, 0.15, 1.7), Color3.fromRGB(186, 108, 54), Enum.Material.Wood, "Cyl", 1.0, -0.8, -3.2, 0, math.pi / 2, 0)
		vmPart("VmShovelBlade", Vector3.new(1.05, 0.16, 1.15), Color3.fromRGB(235, 193, 78), Enum.Material.Metal, nil, 0.92, -0.72, -4.35, 0.35, 0, 0)
		vmPart("VmShovelLip", Vector3.new(1.05, 0.42, 0.14), Color3.fromRGB(235, 161, 78), Enum.Material.Metal, nil, 0.92, -0.55, -4.88, 0.35, 0, 0)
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
		-- REF wedge trail disabled: duplicate of the DeepUI chevron
		-- trail, and it always aimed at the board (back toward entry
		-- while chopping). DeepUI chevrons now follow objectivePos.
		local showTrail = false
		if false and hrp then
			local target = Vector3.new(-118, 4, 24) -- spawn (dead trail block)
			local dist = (Vector3.new(target.X, hrp.Position.Y, target.Z) - hrp.Position).Magnitude
			if dist > 9 and dist < 230 then
				showTrail = true
				local from = hrp.Position + Vector3.new(0, -2.4, 0)
				local to = Vector3.new(target.X, hrp.Position.Y - 2.4, target.Z)
				local dir = to - from
				local yaw = math.atan2(dir.X, dir.Z)
				for i, p in ipairs(trailParts) do
					local t = i / (#trailParts + 1)
					local pos = from + dir * t
					pos = Vector3.new(pos.X, pos.Y + 0.35
						+ math.sin(now * 5 - i * 0.85) * 0.22, pos.Z)
					p.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
						* CFrame.Angles(-math.pi / 2, 0, 0)
					local pulse = 0.85 + 0.3 * math.sin(now * 5 - i * 0.85)
					p.Size = Vector3.new(2.3 * pulse, 0.4, 3.0 * pulse)
					if p.Parent ~= Workspace then p.Parent = Workspace end
				end
				beam.CFrame = CFrame.new(target.X, 13, target.Z)
					* CFrame.Angles(0, 0, math.pi / 2)
				if beam.Parent ~= Workspace then beam.Parent = Workspace end
				diamond.CFrame = CFrame.new(target.X,
					9.5 + math.sin(now * 2.4) * 0.7, target.Z)
					* CFrame.Angles(now * 1.4, now * 1.9, 0)
				if diamond.Parent ~= Workspace then diamond.Parent = Workspace end
			end
		end
		if not showTrail then
			for _, p in ipairs(trailParts) do
				if p.Parent then p.Parent = nil end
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
		local b = Instance.new("TextButton")
		b.Text = text; b.Size = size; b.Position = pos
		b.BackgroundColor3 = bg; b.TextColor3 = WHITE
		b.Font = Enum.Font.GothamBlack; b.TextSize = textSize or 15
		b.TextStrokeTransparency = 0.45; b.AutoButtonColor = true
		b.BorderSizePixel = 0; b.Parent = parent
		corner(b, 13); stroke(b, WHITE, 2.5)
		pcall(function()
			local g = Instance.new("UIGradient")
			g.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.new(math.min(bg.R*1.35+0.08,1), math.min(bg.G*1.35+0.08,1), math.min(bg.B*1.35+0.08,1))),
				ColorSequenceKeypoint.new(1, Color3.new(bg.R*0.72, bg.G*0.72, bg.B*0.72)) })
			g.Rotation = 90; g.Parent = b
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
	local dlgNext = chunkyBtn(dlg, "NEXT", UDim2.new(0, 118, 0, 36),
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
		dlgNext.Text = dlgIdx >= #CFG.dialogue and "DONE" or "NEXT"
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
	label(wpanel, "WORKERS - hire & manage crew", UDim2.new(0, 360, 0, 40), UDim2.new(0, 20, 0, 28), 24, WHITE)
	local wClose = chunkyBtn(wpanel, "X", UDim2.new(0, 44, 0, 42), UDim2.new(1, -60, 0, 28),
		Color3.fromRGB(226, 89, 79), 19)
	wClose.Name = "WorkBWorkerClose"
	wClose.MouseButton1Click:Connect(function() wpanel.Visible = false end)
	local tabWorkers = chunkyBtn(wpanel, "WORKERS", UDim2.new(0, 150, 0, 40),
		UDim2.new(0, 20, 0, 76), Color3.fromRGB(46, 190, 96), 16)
	local tabRoles = chunkyBtn(wpanel, "ROLES", UDim2.new(0, 130, 0, 40),
		UDim2.new(0, 182, 0, 76), Color3.fromRGB(84, 110, 180), 16)
	local search = Instance.new("TextBox")
	search.Name = "WorkBWorkerSearch"; search.PlaceholderText = "Search crew..."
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
		for i = 1, 5 do s = s .. (i <= n and "\u{2605}" or "\u{2606}") end -- DEEP-I star glyphs (was ASCII)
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
	local fireArm = {} -- FIRE two-tap SURE? state (survives card rebuilds)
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
					earn = math.floor(pay20 * 3 * (1.9 ^ math.max(math.max(lv, 1) - 1, 0)) + 0.5) -- server: pay/20s x3, no wage, no best-role bonus
					wage = 0
				else
					local w = st.workers and st.workers[def.id]
					hired = w ~= nil and w.hired == true
					if hired then role = w.role or def.best end
				end
				local net = earn - wage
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
				statBar(cardF, "Speed", spd, 72, Color3.fromRGB(85, 192, 235))
				statBar(cardF, "Skill", skl, 96, Color3.fromRGB(235, 168, 85))
				statBar(cardF, "Stamina", stm, 120, Color3.fromRGB(96, 230, 140))
				label(cardF, string.format("No wage   Earns ~$%d/min%s",
					net, hired and "" or " once hired (Lv1)"),
					UDim2.new(0, 330, 0, 22), UDim2.new(0, 330, 0, 14), 14,
					Color3.fromRGB(210, 240, 220))
				local atMax = CFG.kind == "logging" and hired and not st.helperCost
				local hireBtn = chunkyBtn(cardF,
					atMax and "MAX LEVEL"
						or hired and (CFG.kind == "logging" and ("UPGRADE $" .. tostring(cost)) or "HIRED")
						or ("HIRE $" .. tostring(cost)),
					UDim2.new(0, 168, 0, 44), UDim2.new(1, -356, 0, 46),
					(atMax or (hired and CFG.kind ~= "logging")) and Color3.fromRGB(110, 118, 130)
						or Color3.fromRGB(46, 190, 96), 16)
				hireBtn.Name = "WorkBHire_" .. def.id
				hireBtn.MouseButton1Click:Connect(function()
					if atMax then return end -- Crew D: was "UPGRADE $5000" at max
					fireWorker("hire", def.id, role)
					task.wait(0.45); if wpanel.Visible then refreshWorkers() end
				end)
				local fireArmed = hired and fireArm.id == def.id and os.clock() < (fireArm.until_ or 0)
				local fireBtn = chunkyBtn(cardF, fireArmed and "SURE?" or (hired and "FIRE" or "NOT HIRED"), UDim2.new(0, 104, 0, 44),
					UDim2.new(1, -178, 0, 46),
					hired and Color3.fromRGB(226, 97, 81) or Color3.fromRGB(110, 118, 130), 16)
				fireBtn.Name = "WorkBFire_" .. def.id
				fireBtn.MouseButton1Click:Connect(function()
					if not hired then return end -- Crew D: no fire-before-hire toast
					if not (fireArm.id == def.id and os.clock() < (fireArm.until_ or 0)) then
						fireArm.id, fireArm.until_ = def.id, os.clock() + 4
						fireBtn.Text = "SURE?" -- two-tap confirm (PW lesson), no server fire yet
						return
					end
					fireArm.id = nil
					fireWorker("fire", def.id, role)
					task.wait(0.45); if wpanel.Visible then refreshWorkers() end
				end)
				-- Crew D: ASSIGN cycles only UNLOCKED forests (was: always
				-- tried locked Oak early-game, every click a refusal toast)
				local unlockedNow = {}
				if type(st.unlocked) == "table" then
					for k, v in pairs(st.unlocked) do
						if v == true then unlockedNow[k] = true elseif type(v) == "string" then unlockedNow[v] = true end
					end
				end
				local nextRole = nil
				do local idx = 1
					for i, r in ipairs(CFG.roles) do if r == role then idx = i end end
					for step = 1, #CFG.roles - 1 do
						local cand = CFG.roles[(idx + step - 1) % #CFG.roles + 1]
						if unlockedNow[cand] then nextRole = cand break end
					end
				end
				local assignBtn = chunkyBtn(cardF,
					hired and (nextRole and ("ASSIGN: " .. role .. " > " .. nextRole)
						or ("ASSIGN: " .. role .. " (unlock Oak)")) or "ASSIGN: hire first",
					UDim2.new(0, 232, 0, 44), UDim2.new(1, -356, 0, 98),
					hired and Color3.fromRGB(84, 140, 255) or Color3.fromRGB(110, 118, 130), 15)
				local leaveBtn = chunkyBtn(cardF, "LEAVE", UDim2.new(0, 104, 0, 44),
					UDim2.new(1, -116, 0, 98), Color3.fromRGB(96, 110, 140), 16)
				leaveBtn.Name = "WorkBLeave_" .. def.id
				leaveBtn.MouseButton1Click:Connect(function() wpanel.Visible = false end)
				assignBtn.Name = "WorkBAssign_" .. def.id
				assignBtn.MouseButton1Click:Connect(function()
					if not hired or not nextRole then return end -- hired-only; locked forests never fired into a refusal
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
		{ "CREW", Color3.fromRGB(46, 190, 96), function()
			-- one-modal: CREW never stacks over SHOP/QUESTS/etc
			shop.Visible = false; questsPanel.Visible = false; jobsPanel.Visible = false
			settingsPanel.Visible = false; rewardsPanel.Visible = false
			local pg = player:FindFirstChildOfClass("PlayerGui") -- Crew D one-modal
			if pg then for _, d in ipairs(pg:GetDescendants()) do
				if d.Name == "DeepHowToCard" or d.Name == "WorkBDialogue" then d.Visible = false end
			end end
			wpanel.Visible = not wpanel.Visible
			if wpanel.Visible then refreshWorkers() end
		end },
		{ "TALK", Color3.fromRGB(84, 140, 255), function()
			-- Crew D one-modal: dialogue never stacks over a panel
			shop.Visible = false; questsPanel.Visible = false; jobsPanel.Visible = false
			settingsPanel.Visible = false; rewardsPanel.Visible = false; wpanel.Visible = false
			local pg = player:FindFirstChildOfClass("PlayerGui")
			if pg then for _, d in ipairs(pg:GetDescendants()) do
				if d.Name == "DeepHowToCard" then d.Visible = false end
			end end
			dlgIdx = 1; dlgDone = false; dlgShow()
		end },
		{ "MAP", Color3.fromRGB(235, 175, 78), function()
			minimap.Visible = not minimap.Visible
		end },
		{ "GOAL", CFG.accent, function()
			card.Visible = not card.Visible
		end },
	}
	for i, def in ipairs(railDefs) do
		local b = chunkyBtn(rail, def[1], UDim2.new(0, 76, 0, 54),
			UDim2.new(0, 0, 0, (i - 1) * 64), def[2], 15)
		b.Name = "WorkBRail_" .. def[1]
		b.MouseButton1Click:Connect(def[3])
	end
	-- dialogue typewriter + minimap dots
	local mapT, wSig = 0, nil
	RunService.RenderStepped:Connect(function(dt)
		if dlg.Visible and not dlgDone then
			local line = CFG.dialogue[dlgIdx]
			if line and dlgShown < #line[2] then
				dlgShown = math.min(#line[2], dlgShown + (dt or 0.016) * 55)
				dlgText.Text = string.sub(line[2], 1, math.floor(dlgShown))
			end
		end
		-- PW lesson: worker rows rebuild when helper/coins change
		-- (fixed 0.45s post-click delay alone went stale on slow state)
		if wpanel.Visible and lastState then
			local sig = tostring(lastState.coins or 0) .. "|" .. tostring(lastState.helper or 0)
				.. "|" .. tostring(lastState.helperRole or "pine") .. "|" .. tostring(lastState.helperCost or "")
			if sig ~= wSig then wSig = sig; refreshWorkers() end
		end
		mapT += dt or 0.016
		if mapT > 0.15 then
			mapT = 0
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				-- minimap goal = objectivePos (nearest task) only
				local gx, gz = hrp.Position.X, hrp.Position.Z
				local op = lastState and lastState.objectivePos
				if type(op) == "table" and op.x and op.z then gx, gz = op.x, op.z end
				local dx = gx - hrp.Position.X
				local dz = gz - hrp.Position.Z
				local scale = 90 -- studs to minimap edge
				local mx = math.clamp(dx / scale, -1, 1) * 34
				local mz = math.clamp(dz / scale, -1, 1) * 28
				mapGoal.Position = UDim2.new(0.5, mx, 0.5, mz)
				progLabel.Text = math.floor(math.sqrt(dx * dx + dz * dz)) .. " studs"
			end
		end
	end)
	print("REFBAR client ready: objective card, minimap, dialogue, rail, crew panel, green trail")
end)()

-- DEEP-UI logging (2026-12-31): playful clear HOW-TO button + card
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
local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o end
local function stroke(o, col, th) local s = Instance.new("UIStroke"); s.Color = col; s.Thickness = th or 3; s.Parent = o end
local btn = Instance.new("TextButton"); btn.Name = "DeepHowToBtn"
btn.Size = UDim2.fromOffset(196, 56); btn.Position = UDim2.new(0, 18, 1, -76)
btn.BackgroundColor3 = Color3.fromRGB(44,170,96); btn.TextColor3 = Color3.fromRGB(255,255,255)
btn.Font = Enum.Font.GothamBlack; btn.TextSize = 20; btn.Text = "HOW TO PLAY"
btn.AutoButtonColor = true; btn.Parent = gui; corner(btn, 16); stroke(btn, Color3.fromRGB(24,34,52), 3)
local card = Instance.new("Frame"); card.Name = "DeepHowToCard"; card.Visible = false
card.Size = UDim2.new(0.94, 0, 0.86, 0); card.AnchorPoint = Vector2.new(0.5, 0.5) -- DEEP-F phone-fit (was fixed 460x330, overflowed 390px phones)
local cardCap = Instance.new("UISizeConstraint"); cardCap.MaxSize = Vector2.new(460, 330); cardCap.Parent = card
card.Position = UDim2.fromScale(0.5, 0.5); card.BackgroundColor3 = Color3.fromRGB(24,34,52)
card.Parent = gui; corner(card, 20); stroke(card, Color3.fromRGB(235, 188, 85), 4)
local head = Instance.new("TextLabel"); head.Size = UDim2.new(1, -24, 0, 52)
head.Position = UDim2.fromOffset(12, 10); head.BackgroundTransparency = 1
head.Font = Enum.Font.GothamBlack; head.TextSize = 26; head.TextColor3 = Color3.fromRGB(255,214,92)
head.Text = "LUMBERJACK - HOW TO PLAY"; head.Parent = card
local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 0, 196)
body.Position = UDim2.fromOffset(18, 66); body.BackgroundTransparency = 1
body.Font = Enum.Font.GothamBold; body.TextSize = 19; body.TextColor3 = Color3.fromRGB(245,240,228)
body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
body.TextYAlignment = Enum.TextYAlignment.Top
body.Text = table.concat({
    "1. SHOP (right): Axe Power 40 or Log Capacity 35 with starter coins, then follow the GREEN arrows to a pine and swing.",
    "2. CLICK Left Mouse when the needle hits the centre notch = CRIT. Sell logs at the mill pad.",
    "3. TAKE A JOB (right) tracks a Daily/Weekly contract. Unlock Oak, then Redwood, as you earn.",
    "4. Hold E to talk / use prompts.",
    "5. Gus the Lumberjack: check stars + stats, then",
    "    HIRE / ASSIGN / FIRE with the big clear buttons."
  }, "\n")
body.Parent = card
local close = Instance.new("TextButton"); close.Name = "DeepHowToClose"
close.Size = UDim2.fromOffset(190, 56); close.AnchorPoint = Vector2.new(0.5, 1)
close.Position = UDim2.new(0.5, 0, 1, -16); close.BackgroundColor3 = Color3.fromRGB(44,190,96)
close.TextColor3 = Color3.fromRGB(255,255,255); close.Font = Enum.Font.GothamBlack
close.TextSize = 22; close.Text = "GOT IT - GO!"; close.Parent = card
corner(close, 16); stroke(close, Color3.fromRGB(24,34,52), 3)
btn.Activated:Connect(function()
  -- Crew D one-modal: HOW-TO never stacks over a panel
  if not card.Visible then
    for _, d in ipairs(guiParent:GetDescendants()) do
      if d:IsA("Frame") and d.Visible and d ~= card then
        local n = string.lower(d.Name)
        if n:find("shop") or n:find("worker") or n:find("quest")
          or n:find("setting") or n:find("dialogue") or n:find("jobs")
          or n:find("reward") then d.Visible = false end
      end
    end
  end
  card.Visible = not card.Visible
end)
close.Activated:Connect(function() card.Visible = false end)
-- DEEP-F stuck-panel guard: Esc closes how-to + any open shop/worker/
-- quest/settings/dialogue/jobs panel (HUD cards are never matched).
do
  local UIS = game:GetService("UserInputService")
  if UIS.InputBegan then
    UIS.InputBegan:Connect(function(input, processed)
      if processed or input.KeyCode ~= Enum.KeyCode.Escape then return end
      card.Visible = false
      for _, d in ipairs(guiParent:GetDescendants()) do
        if d:IsA("Frame") and d.Visible then
          local n = string.lower(d.Name)
          if n:find("shop") or n:find("worker") or n:find("quest")
            or n:find("setting") or n:find("dialogue") or n:find("jobs")
            or n:find("reward") then
            d.Visible = false
          end
        end
      end
    end)
  end
end
-- Flowing chevron trail (Bobby: arrows, not blocks): two angled
-- bars per chevron streaming toward the target.
local chevs = {}
for i = 1, 8 do
  local wings = {}
  for w = 1, 2 do
    local p = Instance.new("Part"); p.Name = "ChevronTrail"
    p.Size = Vector3.new(0.55, 0.35, 2.1)
    p.Color = Color3.fromRGB(85, 235, 137); p.Material = Enum.Material.Neon
    p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
    p.CastShadow = false; p.Transparency = 1; p.Parent = workspace; wings[w] = p
  end
  chevs[i] = wings
end
local function tick()
  local char = player.Character
  local hrp = char and char:FindFirstChild("HumanoidRootPart")
  if not hrp then return end
  -- Server objectivePos = nearest unfinished task (tree / sawmill
  -- sell / gate). No board fallback (Bobby Jan 1): no objective,
  -- no trail.
  local target = nil
  local op = lastState and lastState.objectivePos
  if type(op) == "table" and op.x and op.z then
    target = Vector3.new(op.x, op.y or 3, op.z)
  end
  local from = hrp.Position
  local dist = target and (target - from).Magnitude or 0
  local show = target ~= nil and dist > 8 and dist < 320
  local flow = (os.clock() * 1.1) % 1
  for i, wings in ipairs(chevs) do
    local tr = show and (0.05 + (i / #chevs) * 0.4) or 1
    wings[1].Transparency = tr; wings[2].Transparency = tr
    if show then
      local t = 0.06 + (((i - 1) + flow) / #chevs) * 0.88
      local pos = from:Lerp(target, t)
      local bob = math.abs(math.sin(os.clock() * 4 - i * 0.7)) * 0.35
      local base = CFrame.lookAt(Vector3.new(pos.X, 1.6 + bob, pos.Z),
        Vector3.new(target.X, 1.6 + bob, target.Z))
      -- lookAt base (-Z at target): rear centres + flipped yaw =
      -- tip front-centre; old signs pointed back at player (PW fix)
      wings[1].CFrame = base * CFrame.new(-0.74, 0, 0.16) * CFrame.Angles(0, math.rad(-42), 0)
      wings[2].CFrame = base * CFrame.new(0.74, 0, 0.16) * CFrame.Angles(0, math.rad(42), 0)
    end
  end
end
if RunService.Heartbeat then RunService.Heartbeat:Connect(tick) end
print("[DeepUI] how-to button/card + objective chevron trail ready")
end)()

-- GLOSSY-UI logging (2026-12-31, RoCode bar: glossy gradient pills,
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
  { "TALK", "…" }, { "TRAIL", "➤" }, { "SHOP", "$" }, { "TAKE A JOB", "▦" }, { "START", "▶" },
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
  local base = b.BackgroundColor3 or Color3.fromRGB(82, 148, 235)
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
    g.Rotation = 90; g.Parent = b
  end
  if not b:FindFirstChildOfClass("UICorner") then
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = b
  end
  if not b:FindFirstChildOfClass("UIStroke") then
    local s = Instance.new("UIStroke"); s.Color = INK; s.Thickness = 3
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; s.Parent = b
  end
  b.BorderSizePixel = 0 -- rounded button: no square default border
  -- Themed gloss seeded by label: log rings / leaf dots / saw teeth /
  -- sun band. No uniform sheen, never blocks clicks (Bobby).
  if not b:FindFirstChild("ThemedGloss") then
    local seed = 0
    local txt0 = b.Text or ""
    for i = 1, #txt0 do seed += string.byte(txt0, i) * (i + 1) end
    local function shape(sx, sy, px, py, col, transp)
      local f = Instance.new("Frame"); f.Name = "ThemedGloss"
      f.Size = UDim2.new(sx, 0, sy, 0); f.Position = UDim2.new(px, 0, py, 0)
      f.BackgroundColor3 = col; f.BackgroundTransparency = transp
      f.BorderSizePixel = 0; f.Active = false
      f.ZIndex = (b.ZIndex or 1) + 1; f.Parent = b
      local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = f
    end
    local j = (seed % 9) / 100
    local variant = seed % 4
    if variant == 0 then -- log end rings, right
      shape(0.16, 0.34, 0.78 - j, 0.07, Color3.fromRGB(255, 232, 195), 0.55)
      shape(0.09, 0.19, 0.815 - j, 0.145, Color3.fromRGB(214, 170, 120), 0.55)
    elseif variant == 1 then -- leaf dots, top-left
      shape(0.11, 0.24, 0.06 + j, 0.08, Color3.fromRGB(205, 255, 205), 0.5)
      shape(0.08, 0.17, 0.17 + j, 0.05, Color3.fromRGB(235, 255, 225), 0.6)
      shape(0.05, 0.11, 0.13 + j, 0.32, Color3.fromRGB(205, 255, 205), 0.65)
    elseif variant == 2 then -- saw teeth along the top
      for k = 0, 4 do shape(0.07, 0.13, 0.16 + k * 0.13 + j, 0.05, Color3.fromRGB(240, 248, 255), 0.6) end
    else -- sun dot + dash
      shape(0.13, 0.28, 0.80 - j, 0.07, Color3.fromRGB(255, 226, 145), 0.48)
      shape(0.26, 0.09, 0.50 - j, 0.15, Color3.fromRGB(255, 244, 210), 0.64)
    end
  end
  -- bold outlined text
  pcall(function()
    b.Font = Enum.Font.GothamBlack
    b.TextStrokeColor3 = INK; b.TextStrokeTransparency = 0.25
  end)
  -- shaded icon badge for known actions (left pill, gradient + outline)
  local txt = string.upper(b.Text or "")
  local wideEnough = true
  pcall(function() wideEnough = (b.AbsoluteSize.X or 200) >= 118 end)
  for _, pair in ipairs(ICONS) do
    if wideEnough and txt:find(pair[1], 1, true) and not b:FindFirstChild("GlossIcon") then
      local badge = Instance.new("TextLabel"); badge.Name = "GlossIcon"
      badge.Size = UDim2.fromOffset(34, 34); badge.AnchorPoint = Vector2.new(0, 0.5)
      badge.Position = UDim2.new(0, 6, 0.5, 0)
      badge.BackgroundColor3 = lighten(base, 1.25, 0.08)
      badge.TextColor3 = Color3.fromRGB(255, 255, 255)
      badge.Font = Enum.Font.GothamBlack; badge.TextSize = 19
      badge.Text = pair[2]; badge.TextStrokeColor3 = INK
      badge.TextStrokeTransparency = 0.2; badge.BorderSizePixel = 0
      badge.Active = false; badge.ZIndex = (b.ZIndex or 1) + 2; badge.Parent = b
      local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = badge
      local s = Instance.new("UIStroke"); s.Color = INK; s.Thickness = 2.5; s.Parent = badge
      local g = Instance.new("UIGradient")
      g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, lighten(base, 1.6, 0.2)),
        ColorSequenceKeypoint.new(1, darken(base, 0.6)),
      })
      g.Rotation = 90; g.Parent = badge
      break
    end
  end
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
task.spawn(function()
  for _ = 1, 40 do task.wait(1.5); scan() end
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
		elseif kind == "rings" then -- Crew B: tree-ring end grain
			local du, dv = (u % 3.2) - 1.6, (v % 3.2) - 1.6
			local r = math.sqrt(du * du + dv * dv)
			local ring = 0.78 + 0.34 * math.abs(math.sin(r * 7.5))
			local crack = math.abs(du) < 0.035 and r > 0.5 and 0.55 or 1
			return ring * crack, r < 0.16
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

-- DEEP-I: Shift sprint (Logging was the only sibling without it) +
-- H how-to key. Sprint captures server-set base (upgrade speedOf)
-- while not sprinting, restores exactly; never seated/frozen.
;(function()
	local Players = game:GetService("Players")
	local UIS = game:GetService("UserInputService")
	local player = Players.LocalPlayer
	if not player then return end
	local base, sprinting = nil, false
	task.spawn(function()
		while true do
			task.wait(0.12)
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum and not hum.Sit and hum.WalkSpeed > 0 then
				local ok, down = pcall(function()
					return UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)
				end)
				if ok and down then
					if not sprinting then base = hum.WalkSpeed; sprinting = true end
					local target = math.max((base or 16) * 1.38, (base or 16) + 5)
					if hum.WalkSpeed ~= target then hum.WalkSpeed = target end
				elseif sprinting then
					sprinting = false
					if base then hum.WalkSpeed = base end
				end
			elseif sprinting then
				sprinting = false
			end
		end
	end)
	if UIS.InputBegan then
		UIS.InputBegan:Connect(function(input, processed)
			if processed or input.KeyCode ~= Enum.KeyCode.H then return end
			local pg = player:FindFirstChildOfClass("PlayerGui")
			if not pg then return end
			for _, d in ipairs(pg:GetDescendants()) do
				if d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop" then
					d.Visible = not d.Visible
				end
			end
		end)
	end
	print("[DEEP-I] logging sprint + H key ready")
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

		{ "TAKE A JOB", function(b) -- clipboard + log end with growth rings, right
			restyle(b, 16, C(40, 28, 16), 3.5, Enum.Font.GothamBlack, -1)
			shape(b, 0.26, 0.52, 0.70, 0.24, C(238, 205, 160), 0.08)
			shape(b, 0.17, 0.34, 0.745, 0.33, C(214, 170, 120), 0.08)
			shape(b, 0.08, 0.16, 0.79, 0.42, C(180, 132, 86), 0.08)
			shape(b, 0.05, 0.10, 0.75, 0.30, C(255, 248, 230), 0.3) -- gloss on the cut face
		end },
		{ "SHOP", function(b) -- hand saw: blade, teeth, handle
			restyle(b, 12, C(40, 28, 16), 3, Enum.Font.GothamBlack, 1)
			shape(b, 0.52, 0.24, 0.40, 0.16, C(222, 230, 240), 0.14, 0, 0.2)
			for k = 0, 5 do shape(b, 0.06, 0.12, 0.42 + k * 0.085, 0.38, C(222, 230, 240), 0.14, 0, 0.3) end
			shape(b, 0.16, 0.40, 0.84, 0.10, C(150, 96, 54), 0.1, 0, 0.3)
			shape(b, 0.08, 0.20, 0.88, 0.20, C(110, 68, 38), 0.1, 0, 0.35)
		end },
		{ "GOALS", function(b) -- pine tree, left
			restyle(b, 18, C(24, 40, 24), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.22, 0.24, 0.03, 0.62, C(46, 140, 76), 0.12, 0, 0.35)
			shape(b, 0.17, 0.22, 0.055, 0.42, C(56, 158, 86), 0.12, 0, 0.35)
			shape(b, 0.12, 0.20, 0.08, 0.24, C(72, 178, 100), 0.12, 0, 0.35)
			shape(b, 0.05, 0.18, 0.115, 0.82, C(110, 76, 48), 0.1, 0, 0.3)
		end },
		{ "OPTIONS", function(b) -- axe leaning on the right edge
			restyle(b, 14, C(24, 32, 48), 3, Enum.Font.GothamBold, 0)
			shape(b, 0.055, 0.72, 0.85, 0.24, C(170, 116, 66), 0.12, 18, 0.4)
			shape(b, 0.20, 0.26, 0.76, 0.06, C(205, 214, 226), 0.12, 18, 0.2)
			shape(b, 0.05, 0.10, 0.80, 0.10, C(255, 255, 255), 0.3) -- gloss on the steel
		end },
		{ "REWARDS", function(b) -- sun rising over a log pile
			restyle(b, 22, C(90, 56, 16), 3.5, Enum.Font.GothamBlack, 1.2)
			shape(b, 0.18, 0.36, 0.78, 0.04, C(255, 226, 145), 0.15)
			shape(b, 0.30, 0.16, 0.66, 0.78, C(170, 116, 66), 0.12, 0, 0.45)
			shape(b, 0.30, 0.16, 0.66, 0.62, C(190, 132, 78), 0.12, 0, 0.45)
		end },
		{ "CHOP!", function(b) -- log slice with axe bite, bottom-right
			restyle(b, 24, C(60, 36, 14), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.30, 0.52, 0.68, 0.50, C(238, 205, 160), 0.1)
			shape(b, 0.19, 0.33, 0.735, 0.595, C(214, 170, 120), 0.1)
			shape(b, 0.09, 0.16, 0.785, 0.68, C(180, 132, 86), 0.1)
			shape(b, 0.05, 0.30, 0.80, 0.18, C(170, 116, 66), 0.12, 24, 0.4)
			shape(b, 0.16, 0.18, 0.72, 0.10, C(205, 214, 226), 0.12, 24, 0.2)
		end },
		{ "HOW TO PLAY", function(b) -- three pines along the bottom
			restyle(b, 16, C(24, 40, 24), 3, Enum.Font.GothamBlack, 0)
			for k = 0, 2 do
				shape(b, 0.13, 0.30, 0.08 + k * 0.36, 0.66, C(56, 158, 86), 0.3, 0, 0.35)
				shape(b, 0.09, 0.24, 0.10 + k * 0.36, 0.48, C(72, 178, 100), 0.3, 0, 0.35)
			end
		end },
		{ "CREW", function(b) -- log pile, bottom
			restyle(b, 16, C(24, 40, 24), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.34, 0.16, 0.08, 0.78, C(170, 116, 66), 0.15, 0, 0.45)
			shape(b, 0.34, 0.16, 0.52, 0.78, C(190, 132, 78), 0.15, 0, 0.45)
			shape(b, 0.10, 0.14, 0.12, 0.79, C(238, 205, 160), 0.15)
		end },
		{ "TALK", function(b) -- speech bubble, right
			restyle(b, 16, C(20, 34, 60), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.24, 0.40, 0.70, 0.18, C(255, 250, 238), 0.14, 0, 0.3)
			shape(b, 0.10, 0.18, 0.76, 0.56, C(255, 250, 238), 0.14, 35, 0.3)
			shape(b, 0.05, 0.10, 0.76, 0.32, C(84, 140, 255), 0.1)
			shape(b, 0.05, 0.10, 0.85, 0.32, C(84, 140, 255), 0.1)
		end },
		{ "MAP", function(b) -- map pin, right
			restyle(b, 16, C(70, 44, 10), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.20, 0.42, 0.74, 0.14, C(255, 92, 92), 0.12)
			shape(b, 0.08, 0.16, 0.80, 0.26, C(255, 250, 238), 0.1)
			shape(b, 0.12, 0.24, 0.78, 0.52, C(255, 92, 92), 0.12, 45, 0.25)
		end },
		{ "HIRE", function(b) -- saw blade, top-right
			restyle(b, 14, C(24, 50, 30), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.30, 0.20, 0.66, 0.12, C(222, 230, 240), 0.16, 0, 0.2)
			for k = 0, 3 do shape(b, 0.06, 0.12, 0.68 + k * 0.075, 0.30, C(222, 230, 240), 0.16, 0, 0.3) end
		end },
		{ "FIRE", function(b) -- log rings, left
			restyle(b, 14, C(60, 24, 16), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.18, 0.44, 0.04, 0.28, C(238, 205, 160), 0.12)
			shape(b, 0.11, 0.28, 0.075, 0.36, C(214, 170, 120), 0.12)
		end },
		{ "ASSIGN", function(b) -- pine row, bottom
			restyle(b, 14, C(20, 40, 60), 3, Enum.Font.GothamBlack, 0)
			for k = 0, 2 do shape(b, 0.12, 0.26, 0.14 + k * 0.30, 0.72, C(72, 178, 100), 0.3, 0, 0.35) end
		end },
		{ "LEAVE", function(b) -- trail arrow back, left
			restyle(b, 14, C(30, 40, 60), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.20, 0.14, 0.06, 0.43, C(255, 244, 205), 0.18, 0, 0.4)
			shape(b, 0.12, 0.34, 0.03, 0.33, C(255, 244, 205), 0.18, 45, 0.25)
		end },
		{ "GOT IT", function(b) -- check mark, right
			restyle(b, 16, C(20, 50, 32), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.15, 0.12, 0.75, 0.52, C(240, 255, 244), 0.12, 40, 0.4)
			shape(b, 0.24, 0.12, 0.81, 0.34, C(240, 255, 244), 0.12, -48, 0.4)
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
	task.spawn(function()
		task.wait(0.4); scan()
		for _ = 1, 24 do task.wait(1.5); scan() end -- dynamic rows
	end)
end)()

-- ============================================================
-- GENERATED ICONS (Bobby redirect: image-generator icons instead
-- of code-designed; drawn art stays as fallback). ImageLabels
-- wire to ReplicatedStorage/MuseTextures/<UI_*Icon> StringValues
-- (version-agnostic: bare/_vN, highest wins, every duplicate
-- folder scanned) and only appear when a texture ID is present,
-- so the game is complete with no upload. Fallback chains try
-- the detailed icon first, then the simpler one.
-- ============================================================
;(function()
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local player = Players.LocalPlayer
	if not player then return end
	local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
	if not guiParent then return end
	local MAP = {
		{ "TAKE A JOB", { "UI_JobsClipboardIcon", "UI_AxeIcon" } },
		{ "SHOP", { "UI_ShopAwningIcon", "UI_SawIcon" } },
		{ "GOALS", { "UI_GoalsStarIcon", "UI_PineTreeIcon" } },
		{ "GOAL", { "UI_GoalsStarIcon", "UI_PineTreeIcon" } },
		{ "REWARDS", { "UI_CoinStackIcon", "UI_CoinIcon" } },
		{ "OPTIONS", { "UI_GearIcon" } },
		{ "CREW", { "UI_WorkersIcon" } },
		{ "WORKERS", { "UI_WorkersIcon" } },
		{ "HIRE", { "UI_WorkersIcon" } },
		{ "MAP", { "UI_MapPinIcon" } },
		{ "TALK", { "UI_TalkBubbleIcon" } },
		{ "TRAIL", { "UI_TrailArrowsIcon" } },
		{ "CHOP", { "UI_AxeIcon", "UI_LogIcon" } },
		{ "HOW TO PLAY", { "UI_HowToIcon", "UI_TalkBubbleIcon" } },
		{ "NEXT", { "UI_TalkBubbleIcon" } },
	}
	local function versionOf(childName, base)
		if childName == base then return 0 end
		if string.sub(childName, 1, #base + 2) == base .. "_v" then
			local digits = string.sub(childName, #base + 3)
			if string.match(digits, "^%d+$") then return tonumber(digits) end
		end
		return nil
	end
	local function textureFor(names)
		for _, base in ipairs(names) do
			local best, bestVer = nil, -1
			for _, folder in ipairs(RS:GetChildren()) do
				if folder.Name == "MuseTextures" then
					for _, child in ipairs(folder:GetChildren()) do
						local ver = versionOf(child.Name, base)
						if ver and ver > bestVer and type(child.Value) == "string" and child.Value ~= "" then
							best, bestVer = child.Value, ver
						end
					end
				end
			end
			if best then return best end
		end
		return nil
	end
	local wired = {}
	local function wire(btn, names)
		if wired[btn] then return end
		wired[btn] = true
		local img = Instance.new("ImageLabel")
		img.Name = "MuseIcon_" .. names[1]
		img.AnchorPoint = Vector2.new(0, 0.5)
		img.Position = UDim2.new(0, 3, 0.5, 0)
		img.Size = UDim2.fromOffset(38, 38)
		img.BackgroundTransparency = 1; img.BorderSizePixel = 0
		img.Active = false; img.Selectable = false
		img.ZIndex = (btn.ZIndex or 1) + 6; img.Visible = false
		img.Parent = btn
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.25, 0); c.Parent = img
		local pad = btn:FindFirstChildOfClass("UIPadding")
		local function apply()
			local bh = btn.AbsoluteSize and btn.AbsoluteSize.Y or 0
			if bh > 0 then
				local sz = math.clamp(bh - 10, 24, 38)
				img.Size = UDim2.fromOffset(sz, sz)
			end
			local tex = textureFor(names)
			img.Visible = tex ~= nil
			if tex then img.Image = tex end
			-- shift centred text right of the icon only while it shows;
			-- drawn fallback layout is untouched when no texture exists
			if btn:IsA("TextButton") and (btn.Text or "") ~= "" then
				if img.Visible and not pad then
					pad = Instance.new("UIPadding")
					pad.Name = "MuseIconPad"; pad.PaddingLeft = UDim.new(0, 40)
					pad.Parent = btn
				elseif pad and pad.Name == "MuseIconPad" then
					pad.PaddingLeft = UDim.new(0, img.Visible and 40 or 0)
				end
			end
		end
		apply()
		RS.ChildAdded:Connect(function(ch)
			if ch.Name == "MuseTextures" then ch.ChildAdded:Connect(apply); apply() end
		end)
		for _, folder in ipairs(RS:GetChildren()) do
			if folder.Name == "MuseTextures" then folder.ChildAdded:Connect(apply) end
		end
	end
	local function buttonText(b)
		-- button Text plus every child label (soap/rail buttons carry
		-- glyph + label as children; first-child-only missed the label)
		local t = string.upper(b.Text or "")
		for _, ch in ipairs(b:GetChildren()) do
			if ch:IsA("TextLabel") and (ch.Text or "") ~= "" then
				t = t .. " " .. string.upper(ch.Text)
			end
		end
		return t
	end
	local function scan()
		for _, d in ipairs(guiParent:GetDescendants()) do
			if d:IsA("TextButton") and (d.BackgroundTransparency or 0) <= 0.6 then
				local text = buttonText(d)
				for _, entry in ipairs(MAP) do
					if d.Name == entry[1] or (text ~= "" and text:find(entry[1], 1, true)) then
						wire(d, entry[2]); break
					end
				end
			elseif d.Name == "CoinsPanel" then
				wire(d, { "UI_CoinStackIcon", "UI_CoinIcon" })
			end
		end
	end
	task.spawn(function()
		task.wait(0.5); scan()
		for _ = 1, 24 do task.wait(1.5); scan() end -- dynamic rows/panels
	end)
end)()

-- crewB next-goal HUD: always-on log-end plank (bark-brown, growth
-- rings, matte - own design, no gloss template). Cheapest next
-- upgrade/area/helper + cost + coin progress; READY when affordable.
do
	local tag = Instance.new("Frame"); tag.Name = "NextGoalHUD"
	tag.Size = UDim2.fromOffset(336, 58); tag.Position = UDim2.new(0, 14, 1, -128)
	tag.BackgroundColor3 = Color3.fromRGB(104, 70, 40); tag.BorderSizePixel = 0
	tag.ZIndex = 40; tag.Parent = gui
	local disc = Instance.new("Frame"); disc.Size = UDim2.fromOffset(44, 44)
	disc.Position = UDim2.fromOffset(7, 7); disc.BackgroundColor3 = Color3.fromRGB(222, 188, 138)
	disc.BorderSizePixel = 0; disc.ZIndex = 41; disc.Parent = tag
	local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(1, 0); dc.Parent = disc
	for i, sz in ipairs({ 30, 18 }) do
		local ring = Instance.new("Frame"); ring.Size = UDim2.fromOffset(sz, sz)
		ring.Position = UDim2.fromOffset(7 + (44 - sz) / 2, 7 + (44 - sz) / 2)
		ring.BackgroundTransparency = 1; ring.ZIndex = 42; ring.Parent = tag
		local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(1, 0); rc.Parent = ring
		local rs = Instance.new("UIStroke"); rs.Thickness = 2
		rs.Color = Color3.fromRGB(160, 118, 72); rs.Parent = ring
	end
	local lbl = Instance.new("TextLabel"); lbl.Name = "NextGoalText"
	lbl.Size = UDim2.fromOffset(272, 26); lbl.Position = UDim2.fromOffset(58, 8)
	lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 15
	lbl.TextColor3 = Color3.fromRGB(255, 244, 220); lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd; lbl.ZIndex = 42; lbl.Parent = tag
	lbl.Text = "NEXT: Log Capacity - 35 coins"
	local barBg = Instance.new("Frame"); barBg.Size = UDim2.fromOffset(272, 9)
	barBg.Position = UDim2.fromOffset(58, 40); barBg.BackgroundColor3 = Color3.fromRGB(58, 38, 20)
	barBg.BorderSizePixel = 0; barBg.ZIndex = 41; barBg.Parent = tag
	local bar = Instance.new("Frame"); bar.Size = UDim2.fromScale(0, 1)
	bar.BackgroundColor3 = Color3.fromRGB(235, 188, 85); bar.BorderSizePixel = 0
	bar.ZIndex = 42; bar.Parent = barBg
	task.spawn(function()
		while true do
			task.wait(0.3)
			local d = lastState
			local coins = (d and d.coins) or 0
			local bestName, bestPrice = nil, nil
			local function consider(name, price)
				if type(price) == "number" and (not bestPrice or price < bestPrice) then
					bestName, bestPrice = name, price
				end
			end
			if d then
				for _, def in ipairs(UPGRADES) do
					local lvl = (d.upgrades and d.upgrades[def.id]) or 0
					if lvl < def.max then consider(def.name, math.floor(def.base * (def.scale ^ lvl) + 0.5)) end
				end
				local unlocked = {}
				if type(d.unlocked) == "table" then
					for k, v in pairs(d.unlocked) do if v == true then unlocked[k] = true; unlocked[v] = true end end
					for _, v in ipairs(d.unlocked) do unlocked[v] = true end
				end
				for _, a in ipairs(AREAS) do if not unlocked[a.id] then consider(a.name, a.cost) end end
				consider((d.helper or 0) > 0 and "Helper upgrade" or "Hire helper", d.helperCost)
			end
			if bestPrice then
				local ready = coins >= bestPrice
				lbl.Text = (ready and "READY - buy " or "NEXT: ") .. bestName .. " - " .. bestPrice
					.. " coins (" .. coins .. "/" .. bestPrice .. ")"
				bar.Size = UDim2.fromScale(math.clamp(coins / math.max(bestPrice, 1), 0, 1), 1)
				bar.BackgroundColor3 = ready and Color3.fromRGB(110, 235, 140) or Color3.fromRGB(235, 188, 85)
			else
				lbl.Text = "All upgrades maxed - chase prestige"
				bar.Size = UDim2.fromScale(1, 1)
			end
		end
	end)
end

----------------------------------------------------------------------
-- Crew B unique UI motif: saw-blade chip. Shaped icon chip, bottom-left,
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
	chip.BackgroundColor3 = Color3.fromRGB(96, 58, 30); chip.BorderSizePixel = 0
	chip.Active = false; chip.Parent = gui
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 14); corner.Parent = chip
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(235, 194, 80); stroke.Thickness = 3; stroke.Parent = chip
	local function F(x, y, w, h, rot, r, g, b)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.new(0, x, 0, y); f.Size = UDim2.new(0, w, 0, h)
		f.Rotation = rot or 0; f.BackgroundColor3 = Color3.fromRGB(r, g, b)
		f.BorderSizePixel = 0; f.Active = false; f.Parent = chip
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = f
		return f
	end

	F(26, 23, 30, 30, 0, 205, 218, 232)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		F(26 + math.cos(a) * 16, 23 + math.sin(a) * 16, 7, 5, math.deg(a), 170, 186, 204)
	end
	F(26, 23, 11, 11, 0, 255, 122, 69)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0, 0.5); label.Position = UDim2.new(0, 52, 0.5, 0)
	label.Size = UDim2.new(0, 114, 0, 34); label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack; label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "TIMBER CREW"; label.Active = false; label.Parent = chip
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
