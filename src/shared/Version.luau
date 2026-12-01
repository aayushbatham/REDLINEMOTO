--!strict
-- Single source of the build version, readable from both server and client.

local Version = {
	name = "Redline Moto",
	version = "0.1.0",
}

return table.freeze(Version)
