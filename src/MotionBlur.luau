-- Call Step after camera and vehicle updates. Tag a Model or BasePart.
local Collection = game:GetService("CollectionService")
local Blur = {}
Blur.__index = Blur
-- Reference blend for comparing the original camera-only effect.
local exposure = 1 - .84 * .90 * .94 * .97
local tags = {"MotionBlurExcluded", "MotionBlurFixed", "MotionBlurDynamic", "MotionBlurStatic"}

local function modeOf(part)
	local node = part
	while node and node ~= workspace do
		for _, tag in tags do
			if node:HasTag(tag) then return tag end
		end
		node = node.Parent
	end
end

function Blur.new(playerGui, samples)
	local self = setmetatable({
		layers = {}, parts = {}, active = {}, connections = {}, history = {}, time = 0,
		shutter = 0.016, radius = 105, strength = 1, enabled = true, dirty = true,
		hybrid = true, ribbons = {},
	}, Blur)
	local gui = Instance.new("ScreenGui")
	gui.Name = "MotionSamples"
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -10
	gui.Parent = playerGui
	self.gui = gui
	local anchor = Instance.new("Part")
	anchor.Name = "MotionRibbons"
	anchor.Anchored = true
	anchor.Transparency = 1
	anchor.CanCollide, anchor.CanTouch, anchor.CanQuery = false, false, false
	anchor.CFrame = CFrame.identity
	anchor.Parent = workspace
	self.anchor = anchor
	self:SetSamples(samples or 12)
	local function invalidate() self.dirty = true end
	for _, tag in tags do
		for _, signal in {Collection:GetInstanceAddedSignal(tag), Collection:GetInstanceRemovedSignal(tag)} do
			table.insert(self.connections, signal:Connect(invalidate))
		end
	end
	return self
end

-- Reuse the peak number of visible ribbons, independent of sample count.
local function ribbonAt(self, index)
	local ribbon = self.ribbons[index]
	if ribbon then return ribbon end
	local beam = Instance.new("Beam")
	beam.Attachment0 = Instance.new("Attachment", self.anchor)
	beam.Attachment1 = Instance.new("Attachment", self.anchor)
	beam.FaceCamera = true
	beam.LightInfluence = 0
	beam.LightEmission = .45
	beam.Segments = 6
	beam.Parent = self.anchor
	ribbon = {beam = beam}
	self.ribbons[index] = ribbon
	return ribbon
end

local fades = {}
for i = 1, 16 do
	local alpha = .58*i/16
	fades[i] = NumberSequence.new({
		NumberSequenceKeypoint.new(0,1-alpha),
		NumberSequenceKeypoint.new(.4,1-alpha*.56),
		NumberSequenceKeypoint.new(1,1),
	})
end

local function streak(self, camera, part, center, previous, size, count, light)
	local current = camera:WorldToViewportPoint(center)
	local past = camera:WorldToViewportPoint(previous)
	if current.Z < 1 or past.Z < 1 then return count end
	local viewport = camera.ViewportSize
	local delta = Vector2.new(past.X-current.X, past.Y-current.Y)
	local pixels = delta.Magnitude
	local cap = viewport.Y*.12
	if pixels < 1.5 or current.X < -cap or current.X > viewport.X+cap
		or current.Y < -cap or current.Y > viewport.Y+cap then return count end

	-- Project the light's box onto the screen axis perpendicular to its motion.
	local localCenter = camera.CFrame:PointToObjectSpace(center)
	local normal2D = Vector3.new(-delta.Y,-delta.X,0)/pixels
	local normal = camera.CFrame:VectorToWorldSpace(normal2D + Vector3.zAxis*(normal2D:Dot(localCenter)/current.Z))
	local axis = part.CFrame:VectorToObjectSpace(normal)
	local width = size:Dot(Vector3.new(math.abs(axis.X),math.abs(axis.Y),math.abs(axis.Z)))
	local opacity = math.clamp((pixels-1.5)/10,0,1) * (if light then 1 else .42)
	local level = math.ceil(opacity*16)
	if level == 0 then return count end
	-- Put both endpoints at the light's front depth. A trail going away
	-- from the viewer would otherwise disappear inside the source vehicle.
	local localPast = camera.CFrame:PointToObjectSpace(previous)
	local depth = math.max(.5,current.Z-math.min(size.Magnitude*.5,1.5))
	local head = localCenter*(depth/current.Z)
	local tail = head:Lerp(localPast*(depth/past.Z),math.min(1,cap/pixels))
	local ribbon = ribbonAt(self,count+1)
	local beam = ribbon.beam
	beam.Attachment0.Position = camera.CFrame:PointToWorldSpace(head)
	beam.Attachment1.Position = camera.CFrame:PointToWorldSpace(tail)
	beam.Width0 = width*depth/current.Z
	beam.Width1 = beam.Width0*(if light then .78 else 1)
	beam.LightEmission = if light then .45 else 0
	if ribbon.color ~= part.Color then
		ribbon.color = part.Color
		beam.Color = ColorSequence.new(part.Color)
	end
	beam.Transparency = fades[level]
	beam.Enabled = true
	return count+1
end

local function drawRibbons(self, camera)
	local count = 0
	if self.gui.Enabled and self.hybrid then
		local history = self.history
		local a,b = history[1],history[2]
		local t = math.clamp((self.time-self.shutter-a.time)/math.max(b.time-a.time,1e-6),0,1)
		local reproject = camera.CFrame * a.pose:Lerp(b.pose,t):Inverse()
		for part,entry in self.active do
			if entry.mode == "MotionBlurFixed" or part.Transparency >= 1 then continue end
			local light = part.Material == Enum.Material.Neon
			if not light and not part:GetAttribute("MotionRibbon") then continue end
			local previous = part.CFrame
			if entry.mode == "MotionBlurDynamic" then
				local from,to = a.moving[part],b.moving[part]
				if not from or not to or (from.Position-part.Position).Magnitude > 40 then continue end
				previous = from:Lerp(to,t)
			end
			-- Only the visible side of a vehicle's lamp should emit a trail.
			local side = part:GetAttribute("StreakFacing")
			if side then
				local facing = part.CFrame.LookVector:Dot(camera.CFrame.Position-part.Position)
				if (side == "Front") ~= (facing > 0) then continue end
			end
			-- Slice elongated emitters along their major axis. Each strip has
			-- its own velocity, including rotation and perspective at the ends.
			local size = part.Size
			local span = if size.Y > size.X and size.Y > size.Z then Vector3.yAxis*size.Y
				elseif size.X > size.Z then Vector3.xAxis*size.X else Vector3.zAxis*size.Z
			local pieces = if span.Z > 0 then 1 else math.clamp(math.ceil(span.Magnitude/.8),1,12)
			local slice = size-span+span/pieces
			local pastPose = reproject*previous
			for i = 1,pieces do
				local offset = span*((i-.5)/pieces-.5)
				count = streak(self,camera,part,part.CFrame*offset,pastPose*offset,slice,count,light)
			end
		end
	end
	for i = count+1,#self.ribbons do self.ribbons[i].beam.Enabled = false end
end

local function addLayer(self, i)
	local view = Instance.new("ViewportFrame")
	view.Name = "Sample" .. i
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundTransparency = 1
	view.ZIndex = 17 - i
	view.Ambient = Color3.fromRGB(153, 157, 170)
	view.LightColor = Color3.fromRGB(132, 128, 121)
	view.LightDirection = -game.Lighting:GetSunDirection()
	local camera = Instance.new("Camera")
	camera.CFrame = CFrame.identity
	camera.Parent = view
	view.CurrentCamera = camera
	view.Parent = self.gui
	self.layers[i] = {view = view, camera = camera}
end

function Blur:Refresh()
	local found = {}
	local function collect(part)
		if not part:IsA("BasePart") then return end
		local mode = modeOf(part)
		if mode and mode ~= "MotionBlurExcluded" then found[part] = mode end
	end
	for _, tag in tags do
		if tag == "MotionBlurExcluded" then continue end
		for _, root in Collection:GetTagged(tag) do
			if not root:IsDescendantOf(workspace) then continue end
			collect(root)
			for _, part in root:GetDescendants() do collect(part) end
		end
	end
	for part, entry in self.parts do
		if found[part] ~= entry.mode then
			for _, copy in entry.copies do copy:Destroy() end
			self.parts[part] = nil
			self.active[part] = nil
		end
	end
	for part, mode in found do
		if not self.parts[part] and part.Archivable then
			self.parts[part] = {mode = mode, copies = {}, range = self.radius + part.Size.Magnitude / 2}
		end
	end
	self.dirty = false
end

local function activate(self, part, entry, active)
	if entry.active == active then return end
	entry.active = active
	self.active[part] = if active then entry else nil
	for i = 1, self.samples do
		local layer = self.layers[i]
		local copy = entry.copies[i]
		if active and not copy then
			copy = part:Clone()
			for _, tag in copy:GetTags() do copy:RemoveTag(tag) end
			for _, child in copy:GetChildren() do
				if not (child:IsA("DataModelMesh") or child:IsA("Decal") or child:IsA("SurfaceAppearance")) then
					child:Destroy()
				end
			end
			copy.Anchored = true
			copy.CanCollide = false
			entry.copies[i] = copy
		end
		if copy then copy.Parent = active and layer.view or nil end
	end
end

function Blur:SetSamples(count)
	assert(count >= 1 and count <= 16 and count % 1 == 0, "Expected 1-16 samples")
	local previous = self.samples or 0
	self.samples = count
	for i = previous + 1, count do addLayer(self, i) end
	for i = previous, count + 1, -1 do
		for _, entry in self.parts do
			local copy = entry.copies[i]
			if copy then copy:Destroy() end
			entry.copies[i] = nil
		end
		self.layers[i].view:Destroy()
		self.layers[i] = nil
	end
	if count > previous then
		for part, entry in self.active do
			entry.active = false
			activate(self, part, entry, true)
		end
	end
end

-- Drop history across camera cuts without losing the user's settings or pool.
function Blur:Reset()
	table.clear(self.history)
	self.gui.Enabled = false
	for _, ribbon in self.ribbons do ribbon.beam.Enabled = false end
end

function Blur:Step(dt, camera)
	if self.dirty then self:Refresh() end
	local pose = camera.CFrame
	local history = self.history
	local last = history[#history]
	if dt > 0.12 or (last and (last.pose.Position - pose.Position).Magnitude > 35) then
		table.clear(history)
	end
	self.time += dt
	local frame = {time = self.time, pose = pose, moving = {}}
	for part, entry in self.parts do
		local fixed = entry.mode == "MotionBlurFixed"
		local active = part:IsDescendantOf(workspace) and
			(fixed or (part.Position - pose.Position).Magnitude < entry.range)
		activate(self, part, entry, active)
		if active and entry.mode == "MotionBlurDynamic" then frame.moving[part] = part.CFrame end
	end
	table.insert(history, frame)
	while #history > 2 and history[2].time < self.time - self.shutter do table.remove(history, 1) end
	self:Draw(camera)
end

-- Retain history while hidden so a frozen frame can be compared either way.
function Blur:Draw(camera)
	local history = self.history
	local pose = camera.CFrame
	self.gui.Enabled = self.enabled and #history > 1
	drawRibbons(self,camera)
	if not self.gui.Enabled then return end

	local duration = math.min(self.shutter, self.time - history[1].time)
	local last = history[#history-1]
	local delta = last.pose:ToObjectSpace(pose)
	local _, angle = delta:ToAxisAngle()
	local frameTime = math.max(self.time-last.time, .001)
	-- Limit the gaps between samples as screen motion increases.
	local motion = (delta.Position.Magnitude + math.abs(angle)*35)/frameTime
	duration = math.min(duration, .24*self.samples/math.max(motion,1))
	local remaining = 1
	local opacity = (if self.hybrid then .56 else exposure) * math.clamp(self.strength,0,1)
	local j = #history
	for i, layer in self.layers do
		local falloff = 2 * (self.samples + 1 - i) / (self.samples + 1)
		local weight = opacity * (if self.hybrid then .65 + .35*falloff else falloff) / self.samples
		layer.view.ImageTransparency = 1 - weight / remaining
		remaining -= weight
		local target = self.time - duration * (i-.5) / self.samples
		while j > 2 and history[j-1].time > target do j -= 1 end
		local a, b = history[j-1], history[j]
		local t = math.clamp((target-a.time) / math.max(b.time-a.time, 1e-6), 0, 1)
		local sample = a.pose:Lerp(b.pose, t)
		layer.camera.FieldOfView = camera.FieldOfView
		-- Keep the viewport camera stationary. A delayed geometry update must
		-- never combine last frame's car with this frame's highway translation.
		local worldToSample = sample:Inverse()
		for part, entry in self.active do
			local copy = entry.copies[i]
			if entry.mode == "MotionBlurFixed" then
				-- Respect the default camera's first-person character fade.
				copy.LocalTransparencyModifier = part.LocalTransparencyModifier
				copy.CFrame = pose:ToObjectSpace(part.CFrame)
			elseif entry.mode == "MotionBlurDynamic" then
				local from, to = a.moving[part], b.moving[part]
				local historical = if from and to and (from.Position-to.Position).Magnitude < 40
					then from:Lerp(to, t) else part.CFrame
				copy.CFrame = worldToSample * historical
			else
				copy.CFrame = worldToSample * part.CFrame
			end
		end
	end
end

function Blur:Destroy()
	for _, connection in self.connections do connection:Disconnect() end
	for _, entry in self.parts do
		for _, copy in entry.copies do copy:Destroy() end
	end
	self.gui:Destroy()
	self.anchor:Destroy()
	table.clear(self.ribbons)
	table.clear(self.active)
	table.clear(self.parts)
	table.clear(self.history)
end

return Blur