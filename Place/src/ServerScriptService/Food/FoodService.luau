-- FoodService (ModuleScript)
-- Location: ServerScriptService > Food > FoodService
--
-- Server-side owner of "what each player is carrying" and the public API that
-- future systems (customer orders, stockroom, Jabijabi) use.
--
--   FoodService.GetHeldItem(player) -> itemId?
--   FoodService.SetHeldItem(player, itemId?)   -- validated against FoodConfig
--   FoodService.Feedback(player, text, kind)   -- toast on the player's screen
--   FoodService.ItemPrepared   (BindableEvent: player, itemId, stationModel)
--   FoodService.ItemPackaged   (BindableEvent: player, itemId)
--   FoodService.PassChanged    (BindableEvent: passModel, { itemId })
--
-- The held item is mirrored to the player attribute "HeldItem" (read-only for
-- clients: the server overwrites it) and shown as a model in front of them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local FoodVisuals = require(FoodFolder:WaitForChild("FoodVisuals"))

local FoodService = {}

local held: { [Player]: string } = {}
local visuals: { [Player]: Model } = {}

-- Where carried food sits relative to the HumanoidRootPart: low and to the
-- right, far enough forward to be visible from the first-person camera.
local CARRY_OFFSET = CFrame.new(1.0, 0.1, -2.4)

-- Remotes (server -> client only; nothing client -> server is needed because
-- every action goes through server-side ProximityPrompt.Triggered).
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
FoodService.ItemPackaged = signal("ItemPackaged")
FoodService.PassChanged = signal("PassChanged")

local function clearVisual(player: Player)
	local v = visuals[player]
	if v then
		v:Destroy()
		visuals[player] = nil
	end
end

local function attachVisual(player: Player, itemId: string?)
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
	local model = FoodVisuals.Make(itemId, false)
	if not model then
		return
	end
	model.Name = player.Name
	model:PivotTo(root.CFrame * CARRY_OFFSET)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = model.PrimaryPart
	weld.Parent = model.PrimaryPart
	-- Outside the character, so the first-person body hiding doesn't hide it.
	model.Parent = carriedFolder
	visuals[player] = model
end

function FoodService.GetHeldItem(player: Player): string?
	return held[player]
end

function FoodService.SetHeldItem(player: Player, itemId: string?)
	if itemId and not FoodConfig.GetItem(itemId) then
		warn("[FoodService] unknown item", itemId)
		return
	end
	held[player] = itemId
	player:SetAttribute("HeldItem", itemId or "")
	attachVisual(player, itemId)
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
	player.CharacterAdded:Connect(function()
		onCharacterAdded(player)
	end)
	-- Clients can't change server attributes for others, but they can set
	-- their own locally; the server value always wins on the server.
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
