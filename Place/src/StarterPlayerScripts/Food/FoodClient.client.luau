-- FoodClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Food > FoodClient
--
-- Display only: the server decides everything. This script
--   * sets each station prompt's ActionText from FoodConfig.Evaluate, so the
--     prompt always says what will happen with what you're holding
--     ("Add Raw Beef Patty", "Take French Fries", "Fryer A full", ...)
--   * draws each station's status billboard (slots, contents, countdown bar)
--   * shows what you're carrying (2x Jobi Burger, a box's contents) and the
--     server's feedback messages
--   * Throwing: hold the Throw action (Space / gamepad R1 / THROW button on
--     touch) to show the arc the item will fly (FoodConfig.SolveThrow, the
--     same maths the server uses; no bounce shown), release to send
--     Remotes.ThrowRequest with the camera direction.
-- Interaction itself is Roblox's ProximityPrompt: E on keyboard, ButtonX on
-- gamepad, tap on mobile.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local DeliveryConfig = require(FoodFolder:WaitForChild("DeliveryConfig"))
local remotes = FoodFolder:WaitForChild("Remotes")
local feedbackRemote = remotes:WaitForChild("FoodFeedback") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

--------------------------------------------------------------------------
-- HUD: held item + throw hint + feedback toast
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
heldLabel.Size = UDim2.fromOffset(420, 26)
heldLabel.AutomaticSize = Enum.AutomaticSize.Y
heldLabel.TextWrapped = true
heldLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
heldLabel.BackgroundTransparency = 0.5
heldLabel.TextColor3 = Color3.fromRGB(240, 236, 228)
heldLabel.Font = Enum.Font.GothamMedium
heldLabel.TextSize = 16
heldLabel.Visible = false
heldLabel.Parent = gui
Instance.new("UICorner", heldLabel).CornerRadius = UDim.new(0, 6)
local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 4)
pad.PaddingBottom = UDim.new(0, 4)
pad.Parent = heldLabel

local hint = Instance.new("TextLabel")
hint.Name = "ThrowHint"
hint.AnchorPoint = Vector2.new(0.5, 1)
hint.Position = UDim2.new(0.5, 0, 1, -22)
hint.Size = UDim2.fromOffset(420, 18)
hint.BackgroundTransparency = 1
hint.TextColor3 = Color3.fromRGB(190, 186, 178)
hint.TextStrokeTransparency = 0.6
hint.Font = Enum.Font.Gotham
hint.TextSize = 13
hint.Visible = false
hint.Parent = gui

local toast = Instance.new("TextLabel")
toast.Name = "Toast"
toast.AnchorPoint = Vector2.new(0.5, 1)
toast.Position = UDim2.new(0.5, 0, 1, -84)
toast.Size = UDim2.fromOffset(520, 30)
toast.BackgroundTransparency = 1
toast.TextColor3 = Color3.fromRGB(240, 236, 228)
toast.Font = Enum.Font.GothamBold
toast.TextSize = 18
toast.TextTransparency = 1
toast.TextStrokeTransparency = 1
toast.Text = ""
toast.Parent = gui

-- Touch: on-screen THROW button (keyboard / gamepad use the bindings below).
local throwButton = Instance.new("TextButton")
throwButton.Name = "ThrowButton"
throwButton.AnchorPoint = Vector2.new(1, 1)
throwButton.Position = UDim2.new(1, -24, 1, -170)
throwButton.Size = UDim2.fromOffset(78, 78)
throwButton.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
throwButton.BackgroundTransparency = 0.45
throwButton.TextColor3 = Color3.fromRGB(240, 236, 228)
throwButton.Font = Enum.Font.GothamBold
throwButton.TextSize = 15
throwButton.Text = "THROW"
throwButton.Visible = false
throwButton.Parent = gui
Instance.new("UICorner", throwButton).CornerRadius = UDim.new(1, 0)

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

local function getHeld(): (string?, number)
	local h = player:GetAttribute("HeldItem")
	if not h or h == "" then
		return nil, 0
	end
	return h, player:GetAttribute("HeldCount") or 1
end

--------------------------------------------------------------------------
-- Throw input (Input Action System)
--------------------------------------------------------------------------
local throwRemote = remotes:WaitForChild("ThrowRequest", 30) :: RemoteEvent?

-- Arc preview: a row of small glowing dots along the flight path, up to the
-- first thing it would hit (plus a ring where it lands). Client-only parts.
local ARC_DOTS = 90
local ARC_STEP = 1 / 60
local arcFolder = Instance.new("Folder")
arcFolder.Name = "ThrowArc"
local arcDots: { BasePart } = {}
for i = 1, ARC_DOTS do
	local d = Instance.new("Part")
	d.Name = "Dot"
	d.Shape = Enum.PartType.Ball
	d.Size = Vector3.one * 0.18
	d.Anchored = true
	d.CanCollide = false
	d.CanQuery = false
	d.CanTouch = false
	d.CastShadow = false
	d.Material = Enum.Material.Neon
	d.Color = Color3.fromRGB(255, 214, 92)
	d.Transparency = 1
	d.Parent = arcFolder
	arcDots[i] = d
end
local arcRing = Instance.new("Part")
arcRing.Name = "Landing"
arcRing.Shape = Enum.PartType.Cylinder
arcRing.Size = Vector3.new(0.05, 1.1, 1.1)
arcRing.Anchored = true
arcRing.CanCollide = false
arcRing.CanQuery = false
arcRing.CanTouch = false
arcRing.CastShadow = false
arcRing.Material = Enum.Material.Neon
arcRing.Color = Color3.fromRGB(255, 214, 92)
arcRing.Transparency = 1
arcRing.Parent = arcFolder
arcFolder.Parent = Workspace

local aiming = false
local arcConn: RBXScriptConnection? = nil

local function hideArc()
	for _, d in arcDots do
		d.Transparency = 1
	end
	arcRing.Transparency = 1
end

local function arcExclude(): { Instance }
	local list: { Instance } = { arcFolder }
	if player.Character then
		table.insert(list, player.Character)
	end
	for _, name in { "ThrownFood", "CarriedFood" } do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(list, f)
		end
	end
	for _, z in CollectionService:GetTagged("FoodCatchZone") do
		table.insert(list, z)
	end
	for _, m in CollectionService:GetTagged("DeliveryBox") do
		if m:GetAttribute("CarriedBy") == player.UserId then
			table.insert(list, m)
		end
	end
	return list
end

local function drawArc()
	local held = getHeld()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cam = Workspace.CurrentCamera
	if not held or not root or not cam then
		hideArc()
		return
	end
	local exclude = arcExclude()
	local pos, vel = FoodConfig.SolveThrow(root.CFrame, root.AssemblyLinearVelocity, cam.CFrame.LookVector, held, exclude)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	local g = Vector3.new(0, -Workspace.Gravity, 0)
	-- The first dot sits on the held food (bottom right), where it leaves from.
	arcDots[1].Position = pos
	arcDots[1].Transparency = 0.15
	local shown = 1
	local landed: RaycastResult? = nil
	for i = 1, ARC_DOTS * 2 do
		local nextPos = pos + vel * ARC_STEP + g * (0.5 * ARC_STEP * ARC_STEP)
		local hit = Workspace:Raycast(pos, nextPos - pos, params)
		if hit then
			landed = hit
			break
		end
		vel += g * ARC_STEP
		pos = nextPos
		if shown < ARC_DOTS then
			shown += 1
			local d = arcDots[shown]
			d.Position = pos
			d.Transparency = 0.15 + 0.6 * (shown / ARC_DOTS)
		end
	end
	for i = shown + 1, ARC_DOTS do
		arcDots[i].Transparency = 1
	end
	if landed then
		local n = landed.Normal
		arcRing.CFrame = CFrame.lookAt(landed.Position + n * 0.04, landed.Position + n * 2) * CFrame.Angles(0, math.rad(90), 0)
		arcRing.Transparency = 0.25
	else
		arcRing.Transparency = 1
	end
end

local function stopAim()
	aiming = false
	if arcConn then
		arcConn:Disconnect()
		arcConn = nil
	end
	hideArc()
end

local function startAim()
	local held = getHeld()
	if not held or not FoodConfig.CanThrow(held) or aiming or player:GetAttribute("Incapacitated") then
		return
	end
	aiming = true
	arcConn = RunService.RenderStepped:Connect(drawArc)
end

local function releaseThrow()
	if not aiming then
		return
	end
	stopAim()
	local held = getHeld()
	if not held or not throwRemote then
		return
	end
	local cam = Workspace.CurrentCamera
	throwRemote:FireServer(if cam then cam.CFrame.LookVector else nil)
end

local context = Instance.new("InputContext")
context.Name = "FoodControls"
local throwAction = Instance.new("InputAction")
throwAction.Name = "Throw"
throwAction.Type = Enum.InputActionType.Bool
throwAction.Parent = context
for name, key in { Keyboard = Enum.KeyCode.Space, Gamepad = Enum.KeyCode.ButtonR1 } do
	local binding = Instance.new("InputBinding")
	binding.Name = name
	binding.KeyCode = key
	binding.Parent = throwAction
end
local touchBinding = Instance.new("InputBinding")
touchBinding.Name = "Touch"
touchBinding.UIButton = throwButton
touchBinding.Parent = throwAction
-- Above the player controller's context (priority 2000, sinks input),
-- which also binds Space to Jump; jumping is off, so Space would otherwise
-- never reach Throw. Not sinking, so nothing else loses its input.
context.Priority = 2500
context.Sink = false
context.Parent = player:WaitForChild("PlayerScripts")
throwAction.Pressed:Connect(startAim)
throwAction.Released:Connect(releaseThrow)

--------------------------------------------------------------------------
-- Stations: prompt text + billboard
--------------------------------------------------------------------------
type StationView = {
	model: Model,
	prompt: ProximityPrompt?,
	gui: BillboardGui?,
}
local views: { [Model]: StationView } = {}

local function slotText(st, def): (string, Color3)
	local colors = FoodConfig.StateColors
	local sum = FoodConfig.SlotSummary(st.Slots or {})
	local parts = {}
	if sum.Ready > 0 then
		table.insert(parts, sum.Ready .. " ready")
	end
	if sum.Cooking > 0 then
		table.insert(parts, sum.Cooking .. (if def.Kind == "Dispenser" then " filling" else " cooking"))
	end
	table.insert(parts, sum.Empty .. "/" .. def.Slots .. " free")
	local color = if sum.Ready > 0 then colors.Ready elseif sum.Cooking > 0 then colors.Cooking else colors.Available
	return table.concat(parts, "  "), color
end

local function statusText(st): (string, Color3)
	local colors = FoodConfig.StateColors
	local def = FoodConfig.Stations[st.Type]
	if not def then
		return "", colors.Available
	end
	if not st.Enabled then
		return "Out of order", colors.Unavailable
	end
	if def.Kind == "Supply" then
		if st.Stock == 0 then
			return "Out of stock", colors.Unavailable
		end
		return if st.Stock and st.Stock > 0 then ("Stock: " .. st.Stock) else "", colors.Available
	elseif def.Kind == "Cooker" or def.Kind == "Dispenser" then
		local short = FoodConfig.MissingSupply(st.Type)
		local text, color = slotText(st, def)
		if short then
			return "No " .. FoodConfig.Name(short) .. " stock!  " .. text, colors.Unavailable
		end
		return text, color
	elseif def.Kind == "Pass" then
		local n = #FoodConfig.SplitList(st.Contents)
		return n .. " / " .. FoodConfig.PassCapacity .. " waiting", if n > 0 then colors.Ready else colors.Available
	elseif def.Kind == "Assembly" then
		if st.State == "Ready" then
			return "READY: " .. FoodConfig.Name(st.Output), colors.Ready
		end
		local have = #FoodConfig.SplitList(st.Contents)
		if have > 0 then
			return "Burger " .. have .. " / " .. #def.Ingredients, colors.Loading
		end
		return "Bun, patty, cheese, sauce", colors.Available
	end
	return "", colors.Available
end

local function refresh(view: StationView)
	-- With streaming on, a station's parts can arrive after the model itself,
	-- so look the prompt and billboard up until they exist.
	view.prompt = view.prompt or view.model:FindFirstChild("FoodPrompt", true) :: ProximityPrompt?
	view.gui = view.gui or view.model:FindFirstChild("StatusGui", true) :: BillboardGui?
	local st = FoodConfig.ReadStation(view.model)
	local held, count = getHeld()
	if view.prompt then
		local _, text = FoodConfig.Evaluate(st, held, count)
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
			bar.Visible = st.Slots ~= nil and FoodConfig.SlotSummary(st.Slots).Cooking > 0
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

--------------------------------------------------------------------------
-- Held item label + throw hint
--------------------------------------------------------------------------
local function heldBoxContents(): string?
	local id = player:GetAttribute("HeldBoxId")
	if not id then
		return nil
	end
	for _, m in CollectionService:GetTagged("DeliveryBox") do
		if m:GetAttribute("BoxId") == id then
			return DeliveryConfig.Describe(m:GetAttribute("Remaining"))
		end
	end
	return nil
end

local function onHeldChanged()
	local held, count = getHeld()
	heldLabel.Visible = held ~= nil
	hint.Visible = held ~= nil
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	throwButton.Visible = touch and held ~= nil and FoodConfig.CanThrow(held)
	if not held and aiming then
		stopAim()
	end
	if held == "DeliveryBox" then
		local inside = heldBoxContents()
		heldLabel.Text = "Holding: Delivery box" .. (if inside then " (" .. inside .. ")" else "")
		hint.Text = "Hold SPACE to aim, release to throw the box"
	elseif held then
		heldLabel.Text = "Holding: " .. FoodConfig.NameCount(held, count) .. (if count < FoodConfig.MaxStack(held) then "  (room for 1 more)" else "")
		hint.Text = "Hold SPACE to aim, release to throw one (aim higher = farther)"
	end
	throwButton.Text = "THROW"
	refreshAll()
end
player:GetAttributeChangedSignal("HeldItem"):Connect(onHeldChanged)
player:GetAttributeChangedSignal("HeldCount"):Connect(onHeldChanged)
player:GetAttributeChangedSignal("HeldBoxId"):Connect(onHeldChanged)
onHeldChanged()
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(onHeldChanged)

-- A carried box's contents change as shelves are stocked.
CollectionService:GetInstanceAddedSignal("DeliveryBox"):Connect(function(m)
	m:GetAttributeChangedSignal("Remaining"):Connect(function()
		if m:GetAttribute("BoxId") == player:GetAttribute("HeldBoxId") then
			onHeldChanged()
		end
	end)
end)
for _, m in CollectionService:GetTagged("DeliveryBox") do
	m:GetAttributeChangedSignal("Remaining"):Connect(function()
		if m:GetAttribute("BoxId") == player:GetAttribute("HeldBoxId") then
			onHeldChanged()
		end
	end)
end

-- Phase 2: supply stock lives on ReplicatedStorage.Food.Inventory.
task.spawn(function()
	local inventory = FoodFolder:WaitForChild("Inventory")
	inventory.AttributeChanged:Connect(refreshAll)
	refreshAll()
end)

--------------------------------------------------------------------------
-- Countdown bars: 10 updates per second, only for stations that are cooking.
-- The bar and the seconds show the slot that will be ready first.
--------------------------------------------------------------------------
task.spawn(function()
	while true do
		local now = Workspace:GetServerTimeNow()
		for _, view in views do
			local model = view.model
			local state = model:GetAttribute("State")
			if (state == "Cooking" or state == "Ready") and view.gui then
				local st = FoodConfig.ReadStation(model)
				local soonest, frac
				for _, s in st.Slots or {} do
					if s.State == "Cooking" and s.Start and s.Duration and s.Duration > 0 then
						local left = s.Duration - (now - s.Start)
						if not soonest or left < soonest then
							soonest = left
							frac = math.clamp((now - s.Start) / s.Duration, 0, 1)
						end
					end
				end
				if soonest then
					local fill = view.gui:FindFirstChild("Bar") and view.gui.Bar:FindFirstChild("Fill")
					if fill then
						(fill :: Frame).Size = UDim2.fromScale(frac, 1)
					end
					local status = view.gui:FindFirstChild("Status") :: TextLabel?
					if status then
						local text = statusText(st)
						status.Text = text .. "  (" .. math.max(0, math.ceil(soonest)) .. "s)"
					end
				end
			end
		end
		task.wait(0.1)
	end
end)
