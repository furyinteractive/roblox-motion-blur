-- The seat stays at the starting grid while the client runs the visual demo.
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

local driver
seat:GetPropertyChangedSignal("Occupant"):Connect(function()
	local previous = driver
	driver = seat.Occupant
	prompt.Enabled = not driver
	if previous and previous.Parent and previous.Health > 0 and previous.RootPart then
		previous.Parent:PivotTo(seat.CFrame*CFrame.new(-6,2,0))
		previous.RootPart.AssemblyLinearVelocity = Vector3.zero
	end
end)

