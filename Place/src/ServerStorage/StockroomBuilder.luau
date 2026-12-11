-- StockroomBuilder (ModuleScript)
-- Location: ServerStorage > StockroomBuilder
--
-- Phase 2 geometry, built in Edit mode after RestaurantBuilder:
--   require(game.ServerStorage.StockroomBuilder).Build()
-- (RestaurantBuilder.Build() also calls it at the end.)
--
-- Builds:
--   * Workspace.Restaurant.Stockroom: an annex behind the restaurant's east
--     wall (x 60..86, the full depth of the building). It is entered from the
--     corridor (StockroomDoor, the old back exit) and from the janitor closet
--     (ClosetStockroomDoor), so kitchen -> closet -> stockroom -> corridor ->
--     kitchen is a loop.
--     Inside: four shelf units (one labelled slot per supply, tag
--     "StockShelfSlot"), the receiving area where deliveries appear (tag
--     "ReceivingArea"), the unpacking table (tag "UnpackTable") and the
--     cardboard recycler (tag "BoxRecycler").
--   * Two VISUAL-ONLY fire exits (dining north wall, stockroom east wall):
--     closed, collidable, no prompt, no teleport.
--   * Workspace.Restaurant.Exterior.ExteriorBoundary: perimeter walls with an
--     invisible cap, forecourt walls so the front sidewalk is the only outdoor
--     space, a dark service yard, lamp posts and distant silhouettes.
-- Build() removes what it made before (tag "Phase2Built") and rebuilds.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local InventoryConfig = require(ReplicatedStorage.Food.InventoryConfig)

local Builder = {}

local FLOOR = 1
local WALL_TOP = 15 -- underside of the ceiling (same as the restaurant)
local DOOR_H = 8.5
local T = 1 -- exterior wall thickness

-- Annex footprint (interior faces).
local AX1, AX2 = 60, 85 -- x: restaurant east wall face .. annex east wall inner face
local AZ1, AZ2 = -39, 39 -- z: inner faces of the annex north / south walls

local C = {
	Wall = Color3.fromRGB(236, 228, 214),
	InnerWall = Color3.fromRGB(196, 198, 194),
	Band = Color3.fromRGB(176, 32, 38),
	Floor = Color3.fromRGB(128, 126, 122),
	Ceiling = Color3.fromRGB(215, 215, 210),
	Roof = Color3.fromRGB(110, 110, 112),
	Steel = Color3.fromRGB(150, 154, 158),
	DarkSteel = Color3.fromRGB(60, 62, 66),
	Shelf = Color3.fromRGB(70, 90, 120),
	Board = Color3.fromRGB(180, 184, 188),
	Yellow = Color3.fromRGB(235, 200, 40),
	FireDoor = Color3.fromRGB(150, 36, 36),
	ExitGreen = Color3.fromRGB(40, 200, 90),
	Concrete = Color3.fromRGB(120, 118, 114),
	Asphalt = Color3.fromRGB(38, 38, 40),
	Brick = Color3.fromRGB(92, 62, 52),
	Silhouette = Color3.fromRGB(18, 20, 26),
	Cardboard = Color3.fromRGB(176, 136, 90),
}

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------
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
	p.CanCollide = opts.collide ~= false
	p.CanTouch = false
	p.CanQuery = opts.query ~= false
	p.Transparency = opts.transparency or 0
	if opts.shadow == false then
		p.CastShadow = false
	end
	p.Parent = parent
	return p
end

-- Axis-aligned box from corner coordinates.
local function box(parent, name, x1, y1, z1, x2, y2, z2, color, material, opts)
	return part(parent, name, Vector3.new(x2 - x1, y2 - y1, z2 - z1), CFrame.new((x1 + x2) / 2, (y1 + y2) / 2, (z1 + z2) / 2), color, material, opts)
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

local function mark(inst: Instance)
	CollectionService:AddTag(inst, "Phase2Built")
	return inst
end

-- A wall along X (fixed z range) or Z (fixed x range) with rectangular
-- openings { s, e, top }. Segments run from y 0 (ground) to yTop.
local function wall(parent, name, axis, f1, f2, a1, a2, yTop, openings, color, material)
	table.sort(openings, function(a, b)
		return a.s < b.s
	end)
	local function seg(s, e, y0, y1)
		if e - s < 0.01 or y1 - y0 < 0.01 then
			return
		end
		if axis == "X" then
			box(parent, name, s, y0, f1, e, y1, f2, color, material)
		else
			box(parent, name, f1, y0, s, f2, y1, e, color, material)
		end
	end
	local cursor = a1
	for _, o in openings do
		seg(cursor, o.s, 0, yTop)
		seg(o.s, o.e, FLOOR + o.top, yTop)
		cursor = o.e
	end
	seg(cursor, a2, 0, yTop)
end

local function sign(parent, name, cf, size, text, bg, fg, face)
	local p = part(parent, name, size, cf, bg, Enum.Material.SmoothPlastic, { collide = false, query = false, shadow = false })
	local gui = Instance.new("SurfaceGui")
	gui.Face = face or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.3
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = fg
	label.Text = text
	label.Parent = gui
	gui.Parent = p
	return p, label
end

local function ceilingLight(parent, x, z, brightness)
	local p = box(parent, "LightPanel", x - 1.5, WALL_TOP - 0.15, z - 3, x + 1.5, WALL_TOP, z + 3, Color3.fromRGB(240, 240, 228), Enum.Material.Neon, { collide = false, query = false, shadow = false })
	local l = Instance.new("SurfaceLight")
	l.Face = Enum.NormalId.Bottom
	l.Range = 18
	l.Angle = 120
	l.Brightness = brightness
	l.Color = Color3.fromRGB(255, 240, 215)
	l.Parent = p
	return p
end

--------------------------------------------------------------------------
-- Fire exit (VISUAL ONLY): frame + steel leaf + push bar + lit EXIT sign.
-- axis "X": the door lies in a wall running along X at z = fixed;
-- inward = +1 / -1 is the room side (signs and push bar face it).
--------------------------------------------------------------------------
local function fireExit(parent, name, axis, fixed, s, e, wallT, inward)
	local m = Instance.new("Model")
	m.Name = name
	local post = 0.35
	local depth = wallT + 0.2
	local function at(a, y, n)
		-- a = position along the wall, n = offset towards the room
		return if axis == "X" then CFrame.new(a, y, fixed + n * inward) else CFrame.new(fixed + n * inward, y, a)
	end
	local function sz(along, h, d)
		return if axis == "X" then Vector3.new(along, h, d) else Vector3.new(d, h, along)
	end
	local yFloor = FLOOR
	part(m, "FrameL", sz(post, DOOR_H, depth), at(s + post / 2, yFloor + DOOR_H / 2, 0), C.DarkSteel, Enum.Material.Metal)
	part(m, "FrameR", sz(post, DOOR_H, depth), at(e - post / 2, yFloor + DOOR_H / 2, 0), C.DarkSteel, Enum.Material.Metal)
	part(m, "FrameTop", sz(e - s, post, depth), at((s + e) / 2, yFloor + DOOR_H - post / 2, 0), C.DarkSteel, Enum.Material.Metal)
	-- The leaf fills the whole opening inside the frame: no gaps to slip through.
	local leafW = e - s - post * 2
	local leafH = DOOR_H - post
	part(m, "Leaf", sz(leafW, leafH, 0.4), at((s + e) / 2, yFloor + leafH / 2, 0), C.FireDoor, Enum.Material.Metal)
	part(m, "Threshold", sz(e - s, 0.1, depth), at((s + e) / 2, yFloor + 0.05, 0), C.DarkSteel, Enum.Material.DiamondPlate, { collide = false })
	-- Push bar on the room side.
	part(m, "PushBar", sz(leafW - 0.8, 0.25, 0.25), at((s + e) / 2, yFloor + 3.6, 0.35), C.Steel, Enum.Material.Metal, { collide = false })
	for _, d in { -1, 1 } do
		part(m, "PushBarMount", sz(0.2, 0.4, 0.3), at((s + e) / 2 + d * (leafW / 2 - 0.5), yFloor + 3.6, 0.3), C.DarkSteel, Enum.Material.Metal, { collide = false })
	end
	-- Signs (room side). Face is chosen so the text reads from the room.
	local face = if axis == "X"
		then (if inward > 0 then Enum.NormalId.Back else Enum.NormalId.Front)
		else (if inward > 0 then Enum.NormalId.Right else Enum.NormalId.Left)
	local exitSign = sign(m, "ExitSign", at((s + e) / 2, yFloor + DOOR_H + 0.7, 0.75), sz(2.6, 0.8, 0.2), "FIRE EXIT", C.ExitGreen, Color3.new(1, 1, 1), face)
	exitSign.Material = Enum.Material.Neon
	local glow = Instance.new("PointLight")
	glow.Color = C.ExitGreen
	glow.Range = 7
	glow.Brightness = 0.6
	glow.Parent = exitSign
	sign(m, "AlarmSign", at((s + e) / 2, yFloor + 5.4, 0.22), sz(leafW - 0.6, 0.9, 0.05), "EMERGENCY EXIT ONLY\nALARM WILL SOUND", Color3.new(1, 1, 1), Color3.fromRGB(180, 20, 20), face)
	m:SetAttribute("VisualOnly", true) -- not usable in Phase 2 (future interaction point)
	CollectionService:AddTag(m, "FireExit")
	mark(m)
	m.Parent = parent
	return m
end

--------------------------------------------------------------------------
-- Stockroom annex structure
--------------------------------------------------------------------------
local ROLLUP = { s = 74, e = 84, top = 10 } -- delivery door (visual, closed) in the south wall
local FIRE_STOCK = { s = -12, e = -8 } -- stockroom fire exit in the east wall

local function buildAnnexStructure(stockroom, structure, fireExits)
	local s = folder(stockroom, "Structure")
	local yTop = WALL_TOP + 1 -- walls run up to the top of the ceiling slab
	-- Floor (with a footing under the walls).
	box(s, "Floor", AX1 - 0.5, 0, AZ1 - T, AX2 + T, FLOOR, AZ2 + T, C.Floor, Enum.Material.Concrete)
	-- North wall (solid) and south wall (roll-up door).
	wall(s, "NorthWall", "X", AZ1 - T, AZ1, AX1 - 0.5, AX2 + T, yTop, {}, C.Wall, Enum.Material.Plaster)
	wall(s, "SouthWall", "X", AZ2, AZ2 + T, AX1 - 0.5, AX2 + T, yTop, { { s = ROLLUP.s, e = ROLLUP.e, top = ROLLUP.top } }, C.Wall, Enum.Material.Plaster)
	-- East wall with the fire exit opening.
	wall(s, "EastWall", "Z", AX2, AX2 + T, AZ1, AZ2, yTop, { { s = FIRE_STOCK.s, e = FIRE_STOCK.e, top = DOOR_H } }, C.Wall, Enum.Material.Plaster)
	-- Inside face colour on the east wall (thin, non-colliding skin).
	-- Ceiling + roof + parapet.
	box(s, "Ceiling", AX1 - 0.5, WALL_TOP, AZ1, AX2, WALL_TOP + 1, AZ2, C.Ceiling, Enum.Material.SmoothPlastic)
	box(s, "RoofDeck", AX1 - 0.5, WALL_TOP + 1, AZ1 - T, AX2 + T, WALL_TOP + 1.4, AZ2 + T, C.Roof, Enum.Material.Asphalt)
	box(s, "Parapet", AX2 + T - 0.8, WALL_TOP + 1, AZ1 - T, AX2 + T + 0.3, WALL_TOP + 3.2, AZ2 + T, C.Wall, Enum.Material.Plaster)
	box(s, "Parapet", AX1 - 0.5, WALL_TOP + 1, AZ1 - T - 0.3, AX2 + T + 0.3, WALL_TOP + 3.2, AZ1 - T + 0.8, C.Wall, Enum.Material.Plaster)
	box(s, "Parapet", AX1 - 0.5, WALL_TOP + 1, AZ2 + T - 0.8, AX2 + T + 0.3, WALL_TOP + 3.2, AZ2 + T + 0.3, C.Wall, Enum.Material.Plaster)
	-- Red band like the restaurant's.
	box(s, "ExteriorBand", AX2 + T, WALL_TOP - 0.6, AZ1 - T - 0.05, AX2 + T + 0.05, WALL_TOP + 1, AZ2 + T + 0.05, C.Band, Enum.Material.SmoothPlastic, { collide = false })

	-- Roll-up delivery door: closed steel shutter filling the opening (visual).
	local shutter = Instance.new("Model")
	shutter.Name = "DeliveryShutter"
	box(shutter, "Shutter", ROLLUP.s, FLOOR, AZ2 + 0.2, ROLLUP.e, FLOOR + ROLLUP.top, AZ2 + 0.8, C.Steel, Enum.Material.CorrodedMetal)
	for y = FLOOR + 0.8, FLOOR + ROLLUP.top - 0.4, 0.8 do
		box(shutter, "Rib", ROLLUP.s, y, AZ2 + 0.1, ROLLUP.e, y + 0.12, AZ2 + 0.2, C.DarkSteel, Enum.Material.Metal, { collide = false, query = false })
	end
	box(shutter, "Housing", ROLLUP.s - 0.3, FLOOR + ROLLUP.top, AZ2 - 0.6, ROLLUP.e + 0.3, FLOOR + ROLLUP.top + 0.9, AZ2 + 0.1, C.DarkSteel, Enum.Material.Metal)
	shutter.Parent = s

	-- Lights: dim, a little uneven (it's the back room).
	for i, z in { -30, -15, 0, 15, 30 } do
		ceilingLight(s, 72, z, if i % 2 == 0 then 0.7 else 0.9)
	end

	-- Signs.
	sign(s, "StockroomSign", CFrame.new(AX1 + 0.12, FLOOR + 9.6, 33.2), Vector3.new(0.1, 1.1, 5), "STOCKROOM", C.DarkSteel, Color3.new(1, 1, 1), Enum.NormalId.Right)
	sign(s, "ReceivingSign", CFrame.new(79, FLOOR + 12, AZ2 - 0.12), Vector3.new(7, 1.2, 0.1), "RECEIVING", C.Yellow, Color3.fromRGB(20, 20, 20), Enum.NormalId.Front)

	fireExit(fireExits, "StockroomFireExit", "Z", AX2 + T / 2, FIRE_STOCK.s, FIRE_STOCK.e, T, -1)
end

--------------------------------------------------------------------------
-- Shelves: each supply gets its own labelled slot (tag "StockShelfSlot").
--------------------------------------------------------------------------
local SLOT_W = 3
local SHELF_D = 2
local UNITS = {
	{ Shelf = "DryGoods", X = 64, Z = -30 },
	{ Shelf = "ColdStorage", X = 66, Z = -19 },
	{ Shelf = "Packaging", X = 64, Z = -8 },
	{ Shelf = "Liquids", X = 66, Z = 3 },
}

local function buildShelves(stockroom)
	local shelves = folder(stockroom, "Shelves")
	for _, u in UNITS do
		local ids = {}
		for _, s in InventoryConfig.List do
			if s.Shelf == u.Shelf then
				table.insert(ids, s.Id)
			end
		end
		local def = InventoryConfig.Shelves[u.Shelf]
		local unit = Instance.new("Model")
		unit.Name = u.Shelf
		local x1, x2 = u.X, u.X + #ids * SLOT_W
		local z1, z2 = u.Z - SHELF_D / 2, u.Z + SHELF_D / 2
		-- Frame: back panel, end uprights, three boards.
		box(unit, "Back", x1, FLOOR, z1, x2, FLOOR + 7, z1 + 0.15, C.Shelf, Enum.Material.Metal)
		for _, x in { x1, x2 } do
			box(unit, "Upright", x - 0.15, FLOOR, z1, x + 0.15, FLOOR + 7, z2, C.Shelf, Enum.Material.Metal)
		end
		for _, y in { 0.3, 2.6, 4.9 } do
			box(unit, "Board", x1, FLOOR + y, z1, x2, FLOOR + y + 0.15, z2, C.Board, Enum.Material.Metal)
		end
		sign(unit, "Header", CFrame.new((x1 + x2) / 2, FLOOR + 7.5, z2 - 0.2), Vector3.new(x2 - x1, 0.8, 0.1), string.upper(def.Label), def.Color, Color3.fromRGB(20, 20, 20), Enum.NormalId.Back)

		for i, id in ids do
			local sx = x1 + (i - 0.5) * SLOT_W
			local slot = Instance.new("Model")
			slot.Name = "Shelf_" .. id
			slot.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
			local _, label = sign(slot, "Label", CFrame.new(sx, FLOOR + 2.35, z2 + 0.06), Vector3.new(SLOT_W - 0.3, 0.55, 0.06), InventoryConfig.Name(id), Color3.new(1, 1, 1), Color3.fromRGB(20, 20, 20), Enum.NormalId.Back)
			label.Name = "Text"
			local _, count = sign(slot, "CountTag", CFrame.new(sx, FLOOR + 4.65, z2 + 0.06), Vector3.new(1.4, 0.45, 0.06), "0", def.Color, Color3.fromRGB(20, 20, 20), Enum.NormalId.Back)
			count.Name = "Count"
			local anchor = part(slot, "PromptPart", Vector3.new(0.4, 0.4, 0.4), CFrame.new(sx, FLOOR + 3.3, z2 + 0.4), C.DarkSteel, nil, { collide = false, query = false, transparency = 1, shadow = false })
			local attach = Instance.new("Attachment")
			attach.Name = "Interact"
			attach.Parent = anchor
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "ShelfPrompt"
			prompt.ObjectText = def.Label .. ": " .. InventoryConfig.Name(id)
			prompt.ActionText = InventoryConfig.Name(id)
			prompt.MaxActivationDistance = 5
			prompt.RequiresLineOfSight = false
			prompt.Parent = attach
			-- Where the server draws stock cartons (two boards).
			local spot = part(slot, "StockSpot", Vector3.new(0.2, 0.2, 0.2), CFrame.new(sx, FLOOR + 0.45, u.Z), C.DarkSteel, nil, { collide = false, query = false, transparency = 1, shadow = false })
			spot:SetAttribute("Color", def.Color)
			slot:SetAttribute("SupplyId", id)
			slot:SetAttribute("ShelfUnit", u.Shelf)
			CollectionService:AddTag(slot, "StockShelfSlot")
			slot.Parent = unit
		end
		unit.Parent = shelves
	end
end

--------------------------------------------------------------------------
-- Receiving area (deliveries appear here), unpacking table, recycler
--------------------------------------------------------------------------
local RECEIVING_SLOTS = {
	Vector3.new(77, FLOOR, 28.5),
	Vector3.new(81.5, FLOOR, 28.5),
	Vector3.new(77, FLOOR, 34),
	Vector3.new(81.5, FLOOR, 34),
}

local function buildReceiving(stockroom)
	local area = folder(stockroom, "ReceivingArea")
	local m = Instance.new("Model")
	m.Name = "ReceivingZone"
	-- Yellow outline around the whole zone + a square per spot.
	local x1, x2, z1, z2 = 74.5, 84, 26, 36.5
	for _, b in {
		{ x1, z1, x2, z1 + 0.15 },
		{ x1, z2 - 0.15, x2, z2 },
		{ x1, z1, x1 + 0.15, z2 },
	} do
		box(m, "FloorLine", b[1], FLOOR, b[2], b[3], FLOOR + 0.02, b[4], C.Yellow, Enum.Material.SmoothPlastic, { collide = false, query = false, shadow = false })
	end
	local anchor = part(m, "SlotAnchor", Vector3.new(0.2, 0.2, 0.2), CFrame.new(79, FLOOR + 0.1, 31), C.DarkSteel, nil, { collide = false, query = false, transparency = 1, shadow = false })
	for i, p in RECEIVING_SLOTS do
		box(m, "SpotMark", p.X - 1.2, FLOOR, p.Z - 1.0, p.X + 1.2, FLOOR + 0.015, p.Z + 1.0, Color3.fromRGB(90, 88, 60), Enum.Material.SmoothPlastic, { collide = false, query = false, shadow = false })
		local a = Instance.new("Attachment")
		a.Name = "Slot" .. i
		a.Parent = anchor -- parent first: WorldCFrame needs the parent part
		a.WorldCFrame = CFrame.new(p)
	end
	-- Arrival buzzer speaker + warning light on the wall.
	box(m, "Speaker", AX2 - 0.4, FLOOR + 9, 30.5, AX2, FLOOR + 9.8, 31.5, C.DarkSteel, Enum.Material.Metal, { collide = false })
	local light = box(m, "ArrivalLight", AX2 - 0.35, FLOOR + 10.4, 30.7, AX2, FLOOR + 11, 31.3, Color3.fromRGB(90, 30, 20), Enum.Material.SmoothPlastic, { collide = false, shadow = false })
	local pl = Instance.new("PointLight")
	pl.Name = "Glow"
	pl.Color = Color3.fromRGB(255, 120, 40)
	pl.Range = 14
	pl.Brightness = 0
	pl.Parent = light
	CollectionService:AddTag(m, "ReceivingArea")
	m.Parent = area
end

local function buildUnpacking(stockroom)
	local area = folder(stockroom, "UnpackingArea")
	local m = Instance.new("Model")
	m.Name = "UnpackTable"
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local x1, x2, z1, z2 = 81.5, 84.5, 3.5, 14.5
	local topY = FLOOR + 3
	box(m, "Top", x1, topY - 0.2, z1, x2, topY, z2, C.Board, Enum.Material.Metal)
	for _, p in { { x1 + 0.2, z1 + 0.2 }, { x2 - 0.2, z1 + 0.2 }, { x1 + 0.2, z2 - 0.2 }, { x2 - 0.2, z2 - 0.2 } } do
		box(m, "Leg", p[1] - 0.15, FLOOR, p[2] - 0.15, p[1] + 0.15, topY - 0.2, p[2] + 0.15, C.DarkSteel, Enum.Material.Metal)
	end
	box(m, "Shelf", x1 + 0.2, FLOOR + 0.6, z1 + 0.2, x2 - 0.2, FLOOR + 0.75, z2 - 0.2, C.DarkSteel, Enum.Material.Metal)
	local anchor = part(m, "PromptPart", Vector3.new(0.4, 0.4, 0.4), CFrame.new(x1 - 0.3, topY + 0.6, (z1 + z2) / 2), C.DarkSteel, nil, { collide = false, query = false, transparency = 1, shadow = false })
	local attach = Instance.new("Attachment")
	attach.Name = "Interact"
	attach.Parent = anchor
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TablePrompt"
	prompt.ObjectText = "Unpacking Table"
	prompt.ActionText = "Unpacking Table"
	prompt.MaxActivationDistance = 6.5
	prompt.RequiresLineOfSight = false
	prompt.Parent = attach
	local slots = part(m, "SlotAnchor", Vector3.new(0.2, 0.2, 0.2), CFrame.new(83, topY, 9), C.DarkSteel, nil, { collide = false, query = false, transparency = 1, shadow = false })
	for i, z in { 5.4, 9, 12.6 } do
		local a = Instance.new("Attachment")
		a.Name = "Slot" .. i
		a.Parent = slots
		a.WorldCFrame = CFrame.new(83, topY, z)
	end
	sign(m, "Sign", CFrame.new(AX2 - 0.08, FLOOR + 6.5, 9), Vector3.new(0.1, 1, 6), "UNPACKING", C.DarkSteel, Color3.new(1, 1, 1), Enum.NormalId.Left)
	m:SetAttribute("FreeSlots", 3)
	CollectionService:AddTag(m, "UnpackTable")
	m.Parent = area

	-- Cardboard recycler (flatten empty boxes here).
	local r = Instance.new("Model")
	r.Name = "BoxRecycler"
	r.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local rx1, rx2, rz1, rz2 = 81.5, 84.5, 17, 21
	box(r, "Base", rx1, FLOOR, rz1, rx2, FLOOR + 0.4, rz2, C.DarkSteel, Enum.Material.Metal)
	for _, b in {
		{ rx1, rz1, rx1 + 0.15, rz2 },
		{ rx2 - 0.15, rz1, rx2, rz2 },
		{ rx1, rz1, rx2, rz1 + 0.15 },
		{ rx1, rz2 - 0.15, rx2, rz2 },
	} do
		box(r, "Cage", b[1], FLOOR + 0.4, b[2], b[3], FLOOR + 4, b[4], C.Steel, Enum.Material.DiamondPlate, { transparency = 0.3 })
	end
	box(r, "FlatCardboard", rx1 + 0.3, FLOOR + 0.4, rz1 + 0.3, rx2 - 0.3, FLOOR + 1.2, rz2 - 0.3, C.Cardboard, Enum.Material.Cardboard, { collide = false })
	local ranchor = part(r, "PromptPart", Vector3.new(0.4, 0.4, 0.4), CFrame.new(rx1 - 0.3, FLOOR + 3, (rz1 + rz2) / 2), C.DarkSteel, nil, { collide = false, query = false, transparency = 1, shadow = false })
	local rattach = Instance.new("Attachment")
	rattach.Name = "Interact"
	rattach.Parent = ranchor
	local rprompt = Instance.new("ProximityPrompt")
	rprompt.Name = "RecyclePrompt"
	rprompt.ObjectText = "Cardboard Recycling"
	rprompt.ActionText = "Cardboard Recycling"
	rprompt.MaxActivationDistance = 5
	rprompt.RequiresLineOfSight = false
	rprompt.Parent = rattach
	sign(r, "Sign", CFrame.new(AX2 - 0.08, FLOOR + 5.5, 19), Vector3.new(0.1, 0.8, 4), "CARDBOARD", Color3.fromRGB(40, 110, 60), Color3.new(1, 1, 1), Enum.NormalId.Left)
	CollectionService:AddTag(r, "BoxRecycler")
	r.Parent = area

	folder(stockroom, "Deliveries") -- runtime boxes go here
end

--------------------------------------------------------------------------
-- Exterior boundary (non-playable)
--------------------------------------------------------------------------
local PX1, PX2 = -79, 100 -- perimeter wall outer faces
local PZ1, PZ2 = -56, 56
local BOUND_H = 20
local CAP_H = 90 -- invisible barrier height

local function buildBoundary(restaurant)
	local exterior = folder(restaurant, "Exterior")
	local f = Instance.new("Folder")
	f.Name = "ExteriorBoundary"
	mark(f)

	local function barrier(x1, z1, x2, z2, color, material)
		box(f, "PerimeterWall", x1, 0, z1, x2, BOUND_H, z2, color, material)
		box(f, "InvisibleCap", x1, BOUND_H, z1, x2, CAP_H, z2, color, nil, { transparency = 1, query = false, shadow = false })
	end
	-- Outer ring (overlapping corners so there's never a gap).
	barrier(PX1, PZ1, PX2, PZ1 + 1, C.Brick, Enum.Material.Brick)
	barrier(PX1, PZ2 - 1, PX2, PZ2, C.Brick, Enum.Material.Brick)
	barrier(PX1, PZ1, PX1 + 1, PZ2, C.Brick, Enum.Material.Brick)
	barrier(PX2 - 1, PZ1, PX2, PZ2, C.Brick, Enum.Material.Brick)
	-- Forecourt walls: the front sidewalk is the only outdoor space. They tie
	-- into the restaurant's corner columns (x -60) so the yards behind are
	-- sealed off.
	barrier(PX1, -41, -59.2, -40, C.Brick, Enum.Material.Brick)
	barrier(PX1, 40, -59.2, 41, C.Brick, Enum.Material.Brick)
	-- Invisible lid over the forecourt (no climbing out of it).
	box(f, "ForecourtLid", PX1, CAP_H, -41, -59.2, CAP_H + 1, 41, C.Brick, nil, { transparency = 1, query = false, shadow = false })

	-- Ground: dark service yard + forecourt paving (decor, flush on the baseplate).
	box(f, "Yard", PX1 + 1, 0, PZ1 + 1, PX2 - 1, 0.04, PZ2 - 1, C.Asphalt, Enum.Material.Asphalt, { query = false })
	box(f, "Forecourt", PX1 + 1, 0.04, -40, -60, 0.06, 40, C.Concrete, Enum.Material.Concrete, { query = false })

	-- Lamp posts (dim sodium light).
	for _, p in { { -74, -30 }, { -74, 30 }, { 0, -51 }, { 0, 51 }, { 70, -51 }, { 92, 46 } } do
		local x, z = p[1], p[2]
		box(f, "LampPost", x - 0.25, 0, z - 0.25, x + 0.25, 14, z + 0.25, C.DarkSteel, Enum.Material.Metal)
		local head = box(f, "LampHead", x - 0.8, 14, z - 0.5, x + 0.8, 14.5, z + 0.5, Color3.fromRGB(255, 190, 110), Enum.Material.Neon, { collide = false, shadow = false })
		local l = Instance.new("SpotLight")
		l.Face = Enum.NormalId.Bottom
		l.Range = 26
		l.Angle = 100
		l.Brightness = 1.2
		l.Color = Color3.fromRGB(255, 180, 100)
		l.Parent = head
	end

	-- Distant silhouettes beyond the wall (scenery only, no collision).
	local rng = Random.new(7)
	for i = 1, 22 do
		local angle = (i / 22) * math.pi * 2
		local dist = rng:NextNumber(150, 230)
		local x, z = 10 + math.cos(angle) * dist * 1.1, math.sin(angle) * dist
		local w, d, h = rng:NextNumber(20, 45), rng:NextNumber(20, 45), rng:NextNumber(30, 90)
		box(f, "Silhouette", x - w / 2, 0, z - d / 2, x + w / 2, h, z + d / 2, C.Silhouette, Enum.Material.SmoothPlastic, { collide = false, query = false, shadow = false })
	end

	f.Parent = exterior
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------
function Builder.Build()
	local restaurant = Workspace:FindFirstChild("Restaurant")
	assert(restaurant, "Build the restaurant first (RestaurantBuilder.Build())")
	for _, inst in CollectionService:GetTagged("Phase2Built") do
		inst:Destroy()
	end

	local stockroom = Instance.new("Folder")
	stockroom.Name = "Stockroom"
	mark(stockroom)
	local fireExits = folder(restaurant.Structure, "FireExits")

	buildAnnexStructure(stockroom, nil, fireExits)
	task.wait()
	buildShelves(stockroom)
	buildReceiving(stockroom)
	buildUnpacking(stockroom)
	stockroom.Parent = restaurant
	task.wait()

	-- Dining-room fire exit in the opening RestaurantBuilder leaves in the
	-- north wall (x -12.5 .. -8.5).
	fireExit(fireExits, "DiningFireExit", "X", -39.5, -12.5, -8.5, 1, 1)

	buildBoundary(restaurant)

	return string.format("Stockroom built: %d shelf slots, %d fire exits", #CollectionService:GetTagged("StockShelfSlot"), #CollectionService:GetTagged("FireExit"))
end

return Builder
