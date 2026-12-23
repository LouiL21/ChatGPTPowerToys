--!strict
--[[
	LeaderboardService
	Global, cross-server leaderboards — the strongest return hook in the game,
	because "am I still top ten?" is a question that only has an answer
	tomorrow.

	Three boards, chosen so they reward three different ways of playing rather
	than three flavours of the same grind:
	  collection — species/variant entries held (the completionist)
	  power      — strongest single beast (the fuser chasing variants)
	  ascension  — rebirths (the idle player going long)

	Implementation notes:

	  - OrderedDataStore, one per board. It is the only Roblox store that can
	    answer "top N" without reading every key, which is the whole job.
	  - Writes are THROTTLED and only happen when a player's value actually
	    changed. DataStore budget is per-server and shared with profile saves,
	    so a leaderboard that writes every tick will starve the thing that
	    actually matters.
	  - Reads are cached server-wide on a slow timer. Every player sees the same
	    cached page; nobody triggers a fetch by opening a menu.
	  - It degrades. In Studio without API access, and on any DataStore error,
	    the board falls back to the players on THIS server so the panel is never
	    empty and nothing throws.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BeastInventory = require(Shared.Util.BeastInventory)
local Format = require(Shared.Util.Format)
local Logger = require(Shared.Util.Logger).new("Leaderboard")

local LeaderboardService = { Name = "LeaderboardService" }
local Registry: any

local TOP_N = 10
local REFRESH_INTERVAL = 90 -- seconds between top-N fetches
local PUBLISH_INTERVAL = 120 -- seconds between pushing our players' scores

--[[
	`score` reads a loaded profile and returns an INTEGER, because
	OrderedDataStore only sorts integers. Power is floored; a fractional
	leaderboard position would not mean anything anyway.
]]
local BOARDS = {
	{
		key = "collection",
		title = "Collection",
		suffix = "entries",
		score = function(data): number
			return BeastInventory.variantEntries(data.codex)
		end,
	},
	{
		key = "power",
		title = "Strongest Beast",
		suffix = "power",
		score = function(data): number
			local beastId, variant = BeastInventory.strongest(data.codex)
			if not beastId then
				return 0
			end
			return math.floor(BeastInventory.stats(beastId, variant :: string).power)
		end,
	},
	{
		key = "ascension",
		title = "Ascensions",
		suffix = "rebirths",
		score = function(data): number
			return data.ascension.count
		end,
	},
}

local _stores: { [string]: OrderedDataStore? } = {}
local _cache: { [string]: { { name: string, value: number } } } = {}
local _published: { [number]: { [string]: number } } = {} -- userId -> board -> last written
local _available = true

function LeaderboardService:Init(registry)
	Registry = registry
	for _, board in ipairs(BOARDS) do
		_cache[board.key] = {}
	end
end

--[[
	Resolves (and caches) one board's store. A failure here is not fatal: it
	flips `_available` and every later call takes the local-only path.
]]
local function storeFor(key: string): OrderedDataStore?
	if not _available then
		return nil
	end
	if _stores[key] then
		return _stores[key]
	end
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore("FaB_LB_" .. key .. "_v1")
	end)
	if not ok or not store then
		_available = false
		Logger:warn("OrderedDataStores unavailable — leaderboards are this-server-only.")
		return nil
	end
	_stores[key] = store
	return store
end

-- Whoever is on this server right now, ranked. The fallback, and also what
-- fills the panel before the first global fetch lands.
function LeaderboardService:_localBoard(board): { { name: string, value: number } }
	local rows = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local data = Registry.DataService:get(player)
		if data then
			table.insert(rows, { name = player.DisplayName, value = board.score(data) })
		end
	end
	table.sort(rows, function(a, b)
		return a.value > b.value
	end)
	return rows
end

function LeaderboardService:_fetch(board)
	local store = storeFor(board.key)
	if not store then
		_cache[board.key] = self:_localBoard(board)
		return
	end

	local ok, pages = pcall(function()
		return store:GetSortedAsync(false, TOP_N)
	end)
	if not ok or not pages then
		-- Transient failures are normal under budget pressure; keep the last
		-- good page rather than blanking the board.
		Logger:warn("Fetch failed for", board.key)
		return
	end

	local rows = {}
	local okPage, page = pcall(function()
		return pages:GetCurrentPage()
	end)
	if not okPage then
		return
	end

	for _, entry in ipairs(page) do
		local userId = tonumber(entry.key)
		local name = "Player"
		if userId then
			-- GetNameFromUserIdAsync is a web call and throws for deleted
			-- accounts, so it is wrapped and falls back rather than killing the
			-- whole refresh.
			local okName, resolved = pcall(function()
				return Players:GetNameFromUserIdAsync(userId)
			end)
			if okName and resolved then
				name = resolved
			end
		end
		table.insert(rows, { name = name, value = entry.value })
	end
	_cache[board.key] = rows
end

--[[
	Writes one player's score, but only when it moved. The guard is the point:
	most ticks nobody's collection changed, and a write per player per board per
	tick would blow the server's DataStore budget for no benefit.
]]
function LeaderboardService:_publish(player: Player)
	local data = Registry.DataService:get(player)
	if not data then
		return
	end
	local seen = _published[player.UserId]
	if not seen then
		seen = {}
		_published[player.UserId] = seen
	end

	for _, board in ipairs(BOARDS) do
		local value = board.score(data)
		if value > 0 and seen[board.key] ~= value then
			local store = storeFor(board.key)
			if store then
				local ok = pcall(function()
					store:SetAsync(tostring(player.UserId), value)
				end)
				if ok then
					seen[board.key] = value
				end
			else
				seen[board.key] = value
			end
		end
	end
end

-- Client-facing copy of every board, small enough to ride along with a state push.
function LeaderboardService:snapshot()
	local out = {}
	for _, board in ipairs(BOARDS) do
		local rows = _cache[board.key] or {}
		if #rows == 0 then
			rows = self:_localBoard(board)
		end
		table.insert(out, {
			key = board.key,
			title = board.title,
			suffix = board.suffix,
			global = _available,
			rows = rows,
		})
	end
	return out
end

--[[
	Writes the cached rows onto the hub pillars.

	Finds the labels once and keeps them, because this runs on every refresh and
	walking the workspace three times a minute for parts that never move is
	waste for its own sake.
]]
local _faces: { [string]: TextLabel } = {}

function LeaderboardService:_paint()
	for _, board in ipairs(BOARDS) do
		local label = _faces[board.key]
		if not label or not label.Parent then
			local world = workspace:FindFirstChild("FaBWorld")
			local hub = world and world:FindFirstChild("Hub")
			local holder = hub and hub:FindFirstChild("Boards")
			local slab = holder and holder:FindFirstChild("Board_" .. board.key)
			local face = slab and slab:FindFirstChild("Face")
			label = face and face:FindFirstChild("Rows") :: TextLabel?
			if not label then
				continue
			end
			_faces[board.key] = label
		end

		local rows = _cache[board.key] or {}
		if #rows == 0 then
			rows = self:_localBoard(board)
		end
		local lines = {}
		for rank, row in ipairs(rows) do
			if rank > 8 then
				break
			end
			table.insert(lines, string.format("%d.  %s", rank, row.name))
			table.insert(lines, string.format("      %s %s", Format.abbreviate(row.value), board.suffix))
		end
		label.Text = #lines > 0 and table.concat(lines, "\n") or "Nobody has scored yet."
	end
end

function LeaderboardService:Start()
	Players.PlayerRemoving:Connect(function(player)
		-- Final write on the way out, so a session's progress lands even if the
		-- player leaves between publish ticks.
		self:_publish(player)
		_published[player.UserId] = nil
	end)

	task.spawn(function()
		while true do
			for _, board in ipairs(BOARDS) do
				self:_fetch(board)
			end
			-- Everyone shares one cached page, so opening the panel never costs
			-- a request.
			self:_paint()
			for _, player in ipairs(Players:GetPlayers()) do
				if Registry.DataService:isLoaded(player) then
					Registry.StateSync:push(player, { leaderboards = self:snapshot() })
				end
			end
			task.wait(REFRESH_INTERVAL)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(PUBLISH_INTERVAL)
			for _, player in ipairs(Players:GetPlayers()) do
				self:_publish(player)
			end
		end
	end)
end

return LeaderboardService
