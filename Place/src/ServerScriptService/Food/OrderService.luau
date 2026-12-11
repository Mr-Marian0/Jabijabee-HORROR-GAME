-- OrderService (ModuleScript)
-- Location: ServerScriptService > Food > OrderService
--
-- Phase 3: ONE order system for both predefined meals and random combinations
-- (generation, tracking, delivery validation and payment). Every order is a
-- Configuration under ReplicatedStorage.Food.Orders with these attributes:
--   OrderId, CustomerId, TableId, TableNumber, Source ("Meal" | "Random"),
--   MealName, Required ("BoxedJobiBurger=1,FriesCarton=1"), Delivered,
--   Status (Pending | Preparing | ReadyForDelivery | PartiallyDelivered |
--           Completed | Failed),
--   Payment ("Cash" | "Online"), Total, Paid (bool),
--   Personality, Patience, PatienceMax
-- Clients read these for the order panel; only this module writes them.
--
-- API (server):
--   OrderService.Create(customerId, tableId, tableNumber, personality, patience) -> order
--   OrderService.Get(orderId) -> order?
--   OrderService.SetStatus(order, status)
--   OrderService.Deliver(order, itemId) -> (ok, reason?, completed?)
--   OrderService.Fail(order)
--   OrderService.CollectCash(order) -> amount   (0 if none / already collected)
--   OrderService.Remove(order)
--   OrderService.Snapshot(order) -> { Status, Required, Delivered }

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local CustomerConfig = require(FoodFolder:WaitForChild("CustomerConfig"))
local FoodService = require(script.Parent:WaitForChild("FoodService"))
local StationService = require(script.Parent:WaitForChild("StationService"))
local ShiftService = require(script.Parent:WaitForChild("ShiftService"))

local OrderService = {}

local folder = FoodFolder:FindFirstChild("Orders")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "Orders"
	folder.Parent = FoodFolder
end
folder:ClearAllChildren()

local orders: { [number]: any } = {}
local nextId = 0
local rng = Random.new()

local FINAL = { Completed = true, Failed = true }

--------------------------------------------------------------------------
-- Generation: both paths return { Source, MealName, Items = { itemId = n } }
--------------------------------------------------------------------------
local function productItem(key: string): string?
	for _, p in CustomerConfig.Products do
		if p.Key == key then
			return p.Item
		end
	end
	return nil
end

local function weighted(list)
	local total = 0
	for _, e in list do
		total += e.Weight
	end
	local roll = rng:NextNumber(0, total)
	for _, e in list do
		roll -= e.Weight
		if roll <= 0 then
			return e
		end
	end
	return list[#list]
end

local function fromMeal()
	local meal = weighted(CustomerConfig.Meals)
	local items = {}
	for key, n in meal.Items do
		local item = productItem(key)
		if item then
			items[item] = n
		end
	end
	return { Source = "Meal", MealName = meal.Name, Items = items }
end

local function fromRandom()
	local r = CustomerConfig.Random
	local pool = table.clone(CustomerConfig.Products)
	local count = rng:NextInteger(r.MinProducts, math.min(r.MaxProducts, #pool))
	local items, total = {}, 0
	for _ = 1, count do
		if total >= r.MaxItemsTotal or #pool == 0 then
			break
		end
		local p = table.remove(pool, rng:NextInteger(1, #pool))
		local maxQ = math.min(r.MaxQuantity[p.Key] or 1, r.MaxItemsTotal - total)
		local n = rng:NextInteger(1, maxQ)
		items[p.Item] = n
		total += n
	end
	return { Source = "Random", MealName = "", Items = items }
end

function OrderService.Generate()
	if rng:NextNumber() < CustomerConfig.PredefinedChance then
		return fromMeal()
	end
	return fromRandom()
end

--------------------------------------------------------------------------
-- Records
--------------------------------------------------------------------------
local function priceOf(items): number
	local total = 0
	for item, n in items do
		local p = CustomerConfig.ProductByItem[item]
		total += (if p then p.Price else 0) * n
	end
	return total
end

function OrderService.Create(customerId: number, tableId: string, tableNumber: number, personality: string, patience: number)
	local gen = OrderService.Generate()
	nextId += 1
	local inst = Instance.new("Configuration")
	inst.Name = "Order_" .. nextId
	inst:SetAttribute("OrderId", nextId)
	inst:SetAttribute("CustomerId", customerId)
	inst:SetAttribute("TableId", tableId)
	inst:SetAttribute("TableNumber", tableNumber)
	inst:SetAttribute("Source", gen.Source)
	inst:SetAttribute("MealName", gen.MealName)
	inst:SetAttribute("Required", CustomerConfig.Encode(gen.Items))
	inst:SetAttribute("Delivered", "")
	inst:SetAttribute("Status", "Pending")
	inst:SetAttribute("Payment", if rng:NextNumber() < CustomerConfig.CashChance then "Cash" else "Online")
	inst:SetAttribute("Total", priceOf(gen.Items))
	inst:SetAttribute("Paid", false)
	inst:SetAttribute("Personality", personality)
	inst:SetAttribute("Patience", patience)
	inst:SetAttribute("PatienceMax", patience)
	inst.Parent = folder
	local order = { id = nextId, inst = inst, cashCollected = false }
	orders[nextId] = order
	return order
end

function OrderService.Get(id: number?)
	return if id then orders[id] else nil
end

function OrderService.Snapshot(order)
	if not order then
		return nil
	end
	local i = order.inst
	return { Status = i:GetAttribute("Status"), Required = i:GetAttribute("Required"), Delivered = i:GetAttribute("Delivered") }
end

local function status(order): string
	return order.inst:GetAttribute("Status")
end

function OrderService.SetStatus(order, s: string)
	if FINAL[status(order)] then
		return -- a finished order never changes again
	end
	order.inst:SetAttribute("Status", s)
end

-- Is any product this order still needs waiting on a pass or in someone's hands?
local function readyFoodFor(order): boolean
	local missing = CustomerConfig.Missing(order.inst:GetAttribute("Required"), order.inst:GetAttribute("Delivered"))
	for _, pass in game:GetService("CollectionService"):GetTagged("FoodStation") do
		if pass:GetAttribute("StationType") == "Pass" then
			for _, item in StationService.GetPassItems(pass) do
				if missing[item] then
					return true
				end
			end
		end
	end
	for _, p in game:GetService("Players"):GetPlayers() do
		local h = FoodService.GetHeldItem(p)
		if h and missing[h] then
			return true
		end
	end
	return false
end

-- Recomputes the waiting status of every seated order (cheap; called on
-- pass / held-item changes, never per frame).
function OrderService.RefreshStatuses()
	for _, order in orders do
		local s = status(order)
		if s == "Preparing" or s == "ReadyForDelivery" then
			OrderService.SetStatus(order, if readyFoodFor(order) then "ReadyForDelivery" else "Preparing")
		end
	end
end

-- Validates and records one delivered item.
function OrderService.Deliver(order, itemId: string): (boolean, string?, boolean?)
	if not order or not orders[order.id] then
		return false, "That customer has left."
	end
	local snap = OrderService.Snapshot(order)
	local action, _, reason = CustomerConfig.EvaluateTable(snap, 0, itemId)
	if action ~= "Deliver" then
		return false, reason
	end
	local delivered = CustomerConfig.Decode(snap.Delivered)
	delivered[itemId] = (delivered[itemId] or 0) + 1
	order.inst:SetAttribute("Delivered", CustomerConfig.Encode(delivered))
	if next(CustomerConfig.Missing(snap.Required, order.inst:GetAttribute("Delivered"))) == nil then
		OrderService.SetStatus(order, "Completed")
		-- Online orders were paid at the kiosk: the money counts once the food
		-- is all delivered (a failed order never earns anything).
		if order.inst:GetAttribute("Payment") == "Online" and not order.inst:GetAttribute("Paid") then
			order.inst:SetAttribute("Paid", true)
			ShiftService.AddEarnings(order.inst:GetAttribute("Total"))
		end
		return true, nil, true
	end
	OrderService.SetStatus(order, "PartiallyDelivered")
	return true, nil, false
end

function OrderService.Fail(order)
	if order and orders[order.id] then
		OrderService.SetStatus(order, "Failed")
	end
end

-- Cash lying on the table: counted once, only for completed cash orders.
function OrderService.CashOwed(order): number
	if not order or order.cashCollected then
		return 0
	end
	local i = order.inst
	if i:GetAttribute("Payment") ~= "Cash" or i:GetAttribute("Status") ~= "Completed" then
		return 0
	end
	return i:GetAttribute("Total")
end

function OrderService.CollectCash(order): number
	local amount = OrderService.CashOwed(order)
	if amount <= 0 then
		return 0
	end
	order.cashCollected = true
	order.inst:SetAttribute("Paid", true)
	ShiftService.AddEarnings(amount)
	return amount
end

function OrderService.Remove(order)
	if order and orders[order.id] then
		orders[order.id] = nil
		order.inst:Destroy()
	end
end

-- Keep "Ready for Delivery" current.
local pending = false
local function schedule()
	if not pending then
		pending = true
		task.defer(function()
			pending = false
			OrderService.RefreshStatuses()
		end)
	end
end
FoodService.PassChanged.Event:Connect(schedule)
local function watchPlayer(p: Player)
	p:GetAttributeChangedSignal("HeldItem"):Connect(schedule)
end
for _, p in game:GetService("Players"):GetPlayers() do
	watchPlayer(p)
end
game:GetService("Players").PlayerAdded:Connect(watchPlayer)

return OrderService
