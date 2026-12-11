-- BreathingAudio (ModuleScript)
-- Location: StarterPlayer > StarterPlayerScripts > Player > PlayerClient > BreathingAudio
--
-- Panting when stamina runs low (Audio API: AudioPlayer -> Wire -> AudioDeviceOutput).
--   <= PantLightAt %  : light panting fades in
--   <= PantHeavyAt %  : crossfades to heavy panting
--   >  PantStopAbove %: panting fades out (hysteresis, so it doesn't flicker
--                       on and off around the threshold)
-- Local-only 2D audio: only this player hears their own breathing.

local SoundService = game:GetService("SoundService")

local BreathingAudio = {}
BreathingAudio.__index = BreathingAudio

local function makePlayer(name: string, asset: string, output: AudioDeviceOutput, parent: Instance): AudioPlayer
	local player = Instance.new("AudioPlayer")
	player.Name = name
	player.Asset = asset
	player.Looping = true
	player.Volume = 0
	player.Parent = parent

	local wire = Instance.new("Wire")
	wire.Name = name .. "Wire"
	wire.SourceInstance = player
	wire.TargetInstance = output
	wire.Parent = player
	return player
end

function BreathingAudio.new(config)
	local self = setmetatable({}, BreathingAudio)
	self._config = config
	self._level = 0 -- 0 none, 1 light, 2 heavy

	local folder = Instance.new("Folder")
	folder.Name = "PlayerBreathing"

	local output = Instance.new("AudioDeviceOutput")
	output.Name = "BreathingOutput"
	output.Parent = folder

	self._light = makePlayer("PantLight", config.PantLightSound, output, folder)
	self._heavy = makePlayer("PantHeavy", config.PantHeavySound, output, folder)
	folder.Parent = SoundService
	self._folder = folder
	return self
end

function BreathingAudio:Reset()
	self._level = 0
	for _, player in { self._light, self._heavy } do
		player.Volume = 0
		player:Stop()
	end
end

local function fadeTo(player: AudioPlayer, target: number, step: number)
	local volume = player.Volume
	if volume < target then
		volume = math.min(volume + step, target)
	else
		volume = math.max(volume - step, target)
	end
	player.Volume = volume

	if volume > 0.001 and not player.IsPlaying then
		player.TimePosition = math.random() * math.max(player.TimeLength - 0.5, 0)
		player:Play()
	elseif volume <= 0.001 and player.IsPlaying then
		player:Stop()
	end
end

function BreathingAudio:Update(dt: number, staminaPercent: number)
	local config = self._config

	-- Level with hysteresis.
	if staminaPercent <= config.PantHeavyAt then
		self._level = 2
	elseif staminaPercent <= config.PantLightAt then
		self._level = math.max(self._level, 1)
		if self._level == 2 and staminaPercent > config.PantHeavyAt + 5 then
			self._level = 1
		end
	elseif staminaPercent > config.PantStopAbove then
		self._level = 0
	elseif self._level == 2 and staminaPercent > config.PantLightAt then
		self._level = 1
	end

	local lightTarget = if self._level == 1 then config.PantLightVolume else 0
	local heavyTarget = if self._level == 2 then config.PantHeavyVolume else 0
	local step = config.PantFadeRate * dt
	fadeTo(self._light, lightTarget, step)
	fadeTo(self._heavy, heavyTarget, step)
end

function BreathingAudio:Destroy()
	self._folder:Destroy()
end

return BreathingAudio
