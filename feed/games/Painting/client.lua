--!nonstrict
--[[
	House Painting Simulator -- CLIENT (LocalScript, StarterPlayerScripts)
	Hold + drag to roll/brush paint where the tool passes. Paint is a
	client EditableImage pixel mask per surface (paint ADD, crisp
	edges, roller-width stripe with feathered rim; brush = thin line).
	Server owns coverage/pay; strokes arrive via PaintStroke, surfaces
	+ already-painted nodes via PaintInit (resume repaints node discs).
	If EditableImage creation fails (published place without Mesh/Image
	APIs enabled), falls back to overlapping soft discs -- never squares.
	No uploaded textures / external asset IDs. Not Studio-playtested.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local AssetService = nil
pcall(function() AssetService = game:GetService("AssetService") end)

local state = nil
local remotes = {}
-- Round 3 settings (persisted server-side via SetSettings)
local settings = { volume = 0.8, muted = false, particles = true, shake = true, hints = true, detail = "high",
	textScale = 1, reducedMotion = false, colorblind = false, promptKey = "E" } -- round 8 a11y
local settingsDirtyUntil = 0
local function fire(name, ...)
	if remotes[name] then remotes[name]:FireServer(...) end
end

---------------------------------------------------------------- SOUND (round 3)
-- Central config: EMPTY asset IDs by default (no invented IDs).
-- Fill an ID and that hook plays; empty = silent-safe, no Sound
-- instance is even created. Categories: verb/ui/ambient/success/error.
local SOUND = {
	verb = { start = "", loop = "", stop = "" },       -- roller/brush drag
	ui = { click = "", open = "" },
	ambient = { hub = "", site = "" },
	success = { milestone = "", complete = "", buy = "", levelup = "" },
	error = { toast = "" },
}
local CAT_VOL = { verb = 0.7, ui = 0.5, ambient = 0.35, success = 0.8, error = 0.6 }
local soundCache = {}
local soundLoops = {}
local function getSound(cat, key)
	local id = SOUND[cat] and SOUND[cat][key]
	if not id or id == "" then return nil end
	local cacheKey = cat .. "." .. key
	if soundCache[cacheKey] then return soundCache[cacheKey] end
	local snd = nil
	pcall(function()
		snd = Instance.new("Sound")
		snd.Name = "Sfx_" .. cacheKey
		snd.SoundId = id
		snd.Volume = (CAT_VOL[cat] or 0.6) * settings.volume
		snd.Parent = player:WaitForChild("PlayerGui")
	end)
	soundCache[cacheKey] = snd
	return snd
end
local function playSound(cat, key)
	if settings.muted then return end
	local snd = getSound(cat, key)
	if snd then pcall(function() snd:Play() end) end
end
local function loopSound(cat, key)
	if settings.muted then return end
	local cacheKey = cat .. "." .. key
	if soundLoops[cacheKey] then return end
	local snd = getSound(cat, key)
	if not snd then return end
	soundLoops[cacheKey] = snd
	pcall(function() snd.Looped = true snd:Play() end)
end
local function stopLoop(cat, key)
	local cacheKey = cat .. "." .. key
	local snd = soundLoops[cacheKey]
	soundLoops[cacheKey] = nil
	if snd then pcall(function() snd:Stop() end) end
end
local function applyVolume()
	for cacheKey, snd in pairs(soundCache) do
		if snd then
			local cat = string.match(cacheKey, "^(%w+)%.")
			pcall(function() snd.Volume = (CAT_VOL[cat] or 0.6) * settings.volume end)
		end
	end
	if settings.muted then
		for cacheKey, snd in pairs(soundLoops) do
			if snd then pcall(function() snd:Stop() end) end
			soundLoops[cacheKey] = nil
		end
	end
end
local function pushSettings()
	settingsDirtyUntil = os.clock() + 1.2
	fire("SetSettings", { volume = settings.volume, muted = settings.muted,
		particles = settings.particles, shake = settings.shake, hints = settings.hints,
		detail = settings.detail, textScale = settings.textScale,
		reducedMotion = settings.reducedMotion, colorblind = settings.colorblind,
		promptKey = settings.promptKey })
	applyVolume()
end

-- WAVE4 client detail LOD: server tags small non-colliding decor
-- (speckle/tufts/flowers/grain) with LODDecor; fade it out with
-- LocalTransparencyModifier beyond a radius so distant hub/site
-- dressing costs no fill. Never tagged: gameplay, collision,
-- signs, canopies, NPCs. Detail High = 210 studs, Balanced = 95.
local function startLOD()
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
startLOD()

local ambientMode = nil
local function setAmbient(mode)
	if ambientMode == mode then return end
	if ambientMode then stopLoop("ambient", ambientMode) end
	ambientMode = mode
	loopSound("ambient", mode)
end

---------------------------------------------------------------- UI HELPERS
local gui = Instance.new("ScreenGui")
gui.Name = "PaintingGui"
gui.IgnoreGuiInset = false -- spawn-fix: HUD below Roblox topbar
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function make(className, props, parent)
	local o = Instance.new(className)
	for k, v in pairs(props or {}) do o[k] = v end
	o.Parent = parent
	return o
end
local function corner(parent, r)
	make("UICorner", { CornerRadius = UDim.new(0, r or 8) }, parent)
end
local function label(parent, text, size, pos, fontSize, color, align)
	return make("TextLabel", { Text = text, Size = size, Position = pos,
		BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.GothamBold,
		TextSize = fontSize or 16, TextColor3 = color or Color3.fromRGB(255, 255, 255),
		TextXAlignment = align or Enum.TextXAlignment.Left, TextWrapped = true }, parent)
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
	local WOOD = Color3.fromRGB(222, 184, 135)
	if has("TAKE") or has("JOBS") or has("RESUME") then
		-- artist palette filling the left end, label flows right of it
		sh(4, 5, 40, 34, WOOD, 0.05, -8); sh(12, 24, 10, 10, Color3.fromRGB(120, 84, 50), 0.1)
		sh(9, 9, 11, 11, Color3.fromRGB(255, 80, 80), 0.05); sh(22, 8, 11, 11, Color3.fromRGB(255, 210, 60), 0.05)
		sh(27, 19, 11, 11, Color3.fromRGB(70, 160, 255), 0.05); sh(10, 20, 9, 9, Color3.fromRGB(90, 220, 120), 0.05)
		sh(38, 2, 6, 30, Color3.fromRGB(150, 100, 60), 0.1, 24, 3) -- brush handle
		sh(44, 26, 12, 9, Color3.fromRGB(255, 120, 180), 0.15, 24) -- wet bristles
		pad(58); b.Font = Enum.Font.FredokaOne; b.Rotation = -1
	elseif has("SHOP") or has("BUY") then
		-- open paint can, drip running down its front
		sh(7, 12, 30, 34, Color3.fromRGB(235, 238, 245), 0.05, 0, 6)
		sh(5, 7, 34, 9, Color3.fromRGB(255, 90, 120), 0.05, 0, 4)
		sh(14, 15, 9, 22, Color3.fromRGB(255, 90, 120), 0.15, 0, 4)
		sh(11, 30, 22, 10, Color3.fromRGB(70, 160, 255), 0.2, 0, 3)
		pad(46); b.Font = Enum.Font.Bangers; b.Rotation = 1
	elseif has("ROLLER") then
		-- roller sleeve across the top, handle dropping at the right
		sh(8, 4, 86, 15, Color3.fromRGB(255, 240, 210), 0.08, -2, 7)
		sh(8, 4, 40, 15, Color3.fromRGB(255, 150, 190), 0.25, -2, 7)
		shr(12, 16, 7, 26, Color3.fromRGB(90, 90, 100), 0.1, 0, 3)
		b.Font = Enum.Font.GothamBlack
	elseif has("BRUSH") then
		-- diagonal brush, bristles loaded at bottom-left
		sh(10, 26, 20, 14, Color3.fromRGB(255, 170, 60), 0.08, 32)
		sh(24, 8, 8, 34, Color3.fromRGB(170, 110, 65), 0.05, 32, 4)
		sh(18, 20, 14, 8, Color3.fromRGB(200, 205, 215), 0.1, 32, 3)
		pad(48); b.Font = Enum.Font.FredokaOne
	elseif has("DIP") then
		-- paint surface sloshing along the bottom edge
		shb(2, 1, 34, 16, Color3.fromRGB(90, 200, 255), 0.18)
		shb(30, 1, 40, 20, Color3.fromRGB(90, 200, 255), 0.12)
		shb(66, 1, 34, 15, Color3.fromRGB(90, 200, 255), 0.2)
		sh(18, 6, 12, 7, Color3.fromRGB(255, 255, 255), 0.55, -12)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("COLOR") then
		-- rainbow bands arcing over the top
		sh(6, 3, 108, 9, Color3.fromRGB(255, 80, 80), 0.15, -2)
		sh(10, 10, 100, 8, Color3.fromRGB(255, 180, 60), 0.18, -2)
		sh(14, 16, 92, 8, Color3.fromRGB(90, 220, 120), 0.2, -2)
		sh(18, 22, 84, 7, Color3.fromRGB(80, 160, 255), 0.22, -2)
		b.Font = Enum.Font.FredokaOne
	elseif has("CONTRACT") or has("TRACK") then
		-- clipboard contract with ruled lines + clip
		sh(8, 6, 30, 40, Color3.fromRGB(250, 244, 220), 0.05, -3, 5)
		sh(16, 3, 14, 8, Color3.fromRGB(150, 155, 165), 0.05, -3, 3)
		for i = 0, 3 do sh(13, 16 + i * 7, 20 - i * 3, 3, Color3.fromRGB(90, 100, 130), 0.25, -3, 2) end
		pad(46); b.Font = Enum.Font.GothamBold
	elseif has("WORKER") or has("CREW") or has("HIRE") then
		-- two painter heads + shoulders along the bottom
		shb(8, 0, 26, 16, Color3.fromRGB(255, 120, 150), 0.1); sh(14, 8, 15, 15, Color3.fromRGB(255, 214, 170), 0.05)
		sh(12, 5, 19, 8, Color3.fromRGB(70, 160, 255), 0.05, -6) -- cap
		shr(8, 22, 26, 16, Color3.fromRGB(90, 200, 140), 0.1); shr(14, 8, 15, 15, Color3.fromRGB(200, 150, 105), 0.05)
		shr(12, 5, 19, 8, Color3.fromRGB(255, 190, 60), 0.05, 6)
		b.Font = Enum.Font.FredokaOne
	elseif has("MAP") or has("TRAIL") then
		-- folded map panels + destination pin
		shb(4, 2, 30, 18, Color3.fromRGB(190, 235, 190), 0.15, 0, 4)
		shb(34, 2, 30, 22, Color3.fromRGB(220, 245, 200), 0.12, 0, 4)
		shb(64, 2, 30, 18, Color3.fromRGB(190, 235, 190), 0.15, 0, 4)
		shr(10, 5, 16, 16, Color3.fromRGB(255, 70, 70), 0.05); shr(15, 10, 6, 6, Color3.fromRGB(255, 255, 255), 0.05)
		b.Font = Enum.Font.GothamBold
	elseif has("TALK") or has("NEXT") or has("SKIP") then
		-- speech bubble taking the right end
		shr(5, 6, 34, 24, Color3.fromRGB(255, 255, 255), 0.08)
		shr(12, 28, 12, 10, Color3.fromRGB(255, 255, 255), 0.08, 35, 3)
		shr(24, 15, 6, 6, Color3.fromRGB(90, 90, 120), 0.15); shr(15, 15, 6, 6, Color3.fromRGB(90, 90, 120), 0.15)
		b.Font = Enum.Font.FredokaOne; b.Rotation = 1
	elseif has("FINISH") or has("DONE") then
		-- paint splat + bold check
		shr(4, 4, 38, 38, Color3.fromRGB(255, 210, 60), 0.18, 18, 14)
		shr(24, 22, 18, 7, Color3.fromRGB(255, 255, 255), 0.05, 42, 3)
		shr(6, 14, 24, 7, Color3.fromRGB(255, 255, 255), 0.05, -48, 3)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("HUB") or has("RETURN") or has("LEAVE") or has("EXIT") then
		-- little house at the right end
		shr(8, 18, 28, 24, Color3.fromRGB(255, 240, 215), 0.08, 0, 4)
		shr(10, 6, 24, 24, Color3.fromRGB(220, 90, 80), 0.08, 45, 4)
		shr(18, 28, 9, 14, Color3.fromRGB(120, 80, 55), 0.08, 0, 3)
		b.Font = Enum.Font.GothamBold
	elseif has("TROPH") then
		shr(10, 6, 26, 22, Color3.fromRGB(255, 205, 60), 0.05, 0, 8)
		shr(19, 27, 8, 10, Color3.fromRGB(230, 170, 40), 0.05, 0, 3)
		shr(13, 36, 20, 6, Color3.fromRGB(160, 110, 50), 0.05, 0, 3)
		b.Font = Enum.Font.LuckiestGuy; b.Rotation = -1
	elseif has("STAT") then
		shb(8, 3, 12, 16, Color3.fromRGB(255, 120, 150), 0.12, 0, 3)
		shb(24, 3, 12, 26, Color3.fromRGB(255, 210, 60), 0.12, 0, 3)
		shb(40, 3, 12, 36, Color3.fromRGB(90, 220, 140), 0.12, 0, 3)
		pad(60); b.Font = Enum.Font.GothamBlack
	elseif t == "X" or has("CLOSE") or has("DECLINE") or has("FIRE") or has("CLR") then
		sh(8, 15, 26, 8, Color3.fromRGB(255, 255, 255), 0.12, 42, 4)
		sh(8, 15, 26, 8, Color3.fromRGB(255, 255, 255), 0.12, -42, 4)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("ACCEPT") or has("ASSIGN") or has("SELECT") then
		sh(8, 24, 18, 8, Color3.fromRGB(190, 255, 200), 0.1, 42, 4)
		sh(20, 12, 26, 8, Color3.fromRGB(190, 255, 200), 0.1, -48, 4)
		pad(52); b.Font = Enum.Font.FredokaOne
	elseif has("SET") or has("ACCESS") or has("SOUND") then
		-- gear at the right end
		for i = 0, 5 do shr(14, 12, 10, 26, Color3.fromRGB(210, 215, 225), 0.15, i * 30, 3) end
		shr(11, 11, 22, 22, Color3.fromRGB(240, 243, 248), 0.08)
		shr(18, 18, 8, 8, Color3.fromRGB(90, 95, 110), 0.1)
		b.Font = Enum.Font.GothamBold
	elseif has("GOAL") then
		shr(6, 5, 34, 34, Color3.fromRGB(255, 255, 255), 0.1)
		shr(12, 11, 22, 22, Color3.fromRGB(255, 90, 90), 0.1)
		shr(18, 17, 10, 10, Color3.fromRGB(255, 255, 255), 0.05)
		b.Font = Enum.Font.FredokaOne
	else
		-- unlisted: paint drips from the top edge, seeded by label
		local seed = 7
		for i = 1, #t do seed = (seed * 31 + string.byte(t, i)) % 997 end
		for i = 1, 3 do
			local k = seed + i * 131
			sh(8 + (k % 70), 0, 9, 14 + k % 16,
				Color3.fromRGB(120 + k % 120, 160, 255 - k % 80), 0.3, 0, 4)
		end
	end
end
local function button(parent, text, size, pos, bg, fontSize)
	-- PAINT GLOSS, unique per button (Bobby: no uniform overlay/stripe):
	-- two brush dabs whose colour, place, length and angle are seeded
	-- by the label; gradient angle + border weight vary too.
	local seed = 7
	for i = 1, #(text or "") do seed = (seed * 31 + string.byte(text, i)) % 997 end
	local b = make("TextButton", { Text = text, Size = size, Position = pos,
		BackgroundColor3 = bg or Color3.fromRGB(44, 110, 112), BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = fontSize or 16, TextColor3 = Color3.fromRGB(255, 255, 255),
		AutoButtonColor = true }, parent)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, b) -- pill
	make("UIStroke", { Thickness = 2.5 + (seed % 3) * 0.5, Color = Color3.fromRGB(255, 196, 40) }, b)
	local base = bg or Color3.fromRGB(44, 110, 112)
	local grad = make("UIGradient", { Rotation = 68 + seed % 45 }, b)
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(math.min(1, base.R * 1.5 + 0.16), math.min(1, base.G * 1.5 + 0.16), math.min(1, base.B * 1.5 + 0.16))),
		ColorSequenceKeypoint.new(0.45, base),
		ColorSequenceKeypoint.new(1, Color3.new(base.R * 0.6, base.G * 0.6, base.B * 0.7)) })
	b.Font = Enum.Font.GothamBlack
	b.TextStrokeColor3 = Color3.fromRGB(32, 28, 64); b.TextStrokeTransparency = 0
	b.ClipsDescendants = true
	buttonArt(b, text)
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
local function bar(parent, size, pos, fillColor)
	local bg = make("Frame", { Size = size, Position = pos,
		BackgroundColor3 = Color3.fromRGB(30, 34, 40), BackgroundTransparency = 0.25 }, parent)
	corner(bg, 6)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = fillColor }, bg)
	corner(fill, 6)
	return bg, fill
end
local function setBar(fill, frac)
	fill.Size = UDim2.fromScale(math.clamp(frac, 0, 1), 1)
end
local function fmt(n)
	n = math.floor(n or 0)
	local s = tostring(n)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return out
end

---------------------------------------------------------------- HUD
-- Mobile scaling: the button rows are ~1060px wide unscaled and
-- overflowed phone screens (round 2 audit; PW already had this).
local root = make("Frame", { Name = "Root", Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0 }, gui) -- uiscale-fix root
local uiScale = make("UIScale", { Scale = 1 }, root)
gui = root
local function fitScale()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	-- DEEP4 portrait: 0.30 scale made buttons ~45x17px and HUD text
	-- ~4px on a 390px phone. Narrow screens scale to a 700-unit
	-- design width (widest panel 620 still fits) and the bottom
	-- button rows restack (see below) instead of overlapping.
	local portrait = vp.X < 760 and vp.Y > vp.X
	local k
	if portrait then
		k = math.clamp(vp.X / 700, 0.5, 0.85)
	else
		k = math.clamp(math.min(vp.X / 1150, vp.Y / 720), 0.30, 1) -- uiscale-fix: never upscale (ultrawide offscreen)
	end
	uiScale.Scale = k; root.Size = UDim2.fromScale(1 / k, 1 / k)
	root.Position = UDim2.fromOffset(0, math.max(0, 62 - 64 * k)) -- top HUD stays below topbar
	if settings._portrait ~= portrait and settings._btnRows then
		settings._portrait = portrait
		settings._btnRows(portrait)
	end
end
task.spawn(function()
	while true do fitScale() task.wait(1) end
end)
local hud = make("Frame", { Size = UDim2.fromOffset(340, 254), -- CREW-A +next-goal roller stripe
	Position = UDim2.new(0, 14, 0, 64), -- spawn-fix: 64px topbar inset BackgroundColor3 = Color3.fromRGB(24, 30, 38),
	BackgroundTransparency = 0.18 }, gui)
corner(hud, 12)
-- DEEP4 drawn paint can (shaded, ink outline, drip): body + lid +
-- label stripe + glossy drip, frames only, no image asset.
do
	local can = make("Frame", { Name = "PaintCanIcon", Size = UDim2.fromOffset(26, 24),
		Position = UDim2.fromOffset(10, 8), BackgroundColor3 = Color3.fromRGB(238, 240, 244),
		BorderSizePixel = 0, ZIndex = 8 }, hud)
	corner(can, 4)
	make("UIStroke", { Thickness = 2, Color = Color3.fromRGB(32, 28, 64) }, can)
	local lid = make("Frame", { Name = "PaintCanLid", Size = UDim2.fromOffset(28, 6),
		Position = UDim2.fromOffset(-1, -3), BackgroundColor3 = Color3.fromRGB(150, 158, 170),
		BorderSizePixel = 0, ZIndex = 9 }, can)
	corner(lid, 3)
	local stripe = make("Frame", { Name = "PaintCanStripe", Size = UDim2.fromOffset(26, 9),
		Position = UDim2.fromOffset(0, 8), BackgroundColor3 = Color3.fromRGB(0, 180, 200),
		BorderSizePixel = 0, ZIndex = 9 }, can)
	local drip = make("Frame", { Name = "PaintCanDrip", Size = UDim2.fromOffset(6, 12),
		Position = UDim2.fromOffset(16, 4), BackgroundColor3 = Color3.fromRGB(0, 180, 200),
		BorderSizePixel = 0, ZIndex = 10 }, can)
	corner(drip, 3)
	local shine = make("Frame", { Name = "PaintCanShine", Size = UDim2.fromOffset(5, 16),
		Position = UDim2.fromOffset(3, 4), BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.45, BorderSizePixel = 0, ZIndex = 10 }, can)
	corner(shine, 3)
end
local coinsLabel = label(hud, "$0   Lv 1", UDim2.fromOffset(284, 30), UDim2.fromOffset(46, 6), 20)
local jobLabel = label(hud, "Tap TAKE A JOB to pick a job", UDim2.fromOffset(320, 26), UDim2.fromOffset(12, 38), 15,
	Color3.fromRGB(210, 224, 232))
local _, pctFill = bar(hud, UDim2.fromOffset(316, 16), UDim2.fromOffset(12, 66), Color3.fromRGB(120, 196, 120))
local zoneLabel = label(hud, "", UDim2.fromOffset(320, 22), UDim2.fromOffset(12, 84), 13,
	Color3.fromRGB(190, 204, 214))
local loadSwatch = make("Frame", { Size = UDim2.fromOffset(26, 26), Position = UDim2.fromOffset(12, 110),
	BackgroundColor3 = Color3.fromRGB(128, 152, 120) }, hud)
corner(loadSwatch, 6)
local _, loadFill = bar(hud, UDim2.fromOffset(196, 16), UDim2.fromOffset(46, 115), Color3.fromRGB(128, 152, 120))
local loadLabel = label(hud, "load", UDim2.fromOffset(84, 24), UDim2.fromOffset(248, 110), 13)
-- CrewA UI: wet paint drips hanging off the load bar (Painting-only
-- look); color + length follow the loaded paint in refreshHUD.
settings._loadDrips = {}
for i, dx in ipairs({ 58, 118, 196 }) do
	local drip = make("Frame", { Name = "LoadDrip" .. i,
		Size = UDim2.fromOffset(7, 10), Position = UDim2.fromOffset(dx, 129),
		BackgroundColor3 = Color3.fromRGB(128, 152, 120),
		BorderSizePixel = 0, ZIndex = 6 }, hud)
	corner(drip, 3)
	settings._loadDrips[i] = drip
end
local objectiveLabel = label(hud, "Next: tap TAKE A JOB (bottom right) to pick a job", UDim2.fromOffset(320, 52), UDim2.fromOffset(12, 140), 13,
	Color3.fromRGB(255, 238, 200))
-- CREW-A next-goal HUD (always visible): wet roller stripe that fills
-- toward the cheapest unowned gear. Own look: sage stripe + drip end.
do
	local stripe = make("Frame", { Name = "NextGoalStripe", Size = UDim2.fromOffset(316, 30),
		Position = UDim2.fromOffset(12, 198), BackgroundColor3 = Color3.fromRGB(238, 226, 196),
		BorderSizePixel = 0, ZIndex = 7 }, hud)
	corner(stripe, 6)
	settings._nextGoalFill = make("Frame", { Name = "NextGoalFill", Size = UDim2.fromOffset(316, 30),
		Position = UDim2.fromOffset(0, 0), BackgroundColor3 = Color3.fromRGB(128, 152, 120),
		BorderSizePixel = 0, ZIndex = 8 }, stripe)
	corner(settings._nextGoalFill, 6)
	local drip = make("Frame", { Name = "NextGoalDrip", Size = UDim2.fromOffset(10, 14),
		Position = UDim2.fromOffset(300, 24), BackgroundColor3 = Color3.fromRGB(128, 152, 120),
		BorderSizePixel = 0, ZIndex = 8 }, stripe)
	corner(drip, 5)
	settings._nextGoal = label(stripe, "NEXT GEAR: Bigger load $300 -- READY in SHOP",
		UDim2.fromOffset(304, 30), UDim2.fromOffset(8, 0), 14, Color3.fromRGB(28, 36, 28))
	settings._nextGoal.Name = "NextGoal"; settings._nextGoal.ZIndex = 9
end

local toastLabel = label(gui, "", UDim2.new(0.7, 0, 0, 64), UDim2.new(0.15, 0, 0, 272), 19, -- spawn-fix: was y18 under topbar/cut off
	Color3.fromRGB(255, 244, 214), Enum.TextXAlignment.Center)
toastLabel.BackgroundColor3 = Color3.fromRGB(24, 30, 38); toastLabel.BackgroundTransparency = 0.2
local toastUntil = 0
local toastQueue = {}
local function showToast(msg)
	-- queue instead of overwrite: milestone + dip + contract toasts
	-- used to stomp each other in the same second
	if os.clock() < toastUntil and toastLabel.Text ~= "" and toastLabel.Text ~= msg then
		if #toastQueue < 3 then table.insert(toastQueue, msg) end
		return
	end
	toastLabel.Text = msg
	toastUntil = os.clock() + 4.5
	local low = string.lower(msg)
	if string.find(low, "rank up") or string.find(low, "level up") then
		playSound("success", "levelup")
	elseif string.find(low, "bought") then playSound("success", "buy")
	elseif string.find(low, "error") or string.find(low, "didn't load")
		or string.find(low, "dry") or string.find(low, "wrong color")
		or string.find(low, "not enough") or string.find(low, "locked")
		or string.find(low, "busy") or string.find(low, "only") then
		playSound("error", "toast")
	elseif string.find(low, "milestone") or string.find(low, "%%") then
		playSound("success", "milestone")
	end
end
task.spawn(function()
	while true do
		task.wait(0.25)
		if os.clock() >= toastUntil then
			if #toastQueue > 0 then
				toastLabel.Text = table.remove(toastQueue, 1)
				toastUntil = os.clock() + 4.5
			elseif toastLabel.Text ~= "" then
				toastLabel.Text = ""
			end
		end
	end
end)

-- Round 3 juice: confetti burst + clean-combo popup
local comboLabel = label(gui, "", UDim2.fromOffset(360, 40), UDim2.new(0.5, -180, 0, 340), 24,
	Color3.fromRGB(255, 226, 140), Enum.TextXAlignment.Center)
local confettiUntil = 0
local function confetti()
	-- WAVE3 shake parity: brief camera nudge on celebrate, toggleable.
	if settings.shake and not settings.reducedMotion then
		local cam = workspace.CurrentCamera
		if cam then
			pcall(function()
				cam.CFrame = cam.CFrame * CFrame.Angles(0.004, 0.003, 0)
			end)
		end
	end
	if not settings.particles or settings.reducedMotion then return end
	-- WAVE2 FX cap: one burst at a time (death/rejoin/double-finish
	-- during celebrate can't stack bursts); 26 pieces hard cap.
	if os.clock() < confettiUntil then return end
	confettiUntil = os.clock() + 1.9
	local cols = { Color3.fromRGB(196, 140, 150), Color3.fromRGB(128, 172, 132),
		Color3.fromRGB(128, 158, 190), Color3.fromRGB(222, 186, 96),
		Color3.fromRGB(160, 144, 178) } -- round 7 muted confetti
	for i = 1, 26 do
		local piece = make("Frame", { Size = UDim2.fromOffset(9, 14),
			Position = UDim2.new(0.5, math.random(-220, 220), 0, -20),
			BackgroundColor3 = cols[i % #cols + 1], Rotation = math.random(0, 180),
			ZIndex = 30 }, gui)
		task.spawn(function()
			local t0 = os.clock()
			local drift = math.random(-60, 60)
			local x0 = piece.Position.X.Offset
			while os.clock() - t0 < 1.8 and piece.Parent do
				local k = (os.clock() - t0) / 1.8
				piece.Position = UDim2.new(0.5, x0 + drift * k, 0, -20 + 460 * k * k)
				piece.Rotation += 6
				task.wait(0.03)
			end
			piece:Destroy()
		end)
	end
end

-- action buttons bottom-right / bottom-left
local jobsBtn = button(gui, "TAKE A JOB", UDim2.fromOffset(150, 58), UDim2.new(1, -290, 1, -62),
	Color3.fromRGB(38, 58, 74), 18)
local shopBtn = button(gui, "SHOP", UDim2.fromOffset(110, 58), UDim2.new(1, -130, 1, -62),
	Color3.fromRGB(44, 110, 112), 18)
local finishBtn = button(gui, "FINISH", UDim2.fromOffset(130, 58), UDim2.new(1, -430, 1, -62),
	Color3.fromRGB(84, 140, 72), 18)
local hubBtn = button(gui, "HUB", UDim2.fromOffset(110, 58), UDim2.new(1, -550, 1, -62),
	Color3.fromRGB(96, 84, 70), 16)
local rollerBtn = button(gui, "ROLLER (1)", UDim2.fromOffset(140, 58), UDim2.new(0, 14, 1, -66),
	Color3.fromRGB(44, 110, 112), 17)
local brushBtn = button(gui, "BRUSH (2)", UDim2.fromOffset(140, 58), UDim2.new(0, 164, 1, -66),
	Color3.fromRGB(70, 78, 88), 17)
local dipBtn = button(gui, "DIP", UDim2.fromOffset(110, 58), UDim2.new(0, 314, 1, -66),
	Color3.fromRGB(160, 110, 52), 17)
local colorBtn = button(gui, "COLORS", UDim2.fromOffset(120, 58), UDim2.new(0, 434, 1, -66),
	Color3.fromRGB(96, 84, 96), 17) -- round 7 muted plum-grey
local setBtn = button(gui, "SET", UDim2.fromOffset(70, 48), UDim2.new(1, -84, 0, 64),
	Color3.fromRGB(70, 78, 88), 16)
-- Co-op (round 4): hidden unless server enables it (solo UI unchanged)
local coopBtn = button(gui, "CO-OP CREW", UDim2.fromOffset(170, 48), UDim2.new(1, -268, 0, 64),
	Color3.fromRGB(44, 92, 104), 15) -- round 7 muted slate-teal (was saturated purple)
coopBtn.Name = "CoopBtn"
-- generated image icons over drawn art (drawn = fallback, see museIcon)
museIcon(hud, "UI_CoinStackIcon", UDim2.fromOffset(4, 2), 38, 38, 12, "UI_CoinIcon")
museIcon(jobsBtn, "UI_JobsClipboardIcon", UDim2.fromOffset(4, 5), 48, 48, 12)
museIcon(shopBtn, "UI_ShopAwningIcon", UDim2.fromOffset(4, 9), 40, 40, 12)
museIcon(setBtn, "UI_GearIcon", UDim2.fromOffset(19, 2), 32, 32, 12)
setBtn.TextYAlignment = Enum.TextYAlignment.Bottom
museIcon(rollerBtn, "UI_PaintRollerIcon", UDim2.fromOffset(4, 5), 48, 48, 12, "UI_RollerIcon")
museIcon(brushBtn, "UI_PaintBrushIcon", UDim2.fromOffset(4, 5), 48, 48, 12, "UI_BrushIcon")
museIcon(dipBtn, "UI_PaintCanIcon", UDim2.fromOffset(4, 5), 48, 48, 12)
museIcon(colorBtn, "UI_PaintPaletteIcon", UDim2.fromOffset(4, 5), 48, 48, 12, "UI_PaletteIcon")
coopBtn.Visible = false
jobsBtn.Name = "JobsBtn"; jobsBtn.Visible = true -- spawn-fix: always-visible start control
-- DEEP4 portrait: bottom rows restack (action row above tool row)
-- so JOBS/FINISH never overlap ROLLER/BRUSH/DIP/COLORS at 700 wide.
settings._btnRows = function(portrait)
	local ay = portrait and -132 or -62
	jobsBtn.Position = UDim2.new(1, -290, 1, ay)
	shopBtn.Position = UDim2.new(1, -130, 1, ay)
	finishBtn.Position = UDim2.new(1, -430, 1, ay)
	hubBtn.Position = UDim2.new(1, -550, 1, ay)
end
settings._portrait = nil -- force fitScale to apply current layout
objectiveLabel.TextYAlignment = Enum.TextYAlignment.Top

-- ROUND 7 co-op UI (hidden/inert unless server coop.enabled): crew
-- pill, roster picker panel, invite popup accept/decline+countdown.
-- One table (local budget); rows rebuild on signature change only.
local coopUI = { rows = {}, sig = "", inviteSig = "", deadline = 0, open = false }
do
	local ui = coopUI
	local function panel(size, pos, name)
		local f = make("Frame", { Size = size, Position = pos, Name = name,
			BackgroundColor3 = Color3.fromRGB(24, 34, 44), BackgroundTransparency = 0.1,
			BorderSizePixel = 0, ZIndex = 20, Visible = false }, gui)
		corner(f, 12)
		return f
	end
	ui.pill = panel(UDim2.fromOffset(320, 32), UDim2.new(0.5, -160, 0, 86), "CoopCrewPill")
	ui.pillText = label(ui.pill, "", UDim2.fromOffset(296, 32), UDim2.fromOffset(12, 0), 15,
		Color3.fromRGB(255, 220, 140), Enum.TextXAlignment.Center)
	ui.pillText.ZIndex = 21
	ui.panel = panel(UDim2.fromOffset(342, 424), UDim2.new(1, -356, 0, 70), "CoopPanel")
	ui.title = label(ui.panel, "CO-OP CREW", UDim2.fromOffset(240, 28), UDim2.fromOffset(14, 8), 19,
		Color3.fromRGB(255, 220, 140))
	ui.title.ZIndex = 21
	ui.close = button(ui.panel, "X", UDim2.fromOffset(44, 36), UDim2.fromOffset(284, 6),
		Color3.fromRGB(70, 78, 88), 15)
	ui.close.ZIndex = 21
	ui.crewText = label(ui.panel, "", UDim2.fromOffset(314, 44), UDim2.fromOffset(14, 38), 15)
	ui.crewText.ZIndex = 21
	ui.crewText.TextYAlignment = Enum.TextYAlignment.Top
	ui.hint = label(ui.panel, "", UDim2.fromOffset(314, 36), UDim2.fromOffset(14, 82), 13,
		Color3.fromRGB(190, 204, 214))
	ui.hint.ZIndex = 21
	ui.hint.TextYAlignment = Enum.TextYAlignment.Top
	for i = 1, 6 do
		local row = button(ui.panel, "", UDim2.fromOffset(314, 38),
			UDim2.fromOffset(14, 116 + (i - 1) * 42), Color3.fromRGB(44, 58, 74), 15)
		row.Name = "CoopRosterRow" .. i
		row.ZIndex = 21
		row.Visible = false
		ui.rows[i] = row
	end
	ui.empty = label(ui.panel, "No one else in this server yet -- solo sites always work.",
		UDim2.fromOffset(314, 44), UDim2.fromOffset(14, 128), 14,
		Color3.fromRGB(190, 204, 214), Enum.TextXAlignment.Center)
	ui.empty.ZIndex = 21
	ui.empty.Visible = false
	ui.leave = button(ui.panel, "LEAVE CREW (partner keeps site)", UDim2.fromOffset(314, 42),
		UDim2.fromOffset(14, 372), Color3.fromRGB(120, 62, 52), 15)
	ui.leave.Name = "CoopLeaveBtn"
	ui.leave.ZIndex = 21
	ui.leave.Visible = false
	ui.popup = panel(UDim2.fromOffset(420, 158), UDim2.new(0.5, -210, 0, 130), "CoopInvitePopup")
	ui.popup.ZIndex = 24
	ui.popupTitle = label(ui.popup, "CO-OP INVITE", UDim2.fromOffset(392, 28), UDim2.fromOffset(14, 8), 18,
		Color3.fromRGB(255, 220, 140), Enum.TextXAlignment.Center)
	ui.popupTitle.ZIndex = 25
	ui.popupText = label(ui.popup, "", UDim2.fromOffset(392, 56), UDim2.fromOffset(14, 38), 16,
		nil, Enum.TextXAlignment.Center)
	ui.popupText.ZIndex = 25
	ui.accept = button(ui.popup, "ACCEPT", UDim2.fromOffset(184, 48), UDim2.fromOffset(14, 100),
		Color3.fromRGB(38, 110, 72), 18)
	ui.accept.Name = "CoopAcceptBtn"
	ui.accept.ZIndex = 25
	ui.decline = button(ui.popup, "DECLINE", UDim2.fromOffset(184, 48), UDim2.fromOffset(222, 100),
		Color3.fromRGB(96, 78, 70), 18)
	ui.decline.Name = "CoopDeclineBtn"
	ui.decline.ZIndex = 25
	function ui.refresh()
		local coop = state and state.coop
		if type(coop) ~= "table" or coop.enabled ~= true then
			ui.pill.Visible, ui.panel.Visible, ui.popup.Visible = false, false, false
			ui.open, ui.sig, ui.inviteSig = false, "", ""
			coopBtn.Visible = false
			return
		end
		local crew = type(coop.crew) == "table" and coop.crew or {}
		local members = type(coop.members) == "table" and coop.members or {}
		local inv = type(coop.invite) == "table" and coop.invite or nil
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
		if inv then
			local isig = tostring(inv.from) .. "|" .. tostring(inv.job)
			if isig ~= ui.inviteSig then
				ui.inviteSig = isig
				ui.deadline = os.clock() + (tonumber(inv.expiresIn) or 60)
			end
			ui.popupText.Text = tostring(inv.from) .. " invites you to co-op "
				.. tostring(inv.job) .. "\nPay splits " .. tostring(inv.paySplit or "equal")
				.. " -- expires in " .. math.max(0, math.ceil(ui.deadline - os.clock())) .. "s"
			ui.popup.Visible = true
		else
			ui.inviteSig, ui.popup.Visible = "", false
		end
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
				or ("Pay splits " .. tostring(coop.paySplit or "equal") .. ". Owner finishes; partner keeps own tools/load.")
			local statusText = { hub = "INVITE", site = "on a job", pending = "invite pending" }
			for i, row in ipairs(ui.rows) do
				local r = roster[i]
				if r then
					local tail = statusText[r.status]
						or (r.status == "cooldown" and ("declined - " .. tostring(r.note or "?") .. "s")
						or (r.status == "level" and ("needs Lv " .. tostring(r.note or "?")) or tostring(r.status)))
					row.Text = tostring(r.name) .. "  Lv " .. tostring(r.level or "?") .. "  --  " .. tail
					row.BackgroundColor3 = r.status == "hub" and Color3.fromRGB(38, 110, 72)
						or Color3.fromRGB(44, 58, 74)
					row.TextColor3 = r.status == "hub" and Color3.fromRGB(255, 255, 255)
						or Color3.fromRGB(170, 184, 196)
					row.Visible = true
				else
					row.Visible = false
				end
			end
			ui.empty.Visible = coop.canInvite == true and #roster == 0
			ui.leave.Visible = #members > 1
		end
		ui.panel.Visible = ui.open and (coop.isOwner == true or #members > 1)
		if inv then
			coopBtn.Text = "CO-OP INVITE"
			coopBtn.Visible = true
		elseif coop.isOwner or #members > 1 then
			coopBtn.Text = "CO-OP CREW"
			coopBtn.Visible = true
		else
			coopBtn.Visible = false
			ui.open, ui.panel.Visible = false, false
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.5)
			if ui.popup.Visible and ui.deadline > 0 then
				local left = math.ceil(ui.deadline - os.clock())
				if left <= 0 then ui.popup.Visible = false
				elseif state and state.coop and type(state.coop.invite) == "table" then
					local inv = state.coop.invite
					ui.popupText.Text = tostring(inv.from) .. " invites you to co-op "
						.. tostring(inv.job) .. "\nPay splits " .. tostring(inv.paySplit or "equal")
						.. " -- expires in " .. left .. "s"
				end
			end
		end
	end)
end
local helpLabel = label(gui, "LEFT MOUSE hold + drag = paint. Hold E = tape / dip / climb / leave. Van is parked decoration. Buttons = jobs, shop, colors.",
	UDim2.new(0.6, 0, 0, 24), UDim2.new(0.2, 0, 1, -96), 13, Color3.fromRGB(230, 236, 240),
	Enum.TextXAlignment.Center)

-- Tutorial card (round 2: painting had only a 4.5s welcome toast).
-- Auto-advances on real progress; hides after the first finished job.
local tutPanel = make("Frame", { Size = UDim2.fromOffset(320, 104),
	Position = UDim2.new(0, 14, 0, 208), BackgroundColor3 = Color3.fromRGB(24, 52, 64),
	BackgroundTransparency = 0.1 }, gui)
corner(tutPanel, 10)
label(tutPanel, "HOW TO PAINT", UDim2.fromOffset(200, 20), UDim2.fromOffset(12, 4), 13,
	Color3.fromRGB(140, 230, 200))
local tutText = label(tutPanel, "", UDim2.fromOffset(296, 72), UDim2.fromOffset(12, 26), 14)
tutText.TextYAlignment = Enum.TextYAlignment.Top
local tutClose = button(tutPanel, "X", UDim2.fromOffset(44, 36), UDim2.fromOffset(268, 2),
	Color3.fromRGB(90, 96, 104), 14)
local tutDismissed = false
tutClose.MouseButton1Click:Connect(function()
	tutDismissed = true
	tutPanel.Visible = false
	settings.hints = false -- WAVE3 dismiss persists (re-enable in SET)
	pushSettings()
end)
local TUTORIAL = {
	"1. SHOP first: Bigger load ($300 starter coins). Then TAKE A JOB (bottom right), START HERE quick job -- we send you to your own private site.",
	"2. Hold E at the job sign to tape the edges (+8% pay), then check your loaded color matches the order.",
	"3. Hold LEFT MOUSE and drag the roller over the walls. Paint lays where the roller passes.",
	"4. Load running low or wrong color? Dip at the tray (TRAY marker): COLORS pick, then DIP.",
	"5. Body done? BRUSH for trim. FINISH at the card %; HUB saves progress. Van in the yard is parked decoration -- no driving. Contracts on the card; CO-OP CREW invites if enabled.",
}
local function refreshTutorial()
	helpLabel.Visible = settings.hints ~= false
	if tutDismissed or not state or settings.hints == false then
		tutPanel.Visible = false
		return
	end
	if (tonumber(state.jobsDone) or 0) > 0 then
		tutPanel.Visible = false
		return
	end
	local step = 1
	if state.job then
		step = 2
		if state.job.taped or state.job.pct > 2 then step = 3 end
		if state.job.pct > 25 then step = 4 end
		if state.job.bodyPct >= 95 or state.job.pct >= state.job.finishPct then step = 5 end
	end
	tutPanel.Visible = true
	tutText.Text = TUTORIAL[step]
end

-- Direction marker pill: TRAY/PAINT on site only (the
-- place you must find to dip). Clamps to screen edge, hides up close.
local marker = make("Frame", { Size = UDim2.fromOffset(128, 30),
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	BackgroundColor3 = Color3.fromRGB(120, 196, 120), Visible = false, ZIndex = 8 }, gui)
corner(marker, 15)
local markerText = label(marker, "", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), 14,
	Color3.fromRGB(24, 30, 38), Enum.TextXAlignment.Center)
markerText.ZIndex = 9
local panelOpen = false
local panelSig = nil
local function updateMarker()
	if not state then marker.Visible = false return end
	local tx, tz, text, color
	-- On site: TRAY only when a dip is actually needed (dry/low or
	-- wrong color loaded); otherwise nearest unpainted node. Never
	-- the entry sign (job.pos).
	local needDip = state.job and ((state.load or 0) < 18
		or (state.loadedColor ~= state.job.body
			and state.loadedColor ~= state.job.trim))
	if state.job and needDip and state.trayPos then
		tx, tz, text, color = state.trayPos.x, state.trayPos.z, "TRAY",
			Color3.fromRGB(240, 200, 90)
	elseif state.job then
		local char0 = player.Character
		local root0 = char0 and char0:FindFirstChild("HumanoidRootPart")
		local best, bestD2 = nil, nil
		for _, r in ipairs(state.job.remaining or {}) do
			local d2 = root0 and ((r.x - root0.Position.X) ^ 2
				+ (r.z - root0.Position.Z) ^ 2) or 0
			if not bestD2 or d2 < bestD2 then best, bestD2 = r, d2 end
		end
		if best then
			tx, tz, text, color = best.x, best.z, "PAINT",
				Color3.fromRGB(120, 230, 140)
		end
	-- hub: no marker -- jobs are TAKE A JOB UI only, no board
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local cam = workspace.CurrentCamera
	if not tx or not root or not cam then marker.Visible = false return end
	local dx, dz = tx - root.Position.X, tz - root.Position.Z
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist < 14 then marker.Visible = false return end
	local ok, vec, onScreen = pcall(function()
		return cam:WorldToViewportPoint(Vector3.new(tx, root.Position.Y + 4, tz))
	end)
	if not ok or not vec then marker.Visible = false return end
	local vp = cam.ViewportSize
	local x, y = vec.X, vec.Y
	if (vec.Z or 0) < 0 then x, y = vp.X - x, vp.Y - y end
	if onScreen then y = y - 44 end
	marker.Position = UDim2.fromOffset(
		math.clamp(x, 76, math.max(76, vp.X - 76)),
		math.clamp(y, 92, math.max(92, vp.Y - 110)))
	marker.BackgroundColor3 = color
	local shown = text .. " " .. math.floor(dist + 0.5) .. "m"
	if markerText.Text ~= shown then markerText.Text = shown end
	marker.Visible = not panelOpen
end

---------------------------------------------------------------- PANELS
local function makePanel(title, w, h)
	local p = make("Frame", { Size = UDim2.fromOffset(w, h),
		Position = UDim2.new(0.5, -w / 2, 0.5, -h / 2),
		BackgroundColor3 = Color3.fromRGB(255, 238, 214), BackgroundTransparency = 0,
		Visible = false }, gui)
	corner(p, 18)
	make("UIStroke", { Thickness = 3.5, Color = Color3.fromRGB(38, 32, 72) }, p)
	-- CrewA UI detail: awning stripe color derived from the
	-- panel's own title, so each panel header reads differently.
	local seed = 0
	for i = 1, #title do seed = (seed * 31 + string.byte(title, i)) % 997 end
	local awningCols = { Color3.fromRGB(255, 92, 92), Color3.fromRGB(0, 170, 160),
		Color3.fromRGB(255, 176, 32), Color3.fromRGB(120, 90, 220),
		Color3.fromRGB(64, 180, 90), Color3.fromRGB(240, 110, 160) }
	local awningC = awningCols[seed % #awningCols + 1]
	for i = 0, 11 do -- striped awning header + scallops (shop reference)
		local stripe = make("Frame", { Size = UDim2.new(1 / 12, 0, 0, 34),
			Position = UDim2.new(i / 12, 0, 0, 0), BorderSizePixel = 0,
			BackgroundColor3 = (i % 2 == 0) and awningC or Color3.fromRGB(255, 255, 255) }, p)
		corner(stripe, 8)
		local scallop = make("Frame", { Size = UDim2.new(1 / 12, 0, 0, 18),
			Position = UDim2.new(i / 12, 0, 0, 26), BorderSizePixel = 0,
			BackgroundColor3 = stripe.BackgroundColor3 }, p)
		corner(scallop, 99)
	end
	label(p, title, UDim2.fromOffset(w - 80, 36), UDim2.fromOffset(16, 48), 22, Color3.fromRGB(180, 60, 40))
	local close = button(p, "X", UDim2.fromOffset(40, 36), UDim2.new(1, -52, 0, 46),
		Color3.fromRGB(255, 92, 92), 18)
	close.MouseButton1Click:Connect(function() p.Visible = false end)
	local scroll = make("ScrollingFrame", { Size = UDim2.new(1, -24, 1, -100),
		Position = UDim2.fromOffset(12, 90), BackgroundTransparency = 1,
		ScrollBarThickness = 6, CanvasSize = UDim2.fromOffset(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y }, p)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
	return p, scroll
end
-- Round 3 settings panel: volume slider + mute + particles, persisted
local settingsPanel = make("Frame", { Name = "SettingsPanel", Size = UDim2.fromOffset(420, 512),
	Position = UDim2.new(0.5, -210, 0.5, -256), BackgroundColor3 = Color3.fromRGB(24, 30, 38),
	BackgroundTransparency = 0.05, Visible = false, ZIndex = 20 }, gui)
corner(settingsPanel, 12)
label(settingsPanel, "Settings", UDim2.fromOffset(300, 34), UDim2.fromOffset(16, 10), 22)
local setClose = button(settingsPanel, "X", UDim2.fromOffset(40, 34), UDim2.fromOffset(366, 10),
	Color3.fromRGB(150, 60, 55), 18)
setClose.ZIndex = 21
label(settingsPanel, "Sound volume", UDim2.fromOffset(220, 26), UDim2.fromOffset(16, 62), 16)
local volTrack = make("TextButton", { Text = "", Size = UDim2.fromOffset(300, 26),
	Position = UDim2.fromOffset(16, 92), BackgroundColor3 = Color3.fromRGB(52, 60, 70),
	AutoButtonColor = false, ZIndex = 21 }, settingsPanel)
corner(volTrack, 8)
local volFill = make("Frame", { Size = UDim2.fromScale(0.8, 1),
	BackgroundColor3 = Color3.fromRGB(44, 110, 112), ZIndex = 22 }, volTrack)
corner(volFill, 8)
local volLabel = label(settingsPanel, "80%", UDim2.fromOffset(70, 26), UDim2.fromOffset(330, 92), 16)
local muteBtn = button(settingsPanel, "MUTE: OFF", UDim2.fromOffset(180, 44),
	UDim2.fromOffset(16, 138), Color3.fromRGB(70, 78, 88), 16)
local partBtn = button(settingsPanel, "PARTICLES: ON", UDim2.fromOffset(200, 44),
	UDim2.fromOffset(210, 138), Color3.fromRGB(70, 78, 88), 16)
local shakeBtn = button(settingsPanel, "SHAKE: ON", UDim2.fromOffset(180, 44),
	UDim2.fromOffset(16, 194), Color3.fromRGB(70, 78, 88), 16)
local hintsBtn = button(settingsPanel, "HINTS: ON", UDim2.fromOffset(200, 44),
	UDim2.fromOffset(210, 194), Color3.fromRGB(70, 78, 88), 16)
local detailBtn = button(settingsPanel, "DETAIL: HIGH", UDim2.fromOffset(388, 44),
	UDim2.fromOffset(16, 250), Color3.fromRGB(70, 78, 88), 16)
local textBtn = button(settingsPanel, "TEXT: 100%", UDim2.fromOffset(180, 44),
	UDim2.fromOffset(16, 306), Color3.fromRGB(70, 78, 88), 16)
local keyBtn = button(settingsPanel, "PROMPT: HOLD E", UDim2.fromOffset(200, 44),
	UDim2.fromOffset(210, 306), Color3.fromRGB(70, 78, 88), 16)
local motionBtn = button(settingsPanel, "REDUCED MOTION: OFF", UDim2.fromOffset(180, 44),
	UDim2.fromOffset(16, 362), Color3.fromRGB(70, 78, 88), 14)
local cbBtn = button(settingsPanel, "COLORBLIND LABELS: OFF", UDim2.fromOffset(200, 44),
	UDim2.fromOffset(210, 362), Color3.fromRGB(70, 78, 88), 14)
label(settingsPanel, "Saved to your account. Sound hooks are wired;\nthey stay silent until sound IDs are added.",
	UDim2.fromOffset(388, 52), UDim2.fromOffset(16, 424), 13, Color3.fromRGB(190, 204, 214))
local function refreshSettingsUI()
	volFill.Size = UDim2.fromScale(math.clamp(settings.volume, 0, 1), 1)
	volLabel.Text = math.floor(settings.volume * 100 + 0.5) .. "%"
	muteBtn.Text = settings.muted and "MUTE: ON" or "MUTE: OFF"
	partBtn.Text = settings.particles and "PARTICLES: ON" or "PARTICLES: OFF"
	shakeBtn.Text = settings.shake and "SHAKE: ON" or "SHAKE: OFF"
	hintsBtn.Text = settings.hints and "HINTS: ON" or "HINTS: OFF"
	detailBtn.Text = "DETAIL: " .. string.upper(settings.detail or "high")
	textBtn.Text = string.format("TEXT: %d%%", math.floor((settings.textScale or 1) * 100 + 0.5))
	keyBtn.Text = "PROMPT: HOLD " .. (settings.promptKey or "E")
	motionBtn.Text = settings.reducedMotion and "REDUCED MOTION: ON" or "REDUCED MOTION: OFF"
	cbBtn.Text = settings.colorblind and "COLORBLIND LABELS: ON" or "COLORBLIND LABELS: OFF"
	if settings.R8 and settings.R8.applyA11y then settings.R8.applyA11y() end
end
local volDragging = false
local function volFromInput(input)
	local ok, frac = pcall(function()
		local abs = volTrack.AbsolutePosition
		local size = volTrack.AbsoluteSize
		return math.clamp((input.Position.X - abs.X) / math.max(size.X, 1), 0, 1)
	end)
	if ok and frac then
		settings.volume = frac
		refreshSettingsUI()
		applyVolume()
	end
end
volTrack.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		volDragging = true
		volFromInput(input)
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if volDragging and (input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch) then
		volFromInput(input)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if volDragging and (input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch) then
		volDragging = false
		pushSettings()
		playSound("ui", "click")
	end
end)
muteBtn.MouseButton1Click:Connect(function()
	settings.muted = not settings.muted
	refreshSettingsUI()
	pushSettings()
	if not settings.muted and ambientMode then loopSound("ambient", ambientMode) end
end)
partBtn.MouseButton1Click:Connect(function()
	settings.particles = not settings.particles
	refreshSettingsUI()
	pushSettings()
end)
shakeBtn.MouseButton1Click:Connect(function()
	settings.shake = not settings.shake
	refreshSettingsUI()
	pushSettings()
end)
detailBtn.MouseButton1Click:Connect(function()
	settings.detail = settings.detail == "balanced" and "high" or "balanced"
	refreshSettingsUI()
	pushSettings()
end)
hintsBtn.MouseButton1Click:Connect(function()
	settings.hints = not settings.hints
	refreshSettingsUI()
	pushSettings()
	refreshTutorial()
end)
textBtn.MouseButton1Click:Connect(function()
	local steps = { 0.85, 1, 1.15, 1.3, 1.45 }
	local cur = settings.textScale or 1
	settings.textScale = 1
	for i, v in ipairs(steps) do
		if math.abs(v - cur) < 0.01 then settings.textScale = steps[i % #steps + 1] break end
	end
	refreshSettingsUI() pushSettings()
end)
keyBtn.MouseButton1Click:Connect(function()
	local keys = { "E", "F", "Q", "R" }
	for i, k in ipairs(keys) do
		if k == settings.promptKey then settings.promptKey = keys[i % #keys + 1] break end
	end
	refreshSettingsUI() pushSettings()
end)
motionBtn.MouseButton1Click:Connect(function()
	settings.reducedMotion = not settings.reducedMotion
	refreshSettingsUI() pushSettings()
end)
cbBtn.MouseButton1Click:Connect(function()
	settings.colorblind = not settings.colorblind
	refreshSettingsUI() pushSettings()
end)
setBtn.MouseButton1Click:Connect(function()
	local open = not settingsPanel.Visible
	if settings._closePanels then settings._closePanels() end -- declared below; one modal at a time
	settingsPanel.Visible = open
	refreshSettingsUI()
	playSound("ui", "open")
end)
setClose.MouseButton1Click:Connect(function() settingsPanel.Visible = false end)
refreshSettingsUI()

local jobsPanel, jobsList = makePanel("TAKE A JOB -- pick a job, we send you to the site", 620, 520)
jobsPanel.Name = "JobsPanel" -- one-modal scan target (WorkerE overlay)
local shopPanel, shopList = makePanel("TrueCoat Paint Supply -- gear", 560, 480)
shopPanel.Name = "ShopPanel"
local colorPanel, colorList = makePanel("Colors -- select, then DIP at the tray to load", 520, 480)
colorPanel.Name = "ColorPanel"
local function closePanels()
	jobsPanel.Visible = false shopPanel.Visible = false colorPanel.Visible = false
	settingsPanel.Visible = false -- PW lesson: one modal at a time (settings used to stack)
	-- one-modal: main panels never stack over the WORKERS overlay
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Name == "WorkerE_Manage" or d.Name == "WorkerE_Card"
			or d.Name == "WorkerE_Dialogue" or d.Name == "WorkerE_Hidden" then d.Visible = false end
	end end
	if settings.R8 and settings.R8.panel then settings.R8.panel.Visible = false end
end
settings._closePanels = closePanels -- for the settings button declared above
local function clearList(list)
	for _, c in ipairs(list:GetChildren()) do
		if not c:IsA("UIListLayout") then c:Destroy() end
	end
end
local function paletteRGB(id)
	if state and state.palette then
		for _, c in ipairs(state.palette) do
			if c.id == id then return Color3.fromRGB(c.rgb[1], c.rgb[2], c.rgb[3]), c.name end
		end
	end
	return Color3.fromRGB(200, 200, 200), id
end

local function rebuildJobs()
	clearList(jobsList)
	if not state or not state.jobs or #state.jobs == 0 then
		label(jobsList, state and "No jobs listed yet -- check back in a moment."
			or "Waiting for server... (asking again automatically)",
			UDim2.new(1, -8, 0, 44), UDim2.fromOffset(0, 0), 16,
			Color3.fromRGB(205, 216, 224), Enum.TextXAlignment.Center)
		return
	end
	for i, j in ipairs(state.jobs) do
		local card = make("Frame", { Size = UDim2.new(1, -8, 0, 92),
			BackgroundColor3 = j.tier == "big" and Color3.fromRGB(44, 58, 78) or Color3.fromRGB(52, 66, 58),
			LayoutOrder = i }, jobsList)
		corner(card, 10)
		local bodyC, bodyName = paletteRGB(j.body)
		local trimC, trimName = paletteRGB(j.trim)
		local startHere = j.tier == "quick" and i == 1
			and (tonumber(state.jobsDone) or 0) == 0
		label(card, (startHere and "START HERE  " or (j.tier == "big" and "BIG  " or "QUICK  "))
			.. j.name .. "   $" .. fmt(j.pay) .. "   Lv " .. j.level,
			UDim2.new(1, -150, 0, 28), UDim2.fromOffset(12, 6), 18,
			startHere and Color3.fromRGB(140, 230, 150) or nil)
		local mins = tonumber(j.estMinutes)
		label(card, j.desc
			.. (mins and string.format("  (~%g min, finish %d%%, ~$%d/min)",
				mins, j.finishPct or 88, math.floor(j.pay / mins)) or ""),
			UDim2.new(1, -150, 0, 26), UDim2.fromOffset(12, 34), 13,
			Color3.fromRGB(205, 216, 224))
		label(card, "Body: " .. bodyName .. "    Trim: " .. trimName
			.. (j.savedPct and string.format("    SAVED %.1f%%", j.savedPct) or ""),
			UDim2.new(1, -150, 0, 24), UDim2.fromOffset(12, 60), 13, Color3.fromRGB(255, 238, 200))
		local sw1 = make("Frame", { Size = UDim2.fromOffset(30, 30), Position = UDim2.new(1, -140, 0, 12),
			BackgroundColor3 = bodyC }, card) corner(sw1, 6)
		local sw2 = make("Frame", { Size = UDim2.fromOffset(30, 30), Position = UDim2.new(1, -140, 0, 50),
			BackgroundColor3 = trimC }, card) corner(sw2, 6)
		local take = button(card, j.savedPct and "RESUME" or "TAKE JOB",
			UDim2.fromOffset(92, 44), UDim2.new(1, -102, 0, 24), Color3.fromRGB(84, 140, 72), 15)
		take.MouseButton1Click:Connect(function()
			closePanels()
			showToast("Building your site for " .. j.name .. "...")
			fire("TakeJob", j.id)
			local sentAt = os.clock()
			task.delay(9, function()
				if os.clock() - sentAt >= 9 and not (state and state.job) then
					showToast("Site didn't load -- tap TAKE A JOB (bottom right) and take it again. If it keeps failing, tell the crew chief.")
				end
			end)
		end)
	end
end

local SHOP_ROWS = {
	{ id = "load", name = "Bigger load", desc = "FIRST BUY (starter coins): more paint per dip, fewer tray trips." },
	{ id = "roller", name = "Wider roller", desc = "Bigger stripe per pass; sleeve visibly grows." },
	{ id = "brush", name = "Better brush", desc = "Wider, cleaner trim line." },
	{ id = "pole", name = "Extension pole", desc = "Reach higher/farther without climbing." },
	{ id = "scaffold", name = "Scaffold kit", desc = "+reach from decks and ladders." },
	{ id = "fund", name = "Crew Fund", desc = "Late-game prestige sink: level it forever (x1.6 price). Cosmetic only." },
}
local function rebuildShop()
	clearList(shopList)
	if not state then
		label(shopList, "Waiting for server... (asking again automatically)",
			UDim2.new(1, -8, 0, 44), UDim2.fromOffset(0, 0), 16,
			Color3.fromRGB(205, 216, 224), Enum.TextXAlignment.Center)
		return
	end
	for i, row in ipairs(SHOP_ROWS) do
		local card = make("Frame", { Size = UDim2.new(1, -8, 0, 76),
			BackgroundColor3 = Color3.fromRGB(44, 52, 62), LayoutOrder = i }, shopList)
		corner(card, 10)
		local tier = row.id == "fund" and (state.fundLevel or 0) or (state.tiers[row.id] or 0)
		local price = state.prices[row.id]
		label(card, row.name .. (row.id == "fund" and "  (level " or "  (tier ") .. tier .. ")",
			UDim2.new(1, -150, 0, 28), UDim2.fromOffset(12, 8), 17)
		label(card, row.desc, UDim2.new(1, -150, 0, 30), UDim2.fromOffset(12, 38), 13,
			Color3.fromRGB(205, 216, 224))
		local afford = price and state.coins >= price
		local buy = button(card,
			price and (afford and ("BUY $" .. fmt(price))
				or ("$" .. fmt(price) .. " -- need $" .. fmt(price - state.coins) .. " more"))
				or "MAXED",
			UDim2.fromOffset(118, 44), UDim2.new(1, -130, 0, 16),
			afford and Color3.fromRGB(84, 140, 72) or Color3.fromRGB(90, 96, 104), 13)
		buy.MouseButton1Click:Connect(function() fire("BuyUpgrade", row.id) end)
	end
end

local function rebuildColors()
	clearList(colorList)
	if not state or not state.palette or #state.palette == 0 then
		label(colorList, state and "No colors listed yet -- check back in a moment."
			or "Waiting for server... (asking again automatically)",
			UDim2.new(1, -8, 0, 44), UDim2.fromOffset(0, 0), 16,
			Color3.fromRGB(205, 216, 224), Enum.TextXAlignment.Center)
		return
	end
	if state.job then
		local _, bn = paletteRGB(state.job.body)
		local _, tn = paletteRGB(state.job.trim)
		label(colorList, "ORDER:  body = " .. bn .. "    trim = " .. tn
			.. "   (wrong color paints but doesn't count)",
			UDim2.new(1, -8, 0, 30), UDim2.fromOffset(0, 0), 15, Color3.fromRGB(255, 238, 200))
	end
	for i, c in ipairs(state.palette or {}) do
		local card = make("Frame", { Size = UDim2.new(1, -8, 0, 52),
			BackgroundColor3 = Color3.fromRGB(44, 52, 62), LayoutOrder = i + 1 }, colorList)
		corner(card, 10)
		local sw = make("Frame", { Size = UDim2.fromOffset(40, 40), Position = UDim2.fromOffset(8, 6),
			BackgroundColor3 = Color3.fromRGB(c.rgb[1], c.rgb[2], c.rgb[3]) }, card)
		corner(sw, 8)
		local tag = ""
		if state.job and state.job.body == c.id then tag = "  <- BODY order" end
		if state.job and state.job.trim == c.id then tag = "  <- TRIM order" end
		if state.loadedColor == c.id then tag = tag .. "  (loaded)" end
		if state.colorId == c.id then tag = tag .. "  (selected)" end
		label(card, ({ "*", "#", "@", "O", "+", "=", "~", "^", "%", "!" })[(i - 1) % 10 + 1] .. " " .. c.name .. tag, UDim2.new(1, -180, 0, 30), UDim2.fromOffset(60, 11), 16) -- round 8 pattern+name
		local pick = button(card, "SELECT", UDim2.fromOffset(100, 40), UDim2.new(1, -112, 0, 6),
			Color3.fromRGB(110, 74, 130), 15)
		pick.MouseButton1Click:Connect(function() fire("SetColor", c.id) end)
	end
end

jobsBtn.MouseButton1Click:Connect(function()
	local open = not jobsPanel.Visible
	closePanels() rebuildJobs() jobsPanel.Visible = open
end)
shopBtn.MouseButton1Click:Connect(function()
	local open = not shopPanel.Visible
	closePanels() rebuildShop() shopPanel.Visible = open
end)
colorBtn.MouseButton1Click:Connect(function()
	local open = not colorPanel.Visible
	closePanels() rebuildColors() colorPanel.Visible = open
end)
finishBtn.MouseButton1Click:Connect(function() fire("FinishJob") end)
hubBtn.MouseButton1Click:Connect(function() fire("LeaveJob") end)
rollerBtn.MouseButton1Click:Connect(function() fire("SetTool", "roller") end)
brushBtn.MouseButton1Click:Connect(function() fire("SetTool", "brush") end)
dipBtn.MouseButton1Click:Connect(function() fire("Dip") end)
coopBtn.MouseButton1Click:Connect(function()
	coopUI.open = not coopUI.open
	coopUI.refresh()
end)
coopUI.close.MouseButton1Click:Connect(function() coopUI.open = false coopUI.refresh() end)
coopUI.accept.MouseButton1Click:Connect(function() fire("CoopRespond", true) end)
coopUI.decline.MouseButton1Click:Connect(function() fire("CoopRespond", false) end)
coopUI.leave.MouseButton1Click:Connect(function() fire("CoopLeave") coopUI.open = false end)
for i, row in ipairs(coopUI.rows) do
	row.MouseButton1Click:Connect(function()
		local roster = state and state.coop and type(state.coop.roster) == "table" and state.coop.roster or {}
		local r = roster[i]
		if not r then return end
		if r.status == "hub" then fire("CoopInvite", r.name)
		elseif r.status == "site" then showToast(r.name .. " is already on a job.")
		elseif r.status == "pending" then showToast(r.name .. " already has an invite pending.")
		elseif r.status == "cooldown" then showToast(r.name .. " declined recently -- wait for the cooldown.")
		elseif r.status == "level" then showToast(r.name .. " needs Lv " .. tostring(r.note or "?") .. " for this job.")
		end
	end)
end

---------------------------------------------------------------- STATE / HUD REFRESH
local function refreshHUD()
	if not state then return end
	coinsLabel.Text = "$" .. fmt(state.coins) .. "    Lv " .. state.level
		.. "   XP " .. state.xp .. "/" .. state.xpNext
		.. (type(state.career) == "table" and ("    " .. tostring(state.career.rank)) or "")
	-- CREW-A next goal: cheapest unowned gear (fund last), always on
	do
		local best, bestName = nil, nil
		for _, row in ipairs(SHOP_ROWS) do
			if row.id ~= "fund" then
				local p = state.prices and state.prices[row.id]
				if p and (not best or p < best) then best, bestName = p, row.name end
			end
		end
		if not best and state.prices then best, bestName = state.prices.fund, "Crew Fund" end
		if best then
			settings._nextGoal.Text = state.coins >= best
				and ("NEXT GEAR: " .. bestName .. " $" .. fmt(best) .. " -- READY in SHOP!")
				or ("NEXT GEAR: " .. bestName .. "  $" .. fmt(state.coins) .. "/$" .. fmt(best))
			settings._nextGoalFill.Size = UDim2.fromOffset(math.floor(316 * math.clamp(state.coins / best, 0, 1)), 30)
		else
			settings._nextGoal.Text = "NEXT GEAR: all gear maxed -- Crew Chief!"
			settings._nextGoalFill.Size = UDim2.fromOffset(316, 30)
		end
	end
	if state.job then
		local _, bn = paletteRGB(state.job.body)
		local _, tn = paletteRGB(state.job.trim)
		jobLabel.Text = state.job.name .. string.format("  %.1f%% / %d%%", state.job.pct, state.job.finishPct)
		setBar(pctFill, state.job.pct / 100)
		zoneLabel.Text = string.format("body %.1f%% (%s)   trim %.1f%% (%s)   mess %d%s",
			state.job.bodyPct, bn, state.job.trimPct, tn, state.job.mess,
			state.job.taped and "   TAPED" or "   not taped")
	else
		jobLabel.Text = "At the hub -- TAKE A JOB (bottom right), SHOP for gear"
		setBar(pctFill, 0)
		zoneLabel.Text = ""
	end
	local loadedC, loadedName = paletteRGB(state.loadedColor)
	loadSwatch.BackgroundColor3 = loadedC
	loadFill.BackgroundColor3 = loadedC
	if settings._loadDrips then
		local lf = state.loadMax > 0 and state.load / state.loadMax or 0
		for i, drip in ipairs(settings._loadDrips) do
			drip.BackgroundColor3 = loadedC
			drip.Size = UDim2.fromOffset(7, lf > 0.02 and (6 + lf * (5 + i * 3)) or 0)
		end
	end
	setBar(loadFill, state.loadMax > 0 and state.load / state.loadMax or 0)
	loadLabel.Text = loadedName .. (state.overloaded and " DRIPPING!" or ((state.load or 99) < 18 and " LOW - DIP!" or "")) -- round 8 text, not color-only
	rollerBtn.BackgroundColor3 = state.tool == "roller" and Color3.fromRGB(44, 110, 112)
		or Color3.fromRGB(70, 78, 88)
	brushBtn.BackgroundColor3 = state.tool == "brush" and Color3.fromRGB(44, 110, 112)
		or Color3.fromRGB(70, 78, 88)
	if type(state.coop) == "table" and state.coop.enabled and type(state.coop.invite) == "table" then
		objectiveLabel.Text = "Next: co-op invite from " .. tostring(state.coop.invite.from) .. " -- ACCEPT or DECLINE in the popup."
	elseif state.job then
		local j = state.job
		-- order matters (round 2): finish-ready and dry/wrong-color
		-- outrank tape/body, or the objective lies late in a job
		if j.pct >= j.finishPct then
			objectiveLabel.Text = "Next: FINISH button to get paid -- or keep painting for a bigger tip."
		elseif state.load <= 0 then
			objectiveLabel.Text = "Next: roller is dry -- dip at the tray (follow the TRAY marker, hold E)."
		elseif state.loadedColor ~= j.body and state.loadedColor ~= j.trim then
			objectiveLabel.Text = "Next: wrong color loaded -- COLORS pick the order color, then dip at the tray (TRAY marker)."
		elseif not j.taped and j.pct < 10 then
			objectiveLabel.Text = "Next: hold E at the job sign to tape edges (+8% pay), then roll the body color."
		elseif j.bodyPct < 95 then
			objectiveLabel.Text = "Next: hold LEFT MOUSE and drag on the walls. Dip at the tray when the load runs low."
		elseif j.trimPct < 95 then
			objectiveLabel.Text = "Next: brush the trim (BRUSH button), dip to load the trim color first."
		else
			objectiveLabel.Text = "Next: keep painting to " .. j.finishPct .. "% to finish."
		end
	else
		local cheapest, cheapestName = nil, nil
		for _, row in ipairs(SHOP_ROWS) do
			local p = state.prices and state.prices[row.id]
			if p and row.id ~= "fund" and (not cheapest or p < cheapest) then cheapest, cheapestName = p, row.name end
		end
		if not cheapest and state.prices and state.prices.fund then
			cheapest, cheapestName = state.prices.fund, "Crew Fund (prestige)"
		end
		local contractLine = "" -- round 7: goal/contract lines wait until after job 1 (first-5 clarity)
		if type(state.career) == "table" and state.career.nextRank then
			contractLine = " Rank: " .. tostring(state.career.rank) .. " -- "
				.. tostring(state.career.jobsToNext) .. " rank point(s) to "
				.. tostring(state.career.nextRank) .. "."
		end
		if type(state.goal) == "table" and state.goal.label and (tonumber(state.jobsDone) or 0) > 0 then
			contractLine = contractLine .. " Goal: " .. tostring(state.goal.label)
				.. " (" .. tostring(state.goal.progress) .. "/" .. tostring(state.goal.need)
				.. ", +$" .. fmt(state.goal.reward or 0) .. ")."
		end
		if type(state.contract) == "table" and state.contract.text and (tonumber(state.jobsDone) or 0) > 0 then
			contractLine = contractLine .. " " .. state.contract.text
				.. (state.contract.done and " -- DONE today."
					or (" (+$" .. fmt(state.contract.reward or 0) .. ")."))
		end
		if type(state.weekly) == "table" and state.weekly.text and (tonumber(state.jobsDone) or 0) > 0 then
			contractLine = contractLine .. " " .. state.weekly.text
				.. (state.weekly.done and " -- DONE this week."
					or string.format(" (%d/%d, +$%s).", state.weekly.progress or 0,
						state.weekly.need or 0, fmt(state.weekly.reward or 0)))
		end
		if type(state.prestige) == "table" and state.prestige.title then
			contractLine = contractLine .. " " .. tostring(state.prestige.title) .. "."
		end
		if type(state.seasonal) == "table" and state.seasonal.enabled then
			contractLine = contractLine .. " Seasonal: " .. tostring(state.seasonal.name)
				.. " colors in COLORS (annex free paint)."
		end
		if (tonumber(state.jobsDone) or 0) == 0 and state.tiers and (state.tiers.load or 0) == 0 and (state.coins or 0) >= 300 then
			objectiveLabel.Text = "Next: SHOP Bigger load ($300 starter coins), then TAKE A JOB -- START HERE quick job." .. contractLine
		elseif (tonumber(state.jobsDone) or 0) == 0 then
			objectiveLabel.Text = "Next: TAKE A JOB -- pick the START HERE quick job, we send you to the site." .. contractLine
		elseif cheapest and state.coins >= cheapest then
			objectiveLabel.Text = "Next: you can afford " .. cheapestName .. " ($" .. fmt(cheapest) .. ") at the SHOP -- or TAKE A JOB for more work." .. contractLine
		elseif cheapest then
			objectiveLabel.Text = "Next: " .. cheapestName .. " needs $" .. fmt(cheapest - state.coins) .. " more -- TAKE A JOB to earn." .. contractLine
		else
			objectiveLabel.Text = "Next: tap TAKE A JOB -- pick a job, we send you to the site." .. contractLine
		end
	end
	finishBtn.Visible = state.job ~= nil
	jobsBtn.Text = (not state.job and (tonumber(state.jobsDone) or 0) > 0) and "NEXT JOB \u{25B8}" or "TAKE A JOB" -- sweepA finish->next pull
	if state.job then -- greyed until the finish gate is actually met
		local ready = (state.job.pct or 0) >= (state.job.finishPct or 90)
		finishBtn.BackgroundColor3 = ready and Color3.fromRGB(84, 140, 72)
			or Color3.fromRGB(110, 118, 130)
		finishBtn.Text = ready and "FINISH"
			or string.format("FINISH %d%%+", state.job.finishPct or 90)
	end
	hubBtn.Visible = state.job ~= nil
	coopUI.refresh() -- round 7 pill/panel/popup/button
	panelOpen = jobsPanel.Visible or shopPanel.Visible or colorPanel.Visible
	-- Rebuild open panels only when their inputs changed: rebuilding
	-- on every StateUpdate (several/sec while painting) destroyed
	-- buttons under the cursor and reset scroll.
	local tierSig = ""
	if type(state.tiers) == "table" then
		local ids = {} for id in pairs(state.tiers) do ids[#ids + 1] = id end
		table.sort(ids)
		for _, id in ipairs(ids) do tierSig ..= id .. "=" .. tostring(state.tiers[id]) .. ";" end
	end
	local sig = table.concat({ tostring(state.coins), tostring(state.level), tierSig,
		tostring(state.jobsDone), tostring(state.loadedColor),
		tostring(state.colorId),
		state.job and (state.job.id .. ":" .. math.floor(state.job.pct)) or "-",
		state.savedJob and tostring(state.savedJob.pct) or "-",
	}, "|")
	if sig ~= panelSig then
		panelSig = sig
		if jobsPanel.Visible then rebuildJobs() end
		if shopPanel.Visible then rebuildShop() end
		if colorPanel.Visible then rebuildColors() end
	end
	refreshTutorial()
end

---------------------------------------------------------------- PAINT MASKS
-- Per-surface EditableImage, initially fully transparent (old paint
-- shows through). Strokes ADD the loaded color with a roller-width
-- stripe: full alpha inside, feathered rim = crisp line, no squares.
-- Slight per-pixel shade noise so fresh paint isn't a flat fill.
local maskFolder = nil
local maskSurfaces = {}
local maskMode = nil -- "image" | "discs"
local discPool = {}
local lastCoopSeq = 0 -- co-op stroke dedupe
local pendingCoopStrokes = {} -- batches racing PaintInit (bounded)

local function ensureMaskFolder()
	if maskFolder and maskFolder.Parent then return maskFolder end
	maskFolder = Instance.new("Folder")
	maskFolder.Name = "PaintMasks"
	maskFolder.Parent = workspace
	return maskFolder
end

local function clearMasks()
	maskSurfaces = {}
	maskMode = nil
	lastCoopSeq = 0
	pendingCoopStrokes = {}
	if maskFolder then maskFolder:Destroy() maskFolder = nil end
	discPool = {}
end

local function hash2(x, y, seed)
	local h = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
	return h - math.floor(h)
end

local function buildMaskSurface(def, pxPerStud)
	local center = Vector3.new(def.cx, def.cy, def.cz)
	local normal = Vector3.new(def.nx, 0, def.nz)
	local right = def.nz ~= 0 and Vector3.new(def.nz, 0, 0) or Vector3.new(0, 0, -def.nx)
	local rec = { def = def, center = center, normal = normal, right = right,
		upv = Vector3.new(0, 1, 0), built = false }
	rec.W = math.clamp(math.floor(def.w * pxPerStud), 16, 1024)
	rec.H = math.clamp(math.floor(def.h * pxPerStud), 16, 1024)
	local img = nil
	if AssetService then
		local ok, res = pcall(function()
			return AssetService:CreateEditableImage({ Size = Vector2.new(rec.W, rec.H) })
		end)
		if ok then img = res end
	end
	if img then
		rec.img = img
		rec.buf = buffer.create(rec.W * rec.H * 4) -- zeroed = transparent
		local okWrite = pcall(function()
			img:WritePixelsBuffer(Vector2.new(0, 0), Vector2.new(rec.W, rec.H), rec.buf)
		end)
		if okWrite then
			local part = Instance.new("Part")
			part.Name = "PaintMask"
			part.Size = Vector3.new(def.w, def.h, 0.05)
			part.Transparency = 1
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.CFrame = CFrame.fromMatrix(center + normal * 0.06, right, rec.upv, normal)
			part.Parent = ensureMaskFolder()
			local decal = Instance.new("Decal")
			decal.Face = Enum.NormalId.Back
			decal.Transparency = 0
			pcall(function() decal.ColorMapContent = Content.fromObject(img) end)
			decal.Parent = part
			rec.part = part
			rec.built = true
			maskMode = "image"
			return rec
		end
	end
	rec.built = true -- disc fallback needs no per-surface build
	maskMode = maskMode or "discs"
	return rec
end

-- Stamp one disc of paint (uv in studs from surface center).
local function stampDisc(rec, du, dv, radius, rgb, strength)
	if maskMode == "discs" or not rec.img then
		-- soft-disc fallback: flattened cylinder, pooled, capped
		if #discPool > 2600 then return end
		local part = Instance.new("Part")
		part.Name = "PaintDisc"
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.07, radius * 2, radius * 2)
		part.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		part.Material = Enum.Material.SmoothPlastic
		part.Transparency = 1 - 0.94 * strength
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.CFrame = CFrame.fromMatrix(
			rec.center + rec.right * du + rec.upv * dv + rec.normal * 0.07,
			rec.normal, rec.upv, rec.right)
		part.Parent = ensureMaskFolder()
		table.insert(discPool, part)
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
			if dist < 1.08 then
				-- crisp edge: full inside 0.86, feather to 1.08
				local fall = dist <= 0.86 and 1 or (1.08 - dist) / 0.22
				-- sweepA: fence paint must not bridge plank gaps (pitch 1.555, gap .13)
			if def.name == "Fence boards" then
				local pu = ((px + 0.5) / W - 0.5) * def.w
				local ph = (pu + 0.777) % 1.555
				if ph < 0.07 or ph > 1.485 then continue end
			end
			local add = 0.92 * fall * strength
				local o = (py * W + px) * 4
				local a = buffer.readu8(rec.buf, o + 3) / 255
				local na = a + (0.97 - a) * add
				-- shade noise + roller stipple so paint reads textured
				local n = 0.92 + hash2(px, py, 13) * 0.14
				local mixv = add
				for ch = 0, 2 do
					local old = buffer.readu8(rec.buf, o + ch)
					local target = math.clamp(rgb[ch + 1] * n, 0, 255)
					buffer.writeu8(rec.buf, o + ch, math.floor(old + (target - old) * mixv))
				end
				buffer.writeu8(rec.buf, o + 3, math.floor(na * 255))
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

local function rgbOf(colorId)
	if state and state.palette then
		for _, c in ipairs(state.palette) do
			if c.id == colorId then return c.rgb end
		end
	end
	return { 200, 200, 200 }
end

local function applyStroke(data)
	if type(data) ~= "table" or not data.to then return end
	local rgb = rgbOf(data.colorId)
	local radius = (data.width or 2.2) / 2
	local from = data.from or data.to
	local seg = data.to - from
	local steps = math.max(1, math.ceil(seg.Magnitude / (radius * 0.55)))
	for _, rec in ipairs(maskSurfaces) do
		local delta = data.to - rec.center
		if math.abs(delta:Dot(rec.normal)) < 2.4 then
			local du = delta:Dot(rec.right)
			local dv = delta:Dot(rec.upv)
			if math.abs(du) < rec.def.w / 2 + radius + seg.Magnitude
				and math.abs(dv) < rec.def.h / 2 + radius + seg.Magnitude then
				for step = 0, steps do
					local p = from + seg * (step / steps)
					local d2 = p - rec.center
					stampDisc(rec, d2:Dot(rec.right), d2:Dot(rec.upv),
						radius, rgb, (data.strength or 1) * (data.tool == "brush" and 0.45 or 0.22)) -- sweepA: one pass = thin coat; opaque only as server cover-need (.46s roller/.24s brush) accrues
				end
				if data.drip then -- drip streak running down from the stroke
					for i = 1, 7 do
						stampDisc(rec, du + (hash2(i, 3, 7) - 0.5) * 0.5,
							dv - i * 0.55, 0.16, rgb, 0.2)
					end
				end
			end
		end
	end
end

-- Co-op stroke batch: identical quantized segment entries on every
-- member. Hard validation + cap; seq dedupe vs snapshot/log replay.
local function applyStrokeBatch(data)
	if type(data) ~= "table" or type(data.strokes) ~= "table" then return end
	local n = 0
	for _, e in ipairs(data.strokes) do
		n += 1
		if n > 64 then break end
		if type(e) == "table" and type(e[1]) == "number" and e[1] > lastCoopSeq
			and type(e[2]) == "number" and type(e[3]) == "number" and type(e[4]) == "number"
			and type(e[5]) == "number" and type(e[6]) == "number" and type(e[7]) == "number"
			and e[2] == e[2] and e[5] == e[5]
			and math.abs(e[2]) < 9000 and math.abs(e[5]) < 9000
			and math.abs(e[3]) < 200 and math.abs(e[6]) < 200
			and (e[8] == "roller" or e[8] == "brush")
			and type(e[9]) == "number" and e[9] >= 0.3 and e[9] <= 5
			and type(e[10]) == "string"
			and type(e[11]) == "number" and e[11] >= 0 and e[11] <= 1.5 then
			lastCoopSeq = e[1]
			local stroke = { from = Vector3.new(e[2], e[3], e[4]),
				to = Vector3.new(e[5], e[6], e[7]), tool = e[8], width = e[9],
				colorId = e[10], strength = e[11], drip = e[12] == 1,
				nx = tonumber(e[13]) or 0, nz = tonumber(e[14]) or 0 }
			if #maskSurfaces == 0 then
				if #pendingCoopStrokes < 512 then
					table.insert(pendingCoopStrokes, stroke)
				end
			else
				applyStroke(stroke)
			end
		end
	end
end

local function onPaintInit(data)
	if type(data) ~= "table" or type(data.surfaces) ~= "table" or #data.surfaces == 0 then
		showToast("ERROR: job site arrived with no paintable surfaces -- HUB button, then retake the job.")
		return
	end
	clearMasks()
	local totalArea = 0
	for _, s in ipairs(data.surfaces) do
		-- bonus accent walls (round 4) share the mask budget but must
		-- not shrink the real job surfaces' pixel resolution
		if not s.bonus then totalArea += s.w * s.h end
	end
	-- pixel budget ~1.8M px/site; ~15 px/stud on a big house
	local pxPerStud = math.clamp(math.sqrt(1800000 / math.max(totalArea, 1)), 7, 20)
	for _, def in ipairs(data.surfaces) do
		table.insert(maskSurfaces, buildMaskSurface(def, pxPerStud))
	end
	if maskMode == "discs" then
		showToast("EditableImage unavailable (enable Mesh/Image APIs) -- soft-disc paint fallback.")
	end
	-- resume: repaint already-painted node discs (exact % is server-side;
	-- visuals approximate node centers, strokes refine from there)
	if data.painted then
		-- node index -> surface/uv mirrors server buildNodes order
		local idx = 0
		local nodeMap = {}
		for si, def in ipairs(data.surfaces) do
			-- bonus surfaces have no server nodes; skipping them keeps
			-- node indices aligned with the server exactly
			if def.bonus then continue end
			local cols = math.max(1, math.floor(def.w / 1.15))
			local rows = math.max(1, math.floor(def.h / 1.15))
			for r = 0, rows - 1 do
				for c = 0, cols - 1 do
					idx += 1
					nodeMap[idx] = { si = si,
						u = -def.w / 2 + (c + 0.5) * (def.w / cols),
						v = -def.h / 2 + (r + 0.5) * (def.h / rows) }
				end
			end
		end
		for _, p in ipairs(data.painted) do
			local nm = nodeMap[p.i]
			if nm and maskSurfaces[nm.si] then
				stampDisc(maskSurfaces[nm.si], nm.u, nm.v, 0.72, rgbOf(p.colorId), 1)
			end
		end
	end
	-- co-op late join: replay bounded stroke log since checkpoint,
	-- then live strokes queued during init (seq deduped throughout)
	if type(data.coop) == "table" then
		lastCoopSeq = tonumber(data.coop.snapshotSeq) or 0
		if type(data.coop.log) == "table" then
			for start = 1, #data.coop.log, 64 do
				local slice = {}
				for i = start, math.min(#data.coop.log, start + 63) do
					table.insert(slice, data.coop.log[i])
				end
				applyStrokeBatch({ strokes = slice })
			end
		end
		if (tonumber(data.coop.seq) or 0) > lastCoopSeq then
			lastCoopSeq = tonumber(data.coop.seq)
		end
	end
	local queued = pendingCoopStrokes
	pendingCoopStrokes = {}
	for _, stroke in ipairs(queued) do applyStroke(stroke) end
end

---------------------------------------------------------------- INPUT / RIG
local holding = false
local lastSentAt = 0
local rig = nil
local rigEmitter = nil
local rigEdgeL, rigEdgeR = nil, nil
local rigArm, rigGrip = nil, nil -- tool-fix: handle from roller to hand (was floating cylinder)
local function ensureRig()
	if rig and rig.Parent then return rig end
	rig = Instance.new("Part")
	rig.Name = "RollerRig"
	rig.Shape = Enum.PartType.Cylinder
	rig.Anchored = true
	rig.CanCollide = false
	rig.CanQuery = false
	rig.CanTouch = false
	rig.CastShadow = false
	rig.Material = Enum.Material.Fabric
	rig.Transparency = 1
	rig.Parent = workspace
	-- WAVE2 roller edge caps: bright discs at both roller ends so the
	-- painted stripe edge reads before you move (cut-line feedback).
	rigEdgeL = Instance.new("Part")
	rigEdgeR = Instance.new("Part")
	for _, e in ipairs({ rigEdgeL, rigEdgeR }) do
		e.Name = "RollerEdge"
		e.Shape = Enum.PartType.Cylinder
		e.Anchored = true
		e.CanCollide = false
		e.CanQuery = false
		e.CanTouch = false
		e.CastShadow = false
		e.Material = Enum.Material.SmoothPlastic
		e.Color = Color3.fromRGB(255, 226, 140)
		e.Transparency = 1
		e.Parent = workspace
	end
	rigArm = Instance.new("Part"); rigGrip = Instance.new("Part")
	for _, e in ipairs({ rigArm, rigGrip }) do
		e.Name = e == rigArm and "RollerFrameArm" or "RollerGrip"
		e.Shape = Enum.PartType.Cylinder; e.Anchored = true; e.CanCollide = false
		e.CanQuery = false; e.CanTouch = false; e.CastShadow = false
		e.Material = e == rigArm and Enum.Material.Metal or Enum.Material.Rubber
		e.Color = e == rigArm and Color3.fromRGB(150, 156, 164) or Color3.fromRGB(52, 54, 58)
		e.Transparency = 1; e.Parent = workspace
	end
	pcall(function()
		rigEmitter = Instance.new("ParticleEmitter")
		rigEmitter.Rate = 26
		rigEmitter.Lifetime = NumberRange.new(0.18, 0.4)
		rigEmitter.Speed = NumberRange.new(1.2, 3.2)
		rigEmitter.SpreadAngle = Vector2.new(55, 55)
		rigEmitter.Size = NumberSequence.new(0.16)
		rigEmitter.Transparency = NumberSequence.new(0.35)
		rigEmitter.Enabled = false
		rigEmitter.Parent = rig
	end)
	return rig
end

local touchAimPos = nil -- DEEP6: finger position (GetMouseLocation is stale/absent on touch)
local function aimHit()
	local camera = workspace.CurrentCamera
	if not camera then return nil end
	local mouse = touchAimPos or UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	local exclude = {}
	-- DEEP6: exclude EVERY character (co-op partner standing at the
	-- wall used to eat the roller ray = dead paint), not just own.
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then table.insert(exclude, p.Character) end
	end
	if maskFolder then table.insert(exclude, maskFolder) end
	params.FilterDescendantsInstances = exclude
	local result = workspace:Raycast(ray.Origin, ray.Direction * 90, params)
	if result then return result.Position, result.Normal end
	return ray.Origin + ray.Direction * 40, -ray.Direction
end

local verbOn = false
local function setVerb(on)
	if verbOn == on then return end
	verbOn = on
	if on then
		playSound("verb", "start")
		loopSound("verb", "loop")
	else
		stopLoop("verb", "loop")
		playSound("verb", "stop")
	end
end
local function resetHolding()
	holding = false
	setVerb(false)
	fire("RollAim", Vector3.new(0, -999, 0), false)
	if rig then rig.Transparency = 1 end
	if rigEdgeL then rigEdgeL.Transparency = 1 end
	if rigEdgeR then rigEdgeR.Transparency = 1 end
	if rigArm then rigArm.Transparency = 1 end
	if rigGrip then rigGrip.Transparency = 1 end
	if rigEmitter then rigEmitter.Enabled = false end
end
-- Crew C: verb gate must cover EVERY modal, not just main panels:
-- clicking the WORKERS/card/dialogue/how-to background used to start
-- painting behind it (processed only covers buttons, not frames).
settings._modalOpen = function()
	local now = os.clock()
	if settings._modalAt and now - settings._modalAt < 0.15 then
		return settings._modalCached == true
	end
	settings._modalAt = now
	settings._modalCached = false
	if jobsPanel.Visible or shopPanel.Visible or colorPanel.Visible
		or settingsPanel.Visible then settings._modalCached = true return true end
	if settings.R8 and settings.R8.panel and settings.R8.panel.Visible then
		settings._modalCached = true return true
	end
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then for _, d in ipairs(pg:GetDescendants()) do
		if d.Visible and (d.Name == "WorkerE_Manage" or d.Name == "WorkerE_Card"
			or d.Name == "WorkerE_Dialogue" or d.Name == "DeepHowToCard") then
			settings._modalCached = true return true
		end
	end end
	return false
end
-- death / focus loss mid-drag must not leave the verb stuck on
player.CharacterAdded:Connect(function() resetHolding() end)
pcall(function() UserInputService.WindowFocusReleased:Connect(resetHolding) end)

UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.Escape then -- PW lesson: Escape closes any modal
		closePanels() panelOpen = false resetHolding() return
	end
	if processed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		-- PW lesson: core verb must not start behind a modal
		if settings._modalOpen() then return end
		if input.UserInputType == Enum.UserInputType.Touch then
			touchAimPos = Vector2.new(input.Position.X, input.Position.Y)
		else touchAimPos = nil end
		holding = true
	elseif input.KeyCode == Enum.KeyCode.One then fire("SetTool", "roller")
	elseif input.KeyCode == Enum.KeyCode.Two then fire("SetTool", "brush")
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		touchAimPos = nil
		resetHolding()
	end
end)
-- DEEP6: drag-painting follows the finger, not the press point
pcall(function()
	UserInputService.TouchMoved:Connect(function(input)
		if holding and input.UserInputType == Enum.UserInputType.Touch then
			touchAimPos = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
end)

RunService.RenderStepped:Connect(function()
	updateMarker()
	if holding and settings._modalOpen() then
		resetHolding() -- modal opened mid-drag: verb stops
	end
	setVerb(holding and state ~= nil and state.job ~= nil)
	if not holding or not state or not state.job then return end
	local hit, normal = aimHit()
	if not hit then return end
	-- roller rig hugging the wall at the aim point
	local r = ensureRig()
	local width = state.tool == "brush" and 0.9 or 2.4
	r.Size = Vector3.new(width, 0.95, 0.95)
	r.Color = paletteRGB(state.loadedColor)
	r.Transparency = 0.08
	if rigEmitter then
		local c = paletteRGB(state.loadedColor)
		pcall(function() rigEmitter.Color = ColorSequence.new(c) end)
		rigEmitter.Enabled = state.job ~= nil and settings.particles
	end
	local up = math.abs(normal.Y) > 0.9 and Vector3.new(0, 0, 1) or Vector3.new(0, 1, 0)
	local right = up:Cross(normal).Unit
	r.CFrame = CFrame.fromMatrix(hit + normal * 0.55, right, normal:Cross(right), normal)
	if rigEdgeL and rigEdgeR then
		for _, pair in ipairs({ { rigEdgeL, -1 }, { rigEdgeR, 1 } }) do
			pair[1].Size = Vector3.new(0.22, 1.15, 1.15)
			pair[1].Transparency = 0.15
			pair[1].CFrame = r.CFrame * CFrame.new(pair[2] * (width / 2 + 0.12), 0, 0)
		end
	end
	-- tool-fix: frame arm + grip from roller centre back toward the
	-- player hand; paint origin stays exactly at hit (roller contact)
	if rigArm and rigGrip then
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local handPos = hrp and (hrp.Position + Vector3.new(0, 0.6, 0) + hrp.CFrame.RightVector * 1.4) or (hit + normal * 5)
		local mid = (hit + handPos) / 2
		local len = math.max((handPos - hit).Magnitude, 0.1)
		rigArm.Size = Vector3.new(len * 0.62, 0.2, 0.2); rigArm.Transparency = 0.05
		rigArm.CFrame = CFrame.lookAt(hit + (handPos - hit) * 0.31, handPos) * CFrame.Angles(0, math.rad(90), 0)
		rigGrip.Size = Vector3.new(len * 0.38, 0.52, 0.52); rigGrip.Transparency = 0.05
		rigGrip.CFrame = CFrame.lookAt(hit + (handPos - hit) * 0.81, handPos) * CFrame.Angles(0, math.rad(90), 0)
	end
	local now = os.clock()
	if now - lastSentAt >= 0.07 then
		lastSentAt = now
		fire("RollAim", hit, true)
	end
end)

-- sprint
local function sprintKey(k)
	return k == Enum.KeyCode.LeftShift or k == Enum.KeyCode.RightShift
end
local function restoreWalkSpeed()
	local hum = player.Character and player.Character:FindFirstChild("Humanoid")
	if hum then hum.WalkSpeed = 16 end -- exact base; no other speed system
end
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if sprintKey(input.KeyCode) then
		local hum = player.Character and player.Character:FindFirstChild("Humanoid")
		if hum then hum.WalkSpeed = 24 end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if sprintKey(input.KeyCode) then restoreWalkSpeed() end
end)
-- focus loss / death mid-sprint: InputEnded may never fire, and the
-- boosted 24 would stick forever (Snow/Leaf parity)
pcall(function() UserInputService.WindowFocusReleased:Connect(restoreWalkSpeed) end)
player.CharacterAdded:Connect(restoreWalkSpeed)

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
local driveHint = label(drivePanel, "Van is parked decoration - walk to your job",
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
		local hint = "Van is parked decoration - walk to your job"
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

---------------------------------------------------------------- REMOTES BIND
local function bindRemotes()
	local folder = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
		-- Duplicate folders (stale place / script re-run) made
		-- WaitForChild bind the wrong one and state never arrived.
		-- Poll briefly for the folder holding every required remote;
		-- fall back to the most complete one seen.
		local required = { "StateUpdate", "Toast", "TakeJob", "FinishJob", "LeaveJob", "BuyUpgrade" }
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
	for _, ev in ipairs(folder:GetChildren()) do remotes[ev.Name] = ev end
	local prevJob, prevCoins, prevPct = nil, nil, nil
	local comboStart, comboMark = nil, 0
	if remotes.StateUpdate then
		remotes.StateUpdate.OnClientEvent:Connect(function(s)
			local hadJob = prevJob ~= nil
			if type(s.settings) == "table" and os.clock() > settingsDirtyUntil then
				if type(s.settings.volume) == "number" then settings.volume = math.clamp(s.settings.volume, 0, 1) end
				if type(s.settings.muted) == "boolean" then settings.muted = s.settings.muted end
				if type(s.settings.particles) == "boolean" then settings.particles = s.settings.particles end
				if type(s.settings.shake) == "boolean" then settings.shake = s.settings.shake end
				if type(s.settings.hints) == "boolean" then settings.hints = s.settings.hints end
			if s.settings.detail == "high" or s.settings.detail == "balanced" then settings.detail = s.settings.detail end
			if tonumber(s.settings.textScale) then settings.textScale = math.clamp(s.settings.textScale, 0.85, 1.45) end
			if type(s.settings.reducedMotion) == "boolean" then settings.reducedMotion = s.settings.reducedMotion end
			if type(s.settings.colorblind) == "boolean" then settings.colorblind = s.settings.colorblind end
			if ({ E = true, F = true, Q = true, R = true })[s.settings.promptKey] then settings.promptKey = s.settings.promptKey end
			refreshSettingsUI()
				applyVolume()
			end
			setAmbient(s.job and "site" or "hub")
			if hadJob and not s.job and prevCoins and (s.coins or 0) > prevCoins then
				playSound("success", "complete")
				confetti()
			end
			-- clean combo: coverage rising while holding
			if s.job and holding and prevPct and s.job.pct > prevPct + 0.01 then
				if not comboStart then comboStart, comboMark = os.clock(), 0 end
				local secs = os.clock() - comboStart
				for _, mark in ipairs({ 45, 30, 15 }) do
					if secs >= mark and comboMark < mark then
						comboMark = mark
						comboLabel.Text = mark .. "s CLEAN COMBO!"
					comboLabel.TextSize = 22 + mark / 5 -- WAVE2 combo readability grows with mark
						playSound("success", "milestone")
						task.delay(2.2, function()
							if comboLabel.Text == mark .. "s CLEAN COMBO!" then comboLabel.Text = "" end
						end)
						break
					end
				end
			elseif not holding or not s.job then
				comboStart, comboMark = nil, 0
			end
			if prevCoins == nil and (tonumber(s.jobsDone) or 0) == 0 and not s.job then
				showToast("Welcome to TrueCoat! SHOP Bigger load ($300 starter coins) first, then TAKE A JOB (bottom right) START HERE quick job. Hold LEFT MOUSE + drag to paint.")
			end
			prevJob, prevCoins = s.job, s.coins
			prevPct = s.job and s.job.pct or nil
			state = s
			refreshHUD()
		end)
	end
	if remotes.Toast then
		remotes.Toast.OnClientEvent:Connect(function(msg) showToast(msg) end)
	end
	if remotes.PaintInit then
		remotes.PaintInit.OnClientEvent:Connect(onPaintInit)
	end
	if remotes.PaintStroke then
		remotes.PaintStroke.OnClientEvent:Connect(applyStroke)
	end
	if remotes.PaintStrokeBatch then
		remotes.PaintStrokeBatch.OnClientEvent:Connect(applyStrokeBatch)
	end
	if remotes.PaintClear then
		remotes.PaintClear.OnClientEvent:Connect(clearMasks)
	end
	if remotes.OpenPanel then
		remotes.OpenPanel.OnClientEvent:Connect(function(which)
			closePanels()
			if which == "shop" then rebuildShop() shopPanel.Visible = true
			elseif which == "trophies" and settings.R8 then settings.R8.openTrophies()
			else rebuildJobs() jobsPanel.Visible = true end
			panelOpen = true
		end)
	end
end
-- UI click sound on every button, present and future (throttled)
do
	local lastClick = 0
	local function hookBtn(inst)
		if inst:IsA("GuiButton") then
			inst.MouseButton1Click:Connect(function()
				if os.clock() - lastClick > 0.05 then
					lastClick = os.clock()
					playSound("ui", "click")
				end
			end)
		end
	end
	for _, d in ipairs(gui:GetDescendants()) do hookBtn(d) end
	gui.DescendantAdded:Connect(hookBtn)
end
bindRemotes()
setAmbient("hub")
refreshHUD()
-- WAVE3: welcome moved into first StateUpdate (new players only);
-- returning players get the server resume toast instead of a tutorial.

---------------------------------------------------------------- ROUND 8: trophies / a11y / weather FX / env pill
-- Achievements panel (display only, from StateUpdate.trophies),
-- accessibility apply (text scale, prompt-key remap display+local
-- keycode, reduced motion gates above), local drizzle parts when
-- server weather is on (visual only, capped, reduced-motion off),
-- env pill naming season/clock/weather in text (never color-only).
do
	settings.R8 = { baseText = {}, sig = "", drops = {}, envText = "" }
	settings.R8.btn = button(gui, "TROPHIES", UDim2.fromOffset(110, 48), UDim2.new(1, -206, 0, 14),
		Color3.fromRGB(96, 76, 36), 15)
	settings.R8.btn.Name = "TrophiesBtn"
	settings.R8.panel, settings.R8.list = makePanel("TROPHY HALL", 520, 540)
	settings.R8.panel.Name = "R8_TrophiesPanel" -- one-modal scan target
		settings.R8.hint = label(settings.R8.panel, "Earned = [OK] + gold. Locked shows progress. "
		.. "The hall east of the plaza lights your earned lamps (hold E inside).",
		UDim2.fromOffset(488, 36), UDim2.fromOffset(16, 48), 14, Color3.fromRGB(170, 184, 196))
	settings.R8.hint.TextYAlignment = Enum.TextYAlignment.Top
	function settings.R8.openTrophies()
		settings.R8.rebuild()
		closePanels()
		settings.R8.panel.Visible = true
	end
	settings.R8.btn.MouseButton1Click:Connect(function() settings.R8.openTrophies() end)
	function settings.R8.rebuild()
		local t = state and state.trophies
		if type(t) ~= "table" or type(t.list) ~= "table" then return end
		local sigParts = {}
		for _, a in ipairs(t.list) do
			table.insert(sigParts, a.id .. ":" .. tostring(a.cur) .. ":" .. tostring(a.earned))
		end
		local sig = table.concat(sigParts, "|")
		if sig == settings.R8.sig and #settings.R8.list:GetChildren() > 1 then return end
		settings.R8.sig = sig
		for _, c in ipairs(settings.R8.list:GetChildren()) do
			if not c:IsA("UIListLayout") then c:Destroy() end
		end
		local order = 0
		local function header(text)
			order += 1
			local h = label(settings.R8.list, text, UDim2.fromOffset(488, 28), nil, 17, Color3.fromRGB(255, 220, 140))
			h.LayoutOrder = order
			h.ZIndex = 12
		end
		header(string.format("ACHIEVEMENTS  %d / %d earned", t.earned or 0, t.total or #t.list))
		for _, a in ipairs(t.list) do
			order += 1
			local row = make("Frame", { Size = UDim2.fromOffset(488, 58), BackgroundColor3 = Color3.fromRGB(44, 52, 62) }, settings.R8.list)
			corner(row, 10)
			row.LayoutOrder = order
			row.BackgroundColor3 = a.earned and Color3.fromRGB(64, 54, 28) or Color3.fromRGB(44, 52, 62)
			local title = label(row, string.format("%s %s  %s", a.icon or "*",
				a.name or a.id, a.earned and "[OK] EARNED" or "[ ] LOCKED"),
				UDim2.fromOffset(330, 26), UDim2.fromOffset(12, 4), 16,
				a.earned and Color3.fromRGB(255, 220, 140) or Color3.fromRGB(238, 242, 246))
			title.ZIndex = 12
			local desc = label(row, a.desc or "", UDim2.fromOffset(330, 22),
				UDim2.fromOffset(12, 30), 13, Color3.fromRGB(170, 184, 196))
			desc.ZIndex = 12
			local _, fill = bar(row, UDim2.fromOffset(120, 12), UDim2.fromOffset(352, 14),
				a.earned and Color3.fromRGB(255, 220, 140) or Color3.fromRGB(96, 200, 210))
			setBar(fill, (tonumber(a.need) or 1) > 0 and (a.cur or 0) / a.need or 0)
			local prog = label(row, string.format("%s / %s", fmt(a.cur or 0), fmt(a.need or 0)),
				UDim2.fromOffset(120, 20), UDim2.fromOffset(352, 30), 13, Color3.fromRGB(170, 184, 196),
				Enum.TextXAlignment.Right)
			prog.ZIndex = 12
		end
		header("COLLECTIONS")
		for _, c in ipairs(t.collections or {}) do
			order += 1
			local row = make("Frame", { Size = UDim2.fromOffset(488, 44), BackgroundColor3 = Color3.fromRGB(44, 52, 62) }, settings.R8.list)
			corner(row, 10)
			row.LayoutOrder = order
			row.BackgroundColor3 = Color3.fromRGB(44, 52, 62)
			local done = (c.cur or 0) >= (c.need or 1)
			local title = label(row, string.format("%s %s  %s", c.icon or "+",
				c.name or "", done and "[OK] COMPLETE" or "[ ] IN PROGRESS"),
				UDim2.fromOffset(330, 44), UDim2.fromOffset(12, 0), 15,
				done and Color3.fromRGB(255, 220, 140) or Color3.fromRGB(238, 242, 246))
			title.ZIndex = 12
			local prog = label(row, string.format("%s / %s", fmt(c.cur or 0), fmt(c.need or 0)),
				UDim2.fromOffset(120, 44), UDim2.fromOffset(352, 0), 14, Color3.fromRGB(170, 184, 196),
				Enum.TextXAlignment.Right)
			prog.ZIndex = 12
		end
	end
	settings.R8.pill = make("Frame", { Size = UDim2.fromOffset(430, 30), Position = UDim2.new(0.5, -215, 0, 88), BackgroundColor3 = Color3.fromRGB(24, 30, 38), BackgroundTransparency = 0.15 }, gui)
	corner(settings.R8.pill, 10)
	settings.R8.pill.Name = "EnvPill"
	settings.R8.pill.Visible = false
	settings.R8.pillText = label(settings.R8.pill, "", UDim2.fromOffset(406, 30), UDim2.fromOffset(12, 0),
		14, Color3.fromRGB(238, 242, 246), Enum.TextXAlignment.Center)
	function settings.R8.refreshEnv()
		local env = state and state.env
		if type(env) ~= "table" then settings.R8.pill.Visible = false return end
		local bits = {}
		if env.season2 and env.season2.enabled then table.insert(bits, env.season2.name) end
		if state and state.seasonal and state.seasonal.enabled then table.insert(bits, state.seasonal.name) end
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
		local scale = math.clamp(tonumber(settings.textScale) or 1, 0.85, 1.45)
		for _, d in ipairs(gui:GetDescendants()) do
			if (d:IsA("TextLabel") or d:IsA("TextButton")) and not d.TextScaled then
				if settings.R8.baseText[d] == nil then settings.R8.baseText[d] = tonumber(d.TextSize) or 16 end
				local want = math.floor(settings.R8.baseText[d] * scale + 0.5)
				if d.TextSize ~= want then d.TextSize = want end
			end
		end
		local key = Enum.KeyCode[settings.promptKey or "E"] or Enum.KeyCode.E
		local ws = game:GetService("Workspace")
		for _, d in ipairs(ws:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				pcall(function() d.KeyboardKeyCode = key end)
			end
		end
		-- settings buttons refresh via refreshSettingsUI (which calls applyA11y)
	end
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
			local env = state and state.env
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
			if (settings.promptKey or "E") ~= "E" then settings.R8.applyA11y() end
		end
	end)
	settings.R8.applyA11y()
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
		kind = "paint", symbol = "◑",
		accent = Color3.fromRGB(255, 92, 72),
		title = "Tap TAKE A JOB",
		hint = "Pick a QUICK job - scroll in close for your roller",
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
	-- trail parts (hub trail retired with the job board; kept hidden)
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
		-- No hub trail: jobs are picked in the TAKE A JOB tab, there
		-- is no physical board to walk to. On site the WorkerE
		-- chevrons aim at the nearest unpainted node instead.
		local showTrail = false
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
----------------------------------------------------------------------
-- DEEP4 procedural surface textures (Bobby: "almost everything
-- textured"): ported from Pressure Wash. Server tags large flat
-- surfaces TexKind/TexFaces; client generates a stud-space
-- EditableImage pattern (brick mortar, siding shadow lines, wood
-- grain/knots, concrete joints/cracks, shingle tabs, metal seams/
-- rivets, grass blades, stucco, asphalt) tinted by part color, as a
-- Decal per face. Distance-culled (apply <380, remove >520, cap
-- 240, faces >110 studs skipped). Paint masks sit 0.06 studs proud
-- of the wall, above these decals, so fresh paint covers the old
-- textured surface and unpainted areas still read textured. No
-- asset IDs; if EditableImage APIs are off this disables itself and
-- the server part-line texture remains the fallback.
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
			local patch = 0.78 + vnoise(u, v, 5.5) * 0.5
			local blade = hash2(math.floor(u * 9), math.floor(v * 9))
			if blade > 0.82 then return 1.28 * patch, false end
			if blade < 0.14 then return 0.70 * patch, false end
			return patch, false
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
								img = imageFor(kind, part.Color, fw, fh)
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
		accent = {255, 110, 199},
		accent2 = {255, 170, 225},
		objY = 128,
		railY = 330,
		tab1 = "CONTRACTS", -- management/track list; taking work is TAKE A JOB only
		tab2 = "WORKERS",
		tab3 = "STATS",
		panelTitle = "WORKERS & CONTRACTS",
		panelFoot = "CONTRACTS = track work • WORKERS = hire/manage crew • STATS = career • M opens/closes",
		npcName = "Paula — Paint Shop Owner",
		npcShort = "Paula",
		npcSeed = 19,
		roles = {"Lead Painter", "Trimmer", "Prep Hand", "Color Mixer"},
		objStart = "Tap TAKE A JOB (bottom right)",
		objSub = "QUICK house first — match body + trim colors",
		objWork = "Paint",
		careerName = "Painting career",
		crewHint = "Invite crew from the CO-OP CREW panel.",
		landmarks = {"Shopkeeper", "Homeowner", "PaintShop", "Customer"},
		npcParts = {["Shopkeeper"] = true, ["Homeowner"] = true},
		lines = {"Hi, I'm Paula! SHOP Bigger load with your $300 starter coins first, then pick a QUICK house in TAKE A JOB — body + trim colors are on the card.", "Dip your roller, hold LMB to paint. Wrong color? Just paint over it with the right one.", "The objective card (top-right) shows your step and coverage. Finish past the target % to collect.", "Left rail: CONTRACTS tracks work, WORKERS hires/manages your painters, STATS is your career. TAKE A JOB starts work."}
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
	local function grad(p, a, b) -- GLOSS: 3-stop pill gradient
		mk("UIGradient", { Rotation = 90, Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(0.45, b),
			ColorSequenceKeypoint.new(1, Color3.new(b.R * 0.62, b.G * 0.62, b.B * 0.72)) }) }, p)
	end
	local function gloss(p, z) -- PAINT GLOSS for worker cards/buttons: one
		-- brush arc + dab, seeded by name/size so no two match; inset
		-- ellipses only, nothing square pokes past a pill/circle edge.
		p.ClipsDescendants = true; p.BorderSizePixel = 0
		local key = (p.Name or "") .. tostring(p.Size)
		local seed = 11
		for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
		local DABS = { Color3.fromRGB(255, 214, 90), Color3.fromRGB(120, 230, 255),
			Color3.fromRGB(255, 150, 190), Color3.fromRGB(255, 255, 255) }
		local arc = mk("Frame", { Name = "BrushArc",
			Size = UDim2.new(0.26 + (seed % 24) / 100, 0, 0, 8 + seed % 6),
			Position = UDim2.new(0.05 + (seed % 30) / 100, 0, 0, 3 + seed % 4),
			Rotation = -13 + seed % 27, BackgroundColor3 = DABS[seed % #DABS + 1],
			BackgroundTransparency = 0.48, BorderSizePixel = 0, Active = false,
			ZIndex = z or 46 }, p)
		mk("UICorner", { CornerRadius = UDim.new(0.5, 0) }, arc)
		local dab = mk("Frame", { Name = "PaintDab",
			Size = UDim2.fromOffset(9 + seed % 8, 9 + seed % 8),
			Position = UDim2.new(0.78 + (seed % 12) / 100, 0, 0, 4 + seed % 6),
			BackgroundColor3 = DABS[(seed + 2) % #DABS + 1],
			BackgroundTransparency = 0.55, BorderSizePixel = 0, Active = false,
			ZIndex = z or 46 }, p)
		mk("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dab)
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
		gloss(f, z or 40)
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
	-- DEEP4: parent to the ScreenGui (gui here is the SCALED main
	-- root; nesting double-scaled this overlay to ~0.13x on phones).
	local root = mk("Frame", { Name = "WorkerE_Root", Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 40 }, gui.Parent or gui)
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
			s = clamp(vp.X / 700, 0.5, 0.85)
		else
			s = clamp(math.min(vp.X / 1280, vp.Y / 720), 0.42, 1.12)
		end
		uiScale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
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
	railBtn(1, "▦", CFG.tab1, GREEN, Color3.fromRGB(120, 255, 170))
	railBtn(2, "☺☺", CFG.tab2, Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255))
	railBtn(3, "◎", "MAP", Color3.fromRGB(64, 196, 255), Color3.fromRGB(150, 230, 255))
	railBtn(4, "💬", "TALK", Color3.fromRGB(255, 110, 199), Color3.fromRGB(255, 170, 225))
	railBtn(5, "➤", "TRAIL", Color3.fromRGB(255, 170, 0), Color3.fromRGB(255, 215, 90))
-- generated image icons over drawn rail art (drawn = fallback)
museIcon(railBtns[CFG.tab1], "UI_JobsClipboardIcon", UDim2.fromOffset(9, 1), 36, 32, 49)
museIcon(railBtns[CFG.tab2], "UI_WorkersIcon", UDim2.fromOffset(9, 1), 36, 32, 49)
museIcon(railBtns["MAP"], "UI_MapPinIcon", UDim2.fromOffset(9, 1), 36, 32, 49)
museIcon(railBtns["TALK"], "UI_TalkBubbleIcon", UDim2.fromOffset(9, 1), 36, 32, 49)
museIcon(railBtns["TRAIL"], "UI_TrailArrowsIcon", UDim2.fromOffset(9, 1), 36, 32, 49)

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
	local dlg = chunky(hidden, UDim2.fromOffset(680, 158), UDim2.new(0.5, -340, 1, -178), -- DEEP4: fits 700-wide portrait design
		Color3.fromRGB(30, 34, 78), Color3.fromRGB(52, 62, 130), 20, 70)
	dlg.Name = "WorkerE_Dialogue"; dlg.Visible = false
	local nameTag = chunky(dlg, UDim2.fromOffset(340, 40), UDim2.fromOffset(18, 14), ACCENT, ACCENT2, 12, 72)
	txt(nameTag, CFG.npcName, UDim2.fromOffset(324, 40), UDim2.fromOffset(12, 0), 18, WHITE, Enum.TextXAlignment.Left, 73)
	local dlgText = txt(dlg, "", UDim2.fromOffset(636, 64), UDim2.fromOffset(22, 60), 19, WHITE, Enum.TextXAlignment.Left, 72)
	dlgText.TextYAlignment = Enum.TextYAlignment.Top
	local skipBtn = btn(dlg, "SKIP ▸▸", UDim2.fromOffset(130, 44), UDim2.fromOffset(384, 106),
		Color3.fromRGB(90, 100, 160), Color3.fromRGB(140, 155, 220), 14, 73)
	local nextBtn = btn(dlg, "NEXT ▸", UDim2.fromOffset(150, 44), UDim2.fromOffset(524, 106), GREEN,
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
				note = "CONTRACTS only tracks work. To start, tap TAKE A JOB.",
				role = j.tier == "big" and "Big project" or "Quick job" }
		end
		return rows
	end
	-- DEEP5 hiring panel: REAL server workers (hire cost charged,
	-- wage/net per minute, persisted). Defs + hired state come from
	-- the server payload; the helper model follows you while hired.
	local hired = {} -- name -> { role=, helper=, id= } (synced from state)
	local function workerRemote()
		local ok, ev = pcall(function()
			local rs = game:GetService("ReplicatedStorage")
			local remotes = rs and rs:FindFirstChild("Remotes")
			return remotes and remotes:FindFirstChild("WorkerAction")
		end)
		return ok and ev or nil
	end
	local function workerRow(def, i)
		local w = state and state.workers and state.workers[def.id]
		local isHired = type(w) == "table" and w.hired == true
		local role = (isHired and w.role) or def.best
		local coins = state and tonumber(state.coins) or 0
		return { name = def.name, seed = i * 7 + 3, worker = true, hired = isHired,
			workerId = def.id, wage = def.wage, cost = def.cost, role = role, best = def.best,
			sub = (isHired and ("HIRED  \u{2022}  " .. role .. "  \u{2022}  net +$" .. (def.netBest or 0) .. "/min best role")
				or ("Candidate  \u{2022}  best: " .. def.best .. "  \u{2022}  hire $" .. fmtN(def.cost))),
			mini = string.format("SPD %d  SKL %d  STA %d  wage $%d/min", def.speed, def.skill, def.stamina, def.wage),
			stars = def.stars,
			bars = { { "Speed", def.speed / 100 }, { "Skill", def.skill / 100 },
				{ "Stamina", def.stamina / 100 }, { "Wage", clamp(def.wage / 120, 0.06, 1) } },
			match = isHired and 100 or clamp(math.floor(100 * coins / math.max(def.cost, 1)), 3, 99),
			matchLabel = isHired and "On your crew" or "Affordability",
			action = isHired and "FIRE" or "HIRE", action2 = "ASSIGN",
			note = isHired and ("Earns net after wages per minute while you are on a job (hub = idle). Best role: " .. def.best .. " (+25%). ASSIGN cycles roles.")
				or ("One-time hire $" .. fmtN(def.cost) .. ", then net +$" .. (def.netBest or 0) .. "/min on " .. def.best .. " after wages, only while you are on a job. Saved to your crew.") }
	end
	local function crewRows()
		local rows = {}
		if not state or not state.workerDefs then return rows end
		for i, def in ipairs(state.workerDefs) do rows[#rows + 1] = workerRow(def, i) end
		return rows
	end
	local function spawnHelper(row)
		local model = mk("Model", { Name = "CrewHelper_" .. row.name }, workspace)
		local shirt = ACCENT
		local function limb(sx, sy, sz, ox, oy, oz, c)
			return mk("Part", { Size = Vector3.new(sx, sy, sz), Color = c,
				Material = Enum.Material.SmoothPlastic, Anchored = true,
				CanCollide = false, CanQuery = false, CanTouch = false,
				CFrame = CFrame.new(ox, oy, oz) }, model)
		end
		local parts = {
			legL = limb(0.55, 1.4, 0.55, -0.35, 0.7, 0, Color3.fromRGB(50, 55, 90)),
			legR = limb(0.55, 1.4, 0.55, 0.35, 0.7, 0, Color3.fromRGB(50, 55, 90)),
			torso = limb(1.5, 1.5, 0.8, 0, 2.15, 0, shirt),
			armL = limb(0.45, 1.35, 0.45, -1.0, 2.1, 0, shirt),
			armR = limb(0.45, 1.35, 0.45, 1.0, 2.1, 0, shirt),
			head = limb(0.95, 0.95, 0.95, 0, 3.45, 0, Color3.fromRGB(255, 205, 160)),
			cap = limb(1.05, 0.32, 1.05, 0, 4.02, 0, ACCENT2),
		}
		local bb = mk("BillboardGui", { Size = UDim2.fromOffset(190, 30), MaxDistance = 30,
			StudsOffset = Vector3.new(0, 2.6, 0), AlwaysOnTop = false }, parts.head) -- dialogue-overlap: was unbounded range
		local tag = mk("TextLabel", { Text = row.name .. " - " .. row.role,
			Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(38, 48, 92),
			BackgroundTransparency = 0.15, Font = Enum.Font.GothamBlack, TextSize = 15,
			TextColor3 = WHITE, TextStrokeColor3 = INK, TextStrokeTransparency = 0.4 }, bb)
		corner(tag, 10); stroke(tag, INK, 2)
		return { model = model, parts = parts, tag = tag, phase = math.random() * 6 }
	end
	-- DEEP5: keep helper models in sync with the SAVED crew (spawn on
	-- join/hire, despawn on fire, retag on assign) -- panel or not.
	local function syncHelpers()
		if not state or not state.workerDefs then return end
		local want = {}
		for _, def in ipairs(state.workerDefs) do
			local w = state.workers and state.workers[def.id]
			if type(w) == "table" and w.hired == true then want[def.name] = { def = def, role = w.role or def.best } end
		end
		for name, h in pairs(hired) do
			if not want[name] then
				if h.helper then h.helper.model:Destroy() end
				hired[name] = nil
			end
		end
		for name, e in pairs(want) do
			if not hired[name] then
				hired[name] = { role = e.role, id = e.def.id,
					helper = spawnHelper({ name = name, role = e.role }) }
			elseif hired[name].role ~= e.role then
				hired[name].role = e.role
				if hired[name].helper then hired[name].helper.tag.Text = name .. "\n" .. e.role end
			end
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
				if d.Name == "JobsPanel" or d.Name == "ShopPanel" or d.Name == "ColorPanel"
				or d.Name == "SettingsPanel" or d.Name == "R8_TrophiesPanel"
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
		objSub.Text = "Fire " .. row.name .. "? Hire cost is not refunded. Tap SURE? to confirm."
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
			if not row.hired then objSub.Text = "Hire " .. row.name .. " first, then ASSIGN a role."; return end
			local idx = 1
			for i, r in ipairs(CFG.roles) do if r == row.role then idx = i end end
			local newRole = CFG.roles[idx % #CFG.roles + 1]
			local ev = workerRemote()
			if ev then ev:FireServer("assign", row.workerId, newRole) end
			objSub.Text = row.name .. " \u{2192} " .. newRole .. (newRole == row.best and " (best role, +25%)" or (" (best is " .. tostring(row.best) .. ", +25%)"))
			return
		end
		if row.worker then
			if row.hired and not fireArmedFor(row) then return armFire(row) end
			fireArm.id = nil
			local ev = workerRemote()
			if not ev then objSub.Text = "Crew panel is still connecting - try again in a sec."; return end
			ev:FireServer(row.hired and "fire" or "hire", row.workerId, row.role)
			objSub.Text = row.hired and ("Letting " .. row.name .. " go\u{2026}")
				or ("Hiring " .. row.name .. " for $" .. fmtN(row.cost or 0) .. "\u{2026}")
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
	local dlgIdx, dlgShown, dlgFull = 1, 0, ""
	local function dlgLine(i)
		dlgIdx = i
		dlgFull = CFG.lines[clamp(i, 1, #CFG.lines)]
		dlgShown = 0
		dlgText.Text = ""
		nextBtn.Text = (i >= #CFG.lines) and "DONE ✓" or "NEXT ▸"
	end
	local function openDlg()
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
				dlgShown = math.min(#dlgFull, dlgShown + 2)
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
		if not state then return 1, 3, CFG.objStart, "Waiting for server…", 0.05 end
		if state.job then
			local pct = tonumber(state.job.pct) or 0
			local finish = tonumber(state.job.finishPct) or 90
			if pct >= finish then
				return 3, 3, "FINISH the job!", string.format("%.1f%% painted — collect your pay", pct), 1
			end
			return 2, 3, CFG.objWork .. " " .. tostring(state.job.name or "the job"),
				string.format("%.1f%% done — finish at %.0f%%", pct, finish), clamp(pct / 100, 0.03, 1)
		end
		-- starter-buy step first, matching the HUD objective line
		if (state.jobsDone or 0) == 0 and state.tiers
			and (state.tiers.load or 0) == 0 and (state.coins or 0) >= 300 then
			return 1, 3, "SHOP: Bigger load ($300)",
				"Starter coins -- then TAKE A JOB, START HERE quick job", 0.08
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
		if input.KeyCode == Enum.KeyCode.Escape then showOnly(nil) return end -- PW lesson: Escape before processed (core menu eats it)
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
		-- hired helpers follow in formation (role = slot), bobbing walk
		if hrp then
			local slot = 0
			for _, h in pairs(hired) do
				slot += 1
				if h.helper then
					local side = (slot - 2) * 3.4
					local back = 4.5 + (slot % 2) * 1.6
					local base = (hrp.CFrame * CFrame.new(side, -2.6, back)).Position
					local bob = math.abs(math.sin(os.clock() * 7 + h.helper.phase)) * 0.35
					local face = CFrame.lookAt(Vector3.new(base.X, base.Y + bob, base.Z),
						Vector3.new(hrp.Position.X, base.Y + bob, hrp.Position.Z))
					for _, part in pairs(h.helper.parts) do
						local off = part:GetAttribute("off")
						if not off then
							off = part.Position
							part:SetAttribute("off", off)
						end
						part.CFrame = face * CFrame.new(off)
					end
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
		if tickN % 60 == 0 then syncHelpers() end
		if panel.Visible and tickN % 60 == 0 then rebuildList() end
	end
	if RunService.Heartbeat then
		RunService.Heartbeat:Connect(onTick)
	else
		task.spawn(function() while true do task.wait(0.1); onTick() end end)
	end
	print("[WorkerE] UI overlay ready: objective/dialogue/card/panel/rail/trail/minimap")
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
