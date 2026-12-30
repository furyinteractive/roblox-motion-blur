-- Client renderer. Call Step after camera and object updates.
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

function Blur.new(samples, legacySamples)
	-- Existing clients may still pass (playerGui, samples).
	if typeof(samples) == "Instance" or legacySamples ~= nil then
		samples = legacySamples
	end
	local self = setmetatable({
		weights = {}, parts = {}, active = {}, connections = {}, history = {}, time = 0,
		shutter = 0.016, radius = 105, strength = 1, enabled = true, dirty = true,
		hybrid = true, ribbons = {}, sampleLimit = .019, hybridLimit = .055,
	}, Blur)
	local folder = Instance.new("Folder")
	folder.Name = "MotionSamples"
	folder.Parent = workspace
	self.folder = folder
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
	local cap = viewport.Y*.10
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
	if self.enabled and self.hybrid then
		for part,entry in self.active do
			if not entry.endpoint then continue end
			local light = part.Material == Enum.Material.Neon
			if not light and not part:GetAttribute("MotionRibbon") then continue end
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
			local pastPose = entry.endpoint
			for i = 1,pieces do
				local offset = span*((i-.5)/pieces-.5)
				count = streak(self,camera,part,part.CFrame*offset,pastPose*offset,slice,count,light)
			end
		end
	end
	for i = count+1,#self.ribbons do self.ribbons[i].beam.Enabled = false end
end

function Blur:Refresh()
	local found = {}
	local function collect(part)
		if not part:IsA("BasePart") or part:IsDescendantOf(self.folder) then return end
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

local function hide(entry)
	if entry.visible then
		for _,copy in entry.copies do copy.Parent = nil end
		entry.visible = false
	end
	entry.endpoint = nil
end

local function makeCopy(part)
	-- Only visual geometry belongs in the live scene. Never clone functional
	-- instances such as a SpawnLocation or Seat into the simulation.
	local copy
	if part:IsA("SpawnLocation") or part:IsA("Seat") or part:IsA("VehicleSeat") then
		copy = Instance.new("Part")
		copy.Color, copy.Size, copy.Material = part.Color, part.Size, part.Material
	else
		copy = part:Clone()
		for _,tag in copy:GetTags() do copy:RemoveTag(tag) end
		for _,child in copy:GetChildren() do
			if not child:IsA("DataModelMesh") and not child:IsA("SurfaceAppearance") then
				child:Destroy()
			end
		end
	end
	copy.Anchored = true
	copy.CanCollide, copy.CanTouch, copy.CanQuery, copy.CastShadow = false,false,false,false
	copy.LocalTransparencyModifier = 0
	return copy
end

function Blur:SetSamples(count)
	assert(count >= 1 and count <= 16 and count % 1 == 0, "Expected 1-16 samples")
	for _,entry in self.parts do
		for i = #entry.copies,count+1,-1 do
			entry.copies[i]:Destroy()
			entry.copies[i] = nil
		end
	end
	self.samples = count
	-- Half cosine window. The oldest sample approaches zero smoothly.
	for i = 1,count do
		self.weights[i] = (1 + math.cos(math.pi*(i-.5)/count))/count
	end
end

function Blur:Reset()
	table.clear(self.history)
	self.turn = 0
	for _,entry in self.active do hide(entry) end
	for _,ribbon in self.ribbons do ribbon.beam.Enabled = false end
end

-- Limits are fractions of the viewport height.
function Blur:SetTravelLimits(sampleLimit, hybridLimit)
	self.sampleLimit = sampleLimit
	self.hybridLimit = hybridLimit
	self:Reset()
end

function Blur:Step(dt,camera)
	if self.dirty then self:Refresh() end
	local pose = camera.CFrame
	local history = self.history
	local last = history[#history]
	local target = 0
	if last then
		local delta = last.pose:ToObjectSpace(pose)
		local _,angle = delta:ToAxisAngle()
		if dt > .12 or delta.Position.Magnitude > 35 or math.abs(angle) > math.rad(40)
			or math.abs(camera.FieldOfView-last.fov) > 8 then
			self:Reset()
		else
			-- Use angular speed, not frame displacement or vehicle speed.
			local rate = math.deg(math.abs(angle))/math.max(dt,.001)
			local u = math.clamp((rate-95)/280,0,1)
			target = u*u*(3-2*u)
		end
	end
	local turn = self.turn or 0
	local response = if target > turn then 75 else 34
	self.turn = turn + (target-turn)*(1-math.exp(-response*dt))
	self.time += dt
	local frame = {time=self.time, pose=pose, fov=camera.FieldOfView, moving={}}
	for part,entry in self.parts do
		-- Fixed objects already write live depth.
		if entry.mode ~= "MotionBlurFixed" and part:IsDescendantOf(workspace)
			and part.Transparency < 1 and (part.Position-pose.Position).Magnitude < entry.range then
			self.active[part] = entry
			if entry.mode == "MotionBlurDynamic" then frame.moving[part] = part.CFrame end
		elseif self.active[part] then
			hide(entry)
			self.active[part] = nil
		end
	end
	table.insert(history,frame)
	while #history > 2 and history[2].time < self.time-self.shutter do table.remove(history,1) end
	self:Draw(camera)
end

-- Enclose the two ends of one shutter slice in its midpoint's local axes.
-- Adjacent translucent boxes share the same boundary pose, including the
-- rotating corners of thin lamp posts, lane markings and sign panels.
local function sweptSize(size, now, endpoint, count)
	local start = now:Lerp(endpoint,.5/count)
	local halfStep = start:ToObjectSpace(now)
	local r = halfStep.Rotation
	local function extent(axis)
		return math.abs(axis.X)*size.X + math.abs(axis.Y)*size.Y + math.abs(axis.Z)*size.Z
	end
	local inv = r:Inverse()
	local bounds = Vector3.new(
		math.max(extent(r.XVector),extent(inv.XVector)),
		math.max(extent(r.YVector),extent(inv.YVector)),
		math.max(extent(r.ZVector),extent(inv.ZVector)))
	return bounds:Max(size)
end

-- Bound the projected displacement of the entire box. A sign can grow
-- rapidly near the lens even when the center barely moves.
local function travel(now, past, size, focal, viewport)
	local half = size*.5
	local depth = -now.Z
	local radius = half.Magnitude
	if depth+radius < .2 or math.abs(now.X) > (depth+radius)*viewport.X/(2*focal)+radius
		or math.abs(now.Y) > (depth+radius)*viewport.Y/(2*focal)+radius then return 0 end
	local furthest = 0
	for x = -1,1,2 do
		for y = -1,1,2 do
			for z = -1,1,2 do
				local corner = Vector3.new(x*half.X,y*half.Y,z*half.Z)
				local a,b = now*corner,past*corner
				if a.Z >= -.2 or b.Z >= -.2 then
					if (a.Z < -.2) ~= (b.Z < -.2) then return 0 end
					continue
				end
				local dx = a.X/a.Z-b.X/b.Z
				local dy = a.Y/a.Z-b.Y/b.Z
				furthest = math.max(furthest,dx*dx+dy*dy)
			end
		end
	end
	return focal*math.sqrt(furthest)
end

function Blur:Draw(camera)
	local history = self.history
	local turn = self.turn or 0
	if not self.enabled or #history < 2 then
		for _,entry in self.active do hide(entry) end
		for _,ribbon in self.ribbons do ribbon.beam.Enabled = false end
		return
	end
	local pose = camera.CFrame
	local view = pose:Inverse()
	local viewport = camera.ViewportSize
	local focal = viewport.Y/(2*math.tan(math.rad(camera.FieldOfView*.5)))
	local budget = math.min(self.samples*1.65,viewport.Y*self.sampleLimit)
	if self.hybrid then
		local reach = self.hybridLimit + .052*turn
		budget = math.min(self.samples*(6.5+6*turn),viewport.Y*reach)
	end
	local a,b = history[1],history[2]
	local t = math.clamp((self.time-self.shutter-a.time)/math.max(b.time-a.time,1e-6),0,1)
	local oldView = a.pose:Lerp(b.pose,t):Inverse()
	local last = history[#history-1]
	local lastView = last.pose:Inverse()
	local strength = (if self.hybrid then .70 else exposure)*math.clamp(self.strength,0,1)
	for part,entry in self.active do
		local current = part.CFrame
		local old, recent = current,current
		if entry.mode == "MotionBlurDynamic" then
			local from,to = a.moving[part],b.moving[part]
			recent = last.moving[part]
			if not from or not to or not recent or (from.Position-current.Position).Magnitude > 40 then
				hide(entry)
				continue
			end
			old = from:Lerp(to,t)
		end
		local now,past = view*current,oldView*old
		local latest = lastView*recent
		-- If the camera or object changed direction within the shutter,
		-- use the newest segment rather than leaving a trail on both sides.
		if (past.Position-now.Position):Dot(latest.Position-now.Position) <= 0 then past = latest end
		local pixels = travel(now,past,part.Size,focal,viewport)
		if pixels < .35 or strength <= 0 then hide(entry) continue end
		local sweep = self.hybrid and part:IsA("Part") and part.Shape == Enum.PartType.Block
		-- Curved meshes cannot fill a box-shaped sweep without distortion.
		local limit = if sweep then budget else math.min(budget,self.samples*2.25)
		local fraction = math.min(1,limit/pixels)
		local endpoint = now:Lerp(past,fraction)
		-- Perspective can magnify the near end of a 3D interpolation.
		if fraction < 1 then
			local actual = travel(now,endpoint,part.Size,focal,viewport)
			if actual > limit then
				endpoint = now:Lerp(endpoint,.98*limit/actual)
			end
		end
		entry.endpoint = pose*endpoint
		local alpha = strength*math.min(1,pixels/3)*(1-part.Transparency)
		local bounds = if sweep then sweptSize(part.Size,now,endpoint,self.samples) else part.Size
		local step = (endpoint.Position-now.Position)/self.samples
		-- Reproject all historical samples into the same live depth pass.
		-- No independent viewport texture can arrive a frame late.
		for i = 1,self.samples do
			local copy = entry.copies[i]
			if not copy then
				copy = makeCopy(part)
				entry.copies[i] = copy
			end
			local mid = now:Lerp(endpoint,(i-.5)/self.samples)
			if sweep then
				local d = mid:VectorToObjectSpace(step)
				copy.Size = bounds + Vector3.new(math.abs(d.X),math.abs(d.Y),math.abs(d.Z))
			elseif copy.Size ~= part.Size then
				copy.Size = part.Size
			end
			copy.CFrame = pose*mid
			copy.Transparency = (1-alpha)^self.weights[i]
			if not copy.Parent then copy.Parent = self.folder end
		end
		entry.visible = true
	end
	drawRibbons(self,camera)
end

function Blur:Destroy()
	for _,connection in self.connections do connection:Disconnect() end
	for _,entry in self.parts do
		for _,copy in entry.copies do copy:Destroy() end
	end
	self.folder:Destroy()
	self.anchor:Destroy()
	table.clear(self.ribbons)
	table.clear(self.active)
	table.clear(self.parts)
	table.clear(self.history)
end

return Blur