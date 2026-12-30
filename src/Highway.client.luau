local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local player = game.Players.LocalPlayer
local ui = player:WaitForChild("PlayerGui")
local Blur = require(script.Parent:WaitForChild("MotionBlur"))
local rgb, v, cf, rot = Color3.fromRGB, Vector3.new, CFrame.new, CFrame.Angles
local dark, steel, white, amber = rgb(21,27,38), rgb(132,150,163), rgb(235,238,224), rgb(255,166,38)
local neon = Enum.Material.Neon
local scene = Instance.new("Folder")
scene.Name = "HighwayDemo"
scene.Parent = workspace
local function model(name, tag)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = scene
	m:AddTag("MotionBlur" .. tag)
	return m
end
local function block(parent, size, pose, color, material)
	local p = Instance.new("Part")
	p.Size, p.CFrame, p.Color = size, pose, color
	p.Anchored, p.CanCollide, p.CastShadow = true, false, false
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local road = model("Expressway", "Static")
local city = model("Skyline", "Excluded")

local length = 720
for z = 0, -length-240, -48 do
	block(road,v(42,1,48),cf(0,-0.5,z),rgb(58,64,74),Enum.Material.Asphalt)
	for _, side in {-1,1} do
		for _, dz in {-12,12} do
			block(road,v(.25,.03,10),cf(side*6,.02,z+dz),white)
		end
		block(road,v(.32,.03,48),cf(side*18,.02,z),amber)
		for dz = -16,16,16 do
			block(road,v(.65,.06,2.6),cf(side*19,.04,z+dz),amber,neon)
		end
		block(road,v(.32,16,.32),cf(side*20,8,z),dark):SetAttribute("MotionRibbon",true)
		block(road,v(6,.28,.55),cf(side*17.2,16,z),dark)
		block(road,v(3,.14,.45),cf(side*15.7,15.79,z),white,neon)
		local rng = Random.new(312 + z % length + side)
		local h = rng:NextInteger(12,86)
		local x = side*rng:NextInteger(1060,1130)
		block(city,v(38,h+80,42),cf(x,h/2-40,z),rgb(86,109,134))
		for y = 4,h,6 do
			block(city,v(38.2,1.8,42.2),cf(x,y,z),rgb(147,178,199))
		end
	end
	if z % 240 == 0 then
		block(road,v(41,.7,.7),cf(0,15,z),dark)
		block(road,v(17,4,.5),cf(-4,15,z+.65),rgb(0,103,102))
		for _,x in {-9,-4,1} do
			block(road,v(.24,2,.1),cf(x,15,z+.95),white)
			for _,s in {-1,1} do
				block(road,v(.24,1.1,.1),cf(x+s*.36,15.65,z+.95)*rot(0,0,s*.78),white)
			end
		end
	end
end

local function vehicle(name, paint, hero)
	local m = model(name, hero and "Fixed" or "Dynamic")
	local function body(size, pose, color, material)
		return block(m,size,pose,color,material)
	end
	m.PrimaryPart = body(v(6.4,1.35,11.8),cf(0,1.55,0),paint)
	body(v(6.5,.4,12),cf(0,.85,0),dark)
	body(v(5.35,1.07,5.8),cf(0,2.64,.15),dark)
	body(v(5.15,.16,4),cf(0,3.23,.15),paint)
	for _,s in {-1,1} do
		body(v(5.3,.2,1.8),cf(0,2.72,s*2.86)*rot(s*.68,0,0),dark)
		body(v(2.35,.24,.12),cf(s*1.78,1.8,-5.94),white,neon):SetAttribute("StreakFacing","Front")
		for _,z in {-3.75,3.75} do
			body(v(.65,2.05,2.05),cf(s*3.02,1.04,z),dark).Shape = Enum.PartType.Cylinder
			body(v(.08,1.27,1.27),cf(s*3.36,1.04,z),steel).Shape = Enum.PartType.Cylinder
		end
		if hero then
			body(v(.14,.65,.36),cf(s*2,2.5,5.25),dark)
			body(v(.12,.46,1.1),cf(s*3.4,2.88,5.25),paint)
			body(v(.76,.32,.53),cf(s*3.36,2.46,-1.9),paint)
			body(v(.72,.35,.22),cf(s*2.32,.92,6),steel)
		end
	end
	if hero then body(v(6.8,.15,1),cf(0,2.85,5.25),dark) end
	body(v(6.15,.69,.14),cf(0,1.75,5.92),dark)
	body(v(5.95,.17,.13),cf(0,1.84,6.01),rgb(255,24,9),neon):SetAttribute("StreakFacing","Rear")
	body(v(1.38,.42,.12),cf(0,1.31,6.04),white)
	return m
end
local car = vehicle("PlayerGT",rgb(238,51,21),true)
car:RemoveTag("MotionBlurFixed")
car:AddTag("MotionBlurDynamic")
local traffic = {}
for i,color in {white,amber,rgb(32,111,201),steel} do
	traffic[i] = vehicle("Traffic"..i,color,false)
end
local plate = workspace:WaitForChild("Baseplate")
local spawnPad = workspace:WaitForChild("SpawnLocation")
spawnPad:AddTag("MotionBlurStatic")
local origin = cf(spawnPad.Position.X,plate.Position.Y+plate.Size.Y/2+.08,spawnPad.Position.Z-24)
for _,m in {road,city} do m:PivotTo(origin*m:GetPivot()) end
-- Flush markers trace a large circuit on the open pad.
for side = -1,1,2 do
	for n = -720,720,32 do
		for _,pose in {cf(side*720,0,n), cf(n,0,side*720)*rot(0,math.pi/2,0)} do
			block(road,v(.65,.08,14),pose,white)
			block(road,v(1.5,.08,5),pose*cf(side*14,0,0),amber,neon)
		end
	end
end
local seat = workspace:WaitForChild("HighwayDriverSeat")
local controls = seat:WaitForChild("Controls")
local snapshots = seat:WaitForChild("Motion")
local bufferFrames = {}
local function park()
	table.clear(bufferFrames)
	car:PivotTo(seat.CFrame*cf(0,.30,0))
	car.PrimaryPart.CanCollide = true
end
park()
for i,m in traffic do
	m:PivotTo(origin*cf(if i%2==0 then 12 else -12,1.55,-190*i))
end
local camera = workspace.CurrentCamera
local blur = Blur.new(ui,8)
local driver, previousFov
local hud = Instance.new("ScreenGui")
hud.Name = "HighwayControls"
hud.ResetOnSpawn = false
hud.Enabled = false
hud.Parent = ui
local label = Instance.new("TextLabel")
label.AnchorPoint = Vector2.new(.5,1)
label.Position = UDim2.new(.5,0,1,-22)
label.Size = UDim2.new(.94,0,0,72)
local constraint = Instance.new("UISizeConstraint")
constraint.MaxSize = Vector2.new(580,72)
constraint.Parent = label
label.Font = Enum.Font.Code
label.TextSize = 15
label.TextColor3 = white
label.BackgroundColor3 = dark
label.BackgroundTransparency = .12
label.BorderSizePixel = 0
label.Parent = hud
Instance.new("UICorner",label)
local heldPose = camera.CFrame
local frozen, pan, speed = false, false, 0
local elapsed, fps, orbit = 0, 60, 0
local gas, wheel, sent = 0, 0, 0
local function sendControls(reset)
	local function down(key)
		return if not Input:GetFocusedTextBox() and Input:IsKeyDown(key) then 1 else 0
	end
	local g = down(Enum.KeyCode.W)-down(Enum.KeyCode.S)
	local w = down(Enum.KeyCode.A)-down(Enum.KeyCode.D)
	if reset or g ~= gas or w ~= wheel or os.clock()-sent > .2 then
		gas, wheel, sent = g, w, os.clock()
		controls:FireServer(gas,wheel,frozen,reset == true)
	end
end

-- Interpolate timestamped server poses so the network cadence never sets
-- the camera cadence. Extrapolate only briefly if a packet arrives late.
snapshots.OnClientEvent:Connect(function(time, pose, velocity)
	local prev = bufferFrames[#bufferFrames]
	if prev and time <= prev.time then return end
	if prev and (pose.Position-prev.pose.Position).Magnitude > 45 then table.clear(bufferFrames) end
	table.insert(bufferFrames,{time=time,pose=pose,speed=velocity})
	if #bufferFrames > 12 then table.remove(bufferFrames,1) end
end)
local function vehiclePose()
	local time = workspace:GetServerTimeNow()-.065
	while #bufferFrames > 1 and bufferFrames[2].time <= time do table.remove(bufferFrames,1) end
	local a,b = bufferFrames[1],bufferFrames[2]
	if not a then return seat.CFrame,0 end
	if b then
		local t = math.clamp((time-a.time)/(b.time-a.time),0,1)
		return a.pose:Lerp(b.pose,t),a.speed+(b.speed-a.speed)*t
	end
	return a.pose*cf(0,0,-a.speed*math.clamp(time-a.time,0,.05)),a.speed
end
local shutters = {0.008,0.016,0.032,0.064}
local index = 2
local whipStart
local hidden = {}
local function trackCharacter(character)
	if not driver then character:AddTag("MotionBlurFixed") end
	local function invalidate(child)
		if child:IsA("BasePart") then blur.dirty = true end
	end
	character.DescendantAdded:Connect(invalidate)
	character.DescendantRemoving:Connect(invalidate)
	blur:Reset()
end
player.CharacterAdded:Connect(trackCharacter)
if player.Character then trackCharacter(player.Character) end

local function leave()
	if not driver then return end
	local humanoid = driver
	driver = nil
	frozen = false
	car:RemoveTag("MotionBlurFixed")
	car:AddTag("MotionBlurDynamic")
	if player.Character then player.Character:AddTag("MotionBlurFixed") end
	blur:Reset()
	hud.Enabled = false
	camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Custom
	camera.FieldOfView = previousFov
	if humanoid.Parent and humanoid.Health > 0 then
		camera.CameraSubject = humanoid
	end
	for part, value in hidden do
		if part.Parent then part.LocalTransparencyModifier = value end
	end
	table.clear(hidden)
	park()
end

seat:GetPropertyChangedSignal("Occupant"):Connect(function()
	local occupant = seat.Occupant
	if not occupant then leave() return end
	if occupant.Parent ~= player.Character or driver then return end
	driver = occupant
	occupant.Parent:RemoveTag("MotionBlurFixed")
	car:RemoveTag("MotionBlurDynamic")
	car:AddTag("MotionBlurFixed")
	blur:Reset()
	car.PrimaryPart.CanCollide = false
	previousFov = workspace.CurrentCamera.FieldOfView
	for _,part in occupant.Parent:GetDescendants() do
		if part:IsA("BasePart") or part:IsA("Decal") then
			hidden[part] = part.LocalTransparencyModifier
			part.LocalTransparencyModifier = 1
		end
	end
	frozen, pan, whipStart = false, false, nil
	orbit, speed, sent = 0, 0, -1
	hud.Enabled = true
end)
player.CharacterRemoving:Connect(function(character)
	leave()
	character:RemoveTag("MotionBlurFixed")
	blur:Reset()
end)
local function smooth(t)
	t = math.clamp(t, 0, 1)
	return t*t*(3-2*t)
end

-- Sweep around the car, hold briefly, then ease back. Alternate sides.
local function whipAngle()
	if not whipStart then return 0 end
	local age = elapsed - whipStart
	local phase = age % 2
	local side = if age % 4 < 2 then 1 else -1
	return side * math.rad(65) * (smooth(phase/.24) - smooth((phase-.42)/.38))
end

Input.InputBegan:Connect(function(input, consumed)
	if consumed then return end
	local key = input.KeyCode
	if not driver and key ~= Enum.KeyCode.B and key ~= Enum.KeyCode.H
		and key ~= Enum.KeyCode.N and key ~= Enum.KeyCode.T then return end
	if frozen and key ~= Enum.KeyCode.P and key ~= Enum.KeyCode.B and key ~= Enum.KeyCode.N and key ~= Enum.KeyCode.H then return end
	if key == Enum.KeyCode.H then
		blur.hybrid = not blur.hybrid
		if frozen then blur:Draw(camera) end
	elseif key == Enum.KeyCode.B then
		blur.enabled = not blur.enabled
		if frozen then blur:Draw(camera) end
	elseif key == Enum.KeyCode.P then
		frozen = not frozen
		sent = -1
		sendControls(false)
	elseif key == Enum.KeyCode.R then
		sendControls(true)
	elseif key == Enum.KeyCode.N then
		blur:SetSamples(blur.samples % 16 + 4)
		if frozen then blur:Draw(camera) end
	elseif key == Enum.KeyCode.C then
		pan = not pan
		whipStart = nil
	elseif key == Enum.KeyCode.V then
		whipStart = if whipStart then nil else elapsed
		pan = false
	elseif key == Enum.KeyCode.T then
		index = index % #shutters + 1
		blur.shutter = shutters[index]
	end
end)
RunService:BindToRenderStep("HighwayDemo",Enum.RenderPriority.Camera.Value+1,function(dt)
	local current = workspace.CurrentCamera
	if not current then return end
	if current ~= camera then
		camera = current
		blur:Reset()
	end
	if not frozen then
		elapsed += dt
		for i,m in traffic do
			local z = -((elapsed*(if i%2==0 then 88 else 63) + 190*i) % 944)
			m:PivotTo(origin*cf(if i%2==0 then 12 else -12,1.55,z))
		end
	end
	if not driver then
		local pose = if seat.Occupant then vehiclePose() else seat.CFrame
		car:PivotTo(pose*cf(0,.3,0))
		-- Sample Roblox's regular camera after its update without taking control.
		blur.strength = 1
		blur:Step(dt,camera)
		return
	end
	if driver.Health <= 0 or seat.Occupant ~= driver then leave() return end
	sendControls(false)
	fps += (1/math.max(dt,.001)-fps)*math.min(dt*3,1)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = 67
	if frozen then
		camera.CFrame = heldPose
		camera.Focus = car:GetPivot()
	else
		local pose, velocity = vehiclePose()
		speed = velocity
		local chassis = pose*cf(0,.30,0)
		car:PivotTo(chassis)
		local target = if pan then math.sin(elapsed*1.5)*.48 else whipAngle()
		local previous = orbit
		orbit += (target-orbit)*(1-math.exp(-18*dt))
		local rate = math.abs(orbit-previous)/math.max(dt,.001)
		heldPose = chassis * rot(0,orbit,0)
			* CFrame.lookAt(v(0,5.75,17),v(0,.45,-10)) * rot(0,0,-orbit*.045)
		camera.CFrame = heldPose
		camera.Focus = car:GetPivot()
		blur.strength = 1/(1+rate*2.5)
		blur:Step(dt,camera)
	end
	local mode = if whipStart then "WHIP" elseif pan then "PAN" else "CHASE"
	label.Text = string.format("%s   %d ms   %.0f studs/s   %.0f fps   %s%s\n[B] blur  [H] hybrid  [N] samples  [T] shutter  [P] freeze\n[WASD] drive  [R] reset  [V] whip  [C] pan  [Space] exit",
		if blur.enabled then (if blur.hybrid then "HYBRID " else "CAMERAS ")..blur.samples else "BLUR OFF",blur.shutter*1000,speed,fps,mode,if frozen then " / FROZEN" else "")
end)