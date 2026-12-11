-- DoorController (Script)
-- Location: ServerScriptService > Restaurant > DoorController
--
-- Runs every door tagged "RestaurantDoor" (built by RestaurantBuilder).
-- A door is a Model with one or two leaf Parts. Each leaf has attributes:
--   HingeLocal (Vector3): hinge axis offset from the leaf centre, in leaf space
--   OpenAngle  (number) : degrees to swing when opening (sign = direction)
-- Model attributes:
--   IsOpen (bool): current state (read it from other systems)
--   Locked (bool): set true from gameplay code to keep a door shut
--   RequestOpen (bool): set true from gameplay code to open it (Phase 4:
--     Jabijabi opens doors in his way); cleared again once handled
--
-- Collision follows the rules: closed leaves collide, open leaves don't.

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local TWEEN_INFO = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function setupDoor(model: Model)
	if model:GetAttribute("_DoorReady") then
		return
	end
	model:SetAttribute("_DoorReady", true)

	local leaves = {}
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") and child:GetAttribute("OpenAngle") ~= nil then
			local closed = child.CFrame
			local hinge = closed * CFrame.new(child:GetAttribute("HingeLocal") or Vector3.zero)
			local open = hinge * CFrame.Angles(0, math.rad(child:GetAttribute("OpenAngle")), 0) * hinge:ToObjectSpace(closed)
			table.insert(leaves, { part = child, closed = closed, open = open })
		end
	end
	if #leaves == 0 then
		return
	end

	local busy = false
	local function refreshPrompts()
		local isOpen = model:GetAttribute("IsOpen")
		local locked = model:GetAttribute("Locked")
		for _, leaf in leaves do
			local prompt = leaf.part:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt.ActionText = if locked and not isOpen then "Locked" elseif isOpen then "Close" else "Open"
			end
		end
	end

	local function setOpen(open: boolean)
		if busy or model:GetAttribute("IsOpen") == open then
			return
		end
		if open and model:GetAttribute("Locked") then
			return
		end
		busy = true
		model:SetAttribute("IsOpen", open)
		refreshPrompts()

		local lastTween
		for _, leaf in leaves do
			if open then
				leaf.part.CanCollide = false -- walk through as soon as it starts opening
			end
			lastTween = TweenService:Create(leaf.part, TWEEN_INFO, { CFrame = if open then leaf.open else leaf.closed })
			lastTween:Play()
		end
		lastTween.Completed:Wait()
		if not open then
			for _, leaf in leaves do
				leaf.part.CanCollide = true
			end
		end
		busy = false
	end

	for _, leaf in leaves do
		local prompt = leaf.part:FindFirstChildOfClass("ProximityPrompt")
		if prompt then
			prompt.Triggered:Connect(function()
				setOpen(not model:GetAttribute("IsOpen"))
			end)
		end
	end
	model:GetAttributeChangedSignal("Locked"):Connect(refreshPrompts)
	model:GetAttributeChangedSignal("RequestOpen"):Connect(function()
		if model:GetAttribute("RequestOpen") then
			model:SetAttribute("RequestOpen", nil)
			task.spawn(setOpen, true)
		end
	end)
	refreshPrompts()
end

for _, door in CollectionService:GetTagged("RestaurantDoor") do
	task.spawn(setupDoor, door)
end
CollectionService:GetInstanceAddedSignal("RestaurantDoor"):Connect(setupDoor)
