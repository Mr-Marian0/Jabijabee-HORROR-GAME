-- DeliveryClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Food > DeliveryClient
--
-- Phase 2, display only (the server decides everything):
--   * prompt text for delivery boxes, the unpacking table, shelf slots and
--     the cardboard recycler, from the same DeliveryConfig rules the server uses
--   * each box's status billboard (unopened / what's inside / empty)
--   * a small "Deliveries to put away" counter (hook for the future objective UI)
-- Uses Roblox ProximityPrompts: E / tap to pick up, place and stock shelves;
-- F (gamepad Y, or the second button on mobile) to open a box.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
	local open = m:FindFirstChild("OpenPrompt", true) :: ProximityPrompt?
	if pick then
		local _, text = DeliveryConfig.EvaluatePickup(box, h)
		pick.ActionText = text
		pick.ObjectText = "Delivery #" .. box.Id .. " (" .. box.Label .. ")"
	end
	if open then
		local _, text = DeliveryConfig.EvaluateOpen(box, h)
		-- Only show "Open" where it makes sense (unopened, on the table).
		open.Enabled = box.State == "Unopened" and box.Location == "Unpacking"
		open.ActionText = text
		open.ObjectText = "Delivery #" .. box.Id
	end
	local bb = m:FindFirstChild("StatusGui", true)
	local label = bb and bb:FindFirstChild("Status")
	if label then
		if box.State == "Unopened" then
			label.Text = "Unopened: " .. box.Label
			label.TextColor3 = Color3.fromRGB(255, 210, 120)
		elseif box.State == "Opened" then
			label.Text = "Inside: " .. DeliveryConfig.Describe(box.Remaining)
			label.TextColor3 = Color3.fromRGB(150, 210, 255)
		else
			label.Text = "Empty - flatten at the recycler"
			label.TextColor3 = Color3.fromRGB(130, 220, 140)
		end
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
	for _, t in CollectionService:GetTagged("UnpackTable") do
		local prompt = t:FindFirstChild("TablePrompt", true) :: ProximityPrompt?
		if prompt then
			local _, text = DeliveryConfig.EvaluateUnpackTable(t:GetAttribute("FreeSlots") or 0, h)
			prompt.ActionText = text
			-- Only while carrying a box: otherwise it would hide the prompts of
			-- boxes already sitting on the table.
			prompt.Enabled = h == "DeliveryBox"
		end
	end
	for _, r in CollectionService:GetTagged("BoxRecycler") do
		local prompt = r:FindFirstChild("RecyclePrompt", true) :: ProximityPrompt?
		if prompt then
			local _, text = DeliveryConfig.EvaluateRecycler(h, carriedBox)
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

for _, tag in { "DeliveryBox", "StockShelfSlot", "UnpackTable", "BoxRecycler" } do
	for _, inst in CollectionService:GetTagged(tag) do
		watch(inst)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(unwatch)
end
player:GetAttributeChangedSignal("HeldItem"):Connect(schedule)
player:GetAttributeChangedSignal("HeldBoxId"):Connect(schedule)
schedule()
