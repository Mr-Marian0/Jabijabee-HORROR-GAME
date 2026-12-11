-- StationService (ModuleScript)
-- Location: ServerScriptService > Food > StationService
--
-- Runs every Model tagged "FoodStation" (built by ServerStorage.FoodStationBuilder).
-- All gameplay state lives on the server: the station's attributes (State,
-- Contents, Output, CookStart, CookDuration, Servings, Stock, Enabled) are
-- written here only, and replicate to clients for display.
--
-- A player interacts through the station's ProximityPrompt. On Triggered the
-- server re-checks distance, a short cooldown, the station state and the held
-- item with FoodConfig.Evaluate (the same rules the client uses for prompt
-- text), then performs the action. Nothing the client sends is trusted.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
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
local function spotCFrame(st): CFrame
	return st.spot.WorldCFrame
end

local function clearFood(st, key: string?)
	key = key or "food"
	local v = st[key]
	if v then
		v:Destroy()
		st[key] = nil
	end
end

local function showFood(st, itemId: string?, key: string?, offset: CFrame?)
	key = key or "food"
	clearFood(st, key)
	if not itemId then
		return
	end
	local v = FoodVisuals.Make(itemId, true)
	if v then
		v:PivotTo(spotCFrame(st) * (offset or CFrame.identity))
		v.Parent = st.model
		st[key] = v
	end
end

local function setState(st, state: string)
	local model = st.model
	model:SetAttribute("State", state)
	if st.light then
		st.light.Color = FoodConfig.StateColors[state] or FoodConfig.StateColors.Available
	end
end

local function setEffects(st, active: boolean)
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
end

-- Station-specific animation (fryer basket dip, rice cooker lid, cola stream).
local function animate(st, cooking: boolean)
	local model = st.model
	local basket = model:FindFirstChild("Basket")
	if basket then
		local y = basket:GetAttribute(if cooking then "LoweredY" else "RaisedY")
		local cf = basket.CFrame
		TweenService:Create(basket, TweenInfo.new(0.5), { CFrame = CFrame.new(cf.X, y, cf.Z) * cf.Rotation }):Play()
		local handle = model:FindFirstChild("BasketHandle")
		if handle then
			local hcf = handle.CFrame
			TweenService:Create(handle, TweenInfo.new(0.5), { CFrame = hcf + Vector3.new(0, y - cf.Y, 0) }):Play()
		end
	end
	local lid = model:FindFirstChild("Lid")
	if lid and st.def.Kind == "Cooker" then
		st.lidClosed = st.lidClosed or lid.CFrame
		local target = if cooking then st.lidClosed else st.lidClosed * CFrame.new(0.9, 0, 0)
		TweenService:Create(lid, TweenInfo.new(0.4), { CFrame = target }):Play()
	end
	local stream = model:FindFirstChild("Stream")
	if stream then
		stream.Transparency = if cooking then 0.2 else 1
	end
end

--------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------
local function finishCooking(st, token: number)
	if st.token ~= token then
		return
	end
	local model = st.model
	setEffects(st, false)
	animate(st, false)
	local output = model:GetAttribute("Output")
	if st.def.Servings then
		model:SetAttribute("Servings", st.def.Servings)
	end
	setState(st, "Ready")
	showFood(st, output)
	if st.ready then
		st.ready:Play()
	end
	model:SetAttribute("CookStart", nil)
end

local actions = {}

-- Uses up the supply an action needs (Phase 2 inventory). False = ran out.
local function useSupply(player: Player, id: string?): boolean
	if id and not InventoryService.TryConsume(id, 1) then
		FoodService.Feedback(player, "Out of " .. InventoryConfig.Name(id) .. ". Restock it from the stockroom.", "warn")
		return false
	end
	return true
end

function actions.Take(st, player)
	local item = st.model:GetAttribute("Item")
	if not useSupply(player, item) then
		return
	end
	FoodService.SetHeldItem(player, item)
end

function actions.Load(st, player, held)
	local model = st.model
	local input = st.def.Inputs[held]
	local duration = FoodConfig.Timing[input.Timing]
	if not useSupply(player, FoodConfig.SupplyUsed(model:GetAttribute("StationType"), held)) then
		return
	end
	FoodService.SetHeldItem(player, nil)
	model:SetAttribute("Contents", held)
	model:SetAttribute("Output", input.Output)
	model:SetAttribute("CookStart", Workspace:GetServerTimeNow())
	model:SetAttribute("CookDuration", duration)
	setState(st, "Cooking")
	-- Raw food sits on/in the station while it cooks (not shown inside the
	-- closed rice cooker).
	if st.def.Servings then
		clearFood(st)
	else
		showFood(st, held)
	end
	setEffects(st, true)
	animate(st, true)
	st.token += 1
	local token = st.token
	task.delay(duration, finishCooking, st, token)
	FoodService.Feedback(player, FoodConfig.Name(held) .. " added. Ready in " .. duration .. "s.", "info")
end

function actions.Collect(st, player)
	local model = st.model
	local output = model:GetAttribute("Output")
	FoodService.SetHeldItem(player, output)
	FoodService.ItemPrepared:Fire(player, output, model)
	local servings = model:GetAttribute("Servings")
	if typeof(servings) == "number" and servings > 1 then
		model:SetAttribute("Servings", servings - 1)
		return -- more servings left in the batch
	end
	model:SetAttribute("Servings", if st.def.Servings then 0 else nil)
	model:SetAttribute("Contents", nil)
	model:SetAttribute("Output", nil)
	clearFood(st)
	setState(st, "Available")
end

function actions.Convert(st, player, held)
	local result = st.def.Map[held]
	if not useSupply(player, FoodConfig.SupplyUsed(st.model:GetAttribute("StationType"), held)) then
		return
	end
	FoodService.SetHeldItem(player, result)
	if st.def.Label == "Packaging" then
		FoodService.ItemPackaged:Fire(player, result)
	end
	FoodService.Feedback(player, FoodConfig.Name(result) .. " ready.", "success")
end

local function renderAssembly(st)
	-- Stack what's on the board in recipe order so it looks like a burger.
	for key in st.layers or {} do
		clearFood(st, key)
	end
	st.layers = {}
	local have = FoodConfig.SplitList(st.model:GetAttribute("Contents"))
	local y = 0
	for _, id in st.def.Ingredients do
		if table.find(have, id) then
			local key = "layer_" .. id
			showFood(st, id, key, CFrame.new(0, y, 0))
			st.layers[key] = true
			y += 0.25
		end
	end
end

function actions.AddIngredient(st, player, held)
	local model = st.model
	local have = FoodConfig.SplitList(model:GetAttribute("Contents"))
	table.insert(have, held)
	FoodService.SetHeldItem(player, nil)
	model:SetAttribute("Contents", table.concat(have, ","))
	local missing = FoodConfig.MissingIngredients(st.def.Ingredients, have)
	if #missing == 0 then
		for key in st.layers or {} do
			clearFood(st, key)
		end
		st.layers = {}
		model:SetAttribute("Output", st.def.Recipe)
		setState(st, "Ready")
		showFood(st, st.def.Recipe)
		if st.ready then
			st.ready:Play()
		end
		FoodService.Feedback(player, FoodConfig.Name(st.def.Recipe) .. " assembled!", "success")
	else
		setState(st, "Loading")
		renderAssembly(st)
		FoodService.Feedback(player, "Still needed: " .. table.concat(missing, ", "), "info")
	end
end

function actions.TakeAssembled(st, player)
	local model = st.model
	local output = model:GetAttribute("Output")
	FoodService.SetHeldItem(player, output)
	FoodService.ItemPrepared:Fire(player, output, model)
	model:SetAttribute("Contents", "")
	model:SetAttribute("Output", nil)
	clearFood(st)
	setState(st, "Available")
end

local function renderPass(st, list)
	for key in st.slots or {} do
		clearFood(st, key)
	end
	st.slots = {}
	for i, id in list do
		local key = "slot" .. i
		-- Two rows of three: counter top and the heated shelf above.
		local row = if i <= 3 then 0 else 1
		local col = (i - 1) % 3
		showFood(st, id, key, CFrame.new(-0.2, row * 2.38, (col - 1) * 1.5))
		st.slots[key] = true
	end
	FoodService.PassChanged:Fire(st.model, table.clone(list))
end

function actions.PlaceOnPass(st, player, held)
	local list = FoodConfig.SplitList(st.model:GetAttribute("Contents"))
	table.insert(list, held)
	FoodService.SetHeldItem(player, nil)
	st.model:SetAttribute("Contents", table.concat(list, ","))
	setState(st, "Ready")
	renderPass(st, list)
end

function actions.TakeFromPass(st, player)
	local list = FoodConfig.SplitList(st.model:GetAttribute("Contents"))
	local id = table.remove(list)
	FoodService.SetHeldItem(player, id)
	st.model:SetAttribute("Contents", table.concat(list, ","))
	setState(st, if #list > 0 then "Ready" else "Available")
	renderPass(st, list)
end

function actions.Discard(_st, player, held)
	FoodService.SetHeldItem(player, nil)
	FoodService.Feedback(player, FoodConfig.Name(held) .. " thrown away.", "info")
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
	local action, _, reason = FoodConfig.Evaluate(FoodConfig.ReadStation(st.model), held)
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
		light = model:FindFirstChild("StatusLight"),
		emitters = {},
		token = 0,
	}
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
	if def.Kind == "Cooker" or def.Kind == "Assembly" then
		st.ready = makeAudio(soundPart, "Ready", false)
	end

	-- Fresh runtime state (a saved place may hold stale attributes).
	if def.Kind == "Assembly" or def.Kind == "Pass" then
		model:SetAttribute("Contents", "")
	else
		model:SetAttribute("Contents", nil)
	end
	model:SetAttribute("Output", nil)
	model:SetAttribute("CookStart", nil)
	if def.Servings then
		model:SetAttribute("Servings", 0)
	end
	local item = model:GetAttribute("Item")
	local empty = def.Kind == "Supply" and item and InventoryService.Get(item) <= 0
	setState(st, if model:GetAttribute("Enabled") == false or empty then "Unavailable" else "Available")
	animate(st, false)

	-- Enabled / Stock can be changed by future systems (power cut, restock).
	model:GetAttributeChangedSignal("Enabled"):Connect(function()
		if model:GetAttribute("Enabled") == false then
			setState(st, "Unavailable")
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
-- Public API (for future systems)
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

-- Restocking hook (kept from Phase 1): sets the stock of the supply a bin holds.
-- Stock now lives in InventoryService; this just forwards to it.
function StationService.SetStock(model: Model, amount: number)
	local item = model:GetAttribute("Item")
	if item then
		InventoryService.Set(item, amount)
	end
end

-- Items currently waiting on an order pass (for future order matching).
function StationService.GetPassItems(model: Model): { string }
	return FoodConfig.SplitList(model:GetAttribute("Contents"))
end

-- Removes one item from a pass (e.g. handed to a customer). Returns true if found.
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
