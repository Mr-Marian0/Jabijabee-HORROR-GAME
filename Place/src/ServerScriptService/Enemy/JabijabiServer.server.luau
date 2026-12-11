-- JabijabiServer (Script)
-- Location: ServerScriptService > Enemy > JabijabiServer
--
-- Phase 4: starts Jabijabi's AI (JabijabiService). The shift clock it
-- follows is started by ServerScriptService.Food.FoodServer.

local JabijabiService = require(script.Parent:WaitForChild("JabijabiService"))
JabijabiService.Start()
