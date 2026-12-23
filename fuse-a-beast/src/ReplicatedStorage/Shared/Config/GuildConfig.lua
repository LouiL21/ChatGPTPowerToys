--!strict
--[[
	GuildConfig
	Tunables for guilds — the first system in the game whose value comes from
	other people rather than from numbers going up.

	The design rule: a guild must never make a solo player feel they are missing
	required power. Everything a guild grants is a MULTIPLIER on the idle
	economy, never combat power and never a drop-rate gate, because combat power
	is deliberately unpurchasable and the Beastdex has to stay completable alone.
	A guild makes the grind faster and gives you people to trade with; it does
	not unlock content.
]]

local GuildConfig = {}

GuildConfig.CREATE_COST_GEMS = 150 -- a real commitment, reachable in a session or two
GuildConfig.MAX_MEMBERS = 20
GuildConfig.NAME_MIN = 3
GuildConfig.NAME_MAX = 20
GuildConfig.MAX_LEVEL = 25

-- Essence needed to reach level N+1 from level N. Superlinear, so a big guild
-- outruns a small one but a small one is never hopeless.
GuildConfig.LEVEL_BASE_COST = 50000
GuildConfig.LEVEL_GROWTH = 1.55

--[[
	The perk. +4% sanctuary essence per guild level, so a maxed guild is a flat
	doubling. Chosen to be worth joining and not worth being bitter about: a
	solo player at the same altar level is at worst half the rate of a maxed
	guild member, which the offline cap and their own upgrades close quickly.
]]
GuildConfig.ESSENCE_PER_LEVEL = 0.04

function GuildConfig.costForLevel(level: number): number
	return math.floor(GuildConfig.LEVEL_BASE_COST * GuildConfig.LEVEL_GROWTH ^ (level - 1))
end

-- Total banked essence needed to BE level `level`.
function GuildConfig.totalForLevel(level: number): number
	local total = 0
	for i = 1, level - 1 do
		total += GuildConfig.costForLevel(i)
	end
	return total
end

-- Level implied by a bank balance. Walked rather than solved so the curve can
-- be changed freely without anyone having to redo the algebra.
function GuildConfig.levelFor(banked: number): number
	local level = 1
	while level < GuildConfig.MAX_LEVEL and banked >= GuildConfig.totalForLevel(level + 1) do
		level += 1
	end
	return level
end

--[[
	Guild names are the join key, so they must be unique, predictable to type,
	and safe to put in a DataStore key. Letters, numbers and single spaces only.
	Returns the trimmed name, or nil plus a reason.
]]
function GuildConfig.validateName(raw: string): (string?, string?)
	if typeof(raw) ~= "string" then
		return nil, "Enter a name."
	end
	local name = string.gsub(raw, "^%s+", "")
	name = string.gsub(name, "%s+$", "")
	name = string.gsub(name, "%s+", " ")

	if #name < GuildConfig.NAME_MIN then
		return nil, string.format("Names need at least %d characters.", GuildConfig.NAME_MIN)
	end
	if #name > GuildConfig.NAME_MAX then
		return nil, string.format("Names can be at most %d characters.", GuildConfig.NAME_MAX)
	end
	if string.match(name, "[^%w ]") then
		return nil, "Letters, numbers and spaces only."
	end
	return name, nil
end

-- The storage/join key: case-insensitive so "Night Fangs" and "night fangs"
-- are the same guild and cannot both be created.
function GuildConfig.keyFor(name: string): string
	return string.lower(name)
end

return GuildConfig
