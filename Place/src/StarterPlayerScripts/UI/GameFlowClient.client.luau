-- GameFlowClient (LocalScript)
-- Location: StarterPlayer > StarterPlayerScripts > UI > GameFlowClient
--
-- Phase 5: everything around the shift itself.
--   1. Main menu: black background, title and buttons on the left side.
--   2. Intro: black screen, story lines fade in and out; the last line,
--      "Something is inside the restaurant", appears instantly.
--   3. Tutorial: an arrow and a highlight point at each control, icon and
--      bar with what it's for, ending on Jabijabi's eye icon ("Don't let him
--      approach!") and "Goodluck!".
--   4. Then Remotes.StartShift tells ShiftService to begin Day 1.
--   5. Surviving the last day: "Thank you for playing the DEMO!", then
--      back to the main menu.
-- While any of these is up, the player can't move or interact, and the
-- mouse cursor is free (LocalPlayer attribute "UIBlocking").

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local shift = FoodFolder:WaitForChild("Shift")
local startRemote = FoodFolder:WaitForChild("Remotes"):WaitForChild("StartShift") :: RemoteEvent
local controls = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("PlayerControls") :: InputContext

local TITLE = "JOBIJOBEE"
local SUBTITLE = "THE FINAL SHIFT"

local INTRO = {
	"You're hired as a Jobijobee night-shift crew member. Your job seems normal at first...",
	"Prepare burgers and fried chicken.",
	"Serve customers.",
	"Refill supplies.",
	"But there's one problem....",
}
local INTRO_LAST = "Something is inside the restaurant."

local RED = Color3.fromRGB(200, 30, 36)
local CREAM = Color3.fromRGB(240, 232, 220)
local DIM = Color3.fromRGB(150, 140, 132)

--------------------------------------------------------------------------
-- Blocking: no movement, no prompts, free cursor
--------------------------------------------------------------------------
local blocking = false
local function setBlocking(on: boolean)
	blocking = on
	player:SetAttribute("UIBlocking", on or nil)
	controls.Enabled = not on
	ProximityPromptService.Enabled = not on
end
-- The player controller turns its controls on when it starts; keep them off
-- while a menu is up.
controls:GetPropertyChangedSignal("Enabled"):Connect(function()
	if blocking and controls.Enabled then
		controls.Enabled = false
	end
end)
-- Same for prompts (JabijabiClient re-enables them when the character spawns).
ProximityPromptService:GetPropertyChangedSignal("Enabled"):Connect(function()
	if blocking and ProximityPromptService.Enabled then
		ProximityPromptService.Enabled = false
	end
end)

--------------------------------------------------------------------------
-- UI scaffolding
--------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "GameFlow"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local function label(parent: Instance, text: string, size: number, font: Enum.Font?, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.Font = font or Enum.Font.GothamMedium
	l.TextColor3 = color or CREAM
	l.TextWrapped = true
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, order: number): TextButton
	local b = Instance.new("TextButton")
	b.LayoutOrder = order
	b.Size = UDim2.fromOffset(260, 52)
	b.BackgroundColor3 = Color3.fromRGB(26, 18, 18)
	b.AutoButtonColor = true
	b.Text = text
	b.Font = Enum.Font.GothamBold
	b.TextSize = 22
	b.TextColor3 = CREAM
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.Modal = true -- frees the mouse even in first person
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 18)
	pad.Parent = b
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(90, 30, 30)
	stroke.Parent = b
	b.MouseEnter:Connect(function()
		stroke.Color = RED
	end)
	b.MouseLeave:Connect(function()
		stroke.Color = Color3.fromRGB(90, 30, 30)
	end)
	b.Parent = parent
	return b
end

local function fade(inst: GuiObject, prop: string, goal: number, t: number)
	local tw = TweenService:Create(inst, TweenInfo.new(t, Enum.EasingStyle.Sine), { [prop] = goal })
	tw:Play()
	return tw
end

--------------------------------------------------------------------------
-- Main menu
--------------------------------------------------------------------------
local menu = Instance.new("Frame")
menu.Name = "MainMenu"
menu.Size = UDim2.fromScale(1, 1)
menu.BackgroundColor3 = Color3.new(0, 0, 0)
menu.BorderSizePixel = 0
menu.Visible = false
menu.Parent = gui

local side = Instance.new("Frame")
side.Name = "Side"
side.BackgroundTransparency = 1
side.Position = UDim2.new(0, 64, 0.5, -170)
side.Size = UDim2.fromOffset(420, 420)
side.Parent = menu
local sideList = Instance.new("UIListLayout")
sideList.Padding = UDim.new(0, 12)
sideList.SortOrder = Enum.SortOrder.LayoutOrder
sideList.Parent = side

local title = label(side, TITLE, 64, Enum.Font.GothamBlack, RED)
title.LayoutOrder = 1
title.Size = UDim2.fromOffset(420, 70)
title.TextXAlignment = Enum.TextXAlignment.Left
local sub = label(side, SUBTITLE, 22, Enum.Font.GothamBold, CREAM)
sub.LayoutOrder = 2
sub.Size = UDim2.fromOffset(420, 30)
sub.TextXAlignment = Enum.TextXAlignment.Left
local gap = Instance.new("Frame")
gap.LayoutOrder = 3
gap.BackgroundTransparency = 1
gap.Size = UDim2.fromOffset(10, 30)
gap.Parent = side

local playButton = button(side, "PLAY", 4)
playButton.Name = "Play"
local controlsButton = button(side, "CONTROLS", 5)
controlsButton.Name = "Controls"

local controlsPanel = Instance.new("Frame")
controlsPanel.Name = "ControlsPanel"
controlsPanel.AnchorPoint = Vector2.new(1, 0.5)
controlsPanel.Position = UDim2.new(1, -64, 0.5, 0)
controlsPanel.Size = UDim2.fromOffset(420, 300)
controlsPanel.BackgroundColor3 = Color3.fromRGB(16, 12, 12)
controlsPanel.Visible = false
controlsPanel.Parent = menu
Instance.new("UICorner", controlsPanel).CornerRadius = UDim.new(0, 8)
local CONTROLS_TEXT = table.concat({
	"<b>Move</b>  W A S D",
	"<b>Look</b>  Mouse",
	"<b>Run</b>  Hold Shift",
	"<b>Use / take / place</b>  E",
	"<b>Pick up thrown items</b>  F",
	"<b>Aim and throw</b>  Hold Space, release to throw",
}, "\n")
local controlsText = label(controlsPanel, CONTROLS_TEXT, 19, Enum.Font.Gotham, CREAM)
controlsText.RichText = true
controlsText.Position = UDim2.fromOffset(24, 20)
controlsText.Size = UDim2.new(1, -48, 1, -40)
controlsText.TextXAlignment = Enum.TextXAlignment.Left
controlsText.TextYAlignment = Enum.TextYAlignment.Top
controlsText.LineHeight = 1.5

local version = label(menu, "DEMO", 14, Enum.Font.Gotham, DIM)
version.AnchorPoint = Vector2.new(0, 1)
version.Position = UDim2.new(0, 64, 1, -24)
version.Size = UDim2.fromOffset(200, 20)
version.TextXAlignment = Enum.TextXAlignment.Left

controlsButton.Activated:Connect(function()
	controlsPanel.Visible = not controlsPanel.Visible
end)

--------------------------------------------------------------------------
-- Intro (black screen, fading lines)
--------------------------------------------------------------------------
local black = Instance.new("Frame")
black.Name = "Black"
black.Size = UDim2.fromScale(1, 1)
black.BackgroundColor3 = Color3.new(0, 0, 0)
black.BorderSizePixel = 0
black.Visible = false
black.ZIndex = 5
black.Parent = gui

local story = label(black, "", 30, Enum.Font.GothamMedium, CREAM)
story.Name = "Story"
story.AnchorPoint = Vector2.new(0.5, 0.5)
story.Position = UDim2.fromScale(0.5, 0.5)
story.Size = UDim2.new(0.7, 0, 0, 160)
story.TextTransparency = 1
story.ZIndex = 6

local skip = Instance.new("TextButton")
skip.Name = "Skip"
skip.AnchorPoint = Vector2.new(1, 1)
skip.Position = UDim2.new(1, -32, 1, -28)
skip.Size = UDim2.fromOffset(120, 36)
skip.BackgroundTransparency = 1
skip.Text = "SKIP  >>"
skip.Font = Enum.Font.GothamBold
skip.TextSize = 16
skip.TextColor3 = DIM
skip.Modal = true
skip.ZIndex = 7
skip.Parent = black

local skipped = false
skip.Activated:Connect(function()
	skipped = true
end)

-- Waits `t` seconds, returning early (true) if the player skipped.
local function waitOrSkip(t: number): boolean
	local t0 = os.clock()
	while os.clock() - t0 < t do
		if skipped then
			return true
		end
		task.wait(0.05)
	end
	return skipped
end

local function playIntro()
	skipped = false
	black.Visible = true
	black.BackgroundTransparency = 0
	story.TextColor3 = CREAM
	story.TextSize = 30
	for _, line in INTRO do
		story.Text = line
		story.TextTransparency = 1
		fade(story, "TextTransparency", 0, 1)
		if waitOrSkip(1 + 2.4) then
			break
		end
		fade(story, "TextTransparency", 1, 1)
		if waitOrSkip(1.3) then
			break
		end
	end
	if not skipped then
		-- No fade: it's just there.
		story.Text = INTRO_LAST
		story.TextColor3 = RED
		story.TextSize = 38
		story.TextTransparency = 0
		waitOrSkip(2.8)
	end
	story.TextTransparency = 1
end

--------------------------------------------------------------------------
-- Tutorial: highlight + arrow + caption per HUD element
--------------------------------------------------------------------------
local tut = Instance.new("Frame")
tut.Name = "Tutorial"
tut.Size = UDim2.fromScale(1, 1)
tut.BackgroundColor3 = Color3.new(0, 0, 0)
tut.BackgroundTransparency = 0.5
tut.BorderSizePixel = 0
tut.Visible = false
tut.ZIndex = 10
tut.Parent = gui

local highlight = Instance.new("Frame")
highlight.Name = "Highlight"
highlight.BackgroundTransparency = 1
highlight.ZIndex = 11
highlight.Parent = tut
local hlStroke = Instance.new("UIStroke")
hlStroke.Color = Color3.fromRGB(255, 200, 60)
hlStroke.Thickness = 3
hlStroke.Parent = highlight
Instance.new("UICorner", highlight).CornerRadius = UDim.new(0, 8)

-- Arrow: a shaft and a two-bar head, rotated as one to point at the target.
local arrow = Instance.new("Frame")
arrow.Name = "Arrow"
arrow.AnchorPoint = Vector2.new(0.5, 0.5)
arrow.BackgroundTransparency = 1
arrow.ZIndex = 12
arrow.Parent = tut
local shaft = Instance.new("Frame")
shaft.BackgroundColor3 = Color3.fromRGB(255, 200, 60)
shaft.BorderSizePixel = 0
shaft.AnchorPoint = Vector2.new(0, 0.5)
shaft.Position = UDim2.fromScale(0, 0.5)
shaft.Size = UDim2.new(1, -4, 0, 6)
shaft.ZIndex = 12
shaft.Parent = arrow
for _, sign in { -1, 1 } do
	local bar = Instance.new("Frame")
	bar.BackgroundColor3 = Color3.fromRGB(255, 200, 60)
	bar.BorderSizePixel = 0
	bar.AnchorPoint = Vector2.new(1, 0.5)
	bar.Size = UDim2.fromOffset(26, 6)
	bar.Position = UDim2.new(1, 2, 0.5, sign * 8)
	bar.Rotation = sign * 40
	bar.ZIndex = 12
	bar.Parent = arrow
end

local card = Instance.new("Frame")
card.Name = "Card"
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Size = UDim2.fromOffset(440, 150)
card.BackgroundColor3 = Color3.fromRGB(16, 12, 12)
card.ZIndex = 13
card.Parent = tut
Instance.new("UICorner", card).CornerRadius = UDim.new(0, 10)
local cardStroke = Instance.new("UIStroke")
cardStroke.Color = Color3.fromRGB(255, 200, 60)
cardStroke.Thickness = 1
cardStroke.Parent = card
local cardTitle = label(card, "", 20, Enum.Font.GothamBold, Color3.fromRGB(255, 200, 60))
cardTitle.Name = "Title"
cardTitle.Position = UDim2.fromOffset(20, 14)
cardTitle.Size = UDim2.new(1, -40, 0, 24)
cardTitle.TextXAlignment = Enum.TextXAlignment.Left
cardTitle.ZIndex = 14
local cardText = label(card, "", 16, Enum.Font.Gotham, CREAM)
cardText.RichText = true
cardText.Position = UDim2.fromOffset(20, 42)
cardText.Size = UDim2.new(1, -40, 1, -90)
cardText.TextXAlignment = Enum.TextXAlignment.Left
cardText.TextYAlignment = Enum.TextYAlignment.Top
cardText.ZIndex = 14
local nextButton = Instance.new("TextButton")
nextButton.Name = "Next"
nextButton.AnchorPoint = Vector2.new(1, 1)
nextButton.Position = UDim2.new(1, -16, 1, -12)
nextButton.Size = UDim2.fromOffset(110, 32)
nextButton.BackgroundColor3 = RED
nextButton.Text = "NEXT  >"
nextButton.Font = Enum.Font.GothamBold
nextButton.TextSize = 15
nextButton.TextColor3 = CREAM
nextButton.Modal = true
nextButton.ZIndex = 14
nextButton.Parent = card
Instance.new("UICorner", nextButton).CornerRadius = UDim.new(0, 6)
local skipTut = Instance.new("TextButton")
skipTut.Name = "SkipTutorial"
skipTut.AnchorPoint = Vector2.new(0, 1)
skipTut.Position = UDim2.new(0, 16, 1, -12)
skipTut.Size = UDim2.fromOffset(130, 32)
skipTut.BackgroundTransparency = 1
skipTut.Text = "Skip tutorial"
skipTut.Font = Enum.Font.Gotham
skipTut.TextSize = 14
skipTut.TextColor3 = DIM
skipTut.TextXAlignment = Enum.TextXAlignment.Left
skipTut.ZIndex = 14
skipTut.Parent = card
local stepLabel = label(card, "", 13, Enum.Font.Gotham, DIM)
stepLabel.Name = "Step"
stepLabel.AnchorPoint = Vector2.new(0.5, 1)
stepLabel.Position = UDim2.new(0.5, 0, 1, -18)
stepLabel.Size = UDim2.fromOffset(100, 20)
stepLabel.ZIndex = 14

local big = label(tut, "", 64, Enum.Font.GothamBlack, RED)
big.AnchorPoint = Vector2.new(0.5, 0.5)
big.Position = UDim2.fromScale(0.5, 0.45)
big.Size = UDim2.new(1, 0, 0, 90)
big.TextTransparency = 1
big.ZIndex = 15

local advance = false
local skipAll = false
local stepShownAt = 0
-- A step must be up for a moment before NEXT counts, so one click (or a
-- held key) can never skip several steps.
local function requestNext()
	if os.clock() - stepShownAt >= 0.4 then
		advance = true
	end
end
nextButton.Activated:Connect(requestNext)
skipTut.Activated:Connect(function()
	skipAll = true
end)
ContextActionService:BindActionAtPriority("TutorialNext", function(_, state)
	if state == Enum.UserInputState.Begin and tut.Visible then
		requestNext()
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end, false, 3000, Enum.KeyCode.Return, Enum.KeyCode.ButtonA)

local function findGui(path: { string }): GuiObject?
	local node: Instance? = playerGui
	for _, name in path do
		node = node and node:FindFirstChild(name, name == path[#path])
	end
	return if node and node:IsA("GuiObject") then node else nil
end

-- Screen rect (in this IgnoreGuiInset gui) of a target element.
local function rectOf(target: GuiObject): (Vector2, Vector2)
	local sg = target:FindFirstAncestorOfClass("ScreenGui")
	local inset = if sg and not sg.IgnoreGuiInset then GuiService:GetGuiInset() else Vector2.zero
	local pos = target.AbsolutePosition + inset
	local size = target.AbsoluteSize
	if size.X < 40 or size.Y < 20 then
		-- Empty right now (e.g. no orders yet): highlight a sensible area.
		size = Vector2.new(math.max(size.X, 260), math.max(size.Y, 60))
	end
	return pos, size
end

local function pointAt(pos: Vector2, size: Vector2)
	local screen = gui.AbsoluteSize
	local pad = 8
	highlight.Visible = true
	highlight.Position = UDim2.fromOffset(pos.X - pad, pos.Y - pad)
	highlight.Size = UDim2.fromOffset(size.X + pad * 2, size.Y + pad * 2)
	local center = pos + size / 2
	-- Card toward the screen centre from the target.
	local toCenter = (screen / 2 - center)
	local dir = if toCenter.Magnitude > 1 then toCenter.Unit else Vector2.new(0, 1)
	local cardPos = center + dir * math.min(320, screen.Magnitude * 0.22)
	cardPos = Vector2.new(math.clamp(cardPos.X, 240, screen.X - 240), math.clamp(cardPos.Y, 100, screen.Y - 100))
	card.Position = UDim2.fromOffset(cardPos.X, cardPos.Y)
	-- Arrow from the card edge to the highlight edge.
	local from = cardPos
	local to = center
	local d = to - from
	local len = d.Magnitude
	local u = d.Unit
	local startP = from + u * math.min(130, len * 0.4)
	local endP = to - u * (math.min(size.X, size.Y) / 2 + pad + 6)
	local seg = endP - startP
	if seg.Magnitude < 30 then
		arrow.Visible = false
		return
	end
	arrow.Visible = true
	local mid = (startP + endP) / 2
	arrow.Position = UDim2.fromOffset(mid.X, mid.Y)
	arrow.Size = UDim2.fromOffset(seg.Magnitude, 30)
	arrow.Rotation = math.deg(math.atan2(seg.Y, seg.X))
end

local function centerCard()
	highlight.Visible = false
	arrow.Visible = false
	card.Position = UDim2.fromScale(0.5, 0.5)
end

local STEPS = {
	{
		title = "Controls",
		text = "Move with <b>W A S D</b>, look with the <b>mouse</b>, hold <b>Shift</b> to run.\n<b>E</b> uses stations and serves food. <b>F</b> picks up thrown items.",
	},
	{
		title = "Throwing",
		target = function()
			return nil
		end,
		rect = function(screen: Vector2)
			return Vector2.new(screen.X * 0.74, screen.Y * 0.74), Vector2.new(screen.X * 0.22, screen.Y * 0.2)
		end,
		text = "What you hold shows here. <b>Hold Space</b> to see where it will land, <b>release</b> to throw. Aim higher to throw farther. You can throw food straight into the fryers, the grill and onto plates.",
	},
	{
		title = "Your shift",
		target = function()
			return findGui({ "CustomerHUD", "ShiftBar" })
		end,
		text = "The night, the time left, how many customers are in, how many left <b>unhappy</b> and your earnings. <b>3 unhappy customers and the shift fails.</b> Survive 6 nights. There's a break halfway through each night.",
	},
	{
		title = "Orders",
		target = function()
			return findGui({ "CustomerHUD", "Orders" })
		end,
		text = "Customer orders show up here. Serve each table before its patience bar runs out.",
	},
	{
		title = "Deliveries",
		target = function()
			return findGui({ "DeliveryHUD", "Unprocessed" })
		end,
		text = "Deliveries waiting in the stockroom. Carry the boxes to the shelves to <b>refill supplies</b> before you run out.",
	},
	{
		title = "Cooking stations",
		target = function()
			return findGui({ "StationCounter", "Row" })
		end,
		text = "How many burgers, chicken, fries and colas are in the cooking stations right now, cooking or ready to take.",
	},
	{
		title = "Stamina",
		target = function()
			return findGui({ "StaminaBar", "Track" })
		end,
		rectFallback = function(screen: Vector2)
			return Vector2.new(screen.X / 2 - 180, screen.Y - 60), Vector2.new(360, 24)
		end,
		text = "Your stamina. Running drains it, walking refills it. It only shows while it isn't full.",
	},
	{
		title = "Jabijabi",
		jabi = true,
		target = function()
			return findGui({ "JabijabiHUD", "PresenceIcon" })
		end,
		text = "When this eye appears, <b>Jabijabi</b> is near. He only moves when you're not looking at him. Throw food or a box at him to drive him away.\n<font color=\"#ff5a50\"><b>Don't let him approach!</b></font>",
	},
}

local function playTutorial()
	skipAll = false
	tut.Visible = true
	tut.BackgroundTransparency = 0.5
	card.Visible = true
	big.TextTransparency = 1
	local screen = gui.AbsoluteSize
	local jabiIcon = findGui({ "JabijabiHUD", "PresenceIcon" })
	for i, step in STEPS do
		if skipAll then
			break
		end
		cardTitle.Text = step.title
		cardText.Text = step.text
		stepLabel.Text = i .. " / " .. #STEPS
		local shownIcon = false
		if step.jabi and jabiIcon and not jabiIcon.Visible then
			jabiIcon.Visible = true -- just to show it; Jabijabi isn't here yet
			shownIcon = true
		end
		task.wait() -- let layouts update
		local target = step.target and step.target()
		if target and target.Visible ~= false then
			local pos, size = rectOf(target)
			if step.rectFallback and target.AbsoluteSize.Y < 2 then
				pos, size = step.rectFallback(screen)
			end
			pointAt(pos, size)
		elseif step.rect then
			pointAt(step.rect(screen))
		elseif step.rectFallback then
			pointAt(step.rectFallback(screen))
		else
			centerCard()
		end
		advance = false
		stepShownAt = os.clock()
		while not advance and not skipAll do
			task.wait(0.05)
		end
		if shownIcon and jabiIcon and (ReplicatedStorage.Enemy.Jabijabi:GetAttribute("State") or "Hidden") == "Hidden" then
			jabiIcon.Visible = false
		end
	end
	-- Goodluck!
	card.Visible = false
	highlight.Visible = false
	arrow.Visible = false
	big.Text = "Goodluck!"
	fade(big, "TextTransparency", 0, 0.5)
	task.wait(1.8)
	fade(big, "TextTransparency", 1, 0.6)
	fade(tut, "BackgroundTransparency", 1, 0.6)
	task.wait(0.6)
	tut.Visible = false
end

--------------------------------------------------------------------------
-- Flow
--------------------------------------------------------------------------
local busy = false

local function showMenu()
	setBlocking(true)
	black.Visible = false
	tut.Visible = false
	controlsPanel.Visible = false
	menu.Visible = true
	menu.BackgroundTransparency = 0
end

local function startGame()
	if busy then
		return
	end
	busy = true
	menu.Visible = false
	playIntro()
	-- Fade the black away to reveal the restaurant for the tutorial.
	fade(black, "BackgroundTransparency", 1, 0.8)
	task.wait(0.8)
	black.Visible = false
	playTutorial()
	setBlocking(false)
	startRemote:FireServer() -- ignored if a shift is already running
	busy = false
end

playButton.Activated:Connect(function()
	task.spawn(startGame)
end)

-- The demo is over: thank the player, then back to the menu.
local function onPhase()
	if shift:GetAttribute("Phase") ~= "Survived" then
		return
	end
	task.wait(4) -- let the "YOU SURVIVED" banner be seen
	setBlocking(true)
	black.Visible = true
	black.BackgroundTransparency = 1
	story.Text = "Thank you for playing the DEMO!"
	story.TextColor3 = CREAM
	story.TextSize = 40
	story.TextTransparency = 1
	skip.Visible = false
	fade(black, "BackgroundTransparency", 0, 1.2)
	task.wait(1.2)
	fade(story, "TextTransparency", 0, 1)
	task.wait(5)
	fade(story, "TextTransparency", 1, 1)
	task.wait(1)
	skip.Visible = true
	showMenu()
end
shift:GetAttributeChangedSignal("Phase"):Connect(function()
	task.spawn(onPhase)
end)

showMenu()
