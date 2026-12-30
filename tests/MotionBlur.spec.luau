-- Run with the renderer and a workspace containing no other blur targets.
return function(Blur, root)
	local camera = {CFrame = CFrame.identity, FieldOfView = 90, ViewportSize = Vector2.new(1600,1000)}
	local part = Instance.new("Part")
	part.Anchored = true
	part.Size = Vector3.new(1,1,1)
	part.Parent = root
	local blur = Blur.new(8)
	blur.hybrid = false
	blur.shutter = .02
	local entry = {mode = "MotionBlurDynamic", copies = {}, visible = 0, range = 105}
	blur.parts[part] = entry
	blur.dirty = false

	local function step(cam, x, y)
		camera.CFrame = CFrame.new(cam,0,0)
		part.CFrame = CFrame.new(x,y,-50)
		blur:Step(.01,camera)
		return #blur.folder:GetChildren()
	end

	assert(step(0,0,0) == 0)
	assert(step(1,1,0) == 0, "matched translation")
	blur:Reset()
	step(0,0,0)
	step(0,.5,0)
	assert(step(0,.5,.5) == 7, "two five-pixel segments")
	local first = entry.copies[1]
	assert(math.abs(first.Position.X-.5) < .001, "follow the corner")
	assert(math.abs(entry.copies[7].Position.Y) < .001)
	assert(first.Anchored and not first.CanQuery and not first.CanTouch and not first.CanCollide)
	local function transmission()
		local value = 1
		for _,copy in blur.folder:GetChildren() do value *= copy.Transparency end
		return value
	end
	local originalTransmission = transmission()
	blur:SetSamples(2)
	blur:Draw(camera)
	assert(#blur.folder:GetChildren() == 2 and math.abs(transmission()-originalTransmission) < .0001)
	blur:SetSamples(8)
	blur:Reset()
	entry.mode = "MotionBlurStatic"
	step(0,0,0)
	assert(step(.1,0,0) == 2, "short camera translation")
	assert(entry.copies[1] == first and first.Position.X > 0)
	assert(step(50,0,0) == 0, "camera cut")
	blur:Reset()
	blur.shutter = .005
	step(0,0,0)
	step(.4,0,0)
	assert(math.abs(entry.endpoint.X-.2) < .001, "fractional shutter")
	blur:Reset()
	blur.shutter = .02
	entry.mode = "MotionBlurDynamic"
	step(0,0,0)
	local relative = part.CFrame
	camera.CFrame = CFrame.Angles(0,.1,0)
	part.CFrame = camera.CFrame*relative
	blur:Step(.01,camera)
	assert(#blur.folder:GetChildren() == 0, "matched rotation")
	part.CFrame *= CFrame.Angles(0,0,.4)
	blur:Step(.01,camera)
	assert(#blur.folder:GetChildren() > 0, "rotation about a stationary center")
	blur:Reset()
	blur.hybrid = true
	step(0,0,0)
	step(.2,.7,0)
	assert(step(.4,.4,0) > 0, "relative motion reverses")
	assert(first.Position.X > .4 and first.Size.X > 1)
	part.LocalTransparencyModifier = 1
	assert(step(.4,.6,0) == 0)
	blur:Destroy()
	part:Destroy()
end
