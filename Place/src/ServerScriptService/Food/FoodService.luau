-- FoodService (ModuleScript)
-- Location: ServerScriptService > Food > FoodService
--
-- Server-side owner of "what each player is carrying" and the public API that
-- other systems (stations, throwing, customers, stockroom, Jabijabi) use.
--
-- Update 1.1: a player carries up to FoodConfig.MaxCarry (2) of the SAME item
-- (a delivery box is always 1).
--
--   FoodService.GetHeldItem(player) -> itemId?
--   FoodService.GetHeldCount(player) -> number        (0 when empty)
--   FoodService.SetHeldItem(player, itemId?, count?)  -- validated against FoodConfig
--   FoodService.CanAdd(player, itemId) -> bool        -- room for one more?
--   FoodService.AddHeld(player, itemId) -> bool       -- picks up one more
--   FoodService.TakeOne(player) -> itemId?            -- removes one from the hands
--   FoodService.Feedback(player, text, kind)          -- toast on the player's screen
--   FoodService.ItemPrepared   (BindableEvent: player, itemId, stationModel)
--   FoodService.PassChanged    (BindableEvent: passModel, { itemId })
--
-- Mirrored to the player attributes "HeldItem" ("" when empty) and
-- "HeldCount" (read-only for clients: the server overwrites them), and shown
-- as models in front of the player.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local FoodVisuals = require(FoodFolder:WaitForChild("FoodVisuals"))

local FoodService = {}

local held: { [Player]: { item: string, count: number } } = {}
local visuals: { [Player]: { Model } } = {}

-- Where carried food sits relative to the HumanoidRootPart: low and to the
-- right, far enough forward to be visible from the first-person camera.
-- A second item sits beside the first.
local CARRY_OFFSET = CFrame.new(1.0, 0.1, -2.4)
local SECOND_OFFSET = CFrame.new(-0.75, 0, 0.1)

-- Remotes. FoodFeedback: server -> client toasts. ThrowRequest (client ->
-- server) is created here too and handled by ThrowService.
local remotes = FoodFolder:FindFirstChild("Remotes")
if not remotes then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = FoodFolder
end
local feedbackRemote = remotes:FindFirstChild("FoodFeedback")
if not feedbackRemote then
	feedbackRemote = Instance.new("RemoteEvent")
	feedbackRemote.Name = "FoodFeedback"
	feedbackRemote.Parent = remotes
end

local carriedFolder = Workspace:FindFirstChild("CarriedFood")
if not carriedFolder then
	carriedFolder = Instance.new("Folder")
	carriedFolder.Name = "CarriedFood"
	carriedFolder.Parent = Workspace
end

local function signal(name: string): BindableEvent
	local e = Instance.new("BindableEvent")
	e.Name = name
	return e
end
FoodService.ItemPrepared = signal("ItemPrepared")
FoodService.PassChanged = signal("PassChanged")

local function clearVisual(player: Player)
	for _, v in visuals[player] or {} do
		v:Destroy()
	end
	visuals[player] = nil
end

local function attachVisual(player: Player, itemId: string?, count: number)
	clearVisual(player)
	if not itemId then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local item = FoodConfig.GetItem(itemId)
	if item and item.Category == "Box" then
		return -- DeliveryService welds the real box model instead
	end
	local list = {}
	for i = 1, count do
		local model = FoodVisuals.Make(itemId, false)
		if not model then
			break
		end
		model.Name = player.Name
		model:PivotTo(root.CFrame * CARRY_OFFSET * (if i == 2 then SECOND_OFFSET else CFrame.identity))
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = model.PrimaryPart
		weld.Parent = model.PrimaryPart
		-- Outside the character, so the first-person body hiding doesn't hide it.
		model.Parent = carriedFolder
		table.insert(list, model)
	end
	visuals[player] = list
end

function FoodService.GetHeldItem(player: Player): string?
	local h = held[player]
	return if h then h.item else nil
end

function FoodService.GetHeldCount(player: Player): number
	local h = held[player]
	return if h then h.count else 0
end

function FoodService.SetHeldItem(player: Player, itemId: string?, count: number?)
	if itemId and not FoodConfig.GetItem(itemId) then
		warn("[FoodService] unknown item", itemId)
		return
	end
	local n = if itemId then math.clamp(math.floor(count or 1), 1, FoodConfig.MaxStack(itemId)) else 0
	held[player] = if itemId then { item = itemId, count = n } else nil
	player:SetAttribute("HeldItem", itemId or "")
	player:SetAttribute("HeldCount", n)
	attachVisual(player, itemId, n)
end

function FoodService.CanAdd(player: Player, itemId: string): boolean
	return FoodConfig.CanStack(FoodService.GetHeldItem(player), FoodService.GetHeldCount(player), itemId)
end

function FoodService.AddHeld(player: Player, itemId: string): boolean
	if not FoodService.CanAdd(player, itemId) then
		return false
	end
	FoodService.SetHeldItem(player, itemId, FoodService.GetHeldCount(player) + 1)
	return true
end

function FoodService.TakeOne(player: Player): string?
	local h = held[player]
	if not h then
		return nil
	end
	local id = h.item
	if h.count > 1 then
		FoodService.SetHeldItem(player, id, h.count - 1)
	else
		FoodService.SetHeldItem(player, nil)
	end
	return id
end

function FoodService.Feedback(player: Player, text: string, kind: string?)
	feedbackRemote:FireClient(player, text, kind or "info")
end

local function onCharacterAdded(player: Player)
	-- Food is dropped when you die / respawn (simplest, no duplication).
	FoodService.SetHeldItem(player, nil)
end

local function onPlayerAdded(player: Player)
	player:SetAttribute("HeldItem", "")
	player:SetAttribute("HeldCount", 0)
	player.CharacterAdded:Connect(function()
		onCharacterAdded(player)
	end)
end

for _, p in Players:GetPlayers() do
	onPlayerAdded(p)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player)
	clearVisual(player)
	held[player] = nil
end)

return FoodService
