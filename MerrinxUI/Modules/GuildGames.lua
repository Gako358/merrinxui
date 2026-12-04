local addonName, ns = ...

local L = ns.GuildGamesLogic

BINDING_NAME_MERRINXUI_GUILDGAMES = "Guild Games"

local Theme = ns.Theme
local C = Theme.color

local GuildGames = ns.addon:NewModule("GuildGames", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = false,
		sound = true,
	},
	global = {
		stats = {},
		debts = {},
	},
}

local GAME_BY_KEY = {}
for _, game in ipairs(L.GAMES) do
	GAME_BY_KEY[game.key] = game
end

local function setTextColor(fs, color)
	fs:SetTextColor(color[1], color[2], color[3], color[4])
end

local function setColor(tex, color)
	tex:SetColorTexture(color[1], color[2], color[3], color[4])
end

local function isSecret(value)
	return type(issecretvalue) == "function" and issecretvalue(value)
end

local function now()
	return (GetTime and GetTime()) or 0
end

local function guildKey()
	local guild = GetGuildInfo and GetGuildInfo("player")
	return guild or "*"
end

local function coinText(copper)
	copper = math.abs(math.floor(tonumber(copper) or 0))
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	local parts = {}
	if g > 0 then
		parts[#parts + 1] = tostring(g) .. "g"
	end
	if s > 0 then
		parts[#parts + 1] = tostring(s) .. "s"
	end
	if c > 0 or #parts == 0 then
		parts[#parts + 1] = tostring(c) .. "c"
	end
	return table.concat(parts, " ")
end

function GuildGames:MyName()
	if self.myName then
		return self.myName
	end
	self.myName = L.Full((UnitName and UnitName("player")) or "") or "?"
	return self.myName
end

function GuildGames:IsHost()
	return self.room ~= nil and self.room.host == self:MyName()
end

function GuildGames:MyShort()
	return L.Short(self:MyName())
end

function GuildGames:MyIndex()
	if not self.room then
		return nil
	end
	local mine = self:MyShort()
	for i, player in ipairs(self.room.players or {}) do
		if L.Short(player) == mine then
			return i
		end
	end
	return nil
end

function GuildGames:AddLog(text)
	if not text or text == "" then
		return
	end
	self.log[#self.log + 1] = text
	if #self.log > 60 then
		table.remove(self.log, 1)
	end
end

function GuildGames:DebtsTable()
	local key = guildKey()
	local global = self.db.global
	global.debts[key] = global.debts[key] or {}
	return global.debts[key]
end

function GuildGames:StatsTable()
	local short = self:MyShort()
	self.db.global.stats[short] = self.db.global.stats[short] or {}
	return self.db.global.stats[short]
end

function GuildGames:ApplyDebt(name, copper)
	if not name or copper == 0 then
		return
	end
	local debts = self:DebtsTable()
	local cur = debts[name] or 0
	local nxt = cur + copper
	if nxt == 0 then
		debts[name] = nil
	else
		debts[name] = nxt
	end
end

function GuildGames:RecordFinishedRoom(room)
	if not room then
		return
	end
	L.CountGame(self:StatsTable(), room, self:MyShort())
	local winner, loser, copper = L.Payment(room)
	if not winner or not loser or copper <= 0 then
		return
	end
	winner = L.Short(winner)
	loser = L.Short(loser)
	self.sessionPayments[#self.sessionPayments + 1] = { from = loser, to = winner, copper = copper }
	if winner == self:MyShort() then
		self:ApplyDebt(loser, copper)
	elseif loser == self:MyShort() then
		self:ApplyDebt(winner, -copper)
	end
end

function GuildGames:ClearInvite(reason)
	local inv = self.pendingInvite
	if not inv then
		return
	end
	self.pendingInvite = nil
	if ns.Popup and ns.Popup.Hide then
		ns.Popup:Hide("GuildGames:invite")
	end
	if reason and reason ~= "accepted" then
		self:Send("WHISPER", inv.host, "DEC", inv.room, reason)
	end
end

function GuildGames:ShowInvite(inv)
	if not inv then
		return
	end
	if not (ns.Popup and ns.Popup.Show) then
		self:Send("WHISPER", inv.host, "DEC", inv.room, "busy")
		return
	end

	local game = GAME_BY_KEY[inv.game]
	local stake = tonumber(inv.stake) or 0
	local text = string.format("%s invited you to %s", L.Short(inv.host), game and game.name or inv.game)
	if stake > 0 then
		text = text .. "\nStake: " .. tostring(stake) .. (inv.unit == "s" and "s" or "g")
	end

	self.pendingInvite = inv
	ns.Popup:Show("GuildGames:invite", {
		title = "Guild Games",
		text = text,
		buttons = {
			{
				text = "Accept",
				onClick = function()
					if self.pendingInvite ~= inv then
						return
					end
					self.pendingInvite = nil
					self:JoinRoom(inv.room, inv.host, inv.game, inv.stake, inv.unit)
					self:OpenWindow()
				end,
			},
			{
				text = "Decline",
				onClick = function()
					if self.pendingInvite ~= inv then
						return
					end
					self.pendingInvite = nil
					self:Send("WHISPER", inv.host, "DEC", inv.room, "no")
				end,
			},
		},
		timeout = L.INVITE_TIME,
		onTimeout = function()
			if self.pendingInvite == inv then
				self.pendingInvite = nil
				self:Send("WHISPER", inv.host, "DEC", inv.room, "timeout")
			end
		end,
		onHide = function()
			if self.pendingInvite == inv then
				self.pendingInvite = nil
			end
		end,
	})
end

function GuildGames:Send(channel, target, ...)
	if not self:IsEnabled() then
		return false
	end
	if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then
		return false
	end
	local msg = L.Pack(...)
	if #msg > 255 then
		return false
	end
	if channel == "WHISPER" and target and L.Short(target) == self:MyShort() then
		self:OnAddonPayload(msg, self:MyName(), "WHISPER")
		return true
	end
	C_ChatInfo.SendAddonMessage(L.PREFIX, msg, channel, target)
	return true
end

function GuildGames:BroadcastState()
	if not (self.room and self:IsHost()) then
		return
	end
	local state = L.Serialize(self.room)
	for _, player in ipairs(self.room.players or {}) do
		if player ~= self:MyName() then
			self:Send("WHISPER", player, "ST", self.room.id, state)
		end
	end
	for _, player in ipairs(self.room.waiting or {}) do
		self:Send("WHISPER", player, "ST", self.room.id, state)
	end
	local text = L.EventText(self.room.ev)
	if text then
		self:AddLog(text)
	end
	self.room.ev = nil
	self:AnnounceTable()
	self:RenderWindow()
end

function GuildGames:FinishAndBroadcast()
	if not self.room then
		return
	end
	if self.room.phase == "done" then
		self:RecordFinishedRoom(self.room)
	end
	self:BroadcastState()
end

function GuildGames:StartTurnTimer()
	if self.turnTimer then
		self.turnTimer:Cancel()
		self.turnTimer = nil
	end
	if not (self.room and self:IsHost() and self.room.phase == "play") then
		return
	end
	local roomId = self.room.id
	local who = self.room.turn
	self.turnTimer = C_Timer.NewTimer(L.TURN_TIME, function()
		self.turnTimer = nil
		if not (self.room and self.room.id == roomId and self.room.phase == "play") then
			return
		end
		local players = L.Playing(self.room)
		local name = players[who]
		local result = L.Timeout(self.room, name)
		if result == "done" then
			self:RecordFinishedRoom(self.room)
		elseif result == "tie" then
			self:BroadcastState()
			self:StartTurnTimer()
			return
		end
		self:BroadcastState()
	end)
end

function GuildGames:LeaveCurrentRoom(silent)
	if not self.room then
		return
	end
	if self.turnTimer then
		self.turnTimer:Cancel()
		self.turnTimer = nil
	end
	if self.pendingRoll then
		self.pendingRoll = nil
		self:UnregisterEvent("CHAT_MSG_SYSTEM")
	end

	if self:IsHost() then
		for _, player in ipairs(self.room.players or {}) do
			if player ~= self:MyName() then
				self:Send("WHISPER", player, "CLOSE", self.room.id)
			end
		end
		for _, player in ipairs(self.room.waiting or {}) do
			self:Send("WHISPER", player, "CLOSE", self.room.id)
		end
		self:Send("GUILD", nil, "TBLX", self.room.id)
	elseif not silent then
		self:Send("WHISPER", self.room.host, "LEAVE", self.room.id)
	end

	self.room = nil
	self.log = {}
	self:RenderWindow()
end

function GuildGames:JoinRoom(id, host, game, stake, unit)
	if self.room then
		self:LeaveCurrentRoom()
	end
	self.room = L.NewRoom(id, game, stake, unit, host)
	self.room.players[#self.room.players + 1] = self:MyName()
	self.sessionPayments = {}
	self.log = {}
	self:Send("WHISPER", host, "ACC", id)
	self:RenderWindow()
end

function GuildGames:AnnounceTable(target)
	if not (self.room and self:IsHost()) then
		return
	end
	self:Send(
		target and "WHISPER" or "GUILD",
		target,
		"TBL",
		self.room.id,
		self.room.game,
		self.room.stake or 0,
		#(self.room.players or {}),
		self.room.phase,
		self.room.unit or "g"
	)
end

function GuildGames:ApplyHostAction(from, action, a, b, c)
	if not (self.room and self:IsHost()) then
		return
	end
	local result = L.ApplyAction(self.room, from, action, a, b, c)
	if result == "done" then
		self:RecordFinishedRoom(self.room)
		self:BroadcastState()
	elseif result == "tie" then
		self:BroadcastState()
		self:StartTurnTimer()
	elseif result == "continue" then
		self:BroadcastState()
		if self.room.phase == "play" then
			self:StartTurnTimer()
		end
	end
end

function GuildGames:Act(action, a, b, c)
	if not self.room then
		return
	end
	if self:IsHost() then
		self:ApplyHostAction(self:MyName(), action, a, b, c)
	else
		self:Send("WHISPER", self.room.host, "ACT", self.room.id, action, a, b, c)
	end
end

function GuildGames:Roll()
	if not (self.room and self.room.phase == "play") then
		return
	end
	if self.pendingRoll then
		return
	end
	local max = L.RollMax(self.room)
	if type(max) ~= "number" or max < 1 then
		return
	end
	self.pendingRoll = { room = self.room.id, max = max }
	self:RegisterEvent("CHAT_MSG_SYSTEM")
	RandomRoll(1, max)
	C_Timer.After(10, function()
		if self.pendingRoll and self.pendingRoll.room == self.room.id and self.pendingRoll.max == max then
			self.pendingRoll = nil
			self:UnregisterEvent("CHAT_MSG_SYSTEM")
		end
	end)
end

function GuildGames:Move(field)
	if not (self.room and self.room.game == "ttt" and self.room.phase == "play") then
		return
	end
	self:Act("move", field)
end

function GuildGames:StartRoom()
	if not self:IsHost() then
		return
	end
	if L.Start(self.room) then
		self:BroadcastState()
		self:StartTurnTimer()
	end
end

function GuildGames:CreateRoom(game)
	if self.room then
		self:LeaveCurrentRoom()
	end
	self.sequence = self.sequence + 1
	local id = self:MyShort() .. tostring(time()) .. tostring(self.sequence)
	self.room = L.NewRoom(id, game, self.stakeInput or 0, self.stakeUnit or "g", self:MyName())
	self.log = {}
	self.sessionPayments = {}
	self:AnnounceTable()
	self:RenderWindow()
end

function GuildGames:Invite(name)
	if not (self.room and self:IsHost()) then
		return
	end
	name = L.Full(name)
	if not name or name == self:MyName() then
		return
	end
	for _, player in ipairs(self.room.players or {}) do
		if player == name then
			return
		end
	end
	for _, player in ipairs(self.room.waiting or {}) do
		if player == name then
			return
		end
	end
	self:Send("WHISPER", name, "INV", self.room.id, self.room.game, self.room.stake or 0, self.room.unit or "g")
end

function GuildGames:OnAddonPayload(msg, sender)
	if not self:IsEnabled() then
		return
	end
	local from = L.Full(sender)
	if not from then
		return
	end

	local fields = L.Split(msg)
	local kind = fields[1]
	if kind == "HI" then
		self.players[from] = { t = now() }
		if from ~= self:MyName() then
			self:Send("WHISPER", from, "HERE", L.VERSION)
		end
		self:RenderWindow()
	elseif kind == "HERE" then
		self.players[from] = { t = now() }
		self:RenderWindow()
	elseif kind == "BYE" then
		self.players[from] = nil
		self.tables[from] = nil
		if self.room and self.room.host == from then
			self:AddLog("Host left the table")
			self.room = nil
		end
		self:RenderWindow()
	elseif kind == "TQ" then
		if from ~= self:MyName() then
			self:AnnounceTable(from)
		end
	elseif kind == "TBL" then
		if from ~= self:MyName() and GAME_BY_KEY[fields[3] or ""] then
			self.tables[from] = {
				id = fields[2],
				game = fields[3],
				stake = tonumber(fields[4]) or 0,
				n = tonumber(fields[5]) or 1,
				phase = fields[6],
				unit = fields[7] == "s" and "s" or "g",
			}
			self:RenderWindow()
		end
	elseif kind == "TBLX" then
		if self.tables[from] and self.tables[from].id == fields[2] then
			self.tables[from] = nil
			self:RenderWindow()
		end
	elseif kind == "INV" then
		local inv = {
			host = from,
			room = fields[2],
			game = fields[3],
			stake = tonumber(fields[4]) or 0,
			unit = fields[5] == "s" and "s" or "g",
		}
		if not GAME_BY_KEY[inv.game] then
			return
		end
		if self.room and self.room.phase == "play" then
			self:Send("WHISPER", from, "DEC", inv.room, "busy")
			return
		end
		if self.pendingInvite then
			self:Send("WHISPER", from, "DEC", inv.room, "busy")
			return
		end
		self:ShowInvite(inv)
	elseif kind == "ACC" then
		if not (self.room and self:IsHost() and self.room.id == fields[2]) then
			self:Send("WHISPER", from, "CLOSE", fields[2])
			return
		end
		for _, player in ipairs(self.room.players or {}) do
			if player == from then
				return
			end
		end
		for _, player in ipairs(self.room.waiting or {}) do
			if player == from then
				return
			end
		end
		if self.room.phase == "play" then
			self.room.waiting[#self.room.waiting + 1] = from
		else
			self.room.players[#self.room.players + 1] = from
		end
		self.room.ev = "join:" .. L.Short(from)
		self:BroadcastState()
	elseif kind == "DEC" then
		if self.room and self:IsHost() and self.room.id == fields[2] then
			self:AddLog(L.Short(from) .. " declined (" .. tostring(fields[3] or "no") .. ")")
			self:RenderWindow()
		end
	elseif kind == "ST" then
		if not (self.room and self.room.id == fields[2] and self.room.host == from) then
			return
		end
		local state = L.Deserialize(fields[2], fields[3] or "")
		if state.phase == "done" and self.room.phase ~= "done" then
			self:RecordFinishedRoom(state)
		end
		local text = L.EventText(state.ev)
		if text then
			self:AddLog(text)
		end
		self.room = state
		if not self:MyIndex() then
			self.room = nil
		end
		self:RenderWindow()
	elseif kind == "ACT" then
		if self.room and self:IsHost() and self.room.id == fields[2] then
			self:ApplyHostAction(from, fields[3], fields[4], fields[5], fields[6])
		end
	elseif kind == "LEAVE" then
		if self.room and self:IsHost() and self.room.id == fields[2] then
			for i, player in ipairs(self.room.players) do
				if player == from then
					table.remove(self.room.players, i)
					self.room.ev = "left:" .. L.Short(from)
					if self.room.phase == "play" and i <= #L.Playing(self.room) then
						local p = L.Playing(self.room)
						local winner = #p == 2 and (i % 2 + 1) or ((i - 2) % #p + 1)
						L.Finish(self.room, winner, i)
						self:RecordFinishedRoom(self.room)
					end
					self:BroadcastState()
					return
				end
			end
		end
	elseif kind == "CLOSE" then
		if self.room and self.room.id == fields[2] and self.room.host == from then
			self.room = nil
			self:RenderWindow()
		end
	end
end

function GuildGames:OnChatMsgAddon(_, prefix, payload, channel, sender)
	if isSecret(prefix) or isSecret(payload) or isSecret(channel) or isSecret(sender) then
		return
	end
	if prefix ~= L.PREFIX then
		return
	end
	self:OnAddonPayload(payload, sender, channel)
end

function GuildGames:OnChatMsgSystem(_, text)
	if isSecret(text) then
		return
	end
	if not self.pendingRoll or not text then
		return
	end
	local who, value, low, high = L.ParseRoll(text, self.rollPattern, self.rollOrder)
	if not who or L.Short(who) ~= self:MyShort() then
		return
	end
	if low ~= 1 or high ~= self.pendingRoll.max then
		return
	end
	self.pendingRoll = nil
	self:UnregisterEvent("CHAT_MSG_SYSTEM")
	self:Act("roll", value, low, high)
end

function GuildGames:OnTradeAcceptUpdate()
	self.trade = self.trade or {}
	self.trade.who = L.Short((UnitName and UnitName("NPC")) or "")
	self.trade.give = (GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
	self.trade.get = (GetTargetTradeMoney and GetTargetTradeMoney()) or 0
end

function GuildGames:OnTradeClosed()
	if not self.trade or not self.trade.who then
		self.trade = nil
		return
	end
	local who = self.trade.who
	local debts = self:DebtsTable()
	local current = debts[who] or 0
	if current > 0 and (self.trade.get or 0) > 0 then
		current = math.max(0, current - self.trade.get)
	elseif current < 0 and (self.trade.give or 0) > 0 then
		current = math.min(0, current + self.trade.give)
	end
	if current == 0 then
		debts[who] = nil
	else
		debts[who] = current
	end
	self.trade = nil
	self:RenderWindow()
end

function GuildGames:OnPlayerLogout()
	if self:IsEnabled() and IsInGuild and IsInGuild() then
		self:Send("GUILD", nil, "BYE")
	end
	self:LeaveCurrentRoom(true)
end

function GuildGames:QueryTables()
	self:Send("GUILD", nil, "TQ")
end

local function addSpecialFrame(name)
	if type(UISpecialFrames) == "table" then
		table.insert(UISpecialFrames, name)
	end
end

function GuildGames:CreateWindow()
	if self.window then
		return
	end

	local frame = CreateFrame("Frame", addonName .. "GuildGamesFrame", UIParent, "BackdropTemplate")
	frame:SetSize(720, 520)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		tile = false,
		edgeSize = 1,
	})
	frame:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], C.bg[4])
	frame:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], C.border[4])

	local header = frame:CreateTexture(nil, "ARTWORK")
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(32)
	setColor(header, C.header)

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 12, -8)
	title:SetText("Guild Games")
	setTextColor(title, C.accent)

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)

	local left = frame:CreateTexture(nil, "ARTWORK")
	left:SetPoint("TOPLEFT", 8, -40)
	left:SetPoint("BOTTOMLEFT", 8, 8)
	left:SetWidth(210)
	setColor(left, C.sidebar)

	local center = frame:CreateTexture(nil, "ARTWORK")
	center:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
	center:SetPoint("BOTTOMRIGHT", -8, 8)
	setColor(center, C.field)

	local rooms = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	rooms:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -8)
	rooms:SetWidth(194)
	rooms:SetJustifyH("LEFT")
	rooms:SetJustifyV("TOP")

	local seats = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	seats:SetPoint("TOPLEFT", center, "TOPLEFT", 8, -8)
	seats:SetWidth(470)
	seats:SetJustifyH("LEFT")
	seats:SetJustifyV("TOP")

	local log = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	log:SetPoint("BOTTOMLEFT", center, "BOTTOMLEFT", 8, 8)
	log:SetWidth(470)
	log:SetHeight(140)
	log:SetJustifyH("LEFT")
	log:SetJustifyV("BOTTOM")

	local controls = {}
	controls.createButtons = {}
	for i, game in ipairs(L.GAMES) do
		local btn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		btn:SetSize(62, 20)
		btn:SetPoint("TOPLEFT", left, "TOPLEFT", 8 + (i - 1) * 66, -180)
		btn:SetText(game.name)
		btn:SetScript("OnClick", function()
			self:CreateRoom(game.key)
		end)
		controls.createButtons[#controls.createButtons + 1] = btn
	end

	controls.start = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	controls.start:SetSize(90, 22)
	controls.start:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -210)
	controls.start:SetText("Start")
	controls.start:SetScript("OnClick", function()
		self:StartRoom()
	end)

	controls.roll = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	controls.roll:SetSize(90, 22)
	controls.roll:SetPoint("TOPLEFT", left, "TOPLEFT", 108, -210)
	controls.roll:SetText("Roll")
	controls.roll:SetScript("OnClick", function()
		self:Roll()
	end)

	controls.leave = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	controls.leave:SetSize(190, 22)
	controls.leave:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -238)
	controls.leave:SetText("Leave / Close")
	controls.leave:SetScript("OnClick", function()
		self:LeaveCurrentRoom()
	end)

	controls.invite = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	controls.invite:SetSize(118, 20)
	controls.invite:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -268)
	controls.invite:SetAutoFocus(false)
	controls.invite:SetText("")

	controls.inviteBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	controls.inviteBtn:SetSize(72, 22)
	controls.inviteBtn:SetPoint("TOPLEFT", controls.invite, "TOPRIGHT", 6, 0)
	controls.inviteBtn:SetText("Invite")
	controls.inviteBtn:SetScript("OnClick", function()
		local value = controls.invite:GetText() or ""
		controls.invite:SetText("")
		self:Invite(value)
	end)

	controls.query = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	controls.query:SetSize(190, 22)
	controls.query:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -296)
	controls.query:SetText("Refresh tables")
	controls.query:SetScript("OnClick", function()
		self:QueryTables()
	end)

	controls.debts = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	controls.debts:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -326)
	controls.debts:SetWidth(194)
	controls.debts:SetJustifyH("LEFT")
	controls.debts:SetJustifyV("TOP")

	controls.board = {}
	for idx = 1, 9 do
		local btn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		btn:SetSize(34, 34)
		local row = math.floor((idx - 1) / 3)
		local col = (idx - 1) % 3
		btn:SetPoint("TOPLEFT", center, "TOPLEFT", 8 + col * 38, -180 - row * 38)
		btn:SetText("-")
		btn:SetScript("OnClick", function()
			self:Move(idx)
		end)
		controls.board[idx] = btn
	end

	self.window = frame
	self.windowText = { rooms = rooms, seats = seats, log = log }
	self.windowControls = controls
	addSpecialFrame(frame:GetName())
end

function GuildGames:RenderWindow()
	if not self.window then
		return
	end
	if not self.window:IsShown() then
		return
	end

	local rooms = {}
	rooms[#rooms + 1] = "Open tables"
	for host, tbl in pairs(self.tables) do
		rooms[#rooms + 1] = string.format(
			"%s: %s (%d%s, %s)",
			L.Short(host),
			tbl.game,
			tbl.stake or 0,
			tbl.unit or "g",
			tbl.phase or "?"
		)
	end
	if #rooms == 1 then
		rooms[#rooms + 1] = "(none)"
	end
	rooms[#rooms + 1] = ""
	rooms[#rooms + 1] = "Players"
	for name in pairs(self.players) do
		rooms[#rooms + 1] = "- " .. L.Short(name)
	end
	self.windowText.rooms:SetText(table.concat(rooms, "\n"))

	local seats = {}
	if self.room then
		local game = GAME_BY_KEY[self.room.game]
		seats[#seats + 1] = string.format("Room %s", tostring(self.room.id))
		seats[#seats + 1] = string.format("Game: %s", game and game.name or tostring(self.room.game))
		seats[#seats + 1] = string.format("Host: %s", L.Short(self.room.host))
		seats[#seats + 1] = string.format("Stake: %d%s", self.room.stake or 0, self.room.unit or "g")
		seats[#seats + 1] = string.format("Phase: %s", tostring(self.room.phase or "?"))
		seats[#seats + 1] = "Seats:"
		for i, player in ipairs(self.room.players or {}) do
			local marker = " "
			if self.room.turn == i and self.room.phase == "play" then
				marker = ">"
			end
			seats[#seats + 1] = string.format("%s%d. %s", marker, i, L.Short(player))
		end
		if #(self.room.waiting or {}) > 0 then
			seats[#seats + 1] = "Waiting:"
			for _, player in ipairs(self.room.waiting) do
				seats[#seats + 1] = "- " .. L.Short(player)
			end
		end
		if self.room.win and self.room.win > 0 then
			seats[#seats + 1] = "Winner: " .. L.Short(self.room.players[self.room.win])
		end
		if self.room.lose and self.room.lose > 0 then
			seats[#seats + 1] = "Loser: " .. L.Short(self.room.players[self.room.lose])
		end
	else
		seats[#seats + 1] = "No active room"
	end
	self.windowText.seats:SetText(table.concat(seats, "\n"))

	local logLines = {}
	for i = math.max(1, #self.log - 10), #self.log do
		logLines[#logLines + 1] = self.log[i]
	end
	self.windowText.log:SetText(table.concat(logLines, "\n"))

	local debts = { "Debts" }
	for name, copper in pairs(self:DebtsTable()) do
		if copper > 0 then
			debts[#debts + 1] = string.format("%s owes you %s", name, coinText(copper))
		elseif copper < 0 then
			debts[#debts + 1] = string.format("You owe %s %s", name, coinText(copper))
		end
	end
	if #debts == 1 then
		debts[#debts + 1] = "None"
	end
	self.windowControls.debts:SetText(table.concat(debts, "\n"))

	for i, btn in ipairs(self.windowControls.board) do
		local value = "-"
		if self.room and self.room.game == "ttt" and self.room.board and #self.room.board >= i then
			value = self.room.board:sub(i, i)
			if value == "-" then
				value = " "
			end
		end
		btn:SetText(value)
		btn:SetShown(self.room and self.room.game == "ttt")
	end
end

function GuildGames:OpenWindow()
	if not self:IsEnabled() then
		ns.addon:Print("Guild Games module is off")
		return
	end
	self:CreateWindow()
	self.window:Show()
	self:RenderWindow()
	self:QueryTables()
end

function GuildGames:ToggleWindow()
	if self.window and self.window:IsShown() then
		self.window:Hide()
	else
		self:OpenWindow()
	end
end

function GuildGames:BindingToggle()
	self:ToggleWindow()
end

function GuildGames:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("GuildGames", defaults)
	self:SetEnabledState(self.db.profile.enabled)

	self.players = {}
	self.tables = {}
	self.log = {}
	self.sessionPayments = {}
	self.sequence = 0
	self.stakeInput = 0
	self.stakeUnit = "g"

	self.rollPattern, self.rollOrder = L.MakeRollPattern(RANDOM_ROLL_RESULT)

	ns.addon:RegisterSlash("play", function()
		GuildGames:ToggleWindow()
	end)
end

function GuildGames:OnEnable()
	if type(C_ChatInfo) == "table" and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
		C_ChatInfo.RegisterAddonMessagePrefix(L.PREFIX)
	end
	self:RegisterEvent("CHAT_MSG_ADDON", "OnChatMsgAddon")
	self:RegisterEvent("TRADE_ACCEPT_UPDATE", "OnTradeAcceptUpdate")
	self:RegisterEvent("TRADE_CLOSED", "OnTradeClosed")
	self:RegisterEvent("PLAYER_LOGOUT", "OnPlayerLogout")

	self:Send("GUILD", nil, "HI", L.VERSION)
	C_Timer.After(1, function()
		if self:IsEnabled() then
			self:QueryTables()
		end
	end)
end

function GuildGames:OnDisable()
	self:ClearInvite("busy")
	self:OnPlayerLogout()
	self:UnregisterAllEvents()
	if self.window then
		self.window:Hide()
	end
	self.players = {}
	self.tables = {}
end

function GuildGames:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:RenderWindow()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function GuildGames:GetSectionOptions()
	local function get(key)
		return function()
			return self.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			self.db.profile[key] = value
			self:Refresh()
		end
	end

	return {
		type = "group",
		inline = true,
		name = "Guild Games",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = get("enabled"),
				set = set("enabled"),
			},
			sound = {
				type = "toggle",
				name = "Sound",
				order = 2,
				get = get("sound"),
				set = set("sound"),
			},
		},
	}
end

function GuildGames:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					RandomRoll = RandomRoll,
					RANDOM_ROLL_RESULT = RANDOM_ROLL_RESULT,
					UnitSex = UnitSex,
					GetPlayerTradeMoney = GetPlayerTradeMoney,
					GetTargetTradeMoney = GetTargetTradeMoney,
					["C_ChatInfo.SendAddonMessage"] = C_ChatInfo and C_ChatInfo.SendAddonMessage,
					["C_ChatInfo.RegisterAddonMessagePrefix"] = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix,
					IsInGuild = IsInGuild,
				}) do
					if type(fn) ~= "function" and type(fn) ~= "string" then
						table.insert(missing, name)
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
			name = "state",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				return "INFO", self.room and self.room.id or "no-room", self:IsHost() and "host" or "guest"
			end,
		},
		{
			name = "tables",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local count = 0
				for _ in pairs(self.tables) do
					count = count + 1
				end
				return "INFO", count
			end,
		},
	}
end
