-- Fishing Pier Simulator (client) -- ONE LocalScript in StarterPlayerScripts.
-- v2: HUD (coins/level/combo/capacity/XP/quest tracker), shop cards with
-- helper + prestige, quests/achievements/collection panel, settings,
-- objective marker, fx particles + popups, procedural rod-arm animation.
-- Server owns bite timing and the rarity roll; this client sends
-- Action("cast", {power, aim}) hold-charge / Action("reel", controlScore)
-- tension fight (hold/release REEL, -1 = line snapped) / buy / unlock / hire
-- / prestige.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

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
local driveRemote = remotes:WaitForChild("DriveInput") -- round 5 skiff

local UPGRADES = {
	{ id = "rod",    name = "Fishing Rod",   desc = "Rarer fish, faster bites. New look every 3 levels!", base = 35, scale = 2.4, max = 12 },
	{ id = "basket", name = "Fish Basket",   desc = "+6 fish capacity / level",  base = 40, scale = 2.3, max = 12 },
	{ id = "luck",   name = "Luck Charm",    desc = "Rarer fish more often",     base = 60, scale = 2.5, max = 12 },
	{ id = "speed",  name = "Boots (Speed)", desc = "Walk much faster",          base = 35, scale = 2.0, max = 10 },
	{ id = "value",  name = "Fish Value",    desc = "+18% sell value / level",   base = 60, scale = 2.5, max = 12 },
}
local AREAS = {
	{ id = "sunset", name = "Sunset Dock",       desc = "Rarer fish, x1.6 value",       cost = 1200 },
	{ id = "deep",   name = "Deep Sea Platform", desc = "Best fish in the game, x2.5",  cost = 9000 },
}
local RARITY_COLORS = {
	Common = Color3.fromRGB(220, 225, 230),
	Rare = Color3.fromRGB(110, 190, 255),
	Epic = Color3.fromRGB(215, 145, 255),
	Legendary = Color3.fromRGB(235, 195, 86),
	Mythic = Color3.fromRGB(255, 150, 235),
}
local SPECIES = {
	{ "Minnow", "Common" }, { "Bluegill", "Common" }, { "Perch", "Common" },
	{ "Sunfish", "Common" }, { "Anchovy", "Common" }, { "Sardine", "Common" },
	{ "Rainbow Trout", "Rare" }, { "Sea Bass", "Rare" }, { "Koi", "Rare" },
	{ "Snapper", "Rare" }, { "Mackerel", "Rare" },
	{ "Golden Marlin", "Epic" }, { "Crystal Eel", "Epic" }, { "Moonfish", "Epic" },
	{ "Electric Ray", "Epic" },
	{ "Leviathan Pup", "Legendary" }, { "Aurora Whale Shark", "Legendary" },
	{ "Sunken Kingfish", "Legendary" }, { "Celestial Koi", "Legendary" },
	{ "Aurora Leviathan", "Mythic" }, { "Moonlit Kraken Pup", "Mythic" },
}
local ACHIEVEMENT_NAMES = {
	"First Catch", "Pier Regular (50 fish)", "Seasoned Angler (250 fish)",
	"Master Angler (1,000 fish)", "Epic Moment", "Legend Hunter",
	"Dead Centre (10 PERFECT)", "On Fire (15 catch streak)",
	"Field Guide (12 species)", "Crew Captain (deckhand Lv3)",
	"Fishing Legend", "Rich Waters (50K lifetime)", "Dead Centre Pro (25 PERFECT)", "Full Field Guide (21 species)",
	"Monster Hunter (land a Mythic)", -- R8: was missing client-side (server had 15, client 14)
}
local settings = { particles = true, popups = true, combo = true, reducedFlash = false, bigText = false, detail = "High", soundVolume = 70, soundMuted = false,
	reducedMotion = false, colorblindIcons = true, textScale = "Normal", promptKey = "E" } -- W3/W4/R8, persisted server-side

---------------------------------------------------------------- W4 client LOD
-- Detail setting (High/Balanced/Low, persisted): beyond the radius, tiny
-- non-collidable decor is hidden LOCALLY (LocalTransparencyModifier) and
-- static PointLights are disabled LOCALLY. Server state, collision and
-- other players are untouched; gameplay parts are never classified decor
-- (name whitelist + non-collidable + small volume). High = no culling.
local LOD = { acc = 0, decor = {}, lights = {}, collected = false, radius = { High = math.huge, Balanced = 150, Low = 85 },
patterns = { "DeckGrain", "DeckKnot", "SpotBead", "Barnacle", "FoamRing",
	"FoamLace", "Caustic", "WaveCrest", "KelpShadow", "PostWrap", "TideBand",
	"LampCage", "Pennant", "Bunting", "Speckle", "RailCap", "Coconut",
	"Season", "R7", "R8", "Season2", "Weather" } }
function LOD.collect()
	-- R7: re-collect when the seasonal decor folder toggles on/off
	local rootNow = Workspace:FindFirstChild("World")
	local seasonNow = rootNow and rootNow:FindFirstChild("SeasonalDecor") or nil
	local season2Now = rootNow and rootNow:FindFirstChild("SeasonalDecor2") or nil
	local weatherNow = rootNow and rootNow:FindFirstChild("WeatherFX") or nil
	if LOD.collected and seasonNow == LOD.seasonFolder
		and season2Now == LOD.season2Folder and weatherNow == LOD.weatherFolder then return end
	LOD.seasonFolder, LOD.season2Folder, LOD.weatherFolder = seasonNow, season2Now, weatherNow
	LOD.decor, LOD.lights = {}, {}
	local ok = pcall(function()
		local root = Workspace:FindFirstChild("World")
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
-- CENTRAL SOUND CONFIG (round 3): every id is an EMPTY placeholder on
-- purpose - no invented asset ids. Paste a real sound asset id (numeric id string)
-- into `id` and the hook goes live; empty id = silent no-op, zero errors.
-- Categories: verb (cast/reel/fight), ui, ambient (loops), success.
local SND = { config = {
	verb = {
		charge   = { id = "", volume = 0.35, pitch = 1.0 },
		cast     = { id = "", volume = 0.6,  pitch = 1.0 },
		splash   = { id = "", volume = 0.5,  pitch = 1.0 },
		bite     = { id = "", volume = 0.8,  pitch = 1.15 },
		reel     = { id = "", volume = 0.4,  pitch = 1.0 },
		surge    = { id = "", volume = 0.65, pitch = 0.9 },
		snap     = { id = "", volume = 0.8,  pitch = 0.85 },
	},
	ui = {
		click    = { id = "", volume = 0.45, pitch = 1.0 },
		toast    = { id = "", volume = 0.35, pitch = 1.1 },
		buy      = { id = "", volume = 0.6,  pitch = 1.0 },
		error    = { id = "", volume = 0.5,  pitch = 0.8 },
	},
	ambient = { -- looped; started once, volume follows settings
		water    = { id = "", volume = 0.32, pitch = 1.0, loop = true },
		birds    = { id = "", volume = 0.22, pitch = 1.0, loop = true },
		breeze   = { id = "", volume = 0.18, pitch = 1.0, loop = true },
	},
	success = {
		catch    = { id = "", volume = 0.7,  pitch = 1.0 },
		rare     = { id = "", volume = 0.85, pitch = 1.1 },
		perfect  = { id = "", volume = 0.85, pitch = 1.2 },
		sell     = { id = "", volume = 0.7,  pitch = 1.0 },
		levelup  = { id = "", volume = 0.9,  pitch = 1.0 },
		banner   = { id = "", volume = 0.8,  pitch = 1.0 },
		unlock   = { id = "", volume = 0.9,  pitch = 1.05 },
	},
}, pool = {}, ambient = {}, maxVoices = 12 } -- perf cap: oldest voice recycled
SND.service = game:GetService("SoundService")
local function soundGain(def)
	if settings.soundMuted then return 0 end
	return (def.volume or 0.5) * math.clamp((settings.soundVolume or 70) / 100, 0, 1)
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
		snd:Play()
		table.insert(SND.pool, snd)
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

local function fmt(n)
	n = math.floor(tonumber(n) or 0)
	if n >= 1000000 then return string.format("%.2fM", n / 1000000) end
	if n >= 1000 then return string.format("%.1fK", n / 1000) end
	return tostring(n)
end
local function fmtFull(n)
	local str = tostring(math.floor(tonumber(n) or 0))
	local out = str:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
local function upgradeCost(def, level)
	if level >= def.max then return nil end
	return math.floor(def.base * (def.scale ^ level) + 0.5)
end
local function helperCostOf(level)
	if level >= 10 then return nil end
	return math.floor(4500 * (3.0 ^ level) + 0.5)
end

---------------------------------------------------------------- UI helpers
local gui = Instance.new("ScreenGui")
gui.Name = "FishingUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false -- R9 explicit: HUD below Roblox topbar
gui.Parent = player:WaitForChild("PlayerGui")
-- W3 responsive root (Logging parity): UIScale on a root frame; offset HUD
-- shrinks on phones instead of crowding, bigText scales it back up.
local root = Instance.new("Frame")
root.Name = "Root"; root.Size = UDim2.fromScale(1, 1)
root.BackgroundTransparency = 1; root.BorderSizePixel = 0; root.Parent = gui
gui = root
local hudScale = Instance.new("UIScale"); hudScale.Parent = root
function updateHudScale() -- global: settings toggle (defined later) calls it
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local k = math.clamp(math.min(vp.X / 1050, vp.Y / 620), 0.62, 1) -- phone shrinks, ultrawide capped at 1
	local textK = settings.textScale == "XLarge" and 1.32 or settings.textScale == "Large" and 1.18 or 1
	if settings.bigText then textK = math.max(textK, 1.18) end -- legacy Large Text
	if textK > 1 then k = math.min(k * textK, textK) end -- R8 text scaling
	hudScale.Scale = k
	root.Size = UDim2.fromScale(1 / k, 1 / k)
end
updateHudScale()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	while not cam do task.wait(0.25); cam = Workspace.CurrentCamera end
	updateHudScale()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateHudScale)
end)

local NAVY = Color3.fromRGB(16, 32, 50)
local NAVY2 = Color3.fromRGB(28, 50, 74)
local GOLD = Color3.fromRGB(255, 215, 90)
local SKY = Color3.fromRGB(150, 220, 255)

local function rounded(obj, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 10)
	c.Parent = obj
	return obj
end
local function stroke(obj, color, thickness)
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.fromRGB(90, 160, 210)
	s.Thickness = thickness or 1.5
	s.Transparency = 0.35
	s.Parent = obj
	return obj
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
	l.TextStrokeTransparency = 0.35; l.TextStrokeColor3 = Color3.fromRGB(10, 22, 36)
	local ls = Instance.new("UIStroke") -- bold outlined text
	ls.Color = Color3.fromRGB(10, 22, 36); ls.Thickness = 1.3; ls.Transparency = 0.45; ls.Parent = l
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
	local grad = Instance.new("UIGradient") -- glossy gradient
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1.42, 1.42, 1.42)),
		ColorSequenceKeypoint.new(0.45, Color3.new(1.05, 1.05, 1.05)),
		ColorSequenceKeypoint.new(1, Color3.new(0.60, 0.60, 0.60)) })
	grad.Rotation = 90
	grad.Parent = f
	local outline = Instance.new("UIStroke")
	outline.Color = Color3.fromRGB(10, 22, 36); outline.Thickness = 2.6
	outline.Parent = f
	-- Themed gloss (panel family): seeded wave/bubble/sun motif per
	-- panel name -- no uniform cap (Bobby).
	local seed = math.floor(color.R * 255) + math.floor(color.G * 137) + math.floor(color.B * 61)
	for i = 1, #(name or "") do seed += string.byte(name, i) * i end
	grad.Rotation = 74 + (seed % 4) * 11
	local function shape(sx, sy, px, py, col, transp)
		local g = Instance.new("Frame")
		g.Name = "ThemedGloss"; g.Active = false; g.Selectable = false
		g.Position = UDim2.new(px, 0, py, 0); g.Size = UDim2.new(sx, 0, sy, 0)
		g.BackgroundColor3 = col; g.BackgroundTransparency = transp
		g.BorderSizePixel = 0; g.ZIndex = (f.ZIndex or 1) + 1; g.Parent = f
		rounded(g, 999)
	end
	local j = (seed % 8) / 100
	if seed % 3 == 0 then -- wave scallops
		for k = 0, 3 do shape(0.14, 0.18, 0.08 + k * 0.20 + j, 0.03, Color3.fromRGB(205, 240, 255), 0.68) end
	elseif seed % 3 == 1 then -- rising bubbles
		shape(0.06, 0.14, 0.86 - j, 0.06, Color3.fromRGB(220, 248, 255), 0.55)
		shape(0.045, 0.10, 0.79 - j, 0.22, Color3.fromRGB(190, 235, 255), 0.65)
		shape(0.035, 0.08, 0.90 - j, 0.30, Color3.fromRGB(220, 248, 255), 0.7)
	else -- sun over water: dot + ripple dash
		shape(0.08, 0.16, 0.06 + j, 0.06, Color3.fromRGB(255, 228, 150), 0.55)
		shape(0.26, 0.07, 0.16 + j, 0.16, Color3.fromRGB(205, 240, 255), 0.7)
	end
	return f
end
local function bar(parent, name, size, pos, fillColor)
	local back = panel(parent, name, size, pos, Color3.fromRGB(24, 42, 62), 0.05)
	stroke(back, Color3.fromRGB(80, 130, 175), 1)
	local fill = panel(back, "Fill", UDim2.new(0, 0, 1, 0), UDim2.new(0, 0, 0, 0), fillColor, 0)
	return back, fill
end

---------------------------------------------------------------- HUD
-- top-left: coins + level badge; quest tracker under it
local coinsPanel = panel(gui, "CoinsPanel", UDim2.new(0, 238, 0, 52), UDim2.new(0, 12, 0, 12), NAVY, 0.08)
stroke(coinsPanel)
local coinDot = panel(coinsPanel, "CoinDot", UDim2.new(0, 26, 0, 26), UDim2.new(0, 12, 0, 13), GOLD, 0)
rounded(coinDot, 13)
makeLabel(coinDot, "C", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), "$", 16,
	Color3.fromRGB(84, 54, 8), Enum.TextXAlignment.Center)
local coinsLabel = makeLabel(coinsPanel, "Coins", UDim2.new(0, 130, 0, 30), UDim2.new(0, 46, 0, 4),
	"0", 23, GOLD)
local toolLabel = makeLabel(coinsPanel, "Tool", UDim2.new(0, 128, 0, 20), UDim2.new(0, 46, 0, 30),
	"Bamboo Rod", 13, SKY)
toolLabel.TextTruncate = Enum.TextTruncate.AtEnd
local levelBadge = panel(coinsPanel, "LevelBadge", UDim2.new(0, 52, 0, 52), UDim2.new(1, -58, 0, 0),
	Color3.fromRGB(72, 142, 200), 0)
rounded(levelBadge, 12)
local levelLabel = makeLabel(levelBadge, "Level", UDim2.new(1, 0, 0, 30), UDim2.new(0, 0, 0, 2),
	"1", 22, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
makeLabel(levelBadge, "LvText", UDim2.new(1, 0, 0, 16), UDim2.new(0, 0, 0, 32),
	"LEVEL", 11, Color3.fromRGB(210, 235, 255), Enum.TextXAlignment.Center)

local questPanel = panel(gui, "QuestTracker", UDim2.new(0, 238, 0, 62), UDim2.new(0, 12, 0, 72), NAVY, 0.08)
stroke(questPanel, Color3.fromRGB(240, 190, 90))
makeLabel(questPanel, "QuestHead", UDim2.new(0, 90, 0, 18), UDim2.new(0, 10, 0, 4),
	"QUEST", 11, GOLD)
local questText = makeLabel(questPanel, "QuestText", UDim2.new(1, -16, 0, 22), UDim2.new(0, 10, 0, 20),
	"Catch 5 fish", 15, Color3.fromRGB(255, 255, 255))
questText.TextTruncate = Enum.TextTruncate.AtEnd
local _, questFill = bar(questPanel, "QuestBar", UDim2.new(1, -20, 0, 10), UDim2.new(0, 10, 0, 45), GOLD)
local questProg = makeLabel(questPanel, "QuestProg", UDim2.new(0, 90, 0, 18), UDim2.new(1, -98, 0, 2),
	"0/5", 12, SKY, Enum.TextXAlignment.Right)

-- objective line: left column under quest tracker (top-centre collided
-- with the coins panel and side buttons at phone width)
local objectivePanel = panel(gui, "ObjectivePanel", UDim2.new(0, 238, 0, 76), UDim2.new(0, 12, 0, 142), Color3.fromRGB(74, 128, 216), 0.05) -- chunky tutorial card
stroke(objectivePanel, Color3.fromRGB(120, 200, 240))
settings._stepChip = panel(objectivePanel, "StepChip", UDim2.new(0, 124, 0, 18), UDim2.new(0, 8, 0, 4), Color3.fromRGB(235, 173, 80), 0) -- Crew D: verb chip, widened
settings._stepLabel = makeLabel(settings._stepChip, "Step", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
	"STEP 1", 12, Color3.fromRGB(70, 40, 6), Enum.TextXAlignment.Center)
local objectiveLabel = makeLabel(objectivePanel, "Objective", UDim2.new(1, -16, 0, 46), UDim2.new(0, 8, 0, 24),
	"Follow the gold marker to a glowing spot, then HOLD to cast!", 15, Color3.fromRGB(255, 244, 205), Enum.TextXAlignment.Left)
objectiveLabel.TextWrapped = true
local objStroke = Instance.new("UIStroke")
objStroke.Thickness = 1.6
objStroke.Color = Color3.fromRGB(14, 26, 40)
objStroke.Transparency = 0.25
objStroke.Parent = objectiveLabel
local bonusLabel = makeLabel(objectivePanel, "BonusInfo", UDim2.new(1, -16, 0, 20), UDim2.new(0, 8, 0, 72),
	"", 13, GOLD, Enum.TextXAlignment.Left)
bonusLabel.TextWrapped = true -- Crew D: next-goal line wraps/truncates, never clips
bonusLabel.TextTruncate = Enum.TextTruncate.AtEnd
local bonusStroke = Instance.new("UIStroke")
bonusStroke.Thickness = 1.4
bonusStroke.Color = Color3.fromRGB(14, 26, 40)
bonusStroke.Transparency = 0.3
bonusStroke.Parent = bonusLabel

-- bottom centre stack: combo, capacity, XP
local comboPanel = panel(gui, "ComboPanel", UDim2.new(0.8, 0, 0, 40), UDim2.new(0.1, 0, 1, -132), NAVY, 0.15)
stroke(comboPanel, Color3.fromRGB(235, 167, 86))
local comboLabel = makeLabel(comboPanel, "Combo", UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 2),
	"", 16, Color3.fromRGB(255, 205, 110), Enum.TextXAlignment.Center)
local _, comboFill = bar(comboPanel, "ComboBar", UDim2.new(1, -20, 0, 9), UDim2.new(0, 10, 0, 26),
	Color3.fromRGB(235, 169, 84))
comboPanel.Visible = false

local carryBack, carryFill = bar(gui, "CarryBar", UDim2.new(0.84, 0, 0, 26), UDim2.new(0.08, 0, 1, -86),
	Color3.fromRGB(86, 191, 235))
local carryLabel = makeLabel(carryBack, "Carry", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
	"Basket 0/8", 15, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
local xpBack, xpFill = bar(gui, "XpBar", UDim2.new(0.84, 0, 0, 13), UDim2.new(0.08, 0, 1, -54),
	Color3.fromRGB(120, 230, 255))
local xpLabel = makeLabel(gui, "XpText", UDim2.new(0.84, 0, 0, 16), UDim2.new(0.08, 0, 1, -38),
	"XP 0 / 50", 12, Color3.fromRGB(235, 248, 255), Enum.TextXAlignment.Center)
local xpStroke = Instance.new("UIStroke")
xpStroke.Thickness = 1.2
xpStroke.Color = Color3.fromRGB(14, 26, 40)
xpStroke.Transparency = 0.25
xpStroke.Parent = xpLabel

for _, fr in ipairs({ comboPanel, carryBack, xpBack }) do
	fr.AnchorPoint = Vector2.new(0.5, 0)
	fr.Position = UDim2.new(0.5, 0, 1, fr.Position.Y.Offset)
	local cap = Instance.new("UISizeConstraint")
	cap.MaxSize = Vector2.new(380, 60)
	cap.Parent = fr
end

local hintLabel = makeLabel(gui, "Hint", UDim2.new(0, 238, 0, 76), UDim2.new(0, 12, 0, 246), -- Crew D: 40px clipped the 5-line hint -- below objective card
	"Glowing spot: HOLD Left Mouse to charge cast. Bite: HOLD/RELEASE, keep tension green! Hold E at gates. SS Sunny is moored decoration - fish from the pier!",
	12.5, Color3.fromRGB(235, 244, 250))
hintLabel.TextWrapped = true
if UserInputService.TouchEnabled then
	hintLabel.Text = "Glowing spot: HOLD CAST to charge. Bite: HOLD/RELEASE REEL, keep tension green! Hold E prompts: press and hold."
end
local hintStroke = Instance.new("UIStroke")
hintStroke.Thickness = 1.2
hintStroke.Color = Color3.fromRGB(14, 26, 40)
hintStroke.Transparency = 0.3
hintStroke.Parent = hintLabel
hintLabel.BackgroundColor3 = NAVY; hintLabel.BackgroundTransparency = 0.18
rounded(hintLabel, 10)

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
	b.TextStrokeTransparency = 0.12
	b.TextStrokeColor3 = Color3.fromRGB(10, 22, 36)
	b.AutoButtonColor = true
	b.BorderSizePixel = 0
	b.Parent = gui
	rounded(b, 999) -- glossy pill
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1.5, 1.5, 1.5)),
		ColorSequenceKeypoint.new(0.45, Color3.new(1.08, 1.08, 1.08)),
		ColorSequenceKeypoint.new(1, Color3.new(0.55, 0.55, 0.55)) })
	grad.Rotation = 90
	grad.Parent = b
	stroke(b, Color3.fromRGB(10, 22, 36), 3)
	-- Themed gloss seeded by button name: bubbles / wave / sun / hook dot
	local seed = 0
	for i = 1, #name do seed += string.byte(name, i) * (i + 2) end
	grad.Rotation = 68 + (seed % 5) * 11
	local function shape(sx, sy, px, py, col, transp)
		local g = Instance.new("Frame")
		g.Name = "ThemedGloss"; g.Active = false; g.Selectable = false
		g.Position = UDim2.new(px, 0, py, 0); g.Size = UDim2.new(sx, 0, sy, 0)
		g.BackgroundColor3 = col; g.BackgroundTransparency = transp
		g.BorderSizePixel = 0; g.ZIndex = (b.ZIndex or 1) + 1; g.Parent = b
		rounded(g, 999)
	end
	local j = (seed % 9) / 100
	local variant = seed % 4
	if variant == 0 then
		shape(0.13, 0.26, 0.07 + j, 0.08, Color3.fromRGB(225, 250, 255), 0.5)
		shape(0.08, 0.16, 0.20 + j, 0.05, Color3.fromRGB(190, 238, 255), 0.6)
	elseif variant == 1 then
		for k = 0, 2 do shape(0.18, 0.20, 0.14 + k * 0.24 + j, 0.04, Color3.fromRGB(210, 244, 255), 0.62) end
	elseif variant == 2 then
		shape(0.15, 0.30, 0.78 - j, 0.07, Color3.fromRGB(255, 230, 150), 0.48)
		shape(0.28, 0.09, 0.46 - j, 0.16, Color3.fromRGB(220, 248, 255), 0.64)
	else
		shape(0.09, 0.20, 0.84 - j, 0.06, Color3.fromRGB(255, 255, 255), 0.5)
		shape(0.05, 0.30, 0.76 - j, 0.10, Color3.fromRGB(220, 248, 255), 0.62)
	end
	return b
end
-- Crew-D: no TAKE A JOB / job board (Bobby Jan 1) -- objective card + green trail start you fishing; side column compacted up
local shopButton = sideButton("ShopButton", "$ SHOP", 92, Color3.fromRGB(46, 165, 95))
local questsButton = sideButton("QuestsButton", "\u{2605} GOALS", 156, Color3.fromRGB(46, 130, 160)) -- R7 palette: teal, rewards keeps gold
local settingsButton = sideButton("SettingsButton", "OPTIONS", 220, Color3.fromRGB(80, 105, 140))
-- Rewards sits top-right (above SHOP): clear of CAST/REEL and the left stack
-- in portrait, landscape and desktop layouts.
local rewardsButton = sideButton("RewardsButton", "\u{2605} REWARDS", 28, Color3.fromRGB(205, 161, 72))
local rewardsBadge = Instance.new("Frame")
rewardsBadge.Name = "RewardsBadge"
rewardsBadge.Size = UDim2.new(0, 18, 0, 18)
rewardsBadge.Position = UDim2.new(1, -10, 0, -7)
rewardsBadge.BackgroundColor3 = Color3.fromRGB(230, 84, 84)
rewardsBadge.BorderSizePixel = 0
rewardsBadge.ZIndex = 3
rewardsBadge.Visible = false
rewardsBadge.Parent = rewardsButton
rounded(rewardsBadge, 9)
local badgeLabel = makeLabel(rewardsBadge, "BadgeLabel", UDim2.new(1, 0, 1, 0),
	UDim2.new(0, 0, 0, 0), "!", 13, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
badgeLabel.ZIndex = 4

---------------------------------------------------------------- panels
local function makePanel(name, title, w, h)
	local p = panel(gui, name, UDim2.new(0.94, 0, 0.9, 0), UDim2.new(0.5, 0, 0.5, 0), NAVY, 0.04)
	p.AnchorPoint = Vector2.new(0.5, 0.5)
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(w, h)
	constraint.MinSize = Vector2.new(290, 300)
	constraint.Parent = p
	stroke(p, Color3.fromRGB(110, 180, 230), 2)
	p.Visible = false
	p.ZIndex = 10
	for i = 0, 11 do -- striped awning header (shop reference bar)
		local seg = Instance.new("Frame")
		seg.Position = UDim2.new(i / 12, 0, 0, 0)
		seg.Size = UDim2.new(1 / 12, 1, 0, 30)
		seg.BackgroundColor3 = i % 2 == 0 and Color3.fromRGB(26, 150, 170)
			or Color3.fromRGB(255, 248, 232)
		seg.BorderSizePixel = 0
		seg.ZIndex = 10
		seg.Parent = p
		local sc = Instance.new("Frame")
		sc.AnchorPoint = Vector2.new(0.5, 0.5)
		sc.Position = UDim2.new(0.5, 0, 1, 0)
		sc.Size = UDim2.new(1, 0, 0, 14)
		sc.BackgroundColor3 = seg.BackgroundColor3
		sc.BorderSizePixel = 0
		sc.ZIndex = 10
		sc.Parent = seg
		rounded(sc, 7)
	end
	makeLabel(p, "Title", UDim2.new(1, -70, 0, 38), UDim2.new(0, 16, 0, 8), title, 22, GOLD).ZIndex = 11
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Size = UDim2.new(0, 44, 0, 40)
	close.Position = UDim2.new(1, -56, 0, 8)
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
	scroll.Size = UDim2.new(1, -20, 1, -62)
	scroll.Position = UDim2.new(0, 10, 0, 54)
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

local shop, shopScroll = makePanel("Shop", "Upgrades & Areas", 452, 540)
local questsPanel, questsScroll = makePanel("Quests", "Goals · Achievements · Collection", 452, 540)
local settingsPanel, settingsScroll = makePanel("Settings", "Options", 360, 320)
local rewardsPanel, rewardsScroll = makePanel("Rewards", "Rewards", 452, 540)

local phase = "idle" -- forward: panel guard + verb UI share this
local showToast -- forward: defined with the toast stack below
local function togglePanel(p)
	if phase == "bite" and not p.Visible then
		if showToast then showToast("Fish on! Land it first - panels wait") end
		return
	end
	local was = p.Visible
	shop.Visible = false
	questsPanel.Visible = false
	settingsPanel.Visible = false
	rewardsPanel.Visible = false
	-- Crew D one-modal: WORKERS/HOW-TO/dialogue never stack under these
	if settings._ref and settings._ref.workerPanel then settings._ref.workerPanel.Visible = false end
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Name == "DeepHowToCard" or d.Name == "DialogueCard" then d.Visible = false end
	end end
	p.Visible = not was
	if settings._backdrop then settings._backdrop.Visible = p.Visible end
end
shopButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(shop) end)
questsButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(questsPanel) end)
settingsButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(settingsPanel) end)
rewardsButton.MouseButton1Click:Connect(function() SND.play("ui", "click"); togglePanel(rewardsPanel) end)
local function anyPanelOpen()
	if shop.Visible or questsPanel.Visible or settingsPanel.Visible or rewardsPanel.Visible
		or (settings._ref and settings._ref.workerPanel and settings._ref.workerPanel.Visible) then return true end
	-- DEEP-H: dialogue + HOW-TO + worker card were missing (cast fired behind them)
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		-- NOT "WorkerCard": that is a row inside the workers list,
		-- Visible=true even while its panel is hidden, so counting it
		-- made anyPanelOpen() true forever after WORKERS was opened
		-- once (backdrop stuck, cast blocked). workerPanel above is
		-- the real gate.
		if d.Visible and (d.Name == "DialogueCard" or d.Name == "DeepHowToCard") then return true end
	end end
	return false
end
-- click-away backdrop + Esc: panels can never stick open
do
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "PanelBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(6, 14, 24)
	backdrop.BackgroundTransparency = 0.45
	backdrop.Text = ""
	backdrop.BorderSizePixel = 0
	backdrop.AutoButtonColor = false
	backdrop.ZIndex = 9
	backdrop.Visible = false
	backdrop.Parent = gui
	settings._backdrop = backdrop
	local function closeAll()
		shop.Visible = false; questsPanel.Visible = false
		settingsPanel.Visible = false; rewardsPanel.Visible = false
		if settings._ref and settings._ref.workerPanel then settings._ref.workerPanel.Visible = false end
		-- Crew D one-modal: Escape/backdrop also close HOW-TO/dialogue
		local pg = player:FindFirstChildOfClass("PlayerGui")
		if pg then for _, d in ipairs(pg:GetDescendants()) do
			if d.Name == "DeepHowToCard" or d.Name == "DialogueCard" then d.Visible = false end
		end end
		backdrop.Visible = false
	end
	settings._closePanels = closeAll
	backdrop.MouseButton1Click:Connect(closeAll)
	-- X-close buttons bypass togglePanel; per-frame sync means the
	-- backdrop can never outlive the last open panel.
	RunService.RenderStepped:Connect(function()
		backdrop.Visible = anyPanelOpen()
	end)
	UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape and anyPanelOpen() then closeAll() end
	end)
end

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
	stroke(card, accent or Color3.fromRGB(80, 130, 175), 1.2)
	local nameLbl = makeLabel(card, "Name", UDim2.new(1, -150, 0, 24), UDim2.new(0, 12, 0, 5), name, 17,
		accent or Color3.fromRGB(255, 255, 255))
	nameLbl.ZIndex = 12
	local descLbl = makeLabel(card, "Desc", UDim2.new(1, -150, 0, 20), UDim2.new(0, 12, 0, 28), desc, 12.5,
		Color3.fromRGB(190, 212, 228))
	descLbl.ZIndex = 12
	descLbl.TextWrapped = true
	local pipLbl = makeLabel(card, "Pips", UDim2.new(1, -150, 0, 16), UDim2.new(0, 12, 0, 47), "", 11, SKY)
	pipLbl.ZIndex = 12
	local button = Instance.new("TextButton")
	button.Name = "Buy"
	button.Size = UDim2.new(0, 128, 0, 48)
	button.Position = UDim2.new(1, -140, 0.5, -24)
	button.BackgroundColor3 = Color3.fromRGB(46, 165, 95)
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
local helperRow = makeCard(shopScroll, order, "helper", "Deckhand (Helper)",
	"Fishes the pier for you, sells his own catch", Color3.fromRGB(130, 240, 205))
helperRow.button.MouseButton1Click:Connect(function()
	if helperRow.button.Text == "MAX" then return end
	actionRemote:FireServer("hire") end)
order = order + 1
local prestigeRow = makeCard(shopScroll, order, "prestige", "Prestige: Fishing Legend",
	"Reset for +25% fish value forever", Color3.fromRGB(255, 215, 90))
prestigeRow.card.Size = UDim2.new(1, -8, 0, 100)
prestigeRow.descLbl.Size = UDim2.new(1, -150, 0, 44)
prestigeRow.pipLbl.Position = UDim2.new(0, 12, 0, 76)
local prestigeArmedAt = 0
prestigeRow.button.MouseButton1Click:Connect(function()
	local pEligible = lastState and (lastState.prestigeNeed or 0) > 0
		and ((lastState.level or 1) >= (lastState.prestigeLevel or 10)
		or (lastState.prestigeProgress or 0) >= lastState.prestigeNeed)
	if not pEligible then -- exact need locally, no server fire / fake confirm arm
		if showToast then showToast("Prestige needs Lv " .. ((lastState and lastState.prestigeLevel) or 10)
			.. " or " .. ((lastState and lastState.prestigeNeed) or 200000)
			.. " earned since last prestige (you: Lv" .. ((lastState and lastState.level) or 1)
			.. ", " .. ((lastState and lastState.prestigeProgress) or 0) .. ")") end
		return end
	if prestigeArmedAt > 0 and os.clock() - prestigeArmedAt < 4 then
		prestigeArmedAt = 0
		prestigeRow.button.Text = "Prestiging..."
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
local collectionHead = panelLine(questsScroll, qOrder, "— FISH COLLECTION 0/21 —", 15, GOLD, 26)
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
	settingOrder = settingOrder + 1 -- #settingRows is 0 (hash table): rows tied
	local row = makeCard(settingsScroll, settingOrder, "set_" .. key, label, desc)
	row.button.MouseButton1Click:Connect(function()
		settings[key] = not settings[key]
		row.button.Text = settings[key] and "ON" or "OFF"
		row.button.BackgroundColor3 = settings[key] and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(110, 110, 120)
		if key == "combo" then comboPanel.Visible = settings.combo and lastState ~= nil and (lastState.combo or 0) > 0 end
		if key == "bigText" and updateHudScale then updateHudScale() end
		actionRemote:FireServer("settings", { key = key, value = settings[key] })
	end)
	row.button.Text = settings[key] and "ON" or "OFF"
	settingRows[key] = row
end
makeToggle("particles", "Particles", "Splashes, sparkles and confetti")
makeToggle("popups", "Coin Popups", "Floating +N text in the world")
makeToggle("combo", "Combo Meter", "Show your catch-streak meter")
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
-- sound rows use the same card kit; values persist server-side (save data)
SND.muteRow = makeCard(settingsScroll, 7, "set_soundMute", "Sound",
	"Verb, UI, ambient water/birds and success sounds")
SND.volRow = makeCard(settingsScroll, 8, "set_soundVol", "Sound Volume",
	"Tap to cycle 0 / 25 / 50 / 75 / 100")
function SND.paintRows()
	SND.muteRow.button.Text = settings.soundMuted and "MUTED" or "ON"
	SND.muteRow.button.BackgroundColor3 = settings.soundMuted
		and Color3.fromRGB(110, 110, 120) or Color3.fromRGB(32, 138, 76)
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
	for i, v in ipairs(steps) do
		if settings.soundVolume < v then nxt = v break end
		if i == #steps then nxt = 0 end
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

---------------------------------------------------------------- rewards panel (round 5)
local rewardsOrder = 0
local function rewardsRow(h)
	rewardsOrder = rewardsOrder + 1
	local row = panel(rewardsScroll, "RewardsRow", UDim2.new(1, -8, 0, h),
		UDim2.new(0, 0, 0, 0), NAVY2, 0.08)
	row.LayoutOrder = rewardsOrder -- ties (all 0, same Name) sort undefined
	row.ZIndex = 11
	return row
end
local dailyRow = rewardsRow(126)
makeLabel(dailyRow, "DailyTitle", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 6),
	"Daily Reward", 17, GOLD).ZIndex = 12
local dailyStreakLabel = makeLabel(dailyRow, "DailyStreak", UDim2.new(1, -24, 0, 20),
	UDim2.new(0, 12, 0, 30), "Come back every day to grow your streak!", 14,
	Color3.fromRGB(190, 212, 228))
dailyStreakLabel.ZIndex = 12
local dayBoxes = {}
for i = 1, 7 do
	local box = panel(dailyRow, "DayBox" .. i, UDim2.new(1 / 7, -8, 0, 34),
		UDim2.new((i - 1) / 7, 4, 0, 52), Color3.fromRGB(44, 72, 100), 0.05)
	box.ZIndex = 12
	local lbl = makeLabel(box, "DayLabel", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
		"Day " .. i, 13, Color3.fromRGB(220, 220, 235), Enum.TextXAlignment.Center)
	lbl.ZIndex = 13
	dayBoxes[i] = box
end
local claimButton = Instance.new("TextButton")
claimButton.Name = "ClaimDaily"
claimButton.Size = UDim2.new(1, -24, 0, 32)
claimButton.Position = UDim2.new(0, 12, 1, -40)
claimButton.BackgroundColor3 = Color3.fromRGB(32, 130, 70)
claimButton.Text = "CLAIM DAILY REWARD"
claimButton.TextSize = 16
claimButton.Font = Enum.Font.GothamBold
claimButton.TextColor3 = Color3.fromRGB(255, 255, 255)
claimButton.ZIndex = 12
claimButton.Parent = dailyRow
rounded(claimButton, 9)
claimButton.MouseButton1Click:Connect(function()
	actionRemote:FireServer("claimDaily") -- server validates the day/streak
end)
local playRow = rewardsRow(92)
makeLabel(playRow, "PlayTitle", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 6),
	"Playtime Milestones", 17, GOLD).ZIndex = 12
local playLabel = makeLabel(playRow, "PlayProgress", UDim2.new(1, -24, 0, 22),
	UDim2.new(0, 12, 0, 32), "Play to earn milestone coins!", 14,
	Color3.fromRGB(190, 212, 228))
playLabel.ZIndex = 12
local _, playFill = bar(playRow, "PlayBar", UDim2.new(1, -24, 0, 14),
	UDim2.new(0, 12, 0, 62), Color3.fromRGB(110, 230, 180))
playFill.ZIndex = 12
local codeRow = rewardsRow(118)
makeLabel(codeRow, "CodeTitle", UDim2.new(1, -24, 0, 24), UDim2.new(0, 12, 0, 6),
	"Redeem Code", 17, GOLD).ZIndex = 12
makeLabel(codeRow, "CodeHint", UDim2.new(1, -24, 0, 20), UDim2.new(0, 12, 0, 30),
	"Got a code? Type it here for free coins.", 14, Color3.fromRGB(190, 212, 228)).ZIndex = 12
local codeBox = Instance.new("TextBox")
codeBox.Name = "CodeBox"
codeBox.Size = UDim2.new(1, -156, 0, 40)
codeBox.Position = UDim2.new(0, 12, 0, 58)
codeBox.BackgroundColor3 = NAVY
codeBox.Text = ""
codeBox.PlaceholderText = "Enter code"
codeBox.ClearTextOnFocus = false
codeBox.Font = Enum.Font.GothamBold
codeBox.TextSize = 16
codeBox.TextColor3 = Color3.fromRGB(255, 255, 255)
codeBox.ZIndex = 12
codeBox.Parent = codeRow
rounded(codeBox, 9)
stroke(codeBox)
local redeemButton = Instance.new("TextButton")
redeemButton.Name = "RedeemCode"
redeemButton.Size = UDim2.new(0, 120, 0, 40)
redeemButton.Position = UDim2.new(1, -132, 0, 58)
redeemButton.BackgroundColor3 = Color3.fromRGB(192, 112, 26)
redeemButton.Text = "REDEEM"
redeemButton.TextSize = 16
redeemButton.Font = Enum.Font.GothamBold
redeemButton.TextColor3 = Color3.fromRGB(255, 255, 255)
redeemButton.ZIndex = 12
redeemButton.Parent = codeRow
rounded(redeemButton, 9)
local function submitCode()
	if codeBox.Text ~= "" then -- client checks non-empty only; server validates
		actionRemote:FireServer("redeemCode", codeBox.Text)
		codeBox.Text = ""
	end
end
redeemButton.MouseButton1Click:Connect(submitCode)
codeBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then submitCode() end
end)
local MILESTONE_AT = { 600, 1800, 3600, 7200, 14400, 28800 }
local function fmtMinutes(seconds)
	local m = math.floor((seconds or 0) / 60)
	if m >= 60 then return math.floor(m / 60) .. "h " .. (m % 60) .. "m" end
	return m .. "m"
end
local function updateRewards(data)
	local canClaim = data.dailyCanClaim == true
	rewardsBadge.Visible = canClaim
	local streak = math.max(1, math.floor(data.dailyStreak or 1))
	local todayIdx = ((streak - 1) % 7) + 1
	for i, box in ipairs(dayBoxes) do
		if i < todayIdx or (i == todayIdx and not canClaim) then
			box.BackgroundColor3 = Color3.fromRGB(32, 130, 70) -- claimed
		elseif i == todayIdx then
			box.BackgroundColor3 = Color3.fromRGB(192, 140, 26) -- today, ready
		else
			box.BackgroundColor3 = Color3.fromRGB(44, 72, 100)
		end
	end
	dailyStreakLabel.Text = "Streak: " .. streak .. (streak == 1 and " day" or " days")
		.. (canClaim and " - today's reward is ready!" or " - claimed today, back tomorrow!")
	claimButton.Text = canClaim
		and ("CLAIM +" .. fmt(data.dailyReward or 0) .. " COINS") or "CLAIMED TODAY"
	claimButton.BackgroundColor3 = canClaim
		and Color3.fromRGB(32, 130, 70) or Color3.fromRGB(90, 90, 100)
	local played = data.playSeconds or 0
	local nextAt, nextReward = data.nextMilestoneAt, data.nextMilestoneReward
	if type(nextAt) == "number" and nextAt > 0 then
		local prevAt = 0
		for _, at in ipairs(MILESTONE_AT) do if at < nextAt then prevAt = at end end
		playFill.Size = UDim2.new(math.clamp((played - prevAt) / math.max(1, nextAt - prevAt), 0, 1), 0, 1, 0)
		playLabel.Text = fmtMinutes(played) .. " / " .. fmtMinutes(nextAt)
			.. " played -> +" .. fmt(nextReward or 0) .. " coins"
	else
		playFill.Size = UDim2.new(1, 0, 1, 0)
		playLabel.Text = "All playtime milestones claimed (" .. fmtMinutes(played) .. " played)!"
	end
end

---------------------------------------------------------------- toasts / banner / catch
local toastFrame = Instance.new("Frame")
toastFrame.Name = "Toasts"
toastFrame.Size = UDim2.new(0.92, 0, 0, 180)
toastFrame.AnchorPoint = Vector2.new(0.5, 0)
toastFrame.Position = UDim2.new(0.5, 0, 0, 84)
local toastCap = Instance.new("UISizeConstraint")
toastCap.MaxSize = Vector2.new(460, 150)
toastCap.Parent = toastFrame
toastFrame.BackgroundTransparency = 1
toastFrame.Parent = gui
local toastLayout = Instance.new("UIListLayout")
toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
toastLayout.Padding = UDim.new(0, 6)
toastLayout.Parent = toastFrame

local shortLayout = false -- landscape-phone height breakpoint (see below)
local lastToastText, lastToastAt = nil, -10
-- Crew-D: TAKE A JOB button removed -- no job board/tab in any game.
-- Fresh spawn reads the objective card + follows the green arrow trail
-- to the nearest glowing spot; HOLD Left Mouse starts the cast.
showToast = function(text)
	if text == nil or tostring(text) == "" then return end -- no empty toast bar
	if text == lastToastText and os.clock() - lastToastAt < 2.5 then return end
	SND.play("ui", (string.find(text, "locked") or string.find(text, "Not enough")) and "error" or "toast")
	lastToastText, lastToastAt = text, os.clock()
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(0.96, 0, 0, shortLayout and 34 or 40)
	label.BackgroundColor3 = NAVY
	label.BackgroundTransparency = 0.15
	label.Text = text
	label.TextSize = 15
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(242, 248, 255)
	label.TextWrapped = true
	label.Parent = toastFrame
	rounded(label, 10)
	stroke(label, Color3.fromRGB(90, 160, 210), 1)
	local labels = {}
	for _, child in ipairs(toastFrame:GetChildren()) do
		if child:IsA("TextLabel") then table.insert(labels, child) end
	end
	while #labels > (shortLayout and 2 or 3) do -- declutter: max 3 toasts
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
	SND.play("success", "banner")
	table.insert(bannerQueue, { text = text, sub = sub or "" })
	while #bannerQueue > 3 do table.remove(bannerQueue, 1) end -- drop stale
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

local catchLabel = makeLabel(gui, "Catch", UDim2.new(0.92, 0, 0, 46), UDim2.new(0.04, 0, 1, -372),
	"", 27, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
catchLabel.TextTransparency = 1
catchLabel.TextScaled = true
local catchCap = Instance.new("UITextSizeConstraint")
catchCap.MaxTextSize = 34
catchCap.Parent = catchLabel
catchLabel.ZIndex = 15
local catchStroke = Instance.new("UIStroke")
catchStroke.Thickness = 2
catchStroke.Color = Color3.fromRGB(10, 20, 30)
catchStroke.Transparency = 0.35
catchStroke.Parent = catchLabel
-- Landscape-phone breakpoint (e.g. 844x390): the catch label and toast
-- stack overlapped the timing bar / side buttons. Short screens get a
-- narrower, higher toast stack (max 2) and the catch label moves above
-- the combo bar, clear of the CAST button.
local function updateShortLayout()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize
	shortLayout = vp ~= nil and vp.Y < 500
	if shortLayout then
		toastFrame.Position = UDim2.new(0.5, 0, 0, 8)
		toastFrame.Size = UDim2.new(0.92, 0, 0, 86)
		toastCap.MaxSize = Vector2.new(380, 86)
		catchLabel.AnchorPoint = Vector2.new(0.5, 0)
		catchLabel.Position = UDim2.new(0.5, -70, 1, -184) -- below left stack, above CAST
		catchLabel.Size = UDim2.new(0.58, 0, 0, 42)
	else
		toastFrame.Position = UDim2.new(0.5, 0, 0, 84)
		toastFrame.Size = UDim2.new(0.92, 0, 0, 180)
		toastCap.MaxSize = Vector2.new(560, 180)
		catchLabel.AnchorPoint = Vector2.new(0, 0)
		catchLabel.Position = UDim2.new(0.04, 0, 1, -372)
		catchLabel.Size = UDim2.new(0.92, 0, 0, 46)
	end
end
updateShortLayout()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	while not cam do
		task.wait(0.25)
		cam = Workspace.CurrentCamera
	end
	updateShortLayout()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateShortLayout)
end)
local catchToken = 0
local lastCatchAt = 0
local function showCatch(msg)
	catchToken = catchToken + 1
	local token = catchToken
	lastCatchAt = os.clock()
	local rarityTag = ({ Common = "[C] ", Rare = "[R] * ", Epic = "[E] ** ",
		Legendary = "[L] *** ", Mythic = "[M] **** " })[msg.rarity] or ""
	catchLabel.Text = (settings.colorblindIcons and rarityTag or "")
		.. (msg.quality or "") .. "  " .. tostring(msg.rarity) .. " " ..
		tostring(msg.name) .. "  (+" .. fmt(msg.value) .. ")"
		.. (msg.newSpecies and "  NEW!" or "") .. (msg.bonus and "  BONUS x2" or "")
	catchLabel.TextColor3 = RARITY_COLORS[msg.rarity] or Color3.fromRGB(255, 255, 255)
	catchLabel.TextTransparency = 0
	catchLabel.TextSize = (msg.rarity == "Legendary" or msg.rarity == "Mythic") and 34 or 27
	SND.play("success", msg.quality == "PERFECT!" and "perfect"
		or (msg.rarity ~= "Common" and "rare" or "catch"))
	-- bursts live in the state handler (burst/playerPos defined below)
	task.delay(2.8, function()
		if catchToken == token then
			TweenService:Create(catchLabel, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		end
	end)
end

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
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Parent = Workspace
	local gui2 = Instance.new("BillboardGui")
	gui2.Size = UDim2.new(big and 8.5 or 6, 0, big and 2.2 or 1.6, 0) -- studs
	gui2.AlwaysOnTop = false -- declutter: not through walls
	gui2.MaxDistance = 60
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
	anchor.CanTouch = false
	anchor.CastShadow = false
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
function settings._settings._splashRing(pos, color)
	if not settings.particles or settings.reducedFlash then return end
	local ring = Instance.new("Part")
	ring.Name = "SplashRing"; ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.16, 1.4, 1.4); ring.Color = color
	ring.Material = Enum.Material.Neon; ring.Transparency = 0.3
	ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
	ring.CanTouch = false; ring.CastShadow = false
	ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace
	task.spawn(function()
		for i = 1, 12 do
			local d = 1.4 + i * 0.7
			ring.Size = Vector3.new(0.16, d, d)
			ring.Transparency = 0.3 + i * 0.055
			task.wait(0.04)
		end
		ring:Destroy()
	end)
end
function settings._settings._bobberPos()
	local wp = lastState and lastState.workPos
	if type(wp) == "table" then
		return Vector3.new(tonumber(wp.x) or 0, (tonumber(wp.y) or 0) + 0.4, tonumber(wp.z) or 0)
	end
	return nil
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
		burst(pos, Color3.fromRGB(190, 235, 255), 14, 9, false)
		if amount > 0 then popup(pos, "+" .. fmt(amount), Color3.fromRGB(220, 242, 255), false) end
	end
end

---------------------------------------------------------------- cast / reel + timing bar
local function bigButton(name, text, color)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = UDim2.new(0, 178, 0, 84)
	b.Position = UDim2.new(1, -202, 1, -224)
	b.BackgroundColor3 = color
	b.Text = text
	b.TextSize = 30
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.AutoButtonColor = true
	b.BorderSizePixel = 0
	b.ZIndex = 8
	b.TextStrokeTransparency = 0.12; b.TextStrokeColor3 = Color3.fromRGB(10, 22, 36)
	b.Parent = gui
	rounded(b, 999) -- glossy pill verb button
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1.5, 1.5, 1.5)),
		ColorSequenceKeypoint.new(0.45, Color3.new(1.08, 1.08, 1.08)),
		ColorSequenceKeypoint.new(1, Color3.new(0.55, 0.55, 0.55)) })
	grad.Rotation = 90; grad.Parent = b
	stroke(b, Color3.fromRGB(10, 22, 36), 3)
	-- Verb-button gloss: CAST gets a rod-arc + splash dots, REEL gets
	-- tension-wave scallops -- different artwork per verb.
	local function shape(sx, sy, px, py, col, transp)
		local g = Instance.new("Frame")
		g.Name = "ThemedGloss"; g.Active = false; g.Selectable = false
		g.Position = UDim2.new(px, 0, py, 0); g.Size = UDim2.new(sx, 0, sy, 0)
		g.BackgroundColor3 = col; g.BackgroundTransparency = transp
		g.BorderSizePixel = 0; g.ZIndex = 9; g.Parent = b
		rounded(g, 999)
	end
	if name == "CastButton" then
		grad.Rotation = 78
		shape(0.52, 0.10, 0.24, 0.07, Color3.fromRGB(220, 248, 255), 0.55)
		shape(0.07, 0.14, 0.78, 0.14, Color3.fromRGB(255, 255, 255), 0.5)
		shape(0.05, 0.10, 0.86, 0.26, Color3.fromRGB(200, 240, 255), 0.6)
	else
		grad.Rotation = 104
		for k = 0, 3 do shape(0.15, 0.16, 0.12 + k * 0.20, 0.05, Color3.fromRGB(255, 232, 205), 0.58) end
		shape(0.09, 0.18, 0.07, 0.22, Color3.fromRGB(255, 255, 255), 0.52)
	end
	return b
end
local castButton = bigButton("CastButton", "HOLD CAST", Color3.fromRGB(78, 161, 225))
local reelButton = bigButton("ReelButton", "HOLD REEL!", Color3.fromRGB(235, 124, 80))
reelButton.Visible = false
-- Landscape phone: CAST/REEL (178x84 at bottom-right) overlapped the
-- QUESTS/OPTIONS side buttons; shrink and shift left, clear of the side
-- column (x>=740 at 844 wide) and the carry bar (top y=304 at 390 high).
local function applyCastLayout()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize
	local compact = vp ~= nil and vp.Y < 500
	for _, b in ipairs({ castButton, reelButton }) do
		if compact then
			b.Size = UDim2.new(0, 150, 0, 64)
			b.Position = UDim2.new(1, -254, 1, -150)
			b.TextSize = 26
		else
			b.Size = UDim2.new(0, 178, 0, 84)
			b.Position = UDim2.new(1, -202, 1, -224)
			b.TextSize = 30
		end
	end
end
applyCastLayout()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	while not cam do
		task.wait(0.25)
		cam = Workspace.CurrentCamera
	end
	applyCastLayout()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyCastLayout)
end)

-- scale width (fixed 480 clipped on phones) and sit ABOVE the CAST/REEL
-- button (button top is y=-208) so they never overlap on narrow screens
local timingFrame = panel(gui, "TimingBar", UDim2.new(0.92, 0, 0, 86), UDim2.new(0.5, 0, 1, -330),
	NAVY, 0.05)
timingFrame.AnchorPoint = Vector2.new(0.5, 0)
local timingCap = Instance.new("UISizeConstraint")
timingCap.MaxSize = Vector2.new(480, 86)
timingCap.Parent = timingFrame
stroke(timingFrame, GOLD, 1.6)
timingFrame.Visible = false
timingFrame.ZIndex = 8
local timingTitle = makeLabel(timingFrame, "TimingTitle", UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 3),
	"FISH ON! Hold REEL - keep tension in the green!", 16, Color3.fromRGB(255, 232, 165),
	Enum.TextXAlignment.Center)
timingTitle.ZIndex = 9
-- tension track: green = safe pull zone, red end = snap risk
local track = panel(timingFrame, "Track", UDim2.new(1, -24, 0, 20), UDim2.new(0, 12, 0, 28),
	Color3.fromRGB(58, 80, 102), 0)
track.ZIndex = 9
local greatZone = panel(track, "GreatZone", UDim2.new(0.4, 0, 1, 0), UDim2.new(0.35, 0, 0, 0),
	Color3.fromRGB(60, 205, 95), 0.12)
greatZone.ZIndex = 9
local dangerZone = panel(track, "DangerZone", UDim2.new(0.18, 0, 1, 0), UDim2.new(0.82, 0, 0, 0),
	Color3.fromRGB(235, 97, 84), 0.1)
dangerZone.ZIndex = 9
local needle = panel(track, "Needle", UDim2.new(0, 7, 1, 8), UDim2.new(0, -3, 0, -4),
	Color3.fromRGB(255, 255, 255), 0)
needle.ZIndex = 10
stroke(needle, Color3.fromRGB(20, 30, 44), 1.2)
-- fight progress: fill it to land the fish
local progressBack, progressFill = bar(timingFrame, "FightProgress", UDim2.new(1, -24, 0, 14),
	UDim2.new(0, 12, 0, 56), Color3.fromRGB(235, 183, 86))
progressBack.ZIndex = 9
progressFill.ZIndex = 9
settings._fightLabel = makeLabel(progressBack, "FightLabel", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
	"LAND IT", 11, Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
settings._fightLabel.ZIndex = 10
-- tension zone words so the bar reads without colour alone (mobile/sun glare)
for _, zl in ipairs({ { "EASY", 0.02 }, { "GREEN = GOOD", 0.42 }, { "SNAP!", 0.86 } }) do
	local l = makeLabel(track, "ZoneWord", UDim2.new(0, 90, 1, 0), UDim2.new(zl[2], 0, 0, 0),
		zl[1], 10, Color3.fromRGB(240, 248, 255), Enum.TextXAlignment.Center)
	l.ZIndex = 10
end
settings._qualityLabel = makeLabel(timingFrame, "QualityPace", UDim2.new(1, -24, 0, 14),
	UDim2.new(0, 12, 0, 72), "", 11, Color3.fromRGB(190, 225, 255), Enum.TextXAlignment.Center)
settings._qualityLabel.ZIndex = 9
timingFrame.Size = UDim2.new(0.92, 0, 0, 92)

-- cast charge frame: power fill + sweeping aim marker + sweet band
local castFrame = panel(gui, "CastCharge", UDim2.new(0.92, 0, 0, 74), UDim2.new(0.5, 0, 1, -318),
	NAVY, 0.05)
castFrame.AnchorPoint = Vector2.new(0.5, 0)
local castCap = Instance.new("UISizeConstraint")
castCap.MaxSize = Vector2.new(480, 74)
castCap.Parent = castFrame
stroke(castFrame, Color3.fromRGB(90, 200, 255), 1.6)
castFrame.Visible = false
castFrame.ZIndex = 8
makeLabel(castFrame, "CastTitle", UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 3),
	"CASTING... release in the gold band for deep water!", 15, Color3.fromRGB(200, 240, 255),
	Enum.TextXAlignment.Center).ZIndex = 9
local powerBack, powerFill = bar(castFrame, "PowerBar", UDim2.new(1, -24, 0, 16),
	UDim2.new(0, 12, 0, 28), Color3.fromRGB(86, 191, 235))
powerBack.ZIndex = 9
powerFill.ZIndex = 9
-- sweet distance 13-16.5 of 7..20 studs = power 0.46..0.73
local sweetBand = panel(powerBack, "SweetBand", UDim2.new(0.27, 0, 1, 0), UDim2.new(0.46, 0, 0, 0),
	Color3.fromRGB(255, 215, 90), 0.25)
sweetBand.ZIndex = 9
local aimTrack = panel(castFrame, "AimTrack", UDim2.new(1, -24, 0, 12), UDim2.new(0, 12, 0, 52),
	Color3.fromRGB(58, 80, 102), 0)
aimTrack.ZIndex = 9
makeLabel(aimTrack, "AimL", UDim2.new(0, 60, 1, 0), UDim2.new(2, 0, 0, 0), "< AIM", 10,
	Color3.fromRGB(220, 240, 255)).ZIndex = 10
makeLabel(aimTrack, "AimR", UDim2.new(0, 60, 1, 0), UDim2.new(1, -62, 0, 0), "AIM >", 10,
	Color3.fromRGB(220, 240, 255), Enum.TextXAlignment.Right).ZIndex = 10
settings._castInfo = makeLabel(castFrame, "CastInfo", UDim2.new(1, -24, 0, 14),
	UDim2.new(0, 12, 0, 66), "", 11, Color3.fromRGB(255, 232, 165), Enum.TextXAlignment.Center)
settings._castInfo.ZIndex = 9
makeLabel(sweetBand, "DeepWord", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), "DEEP",
	10, Color3.fromRGB(84, 54, 8), Enum.TextXAlignment.Center).ZIndex = 10
local aimMarker = panel(aimTrack, "AimMarker", UDim2.new(0, 9, 1, 6), UDim2.new(0.5, -4, 0, -3),
	Color3.fromRGB(255, 255, 255), 0)
aimMarker.ZIndex = 10
stroke(aimMarker, Color3.fromRGB(20, 30, 44), 1.2)

local castAnimAt = -10
local charging = false
local chargeStartedAt = 0
local castPower, castAim = 0, 0
local reeling = false
local fightToken = 0

local function chargeValues(elapsed)
	-- power ping-pongs 0->1->0 (1.15s each way); aim sweeps side to side
	local cyc = elapsed % 2.3
	local power = cyc <= 1.15 and (cyc / 1.15) or (1 - (cyc - 1.15) / 1.15)
	local aim = math.sin(elapsed * 2.6)
	return power, aim
end

local function setPhase(newPhase, fight)
	phase = newPhase
	if type(fight) == "table" then settings._fightTier = fight end
	if phase == "idle" then
		castButton.Visible = true
		castButton.Text = "HOLD CAST\n(Left Mouse)"
		castButton.BackgroundColor3 = Color3.fromRGB(78, 161, 225)
		reelButton.Visible = false
		timingFrame.Visible = false
		castFrame.Visible = false
		charging = false
		reeling = false
	elseif phase == "casting" then
		castButton.Visible = true
		castButton.Text = "Waiting..."
		castButton.BackgroundColor3 = Color3.fromRGB(92, 112, 132)
		reelButton.Visible = false
		timingFrame.Visible = false
		castFrame.Visible = false
	elseif phase == "nibble" then
		-- W2 bite telegraph: bobber is dipping - WAIT, don't reel yet
		castButton.Visible = true
		castButton.Text = "Nibble...\nWAIT for it!"
		castButton.BackgroundColor3 = Color3.fromRGB(235, 179, 80)
		reelButton.Visible = false
		timingFrame.Visible = false
		castFrame.Visible = false
		charging = false
		SND.play("verb", "splash")
		burst(settings._bobberPos() or playerPos(), Color3.fromRGB(190, 235, 255), 8, 7, false)
		if settings._bobberPos() then settings._splashRing(settings._bobberPos(), Color3.fromRGB(160, 225, 255)) end
	elseif phase == "bite" then
		castButton.Visible = false
		reelButton.Visible = true
		reelButton.Text = "HOLD REEL!\n(Left Mouse)"
		if shortLayout then
			timingFrame.Size = UDim2.new(0.52, 0, 0, 92)
			timingFrame.Position = UDim2.new(0.56, 0, 1, -238)
		else
			timingFrame.Size = UDim2.new(0.92, 0, 0, 92)
			timingFrame.Position = UDim2.new(0.5, 0, 1, -330)
		end
		timingFrame.Visible = true
		catchToken = catchToken + 1
		catchLabel.TextTransparency = 1
		-- tension fight: hold to pull (progress up, tension up), release to
		-- ease tension; fish surges in bursts - holding through a surge
		-- spikes tension toward snap. Green-zone time = catch quality.
		fightToken = fightToken + 1
		local token = fightToken
		local tension, progress, greenTime, fightTime, snapTime = 0.3, 0, 0, 0, 0
		local wasSurging = false
		SND.play("verb", "bite")
		if settings._bobberPos() then settings._splashRing(settings._bobberPos(), Color3.fromRGB(255, 215, 90)); burst(settings._bobberPos(), Color3.fromRGB(220, 245, 255), 16, 10, false) end
		reeling = false
		task.spawn(function()
			local last = os.clock()
			while fightToken == token and phase == "bite" do
				task.wait()
				local now = os.clock()
				local dt = math.min(now - last, 0.1)
				last = now
				fightTime = fightTime + dt
				-- W2 escalation + round 5 rarity tier: surge cycle tightens
				-- as you land it and with fish size; warn 48-65%, surge 65-96%.
				local tier = settings._fightTier or {}
				local period = (progress < 0.35 and 2.6 or progress < 0.7 and 2.25 or 1.95)
					* (tonumber(tier.period) or 1)
				local cyc = (fightTime % period) / period
				local surging = cyc > 0.65 and cyc < 0.96
				local warning = cyc > 0.48 and cyc <= 0.65
				local stage = progress < 0.35 and "Fresh fish"
					or progress < 0.7 and "It's tiring" or "Almost there!"
				if reeling then
					progress = progress + dt * (0.30 - tension * 0.09) * (tonumber(tier.progress) or 1)
					tension = tension + dt * (surging and (tonumber(tier.surge) or 0.62) or 0.3)
				else
					tension = tension - dt * 0.5
					progress = progress - dt * (surging and 0.045 or 0.012)
				end
				tension = math.clamp(tension, 0, 1.05)
				progress = math.clamp(progress, 0, 1)
				if tension >= 0.35 and tension <= 0.75 then greenTime = greenTime + dt end
				if tension >= 1 then snapTime = snapTime + dt else snapTime = 0 end
				needle.Position = UDim2.new(math.clamp(tension, 0, 1), -3, 0, -4)
				needle.Size = UDim2.new(0, surging and 12 or 7, 1, 8) -- surge = fat needle
				progressFill.BackgroundColor3 = progress < 0.35 and Color3.fromRGB(235, 183, 86)
					or progress < 0.7 and Color3.fromRGB(235, 150, 84) or Color3.fromRGB(120, 235, 140)
				needle.BackgroundColor3 = tension > 0.82 and Color3.fromRGB(235, 94, 83)
					or (tension >= 0.35 and tension <= 0.75) and Color3.fromRGB(140, 255, 160)
					or Color3.fromRGB(255, 255, 255)
				progressFill.Size = UDim2.new(progress, 0, 1, 0)
				if surging and not wasSurging then SND.play("verb", "surge") end
				wasSurging = surging
				local pace = fightTime > 0.4 and (greenTime / fightTime) or 0
				settings._qualityLabel.Text = "Quality pace: " .. (pace >= 0.62 and "PERFECT"
					or pace >= 0.45 and "Great" or pace >= 0.3 and "Okay" or "Sloppy - hold the green!")
				settings._fightLabel.Text = string.format("LAND IT  %.1f%%  ·  ", progress * 100)
					.. (tension > 0.82 and "DANGER - EASE OFF!"
						or tension >= 0.35 and tension <= 0.75 and "SAFE ZONE" or "TOO LOOSE - PULL")
				timingTitle.Text = surging and ("IT'S SURGING - EASE OFF!  ·  " .. stage)
					or fightTime < 1.6 and ((tier.label or "Fish") .. " on the line! Hold REEL - keep tension green")
					or warning and ("It's about to run...  ·  " .. stage)
					or reeling and ("Pulling... watch the tension!  ·  " .. stage)
					or ("HOLD REEL to pull - keep tension in the green!  ·  " .. stage)
				if snapTime > (tonumber(tier.snap) or 0.45) then
					SND.play("verb", "snap")
					actionRemote:FireServer("reel", -1)
					setPhase("idle")
					return
				end
				if progress >= 1 then
					local frac = fightTime > 0 and (greenTime / fightTime) or 0
					local score = frac >= 0.62 and 0.5 or frac >= 0.45 and 0.42
						or frac >= 0.3 and 0.34 or 0.16
					actionRemote:FireServer("reel", score)
					setPhase("idle")
					return
				end
				if fightTime > (tonumber(tier.limit) or 11) then
					actionRemote:FireServer("reel", -1)
					setPhase("idle")
					return
				end
			end
		end)
	end
end

local function beginCharge()
	if anyPanelOpen() or phase ~= "idle" or charging then return end
	charging = true
	SND.play("verb", "charge")
	chargeStartedAt = os.clock()
	castFrame.Visible = true
	if shortLayout then
		castFrame.Size = UDim2.new(0.52, 0, 0, 84)
		castFrame.Position = UDim2.new(0.56, 0, 1, -226)
	else
		castFrame.Size = UDim2.new(0.92, 0, 0, 84)
		castFrame.Position = UDim2.new(0.5, 0, 1, -318)
	end
	task.spawn(function()
		while charging and phase == "idle" do
			castPower, castAim = chargeValues(os.clock() - chargeStartedAt)
			powerFill.Size = UDim2.new(castPower, 0, 1, 0)
			powerFill.BackgroundColor3 = (castPower >= 0.46 and castPower <= 0.73)
				and Color3.fromRGB(255, 215, 90) or Color3.fromRGB(86, 191, 235)
			aimMarker.Position = UDim2.new(0.5 + castAim * 0.46, -4, 0, -3)
			local distStuds = 7 + castPower * 13
			settings._castInfo.Text = string.format("Power %.1f%%  ·  ", castPower * 100)
				.. string.format("%.1f", distStuds) .. " studs"
				.. ((distStuds >= 13 and distStuds <= 16.5) and "  ·  DEEP WATER!" or "")
			task.wait()
		end
	end)
end
local function releaseCharge()
	if not charging then return end
	charging = false
	castFrame.Visible = false
	if phase ~= "idle" then return end
	castAnimAt = os.clock()
	SND.play("verb", "cast")
	task.delay(0.65, function() SND.play("verb", "splash") end)
	actionRemote:FireServer("cast", { power = castPower, aim = castAim })
end
castButton.MouseButton1Down:Connect(beginCharge)
if castButton.MouseButton1Up then castButton.MouseButton1Up:Connect(function() if charging then releaseCharge() end end) end
reelButton.MouseButton1Down:Connect(function() if phase == "bite" then reeling = true; SND.play("verb", "reel") end end)
if reelButton.MouseButton1Up then reelButton.MouseButton1Up:Connect(function() reeling = false end) end
-- Bobby standard: cast/reel = hold Left Mouse; E only for hold prompts.
-- Buttons remain for mobile tap/hold. Release anywhere ends charge/reel.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if phase == "idle" then beginCharge()
		elseif phase == "bite" then reeling = true end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		if charging then releaseCharge() end
		reeling = false
	end
end)
-- W2 adversarial release paths: sliding off the mobile button, touch
-- cancel, or dying mid-charge/mid-fight must never leave a stuck hold.
if castButton.MouseLeave then
	castButton.MouseLeave:Connect(function() if charging then releaseCharge() end end)
end
if reelButton.MouseLeave then
	reelButton.MouseLeave:Connect(function() reeling = false end)
end
pcall(function()
	if UserInputService.TouchEnded then
		UserInputService.TouchEnded:Connect(function()
			if charging then releaseCharge() end
			reeling = false
		end)
	end
end)

---------------------------------------------------------------- drive HUD (round 5 skiff)
-- One table (client local budget). Server owns movement; this streams
-- WASD/arrows + Space brake (PC) and pedals/steer buttons (touch) at
-- ~7/sec while driving, plus EXIT. CAST/REEL stay live for boat fishing.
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
		"SS Sunny is moored decoration\nFish from the pier spots", 13,
		Color3.fromRGB(235, 244, 250), Enum.TextXAlignment.Center)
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
	pedal("DriveLeftBtn", "MOORED", UDim2.new(0, 84, 0, 84), UDim2.new(0, 16, 1, -196), NAVY2, "left")
	pedal("DriveRightBtn", "MOORED", UDim2.new(0, 84, 0, 84), UDim2.new(0, 112, 1, -196), NAVY2, "right")
	pedal("DriveGasBtn", "MOORED", UDim2.new(0, 104, 0, 84), UDim2.new(1, -228, 1, -196), Color3.fromRGB(46, 165, 95), "gas")
	pedal("DriveBrakeBtn", "MOORED", UDim2.new(0, 104, 0, 84), UDim2.new(1, -116, 1, -196), Color3.fromRGB(196, 118, 28), "brakeRev")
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
			DRIVE.keys, DRIVE.touch = {}, {} -- never sail on stuck keys
		end)
	end
end)
function DRIVE.update(dt)
	-- Jan 1 (Bobby): boat is moored decoration -- drive HUD hard off,
	-- never stream DriveInput, whatever stale state arrives.
	DRIVE.driving, DRIVE.riding, DRIVE.speed = false, false, 0
	if DRIVE.root then DRIVE.root.Visible = false end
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
pcall(function() RunService.Heartbeat:Connect(function(dt) DRIVE.update(dt) end) end)
settings._drive = DRIVE -- refresh() below feeds vehicle state in

local function cancelVerbOnDeath()
	if charging then charging = false; castFrame.Visible = false end
	reeling = false
	fightToken = fightToken + 1 -- stop the fight loop; server closes the cast
	if phase == "bite" or phase == "nibble" or phase == "casting" then
		phase = "idle"
		castButton.Visible = true
		castButton.Text = "HOLD CAST\n(Left Mouse)"
		castButton.BackgroundColor3 = Color3.fromRGB(78, 161, 225)
		reelButton.Visible = false
		timingFrame.Visible = false
	end
end
local function hookDeath(character)
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if hum and hum.Died then hum.Died:Connect(cancelVerbOnDeath) end
end
hookDeath(player.Character)
player.CharacterAdded:Connect(hookDeath)
player.CharacterRemoving:Connect(cancelVerbOnDeath)

---------------------------------------------------------------- objective marker + line to bobber
local marker = Instance.new("WedgePart")
marker.Name = "ObjectiveMarker"
marker.Size = Vector3.new(1.6, 2.6, 1.6)
marker.Color = GOLD
marker.Material = Enum.Material.Neon
marker.Anchored = true
marker.CanCollide = false
marker.CanQuery = false
marker.CanTouch = false
marker.CastShadow = false
marker.Transparency = 1 -- hidden until first objective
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
markerRing.CanTouch = false
markerRing.CastShadow = false
markerRing.Transparency = 1 -- hidden until first objective
markerRing.Parent = Workspace
-- two-segment line with a natural sag (tip -> droop point -> bobber);
-- plain parts, no Beam/attachments to misalign across rigs
local function makeLinePart(name)
	local lp = Instance.new("Part")
	lp.Name = name
	lp.Size = Vector3.new(0.07, 0.07, 1)
	lp.Color = Color3.fromRGB(245, 250, 255)
	lp.Material = Enum.Material.SmoothPlastic
	lp.Transparency = 1
	lp.Anchored = true
	lp.CanCollide = false
	lp.CanQuery = false
	lp.CanTouch = false
	lp.CastShadow = false
	lp.Parent = Workspace
	return lp
end
local linePart = makeLinePart("RodLine")
local linePart2 = makeLinePart("RodLine2")

---------------------------------------------------------------- gates
local function applyGates(unlocked)
	local gates = Workspace:FindFirstChild("Gates")
	if not gates then return end
	for _, def in ipairs(AREAS) do
		local gate = gates:FindFirstChild("Gate_" .. def.id)
		if gate then
			local open = unlocked and unlocked[def.id]
			gate.CanCollide = not open
			gate.CanQuery = not open -- invisible open gate must not block camera
			gate.Transparency = open and 0.88 or 0.38
			gate.Color = open and Color3.fromRGB(80, 255, 150) or Color3.fromRGB(235, 119, 86)
			local gui2 = gate:FindFirstChildOfClass("BillboardGui")
			if gui2 then gui2.Enabled = not open end -- no stale unlock-cost sign
		end
	end
end

---------------------------------------------------------------- refresh
refresh = function(data)
	lastState = data
	-- panel signature (PW lesson): an open WORKERS panel must not go
	-- stale after HIRE/UPGRADE -- rebuild only when its inputs change
	do
		local ref = settings._ref
		if ref and ref.workerPanel and ref.workerPanel.Visible and ref.refreshWorkers then
			local sig = tostring(data.helper or 0) .. "|" .. tostring(data.helperCost or "")
				.. "|" .. tostring(data.coins or 0)
			if sig ~= ref._workerSig then ref._workerSig = sig; ref.refreshWorkers() end
		elseif ref then
			ref._workerSig = nil -- next open rebuilds fresh, then sig-gates
		end
	end
	-- Jan 1 (Bobby): boat decorative only -- drive HUD permanently off
	if settings._drive then settings._drive.driving = false; settings._drive.riding = false; settings._drive.speed = 0 end
	coinsLabel.Text = fmt(data.coins)
	levelLabel.Text = tostring(data.level or 1)
	toolLabel.Text = (data.toolName or "Fishing Rod")
		.. ((data.prestige or 0) > 0 and ("  · Legend x" .. data.prestige) or "")
	local capacity = data.capacity or 8
	local carry = data.carry or 0
	carryLabel.Text = "Basket " .. carry .. "/" .. capacity .. "  (worth " .. fmt(data.carryValue) .. ")"
	local carryFrac = capacity > 0 and math.clamp(carry / capacity, 0, 1) or 0
	carryFill.Size = UDim2.new(carryFrac, 0, 1, 0)
	carryFill.BackgroundColor3 = carryFrac >= 1 and Color3.fromRGB(255, 85, 85) or Color3.fromRGB(86, 191, 235)
	local xpNext = data.xpNext or data.xpNeed or 50
	local xpFrac = xpNext > 0 and math.clamp((data.xp or 0) / xpNext, 0, 1) or 0
	xpFill.Size = UDim2.new(xpFrac, 0, 1, 0)
	xpLabel.Text = "XP " .. fmt(data.xp) .. " / " .. fmt(xpNext)
		.. "   ·   Fish caught: " .. fmt(data.total)
		.. "   ·   Lifetime: " .. fmt(data.lifetime) .. " coins"

	-- combo meter
	local combo = data.combo or 0
	comboPanel.Visible = settings.combo and combo > 0
	if combo > 0 then
		comboLabel.Text = combo .. " CATCH STREAK  x" .. string.format("%.2f", data.comboMult or 1)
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
		questDetail.Text = "Quest " .. (data.quest.idx or 1) .. ": " .. (data.quest.text or "")
			.. "\nProgress " .. fmt(data.quest.prog) .. "/" .. fmt(data.quest.goal)
			.. "  ·  Reward " .. fmt(data.quest.reward) .. " coins"
	else
		questPanel.Visible = false
		questDetail.Text = "All quests complete - you are a true Fishing Legend!"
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
			:gsub("HOLD Left Mouse", "HOLD CAST"):gsub("Left Mouse", "CAST button")
	end
	objectiveLabel.TextTruncate = Enum.TextTruncate.AtEnd
	updateRewards(data)
	local zoneNames = { start = "Sunny Pier", sunset = "Sunset Dock", deep = "Deep Sea Platform" }
	-- Next-goal HUD always (server nextGoal); bonus/event rides after it.
	local goalText = data.nextGoal or ""
	if data.eventActive or data.goldenHour then
		bonusLabel.Text = goalText .. "  |  " .. string.upper(data.eventName or "Golden Hour") .. "!"
		bonusLabel.TextColor3 = Color3.fromRGB(255, 190, 80)
	elseif data.bonusArea then
		bonusLabel.Text = goalText .. "  |  Bonus x2: " .. (zoneNames[data.bonusArea] or tostring(data.bonusArea))
		bonusLabel.TextColor3 = GOLD
	else
		bonusLabel.Text = goalText
		bonusLabel.TextColor3 = Color3.fromRGB(170, 255, 190)
	end
	bonusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	bonusLabel.Visible = bonusLabel.Text ~= ""
	objectivePanel.Size = UDim2.new(0, 238, 0, bonusLabel.Visible and 96 or 76)
	-- Crew D: chip was STEP 1 -> 3 -> 4 (never 2, no verb). Now it
	-- names the first-5-minutes loop: CAST -> SELL -> BUY ROD.
	local upg = data.upgrades or {}
	local upgSum = (upg.rod or 0) + (upg.basket or 0) + (upg.luck or 0)
		+ (upg.speed or 0) + (upg.value or 0)
	-- Crew D: chip verb follows the server objective, so after 1 fish
	-- it reads CAST (objective: catch 1 more), not a premature SELL.
	local obj = data.objective or ""
	settings._stepLabel.Text = (carry >= capacity and "BASKET FULL · SELL!")
		or ((data.total or 0) == 0 and "STEP 1 · CAST")
		or (obj:sub(1, 5) == "Catch" and "STEP 1 · CAST")
		or (obj:sub(1, 4) == "Sell" or obj:sub(1, 4) == "Nice") and "STEP 2 · SELL"
		or (upgSum == 0 and (data.coins or 0) >= 35 and "STEP 3 · BUY ROD 35c")
		or (carry > 0 and "STEP 2 · SELL")
		or "CAST · SELL · UPGRADE"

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
				and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(125, 72, 62)
		end
	end
	for _, def in ipairs(AREAS) do
		local row = rows[def.id]
		if data.unlocked and data.unlocked[def.id] then
			row.pipLbl.Text = "OPEN - walk through the arch!"
			row.button.Text = "Unlocked"
			row.button.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
		else
			row.pipLbl.Text = "LOCKED"
			row.button.Text = fmt(def.cost) .. " coins"
			row.button.BackgroundColor3 = (data.coins or 0) >= def.cost
				and Color3.fromRGB(186, 102, 22) or Color3.fromRGB(125, 72, 62)
		end
	end
	local helperLevel = data.helper or 0
	local hCost = data.helperCost or helperCostOf(helperLevel)
	helperRow.pipLbl.Text = helperLevel > 0 and ("Lv " .. helperLevel .. "/10  " .. pips(helperLevel, 10))
		or "Not hired yet - he fishes while you fish"
	if not hCost then
		helperRow.button.Text = "MAX"
		helperRow.button.BackgroundColor3 = Color3.fromRGB(95, 95, 105)
	else
		helperRow.button.Text = (helperLevel > 0 and "Upgrade " or "Hire ") .. fmt(hCost)
		helperRow.button.BackgroundColor3 = (data.coins or 0) >= hCost
			and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(125, 72, 62)
	end
	local prestige = data.prestige or 0
	local pLevel = data.prestigeLevel or 10
	local pNeed = data.prestigeNeed or 200000
	local pProg = data.prestigeProgress or 0
	prestigeRow.descLbl.Text = "Reset coins/upgrades/areas/level for +25% permanent fish value forever. "
		.. "Keeps helper, quests, achievements, collection. Needs Lv " .. pLevel
		.. " or " .. fmtFull(pNeed) .. " earned since last prestige (you: " .. fmtFull(pProg) .. ")"
	prestigeRow.pipLbl.Text = "Legend x" .. prestige .. " · fish value x"
		.. string.format("%.2f", data.prestigeMult or 1)
	if prestigeArmedAt == 0 then
		local eligible = (data.level or 1) >= pLevel or pProg >= pNeed
		prestigeRow.button.Text = eligible and "Prestige!" or "Prestige"
		prestigeRow.button.BackgroundColor3 = eligible
			and Color3.fromRGB(46, 180, 90) or Color3.fromRGB(130, 95, 160)
	end

	-- achievements + collection
	local earned = {}
	if type(data.achievements) == "table" then
		for _, id in ipairs(data.achievements) do earned[id] = true end
	end
	local achIds = { "first_catch", "catch_50", "catch_250", "catch_1000", "first_epic",
		"first_legendary", "perfect_10", "streak_15", "species_12", "helper_3",
		"prestige_1", "lifetime_50k", "perfect_25", "species_21", "mythic_1" }
	for i, name in ipairs(ACHIEVEMENT_NAMES) do
		local got = earned[achIds[i]] == true
		-- Crew D: show x/goal progress, not just LOCKED (server
		-- achievementProgress, same order; absent on minimal state).
		local ap = type(data.achievementProgress) == "table" and data.achievementProgress[i]
		local prog = (type(ap) == "table" and ap[1] and ap[2])
			and ("  " .. ap[1] .. "/" .. ap[2]) or ""
		achievementLabels[i].Text = (got and "★ DONE  " or "○ LOCKED  ") .. name .. prog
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
		settings._trophyLine.Text = "TROPHY WALL: " .. (r8.trophySpecies or 0) .. "/" .. (r8.trophySpeciesTotal or 21)
			.. " species · " .. (r8.trophyAch or 0) .. "/" .. (r8.trophyAchTotal or 15) .. " achievements"
			.. "\nLegendary x" .. (r8.trophyLegendary or 0) .. " · Mythic x" .. (r8.trophyMythic or 0)
			.. " · Legend x" .. (r8.trophyPrestige or 0) .. " · " .. string.upper(r8.dayPhase or "golden")
	end
	local collection = type(data.collection) == "table" and data.collection or {}
	local collN = data.collectionTotal or 0
	-- W2 in-world collection reward: mounted trophies appear on the bait-shop
	-- west wall (above the collection board) at 3/6/10/15/21 species.
	-- Client-local (your trophies, your view) - no server parts, no uploads.
	if settings._trophyCount ~= collN then
		settings._trophyCount = collN
		local folder = Workspace:FindFirstChild("ClientTrophies")
		if not folder then
			folder = Instance.new("Folder"); folder.Name = "ClientTrophies"; folder.Parent = Workspace
		end
		for _, child in ipairs(folder:GetChildren()) do child:Destroy() end
		local thresholds = { 3, 6, 10, 15, 21 }
		local trophyCols = { Color3.fromRGB(150, 200, 230), Color3.fromRGB(80, 170, 255),
			Color3.fromRGB(190, 110, 255), Color3.fromRGB(235, 188, 80), Color3.fromRGB(255, 130, 230) }
		for i, need in ipairs(thresholds) do
			if collN >= need then
				local tz = -31.5 + i * 1.9
				local plaque = Instance.new("Part")
				plaque.Name = "TrophyPlaque"; plaque.Size = Vector3.new(0.24, 1.5, 1.7)
				plaque.CFrame = CFrame.new(15.55, 8.05, tz)
				plaque.Color = Color3.fromRGB(102, 72, 44); plaque.Material = Enum.Material.Wood
				plaque.Anchored = true; plaque.CanCollide = false; plaque.CanQuery = false
				plaque.Parent = folder
				local fish = Instance.new("Part")
				fish.Name = "TrophyFish"; fish.Shape = Enum.PartType.Ball
				fish.Size = Vector3.new(0.5, 0.85, 1.9)
				fish.CFrame = CFrame.new(15.85, 8.05, tz)
				fish.Color = trophyCols[i]; fish.Material = Enum.Material.SmoothPlastic
				fish.Anchored = true; fish.CanCollide = false; fish.CanQuery = false
				fish.Parent = folder
				local tail = Instance.new("WedgePart")
				tail.Name = "TrophyTail"; tail.Size = Vector3.new(0.36, 0.95, 0.7)
				tail.CFrame = CFrame.new(15.85, 8.05, tz + 1.2) * CFrame.Angles(0, math.pi, 0)
				tail.Color = trophyCols[i]; tail.Material = Enum.Material.SmoothPlastic
				tail.Anchored = true; tail.CanCollide = false; tail.CanQuery = false
				tail.Parent = folder
			end
		end
	end
	-- R8 trophy mounts: every species (found = rarity colour, locked =
	-- grey silhouette) + one cup per achievement, inside the server
	-- trophy-wall frame on the bait-shop west wall. Client-local only.
	local trophyKey8 = collN .. "/" .. (data.achievementCount or 0)
	if settings._trophyKey8 ~= trophyKey8 then
		settings._trophyKey8 = trophyKey8
		local folder = Workspace:FindFirstChild("ClientTrophies")
		if not folder then
			folder = Instance.new("Folder"); folder.Name = "ClientTrophies"; folder.Parent = Workspace
		end
		for _, child in ipairs(folder:GetChildren()) do
			if string.sub(child.Name, 1, 7) == "R8Mount" then child:Destroy() end
		end
		local function mount(name, size, pos, color, shape, transp)
			local p = Instance.new("Part")
			p.Name = name; p.Size = size; p.CFrame = CFrame.new(pos)
			p.Color = color; p.Material = Enum.Material.SmoothPlastic
			if shape then p.Shape = shape end
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false
			p.CanTouch = false; p.CastShadow = false; p.Transparency = transp or 0
			p.Parent = folder
			return p
		end
		for i, sp in ipairs(SPECIES) do
			local col = (i - 1) % 11
			local row = math.floor((i - 1) / 11)
			local mz = -32.2 + col * 1.22
			local my = 5.95 - row * 1.15
			local found = (collection[sp[1]] or 0) > 0
			local colr = found and RARITY_COLORS[sp[2]] or Color3.fromRGB(90, 100, 112)
			mount("R8MountPlaque", Vector3.new(0.18, 0.95, 1.05),
				Vector3.new(15.62, my, mz), Color3.fromRGB(102, 72, 44))
			mount("R8MountFish", Vector3.new(0.42, 0.55, 0.95),
				Vector3.new(15.92, my, mz), colr, Enum.PartType.Ball, found and 0 or 0.45)
		end
		for i = 1, math.min(data.achievementCount or 0, 15) do
			local mz = -32.2 + (i - 1) * 0.88
			mount("R8MountCup", Vector3.new(0.55, 0.6, 0.55),
				Vector3.new(15.9, 7.15, mz), Color3.fromRGB(235, 190, 85), Enum.PartType.Ball)
			mount("R8MountCupStem", Vector3.new(0.2, 0.42, 0.2),
				Vector3.new(15.9, 6.72, mz), Color3.fromRGB(196, 156, 84))
		end
	end
	local collGoal = collN < 10 and "next goal 10" or collN < 12 and "next goal 12"
		or collN < 15 and "next goal 15" or collN < 21 and "next goal 21 - complete it!"
		or "COMPLETE!"
	collectionHead.Text = "— FISH COLLECTION " .. collN .. "/21 · " .. collGoal .. " —"
	for i, sp in ipairs(SPECIES) do
		local count = collection[sp[1]] or 0
		local tag = ({ Common = "[C]", Rare = "[R] *", Epic = "[E] **",
			Legendary = "[L] ***", Mythic = "[M] ****" })[sp[2]] or ""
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
				row.button.BackgroundColor3 = settings[k] and Color3.fromRGB(32, 138, 76) or Color3.fromRGB(110, 110, 120)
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
		showBanner(msg.text, msg.sub)
		burst(playerPos(), GOLD, 30, 13, true)
	elseif msg.kind == "achievement" then
		burst(playerPos(), GOLD, 36, 14, true)
	elseif msg.kind == "levelup" then
		burst(playerPos(), SKY, 36, 14, true)
	elseif msg.kind == "fx" then
		handleFx(msg)
	elseif msg.kind == "fish" and type(msg.phase) == "string" then
		setPhase(msg.phase, msg.fight)
	elseif msg.kind == "catch" then
		showCatch(msg)
		-- W2 celebration tiers: PERFECT confetti, Rare ring, Epic+ double
		-- burst (second wave delayed), new species = gold trophy burst.
		if msg.quality == "PERFECT!" then burst(playerPos(), GOLD, 34, 14, true) end
		if msg.rarity == "Rare" then burst(playerPos(), RARITY_COLORS.Rare, 20, 11, false) end
		if msg.rarity == "Epic" or msg.rarity == "Legendary" or msg.rarity == "Mythic" then
			burst(playerPos(), RARITY_COLORS[msg.rarity], 44, 16, true)
			local rarityColor = RARITY_COLORS[msg.rarity]
			task.delay(0.35, function() burst(playerPos(), rarityColor, 30, 13, true) end)
			if msg.rarity ~= "Epic" then
				task.delay(0.7, function() burst(playerPos(), GOLD, 36, 15, true) end)
			end
		end
		if msg.newSpecies then
			task.delay(0.2, function() burst(playerPos(), GOLD, 26, 12, true) end)
		end
	end
end)

---------------------------------------------------------------- arm animation + marker/line
local curR = { x = 0, z = 0 }
local curL = { x = 0, z = 0 }
local curWaist = 0
local poseBlend = 0 -- 0 = Animator owns idle/walk, 1 = rod pose layered on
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
	motors.animator = motors.humanoid and motors.humanoid:FindFirstChildOfClass("Animator")
	if not motors.right then -- late-streaming / constraint rigs: recursive lookup
		for _, d in ipairs(character:GetDescendants()) do
			if d:IsA("Motor6D") or d.ClassName == "AnimationConstraint" then
				if d.Name == "RightShoulder" or d.Name == "Right Shoulder" then motors.right = d
				elseif d.Name == "LeftShoulder" or d.Name == "Left Shoulder" then motors.left = d
				elseif d.Name == "Waist" and not motors.waist then motors.waist = d end
			end
		end
	end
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
	poseBlend = 0
end)

-- Layer pose offsets onto the Animator's Transform in PreSimulation
-- (after the Animator writes; absolute writes replace walk/idle).
-- +X shoulder = arm raised forward; waist +X leans back (lean is -X).
local poseEvent = RunService.PreSimulation or RunService.Stepped
poseEvent:Connect(function()
	if poseBlend <= 0.01 then return end -- idle/walk belong to the Animator
	if motors.animator and motors.animator.EvaluationThrottled then return end
	if motors.right then
		motors.right.Transform = CFrame.Angles(curR.x * poseBlend, 0, curR.z * poseBlend)
			* motors.right.Transform
	end
	if motors.left then
		motors.left.Transform = CFrame.Angles(curL.x * poseBlend, 0, curL.z * poseBlend)
			* motors.left.Transform
	end
	if motors.waist then
		motors.waist.Transform = CFrame.Angles(curWaist * poseBlend, 0, 0)
			* motors.waist.Transform
	end
end)
RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt or 0.016, 0.1)
	local t = os.clock()
	local character = player.Character
	if character ~= animCharacter or (character and not motors.right) then
		animCharacter = character
		findMotors(character)
		curR, curL, curWaist = { x = 0, z = 0 }, { x = 0, z = 0 }, 0
		poseBlend = 0
	end
	-- target arm poses (+X = raise forward, z = sideways; round-4 sign fix)
	local targetR = { x = 0.18 + math.sin(t * 1.6) * 0.07, z = 0.08 }
	local targetL = { x = 0.1 + math.sin(t * 1.6 + 1) * 0.07, z = -0.08 }
	local targetWaist = -math.sin(t * 1.6) * 0.02
	local humanoid = motors.humanoid
	local walking = humanoid and humanoid.MoveDirection and humanoid.MoveDirection.Magnitude > 0.1
	if walking and phase == "idle" then
		local swing = math.sin(t * 9) * 0.34
		targetR.x = 0.25 - swing * 0.55 -- rod hand swings less
		targetL.x = swing
		targetWaist = -math.sin(t * 9) * 0.045
	end
	local castP = (t - castAnimAt) / 0.5
	local poseActive = phase ~= "idle"
	if castP >= 0 and castP <= 1 then
		poseActive = true
		-- cast flick: wind back, then whip forward to +0.85
		if castP < 0.35 then
			local p = castP / 0.35
			targetR.x = 0.2 - 0.65 * p
			targetL.x = 0.15 - 0.4 * p
			targetWaist = 0.1 * p -- lean back on the wind-up
		else
			local p = (castP - 0.35) / 0.65
			local whip = math.sin(p * math.pi / 2)
			targetR.x = -0.45 + 1.3 * whip -- peaks +0.85
			targetL.x = -0.25 + 0.87 * whip
			targetWaist = 0.1 - 0.17 * whip -- lean forward through the cast
		end
	elseif phase == "casting" then
		-- holding the rod, tip up, gentle bend sway
		targetR.x = 0.92 + math.sin(t * 1.35) * 0.07
		targetR.z = 0.16
		targetL.x = 0.62 + math.sin(t * 1.35 + 0.4) * 0.05
		targetL.z = -0.3
		targetWaist = -0.07
	elseif phase == "bite" then
		-- reel crank: right arm circles fast, left grips the rod
		targetR.x = 0.95 + math.sin(t * 15) * 0.38
		targetR.z = 0.2 + math.cos(t * 15) * 0.34
		targetL.x = 0.78
		targetL.z = -0.32
		targetWaist = -0.12 - math.sin(t * 15) * 0.03
	elseif t - lastCatchAt < 0.7 then
		poseActive = true
		-- catch lift: rod arm high (+2.1 at peak)
		local p = 1 - (t - lastCatchAt) / 0.7
		targetR.x = 0.4 + p * 1.7
		targetL.x = 0.5 + p * 0.7
		targetWaist = p * 0.08
	end
	poseBlend = math.clamp(poseBlend + (poseActive and dt * 8 or -dt * 5), 0, 1)
	local k = math.clamp(dt * 11, 0, 1)
	curR.x = curR.x + (targetR.x - curR.x) * k
	curR.z = curR.z + (targetR.z - curR.z) * k
	curL.x = curL.x + (targetL.x - curL.x) * k
	curL.z = curL.z + (targetL.z - curL.z) * k
	curWaist = curWaist + (targetWaist - curWaist) * k

	-- objective marker bob/spin
	local data = lastState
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

	-- fishing line: rod tip -> bobber
	local showLine = false
	if (phase == "casting" or phase == "bite") and data and type(data.workPos) == "table" and character then
		local tool = character:FindFirstChild("Fishing Rod")
		local tip = tool and tool:FindFirstChild("Tip")
		if tip then
			local a = tip.Position
			local b = Vector3.new(tonumber(data.workPos.x) or 0, (tonumber(data.workPos.y) or 0) + 0.7,
				tonumber(data.workPos.z) or 0)
			local len = (b - a).Magnitude
			if len > 0.5 then
				-- sag more while waiting, pull taut on the bite
				local sag = (phase == "bite") and 0.25 or math.min(2.2, len * 0.16)
				local mid = (a + b) / 2 - Vector3.new(0, sag, 0)
				local len1 = (mid - a).Magnitude
				local len2 = (b - mid).Magnitude
				linePart.Size = Vector3.new(0.07, 0.07, len1)
				linePart.CFrame = CFrame.lookAt((a + mid) / 2, mid)
				linePart2.Size = Vector3.new(0.07, 0.07, len2)
				linePart2.CFrame = CFrame.lookAt((mid + b) / 2, b)
				showLine = true
			end
		end
	end
	linePart.Transparency = showLine and 0.25 or 1
	linePart2.Transparency = showLine and 0.25 or 1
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

---------------------------------------------------------------- REFERENCE UI (worker D, frat-tycoon bar, no copy/theme)
-- Top-right objective card + minimap, left icon rail, green arrow
-- trail, NPC dialogue (name+text+next/skip, NO portrait), worker
-- hire/manage cards (stars/speed/skill/stamina/wage/hire/fire/
-- assign), shop tabs+search. All panels hidden at spawn.
-- (function scope: client chunk is at the 200-local register cap)
;(function()
	local REF = { hired = {}, dialogue = nil, lineIdx = 1, typeToken = 0,
		npcCooldown = {}, arrows = {} }
	settings._ref = REF
	-- top-right objective card + minimap (below side buttons)
	local card = panel(gui, "ObjectiveCard", UDim2.new(0, 150, 0, 122),
		UDim2.new(1, -162, 0, 348), Color3.fromRGB(18, 28, 48), 0.06)
	-- Crew-C declutter: ONE objective display (left panel, step+bonus).
	-- Card keeps only distance + minimap; no repeated step/objective.
	makeLabel(card, "CardHead", UDim2.new(1, -12, 0, 20), UDim2.new(0, 6, 0, 3),
		"MAP", 14, GOLD, Enum.TextXAlignment.Center)
	REF.cardDist = makeLabel(card, "CardDist", UDim2.new(1, -12, 0, 18), UDim2.new(0, 6, 0, 24),
		"", 13, Color3.fromRGB(140, 255, 170), Enum.TextXAlignment.Center)
	local map = panel(card, "Minimap", UDim2.new(0, 110, 0, 68), UDim2.new(0.5, -55, 0, 46),
		Color3.fromRGB(52, 128, 178), 0.05)
	REF.mapDots = {}
	for _, spec in ipairs({ { "player", Color3.fromRGB(255, 255, 255) },
			{ "target", Color3.fromRGB(90, 255, 140) }, { "market", GOLD } }) do
		local dot = panel(map, "Dot_" .. spec[1], UDim2.new(0, 7, 0, 7),
			UDim2.new(0.5, -3, 0.5, -3), spec[2], 0)
		rounded(dot, 4)
		REF.mapDots[spec[1]] = dot
	end
	local function mapPos(dot, x, z) -- pier x -32..32, z -42..178
		dot.Position = UDim2.new(math.clamp((x + 32) / 64, 0.05, 0.9), -3,
			math.clamp((z + 42) / 220, 0.05, 0.88), -3)
	end
	mapPos(REF.mapDots.market, -19, -25)
	-- Crew-C declutter: left icon rail removed (duplicated right-side
	-- SHOP/GOALS/REWARDS/OPTIONS one-for-one).
	REF.rail = nil
	-- dialogue card: name + typewriter + next/skip (no portrait)
	local dlg = panel(gui, "DialogueCard", UDim2.new(0.92, 0, 0, 104),
		UDim2.new(0.5, 0, 1, -252), Color3.fromRGB(16, 26, 48), 0.04)
	dlg.AnchorPoint = Vector2.new(0.5, 0)
	local dlgCap = Instance.new("UISizeConstraint")
	dlgCap.MaxSize = Vector2.new(560, 104); dlgCap.Parent = dlg
	dlg.Visible = false; dlg.ZIndex = 14
	REF.dlgName = makeLabel(dlg, "DlgName", UDim2.new(1, -24, 0, 22), UDim2.new(0, 14, 0, 6),
		"", 16, GOLD)
	REF.dlgName.ZIndex = 15
	REF.dlgText = makeLabel(dlg, "DlgText", UDim2.new(1, -24, 0, 44), UDim2.new(0, 14, 0, 30),
		"", 16, Color3.fromRGB(255, 248, 232))
	REF.dlgText.TextWrapped = true; REF.dlgText.ZIndex = 15
	REF.dlgText.TextYAlignment = Enum.TextYAlignment.Top
	local function dlgBtn(text, x, col)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, 92, 0, 36); b.Position = UDim2.new(1, x, 1, -42)
		b.BackgroundColor3 = col; b.Text = text; b.TextSize = 15
		b.Font = Enum.Font.GothamBold; b.TextColor3 = Color3.fromRGB(255, 255, 255)
		b.TextStrokeTransparency = 0.55; b.BorderSizePixel = 0
		b.AutoButtonColor = true; b.ZIndex = 15; b.Parent = dlg
		rounded(b, 10); stroke(b, Color3.fromRGB(10, 22, 36), 2.2)
		return b
	end
	local nextBtn = dlgBtn("NEXT", -200, Color3.fromRGB(34, 158, 92))
	local skipBtn = dlgBtn("SKIP", -100, Color3.fromRGB(150, 110, 70))
	local function typeLine(text)
		REF.typeToken += 1
		local token = REF.typeToken
		REF.dlgText.Text = ""
		task.spawn(function()
			for i = 1, #text do
				if REF.typeToken ~= token or not dlg.Visible then return end
				REF.dlgText.Text = string.sub(text, 1, i)
				task.wait(settings.reducedMotion and 0 or 0.018)
			end
		end)
	end
	local function closeDialogue()
		dlg.Visible = false; REF.dialogue = nil; REF.typeToken += 1
	end
	nextBtn.MouseButton1Click:Connect(function()
		if not REF.dialogue then return end
		local full = REF.dialogue.lines[REF.lineIdx]
		if REF.dlgText.Text ~= full then
			REF.typeToken += 1; REF.dlgText.Text = full; return
		end
		REF.lineIdx += 1
		if REF.lineIdx > #REF.dialogue.lines then closeDialogue()
		else typeLine(REF.dialogue.lines[REF.lineIdx]) end
	end)
	skipBtn.MouseButton1Click:Connect(closeDialogue)
	REF.npcs = {
		{ name = "Bait Keeper Bea", role = "Bait & Tackle", pos = Vector3.new(16.7, 2, -27.6),
			lines = { "Bait, rods, tall tales - all stocked, hon!",
				"Gold band on the cast meter. That's the secret nobody believes.",
				"Need a hand? WORKERS hires ONE deckhand (hire cost upfront, no wage) - he fishes the pier while you fish. Level him in WORKERS or SHOP." } },
		{ name = "Marta the Fishmonger", role = "Fish Market", pos = Vector3.new(-19, 2, -29.6),
			lines = { "Fresh fish! Sell on the green pad, I pay fair and fast.",
				"Epic fish? I pay Epic prices. Basket full is money waiting." } },
		{ name = "Old Salty Pete", role = "Sunny Pier", pos = Vector3.new(12.4, 2, 49.5),
			lines = { "Release in the gold band - deep water, better fish!",
				"Forty years, never snapped a line. Twice. Watch the shadows, lad." } },
	}
	-- worker hire/manage panel
	-- Crew D: ONE real deckhand (server rig + timer payout). The old
	-- 5 CREW PREVIEW cards were fake stats with a toast-only button.
	REF.candidates = {
		{ name = "Finn Doyle", role = "Caster", stars = 3, speed = 72, skill = 68, stamina = 76 },
	}
	local panel2 = panel(gui, "WorkersPanel", UDim2.new(0.94, 0, 0.9, 0),
		UDim2.new(0.5, 0, 0.5, 0), NAVY, 0.04)
	panel2.AnchorPoint = Vector2.new(0.5, 0.5)
	local cap2 = Instance.new("UISizeConstraint")
	cap2.MaxSize = Vector2.new(520, 560); cap2.MinSize = Vector2.new(300, 320)
	cap2.Parent = panel2
	panel2.Visible = false; panel2.ZIndex = 10
	REF.workerPanel = panel2
	makeLabel(panel2, "WorkersTitle", UDim2.new(1, -70, 0, 38), UDim2.new(0, 16, 0, 8),
		"DECKHAND - your pier helper", 20, GOLD).ZIndex = 11
	local closeB = Instance.new("TextButton")
	closeB.Size = UDim2.new(0, 44, 0, 40); closeB.Position = UDim2.new(1, -56, 0, 8)
	closeB.BackgroundColor3 = Color3.fromRGB(196, 64, 52); closeB.Text = "X"
	closeB.TextSize = 18; closeB.Font = Enum.Font.GothamBold
	closeB.TextColor3 = Color3.fromRGB(255, 255, 255); closeB.ZIndex = 11
	closeB.Parent = panel2; rounded(closeB, 9)
	closeB.MouseButton1Click:Connect(function() panel2.Visible = false end)
	REF.workerTab = "ALL"; REF.workerSearch = ""
	local tabBtns = {}
	for i, tab in ipairs({ "ALL", "HIRED" }) do
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, 76, 0, 34); b.Position = UDim2.new(0, 12 + (i - 1) * 82, 0, 52)
		b.BackgroundColor3 = tab == "ALL" and Color3.fromRGB(34, 158, 92) or Color3.fromRGB(72, 96, 120)
		b.Text = tab:upper(); b.TextSize = 13; b.Font = Enum.Font.GothamBold
		b.TextColor3 = Color3.fromRGB(255, 255, 255); b.TextStrokeTransparency = 0.55
		b.BorderSizePixel = 0; b.ZIndex = 11; b.Parent = panel2
		rounded(b, 10); stroke(b, Color3.fromRGB(10, 22, 36), 2)
		tabBtns[tab] = b
		b.MouseButton1Click:Connect(function()
			REF.workerTab = tab
			for t2, b2 in pairs(tabBtns) do
				b2.BackgroundColor3 = t2 == tab and Color3.fromRGB(34, 158, 92)
					or Color3.fromRGB(72, 96, 120)
			end
			REF.refreshWorkers()
		end)
	end
	local search = Instance.new("TextBox")
	search.Size = UDim2.new(1, -24, 0, 34); search.Position = UDim2.new(0, 12, 0, 94)
	search.PlaceholderText = "Search workers..."; search.Text = ""
	search.Font = Enum.Font.GothamBold; search.TextSize = 15
	search.TextColor3 = Color3.fromRGB(255, 248, 232)
	search.BackgroundColor3 = Color3.fromRGB(20, 36, 56)
	search.BorderSizePixel = 0; search.ZIndex = 11; search.Parent = panel2
	rounded(search, 10)
	search:GetPropertyChangedSignal("Text"):Connect(function()
		REF.workerSearch = string.lower(search.Text); REF.refreshWorkers()
	end)
	local list = Instance.new("ScrollingFrame")
	list.Size = UDim2.new(1, -20, 1, -146); list.Position = UDim2.new(0, 10, 0, 136)
	list.BackgroundTransparency = 1; list.BorderSizePixel = 0
	list.ScrollBarThickness = 7; list.CanvasSize = UDim2.new(0, 0, 0, 0)
	list.ZIndex = 11; list.Parent = panel2
	function REF.refreshWorkers()
		for _, c in ipairs(list:GetChildren()) do c:Destroy() end
		local y, shownWorkers = 0, 0
		for _, w in ipairs(REF.candidates) do
			local hired = (lastState and (lastState.helper or 0) > 0) and w == REF.candidates[1]
			local tabOk = REF.workerTab == "ALL"
				or (REF.workerTab == "HIRED" and hired) or w.role == REF.workerTab
			local searchOk = REF.workerSearch == ""
				or string.find(string.lower(w.name .. " " .. w.role), REF.workerSearch, 1, true)
			if tabOk and searchOk then
				shownWorkers += 1
				local row = panel(list, "WorkerCard", UDim2.new(1, -8, 0, 134),
					UDim2.new(0, 0, 0, y), NAVY2, 0.08)
				row.ZIndex = 11
				local stars = string.rep("\u{2605}", w.stars) .. string.rep("\u{2606}", 5 - w.stars)
				makeLabel(row, "WName", UDim2.new(0.58, 0, 0, 24), UDim2.new(0, 12, 0, 5),
					w.name .. "  " .. stars, 17, Color3.fromRGB(255, 255, 255)).ZIndex = 12
				local wRoleLbl = makeLabel(row, "WRole", UDim2.new(0.58, 0, 0, 44), UDim2.new(0, 12, 0, 29),
					hired and ("ON THE PIER - Deckhand Lv" .. tostring(lastState.helper) .. ", rod out, fishing for you. No wage: sells his catch ~every 20s while you fish (more at Sunset/Deep, x1.9/level).")
					or "One deckhand fishes your pier: hire cost upfront, NO wage. Sells his catch ~every 20s while you fish (~14c Lv1 here, more at Sunset/Deep, x1.9/level).", 13, GOLD)
				wRoleLbl.ZIndex = 12
				for bi, spec in ipairs({ { "SPEED", w.speed }, { "SKILL", w.skill }, { "STAMINA", w.stamina } }) do
					local by = 78 + (bi - 1) * 18
					makeLabel(row, "BarLbl", UDim2.new(0, 62, 0, 16), UDim2.new(0, 12, 0, by),
						spec[1], 11, SKY).ZIndex = 12
					local back = panel(row, "BarBack", UDim2.new(0.3, 0, 0, 11),
						UDim2.new(0, 78, 0, by + 2), Color3.fromRGB(18, 30, 46), 0.05)
					back.ZIndex = 12
					local fill = panel(back, "Fill", UDim2.new(spec[2] / 100, 0, 1, 0),
						UDim2.new(0, 0, 0, 0),
						spec[2] >= 80 and Color3.fromRGB(64, 220, 120)
						or spec[2] >= 60 and Color3.fromRGB(235, 191, 86)
						or Color3.fromRGB(255, 130, 80), 0)
					fill.ZIndex = 12
				end
				local function cardBtn(text, yy, col, fn, hh)
					local b = Instance.new("TextButton")
					b.Size = UDim2.new(0, 150, 0, hh or 40); b.Position = UDim2.new(1, -162, 0, yy)
					b.BackgroundColor3 = col; b.Text = text; b.TextSize = 15
					b.Font = Enum.Font.GothamBold
					b.TextColor3 = Color3.fromRGB(255, 255, 255)
					b.TextStrokeTransparency = 0.55; b.BorderSizePixel = 0
					b.AutoButtonColor = true; b.ZIndex = 12; b.Parent = row
					rounded(b, 11); stroke(b, Color3.fromRGB(10, 22, 36), 2.2)
					b.MouseButton1Click:Connect(fn)
					return b
				end
								wRoleLbl.TextWrapped = true
				if hired and not lastState.helperCost then
					cardBtn("MAX LEVEL", 14, Color3.fromRGB(95, 95, 105), function() end, 40)
					cardBtn("LEAVE", 62, Color3.fromRGB(96, 110, 140), function() panel2.Visible = false end, 36)
				elseif hired then
					cardBtn("UPGRADE " .. tostring(lastState.helperCost) .. "c", 14,
						Color3.fromRGB(64, 130, 220), function() actionRemote:FireServer("hire") end, 40)
					cardBtn("LEAVE", 62, Color3.fromRGB(96, 110, 140), function() panel2.Visible = false end, 36)
				else
					-- server toast is truth (afford/gate); no premature client toast
					cardBtn("HIRE DECKHAND " .. tostring((lastState and lastState.helperCost) or 4500) .. "c", 14,
						Color3.fromRGB(34, 158, 92), function() actionRemote:FireServer("hire") end, 40)
					cardBtn("LEAVE", 62, Color3.fromRGB(96, 110, 140), function() panel2.Visible = false end, 36)
				end
				y += 142
			end
		end
		if shownWorkers == 0 then -- empty-panel guard
			local empty = makeLabel(list, "WorkersEmpty", UDim2.new(1, -16, 0, 44), UDim2.new(0, 8, 0, 8),
				"No crew matches - clear the search or pick ALL.", 15,
				Color3.fromRGB(255, 244, 205), Enum.TextXAlignment.Center)
			empty.TextWrapped = true; empty.ZIndex = 12; y = 60
		end
		list.CanvasSize = UDim2.new(0, 0, 0, y)
	end
	REF.refreshWorkers()
	-- WORKERS side button (below OPTIONS)
	local workersBtn = sideButton("WorkersButton", "\u{2605} WORKERS", 284, Color3.fromRGB(34, 158, 92))
	workersBtn.TextSize = 13
	-- objective card sits below WORKERS button
	card.Position = UDim2.new(1, -162, 0, 412)
	workersBtn.MouseButton1Click:Connect(function()
		local was = panel2.Visible
		shop.Visible = false; questsPanel.Visible = false
		settingsPanel.Visible = false; rewardsPanel.Visible = false
		local pg = player:FindFirstChildOfClass("PlayerGui") -- Crew D one-modal
		if pg then for _, d in ipairs(pg:GetDescendants()) do
			if d.Name == "DeepHowToCard" or d.Name == "DialogueCard" then d.Visible = false end
		end end
		panel2.Visible = not was
		if panel2.Visible then REF.refreshWorkers() end
	end)
	-- shop tabs + search (management panel bar)
	do
		local groups = { UPGRADES = { rod = true, basket = true, luck = true, speed = true, value = true },
			AREAS = { sunset = true, deep = true },
			CREW = { helper = true, prestige = true } }
		local tab = "ALL"; local query = ""
		local shopEmpty = makeLabel(shopScroll, "ShopEmpty", UDim2.new(1, -16, 0, 44),
			UDim2.new(0, 8, 0, 0), "Nothing matches - clear the search.", 15,
			Color3.fromRGB(255, 244, 205), Enum.TextXAlignment.Center)
		shopEmpty.LayoutOrder = 999; shopEmpty.ZIndex = 12; shopEmpty.Visible = false
		local function applyFilter()
			local visibleCards = 0
			for _, c in ipairs(shopScroll:GetChildren()) do
				if c:IsA("Frame") and string.sub(c.Name, 1, 5) == "Card_" then
					local id = string.sub(c.Name, 6)
					local nameLbl = c:FindFirstChild("Name")
					local text = nameLbl and string.lower(nameLbl.Text) or id
					c.Visible = (tab == "ALL" or (groups[tab] and groups[tab][id]))
						and (query == "" or string.find(text, query, 1, true) ~= nil)
					if c.Visible then visibleCards += 1 end
				elseif c:IsA("TextLabel") and c.Name ~= "ShopEmpty" then
					c.Visible = tab == "ALL"
				end
			end
			shopEmpty.Visible = visibleCards == 0
		end
		local tabBtns2 = {}
		for i, tname in ipairs({ "ALL", "UPGRADES", "AREAS", "CREW" }) do
			local b = Instance.new("TextButton")
			b.Size = UDim2.new(0, 92, 0, 32)
			b.Position = UDim2.new(0, 12 + (i - 1) * 98, 0, 50)
			b.BackgroundColor3 = tname == "ALL" and Color3.fromRGB(26, 150, 170)
				or Color3.fromRGB(72, 96, 120)
			b.Text = tname; b.TextSize = 13; b.Font = Enum.Font.GothamBold
			b.TextColor3 = Color3.fromRGB(255, 255, 255); b.TextStrokeTransparency = 0.55
			b.BorderSizePixel = 0; b.ZIndex = 11; b.Parent = shop
			rounded(b, 10); stroke(b, Color3.fromRGB(10, 22, 36), 2)
			tabBtns2[tname] = b
			b.MouseButton1Click:Connect(function()
				tab = tname
				for t2, b2 in pairs(tabBtns2) do
					b2.BackgroundColor3 = t2 == tab and Color3.fromRGB(26, 150, 170)
						or Color3.fromRGB(72, 96, 120)
				end
				applyFilter()
			end)
		end
		local ss = Instance.new("TextBox")
		ss.Size = UDim2.new(1, -24, 0, 32); ss.Position = UDim2.new(0, 12, 0, 88)
		ss.PlaceholderText = "Search upgrades..."; ss.Text = ""
		ss.Font = Enum.Font.GothamBold; ss.TextSize = 15
		ss.TextColor3 = Color3.fromRGB(255, 248, 232)
		ss.BackgroundColor3 = Color3.fromRGB(20, 36, 56)
		ss.BorderSizePixel = 0; ss.ZIndex = 11; ss.Parent = shop
		rounded(ss, 10)
		ss:GetPropertyChangedSignal("Text"):Connect(function()
			query = string.lower(ss.Text); applyFilter()
		end)
		shopScroll.Position = UDim2.new(0, 10, 0, 128)
		shopScroll.Size = UDim2.new(1, -20, 1, -138)
	end
	-- arrow trail (helper = server deckhand rig)
	-- Flowing chevron trail (Bobby: arrows, not blocks)
	for i = 1, 10 do
		local wings = {}
		for w = 1, 2 do
			local a = Instance.new("Part"); a.Name = "ChevronTrail"
			a.Size = Vector3.new(0.5, 0.3, 1.9); a.Color = Color3.fromRGB(84, 235, 123)
			a.Material = Enum.Material.Neon; a.Anchored = true
			a.CanCollide = false; a.CanQuery = false; a.CanTouch = false
			a.CastShadow = false; a.Transparency = 1; a.Parent = Workspace
			wings[w] = a
		end
		REF.arrows[i] = wings
	end
	local clock = 0
	RunService.RenderStepped:Connect(function(dt)
		clock += dt or 0.016
		if clock < 0.25 then return end
		clock = 0
		local cam = Workspace.CurrentCamera
		local short = cam and cam.ViewportSize.Y < 500
		card.Visible = not short
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then return end
		local data = lastState
		-- objective text/step live on the left panel only
		mapPos(REF.mapDots.player, root.Position.X, root.Position.Z)
		local target
		if data and type(data.objectivePos) == "table" then
			target = Vector3.new(tonumber(data.objectivePos.x) or 0, 1,
				tonumber(data.objectivePos.z) or 0)
			mapPos(REF.mapDots.target, target.X, target.Z)
		end
		if not dlg.Visible and not anyPanelOpen() and not panel2.Visible then
			for _, npc in ipairs(REF.npcs) do
				if (root.Position - npc.pos).Magnitude < 11
					and tick() > (REF.npcCooldown[npc.name] or 0) then
					REF.npcCooldown[npc.name] = tick() + 90
					REF.dialogue = npc; REF.lineIdx = 1
					REF.dlgName.Text = npc.name .. "  -  " .. npc.role
					dlg.Visible = true
					typeLine(npc.lines[1])
					break
				end
			end
		end
		if REF.cardDist then
			REF.cardDist.Text = target and ((target - root.Position).Magnitude > 7
				and (math.floor((target - root.Position).Magnitude) .. "m away") or "HERE") or ""
		end
		if target then
			local dir = target - root.Position
			dir = Vector3.new(dir.X, 0, dir.Z)
			local dist = dir.Magnitude
			local flow = (os.clock() * 1.1) % 1
			for i, wings in ipairs(REF.arrows) do
				local d = 3 + ((i - 1) + flow) * 4.5
				if dist > 8 and d < dist - 2 and not anyPanelOpen() then
					local pos = root.Position + dir.Unit * d
					local base = CFrame.lookAt(Vector3.new(pos.X, 1.0, pos.Z),
						Vector3.new(target.X, 1.0, target.Z))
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
		end
		-- helper is the server deckhand rig (rod + sway on the pier); no client follower
			end)
end)()

-- DEEP-F HOW TO PLAY (glossy pill + responsive card, hidden at spawn;
-- Esc/backdrop panel handling already exists above). Function-scoped
-- for the 200-register cap. No economy/verb changes.
;(function()
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local player = Players.LocalPlayer
if not player then return end
local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
if not guiParent or guiParent:FindFirstChild("DeepFUI") then return end
local gui = Instance.new("ScreenGui"); gui.Name = "DeepFUI"; gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false; gui.Parent = guiParent
local INK = Color3.fromRGB(10, 22, 36)
local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o end
local function stroke(o, col, th) local st = Instance.new("UIStroke"); st.Color = col; st.Thickness = th or 3; st.Parent = o end
local function gloss(o, base)
  local g = Instance.new("UIGradient")
  g.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.new(math.min(base.R*1.5+0.14,1), math.min(base.G*1.5+0.14,1), math.min(base.B*1.5+0.14,1))),
    ColorSequenceKeypoint.new(0.48, Color3.new(math.min(base.R*1.12+0.03,1), math.min(base.G*1.12+0.03,1), math.min(base.B*1.12+0.03,1))),
    ColorSequenceKeypoint.new(0.52, Color3.new(base.R*0.92, base.G*0.92, base.B*0.92)),
    ColorSequenceKeypoint.new(1, Color3.new(base.R*0.62, base.G*0.62, base.B*0.62)),
  })
  g.Rotation = 90; g.Parent = o
  -- bubble motif seeded by label (no uniform sheen)
  local seed = 0
  for i = 1, #(o.Text or "") do seed += string.byte(o.Text, i) * i end
  g.Rotation = 70 + (seed % 4) * 13
  local j = (seed % 8) / 100
  for _, s in ipairs({{0.12,0.26,0.06+j,0.08},{0.08,0.17,0.18+j,0.05},{0.05,0.11,0.13+j,0.32}}) do
    local f = Instance.new("Frame"); f.Name = "ThemedGloss"
    f.Size = UDim2.new(s[1],0,s[2],0); f.Position = UDim2.new(s[3],0,s[4],0)
    f.BackgroundColor3 = Color3.fromRGB(225,250,255); f.BackgroundTransparency = 0.52
    f.BorderSizePixel = 0; f.Active = false; f.ZIndex = (o.ZIndex or 1) + 1; f.Parent = o
    corner(f, 999)
  end
end
local btn = Instance.new("TextButton"); btn.Name = "DeepHowToBtn"
btn.Size = UDim2.fromOffset(168, 52); btn.Position = UDim2.new(0, 12, 1, -196)
btn.BackgroundColor3 = Color3.fromRGB(32, 168, 120); btn.TextColor3 = Color3.fromRGB(255,255,255)
btn.Font = Enum.Font.GothamBlack; btn.TextSize = 18; btn.Text = "?  HOW TO PLAY"
btn.TextStrokeColor3 = INK; btn.TextStrokeTransparency = 0.25
btn.AutoButtonColor = true; btn.BorderSizePixel = 0; btn.ZIndex = 8; btn.Parent = gui
corner(btn, 999); stroke(btn, INK, 3); gloss(btn, btn.BackgroundColor3)
local card = Instance.new("Frame"); card.Name = "DeepHowToCard"; card.Visible = false
card.AnchorPoint = Vector2.new(0.5, 0.5); card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.new(0.94, 0, 0.86, 0); card.BackgroundColor3 = Color3.fromRGB(18, 42, 72)
card.BorderSizePixel = 0; card.ZIndex = 20; card.Parent = gui
corner(card, 20); stroke(card, Color3.fromRGB(235, 188, 85), 4)
local cap = Instance.new("UISizeConstraint"); cap.MaxSize = Vector2.new(480, 380); cap.Parent = card
local head = Instance.new("TextLabel"); head.Size = UDim2.new(1, -24, 0, 50)
head.Position = UDim2.fromOffset(12, 10); head.BackgroundTransparency = 1; head.ZIndex = 21
head.Font = Enum.Font.GothamBlack; head.TextSize = 25; head.TextColor3 = Color3.fromRGB(255,214,92)
head.TextStrokeColor3 = INK; head.TextStrokeTransparency = 0.3
head.Text = "FISHING PIER - HOW TO PLAY"; head.Parent = card
local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 1, -150)
body.Position = UDim2.fromOffset(18, 64); body.BackgroundTransparency = 1; body.ZIndex = 21
body.Font = Enum.Font.GothamBold; body.TextSize = 18; body.TextColor3 = Color3.fromRGB(245,248,255)
body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
body.TextYAlignment = Enum.TextYAlignment.Top
body.Text = table.concat({
  "1. Follow the GREEN arrows / gold marker to a glowing spot.",
  "2. HOLD Left Mouse (or CAST) to charge, release to cast.",
  "3. On a bite, HOLD/RELEASE REEL - keep tension in the GREEN.",
  "4. Sell 2 fish at the Fish Market, buy Rod Lv1 (35c) in SHOP.",
  "5. Hold E at gates and to talk. Fish from the pier!",
  "6. No job board: follow objective + arrows. WORKERS = ONE deckhand: HIRE / UPGRADE, no wage.",
}, "\n")
body.Parent = card
local close = Instance.new("TextButton"); close.Name = "DeepHowToClose"
close.Size = UDim2.fromOffset(200, 56); close.AnchorPoint = Vector2.new(0.5, 1)
close.Position = UDim2.new(0.5, 0, 1, -16); close.BackgroundColor3 = Color3.fromRGB(44,190,96)
close.TextColor3 = Color3.fromRGB(255,255,255); close.Font = Enum.Font.GothamBlack
close.TextSize = 22; close.Text = "GOT IT - GO!"; close.ZIndex = 21; close.Parent = card
close.TextStrokeColor3 = INK; close.TextStrokeTransparency = 0.25; close.BorderSizePixel = 0
corner(close, 999); stroke(close, INK, 3); gloss(close, close.BackgroundColor3)
btn.Activated:Connect(function()
  -- Crew D one-modal: HOW-TO never stacks over a panel
  if not card.Visible and settings._closePanels then settings._closePanels() end
  card.Visible = not card.Visible
end)
close.Activated:Connect(function() card.Visible = false end)
if UIS.InputBegan then
  UIS.InputBegan:Connect(function(input, processed)
    if not processed and input.KeyCode == Enum.KeyCode.Escape then card.Visible = false end
  end)
end
print("[DeepFUI] how-to button/card ready (hidden at spawn)")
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

		{ "SHOP", function(b) -- fish silhouette swimming right
			restyle(b, 20, C(10, 22, 36), 3.5, Enum.Font.GothamBlack, -1)
			shape(b, 0.34, 0.44, 0.60, 0.34, C(150, 225, 255), 0.14)
			shape(b, 0.16, 0.34, 0.88, 0.39, C(120, 205, 245), 0.14, 45, 0.15)
			shape(b, 0.05, 0.11, 0.66, 0.44, C(10, 30, 50), 0.05)
			shape(b, 0.10, 0.12, 0.72, 0.40, C(255, 255, 255), 0.35) -- gloss along the flank
		end },
		{ "GOALS", function(b) -- hook hanging on a line, right
			restyle(b, 14, C(10, 22, 36), 3, Enum.Font.GothamBlack, 1)
			shape(b, 0.025, 0.44, 0.86, 0.02, C(240, 248, 255), 0.3, 0, 0.45)
			shape(b, 0.13, 0.26, 0.80, 0.44, C(225, 232, 240), 0.12)
			shape(b, 0.08, 0.16, 0.825, 0.49, C(46, 130, 160), 0.1)
			shape(b, 0.05, 0.16, 0.90, 0.40, C(225, 232, 240), 0.12, -30, 0.4)
		end },
		{ "OPTIONS", function(b) -- red/white bobber, left
			restyle(b, 18, C(10, 22, 36), 3, Enum.Font.GothamBold, 0)
			shape(b, 0.20, 0.42, 0.04, 0.30, C(248, 250, 252), 0.08)
			shape(b, 0.20, 0.22, 0.04, 0.30, C(235, 70, 60), 0.08)
			shape(b, 0.05, 0.10, 0.08, 0.36, C(255, 255, 255), 0.3) -- gloss on the bobber
		end },
		{ "REWARDS", function(b) -- coin stack, bottom-right
			restyle(b, 22, C(90, 64, 16), 3.5, Enum.Font.GothamBlack, 1.2)
			shape(b, 0.24, 0.20, 0.72, 0.74, C(230, 180, 60), 0.1)
			shape(b, 0.24, 0.20, 0.72, 0.58, C(255, 210, 80), 0.1)
			shape(b, 0.24, 0.20, 0.72, 0.42, C(255, 226, 130), 0.1)
			shape(b, 0.07, 0.08, 0.78, 0.46, C(255, 252, 230), 0.3)
		end },
		{ "HIRE", function(b) -- fish + hook, right
			restyle(b, 14, C(10, 40, 30), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.20, 0.36, 0.76, 0.32, C(170, 232, 255), 0.16)
			shape(b, 0.05, 0.10, 0.80, 0.42, C(10, 30, 50), 0.05)
			shape(b, 0.02, 0.30, 0.90, 0.02, C(245, 250, 255), 0.35, 0, 0.45)
		end },
		{ "FIRE", function(b) -- bobber, left
			restyle(b, 14, C(60, 20, 16), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.16, 0.44, 0.04, 0.28, C(248, 250, 252), 0.1)
			shape(b, 0.16, 0.22, 0.04, 0.28, C(235, 70, 60), 0.1)
		end },
		{ "ASSIGN", function(b) -- wave scallops, bottom
			restyle(b, 14, C(10, 30, 60), 3, Enum.Font.GothamBlack, 0)
			for k = 0, 3 do shape(b, 0.16, 0.18, 0.10 + k * 0.22, 0.80, C(190, 238, 255), 0.4) end
		end },
		{ "LEAVE", function(b) -- pier arrow back, left
			restyle(b, 14, C(30, 40, 60), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.20, 0.14, 0.06, 0.43, C(255, 244, 205), 0.18, 0, 0.4)
			shape(b, 0.12, 0.34, 0.03, 0.33, C(255, 244, 205), 0.18, 45, 0.25)
		end },
		{ "WORKERS", function(b) -- two fisher hats, bottom corners
			restyle(b, 20, C(10, 22, 36), 3, Enum.Font.GothamBlack, -0.7)
			shape(b, 0.20, 0.14, 0.02, 0.72, C(255, 214, 90), 0.15, 0, 0.45)
			shape(b, 0.12, 0.20, 0.06, 0.54, C(240, 190, 70), 0.15)
			shape(b, 0.20, 0.14, 0.78, 0.72, C(150, 225, 255), 0.15, 0, 0.45)
			shape(b, 0.12, 0.20, 0.82, 0.54, C(120, 205, 245), 0.15)
		end },
		{ "HOLD CAST", function(b) -- rod arcing over the top, line + bobber
			restyle(b, 26, C(10, 22, 36), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.62, 0.06, 0.20, 0.10, C(90, 60, 40), 0.15, -9, 0.45)
			shape(b, 0.015, 0.34, 0.82, 0.06, C(245, 250, 255), 0.35, 0, 0.45)
			shape(b, 0.07, 0.13, 0.79, 0.40, C(248, 250, 252), 0.08)
			shape(b, 0.07, 0.07, 0.79, 0.40, C(235, 70, 60), 0.08)
		end },
		{ "HOLD REEL", function(b) -- fish jumping with splash, top-right
			restyle(b, 26, C(70, 30, 16), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.30, 0.30, 0.62, 0.06, C(170, 232, 255), 0.14, -24)
			shape(b, 0.14, 0.24, 0.86, 0.16, C(140, 215, 250), 0.14, 30, 0.15)
			shape(b, 0.05, 0.09, 0.68, 0.14, C(10, 30, 50), 0.05)
			shape(b, 0.06, 0.10, 0.60, 0.42, C(240, 252, 255), 0.4)
			shape(b, 0.045, 0.08, 0.72, 0.48, C(240, 252, 255), 0.45)
			shape(b, 0.04, 0.07, 0.84, 0.44, C(240, 252, 255), 0.5)
		end },
		{ "HOW TO PLAY", function(b) -- sun over wave scallops, bottom
			restyle(b, 18, C(10, 22, 36), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.13, 0.30, 0.04, 0.06, C(255, 228, 150), 0.2)
			for k = 0, 3 do shape(b, 0.18, 0.16, 0.08 + k * 0.24, 0.82, C(205, 242, 255), 0.35) end
		end },
		{ "GOT IT", function(b) -- check mark, right
			restyle(b, 18, C(16, 50, 32), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.15, 0.12, 0.75, 0.52, C(240, 255, 244), 0.12, 40, 0.4)
			shape(b, 0.24, 0.12, 0.81, 0.34, C(240, 255, 244), 0.12, -48, 0.4)
		end },

	}
	local function scan()
		for _, d in ipairs(guiParent:GetDescendants()) do
			if d:IsA("TextButton") and not d:GetAttribute("BespokeDesign")
				and (d.BackgroundTransparency or 0) <= 0.6 then
				local text = string.upper(d.Text or "")
				-- ad-hoc panel buttons: no square border, seeded motif
				d.BorderSizePixel = 0
				local hasDesign = false
				for _, entry in ipairs(DESIGNS) do
					if d.Name == entry[1] or text:find(entry[1], 1, true) then hasDesign = true break end
				end
				if not hasDesign and not d:FindFirstChild("ThemedGloss") and not d:FindFirstChild("BespokeArt") then
					local seed = 0
					for i = 1, #text do seed += string.byte(text, i) * (i + 1) end
					local j = (seed % 9) / 100
					if seed % 3 == 0 then
						shape(d, 0.11, 0.26, 0.06 + j, 0.08, C(225, 250, 255), 0.55)
						shape(d, 0.07, 0.16, 0.17 + j, 0.05, C(190, 238, 255), 0.65)
					elseif seed % 3 == 1 then
						for k = 0, 2 do shape(d, 0.15, 0.18, 0.14 + k * 0.22 + j, 0.04, C(210, 244, 255), 0.66) end
					else
						shape(d, 0.12, 0.28, 0.80 - j, 0.07, C(255, 230, 150), 0.55)
						shape(d, 0.24, 0.08, 0.52 - j, 0.15, C(220, 248, 255), 0.68)
					end
					d:SetAttribute("BespokeDesign", true)
				end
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
		{ "SHOP", { "UI_ShopAwningIcon" } },
		{ "GOALS", { "UI_GoalsStarIcon", "UI_JobsClipboardIcon" } },
		{ "REWARDS", { "UI_CoinStackIcon", "UI_CoinIcon" } },
		{ "OPTIONS", { "UI_GearIcon" } },
		{ "WORKERS", { "UI_WorkersIcon" } },
		{ "HIRE", { "UI_WorkersIcon" } },
		{ "CAST", { "UI_FishingRodIcon", "UI_FishIcon" } },
		{ "REEL", { "UI_FishIcon" } },
		{ "GIFT", { "UI_CoinStackIcon", "UI_CoinIcon" } },
		{ "OPTS", { "UI_GearIcon" } },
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
	local wired, fallbackNoted = {}, {}
	local function noteFallback(name) -- info once per icon/session
		if fallbackNoted[name] then return end
		fallbackNoted[name] = true
		print("[icons] Fishing drawn fallback (no generated texture yet): " .. name)
	end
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
			if not tex then noteFallback(names[1]) end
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


----------------------------------------------------------------------
-- Procedural surface textures (Bobby: "better textures"; Fishing
-- was the last sibling with NO surface-texture system). Server
-- part() auto-tags large flat surfaces TexKind by material;
-- client generates stud-space patterns tinted by part colour,
-- Decal per big face, distance-culled (apply <380, remove >520,
-- cap 300, batch 24/2s). Unique kind: "tidewood" -- salt-bleached
-- pier planks with a pale tide line, grain, knots and barnacle
-- dots. No asset IDs; if EditableImage is off this disables
-- itself and material + geometry detail remain the fallback.
----------------------------------------------------------------------
;(function()
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	if not player then return end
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
		if kind == "tidewood" then -- salt-bleached pier planks
			local col = math.floor(u / 1.5)
			local fu = (u / 1.5) % 1
			local grain = 0.90 + 0.14 * math.sin(u * 17 + vnoise(u, v, 1.8) * 7)
				+ hash2(col, 9) * 0.16
			if fu < 0.06 then return 0.52, false end -- plank gap
			-- pale salt tide line wandering across the boards
			if math.abs(v - (2.2 + vnoise(u, 0, 6) * 1.6)) < 0.16 then
				return 1.22 * grain, true
			end
			if hash2(col, math.floor(v / 3.4)) > 0.85
				and math.abs(fu - 0.5) < 0.12 and (v % 3.4) < 0.34 then
				return 0.60 * grain, false -- knot
			end
			local barn = hash2(math.floor(u * 6), math.floor(v * 6))
			if barn > 0.965 then return 1.18, true end -- barnacle dot
			return grain, false
		elseif kind == "brick" then
			local rowH, bw = 0.85, 2.6
			local row = math.floor(v / rowH)
			local uu = u + (row % 2) * bw / 2
			local col = math.floor(uu / bw)
			local fu, fv = (uu / bw) % 1, (v / rowH) % 1
			if fv < 0.16 or fu < 0.055 then return 0.92 + hash2(col, row) * 0.14, true end
			return (0.80 + hash2(col * 3, row * 7) * 0.38)
				* (0.92 + hash2(math.floor(u * 7), math.floor(v * 7)) * 0.16), false
		elseif kind == "concrete" then
			local joint = (u % 6) < 0.10 or (v % 6) < 0.10
			local agg = 0.90 + hash2(math.floor(u * 6), math.floor(v * 6)) * 0.20
			if joint then return 0.62 * agg, false end
			return agg * (0.88 + vnoise(u, v, 4.5) * 0.24), false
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
			if seam then return 0.70 * brush, false end
			return brush, false
		elseif kind == "tile" then
			local fu, fv = (u / 2) % 1, (v / 2) % 1
			if fu < 0.045 or fv < 0.045 then return 0.68, true end
			return 0.96 + hash2(math.floor(u / 2), math.floor(v / 2)) * 0.08, false
		elseif kind == "stucco" then
			return (0.88 + hash2(math.floor(u * 8), math.floor(v * 8)) * 0.22)
				* (0.92 + vnoise(u, v, 3.2) * 0.16), false
		elseif kind == "grass" or kind == "leaf" then
			local patch = 0.78 + vnoise(u, v, 5.5) * 0.5
			local blade = hash2(math.floor(u * 9), math.floor(v * 9))
			if blade > 0.82 then return 1.28 * patch, false end
			if blade < 0.14 then return 0.70 * patch, false end
			return patch, false
		elseif kind == "dirt" then
			local clump = 0.74 + vnoise(u, v, 1.7) * 0.52
			local peb = hash2(math.floor(u * 5), math.floor(v * 5))
			if peb > 0.93 then return 1.25 * clump, true end
			if peb < 0.08 then return 0.58 * clump, false end
			return clump, false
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
				local shade, pale = pattern(kind, u, v)
				local r, g, b
				if pale then
					r, g, b = 232 * shade, 228 * shade, 205 * shade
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
				and c[2] <= 400 and c[3] <= 400 then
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
					if TEX.dead or done >= 24 or TEX.count >= 300 then break end
					local part, kind = e[1], e[2]
					local made = false
					for _, fc in ipairs(bigFaces(part)) do
						if not part:FindFirstChild("TexDecal_" .. fc[1]) then
							local img = imageFor(kind, part.Color, fc[2], fc[3])
							if img then
								local decal = Instance.new("Decal")
								decal.Name = "TexDecal_" .. fc[1]
								decal.Face = Enum.NormalId[fc[1]]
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
					end
					done += 1
				end
			end
		end
	end)
	print("[Fishing] procedural surface textures ready (distance-culled decals)")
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
