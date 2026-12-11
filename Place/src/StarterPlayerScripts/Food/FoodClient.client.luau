-- FoodClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Food > FoodClient
--
-- Display only: the server decides everything. This script
--   * sets each station prompt's ActionText from FoodConfig.Evaluate, so the
--     prompt always says what will happen with what you're holding
--     ("Add Raw Beef Patty", "Collect French Fries", "Wrong item", ...)
--   * draws each station's status billboard (state, contents, countdown bar)
--   * shows what you're carrying and the server's feedback messages.
-- Interaction itself is Roblox's ProximityPrompt: E on keyboard, ButtonX on
-- gamepad, tap on mobile. It doesn't touch the first-person controller.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local feedbackRemote = FoodFolder:WaitForChild("Remotes"):WaitForChild("FoodFeedback") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--------------------------------------------------------------------------
-- HUD: held item + feedback toast
--------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "FoodHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 6
gui.IgnoreGuiInset = false

local heldLabel = Instance.new("TextLabel")
heldLabel.Name = "Held"
heldLabel.AnchorPoint = Vector2.new(0.5, 1)
heldLabel.Position = UDim2.new(0.5, 0, 1, -44)
heldLabel.Size = UDim2.fromOffset(320, 26)
heldLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
heldLabel.BackgroundTransparency = 0.5
heldLabel.TextColor3 = Color3.fromRGB(240, 236, 228)
heldLabel.Font = Enum.Font.GothamMedium
heldLabel.TextSize = 16
heldLabel.Visible = false
heldLabel.Parent = gui
Instance.new("UICorner", heldLabel).CornerRadius = UDim.new(0, 6)

local toast = Instance.new("TextLabel")
toast.Name = "Toast"
toast.AnchorPoint = Vector2.new(0.5, 1)
toast.Position = UDim2.new(0.5, 0, 1, -80)
toast.Size = UDim2.fromOffset(520, 30)
toast.BackgroundTransparency = 1
toast.TextColor3 = Color3.fromRGB(240, 236, 228)
toast.TextStrokeTransparency = 0.3
toast.Font = Enum.Font.GothamBold
toast.TextSize = 18
toast.TextTransparency = 1
toast.TextStrokeTransparency = 1
toast.Text = ""
toast.Parent = gui
gui.Parent = playerGui

local TOAST_COLORS = {
	info = Color3.fromRGB(240, 236, 228),
	success = Color3.fromRGB(120, 220, 140),
	warn = Color3.fromRGB(255, 190, 90),
}
local toastToken = 0
local function showToast(text: string, kind: string?)
	toastToken += 1
	local token = toastToken
	toast.Text = text
	toast.TextColor3 = TOAST_COLORS[kind or "info"] or TOAST_COLORS.info
	toast.TextTransparency = 0
	toast.TextStrokeTransparency = 0.3
	task.delay(2.4, function()
		if token == toastToken then
			TweenService:Create(toast, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end
feedbackRemote.OnClientEvent:Connect(showToast)

local function getHeld(): string?
	local h = player:GetAttribute("HeldItem")
	return if h and h ~= "" then h else nil
end

--------------------------------------------------------------------------
-- Stations: prompt text + billboard
--------------------------------------------------------------------------
type StationView = {
	model: Model,
	prompt: ProximityPrompt?,
	gui: BillboardGui?,
}
local views: { [Model]: StationView } = {}

local function statusText(st): (string, Color3)
	local colors = FoodConfig.StateColors
	local def = FoodConfig.Stations[st.Type]
	if not st.Enabled then
		return "Out of order", colors.Unavailable
	end
	if def.Kind == "Supply" then
		if st.Stock == 0 then
			return "Out of stock", colors.Unavailable
		end
		return if st.Stock and st.Stock > 0 then ("Stock: " .. st.Stock) else "", colors.Available
	elseif st.State == "Cooking" then
		return "Cooking " .. FoodConfig.Name(st.Contents), colors.Cooking
	elseif st.State == "Ready" then
		if def.Kind == "Pass" then
			return #FoodConfig.SplitList(st.Contents) .. " / " .. FoodConfig.PassCapacity .. " waiting", colors.Ready
		end
		local extra = if st.Servings and st.Servings > 0 then " (" .. st.Servings .. " left)" else ""
		return "READY: " .. FoodConfig.Name(st.Output) .. extra, colors.Ready
	elseif st.State == "Loading" then
		local have = #FoodConfig.SplitList(st.Contents)
		return "Assembling " .. have .. " / " .. #def.Ingredients, colors.Loading
	elseif st.State == "Unavailable" then
		return "Unavailable", colors.Unavailable
	end
	if def.Kind == "Cooker" then
		return "Empty", colors.Available
	end
	return "", colors.Available
end

local function refresh(view: StationView)
	-- With streaming on, a station's parts can arrive after the model itself,
	-- so look the prompt and billboard up until they exist.
	view.prompt = view.prompt or view.model:FindFirstChild("FoodPrompt", true) :: ProximityPrompt?
	view.gui = view.gui or view.model:FindFirstChild("StatusGui", true) :: BillboardGui?
	local st = FoodConfig.ReadStation(view.model)
	local held = getHeld()
	if view.prompt then
		local _, text = FoodConfig.Evaluate(st, held)
		view.prompt.ActionText = text
		view.prompt.ObjectText = view.model:GetAttribute("StationLabel") or ""
	end
	if view.gui then
		local title = view.gui:FindFirstChild("Title") :: TextLabel
		local status = view.gui:FindFirstChild("Status") :: TextLabel
		local bar = view.gui:FindFirstChild("Bar") :: Frame
		if title then
			title.Text = view.model:GetAttribute("StationLabel") or ""
		end
		if status then
			local text, color = statusText(st)
			status.Text = text
			status.TextColor3 = color
		end
		if bar then
			bar.Visible = st.State == "Cooking"
		end
	end
end

local function refreshAll()
	for _, view in views do
		refresh(view)
	end
end

local function addStation(model: Instance)
	if not model:IsA("Model") or views[model] then
		return
	end
	local view: StationView = {
		model = model,
		prompt = model:FindFirstChild("FoodPrompt", true) :: ProximityPrompt?,
		gui = model:FindFirstChild("StatusGui", true) :: BillboardGui?,
	}
	views[model] = view
	model.AttributeChanged:Connect(function()
		refresh(view)
	end)
	model.DescendantAdded:Connect(function(d)
		if (d.Name == "FoodPrompt" and not view.prompt) or (d.Name == "StatusGui" and not view.gui) then
			task.defer(refresh, view)
		end
	end)
	refresh(view)
end

local function removeStation(model: Instance)
	views[model :: Model] = nil
end

for _, m in CollectionService:GetTagged("FoodStation") do
	addStation(m)
end
CollectionService:GetInstanceAddedSignal("FoodStation"):Connect(addStation)
CollectionService:GetInstanceRemovedSignal("FoodStation"):Connect(removeStation)

local function onHeldChanged()
	local held = getHeld()
	heldLabel.Visible = held ~= nil
	heldLabel.Text = "Holding: " .. FoodConfig.Name(held)
	refreshAll()
end
player:GetAttributeChangedSignal("HeldItem"):Connect(onHeldChanged)
onHeldChanged()

-- Phase 2: supply stock lives on ReplicatedStorage.Food.Inventory.
task.spawn(function()
	local inventory = FoodFolder:WaitForChild("Inventory")
	inventory.AttributeChanged:Connect(refreshAll)
	refreshAll()
end)

--------------------------------------------------------------------------
-- Countdown bars: 10 updates per second, only for stations that are cooking.
--------------------------------------------------------------------------
task.spawn(function()
	while true do
		local now = Workspace:GetServerTimeNow()
		for _, view in views do
			local model = view.model
			if model:GetAttribute("State") == "Cooking" and view.gui then
				local start = model:GetAttribute("CookStart")
				local duration = model:GetAttribute("CookDuration")
				if start and duration and duration > 0 then
					local t = math.clamp((now - start) / duration, 0, 1)
					local fill = view.gui:FindFirstChild("Bar") and view.gui.Bar:FindFirstChild("Fill")
					if fill then
						(fill :: Frame).Size = UDim2.fromScale(t, 1)
					end
					local status = view.gui:FindFirstChild("Status") :: TextLabel?
					if status then
						local left = math.max(0, math.ceil(duration - (now - start)))
						status.Text = "Cooking " .. FoodConfig.Name(model:GetAttribute("Contents")) .. " - " .. left .. "s"
					end
				end
			end
		end
		task.wait(0.1)
	end
end)
