--!strict
-- Inside-helmet view. In first person, while the local character wears the helmet (or while it is being
-- pulled over the eyes), a client-only copy of the helmet interior (padding + eye-port gasket) is placed
-- around the camera, plus a light visor tint. As real 3D geometry it stays correct at any field of view
-- and is lit by the world; during the wearing animation it moves with the helmet, so the eye-port slides
-- down into place like in real life.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.FirstPersonConfig)

local HelmetView = {}

local RENDER_STEP = "RedlineHelmetView"
local player = Players.LocalPlayer
local visible = false

-- whether the helmet is around your eyes this frame (rain lands on its visor)
function HelmetView.visible(): boolean
	return visible
end

local function setVisible(model: Model, on: boolean)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = if on then 0 else 1
		end
	end
end

-- getState returns: isFirstPerson, helmetDelta (CFrame while animating near the head, else nil)
function HelmetView.start(
	isFirstPerson: () -> boolean,
	animator: { localDelta: CFrame?, localNearHead: boolean, localShell: BasePart? }
)
	local cfg = Config.helmet
	local camera = workspace.CurrentCamera

	local assets = ReplicatedStorage:WaitForChild("Assets", 10)
	local source = assets and assets:WaitForChild(cfg.interiorAssetName, 10)
	if not (source and source:IsA("Model")) then
		warn(`[HelmetView] ReplicatedStorage.Assets.{cfg.interiorAssetName} not found; inside-helmet view disabled`)
		return
	end

	local interior = source:Clone()
	for _, d in interior:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	setVisible(interior, false)
	-- Parented to the camera: rendered only for this player, never replicated or simulated.
	interior.Parent = camera

	local tint = Instance.new("ColorCorrectionEffect")
	tint.Name = "RedlineVisorTint"
	tint.TintColor = cfg.visorTint
	tint.Brightness = cfg.visorBrightness
	tint.Contrast = cfg.visorContrast
	tint.Enabled = false
	tint.Parent = camera

	local shown = false
	-- After the camera and head motion have produced this frame's final camera CFrame.
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 3, function()
		local character = player.Character
		local worn = character ~= nil and character:GetAttribute("HelmetWorn") == true
			and character:GetAttribute("HelmetAnim") == nil
		local target: CFrame? = nil
		if isFirstPerson() then
			if worn then
				target = camera.CFrame
			elseif animator.localDelta and animator.localNearHead then
				-- interior rigidly attached to the moving helmet
				target = animator.localDelta * camera.CFrame
			end
		end
		if target then
			interior:PivotTo(target)
		end
		local on = target ~= nil
		visible = on
		-- the animated shell and the interior swap in the same frame: no gap, no double view
		local shell = animator.localShell
		if shell then
			shell.LocalTransparencyModifier = if on then 1 else 0
		end
		if on ~= shown then
			shown = on
			setVisible(interior, on)
			tint.Enabled = on and worn
		elseif on then
			tint.Enabled = worn
		end
	end)
end

return HelmetView
