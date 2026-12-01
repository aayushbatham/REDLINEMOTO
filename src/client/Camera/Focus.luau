--!strict
-- Depth of field, only while zooming. The third-party module (client/ThirdParty/RealisticDOF) focuses on
-- whatever is in the middle of the view; this fades the blur in and out with the zoom and, on the bike,
-- focuses on the display when you zoom in on it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.GraphicsConfig)
local Lens = require(script.Parent.Lens)
local RealisticDOF = require(script.Parent.Parent.ThirdParty.RealisticDOF) :: any

local Focus = {}

local MIN, MAX = 0.05, 200 -- the module's focus range

-- distance to the bike's display if the view is pointed at it
local function dashDistance(camera: Camera, bike: Model): number?
	local display = bike:FindFirstChild("RedlineDisplay")
	if not (display and display:IsA("BasePart")) then
		return nil
	end
	local offset = display.Position - camera.CFrame.Position
	local angle = math.acos(math.clamp(offset.Unit:Dot(camera.CFrame.LookVector), -1, 1))
	return if angle < math.rad(Config.depthOfField.dashAngle) then offset.Magnitude else nil
end

-- ridden: the bike model being ridden
function Focus.start(isFirstPerson: () -> boolean, ridden: () -> Model?)
	local cfg = Config.depthOfField
	if not cfg.enabled then
		return
	end
	local camera = workspace.CurrentCamera

	local settings = RealisticDOF:GetDefaultSettings()
	settings.SmoothTransitions = true
	settings.TransitionTime = cfg.transitionTime
	settings.NearIntensity, settings.FarIntensity = 0, 0 -- nothing until you zoom
	settings.MinFocusDistance, settings.MaxFocusDistance = MIN, MAX
	RealisticDOF:ApplySettings(settings)
	RealisticDOF:Start()

	RunService:BindToRenderStep("RedlineFocus", Enum.RenderPriority.Camera.Value + 4, function()
		local live = RealisticDOF:GetSettings()
		local first = isFirstPerson()
		local bike = ridden()
		local zoom = Lens.amount()

		-- in first person the ray ignores your own body, in third person you are the subject
		live.FirstPersonThreshold = if first then 1000 else -1
		local dash = if bike and first then dashDistance(camera, bike) else nil
		live.MinFocusDistance, live.MaxFocusDistance = dash or MIN, dash or MAX

		local effect = camera:FindFirstChild("DynamicDepthOfField")
		if not (effect and effect:IsA("DepthOfFieldEffect")) then
			return
		end
		effect.Enabled = zoom > 0.001
		effect.InFocusRadius = math.max(cfg.zoomMinRadius, effect.FocusDistance * cfg.zoomRadius)
		effect.NearIntensity = cfg.zoomNear * zoom
		effect.FarIntensity = cfg.zoomFar * zoom
	end)
end

return Focus
