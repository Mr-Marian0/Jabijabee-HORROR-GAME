-- PlayerClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient
-- Children: InputController, CameraController, CharacterController, MobileJoystick,
--           MovementState, StaminaBar, CameraEffects, BreathingAudio
--
-- Wires the modules together and runs them from ONE RenderStep binding.
-- Lives in StarterPlayerScripts, so it runs once per session and survives
-- respawns; only CharacterController is rebuilt per character, and the
-- stamina / effects / breathing state is reset on each spawn.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Configuration = require(ReplicatedStorage:WaitForChild("Player"):WaitForChild("Configuration"))
local InputController = require(script:WaitForChild("InputController"))
local CameraController = require(script:WaitForChild("CameraController"))
local CharacterController = require(script:WaitForChild("CharacterController"))
local MobileJoystick = require(script:WaitForChild("MobileJoystick"))
local MovementState = require(script:WaitForChild("MovementState"))
local StaminaBar = require(script:WaitForChild("StaminaBar"))
local CameraEffects = require(script:WaitForChild("CameraEffects"))
local BreathingAudio = require(script:WaitForChild("BreathingAudio"))

local RENDER_STEP_NAME = "JollibeeFirstPersonController"

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local mobileJoystick = MobileJoystick.new(Configuration, playerGui)
local inputController = InputController.new(Configuration, mobileJoystick)
local cameraController = CameraController.new(Configuration)
local movementState = MovementState.new(Configuration)
local staminaBar = StaminaBar.new(Configuration, playerGui)
local cameraEffects = CameraEffects.new(Configuration)
local breathingAudio = BreathingAudio.new(Configuration)
local characterController = nil
local connections = {}
local wasMoving = false

local function clearCharacter()
	if characterController then
		characterController:Destroy()
		characterController = nil
	end
	cameraController:ClearCharacter()
end

local function onCharacterAdded(character: Model)
	clearCharacter()
	local controller = CharacterController.new(Configuration, character) -- yields for Humanoid/root
	if player.Character ~= character or not character.Parent then
		controller:Destroy() -- character was replaced while we waited
		return
	end
	characterController = controller
	cameraController:SetCharacter(character, controller.Humanoid, controller.RootPart)
	movementState:Reset()
	cameraEffects:Reset()
	breathingAudio:Reset()
	inputController:CancelRunToggle()
end

table.insert(connections, player.CharacterAdded:Connect(onCharacterAdded))
table.insert(
	connections,
	player.CharacterRemoving:Connect(function(character)
		if characterController and characterController.Character == character then
			clearCharacter()
		end
	end)
)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end

-- Runs after Roblox's default camera so our camera CFrame always wins.
RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
	inputController:Update()
	cameraController:ApplyLook(inputController:ConsumeLookDelta(dt))

	local moveInput = inputController:GetMoveVector()
	local alive = characterController ~= nil and characterController:IsAlive()

	-- States + stamina -> target speed.
	local targetSpeed = movementState:Update(dt, moveInput, inputController:IsRunHeld(), alive)
	-- Mobile RUN toggle switches itself off when you run dry or stop moving.
	local moving = moveInput.Magnitude >= 0.1
	if movementState.Exhausted or (wasMoving and not moving) then
		inputController:CancelRunToggle()
	end
	wasMoving = moving
	local running = movementState:IsRunning()
	local staminaPercent = movementState:GetStaminaPercent()

	-- Screen shake / head bob from real ground speed.
	local horizontalSpeed = if alive then characterController:GetHorizontalSpeed() else 0
	local grounded = alive and characterController:IsGrounded()
	local offset, fovOffset = cameraEffects:Update(dt, horizontalSpeed, running, grounded, staminaPercent)
	cameraController:SetEffects(offset, fovOffset)
	cameraController:Update(dt)

	local jumpRequested = inputController:ConsumeJump()
	if characterController then
		characterController:Update(dt, moveInput, cameraController:GetYaw(), jumpRequested, targetSpeed)
	end

	staminaBar:Update(dt, staminaPercent, running, movementState.Exhausted)
	breathingAudio:Update(dt, staminaPercent)
end)

-- Full teardown if this script is ever removed (e.g. swapping controllers).
script.Destroying:Connect(function()
	RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	for _, connection in connections do
		connection:Disconnect()
	end
	clearCharacter()
	cameraController:Destroy()
	inputController:Destroy()
	mobileJoystick:Destroy()
	staminaBar:Destroy()
	breathingAudio:Destroy()
end)
