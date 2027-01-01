--[[
	Victory Effect for RIVALS
	Port of the "Victory Effect" module of NeoRaven B2.6.5 (https://github.com/Matr1ze/NeoRaven),
	which is licensed GPL-3.0; this port is released under the same licence.

	Needs the folder victory_effect/assets in the executor workspace.
	Chat: /victory help      Script: getgenv().VictoryEffect.Command("preview 23")
]]

local env = getgenv()
if env.VictoryEffect then
	pcall(env.VictoryEffect.Destroy)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local TextChatService = game:GetService("TextChatService")
local LocalizationService = game:GetService("LocalizationService")

local player = Players.LocalPlayer
local DIR = "victory_effect/"
local S = 2.8 -- studs per Minecraft block
local FAR = CFrame.new(0, -20000, 0)

local config = { mode = 23, trigger = "win", giant = true, enabled = true, lang = "auto", volume = 1 }
pcall(function()
	if isfile(DIR .. "config.json") then
		for k, v in HttpService:JSONDecode(readfile(DIR .. "config.json")) do
			if config[k] ~= nil and type(config[k]) == type(v) then
				config[k] = v
			end
		end
	end
end)

local function saveConfig()
	pcall(writefile, DIR .. "config.json", HttpService:JSONEncode(config))
end

----------------------------------------------------------------------------------------------- helpers

local sin, cos, exp, rad, pi = math.sin, math.cos, math.exp, math.rad, math.pi
local floor, ceil, min, max, abs, sqrt = math.floor, math.ceil, math.min, math.max, math.abs, math.sqrt
local V3 = Vector3.new

local function smooth(a, b, t)
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

local function hex(v)
	return Color3.fromRGB(bit32.rshift(v, 16) % 256, bit32.rshift(v, 8) % 256, v % 256)
end

local function mix(a, b, t)
	return a:Lerp(b, math.clamp(t, 0, 1))
end

local function flat(v)
	local f = V3(v.X, 0, v.Z)
	return f.Magnitude > 0.001 and f.Unit or V3(0, 0, -1)
end

local assetCache = {}
local function asset(name)
	local id = assetCache[name]
	if not id then
		id = getcustomasset(DIR .. "assets/" .. name)
		assetCache[name] = id
	end
	return id
end

local function camera()
	return workspace.CurrentCamera
end

----------------------------------------------------------------------------------------------- canvas
-- An immediate-mode drawing layer: a scene redraws everything each frame, the canvas reuses pooled
-- instances and only writes the properties that changed.

local Canvas = {}
Canvas.__index = Canvas

local function basePart(class, parent)
	local p = Instance.new(class)
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Massless, p.Material, p.CFrame = true, Enum.Material.Neon, FAR
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function Canvas.new()
	local folder = Instance.new("Folder")
	folder.Name = HttpService:GenerateGUID(false)
	folder.Parent = camera()
	return setmetatable({ folder = folder, pools = {}, used = {}, layers = {}, moved = {}, frames = {} }, Canvas)
end

function Canvas:layer(name, key, draw)
	local layer = self.layers[name]
	if not layer then
		layer = setmetatable({ folder = self.folder, pools = {}, used = {}, layers = {}, moved = {}, frames = {} }, Canvas)
		self.layers[name] = layer
	end
	layer.touched = true
	if layer.key ~= key then
		layer.key = key
		for k in layer.pools do
			layer.used[k] = 0
		end
		draw(layer)
		layer:finish()
	end
end

function Canvas:move(item, cframe)
	if item.at ~= cframe then
		item.at = cframe
		local n = #self.moved + 1
		self.moved[n], self.frames[n] = item.part, cframe
	end
end

function Canvas:begin()
	if self.folder.Parent ~= camera() then
		self.folder.Parent = camera()
	end
	for k in self.pools do
		self.used[k] = 0
	end
end

function Canvas:take(kind, make)
	local pool = self.pools[kind]
	if not pool then
		pool = {}
		self.pools[kind] = pool
		self.used[kind] = 0
	end
	local i = self.used[kind] + 1
	self.used[kind] = i
	local item = pool[i]
	if not item then
		item = make()
		item.cache = {}
		pool[i] = item
	end
	item.live = true
	return item
end

local function set(item, object, key, value)
	local slot = item.cache[object]
	if not slot then
		slot = {}
		item.cache[object] = slot
	end
	if slot[key] ~= value then
		slot[key] = value
		object[key] = value
	end
end

function Canvas:finish()
	for kind, pool in self.pools do
		for i = (self.used[kind] or 0) + 1, #pool do
			local item = pool[i]
			if item.live then
				item.live = false
				item.hide(self, item)
			end
		end
	end
	for _, layer in self.layers do
		if not layer.touched and layer.key ~= nil then
			layer.key = nil
			for k in layer.pools do
				layer.used[k] = 0
			end
			layer:finish()
		end
		layer.touched = false
	end
	if #self.moved > 0 then
		workspace:BulkMoveTo(self.moved, self.frames, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(self.moved)
		table.clear(self.frames)
	end
end

function Canvas:destroy()
	self.folder:Destroy()
	self.pools = {}
end

local function hidePart(canvas, item)
	canvas:move(item, FAR)
end

function Canvas:part(kind, class, shape)
	return self:take(kind, function()
		local p = basePart(class, self.folder)
		if shape then
			p.Shape = shape
		end
		return { part = p, hide = hidePart }
	end)
end

function Canvas:line(a, b, width, color, alpha)
	local d = b - a
	local length = d.Magnitude
	if alpha <= 0.01 or length < 0.001 then
		return
	end
	local item = self:part("line", "Part")
	local p = item.part
	local up = abs(d.Y) > length * 0.999 and V3(1, 0, 0) or V3(0, 1, 0)
	set(item, p, "Size", V3(width, width, length))
	self:move(item, CFrame.lookAt(a + d / 2, b, up))
	set(item, p, "Color", color)
	set(item, p, "Transparency", 1 - min(alpha, 1))
end

-- filled triangle out of two wedges
function Canvas:tri(a, b, c, color, alpha)
	if alpha <= 0.01 then
		return
	end
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local cross = ac:Cross(ab)
	if cross.Magnitude < 1e-5 then
		return
	end
	local right = cross.Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = abs(ab:Dot(up))
	local transparency = 1 - min(alpha, 1)
	for side = 1, 2 do
		local item = self:part("tri", "WedgePart")
		local p = item.part
		local other = side == 1 and ab or ac
		set(item, p, "Size", V3(0.001, height, abs(other:Dot(back))))
		self:move(item, side == 1 and CFrame.fromMatrix((a + b) / 2, right, up, back)
			or CFrame.fromMatrix((a + c) / 2, -right, up, -back))
		set(item, p, "Color", color)
		set(item, p, "Transparency", transparency)
	end
end

function Canvas:quad(a, b, c, d, color, alpha)
	self:tri(a, b, c, color, alpha)
	self:tri(a, c, d, color, alpha)
end

function Canvas:ball(position, radius, color, alpha)
	if alpha <= 0.01 or radius <= 0.01 then
		return
	end
	local item = self:part("ball", "Part", Enum.PartType.Ball)
	local p = item.part
	set(item, p, "Size", V3(1, 1, 1) * radius * 2)
	self:move(item, CFrame.new(position))
	set(item, p, "Color", color)
	set(item, p, "Transparency", 1 - min(alpha, 1))
end

-- flat horizontal disc
function Canvas:disc(position, radius, color, alpha)
	if alpha <= 0.01 or radius <= 0.01 then
		return
	end
	local item = self:part("disc", "Part", Enum.PartType.Cylinder)
	local p = item.part
	set(item, p, "Size", V3(0.04, radius * 2, radius * 2))
	self:move(item, CFrame.new(position) * CFrame.Angles(0, 0, pi / 2))
	set(item, p, "Color", color)
	set(item, p, "Transparency", 1 - min(alpha, 1))
end

-- camera facing picture; size is in studs
function Canvas:sprite(position, size, image, color, alpha)
	if alpha <= 0.01 or size <= 0.01 then
		return
	end
	local item = self:take("sprite", function()
		local p = basePart("Part", self.folder)
		p.Transparency, p.Size = 1, V3(0.05, 0.05, 0.05)
		local gui = Instance.new("BillboardGui")
		gui.LightInfluence, gui.Brightness = 0, 2
		gui.Parent = p
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency, label.Size = 1, UDim2.fromScale(1, 1)
		label.Parent = gui
		return { part = p, gui = gui, label = label, hide = function(_, it)
			set(it, it.gui, "Enabled", false)
		end }
	end)
	self:move(item, CFrame.new(position))
	set(item, item.gui, "Enabled", true)
	set(item, item.gui, "Size", UDim2.fromScale(size, size))
	set(item, item.label, "Image", asset(image))
	set(item, item.label, "ImageColor3", color)
	set(item, item.label, "ImageTransparency", 1 - min(alpha, 1))
end

function Canvas:glow(position, radius, color, alpha)
	self:sprite(position, radius * 2, "glow.png", color, alpha)
end

-- soft light shaft
function Canvas:beam(a, b, width0, width1, color, alpha0, alpha1)
	if max(alpha0, alpha1) <= 0.01 then
		return
	end
	local item = self:take("beam", function()
		local p = basePart("Part", self.folder)
		p.Transparency, p.Size, p.CFrame = 1, V3(0.05, 0.05, 0.05), CFrame.new()
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Parent, a1.Parent = p, p
		local beam = Instance.new("Beam")
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.FaceCamera, beam.LightEmission, beam.LightInfluence, beam.Segments = true, 1, 0, 1
		beam.Parent = p
		return { part = p, a0 = a0, a1 = a1, beam = beam, hide = function(_, it)
			set(it, it.beam, "Enabled", false)
		end }
	end)
	set(item, item.a0, "Position", a)
	set(item, item.a1, "Position", b)
	set(item, item.beam, "Enabled", true)
	set(item, item.beam, "Width0", width0)
	set(item, item.beam, "Width1", width1)
	set(item, item.beam, "Color", ColorSequence.new(color))
	local key = floor(alpha0 * 40) * 100 + floor(alpha1 * 40)
	if item.alphaKey ~= key then
		item.alphaKey = key
		item.beam.Transparency = NumberSequence.new(1 - min(alpha0, 1), 1 - min(alpha1, 1))
	end
end

----------------------------------------------------------------------------------- flat shapes from the mod

local CHEVRON = { { -.62, .76 }, { -.62, .44 }, { -.18, 0 }, { .18, 0 }, { .62, .44 }, { .62, .76 }, { 0, .16 } }
local CROWN = { { -.62, .76 }, { -.62, .44 }, { -.18, 0 }, { .13, 0 } }
local GEM = { { .05, .27 }, { .22, .1 }, { .48, .36 }, { .48, .69 } }
local FAN = { { 7, 1, 2 }, { 7, 2, 3 }, { 7, 3, 4 }, { 7, 4, 5 }, { 7, 5, 6 } }
local QUAD = { { 1, 2, 3 }, { 1, 3, 4 } }

-- the four chevron trophy mark as a glass or solid prism
local function trophyMark(canvas, cf, scale, faceColor, faceAlpha, lineColor, lineAlpha, width)
	for side = 0, 3 do
		local turned = cf * CFrame.Angles(0, 0, rad(90 * side)) * CFrame.new(0, .26 * scale, 0)
		local shapes = side == 0 and { { CROWN, QUAD }, { GEM, QUAD } } or { { CHEVRON, FAN } }
		for _, shape in shapes do
			local points, triangles = shape[1], shape[2]
			local front, back = {}, {}
			for i, p in points do
				front[i] = turned * V3(p[1] * scale, p[2] * scale, .09 * scale)
				back[i] = turned * V3(p[1] * scale, p[2] * scale, -.09 * scale)
			end
			for _, t in triangles do
				canvas:tri(front[t[1]], front[t[2]], front[t[3]], faceColor, faceAlpha)
			end
			for i = 1, #points do
				local n = i % #points + 1
				canvas:line(front[i], front[n], width, lineColor, lineAlpha)
				canvas:line(front[i], back[i], width, lineColor, lineAlpha * .6)
			end
		end
	end
end

------------------------------------------------------------------------------------------- world grade

local World = { saved = nil }

function World.open()
	if World.gui then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = HttpService:GenerateGUID(false), true, false, -50
	local function layer(image)
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency, label.Size, label.ImageTransparency = 1, UDim2.fromScale(1, 1), 1
		if image then
			label.Image = asset(image)
		end
		label.Parent = gui
		return label
	end
	World.vignette = layer("vignette.png")
	World.flash = layer("glow.png")
	gui.Parent = gethui and gethui() or game:GetService("CoreGui")
	World.gui = gui
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = HttpService:GenerateGUID(false)
	cc.Parent = camera()
	World.cc = cc
end

function World.grade(tint, saturation, contrast, brightness)
	local cc = World.cc
	if cc.Parent ~= camera() then
		cc.Parent = camera()
	end
	cc.TintColor, cc.Saturation, cc.Contrast, cc.Brightness = tint, saturation or 0, contrast or 0, brightness or 0
end

function World.overlay(color, alpha, flashColor, flashAlpha)
	World.vignette.ImageColor3 = color
	World.vignette.ImageTransparency = 1 - math.clamp(alpha, 0, 1)
	World.flash.ImageColor3 = flashColor or color
	World.flash.ImageTransparency = 1 - math.clamp(flashAlpha or 0, 0, 1)
end

local SKY_FACES = { "Bk", "Dn", "Ft", "Lf", "Rt", "Up" }

-- kind: "gold", "eclipse" or nil for the map's own sky
function World.sky(kind, yaw)
	local saved = World.saved
	if kind == nil then
		if not saved then
			return
		end
		World.saved = nil
		local sky = saved.sky
		if saved.made then
			sky:Destroy()
		else
			for key, value in saved.props do
				-- the game may have loaded another map's sky meanwhile; only undo our own values
				if saved.ours[key] ~= nil and sky[key] == saved.ours[key] then
					sky[key] = value
				end
			end
		end
		for atmosphere, density in saved.atmospheres do
			atmosphere.Density = density
		end
		return
	end
	if saved and saved.kind == kind and saved.yaw == yaw then
		return
	end
	if not saved then
		local sky = Lighting:FindFirstChildOfClass("Sky")
		saved = { sky = sky, made = sky == nil, props = {}, ours = {}, atmospheres = {} }
		if saved.made then
			saved.sky = Instance.new("Sky")
		end
		for _, face in SKY_FACES do
			saved.props["Skybox" .. face] = saved.sky["Skybox" .. face]
		end
		for _, key in { "SkyboxOrientation", "CelestialBodiesShown", "StarCount" } do
			saved.props[key] = saved.sky[key]
		end
		if saved.made then
			saved.sky.Parent = Lighting
		end
		for _, child in Lighting:GetChildren() do
			if child:IsA("Atmosphere") then
				saved.atmospheres[child] = child.Density
				child.Density = 0
			end
		end
		World.saved = saved
	end
	saved.kind, saved.yaw = kind, yaw
	local sky, ours = saved.sky, saved.ours
	local function put(key, value)
		sky[key] = value
		ours[key] = sky[key]
	end
	for _, face in SKY_FACES do
		put("Skybox" .. face, asset("sky_" .. kind .. "_" .. face .. ".png"))
	end
	put("SkyboxOrientation", V3(0, yaw or 0, 0))
	put("CelestialBodiesShown", false)
	put("StarCount", 0)
end

function World.close()
	World.sky(nil)
	if World.gui then
		World.gui:Destroy()
		World.cc:Destroy()
		World.gui, World.cc = nil, nil
	end
end

------------------------------------------------------------------------------------------------- music

local VOLUME = { victory = .65, victory_eclipse = .65, champions_intro = .65, champions_center = .65, champions_burst = .9 }
local tracks = {}

local function playSound(name)
	local sound = Instance.new("Sound")
	sound.Name = HttpService:GenerateGUID(false)
	sound.SoundId = asset(name .. ".ogg")
	sound.Volume = VOLUME[name] * config.volume
	sound.Parent = SoundService
	sound:Play()
	return sound
end

local function startTrack(name, duration)
	local track = { sound = playSound(name), name = name, start = os.clock(), duration = duration }
	track.sound.Volume = 0
	tracks[#tracks + 1] = track
	return track
end

local function stepTracks()
	local now = os.clock()
	for i = #tracks, 1, -1 do
		local track = tracks[i]
		local elapsed = now - track.start
		local gain = smooth(0, .65, elapsed) * (1 - smooth(track.duration - 1.1, track.duration, elapsed))
		local done = elapsed >= track.duration
		if track.fadeAt then
			local out = (now - track.fadeAt) / .65
			gain *= 1 - smooth(0, 1, out)
			done = done or out >= 1
		end
		if done then
			track.sound:Destroy()
			table.remove(tracks, i)
		else
			track.sound.Volume = VOLUME[track.name] * config.volume * gain
		end
	end
end

local function fadeTracks()
	for _, track in tracks do
		track.fadeAt = track.fadeAt or os.clock()
	end
end

----------------------------------------------------------------------------------------------- statues
-- A frozen copy of a character that we pose ourselves (works with Motor6D and AnimationConstraint rigs).

local function snapshot(character)
	local was = character.Archivable
	character.Archivable = true
	local copy = character:Clone()
	character.Archivable = was
	return copy
end

local function buildStatue(raw, scale)
	local model = raw:Clone()
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root then
		model:Destroy()
		return nil
	end
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("ParticleEmitter") or d:IsA("Trail")
			or d:IsA("Highlight") or d:IsA("BillboardGui") or d:IsA("Light") or d:IsA("Beam") then
			d:Destroy()
		elseif d:IsA("BasePart") and (d.Name:find("Hitbox") or d.Name == "FakeMass") then
			d:Destroy()
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.RequiresNeck, humanoid.BreakJointsOnDeath, humanoid.EvaluateStateMachine = false, false, false
	end
	if scale then
		model:ScaleTo(scale)
	end
	local joints, isBody = {}, { [root] = true }
	for _, d in model:GetDescendants() do
		if d:IsA("AnimationConstraint") and d.Attachment0 and d.Attachment1 then
			joints[#joints + 1] = { name = d.Name, parent = d.Attachment0.Parent, child = d.Attachment1.Parent,
				c0 = d.Attachment0.CFrame, c1 = d.Attachment1.CFrame }
		elseif d:IsA("Motor6D") and d.Part0 and d.Part1 then
			joints[#joints + 1] = { name = d.Name, parent = d.Part0, child = d.Part1, c0 = d.C0, c1 = d.C1 }
		end
	end
	-- parents first
	local ordered, grew = {}, true
	while grew do
		grew = false
		for _, j in joints do
			if not isBody[j.child] and isBody[j.parent] then
				isBody[j.child] = true
				ordered[#ordered + 1] = j
				grew = true
			end
		end
	end
	local extras, parts, lowest = {}, {}, root.Position.Y
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			parts[#parts + 1] = d
			if not isBody[d] then
				local best, distance
				for body in isBody do
					local m = (body.Position - d.Position).Magnitude
					if body ~= root and (not distance or m < distance) then
						best, distance = body, m
					end
				end
				extras[#extras + 1] = { part = d, parent = best or root, offset = (best or root).CFrame:ToObjectSpace(d.CFrame) }
			end
			lowest = min(lowest, d.Position.Y - d.Size.Y / 2)
		end
	end
	local upper = model:FindFirstChild("UpperTorso")
	if upper and upper.Transparency >= 1 then
		local headMesh = model:FindFirstChild("DefaultHeadMesh", true)
		for _, p in parts do
			if p ~= root and not (p.Name == "Head" and headMesh) then
				p.Transparency = 0
			end
		end
	end
	local height = root.Position.Y - lowest
	local neck = upper and (upper.Position.Y + upper.Size.Y / 2 - root.Position.Y) or height * .5
	for _, d in model:GetDescendants() do
		if d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("Constraint") then
			d:Destroy()
		end
	end
	local base = {}
	for _, p in parts do
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.LocalTransparencyModifier = 0
		p.CFrame = p.CFrame -- detach from physics before posing
		base[p] = p.Transparency
	end
	root.Transparency, base[root] = 1, 1
	local statue = { model = model, root = root, joints = ordered, extras = extras, parts = parts,
		base = base, height = height, neck = neck, alpha = 1, scale = scale or 1 }

	function statue:pose(rootCF, rotations)
		local cf = { [root] = rootCF }
		root.CFrame = rootCF
		for _, j in self.joints do
			local frame = cf[j.parent] * j.c0 * (rotations[j.name] or CFrame.identity) * j.c1:Inverse()
			cf[j.child] = frame
			j.child.CFrame = frame
		end
		for _, e in self.extras do
			local parent = cf[e.parent]
			if parent then
				e.part.CFrame = parent * e.offset
			end
		end
	end

	function statue:fade(alpha)
		alpha = math.clamp(alpha, 0, 1)
		if abs(alpha - self.alpha) < .01 then
			return
		end
		self.alpha = alpha
		for _, p in self.parts do
			p.Transparency = 1 - (1 - self.base[p]) * alpha
		end
	end

	return statue
end

local function angles(x, y, z)
	return CFrame.Angles(rad(x or 0), rad(y or 0), rad(z or 0))
end

local function highlightOf(statue)
	local h = Instance.new("Highlight")
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Adornee = statue.model
	h.Parent = statue.model
	return h
end

--------------------------------------------------------------------------------------------- lightning

local function flare(canvas, point, x, y, radius, alpha)
	canvas:glow(point(x, y), radius, hex(0xffcf70), alpha)
end

local function bolt(canvas, point, unit, random, x, y, ex, ey, width, power, steps, jitter)
	local dx, dy = (ex - x) / steps, (ey - y) / steps
	for i = steps - 1, 0, -1 do
		local nx, ny = ex - dx * i, ey - dy * i
		if i ~= 0 then
			nx += (random:NextNumber() * 2 - 1) * jitter
			ny += (random:NextNumber() * 2 - 1) * jitter
		end
		local w = width * (.24 + random:NextNumber()) * unit * 1.6
		local a, b = point(x, y), point(nx, ny)
		canvas:line(a, b, max(w, .03), hex(0xfff1b1), min(1, power * 1.4))
		canvas:line(a, b, max(w * 3.5, .1), hex(0xf59520), power * .22)
		x, y = nx, ny
	end
end

-- discharges inside the orb, in the unit disc
local function lightningBurst(canvas, point, unit, beats, crescendo, alpha)
	local accent = floor(beats * 2)
	for index = max(0, accent - 1), accent do
		if not (index < 12 and (index == 2 or index == 3 or index == 6 or index == 7)) then
			local age = beats * 2 - index
			local intensity = alpha * max(0, 1 - age / (.92 + crescendo * .48))
			if index % 2 == 1 then
				intensity *= .44 + .29 * crescendo
			end
			if intensity >= .02 then
				local random = Random.new(12345 + index * 7919 + floor(age * 3.8))
				local count = 4 + floor(crescendo * 5) + index % 3
				local rotation = index * 2.4 + floor(age * 12) / 12 * .37
				for i = 0, count - 1 do
					local a = rotation + (i + random:NextNumber() * .8) * pi * 2 / count
					local length = .72 + random:NextNumber() * .3
					local from = .14 + random:NextNumber() * (.37 - .28 * crescendo)
					local x, y = length * cos(a), length * sin(a)
					local width = (.0038 + .0017 * crescendo) * (.6 + random:NextNumber() * .8)
					local power = intensity * (1 - .18 * crescendo) * (.6 + random:NextNumber() * .52)
					bolt(canvas, point, unit, random, from * cos(a), from * sin(a), x, y, width, power, 6, .068)
					flare(canvas, point, x, y, .07 * unit, power * .34)
				end
			end
		end
	end
end

-- the strike from the sky; coordinates in blocks around the orb centre
local function lightningStrike(canvas, point, time, height, flash)
	local random = Random.new(floor(time * 26))
	local finish = max(1.1, 15 - 14 * (time - .91) / .1) - height
	bolt(canvas, point, S, random, 0, 24, 0, finish, .092, flash, 22, .32)
	for i = 0, 4 do
		local x = (i % 2 == 0 and 1 or -1) * (1 + random:NextNumber() * 3.7)
		local y = 6 - random:NextNumber() * 9
		bolt(canvas, point, S, random, 0, y, x * .67, y - 2.6, .03, flash, 6, .36)
		if time >= 1 then
			bolt(canvas, point, S, random, 0, finish, x * .56, finish + random:NextNumber() * 2, .033, flash, 4, .24)
		end
	end
	if time >= 1 then
		flare(canvas, point, 0, finish, 1.62 * S, flash)
		local spread = min(1, (time - 1) / .31)
		random = Random.new(31)
		for _ = 1, 16 do
			local x = (random:NextNumber() * 2 - 1) * spread * 2.5
			local y = finish - .7 + random:NextNumber() * spread * 1.35
			flare(canvas, point, x, y, (.24 + random:NextNumber() * .48) * S, flash * .36)
		end
	end
end

----------------------------------------------------------------------------------------- scene helpers

local function rootOf(character)
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function feet()
	local root = rootOf(player.Character)
	return root and root.Position - V3(0, 3, 0)
end

local function groundBelow(position, depth)
	local ignore = { camera() }
	for _, other in Players:GetPlayers() do
		ignore[#ignore + 1] = other.Character
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local hit = workspace:Raycast(position + V3(0, .5, 0), V3(0, -depth, 0), params)
	return hit and hit.Position
end

local function cameraPlane(center, toward)
	local look = camera().CFrame.Position - center
	look = look.Magnitude > .001 and look.Unit or V3(0, 0, 1)
	local base = CFrame.lookAt(center + look * toward, center + look * (toward + 1))
	-- base looks at the camera, so its right vector is the viewer's left
	return base * CFrame.Angles(0, pi, 0)
end

------------------------------------------------------------------------------------------ eclipse (act 2)

local ECLIPSE = 37

local function newEclipse(canvas, direction, origin, skin)
	local self = { start = os.clock() }
	local yaw = math.deg(math.atan2(direction.X, direction.Z))
	local tilt = rad(51)
	local giant
	if config.giant and skin then
		local ok, statue = pcall(buildStatue, skin, 60)
		if ok and statue then
			giant = statue
			for _, d in giant.model:GetDescendants() do
				if d:IsA("Shirt") or d:IsA("Pants") or d:IsA("ShirtGraphic") or d:IsA("Decal")
					or d:IsA("SurfaceAppearance") or d:IsA("BodyColors") then
					d:Destroy()
				end
			end
			for _, p in giant.parts do
				p.Color, p.Material = Color3.fromRGB(16, 6, 8), Enum.Material.Neon
				if p:IsA("MeshPart") then
					p.TextureID = ""
				end
				local mesh = p:FindFirstChildOfClass("SpecialMesh")
				if mesh then
					mesh.TextureId = ""
				end
				if p.Name == "DefaultHeadMesh" or (p.Name ~= "HumanoidRootPart" and giant.base[p] < 1) then
					giant.base[p] = 0
				end
			end
			giant:fade(0)
			giant.model.Parent = canvas.folder
		end
	end

	function self:finished()
		return os.clock() - self.start >= ECLIPSE
	end

	function self:draw()
		local time = os.clock() - self.start
		local alpha = 1 - smooth(ECLIPSE - 1.15, ECLIPSE, time)
		local beat = (time - .325) * 95 / 60
		local pulse = exp(-5 * (beat - floor(beat)))
		local sweep = smooth(0, .88, time) * alpha
		World.grade(mix(Color3.new(1, 1, 1), Color3.fromRGB(255, 88, 84), sweep), -.35 * sweep, .12 * sweep, .02 * pulse * sweep)
		local flash = (1 - smooth(.23, .72, time)) * alpha
		World.overlay(hex(0x590005), .55 * sweep, hex(0xff5660), .7 * flash)
		if time >= .23 and alpha > .35 then
			World.sky("eclipse", yaw)
		else
			World.sky(nil)
		end
		-- the red wave runs out over the floor
		if time < 1.4 then
			local reach = 150 * smooth(0, 1.2, time)
			local fade = (1 - smooth(.6, 1.4, time))
			for i = 0, 47 do
				local a, b = i * pi / 24, (i + 1) * pi / 24
				canvas:line(origin + V3(cos(a) * reach, .3, sin(a) * reach), origin + V3(cos(b) * reach, .3, sin(b) * reach),
					.5, hex(0xff1829), fade)
			end
		end
		if giant and time > .95 then
			local lift = smooth(1, 2.55, time)
			local sway = sin(time * .72)
			local dome = direction * cos(tilt) + V3(0, sin(tilt), 0)
			local domeUp = V3(0, cos(tilt), 0) - direction * sin(tilt)
			local distance = 320 * (22 + 5 * (1 - lift)) / 22
			local neck = camera().CFrame.Position + dome * distance + domeUp * ((1.8 + lift * 1.65 + .38 * sway) * 320 / 22)
			local body = CFrame.fromMatrix(neck, dome:Cross(domeUp).Unit, domeUp, dome)
				* angles(-6 + 2 * cos(time * .81), 6 * sway, 0) * CFrame.new(0, -giant.neck, 0)
			local spread = 29 + 58 * lift + 8 * sin(time * .92)
			giant:pose(body, {
				LeftHip = angles(8 + 4 * sway, 0, -6),
				RightHip = angles(-11 + 3 * sway, 0, 10),
				LeftShoulder = angles(17 - 7 * sway, 0, -spread),
				RightShoulder = angles(23 + 6 * sway, 0, spread + 7),
				Neck = angles(-(29 - 17 * lift + 5 * sway), 9 * sin(time * .46), 0),
			})
			local shown = alpha * smooth(.95, 2.24, time)
			giant:fade(shown)
			local head = giant.model:FindFirstChild("Head")
			if head then
				local size = head.Size
				for side = -1, 1, 2 do
					local eye = head.CFrame * V3(side * size.X * .22, size.Y * .06, -size.Z * .56)
					canvas:glow(eye, size.X * .42, hex(0xff4319), shown * (.72 + .28 * pulse))
					canvas:ball(eye, size.X * .06, hex(0xffb65e), shown)
				end
			end
		end
	end

	function self:destroy()
		if giant then
			giant.model:Destroy()
		end
		World.sky(nil)
	end

	return self
end

----------------------------------------------------------------------------------------- Champions 2021

local function newScene2021(canvas, target)
	local self = { start = os.clock() }
	local origin = target.position
	local toMe = flat((feet() or camera().CFrame.Position) - origin)
	local startFeet = feet() or origin
	local face = CFrame.fromAxisAngle(V3(0, 1, 0), rad(50)) * toMe
	local statue = target.skin and buildStatue(target.skin)
	local highlight
	if statue then
		statue.model.Parent = canvas.folder
		highlight = highlightOf(statue)
	end
	startTrack("victory", 19)
	local entry, enteredAt, eclipse

	function self:finished()
		if eclipse then
			return eclipse:finished()
		end
		return entry == nil and os.clock() - self.start >= 19
	end

	local function checkEntry(time)
		if time < 1.65 or time >= 19 then
			return
		end
		if entry then
			if os.clock() - enteredAt >= .85 then
				fadeTracks()
				startTrack("victory_eclipse", ECLIPSE)
				if statue then
					statue.model:Destroy()
					statue = nil
				end
				eclipse = newEclipse(canvas, flat(camera().CFrame.LookVector), entry, target.mine)
			end
			return
		end
		local at = feet()
		if not at or (at - startFeet).Magnitude < .3 * S then
			return
		end
		local d = at - origin
		local horizontal = V3(d.X, 0, d.Z).Magnitude / S
		local dy = d.Y / S + 1.62 - (1.82 + 5.2)
		if horizontal <= 1.35 and horizontal * horizontal + dy * dy <= 5.7 * 5.7 then
			enteredAt, entry = os.clock(), at
		end
	end

	function self:draw()
		local time = os.clock() - self.start
		if not eclipse then
			checkEntry(time)
		end
		if eclipse then
			eclipse:draw()
			return
		end
		local fade = 1 - smooth(18.7, 19, time)
		local strike = smooth(.91, 1.01, time) * (1 - smooth(1.07, 1.39, time))
		local lift = smooth(.82, 1.52, time)
		local radius = 5.2 * (.72 + .28 * smooth(0, .35, time))
		local height = radius + 1.82 + .9 * (1 - smooth(0, .32, time))
		World.grade(Color3.new(1, 1, 1), -.15 * fade, .08 * fade, .25 * strike)
		World.overlay(hex(0x050208), .42 * smooth(0, .4, time) * fade, hex(0xfff1b1), .45 * strike)

		if statue then
			local base = CFrame.lookAt(origin, origin + face) * CFrame.new(0, statue.height - statue.height * .3, 0)
			local arms = 40 + 127 * lift
			statue:pose(base, {
				RightHip = angles(0), RightKnee = angles(-90),
				LeftHip = angles(90), LeftKnee = angles(-90),
				Waist = angles(-(23 - 26 * lift)),
				Neck = angles(-(18 - 47 * lift)),
				RightShoulder = angles(arms, 0, 14),
				LeftShoulder = angles(arms, 0, -14),
			})
			statue:fade(fade)
			highlight.FillColor = mix(hex(0x443643), hex(0xffdf96), .23 * lift + strike * .77)
			highlight.FillTransparency = 1 - (.55 - .25 * strike) * fade
			highlight.OutlineColor = hex(0xffde90)
			highlight.OutlineTransparency = 1 - (.13 + lift * .6) * fade
		end

		local center = origin + V3(0, height * S, 0)
		local r = radius * S
		local distance = (camera().CFrame.Position - center).Magnitude
		local visibility = smooth(.95, 1.12, distance / r) * smooth(0, .13, time) * fade
		if visibility > 0 then
			local beats = (time - 1.645) / (60 / 95)
			local phase = beats - floor(beats)
			local crescendo = smooth(3.8, 6.25, time)
			local pulse = beats < 0 and 0 or exp(-phase * 5)
			local power = .12 * strike + .18 * pulse + crescendo * (.18 + .09 * cos(phase * 4 * pi))
			canvas:ball(center, r, mix(hex(0x040307), hex(0xb88e32), power * .86), .9 * visibility)
			canvas:ball(center, r * 1.035, mix(hex(0x18141d), hex(0xb88e32), power * .36), .28 * visibility)
			-- a plane in front of the sphere, scaled to its apparent radius
			local toward = r * 1.06
			local projected = (distance - toward) * r / sqrt(max(distance * distance - r * r, 1))
			local plane = cameraPlane(center, toward)
			local function point(x, y)
				return plane * V3(x * projected, y * projected, 0)
			end
			if time > 1.24 then
				local reveal = smooth(1.24, 1.76, time)
				local spin = rad(time * 2.5)
				local alpha = visibility * reveal
				for i = 0, 15 do
					local a, b = i * pi / 8, (i + 1) * pi / 8
					local ra = .73 + .045 * sin(5 * a + time * .7)
					local rb = .73 + .045 * sin(5 * b + time * .7)
					local tip = a + .14 + .05 * cos(3 * a)
					local pa = point(ra * cos(a + spin), ra * sin(a + spin))
					local pb = point(rb * cos(b + spin), rb * sin(b + spin))
					local pt = point(.94 * cos(tip + spin), .94 * sin(tip + spin))
					local strength = alpha * (.55 + .22 * cos(3 * a + time))
					canvas:line(pa, pb, .09, hex(0xc4463c), strength)
					canvas:line(pa, pt, .09, hex(0xc4463c), strength)
					canvas:line(pt, pb, .09, hex(0xc4463c), strength)
					canvas:line(pa, point(.55 * cos(a + .21 + spin), .55 * sin(a + .21 + spin)), .06, hex(0x923030), alpha * .25)
				end
				if beats >= 0 then
					lightningBurst(canvas, point, projected, beats, crescendo, visibility)
				end
				local scale = (.201 + .047 * pulse + .046 * crescendo) * reveal * projected
				local mark = plane * CFrame.Angles(0, 0, rad(-10 + 6 * sin(time * 1.2)))
					* CFrame.Angles(0, rad((time - 1.78) * 57), 0)
				trophyMark(canvas, mark, scale, hex(0x261b0d), .91 * alpha, mix(hex(0xffad32), hex(0xffeda7), pulse), alpha, .07)
			end
		end
		if strike > 0 then
			local side = flat(camera().CFrame.Position - center)
			local frame = CFrame.lookAt(center, center - side)
			lightningStrike(canvas, function(x, y)
				return frame * V3(x * S, y * S, 0)
			end, time, height, strike)
		end
	end

	function self:destroy()
		if eclipse then
			eclipse:destroy()
		end
		if statue then
			statue.model:Destroy()
		end
	end

	return self
end

----------------------------------------------------------------------------------------- Champions 2023

local IMPACT, CUP_Y = 1.16, 3.78

local function newScene2023(canvas, target)
	local self = { start = os.clock() }
	local origin = target.position
	local startFeet = feet() or origin
	local toMe = flat((feet() or camera().CFrame.Position) - origin)
	local base = CFrame.lookAt(origin, origin - toMe) -- local +Z points at the winner
	local statue = target.skin and buildStatue(target.skin)
	local highlight
	if statue then
		statue.model.Parent = canvas.folder
		highlight = highlightOf(statue)
	end
	local duration, inside, transitionStart, transitionFrom, burstSound = 21, false, nil, 0, nil
	local music = startTrack("champions_intro", 21)

	-- the floor with its mark, and the four portrait screens
	local floorPart = basePart("Part", canvas.folder)
	floorPart.Transparency, floorPart.Size = 1, V3(1, .05, 1)
	local floorDecal = Instance.new("Decal")
	floorDecal.Face, floorDecal.Texture, floorDecal.Parent = Enum.NormalId.Top, asset("floor.png"), floorPart
	local portraits = {}
	local picture = "rbxthumb://type=AvatarHeadShot&id=" .. player.UserId .. "&w=420&h=420"
	for i = 1, 4 do
		local p = basePart("Part", canvas.folder)
		p.Transparency, p.Size = 1, V3(1, 1, .05)
		local labels = {}
		for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local gui = Instance.new("SurfaceGui")
			gui.Face, gui.LightInfluence, gui.Brightness = face, 0, 1.6
			gui.SizingMode, gui.CanvasSize = Enum.SurfaceGuiSizingMode.FixedSize, Vector2.new(420, 420)
			local label = Instance.new("ImageLabel")
			label.BackgroundTransparency, label.Size = 1, UDim2.fromScale(1, 1)
			label.Image, label.ImageColor3, label.ImageTransparency = picture, hex(0xffa027), 1
			label.Parent = gui
			gui.Parent = p
			labels[#labels + 1] = label
		end
		portraits[i] = { part = p, outer = labels[1], inner = labels[2] }
	end

	local function progress()
		if not transitionStart then
			return 0
		end
		local elapsed = os.clock() - transitionStart
		if inside then
			return min(1, transitionFrom + elapsed / .89)
		end
		return max(0, transitionFrom - elapsed / .64)
	end

	function self:finished()
		return os.clock() - self.start >= duration
	end

	local function updateEntry(time)
		local at = feet()
		if not at or time < IMPACT + .55 or time >= duration - .85 then
			return
		end
		local d = at - origin
		local distance = V3(d.X, 0, d.Z).Magnitude / S
		local height = abs(d.Y) / S
		if inside then
			if distance < 2.45 and height < 2.8 then
				return
			end
		elseif distance > 1.45 or height > 1.9 or (not transitionStart and (at - startFeet).Magnitude < .2 * S) then
			return
		end
		transitionFrom = progress()
		transitionStart = os.clock()
		inside = not inside
		if inside then
			duration = 43
		end
		music.fadeAt = os.clock()
		local remaining = duration - time
		music = startTrack(inside and "champions_center" or "champions_intro", min(remaining, inside and 14 or 21))
	end

	local function dome(canvas, time, gold, fade)
		local radius = 8.35 * (1 - exp(-8 * time)) * S
		local frame = base
		local sides, bands = 14, 5
		local function node(i, band)
			local a = (i + band * .5) * 2 * pi / sides
			local h = band * pi / (2 * bands) + .061 * sin(7 * a) * sin(band * pi / bands)
			return frame * (V3(cos(h) * cos(a), sin(h), cos(h) * sin(a)) * radius)
		end
		local dark, darkness = hex(0x060411), (.44 - .15 * gold) * fade
		local light, lines = hex(0xffdfb8), fade * .2
		for band = 0, bands - 1 do
			for i = 0, sides - 1 do
				local a, b, c, d = node(i, band), node(i + 1, band), node(i, band + 1), node(i + 1, band + 1)
				canvas:tri(a, b, c, dark, darkness)
				canvas:line(a, b, .07, light, lines)
				canvas:line(a, c, .07, light, lines)
				if band < bands - 1 then
					canvas:tri(b, d, c, dark, darkness)
					canvas:line(b, c, .07, light, lines)
				end
			end
		end
	end

	local function screens(age, fade, lights)
		local spread = smooth(.025, .51, age)
		if spread == 0 then
			for _, s in portraits do
				s.part.CFrame = FAR
			end
			return
		end
		local step = age < 1 and floor(age * 30) / 30 or floor(age * 10) / 10
		local shade = floor(fade * 20) / 20
		local frame = base * CFrame.new(0, (CUP_Y + .13 + 1.36 * spread) * S, 0) * CFrame.Angles(0, rad(6 * sin(age * .59)), 0)
		local wide = .26 + .74 * spread
		local function geometry(canvas, age, fade)
		local spread = max(smooth(.025, .51, age), .01)
		local wide = .26 + .74 * spread
		local flare_ = 1 - smooth(.27, .83, age)
		local frame = base * CFrame.new(0, (CUP_Y + .13 + 1.36 * spread) * S, 0) * CFrame.Angles(0, rad(6 * sin(age * .59)), 0)
		for i = 1, 4 do
			local turned = frame * CFrame.Angles(0, rad(90 * i), 0)
			local function point(x, y, depth)
				local r = 2.16 + .8 * y + depth
				return turned * (V3(r * sin(x * .65) * wide, (y - .5) * 1.72 * spread, r * cos(x * .65) * wide) * S)
			end
			local segments = 6
			for j = 0, segments - 1 do
				local a, b = 2 * j / segments - 1, 2 * (j + 1) / segments - 1
				canvas:quad(point(a, 0, 0), point(b, 0, 0), point(b, 1, 0), point(a, 1, 0),
					mix(hex(0x280b08), hex(0xff8114), .75 * flare_), fade)
				for edge = 0, 1 do
					canvas:line(point(a, edge, .02), point(b, edge, .02), .14, hex(0xffc055), min(1, .46 + flare_) * fade)
				end
			end
			for edge = -1, 1, 2 do
				canvas:line(point(edge, 0, .02), point(edge, 1, .02), .14, hex(0xffc055), min(1, .46 + flare_) * fade)
			end
			for j = -6, 6 do
				local x = j / 6.5
				local shine = (.5 + .5 * cos(6 * x - age * 3)) ^ 8
				canvas:line(point(x, 0, .019), point(x, 1, .019), .05, hex(0xff7e0e), (.12 + shine * .45 + flare_ * .31) * fade)
			end
		end
		end
		canvas:layer("screens", step .. "/" .. shade, function(layer)
			geometry(layer, step, shade)
		end)
		for i = 1, 4 do
			local turned = frame * CFrame.Angles(0, rad(90 * i), 0)
			local screen = portraits[i]
			local width, high = 1.5 * wide * S, 1.4 * spread * S
			local middle = (2.16 + .8 * .6 + .09) * wide * S
			screen.part.Size = V3(max(width, .05), max(high, .05), .05)
			screen.part.CFrame = turned * CFrame.new(0, (.6 - .5) * 1.72 * spread * S, middle) * CFrame.Angles(0, pi, 0)
			screen.outer.ImageTransparency = 1 - fade
			screen.inner.ImageTransparency = 1 - .77 * lights * fade
		end
		if lights > 0 then
			for gap = 0, 3 do
				local turned = frame * CFrame.Angles(0, rad(45 + 90 * gap), 0)
				local sweep = sin(age * 1.38 + gap * pi / 2)
				for lamp = -1, 1 do
					local x = lamp * 2.35 + 1.64 * sweep
					local z = 1.85 + .95 * cos(age * 1.12 + gap + lamp)
					local power = lights * fade * (.82 + .18 * sin(age * 4.7 + gap + lamp * .36))
					local from = turned * (V3(.21 * lamp, -.54, 3.08) * S)
					local floorY = origin.Y + .1
					local to = turned * (V3(x, -.54, z) * S)
					to = V3(to.X, floorY, to.Z)
					canvas:beam(from, to, .35, 1.4 * S, hex(0xffb64a), .42 * power, .06 * power)
					canvas:glow(from, .24 * S, hex(0xffed9c), power)
					canvas:disc(to, 1.1 * S, hex(0xffa638), .13 * power)
				end
			end
		end
	end

	local function cup(center, time, age, size, alpha, entry)
		local frame = CFrame.new(center) * angles(0, 0, 22 * sin(7 * time) * (1 - smooth(0, .43, age)) + 9)
			* angles(0, (90 * time + 510 * smooth(-.72, .12, age)) % 360, 0)
		local segments, unit = 14, size * S
		for side = -1, 1, 2 do
			local function ring(a)
				return frame * (V3(.36 * cos(a), side * .49, .36 * sin(a)) * unit)
			end
			local function waist(a)
				return frame * (V3(.068 * cos(a + side), 0, .068 * sin(a + side)) * unit)
			end
			for i = 0, segments - 1 do
				local a, b = i * 2 * pi / segments, (i + 1) * 2 * pi / segments
				local light = (.5 + .5 * cos(4 * a + 5 * time)) ^ 3
				canvas:quad(ring(a), waist(a), waist(b), ring(b), mix(hex(0x8c480c), hex(0xfffdb3), light), alpha * .9)
				canvas:line(ring(a), ring(b), .07 + .07 * entry, hex(0xffde61), alpha)
				if i % 3 == 0 then
					canvas:line(ring(a), waist(a), .05, hex(0xffde61), alpha)
				end
			end
		end
	end

	local function burst(center, age, flash)
		local plane = cameraPlane(center, .84 * S)
		local wave = 1 - exp(-9 * age)
		for i = 0, 71 do
			local a = i * 2.39996
			local dx, dy = cos(a), sin(a)
			local length = 3.45 + 1.95 * sin(41.73 * i)
			local distance = wave * length
			local spark = i % 3 ~= 0
			local tail = spark and max(0, distance - .23) or .1
			local alpha = spark and (1 - smooth(.14, 1.25, age)) or flash
			canvas:line(plane * (V3(dx * tail, dy * tail, 0) * S), plane * (V3(dx * distance, dy * distance, 0) * S),
				spark and .12 or .4, i % 7 == 0 and hex(0xad48ff) or hex(0xffba28), alpha)
		end
		if flash > 0 then
			canvas:glow(center, 2.1 * S, hex(0xff7805), .72 * flash)
			canvas:sprite(plane.Position, 2.33 * (.32 + wave * .47) * S, "mark.png", Color3.new(1, 1, 1), flash)
		end
	end

	function self:draw()
		local time = os.clock() - self.start
		updateEntry(time)
		local age = time - IMPACT
		if not burstSound and age >= -.265 and age < .2 then
			burstSound = playSound("champions_burst")
		end
		local fade = 1 - smooth(duration - .85, duration, time)
		local entry = progress()
		local vanish = smooth(0, .21, entry)
		local lights = smooth(.64, 1, entry)
		local lift = smooth(.02, .52, time)
		local flash = smooth(-.05, .03, age) * (1 - smooth(.07, .48, age))
		local gold = smooth(-.035, .07, age)

		local strength = smooth(.02, .73, entry) * fade
		World.grade(mix(Color3.new(1, 1, 1), Color3.fromRGB(213, 163, 131), strength), 0, .06 * strength, .12 * flash)
		local violet = (1 - gold) * (.38 + .55 * exp(-time * 5)) * fade
		if violet > .01 then
			World.overlay(hex(0x44036b), violet, hex(0xff6e12), flash * .3)
		else
			World.overlay(hex(0x200500), .42 * strength, hex(0xff6e12), flash * .3)
		end
		World.sky(entry > .38 and time < duration - .33 and "gold" or nil, 0)

		if entry < 1 then
			local shade = floor(fade * (1 - entry) * 20) / 20
			local warm = floor(gold * 4) / 4
			local grown = floor(min(time, .6) * 30) / 30
			canvas:layer("dome", grown .. "/" .. shade .. "/" .. warm, function(layer)
				dome(layer, grown, warm, shade)
			end)
		end
		if age > 0 then
			local growth = 1 - exp(-12 * age)
			local side = 2 * 1.24 * 4.05 * S * growth
			floorPart.Size = V3(max(side, .05), .05, max(side, .05))
			floorPart.CFrame = base * CFrame.new(0, .08, 0)
			floorDecal.Transparency = 1 - fade
			local ignition = 1 - smooth(.04, .36, age)
			canvas:disc(origin + V3(0, .12, 0), 4.05 * S * growth, hex(0xffd977), ignition * fade)
		else
			floorPart.CFrame = FAR
		end

		local floatY = lift * (.66 + .055 * sin(2.6 * time))
		if statue then
			local d = camera().CFrame.Position - origin
			local visibility = smooth(.43, 1.02, V3(d.X, 0, d.Z).Magnitude / S)
			local shown = fade * visibility * (1 - vanish)
			local facing = CFrame.fromAxisAngle(V3(0, 1, 0), rad(28)) * toMe
			local angle = 49 * lift
			statue:pose(CFrame.lookAt(origin, origin + facing) * CFrame.new(0, statue.height + floatY * S, 0), {
				Neck = angles(42 * lift),
				RightShoulder = angles(175 * lift, 0, 9 * lift),
				LeftShoulder = angles(-16 * lift, 0, -26 * lift),
				RightHip = angles(-8 * lift), RightKnee = angles(-13 * lift),
				LeftHip = angles(angle), LeftKnee = angles(-25 * lift - angle * .5),
			})
			statue:fade(shown)
			highlight.FillColor = mix(hex(0xe4ceff), hex(0xf87311), gold)
			highlight.FillTransparency = 1 - (.35 + .35 * flash) * shown
			highlight.OutlineColor = hex(0xffde90)
			highlight.OutlineTransparency = 1 - min(1, .39 + .3 * flash) * shown
		end

		local center = origin + V3(0, CUP_Y * S, 0)
		if age > 0 then
			screens(age, fade, lights)
		else
			for _, s in portraits do
				s.part.CFrame = FAR
			end
		end
		local reveal = smooth(.07, .35, time)
		local size = reveal * (.69 + .31 * smooth(-.31, 0, age) + .28 * smooth(.09, .48, age))
		if size > 0 then
			if vanish < 1 then
				local tint = mix(hex(0xb740ff), hex(0xffad36), gold)
				local alpha = fade * reveal * (1 - vanish)
				for i = 0, 11 do
					local a = i * pi / 6 + .27 * time
					local reach = (1.5 + .34 * sin(i * 41 + time)) * S
					canvas:beam(center + V3(0, .12 * S, 0), origin + V3(cos(a) * reach, .15, sin(a) * reach),
						.15, 1.1 * S, tint, (.34 + .12 * sin(17 * i + 3 * time)) * alpha, .02 * alpha)
				end
			end
			if age < 0 or age > .09 then
				local rebuild = age < 0 and 1 or smooth(.09, .39, age)
				cup(center, time, age, size * rebuild, fade * reveal, vanish)
			end
		end
		if age > .5 then
			local grow = smooth(.5, .89, age)
			local at = origin + V3(0, (CUP_Y + 3.5 + 2.22 * grow + .07 * sin(time * 2)) * S - CUP_Y * S * .0, 0)
			local mark = CFrame.new(at) * CFrame.Angles(0, math.atan2(toMe.X, toMe.Z) + rad(36 * (age - .9)), 0)
			local alpha = fade * grow * (.39 + .61 * (1 - smooth(.9, 1.2, age)))
			trophyMark(canvas, mark, 1.17 * grow * S, hex(0xffda72), alpha * .2, hex(0xffeda7), min(1, alpha * 1.6), .16)
		end
		local bloom = fade * (1 - .77 * vanish)
		canvas:glow(center, 1.56 * size * S, hex(0xffa211), (.19 + .22 * gold + .26 * flash) * bloom)
		canvas:glow(center, .55 * size * S, hex(0xffdc66), (.37 + .12 * sin(time * 3)) * bloom)
		if age >= 0 and age < 1.32 then
			burst(center, age, flash)
		end
	end

	function self:destroy()
		if burstSound then
			burstSound:Destroy()
		end
		if statue then
			statue.model:Destroy()
		end
		floorPart:Destroy()
		for _, s in portraits do
			s.part:Destroy()
		end
	end

	return self
end

----------------------------------------------------------------------------------------------- playback

local scene, canvas
local STEP = "VictoryEffect_" .. HttpService:GenerateGUID(false)
local lastError
local drawTime = 0

local function stop()
	if not scene then
		return
	end
	local old = scene
	scene = nil
	pcall(old.destroy, old)
	canvas:destroy()
	canvas = nil
	World.close()
	fadeTracks()
end

local function frame()
	stepTracks()
	local current = scene
	if not current then
		return
	end
	if current:finished() then
		stop()
		return
	end
	local t0 = os.clock()
	canvas:begin()
	local ok, err = pcall(current.draw, current)
	if not ok then
		lastError = err
		warn("[VictoryEffect] " .. tostring(err))
		stop()
		return
	end
	canvas:finish()
	drawTime = drawTime * .9 + (os.clock() - t0) * .1
end

-- target = { position = feet of the victim, skin = character snapshot, mine = own snapshot, name = string }
local function start(target, mode)
	stop()
	local myCharacter = player.Character
	if myCharacter then
		local ok, copy = pcall(snapshot, myCharacter)
		target.mine = ok and copy or nil
	end
	canvas = Canvas.new()
	local ok, result = pcall(function()
		World.open()
		return ((mode or config.mode) == 21 and newScene2021 or newScene2023)(canvas, target)
	end)
	if not ok then
		lastError = result
		warn("[VictoryEffect] " .. tostring(result))
		canvas:destroy()
		canvas = nil
		World.close()
		fadeTracks()
		return false
	end
	scene = result
	return true
end

RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 10, frame)

---------------------------------------------------------------------------------------------- messages

local TEXT = {
	en = {
		kill = "You eliminated %s", win = "Victory! Final elimination: %s", mode = "Mode: Champions %s",
		trigger = "Trigger: %s", kills = "every elimination", wins = "only the final elimination of a victory",
		deaths = "any enemy death", wipes = "the enemy team wiped (every round)",
		death = "Enemy down: %s", wipe = "Enemy team wiped: %s",
		on = "Enabled", off = "Disabled", preview = "Preview: Champions %s", stopped = "Effect stopped",
		giant = "Giant player: %s", volume = "Volume: %d%%", noCharacter = "You need a living character to preview",
		failed = "Could not start the effect: %s",
		help = "/victory 21|23 · preview [21|23] · kill · win · death · wipe · on · off · stop · giant on|off · volume 0-100 · lang en|zh|auto",
	},
	zh = {
		kill = "你擊殺了 %s", win = "勝利！最後一殺：%s", mode = "模式：%s 冠軍",
		trigger = "觸發方式：%s", kills = "每次擊殺", wins = "僅勝利最後一殺",
		deaths = "任一敵人死亡", wipes = "敵隊全滅（每回合）",
		death = "敵人倒下：%s", wipe = "敵隊全滅：%s",
		on = "已啟用", off = "已停用", preview = "預覽：%s 冠軍", stopped = "已停止特效",
		giant = "巨人玩家：%s", volume = "音量：%d%%", noCharacter = "需要角色活著才能預覽",
		failed = "特效啟動失敗：%s",
		help = "/victory 21|23 · 預覽 [21|23] · 擊殺 · 勝利 · 有人死 · 全滅 · 開 · 關 · 停 · 巨人 開|關 · 音量 0-100 · lang en|zh|auto",
	},
}

local function language()
	if config.lang == "en" or config.lang == "zh" then
		return config.lang
	end
	return LocalizationService.RobloxLocaleId:sub(1, 2) == "zh" and "zh" or "en"
end

local function say(key, ...)
	local text = "[Victory Effect] " .. string.format(TEXT[language()][key], ...)
	local ok = pcall(function()
		local channels = TextChatService:FindFirstChild("TextChannels")
		local channel = channels and (channels:FindFirstChild("RBXSystem") or channels:FindFirstChild("RBXGeneral"))
		channel:DisplaySystemMessage(text) -- local only, nobody else sees it
	end)
	if not ok then
		print(text)
	end
	return text
end

------------------------------------------------------------------------------------------------- events

local connections = {}
local seen = {} -- player -> { position, ground, at, character, since, skin }
local finisher, wonAt, startedFor, lastKillStart = nil, nil, nil, 0
local log = {}

local function note(text)
	log[#log + 1] = string.format("%.2f %s", os.clock(), text)
	if #log > 60 then
		table.remove(log, 1)
	end
end

local recentDead = setmetatable({}, { __mode = "k" }) -- dueler -> when it was eliminated
local duelController
local function currentDuel()
	if duelController == nil then
		local ok, result = pcall(function()
			return require(player.PlayerScripts.Controllers.DuelController)
		end)
		duelController = ok and result or nil
	end
	return duelController and duelController.CurrentObject
end

local enums
local function decode(value)
	if type(value) ~= "string" or #value > 4 then
		return value
	end
	if enums == nil then
		enums = require(ReplicatedStorage.Modules.EnumLibrary)
	end
	local ok, name = pcall(enums.FromEnum, enums, value)
	return ok and name or value
end

local function targetFor(victim)
	local info = seen[victim]
	local character = victim.Character
	local root = rootOf(character)
	local position = info and info.position or (root and root.Position - V3(0, 3, 0))
	if not position then
		return nil
	end
	-- a victim in mid air or in the void: use the floor below, else the last floor they stood on
	local ground = groundBelow(position + V3(0, 1, 0), 400)
	if ground and position.Y - ground.Y <= 11 then
		position = ground
	elseif info and info.ground then
		position = info.ground
	elseif ground then
		position = ground
	end
	local skin = info and info.skin
	if not skin and character then
		local ok, copy = pcall(snapshot, character)
		skin = ok and copy or nil
	end
	return { position = position, skin = skin, name = victim.DisplayName }
end

-- an automatic effect remembers its duel; roundOnly ones also close when the round ends
local function startInDuel(target, duel, roundOnly)
	start(target)
	if scene then
		scene.duel, scene.roundOnly = duel, roundOnly
	end
end

local function leftDuel()
	if scene and scene.duel and duelController and duelController:GetDuel(player) ~= scene.duel then
		note("stopped: left the duel")
		stop()
	end
end

local function considerStart(maxAge, duel)
	if not finisher or not wonAt or startedFor == duel then
		return
	end
	if os.clock() - finisher.at > maxAge then
		return
	end
	local target = finisher.target
	finisher, wonAt, startedFor = nil, nil, duel
	say("win", target.name)
	startInDuel(target, duel, false)
end

local function startThrottled(key, target, duel)
	if os.clock() - lastKillStart >= 1 then
		lastKillStart = os.clock()
		say(key, target.name)
		startInDuel(target, duel, key ~= "wipe")
	end
end

local function enemyTeamWiped(duel)
	local team = duel.LocalDueler and duel.LocalDueler:Get("TeamID")
	for _, dueler in duel.Duelers do
		if dueler:Get("TeamID") ~= team then
			local at = recentDead[dueler]
			-- the fighter may not be marked dead yet when its elimination arrives
			if not (at and os.clock() - at < 1) and dueler:IsAlive() then
				return false
			end
		end
	end
	return true
end

-- "death" and "wipe" count enemies only, whoever eliminated them
local function onEnemyDown(duel, dueler)
	local team = duel.LocalDueler:Get("TeamID")
	if dueler:Get("TeamID") == team then
		return
	end
	recentDead[dueler] = os.clock()
	local target = targetFor(dueler.Player)
	if not target then
		return
	end
	if config.trigger == "death" then
		startThrottled("death", target, duel)
		return
	end
	task.delay(.15, function()
		if config.enabled and config.trigger == "wipe" and enemyTeamWiped(duel) then
			startThrottled("wipe", target, duel)
		end
	end)
end

local function onElimination(victim, eliminator, duel, dueler)
	local mine = eliminator == player or eliminator == player.UserId
	note("elimination " .. tostring(victim) .. " by " .. tostring(eliminator) .. (mine and " (me)" or ""))
	if config.trigger == "death" or config.trigger == "wipe" then
		onEnemyDown(duel, dueler)
		return
	end
	if not mine then
		finisher = nil
		return
	end
	if victim == player then
		return
	end
	local target = targetFor(victim)
	if not target then
		return
	end
	finisher = { target = target, at = os.clock() }
	if config.trigger == "kill" then
		startThrottled("kill", target, duel)
	end
end

local function onReplicate(...)
	if not config.enabled then
		return
	end
	local args = { ... }
	local duel = currentDuel()
	if not duel or args[2] ~= duel.Data.ObjectID then
		return
	end
	local mine = duel.LocalDueler
	if not mine then
		return
	end
	local op = decode(args[3])
	if op == "DuelerChanged" then
		if decode(args[5]) ~= "EliminationFeed" then
			return
		end
		for _, dueler in duel.Duelers do
			if dueler.Data.ObjectID == args[4] then
				onElimination(dueler.Player, args[6], duel, dueler)
				break
			end
		end
	elseif op == "DataValueChanged" then
		if decode(args[4]) == "Status" and decode(args[5]) == "RoundStarting" then
			finisher, wonAt = nil, nil
			table.clear(recentDead)
			if scene then
				note("stopped: a new round is starting")
			end
			stop()
		end
	elseif op == "RoundFinish" then
		if scene and scene.roundOnly then
			note("stopped: the round ended")
			stop()
		end
		if config.trigger ~= "win" then
			return
		end
		local team = mine:Get("TeamID")
		if args[4] ~= team then
			return
		end
		task.defer(function()
			local scores, needed = duel:Get("Scores"), duel:Get("ScoreNeededToWin")
			note("round won, score " .. tostring(scores and scores[team]) .. "/" .. tostring(needed))
			if needed and scores and (scores[team] or 0) >= needed then
				wonAt = os.clock()
				considerStart(2.5, duel)
			end
		end)
	elseif op == "FinalResults" and config.trigger == "win" then
		local winners = args[5]
		note("final results")
		if type(winners) == "table" and table.find(winners, mine:Get("DuelerID")) then
			wonAt = os.clock()
			considerStart(10, duel)
		end
	end
end

local function track()
	local duel = currentDuel()
	if not config.enabled or not duel then
		return
	end
	local now = os.clock()
	for _, dueler in duel.Duelers do
		local other = dueler.Player
		local character = other and other ~= player and other.Character
		local root = character and rootOf(character)
		if root then
			local info = seen[other]
			if not info then
				info = {}
				seen[other] = info
			end
			local position = root.Position - V3(0, 3, 0)
			if position.Y > -2000 then
				info.position, info.at = position, now
				if now - (info.groundAt or 0) > .2 then
					info.groundAt = now
					local ground = groundBelow(position + V3(0, 1, 0), 5)
					if ground then
						info.ground = ground
					end
				end
			end
			if info.character ~= character then
				info.character, info.since, info.skin = character, now, nil
			elseif not info.skin and now - info.since > 1 then
				local ok, copy = pcall(snapshot, character)
				info.skin = ok and copy or nil
			end
		end
	end
end

------------------------------------------------------------------------------------------------ commands

local function preview(mode)
	local character = player.Character
	local root = rootOf(character)
	if not root then
		say("noCharacter")
		return false
	end
	local ahead = root.Position + flat(camera().CFrame.LookVector) * 14
	local position = groundBelow(ahead, 40) or (root.Position - V3(0, 3, 0) + flat(camera().CFrame.LookVector) * 14)
	local ok, skin = pcall(snapshot, character)
	say("preview", tostring(mode == 21 and 2021 or 2023))
	local started = start({ position = position, skin = ok and skin or nil, name = player.DisplayName }, mode)
	if not started then
		say("failed", tostring(lastError))
	end
	return started
end

local WORDS = {
	["預覽"] = "preview", ["擊殺"] = "kill", ["勝利"] = "win", ["開"] = "on", ["關"] = "off",
	["有人死"] = "death", ["全滅"] = "wipe", ["停"] = "stop", ["巨人"] = "giant", ["音量"] = "volume", ["語言"] = "lang",
}

local TRIGGERS = { kill = "kills", win = "wins", death = "deaths", wipe = "wipes" }

local function command(line)
	local words = {}
	for word in tostring(line):gmatch("%S+") do
		words[#words + 1] = WORDS[word] or word:lower()
	end
	if words[1] and words[1]:sub(1, 1) == "/" then
		table.remove(words, 1)
	end
	local verb, value = words[1], words[2] and (WORDS[words[2]] or words[2])
	if verb == "21" or verb == "2021" or verb == "23" or verb == "2023" then
		config.mode = (verb == "21" or verb == "2021") and 21 or 23
		saveConfig()
		return say("mode", tostring(config.mode == 21 and 2021 or 2023))
	elseif verb == "preview" then
		local mode = (value == "21" or value == "2021") and 21 or (value == "23" or value == "2023") and 23 or config.mode
		return preview(mode)
	elseif TRIGGERS[verb] then
		config.trigger = verb
		finisher, wonAt = nil, nil
		saveConfig()
		return say("trigger", TEXT[language()][TRIGGERS[verb]])
	elseif verb == "on" or verb == "off" then
		config.enabled = verb == "on"
		if not config.enabled then
			stop()
		end
		saveConfig()
		return say(verb)
	elseif verb == "stop" then
		stop()
		return say("stopped")
	elseif verb == "giant" then
		config.giant = value ~= "off"
		saveConfig()
		return say("giant", TEXT[language()][config.giant and "on" or "off"])
	elseif verb == "volume" then
		config.volume = math.clamp((tonumber(value) or 100) / 100, 0, 1)
		saveConfig()
		return say("volume", math.round(config.volume * 100))
	elseif verb == "lang" then
		config.lang = (value == "en" or value == "zh") and value or "auto"
		saveConfig()
		return say("help")
	end
	return say("help")
end

local chatCommand = Instance.new("TextChatCommand")
chatCommand.Name = "VictoryEffectCommand"
chatCommand.PrimaryAlias = "/victory"
chatCommand.SecondaryAlias = "/vfx"
chatCommand.Parent = TextChatService
connections[#connections + 1] = chatCommand.Triggered:Connect(function(_, text)
	task.spawn(command, text)
end)

connections[#connections + 1] = ReplicatedStorage.Remotes.Replication.Duel.Replicate.OnClientEvent:Connect(function(...)
	local ok, err = pcall(onReplicate, ...)
	if not ok then
		lastError = err
		warn("[VictoryEffect] " .. tostring(err))
	end
end)
connections[#connections + 1] = RunService.Heartbeat:Connect(function()
	pcall(leftDuel)
	local ok, err = pcall(track)
	if not ok then
		lastError = err
	end
end)
connections[#connections + 1] = Players.PlayerRemoving:Connect(function(other)
	seen[other] = nil
end)

local api = { Config = config, Command = command, Preview = preview, Stop = stop }

function api.Set(key, value)
	if key == "mode" and (value == 21 or value == 23) then
		config.mode = value
	elseif key == "trigger" and TRIGGERS[value] then
		config.trigger = value
		finisher, wonAt = nil, nil
	elseif key == "enabled" or key == "giant" then
		config[key] = value == true
		if not config.enabled then
			stop()
		end
	elseif key == "volume" and type(value) == "number" then
		config.volume = math.clamp(value, 0, 1)
	else
		return false
	end
	saveConfig()
	return true
end

function api.State()
	local counts = {}
	local function count(c)
		for kind, pool in c.pools do
			counts[kind] = (counts[kind] or 0) + #pool
		end
		for _, layer in c.layers do
			count(layer)
		end
	end
	if canvas then
		count(canvas)
	end
	return { active = scene ~= nil, ms = drawTime * 1000, error = lastError, parts = counts, tracks = #tracks, log = log }
end

function api.Destroy()
	stop()
	for _, t in tracks do
		t.sound:Destroy()
	end
	table.clear(tracks)
	RunService:UnbindFromRenderStep(STEP)
	for _, c in connections do
		c:Disconnect()
	end
	chatCommand:Destroy()
	env.VictoryEffect = nil
end

env.VictoryEffect = api
if not env.VictoryEffectQuiet then
	command("help")
end
