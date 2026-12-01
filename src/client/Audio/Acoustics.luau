--!strict
-- The room you are in. Sound chains routed through Acoustics.insert get a slap-back echo and a long
-- concrete reverb as you enter the tunnel, and stay dry in the open.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.WorldConfig)
local Tunnel = require(script.Parent.Parent.World.Tunnel)

local Acoustics = {}

type Chain = { echo: AudioEcho, reverb: AudioReverb }

local chains: { Chain } = {}
local running = false

local function connect(source: Instance, target: Instance, parent: Instance)
	local wire = Instance.new("Wire")
	wire.SourceInstance = source
	wire.TargetInstance = target
	wire.Parent = parent
end

local function apply(chain: Chain, amount: number)
	local a = Config.acoustics
	local dry = amount < 0.01
	chain.echo.Bypass = dry
	chain.reverb.Bypass = dry
	-- level rises from silence to the tunnel's value as you go in
	local fade = 20 * math.log10(math.max(amount, 0.001))
	chain.echo.WetLevel = math.max(-80, a.echoLevel + fade)
	chain.reverb.WetLevel = math.max(-80, a.wetLevel + fade)
end

local function update()
	local amount = Tunnel.shelter()
	for i = #chains, 1, -1 do
		local chain = chains[i]
		if chain.reverb.Parent == nil then
			table.remove(chains, i)
		else
			apply(chain, amount)
		end
	end
end

-- wires source -> echo -> reverb -> target; the effects live under `parent`
function Acoustics.insert(source: Instance, target: Instance, parent: Instance)
	local a = Config.acoustics
	local echo = Instance.new("AudioEcho")
	echo.DelayTime = a.echoDelay
	echo.Feedback = a.echoFeedback
	echo.DryLevel = 0
	echo.Parent = parent
	local reverb = Instance.new("AudioReverb")
	reverb.DecayTime = a.decayTime
	reverb.DecayRatio = a.decayRatio
	reverb.Density = 1
	reverb.Diffusion = 0.85
	reverb.EarlyDelayTime = a.earlyDelay
	reverb.LateDelayTime = a.lateDelay
	reverb.HighCutFrequency = a.highCut
	reverb.DryLevel = 0
	reverb.Parent = parent
	connect(source, echo, echo)
	connect(echo, reverb, reverb)
	connect(reverb, target, reverb)
	local chain: Chain = { echo = echo, reverb = reverb }
	apply(chain, Tunnel.shelter())
	table.insert(chains, chain)
	if not running then
		running = true
		RunService.Heartbeat:Connect(update)
	end
end

return Acoustics
