-- DeliveryConfig (ModuleScript)
-- Location: ReplicatedStorage > Food > DeliveryConfig
--
-- Phase 2: delivery timing, box contents, the shift objective counter, and
-- the interaction rules for boxes and shelves. Server (DeliveryService) and
-- client (DeliveryClient) both use the Evaluate functions, so prompt text
-- always matches what the server will allow.
--
-- Update 1.1: no unpacking table and no cardboard recycler. A box shows what
-- is inside from the start, is dropped with Space (never thrown), goes back
-- to where it arrived if it lies on the floor for DropReturnTime seconds,
-- and disappears by itself once everything in it is shelved.

local InventoryConfig = require(script.Parent:WaitForChild("InventoryConfig"))

local DeliveryConfig = {}

--------------------------------------------------------------------------
-- Timing and limits (seconds)
--------------------------------------------------------------------------
DeliveryConfig.FirstArrivalDelay = 20 -- first box after the server starts
DeliveryConfig.MinInterval = 45 -- random gap between arrivals...
DeliveryConfig.MaxInterval = 90 -- ...is picked between these two
DeliveryConfig.RetryDelay = 5 -- if every receiving spot is blocked, try again
DeliveryConfig.MaxActiveBoxes = 5 -- unprocessed boxes allowed in the world at once
DeliveryConfig.InteractCooldown = 0.25
DeliveryConfig.DropReturnTime = 20 -- a dropped box returns to its arrival spot after this

DeliveryConfig.Audio = {
	Arrival = { Asset = "rbxassetid://18577297115", Volume = 0.4 }, -- placeholder buzzer
	MaxDistance = 60,
}

--------------------------------------------------------------------------
-- Box types. Weight = how often it's picked. Contents use InventoryConfig ids.
--------------------------------------------------------------------------
DeliveryConfig.BoxTypes = {
	BurgerSupplies = {
		Label = "Burger Supplies",
		Weight = 3,
		Contents = { BurgerBun = 4, BurgerSauce = 4, RawPatty = 4, CheeseSlice = 4 },
	},
	ChickenSupplies = {
		Label = "Chicken Supplies",
		Weight = 3,
		Contents = { RawChicken = 5, CookingOil = 1 },
	},
	FriesSupplies = {
		Label = "Fries Supplies",
		Weight = 2,
		Contents = { FrozenFries = 5, CookingOil = 1 },
	},
	DrinkSupplies = {
		Label = "Drink Supplies",
		Weight = 2,
		Contents = { ColaSyrup = 3 },
	},
}

--------------------------------------------------------------------------
-- Shift objective (count only; the shift timer and game over are NOT in
-- Phase 2). The spec mentions losing when "four packages remain unfinished",
-- which can be read three ways, so the rule is a setting:
--   "Unprocessed"     boxes that have arrived and aren't fully shelved yet
--   "Overdue"         unprocessed boxes older than OverdueAfter seconds
--   "TotalDelivered"  every box that arrived this shift, processed or not
--------------------------------------------------------------------------
DeliveryConfig.Objective = {
	Threshold = 4,
	CountRule = "Unprocessed",
	OverdueAfter = 180,
}

--------------------------------------------------------------------------
-- Contents strings: "BurgerBun=4,RawPatty=4" (attributes can't hold tables)
--------------------------------------------------------------------------
function DeliveryConfig.Encode(contents: { [string]: number }): string
	local keys = {}
	for id, n in contents do
		if n > 0 then
			table.insert(keys, id)
		end
	end
	table.sort(keys, function(a, b)
		local sa, sb = InventoryConfig.Supplies[a], InventoryConfig.Supplies[b]
		return (if sa then table.find(InventoryConfig.List, sa) else 99) < (if sb then table.find(InventoryConfig.List, sb) else 99)
	end)
	local parts = {}
	for _, id in keys do
		table.insert(parts, id .. "=" .. contents[id])
	end
	return table.concat(parts, ",")
end

function DeliveryConfig.Decode(text: string?): { [string]: number }
	local out = {}
	if text and text ~= "" then
		for id, n in string.gmatch(text, "([%w_]+)=(%d+)") do
			out[id] = tonumber(n)
		end
	end
	return out
end

-- "4 Burger Buns, 3 Cheese Slices"
function DeliveryConfig.Describe(text: string?): string
	local parts = {}
	for part in string.gmatch(text or "", "[^,]+") do
		local id, n = string.match(part, "([%w_]+)=(%d+)")
		if id then
			table.insert(parts, n .. " " .. InventoryConfig.Name(id))
		end
	end
	return if #parts > 0 then table.concat(parts, ", ") else "empty"
end

--------------------------------------------------------------------------
-- Rules. Each returns: action (string or nil if not allowed), prompt text,
-- reason (shown when the player presses a prompt that isn't allowed).
-- held = the player's HeldItem ("DeliveryBox" when carrying a box).
-- box = a snapshot { State, Location, Remaining } or nil.
--------------------------------------------------------------------------
export type BoxState = { Id: number, State: string, Location: string, Remaining: string?, Label: string }

function DeliveryConfig.ReadBox(inst: Instance): BoxState
	return {
		Id = inst:GetAttribute("BoxId") or 0,
		State = inst:GetAttribute("State") or "Opened",
		Location = inst:GetAttribute("Location") or "Receiving",
		Remaining = inst:GetAttribute("Remaining"),
		Label = inst:GetAttribute("BoxLabel") or "Delivery",
	}
end

local function handsFull(held: string?): string
	return "Your hands are full (" .. (if held == "DeliveryBox" then "a box" else held or "") .. ")."
end

-- Main prompt on a box that's sitting somewhere.
function DeliveryConfig.EvaluatePickup(box: BoxState, held: string?): (string?, string, string?)
	if box.Location == "Carried" then
		return nil, "", nil
	end
	if held then
		return nil, "Pick up", handsFull(held)
	end
	return "PickUp", "Pick up", nil
end

-- A shelf slot that holds one supply id.
function DeliveryConfig.EvaluateShelf(supplyId: string, held: string?, box: BoxState?): (string?, string, string?)
	local name = InventoryConfig.Name(supplyId)
	if held ~= "DeliveryBox" or not box then
		if held then
			return nil, name, "Only delivery boxes are unpacked here."
		end
		return nil, name, "Carry a delivery box here to restock " .. name .. "."
	end
	local remaining = DeliveryConfig.Decode(box.Remaining)
	local n = remaining[supplyId]
	if not n or n <= 0 then
		return nil, "Wrong shelf", "This shelf holds " .. name .. ". Nothing in this box goes here."
	end
	return "Deposit", "Stock " .. n .. " " .. name, nil
end

return DeliveryConfig
