-- FoodConfig (ModuleScript)
-- Location: ReplicatedStorage > Food > FoodConfig
--
-- The single source of truth for the Phase 1 food system: every item, the
-- five-item menu, station rules, cooking times, audio and prompt settings.
-- Server (StationService) and client (FoodClient) both read it, and both use
-- FoodConfig.Evaluate() so the prompt text a player sees always matches what
-- the server will actually allow.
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
	RiceCook = 12,
	ColaFill = 3,
	BreadingHold = 1, -- hold the prompt to coat the chicken
	PackagingHold = 0.8, -- hold the prompt to box an item
}

FoodConfig.RiceServingsPerBatch = 4
FoodConfig.PassCapacity = 6
FoodConfig.InteractCooldown = 0.25 -- seconds between interactions per player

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
-- Category: "Ingredient" | "Intermediate" | "Prepared" | "Drink" | "Packaged" | "Packaging"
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

-- Ingredients (from supply points)
item("BurgerBun", "Burger Bun", "Ingredient", {
	{ Size = Vector3.new(0.35, 1.3, 1.3), Color = rgb(214, 160, 90), Shape = CYL },
	{ Size = Vector3.new(0.35, 1.3, 1.3), Color = rgb(222, 170, 98), Shape = CYL, Y = 0.45 },
})
item("RawPatty", "Raw Beef Patty", "Ingredient", { { Size = Vector3.new(0.25, 1.2, 1.2), Color = rgb(196, 92, 96), Shape = CYL } })
item("CheeseSlice", "Cheese Slice", "Ingredient", { { Size = Vector3.new(1.1, 0.08, 1.1), Color = rgb(250, 196, 60) } })
item("Lettuce", "Lettuce", "Ingredient", { { Size = Vector3.new(0.15, 1.3, 1.3), Color = rgb(110, 190, 80), Shape = CYL, Material = Enum.Material.Grass } })
item("BurgerSauce", "Burger Sauce", "Ingredient", { { Size = Vector3.new(0.45, 1, 0.45), Color = rgb(230, 120, 60) } })
item("RawChicken", "Raw Chicken", "Ingredient", { { Size = Vector3.new(1.1, 0.5, 0.8), Color = rgb(238, 196, 180) } })
item("FrozenFries", "Frozen Potato Strips", "Ingredient", { { Size = Vector3.new(1, 0.5, 0.7), Color = rgb(236, 228, 190) } })
item("UncookedRice", "Rice Portion", "Ingredient", { { Size = Vector3.new(0.9, 0.6, 0.6), Color = rgb(240, 238, 228), Material = Enum.Material.Sand } })
item("EmptyCup", "Empty Cup", "Packaging", { { Size = Vector3.new(0.6, 1.1, 0.6), Color = rgb(200, 40, 46) } })

-- Intermediate (cooked or prepped, not yet a menu item)
item("CookedPatty", "Cooked Patty", "Intermediate", { { Size = Vector3.new(0.25, 1.2, 1.2), Color = rgb(96, 56, 36), Shape = CYL } })
item("BreadedChicken", "Breaded Chicken", "Intermediate", { { Size = Vector3.new(1.15, 0.55, 0.85), Color = rgb(226, 200, 150), Material = Enum.Material.Sand } })

-- Prepared menu food
item("JobiBurger", "Jobi Burger", "Prepared", {
	{ Size = Vector3.new(0.3, 1.3, 1.3), Color = rgb(214, 160, 90), Shape = CYL },
	{ Size = Vector3.new(0.25, 1.25, 1.25), Color = rgb(96, 56, 36), Shape = CYL, Y = 0.25 },
	{ Size = Vector3.new(1.15, 0.06, 1.15), Color = rgb(250, 196, 60), Y = 0.4 },
	{ Size = Vector3.new(0.1, 1.35, 1.35), Color = rgb(110, 190, 80), Shape = CYL, Y = 0.48 },
	{ Size = Vector3.new(0.4, 1.3, 1.3), Color = rgb(222, 170, 98), Shape = CYL, Y = 0.7 },
})
item("CrispyChicken", "Crispy Chicken", "Prepared", { { Size = Vector3.new(1.2, 0.6, 0.9), Color = rgb(196, 124, 48), Material = Enum.Material.Sand } })
item("FrenchFries", "French Fries", "Prepared", { { Size = Vector3.new(1, 0.5, 0.7), Color = rgb(240, 196, 80), Material = Enum.Material.Sand } })
item("SteamedRice", "Steamed Rice", "Prepared", {
	{ Size = Vector3.new(0.4, 1, 1), Color = rgb(245, 245, 245), Shape = CYL },
	{ Size = Vector3.new(0.6, 0.85, 0.85), Color = rgb(252, 252, 248), Shape = Enum.PartType.Ball, Y = 0.25 },
})
item("JobiCola", "Jobi Cola", "Drink", {
	{ Size = Vector3.new(0.6, 1.1, 0.6), Color = rgb(200, 40, 46) },
	{ Size = Vector3.new(0.65, 0.08, 0.65), Color = rgb(250, 250, 250), Y = 0.55 },
	{ Size = Vector3.new(0.06, 0.5, 0.06), Color = rgb(250, 250, 250), Y = 0.85 },
})

-- Packaged (ready to hand to a future customer order)
item("BoxedJobiBurger", "Jobi Burger (Boxed)", "Packaged", { { Size = Vector3.new(1.4, 0.9, 1.4), Color = rgb(206, 40, 44), Material = Enum.Material.Cardboard } })
item("BoxedCrispyChicken", "Crispy Chicken (Boxed)", "Packaged", { { Size = Vector3.new(1.5, 0.8, 1.1), Color = rgb(240, 186, 50), Material = Enum.Material.Cardboard } })
item("FriesCarton", "French Fries (Carton)", "Packaged", {
	{ Size = Vector3.new(0.8, 1, 0.5), Color = rgb(206, 40, 44), Material = Enum.Material.Cardboard },
	{ Size = Vector3.new(0.7, 0.3, 0.4), Color = rgb(240, 196, 80), Y = 0.55 },
})
item("RiceCup", "Steamed Rice (Cup)", "Packaged", { { Size = Vector3.new(0.7, 1.1, 1.1), Color = rgb(250, 250, 250), Shape = CYL } })

-- Phase 2: a delivery box in your hands. The real box model is carried; this
-- entry only makes "DeliveryBox" a known held item for the station rules.
item("DeliveryBox", "Delivery Box", "Box", { { Size = Vector3.new(1.8, 1.2, 1.4), Color = rgb(176, 136, 90), Material = Enum.Material.Cardboard } })

FoodConfig.Items = Items

--------------------------------------------------------------------------
-- MENU: exactly five items (Phase 1). The data future order tickets read.
--------------------------------------------------------------------------
FoodConfig.Menu = {
	JobiBurger = {
		DisplayName = "Jobi Burger",
		Ingredients = { "BurgerBun", "RawPatty", "CheeseSlice", "Lettuce", "BurgerSauce" },
		Steps = { "Cook RawPatty on the Grill", "Assemble at the Assembly Board", "Box at Packaging" },
		Station = "Assembly",
		Duration = "GrillPatty",
		Packaging = "BoxedJobiBurger",
	},
	CrispyChicken = {
		DisplayName = "Crispy Chicken",
		Ingredients = { "RawChicken", "Breading", "CookingOil" },
		Steps = { "Coat at the Breading Station", "Fry in a Fryer Basket", "Box at Packaging" },
		Station = "FryerBasket",
		Duration = "FryChicken",
		Packaging = "BoxedCrispyChicken",
	},
	SteamedRice = {
		DisplayName = "Steamed Rice",
		Ingredients = { "UncookedRice" }, -- water is part of the cooker step
		Steps = { "Load the Rice Cooker", "Collect a serving", "Cup it at Packaging" },
		Station = "RiceCooker",
		Duration = "RiceCook",
		Packaging = "RiceCup",
	},
	FrenchFries = {
		DisplayName = "French Fries",
		Ingredients = { "FrozenFries", "CookingOil" },
		Steps = { "Fry in a Fryer Basket", "Carton at Packaging" },
		Station = "FryerBasket",
		Duration = "FryFries",
		Packaging = "FriesCarton",
	},
	JobiCola = {
		DisplayName = "Jobi Cola",
		Ingredients = { "EmptyCup", "ColaSyrup" },
		Steps = { "Take a cup", "Fill at the Cola Dispenser" },
		Station = "Dispenser",
		Duration = "ColaFill",
		Packaging = nil, -- served in its cup
	},
}
-- A Crispy Chicken + Steamed Rice meal is a future order combo, not a menu item.
FoodConfig.Combos = {
	ChickenWithRice = { "CrispyChicken", "SteamedRice" },
}

--------------------------------------------------------------------------
-- Stations
-- Kind:
--   Supply   - gives one portion of Attribute "Item" (Stock: -1 = unlimited)
--   Cooker   - single slot: load -> cooking -> ready -> collect
--   Convert  - instantly turns the held item into another (hold the prompt)
--   Assembly - collects ingredients until a recipe is complete
--   Pass     - shelf for finished food waiting for an order
--   Trash    - throws the held item away
--------------------------------------------------------------------------
FoodConfig.Stations = {
	Supply = { Kind = "Supply" },
	Grill = {
		Kind = "Cooker",
		Label = "Grill",
		Inputs = { RawPatty = { Output = "CookedPatty", Timing = "GrillPatty" } },
		Sound = "GrillLoop",
	},
	FryerBasket = {
		Kind = "Cooker",
		Label = "Fryer Basket",
		Inputs = {
			BreadedChicken = { Output = "CrispyChicken", Timing = "FryChicken" },
			FrozenFries = { Output = "FrenchFries", Timing = "FryFries" },
		},
		Sound = "FryerLoop",
	},
	RiceCooker = {
		Kind = "Cooker",
		Label = "Rice Cooker",
		Inputs = { UncookedRice = { Output = "SteamedRice", Timing = "RiceCook" } },
		Servings = FoodConfig.RiceServingsPerBatch,
	},
	Dispenser = {
		Kind = "Cooker",
		Label = "Cola Dispenser",
		Inputs = { EmptyCup = { Output = "JobiCola", Timing = "ColaFill" } },
		Sound = "PourLoop",
	},
	Breading = {
		Kind = "Convert",
		Label = "Breading Station",
		Verb = "Coat",
		Hold = "BreadingHold",
		Map = { RawChicken = "BreadedChicken" },
	},
	Packaging = {
		Kind = "Convert",
		Label = "Packaging",
		Verb = "Package",
		Hold = "PackagingHold",
		Map = {
			JobiBurger = "BoxedJobiBurger",
			CrispyChicken = "BoxedCrispyChicken",
			FrenchFries = "FriesCarton",
			SteamedRice = "RiceCup",
		},
	},
	Assembly = {
		Kind = "Assembly",
		Label = "Assembly Board",
		Recipe = "JobiBurger",
		Ingredients = { "BurgerBun", "CookedPatty", "CheeseSlice", "Lettuce", "BurgerSauce" },
	},
	Pass = {
		Kind = "Pass",
		Label = "Order Pass",
		Accepts = { Packaged = true, Drink = true },
	},
	Trash = { Kind = "Trash", Label = "Trash" },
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

function FoodConfig.SplitList(text: string?): { string }
	local out = {}
	if text and text ~= "" then
		for part in string.gmatch(text, "[^,]+") do
			table.insert(out, part)
		end
	end
	return out
end

-- Snapshot of a station's replicated attributes.
export type StationState = {
	Type: string,
	State: string,
	Item: string?, -- supply item
	Stock: number?,
	Contents: string?, -- cooker input / assembly list / pass list
	Output: string?,
	Servings: number?,
	Enabled: boolean,
}

function FoodConfig.ReadStation(inst: Instance): StationState
	return {
		Type = inst:GetAttribute("StationType") or "",
		State = inst:GetAttribute("State") or "Available",
		Item = inst:GetAttribute("Item"),
		Stock = FoodConfig.GetStock(inst:GetAttribute("Item")) or inst:GetAttribute("Stock"),
		Contents = inst:GetAttribute("Contents"),
		Output = inst:GetAttribute("Output"),
		Servings = inst:GetAttribute("Servings"),
		Enabled = inst:GetAttribute("Enabled") ~= false,
	}
end

-- Decides what interacting with a station does for someone holding `held`.
-- Returns: action (string or nil when not allowed), prompt text, reason text.
-- Actions: Take, Load, Collect, Convert, AddIngredient, TakeAssembled,
--          PlaceOnPass, TakeFromPass, Discard.
function FoodConfig.Evaluate(st: StationState, held: string?): (string?, string, string?)
	local def = FoodConfig.Stations[st.Type]
	if not def then
		return nil, "", "Unknown station"
	end
	if not st.Enabled then
		return nil, "Unavailable", "This station is out of order."
	end
	local kind = def.Kind

	if kind == "Supply" then
		local name = FoodConfig.Name(st.Item)
		if st.Stock ~= nil and st.Stock == 0 then
			return nil, "Empty", name .. " is out of stock. Restock it from the stockroom."
		end
		if held then
			return nil, "Take " .. name, "Your hands are full (" .. FoodConfig.Name(held) .. ")."
		end
		return "Take", "Take " .. name, nil
	elseif kind == "Cooker" then
		if st.State == "Cooking" then
			return nil, "Cooking...", def.Label .. " is still cooking."
		elseif st.State == "Ready" then
			local out = FoodConfig.Name(st.Output)
			if held then
				return nil, "Collect " .. out, "Free your hands to collect the " .. out .. "."
			end
			return "Collect", "Collect " .. out, nil
		end
		if not held then
			return nil, "Needs ingredient", "Bring " .. FoodConfig.DescribeInputs(def) .. " to the " .. def.Label .. "."
		end
		if def.Inputs[held] then
			local short = FoodConfig.MissingSupply(st.Type, held)
			if short then
				return nil, "Out of " .. InventoryConfig.Name(short), "Out of " .. InventoryConfig.Name(short) .. ". Restock it from the stockroom."
			end
			return "Load", "Add " .. FoodConfig.Name(held), nil
		end
		return nil, "Wrong item", FoodConfig.Name(held) .. " doesn't go in the " .. def.Label .. "."
	elseif kind == "Convert" then
		if not held then
			return nil, def.Verb, "Bring " .. FoodConfig.DescribeMap(def.Map) .. " here."
		end
		if def.Map[held] then
			local short = FoodConfig.MissingSupply(st.Type, held)
			if short then
				return nil, "Out of " .. InventoryConfig.Name(short), "Out of " .. InventoryConfig.Name(short) .. ". Restock it from the stockroom."
			end
			return "Convert", def.Verb .. " " .. FoodConfig.Name(held), nil
		end
		return nil, "Wrong item", "The " .. def.Label .. " can't use " .. FoodConfig.Name(held) .. "."
	elseif kind == "Assembly" then
		if st.State == "Ready" then
			local out = FoodConfig.Name(st.Output)
			if held then
				return nil, "Take " .. out, "Free your hands to take the " .. out .. "."
			end
			return "TakeAssembled", "Take " .. out, nil
		end
		local have = FoodConfig.SplitList(st.Contents)
		if not held then
			local missing = FoodConfig.MissingIngredients(def.Ingredients, have)
			return nil, "Assemble burger", "Still needed: " .. table.concat(missing, ", ") .. "."
		end
		if not table.find(def.Ingredients, held) then
			return nil, "Wrong item", FoodConfig.Name(held) .. " isn't part of a Jobi Burger."
		end
		if table.find(have, held) then
			return nil, "Already added", "The burger already has " .. FoodConfig.Name(held) .. "."
		end
		return "AddIngredient", "Add " .. FoodConfig.Name(held), nil
	elseif kind == "Pass" then
		local list = FoodConfig.SplitList(st.Contents)
		if held then
			local it = Items[held]
			if not (it and def.Accepts[it.Category]) then
				return nil, "Package first", "Only packaged food or drinks go on the pass."
			end
			if #list >= FoodConfig.PassCapacity then
				return nil, "Pass full", "The order pass is full."
			end
			return "PlaceOnPass", "Place " .. FoodConfig.Name(held), nil
		end
		if #list > 0 then
			return "TakeFromPass", "Take " .. FoodConfig.Name(list[#list]), nil
		end
		return nil, "Order Pass", "Put packaged food here for orders."
	elseif kind == "Trash" then
		if held and Items[held] and Items[held].Category == "Box" then
			return nil, "Trash", "Delivery boxes go to the stockroom, not the trash."
		end
		if held then
			return "Discard", "Throw away " .. FoodConfig.Name(held), nil
		end
		return nil, "Trash", "You're not holding anything."
	end
	return nil, "", "Unknown station"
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

-- The supply a station action uses up (oil, breading, syrup, packaging), or nil.
function FoodConfig.SupplyUsed(stationType: string, held: string?): string?
	if stationType == "Packaging" then
		return if held then InventoryConfig.PackagingUses[held] else nil
	end
	return InventoryConfig.StationUses[stationType]
end

-- The supply that has run out for this action, or nil if there's enough.
function FoodConfig.MissingSupply(stationType: string, held: string?): string?
	local id = FoodConfig.SupplyUsed(stationType, held)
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

function FoodConfig.DescribeMap(map): string
	local names = {}
	for id in map do
		table.insert(names, FoodConfig.Name(id))
	end
	table.sort(names)
	return table.concat(names, ", ")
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
