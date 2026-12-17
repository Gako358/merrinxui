local addonName, ns = ...

local L = ns.AuctionMailLogic

local AuctionMail = ns.addon:NewModule("AuctionMail", "AceEvent-3.0")

local POPUP_KEY = "AuctionMail:outcomes"
local POPUP_GROUP = "AuctionMail"
local SWEEP_INTERVAL = 60
local REQUERY_DELAY = 2
local SOUND_GAP = 2
local SORTS = {}

local defaults = {
	profile = {
		enabled = true,
		sound = "MerrinxUI Alert",
		position = { point = "TOP", x = 330, y = -160 },
	},
	factionrealm = { outcomes = {}, tracked = {} },
}

local function secret(value)
	return type(issecretvalue) == "function" and issecretvalue(value)
end

local function secretArgs(...)
	for i = 1, select("#", ...) do
		if secret((select(i, ...))) then
			return true
		end
	end
	return false
end

function AuctionMail:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("AuctionMail", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.ahOpen = false
	self.anchor = ns.Popup:RegisterGroup(POPUP_GROUP, "Auction Mail", function()
		return self.db.profile.position
	end)
end

function AuctionMail:OnEnable()
	self:RegisterEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
	self:RegisterEvent("AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION")
	self:RegisterEvent("AUCTION_CANCELED")
	self:RegisterEvent("OWNED_AUCTIONS_UPDATED")
	self:RegisterEvent("BIDS_UPDATED")
	self:RegisterEvent("AUCTION_HOUSE_SHOW")
	self:RegisterEvent("AUCTION_HOUSE_CLOSED")
	self:RegisterEvent("AUCTION_HOUSE_AUCTION_CREATED")
	self:RegisterEvent("AUCTION_HOUSE_SHOW_NOTIFICATION")

	self:StartTicker()

	local recorded = self:Sweep()
	local store = self.db.factionrealm
	if not recorded and #store.outcomes > 0 then
		self:ShowPopup()
	end
end

function AuctionMail:OnDisable()
	self:StopTicker()
	self.ahOpen = false
	self.suppressDismiss = true
	if type(ns.Popup) == "table" and type(ns.Popup.Hide) == "function" then
		ns.Popup:Hide(POPUP_KEY)
	end
	self.suppressDismiss = false
end

function AuctionMail:Refresh()
	ns.Mover:Apply(self.anchor)
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:StartTicker()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function AuctionMail:StopTicker()
	if self.ticker ~= nil then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function AuctionMail:StartTicker()
	self:StopTicker()
	if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
		return
	end
	self.ticker = C_Timer.NewTicker(SWEEP_INTERVAL, function()
		self:Sweep()
	end)
end

function AuctionMail:Record(entries)
	local store = self.db.factionrealm
	local changed = L.AddOutcomes(store.outcomes, entries, L.MAX_OUTCOMES)
	if changed > 0 then
		self:Alert()
	end
	return changed > 0
end

function AuctionMail:Alert()
	self:ShowPopup()
	local now = GetTime()
	if self.lastSoundAt == nil or now - self.lastSoundAt >= SOUND_GAP then
		self.lastSoundAt = now
		ns.Media:PlaySound(self.db.profile.sound)
	end
end

function AuctionMail:ShowPopup()
	local store = self.db.factionrealm
	if #store.outcomes == 0 or type(ns.Popup) ~= "table" then
		return
	end
	ns.Popup:Show(POPUP_KEY, {
		group = POPUP_GROUP,
		title = "Auction mail",
		text = L.FormatPopup(store.outcomes, L.MAX_LINES),
		buttons = { { text = "Dismiss" } },
		onHide = function()
			if not self.suppressDismiss then
				self:Dismiss()
			end
		end,
	})
end

function AuctionMail:Dismiss()
	wipe(self.db.factionrealm.outcomes)
end

function AuctionMail:Live(kind, item, id)
	local char = UnitName("player")
	if type(char) ~= "string" then
		return
	end
	local tracked = self.db.factionrealm.tracked
	local row = L.RemoveTracked(tracked[char], id, item, kind)
	self:Record({
		{
			char = char,
			kind = kind,
			item = item or (row and row.item),
			id = id,
			at = GetServerTime(),
			source = L.SOURCE.LIVE,
		},
	})
end

function AuctionMail:Snapshot(list, infos)
	if type(infos) ~= "table" then
		return
	end
	local char = UnitName("player")
	if type(char) ~= "string" then
		return
	end

	local obs = {}
	for _, info in ipairs(infos) do
		if type(info) == "table" and not secret(info.auctionID) then
			local item = L.ItemName(info.itemLink)
			local itemKey = info.itemKey
			if
				item == nil
				and type(itemKey) == "table"
				and type(C_Item) == "table"
				and type(C_Item.GetItemNameByID) == "function"
			then
				item = C_Item.GetItemNameByID(itemKey.itemID)
			end
			obs[#obs + 1] = {
				id = info.auctionID,
				item = item,
				sold = list == "auctions" and info.status == Enum.AuctionStatus.Sold,
				timeLeftSeconds = info.timeLeftSeconds,
				band = info.timeLeft,
			}
		end
	end

	local tracked = self.db.factionrealm.tracked
	local charTracked = tracked[char]
	local prev = charTracked and charTracked[list]
	local rows, outs = L.Reconcile(prev, obs, GetServerTime(), list, char)

	if charTracked == nil then
		charTracked = { auctions = {}, bids = {} }
		tracked[char] = charTracked
	end
	charTracked[list] = rows

	self:Record(outs)
end

function AuctionMail:Sweep()
	local outcomes = L.Sweep(self.db.factionrealm.tracked, GetServerTime())
	return self:Record(outcomes)
end

function AuctionMail:RequestQuery(which)
	if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
		return
	end
	local pendingKey = which == "auctions" and "pendingAuctions" or "pendingBids"
	if self[pendingKey] then
		return
	end
	self[pendingKey] = true
	C_Timer.After(REQUERY_DELAY, function()
		self[pendingKey] = nil
		if not self.ahOpen then
			return
		end
		if which == "auctions" then
			if type(C_AuctionHouse) == "table" and type(C_AuctionHouse.QueryOwnedAuctions) == "function" then
				pcall(C_AuctionHouse.QueryOwnedAuctions, SORTS)
			end
		else
			if type(C_AuctionHouse) == "table" and type(C_AuctionHouse.QueryBids) == "function" then
				pcall(C_AuctionHouse.QueryBids, SORTS, {})
			end
		end
	end)
end

function AuctionMail:AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION(event, notification, text, auctionID)
	if secretArgs(notification, text, auctionID) then
		return
	end
	ns.Debug:Log("AuctionMail", event, notification, text, auctionID)
	self.lastEvent = { event, notification, text, auctionID }

	local enum = type(Enum) == "table" and Enum.AuctionHouseNotification
	local kind = L.KindForNotification(notification, enum)
	if kind then
		self:Live(kind, L.ItemName(text), auctionID)
	elseif enum and notification == enum.BidPlaced then
		self:RequestQuery("bids")
	end
end

function AuctionMail:AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION(event, name, qty)
	if secretArgs(name, qty) then
		return
	end
	ns.Debug:Log("AuctionMail", event, name, qty)
	self.lastEvent = { event, name, qty }
	self:Live("won", L.ItemName(name), nil)
end

function AuctionMail:AUCTION_CANCELED(event, auctionID)
	if secretArgs(auctionID) then
		return
	end
	ns.Debug:Log("AuctionMail", event, auctionID)
	self.lastEvent = { event, auctionID }
	self:Live("cancelled", nil, auctionID)
end

function AuctionMail:OWNED_AUCTIONS_UPDATED(event)
	ns.Debug:Log("AuctionMail", event)
	self.lastEvent = { event }
	if
		type(C_AuctionHouse) == "table"
		and type(C_AuctionHouse.HasFullOwnedAuctionResults) == "function"
		and C_AuctionHouse.HasFullOwnedAuctionResults()
		and type(C_AuctionHouse.GetOwnedAuctions) == "function"
	then
		self:Snapshot("auctions", C_AuctionHouse.GetOwnedAuctions())
	end
end

function AuctionMail:BIDS_UPDATED(event)
	ns.Debug:Log("AuctionMail", event)
	self.lastEvent = { event }
	if
		type(C_AuctionHouse) == "table"
		and type(C_AuctionHouse.HasFullBidResults) == "function"
		and C_AuctionHouse.HasFullBidResults()
		and type(C_AuctionHouse.GetBids) == "function"
	then
		self:Snapshot("bids", C_AuctionHouse.GetBids())
	end
end

function AuctionMail:AUCTION_HOUSE_SHOW(event)
	ns.Debug:Log("AuctionMail", event)
	self.lastEvent = { event }
	self.ahOpen = true
	self:RequestQuery("auctions")
	self:RequestQuery("bids")
end

function AuctionMail:AUCTION_HOUSE_CLOSED(event)
	ns.Debug:Log("AuctionMail", event)
	self.lastEvent = { event }
	self.ahOpen = false
end

function AuctionMail:AUCTION_HOUSE_AUCTION_CREATED(event, auctionID)
	if secretArgs(auctionID) then
		return
	end
	ns.Debug:Log("AuctionMail", event, auctionID)
	self.lastEvent = { event, auctionID }
	self:RequestQuery("auctions")
end

function AuctionMail:AUCTION_HOUSE_SHOW_NOTIFICATION(event, notification)
	if secretArgs(notification) then
		return
	end
	ns.Debug:Log("AuctionMail", event, notification)
	self.lastEvent = { event, notification }
end

function AuctionMail:GetTabOptions()
	local module = self
	return {
		type = "group",
		name = "Auction Mail",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = function()
					return module.db.profile.enabled
				end,
				set = function(_, value)
					module.db.profile.enabled = value
					module:Refresh()
				end,
			},
			sound = {
				type = "select",
				name = "Sound",
				order = 2,
				values = function()
					return ns.Media:SoundValues()
				end,
				get = function()
					return module.db.profile.sound
				end,
				set = function(_, value)
					module.db.profile.sound = value
					ns.Media:PlaySound(value)
				end,
			},
		},
	}
end

function AuctionMail:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				local funcs = {
					["C_AuctionHouse.QueryOwnedAuctions"] = type(C_AuctionHouse) == "table"
						and C_AuctionHouse.QueryOwnedAuctions,
					["C_AuctionHouse.QueryBids"] = type(C_AuctionHouse) == "table" and C_AuctionHouse.QueryBids,
					["C_AuctionHouse.GetOwnedAuctions"] = type(C_AuctionHouse) == "table"
						and C_AuctionHouse.GetOwnedAuctions,
					["C_AuctionHouse.GetBids"] = type(C_AuctionHouse) == "table" and C_AuctionHouse.GetBids,
					["C_AuctionHouse.HasFullOwnedAuctionResults"] = type(C_AuctionHouse) == "table"
						and C_AuctionHouse.HasFullOwnedAuctionResults,
					["C_AuctionHouse.HasFullBidResults"] = type(C_AuctionHouse) == "table"
						and C_AuctionHouse.HasFullBidResults,
					GetServerTime = GetServerTime,
					UnitName = UnitName,
					["C_Timer.NewTicker"] = type(C_Timer) == "table" and C_Timer.NewTicker,
					["C_Timer.After"] = type(C_Timer) == "table" and C_Timer.After,
					["ns.Popup.Show"] = type(ns.Popup) == "table" and ns.Popup.Show,
					["ns.Popup.Hide"] = type(ns.Popup) == "table" and ns.Popup.Hide,
					["ns.Media.PlaySound"] = type(ns.Media) == "table" and ns.Media.PlaySound,
				}
				for name, fn in pairs(funcs) do
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
					end
				end

				local enums = {
					["Enum.AuctionHouseNotification"] = type(Enum) == "table" and Enum.AuctionHouseNotification,
					["Enum.AuctionStatus"] = type(Enum) == "table" and Enum.AuctionStatus,
				}
				for name, value in pairs(enums) do
					if type(value) ~= "table" then
						missing[#missing + 1] = name
					end
				end

				table.sort(missing)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "ticker",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				return (self.ticker ~= nil) and "PASS" or "FAIL"
			end,
		},
		{
			name = "outcomes",
			run = function()
				local store = self.db.factionrealm
				local shown = type(ns.Popup) == "table"
					and type(ns.Popup.IsShown) == "function"
					and ns.Popup:IsShown(POPUP_KEY)
				return "INFO", #store.outcomes, shown
			end,
		},
		{
			name = "tracked",
			run = function()
				local store = self.db.factionrealm
				local characters, auctions, bids = 0, 0, 0
				local nextEnd
				for _, charTracked in pairs(store.tracked) do
					characters = characters + 1
					if type(charTracked) == "table" then
						if type(charTracked.auctions) == "table" then
							auctions = auctions + #charTracked.auctions
							for _, row in ipairs(charTracked.auctions) do
								if nextEnd == nil or row.endsBy < nextEnd then
									nextEnd = row.endsBy
								end
							end
						end
						if type(charTracked.bids) == "table" then
							bids = bids + #charTracked.bids
							for _, row in ipairs(charTracked.bids) do
								if nextEnd == nil or row.endsBy < nextEnd then
									nextEnd = row.endsBy
								end
							end
						end
					end
				end
				local seconds = nextEnd and (nextEnd - GetServerTime()) or "none"
				return "INFO", characters, auctions, bids, seconds
			end,
		},
		{
			name = "last event",
			run = function()
				if self.lastEvent == nil then
					return "INFO", "none yet"
				end
				return "INFO", unpack(self.lastEvent, 1, #self.lastEvent)
			end,
		},
	}
end
