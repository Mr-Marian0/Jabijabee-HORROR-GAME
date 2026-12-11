-- StaminaBar (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > StaminaBar
--
-- Thin bar at the bottom-centre of the screen.
--   green  above StaminaYellowAt %
--   yellow between StaminaRedAt % and StaminaYellowAt %
--   red    at or below StaminaRedAt % (and pulses while exhausted)
-- Fades out when stamina is full and you're not running (configurable).

local StaminaBar = {}
StaminaBar.__index = StaminaBar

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

local function alpha(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

function StaminaBar.new(config, playerGui: PlayerGui)
	local self = setmetatable({}, StaminaBar)
	self._config = config
	self._shownPercent = 100
	self._visibility = 1 -- 0 hidden .. 1 shown
	self._fullTimer = 0
	self._color = config.StaminaColorGreen
	self._clock = 0

	local fill = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = config.StaminaColorGreen,
		BorderSizePixel = 0,
	}, {
		create("UICorner", { CornerRadius = UDim.new(1, 0) }),
	})

	local track = create("Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -28),
		Size = UDim2.new(0.28, 0, 0, 6),
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
	}, {
		create("UICorner", { CornerRadius = UDim.new(1, 0) }),
		create("UISizeConstraint", { MinSize = Vector2.new(160, 4), MaxSize = Vector2.new(360, 10) }),
		create("UIStroke", { Color = Color3.fromRGB(0, 0, 0), Thickness = 1, Transparency = 0.6 }),
		fill,
	})

	local gui = create("ScreenGui", {
		Name = "StaminaBar",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		DisplayOrder = 4,
	}, { track })

	self.Gui = gui
	self._track = track
	self._fill = fill
	self._stroke = track:FindFirstChildOfClass("UIStroke")
	gui.Parent = playerGui
	return self
end

function StaminaBar:_targetColor(percent: number): Color3
	local config = self._config
	if percent <= config.StaminaRedAt then
		return config.StaminaColorRed
	elseif percent <= config.StaminaYellowAt then
		return config.StaminaColorYellow
	end
	return config.StaminaColorGreen
end

function StaminaBar:Update(dt: number, percent: number, running: boolean, exhausted: boolean)
	local config = self._config
	self._clock += dt

	-- Smooth fill and colour so changes never pop.
	self._shownPercent += (percent - self._shownPercent) * alpha(12, dt)
	self._fill.Size = UDim2.fromScale(math.clamp(self._shownPercent / 100, 0, 1), 1)
	self._color = self._color:Lerp(self:_targetColor(percent), alpha(8, dt))

	local color = self._color
	if exhausted then
		-- Slow red pulse while you can't run.
		local pulse = 0.5 + 0.5 * math.sin(self._clock * 6)
		color = color:Lerp(Color3.fromRGB(120, 20, 20), pulse * 0.5)
	end
	self._fill.BackgroundColor3 = color

	-- Auto-hide when full and idle.
	local wantVisible = true
	if config.StaminaBarAutoHide then
		if percent >= 99.5 and not running then
			self._fullTimer += dt
		else
			self._fullTimer = 0
		end
		wantVisible = self._fullTimer < config.StaminaBarHideDelay
	end
	self._visibility += ((if wantVisible then 1 else 0) - self._visibility) * alpha(5, dt)

	local hidden = 1 - self._visibility
	self._fill.BackgroundTransparency = hidden
	self._track.BackgroundTransparency = 0.45 + 0.55 * hidden
	self._stroke.Transparency = 0.6 + 0.4 * hidden
end

function StaminaBar:Destroy()
	self.Gui:Destroy()
end

return StaminaBar
