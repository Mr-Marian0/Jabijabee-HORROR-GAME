-- JabijabiService (ModuleScript)
-- Location: ServerScriptService > Enemy > JabijabiService
--
-- Phase 4: Jabijabi's AI. One instance, built once and parked in
-- ServerStorage while hidden (no per-visit object churn).
--
-- States (mirrored on ReplicatedStorage.Enemy.Jabijabi, attribute "State"):
--   Hidden     not in the world; a random timer counts down to his next visit
--   Appearing  just stepped out in the front forecourt, frozen
--   Watching   a player is looking at him: he stands perfectly still
--   Waiting    nobody is looking: ResumeDelay countdown (0 = runs at once)
--   Approaching running the shortest path to the nearest player (doors open)
--   Attacking  reached a player: jumpscare, punches, then ShiftService.Fail
--
--   Hidden -> Appearing -> (Watching <-> Waiting) -> Approaching -> Attacking
--   Approaching -> Watching the moment he is seen (footsteps stop)
--   Any visible state -> Hidden when food or a box hits him (short timer),
--   or when the shift leaves "Active" (break, day over, failed).
--
-- "Seen" comes from each player's client (camera field of view + raycast,
-- see JabijabiClient), reported through Remotes.JabijabiSeen.
--
-- Reuses: ShiftService (only runs while the shift is Active; the attack ends
-- in ShiftService.Fail, the existing game over), FoodService.Feedback,
-- the DoorController (RequestOpen attribute), ThrowService / DeliveryService
-- (call HitByThrow), Roblox PathfindingService.
--
-- API:
--   JabijabiService.Start()
--   JabijabiService.HitByThrow(player?) -> bool   (true = he was driven off)
--   JabijabiService.GetState() -> string
--   JabijabiService.Debug(command, ...)           (Studio tests, see bottom)

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local EnemyFolder = ReplicatedStorage:WaitForChild("Enemy")
local cfg = require(EnemyFolder:WaitForChild("JabijabiConfig"))
local FoodFolder = ServerScriptService:WaitForChild("Food")
local ShiftService = require(FoodFolder:WaitForChild("ShiftService"))
local FoodService = require(FoodFolder:WaitForChild("FoodService"))

local JabijabiService = {}

local GROUP = "Jabijabi"
local ANIM = {
	Idle = "rbxassetid://507766388",
	Walk = "rbxassetid://913376220", -- Roblox default R15 run
}

local rng = Random.new()
local status: Configuration
local remotes: Folder
local seenRemote: RemoteEvent
local attackRemote: RemoteEvent

local state = "Hidden"
local model: Model
local humanoid: Humanoid
local root: BasePart
local hitbox: BasePart
local enemyFolder: Folder
local cuePoint: BasePart -- stays where he vanished, so the vanish cue plays there
local tracks: { [string]: AnimationTrack } = {}
local sounds: { [string]: AudioPlayer } = {}

local nextAppearAt: number? = nil
local appearEnd = 0
local waitUntil = 0
local seenBy: { [Player]: { seen: boolean, at: number } } = {}
local waypoints: { Vector3 } = {}
local wpIndex = 1
local repathAt = 0
local pathBusy = false
local doors: { { model: Model, pos: Vector3 } } = {}
local victim: Player? = nil
local attackToken = 0

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------
local function setState(s: string)
	state = s
	status:SetAttribute("State", s)
	status:SetAttribute("Present", s ~= "Hidden")
end

local function range(r: { number }, scale: number?): number
	return rng:NextNumber(r[1], r[2]) * (scale or 1)
end

local function dayScale(): number
	return cfg.DayDelayScale ^ math.max(0, ShiftService.GetDay() - 1)
end

local function speed(): number
	return cfg.ApproachSpeed + cfg.DaySpeedBonus * math.max(0, ShiftService.GetDay() - 1)
end

local function playCue(name: string)
	-- One cue at a time: a new cue cuts the previous one (no overlapping).
	for _, other in { "Vanish" } do
		local o = sounds[other]
		if o and other ~= name and o.IsPlaying then
			o:Stop()
		end
	end
	local s = sounds[name]
	if s then
		s.TimePosition = 0
		s:Play()
	end
end

local function setFootsteps(on: boolean)
	local s = sounds.Footsteps
	if s and s.IsPlaying ~= on then
		if on then
			s:Play()
		else
			s:Stop()
		end
	end
end

local function playAnim(name: string)
	for n, t in tracks do
		if n ~= name and t.IsPlaying then
			t:Stop(0.15)
		end
	end
	local t = tracks[name]
	if t and not t.IsPlaying then
		t:Play(0.15)
	end
end

local function stopMoving()
	if humanoid then
		humanoid.WalkSpeed = 0
		humanoid:MoveTo(root.Position)
	end
	setFootsteps(false)
	playAnim("Idle")
end

local function playerRoot(p: Player): BasePart?
	local c = p.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if not c or not h or h.Health <= 0 then
		return nil
	end
	return c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Nearest living player who isn't already being attacked.
local function target(): (Player?, BasePart?)
	local best, bestRoot, bestD = nil, nil, math.huge
	for _, p in Players:GetPlayers() do
		local r = playerRoot(p)
		if r and not p:GetAttribute("Incapacitated") then
			local d = if root then (r.Position - root.Position).Magnitude else 0
			if d < bestD then
				best, bestRoot, bestD = p, r, d
			end
		end
	end
	return best, bestRoot
end

local function isSeen(): boolean
	local now = os.clock()
	for p, s in seenBy do
		if p.Parent and s.seen and now - s.at <= cfg.SeenTimeout then
			return true
		end
	end
	return false
end

--------------------------------------------------------------------------
-- The model (deliberately simple: Bimbo will replace the look later)
--------------------------------------------------------------------------
local function decor(parent: Instance, name: string, shape: Enum.PartType, size: Vector3, color: Color3, material: Enum.Material, attach: BasePart, offset: CFrame)
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = true
	p.CFrame = attach.CFrame * offset
	local w = Instance.new("WeldConstraint")
	w.Part0 = attach
	w.Part1 = p
	w.Parent = p
	p.Parent = parent
	return p
end

local function makeAudio(name: string, emitter: AudioEmitter, looping: boolean)
	local spec = cfg.Audio[name]
	local ap = Instance.new("AudioPlayer")
	ap.Name = name
	ap.Asset = spec.Asset
	ap.Volume = spec.Volume
	ap.Looping = looping
	ap.Parent = emitter.Parent
	local w = Instance.new("Wire")
	w.SourceInstance = ap
	w.TargetInstance = emitter
	w.Parent = ap
	return ap
end

local function buildModel()
	local desc = Instance.new("HumanoidDescription")
	local red = Color3.fromRGB(150, 18, 22)
	local yellow = Color3.fromRGB(196, 150, 40)
	desc.HeadColor = red
	desc.TorsoColor = red
	desc.LeftArmColor = yellow
	desc.RightArmColor = yellow
	desc.LeftLegColor = Color3.fromRGB(28, 22, 22)
	desc.RightLegColor = Color3.fromRGB(28, 22, 22)
	desc.HeightScale = 1.25
	desc.WidthScale = 1.15
	desc.DepthScale = 1.1
	desc.HeadScale = 1.2
	model = Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	model.Name = "Jabijabi"
	humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.NameDisplayDistance = 0
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid.WalkSpeed = 0
	humanoid.AutoRotate = true

	-- Mascot head: a big red dome, glowing eyes, a wide black grin.
	local head = model:FindFirstChild("Head") :: BasePart
	for _, d in head:GetChildren() do
		if d:IsA("Decal") then
			d:Destroy()
		end
	end
	local look = decor(model, "MascotHead", Enum.PartType.Ball, Vector3.one * 3, red, Enum.Material.SmoothPlastic, head, CFrame.new(0, 0.5, 0))
	for _, x in { -0.55, 0.55 } do
		decor(model, "Eye", Enum.PartType.Ball, Vector3.one * 0.55, Color3.fromRGB(255, 244, 220), Enum.Material.Neon, look, CFrame.new(x, 0.25, -1.3))
		decor(model, "Pupil", Enum.PartType.Ball, Vector3.one * 0.22, Color3.new(0, 0, 0), Enum.Material.SmoothPlastic, look, CFrame.new(x, 0.25, -1.55))
	end
	decor(model, "Grin", Enum.PartType.Block, Vector3.new(1.7, 0.22, 0.3), Color3.new(0.05, 0, 0), Enum.Material.SmoothPlastic, look, CFrame.new(0, -0.55, -1.3))
	decor(model, "Crest", Enum.PartType.Block, Vector3.new(0.5, 0.9, 1.6), yellow, Enum.Material.SmoothPlastic, look, CFrame.new(0, 1.6, 0))

	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.CollisionGroup = GROUP
		end
	end

	-- Hit box for thrown food / boxes (bigger than the body, never collides).
	hitbox = Instance.new("Part")
	hitbox.Name = "HitBox"
	hitbox.Size = Vector3.new(4.6, 8, 4.6)
	hitbox.Transparency = 1
	hitbox.CanCollide = false
	hitbox.CanQuery = true
	hitbox.CanTouch = false
	hitbox.Massless = true
	hitbox.CollisionGroup = GROUP
	hitbox.CFrame = root.CFrame * CFrame.new(0, 0.6, 0)
	local hw = Instance.new("WeldConstraint")
	hw.Part0 = root
	hw.Part1 = hitbox
	hw.Parent = hitbox
	hitbox.Parent = model
	CollectionService:AddTag(hitbox, "FoodCatchZone")
	CollectionService:AddTag(hitbox, "JabijabiHitBox")
	CollectionService:AddTag(model, "Jabijabi")

	-- Audio: footsteps fade with distance; cues carry farther.
	local steps = Instance.new("AudioEmitter")
	steps.Name = "FootstepEmitter"
	local curve = table.clone(cfg.Audio.FootstepCurve)
	curve[cfg.Audio.FootstepRange] = 0
	steps:SetDistanceAttenuation(curve)
	steps.Parent = root
	sounds.Footsteps = makeAudio("Footsteps", steps, true)
	sounds.Footsteps.PlaybackSpeed = cfg.Audio.Footsteps.Speed or 1

	model.Parent = ServerStorage
end

-- Roblox's default R15 walk / idle, played on the server. Loaded on the
-- first visit (the Animator has to be in the Workspace).
local function loadAnimations()
	if next(tracks) then
		return
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
	for name, id in ANIM do
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, t = pcall(function()
			return animator:LoadAnimation(a)
		end)
		if ok and t then
			t.Looped = true
			tracks[name] = t
		end
	end
end

local function buildCuePoint()
	cuePoint = Instance.new("Part")
	cuePoint.Name = "JabijabiCue"
	cuePoint.Anchored = true
	cuePoint.CanCollide = false
	cuePoint.CanQuery = false
	cuePoint.CanTouch = false
	cuePoint.Transparency = 1
	cuePoint.Size = Vector3.one
	local e = Instance.new("AudioEmitter")
	e:SetDistanceAttenuation({ [0] = 1, [30] = 0.6, [cfg.Audio.CueRange] = 0 })
	e.Parent = cuePoint
	sounds.Vanish = makeAudio("Vanish", e, false)
	cuePoint.Parent = enemyFolder
end

--------------------------------------------------------------------------
-- Appearing / leaving
--------------------------------------------------------------------------
local function schedule(delayRange: { number })
	nextAppearAt = os.clock() + range(delayRange, dayScale())
	status:SetAttribute("NextAppearIn", math.floor(nextAppearAt - os.clock()))
end

local function hide()
	setFootsteps(false)
	for _, t in tracks do
		t:Stop(0)
	end
	waypoints = {}
	if model.Parent ~= ServerStorage then
		model.Parent = ServerStorage
	end
	setState("Hidden")
end

local function spotIsClear(pos: Vector3): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }
	local parts = Workspace:GetPartBoundsInBox(CFrame.new(pos + Vector3.new(0, 4, 0)), Vector3.new(3.4, 6.5, 3.4), params)
	for _, p in parts do
		if p.CanCollide then
			return false
		end
	end
	return true
end

local function appear(): boolean
	local _, troot = target()
	if not troot then
		return false
	end
	local spots = table.clone(cfg.SpawnPoints)
	-- shuffle so visits are unpredictable
	for i = #spots, 2, -1 do
		local j = rng:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	for _, spot in spots do
		if (spot - troot.Position).Magnitude >= cfg.MinSpawnDistance and spotIsClear(spot) then
			local entrance = Vector3.new(-59.5, spot.Y, 0)
			local floor = Workspace:Raycast(spot + Vector3.new(0, 6, 0), Vector3.new(0, -12, 0))
			local y = if floor then floor.Position.Y else spot.Y
			local height = humanoid.HipHeight + root.Size.Y / 2
			model:PivotTo(CFrame.lookAt(Vector3.new(spot.X, y + height, spot.Z), Vector3.new(entrance.X, y + height, entrance.Z)))
			root.Anchored = false
			model.Parent = enemyFolder
			loadAnimations()
			pcall(function()
				root:SetNetworkOwner(nil) -- the server moves him
			end)
			stopMoving()
			appearEnd = os.clock() + cfg.AppearTime
			setState("Appearing")
			return true
		end
	end
	return false
end

-- Driven off by a thrown item: vanish, short timer.
function JabijabiService.HitByThrow(player: Player?): boolean
	if state == "Hidden" or state == "Attacking" then
		return false
	end
	cuePoint.Position = root.Position
	playCue("Vanish")
	hide()
	schedule(cfg.HitRespawnDelay)
	if player then
		FoodService.Feedback(player, "Jabijabi vanished... for now.", "success")
	end
	return true
end

--------------------------------------------------------------------------
-- Approaching: shortest path, around tables and walls, opening doors
--------------------------------------------------------------------------
local function computePath(goal: Vector3)
	if pathBusy then
		return
	end
	pathBusy = true
	task.spawn(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = cfg.AgentRadius,
			AgentHeight = cfg.AgentHeight,
			AgentCanJump = false,
			AgentCanClimb = false,
			WaypointSpacing = 3,
			Costs = { Door = 2 },
		})
		local ok = pcall(function()
			path:ComputeAsync(root.Position, goal)
		end)
		pathBusy = false
		if state ~= "Approaching" then
			return
		end
		if ok and path.Status == Enum.PathStatus.Success then
			local list = {}
			for _, wp in path:GetWaypoints() do
				table.insert(list, wp.Position)
			end
			waypoints = list
			wpIndex = math.min(2, #list)
		end
	end)
end

local function openNearbyDoors()
	for _, d in doors do
		if not d.model:GetAttribute("IsOpen") and not d.model:GetAttribute("Locked") then
			local flat = Vector3.new(d.pos.X - root.Position.X, 0, d.pos.Z - root.Position.Z)
			if flat.Magnitude <= cfg.DoorOpenDistance then
				d.model:SetAttribute("RequestOpen", true)
			end
		end
	end
end

local function clearLine(a: Vector3, b: Vector3, ignore: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(a, b - a, params)
	return hit == nil or not hit.Instance.CanCollide
end

local startAttack -- forward declaration

local function approachStep(now: number)
	local p, troot = target()
	if not p or not troot then
		stopMoving()
		return
	end
	-- Reached?
	local delta = troot.Position - root.Position
	if Vector3.new(delta.X, 0, delta.Z).Magnitude <= cfg.AttackRange and math.abs(delta.Y) < 5 then
		local ignore: { Instance } = { model, p.Character :: Instance }
		local thrown = Workspace:FindFirstChild("ThrownFood")
		if thrown then
			table.insert(ignore, thrown)
		end
		if clearLine(root.Position, troot.Position, ignore) then
			startAttack(p, troot)
			return
		end
	end
	if now >= repathAt then
		repathAt = now + cfg.RepathInterval
		computePath(troot.Position)
	end
	openNearbyDoors()
	humanoid.WalkSpeed = speed()
	local wp = waypoints[wpIndex]
	if wp then
		local flat = Vector3.new(wp.X - root.Position.X, 0, wp.Z - root.Position.Z)
		if flat.Magnitude < 1.6 and wpIndex < #waypoints then
			wpIndex += 1
			wp = waypoints[wpIndex]
		end
		humanoid:MoveTo(wp)
		playAnim("Walk")
		setFootsteps(true)
	else
		humanoid:MoveTo(root.Position)
		playAnim("Idle")
		setFootsteps(false)
	end
end

--------------------------------------------------------------------------
-- Attack: jumpscare, punches, the existing game over
--------------------------------------------------------------------------
local function release(p: Player)
	local r = playerRoot(p)
	if r then
		r.Anchored = false
	end
	p:SetAttribute("Incapacitated", nil)
	attackRemote:FireClient(p, "End")
end

local function swingArm(side: string, out: boolean)
	-- Arms swing on the shoulder joint if the rig uses Motor6Ds; otherwise
	-- the lunge below still sells the hit.
	local upper = model:FindFirstChild(side .. "UpperArm")
	local joint = upper and upper:FindFirstChild(side .. "Shoulder")
	if joint and joint:IsA("Motor6D") then
		local base = joint:GetAttribute("BaseC0") or joint.C0
		joint:SetAttribute("BaseC0", base)
		joint.C0 = if out then base * CFrame.Angles(math.rad(100), 0, 0) else base
	end
end

startAttack = function(p: Player, troot: BasePart)
	setState("Attacking")
	attackToken += 1
	local token = attackToken
	victim = p
	setFootsteps(false)
	playAnim("Idle")
	humanoid.WalkSpeed = 0
	-- Freeze the player (no moving, no interacting) and stand over them.
	troot.Anchored = true
	p:SetAttribute("Incapacitated", true)
	local toMe = Vector3.new(root.Position.X - troot.Position.X, 0, root.Position.Z - troot.Position.Z)
	if toMe.Magnitude < 0.1 then
		toMe = troot.CFrame.LookVector
	end
	toMe = toMe.Unit
	local standAt = Vector3.new(troot.Position.X, root.Position.Y, troot.Position.Z) + toMe * 2.4
	root.Anchored = true
	model:PivotTo(CFrame.lookAt(standAt, Vector3.new(troot.Position.X, standAt.Y, troot.Position.Z)))
	attackRemote:FireClient(p, "Start", model)
	task.spawn(function()
		task.wait(0.35) -- the camera drops first
		local home = root.CFrame
		for i = 1, cfg.PunchCount do
			if token ~= attackToken then
				return
			end
			local side = if i % 2 == 0 then "Left" else "Right"
			swingArm(side, true)
			TweenService:Create(root, TweenInfo.new(cfg.PunchInterval * 0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = home * CFrame.new(0, -0.6, -0.9) * CFrame.Angles(math.rad(-14), 0, 0) }):Play()
			attackRemote:FireClient(p, "Punch", i)
			task.wait(cfg.PunchInterval * 0.5)
			swingArm(side, false)
			TweenService:Create(root, TweenInfo.new(cfg.PunchInterval * 0.4), { CFrame = home }):Play()
			task.wait(cfg.PunchInterval * 0.5)
		end
		task.wait(cfg.AttackHold)
		if token == attackToken then
			ShiftService.Fail(cfg.FailReason)
		end
	end)
end

--------------------------------------------------------------------------
-- The state machine
--------------------------------------------------------------------------
local function tick()
	local now = os.clock()
	if state == "Attacking" then
		return
	end
	if not ShiftService.IsRunning() then
		if state ~= "Hidden" then
			hide()
		end
		nextAppearAt = nil
		return
	end
	if not nextAppearAt and state == "Hidden" then
		schedule(cfg.FirstAppearDelay)
	end
	if state == "Hidden" then
		if nextAppearAt and now >= nextAppearAt then
			if not appear() then
				nextAppearAt = now + 3 -- nowhere safe right now: try again shortly
			end
		end
		return
	end
	local seen = isSeen()
	if state == "Appearing" then
		if now >= appearEnd then
			waitUntil = now + cfg.ResumeDelay
			setState(if seen then "Watching" else "Waiting")
		end
	elseif state == "Watching" then
		if not seen then
			waitUntil = now + cfg.ResumeDelay
			if cfg.ResumeDelay <= 0 then
				-- No delay: he breaks into a run on this very tick.
				setState("Approaching")
				repathAt = 0
				waypoints = {}
				approachStep(now)
			else
				setState("Waiting")
			end
		end
	elseif state == "Waiting" then
		if seen then
			setState("Watching")
		elseif now >= waitUntil then
			setState("Approaching")
			repathAt = 0
			waypoints = {}
		end
	elseif state == "Approaching" then
		if seen then
			stopMoving()
			setState("Watching")
		else
			approachStep(now)
		end
	end
end

--------------------------------------------------------------------------
-- Start
--------------------------------------------------------------------------
local function setupDoors()
	for _, d in CollectionService:GetTagged("RestaurantDoor") do
		if d:IsA("Model") and not d:GetAttribute("VisualOnly") then
			table.insert(doors, { model = d, pos = d:GetBoundingBox().Position })
			-- Paths may run through doors (he opens them as he arrives).
			for _, leaf in d:GetChildren() do
				if leaf:IsA("BasePart") and leaf:GetAttribute("OpenAngle") ~= nil and not leaf:FindFirstChild("JabiDoorPath") then
					local m = Instance.new("PathfindingModifier")
					m.Name = "JabiDoorPath"
					m.Label = "Door"
					m.PassThrough = true
					m.Parent = leaf
				end
			end
		end
	end
end

function JabijabiService.GetState(): string
	return state
end

function JabijabiService.Start()
	status = EnemyFolder:FindFirstChild("Jabijabi") :: Configuration
	if not status then
		status = Instance.new("Configuration")
		status.Name = "Jabijabi"
		status.Parent = EnemyFolder
	end
	remotes = EnemyFolder:FindFirstChild("Remotes") :: Folder
	if not remotes then
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = EnemyFolder
	end
	local function remote(name: string): RemoteEvent
		local r = remotes:FindFirstChild(name) :: RemoteEvent
		if not r then
			r = Instance.new("RemoteEvent")
			r.Name = name
			r.Parent = remotes
		end
		return r
	end
	seenRemote = remote("JabijabiSeen")
	attackRemote = remote("JabijabiAttack")

	pcall(function()
		PhysicsService:RegisterCollisionGroup(GROUP)
	end)
	for _, other in { "Customers", "ThrownFood" } do
		pcall(function()
			PhysicsService:RegisterCollisionGroup(other)
		end)
		PhysicsService:CollisionGroupSetCollidable(GROUP, other, false)
	end

	enemyFolder = Workspace:FindFirstChild("Enemy") :: Folder
	if not enemyFolder then
		enemyFolder = Instance.new("Folder")
		enemyFolder.Name = "Enemy"
		enemyFolder.Parent = Workspace
	end
	buildModel()
	buildCuePoint()
	setupDoors()
	setState("Hidden")

	seenRemote.OnServerEvent:Connect(function(player, seen)
		seenBy[player] = { seen = seen == true, at = os.clock() }
	end)
	Players.PlayerRemoving:Connect(function(p)
		seenBy[p] = nil
		if victim == p then
			victim = nil
		end
	end)

	ShiftService.PhaseChanged.Event:Connect(function(phase)
		if phase == "Active" then
			-- New day, break over, or a failed day restarting: free the
			-- victim, start a fresh first-visit timer.
			if victim then
				local p = victim
				victim = nil
				attackToken += 1
				root.Anchored = false
				release(p)
			end
			if state == "Attacking" then
				hide()
			end
			schedule(cfg.FirstAppearDelay)
		elseif state == "Attacking" and phase ~= "Failed" then
			-- The break or the end of the day arrived mid-attack: no attacks
			-- outside the Active shift, so call it off and let the player go.
			attackToken += 1
			if victim then
				local p = victim
				victim = nil
				release(p)
			end
			root.Anchored = false
			hide()
			nextAppearAt = nil
		elseif state ~= "Attacking" then
			-- Break, day over, failed by customers: he's gone.
			hide()
			nextAppearAt = nil
		end
	end)

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= cfg.Tick then
			acc = 0
			tick()
		end
	end)
end

--------------------------------------------------------------------------
-- Studio test hook: ServerStorage.JabijabiDebug (BindableFunction)
--   :Invoke("Appear")        appear now
--   :Invoke("State")         current state
--   :Invoke("Hide")          vanish (schedules the next visit)
--   :Invoke("Seen", bool)    pretend a player is / isn't looking (5 s)
--------------------------------------------------------------------------
function JabijabiService.Debug(cmd: string, a: any): any
	if cmd == "Appear" then
		if state == "Hidden" then
			return appear()
		end
		return false
	elseif cmd == "Hide" then
		hide()
		schedule(cfg.AppearDelay)
		return true
	elseif cmd == "Seen" then
		local p = Players:GetPlayers()[1]
		if p then
			seenBy[p] = { seen = a == true, at = os.clock() + 3.5 }
		end
		return true
	elseif cmd == "Pos" then
		return if model.Parent == enemyFolder then root.Position else nil
	end
	return state
end

if RunService:IsStudio() then
	local f = ServerStorage:FindFirstChild("JabijabiDebug") or Instance.new("BindableFunction")
	f.Name = "JabijabiDebug"
	f.Parent = ServerStorage
	f.OnInvoke = function(...)
		return JabijabiService.Debug(...)
	end
end

return JabijabiService
