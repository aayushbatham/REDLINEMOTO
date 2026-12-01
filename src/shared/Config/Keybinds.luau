--!strict
-- Default key bindings. Kept in one place so a settings menu can rebind them later.
-- Mounting uses the bike's "Ride" prompt (F / gamepad X).

local Keybinds = {
	toggleHelmet = { Enum.KeyCode.H, Enum.KeyCode.ButtonY },
	toggleCamera = { Enum.KeyCode.V, Enum.KeyCode.ButtonSelect },
	zoom = { Enum.UserInputType.MouseButton2, Enum.KeyCode.ButtonR3 }, -- hold
	sprint = { Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonL3 }, -- hold, on foot
	swapShoulder = { Enum.KeyCode.C }, -- third person: character left or right of centre
	freeCursor = { Enum.KeyCode.LeftAlt, Enum.KeyCode.M }, -- toggle the locked mouse
	devMenu = { Enum.KeyCode.P }, -- developers: time of day and weather

	ride = {
		throttle = { Enum.KeyCode.W, Enum.KeyCode.Up },
		brake = { Enum.KeyCode.S, Enum.KeyCode.Down }, -- both brakes, front biased
		rearBrake = { Enum.KeyCode.Space, Enum.KeyCode.ButtonB },
		steerLeft = { Enum.KeyCode.A, Enum.KeyCode.Left },
		steerRight = { Enum.KeyCode.D, Enum.KeyCode.Right },
		ignition = { Enum.KeyCode.I, Enum.KeyCode.ButtonL3 }, -- Shift + I (or I): start / stop the engine
		tuck = { Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonA }, -- hold: duck
		shiftUp = { Enum.KeyCode.E, Enum.KeyCode.ButtonR1 },
		shiftDown = { Enum.KeyCode.Q, Enum.KeyCode.ButtonL1 },
		toggleAutomatic = { Enum.KeyCode.T, Enum.KeyCode.DPadUp },
		toggleAssists = { Enum.KeyCode.G, Enum.KeyCode.DPadDown },
		recover = { Enum.KeyCode.R, Enum.KeyCode.DPadLeft },
		exhaust = { Enum.KeyCode.B, Enum.KeyCode.DPadRight }, -- cycle stock / sport / race exhaust loudness
		dismount = { Enum.KeyCode.F, Enum.KeyCode.ButtonX },
		-- analog on gamepad
		throttleAnalog = Enum.KeyCode.ButtonR2,
		brakeAnalog = Enum.KeyCode.ButtonL2,
	},
}

return table.freeze(Keybinds)
