--!strict
--[[
	TradeController
	The trade window: both offers side by side, two confirm buttons, a cancel.

	It renders ONLY what the server sent. It never decides whether an offer is
	valid, never assumes a click worked, and never shows a trade as complete —
	the server says so by closing the session. That matters more here than
	anywhere else in the game, because a trade window that lies is a scam
	vector even when the server is correct underneath.

	The confirm state is deliberately loud: the moment either side changes an
	offer the server clears both confirmations, and this panel shows that
	immediately, so "they swapped it at the last second" is visible rather than
	something you find out afterwards.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Remotes = require(Shared.Net.Remotes)
local BeastConfig = require(Shared.Config.BeastConfig)
local VariantConfig = require(Shared.Config.VariantConfig)
local BeastInventory = require(Shared.Util.BeastInventory)

local ClientState = require(script.Parent.Parent.ClientState)
local Create = require(script.Parent.Parent.UI.Create)
local Theme = require(script.Parent.Parent.UI.Theme)
local UI = require(script.Parent.Parent.UI.Components)

local TradeController = {}

local gui: ScreenGui
local panel: Frame?
local refs: { [string]: any } = {}
local latest: any = nil

local function beastLabel(beastId: string, variant: string): string
	local beast = BeastConfig.ById[beastId]
	return beast and VariantConfig.label(variant, beast.name) or "?"
end

function TradeController.init()
	gui = Create("ScreenGui", {
		Name = "FaBTrade",
		ResetOnSpawn = false,
		DisplayOrder = 7,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	}) :: ScreenGui
	UI.responsive(gui)
end

function TradeController.close()
	if panel then
		panel:Destroy()
		panel = nil
	end
	latest = nil
	refs = {}
end

local function offerColumn(parent: Instance, title: string, position: UDim2): ScrollingFrame
	local holder = UI.surface({
		Size = UDim2.fromOffset(238, 258),
		Position = position,
		BackgroundColor3 = Theme.panel,
		BorderSizePixel = 0,
		Parent = parent,
	}, false)
	UI.label(title, {
		Size = UDim2.new(1, -16, 0, 24),
		Position = UDim2.fromOffset(10, 6),
		Font = Theme.fontDisplay,
		TextSize = 15,
		TextColor3 = Theme.accentLight,
		Parent = holder,
	})
	local list = Create("ScrollingFrame", {
		Size = UDim2.new(1, -16, 1, -38),
		Position = UDim2.fromOffset(8, 32),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Theme.accentLight,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Parent = holder,
	}) :: ScrollingFrame
	Create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	return list
end

function TradeController._build()
	TradeController.close()

	local shade = Create("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(8, 6, 16),
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Parent = gui,
	}) :: Frame
	panel = shade

	local frame, _ = UI.panel(shade, "Trade", UDim2.fromOffset(520, 560))
	frame.Visible = true
	refs.frame = frame

	-- The shell's own X only hides the frame. Closing the window has to CANCEL
	-- the trade, or the server would keep a live session behind a dark screen.
	frame:GetPropertyChangedSignal("Visible"):Connect(function()
		if not frame.Visible and panel then
			Remotes.event("TradeCancel"):FireServer()
		end
	end)

	refs.withLabel = UI.label("", {
		Size = UDim2.new(1, -24, 0, 22),
		Position = UDim2.fromOffset(16, 60),
		Font = Theme.fontBold,
		TextSize = 14,
		TextColor3 = Theme.goldLight,
		Parent = frame,
	})

	refs.yours = offerColumn(frame, "YOUR OFFER", UDim2.fromOffset(14, 88))
	refs.theirs = offerColumn(frame, "THEIR OFFER", UDim2.fromOffset(266, 88))

	refs.status = UI.label("", {
		Size = UDim2.new(1, -24, 0, 36),
		Position = UDim2.fromOffset(16, 352),
		TextSize = 13,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Theme.textMuted,
		Parent = frame,
	})

	UI.label("TAP A BEAST BELOW TO ADD OR REMOVE IT", {
		Size = UDim2.new(1, -24, 0, 16),
		Position = UDim2.fromOffset(16, 388),
		Font = Theme.fontBold,
		TextSize = 10,
		TextColor3 = Theme.textMuted,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = frame,
	})

	refs.roster = Create("ScrollingFrame", {
		Size = UDim2.new(1, -28, 0, 86),
		Position = UDim2.fromOffset(14, 406),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Theme.accentLight,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Parent = frame,
	}) :: ScrollingFrame
	Create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = refs.roster })

	refs.confirm = UI.button("CONFIRM", Theme.green, {
		Size = UDim2.fromOffset(238, 48),
		Position = UDim2.fromOffset(14, 500),
		TextSize = 17,
		Parent = frame,
	})
	refs.confirm.MouseButton1Click:Connect(function()
		Remotes.event("TradeConfirm"):FireServer({ confirmed = not (latest and latest.youConfirmed) })
	end)

	local cancel = UI.button("CANCEL", Theme.red, {
		Size = UDim2.fromOffset(238, 48),
		Position = UDim2.fromOffset(266, 500),
		TextSize = 17,
		Parent = frame,
	})
	cancel.MouseButton1Click:Connect(function()
		Remotes.event("TradeCancel"):FireServer()
	end)
end

function TradeController.update(payload)
	if typeof(payload) ~= "table" then
		return
	end
	if not panel then
		TradeController._build()
	end
	latest = payload

	refs.withLabel.Text = "Trading with " .. tostring(payload.withName)

	local function fill(list: ScrollingFrame, offer, removable: boolean)
		UI.clear(list)
		if #offer == 0 then
			UI.label("— nothing yet —", {
				Size = UDim2.new(1, 0, 0, 24),
				TextSize = 12,
				TextColor3 = Theme.textMuted,
				TextXAlignment = Enum.TextXAlignment.Center,
				LayoutOrder = 1,
				Parent = list,
			})
			return
		end
		for index, entry in ipairs(offer) do
			local row = UI.button(beastLabel(entry.beastId, entry.variant), Theme.panelLight, {
				Size = UDim2.new(1, -4, 0, 30),
				TextSize = 12,
				LayoutOrder = index,
				Parent = list,
			})
			if removable then
				row.MouseButton1Click:Connect(function()
					Remotes.event("TradeOffer"):FireServer({
						beastId = entry.beastId,
						variant = entry.variant,
						remove = true,
					})
				end)
			end
		end
	end
	fill(refs.yours, payload.yourOffer or {}, true)
	fill(refs.theirs, payload.theirOffer or {}, false)

	-- Your own roster, minus what is already on the table.
	UI.clear(refs.roster)
	local owned = BeastInventory.list(ClientState.data.codex or {})
	local offeredCount: { [string]: number } = {}
	for _, entry in ipairs(payload.yourOffer or {}) do
		local key = entry.beastId .. "|" .. entry.variant
		offeredCount[key] = (offeredCount[key] or 0) + 1
	end
	for index, item in ipairs(owned) do
		local spare = item.count - (offeredCount[item.beastId .. "|" .. item.variant] or 0)
		if spare > 0 then
			local btn = UI.button(string.format("%s  x%d", beastLabel(item.beastId, item.variant), spare), Theme.accent, {
				Size = UDim2.new(1, -4, 0, 28),
				TextSize = 12,
				LayoutOrder = index,
				Parent = refs.roster,
			})
			btn.MouseButton1Click:Connect(function()
				Remotes.event("TradeOffer"):FireServer({ beastId = item.beastId, variant = item.variant })
			end)
		end
	end

	-- The confirm state, stated plainly. Any offer change clears both sides
	-- server-side, and the player needs to SEE that happen.
	local you = payload.youConfirmed and "✔ You confirmed" or "You have not confirmed"
	local them = payload.theyConfirmed and "✔ They confirmed" or "They have not confirmed"
	refs.status.Text = you .. "   ·   " .. them .. "\nChanging either offer clears both confirmations."
	refs.status.TextColor3 = (payload.youConfirmed and payload.theyConfirmed) and Theme.green or Theme.textMuted
	refs.confirm.Text = payload.youConfirmed and "UNCONFIRM" or "CONFIRM"
end

function TradeController.closed(payload)
	local reason = typeof(payload) == "table" and payload.reason or nil
	TradeController.close()
	return reason
end

-- Incoming invite: a small accept/decline card, same shape as a duel challenge.
function TradeController.showInvite(payload, respond: (boolean) -> ())
	local card = Create("Frame", {
		Size = UDim2.fromOffset(330, 116),
		Position = UDim2.new(0.5, -165, 0.5, -58),
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
		Parent = gui,
	}) :: Frame
	UI.corner(Theme.radius, card)
	UI.stroke(card)

	UI.label(tostring(payload.fromName) .. " wants to trade", {
		Size = UDim2.new(1, -24, 0, 42),
		Position = UDim2.fromOffset(12, 10),
		Font = Theme.fontDisplay,
		TextSize = 16,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = card,
	})

	local accept = UI.button("Trade", Theme.green, {
		Size = UDim2.fromOffset(136, 40),
		Position = UDim2.fromOffset(20, 62),
		Parent = card,
	})
	local decline = UI.button("Decline", Theme.panelLight, {
		Size = UDim2.fromOffset(136, 40),
		Position = UDim2.fromOffset(174, 62),
		Parent = card,
	})
	accept.MouseButton1Click:Connect(function()
		respond(true)
		card:Destroy()
	end)
	decline.MouseButton1Click:Connect(function()
		respond(false)
		card:Destroy()
	end)
	task.delay(28, function()
		if card.Parent then
			card:Destroy()
		end
	end)
end

return TradeController
