-- CustomerService (ModuleScript)
-- Location: ServerScriptService > Food > CustomerService
--
-- Phase 3: NPC customers. Spawning, walking (kiosk -> table -> exit), seats,
-- patience, the table interaction (serve food / collect cash) and clean-up.
-- Orders, payments and the shift clock live in OrderService / ShiftService.
--
-- Customer life cycle:
--   spawn inside the main entrance -> walk to a free kiosk screen -> order
--   (OrderTime) -> walk to their reserved table and sit -> patience runs ->
--   player serves every item at the table -> eat a moment, leave cash if they
--   pay cash -> walk out and despawn. Patience at 0 -> order Failed, counts
--   once as dissatisfied, they storm out.
--
-- Tables (CustomerConfig.Tables) get attributes TableNumber, OrderId (0 = none)
-- and Cash, a "TablePrompt" ProximityPrompt and a "TableGui" billboard.
-- A table is reused only when its customer has gone AND its cash is collected.
--
-- API: CustomerService.Start(), .GetActiveCount(), .SpawnCustomer() -> bool

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local CustomerConfig = require(FoodFolder:WaitForChild("CustomerConfig"))
local FoodVisuals = require(FoodFolder:WaitForChild("FoodVisuals"))
local FoodService = require(script.Parent:WaitForChild("FoodService"))
local OrderService = require(script.Parent:WaitForChild("OrderService"))
local ShiftService = require(script.Parent:WaitForChild("ShiftService"))

local CustomerService = {}

-- Roblox's default R15 animations (played server-side; NPCs have no Animate).
local ANIM = {
	Idle = "rbxassetid://507766388",
	Walk = "rbxassetid://507777826",
	Sit = "rbxassetid://2506281703",
}
local SKIN = {
	Color3.fromRGB(234, 200, 170),
	Color3.fromRGB(198, 150, 110),
	Color3.fromRGB(150, 104, 72),
	Color3.fromRGB(96, 66, 48),
}
local CLOTHES = {
	Color3.fromRGB(60, 70, 90),
	Color3.fromRGB(110, 40, 40),
	Color3.fromRGB(50, 80, 60),
	Color3.fromRGB(80, 80, 80),
	Color3.fromRGB(150, 130, 90),
	Color3.fromRGB(30, 30, 34),
}

local rng = Random.new()
local tables = {} -- list of table records
local customers = {} -- [rec] = true
local kioskSpots = {} -- { cf, taken }
local spawnCF: CFrame = CFrame.new(-54, 4, 0)
local exitPos: Vector3 = Vector3.new(-56, 1, 0)
local customersFolder: Folder
local nextCustomerId = 0
local nextSpawnAt = math.huge
local lastInteract: { [Player]: number } = {}

--------------------------------------------------------------------------
-- Tables
--------------------------------------------------------------------------
local function tableFree(t): boolean
	return t.customer == nil and t.order == nil
end

local function freeTables()
	local out = {}
	for _, t in tables do
		if tableFree(t) then
			table.insert(out, t)
		end
	end
	return out
end

local function setInfo(t, text: string, color: Color3?)
	if t.info then
		t.info.Text = text
		t.info.TextColor3 = color or Color3.fromRGB(240, 236, 228)
	end
end

local function fmt(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%d:%02d", sec // 60, sec % 60)
end

local function refreshTableGui(t)
	local cash = OrderService.CashOwed(t.order)
	t.model:SetAttribute("Cash", cash)
	t.model:SetAttribute("OrderId", if t.order then t.order.id else 0)
	if cash > 0 then
		setInfo(t, "Cash $" .. cash .. " on table", Color3.fromRGB(120, 230, 120))
	elseif t.customer and t.customer.waiting and t.order then
		local p = t.order.inst:GetAttribute("Patience")
		local max = t.order.inst:GetAttribute("PatienceMax")
		local frac = p / math.max(1, max)
		setInfo(t, "Waiting " .. fmt(p), if frac > 0.5 then Color3.fromRGB(140, 230, 140) elseif frac > 0.25 then Color3.fromRGB(250, 210, 90) else Color3.fromRGB(250, 90, 80))
	elseif t.customer then
		setInfo(t, "")
	else
		setInfo(t, "")
	end
end

local function clearServed(t)
	t.served:ClearAllChildren()
	t.servedCount = 0
end

local function showServed(t, itemId: string)
	local m = FoodVisuals.Make(itemId, true)
	if not m then
		return
	end
	t.servedCount += 1
	local i = t.servedCount - 1
	local angle = i * 1.15
	local r = if i == 0 then 0 else 0.85
	m:PivotTo(t.topCF * CFrame.new(math.cos(angle) * r, 0, math.sin(angle) * r))
	m.Parent = t.served
end

local function setCashVisual(t)
	local cash = OrderService.CashOwed(t.order)
	local existing = t.model:FindFirstChild("CashPile")
	if cash <= 0 then
		if existing then
			existing:Destroy()
		end
		return
	end
	if existing then
		return
	end
	local p = Instance.new("Part")
	p.Name = "CashPile"
	p.Size = Vector3.new(1, 0.15, 0.55)
	p.Color = Color3.fromRGB(90, 170, 90)
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CFrame = t.topCF * CFrame.new(0.6, 0.08, -0.6) * CFrame.Angles(0, math.rad(20), 0)
	p.Parent = t.model
end

--------------------------------------------------------------------------
-- NPC body and movement
--------------------------------------------------------------------------
local function makeBody(id: number): Model?
	local desc = Instance.new("HumanoidDescription")
	local skin = SKIN[rng:NextInteger(1, #SKIN)]
	local top = CLOTHES[rng:NextInteger(1, #CLOTHES)]
	local legs = CLOTHES[rng:NextInteger(1, #CLOTHES)]
	desc.HeadColor = skin
	desc.LeftArmColor = skin
	desc.RightArmColor = skin
	desc.TorsoColor = top
	desc.LeftLegColor = legs
	desc.RightLegColor = legs
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[CustomerService] could not create a customer body:", model)
		return nil
	end
	model.Name = "Customer_" .. id
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy() -- a LocalScript that never runs for NPCs
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.WalkSpeed = CustomerConfig.WalkSpeed
	humanoid.UseJumpPower = true
	humanoid.JumpPower = 0
	humanoid.BreakJointsOnDeath = false
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = "Customers"
		end
	end
	model:SetAttribute("CustomerId", id)
	CollectionService:AddTag(model, "Customer")
	return model
end

local function setupAnimations(rec)
	local humanoid = rec.humanoid
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
	local tracks = {}
	for name, id in ANIM do
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(a)
		end)
		if ok then
			track.Looped = true
			tracks[name] = track
		end
	end
	rec.tracks = tracks
	local current
	local function play(name)
		if current == name then
			return
		end
		for n, t in tracks do
			if n ~= name and t.IsPlaying then
				t:Stop(0.2)
			end
		end
		current = name
		if tracks[name] then
			tracks[name]:Play(0.2)
		end
	end
	rec.play = play
	humanoid.Running:Connect(function(speed)
		if not rec.seated then
			play(if speed > 0.5 then "Walk" else "Idle")
		end
	end)
	play("Idle")
end

local function alive(rec): boolean
	return customers[rec] == true and rec.model.Parent ~= nil
end

-- Walks along a computed path; falls back to walking straight.
local function walkTo(rec, target: Vector3, isLeave: boolean?)
	if not alive(rec) then
		return
	end
	local humanoid, root = rec.humanoid, rec.root
	local path = PathfindingService:CreatePath({ AgentRadius = 1.3, AgentHeight = 5, AgentCanJump = false, WaypointSpacing = 4 })
	local ok = pcall(function()
		path:ComputeAsync(root.Position, target)
	end)
	local points = {}
	if ok and path.Status == Enum.PathStatus.Success then
		for _, wp in path:GetWaypoints() do
			table.insert(points, wp.Position)
		end
	else
		table.insert(points, target)
	end
	for _, p in points do
		-- A customer told to leave stops whatever walk they were on.
		if not alive(rec) or (rec.leaving and not isLeave) then
			return
		end
		humanoid:MoveTo(p)
		-- Wait for arrival, but give up on a waypoint after a fair time so a
		-- customer brushing a chair doesn't stand still for Roblox's 8 s timeout.
		local limit = os.clock() + (root.Position - p).Magnitude / math.max(1, humanoid.WalkSpeed) * 1.5 + 0.8
		local done = false
		local conn = humanoid.MoveToFinished:Once(function()
			done = true
		end)
		while not done and os.clock() < limit do
			task.wait(0.1)
		end
		conn:Disconnect()
	end
end

local function face(rec, lookAt: Vector3)
	if alive(rec) then
		local pos = rec.root.Position
		rec.root.CFrame = CFrame.lookAt(pos, Vector3.new(lookAt.X, pos.Y, lookAt.Z))
	end
end

--------------------------------------------------------------------------
-- Life cycle
--------------------------------------------------------------------------
local function pickPersonality()
	local total = 0
	for _, p in CustomerConfig.Personalities do
		total += p.Weight
	end
	local roll = rng:NextNumber(0, total)
	for _, p in CustomerConfig.Personalities do
		roll -= p.Weight
		if roll <= 0 then
			return p
		end
	end
	return CustomerConfig.Personalities[1]
end

local function publishCount()
	local n = 0
	for _ in customers do
		n += 1
	end
	local status = FoodFolder:FindFirstChild("Shift")
	if status then
		status:SetAttribute("Customers", n)
		status:SetAttribute("MaxCustomers", CustomerConfig.MaxCustomers)
	end
	return n
end

function CustomerService.GetActiveCount(): number
	local n = 0
	for _ in customers do
		n += 1
	end
	return n
end

-- Releases the table (unless cash still lies on it) and removes the NPC.
local function despawn(rec)
	if not customers[rec] then
		return
	end
	customers[rec] = nil
	local t = rec.tableRec
	if t and t.customer == rec then
		t.customer = nil
		clearServed(t)
		if OrderService.CashOwed(t.order) <= 0 then
			OrderService.Remove(t.order)
			t.order = nil
		end
		refreshTableGui(t)
	end
	if rec.kiosk then
		rec.kiosk.taken = false
		rec.kiosk = nil
	end
	if rec.model then
		rec.model:Destroy()
	end
	publishCount()
end

local function stand(rec)
	if rec.seat and rec.seat.Occupant == rec.humanoid then
		local weld = rec.seat:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
	end
	rec.seated = false
	if alive(rec) then
		rec.humanoid.Sit = false
		rec.root.Anchored = false
	end
end

local function leave(rec, mood: string)
	if rec.leaving or not customers[rec] then
		return
	end
	rec.leaving = true
	rec.waiting = false
	if rec.tableRec then
		refreshTableGui(rec.tableRec)
	end
	task.spawn(function()
		stand(rec)
		if alive(rec) then
			rec.humanoid.WalkSpeed = if mood == "Angry" then CustomerConfig.WalkSpeed * 1.4 else CustomerConfig.WalkSpeed
			rec.model:SetAttribute("Mood", mood)
		end
		task.wait(0.3)
		walkTo(rec, exitPos, true)
		despawn(rec)
	end)
end

local function runCustomer(rec)
	local t = rec.tableRec
	-- 1) To the kiosk.
	walkTo(rec, rec.kiosk.cf.Position)
	if not alive(rec) then
		return
	end
	face(rec, (rec.kiosk.cf * CFrame.new(3, 0, 0)).Position)
	-- 2) Order (the order exists from now on, status Pending).
	rec.order = OrderService.Create(rec.id, t.name, t.number, rec.personality.Name, rec.personality.Patience)
	t.order = rec.order
	refreshTableGui(t)
	task.wait(CustomerConfig.OrderTime)
	rec.kiosk.taken = false
	rec.kiosk = nil
	if not alive(rec) or rec.leaving then
		return
	end
	-- 3) To the table and sit.
	walkTo(rec, (t.chairCF * CFrame.new(0, 0, -2.2)).Position)
	if not alive(rec) or rec.leaving then
		return
	end
	rec.seat:Sit(rec.humanoid)
	task.wait(0.2)
	if rec.seat.Occupant ~= rec.humanoid and alive(rec) then
		-- Seat refused (rare): place them on it.
		rec.root.CFrame = rec.seat.CFrame * CFrame.new(0, 1.5, 0)
		rec.root.Anchored = true
	end
	rec.seated = true
	if rec.play then
		rec.play("Sit")
	end
	-- 4) Wait for food: patience starts now.
	OrderService.SetStatus(rec.order, "Preparing")
	OrderService.RefreshStatuses()
	rec.waiting = true
	refreshTableGui(t)
end

function CustomerService.SpawnCustomer(): boolean
	if CustomerService.GetActiveCount() >= CustomerConfig.MaxCustomers then
		return false
	end
	local free = freeTables()
	local kiosk
	for _, k in kioskSpots do
		if not k.taken then
			kiosk = k
			break
		end
	end
	if #free == 0 or not kiosk then
		return false
	end
	nextCustomerId += 1
	local model = makeBody(nextCustomerId)
	if not model then
		return false
	end
	local t = free[rng:NextInteger(1, #free)]
	local rec = {
		id = nextCustomerId,
		model = model,
		humanoid = model:FindFirstChildOfClass("Humanoid"),
		root = model:FindFirstChild("HumanoidRootPart"),
		tableRec = t,
		seat = t.seat,
		kiosk = kiosk,
		personality = pickPersonality(),
		waiting = false,
	}
	kiosk.taken = true
	t.customer = rec
	customers[rec] = true
	model:SetAttribute("Personality", rec.personality.Name)
	model:SetAttribute("TableNumber", t.number)
	model:PivotTo(spawnCF * CFrame.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1.5, 1.5)))
	model.Parent = customersFolder
	rec.root:SetNetworkOwner(nil)
	setupAnimations(rec)
	publishCount()
	task.spawn(runCustomer, rec)
	return true
end

--------------------------------------------------------------------------
-- Patience + spawn clock (1 Hz; nothing runs per frame)
--------------------------------------------------------------------------
local function tick()
	local running = ShiftService.IsRunning()
	if running then
		for rec in customers do
			if rec.waiting and rec.order and not rec.leaving then
				local inst = rec.order.inst
				local p = inst:GetAttribute("Patience") - 1
				inst:SetAttribute("Patience", math.max(0, p))
				if p <= 0 then
					OrderService.Fail(rec.order)
					rec.model:SetAttribute("Mood", "Angry")
					ShiftService.AddDissatisfied("patience")
					leave(rec, "Angry")
				end
				refreshTableGui(rec.tableRec)
			end
		end
		if os.clock() >= nextSpawnAt then
			if CustomerService.SpawnCustomer() then
				nextSpawnAt = os.clock() + rng:NextNumber(CustomerConfig.SpawnInterval.Min, CustomerConfig.SpawnInterval.Max)
			end
		end
	end
end

-- Day over / shift failed: everyone goes home (not counted as unhappy).
local function sendEveryoneHome()
	for rec in customers do
		if rec.order then
			OrderService.Fail(rec.order)
		end
		leave(rec, "Neutral")
	end
end

--------------------------------------------------------------------------
-- Table interaction (validated here)
--------------------------------------------------------------------------
-- Records one delivered item for the table's waiting order: shows it on the
-- table, gives feedback, and completes the order (cash / online, customer
-- eats then leaves). Shared by the prompt and thrown food. True = accepted.
local function deliverItem(t, itemId: string, player: Player?): boolean
	local waitingOrder = if t.customer and t.customer.waiting then t.order else nil
	if not waitingOrder then
		return false
	end
	local ok, why, completed = OrderService.Deliver(waitingOrder, itemId)
	if not ok then
		if player then
			FoodService.Feedback(player, why or "They don't want that.", "warn")
		end
		return false
	end
	showServed(t, itemId)
	local req = CustomerConfig.Decode(waitingOrder.inst:GetAttribute("Required"))
	local del = CustomerConfig.Decode(waitingOrder.inst:GetAttribute("Delivered"))
	if player then
		FoodService.Feedback(player, string.format("Table %d: %s served (%d/%d).", t.number, CustomerConfig.ShortName(itemId), del[itemId] or 0, req[itemId] or 0), "success")
	end
	if completed then
		local rec = t.customer
		rec.waiting = false
		if waitingOrder.inst:GetAttribute("Payment") == "Cash" then
			setCashVisual(t)
			if player then
				FoodService.Feedback(player, "Order complete. They left $" .. waitingOrder.inst:GetAttribute("Total") .. " cash on table " .. t.number .. ".", "success")
			end
		elseif player then
			FoodService.Feedback(player, "Order complete. Paid online: $" .. waitingOrder.inst:GetAttribute("Total") .. ".", "success")
		end
		refreshTableGui(t)
		task.delay(CustomerConfig.EatTime, function()
			if customers[rec] then
				leave(rec, "Happy")
			end
		end)
	end
	return true
end

local function onTablePrompt(t, player: Player)
	local now = os.clock()
	if (lastInteract[player] or 0) + CustomerConfig.InteractCooldown > now then
		return
	end
	lastInteract[player] = now
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - t.topCF.Position).Magnitude > t.prompt.MaxActivationDistance + 4 then
		return
	end
	local held = FoodService.GetHeldItem(player)
	local waitingOrder = if t.customer and t.customer.waiting then t.order else nil
	local cash = OrderService.CashOwed(t.order)
	local action, _, reason = CustomerConfig.EvaluateTable(OrderService.Snapshot(waitingOrder), cash, held)
	if action == "Collect" then
		local amount = OrderService.CollectCash(t.order)
		if amount > 0 then
			FoodService.Feedback(player, "Collected $" .. amount .. ".", "success")
		end
		setCashVisual(t)
		if not t.customer then
			OrderService.Remove(t.order)
			t.order = nil
		end
		refreshTableGui(t)
		return
	end
	if action ~= "Deliver" or not waitingOrder then
		if reason then
			FoodService.Feedback(player, reason, "warn")
		end
		return
	end
	-- One item per press (you may be carrying two).
	if deliverItem(t, held, player) then
		FoodService.TakeOne(player)
	end
end

-- Update 1.1: food thrown onto a table (ThrowService). True = served.
function CustomerService.CatchThrown(model: Model, itemId: string, player: Player?): boolean
	local t
	for _, rec in tables do
		if rec.model == model then
			t = rec
			break
		end
	end
	if not t then
		return false
	end
	local waitingOrder = if t.customer and t.customer.waiting then t.order else nil
	local action, _, reason = CustomerConfig.EvaluateTable(OrderService.Snapshot(waitingOrder), 0, itemId)
	if action ~= "Deliver" or not waitingOrder then
		if player and reason and waitingOrder then
			FoodService.Feedback(player, "Table " .. t.number .. ": " .. reason, "warn")
		end
		return false
	end
	return deliverItem(t, itemId, player)
end

--------------------------------------------------------------------------
-- Start
--------------------------------------------------------------------------
local function setupTables(restaurant: Instance)
	local dining = restaurant:FindFirstChild("DiningTables", true)
	local chairs = restaurant:FindFirstChild("Chairs", true)
	if not dining or not chairs then
		warn("[CustomerService] DiningTables / Chairs not found")
		return
	end
	for i, name in CustomerConfig.Tables do
		local model = dining:FindFirstChild(name)
		local chair = chairs:FindFirstChild(name .. "_Chair1")
		if not model or not chair then
			warn("[CustomerService] missing table or chair:", name)
			continue
		end
		local top = model:FindFirstChild("Top") :: BasePart
		local topY = top.Position.Y + 0.1
		local topCF = CFrame.new(top.Position.X, topY, top.Position.Z)
		-- Clear anything left from an earlier run.
		for _, n in { "CustomerSeat", "PromptAnchor", "ServedFood", "CashPile", "TableGui", "CatchZone" } do
			local old = model:FindFirstChild(n)
			if old then
				old:Destroy()
			end
		end
		-- Invisible seat on the chair (no touch: players don't sit by walking in).
		local seatPart = chair:FindFirstChild("Seat") :: BasePart
		local seat = Instance.new("Seat")
		seat.Name = "CustomerSeat"
		seat.Size = Vector3.new(1.8, 0.2, 1.8)
		seat.CFrame = seatPart.CFrame * CFrame.new(0, 0.2, 0)
		seat.Transparency = 1
		seat.Anchored = true
		seat.CanCollide = false
		seat.CanTouch = false
		seat.CanQuery = false
		seat.Parent = model
		-- Prompt above the table.
		local anchor = Instance.new("Part")
		anchor.Name = "PromptAnchor"
		anchor.Size = Vector3.new(0.4, 0.4, 0.4)
		anchor.Transparency = 1
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.CFrame = topCF * CFrame.new(0, 0.8, 0)
		anchor.Parent = model
		local att = Instance.new("Attachment")
		att.Name = "Interact"
		att.Parent = anchor
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TablePrompt"
		prompt.ObjectText = "Table " .. i
		prompt.ActionText = "Table"
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = false
		prompt.Parent = att
		-- Billboard: table number + waiting / cash.
		local bb = Instance.new("BillboardGui")
		bb.Name = "TableGui"
		bb.Adornee = anchor
		bb.Size = UDim2.fromOffset(150, 44)
		bb.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
		bb.MaxDistance = 45
		bb.LightInfluence = 0
		bb.AlwaysOnTop = false
		local num = Instance.new("TextLabel")
		num.Name = "Number"
		num.BackgroundTransparency = 1
		num.Size = UDim2.new(1, 0, 0.5, 0)
		num.Font = Enum.Font.GothamBold
		num.TextScaled = true
		num.TextColor3 = Color3.fromRGB(255, 220, 120)
		num.TextStrokeTransparency = 0.4
		num.Text = "TABLE " .. i
		num.Parent = bb
		local info = Instance.new("TextLabel")
		info.Name = "Info"
		info.BackgroundTransparency = 1
		info.Position = UDim2.fromScale(0, 0.5)
		info.Size = UDim2.new(1, 0, 0.5, 0)
		info.Font = Enum.Font.GothamMedium
		info.TextScaled = true
		info.TextStrokeTransparency = 0.4
		info.Text = ""
		info.Parent = bb
		bb.Parent = anchor
		local served = Instance.new("Folder")
		served.Name = "ServedFood"
		served.Parent = model
		-- Update 1.1: thrown food landing on the table is served (ThrowService).
		local zone = Instance.new("Part")
		zone.Name = "CatchZone"
		zone.Size = Vector3.new(4.4, 3, 4.4)
		zone.CFrame = topCF * CFrame.new(0, 1.3, 0)
		zone.Transparency = 1
		zone.Anchored = true
		zone.CanCollide = false
		zone.CanTouch = false
		zone.CanQuery = true
		zone.CastShadow = false
		zone.Parent = model
		CollectionService:AddTag(zone, "FoodCatchZone")
		model:SetAttribute("TableNumber", i)
		model:SetAttribute("TableId", name)
		model:SetAttribute("OrderId", 0)
		model:SetAttribute("Cash", 0)
		CollectionService:AddTag(model, "CustomerTable")
		local t = {
			name = name,
			number = i,
			model = model,
			topCF = topCF,
			chairCF = chair:GetPivot(),
			seat = seat,
			prompt = prompt,
			info = info,
			served = served,
			servedCount = 0,
		}
		prompt.Triggered:Connect(function(player)
			onTablePrompt(t, player)
		end)
		table.insert(tables, t)
	end
end

local function setupKiosk(restaurant: Instance)
	local kiosk = restaurant:FindFirstChild("OrderingKiosk", true)
	if not kiosk then
		warn("[CustomerService] OrderingKiosk not found")
		return
	end
	local pivot = kiosk:GetPivot()
	for _, z in { -5, 0, 5 } do
		-- Screens face local -X; customers stand 2.5 studs in front of them.
		table.insert(kioskSpots, { cf = pivot * CFrame.new(-6.2, 0, z), taken = false })
	end
end

local function setupEntrance(restaurant: Instance)
	local door = restaurant:FindFirstChild("MainEntrance", true)
	if door and door:IsA("Model") then
		local cf = door:GetBoundingBox()
		spawnCF = CFrame.new(cf.Position.X + 6, 4, cf.Position.Z)
		exitPos = Vector3.new(cf.Position.X + 4, 1, cf.Position.Z)
	end
end

function CustomerService.Start()
	local restaurant = Workspace:FindFirstChild("Restaurant")
	if not restaurant then
		warn("[CustomerService] Workspace.Restaurant missing")
		return
	end
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Customers")
	end)
	PhysicsService:CollisionGroupSetCollidable("Customers", "Customers", false)

	customersFolder = Workspace:FindFirstChild("Customers") or Instance.new("Folder")
	customersFolder.Name = "Customers"
	customersFolder:ClearAllChildren()
	customersFolder.Parent = Workspace

	setupTables(restaurant)
	setupKiosk(restaurant)
	setupEntrance(restaurant)
	publishCount()

	local lastPhase = ShiftService.GetPhase()
	ShiftService.PhaseChanged.Event:Connect(function(phase)
		if phase == "Active" then
			if lastPhase == "Break" then
				nextSpawnAt = math.max(nextSpawnAt, os.clock() + 5)
			else
				nextSpawnAt = os.clock() + CustomerConfig.FirstSpawnDelay
			end
		elseif phase == "DayComplete" or phase == "Failed" or phase == "Survived" then
			sendEveryoneHome()
		end
		lastPhase = phase
	end)
	if ShiftService.IsRunning() then
		nextSpawnAt = os.clock() + CustomerConfig.FirstSpawnDelay
	end

	Players.PlayerRemoving:Connect(function(p)
		lastInteract[p] = nil
	end)

	-- Studio-only test hook: ServerStorage.CustomerDebug:Invoke("Spawn") /
	-- ("Patience", seconds) / ("Advance", seconds) / ("Give", itemId)
	-- (the command bar has its own copy of this module).
	if game:GetService("RunService"):IsStudio() then
		local hook = Instance.new("BindableFunction")
		hook.Name = "CustomerDebug"
		hook.OnInvoke = function(cmd, arg, count)
			if cmd == "Spawn" then
				return CustomerService.SpawnCustomer()
			elseif cmd == "Patience" then
				for rec in customers do
					if rec.order then
						rec.order.inst:SetAttribute("Patience", arg)
					end
				end
				return true
			elseif cmd == "Count" then
				return CustomerService.GetActiveCount()
			elseif cmd == "Advance" then
				ShiftService.DebugAdvance(arg)
				return true
			elseif cmd == "Give" then
				-- puts a finished item in the first player's hands
				local p = Players:GetPlayers()[1]
				if p then
					FoodService.SetHeldItem(p, arg, count)
				end
				return p ~= nil
			end
			return nil
		end
		hook.Parent = game:GetService("ServerStorage")
	end

	task.spawn(function()
		while true do
			task.wait(1)
			tick()
		end
	end)
end

return CustomerService
