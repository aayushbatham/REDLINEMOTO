--!strict
-- Builds the road tunnel through a long hill beside the test track. The walls and roof are solid (ride
-- into them and you crash). Lamp fittings glow here; each client gives the near ones real light.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config.WorldConfig)

local TunnelService = {}

local MAX = 2000 -- longest single part

function TunnelService.start()
	local cfg = Config.tunnel
	local old = workspace:FindFirstChild("RedlineTunnel")
	if old then
		old:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "RedlineTunnel"
	-- always present on every client: pieces must not pop in at 200 km/h
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	local function part(name: string, size: Vector3, position: Vector3, colour: Color3, material: Enum.Material,
		class: string?): BasePart
		local p = Instance.new((class or "Part") :: any) :: BasePart
		p.Name = name
		p.Size = size
		p.Position = position
		p.Color = colour
		p.Material = material
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end

	local length = cfg.toX - cfg.fromX
	local pieces = math.ceil(length / MAX)
	local step = length / pieces
	local inner = cfg.rightZ - cfg.leftZ
	local middle = (cfg.leftZ + cfg.rightZ) / 2
	local height, wall = cfg.height, cfg.wall
	local concrete = Color3.fromRGB(96, 96, 98)
	local tiles = Color3.fromRGB(190, 192, 188)
	local grass = Color3.fromRGB(66, 86, 48)
	local roofTop = height + wall

	for i = 1, pieces do
		local x = cfg.fromX + (i - 0.5) * step
		for _, side in { { z = cfg.leftZ, out = -1 }, { z = cfg.rightZ, out = 1 } } do
			part("Wall", Vector3.new(step, height, wall), Vector3.new(x, height / 2, side.z + side.out * wall / 2),
				concrete, Enum.Material.Concrete)
			-- pale panels along the foot of the walls, and a dark line above them
			part("Panel", Vector3.new(step, 7, 0.2), Vector3.new(x, 3.5, side.z - side.out * 0.1), tiles,
				Enum.Material.SmoothPlastic)
			part("Stripe", Vector3.new(step, 0.5, 0.24), Vector3.new(x, 7.4, side.z - side.out * 0.12),
				Color3.fromRGB(40, 42, 46), Enum.Material.SmoothPlastic)
			-- angled haunch where wall meets roof
			local haunch = part("Haunch", Vector3.new(step, 0.6, 8), Vector3.zero, concrete, Enum.Material.Concrete)
			haunch.CFrame = CFrame.new(x, height - 2.8, side.z - side.out * 2.8)
				* CFrame.Angles(math.rad(-45 * side.out), 0, 0)
			-- the hillside falling away outside the walls
			local slope = part("Slope", Vector3.new(step, roofTop + 14, 52), Vector3.zero, grass,
				Enum.Material.Grass, "WedgePart")
			slope.CFrame = CFrame.new(x, (roofTop + 14) / 2, side.z + side.out * (wall + 26))
				* CFrame.Angles(0, if side.out > 0 then math.pi else 0, 0)
		end
		part("Roof", Vector3.new(step, wall, inner + wall * 2), Vector3.new(x, height + wall / 2, middle),
			Color3.fromRGB(74, 74, 76), Enum.Material.Concrete)
		part("Hill", Vector3.new(step, 14, inner + wall * 2), Vector3.new(x, roofTop + 7, middle), grass,
			Enum.Material.Grass)
	end

	-- concrete portals at both mouths
	for _, x in { cfg.fromX - 1.5, cfg.toX + 1.5 } do
		local lintel = roofTop + 15 - height
		part("PortalTop", Vector3.new(3, lintel, inner + wall * 2 + 8), Vector3.new(x, height + lintel / 2, middle),
			Color3.fromRGB(140, 138, 132), Enum.Material.Concrete)
		for _, side in { { z = cfg.leftZ, out = -1 }, { z = cfg.rightZ, out = 1 } } do
			part("PortalSide", Vector3.new(3, height, wall + 4), Vector3.new(x, height / 2, side.z + side.out * (wall + 4) / 2),
				Color3.fromRGB(140, 138, 132), Enum.Material.Concrete)
		end
	end

	-- lamp fittings along both upper corners
	local count = math.floor(length / cfg.lampSpacing)
	for i = 1, count do
		local x = cfg.fromX + (i - 0.5) * cfg.lampSpacing
		for _, side in { { z = cfg.leftZ, out = -1 }, { z = cfg.rightZ, out = 1 } } do
			local lamp = part("Lamp", Vector3.new(7, 0.35, 1.1),
				Vector3.new(x, height - 5.6, side.z - side.out * 0.75), Color3.fromRGB(255, 214, 150), Enum.Material.Neon)
			lamp.CanCollide = false
			lamp.CanQuery = false
			lamp.CastShadow = false
			CollectionService:AddTag(lamp, "RedlineTunnelLamp")
		end
	end

	model.Parent = workspace
end

return TunnelService
