-- Server-owned, flat-ground arcade driving. Only the seated player can send inputs.
local plate = workspace:WaitForChild("Baseplate")
local spawnPad = workspace:WaitForChild("SpawnLocation")
local seat = Instance.new("Seat")
seat.Name = "HighwayDriverSeat"
seat.Size = Vector3.new(2,.4,2)
seat.CFrame = CFrame.new(spawnPad.Position.X,plate.Position.Y+plate.Size.Y/2+1.33,spawnPad.Position.Z-18)
seat.Anchored = true
seat.Transparency = 1
seat.CanCollide = false
seat.CanTouch = false
seat.Parent = workspace

local mount = Instance.new("Attachment")
mount.Position = Vector3.new(0,3,0)
mount.Parent = seat
local prompt = Instance.new("ProximityPrompt")
prompt.ObjectText = "GT  /  Motion blur test"
prompt.ActionText = "Enter car"
prompt.MaxActivationDistance = 12
prompt.RequiresLineOfSight = false
prompt.Parent = mount
prompt.Triggered:Connect(function(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or not humanoid.RootPart or humanoid.Health <= 0 or humanoid.Sit or seat.Occupant then return end
	if (humanoid.RootPart.Position - mount.WorldPosition).Magnitude > prompt.MaxActivationDistance + 1 then return end
	seat:Sit(humanoid)
end)

local controls = Instance.new("RemoteEvent")
controls.Name = "Controls"
controls.Parent = seat
local snapshots = Instance.new("UnreliableRemoteEvent")
snapshots.Name = "Motion"
snapshots.Parent = seat
local driver
local throttle, turn, speed, steer, paused = 0, 0, 0, 0, false
local lastInput, lastUpdate = 0, 0
local start = seat.CFrame
local yaw = 0
local limit = plate.Size/2 - Vector3.new(11,0,11)
controls.OnServerEvent:Connect(function(player, gas, wheel, freeze, reset)
	if not driver or driver.Parent ~= player.Character then return end
	if not (gas == 0 or gas == 1 or gas == -1) or not (wheel == 0 or wheel == 1 or wheel == -1) then return end
	throttle, turn, paused = gas, wheel, freeze == true
	lastInput = os.clock()
	if reset == true then
		seat.CFrame = start
		speed, steer, yaw = 0, 0, 0
	end
end)
local function step(dt)
	local braking = speed*throttle < 0
	local target = if throttle > 0 then 185 elseif throttle < 0 then -55 else 0
	local rate = if braking then 155 elseif throttle == 0 then 34 else 76
	speed += math.clamp(target-speed,-rate*dt,rate*dt)
	steer += (turn-steer)*(1-math.exp(-10*dt))
	local angle = steer*math.clamp(speed/24,-1,1)*2.35/(1+math.abs(speed)/145)*dt
	local delta = CFrame.Angles(0,yaw+angle/2,0).LookVector*speed*dt
	yaw += angle
	local pos = seat.Position + delta - plate.Position
	local x = math.clamp(pos.X,-limit.X,limit.X)
	local z = math.clamp(pos.Z,-limit.Z,limit.Z)
	if x ~= pos.X or z ~= pos.Z then speed = 0 end
	seat.CFrame = CFrame.new(x+plate.Position.X,start.Y,z+plate.Position.Z)*CFrame.Angles(0,yaw,0)
end

game:GetService("RunService").Heartbeat:Connect(function(dt)
	if not driver then return end
	local now = os.clock()
	if now - lastInput > .6 then throttle, turn = 0, 0 end
	if not paused then
		local remaining = math.min(dt,.1)
		while remaining > 0 do
			local h = math.min(remaining,1/120)
			step(h)
			remaining -= h
		end
	end
	if now-lastUpdate >= 1/35 then
		lastUpdate = now
		snapshots:FireAllClients(workspace:GetServerTimeNow(),seat.CFrame,speed)
	end
end)
seat:GetPropertyChangedSignal("Occupant"):Connect(function()
	local previous = driver
	driver = seat.Occupant
	throttle, turn, speed, steer, paused = 0, 0, 0, 0, false
	prompt.Enabled = not driver
	if previous and previous.Parent and previous.Health > 0 and previous.RootPart then
		previous.Parent:PivotTo(seat.CFrame*CFrame.new(-6,2,0))
		previous.RootPart.AssemblyLinearVelocity = Vector3.zero
	end
end)




