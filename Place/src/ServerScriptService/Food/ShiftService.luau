-- ShiftService (ModuleScript)
-- Location: ServerScriptService > Food > ShiftService
--
-- Phase 3: the night-shift clock and the failure conditions. Nothing like
-- this existed before, so this is the ONE place for them (future Jabijabi /
-- menus should use this instead of adding another timer or game over).
--
--   Day 1..6, each DayLength seconds of play with a break at BreakAt.
--   Fail: DissatisfiedLimit unhappy customers (any time), or at day end the
--   Phase 2 stock-package objective (DeliveryConfig.Objective) is reached.
--
-- State is mirrored on ReplicatedStorage.Food.Shift (Configuration):
--   Day, Phase ("Waiting" | "Active" | "Break" | "DayComplete" | "Failed" | "Survived"),
--   TimeLeft (seconds of play left today), BreakLeft, Dissatisfied,
--   DissatisfiedLimit, Earnings (whole shift), DayEarnings, FailReason
--
-- API:
--   ShiftService.IsRunning() -> bool         (Active: customers spawn, patience runs)
--   ShiftService.GetPhase() -> string
--   ShiftService.AddDissatisfied(reason?)    (call once per unhappy customer)
--   ShiftService.AddEarnings(amount)
--   ShiftService.Fail(reason)
--   ShiftService.PhaseChanged (BindableEvent: phase, day)
--
-- Phase 5: the shift no longer starts on its own. It waits ("Waiting")
-- until a player presses PLAY on the main menu and finishes (or skips) the
-- intro and tutorial; their client then fires Remotes.StartShift. After the
-- last day is survived the shift goes back to "Waiting" (the main menu).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoodFolder = ReplicatedStorage:WaitForChild("Food")
local CustomerConfig = require(FoodFolder:WaitForChild("CustomerConfig"))
local DeliveryConfig = require(FoodFolder:WaitForChild("DeliveryConfig"))

local cfg = CustomerConfig.Shift

local ShiftService = {}
ShiftService.PhaseChanged = Instance.new("BindableEvent")

local status = FoodFolder:FindFirstChild("Shift")
if not status then
	status = Instance.new("Configuration")
	status.Name = "Shift"
	status.Parent = FoodFolder
end

local phase = "Waiting"
local day = 1
local played = 0 -- seconds of play today
local breakLeft = 0
local breakDone = false
local dissatisfied = 0
local earnings = 0
local dayEarnings = 0
local runToken = 0 -- bumps on every (re)start so old loops stop

local deliveryService -- required lazily (it requires FoodService etc.)

local function publish()
	status:SetAttribute("Day", day)
	status:SetAttribute("Days", cfg.Days)
	status:SetAttribute("Phase", phase)
	status:SetAttribute("TimeLeft", math.max(0, math.ceil(cfg.DayLength - played)))
	status:SetAttribute("BreakLeft", math.max(0, math.ceil(breakLeft)))
	status:SetAttribute("Dissatisfied", dissatisfied)
	status:SetAttribute("DissatisfiedLimit", cfg.DissatisfiedLimit)
	status:SetAttribute("Earnings", earnings)
	status:SetAttribute("DayEarnings", dayEarnings)
end

local function setPhase(p: string, reason: string?)
	phase = p
	status:SetAttribute("FailReason", reason or "")
	publish()
	ShiftService.PhaseChanged:Fire(p, day)
end

function ShiftService.IsRunning(): boolean
	return phase == "Active"
end

function ShiftService.GetPhase(): string
	return phase
end

function ShiftService.GetDay(): number
	return day
end

local function startDay(n: number)
	runToken += 1
	local token = runToken
	day = n
	played = 0
	breakLeft = 0
	breakDone = false
	dissatisfied = 0
	dayEarnings = 0
	setPhase("Active")
	-- One tick a second is enough for a clock shown in whole seconds.
	task.spawn(function()
		while token == runToken do
			task.wait(1)
			if token ~= runToken then
				return
			end
			if phase == "Active" then
				played += 1
				if not breakDone and played >= cfg.BreakAt then
					breakDone = true
					breakLeft = cfg.BreakLength
					setPhase("Break")
				elseif played >= cfg.DayLength then
					ShiftService.EndDay()
				else
					publish()
				end
			elseif phase == "Break" then
				breakLeft -= 1
				if breakLeft <= 0 then
					breakLeft = 0
					setPhase("Active")
				else
					publish()
				end
			end
		end
	end)
end

function ShiftService.Fail(reason: string)
	if phase == "Failed" or phase == "Survived" then
		return
	end
	runToken += 1
	setPhase("Failed", reason)
	local token = runToken
	task.delay(cfg.RestartAfterFail, function()
		if token == runToken then
			startDay(day) -- try the same day again
		end
	end)
end

function ShiftService.EndDay()
	if phase ~= "Active" and phase ~= "Break" then
		return
	end
	runToken += 1
	if cfg.CheckStockPackagesAtEnd and deliveryService then
		local n = deliveryService.GetObjectiveCount()
		if n >= DeliveryConfig.Objective.Threshold then
			ShiftService.Fail(n .. " stock deliveries were left unshelved.")
			return
		end
	end
	if day >= cfg.Days then
		setPhase("Survived")
		-- Demo finished: clients show the thank-you screen, then the menu.
		local token = runToken
		task.delay(cfg.BackToMenuAfterWin or 8, function()
			if token == runToken and phase == "Survived" then
				day = 1
				played = 0
				dissatisfied = 0
				earnings = 0
				dayEarnings = 0
				setPhase("Waiting")
			end
		end)
		return
	end
	setPhase("DayComplete")
	local token = runToken
	task.delay(cfg.BetweenDays, function()
		if token == runToken then
			startDay(day + 1)
		end
	end)
end

function ShiftService.AddDissatisfied(_reason: string?)
	if phase ~= "Active" and phase ~= "Break" then
		return
	end
	dissatisfied += 1
	publish()
	if dissatisfied >= cfg.DissatisfiedLimit then
		ShiftService.Fail(dissatisfied .. " customers left unhappy.")
	end
end

function ShiftService.AddEarnings(amount: number)
	if amount <= 0 then
		return
	end
	earnings += amount
	dayEarnings += amount
	publish()
end

-- Studio testing: skip ahead (seconds of play, or of the break).
function ShiftService.DebugAdvance(seconds: number)
	if phase == "Break" then
		breakLeft = math.max(1, breakLeft - seconds)
	elseif phase == "Active" then
		played = math.min(cfg.DayLength - 1, played + seconds)
	end
	publish()
end

-- A fresh shift from Day 1 (only from the main menu, i.e. while Waiting).
function ShiftService.NewShift(): boolean
	if phase ~= "Waiting" then
		return false
	end
	earnings = 0
	startDay(1)
	return true
end

-- Day 1 starts when a player's client says the intro / tutorial is done
-- (Remotes.StartShift). Later players joining mid-shift just join in.
function ShiftService.Start()
	local ok, ds = pcall(require, script.Parent:WaitForChild("DeliveryService"))
	if ok then
		deliveryService = ds
	end
	publish()
	local remotes = FoodFolder:WaitForChild("Remotes")
	local startRemote = remotes:FindFirstChild("StartShift") :: RemoteEvent
	if not startRemote then
		startRemote = Instance.new("RemoteEvent")
		startRemote.Name = "StartShift"
		startRemote.Parent = remotes
	end
	startRemote.OnServerEvent:Connect(function(player)
		if player.Parent then
			ShiftService.NewShift()
		end
	end)
end

return ShiftService
