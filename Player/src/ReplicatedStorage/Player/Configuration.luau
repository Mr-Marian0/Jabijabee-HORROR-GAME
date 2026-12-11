--!strict
-- Configuration (ModuleScript)
-- Location: ReplicatedStorage > Player > Configuration
--
-- Every tunable value for the first-person player controller lives here.
-- Values are read every frame where it makes sense, so you can tweak them
-- at runtime from the command bar, e.g.:
--   require(game.ReplicatedStorage.Player.Configuration).WalkSpeed = 14

local Configuration = {
	--------------------------------------------------------------------
	-- Movement
	--------------------------------------------------------------------
	WalkSpeed = 10, -- studs per second at full input
	JumpEnabled = false, -- horror pacing: no jumping by default
	JumpHeight = 4.5, -- studs, only used when JumpEnabled = true

	-- How quickly movement ramps up / down (per second, exponential).
	-- Higher = snappier. Lower = heavier, more deliberate footsteps.
	Acceleration = 8,
	Deceleration = 10,

	--------------------------------------------------------------------
	-- Camera
	--------------------------------------------------------------------
	FieldOfView = 70,
	EyeHeight = 2.6, -- studs above the HumanoidRootPart centre (adult eye level, about 5.7 studs off the floor)

	MouseSensitivity = 0.18, -- degrees of rotation per pixel of mouse movement
	MobileSensitivity = 0.3, -- degrees of rotation per pixel of touch drag
	GamepadSensitivity = 160, -- degrees per second at full right-stick tilt
	InvertY = false,

	MaxLookUp = 80, -- degrees above the horizon
	MaxLookDown = 80, -- degrees below the horizon

	-- Rotation smoothing (per second). 0 = raw input, no smoothing.
	-- ~25-40 removes jitter without feeling floaty.
	RotationResponsiveness = 30,

	-- Vertical eye smoothing for stairs / small bumps (per second),
	-- and how far (studs) the eye may lag behind before it is clamped.
	HeightResponsiveness = 18,
	MaxHeightLag = 0.6,

	-- Distance kept between the eye and geometry when the eye would
	-- otherwise be inside a wall or ceiling.
	CollisionPadding = 0.2,

	HideCharacter = true, -- hide your own body/head locally (others still see it)
	LockMouse = true, -- lock and hide the mouse cursor on PC

	--------------------------------------------------------------------
	-- Mobile controls
	--------------------------------------------------------------------
	JoystickOpacity = 0.6, -- 0..1
	JoystickSize = 0.24, -- fraction of the screen's shorter side
	JoystickMinSize = 110, -- pixels
	JoystickMaxSize = 210, -- pixels
	JoystickDeadZone = 0.12, -- 0..1 of the joystick radius
	JoystickFloating = true, -- base jumps to where your thumb lands

	-- Screen areas (fractions of the screen).
	JoystickZoneWidth = 0.45, -- left part of the screen that starts the joystick
	JoystickZoneHeight = 0.65, -- measured up from the bottom edge
	LookZoneStart = 0.45, -- camera drag area runs from here to the right edge

	--------------------------------------------------------------------
	-- Running (Shift on PC, left-stick click on gamepad, RUN button on mobile)
	--------------------------------------------------------------------
	RunSpeed = 16, -- studs per second while running
	RunRequiresForward = true, -- can only sprint while pushing forward
	SpeedChangeRate = 6, -- how quickly walk <-> run speed blends (per second)
	MobileRunToggle = true, -- mobile RUN button toggles instead of hold

	--------------------------------------------------------------------
	-- Stamina (0..StaminaMax)
	--------------------------------------------------------------------
	StaminaMax = 100,
	StaminaDrainRate = 16, -- per second while running (~6 s of sprint)
	StaminaRegenRate = 10, -- per second while not running
	StaminaRegenDelay = 1.2, -- seconds after running stops before regen starts
	StaminaIdleRegenMultiplier = 1.5, -- standing still recovers faster
	ExhaustedRecoverAt = 30, -- after hitting 0 you can't run again until this %
	ExhaustedSpeedMultiplier = 0.8, -- walk slower while exhausted

	--------------------------------------------------------------------
	-- Stamina bar UI (percent thresholds)
	--------------------------------------------------------------------
	StaminaYellowAt = 60, -- below this the bar turns yellow
	StaminaRedAt = 30, -- below this the bar turns red
	StaminaColorGreen = Color3.fromRGB(90, 200, 110),
	StaminaColorYellow = Color3.fromRGB(235, 200, 70),
	StaminaColorRed = Color3.fromRGB(215, 55, 50),
	StaminaBarAutoHide = true, -- fade out when full and not running
	StaminaBarHideDelay = 2, -- seconds at full before fading

	--------------------------------------------------------------------
	-- Panting (percent thresholds)
	--------------------------------------------------------------------
	PantLightAt = 30, -- start light panting at or below this %
	PantHeavyAt = 20, -- switch to heavy panting at or below this %
	PantStopAbove = 50, -- panting fades out once stamina recovers past this %
	PantLightSound = "rbxassetid://90644181134771",
	PantHeavySound = "rbxassetid://124172163128077",
	PantLightVolume = 0.6,
	PantHeavyVolume = 1,
	PantFadeRate = 3, -- per second

	--------------------------------------------------------------------
	-- Screen shake / head bob (studs and degrees)
	--------------------------------------------------------------------
	HeadBobEnabled = true,
	WalkBobFrequency = 1.7, -- steps per second at walk speed
	WalkBobVertical = 0.07,
	WalkBobHorizontal = 0.045,
	WalkBobRoll = 0.35,
	RunBobFrequency = 2.6,
	RunBobVertical = 0.16,
	RunBobHorizontal = 0.09,
	RunBobRoll = 1.1,
	RunFieldOfViewBoost = 6, -- extra FOV while running
	BreathSwayAmount = 0.25, -- idle breathing sway (degrees), grows when out of breath
	BobBlendRate = 6, -- how quickly bob strength follows speed (per second)
}

return Configuration
