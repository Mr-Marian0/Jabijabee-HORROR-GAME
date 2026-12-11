-- FoodViewClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Food > FoodViewClient
--
-- Display only (the server still decides everything):
--   * Held food in first person: the food you carry is drawn at the bottom
--     right of the screen (FoodConfig.HandCFrame), the same spot throws and
--     the aiming arc start from. The server's carried copy (seen by other
--     players) is hidden for you. Delivery boxes keep their two-handed carry.
--   * Station counter: four icons at the bottom left (burger, fried chicken,
--     fries, cola) with how many of each are in the cooking stations right
--     now, cooking or ready. Burger = patties on the grill + finished burgers
--     waiting on the assembly station.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local FoodVisuals = require(FoodFolder:WaitForChild("FoodVisuals"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--------------------------------------------------------------------------
-- Held food, bottom right
--------------------------------------------------------------------------
local VIEW_SCALE = 0.6 -- the held food is drawn smaller than life, out of the way
local SECOND = CFrame.new(0.12, -0.14, 0.28) -- a second item sits behind and below the first, further into the corner
local TILT = CFrame.Angles(math.rad(-12), math.rad(-25), math.rad(8))
local STEP = "HeldFoodView"

local viewFolder: Folder? = nil
local viewModels: { Model } = {}

local function clearView()
	for _, m in viewModels do
		m:Destroy()
	end
	viewModels = {}
end

local function getHeld(): (string?, number)
	local h = player:GetAttribute("HeldItem")
	if not h or h == "" then
		return nil, 0
	end
	return h, player:GetAttribute("HeldCount") or 1
end

local function hideOwnCarried(m: Instance)
	if m.Name ~= player.Name then
		return
	end
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.LocalTransparencyModifier = 1
		end
	end
end

local function rebuildView()
	clearView()
	local held, count = getHeld()
	local item = held and FoodConfig.GetItem(held)
	if not held or not item or item.Category == "Box" then
		return
	end
	local cam = Workspace.CurrentCamera
	if not viewFolder or viewFolder.Parent ~= cam then
		viewFolder = Instance.new("Folder")
		viewFolder.Name = "HeldView"
		viewFolder.Parent = cam
	end
	for _ = 1, math.min(count, 2) do
		local m = FoodVisuals.Make(held, true)
		if not m then
			break
		end
		m:ScaleTo(VIEW_SCALE)
		m.Parent = viewFolder
		table.insert(viewModels, m)
	end
end

local function placeView()
	if #viewModels == 0 then
		return
	end
	local cam = Workspace.CurrentCamera
	local hide = player:GetAttribute("Incapacitated") == true
	local hand = FoodConfig.HandCFrame(cam.CFrame) * TILT
	for i, m in viewModels do
		if hide then
			m:PivotTo(CFrame.new(0, -1e4, 0))
		else
			m:PivotTo(if i == 2 then hand * SECOND else hand)
		end
	end
end

-- After the player's camera (Camera + 1) has moved for this frame.
RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 2, placeView)

player:GetAttributeChangedSignal("HeldItem"):Connect(rebuildView)
player:GetAttributeChangedSignal("HeldCount"):Connect(rebuildView)
rebuildView()

task.spawn(function()
	local carried = Workspace:WaitForChild("CarriedFood")
	for _, m in carried:GetChildren() do
		hideOwnCarried(m)
	end
	carried.ChildAdded:Connect(function(m)
		task.defer(hideOwnCarried, m) -- parts are parented with the model
	end)
end)

--------------------------------------------------------------------------
-- Station counter, bottom left
--------------------------------------------------------------------------
local ICONS = {
	{ id = "JobiBurger", label = "Burger" },
	{ id = "CrispyChicken", label = "Chicken" },
	{ id = "FrenchFries", label = "Fries" },
	{ id = "JobiCola", label = "Cola" },
}
-- What a station holds, counted under the icon for the finished food.
local COUNT_AS = {
	CookedPatty = "JobiBurger",
	JobiBurger = "JobiBurger",
	CrispyChicken = "CrispyChicken",
	FrenchFries = "FrenchFries",
	JobiCola = "JobiCola",
}

local gui = Instance.new("ScreenGui")
gui.Name = "StationCounter"
gui.ResetOnSpawn = false
gui.DisplayOrder = 5
gui.Parent = playerGui

local row = Instance.new("Frame")
row.Name = "Row"
row.AnchorPoint = Vector2.new(0, 1)
row.Position = UDim2.new(0, 16, 1, -16)
row.Size = UDim2.fromOffset(0, 78)
row.AutomaticSize = Enum.AutomaticSize.X
row.BackgroundTransparency = 1
row.Parent = gui
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.Padding = UDim.new(0, 8)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = row

local countLabels: { [string]: TextLabel } = {}
local tiles: { [string]: Frame } = {}

for i, spec in ICONS do
	local tile = Instance.new("Frame")
	tile.Name = spec.id
	tile.LayoutOrder = i
	tile.Size = UDim2.fromOffset(64, 78)
	tile.BackgroundColor3 = Color3.fromRGB(18, 14, 14)
	tile.BackgroundTransparency = 0.25
	tile.Parent = row
	Instance.new("UICorner", tile).CornerRadius = UDim.new(0, 8)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(90, 70, 60)
	stroke.Thickness = 1
	stroke.Parent = tile

	-- 3D icon of the food itself
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.fromOffset(56, 48)
	vp.Position = UDim2.fromOffset(4, 2)
	vp.BackgroundTransparency = 1
	vp.Ambient = Color3.fromRGB(170, 160, 150)
	vp.LightColor = Color3.fromRGB(255, 245, 230)
	vp.LightDirection = Vector3.new(-1, -1.5, -1)
	vp.Parent = tile
	local m = FoodVisuals.Make(spec.id, true)
	if m then
		m:PivotTo(CFrame.Angles(0, math.rad(35), 0))
		m.Parent = vp
		local cf, size = m:GetBoundingBox()
		local cam = Instance.new("Camera")
		cam.FieldOfView = 30
		local dist = size.Magnitude / (2 * math.tan(math.rad(15))) * 1.05
		cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(0, size.Magnitude * 0.45, dist), cf.Position)
		cam.Parent = vp
		vp.CurrentCamera = cam
	end

	local name = Instance.new("TextLabel")
	name.Size = UDim2.new(1, 0, 0, 14)
	name.Position = UDim2.new(0, 0, 1, -28)
	name.BackgroundTransparency = 1
	name.Font = Enum.Font.GothamMedium
	name.TextSize = 11
	name.TextColor3 = Color3.fromRGB(200, 190, 180)
	name.Text = spec.label
	name.Parent = tile

	local count = Instance.new("TextLabel")
	count.Name = "Count"
	count.Size = UDim2.new(1, 0, 0, 16)
	count.Position = UDim2.new(0, 0, 1, -16)
	count.BackgroundTransparency = 1
	count.Font = Enum.Font.GothamBold
	count.TextSize = 15
	count.TextColor3 = Color3.fromRGB(240, 236, 228)
	count.Text = "0"
	count.Parent = tile

	countLabels[spec.id] = count
	tiles[spec.id] = tile
end

local function recount()
	local totals = {}
	for _, spec in ICONS do
		totals[spec.id] = 0
	end
	for _, model in CollectionService:GetTagged("FoodStation") do
		local st = FoodConfig.ReadStation(model)
		for _, s in st.Slots or {} do
			local as = s.Output and COUNT_AS[s.Output]
			if as and (s.State == "Cooking" or s.State == "Ready") then
				totals[as] += 1
			end
		end
		if st.State == "Ready" and st.Output and COUNT_AS[st.Output] and not st.Slots then
			totals[COUNT_AS[st.Output]] += 1 -- a finished burger on the assembly station
		end
	end
	for id, n in totals do
		countLabels[id].Text = tostring(n)
		countLabels[id].TextColor3 = if n > 0 then Color3.fromRGB(255, 214, 90) else Color3.fromRGB(150, 140, 132)
		tiles[id].BackgroundTransparency = if n > 0 then 0.1 else 0.35
	end
end

-- Recount when any station changes (batched to once per frame at most),
-- plus a slow safety pass for stations streamed in later.
local pending = false
local function queue()
	if not pending then
		pending = true
		task.defer(function()
			pending = false
			recount()
		end)
	end
end
local function watch(model: Instance)
	model.AttributeChanged:Connect(queue)
	queue()
end
for _, m in CollectionService:GetTagged("FoodStation") do
	watch(m)
end
CollectionService:GetInstanceAddedSignal("FoodStation"):Connect(watch)
CollectionService:GetInstanceRemovedSignal("FoodStation"):Connect(queue)
task.spawn(function()
	while true do
		task.wait(2)
		recount()
	end
end)
