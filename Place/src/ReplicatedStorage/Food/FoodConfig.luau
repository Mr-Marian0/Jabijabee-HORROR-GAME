-- FoodConfig (ModuleScript)
-- Location: ReplicatedStorage > Food > FoodConfig
--
-- The single source of truth for the food system: items, the menu, station
-- rules, cooking times, carrying and throwing. Server (StationService,
-- ThrowService) and client (FoodClient) both read it, and both use
-- FoodConfig.Evaluate() so the prompt text a player sees always matches what
-- the server will actually allow.
--
-- Update 1.1 (NewMechanics1.1):
--   * no packaging, breading, trash or rice: food is served as cooked
--   * Burger = bun + cooked patty + cheese + sauce, built on one of 3 plates
--   * Grill (4 patty slots), Fryers A-D (4 baskets each, chicken or fries),
--     3 Cola Machines (1 drink each = the spec's 3 slots, no cup needed)
--   * carry up to 2 of the SAME item (MaxCarry), boxes 1
--   * everything can be thrown (hold Space to aim, release to throw),
--     cola and delivery boxes included; anything thrown can be picked up
--     again until it disappears
--
-- Tweak timings at runtime from the command bar, e.g.
--   require(game.ReplicatedStorage.Food.FoodConfig).Timing.GrillPatty = 4

local FoodConfig = {}

local InventoryConfig = require(script.Parent:WaitForChild("InventoryConfig"))

--------------------------------------------------------------------------
-- Timings (seconds). Horror-focused: short, no burning, no expiry.
--------------------------------------------------------------------------
FoodConfig.Timing = {
	GrillPatty = 8,
	FryChicken = 10,
	FryFries = 7,
	ColaFill = 3,
}

FoodConfig.PassCapacity = 6
FoodConfig.InteractCooldown = 0.25 -- seconds between interactions per player
FoodConfig.MaxCarry = 2 -- same item only; a delivery box is always 1

--------------------------------------------------------------------------
-- Throwing: hold Space to show the arc, release to throw. See ThrowService
-- (server) and FoodClient (arc preview). Both use FoodConfig.SolveThrow so
-- the arc a player sees is the path the item actually takes.
--------------------------------------------------------------------------
FoodConfig.Throw = {
	-- Power follows the aim: looking down gives a soft, short toss; looking
	-- level a medium throw; looking up a hard, long lob. The camera pitch is
	-- mapped from AimLow..AimHigh (degrees) onto MinSpeed..MaxSpeed.
	MinSpeed = 35, -- studs/s when aiming at AimLow or lower
	MaxSpeed = 100, -- studs/s when aiming at AimHigh or higher
	AimLow = -35, -- degrees (looking down)
	AimHigh = 40, -- degrees (looking up)
	ArcBias = 10, -- degrees added to the aim so every throw arcs a little
	MaxLaunch = 55, -- steepest launch angle, degrees
	Cooldown = 0.25, -- seconds between throws per player
	Lifetime = 5, -- a throw that lands nowhere useful disappears after this
	MaxActive = 16, -- thrown items in the world at once (oldest removed first)
	Elasticity = 0.8, -- bounciness off walls and floors (0..1)
	Friction = 0.3,
	MinSize = 0.9, -- the collision box is at least this big (no tunnelling)
	-- Throws start at the held item, bottom-right of the screen. The hand is
	-- placed from the eye (EyeHeight above the HumanoidRootPart, as in the
	-- player Configuration) along the camera's own axes. FoodClient draws the
	-- held item at exactly this spot, so the arc leaves from the food.
	EyeHeight = 2.6,
	HandRight = 1.3, -- studs to the right of the eye (out in the corner)
	HandDown = 1.0, -- studs below the eye
	HandForward = 1.6, -- studs in front of the eye
	StartAhead = 1.0, -- the throw (and arc) starts this far past the food, so the food never hides it
	InheritVelocity = 0.5, -- share of the player's own movement added
	BoxSpeedScale = 0.6, -- delivery boxes are heavy: slower, shorter throws
	BoxElasticity = 0.25, -- boxes barely bounce
	BoxSettleTime = 2.5, -- a thrown box comes to rest (anchors) after this
	PickupDistance = 6, -- E range for picking a thrown item back up
}

-- Where the held item sits for a camera (eye) CFrame: bottom right.
function FoodConfig.HandCFrame(eyeCF: CFrame): CFrame
	local cfg = FoodConfig.Throw
	return eyeCF * CFrame.new(cfg.HandRight, -cfg.HandDown, -cfg.HandForward)
end

-- Shared by server and client: where a throw starts and how fast it goes.
-- `look` is the camera direction, `exclude` the instances the start-point
-- check ignores (the thrower's character etc.).
function FoodConfig.SolveThrow(rootCF: CFrame, rootVel: Vector3, look: Vector3, itemId: string?, exclude: { Instance }): (Vector3, Vector3)
	local cfg = FoodConfig.Throw
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.1 then
		flat = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
	end
	flat = flat.Unit
	local pitch = math.deg(math.asin(math.clamp(look.Unit.Y, -1, 1)))
	local power = math.clamp((pitch - cfg.AimLow) / (cfg.AimHigh - cfg.AimLow), 0, 1)
	local speed = cfg.MinSpeed + (cfg.MaxSpeed - cfg.MinSpeed) * power
	if itemId == "DeliveryBox" then
		speed *= cfg.BoxSpeedScale
	end
	local angle = math.rad(math.clamp(pitch + cfg.ArcBias, -80, cfg.MaxLaunch))
	local dir = flat * math.cos(angle) + Vector3.new(0, math.sin(angle), 0)
	-- Start at the held item (bottom right of the view), pulled back toward
	-- the eye if a wall is right there.
	local eye = rootCF.Position + Vector3.new(0, cfg.EyeHeight, 0)
	local start = FoodConfig.HandCFrame(CFrame.lookAt(eye, eye + look.Unit)).Position + dir * cfg.StartAhead
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	local toHand = start - eye
	local hit = workspace:Raycast(eye, toHand.Unit * (toHand.Magnitude + 0.6), params)
	if hit then
		start = eye + toHand.Unit * math.max(0, hit.Distance - 0.8)
	end
	local vel = dir * speed + Vector3.new(rootVel.X, 0, rootVel.Z) * cfg.InheritVelocity
	return start, vel
end

--------------------------------------------------------------------------
-- Audio (placeholder Creator Store sounds; see Place/README.md).
-- Kept quiet on purpose so they never mask Jabijabi's footsteps.
--------------------------------------------------------------------------
FoodConfig.Audio = {
	GrillLoop = { Asset = "rbxassetid://9114542867", Volume = 0.25 },
	FryerLoop = { Asset = "rbxassetid://9114542880", Volume = 0.25 },
	PourLoop = { Asset = "rbxassetid://338816827", Volume = 0.3 },
	Ready = { Asset = "rbxassetid://9126073318", Volume = 0.35 },
	MaxDistance = 40, -- studs; emitters fade out beyond this
}

--------------------------------------------------------------------------
-- Prompts
--------------------------------------------------------------------------
FoodConfig.Prompt = {
	MaxActivationDistance = 5,
	RequiresLineOfSight = false,
}

--------------------------------------------------------------------------
-- Items
-- Category: "Ingredient" | "Intermediate" | "Prepared" | "Drink" | "Box"
-- Visual: list of parts stacked from the bottom (size, color, material, shape).
--------------------------------------------------------------------------
type VisualPart = { Size: Vector3, Color: Color3, Material: Enum.Material?, Shape: Enum.PartType?, Y: number? }
export type Item = {
	Id: string,
	DisplayName: string,
	Category: string,
	Visual: { VisualPart },
}

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end
local CYL = Enum.PartType.Cylinder

local Items: { [string]: Item } = {}
local function item(id: string, displayName: string, category: string, visual: { VisualPart })
	Items[id] = { Id = id, DisplayName = displayName, Category = category, Visual = visual }
end

-- Ingredients (from the supply bins)
item("BurgerBun", "Burger Bun", "Ingredient", {
	{ Size = Vector3.new(0.35, 1.3, 1.3), Color = rgb(214, 160, 90), Shape = CYL },
	{ Size = Vector3.new(0.35, 1.3, 1.3), Color = rgb(222, 170, 98), Shape = CYL, Y = 0.45 },
})
item("RawPatty", "Raw Beef Patty", "Ingredient", { { Size = Vector3.new(0.25, 1.2, 1.2), Color = rgb(196, 92, 96), Shape = CYL } })
item("CheeseSlice", "Cheese Slice", "Ingredient", { { Size = Vector3.new(1.1, 0.08, 1.1), Color = rgb(250, 196, 60) } })
item("BurgerSauce", "Burger Sauce", "Ingredient", { { Size = Vector3.new(0.45, 1, 0.45), Color = rgb(230, 120, 60) } })
item("RawChicken", "Raw Chicken", "Ingredient", { { Size = Vector3.new(1.1, 0.5, 0.8), Color = rgb(238, 196, 180) } })
item("FrozenFries", "Frozen Potato Strips", "Ingredient", { { Size = Vector3.new(1, 0.5, 0.7), Color = rgb(236, 228, 190) } })

-- Intermediate (cooked, not yet a menu item)
item("CookedPatty", "Cooked Patty", "Intermediate", { { Size = Vector3.new(0.25, 1.2, 1.2), Color = rgb(96, 56, 36), Shape = CYL } })

-- Finished food (what customers order; goes on the Order Pass or straight to a table)
item("JobiBurger", "Jobi Burger", "Prepared", {
	{ Size = Vector3.new(0.3, 1.3, 1.3), Color = rgb(214, 160, 90), Shape = CYL },
	{ Size = Vector3.new(0.25, 1.25, 1.25), Color = rgb(96, 56, 36), Shape = CYL, Y = 0.25 },
	{ Size = Vector3.new(1.15, 0.06, 1.15), Color = rgb(250, 196, 60), Y = 0.4 },
	{ Size = Vector3.new(0.08, 1.2, 1.2), Color = rgb(230, 120, 60), Shape = CYL, Y = 0.47 },
	{ Size = Vector3.new(0.4, 1.3, 1.3), Color = rgb(222, 170, 98), Shape = CYL, Y = 0.56 },
})
item("CrispyChicken", "Fried Chicken", "Prepared", { { Size = Vector3.new(1.2, 0.6, 0.9), Color = rgb(196, 124, 48), Material = Enum.Material.Sand } })
item("FrenchFries", "French Fries", "Prepared", { { Size = Vector3.new(1, 0.5, 0.7), Color = rgb(240, 196, 80), Material = Enum.Material.Sand } })
item("JobiCola", "Jobi Cola", "Drink", {
	{ Size = Vector3.new(0.6, 1.1, 0.6), Color = rgb(200, 40, 46) },
	{ Size = Vector3.new(0.65, 0.08, 0.65), Color = rgb(250, 250, 250), Y = 0.55 },
	{ Size = Vector3.new(0.06, 0.5, 0.06), Color = rgb(250, 250, 250), Y = 0.85 },
})

-- Phase 2: a delivery box in your hands. The real box model is carried; this
-- entry only makes "DeliveryBox" a known held item.
item("DeliveryBox", "Delivery Box", "Box", { { Size = Vector3.new(1.8, 1.2, 1.4), Color = rgb(176, 136, 90), Material = Enum.Material.Cardboard } })

FoodConfig.Items = Items

--------------------------------------------------------------------------
-- MENU: what customers order (CustomerConfig maps its products onto these).
--------------------------------------------------------------------------
FoodConfig.Menu = {
	JobiBurger = {
		DisplayName = "Jobi Burger",
		Ingredients = { "BurgerBun", "RawPatty", "CheeseSlice", "BurgerSauce" },
		Steps = { "Cook the patty on the Grill", "Stack bun, patty, cheese and sauce on a Burger Plate" },
	},
	CrispyChicken = {
		DisplayName = "Fried Chicken",
		Ingredients = { "RawChicken", "CookingOil" },
		Steps = { "Fry in any Fryer (A to D)" },
	},
	FrenchFries = {
		DisplayName = "French Fries",
		Ingredients = { "FrozenFries", "CookingOil" },
		Steps = { "Fry in any Fryer (A to D)" },
	},
	JobiCola = {
		DisplayName = "Jobi Cola",
		Ingredients = { "ColaSyrup" },
		Steps = { "Fill at any of the 3 Cola Machines" },
	},
}

--------------------------------------------------------------------------
-- Stations
-- Kind:
--   Supply   - gives one portion of Attribute "Item"
--   Cooker   - Slots slots, each: load -> cooking -> ready -> collect.
--              Catches thrown inputs.
--   Dispenser- Slots slots, fills with empty hands (no input item)
--   Assembly - one plate: collects ingredients until the recipe is complete.
--              Catches thrown ingredients.
--   Pass     - shelf for finished food waiting for an order
--------------------------------------------------------------------------
FoodConfig.Stations = {
	Supply = { Kind = "Supply" },
	Grill = {
		Kind = "Cooker",
		Label = "Grill",
		Slots = 4,
		Inputs = { RawPatty = { Output = "CookedPatty", Timing = "GrillPatty" } },
		Sound = "GrillLoop",
	},
	FryerBasket = {
		Kind = "Cooker",
		Label = "Fryer",
		Slots = 4,
		Inputs = {
			RawChicken = { Output = "CrispyChicken", Timing = "FryChicken" },
			FrozenFries = { Output = "FrenchFries", Timing = "FryFries" },
		},
		Sound = "FryerLoop",
	},
	Dispenser = {
		Kind = "Dispenser",
		Label = "Cola Machine",
		Slots = 1,
		Output = "JobiCola",
		Timing = "ColaFill",
		Sound = "PourLoop",
	},
	Assembly = {
		Kind = "Assembly",
		Label = "Burger Plate",
		Recipe = "JobiBurger",
		Ingredients = { "BurgerBun", "CookedPatty", "CheeseSlice", "BurgerSauce" },
	},
	Pass = {
		Kind = "Pass",
		Label = "Order Pass",
		Accepts = { Prepared = true, Drink = true },
	},
}

--------------------------------------------------------------------------
-- State colours (status light + billboard)
--------------------------------------------------------------------------
FoodConfig.StateColors = {
	Available = rgb(90, 200, 110),
	Loading = rgb(235, 200, 70),
	Cooking = rgb(240, 140, 40),
	Ready = rgb(80, 190, 255),
	Unavailable = rgb(215, 55, 50),
}

--------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------
function FoodConfig.GetItem(id: string?): Item?
	return if id then Items[id] else nil
end

function FoodConfig.Name(id: string?): string
	local it = id and Items[id]
	return if it then it.DisplayName else "nothing"
end

-- "2x Jobi Burger" / "Jobi Burger"
function FoodConfig.NameCount(id: string?, count: number?): string
	if (count or 1) > 1 then
		return count .. "x " .. FoodConfig.Name(id)
	end
	return FoodConfig.Name(id)
end

function FoodConfig.MaxStack(id: string?): number
	local it = id and Items[id]
	if it and it.Category == "Box" then
		return 1
	end
	return FoodConfig.MaxCarry
end

-- Everything can be thrown now (cola and delivery boxes included).
function FoodConfig.CanThrow(id: string?): boolean
	return id ~= nil and Items[id] ~= nil
end

-- Can someone holding (held, count) pick up one more `id`?
function FoodConfig.CanStack(held: string?, count: number?, id: string): boolean
	if not held then
		return true
	end
	return held == id and (count or 1) < FoodConfig.MaxStack(id)
end

function FoodConfig.SplitList(text: string?): { string }
	local out = {}
	if text and text ~= "" then
		for part in string.gmatch(text, "[^,]+") do
			table.insert(out, part)
		end
	end
	return out
end

--------------------------------------------------------------------------
-- Slots (Cooker / Dispenser). Replicated as one attribute "Slots":
--   "E;C:RawPatty:<start>:<duration>;R:CookedPatty;E"
--   E = empty, C = cooking (input, server start time, seconds), R = ready (output)
--------------------------------------------------------------------------
export type Slot = { State: string, Input: string?, Output: string?, Start: number?, Duration: number? }

function FoodConfig.DecodeSlots(text: string?, count: number): { Slot }
	local out = {}
	local parts = string.split(text or "", ";")
	for i = 1, count do
		local p = parts[i] or "E"
		local f = string.split(p, ":")
		if f[1] == "C" then
			out[i] = { State = "Cooking", Input = f[2], Output = f[3], Start = tonumber(f[4]), Duration = tonumber(f[5]) }
		elseif f[1] == "R" then
			out[i] = { State = "Ready", Output = f[2] }
		else
			out[i] = { State = "Empty" }
		end
	end
	return out
end

function FoodConfig.EncodeSlots(slots: { Slot }): string
	local parts = {}
	for i, s in slots do
		if s.State == "Cooking" then
			parts[i] = string.format("C:%s:%s:%.3f:%.3f", s.Input or "", s.Output or "", s.Start or 0, s.Duration or 0)
		elseif s.State == "Ready" then
			parts[i] = "R:" .. (s.Output or "")
		else
			parts[i] = "E"
		end
	end
	return table.concat(parts, ";")
end

-- Counts per state, and the first ready slot (matching `want` if given).
function FoodConfig.SlotSummary(slots: { Slot }, want: string?)
	local sum = { Empty = 0, Cooking = 0, Ready = 0, ReadyIndex = nil, ReadyOutput = nil, FreeIndex = nil }
	for i, s in slots do
		sum[s.State] += 1
		if s.State == "Ready" and not sum.ReadyIndex and (want == nil or s.Output == want) then
			sum.ReadyIndex = i
			sum.ReadyOutput = s.Output
		elseif s.State == "Empty" and not sum.FreeIndex then
			sum.FreeIndex = i
		end
	end
	return sum
end

-- Snapshot of a station's replicated attributes.
export type StationState = {
	Type: string,
	State: string,
	Item: string?, -- supply item
	Stock: number?,
	Contents: string?, -- assembly list / pass list
	Output: string?,
	Slots: { Slot }?,
	Enabled: boolean,
}

function FoodConfig.ReadStation(inst: Instance): StationState
	local stype = inst:GetAttribute("StationType") or ""
	local def = FoodConfig.Stations[stype]
	return {
		Type = stype,
		State = inst:GetAttribute("State") or "Available",
		Item = inst:GetAttribute("Item"),
		Stock = FoodConfig.GetStock(inst:GetAttribute("Item")) or inst:GetAttribute("Stock"),
		Contents = inst:GetAttribute("Contents"),
		Output = inst:GetAttribute("Output"),
		Slots = if def and def.Slots then FoodConfig.DecodeSlots(inst:GetAttribute("Slots"), def.Slots) else nil,
		Enabled = inst:GetAttribute("Enabled") ~= false,
	}
end

local function outOf(short: string): (nil, string, string)
	local n = InventoryConfig.Name(short)
	return nil, "Out of " .. n, "Out of " .. n .. ". Restock it from the stockroom."
end

-- Decides what interacting with a station does for someone holding `count`
-- of `held`. Returns: action (nil when not allowed), prompt text, reason.
-- Actions: Take, Load, Collect, Fill, AddIngredient, TakeAssembled,
--          PlaceOnPass, TakeFromPass, PutBack.
-- PutBack: finished food goes back where it came from, ready to collect
-- again (fryer / grill slot, cola machine, an empty burger plate).
function FoodConfig.CanPutBack(st: StationState, id: string?): boolean
	local def = FoodConfig.Stations[st.Type]
	if not id or not def or not st.Enabled then
		return false
	end
	if def.Kind == "Cooker" or def.Kind == "Dispenser" then
		local makes = def.Kind == "Dispenser" and def.Output == id
		if def.Kind == "Cooker" then
			for _, spec in def.Inputs do
				if spec.Output == id then
					makes = true
				end
			end
		end
		return makes and FoodConfig.SlotSummary(st.Slots or {}).FreeIndex ~= nil
	elseif def.Kind == "Assembly" then
		return def.Recipe == id and st.State ~= "Ready" and #FoodConfig.SplitList(st.Contents) == 0
	end
	return false
end

function FoodConfig.Evaluate(st: StationState, held: string?, count: number?): (string?, string, string?)
	local def = FoodConfig.Stations[st.Type]
	if not def then
		return nil, "", "Unknown station"
	end
	if not st.Enabled then
		return nil, "Unavailable", "This station is out of order."
	end
	count = count or (if held then 1 else 0)
	local kind = def.Kind
	local fullHands = "Your hands are full (" .. FoodConfig.NameCount(held, count) .. ")."

	if kind == "Supply" then
		local name = FoodConfig.Name(st.Item)
		if st.Stock ~= nil and st.Stock == 0 then
			return nil, "Empty", name .. " is out of stock. Restock it from the stockroom."
		end
		if not FoodConfig.CanStack(held, count, st.Item) then
			return nil, "Take " .. name, fullHands
		end
		return "Take", "Take " .. name, nil
	elseif kind == "Cooker" then
		local slots = st.Slots or {}
		-- Holding something it cooks: load it (one per press).
		if held and def.Inputs[held] then
			local sum = FoodConfig.SlotSummary(slots)
			if not sum.FreeIndex then
				return nil, def.Label .. " full", "Every slot on the " .. def.Label .. " is in use."
			end
			local short = FoodConfig.MissingSupply(st.Type)
			if short then
				return outOf(short)
			end
			return "Load", "Add " .. FoodConfig.Name(held), nil
		end
		-- Empty hands, or holding the same cooked food with room for one more.
		local sum = FoodConfig.SlotSummary(slots, held)
		if sum.ReadyIndex and FoodConfig.CanStack(held, count, sum.ReadyOutput) then
			return "Collect", "Take " .. FoodConfig.Name(sum.ReadyOutput), nil
		end
		if held then
			if FoodConfig.CanPutBack(st, held) then
				return "PutBack", "Put back " .. FoodConfig.Name(held), nil
			end
			if sum.ReadyIndex then
				return nil, "Hands full", fullHands
			end
			return nil, "Wrong item", FoodConfig.Name(held) .. " doesn't go in the " .. def.Label .. "."
		end
		local all = FoodConfig.SlotSummary(slots)
		if all.Ready > 0 then
			return nil, "Hands full", fullHands
		end
		if all.Cooking > 0 then
			return nil, "Cooking...", def.Label .. " is still cooking."
		end
		return nil, "Needs ingredient", "Bring " .. FoodConfig.DescribeInputs(def) .. " to the " .. def.Label .. "."
	elseif kind == "Dispenser" then
		local slots = st.Slots or {}
		local sum = FoodConfig.SlotSummary(slots)
		if sum.Ready > 0 and FoodConfig.CanStack(held, count, def.Output) then
			return "Collect", "Take " .. FoodConfig.Name(def.Output), nil
		end
		if held and FoodConfig.CanPutBack(st, held) then
			return "PutBack", "Put back " .. FoodConfig.Name(held), nil
		end
		if held and held ~= def.Output then
			return nil, "Fill " .. FoodConfig.Name(def.Output), fullHands
		end
		if not sum.FreeIndex then
			if sum.Ready > 0 then
				return nil, "Hands full", fullHands
			end
			return nil, "Filling...", "The " .. def.Label .. " is still filling."
		end
		local short = FoodConfig.MissingSupply(st.Type)
		if short then
			return outOf(short)
		end
		return "Fill", "Fill " .. FoodConfig.Name(def.Output), nil
	elseif kind == "Assembly" then
		if st.State == "Ready" then
			local out = FoodConfig.Name(st.Output)
			if not FoodConfig.CanStack(held, count, st.Output) then
				return nil, "Take " .. out, "Free your hands to take the " .. out .. "."
			end
			return "TakeAssembled", "Take " .. out, nil
		end
		local have = FoodConfig.SplitList(st.Contents)
		if not held then
			local missing = FoodConfig.MissingIngredients(def.Ingredients, have)
			return nil, "Build burger", "Still needed: " .. table.concat(missing, ", ") .. "."
		end
		if FoodConfig.CanPutBack(st, held) then
			return "PutBack", "Put back " .. FoodConfig.Name(held), nil
		end
		if not table.find(def.Ingredients, held) then
			if held == "RawPatty" then
				return nil, "Cook it first", "Cook the patty on the Grill first."
			end
			return nil, "Wrong item", FoodConfig.Name(held) .. " isn't part of a Jobi Burger."
		end
		if table.find(have, held) then
			return nil, "Already added", "This plate already has " .. FoodConfig.Name(held) .. "."
		end
		return "AddIngredient", "Add " .. FoodConfig.Name(held), nil
	elseif kind == "Pass" then
		local list = FoodConfig.SplitList(st.Contents)
		if held then
			local it = Items[held]
			if it and def.Accepts[it.Category] then
				if #list < FoodConfig.PassCapacity then
					return "PlaceOnPass", "Place " .. FoodConfig.Name(held), nil
				end
				if table.find(list, held) and count < FoodConfig.MaxStack(held) then
					return "TakeFromPass", "Take " .. FoodConfig.Name(held), nil
				end
				return nil, "Pass full", "The order pass is full."
			end
			return nil, "Finished food only", "Only finished food and drinks go on the pass."
		end
		if #list > 0 then
			return "TakeFromPass", "Take " .. FoodConfig.Name(list[#list]), nil
		end
		return nil, "Order Pass", "Put finished food here for orders."
	end
	return nil, "", "Unknown station"
end

-- Can a thrown `id` land in this station? (server double-checks)
function FoodConfig.CanCatch(st: StationState, id: string): boolean
	local def = FoodConfig.Stations[st.Type]
	if not def or not st.Enabled then
		return false
	end
	if FoodConfig.CanPutBack(st, id) then
		return true -- finished food thrown back onto its station
	end
	if def.Kind == "Cooker" then
		return def.Inputs[id] ~= nil and FoodConfig.SlotSummary(st.Slots or {}).FreeIndex ~= nil and FoodConfig.MissingSupply(st.Type) == nil
	elseif def.Kind == "Assembly" then
		local have = FoodConfig.SplitList(st.Contents)
		return st.State ~= "Ready" and table.find(def.Ingredients, id) ~= nil and not table.find(have, id)
	end
	return false
end

--------------------------------------------------------------------------
-- Phase 2 inventory. InventoryService (server) mirrors the stock counts onto
-- ReplicatedStorage.Food.Inventory as attributes; this reads them.
-- Returns nil when there is no inventory (stock is then unlimited).
--------------------------------------------------------------------------
function FoodConfig.GetStock(id: string?): number?
	if not id then
		return nil
	end
	local inv = script.Parent:FindFirstChild("Inventory")
	local n = inv and inv:GetAttribute(id)
	return if typeof(n) == "number" then n else nil
end

-- The supply a station uses up (oil, syrup), or nil.
function FoodConfig.SupplyUsed(stationType: string): string?
	local use = InventoryConfig.StationUses[stationType]
	return if use then use.Id else nil
end

-- The supply that has run out for this station, or nil if there's enough.
function FoodConfig.MissingSupply(stationType: string): string?
	local id = FoodConfig.SupplyUsed(stationType)
	local n = FoodConfig.GetStock(id)
	if id and n and n <= 0 then
		return id
	end
	return nil
end

function FoodConfig.DescribeInputs(def): string
	local names = {}
	for id in def.Inputs do
		table.insert(names, FoodConfig.Name(id))
	end
	table.sort(names)
	return table.concat(names, " or ")
end

function FoodConfig.MissingIngredients(required: { string }, have: { string }): { string }
	local missing = {}
	for _, id in required do
		if not table.find(have, id) then
			table.insert(missing, FoodConfig.Name(id))
		end
	end
	return missing
end

return FoodConfig
