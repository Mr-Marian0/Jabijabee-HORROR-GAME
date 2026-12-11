-- MobileJoystick (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > MobileJoystick
--
-- Builds the touch UI at runtime:
--   * JoystickZone (lower-left): a floating analog stick (base + knob)
--   * LookZone (right side): drag to rotate the camera
--   * RunButton (bottom-right): toggles running (or hold, see Configuration)
-- Each zone tracks its own touch (by InputObject), so one thumb can move
-- while the other looks around without either stealing the other's input.

local UserInputService = game:GetService("UserInputService")

local MobileJoystick = {}
MobileJoystick.__index = MobileJoystick

local function create(className: string, props: { [string]: any }, children: { Instance }?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if children then
		for _, child in children do
			child.Parent = instance
		end
	end
	return instance
end

local function toVector2(position: Vector3): Vector2
	return Vector2.new(position.X, position.Y)
end

function MobileJoystick.new(config, playerGui: PlayerGui)
	local self = setmetatable({}, MobileJoystick)

	self._config = config
	self._connections = {} :: { RBXScriptConnection }
	self._moveTouch = nil :: InputObject?
	self._lookTouch = nil :: InputObject?
	self._lookLastPosition = Vector2.zero
	self._pendingLook = Vector2.zero
	self._vector = Vector2.zero

	local opacity = math.clamp(config.JoystickOpacity, 0, 1)
	self._restPosition = UDim2.fromScale(0.3, 0.62)

	-- IgnoreGuiInset = false keeps GUI coordinates in the same space as
	-- InputObject.Position, so touch maths needs no inset correction.
	local gui = create("ScreenGui", {
		Name = "MobileControls",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
		Enabled = false,
	})

	local knob = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.42, 0.42),
		BackgroundColor3 = Color3.fromRGB(215, 210, 200),
		BackgroundTransparency = 1 - opacity,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, {
		create("UICorner", { CornerRadius = UDim.new(1, 0) }),
	})

	local base = create("Frame", {
		Name = "Base",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = self._restPosition,
		Size = UDim2.fromOffset(150, 150),
		BackgroundColor3 = Color3.fromRGB(10, 10, 10),
		BackgroundTransparency = 1 - opacity * 0.55,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, {
		create("UICorner", { CornerRadius = UDim.new(1, 0) }),
		create("UIStroke", {
			Color = Color3.fromRGB(215, 210, 200),
			Thickness = 2,
			Transparency = 1 - opacity * 0.7,
		}),
		knob,
	})

	local joystickZone = create("Frame", {
		Name = "JoystickZone",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(config.JoystickZoneWidth, config.JoystickZoneHeight),
		BackgroundTransparency = 1,
		Active = true, -- sink touches so they never reach the world
		ZIndex = 1,
	}, { base })

	local lookZone = create("Frame", {
		Name = "LookZone",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromScale(1 - config.LookZoneStart, 1),
		BackgroundTransparency = 1,
		Active = true,
		ZIndex = 1,
	})

	joystickZone.Parent = gui
	lookZone.Parent = gui

	self.Gui = gui
	self._base = base
	self._knob = knob
	self._zone = joystickZone
	self._lookZone = lookZone

	-- Optional jump button, only when jumping is enabled.
	if config.JumpEnabled then
		self.JumpButton = create("ImageButton", {
			Name = "JumpButton",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -40, 1, -40),
			Size = UDim2.fromOffset(80, 80),
			BackgroundColor3 = Color3.fromRGB(10, 10, 10),
			BackgroundTransparency = 1 - opacity * 0.55,
			AutoButtonColor = false,
			ZIndex = 4,
		}, {
			create("UICorner", { CornerRadius = UDim.new(1, 0) }),
			create("UIStroke", {
				Color = Color3.fromRGB(215, 210, 200),
				Thickness = 2,
				Transparency = 1 - opacity * 0.7,
			}),
		})
		self.JumpButton.Parent = gui
	end

	-- RUN button (bottom-right, left of the jump button when that exists).
	-- Toggle by default; hold-to-run when MobileRunToggle = false.
	self._runActive = false
	local runOffsetX = if config.JumpEnabled then -140 else -40
	local runButton = create("TextButton", {
		Name = "RunButton",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, runOffsetX, 1, -40),
		Size = UDim2.fromOffset(76, 76),
		BackgroundColor3 = Color3.fromRGB(10, 10, 10),
		BackgroundTransparency = 1 - opacity * 0.55,
		AutoButtonColor = false,
		Text = "RUN",
		TextColor3 = Color3.fromRGB(215, 210, 200),
		TextTransparency = 1 - opacity,
		FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold),
		TextSize = 14,
		ZIndex = 4,
	}, {
		create("UICorner", { CornerRadius = UDim.new(1, 0) }),
		create("UIStroke", {
			Name = "Stroke",
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = Color3.fromRGB(215, 210, 200),
			Thickness = 2,
			Transparency = 1 - opacity * 0.7,
		}),
	})
	runButton.Parent = gui
	self.RunButton = runButton
	self._runIdleTransparency = 1 - opacity * 0.55
	self._runActiveTransparency = 1 - opacity * 0.9

	if config.MobileRunToggle then
		table.insert(
			self._connections,
			runButton.Activated:Connect(function()
				self:SetRunActive(not self._runActive)
			end)
		)
	else
		table.insert(
			self._connections,
			runButton.InputBegan:Connect(function(input: InputObject)
				if input.UserInputType == Enum.UserInputType.Touch then
					self:SetRunActive(true)
				end
			end)
		)
		table.insert(
			self._connections,
			runButton.InputEnded:Connect(function(input: InputObject)
				if input.UserInputType == Enum.UserInputType.Touch then
					self:SetRunActive(false)
				end
			end)
		)
	end

	-- Responsive sizing: joystick scales with the screen's shorter side.
	local function resize()
		local screen = gui.AbsoluteSize
		local shortSide = math.min(screen.X, screen.Y)
		local size = math.clamp(shortSide * config.JoystickSize, config.JoystickMinSize, config.JoystickMaxSize)
		base.Size = UDim2.fromOffset(size, size)
	end
	table.insert(self._connections, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize))

	table.insert(
		self._connections,
		joystickZone.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType ~= Enum.UserInputType.Touch or self._moveTouch then
				return
			end
			self._moveTouch = input
			if config.JoystickFloating then
				self:_placeBase(toVector2(input.Position))
			end
			self:_updateKnob(toVector2(input.Position))
		end)
	)

	table.insert(
		self._connections,
		lookZone.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType ~= Enum.UserInputType.Touch or self._lookTouch then
				return
			end
			self._lookTouch = input
			self._lookLastPosition = toVector2(input.Position)
		end)
	)

	-- Follow each tracked touch wherever it goes on screen, even after it
	-- leaves its starting zone.
	table.insert(
		self._connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			if input == self._moveTouch then
				self:_updateKnob(toVector2(input.Position))
			elseif input == self._lookTouch then
				local position = toVector2(input.Position)
				self._pendingLook += position - self._lookLastPosition
				self._lookLastPosition = position
			end
		end)
	)

	table.insert(
		self._connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input == self._moveTouch then
				self:_resetJoystick()
			elseif input == self._lookTouch then
				self._lookTouch = nil
			end
		end)
	)

	gui.Parent = playerGui
	resize()

	return self
end

function MobileJoystick:_placeBase(screenPosition: Vector2)
	local zone = self._zone
	local half = self._base.AbsoluteSize / 2
	local localPosition = screenPosition - zone.AbsolutePosition
	local maxX = math.max(half.X, zone.AbsoluteSize.X - half.X)
	local maxY = math.max(half.Y, zone.AbsoluteSize.Y - half.Y)
	local x = math.clamp(localPosition.X, half.X, maxX)
	local y = math.clamp(localPosition.Y, half.Y, maxY)
	self._base.Position = UDim2.fromOffset(x, y)
end

function MobileJoystick:_updateKnob(screenPosition: Vector2)
	local base = self._base
	local center = base.AbsolutePosition + base.AbsoluteSize / 2
	local radius = base.AbsoluteSize.X / 2
	if radius <= 0 then
		return
	end

	local offset = screenPosition - center
	if offset.Magnitude > radius then
		offset = offset.Unit * radius
	end
	self._knob.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)

	-- Normalised -1..1 with dead zone, rescaled so output starts at 0.
	local raw = offset / radius
	local magnitude = raw.Magnitude
	local deadZone = self._config.JoystickDeadZone
	if magnitude <= deadZone then
		self._vector = Vector2.zero
	else
		local scaled = math.min((magnitude - deadZone) / (1 - deadZone), 1)
		local direction = raw.Unit
		-- Screen Y grows downward; forward is up.
		self._vector = Vector2.new(direction.X, -direction.Y) * scaled
	end
end

function MobileJoystick:_resetJoystick()
	self._moveTouch = nil
	self._vector = Vector2.zero
	self._knob.Position = UDim2.fromScale(0.5, 0.5)
	self._base.Position = self._restPosition
end

-- Analog move input: X = right, Y = forward, magnitude 0..1.
function MobileJoystick:GetVector(): Vector2
	return self._vector
end

-- Pixels dragged in the look zone since the last call.
function MobileJoystick:ConsumeLookDelta(): Vector2
	local delta = self._pendingLook
	self._pendingLook = Vector2.zero
	return delta
end

function MobileJoystick:IsRunActive(): boolean
	return self._runActive and self.Gui.Enabled
end

function MobileJoystick:SetRunActive(active: boolean)
	if self._runActive == active then
		return
	end
	self._runActive = active
	self.RunButton.BackgroundTransparency = if active then self._runActiveTransparency else self._runIdleTransparency
	self.RunButton.BackgroundColor3 = if active then Color3.fromRGB(120, 25, 20) else Color3.fromRGB(10, 10, 10)
end

function MobileJoystick:SetEnabled(enabled: boolean)
	if self.Gui.Enabled == enabled then
		return
	end
	self.Gui.Enabled = enabled
	if not enabled then
		self:_resetJoystick()
		self._lookTouch = nil
		self._pendingLook = Vector2.zero
		self:SetRunActive(false)
	end
end

function MobileJoystick:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.Gui:Destroy()
end

return MobileJoystick
