-- InventoryConfig (ModuleScript)
-- Location: ReplicatedStorage > Food > InventoryConfig
--
-- Phase 2: every supply the restaurant stocks, which stockroom shelf holds it,
-- how much the shift starts with, and what Phase 1 cooking uses up.
--
-- Ids match FoodConfig.Items where the supply is also something you carry
-- (BurgerBun, RawPatty, ...). CookingOil and ColaSyrup are stock-only: they're
-- used up by a station, never carried.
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
-- Update 1.1: no lettuce, rice, breading or packaging any more.
local list: { Supply } = {
	-- Dry goods
	{ Id = "BurgerBun", DisplayName = "Burger Buns", Shelf = "DryGoods", Unit = "buns" },
	{ Id = "BurgerSauce", DisplayName = "Burger Sauce", Shelf = "DryGoods", Unit = "portions" },
	-- Cold storage
	{ Id = "RawPatty", DisplayName = "Beef Patties", Shelf = "ColdStorage", Unit = "patties" },
	{ Id = "CheeseSlice", DisplayName = "Cheese Slices", Shelf = "ColdStorage", Unit = "slices" },
	{ Id = "RawChicken", DisplayName = "Raw Chicken", Shelf = "ColdStorage", Unit = "portions" },
	{ Id = "FrozenFries", DisplayName = "Frozen Potato Strips", Shelf = "ColdStorage", Unit = "portions" },
	-- Liquids
	{ Id = "CookingOil", DisplayName = "Cooking Oil", Shelf = "Liquids", Unit = "jugs" },
	{ Id = "ColaSyrup", DisplayName = "Cola Syrup", Shelf = "Liquids", Unit = "boxes" },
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
}

-- Stock at the start of a shift. Enough for a few orders, so the player has
-- to restock to keep going.
InventoryConfig.DefaultStartingStock = 4
InventoryConfig.StartingStock = {
	CookingOil = 3,
	ColaSyrup = 3,
} :: { [string]: number }

-- What stations use up. Supply bins use their own Item (taking a bun uses 1
-- BurgerBun). Oil and syrup last several uses: one unit is used up every
-- `Per` loads (the station can't run once the stock is 0).
InventoryConfig.StationUses = {
	FryerBasket = { Id = "CookingOil", Per = 4 }, -- one jug fries 4 items
	Dispenser = { Id = "ColaSyrup", Per = 3 }, -- one box fills 3 colas
}

function InventoryConfig.Name(id: string?): string
	local s = id and InventoryConfig.Supplies[id]
	return if s then s.DisplayName else (id or "nothing")
end

function InventoryConfig.StartingAmount(id: string): number
	return InventoryConfig.StartingStock[id] or InventoryConfig.DefaultStartingStock
end

return InventoryConfig
