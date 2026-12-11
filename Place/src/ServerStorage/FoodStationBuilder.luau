-- FoodStationBuilder (ModuleScript)
-- Location: ServerStorage > FoodStationBuilder
--
-- Builds the Phase 1 food stations into the existing restaurant kitchen.
-- Run once in Edit mode (the result is saved with the place):
--   require(game.ServerStorage.FoodStationBuilder).Build()
-- Build() removes anything it made before (tags FoodStation / FoodFixture)
-- and rebuilds, so you can edit positions here and run it again.
--
-- Layout (world studs, see Place/README.md):
--   * Prep line along the back of the service counter (x 5.6 .. 8.6), facing
--     the cooking line: supplies, breading, assembly, packaging, order pass,
--     trash, rice cooker, cola dispenser and cups.
--   * The existing Fryers and Griddle on the cooking line (x ~15.4) get two
--     fryer baskets and a grill station on top.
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

--------------------------------------------------------------------------
-- Station builders
--------------------------------------------------------------------------
local SUPPLIES = {
	{ item = "BurgerBun", label = "Burger Buns", cold = false },
	{ item = "RawPatty", label = "Beef Patties (Frozen)", cold = true },
	{ item = "CheeseSlice", label = "Cheese Slices", cold = true },
	{ item = "Lettuce", label = "Lettuce", cold = true },
	{ item = "BurgerSauce", label = "Burger Sauce", cold = false },
	{ item = "RawChicken", label = "Raw Chicken (Chilled)", cold = true },
	{ item = "FrozenFries", label = "Frozen Potato Strips", cold = true },
	{ item = "UncookedRice", label = "Rice", cold = false },
}

local function buildSupplies(parent)
	-- Phase 2: starts at z -34 so the staff gap at the north end stays clear.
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

local function buildBreading(parent)
	local z = -10.5
	lineCounter(parent, "BreadingCounter", -13, -7.5)
	local m = Instance.new("Model")
	m.Name = "BreadingStation"
	part(m, "Tray", Vector3.new(2.4, 0.35, 3), CFrame.new(7.1, TOP + 0.18, z), C.DarkSteel, Enum.Material.Metal)
	part(m, "Breading", Vector3.new(2.1, 0.1, 2.7), CFrame.new(7.1, TOP + 0.38, z), C.Breading, Enum.Material.Sand, { collide = false })
	station(m, "Breading", "Breading Station", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.1, TOP + 0.45, z), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, z + 1.4), 2.2)
	m.Parent = parent
end

local function buildAssembly(parent)
	local z = -4
	lineCounter(parent, "AssemblyCounter", -7.5, -0.5)
	local m = Instance.new("Model")
	m.Name = "AssemblyBoard"
	part(m, "Board", Vector3.new(2.4, 0.15, 3.2), CFrame.new(7.2, TOP + 0.08, z), C.Board, Enum.Material.Wood)
	station(m, "Assembly", "Assembly Board", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.2, TOP + 0.16, z), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, z + 1.8), 2.4)
	m:SetAttribute("Contents", "")
	m.Parent = parent
end

local function buildPackaging(parent)
	local z = 2.75
	lineCounter(parent, "PackagingCounter", -0.5, 6)
	local m = Instance.new("Model")
	m.Name = "PackagingStation"
	-- Stacks of boxes, cartons and rice cups (the packaging supplies).
	for i, spec in {
		{ Vector3.new(1.4, 0.9, 1.4), C.Box, 1.3 },
		{ Vector3.new(1.5, 0.8, 1.1), Color3.fromRGB(240, 186, 50), 0 },
		{ Vector3.new(0.8, 1, 0.5), C.Box, -1.3 },
	} do
		for h = 0, 1 do
			part(m, "PackStack" .. i, spec[1], CFrame.new(6.3, TOP + spec[1].Y / 2 + h * spec[1].Y, z + spec[3]), spec[2], Enum.Material.Cardboard, { collide = false })
		end
	end
	part(m, "PackMat", Vector3.new(1.4, 0.05, 2.6), CFrame.new(7.9, TOP + 0.03, z), C.DarkSteel, Enum.Material.Rubber, { collide = false })
	station(m, "Packaging", "Packaging", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.9, TOP + 0.06, z), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, z + 2), 3.4)
	m.Parent = parent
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

local function buildTrash(parent)
	local z = 13.2
	local m = Instance.new("Model")
	m.Name = "TrashBin"
	part(m, "Bin", Vector3.new(2, 2.8, 2), CFrame.new(7.1, FLOOR + 1.4, z), Color3.fromRGB(60, 64, 60), Enum.Material.Plastic)
	part(m, "Lid", Vector3.new(2.1, 0.15, 2.1), CFrame.new(7.1, FLOOR + 2.85, z), Color3.fromRGB(40, 42, 40), Enum.Material.Plastic)
	station(m, "Trash", "Trash", Vector3.new(8.3, FLOOR + 2.9, z), Vector3.new(7.1, FLOOR + 2.9, z), Vector3.new(8.15, FLOOR + 2.5, z + 0.8), 1.6)
	m.Parent = parent
end

local function buildRiceCooker(parent)
	local z = 16.5
	lineCounter(parent, "RiceCounter", 14.4, 18.8)
	local m = Instance.new("Model")
	m.Name = "RiceCooker"
	part(m, "Body", Vector3.new(1.6, 2.4, 2.4), CFrame.new(7.1, TOP + 0.8, z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(235, 235, 232), Enum.Material.SmoothPlastic, { shape = Enum.PartType.Cylinder })
	part(m, "Lid", Vector3.new(0.3, 2.45, 2.45), CFrame.new(7.1, TOP + 1.75, z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(210, 210, 206), Enum.Material.SmoothPlastic, { shape = Enum.PartType.Cylinder, collide = false })
	part(m, "Panel", Vector3.new(0.1, 0.5, 0.8), CFrame.new(8.36, TOP + 0.8, z), C.Black, Enum.Material.Glass, { collide = false })
	station(m, "RiceCooker", "Rice Cooker", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.1, TOP + 1.6, z), Vector3.new(8.42, TOP + 1.2, z), 3)
	m:SetAttribute("Servings", 0)
	m.Parent = parent
end

local function buildBeverage(parent)
	local z1, z2 = 18.8, 26
	lineCounter(parent, "BeverageCounter", z1, z2)
	-- Dispenser
	local z = 21.5
	local m = Instance.new("Model")
	m.Name = "ColaDispenser"
	part(m, "Body", Vector3.new(2, 3.4, 2.6), CFrame.new(6.6, TOP + 1.7, z), C.Red, Enum.Material.SmoothPlastic)
	part(m, "Front", Vector3.new(0.1, 1.2, 2.2), CFrame.new(7.65, TOP + 2.6, z), C.Black, Enum.Material.Glass, { collide = false })
	part(m, "Nozzle", Vector3.new(0.6, 0.4, 0.4), CFrame.new(7.9, TOP + 2.2, z), C.DarkSteel, Enum.Material.Metal, { collide = false })
	part(m, "DripTray", Vector3.new(1.2, 0.1, 1.2), CFrame.new(7.9, TOP + 0.05, z), C.DarkSteel, Enum.Material.DiamondPlate, { collide = false })
	local stream = part(m, "Stream", Vector3.new(0.12, 0.9, 0.12), CFrame.new(7.9, TOP + 1.55, z), Color3.fromRGB(70, 30, 20), Enum.Material.Glass, { collide = false, transparency = 1, shadow = false })
	stream.CanQuery = false
	station(m, "Dispenser", "Cola Dispenser", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, z), Vector3.new(7.9, TOP + 0.1, z), Vector3.new(7.72, TOP + 3.2, z + 0.9), 4)
	m.Parent = parent

	-- Cup stack (supply)
	local cz = 24.5
	local cups = Instance.new("Model")
	cups.Name = "Supply_EmptyCup"
	for i = 0, 3 do
		part(cups, "Cup", Vector3.new(0.6, 0.35, 0.6), CFrame.new(7.4, TOP + 0.18 + i * 0.3, cz), C.Red, Enum.Material.SmoothPlastic, { collide = false })
	end
	station(cups, "Supply", "Cups", Vector3.new(LINE_FRONT + 0.2, TOP + 0.6, cz), Vector3.new(7.4, TOP + 1.4, cz), Vector3.new(LINE_FRONT + 0.05, TOP + 0.15, cz + 0.8), 2.2)
	cups:SetAttribute("Item", "EmptyCup")
	cups.Parent = parent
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

local function buildFryerBaskets(parent)
	local fryerX = 19.06
	for i, z in { -6.31, -3.36 } do
		local m = Instance.new("Model")
		m.Name = "FryerBasket" .. (if i == 1 then "A" else "B")
		local basket = part(m, "Basket", Vector3.new(3, 0.7, 2.2), CFrame.new(fryerX - 1.2, FRYER_TOP + 0.55, z), C.Wire, Enum.Material.DiamondPlate, { collide = false, transparency = 0.35 })
		part(m, "BasketHandle", Vector3.new(1.4, 0.15, 0.2), CFrame.new(fryerX - 3.3, FRYER_TOP + 0.9, z), C.Black, Enum.Material.Plastic, { collide = false })
		local oil = part(m, "Oil", Vector3.new(3.4, 0.08, 2.5), CFrame.new(fryerX - 1.2, FRYER_TOP + 0.12, z), Color3.fromRGB(190, 140, 40), Enum.Material.Glass, { collide = false, transparency = 0.2, shadow = false })
		oil.CanQuery = false
		emitter(oil, "Bubbles", Color3.fromRGB(255, 230, 170), 25, 1.5, 0.12)
		emitter(oil, "Steam", Color3.fromRGB(240, 240, 240), 6, 3, 0.5)
		station(m, "FryerBasket", "Fryer Basket " .. (if i == 1 then "A" else "B"), Vector3.new(COOK_FRONT - 0.3, FRYER_TOP + 0.6, z), Vector3.new(fryerX - 1.2, FRYER_TOP + 0.3, z), Vector3.new(COOK_FRONT - 0.1, FRYER_TOP - 0.4, z + 0.9), 2.4)
		m:SetAttribute("OilLevel", 100) -- cooking oil: not consumed in Phase 1 (hook)
		basket:SetAttribute("RaisedY", FRYER_TOP + 0.55)
		basket:SetAttribute("LoweredY", FRYER_TOP + 0.1)
		m.Parent = parent
	end
end

local function buildGrill(parent)
	local x, z = 19.06, 1.34
	local m = Instance.new("Model")
	m.Name = "GrillStation"
	local surface = part(m, "GrillSurface", Vector3.new(6.6, 0.06, 5.4), CFrame.new(x, FRYER_TOP + 0.13, z), Color3.fromRGB(45, 42, 40), Enum.Material.CorrodedMetal, { collide = false, shadow = false })
	surface.CanQuery = false
	emitter(surface, "Smoke", Color3.fromRGB(200, 200, 200), 8, 2.5, 0.4)
	station(m, "Grill", "Grill", Vector3.new(COOK_FRONT - 0.3, FRYER_TOP + 0.6, z), Vector3.new(x - 1.5, FRYER_TOP + 0.16, z), Vector3.new(COOK_FRONT - 0.1, FRYER_TOP - 0.4, z + 2), 2.2)
	m.Parent = parent
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------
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

	local supplies = folder(kitchen, "FoodSupplies")
	local prep = folder(kitchen, "PreparationStations")
	local cook = folder(kitchen, "CookingStations")
	local beverage = folder(kitchen, "BeverageStation")
	local packaging = folder(kitchen, "PackagingArea")

	buildSupplies(supplies)
	buildBreading(prep)
	buildAssembly(prep)
	buildPackaging(packaging)
	buildPass(packaging)
	buildTrash(packaging)
	buildRiceCooker(cook)
	buildBeverage(beverage)
	buildFryerBaskets(cook)
	buildGrill(cook)

	return string.format("Food stations built: %d stations", #CollectionService:GetTagged("FoodStation"))
end

return Builder
