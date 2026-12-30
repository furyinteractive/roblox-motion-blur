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
	local slices = step(0,.5,.5)
	assert(slices == 6, "projected diameter limits the corner to six samples")
	local first = entry.copies[1]
	assert(math.abs(first.Position.X-.5) < .001, "follow the corner")
	assert(math.abs(entry.copies[slices].Position.Y) < .001)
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
	-- Reproduce the high-speed highway case with a thin roadside post.
	blur:Reset()
	blur.hybrid = false
	blur:SetSamples(16)
	blur.shutter = .064
	entry.mode = "MotionBlurStatic"
	part.Size = Vector3.new(.32,16,.32)
	part.LocalTransparencyModifier = .2
	local function drive(i)
		camera.CFrame = CFrame.new(0,0,-155*i/137)
		part.CFrame = CFrame.new(20,0,-30)
		blur:Step(1/137,camera)
	end
	for i = 0,10 do drive(i) end
	local long = entry.endpoint.Z-part.Position.Z
	assert(long < -6, "long shutter should cover more than six studs of travel")
	assert(first.Size.Z > part.Size.Z, "clones mode sweeps between samples")
	assert(math.abs(part.LocalTransparencyModifier-.2) < .001, "preserve existing local fades")
	local function checkStrip()
		local edge = part.Position
		local previous = 0
		for i = 1,entry.visible do
			local copy = entry.copies[i]
			assert(copy.Transparency > previous, "older slices should be fainter")
			previous = copy.Transparency
			local half = copy.CFrame.ZVector*(copy.Size.Z*.5)
			assert(copy.Size.X < .01, "thin sweep must not stack box silhouettes")
			assert((copy.Position-half-edge).Magnitude < .001, "gap or overlap in post trail")
			edge = copy.Position+half
		end
		assert(1-previous < .05*(1-first.Transparency), "tail fades almost completely")
		assert((edge-entry.endpoint.Position).Magnitude < .001, "preserve shutter length")
	end
	checkStrip()
	part.LocalTransparencyModifier = 0
	blur.hybrid = true
	blur:Draw(camera)
	checkStrip()
	assert(first.Transparency < .25, "long trails must retain a dark leading edge")
	assert(part.Transparency == 0 and part.LocalTransparencyModifier == 0)
	part.LocalTransparencyModifier = .2
	blur.hybrid = false
	blur.shutter = .016
	blur:Draw(camera)
	assert(math.abs(entry.endpoint.Z-part.Position.Z) < math.abs(long)*.5)
	blur.maxClones = 3
	blur:Draw(camera)
	assert(#blur.folder:GetChildren() == 3)
	blur.enabled = false
	blur:Draw(camera)
	assert(math.abs(part.LocalTransparencyModifier-.2) < .001)
	blur.enabled = true
	drive(11)
	part.LocalTransparencyModifier = .45
	blur:Reset()
	assert(math.abs(part.LocalTransparencyModifier-.45) < .001, "respect external transparency changes")
	-- Sweep across the former six-pixel and two-width cutoffs in both directions.
	blur:SetSamples(8)
	blur.maxClones = 8
	blur.shutter = .01
	part.LocalTransparencyModifier = 0
	-- Follow a roadside post through the tracking boundary. The live post
	-- must remain opaque even on the frame when the first clone appears.
	local previousOpacity = 0
	for z = 106,78,-1 do
		camera.CFrame = CFrame.new(0,0,z)
		part.CFrame = CFrame.new(20,0,0)
		blur:Step(.01,camera)
		assert(part.LocalTransparencyModifier == 0 and part.Transparency == 0)
		local opacity = if entry.visible == 0 then 0 else 1-first.Transparency
		assert(math.abs(opacity-previousOpacity) < .12, "trail popped at tracking boundary")
		previousOpacity = opacity
	end
	assert(previousOpacity > .1, "tracking boundary test must reach visible blur")
	-- The gantry panel must still occlude its support throughout the exposure.
	blur:Reset()
	part.Size = Vector3.new(17,4,.5)
	step(0,0,0)
	assert(step(2,0,0) > 0)
	assert(part.LocalTransparencyModifier == 0 and part.Transparency == 0)
	part.Size = Vector3.new(.32,16,.32)
	for _,direction in {1,-1} do
		local previousWidth
		for j = 1,48 do
			blur:Reset()
			local travel = (if direction == 1 then j else 49-j)*.02
			step(0,0,0)
			step(travel,0,0)
			if entry.visible == 0 then continue end
			local width = first.Size.X
			if previousWidth then
				assert(math.abs(width-previousWidth) < .04, "post width popped during transition")
			end
			previousWidth = width
		end
	end
	-- A painted line receding along its own axis should stay on the ground.
	blur:Reset()
	part.Size = Vector3.new(.25,.03,10)
	for i = 0,1 do
		camera.CFrame = CFrame.new(0,6,-i)*CFrame.Angles(-.155,0,0)
		part.CFrame = CFrame.new(6,0,-30)
		blur:Step(.01,camera)
	end
	assert(entry.visible > 0 and first.Size.Y < .04 and first.Size.Z >= 10)
	blur:Reset()
	part.LocalTransparencyModifier = .45
	part.Size = Vector3.new(.32,16,.32)
	drive(12)
	drive(13)
	blur:Destroy()
	assert(math.abs(part.LocalTransparencyModifier-.45) < .001)
	part:Destroy()
end
