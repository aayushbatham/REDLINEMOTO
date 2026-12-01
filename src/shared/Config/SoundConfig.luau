--!strict
-- Engine audio settings. The two audio files come from tools/audio/make_engine_sounds.py (original
-- synthesised inline-four set); to use real recordings, upload files with the same layout and swap the IDs.

local SoundConfig = {
	-- uploaded audio asset ids ("rbxassetid://..."); empty = engine audio off
	loopsAsset = "rbxassetid://112267018875714",
	shotsAsset = "rbxassetid://90550191582872",

	-- starter and catch: "Honda Cbr 600 1 (SFX)", an inline four from the Pro Sound Effects library that
	-- Roblox licenses for use in experiences. Times are seconds inside that recording.
	starter = {
		asset = "rbxassetid://9114817863",
		crank = NumberRange.new(0.09, 0.41), -- one burst of the starter motor
		crankSpeed = 0.97,
		catch = NumberRange.new(0.39, 1.15), -- fires up and settles
		volume = 1.4,
		engineFadeIn = 0.65, -- s the engine loops take to come in under the catch
	},

	-- tools/audio/make_engine_sounds.py mixes its preview with the same numbers (MIX)
	volume = {
		engine = 0.72, -- exhaust bus: engine loops and starter
		click = 0.8, -- gear change click (your own is heard directly, not muffled by the helmet)
		others = 0.8, -- other riders, multiplied on top
	},

	-- wind at the rider, by road speed; you only hear your own
	wind = {
		low = 0.85, -- buffeting
		high = 0.55, -- rush / hiss
		lowFrom = 15, -- km/h where each layer starts
		highFrom = 55,
		full = 220, -- km/h at full strength
		helmet = { low = 1.0, high = 0.6 }, -- first person with the helmet on
		open = { low = 0.8, high = 1.0 },
	},

	-- exhaust loudness, cycled in game
	exhausts = {
		{ name = "Stock", volume = 0.82 },
		{ name = "Sport", volume = 1.0 },
		{ name = "Race", volume = 1.18 },
	},
	defaultExhaust = 2,

	-- engine heard through the helmet shell (first person with helmet on)
	helmetCutoff = 2600, -- Hz
	helmetVolume = 0.8,

	-- where the sound comes from, in the bike frame (studs): right-hand silencer
	exhaustPosition = Vector3.new(0.55, 1.25, 1.9),
	rolloff = { [0] = 1, [12] = 1, [40] = 0.5, [100] = 0.22, [300] = 0.06, [700] = 0 },
	cullDistance = 750,
}

return table.freeze(SoundConfig)
