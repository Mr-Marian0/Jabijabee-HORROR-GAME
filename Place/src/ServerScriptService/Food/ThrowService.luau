-- ThrowService (ModuleScript)
-- Location: ServerScriptService > Food > ThrowService
--
-- Hold Space to aim (the client draws the arc), release to throw one carried
-- item. Everything can be thrown, cola and delivery boxes included.
--   * The client only sends its camera direction (Remotes.ThrowRequest). The
--     server checks the player, the held item and a cooldown, then works out
--     start point and speed with FoodConfig.SolveThrow (the same function the
--     client's arc preview uses: power follows the aim).
--   * Thrown food is a real physics part: it bounces off walls and floors
--     and can't pass through them. The thrower's client simulates the flight
--     (network owner) so it leaves the hand instantly.
--   * Every frame each thrown item is checked against the catch zones (tag
--     "FoodCatchZone"): fryers / grill cook what they accept, burger plates
--     take missing ingredients, customer tables take food the order still
--     needs. Anything else can be picked up again (F) until it disappears
--     after FoodConfig.Throw.Lifetime s.
--   * Phase 4: thrown food that reaches Jabijabi's hit box (also tagged
--     "FoodCatchZone") drives him off (JabijabiService.HitByThrow).
--   * A delivery box is thrown by DeliveryService.ThrowBox (it lands, stays
--     put and goes home after 20 s like a dropped box).
--
-- API: ThrowService.Start()

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local FoodVisuals = require(FoodFolder:WaitForChild("FoodVisuals"))
local FoodService = require(script.Parent:WaitForChild("FoodService"))
local StationService = require(script.Parent:WaitForChild("StationService"))
local DeliveryService = require(script.Parent:WaitForChild("DeliveryService"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))

local ThrowService = {}

local cfg = FoodConfig.Throw
local GROUP = "ThrownFood"

type Thrown = {
	model: Model,
	box: BasePart,
	item: string,
	player: Player,
	born: number,
	last: Vector3,
	tried: { [Instance]: boolean },
}
local active: { Thrown } = {}
local lastThrow: { [Player]: number } = {}
local thrownFolder: Folder

local zoneParams = OverlapParams.new()
zoneParams.FilterType = Enum.RaycastFilterType.Include
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

local function refreshZones()
	local zones = CollectionService:GetTagged("FoodCatchZone")
	zoneParams.FilterDescendantsInstances = zones
	rayParams.FilterDescendantsInstances = zones
end

local function remove(t: Thrown)
	local i = table.find(active, t)
	if i then
		table.remove(active, i)
	end
	if t.model.Parent then
		t.model:Destroy()
	end
end

--------------------------------------------------------------------------
-- Spawning
--------------------------------------------------------------------------
local function makeThrown(itemId: string): (Model?, BasePart?)
	local visual = FoodVisuals.Make(itemId, false)
	if not visual then
		return nil, nil
	end
	local _, size = visual:GetBoundingBox()
	local s = Vector3.new(math.max(size.X, cfg.MinSize), math.max(size.Y, cfg.MinSize * 0.6), math.max(size.Z, cfg.MinSize))
	local box = Instance.new("Part")
	box.Name = "ThrowBox"
	box.Size = s
	box.Transparency = 1
	box.CanCollide = true
	box.CanTouch = false
	box.CanQuery = false
	box.CollisionGroup = GROUP
	box.CustomPhysicalProperties = PhysicalProperties.new(0.6, cfg.Friction, cfg.Elasticity, 1, 100)
	box.CFrame = visual:GetPivot() * CFrame.new(0, s.Y / 2, 0)
	box.Parent = visual
	-- The visual parts ride on the collision box.
	for _, p in visual:GetDescendants() do
		if p:IsA("BasePart") and p ~= box then
			p.CanCollide = false
			p.Massless = true
			p.CollisionGroup = GROUP
			local w = Instance.new("WeldConstraint")
			w.Part0 = box
			w.Part1 = p
			w.Parent = p
		end
	end
	-- The collision box is the assembly root (it carries the mass).
	visual.PrimaryPart = box
	return visual, box
end

-- Anything thrown can be picked up again (F) until it disappears.
local function addPickup(t: Thrown)
	local attach = Instance.new("Attachment")
	attach.Name = "PickupPoint"
	attach.Parent = t.box
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ActionText = "Pick up"
	prompt.ObjectText = FoodConfig.Name(t.item)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = cfg.PickupDistance
	prompt.RequiresLineOfSight = false
	-- Own key (F / gamepad Y) and always shown: thrown food often lands next
	-- to a table or station, whose E prompt would otherwise hide this one.
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	prompt.Parent = attach
	prompt.Triggered:Connect(function(player)
		if not table.find(active, t) then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or (root.Position - t.box.Position).Magnitude > cfg.PickupDistance + 4 then
			return
		end
		if not FoodService.CanAdd(player, t.item) then
			local held = FoodService.GetHeldItem(player)
			FoodService.Feedback(player, "Your hands are full (" .. FoodConfig.NameCount(held, FoodService.GetHeldCount(player)) .. ").", "warn")
			return
		end
		remove(t)
		FoodService.AddHeld(player, t.item)
	end)
end

local function onThrowRequest(player: Player, look: any)
	local now = os.clock()
	if (lastThrow[player] or 0) + cfg.Cooldown > now then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return
	end
	local held = FoodService.GetHeldItem(player)
	if not held or not FoodConfig.CanThrow(held) or player:GetAttribute("Incapacitated") then
		return
	end
	lastThrow[player] = now
	-- Direction: the client's camera look vector, sanity-checked. Anything
	-- invalid falls back to where the character faces, and it must be
	-- roughly forward of the body (no throwing backwards through yourself).
	local dir = root.CFrame.LookVector
	if typeof(look) == "Vector3" and look.Magnitude > 0.5 and look.Magnitude < 2 and look == look then
		dir = look.Unit
	end
	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	local flatLook = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if flatDir.Magnitude > 0.1 and flatLook.Magnitude > 0.1 and flatDir.Unit:Dot(flatLook.Unit) < -0.2 then
		dir = root.CFrame.LookVector
	end
	local exclude = { character, thrownFolder, Workspace:FindFirstChild("CarriedFood") :: Instance }
	for _, z in CollectionService:GetTagged("FoodCatchZone") do
		table.insert(exclude, z)
	end
	if held == "DeliveryBox" then
		local start, vel = FoodConfig.SolveThrow(root.CFrame, root.AssemblyLinearVelocity, dir, held, exclude)
		DeliveryService.ThrowBox(player, start, vel)
		return
	end
	local start, vel = FoodConfig.SolveThrow(root.CFrame, root.AssemblyLinearVelocity, dir, held, exclude)

	local item = FoodService.TakeOne(player)
	if not item then
		return
	end
	local model, box = makeThrown(item)
	if not model or not box then
		return
	end
	model:PivotTo(CFrame.lookAt(start, start + vel))
	model.Name = "Thrown_" .. item
	model:SetAttribute("ItemId", item)
	model:SetAttribute("ThrownBy", player.UserId)
	box.AssemblyLinearVelocity = vel
	box.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 8
	model.Parent = thrownFolder
	-- The thrower's client simulates the flight: it moves the moment it
	-- appears, with no hand-over pause. The server still does the catching.
	box:SetNetworkOwner(player)
	box.AssemblyLinearVelocity = vel

	local t: Thrown = { model = model, box = box, item = item, player = player, born = now, last = start, tried = {} }
	table.insert(active, t)
	addPickup(t)
	while #active > cfg.MaxActive do
		remove(active[1])
	end
end

--------------------------------------------------------------------------
-- Catching
--------------------------------------------------------------------------
-- Returns true if the zone's owner took the item.
local function offer(zone: BasePart, t: Thrown): boolean
	local owner = zone.Parent
	while owner and not (owner:IsA("Model") and (CollectionService:HasTag(owner, "FoodStation") or CollectionService:HasTag(owner, "CustomerTable") or CollectionService:HasTag(owner, "Jabijabi"))) do
		owner = owner.Parent
	end
	if not owner then
		return false
	end
	local player = if t.player.Parent then t.player else nil
	if CollectionService:HasTag(owner, "Jabijabi") then
		-- Phase 4: food thrown at Jabijabi drives him off (the food is used up).
		local enemy = game:GetService("ServerScriptService"):FindFirstChild("Enemy")
		local mod = enemy and enemy:FindFirstChild("JabijabiService")
		return mod ~= nil and require(mod :: ModuleScript).HitByThrow(player)
	end
	if CollectionService:HasTag(owner, "FoodStation") then
		return StationService.CatchThrown(owner :: Model, t.item, player)
	end
	return CustomerService.CatchThrown(owner :: Model, t.item, player)
end

local function step()
	if #active == 0 then
		return
	end
	local now = os.clock()
	for i = #active, 1, -1 do
		local t = active[i]
		if not t or not t.model.Parent or now - t.born >= cfg.Lifetime or t.box.Position.Y < -20 then
			if t then
				remove(t)
			end
			continue
		end
		local pos = t.box.Position
		local zones = {}
		-- Fast throws: also check the line travelled since the last frame.
		local delta = pos - t.last
		if delta.Magnitude > 0.05 then
			local hit = Workspace:Raycast(t.last, delta, rayParams)
			if hit then
				table.insert(zones, hit.Instance)
			end
		end
		for _, z in Workspace:GetPartsInPart(t.box, zoneParams) do
			table.insert(zones, z)
		end
		t.last = pos
		for _, zone in zones do
			if not t.tried[zone] then
				t.tried[zone] = true -- one offer per zone per throw
				if offer(zone :: BasePart, t) then
					remove(t)
					break
				end
			end
		end
	end
end

--------------------------------------------------------------------------
-- Start
--------------------------------------------------------------------------
function ThrowService.Start()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(GROUP)
	end)
	-- Thrown food hits the building and furniture, but not other thrown food
	-- or the customers (no knocking NPCs out of their seats).
	PhysicsService:CollisionGroupSetCollidable(GROUP, GROUP, false)
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Customers")
	end)
	PhysicsService:CollisionGroupSetCollidable(GROUP, "Customers", false)

	thrownFolder = Workspace:FindFirstChild("ThrownFood") or Instance.new("Folder")
	thrownFolder.Name = "ThrownFood"
	thrownFolder:ClearAllChildren()
	thrownFolder.Parent = Workspace

	local remotes = FoodFolder:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild("ThrowRequest")
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = "ThrowRequest"
		remote.Parent = remotes
	end
	remote.OnServerEvent:Connect(onThrowRequest)

	refreshZones()
	CollectionService:GetInstanceAddedSignal("FoodCatchZone"):Connect(refreshZones)
	CollectionService:GetInstanceRemovedSignal("FoodCatchZone"):Connect(refreshZones)

	Players.PlayerRemoving:Connect(function(p)
		lastThrow[p] = nil
	end)
	RunService.Heartbeat:Connect(step)
end

return ThrowService
