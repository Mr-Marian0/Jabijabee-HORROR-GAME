-- DeliveryService (ModuleScript)
-- Location: ServerScriptService > Food > DeliveryService
--
-- Phase 2: random deliveries, carrying boxes, shelving the contents and the
-- unprocessed-box counter. Everything is decided here on the server; clients
-- only press ProximityPrompts (and Space, through ThrowService).
--
-- Update 1.1: no unpacking table or recycler. Boxes arrive open with their
-- contents showing, a carried box can be thrown (hold Space, release:
-- ThrowBox) and picked up again, a box left on the floor for DeliveryConfig.DropReturnTime seconds goes back to
-- the spot it arrived on, and an empty box disappears by itself.
--
-- Box life cycle (attributes on each box Model, tag "DeliveryBox"):
--   State     Opened -> Processed (every line shelved; then removed)
--   Location  Receiving | Thrown (in the air) | Dropped | Carried
--   Contents  what it arrived with   ("BurgerBun=4,RawPatty=4")
--   Remaining what is still in it    (shrinks as shelves are stocked)
--
-- Public API (for the future shift / objective systems):
--   DeliveryService.SpawnDelivery(boxTypeId?) -> box?   (respects the limits)
--   DeliveryService.SetArrivalsEnabled(bool)
--   DeliveryService.GetUnprocessedCount() -> number
--   DeliveryService.GetObjectiveCount() -> number      (uses Objective.CountRule)
--   DeliveryService.Changed (BindableEvent) fires whenever a count changes.
-- The counts are also mirrored on ReplicatedStorage.Food.DeliveryStatus.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local DeliveryConfig = require(FoodFolder:WaitForChild("DeliveryConfig"))
local InventoryConfig = require(FoodFolder:WaitForChild("InventoryConfig"))
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local FoodService = require(script.Parent:WaitForChild("FoodService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))

local DeliveryService = {}
DeliveryService.Changed = Instance.new("BindableEvent")

local BOX_SIZE = Vector3.new(1.8, 1.2, 1.4)
local CARRY_OFFSET = CFrame.new(0, -0.15, -2.2) -- low in front of the camera
local BOX_COLORS = {
	Unopened = Color3.fromRGB(176, 136, 90),
	Opened = Color3.fromRGB(196, 160, 110),
	Processed = Color3.fromRGB(120, 100, 76),
}

local status = FoodFolder:FindFirstChild("DeliveryStatus")
if not status then
	status = Instance.new("Configuration")
	status.Name = "DeliveryStatus"
	status.Parent = FoodFolder
end

local boxes: { [Model]: any } = {} -- box model -> record
local carried: { [Player]: Model } = {}
local lastInteract: { [Player]: number } = {}
local nextId = 0
local delivered = 0
local arrivalsEnabled = true
local rng = Random.new()

local deliveriesFolder: Folder
local receiving: Model?

--------------------------------------------------------------------------
-- Counters
--------------------------------------------------------------------------
local function countBy(rule: string): number
	local n = 0
	local now = os.clock()
	for _, rec in boxes do
		if rule == "TotalDelivered" then
			n += 1
		elseif rec.model:GetAttribute("State") ~= "Processed" then
			if rule ~= "Overdue" or now - rec.arrived >= DeliveryConfig.Objective.OverdueAfter then
				n += 1
			end
		end
	end
	if rule == "TotalDelivered" then
		return delivered
	end
	return n
end

local function publish()
	local objective = DeliveryConfig.Objective
	local count = countBy(objective.CountRule)
	status:SetAttribute("Delivered", delivered)
	status:SetAttribute("Unprocessed", countBy("Unprocessed"))
	status:SetAttribute("Overdue", countBy("Overdue"))
	status:SetAttribute("ObjectiveRule", objective.CountRule)
	status:SetAttribute("ObjectiveThreshold", objective.Threshold)
	status:SetAttribute("ObjectiveCount", count)
	status:SetAttribute("ObjectiveReached", count >= objective.Threshold)
	DeliveryService.Changed:Fire()
end

function DeliveryService.GetUnprocessedCount(): number
	return countBy("Unprocessed")
end

function DeliveryService.GetObjectiveCount(): number
	return countBy(DeliveryConfig.Objective.CountRule)
end

--------------------------------------------------------------------------
-- Box model
--------------------------------------------------------------------------
local function newPart(parent, name, size, cf, color, material)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.Parent = parent
	return p
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function makeBoxModel(id: number, typeId: string, def): Model
	local m = Instance.new("Model")
	m.Name = "Delivery_" .. id
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local body = newPart(m, "Body", BOX_SIZE, CFrame.new(0, BOX_SIZE.Y / 2, 0), BOX_COLORS.Unopened, Enum.Material.Cardboard)
	body.CanCollide = true
	body.CanQuery = true
	m.PrimaryPart = body
	-- Tape across the top, flaps (open when the box is opened).
	local tape = newPart(m, "Tape", Vector3.new(0.35, 0.03, BOX_SIZE.Z + 0.02), body.CFrame * CFrame.new(0, BOX_SIZE.Y / 2 + 0.01, 0), Color3.fromRGB(200, 60, 50))
	weld(body, tape)
	for i, side in { -1, 1 } do
		local flap = newPart(m, "Flap" .. i, Vector3.new(BOX_SIZE.X / 2, 0.05, BOX_SIZE.Z), body.CFrame * CFrame.new(side * BOX_SIZE.X / 4, BOX_SIZE.Y / 2 + 0.02, 0), BOX_COLORS.Unopened, Enum.Material.Cardboard)
		weld(body, flap)
	end
	-- Label on the long side.
	local gui = Instance.new("SurfaceGui")
	gui.Name = "LabelGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(40, 30, 20)
	text.Text = "DELIVERY #" .. id .. "\n" .. def.Label
	text.Parent = gui
	gui.Parent = body

	-- Status billboard (text filled in by DeliveryClient from the attributes).
	local bb = Instance.new("BillboardGui")
	bb.Name = "StatusGui"
	bb.Size = UDim2.fromScale(4, 1)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 1.6, 0)
	bb.MaxDistance = 14
	bb.LightInfluence = 0
	local st = Instance.new("TextLabel")
	st.Name = "Status"
	st.BackgroundTransparency = 1
	st.Size = UDim2.fromScale(1, 1)
	st.Font = Enum.Font.GothamMedium
	st.TextScaled = true
	st.TextColor3 = Color3.fromRGB(240, 236, 228)
	st.TextStrokeTransparency = 0.4
	st.Text = ""
	st.Parent = bb
	bb.Parent = body

	-- Prompt: E = pick up.
	local attach = Instance.new("Attachment")
	attach.Name = "Interact"
	attach.Position = Vector3.new(0, 0.4, 0)
	attach.Parent = body
	local pick = Instance.new("ProximityPrompt")
	pick.Name = "PickPrompt"
	pick.ObjectText = "Delivery #" .. id
	pick.ActionText = "Pick up"
	pick.MaxActivationDistance = 5
	pick.RequiresLineOfSight = false
	pick.Parent = attach

	m:SetAttribute("BoxId", id)
	m:SetAttribute("BoxType", typeId)
	m:SetAttribute("BoxLabel", def.Label)
	m:SetAttribute("State", "Opened") -- contents always visible (Update 1.1)
	m:SetAttribute("Location", "Receiving")
	local contents = DeliveryConfig.Encode(def.Contents)
	m:SetAttribute("Contents", contents)
	m:SetAttribute("Remaining", contents)
	return m
end

-- Little coloured cartons inside an opened box, one per remaining line.
local function renderContents(rec)
	local m = rec.model
	for _, c in m:GetChildren() do
		if c.Name == "ContentItem" then
			c:Destroy()
		end
	end
	local body = m.PrimaryPart
	local flaps = { m:FindFirstChild("Flap1"), m:FindFirstChild("Flap2") }
	local state = m:GetAttribute("State")
	body.Color = BOX_COLORS[state] or BOX_COLORS.Unopened
	local tape = m:FindFirstChild("Tape")
	if tape then
		tape.Transparency = if state == "Unopened" then 0 else 1
	end
	for i, flap in flaps do
		if flap then
			flap.Color = body.Color
			-- Opened: flaps fold out to the sides.
			local side = if i == 1 then -1 else 1
			local wc = flap:FindFirstChildOfClass("WeldConstraint")
			if wc then
				wc.Enabled = false
			end
			if state == "Unopened" then
				flap.CFrame = body.CFrame * CFrame.new(side * BOX_SIZE.X / 4, BOX_SIZE.Y / 2 + 0.02, 0)
			else
				flap.CFrame = body.CFrame * CFrame.new(side * (BOX_SIZE.X / 2 + 0.25), BOX_SIZE.Y / 2 - 0.05, 0) * CFrame.Angles(0, 0, math.rad(-side * 70))
			end
			if wc then
				wc.Enabled = true
			end
		end
	end
	if state ~= "Opened" then
		return
	end
	local remaining = DeliveryConfig.Decode(m:GetAttribute("Remaining"))
	local i = 0
	for _, s in InventoryConfig.List do
		local id = s.Id
		if not remaining[id] then
			continue
		end
		i += 1
		local supply = InventoryConfig.Supplies[id]
		local shelf = supply and InventoryConfig.Shelves[supply.Shelf]
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local p = newPart(m, "ContentItem", Vector3.new(0.45, 0.35, 0.45), body.CFrame * CFrame.new((col - 1) * 0.55, BOX_SIZE.Y / 2 + 0.05, (row - 0.5) * 0.55), if shelf then shelf.Color else Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
		p.Anchored = body.Anchored -- a carried box must stay unanchored
		weld(body, p)
	end
end

local function setPrompts(rec, enabled: boolean)
	local body = rec.model.PrimaryPart
	for _, d in body:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			d.Enabled = enabled
		end
	end
	local bb = body:FindFirstChild("StatusGui")
	if bb then
		bb.Enabled = enabled
	end
end

-- Anchors a box at a world spot (its bottom centre).
local function rest(rec, cf: CFrame, location: string, slot: string?)
	local m = rec.model
	local body = m.PrimaryPart
	for _, w in body:GetChildren() do
		if w:IsA("WeldConstraint") and w.Name == "CarryWeld" then
			w:Destroy()
		end
	end
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
		end
	end
	m:PivotTo(cf * CFrame.new(0, BOX_SIZE.Y / 2, 0))
	body.CanCollide = true
	body.CanQuery = true
	rec.slot = slot
	m:SetAttribute("Location", location)
	m:SetAttribute("CarriedBy", nil)
	setPrompts(rec, true)
	renderContents(rec)
end

--------------------------------------------------------------------------
-- Spots: receiving area
--------------------------------------------------------------------------
local function slotsOf(model: Model?): { Attachment }
	local out = {}
	if not model then
		return out
	end
	local anchor = model:FindFirstChild("SlotAnchor")
	if anchor then
		for _, a in anchor:GetChildren() do
			if a:IsA("Attachment") then
				table.insert(out, a)
			end
		end
	end
	table.sort(out, function(a, b)
		return a.Name < b.Name
	end)
	return out
end

local function slotTaken(slotKey: string): boolean
	for _, rec in boxes do
		if rec.slot == slotKey and rec.model:GetAttribute("Location") ~= "Carried" then
			return true
		end
	end
	return false
end

-- A receiving spot is free if no box claims it and nothing (a player, a
-- stray part) is standing in the space the box would fill.
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
local function spotClear(a: Attachment): boolean
	local cf = a.WorldCFrame * CFrame.new(0, BOX_SIZE.Y / 2 + 0.1, 0)
	overlap.FilterDescendantsInstances = { receiving :: Instance }
	local parts = Workspace:GetPartBoundsInBox(cf, BOX_SIZE + Vector3.new(0.6, 0, 0.6), overlap)
	return #parts == 0
end

local function freeReceivingSlots(): { Attachment }
	local free = {}
	for _, a in slotsOf(receiving) do
		if not slotTaken("R" .. a.Name) and spotClear(a) then
			table.insert(free, a)
		end
	end
	return free
end

--------------------------------------------------------------------------
-- Arrivals
--------------------------------------------------------------------------
local arrivalSound: AudioPlayer?

local function pickBoxType(): string
	local total = 0
	for _, def in DeliveryConfig.BoxTypes do
		total += def.Weight
	end
	local roll = rng:NextNumber(0, total)
	local last
	for id, def in DeliveryConfig.BoxTypes do
		last = id
		roll -= def.Weight
		if roll <= 0 then
			return id
		end
	end
	return last
end

local function announce()
	if arrivalSound then
		arrivalSound:Play()
	end
	local light = receiving and receiving:FindFirstChild("ArrivalLight")
	if light then
		local glow = light:FindFirstChild("Glow") :: PointLight?
		light.Material = Enum.Material.Neon
		light.Color = Color3.fromRGB(255, 120, 40)
		if glow then
			glow.Brightness = 2
		end
		task.delay(6, function()
			if light.Parent then
				light.Material = Enum.Material.SmoothPlastic
				light.Color = Color3.fromRGB(90, 30, 20)
				if glow then
					glow.Brightness = 0
				end
			end
		end)
	end
	for _, p in Players:GetPlayers() do
		FoodService.Feedback(p, "A delivery just arrived in the stockroom.", "info")
	end
end

function DeliveryService.SpawnDelivery(typeId: string?): Model?
	if not receiving or DeliveryService.GetUnprocessedCount() >= DeliveryConfig.MaxActiveBoxes then
		return nil
	end
	local free = freeReceivingSlots()
	if #free == 0 then
		return nil
	end
	typeId = typeId or pickBoxType()
	local def = DeliveryConfig.BoxTypes[typeId]
	if not def then
		return nil
	end
	local slot = free[rng:NextInteger(1, #free)]
	nextId += 1
	delivered += 1
	local m = makeBoxModel(nextId, typeId, def)
	local rec = { model = m, arrived = os.clock() }
	boxes[m] = rec
	m.Parent = deliveriesFolder
	rec.homeCF = slot.WorldCFrame * CFrame.Angles(0, math.rad(rng:NextNumber(-12, 12)), 0)
	rec.homeSlot = "R" .. slot.Name
	rest(rec, rec.homeCF, "Receiving", rec.homeSlot)
	CollectionService:AddTag(m, "DeliveryBox")
	announce()
	publish()
	return m
end

function DeliveryService.SetArrivalsEnabled(enabled: boolean)
	arrivalsEnabled = enabled
end

local function arrivalLoop()
	task.wait(DeliveryConfig.FirstArrivalDelay)
	while true do
		local ok = arrivalsEnabled and DeliveryService.SpawnDelivery() ~= nil
		if ok or not arrivalsEnabled then
			task.wait(rng:NextNumber(DeliveryConfig.MinInterval, DeliveryConfig.MaxInterval))
		else
			-- Full (limit reached or every spot blocked): check again shortly.
			task.wait(DeliveryConfig.RetryDelay)
		end
	end
end

--------------------------------------------------------------------------
-- Interactions (all validated here)
--------------------------------------------------------------------------
local function canAct(player: Player, near: Vector3, range: number): boolean
	local now = os.clock()
	if (lastInteract[player] or 0) + DeliveryConfig.InteractCooldown > now then
		return false
	end
	lastInteract[player] = now
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return false
	end
	return (root.Position - near).Magnitude <= range + 4
end

local function heldBox(player: Player): Model?
	local m = carried[player]
	if m and boxes[m] and FoodService.GetHeldItem(player) == "DeliveryBox" then
		return m
	end
	return nil
end

local function pickUp(player: Player, rec)
	local m = rec.model
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	setPrompts(rec, false)
	local body = m.PrimaryPart
	body.CanCollide = false
	body.CanQuery = false
	m:PivotTo(root.CFrame * CARRY_OFFSET)
	local w = Instance.new("WeldConstraint")
	w.Name = "CarryWeld"
	w.Part0 = root
	w.Part1 = body
	w.Parent = body
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
		end
	end
	rec.slot = nil
	rec.dropToken = (rec.dropToken or 0) + 1 -- cancels a pending return
	m:SetAttribute("Location", "Carried")
	m:SetAttribute("CarriedBy", player.UserId)
	m:SetAttribute("ReturnAt", nil)
	carried[player] = m
	player:SetAttribute("HeldBoxId", m:GetAttribute("BoxId"))
	FoodService.SetHeldItem(player, "DeliveryBox")
end

local function letGo(player: Player)
	carried[player] = nil
	player:SetAttribute("HeldBoxId", nil)
	if FoodService.GetHeldItem(player) == "DeliveryBox" then
		FoodService.SetHeldItem(player, nil)
	end
end

local function onPickPrompt(rec, player: Player)
	if not canAct(player, rec.model.PrimaryPart.Position, 5) then
		return
	end
	local action, _, reason = DeliveryConfig.EvaluatePickup(DeliveryConfig.ReadBox(rec.model), FoodService.GetHeldItem(player))
	if action ~= "PickUp" then
		if reason then
			FoodService.Feedback(player, reason, "warn")
		end
		return
	end
	pickUp(player, rec)
end

local function updateShelf(slotModel: Model)
	local id = slotModel:GetAttribute("SupplyId")
	local n = InventoryService.Get(id)
	local tag = slotModel:FindFirstChild("CountTag")
	local label = tag and tag:FindFirstChild("Count", true)
	if label then
		label.Text = tostring(n)
	end
	-- Cartons on the shelf: one per 2 units, up to 8 (4 per board).
	local spot = slotModel:FindFirstChild("StockSpot")
	if not spot then
		return
	end
	for _, c in slotModel:GetChildren() do
		if c.Name == "StockCarton" then
			c:Destroy()
		end
	end
	local cartons = math.min(8, math.ceil(n / 2))
	for i = 1, cartons do
		local board = if i <= 4 then 0 else 1
		local k = (i - 1) % 4
		local p = Instance.new("Part")
		p.Name = "StockCarton"
		p.Size = Vector3.new(0.6, 0.7, 0.8)
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Color = spot:GetAttribute("Color") or Color3.new(1, 1, 1)
		p.Material = Enum.Material.Cardboard
		p.CFrame = spot.CFrame * CFrame.new((k - 1.5) * 0.68, board * 2.3 + 0.35, 0)
		p.Parent = slotModel
	end
end

local function onShelfPrompt(slotModel: Model, prompt: ProximityPrompt, player: Player)
	if not canAct(player, (prompt.Parent :: Attachment).WorldPosition, prompt.MaxActivationDistance) then
		return
	end
	local id = slotModel:GetAttribute("SupplyId")
	local m = heldBox(player)
	local action, _, reason = DeliveryConfig.EvaluateShelf(id, FoodService.GetHeldItem(player), if m then DeliveryConfig.ReadBox(m) else nil)
	if action ~= "Deposit" or not m then
		if reason then
			FoodService.Feedback(player, reason, "warn")
		end
		return
	end
	local remaining = DeliveryConfig.Decode(m:GetAttribute("Remaining"))
	local n = remaining[id]
	remaining[id] = nil -- removed before stock goes up: can't be shelved twice
	m:SetAttribute("Remaining", DeliveryConfig.Encode(remaining))
	local total = InventoryService.Add(id, n)
	local supply = InventoryConfig.Supplies[id]
	FoodService.Feedback(player, "+" .. n .. " " .. InventoryConfig.Name(id) .. " (now " .. total .. " " .. supply.Unit .. ")", "success")
	if next(remaining) == nil then
		-- Empty: no recycling any more, the box just goes away.
		m:SetAttribute("State", "Processed")
		letGo(player)
		boxes[m] = nil
		m:Destroy()
		task.delay(1.2, function()
			FoodService.Feedback(player, "Box empty and cleared away.", "info")
		end)
		publish()
		return
	end
	renderContents(boxes[m])
	publish()
end

-- Puts a box back on the spot it arrived on (or any free receiving spot).
local function returnHome(rec)
	local spot = rec.homeCF
	local key = rec.homeSlot
	if key and slotTaken(key) then
		local free = freeReceivingSlots()[1]
		if free then
			spot, key = free.WorldCFrame, "R" .. free.Name
		end
	end
	if not spot then
		local anchor = receiving and receiving:FindFirstChild("SlotAnchor")
		spot = if anchor then (anchor :: BasePart).CFrame * CFrame.new(-3, -0.1, 0) else CFrame.new(70, 1, 30)
	end
	rest(rec, spot, "Receiving", key)
	rec.model:SetAttribute("ReturnAt", nil)
end

-- Hold Space / release while carrying a box: throw it (it's heavy, so it
-- goes slower and barely bounces). Once it settles it stays where it landed;
-- left there for DropReturnTime seconds, it goes back to its arrival spot.
-- Until then anyone can pick it up again.
local function scheduleReturn(rec)
	local m = rec.model
	rec.dropToken = (rec.dropToken or 0) + 1
	local token = rec.dropToken
	local wait = DeliveryConfig.DropReturnTime
	m:SetAttribute("ReturnAt", Workspace:GetServerTimeNow() + wait)
	task.delay(wait, function()
		if boxes[m] and rec.dropToken == token and m:GetAttribute("Location") == "Dropped" then
			returnHome(rec)
		end
	end)
end

function DeliveryService.ThrowBox(player: Player, start: Vector3, velocity: Vector3): boolean
	local m = heldBox(player)
	local rec = m and boxes[m]
	if not rec or not m then
		return false
	end
	letGo(player)
	local body = m.PrimaryPart
	for _, w in body:GetChildren() do
		if w:IsA("WeldConstraint") and w.Name == "CarryWeld" then
			w:Destroy()
		end
	end
	local look = Vector3.new(velocity.X, 0, velocity.Z)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	m:PivotTo(CFrame.lookAt(start, start + look.Unit))
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
		end
	end
	body.CanCollide = true
	body.CanQuery = true
	body.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.6, FoodConfig.Throw.BoxElasticity, 1, 100)
	m:SetAttribute("Location", "Thrown")
	m:SetAttribute("CarriedBy", nil)
	body.AssemblyLinearVelocity = velocity
	pcall(function()
		body:SetNetworkOwner(player) -- leaves the hands instantly
	end)
	body.AssemblyLinearVelocity = velocity
	rec.dropToken = (rec.dropToken or 0) + 1
	local token = rec.dropToken
	-- Settle: once it has stopped (or after BoxSettleTime), anchor it upright
	-- on the floor where it is and start the return countdown. While it
	-- flies it can hit Jabijabi (Phase 4), which drives him off.
	task.spawn(function()
		local t0 = os.clock()
		local still = 0
		local hitParams = OverlapParams.new()
		hitParams.FilterType = Enum.RaycastFilterType.Include
		local rayHit = RaycastParams.new()
		rayHit.FilterType = Enum.RaycastFilterType.Include
		local lastPos = body.Position
		local hitJabi = false
		while boxes[m] and rec.dropToken == token and m:GetAttribute("Location") == "Thrown" do
			local dt = task.wait(0.1)
			if not hitJabi then
				local zones = CollectionService:GetTagged("JabijabiHitBox")
				if #zones > 0 then
					hitParams.FilterDescendantsInstances = zones
					rayHit.FilterDescendantsInstances = zones
					local touching = #Workspace:GetPartsInPart(body, hitParams) > 0
					local d = body.Position - lastPos
					if not touching and d.Magnitude > 0.05 then
						touching = Workspace:Raycast(lastPos, d, rayHit) ~= nil
					end
					if touching then
						hitJabi = true
						local enemy = game:GetService("ServerScriptService"):FindFirstChild("Enemy")
						local mod = enemy and enemy:FindFirstChild("JabijabiService")
						if mod then
							require(mod :: ModuleScript).HitByThrow(player)
						end
					end
				end
				lastPos = body.Position
			end
			if body.AssemblyLinearVelocity.Magnitude < 0.6 then
				still += dt
			else
				still = 0
			end
			if still > 0.3 or os.clock() - t0 > FoodConfig.Throw.BoxSettleTime then
				break
			end
		end
		if not boxes[m] or rec.dropToken ~= token or m:GetAttribute("Location") ~= "Thrown" then
			return
		end
		local pos = body.Position
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { m, Workspace:FindFirstChild("ThrownFood") :: Instance }
		local floor = Workspace:Raycast(pos + Vector3.new(0, 1, 0), Vector3.new(0, -14, 0), params)
		local y = if floor then floor.Position.Y else pos.Y - BOX_SIZE.Y / 2
		local f = body.CFrame.LookVector * Vector3.new(1, 0, 1)
		local yaw = if f.Magnitude > 0.1 then math.atan2(-f.X, -f.Z) else 0
		rest(rec, CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(0, yaw, 0), "Dropped", nil)
		scheduleReturn(rec)
	end)
	return true
end

-- A carrier died, respawned or left: put the box back somewhere sensible.
local function dropCarried(player: Player)
	local m = carried[player]
	if not m then
		return
	end
	letGo(player)
	local rec = boxes[m]
	if rec then
		returnHome(rec)
	end
end

--------------------------------------------------------------------------
-- Start
--------------------------------------------------------------------------
local function connectPrompt(prompt: Instance?, fn)
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Triggered:Connect(fn)
	end
end

function DeliveryService.Start()
	local stockroom = Workspace:FindFirstChild("Restaurant") and Workspace.Restaurant:FindFirstChild("Stockroom")
	if not stockroom then
		warn("[DeliveryService] Workspace.Restaurant.Stockroom missing; run StockroomBuilder.Build()")
		return
	end
	deliveriesFolder = stockroom:FindFirstChild("Deliveries") or Instance.new("Folder")
	deliveriesFolder.Name = "Deliveries"
	deliveriesFolder.Parent = stockroom
	deliveriesFolder:ClearAllChildren()
	receiving = CollectionService:GetTagged("ReceivingArea")[1]

	-- Arrival buzzer at the receiving speaker.
	local speaker = receiving and receiving:FindFirstChild("Speaker")
	if speaker then
		local spec = DeliveryConfig.Audio.Arrival
		local ap = Instance.new("AudioPlayer")
		ap.Name = "ArrivalBuzzer"
		ap.Asset = spec.Asset
		ap.Volume = spec.Volume
		ap.Parent = speaker
		local emitter = Instance.new("AudioEmitter")
		emitter:SetDistanceAttenuation({ [0] = 1, [20] = 0.6, [DeliveryConfig.Audio.MaxDistance] = 0 })
		emitter.Parent = speaker
		local wire = Instance.new("Wire")
		wire.SourceInstance = ap
		wire.TargetInstance = emitter
		wire.Parent = ap
		arrivalSound = ap
	end

	for _, slotModel in CollectionService:GetTagged("StockShelfSlot") do
		local prompt = slotModel:FindFirstChild("ShelfPrompt", true)
		connectPrompt(prompt, function(player)
			onShelfPrompt(slotModel, prompt, player)
		end)
		updateShelf(slotModel)
	end
	InventoryService.Changed.Event:Connect(function(id)
		for _, slotModel in CollectionService:GetTagged("StockShelfSlot") do
			if slotModel:GetAttribute("SupplyId") == id then
				updateShelf(slotModel)
			end
		end
	end)

	-- Box prompts are connected as boxes are created.
	CollectionService:GetInstanceAddedSignal("DeliveryBox"):Connect(function(m)
		local rec = boxes[m]
		if not rec then
			return
		end
		connectPrompt(m:FindFirstChild("PickPrompt", true), function(player)
			onPickPrompt(rec, player)
		end)
	end)

	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			dropCarried(player)
		end)
		player.CharacterAdded:Connect(function(character)
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid then
				humanoid.Died:Connect(function()
					dropCarried(player)
				end)
			end
		end)
	end
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		dropCarried(player)
		lastInteract[player] = nil
	end)

	-- Studio-only test hook: ServerStorage.DeliveryDebug:Invoke("BurgerSupplies")
	-- spawns a delivery now (the command bar has its own copy of this module).
	if game:GetService("RunService"):IsStudio() then
		local hook = Instance.new("BindableFunction")
		hook.Name = "DeliveryDebug"
		hook.OnInvoke = function(typeId)
			return DeliveryService.SpawnDelivery(typeId)
		end
		hook.Parent = game:GetService("ServerStorage")
	end

	publish()
	task.spawn(arrivalLoop)
	-- Overdue counts change with time: refresh them every 10 s (cheap).
	task.spawn(function()
		while true do
			task.wait(10)
			publish()
		end
	end)
end

return DeliveryService
