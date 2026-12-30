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

local length = 960
for z = 144, -length-480, -48 do
	block(road,v(42,1,48),cf(0,-0.5,z),rgb(58,64,74),Enum.Material.Asphalt)
	for _, side in {-1,1} do
		for _, dz in {-12,12} do
			block(road,v(.25,.03,10),cf(side*6,.02,z+dz),white)
		end
		block(road,v(.32,.03,48),cf(side*18,.02,z),amber)
		block(road,v(1.4,2.4,48),cf(side*20,1.2,z),steel)
		block(road,v(1.55,.22,48),cf(side*20,2.4,z),white)
		for dz = -20,20,8 do
			block(road,v(.12,.38,1.8),cf(side*19.25,1.65,z+dz),amber,neon)
		end
		block(road,v(.32,16,.32),cf(side*20,10,z),dark)
		block(road,v(6,.28,.55),cf(side*17.2,18,z),dark)
		block(road,v(3,.14,.45),cf(side*15.7,17.79,z),white,neon)
		local rng = Random.new(312 + z % length + side)
		local h = rng:NextInteger(12,86)
		local x = side*rng:NextInteger(68,150)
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
		body(v(2.35,.24,.12),cf(s*1.78,1.8,-5.94),white,neon)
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
	body(v(5.95,.17,.13),cf(0,1.84,6.01),rgb(255,24,9),neon)
	body(v(1.38,.42,.12),cf(0,1.31,6.04),white)
	return m
end
local car = vehicle("PlayerGT",rgb(238,51,21),true)
local traffic = {}
for i,color in {white,amber,rgb(32,111,201),steel} do
	traffic[i] = vehicle("Traffic"..i,color,false)
end
local origin = cf(0,500,0)
for _,m in {road,city} do m:PivotTo(origin*m:GetPivot()) end
local camera = workspace.CurrentCamera
camera.CameraType = Enum.CameraType.Scriptable
camera.FieldOfView = 67
local blur = Blur.new(ui)
local hud = Instance.new("ScreenGui")
hud.Name = "HighwayControls"
hud.ResetOnSpawn = false
hud.Parent = ui
local label = Instance.new("TextLabel")
label.AnchorPoint = Vector2.new(.5,1)
label.Position = UDim2.new(.5,0,1,-22)
label.Size = UDim2.new(.94,0,0,52)
local constraint = Instance.new("UISizeConstraint")
constraint.MaxSize = Vector2.new(580,52)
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
local frozen, pan, speed = false, false, 170
local distance, elapsed, fps = 0, 0, 60
local shutters = {0.008,0.016,0.032,0.064}
local index = 2
Input.InputBegan:Connect(function(input, consumed)
	if consumed then return end
	local key = input.KeyCode
	if frozen and key ~= Enum.KeyCode.P and key ~= Enum.KeyCode.B then return end
	if key == Enum.KeyCode.B then
		blur.enabled = not blur.enabled
		if frozen then blur:Draw(camera) end
	elseif key == Enum.KeyCode.P then
		frozen = not frozen
	elseif key == Enum.KeyCode.C then pan = not pan
	elseif key == Enum.KeyCode.T then
		index = index % #shutters + 1
		blur.shutter = shutters[index]
	elseif key == Enum.KeyCode.W then speed = math.min(300,speed+25)
	elseif key == Enum.KeyCode.S then speed = math.max(0,speed-25)
	end
end)
RunService:BindToRenderStep("HighwayDemo",Enum.RenderPriority.Camera.Value+1,function(dt)
	fps += (1/math.max(dt,.001)-fps)*math.min(dt*3,1)
	camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = 67
	if frozen then
		camera.CFrame = heldPose
		camera.Focus = car:GetPivot()
	else
		elapsed += dt
		distance += dt*speed
		local z = -(distance % length)
		local x = 2.5*math.sin(distance*.013)
		car:PivotTo(origin*cf(x,1.55,z)*rot(0,-.032*math.cos(distance*.013),0))
		for i,m in traffic do
			local offset = ((distance - elapsed*(if i%2==0 then 88 else 63) + (i-1)*102 + 105) % 420) - 160
			m:PivotTo(origin*cf(if i%2==0 then 12 else -12,1.55,z+offset))
		end
		local swing = if pan then math.sin(elapsed*2)*10 else 0
		local eye = v(x*.8+swing,7.3,z+17)
		heldPose = origin*CFrame.lookAt(eye,v(x,2,z-10))
		camera.CFrame = heldPose
		camera.Focus = car:GetPivot()
		blur:Step(dt,camera)
	end
	label.Text = string.format("%s    %d ms    %d studs/s    %.0f fps    %s\n[B] blur   [T] shutter   [W/S] speed   [C] pan   [P] freeze",
		if blur.enabled then "4 SAMPLES" else "BLUR OFF",blur.shutter*1000,speed,fps,if frozen then "FROZEN" else "LIVE")
end)