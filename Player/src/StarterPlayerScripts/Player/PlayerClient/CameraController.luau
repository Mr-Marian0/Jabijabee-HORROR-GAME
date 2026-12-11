-- CameraController (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > CameraController
--
-- Scriptable first-person camera:
--   * yaw (360 degrees) / pitch (clamped) driven by look input
--   * eye placed at HumanoidRootPart + EyeHeight, with light vertical
--     smoothing for stairs and a raycast so it never pokes through ceilings
--   * frame-rate independent smoothing (exponential, scaled by dt)

local Workspace = game:GetService("Workspace")

local CameraController = {}
CameraController.__index = CameraController

local TAU = math.pi * 2

local function smoothingAlpha(responsiveness: number, dt: number): number
	if responsiveness <= 0 then
		return 1
	end
	return 1 - math.exp(-responsiveness * dt)
end

function CameraController.new(config)
	local self = setmetatable({}, CameraController)

	self._config = config
	self._camera = Workspace.CurrentCamera
	self._yaw = 0
	self._pitch = 0
	self._targetYaw = 0
	self._targetPitch = 0
	self._smoothedEyeY = nil :: number?
	self._root = nil :: BasePart?
	self._humanoid = nil :: Humanoid?
	self._effectOffset = CFrame.identity
	self._fovOffset = 0

	self._raycastParams = RaycastParams.new()
	self._raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	self._raycastParams.IgnoreWater = true

	self._cameraChanged = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		self._camera = Workspace.CurrentCamera
	end)

	return self
end

function CameraController:SetCharacter(character: Model, humanoid: Humanoid, root: BasePart)
	self._root = root
	self._humanoid = humanoid
	self._raycastParams.FilterDescendantsInstances = { character }

	-- Face the way the character spawned, level with the horizon.
	local _, spawnYaw, _ = root.CFrame:ToOrientation()
	self._yaw = spawnYaw
	self._targetYaw = spawnYaw
	self._pitch = 0
	self._targetPitch = 0
	self._smoothedEyeY = nil

	local camera = self._camera
	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = self._config.FieldOfView
	end
end

function CameraController:ClearCharacter()
	self._root = nil
	self._humanoid = nil
end

-- lookDelta in degrees: X = turn right, Y = look up.
function CameraController:ApplyLook(lookDelta: Vector2)
	local config = self._config
	self._targetYaw -= math.rad(lookDelta.X)
	self._targetPitch = math.clamp(
		self._targetPitch + math.rad(lookDelta.Y),
		-math.rad(config.MaxLookDown),
		math.rad(config.MaxLookUp)
	)

	-- Keep yaw bounded so floats never drift after hours of spinning.
	if math.abs(self._targetYaw) > TAU * 2 then
		local wrap = TAU * math.sign(self._targetYaw)
		self._targetYaw -= wrap
		self._yaw -= wrap
	end
end

function CameraController:GetYaw(): number
	return self._yaw
end

-- Camera-space shake/bob offset and FOV offset (from CameraEffects).
function CameraController:SetEffects(offset: CFrame, fovOffset: number)
	self._effectOffset = offset
	self._fovOffset = fovOffset
end

function CameraController:Update(dt: number)
	local camera = self._camera
	local root = self._root
	if not camera or not root then
		return
	end
	local config = self._config

	-- Something (default scripts, a respawn) may reset the camera type.
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	-- Rotation smoothing.
	local rotationAlpha = smoothingAlpha(config.RotationResponsiveness, dt)
	self._yaw += (self._targetYaw - self._yaw) * rotationAlpha
	self._pitch += (self._targetPitch - self._pitch) * rotationAlpha

	-- Eye position with vertical smoothing (stairs, bumps), clamped lag.
	local rootPosition = root.Position
	local eyeY = rootPosition.Y + config.EyeHeight
	local smoothedY = self._smoothedEyeY or eyeY
	smoothedY += (eyeY - smoothedY) * smoothingAlpha(config.HeightResponsiveness, dt)
	smoothedY = math.clamp(smoothedY, eyeY - config.MaxHeightLag, eyeY + config.MaxHeightLag)
	self._smoothedEyeY = smoothedY

	local eyePosition = Vector3.new(rootPosition.X, smoothedY, rootPosition.Z)

	-- Keep the eye out of low ceilings / geometry above the character.
	local offset = eyePosition - rootPosition
	if offset.Magnitude > 1e-3 then
		local direction = offset.Unit
		local padding = config.CollisionPadding
		local result = Workspace:Raycast(rootPosition, offset + direction * padding, self._raycastParams)
		if result then
			eyePosition = result.Position - direction * padding
		end
	end

	local cameraCFrame = CFrame.new(eyePosition) * CFrame.fromOrientation(self._pitch, self._yaw, 0)
	local humanoid = self._humanoid
	if humanoid and humanoid.CameraOffset.Magnitude > 0 then
		-- Hook for future head-bob / lean effects via Humanoid.CameraOffset.
		cameraCFrame *= CFrame.new(humanoid.CameraOffset)
	end

	-- Head bob / screen shake. Focus stays unshaken for stable streaming/LOD.
	camera.CFrame = cameraCFrame * self._effectOffset
	camera.Focus = cameraCFrame
	camera.FieldOfView = config.FieldOfView + self._fovOffset
end

function CameraController:Destroy()
	self._cameraChanged:Disconnect()
	self._root = nil
	self._humanoid = nil
	local camera = self._camera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
end

return CameraController
