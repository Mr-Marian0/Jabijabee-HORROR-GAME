-- RestaurantBuilder (ModuleScript)
-- Location: ServerStorage > RestaurantBuilder
--
-- Builds the whole restaurant (Workspace.Restaurant) from the reference floor
-- plan Place/RestaurantLayout/Topview.png (546 x 380 px).
--
-- HOW TO RUN (Studio, Edit mode, Command Bar):
--   require(game.ServerStorage.RestaurantBuilder).Build()
--   require(game.ServerStorage.RestaurantBuilder).SetCeilingVisible(false) -- peek inside
--
-- Build() deletes any existing Workspace.Restaurant and rebuilds it, so edit
-- the LAYOUT tables below and run it again.
--
-- COORDINATES: every rectangle / wall below is written in PLAN PIXELS, read
-- straight off Topview.png (x to the right, y down). P2W converts them to
-- studs: the building outline (px 53..500 x 42..340) becomes 120 x 80 studs,
-- centred on the world origin. Plan "up" is world -Z, plan "right" is +X.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Builder = {}

--------------------------------------------------------------------------
-- Global dimensions (studs)
--------------------------------------------------------------------------
local SCALE = 120 / 447 -- studs per plan pixel
local ORIGIN_PX = Vector2.new(276.5, 191) -- plan pixel at world (0, 0)

local FLOOR_TOP = 1 -- walkable floor height (Baseplate top is 0)
local FLOOR_T = 1
local WALL_H = 14
local CEIL_T = 1
local EXT_T = 1
local INT_T = 0.6
local COOLER_T = 0.8
local DOOR_H = 8.5
local ENTRANCE_H = 9.5
local SILL_H = 3
local WINDOW_TOP = 11

local BUILDING_PX = { x1 = 53, y1 = 42, x2 = 500, y2 = 340 }

local function X(px: number): number
	return (px - ORIGIN_PX.X) * SCALE
end
local function Z(py: number): number
	return (py - ORIGIN_PX.Y) * SCALE
end

local BX1, BX2 = X(BUILDING_PX.x1), X(BUILDING_PX.x2)
local BZ1, BZ2 = Z(BUILDING_PX.y1), Z(BUILDING_PX.y2)

--------------------------------------------------------------------------
-- Palette
--------------------------------------------------------------------------
local C = {
	ExteriorWall = Color3.fromRGB(236, 228, 214),
	ExteriorBand = Color3.fromRGB(176, 32, 38),
	DiningWall = Color3.fromRGB(242, 232, 210),
	KitchenWall = Color3.fromRGB(222, 224, 222),
	CoolerWall = Color3.fromRGB(200, 214, 220),
	RestroomWall = Color3.fromRGB(214, 226, 232),
	Trim = Color3.fromRGB(150, 40, 40),
	Baseboard = Color3.fromRGB(90, 60, 50),
	DiningFloor = Color3.fromRGB(240, 222, 178),
	KitchenFloor = Color3.fromRGB(150, 146, 140),
	RestroomFloor = Color3.fromRGB(200, 212, 218),
	CoolerFloor = Color3.fromRGB(170, 175, 178),
	OfficeFloor = Color3.fromRGB(120, 110, 100),
	Ceiling = Color3.fromRGB(235, 235, 230),
	Roof = Color3.fromRGB(110, 110, 112),
	Glass = Color3.fromRGB(170, 205, 220),
	Frame = Color3.fromRGB(70, 72, 76),
	Door = Color3.fromRGB(196, 190, 178),
	KitchenDoor = Color3.fromRGB(170, 176, 180),
	SeatRed = Color3.fromRGB(196, 38, 48),
	SeatDark = Color3.fromRGB(120, 24, 30),
	TableTop = Color3.fromRGB(226, 214, 190),
	Metal = Color3.fromRGB(190, 194, 198),
	DarkMetal = Color3.fromRGB(60, 62, 66),
	Counter = Color3.fromRGB(150, 156, 166),
	CounterTop = Color3.fromRGB(205, 208, 212),
	Screen = Color3.fromRGB(20, 24, 30),
	Wood = Color3.fromRGB(140, 100, 64),
	Plant = Color3.fromRGB(70, 120, 60),
	Porcelain = Color3.fromRGB(245, 245, 245),
	Concrete = Color3.fromRGB(165, 162, 156),
}

--------------------------------------------------------------------------
-- Part helpers
--------------------------------------------------------------------------
-- opts: collide (default true), transparency, shape, shadow, reflect
local function makePart(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?, opts)
	opts = opts or {}
	local part = Instance.new(opts.class or "Part")
	part.Name = name
	part.Anchored = opts.anchored ~= false
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	local collide = opts.collide ~= false
	part.CanCollide = collide
	part.CanTouch = collide
	part.CanQuery = true
	if opts.transparency then
		part.Transparency = opts.transparency
	end
	if opts.reflect then
		part.Reflectance = opts.reflect
	end
	if opts.shape then
		part.Shape = opts.shape
	end
	if opts.shadow == false then
		part.CastShadow = false
	end
	part.Parent = parent
	return part
end

local function folder(parent: Instance?, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- Box between two world corners (x1,z1)-(x2,z2), from y0 to y1.
local function box(parent, name, x1, z1, x2, z2, y0, y1, color, material, opts)
	local sx, sz = math.abs(x2 - x1), math.abs(z2 - z1)
	local cf = CFrame.new((x1 + x2) / 2, (y0 + y1) / 2, (z1 + z2) / 2)
	return makePart(parent, name, Vector3.new(sx, y1 - y0, sz), cf, color, material, opts)
end

-- Same, but corners in plan pixels.
local function pxBox(parent, name, px1, py1, px2, py2, y0, y1, color, material, opts)
	return box(parent, name, X(px1), Z(py1), X(px2), Z(py2), y0, y1, color, material, opts)
end

--------------------------------------------------------------------------
-- Model helper: build parts in local space, then pivot into place.
--------------------------------------------------------------------------
local ModelBuilder = {}
ModelBuilder.__index = ModelBuilder

local function newModel(name: string)
	local model = Instance.new("Model")
	model.Name = name
	return setmetatable({ model = model }, ModelBuilder)
end

-- Local box: centre (x, y, z) relative to the model's floor-level origin.
function ModelBuilder:add(name, size: Vector3, x, y, z, color, material, opts)
	return makePart(self.model, name, size, CFrame.new(x, y, z), color, material, opts)
end

function ModelBuilder:addCF(name, size: Vector3, cf: CFrame, color, material, opts)
	return makePart(self.model, name, size, cf, color, material, opts)
end

-- worldCF is the floor-level pivot. Returns the Model.
function ModelBuilder:place(parent: Instance, worldCF: CFrame)
	local model = self.model
	model.WorldPivot = CFrame.new()
	model:PivotTo(worldCF)
	model.Parent = parent
	return model
end

local function at(px, py, yawDeg)
	return CFrame.new(X(px), FLOOR_TOP, Z(py)) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
end

--------------------------------------------------------------------------
-- Walls with openings
--------------------------------------------------------------------------
-- axis "X": wall runs along world X at world z = fixed.
-- axis "Z": wall runs along world Z at world x = fixed.
-- openings: { { s = along1, e = along2, bottom = y, top = y, kind = "door"|"window"|"open" } }
-- style: { color, material, baseboard = bool, trim = Color3? }
local function buildWall(parent: Instance, name: string, axis: string, fixed: number, a1: number, a2: number, t: number, openings, style)
	local wall = folder(parent, name)
	local color = style.color
	local material = style.material or Enum.Material.SmoothPlastic

	local function segment(segName, s, e, y0, y1)
		if e - s < 0.02 or y1 - y0 < 0.02 then
			return
		end
		local len, mid = e - s, (s + e) / 2
		local size = if axis == "X" then Vector3.new(len, y1 - y0, t) else Vector3.new(t, y1 - y0, len)
		local pos = if axis == "X"
			then Vector3.new(mid, FLOOR_TOP + (y0 + y1) / 2, fixed)
			else Vector3.new(fixed, FLOOR_TOP + (y0 + y1) / 2, mid)
		makePart(wall, segName, size, CFrame.new(pos), color, material)

		-- Baseboard / crown trim (decorative: no collision).
		local function strip(stripName, sy0, sy1, extra, stripColor)
			local sLen = len + 0.08
			local sSize = if axis == "X" then Vector3.new(sLen, sy1 - sy0, t + extra) else Vector3.new(t + extra, sy1 - sy0, sLen)
			local sPos = if axis == "X"
				then Vector3.new(mid, FLOOR_TOP + (sy0 + sy1) / 2, fixed)
				else Vector3.new(fixed, FLOOR_TOP + (sy0 + sy1) / 2, mid)
			makePart(wall, stripName, sSize, CFrame.new(sPos), stripColor, Enum.Material.SmoothPlastic, { collide = false, shadow = false })
		end
		if style.baseboard and y0 <= 0.001 then
			strip("Baseboard", 0, 0.5, 0.16, C.Baseboard)
		end
		if style.trim and y1 >= WALL_H - 0.001 then
			strip("CrownTrim", WALL_H - 0.45, WALL_H - 0.05, 0.12, style.trim)
		end
	end

	table.sort(openings, function(a, b)
		return a.s < b.s
	end)

	local cursor = a1
	for i, o in openings do
		segment("Wall", cursor, o.s, 0, WALL_H)
		segment("Below_" .. i, o.s, o.e, 0, o.bottom or 0)
		segment("Above_" .. i, o.s, o.e, o.top, WALL_H)

		if o.kind == "window" then
			-- Glass pane + frame (solid: players can't climb out).
			local len, mid = o.e - o.s, (o.s + o.e) / 2
			local h = o.top - o.bottom
			local yMid = FLOOR_TOP + (o.bottom + o.top) / 2
			local glassSize = if axis == "X" then Vector3.new(len, h, 0.2) else Vector3.new(0.2, h, len)
			local pos = if axis == "X" then Vector3.new(mid, yMid, fixed) else Vector3.new(fixed, yMid, mid)
			makePart(wall, "Glass", glassSize, CFrame.new(pos), C.Glass, Enum.Material.Glass, { transparency = 0.6, reflect = 0.1 })
			-- sill + head frames
			for _, y in { o.bottom, o.top } do
				local fSize = if axis == "X" then Vector3.new(len, 0.25, t + 0.2) else Vector3.new(t + 0.2, 0.25, len)
				local fPos = if axis == "X" then Vector3.new(mid, FLOOR_TOP + y, fixed) else Vector3.new(fixed, FLOOR_TOP + y, mid)
				makePart(wall, "WindowFrame", fSize, CFrame.new(fPos), C.Frame, Enum.Material.Metal)
			end
		end
		cursor = o.e
	end
	segment("Wall", cursor, a2, 0, WALL_H)
	return wall
end

-- Split a run into window panes with mullions (posts) between them.
local function windowRun(s: number, e: number, paneTarget: number?, sill: number?, top: number?)
	local openings = {}
	local mullion = 0.6
	local count = math.max(1, math.floor((e - s) / (paneTarget or 9) + 0.5))
	local pane = ((e - s) - mullion * (count - 1)) / count
	local cursor = s
	for _ = 1, count do
		table.insert(openings, { s = cursor, e = cursor + pane, bottom = sill or SILL_H, top = top or WINDOW_TOP, kind = "window" })
		cursor += pane + mullion
	end
	return openings
end

local function concat(...)
	local out = {}
	for _, list in { ... } do
		for _, v in list do
			table.insert(out, v)
		end
	end
	return out
end

--------------------------------------------------------------------------
-- Doors (functional, see ServerScriptService.Restaurant.DoorController)
--------------------------------------------------------------------------
-- Adds a frame and door leaves in an opening. leaves = 1 or 2.
-- swing = +1 / -1 picks which side the door opens to.
local function buildDoor(doorsFolder: Instance, frameParent: Instance, name: string, axis: string, fixed: number, s: number, e: number, height: number, t: number, leaves: number, swing: number, color: Color3, glassLeaf: boolean?)
	local frameT = t + 0.25
	local post = 0.35
	local function framePart(fName, along1, along2, y0, y1)
		local len, mid = along2 - along1, (along1 + along2) / 2
		local size = if axis == "X" then Vector3.new(len, y1 - y0, frameT) else Vector3.new(frameT, y1 - y0, len)
		local pos = if axis == "X"
			then Vector3.new(mid, FLOOR_TOP + (y0 + y1) / 2, fixed)
			else Vector3.new(fixed, FLOOR_TOP + (y0 + y1) / 2, mid)
		makePart(frameParent, fName, size, CFrame.new(pos), C.Frame, Enum.Material.Metal)
	end
	framePart(name .. "_FrameL", s, s + post, 0, height)
	framePart(name .. "_FrameR", e - post, e, 0, height)
	framePart(name .. "_FrameTop", s, e, height - post, height)

	local model = Instance.new("Model")
	model.Name = name
	local inner1, inner2 = s + post, e - post
	local leafW = (inner2 - inner1) / leaves - 0.06
	local leafH = height - post - 0.08
	local leafT = 0.3
	for i = 1, leaves do
		local leafStart = if i == 1 then inner1 + 0.03 else inner2 - 0.03 - leafW
		local mid = leafStart + leafW / 2
		local yMid = FLOOR_TOP + 0.04 + leafH / 2
		local size = if axis == "X" then Vector3.new(leafW, leafH, leafT) else Vector3.new(leafT, leafH, leafW)
		local pos = if axis == "X" then Vector3.new(mid, yMid, fixed) else Vector3.new(fixed, yMid, mid)
		local leaf = makePart(model, "Leaf" .. i, size, CFrame.new(pos), color, if glassLeaf then Enum.Material.Glass else Enum.Material.SmoothPlastic, {
			transparency = if glassLeaf then 0.45 else nil,
		})
		-- Hinge on the outer edge of each leaf.
		local hingeSign = if i == 1 then -1 else 1
		local hingeLocal = if axis == "X" then Vector3.new(hingeSign * leafW / 2, 0, 0) else Vector3.new(0, 0, hingeSign * leafW / 2)
		leaf:SetAttribute("HingeLocal", hingeLocal)
		leaf:SetAttribute("OpenAngle", 90 * swing * (if i == 1 then 1 else -1))

		-- Push bar / handle (welded so it follows the leaf).
		local handleOffset = -hingeSign * (leafW / 2 - 0.45)
		local hSize = if axis == "X" then Vector3.new(0.15, 1.2, leafT + 0.3) else Vector3.new(leafT + 0.3, 1.2, 0.15)
		local hPos = if axis == "X" then pos + Vector3.new(handleOffset, -0.6, 0) else pos + Vector3.new(0, -0.6, handleOffset)
		local handle = makePart(model, "Handle", hSize, CFrame.new(hPos), C.DarkMetal, Enum.Material.Metal, { collide = false, anchored = false })
		handle.Massless = true
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = leaf
		weld.Part1 = handle
		weld.Parent = handle

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "DoorPrompt"
		prompt.ActionText = "Open"
		prompt.ObjectText = name:gsub("_", " ")
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = leaf
	end
	model:SetAttribute("IsOpen", false)
	model:SetAttribute("Locked", false)
	CollectionService:AddTag(model, "RestaurantDoor")
	model.Parent = doorsFolder
	return model
end

--------------------------------------------------------------------------
-- Furniture & fixtures (local space, origin at floor level)
--------------------------------------------------------------------------
local Furniture = {}

function Furniture.chair(name: string)
	local m = newModel(name)
	m:add("Seat", Vector3.new(1.9, 0.35, 1.9), 0, 1.6, 0, C.SeatRed, Enum.Material.Fabric)
	m:add("Back", Vector3.new(1.9, 2, 0.3), 0, 2.75, 0.8, C.SeatRed, Enum.Material.Fabric)
	for _, p in { { -0.8, -0.8 }, { 0.8, -0.8 }, { -0.8, 0.8 }, { 0.8, 0.8 } } do
		m:add("Leg", Vector3.new(0.18, 1.45, 0.18), p[1], 0.72, p[2], C.DarkMetal, Enum.Material.Metal)
	end
	return m
end

function Furniture.roundTable(name: string, diameter: number)
	local m = newModel(name)
	m:add("Top", Vector3.new(0.2, diameter, diameter), 0, 2.6, 0, C.TableTop, Enum.Material.SmoothPlastic, { shape = Enum.PartType.Cylinder })
		.CFrame = CFrame.new(0, 2.6, 0) * CFrame.Angles(0, 0, math.rad(90))
	m:add("Pedestal", Vector3.new(0.4, 2.5, 0.4), 0, 1.25, 0, C.DarkMetal, Enum.Material.Metal)
	m:add("Foot", Vector3.new(1.6, 0.15, 1.6), 0, 0.08, 0, C.DarkMetal, Enum.Material.Metal)
	return m
end

function Furniture.squareTable(name: string, w: number, d: number)
	local m = newModel(name)
	m:add("Top", Vector3.new(w, 0.2, d), 0, 2.6, 0, C.TableTop, Enum.Material.SmoothPlastic)
	m:add("Pedestal", Vector3.new(0.4, 2.5, 0.4), 0, 1.25, 0, C.DarkMetal, Enum.Material.Metal)
	m:add("Foot", Vector3.new(1.4, 0.15, 1.4), 0, 0.08, 0, C.DarkMetal, Enum.Material.Metal)
	return m
end

-- Wall banquette: runs along local Z, back against local -X.
function Furniture.banquette(name: string, length: number)
	local m = newModel(name)
	m:add("Base", Vector3.new(3.2, 1.3, length), 0, 0.65, 0, C.SeatDark, Enum.Material.SmoothPlastic)
	m:add("Cushion", Vector3.new(2.8, 0.4, length), 0.2, 1.5, 0, C.SeatRed, Enum.Material.Fabric)
	m:add("Backrest", Vector3.new(0.6, 2.4, length), -1.3, 2.9, 0, C.SeatRed, Enum.Material.Fabric)
	return m
end

-- Low partition with planter top and posts (along local X).
function Furniture.divider(name: string, length: number)
	local m = newModel(name)
	m:add("Wall", Vector3.new(length, 2.6, 0.5), 0, 1.3, 0, C.Wood, Enum.Material.Wood)
	m:add("Cap", Vector3.new(length, 0.2, 0.8), 0, 2.7, 0, C.CounterTop, Enum.Material.SmoothPlastic)
	m:add("Greenery", Vector3.new(length - 0.4, 0.6, 0.5), 0, 3.1, 0, C.Plant, Enum.Material.Grass, { collide = false })
	for _, x in { -length / 2, length / 2 } do
		m:add("Post", Vector3.new(0.4, 4.2, 0.4), x, 2.1, 0, C.DarkMetal, Enum.Material.Metal)
	end
	return m
end

-- Counter block with top and kick plate. w along local X, d along local Z.
function Furniture.counter(name: string, w: number, d: number, h: number?, bodyColor: Color3?, topColor: Color3?)
	h = h or 3.6
	local m = newModel(name)
	m:add("Body", Vector3.new(w, h - 0.2, d), 0, (h - 0.2) / 2, 0, bodyColor or C.Counter, Enum.Material.SmoothPlastic)
	m:add("Top", Vector3.new(w + 0.2, 0.2, d + 0.2), 0, h - 0.1, 0, topColor or C.CounterTop, Enum.Material.Marble)
	return m
end

function Furniture.register(m, x, z, yaw)
	local cf = CFrame.new(x, 3.6, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
	m:addCF("RegisterBase", Vector3.new(1.2, 0.4, 1), cf * CFrame.new(0, 0.2, 0), C.DarkMetal, Enum.Material.Metal, { collide = false })
	m:addCF("RegisterScreen", Vector3.new(1.2, 0.9, 0.1), cf * CFrame.new(0, 0.85, 0.2) * CFrame.Angles(math.rad(-15), 0, 0), C.Screen, Enum.Material.Glass, { collide = false })
end

-- Stainless kitchen fixture: w along local X, d along local Z (front = -Z).
function Furniture.steel(name: string, w: number, d: number, h: number, kind: string?, count: number?)
	local m = newModel(name)
	m:add("Body", Vector3.new(w, h, d), 0, h / 2, 0, C.Metal, Enum.Material.Metal, { reflect = 0.05 })
	if kind == "stove" then
		for i = 0, 3 do
			local bx = -w / 2 + w / 8 + i * w / 4
			for _, bz in { -d / 4, d / 4 } do
				m:add("Burner", Vector3.new(0.12, 0.9, 0.9), bx, h + 0.06, bz, C.DarkMetal, Enum.Material.Metal, { shape = Enum.PartType.Cylinder, collide = false })
					.CFrame = CFrame.new(bx, h + 0.06, bz) * CFrame.Angles(0, 0, math.rad(90))
			end
		end
		m:add("OvenDoor", Vector3.new(w - 0.4, h - 1.2, 0.1), 0, (h - 1.2) / 2 + 0.3, -d / 2 - 0.05, C.DarkMetal, Enum.Material.Metal, { collide = false })
	elseif kind == "fryer" then
		for _, bx in { -w / 4, w / 4 } do
			m:add("Vat", Vector3.new(w / 2 - 0.4, 0.1, d - 0.6), bx, h + 0.05, 0, Color3.fromRGB(150, 110, 40), Enum.Material.Glass, { collide = false })
		end
	elseif kind == "grill" then
		m:add("Plate", Vector3.new(w - 0.3, 0.1, d - 0.3), 0, h + 0.05, 0, C.DarkMetal, Enum.Material.CorrodedMetal, { collide = false })
	elseif kind == "sink" then
		local n = count or math.max(1, math.floor(w / 2.2))
		for i = 1, n do
			local bx = -w / 2 + (i - 0.5) * w / n
			m:add("Basin", Vector3.new(w / n - 0.4, 0.12, d - 0.6), bx, h + 0.01, 0, C.DarkMetal, Enum.Material.Metal, { collide = false })
			m:add("Faucet", Vector3.new(0.15, 1, 0.15), bx, h + 0.5, d / 2 - 0.25, C.Metal, Enum.Material.Metal, { collide = false })
		end
	elseif kind == "fridge" then
		m:add("DoorLine", Vector3.new(0.06, h - 0.4, 0.06), 0, h / 2, -d / 2 - 0.03, C.DarkMetal, Enum.Material.Metal, { collide = false })
		for _, hx in { -0.35, 0.35 } do
			m:add("FridgeHandle", Vector3.new(0.1, 1.6, 0.15), hx, h * 0.6, -d / 2 - 0.1, C.DarkMetal, Enum.Material.Metal, { collide = false })
		end
	end
	return m
end

-- Wire storage shelving (w along local X, d along local Z).
function Furniture.shelf(name: string, w: number, d: number, h: number, tiers: number?)
	local m = newModel(name)
	tiers = tiers or 4
	for i = 0, tiers - 1 do
		local y = 0.4 + i * (h - 0.6) / (tiers - 1)
		m:add("Tier", Vector3.new(w, 0.12, d), 0, y, 0, C.Metal, Enum.Material.DiamondPlate)
		-- a few boxes on each tier (decor, no collision)
		for b = 1, math.max(1, math.floor(w / 2.2)) do
			if (b + i) % 3 ~= 0 and i < tiers - 1 then
				local bx = -w / 2 + (b - 0.5) * (w / math.max(1, math.floor(w / 2.2)))
				m:add("Box", Vector3.new(1.4, 0.9, d * 0.7), bx, y + 0.51, 0, Color3.fromRGB(190, 160, 110), Enum.Material.Cardboard, { collide = false })
			end
		end
	end
	for _, p in { { -w / 2, -d / 2 }, { w / 2, -d / 2 }, { -w / 2, d / 2 }, { w / 2, d / 2 } } do
		m:add("Post", Vector3.new(0.15, h, 0.15), p[1], h / 2, p[2], C.Metal, Enum.Material.Metal)
	end
	return m
end

--------------------------------------------------------------------------
-- LAYOUT (plan pixels)
--------------------------------------------------------------------------
-- Floors tile the whole footprint with no gaps or overlaps.
local FLOORS = {
	{ name = "DiningFloor", rect = { 53, 42, 271, 340 }, color = C.DiningFloor, material = Enum.Material.CeramicTiles },
	{ name = "CorridorFloor", rect = { 271, 298, 500, 340 }, color = C.DiningFloor, material = Enum.Material.CeramicTiles },
	{ name = "KitchenFloor_West", rect = { 271, 42, 396, 298 }, color = C.KitchenFloor, material = Enum.Material.Slate },
	{ name = "KitchenFloor_Middle", rect = { 396, 42, 428.5, 232 }, color = C.KitchenFloor, material = Enum.Material.Slate },
	{ name = "KitchenFloor_North", rect = { 428.5, 42, 500, 120 }, color = C.KitchenFloor, material = Enum.Material.Slate },
	{ name = "WalkInCoolerFloor", rect = { 428.5, 120, 500, 232 }, color = C.CoolerFloor, material = Enum.Material.DiamondPlate },
	{ name = "EmployeeOfficeFloor", rect = { 396, 232, 429, 298 }, color = C.OfficeFloor, material = Enum.Material.WoodPlanks },
	{ name = "RestroomFloor", rect = { 429, 232, 500, 298 }, color = C.RestroomFloor, material = Enum.Material.CeramicTiles },
}

-- Ceiling sections (same rectangles; lets you hide one room at a time).
local CEILINGS = FLOORS

--------------------------------------------------------------------------
-- Build steps
--------------------------------------------------------------------------
local function buildFloors(structure)
	local f = folder(nil, "Floors")
	for _, fl in FLOORS do
		local r = fl.rect
		pxBox(f, fl.name, r[1], r[2], r[3], r[4], FLOOR_TOP - FLOOR_T, FLOOR_TOP, fl.color, fl.material)
	end
	f.Parent = structure
end

local function buildExteriorWalls(structure, doors)
	local f = folder(nil, "ExteriorWalls")
	local style = { color = C.ExteriorWall, material = Enum.Material.Plaster, baseboard = true, trim = C.Trim }
	local half = EXT_T / 2

	-- North (plan top): dining = glass storefront, kitchen = solid.
	-- Phase 2: an opening at x -12.5..-8.5 holds the visual-only dining fire
	-- exit (built by StockroomBuilder).
	buildWall(f, "NorthWall", "X", BZ1 + half, BX1, BX2, EXT_T, concat(
		windowRun(X(60), -13.5, 9),
		{ { s = -12.5, e = -8.5, bottom = 0, top = DOOR_H, kind = "door" } },
		windowRun(-7.5, X(262), 9)
	), style)
	-- South (plan bottom): dining + corridor windows, kitchen solid.
	buildWall(f, "SouthWall", "X", BZ2 - half, BX1, BX2, EXT_T, concat(windowRun(X(60), X(262), 9), windowRun(X(272), X(330), 9)), style)

	-- West (plan left): main entrance (double doors) between window runs.
	local entS, entE = Z(176), Z(206)
	buildWall(f, "WestWall", "Z", BX1 + half, BZ1 + EXT_T, BZ2 - EXT_T, EXT_T, concat(
		windowRun(Z(52), Z(168), 9, 4.2),
		{ { s = entS, e = entE, bottom = 0, top = ENTRANCE_H, kind = "door" } },
		windowRun(Z(214), Z(332), 9, 4.2)
	), style)
	buildDoor(doors, f, "MainEntrance", "Z", BX1 + half, entS, entE, ENTRANCE_H, EXT_T, 2, -1, C.Glass, true)

	-- East (plan right). Phase 2: the stockroom annex is built against this
	-- wall, so the old back exit now opens into the stockroom, and a second
	-- door from the janitor closet makes kitchen -> closet -> stockroom ->
	-- corridor a loop.
	local backS, backE = Z(303), Z(326)
	local closetS, closetE = -34.4, -28.4
	buildWall(f, "EastWall", "Z", BX2 - half, BZ1 + EXT_T, BZ2 - EXT_T, EXT_T, {
		{ s = closetS, e = closetE, bottom = 0, top = DOOR_H, kind = "door" },
		{ s = backS, e = backE, bottom = 0, top = DOOR_H, kind = "door" },
	}, style)
	buildDoor(doors, f, "StockroomDoor", "Z", BX2 - half, backS, backE, DOOR_H, EXT_T, 1, 1, C.KitchenDoor)
	buildDoor(doors, f, "ClosetStockroomDoor", "Z", BX2 - half, closetS, closetE, DOOR_H, EXT_T, 1, 1, C.KitchenDoor)

	-- Exterior colour band along the top (decorative).
	for _, b in {
		{ BX1 - 0.05, BZ1 - 0.05, BX2 + 0.05, BZ1 + 0.3 },
		{ BX1 - 0.05, BZ2 - 0.3, BX2 + 0.05, BZ2 + 0.05 },
		{ BX1 - 0.05, BZ1 - 0.05, BX1 + 0.3, BZ2 + 0.05 },
	} do
		box(f, "ExteriorBand", b[1], b[2], b[3], b[4], FLOOR_TOP + WALL_H - 1.6, FLOOR_TOP + WALL_H + CEIL_T, C.ExteriorBand, Enum.Material.SmoothPlastic, { collide = false })
	end
	f.Parent = structure
end

local function buildInteriorWalls(structure, doors)
	local f = folder(nil, "InteriorWalls")
	local kitchen = { color = C.KitchenWall, material = Enum.Material.SmoothPlastic, baseboard = true }
	local cooler = { color = C.CoolerWall, material = Enum.Material.Metal, baseboard = false }
	local restroom = { color = C.RestroomWall, material = Enum.Material.SmoothPlastic, baseboard = true }

	-- Dry storage alcove (top-left of kitchen), open to the east.
	buildWall(f, "DryStorage_West", "Z", X(334), BZ1 + EXT_T, Z(119), INT_T, {}, kitchen)
	buildWall(f, "DryStorage_South", "X", Z(119), X(334) - INT_T / 2, X(363.5) + INT_T / 2, INT_T, {}, kitchen)

	-- Long wall between the cooking line and the washing area.
	buildWall(f, "CookingLine_Wall", "Z", X(363.5), Z(119) + INT_T / 2, Z(263), INT_T, {}, kitchen)

	-- Janitor / locker closet (top-right), doorway on its west side.
	buildWall(f, "Closet_West", "Z", X(474), BZ1 + EXT_T, Z(120), INT_T, {
		{ s = Z(100), e = Z(118), bottom = 0, top = DOOR_H, kind = "open" },
	}, kitchen)

	-- Walk-in cooler + freezer (insulated walls, two doors).
	local coolerDoorS, coolerDoorE = X(451), X(470)
	buildWall(f, "Cooler_North", "X", Z(120), X(428.5) - COOLER_T / 2, BX2 - EXT_T, COOLER_T, {
		{ s = coolerDoorS, e = coolerDoorE, bottom = 0, top = DOOR_H, kind = "door" },
	}, cooler)
	buildDoor(doors, f, "WalkInCooler", "X", Z(120), coolerDoorS, coolerDoorE, DOOR_H, COOLER_T, 1, 1, C.Metal)

	buildWall(f, "Cooler_West", "Z", X(428.5), Z(120) + COOLER_T / 2, Z(232) - INT_T / 2, COOLER_T, {}, cooler)
	buildWall(f, "Cooler_Divider", "X", Z(182), X(428.5) + COOLER_T / 2, BX2 - EXT_T, COOLER_T, {
		{ s = coolerDoorS, e = coolerDoorE, bottom = 0, top = DOOR_H, kind = "door" },
	}, cooler)
	buildDoor(doors, f, "Freezer", "X", Z(182), coolerDoorS, coolerDoorE, DOOR_H, COOLER_T, 1, 1, C.Metal)

	-- Wall above the office and restroom (south side of the cooler).
	local officeDoorS, officeDoorE = X(399), X(415)
	buildWall(f, "Office_Restroom_North", "X", Z(232), X(396) - INT_T / 2, BX2 - EXT_T, INT_T, {
		{ s = officeDoorS, e = officeDoorE, bottom = 0, top = DOOR_H, kind = "door" },
	}, kitchen)
	buildDoor(doors, f, "EmployeeOffice", "X", Z(232), officeDoorS, officeDoorE, DOOR_H, INT_T, 1, -1, C.Door)

	buildWall(f, "Office_West", "Z", X(396), Z(232) + INT_T / 2, Z(298) - INT_T / 2, INT_T, {}, kitchen)
	buildWall(f, "Restroom_West", "Z", X(429), Z(232) + INT_T / 2, Z(298) - INT_T / 2, INT_T, {}, restroom)

	-- Corridor wall: kitchen door + restroom door.
	local kS, kE = X(371), X(394)
	local rS, rE = X(438), X(458)
	buildWall(f, "Corridor_North", "X", Z(298), X(268), BX2 - EXT_T, INT_T, {
		{ s = kS, e = kE, bottom = 0, top = DOOR_H, kind = "door" },
		{ s = rS, e = rE, bottom = 0, top = DOOR_H, kind = "door" },
	}, kitchen)
	buildDoor(doors, f, "KitchenDoor", "X", Z(298), kS, kE, DOOR_H, INT_T, 1, -1, C.KitchenDoor)
	buildDoor(doors, f, "Restroom", "X", Z(298), rS, rE, DOOR_H, INT_T, 1, -1, C.Door)

	f.Parent = structure
end

local function buildColumns(structure)
	local f = folder(nil, "Columns")
	local s = 1.6
	local function column(name, wx, wz)
		box(f, name, wx - s / 2, wz - s / 2, wx + s / 2, wz + s / 2, FLOOR_TOP, FLOOR_TOP + WALL_H, C.Frame, Enum.Material.Concrete)
	end
	-- Building corners.
	-- Corner columns sit 0.05 proud of the wall faces so faces never z-fight.
	column("Corner_NW", BX1 + s / 2 - 0.05, BZ1 + s / 2 - 0.05)
	column("Corner_SW", BX1 + s / 2 - 0.05, BZ2 - s / 2 + 0.05)
	column("Corner_NE", BX2 - s / 2 + 0.05, BZ1 + s / 2 - 0.05)
	column("Corner_SE", BX2 - s / 2 + 0.05, BZ2 - s / 2 + 0.05)
	-- Columns at both ends of the service counter (plan: dark squares).
	column("Counter_North", X(266), BZ1 + EXT_T + s / 2)
	column("Counter_South", X(268), Z(298))
	-- Entrance pillars.
	column("Entrance_North", BX1 + EXT_T + s / 2, Z(172))
	column("Entrance_South", BX1 + EXT_T + s / 2, Z(210))
	f.Parent = structure
end

local function buildCeilings(structure)
	local f = folder(nil, "Ceilings")
	for _, cl in CEILINGS do
		local r = cl.rect
		local part = pxBox(f, cl.name:gsub("Floor", "Ceiling"), r[1], r[2], r[3], r[4], FLOOR_TOP + WALL_H, FLOOR_TOP + WALL_H + CEIL_T, C.Ceiling, Enum.Material.SmoothPlastic)
		part.CastShadow = true
	end
	f.Parent = structure

	-- Flat roof with parapet above the ceiling.
	local roof = folder(nil, "Roof")
	local top = FLOOR_TOP + WALL_H + CEIL_T
	box(roof, "RoofDeck", BX1, BZ1, BX2, BZ2, top, top + 0.4, C.Roof, Enum.Material.Asphalt)
	local p = 0.8
	for _, b in {
		{ BX1 - 0.3, BZ1 - 0.3, BX2 + 0.3, BZ1 + p },
		{ BX1 - 0.3, BZ2 - p, BX2 + 0.3, BZ2 + 0.3 },
		{ BX1 - 0.3, BZ1 + p, BX1 + p, BZ2 - p },
		{ BX2 - p, BZ1 + p, BX2 + 0.3, BZ2 - p },
	} do
		box(roof, "Parapet", b[1], b[2], b[3], b[4], top, top + 2.2, C.ExteriorWall, Enum.Material.Plaster)
	end
	-- Rooftop HVAC unit above the kitchen.
	box(roof, "HVAC", X(390), Z(120), X(440), Z(170), top + 0.4, top + 4, C.Metal, Enum.Material.Metal)
	roof.Parent = structure
end

local function buildWindowsFolder(structure)
	-- Windows are built with their walls (glass + frames live in the wall folders);
	-- this folder collects them so they can be found / restyled in one place.
	local f = folder(structure, "Windows")
	for _, wallFolder in structure.ExteriorWalls:GetChildren() do
		if wallFolder:IsA("Folder") then
			local any = false
			for _, child in wallFolder:GetChildren() do
				if child.Name == "Glass" or child.Name == "WindowFrame" then
					any = true
				end
			end
			if any then
				local wf = folder(f, wallFolder.Name .. "_Windows")
				for _, child in wallFolder:GetChildren() do
					if child.Name == "Glass" or child.Name == "WindowFrame" then
						child.Parent = wf
					end
				end
			end
		end
	end
end

local function buildCustomerArea(root)
	local area = folder(nil, "CustomerArea")
	local tables = folder(area, "DiningTables")
	local chairs = folder(area, "Chairs")
	local booths = folder(area, "BoothSeating")
	local cashier = folder(area, "CashierCounter")
	local service = folder(area, "ServiceCounter")
	local dividers = folder(area, "Dividers")

	-- Wall banquettes with tables (left wall, above and below the entrance).
	local wallInner = BX1 + EXT_T
	for _, run in { { name = "North", z1 = Z(50), z2 = Z(157) }, { name = "South", z1 = Z(224), z2 = Z(332) } } do
		local len = run.z2 - run.z1
		Furniture.banquette("Banquette_" .. run.name, len):place(booths, CFrame.new(wallInner + 1.6, FLOOR_TOP, (run.z1 + run.z2) / 2))
		local n = 6
		for i = 1, n do
			local z = run.z1 + (i - 0.5) * len / n
			Furniture.squareTable("BoothTable_" .. run.name .. i, 2.4, 2.6):place(tables, CFrame.new(wallInner + 4.6, FLOOR_TOP, z))
			Furniture.chair("BoothChair_" .. run.name .. i):place(chairs, CFrame.new(wallInner + 7.2, FLOOR_TOP, z) * CFrame.Angles(0, math.rad(90), 0))
		end
	end

	-- Two-seat round tables (top centre), chairs left/right.
	local function tableWithChairs(name, px, py, chairAxis)
		Furniture.roundTable(name, 3):place(tables, at(px, py))
		for i, side in { -1, 1 } do
			local cf
			if chairAxis == "X" then
				cf = at(px, py) * CFrame.new(side * 2.7, 0, 0) * CFrame.Angles(0, math.rad(side * 90), 0)
			else
				cf = at(px, py) * CFrame.new(0, 0, side * 2.7) * CFrame.Angles(0, if side > 0 then 0 else math.rad(180), 0)
			end
			Furniture.chair(name .. "_Chair" .. i):place(chairs, cf)
		end
	end
	tableWithChairs("Table_TopA", 216, 84, "X")
	tableWithChairs("Table_TopB", 216, 105, "X")
	-- Three round tables (lower centre), chairs above/below.
	tableWithChairs("Table_MidA", 176, 250, "Z")
	tableWithChairs("Table_MidB", 196, 250, "Z")
	tableWithChairs("Table_MidC", 229, 250, "Z")
	-- Two tables near the south windows, chairs left/right.
	tableWithChairs("Table_BottomA", 126, 322, "X")
	tableWithChairs("Table_BottomB", 178, 322, "X")

	-- Low planter dividers (plan: thin lines with posts).
	local function dividerPx(name, px1, py1, px2, py2)
		local x1, z1, x2, z2 = X(px1), Z(py1), X(px2), Z(py2)
		local len = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2)
		local yaw = if math.abs(z2 - z1) > math.abs(x2 - x1) then 90 else 0
		Furniture.divider(name, len):place(dividers, CFrame.new((x1 + x2) / 2, FLOOR_TOP, (z1 + z2) / 2) * CFrame.Angles(0, math.rad(yaw), 0))
	end
	dividerPx("Divider_TopH", 165, 117, 243, 117)
	dividerPx("Divider_TopV", 243, 72, 243, 115)
	dividerPx("Divider_MidH", 165, 228, 243, 228)
	dividerPx("Divider_MidV", 243, 230, 243, 270)
	dividerPx("Divider_Bottom", 205, 296, 258, 296)

	-- Drink / condiment station (grey square near the north windows).
	local drink = Furniture.counter("DrinkStation", X(153) - X(117), Z(80) - Z(50), 3.4)
	for i = -1, 1 do
		drink:add("Dispenser", Vector3.new(1.6, 2.2, 1.4), i * 2.4, 4.5, 0, C.DarkMetal, Enum.Material.Metal, { collide = false })
	end
	drink:place(service, at(135, 65))

	-- Self-order kiosk island (rectangle left of the cashier).
	local kiosk = Furniture.counter("OrderingKiosk", X(154) - X(126), Z(203) - Z(142), 3.6)
	for _, z in { -5, 0, 5 } do
		kiosk:add("KioskScreen", Vector3.new(0.2, 2.4, 1.8), -3.2, 5, z, C.Screen, Enum.Material.Glass, { collide = false })
	end
	kiosk:place(service, at(140, 172.5))

	-- U-shaped cashier counter (opening faces west, rounded east side).
	local cx, cz = X(209.5), Z(172.5)
	local outerW = X(242) - X(177) -- 17.5
	local outerD = Z(203) - Z(142) -- 16.4
	local arm = 2.4
	local cash = newModel("CashierCounter")
	local function slab(name, w, d, x, z, yaw)
		local cf = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
		cash:addCF(name .. "_Body", Vector3.new(w, 3.4, d), cf * CFrame.new(0, 1.7, 0), C.Counter, Enum.Material.SmoothPlastic)
		cash:addCF(name .. "_Top", Vector3.new(w + 0.2, 0.2, d + 0.2), cf * CFrame.new(0, 3.5, 0), C.CounterTop, Enum.Material.Marble)
	end
	local armLen = outerW - 3.2
	slab("NorthArm", armLen, arm, -outerW / 2 + armLen / 2, -outerD / 2 + arm / 2)
	slab("SouthArm", armLen, arm, -outerW / 2 + armLen / 2, outerD / 2 - arm / 2)
	slab("EastSide", arm, outerD - 2 * arm - 1.6, outerW / 2 - arm / 2, 0)
	-- Rounded corners (angled pieces).
	slab("NE_Corner", 3.6, arm, outerW / 2 - 2.0, -outerD / 2 + 2.0, -45)
	slab("SE_Corner", 3.6, arm, outerW / 2 - 2.0, outerD / 2 - 2.0, 45)
	Furniture.register(cash, -2, -outerD / 2 + arm / 2, 180)
	Furniture.register(cash, 2, -outerD / 2 + arm / 2, 180)
	Furniture.register(cash, -2, outerD / 2 - arm / 2, 0)
	Furniture.register(cash, 2, outerD / 2 - arm / 2, 0)
	-- Back equipment inside the U (plan: light-blue block).
	cash:add("BackCounter", Vector3.new(3, 4.2, 6.4), outerW / 2 - arm - 2, 2.1, 0, C.Metal, Enum.Material.Metal)
	cash:add("MenuScreen", Vector3.new(0.2, 2.2, 5.6), outerW / 2 - arm - 3.55, 5.6, 0, C.Screen, Enum.Material.Glass, { collide = false })
	cash:place(cashier, CFrame.new(cx, FLOOR_TOP, cz))

	-- Long service counter between dining and kitchen (with display cases).
	local svc = newModel("ServiceLine")
	local sx1, sx2 = X(271), X(297)
	-- Phase 2: the counter stops 5 studs short of the north wall, leaving a
	-- staff gap from the dining room into the kitchen (second route).
	local sz1, sz2 = BZ1 + EXT_T + 5, Z(297)
	local sw, sd = sx2 - sx1, sz2 - sz1
	svc:add("Body", Vector3.new(sw, 3.4, sd), 0, 1.7, 0, C.Counter, Enum.Material.SmoothPlastic)
	svc:add("Top", Vector3.new(sw + 0.2, 0.2, sd), 0, 3.5, 0, C.CounterTop, Enum.Material.Marble)
	for _, run in { { Z(70), Z(153) }, { Z(192), Z(273) } } do
		local len = run[2] - run[1]
		local zc = (run[1] + run[2]) / 2 - (sz1 + sz2) / 2
		svc:add("DisplayCase", Vector3.new(sw - 1.2, 1.6, len), 0, 4.4, zc, C.Glass, Enum.Material.Glass, { transparency = 0.5 })
		svc:add("DisplayBase", Vector3.new(sw - 1.2, 0.2, len), 0, 3.7, zc, C.DarkMetal, Enum.Material.Metal)
	end
	Furniture.register(svc, -0.5, Z(172) - (sz1 + sz2) / 2, -90)
	svc:place(service, CFrame.new((sx1 + sx2) / 2, FLOOR_TOP, (sz1 + sz2) / 2))

	area.Parent = root
end

local function buildKitchen(root)
	local kitchen = folder(nil, "Kitchen")
	local prep = folder(kitchen, "PreparationStations")
	local cook = folder(kitchen, "CookingStations")
	local wash = folder(kitchen, "WashingArea")
	local storage = folder(kitchen, "Storage")

	local function pxSize(px1, py1, px2, py2)
		return X(px2) - X(px1), Z(py2) - Z(py1), at((px1 + px2) / 2, (py1 + py2) / 2)
	end

	-- North wall prep counters + shelving.
	do
		local w, d, cf = pxSize(358, 48, 420, 62)
		Furniture.steel("PrepCounter_North", w, d, 3.4):place(prep, cf)
		w, d, cf = pxSize(421, 48, 473, 62)
		Furniture.shelf("Shelves_North", w, d, 7, 5):place(storage, cf)
	end
	-- Centre prep table.
	do
		local w, d, cf = pxSize(396, 83, 430, 105)
		Furniture.steel("PrepTable_Centre", w, d, 3.4):place(prep, cf)
	end
	-- Prep counter by the cooler.
	do
		local w, d, cf = pxSize(414, 124, 427, 178)
		Furniture.steel("PrepCounter_East", w, d, 3.4):place(prep, cf)
	end

	-- Cooking line along the west face of the long wall (front faces west).
	do
		local d, w, _ = pxSize(340, 124, 361, 157)
		Furniture.steel("ReachInFridge", w, d, 7, "fridge"):place(storage, at(350.5, 140.5, 90))
		d, w = pxSize(334, 162, 361, 184)
		Furniture.steel("Fryers", w, d, 3.6, "fryer"):place(cook, at(347.5, 173, 90))
		d, w = pxSize(334, 185, 361, 207)
		Furniture.steel("Griddle", w, d, 3.6, "grill"):place(cook, at(347.5, 196, 90))
		d, w = pxSize(340, 209, 361, 253)
		Furniture.steel("RangeOven", w, d, 3.6, "stove"):place(cook, at(350.5, 231, 90))
		-- Exhaust hood over the line.
		local hood = newModel("ExhaustHood")
		hood:add("Hood", Vector3.new(X(361) - X(326), 2.4, Z(253) - Z(160)), 0, 11.4, 0, C.Metal, Enum.Material.Metal, { collide = false })
		hood:place(cook, at(343.5, 206.5))
	end
	-- Heat / holding station (middle). Stops short of y 232 so the
	-- office door (x 399-415 on that wall) keeps a clear approach.
	do
		local w, d, cf = pxSize(408, 183, 427, 212)
		Furniture.steel("HoldingStation", w, d, 3.6, "fryer"):place(cook, cf)
	end

	-- Washing area: 3-compartment sink + dish table on the east face of the wall.
	do
		local d, w = pxSize(364.5, 132, 385, 197)
		Furniture.steel("ThreeCompartmentSink", w, d, 3.4, "sink", 3):place(wash, at(374.75, 164.5, -90))
		d, w = pxSize(364.5, 199, 383, 240)
		Furniture.steel("DishTable", w, d, 3.4):place(wash, at(373.75, 219.5, -90))
		Furniture.steel("HandSink", 2, 1.8, 3.2, "sink", 1):place(wash, at(371, 123, 180))
	end

	-- Dry storage alcove (top-left): fridge + shelves.
	do
		local w, d, cf = pxSize(336, 48, 355, 62)
		Furniture.steel("StorageFridge", w, d, 7, "fridge"):place(storage, cf * CFrame.Angles(0, math.rad(180), 0))
		local d2, w2 = pxSize(335, 72, 344, 116)
		Furniture.shelf("DryStorageShelf", w2, d2, 7, 5):place(storage, at(339.5, 94, 90))
	end

	-- Walk-in cooler / freezer shelving.
	do
		for _, s in {
			{ "CoolerShelf_West", 431, 124, 440, 179 },
			{ "CoolerShelf_East", 485, 124, 494, 179 },
			{ "FreezerShelf_West", 431, 186, 440, 229 },
			{ "FreezerShelf_East", 485, 186, 494, 229 },
		} do
			local d, w = pxSize(s[2], s[3], s[4], s[5])
			Furniture.shelf(s[1], w, d, 7, 5):place(storage, at((s[2] + s[4]) / 2, (s[3] + s[5]) / 2, 90))
		end
	end

	kitchen.Parent = root
end

local function buildEmployeeArea(root)
	local area = folder(nil, "EmployeeArea")
	-- Office (bottom middle): desk, chair, lockers.
	local office = newModel("EmployeeOffice")
	local ox, oz = X(412.5), Z(265)
	local deskLen = Z(280) - Z(246)
	office:add("Desk", Vector3.new(2.6, 0.25, deskLen), X(424.5) - ox, 2.6, Z(263) - oz, C.Wood, Enum.Material.Wood)
	office:add("DeskBody", Vector3.new(2.4, 2.5, deskLen), X(424.5) - ox, 1.25, Z(263) - oz, C.Wood, Enum.Material.Wood)
	office:add("Monitor", Vector3.new(0.15, 1.2, 1.8), X(426.5) - ox, 3.4, Z(263) - oz, C.Screen, Enum.Material.Glass, { collide = false })
	office:add("Lockers", Vector3.new(X(423) - X(398), 6.5, 1.6), X(410.5) - ox, 3.25, Z(294) - oz, C.Metal, Enum.Material.Metal)
	office:place(area, CFrame.new(ox, FLOOR_TOP, oz))
	Furniture.chair("OfficeChair"):place(area, at(414, 263, -90))

	-- Janitor / locker closet (top-right): mop sink + shelf.
	Furniture.steel("MopSink", 3, 2.4, 1.6, "sink", 1):place(area, at(485, 56, 180))
	-- Phase 2: shorter shelf, moved south to clear the stockroom door.
	local d, w = X(494) - X(485), Z(116) - Z(94)
	Furniture.shelf("ClosetShelf", w, d, 7, 4):place(area, at(489.5, 105, 90))

	area.Parent = root
end

local function buildRestrooms(root)
	local area = folder(nil, "Restrooms")
	local toilet = newModel("Toilet")
	toilet:add("Bowl", Vector3.new(1.6, 1.4, 2.2), 0, 0.7, -0.2, C.Porcelain, Enum.Material.SmoothPlastic, { reflect = 0.08 })
	toilet:add("Tank", Vector3.new(1.8, 1.6, 0.8), 0, 1.8, 1.2, C.Porcelain, Enum.Material.SmoothPlastic, { reflect = 0.08 })
	toilet:add("Seat", Vector3.new(1.6, 0.15, 2), 0, 1.45, -0.2, C.Porcelain, Enum.Material.SmoothPlastic, { reflect = 0.08 })
	toilet:place(area, at(487, 249, 90))

	local sink = newModel("RestroomSink")
	sink:add("Basin", Vector3.new(2.2, 0.8, 1.8), 0, 2.8, 0, C.Porcelain, Enum.Material.SmoothPlastic, { reflect = 0.08 })
	sink:add("Bracket", Vector3.new(0.3, 2.4, 0.3), 0, 1.2, 0.5, C.Metal, Enum.Material.Metal)
	sink:add("Faucet", Vector3.new(0.15, 0.7, 0.15), 0, 3.5, 0.65, C.Metal, Enum.Material.Metal, { collide = false })
	sink:add("Mirror", Vector3.new(2.2, 2.6, 0.1), 0, 5.6, 0.95, C.Glass, Enum.Material.Glass, { collide = false, reflect = 0.4 })
	sink:place(area, at(491, 280, 90))

	-- Accessible grab bars (decorative).
	local bars = newModel("GrabBars")
	bars:add("Bar", Vector3.new(0.15, 0.15, 3.2), 0, 3.6, 0, C.Metal, Enum.Material.Metal, { collide = false })
	bars:place(area, CFrame.new(BX2 - EXT_T - 0.2, FLOOR_TOP, Z(249)))

	area.Parent = root
end

local function buildLighting(root)
	local f = folder(nil, "Lighting")
	local ceilingY = FLOOR_TOP + WALL_H

	local function panel(name, wx, wz, w, d, brightness, range, color)
		local p = makePart(f, name, Vector3.new(w, 0.2, d), CFrame.new(wx, ceilingY - 0.1, wz), Color3.fromRGB(250, 250, 245), Enum.Material.Neon, { collide = false, shadow = false })
		local light = Instance.new("SurfaceLight")
		light.Face = Enum.NormalId.Bottom
		light.Brightness = brightness
		light.Range = range
		light.Angle = 120
		light.Color = color or Color3.fromRGB(255, 244, 225)
		light.Shadows = true
		light.Parent = p
		return p
	end

	-- Dining: 4 x 3 grid of warm panels.
	for ix = 0, 3 do
		for iz = 0, 2 do
			local wx = X(80) + ix * (X(250) - X(80)) / 3
			local wz = Z(75) + iz * (Z(300) - Z(75)) / 2
			panel(string.format("DiningLight_%d_%d", ix, iz), wx, wz, 3, 3, 1.4, 22)
		end
	end
	-- Corridor.
	for i, px in { 300, 360, 420, 480 } do
		panel("CorridorLight_" .. i, X(px), Z(318), 3, 2, 1, 16)
	end
	-- Kitchen: long cool-white fluorescent strips.
	local cool = Color3.fromRGB(235, 245, 255)
	for i, pos in { { 315, 80 }, { 315, 170 }, { 315, 250 }, { 395, 80 }, { 395, 150 }, { 395, 220 }, { 450, 70 } } do
		panel("KitchenLight_" .. i, X(pos[1]), Z(pos[2]), 1.2, 7, 1.5, 20, cool)
	end
	panel("DryStorageLight", X(348), Z(84), 1, 4, 1, 14, cool)
	panel("CoolerLight", X(462), Z(150), 1, 4, 1, 14, cool)
	panel("FreezerLight", X(462), Z(207), 1, 4, 1, 14, Color3.fromRGB(220, 235, 255))
	panel("ClosetLight", X(486), Z(84), 1, 3, 0.8, 12, cool)
	panel("OfficeLight", X(412), Z(265), 2, 2, 1, 14)
	panel("RestroomLight", X(462), Z(265), 2, 2, 1.1, 16, cool)

	f.Parent = root
end

local function buildExterior(root)
	local f = folder(nil, "Exterior")
	-- Sidewalk at floor height in front of the entrance, with ramps down to the ground.
	box(f, "FrontSidewalk", BX1 - 10, Z(150), BX1, Z(232), 0, FLOOR_TOP, C.Concrete, Enum.Material.Concrete)
	local ramp = Instance.new("WedgePart")
	ramp.Name = "FrontRamp"
	ramp.Anchored = true
	ramp.Size = Vector3.new(Z(232) - Z(150), FLOOR_TOP, 4)
	ramp.CFrame = CFrame.new(BX1 - 12, FLOOR_TOP / 2, (Z(150) + Z(232)) / 2) * CFrame.Angles(0, math.rad(90), 0)
	ramp.Color = C.Concrete
	ramp.Material = Enum.Material.Concrete
	ramp.Parent = f
	-- (Phase 2: the back landing is gone; the stockroom annex stands there.)
	f.Parent = root
end

local function placeSpawn()
	local spawn = Workspace:FindFirstChildOfClass("SpawnLocation")
	if not spawn then
		spawn = Instance.new("SpawnLocation")
		spawn.Name = "SpawnLocation"
		spawn.Parent = Workspace
	end
	spawn.Anchored = true
	spawn.Size = Vector3.new(6, 1, 6)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then
		decal:Destroy()
	end
	-- On the front sidewalk, facing the entrance (+X).
	spawn.CFrame = CFrame.lookAt(Vector3.new(BX1 - 6, FLOOR_TOP - 0.5 + 0.01, 0), Vector3.new(BX1, FLOOR_TOP - 0.5 + 0.01, 0))
end

--------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------
function Builder.Build()
	local old = Workspace:FindFirstChild("Restaurant")
	if old then
		old:Destroy()
	end

	local root = folder(nil, "Restaurant")
	root:SetAttribute("ScaleStudsPerPlanPixel", SCALE)
	root:SetAttribute("WallHeight", WALL_H)
	root.Parent = Workspace

	local structure = folder(root, "Structure")
	local doors = folder(nil, "Doors")

	-- Each step builds unparented, then parents once (keeps Studio responsive).
	buildFloors(structure)
	task.wait()
	buildExteriorWalls(structure, doors)
	task.wait()
	buildInteriorWalls(structure, doors)
	task.wait()
	buildColumns(structure)
	buildCeilings(structure)
	task.wait()
	buildWindowsFolder(structure)
	doors.Parent = structure
	task.wait()
	buildCustomerArea(root)
	task.wait()
	buildKitchen(root)
	task.wait()
	buildEmployeeArea(root)
	buildRestrooms(root)
	buildLighting(root)
	buildExterior(root)
	placeSpawn()

	-- Phase 1 and 2 builders put their stations and the stockroom back.
	local ServerStorage = game:GetService("ServerStorage")
	for _, name in { "FoodStationBuilder", "StockroomBuilder" } do
		local m = ServerStorage:FindFirstChild(name)
		if m then
			require(m).Build()
		end
	end

	local count = 0
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			count += 1
		end
	end
	return string.format("Restaurant built: %d parts, %.0f x %.0f studs", count, BX2 - BX1, BZ2 - BZ1)
end

-- Hide / show ceilings and roof (for building and testing).
function Builder.SetCeilingVisible(visible: boolean)
	local root = Workspace:FindFirstChild("Restaurant")
	if not root then
		return
	end
	local structure = root:FindFirstChild("Structure")
	for _, name in { "Ceilings", "Roof" } do
		local f = structure and structure:FindFirstChild(name)
		if f then
			for _, p in f:GetDescendants() do
				if p:IsA("BasePart") then
					p.Transparency = if visible then 0 else 1
					p.CastShadow = visible
				end
			end
		end
	end
	for _, p in root.Lighting:GetChildren() do
		if p:IsA("BasePart") then
			p.Transparency = if visible then 0 else 1
		end
	end
end

return Builder
