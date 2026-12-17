local addonName, ns = ...

local Logic = ns.LibraryLogic

local CHECK_INTERVAL = 1
local MAP_RADIUS_FALLBACK = 0.025

local Library = ns.addon:NewModule("Library", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		nearbyAlert = true,
		noFlying = true,
		radius = 120,
	},
	char = {
		snooze = {},
	},
}

local function vecXY(v)
	if type(v) ~= "table" then
		return nil, nil
	end
	if type(v.GetXY) == "function" then
		local x, y = v:GetXY()
		return x, y
	end
	return v.x, v.y
end

local function mapAncestors(mapID)
	local out = {}
	local id = mapID
	for _ = 1, 8 do
		if type(id) ~= "number" or out[id] then
			break
		end
		out[id] = true
		if type(C_Map) ~= "table" or type(C_Map.GetMapInfo) ~= "function" then
			break
		end
		local info = C_Map.GetMapInfo(id)
		id = info and info.parentMapID
		if id == 0 then
			break
		end
	end
	return out
end

function Library:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Library", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.activeNearby = {}
	self.bookWorld = {}
end

function Library:OnEnable()
	self:StartTicker()
end

function Library:OnDisable()
	self:StopTicker()
end

function Library:Refresh()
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

function Library:StopTicker()
	if self.ticker ~= nil then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function Library:StartTicker()
	self:StopTicker()
	if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
		return
	end
	self.ticker = C_Timer.NewTicker(CHECK_INTERVAL, function()
		self:CheckNearbyBooks()
	end)
end

function Library:IsSuppressed(itemId)
	if type(itemId) ~= "number" then
		return true
	end
	local snooze = self.db.char.snooze[itemId]
	if type(snooze) == "number" and type(time) == "function" then
		if snooze > time() then
			return true
		end
		self.db.char.snooze[itemId] = nil
	end
	return false
end

function Library:IsQuestDone(questId)
	if type(C_QuestLog) ~= "table" or type(C_QuestLog.IsQuestFlaggedCompleted) ~= "function" then
		return false
	end
	return C_QuestLog.IsQuestFlaggedCompleted(questId) == true
end

function Library:CheckNearbyBooks()
	local data = ns.LibraryData
	if
		not self:IsEnabled()
		or self.db.profile.nearbyAlert == false
		or type(data) ~= "table"
		or type(data.BOOKS) ~= "table"
	then
		return
	end
	if IsInInstance and IsInInstance() then
		return
	end
	if self.db.profile.noFlying and ((UnitOnTaxi and UnitOnTaxi("player")) or (IsFlying and IsFlying())) then
		return
	end
	if type(C_Map) ~= "table" or type(C_Map.GetBestMapForUnit) ~= "function" then
		return
	end

	local currentMap = C_Map.GetBestMapForUnit("player")
	if type(currentMap) ~= "number" then
		return
	end

	if self.ancestorsMap ~= currentMap then
		self.ancestorsMap = currentMap
		self.ancestors = mapAncestors(currentMap)
	end
	local maps = self.ancestors
	for _, book in ipairs(data.BOOKS) do
		local nearby = false
		if
			maps[book.map]
			and book.x
			and book.y
			and not self:IsQuestDone(book.questId)
			and not self:IsSuppressed(book.itemId)
		then
			local p = C_Map.GetPlayerMapPosition(book.map, "player")
			if p ~= nil then
				local px, py = vecXY(p)
				if type(px) == "number" and type(py) == "number" then
					local wx, wy, bx, by
					if type(C_Map.GetWorldPosFromMapPos) == "function" and type(CreateVector2D) == "function" then
						local pOk, _, pWorld = pcall(C_Map.GetWorldPosFromMapPos, book.map, p)
						local cachedBook = self.bookWorld[book]
						if cachedBook ~= nil then
							if pOk then
								wx, wy = vecXY(pWorld)
								bx, by = cachedBook.x, cachedBook.y
							end
						else
							local bOk, _, bWorld =
								pcall(C_Map.GetWorldPosFromMapPos, book.map, CreateVector2D(book.x / 100, book.y / 100))
							if pOk and bOk then
								wx, wy = vecXY(pWorld)
								bx, by = vecXY(bWorld)
								if
									type(bx) == "number"
									and type(by) == "number"
									and not issecretvalue(bx)
									and not issecretvalue(by)
								then
									self.bookWorld[book] = { x = bx, y = by }
								end
							end
						end
					end

					if wx and wy and bx and by then
						local dx = wx - bx
						local dy = wy - by
						nearby = math.sqrt(dx * dx + dy * dy) <= self.db.profile.radius
					else
						nearby = Logic.MapDistance(px, py, book.x / 100, book.y / 100) <= MAP_RADIUS_FALLBACK
					end
				end
			end
		end

		if nearby then
			if not self.activeNearby[book.itemId] then
				self.activeNearby[book.itemId] = true
				self:ShowBookAlert(book)
			end
		else
			self.activeNearby[book.itemId] = nil
		end
	end
end

function Library:ShowBookAlert(book)
	if type(ns.Popup) ~= "table" or type(ns.Popup.Show) ~= "function" then
		return
	end

	ns.Popup:Show("Library", {
		title = "Library Book Nearby",
		text = string.format("%s (%s %.1f, %.1f)", book.name, book.zone, book.x or 0, book.y or 0),
		buttons = {
			{
				text = "Snooze 30 min",
				onClick = function()
					if type(time) == "function" then
						self.db.char.snooze[book.itemId] = time() + 1800
					end
				end,
			},
			{ text = "Close" },
		},
	})
end

function Library:GetTabOptions()
	return {
		type = "group",
		name = "Library Books",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = function()
					return self.db.profile.enabled
				end,
				set = function(_, value)
					self.db.profile.enabled = value
					self:Refresh()
				end,
			},
			nearbyAlert = {
				type = "toggle",
				name = "Nearby alert",
				order = 2,
				get = function()
					return self.db.profile.nearbyAlert
				end,
				set = function(_, value)
					self.db.profile.nearbyAlert = value
				end,
			},
			noFlying = {
				type = "toggle",
				name = "Disable while flying",
				order = 3,
				get = function()
					return self.db.profile.noFlying
				end,
				set = function(_, value)
					self.db.profile.noFlying = value
				end,
			},
			radius = {
				type = "range",
				name = "Alert radius",
				order = 4,
				min = 40,
				max = 200,
				step = 5,
				get = function()
					return self.db.profile.radius
				end,
				set = function(_, value)
					self.db.profile.radius = value
				end,
			},
		},
	}
end

function Library:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					["C_Timer.NewTicker"] = type(C_Timer) == "table" and C_Timer.NewTicker,
					["C_Map.GetBestMapForUnit"] = type(C_Map) == "table" and C_Map.GetBestMapForUnit,
					["C_Map.GetPlayerMapPosition"] = type(C_Map) == "table" and C_Map.GetPlayerMapPosition,
					["C_Map.GetWorldPosFromMapPos"] = type(C_Map) == "table" and C_Map.GetWorldPosFromMapPos,
					CreateVector2D = CreateVector2D,
					["C_QuestLog.IsQuestFlaggedCompleted"] = type(C_QuestLog) == "table"
						and C_QuestLog.IsQuestFlaggedCompleted,
				}) do
					if type(fn) ~= "function" then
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
	}
end
