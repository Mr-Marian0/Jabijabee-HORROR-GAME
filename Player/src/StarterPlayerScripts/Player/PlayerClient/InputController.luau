-- InputController (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > InputController
--
-- Merges every input device into two values the rest of the controller uses:
--   GetMoveVector()      -> Vector2 (X = right, Y = forward), magnitude <= 1
--   ConsumeLookDelta(dt) -> Vector2 in degrees (X = turn right, Y = look up)
--
-- Keyboard / gamepad movement, run and jump come from the Input Action System
-- (ReplicatedStorage > Inputs > PlayerControls). Mouse look polls
-- UserInputService:GetMouseDelta() while the mouse is locked. Touch comes
-- from MobileJoystick. Keyboard and touch feed the same move vector.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InputController = {}
InputController.__index = InputController

function InputController.new(config, mobileJoystick)
	local self = setmetatable({}, InputController)

	self._config = config
	self._mobile = mobileJoystick
	self._connections = {} :: { RBXScriptConnection }
	self._jumpQueued = false
	self._mouseLockOverride = true -- other systems (menus) can turn this off

	local context = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("PlayerControls") :: InputContext
	self._context = context
	self._moveAction = context:WaitForChild("Move") :: InputAction
	self._lookAction = context:WaitForChild("Look") :: InputAction
	self._jumpAction = context:WaitForChild("Jump") :: InputAction
	self._runAction = context:WaitForChild("Run") :: InputAction
	context.Enabled = true

	-- Touch binding for the optional on-screen jump button.
	if mobileJoystick.JumpButton then
		local touchBinding = self._jumpAction:FindFirstChild("TouchBinding") :: InputBinding?
		if touchBinding then
			touchBinding.UIButton = mobileJoystick.JumpButton
		end
	end

	table.insert(
		self._connections,
		self._jumpAction.Pressed:Connect(function()
			self._jumpQueued = true
		end)
	)

	table.insert(
		self._connections,
		UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			self:_applyPreferredInput()
		end)
	)
	self:_applyPreferredInput()

	return self
end

function InputController:_isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

function InputController:_applyPreferredInput()
	self._mobile:SetEnabled(self:_isTouch())
end

-- Lets future systems (pause menu, notes, keypads) free the cursor.
function InputController:SetMouseLocked(locked: boolean)
	self._mouseLockOverride = locked
end

-- Called once per frame before reading input.
function InputController:Update()
	-- "UIBlocking" (LocalPlayer attribute) is set by full-screen UI such as
	-- the main menu, intro and tutorial: the cursor is freed for buttons.
	local wantsLock = self._config.LockMouse
		and self._mouseLockOverride
		and not self:_isTouch()
		and not GuiService.MenuIsOpen
		and not Players.LocalPlayer:GetAttribute("UIBlocking")

	if wantsLock then
		if UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		end
		UserInputService.MouseIconEnabled = false
	else
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		UserInputService.MouseIconEnabled = true
	end
end

function InputController:GetMoveVector(): Vector2
	local move = self._moveAction:GetState() :: Vector2
	move += self._mobile:GetVector()
	-- Normalise so diagonals (W+D, or stick + keys) are never faster.
	if move.Magnitude > 1 then
		move = move.Unit
	end
	return move
end

function InputController:ConsumeLookDelta(dt: number): Vector2
	local config = self._config
	local x, y = 0, 0

	-- Mouse (only meaningful while locked).
	if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
		local mouseDelta = UserInputService:GetMouseDelta()
		x += mouseDelta.X * config.MouseSensitivity
		y -= mouseDelta.Y * config.MouseSensitivity
	end

	-- Touch drag on the right side of the screen.
	local touchDelta = self._mobile:ConsumeLookDelta()
	x += touchDelta.X * config.MobileSensitivity
	y -= touchDelta.Y * config.MobileSensitivity

	-- Gamepad right stick (rate based, so scale by dt).
	local stick = self._lookAction:GetState() :: Vector2
	x += stick.X * config.GamepadSensitivity * dt
	y += stick.Y * config.GamepadSensitivity * dt

	if config.InvertY then
		y = -y
	end
	return Vector2.new(x, y)
end

-- Shift / gamepad left-stick click (held), or the mobile RUN button.
function InputController:IsRunHeld(): boolean
	return self._runAction:GetState() == true or self._mobile:IsRunActive()
end

-- Turns the mobile RUN toggle off (e.g. when you stop moving or run dry).
function InputController:CancelRunToggle()
	self._mobile:SetRunActive(false)
end

function InputController:ConsumeJump(): boolean
	local queued = self._jumpQueued
	self._jumpQueued = false
	return queued
end

function InputController:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self._context.Enabled = false
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
end

return InputController
