--!strict
--[[
	Daily
	Things that change once a day, derived from the DATE rather than stored.

	Deriving beats storing here: every client and the server compute the same
	answer from the same UTC day with no replication, no drift and no state to
	migrate — and a player can see tomorrow's rotation coming, which is the part
	that actually brings them back.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ElementConfig = require(ReplicatedStorage.Shared.Config.ElementConfig)

local Daily = {}

-- YYYY-MM-DD in UTC, so a day rolls over at the same moment for everyone.
function Daily.key(): string
	return os.date("!%Y-%m-%d") :: string
end

-- A stable integer for today, used to index rotations.
function Daily.seed(): number
	local t = os.date("!*t")
	return (t :: any).year * 1000 + (t :: any).yday
end

--[[
	Which ISO-ish week we are in. Weeks start Monday; the exact epoch does not
	matter, only that it advances by one every seven days and that every machine
	computing it agrees.
]]
function Daily.weekSeed(): number
	return math.floor(os.time() / (7 * 24 * 60 * 60))
end

-- Seconds until the current week rolls over, for a countdown.
function Daily.weekRemaining(): number
	local week = 7 * 24 * 60 * 60
	return week - (os.time() % week)
end

--[[
	This week's world event, by index into a list the caller supplies. Derived
	rather than stored for the same reason as the featured element: no
	replication, no drift, and the rotation is predictable enough to plan around.
]]
function Daily.weekIndex(count: number): number
	return (Daily.weekSeed() % math.max(1, count)) + 1
end

--[[
	Today's featured element. Summons that include it roll on boosted luck, so
	there is a reason to log in on a PARTICULAR day rather than "sometime".
	Rotating through the list by day means every element gets its turn.
]]
function Daily.featuredElement(): string
	local list = ElementConfig.List
	return list[(Daily.seed() % #list) + 1].id
end

return Daily
