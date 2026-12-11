-- InventoryService (ModuleScript)
-- Location: ServerScriptService > Food > InventoryService
--
-- Phase 2: the single source of truth for restaurant stock.
-- Counts live here on the server and are mirrored as attributes on
-- ReplicatedStorage.Food.Inventory (a Configuration), which clients read for
-- prompt text and shelf labels. Only this module writes those attributes.
--
--   InventoryService.Get(id) -> number
--   InventoryService.Add(id, amount) -> newCount
--   InventoryService.TryConsume(id, amount?) -> boolean   (false = not enough)
--   InventoryService.Set(id, amount)                     (restock / debug)
--   InventoryService.Changed  (BindableEvent: id, newCount)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local InventoryConfig = require(FoodFolder:WaitForChild("InventoryConfig"))

local InventoryService = {}

local counts: { [string]: number } = {}

local mirror = FoodFolder:FindFirstChild("Inventory")
if not mirror then
	mirror = Instance.new("Configuration")
	mirror.Name = "Inventory"
	mirror.Parent = FoodFolder
end

InventoryService.Changed = Instance.new("BindableEvent")

local function write(id: string, n: number)
	counts[id] = n
	mirror:SetAttribute(id, n)
	InventoryService.Changed:Fire(id, n)
end

function InventoryService.Get(id: string): number
	return counts[id] or 0
end

function InventoryService.Set(id: string, amount: number)
	assert(InventoryConfig.Supplies[id], "unknown supply " .. tostring(id))
	write(id, math.max(0, math.floor(amount)))
end

function InventoryService.Add(id: string, amount: number): number
	assert(InventoryConfig.Supplies[id], "unknown supply " .. tostring(id))
	local n = InventoryService.Get(id) + math.max(0, math.floor(amount))
	write(id, n)
	return n
end

function InventoryService.TryConsume(id: string, amount: number?): boolean
	if not InventoryConfig.Supplies[id] then
		return true -- not a stocked supply: nothing to use up
	end
	local need = amount or 1
	local have = InventoryService.Get(id)
	if have < need then
		return false
	end
	write(id, have - need)
	return true
end

-- Starting stock for the shift (also used to reset).
function InventoryService.Reset()
	for _, s in InventoryConfig.List do
		write(s.Id, InventoryConfig.StartingAmount(s.Id))
	end
end

InventoryService.Reset()

return InventoryService
