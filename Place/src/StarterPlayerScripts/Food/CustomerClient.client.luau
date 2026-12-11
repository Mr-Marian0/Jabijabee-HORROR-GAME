-- CustomerClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > Food > CustomerClient
--
-- Phase 3, display only (the server decides everything):
--   * top bar: Day, shift clock / break, customers 5/7, unhappy 1/3, earnings
--   * order panel (left): one row per table: table number, payment, patience
--     bar, each product delivered/required
--   * big centre message when a day is survived or the shift fails
--   * table prompt text ("Serve Burger", "Collect $9", ...)
-- The carried product is already shown by FoodClient ("Holding: ...").

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local CustomerConfig = require(FoodFolder:WaitForChild("CustomerConfig"))
local shift = FoodFolder:WaitForChild("Shift")
local ordersFolder = FoodFolder:WaitForChild("Orders")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local TEXT = Color3.fromRGB(240, 236, 228)
local DIM = Color3.fromRGB(170, 166, 158)
local GOOD = Color3.fromRGB(130, 220, 130)
local WARN = Color3.fromRGB(250, 210, 90)
local BAD = Color3.fromRGB(250, 90, 80)

--------------------------------------------------------------------------
-- GUI
--------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "CustomerHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 5
gui.IgnoreGuiInset = false
local scale = Instance.new("UIScale")
scale.Parent = gui

local function label(parent, name, size, pos, textSize, color, font)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Font = font or Enum.Font.GothamMedium
	l.TextSize = textSize
	l.TextColor3 = color or TEXT
	l.TextStrokeTransparency = 0.6
	l.Parent = parent
	return l
end

-- Top bar
local top = Instance.new("Frame")
top.Name = "ShiftBar"
top.AnchorPoint = Vector2.new(0.5, 0)
top.Position = UDim2.new(0.5, 0, 0, 8)
top.Size = UDim2.fromOffset(340, 50)
top.BackgroundColor3 = Color3.new(0, 0, 0)
top.BackgroundTransparency = 0.55
top.Parent = gui
Instance.new("UICorner", top).CornerRadius = UDim.new(0, 8)
local clock = label(top, "Clock", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 2), 20, TEXT, Enum.Font.GothamBold)
local stats = label(top, "Stats", UDim2.new(1, 0, 0, 18), UDim2.fromOffset(0, 28), 14, DIM)
stats.RichText = true

-- Order panel
local panel = Instance.new("Frame")
panel.Name = "Orders"
panel.Position = UDim2.fromOffset(12, 70)
panel.Size = UDim2.fromOffset(250, 0)
panel.AutomaticSize = Enum.AutomaticSize.Y
panel.BackgroundTransparency = 1
panel.Parent = gui
local list = Instance.new("UIListLayout")
list.Padding = UDim.new(0, 4)
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Parent = panel

-- Centre message
local banner = label(gui, "Banner", UDim2.fromOffset(600, 90), UDim2.new(0.5, -300, 0.35, 0), 34, TEXT, Enum.Font.GothamBold)
banner.TextWrapped = true
banner.Visible = false

gui.Parent = playerGui

local function rescale()
	local cam = Workspace.CurrentCamera
	local w = if cam then cam.ViewportSize.X else 1200
	scale.Scale = if w < 700 then 0.72 elseif w < 1000 then 0.85 else 1
end
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
end
rescale()

--------------------------------------------------------------------------
-- Top bar + banner
--------------------------------------------------------------------------
local function mmss(sec: number): string
	sec = math.max(0, math.floor(sec or 0))
	return string.format("%d:%02d", sec // 60, sec % 60)
end

local function updateShift()
	local phase = shift:GetAttribute("Phase") or "Waiting"
	local day, days = shift:GetAttribute("Day") or 1, shift:GetAttribute("Days") or 6
	if phase == "Break" then
		clock.Text = string.format("DAY %d/%d   BREAK %s", day, days, mmss(shift:GetAttribute("BreakLeft")))
		clock.TextColor3 = WARN
	else
		clock.Text = string.format("DAY %d/%d   %s", day, days, mmss(shift:GetAttribute("TimeLeft")))
		clock.TextColor3 = TEXT
	end
	local unhappy, limit = shift:GetAttribute("Dissatisfied") or 0, shift:GetAttribute("DissatisfiedLimit") or 3
	local unhappyColor = if unhappy >= limit - 1 and unhappy > 0 then "#fa5a50" elseif unhappy > 0 then "#fad25a" else "#aaa69e"
	stats.Text = string.format(
		'Customers %d/%d   <font color="%s">Unhappy %d/%d</font>   $%d',
		shift:GetAttribute("Customers") or 0,
		shift:GetAttribute("MaxCustomers") or CustomerConfig.MaxCustomers,
		unhappyColor,
		unhappy,
		limit,
		shift:GetAttribute("Earnings") or 0
	)
	if phase == "Failed" then
		banner.Visible = true
		banner.TextColor3 = BAD
		banner.Text = "SHIFT FAILED\n" .. (shift:GetAttribute("FailReason") or "")
	elseif phase == "DayComplete" then
		banner.Visible = true
		banner.TextColor3 = GOOD
		banner.Text = "DAY " .. day .. " SURVIVED\nEarned $" .. (shift:GetAttribute("DayEarnings") or 0)
	elseif phase == "Survived" then
		banner.Visible = true
		banner.TextColor3 = GOOD
		banner.Text = "YOU SURVIVED ALL " .. days .. " NIGHTS"
	else
		banner.Visible = false
	end
end
shift.AttributeChanged:Connect(updateShift)
updateShift()

--------------------------------------------------------------------------
-- Order rows
--------------------------------------------------------------------------
local rows: { [Instance]: Frame } = {}

local function makeRow(order: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = order.Name
	f.Size = UDim2.new(1, 0, 0, 52)
	f.BackgroundColor3 = Color3.new(0, 0, 0)
	f.BackgroundTransparency = 0.5
	Instance.new("UICorner", f).CornerRadius = UDim.new(0, 6)
	local head = label(f, "Head", UDim2.new(1, -12, 0, 18), UDim2.fromOffset(8, 3), 14, TEXT, Enum.Font.GothamBold)
	head.TextXAlignment = Enum.TextXAlignment.Left
	local items = label(f, "Items", UDim2.new(1, -12, 0, 16), UDim2.fromOffset(8, 22), 13, TEXT)
	items.TextXAlignment = Enum.TextXAlignment.Left
	items.RichText = true
	local barBack = Instance.new("Frame")
	barBack.Name = "BarBack"
	barBack.Position = UDim2.fromOffset(8, 42)
	barBack.Size = UDim2.new(1, -16, 0, 5)
	barBack.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
	barBack.BorderSizePixel = 0
	barBack.Parent = f
	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.Size = UDim2.fromScale(1, 1)
	bar.BorderSizePixel = 0
	bar.Parent = barBack
	f.Parent = panel
	return f
end

local STATUS_TEXT = {
	Pending = "ordering...",
	Preparing = "waiting",
	ReadyForDelivery = "food ready",
	PartiallyDelivered = "part served",
	Completed = "done",
	Failed = "left",
}

local function updateRow(order: Instance)
	local status = order:GetAttribute("Status")
	local cashLeft = status == "Completed" and order:GetAttribute("Payment") == "Cash" and not order:GetAttribute("Paid")
	local show = (status ~= "Completed" and status ~= "Failed") or cashLeft
	local row = rows[order]
	if not show then
		if row then
			row:Destroy()
			rows[order] = nil
		end
		return
	end
	row = row or makeRow(order)
	rows[order] = row
	local pay = if order:GetAttribute("Payment") == "Cash" then "Cash" else "Online"
	local patience, max = order:GetAttribute("Patience") or 0, order:GetAttribute("PatienceMax") or 1
	local frac = math.clamp(patience / math.max(1, max), 0, 1)
	local head = row:FindFirstChild("Head") :: TextLabel
	local items = row:FindFirstChild("Items") :: TextLabel
	local bar = row:FindFirstChild("BarBack"):FindFirstChild("Bar") :: Frame
	if cashLeft then
		head.Text = string.format("Table %d   Cash $%d on table", order:GetAttribute("TableNumber"), order:GetAttribute("Total"))
		head.TextColor3 = GOOD
		items.Text = "Collect it at the table"
		bar.Size = UDim2.fromScale(0, 1)
		row.LayoutOrder = 10000 + order:GetAttribute("OrderId")
		return
	end
	head.TextColor3 = TEXT
	head.Text = string.format("Table %d   %s   %s  (%s)", order:GetAttribute("TableNumber"), pay, STATUS_TEXT[status] or status, order:GetAttribute("Personality") or "")
	local req = CustomerConfig.Decode(order:GetAttribute("Required"))
	local del = CustomerConfig.Decode(order:GetAttribute("Delivered"))
	local parts = {}
	for _, p in CustomerConfig.Products do
		local n = req[p.Item]
		if n then
			local d = del[p.Item] or 0
			local color = if d >= n then "#82dc82" else "#f0ece4"
			table.insert(parts, string.format('<font color="%s">%s %d/%d</font>', color, p.Short, d, n))
		end
	end
	items.Text = table.concat(parts, "   ")
	bar.Size = UDim2.fromScale(if status == "Pending" then 1 else frac, 1)
	bar.BackgroundColor3 = if frac > 0.5 then GOOD elseif frac > 0.25 then WARN else BAD
	-- Most urgent first; customers still ordering go last.
	row.LayoutOrder = if status == "Pending" then 5000 + order:GetAttribute("OrderId") else math.floor(patience)
end

--------------------------------------------------------------------------
-- Table prompts
--------------------------------------------------------------------------
local function orderForTable(t: Instance): Instance?
	local id = t:GetAttribute("OrderId")
	if not id or id == 0 then
		return nil
	end
	return ordersFolder:FindFirstChild("Order_" .. id)
end

local function refreshPrompts()
	local h = player:GetAttribute("HeldItem")
	if h == "" then
		h = nil
	end
	for _, t in CollectionService:GetTagged("CustomerTable") do
		local prompt = t:FindFirstChild("TablePrompt", true) :: ProximityPrompt?
		if prompt then
			local order = orderForTable(t)
			local snap = if order
				then { Status = order:GetAttribute("Status"), Required = order:GetAttribute("Required"), Delivered = order:GetAttribute("Delivered") }
				else nil
			local _, text = CustomerConfig.EvaluateTable(snap, t:GetAttribute("Cash") or 0, h)
			prompt.ActionText = text
			prompt.ObjectText = "Table " .. (t:GetAttribute("TableNumber") or "")
		end
	end
end

--------------------------------------------------------------------------
-- Change tracking (event driven; refresh is deferred and batched)
--------------------------------------------------------------------------
local dirty: { [Instance]: boolean } = {}
local pending = false
local function flush()
	pending = false
	for order in dirty do
		if order.Parent == ordersFolder then
			updateRow(order)
		end
	end
	table.clear(dirty)
	refreshPrompts()
end
local function mark(order: Instance?)
	if order then
		dirty[order] = true
	end
	if not pending then
		pending = true
		task.defer(flush)
	end
end

local conns: { [Instance]: RBXScriptConnection } = {}
local function addOrder(order: Instance)
	conns[order] = order.AttributeChanged:Connect(function()
		mark(order)
	end)
	mark(order)
end
local function removeOrder(order: Instance)
	if conns[order] then
		conns[order]:Disconnect()
		conns[order] = nil
	end
	if rows[order] then
		rows[order]:Destroy()
		rows[order] = nil
	end
	mark(nil)
end
for _, o in ordersFolder:GetChildren() do
	addOrder(o)
end
ordersFolder.ChildAdded:Connect(addOrder)
ordersFolder.ChildRemoved:Connect(removeOrder)

local tableConns: { [Instance]: RBXScriptConnection } = {}
local function watchTable(t: Instance)
	if tableConns[t] then
		return
	end
	tableConns[t] = t.AttributeChanged:Connect(function()
		mark(nil)
	end)
	-- Streaming: the prompt can arrive after the table model.
	t.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") then
			mark(nil)
		end
	end)
	mark(nil)
end
for _, t in CollectionService:GetTagged("CustomerTable") do
	watchTable(t)
end
CollectionService:GetInstanceAddedSignal("CustomerTable"):Connect(watchTable)
CollectionService:GetInstanceRemovedSignal("CustomerTable"):Connect(function(t)
	if tableConns[t] then
		tableConns[t]:Disconnect()
		tableConns[t] = nil
	end
end)
player:GetAttributeChangedSignal("HeldItem"):Connect(function()
	mark(nil)
end)
