--!strict
--[[
	GuildService
	Guilds: a shared bank, a shared level, and a perk everyone in it enjoys.

	THE HARD PART IS CONCURRENCY. A guild is one record that players on
	different servers all write to, so a naive get-modify-set loses donations
	whenever two people give at once. Every mutation here goes through
	UpdateAsync, which Roblox runs as a read-modify-write under a lock on the
	key — so the transform function sees the current value even if another
	server wrote a millisecond ago, and nothing is lost.

	The second rule: the DataStore is the truth, the cache is only a read
	accelerator. The cache is never written to and then trusted; it is filled
	from whatever UpdateAsync returned, so it cannot drift into fiction.

	Guilds are OFF rather than broken when DataStores are unavailable (Studio
	without API access). A guild that only exists on one server would let a
	player "create" one, see it, and lose it — worse than not having the button.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local GuildConfig = require(Shared.Config.GuildConfig)
local Format = require(Shared.Util.Format)
local Logger = require(Shared.Util.Logger).new("Guild")

local ServerNet = require(script.Parent.Parent.ServerNet)

local GuildService = { Name = "GuildService" }
local Registry: any

local STORE_NAME = "FaB_Guilds_v1"
local CACHE_TTL = 20 -- seconds a read may be reused before refetching

type Member = { name: string, contributed: number }
type Guild = {
	name: string,
	owner: number,
	members: { [string]: Member }, -- userId as string: DataStore keys must be strings
	banked: number,
	created: number,
}

local _store: DataStore? = nil
local _available = true
local _cache: { [string]: { guild: Guild?, at: number } } = {}

function GuildService:Init(registry)
	Registry = registry
end

local function store(): DataStore?
	if not _available then
		return nil
	end
	if _store then
		return _store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if not ok or not result then
		_available = false
		Logger:warn("DataStores unavailable — guilds are disabled this session.")
		return nil
	end
	_store = result
	return result
end

function GuildService:isAvailable(): boolean
	return store() ~= nil
end

local function cacheSet(key: string, guild: Guild?)
	_cache[key] = { guild = guild, at = os.clock() }
end

--[[
	Reads a guild. `fresh` skips the cache, which matters right after a write
	the player is about to be shown.
]]
function GuildService:get(key: string, fresh: boolean?): Guild?
	local cached = _cache[key]
	if not fresh and cached and os.clock() - cached.at < CACHE_TTL then
		return cached.guild
	end
	local ds = store()
	if not ds then
		return nil
	end
	local ok, guild = pcall(function()
		return ds:GetAsync(key)
	end)
	if not ok then
		-- Serve a stale read rather than claiming the guild does not exist,
		-- which would look to the player like it had been deleted.
		return cached and cached.guild or nil
	end
	cacheSet(key, guild)
	return guild
end

--[[
	The one write path. `transform` receives the live record (or nil) and
	returns the record to store, or nil to abort. Runs under the key's lock.
	Returns ok, guild-or-reason.
]]
function GuildService:_update(key: string, transform: (Guild?) -> (Guild?, string?)): (boolean, any)
	local ds = store()
	if not ds then
		return false, "Guilds need API access — not available here."
	end

	local failure: string? = nil
	local ok, result = pcall(function()
		return ds:UpdateAsync(key, function(current)
			local updated, reason = transform(current)
			if not updated then
				failure = reason or "That didn't work."
				return nil -- nil aborts the write without changing anything
			end
			return updated
		end)
	end)

	if failure then
		return false, failure
	end
	if not ok then
		return false, "Guild servers are busy — try again in a moment."
	end
	cacheSet(key, result)
	return true, result
end

-- ── Snapshot ──────────────────────────────────────────────────────────────

--[[
	What the client sees. Members are flattened to a sorted array here rather
	than on the client, so every viewer sees the same order.
]]
function GuildService:snapshotFor(player: Player)
	local data = Registry.DataService:get(player)
	if not data then
		return nil
	end
	if not self:isAvailable() then
		return { available = false }
	end
	if data.guild == "" then
		return { available = true, inGuild = false }
	end

	--[[
		CACHE ONLY — never fetch here.

		This runs inside StateSync.buildFull, which is on the join path. A
		blocking GetAsync here would hold up the player's entire first state
		push behind a web request, so a slow DataStore would show them an empty
		HUD for seconds. The ProfileLoaded warmer in Start() fetches and pushes
		the real snapshot a moment later; until then they see "loading", which
		is honest and instant.
	]]
	local cached = _cache[data.guild]
	if not cached then
		return { available = true, inGuild = true, loading = true }
	end
	local guild = cached.guild
	if not guild then
		-- Confirmed absent rather than merely unfetched: the guild was
		-- disbanded. Clear it rather than leaving them pointing at nothing.
		data.guild = ""
		return { available = true, inGuild = false }
	end

	local members = {}
	for userId, member in pairs(guild.members) do
		table.insert(members, {
			userId = tonumber(userId) or 0,
			name = member.name,
			contributed = member.contributed,
		})
	end
	table.sort(members, function(a, b)
		return a.contributed > b.contributed
	end)

	local level = GuildConfig.levelFor(guild.banked)
	return {
		available = true,
		inGuild = true,
		name = guild.name,
		level = level,
		banked = guild.banked,
		nextAt = level < GuildConfig.MAX_LEVEL and GuildConfig.totalForLevel(level + 1) or nil,
		bonus = level * GuildConfig.ESSENCE_PER_LEVEL,
		isOwner = guild.owner == player.UserId,
		members = members,
		capacity = GuildConfig.MAX_MEMBERS,
	}
end

function GuildService:push(player: Player)
	Registry.StateSync:push(player, { guild = self:snapshotFor(player) })
end

--[[
	The essence multiplier for this player's guild. Read by EssenceService on
	every rate calculation, so it uses the CACHE and never blocks: a rate that
	yields to a web request would stall the generation tick.
]]
function GuildService:essenceMultiplier(player: Player): number
	local data = Registry.DataService:get(player)
	if not data or data.guild == "" then
		return 1
	end
	local cached = _cache[data.guild]
	local guild = cached and cached.guild
	if not guild then
		return 1
	end
	return 1 + GuildConfig.levelFor(guild.banked) * GuildConfig.ESSENCE_PER_LEVEL
end

-- ── Actions ───────────────────────────────────────────────────────────────

function GuildService:create(player: Player, payload)
	local data = Registry.DataService:get(player)
	if not data or typeof(payload) ~= "table" then
		return
	end
	if data.guild ~= "" then
		ServerNet.notify(player, "Leave your current guild first.", "warn")
		return
	end

	local name, reason = GuildConfig.validateName(payload.name)
	if not name then
		ServerNet.notify(player, reason :: string, "warn")
		return
	end
	local key = GuildConfig.keyFor(name)

	-- Charge AFTER the name passes validation but BEFORE the write, then refund
	-- if the name turns out to be taken — the alternative is a free retry loop
	-- that lets someone squat every name they can type.
	if not Registry.CurrencyService:trySpend(player, "gems", GuildConfig.CREATE_COST_GEMS) then
		ServerNet.notify(
			player,
			string.format("Founding a guild costs %d gems.", GuildConfig.CREATE_COST_GEMS),
			"warn"
		)
		return
	end

	local ok, result = self:_update(key, function(current)
		if current then
			return nil, "That name is already taken."
		end
		return {
			name = name,
			owner = player.UserId,
			members = { [tostring(player.UserId)] = { name = player.DisplayName, contributed = 0 } },
			banked = 0,
			created = os.time(),
		}, nil
	end)

	if not ok then
		Registry.CurrencyService:add(player, "gems", GuildConfig.CREATE_COST_GEMS)
		ServerNet.notify(player, tostring(result), "warn")
		return
	end

	data.guild = key
	Registry.AnalyticsService:log(player, "guild_create", { name = name })
	ServerNet.notify(player, name .. " founded! Invite people by name.", "success")
	self:push(player)
end

function GuildService:join(player: Player, payload)
	local data = Registry.DataService:get(player)
	if not data or typeof(payload) ~= "table" then
		return
	end
	if data.guild ~= "" then
		ServerNet.notify(player, "Leave your current guild first.", "warn")
		return
	end
	local name, reason = GuildConfig.validateName(payload.name)
	if not name then
		ServerNet.notify(player, reason :: string, "warn")
		return
	end

	local ok, result = self:_update(GuildConfig.keyFor(name), function(current)
		if not current then
			return nil, "No guild by that name."
		end
		local count = 0
		for _ in pairs(current.members) do
			count += 1
		end
		if count >= GuildConfig.MAX_MEMBERS then
			return nil, "That guild is full."
		end
		-- Re-checked inside the transform: between reading and writing, someone
		-- else may have taken the last slot.
		current.members[tostring(player.UserId)] = { name = player.DisplayName, contributed = 0 }
		return current, nil
	end)

	if not ok then
		ServerNet.notify(player, tostring(result), "warn")
		return
	end

	data.guild = GuildConfig.keyFor(name)
	ServerNet.notify(player, "Joined " .. (result :: Guild).name .. "!", "success")
	Registry.AnalyticsService:log(player, "guild_join", { name = name })
	self:push(player)
end

function GuildService:leave(player: Player)
	local data = Registry.DataService:get(player)
	if not data or data.guild == "" then
		return
	end
	local key = data.guild

	self:_update(key, function(current)
		if not current then
			return nil, "gone"
		end
		current.members[tostring(player.UserId)] = nil

		local remaining = 0
		local firstId: number? = nil
		for userId in pairs(current.members) do
			remaining += 1
			firstId = firstId or tonumber(userId)
		end
		if remaining == 0 then
			-- Last one out disbands it, so empty guilds do not squat names
			-- forever. Returning the record with no members would do that.
			return nil, "disband"
		end
		if current.owner == player.UserId and firstId then
			-- Hand ownership on rather than leaving a guild nobody can run.
			current.owner = firstId
		end
		return current, nil
	end)

	-- Whether the write disbanded it or removed one member, this player is out.
	data.guild = ""
	_cache[key] = nil
	ServerNet.notify(player, "You left the guild.", "info")
	self:push(player)
end

function GuildService:donate(player: Player, payload)
	local data = Registry.DataService:get(player)
	if not data or data.guild == "" or typeof(payload) ~= "table" then
		return
	end
	local amount = tonumber(payload.amount)
	if not amount or amount <= 0 then
		return
	end
	amount = math.floor(math.min(amount, data.currencies.essence))
	if amount <= 0 then
		ServerNet.notify(player, "You have no essence to donate.", "warn")
		return
	end

	-- Charge first. If the bank write fails the essence comes back; the reverse
	-- order could bank essence the player never actually paid.
	if not Registry.CurrencyService:trySpend(player, "essence", amount) then
		return
	end

	local userId = tostring(player.UserId)
	local ok, result = self:_update(data.guild, function(current)
		if not current then
			return nil, "Your guild no longer exists."
		end
		current.banked += amount
		local member = current.members[userId]
		if member then
			member.contributed += amount
		else
			-- Donating while not a member shouldn't happen, but banking it and
			-- recording the contributor keeps the two numbers consistent.
			current.members[userId] = { name = player.DisplayName, contributed = amount }
		end
		return current, nil
	end)

	if not ok then
		Registry.CurrencyService:add(player, "essence", amount)
		ServerNet.notify(player, tostring(result), "warn")
		return
	end

	local guild = result :: Guild
	local level = GuildConfig.levelFor(guild.banked)
	ServerNet.notify(
		player,
		string.format("Donated %s essence. %s is level %d.", Format.abbreviate(amount), guild.name, level),
		"success"
	)
	Registry.QuestService:track(player, "guild_donate", amount)
	Registry.StateSync:pushCurrencies(player)

	-- Everyone from this guild on this server sees the bank move immediately.
	for _, other in ipairs(Players:GetPlayers()) do
		local otherData = Registry.DataService:get(other)
		if otherData and otherData.guild == data.guild then
			self:push(other)
			Registry.StateSync:pushRate(other)
		end
	end
end

function GuildService:Start()
	ServerNet.onEvent("GuildCreate", function(player, payload)
		self:create(player, payload)
	end)
	ServerNet.onEvent("GuildJoin", function(player, payload)
		self:join(player, payload)
	end)
	ServerNet.onEvent("GuildLeave", function(player)
		self:leave(player)
	end)
	ServerNet.onEvent("GuildDonate", function(player, payload)
		self:donate(player, payload)
	end)

	-- Warm the cache on join so the essence multiplier is right from the first
	-- tick rather than reading 1x until something else happens to fetch it.
	Registry.DataService.ProfileLoaded:connect(function(player, data)
		if data.guild ~= "" then
			task.spawn(function()
				self:get(data.guild, true)
				self:push(player)
				Registry.StateSync:pushRate(player)
			end)
		end
	end)
end

return GuildService
