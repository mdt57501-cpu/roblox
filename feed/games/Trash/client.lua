--!nonstrict
--[[
	Trash Cleanup Simulator -- CLIENT (LocalScript, StarterPlayerScripts)
	Verb: GRABBER AIM. Click DIRECTLY on trash with the mouse (raycast
	through the mouse position, generous radius, hover highlight) to
	claw-grab it, carry it in the claw (heavy junk drags), click the
	correct sorting bin to deposit. Wrong bin = clang + accuracy loss.
	No GRAB button. Tap works the same on mobile (tap the item/bin).
	Hold E at kiosk/exit signs; Shift sprints; DROP/RETURN are
	buttons. Scanner upgrade reveals hidden trash + bin hint.
	Round 5: driveable crew truck in the yard (hold E at cab, WASD +
	mobile pedals, EXIT button) and co-op crew invite/accept + item
	event sync (server flag OFF by default; buttons hide when off).
	Round 6: passenger seat HUD (ride shotgun, EXIT only, no pedals),
	prestige button + contracts line.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local player = Players.LocalPlayer
local remotes = (function() -- STATE-SAFETY v1: prefer the complete Remotes folder
	-- Duplicate folders (stale place / script re-run) made
	-- WaitForChild bind the wrong one and state never arrived.
	-- Poll briefly for the folder holding every required remote;
	-- fall back to the most complete one seen.
	local required = { "GrabAttempt", "DepositAttempt", "DropCarried", "TakeJob", "FinishJob", "LeaveJob", "BuyUpgrade", "PullCompactor", "Ping", "StateUpdate", "Toast", "GrabFX", "OpenPanel", "SetSoundPrefs", "DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "CoopLeave", "CoopItemBatch", "PrestigeRequest" }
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
for _, name in ipairs({ "GrabAttempt", "DepositAttempt", "DropCarried", "TakeJob", "FinishJob",
	"LeaveJob", "BuyUpgrade", "PullCompactor", "Ping", "StateUpdate", "Toast", "GrabFX", "OpenPanel", "SetSoundPrefs",
	"DriveInput", "CoopInvite", "CoopRespond", "CoopCancel", "CoopLeave",
	"CoopItemBatch", "PrestigeRequest" }) do
	R[name] = remotes:WaitForChild(name)
end
local state = nil
local panelSig = nil -- PW lesson: open-panel rebuild signature
local CAT_COLORS = {
	recycle = Color3.fromRGB(46, 110, 160), trash = Color3.fromRGB(84, 88, 92),
	compost = Color3.fromRGB(74, 122, 62), hazard = Color3.fromRGB(176, 92, 40),
}
-- Round 8: letter + shape + name everywhere a category appears, so
-- no HUD surface is color-only (matches the 3D bin shape badges).
local CAT_TAG = {
	recycle = "R-triangle RECYCLE", trash = "T-square TRASH",
	compost = "C-leaf COMPOST", hazard = "!-diamond HAZARD",
}
local function catTag(cat) return CAT_TAG[cat] or string.upper(tostring(cat)) end
---------------------------------------------------------------- UI HELPERS
local gui = Instance.new("ScreenGui"); gui.Name = "TrashCleanupGui"
gui.ResetOnSpawn = false; gui.IgnoreGuiInset = false; gui.Parent = player:WaitForChild("PlayerGui") -- spawn-fix
local root = Instance.new("Frame"); root.Name = "Root"; root.Size = UDim2.new(1, 0, 1, 0); root.BackgroundTransparency = 1; root.BorderSizePixel = 0; root.Parent = gui -- uiscale-fix
local uiScale = Instance.new("UIScale"); uiScale.Parent = root
gui = root
local textScale, reducedFx, highContrast = 1, false, false -- accessibility settings (persisted server-side)
local reducedMotion, promptDisplay = false, "both" -- round 8 (persisted)
local weatherOn = false -- round 8 drizzle flag from state
local helpLblRef = nil
local function fitScale()
	local cam = Workspace.CurrentCamera
	if cam then
		-- mobile: scale down to 0.45 on narrow phones so panels/buttons fit;
		-- text-size setting multiplies back up for readability.
		uiScale.Scale = math.clamp(math.min(cam.ViewportSize.X / 980, cam.ViewportSize.Y / 680), 0.45, 1) * textScale
		root.Size = UDim2.fromScale(1 / uiScale.Scale, 1 / uiScale.Scale) -- uiscale-fix
		root.Position = UDim2.fromOffset(0, math.max(0, 62 - 64 * uiScale.Scale))
		if helpLblRef then helpLblRef.Visible = cam.ViewportSize.X >= 700 end
	end
end
fitScale()
local function frame(parent, w, h, x, y, color, transp, anchor)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromOffset(w, h); f.Position = UDim2.new(0, x, 0, y)
	f.AnchorPoint = anchor or Vector2.new(0, 0)
	f.BackgroundColor3 = color; f.BackgroundTransparency = transp or 0
	f.BorderSizePixel = 0; f.Parent = parent
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = f
	return f
end
local function glossify(obj, _unused)
	-- SPARKLE GLOSS, unique per button/panel (no uniform overlay/stripe):
	-- a clean-sparkle diamond + dot seeded by label/name; inset shapes
	-- only, nothing square past a pill/circle edge.
	pcall(function()
		obj.ClipsDescendants = true; obj.BorderSizePixel = 0
		local key = (obj:IsA("TextButton") and obj.Text or obj.Name or "") .. tostring(obj.Size)
		local seed = 29
		for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
		local SPARK = { Color3.fromRGB(190, 255, 220), Color3.fromRGB(255, 255, 255),
			Color3.fromRGB(255, 240, 160), Color3.fromRGB(160, 240, 255) }
		local dia = Instance.new("Frame"); dia.Name = "CleanSparkle"
		local ds = 10 + seed % 7
		dia.Size = UDim2.fromOffset(ds, ds)
		dia.Position = UDim2.new(0.05 + (seed % 22) / 100, 0, 0, 4 + seed % 5)
		dia.Rotation = 38 + seed % 15
		dia.BackgroundColor3 = SPARK[seed % #SPARK + 1]
		dia.BackgroundTransparency = 0.38; dia.BorderSizePixel = 0; dia.Active = false
		dia.ZIndex = (obj.ZIndex or 1) + 1; dia.Parent = obj
		local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(0, 3); dc.Parent = dia
		for i = 1, 2 do
			local k = seed + i * 157
			local dot = Instance.new("Frame"); dot.Name = "SparkleDot" .. i
			dot.Size = UDim2.fromOffset(5 + k % 7, 5 + k % 7)
			dot.Position = UDim2.new(0.55 + (k % 36) / 100, 0, 0, 3 + k % 9)
			dot.BackgroundColor3 = SPARK[k % #SPARK + 1]
			dot.BackgroundTransparency = 0.42 + (k % 3) * 0.1
			dot.BorderSizePixel = 0; dot.Active = false
			dot.ZIndex = (obj.ZIndex or 1) + 1; dot.Parent = obj
			local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0.5, 0); cc.Parent = dot
		end
	end)
	return obj
end

local function label(parent, text, w, h, x, y, size, color, align, anchor)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromOffset(w, h); l.Position = UDim2.new(0, x, 0, y)
	l.AnchorPoint = anchor or Vector2.new(0, 0)
	l.BackgroundTransparency = 1; l.BorderSizePixel = 0; l.TextWrapped = true -- TASK-C: no clipping
	l.Text = text; l.TextSize = size or 16
	l.Font = Enum.Font.GothamBlack; l.TextColor3 = color or Color3.fromRGB(245, 245, 240)
	l.TextStrokeColor3 = Color3.fromRGB(28, 34, 32); l.TextStrokeTransparency = 0.45
	l.TextXAlignment = align or Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.Parent = parent
	return l
end
-- detailed drawn icons (shaded, outlined): coin stack / can / bin
local function drawIcon(parent, kind, x, y, size)
	local box = Instance.new("Frame")
	box.Size = UDim2.fromOffset(size, size); box.Position = UDim2.fromOffset(x, y)
	box.BackgroundTransparency = 1; box.BorderSizePixel = 0; box.Parent = parent
	local INKC = Color3.fromRGB(28, 34, 32)
	local function sh(sx, sy, px, py, col, r)
		local f = Instance.new("Frame")
		f.Size = UDim2.new(sx, 0, sy, 0); f.Position = UDim2.new(px, 0, py, 0)
		f.BackgroundColor3 = col; f.BorderSizePixel = 0; f.Parent = box
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r or 6); c.Parent = f
		local st = Instance.new("UIStroke"); st.Color = INKC; st.Thickness = 1.6; st.Parent = f
		return f
	end
	if kind == "coins" then
		for i = 0, 2 do
			sh(0.80, 0.30, 0.10, 0.58 - i * 0.19, Color3.fromRGB(214,150,32), 99)
			sh(0.80, 0.24, 0.10, 0.52 - i * 0.19, Color3.fromRGB(255,205,64), 99)
			sh(0.58, 0.14, 0.21, 0.56 - i * 0.19, Color3.fromRGB(255,232,140), 99)
		end
		local t = label(box, "$", size * 0.8, size * 0.55, size * 0.1, -size * 0.04, 18,
			Color3.fromRGB(160,100,20), Enum.TextXAlignment.Center)
		sh(0.16, 0.10, 0.26, 0.14, Color3.fromRGB(255,255,255), 99)
	elseif kind == "can" then
		sh(0.62, 0.86, 0.19, 0.10, Color3.fromRGB(150,158,166), 10) -- shaded body
		sh(0.62, 0.80, 0.19, 0.06, Color3.fromRGB(196,204,212), 10)
		sh(0.62, 0.16, 0.19, 0.06, Color3.fromRGB(226,232,238), 8) -- rim
		sh(0.62, 0.34, 0.19, 0.36, Color3.fromRGB(52,170,96), 4) -- label band
		sh(0.40, 0.14, 0.30, 0.46, Color3.fromRGB(255,244,214), 6)
		sh(0.14, 0.62, 0.27, 0.16, Color3.fromRGB(255,255,255), 99) -- gloss column
	elseif kind == "bin" then
		sh(0.78, 0.16, 0.11, 0.08, Color3.fromRGB(40,140,84), 6) -- lid
		sh(0.16, 0.12, 0.42, 0.0, Color3.fromRGB(28,110,66), 6) -- handle
		sh(0.68, 0.72, 0.16, 0.26, Color3.fromRGB(52,170,96), 8)
		for i = 0, 2 do sh(0.10, 0.56, 0.28 + i * 0.20, 0.34, Color3.fromRGB(36,128,74), 5) end
		sh(0.14, 0.50, 0.22, 0.32, Color3.fromRGB(255,255,255), 99)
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
	local BIN = Color3.fromRGB(70, 175, 105)
	local BAG = Color3.fromRGB(55, 60, 70)
	if has("TAKE") or has("JOBS") or has("RESUME") then
		-- route bin filling the left end, bag peeking over the rim
		sh(10, 16, 32, 34, BIN, 0.03, 0, 6)
		sh(7, 11, 38, 9, Color3.fromRGB(50, 140, 85), 0.03, 0, 4)
		sh(16, 2, 20, 13, BAG, 0.05, -6)
		sh(17, 24, 5, 18, Color3.fromRGB(255, 255, 255), 0.35, 0, 2)
		sh(29, 24, 5, 18, Color3.fromRGB(255, 255, 255), 0.35, 0, 2)
		pad(56); b.Font = Enum.Font.FredokaOne; b.Rotation = -1
	elseif has("SHOP") or has("GEAR") or has("BUY") then
		-- gear + spray can
		for i = 0, 5 do sh(16, 10, 10, 30, Color3.fromRGB(210, 215, 225), 0.12, i * 30, 3) end
		sh(13, 13, 24, 24, Color3.fromRGB(240, 243, 248), 0.06)
		sh(21, 21, 8, 8, Color3.fromRGB(90, 95, 110), 0.08)
		pad(50); b.Font = Enum.Font.Bangers; b.Rotation = 1
	elseif has("FINISH") then
		-- compactor hazard stripes along the bottom
		for i = 0, 6 do shb(4 + i * 20, 2, 12, 13, i % 2 == 0 and Color3.fromRGB(255, 200, 50) or BAG, 0.12, 24, 3) end
		b.Font = Enum.Font.LuckiestGuy
	elseif has("LEAVE") then
		-- depot door at the right end, arrow heading out
		shr(8, 4, 28, 42, Color3.fromRGB(240, 245, 240), 0.05, 0, 5)
		shr(13, 9, 18, 16, Color3.fromRGB(190, 230, 245), 0.15, 0, 4)
		shr(24, 27, 16, 7, Color3.fromRGB(255, 200, 50), 0.05)
		shr(8, 23, 12, 12, Color3.fromRGB(255, 200, 50), 0.05, 45, 3)
		b.Font = Enum.Font.GothamBold
	elseif has("RETURN") or has("HUB") or has("EXIT") then
		-- crew truck silhouette along the bottom-right
		shb(52, 12, 58, 24, Color3.fromRGB(240, 245, 240), 0.08, 0, 5)
		shb(110, 6, 30, 30, Color3.fromRGB(90, 180, 120), 0.06, 0, 7)
		shb(116, 22, 18, 12, Color3.fromRGB(190, 230, 245), 0.15, 0, 4)
		shb(62, 1, 15, 15, BAG, 0.03); shb(118, 1, 15, 15, BAG, 0.03)
		b.Font = Enum.Font.GothamBold
	elseif has("DROP") then
		-- falling trash bag with motion lines
		sh(12, 20, 26, 26, BAG, 0.04, 8)
		sh(20, 13, 10, 10, Color3.fromRGB(80, 86, 98), 0.06)
		sh(8, 2, 5, 16, Color3.fromRGB(255, 255, 255), 0.45, 0, 2)
		sh(34, 0, 5, 18, Color3.fromRGB(255, 255, 255), 0.5, 0, 2)
		pad(52); b.Font = Enum.Font.LuckiestGuy; b.Rotation = 1
	elseif has("WORKER") or has("HIRE") then
		-- hi-vis vest: two reflective bands + zip
		sh(14, 4, 13, 42, Color3.fromRGB(255, 220, 60), 0.1, 4, 4)
		sh(34, 4, 13, 42, Color3.fromRGB(255, 220, 60), 0.1, -4, 4)
		sh(28, 4, 5, 42, Color3.fromRGB(240, 245, 240), 0.15, 0, 2)
		pad(58); b.Font = Enum.Font.FredokaOne
	elseif has("CO-OP") or has("CREW") or has("INVITE") then
		-- two hard hats along the top
		sh(8, 8, 34, 18, Color3.fromRGB(255, 200, 50), 0.05, -4)
		sh(5, 22, 40, 7, Color3.fromRGB(240, 180, 40), 0.05, -4, 3)
		sh(52, 8, 34, 18, Color3.fromRGB(255, 140, 60), 0.05, 4)
		sh(49, 22, 40, 7, Color3.fromRGB(235, 120, 45), 0.05, 4, 3)
		b.Font = Enum.Font.FredokaOne
	elseif has("ROLE") or has("ASSIGN") then
		-- route clipboard
		sh(8, 5, 30, 40, Color3.fromRGB(250, 246, 230), 0.04, 3, 5)
		sh(16, 2, 14, 8, Color3.fromRGB(150, 155, 165), 0.04, 3, 3)
		for i = 0, 3 do sh(13, 15 + i * 7, 20 - i * 3, 3, Color3.fromRGB(90, 130, 100), 0.28, 3, 2) end
		pad(46); b.Font = Enum.Font.GothamBold
	elseif has("MAP") or has("TRAIL") then
		for i = 0, 5 do sh(8 + i * 15, 34 - i * 4, 8, 8, Color3.fromRGB(190, 255, 220), 0.2) end
		shr(8, 4, 18, 18, BIN, 0.03); shr(13, 9, 8, 8, Color3.fromRGB(255, 255, 255), 0.03)
		b.Font = Enum.Font.GothamBold
	elseif has("TALK") or has("NEXT") or has("SKIP") then
		shr(5, 5, 36, 25, Color3.fromRGB(245, 255, 248), 0.05)
		shr(13, 28, 12, 10, Color3.fromRGB(245, 255, 248), 0.05, 35, 3)
		shr(25, 14, 7, 7, BIN, 0.15); shr(14, 14, 7, 7, Color3.fromRGB(255, 200, 50), 0.12)
		b.Font = Enum.Font.FredokaOne; b.Rotation = 1
	elseif has("TROPH") or has("PRESTIGE") then
		-- golden can trophy
		shr(10, 10, 28, 32, Color3.fromRGB(255, 205, 60), 0.04, 0, 6)
		shr(7, 4, 34, 9, Color3.fromRGB(240, 180, 40), 0.04, 0, 4)
		shr(17, 18, 14, 14, Color3.fromRGB(255, 240, 180), 0.1, 45, 3)
		b.Font = Enum.Font.LuckiestGuy; b.Rotation = -1
	elseif has("SETTING") or has("SET") or has("ACCESS") then
		shr(7, 6, 34, 34, Color3.fromRGB(240, 245, 240), 0.06)
		shr(21, 10, 6, 16, BIN, 0.05, 35, 3)
		shr(20, 19, 8, 8, Color3.fromRGB(70, 80, 75), 0.05)
		b.Font = Enum.Font.GothamBold
	elseif has("HOW") then
		sh(7, 6, 32, 36, Color3.fromRGB(250, 248, 235), 0.04, -3, 5)
		sh(18, 10, 10, 18, BIN, 0.1, 0, 3)
		for i = 0, 2 do sh(11, 31 + i * 0, 22, 3, Color3.fromRGB(120, 130, 120), 0.3, -3, 2) end
		pad(48); b.Font = Enum.Font.FredokaOne
	elseif t == "X" or has("CLOSE") or has("DECLINE") or has("FIRE") or has("CANCEL") then
		-- caution-tape X
		sh(6, 16, 30, 9, Color3.fromRGB(255, 200, 50), 0.08, 42, 3)
		sh(6, 16, 30, 9, Color3.fromRGB(255, 200, 50), 0.08, -42, 3)
		b.Font = Enum.Font.LuckiestGuy
	elseif has("ACCEPT") or has("SELECT") then
		-- recycle triangle of three arcs + check
		sh(16, 4, 18, 9, Color3.fromRGB(140, 255, 180), 0.1, -18)
		sh(6, 20, 18, 9, Color3.fromRGB(140, 255, 180), 0.1, 55)
		sh(28, 22, 18, 9, Color3.fromRGB(140, 255, 180), 0.1, -55)
		pad(56); b.Font = Enum.Font.FredokaOne
	elseif has("GOAL") then
		shr(6, 4, 36, 36, Color3.fromRGB(245, 255, 248), 0.08)
		shr(12, 10, 24, 24, BIN, 0.08); shr(19, 17, 10, 10, Color3.fromRGB(255, 255, 255), 0.04)
		b.Font = Enum.Font.FredokaOne
	else
		local seed = 7
		for i = 1, #t do seed = (seed * 31 + string.byte(t, i)) % 997 end
		for i = 1, 3 do
			local k = seed + i * 157
			local d = sh(8 + (k % 80), 5 + k % 9, 10, 10, Color3.fromRGB(190, 255, 220), 0.35, 45, 3)
			d.Name = "BespokeArt"
		end
	end
end
local function button(parent, text, w, h, x, y, color, anchor) -- workb chunky
	local seed = 31
	for i = 1, #(text or "") do seed = (seed * 31 + string.byte(text, i)) % 997 end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(w, h); b.Position = UDim2.new(0, x, 0, y)
	b.AnchorPoint = anchor or Vector2.new(0, 0)
	b.BackgroundColor3 = color; b.BorderSizePixel = 0
	b.Text = text; b.TextSize = 17; b.Font = Enum.Font.GothamBlack
	b.TextColor3 = Color3.fromRGB(250, 250, 246); b.AutoButtonColor = true
	b.TextStrokeColor3 = Color3.fromRGB(28, 34, 32); b.TextStrokeTransparency = 0.18
	b.Parent = parent
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 14); corner.Parent = b
	local stroke = Instance.new("UIStroke"); stroke.Thickness = 2.5 + (seed % 3) * 0.5
	stroke.Color = Color3.fromRGB(28, 34, 32); stroke.Transparency = 0; stroke.Parent = b
	buttonArt(b, text)
	pcall(function() -- outlined gradient button
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(math.min(color.R*1.35+0.08,1), math.min(color.G*1.35+0.08,1), math.min(color.B*1.35+0.08,1))),
			ColorSequenceKeypoint.new(1, Color3.new(color.R*0.72, color.G*0.72, color.B*0.72)) })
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
---------------------------------------------------------------- SOUND HOOKS
-- Central sound config. Every id is EMPTY on purpose: no external
-- assets ship with this place. Matthew/Bobby: paste a full sound
-- asset string into id to enable that hook; empty = silent no-op.
-- Volume + mute persist server-side (SetSoundPrefs -> DataStore).
local SOUND_CONFIG = {
	verb = { -- core grabber/sort actions
		grab = { id = "", vol = 0.7 }, sort = { id = "", vol = 0.85 },
		reject = { id = "", vol = 0.9 }, heavy = { id = "", vol = 0.8 },
		crush = { id = "", vol = 1.0 },
	},
	ui = { click = { id = "", vol = 0.5 }, panel = { id = "", vol = 0.5 } },
	ambient = { hub = { id = "", vol = 0.35, loop = true },
		site = { id = "", vol = 0.3, loop = true } },
	success = { finish = { id = "", vol = 1.0 }, streak = { id = "", vol = 0.8 } },
}
local soundVol, soundMuted = 0.8, false
local liveSounds, ambientSound, ambientKind = 0, nil, nil
local function playSound(cat, name)
	local cfg = SOUND_CONFIG[cat] and SOUND_CONFIG[cat][name]
	if not cfg or cfg.id == "" or soundMuted or soundVol <= 0 then return false end
	if liveSounds >= 6 then return false end -- perf cap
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
local INK = Color3.fromRGB(28, 34, 32)
local PANEL = Color3.fromRGB(36, 46, 42)
local GREEN = Color3.fromRGB(62, 124, 92)
local AMBER = Color3.fromRGB(158, 108, 36) -- round 7: white text 4.54:1 (was 2.75)
-- top bar
local topBar = frame(gui, 560, 52, 0, 64, Color3.fromRGB(22, 150, 92), 0, Vector2.new(0.5, 0))
topBar.Position = UDim2.new(0.5, 0, 0, 64) -- workb: vibrant currency pill bar
pcall(function()
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromRGB(64, 210, 130)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(18, 130, 84)) })
	g.Rotation = 90; g.Parent = topBar
	local s = Instance.new("UIStroke"); s.Thickness = 3
	s.Color = Color3.fromRGB(255, 252, 240); s.Parent = topBar
end)
local coinPill = frame(topBar, 176, 38, 218, 7, Color3.fromRGB(14, 84, 54), 0.15)
pcall(function() local st = Instance.new("UIStroke"); st.Thickness = 2.5
	st.Color = Color3.fromRGB(28, 34, 32); st.Parent = coinPill end)
glossify(topBar, 0.88); glossify(coinPill)
drawIcon(coinPill, "coins", 2, 2, 34)
drawIcon(coinPill, "can", 140, 2, 34)
local titleLbl = label(topBar, "CITY CLEANUP", 210, 52, 16, 0, 21, Color3.fromRGB(240, 220, 170))
local coinsLbl = label(topBar, "Coins 0", 138, 52, 254, 0, 18)
local levelLbl = label(topBar, "Lv 1", 80, 52, 400, 0, 18)
local xpBack = frame(topBar, 92, 12, 452, 20, INK, 0.2)
local xpFill = frame(xpBack, 0, 12, 0, 0, AMBER, 0)
-- job HUD (left)
local jobHud = frame(gui, 300, 196, 14, 130, PANEL, 0.1)
glossify(jobHud, 0.92)
local jobTitle = label(jobHud, "At the depot", 272, 30, 14, 6, 19, Color3.fromRGB(240, 220, 170))
local jobPct = label(jobHud, "Pick a route in TAKE A JOB", 272, 42, 14, 34, 15) -- Crew D: button is TAKE A JOB, no JOBS tab exists
jobPct.Name = "Objective" -- workb: tutorial card mirrors this
jobPct.TextWrapped = true; jobPct.TextYAlignment = Enum.TextYAlignment.Top
local pctBack = frame(jobHud, 272, 16, 14, 82, INK, 0.2)
local pctFill = frame(pctBack, 0, 16, 0, 0, GREEN, 0)
local jobCounts = label(jobHud, "", 272, 48, 14, 106, 14)
jobCounts.TextYAlignment = Enum.TextYAlignment.Top
local jobAcc = label(jobHud, "", 272, 26, 14, 152, 14, Color3.fromRGB(210, 224, 200))
-- carried card (bottom centre)
local carriedCard = frame(gui, 430, 64, 0, -96, PANEL, 0.06, Vector2.new(0.5, 1))
carriedCard.Position = UDim2.new(0.5, 0, 1, -96)
glossify(carriedCard, 0.92)
pcall(function() local st = Instance.new("UIStroke"); st.Thickness = 2.5
	st.Color = Color3.fromRGB(255, 252, 240); st.Parent = carriedCard end) -- workb chunky outline
local carriedLbl = label(carriedCard, "Click directly on trash with your mouse to grab it", 402, 64, 14, 0, 16, nil, Enum.TextXAlignment.Center)
carriedLbl.TextWrapped = true
-- mouse ring: follows the MOUSE (not screen centre), turns green over trash
local cross = frame(gui, 6, 6, 0, 0, Color3.fromRGB(250, 250, 246), 0.1, Vector2.new(0.5, 0.5))
local crossRing = frame(gui, 34, 34, 0, 0, Color3.fromRGB(250, 250, 246), 0.8, Vector2.new(0.5, 0.5))
local ringPulseUntil = 0
local hoverLbl = label(gui, "", 420, 30, 0, 26, 17, Color3.fromRGB(255, 240, 200), Enum.TextXAlignment.Center, Vector2.new(0.5, 0.5))
-- toast
local toastLbl = label(gui, "", 480, 40, 0, 214, 17, Color3.fromRGB(255, 244, 214), Enum.TextXAlignment.Center, Vector2.new(0.5, 0))
toastLbl.Position = UDim2.new(0.5, 0, 0, 214)
toastLbl.TextWrapped = true
toastLbl.BackgroundColor3 = PANEL; toastLbl.BackgroundTransparency = 0.12
toastLbl.Visible = false -- workb ROOT CAUSE: empty 700x40 dark bar at spawn
local toastUntil = 0
local toastQueue = {}
local function pushToast(msg)
	if toastLbl.Text == "" then toastLbl.Text = msg; toastLbl.Visible = true; toastUntil = os.clock() + 3.2
	elseif #toastQueue < 3 and toastQueue[#toastQueue] ~= msg then table.insert(toastQueue, msg) end
end
R.Toast.OnClientEvent:Connect(pushToast)
local function localToast(msg) pushToast(msg) end -- visible failure, never a silent click
-- floating feedback popup (sort/reject/crush) above carried card
local popupLbl = label(gui, "", 520, 44, 0, -168, 30, Color3.fromRGB(170, 240, 180), Enum.TextXAlignment.Center, Vector2.new(0.5, 1))
popupLbl.Position = UDim2.new(0.5, 0, 1, -168); popupLbl.TextStrokeTransparency = 0.35
local popupUntil = 0
local function popup(text, color, size) popupLbl.Text = text; popupLbl.TextColor3 = color; popupLbl.TextSize = (reducedFx or reducedMotion) and 22 or (size or 26); popupUntil = os.clock() + 1.5 end
-- side buttons
local jobsBtn = button(gui, "TAKE A JOB", 150, 52, -164, 130, GREEN, Vector2.new(1, 0))
jobsBtn.Position = UDim2.new(1, -14, 0, 238); jobsBtn.Name = "JobsBtn"; jobsBtn.Visible = true
local shopBtn = button(gui, "GEAR SHOP", 150, 52, -164, 190, AMBER, Vector2.new(1, 0))
shopBtn.Position = UDim2.new(1, -14, 0, 298)
local finishBtn = button(gui, "FINISH JOB", 150, 52, -164, 196, Color3.fromRGB(84, 116, 152), Vector2.new(1, 0))
finishBtn.Position = UDim2.new(1, -14, 0, 358); finishBtn.Visible = false -- workb: contextual, was visible at spawn
local leaveBtn = button(gui, "RETURN", 150, 52, -164, 256, Color3.fromRGB(120, 92, 84), Vector2.new(1, 0))
leaveBtn.Position = UDim2.new(1, -14, 0, 418); leaveBtn.Visible = false
local dropBtn = button(gui, "DROP IT", 150, 52, -164, 316, Color3.fromRGB(92, 92, 98), Vector2.new(1, 0))
dropBtn.Position = UDim2.new(1, -14, 0, 478); dropBtn.Visible = false
local settingsBtn = button(gui, "SETTINGS", 150, 52, -164, 376, Color3.fromRGB(84, 104, 92), Vector2.new(1, 0))
settingsBtn.Position = UDim2.new(1, -14, 0, 538)
-- Round 7 co-op UI (visible only when the server flag is on): CREW
-- button opens a roster panel - pick a named player, see why someone
-- cannot join, cancel an outgoing invite, leave the crew. Incoming
-- invites get an ACCEPT / DECLINE banner with a live countdown.
local trophyBtn = button(gui, "TROPHIES", 150, 52, -164, 436, Color3.fromRGB(138, 98, 32), Vector2.new(1, 0))
trophyBtn.Position = UDim2.new(1, -14, 0, 598)
local inviteBtn = button(gui, "CO-OP", 150, 52, -164, 496, Color3.fromRGB(62, 124, 92), Vector2.new(1, 0))
inviteBtn.Position = UDim2.new(1, -14, 0, 658)
inviteBtn.Visible = false
-- generated image icons over drawn art (drawn = fallback, see museIcon)
museIcon(coinPill, "UI_CoinStackIcon", UDim2.fromOffset(2, 1), 36, 36, 12, "UI_CoinIcon")
museIcon(jobsBtn, "UI_JobsClipboardIcon", UDim2.fromOffset(4, 3), 46, 46, 12)
museIcon(shopBtn, "UI_ShopAwningIcon", UDim2.fromOffset(4, 6), 40, 40, 12)
museIcon(settingsBtn, "UI_GearIcon", UDim2.fromOffset(104, 6), 40, 40, 12)
museIcon(trophyBtn, "UI_TrophyIcon", UDim2.fromOffset(104, 6), 40, 40, 12)
museIcon(finishBtn, "UI_FinishFlagIcon", UDim2.fromOffset(4, 6), 40, 40, 12)
museIcon(dropBtn, "UI_TrashBagIcon", UDim2.fromOffset(4, 6), 40, 40, 12)
museIcon(leaveBtn, "UI_HubHouseIcon", UDim2.fromOffset(4, 6), 40, 40, 12)
local crewPanel = frame(gui, 400, 470, 0, 0, PANEL, 0.04, Vector2.new(0.5, 0.5))
crewPanel.Name = "CrewPanel"
crewPanel.Position = UDim2.new(0.5, 0, 0.5, 0)
crewPanel.Visible = false
label(crewPanel, "CO-OP - invite a partner, pay splits equally", 330, 34, 16, 8, 19,
	Color3.fromRGB(240, 220, 170))
local crewClose = button(crewPanel, "X", 48, 44, 340, 8, Color3.fromRGB(120, 92, 84))
crewClose.MouseButton1Click:Connect(function() playSound("ui", "click"); crewPanel.Visible = false end)
local crewMembersLbl = label(crewPanel, "", 368, 30, 16, 44, 15,
	Color3.fromRGB(190, 235, 200))
local crewHintLbl = label(crewPanel, "Invite a player at the depot:", 368, 26, 16, 74, 14,
	Color3.fromRGB(210, 224, 200))
local rosterRows = {}
for i = 1, 6 do
	local y = 102 + (i - 1) * 48
	local rowLbl = label(crewPanel, "", 252, 44, 16, y, 15)
	local rowBtn = button(crewPanel, "INVITE", 104, 44, 280, y, GREEN)
	rowBtn.TextSize = 15
	local row = { lbl = rowLbl, btn = rowBtn, name = nil }
	rowBtn.MouseButton1Click:Connect(function()
		if row.name then
			playSound("ui", "click")
			R.CoopInvite:FireServer(row.name)
		end
	end)
	rosterRows[i] = row
end
local outgoingLbl = label(crewPanel, "", 368, 28, 16, 392, 15,
	Color3.fromRGB(255, 224, 170), Enum.TextXAlignment.Center)
local cancelInviteBtn = button(crewPanel, "CANCEL INVITE", 176, 48, 16, 420,
	Color3.fromRGB(120, 92, 84))
cancelInviteBtn.TextSize = 15
cancelInviteBtn.MouseButton1Click:Connect(function()
	playSound("ui", "click"); R.CoopCancel:FireServer()
end)
local leaveCrewBtn = button(crewPanel, "LEAVE CREW", 176, 48, 208, 420,
	Color3.fromRGB(150, 74, 66))
leaveCrewBtn.TextSize = 15
leaveCrewBtn.MouseButton1Click:Connect(function()
	playSound("ui", "click"); crewPanel.Visible = false; R.CoopLeave:FireServer()
end)
local function closeOtherModals(exceptName) -- one-modal (PW lesson)
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then return end
	for _, d in ipairs(pg:GetDescendants()) do
		if d.Name ~= exceptName and (d.Name == "JobsPanel" or d.Name == "ShopPanel"
			or d.Name == "TrophyPanel" or d.Name == "CrewPanel" or d.Name == "SettingsPanel"
			or d.Name == "WorkBWorkerPanel" or d.Name == "WorkBDialogue"
			or d.Name == "DeepHowToCard" or d.Name == "DeepHowToBackdrop") then d.Visible = false end
	end
end
inviteBtn.MouseButton1Click:Connect(function()
	playSound("ui", "click")
	local open = not crewPanel.Visible; closeOtherModals("CrewPanel"); crewPanel.Visible = open
end)
-- incoming invite banner
local inviteBanner = frame(gui, 470, 118, 0, 150, PANEL, 0.03, Vector2.new(0.5, 0))
inviteBanner.Position = UDim2.new(0.5, 0, 0, 150)
inviteBanner.Visible = false
local inviteLbl = label(inviteBanner, "", 438, 44, 16, 6, 17,
	Color3.fromRGB(240, 220, 170), Enum.TextXAlignment.Center)
inviteLbl.TextWrapped = true
local acceptBtn = button(inviteBanner, "ACCEPT", 205, 52, 16, 56, GREEN)
acceptBtn.MouseButton1Click:Connect(function()
	playSound("ui", "click"); inviteBanner.Visible = false; R.CoopRespond:FireServer(true)
end)
local declineBtn = button(inviteBanner, "DECLINE", 205, 52, 249, 56,
	Color3.fromRGB(150, 74, 66))
declineBtn.MouseButton1Click:Connect(function()
	playSound("ui", "click"); inviteBanner.Visible = false; R.CoopRespond:FireServer(false)
end)
local inviteDeadline, inviteFromName, inviteJobTitle = 0, nil, nil
RunService.RenderStepped:Connect(function()
	if not inviteBanner.Visible then return end
	local left = math.ceil(inviteDeadline - os.clock())
	if left <= 0 then
		inviteBanner.Visible = false
		return
	end
	inviteLbl.Text = string.format("%s invites you to crew %s - pay splits equally (%ds)",
		inviteFromName or "?", inviteJobTitle or "a route", left)
end)
local crewLbl = label(gui, "", 560, 26, 0, 112, 15, Color3.fromRGB(190, 235, 200), Enum.TextXAlignment.Center, Vector2.new(0.5, 0))
crewLbl.Position = UDim2.new(0.5, 0, 0, 112)
-- Round 6 progression: contracts line + prestige button (two-tap
-- confirm so a stray click never resets your level).
local progLbl = label(gui, "", 760, 26, 0, 138, 14, Color3.fromRGB(255, 224, 170), Enum.TextXAlignment.Center)
progLbl.Position = UDim2.new(0.5, 0, 0, 138)
local prestigeBtn = button(gui, "PRESTIGE", 150, 52, -164, 496, Color3.fromRGB(138, 98, 32), Vector2.new(1, 0))
prestigeBtn.Position = UDim2.new(1, -14, 0, 604)
prestigeBtn.Visible = false
local prestigeArmedUntil = 0
prestigeBtn.MouseButton1Click:Connect(function()
	playSound("ui", "click")
	if os.clock() < prestigeArmedUntil then
		prestigeArmedUntil = 0
		prestigeBtn.Text = "PRESTIGE"
		R.PrestigeRequest:FireServer("confirm")
	else
		prestigeArmedUntil = os.clock() + 6
		prestigeBtn.Text = "CONFIRM? Lv->1"
		R.PrestigeRequest:FireServer("ask")
	end
end)
---------------------------------------------------------------- DRIVE HUD (permanently OFF)
-- Bobby Jan 1 2027: the crew truck is parked decoration only. The
-- drive HUD/pedals below are hard-gated off and DriveInput is never
-- fired, whatever state arrives.
local VEHICLES_DRIVEABLE = false
local driveHud = frame(gui, 300, 92, 0, -196, PANEL, 0.08, Vector2.new(0.5, 1))
driveHud.Position = UDim2.new(0.5, 0, 1, -196)
driveHud.Visible = false
local driveTitle = label(driveHud, "CREW TRUCK - PARKED", 272, 28, 14, 4, 17, Color3.fromRGB(240, 220, 170), Enum.TextXAlignment.Center)
local driveSpeed = label(driveHud, "PARKED", 272, 34, 14, 30, 26, nil, Enum.TextXAlignment.Center)
label(driveHud, "Parked decoration - walk your route", 272, 24, 14, 64, 13,
	Color3.fromRGB(205, 218, 205), Enum.TextXAlignment.Center)
local exitBtn = button(gui, "PARKED", 150, 56, 0, -104, Color3.fromRGB(150, 74, 66), Vector2.new(0.5, 1))
exitBtn.Position = UDim2.new(0.5, 0, 1, -104)
exitBtn.Visible = false
exitBtn.MouseButton1Click:Connect(function() R.DriveInput:FireServer(0, 0, "exit", false) end)
local driveTouch = { gas = false, brakeRev = false, left = false, right = false }
local pedalBtns = {}
local function pedal(text, x, y, key, anchor)
	local b = button(gui, text, 92, 92, x, y, Color3.fromRGB(52, 66, 60), anchor)
	b.Visible = false -- parked decoration: pedals permanently off
	b.Position = UDim2.new(anchor.X, x, 1, y)
	b.Visible = false
	b.MouseButton1Down:Connect(function() driveTouch[key] = true end)
	b.MouseButton1Up:Connect(function() driveTouch[key] = false end)
	table.insert(pedalBtns, b)
	return b
end
pedal("<", 18, -118, "left", Vector2.new(0, 1))
pedal(">", 124, -118, "right", Vector2.new(0, 1))
pedal("PARKED", -18, -222, "gas", Vector2.new(1, 1))
pedal("PARKED", -124, -118, "brakeRev", Vector2.new(1, 1))
local function isDriving()
	return VEHICLES_DRIVEABLE and state and state.vehicle
		and state.vehicle.driving == true or false
end
local function isRiding()
	return VEHICLES_DRIVEABLE and state and state.vehicle
		and state.vehicle.passenger == true or false
end
local driveAcc, lastDriveKey = 0, ""
RunService.RenderStepped:Connect(function(dt)
	local driving = isDriving()
	local riding = isRiding()
	driveHud.Visible = (driving or riding) and true or false
	exitBtn.Visible = (driving or riding) and true or false
	exitBtn.Text = "PARKED"
	for _, b in ipairs(pedalBtns) do b.Visible = driving and true or false end
	if riding and not driving then
		driveTitle.Text = "CREW TRUCK - PARKED"
		driveSpeed.Text = string.format("%d mph",
			math.floor((state.vehicle.speed or 0) * 0.68 + 0.5))
		return
	end
	if not driving then
		driveTouch.gas, driveTouch.brakeRev = false, false
		driveTouch.left, driveTouch.right = false, false
		lastDriveKey = ""
		return
	end
	driveTitle.Text = string.upper(state.vehicle.label or "CREW TRUCK")
	driveSpeed.Text = string.format("%d mph",
		math.floor((state.vehicle.speed or 0) * 0.68 + 0.5))
	local function keyDown(...)
		for _, k in ipairs({ ... }) do
			local ok, down = pcall(function() return UserInputService:IsKeyDown(k) end)
			if ok and down then return true end
		end
		return false
	end
	local throttle, steer, brake = 0, 0, false
	if keyDown(Enum.KeyCode.W, Enum.KeyCode.Up) or driveTouch.gas then throttle += 1 end
	if keyDown(Enum.KeyCode.S, Enum.KeyCode.Down) or driveTouch.brakeRev then throttle -= 1 end
	if keyDown(Enum.KeyCode.D, Enum.KeyCode.Right) or driveTouch.right then steer += 1 end
	if keyDown(Enum.KeyCode.A, Enum.KeyCode.Left) or driveTouch.left then steer -= 1 end
	brake = keyDown(Enum.KeyCode.Space)
	driveAcc += dt or 0.016
	local key = throttle .. "," .. steer .. "," .. tostring(brake)
	if key ~= lastDriveKey or driveAcc >= 0.15 then
		lastDriveKey = key
		driveAcc = 0
		R.DriveInput:FireServer(throttle, steer, "", brake)
	end
end)
pcall(function()
	UserInputService.WindowFocusReleased:Connect(function()
		driveTouch.gas, driveTouch.brakeRev = false, false
		driveTouch.left, driveTouch.right = false, false
		if isDriving() then R.DriveInput:FireServer(0, 0, "", false) end
	end)
end)
---------------------------------------------------------------- CO-OP SYNC
-- Item-event batches from the server (claimed/sorted/rejected/...).
-- Validated + deduped by sequence; snapshot+log on late join rebuilds
-- the collected set so this client converges with the crew lead.
local coopLastSeq = 0
local coopCollected = {}
local coopPopupAt = 0
local COOP_KINDS = { claimed = true, sorted = true, rejected = true,
	dropped = true, finale = true, finaleReady = true, crush = true,
	joined = true, left = true }
local function coopApplyEvent(ev)
	if type(ev) ~= "table" then return end
	local seq, kind, index = ev[1], ev[2], ev[3]
	if type(seq) ~= "number" or seq ~= seq or seq <= coopLastSeq then return end
	if seq > coopLastSeq + 5000 then return end -- forged far-future seq
	if type(kind) ~= "string" or not COOP_KINDS[kind] then return end
	if type(index) ~= "number" or index ~= index or index < 0 or index > 20000 then return end
	if ev[6] ~= nil and (type(ev[6]) ~= "number" or ev[6] ~= ev[6]) then return end
	if ev[8] ~= nil and (type(ev[8]) ~= "number" or ev[8] ~= ev[8]) then return end
	coopLastSeq = seq
	if kind == "sorted" then coopCollected[index] = true end
	local who = type(ev[5]) == "string" and ev[5] or ""
	if who ~= "" and who ~= player.Name and os.clock() - coopPopupAt > 2.5 then
		coopPopupAt = os.clock()
		if kind == "sorted" then popup(who .. " sorted one!", Color3.fromRGB(170, 240, 180), 24)
		elseif kind == "claimed" then popup(who .. " grabbed one", Color3.fromRGB(220, 230, 200), 22)
		elseif kind == "finale" then popup(who .. " loaded the hopper!", Color3.fromRGB(255, 214, 150), 24)
		elseif kind == "crush" then popup(who .. " CRUSHED it!", Color3.fromRGB(255, 220, 140), 28) end
	end
end
R.CoopItemBatch.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" then return end
	if payload.snapshot then -- late-join checkpoint + log replay
		coopCollected = {}
		local snap = payload.snapshot
		if type(snap) == "table" and type(snap.collected) == "table" then
			for _, idx in ipairs(snap.collected) do
				if type(idx) == "number" and idx >= 1 and idx <= 20000 then
					coopCollected[idx] = true
				end
			end
		end
		coopLastSeq = type(payload.snapshotSeq) == "number" and payload.snapshotSeq or 0
		if type(payload.log) == "table" then
			for i, ev in ipairs(payload.log) do
				if i > 700 then break end
				coopApplyEvent(ev)
			end
		end
		return
	end
	for i, ev in ipairs(payload) do
		if i > 64 then break end -- oversized/garbage batch cap
		coopApplyEvent(ev)
	end
end)
local settingsPanel = frame(gui, 380, 558, 0, 0, PANEL, 0.03, Vector2.new(0.5, 0.5))
settingsPanel.Name = "SettingsPanel"
settingsPanel.Position = UDim2.new(0.5, 0, 0.5, 0)
settingsPanel.Visible = false
for i = 0, 9 do frame(settingsPanel, 38, 18, i * 38, 0,
	i % 2 == 0 and Color3.fromRGB(22, 170, 100) or Color3.fromRGB(255, 240, 214), 0) end -- workb awning
label(settingsPanel, "SETTINGS (saved)", 300, 40, 20, 24, 21, Color3.fromRGB(240, 220, 170))
local settingsClose = button(settingsPanel, "X", 46, 42, 322, 10, Color3.fromRGB(150, 74, 66))
settingsClose.MouseButton1Click:Connect(function() settingsPanel.Visible = false end)
local setRows = {}
local function settingsRow(key, y)
	local b = button(settingsPanel, key, 340, 52, 20, y, Color3.fromRGB(84, 104, 92))
	setRows[key] = b
	return b
end
local muteBtn = settingsRow("sound", 60)
local volBtn = settingsRow("vol", 122)
local textBtn = settingsRow("text", 184)
local fxBtn = settingsRow("fx", 246)
local contrastBtn = settingsRow("contrast", 308)
local detailBtn = settingsRow("detail", 370)
local motionBtn = settingsRow("motion", 432)
local promptBtn = settingsRow("prompt", 494)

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
	motionBtn.Text = reducedMotion and "REDUCED MOTION: ON" or "REDUCED MOTION: OFF"
	promptBtn.Text = "PROMPT LABELS: " .. (promptDisplay == "key" and "HOLD E"
		or promptDisplay == "tap" and "TAP + HOLD" or "E / TAP")
end
local function refreshHelp()
	if not helpLblRef then return end
	local promptText = promptDisplay == "key" and "Hold E at signs (truck is parked decoration)"
		or promptDisplay == "tap" and "Tap + hold signs (truck is parked decoration)"
		or "Hold E (or tap + hold) at signs (truck is parked decoration)"
	helpLblRef.Text = "Left-click trash = grab  |  Left-click bin = sort  |  "
		.. promptText .. "  |  Shift = sprint"
		.. "  |  Bins: R-triangle / T-square / C-leaf / !-diamond"
end
local function saveSettings()
	refreshSoundButtons(); fitScale()
	R.SetSoundPrefs:FireServer(soundVol, soundMuted, textScale, reducedFx, highContrast, detailLevel, reducedMotion, promptDisplay)
	refreshHelp()
end
local function applyContrast()
	local transp = highContrast and 0 or 0.08
	topBar.BackgroundTransparency = transp
	jobHud.BackgroundTransparency = highContrast and 0 or 0.1
	toastLbl.TextStrokeTransparency = highContrast and 0 or 0.35
	hoverLbl.TextStrokeTransparency = highContrast and 0 or 0.35
end
settingsBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	local open = not settingsPanel.Visible; closeOtherModals("SettingsPanel"); settingsPanel.Visible = open
	refreshSoundButtons()
end)
muteBtn.MouseButton1Click:Connect(function()
	soundMuted = not soundMuted
	if soundMuted and ambientSound then ambientSound:Stop() end
	if not soundMuted then ambientKind = nil; setAmbient(state and state.location == "site" and "site" or "hub") end
	saveSettings()
	localToast(soundMuted and "Sound muted (saved)." or "Sound on (saved).")
end)
volBtn.MouseButton1Click:Connect(function()
	soundVol = soundVol >= 0.99 and 0.25 or math.min(1, soundVol + 0.25)
	soundMuted = false
	playSound("ui", "click")
	saveSettings()
	localToast("Volume " .. math.floor(soundVol * 100 + 0.5) .. "% (saved).")
end)
textBtn.MouseButton1Click:Connect(function()
	-- round 8: 85% / 100% / 115% / 130% / 150% cycle
	local steps = { 0.85, 1, 1.15, 1.3, 1.5 }
	local nxt = steps[1]
	for i, v in ipairs(steps) do
		if textScale < v - 0.01 then nxt = v; break end
		if i == #steps then nxt = steps[1] end
	end
	textScale = nxt
	saveSettings()
	localToast("Text size " .. math.floor(textScale * 100 + 0.5) .. "% (saved).")
end)
fxBtn.MouseButton1Click:Connect(function()
	reducedFx = not reducedFx
	saveSettings()
	localToast(reducedFx and "Reduced FX on - no rings or big popups (saved)." or "Reduced FX off (saved).")
end)
contrastBtn.MouseButton1Click:Connect(function()
	highContrast = not highContrast
	applyContrast()
	saveSettings()
	localToast(highContrast and "High contrast on (saved)." or "High contrast off (saved).")
end)
detailBtn.MouseButton1Click:Connect(function()
	detailLevel = detailLevel == "medium" and "high" or detailLevel == "high" and "low" or "medium"
	decorIdx = 1 -- re-evaluate everything at the new distance
	saveSettings()
	localToast("Detail " .. detailLevel .. " (saved) - far small decor " ..
		(detailLevel == "high" and "always shown." or "hidden past " .. DETAIL_DIST[detailLevel] .. " studs."))
end)
motionBtn.MouseButton1Click:Connect(function()
	reducedMotion = not reducedMotion
	saveSettings()
	localToast(reducedMotion and "Reduced motion on - no ring pulses, calmer weather (saved)."
		or "Reduced motion off (saved).")
end)
promptBtn.MouseButton1Click:Connect(function()
	-- display preference only: keyboard hold stays E, touch stays
	-- tap+hold; this chooses which label the help line shows.
	promptDisplay = promptDisplay == "both" and "key"
		or promptDisplay == "key" and "tap" or "both"
	saveSettings()
	localToast("Prompt labels: " .. promptBtn.Text .. " (saved).")
end)
local markerLbl = label(gui, "", 520, 28, 0, 118, 16, Color3.fromRGB(255, 240, 200), Enum.TextXAlignment.Center, Vector2.new(0.5, 0))
markerLbl.Position = UDim2.new(0.5, 0, 0, 118)
local helpLbl = label(gui, "Left-click trash = grab  |  Left-click bin = sort  |  J jobs  B shop  H help  |  Hold E at signs  |  Shift = sprint", 860, 26, 14, -34, 14, Color3.fromRGB(230, 236, 228))
helpLbl.Position = UDim2.new(0, 14, 1, -34)
helpLblRef = helpLbl
---------------------------------------------------------------- PANELS
local function makePanel(title)
	local p = frame(gui, 640, 520, 0, 0, Color3.fromRGB(255, 246, 226), 0, Vector2.new(0.5, 0.5))
	p.Position = UDim2.new(0.5, 0, 0.5, 0)
	p.Visible = false
	-- workb: striped shop-awning header + white outline
	-- CrewA UI detail: stripe color derived from the panel's own
	-- title, so each panel header reads differently.
	local seed = 0
	for i = 1, #title do seed = (seed * 31 + string.byte(title, i)) % 997 end
	local awningCols = { Color3.fromRGB(22, 170, 100), Color3.fromRGB(240, 176, 32),
		Color3.fromRGB(0, 150, 190), Color3.fromRGB(226, 92, 52),
		Color3.fromRGB(130, 90, 200), Color3.fromRGB(64, 180, 90) }
	local awningC = awningCols[seed % #awningCols + 1]
	for i = 0, 15 do
		local strip = frame(p, 40, 20, i * 40, 0,
			i % 2 == 0 and awningC or Color3.fromRGB(255, 240, 214), 0)
		strip.ZIndex = 2
	end
	-- Detail round: sorting-category tab stripe along the panel foot
	-- (recycle/trash/compost/hazard with bin slots) -- Trash's own
	-- motif, not a shared gloss/icon template. Non-interactive.
	for i, col in ipairs({ Color3.fromRGB(40, 140, 230), Color3.fromRGB(96, 104, 112),
		Color3.fromRGB(46, 190, 96), Color3.fromRGB(255, 140, 40) }) do
		local tab = frame(p, 152, 14, 4 + (i - 1) * 158, 503, col, 0)
		tab.ZIndex = 2; tab.Active = false
		local slot = frame(p, 56, 4, 52 + (i - 1) * 158, 508,
			Color3.fromRGB(24, 32, 28), 0.25)
		slot.ZIndex = 3; slot.Active = false
	end
	pcall(function()
		local s = Instance.new("UIStroke"); s.Thickness = 3.5
		s.Color = Color3.fromRGB(255, 252, 240); s.Parent = p
	end)
	label(p, title, 520, 44, 22, 26, 24, Color3.fromRGB(20, 110, 70))
	local close = button(p, "X", 46, 42, 578, 28, Color3.fromRGB(226, 56, 44))
	close.MouseButton1Click:Connect(function() p.Visible = false end)
	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.fromOffset(596, 424); scroll.Position = UDim2.fromOffset(22, 80)
	scroll.BackgroundTransparency = 1; scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromOffset(596, 900); scroll.ScrollBarThickness = 6
	scroll.Parent = p
	return p, scroll
end
local jobsPanel, jobsScroll = makePanel("TAKE A JOB - pick a route")
local shopPanel, shopScroll = makePanel("GEAR SHOP - depot kiosk")
local trophyPanel, trophyScroll = makePanel("TROPHY HALL - achievements + collections")
jobsPanel.Name = "JobsPanel"; shopPanel.Name = "ShopPanel"; trophyPanel.Name = "TrophyPanel"
local function clearScroll(scroll)
	for _, c in ipairs(scroll:GetChildren()) do c:Destroy() end
end
local function refreshTrophies()
	clearScroll(trophyScroll)
	local ach = state and state.achievements
	if not ach then
		label(trophyScroll, "Trophy data loads with your save...", 560, 30, 4, 0, 16)
		return
	end
	label(trophyScroll, string.format("Unlocked %d / %d  (display only - no coins, just bragging rights)",
		ach.unlocked or 0, ach.total or 0), 560, 30, 4, 0, 16,
		Color3.fromRGB(240, 220, 170))
	local y = 38
	for _, a in ipairs(ach.list or {}) do
		local card = frame(trophyScroll, 580, 64, 2, y, INK, a.done and 0.05 or 0.3)
		frame(card, 10, 64, 0, 0, a.done and Color3.fromRGB(196, 158, 62)
			or Color3.fromRGB(96, 100, 104), 0)
		label(card, (a.done and "[DONE] " or "[    ] ") .. a.name, 400, 28, 22, 4, 18,
			a.done and Color3.fromRGB(255, 226, 150) or nil)
		label(card, a.desc, 400, 24, 22, 32, 13, Color3.fromRGB(205, 218, 205))
		label(card, string.format("%d / %d", a.prog or 0, a.goal or 0),
			130, 30, 430, 6, 17, nil, Enum.TextXAlignment.Right)
		local barBack = frame(card, 130, 10, 430, 40, Color3.fromRGB(20, 24, 22), 0.2)
		local frac = (a.goal or 0) > 0 and math.clamp((a.prog or 0) / a.goal, 0, 1) or 0
		frame(barBack, math.floor(frac * 130), 10, 0, 0,
			a.done and Color3.fromRGB(196, 158, 62) or GREEN, 0)
		y += 72
	end
	label(trophyScroll, "COLLECTIONS (lifetime sorted, by bin shape)", 560, 30, 4, y, 17,
		Color3.fromRGB(240, 220, 170))
	y += 36
	for _, c in ipairs(ach.collections or {}) do
		local card = frame(trophyScroll, 580, 48, 2, y, INK, 0.2)
		frame(card, 10, 48, 0, 0, CAT_COLORS[c.id] or Color3.fromRGB(245, 205, 90), 0)
		label(card, c.name, 400, 48, 22, 0, 17)
		label(card, tostring(c.count or 0), 130, 48, 430, 0, 19, nil,
			Enum.TextXAlignment.Right)
		y += 56
	end
	trophyScroll.CanvasSize = UDim2.fromOffset(596, y + 20)
end
trophyBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	local open = not trophyPanel.Visible; closeOtherModals("TrophyPanel"); trophyPanel.Visible = open
	if trophyPanel.Visible then refreshTrophies() end
end)
local function refreshJobs()
	clearScroll(jobsScroll)
	if not state or not state.jobs or #state.jobs == 0 then
		label(jobsScroll, state and "No jobs listed yet -- check back in a moment."
			or "Waiting for server... (asking again automatically)",
			560, 44, 4, 0, 16, Color3.fromRGB(240, 220, 170), Enum.TextXAlignment.Center)
		jobsScroll.CanvasSize = UDim2.fromOffset(596, 64)
		return
	end
	local y = 0
	for _, tier in ipairs({ "quick", "big" }) do
		label(jobsScroll, tier == "quick" and "QUICK JOBS (4-8 min)" or ("BIG PROJECTS (34-42 min + finale)" ..
				(state.bigQueue and state.bigQueue.pos and ("  |  QUEUED #" .. state.bigQueue.pos) or
				(state.bigQueue and state.bigQueue.active >= state.bigQueue.cap and ("  |  crews full " .. state.bigQueue.active .. "/" .. state.bigQueue.cap .. " - START queues you") or ""))),
			560, 30, 4, y, 17, Color3.fromRGB(240, 220, 170))
		y += 34
		for _, job in ipairs(state.jobs) do
			if job.tier == tier then
				local card = frame(jobsScroll, 580, 86, 2, y, INK, 0.25)
				local stripe = frame(card, 10, 86, 0, 0, tier == "quick" and GREEN or AMBER, 0)
				label(card, job.title .. ((state.jobsDone == 0 and job.id == "lot") and "   <- START HERE" or ""), 420, 30, 22, 6, 19)
				local info = job.sub .. "  |  " .. job.count .. " items  |  pay " .. job.pay ..
					"  |  Lv " .. job.level
				if job.savedPct and job.savedPct > 0 then
					info ..= string.format("  |  RESUME %.1f%%", job.savedPct)
				end
				label(card, info, 420, 26, 22, 38, 13, Color3.fromRGB(205, 218, 205))
				local locked = state.level < job.level
				local go = button(card, locked and ("LV " .. job.level) or (job.bigFull and "QUEUE" or (job.savedPct and job.savedPct > 0 and "RESUME" or "START")),
					118, 52, 448, 17, locked and Color3.fromRGB(96, 96, 100) or GREEN)
				local jid = job.id
				go.MouseButton1Click:Connect(function()
					jobsPanel.Visible = false
					R.TakeJob:FireServer(jid)
				end)
				y += 96
			end
		end
	end
	jobsScroll.CanvasSize = UDim2.fromOffset(596, y + 20)
end
local UPGRADE_ORDER = { "reach", "boots", "magnet", "scanner", "strength", "polish" }
local function refreshShop()
	clearScroll(shopScroll)
	if not state then
		label(shopScroll, "Waiting for server... (asking again automatically)",
			560, 44, 4, 0, 16, Color3.fromRGB(240, 220, 170), Enum.TextXAlignment.Center)
		shopScroll.CanvasSize = UDim2.fromOffset(596, 64)
		return
	end
	label(shopScroll, "Coins: " .. state.coins .. "   (buy at the depot kiosk)", 560, 30, 4, 0, 17, Color3.fromRGB(240, 220, 170))
	local y = 38
	for _, id in ipairs(UPGRADE_ORDER) do
		local u = state.upgrades[id]
		if u then
			local card = frame(shopScroll, 580, 84, 2, y, INK, 0.25)
			local pips = ""
			for i = 1, u.maxTier do pips ..= (i <= u.tier and "[#] " or "[ ] ") end
			label(card, u.label .. "  " .. pips, 380, 30, 18, 6, 18)
			label(card, u.blurb, 400, 26, 18, 38, 13, Color3.fromRGB(205, 218, 205))
			if id == "reach" and u.tier == 0 and u.price and state.coins >= u.price then
				local ribbon = frame(card, 118, 22, 300, 6, GREEN, 0)
				label(ribbon, "FIRST BUY", 118, 22, 0, 0, 13,
					Color3.fromRGB(255, 255, 255), Enum.TextXAlignment.Center)
			end
			if u.price then
				local buy = button(card, (state.coins >= u.price and "BUY " or "") .. u.price .. " coins", 132, 52, 434, 16,
					state.coins >= u.price and GREEN or Color3.fromRGB(96, 96, 100))
				local uid = id
				buy.MouseButton1Click:Connect(function() R.BuyUpgrade:FireServer(uid) end)
			else
				label(card, "MAXED", 132, 52, 434, 16, 17, GREEN, Enum.TextXAlignment.Center)
			end
			y += 94
		end
	end
	shopScroll.CanvasSize = UDim2.fromOffset(596, y + 20)
end
local function deepiToggleJobs()
	playSound("ui", "panel")
	local open = not jobsPanel.Visible; closeOtherModals("JobsPanel"); jobsPanel.Visible = open
	if jobsPanel.Visible then refreshJobs() end
end
jobsBtn.MouseButton1Click:Connect(deepiToggleJobs)
-- DEEP-I keyboard parity (Snow/Leaf had J; Trash was mouse-only for
-- main panels): J jobs, B shop, guarded vs typing in chat.
game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.J then deepiToggleJobs()
	elseif input.KeyCode == Enum.KeyCode.B then
		playSound("ui", "panel")
		local open = not shopPanel.Visible; closeOtherModals("ShopPanel"); shopPanel.Visible = open
		if shopPanel.Visible then refreshShop() end
	end
end)
shopBtn.MouseButton1Click:Connect(function()
	playSound("ui", "panel")
	local open = not shopPanel.Visible; closeOtherModals("ShopPanel"); shopPanel.Visible = open
	if shopPanel.Visible then refreshShop() end
end)
finishBtn.MouseButton1Click:Connect(function() playSound("ui", "click"); R.FinishJob:FireServer() end)
leaveBtn.MouseButton1Click:Connect(function() playSound("ui", "click"); R.LeaveJob:FireServer() end)
dropBtn.MouseButton1Click:Connect(function() playSound("ui", "click"); R.DropCarried:FireServer() end)
---------------------------------------------------------------- AIM / GRAB
-- Mouse-position picking: raycast through the mouse (or tap point).
-- Generous fallback: nearest trash/bin model within a few studs of the
-- ray still counts, so small items are easy to click. The exact item
-- index / bin category is sent to the server, which validates reach.
local camera = Workspace.CurrentCamera
local hoverTargets = {}
local hoverCacheAt = 0
local function refreshHoverTargets()
	hoverTargets = {}
	local world = Workspace:FindFirstChild("TrashCleanupWorld")
	if not world then return end
	for _, d in ipairs(world:GetDescendants()) do
		if d:IsA("Model") and (string.sub(d.Name, 1, 6) == "Trash_"
			or string.sub(d.Name, 1, 11) == "FinaleLoad_"
			or string.sub(d.Name, 1, 4) == "Bin_") then
			local sx, sy, sz, n = 0, 0, 0, 0
			for _, part in ipairs(d:GetDescendants()) do
				if part:IsA("BasePart") and part.Transparency < 0.9 then -- skip ClickHitbox
					sx += part.Position.X; sy += part.Position.Y; sz += part.Position.Z; n += 1
				end
			end
			if n > 0 then
				table.insert(hoverTargets, { model = d, pos = Vector3.new(sx / n, sy / n, sz / n) })
			end
		end
	end
end
local function trashAncestor(inst)
	local cur = inst
	while cur do
		if string.sub(cur.Name, 1, 6) == "Trash_" or string.sub(cur.Name, 1, 11) == "FinaleLoad_" then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end
local function binAncestor(inst)
	local cur = inst
	while cur do
		if string.sub(cur.Name, 1, 4) == "Bin_" then return cur end
		cur = cur.Parent
	end
	return nil
end
local function itemIndexOf(model)
	local idx = model:GetAttribute("Index")
	if type(idx) == "number" then return idx end
	local n = tonumber(string.match(model.Name, "^FinaleLoad_(%d+)"))
	if n then return 10000 + n end
	return nil
end
-- returns {kind="trash"|"bin"|"lever"|"hopper"|"ground", model, cat, index, hitPos}
local function pickAt(screenPos)
	if not camera then camera = Workspace.CurrentCamera end
	if not camera then return nil end
	local ray = camera:ScreenPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ch = player.Character
	params.FilterDescendantsInstances = ch and { ch } or {}
	local result = Workspace:Raycast(ray.Origin, ray.Direction * 160, params)
	local hitPos = result and result.Position or (ray.Origin + ray.Direction * 60)
	if result and result.Instance then
		local inst = result.Instance
		local trash = trashAncestor(inst)
		if trash then return { kind = "trash", model = trash, index = itemIndexOf(trash), hitPos = hitPos, pos = hitPos } end
		local bin = binAncestor(inst)
		if bin then return { kind = "bin", model = bin, cat = string.sub(bin.Name, 5), hitPos = hitPos, pos = hitPos } end
		if inst.Name == "CompactorLever" or inst.Name == "CompactorLeverPost" then
			return { kind = "lever", model = inst, hitPos = hitPos }
		end
		if inst.Name == "HopperMouth" then
			return { kind = "hopper", model = inst, cat = "compactor", hitPos = hitPos }
		end
	end
	-- workb: SCREEN-SPACE nearest-to-cursor pick. The old absolute-stud
	-- perpendicular radius grabbed wrong items far away and missed small
	-- items up close; pixels are what the mouse actually clicks. Exact
	-- raycast above still wins; this is the generous fallback. Character
	-- is excluded from the ray, and the viewmodel/claw never query.
	if os.clock() - hoverCacheAt > 1.6 then
		hoverCacheAt = os.clock()
		refreshHoverTargets()
	end
	local wantBin = state and state.carried ~= nil
	-- DEEP ROUND: fixed pixel radius; minimize depth-biased score inside
	-- it (old shrinking bestPx rejected nearer items seen later in list)
	local best, pxLimit = nil, wantBin and 96 or 72 -- pixels: generous, not grab-the-neighbour
	-- DEEP2 occlusion: the screen-space fallback must not grab through
	-- a wall/bin/building. Exact ray already returned any visible
	-- trash/bin, so if the ray hit something solid well in front of a
	-- candidate's centre, that candidate is behind the occluder.
	local hitDist = result and (hitPos - ray.Origin).Magnitude or 1e9
	for _, t in ipairs(hoverTargets) do
		local isBin = string.sub(t.model.Name, 1, 4) == "Bin_"
		if isBin == wantBin and t.model.Parent then
			local ok, vp, onScreen = pcall(function()
				return camera:WorldToViewportPoint(t.pos)
			end)
			if ok and onScreen and vp.Z > 0 and vp.Z < 64 and hitDist > vp.Z - 4 then
				local dx, dy = vp.X - screenPos.X, vp.Y - screenPos.Y
				local px = math.sqrt(dx * dx + dy * dy)
				-- nearer items win ties: slight depth bias so a foreground
				-- item beats a background one at the same cursor distance
				local score = px + vp.Z * 0.35
				if px < pxLimit and score < (best and best.score or 1e9) then
					best = { model = t.model, pos = t.pos, score = score }
				end
			end
		end
	end
	if best then
		if wantBin then
			return { kind = "bin", model = best.model, cat = string.sub(best.model.Name, 5), hitPos = hitPos, pos = best.pos }
		end
		return { kind = "trash", model = best.model, index = itemIndexOf(best.model), hitPos = hitPos, pos = best.pos }
	end
	return { kind = "ground", hitPos = hitPos }
end
local clickLastAt, clickHubToastAt, clickMissToastAt = 0, 0, 0
local function clickAt(screenPos)
	if os.clock() - clickLastAt < 0.12 then return end
	clickLastAt = os.clock()
	if jobsPanel.Visible or shopPanel.Visible or settingsPanel.Visible then return end
	if not state then localToast("Still loading - give it a second, then click the trash.") return end
	if state.location ~= "site" then
		if os.clock() - (clickHubToastAt) > 3 then
			clickHubToastAt = os.clock()
			localToast("Open TAKE A JOB and pick a route first.")
		end
		return
	end
	local pick = pickAt(screenPos)
	if not pick then localToast("Click directly on a piece of trash to grab it.") return end
	if pick.kind == "lever" then
		R.PullCompactor:FireServer()
	elseif state.carried then
		if pick.kind == "bin" or pick.kind == "hopper" then
			R.DepositAttempt:FireServer(pick.hitPos, pick.cat)
		elseif pick.kind == "trash" then
			localToast("Claw is full - click a sorting bin to sort what you are carrying.")
		else
			localToast("Click directly on a sorting bin to sort what you are carrying.")
		end
	else
		if pick.kind == "trash" then
			R.GrabAttempt:FireServer(pick.pos or pick.hitPos, pick.index) -- item center, not ground hit
		elseif pick.kind == "bin" then
			localToast("Claw is empty - click a piece of trash to grab it first.")
		else
			if os.clock() - (clickMissToastAt) > 2.5 then clickMissToastAt = os.clock()
			localToast("No trash there - click directly on a piece of trash to grab it.") end
		end
	end
end
-- mobile: a camera-drag must not count as a grab tap. Touch only fires
-- clickAt on release if it was short and barely moved (a real tap).
-- DEEP-H panel safety (Snow/Leaf parity): Trash had NO Esc and clicks
-- on panel backgrounds (or beside a panel) grabbed/sorted trash
-- behind the panel -- processed only covers buttons, not frames.
local DEEPH_PANELS = { JobsPanel = true, ShopPanel = true, TrophyPanel = true,
	CrewPanel = true, SettingsPanel = true, WorkBDialogue = true,
	WorkBWorkerPanel = true, DeepHowToCard = true, DeepHowToBackdrop = true }
local function deephPanelOpen()
	if jobsPanel.Visible or shopPanel.Visible or trophyPanel.Visible
		or crewPanel.Visible or settingsPanel.Visible then return true end
	for _, d in ipairs(player:WaitForChild("PlayerGui"):GetDescendants()) do
		if DEEPH_PANELS[d.Name] and d.Visible then return true end
	end
	return false
end
local function deephClosePanels()
	jobsPanel.Visible = false; shopPanel.Visible = false
	trophyPanel.Visible = false; crewPanel.Visible = false
	settingsPanel.Visible = false
	for _, d in ipairs(player:WaitForChild("PlayerGui"):GetDescendants()) do
		if DEEPH_PANELS[d.Name] then d.Visible = false end
	end
end
local touchStart = nil
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.Escape and deephPanelOpen() then
		deephClosePanels(); return
	end
	if processed then return end
	if deephPanelOpen() then return end -- never grab/sort behind a panel
	if isDriving() or isRiding() then return end -- clicks steer nothing in the cab
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		clickAt(UserInputService:GetMouseLocation())
	elseif input.UserInputType == Enum.UserInputType.Touch then
		touchStart = { x = input.Position.X, y = input.Position.Y, at = os.clock() }
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.Touch or not touchStart then return end
	if deephPanelOpen() then touchStart = nil; return end
	local dx, dy = input.Position.X - touchStart.x, input.Position.Y - touchStart.y
	local held = os.clock() - touchStart.at
	touchStart = nil
	if held < 0.4 and dx * dx + dy * dy < 28 * 28 then
		clickAt(Vector2.new(input.Position.X, input.Position.Y))
	end
end)
R.OpenPanel.OnClientEvent:Connect(function(which)
	deephClosePanels() -- CrewA: one modal -- server-opened jobs/shop
	-- used to stack over trophy/crew/settings panels
	if which == "jobs" then
		jobsPanel.Visible = true
		refreshJobs()
	elseif which == "shop" then
		shopPanel.Visible = true
		refreshShop()
	end
end)
-- hover highlight + label; scanner reveals hidden trash
local highlight = Instance.new("Highlight")
highlight.FillTransparency = 0.55; highlight.OutlineTransparency = 0.1
highlight.FillColor = Color3.fromRGB(255, 226, 140)
highlight.OutlineColor = Color3.fromRGB(255, 200, 80)
highlight.DepthMode = Enum.HighlightDepthMode.Occluded -- never glow through walls
highlight.Parent = Workspace -- click-fix: was PlayerGui (head highlight)
-- workb: highlight the item itself, not its invisible ClickHitbox cube.
-- Adornee = largest visible part of the model (bins keep whole model:
-- no hitbox child, and the bin body should glow as one piece).
local function highlightModel(model)
	if not model then highlight.Adornee = nil return end
	if string.sub(model.Name, 1, 4) == "Bin_" then highlight.Adornee = model return end
	local bestPart, bestVol = nil, -1
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") and part.Transparency < 0.9 then
			local vol = part.Size.X * part.Size.Y * part.Size.Z
			if vol > bestVol then bestPart, bestVol = part, vol end
		end
	end
	highlight.Adornee = bestPart or model
end
local scannerMarks = {}
local function clearScanner()
	for _, m in ipairs(scannerMarks) do if m.Parent then m:Destroy() end end
	scannerMarks = {}
end
local scanClock = 0
local hoverClock, hoverPick = 1, nil
local scaleClock = 0
RunService.RenderStepped:Connect(function(dt)
	scaleClock += dt or 0.016; if scaleClock > 1 then scaleClock = 0; fitScale() end
	if toastLbl.Text ~= "" and os.clock() > toastUntil then
		toastLbl.Text = table.remove(toastQueue, 1) or ""
		toastLbl.Visible = toastLbl.Text ~= ""
		if toastLbl.Text ~= "" then toastUntil = os.clock() + 3.2 end
	end
	if popupLbl.Text ~= "" and os.clock() > popupUntil then popupLbl.Text = "" end
	-- sprint: exact restore from server walkSpeed (old code read back its
	-- own boosted speed as "base" -> permanent sprint after first Shift)
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum and state and state.walkSpeed and not isDriving() and not isRiding() then
		local okKey, sprinting = pcall(function() return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) end)
		if not okKey then sprinting = false end
		hum.WalkSpeed = (sprinting and not (state.carried and state.carried.heavy))
			and math.max(state.walkSpeed * 1.38, state.walkSpeed + 4) or state.walkSpeed
	end
	local mouse = UserInputService:GetMouseLocation()
	cross.Position = UDim2.fromOffset(mouse.X, mouse.Y)
	crossRing.Position = UDim2.fromOffset(mouse.X, mouse.Y)
	local ringSize = (os.clock() < ringPulseUntil and not reducedMotion) and 52 or 34
	crossRing.Size = UDim2.fromOffset(ringSize, ringSize)
	local vpNow = camera and camera.ViewportSize or Vector2.new(1920, 1080)
	hoverLbl.Position = UDim2.fromOffset(
		math.clamp(mouse.X, 216, math.max(216, vpNow.X - 216)),
		math.clamp(mouse.Y + 40, 20, math.max(20, vpNow.Y - 20)))
	if not state or state.location ~= "site" then
		highlightModel(nil); hoverLbl.Text = ""; markerLbl.Text = ""
		crossRing.BackgroundColor3 = Color3.fromRGB(250, 250, 246)
		return
	end
	hoverClock += dt or 0.016
	if hoverClock >= 0.05 then hoverClock = 0; hoverPick = pickAt(mouse) end
	local pick = hoverPick
	local hrpNow = ch and ch:FindFirstChild("HumanoidRootPart")
	local pickDist = (pick and pick.pos and hrpNow) and (pick.pos - hrpNow.Position).Magnitude or 0
	if pick and pick.kind == "trash" and not state.carried and pickDist > (state.reach or 16) + 4 then -- matches server gate exactly
		highlightModel(pick.model)
		hoverLbl.Text = "Too far - walk closer, then click it"
		crossRing.BackgroundColor3 = Color3.fromRGB(240, 200, 110)
	elseif pick and pick.kind == "trash" and not state.carried then
		highlightModel(pick.model)
		local cat = pick.model:GetAttribute("Category")
		local hint = ""
		if state.scanner and state.scanner >= 60 and cat then
			hint = "  ->  " .. catTag(cat)
		end
		hoverLbl.Text = "Click to grab" .. hint
		crossRing.BackgroundColor3 = Color3.fromRGB(140, 230, 150)
	elseif pick and (pick.kind == "bin" or pick.kind == "hopper") and state.carried then
		highlightModel(pick.model)
		local hintEarned = (not (state.seen and state.seen.firstSort) and (state.totalSorted or 0) < 5)
			or (state.scanner and state.scanner >= 60) or state.carried.heavy
		if pick.kind == "bin" and hintEarned and state.carried.cat
			and pick.cat ~= state.carried.cat then
			hoverLbl.Text = "Wrong bin - that needs " .. catTag(state.carried.cat)
			crossRing.BackgroundColor3 = Color3.fromRGB(235, 110, 90)
		else
			hoverLbl.Text = pick.kind == "hopper" and "Click to load the compactor"
				or ("Click to sort into " .. catTag(pick.cat))
			crossRing.BackgroundColor3 = CAT_COLORS[pick.cat] or Color3.fromRGB(250, 250, 246)
		end
	elseif pick and pick.kind == "lever" then
		highlightModel(pick.model)
		hoverLbl.Text = "Click the lever to crush"
		crossRing.BackgroundColor3 = Color3.fromRGB(240, 200, 110)
	else
		highlightModel(nil)
		hoverLbl.Text = state.carried and "Click the right bin to sort it" or "Click trash to grab it"
		crossRing.BackgroundColor3 = Color3.fromRGB(250, 250, 246)
	end
	-- objective marker: nearest bin station (carrying) / nearest trash
	if hrpNow and state.job then
		if state.carried and state.job.bins then
			local bestD = 1e9
			for _, b in ipairs(state.job.bins) do
				if b.cat == state.carried.cat or not state.carried.cat then
					local d = math.sqrt((b.x - hrpNow.Position.X) ^ 2 + (b.z - hrpNow.Position.Z) ^ 2)
					if d < bestD then bestD = d end
				end
			end
			markerLbl.Text = bestD > 16 and string.format(
				state.carried.finale and "Compactor hopper - %d studs" or "Sorting bins - %d studs",
				math.floor(bestD)) or ""
		elseif state.job.finaleSpawned and not state.job.finaleCrushed
				and (state.job.finaleDone or 0) >= (state.job.finaleTotal or 8)
				and state.job.bins then
			local bestD = 1e9
			for _, b in ipairs(state.job.bins) do
				if b.cat == "compactor" then
					bestD = math.sqrt((b.x - hrpNow.Position.X) ^ 2 + (b.z - hrpNow.Position.Z) ^ 2)
				end
			end
			markerLbl.Text = bestD > 16 and string.format("Red lever - %d studs", math.floor(bestD)) or ""
		elseif not state.carried then
			local bestD = 1e9
			for _, t in ipairs(hoverTargets) do
				if (string.sub(t.model.Name, 1, 6) == "Trash_" or string.sub(t.model.Name, 1, 11) == "FinaleLoad_") and t.model.Parent then
					local d = (t.pos - hrpNow.Position).Magnitude
					if d < bestD then bestD = d end
				end
			end
			markerLbl.Text = (bestD < 1e8 and bestD > 22)
				and string.format("Nearest trash - %d studs", math.floor(bestD)) or ""
		else
			markerLbl.Text = ""
		end
	else
		markerLbl.Text = ""
	end
	-- scanner pulse: mark hidden trash in range
	scanClock += dt or 0.016
	if state.scanner and state.scanner > 0 and scanClock > 1.2 then
		scanClock = 0
		clearScanner()
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		local world = Workspace:FindFirstChild("TrashCleanupWorld")
		if hrp and world then
			for _, d in ipairs(world:GetDescendants()) do
				if d:IsA("Model") and string.sub(d.Name, 1, 6) == "Trash_"
					and d:GetAttribute("Hidden") then
					local pivot = d:GetPivot()
					local dist = (pivot.Position - hrp.Position).Magnitude
					if dist <= state.scanner then
						local bb = Instance.new("BillboardGui")
						bb.Size = UDim2.fromOffset(90, 26); bb.StudsOffset = Vector3.new(0, 3, 0)
						bb.AlwaysOnTop = true; bb.Parent = d
						local l = Instance.new("TextLabel"); l.Size = UDim2.fromScale(1, 1)
						l.BackgroundTransparency = 0.3; l.BackgroundColor3 = INK
						l.Text = "hidden trash"; l.TextScaled = true
						l.Font = Enum.Font.GothamBold; l.TextColor3 = Color3.fromRGB(255, 226, 140)
						l.Parent = bb
						table.insert(scannerMarks, bb)
					end
				end
			end
		end
	end
end)
-- grab FX: quick expanding ring at the item
local activeRings = 0
R.GrabFX.OnClientEvent:Connect(function(_who, pos, kind, cat, streak)
	ringPulseUntil = os.clock() + 0.28
	if kind == "sort" or kind == "heavySort" then
		playSound("verb", "sort")
		if streak and streak >= 5 then playSound("success", "streak") end
		local tier = streak and streak >= 25 and 40 or streak and streak >= 15 and 34
			or streak and streak >= 5 and 30 or 26
		popup(kind == "heavySort" and "HEAVY SORTED! +XP"
			or streak and streak >= 5 and ("+1 SORTED  streak x" .. streak) or "+1 SORTED",
			CAT_COLORS[cat] or Color3.fromRGB(170, 240, 180), tier)
	elseif kind == "reject" then
		playSound("verb", "reject")
		popup(cat and ("CLANG - that's " .. catTag(cat)) or "CLANG - WRONG BIN",
			Color3.fromRGB(255, 150, 130))
	elseif kind == "crush" then playSound("verb", "crush"); popup("CRUSHED FLAT!", Color3.fromRGB(255, 220, 140), 40)
	elseif kind == "load" then playSound("verb", "heavy")
		popup(streak and streak >= 8 and "HOPPER FULL - PULL THE LEVER!" or ("LOAD IN  " .. tostring(streak or 0) .. "/8"),
			Color3.fromRGB(255, 214, 150), streak and streak >= 6 and 34 or 28)
	elseif kind == "heavy" then playSound("verb", "heavy"); popup("HEAVY - DRAG IT", Color3.fromRGB(255, 210, 150))
	elseif kind == "grab" then playSound("verb", "grab")
	elseif kind == "finish" then playSound("success", "finish"); popup("JOB SIGNED OFF!", Color3.fromRGB(255, 226, 150)) end
	if reducedFx or reducedMotion or activeRings >= 5 then return end -- FX perf cap / accessibility
	activeRings += 1
	if type(pos) ~= "userdata" and type(pos) ~= "table" then return end
	local ring = Instance.new("Part")
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.3, 2.2, 2.2)
	ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
	ring.Material = Enum.Material.SmoothPlastic
	ring.Color = (kind == "sort" and CAT_COLORS[cat]) or (kind == "reject" and Color3.fromRGB(200, 80, 70))
		or kind == "crush" and Color3.fromRGB(240, 200, 110)
		or Color3.fromRGB(150, 230, 160)
	ring.Transparency = 0.25
	ring.Parent = Workspace
	task.spawn(function()
		for i = 1, 14 do
			local s = 2.2 + i * 0.55
			ring.Size = Vector3.new(0.3, s, s)
			ring.Transparency = 0.25 + i * 0.05
			task.wait(0.03)
		end
		ring:Destroy()
		activeRings -= 1
	end)
end)
---------------------------------------------------------------- STATE RENDER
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
		refreshHelp()
		if s.settings.detailLevel == "low" or s.settings.detailLevel == "medium" or s.settings.detailLevel == "high" then
			detailLevel = s.settings.detailLevel
		end
		applyContrast(); fitScale()
	end
	refreshSoundButtons()
	setAmbient(s.location == "site" and "site" or "hub")
	coinsLbl.Text = "Coins " .. s.coins
	local prog = s.progression
	levelLbl.Text = "Lv " .. s.level
		.. (prog and (prog.prestige or 0) > 0 and (" P" .. prog.prestige) or "")
	if prog then
		local parts = {}
		if (prog.prestige or 0) > 0 then
			table.insert(parts, string.format("Prestige %d (+%d%% pay)",
				prog.prestige, prog.prestigePayPct or 0))
		end
		table.insert(parts, prog.daily.claimed
			and "Daily contract DONE"
			or string.format("Daily %d/%d routes (+%d)",
				prog.daily.jobs, prog.daily.need, prog.daily.reward))
		table.insert(parts, prog.weekly.claimed
			and "Weekly contract DONE"
			or string.format("Weekly %d/%d (+%d)",
				prog.weekly.jobs, prog.weekly.need, prog.weekly.reward))
		if prog.seasonal and prog.seasonal.enabled then
			table.insert(parts, string.format("%s %d/%d (+%d)",
				prog.seasonal.name, prog.seasonal.jobs,
				prog.seasonal.need, prog.seasonal.reward))
		end
		progLbl.Text = (s.jobsDone or 0) > 0 and table.concat(parts, "  |  ") or "" -- round 7 first-5: no contract noise before route #1
		prestigeBtn.Visible = prog.canPrestige == true
		if os.clock() >= prestigeArmedUntil then prestigeBtn.Text = "PRESTIGE" end
	else
		progLbl.Text = ""
		prestigeBtn.Visible = false
	end
	xpFill.Size = UDim2.fromOffset(math.clamp(s.xp / math.max(s.xpNext, 1), 0, 1) * 92, 12)
	local atSite = s.location == "site" and s.job
	finishBtn.Visible = atSite and true or false
	jobsBtn.Text = (not atSite and (s.jobsDone or 0) > 0) and "NEXT JOB \u{25B8}" or "TAKE A JOB" -- sweepA
	if atSite and s.job then -- greyed until the finish gate is met (Leaf parity)
		local ready = (s.job.pct or 0) >= (s.job.finishMin or 75)
		finishBtn.BackgroundColor3 = ready and Color3.fromRGB(84, 116, 152)
			or Color3.fromRGB(110, 118, 130)
		finishBtn.Text = ready and "FINISH JOB"
			or string.format("FINISH JOB (%d%%+)", s.job.finishMin or 75)
	end
	local coop = s.coop
	inviteBtn.Visible = (coop and coop.enabled and atSite) and true or false
	if not inviteBtn.Visible then crewPanel.Visible = false end
	if coop and coop.enabled and coop.pendingInvite then
		inviteFromName = coop.pendingInvite.from
		inviteJobTitle = coop.pendingInvite.jobTitle
		inviteDeadline = os.clock() + (coop.pendingInvite.expiresIn or 45)
		inviteBanner.Visible = true
	else
		inviteBanner.Visible = false
	end
	if coop and coop.enabled and atSite then
		crewMembersLbl.Text = "Crew (" .. (coop.crew or 1) .. "/" .. (coop.maxCrew or 2)
			.. "): " .. table.concat(coop.members, " + ")
			.. (coop.isOwner and "  |  you call FINISH" or "  |  lead calls FINISH")
		crewHintLbl.Text = coop.isOwner
			and ((coop.crew or 1) >= (coop.maxCrew or 2)
				and "Crew is full." or "Invite a player at the depot:")
			or "Only the crew lead can invite."
		local roster = coop.roster or {}
		for i, row in ipairs(rosterRows) do
			local entry = roster[i]
			if entry and coop.isOwner then
				row.lbl.Visible = true
				row.btn.Visible = true
				row.name = entry.eligible and entry.name or nil
				row.lbl.Text = entry.name .. "  Lv " .. entry.level .. " - " .. entry.status
				row.btn.Text = entry.eligible and "INVITE" or "—"
				row.btn.BackgroundColor3 = entry.eligible and GREEN
					or Color3.fromRGB(84, 88, 92)
				row.btn.Active = entry.eligible == true
			else
				row.lbl.Visible = false
				row.btn.Visible = false
				row.name = nil
			end
		end
		if coop.outgoingInvite then
			outgoingLbl.Text = "Invite out to " .. coop.outgoingInvite.to
				.. " (" .. coop.outgoingInvite.expiresIn .. "s)"
			cancelInviteBtn.Visible = true
		else
			outgoingLbl.Text = #roster > 6 and ("+" .. (#roster - 6) .. " more players online") or ""
			cancelInviteBtn.Visible = false
		end
		leaveCrewBtn.Visible = (coop.crew or 1) > 1
	end
	if coop and coop.enabled and atSite and (coop.crew or 1) > 1 then
		crewLbl.Text = "CREW: " .. table.concat(coop.members, " + ")
			.. "  |  pay splits equally" .. (coop.isOwner and "  |  you call FINISH" or "")
	elseif coop and coop.enabled and atSite and coop.isOwner then
		crewLbl.Text = "Solo crew - CREW panel invites a partner (equal split)"
	else
		crewLbl.Text = ""
	end
	local queued = s.bigQueue and s.bigQueue.pos ~= nil
	leaveBtn.Visible = (atSite or queued) and true or false
	leaveBtn.Text = queued and not atSite and "LEAVE QUEUE" or "RETURN"
	dropBtn.Visible = (atSite and s.carried) and true or false
	if atSite then
		local j = s.job
		jobTitle.Text = j.title
		jobPct.Text = string.format("%.1f%% clean  (%d/%d items)", j.pct, j.collected, j.total)
		pctFill.Size = UDim2.fromOffset(j.pct / 100 * 272, 16)
		local lines = {}
		for _, cat in ipairs({ "recycle", "trash", "compost", "hazard" }) do
			table.insert(lines, catTag(cat) .. " left: " .. (j.remaining[cat] or 0))
		end
		jobCounts.Text = table.concat(lines, "\n")
		local acc = string.format("Sorting accuracy: %.1f%% (%d/%d)%s", j.accuracy, j.correct, j.attempts,
			(s.streak and s.streak >= 3) and ("  |  streak " .. s.streak) or "")
		if j.tier == "big" then
			if j.finaleDone >= j.finaleTotal then
				acc ..= "\nCompactor loaded - click the red lever!"
			elseif j.finaleSpawned then
				acc ..= string.format("\nFinale: load %d/%d bagged piles", j.finaleDone, j.finaleTotal)
			else
				acc ..= string.format("\nCompactor finale at %d%%", j.finaleAt)
			end
		end
		local grade = ""
		if j.attempts >= 5 then
			grade = j.accuracy >= 97 and "  grade S" or j.accuracy >= 92 and "  grade A"
				or j.accuracy >= 85 and "  grade B" or j.accuracy >= 75 and "  grade C" or "  grade D"
		end
		local goal
		if j.pct < 25 then goal = "Next goal: 25% clean"
		elseif j.pct < 50 then goal = "Next goal: 50% clean"
		elseif j.pct < 75 then goal = "Next goal: 75% clean"
		elseif j.pct < j.finishMin then goal = "Next goal: " .. j.finishMin .. "% - finish unlocks"
		elseif j.tier == "big" and not j.finaleSpawned then goal = "Next goal: " .. j.finaleAt .. "% - compactor finale"
		elseif j.tier == "big" and j.finaleDone < j.finaleTotal then goal = "Next goal: load the compactor (" .. j.finaleDone .. "/" .. j.finaleTotal .. ")"
		elseif j.pct < 100 then goal = "Next goal: 100% + tip"
		else goal = "Spotless - FINISH JOB for full pay" end
		jobAcc.Text = acc .. grade .. "\n" .. goal
		jobHud.Size = UDim2.fromOffset(300, 252)
	else
		jobTitle.Text = "City Cleanup Depot"
		-- first step matches carried card: starter buy before first route
		jobPct.Text = ((s.jobsDone or 0) == 0 and s.upgrades and s.upgrades.reach
			and (s.upgrades.reach.tier or 0) == 0 and (s.coins or 0) >= 50)
			and "START: GEAR SHOP Longer Grabber (50 starter coins), then TAKE A JOB"
			or "Pick a route in TAKE A JOB"
		pctFill.Size = UDim2.fromOffset(0, 16)
		jobCounts.Text = "CLICK trash to grab it, CLICK its\nbin to sort: R-triangle RECYCLE,\nT-square TRASH, C-leaf COMPOST,\n!-diamond HAZARD (shape + letter)."
		jobAcc.Text = "Wrong bin = clang + accuracy loss."
		if s.jobs then for _, j in ipairs(s.jobs) do
			if j.savedPct and j.savedPct > 0 then
				jobAcc.Text = string.format("Saved route waiting: %s at %.1f%% - RESUME in TAKE A JOB.", j.title, j.savedPct)
				break
			end
		end end
		jobHud.Size = UDim2.fromOffset(300, 196)
	end
	if s.carried then
		local c = s.carried
		if c.finale then
			carriedLbl.Text = "Carrying: bagged load -> click the compactor hopper (truck mouth)"
		elseif c.heavy then
			carriedLbl.Text = "Dragging: " .. c.label .. " -> " .. catTag(c.cat) .. " bin (click the bin)"
		else
			local teach = (not (s.seen and s.seen.firstSort) and (s.totalSorted or 0) < 5 and c.cat ~= "compactor")
		local hint = teach and ("  ->  " .. catTag(c.cat) .. " bin (tutorial hint)")
			or ((s.scanner and s.scanner >= 60) and ("  [scanner: " .. catTag(c.cat) .. "]") or "")
			carriedLbl.Text = "In the claw: " .. c.label .. hint .. " - click the right bin"
		end
		carriedCard.BackgroundColor3 = CAT_COLORS[c.cat] or PANEL
	else
		carriedLbl.Text = atSite and ((not (s.seen and s.seen.firstSort) and (s.totalSorted or 0) < 5)
			and "Step 1: CLICK a piece of trash with your mouse. Step 2: CLICK its matching bin."
			or "Click directly on trash with your mouse to grab it")
			or ((s.jobsDone or 0) == 0 and s.upgrades and s.upgrades.reach
				and (s.upgrades.reach.tier or 0) == 0 and (s.coins or 0) >= 50
				and "Starter coins ready: GEAR SHOP Longer Grabber (50), then TAKE A JOB")
				or "Welcome to the depot - open TAKE A JOB to start a route"
		carriedCard.BackgroundColor3 = PANEL
	end
	trophyBtn.Visible = not atSite
	-- PW lesson: rebuild open panels only when inputs changed
	local psig = tostring(s.coins) .. "|" .. tostring(s.level)
		.. "|" .. tostring(s.jobsDone) .. "|" .. tostring(s.location)
	if type(s.jobs) == "table" then
		for _, j in ipairs(s.jobs) do
			psig ..= "|" .. tostring(j.id) .. ":" .. tostring(j.savedPct and math.floor(j.savedPct) or "-")
				.. (j.bigFull and "Q" or "")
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
	if psig ~= panelSig then
		panelSig = psig
		if jobsPanel.Visible then refreshJobs() end
		if shopPanel.Visible then refreshShop() end
	end
	if trophyPanel.Visible then refreshTrophies() end
	weatherOn = s.environment ~= nil and s.environment.weather == true
end)
-- Round 8 drizzle: client-local visual only (server flag in state).
-- Hard cap 110 streaks (40 + no fall speed under reduced motion);
-- recycled around the camera, never replicates, no gameplay effect.
local rainFolder, rainDrops = nil, {}
local RAIN_CAP = 110
local function rainStep(dt)
	local cam = Workspace.CurrentCamera
	if not weatherOn or not cam then
		if rainFolder then rainFolder:Destroy(); rainFolder = nil; rainDrops = {} end
		return
	end
	if not rainFolder then
		rainFolder = Instance.new("Folder"); rainFolder.Name = "LocalDrizzle"
		rainFolder.Parent = Workspace
	end
	local cap = reducedMotion and 40 or RAIN_CAP
	local centre = cam.CFrame.Position
	while #rainDrops < cap do
		local drop = Instance.new("Part")
		drop.Name = "DrizzleStreak"
		drop.Size = Vector3.new(0.06, reducedMotion and 0.5 or 1.6, 0.06)
		drop.Anchored = true; drop.CanCollide = false; drop.CanQuery = false
		drop.CanTouch = false; drop.CastShadow = false
		drop.Material = Enum.Material.Glass
		drop.Color = Color3.fromRGB(170, 200, 225); drop.Transparency = 0.45
		drop.CFrame = CFrame.new(centre + Vector3.new(
			math.random(-42, 42), math.random(2, 30), math.random(-42, 42)))
		drop.Parent = rainFolder
		table.insert(rainDrops, drop)
	end
	local fall = reducedMotion and 0 or 34
	for i = #rainDrops, 1, -1 do
		local drop = rainDrops[i]
		if i > cap or not drop.Parent then
			drop:Destroy(); table.remove(rainDrops, i)
		else
			local p = drop.Position
			local ny = p.Y - fall * dt
			if ny < centre.Y - 6 or math.abs(p.X - centre.X) > 55
				or math.abs(p.Z - centre.Z) > 55 then
				drop.CFrame = CFrame.new(centre + Vector3.new(
					math.random(-42, 42), math.random(18, 32), math.random(-42, 42)))
			else
				drop.CFrame = CFrame.new(p.X + dt * 3, ny, p.Z)
			end
		end
	end
end
RunService.RenderStepped:Connect(function(dt) rainStep(math.min(dt or 0.016, 0.05)) end)
R.Ping:FireServer()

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
		kind = "trash", symbol = "♻",
		accent = Color3.fromRGB(64, 200, 92),
		title = "Pick a route in TAKE A JOB",
		hint = "Follow the green arrows - scroll in close for your grabber",
		steps = 7, npc = "Foreman Dee",
		dialogue = {
			{ "Foreman Dee", "New boots! GEAR SHOP Longer Grabber (50 starter coins) first, then grab a route in TAKE A JOB and follow the green arrows." },
			{ "Foreman Dee", "Click trash where your mouse is to grab it, then click the matching bin. Shape badges never lie." },
			{ "Foreman Dee", "Got coins burning a hole? CREW on the left rail hires sorters who earn while you work." },
		},
		roles = { "Sorting", "Hauling", "Spotting" },
		workers = {
			{ id = "w1", name = "Dee the Sorter", stars = 2, speed = 55, skill = 48, stamina = 70, cost = 2000, wage = 18, earn = 26, best = "Sorting" },
			{ id = "w2", name = "Ray the Hauler", stars = 3, speed = 72, skill = 78, stamina = 64, cost = 6000, wage = 42, earn = 64, best = "Hauling" },
			{ id = "w3", name = "Vera the Spotter", stars = 5, speed = 90, skill = 94, stamina = 88, cost = 18000, wage = 110, earn = 175, best = "Spotting" },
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
	-- glowing trail to the board + marker beam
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
		-- Trail: on site = nearest unfinished task (carrying:
		-- nearest bin for that category; else nearest trash).
		-- Hub has NO trail target: jobs live in the TAKE A JOB
		-- tab (Bobby Jan 1, physical board removed).
		local showTrail = false
		if hrp then
			local target = nil
			if state and state.location == "site" and state.job then
				target = nil
				local bestD2 = nil
				-- hopper full + not crushed: trail to the lever (mouth),
				-- not to leftover trash
				local leverReady = state.job.finaleSpawned and not state.job.finaleCrushed
					and (state.job.finaleDone or 0) >= (state.job.finaleTotal or 8)
				if (state.carried or leverReady) and state.job.bins then
					local wantCat = state.carried and state.carried.cat or "compactor"
					for _, b in ipairs(state.job.bins) do
						if b.cat == wantCat or not wantCat then
							local d2 = (b.x - hrp.Position.X) ^ 2 + (b.z - hrp.Position.Z) ^ 2
							if not bestD2 or d2 < bestD2 then
								bestD2, target = d2, Vector3.new(b.x, 4, b.z)
							end
						end
					end
				elseif not state.carried then
					for _, t2 in ipairs(hoverTargets) do
						if (string.sub(t2.model.Name, 1, 6) == "Trash_" or string.sub(t2.model.Name, 1, 11) == "FinaleLoad_") and t2.model.Parent then
							local d2 = (t2.pos.X - hrp.Position.X) ^ 2
								+ (t2.pos.Z - hrp.Position.Z) ^ 2
							if not bestD2 or d2 < bestD2 then bestD2, target = d2, t2.pos end
						end
					end
				end
			end
			local dist = target and (Vector3.new(target.X, hrp.Position.Y, target.Z) - hrp.Position).Magnitude or 0
			local minD = (state and state.location == "site") and 7 or 9
			if target and dist > minD and dist < 230 then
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
	-- ============================================================
	-- WORKB frat-tycoon UI bar (idea only, own theme): objective card
	-- top-right w/ step count + minimap, dialogue box (name+text+
	-- next/skip, NO portrait), left icon rail, worker management
	-- panel (tabs/search/stat cards/hire/fire/assign).
	-- ============================================================
	local NAVY = Color3.fromRGB(24, 34, 74)
	local function chunkyBtn(parent, text, size, pos, bg, textSize)
		-- SPARKLE GLOSS rail variant: diamond + dot seeded by label,
		-- gradient angle + border weight vary per button.
		local seed = 37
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
		for i = 1, 5 do s = s .. (i <= n and "\u{2605}" or "\u{2606}") end -- DEEP-I: was return-in-loop (1 star shown)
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
				label(cardF, string.format("Wage $%d  Earns ~$%d  Net +%d/min on route%s",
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
					if hired and CFG.kind ~= "logging" then localToast(def.name .. " is already on your crew - FIRE lets them go, ASSIGN changes role.") return end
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
					if not hired then localToast("Hire " .. def.name .. " first - FIRE only works on crew.") return end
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
					if not hired then localToast("Hire " .. def.name .. " first, then ASSIGN changes their role.") return end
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
			local pg = player:FindFirstChildOfClass("PlayerGui")
			if pg then for _, d in ipairs(pg:GetDescendants()) do
				if d.Name == "JobsPanel" or d.Name == "ShopPanel" or d.Name == "TrophyPanel"
					or d.Name == "CrewPanel" or d.Name == "SettingsPanel" then d.Visible = false end
			end end
			wpanel.Visible = open
			if wpanel.Visible then refreshWorkers() end
		end },
		{ "TALK", Color3.fromRGB(84, 140, 255), function()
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
		-- SPARKLES along the panel top, seeded by panel name: varied
		-- diamonds/dots, no uniform top band.
		obj.BorderSizePixel = 0
		local key = obj.Name or ""
		local seed = 41
		for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
		for i = 1, 5 do
			local k = seed + i * 139
			local gf = Instance.new("Frame"); gf.Name = "CleanSparkle" .. i
			local ds = 7 + k % 8
			gf.Size = UDim2.fromOffset(ds, ds)
			gf.Position = UDim2.new(i / 6 - 0.04 + (k % 5) / 100, 0, 0, 5 + k % 6)
			gf.Rotation = 38 + k % 15
			gf.BorderSizePixel = 0; gf.Active = false
			gf.BackgroundColor3 = Color3.fromRGB(190, 255, 220)
			gf.BackgroundTransparency = 0.72; gf.ZIndex = (obj.ZIndex or 1) + 1
			gf.Parent = obj; corner(gf, 3)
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
		-- PW lesson: worker rows rebuild when coins/workers change
		-- (fixed 0.45s post-click delay alone went stale on slow state)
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
				-- minimap goal: nearest task on site; none at hub
				local gx, gz = hrp.Position.X, hrp.Position.Z
				if state and state.location == "site" and state.job then
					local bestD2 = nil
					local leverReady = state.job.finaleSpawned and not state.job.finaleCrushed
						and (state.job.finaleDone or 0) >= (state.job.finaleTotal or 8)
					if (state.carried or leverReady) and state.job.bins then
						local wantCat = state.carried and state.carried.cat or "compactor"
						for _, b in ipairs(state.job.bins) do
							if b.cat == wantCat or not wantCat then
								local d2 = (b.x - hrp.Position.X) ^ 2 + (b.z - hrp.Position.Z) ^ 2
								if not bestD2 or d2 < bestD2 then bestD2, gx, gz = d2, b.x, b.z end
							end
						end
					elseif not state.carried then
						for _, t2 in ipairs(hoverTargets) do
							if (string.sub(t2.model.Name, 1, 6) == "Trash_" or string.sub(t2.model.Name, 1, 11) == "FinaleLoad_") and t2.model.Parent then
								local d2 = (t2.pos.X - hrp.Position.X) ^ 2 + (t2.pos.Z - hrp.Position.Z) ^ 2
								if not bestD2 or d2 < bestD2 then bestD2, gx, gz = d2, t2.pos.X, t2.pos.Z end
							end
						end
					end
				end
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
	print("[DEEP5] procedural surface textures ready (distance-culled decals)")
end)()

----------------------------------------------------------------------
-- DEEP-H HOW TO PLAY (Trash was the only sibling without one):
-- glossy chunky button + responsive card + dim backdrop, Esc/GOT IT
-- close. Verb text matches the real verb (click trash, click bin).
----------------------------------------------------------------------
;(function()
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	if not player then return end
	local guiParent = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 5)
	if not guiParent or guiParent:FindFirstChild("DeepUI") then return end
	local gui = Instance.new("ScreenGui"); gui.Name = "DeepUI"; gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false; gui.Parent = guiParent
	local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o end
	local function stroke(o, col, th) local st = Instance.new("UIStroke"); st.Color = col; st.Thickness = th or 3; st.Parent = o end
	local function gloss(o, top, bottom)
		-- SPARKLE GLOSS (how-to family): gradient angle + sparkle seeded
		-- by name, so button/card/close never share one overlay.
		o.BorderSizePixel = 0
		local key = o.Name or ""
		local seed = 43
		for i = 1, #key do seed = (seed * 31 + string.byte(key, i)) % 997 end
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(top, bottom); g.Rotation = 70 + seed % 41; g.Parent = o
		local dia = Instance.new("Frame"); dia.Name = "CleanSparkle"
		local ds = 11 + seed % 7
		dia.Size = UDim2.fromOffset(ds, ds)
		dia.Position = UDim2.new(0.05 + (seed % 18) / 100, 0, 0, 5 + seed % 5)
		dia.Rotation = 38 + seed % 15
		dia.BackgroundColor3 = Color3.fromRGB(220, 255, 235)
		dia.BackgroundTransparency = 0.42; dia.BorderSizePixel = 0; dia.Active = false
		dia.ZIndex = (o.ZIndex or 1) + 1; dia.Parent = o; corner(dia, 3)
		local dot = Instance.new("Frame"); dot.Name = "SparkleDot"
		dot.Size = UDim2.fromOffset(6 + seed % 6, 6 + seed % 6)
		dot.Position = UDim2.new(0.80 + (seed % 12) / 100, 0, 0, 5 + seed % 7)
		dot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		dot.BackgroundTransparency = 0.5; dot.BorderSizePixel = 0; dot.Active = false
		dot.ZIndex = (o.ZIndex or 1) + 1; dot.Parent = o; corner(dot, 99)
	end
	local backdrop = Instance.new("Frame"); backdrop.Name = "DeepHowToBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1); backdrop.BackgroundColor3 = Color3.fromRGB(10, 18, 26)
	backdrop.BackgroundTransparency = 0.45; backdrop.BorderSizePixel = 0
	backdrop.Visible = false; backdrop.Parent = gui
	local btn = Instance.new("TextButton"); btn.Name = "DeepHowToBtn"
	btn.Size = UDim2.fromOffset(196, 56); btn.Position = UDim2.new(0, 18, 1, -150)
	btn.BackgroundColor3 = Color3.fromRGB(46, 190, 96); btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBlack; btn.TextSize = 20; btn.Text = "HOW TO PLAY"
	btn.TextStrokeTransparency = 0.55; btn.AutoButtonColor = true; btn.Parent = gui
	corner(btn, 16); stroke(btn, Color3.fromRGB(18, 34, 24), 3)
	buttonArt(btn, "HOW TO PLAY")
	local card = Instance.new("Frame"); card.Name = "DeepHowToCard"; card.Visible = false
	card.Size = UDim2.new(0.94, 0, 0.86, 0); card.AnchorPoint = Vector2.new(0.5, 0.5)
	local cap = Instance.new("UISizeConstraint"); cap.MaxSize = Vector2.new(520, 430); cap.Parent = card
	card.Position = UDim2.fromScale(0.5, 0.5); card.BackgroundColor3 = Color3.fromRGB(22, 44, 34)
	card.Parent = gui; corner(card, 20); stroke(card, Color3.fromRGB(255, 210, 84), 4)
	gloss(card, Color3.fromRGB(34, 72, 54), Color3.fromRGB(16, 36, 28))
	local head = Instance.new("TextLabel"); head.Size = UDim2.new(1, -24, 0, 52)
	head.Position = UDim2.fromOffset(12, 10); head.BackgroundTransparency = 1
	head.Font = Enum.Font.GothamBlack; head.TextSize = 26; head.TextColor3 = Color3.fromRGB(255, 222, 110)
	head.TextStrokeTransparency = 0.6; head.Text = "TRASH CLEANUP - HOW TO PLAY"; head.Parent = card
	local body = Instance.new("TextLabel"); body.Size = UDim2.new(1, -36, 0, 250)
	body.Position = UDim2.fromOffset(18, 68); body.BackgroundTransparency = 1
	body.Font = Enum.Font.GothamBold; body.TextSize = 19; body.TextColor3 = Color3.fromRGB(245, 250, 238)
	body.TextWrapped = true; body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextYAlignment = Enum.TextYAlignment.Top
	body.Text = table.concat({
		"1. GEAR SHOP Longer Grabber (50 starter coins) first, then TAKE A JOB (right) pick a route.",
		"2. Then LEFT-CLICK a piece of trash to grab it (click where",
		"    your mouse points - the claw reaches it).",
		"3. LEFT-CLICK the matching colour bin to sort it.",
		"    Wrong bin = no pay. Golden trash = big bonus!",
		"4. Hold E at signs. Green arrows point at the nearest trash/bin.",
		"5. Keys: J jobs, B shop, H this card, Shift sprint.",
		"6. WORKERS (left rail) hires/manages crew: HIRE / ASSIGN /",
		"    FIRE with the big clear buttons. Esc closes panels.",
	}, "\n")
	body.Parent = card
	local close = Instance.new("TextButton"); close.Name = "DeepHowToClose"
	close.Size = UDim2.fromOffset(210, 56); close.AnchorPoint = Vector2.new(0.5, 1)
	close.Position = UDim2.new(0.5, 0, 1, -16); close.BackgroundColor3 = Color3.fromRGB(46, 190, 96)
	close.TextColor3 = Color3.fromRGB(255, 255, 255); close.Font = Enum.Font.GothamBlack
	close.TextSize = 22; close.Text = "GOT IT - GO!"; close.TextStrokeTransparency = 0.55
	close.Parent = card; corner(close, 16); stroke(close, Color3.fromRGB(18, 34, 24), 3)
	buttonArt(close, "GOT IT")
	local function setCard(open) card.Visible = open; backdrop.Visible = open end
	btn.Activated:Connect(function() -- one modal (Leaf parity)
		local open = not card.Visible
		if open then local pg = player:FindFirstChildOfClass("PlayerGui")
			if pg then for _, d in ipairs(pg:GetDescendants()) do
				if d.Name == "JobsPanel" or d.Name == "ShopPanel" or d.Name == "TrophyPanel"
					or d.Name == "CrewPanel" or d.Name == "SettingsPanel"
					or d.Name == "WorkBWorkerPanel" or d.Name == "WorkBDialogue" then d.Visible = false end
			end end
		end
		setCard(open)
	end)
	close.Activated:Connect(function() setCard(false) end)
	backdrop.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then setCard(false) end
	end)
	local UIS = game:GetService("UserInputService")
	if UIS.InputBegan then
		UIS.InputBegan:Connect(function(input, processed)
			if input.KeyCode == Enum.KeyCode.Escape and card.Visible then setCard(false)
			elseif not processed and input.KeyCode == Enum.KeyCode.H then setCard(not card.Visible) end -- DEEP-I; typing h in search/chat must not toggle
		end)
	end
	print("[DeepUI] trash how-to button/card ready")
end)()


-- crewB next-goal HUD: always-on amber route tag (punched hole, matte,
-- own design - no gloss template). Cheapest next upgrade + cost +
-- coin progress; READY state when affordable. Polish excluded.
do
	local tag = Instance.new("Frame"); tag.Name = "NextGoalHUD"
	tag.Size = UDim2.fromOffset(330, 56); tag.Position = UDim2.new(0, 14, 1, -124)
	tag.BackgroundColor3 = Color3.fromRGB(196, 128, 32); tag.BorderSizePixel = 0
	tag.Rotation = -2; tag.ZIndex = 40; tag.Parent = gui
	local hole = Instance.new("Frame"); hole.Size = UDim2.fromOffset(16, 16)
	hole.Position = UDim2.fromOffset(8, 20); hole.BackgroundColor3 = Color3.fromRGB(70, 48, 18)
	hole.BorderSizePixel = 0; hole.ZIndex = 41; hole.Parent = tag
	local hc = Instance.new("UICorner"); hc.CornerRadius = UDim.new(1, 0); hc.Parent = hole
	local lbl = Instance.new("TextLabel"); lbl.Name = "NextGoalText"
	lbl.Size = UDim2.fromOffset(288, 26); lbl.Position = UDim2.fromOffset(34, 7)
	lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 15
	lbl.TextColor3 = Color3.fromRGB(255, 250, 235); lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd; lbl.ZIndex = 42; lbl.Parent = tag
	lbl.Text = "NEXT: Longer Grabber - 50 coins"
	local barBg = Instance.new("Frame"); barBg.Size = UDim2.fromOffset(288, 9)
	barBg.Position = UDim2.fromOffset(34, 38); barBg.BackgroundColor3 = Color3.fromRGB(96, 62, 16)
	barBg.BorderSizePixel = 0; barBg.ZIndex = 41; barBg.Parent = tag
	local bar = Instance.new("Frame"); bar.Size = UDim2.fromScale(0, 1)
	bar.BackgroundColor3 = Color3.fromRGB(64, 210, 130); bar.BorderSizePixel = 0
	bar.ZIndex = 42; bar.Parent = barBg
	task.spawn(function()
		while true do
			task.wait(0.3)
			local coins = (state and state.coins) or 0
			local bestName, bestPrice = nil, nil
			if state and state.upgrades then
				for id, u in pairs(state.upgrades) do
					if id ~= "polish" and type(u) == "table" and type(u.price) == "number"
						and (not bestPrice or u.price < bestPrice) then
						bestName, bestPrice = u.label or id, u.price
					end
				end
			end
			if bestPrice then
				local ready = coins >= bestPrice
				lbl.Text = (ready and "READY - buy " or "NEXT: ") .. bestName .. " - " .. bestPrice
					.. " coins (" .. coins .. "/" .. bestPrice .. ")"
				bar.Size = UDim2.fromScale(math.clamp(coins / math.max(bestPrice, 1), 0, 1), 1)
				bar.BackgroundColor3 = ready and Color3.fromRGB(120, 255, 160) or Color3.fromRGB(64, 210, 130)
			else
				lbl.Text = "All gear maxed - chase tips + prestige"
				bar.Size = UDim2.fromScale(1, 1)
			end
		end
	end)
end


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
