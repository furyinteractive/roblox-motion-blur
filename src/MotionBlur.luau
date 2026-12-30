-- Client renderer. Call Step after camera and object updates.
local Collection = game:GetService("CollectionService")
local Blur = {}
Blur.__index = Blur
-- Newest first. A raised cosine fades to zero at the shutter boundary
-- and its midpoint samples sum to one at every sample count.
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
		hybrid = true, ribbons = {}, sampleLimit = .22, hybridLimit = .26,
		queue = {}, maxClones = 1024,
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

local function streak(self, camera, part, center, previous, size, count, light, entryOpacity)
	local current = camera:WorldToViewportPoint(center)
	local past = camera:WorldToViewportPoint(previous)
	if current.Z < 1 or past.Z < 1 then return count end
	local viewport = camera.ViewportSize
	local delta = Vector2.new(past.X-current.X, past.Y-current.Y)
	local pixels = delta.Magnitude
	local cap = viewport.Y*self.hybridLimit
	if pixels < 1.5 or current.X < -cap or current.X > viewport.X+cap
		or current.Y < -cap or current.Y > viewport.Y+cap then return count end

	-- Project the light's box onto the screen axis perpendicular to its motion.
	local localCenter = camera.CFrame:PointToObjectSpace(center)
	local normal2D = Vector3.new(-delta.Y,-delta.X,0)/pixels
	local normal = camera.CFrame:VectorToWorldSpace(normal2D + Vector3.zAxis*(normal2D:Dot(localCenter)/current.Z))
	local axis = part.CFrame:VectorToObjectSpace(normal)
	local width = size:Dot(Vector3.new(math.abs(axis.X),math.abs(axis.Y),math.abs(axis.Z)))
	local opacity = math.clamp((pixels-1.5)/10,0,1) * (if light then 1 else .42) * entryOpacity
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
				count = streak(self,camera,part,part.CFrame*offset,pastPose*offset,slice,count,light,entry.opacity)
			end
		end
	end
	for i = count+1,#self.ribbons do self.ribbons[i].beam.Enabled = false end
end

-- Only undo a local fade if another camera/character script hasn't replaced it.
local function restore(entry)
	local part = entry.source
	if entry.applied and part.LocalTransparencyModifier == entry.applied then
		part.LocalTransparencyModifier = entry.original
	end
	entry.applied = nil
end

local function soften(part, entry, fade)
	local modifier = part.LocalTransparencyModifier
	if modifier ~= entry.applied then entry.original = modifier end
	local opacity = (1-part.Transparency)*(1-entry.original)
	part.LocalTransparencyModifier = entry.original + (1-entry.original)*fade
	entry.applied = part.LocalTransparencyModifier
	return opacity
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
			restore(entry)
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
	restore(entry)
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
	if now.Rotation == endpoint.Rotation then return size end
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
local function trace(self, part, entry, current, now, focal, viewport, limit, straight)
	local history, poses, ages = self.history, self.poses, self.ages
	local dynamic = entry.mode == "MotionBlurDynamic"
	local size = part.Size
	local n, pixels = 1, 0
	poses[1], ages[1] = now, 0
	local newer = current
	for j = if straight then 1 else #history-1,1,-1 do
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

local function nearer(a,b)
	return a.distance < b.distance
end

local function span(size, axis)
	return size:Dot(Vector3.new(math.abs(axis.X),math.abs(axis.Y),math.abs(axis.Z)))
end

-- A rod sweeping sideways projects to a strip. Measure travel across its
-- silhouette, ignoring motion along the rod or directly toward the eye.
local function stripProfile(size, now, past)
	local length = math.max(size.X,size.Y,size.Z)
	local axis = if length == size.X then Vector3.xAxis
		elseif length == size.Y then Vector3.yAxis else Vector3.zAxis
	local cross = size-axis*length
	if cross.Magnitude > 1.5 or length < 4*cross.Magnitude then return nil end
	local normal = now.Position:Cross(now:VectorToWorldSpace(axis))
	local localNormal = now:VectorToObjectSpace(normal)
	local width = span(cross,localNormal)
	local travelAcross = math.abs(normal:Dot(past.Position-now.Position))
	if width <= 0 then return nil end
	local widths = travelAcross/width
	-- Narrow the sweep continuously as it emerges from the live silhouette.
	-- Motion along the rod keeps the regular box sweep.
	local u = math.min(1,widths)
	return axis,length,u*u*(3-2*u),1/(1+widths)
end

-- When both transforms translate at constant velocity, their relative
-- path is linear too. Keep every frame for turns and reversals.
local function straightPath(history, part)
	local first, last = history[1], history[#history]
	local a = if part then first.moving[part] else first.pose
	local b = if part then last.moving[part] else last.pose
	if not a or not b or a.Rotation ~= b.Rotation or last.time <= first.time then return false end
	local velocity = (b.Position-a.Position)/(last.time-first.time)
	for i = 2,#history-1 do
		local frame = history[i]
		local pose = if part then frame.moving[part] else frame.pose
		local expected = a.Position+velocity*(frame.time-first.time)
		if not pose or pose.Rotation ~= a.Rotation or (pose.Position-expected).Magnitude > .001 then
			return false
		end
	end
	return true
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
	local reach = if self.hybrid then self.hybridLimit else self.sampleLimit
	local budget = math.min(self.samples*(15+5*turn),viewport.Y*(reach+.052*turn))
	local poses, ages = self.poses, self.ages
	local strength = math.clamp(self.strength,0,1)
	local straight = #history > 2 and straightPath(history)
	local queue = self.queue
	table.clear(queue)
	for part,entry in self.active do
		entry.source = part
		entry.distance = (part.Position-pose.Position).Magnitude
		table.insert(queue,entry)
	end
	-- Favor nearby silhouettes when the scene could exhaust the visible pool.
	local remaining = self.maxClones
	if #queue*self.samples > remaining then table.sort(queue,nearer) end
	for _,entry in queue do
		if remaining < 1 then hide(entry) continue end
		local part = entry.source
		local current = part.CFrame
		local now = view*current
		local size = part.Size
		local sweep = part:IsA("Part") and part.Shape == Enum.PartType.Block
		local diameter = focal*size.Magnitude/math.max(1,-now.Z)
		local samples = math.min(remaining,self.samples)
		if diameter < 12 then samples = math.min(samples,4)
		elseif diameter < 24 then samples = math.min(samples,8) end
		local limit = math.min(budget,samples*(if sweep then 20 else 3))
		local linear = straight and (entry.mode ~= "MotionBlurDynamic" or straightPath(history,part))
		local n,pixels = trace(self,part,entry,current,now,focal,viewport,limit,linear)
		if pixels < .35 then hide(entry) continue end
		entry.endpoint = pose*poses[n]
		local desired = if sweep then math.min(pixels/1.5,4+pixels/3) else pixels/1.5
		local count = math.min(samples,math.max(2,math.ceil(desired)))
		remaining -= count
		-- A fully opaque present-day edge hides the shutter behind it.
		-- Keep solid objects opaque so trails behind them still fail depth tests.
		local motion = strength*math.min(1,pixels/4)
		local thickness = math.min(size.X,size.Y,size.Z)
		local axis, length, blend, coverage
		if sweep and thickness <= .75 then
			axis,length,blend,coverage = stripProfile(size,now,poses[n])
		end
		local opacity
		if sweep and entry.mode == "MotionBlurStatic" and thickness <= .75 then
			local thin = thickness*focal/math.max(1,-now.Z)
			opacity = soften(part,entry,.82*motion*math.min(1,pixels/math.max(6,thin*2)))
		else
			restore(entry)
			opacity = (1-part.Transparency)*(1-part.LocalTransparencyModifier)
		end
		entry.opacity = opacity*strength
		local alpha = .94*motion*opacity
		local window = weights[count]
		local interval = ages[n]/count
		local segment, left = 1, now
		local bounds = if sweep and blend ~= 1 and n == 2 then sweptSize(size,now,poses[n],count) else size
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
			local weight = window[i]
			if sweep then
				local center = mid.Position
				if n > 2 then
					local right
					right,segment = sampleAt(poses,ages,segment,n,i*interval)
					if blend ~= 1 then bounds = sweptSize(size,left,right,1) end
					step = right.Position-left.Position
					-- At a change in velocity the time midpoint need not
					-- bisect the space between our two sample boundaries.
					center = left.Position+step*.5
					left = right
				end
				local d = mid:VectorToObjectSpace(step)
				-- Remove axial motion in local space. Subtracting nearly
				-- parallel world vectors can leave a spurious axial normal.
				local across = if axis then d-axis*d:Dot(axis) else Vector3.zero
				local mix = if axis then blend*math.clamp((across.Magnitude-.0001)/.001,0,1) else 0
				local extent
				local density = 1
				if mix < 1 then
					extent = bounds + Vector3.new(math.abs(d.X),math.abs(d.Y),math.abs(d.Z))
					if entry.applied then
						density = math.max(.25,math.min(size.X/extent.X,size.Y/extent.Y,size.Z/extent.Z))
					end
				end
				if mix > 0 then
					-- Adjacent slices share a boundary. Keeping the original
					-- cross section here would double opacity at every seam.
					local direction = across.Unit
					local normal = axis:Cross(direction)
					local strip = Vector3.new(.001,length+math.abs(d:Dot(axis)),across.Magnitude)
					if mix < 1 then
						-- Express both shapes in the strip's axes before blending.
						local box = Vector3.new(span(extent,normal),span(extent,axis),span(extent,direction))
						strip = box:Lerp(strip,mix)
					end
					mid = CFrame.fromMatrix(center,mid:VectorToWorldSpace(normal),mid:VectorToWorldSpace(axis))
					extent = strip
					-- A strip pixel sees just one slice. Cancel the 1/count
					-- normalization so changing the sample count keeps its tone.
					density += (coverage*count*.45-density)*mix
				end
				weight *= density
				if copy.Size ~= extent then copy.Size = extent end
			elseif copy.Size ~= size then
				copy.Size = size
			end
			copy.CFrame = pose*mid
			copy.Transparency = (1-alpha)^weight
			if not copy.Parent then copy.Parent = self.folder end
		end
		trim(entry,count)
	end
	drawRibbons(self,camera)
end

function Blur:Destroy()
	for _,connection in self.connections do connection:Disconnect() end
	for _,entry in self.parts do
		restore(entry)
		for _,copy in entry.copies do copy:Destroy() end
	end
	self.folder:Destroy()
	self.anchor:Destroy()
	table.clear(self.queue)
	table.clear(self.ribbons)
	table.clear(self.active)
	table.clear(self.parts)
	table.clear(self.history)
end

return Blur
