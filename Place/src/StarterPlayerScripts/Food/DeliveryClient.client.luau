-- DeliveryClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Food > DeliveryClient
--
-- Phase 2, display only (the server decides everything):
--   * prompt text for delivery boxes and shelf slots, from the same
--     DeliveryConfig rules the server uses
--   * each box's status billboard (what's inside; a dropped box's countdown
--     until it goes back to the receiving area)
--   * a small "Deliveries to put away" counter
-- Uses Roblox ProximityPrompts: E / tap to pick up and stock shelves.
-- Space drops a carried box (FoodClient sends it; Update 1.1).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local DeliveryConfig = require(FoodFolder:WaitForChild("DeliveryConfig"))
local status = FoodFolder:WaitForChild("DeliveryStatus")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--------------------------------------------------------------------------
-- Counter (top right)
--------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "DeliveryHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 6
local counter = Instance.new("TextLabel")
counter.Name = "Unprocessed"
counter.AnchorPoint = Vector2.new(1, 0)
counter.Position = UDim2.new(1, -16, 0, 12)
counter.Size = UDim2.fromOffset(250, 24)
counter.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
counter.BackgroundTransparency = 0.55
counter.TextColor3 = Color3.fromRGB(240, 236, 228)
counter.Font = Enum.Font.GothamMedium
counter.TextSize = 15
counter.Visible = false
counter.Parent = gui
Instance.new("UICorner", counter).CornerRadius = UDim.new(0, 6)
gui.Parent = playerGui

local function updateCounter()
	local n = status:GetAttribute("Unprocessed") or 0
	counter.Visible = n > 0
	counter.Text = "Deliveries to put away: " .. n
end
status:GetAttributeChangedSignal("Unprocessed"):Connect(updateCounter)
updateCounter()

--------------------------------------------------------------------------
-- Prompt text
--------------------------------------------------------------------------
local function held(): string?
	local h = player:GetAttribute("HeldItem")
	return if h and h ~= "" then h else nil
end

local function myBox(): Model?
	local id = player:GetAttribute("HeldBoxId")
	if not id then
		return nil
	end
	for _, m in CollectionService:GetTagged("DeliveryBox") do
		if m:GetAttribute("BoxId") == id then
			return m
		end
	end
	return nil
end

local function myBoxState()
	local m = myBox()
	return if m then DeliveryConfig.ReadBox(m) else nil
end

local function refreshBox(m: Instance)
	local box = DeliveryConfig.ReadBox(m)
	local h = held()
	local pick = m:FindFirstChild("PickPrompt", true) :: ProximityPrompt?
	if pick then
		local _, text = DeliveryConfig.EvaluatePickup(box, h)
		pick.ActionText = text
		pick.ObjectText = "Delivery #" .. box.Id .. " (" .. box.Label .. ")"
	end
	local bb = m:FindFirstChild("StatusGui", true)
	local label = bb and bb:FindFirstChild("Status")
	if label then
		local text = "Inside: " .. DeliveryConfig.Describe(box.Remaining)
		local returnAt = m:GetAttribute("ReturnAt")
		if box.Location == "Dropped" and returnAt then
			local left = math.max(0, math.ceil(returnAt - Workspace:GetServerTimeNow()))
			text ..= "\nReturns to receiving in " .. left .. "s"
			label.TextColor3 = Color3.fromRGB(255, 210, 120)
		else
			label.TextColor3 = Color3.fromRGB(150, 210, 255)
		end
		label.Text = text
	end
end

local function refreshAll()
	local h = held()
	local carriedBox = myBoxState()
	for _, m in CollectionService:GetTagged("DeliveryBox") do
		refreshBox(m)
	end
	for _, slot in CollectionService:GetTagged("StockShelfSlot") do
		local prompt = slot:FindFirstChild("ShelfPrompt", true) :: ProximityPrompt?
		if prompt then
			local _, text = DeliveryConfig.EvaluateShelf(slot:GetAttribute("SupplyId"), h, carriedBox)
			prompt.ActionText = text
		end
	end
end

-- Refresh is cheap (a few dozen prompts) and only runs on changes.
local pending = false
local function schedule()
	if not pending then
		pending = true
		task.defer(function()
			pending = false
			refreshAll()
		end)
	end
end

local watched: { [Instance]: RBXScriptConnection } = {}
local function watch(inst: Instance)
	if watched[inst] then
		return
	end
	watched[inst] = inst.AttributeChanged:Connect(schedule)
	-- Streaming: parts of a model can arrive after the model.
	inst.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") or d:IsA("BillboardGui") then
			schedule()
		end
	end)
	schedule()
end
local function unwatch(inst: Instance)
	local c = watched[inst]
	if c then
		c:Disconnect()
		watched[inst] = nil
	end
end

for _, tag in { "DeliveryBox", "StockShelfSlot" } do
	for _, inst in CollectionService:GetTagged(tag) do
		watch(inst)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(unwatch)
end
player:GetAttributeChangedSignal("HeldItem"):Connect(schedule)
player:GetAttributeChangedSignal("HeldBoxId"):Connect(schedule)
schedule()

-- Dropped boxes count down once a second (only while one is on the floor).
task.spawn(function()
	while true do
		task.wait(1)
		for _, m in CollectionService:GetTagged("DeliveryBox") do
			if m:GetAttribute("Location") == "Dropped" then
				refreshBox(m)
			end
		end
	end
end)
