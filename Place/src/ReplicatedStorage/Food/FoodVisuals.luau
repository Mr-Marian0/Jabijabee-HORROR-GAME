-- FoodVisuals (ModuleScript)
-- Location: ReplicatedStorage > Food > FoodVisuals
--
-- Builds the simple part models used for food: what you carry, what sits on
-- a station, what waits on the pass. Shapes and colours come from
-- FoodConfig.Items[id].Visual, so swapping in real meshes later only means
-- changing this module.

local FoodConfig = require(script.Parent.FoodConfig)

local FoodVisuals = {}

-- Returns a Model whose pivot is the bottom-centre of the food.
-- anchored = true for food resting on a station, false for carried food.
function FoodVisuals.Make(itemId: string, anchored: boolean): Model?
	local item = FoodConfig.GetItem(itemId)
	if not item then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = itemId
	model:SetAttribute("ItemId", itemId)

	local primary
	for i, spec in item.Visual do
		local part = Instance.new("Part")
		part.Name = if i == 1 then "Base" else "Layer" .. i
		part.Size = spec.Size
		part.Color = spec.Color
		part.Material = spec.Material or Enum.Material.SmoothPlastic
		if spec.Shape then
			part.Shape = spec.Shape
		end
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Massless = true
		part.Anchored = anchored

		-- Cylinders lie along X in Roblox; stand them up so they read as discs.
		local height = if spec.Shape == Enum.PartType.Cylinder then spec.Size.X else spec.Size.Y
		local rot = if spec.Shape == Enum.PartType.Cylinder then CFrame.Angles(0, 0, math.rad(90)) else CFrame.identity
		part.CFrame = CFrame.new(0, (spec.Y or 0) + height / 2, 0) * rot
		part.Parent = model

		if primary then
			if not anchored then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = primary
				weld.Part1 = part
				weld.Parent = part
			end
		else
			primary = part
		end
	end
	model.PrimaryPart = primary
	-- Pivot = bottom-centre of the food (the origin it was built around).
	primary.PivotOffset = primary.CFrame:Inverse()
	return model
end

return FoodVisuals
