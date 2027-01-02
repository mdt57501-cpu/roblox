-- Soap Factory Tycoon -- client: playful chunky UI (awning shop, cards,
-- drawn icons, currency pills), LMB core, hold-E prompts. No plain text buttons.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local player = Players.LocalPlayer
local remotes = (function() -- STATE-SAFETY v1: prefer the complete SoapRemotes folder
	-- Duplicate folders (stale place / script re-run) made
	-- WaitForChild bind the wrong one and state never arrived.
	-- Poll briefly for the folder holding every required remote;
	-- fall back to the most complete one seen.
	local required = { "State", "Action", "Toast" }
	local deadline = os.clock() + 15
	local best, bestScore, polls = nil, -1, 0
	while true do
		polls += 1
		for _, c in ipairs(RS:GetChildren()) do
			if c.Name == "SoapRemotes" and c:IsA("Folder") then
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
		for _, c in ipairs(RS:GetChildren()) do
			if c.Name == "SoapRemotes" and c:IsA("Folder") then
				local score = 0
				for _, n in ipairs(required) do if c:FindFirstChild(n) then score += 1 end end
				if score > bestScore then best, bestScore = c, score end
			end
		end
	end
	return best or RS:WaitForChild("SoapRemotes")
end)()
local StateR, ActionR, ToastR = remotes:WaitForChild("State"), remotes:WaitForChild("Action"), remotes:WaitForChild("Toast")

local STATIONS = {
	{ id="table", name="Work Table", cost=32, desc="Faster hands +25%", tag="START", col={255,170,0}, icon="table" },
	{ id="press", name="Soap Press", cost=250, desc="Click: +2 bars", tag="BEST", col={255,92,92}, icon="press" },
	{ id="conveyor", name="Conveyor Belt", cost=1500, desc="+0.25 bars/sec", tag="HOT", col={0,191,178}, icon="belt" },
	{ id="mixer", name="Bubble Mixer", cost=4000, desc="+60% bar value", col={64,196,255}, icon="tank" },
	{ id="mold", name="Auto Mold Line", cost=9000, desc="+0.6 bars/sec", col={0,191,178}, icon="mold" },
	{ id="scent", name="Scent Lab", cost=20000, desc="+100% bar value", tag="BEST", col={255,110,199}, icon="flask" },
	{ id="garden", name="Botanical Garden", cost=40000, desc="Area +value +auto", col={72,230,160}, icon="flower" },
	{ id="pack", name="Packaging Hall", cost=80000, desc="Wrapped bars, big auto", col={255,140,0}, icon="box" },
	{ id="store", name="Storefront", cost=160000, desc="+value +auto, +storage", tag="HOT", col={255,92,92}, icon="shop" },
	{ id="truck", name="Delivery Truck", cost=320000, desc="Parked truck, +3.0 bars/sec", col={139,92,246}, icon="truck" },
	{ id="rooftop", name="Rooftop Spa Deck", cost=640000, desc="Luxury soap lounge", col={255,201,40}, icon="spa" },
}
local WORKER_COST = {3000,9000,25000,60000,140000}
local QUESTS = {
	{ id="press25", name="Make 25 bars by hand", goal=25, reward=150, field="pressed" },
	{ id="sell100", name="Sell 100 bars", goal=100, reward=600, field="sold" },
	{ id="earn5k", name="Earn $5,000", goal=5000, reward=1500, field="earned" },
	{ id="press500", name="Make 500 bars", goal=500, reward=4000, field="pressed" },
	{ id="earn50k", name="Earn $50,000", goal=50000, reward=12000, field="earned" },
}
local function C(r,g,b) return Color3.fromRGB(r,g,b) end
local INK, WHITE = C(38,32,72), C(255,255,255)
local gui = Instance.new("ScreenGui"); gui.Name="SoapGui"; gui.ResetOnSpawn=false
gui.Parent = player:WaitForChild("PlayerGui")

-- chunky frame: dark outline + drop shadow + optional gradient.
-- ROOT CAUSE of Bobby's spawn black box (2026-12-31): the shadow used
-- to be parented to `parent` as a SIBLING of the face, so
-- panel.Visible=false hid the panel but left its 0.56x0.72 dark
-- shadow on screen -- shop+quests+settings shadows stacked into one
-- huge translucent black box. Fix: a transparent container owns
-- shadow + face + all children callers add, so Visible toggles the
-- whole thing. Returns container, shadow, face.
local function frame(parent,x,y,w,h,color,radius,gradTo)
	local wrap=Instance.new("Frame"); wrap.Name="ChunkyFrame"
	wrap.Position=UDim2.new(x,0,y,0); wrap.Size=UDim2.new(w,0,h,0)
	wrap.BackgroundTransparency=1; wrap.BorderSizePixel=0; wrap.Parent=parent
	if parent==gui and w>0.02 then -- ultrawide: cap scale-grown HUD
		local cap=Instance.new("UISizeConstraint")
		cap.MaxSize=Vector2.new(w*1700,h*950); cap.Parent=wrap
	end
	local sh=Instance.new("Frame"); sh.Name="Shadow"
	sh.Position=UDim2.new(0,0,0,7); sh.Size=UDim2.new(1,0,1,0)
	sh.BackgroundColor3=C(20,16,48); sh.BackgroundTransparency=0.45; sh.BorderSizePixel=0; sh.Parent=wrap
	local sc=Instance.new("UICorner"); sc.CornerRadius=UDim.new(0,radius or 14); sc.Parent=sh
	local f=Instance.new("Frame"); f.Name="Face"
	f.Position=UDim2.new(0,0,0,0); f.Size=UDim2.new(1,0,1,0)
	f.BackgroundColor3=color; f.BorderSizePixel=0; f.Parent=wrap
	local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,radius or 14); c.Parent=f
	local s=Instance.new("UIStroke"); s.Thickness=3.5; s.Color=INK; s.Parent=f
	if gradTo then
		local g=Instance.new("UIGradient"); g.Color=ColorSequence.new(color,gradTo)
		g.Rotation=90; g.Parent=f
	end
	-- Themed gloss built into the face (Bobby: no uniform diagonal
	-- streak / identical sheen): seeded bubble cluster, foam scallops,
	-- sparkle, or soap-bar shine, + bottom shade. Pills/cards only.
	if w>0.09 and h>0.028 then
		f.ClipsDescendants=true
		local seed=math.floor(color.R*255)+math.floor(color.G*141)+math.floor(color.B*67)+math.floor(x*100)+math.floor(y*53)
		local function shape(sx,sy,px,py,col,transp)
			local g=Instance.new("Frame"); g.Name="ThemedGloss"
			g.Position=UDim2.new(px,0,py,0); g.Size=UDim2.new(sx,0,sy,0)
			g.BackgroundColor3=col; g.BackgroundTransparency=transp
			g.BorderSizePixel=0; g.Active=false; g.Parent=f
			local gc=Instance.new("UICorner"); gc.CornerRadius=UDim.new(0.5,0); gc.Parent=g
		end
		local j=(seed%8)/100
		if seed%4==0 then -- bubble cluster
			shape(0.13,0.30,0.05+j,0.07,WHITE,0.55); shape(0.09,0.20,0.17+j,0.04,C(220,250,255),0.62)
			shape(0.06,0.13,0.12+j,0.34,WHITE,0.68)
		elseif seed%4==1 then -- foam scallops
			for k=0,3 do shape(0.14,0.20,0.10+k*0.20+j,0.03,C(240,255,255),0.66) end
		elseif seed%4==2 then -- sparkle plus, right
			shape(0.16,0.07,0.78-j,0.16,WHITE,0.5); shape(0.05,0.26,0.835-j,0.05,WHITE,0.5)
		else -- soap-bar shine dot + dash
			shape(0.10,0.22,0.82-j,0.07,C(255,240,250),0.52); shape(0.26,0.08,0.52-j,0.14,WHITE,0.68)
		end
		local shade=Instance.new("Frame"); shade.Name="BottomShade"
		shade.Position=UDim2.new(0.03,0,0.82,0); shade.Size=UDim2.new(0.94,0,0.15,0)
		shade.BackgroundColor3=C(20,16,48); shade.BackgroundTransparency=0.78; shade.BorderSizePixel=0; shade.Parent=f
		local scc=Instance.new("UICorner"); scc.CornerRadius=UDim.new(0,10); scc.Parent=shade
	end
	return wrap, sh, f
end
local function label(parent,text,x,y,w,h,size,color,align)
	local t=Instance.new("TextLabel"); t.Position=UDim2.new(x,0,y,0); t.Size=UDim2.new(w,0,h,0)
	t.BackgroundTransparency=1; t.Text=text; t.TextColor3=color or WHITE
	t.Font=Enum.Font.GothamBlack; t.TextSize=size or 20
	t.TextXAlignment=align or Enum.TextXAlignment.Center; t.TextWrapped=true
	t.TextStrokeColor3=INK; t.TextStrokeTransparency=0.28; t.Parent=parent
	return t
end
-- drawn icon (shapes, no emoji): kind -> simple bold silhouette in a box
local function icon(parent,kind,x,y,size,color)
	local box=Instance.new("Frame"); box.Position=UDim2.new(x,0,y,0); box.Size=UDim2.new(size,0,size*1.6,0)
	box.BackgroundTransparency=1; box.Parent=parent
	local function sh(sx,sy,px,py,col,round)
		local f=Instance.new("Frame"); f.Position=UDim2.new(px,0,py,0); f.Size=UDim2.new(sx,0,sy,0)
		f.BackgroundColor3=col; f.BorderSizePixel=0; f.Parent=box
		local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,round or 4); c.Parent=f
		local s=Instance.new("UIStroke"); s.Thickness=2.5; s.Color=INK; s.Parent=f
		return f
	end
	if kind=="cart" then
		sh(0.72,0.5,0.14,0.08,color,6); sh(0.16,0.34,0.02,0.0,INK,4)
		sh(0.2,0.2,0.2,0.72,INK,99); sh(0.2,0.2,0.62,0.72,INK,99)
	elseif kind=="star" then
		local t=label(box,"★",0,-0.12,1,1.1,34,color); t.TextStrokeTransparency=0.2
	elseif kind=="gear" then
		local t=label(box,"⚙",0,-0.12,1,1.1,34,color); t.TextStrokeTransparency=0.2
	elseif kind=="money" then
		-- detailed coin stack: 3 shaded coins, rims, $ , gloss dot
		for i=0,2 do
			sh(0.78,0.30,0.11,0.52-i*0.17,C(214,150,32),99)
			sh(0.78,0.24,0.11,0.47-i*0.17,C(255,205,64),99)
			sh(0.60,0.15,0.20,0.50-i*0.17,C(255,232,140),99)
		end
		label(box,"$",0.11,0.02,0.78,0.5,20,C(160,100,20))
		sh(0.16,0.10,0.28,0.16,WHITE,99)
	elseif kind=="soap" then
		sh(0.88,0.54,0.06,0.34,C(190,90,150),16) -- shaded base edge
		sh(0.88,0.5,0.06,0.24,color,16)
		sh(0.5,0.22,0.25,0.36,WHITE,10)
		sh(0.30,0.12,0.16,0.30,WHITE,99) -- gloss streak
		sh(0.20,0.20,0.68,0.06,C(220,250,255),99) -- bubble
		sh(0.13,0.13,0.86,0.20,C(220,250,255),99)
	elseif kind=="table" then
		sh(0.95,0.22,0.02,0.25,color,5); sh(0.16,0.55,0.1,0.47,INK,3); sh(0.16,0.55,0.74,0.47,INK,3)
	elseif kind=="press" then
		sh(0.8,0.25,0.1,0.05,color,5); sh(0.5,0.35,0.25,0.35,WHITE,5); sh(0.9,0.22,0.05,0.78,INK,5)
	elseif kind=="belt" then
		sh(0.95,0.3,0.02,0.4,color,8); sh(0.22,0.22,0.1,0.72,INK,99); sh(0.22,0.22,0.68,0.72,INK,99)
		sh(0.4,0.25,0.3,0.08,C(255,150,205),8)
	elseif kind=="tank" then
		sh(0.62,0.85,0.19,0.08,color,16); sh(0.62,0.3,0.19,0.08,C(190,245,255),16)
	elseif kind=="mold" then
		sh(0.9,0.6,0.05,0.25,color,8)
		for i=0,2 do sh(0.2,0.35,0.14+i*0.28,0.38,WHITE,5) end
	elseif kind=="flask" then
		sh(0.3,0.35,0.35,0.02,WHITE,4); sh(0.75,0.6,0.12,0.38,color,18)
	elseif kind=="flower" then
		for i=0,4 do local a=i/5*6.283; sh(0.34,0.34,0.33+math.cos(a)*0.28,0.18+math.sin(a)*0.24,color,99) end
		sh(0.3,0.3,0.35,0.3,C(255,225,90),99); sh(0.14,0.4,0.43,0.62,C(46,190,110),4)
	elseif kind=="box" then
		sh(0.85,0.7,0.07,0.22,color,6); sh(0.85,0.2,0.07,0.22,C(255,225,90),4); sh(0.2,0.7,0.4,0.22,C(255,225,90),3)
	elseif kind=="shop" then
		for i=0,3 do sh(0.24,0.3,0.02+i*0.24,0.05,(i%2==0) and color or WHITE,6) end
		sh(0.85,0.55,0.07,0.4,C(255,244,214),6); sh(0.35,0.4,0.32,0.52,color,5)
	elseif kind=="truck" then
		sh(0.58,0.55,0.02,0.18,color,6); sh(0.34,0.42,0.62,0.31,C(255,201,40),6)
		sh(0.22,0.22,0.12,0.74,INK,99); sh(0.22,0.22,0.66,0.74,INK,99)
	elseif kind=="spa" then
		sh(0.9,0.45,0.05,0.45,color,18); sh(0.3,0.3,0.2,0.08,C(190,245,255),99); sh(0.24,0.24,0.55,0.16,WHITE,99)
	else
		sh(0.8,0.8,0.1,0.1,color,12)
	end
	return box
end
local function button(parent,text,iconKind,x,y,w,h,color,gradTo,fn)
	local b=Instance.new("TextButton"); b.Position=UDim2.new(x,0,y,0); b.Size=UDim2.new(w,0,h,0)
	b.BackgroundColor3=color; b.Text=""; b.BorderSizePixel=0; b.AutoButtonColor=false; b.Parent=parent
	if parent==gui then
		local cap=Instance.new("UISizeConstraint")
		cap.MaxSize=Vector2.new(w*1700,h*950); cap.Parent=b
	end
	local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,16); c.Parent=b
	local s=Instance.new("UIStroke"); s.Thickness=3.5; s.Color=INK; s.Parent=b
	local g=Instance.new("UIGradient"); g.Color=ColorSequence.new(gradTo or color,color); g.Rotation=90; g.Parent=b
	-- Themed gloss seeded by label (bubbles / foam / sparkle / shine);
	-- no diagonal streak, no identical sheen (Bobby).
	b.ClipsDescendants=true
	local seed=0
	for i=1,#text do seed+=string.byte(text,i)*(i+2) end
	g.Rotation=68+(seed%5)*11
	local function shape(sx,sy,px,py,col,transp)
		local f=Instance.new("Frame"); f.Name="ThemedGloss"
		f.Position=UDim2.new(px,0,py,0); f.Size=UDim2.new(sx,0,sy,0)
		f.BackgroundColor3=col; f.BackgroundTransparency=transp
		f.BorderSizePixel=0; f.Active=false; f.Parent=b
		local fc=Instance.new("UICorner"); fc.CornerRadius=UDim.new(0.5,0); fc.Parent=f
	end
	local j=(seed%9)/100
	local variant=seed%4
	if variant==0 then
		shape(0.14,0.32,0.05+j,0.07,WHITE,0.5); shape(0.09,0.20,0.18+j,0.04,C(220,250,255),0.6)
		shape(0.06,0.13,0.13+j,0.36,WHITE,0.65)
	elseif variant==1 then
		for k=0,3 do shape(0.15,0.20,0.12+k*0.20+j,0.03,C(242,255,255),0.62) end
	elseif variant==2 then
		shape(0.17,0.08,0.76-j,0.15,WHITE,0.48); shape(0.055,0.28,0.82-j,0.04,WHITE,0.48)
	else
		shape(0.11,0.24,0.82-j,0.06,C(255,242,252),0.5); shape(0.28,0.09,0.50-j,0.13,WHITE,0.66)
	end
	local bshade=Instance.new("Frame"); bshade.Name="BottomShade"
	bshade.Position=UDim2.new(0.03,0,0.84,0); bshade.Size=UDim2.new(0.94,0,0.13,0)
	bshade.BackgroundColor3=C(20,16,48); bshade.BackgroundTransparency=0.76; bshade.BorderSizePixel=0; bshade.Parent=b
	local bsc=Instance.new("UICorner"); bsc.CornerRadius=UDim.new(0,10); bsc.Parent=bshade
	if iconKind then icon(b,iconKind,0.05,0.14,0.24,WHITE) end
	local t=label(b,text,iconKind and 0.30 or 0.04,0.06,iconKind and 0.66 or 0.92,0.88,20,WHITE)
	t.TextStrokeTransparency=0.15
	b.MouseButton1Click:Connect(fn)
	b.MouseEnter:Connect(function() b.Size=UDim2.new(w*1.03,0,h*1.06,0) end)
	b.MouseLeave:Connect(function() b.Size=UDim2.new(w,0,h,0) end)
	return b,t
end

-- currency pills with + buttons (top-left, clear of Roblox topbar)
local function pill(y,iconKind,color,outer,outerHi)
	-- RoCode pill bar: bright glossy outer pill, dark inner capsule,
	-- shaded icon overlapping the left rim, chunky green + button.
	local p=frame(gui,0.015,y,0.205,0.058,outer,99,outerHi)
	local inner=frame(p,0.20,0.16,0.60,0.68,C(38,32,72),99,C(64,54,120))
	icon(p,iconKind,0.015,-0.06,0.185,color)
	local t=label(inner,"0",0.08,0.02,0.88,0.96,20,WHITE,Enum.TextXAlignment.Left)
	local plus=button(p,"+",nil,0.835,0.10,0.145,0.80,C(46,205,110),C(140,255,180),function() end)
	plus.TextSize=20
	return t,plus
end
local cashL,cashPlus = pill(0.075,"money",C(255,225,90),C(46,205,110),C(140,255,180))
local barsL,barsPlus = pill(0.14,"soap",C(255,150,205),C(255,110,199),C(255,190,235))
-- Generated UI icons (plugin -> ReplicatedStorage/MuseTextures).
-- ImageLabels cover drawn pill icons when present; drawn = fallback.
do
	local function texIcon(name,x,y)
		local img=Instance.new("ImageLabel"); img.Name=name.."Image"
		img.Position=UDim2.new(x,0,y,0); img.Size=UDim2.new(0.040,0,0.066,0)
		img.BackgroundTransparency=1; img.BorderSizePixel=0; img.Visible=false
		img.ZIndex=5; img.Parent=gui
		local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0.25,0); c.Parent=img
		local function apply()
			-- base-name version-agnostic: bare/_v1.._v4, highest wins,
			-- every duplicate MuseTextures folder scanned
			local v=nil
			do
				local base=string.gsub(name,"_v%d+$",""); local bestVer=-1
				for _,folder in ipairs(RS:GetChildren()) do if folder.Name=="MuseTextures" then
				for _,child in ipairs(folder:GetChildren()) do
					local ver=nil
					if child.Name==base then ver=0
					elseif string.sub(child.Name,1,#base+2)==base.."_v" then
						local digits=string.sub(child.Name,#base+3)
						if string.match(digits,"^%d+$") then ver=tonumber(digits) end
					end
					if ver and ver>bestVer and type(child.Value)=="string" and child.Value~="" then v,bestVer=child,ver end
				end
				end end
			end
			if v and type(v.Value)=="string" and v.Value~="" then
				img.Image=v.Value; img.Visible=true
			else img.Visible=false end
		end
		apply()
		RS.ChildAdded:Connect(function(ch)
			if ch.Name=="MuseTextures" then ch.ChildAdded:Connect(apply); apply() end
		end)
		local f0=RS:FindFirstChild("MuseTextures")
		if f0 then f0.ChildAdded:Connect(apply) end
	end
	texIcon("UI_CoinStackIcon",0.017,0.070) -- detailed coin stack; UI_CoinIcon wired by tail scan fallback
	texIcon("UI_SoapIcon",0.017,0.135)
end
local lvlPill=frame(gui,0.015,0.205,0.205,0.048,C(139,92,246),99,C(190,140,255))
local lvlInner=frame(lvlPill,0.20,0.16,0.74,0.68,C(38,32,72),99,C(64,54,120))
icon(lvlPill,"star",0.015,-0.02,0.17,C(255,225,90))
local lvlL=label(lvlInner,"Lv 1",0.08,0.02,0.88,0.96,16,WHITE,Enum.TextXAlignment.Left)
local xpBack=frame(gui,0.015,0.258,0.20,0.02,C(38,48,92),8)
local xpFill=frame(xpBack,0,0,0.04,1,C(72,230,160),8,C(160,255,205))
label(xpBack,"XP",0.05,-0.55,0.9,2.1,11,C(190,255,220),Enum.TextXAlignment.Left)

-- tutorial step card (top-center, chunky)
local tut=frame(gui,0.32,0.02,0.36,0.105,C(255,92,92),18,C(255,150,120))
icon(tut,"star",0.02,0.16,0.11,C(255,225,90))
local tutL=label(tut,"STEP 1: MIX the bowl!",0.15,0.08,0.82,0.84,20,WHITE,Enum.TextXAlignment.Left)
tut.Visible=false -- DEEP ROUND: one objective only (top-right card)
-- toast
local toastF=frame(gui,0.30,0.80,0.40,0.065,C(255,201,40),18,C(255,235,150)); toastF.Visible=false
icon(toastF,"soap",0.02,0.14,0.09,C(255,110,199))
local toastL=label(toastF,"",0.13,0.05,0.84,0.9,17,C(90,50,10))
local toastUntil=0
ToastR.OnClientEvent:Connect(function(msg) toastL.Text=msg; toastF.Visible=true; toastUntil=os.clock()+3.4 end)

-- contextual big action button (verb evolves hand -> press)
local actionBtn,actionLbl = button(gui,"MIX!","soap",0.795,0.68,0.19,0.115,C(255,92,92),C(255,160,120),function() end)
-- verb colour language (unique to Soap): MIX sky / POUR teal /
-- CUT coral / SELL mint / PRESS purple, matching bench signs.
local VERB_COL = { ["MIX!"]={C(64,196,255),C(150,230,255)}, ["POUR!"]={C(0,191,178),C(90,240,220)},
	["CUT!"]={C(255,92,92),C(255,160,120)}, ["SELL!"]={C(46,205,110),C(140,255,180)},
	["PRESS!"]={C(139,92,246),C(190,140,255)} }
local function paintVerb()
	local pair = VERB_COL[actionLbl.Text]; if not pair then return end
	actionBtn.BackgroundColor3 = pair[1]
	local grad = actionBtn:FindFirstChildOfClass("UIGradient")
	if grad then grad.Color = ColorSequence.new(pair[2], pair[1]) end
end
local sellBtn = button(gui,"SELL ALL","money",0.795,0.81,0.19,0.09,C(0,191,178),C(90,240,220),function() ActionR:FireServer("sell") end)
local state=nil
local function verbFeel(btn,word)
	-- squash-pop the button, burst drawn bubbles, float the verb word
	local base=btn.Size
	btn.Size=UDim2.new(base.X.Scale*0.94,0,base.Y.Scale*0.88,0)
	task.delay(0.09,function() btn.Size=UDim2.new(base.X.Scale*1.05,0,base.Y.Scale*1.08,0) end)
	task.delay(0.2,function() btn.Size=base end)
	for i=1,7 do
		local b=Instance.new("Frame")
		local sz=14+((i*37)%22)
		b.Size=UDim2.fromOffset(sz,sz)
		b.Position=UDim2.new(0.86+((i*29)%10-5)*0.012,0,0.66,0)
		b.BackgroundColor3=({C(190,245,255),C(255,190,230),C(255,240,170)})[(i%3)+1]
		b.BackgroundTransparency=0.25; b.BorderSizePixel=0; b.Parent=gui
		local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,99); c.Parent=b
		local st2=Instance.new("UIStroke"); st2.Thickness=2; st2.Color=WHITE; st2.Transparency=0.4; st2.Parent=b
		task.spawn(function()
			for k=1,16 do
				b.Position=UDim2.new(b.Position.X.Scale+math.sin(k*0.7+i)*0.0015,0,b.Position.Y.Scale-0.012,0)
				b.BackgroundTransparency=0.25+k/22
				task.wait(0.03)
			end
			b:Destroy()
		end)
	end
	if word then
		local w=label(gui,word,0.80,0.58,0.18,0.07,30,C(255,225,90))
		task.spawn(function()
			for k=1,14 do w.Position=UDim2.new(0.80,0,0.58-k*0.008,0); w.TextTransparency=k/14; task.wait(0.03) end
			w:Destroy()
		end)
	end
end
sellBtn.MouseButton1Click:Connect(function() verbFeel(sellBtn,"+$") end)
actionBtn.MouseButton1Click:Connect(function()
	verbFeel(actionBtn,actionLbl.Text)
	if not state then return end
	if state.owned and state.owned.press and state.stage=="carry" then ActionR:FireServer("press")
	elseif state.stage=="mix" then ActionR:FireServer("mix")
	elseif state.stage=="pour" then ActionR:FireServer("pour")
	elseif state.stage=="cut" then ActionR:FireServer("cut")
	elseif state.owned and state.owned.press then ActionR:FireServer("press")
	else ActionR:FireServer("sell") end
end)

-- panels: awning header + cards
local function panel(title,iconKind)
	local p=frame(gui,0.5,0.5,0.56,0.72,C(255,238,214),20,C(255,220,190))
	p.AnchorPoint=Vector2.new(0.5,0.5)
	-- striped awning header
	for i=0,11 do
		local stripe=Instance.new("Frame"); stripe.Position=UDim2.new(i/12,0,0,0); stripe.Size=UDim2.new(1/12,0,0.11,0)
		stripe.BackgroundColor3=(i%2==0) and C(255,92,92) or WHITE; stripe.BorderSizePixel=0; stripe.Parent=p
		local sc=Instance.new("UICorner"); sc.CornerRadius=UDim.new(0,10); sc.Parent=stripe
		local scallop=Instance.new("Frame"); scallop.Position=UDim2.new(i/12,0,0.085,0)
		scallop.Size=UDim2.new(1/12,0,0.045,0); scallop.BorderSizePixel=0
		scallop.BackgroundColor3=stripe.BackgroundColor3; scallop.Parent=p
		local scc=Instance.new("UICorner"); scc.CornerRadius=UDim.new(0,99); scc.Parent=scallop
	end
	local signF=frame(p,0.30,0.015,0.40,0.085,C(255,201,40),14,C(255,230,130))
	label(signF,title,0.03,0.05,0.94,0.9,24,C(180,60,40))
	icon(p,iconKind,0.03,0.015,0.09,C(255,92,92))
	button(p,"✕",nil,0.915,0.015,0.065,0.085,C(255,92,92),C(255,150,120),function() p.Visible=false end)
	p.Visible=false
	return p
end
local shopP,questP,setP = panel("BUILD / EXPAND","cart"),panel("QUESTS","star"),panel("SETTINGS","gear")
local function fitPanels()
	local cam=workspace.CurrentCamera
	local vp=cam and cam.ViewportSize or Vector2.new(1280,720)
	local aspect=vp.X/math.max(vp.Y,1)
	local w,h=0.56,0.72
	if aspect<1.35 then w,h=0.94,0.90 elseif aspect<1.75 then w,h=0.78,0.84 end
	for _,pn in ipairs({shopP,questP,setP}) do pn.Size=UDim2.new(w,0,h,0) end
end
fitPanels()
local cam0=workspace.CurrentCamera
if cam0 then cam0:GetPropertyChangedSignal("ViewportSize"):Connect(fitPanels) end
local shopCards,questRows={},{}
for i,s in ipairs(STATIONS) do
	local col=(i-1)%2; local row=math.floor((i-1)/2)
	local card=frame(shopP,0.035+col*0.485,0.13+row*0.12,0.455,0.112,WHITE,16,C(255,248,235))
	local art=frame(card,0.03,0.08,0.30,0.84,C(s.col[1],s.col[2],s.col[3]),12)
	icon(art,s.icon,0.18,0.10,0.64,WHITE)
	label(card,s.name,0.36,0.04,0.60,0.34,16,INK,Enum.TextXAlignment.Left)
	label(card,s.desc,0.36,0.36,0.60,0.28,13,C(90,90,120),Enum.TextXAlignment.Left)
	if s.tag then
		local tag=frame(card,-0.02,-0.10,0.30,0.30,C(139,92,246),8)
		tag.Rotation=-10
		label(tag,s.tag,0,0.05,1,0.9,12,C(255,225,90))
	end
	local pricePill=frame(card,0.36,0.66,0.42,0.28,C(46,205,110),99,C(120,255,170))
	label(pricePill,"$ "..tostring(s.cost):reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,",""),0.05,0.02,0.9,0.96,15,WHITE)
	local b,bt=button(card,"BUY",nil,0.80,0.60,0.17,0.34,C(46,205,110),C(120,255,170),function()
		-- Crew D: BUILT/LOCKED rows are labels, not buttons that
		-- fire a server refusal. Sequential gate mirrors paint.
		if state and state.owned then
			if state.owned[s.id] then return end
			for _,st in ipairs(STATIONS) do
				if st.id==s.id then break end
				if not state.owned[st.id] then return end
			end
		end
		ActionR:FireServer("buy",s.id) end)
	bt.TextSize=14
	shopCards[s.id]={btn=b,lbl=bt,card=card}
end
local hireBtn,hireLbl=button(shopP,"HIRE +1 WORKER","star",0.035,0.865,0.455,0.075,C(139,92,246),C(190,140,255),function() ActionR:FireServer("hire") end)
local dailyBtn,dailyLbl=button(shopP,"DAILY +$250","money",0.52,0.865,0.445,0.075,C(255,170,0),C(255,215,90),function() ActionR:FireServer("daily") end)
for i,q in ipairs(QUESTS) do
	local y=0.14+(i-1)*0.125
	local rowF=frame(questP,0.04,y,0.92,0.11,WHITE,16,C(255,248,235))
	icon(rowF,"star",0.02,0.12,0.09,C(255,201,40))
	local nm=label(rowF,q.name,0.13,0.08,0.52,0.84,16,INK,Enum.TextXAlignment.Left)
	local b,bt=button(rowF,"CLAIM $"..q.reward,nil,0.70,0.18,0.26,0.64,C(46,205,110),C(120,255,170),function()
		if state and (state.questsDone[q.id] or (state[q.field] or 0)<q.goal) then return end
		ActionR:FireServer("quest",q.id) end)
	questRows[q.id]={name=nm,btn=b,lbl=bt}
end
local prestigeArmedAt=0
local prestigeBtn,prestigeBtnLbl=button(questP,"PRESTIGE  +25% value","star",0.04,0.79,0.92,0.085,C(255,110,199),C(255,170,225),function()
	-- Crew D: prestige resets the factory - two-tap confirm like
	-- Fishing/Logging/Car, never one accidental QUESTS click.
	local sinceP=state and math.max(0,(state.earned or 0)-(state.prestigeBase or 0)) or 0
	if sinceP<1000000 then toastL.Text="Prestige needs $1,000,000 earned since last prestige (you: $"..sinceP..")"
		toastF.Visible=true; toastUntil=os.clock()+3.4; return end
	if prestigeArmedAt>0 and os.clock()-prestigeArmedAt<4 then
		prestigeArmedAt=0; prestigeBtnLbl.Text="PRESTIGE  +25% value"
		ActionR:FireServer("prestige")
	else
		prestigeArmedAt=os.clock(); prestigeBtnLbl.Text="Tap again to CONFIRM factory reset!"
		task.delay(4,function() if prestigeArmedAt~=0 and os.clock()-prestigeArmedAt>=4 then
			prestigeArmedAt=0; prestigeBtnLbl.Text="PRESTIGE  +25% value" end end)
	end
end)
local prestigeLbl=label(questP,"Prestige: earn $1,000,000 since last prestige. Auto runs in-game only (no offline earnings).",0.04,0.89,0.92,0.08,13,C(90,90,120))
-- settings toggles
local settings={sound=true,trail=true} -- Crew D: MUSIC toggle removed (was fake: never read, no music)
local function toggleRow(y,name,key)
	local rowF=frame(setP,0.08,y,0.84,0.13,WHITE,16,C(255,248,235))
	label(rowF,name,0.05,0.1,0.55,0.8,18,INK,Enum.TextXAlignment.Left)
	local track,_,trackFace=frame(rowF,0.68,0.22,0.26,0.56,C(46,205,110),99)
	local knob=frame(track,0.55,0.08,0.40,0.84,WHITE,99)
	local hit=Instance.new("TextButton"); hit.Position=UDim2.new(0.68,0,0.22,0); hit.Size=UDim2.new(0.26,0,0.56,0)
	hit.BackgroundTransparency=1; hit.Text=""; hit.Parent=rowF
	hit.MouseButton1Click:Connect(function()
		settings[key]=not settings[key]
		trackFace.BackgroundColor3=settings[key] and C(46,205,110) or C(255,92,92)
		knob.Position=UDim2.new(settings[key] and 0.55 or 0.05,0,0.08,0)
	end)
end
toggleRow(0.18,"SOUND","sound"); toggleRow(0.36,"OBJECTIVE TRAIL","trail")
label(setP,"Hand-make soap: MIX → POUR → CUT → SELL. Buy stations in order to automate!",0.08,0.74,0.84,0.14,15,C(90,90,120))

-- one-modal: main panels never stack over the WORKERS overlay
local function closeWorkersOverlay()
	local pg=player:FindFirstChildOfClass("PlayerGui")
	if pg then for _,d in ipairs(pg:GetDescendants()) do
		if d.Name=="WorkerE_Manage" or d.Name=="WorkerE_Card"
			or d.Name=="WorkerE_Dialogue" or d.Name=="WorkerE_Hidden"
			or d.Name=="HowToCard" then d.Visible=false end -- Crew D one-modal
	end end
end
button(gui,"BUILD / EXPAND","cart",0.015,0.86,0.145,0.095,C(255,170,0),C(255,215,90),function() closeWorkersOverlay(); shopP.Visible=not shopP.Visible; questP.Visible=false; setP.Visible=false end)
button(gui,"QUESTS","star",0.17,0.86,0.145,0.095,C(139,92,246),C(190,140,255),function() closeWorkersOverlay(); questP.Visible=not questP.Visible; shopP.Visible=false; setP.Visible=false end)
button(gui,"","gear",0.925,0.075,0.06,0.075,C(64,196,255),C(150,230,255),function() closeWorkersOverlay(); setP.Visible=not setP.Visible; shopP.Visible=false; questP.Visible=false end)
cashPlus.MouseButton1Click:Connect(function() closeWorkersOverlay(); questP.Visible=false; setP.Visible=false; shopP.Visible=true end)
barsPlus.MouseButton1Click:Connect(function() closeWorkersOverlay(); shopP.Visible=false; setP.Visible=false; questP.Visible=true end)
local statsPill=frame(gui,0.015,0.775,0.30,0.055,C(0,191,178),99,C(110,245,230))
local statsL=label(statsPill,"Bar $8  Auto 0.0/s  Workers 0/5",0.04,0.08,0.92,0.84,14,WHITE,Enum.TextXAlignment.Left)

local function popup(text,color)
	local p=label(gui,text,0.44+math.random()*0.08,0.52,0.2,0.06,28,color)
	task.spawn(function()
		for i=1,20 do p.Position=UDim2.new(p.Position.X.Scale,0,p.Position.Y.Scale-0.009,0)
			p.TextTransparency=i/20; task.wait(0.04) end
		p:Destroy()
	end)
end
local lastCash,lastBars=nil,nil
StateR.OnClientEvent:Connect(function(s)
	if lastCash and s.cash>lastCash then popup("+$"..(s.cash-lastCash),C(120,255,160)) end
	if lastBars and s.bars>lastBars then popup("+"..(s.bars-lastBars).." soap",C(255,190,230)) end
	lastCash,lastBars=s.cash,s.bars; state=s
	cashL.Text="$"..s.cash; barsL.Text=s.bars.."/"..s.cap.." soap"
	lvlL.Text="★ Lv "..s.level.."   Prestige "..s.prestige
	xpFill.Size=UDim2.new(math.max(0.04,math.clamp(s.xp/s.xpNext,0,1)),0,1,0)
	statsL.Text="Bar $"..s.barValue.."  Auto "..string.format("%.1f",s.auto).."/s  Workers "..s.workers.."/5"
	-- tutorial + contextual verb
	local nextName="Work Table ($32)"
	for _,st in ipairs(STATIONS) do if not s.owned[st.id] then
		-- Crew D next-goal HUD: cheapest/next build + cost + READY
		nextName=st.name.." ($"..st.cost..")"..((s.cash or 0)>=st.cost and " - READY in BUILD" or " - need $"..(st.cost-(s.cash or 0)).." more")
		break end end
	if s.stage=="mix" then tutL.Text="STEP 1: MIX the bowl! ("..s.mix.."/"..(s.owned.table and 2 or 4)..")"; actionLbl.Text="MIX!"
	elseif s.stage=="pour" then tutL.Text="STEP 2: POUR into the mold!"; actionLbl.Text="POUR!"
	elseif s.stage=="cut" then tutL.Text="STEP 3: CUT the bars!"; actionLbl.Text="CUT!"
	elseif s.stage=="carry" then
		if s.owned.press then tutL.Text="SELL your soap, or CLICK the PRESS for more!"; actionLbl.Text="PRESS!"
		else tutL.Text="STEP 4: Carry crate to SELL SOAP!"; actionLbl.Text="SELL!" end
	else tutL.Text="Grow! Next: "..nextName; actionLbl.Text=s.owned.press and "PRESS!" or "MIX!" end
	if s.tutorial>=5 and s.stage=="mix" and s.owned.press then tutL.Text="Grow! Next: "..nextName end
	paintVerb()
	-- Crew-C next-3 shop: owned + next 3 builds (mirrors physical
	-- pads); later stations hidden, cards reflow. No 11-card wall.
	local prevOwned=true; local ahead=0; local slot=0
	for _,st in ipairs(STATIONS) do
		local r=shopCards[st.id]
		local isNext = prevOwned and not s.owned[st.id]
		if isNext then ahead+=1 end
		local show = s.owned[st.id] or (isNext and ahead<=3)
		r.card.Visible = show
		if show then
			local col=slot%2; local row=math.floor(slot/2); slot+=1
			r.card.Position=UDim2.new(0.035+col*0.485,0,0.13+row*0.12,0)
		end
		if s.owned[st.id] then r.lbl.Text="BUILT"; r.btn.BackgroundColor3=C(120,130,160)
		elseif not prevOwned then r.lbl.Text="LOCKED"; r.btn.BackgroundColor3=C(150,150,170)
		elseif s.cash>=st.cost then r.lbl.Text="BUY"; r.btn.BackgroundColor3=C(46,205,110)
		else r.lbl.Text="SAVE UP"; r.btn.BackgroundColor3=C(255,140,0) end
		prevOwned = prevOwned and s.owned[st.id]
	end
	-- Crew D blocker: hire/daily gates were invisible until the
	-- server toast refused the click (first BUILD open showed a
	-- $3,000 hire + $250 daily with no requirements). Label the
	-- gate + affordability up front; server still validates.
	if not (s.owned and s.owned.conveyor) then
		hireLbl.Text="WORKERS: need Conveyor first"; hireBtn.BackgroundColor3=C(150,150,170)
	elseif s.workers>=5 then
		hireLbl.Text="WORKERS FULL"; hireBtn.BackgroundColor3=C(120,130,160)
	else
		hireLbl.Text="HIRE +1 WORKER $"..WORKER_COST[s.workers+1]
		hireBtn.BackgroundColor3=(s.cash>=WORKER_COST[s.workers+1]) and C(139,92,246) or C(255,140,0)
	end
	if not (s.owned and s.owned.table) then
		dailyLbl.Text="DAILY: need Work Table"; dailyBtn.BackgroundColor3=C(150,150,170)
	elseif not s.dailyReady then
		dailyLbl.Text="DAILY claimed - tomorrow"; dailyBtn.BackgroundColor3=C(120,130,160)
	else
		dailyLbl.Text="DAILY +$250"; dailyBtn.BackgroundColor3=C(255,170,0)
	end
	-- Crew D UI: prestige progress + offline honesty (auto is
	-- in-game only; no offline earnings are promised or paid).
	local sinceP=math.max(0,(s.earned or 0)-(s.prestigeBase or 0))
	prestigeLbl.Text="Prestige: $"..sinceP.." / $1,000,000 since last prestige (+25% value). Auto runs in-game only - no offline earnings."
	for _,q in ipairs(QUESTS) do
		local r=questRows[q.id]; local prog=s[q.field]
		r.name.Text=q.name.."  ("..math.min(prog,q.goal).."/"..q.goal..")"
		if s.questsDone[q.id] then r.lbl.Text="DONE"; r.btn.BackgroundColor3=C(120,130,160)
		elseif prog>=q.goal then r.lbl.Text="CLAIM $"..q.reward; r.btn.BackgroundColor3=C(46,205,110)
		else r.lbl.Text="$"..q.reward; r.btn.BackgroundColor3=C(150,150,170) end
	end
end)
-- LMB click world targets (hand bench, press, sell, buy pads)
local mouse=player:GetMouse()
UIS.InputBegan:Connect(function(input,processed)
	if processed then return end
	-- DEEP-H: WorkerE dialogue/worker/manage panels were NOT in this guard
	-- (world clicks fired through them; Esc never closed them)
	local overlayOpen=false
	local playerGui=player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return end
	for _,d in ipairs(playerGui:GetDescendants()) do
		if d.Visible and (d.Name=="WorkerE_Dialogue" or d.Name=="WorkerE_Card" or d.Name=="WorkerE_Manage" or d.Name=="HowToCard") then overlayOpen=true end
	end
	if input.KeyCode==Enum.KeyCode.Escape then shopP.Visible=false; questP.Visible=false; setP.Visible=false; local hc=gui:FindFirstChild("HowToCard",true); if hc then hc.Visible=false end
		for _,d in ipairs(playerGui:GetDescendants()) do
			if d.Name=="WorkerE_Hidden" then d.Visible=false end
			if d.Name=="WorkerE_Dialogue" or d.Name=="WorkerE_Card" then d.Visible=false end
		end
		return end
	if shopP.Visible or questP.Visible or setP.Visible or overlayOpen then return end
	if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
		local t=mouse.Target
		if t then
			local act=t:GetAttribute("SoapAction")
			if act=="mix" or act=="pour" or act=="cut" or act=="press" or act=="sell" then ActionR:FireServer(act)
			elseif act=="buy" then ActionR:FireServer("buy",t:GetAttribute("SoapStation")) end
		end
	end
end)
-- objective bubble trail
local trail={}
for i=1,16 do
	local p=Instance.new("Part"); p.Shape=Enum.PartType.Ball; p.Size=Vector3.new(0.85,0.85,0.85)
	p.Color=C(255,225,90); p.Material=Enum.Material.SmoothPlastic; p.Anchored=true
	p.CanCollide=false; p.CanQuery=false; p.Parent=workspace; trail[i]=p
end
task.spawn(function()
	while true do
		task.wait(0.08)
		if os.clock()>toastUntil then toastF.Visible=false end
		local char=player.Character; local hrp=char and char:FindFirstChild("HumanoidRootPart")
		if false then -- bubble trail retired: green chevrons only (settings toggle gates them below)
			local ox=state.plotX
			local target
			if state.stage=="carry" then target=Vector3.new(ox,4,30)
			elseif state.tutorial>=5 and state.owned.press then target=Vector3.new(ox,5,-8)
			else target=Vector3.new(ox-6,5,-2) end
			for i,p in ipairs(trail) do
				local a=i/16
				p.Position=hrp.Position:Lerp(target,a)+Vector3.new(0,math.sin(os.clock()*4+i)*0.4,0)
				p.Transparency=0.1+a*0.55
			end
		else for _,p in ipairs(trail) do p.Transparency=1 end end
	end
end)

-- DEEP-I BLOCKER parity: soap had NO how-to (car/mining/fishing do) and
-- NO sound hooks. Glossy pill + hidden card (black-box rule: starts
-- Visible=false, in world-click guard + Esc above). Sound ids EMPTY
-- placeholders (no external assets); fill from Creator Store by ID.
local SND={mix="",pour="",cut="",sell="",buy="",pop=""}
local function playSnd(k)
 if not settings.sound or not SND[k] or SND[k]=="" then return end
 local s=Instance.new("Sound"); s.SoundId=SND[k]; s.Volume=0.5; s.Parent=gui
 s:Play(); task.delay(3,function() s:Destroy() end)
end
local howP=frame(gui,0.5,0.5,0.52,0.62,C(255,238,214),20,C(255,220,190))
howP.Name="HowToCard"; howP.AnchorPoint=Vector2.new(0.5,0.5); howP.Visible=false
label(howP,"HOW TO PLAY",0.05,0.03,0.9,0.11,26,C(180,60,40))
label(howP,"1  MIX the bowl, POUR the mold, CUT the bars (click / tap the bench, or the big button).\n\n2  Carry the crate to SELL SOAP. Hold E at buy pads + sell.\n\n3  Spend cash in BUILD / EXPAND: Work Table, then Soap Press, conveyor and more - hand work becomes automation.\n\n4  WORKERS hires/manages crew, claim QUESTS, prestige for +25% value. Follow the objective card + arrows.",0.07,0.16,0.86,0.68,17,C(70,60,110))
button(howP,"GOT IT!",nil,0.30,0.86,0.40,0.10,C(46,205,110),C(140,255,180),function() howP.Visible=false; playSnd("pop") end)
button(gui,"HOW TO PLAY","star",0.40,0.015,0.20,0.055,C(64,196,255),C(150,230,255),function()
 closeWorkersOverlay(); howP.Visible=not howP.Visible; shopP.Visible=false; questP.Visible=false; setP.Visible=false; playSnd("pop") end)
ActionR:FireServer("state")
print("[SoapTycoon] client ready")

-- ===== WORKER-E UI OVERLAY v1 =====
-- Reference-pattern pass (idea only): objective card top-right with step
-- count, dialogue box (portrait-free: name + typewriter + NEXT/SKIP), NPC /
-- worker stat card (stars, stat bars, match %, offer/leave), management
-- panel (tabs + search + role list + assign/track), left icon rail,
-- green arrow trail, minimap. Vibrant chunky, LMB + hold-E, no external
-- assets. BLACK-BOX RULE: every panel/card/dialogue/backdrop lives inside
-- ONE container that starts Visible=false, so nothing can strand on
-- screen at spawn. HUD (objective/rail/minimap) is intentional at spawn.
;(function()
	local CFG = {
		kind = "soap",
		accent = {255, 92, 92},
		accent2 = {255, 170, 120},
		objY = 128,
		railY = 252,
		tab1 = "MY FACTORY", -- retired Crew-C (BUILD / EXPAND is the station list)
		tab2 = "WORKERS",
		tab3 = "GOALS", -- retired Crew-C (QUESTS panel claims)
		panelTitle = "WORKERS - hire, assign, fire", -- Crew-C: one list per job
		panelFoot = "Click a card for stats • ASSIGN moves a hired worker to the next station (+0.55 bars/sec at their owned station, else +0.4; no wage) • M opens/closes",
		npcName = "Mina — Soap Maker",
		npcShort = "Mina",
		npcSeed = 7,
		roles = {"Mixer", "Presser", "Seller", "Packer"},
		objStart = "MIX the bowl",
		objSub = "Hand-make soap, then automate it",
		objWork = "Make",
		careerName = "Soap empire",
		crewHint = "WORKERS hires/manages crew. BUILD / EXPAND builds stations.",
		landmarks = {"NPC", "Worker", "StageMarker"},
		npcParts = {["NPC"] = true},
		lines = {"Hey! I'm Mina. Hand-making soap is easy: MIX the bowl, POUR the mold, CUT the bars, then SELL.", "The objective card (top-right) always shows your step. Follow the green arrows to the right bench.", "Sell a few batches, then buy stations in BUILD / EXPAND — the press and conveyor do the boring parts for you.", "Hire workers when you can - each adds +0.4 bars/sec auto, +0.55 at their ASSIGNed station once built. Only the next 3 builds show — hand work becomes automation. Now go make bubbles!"}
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
		-- seeded bubble/sparkle gloss (overlay family, no uniform sheen)
		local seed = 0
		for i = 1, #s do seed += string.byte(s, i) * (i + 3) end
		local j = (seed % 8) / 100
		local function shape(sx, sy, px, py, transp)
			local f = mk("Frame", { Name = "ThemedGloss", Size = UDim2.new(sx, 0, sy, 0),
				Position = UDim2.new(px, 0, py, 0), BackgroundColor3 = WHITE,
				BackgroundTransparency = transp, BorderSizePixel = 0, Active = false,
				ZIndex = (z or 46) }, b)
			corner(f, 99)
		end
		if seed % 3 == 0 then
			shape(0.13, 0.30, 0.06 + j, 0.08, 0.52); shape(0.08, 0.18, 0.19 + j, 0.05, 0.62)
		elseif seed % 3 == 1 then
			shape(0.16, 0.08, 0.76 - j, 0.15, 0.5); shape(0.05, 0.27, 0.815 - j, 0.04, 0.5)
		else
			for k = 0, 2 do shape(0.15, 0.19, 0.16 + k * 0.22 + j, 0.04, 0.64) end
		end
		return b
	end
	-- portrait-free medallion (Bobby: no portraits in dialogue/cards):
	-- shaded soap bar + bubbles + mixing-bowl rim, seeded colours.
	local SOAP_COLS = { {255,150,205},{150,225,255},{160,240,190},{255,220,140},{210,180,255} }
	local function portrait(parent, pos, size, seed, z)
		seed = math.abs(math.floor(seed or 1))
		local box = chunky(parent, UDim2.fromOffset(size, size), pos, ACCENT, ACCENT2, math.floor(size * 0.22), z or 45)
		box.ClipsDescendants = true
		local bar = SOAP_COLS[seed % #SOAP_COLS + 1]
		local function part(sx, sy, px, py, c, r, zz)
			local f = mk("Frame", { Size = UDim2.new(sx, 0, sy, 0), Position = UDim2.new(px, 0, py, 0),
				BackgroundColor3 = Color3.fromRGB(c[1], c[2], c[3]), BorderSizePixel = 0,
				ZIndex = zz or ((z or 45) + 1) }, box)
			corner(f, r or 99)
			return f
		end
		part(0.78, 0.20, 0.11, 0.74, {240,244,250}, 12)          -- mixing bowl
		part(0.62, 0.10, 0.19, 0.68, {255,200,230}, 99)          -- foam in bowl
		part(0.66, 0.34, 0.17, 0.34, {190,90,150}, 16)           -- soap bar shade edge
		part(0.66, 0.32, 0.17, 0.28, bar, 16)                    -- soap bar
		part(0.36, 0.12, 0.32, 0.38, {255,255,255}, 10, (z or 45) + 2) -- bar gloss (in the artwork)
		part(0.20, 0.20, 0.66, 0.08, {220,250,255}, 99, (z or 45) + 2) -- bubble
		part(0.13, 0.13, 0.14, 0.12, {220,250,255}, 99, (z or 45) + 2) -- bubble
		part(0.09, 0.09, 0.30, 0.05, {255,255,255}, 99, (z or 45) + 2)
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
	local objCard = chunky(root, UDim2.fromOffset(292, 108), -- Crew D: taller for 2-line Next-3 sub UDim2.new(1, -306, 0, CFG.objY),
		ACCENT, ACCENT2, 18, 40)
	objCard.Name = "WorkerE_Objective"
	local objStep = txt(objCard, "STEP 1/3", UDim2.fromOffset(104, 24), UDim2.fromOffset(12, 6), 14, GOLD)
	local objDist = txt(objCard, "", UDim2.fromOffset(150, 24), UDim2.fromOffset(130, 6), 13,
		WHITE, Enum.TextXAlignment.Right)
	local objTitle = txt(objCard, CFG.objStart, UDim2.fromOffset(268, 30), UDim2.fromOffset(12, 28), 17, WHITE)
	local objSub = txt(objCard, "", UDim2.fromOffset(268, 38), UDim2.fromOffset(12, 54), 13, -- Crew D: Next-3 line wraps 2 lines, was clipped at 22px
		Color3.fromRGB(255, 240, 230))
	local objBarBack = mk("Frame", { Size = UDim2.fromOffset(268, 10), Position = UDim2.fromOffset(12, 94),
		BackgroundColor3 = Color3.fromRGB(120, 40, 40), BorderSizePixel = 0, ZIndex = 44 }, objCard)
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
		txt(b, glyph, UDim2.fromOffset(54, 28), UDim2.fromOffset(0, 2), 20, WHITE, Enum.TextXAlignment.Center, 47)
		txt(b, labelText, UDim2.fromOffset(54, 16), UDim2.fromOffset(0, 32), 10, WHITE, Enum.TextXAlignment.Center, 47)
		railBtns[labelText] = b
		return b
	end
	-- Crew-C declutter: no MY FACTORY rail button (duplicated BUILD
	-- / EXPAND station list). Rail = unique actions only.
	railBtn(1, "☺", CFG.tab2, Color3.fromRGB(139, 92, 246), Color3.fromRGB(190, 140, 255))
	railBtn(2, "◎", "MAP", Color3.fromRGB(85, 188, 235), Color3.fromRGB(150, 230, 255))
	railBtn(3, "…", "TALK", Color3.fromRGB(255, 110, 199), Color3.fromRGB(255, 170, 225))
	railBtn(4, "➤", "TRAIL", Color3.fromRGB(235, 180, 70), Color3.fromRGB(255, 215, 90))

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
	local tabBtns, curTab = {}, CFG.tab2 -- Crew-C: workers panel default
	local tabs = { CFG.tab2 } -- Crew-C: WORKERS only (stations=BUILD, quests=QUESTS)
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
	local skipBtn = btn(dlg, "SKIP", UDim2.fromOffset(130, 44), UDim2.fromOffset(444, 106),
		Color3.fromRGB(90, 100, 160), Color3.fromRGB(140, 155, 220), 14, 73)
	local nextBtn = btn(dlg, "NEXT", UDim2.fromOffset(150, 44), UDim2.fromOffset(584, 106), GREEN,
		Color3.fromRGB(120, 255, 170), 15, 73)
	local dlgHit = mk("TextButton", { Text = "", Size = UDim2.new(1, -40, 0, 96),
		Position = UDim2.fromOffset(16, 8), BackgroundTransparency = 1, ZIndex = 71 }, dlg)

	-- proximity talk chip (HUD, hidden until near an NPC)
	local chip = chunky(root, UDim2.fromOffset(300, 46), UDim2.new(0.5, -150, 1, -238),
		Color3.fromRGB(0, 191, 178), Color3.fromRGB(110, 245, 230), 16, 40)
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
				note = "Tracking points the arrows at the job site. Take jobs in the JOBS tab only.",
				role = j.tier == "big" and "Big project" or "Quick job" }
		end
		return rows
	end
	-- hiring board: named candidates, stars/speed/skill/stamina/wage,
	-- HIRE / FIRE / ASSIGN in every game. Soap hires/fires go through the
	-- real server remote (cost + auto rate); jobs games spawn a client
	-- helper who follows you in their assigned role (session crew board,
	-- no server economy change -- wage is their per-job asking rate).
	local CANDIDATES = { "Alex R.", "Jordan M.", "Sam K.", "Riley T.",
		"Casey L.", "Jamie P.", "Taylor W.", "Morgan D." }
	local hired = {} -- name -> { role=, model= }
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
		local role = (soapSlot and state and state.workerRoles and state.workerRoles[soapSlot])
			or (hired[name] and hired[name].role) or roleOf[name]
			or CFG.roles[(i - 1) % #CFG.roles + 1]
		local lvl = state and tonumber(state.level) or 1
		return { name = name, seed = i * 7 + 3, worker = true, hired = isHired,
			soapSlot = soapSlot, wage = wage,
			sub = (isHired and "HIRED" or "Candidate") .. "  •  " .. role ..
				(soapSlot and ("  •  hire $" .. fmtN(wage) .. "  •  +" ..
					((state and state.owned and state.owned[({Mixer="mixer",Presser="press",Seller="store",Packer="pack"})[role]]) and "0.55" or "0.4") .. " bars/sec, no wage")
					or ("  •  wage $" .. wage .. "/job")),
			mini = string.format("SPD %d/5   SKL %d/5   STA %d/5", speed, skill, stamina),
			stars = starsN,
			bars = { { "Speed", speed / 5 }, { "Skill", skill / 5 },
				{ "Stamina", stamina / 5 }, { soapSlot and "Hire cost" or "Teamwork", soapSlot and clamp(wage / 140000, 0.06, 1) or starsN / 5 } },
			match = isHired and 100 or clamp(96 - math.floor(wage / (soapSlot and 4000 or 4)) + lvl, 30, 98),
			matchLabel = isHired and "On your crew" or "Acceptance",
			action = isHired and "FIRE" or "HIRE", action2 = "ASSIGN",
			note = soapSlot and "HIRE/FIRE runs through the factory (upfront cost, no wage). ASSIGN moves this worker to the next station: +0.55 bars/sec at their owned station, +0.4 otherwise. Rig stands there."
				or "Hired helpers follow you in their assigned role this session. Wage is their per-job asking rate.",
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
		local hiredCount = 0
		for _ in pairs(hired) do hiredCount += 1 end
		for i = 1, #CANDIDATES do
			local isH = hired[CANDIDATES[i]] ~= nil
			if isH or hiredCount < 3 then rows[#rows + 1] = workerRow(i, isH, nil) end
		end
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
		-- one-modal: WORKERS/card/dialogue never stack over BUILD/
		-- QUESTS/SETTINGS/HOW-TO (upvalues from the main chunk)
		if which ~= nil then
			shopP.Visible = false; questP.Visible = false; setP.Visible = false
			local hc = gui:FindFirstChild("HowToCard", true)
			if hc then hc.Visible = false end
		end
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
		local hireLocked = CFG.kind == "soap" and not row.hired and state
			and (not (state.owned and state.owned.conveyor)
				or row.soapSlot ~= (tonumber(state.workers) or 0) + 1)
		offerBtn.Text = fireArmed(row) and "SURE?"
			or hireLocked and (state.owned and state.owned.conveyor and "HIRE IN ORDER" or "NEEDS CONVEYOR")
			or (row.action or "TRACK")
		offerBtn.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92)
			or hireLocked and Color3.fromRGB(120, 125, 145) or GREEN
		assignBtn.Visible = row.worker == true
		showOnly("card")
	end
	local function doAction(row, which)
		if not row then return end
		if row.worker and which == "assign" then
			if CFG.kind == "soap" then -- Crew D: server owns role/rate/rig
				if not row.hired then objSub.Text = "Hire " .. row.name .. " first, then ASSIGN a station."; return end
				ActionR:FireServer("assign", row.soapSlot)
				objSub.Text = row.name .. " moving station..."
				return
			end
			local cur = (hired[row.name] and hired[row.name].role) or roleOf[row.name] or row.role
			local idx = 1
			for i, r in ipairs(CFG.roles) do if r == cur then idx = i end end
			local newRole = CFG.roles[idx % #CFG.roles + 1]
			roleOf[row.name] = newRole
			row.role = newRole
			if hired[row.name] then
				hired[row.name].role = newRole
				if hired[row.name].helper then
					hired[row.name].helper.tag.Text = row.name .. "\n" .. newRole
				end
			end
			objSub.Text = row.name .. " → " .. newRole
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
				-- Crew D slot truth: hires are sequential; FIRE is slot-specific
				local n = tonumber(state and state.workers) or 0
				if not row.hired and row.soapSlot ~= n + 1 then
					objSub.Text = "Hire worker " .. (n + 1) .. " first - the team hires in order."
					return
				end
				ActionR:FireServer(row.hired and "fire" or "hire", row.soapSlot)
				objSub.Text = row.hired and ("Firing " .. row.name .. "…") or ("Hiring " .. row.name .. "…")
				return
			end
			if row.hired then
				local h = hired[row.name]
				if h and h.helper then h.helper.model:Destroy() end
				hired[row.name] = nil
				objSub.Text = "Fired " .. row.name .. " — slot open, hire in WORKERS"
			else
				local count = 0
				for _ in pairs(hired) do count += 1 end
				if count >= 3 then
					objSub.Text = "Crew full (3) — fire someone first"
					return
				end
				hired[row.name] = { role = row.role, helper = spawnHelper(row) }
				objSub.Text = "Hired " .. row.name .. " (" .. row.role .. ", $" .. row.wage .. "/job)"
			end
			return
		end
		trackedName = row.name
		objSub.Text = "Tracking: " .. row.name .. " — follow the green arrows"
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
				local hireLocked = CFG.kind == "soap" and not row.hired and state
					and (not (state.owned and state.owned.conveyor)
						or row.soapSlot ~= (tonumber(state.workers) or 0) + 1)
				slot.act.Text = fireArmed(row) and "SURE?"
					or hireLocked and (state.owned and state.owned.conveyor and "HIRE IN ORDER" or "NEEDS CONVEYOR")
					or row.action
				slot.act.BackgroundColor3 = row.action == "FIRE" and Color3.fromRGB(255, 92, 92)
					or hireLocked and Color3.fromRGB(120, 125, 145) or GREEN
				slot.act2.BackgroundColor3 = row.hired and Color3.fromRGB(139, 92, 246)
					or Color3.fromRGB(120, 125, 145) -- ASSIGN grey until hired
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
	-- objective card opens BUILD / EXPAND (the one station list)
	objHit.MouseButton1Click:Connect(function()
		-- Crew D one-modal: objective BUILD never stacks over WORKERS/HOW-TO
		showOnly(nil)
		local hc = gui:FindFirstChild("HowToCard", true)
		if hc then hc.Visible = false end
		shopP.Visible = not shopP.Visible; questP.Visible = false; setP.Visible = false
	end)
	railBtns[CFG.tab2].MouseButton1Click:Connect(function() openPanel(CFG.tab2) end)
	railBtns["MAP"].MouseButton1Click:Connect(function() mapCard.Visible = not mapCard.Visible end)
	railBtns["TRAIL"].MouseButton1Click:Connect(function()
		trailOn = not trailOn
		railBtns["TRAIL"].BackgroundColor3 = trailOn and Color3.fromRGB(235, 180, 70) or Color3.fromRGB(120, 125, 145)
	end)

	-- dialogue typewriter
	local dlgIdx, dlgShown, dlgFull = 1, 0, ""
	local function dlgLine(i)
		dlgIdx = i
		dlgFull = CFG.lines[clamp(i, 1, #CFG.lines)]
		dlgShown = 0
		dlgText.Text = ""
		nextBtn.Text = (i >= #CFG.lines) and "DONE" or "NEXT"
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
				dlgText.Text = string.sub(dlgFull, 1, dlgShown)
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
	local function boardPos()
		-- Jan 1 (Bobby): no physical job board in any game. Trail /
		-- objective / minimap target the work itself (soap: bench,
		-- sell counter, affordable buy pad above), never a board.
		return nil
	end
	local SOAP_PADS = { table={-18,10}, press={10,-14}, conveyor={10,4}, mixer={-24,-6},
		mold={24,-6}, scent={-24,20}, garden={22,2}, pack={-24,-24}, store={-16,24},
		truck={14,20}, rooftop={16,-24} } -- mirror server padPos
	local function soapNext()
		if not state or not state.owned then return nil end
		for _, st in ipairs(STATIONS) do if not state.owned[st.id] then return st end end
		return nil
	end
	local function targetPos()
		if CFG.kind == "soap" then
			if not state then return nil end
			local ox = state.plotX or 0
			if state.stage == "carry" then return Vector3.new(ox, 4, 30) end
			-- Crew D: storage full (auto/press filled it mid-batch) -
			-- CUT/PRESS refuse until sold, so trail aims at SELL, not bench
			if (state.cap or 0) > 0 and (state.bars or 0) >= state.cap then return Vector3.new(ox, 4, 30) end
			local nxt = soapNext() -- trail to nearest unfinished: affordable buy pad
			-- only between batches: mid-batch the trail stays on the bench
			-- step (MIX bowl / POUR mold / CUT board), never drags you off
			if state.stage == "mix" and (state.mix or 0) == 0 and nxt and (state.cash or 0) >= nxt.cost and SOAP_PADS[nxt.id] then -- between batches only: auto cash landing mid-mix must not yank trail/objective off the bench
				local pp = SOAP_PADS[nxt.id]
				return Vector3.new(ox + pp[1], 4, pp[2])
			end
			local stageX = { mix = -12.5, pour = -4, cut = 5 }
			return Vector3.new(ox + (stageX[state.stage] or -12.5), 5, -2)
		end
		if state and state.job then
			local p = state.job.pos
			if type(p) == "table" and p.x then return Vector3.new(p.x, p.y or 4, p.z) end
			if typeof(p) == "Vector3" then return p end
			return nil -- on site: work is around you, no trail needed
		end
		return boardPos()
	end
	local function objective()
		if CFG.kind == "soap" then
			if not state then return 1, 4, CFG.objStart, "Waiting for your plot…", 0.05 end
			if (state.cap or 0) > 0 and (state.bars or 0) >= state.cap and state.stage ~= "carry" then
				return 4, 4, "Storage full - SELL your soap", "Follow the green arrows to SELL SOAP, then keep making bars", 1
			end
			local stageStep = { mix = 1, pour = 2, cut = 3, carry = 4 }
			local step = stageStep[state.stage] or 4
			local titles = { "MIX the bowl", "POUR into the mold", "CUT the bars", "SELL your soap" }
			if state.owned and state.owned.press and state.stage == "carry" then
				return 4, 4, "SELL or click the PRESS", "Grow: buy the next station in BUILD / EXPAND", 1
			end
			local need = (state.owned and state.owned.table) and 2 or 4
			local nxt = soapNext()
			if nxt and state.stage == "mix" and (state.mix or 0) == 0 and (state.cash or 0) >= nxt.cost then
				local ahead = {}
				for _, st in ipairs(STATIONS) do
					if not (state.owned and state.owned[st.id]) and #ahead < 3 then
						ahead[#ahead + 1] = st.name .. " $" .. st.cost
					end
				end
				return 4, 4, "BUY " .. nxt.name .. " $" .. nxt.cost,
					"Hold E at the glowing pad (or BUILD / EXPAND)  •  Next 3: " .. table.concat(ahead, " > "), 1
			end
			-- hand -> automation phase + next-3 road ahead
			local phase = (state.workers or 0) > 0 and "CREW AUTO"
				or (state.owned and state.owned.conveyor) and "AUTO LINE"
				or (state.owned and state.owned.press) and "PRESS"
				or "HAND-MADE"
			local aheadNames = {}
			for _, st in ipairs(STATIONS) do
				if not (state.owned and state.owned[st.id]) and #aheadNames < 3 then
					aheadNames[#aheadNames + 1] = st.name
				end
			end
			local goal = nxt and (phase .. "  •  Next 3: " .. table.concat(aheadNames, " > ")
				.. "  ($" .. nxt.cost .. ", have $" .. (state.cash or 0) .. ")"
				.. ((state.cash or 0) >= nxt.cost and " - READY in BUILD" or " - need $" .. (nxt.cost - (state.cash or 0)) .. " more")) or "Next: Prestige"
			local sub = goal
			local frac = clamp(step / 4, 0.05, 1)
			if state.stage == "mix" then
				sub = "Stir " .. (state.mix or 0) .. "/" .. need .. "  •  " .. goal
				frac = clamp((state.mix or 0) / need, 0.05, 1)
			elseif state.stage == "cut" then
				sub = "Chop " .. math.max(0, (state.mix or 0) - need) .. "/3 — click the cutting board or CUT!"
			elseif state.stage == "carry" then
				sub = "Follow the green arrows to SELL SOAP  •  " .. goal
			end
			return step, 4, titles[step], trackedName and ("Tracking: " .. trackedName) or sub, frac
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
		if input.KeyCode == Enum.KeyCode.Escape then showOnly(nil) end -- PW lesson: workers panel/card/dlg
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
				if type(state.workerRoles) == "table" then
					sig ..= "|" .. table.concat(state.workerRoles, ",")
				end
			end
			if sig ~= lastPanelSig then lastPanelSig = sig; rebuildList() end
		end
		-- compact objective while a job card is already on screen
		local compact = CFG.kind == "jobs" and state and state.job ~= nil
		objCard.Size = UDim2.fromOffset(292, compact and 58 or 108)
		objSub.Visible = not compact
		objBarBack.Visible = not compact
		local tgt = targetPos()
		scanLandmarks()
		-- trail + distance
		if hrp and tgt then
			local dist = (tgt - hrp.Position).Magnitude
			objDist.Text = dist > 14 and (math.floor(dist) .. "m ▸") or "HERE ✓"
			local flow = (os.clock() * 1.1) % 1 -- chevrons stream to target
			for i, wings in ipairs(arrows) do
				if trailOn and settings.trail and dist > 14 then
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
		if panel.Visible and tickN % 60 == 0 then rebuildList() end
	end
	if RunService.Heartbeat then
		RunService.Heartbeat:Connect(onTick)
	else
		task.spawn(function() while true do task.wait(0.1); onTick() end end)
	end
	print("[WorkerE] UI overlay ready: objective/dialogue/card/panel/rail/trail/minimap")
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

		{ "SELL ALL", function(b) -- soap bar stack + coin, right
			restyle(b, 18, C(16, 70, 66), 3.5, Enum.Font.GothamBlack, -1)
			shape(b, 0.24, 0.26, 0.72, 0.60, C(255, 170, 215), 0.1, 0, 0.35)
			shape(b, 0.24, 0.26, 0.72, 0.36, C(150, 225, 255), 0.1, 0, 0.35)
			shape(b, 0.13, 0.30, 0.80, 0.06, C(255, 222, 110), 0.08)
			shape(b, 0.05, 0.10, 0.76, 0.42, C(255, 255, 255), 0.3) -- gloss on the bar
		end },
		{ "MIX", function(b) -- mixing bowl with foam, bottom-right (verb)
			restyle(b, 24, C(90, 30, 40), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.34, 0.30, 0.62, 0.62, C(240, 244, 250), 0.12, 0, 0.3)
			shape(b, 0.28, 0.16, 0.65, 0.52, C(255, 200, 230), 0.15)
			shape(b, 0.10, 0.16, 0.70, 0.38, C(255, 240, 250), 0.3)
			shape(b, 0.07, 0.11, 0.82, 0.32, C(230, 250, 255), 0.35)
			shape(b, 0.04, 0.30, 0.86, 0.20, C(170, 116, 66), 0.15, 28, 0.45) -- spoon
		end },
		{ "BUILD", function(b) -- striped shop awning over soap bars
			restyle(b, 14, C(90, 56, 10), 3.5, Enum.Font.GothamBlack, 1)
			for k = 0, 3 do
				shape(b, 0.09, 0.26, 0.62 + k * 0.09, 0.06, k % 2 == 0 and C(255, 92, 92) or C(255, 250, 238), 0.1, 0, 0.25)
				shape(b, 0.09, 0.12, 0.62 + k * 0.09, 0.28, k % 2 == 0 and C(255, 92, 92) or C(255, 250, 238), 0.1)
			end
			shape(b, 0.24, 0.22, 0.68, 0.58, C(255, 170, 215), 0.12, -6, 0.35)
			shape(b, 0.20, 0.18, 0.72, 0.42, C(160, 240, 190), 0.12, 7, 0.35)
		end },
		{ "POUR", function(b) -- mold tray with bars, bottom-right
			restyle(b, 24, C(30, 70, 90), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.34, 0.28, 0.62, 0.62, C(120, 200, 235), 0.14, 0, 0.25)
			for k = 0, 2 do shape(b, 0.08, 0.18, 0.66 + k * 0.10, 0.67, C(255, 240, 250), 0.12, 0, 0.3) end
			shape(b, 0.05, 0.26, 0.78, 0.30, C(255, 200, 230), 0.3, 0, 0.45) -- pour stream
		end },
		{ "CUT", function(b) -- soap bar + cutter blade, right
			restyle(b, 24, C(70, 40, 90), 4, Enum.Font.GothamBlack, 0)
			shape(b, 0.30, 0.30, 0.64, 0.52, C(255, 170, 215), 0.12, 0, 0.3)
			shape(b, 0.26, 0.10, 0.66, 0.36, C(222, 230, 240), 0.14, -18, 0.3)
			shape(b, 0.08, 0.10, 0.70, 0.60, C(255, 255, 255), 0.3)
		end },
		{ "QUESTS", function(b) -- sparkle star, top-right
			restyle(b, 20, C(60, 40, 110), 3, Enum.Font.GothamBlack, -0.8)
			shape(b, 0.20, 0.10, 0.74, 0.24, C(255, 240, 180), 0.12, 0, 0.45)
			shape(b, 0.07, 0.36, 0.805, 0.11, C(255, 240, 180), 0.12, 0, 0.45)
			shape(b, 0.05, 0.09, 0.68, 0.10, C(255, 255, 255), 0.3)
		end },
		{ "HOW TO PLAY", function(b) -- bubble trail rising left to right
			restyle(b, 18, C(20, 60, 90), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.07, 0.22, 0.04, 0.62, C(230, 250, 255), 0.3)
			shape(b, 0.09, 0.28, 0.13, 0.40, C(220, 248, 255), 0.35)
			shape(b, 0.11, 0.34, 0.88, 0.10, C(240, 252, 255), 0.28)
			shape(b, 0.04, 0.12, 0.915, 0.16, C(255, 255, 255), 0.25) -- gloss in the bubble
		end },
		{ "HIRE", function(b) -- soap bar + bubbles, left (portrait-free)
			restyle(b, 16, C(60, 40, 110), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.18, 0.34, 0.03, 0.40, C(255, 170, 215), 0.12, -8, 0.35)
			shape(b, 0.08, 0.14, 0.07, 0.48, C(255, 255, 255), 0.3)
			shape(b, 0.09, 0.20, 0.16, 0.16, C(220, 250, 255), 0.3)
			shape(b, 0.06, 0.13, 0.05, 0.20, C(240, 252, 255), 0.35)
		end },
		{ "WORKERS", function(b) -- bubble cluster, right
			restyle(b, 16, C(60, 40, 110), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.16, 0.36, 0.78, 0.30, C(220, 250, 255), 0.3)
			shape(b, 0.11, 0.24, 0.66, 0.14, C(255, 220, 240), 0.3)
			shape(b, 0.08, 0.18, 0.88, 0.10, C(255, 255, 255), 0.35)
		end },
		{ "MAP", function(b) -- map pin, right
			restyle(b, 16, C(20, 60, 90), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.22, 0.44, 0.72, 0.12, C(255, 92, 92), 0.12)
			shape(b, 0.09, 0.18, 0.785, 0.24, C(255, 250, 238), 0.1)
			shape(b, 0.13, 0.26, 0.765, 0.52, C(255, 92, 92), 0.12, 45, 0.25)
		end },
		{ "TALK", function(b) -- speech bubble, right
			restyle(b, 16, C(90, 30, 70), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.26, 0.42, 0.68, 0.16, C(255, 250, 238), 0.14, 0, 0.3)
			shape(b, 0.11, 0.20, 0.74, 0.56, C(255, 250, 238), 0.14, 35, 0.3)
			shape(b, 0.05, 0.10, 0.75, 0.32, C(255, 110, 199), 0.1)
			shape(b, 0.05, 0.10, 0.85, 0.32, C(255, 110, 199), 0.1)
		end },
		{ "TRAIL", function(b) -- green chevrons, right
			restyle(b, 16, C(90, 56, 10), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.16, 0.12, 0.72, 0.30, C(46, 205, 110), 0.14, 42, 0.4)
			shape(b, 0.16, 0.12, 0.72, 0.58, C(46, 205, 110), 0.14, -42, 0.4)
			shape(b, 0.16, 0.12, 0.84, 0.30, C(120, 255, 170), 0.2, 42, 0.4)
			shape(b, 0.16, 0.12, 0.84, 0.58, C(120, 255, 170), 0.2, -42, 0.4)
		end },
		{ "DAILY", function(b) -- sun + calendar page, right
			restyle(b, 16, C(90, 56, 10), 3, Enum.Font.GothamBlack, 0.8)
			shape(b, 0.18, 0.44, 0.78, 0.30, C(255, 250, 240), 0.12, 0, 0.15)
			shape(b, 0.18, 0.13, 0.78, 0.30, C(255, 92, 92), 0.12, 0, 0.2)
			shape(b, 0.10, 0.24, 0.82, 0.52, C(255, 214, 90), 0.12)
		end },
		{ "PRESTIGE", function(b) -- golden soap bar with wings of bubbles
			restyle(b, 22, C(110, 40, 90), 3.5, Enum.Font.GothamBlack, 1.2)
			shape(b, 0.20, 0.34, 0.76, 0.30, C(255, 222, 110), 0.1, 0, 0.35)
			shape(b, 0.07, 0.16, 0.80, 0.36, C(255, 250, 225), 0.25) -- gloss on the gold bar
			shape(b, 0.06, 0.14, 0.68, 0.18, C(240, 252, 255), 0.35)
			shape(b, 0.05, 0.11, 0.94, 0.14, C(240, 252, 255), 0.4)
		end },
		{ "GOT IT", function(b) -- check mark in a bubble, right
			restyle(b, 18, C(20, 60, 40), 3, Enum.Font.GothamBlack, 0)
			shape(b, 0.20, 0.52, 0.76, 0.24, C(230, 250, 255), 0.45)
			shape(b, 0.11, 0.10, 0.80, 0.54, C(240, 255, 244), 0.1, 40, 0.4)
			shape(b, 0.17, 0.10, 0.85, 0.40, C(240, 255, 244), 0.1, -48, 0.4)
		end },

	}
	local function scan()
		for _, d in ipairs(guiParent:GetDescendants()) do
			if d:IsA("TextButton") and not d:GetAttribute("BespokeDesign")
				and (d.BackgroundTransparency or 0) <= 0.6 then
				local text = string.upper(d.Text or "")
				for _, ch in ipairs(d:GetChildren()) do -- label/glyph children
					if ch:IsA("TextLabel") and (ch.Text or "") ~= "" then
						text = text .. " " .. string.upper(ch.Text)
					end
				end
				for _, entry in ipairs(DESIGNS) do
					if d.Name == entry[1] or (text ~= "" and text:find(entry[1], 1, true)) then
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
		{ "BUILD", { "UI_ShopAwningIcon", "UI_SoapBarIcon" } },
		{ "MIX", { "UI_MixingBowlIcon", "UI_SoapIcon" } },
		{ "POUR", { "UI_SoapMoldIcon", "UI_SoapIcon" } },
		{ "CUT", { "UI_SoapBarIcon", "UI_SoapIcon" } },
		{ "SELL", { "UI_CoinStackIcon", "UI_CoinIcon" } },
		{ "QUESTS", { "UI_JobsClipboardIcon", "UI_GoalsStarIcon" } },
		{ "WORKERS", { "UI_WorkersIcon" } },
		{ "HIRE", { "UI_WorkersIcon" } },
		{ "MY FACTORY", { "UI_SoapFactoryIcon", "UI_ShopAwningIcon" } },
		{ "MAP", { "UI_MapPinIcon" } },
		{ "TALK", { "UI_TalkBubbleIcon" } },
		{ "TRAIL", { "UI_TrailArrowsIcon" } },
		{ "HOW TO PLAY", { "UI_HowToIcon", "UI_TalkBubbleIcon" } },
		{ "DAILY", { "UI_CoinStackIcon", "UI_CoinIcon" } },
		{ "PRESTIGE", { "UI_SoapBarIcon", "UI_GoalsStarIcon" } },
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
		print("[icons] SoapTycoon drawn fallback (no generated texture yet): " .. name)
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
