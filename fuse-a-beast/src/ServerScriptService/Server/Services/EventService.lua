--!strict
--[[
	EventService
	Runs the weekly world event.

	The event is DERIVED from the week number, never stored, so every server in
	the game agrees on what is live without any coordination — and a player can
	work out what is coming next, which is what makes "catch it while you can"
	a plan rather than a surprise.

	It owns two things:
	  - switching the matching BeastConfig `event` gate on, which is what makes
	    the five event-only beasts rollable at all;
	  - the world multipliers other services multiply into their own numbers.

	Services ASK for a multiplier rather than being pushed one, so there is no
	ordering problem at boot and no state to keep in sync.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local EventConfig = require(Shared.Config.EventConfig)
local Daily = require(Shared.Util.Daily)
local Logger = require(Shared.Util.Logger).new("Event")

local ServerNet = require(script.Parent.Parent.ServerNet)

local EventService = { Name = "EventService" }
local Registry: any

-- Checked often enough that a server running across the boundary rolls over
-- promptly, rarely enough to cost nothing.
local ROLLOVER_POLL = 60

local _current: EventConfig.Event? = nil

function EventService:Init(registry)
	Registry = registry
end

function EventService:current(): EventConfig.Event
	return _current or EventConfig.List[Daily.weekIndex(#EventConfig.List)]
end

--[[
	The live multiplier for one modifier kind ("luck", "fusionLuck", "essence",
	"nodeSpeed"). Always returns a usable number, so callers can multiply
	unconditionally rather than branching on whether an event is running.
]]
function EventService:multiplier(kind: string): number
	local event = self:current()
	return (event :: any)[kind] or 1
end

-- Client-facing snapshot, small enough to ride along with any state push.
function EventService:snapshot()
	local event = self:current()
	return {
		id = event.id,
		name = event.name,
		blurb = event.blurb,
		color = event.color,
		endsIn = Daily.weekRemaining(),
	}
end

--[[
	Switches the rotation to `event`, turning the previous one off first.

	Turning the old gate off matters as much as turning the new one on: leaving
	them all enabled would make every event beast permanently rollable, which is
	exactly the state that made them worthless.
]]
function EventService:_apply(event: EventConfig.Event)
	if _current and _current.id == event.id then
		return
	end
	if _current then
		Registry.MonetizationService:setEventActive(_current.id, false)
	end
	_current = event
	Registry.MonetizationService:setEventActive(event.id, true)
	Logger:info("Week event:", event.name)

	-- Tell everyone already playing, so a rollover mid-session is visible
	-- rather than silently changing the drop tables under them.
	for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
		if Registry.DataService:isLoaded(player) then
			Registry.StateSync:push(player, { event = self:snapshot() })
			ServerNet.notify(player, event.name .. " has begun! " .. event.blurb, "success")
		end
	end
end

function EventService:Start()
	self:_apply(EventConfig.List[Daily.weekIndex(#EventConfig.List)])

	task.spawn(function()
		while true do
			task.wait(ROLLOVER_POLL)
			self:_apply(EventConfig.List[Daily.weekIndex(#EventConfig.List)])
		end
	end)
end

return EventService
