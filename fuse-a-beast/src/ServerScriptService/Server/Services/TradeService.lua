--!strict
--[[
	TradeService
	Player-to-player beast trading.

	Why it matters to retention: the Chamber eats duplicates, but a duplicate
	someone ELSE needs is worth more than fuel. Trading turns a dead spare into
	a reason to talk to the other seven people on the island, and it is the only
	system here whose value grows with the player count.

	THE SAFETY MODEL. Trading is where every Roblox game gets scammed, so the
	rules are deliberate:

	  - Both sides must confirm, and ANY change to either offer clears BOTH
	    confirmations. The classic scam is swapping your offer for something
	    worthless in the instant before the other person presses accept; here
	    that un-confirms them and they have to look again.
	  - Ownership is re-validated at the moment of the swap, not when the offer
	    was made. Between offering and confirming a beast can be fused away, and
	    the server must not move something that no longer exists.
	  - The swap is atomic in the only sense that matters here: everything is
	    removed first and only then added, after both sides have been checked,
	    so a failure part-way cannot duplicate a beast.
	  - A player is in at most one trade. Sessions are torn down on leave, on
	    cancel, and on completion.

	The client only ever NAMES beasts. It never says who owns what, and it never
	says a trade is done.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BeastConfig = require(Shared.Config.BeastConfig)
local VariantConfig = require(Shared.Config.VariantConfig)
local BeastInventory = require(Shared.Util.BeastInventory)
local Logger = require(Shared.Util.Logger).new("Trade")

local ServerNet = require(script.Parent.Parent.ServerNet)

local TradeService = { Name = "TradeService" }
local Registry: any

local MAX_OFFER = 6 -- beasts per side; keeps the panel readable and the swap cheap
local INVITE_TIMEOUT = 30

type Offer = { { beastId: string, variant: string } }

type Session = {
	a: number, -- userId
	b: number,
	offers: { [number]: Offer },
	confirmed: { [number]: boolean },
}

local _sessions: { [number]: Session } = {} -- userId -> the session they are in
local _invites: { [number]: { from: number, expires: number } } = {}

function TradeService:Init(registry)
	Registry = registry
end

local function other(session: Session, userId: number): number
	return session.a == userId and session.b or session.a
end

local function playerOf(userId: number): Player?
	return Players:GetPlayerByUserId(userId)
end

-- What each side sees. Both get the same shape, with `you` and `them` swapped,
-- so the client never has to work out which half of the session it is.
function TradeService:_push(session: Session)
	for _, userId in ipairs({ session.a, session.b }) do
		local player = playerOf(userId)
		if player then
			local them = other(session, userId)
			local themPlayer = playerOf(them)
			ServerNet.fire(player, "TradeUpdate", {
				withName = themPlayer and themPlayer.DisplayName or "?",
				withUserId = them,
				yourOffer = session.offers[userId],
				theirOffer = session.offers[them],
				youConfirmed = session.confirmed[userId] == true,
				theyConfirmed = session.confirmed[them] == true,
			})
		end
	end
end

function TradeService:_close(session: Session, reason: string?)
	for _, userId in ipairs({ session.a, session.b }) do
		_sessions[userId] = nil
		local player = playerOf(userId)
		if player then
			ServerNet.fire(player, "TradeClosed", { reason = reason })
		end
	end
end

-- ── Opening a trade ───────────────────────────────────────────────────────

function TradeService:request(player: Player, payload)
	if typeof(payload) ~= "table" or typeof(payload.targetUserId) ~= "number" then
		return
	end
	local target = playerOf(payload.targetUserId)
	if not target or target == player then
		return
	end
	if _sessions[player.UserId] or _sessions[target.UserId] then
		ServerNet.notify(player, "One of you is already trading.", "warn")
		return
	end

	_invites[target.UserId] = { from = player.UserId, expires = os.time() + INVITE_TIMEOUT }
	ServerNet.fire(target, "TradeInvite", { fromUserId = player.UserId, fromName = player.DisplayName })
	ServerNet.notify(player, "Trade request sent to " .. target.DisplayName .. ".", "info")
end

function TradeService:respond(player: Player, payload)
	if typeof(payload) ~= "table" then
		return
	end
	local invite = _invites[player.UserId]
	_invites[player.UserId] = nil
	if not invite or os.time() > invite.expires then
		return
	end

	local from = playerOf(invite.from)
	if not from then
		return
	end
	if payload.accept ~= true then
		ServerNet.notify(from, player.DisplayName .. " declined the trade.", "info")
		return
	end
	-- Re-check: either side could have started another trade while this invite
	-- was sitting on screen.
	if _sessions[player.UserId] or _sessions[from.UserId] then
		ServerNet.notify(player, "That trade is no longer available.", "warn")
		return
	end

	local session: Session = {
		a = from.UserId,
		b = player.UserId,
		offers = { [from.UserId] = {}, [player.UserId] = {} },
		confirmed = {},
	}
	_sessions[from.UserId] = session
	_sessions[player.UserId] = session
	self:_push(session)
end

-- ── Building an offer ─────────────────────────────────────────────────────

--[[
	Adds or removes one beast from the caller's side.

	Every change clears BOTH confirmations — see the safety model above. That is
	the single most important line in this file.
]]
function TradeService:offer(player: Player, payload)
	local session = _sessions[player.UserId]
	if not session or typeof(payload) ~= "table" then
		return
	end
	if typeof(payload.beastId) ~= "string" or typeof(payload.variant) ~= "string" then
		return
	end
	if not BeastConfig.ById[payload.beastId] or not VariantConfig.ById[payload.variant] then
		return
	end

	local data = Registry.DataService:get(player)
	if not data then
		return
	end

	local mine = session.offers[player.UserId]
	local index: number? = nil
	for i, entry in ipairs(mine) do
		if entry.beastId == payload.beastId and entry.variant == payload.variant then
			index = i
			break
		end
	end

	if payload.remove == true then
		if index then
			table.remove(mine, index)
		end
	else
		if #mine >= MAX_OFFER then
			ServerNet.notify(player, string.format("You can offer at most %d beasts.", MAX_OFFER), "warn")
			return
		end
		-- Offering the same entry twice needs that many copies, exactly like
		-- the Chamber's same-entry rule.
		local alreadyOffered = 0
		for _, entry in ipairs(mine) do
			if entry.beastId == payload.beastId and entry.variant == payload.variant then
				alreadyOffered += 1
			end
		end
		if BeastInventory.count(data.codex, payload.beastId, payload.variant) <= alreadyOffered then
			ServerNet.notify(player, "You don't have another of those to offer.", "warn")
			return
		end
		table.insert(mine, { beastId = payload.beastId, variant = payload.variant })
	end

	session.confirmed = {}
	self:_push(session)
end

function TradeService:confirm(player: Player, payload)
	local session = _sessions[player.UserId]
	if not session then
		return
	end
	session.confirmed[player.UserId] = (typeof(payload) == "table" and payload.confirmed ~= false) or false

	local bothConfirmed = session.confirmed[session.a] and session.confirmed[session.b]
	if not bothConfirmed then
		self:_push(session)
		return
	end
	self:_execute(session)
end

function TradeService:cancel(player: Player)
	local session = _sessions[player.UserId]
	if session then
		self:_close(session, player.DisplayName .. " cancelled the trade.")
	end
end

-- ── The swap ──────────────────────────────────────────────────────────────

-- Does this side still own everything it offered? Counted, not just checked,
-- so offering two of something you only have one of cannot slip through.
local function stillOwns(data, offer: Offer): boolean
	local needed: { [string]: number } = {}
	for _, entry in ipairs(offer) do
		local key = entry.beastId .. "|" .. entry.variant
		needed[key] = (needed[key] or 0) + 1
	end
	for key, count in pairs(needed) do
		local beastId, variant = string.match(key, "^(.-)|(.+)$")
		if not beastId or BeastInventory.count(data.codex, beastId, variant :: string) < count then
			return false
		end
	end
	return true
end

function TradeService:_execute(session: Session)
	local playerA, playerB = playerOf(session.a), playerOf(session.b)
	if not playerA or not playerB then
		self:_close(session, "The other player left.")
		return
	end
	local dataA = Registry.DataService:get(playerA)
	local dataB = Registry.DataService:get(playerB)
	if not dataA or not dataB then
		self:_close(session, "Trade failed — try again.")
		return
	end

	local offerA, offerB = session.offers[session.a], session.offers[session.b]
	if #offerA == 0 and #offerB == 0 then
		self:_close(session, "Nothing was offered.")
		return
	end

	-- Re-validate at the moment of the swap. An offered beast can be fused away
	-- between offering and confirming.
	if not stillOwns(dataA, offerA) or not stillOwns(dataB, offerB) then
		self:_close(session, "Trade failed — someone no longer owns what they offered.")
		return
	end

	-- Remove everything first, then add. Checking has already passed, so no
	-- removal can fail part-way and leave a beast in both inventories.
	for _, entry in ipairs(offerA) do
		BeastInventory.remove(dataA.codex, entry.beastId, entry.variant, 1)
	end
	for _, entry in ipairs(offerB) do
		BeastInventory.remove(dataB.codex, entry.beastId, entry.variant, 1)
	end
	for _, entry in ipairs(offerA) do
		BeastInventory.add(dataB.codex, entry.beastId, entry.variant, 1)
	end
	for _, entry in ipairs(offerB) do
		BeastInventory.add(dataA.codex, entry.beastId, entry.variant, 1)
	end

	-- A traded-away beast may have been on display or set as the active pet.
	for _, player in ipairs({ playerA, playerB }) do
		Registry.CollectionService:pruneOwnership(player)
		Registry.CollectionService:checkDexMilestones(player, Registry.DataService:get(player))
		Registry.StateSync:pushCodex(player)
		Registry.PetService:refresh(player)
		Registry.BeastService:refresh(player)
		ServerNet.notify(player, "Trade complete!", "success")
	end

	Registry.AnalyticsService:log(playerA, "trade", { gave = #offerA, got = #offerB })
	Logger:info("Trade:", playerA.Name, "x" .. #offerA, "<->", playerB.Name, "x" .. #offerB)
	self:_close(session)
end

function TradeService:Start()
	ServerNet.onEvent("RequestTrade", function(player, payload)
		self:request(player, payload)
	end)
	ServerNet.onEvent("RespondTrade", function(player, payload)
		self:respond(player, payload)
	end)
	ServerNet.onEvent("TradeOffer", function(player, payload)
		self:offer(player, payload)
	end)
	ServerNet.onEvent("TradeConfirm", function(player, payload)
		self:confirm(player, payload)
	end)
	ServerNet.onEvent("TradeCancel", function(player)
		self:cancel(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		_invites[player.UserId] = nil
		local session = _sessions[player.UserId]
		if session then
			self:_close(session, player.DisplayName .. " left.")
		end
	end)
end

return TradeService
