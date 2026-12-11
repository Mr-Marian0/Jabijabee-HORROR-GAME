-- StationService (ModuleScript)
-- Location: ServerScriptService > Food > StationService
--
-- Runs every Model tagged "FoodStation" (built by ServerStorage.FoodStationBuilder).
-- All gameplay state lives on the server: the station's attributes (State,
-- Slots, Contents, Output, Enabled) are written here only, and replicate to
-- clients for display.
--
-- A player interacts through the station's ProximityPrompt. On Triggered the
-- server re-checks distance, a short cooldown, the station state and the held
-- item with FoodConfig.Evaluate (the same rules the client uses for prompt
-- text), then performs the action. Nothing the client sends is trusted.
--
-- Update 1.1: Grill and Fryers have 4 slots, the Cola Machine 3, burgers are
-- built on 3 separate plates, and Cookers / plates catch thrown food
-- (StationService.CatchThrown, called by ThrowService).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local FoodConfig = require(FoodFolder:WaitForChild("FoodConfig"))
local FoodVisuals = require(FoodFolder:WaitForChild("FoodVisuals"))
local FoodService = require(script.Parent:WaitForChild("FoodService"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local InventoryConfig = require(FoodFolder:WaitForChild("InventoryConfig"))

local StationService = {}

local lastInteract: { [Player]: number } = {}
local stations: { [Model]: any } = {}
local usesSince: { [string]: number } = {} -- loads since the last oil / syrup unit

--------------------------------------------------------------------------
-- Audio (Audio API: AudioPlayer -> Wire -> AudioEmitter on the station)
--------------------------------------------------------------------------
local function makeAudio(parent: BasePart, key: string, looping: boolean): AudioPlayer?
	local spec = FoodConfig.Audio[key]
	if not spec then
		return nil
	end
	local player = Instance.new("AudioPlayer")
	player.Name = key
	player.Asset = spec.Asset
	player.Looping = looping
	player.Volume = spec.Volume
	player.Parent = parent

	local emitter = parent:FindFirstChildOfClass("AudioEmitter")
	if not emitter then
		emitter = Instance.new("AudioEmitter")
		-- Quiet falloff so kitchen noise never masks distant horror cues.
		emitter:SetDistanceAttenuation({ [0] = 1, [10] = 0.5, [FoodConfig.Audio.MaxDistance] = 0 })
		emitter.Parent = parent
	end
	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = emitter
	wire.Parent = player
	return player
end

--------------------------------------------------------------------------
-- Visual helpers
--------------------------------------------------------------------------
local function clearFood(st, key: string)
	local v = st.visuals[key]
	if v then
		v:Destroy()
		st.visuals[key] = nil
	end
end

local function showFood(st, itemId: string?, key: string, cf: CFrame)
	clearFood(st, key)
	if not itemId then
		return
	end
	local v = FoodVisuals.Make(itemId, true)
	if v then
		v:PivotTo(cf)
		v.Parent = st.model
		st.visuals[key] = v
	end
end

local function spotCF(st, i: number?): CFrame
	local a = (i and st.slotSpots[i]) or st.spot
	return a.WorldCFrame
end

local function setState(st, state: string)
	st.model:SetAttribute("State", state)
	if st.light then
		st.light.Color = FoodConfig.StateColors[state] or FoodConfig.StateColors.Available
	end
end

local function setEffects(st, active: boolean)
	if st.effectsOn == active then
		return
	end
	st.effectsOn = active
	for _, e in st.emitters do
		e.Enabled = active
	end
	if st.loop then
		if active then
			st.loop:Play()
		else
			st.loop:Stop()
		end
	end
	for _, d in st.model:GetDescendants() do
		if d.Name == "Stream" and d:IsA("BasePart") then
			d.Transparency = if active then 0.2 else 1
		end
	end
end

--------------------------------------------------------------------------
-- Supplies (Phase 2 inventory)
--------------------------------------------------------------------------
-- Uses up the supply an action needs. False = ran out.
local function useSupply(player: Player?, id: string?): boolean
	if id and not InventoryService.TryConsume(id, 1) then
		if player then
			FoodService.Feedback(player, "Out of " .. InventoryConfig.Name(id) .. ". Restock it from the stockroom.", "warn")
		end
		return false
	end
	return true
end

-- Oil / syrup: the station needs some in stock, and one unit is used up
-- every `Per` loads.
local function useStationSupply(player: Player?, stationType: string): boolean
	local use = InventoryConfig.StationUses[stationType]
	if not use then
		return true
	end
	if InventoryService.Get(use.Id) <= 0 then
		return useSupply(player, use.Id) -- fails with the message
	end
	usesSince[use.Id] = (usesSince[use.Id] or 0) + 1
	if usesSince[use.Id] >= use.Per then
		usesSince[use.Id] = 0
		InventoryService.TryConsume(use.Id, 1)
	end
	return true
end

--------------------------------------------------------------------------
-- Slots (Cooker / Dispenser)
--------------------------------------------------------------------------
local function readSlots(st)
	return FoodConfig.DecodeSlots(st.model:GetAttribute("Slots"), st.def.Slots)
end

local function refreshSlots(st, slots)
	st.model:SetAttribute("Slots", FoodConfig.EncodeSlots(slots))
	local sum = FoodConfig.SlotSummary(slots)
	setEffects(st, sum.Cooking > 0)
	if st.model:GetAttribute("Enabled") == false then
		setState(st, "Unavailable")
	elseif sum.Ready > 0 then
		setState(st, "Ready")
	elseif sum.Cooking > 0 then
		setState(st, "Cooking")
	else
		setState(st, "Available")
	end
	for i, s in slots do
		local key = "slot" .. i
		local id = if s.State == "Cooking" then (if st.def.Kind == "Dispenser" then st.def.Output else s.Input) elseif s.State == "Ready" then s.Output else nil
		if id then
			if not st.visuals[key] or st.visuals[key]:GetAttribute("ItemId") ~= id then
				showFood(st, id, key, spotCF(st, i))
			end
		else
			clearFood(st, key)
		end
	end
end

local function finishSlot(st, index: number, token: number)
	if st.slotTokens[index] ~= token then
		return
	end
	local slots = readSlots(st)
	local s = slots[index]
	if s.State ~= "Cooking" then
		return
	end
	slots[index] = { State = "Ready", Output = s.Output }
	refreshSlots(st, slots)
	if st.ready then
		st.ready:Play()
	end
end

-- Starts cooking `input` (nil for the cola machine) in the first free slot.
local function startSlot(st, input: string?): boolean
	local slots = readSlots(st)
	local sum = FoodConfig.SlotSummary(slots)
	local i = sum.FreeIndex
	if not i then
		return false
	end
	local output, timing
	if st.def.Kind == "Dispenser" then
		output, timing = st.def.Output, st.def.Timing
	else
		local spec = st.def.Inputs[input]
		output, timing = spec.Output, spec.Timing
	end
	local duration = FoodConfig.Timing[timing]
	slots[i] = { State = "Cooking", Input = input or "", Output = output, Start = Workspace:GetServerTimeNow(), Duration = duration }
	st.slotTokens[i] = (st.slotTokens[i] or 0) + 1
	local token = st.slotTokens[i]
	refreshSlots(st, slots)
	task.delay(duration, finishSlot, st, i, token)
	return true
end

--------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------
local actions = {}

function actions.Take(st, player)
	local item = st.model:GetAttribute("Item")
	if not FoodService.CanAdd(player, item) or not useSupply(player, item) then
		return
	end
	FoodService.AddHeld(player, item)
end

function actions.Load(st, player, held)
	if not useStationSupply(player, st.model:GetAttribute("StationType")) then
		return
	end
	if startSlot(st, held) then
		FoodService.TakeOne(player)
		local d = FoodConfig.Timing[st.def.Inputs[held].Timing]
		FoodService.Feedback(player, FoodConfig.Name(held) .. " added. Ready in " .. d .. "s.", "info")
	end
end

function actions.Fill(st, player)
	if not useStationSupply(player, st.model:GetAttribute("StationType")) then
		return
	end
	if startSlot(st, nil) then
		FoodService.Feedback(player, "Filling a " .. FoodConfig.Name(st.def.Output) .. ".", "info")
	end
end

function actions.Collect(st, player, held)
	local slots = readSlots(st)
	local want = if st.def.Kind == "Cooker" then held else nil
	local sum = FoodConfig.SlotSummary(slots, want)
	local i = sum.ReadyIndex
	if not i or not FoodService.AddHeld(player, sum.ReadyOutput) then
		return
	end
	slots[i] = { State = "Empty" }
	refreshSlots(st, slots)
	FoodService.ItemPrepared:Fire(player, sum.ReadyOutput, st.model)
end

local function renderAssembly(st)
	-- Stack what's on the plate in recipe order so it looks like a burger.
	for key in st.visuals do
		clearFood(st, key)
	end
	local model = st.model
	if model:GetAttribute("State") == "Ready" then
		showFood(st, model:GetAttribute("Output"), "done", spotCF(st))
		return
	end
	local have = FoodConfig.SplitList(model:GetAttribute("Contents"))
	local y = 0
	for _, id in st.def.Ingredients do
		if table.find(have, id) then
			showFood(st, id, "layer_" .. id, spotCF(st) * CFrame.new(0, y, 0))
			y += 0.25
		end
	end
end

-- Adds one ingredient to a plate (from the hands or a throw). True if added.
local function addToPlate(st, id: string, player: Player?): boolean
	local model = st.model
	if not FoodConfig.CanCatch(FoodConfig.ReadStation(model), id) then
		return false
	end
	local have = FoodConfig.SplitList(model:GetAttribute("Contents"))
	table.insert(have, id)
	model:SetAttribute("Contents", table.concat(have, ","))
	local missing = FoodConfig.MissingIngredients(st.def.Ingredients, have)
	if #missing == 0 then
		model:SetAttribute("Output", st.def.Recipe)
		setState(st, "Ready")
		if st.ready then
			st.ready:Play()
		end
		if player then
			FoodService.Feedback(player, FoodConfig.Name(st.def.Recipe) .. " ready on " .. (model:GetAttribute("StationLabel") or "the plate") .. "!", "success")
		end
	else
		setState(st, "Loading")
		if player then
			FoodService.Feedback(player, "Still needed: " .. table.concat(missing, ", "), "info")
		end
	end
	renderAssembly(st)
	return true
end

function actions.AddIngredient(st, player, held)
	if addToPlate(st, held, player) then
		FoodService.TakeOne(player)
	end
end

function actions.TakeAssembled(st, player)
	local model = st.model
	local output = model:GetAttribute("Output")
	if not FoodService.AddHeld(player, output) then
		return
	end
	FoodService.ItemPrepared:Fire(player, output, model)
	model:SetAttribute("Contents", "")
	model:SetAttribute("Output", nil)
	setState(st, "Available")
	renderAssembly(st)
end

-- Finished food back onto its station, ready to collect again.
local function putBack(st, id: string): boolean
	if not FoodConfig.CanPutBack(FoodConfig.ReadStation(st.model), id) then
		return false
	end
	if st.def.Kind == "Assembly" then
		st.model:SetAttribute("Contents", table.concat(st.def.Ingredients, ","))
		st.model:SetAttribute("Output", id)
		setState(st, "Ready")
		renderAssembly(st)
		return true
	end
	local slots = readSlots(st)
	local i = FoodConfig.SlotSummary(slots).FreeIndex
	if not i then
		return false
	end
	st.slotTokens[i] = (st.slotTokens[i] or 0) + 1 -- no stale cook timer for this slot
	slots[i] = { State = "Ready", Output = id }
	refreshSlots(st, slots)
	return true
end

function actions.PutBack(st, player, held)
	if putBack(st, held) then
		FoodService.TakeOne(player)
		FoodService.Feedback(player, FoodConfig.Name(held) .. " put back on the " .. (st.model:GetAttribute("StationLabel") or st.def.Label) .. ".", "info")
	end
end

local function renderPass(st, list)
	for key in st.visuals do
		clearFood(st, key)
	end
	for i, id in list do
		-- Two rows of three: counter top and the heated shelf above.
		local row = if i <= 3 then 0 else 1
		local col = (i - 1) % 3
		showFood(st, id, "slot" .. i, spotCF(st) * CFrame.new(-0.2, row * 2.38, (col - 1) * 1.5))
	end
	FoodService.PassChanged:Fire(st.model, table.clone(list))
end

function actions.PlaceOnPass(st, player)
	local list = FoodConfig.SplitList(st.model:GetAttribute("Contents"))
	local id = FoodService.TakeOne(player)
	if not id then
		return
	end
	table.insert(list, id)
	st.model:SetAttribute("Contents", table.concat(list, ","))
	setState(st, "Ready")
	renderPass(st, list)
end

function actions.TakeFromPass(st, player, held)
	local list = FoodConfig.SplitList(st.model:GetAttribute("Contents"))
	-- Holding one already: take another of the same; else the newest item.
	local i = if held then table.find(list, held) else #list
	if not i or not FoodService.AddHeld(player, list[i]) then
		return
	end
	table.remove(list, i)
	st.model:SetAttribute("Contents", table.concat(list, ","))
	setState(st, if #list > 0 then "Ready" else "Available")
	renderPass(st, list)
end

--------------------------------------------------------------------------
-- Interaction entry point (server-validated)
--------------------------------------------------------------------------
local function onTriggered(st, player: Player)
	local now = os.clock()
	if (lastInteract[player] or 0) + FoodConfig.InteractCooldown > now then
		return
	end
	lastInteract[player] = now

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return
	end
	-- Distance check (prompt range + slack for latency).
	if (root.Position - st.attach.WorldPosition).Magnitude > st.prompt.MaxActivationDistance + 4 then
		return
	end

	local held = FoodService.GetHeldItem(player)
	local action, _, reason = FoodConfig.Evaluate(FoodConfig.ReadStation(st.model), held, FoodService.GetHeldCount(player))
	if not action then
		if reason then
			FoodService.Feedback(player, reason, "warn")
		end
		return
	end
	local handler = actions[action]
	if handler then
		handler(st, player, held)
	end
end

local function setupStation(model: Model)
	if stations[model] or not model:IsDescendantOf(Workspace) then
		return
	end
	local def = FoodConfig.Stations[model:GetAttribute("StationType")]
	local prompt = model:FindFirstChild("FoodPrompt", true) :: ProximityPrompt?
	local spot = model:FindFirstChild("ItemSpot", true) :: Attachment?
	if not def or not prompt or not spot then
		warn("[StationService] incomplete station", model:GetFullName())
		return
	end
	local st = {
		model = model,
		def = def,
		prompt = prompt,
		attach = prompt.Parent :: Attachment,
		spot = spot,
		slotSpots = {},
		slotTokens = {},
		visuals = {},
		light = model:FindFirstChild("StatusLight"),
		emitters = {},
	}
	if def.Slots then
		for i = 1, def.Slots do
			st.slotSpots[i] = model:FindFirstChild("Slot" .. i, true) or spot
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			d.Enabled = false
			table.insert(st.emitters, d)
		end
	end
	local soundPart = model:FindFirstChild("PromptPart") :: BasePart
	if def.Sound then
		st.loop = makeAudio(soundPart, def.Sound, true)
	end
	if def.Kind == "Cooker" or def.Kind == "Dispenser" or def.Kind == "Assembly" then
		st.ready = makeAudio(soundPart, "Ready", false)
	end

	-- Fresh runtime state (a saved place may hold stale attributes).
	model:SetAttribute("Contents", if def.Kind == "Assembly" or def.Kind == "Pass" then "" else nil)
	model:SetAttribute("Output", nil)
	local item = model:GetAttribute("Item")
	local empty = def.Kind == "Supply" and item and InventoryService.Get(item) <= 0
	if def.Slots then
		local slots = {}
		for i = 1, def.Slots do
			slots[i] = { State = "Empty" }
		end
		refreshSlots(st, slots)
	else
		setState(st, if model:GetAttribute("Enabled") == false or empty then "Unavailable" else "Available")
	end

	-- Enabled can be changed by future systems (power cut, Jabijabi).
	model:GetAttributeChangedSignal("Enabled"):Connect(function()
		if model:GetAttribute("Enabled") == false then
			setState(st, "Unavailable")
		elseif def.Slots then
			refreshSlots(st, readSlots(st))
		elseif model:GetAttribute("State") == "Unavailable" then
			setState(st, "Available")
		end
	end)

	prompt.Triggered:Connect(function(player)
		onTriggered(st, player)
	end)
	stations[model] = st
end

--------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------
function StationService.Start()
	for _, model in CollectionService:GetTagged("FoodStation") do
		setupStation(model)
	end
	CollectionService:GetInstanceAddedSignal("FoodStation"):Connect(setupStation)

	-- Supply bins go red when their stock (InventoryService) hits 0.
	InventoryService.Changed.Event:Connect(function(id, n)
		for model, st in stations do
			if st.def.Kind == "Supply" and model:GetAttribute("Item") == id and model:GetAttribute("Enabled") ~= false then
				setState(st, if n <= 0 then "Unavailable" else "Available")
			end
		end
	end)
end

-- A thrown item reached this station's catch zone. Returns true if the
-- station took it (the thrown item is then removed by ThrowService).
function StationService.CatchThrown(model: Model, itemId: string, player: Player?): boolean
	local st = stations[model]
	if not st or not FoodConfig.CanCatch(FoodConfig.ReadStation(model), itemId) then
		return false
	end
	if FoodConfig.CanPutBack(FoodConfig.ReadStation(model), itemId) then
		return putBack(st, itemId)
	end
	if st.def.Kind == "Cooker" then
		if not useStationSupply(nil, model:GetAttribute("StationType")) then
			return false
		end
		local ok = startSlot(st, itemId)
		if ok and player then
			FoodService.Feedback(player, FoodConfig.Name(itemId) .. " landed in the " .. (model:GetAttribute("StationLabel") or st.def.Label) .. ".", "success")
		end
		return ok
	elseif st.def.Kind == "Assembly" then
		return addToPlate(st, itemId, player)
	end
	return false
end

-- Restocking hook (kept from Phase 1): sets the stock of the supply a bin holds.
function StationService.SetStock(model: Model, amount: number)
	local item = model:GetAttribute("Item")
	if item then
		InventoryService.Set(item, amount)
	end
end

-- Items currently waiting on an order pass (for order matching).
function StationService.GetPassItems(model: Model): { string }
	return FoodConfig.SplitList(model:GetAttribute("Contents"))
end

-- Removes one item from a pass. Returns true if found.
function StationService.RemoveFromPass(model: Model, itemId: string): boolean
	local st = stations[model]
	local list = FoodConfig.SplitList(model:GetAttribute("Contents"))
	local i = table.find(list, itemId)
	if not st or not i then
		return false
	end
	table.remove(list, i)
	model:SetAttribute("Contents", table.concat(list, ","))
	setState(st, if #list > 0 then "Ready" else "Available")
	renderPass(st, list)
	return true
end

return StationService
