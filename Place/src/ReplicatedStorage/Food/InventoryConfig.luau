-- InventoryConfig (ModuleScript)
-- Location: ReplicatedStorage > Food > InventoryConfig
--
-- Phase 2: every supply the restaurant stocks, which stockroom shelf holds it,
-- how much the shift starts with, and what Phase 1 cooking uses up.
--
-- Ids match FoodConfig.Items where the supply is also something you carry
-- (BurgerBun, RawPatty, ..., EmptyCup). Breading, CookingOil, ColaSyrup and
-- the three packaging supplies are stock-only: they're used up by a station,
-- never carried.
--
-- The live counts are NOT stored here. InventoryService (server) owns them and
-- mirrors them as attributes on ReplicatedStorage.Food.Inventory, so there is
-- exactly one source of truth that both server and clients can read.

local InventoryConfig = {}

export type Supply = {
	Id: string,
	DisplayName: string,
	Shelf: string, -- shelf unit id (see Shelves)
	Unit: string, -- word used in messages ("+4 packs")
}

-- Order inside each list = left-to-right order of the slots on that shelf.
local list: { Supply } = {
	-- Dry goods
	{ Id = "BurgerBun", DisplayName = "Burger Buns", Shelf = "DryGoods", Unit = "buns" },
	{ Id = "BurgerSauce", DisplayName = "Burger Sauce", Shelf = "DryGoods", Unit = "bottles" },
	{ Id = "Breading", DisplayName = "Breading Mix", Shelf = "DryGoods", Unit = "bags" },
	{ Id = "UncookedRice", DisplayName = "Rice Bags", Shelf = "DryGoods", Unit = "portions" },
	-- Cold storage
	{ Id = "RawPatty", DisplayName = "Beef Patties", Shelf = "ColdStorage", Unit = "patties" },
	{ Id = "CheeseSlice", DisplayName = "Cheese Slices", Shelf = "ColdStorage", Unit = "slices" },
	{ Id = "Lettuce", DisplayName = "Lettuce", Shelf = "ColdStorage", Unit = "heads" },
	{ Id = "RawChicken", DisplayName = "Raw Chicken", Shelf = "ColdStorage", Unit = "portions" },
	{ Id = "FrozenFries", DisplayName = "Frozen Potato Strips", Shelf = "ColdStorage", Unit = "bags" },
	-- Liquids
	{ Id = "CookingOil", DisplayName = "Cooking Oil", Shelf = "Liquids", Unit = "jugs" },
	{ Id = "ColaSyrup", DisplayName = "Cola Syrup", Shelf = "Liquids", Unit = "boxes" },
	-- Packaging
	{ Id = "EmptyCup", DisplayName = "Cups", Shelf = "Packaging", Unit = "cups" },
	{ Id = "BurgerWrapper", DisplayName = "Burger Boxes", Shelf = "Packaging", Unit = "boxes" },
	{ Id = "FoodContainer", DisplayName = "Food Containers", Shelf = "Packaging", Unit = "containers" },
	{ Id = "FriesBag", DisplayName = "Fries Cartons", Shelf = "Packaging", Unit = "cartons" },
}

InventoryConfig.List = list
InventoryConfig.Supplies = {} :: { [string]: Supply }
for _, s in list do
	InventoryConfig.Supplies[s.Id] = s
end

-- Shelf units in the stockroom (one labelled slot per supply).
InventoryConfig.Shelves = {
	DryGoods = { Label = "Dry Goods", Color = Color3.fromRGB(210, 190, 150) },
	ColdStorage = { Label = "Cold Storage", Color = Color3.fromRGB(150, 190, 220) },
	Liquids = { Label = "Oil & Syrup", Color = Color3.fromRGB(220, 170, 80) },
	Packaging = { Label = "Packaging", Color = Color3.fromRGB(206, 60, 60) },
}

-- Stock at the start of a shift. Enough to make every menu item a couple of
-- times, so the player has to restock to keep going.
InventoryConfig.DefaultStartingStock = 3
InventoryConfig.StartingStock = {
	EmptyCup = 4,
	CookingOil = 2,
	ColaSyrup = 2,
	Breading = 3,
} :: { [string]: number }

-- What Phase 1 stations use up (one unit per action).
--   Supply bins use their own Item (taking a bun uses 1 BurgerBun).
InventoryConfig.StationUses = {
	Breading = "Breading", -- coating one chicken
	FryerBasket = "CookingOil", -- one fry batch
	Dispenser = "ColaSyrup", -- one cup of cola
}
-- Packaging: which supply boxing each prepared item uses.
InventoryConfig.PackagingUses = {
	JobiBurger = "BurgerWrapper",
	CrispyChicken = "FoodContainer",
	SteamedRice = "FoodContainer",
	FrenchFries = "FriesBag",
}

function InventoryConfig.Name(id: string?): string
	local s = id and InventoryConfig.Supplies[id]
	return if s then s.DisplayName else (id or "nothing")
end

function InventoryConfig.StartingAmount(id: string): number
	return InventoryConfig.StartingStock[id] or InventoryConfig.DefaultStartingStock
end

return InventoryConfig
