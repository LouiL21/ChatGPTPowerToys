--!strict
--[[
	EventConfig
	The weekly world event rotation.

	Two jobs, and the second is the reason this exists at all:

	 1. A world MODIFIER, so the same sanctuary plays differently week to week.
	 2. Gating the event-only beasts. BeastConfig has carried `event` tags since
	    the first build, and nothing ever switched one on — five beasts,
	    including a Secret, were unreachable content sitting in the data file.
	    A beast you can only catch during one week of the rotation is the
	    strongest reason this genre has to come back.

	Which event is live is DERIVED from the ISO week number rather than stored,
	so every server agrees without replication and players can see the rotation
	coming. See Daily.weekSeed.
]]

local EventConfig = {}

export type Event = {
	id: string, -- matches BeastConfig `event` tags
	name: string,
	blurb: string,
	color: { number },
	-- Multipliers applied while the event runs. Absent = 1.
	luck: number?, -- summon rarity roll
	fusionLuck: number?, -- Chamber upgrade odds and variant rolls
	essence: number?, -- sanctuary essence rate
	nodeSpeed: number?, -- element node emission rate
}

EventConfig.List = {
	{
		id = "summer_bloom",
		name = "Summer Bloom",
		blurb = "Sunpetal and the Blossom Sprite can be summoned. Nature is in full flood — nodes run hot.",
		color = { 120, 220, 110 },
		nodeSpeed = 1.6,
		luck = 1.25,
	},
	{
		id = "harvest_moon",
		name = "Harvest Moon",
		blurb = "The Pumpkin King walks. Everything your sanctuary produces is worth half again as much.",
		color = { 255, 150, 60 },
		essence = 1.5,
	},
	{
		id = "winter_freeze",
		name = "Winter Freeze",
		blurb = "Frostfang Alpha prowls the deep water — the only Secret you cannot fuse your way to.",
		color = { 140, 220, 255 },
		luck = 1.5,
		nodeSpeed = 1.3,
	},
	{
		id = "new_year",
		name = "Fireworks Festival",
		blurb = "The Fireworks Phoenix returns. The Chamber runs hot: every fusion climbs more easily.",
		color = { 255, 120, 200 },
		fusionLuck = 1.6,
	},
	{
		-- Modifier-only weeks. Without these the rotation would be four weeks
		-- long and every beast event would come round within a month, which is
		-- too often for "catch it while you can" to mean anything.
		id = "shardfall",
		name = "Shardfall",
		blurb = "The nodes will not stop. Double shard output all week — stock up for the Altar.",
		color = { 180, 160, 255 },
		nodeSpeed = 2,
	},
	{
		id = "deep_resonance",
		name = "Deep Resonance",
		blurb = "Something is pulling at the rarity tables. Summons and fusions both roll luckier.",
		color = { 255, 215, 130 },
		luck = 1.75,
		fusionLuck = 1.35,
	},
} :: { Event }

EventConfig.ById = {}
for _, event in ipairs(EventConfig.List) do
	EventConfig.ById[event.id] = event
end

return EventConfig
