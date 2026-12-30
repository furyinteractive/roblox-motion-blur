-- Call Step after camera and vehicle updates. Tag a Model or BasePart.
local Collection = game:GetService("CollectionService")
local Blur = {}
Blur.__index = Blur
local weights = {0.16, 0.10, 0.06, 0.03}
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

function Blur.new(playerGui)
	local self = setmetatable({
		layers = {}, parts = {}, active = {}, connections = {}, history = {}, time = 0,
		shutter = 0.016, radius = 105, enabled = true, dirty = true,
	}, Blur)
	local gui = Instance.new("ScreenGui")
	gui.Name = "MotionSamples"
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -10
	gui.Parent = playerGui
	self.gui = gui
	for i, weight in weights do
		local view = Instance.new("ViewportFrame")
		view.Name = "Sample" .. i
		view.Size = UDim2.fromScale(1, 1)
		view.BackgroundTransparency = 1
		view.ImageTransparency = 1 - weight
		view.ZIndex = #weights + 1 - i
		view.Ambient = Color3.fromRGB(153, 157, 170)
		view.LightColor = Color3.fromRGB(132, 128, 121)
		view.LightDirection = -game.Lighting:GetSunDirection()
		local camera = Instance.new("Camera")
		camera.Parent = view
		view.CurrentCamera = camera
		view.Parent = gui
		self.layers[i] = {view = view, camera = camera}
	end
	local function invalidate() self.dirty = true end
	for _, tag in tags do
		for _, signal in {Collection:GetInstanceAddedSignal(tag), Collection:GetInstanceRemovedSignal(tag)} do
			table.insert(self.connections, signal:Connect(invalidate))
		end
	end
	return self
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
	for i, layer in self.layers do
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
	if not self.gui.Enabled then return end

	for i, layer in self.layers do
		local target = self.time - self.shutter * i / #self.layers
		local j = #history
		while j > 2 and history[j-1].time > target do j -= 1 end
		local a, b = history[j-1], history[j]
		local t = math.clamp((target-a.time) / math.max(b.time-a.time, 1e-6), 0, 1)
		local sample = a.pose:Lerp(b.pose, t)
		layer.camera.CFrame = sample
		layer.camera.FieldOfView = camera.FieldOfView
		local compensate = sample * pose:Inverse()
		for part, entry in self.active do
			local copy = entry.copies[i]
			if entry.mode == "MotionBlurFixed" then
				copy.CFrame = compensate * part.CFrame
			elseif entry.mode == "MotionBlurDynamic" then
				local from, to = a.moving[part], b.moving[part]
				copy.CFrame = if from and to and (from.Position-to.Position).Magnitude < 40
					then from:Lerp(to, t) else part.CFrame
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
	table.clear(self.active)
	table.clear(self.parts)
	table.clear(self.history)
end

return Blur