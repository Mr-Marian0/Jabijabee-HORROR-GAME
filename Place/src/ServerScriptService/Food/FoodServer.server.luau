-- FoodServer (Script)
-- Location: ServerScriptService > Food > FoodServer
-- Siblings: FoodService, StationService, InventoryService, DeliveryService,
--           ShiftService, OrderService, CustomerService, ThrowService
--
-- Starts the food system (Phase 1), the stockroom / delivery system (Phase 2)
-- and customers, orders and the shift clock (Phase 3) on the server. Other
-- server scripts reach the APIs by requiring the sibling modules directly, e.g.
--   local ShiftService = require(game.ServerScriptService.Food.ShiftService)

local StationService = require(script.Parent:WaitForChild("StationService"))
local DeliveryService = require(script.Parent:WaitForChild("DeliveryService"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local ShiftService = require(script.Parent:WaitForChild("ShiftService"))
local ThrowService = require(script.Parent:WaitForChild("ThrowService"))

StationService.Start()
DeliveryService.Start()
CustomerService.Start()
ThrowService.Start()
ShiftService.Start() -- Day 1 begins when a player presses PLAY and finishes the intro
