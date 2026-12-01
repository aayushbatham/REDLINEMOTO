--!optimize 2
--!strict
-- Film grain, after "FilmGrain.lua" by t003z (supplied by the project owner): random pixels in an
-- EditableImage tiled over the screen. Changes from the original: settings live in GraphicsConfig, a few
-- frames are generated once and shuffled instead of 40,000 new pixels every frame, and if the experience
-- does not allow EditableImage it falls back to Roblox's built-in noise texture.

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.GraphicsConfig)

local Grain = {}

local FALLBACK = "rbxasset://textures/noise.dds"

local function label(gui: ScreenGui, tile: number, transparency: number): ImageLabel
	local image = Instance.new("ImageLabel")
	image.Name = "Grain"
	image.AnchorPoint = Vector2.one * 0.5
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.new(1, tile * 2, 1, tile * 2)
	image.BackgroundTransparency = 1
	image.ImageTransparency = transparency
	image.ScaleType = Enum.ScaleType.Tile
	image.TileSize = UDim2.fromOffset(tile, tile)
	image.Parent = gui
	return image
end

local function noiseFrame(pixels: number, monochrome: boolean): buffer
	local data = buffer.create(pixels * 4)
	for i = 0, pixels - 1 do
		local colour = if monochrome then math.random(0, 255) * 0x010101 else math.random(0, 0xFFFFFF)
		buffer.writeu32(data, i * 4, colour + 0xFF000000)
	end
	return data
end

local function textureGrain(gui: ScreenGui)
	local layers = {}
	local tiles = Config.grain.fallbackTiles
	local transparency = (1 - Config.grain.opacity) ^ (1 / #tiles) -- stacked layers multiply
	for _, tile in tiles do
		local image = label(gui, tile, transparency)
		image.Image = FALLBACK
		table.insert(layers, { image = image, tile = tile })
	end
	local wait = 0
	RunService.PreRender:Connect(function(dt)
		if wait > 0 then
			wait -= dt
			return
		end
		wait = 1 / 24
		for _, layer in layers do
			local reach = layer.tile // 2
			layer.image.Position = UDim2.new(0.5, math.random(-reach, reach), 0.5, math.random(-reach, reach))
		end
	end)
end

local function editableGrain(gui: ScreenGui): boolean
	local cfg = Config.grain
	local size = Vector2.one * cfg.resolution
	local frames = {}
	for i = 1, cfg.frames do
		frames[i] = noiseFrame(cfg.resolution * cfg.resolution, cfg.monochrome)
	end
	-- Without permission the image may be created, even written once, and fail afterwards: every write is
	-- guarded, and the first failure switches to the fallback (an unreadable image shows as a checkerboard).
	local tile = math.floor(cfg.resolution * cfg.scale)
	local ok, result = pcall(function()
		local created = AssetService:CreateEditableImage({ Size = size })
		assert(created, "out of editable image memory")
		created:WritePixelsBuffer(Vector2.zero, size, frames[1])
		return created
	end)
	if not ok then
		warn("[Grain] EditableImage unavailable (Experience Settings > Security > Allow Mesh / Image APIs);"
			.. ` using the built-in noise texture. {result}`)
		return false
	end
	local image = result :: EditableImage

	local grain = label(gui, tile, 1 - cfg.opacity)
	grain.ResampleMode = Enum.ResamplerMode.Pixelated
	grain.ImageContent = Content.fromObject(image)

	local current, wait = 1, 0
	local connection: RBXScriptConnection
	connection = RunService.PreRender:Connect(function(dt)
		if wait > 0 then
			wait -= dt
			return
		end
		wait = cfg.update
		current = (current + math.random(1, cfg.frames - 1) - 1) % cfg.frames + 1 -- never the same twice
		local written, problem = pcall(image.WritePixelsBuffer, image, Vector2.zero, size, frames[current])
		if not written then
			connection:Disconnect()
			grain:Destroy()
			image:Destroy()
			warn(`[Grain] {problem} Using the built-in noise texture.`)
			textureGrain(gui)
			return
		end
		grain.Position = UDim2.new(0.5, math.random(-tile, tile) // 2, 0.5, math.random(-tile, tile) // 2)
	end)
	return true
end

function Grain.start()
	if not Config.grain.enabled then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "RedlineGrain"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = 2147483647 -- over everything, like film
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	if not editableGrain(gui) then
		textureGrain(gui)
	end
end

return Grain
