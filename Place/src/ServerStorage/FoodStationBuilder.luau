-- FoodStationBuilder (ModuleScript)
-- Location: ServerStorage > FoodStationBuilder
--
-- Builds the food stations into the existing restaurant kitchen.
-- Run once in Edit mode (the result is saved with the place):
--   require(game.ServerStorage.FoodStationBuilder).Build()
-- Build() removes anything it made before (tags FoodStation / FoodFixture)
-- and rebuilds, so you can edit positions here and run it again.
--
-- Layout (world studs, Update 1.1):
--   * Prep line along the back of the service counter (x 5.6 .. 8.6), facing
--     the cooking line: 6 supply bins, 3 burger plates, the cola machine
--     (3 spouts) and the order pass. No packaging, breading, trash or rice.
--   * Cooking line (front x 15.44): Fryers A and B, the Grill (4 patties) on
--     the griddle, Fryers C and D. Each fryer has 4 baskets.
--   * Fryers, the grill and the plates have a "CatchZone" (tag
--     FoodCatchZone) that catches thrown food.
-- Every functional station is a Model tagged "FoodStation" with attributes
-- StationType / State / Enabled (+ Item and Stock for supplies), a
-- ProximityPrompt, an ItemSpot attachment, a StatusLight and a StatusGui.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodConfig = require(ReplicatedStorage.Food.FoodConfig)
local FoodVisuals = require(ReplicatedStorage.Food.FoodVisuals)

local Builder = {}

local FLOOR = 1
local COUNTER_H = 3.4
local TOP = FLOOR + COUNTER_H -- counter top surface (y 4.4)
local LINE_X1, LINE_X2 = 5.6, 8.6 -- prep line counters
local LINE_FRONT = LINE_X2
local COOK_FRONT = 15.44 -- front face of the existing fryer / griddle
local FRYER_TOP = FLOOR + 3.6

local C = {
	Steel = Color3.fromRGB(190, 194, 198),
	DarkSteel = Color3.fromRGB(70, 72, 76),
	CounterTop = Color3.fromRGB(205, 208, 212),
	Board = Color3.fromRGB(235, 230, 215),
	ColdBin = Color3.fromRGB(150, 190, 220),
	DryBin = Color3.fromRGB(210, 200, 180),
	Breading = Color3.fromRGB(232, 214, 160),
	Red = Color3.fromRGB(200, 38, 44),
	Black = Color3.fromRGB(28, 28, 30),
	Box = Color3.fromRGB(206, 40, 44),
	Wire = Color3.fromRGB(160, 162, 166),
}

local function part(parent, name, size, cf, color, material, opts)
	opts = opts or {}
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local collide = opts.collide ~= false
	p.CanCollide = collide
	p.CanTouch = false
	p.CanQuery = opts.query ~= false
	if opts.shape then
		p.Shape = opts.shape
	end
	if opts.transparency then
		p.Transparency = opts.transparency
	end
	if opts.shadow == false then
		p.CastShadow = false
	end
	p.Parent = parent
	return p
end

local function folder(parent: Instance, name: string): Folder
	local f = parent:FindFirstChild(name)
	if not f then
		f = Instance.new("Folder")
		f.Name = name
		f.Parent = parent
	end
	return f
end

-- Counter block on the prep line spanning z1..z2.
local function lineCounter(parent, name, z1, z2)
	local m = Instance.new("Model")
	m.Name = name
	local zc, len = (z1 + z2) / 2, z2 - z1
	local xc, w = (LINE_X1 + LINE_X2) / 2, LINE_X2 - LINE_X1
	part(m, "Body", Vector3.new(w, COUNTER_H - 0.2, len), CFrame.new(xc, FLOOR + (COUNTER_H - 0.2) / 2, zc), C.Steel, Enum.Material.Metal)
	part(m, "Top", Vector3.new(w + 0.2, 0.2, len), CFrame.new(xc, TOP - 0.1, zc), C.CounterTop, Enum.Material.Metal)
	CollectionService:AddTag(m, "FoodFixture")
	m.Parent = parent
	return m
end

-- Status billboard shown above a station (text is filled in by FoodClient).
local function statusGui(adornee: BasePart, offsetY: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "StatusGui"
	gui.Adornee = adornee
	gui.Size = UDim2.fromScale(3.4, 1.1)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offsetY, 0)
	gui.MaxDistance = 16
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.42)
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(240, 236, 228)
	title.TextStrokeTransparency = 0.4
	title.Text = ""
	title.Parent = gui

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.BackgroundTransparency = 1
	status.Position = UDim2.fromScale(0, 0.42)
	status.Size = UDim2.fromScale(1, 0.34)
	status.Font = Enum.Font.GothamMedium
	status.TextScaled = true
	status.TextColor3 = FoodConfig.StateColors.Available
	status.TextStrokeTransparency = 0.4
	status.Text = ""
	status.Parent = gui

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.fromScale(0.5, 0.82)
	bar.Size = UDim2.fromScale(0.7, 0.12)
	bar.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	bar.BackgroundTransparency = 0.4
	bar.BorderSizePixel = 0
	bar.Visible = false
	bar.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = FoodConfig.StateColors.Cooking
	fill.BorderSizePixel = 0
	fill.Parent = bar

	gui.Parent = adornee
	return gui
end

-- Creates the common parts of a functional station inside `model`.
-- promptPos: where the prompt sits (front edge). spotPos: where food rests.
local function station(model: Model, stationType: string, label: string, promptPos: Vector3, spotPos: Vector3, lightPos: Vector3, guiOffset: number)
	local def = FoodConfig.Stations[stationType]
	local anchor = part(model, "PromptPart", Vector3.new(0.4, 0.4, 0.4), CFrame.new(promptPos), C.Black, nil, {
		collide = false,
		query = false,
		transparency = 1,
		shadow = false,
	})
	local attach = Instance.new("Attachment")
	attach.Name = "Interact"
	attach.Parent = anchor

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FoodPrompt"
	prompt.ObjectText = label
	prompt.ActionText = "Use"
	prompt.MaxActivationDistance = FoodConfig.Prompt.MaxActivationDistance
	prompt.RequiresLineOfSight = FoodConfig.Prompt.RequiresLineOfSight
	prompt.HoldDuration = if def and def.Hold then FoodConfig.Timing[def.Hold] else 0
	prompt.Style = Enum.ProximityPromptStyle.Default
	prompt.Parent = attach

	local spotPart = part(model, "SpotPart", Vector3.new(0.2, 0.2, 0.2), CFrame.new(spotPos), C.Black, nil, {
		collide = false,
		query = false,
		transparency = 1,
		shadow = false,
	})
	local spot = Instance.new("Attachment")
	spot.Name = "ItemSpot"
	spot.Parent = spotPart

	local light = part(model, "StatusLight", Vector3.new(0.35, 0.35, 0.35), CFrame.new(lightPos), FoodConfig.StateColors.Available, Enum.Material.Neon, {
		collide = false,
		shape = Enum.PartType.Ball,
		shadow = false,
	})
	light.CanQuery = false

	statusGui(anchor, guiOffset)

	-- Stream the whole station at once so clients never see half of it.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:SetAttribute("StationType", stationType)
	model:SetAttribute("StationLabel", label)
	model:SetAttribute("State", "Available")
	model:SetAttribute("Enabled", true)
	CollectionService:AddTag(model, "FoodStation")
	return model
end

-- Puts a few decorative copies of an item in a bin so you can see what it holds.
local function displayFood(parent, itemId, cf, count)
	for i = 1, count do
		local v = FoodVisuals.Make(itemId, true)
		if v then
			v.Name = "Display_" .. itemId
			v:PivotTo(cf * CFrame.new(0, (i - 1) * 0.12, (i - (count + 1) / 2) * 0.5) * CFrame.Angles(0, math.rad(i * 23), 0))
			v.Parent = parent
		end
	end
end

local function emitter(parentPart, name, color, rate, speed, size)
	local e = Instance.new("ParticleEmitter")
	e.Name = name
	e.Color = ColorSequence.new(color)
	e.Rate = rate
	e.Speed = NumberRange.new(speed * 0.5, speed)
	e.Lifetime = NumberRange.new(0.5, 1.2)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 2.5) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	e.SpreadAngle = Vector2.new(20, 20)
	e.LightInfluence = 0.5
	e.Enabled = false
	e.Parent = parentPart
	return e
end

-- Invisible box that catches thrown food (ThrowService checks it every frame).
-- Its parent model is the station or table that receives the food.
local function catchZone(model: Model, size: Vector3, cf: CFrame)
	local z = part(model, "CatchZone", size, cf, C.Black, nil, { collide = false, transparency = 1, shadow = false })
	z.CanQuery = true
	CollectionService:AddTag(z, "FoodCatchZone")
	return z
end

-- Slot attachments Slot1..SlotN on one anchor part (parent first, then set
-- WorldCFrame: it needs the parent part).
local function slotSpots(model: Model, positions: { Vector3 })
	local anchor = part(model, "SlotAnchor", Vector3.new(0.2, 0.2, 0.2), CFrame.new(positions[1]), C.Black, nil, {
		collide = false,
		query = false,
		transparency = 1,
		shadow = false,
	})
	for i, p in positions do
		local a = Instance.new("Attachment")
		a.Name = "Slot" .. i
		a.Parent = anchor
		a.WorldCFrame = CFrame.new(p)
	end
end

--------------------------------------------------------------------------
-- Station builders
--------------------------------------------------------------------------
local SUPPLIES = {
	{ item = "BurgerBun", label = "Burger Buns", cold = false },
	{ item = "RawPatty", label = "Beef Patties (Frozen)", cold = true },
	{ item = "CheeseSlice", label = "Cheese Slices", cold = true },
	{ item = "BurgerSauce", label = "Burger Sauce", cold = false },
	{ item = "RawChicken", label = "Raw Chicken (Chilled)", cold = true },
	{ item = "FrozenFries", label = "Frozen Potato Strips", cold = true },
}

local function buildSupplies(parent)
	-- Starts at z -34 so the staff gap at the north end stays clear.
	local z0, step = -32.7, 2.6
	lineCounter(parent, "SupplyCounter", -34, -13)
	for i, s in SUPPLIES do
		local z = z0 + (i - 1) * step
		local m = Instance.new("Model")
		m.Name = "Supply_" .. s.item
		local xc = 7.1
		part(m, "Bin", Vector3.new(2.2, 0.7, 2.4), CFrame.new(xc, TOP + 0.35, z), if s.cold then C.ColdBin else C.DryBin, Enum.Material.SmoothPlastic)
		displayFood(m, s.item, CFrame.new(xc, TOP + 0.72, z), 2)
		station(m, "Supply", s.label, Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(xc, TOP + 0.72, z), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, z + 0.9), 2.2)
		m:SetAttribute("Item", s.item) -- stock comes from InventoryService (Phase 2)
		m.Parent = parent
	end
end

-- Three burger plates: each takes bun + cooked patty + cheese + sauce (by
-- hand or thrown) and becomes a Jobi Burger.
local PLATE_Z = { -10.6, -6.75, -2.9 }
local function buildPlates(parent)
	lineCounter(parent, "PlateCounter", -13, -0.5)
	for i, z in PLATE_Z do
		local m = Instance.new("Model")
		m.Name = "BurgerPlate" .. i
		part(m, "Board", Vector3.new(2.6, 0.15, 3.2), CFrame.new(7.1, TOP + 0.08, z), C.Board, Enum.Material.Wood)
		part(m, "Plate", Vector3.new(0.08, 1.9, 1.9), CFrame.new(7.1, TOP + 0.2, z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(245, 245, 240), Enum.Material.SmoothPlastic, { collide = false, shape = Enum.PartType.Cylinder })
		station(m, "Assembly", "Burger Plate " .. i, Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.1, TOP + 0.25, z), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, z + 1.5), 2.4)
		catchZone(m, Vector3.new(3, 2.4, 3.4), CFrame.new(7.1, TOP + 1.2, z))
		m:SetAttribute("Contents", "")
		m.Parent = parent
	end
end

-- Three one-spout cola machines (no cups: each fills the drink directly).
-- Together they are the spec's "coke machine with 3 slots".
local function buildColaMachine(parent)
	lineCounter(parent, "ColaCounter", -0.5, 6)
	for i, z in { 0.75, 2.75, 4.75 } do
		local m = Instance.new("Model")
		m.Name = "ColaMachine" .. i
		part(m, "Body", Vector3.new(2, 3.4, 1.7), CFrame.new(6.6, TOP + 1.7, z), C.Red, Enum.Material.SmoothPlastic)
		part(m, "Front", Vector3.new(0.1, 1.2, 1.4), CFrame.new(7.65, TOP + 2.7, z), C.Black, Enum.Material.Glass, { collide = false })
		part(m, "DripTray", Vector3.new(1.2, 0.1, 1.2), CFrame.new(7.9, TOP + 0.05, z), C.DarkSteel, Enum.Material.DiamondPlate, { collide = false })
		part(m, "Nozzle", Vector3.new(0.6, 0.4, 0.4), CFrame.new(7.9, TOP + 2.2, z), C.DarkSteel, Enum.Material.Metal, { collide = false })
		local stream = part(m, "Stream", Vector3.new(0.12, 0.9, 0.12), CFrame.new(7.9, TOP + 1.55, z), Color3.fromRGB(70, 30, 20), Enum.Material.Glass, { collide = false, transparency = 1, shadow = false })
		stream.CanQuery = false
		station(m, "Dispenser", "Cola Machine " .. i, Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.9, TOP + 0.1, z), Vector3.new(7.72, TOP + 3.2, z + 0.6), 4)
		m:SetAttribute("Slots", "")
		m.Parent = parent
	end
end

local function buildPass(parent)
	local z = 9
	local m = Instance.new("Model")
	m.Name = "OrderPass"
	lineCounter(parent, "PassCounter", 6, 12)
	part(m, "Shelf", Vector3.new(2.6, 0.15, 5), CFrame.new(7.1, TOP + 2.3, z), C.Steel, Enum.Material.Metal)
	for _, dz in { -2.3, 2.3 } do
		part(m, "Post", Vector3.new(0.2, 2.3, 0.2), CFrame.new(6.0, TOP + 1.15, z + dz), C.Steel, Enum.Material.Metal)
	end
	part(m, "HeatLamp", Vector3.new(2, 0.1, 4.6), CFrame.new(7.1, TOP + 2.2, z), Color3.fromRGB(255, 170, 90), Enum.Material.Neon, { collide = false, shadow = false })
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Bottom
	light.Color = Color3.fromRGB(255, 170, 90)
	light.Brightness = 0.6
	light.Range = 6
	light.Parent = m.HeatLamp
	station(m, "Pass", "Order Pass", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.3, TOP, z), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, z + 2.3), 3.2)
	m:SetAttribute("Contents", "")
	m.Parent = parent
end

-- Cooking line (front face x 15.44, the cook stands west of it).
local LINE_BACK = 22.68
local FRYERS = {
	{ id = "A", z1 = -9.0, z2 = -5.4 },
	{ id = "B", z1 = -5.35, z2 = -1.75 },
	{ id = "C", z1 = 4.9, z2 = 8.5 },
	{ id = "D", z1 = 8.6, z2 = 12.2 },
}

local function buildFryers(parent)
	local xc = (COOK_FRONT + LINE_BACK) / 2
	local depth = LINE_BACK - COOK_FRONT
	for _, f in FRYERS do
		local zc, w = (f.z1 + f.z2) / 2, f.z2 - f.z1
		local m = Instance.new("Model")
		m.Name = "Fryer" .. f.id
		part(m, "Body", Vector3.new(depth, FRYER_TOP - FLOOR, w), CFrame.new(xc, (FLOOR + FRYER_TOP) / 2, zc), C.Steel, Enum.Material.Metal)
		part(m, "Front", Vector3.new(0.1, 2.2, w - 0.4), CFrame.new(COOK_FRONT - 0.05, FLOOR + 1.6, zc), C.DarkSteel, Enum.Material.Metal, { collide = false })
		part(m, "Rim", Vector3.new(depth, 0.15, w), CFrame.new(xc, FRYER_TOP + 0.07, zc), C.DarkSteel, Enum.Material.Metal)
		local oil = part(m, "Oil", Vector3.new(depth - 1.4, 0.08, w - 0.6), CFrame.new(xc - 0.3, FRYER_TOP + 0.17, zc), Color3.fromRGB(190, 140, 40), Enum.Material.Glass, { collide = false, transparency = 0.2, shadow = false })
		oil.CanQuery = false
		emitter(oil, "Bubbles", Color3.fromRGB(255, 230, 170), 25, 1.5, 0.12)
		emitter(oil, "Steam", Color3.fromRGB(240, 240, 240), 6, 3, 0.5)
		-- Four baskets: two rows (front / back) of two.
		local spots = {}
		for _, bx in { COOK_FRONT + 1.7, COOK_FRONT + 4.2 } do
			for _, dz in { -0.85, 0.85 } do
				part(m, "Basket", Vector3.new(2.1, 0.5, 1.45), CFrame.new(bx, FRYER_TOP + 0.35, zc + dz), C.Wire, Enum.Material.DiamondPlate, { collide = false, transparency = 0.45 })
				table.insert(spots, Vector3.new(bx, FRYER_TOP + 0.2, zc + dz))
			end
		end
		part(m, "Label", Vector3.new(0.05, 0.6, 1), CFrame.new(COOK_FRONT - 0.12, FLOOR + 2.4, zc), Color3.fromRGB(240, 236, 228), Enum.Material.SmoothPlastic, { collide = false })
		station(m, "FryerBasket", "Fryer " .. f.id, Vector3.new(COOK_FRONT - 0.3, FRYER_TOP + 0.6, zc), spots[1], Vector3.new(COOK_FRONT - 0.1, FRYER_TOP - 0.4, zc + w / 2 - 0.4), 2.4)
		slotSpots(m, spots)
		catchZone(m, Vector3.new(depth - 0.4, 2.6, w - 0.2), CFrame.new(xc, FRYER_TOP + 1.4, zc))
		m:SetAttribute("Slots", "")
		m.Parent = parent
	end
	-- Plain steel counter to close the line between Fryer D and the hood end.
	local c = Instance.new("Model")
	c.Name = "LineCounter"
	part(c, "Body", Vector3.new(depth, FRYER_TOP - FLOOR, 4.3), CFrame.new(xc, (FLOOR + FRYER_TOP) / 2, 14.45), C.Steel, Enum.Material.Metal)
	CollectionService:AddTag(c, "FoodFixture")
	c.Parent = parent
end

local function buildGrill(parent)
	local x, z = 19.06, 1.34
	local m = Instance.new("Model")
	m.Name = "GrillStation"
	local surface = part(m, "GrillSurface", Vector3.new(6.6, 0.06, 5.4), CFrame.new(x, FRYER_TOP + 0.13, z), Color3.fromRGB(45, 42, 40), Enum.Material.CorrodedMetal, { collide = false, shadow = false })
	surface.CanQuery = false
	emitter(surface, "Smoke", Color3.fromRGB(200, 200, 200), 8, 2.5, 0.4)
	local spots = {}
	for _, gx in { COOK_FRONT + 1.6, COOK_FRONT + 4 } do
		for _, dz in { -1.3, 1.3 } do
			table.insert(spots, Vector3.new(gx, FRYER_TOP + 0.16, z + dz))
		end
	end
	station(m, "Grill", "Grill", Vector3.new(COOK_FRONT - 0.3, FRYER_TOP + 0.6, z), spots[1], Vector3.new(COOK_FRONT - 0.1, FRYER_TOP - 0.4, z + 2), 2.2)
	slotSpots(m, spots)
	catchZone(m, Vector3.new(6.6, 2.4, 5.6), CFrame.new(x, FRYER_TOP + 1.3, z))
	m:SetAttribute("Slots", "")
	m.Parent = parent
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------
-- Update 1.1 on a kitchen that was re-arranged by hand (JobiJobee): keeps
-- the existing supply bins, grill, fryer baskets and cola dispensers where
-- they are and converts them, instead of rebuilding the whole line.
--   * fryer baskets -> Fryers A-D (4 baskets each; a 4th is cloned if needed)
--   * grill -> 4 patty slots;  cola dispensers -> Cola Machines 1-3
--   * adds 3 Burger Plates on a counter along the prep line
--   * removes the trash bin, the cup stack and any station type that no
--     longer exists; tidies loose station models into the Kitchen folders
-- Safe to run again.
local FRYER_Z = { -6.3, -3.5, -0.7, 2.1 }
function Builder.ApplyUpdate11InPlace()
	local kitchen = Workspace.Restaurant.Kitchen
	local cook = folder(kitchen, "CookingStations")
	local prep = folder(kitchen, "PreparationStations")
	local bev = folder(kitchen, "BeverageStation")
	local supplies = folder(kitchen, "FoodSupplies")
	local InventoryConfig = require(ReplicatedStorage.Food.InventoryConfig)

	-- Loose models in Workspace -> Kitchen folders.
	for _, inst in Workspace:GetChildren() do
		local t = inst:GetAttribute("StationType")
		if t == "Dispenser" then
			inst.Parent = bev
		elseif t == "FryerBasket" or t == "Grill" then
			inst.Parent = cook
		elseif inst.Name == "PassCounter" and CollectionService:HasTag(inst, "FoodFixture") then
			inst.Parent = supplies
		end
	end

	-- Removed / outdated stations (and old plates, so this can be re-run).
	for _, m in CollectionService:GetTagged("FoodStation") do
		local t = m:GetAttribute("StationType")
		local item = m:GetAttribute("Item")
		local stale = not FoodConfig.Stations[t] or t == "Assembly" or t == "Pass"
			or (t == "Supply" and not InventoryConfig.Supplies[item])
		if stale then
			m:Destroy()
		end
	end
	local old = prep:FindFirstChild("PlateCounter")
	if old then
		old:Destroy()
	end
	for _, name in { "PackagingArea" } do
		local f = kitchen:FindFirstChild(name)
		if f and #f:GetChildren() == 0 then
			f:Destroy()
		end
	end

	local function clearAdded(m: Model)
		for _, n in { "SlotAnchor", "CatchZone" } do
			for _, c in m:GetChildren() do
				if c.Name == n then
					c:Destroy()
				end
			end
		end
	end
	local function setHold(m: Model)
		local def = FoodConfig.Stations[m:GetAttribute("StationType")]
		local prompt = m:FindFirstChild("FoodPrompt", true) :: ProximityPrompt?
		if prompt and def then
			prompt.HoldDuration = if def.Hold then FoodConfig.Timing[def.Hold] else 0
		end
	end
	local function byZ(t)
		local list = {}
		for _, m in CollectionService:GetTagged("FoodStation") do
			if m:GetAttribute("StationType") == t and m:IsDescendantOf(kitchen) then
				table.insert(list, m)
			end
		end
		table.sort(list, function(a, b)
			return a:GetPivot().Position.Z < b:GetPivot().Position.Z
		end)
		return list
	end

	-- Fryers A-D.
	local baskets = byZ("FryerBasket")
	assert(#baskets > 0, "no fryer basket found to convert")
	while #baskets < 4 do
		local c = baskets[#baskets]:Clone()
		c.Parent = cook
		table.insert(baskets, c)
	end
	for i = 5, #baskets do
		baskets[i]:Destroy()
	end
	for i = 1, 4 do
		local m = baskets[i]
		local id = string.char(64 + i)
		m.Name = "Fryer" .. id
		m:SetAttribute("StationLabel", "Fryer " .. id)
		local basket = m:FindFirstChild("Basket") :: BasePart
		local p = m:GetPivot()
		m:PivotTo(p + Vector3.new(0, 0, FRYER_Z[i] - basket.Position.Z))
		clearAdded(m)
		local bp = basket.Position
		local y = bp.Y + basket.Size.Y / 2 - 0.15
		slotSpots(m, {
			Vector3.new(bp.X - 0.7, y, bp.Z - 0.5),
			Vector3.new(bp.X - 0.7, y, bp.Z + 0.5),
			Vector3.new(bp.X + 0.7, y, bp.Z - 0.5),
			Vector3.new(bp.X + 0.7, y, bp.Z + 0.5),
		})
		catchZone(m, Vector3.new(3.6, 3, 2.6), CFrame.new(bp + Vector3.new(0, 1.3, 0)))
		m:SetAttribute("Slots", "")
		setHold(m)
	end

	-- Grill: 4 patty slots.
	for _, m in byZ("Grill") do
		m:SetAttribute("StationLabel", "Grill")
		clearAdded(m)
		local surf = (m:FindFirstChild("GrillSurface") or m:FindFirstChild("SpotPart")) :: BasePart
		local c = surf.Position + Vector3.new(0, 0.05, 0)
		slotSpots(m, {
			c + Vector3.new(-1.4, 0, -1.2),
			c + Vector3.new(-1.4, 0, 1.2),
			c + Vector3.new(1.4, 0, -1.2),
			c + Vector3.new(1.4, 0, 1.2),
		})
		catchZone(m, Vector3.new(6.6, 3, 5.4), CFrame.new(c + Vector3.new(0, 1.4, 0)))
		m:SetAttribute("Slots", "")
		setHold(m)
	end

	-- Cola machines 1-3 (cola can't be thrown, so no catch zone).
	for i, m in byZ("Dispenser") do
		m.Name = "ColaMachine" .. i
		m:SetAttribute("StationLabel", "Cola Machine " .. i)
		m:SetAttribute("Slots", "")
		m.Parent = bev
		setHold(m)
	end

	-- Supplies keep their place; just make sure the prompts are instant.
	for _, m in byZ("Supply") do
		setHold(m)
	end

	-- Burger plates on the prep line.
	buildPlates(prep)

	return string.format("Update 1.1 kitchen: %d stations (%d fryers, %d grill, %d cola, %d plates)",
		#CollectionService:GetTagged("FoodStation"), #byZ("FryerBasket"), #byZ("Grill"), #byZ("Dispenser"), #byZ("Assembly"))
end

function Builder.Build()
	local restaurant = Workspace:FindFirstChild("Restaurant")
	assert(restaurant, "Build the restaurant first (RestaurantBuilder.Build())")
	local kitchen = restaurant:FindFirstChild("Kitchen")
	assert(kitchen, "Workspace.Restaurant.Kitchen is missing")

	for _, tag in { "FoodStation", "FoodFixture" } do
		for _, inst in CollectionService:GetTagged(tag) do
			inst:Destroy()
		end
	end
	-- Update 1.1: the four new fryers replace RestaurantBuilder's two-vat
	-- fryer and range oven on the cooking line.
	local cookFolder = kitchen:FindFirstChild("CookingStations")
	for _, name in { "Fryers", "RangeOven" } do
		local old = cookFolder and cookFolder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	-- Folders left over from the old layout.
	for _, name in { "BeverageStation", "PackagingArea" } do
		local f = kitchen:FindFirstChild(name)
		if f and #f:GetChildren() == 0 then
			f:Destroy()
		end
	end

	local supplies = folder(kitchen, "FoodSupplies")
	local prep = folder(kitchen, "PreparationStations")
	local cook = folder(kitchen, "CookingStations")
	local serving = folder(kitchen, "ServingArea")

	buildSupplies(supplies)
	buildPlates(prep)
	buildColaMachine(serving)
	buildPass(serving)
	buildFryers(cook)
	buildGrill(cook)

	return string.format("Food stations built: %d stations", #CollectionService:GetTagged("FoodStation"))
end

return Builder
