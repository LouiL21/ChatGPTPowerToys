--!strict
--[[
	FusionChamberService
	The heart of the game: put TWO beasts you own into the Chamber.

	  Same species + same variant  →  chance to produce ONE of the NEXT variant
	                                  (Normal → Shiny → Golden → Rainbow → Void)
	  Different species            →  a HYBRID: rolls a brand-new beast from the
	                                  two parents' combined elements

	Why this shape works:
	  - Duplicates are never junk. A spare is fuel, so every summon matters.
	  - The variant ladder is effectively endless progression that costs no new
	    content, which keeps players busy between weekly beast drops.
	  - Hybrid fusion reuses the discovery roll, so combining a Fire beast and a
	    Water beast is how you find the Steam Serpent — the Beastdex fills by
	    experimenting with pairs rather than grinding one button.

	Everything is server-authoritative: ownership, the roll and the consume are
	all validated here; the client only nominates two beasts.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BeastConfig = require(Shared.Config.BeastConfig)
local VariantConfig = require(Shared.Config.VariantConfig)
local GameConfig = require(Shared.Config.GameConfig)
local BeastInventory = require(Shared.Util.BeastInventory)
local Format = require(Shared.Util.Format)

local ServerNet = require(script.Parent.Parent.ServerNet)

local FusionChamberService = { Name = "FusionChamberService" }
local Registry: any

local _lastFuse: { [number]: number } = {}
local FUSE_COOLDOWN = 0.6

function FusionChamberService:Init(registry)
	Registry = registry
end

-- Validates that the payload names two beasts the player actually owns, and
-- that they hold enough copies (two of the SAME entry needs a count of 2).
local function validatePair(data, a, b): boolean
	if typeof(a) ~= "table" or typeof(b) ~= "table" then
		return false
	end
	if typeof(a.beastId) ~= "string" or typeof(b.beastId) ~= "string" then
		return false
	end
	if typeof(a.variant) ~= "string" or typeof(b.variant) ~= "string" then
		return false
	end
	if not BeastConfig.ById[a.beastId] or not BeastConfig.ById[b.beastId] then
		return false
	end
	if not VariantConfig.ById[a.variant] or not VariantConfig.ById[b.variant] then
		return false
	end

	local sameEntry = a.beastId == b.beastId and a.variant == b.variant
	if sameEntry then
		return BeastInventory.count(data.codex, a.beastId, a.variant) >= 2
	end
	return BeastInventory.owns(data.codex, a.beastId, a.variant)
		and BeastInventory.owns(data.codex, b.beastId, b.variant)
end

-- Cost scales with the better parent's variant so late fusions stay meaningful.
function FusionChamberService:costFor(a, b): number
	local tier = math.max(VariantConfig.index(a.variant), VariantConfig.index(b.variant))
	return math.floor(GameConfig.CHAMBER_BASE_COST * GameConfig.CHAMBER_COST_GROWTH ^ (tier - 1))
end

-- Same species + same variant: roll for a variant upgrade.
function FusionChamberService:_variantFuse(player: Player, data, beastId: string, variantId: string)
	local variant = VariantConfig.get(variantId)
	local nextVariant = VariantConfig.next(variantId)

	if not nextVariant then
		ServerNet.notify(player, "Void is the highest variant — nothing to fuse into.", "warn")
		return nil
	end

	BeastInventory.remove(data.codex, beastId, variantId, 2)

	-- Luck can improve the odds but never guarantees the upgrade.
	local chance = math.min(0.95, variant.upgradeChance * Registry.MonetizationService:getFusionLuck(player))
	local success = math.random() < chance
	local resultVariant = success and nextVariant or variantId
	-- On failure you get one back, so a fusion costs one beast rather than two.
	BeastInventory.add(data.codex, beastId, resultVariant, 1)

	if success then
		local ACHIEVEMENT_BY_VARIANT = {
			Shiny = "first_variant",
			Golden = "first_golden",
			Rainbow = "first_rainbow",
			Void = "first_void_variant",
		}
		local achievement = ACHIEVEMENT_BY_VARIANT[resultVariant]
		if achievement then
			Registry.QuestService:grantAchievement(player, achievement)
		end
	end

	local beast = BeastConfig.ById[beastId]
	return {
		kind = "variant",
		success = success,
		beastId = beastId,
		variant = resultVariant,
		name = VariantConfig.label(resultVariant, beast.name),
		rarity = beast.rarity,
		isNew = false,
	}
end

--[[
	Different species: roll a hybrid from the parents' combined elements.

	THE FLOOR RULE: the Chamber never hands back something weaker than the best
	beast you put in. Previously the roll was unconstrained, so feeding it two
	Epics could return a Common — you paid essence and two creatures to get
	something worse, which made hybrid fusion feel like a punishment.

	Three mechanisms enforce it, in order of preference:
	  1. The roll is floored at the better parent's RARITY.
	  2. The offspring inherits the HIGHER parent variant (it used to take the
	     lower). Rarity floor + higher variant is a proof, not a check: the
	     result's multipliers are each >= both parents', so its power and health
	     are too.
	  3. If nothing at or above that rarity is eligible for these elements, fall
	     back to the best that is and top the VARIANT up to cover the gap —
	     capped at one tier, so a near miss is compensated but two Secrets can
	     never launder a Common into a Rainbow.
	If even that cannot reach the floor, the fusion is refused and refunded
	rather than handing back a downgrade.

	HOW MUCH better is decided up front by GameConfig.CHAMBER_OUTCOME — by
	default 70% hold the line, 20% jump one rarity tier, 10% jump two. The band
	is chosen before the roll so the Chamber can ask for an exact rarity rather
	than "this or better" — otherwise the weighted rarity table would drift the
	real odds away from the advertised ones.

	Power and health share a multiplier (see BeastInventory.stats), so comparing
	power alone guarantees both.
]]
local MAX_VARIANT_COMPENSATION = 1

--[[
	Picks how many rarity tiers above the floor this fusion aims for.
	Chamber luck moves weight out of `same` into the upgrade bands, clamped so
	an upgrade never becomes the likely outcome.
]]
function FusionChamberService:_outcomeStep(player: Player, floorIndex: number): number
	-- Odds tighten as you climb; see GameConfig.CHAMBER_UPGRADE_BY_TIER.
	local bands = GameConfig.CHAMBER_UPGRADE_BY_TIER[floorIndex] or GameConfig.CHAMBER_OUTCOME
	local luck = Registry.MonetizationService:getFusionLuck(player)

	local slightly = bands.slightly * luck
	local better = bands.better * luck
	local total = slightly + better
	if total > 0 and total > GameConfig.CHAMBER_MAX_UPGRADE_CHANCE then
		-- Scale both down together so their ratio to each other is preserved.
		local scale = GameConfig.CHAMBER_MAX_UPGRADE_CHANCE / total
		slightly *= scale
		better *= scale
	end

	local roll = math.random()
	if roll < better then
		return 2
	elseif roll < better + slightly then
		return 1
	end
	return 0
end

function FusionChamberService:_hybridFuse(player: Player, data, a, b)
	local beastA = BeastConfig.ById[a.beastId]
	local beastB = BeastConfig.ById[b.beastId]

	-- Union of both parents' elements drives which offspring are eligible.
	local elements: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, list in ipairs({ beastA.elements, beastB.elements }) do
		for _, elementId in ipairs(list) do
			if not seen[elementId] then
				seen[elementId] = true
				table.insert(elements, elementId)
			end
		end
	end

	local floorPower =
		math.max(BeastInventory.stats(a.beastId, a.variant).power, BeastInventory.stats(b.beastId, b.variant).power)

	-- The better parent's rarity is the floor; the band says how far above it to
	-- aim.
	local rarityIndexOf = function(rarity: string): number
		return table.find(GameConfig.RARITY_ORDER, rarity) or 1
	end
	local floorIndex = math.max(rarityIndexOf(beastA.rarity), rarityIndexOf(beastB.rarity))
	local step = self:_outcomeStep(player, floorIndex)
	local targetIndex = math.min(#GameConfig.RARITY_ORDER, floorIndex + step)

	-- Walk down from the target to the floor, taking the first rarity that has
	-- anything eligible. A pair whose elements have no Mythic, say, still gets
	-- its upgrade band honoured as far as the content allows.
	local eligible = Registry.FusionService:eligibleByElements(elements)
	local result
	for index = targetIndex, floorIndex, -1 do
		local candidates = eligible[GameConfig.RARITY_ORDER[index]]
		if candidates and #candidates > 0 then
			result = candidates[math.random(1, #candidates)]
			break
		end
	end

	if not result then
		-- Nothing at or above the floor exists for these elements; take the best
		-- available and make up the difference in variant instead.
		result = Registry.FusionService:rollFromElements(player, elements)
	end
	if not result then
		ServerNet.notify(player, "These two produced nothing. Try a different pair.", "warn")
		return nil
	end

	-- The offspring inherits the HIGHER parent variant, then climbs if it still
	-- falls short of the floor.
	local startIndex = math.max(VariantConfig.index(a.variant), VariantConfig.index(b.variant))
	local ceiling = math.min(#VariantConfig.Order, startIndex + MAX_VARIANT_COMPENSATION)
	local inheritedIndex = startIndex
	while
		BeastInventory.stats(result.id, VariantConfig.Order[inheritedIndex]).power < floorPower
		and inheritedIndex < ceiling
	do
		inheritedIndex += 1
	end
	local inherited = VariantConfig.Order[inheritedIndex]

	if BeastInventory.stats(result.id, inherited).power < floorPower then
		ServerNet.notify(
			player,
			string.format("Nothing born of %s could match those two. Try a pair with more elements.", table.concat(elements, "+")),
			"warn"
		)
		return nil
	end

	BeastInventory.remove(data.codex, a.beastId, a.variant, 1)
	BeastInventory.remove(data.codex, b.beastId, b.variant, 1)

	local isNew = BeastInventory.add(data.codex, result.id, inherited, 1)

	if isNew then
		local reward = GameConfig.NEW_DISCOVERY_GEM_REWARD[result.rarity] or 0
		if reward > 0 then
			Registry.CurrencyService:add(player, "gems", reward)
		end
		data.stats.totalDiscoveries += 1
		Registry.QuestService:onDiscovery(player, result.rarity)
		Registry.AnalyticsService:log(player, "beast_discovered", { id = result.id, rarity = result.rarity })
	end

	return {
		kind = "hybrid",
		success = true,
		beastId = result.id,
		variant = inherited,
		name = VariantConfig.label(inherited, result.name),
		rarity = result.rarity,
		isNew = isNew,
	}
end

function FusionChamberService:fuse(player: Player, payload)
	local data = Registry.DataService:get(player)
	if not data then
		return
	end
	if typeof(payload) ~= "table" then
		return
	end

	-- The Chamber is a tycoon unlock, not available from the start.
	if not data.plot.purchasedPads["fusion_chamber"] then
		ServerNet.notify(player, "Build the Fusion Chamber on your plot first!", "warn")
		return
	end

	local now = os.clock()
	if _lastFuse[player.UserId] and now - _lastFuse[player.UserId] < FUSE_COOLDOWN then
		return
	end

	local a, b = payload.a, payload.b
	if not validatePair(data, a, b) then
		ServerNet.notify(player, "You don't own both of those beasts.", "warn")
		return
	end

	local cost = self:costFor(a, b)
	if not Registry.CurrencyService:trySpend(player, "essence", cost) then
		ServerNet.notify(player, "The Chamber needs more essence to run.", "warn")
		return
	end

	_lastFuse[player.UserId] = now

	local sameEntry = a.beastId == b.beastId and a.variant == b.variant
	local result
	if sameEntry then
		result = self:_variantFuse(player, data, a.beastId, a.variant)
	else
		result = self:_hybridFuse(player, data, a, b)
	end

	if not result then
		Registry.CurrencyService:add(player, "essence", cost) -- refund a no-op fusion
		return
	end

	data.stats.totalFusions += 1
	Registry.QuestService:track(player, "fuse", 1)

	-- Prune anything that no longer exists out of the sanctuary / active pet.
	Registry.CollectionService:pruneOwnership(player)

	Registry.BeastService:playFusionBurst(player, result.rarity)
	ServerNet.fire(player, "FusionResult", result)
	Registry.StateSync:pushCodex(player)
	Registry.AnalyticsService:log(player, "chamber_fuse", { kind = result.kind, success = result.success })
end

--[[
	Fuses every available PAIR of one species+variant in a single call.

	Climbing the variant ladder means fusing the same two things over and over:
	with eight Emberlings that is four identical round-trips through the panel,
	and the ladder's whole shape assumes you will do it hundreds of times. Doing
	it by hand is not a decision, it is a chore, so the server offers to do the
	repetition.

	It is NOT a shortcut past the odds. Each pair rolls separately on exactly
	the same code path as a manual fusion, and each pair is charged separately —
	the only thing saved is the clicking.

	Bounded by MAX_BULK so one call cannot stall the server, and it stops the
	moment essence runs out rather than silently doing fewer than it said.
]]
local MAX_BULK = 25

function FusionChamberService:fuseAll(player: Player, payload)
	local data = Registry.DataService:get(player)
	if not data or typeof(payload) ~= "table" then
		return
	end
	if not data.plot.purchasedPads["fusion_chamber"] then
		ServerNet.notify(player, "Build the Fusion Chamber on your plot first!", "warn")
		return
	end
	if typeof(payload.beastId) ~= "string" or typeof(payload.variant) ~= "string" then
		return
	end
	if not BeastConfig.ById[payload.beastId] or not VariantConfig.ById[payload.variant] then
		return
	end
	if not VariantConfig.next(payload.variant) then
		ServerNet.notify(player, "Void is the highest variant — nothing to fuse into.", "warn")
		return
	end

	local now = os.clock()
	if _lastFuse[player.UserId] and now - _lastFuse[player.UserId] < FUSE_COOLDOWN then
		return
	end
	_lastFuse[player.UserId] = now

	local pick = { beastId = payload.beastId, variant = payload.variant }
	local cost = self:costFor(pick, pick)

	local upgraded, spent, done = 0, 0, 0
	while done < MAX_BULK do
		-- Re-counted every iteration: a successful roll changes the pool, and
		-- the last pair of a failed roll must not be fused with itself twice.
		if BeastInventory.count(data.codex, pick.beastId, pick.variant) < 2 then
			break
		end
		if not Registry.CurrencyService:trySpend(player, "essence", cost) then
			break
		end

		local result = self:_variantFuse(player, data, pick.beastId, pick.variant)
		if not result then
			Registry.CurrencyService:add(player, "essence", cost)
			break
		end

		spent += cost
		done += 1
		if result.success then
			upgraded += 1
		end
		data.stats.totalFusions += 1
	end

	if done == 0 then
		ServerNet.notify(player, "Nothing to fuse — you need two of the same beast and the essence for it.", "warn")
		return
	end

	Registry.QuestService:track(player, "fuse", done)
	Registry.CollectionService:pruneOwnership(player)
	Registry.BeastService:playFusionBurst(player, BeastConfig.ById[pick.beastId].rarity)

	local nextVariant = VariantConfig.next(pick.variant) :: string
	ServerNet.notify(
		player,
		string.format(
			"Fused %d pair%s for %s essence — %d became %s.",
			done,
			done == 1 and "" or "s",
			Format.abbreviate(spent),
			upgraded,
			nextVariant
		),
		upgraded > 0 and "success" or "info"
	)
	Registry.StateSync:pushCodex(player)
	Registry.AnalyticsService:log(player, "chamber_bulk", { pairs = done, upgraded = upgraded })
end

function FusionChamberService:Start()
	ServerNet.onEvent("ChamberFuse", function(player, payload)
		self:fuse(player, payload)
	end)
	ServerNet.onEvent("ChamberFuseAll", function(player, payload)
		self:fuseAll(player, payload)
	end)
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		_lastFuse[player.UserId] = nil
	end)
end

return FusionChamberService
