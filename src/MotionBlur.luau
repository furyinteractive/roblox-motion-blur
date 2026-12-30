-- Client renderer. Call Step after camera and object updates.
local Collection = game:GetService("CollectionService")
local Blur = {}
Blur.__index = Blur
-- Reference blend for comparing the original camera-only effect.
local exposure = 1 - .84 * .90 * .94 * .97
-- Normalize each possible active count so reducing geometry preserves exposure.
local weights = {}
for count = 1,16 do
	local window = table.create(count)
	for i = 1,count do
		window[i] = (1 + math.cos(math.pi*(i-.5)/count))/count
	end
	weights[count] = window
end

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
		poses = {}, ages = {}, parts = {}, active = {}, connections = {}, history = {}, time = 0,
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
			self.parts[part] = {mode = mode, visible = 0, copies = {}, range = self.radius + part.Size.Magnitude / 2}
		end
	end
	self.dirty = false
end

local function trim(entry, count)
	for i = count+1,entry.visible do entry.copies[i].Parent = nil end
	entry.visible = count
end

local function hide(entry)
	trim(entry,0)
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
		trim(entry,math.min(count,entry.visible))
		for i = #entry.copies,count+1,-1 do
			entry.copies[i]:Destroy()
			entry.copies[i] = nil
		end
	end
	self.samples = count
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
	local frame = {time=self.time, pose=pose, view=pose:Inverse(), fov=camera.FieldOfView, moving={}}
	for part,entry in self.parts do
		-- Fixed objects already write live depth.
		if entry.mode ~= "MotionBlurFixed" and part:IsDescendantOf(workspace)
			and part.Transparency < 1 and part.LocalTransparencyModifier < 1 and (part.Position-pose.Position).Magnitude < entry.range then
			self.active[part] = entry
			if entry.mode == "MotionBlurDynamic" then frame.moving[part] = part.CFrame end
		elseif self.active[part] then
			hide(entry)
			self.active[part] = nil
		end
	end
	table.insert(history,frame)
	while #history > 2 and history[2].time <= self.time-self.shutter do table.remove(history,1) end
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
		or math.abs(now.Y) > (depth+radius)*viewport.Y/(2*focal)+radius then return nil end
	local furthest = 0
	for x = -1,1,2 do
		for y = -1,1,2 do
			for z = -1,1,2 do
				local corner = Vector3.new(x*half.X,y*half.Y,z*half.Z)
				local a,b = now*corner,past*corner
				if a.Z >= -.2 or b.Z >= -.2 then
					if (a.Z < -.2) ~= (b.Z < -.2) then return nil end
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

-- Walk backwards through synchronized camera and object frames. Bound the
-- path length, not just the distance between the two ends of a turn.
local function trace(self, part, entry, current, now, focal, viewport, limit)
	local history, poses, ages = self.history, self.poses, self.ages
	local dynamic = entry.mode == "MotionBlurDynamic"
	local size = part.Size
	local n, pixels = 1, 0
	poses[1], ages[1] = now, 0
	local newer = current
	for j = #history-1,1,-1 do
		local frame = history[j]
		local old = current
		if dynamic then
			old = frame.moving[part]
			if not old or (old.Position-newer.Position).Magnitude > 40 then break end
			newer = old
		end
		local age = self.time-frame.time
		if age <= ages[n] then continue end
		local start, finish = poses[n], frame.view*old
		if age > self.shutter then
			finish = start:Lerp(finish,(self.shutter-ages[n])/(age-ages[n]))
			age = self.shutter
		end
		local distance = travel(start,finish,size,focal,viewport)
		if not distance then break end
		local remaining = limit-pixels
		if distance > remaining then
			local fraction = remaining/distance
			-- Perspective can magnify the near end of a slice.
			local actual = travel(start,start:Lerp(finish,fraction),size,focal,viewport)
			if not actual then break end
			if actual > remaining then fraction *= .98*remaining/actual end
			finish = start:Lerp(finish,fraction)
			age = ages[n]+(age-ages[n])*fraction
		end
		n += 1
		poses[n], ages[n] = finish, age
		pixels += math.min(distance,remaining)
		if distance >= remaining or age >= self.shutter then break end
	end
	return n,pixels
end

-- Samples are ordered newest first, so each history interval is visited once.
local function sampleAt(poses, ages, segment, n, age)
	while segment < n-1 and ages[segment+1] < age do segment += 1 end
	local t = (age-ages[segment])/(ages[segment+1]-ages[segment])
	return poses[segment]:Lerp(poses[segment+1],t),segment
end

function Blur:Draw(camera)
	local history = self.history
	local turn = self.turn or 0
	if not self.enabled or self.strength <= 0 or self.shutter <= 0 or #history < 2 then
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
	local poses, ages = self.poses, self.ages
	local strength = (if self.hybrid then .70 else exposure)*math.clamp(self.strength,0,1)
	for part,entry in self.active do
		local current = part.CFrame
		local now = view*current
		local sweep = self.hybrid and part:IsA("Part") and part.Shape == Enum.PartType.Block
		local limit = if sweep then budget else math.min(budget,self.samples*2.25)
		local n,pixels = trace(self,part,entry,current,now,focal,viewport,limit)
		if pixels < .35 then hide(entry) continue end
		entry.endpoint = pose*poses[n]
		local alpha = strength*math.min(1,pixels/3)*(1-part.Transparency)*(1-part.LocalTransparencyModifier)
		local count = math.min(self.samples,math.max(2,math.ceil(pixels/1.5)))
		local window = weights[count]
		local interval = ages[n]/count
		local segment, left = 1, now
		local size = part.Size
		local bounds = if sweep and n == 2 then sweptSize(size,now,poses[n],count) else size
		local step = (poses[n].Position-now.Position)/count
		for i = 1,count do
			local copy = entry.copies[i]
			if not copy then
				copy = makeCopy(part)
				entry.copies[i] = copy
			end
			local mid
			if n == 2 then
				mid = now:Lerp(poses[2],(i-.5)/count)
			else
				mid,segment = sampleAt(poses,ages,segment,n,(i-.5)*interval)
			end
			if sweep then
				if n > 2 then
					local right
					right,segment = sampleAt(poses,ages,segment,n,i*interval)
					bounds = sweptSize(size,left,right,1)
					step = right.Position-left.Position
					left = right
				end
				local d = mid:VectorToObjectSpace(step)
				copy.Size = bounds + Vector3.new(math.abs(d.X),math.abs(d.Y),math.abs(d.Z))
			elseif copy.Size ~= size then
				copy.Size = size
			end
			copy.CFrame = pose*mid
			copy.Transparency = (1-alpha)^window[i]
			if not copy.Parent then copy.Parent = self.folder end
		end
		trim(entry,count)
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