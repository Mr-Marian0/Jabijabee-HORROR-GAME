-- CharacterController (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > CharacterController
--
-- One instance per spawned character. Destroyed and rebuilt on respawn.
--   * Humanoid + HumanoidRootPart movement via Humanoid:Move (analog)
--   * Acceleration / deceleration by smoothing the move vector
--   * Body faces the camera yaw through an AlignOrientation (AutoRotate off),
--     so strafing never spins the character and nothing fights the camera
--   * Own body hidden locally with LocalTransparencyModifier only; the parts
--     stay real and visible to the server and to any other system

local CharacterController = {}
CharacterController.__index = CharacterController

local function smoothingAlpha(rate: number, dt: number): number
	if rate <= 0 then
		return 1
	end
	return 1 - math.exp(-rate * dt)
end

function CharacterController.new(config, character: Model)
	local self = setmetatable({}, CharacterController)

	self._config = config
	self._connections = {} :: { RBXScriptConnection }
	self._hiddenParts = {} :: { [Instance]: boolean }
	self._move = Vector3.zero
	self._dead = false

	self.Character = character
	self.Humanoid = character:WaitForChild("Humanoid") :: Humanoid
	self.RootPart = character:WaitForChild("HumanoidRootPart") :: BasePart
	local humanoid = self.Humanoid
	local root = self.RootPart

	humanoid.WalkSpeed = config.WalkSpeed
	humanoid.AutoRotate = false
	humanoid.UseJumpPower = false
	humanoid.JumpHeight = config.JumpHeight
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, config.JumpEnabled)

	-- Turn the body to match the camera without touching CFrame directly.
	local attachment = Instance.new("Attachment")
	attachment.Name = "FirstPersonAlignAttachment"
	attachment.Parent = root

	local align = Instance.new("AlignOrientation")
	align.Name = "FirstPersonAlign"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.RigidityEnabled = true
	align.CFrame = root.CFrame.Rotation
	align.Parent = root

	self._attachment = attachment
	self._align = align

	-- Track every visual piece of the character (incl. accessories added later).
	local function track(descendant: Instance)
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			self._hiddenParts[descendant] = true
		end
	end
	for _, descendant in character:GetDescendants() do
		track(descendant)
	end
	table.insert(self._connections, character.DescendantAdded:Connect(track))
	table.insert(
		self._connections,
		character.DescendantRemoving:Connect(function(descendant)
			self._hiddenParts[descendant] = nil
		end)
	)

	table.insert(
		self._connections,
		humanoid.Died:Connect(function()
			self._dead = true
			align.Enabled = false
			humanoid:Move(Vector3.zero, false)
		end)
	)

	return self
end

function CharacterController:IsGrounded(): boolean
	return self.Humanoid.FloorMaterial ~= Enum.Material.Air
end

function CharacterController:IsAlive(): boolean
	return not self._dead
end

-- Actual ground speed (studs/s), ignores falling.
function CharacterController:GetHorizontalSpeed(): number
	local velocity = self.RootPart.AssemblyLinearVelocity
	return Vector3.new(velocity.X, 0, velocity.Z).Magnitude
end

-- moveInput: X = right, Y = forward (magnitude <= 1). yaw: camera yaw (radians).
-- targetSpeed: walk/run speed chosen by MovementState.
function CharacterController:Update(
	dt: number,
	moveInput: Vector2,
	yaw: number,
	jumpRequested: boolean,
	targetSpeed: number
)
	local config = self._config
	local humanoid = self.Humanoid

	if config.HideCharacter then
		for part in self._hiddenParts do
			(part :: any).LocalTransparencyModifier = 1
		end
	end

	if self._dead then
		return
	end

	-- Blend between walk and run speed so sprinting eases in and out.
	local speed = humanoid.WalkSpeed
	if math.abs(speed - targetSpeed) > 0.01 then
		humanoid.WalkSpeed = speed + (targetSpeed - speed) * smoothingAlpha(config.SpeedChangeRate, dt)
	elseif speed ~= targetSpeed then
		humanoid.WalkSpeed = targetSpeed
	end
	if humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping) ~= config.JumpEnabled then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, config.JumpEnabled)
	end

	local yawCFrame = CFrame.fromOrientation(0, yaw, 0)
	self._align.CFrame = yawCFrame

	-- Camera-relative, flat (Y = 0) target direction.
	local target = yawCFrame:VectorToWorldSpace(Vector3.new(moveInput.X, 0, -moveInput.Y))
	if target.Magnitude > 1 then
		target = target.Unit
	end

	local rate = if target.Magnitude >= self._move.Magnitude then config.Acceleration else config.Deceleration
	self._move = self._move:Lerp(target, smoothingAlpha(rate, dt))
	if target.Magnitude == 0 and self._move.Magnitude < 0.02 then
		self._move = Vector3.zero
	end

	-- World-space analog move; magnitude < 1 walks proportionally slower.
	humanoid:Move(self._move, false)

	if jumpRequested and config.JumpEnabled and self:IsGrounded() then
		humanoid.Jump = true
	end
end

function CharacterController:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	for part in self._hiddenParts do
		if part.Parent then
			(part :: any).LocalTransparencyModifier = 0
		end
	end
	table.clear(self._hiddenParts)
	self._align:Destroy()
	self._attachment:Destroy()
end

return CharacterController
