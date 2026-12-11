-- CameraEffects (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > CameraEffects
--
-- Procedural screen shake that sells walking, running and being out of breath:
--   * head bob: vertical dip per footstep, side-to-side sway per stride,
--     slight roll; walk and run profiles blend by actual ground speed
--   * breathing sway when standing; grows as stamina drops
--   * FOV kick while running
-- Driven by real horizontal velocity, so walking into a wall doesn't bob.
-- Output: a camera-space CFrame offset and an FOV offset for CameraController.

local CameraEffects = {}
CameraEffects.__index = CameraEffects

local TAU = math.pi * 2

local function alpha(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function CameraEffects.new(config)
	local self = setmetatable({}, CameraEffects)
	self._config = config
	self:Reset()
	return self
end

function CameraEffects:Reset()
	self._phase = 0
	self._breathPhase = 0
	self._bobStrength = 0 -- 0 = still, 1 = full walk, 2 = full run (blended)
	self._runBlend = 0
	self._fovOffset = 0
	self._breathStrength = 0
end

-- horizontalSpeed: studs/s from the root's velocity.
-- running: MovementState says Running. grounded: on the floor.
-- staminaPercent: 0..100.
-- Returns (offset: CFrame, fovOffset: number).
function CameraEffects:Update(dt: number, horizontalSpeed: number, running: boolean, grounded: boolean, staminaPercent: number)
	local config = self._config

	-- How "on foot" we are: 0 standing .. 1 at walk speed .. more when running.
	local moveFactor = if grounded then math.clamp(horizontalSpeed / math.max(config.WalkSpeed, 0.01), 0, 2) else 0
	self._bobStrength += (math.min(moveFactor, 1) - self._bobStrength) * alpha(config.BobBlendRate, dt)
	self._runBlend += ((if running and moveFactor > 0.5 then 1 else 0) - self._runBlend) * alpha(config.BobBlendRate, dt)

	local runBlend = self._runBlend
	local frequency = lerp(config.WalkBobFrequency, config.RunBobFrequency, runBlend)
	local vertical = lerp(config.WalkBobVertical, config.RunBobVertical, runBlend)
	local horizontal = lerp(config.WalkBobHorizontal, config.RunBobHorizontal, runBlend)
	local roll = lerp(config.WalkBobRoll, config.RunBobRoll, runBlend)

	-- Phase advances with speed so steps match the pace (no sliding feet feel).
	-- |sin(phase)| has period pi, so phase speed = steps per second * pi.
	if self._bobStrength > 0.001 then
		local profileSpeed = math.max(lerp(config.WalkSpeed, config.RunSpeed, runBlend), 0.01)
		local paceFactor = math.clamp(horizontalSpeed / profileSpeed, 0.4, 1.2)
		self._phase = (self._phase + dt * frequency * paceFactor * math.pi) % (TAU * 2)
	end

	local strength = if config.HeadBobEnabled then self._bobStrength else 0
	local phase = self._phase
	-- One footstep per half stride: |sin| gives the dip on each step.
	local bobY = -math.abs(math.sin(phase)) * vertical * strength
	local bobX = math.sin(phase * 0.5) * horizontal * strength
	local bobRoll = math.sin(phase * 0.5) * math.rad(roll) * strength
	local bobPitch = math.abs(math.sin(phase)) * math.rad(roll * 0.4) * strength

	-- Breathing: always a little, much more when out of breath.
	local tiredness = 1 - math.clamp(staminaPercent / 100, 0, 1)
	local targetBreath = 1 + tiredness * tiredness * 4
	self._breathStrength += (targetBreath - self._breathStrength) * alpha(1.5, dt)
	local breathRate = lerp(0.25, 0.75, tiredness) -- breaths per second
	self._breathPhase = (self._breathPhase + dt * breathRate * TAU) % TAU
	local breathAmount = if config.HeadBobEnabled then math.rad(config.BreathSwayAmount) * self._breathStrength else 0
	local breathPitch = math.sin(self._breathPhase) * breathAmount
	local breathY = math.sin(self._breathPhase) * 0.015 * self._breathStrength

	-- FOV kick while running.
	local targetFov = if running and moveFactor > 0.5 then config.RunFieldOfViewBoost else 0
	self._fovOffset += (targetFov - self._fovOffset) * alpha(4, dt)

	local offset = CFrame.new(bobX, bobY + breathY, 0) * CFrame.Angles(bobPitch + breathPitch, 0, bobRoll)
	return offset, self._fovOffset
end

return CameraEffects
