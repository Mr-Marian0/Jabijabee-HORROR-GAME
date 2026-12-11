-- JabijabiClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Enemy > JabijabiClient
--
-- Phase 4, the player's side of Jabijabi:
--   * Visibility: every JabijabiConfig.CheckRate s, is he inside the camera's
--     view cone (ViewAngle, ViewRange) with nothing solid in between
--     (raycast; glass and other see-through parts don't block)? The answer
--     goes to the server (Remotes.JabijabiSeen) on change and every 0.5 s.
--   * Presence indicator: a pulsing eye icon while he is anywhere in the
--     world (outside the entrance or inside). It never shows where he is.
--     The first time it lights up it says "Don't let him approach!".
--   * Heartbeat: while he is out, a heartbeat that gets louder and faster
--     the closer he is (his own running footsteps play on him, 3D).
--   * Attack: a hard shock hit, red screen, the camera drops to the floor looking up at him,
--     each punch jolts the view and flashes red. Movement is frozen by the
--     server (anchored); prompts and throwing are off until the day restarts.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local EnemyFolder = ReplicatedStorage:WaitForChild("Enemy")
local cfg = require(EnemyFolder:WaitForChild("JabijabiConfig"))
local status = EnemyFolder:WaitForChild("Jabijabi")
local remotes = EnemyFolder:WaitForChild("Remotes")
local seenRemote = remotes:WaitForChild("JabijabiSeen") :: RemoteEvent
local attackRemote = remotes:WaitForChild("JabijabiAttack") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--------------------------------------------------------------------------
-- UI: presence icon + red attack overlay
--------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "JabijabiHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 20
gui.Parent = playerGui

local icon = Instance.new("Frame")
icon.Name = "PresenceIcon"
icon.AnchorPoint = Vector2.new(0.5, 0)
icon.Position = UDim2.new(0.5, 0, 0, 132)
icon.Size = UDim2.fromOffset(54, 54)
icon.BackgroundColor3 = Color3.fromRGB(120, 10, 14)
icon.BackgroundTransparency = 0.15
icon.Visible = false
icon.Parent = gui
Instance.new("UICorner", icon).CornerRadius = UDim.new(1, 0)
local ring = Instance.new("UIStroke")
ring.Color = Color3.fromRGB(255, 80, 70)
ring.Thickness = 2
ring.Parent = icon
-- a simple eye: white almond + black pupil
local eye = Instance.new("Frame")
eye.AnchorPoint = Vector2.new(0.5, 0.5)
eye.Position = UDim2.fromScale(0.5, 0.5)
eye.Size = UDim2.fromScale(0.72, 0.4)
eye.BackgroundColor3 = Color3.fromRGB(250, 240, 225)
eye.Parent = icon
Instance.new("UICorner", eye).CornerRadius = UDim.new(1, 0)
local pupil = Instance.new("Frame")
pupil.AnchorPoint = Vector2.new(0.5, 0.5)
pupil.Position = UDim2.fromScale(0.5, 0.5)
pupil.Size = UDim2.fromScale(0.34, 0.86)
pupil.BackgroundColor3 = Color3.new(0, 0, 0)
pupil.Parent = eye
Instance.new("UICorner", pupil).CornerRadius = UDim.new(1, 0)

local hint = Instance.new("TextLabel")
hint.Name = "Hint"
hint.AnchorPoint = Vector2.new(0.5, 0)
hint.Position = UDim2.new(0.5, 0, 0, 192)
hint.Size = UDim2.fromOffset(420, 28)
hint.BackgroundTransparency = 1
hint.Font = Enum.Font.GothamBold
hint.TextSize = 20
hint.TextColor3 = Color3.fromRGB(255, 90, 80)
hint.TextStrokeTransparency = 0.3
hint.Text = "Don't let him approach!"
hint.Visible = false
hint.Parent = gui

local red = Instance.new("Frame")
red.Name = "RedScreen"
red.Size = UDim2.fromScale(1, 1)
red.BackgroundColor3 = Color3.fromRGB(150, 0, 0)
red.BackgroundTransparency = 1
red.BorderSizePixel = 0
red.Visible = false
red.Parent = gui

local pulse: Tween? = nil
local hintShown = false

local function updateIcon()
	local s = status:GetAttribute("State") or "Hidden"
	local present = s ~= "Hidden" and s ~= "Attacking"
	icon.Visible = present
	if pulse then
		pulse:Cancel()
		pulse = nil
	end
	ring.Thickness = 2
	if present then
		-- Faster pulse while he's on the move (it says "act", not "where").
		local t = if s == "Approaching" then 0.35 else 0.9
		pulse = TweenService:Create(ring, TweenInfo.new(t, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = 6 })
		pulse:Play()
		if not hintShown then
			hintShown = true
			hint.Visible = true
			task.delay(5, function()
				hint.Visible = false
			end)
		end
	end
end
status:GetAttributeChangedSignal("State"):Connect(updateIcon)
updateIcon()

--------------------------------------------------------------------------
-- Visibility check
--------------------------------------------------------------------------
local function jabiModel(): Model?
	local f = Workspace:FindFirstChild("Enemy")
	local m = f and f:FindFirstChild("Jabijabi")
	return if m and m:IsA("Model") then m else nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function lineIsClear(from: Vector3, to: Vector3, ignore: { Instance }): boolean
	local list = table.clone(ignore)
	for _ = 1, 6 do
		rayParams.FilterDescendantsInstances = list
		local hit = Workspace:Raycast(from, to - from, rayParams)
		if not hit then
			return true
		end
		local part = hit.Instance
		-- Glass, invisible zones and non-solid decor don't block sight.
		if part.Transparency >= cfg.SeeThroughTransparency or (not part.CanCollide and part.Transparency > 0) then
			table.insert(list, part)
		else
			return false
		end
	end
	return false
end

local function canSee(m: Model): boolean
	local cam = Workspace.CurrentCamera
	if not cam then
		return false
	end
	local camPos = cam.CFrame.Position
	local look = cam.CFrame.LookVector
	local ignore: { Instance } = { m }
	if player.Character then
		table.insert(ignore, player.Character)
	end
	for _, name in { "ThrownFood", "CarriedFood", "ThrowArc", "Customers" } do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(ignore, f)
		end
	end
	local cosLimit = math.cos(math.rad(cfg.ViewAngle))
	for _, partName in { "MascotHead", "UpperTorso", "HumanoidRootPart", "LowerTorso" } do
		local part = m:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			local to = part.Position - camPos
			local dist = to.Magnitude
			if dist <= cfg.ViewRange and dist > 0.1 and look:Dot(to.Unit) >= cosLimit then
				local _, onScreen = cam:WorldToViewportPoint(part.Position)
				if onScreen and lineIsClear(camPos, part.Position, ignore) then
					return true
				end
			end
		end
	end
	return false
end

--------------------------------------------------------------------------
-- Audio (2D, straight to the player's speakers)
--------------------------------------------------------------------------
local output = Instance.new("AudioDeviceOutput")
output.Name = "JabijabiOutput"
output.Parent = gui

local function wireTo(ap: AudioPlayer)
	local w = Instance.new("Wire")
	w.SourceInstance = ap
	w.TargetInstance = output
	w.Parent = ap
end

local hb = cfg.Audio.Heartbeat
local heartbeat = Instance.new("AudioPlayer")
heartbeat.Name = "Heartbeat"
heartbeat.Asset = hb.Asset
heartbeat.Looping = true
heartbeat.Volume = 0
heartbeat.Parent = gui
wireTo(heartbeat)

local function updateHeartbeat(m: Model?, s: string)
	local r = m and m:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cam = Workspace.CurrentCamera
	if not r or not cam or s == "Hidden" or s == "Attacking" then
		if heartbeat.IsPlaying then
			heartbeat:Stop()
		end
		return
	end
	local d = (r.Position - cam.CFrame.Position).Magnitude
	local near = 1 - math.clamp((d - hb.NearDistance) / (hb.FarDistance - hb.NearDistance), 0, 1)
	near = near * near -- ramps up hard in the last stretch
	heartbeat.Volume = hb.FarVolume + (hb.NearVolume - hb.FarVolume) * near
	heartbeat.PlaybackSpeed = hb.FarSpeed + (hb.NearSpeed - hb.FarSpeed) * near
	if not heartbeat.IsPlaying then
		heartbeat:Play()
	end
end

local lastSent: boolean? = nil
local lastSentAt = 0
task.spawn(function()
	while true do
		task.wait(cfg.CheckRate)
		local s = status:GetAttribute("State") or "Hidden"
		local m = jabiModel()
		local seen = false
		if m and s ~= "Hidden" and s ~= "Attacking" and not player:GetAttribute("Incapacitated") then
			seen = canSee(m)
		end
		updateHeartbeat(m, s)
		local now = os.clock()
		if seen ~= lastSent or now - lastSentAt >= 0.5 then
			lastSent = seen
			lastSentAt = now
			seenRemote:FireServer(seen)
		end
	end
end)

--------------------------------------------------------------------------
-- Attack (jumpscare)
--------------------------------------------------------------------------
-- The attack sounds are created (and so loaded) when the player joins, so
-- the first jumpscare plays the instant it's triggered, not after a load.
local attackSounds: { [string]: AudioPlayer } = {}
for _, key in { "Shock", "Jumpscare", "Punch" } do
	local spec = cfg.Audio[key]
	local ap = Instance.new("AudioPlayer")
	ap.Name = key
	ap.Asset = spec.Asset
	ap.Volume = spec.Volume
	ap.Parent = gui
	wireTo(ap)
	attackSounds[key] = ap
end

local function play2D(key: string)
	local ap = attackSounds[key]
	if not ap then
		return
	end
	ap:Stop()
	ap.TimePosition = cfg.Audio[key].StartAt or 0
	ap:Play()
end

local CAM_STEP = "JabijabiJumpscare"
local attacker: Model? = nil
local attackStart = 0
local fromCF: CFrame = CFrame.identity
local shake = 0

local function endAttack()
	attacker = nil
	pcall(function()
		RunService:UnbindFromRenderStep(CAM_STEP)
	end)
	red.Visible = false
	red.BackgroundTransparency = 1
	ProximityPromptService.Enabled = true
end

local function cameraStep(dt: number)
	local cam = Workspace.CurrentCamera
	local character = player.Character
	local proot = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local m = attacker
	if not cam or not proot or not m then
		return
	end
	local head = m:FindFirstChild("MascotHead") :: BasePart?
	local headPos = if head then head.Position else m:GetPivot().Position + Vector3.new(0, 4, 0)
	-- On the floor, looking up past him at the ceiling, tilted.
	local floorEye = proot.Position + Vector3.new(0, -2.4, 0)
	local away = Vector3.new(proot.Position.X - headPos.X, 0, proot.Position.Z - headPos.Z)
	if away.Magnitude < 0.1 then
		away = Vector3.new(0, 0, 1)
	end
	floorEye += away.Unit * 0.6
	local target = CFrame.lookAt(floorEye, headPos + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, 0, math.rad(22))
	local t = math.clamp((os.clock() - attackStart) / 0.35, 0, 1)
	t = 1 - (1 - t) ^ 3
	local cf = fromCF:Lerp(target, t)
	shake = math.max(0, shake - dt * 4)
	if shake > 0 then
		cf *= CFrame.Angles((math.random() - 0.5) * shake * 0.5, (math.random() - 0.5) * shake * 0.5, (math.random() - 0.5) * shake * 0.3)
	end
	cam.CFrame = cf
end

attackRemote.OnClientEvent:Connect(function(kind: string, data: any)
	if kind == "Start" then
		attacker = data
		attackStart = os.clock()
		local cam = Workspace.CurrentCamera
		fromCF = if cam then cam.CFrame else CFrame.identity
		shake = 1
		ProximityPromptService.Enabled = false
		red.Visible = true
		red.BackgroundTransparency = 0.25
		TweenService:Create(red, TweenInfo.new(0.6), { BackgroundTransparency = 0.5 }):Play()
		heartbeat:Stop()
		play2D("Shock")
		play2D("Jumpscare")
		-- After the player's own camera (Camera + 1), so this wins.
		RunService:BindToRenderStep(CAM_STEP, Enum.RenderPriority.Camera.Value + 5, cameraStep)
	elseif kind == "Punch" then
		shake = 1
		play2D("Punch")
		red.BackgroundTransparency = 0.15
		TweenService:Create(red, TweenInfo.new(0.3), { BackgroundTransparency = 0.45 }):Play()
	elseif kind == "End" then
		endAttack()
	end
end)

-- Safety: if the attribute clears (day restarted) make sure all is undone.
player:GetAttributeChangedSignal("Incapacitated"):Connect(function()
	if not player:GetAttribute("Incapacitated") then
		endAttack()
	end
end)
player.CharacterAdded:Connect(endAttack)
