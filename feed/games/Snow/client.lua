--!nonstrict
--[[
	Snow Shovel Simulator -- CLIENT (LocalScript, StarterPlayerScripts)
	VERB: scoop-drag-throw. Hold mouse/touch + aim at snow: the blade
	scrapes where you drag and the load meter fills (load slows you,
	server-side). Release: throw along the dotted arc to your aim
	point; piles grow where it lands. Quick clicks chip ice -- strike
	in rhythm (~0.7s apart) for crits. Keys 1/2/3: shovel / salt
	spreader / snowblower (upgrades). Shift sprint, H return to hub.
	Cleared paths are crisp EditableImage snow masks erased along the
	scrape; snowfall/thrown snow re-covers. If Mesh/Image APIs are
	off, soft-disc fallback + toast. Presentation/input only: server
	owns snow, load, piles, pay.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remotes = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
	-- Duplicate folders (stale place / script re-run) made
	-- WaitForChild bind the wrong one and state never arrived.
	-- Poll briefly for the folder holding every required remote;
	-- fall back to the most complete one seen.
	local required = { "ScoopAim", "ThrowSnow", "ChipStrike", "ModeAim", "SetMode", "BuyUpgrade", "TakeJob", "FinishJob", "LeaveJob", "StateUpdate", "Toast", "SnowInit", "SnowStroke", "SnowClear", "WorkFX", "OpenPanel", "SetSoundPrefs", "DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "PrestigeRequest", "SnowStrokeBatch" }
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
for _, name in ipairs({ "ScoopAim", "ThrowSnow", "ChipStrike", "ModeAim",
	"SetMode", "BuyUpgrade", "TakeJob", "FinishJob", "LeaveJob",
	"StateUpdate", "Toast", "SnowInit", "SnowStroke", "SnowClear", "WorkFX",
	"OpenPanel", "SetSoundPrefs", "DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "PrestigeRequest",
	"SnowStrokeBatch", "WorkerAction" }) do
	R[name] = remotes:WaitForChild(name)
end

local COL = {
	panel = Color3.fromRGB(18, 30, 48), panelLight = Color3.fromRGB(30, 48, 72),
	stroke = Color3.fromRGB(110, 170, 220), text = Color3.fromRGB(242, 248, 255),
	muted = Color3.fromRGB(168, 196, 222), ice = Color3.fromRGB(140, 210, 250),
	gold = Color3.fromRGB(255, 205, 70), green = Color3.fromRGB(80, 220, 140),
	amber = Color3.fromRGB(255, 170, 60), red = Color3.fromRGB(240, 90, 80),
}
local state = nil
local panelSig = nil -- PW lesson: open-panel rebuild signature
local R5CRef -- round 5 co-op replay handle
local function make(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props or {}) do
		pcall(function() inst[k] = v end)
	end
	if parent then inst.Parent = parent end
	return inst
end
local function connect(inst, event, fn)
	if inst and inst[event] then inst[event]:Connect(fn) end
end
local function corner(parent, radius)
	make("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end
local function stroke(parent, color, thickness)
	make("UIStroke", { Color = color or COL.stroke, Thickness = thickness or 1.5,
		Transparency = 0.25 }, parent)
end

---------------------------------------------------------------- GUI
local gui = make("ScreenGui", { Name = "SnowShovelGui", ResetOnSpawn = false, IgnoreGuiInset = false, -- spawn-fix
	DisplayOrder = 5 }, playerGui)
local root = make("Frame", { Name = "Root", Size = UDim2.new(1, 0, 1, 0),
	BackgroundTransparency = 1 }, gui)
local scale = make("UIScale", { Scale = 1 }, root)

---------------------------------------------------------------- SOUND
-- Central sound config. Asset IDs are EMPTY placeholders on purpose:
-- no invented IDs, nothing uploaded. Fill an id (rbxassetid://...)
-- with a licensed sound and that hook starts working; empty = silent
-- and safe. Volume/mute persist server-side (SetSoundPrefs).
local SOUND_CONFIG = {
	-- verb
	scoop = { id = "", vol = 0.5 },        -- scrape loop-ish ticks
	throwSnow = { id = "", vol = 0.7 },
	chip = { id = "", vol = 0.6 },
	chipCrit = { id = "", vol = 0.85 },
	saltSpread = { id = "", vol = 0.45 },
	blower = { id = "", vol = 0.6 },
	-- ui / feedback
	uiClick = { id = "", vol = 0.5 },
	uiOpen = { id = "", vol = 0.45 },
	success = { id = "", vol = 0.75 },     -- popup / milestone / neat
	complete = { id = "", vol = 0.9 },     -- job paid
	error = { id = "", vol = 0.55 },       -- refusal toast
	levelUp = { id = "", vol = 0.85 },
	-- ambience (looped)
	ambientHub = { id = "", vol = 0.35, loop = true },
	ambientSite = { id = "", vol = 0.3, loop = true },
}
local soundPrefs = { vol = 0.7, mute = false, reduceFx = false, detailLevel = "high" }
-- Round 8 accessibility prefs (persisted via SetSoundPrefs trailing
-- table; defaults preserve LMB/E + 100% text + shape labels on).
local R8A11Y = { textScale = 1, reduceMotion = false,
	colorblind = true, promptKey = "E" }
local R8ApplyA11y, R8OpenTrophies, R8RebuildTrophies = nil, nil, nil
local R8WeatherIntensity = 0
local soundFolder = make("Folder", { Name = "SnowSounds" }, gui)
local soundPool = {}
local function playSound(name)
	local cfg = SOUND_CONFIG[name]
	if not cfg or cfg.id == "" or soundPrefs.mute or soundPrefs.vol <= 0 then
		return false -- silent-safe with empty placeholders
	end
	local ok = pcall(function()
		local snd = soundPool[name]
		if not snd then
			snd = Instance.new("Sound")
			snd.Name = name
			snd.SoundId = cfg.id
			snd.Looped = cfg.loop == true
			snd.Parent = soundFolder
			soundPool[name] = snd
		end
		snd.Volume = math.clamp(cfg.vol * soundPrefs.vol, 0, 1)
		if cfg.loop then
			if not snd.Playing then snd:Play() end
		else
			snd.TimePosition = 0
			snd:Play()
		end
	end)
	return ok
end
local function stopSound(name)
	local snd = soundPool[name]
	if snd then pcall(function() snd:Stop() end) end
end
local lastPrefSend = 0
local function sendSoundPrefs()
	if os.clock() - lastPrefSend < 0.3 then return end
	lastPrefSend = os.clock()
	R.SetSoundPrefs:FireServer(soundPrefs.vol, soundPrefs.mute,
		soundPrefs.reduceFx, state ~= nil and state.seenIntro == true,
		soundPrefs.detailLevel, R8A11Y)
end

-- top-left status card
local status = make("Frame", { Name = "Status", Position = UDim2.new(0, 14, 0, 64), -- spawn-fix inset
	Size = UDim2.new(0, 300, 0, 144), BackgroundColor3 = COL.panel,
	BackgroundTransparency = 0.12 }, root)
corner(status, 12) stroke(status)
local titleLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 8),
	Size = UDim2.new(1, -28, 0, 28), BackgroundTransparency = 1,
	Text = "SNOW SHOVEL", TextColor3 = COL.text, Font = Enum.Font.GothamBold,
	TextSize = 21, TextXAlignment = Enum.TextXAlignment.Left }, status)
local coinsLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 38),
	Size = UDim2.new(1, -28, 0, 24), BackgroundTransparency = 1,
	Text = "Coins 0", TextColor3 = COL.gold, Font = Enum.Font.GothamBold,
	TextSize = 17, TextXAlignment = Enum.TextXAlignment.Left }, status)
local levelLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 64),
	Size = UDim2.new(1, -28, 0, 22), BackgroundTransparency = 1,
	Text = "Level 1", TextColor3 = COL.muted, Font = Enum.Font.Gotham,
	TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left }, status)
local xpBack = make("Frame", { Position = UDim2.new(0, 14, 0, 92),
	Size = UDim2.new(1, -28, 0, 10), BackgroundColor3 = COL.panelLight }, status)
corner(xpBack, 5)
local xpFill = make("Frame", { Size = UDim2.new(0, 0, 1, 0),
	BackgroundColor3 = COL.ice }, xpBack)
corner(xpFill, 5)
local goalLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 108),
	Size = UDim2.new(1, -28, 0, 30), BackgroundTransparency = 1,
	Text = "", TextColor3 = COL.muted, Font = Enum.Font.Gotham,
	TextSize = 13, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top }, status)
-- crew ranks: mid/late goals beyond the next upgrade
local RANKS = {
	{ jobs = 0, name = "Rookie" }, { jobs = 1, name = "Crew" },
	{ jobs = 3, name = "Regular" }, { jobs = 6, name = "Pro" },
	{ jobs = 10, name = "Veteran" }, { jobs = 16, name = "Foreman" },
	{ jobs = 25, name = "Snow Legend" },
}
local function rankFor(jobsDone)
	local cur, nxt = RANKS[1], nil
	for i, r in ipairs(RANKS) do
		if jobsDone >= r.jobs then cur, nxt = r, RANKS[i + 1] end
	end
	return cur, nxt
end

-- job progress card (top centre)
local jobCard = make("Frame", { Name = "JobCard",
	Position = UDim2.new(0.5, -230, 0, 64), Size = UDim2.new(0, 460, 0, 96),
	BackgroundColor3 = COL.panel, BackgroundTransparency = 0.12,
	Visible = false }, root)
corner(jobCard, 12) stroke(jobCard)
local jobLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 8),
	Size = UDim2.new(1, -28, 0, 28), BackgroundTransparency = 1,
	Text = "Job", TextColor3 = COL.text, Font = Enum.Font.GothamBold,
	TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left }, jobCard)
local pctBack = make("Frame", { Position = UDim2.new(0, 14, 0, 42),
	Size = UDim2.new(1, -28, 0, 16), BackgroundColor3 = COL.panelLight }, jobCard)
corner(pctBack, 8)
local pctFill = make("Frame", { Size = UDim2.new(0, 0, 1, 0),
	BackgroundColor3 = COL.green }, pctBack)
corner(pctFill, 8)
local zonesLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 62),
	Size = UDim2.new(1, -28, 0, 28), BackgroundTransparency = 1,
	Text = "", TextColor3 = COL.muted, Font = Enum.Font.Gotham, TextSize = 13,
	TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left }, jobCard)

-- load meter (bottom centre): the scoop-drag-throw heart
local loadCard = make("Frame", { Name = "LoadCard",
	Position = UDim2.new(0.5, -190, 1, -118), Size = UDim2.new(0, 380, 0, 66),
	BackgroundColor3 = COL.panel, BackgroundTransparency = 0.12,
	Visible = false }, root) -- WorkerC: no empty scoop bar at hub spawn
corner(loadCard, 12) stroke(loadCard)
local loadLabel = make("TextLabel", { Position = UDim2.new(0, 14, 0, 6),
	Size = UDim2.new(1, -28, 0, 24), BackgroundTransparency = 1,
	Text = "Hold + drag to scoop", TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Center }, loadCard)
local loadBack = make("Frame", { Position = UDim2.new(0, 14, 0, 36),
	Size = UDim2.new(1, -28, 0, 18), BackgroundColor3 = COL.panelLight }, loadCard)
corner(loadBack, 9)
local loadFill = make("Frame", { Size = UDim2.new(0, 0, 1, 0),
	BackgroundColor3 = COL.ice }, loadBack)
corner(loadFill, 9)
for i = 1, 3 do -- quarter ticks: load reads at a glance mid-drag
	make("Frame", { Position = UDim2.new(i / 4, -1, 0, 0),
		Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = COL.panel,
		BackgroundTransparency = 0.35, BorderSizePixel = 0 }, loadBack)
end

local objectiveLabel = make("TextLabel", { Name = "Objective",
	Position = UDim2.new(0.14, 0, 0, 172), Size = UDim2.new(0.72, 0, 0, 44), -- spawn-fix scale width
	BackgroundTransparency = 1,
	Text = "START: SHOP Steel-Edge Shovel (60 starter coins), then TAKE A JOB - QUICK job",
	TextColor3 = COL.text, Font = Enum.Font.GothamBold, TextSize = 17,
	TextWrapped = true, BackgroundColor3 = COL.panel, BackgroundTransparency = 0.25,
	Visible = false }, root) -- WorkerC: text source for tutorial card; not a second panel
local toastLabel = make("TextLabel", { Name = "Toast",
	Position = UDim2.new(0.18, 0, 0, 222), Size = UDim2.new(0.64, 0, 0, 40),
	BackgroundTransparency = 1, Text = "", TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 17, TextWrapped = true }, root)
local popupLabel = make("TextLabel", { Name = "Popup",
	Position = UDim2.new(0.5, -330, 0.5, -170), Size = UDim2.new(0, 660, 0, 54),
	BackgroundTransparency = 1, Text = "", TextColor3 = COL.gold,
	Font = Enum.Font.GothamBold, TextSize = 34, TextWrapped = true }, root)
local popupUntil = 0
local function showPopup(msg, color)
	playSound("success")
	popupLabel.Text = msg
	popupLabel.TextColor3 = color or COL.gold
	popupUntil = os.clock() + 2.4
end
local toastUntil = 0
local function showToast(msg)
	local low = string.lower(tostring(msg))
	if string.find(low, "needs level") or string.find(low, "buy the")
		or string.find(low, "not enough") or string.find(low, "busy")
		or string.find(low, "first") or string.find(low, "could not") then
		playSound("error")
	elseif string.find(low, "level up") then
		playSound("levelUp")
	end
	toastLabel.Text = msg
	toastUntil = os.clock() + 4.2
end
R.Toast.OnClientEvent:Connect(showToast)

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
	local SNOWC = Color3.fromRGB(245, 250, 255)
	local ICE = Color3.fromRGB(170, 220, 255)
	if has("TAKE") or has("JOBS") or has("RESUME") then
		-- plow blade pushing a snow pile, label flows right
		sh(2, 26, 44, 18, Color3.fromRGB(255, 150, 40), 0.04, -14, 6)
		sh(30, 12, 30, 24, SNOWC, 0.05); sh(44, 20, 24, 18, SNOWC, 0.08)
		sh(14, 8, 22, 8, Color3.fromRGB(120, 130, 145), 0.1, -24, 4)
		pad(76); b.Font = Enum.Font.FredokaOne; b.Rotation = -1
	elseif has("SHOP") or has("BUY") then
		-- shovel diagonal, blade loaded with snow
		sh(26, 2, 8, 36, Color3.fromRGB(170, 110, 65), 0.04, 28, 4)
		sh(8, 28, 28, 18, Color3.fromRGB(255, 90, 70), 0.04, 12, 7)
		sh(13, 24, 20, 12, SNOWC, 0.06, 8)
		pad(52); b.Font = Enum.Font.Bangers; b.Rotation = 1
	elseif has("FINISH") then
		-- snowman at the right end
		shr(8, 22, 30, 26, SNOWC, 0.04); shr(13, 4, 20, 20, SNOWC, 0.03)
		shr(4, 12, 14, 6, Color3.fromRGB(255, 140, 40), 0.04, 18, 3)
		shr(24, 9, 5, 5, Color3.fromRGB(40, 45, 60), 0.05)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("RETURN") or has("HUB") or has("LEAVE") or has("EXIT") then
		-- cabin with snow-loaded roof
		shr(8, 20, 30, 24, Color3.fromRGB(170, 120, 80), 0.05, 0, 4)
		shr(10, 8, 26, 26, Color3.fromRGB(120, 80, 55), 0.05, 45, 4)
		shr(12, 4, 22, 10, SNOWC, 0.04, 0)
		shr(19, 30, 9, 14, Color3.fromRGB(255, 200, 110), 0.08, 0, 3)
		b.Font = Enum.Font.GothamBold
	elseif has("SOUND") then
		-- earmuffs
		sh(8, 12, 18, 26, Color3.fromRGB(255, 110, 150), 0.05)
		sh(34, 12, 18, 26, Color3.fromRGB(255, 110, 150), 0.05)
		sh(14, 4, 32, 9, Color3.fromRGB(90, 95, 115), 0.08, 0)
		pad(62); b.Font = Enum.Font.FredokaOne
	elseif has("TROPH") then
		-- ice crystal trophy
		shr(12, 3, 24, 34, ICE, 0.08, 45, 6)
		shr(18, 10, 12, 20, SNOWC, 0.15, 45, 4)
		shr(13, 38, 22, 6, Color3.fromRGB(120, 170, 220), 0.06, 0, 3)
		b.Font = Enum.Font.LuckiestGuy; b.Rotation = -1
	elseif has("ACCESS") then
		-- big snowflake, six spokes
		for i = 0, 5 do sh(20, 6, 6, 36, SNOWC, 0.08, i * 30, 3) end
		sh(17, 17, 12, 12, ICE, 0.06)
		pad(56); b.Font = Enum.Font.FredokaOne
	elseif has("SCOOP") or has("THROW") then
		-- scoop arc + flying snowball
		sh(6, 30, 44, 14, Color3.fromRGB(255, 90, 70), 0.05, -10, 7)
		shr(8, 4, 20, 20, SNOWC, 0.03)
		shr(34, 14, 9, 9, SNOWC, 0.25); shr(48, 22, 7, 7, SNOWC, 0.35)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("CONTRACT") or has("TRACK") then
		sh(8, 6, 30, 40, Color3.fromRGB(250, 248, 240), 0.04, -3, 5)
		sh(16, 3, 14, 8, Color3.fromRGB(120, 170, 220), 0.04, -3, 3)
		for i = 0, 3 do sh(13, 16 + i * 7, 20 - i * 3, 3, Color3.fromRGB(90, 120, 160), 0.28, -3, 2) end
		pad(46); b.Font = Enum.Font.GothamBold
	elseif has("WORKER") or has("CREW") or has("HIRE") then
		-- mitten pair along the top
		sh(10, 8, 24, 30, Color3.fromRGB(255, 90, 110), 0.05, -10, 11)
		sh(28, 20, 13, 15, Color3.fromRGB(255, 90, 110), 0.05, 24, 7)
		sh(56, 8, 24, 30, Color3.fromRGB(80, 170, 255), 0.05, 10, 11)
		sh(48, 20, 13, 15, Color3.fromRGB(80, 170, 255), 0.05, -24, 7)
		b.Font = Enum.Font.FredokaOne
	elseif has("MAP") or has("TRAIL") then
		-- pine trees + trail dots
		for i = 0, 2 do
			local x = 8 + i * 30
			sh(x, 8, 22, 26, Color3.fromRGB(50, 140, 90), 0.08, 45, 5)
			sh(x + 4, 4, 14, 10, SNOWC, 0.12, 0)
		end
		shr(8, 30, 10, 10, Color3.fromRGB(255, 140, 40), 0.05)
		b.Font = Enum.Font.GothamBold
	elseif has("TALK") or has("NEXT") or has("SKIP") then
		shr(5, 8, 36, 24, SNOWC, 0.05)
		shr(8, 3, 30, 10, ICE, 0.12, -3) -- snow cap on the bubble
		shr(13, 30, 12, 10, SNOWC, 0.05, 35, 3)
		b.Font = Enum.Font.FredokaOne; b.Rotation = 1
	elseif has("HOW") or has("GOT IT") then
		sh(8, 6, 32, 36, Color3.fromRGB(250, 248, 240), 0.04, -3, 5)
		for i = 0, 5 do sh(20, 10, 5, 22, ICE, 0.1, i * 30, 2) end
		pad(50); b.Font = Enum.Font.FredokaOne
	elseif has("STAT") then
		shb(8, 3, 12, 16, ICE, 0.12, 0, 3); shb(24, 3, 12, 26, SNOWC, 0.12, 0, 3)
		shb(40, 3, 12, 36, Color3.fromRGB(255, 170, 80), 0.12, 0, 3)
		pad(60); b.Font = Enum.Font.GothamBlack
	elseif t == "X" or has("CLOSE") or has("DECLINE") or has("FIRE") or has("CLR") then
		-- icicle X
		sh(8, 14, 27, 8, ICE, 0.08, 42, 4); sh(8, 14, 27, 8, SNOWC, 0.1, -42, 4)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("ACCEPT") or has("ASSIGN") or has("SELECT") then
		sh(6, 8, 34, 34, SNOWC, 0.1)
		sh(12, 24, 16, 7, Color3.fromRGB(70, 180, 110), 0.05, 42, 3)
		sh(24, 13, 24, 7, Color3.fromRGB(70, 180, 110), 0.05, -48, 3)
		pad(50); b.Font = Enum.Font.FredokaOne
	elseif has("SET") or has("ACCESS") then
		for i = 0, 5 do shr(15, 11, 9, 26, ICE, 0.14, i * 30, 3) end
		shr(12, 12, 21, 21, SNOWC, 0.07); shr(18, 18, 9, 9, Color3.fromRGB(90, 130, 180), 0.08)
		b.Font = Enum.Font.GothamBold
	elseif has("GOAL") then
		shr(6, 4, 36, 36, SNOWC, 0.08); shr(12, 10, 24, 24, ICE, 0.1)
		shr(19, 17, 10, 10, Color3.fromRGB(255, 140, 40), 0.04)
		b.Font = Enum.Font.FredokaOne
	else
		local seed = 7
		for i = 1, #t do seed = (seed * 31 + string.byte(t, i)) % 997 end
		for i = 0, 5 do sh(16, 5, 5, 30 + seed % 8, SNOWC, 0.3, i * 30 + seed % 12, 2) end
	end
end
local function bigButton(name, text, x, y, w, color)
	local b = make("TextButton", { Name = name, Text = text,
		Position = UDim2.new(0, x, 0, y), Size = UDim2.new(0, w, 0, 48),
		BackgroundColor3 = color or COL.panelLight, TextColor3 = COL.text,
		Font = Enum.Font.GothamBold, TextSize = 17, AutoButtonColor = true, BorderSizePixel = 0 }, root)
	corner(b, 12) stroke(b)
	buttonArt(b, text)
	return b
end
local jobsBtn = bigButton("JobsBtn", "TAKE A JOB", 84, 222, 186)
jobsBtn.Visible = true
local shopBtn = bigButton("ShopBtn", "SHOP", 278, 222, 132)
local finishBtn = bigButton("FinishBtn", "FINISH JOB", 84, 282, 326,
	Color3.fromRGB(34, 110, 70))
local leaveBtn = bigButton("LeaveBtn", "RETURN TO HUB (H)", 84, 340, 326)
finishBtn.Visible = false
leaveBtn.Visible = false
local soundBtn = bigButton("SoundBtn", "SOUND", 84, 398, 132)
local soundPanel = make("Frame", { Name = "SoundPanel",
	Position = UDim2.new(0, 228, 0, 398), Size = UDim2.new(0, 330, 0, 272),
	BackgroundColor3 = COL.panel, BackgroundTransparency = 0.05,
	Visible = false, ZIndex = 10 }, root)
corner(soundPanel, 14) stroke(soundPanel, COL.stroke, 2)
make("TextLabel", { Position = UDim2.new(0, 16, 0, 10),
	Size = UDim2.new(1, -32, 0, 26), BackgroundTransparency = 1,
	Text = "SOUND / DETAIL", TextColor3 = COL.text, Font = Enum.Font.GothamBold,
	TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11 }, soundPanel)
local volLabel = make("TextLabel", { Position = UDim2.new(0, 16, 0, 44),
	Size = UDim2.new(1, -32, 0, 24), BackgroundTransparency = 1,
	Text = "Volume 70%", TextColor3 = COL.muted, Font = Enum.Font.Gotham,
	TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11 }, soundPanel)
local volTrack = make("TextButton", { Name = "VolTrack", Text = "",
	Position = UDim2.new(0, 58, 0, 76), Size = UDim2.new(0, 214, 0, 26),
	BackgroundColor3 = COL.panelLight, ZIndex = 11 }, soundPanel)
corner(volTrack, 13)
local volFill = make("Frame", { Size = UDim2.new(0.7, 0, 1, 0),
	BackgroundColor3 = COL.ice, ZIndex = 12 }, volTrack)
corner(volFill, 13)
local volMinus = make("TextButton", { Text = "-",
	Position = UDim2.new(0, 8, 0, 68), Size = UDim2.new(0, 44, 0, 44),
	BackgroundColor3 = COL.panelLight, TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 20, ZIndex = 11 }, soundPanel)
corner(volMinus, 9)
local volPlus = make("TextButton", { Text = "+",
	Position = UDim2.new(0, 278, 0, 68), Size = UDim2.new(0, 44, 0, 44),
	BackgroundColor3 = COL.panelLight, TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 20, ZIndex = 11 }, soundPanel)
corner(volPlus, 9)
local muteBtn = make("TextButton", { Name = "MuteBtn", Text = "MUTE: OFF",
	Position = UDim2.new(0, 16, 0, 116), Size = UDim2.new(0, 170, 0, 38),
	BackgroundColor3 = COL.panelLight, TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 15, ZIndex = 11 }, soundPanel)
corner(muteBtn, 10)
local fxBtn = make("TextButton", { Name = "ReduceFxBtn", Text = "REDUCE FX: OFF",
	Position = UDim2.new(0, 16, 0, 162), Size = UDim2.new(0, 200, 0, 44),
	BackgroundColor3 = COL.panelLight, TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 15, ZIndex = 11 }, soundPanel)
corner(fxBtn, 10)
local detailBtn = make("TextButton", { Name = "DetailBtn", Text = "DETAIL: HIGH",
	Position = UDim2.new(0, 16, 0, 214), Size = UDim2.new(0, 200, 0, 44),
	BackgroundColor3 = COL.panelLight, TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 15, ZIndex = 11 }, soundPanel)
corner(detailBtn, 10)
make("TextLabel", { Position = UDim2.new(0, 224, 0, 214),
	Size = UDim2.new(0, 94, 0, 44), BackgroundTransparency = 1,
	Text = "Balanced hides far decor", TextColor3 = COL.muted,
	Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true, ZIndex = 11 }, soundPanel)
make("TextLabel", { Position = UDim2.new(0, 196, 0, 116),
	Size = UDim2.new(0, 122, 0, 38), BackgroundTransparency = 1,
	Text = "Saved to your profile", TextColor3 = COL.muted,
	Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true, ZIndex = 11 }, soundPanel)
local volDragging = false
local function refreshSoundUI()
	volFill.Size = UDim2.new(soundPrefs.vol, 0, 1, 0)
	volLabel.Text = "Volume " .. math.floor(soundPrefs.vol * 100 + 0.5) .. "%"
		.. (soundPrefs.mute and "  (muted)" or "")
	muteBtn.Text = soundPrefs.mute and "MUTE: ON" or "MUTE: OFF"
	muteBtn.BackgroundColor3 = soundPrefs.mute
		and Color3.fromRGB(150, 60, 52) or COL.panelLight
	fxBtn.Text = soundPrefs.reduceFx and "REDUCE FX: ON" or "REDUCE FX: OFF"
	fxBtn.BackgroundColor3 = soundPrefs.reduceFx
		and Color3.fromRGB(20, 130, 85) or COL.panelLight
	detailBtn.Text = soundPrefs.detailLevel == "balanced"
		and "DETAIL: BALANCED" or "DETAIL: HIGH"
	detailBtn.BackgroundColor3 = soundPrefs.detailLevel == "balanced"
		and Color3.fromRGB(20, 130, 85) or COL.panelLight
end
local function setVol(v, send)
	soundPrefs.vol = math.clamp(v, 0, 1)
	if soundPrefs.vol > 0 then soundPrefs.mute = false end
	refreshSoundUI()
	if send ~= false then sendSoundPrefs() end
end
connect(soundBtn, "MouseButton1Click", function()
	playSound("uiOpen")
	soundPanel.Visible = not soundPanel.Visible
end)
connect(volMinus, "MouseButton1Click", function() setVol(soundPrefs.vol - 0.1) playSound("uiClick") end)
connect(volPlus, "MouseButton1Click", function() setVol(soundPrefs.vol + 0.1) playSound("uiClick") end)
connect(fxBtn, "MouseButton1Click", function()
	soundPrefs.reduceFx = not soundPrefs.reduceFx
	refreshSoundUI()
	sendSoundPrefs()
	playSound("uiClick")
end)
-- Wave 4 detail LOD: server tags decor-only parts DetailDecor.
-- Client hides them past a radius via LocalTransparencyModifier
-- (local only, reversible; collision/prompts/gameplay untouched).
-- HIGH 340 studs, BALANCED 150, 12-stud hysteresis vs flicker.
local decorParts = {}
local function trackDecor(inst)
	if inst:IsA("BasePart") then
		local ok, tagged = pcall(function()
			return inst:GetAttribute("DetailDecor") end)
		if ok and tagged == true then decorParts[inst] = true end
	end
end
for _, inst in ipairs(workspace:GetDescendants()) do trackDecor(inst) end
workspace.DescendantAdded:Connect(trackDecor)
local function sweepDetailLOD()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local radius = soundPrefs.detailLevel == "balanced" and 150 or 340
	local origin = hrp.Position
	for part in pairs(decorParts) do
		if not part.Parent then
			decorParts[part] = nil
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
task.spawn(function()
	while true do
		task.wait(0.8)
		pcall(sweepDetailLOD)
	end
end)
connect(detailBtn, "MouseButton1Click", function()
	soundPrefs.detailLevel = soundPrefs.detailLevel == "balanced"
		and "high" or "balanced"
	refreshSoundUI()
	sendSoundPrefs() -- persisted server-side
	pcall(sweepDetailLOD)
	playSound("uiClick")
end)
connect(muteBtn, "MouseButton1Click", function()
	soundPrefs.mute = not soundPrefs.mute
	refreshSoundUI()
	sendSoundPrefs()
	playSound("uiClick")
end)
connect(volTrack, "InputBegan", function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		volDragging = true
	end
end)
connect(UserInputService, "InputEnded", function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		if volDragging then volDragging = false sendSoundPrefs() end
	end
end)
refreshSoundUI()
-- mode buttons bottom-right
local modeBtns = {}
local MODES = {
	{ id = "shovel", label = "1 SHOVEL" },
	{ id = "salt", label = "2 SALT" },
	{ id = "blower", label = "3 BLOWER" },
}
for i, m in ipairs(MODES) do
	local b = make("TextButton", { Name = "Mode_" .. m.id, Text = m.label,
		Position = UDim2.new(1, -158, 1, -66 - (3 - i) * 58),
		Size = UDim2.new(0, 144, 0, 50), BackgroundColor3 = COL.panelLight,
		TextColor3 = COL.text, Font = Enum.Font.GothamBold, TextSize = 16 }, root)
	corner(b, 12) stroke(b)
	modeBtns[m.id] = b
	connect(b, "MouseButton1Click", function() playSound("uiClick") R.SetMode:FireServer(m.id) end)
end
local hintLabel = make("TextLabel", { Position = UDim2.new(0, 14, 1, -44),
	Size = UDim2.new(0, 760, 0, 32), BackgroundTransparency = 1,
	Text = "Left mouse hold+drag scoop, release throw - quick click chips ice - 1/2/3 tools - hold E prompts - Shift sprint",
	TextColor3 = COL.muted, Font = Enum.Font.Gotham, TextSize = 14,
	TextXAlignment = Enum.TextXAlignment.Left }, root)
-- crosshair
local cross = make("Frame", { Name = "Crosshair",
	Position = UDim2.new(0.5, -3, 0.5, -3), Size = UDim2.new(0, 6, 0, 6),
	BackgroundColor3 = COL.text, BackgroundTransparency = 0.25 }, root)
corner(cross, 3)
-- chip rhythm ring hint
local chipLabel = make("TextLabel", { Position = UDim2.new(0.5, -170, 0.5, 24),
	Size = UDim2.new(0, 340, 0, 30), BackgroundColor3 = COL.panel,
	BackgroundTransparency = 0.12, Text = "", Visible = false,
	TextColor3 = COL.ice, Font = Enum.Font.GothamBold, TextSize = 15 }, root)
corner(chipLabel, 10) stroke(chipLabel, COL.ice, 2)
local chipUntil = 0 -- auto-clear: never a stuck centre-screen label

---------------------------------------------------------------- PANELS
local function makePanel(name, title)
	local panel = make("Frame", { Name = name,
		Position = UDim2.new(0.5, -340, 0.5, -300), Size = UDim2.new(0, 680, 0, 600),
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.05,
		Visible = false, ZIndex = 10 }, root)
	corner(panel, 16) stroke(panel, COL.stroke, 2)
	-- Detail round: icicle fringe + frost line on the panel header --
	-- Snow's own motif (Trash has awning/tabs, Leaf a leaf drift).
	-- Behind the title (ZIndex 10), never eats clicks.
	make("Frame", { Name = "PanelFrostLine", Position = UDim2.new(0, 14, 0, 58),
		Size = UDim2.new(1, -28, 0, 3), BackgroundColor3 = Color3.fromRGB(150, 220, 255),
		BackgroundTransparency = 0.25, BorderSizePixel = 0, Active = false,
		ZIndex = 10 }, panel)
	for i = 0, 17 do
		local ic = make("Frame", { Name = "PanelIcicle",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0, 26 + i * 36, 0, -4),
			Size = UDim2.new(0, 11, 0, 15 + (i * 37) % 17),
			Rotation = 45, BackgroundColor3 = Color3.fromRGB(205, 240, 255),
			BackgroundTransparency = 0.18, BorderSizePixel = 0, Active = false,
			ZIndex = 10 }, panel)
		corner(ic, 3)
	end
	make("TextLabel", { Position = UDim2.new(0, 22, 0, 14),
		Size = UDim2.new(1, -110, 0, 40), BackgroundTransparency = 1,
		Text = title, TextColor3 = COL.text, Font = Enum.Font.GothamBold,
		TextSize = 26, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11 }, panel)
	local close = make("TextButton", { Text = "X",
		Position = UDim2.new(1, -62, 0, 14), Size = UDim2.new(0, 44, 0, 44),
		BackgroundColor3 = COL.panelLight, TextColor3 = COL.text,
		Font = Enum.Font.GothamBold, TextSize = 19, ZIndex = 11 }, panel)
	corner(close, 10)
	local scroll = make("ScrollingFrame", { Position = UDim2.new(0, 18, 0, 68),
		Size = UDim2.new(1, -36, 1, -86), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 6, ZIndex = 11,
		CanvasSize = UDim2.new(0, 0, 0, 0) }, panel)
	local layout = make("UIListLayout", { Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
	connect(close, "MouseButton1Click", function() panel.Visible = false end)
	return panel, scroll, layout
end
local jobsPanel, jobsScroll = makePanel("JobsPanel", "Snow Jobs")
local shopPanel, shopScroll = makePanel("ShopPanel", "Winter Outfitter")
local function clearScroll(scroll)
	for _, child in ipairs(scroll:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end
end
local function rowCard(scroll, height)
	local card = make("Frame", { Size = UDim2.new(1, -8, 0, height),
		BackgroundColor3 = COL.panelLight, BackgroundTransparency = 0.15,
		ZIndex = 11 }, scroll)
	corner(card, 12)
	return card
end
local function rebuildJobs()
	clearScroll(jobsScroll)
	if not state or not state.jobs or #state.jobs == 0 then
		local card = rowCard(jobsScroll, 64); card.LayoutOrder = 1
		make("TextLabel", { Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(1, -28, 0, 48),
			BackgroundTransparency = 1, TextWrapped = true,
			Text = state and "No jobs listed yet -- check back in a moment." or "Waiting for server...",
			TextColor3 = COL.muted, Font = Enum.Font.GothamBold, TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 12 }, card)
		jobsScroll.CanvasSize = UDim2.new(0, 0, 0, 86)
		return
	end
	local order = 0
	for _, tier in ipairs({ "quick", "big" }) do
		order += 1
		local head = rowCard(jobsScroll, 36)
		head.LayoutOrder = order
		make("TextLabel", { Position = UDim2.new(0, 14, 0, 4),
			Size = UDim2.new(1, -28, 0, 28), BackgroundTransparency = 1,
			Text = tier == "quick"
				and "QUICK JOBS  (~4-8 min)" or "BIG PROJECTS  (~34-42 min, snowfall re-covers)",
			TextColor3 = tier == "quick" and COL.green or COL.amber,
			Font = Enum.Font.GothamBold, TextSize = 17,
			TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, head)
		for _, job in ipairs(state.jobs or {}) do
			if job.tier == tier then
				order += 1
				local card = rowCard(jobsScroll, 74)
				card.LayoutOrder = order
				local locked = (state.level or 1) < (job.levelReq or 1)
				local startHere = (state.jobsDone or 0) == 0 and tier == "quick"
					and job.levelReq == 1 and not job.savedPct
					and order <= 3 -- first unlocked quick jobs
				make("TextLabel", { Position = UDim2.new(0, 14, 0, 8),
					Size = UDim2.new(1, -190, 0, 28), BackgroundTransparency = 1,
					Text = (startHere and "START HERE: " or "") .. job.name,
					TextColor3 = startHere and COL.green or COL.text,
					Font = Enum.Font.GothamBold, TextSize = 18,
					TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
				make("TextLabel", { Position = UDim2.new(0, 14, 0, 38),
					Size = UDim2.new(1, -190, 0, 26), BackgroundTransparency = 1,
					Text = string.format("Pay %d - finish at %d%%%s%s",
						job.pay, job.finishPct,
						locked and (" - needs level " .. job.levelReq) or "",
						job.savedPct and string.format(" - saved %.1f%%", job.savedPct) or ""),
					TextColor3 = COL.muted, Font = Enum.Font.Gotham, TextSize = 15,
					TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
				local take = make("TextButton", {
					Text = locked and "LOCKED" or (job.savedPct and "RESUME" or "TAKE JOB"),
					Position = UDim2.new(1, -162, 0, 14), Size = UDim2.new(0, 148, 0, 46),
					BackgroundColor3 = locked and Color3.fromRGB(70, 76, 88)
						or Color3.fromRGB(34, 110, 70),
					TextColor3 = COL.text, Font = Enum.Font.GothamBold,
					TextSize = 16, ZIndex = 12 }, card)
				corner(take, 10)
				connect(take, "MouseButton1Click", function()
					if locked then
						showToast("Needs level " .. job.levelReq .. ".")
						return
					end
					jobsPanel.Visible = false
					R.TakeJob:FireServer(job.id)
				end)
			end
		end
	end
	jobsScroll.CanvasSize = UDim2.new(0, 0, 0, order * 86)
end
local SHOP_ITEMS = {
	{ id = "shovel", name = "Better Shovel", desc = "Wider blade, bigger load, faster scrape. 4 tiers." },
	{ id = "boots", name = "Better Boots", desc = "Heavy loads slow you far less. 3 tiers." },
	{ id = "gloves", name = "Better Gloves", desc = "Faster scooping, wider ice-chip crit window. 2 tiers." },
	{ id = "salt", name = "Salt Spreader", desc = "Mode 2: melts ice fast. Refill at salt bins." },
	{ id = "saltbag", name = "Big Salt Hopper", desc = "Salt capacity 60 -> 140." },
	{ id = "blower", name = "Snowblower", desc = "Mode 3: clears a swath, sprays arc to chute aim." },
	{ id = "blower2", name = "Two-Stage Blower", desc = "Wider, stronger blower swath." },
}
local function rebuildShop()
	clearScroll(shopScroll)
	if not state then
		local card = rowCard(shopScroll, 64); card.LayoutOrder = 1
		make("TextLabel", { Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(1, -28, 0, 48),
			BackgroundTransparency = 1, TextWrapped = true, Text = "Waiting for server...",
			TextColor3 = COL.muted, Font = Enum.Font.GothamBold, TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 12 }, card)
		shopScroll.CanvasSize = UDim2.new(0, 0, 0, 86)
		return
	end
	local order = 0
	for _, item in ipairs(SHOP_ITEMS) do
		order += 1
		local card = rowCard(shopScroll, 78)
		card.LayoutOrder = order
		local price = state.prices and state.prices[item.id]
		make("TextLabel", { Position = UDim2.new(0, 14, 0, 8),
			Size = UDim2.new(1, -190, 0, 28), BackgroundTransparency = 1,
			Text = item.name .. ((price and (state.coins or 0) >= price)
					and "  - YOU CAN AFFORD THIS" or ""),
				TextColor3 = (price and (state.coins or 0) >= price)
					and COL.green or COL.text,
			TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
		make("TextLabel", { Position = UDim2.new(0, 14, 0, 38),
			Size = UDim2.new(1, -190, 0, 32), BackgroundTransparency = 1,
			Text = item.desc, TextColor3 = COL.muted, Font = Enum.Font.Gotham,
			TextSize = 14, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
		local afford = price and (state.coins or 0) >= price
		local buy = make("TextButton", {
			Text = price and ((afford and "READY " or "BUY ") .. price) or "OWNED / MAX",
			Position = UDim2.new(1, -162, 0, 16), Size = UDim2.new(0, 148, 0, 46),
			BackgroundColor3 = afford and Color3.fromRGB(38, 160, 92)
				or (price and Color3.fromRGB(150, 104, 26) or Color3.fromRGB(70, 76, 88)),
			TextColor3 = COL.text, Font = Enum.Font.GothamBold, TextSize = 16,
			ZIndex = 12 }, card)
		corner(buy, 10)
		connect(buy, "MouseButton1Click", function()
			if price then R.BuyUpgrade:FireServer(item.id) end
		end)
	end
	shopScroll.CanvasSize = UDim2.new(0, 0, 0, order * 90)
end
local function closeOtherModals(exceptName) -- one-modal (PW lesson)
	for _, d in ipairs(playerGui:GetDescendants()) do
		if d.Name ~= exceptName and (d.Name == "JobsPanel" or d.Name == "ShopPanel"
			or d.Name == "SoundPanel" or d.Name == "R8_TrophiesPanel" or d.Name == "R8_AccessPanel"
			or d.Name == "WorkerE_Manage" or d.Name == "WorkerE_Card"
			or d.Name == "WorkerE_Dialogue" or d.Name == "WorkerE_Hidden"
			or d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop") then d.Visible = false end
	end
end
connect(jobsBtn, "MouseButton1Click", function()
	playSound("uiOpen")
	rebuildJobs()
	local open = not jobsPanel.Visible; closeOtherModals("JobsPanel"); jobsPanel.Visible = open
end)
connect(shopBtn, "MouseButton1Click", function()
	playSound("uiOpen")
	rebuildShop()
	local open = not shopPanel.Visible; closeOtherModals("ShopPanel"); shopPanel.Visible = open
end)
connect(finishBtn, "MouseButton1Click", function() playSound("uiClick") R.FinishJob:FireServer() end)
connect(leaveBtn, "MouseButton1Click", function() playSound("uiClick") R.LeaveJob:FireServer() end)
-- hold-E prompts at the hub board/shop open the matching panel
R.OpenPanel.OnClientEvent:Connect(function(which)
	-- one modal: server-opened panel never stacks over sound/WORKERS/how-to
	if which == "jobs" then
		rebuildJobs() closeOtherModals("JobsPanel") jobsPanel.Visible = true
	elseif which == "shop" then
		rebuildShop() closeOtherModals("ShopPanel") shopPanel.Visible = true
	elseif which == "trophies" and R8OpenTrophies then
		R8OpenTrophies()
	end
end)

---------------------------------------------------------------- STATE
local prevCoins, prevPct, prevJobId = nil, 0, nil
local prevZones = {}
local function renderState()
	if not state then return end
	if type(state.soundVol) == "number" and not volDragging
		and math.abs(state.soundVol - soundPrefs.vol) > 0.01 then
		soundPrefs.vol = math.clamp(state.soundVol, 0, 1)
		refreshSoundUI()
	end
	if type(state.reduceFx) == "boolean" and state.reduceFx ~= soundPrefs.reduceFx then
		soundPrefs.reduceFx = state.reduceFx
		refreshSoundUI()
	end
	if type(state.soundMute) == "boolean" and state.soundMute ~= soundPrefs.mute then
		soundPrefs.mute = state.soundMute
		refreshSoundUI()
	end
	if type(state.a11y) == "table" then
		local a = state.a11y
		local changed = false
		if type(a.textScale) == "number"
			and math.abs(a.textScale - R8A11Y.textScale) > 0.01 then
			R8A11Y.textScale = a.textScale changed = true
		end
		if type(a.reduceMotion) == "boolean"
			and a.reduceMotion ~= R8A11Y.reduceMotion then
			R8A11Y.reduceMotion = a.reduceMotion changed = true
		end
		if type(a.colorblind) == "boolean"
			and a.colorblind ~= R8A11Y.colorblind then
			R8A11Y.colorblind = a.colorblind changed = true
		end
		if (a.promptKey == "E" or a.promptKey == "F" or a.promptKey == "R")
			and a.promptKey ~= R8A11Y.promptKey then
			R8A11Y.promptKey = a.promptKey changed = true
		end
		if changed and R8ApplyA11y then R8ApplyA11y(false) end
	end
	if R8RebuildTrophies then R8RebuildTrophies() end
	if (state.detailLevel == "high" or state.detailLevel == "balanced")
		and state.detailLevel ~= soundPrefs.detailLevel then
		soundPrefs.detailLevel = state.detailLevel
		refreshSoundUI()
	end
	if prevCoins ~= nil and (state.coins or 0) > prevCoins then
		playSound("complete")
		showPopup("+" .. ((state.coins or 0) - prevCoins) .. " coins", COL.gold)
	end
	prevCoins = state.coins or 0
	if state.job then
		local pctNow = state.job.pct or 0
		if prevJobId == state.job.id then
			for _, mark in ipairs({ 25, 50 }) do
				if prevPct < mark and pctNow >= mark then
					showPopup(mark .. "% clear - keep scooping!", COL.ice)
				end
			end
			if prevPct < (state.job.finishPct or 75)
				and pctNow >= (state.job.finishPct or 75) then
				showPopup("FINISH LINE! FINISH JOB pays - or clear more for tips", COL.green)
			end
			for _, z in ipairs(state.job.zones or {}) do
				if (prevZones[z.name] or 0) < 99.5 and (z.pct or 0) >= 99.5 then
					showToast(z.name .. " zone 100% clear!")
				end
				prevZones[z.name] = z.pct or 0
			end
		else
			prevZones = {}
		end
		prevJobId, prevPct = state.job.id, pctNow
	else
		prevJobId, prevPct = nil, 0
	end
	coinsLabel.Text = "Coins " .. tostring(state.coins or 0)
	local rank, nextRank = rankFor(state.jobsDone or 0)
	levelLabel.Text = string.format("Level %d - %s - %s", state.level or 1,
		rank.name, state.shovelName or "Shovel")
	goalLabel.Text = nextRank
		and string.format("Next rank: %s at %d jobs (%d done)", nextRank.name,
			nextRank.jobs, state.jobsDone or 0)
		or "Top rank reached - chase 95%+ tips and neat streaks"
	playSound(state.location == "site" and "ambientSite" or "ambientHub")
	stopSound(state.location == "site" and "ambientHub" or "ambientSite")
	xpFill.Size = UDim2.new(math.clamp((state.xp or 0)
		/ math.max(state.xpNext or 1, 1), 0, 1), 0, 1, 0)
	local onSite = state.location == "site" and state.job ~= nil
	if onSite and (state.job.pct or 0) >= (state.job.finishPct or 75) then
		objectiveLabel.Text = "Finish line reached - FINISH JOB to get paid, or keep clearing for tips"
	elseif onSite then
		objectiveLabel.Text = "Hold left mouse + drag to scoop - release throws to the orange-staked dump zone"
	elseif state.bigQueuePos then
		objectiveLabel.Text = string.format(
			"BIG sites busy (%d/%d) - you are #%d in line, you will travel "
				.. "automatically. QUICK jobs are open now (taking one leaves the line)",
			state.bigSitesActive or 0, state.maxConcurrentBigSites or 8,
			state.bigQueuePos)
	elseif (function() for _, j in ipairs(state.jobs or {}) do
			if j.savedPct then return j end end return nil end)() then
		local sj = (function() for _, j in ipairs(state.jobs or {}) do
			if j.savedPct then return j end end end)()
		objectiveLabel.Text = string.format(
			"RESUME: %s is saved at %.1f%% - TAKE A JOB to jump back in",
			sj.name, sj.savedPct)
	elseif (state.jobsDone or 0) == 0 and state.tiers and (state.tiers.shovel or 0) == 0
		and (state.coins or 0) >= 60 then
		objectiveLabel.Text = "START: SHOP Steel-Edge Shovel (60 starter coins), then TAKE A JOB - QUICK job"
	elseif (state.jobsDone or 0) == 0 and not state.seenIntro then
		objectiveLabel.Text = "START: open TAKE A JOB, take a QUICK job - ~5 min, pays for your first upgrade"
	elseif (function() -- honest afford check: cheapest next price, not a fixed 60
			local best = nil
			for _, price in pairs(state.prices or {}) do
				local n = tonumber(price)
				if n and (not best or n < best) then best = n end
			end
			return best ~= nil and (state.coins or 0) >= best
		end)() then
		objectiveLabel.Text = "You can afford gear - SHOP at the Winter Outfitter, then TAKE A JOB for the next one"
	else
		objectiveLabel.Text = "Open TAKE A JOB for a QUICK job - SHOP for gear - truck is a parked display"
	end
	jobCard.Visible = onSite
	loadCard.Visible = onSite -- WorkerC: meter only where scooping happens
	finishBtn.Visible = onSite
	jobsBtn.Text = (not onSite and (state.jobsDone or 0) > 0) and "NEXT JOB \u{25B8}" or "TAKE A JOB" -- sweepA
	if onSite and state.job then -- greyed until the finish gate is met (Leaf parity)
		local ready = (state.job.pct or 0) >= (state.job.finishPct or 75)
		finishBtn.BackgroundColor3 = ready and Color3.fromRGB(34, 110, 70)
			or Color3.fromRGB(110, 118, 130)
		finishBtn.Text = ready and "FINISH JOB"
			or string.format("FINISH JOB (%d%%+)", state.job.finishPct or 75)
	end
	leaveBtn.Visible = onSite
	if onSite then
		jobLabel.Text = string.format("%s - %.1f%% clear (finish %d%%)",
			state.job.name, state.job.pct or 0, state.job.finishPct or 75)
		pctFill.Size = UDim2.new(math.clamp((state.job.pct or 0) / 100, 0, 1), 0, 1, 0)
		local parts = {}
		for _, z in ipairs(state.job.zones or {}) do
			parts[#parts + 1] = string.format("%s %.1f%%", z.name, z.pct)
		end
		zonesLabel.Text = table.concat(parts, "   ")
	end
	local frac = math.clamp((state.load or 0) / math.max(state.loadCap or 1, 1), 0, 1)
	loadFill.Size = UDim2.new(frac, 0, 1, 0)
	loadFill.BackgroundColor3 = frac > 0.92 and COL.amber or COL.ice
	loadLabel.TextColor3 = COL.text
	if state.mode == "salt" then
		local saltFrac = (state.salt or 0) / math.max(state.saltMax or 1, 1)
		loadLabel.Text = saltFrac <= 0.02
			and "SALT EMPTY - refill at a salt bin (hold E)"
			or string.format("SALT %d / %d - hold to spread%s",
				state.salt or 0, state.saltMax or 0,
				saltFrac < 0.25 and "  (low!)" or "")
		loadLabel.TextColor3 = saltFrac < 0.25 and COL.amber or COL.text
		loadFill.Size = UDim2.new(math.clamp((state.salt or 0)
			/ math.max(state.saltMax or 1, 1), 0, 1), 0, 1, 0)
	elseif state.mode == "blower" then
		loadLabel.Text = "SNOWBLOWER - hold, aim the chute arc"
		loadFill.Size = UDim2.new(1, 0, 1, 0)
	elseif frac > 0.92 then
		loadLabel.Text = "FULL LOAD - release to throw!"
	elseif frac > 0.03 then
		loadLabel.Text = string.format("Load %.0f / %d (%d%%) - release throws to aim",
			state.load or 0, state.loadCap or 0, math.floor(frac * 100 + 0.5))
	else
		loadLabel.Text = "Hold + drag to scoop"
	end
	for id, b in pairs(modeBtns) do
		local owned = id == "shovel"
			or (id == "salt" and state.owned and state.owned.salt)
			or (id == "blower" and state.owned and state.owned.blower)
		b.BackgroundColor3 = (state.mode == id)
			and Color3.fromRGB(44, 110, 160) or COL.panelLight
		for _, m in ipairs(MODES) do
			if m.id == id then
				b.Text = m.label .. ((state.mode == id
					and R8A11Y.colorblind) and " [ON]" or "")
			end
		end
		b.TextTransparency = owned and 0 or 0.45
	end
	-- PW lesson: rebuild open panels only when inputs changed
	local psig = tostring(state.coins) .. "|" .. tostring(state.level)
		.. "|" .. tostring(state.jobsDone) .. "|" .. tostring(state.location)
	if type(state.jobs) == "table" then
		for _, j in ipairs(state.jobs) do
			psig ..= "|" .. tostring(j.id) .. ":" .. tostring(j.savedPct and math.floor(j.savedPct) or "-")
		end
	end
	if type(state.upgrades) == "table" then
		local ids = {} for id in pairs(state.upgrades) do ids[#ids + 1] = id end
		table.sort(ids)
		for _, id in ipairs(ids) do
			local u = state.upgrades[id]
			psig ..= "|" .. id .. "=" .. tostring(type(u) == "table" and u.tier or u)
		end
	end
	if psig ~= panelSig then
		panelSig = psig
		if jobsPanel.Visible then rebuildJobs() end
		if shopPanel.Visible then rebuildShop() end
	end
end
R.StateUpdate.OnClientEvent:Connect(function(newState)
	state = newState
	renderState()
end)

---------------------------------------------------------------- AIM
local function aimPoint()
	local cam = workspace.CurrentCamera
	if not cam then return nil end
	local ok, mousePos = pcall(function()
		return UserInputService:GetMouseLocation()
	end)
	local vp = cam.ViewportSize
	local screenPos = ok and mousePos or Vector2.new(vp.X / 2, vp.Y / 2)
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local char = player.Character
	params.FilterDescendantsInstances = char and { char } or {}
	-- Occlusion pass (leaf/trash-click class): NPCs, other players
	-- and translucent decor (dump tint, lamp pools) in front of the
	-- snow must not shorten the scoop/throw aim. Skip + re-cast;
	-- opaque surfaces (house, ground, piles) still stop the ray.
	local filter = {}
	if char then filter[#filter + 1] = char end
	for _ = 1, 6 do
		params.FilterDescendantsInstances = filter
		local result = nil
		pcall(function()
			result = workspace:Raycast(ray.Origin, ray.Direction * 220, params)
		end)
		if not result then break end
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
		if not skip then return result.Position end
		filter[#filter + 1] = inst
	end
	-- fallback: intersect ground plane y=0.2
	if math.abs(ray.Direction.Y) > 0.001 then
		local t = (0.2 - ray.Origin.Y) / ray.Direction.Y
		if t > 0 then return ray.Origin + ray.Direction * t end
	end
	return ray.Origin + ray.Direction * 40
end
local function hrpPos()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hrp and hrp.Position or nil
end

---------------------------------------------------------------- ARC PREVIEW
local arcDots = {}
local arcFolder = make("Folder", { Name = "ThrowArc" }, workspace)
for i = 1, 16 do
	local dot = make("Part", { Name = "ArcDot", Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.55, 0.55, 0.55), Color = COL.ice,
		Material = Enum.Material.Neon, Anchored = true, CanCollide = false,
		CanQuery = false, CanTouch = false, CastShadow = false,
		Transparency = 1 }, arcFolder)
	arcDots[i] = dot
end
local landRing = make("Part", { Name = "LandRing", Shape = Enum.PartType.Cylinder,
	Size = Vector3.new(0.18, 0.8, 0.8), Color = COL.ice,
	Material = Enum.Material.Neon, Anchored = true, CanCollide = false,
	CanQuery = false, CanTouch = false, CastShadow = false,
	Transparency = 1 }, arcFolder)
-- dashed outline ring: segments show the true splash radius without
-- a solid disc hiding the snow/pile underneath (verb readability)
local landSegs = {}
for i = 1, 14 do
	landSegs[i] = make("Part", { Name = "LandSeg",
		Size = Vector3.new(1.1, 0.16, 0.34), Color = COL.ice,
		Material = Enum.Material.Neon, Anchored = true, CanCollide = false,
		CanQuery = false, CanTouch = false, CastShadow = false,
		Transparency = 1 }, arcFolder)
end
local function throwTarget()
	local aim = aimPoint()
	local origin = hrpPos()
	if not aim or not origin then return nil end
	local flat = Vector3.new(aim.X, 0.4, aim.Z)
	local dx, dz = flat.X - origin.X, flat.Z - origin.Z
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist < 3 then
		local m = math.max(dist, 0.01)
		flat = Vector3.new(origin.X + dx / m * 3, 0.4, origin.Z + dz / m * 3)
	elseif dist > 30 then
		flat = Vector3.new(origin.X + dx / dist * 30, 0.4,
			origin.Z + dz / dist * 30)
	end
	return flat
end
local landLabel = make("TextLabel", { Name = "LandLabel",
	Position = UDim2.new(0.5, -190, 1, -152), Size = UDim2.new(0, 380, 0, 28),
	BackgroundTransparency = 1, Text = "", TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 16 }, root)
local function updateArc()
	-- DEEP-G scoop footprint: empty shovel showed NO aim marker, so the
	-- blade point/reach was guesswork. Dashed ring at the true scoop
	-- radius (loadCap tier map), clamped to the server's 11-stud reach.
	if state and state.location == "site" and state.mode == "shovel"
		and (state.load or 0) <= 0.05 then
		local aim, origin = aimPoint(), hrpPos()
		if aim and origin then
			local dx, dz = aim.X - origin.X, aim.Z - origin.Z
			local dist = math.sqrt(dx * dx + dz * dz)
			if dist > 11 then aim = Vector3.new(origin.X + dx / dist * 11, 0.45, origin.Z + dz / dist * 11) end
			local cap = state.loadCap or 14
			local ringR = cap >= 52 and 2.7 or cap >= 38 and 2.35
				or cap >= 28 and 2.05 or cap >= 20 and 1.8 or 1.55
			for _, d in ipairs(arcDots) do d.Transparency = 1 end
			landRing.Color = COL.ice
			landRing.CFrame = CFrame.new(aim.X, 0.45, aim.Z) * CFrame.Angles(0, 0, math.pi / 2)
			landRing.Transparency = 0.25
			local spin = R8A11Y.reduceMotion and 0 or os.clock() * 1.6
			for i, seg in ipairs(landSegs) do
				local a = spin + (i - 1) / #landSegs * math.pi * 2
				seg.Color = COL.ice
				seg.Size = Vector3.new(math.max(0.7, ringR * 0.42), 0.16, 0.34)
				seg.CFrame = CFrame.new(aim.X + math.cos(a) * ringR, 0.45,
					aim.Z + math.sin(a) * ringR) * CFrame.Angles(0, -a, 0)
				seg.Transparency = 0.15
			end
			landLabel.Text = "SCOOP - hold LEFT CLICK + drag through snow"
			landLabel.TextColor3 = COL.ice
			return
		end
	end
	local show = state and state.location == "site"
		and ((state.mode == "shovel" and (state.load or 0) > 0.05)
			or state.mode == "salt" or state.mode == "blower")
	local target = show and throwTarget() or nil
	local origin = hrpPos()
	if not target or not origin then
		for _, d in ipairs(arcDots) do d.Transparency = 1 end
		for _, seg in ipairs(landSegs) do seg.Transparency = 1 end
		landRing.Transparency = 1
		landLabel.Text = ""
		return
	end
	-- landing readability: green = dump, lime = dump EDGE (spills,
	-- streak holds), amber = open ground. Salt/blower aim rings too.
	local loadFrac = math.clamp((state.load or 0) / math.max(state.loadCap or 1, 1), 0, 1)
	local ringR = state.mode == "salt" and 3.1
		or state.mode == "blower" and 2.8
		or 1.7 + loadFrac * 1.8
	local inDump, spill = false, false
	for _, dz in ipairs(state.dumps or {}) do
		if math.abs(target.X - dz.cx) <= dz.w / 2
			and math.abs(target.Z - dz.cz) <= dz.d / 2 then
			inDump = true
			spill = math.abs(target.X - dz.cx) + ringR > dz.w / 2
				or math.abs(target.Z - dz.cz) + ringR > dz.d / 2
			break
		end
	end
	local ringC = inDump and (spill and Color3.fromRGB(170, 220, 90) or COL.green)
		or COL.amber
	if state.mode == "salt" then ringC = COL.ice end
	landRing.Color = ringC
	for _, d in ipairs(arcDots) do d.Color = ringC end
	if state.mode == "salt" then
		landLabel.Text = (R8A11Y.colorblind and "[#] " or "") .. "SALT - melts ice fast, snow slowly"
	elseif state.mode == "blower" then
		landLabel.Text = inDump and "[OK] CHUTE: dump zone - neat piles!"
			or "[o] CHUTE: open ground - cleared pavement re-covers"
	elseif inDump and spill then
		landLabel.Text = (R8A11Y.colorblind and "[!] " or "") .. "DUMP EDGE - some spills, streak holds. Centre it!"
	elseif inDump then
		landLabel.Text = (R8A11Y.colorblind and "[OK] " or "") .. "DUMP ZONE - neat-pile bonus!"
	else
		landLabel.Text = (R8A11Y.colorblind and "[o] " or "") .. "Open ground - pile grows here (cleared pavement re-covers)"
	end
	landLabel.TextColor3 = ringC
	local start = origin + Vector3.new(0, 2.2, 0)
	local dist = (target - start).Magnitude
	local peak = 3.5 + dist * 0.32
	for i, dot in ipairs(arcDots) do
		if state.mode == "salt" then dot.Transparency = 1 end
		local t = i / (#arcDots + 1)
		local p = start:Lerp(target, t)
		p = Vector3.new(p.X, p.Y + math.sin(t * math.pi) * peak, p.Z)
		dot.CFrame = CFrame.new(p)
		-- DEEP-I: dots swell with load + travel pulse (was fixed 0.55)
		local ds = (0.42 + loadFrac * 0.5) * (1 + 0.25 * math.sin(os.clock() * 9 - i * 0.9))
		dot.Size = Vector3.new(ds, ds, ds)
		if state.mode ~= "salt" then dot.Transparency = 0.35 end
	end
	landRing.CFrame = CFrame.new(target.X, 0.45, target.Z)
		* CFrame.Angles(0, 0, math.pi / 2)
	landRing.Transparency = 0.25
	local spin = R8A11Y.reduceMotion and 0 or os.clock() * 1.6
	for i, seg in ipairs(landSegs) do
		local a = spin + (i - 1) / #landSegs * math.pi * 2
		seg.Color = ringC
		seg.Size = Vector3.new(math.max(0.7, ringR * 0.42), 0.16, 0.34)
		seg.CFrame = CFrame.new(target.X + math.cos(a) * ringR, 0.45,
			target.Z + math.sin(a) * ringR) * CFrame.Angles(0, -a, 0)
		seg.Transparency = 0.15
	end
end

---------------------------------------------------------------- INPUT
local holding = false
local holdStart = 0
-- DEEP-G panel safety (car/mining parity): snow had no Esc and clicks
-- on panel backgrounds started a scoop / released a throw behind the
-- panel. Panel locals for trophies/access are declared later in the
-- chunk, so scan PlayerGui by name (press/Esc only, never per-frame).
local DEEPG_PANELS = { JobsPanel = true, ShopPanel = true, SoundPanel = true,
	R8_TrophiesPanel = true, R8_AccessPanel = true, DeepHowToCard = true,
	DeepHowToBackdrop = true,
	WorkerE_Manage = true, WorkerE_Card = true, WorkerE_Dialogue = true,
	WorkerE_Hidden = true }
local function deepgPanelOpen()
	for _, d in ipairs(playerGui:GetDescendants()) do
		if DEEPG_PANELS[d.Name] and d.Visible then return true end
	end
	return false
end
local function deepgClosePanels()
	for _, d in ipairs(playerGui:GetDescendants()) do
		-- WorkerE_* is owned by the overlay's own Escape handler;
		-- closing its backdrop here first would strand the panel open
		if DEEPG_PANELS[d.Name] and string.sub(d.Name, 1, 8) ~= "WorkerE_" then
			d.Visible = false
		end
	end
end
local lastSend = 0
local lastChipAt = 0
local sprinting = false
local function pressBegan()
	if deepgPanelOpen() then return end
	if not state or state.location ~= "site" then return end
	holding = true
	holdStart = os.clock()
	if state.mode == "salt" then playSound("saltSpread")
	elseif state.mode == "blower" then playSound("blower") end
end
local function pressEnded()
	if not holding then return end
	holding = false
	if deepgPanelOpen() then return end -- DEEP-H: panel opened mid-hold: no throw/chip behind it
	if not state or state.location ~= "site" then return end
	local heldFor = os.clock() - holdStart
	local aim = aimPoint()
	if state.mode == "shovel" then
		if heldFor < 0.22 and (state.load or 0) <= 0.05 then
			-- quick click: ice chip strike (rhythm timing)
			if aim then
				playSound("chip")
				R.ChipStrike:FireServer(aim)
				local now = os.clock()
				local interval = now - lastChipAt
				lastChipAt = now
				if interval > 0.3 and interval < 1.4 then
					local good = interval >= 0.54 and interval <= 0.86
					chipLabel.Text = good and "[OK] CHIP RHYTHM: PERFECT"
						or string.format("chip rhythm %.2fs - aim for 0.70s", interval)
					chipLabel.TextColor3 = good and COL.green or COL.amber
				else
					chipLabel.Text = "chip ice: click again in ~0.7s for a crit"
					chipLabel.TextColor3 = COL.ice
				end
				chipLabel.Visible = true
				chipUntil = os.clock() + 1.6
			end
		elseif (state.load or 0) > 0.05 then
			local target = throwTarget()
			if target then playSound("throwSnow") R.ThrowSnow:FireServer(target) end
		end
	end
end
connect(UserInputService, "InputBegan", function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.Escape and deepgPanelOpen() then
		deepgClosePanels(); holding = false; return
	end
	if gameProcessed then return end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
		pressBegan()
	elseif t == Enum.UserInputType.Keyboard then
		local key = input.KeyCode
		if key == Enum.KeyCode.One then R.SetMode:FireServer("shovel")
		elseif key == Enum.KeyCode.Two then R.SetMode:FireServer("salt")
		elseif key == Enum.KeyCode.Three then R.SetMode:FireServer("blower")
		elseif key == Enum.KeyCode.H then
			if state and state.location == "site" then R.LeaveJob:FireServer() end
		elseif key == Enum.KeyCode.LeftShift or key == Enum.KeyCode.RightShift then
			sprinting = true
		elseif key == Enum.KeyCode.J then
			holding = false -- DEEP-H: opening jobs cancels a held scoop
			rebuildJobs()
			local open = not jobsPanel.Visible; closeOtherModals("JobsPanel"); jobsPanel.Visible = open
		end
	end
end)
connect(UserInputService, "InputEnded", function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
		pressEnded()
	elseif t == Enum.UserInputType.Keyboard then
		local key = input.KeyCode
		if key == Enum.KeyCode.LeftShift or key == Enum.KeyCode.RightShift then
			sprinting = false
		end
	end
end)
connect(UserInputService, "WindowFocusReleased", function()
	holding = false
	sprinting = false
end)
-- touch SCOOP button (hold semantics)
local scoopBtn = make("TextButton", { Name = "ScoopBtn", Text = "SCOOP /\nTHROW",
	Position = UDim2.new(1, -176, 1, -300), Size = UDim2.new(0, 118, 0, 118),
	BackgroundColor3 = Color3.fromRGB(44, 110, 160), TextColor3 = COL.text,
	Font = Enum.Font.GothamBold, TextSize = 17, Visible = false }, root)
corner(scoopBtn, 59) stroke(scoopBtn, COL.ice, 2)
connect(scoopBtn, "InputBegan", function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
		pressBegan()
	end
end)
connect(scoopBtn, "InputEnded", function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
		pressEnded()
	end
end)
pcall(function()
	scoopBtn.Visible = UserInputService.TouchEnabled == true
end)

---------------------------------------------------------------- FX
local fxFolder = make("Folder", { Name = "SnowFX" }, workspace)
local fxLive = 0
local FX_CAP = 150 -- perf: ceiling so scrape spam can't flood parts
local function burst(pos, color, count, speed, size, life, gravity)
	if fxLive >= FX_CAP then return end
	count = math.min(count, FX_CAP - fxLive)
	for _ = 1, count do
		fxLive += 1
		local p = make("Part", { Name = "FXBit", Shape = Enum.PartType.Ball,
			Size = Vector3.new(size, size, size), Color = color,
			Material = Enum.Material.SmoothPlastic, Anchored = true,
			CanCollide = false, CanQuery = false, CanTouch = false,
			CastShadow = false, Transparency = 0.15, CFrame = CFrame.new(pos) },
			fxFolder)
		local vel = Vector3.new((math.random() - 0.5) * speed,
			math.random() * speed * 0.9 + speed * 0.3,
			(math.random() - 0.5) * speed)
		task.spawn(function()
			local t = 0
			while t < life do
				local dt = task.wait()
				t += dt
				vel = vel + Vector3.new(0, -gravity * dt, 0)
				p.CFrame = p.CFrame + vel * dt
				p.Transparency = 0.15 + 0.8 * (t / life)
			end
			p:Destroy()
			fxLive -= 1
		end)
	end
end
local SNOW_FX = Color3.fromRGB(240, 246, 252)
R.WorkFX.OnClientEvent:Connect(function(who, kind, a, b)
	if typeof(a) ~= "Vector3" then return end
	if who ~= player then -- perf: others' verb FX only when nearby
		local origin = hrpPos()
		if not origin or (a - origin).Magnitude > 130 then return end
	end
	if kind == "neat" then
		burst(a, Color3.fromRGB(255, 205, 70), 14, 8, 0.45, 0.7, 20)
		if who == player then
			showPopup("NEAT PILE" .. (type(b) == "number" and b > 1
				and ("  streak x" .. b) or "") .. "!", COL.gold)
		end
	elseif kind == "scrape" then
		if who == player then playSound("scoop") end
		burst(a + Vector3.new(0, 0.4, 0), SNOW_FX, 5, 7, 0.42, 0.55, 26)
	elseif kind == "chip" or kind == "chipcrit" then
		if kind == "chipcrit" and who == player then
			playSound("chipCrit")
			showPopup("ICE CRIT!", COL.ice)
		end
		burst(a + Vector3.new(0, 0.4, 0), Color3.fromRGB(180, 220, 248),
			kind == "chipcrit" and 16 or 7, 10, 0.36, 0.6, 30)
		-- crack spokes on the ice so a chip leaves a readable scar
		for i = 1, (kind == "chipcrit" and 6 or 4) do
			local ang = i * 2.399 + a.X * 0.37
			local crack = make("Part", { Name = "IceCrack",
				Size = Vector3.new(kind == "chipcrit" and 3.4 or 2.2, 0.08, 0.22),
				Color = Color3.fromRGB(225, 245, 255), Material = Enum.Material.Ice,
				Anchored = true, CanCollide = false, CanQuery = false,
				CanTouch = false, CastShadow = false, Transparency = 0.25,
				CFrame = CFrame.new(a.X + math.cos(ang) * 1.1, a.Y + 0.32,
					a.Z + math.sin(ang) * 1.1) * CFrame.Angles(0, -ang, 0) },
				fxFolder)
			task.spawn(function()
				task.wait(1.4)
				local t = 0
				while t < 0.6 do
					local dt = task.wait() t += dt
					crack.Transparency = 0.25 + 0.75 * (t / 0.6)
				end
				crack:Destroy()
			end)
		end
	elseif kind == "salt" then
		burst(a + Vector3.new(0, 1.6, 0), Color3.fromRGB(242, 238, 226),
			8, 5, 0.3, 0.7, 18)
		local ring = make("Part", { Name = "SaltMeltRing",
			Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.14, 6.2, 6.2),
			Color = Color3.fromRGB(210, 235, 250), Material = Enum.Material.Neon,
			Anchored = true, CanCollide = false, CanQuery = false,
			CanTouch = false, CastShadow = false, Transparency = 0.55,
			CFrame = CFrame.new(a.X, 0.42, a.Z) * CFrame.Angles(0, 0, math.pi / 2) },
			fxFolder)
		task.spawn(function()
			local t = 0
			while t < 0.9 do
				local dt = task.wait()
				t += dt
				ring.Transparency = 0.55 + 0.45 * (t / 0.9)
			end
			ring:Destroy()
		end)
	elseif kind == "blow" and typeof(b) == "Vector3" then
		-- spray arc from intake to chute target
		for i = 1, 7 do
			local t = i / 8
			local p = a:Lerp(b, t)
			p = Vector3.new(p.X, p.Y + math.sin(t * math.pi) * 6.5, p.Z)
			burst(p, SNOW_FX, 2, 3.5, 0.6, 0.5, 12)
		end
		burst(b + Vector3.new(0, 0.6, 0), SNOW_FX, 6, 6, 0.55, 0.6, 22)
	elseif kind == "throw" and typeof(b) == "Vector3" then
		-- animated snow clump along the arc, splash on landing
		local clump = make("Part", { Name = "ThrownSnow",
			Shape = Enum.PartType.Ball, Size = Vector3.new(1.7, 1.4, 1.7),
			Color = SNOW_FX, Material = Enum.Material.Snow, Anchored = true,
			CanCollide = false, CanQuery = false, CanTouch = false,
			CFrame = CFrame.new(a) }, fxFolder)
		task.spawn(function()
			local dist = (b - a).Magnitude
			local dur = math.clamp(dist / 26, 0.35, 1.1)
			local peak = 3.5 + dist * 0.32
			local t = 0
			while t < dur do
				local dt = task.wait()
				t += dt
				local f = math.clamp(t / dur, 0, 1)
				local p = a:Lerp(b, f)
				clump.CFrame = CFrame.new(p.X,
					p.Y + math.sin(f * math.pi) * peak, p.Z)
				if math.random() < 0.6 then
					burst(clump.CFrame.Position, SNOW_FX, 1, 2, 0.4, 0.4, 14)
				end
			end
			clump:Destroy()
			burst(b + Vector3.new(0, 0.7, 0), SNOW_FX, 18, 9, 0.6, 0.8, 24)
		end)
	end
end)

-- ambient snowfall around camera + breath fog puffs
local snowFlakes = {}
for i = 1, 64 do
	local f = make("Part", { Name = "Snowflake", Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.22, 0.22, 0.22), Color = SNOW_FX,
		Material = Enum.Material.SmoothPlastic, Anchored = true,
		CanCollide = false, CanQuery = false, CanTouch = false,
		CastShadow = false, Transparency = 0.35 }, fxFolder)
	snowFlakes[i] = { part = f, seed = math.random() * 100,
		speed = 3.2 + math.random() * 3.4 }
end
local lastBreath = 0
local function ambientFX(dt)
	if soundPrefs.reduceFx or R8A11Y.reduceMotion then
		for _, flake in ipairs(snowFlakes) do
			flake.part.Transparency = 1
		end
		return -- accessibility: no ambient snowfall
	end
	local cam = workspace.CurrentCamera
	local origin = hrpPos()
	if cam then
		local c = cam.CFrame.Position
		local t = os.clock()
		local density = 0.55 + R8WeatherIntensity * 0.45
		for fi, flake in ipairs(snowFlakes) do
			flake.part.Transparency = fi <= #snowFlakes * density and 0.35 or 1
			local span = 90
			local x = c.X + ((flake.seed * 37.7 + t * 1.6) % span) - span / 2
				+ math.sin(t * 1.3 + flake.seed) * 1.6
			local y = c.Y + 26 - ((flake.seed * 13.1 + t * flake.speed * (1 + R8WeatherIntensity)) % 44)
			local z = c.Z + ((flake.seed * 53.3) % span) - span / 2
			flake.part.CFrame = CFrame.new(x, y, z)
		end
	end
	-- breath fog: soft puff every ~2.6s in front of the face
	local now = os.clock()
	if origin and now - lastBreath > 2.6 then
		lastBreath = now
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		if head then
			local look = head.CFrame.LookVector
			local pos = head.CFrame.Position + look * 1.1 + Vector3.new(0, -0.25, 0)
			for i = 1, 3 do
				local puff = make("Part", { Name = "BreathFog",
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(0.55, 0.45, 0.55),
					Color = Color3.fromRGB(232, 238, 246),
					Material = Enum.Material.SmoothPlastic, Anchored = true,
					CanCollide = false, CanQuery = false, CanTouch = false,
					CastShadow = false, Transparency = 0.55,
					CFrame = CFrame.new(pos) }, fxFolder)
				task.spawn(function()
					local t2 = 0
					task.wait(i * 0.14)
					while t2 < 1.15 do
						local step = task.wait()
						t2 += step
						local s = 0.55 + t2 * 1.5
						puff.Size = Vector3.new(s, s * 0.8, s)
						puff.CFrame = puff.CFrame
							+ (look * 1.7 + Vector3.new(0, 0.55, 0)) * step
						puff.Transparency = 0.55 + 0.42 * (t2 / 1.15)
					end
					puff:Destroy()
				end)
			end
		end
	end
end

---------------------------------------------------------------- SNOW MASK
-- EditableImage snow layer per clearable surface: drift-shaded
-- white/blue, sparkle speckle, deep-snow blue shadows, ice sheen
-- patches, plow-ridge grey chunks. Scrape strokes ERASE alpha with
-- a tight feather -> crisp cleared-path edge. Recover strokes
-- (snowfall / thrown snow) paint alpha back. Disc fallback if
-- Mesh/Image APIs are unavailable.
local AssetService = nil
pcall(function() AssetService = game:GetService("AssetService") end)
local maskFolder = nil
local maskSurfaces = {}
local maskGeneration = 0
local maskMode = nil
local pendingStrokes = {}
local function hash2(x, y, seed)
	local h = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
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
	return vnoise(x, y, 5.2, seed) * 0.55
		+ vnoise(x, y, 1.9, seed + 13) * 0.3
		+ vnoise(x, y, 0.62, seed + 29) * 0.15
end
local function smoothstep(a, b, x)
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end
-- snow appearance at surface-local (du,dv) studs. Returns r,g,b,alpha,typeIdx
-- types: 1 snow, 2 deep, 3 ridge, 4 ice
local function snowAt(def, seed, du, dv)
	local w, d = def.w, def.d
	local drift = fbm(du + w / 2, dv + d / 2, seed)
	local detail = vnoise(du, dv, 0.5, seed + 103) * 0.6
		+ vnoise(du, dv, 0.19, seed + 109) * 0.4
	local edge = math.max(math.abs(du) / (w / 2 + 0.01),
		math.abs(dv) / (d / 2 + 0.01))
	local cover = 0.58 * drift + 0.34 * detail + 0.24
		+ math.max(0, edge - 0.78) * 0.5
	local region = fbm(du * 0.7 + 40, dv * 0.7, seed + 57)
	local roll = math.clamp(region * 0.75 + drift * 0.25, 0, 0.999)
	local kind, acc = "snow", 0
	for _, k in ipairs({ "snow", "deep", "ridge", "ice" }) do
		acc += def[k] or 0
		if roll <= acc then kind = k break end
	end
	local alpha = smoothstep(0.3, 0.55, cover) * 0.97
	if alpha <= 0.004 then return 0, 0, 0, 0, 1 end
	-- drift shading: blue in hollows, bright on crests + sparkle
	local shade = 0.86 + drift * 0.22
	local sparkle = hash2(math.floor(du * 16), math.floor(dv * 16), seed + 83)
	local r, g, b
	if kind == "ice" then
		r, g, b = 158, 198, 230
		alpha *= 0.88
		shade *= 0.92 + detail * 0.16
	elseif kind == "ridge" then
		r, g, b = 206, 216, 228
		shade *= 0.8 + detail * 0.4 -- chunky grey lumps
	elseif kind == "deep" then
		r, g, b = 226, 236, 250
		shade *= 0.94 + drift * 0.12
	else
		r, g, b = 240, 246, 253
	end
	if sparkle > 0.965 then shade *= 1.22 end -- glinting crystals
	local ti = kind == "snow" and 1 or kind == "deep" and 2
		or kind == "ridge" and 3 or 4
	return math.clamp(r * shade, 0, 255), math.clamp(g * shade, 0, 255),
		math.clamp(b * shade, 0, 255), alpha, ti
end
local function clearMasks()
	maskGeneration += 1
	for _, s in ipairs(maskSurfaces) do
		if s.img then pcall(function() s.img:Destroy() end) end
		if s.part then pcall(function() s.part:Destroy() end) end
		if s.discs then
			for _, disc in ipairs(s.discs) do
				pcall(function() disc.part:Destroy() end)
			end
		end
	end
	maskSurfaces = {}
	maskMode = nil
	pendingStrokes = {}
	if maskFolder then pcall(function() maskFolder:Destroy() end) maskFolder = nil end
end
local function ensureMaskFolder()
	if maskFolder and maskFolder.Parent then return maskFolder end
	maskFolder = make("Folder", { Name = "SnowMasks" }, workspace)
	return maskFolder
end
local function buildImageSurface(rec, seed)
	local def, W, H = rec.def, rec.W, rec.H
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
		local dv = (0.5 - (py + 0.5) / H) * def.d
		for px = 0, W - 1 do
			local du = ((px + 0.5) / W - 0.5) * def.w
			local r, g, b, a, ti = snowAt(def, seed, du, dv)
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
	-- horizontal decal: local +Z up via basis right=+X, upv=-Z, normal=+Y
	local part = make("Part", { Name = "SnowMask",
		Size = Vector3.new(def.w, def.d, 0.05), Transparency = 1,
		Anchored = true, CanCollide = false, CanQuery = false,
		CanTouch = false, CastShadow = false,
		CFrame = CFrame.fromMatrix(
			Vector3.new(def.cx, def.cy + 0.09, def.cz),
			Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, 1, 0)) },
		ensureMaskFolder())
	local decal = make("Decal", { Face = Enum.NormalId.Back, Transparency = 0 }, part)
	local okContent = pcall(function()
		decal.ColorMapContent = Content.fromObject(img)
	end)
	if not okContent then
		-- image exists but cannot display: fall back to discs instead
		-- of a silently invisible snow layer
		pcall(function() part:Destroy() end)
		pcall(function() img:Destroy() end)
		rec.img, rec.buf, rec.typeBuf = nil, nil, nil
		return false
	end
	rec.part = part
	rec.built = true
	return true
end
local function buildDiscSurface(rec, seed)
	local def = rec.def
	rec.discs = {}
	local pitch = 0.9
	local cols = math.max(1, math.floor(def.w / pitch))
	local rows = math.max(1, math.floor(def.d / pitch))
	for i = 0, cols - 1 do
		for j = 0, rows - 1 do
			local du = -def.w / 2 + (i + 0.5) * (def.w / cols)
			local dv = -def.d / 2 + (j + 0.5) * (def.d / rows)
			local r, g, b, a, ti = snowAt(def, seed, du, dv)
			if a > 0.05 then
				local rad = pitch * (0.72 + hash2(i, j, seed) * 0.3)
				local part = make("Part", { Name = "SnowDisc",
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(0.07, rad * 2, rad * 2),
					Color = Color3.fromRGB(math.floor(r), math.floor(g), math.floor(b)),
					Material = Enum.Material.Snow, Transparency = 1 - a,
					Anchored = true, CanCollide = false, CanQuery = false,
					CanTouch = false, CastShadow = false,
					CFrame = CFrame.new(def.cx + du, def.cy + 0.07, def.cz + dv)
						* CFrame.Angles(0, 0, math.pi / 2) },
					ensureMaskFolder())
				rec.discs[#rec.discs + 1] = { part = part, du = du, dv = dv,
					alpha = a, ti = ti, rad = rad }
			end
		end
	end
	rec.built = true
	return true
end
-- per-type erase resistance: ice/ridge hold on, snow scrapes clean
-- sweepA: resist recalibrated so alpha-clear ticks track server node HP/eff
-- (snow 10/1, deep 22/.72, ridge 28/.55, ice 34/.12 at 7.5dps, strength .55):
-- old ice cleared visually in ~11 ticks vs 38 counted (phantom cleared ice)
local ERASE_RESIST = { 0.9, 0.36, 0.26, 0.05 }
local function strokeSurface(rec, du, dv, radius, strength, kind)
	if not rec.built then return end
	if rec.discs then
		for _, disc in ipairs(rec.discs) do
			local dist = math.sqrt((disc.du - du) ^ 2 + (disc.dv - dv) ^ 2)
			if dist < radius + disc.rad then
				local fall = math.clamp(1.18 - (dist / radius) ^ 1.5, 0.12, 1)
				if kind == "recover" then
					disc.alpha = math.min(0.97,
						disc.alpha + strength * fall * (0.97 - disc.alpha))
				elseif kind == "salt" then
					disc.alpha *= (1 - strength * fall
						* (disc.ti == 4 and 0.65 or disc.ti == 3 and 0.02 or disc.ti == 2 and 0.18 or 0.7)) -- sweepA
				else
					disc.alpha *= (1 - strength * fall * ERASE_RESIST[disc.ti])
				end
				local s = 0.35 + 0.65 * math.clamp(disc.alpha / 0.95, 0, 1)
				disc.part.Size = Vector3.new(0.07, disc.rad * 2 * s, disc.rad * 2 * s)
				disc.part.Transparency = 1 - math.clamp(disc.alpha, 0, 1)
			end
		end
		return
	end
	if not rec.img or not rec.buf then return end
	local def, W, H = rec.def, rec.W, rec.H
	local cx = (du / def.w + 0.5) * W
	local cy = (0.5 - dv / def.d) * H
	local rx = radius / def.w * W
	local ry = radius / def.d * H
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
			if dist < 1.1 then
				local fall = math.clamp(1.16 - dist ^ 1.6, 0.1, 1)
				-- tight feather: crisp scrape edge, ~2-3px transition
				local feather = smoothstep(0, 1,
					(1.1 - dist) * math.min(rx, ry) / 2.2)
				local o = (py * W + px) * 4
				local a = buffer.readu8(rec.buf, o + 3)
				if kind == "recover" then
					local na = math.floor(a + (247 - a) * strength * fall * feather)
					buffer.writeu8(rec.buf, o + 3, math.min(247, na))
					if a < 30 then -- fresh snow colour where it was bare
						buffer.writeu8(rec.buf, o, 238)
						buffer.writeu8(rec.buf, o + 1, 244)
						buffer.writeu8(rec.buf, o + 2, 252)
					end
				else
					local ti = buffer.readu8(rec.typeBuf, py * W + px)
					local resist = ERASE_RESIST[ti] or 1
					if kind == "salt" then
						resist = ti == 4 and 0.65 or ti == 3 and 0.02 or ti == 2 and 0.18 or 0.7 -- sweepA salt vs server eff (ice 1.15, snow .35, deep .18, ridge .02)
					end
					local remove = strength * resist * (fall ^ 1.3) * feather * 255
					local na = math.floor(a - remove)
					if na < 6 then na = 0 end
					buffer.writeu8(rec.buf, o + 3, na)
				end
			end
		end
	end
	local rw, rh = x1 - x0 + 1, y1 - y0 + 1
	local region = buffer.create(rw * rh * 4)
	for row = 0, rh - 1 do
		buffer.copy(region, row * rw * 4, rec.buf, ((y0 + row) * W + x0) * 4, rw * 4)
	end
	pcall(function()
		rec.img:WritePixelsBuffer(Vector2.new(x0, y0), Vector2.new(rw, rh), region)
	end)
end
local function applyStroke(data)
	if type(data) ~= "table" then return end
	for _, rec in ipairs(maskSurfaces) do
		local def = rec.def
		local du, dv = data.x - def.cx, data.z - def.cz
		if math.abs(du) < def.w / 2 + data.radius
			and math.abs(dv) < def.d / 2 + data.radius then
			if not rec.built then
				pendingStrokes[#pendingStrokes + 1] = data
				return
			end
			strokeSurface(rec, du, dv, data.radius, data.strength or 0.55,
				data.kind or "erase")
		end
	end
end
R.SnowStroke.OnClientEvent:Connect(applyStroke)
R.SnowClear.OnClientEvent:Connect(clearMasks)
R.SnowInit.OnClientEvent:Connect(function(data)
	if type(data) ~= "table" or type(data.surfaces) ~= "table"
		or #data.surfaces == 0 then
		showToast("Snow layer data did not arrive - RETURN TO HUB and retake the job.")
		return
	end
	clearMasks()
	local gen = maskGeneration
	local seed = data.seed or 7000
	local totalArea = 0
	for _, def in ipairs(data.surfaces) do totalArea += def.w * def.d end
	local pxPerStud = math.clamp(math.sqrt(1600000 / math.max(totalArea, 1)), 7, 22)
	local recs = {}
	for i, def in ipairs(data.surfaces) do
		local rec = { def = def, index = i, built = false,
			W = math.clamp(math.floor(def.w * pxPerStud + 0.5), 24, 768),
			H = math.clamp(math.floor(def.d * pxPerStud + 0.5), 24, 768) }
		recs[i] = rec
		maskSurfaces[i] = rec
	end
	local order = {}
	for i in ipairs(recs) do order[i] = i end
	local ex, ez = data.entryX or 0, data.entryZ or 0
	table.sort(order, function(a, b)
		local ca, cb = recs[a].def, recs[b].def
		return (ca.cx - ex) ^ 2 + (ca.cz - ez) ^ 2
			< (cb.cx - ex) ^ 2 + (cb.cz - ez) ^ 2
	end)
	task.spawn(function()
		local fallbackCount, failedCount = 0, 0
		for _, i in ipairs(order) do
			if gen ~= maskGeneration then return end
			local rec = recs[i]
			-- every surface build is guarded: one bad surface must not
			-- kill the loop and leave the rest of the site bare/silent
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
					rec.built = true -- strokes skip it; summary toast below
					rec.discs = rec.discs or {}
				end
			end
			task.wait()
		end
		if gen ~= maskGeneration then return end
		if failedCount > 0 then
			showToast(string.format(
				"Snow layer failed on %d surface(s) - the job still counts; "
				.. "RETURN TO HUB and retake if it looks bare.", failedCount))
		elseif fallbackCount > 0 then
			showToast("Snow detail fallback on (image APIs off) - "
				.. "enable Mesh/Image APIs for crisp cleared paths.")
		end
		if gen ~= maskGeneration then return end
		-- resume: pre-erase at cleaned nodes (exact % is server-side)
		if type(data.cleaned) == "table" then
			for _, c in ipairs(data.cleaned) do
				local rec = recs[c[1]]
				if rec and rec.built then
					strokeSurface(rec, c[2], c[3], 1.35, 1.3, "erase")
				end
			end
		end
		for _, s in ipairs(pendingStrokes) do applyStroke(s) end
		pendingStrokes = {}
		if type(data.coop) == "table" and R5CRef then
			R5CRef.replayLog(data.coop.log, data.coop.snapshotSeq)
		end
	end)
end)

---------------------------------------------------------------- MARKERS + LOOP
local marker = make("TextLabel", { Name = "Marker",
	Position = UDim2.new(0.5, -110, 0, 236), Size = UDim2.new(0, 220, 0, 30),
	BackgroundTransparency = 1, Text = "", TextColor3 = COL.ice,
	Font = Enum.Font.GothamBold, TextSize = 16 }, root)
local function updateMarker()
	if not state then marker.Text = "" return end
	local origin = hrpPos()
	if not origin then return end
	local target, label
	if state.location == "site" and state.job then
		-- nearest uncleared snow, never job.pos (entry sign)
		local best, bestD2 = nil, nil
		for _, r in ipairs(state.job.remaining or {}) do
			local d2 = (r.x - origin.X) ^ 2 + (r.z - origin.Z) ^ 2
			if not bestD2 or d2 < bestD2 then best, bestD2 = r, d2 end
		end
		if best then
			target = Vector3.new(best.x, 0, best.z)
			label = "SNOW"
		end
	end -- hub: no marker (jobs are in the TAKE A JOB tab)
	if not target then marker.Text = "" return end
	local dist = math.floor((Vector3.new(origin.X, 0, origin.Z) - target).Magnitude)
	marker.Text = dist > 26 and (label .. "  " .. dist .. " studs") or ""
end
connect(RunService, "RenderStepped", function(dt)
	if volDragging then
		local okPos, mp = pcall(function() return UserInputService:GetMouseLocation() end)
		if okPos and volTrack.AbsoluteSize.X > 0 then
			setVol((mp.X - volTrack.AbsolutePosition.X) / volTrack.AbsoluteSize.X, false)
		end
	end
	local cam = workspace.CurrentCamera
	if cam then
		local vp = cam.ViewportSize
		scale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 800), 0.45, 1) * R8A11Y.textScale -- uiscale-fix was 1.15 ultrawide offscreen
		root.Size = UDim2.fromScale(1 / scale.Scale, 1 / scale.Scale)
		root.Position = UDim2.fromOffset(0, math.max(0, 62 - 64 * scale.Scale))
	end
	if os.clock() > toastUntil then toastLabel.Text = "" end
	if chipUntil > 0 and os.clock() > chipUntil then
		chipUntil = 0 chipLabel.Text = "" chipLabel.Visible = false
	end
	if os.clock() > popupUntil then popupLabel.Text = "" end
	if state and state.mode == "shovel" and (state.load or 0) >= (state.loadCap or 1) * 0.92 then
		local pulse = R8A11Y.reduceMotion and 1 or 1 + math.sin(os.clock() * 10) * 0.035
		loadCard.Size = UDim2.new(0, 380 * pulse, 0, 66 * pulse)
	else
		loadCard.Size = UDim2.new(0, 380, 0, 66)
	end
	-- held scoop / mode aim stream (~10/sec)
	if holding and state and state.location == "site" then
		local now = os.clock()
		if now - lastSend >= 0.1 then
			lastSend = now
			-- modal opened mid-hold (prompt/J): stop the verb stream,
			-- not just the release throw (Painting parity)
			if deepgPanelOpen() then holding = false end
			local aim = holding and aimPoint() or nil
			if aim then
				if state.mode == "shovel" and not soundPrefs.reduceFx then
					-- drag streak: snow spray at the blade point so the
					-- scoop reads as pushing a growing ridge, not a click
					burst(aim + Vector3.new(0, 0.35, 0),
						Color3.fromRGB(240, 246, 252), 2, 4.5, 0.38, 0.45, 22)
				end
				if state.mode == "shovel" then
					R.ScoopAim:FireServer(aim, true)
				else
					R.ModeAim:FireServer(aim, true)
				end
			end
		end
	end
	-- sprint (client asks, server load slow-down still applies via base)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	-- exact restore from server base (old max() made sprint permanent
	-- and ignored load/boots slow-down once triggered)
	if hum and state and state.walkSpeed and hum.WalkSpeed > 0 then
		local base = state.walkSpeed
		hum.WalkSpeed = (sprinting and (state.load or 0) <= 0.05)
			and math.max(base * 1.32, base + 4) or base
	end
	updateArc()
	updateMarker()
	ambientFX(dt or 0.016)
end)
print("[SnowShovel] client ready - scoop-drag-throw")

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
		if R[name] then R[name]:FireServer(...) end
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
	banner.Position = UDim2.new(0.5, -235, 0, 118)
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
			and type(e[4]) == "number" and e[4] > 0 and e[4] < 12 then
			applyStroke({ x = e[2], z = e[3], radius = e[4],
				strength = e[5] or 0.55, kind = e[6] or "erase" })
		end
	end
	local batchRemote = R.SnowStrokeBatch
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
	R5CRef = R5C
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

---------------------------------------------------------------- ROUND 8 CLIENT
-- Achievements/collections panel + accessibility settings (text
-- scale, reduced motion, shape labels, prompt-key remap) +
-- day/night clock + headlamp + weather snowfall intensity.
-- Display/settings only; LMB/E defaults preserved.
;(function()
	local trophiesPanel, trophiesScroll = makePanel("R8_TrophiesPanel",
		"Trophy Hall - Achievements")
	local accessPanel, accessScroll = makePanel("R8_AccessPanel",
		"Accessibility")
	local trophiesBtn = bigButton("R8_TrophiesBtn", "TROPHIES", 14, 378, 132)
	local accessBtn = bigButton("R8_AccessBtn", "ACCESS", 158, 378, 132)
	local clockLabel = make("TextLabel", { Name = "R8_ClockLabel",
		Position = UDim2.new(0.5, -190, 0, 268), Size = UDim2.new(0, 380, 0, 24),
		BackgroundTransparency = 1, Text = "", TextColor3 = COL.muted,
		Font = Enum.Font.GothamBold, TextSize = 14 }, root)

	local function applyPromptKey()
		local key = R8A11Y.promptKey
		local kc = Enum.KeyCode.E
		if key == "F" then kc = Enum.KeyCode.F
		elseif key == "R" then kc = Enum.KeyCode.R end
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				pcall(function() d.KeyboardKeyCode = kc end)
			end
		end
		hintLabel.Text = "Left mouse hold+drag scoop, release throw - "
			.. "quick click chips ice - 1/2/3 tools - hold " .. key
			.. " prompts - Shift sprint"
	end
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") and R8A11Y.promptKey ~= "E" then
			task.defer(applyPromptKey)
		end
	end)
	local function applyA11y(send)
		applyPromptKey()
		if send then sendSoundPrefs() end
	end
	R8ApplyA11y = applyA11y

	local function rebuildTrophies()
		clearScroll(trophiesScroll)
		local prog = state and state.progression
		local r8 = prog and prog.r8
		local ach = r8 and r8.achievements
		local order = 0
		local function head(text)
			order += 1
			local card = rowCard(trophiesScroll, 38)
			card.LayoutOrder = order
			make("TextLabel", { Position = UDim2.new(0, 14, 0, 5),
				Size = UDim2.new(1, -28, 0, 28), BackgroundTransparency = 1,
				Text = text, TextColor3 = COL.gold,
				Font = Enum.Font.GothamBold, TextSize = 17,
				TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
		end
		if not ach then
			head("Achievements load with your profile...")
			trophiesScroll.CanvasSize = UDim2.new(0, 0, 0, order * 50)
			return
		end
		head(string.format("Earned %d / %d - display only, no rewards",
			ach.earned or 0, ach.total or 0))
		for _, col in ipairs(ach.collections or {}) do
			order += 1
			local card = rowCard(trophiesScroll, 54)
			card.LayoutOrder = order
			make("TextLabel", { Position = UDim2.new(0, 14, 0, 6),
				Size = UDim2.new(1, -28, 0, 24), BackgroundTransparency = 1,
				Text = string.format("[%s] %s - %d / %d%s",
					(col.cur or 0) >= (col.goal or 1) and "DONE" or "...",
					col.name, col.cur or 0, col.goal or 0,
					(col.cur or 0) >= (col.goal or 1) and "  COMPLETE" or ""),
				TextColor3 = COL.text, Font = Enum.Font.GothamBold,
				TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 12 }, card)
			local back = make("Frame", { Position = UDim2.new(0, 14, 0, 34),
				Size = UDim2.new(1, -28, 0, 10),
				BackgroundColor3 = COL.panel, ZIndex = 12 }, card)
			corner(back, 5)
			local fill = make("Frame", {
				Size = UDim2.new(math.clamp((col.cur or 0)
					/ math.max(col.goal or 1, 1), 0, 1), 0, 1, 0),
				BackgroundColor3 = COL.gold, ZIndex = 13 }, back)
			corner(fill, 5)
		end
		head("Achievements (shape + text, never colour alone)")
		for _, a in ipairs(ach.list or {}) do
			order += 1
			local card = rowCard(trophiesScroll, 58)
			card.LayoutOrder = order
			make("TextLabel", { Position = UDim2.new(0, 14, 0, 5),
				Size = UDim2.new(1, -28, 0, 26), BackgroundTransparency = 1,
				Text = string.format("%s [%s] %s - %s",
					a.earned and "EARNED" or "LOCKED", a.icon or "*",
					a.name, a.desc),
				TextColor3 = a.earned and COL.green or COL.muted,
				Font = Enum.Font.GothamBold, TextSize = 16,
				TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
			make("TextLabel", { Position = UDim2.new(0, 14, 0, 31),
				Size = UDim2.new(1, -28, 0, 22), BackgroundTransparency = 1,
				Text = string.format("Progress %d / %d", a.cur or 0, a.goal or 0),
				TextColor3 = COL.muted, Font = Enum.Font.Gotham,
				TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 12 }, card)
		end
		trophiesScroll.CanvasSize = UDim2.new(0, 0, 0, order * 68)
	end
	R8RebuildTrophies = function()
		if trophiesPanel.Visible then rebuildTrophies() end
	end
	local function rebuildAccess()
		clearScroll(accessScroll)
		local order = 0
		local function row(title, value, onClick)
			order += 1
			local card = rowCard(accessScroll, 64)
			card.LayoutOrder = order
			make("TextLabel", { Position = UDim2.new(0, 14, 0, 8),
				Size = UDim2.new(1, -190, 0, 48), BackgroundTransparency = 1,
				Text = title, TextColor3 = COL.text,
				Font = Enum.Font.GothamBold, TextSize = 16, TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 }, card)
			local b = make("TextButton", { Text = value,
				Position = UDim2.new(1, -168, 0, 10),
				Size = UDim2.new(0, 154, 0, 44),
				BackgroundColor3 = COL.panel, TextColor3 = COL.text,
				Font = Enum.Font.GothamBold, TextSize = 16, ZIndex = 12 }, card)
			corner(b, 10)
			connect(b, "MouseButton1Click", function()
				playSound("uiClick") onClick() rebuildAccess()
			end)
		end
		row("Text size (whole HUD scales)",
			math.floor(R8A11Y.textScale * 100 + 0.5) .. "%", function()
				local scales = { 0.85, 1, 1.15, 1.3 }
				local idx = 2
				for i, s in ipairs(scales) do
					if math.abs(s - R8A11Y.textScale) < 0.01 then idx = i end
				end
				R8A11Y.textScale = scales[idx % #scales + 1]
				applyA11y(true)
			end)
		row("Reduced motion / flash (calm snowfall, no load pulse)",
			R8A11Y.reduceMotion and "ON" or "OFF", function()
				R8A11Y.reduceMotion = not R8A11Y.reduceMotion
				applyA11y(true)
			end)
		row("Shape labels (icons + text, not colour alone)",
			R8A11Y.colorblind and "ON" or "OFF", function()
				R8A11Y.colorblind = not R8A11Y.colorblind
				applyA11y(true)
			end)
		row("Prompt key (hold to interact; E is default)",
			"HOLD " .. R8A11Y.promptKey, function()
				R8A11Y.promptKey = R8A11Y.promptKey == "E" and "F"
					or R8A11Y.promptKey == "F" and "R" or "E"
				applyA11y(true)
			end)
		order += 1
		local card = rowCard(accessScroll, 150)
		card.LayoutOrder = order
		make("TextLabel", { Position = UDim2.new(0, 14, 0, 8),
			Size = UDim2.new(1, -28, 0, 134), BackgroundTransparency = 1,
			Text = "Legend (shape + words):\n"
				.. "[OK] DUMP ZONE - neat-pile bonus\n"
				.. "[!] DUMP EDGE - some spills, centre it\n"
				.. "[o] Open ground - pile grows, pavement re-covers\n"
				.. "[#] SALT - melts ice fast, snow slowly\n"
				.. "FULL LOAD / SALT EMPTY are always written out.\n"
				.. "Settings save to your profile.",
			TextColor3 = COL.muted, Font = Enum.Font.Gotham, TextSize = 15,
			TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 12 }, card)
		accessScroll.CanvasSize = UDim2.new(0, 0, 0, order * 76 + 90)
	end
	connect(trophiesBtn, "MouseButton1Click", function()
		playSound("uiOpen") rebuildTrophies()
		local open = not trophiesPanel.Visible; closeOtherModals("R8_TrophiesPanel"); trophiesPanel.Visible = open
	end)
	connect(accessBtn, "MouseButton1Click", function()
		playSound("uiOpen") rebuildAccess()
		local open = not accessPanel.Visible; closeOtherModals("R8_AccessPanel"); accessPanel.Visible = open
	end)
	R8OpenTrophies = function()
		rebuildTrophies() closeOtherModals("R8_TrophiesPanel") trophiesPanel.Visible = true
	end
	applyA11y(false)

	-- Day/night clock + headlamp + weather intensity (attributes
	-- published by the server; all OFF unless toggles enabled).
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
			R8WeatherIntensity = type(weather) == "number" and weather or 0
			if phase and phase ~= "off" and type(clock) == "number" then
				local h = math.floor(clock)
				local m = math.floor((clock - h) * 60)
				clockLabel.Text = string.format("%02d:%02d - %s%s",
					h, m, phase,
					R8WeatherIntensity > 0.05
						and string.format(" - snowfall %d%%",
							math.floor(R8WeatherIntensity * 100)) or "")
			elseif R8WeatherIntensity > 0.05 then
				clockLabel.Text = string.format("Snowfall %d%% (visual only)",
					math.floor(R8WeatherIntensity * 100))
			else
				clockLabel.Text = ""
			end
			-- headlamp at night/dawn: site readability work light
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local wantLamp = hrp and (phase == "night" or phase == "dawn")
			if wantLamp and not headlamp then
				headlamp = Instance.new("SpotLight")
				headlamp.Name = "R8Headlamp"
				headlamp.Brightness = 2.2
				headlamp.Range = 55
				headlamp.Angle = 70
				headlamp.Color = Color3.fromRGB(255, 226, 180)
				headlamp.Parent = hrp
			elseif not wantLamp and headlamp then
				headlamp:Destroy() headlamp = nil
			elseif headlamp and hrp and headlamp.Parent ~= hrp then
				headlamp.Parent = hrp
			end
		end
	end)
end)()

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
		kind = "snow", symbol = "❄",
		accent = Color3.fromRGB(52, 160, 255),
		title = "Take a job in TAKE A JOB",
		hint = "Follow the gold trail - scroll in close for your shovel",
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
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.new(0.5, 0, 0, 56)
	card.Size = UDim2.new(0.54, 0, 0, 72)
	card.BackgroundColor3 = Color3.fromRGB(64, 96, 255)
	card.BorderSizePixel = 0; card.Parent = gui
	corner(card, 18); stroke(card, WHITE, 3.5)
	pcall(function()
		local cap = Instance.new("UISizeConstraint")
		cap.MinSize = Vector2.new(320, 72); cap.MaxSize = Vector2.new(580, 72)
		cap.Parent = card
		local grad = Instance.new("UIGradient")
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(56, 150, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 80, 255)),
		})
		grad.Rotation = 18; grad.Parent = card
	end)
	local stepPill = Instance.new("Frame")
	stepPill.Position = UDim2.new(0, 74, 0, -11); stepPill.Size = UDim2.new(0, 196, 0, 24)
	stepPill.BackgroundColor3 = Color3.fromRGB(255, 170, 32)
	stepPill.BorderSizePixel = 0; stepPill.Parent = card
	corner(stepPill, 12); stroke(stepPill, WHITE, 2.5)
	local stepLabel = label(stepPill, "TUTORIAL  STEP 1", UDim2.new(1, 0, 1, 0),
		UDim2.new(0, 0, 0, 0), 13, Color3.fromRGB(70, 38, 0), Enum.TextXAlignment.Center)
	local iconCircle = Instance.new("Frame")
	iconCircle.Position = UDim2.new(0, 12, 0.5, -25); iconCircle.Size = UDim2.new(0, 50, 0, 50)
	iconCircle.BackgroundColor3 = CFG.accent; iconCircle.BorderSizePixel = 0
	iconCircle.Parent = card
	corner(iconCircle, 25); stroke(iconCircle, WHITE, 3)
	label(iconCircle, CFG.symbol, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0),
		26, WHITE, Enum.TextXAlignment.Center)
	local titleLabel = label(card, CFG.title, UDim2.new(1, -196, 0, 40),
		UDim2.new(0, 74, 0, 8), 19, WHITE)
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	local subLabel = label(card, CFG.hint, UDim2.new(1, -196, 0, 22),
		UDim2.new(0, 74, 0, 47), 12, Color3.fromRGB(220, 235, 255))
	local progPill = Instance.new("Frame")
	progPill.AnchorPoint = Vector2.new(1, 0.5)
	progPill.Position = UDim2.new(1, -12, 0.5, 0); progPill.Size = UDim2.new(0, 104, 0, 40)
	progPill.BackgroundColor3 = Color3.fromRGB(46, 204, 96)
	progPill.BorderSizePixel = 0; progPill.Parent = card
	corner(progPill, 14); stroke(progPill, WHITE, 2.5)
	local progLabel = label(progPill, "START", UDim2.new(1, -6, 1, 0),
		UDim2.new(0, 3, 0, 0), 15, WHITE, Enum.TextXAlignment.Center)
	-- compass pill (top right)
	local compass = Instance.new("Frame")
	compass.Name = "RefBarCompass"; compass.AnchorPoint = Vector2.new(1, 0)
	compass.Position = UDim2.new(1, -14, 0, 56); compass.Size = UDim2.new(0, 168, 0, 38)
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
	-- CHEVRON TRAIL (Bobby: arrows, not blocks): each marker is two
	-- angled bars forming a > that flows toward the target.
	local trailParts = {}
	for i = 1, 14 do
		local chev = {}
		for _, side in ipairs({ "l", "r" }) do
			local p = Instance.new("Part")
			p.Name = "RefBarChevron"; p.Size = Vector3.new(0.62, 0.34, 2.15)
			p.Color = GOLD; p.Material = Enum.Material.Neon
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
		-- compass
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
			if not objectiveSrc or not objectiveSrc.Parent
				or not moneySrc or not moneySrc.Parent then
				findSources()
			end
			if objectiveSrc then
				local t = objectiveSrc.Text or ""
				if t ~= "" and t ~= lastObjective then
					if lastObjective ~= "" then step = math.min(step + 1, 9) end
					lastObjective = t
					local clean = string.gsub(t, "^Next:%s*", "")
					clean = string.gsub(clean, "^START:%s*", "")
					titleLabel.Text = clean
					stepLabel.Text = "TUTORIAL  STEP " .. step
					local pct = string.match(t, "(%d+%%)")
					progLabel.Text = pct or (step == 1 and "START" or "STEP " .. step)
				end
			end
			if moneySrc then
				local coins = parseCoins(moneySrc.Text)
				if coins then
					if lastCoins and coins ~= lastCoins then
						floatGain(coins - lastCoins)
						progLabel.Text = "$" .. coins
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
		-- No hub trail: jobs live in the TAKE A JOB tab (Bobby
		-- Jan 1, board removed). WorkerE chevrons aim at the
		-- nearest uncleared snow on site.
		local showTrail = false
		if false and hrp then
			local target = Vector3.new(0, 4, 66) -- spawn (dead block)
			local dist = (Vector3.new(target.X, hrp.Position.Y, target.Z) - hrp.Position).Magnitude
			if dist > 9 and dist < 230 then
				showTrail = true
				local from = hrp.Position + Vector3.new(0, -2.4, 0)
				local to = Vector3.new(target.X, hrp.Position.Y - 2.4, target.Z)
				local dir = to - from
				local yaw = math.atan2(dir.X, dir.Z)
				local flow = (now * 1.9) % 1 -- chevrons march toward target
				for i, chev in ipairs(trailParts) do
					local t = ((i - 1 + flow) / #trailParts) * 0.92 + 0.04
					local pos = from + dir * t
					pos = Vector3.new(pos.X, pos.Y + 0.35
						+ math.sin(now * 5 - i * 0.85) * 0.18, pos.Z)
					local base = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
					local pulse = 0.9 + 0.25 * math.sin(now * 5 - i * 0.85)
					for _, side in ipairs({ "l", "r" }) do
						local p = chev[side]
						p.Size = Vector3.new(0.62, 0.34, 2.15 * pulse)
						p.CFrame = base * CFrame.new((side == "l" and -0.66 or 0.66) * pulse, 0, -0.12)
							* CFrame.Angles(0, math.rad(side == "l" and 38 or -38), 0)
						p.Transparency = 0.05 + 0.35 * t
						if p.Parent ~= Workspace then p.Parent = Workspace end
					end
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
	print("REFBAR client ready: tutorial card, compass, trail, viewmodel")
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
		accent = {64, 196, 255},
		accent2 = {150, 230, 255},
		objY = 128,
		railY = 222,
		railSide = "left", -- left rail; action column shifted right, minimap stays right
		tab1 = "CONTRACTS", -- management/track list; taking work is TAKE A JOB only
		tab2 = "WORKERS",
		tab3 = "STATS",
		panelTitle = "WORKERS & CONTRACTS",
		panelFoot = "CONTRACTS = track work • WORKERS = hire/manage crew • STATS = career • M opens/closes",
		npcName = "Sven — Snow Shop Owner",
		npcShort = "Sven",
		npcSeed = 23,
		roles = {"Shoveler", "Salter", "Blower", "Plow Hand"},
		objStart = "Tap TAKE A JOB to start",
		objSub = "QUICK driveways first — TAKE A JOB, arrows guide you on site",
		objWork = "Clear",
		careerName = "Snow career",
		crewHint = "Invite crew from the CO-OP CREW panel.",
		landmarks = {"Homeowner", "Shop"},
		npcParts = {["Homeowner"] = true},
		lines = {"Sven here. SHOP Steel-Edge Shovel (60 starter coins) first, then grab a QUICK driveway in TAKE A JOB.", "Scoop with LMB, throw it clear of the path. Salt stops it icing back over.", "Watch the objective card: step, distance, and how much is cleared. Big jobs re-cover while it snows!", "Left rail: CONTRACTS tracks work, WORKERS hires/manages your crew, STATS is your career. TAKE A JOB starts work."}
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
		if s ~= "" then buttonArt(b, s, (z or 46) + 1) end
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

	-- ===== objective card (top-right, below existing JOBS/SHOP row) =====
	local objCard = chunky(root, UDim2.fromOffset(292, 92), UDim2.new(1, -306, 0, CFG.objY),
		Color3.fromRGB(38, 48, 92), Color3.fromRGB(64, 84, 150), 18, 40)
	objCard.Name = "WorkerE_Objective"
	local objStep = txt(objCard, "STEP 1/3", UDim2.fromOffset(104, 24), UDim2.fromOffset(12, 6), 14, GOLD)
	local objDist = txt(objCard, "", UDim2.fromOffset(150, 24), UDim2.fromOffset(130, 6), 13,
		Color3.fromRGB(160, 255, 200), Enum.TextXAlignment.Right)
	local objTitle = txt(objCard, CFG.objStart, UDim2.fromOffset(268, 30), UDim2.fromOffset(12, 28), 17, WHITE)
	local objSub = txt(objCard, "", UDim2.fromOffset(268, 22), UDim2.fromOffset(12, 56), 13,
		Color3.fromRGB(205, 220, 245))
	local objBarBack = mk("Frame", { Size = UDim2.fromOffset(268, 10), Position = UDim2.fromOffset(12, 78),
		BackgroundColor3 = Color3.fromRGB(20, 26, 54), BorderSizePixel = 0, ZIndex = 44 }, objCard)
	corner(objBarBack, 5)
	local objBar = mk("Frame", { Size = UDim2.new(0.05, 0, 1, 0), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = GREEN,
		BorderSizePixel = 0, ZIndex = 45 }, objBarBack)
	corner(objBar, 5)
	local objHit = mk("TextButton", { Text = "", Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1, ZIndex = 47 }, objCard)

	-- ===== left icon rail =====
	local railPos = CFG.railSide == "right" and UDim2.new(1, -68, 0, CFG.railY) or UDim2.fromOffset(10, CFG.railY)
	local rail = mk("Frame", { Name = "WorkerE_Rail", Size = UDim2.fromOffset(58, 5 * 58),
		Position = railPos, BackgroundTransparency = 1, ZIndex = 40 }, root)
	local railBtns = {}
	local function railBtn(i, glyph, labelText, color, color2)
		local b = btn(rail, "", UDim2.fromOffset(54, 54), UDim2.fromOffset(0, (i - 1) * 58), color, color2, 15, 41)
		b.Name = "Rail_" .. labelText
		buttonArt(b, labelText, 47)
		txt(b, labelText, UDim2.fromOffset(54, 16), UDim2.fromOffset(0, 36), #labelText > 7 and 8 or 10, WHITE, Enum.TextXAlignment.Center, 48)
		railBtns[labelText] = b
		return b
	end
	railBtn(1, "", CFG.tab1, GREEN, Color3.fromRGB(120, 255, 170))
	railBtn(2, "", CFG.tab2, Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255))
	railBtn(3, "", "MAP", Color3.fromRGB(64, 196, 255), Color3.fromRGB(150, 230, 255))
	railBtn(4, "", "TALK", Color3.fromRGB(255, 110, 199), Color3.fromRGB(255, 170, 225))
	railBtn(5, "", "TRAIL", Color3.fromRGB(255, 170, 0), Color3.fromRGB(255, 215, 90))

	-- ===== minimap (next to rail; landmarks from real workspace parts) =====
	local mapPos = UDim2.new(1, -236, 0, CFG.railY) -- minimap right, clear of mode buttons (bottom) + objective (above)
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
				note = "CONTRACTS only tracks work. To start, use TAKE A JOB.",
				role = j.tier == "big" and "Big project" or "Quick job" }
		end
		return rows
	end
	-- hiring board: named candidates, stars/speed/skill/stamina/wage,
	-- HIRE / FIRE / ASSIGN. REAL server crew: hires persist in the
	-- DataStore, server models shovel at your job site, wage is paid
	-- at job finish only for crew who cleared snow (QUICK = wage,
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
				or string.format("Real crew: saved to your account, shovels at your job site as %s. Wage $%d/QUICK, $%d/BIG, paid at finish only if they cleared snow (crew total capped at 35%% of your pay). ASSIGN cycles role: Shoveler/Salter (ice)/Blower (wide)/Plow Hand (ridge+deep). They rest on stamina and stop at 92%% so you land the finish.", role, wage, wage * 6),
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
				if d.Name == "JobsPanel" or d.Name == "ShopPanel" or d.Name == "SoundPanel"
					or d.Name == "R8_TrophiesPanel" or d.Name == "R8_AccessPanel"
					or d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop" then d.Visible = false end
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
		objSub.Text = "Fire " .. row.name .. "? Wages for snow they already cleared are still due at finish. Tap SURE? to confirm."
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
			if row.hired and R.WorkerAction then R.WorkerAction:FireServer("assign", row.id) end -- was firing assign for candidates
			objSub.Text = row.hired and (row.name .. " role cycling - server confirms")
				or ("Hire " .. row.name .. " first, then ASSIGN")
			return
		end
		if row.worker then
			if row.hired and not fireArmedFor(row) then return armFire(row) end
			fireArm.id = nil
			if CFG.kind == "soap" then
				ActionR:FireServer(row.hired and "fire" or "hire")
				objSub.Text = row.hired and ("Fired " .. row.name) or ("Hiring " .. row.name .. "…")
				return
			end
			if R.WorkerAction then
				R.WorkerAction:FireServer(row.hired and "fire" or "hire", row.id)
			end
			objSub.Text = row.hired and ("Firing " .. row.name .. " - server confirms")
				or ("Hiring " .. row.name .. " (" .. row.role .. ", $" .. row.wage
					.. "/QUICK, $" .. (row.wage * 6) .. "/BIG at finish)")
			return
		end
		trackedName = row.name
		objSub.Text = "Tracking: " .. row.name .. " — tap TAKE A JOB to start it (arrows guide you on site)"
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
	local function boardPos() -- legacy name; hub has no trail target
		return nil -- jobs are in the TAKE A JOB tab (board removed)
	end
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
		return boardPos()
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
		-- Crew D: starter-buy step first, matching the top-centre card
		-- (SHOP Steel-Edge 60) -- this card used to say "Take a job"
		-- while the other objective said SHOP first.
		if (state.jobsDone or 0) == 0 and state.tiers
			and (state.tiers.shovel or 0) == 0 and (state.coins or 0) >= 60 then
			return 1, 3, "SHOP: Steel-Edge Shovel (60)",
				"Starter coins — then TAKE A JOB, QUICK driveway", 0.08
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
		if processed then return end
		if input.KeyCode == Enum.KeyCode.E then eHeldAt = os.clock() end
		if input.KeyCode == Enum.KeyCode.M then
			if panel.Visible then showOnly(nil) else openPanel(curTab) end
		end
		if input.KeyCode == Enum.KeyCode.T then openDlg() end
		if input.KeyCode == Enum.KeyCode.Escape and hidden.Visible then showOnly(nil) end
	end) end
	if UIS.InputEnded then UIS.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.E then eHeldAt = nil end
	end) end

	local tickN = 0
	local lastPanelSig = nil
	local function onTick()
		tickN += 1
		if tickN % 6 ~= 0 then return end -- ~10 Hz UI refresh
		fitScale()
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local step, total, title, sub, frac = objective()
		objStep.Text = "STEP " .. step .. "/" .. total
		objTitle.Text = title
		if not trackedName or (state and state.job) then objSub.Text = sub end
		objBar.Size = UDim2.new(clamp(frac, 0.03, 1), 0, 1, 0)
		-- Crew D (PW WORKERS-panel class): hire/fire/assign rebuild
		-- ran on click, before the server StateUpdate landed, and
		-- nothing rebuilt on arrival -- rows stayed stale (HIRE on
		-- an already-hired worker). Rebuild when the panel is open
		-- and coins/workers signature actually changes.
		if panel.Visible and state then
			local sig = tostring(state.coins or state.cash or 0)
			if type(state.workers) == "table" then
				local ids = {}
				for id in pairs(state.workers) do ids[#ids + 1] = tostring(id) end
				table.sort(ids)
				for _, id in ipairs(ids) do
					local w = state.workers[id]
					sig ..= "|" .. id .. ":" .. tostring(type(w) == "table" and (w.hired and (w.role or "hired") or "-") or w)
				end
			else
				sig ..= "|" .. tostring(state.workers or 0)
			end
			if sig ~= lastPanelSig then lastPanelSig = sig; rebuildList() end
		end
		-- compact objective while a job card is already on screen
		local compact = CFG.kind == "jobs" and state and state.job ~= nil
		objCard.Size = UDim2.fromOffset(292, compact and 58 or 92)
		objSub.Visible = not compact
		objBarBack.Visible = not compact
		local tgt = targetPos()
		scanLandmarks()
		-- trail + distance
		if hrp and tgt then
			local dist = (tgt - hrp.Position).Magnitude
			local minD = (state and state.location == "site") and 7 or 14
			objDist.Text = dist > minD and (math.floor(dist) .. "m ▸") or "HERE ✓"
			local flow = (os.clock() * 1.9) % 1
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
		-- crew models are server-owned (visible scoop-lift-toss at site)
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

-- DEEP-UI snow (2026-12-31): playful clear HOW-TO button + card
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
btn.Size = UDim2.fromOffset(196, 56); btn.Position = UDim2.new(0, 18, 1, -142)
btn.BackgroundColor3 = Color3.fromRGB(52,140,255); btn.TextColor3 = Color3.fromRGB(255,255,255)
btn.Font = Enum.Font.GothamBlack; btn.TextSize = 20; btn.Text = "HOW TO PLAY"
btn.AutoButtonColor = true; btn.BorderSizePixel = 0; btn.Parent = gui; corner(btn, 16); stroke(btn, Color3.fromRGB(24,34,52), 3)
local card = Instance.new("Frame"); card.Name = "DeepHowToCard"; card.Visible = false
card.Size = UDim2.fromOffset(460, 330); card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5); card.BackgroundColor3 = Color3.fromRGB(24,34,52)
card.BorderSizePixel = 0; card.Parent = gui; corner(card, 20); stroke(card, Color3.fromRGB(255,196,64), 4)
local head = Instance.new("TextLabel"); head.Size = UDim2.new(1, -24, 0, 52)
head.Position = UDim2.fromOffset(12, 10); head.BackgroundTransparency = 1
head.Font = Enum.Font.GothamBlack; head.TextSize = 26; head.TextColor3 = Color3.fromRGB(255,214,92)
head.Text = "SNOW SHOVEL - HOW TO PLAY"; head.Parent = card
local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 0, 196)
body.Position = UDim2.fromOffset(18, 66); body.BackgroundTransparency = 1
body.Font = Enum.Font.GothamBold; body.TextSize = 19; body.TextColor3 = Color3.fromRGB(245,240,228)
body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
body.TextYAlignment = Enum.TextYAlignment.Top
body.Text = table.concat({
    "1. SHOP Steel-Edge Shovel (60 starter coins) first.",
    "2. Then TAKE A JOB: QUICK job first, BIG house later.",
    "3. Hold LEFT CLICK to scoop, throw snow in the pile.",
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
btn.Activated:Connect(function() -- one modal (Leaf parity)
  local open = not card.Visible
  if open then local pg = player:FindFirstChildOfClass("PlayerGui")
    if pg then for _, d in ipairs(pg:GetDescendants()) do
      if d.Name == "JobsPanel" or d.Name == "ShopPanel" or d.Name == "SoundPanel"
        or d.Name == "R8_TrophiesPanel" or d.Name == "R8_AccessPanel"
        or d.Name == "WorkerE_Hidden" then d.Visible = false end
    end end
  end
  setCard(open)
end)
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
local target = Vector3.new(0, 3, 66) -- spawn (disabled trail)
local function tick()
  local char = player.Character
  local hrp = char and char:FindFirstChild("HumanoidRootPart")
  if not hrp then return end
  local from = hrp.Position
  local dist = (target - from).Magnitude
  -- Disabled duplicate: this wedge trail always aimed at the
  -- hub board, including from inside a job site (pointing back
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

-- GLOSSY-UI snow (2026-12-31, RoCode bar: glossy gradient pills,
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
    g.Rotation = 90; g.Parent = b -- vertical pill gloss; themed art carries the shine, no diagonal streak
  end
  if not b:FindFirstChildOfClass("UICorner") then
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = b
  end
  if not b:FindFirstChildOfClass("UIStroke") then
    local s = Instance.new("UIStroke"); s.Color = INK; s.Thickness = 2.5 + (seed % 3) * 0.5
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; s.Parent = b
  end
  buttonArt(b, b.Text)
  -- bold outlined text
  pcall(function()
    -- keep bespoke per-button font (plow/shovel/snowman families differ)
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
		elseif kind == "frost" then -- Crew B: crystalline frost spokes
			local fu, fv = (u % 2.4) - 1.2, (v % 2.4) - 1.2
			local r = math.sqrt(fu * fu + fv * fv)
			local spoke = math.abs(math.sin(math.atan2(fv, fu) * 3)) < 0.16 and r < 1.05
			local base = 0.9 + vnoise(u, v, 2.8) * 0.22
			if spoke then return 1.32 * base, true end
			return base, hash2(math.floor(u * 9), math.floor(v * 9)) > 0.97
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
-- talk / trail + Snow game icons, over each button's own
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
	local GAME = { "UI_SnowPlowIcon", "UI_SnowflakeIcon", "UI_SnowIcon" }
	local GAME2 = { "UI_SnowflakeIcon", "UI_SnowPlowIcon" }
	-- ordered: first match wins. side = where that button's drawn art lives.
	local RULES = {
		{ "TAKE A JOB", GAME, "left" }, { "TAKE JOB", GAME, "left" },
		{ "SHOP", AWNING, "left" }, { "SCOOP", GAME2, "right" },
		{ "SHOVEL", GAME2, "left" }, { "BLOWER", GAME2, "left" },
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

	print("[MuseIcons] Snow icon slots wired (drawn fallback until MuseTextures IDs land)")
end)()

-- crewB next-goal HUD: always-on scarf tag (matte ice-blue, white
-- fringe ticks - own design, no gloss template). Cheapest next gear
-- + cost + coin progress; READY state when affordable.
do
	local tag = Instance.new("Frame"); tag.Name = "NextGoalHUD"
	tag.Size = UDim2.fromOffset(322, 58); tag.Position = UDim2.new(0, 14, 1, -128)
	tag.BackgroundColor3 = Color3.fromRGB(38, 96, 140); tag.BorderSizePixel = 0
	tag.Rotation = 1.5; tag.ZIndex = 40; tag.Parent = gui
	local stripe = Instance.new("Frame"); stripe.Size = UDim2.fromOffset(322, 10)
	stripe.BackgroundColor3 = Color3.fromRGB(240, 248, 255); stripe.BorderSizePixel = 0
	stripe.ZIndex = 41; stripe.Parent = tag
	for i = 0, 10 do
		local fringe = Instance.new("Frame"); fringe.Size = UDim2.fromOffset(4, 12)
		fringe.Position = UDim2.fromOffset(8 + i * 30, 58)
		fringe.BackgroundColor3 = Color3.fromRGB(240, 248, 255); fringe.BorderSizePixel = 0
		fringe.ZIndex = 40; fringe.Parent = tag
	end
	local lbl = Instance.new("TextLabel"); lbl.Name = "NextGoalText"
	lbl.Size = UDim2.fromOffset(302, 26); lbl.Position = UDim2.fromOffset(10, 13)
	lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 15
	lbl.TextColor3 = Color3.fromRGB(255, 255, 255); lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd; lbl.ZIndex = 42; lbl.Parent = tag
	lbl.Text = "NEXT: Steel-Edge Shovel - 60 coins"
	local barBg = Instance.new("Frame"); barBg.Size = UDim2.fromOffset(302, 9)
	barBg.Position = UDim2.fromOffset(10, 42); barBg.BackgroundColor3 = Color3.fromRGB(18, 44, 66)
	barBg.BorderSizePixel = 0; barBg.ZIndex = 41; barBg.Parent = tag
	local bar = Instance.new("Frame"); bar.Size = UDim2.fromScale(0, 1)
	bar.BackgroundColor3 = Color3.fromRGB(255, 196, 64); bar.BorderSizePixel = 0
	bar.ZIndex = 42; bar.Parent = barBg
	local NAMES = { shovel = "Better Shovel", boots = "Better Boots", gloves = "Better Gloves",
		salt = "Salt Spreader", saltbag = "Big Salt Hopper", blower = "Snowblower", blower2 = "Two-Stage Blower" }
	task.spawn(function()
		while true do
			task.wait(0.3)
			local coins = (state and state.coins) or 0
			local bestName, bestPrice = nil, nil
			if state and state.prices then
				for id, price in pairs(state.prices) do
					if type(price) == "number" and NAMES[id] and (not bestPrice or price < bestPrice) then
						bestName, bestPrice = NAMES[id], price
					end
				end
			end
			if bestPrice then
				local ready = coins >= bestPrice
				lbl.Text = (ready and "READY - buy " or "NEXT: ") .. bestName .. " - " .. bestPrice
					.. " coins (" .. coins .. "/" .. bestPrice .. ")"
				bar.Size = UDim2.fromScale(math.clamp(coins / math.max(bestPrice, 1), 0, 1), 1)
				bar.BackgroundColor3 = ready and Color3.fromRGB(80, 230, 130) or Color3.fromRGB(255, 196, 64)
			else
				lbl.Text = "All gear owned - chase 95%+ tips"
				bar.Size = UDim2.fromScale(1, 1)
			end
		end
	end)
end

----------------------------------------------------------------------
-- Crew B unique UI motif: snowflake chip. Shaped icon chip, bottom-left,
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
	chip.BackgroundColor3 = Color3.fromRGB(24, 78, 122); chip.BorderSizePixel = 0
	chip.Active = false; chip.Parent = gui
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 14); corner.Parent = chip
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(140, 220, 255); stroke.Thickness = 3; stroke.Parent = chip
	local function F(x, y, w, h, rot, r, g, b)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.new(0, x, 0, y); f.Size = UDim2.new(0, w, 0, h)
		f.Rotation = rot or 0; f.BackgroundColor3 = Color3.fromRGB(r, g, b)
		f.BorderSizePixel = 0; f.Active = false; f.Parent = chip
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = f
		return f
	end

	F(26, 23, 34, 6, 0, 220, 244, 255)
	F(26, 23, 34, 6, 60, 220, 244, 255)
	F(26, 23, 34, 6, 120, 220, 244, 255)
	F(26, 23, 12, 12, 0, 255, 255, 255)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0, 0.5); label.Position = UDim2.new(0, 52, 0.5, 0)
	label.Size = UDim2.new(0, 114, 0, 34); label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack; label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "SNOW CREW"; label.Active = false; label.Parent = chip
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
