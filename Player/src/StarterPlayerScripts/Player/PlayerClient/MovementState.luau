-- MovementState (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > MovementState
--
-- Owns the movement state machine and stamina:
--   Idle     - no movement input
--   Walking  - default movement (WalkSpeed)
--   Running  - Run held + moving (forward) + stamina available (RunSpeed)
-- Exhausted is a flag on top of those: set when stamina hits 0, cleared once
-- stamina recovers to ExhaustedRecoverAt. While exhausted you can't run and
-- you walk a little slower.
--
-- The current state and stamina are mirrored to LocalPlayer attributes
-- ("MovementState", "Stamina", "Exhausted") so future systems (footsteps,
-- monster hearing, UI) can read them without requiring this module.

local Players = game:GetService("Players")

local MovementState = {}
MovementState.__index = MovementState

MovementState.States = table.freeze({
	Idle = "Idle",
	Walking = "Walking",
	Running = "Running",
})

function MovementState.new(config)
	local self = setmetatable({}, MovementState)
	self._config = config
	self._player = Players.LocalPlayer
	self:Reset()
	return self
end

function MovementState:Reset()
	self.State = MovementState.States.Idle
	self.Stamina = self._config.StaminaMax
	self.Exhausted = false
	self._regenTimer = 0
	self:_publish()
end

function MovementState:_publish()
	local player = self._player
	player:SetAttribute("MovementState", self.State)
	player:SetAttribute("Stamina", math.floor(self.Stamina + 0.5))
	player:SetAttribute("Exhausted", self.Exhausted)
end

-- Stamina as 0..100 percent.
function MovementState:GetStaminaPercent(): number
	return self.Stamina / self._config.StaminaMax * 100
end

function MovementState:IsRunning(): boolean
	return self.State == MovementState.States.Running
end

-- moveInput: X = right, Y = forward. runHeld: Run input active.
-- canMove: false while dead / no character. Returns the target walk speed.
function MovementState:Update(dt: number, moveInput: Vector2, runHeld: boolean, canMove: boolean): number
	local config = self._config
	local States = MovementState.States
	local moving = canMove and moveInput.Magnitude > 0.1

	local wantsRun = runHeld and moving and moveInput.Magnitude > 0.5
	if config.RunRequiresForward then
		wantsRun = wantsRun and moveInput.Y > 0.3
	end
	local canRun = not self.Exhausted and self.Stamina > 0

	local previousState = self.State
	if wantsRun and canRun then
		self.State = States.Running
	elseif moving then
		self.State = States.Walking
	else
		self.State = States.Idle
	end

	-- Stamina drain / regen.
	if self.State == States.Running then
		self.Stamina = math.max(self.Stamina - config.StaminaDrainRate * dt, 0)
		self._regenTimer = config.StaminaRegenDelay
		if self.Stamina <= 0 then
			self.Exhausted = true
			self.State = States.Walking
		end
	else
		if self._regenTimer > 0 then
			self._regenTimer -= dt
		else
			local rate = config.StaminaRegenRate
			if self.State == States.Idle then
				rate *= config.StaminaIdleRegenMultiplier
			end
			self.Stamina = math.min(self.Stamina + rate * dt, config.StaminaMax)
		end
		if self.Exhausted and self:GetStaminaPercent() >= config.ExhaustedRecoverAt then
			self.Exhausted = false
		end
	end

	-- Attributes only change when something visible changed (cheap per frame).
	local roundedStamina = math.floor(self.Stamina + 0.5)
	if
		previousState ~= self.State
		or roundedStamina ~= self._player:GetAttribute("Stamina")
		or self.Exhausted ~= self._player:GetAttribute("Exhausted")
	then
		self:_publish()
	end

	if self.State == States.Running then
		return config.RunSpeed
	end
	local speed = config.WalkSpeed
	if self.Exhausted then
		speed *= config.ExhaustedSpeedMultiplier
	end
	return speed
end

return MovementState
