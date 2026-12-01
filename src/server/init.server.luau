--!strict
-- Server entry point. Systems are required from here as they are built.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Version = require(ReplicatedStorage.Shared.Version)
local HelmetService = require(script.HelmetService)
local BikeService = require(script.BikeService)
local WeatherService = require(script.WeatherService)
local TunnelService = require(script.TunnelService)

print(`[{Version.name}] server {Version.version} started`)

WeatherService.start()
TunnelService.start()
HelmetService.start()
BikeService.start()
