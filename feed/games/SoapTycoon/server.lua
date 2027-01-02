-- Soap Factory Tycoon -- server
-- Vibrant click-press tycoon. No external assets; all geometry/texture
-- detail is procedural parts + materials. Nothing published by script.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local DSS = game:GetService("DataStoreService")
local WS = game:GetService("Workspace")

local CONFIG = {
	StartCash = 0, BaseBarValue = 8, BaseStorage = 24,
	PressCooldown = 0.32, AutosaveSeconds = 60,
	PrestigeCost = 1000000, PrestigeBonusPer = 0.25,
	DailyReward = 250,
}
-- Hero/model fallback logging: print info ONCE per model name per
-- session, never warn() spam (parity with sibling games).
CONFIG._fallbackLogged = {}
function CONFIG.logFallbackOnce(name, msg)
	local key = tostring(name)
	if CONFIG._fallbackLogged[key] then return end
	CONFIG._fallbackLogged[key] = true
	print("[fallback] " .. key .. ": " .. tostring(msg)
		.. " -- using detailed part-built fallback")
end

-- Hero clone hook (Crew D): a generated hero model placed in
-- ServerStorage/MuseModels/<name> replaces the part-built prop.
-- Clone is decorative only: scripts/prompts/seats stripped,
-- anchored, non-collide/query/touch (vehicles/boats/carts stay
-- parked props). Returns the clone, or nil = caller builds the
-- detailed part-built fallback (info once, never warn spam).
function CONFIG.tryHeroClone(name, parent, cf)
	local ok, clone = pcall(function()
		local ss = game:GetService("ServerStorage")
		local folder = ss:FindFirstChild("MuseModels") or ss:FindFirstChild("HeroModels")
		local src = folder and folder:FindFirstChild(name)
		if not src then return nil end
		local c = src:Clone()
		local function strip(d)
			if d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt")
				or d:IsA("Seat") or d:IsA("VehicleSeat") then
				d:Destroy()
			elseif d:IsA("BasePart") then
				d.Anchored = true; d.CanCollide = false
				d.CanQuery = false; d.CanTouch = false; d.CastShadow = false
			end
		end
		strip(c)
		for _, d in ipairs(c:GetDescendants()) do strip(d) end
		c.Parent = parent
		if cf then
			if c:IsA("Model") then c:PivotTo(cf)
			elseif c:IsA("BasePart") then c.CFrame = cf end
		end
		return c
	end)
	if ok and clone then return clone end
		CONFIG.logFallbackOnce("hero:" .. name, "hero model unavailable")
	return nil
end

-- Station order is the tycoon spine. value = multiplier added, auto = bars/sec.
local STATIONS = { -- table $32 = one hand batch (first buy <60s)
	{ id="table",    name="Work Table",      cost=32,    value=0.25, auto=0,   desc="Faster hands, +25% value", tag="START" },
	{ id="press",    name="Soap Press",      cost=250,   value=0,    auto=0,   desc="Click press: +2 bars", tag="BEST" },
	{ id="conveyor", name="Conveyor Belt",   cost=1500,   value=0,    auto=0.25,desc="+0.25 bars/sec auto", tag="HOT" },
	{ id="mixer",    name="Bubble Mixer",    cost=4000,  value=0.6,  auto=0,   desc="+60% bar value" },
	{ id="mold",     name="Auto Mold Line",  cost=9000,  value=0,    auto=0.6, desc="+0.6 bars/sec auto" },
	{ id="scent",    name="Scent Lab",       cost=20000, value=1.0,  auto=0,   desc="+100% bar value", tag="BEST" },
	{ id="garden",   name="Botanical Garden",cost=40000, value=0.5,  auto=0.5, desc="New area, +value +auto" },
	{ id="pack",     name="Packaging Hall",  cost=80000, value=0.8,  auto=1.5, desc="Wrapped bars, big auto" },
	{ id="store",    name="Storefront",      cost=160000, value=1.2,  auto=1.0, desc="+value +auto, +storage (sell at counter)", tag="HOT" },
	{ id="truck",    name="Delivery Truck",  cost=320000,value=1.0,  auto=3.0, desc="Parked truck, +3.0 bars/sec auto" },
	{ id="rooftop",  name="Rooftop Spa Deck",cost=640000,value=2.0,  auto=4.0, desc="Luxury soap lounge" },
}
local WORKER_COST = { 3000, 9000, 25000, 60000, 140000 }
local QUESTS = {
	{ id="press25",  name="Make 25 bars by hand",      goal=25,   reward=150,  field="pressed" },
	{ id="sell100",  name="Sell 100 bars",      goal=100,  reward=600,  field="sold" },
	{ id="earn5k",   name="Earn $5,000 total",  goal=5000, reward=1500, field="earned" },
	{ id="press500", name="Press 500 bars",     goal=500,  reward=4000, field="pressed" },
	{ id="earn50k",  name="Earn $50,000 total", goal=50000,reward=12000,field="earned" },
}

-- DEEP-G vibrant lighting in-server (paste mode previously got default
-- washed lighting; only the .rbxlx carried it). Idempotent.
do
	local Lighting = game:GetService("Lighting")
	Lighting.ClockTime = 15.0; Lighting.Brightness = 2.25 -- warm afternoon
	Lighting.Ambient = Color3.fromRGB(146,138,124); Lighting.OutdoorAmbient = Color3.fromRGB(158,150,136) -- warm, was cool blue
	Lighting.FogColor = Color3.fromRGB(206,214,208); Lighting.FogStart = 500; Lighting.FogEnd = 1400
	pcall(function() Lighting.Technology = Enum.Technology.Future end)
	for _,d in ipairs(Lighting:GetChildren()) do
		local cn = d.ClassName
		if cn == "ColorCorrectionEffect" or cn == "BloomEffect" or cn == "Atmosphere" then d:Destroy() end
	end
	local cc = Instance.new("ColorCorrectionEffect"); cc.Saturation = 0.13; cc.Contrast = 0.06 -- visual pass: was +0.42 neon; cc.Parent = Lighting
	local bl = Instance.new("BloomEffect"); bl.Intensity = 0.16; bl.Size = 24; bl.Threshold = 0.94; bl.Parent = Lighting
	local at = Instance.new("Atmosphere"); at.Density = 0.18; at.Color = Color3.fromRGB(200,235,255); at.Decay = Color3.fromRGB(120,190,230); at.Parent = Lighting
end
local remotes
do -- STATE-SAFETY v1: singleton SoapRemotes folder. A script re-run / stale place
	-- left duplicate folders and clients bound the wrong one, so no
	-- state ever arrived. Keep the most complete folder (has the
	-- state remote, then most children), destroy the rest, and reuse
	-- its RemoteEvents below instead of duplicating them.
	local best, bestScore = nil, -1
	for _, c in ipairs(RS:GetChildren()) do
		if c.Name == "SoapRemotes" and c:IsA("Folder") then
			local score = #c:GetChildren()
			if c:FindFirstChild("State") then score += 1000 end
			if score > bestScore then
				if best then best:Destroy() end
				best, bestScore = c, score
			else
				c:Destroy()
			end
		end
	end
	remotes = best
	if not remotes then
		remotes = Instance.new("Folder"); remotes.Name = "SoapRemotes"; remotes.Parent = RS
	end
end
local function remote(n)
	local r = remotes:FindFirstChild(n)
	if r and not r:IsA("RemoteEvent") then r:Destroy(); r = nil end
	if not r then r = Instance.new("RemoteEvent"); r.Name = n; r.Parent = remotes end
	for _, dup in ipairs(remotes:GetChildren()) do
		if dup ~= r and dup.Name == n then dup:Destroy() end
	end
	return r
end
local StateR, ActionR, ToastR = remote("State"), remote("Action"), remote("Toast")

-- ---------- part helpers ----------
local function C(r,g,b) return Color3.fromRGB(r,g,b) end
-- VISUAL PASS (Jan 1, Bobby: PW "looks like a game made by a kid" - flat
-- neon / striped lawn / blue rails / blob dirt / translucent sheets).
-- Palette+material only, applied in the part factory so every existing
-- part benefits: cap neon saturation/value by hue family (greens and
-- cyan/blues hardest - lawns, rails, water), Neon only for true light
-- sources (else painted plastic / metal / concrete by name), flat
-- SmoothPlastic named as a natural surface gets that textured material,
-- dirt/mud/puddle read as grime (darker, desaturated), glass is solid
-- glossy (transparency capped), foam/suds/puddles are near-opaque.
-- Gameplay markers (ghost/crack/ring/pillar/spot), smoke/cloud/jelly
-- and fence mesh keep their translucency. No new parts, no systems.
local function NAT_HAS(name, words)
	for _, w in ipairs(words) do if name:find(w, 1, true) then return true end end
	return false
end
local function NATURALIZE(name, color, mat)
	if not color or not color.R or not color.G or not color.B then return color, mat end
	name = name or ""
	local mx = math.max(color.R, color.G, color.B)
	local mn = math.min(color.R, color.G, color.B)
	local d = mx - mn
	local h, s, v = 0, (mx > 0 and d / mx or 0), mx
	if d > 0 then
		if mx == color.R then h = ((color.G - color.B) / d) % 6
		elseif mx == color.G then h = (color.B - color.R) / d + 2
		else h = (color.R - color.G) / d + 4 end
		h = h / 6
	end
	local light = NAT_HAS(name, { "Glow", "Lamp", "Lantern", "Bulb", "Flame",
		"Headlight", "Taillight", "Beacon", "StringLight", "Finial", "Screen",
		"Gem", "Crystal" })
	if mat == Enum.Material.Neon and not light then
		if NAT_HAS(name, { "Rail", "Frame", "Beam", "Post", "Pipe", "Bar", "Trim", "Gate" }) then
			mat = Enum.Material.Metal
		elseif NAT_HAS(name, { "Stripe", "Ring", "Drain", "Line", "Pad", "Zone" }) then
			mat = Enum.Material.Concrete
		else
			mat = Enum.Material.SmoothPlastic
		end
	end
	if mat == Enum.Material.SmoothPlastic then
		if NAT_HAS(name, { "Grass", "Lawn", "Hedge", "Bush", "Leaf", "Foliage", "Moss" }) then
			mat = Enum.Material.Grass
		elseif NAT_HAS(name, { "Dirt", "Soil", "Mud", "Gravel" }) then
			mat = Enum.Material.Ground
		elseif NAT_HAS(name, { "Rock", "Stone", "Cliff", "Boulder" }) then
			mat = Enum.Material.Rock
		elseif NAT_HAS(name, { "Asphalt", "Road", "Parking" }) then
			mat = Enum.Material.Asphalt
		elseif NAT_HAS(name, { "Sidewalk", "Curb", "Pavement", "Plaza", "Concrete" }) then
			mat = Enum.Material.Concrete
		elseif NAT_HAS(name, { "Water", "Pond", "Pool" }) then
			mat = Enum.Material.Glass
		end
	end
	if light then
		s = math.min(s, 0.58); v = math.min(v, 0.98)
	elseif not NAT_HAS(name, { "Ore" }) then
		if s > 0.62 then s = 0.62 + (s - 0.62) * 0.35 end
		if s > 0.5 and v > 0.92 then v = 0.92 end
		if h > 0.2 and h < 0.45 and s > 0.52 then s = 0.52; v = math.min(v, 0.72) end
		if h >= 0.45 and h < 0.66 and s > 0.56 then s = 0.56; v = math.min(v, 0.84) end
		if h >= 0.72 and s > 0.58 then s = 0.58 end
	end
	if NAT_HAS(name, { "Dirt", "Mud", "Puddle", "Grime", "Oil", "Stain", "Sheen" }) then
		s = s * 0.55; v = v * 0.74
	end
	local c2 = v * s
	local x2 = c2 * (1 - math.abs((h * 6) % 2 - 1))
	local m2 = v - c2
	local r2, g2, b2 = 0, 0, 0
	local seg = math.floor(h * 6) % 6
	if seg == 0 then r2, g2 = c2, x2 elseif seg == 1 then r2, g2 = x2, c2
	elseif seg == 2 then g2, b2 = c2, x2 elseif seg == 3 then g2, b2 = x2, c2
	elseif seg == 4 then r2, b2 = x2, c2 else r2, b2 = c2, x2 end
	return Color3.new(r2 + m2, g2 + m2, b2 + m2), mat
end
local function NAT_TRANSP(name, mat, t)
	t = t or 0
	if t <= 0 then return 0 end
	name = name or ""
	if NAT_HAS(name, { "Ghost", "Crack", "Smoke", "Cloud", "Jelly", "Mist",
		"Steam", "Spray", "Pillar", "Ring", "Orb", "Marker", "Spot", "Mesh",
		"Fence", "Net", "Cage", "Zone" }) then return t end
	if mat == Enum.Material.Glass then return math.min(t, 0.22) end
	if NAT_HAS(name, { "Foam", "Suds", "Bubble", "Soap" }) then return math.min(t, 0.12) end
	if NAT_HAS(name, { "Puddle", "Water", "Sheet", "Sheen" }) then return math.min(t, 0.28) end
	return math.min(t, 0.38)
end
local PAL = {
	cream=C(250,240,216), teal=C(38,148,140), coral=C(216,92,78), sunny=C(232,178,64),
	pink=C(214,118,164), purple=C(128,102,190), sky=C(92,156,204), mint=C(96,186,138),
	orange=C(222,132,62), navy=C(38,54,88), white=C(252,250,244), wood=C(164,108,64),
	darkwood=C(116,76,46), metal=C(158,168,176), dark=C(46,50,62), grass=C(92,156,78),
	soapA=C(238,170,198), soapB=C(150,204,224), soapC=C(242,214,140), soapD=C(172,222,188),
}
local function part(parent, name, shape, size, pos, color, mat, opts)
	opts = opts or {}
	local p = Instance.new("Part")
	p.Name = name; p.Shape = shape or Enum.PartType.Block
	p.Size = size; p.Position = pos; p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic)
	p.Anchored = true
	p.CanCollide = opts.collide == true
	p.CanQuery = opts.action ~= nil or opts.query == true -- DEEP-G: decor never eats LMB clicks
	p.CanTouch = false
	p.CastShadow = (opts.transparency or 0) <= 0.4 and size.X <= 34 and size.Z <= 34 and size.Y > 0.7 and size.X*size.Y*size.Z >= 0.9
	p.Transparency = NAT_TRANSP(p.Name, p.Material, opts.transparency or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	if opts.reflectance then p.Reflectance = opts.reflectance end
	if opts.yaw then p.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(opts.yaw), 0) end
	if opts.pitch then p.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(opts.pitch), math.rad(opts.yaw or 0), 0) end
	if opts.roll then p.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(opts.yaw or 0), math.rad(opts.roll)) end
	if opts.action then p:SetAttribute("SoapAction", opts.action) end
	if opts.station then p:SetAttribute("SoapStation", opts.station) end
	p.Parent = parent
	return p
end
local function box(parent,name,sx,sy,sz,x,y,z,color,mat,opts)
	return part(parent,name,Enum.PartType.Block,Vector3.new(sx,sy,sz),Vector3.new(x,y,z),color,mat,opts)
end
local function cyl(parent,name,r,h,x,y,z,color,mat,opts)
	opts = opts or {}; if not opts.roll and not opts.pitch then opts.roll = 90 end
	return part(parent,name,Enum.PartType.Cylinder,Vector3.new(h,r*2,r*2),Vector3.new(x,y,z),color,mat,opts)
end
local function ball(parent,name,d,x,y,z,color,mat,opts)
	return part(parent,name,Enum.PartType.Ball,Vector3.new(d,d,d),Vector3.new(x,y,z),color,mat,opts)
end
local function ellip(parent,name,sx,sy,sz,x,y,z,color,mat,opts)
	return part(parent,name,Enum.PartType.Ball,Vector3.new(sx,sy,sz),Vector3.new(x,y,z),color,mat,opts)
end
-- square-section beam between two points (branches, braces, rails)
local function beam(parent,name,x1,y1,z1,x2,y2,z2,thick,color,mat,opts)
	opts = opts or {}
	local a,b = Vector3.new(x1,y1,z1), Vector3.new(x2,y2,z2)
	local len = (b-a).Magnitude
	local p = Instance.new("Part")
	p.Name=name; p.Size=Vector3.new(thick,thick,len); p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.Wood); p.Anchored=true
	p.CanCollide = opts.collide == true; p.CanQuery = opts.action ~= nil or opts.query == true; p.CanTouch = false; p.CastShadow = thick >= 0.45
	p.Transparency = NAT_TRANSP(p.Name, p.Material, opts.transparency or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.CFrame = CFrame.lookAt((a+b)/2, b)
	if opts.action then p:SetAttribute("SoapAction", opts.action) end
	p.Parent = parent
	return p
end
local function wedge(parent,name,sx,sy,sz,x,y,z,color,mat,opts)
	opts = opts or {}
	local p = Instance.new("WedgePart")
	p.Name=name; p.Size=Vector3.new(sx,sy,sz); p.Color, p.Material = NATURALIZE(p.Name, color, mat or Enum.Material.SmoothPlastic); p.Anchored=true
	p.CanCollide = opts.collide == true; p.CanQuery = opts.action ~= nil or opts.query == true; p.CanTouch = false; p.CastShadow = (opts.transparency or 0) <= 0.4 and sy > 0.7
	p.Transparency = NAT_TRANSP(p.Name, p.Material, opts.transparency or 0)
	if p.Material == Enum.Material.Glass then p.Reflectance = math.max(p.Reflectance or 0, 0.35) end -- solid glossy glass
	p.CFrame = CFrame.new(x,y,z) * CFrame.Angles(math.rad(opts.pitch or 0), math.rad(opts.yaw or 0), math.rad(opts.roll or 0))
	p.Parent = parent
	return p
end
local function sign(parent, text, sx, sy, x, y, z, bg, fg, yaw)
	local p = box(parent,"Sign",sx,sy,0.35,x,y,z,bg,Enum.Material.SmoothPlastic,{yaw=yaw or 0})
	-- Face=Back (+Z): players approach signs from +Z; Front (-Z) put
	-- every sign's text facing into the plot, blank board to arrivals.
	local gui = Instance.new("SurfaceGui"); gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(600, math.floor(600*sy/sx)); gui.Parent = p
	local t = Instance.new("TextLabel"); t.Size = UDim2.fromScale(1,1)
	t.BackgroundTransparency = 1; t.Text = text; t.TextColor3 = fg
	t.Font = Enum.Font.GothamBlack; t.TextScaled = true; t.Parent = gui
	return p
end
local function prompt(parentPart, text, hold)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = text; pr.ObjectText = "Soap Factory"
	pr.HoldDuration = hold or 0.4; pr.MaxActivationDistance = 14
	pr.KeyboardKeyCode = Enum.KeyCode.E; pr.Parent = parentPart
	return pr
end

-- ---------- decorative model builders ----------
local function awning(parent, x, y, z, w, c1, c2, yaw)
	local g = Instance.new("Model"); g.Name = "Awning"; g.Parent = parent
	local n = 8
	for i=0,n-1 do
		local lx = -w/2 + w*(i+0.5)/n
		local rad = math.rad(yaw or 0)
		local wx = x + lx*math.cos(rad); local wz = z - lx*math.sin(rad)
		box(g,"Stripe",w/n,0.25,4.4,wx,y,wz,(i%2==0) and c1 or c2,Enum.Material.Fabric,{pitch=-18,yaw=yaw})
		local fx = x + lx*math.cos(rad) + 2.05*math.sin(rad)
		local fz = z - lx*math.sin(rad) + 2.05*math.cos(rad)
		ellip(g,"AwningValance",w/n*0.98,(w/n)*0.55,0.34,fx,y-0.62,fz,(i%2==0) and c1 or c2,Enum.Material.Fabric,{yaw=yaw})
	end
	return g
end
local function lantern(parent,x,y,z,color)
	cyl(parent,"LanternPost",0.16,6,x,y+3,z,PAL.dark,Enum.Material.Metal,{roll=0})
	local globe = ellip(parent,"LanternGlobe",1.05,1.3,1.05,x,y+6.4,z,color,Enum.Material.Neon)
	box(parent,"LanternBase",1.5,0.9,1.5,x,y+0.45,z,PAL.dark,Enum.Material.Concrete,{collide=true})
	for _,d in ipairs({{-0.62,-0.62},{0.62,-0.62},{-0.62,0.62},{0.62,0.62}}) do
		box(parent,"LanternCage",0.16,1.7,0.16,x+d[1],y+6.4,z+d[2],PAL.navy,Enum.Material.Metal)
	end
	wedge(parent,"LanternRoofL",2,0.95,1.15,x,y+7.55,z-0.52,PAL.navy,Enum.Material.Slate,{yaw=180})
	wedge(parent,"LanternRoofR",2,0.95,1.15,x,y+7.55,z+0.52,PAL.navy,Enum.Material.Slate)
	box(parent,"LanternBand",1.45,0.22,1.45,x,y+5.6,z,PAL.sunny,Enum.Material.Metal)
	local l = Instance.new("PointLight"); l.Color = color; l.Range = 16; l.Brightness = 0.35
	l.Parent = globe -- was FindFirstChild: every light stacked on lantern #1
end
local function tree(parent,x,z,s,leaf)
	-- DEEP ROUND: modeled tree (was 4 candy spheres on a stick).
	-- Mulch disc + stone ring, root flares, tapered trunk with bark
	-- ridges, 5 two-segment branches, 3 flattened canopy layers with
	-- a darker underside + fringe clusters, sparse small fruit.
	local g = Instance.new("Model"); g.Name="Tree"; g.Parent=parent
	local bark, barkHi = C(96,64,40), C(128,88,54)
	local leafDark = C(38,150,72); local leafMid = leaf or C(58,190,92)
	local leafHi = C(120,225,120)
	cyl(g,"Mulch",2.9*s,0.35,x,0.18,z,C(104,76,50),Enum.Material.Ground,{roll=0})
	for i=1,8 do local a=i/8*6.283
		ellip(g,"MulchStone",0.85*s,0.5*s,0.65*s,x+math.cos(a)*2.75*s,0.3,z+math.sin(a)*2.75*s,
			C(196,188,172),Enum.Material.Slate,{yaw=math.deg(a)})
	end
	for i=1,5 do local a=i/5*6.283+0.4 -- root flares
		beam(g,"Root",x,1.15*s,z,x+math.cos(a)*2.1*s,0.12,z+math.sin(a)*2.1*s,0.62*s,bark,Enum.Material.Wood)
	end
	cyl(g,"TrunkBase",1.05*s,3.2*s,x,1.6*s,z,bark,Enum.Material.Wood,{roll=0,collide=true})
	cyl(g,"TrunkMid",0.78*s,3.4*s,x+0.18*s,4.6*s,z,barkHi,Enum.Material.Wood,{roll=0})
	cyl(g,"TrunkTop",0.52*s,3.2*s,x+0.42*s,7.4*s,z,bark,Enum.Material.Wood,{roll=0})
	for i=1,6 do local a=i/6*6.283 -- bark ridges up the trunk
		box(g,"BarkRidge",0.3*s,5.6*s,0.3*s,x+math.cos(a)*0.92*s,3.4*s,z+math.sin(a)*0.92*s,
			(i%2==0) and barkHi or C(76,50,32),Enum.Material.Wood,{yaw=math.deg(a)})
	end
	ellip(g,"TrunkKnot",0.62*s,0.8*s,0.4*s,x+0.95*s,3.1*s,z+0.3*s,C(76,50,32),Enum.Material.Wood)
	local tips={}
	for i=1,5 do local a=i/5*6.283+0.7 -- branches, two tapered segments
		local mx,my,mz = x+0.4*s+math.cos(a)*2.2*s,(8.6+(i%2)*0.9)*s,z+math.sin(a)*2.2*s
		local tx,ty,tz = x+0.4*s+math.cos(a)*4.1*s,(10.6+(i%3)*0.8)*s,z+math.sin(a)*4.1*s
		beam(g,"Branch",x+0.35*s,7.2*s,z,mx,my,mz,0.52*s,bark,Enum.Material.Wood)
		beam(g,"BranchTip",mx,my,mz,tx,ty,tz,0.3*s,barkHi,Enum.Material.Wood)
		tips[i]={tx,ty,tz}
	end
	beam(g,"Leader",x+0.42*s,8.6*s,z,x+0.7*s,12.4*s,z,0.34*s,bark,Enum.Material.Wood)
	-- canopy: dark underside, mid layer, sunlit top (flattened, offset)
	ellip(g,"CanopyUnder",9.6*s,3.4*s,9.6*s,x+0.4*s,10.2*s,z,leafDark,Enum.Material.Grass)
	ellip(g,"CanopyMid",8.6*s,3.8*s,8.6*s,x+0.1*s,11.6*s,z-0.3*s,leafMid,Enum.Material.Grass)
	ellip(g,"CanopyTop",6.2*s,3.2*s,6.2*s,x+0.7*s,13.1*s,z+0.2*s,leafHi,Enum.Material.Grass)
	for i,t in ipairs(tips) do -- fringe clusters at branch tips
		ellip(g,"LeafCluster",3.6*s,2.2*s,3.6*s,t[1],t[2]+0.7*s,t[3],
			(i%2==0) and leafMid or leafHi,Enum.Material.Grass)
		ellip(g,"LeafClusterLow",2.7*s,1.7*s,2.7*s,t[1]*0.92+x*0.08,t[2]-0.5*s,t[3]*0.92+z*0.08,
			leafDark,Enum.Material.Grass)
	end
	for i=1,6 do local a=i*1.13 -- small fruit tucked under the rim
		ellip(g,"Fruit",0.5*s,0.62*s,0.5*s,x+math.cos(a)*4.3*s,(9.3+(i%3)*0.7)*s,z+math.sin(a)*4.3*s,
			PAL.coral,Enum.Material.SmoothPlastic)
	end
	return g
end
local function crate(parent,x,y,z,s,color)
	box(parent,"Crate",s,s,s,x,y,z,color,Enum.Material.WoodPlanks,{collide=true})
	box(parent,"CrateTrim",s+0.15,s*0.18,s+0.15,x,y+s*0.32,z,PAL.darkwood,Enum.Material.Wood)
	box(parent,"CrateTrim2",s+0.15,s*0.18,s+0.15,x,y-s*0.32,z,PAL.darkwood,Enum.Material.Wood)
end
local function barrel(parent,x,z,color)
	cyl(parent,"Barrel",1.15,3,x,1.5,z,color,Enum.Material.Metal,{roll=0,collide=true})
	cyl(parent,"BarrelBand",1.22,0.35,x,2.4,z,PAL.metal,Enum.Material.Metal,{roll=0})
	cyl(parent,"BarrelBand2",1.22,0.35,x,0.7,z,PAL.metal,Enum.Material.Metal,{roll=0})
end
local function bottle(parent,x,y,z,color,s)
	s = s or 1
	cyl(parent,"Bottle",0.45*s,1.7*s,x,y+0.85*s,z,color,Enum.Material.Glass,{roll=0})
	cyl(parent,"BottleNeck",0.2*s,0.7*s,x,y+2*s,z,color,Enum.Material.Glass,{roll=0})
	cyl(parent,"BottleCap",0.26*s,0.35*s,x,y+2.45*s,z,PAL.sunny,Enum.Material.Metal,{roll=0})
	box(parent,"BottleLabel",0.95*s,0.8*s,0.95*s,x,y+0.85*s,z,PAL.white,Enum.Material.SmoothPlastic)
end
local function soapStack(parent,x,y,z,n)
	local cols = {PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD,PAL.pink,PAL.mint}
	for i=1,n do
		local b = box(parent,"SoapBar",2.2,0.75,1.4,x,y+0.4+(i-1)*0.78,z,cols[(i%#cols)+1],
			Enum.Material.SmoothPlastic,{yaw=(i%2==0) and 12 or -10})
		box(parent,"SoapSwirl",1.5,0.16,0.7,x,y+0.82+(i-1)*0.78,z,PAL.white,Enum.Material.SmoothPlastic,{yaw=(i%2==0) and 12 or -10})
		local _ = b
	end
end
local function npc(parent,x,z,shirt,pants,skin,hair,hatColor,face) -- face=+1 looks +Z (toward arrivals)
	local m = Instance.new("Model"); m.Name = "NPC"; m.Parent = parent
	-- sweepA segmented limbs (was single box leg/arm = block NPC)
	box(m,"LegL",0.78,1.15,0.88,x-0.45,1.68,z,pants,Enum.Material.Fabric) -- thigh
	box(m,"LegR",0.78,1.15,0.88,x+0.45,1.68,z,pants,Enum.Material.Fabric)
	ball(m,"KneeL",0.62,x-0.45,1.08,z+ (face or -1)*0.18,pants,Enum.Material.Fabric)
	ball(m,"KneeR",0.62,x+0.45,1.08,z+ (face or -1)*0.18,pants,Enum.Material.Fabric)
	box(m,"ShinL",0.62,1.05,0.7,x-0.45,0.55,z,pants,Enum.Material.Fabric)
	box(m,"ShinR",0.62,1.05,0.7,x+0.45,0.55,z,pants,Enum.Material.Fabric)
	local f=face or -1
	box(m,"ShoeL",0.85,0.4,1.25,x-0.45,0.2,z+f*0.15,PAL.white,Enum.Material.SmoothPlastic)
	box(m,"ShoeR",0.85,0.4,1.25,x+0.45,0.2,z+f*0.15,PAL.white,Enum.Material.SmoothPlastic)
	box(m,"Torso",2,2.4,1.05,x,3.4,z,shirt,Enum.Material.Fabric)
	box(m,"Apron",1.6,1.7,0.18,x,3.15,z+f*0.62,PAL.white,Enum.Material.Fabric)
	box(m,"ArmL",0.68,1.15,0.78,x-1.4,3.95,z,shirt,Enum.Material.Fabric) -- upper arm
	box(m,"ArmR",0.68,1.15,0.78,x+1.4,3.95,z,shirt,Enum.Material.Fabric)
	ball(m,"ElbowL",0.55,x-1.4,3.35,z-f*0.12,shirt,Enum.Material.Fabric)
	ball(m,"ElbowR",0.55,x+1.4,3.35,z-f*0.12,shirt,Enum.Material.Fabric)
	box(m,"ForearmL",0.55,1.05,0.62,x-1.4,2.8,z+f*0.18,skin,Enum.Material.SmoothPlastic)
	box(m,"ForearmR",0.55,1.05,0.62,x+1.4,2.8,z+f*0.18,skin,Enum.Material.SmoothPlastic)
	ball(m,"HandL",0.7,x-1.4,2.15,z,skin,Enum.Material.SmoothPlastic)
	ball(m,"HandR",0.7,x+1.4,2.15,z,skin,Enum.Material.SmoothPlastic)
	ball(m,"Head",1.65,x,5.35,z,skin,Enum.Material.SmoothPlastic)
	ellip(m,"Hair",1.8,1.15,1.8,x,5.95,z-f*0.22,hair,Enum.Material.SmoothPlastic)
	ellip(m,"HairBack",1.7,1.5,0.8,x,5.35,z-f*0.62,hair,Enum.Material.SmoothPlastic)
	ball(m,"EyeL",0.22,x-0.34,5.5,z+f*0.78,PAL.dark,Enum.Material.SmoothPlastic)
	ball(m,"EyeR",0.22,x+0.34,5.5,z+f*0.78,PAL.dark,Enum.Material.SmoothPlastic)
	ellip(m,"CheekL",0.4,0.28,0.2,x-0.55,5.15,z+f*0.72,PAL.pink,Enum.Material.SmoothPlastic)
	ellip(m,"CheekR",0.4,0.28,0.2,x+0.55,5.15,z+f*0.72,PAL.pink,Enum.Material.SmoothPlastic)
	if hatColor then
		cyl(m,"HatBrim",1.25,0.22,x,6.05,z,hatColor,Enum.Material.Fabric,{roll=0})
		cyl(m,"HatTop",0.85,0.8,x,6.5,z,hatColor,Enum.Material.Fabric,{roll=0})
	end
	m:SetAttribute("BaseY", 0); m:SetAttribute("Phase", math.random()*6.28)
	return m
end

-- ---------- world ----------
local world = Instance.new("Folder"); world.Name = "SoapWorld"; world.Parent = WS
-- ground + plaza (vibrant, textured by pattern)
box(world,"Ground",380,2,300,0,-1,0, -- hub-compact: was 560x420 (plots at +-135 kept)
	C(84,200,96),Enum.Material.Grass,{collide=true})
-- DEEP ROUND ground: mowing bands across the whole field (subtle two
-- greens), deterministic speckle patches, stone paths plaza->each
-- plot gate with edging + hedges, plaza trim. Flat slab is gone.
for i=-10,10 do
	box(world,"MowBand",27,0.14,420,i*27,0.07,10,(i%2==0) and C(92,208,102) or C(85,200,95),Enum.Material.Grass)
end
for i=1,90 do -- speckle: flattened discs, deterministic, off plots/plaza/road
	local gx=-265+((i*47)%530); local gz=-185+((i*61)%370)
	local onPlot = gz>-48 and gz<48 and (math.abs(math.abs(gx)-45)<46 or math.abs(math.abs(gx)-135)<46)
	if not onPlot and not (gz>58 and gz<140) then
		cyl(world,"GrassPatch",2.2+(i%4)*1.1,0.16,gx,0.16,gz,
			({C(70,186,86),C(102,216,108),C(88,198,84)})[(i%3)+1],Enum.Material.Grass,{roll=0})
		if i%3==0 then -- blade tuft: 3 crossed angled blades, not a ball
			for k=1,3 do box(world,"GrassBlade",0.22,1.5,0.55,gx+(k-2)*0.45,0.8,gz,
				C(52,180,80),Enum.Material.Grass,{roll=(k-2)*22,yaw=k*55}) end
		end
	end
end
for _,px in ipairs({-135,-45,45,135}) do -- path plaza -> plot gate
	for j=0,6 do
		box(world,"GatePathSlab",9,0.34,4.6,px,0.2,64-j*3.6,(j%2==0) and C(232,220,196) or C(216,200,172),Enum.Material.Slate,{collide=true})
		box(world,"GatePathJoint",9.2,0.38,0.35,px,0.22,62.2-j*3.6,C(170,156,132),Enum.Material.Slate)
	end
	for _,side in ipairs({-1,1}) do -- hedge + planter balls->layered shrubs
		box(world,"Hedge",3,2.2,24,px+side*7.5,1.1,52,C(44,158,78),Enum.Material.Grass,{collide=true})
		for j=0,4 do ellip(world,"HedgeTop",3.4,1.5,4.6,px+side*7.5,2.6,43+j*4.8,
			(j%2==0) and C(64,190,96) or C(52,174,86),Enum.Material.Grass) end
		for j=0,3 do ellip(world,"HedgeFlower",0.55,0.5,0.55,px+side*6.1,2.1,45+j*5.4,
			({PAL.pink,PAL.sunny,PAL.white})[(j%3)+1],Enum.Material.SmoothPlastic) end
	end
	lantern(world,px-10,0,66,PAL.sunny); lantern(world,px+10,0,66,PAL.teal)
end
for i=-6,6 do for j=-2,2 do -- hub-compact plaza 130 wide, was 270
	local c = ((i+j)%2==0) and PAL.cream or C(255,214,165)
	box(world,"PlazaTile",9.6,0.35,9.6,i*10,0.18,86+j*10,c,Enum.Material.Marble,{collide=true})
end end
box(world,"PlazaTrimF",132,0.55,2.4,0,0.3,63.5,PAL.teal,Enum.Material.SmoothPlastic,{collide=true})
box(world,"PlazaTrimB",132,0.55,2.4,0,0.3,108.5,PAL.teal,Enum.Material.SmoothPlastic,{collide=true})
for i=-3,3 do if i~=0 then -- hub-compact: fewer planters, clear paths
	local px=i*19
	box(world,"PlazaPlanterBox",7,1.7,3,px,0.85,68,PAL.coral,Enum.Material.Brick,{collide=true})
	box(world,"PlazaPlanterSoil",6.6,0.4,2.6,px,1.8,68,C(110,72,44),Enum.Material.Ground)
	for f=1,5 do
		cyl(world,"PlazaStem",0.14,1.7,px-2.6+f*1.3,2.8,68,C(52,170,80),Enum.Material.Grass,{roll=0})
		ellip(world,"PlazaFlower",0.95,0.55,0.95,px-2.6+f*1.3,3.85,68,
			({PAL.pink,PAL.sunny,PAL.purple,PAL.white,PAL.coral})[f],Enum.Material.SmoothPlastic)
		ellip(world,"PlazaLeaf",0.8,0.3,0.45,px-2.2+f*1.3,2.9,68.3,C(64,190,96),Enum.Material.Grass,{yaw=35})
	end
end end
box(world,"Sidewalk",380,0.42,6,0,0.22,110,C(205,200,190),Enum.Material.Concrete,{collide=true})
for i=-26,26 do box(world,"SidewalkJoint",0.35,0.46,6,i*10.5,0.24,110,C(165,158,146),Enum.Material.Concrete) end
box(world,"Road",380,0.3,18,0,0.16,122,PAL.dark,Enum.Material.Asphalt,{collide=true})
box(world,"CurbF",380,0.65,1.1,0,0.34,113.4,C(180,174,162),Enum.Material.Concrete,{collide=true})
box(world,"CurbB",380,0.65,1.1,0,0.34,130.6,C(180,174,162),Enum.Material.Concrete,{collide=true})
for i=-26,26 do box(world,"RoadLine",5,0.38,0.8,i*10,0.2,122,PAL.sunny,Enum.Material.SmoothPlastic) end
-- fountain with bubbles
cyl(world,"FountainBasin",9,2.2,0,1.1,86,PAL.sky,Enum.Material.Marble,{roll=0,collide=true})
cyl(world,"FountainRim",9.5,0.7,0,2.35,86,PAL.white,Enum.Material.Marble,{roll=0,collide=true})
cyl(world,"FountainPlinth",10.4,0.5,0,0.25,86,C(220,210,192),Enum.Material.Slate,{roll=0,collide=true})
for i=1,12 do local a=i/12*6.283
	box(world,"FountainPanel",3.6,1.7,0.4,math.cos(a)*9.15,1.15,86+math.sin(a)*9.15,
		(i%2==0) and PAL.teal or PAL.sky,Enum.Material.Marble,{yaw=-math.deg(a)+90})
end
cyl(world,"FountainWater",8,0.5,0,2.2,86,C(120,230,255),Enum.Material.Glass,{roll=0})
cyl(world,"FountainStem",1.2,6,0,5,86,PAL.white,Enum.Material.Marble,{roll=0})
cyl(world,"FountainBowl",3.6,1,0,7.6,86,PAL.white,Enum.Material.Marble,{roll=0})
cyl(world,"FountainBowlWater",3.1,0.4,0,8.15,86,C(150,235,255),Enum.Material.Glass,{roll=0})
for i=1,6 do local a=i/6*6.283
	beam(world,"FountainSpout",0,9.6,86,math.cos(a)*3.2,8.3,86+math.sin(a)*3.2,0.34,C(190,245,255),Enum.Material.Glass)
end
ball(world,"FountainBubble",2.1,0,10.1,86,C(210,250,255),Enum.Material.Glass,{transparency=0.25})
for i=1,14 do
	local a=i/14*6.283
	ball(world,"Bubble",0.8+(i%3)*0.35,math.cos(a)*6,3+(i%4),86+math.sin(a)*6,C(220,250,255),Enum.Material.Glass,{transparency=0.35})
end
sign(world,"SOAP FACTORY TYCOON",44,7,0,17,66,PAL.purple,PAL.white)
box(world,"ArchL",2.4,15,2.4,-23,7.5,66,PAL.coral,Enum.Material.Brick,{collide=true})
box(world,"ArchR",2.4,15,2.4,23,7.5,66,PAL.teal,Enum.Material.Brick,{collide=true})
box(world,"ArchBeam",52,1.6,3.2,0,15.8,66,PAL.darkwood,Enum.Material.Wood,{collide=true})
for _,dx in ipairs({-23,23}) do
	box(world,"ArchPierCap",3.6,1,3.6,dx,15.4,66,PAL.cream,Enum.Material.Marble)
	box(world,"ArchPierBase",3.8,1.6,3.8,dx,0.8,66,C(220,210,192),Enum.Material.Slate,{collide=true})
	for r=1,6 do box(world,"ArchBrickRow",2.7,0.32,2.7,dx,r*2.3,66,C(255,190,190),Enum.Material.Brick) end
end
for i=1,5 do local hx=-16+i*8 -- hanging caged lanterns under beam
	cyl(world,"ArchChain",0.09,2.2,hx,13.9,66,PAL.dark,Enum.Material.Metal,{roll=0})
	ellip(world,"ArchLantern",1,1.3,1,hx,12.2,66,({PAL.pink,PAL.sunny,PAL.sky,PAL.mint,PAL.coral})[i],Enum.Material.Neon)
	box(world,"ArchLanternCap",1.5,0.35,1.5,hx,13.05,66,PAL.navy,Enum.Material.Metal)
end
for i=1,7 do ellip(world,"ArchBubble",1.05,1.05,1.05,-18+i*6,21.6+(i%2)*0.7,66,
	C(215,250,255),Enum.Material.Glass,{transparency=0.35}) end
-- (tree rows live with the city/street builders below)
local function cityBuilding(x,z,w,d,h,col,roofCol,gabled,seed)
	-- DEEP ROUND city: upright facade, plinth, pilasters, floor bands,
	-- framed windows with mullions/sills (lit + dark glass), shopfront
	-- with awning + door, parapet or true gable roof meeting at a ridge.
	local g = Instance.new("Model"); g.Name="CityBuilding"; g.Parent=world
	local trim = PAL.cream
	box(g,"CityPlinth",w+2,2.2,d+2,x,1.1,z,C(196,186,170),Enum.Material.Slate,{collide=true})
	box(g,"CityBody",w,h,d,x,h/2+2,z,col,Enum.Material.Brick,{collide=true})
	for _,sx in ipairs({-1,1}) do -- corner pilasters + quoins
		box(g,"CityPilaster",2.2,h,2.2,x+sx*(w/2-0.6),h/2+2,z+d/2-0.6,trim,Enum.Material.Marble)
		for q=1,math.floor(h/6) do
			box(g,"CityQuoin",2.7,1.1,2.7,x+sx*(w/2-0.6),2+q*6,z+d/2-0.6,C(240,228,205),Enum.Material.Marble)
		end
	end
	local floors = math.max(2,math.floor(h/9))
	for f=1,floors do
		local wy = 2+f*(h/(floors+0.4))
		box(g,"CityBand",w+0.7,0.65,d+0.7,x,wy-3.4,z,trim,Enum.Material.Marble)
		for wx=-1,1 do
			local px=x+wx*(w/3.1)
			local lit = ((f*3+wx+seed)%3~=0)
			box(g,"CityWinFrame",4.7,5.9,0.55,px,wy,z+d/2+0.15,trim,Enum.Material.Marble)
			box(g,"CityWindow",3.9,5.1,0.4,px,wy,z+d/2+0.32,
				lit and C(255,224,150) or C(120,185,220),lit and Enum.Material.Neon or Enum.Material.Glass)
			box(g,"CityMullionV",0.32,5.1,0.5,px,wy,z+d/2+0.4,trim,Enum.Material.Marble)
			box(g,"CityMullionH",3.9,0.32,0.5,px,wy,z+d/2+0.4,trim,Enum.Material.Marble)
			box(g,"CitySill",5.2,0.55,1,px,wy-3.25,z+d/2+0.35,trim,Enum.Material.Marble)
			if f==floors then box(g,"CityWinArch",5,0.8,0.7,px,wy+3.3,z+d/2+0.2,roofCol,Enum.Material.Slate) end
		end
		for _,sx in ipairs({-1,1}) do -- side windows so corners read solid
			box(g,"CitySideWin",0.45,4.6,3.6,x+sx*(w/2+0.12),wy,z,
				((f+seed)%2==0) and C(255,224,150) or C(120,185,220),Enum.Material.Glass)
		end
	end
	-- shopfront: glass, door, awning, sign band
	box(g,"CityShopGlass",w*0.62,5.6,0.5,x-w*0.12,4.6,z+d/2+0.2,C(160,220,240),Enum.Material.Glass)
	for m=-2,2 do box(g,"CityShopMullion",0.4,5.6,0.6,x-w*0.12+m*w*0.13,4.6,z+d/2+0.3,PAL.dark,Enum.Material.Metal) end
	box(g,"CityDoor",4.4,7,0.6,x+w*0.36,4.4,z+d/2+0.2,PAL.darkwood,Enum.Material.Wood)
	box(g,"CityDoorGlass",3.2,3.6,0.7,x+w*0.36,5.6,z+d/2+0.25,C(190,235,250),Enum.Material.Glass)
	ball(g,"CityDoorKnob",0.55,x+w*0.36-1.6,4.2,z+d/2+0.65,PAL.sunny,Enum.Material.Metal)
	awning(g,x,8.6,z+d/2+1.6,w*0.92,roofCol,PAL.white,0)
	box(g,"CitySignBand",w*0.8,2,0.6,x,11,z+d/2+0.25,PAL.navy,Enum.Material.SmoothPlastic)
	local topY = h+2
	if gabled then
		local rise = d*0.34; local slope = math.sqrt((d/2+1.6)^2+rise^2)
		local ang = math.deg(math.atan2(rise,d/2+1.6))
		box(g,"CityRoofF",w+3,0.7,slope,x,topY+rise/2,z+(d/4+0.8),roofCol,Enum.Material.Slate,{pitch=ang})
		box(g,"CityRoofB",w+3,0.7,slope,x,topY+rise/2,z-(d/4+0.8),roofCol,Enum.Material.Slate,{pitch=-ang})
		box(g,"CityRidge",w+3.4,0.9,1.4,x,topY+rise+0.3,z,PAL.dark,Enum.Material.Slate)
		for _,sx in ipairs({-1,1}) do -- gable triangles close the ends
			wedge(g,"CityGable",d,rise,1.2,x+sx*(w/2-0.6),topY+rise/2,z,col,Enum.Material.Brick,{yaw=90})
		end
		for r=1,3 do box(g,"CityShingleRow",w+3.1,0.32,0.5,x,topY+r*rise/3.4,z+d/2+1.4-r*(d/2)/3.4,
			C(60,70,110),Enum.Material.Slate) end
		box(g,"CityChimney",3.2,6.5,3.2,x+w*0.3,topY+rise+1.6,z,PAL.coral,Enum.Material.Brick)
		box(g,"CityChimneyCap",4,0.8,4,x+w*0.3,topY+rise+5,z,C(220,210,192),Enum.Material.Slate)
	else
		box(g,"CityCornice",w+2.4,1.3,d+2.4,x,topY+0.6,z,trim,Enum.Material.Marble)
		box(g,"CityParapetF",w+1.6,2.2,1.1,x,topY+2,z+d/2+0.4,col,Enum.Material.Brick)
		box(g,"CityParapetB",w+1.6,2.2,1.1,x,topY+2,z-d/2-0.4,col,Enum.Material.Brick)
		for _,sx in ipairs({-1,1}) do box(g,"CityParapetS",1.1,2.2,d+1.6,x+sx*(w/2+0.4),topY+2,z,col,Enum.Material.Brick) end
		box(g,"CityRoofDeck",w,0.6,d,x,topY+1.4,z,C(120,118,125),Enum.Material.Concrete)
		box(g,"CityRoofBox",7,3.4,6,x-w*0.25,topY+3.4,z-2,PAL.metal,Enum.Material.Metal)
		cyl(g,"CityVent",1.1,3.6,x+w*0.28,topY+3.4,z+3,PAL.metal,Enum.Material.Metal,{roll=0})
		cyl(g,"CityVentCap",1.7,0.6,x+w*0.28,topY+5.4,z+3,PAL.dark,Enum.Material.Metal,{roll=0})
	end
	return g
end
local cityCols = {C(255,170,195),C(150,210,245),C(255,215,140),C(165,235,190),C(255,175,150),C(195,175,250)}
local roofCols = {PAL.navy,C(190,80,70),C(40,140,140),C(120,80,170)}
for i=1,8 do -- hub-compact: fewer street trees/planters
	local x=-240+i*30
	box(world,"StreetPlanter",6,1.5,6,x,0.75,136,PAL.coral,Enum.Material.Brick,{collide=true})
	tree(world,x,136,0.9+(i%3)*0.15,C(58,190,92))
end
for i=1,4 do
	local a=i/4*6.283+0.78; local bx,bz=math.cos(a)*17,86+math.sin(a)*17
	box(world,"PlazaBench",8,0.7,2.6,bx,1.6,bz,PAL.wood,Enum.Material.WoodPlanks,{yaw=-math.deg(a)+90,collide=true})
	box(world,"PlazaBenchBack",8,0.55,0.5,bx+math.cos(a)*1.3,3.4,bz+math.sin(a)*1.3,PAL.darkwood,Enum.Material.Wood,{yaw=-math.deg(a)+90})
	box(world,"PlazaBenchBack2",8,0.55,0.5,bx+math.cos(a)*1.3,2.45,bz+math.sin(a)*1.3,PAL.wood,Enum.Material.WoodPlanks,{yaw=-math.deg(a)+90})
	cyl(world,"PlazaPlanter",2.3,1.9,math.cos(a+0.78)*15,0.95,86+math.sin(a+0.78)*15,PAL.coral,Enum.Material.Brick,{roll=0,collide=true})
	ellip(world,"PlazaBush",3.9,2.3,3.9,math.cos(a+0.78)*15,2.9,86+math.sin(a+0.78)*15,C(52,180,92),Enum.Material.Grass)
	ellip(world,"PlazaBushTop",2.8,1.7,2.8,math.cos(a+0.78)*15,4,86+math.sin(a+0.78)*15,C(96,215,120),Enum.Material.Grass)
	for f=1,4 do ball(world,"PlazaFlower",0.75,math.cos(a+0.78)*15+math.sin(f*1.8)*1.4,4.2,86+math.sin(a+0.78)*15+math.cos(f*1.8)*1.4,({PAL.pink,PAL.sunny,PAL.purple,PAL.white})[f],Enum.Material.SmoothPlastic) end
end
for i=1,6 do box(world,"Crosswalk",3.4,0.42,15,-16+i*6.4,0.22,122,PAL.white,Enum.Material.SmoothPlastic) end
for i=1,9 do -- clouds: flattened overlapping puffs, flat base
	local cx,cy,cz=-230+i*56,64+(i%3)*9,-90+(i%4)*42
	ellip(world,"Cloud",26+(i%3)*7,6.5,13,cx,cy,cz,PAL.white,Enum.Material.SmoothPlastic,{transparency=0.18})
	ellip(world,"CloudPuff",15,8,11,cx-7,cy+2.6,cz,PAL.white,Enum.Material.SmoothPlastic,{transparency=0.18})
	ellip(world,"CloudPuff2",12,6.5,10,cx+8,cy+1.8,cz+1,PAL.white,Enum.Material.SmoothPlastic,{transparency=0.22})
	ellip(world,"CloudShade",22,3.4,11,cx,cy-2.6,cz,C(225,238,250),Enum.Material.SmoothPlastic,{transparency=0.25})
end

-- ---------- plots ----------
local PLOT_X = {-135,-45,45,135}
local plots = {}
local function stationVisual(plot, st, ox)
	local g = Instance.new("Model"); g.Name = "Station_"..st.id; g.Parent = plot.folder
	local accent = ({table=PAL.sunny,press=PAL.coral,conveyor=PAL.teal,mixer=PAL.sky,mold=PAL.teal,scent=PAL.pink,garden=PAL.mint,pack=PAL.orange,store=PAL.coral,truck=PAL.purple,rooftop=PAL.sunny})[st.id]
	if st.id=="table" then
		box(g,"BenchTop",16,1,8,ox-18,3.6,2,PAL.wood,Enum.Material.WoodPlanks,{collide=true})
		for i=1,6 do box(g,"BenchPlankLine",16,0.18,0.35,ox-18,4.18,-1.2+i*1.25,PAL.darkwood,Enum.Material.Wood) end
		for _,dx in ipairs({-7,7}) do for _,dz in ipairs({-3,3}) do box(g,"BenchLeg",1,3.6,1,ox-18+dx,1.8,2+dz,PAL.darkwood,Enum.Material.Wood,{collide=true}) end end
		cyl(g,"BenchBowl",2.6,1.6,ox-22,4.9,2,PAL.coral,Enum.Material.Metal,{roll=0})
		cyl(g,"BenchSoap",2.2,0.5,ox-22,5.8,2,PAL.soapA,Enum.Material.SmoothPlastic,{roll=0})
		soapStack(g,ox-14,4.2,2,5)
		for i=1,4 do bottle(g,ox-25+i*2.4,4.2,5,({PAL.pink,PAL.sky,PAL.mint,PAL.orange})[i],1) end
		awning(g,ox-18,11,1,19,PAL.sunny,PAL.white,0)
		for _,dx in ipairs({-8.5,8.5}) do cyl(g,"BenchPost",0.35,11,ox-18+dx,5.5,-1,PAL.darkwood,Enum.Material.Wood,{roll=0}) end
		sign(g,"WORK TABLE",13,2.6,ox-18,13.2,1,PAL.navy,PAL.sunny)
	elseif st.id=="press" or st.id=="conveyor" then
		-- modeled press / conveyor are the gated core models in buildPlot
		box(g,"StageMarker",1,1,1,ox,0.2,-44,PAL.white,Enum.Material.SmoothPlastic,{transparency=1})
	elseif st.id=="mixer" then
		cyl(g,"Tank",4.2,9,ox-24,4.5,-18,PAL.metal,Enum.Material.Metal,{roll=0,collide=true})
		cyl(g,"TankLiquid",3.7,1,ox-24,9.2,-18,PAL.soapB,Enum.Material.Glass,{roll=0})
		cyl(g,"MixerPipe",0.6,8,ox-20,8,-18,PAL.coral,Enum.Material.Metal,{pitch=0,roll=90})
		for i=1,8 do ball(g,"Bubble",0.7+(i%3)*0.3,ox-24+math.sin(i*2)*2.6,10+(i%3),-18+math.cos(i*2)*2.6,C(220,250,255),Enum.Material.Glass,{transparency=0.3}) end
		box(g,"MixerBase",10,1.4,10,ox-24,0.7,-18,PAL.teal,Enum.Material.DiamondPlate,{collide=true})
		for _,d in ipairs({{-4,-4},{4,-4},{-4,4},{4,4}}) do box(g,"TankLeg",0.8,2.4,0.8,ox-24+d[1],1.2,-18+d[2],PAL.dark,Enum.Material.Metal) end
		for i=1,3 do cyl(g,"TankBand",4.35,0.5,ox-24,2.6+i*2.6,-18,PAL.teal,Enum.Material.Metal,{roll=0}) end
		cyl(g,"Gauge",0.95,0.4,ox-24,7,-13.6,PAL.white,Enum.Material.SmoothPlastic,{pitch=90,roll=0})
		box(g,"GaugeNeedle",0.16,0.85,0.5,ox-24,7.25,-13.5,PAL.coral,Enum.Material.SmoothPlastic,{roll=35})
		cyl(g,"ValveWheel",1.15,0.35,ox-19.4,4.4,-18,PAL.coral,Enum.Material.Metal,{roll=90})
		for i=1,4 do box(g,"ValveSpoke",0.28,2.1,0.3,ox-19.4,4.4,-18,PAL.coral,Enum.Material.Metal,{roll=i*45}) end
		for i=1,5 do box(g,"LadderRung",2,0.3,0.3,ox-28.6,1.6+i*1.7,-14.2,PAL.metal,Enum.Material.Metal) end
		for _,dx in ipairs({-1.1,1.1}) do box(g,"LadderRail",0.32,9.4,0.32,ox-28.6+dx,5.4,-14.2,PAL.metal,Enum.Material.Metal) end
	elseif st.id=="mold" then
		-- de-blocked: framed cabinet (posts/header/seams), not a slab
		box(g,"MoldFrame",13,7,7,ox+24,3.5,-18,PAL.teal,Enum.Material.Metal,{collide=true})
		for _,dx in ipairs({-6.2,6.2}) do box(g,"MoldPost",1.1,8.6,1.1,ox+24+dx,4.3,-21.6,PAL.navy,Enum.Material.Metal) end
		box(g,"MoldHeader",14.2,1.3,1.2,ox+24,8.3,-21.6,PAL.navy,Enum.Material.Metal)
		box(g,"MoldHeaderStripe",14.2,0.45,1.3,ox+24,7.55,-21.6,PAL.sunny,Enum.Material.Neon)
		for i=1,3 do box(g,"MoldSeam",0.28,6.4,0.22,ox+24-4.3+i*4.3,3.6,-21.62,PAL.navy,Enum.Material.Metal) end
		box(g,"MoldKickPlate",13.2,1.1,0.3,ox+24,0.55,-21.62,PAL.dark,Enum.Material.DiamondPlate)
		for i=1,4 do -- loaf cavities with stamped bars, front face
			box(g,"MoldCavityFrame",2.5,1.9,0.3,ox+19.6+i*2.9,5.9,-21.66,PAL.white,Enum.Material.Metal)
			box(g,"MoldCavityBar",2.1,1.5,0.36,ox+19.6+i*2.9,5.9,-21.7,({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[i],Enum.Material.SmoothPlastic)
			box(g,"MoldCavityStamp",1.2,0.5,0.4,ox+19.6+i*2.9,5.9,-21.72,PAL.white,Enum.Material.SmoothPlastic)
		end
		beam(g,"MoldFeedPipe",ox+18.5,7.6,-18,ox+18.5,3.2,-18,0.85,PAL.coral,Enum.Material.Metal)
		cyl(g,"MoldFeedValve",1.0,0.4,ox+18.5,5.4,-16.9,PAL.sunny,Enum.Material.Metal,{pitch=90,roll=0})
		box(g,"MoldWindow",10,4,0.5,ox+24,4.2,-21.7,PAL.sky,Enum.Material.Glass)
		for i=1,4 do box(g,"MoldBar",2,1,1.3,ox+20+i*2.6,2,-21.9,({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[i],Enum.Material.SmoothPlastic) end
		cyl(g,"MoldChimney",1,6,ox+28,10,-16,PAL.coral,Enum.Material.Metal,{roll=0})
		for _,dx in ipairs({-5.5,5.5}) do box(g,"MoldLeg",1,2.2,1,ox+24+dx,1.1,-15,PAL.dark,Enum.Material.Metal) end
		for i=1,5 do cyl(g,"MoldRoller",0.85,9,ox+24,1.5,-22.6+i*0.1,PAL.metal,Enum.Material.Metal,{roll=90}) end
		for i=1,4 do box(g,"MoldVent",2.2,0.5,0.4,ox+19.5+i*3,6.2,-21.7,PAL.dark,Enum.Material.Metal) end
		box(g,"MoldPanel",3,3.6,0.5,ox+29.8,4,-18,PAL.navy,Enum.Material.Metal)
		for i=1,3 do ball(g,"MoldLight",0.5,ox+29.8,5.2-i*1.1,-17.6,({PAL.mint,PAL.sunny,PAL.coral})[i],Enum.Material.Neon) end
	elseif st.id=="scent" then
		box(g,"LabBench",14,3.4,6,ox-24,1.7,8,PAL.white,Enum.Material.Marble,{collide=true})
		box(g,"LabShelf",14,0.6,3,ox-24,7,10.5,PAL.wood,Enum.Material.WoodPlanks)
		for i=1,6 do bottle(g,ox-29+i*2,3.4,8,({PAL.pink,PAL.purple,PAL.sky,PAL.mint,PAL.orange,PAL.coral})[i],1.1) end
		for i=1,5 do bottle(g,ox-28+i*2.2,7.3,10.5,({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD,PAL.pink})[i],0.9) end
		awning(g,ox-24,10.5,7,16,PAL.pink,PAL.white,0)
		for _,dx in ipairs({-6.5,6.5}) do box(g,"LabBracket",0.5,3.4,2.6,ox-24+dx,5.2,10.5,PAL.dark,Enum.Material.Metal) end
		cyl(g,"Flask",1.05,2.2,ox-20,4.6,7,PAL.soapD,Enum.Material.Glass,{roll=0})
		cyl(g,"FlaskNeck",0.4,1.5,ox-20,6.4,7,PAL.white,Enum.Material.Glass,{roll=0})
		box(g,"LabStool",2.6,0.5,2.6,ox-24,2.5,4.2,PAL.pink,Enum.Material.Fabric,{collide=true})
		cyl(g,"StoolPost",0.35,2.5,ox-24,1.25,4.2,PAL.metal,Enum.Material.Metal,{roll=0})
	elseif st.id=="garden" then
		box(g,"GardenSoil",20,1,16,ox+22,0.5,14,C(110,72,44),Enum.Material.Ground,{collide=true})
		for i=1,12 do
			local fx=ox+14+(i%4)*5; local fz=8+math.floor((i-1)/4)*5
			cyl(g,"Stem",0.18,2.4,fx,2.2,fz,PAL.grass,Enum.Material.Grass,{roll=0})
			ball(g,"Flower",1.25,fx,3.8,fz,({PAL.pink,PAL.sunny,PAL.coral,PAL.purple})[(i%4)+1],Enum.Material.SmoothPlastic)
			ball(g,"FlowerCore",0.55,fx,4.35,fz,PAL.white,Enum.Material.SmoothPlastic)
		end
		tree(g,ox+31,20,0.95,PAL.mint)
		for r=0,2 do box(g,"GardenRow",19,0.65,2.6,ox+22,1.15,9.5+r*5,C(96,64,40),Enum.Material.Ground) end
		for i=1,6 do box(g,"TrellisBar",0.35,7,0.35,ox+15.5+i*2.6,4.5,21.5,PAL.wood,Enum.Material.Wood) end
		box(g,"TrellisTop",16,0.4,0.4,ox+22,8,21.5,PAL.wood,Enum.Material.Wood)
		for i=1,7 do ellip(g,"TrellisLeaf",1.7,1.3,0.8,ox+15+i*2.3,5.5+(i%3),21.2,
			(i%2==0) and C(64,190,96) or C(96,215,120),Enum.Material.Grass) end
		cyl(g,"WateringCan",1.25,2.2,ox+14.5,1.6,6,PAL.teal,Enum.Material.Metal,{roll=0})
		beam(g,"CanSpout",ox+15.4,2,6,ox+17.6,3.1,6,0.42,PAL.teal,Enum.Material.Metal)
		box(g,"GardenArch",16,1,1,ox+22,9,5,PAL.wood,Enum.Material.Wood)
		for _,dx in ipairs({-7.5,7.5}) do box(g,"GardenPost",1,9,1,ox+22+dx,4.5,5,PAL.wood,Enum.Material.Wood,{collide=true}) end
	elseif st.id=="pack" then
		-- de-blocked: hopper + tape arch + seams + control tower
		box(g,"PackMachine",14,8,8,ox-24,4,-34,PAL.orange,Enum.Material.Metal,{collide=true})
		for _,dx in ipairs({-6.7,6.7}) do box(g,"PackPost",1.1,9.4,1.1,ox-24+dx,4.7,-38.2,PAL.navy,Enum.Material.Metal) end
		box(g,"PackHeader",14.6,1.4,1.2,ox-24,9.2,-38.2,PAL.navy,Enum.Material.Metal)
		box(g,"PackHeaderStripe",14.6,0.45,1.3,ox-24,8.4,-38.2,PAL.mint,Enum.Material.Neon)
		for i=1,3 do box(g,"PackSeam",0.28,7.2,0.22,ox-24-4.6+i*4.6,4,-38.14,PAL.navy,Enum.Material.Metal) end
		box(g,"PackKickPlate",14.2,1.2,0.3,ox-24,0.6,-38.14,PAL.dark,Enum.Material.DiamondPlate)
		wedge(g,"PackHopperL",5.5,3.2,6,ox-27.2,9.6,-34,PAL.teal,Enum.Material.Metal,{yaw=90})
		wedge(g,"PackHopperR",5.5,3.2,6,ox-20.8,9.6,-34,PAL.teal,Enum.Material.Metal,{yaw=-90})
		box(g,"PackHopperMouth",6.4,0.7,6.4,ox-24,11.3,-34,PAL.navy,Enum.Material.Metal)
		for i=1,3 do box(g,"PackHopperBar",2.1,0.8,1.4,ox-26+i*2,11.9,-34,({PAL.soapA,PAL.soapC,PAL.soapD})[i],Enum.Material.SmoothPlastic,{yaw=i*14-20}) end
		box(g,"PackControlTower",2.6,5.6,1.2,ox-16.2,5.4,-37.6,PAL.navy,Enum.Material.Metal)
		box(g,"PackControlScreen",2.0,1.7,0.3,ox-16.2,7.2,-38.3,PAL.mint,Enum.Material.Neon)
		for i=1,3 do ball(g,"PackControlLight",0.55,ox-16.9+i*0.75,5.9,-38.3,({PAL.mint,PAL.sunny,PAL.coral})[i],Enum.Material.Neon) end
		beam(g,"PackTapeArchL",ox-29,8,-38.2,ox-24,11,-38.2,0.55,PAL.dark,Enum.Material.Metal)
		beam(g,"PackTapeArchR",ox-19,8,-38.2,ox-24,11,-38.2,0.55,PAL.dark,Enum.Material.Metal)
		box(g,"PackSlot",8,3,0.5,ox-24,3,-38.2,PAL.dark,Enum.Material.SmoothPlastic)
		for i=1,4 do crate(g,ox-33+i*4.6,1.6,-27,3.2,({PAL.coral,PAL.teal,PAL.sunny,PAL.pink})[i]) end
		soapStack(g,ox-24,8.1,-34,3)
		for i=1,6 do cyl(g,"PackRoller",0.7,7,ox-29+i*2,1.2,-29.5,PAL.metal,Enum.Material.Metal,{pitch=90,roll=0}) end
		box(g,"PackTapeArm",0.6,4.5,0.6,ox-18.5,6,-31,PAL.dark,Enum.Material.Metal)
		cyl(g,"TapeRoll",1.3,0.8,ox-18.5,8.6,-31,PAL.sunny,Enum.Material.SmoothPlastic,{roll=90})
		for i=1,3 do box(g,"PackLabel",2,1.3,0.25,ox-30+i*5,5.6,-37.9,PAL.white,Enum.Material.SmoothPlastic) end
	elseif st.id=="store" then
		box(g,"StoreFront",24,12,2,ox,6,34,PAL.coral,Enum.Material.Brick,{collide=true})
		box(g,"StoreGlassL",8,7,0.5,ox-7,4.5,32.8,PAL.sky,Enum.Material.Glass)
		box(g,"StoreGlassR",8,7,0.5,ox+7,4.5,32.8,PAL.sky,Enum.Material.Glass)
		awning(g,ox,11,30.5,26,PAL.coral,PAL.white,0)
		sign(g,"BUBBLE & CO.",20,3.4,ox,13.6,32.7,PAL.navy,PAL.sunny)
		soapStack(g,ox-7,1.2,31,4); soapStack(g,ox+7,1.2,31,4)
		box(g,"StoreDoor",5.4,9,0.7,ox,4.5,32.8,PAL.darkwood,Enum.Material.Wood,{collide=true})
		box(g,"StoreDoorGlass",3.8,5,0.8,ox,6,32.75,C(190,235,250),Enum.Material.Glass)
		ball(g,"StoreKnob",0.6,ox-2.1,4.4,32.3,PAL.sunny,Enum.Material.Metal)
		for _,dx in ipairs({-7,7}) do for m=-1,1 do box(g,"StoreMullion",0.4,7,0.6,ox+dx+m*2.6,4.5,32.7,PAL.white,Enum.Material.SmoothPlastic) end end
		box(g,"StoreStep",8,0.7,3,ox,0.35,30.8,C(220,210,192),Enum.Material.Slate,{collide=true})
	elseif st.id=="truck" then
		local tx,tz=ox+22,30
		box(g,"TruckBox",15,8,8,tx,5.5,tz,PAL.purple,Enum.Material.Metal,{collide=true})
		box(g,"TruckCab",6,5.5,7.5,tx+10.5,4.2,tz,PAL.sunny,Enum.Material.Metal,{collide=true})
		box(g,"TruckGlass",0.5,3,6,tx+13.6,5.4,tz,PAL.sky,Enum.Material.Glass,{transparency=0.16,reflectance=0.55}) -- solid glossy, parked decoration
		sign(g,"SOAP DELIVERY",12,3,tx,6,tz-4.2,PAL.white,PAL.purple,180)
		for _,w in ipairs({{tx-5,tz-4.2},{tx+5,tz-4.2},{tx+10.5,tz-4.2},{tx-5,tz+4.2},{tx+5,tz+4.2},{tx+10.5,tz+4.2}}) do
			cyl(g,"Wheel",1.7,1,w[1],1.7,w[2],PAL.dark,Enum.Material.Rubber,{pitch=90,roll=0})
			cyl(g,"Hubcap",0.8,1.1,w[1],1.7,w[2],PAL.white,Enum.Material.Metal,{pitch=90,roll=0})
		end
		box(g,"TruckBumperF",1,1.4,7.6,tx+14,1.6,tz,PAL.dark,Enum.Material.Metal)
		box(g,"TruckBumperB",1,1.4,7.6,tx-8,1.6,tz,PAL.dark,Enum.Material.Metal)
		for _,dz in ipairs({-3.1,3.1}) do
			ball(g,"TruckHeadlight",0.85,tx+13.7,3.4,tz+dz,C(255,240,190),Enum.Material.Neon)
			box(g,"TruckMirror",0.4,1.7,1.1,tx+12.6,6,tz+dz*1.35,PAL.dark,Enum.Material.Metal)
			box(g,"TruckMudflap",0.4,2,1.8,tx-7.4,1.2,tz+dz*1.25,PAL.dark,Enum.Material.Rubber)
		end
		box(g,"TruckStripe",15.2,1.1,8.2,tx,3,tz,PAL.sunny,Enum.Material.SmoothPlastic)
		for i=1,4 do ball(g,"TruckBubble",0.75,tx-5+i*3,10.1,tz,C(220,250,255),Enum.Material.Glass,{transparency=0.35}) end
	elseif st.id=="rooftop" then
		box(g,"RoofDeck",34,1.2,20,ox,17,-28,PAL.wood,Enum.Material.WoodPlanks,{collide=true})
		for i=1,7 do box(g,"RoofRail",0.5,3.4,0.5,ox-16+i*5.3,19,-18.2,PAL.white,Enum.Material.Metal) end
		box(g,"RoofRailTop",34,0.5,0.5,ox,20.8,-18.2,PAL.teal,Enum.Material.Metal)
		cyl(g,"SpaTub",5,2.6,ox-9,18.8,-28,PAL.sky,Enum.Material.Marble,{roll=0,collide=true})
		cyl(g,"SpaWater",4.4,0.5,ox-9,20.2,-28,C(170,240,255),Enum.Material.Glass,{roll=0})
		for i=1,8 do ball(g,"SpaBubble",0.8,ox-9+math.sin(i*2.2)*3,20.8,-28+math.cos(i*2.2)*3,PAL.white,Enum.Material.Glass,{transparency=0.25}) end
		box(g,"Lounger",3,0.7,7,ox+7,17.9,-28,PAL.pink,Enum.Material.Fabric,{pitch=-8})
		box(g,"Lounger2",3,0.7,7,ox+12,17.9,-28,PAL.sunny,Enum.Material.Fabric,{pitch=-8})
		lantern(g,ox+15,17.6,-35,PAL.pink); lantern(g,ox-15,17.6,-35,PAL.sunny)
		for _,dx in ipairs({-14,-5,5,14}) do box(g,"PergolaPost",0.7,7,0.7,ox+dx,21,-20,PAL.darkwood,Enum.Material.Wood) end
		for i=1,6 do box(g,"PergolaSlat",32,0.45,1.1,ox,24.8,-23.5+i*1.5,PAL.wood,Enum.Material.WoodPlanks) end
		for _,dx in ipairs({-12,12}) do
			box(g,"RoofPlanter",6,1.8,2.6,ox+dx,18.5,-20,PAL.coral,Enum.Material.Brick,{collide=true})
			ellip(g,"RoofShrub",5.4,2,2.4,ox+dx,20,-20,C(64,190,96),Enum.Material.Grass)
		end
	end
	local _ = accent
	return g
end

local function buildPlot(idx)
	local ox = PLOT_X[idx]
	local folder = Instance.new("Folder"); folder.Name = "Plot"..idx; folder.Parent = world
	local plot = { idx=idx, ox=ox, folder=folder, owner=nil, stations={}, pads={}, npcs={}, beltBars={} }
	local function grp(n) local g=Instance.new("Model"); g.Name=n; g.Parent=folder; return g end
	plot.handGroup, plot.factoryGroup, plot.beltGroup, plot.sellGroup, plot.dressGroup =
		grp("HandStation"), grp("Factory"), grp("Conveyor"), grp("SellCounterBig"), grp("Dressing")
	-- start almost nothing: grass/dirt patch, stone path, hand bench, sell table
	-- DEEP ROUND plot zones (declutter): ONE paved work yard, ONE stone
	-- path, lawn elsewhere. No rug/furrow/stripe/ghost pile-up.
	box(folder,"PlotPatch",84,0.6,84,ox,0.05,0,C(90,206,100),Enum.Material.Grass,{collide=true})
	for i=0,5 do if i==0 or i==1 or i==4 or i==5 then box(folder,"PlotMowBand",14,0.68,84,ox-35+i*14,0.09,0,
		(i%2==0) and C(93,209,103) or C(87,201,96),Enum.Material.Grass) end end
	-- paved work yard under bench/press/sell spine: stone slabs + joints
	for i=0,5 do for j=0,9 do
		box(folder,"YardSlab",6.7,0.62,6.7,ox-17.5+i*7,0.16,33-j*7,
			((i+j)%2==0) and C(238,226,200) or C(226,210,182),Enum.Material.Slate,{collide=true})
	end end
	box(folder,"YardEdgeL",0.9,0.9,70,ox-21.4,0.45,1.5,PAL.darkwood,Enum.Material.SmoothPlastic,{collide=true})
	box(folder,"YardEdgeR",0.9,0.9,70,ox+21.4,0.45,1.5,PAL.darkwood,Enum.Material.SmoothPlastic,{collide=true})
	-- central path gate -> sell -> bench, bordered stepping slabs
	for i=0,7 do
		box(folder,"PathSlab",7.6,0.7,4.4,ox,0.2,39-i*5.1,(i%2==0) and C(240,230,205) or C(228,214,188),Enum.Material.Slate,{collide=true})
	end
	for _,side in ipairs({-1,1}) do
		box(folder,"PathEdge",0.8,0.85,40,ox+side*4.4,0.42,21,C(196,150,100),Enum.Material.SmoothPlastic,{collide=true})
	end
	local hg = plot.handGroup
	box(hg,"HandTableTop",14,0.9,7,ox-8,3.2,-2,PAL.wood,Enum.Material.WoodPlanks,{collide=true})
	for i=1,5 do box(hg,"HandPlankLine",14,0.16,0.3,ox-8,3.72,-4.6+i*1.3,PAL.darkwood,Enum.Material.Wood) end
	for _,dx in ipairs({-6,6}) do for _,dz in ipairs({-2.6,2.6}) do box(hg,"HandLeg",0.9,3.2,0.9,ox-8+dx,1.6,-2+dz,PAL.darkwood,Enum.Material.Wood,{collide=true}) end end
	plot.mixBowl = cyl(hg,"MixBowl",2.7,1.9,ox-12.5,4.6,-2,PAL.sky,Enum.Material.Metal,{roll=0,action="mix"})
	plot.mixSoap = cyl(hg,"MixSoap",2.25,0.55,ox-12.5,5.65,-2,PAL.soapB,Enum.Material.SmoothPlastic,{roll=0,action="mix",transparency=0.55})
	plot.spoon = box(hg,"SpoonHandle",0.45,4.6,0.45,ox-11.2,6.6,-2,PAL.wood,Enum.Material.Wood,{roll=28,action="mix"})
	ball(hg,"SpoonHead",1.1,ox-12.3,4.9,-2,PAL.wood,Enum.Material.Wood,{action="mix"})
	for i=1,3 do bottle(hg,ox-15.5+i*1.9,3.7,0.6,({PAL.pink,PAL.mint,PAL.orange})[i],0.95) end
	-- Crew D model swap: plain sack ellip -> open ingredient sack
	-- (folded rim, soap flakes, scoop, stitched patch, scent stripes)
	-- beside the MIX bowl, bench lane clear. Hero clone
	-- (ServerStorage/MuseModels/IngredientSack) replaces it.
	if not CONFIG.tryHeroClone("IngredientSack", hg, CFrame.new(ox-14,0,3.5)) then
		local sg = Instance.new("Model"); sg.Name="CrewDIngredientSack"; sg.Parent=hg
		local sx2, sz2 = ox-14, 3.5
		ellip(sg,"SackBody",3.1,2.5,2.7,sx2,1.25,sz2,PAL.cream,Enum.Material.Fabric)
		ellip(sg,"SackBelly",2.7,1.9,2.35,sx2,0.95,sz2+0.25,C(240,226,196),Enum.Material.Fabric)
		cyl(sg,"SackRim",1.35,0.55,sx2,2.55,sz2,C(222,200,164),Enum.Material.Fabric,{roll=0})
		cyl(sg,"SackRimFold",1.45,0.35,sx2,2.32,sz2,C(205,182,142),Enum.Material.Fabric,{roll=0})
		cyl(sg,"SackFlakes",1.15,0.4,sx2,2.72,sz2,PAL.soapB,Enum.Material.SmoothPlastic,{roll=0})
		for i=1,7 do ball(sg,"SackFlake",0.42+(i%3)*0.14,sx2+math.sin(i*2.4)*0.8,2.95,sz2+math.cos(i*2.4)*0.8,
			({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[(i%4)+1],Enum.Material.SmoothPlastic) end
		beam(sg,"SackScoopHandle",sx2+0.5,2.9,sz2,sx2+1.9,4.1,sz2+0.5,0.34,PAL.wood,Enum.Material.Wood)
		ellip(sg,"SackScoopCup",1.15,0.55,1.15,sx2+0.45,2.85,sz2,PAL.teal,Enum.Material.Metal)
		box(sg,"SackPatch",1.25,1.0,0.16,sx2-0.55,1.35,sz2+1.32,PAL.pink,Enum.Material.Fabric,{yaw=-8})
		for i=1,4 do box(sg,"SackStitch",0.34,0.12,0.1,sx2-1.05+i*0.34,1.82,sz2+1.42,PAL.white,Enum.Material.Fabric) end
		for i=1,3 do box(sg,"SackScentStripe",2.15,0.3,0.14,sx2+0.35,0.75+i*0.45,sz2+1.36,
			({PAL.pink,PAL.sunny,PAL.mint})[i],Enum.Material.Fabric) end
		beam(sg,"SackTieL",sx2-1.25,2.45,sz2+0.7,sx2-2.0,1.7,sz2+1.1,0.2,PAL.coral,Enum.Material.Fabric)
		beam(sg,"SackTieR",sx2+1.25,2.45,sz2+0.7,sx2+2.0,1.85,sz2+1.0,0.2,PAL.coral,Enum.Material.Fabric)
		for i=1,5 do ball(sg,"SackSpill",0.36+(i%2)*0.16,sx2-1.6+i*0.8,0.28,sz2+2.05+((i%2)*0.5),
			({PAL.soapB,PAL.soapD,PAL.white})[(i%3)+1],Enum.Material.SmoothPlastic) end
	end
	sign(hg,"1 MIX",6.4,1.9,ox-12.5,9.9,-3.4,PAL.sky,PAL.white)
	box(hg,"MoldTray",7,0.8,5,ox-4,3.9,-2,PAL.teal,Enum.Material.Metal,{action="pour",collide=true})
	for i=1,4 do box(hg,"MoldCavity",1.35,0.5,3.6,ox-6.4+i*1.65,4.45,-2,PAL.navy,Enum.Material.SmoothPlastic,{action="pour"}) end
	plot.moldFill = box(hg,"MoldFill",6.2,0.45,4.2,ox-4,4.62,-2,PAL.soapA,Enum.Material.SmoothPlastic,{action="pour",transparency=1})
	sign(hg,"2 POUR",6.4,1.9,ox-4,9.9,-3.4,PAL.teal,PAL.white)
	box(hg,"CutBoard",7,0.6,5,ox+5,3.8,-2,PAL.cream,Enum.Material.WoodPlanks,{action="cut",collide=true})
	plot.cutLoaf = box(hg,"CutLoaf",5.6,1.5,3.4,ox+5,4.85,-2,PAL.soapC,Enum.Material.SmoothPlastic,{action="cut",transparency=1})
	for i=1,3 do box(hg,"CutLine",0.22,1.65,3.55,ox+3.6+i*1.4,4.9,-2,PAL.white,Enum.Material.SmoothPlastic,{action="cut"}) end
	plot.knife = box(hg,"KnifeBlade",0.25,1.1,3.6,ox+8.6,4.6,-2,PAL.metal,Enum.Material.Metal,{action="cut"})
	box(hg,"KnifeHandle",0.6,0.6,2.2,ox+8.6,5.4,-2,PAL.coral,Enum.Material.Wood,{action="cut"})
	sign(hg,"3 CUT",6.4,1.9,ox+5,9.9,-3.4,PAL.coral,PAL.white)
	-- Crew-C hand texture: bowl foam, mold swirls, loaf stamp, crumbs.
	for i=1,7 do ball(hg,"MixFoam",0.55+(i%3)*0.2,ox-12.5+math.sin(i*2.3)*1.5,5.95,-2+math.cos(i*2.3)*1.5,C(235,252,255),Enum.Material.Glass,{transparency=0.25,action="mix"}) end
	plot.moldSwirls={} for i=1,3 do plot.moldSwirls[i]=box(hg,"MoldSwirl",5.4,0.22,0.85,ox-4,4.95,-3.3+i*1.3,({PAL.white,PAL.soapB,PAL.soapC})[i],Enum.Material.SmoothPlastic,{action="pour",transparency=1,yaw=(i%2==0) and 7 or -7}) end
	plot.loafStamp=box(hg,"LoafStamp",3.2,0.3,1.9,ox+5,5.75,-2,PAL.pink,Enum.Material.SmoothPlastic,{action="cut",transparency=1})
	for i=1,6 do ball(hg,"CutCrumb",0.34+(i%3)*0.12,ox+2.8+i*0.85,4.35,-0.2+((i%2)*0.9),PAL.soapC,Enum.Material.SmoothPlastic,{action="cut"}) end
	crate(hg,ox+11,1.6,2,3.2,PAL.sunny); soapStack(hg,ox+11,3.3,2,3)
	-- bench furniture detail: back board + shelf + hanging tools + drawers
	box(hg,"BenchBackBoard",15,4.6,0.55,ox-8,6.4,-5.6,PAL.darkwood,Enum.Material.WoodPlanks,{collide=true})
	for i=1,4 do box(hg,"BenchBackPlank",15,0.3,0.65,ox-8,4.6+i*1.15,-5.6,PAL.wood,Enum.Material.Wood) end
	box(hg,"BenchShelf",15,0.55,2.6,ox-8,8.9,-4.9,PAL.wood,Enum.Material.WoodPlanks,{collide=true})
	for i=1,5 do bottle(hg,ox-14+i*2.9,9.2,-4.9,({PAL.pink,PAL.sky,PAL.mint,PAL.orange,PAL.purple})[i],1.05) end
	for i=1,4 do -- hanging utensils on hooks
		local hx=ox-13.5+i*3.6
		cyl(hg,"Hook",0.11,1.1,hx,7.6,-5.1,PAL.metal,Enum.Material.Metal,{pitch=90,roll=0})
		box(hg,"UtensilHandle",0.32,2.2,0.32,hx,6.2,-5.05,PAL.wood,Enum.Material.Wood)
		ellip(hg,"UtensilHead",0.85,1.15,0.3,hx,4.85,-5.05,PAL.metal,Enum.Material.Metal)
	end
	for i=1,3 do -- drawers with knobs under the top
		box(hg,"BenchDrawer",4.2,1.7,0.5,ox-13+i*5,2.15,1.65,PAL.teal,Enum.Material.WoodPlanks)
		ball(hg,"DrawerKnob",0.55,ox-13+i*5,2.15,2.05,PAL.sunny,Enum.Material.Metal)
	end
	box(hg,"BenchLowerShelf",13,0.5,5.6,ox-8,0.85,-2,PAL.darkwood,Enum.Material.WoodPlanks,{collide=true})
	crate(hg,ox-12,2, -2,2.6,PAL.coral); soapStack(hg,ox-4,1.15,-2,3)
	-- bowl rim + spoon rest + ingredient jars with lids on the top
	cyl(hg,"MixBowlRim",2.95,0.42,ox-12.5,5.55,-2,PAL.white,Enum.Material.Metal,{roll=0,action="mix"})
	cyl(hg,"MixBowlFoot",1.7,0.5,ox-12.5,3.9,-2,PAL.navy,Enum.Material.Metal,{roll=0})
	for i=1,3 do
		cyl(hg,"IngredientJar",0.85,1.9,ox-15.8+i*2,4.65,-4.3,({PAL.soapA,PAL.soapC,PAL.soapD})[i],Enum.Material.Glass,{roll=0})
		cyl(hg,"JarLid",0.95,0.4,ox-15.8+i*2,5.8,-4.3,PAL.darkwood,Enum.Material.Wood,{roll=0})
	end
	-- mold tray handles + divider rails; loaf swirl layers; knife guard
	for _,dx in ipairs({-4.1,4.1}) do box(hg,"MoldHandle",0.5,0.5,3.4,ox-4+dx,4.3,-2,PAL.dark,Enum.Material.Metal,{action="pour"}) end
	for i=1,3 do box(hg,"LoafSwirl",5.7,0.34,3.5,ox+5,4.45+i*0.42,-2,
		({PAL.soapA,PAL.white,PAL.soapB})[i],Enum.Material.SmoothPlastic,{action="cut",transparency=0.15}) end
	box(hg,"KnifeGuard",0.55,1.3,3.8,ox+9.6,4.15,-2,PAL.darkwood,Enum.Material.Wood,{action="cut"})
	-- crate the cut bars go in, beside the board (carry read)
	crate(hg,ox+12.5,1.6,-2,3.2,PAL.teal); soapStack(hg,ox+12.5,3.3,-2,2)
	-- drying rack beside bench: slatted frame + curing bars (progress read)
	for _,dx in ipairs({-2.6,2.6}) do box(hg,"RackPost",0.5,7.5,0.5,ox+17+dx,3.75,-5,PAL.darkwood,Enum.Material.Wood,{collide=true}) end
	for lvl=1,3 do
		box(hg,"RackShelf",6.4,0.4,3,ox+17,1.6+lvl*2,-5,PAL.wood,Enum.Material.WoodPlanks,{collide=true})
		for i=1,3 do box(hg,"CuringBar",1.7,0.65,2.3,ox+15.2+i*1.9,2.15+lvl*2,-5,
			({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[((lvl+i)%4)+1],Enum.Material.SmoothPlastic,{yaw=(i%2==0) and 6 or -6}) end
	end
	sign(hg,"CURING",5.6,1.5,ox+17,8.6,-5,PAL.purple,PAL.white)
	-- bubble bucket + stool at bench front
	cyl(hg,"Bucket",1.7,2.6,ox-17.5,1.3,4.5,PAL.coral,Enum.Material.Metal,{roll=0,collide=true})
	cyl(hg,"BucketFoam",1.45,0.6,ox-17.5,2.75,4.5,PAL.white,Enum.Material.SmoothPlastic,{roll=0})
	for i=1,5 do ball(hg,"BucketBubble",0.55+(i%3)*0.22,ox-17.5+math.sin(i*2.4)*0.9,3.3+(i%2)*0.5,4.5+math.cos(i*2.4)*0.9,
		C(220,250,255),Enum.Material.Glass,{transparency=0.3}) end
	cyl(hg,"BenchStool",1.6,0.55,ox-4,2.3,4.8,PAL.teal,Enum.Material.Fabric,{roll=0,collide=true})
	cyl(hg,"StoolLeg",0.35,2.3,ox-4,1.15,4.8,PAL.darkwood,Enum.Material.Wood,{roll=0})
	-- glossy bubble puddles on the yard (procedural texture pop)
	for i=1,6 do
		local px2,pz2=ox-14+((i*11)%28),6+((i*17)%20)
		cyl(folder,"BubblePuddle",1.1+(i%3)*0.45,0.14,px2,0.55,pz2,C(170,235,255),Enum.Material.Glass,{roll=0,transparency=0.5})
		ball(folder,"PuddleBubble",0.5,px2+0.7,0.85,pz2+0.4,C(230,252,255),Enum.Material.Glass,{transparency=0.3})
	end
	-- big invisible click pads over each verb zone (phone/small targets)
	local function clickPad(act,cx,cz,w,d)
		box(hg,"ClickPad_"..act,w,7,d,ox+cx,4.5,cz,PAL.white,Enum.Material.SmoothPlastic,
			{transparency=1,action=act})
	end
	clickPad("mix",-12.5,-1,7.5,8); clickPad("pour",-4,-1,7,8); clickPad("cut",5,-1,8,8)
	plot.handPos = Vector3.new(ox-4,4,-2)
	-- small sell table (always)
	box(hg,"SellTableTop",13,0.9,6,ox,3.1,30,PAL.wood,Enum.Material.WoodPlanks,{collide=true,action="sell"})
	for _,dx in ipairs({-5.5,5.5}) do for _,dz in ipairs({-2.2,2.2}) do box(hg,"SellLeg",0.9,3.1,0.9,ox+dx,1.55,30+dz,PAL.darkwood,Enum.Material.Wood,{collide=true}) end end
	soapStack(hg,ox-4,3.6,30,3); bottle(hg,ox+3.5,3.6,29,PAL.pink,1.1)
	sign(hg,"SELL SOAP",11,2.6,ox,8.6,30,PAL.teal,PAL.white)
	for _,dx in ipairs({-6,6}) do cyl(hg,"SellSignPost",0.3,8.6,ox+dx,4.3,30,PAL.darkwood,Enum.Material.Wood,{roll=0}) end
	-- cash register + price board + queue rope on the sell table
	box(hg,"Register",3.2,2.2,2.8,ox+4.6,4.7,30.8,PAL.navy,Enum.Material.Metal,{action="sell",collide=true})
	box(hg,"RegisterScreen",2.6,1.7,0.4,ox+4.6,6.6,31.6,PAL.mint,Enum.Material.Neon,{action="sell",pitch=-14})
	for r=1,3 do for cix=1,4 do box(hg,"RegisterKey",0.5,0.28,0.5,ox+3.7+cix*0.62,5.95,29.9+r*0.55,
		({PAL.sunny,PAL.pink,PAL.sky,PAL.white})[((r+cix)%4)+1],Enum.Material.SmoothPlastic,{action="sell"}) end end
	-- Crew-C: static SOAP $8 board removed (stale after value upgrades; stats pill is live).
	for _,dx in ipairs({-7,7}) do
		cyl(hg,"QueuePost",0.32,4.2,ox+dx,2.1,36.5,PAL.sunny,Enum.Material.Metal,{roll=0,collide=true})
		ball(hg,"QueueBall",0.85,ox+dx,4.5,36.5,PAL.coral,Enum.Material.Metal)
	end
	beam(hg,"QueueRopeL",ox-7,4.1,36.5,ox,3.1,36.5,0.34,PAL.coral,Enum.Material.Fabric)
	beam(hg,"QueueRopeR",ox,3.1,36.5,ox+7,4.1,36.5,0.34,PAL.coral,Enum.Material.Fabric)
	box(hg,"ClickPad_sell",15,7,8,ox,4.5,30,PAL.white,Enum.Material.SmoothPlastic,{transparency=1,action="sell"})
	plot.smallSellPos = Vector3.new(ox,4,30)
	-- DETAIL (2026-12-31): fresh plot read as an empty green slab with
	-- a dirt rectangle (Bobby screenshot + start-plot render). Always-
	-- visible start dressing: mowing stripes + dirt furrows (readable
	-- pattern texture), picket fence with gate gap on the path, bench
	-- and sell awnings, crates/barrels/sacks, flower beds, grass tufts.
	local function fenceRun(x1,z1,x2,z2)
		local dx,dz=x2-x1,z2-z1; local len=math.sqrt(dx*dx+dz*dz); local n=math.floor(len/4)
		for i=0,n do
			local px,pz=x1+dx*i/n,z1+dz*i/n
			box(folder,"FencePost",0.55,3.4,0.55,px,1.7,pz,PAL.white,Enum.Material.Wood,{collide=true})
			wedge(folder,"FenceCap",0.95,0.75,0.95,px,3.75,pz,PAL.coral,Enum.Material.SmoothPlastic,{yaw=45})
		end
		local yaw=-math.deg(math.atan2(dz,dx))
		box(folder,"FenceRail",len,0.45,0.3,(x1+x2)/2,2.5,(z1+z2)/2,PAL.cream,Enum.Material.WoodPlanks,{yaw=yaw,collide=true})
		box(folder,"FenceRail2",len,0.45,0.3,(x1+x2)/2,1.2,(z1+z2)/2,PAL.cream,Enum.Material.WoodPlanks,{yaw=yaw})
	end
	fenceRun(ox-40,40,ox-7,40); fenceRun(ox+7,40,ox+40,40)
	fenceRun(ox-40,40,ox-40,-14); fenceRun(ox+40,40,ox+40,-14)
	for _,dx in ipairs({-7,7}) do -- gate piers + timber arch (no balloons)
		box(folder,"GatePier",2.2,9.5,2.2,ox+dx,4.75,40,PAL.teal,Enum.Material.Brick,{collide=true})
		box(folder,"GatePierCap",3,0.8,3,ox+dx,9.9,40,PAL.cream,Enum.Material.Marble)
		box(folder,"GatePierBase",3.1,1.4,3.1,ox+dx,0.7,40,C(220,210,192),Enum.Material.Slate,{collide=true})
		beam(folder,"GateBrace",ox+dx,7.6,40,ox+dx*0.45,10.6,40,0.55,PAL.darkwood,Enum.Material.Wood)
	end
	box(folder,"GateBeam",19,1.5,2.6,ox,11,40,PAL.darkwood,Enum.Material.Wood,{collide=true})
	box(folder,"GateBeamTrim",19.4,0.5,2.9,ox,11.95,40,PAL.coral,Enum.Material.Wood)
	for i=1,3 do local hx=ox-4.5+i*4.5
		cyl(folder,"GateChain",0.09,1.8,hx,9.4,40,PAL.dark,Enum.Material.Metal,{roll=0})
		ellip(folder,"GateLantern",0.95,1.25,0.95,hx,7.9,40,({PAL.sunny,PAL.pink,PAL.sky})[i],Enum.Material.Neon)
		box(folder,"GateLanternCap",1.4,0.32,1.4,hx,8.7,40,PAL.navy,Enum.Material.Metal)
	end
	sign(folder,"YOUR SOAP PLOT",12,2,ox,13.3,40,PAL.purple,PAL.white)
	awning(hg,ox-8,12.6,-2.5,17,PAL.sunny,PAL.white,0)
	for _,dx in ipairs({-15.5,-0.5}) do cyl(hg,"BenchAwningPost",0.32,12.6,ox+dx,6.3,-5.5,PAL.darkwood,Enum.Material.Wood,{roll=0}) end
	awning(hg,ox,9.8,31,15,PAL.teal,PAL.white,0)
	-- ONE organized ingredient corner on a pallet (was scattered clutter)
	for i=0,4 do box(hg,"PalletSlat",9,0.45,1.5,ox-27,0.55,-4+i*2.1,PAL.wood,Enum.Material.WoodPlanks,{collide=true}) end
	crate(hg,ox-29.5,2.4,-1,3.2,PAL.teal); crate(hg,ox-29.5,5.5,-1,2.7,PAL.sunny)
	crate(hg,ox-25,2.3,2.5,3,PAL.pink)
	barrel(hg,ox-24.5,-4.5,PAL.sky)
	for i=1,3 do ellip(hg,"IngredientSack",3.1,2.5,2.6,ox+26+(i%2)*3.4,1.35,-6+math.floor((i-1)/2)*3.8,
		({PAL.cream,PAL.soapC,PAL.soapD})[i],Enum.Material.Fabric)
		cyl(hg,"SackTie",0.55,0.7,ox+26+(i%2)*3.4,2.85,-6+math.floor((i-1)/2)*3.8,PAL.coral,Enum.Material.Fabric,{roll=0})
	end
	barrel(hg,ox+30,1,PAL.coral)
	for i=1,7 do -- flower bed along the front fence
		local fx=ox-33+i*9.5
		if math.abs(fx-ox)>9 then
			box(folder,"FlowerSoil",7.5,0.9,3.4,fx,0.45,36.5,C(110,72,44),Enum.Material.Ground,{collide=true})
			for f=1,4 do
				cyl(folder,"FlowerStem",0.16,2,fx-2.6+f*1.7,1.9,36.5,PAL.grass,Enum.Material.Grass,{roll=0})
				ellip(folder,"FlowerHead",1.2,0.6,1.2,fx-2.6+f*1.7,3.15,36.5,({PAL.pink,PAL.sunny,PAL.coral,PAL.purple})[((i+f)%4)+1],Enum.Material.SmoothPlastic)
				ellip(folder,"FlowerCore",0.55,0.45,0.55,fx-2.6+f*1.7,3.5,36.5,PAL.sunny,Enum.Material.SmoothPlastic)
				ellip(folder,"FlowerLeaf",0.9,0.28,0.45,fx-2.2+f*1.7,2.2,36.8,C(64,190,96),Enum.Material.Grass,{yaw=40})
			end
		end
	end
	for i=1,16 do -- grass blade tufts on the lawn, off the yard/path
		local gx=ox-36+((i*23)%72); local gz=-34+((i*37)%68)
		if math.abs(gx-ox)>23 then
			for k=1,3 do box(folder,"GrassBlade",0.2,1.6,0.5,gx+(k-2)*0.42,0.9,gz,
				(k%2==0) and C(64,196,96) or C(52,180,80),Enum.Material.Grass,{roll=(k-2)*24,yaw=k*60+i*20}) end
		end
	end
	plot.footprints = {}
	local function footprint(id,cx,cz,w,d,col)
		local g=Instance.new("Model"); g.Name="Footprint_"..id; g.Parent=folder
		for _,e in ipairs({{0,-d/2,w,0.55},{0,d/2,w,0.55},{-w/2,0,0.55,d},{w/2,0,0.55,d}}) do
			box(g,"GhostFootprint",e[3],0.5,e[4],ox+cx+e[1],0.55,cz+e[2],col,Enum.Material.SmoothPlastic,{transparency=0.35})
		end
		for _,c in ipairs({{-w/2,-d/2},{w/2,-d/2},{-w/2,d/2},{w/2,d/2}}) do
			box(g,"GhostCornerPost",0.55,2.6,0.55,ox+cx+c[1],1.3,cz+c[2],col,Enum.Material.SmoothPlastic,{transparency=0.25})
			box(g,"GhostCornerCap",1,0.45,1,ox+cx+c[1],2.8,cz+c[2],PAL.white,Enum.Material.SmoothPlastic,{transparency=0.25})
		end
		plot.footprints[id]=g
	end
	footprint("table",-18,2,20,13,PAL.sunny)
	footprint("press",0,-8,15,15,PAL.coral)
	footprint("conveyor",0,12,11,38,PAL.teal)
	footprint("mixer",0,-33,66,12,PAL.purple)   -- factory arrives with mixer
	footprint("mold",24,-18,16,12,PAL.mint)
	footprint("scent",-24,8,18,14,PAL.pink)
	footprint("garden",22,14,24,20,PAL.mint)
	footprint("pack",-24,-34,20,14,PAL.orange)
	footprint("store",0,34,28,10,PAL.coral)
	footprint("truck",22,30,26,12,PAL.purple)
	lantern(folder,ox-24,0,34,PAL.sunny); lantern(folder,ox+24,0,34,PAL.pink)
	tree(folder,ox-34,24,0.9,C(58,190,92)); tree(folder,ox+34,20,1,C(58,190,92))
	tree(folder,ox-35,-30,0.85,C(58,190,92)); tree(folder,ox+35,-32,0.95,C(58,190,92))
	-- lawn shrubs + stepping stones to the ingredient corner
	for _,sp in ipairs({{-30,12},{30,8},{-31,-18},{31,-14}}) do
		ellip(folder,"Shrub",4.2,2.4,4.2,ox+sp[1],1.5,sp[2],C(52,180,92),Enum.Material.Grass)
		ellip(folder,"ShrubTop",3,1.8,3,ox+sp[1],2.7,sp[2],C(96,215,120),Enum.Material.Grass)
		for f=1,4 do ellip(folder,"ShrubFlower",0.55,0.5,0.55,ox+sp[1]+math.sin(f*1.9)*1.7,2.5,sp[2]+math.cos(f*1.9)*1.7,
			({PAL.pink,PAL.sunny,PAL.white})[(f%3)+1],Enum.Material.SmoothPlastic) end
	end
	-- (checker floor removed: it buried the yard/path when scent unlocked)
	box(folder,"BorderF",82,1.6,2,ox,0.8,41,C(44,158,78),Enum.Material.Grass,{collide=true})
	box(folder,"BorderB",82,1.6,2,ox,0.8,-41,C(44,158,78),Enum.Material.Grass,{collide=true})
	box(folder,"BorderL",2,1.6,82,ox-41,0.8,0,C(52,174,86),Enum.Material.Grass,{collide=true})
	box(folder,"BorderR",2,1.6,82,ox+41,0.8,0,C(52,174,86),Enum.Material.Grass,{collide=true})
	-- factory back building: brick rows, windows, roof, chimney, sign
	box(plot.factoryGroup,"Factory",64,16,3,ox,8,-39,PAL.pink,Enum.Material.Brick,{collide=true})
	for r=1,7 do box(plot.factoryGroup,"BrickRow",64,0.35,0.3,ox,r*2.1,-37.35,C(255,170,210),Enum.Material.Brick) end
	for i=1,6 do
		box(plot.factoryGroup,"Window",6,6,0.4,ox-26+i*9.5,9.5,-37.3,PAL.sky,Enum.Material.Glass)
		box(plot.factoryGroup,"WindowFrame",6.7,0.5,0.5,ox-26+i*9.5,12.7,-37.3,PAL.white,Enum.Material.SmoothPlastic)
		box(plot.factoryGroup,"WindowSill",6.7,0.5,0.7,ox-26+i*9.5,6.3,-37.3,PAL.white,Enum.Material.SmoothPlastic)
	end
	box(plot.factoryGroup,"Roof",68,2,10,ox,17,-38,PAL.purple,Enum.Material.Slate,{collide=true})
	for i=1,10 do box(plot.factoryGroup,"RoofTile",6,0.5,10.4,ox-30+i*6.4,18.2,-38,(i%2==0) and PAL.purple or C(160,120,255),Enum.Material.Slate) end
	cyl(plot.factoryGroup,"Chimney",2.2,12,ox+27,22,-39,PAL.coral,Enum.Material.Brick,{roll=0})
	for i=1,5 do ball(plot.factoryGroup,"ChimneyBubble",1.4+i*0.35,ox+27+math.sin(i)*1.5,29+i*2.2,-39,C(225,250,255),Enum.Material.Glass,{transparency=0.3}) end
	sign(plot.factoryGroup,"SOAP FACTORY",34,5,ox,20.5,-36.8,PAL.navy,PAL.sunny)
	plot.ownerSign = sign(plot.factoryGroup,"CLAIM THIS PLOT",26,3.6,ox,13.8,-36.8,PAL.teal,PAL.white)
	box(plot.factoryGroup,"FactoryDoor",9,11,0.8,ox,5.5,-37.2,PAL.darkwood,Enum.Material.Wood,{collide=true})
	for i=1,4 do box(plot.factoryGroup,"FactoryDoorPlank",0.4,11,0.9,ox-3.4+i*2.3,5.5,-37.15,PAL.wood,Enum.Material.Wood) end
	box(plot.factoryGroup,"FactoryDoorBar",9.4,0.7,1,ox,8.6,-37.1,PAL.dark,Enum.Material.Metal)
	ball(plot.factoryGroup,"FactoryKnob",0.8,ox-3.6,5.4,-36.6,PAL.sunny,Enum.Material.Metal)
	awning(plot.factoryGroup,ox,12.4,-35.8,15,PAL.purple,PAL.white,0)
	for _,dx in ipairs({-20,20}) do lantern(plot.factoryGroup,ox+dx,0,-34.5,PAL.sunny) end
	-- soap press (core verb, modeled). Hero-prop ref exists (Matthew
	-- top-4 only, 01-soap-press-ref.png; no new batch): hand-crank press,
	-- bubble pink/aqua/lemon painted metal, crank wheel player-right,
	-- mold tray + glossy bars, no baked text. Part-built press below is
	-- the fallback until a generated mesh is wired by the coordinator.
	local press = Instance.new("Model"); press.Name="SoapPress"; press.Parent=folder; plot.pressGroup = press
	box(press,"PressBase",11,2,11,ox,1,-8,PAL.navy,Enum.Material.DiamondPlate,{collide=true,action="press"})
	box(press,"PressColumnL",1.8,11,1.8,ox-4.4,7.5,-8,PAL.coral,Enum.Material.Metal,{collide=true,action="press"})
	box(press,"PressColumnR",1.8,11,1.8,ox+4.4,7.5,-8,PAL.coral,Enum.Material.Metal,{collide=true,action="press"})
	box(press,"PressHead",11,3.4,8,ox,13.5,-8,PAL.sunny,Enum.Material.Metal,{action="press"})
	plot.pressRam = box(press,"PressRam",6.5,3,5.5,ox,9.5,-8,PAL.teal,Enum.Material.Metal,{action="press"})
	box(press,"PressMold",7.5,1.6,6.5,ox,2.8,-8,PAL.metal,Enum.Material.Metal,{action="press"})
	plot.pressBar = box(press,"PressSoap",5.6,1.5,4.2,ox,4.3,-8,PAL.soapA,Enum.Material.SmoothPlastic,{action="press"})
	box(press,"PressSwirl",3.6,0.35,2.2,ox,5.2,-8,PAL.white,Enum.Material.SmoothPlastic,{action="press"})
	cyl(press,"PressWheel",2.6,0.7,ox+6.2,10,-8,PAL.purple,Enum.Material.Metal,{roll=90})
	for i=1,4 do box(press,"PressBolt",0.7,0.7,0.7,ox-4.4+(i%2)*8.8,2.4,-11.6+math.floor((i-1)/2)*7.2,PAL.sunny,Enum.Material.Metal) end
	box(press,"PressGaugePanel",4.6,3.4,0.6,ox+7.6,6.5,-4.5,PAL.navy,Enum.Material.Metal,{yaw=-30})
	cyl(press,"PressGauge",1.05,0.45,ox+7.35,7.2,-4.2,PAL.white,Enum.Material.SmoothPlastic,{pitch=90,roll=0})
	for i=1,3 do ball(press,"PressLight",0.52,ox+6.6+i*1.1,5.6,-4.1,({PAL.mint,PAL.sunny,PAL.coral})[i],Enum.Material.Neon) end
	beam(press,"PressLever",ox-6.4,3.4,-4.6,ox-7.6,7.4,-4.6,0.42,PAL.metal,Enum.Material.Metal)
	ball(press,"PressLeverKnob",1,ox-7.7,7.8,-4.6,PAL.coral,Enum.Material.SmoothPlastic)
	box(press,"PressHazard",11.4,0.9,11.4,ox,0.45,-8,PAL.sunny,Enum.Material.SmoothPlastic)
	for i=1,6 do box(press,"PressHazardStripe",1.4,0.95,11.5,ox-4.6+i*1.85,0.46,-8,PAL.dark,Enum.Material.SmoothPlastic,{yaw=24}) end
	-- Crew-C press detail: crank spokes/grip, guide rods, mold
	-- cavities, stamped bar + bubbles, oil can.
	for i=1,4 do box(press,"PressWheelSpoke",0.35,4.6,0.35,ox+6.2,10,-8,PAL.purple,Enum.Material.Metal,{roll=i*45,action="press"}) end
	ball(press,"PressCrankGrip",0.85,ox+7.1,12,-8,PAL.coral,Enum.Material.Wood,{action="press"})
	for _,dx in ipairs({-2.6,2.6}) do cyl(press,"PressGuideRod",0.32,8.5,ox+dx,8.2,-8,PAL.metal,Enum.Material.Metal,{roll=0,action="press"}) end
	for i=1,3 do box(press,"PressMoldCavity",1.7,0.5,4.6,ox-2.2+i*2.2,3.75,-8,PAL.navy,Enum.Material.SmoothPlastic,{action="press"}) end
	box(press,"PressBarStamp",2.6,0.28,1.6,ox,5.35,-8,PAL.pink,Enum.Material.SmoothPlastic,{action="press"})
	for i=1,5 do ball(press,"PressBarBubble",0.42+(i%3)*0.14,ox-2+i*1.05,5.6,-8+((i%2)*1.4-0.7),C(230,252,255),Enum.Material.Glass,{transparency=0.3,action="press"}) end
	cyl(press,"PressOilCan",0.85,2.1,ox-6.6,3,-11.5,PAL.teal,Enum.Material.Metal,{roll=0})
	beam(press,"PressOilSpout",ox-6.6,4.1,-11.5,ox-5.7,5,-11.5,0.3,PAL.metal,Enum.Material.Metal)
	sign(press,"SOAP PRESS",17,3,ox,17,-8,PAL.coral,PAL.white)
	box(press,"ClickPad_press",13,12,11,ox,6,-8,PAL.white,Enum.Material.SmoothPlastic,{transparency=1,action="press"})
	plot.pressPos = Vector3.new(ox,4,-8)
	-- Crew D hero-wired display: giant stamped bar on a bubble
	-- plinth west of the press (verb-adjacent, lanes clear).
	-- Hero clone (ServerStorage/MuseModels/SoapPressDisplay)
	-- replaces it; part-built below is the fallback. Decorative
	-- only (no prompt/seat/collide via box defaults + strip).
	if not CONFIG.tryHeroClone("SoapPressDisplay", folder, CFrame.new(ox-28,0,-16)) then
		local disp = Instance.new("Model"); disp.Name="CrewDSoapDisplay"; disp.Parent=folder
		cyl(disp,"DispPlinth",3.75,1.6,ox-28,0.8,-16,PAL.purple,Enum.Material.Slate,{roll=0})
		cyl(disp,"DispPlinthTrim",4.05,0.5,ox-28,1.75,-16,PAL.sunny,Enum.Material.SmoothPlastic,{roll=0})
		box(disp,"DispBar",8.6,3.4,5.6,ox-28,3.9,-16,PAL.soapA,Enum.Material.SmoothPlastic,{yaw=-12})
		box(disp,"DispBarBand",8.8,1.1,5.8,ox-28,3.9,-16,PAL.coral,Enum.Material.SmoothPlastic,{yaw=-12})
		box(disp,"DispBarStamp",4.2,0.4,2.6,ox-28,5.75,-16,PAL.white,Enum.Material.SmoothPlastic,{yaw=-12})
		box(disp,"DispBarSwirl",2.6,0.45,1.5,ox-28,5.8,-16,PAL.pink,Enum.Material.SmoothPlastic,{yaw=18})
		for i=1,9 do ball(disp,"DispBubble",0.7+(i%3)*0.35,ox-28+math.sin(i*2.1)*4.6,6.4+(i%4)*1.15,-16+math.cos(i*2.1)*3.4,C(225,250,255),Enum.Material.Glass,{transparency=0.3}) end
		for i=1,5 do
			local fx=ox-33.5+i*2.75
			cyl(disp,"DispStem",0.22,2.2,fx,1.1,-10.6,C(52,170,90),Enum.Material.Grass,{roll=0})
			ball(disp,"DispBloom",1.05,fx,2.55,-10.6,({PAL.pink,PAL.sunny,PAL.purple,PAL.coral,PAL.sky})[i],Enum.Material.SmoothPlastic)
			ball(disp,"DispBloomCore",0.5,fx,2.95,-10.6,PAL.white,Enum.Material.SmoothPlastic)
		end
		box(disp,"DispJarL",1.7,2.6,1.7,ox-33.2,3.2,-19.5,PAL.teal,Enum.Material.Glass)
		box(disp,"DispJarR",1.7,2.6,1.7,ox-22.8,3.2,-19.5,PAL.pink,Enum.Material.Glass)
		cyl(disp,"DispJarLidL",1.15,0.5,ox-33.2,4.75,-19.5,PAL.sunny,Enum.Material.Metal,{roll=0})
		cyl(disp,"DispJarLidR",1.15,0.5,ox-22.8,4.75,-19.5,PAL.sunny,Enum.Material.Metal,{roll=0})
	end
	-- conveyor to sell counter
	box(plot.beltGroup,"BeltFrame",7,1,34,ox,2.2,12,PAL.dark,Enum.Material.Metal,{collide=true})
	for i=1,12 do box(plot.beltGroup,"BeltSlat",6.4,0.35,2.2,ox,2.85,-3+i*2.8,(i%2==0) and PAL.navy or C(52,64,96),Enum.Material.Rubber) end
	for _,dz in ipairs({-2,26}) do cyl(plot.beltGroup,"BeltRoller",1.5,7,ox,2.2,dz,PAL.metal,Enum.Material.Metal,{roll=90}) end
	for i=1,8 do
		local b = box(plot.beltGroup,"BeltBar",2.4,0.9,1.6,ox,3.6,-2+i*3.6,({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[(i%4)+1],Enum.Material.SmoothPlastic,{yaw=8})
		local sw = box(plot.beltGroup,"BeltSwirl",1.5,0.2,0.8,ox,4.12,-2+i*3.6,PAL.white,Enum.Material.SmoothPlastic,{yaw=8})
		plot.beltBars[i] = {b, sw}
	end
	for i=1,5 do for _,dx in ipairs({-3.9,3.9}) do
		box(plot.beltGroup,"BeltLeg",0.7,2.2,0.7,ox+dx,1.1,-1+i*7,PAL.dark,Enum.Material.Metal)
	end end
	for _,dx in ipairs({-3.8,3.8}) do box(plot.beltGroup,"BeltRail",0.4,0.9,34,ox+dx,3.7,12,PAL.teal,Enum.Material.Metal) end
	-- Crew-C conveyor detail: chevron belt texture, guide rollers,
	-- end chute, motor cooling fins.
	for i=1,10 do box(plot.beltGroup,"BeltChevron",4.6,0.16,0.7,ox,3.08,-1.5+i*3,PAL.teal,Enum.Material.Rubber,{yaw=(i%2==0) and 18 or -18}) end
	for i=1,6 do for _,dx in ipairs({-3.55,3.55}) do cyl(plot.beltGroup,"BeltGuideRoller",0.42,1.15,ox+dx,3.55,1+i*4.6,PAL.sunny,Enum.Material.Metal,{roll=0}) end end
	box(plot.beltGroup,"BeltChute",6.4,0.5,5.5,ox,2.5,29.5,PAL.metal,Enum.Material.DiamondPlate,{pitch=22})
	for i=1,4 do box(plot.beltGroup,"BeltMotorFin",5,0.35,4.9,ox+6.4,0.7+i*0.85,24,PAL.dark,Enum.Material.Metal) end
	box(plot.beltGroup,"BeltMotor",4.6,3.6,4.6,ox+6.4,1.8,24,PAL.coral,Enum.Material.Metal,{collide=true})
	cyl(plot.beltGroup,"BeltMotorFan",1.5,0.5,ox+6.4,1.8,21.6,PAL.dark,Enum.Material.Metal,{pitch=90,roll=0})
	-- sell counter front
	box(plot.sellGroup,"SellCounter",20,4.4,6,ox,2.2,32,PAL.wood,Enum.Material.WoodPlanks,{collide=true,action="sell"})
	box(plot.sellGroup,"SellTop",21,0.7,7,ox,4.7,32,PAL.white,Enum.Material.Marble,{action="sell"})
	awning(plot.sellGroup,ox,10.6,31,23,PAL.teal,PAL.white,0)
	for _,dx in ipairs({-10,10}) do cyl(plot.sellGroup,"SellPost",0.4,10.6,ox+dx,5.3,29,PAL.darkwood,Enum.Material.Wood,{roll=0}) end
	sign(plot.sellGroup,"SELL SOAP HERE",19,3.2,ox,13,31,PAL.teal,PAL.white)
	soapStack(plot.sellGroup,ox-7,5.1,32,4); soapStack(plot.sellGroup,ox+7,5.1,32,3)
	bottle(plot.sellGroup,ox+3,5.1,31,PAL.pink,1.2)
	-- Crew D detail: gift-wrap spot on the counter top (same
	-- footprint, sell lane clear) -- wrapped bar + bow, ribbon
	-- spool, scissors, tag stack. Decorative only.
	box(plot.sellGroup,"GiftWrapBar",2.3,0.85,1.5,ox-3.2,5.55,31.2,PAL.mint,Enum.Material.SmoothPlastic,{yaw=14})
	box(plot.sellGroup,"GiftWrapBand",2.4,0.92,0.5,ox-3.2,5.55,31.2,PAL.coral,Enum.Material.SmoothPlastic,{yaw=14})
	ball(plot.sellGroup,"GiftBowL",0.72,ox-3.55,6.25,31.2,PAL.coral,Enum.Material.SmoothPlastic)
	ball(plot.sellGroup,"GiftBowR",0.72,ox-2.85,6.25,31.2,PAL.coral,Enum.Material.SmoothPlastic)
	cyl(plot.sellGroup,"RibbonSpool",0.62,0.85,ox-1.4,5.55,32.6,PAL.pink,Enum.Material.Fabric,{roll=0})
	cyl(plot.sellGroup,"RibbonSpoolTop",0.78,0.18,ox-1.4,6.05,32.6,PAL.wood,Enum.Material.Wood,{roll=0})
	box(plot.sellGroup,"RibbonTail",1.5,0.12,0.42,ox-0.55,5.2,32.9,PAL.pink,Enum.Material.Fabric,{yaw=-28})
	box(plot.sellGroup,"ScissorBladeA",1.25,0.1,0.3,ox+5.6,5.22,32.7,PAL.metal,Enum.Material.Metal,{yaw=24})
	box(plot.sellGroup,"ScissorBladeB",1.25,0.1,0.3,ox+5.6,5.3,32.7,PAL.metal,Enum.Material.Metal,{yaw=-14})
	ball(plot.sellGroup,"ScissorGripA",0.5,ox+6.25,5.3,33.15,PAL.purple,Enum.Material.SmoothPlastic)
	ball(plot.sellGroup,"ScissorGripB",0.5,ox+6.3,5.3,32.3,PAL.purple,Enum.Material.SmoothPlastic)
	box(plot.sellGroup,"GiftTagStack",1.05,0.3,0.75,ox+1.6,5.28,32.8,PAL.white,Enum.Material.SmoothPlastic,{yaw=-16})
	plot.sellPos = Vector3.new(ox,4,32)
	plot.sellPrompt = prompt(plot.sellGroup:FindFirstChild("SellCounter"), "Sell all soap", 0.35)
	-- dressing: crates, barrels, bottles, lanterns, trees, bunting
	crate(plot.dressGroup,ox-34,1.7,26,3.4,PAL.sunny); crate(plot.dressGroup,ox-34,5,26,3,PAL.teal); crate(plot.dressGroup,ox-30,1.5,30,3,PAL.pink)
	barrel(plot.dressGroup,ox+34,24,PAL.sky); barrel(plot.dressGroup,ox+31,28,PAL.coral); barrel(plot.dressGroup,ox-34,-26,PAL.purple)
	for i=1,4 do bottle(plot.dressGroup,ox-36+i*2.2,0.5,18,({PAL.pink,PAL.sky,PAL.mint,PAL.orange})[i],1.4) end
	lantern(plot.dressGroup,ox-38,0,38,PAL.sunny); lantern(plot.dressGroup,ox+38,0,38,PAL.pink)
	lantern(plot.dressGroup,ox-38,0,-34,PAL.sky); lantern(plot.dressGroup,ox+38,0,-34,PAL.mint)
	tree(plot.dressGroup,ox-36,2,1,PAL.grass); tree(plot.dressGroup,ox+36,-6,1.1,PAL.mint)
	for i=1,9 do
		local bx=ox-32+i*7; local by=13.5-math.sin(i/9*3.14)*1.6
		box(plot.dressGroup,"Bunting",2.6,3.2,0.25,bx,by,36,({PAL.coral,PAL.sunny,PAL.teal,PAL.pink,PAL.purple})[(i%5)+1],Enum.Material.Fabric,{pitch=8})
	end

	-- dense modeled dressing: shelves, display tables, planters, rugs
	for _,sx in ipairs({-34,34}) do
		box(plot.dressGroup,"ShelfUnit",3,10,18,ox+sx,5,-14,PAL.wood,Enum.Material.WoodPlanks,{collide=true})
		for lvl=1,3 do
			box(plot.dressGroup,"ShelfBoard",3.6,0.5,18,ox+sx,lvl*3,-14,PAL.darkwood,Enum.Material.Wood)
			for i=1,5 do
				if (lvl+i)%2==0 then bottle(plot.dressGroup,ox+sx,lvl*3+0.3,-20+i*3,({PAL.pink,PAL.sky,PAL.mint,PAL.orange,PAL.purple})[(i+lvl)%5+1],1)
				else soapStack(plot.dressGroup,ox+sx,lvl*3+0.3,-20+i*3,2) end
			end
		end
	end
	for _,tp in ipairs({{-27,16},{27,16}}) do
		box(plot.dressGroup,"DisplayTable",10,1,6,ox+tp[1],3,tp[2],PAL.white,Enum.Material.Marble,{collide=true})
		for _,dx in ipairs({-4,4}) do box(plot.dressGroup,"TableLeg",0.8,3,0.8,ox+tp[1]+dx,1.5,tp[2],PAL.darkwood,Enum.Material.Wood) end
		soapStack(plot.dressGroup,ox+tp[1]-2.5,3.6,tp[2],4); soapStack(plot.dressGroup,ox+tp[1]+2.5,3.6,tp[2],3)
		bottle(plot.dressGroup,ox+tp[1],3.6,tp[2]-1.5,PAL.coral,1.1)
		awning(plot.dressGroup,ox+tp[1],9.5,tp[2],12,({PAL.coral,PAL.teal,PAL.pink,PAL.sunny})[(tp[1]>0 and 2 or 1)],PAL.white,0)
		for _,dx in ipairs({-5.5,5.5}) do cyl(plot.dressGroup,"TablePost",0.3,9.5,ox+tp[1]+dx,4.75,tp[2]-2.5,PAL.darkwood,Enum.Material.Wood,{roll=0}) end
	end
	for i=1,5 do
		local px=ox-32+i*13
		cyl(plot.dressGroup,"Planter",2,1.8,px,0.9,38,PAL.coral,Enum.Material.Brick,{roll=0,collide=true})
		ball(plot.dressGroup,"PlanterBush",3.2,px,2.8,38,PAL.mint,Enum.Material.Grass)
		for f=1,4 do ball(plot.dressGroup,"PlanterFlower",0.7,px+math.sin(f*1.7)*1.3,3.9,38+math.cos(f*1.7)*1.3,({PAL.pink,PAL.sunny,PAL.purple,PAL.white})[f],Enum.Material.SmoothPlastic) end
	end
	cyl(plot.dressGroup,"Rug",9,0.25,ox,0.65,20,PAL.pink,Enum.Material.Fabric,{roll=0})
	cyl(plot.dressGroup,"RugInner",6,0.3,ox,0.68,20,PAL.sunny,Enum.Material.Fabric,{roll=0})
	box(plot.dressGroup,"BubbleMachine",4,5,4,ox-12,2.5,26,PAL.sky,Enum.Material.Metal,{collide=true})
	cyl(plot.dressGroup,"BubbleNozzle",1.2,2,ox-12,6,26,PAL.purple,Enum.Material.Metal,{roll=0})
	for i=1,7 do ball(plot.dressGroup,"MachineBubble",0.7+(i%3)*0.3,ox-12+math.sin(i*2)*2,7.5+i*0.9,26+math.cos(i*2)*2,C(220,250,255),Enum.Material.Glass,{transparency=0.3}) end
	for i=1,4 do
		ball(plot.dressGroup,"IngredientSack",3.4,ox+28+(i%2)*4,1.6,18+math.floor((i-1)/2)*4,({PAL.cream,PAL.soapC,PAL.soapD,PAL.soapB})[i],Enum.Material.Fabric)
	end
	-- back lawn structure so the unbuilt half reads as a garden, not void
	box(folder,"BackHedge",76,2.4,2.6,ox,1.2,-37.5,C(44,158,78),Enum.Material.Grass,{collide=true})
	for i=0,9 do ellip(folder,"BackHedgeTop",7.6,1.6,3.2,ox-34+i*7.6,2.8,-37.5,
		(i%2==0) and C(64,190,96) or C(52,174,86),Enum.Material.Grass) end
	for _,sx in ipairs({-1,1}) do
		box(folder,"SideHedge",2.6,2.4,30,ox+sx*37.5,1.2,-22,C(44,158,78),Enum.Material.Grass,{collide=true})
		for i=0,3 do ellip(folder,"SideHedgeTop",3.2,1.6,7.4,ox+sx*37.5,2.8,-33+i*7.4,
			(i%2==0) and C(64,190,96) or C(52,174,86),Enum.Material.Grass) end
	end
	-- compost + water butt corner, grouped
	box(folder,"CompostBin",5,3.4,4,ox-33,1.7,-33,PAL.darkwood,Enum.Material.WoodPlanks,{collide=true})
	for i=1,3 do box(folder,"CompostSlat",5.3,0.4,4.3,ox-33,0.8+i*0.95,-33,PAL.wood,Enum.Material.Wood) end
	ellip(folder,"CompostHeap",4.2,1.6,3.2,ox-33,3.7,-33,C(110,80,50),Enum.Material.Ground)
	barrel(folder,ox-27,-33.5,PAL.teal)
	cyl(folder,"WaterButtTap",0.22,1.4,ox-27,1.1,-32.1,PAL.sunny,Enum.Material.Metal,{pitch=90,roll=0})
	-- stations + buy pads
	local padPos = {table={-18,10},press={10,-14},conveyor={10,4},mixer={-24,-6},mold={24,-6},scent={-24,20},garden={22,2},pack={-24,-24},store={-16,24},truck={14,20},rooftop={16,-24}}
	for _,st in ipairs(STATIONS) do
		plot.stations[st.id] = stationVisual(plot, st, ox)
		local pp = padPos[st.id]
		local pad = cyl(folder,"BuyPad_"..st.id,3.3,0.55,ox+pp[1],0.55,pp[2],PAL.sunny,Enum.Material.SmoothPlastic,{roll=0,collide=false,action="buy",station=st.id})
		local ring=cyl(folder,"BuyPadRing",3.9,0.35,ox+pp[1],0.4,pp[2],PAL.coral,Enum.Material.SmoothPlastic,{roll=0})
		-- two-line pad sign (name / price) reads from the gate; post sits
		-- under the sign span (was past its edge: floating-sign look)
		local psign=sign(folder,st.name.."\n$"..st.cost,12,3.2,ox+pp[1],6.0,pp[2],PAL.navy,PAL.white)
		local post=cyl(folder,"PadPost",0.3,5,ox+pp[1]-5.2,2.5,pp[2],PAL.dark,Enum.Material.Metal,{roll=0})
		plot.padDecor = plot.padDecor or {}; plot.padDecor[st.id]={ring,psign,post}
		plot.pads[st.id] = pad
		local pr = prompt(pad, "Buy "..st.name.." $"..st.cost, 0.45)
		pr:SetAttribute("StationId", st.id)
		plot["prompt_"..st.id] = pr
	end
	-- worker NPC spots (shown as hired) + customer
	plot.workerModels = {}
	local wcols = {PAL.teal,PAL.coral,PAL.purple,PAL.orange,PAL.sky}
	for i=1,5 do
		local m = npc(folder, ox-14+i*6, -16, wcols[i], PAL.navy, C(255,205,160), PAL.dark, PAL.sunny, 1)
		m.Name = "Worker"..i; plot.workerModels[i] = m
		-- Crew-D: held soap bar so workers read as WORKING at their station
		-- (named HandR so the arm-chop verb cycle carries it)
		box(m,"HandR",1.5,0.55,1.0,ox-14+i*6+1.4,2.55,-15.1,({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD,PAL.mint})[i],Enum.Material.SmoothPlastic,{yaw=18})
	end
	plot.customer = npc(folder, ox+13, 36, PAL.pink, PAL.purple, C(240,190,150), C(90,50,30), PAL.mint)
	plots[idx] = plot
	return plot
end
for i=1,4 do buildPlot(i) end

local function setModelVisible(model, visible)
	for _,d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			if d:GetAttribute("OrigTrans") == nil then d:SetAttribute("OrigTrans", d.Transparency); d:SetAttribute("OrigQuery", d.CanQuery) end
			d.Transparency = visible and (d:GetAttribute("OrigTrans") or 0) or 1
			d.CanCollide = visible and d:GetAttribute("OrigCollide") == true
			d.CanQuery = visible and d:GetAttribute("OrigQuery") == true -- DEEP-G
		elseif d:IsA("SurfaceGui") or d:IsA("PointLight") then
			d.Enabled = visible
		end
	end
end
for _,plot in ipairs(plots) do
	for _,g in ipairs({plot.factoryGroup,plot.pressGroup,plot.beltGroup,plot.sellGroup,plot.dressGroup,plot.customer}) do
		for _,d in ipairs(g:GetDescendants()) do
			if d:IsA("BasePart") then d:SetAttribute("OrigCollide", d.CanCollide) end
		end
	end
	if plot.footprints then for _,g in pairs(plot.footprints) do
		for _,d in ipairs(g:GetDescendants()) do
			if d:IsA("BasePart") then d:SetAttribute("OrigCollide", d.CanCollide) end
		end
		setModelVisible(g,false)
	end end
	for _,g in pairs(plot.stations) do
		for _,d in ipairs(g:GetDescendants()) do
			if d:IsA("BasePart") then d:SetAttribute("OrigCollide", d.CanCollide) end
		end
		setModelVisible(g,false)
	end
	for _,m in ipairs(plot.workerModels) do setModelVisible(m,false) end
end

-- ---------- state / save (session-locked, Studio-safe) ----------
local store = nil
pcall(function() store = DSS:GetDataStore("SoapFactoryTycoonV1") end)
local SESSION = tostring(math.random(100000,999999)).."-"..tostring(os.time())
local data = {} -- [player] = state
local function fresh()
	return { cash=CONFIG.StartCash, bars=0, level=1, xp=0, prestige=0, workers=0,
		workerRoles={"Mixer","Presser","Seller","Packer","Mixer"}, -- Crew D ASSIGN truth
		owned={}, pressed=0, sold=0, earned=0, prestigeBase=0, questsDone={}, lastDaily=0, tutorial=1, stage="mix", mix=0 }
end
local function sanitize(s)
	local f = fresh(); if type(s)~="table" then return f end
	for k,v in pairs(f) do if type(s[k])==type(v) then f[k]=s[k] end end
	if type(s.owned)=="table" then f.owned=s.owned end
	if type(s.questsDone)=="table" then f.questsDone=s.questsDone end
	f.cash=math.max(0,math.floor(f.cash)); f.bars=math.max(0,math.floor(f.bars))
	f.workers=math.clamp(math.floor(f.workers),0,5); f.prestige=math.max(0,math.floor(f.prestige))
	do local roles={Mixer=true,Presser=true,Seller=true,Packer=true}
		local def={"Mixer","Presser","Seller","Packer","Mixer"}; f.workerRoles={}
		for i=1,5 do local r=type(s.workerRoles)=="table" and s.workerRoles[i] or nil
			f.workerRoles[i]=roles[r] and r or def[i] end end
	if not ({mix=true,pour=true,cut=true,carry=true})[f.stage] then f.stage="mix" end
	f.mix=math.clamp(math.floor(f.mix),0,4)
	f.prestigeBase=math.max(0,math.floor(f.prestigeBase or 0))
	-- Crew D: old saves kept lifetime `earned` across prestige with
	-- no base, so prestige could re-fire instantly. Anchor them.
	if f.prestige>0 and f.prestigeBase==0 then f.prestigeBase=f.earned end
	return f
end
local function load(player)
	local st = fresh()
	if store then
		local ok, saved = pcall(function()
			return store:UpdateAsync("p_"..player.UserId, function(old)
				if old and old._lock and old._lock ~= SESSION and (os.time()-(old._lockTime or 0)) < 180 then
					return nil -- another live session holds it; keep old
				end
				local base = (old and old.data) or nil
				return { _lock=SESSION, _lockTime=os.time(), data=base }
			end)
		end)
		if ok and saved and saved.data then st = sanitize(saved.data) end
	end
	data[player] = st
	return st
end
local function save(player, release)
	local st = data[player]; if not st or not store then return end
	pcall(function()
		store:UpdateAsync("p_"..player.UserId, function(old)
			if old and old._lock and old._lock ~= SESSION and not release then return nil end
			return { _lock = release and nil or SESSION, _lockTime=os.time(), data=st }
		end)
	end)
end

local function valueMult(st)
	local m = 1
	for _,s in ipairs(STATIONS) do if st.owned[s.id] then m = m + s.value end end
	return m * (1 + st.prestige*CONFIG.PrestigeBonusPer)
end
-- Crew D: ASSIGN is real -- a worker at their role station (owned)
-- adds 0.55 bars/sec, otherwise 0.4. No wage; hire cost is upfront.
local ROLE_STATION = { Mixer="mixer", Presser="press", Seller="store", Packer="pack" }
local function workerRate(st, i)
	local role = st.workerRoles and st.workerRoles[i]
	local station = role and ROLE_STATION[role]
	return (station and st.owned[station]) and 0.55 or 0.4
end
local function autoRate(st)
	if not st.owned.conveyor then return 0 end -- automation/workers need the belt
	local r = 0
	for i=1,st.workers do r = r + workerRate(st, i) end
	for _,s in ipairs(STATIONS) do if st.owned[s.id] then r = r + s.auto end end
	return r
end
local function storageCap(st) return CONFIG.BaseStorage + (st.owned.conveyor and 60 or 0) + (st.owned.pack and 240 or 0) + (st.owned.store and 300 or 0) end
local function barValue(st) return math.floor(CONFIG.BaseBarValue * valueMult(st) + 0.5) end

local function plotOf(player)
	for _,p in ipairs(plots) do if p.owner==player then return p end end
	return nil
end
local function refreshPlot(plot)
	local st = plot.owner and data[plot.owner]
	local owned = function(id) return st ~= nil and st.owned[id] == true end
	for _,s in ipairs(STATIONS) do
		setModelVisible(plot.stations[s.id], owned(s.id))
	end
	-- start almost nothing: world grows with purchases
	setModelVisible(plot.factoryGroup, owned("mixer"))
	setModelVisible(plot.pressGroup, owned("press"))
	setModelVisible(plot.beltGroup, owned("conveyor"))
	setModelVisible(plot.sellGroup, owned("store"))
	setModelVisible(plot.dressGroup, owned("scent"))
	setModelVisible(plot.customer, owned("store"))
	-- Next-3 buy pads visible (name+price signs): next = solid + hold-E,
	-- +1/+2 = dim preview so the spine ahead is readable, no clutter.
	-- Footprint only for the next build; prompts only on the next pad.
	local nextIdx = nil
	for i,s in ipairs(STATIONS) do if not owned(s.id) then nextIdx = i break end end
	local nextId = nextIdx and STATIONS[nextIdx].id or nil
	if plot.footprints then
		for id,g in pairs(plot.footprints) do setModelVisible(g, plot.owner ~= nil and id == nextId) end
	end
	for i,s in ipairs(STATIONS) do
		local rank = (nextIdx and plot.owner ~= nil) and (i - nextIdx) or 99
		local show = rank >= 0 and rank <= 2
		plot.pads[s.id].Transparency = rank == 0 and 0 or (show and 0.45 or 1)
		plot.pads[s.id].CanQuery = rank == 0
		-- Crew-C next-3 read: next pad mint when affordable, sunny
		-- while saving; +1/+2 previews stay dim ghosts.
		if rank == 0 then
			plot.pads[s.id].Color = (st and st.cash >= s.cost) and PAL.mint or PAL.sunny
		elseif show then
			plot.pads[s.id].Color = PAL.sunny
		end
		if plot.padDecor and plot.padDecor[s.id] then
			for _,d in ipairs(plot.padDecor[s.id]) do
				d.Transparency = rank == 0 and 0 or (show and 0.35 or 1); d.CanQuery = false
				local g=d:FindFirstChildOfClass("SurfaceGui"); if g then g.Enabled=show end
			end
		end
		plot["prompt_"..s.id].Enabled = rank == 0
	end
	for i,m in ipairs(plot.workerModels) do setModelVisible(m, st ~= nil and st.workers >= i) end
	local gui = plot.ownerSign:FindFirstChildOfClass("SurfaceGui")
	if gui then
		local t = gui:FindFirstChildOfClass("TextLabel")
		if t then t.Text = plot.owner and (plot.owner.DisplayName.."'s SOAP FACTORY") or "CLAIM THIS PLOT" end
	end
end
local sendState = (function() local impl = function(player) -- STATE-SAFETY v1: wrapped below (pcall + minimal fallback)
	local st = data[player]; if not st then return end
	local plot = plotOf(player)
	local ownedList = {}
	for _,s in ipairs(STATIONS) do ownedList[s.id] = st.owned[s.id] == true end
	StateR:FireClient(player, {
		cash=st.cash, bars=st.bars, cap=storageCap(st), level=st.level, xp=st.xp,
		xpNext=st.level*100, prestige=st.prestige, workers=st.workers, workerRoles=st.workerRoles,
		barValue=barValue(st), auto=autoRate(st), owned=ownedList,
		pressed=st.pressed, sold=st.sold, earned=st.earned, prestigeBase=st.prestigeBase or 0, tutorial=st.tutorial,
		plotX = plot and plot.ox or 0, stage=st.stage, mix=st.mix, dailyReady = (os.time()-st.lastDaily) > 86400,
		questsDone=st.questsDone,
	})
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Cash.Value = st.cash; ls.Level.Value = st.level; ls.Prestige.Value = st.prestige
	end
end
	-- STATE-SAFETY v1: pcall the whole state build/send. One bad optional field
	-- (settings/coop/seasonal/workers/vehicle/...) used to error before
	-- FireClient, so the client sat on "Waiting for server" with no
	-- jobs forever. On failure send a minimal jobs/state payload
	-- (unless a full state landed in the last 30s, so a transient
	-- error never clobbers a good HUD); next broadcast self-heals.
	local fallbackNoted, lastOkAt = false, {}
	return function(player)
		local ok, err = pcall(impl, player)
		if ok then lastOkAt[player] = os.clock(); return end
		if not fallbackNoted then -- info once per session, never warn-spam
			fallbackNoted = true
			print("[state-safety] SoapTycoon sendState fallback (once/session): " .. tostring(err))
		end
		if os.clock() - (lastOkAt[player] or -1e9) > 30 then
			pcall(function()
				StateR:FireClient(player, { _minimal = true, cash = 0, bars = 0, cap = 0, level = 1, xp = 0,
				xpNext = 100, prestige = 0, workers = 0, barValue = 0, auto = 0,
				owned = {}, pressed = 0, sold = 0, earned = 0, tutorial = 0,
				plotX = 0, stage = "mix", mix = 0, dailyReady = false, questsDone = {} })
			end)
		end
	end
end)()
local function toast(player,msg) ToastR:FireClient(player,msg) end
local function gainXP(player, st, n)
	st.xp = st.xp + n
	while st.xp >= st.level*100 do st.xp = st.xp - st.level*100; st.level = st.level + 1
		toast(player,"LEVEL UP! You are level "..st.level) end
end

local pressAnim = {}
local function nearPos(player,pos,dist)
	local char=player.Character; local hrp=char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return true end -- harness / no character: allow
	return (hrp.Position-pos).Magnitude <= dist
end
local function doHand(player, action)
	local st=data[player]; local plot=plotOf(player)
	if not st or not plot then return end
	if not nearPos(player, plot.handPos, 24) then toast(player,"Walk to your hand bench (MIX -> POUR -> CUT)!") return end
	local needMix = st.owned.table and 2 or 4
	if action=="mix" then
		if st.stage~="mix" then toast(player,"Next: "..string.upper(st.stage).." your batch!") return end
		st.mix = st.mix + 1
		-- verb feel: spoon stirs (tilt flips), soap surface rises/swirls
		if plot.spoon then
			plot.spoon.CFrame = CFrame.new(plot.ox-11.2,6.6,-2) * CFrame.Angles(0,0,math.rad(st.mix%2==0 and 42 or 14))
		end
		plot.mixSoap.Size = Vector3.new(4.5,0.55+st.mix*0.14,4.5)
		plot.mixSoap.Transparency = math.max(0, 0.55 - st.mix*0.16)
		plot.mixSoap.Color = ({PAL.soapB,PAL.soapA,PAL.soapC,PAL.soapD})[(st.mix%4)+1]
		if st.mix >= needMix then st.stage="pour"; st.tutorial=math.max(st.tutorial,2); toast(player,"Mixed! Click the MOLD to pour.") end
	elseif action=="pour" then
		if st.stage~="pour" then toast(player,"Mix the bowl first!") return end
		st.stage="cut"; plot.moldFill.Transparency=0; plot.cutLoaf.Transparency=0; for _,sw in ipairs(plot.moldSwirls or {}) do sw.Transparency=0 end; if plot.loafStamp then plot.loafStamp.Transparency=0 end
		plot.moldFill.Size = Vector3.new(6.2,0.9,4.2) -- poured high, settles
		task.delay(0.35,function() plot.moldFill.Size = Vector3.new(6.2,0.45,4.2) end)
		toast(player,"Poured! Click the CUTTING BOARD to cut bars.")
	elseif action=="cut" then
		if st.stage~="cut" then toast(player,"Pour the mold first!") return end
		if st.bars >= storageCap(st) then toast(player,"Storage full! SELL first, then cut.") return end
		st.mix = st.mix + 1
		if plot.knife then -- knife chops down and back up
			plot.knife.Position = Vector3.new(plot.ox+8.6,3.9,-2)
			task.delay(0.16,function() plot.knife.Position = Vector3.new(plot.ox+8.6,4.6,-2) end)
		end
		if st.mix >= needMix + 3 then
			local want = st.owned.table and 6 or 4
			local gained = math.min(want, storageCap(st) - st.bars) -- only bars that fit exist
			st.bars = st.bars + gained; st.pressed = st.pressed + gained
			st.stage="carry"; st.mix=0; plot.moldFill.Transparency=1; plot.cutLoaf.Transparency=1; plot.mixSoap.Transparency=0.55; for _,sw in ipairs(plot.moldSwirls or {}) do sw.Transparency=1 end; if plot.loafStamp then plot.loafStamp.Transparency=1 end
			st.tutorial=math.max(st.tutorial,3)
			toast(player,"Cut "..gained.." bars!"..(gained < want and " Storage full - the rest did not fit. SELL first next batch!" or " Carry the crate to SELL SOAP."))
			gainXP(player,st,4)
		end
	end
	sendState(player)
end
local function doPress(player)
	local st = data[player]; local plot = plotOf(player)
	if not st or not plot then return end
	if not st.owned.press then toast(player,"Hand-make soap first: MIX -> POUR -> CUT, then buy the Soap Press ($250).") return end
	local now = os.clock()
	if pressAnim[player] and now - pressAnim[player] < CONFIG.PressCooldown then return end
	local char = player.Character; local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp and (hrp.Position - plot.pressPos).Magnitude > 24 then toast(player,"Walk to your SOAP PRESS to press bars!") return end
	if st.bars >= storageCap(st) then toast(player,"Storage full! SELL your soap at the counter.") return end
	pressAnim[player] = now
	local want = 2 + (st.owned.mold and 1 or 0) + (st.owned.pack and 1 or 0)
	local gained = math.min(want, storageCap(st) - st.bars)
	st.bars = st.bars + gained
	st.pressed = st.pressed + gained
	if gained < want then toast(player,"Pressed "..gained.." bars - storage full, SELL your soap!") end
	
	gainXP(player, st, 2)
	-- ram animation + bar color cycle
	plot.pressRam.Position = Vector3.new(plot.ox, 6.2, -8)
	plot.pressBar.Color = ({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[(st.pressed%4)+1]
	task.delay(0.14, function() plot.pressRam.Position = Vector3.new(plot.ox, 9.5, -8) end)
	sendState(player)
end
local function doSell(player)
	local st = data[player]; local plot = plotOf(player); if not st or not plot then return end
	if not nearPos(player, plot.smallSellPos, 20) then toast(player,"Carry your soap to the SELL SOAP table!") return end
	if st.bars <= 0 then toast(player,"No soap to sell yet -- MIX, POUR, CUT by hand!") return end
	local pay = st.bars * barValue(st)
	st.cash = st.cash + pay; st.earned = st.earned + pay; st.sold = st.sold + st.bars
	local n = st.bars; st.bars = 0
	if st.stage=="carry" then st.stage="mix"; st.mix=0 end; if st.tutorial < 4 then st.tutorial = 4 end
	gainXP(player, st, math.floor(n/2))
	toast(player, "Sold "..n.." bars for $"..pay.."!")
	sendState(player)
end
local function doBuy(player, id)
	local st = data[player]; local plot = plotOf(player)
	if not st or not plot then return end
	for _,s in ipairs(STATIONS) do if s.id==id then
		if st.owned[id] then toast(player, s.name.." already built!") return end
		for _,prev in ipairs(STATIONS) do
			if prev.id==id then break end
			if not st.owned[prev.id] then toast(player,"Build "..prev.name.." first ($"..prev.cost..")!") return end
		end
		if st.cash < s.cost then toast(player, "Need $"..s.cost.." for "..s.name.." (you have $"..st.cash..")") return end
		st.cash = st.cash - s.cost; st.owned[id] = true
		st.tutorial = 5
		gainXP(player, st, 25)
		toast(player, "Built "..s.name.."! "..s.desc)
		refreshPlot(plot); sendState(player); return
	end end
end
local function doHire(player, slot)
	local st = data[player]; local plot = plotOf(player)
	if not st or not plot then return end
	if not st.owned.conveyor then toast(player,"Workers need the Conveyor Belt first!") return end
	if st.workers >= 5 then toast(player,"Worker team full (5)!") return end
	-- Crew D slot truth: hires are sequential (escalating cost), so a
	-- named candidate past the next slot cannot be hired out of order.
	slot = tonumber(slot)
	if slot and math.floor(slot) ~= st.workers + 1 then
		toast(player,"Hire worker "..(st.workers+1).." first - the team hires in order.") return
	end
	local cost = WORKER_COST[st.workers+1]
	if st.cash < cost then toast(player,"Need $"..cost.." to hire a worker.") return end
	st.cash = st.cash - cost; st.workers = st.workers + 1
	toast(player,"Worker hired as "..st.workerRoles[st.workers].."! +"..workerRate(st,st.workers).." bars/sec (ASSIGN in WORKERS to move stations).")
	refreshPlot(plot); sendState(player)
end
local function doFire(player, slot)
	local st = data[player]; local plot = plotOf(player)
	if not st or not plot then return end
	if st.workers <= 0 then toast(player,"No workers to fire.") return end
	-- Crew D slot truth: FIRE removes THAT worker (roles shift up),
	-- not silently the last hire while the card named someone else.
	slot = math.floor(tonumber(slot) or st.workers)
	if slot < 1 or slot > st.workers then toast(player,"That worker is not on your team.") return end
	local def = {"Mixer","Presser","Seller","Packer","Mixer"}
	for i = slot, 4 do st.workerRoles[i] = st.workerRoles[i+1] end
	st.workerRoles[5] = def[5]
	st.workers = st.workers - 1
	toast(player,"Worker "..slot.." fired. Auto rate now "..string.format("%.2f",autoRate(st)).." bars/sec.")
	refreshPlot(plot); sendState(player)
end
local function doAssign(player, slot)
	local st = data[player]; if not st then return end
	slot = math.floor(tonumber(slot) or 0)
	if slot < 1 or slot > st.workers then toast(player,"Hire that worker first, then ASSIGN their station.") return end
	local order = {"Mixer","Presser","Seller","Packer"}
	local idx = 1
	for i,r in ipairs(order) do if r == st.workerRoles[slot] then idx = i end end
	st.workerRoles[slot] = order[idx % #order + 1]
	local station = ROLE_STATION[st.workerRoles[slot]]
	toast(player,"Worker "..slot.." assigned "..st.workerRoles[slot].." - +"..workerRate(st,slot)
		.." bars/sec"..(st.owned[station] and " (station bonus!)" or " (build that station for +0.55)"))
	sendState(player)
end
local function doPrestige(player)
	local st = data[player]; local plot = plotOf(player)
	if not st or not plot then return end
	-- Crew D prestige honesty: gate on earnings SINCE last prestige
	-- (earned is kept for quests, so lifetime alone re-fired free).
	local sincePrestige = st.earned - (st.prestigeBase or 0)
	if sincePrestige < CONFIG.PrestigeCost then
		toast(player,"Prestige needs $"..CONFIG.PrestigeCost.." earned since last prestige (you: $"..sincePrestige..")") return end
	local keep = { prestige=st.prestige+1, pressed=st.pressed, sold=st.sold, earned=st.earned,
		prestigeBase=st.earned,
		questsDone=st.questsDone, lastDaily=st.lastDaily, level=st.level }
	local f = fresh()
	for k,v in pairs(keep) do f[k]=v end
	f.tutorial = 1; f.stage="mix"; f.mix=0
	data[player] = f
	toast(player,"PRESTIGE "..f.prestige.."! Permanent +25% bar value. Factory reset.")
	refreshPlot(plot); sendState(player)
end
local function doDaily(player)
	local st = data[player]; if not st then return end
	if not st.owned.table then toast(player,"Daily unlocks after your Work Table!") return end
	if os.time() - st.lastDaily <= 86400 then toast(player,"Daily reward already claimed. Come back tomorrow!") return end
	st.lastDaily = os.time(); st.cash = st.cash + CONFIG.DailyReward
	toast(player,"Daily reward: +$"..CONFIG.DailyReward.."!")
	sendState(player)
end
local function doQuest(player, qid)
	local st = data[player]; if not st then return end
	for _,q in ipairs(QUESTS) do if q.id==qid then
		if st.questsDone[qid] then toast(player,"Quest already claimed.") return end
		if st[q.field] < q.goal then toast(player,q.name..": "..st[q.field].."/"..q.goal) return end
		st.questsDone[qid] = true; st.cash = st.cash + q.reward
		toast(player,"Quest complete: "..q.name.." +$"..q.reward)
		sendState(player); return
	end end
end

ActionR.OnServerEvent:Connect(function(player, action, arg)
	if action=="mix" or action=="pour" or action=="cut" then doHand(player, action)
	elseif action=="press" then doPress(player)
	elseif action=="sell" then doSell(player)
	elseif action=="buy" and type(arg)=="string" then doBuy(player, arg)
	elseif action=="hire" then doHire(player, arg)
	elseif action=="fire" then doFire(player, arg)
	elseif action=="assign" then doAssign(player, arg)
	elseif action=="prestige" then doPrestige(player)
	elseif action=="daily" then doDaily(player)
	elseif action=="quest" and type(arg)=="string" then doQuest(player, arg)
	elseif action=="state" then
		if data[player] then sendState(player)
		elseif plots.onPlayerAdded then task.spawn(plots.onPlayerAdded, player) end -- self-heal missed join
	end
end)
for _,plot in ipairs(plots) do
	plot.sellPrompt.Triggered:Connect(function(player)
		if plot.owner==player then doSell(player) else toast(player,"That is not your factory!") end
	end)
	for _,s in ipairs(STATIONS) do
		local pr = plot["prompt_"..s.id]
		pr.Triggered:Connect(function(player)
			if plot.owner==player then doBuy(player, s.id) else toast(player,"That is not your factory!") end
		end)
	end
end

for _,p in ipairs(plots) do refreshPlot(p) end
-- Idempotent join init + catch-up: PlayerAdded connects after the world
-- build, so early joiners are picked up by the GetPlayers loop; guard
-- (on the plots table; NOT data, whose pairs() loops are player states) collapses event/loop/"state" self-heal races to
-- one load, one leaderstats, one plot claim.
plots.joiningPlayers = {}
plots.onPlayerAdded = function(player)
	if data[player] or plots.joiningPlayers[player] then return end
	plots.joiningPlayers[player] = "joining"
	local ls = Instance.new("Folder"); ls.Name="leaderstats"; ls.Parent=player
	for _,n in ipairs({"Cash","Level","Prestige"}) do
		local v=Instance.new("IntValue"); v.Name=n; v.Parent=ls
	end
	load(player) -- yields on DataStore
	if plots.joiningPlayers[player] == "left" then plots.joiningPlayers[player] = nil; data[player]=nil; return end
	plots.joiningPlayers[player] = nil
	local plot=plotOf(player)
	for _,p in ipairs(plots) do if not p.owner then plot=p break end end
	if plot then
		plot.owner = player; refreshPlot(plot)
		player:SetAttribute("PlotX", plot.ox)
	end
	local function onCharacter(char)
		task.wait(0.2)
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and plot then hrp.CFrame = CFrame.new(plot.ox, 4, 52) end
		sendState(player)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then task.spawn(onCharacter, player.Character) end -- already spawned (catch-up join)
	task.delay(1, function() sendState(player)
		toast(player,"Welcome! Hand-make soap: MIX the bowl, POUR the mold, CUT bars, SELL.") end)
end
Players.PlayerAdded:Connect(plots.onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do task.spawn(plots.onPlayerAdded, player) end
Players.PlayerRemoving:Connect(function(player)
	if plots.joiningPlayers[player] then plots.joiningPlayers[player] = "left" end
	save(player, true)
	local plot = plotOf(player)
	if plot then plot.owner=nil; refreshPlot(plot) end
	data[player]=nil
end)

-- auto production + conveyor + NPC bob + autosave
task.spawn(function()
	local acc = {}
	while true do
		task.wait(0.25)
		for player, st in pairs(data) do
			local rate = autoRate(st)
			if rate > 0 and st.bars < storageCap(st) then
				acc[player] = (acc[player] or 0) + rate*0.25
				if acc[player] >= 1 then
					local add = math.min(math.floor(acc[player]), storageCap(st) - st.bars)
					acc[player] = math.min(acc[player] - add, 0.99) -- no banked burst past full
					st.bars = st.bars + add
					sendState(player)
				end
			end
		end
		for _,plot in ipairs(plots) do
			-- belt bars ONLY when conveyor owned (loop used to un-hide
			-- them floating over the yard before the belt existed)
			local active = plot.owner and data[plot.owner] and data[plot.owner].owned.conveyor
				and (autoRate(data[plot.owner])>0 or data[plot.owner].bars>0)
			for i,pair in ipairs(plot.beltBars) do
				local b, sw = pair[1], pair[2]
				b.Transparency = active and 0 or 1
				sw.Transparency = active and 0 or 1
				if active then
					local z = b.Position.Z + 1.1
					if z > 28 then z = -2 end
					b.Position = Vector3.new(plot.ox, 3.6, z)
					sw.Position = Vector3.new(plot.ox, 4.12, z)
				end
				local _=i
			end
			-- Workers stand AT owned stations doing the verb (arm chop/stir),
			-- not bobbing in a row. Anchor per worker, owned-filtered.
			local wst = plot.owner and data[plot.owner]
			local anchors = {}
			if wst then
				-- {station, anchorX, anchorZ, faceX, faceZ}: worker FACES the
				-- station it works (built facing +Z; rig rotated per anchor)
				local cand = { {"press",5.5,-8,0,-8}, {"conveyor",6,14,0,14},
					{"mixer",-24,-11,-24,-18}, {"mold",24,-11,24,-18},
					{"pack",-24,-28,-24,-34}, {"store",8,27,0,32},
					{"scent",-24,14,-24,8} }
				for _,c in ipairs(cand) do if wst.owned[c[1]] then anchors[#anchors+1]=c end end
				if #anchors == 0 then anchors = { {"conveyor",6,14,0,14} } end
			end
			for wi,m in ipairs(plot.workerModels) do
				local ph = m:GetAttribute("Phase") or 0
				local a = anchors[((wi-1) % math.max(#anchors,1)) + 1]
				-- Crew D: rig stands at its ASSIGNed role station when owned
				local roleStation = wst and wst.workerRoles and ROLE_STATION[wst.workerRoles[wi]]
				if roleStation then for _,c in ipairs(anchors) do if c[1]==roleStation then a=c break end end end
				if a and wst and wst.workers >= wi then
					local ax, az = plot.ox + a[2] + math.floor((wi-1)/math.max(#anchors,1))*3, a[3]
					local chop = math.sin(os.clock()*4.2+ph) -- arm verb cycle
					local bob = math.abs(math.sin(os.clock()*4.2+ph))*0.12
					-- facing: built +Z; yaw so +Z points anchor -> station
					local yaw = math.atan2((plot.ox + a[4]) - ax, a[5] - az)
					local rigCf = CFrame.new(ax, bob, az) * CFrame.Angles(0, yaw, 0)
					for _,d in ipairs(m:GetChildren()) do
						if d:IsA("BasePart") and d.Transparency < 1 then
							if d:GetAttribute("RelCF")==nil then
								-- part CFrame relative to build row (ox-14+wi*6, -16)
								local rel = CFrame.new(plot.ox-14+wi*6, 0, -16):Inverse() * d.CFrame
								d:SetAttribute("RelCF", rel)
							end
							local ay = 0
							if d.Name=="ArmR" or d.Name=="HandR" then ay = chop*0.55
							elseif d.Name=="ArmL" or d.Name=="HandL" then ay = -chop*0.35 end
							d.CFrame = (rigCf * d:GetAttribute("RelCF")) + Vector3.new(0, ay, 0)
						end
					end
				end
			end
		end
	end
end)
task.spawn(function()
	while true do task.wait(CONFIG.AutosaveSeconds)
		for player in pairs(data) do save(player,false) end
	end
end)
print("[SoapTycoon] server ready, plots=4 stations="..#STATIONS)

-- ===== DEEP-G detail loops x3 (shared plaza, non-collide, no query) =====
;(function()
	if true then return end -- hub-compact: DEEP-G plaza clutter OFF
	local world = WS:FindFirstChild("SoapWorld") or WS
	local g = Instance.new("Model"); g.Name = "DeepGPlaza"; g.Parent = world
	local n0 = 0
	-- G1 soap mascot statue on a bubble pedestal (plaza, clear of paths)
	do local x, z = -18, 62
		cyl(g,"GMascotBase",4.6,1.6,x,0.8,z,PAL.purple,Enum.Material.Marble,{roll=0})
		cyl(g,"GMascotTrim",4.9,0.5,x,1.8,z,PAL.sunny,Enum.Material.Metal,{roll=0})
		box(g,"GMascotBody",6.4,8.6,3.4,x,6.4,z,PAL.soapA,Enum.Material.SmoothPlastic,{yaw=8})
		box(g,"GMascotSwirl",5.2,1.1,3.7,x,9.6,z,PAL.white,Enum.Material.SmoothPlastic,{yaw=8})
		box(g,"GMascotSwirl2",4.4,0.9,3.7,x,3.6,z,PAL.soapB,Enum.Material.SmoothPlastic,{yaw=8})
		for _,sd in ipairs({-1,1}) do
			ellip(g,"GMascotEye",0.95,1.25,0.5,x+sd*1.55,7.6,z+1.85,PAL.white,Enum.Material.SmoothPlastic)
			ellip(g,"GMascotPupil",0.45,0.6,0.3,x+sd*1.55,7.55,z+2.1,PAL.navy,Enum.Material.SmoothPlastic)
			ellip(g,"GMascotCheek",1.15,0.7,0.35,x+sd*2.5,6.2,z+1.85,PAL.coral,Enum.Material.SmoothPlastic)
			beam(g,"GMascotArm",x+sd*3.1,7.4,z,x+sd*5.4,9.6,z+0.6,0.85,PAL.soapA,Enum.Material.SmoothPlastic)
			ball(g,"GMascotHand",1.25,x+sd*5.6,9.9,z+0.7,PAL.white,Enum.Material.SmoothPlastic)
			box(g,"GMascotFoot",2.0,0.9,3.2,x+sd*1.7,2.2,z+0.9,PAL.teal,Enum.Material.SmoothPlastic)
		end
		beam(g,"GMascotSmileL",x-1.3,6.35,z+1.95,x,5.8,z+2.05,0.32,PAL.navy,Enum.Material.SmoothPlastic)
		beam(g,"GMascotSmileR",x,5.8,z+2.05,x+1.3,6.35,z+1.95,0.32,PAL.navy,Enum.Material.SmoothPlastic)
		for i=1,7 do ball(g,"GMascotBubble",0.7+(i%3)*0.45,x-3+i*1.05,11.4+(i%2)*1.3,z+math.sin(i*2.1)*1.2,C(215,248,255),Enum.Material.Glass,{transparency=0.35}) end
		sign(g,"SUDS SAYS: MIX - POUR - CUT - SELL!",17,2.2,x,14.6,z,PAL.teal,PAL.white)
	end
	-- G2 delivery scooter with soap crate (plaza edge)
	do local x, z = 20, 64
		for _,dx in ipairs({-2.6,2.6}) do
			cyl(g,"GScooterWheel",1.35,0.7,x+dx,1.35,z,PAL.dark,Enum.Material.Rubber,{pitch=90,roll=0})
			cyl(g,"GScooterHub",0.55,0.85,x+dx,1.35,z,PAL.white,Enum.Material.Metal,{pitch=90,roll=0})
		end
		box(g,"GScooterDeck",6.4,0.55,1.7,x,1.9,z,PAL.coral,Enum.Material.Metal)
		ellip(g,"GScooterBody",4.6,2.2,2.1,x-0.6,3.1,z,PAL.coral,Enum.Material.Metal)
		box(g,"GScooterSeat",3.0,0.7,1.9,x-1.7,4.35,z,PAL.navy,Enum.Material.Fabric)
		beam(g,"GScooterStem",x+2.5,2.0,z,x+3.3,5.6,z,0.5,PAL.metal,Enum.Material.Metal)
		beam(g,"GScooterBar",x+3.3,5.7,z-1.5,x+3.3,5.7,z+1.5,0.42,PAL.dark,Enum.Material.Metal)
		ball(g,"GScooterLight",0.95,x+3.55,5.0,z,C(255,240,190),Enum.Material.Neon)
		box(g,"GScooterCrate",3.4,2.8,3.4,x-3.6,4.6,z,PAL.wood,Enum.Material.WoodPlanks)
		box(g,"GScooterCrateTrim",3.6,0.5,3.6,x-3.6,5.9,z,PAL.darkwood,Enum.Material.Wood)
		for i=0,3 do box(g,"GScooterSoap",1.25,0.75,2.2,x-4.6+(i%2)*1.9,6.45,z-0.9+math.floor(i/2)*1.8,({PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD})[i+1],Enum.Material.SmoothPlastic,{yaw=i*14}) end
		wedge(g,"GScooterFender",2.6,0.9,1.9,x+2.6,2.85,z,PAL.coral,Enum.Material.Metal,{yaw=90})
	end
	-- G3 bubble rainbow arch over plaza approach + scent flower rings
	for i=0,22 do
		local a = i/22*math.pi
		local col = ({PAL.coral,PAL.orange,PAL.sunny,PAL.mint,PAL.sky,PAL.purple})[1+(i%6)]
		ball(g,"GRainbowBubble",1.5+(i%3)*0.5,math.cos(a)*26,3+math.sin(a)*17,74,C(225,250,255),Enum.Material.Glass,{transparency=0.3})
		ball(g,"GRainbowDot",0.85,math.cos(a)*26,3+math.sin(a)*17,72.6,col,Enum.Material.Neon)
	end
	for _,c in ipairs({{-30,58},{30,58},{-30,78},{30,78}}) do
		for i=1,10 do local a=i/10*6.283
			ellip(g,"GFlowerPetal",0.85,0.35,0.85,c[1]+math.cos(a)*2.6,0.75,c[2]+math.sin(a)*2.6,({PAL.pink,PAL.sunny,PAL.purple,PAL.coral})[1+(i%4)],Enum.Material.SmoothPlastic)
			cyl(g,"GFlowerStem",0.12,0.7,c[1]+math.cos(a)*2.6,0.35,c[2]+math.sin(a)*2.6,C(46,160,80),Enum.Material.Grass,{roll=0})
		end
		ball(g,"GFlowerCore",1.0,c[1],0.85,c[2],PAL.sunny,Enum.Material.SmoothPlastic)
	end
	for _,d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n0 += 1; d.CanCollide=(d.Name=="GMascotBase" or d.Name=="GMascotTrim"); d.CanQuery=false end end
	print(string.format("DEEP-G soap detail parts=%d", n0))
end)()

-- ===== DEEP-H detail loops x3 (shared plaza; start plot untouched) =====
;(function()
	if true then return end -- hub-compact: DEEP-H plaza clutter OFF
 local world=WS:FindFirstChild("SoapWorld") or WS
 local g=Instance.new("Model"); g.Name="DeepHPlaza"; g.Parent=world
 -- H1 bubble fountain west plaza: tiered basins, falling bubble streams
 do local x,z=-24,56
  cyl(g,"HFountBase",5.2,1.6,x,0.8,z,PAL.sky,Enum.Material.Marble,{roll=0})
  cyl(g,"HFountBasin",4.4,1.1,x,1.9,z,PAL.teal,Enum.Material.Marble,{roll=0})
  cyl(g,"HFountWater",3.9,0.5,x,2.55,z,C(170,235,255),Enum.Material.Glass,{roll=0,transparency=0.25})
  cyl(g,"HFountStem",0.9,5.5,x,5.2,z,PAL.purple,Enum.Material.Marble,{roll=0})
  cyl(g,"HFountTop",2.6,0.9,x,8.2,z,PAL.pink,Enum.Material.Marble,{roll=0})
  ball(g,"HFountOrb",2.3,x,10.1,z,C(215,248,255),Enum.Material.Glass,{transparency=0.3})
  ball(g,"HFountCore",1.2,x,10.1,z,PAL.sunny,Enum.Material.Neon)
  for i=0,11 do local a=i/12*6.283
   ball(g,"HFountBubble",0.85+(i%3)*0.3,x+math.cos(a)*3.6,3.4+(i%4)*1.15,z+math.sin(a)*3.6,C(225,250,255),Enum.Material.Glass,{transparency=0.35})
   ellip(g,"HFountPetal",1.3,0.5,1.3,x+math.cos(a)*5.6,0.7,z+math.sin(a)*5.6,({PAL.pink,PAL.sunny,PAL.purple,PAL.coral})[1+i%4],Enum.Material.SmoothPlastic) end
 end
 -- H2 soap-bar market cart east plaza: striped canopy, stacked bars, jars, wheels
 do local x,z=24,56
  box(g,"HCartBody",11,3.4,6,x,3.2,z,PAL.wood,Enum.Material.WoodPlanks)
  box(g,"HCartCounter",11.8,0.6,6.8,x,5.15,z,PAL.darkwood,Enum.Material.Wood)
  for _,s in ipairs({{-1,-1},{1,-1},{-1,1},{1,1}}) do
   cyl(g,"HCartPost",0.35,7.5,x+s[1]*5.2,8.6,z+s[2]*3.1,PAL.darkwood,Enum.Material.Wood,{roll=0})
   local w=cyl(g,"HCartWheel",1.7,0.7,x+s[1]*4.4,1.7,z+s[2]*3.3,PAL.dark,Enum.Material.Rubber,{pitch=90,roll=0})
   cyl(g,"HCartHub",0.65,0.85,x+s[1]*4.4,1.7,z+s[2]*3.3,PAL.sunny,Enum.Material.Metal,{pitch=90,roll=0}) end
  for i=0,8 do box(g,"HCartCanopy",1.55,0.35,8.6,x-6.2+i*1.55,12.6,z,i%2==0 and PAL.pink or PAL.white,Enum.Material.Fabric,{roll=7}) end
  for i=0,8 do ball(g,"HCartScallop",1.45,x-6.2+i*1.55,11.9,z+4.25,i%2==0 and PAL.pink or PAL.white,Enum.Material.Fabric) end
  local barCols={PAL.soapA,PAL.soapB,PAL.soapC,PAL.soapD,PAL.pink,PAL.mint}
  for r=0,2 do for i=0,4 do
   box(g,"HCartSoap",2.3,0.95,1.55,x-4.4+i*2.2,6.0+r*1.0,z+1.7,barCols[1+(i+r)%6],Enum.Material.SmoothPlastic,{yaw=(i+r)%2*10-5})
   box(g,"HCartSoapBand",0.65,1.0,1.6,x-4.4+i*2.2,6.0+r*1.0,z+1.7,PAL.white,Enum.Material.Fabric,{yaw=(i+r)%2*10-5}) end end
  for i=0,4 do
   cyl(g,"HCartJar",0.85,2.3,x-4.4+i*2.2,6.6,z-1.9,C(215,248,255),Enum.Material.Glass,{roll=0,transparency=0.3})
   ball(g,"HCartJarBub",1.15,x-4.4+i*2.2,6.9,z-1.9,barCols[1+i%6],Enum.Material.SmoothPlastic)
   cyl(g,"HCartJarLid",0.95,0.45,x-4.4+i*2.2,7.95,z-1.9,PAL.sunny,Enum.Material.Metal,{roll=0}) end
  sign(g,"FRESH SOAP!",9,2.0,x,10.2,z+3.6,PAL.purple,PAL.white,0)
 end
 -- H3 scent-garden arch + lavender rows south plaza (approach sides)
 do
  for _,s in ipairs({-1,1}) do
   box(g,"HArchPost",1.6,13,1.6,s*13,6.5,82,PAL.teal,Enum.Material.Wood)
   ball(g,"HArchBall",2.0,s*13,13.8,82,PAL.sunny,Enum.Material.Neon) end
  for i=0,12 do local t=i/12; local x=-13+t*26; local y=13.2+math.sin(t*3.14159)*3.4
   ball(g,"HArchBubble",1.5+(i%3)*0.45,x,y,82,C(225,250,255),Enum.Material.Glass,{transparency=0.3})
   ball(g,"HArchDot",0.8,x,y,80.7,({PAL.coral,PAL.orange,PAL.sunny,PAL.mint,PAL.sky,PAL.purple})[1+i%6],Enum.Material.Neon) end
  sign(g,"SOAP PLAZA",10,2.2,0,15.4,82,PAL.coral,PAL.white,0)
  for i=0,7 do for _,s in ipairs({-1,1}) do local x=s*(17+(i%2)*3.4); local z=88-i*4.6
   cyl(g,"HLavStem",0.16,2.6,x,1.3,z,C(46,160,80),Enum.Material.Grass,{roll=0})
   ellip(g,"HLavHead",1.05,2.3,1.05,x,3.6,z,PAL.purple,Enum.Material.Grass)
   ball(g,"HLavTip",0.7,x,4.9,z,PAL.pink,Enum.Material.SmoothPlastic) end end
 end
 local n=0; for _,d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n+=1; d.CanCollide=false; d.CanQuery=false; d.CastShadow=false end end
 print(string.format("DEEP-H soap detail parts=%d",n))
end)()

-- ===== DEEP-I detail loops x3 (plaza edges; start plot untouched) =====
;(function()
 local world=WS:FindFirstChild("SoapWorld") or WS
 local g=Instance.new("Model"); g.Name="DeepIPlaza"; g.Parent=world
 -- BLOCKER: no fall rescue -- off-plot fall = stuck (spawn plaza 0,86)
 task.spawn(function() while true do task.wait(1)
  for _,pl in ipairs(game:GetService("Players"):GetPlayers()) do
   local char=pl.Character; local hrp=char and char:FindFirstChild("HumanoidRootPart")
   if hrp and hrp.Position.Y<-25 then hrp.CFrame=CFrame.new(0,6,86) end end end end)
 if true then return end -- hub-compact: DeepI stalls/truck/lamps OFF (fall rescue above kept)
 -- I1 delivery truck west plaza: cab, box body, soap mural bars, wheels, ramp
 -- Jan 1 verified: decoration only -- no seat/prompt/drive on this truck
 -- (only prompts in file: Sell counter + station Buy pads).
 do local x,z=-34,68 -- loop2: in plaza frame
  box(g,"ITruckBox",10,9,17,x,7.2,z,PAL.white,Enum.Material.SmoothPlastic)
  box(g,"ITruckStripe",10.3,2.2,17.3,x,4.6,z,PAL.teal,Enum.Material.SmoothPlastic)
  for i=0,3 do box(g,"ITruckBar",0.5,3.4,2.3,x+5.15,8.6,z-6+i*4,({PAL.pink,PAL.sunny,PAL.mint,PAL.sky})[i+1],Enum.Material.SmoothPlastic)
   ball(g,"ITruckBub",1.5,x+5.3,11.0,z-6+i*4,C(225,250,255),Enum.Material.Glass,{transparency=0.3}) end
  box(g,"ITruckCab",9,6.4,6.5,x,5.0,z+12,PAL.coral,Enum.Material.Metal)
  box(g,"ITruckGlass",8.2,2.8,0.5,x,6.6,z+15.4,C(150,225,250),Enum.Material.Glass,{transparency=0.2})
  box(g,"ITruckGrille",7.6,1.8,0.5,x,3.4,z+15.4,PAL.dark,Enum.Material.Metal)
  for _,s in ipairs({-1,1}) do
   ball(g,"ITruckLight",1.5,x+s*3.4,4.9,z+15.5,PAL.sunny,Enum.Material.Neon)
   box(g,"ITruckMirror",0.5,1.8,1.2,x+s*5.0,6.8,z+14.6,PAL.dark,Enum.Material.Metal)
   for _,wz in ipairs({z+11.5,z-5.5}) do
    cyl(g,"ITruckWheel",2.5,1.4,x+s*4.9,2.5,wz,PAL.dark,Enum.Material.Rubber,{pitch=90,roll=0})
    cyl(g,"ITruckHub",1.25,1.55,x+s*4.9,2.5,wz,PAL.sunny,Enum.Material.Metal,{pitch=90,roll=0}) end end
  box(g,"ITruckRamp",8.5,0.5,7,x,1.6,z-12,PAL.darkwood,Enum.Material.WoodPlanks,{pitch=-16})
  for i=0,2 do box(g,"ITruckCrate",3.2,2.4,3.2,x-2.6+i*2.7,1.2,z-17.5,PAL.wood,Enum.Material.Wood,{yaw=i*12-10}) end
 end
 -- I2 scent-sample stalls east plaza: 3 mini stalls, jars, flower crowns
 do local cols={PAL.pink,PAL.mint,PAL.purple}
  for st=0,2 do local x,z=34,52+st*15 -- loop2; local col=cols[st+1]
   box(g,"IStallBody",8.5,3.2,5.5,x,2.8,z,PAL.wood,Enum.Material.WoodPlanks)
   box(g,"IStallTop",9.2,0.55,6.2,x,4.7,z,PAL.darkwood,Enum.Material.Wood)
   for _,s in ipairs({{-1,-1},{1,-1},{-1,1},{1,1}}) do
    cyl(g,"IStallPost",0.32,6.8,x+s[1]*4.1,8.0,z+s[2]*2.7,PAL.darkwood,Enum.Material.Wood,{roll=0}) end
   for i=0,5 do box(g,"IStallAwning",1.65,0.32,7.4,x-4.1+i*1.65,11.6,z,i%2==0 and col or PAL.white,Enum.Material.Fabric,{roll=7})
    ball(g,"IStallScallop",1.35,x-4.1+i*1.65,10.95,z+3.65,i%2==0 and col or PAL.white,Enum.Material.Fabric) end
   for i=0,3 do
    cyl(g,"IStallJar",0.8,2.1,x-3.1+i*2.05,6.05,z+1.2,C(215,248,255),Enum.Material.Glass,{roll=0,transparency=0.3})
    ball(g,"IStallJarBub",1.05,x-3.1+i*2.05,6.3,z+1.2,cols[1+(i+st)%3],Enum.Material.SmoothPlastic)
    box(g,"IStallBar",1.9,0.8,1.3,x-3.1+i*2.05,5.4,z-1.5,cols[1+(i+st+1)%3],Enum.Material.SmoothPlastic,{yaw=(i%2)*12-6}) end
   for i=0,7 do local a=i/8*6.283
    ball(g,"IStallFlower",0.85,x+math.cos(a)*2.6,12.9+math.sin(a)*0.5,z+math.sin(a)*2.6,cols[1+i%3],Enum.Material.SmoothPlastic) end
  end
 end
 -- I3 bubble lamp rows flanking plaza approach (sides only, path clear)
 do for i=0,4 do for _,s in ipairs({-1,1}) do local x,z=s*15.5,96-i*7
   cyl(g,"ILampPost",0.4,8.5,x,4.25,z,PAL.teal,Enum.Material.Metal,{roll=0})
   ball(g,"ILampOrb",2.0,x,9.6,z,C(225,250,255),Enum.Material.Glass,{transparency=0.28})
   ball(g,"ILampCore",1.25,x,9.6,z,({PAL.pink,PAL.sunny,PAL.mint,PAL.sky,PAL.purple})[i+1],Enum.Material.Neon)
   cyl(g,"ILampBase",1.5,0.9,x,0.45,z,PAL.coral,Enum.Material.Concrete,{roll=0})
   ball(g,"ILampMini",0.95,x+s*1.5,7.6,z+0.8,C(225,250,255),Enum.Material.Glass,{transparency=0.35}) end end
 end
 local n=0; for _,d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n+=1; d.CanCollide=false; d.CanQuery=false; d.CastShadow=false end end
 print(string.format("DEEP-I soap detail parts=%d",n))
end)()


-- ============================================================
-- FACADE DETAIL PASS (Bobby: buildings read 2000s-Roblox plain
-- blocks next to the UI). Dresses large wall slabs in place:
-- cornice + sign band, base skirting, framed windows with
-- mullions and reflective glass, striped awning, corner trim.
-- Detail-LOOKING, perf-aware: capped walls, thin non-collide/
-- non-query/no-shadow parts, colours varied per building.
-- ============================================================
;(function() -- own registers: main chunk is at the local limit
	local WS = game:GetService("Workspace")
	local ACCENTS = { Color3.fromRGB(255,110,199), Color3.fromRGB(64,196,255), Color3.fromRGB(255,201,40), Color3.fromRGB(72,230,160) }
	local GLASS = Color3.fromRGB(150, 205, 235)
	local CREAM = Color3.fromRGB(246, 240, 226)
	local DARK = Color3.fromRGB(52, 56, 68)
	local folder = Instance.new("Folder"); folder.Name = "FacadeDetail"; folder.Parent = WS
	local dressed, added = 0, 0
	local function trim(wall, sx, sy, sz, ox, oy, oz, col, mat, pitch)
		local p = Instance.new("Part"); p.Name = "FacadeTrim"
		p.Size = Vector3.new(sx, sy, sz); p.Color, p.Material = NATURALIZE(p.Name, col, mat or Enum.Material.SmoothPlastic)
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false
		p.CanTouch = false; p.CastShadow = false
		local cf = wall.CFrame * CFrame.new(ox, oy, oz)
		if pitch then cf = cf * CFrame.Angles(math.rad(pitch), 0, 0) end
		p.CFrame = cf; p.Parent = folder; added += 1
		return p
	end
	local walls = {}
	for _, d in ipairs(WS:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 0.1 then
			local s, n = d.Size, string.lower(d.Name)
			local wallLike = s.X >= 11 and s.Y >= 6.5 and s.Z <= 3.2
			local named = (n:find("building") or n:find("block") or n:find("cabinbody")
				or n:find("shopfront") or n:find("shopback") or n:find("shopsiding")
				or n:find("hutwall") or n:find("cabinwall")) and s.X >= 8
			local skip = n:find("glass") or n:find("window") or n:find("door")
				or n:find("sign") or n:find("roof") or n:find("floor")
				or n:find("ground") or n:find("road") or n:find("facade")
			if (wallLike or named) and not skip and s.Y >= 5.5 then
				walls[#walls + 1] = d
			end
		end
	end
	-- biggest facades first, cap for perf
	table.sort(walls, function(a, b) return a.Size.X * a.Size.Y > b.Size.X * b.Size.Y end)
	for _, wall in ipairs(walls) do
		if dressed >= 36 then break end
		dressed += 1
		local s = wall.Size
		local seed = math.floor(wall.Position.X * 3 + wall.Position.Z * 7 + s.X)
		local accent = ACCENTS[(math.abs(seed) % #ACCENTS) + 1]
		local frameCol = (seed % 2 == 0) and CREAM or DARK
		local front = s.Z / 2 + 0.14
		-- cornice + sign band + skirting (front and back)
		for _, side in ipairs({ 1, -1 }) do
			trim(wall, s.X + 0.8, 0.7, 0.5, 0, s.Y / 2 - 0.2, side * front, frameCol, Enum.Material.Wood)
			trim(wall, s.X * 0.72, 1.1, 0.3, 0, s.Y / 2 - 1.5, side * front, accent)
			trim(wall, s.X + 0.4, 1.0, 0.4, 0, -s.Y / 2 + 0.5, side * front, DARK, Enum.Material.Concrete)
			-- corner pilasters
			trim(wall, 0.8, s.Y, 0.45, -s.X / 2 + 0.4, 0, side * front, frameCol, Enum.Material.Wood)
			trim(wall, 0.8, s.Y, 0.45, s.X / 2 - 0.4, 0, side * front, frameCol, Enum.Material.Wood)
		end
		-- framed windows with mullions, both faces
		local cols = math.clamp(math.floor(s.X / 10), 1, 3)
		local rows = math.clamp(math.floor(s.Y / 10), 1, 2)
		for _, side in ipairs({ 1, -1 }) do
			for cx = 1, cols do
				for ry = 1, rows do
					local ox = (cx - (cols + 1) / 2) * (s.X / (cols + 0.6))
					local oy = (ry - (rows + 1) / 2) * (s.Y / (rows + 0.9)) - 0.4
					trim(wall, 3.4, 4.2, 0.24, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 2.9, 3.7, 0.3, ox, oy, side * front, GLASS, Enum.Material.Glass)
					trim(wall, 0.22, 3.7, 0.36, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 2.9, 0.22, 0.36, ox, oy, side * front, frameCol, Enum.Material.Wood)
					trim(wall, 3.8, 0.35, 0.55, ox, oy - 2.25, side * front, frameCol, Enum.Material.Wood) -- sill
				end
			end
		end
		-- striped awning over the ground floor (front only)
		if s.Y >= 10 then
			local slats = 7
			for k = 0, slats - 1 do
				local ox = (k - (slats - 1) / 2) * (s.X * 0.8 / slats)
				trim(wall, s.X * 0.8 / slats + 0.06, 0.22, 3.4, ox, -s.Y / 2 + 5.6,
					front + 1.5, (k % 2 == 0) and accent or CREAM, Enum.Material.Fabric, -24)
			end
		end
	end
	print(string.format("[FacadeDetail] dressed %d facades, +%d trim parts", dressed, added))
end)()
