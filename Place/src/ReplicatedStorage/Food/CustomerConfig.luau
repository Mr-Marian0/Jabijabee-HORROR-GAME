-- CustomerConfig (ModuleScript)
-- Location: ReplicatedStorage > Food > CustomerConfig
--
-- Phase 3: every tunable number for customers, orders, payment and the shift
-- clock, plus the rules shared by server (validation) and client (prompt text).
--
-- Products are the FINISHED items from FoodConfig (Update 1.1: no packaging,
-- food is served as it comes off the plate / fryer / cola machine):
--   Burger       -> JobiBurger
--   Fries        -> FrenchFries
--   FriedChicken -> CrispyChicken
--   Coke         -> JobiCola

local FoodConfig = require(script.Parent:WaitForChild("FoodConfig"))

local CustomerConfig = {}

--------------------------------------------------------------------------
-- Products customers can order (order of this list = display order)
--------------------------------------------------------------------------
CustomerConfig.Products = {
	{ Key = "Burger", Item = "JobiBurger", Short = "Burger", Price = 6 },
	{ Key = "FriedChicken", Item = "CrispyChicken", Short = "Chicken", Price = 7 },
	{ Key = "Fries", Item = "FrenchFries", Short = "Fries", Price = 3 },
	{ Key = "Coke", Item = "JobiCola", Short = "Cola", Price = 2 },
}
CustomerConfig.ProductByItem = {}
for i, p in CustomerConfig.Products do
	p.Order = i
	CustomerConfig.ProductByItem[p.Item] = p
end

--------------------------------------------------------------------------
-- Order generation. Both kinds produce the SAME order data (see OrderService).
--------------------------------------------------------------------------
CustomerConfig.PredefinedChance = 0.5 -- else a random combination
CustomerConfig.Meals = {
	{ Name = "Burger Meal", Weight = 3, Items = { Burger = 1, Fries = 1, Coke = 1 } },
	{ Name = "Chicken Meal", Weight = 3, Items = { FriedChicken = 1, Fries = 1, Coke = 1 } },
	{ Name = "Snack", Weight = 1, Items = { Fries = 1, Coke = 1 } },
}
CustomerConfig.Random = {
	MinProducts = 1, -- distinct products in a random order
	MaxProducts = 3,
	MaxQuantity = { Burger = 2, FriedChicken = 2, Fries = 2, Coke = 2 }, -- per product
	MaxItemsTotal = 4, -- cap on the whole order
}

--------------------------------------------------------------------------
-- Payment
--------------------------------------------------------------------------
CustomerConfig.CashChance = 0.5 -- else online (paid at the kiosk automatically)

--------------------------------------------------------------------------
-- Customers
--------------------------------------------------------------------------
CustomerConfig.MaxCustomers = 7
CustomerConfig.FirstSpawnDelay = 15 -- seconds into the day
CustomerConfig.SpawnInterval = { Min = 25, Max = 55 }
CustomerConfig.OrderTime = 4 -- seconds standing at the kiosk
CustomerConfig.EatTime = 6 -- seconds a happy customer stays after the last item
CustomerConfig.WalkSpeed = 7
-- Patience (seconds) starts once the customer is seated with an order.
CustomerConfig.Personalities = {
	{ Name = "Patient", Weight = 1, Patience = 210 },
	{ Name = "Normal", Weight = 2, Patience = 150 },
	{ Name = "Impatient", Weight = 1, Patience = 95 },
}
-- Dining tables customers use (names under Restaurant > ... > DiningTables).
-- Each needs a chair named <Table>_Chair1. Seven tables = seven customers.
CustomerConfig.Tables = {
	"Table_TopA",
	"Table_TopB",
	"Table_MidA",
	"Table_MidB",
	"Table_MidC",
	"Table_BottomA",
	"Table_BottomB",
}
CustomerConfig.InteractCooldown = 0.25

--------------------------------------------------------------------------
-- Shift clock (no clock existed before Phase 3; ShiftService owns it)
--------------------------------------------------------------------------
CustomerConfig.Shift = {
	Days = 6,
	DayLength = 12 * 60, -- seconds of play per day (break excluded)
	BreakAt = 6 * 60, -- break starts after this much play
	BreakLength = 60,
	DissatisfiedLimit = 3, -- this many unhappy customers = shift failed
	BetweenDays = 10, -- pause after a day is survived
	RestartAfterFail = 15, -- the failed day starts again after this
	BackToMenuAfterWin = 8, -- after all days are survived, the shift resets to Waiting (main menu) after this
	CheckStockPackagesAtEnd = true, -- DeliveryConfig.Objective threshold at day end
}

--------------------------------------------------------------------------
-- Encoding ("JobiBurger=1,FrenchFries=2"; attributes can't hold tables)
--------------------------------------------------------------------------
function CustomerConfig.Encode(t: { [string]: number }): string
	local keys = {}
	for item, n in t do
		if n > 0 then
			table.insert(keys, item)
		end
	end
	table.sort(keys, function(a, b)
		local pa, pb = CustomerConfig.ProductByItem[a], CustomerConfig.ProductByItem[b]
		return (if pa then pa.Order else 99) < (if pb then pb.Order else 99)
	end)
	local parts = {}
	for _, item in keys do
		table.insert(parts, item .. "=" .. t[item])
	end
	return table.concat(parts, ",")
end

function CustomerConfig.Decode(text: string?): { [string]: number }
	local out = {}
	for item, n in string.gmatch(text or "", "([%w_]+)=(%d+)") do
		out[item] = tonumber(n)
	end
	return out
end

function CustomerConfig.ShortName(item: string): string
	local p = CustomerConfig.ProductByItem[item]
	return if p then p.Short else FoodConfig.Name(item)
end

-- Items still owed: required minus delivered.
function CustomerConfig.Missing(required: string?, delivered: string?): { [string]: number }
	local req, del = CustomerConfig.Decode(required), CustomerConfig.Decode(delivered)
	local out = {}
	for item, n in req do
		local left = n - (del[item] or 0)
		if left > 0 then
			out[item] = left
		end
	end
	return out
end

--------------------------------------------------------------------------
-- Table rule (server validates with it, client uses it for prompt text).
-- order = snapshot { Status, Required, Delivered } or nil (no customer).
-- cash = cash amount lying on the table (0 if none). held = HeldItem.
-- Returns action ("Collect" / "Deliver" / nil), prompt text, reason.
--------------------------------------------------------------------------
CustomerConfig.ActiveStatuses = {
	Preparing = true,
	ReadyForDelivery = true,
	PartiallyDelivered = true,
}

function CustomerConfig.EvaluateTable(order, cash: number, held: string?): (string?, string, string?)
	if cash > 0 then
		return "Collect", "Collect $" .. cash, nil
	end
	if not order or not CustomerConfig.ActiveStatuses[order.Status] then
		if held then
			return nil, "Deliver", "Nobody at this table is waiting for food."
		end
		return nil, "Table", nil
	end
	if not held then
		return nil, "Table", "Bring (or throw) the food they ordered."
	end
	if not CustomerConfig.ProductByItem[held] then
		return nil, "Deliver", "Customers only take finished food (" .. FoodConfig.Name(held) .. " isn't)."
	end
	local missing = CustomerConfig.Missing(order.Required, order.Delivered)
	if not missing[held] then
		local req = CustomerConfig.Decode(order.Required)
		if req[held] then
			return nil, "Deliver", "This table already has all the " .. CustomerConfig.ShortName(held) .. " it ordered."
		end
		return nil, "Deliver", "This table didn't order " .. CustomerConfig.ShortName(held) .. "."
	end
	return "Deliver", "Serve " .. CustomerConfig.ShortName(held), nil
end

return CustomerConfig
