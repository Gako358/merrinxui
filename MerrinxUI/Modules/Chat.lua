local addonName, ns = ...

local L = ns.ChatLogic
local FontLogic = ns.FontLogic
local AceGUI = LibStub("AceGUI-3.0")

local Chat = ns.addon:NewModule("Chat", "AceEvent-3.0")

BINDING_NAME_MERRINXUI_CHAT_TOGGLE = "Show/hide chat"

local WHITE = "Interface\\Buttons\\WHITE8X8"
local BORDER_COLOR = { 0, 0, 0, 0.9 }
local URL_HEX = "66bfff"
local FADE_DELAY = 3
local FADE_RATE = 2
local IDLE_POLL = 0.1
-- Blizzard's own hover test for chat frames reaches this far up, over the tab row.
local HOVER_TOP = 28
local TAB_LINE_INSET = 6
local TAB_LINE_Y = 2
local EDIT_INSET_X = 2
local EDIT_INSET_Y = 5
local COPY_SIZE = 16
local HIDE_SIZE = 16

local TAB_ART = {
	"Left",
	"Middle",
	"Right",
	"ActiveLeft",
	"ActiveRight",
	"HighlightLeft",
	"HighlightMiddle",
	"HighlightRight",
}
local EDIT_ART = { "Left", "Right", "Mid" }
local EDIT_FOCUS_ART = { "focusLeft", "focusMid", "focusRight" }
local EDIT_TEXT = { "header", "headerSuffix", "languageHeader", "prompt", "NewcomerHint" }

local URL_EVENTS = {
	"CHAT_MSG_SAY",
	"CHAT_MSG_YELL",
	"CHAT_MSG_EMOTE",
	"CHAT_MSG_GUILD",
	"CHAT_MSG_OFFICER",
	"CHAT_MSG_PARTY",
	"CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID",
	"CHAT_MSG_RAID_LEADER",
	"CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_INSTANCE_CHAT",
	"CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_WHISPER",
	"CHAT_MSG_WHISPER_INFORM",
	"CHAT_MSG_BN_WHISPER",
	"CHAT_MSG_BN_WHISPER_INFORM",
	"CHAT_MSG_CHANNEL",
	"CHAT_MSG_COMMUNITIES_CHANNEL",
}

local CHAT_ACTIVITY_EVENTS = {
	"CHAT_MSG_ACHIEVEMENT",
	"CHAT_MSG_ADDON",
	"CHAT_MSG_AFK",
	"CHAT_MSG_BATTLEGROUND",
	"CHAT_MSG_BATTLEGROUND_LEADER",
	"CHAT_MSG_BN_CONVERSATION",
	"CHAT_MSG_BN_WHISPER",
	"CHAT_MSG_BN_WHISPER_INFORM",
	"CHAT_MSG_CHANNEL",
	"CHAT_MSG_CHANNEL_JOIN",
	"CHAT_MSG_CHANNEL_LEAVE",
	"CHAT_MSG_CHANNEL_LIST",
	"CHAT_MSG_CHANNEL_NOTICE",
	"CHAT_MSG_CHANNEL_NOTICE_USER",
	"CHAT_MSG_COMMUNITIES_CHANNEL",
	"CHAT_MSG_DND",
	"CHAT_MSG_EMOTE",
	"CHAT_MSG_GUILD",
	"CHAT_MSG_GUILD_ACHIEVEMENT",
	"CHAT_MSG_IGNORED",
	"CHAT_MSG_INSTANCE_CHAT",
	"CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_LOOT",
	"CHAT_MSG_MONSTER_EMOTE",
	"CHAT_MSG_MONSTER_PARTY",
	"CHAT_MSG_MONSTER_SAY",
	"CHAT_MSG_MONSTER_WHISPER",
	"CHAT_MSG_MONSTER_YELL",
	"CHAT_MSG_OFFICER",
	"CHAT_MSG_OPENING",
	"CHAT_MSG_PARTY",
	"CHAT_MSG_PARTY_LEADER",
	"CHAT_MSG_RAID",
	"CHAT_MSG_RAID_BOSS_EMOTE",
	"CHAT_MSG_RAID_BOSS_WHISPER",
	"CHAT_MSG_RAID_LEADER",
	"CHAT_MSG_RAID_WARNING",
	"CHAT_MSG_RESTRICTED",
	"CHAT_MSG_SAY",
	"CHAT_MSG_SKILL",
	"CHAT_MSG_SYSTEM",
	"CHAT_MSG_TARGETICONS",
	"CHAT_MSG_TEXT_EMOTE",
	"CHAT_MSG_WHISPER",
	"CHAT_MSG_WHISPER_INFORM",
	"CHAT_MSG_YELL",
}

local defaults = {
	profile = {
		enabled = false,
		font = FontLogic.GLOBAL,
		bgOpacity = 50,
		fade = true,
		fadeOpacity = 0,
		urls = true,
		copyButton = true,
		hideButton = true,
		autoHide = 0,
		history = true,
		fontSize = 0,
		timestamps = "%H:%M ",
	},
}

-- Blizzard's filter registry skips callbacks whose arguments are secret.
local function urlFilter(_, _, msg, ...)
	if issecretvalue(msg) or type(msg) ~= "string" then
		return false
	end
	local wrapped, count = L.WrapURLs(msg, URL_HEX)
	if count == 0 then
		return false
	end
	Chat.urlLinks = Chat.urlLinks + count
	return false, wrapped, ...
end

local function newBox(owner, anchor, x1, y1, x2, y2)
	local bg = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetPoint("TOPLEFT", anchor, "TOPLEFT", x1, y1)
	bg:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", x2, y2)
	local regions = { bg }
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local edge = owner:CreateTexture(nil, "BACKGROUND", nil, -7)
		edge:SetColorTexture(BORDER_COLOR[1], BORDER_COLOR[2], BORDER_COLOR[3], BORDER_COLOR[4])
		if side == "TOP" or side == "BOTTOM" then
			edge:SetPoint(side .. "LEFT", bg)
			edge:SetPoint(side .. "RIGHT", bg)
			edge:SetHeight(1)
		else
			edge:SetPoint("TOP" .. side, bg)
			edge:SetPoint("BOTTOM" .. side, bg)
			edge:SetWidth(1)
		end
		regions[#regions + 1] = edge
	end
	return { bg = bg, regions = regions }
end

local function paintBox(box, opacity)
	box.bg:SetColorTexture(0, 0, 0, opacity / 100)
end

local function setBoxAlpha(box, alpha)
	for _, region in ipairs(box.regions) do
		region:SetAlpha(alpha)
	end
end

local function setFace(object, path)
	local _, size, flags = object:GetFont()
	if size then
		object:SetFont(path, size, flags or "")
	end
end

-- Only widget methods touch Blizzard's chat objects: no Lua fields, no hooks and
-- no Show/Hide on frames with scripts, so the secure message handler stays untainted.
function Chat:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Chat", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.skins = {}
	self.knownFrames = 0
	self.urlLinks = 0
	self.urlFilterOn = false
	self.chatActivityEvents = {}

	local driver = CreateFrame("Frame")
	driver:Hide()
	driver:SetScript("OnUpdate", function(_, elapsed)
		self:Tick(elapsed)
	end)
	self.driver = driver
end

function Chat:RegisterChatActivityEvents()
	for _, event in ipairs(self.chatActivityEvents) do
		self:UnregisterEvent(event)
	end
	wipe(self.chatActivityEvents)
	for _, event in ipairs(CHAT_ACTIVITY_EVENTS) do
		if pcall(self.RegisterEvent, self, event, "OnChatActivity") then
			table.insert(self.chatActivityEvents, event)
		end
	end
end

function Chat:UnregisterChatActivityEvents()
	for _, event in ipairs(self.chatActivityEvents) do
		self:UnregisterEvent(event)
	end
	wipe(self.chatActivityEvents)
end

function Chat:ApplyHiddenState(skin, hidden, byAuto)
	skin.hidden = hidden == true
	skin.hiddenByAuto = skin.hidden and byAuto == true or false
	local alpha = skin.hidden and 0 or 1
	local mouse = not skin.hidden
	skin.frame:SetAlpha(alpha)
	skin.frame:EnableMouse(mouse)
	if skin.tab then
		skin.tab:SetAlpha(alpha)
		skin.tab:EnableMouse(mouse)
	end
	if skin.buttonFrame then
		skin.buttonFrame:SetAlpha(alpha)
		skin.buttonFrame:EnableMouse(mouse)
	end
	if skin.hide then
		skin.hide.icon:SetTexture(ns.Media:Icon(skin.hidden and "open" or "close"))
	end
	self:SetSkinAlpha(skin, skin.alpha)
end

function Chat:ToggleHidden(skin)
	self:ApplyHiddenState(skin, not skin.hidden, false)
	skin.idle = 0
end

function Chat:ShowHiddenChats(autoOnly)
	for _, skin in pairs(self.skins) do
		if skin.hidden and (not autoOnly or skin.hiddenByAuto) then
			self:ApplyHiddenState(skin, false)
		end
		skin.idle = 0
	end
end

function Chat:ApplyEditBoxHistory(skin, restore)
	local eb = skin.editBox
	if not eb then
		return
	end
	if not restore and self.db.profile.history then
		if not skin.historySaved then
			skin.historySaved = {
				alt = eb.GetAltArrowKeyMode and eb:GetAltArrowKeyMode(),
				lines = eb.GetHistoryLines and eb:GetHistoryLines(),
			}
		end
		eb:SetAltArrowKeyMode(false)
		eb:SetHistoryLines(5)
		return
	end
	if skin.historySaved then
		if skin.historySaved.alt ~= nil then
			eb:SetAltArrowKeyMode(skin.historySaved.alt)
		end
		if skin.historySaved.lines ~= nil then
			eb:SetHistoryLines(skin.historySaved.lines)
		end
	end
end

function Chat:ApplyFrameFontSize(skin, restore)
	local path = ns.Media:FontPath(self.db.profile.font)
	local _, _, flags = skin.frame:GetFont()
	local size = restore and 0 or L.ClampFontSize(self.db.profile.fontSize)
	if size == 0 then
		size = skin.originalFontSize
	end
	if size then
		skin.frame:SetFont(path, size, flags or "")
	end
end

function Chat:AutoHideSeconds()
	for _, v in ipairs(L.AUTO_HIDE_VALUES) do
		if self.db.profile.autoHide == v then
			return v
		end
	end
	return 0
end

function Chat:OnChatActivity()
	if self:IsEnabled() and self:AutoHideSeconds() > 0 then
		self:ShowHiddenChats(true)
	end
end

function Chat:OnEnable()
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "OnMediaChanged")
	EventRegistry:RegisterCallback("SetItemRef", self.OnItemRef, self)
	self:RegisterChatActivityEvents()
	self:SkinAll()
	self:Apply()
	self.driver:Show()
end

function Chat:OnDisable()
	self.driver:Hide()
	self:SetURLFilter(false)
	self:UnregisterChatActivityEvents()
	EventRegistry:UnregisterCallback("SetItemRef", self)
	for _, skin in pairs(self.skins) do
		setBoxAlpha(skin.panel, 0)
		if skin.edit then
			setBoxAlpha(skin.edit, 0)
		end
		skin.copy:Hide()
		if skin.hide then
			skin.hide:Hide()
		end
		self:ApplyHiddenState(skin, false)
		self:ApplyEditBoxHistory(skin, true)
		self:ApplyFrameFontSize(skin, true)
	end
	if next(self.skins) then
		ns.addon:Print("Chat: /reload restores Blizzard's chat style")
	end
end

function Chat:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:Apply()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Chat:OnMediaChanged(_, mediatype, key)
	if mediatype == "font" and (key == nil or key == ns.Media:Resolve("font", self.db.profile.font)) then
		self:Apply()
	end
end

function Chat:SkinAll()
	for _, name in ipairs(CHAT_FRAMES) do
		local cf = _G[name]
		if cf and not self.skins[cf] then
			self:Skin(cf)
			if self:IsEnabled() then
				self:ApplySkin(self.skins[cf])
			end
		end
	end
	self.knownFrames = #CHAT_FRAMES
end

function Chat:Skin(cf)
	local name = cf:GetName()
	for _, key in ipairs(CHAT_FRAME_TEXTURES) do
		local region = _G[name .. key]
		if region then
			region:Hide()
		end
	end

	local _, originalSize = cf:GetFont()
	local skin = { frame = cf, idle = 0, alpha = 1, hidden = false, originalFontSize = originalSize }
	skin.panel = newBox(cf, cf.Background, 0, 0, 0, 0)
	skin.buttonFrame = _G[name .. "ButtonFrame"]

	local tab = _G[name .. "Tab"]
	if tab then
		for _, key in ipairs(TAB_ART) do
			if tab[key] then
				tab[key]:SetAlpha(0)
			end
		end
		local line = tab.ActiveMiddle
		if line then
			line:SetTexture(WHITE)
			line:SetBlendMode("BLEND")
			line:ClearAllPoints()
			line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", TAB_LINE_INSET, TAB_LINE_Y)
			line:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -TAB_LINE_INSET, TAB_LINE_Y)
			line:SetHeight(2)
		end
		skin.tab = tab
	end

	local eb = cf.editBox
	if eb then
		local ebName = eb:GetName()
		for _, suffix in ipairs(EDIT_ART) do
			local region = ebName and _G[ebName .. suffix]
			if region then
				region:SetAlpha(0)
			end
		end
		for _, key in ipairs(EDIT_FOCUS_ART) do
			if eb[key] then
				eb[key]:SetAlpha(0)
			end
		end
		skin.edit = newBox(eb, eb, EDIT_INSET_X, -EDIT_INSET_Y, -EDIT_INSET_X, EDIT_INSET_Y)
		skin.editBox = eb
	end

	local copy = CreateFrame("Button", nil, cf)
	copy:SetSize(COPY_SIZE, COPY_SIZE)
	copy:SetPoint("BOTTOMRIGHT", skin.panel.bg, "TOPRIGHT", 0, 2)
	local copyIcon = copy:CreateTexture(nil, "ARTWORK")
	copyIcon:SetAllPoints()
	copyIcon:SetTexture(ns.Media:Icon("segment"))
	copyIcon:SetVertexColor(1, 1, 1, 0.7)
	copy:SetScript("OnClick", function()
		self:ShowCopy(cf)
	end)
	copy:SetScript("OnEnter", function(owner)
		copyIcon:SetVertexColor(1, 1, 1, 1)
		GameTooltip:SetOwner(owner, "ANCHOR_TOP")
		GameTooltip:SetText("Copy chat")
		GameTooltip:Show()
	end)
	copy:SetScript("OnLeave", function()
		copyIcon:SetVertexColor(1, 1, 1, 0.7)
		GameTooltip:Hide()
	end)
	skin.copy = copy

	local hide = CreateFrame("Button", nil, UIParent)
	hide:SetSize(HIDE_SIZE, HIDE_SIZE)
	hide:SetPoint("RIGHT", copy, "LEFT", -2, 0)
	local hideIcon = hide:CreateTexture(nil, "ARTWORK")
	hideIcon:SetAllPoints()
	hideIcon:SetVertexColor(1, 1, 1, 0.7)
	hide.icon = hideIcon
	hide:SetScript("OnClick", function()
		self:ToggleHidden(skin)
	end)
	hide:SetScript("OnEnter", function(owner)
		hideIcon:SetVertexColor(1, 1, 1, 1)
		GameTooltip:SetOwner(owner, "ANCHOR_TOP")
		GameTooltip:SetText(skin.hidden and "Show chat" or "Hide chat")
		GameTooltip:Show()
	end)
	hide:SetScript("OnLeave", function()
		hideIcon:SetVertexColor(1, 1, 1, 0.7)
		GameTooltip:Hide()
	end)
	skin.hide = hide
	self:ApplyHiddenState(skin, false)

	self.skins[cf] = skin
	ns.Debug:Log("Chat", "skin", name)
end

function Chat:ApplySkin(skin)
	local p = self.db.profile
	local path = ns.Media:FontPath(p.font)
	setFace(skin.frame, path)
	paintBox(skin.panel, p.bgOpacity)
	if skin.tab then
		setFace(skin.tab:GetFontString(), path)
	end
	if skin.edit then
		paintBox(skin.edit, p.bgOpacity)
		setBoxAlpha(skin.edit, 1)
		setFace(skin.editBox, path)
		for _, key in ipairs(EDIT_TEXT) do
			if skin.editBox[key] then
				setFace(skin.editBox[key], path)
			end
		end
	end
	self:SetSkinAlpha(skin, skin.alpha)
	self:ApplyEditBoxHistory(skin)
	self:ApplyFrameFontSize(skin)
	self:ApplyHiddenState(skin, skin.hidden)
	if skin.hide then
		skin.hide:SetShown(p.hideButton)
	end
end

function Chat:Apply()
	self.db.profile.fontSize = L.ClampFontSize(self.db.profile.fontSize)
	self.db.profile.autoHide = self:AutoHideSeconds()
	for _, skin in pairs(self.skins) do
		self:ApplySkin(skin)
	end
	self:SetURLFilter(self.db.profile.urls)
	self:ApplyTimestamps()
end

function Chat:ApplyTimestamps()
	local current = C_CVar.GetCVar("showTimestamps")
	if issecretvalue(current) then
		current = nil
	end
	local value = L.TimestampCVar(self.db.profile.timestamps, current)
	if value then
		C_CVar.SetCVar("showTimestamps", value)
		ns.Debug:Log("Chat", "timestamps", value)
	end
end

function Chat:SetSkinAlpha(skin, alpha)
	setBoxAlpha(skin.panel, alpha)
	skin.copy:SetAlpha(alpha)
	skin.copy:SetShown(self.db.profile.copyButton and alpha > 0.05)
	if skin.hide then
		local hideAlpha = skin.hidden and 1 or alpha
		skin.hide:SetAlpha(hideAlpha)
		skin.hide:SetShown(self.db.profile.hideButton and (skin.hidden or hideAlpha > 0.05))
	end
end

function Chat:IsActive(skin)
	if skin.frame:IsMouseOver(HOVER_TOP, -2, -2, 2) then
		return true
	end
	return skin.editBox ~= nil and skin.editBox:HasFocus()
end

-- Every frame only while a fade runs; at rest the hover poll drops to IDLE_POLL.
function Chat:Tick(elapsed)
	self.pendingElapsed = (self.pendingElapsed or 0) + elapsed
	if not self.fading and self.pendingElapsed < IDLE_POLL then
		return
	end
	local idleElapsed = self.pendingElapsed
	self.pendingElapsed = 0

	if #CHAT_FRAMES ~= self.knownFrames then
		self:SkinAll()
	end
	local p = self.db.profile
	local low = p.fadeOpacity / 100
	local autoHide = self:AutoHideSeconds()
	local fading = false
	for cf, skin in pairs(self.skins) do
		if cf:IsVisible() then
			local active = self:IsActive(skin)
			if active and skin.hiddenByAuto then
				self:ApplyHiddenState(skin, false)
			end
			skin.idle = active and 0 or skin.idle + idleElapsed
			if L.AutoHideDue(autoHide, skin.idle) and not skin.hidden then
				self:ApplyHiddenState(skin, true, true)
			end
			local target = L.FadeTarget(p.fade, skin.idle, FADE_DELAY, low)
			if skin.alpha ~= target then
				skin.alpha = L.Approach(skin.alpha, target, elapsed * FADE_RATE)
				self:SetSkinAlpha(skin, skin.alpha)
				fading = fading or skin.alpha ~= target
			end
		end
	end
	self.fading = fading
end

function Chat:SetURLFilter(on)
	on = on == true
	if on == self.urlFilterOn then
		return
	end
	for _, event in ipairs(URL_EVENTS) do
		if on then
			ChatFrameUtil.AddMessageEventFilter(event, urlFilter)
		else
			ChatFrameUtil.RemoveMessageEventFilter(event, urlFilter)
		end
	end
	self.urlFilterOn = on
	ns.Debug:Log("Chat", "url filter", on)
end

function Chat:OnItemRef(link)
	local url = L.ParseLink(link)
	if url and self:IsEnabled() then
		self:ShowURL(url)
	end
end

function Chat:ShowURL(url)
	if self.urlFrame then
		AceGUI:Release(self.urlFrame)
	end
	local frame = AceGUI:Create("Frame")
	frame:SetTitle("Link")
	frame:SetLayout("Fill")
	frame:SetWidth(460)
	frame:SetHeight(110)
	frame:SetStatusText("Ctrl+C to copy")
	frame:SetCallback("OnClose", function(widget)
		AceGUI:Release(widget)
		self.urlFrame = nil
	end)
	self.urlFrame = frame

	local edit = AceGUI:Create("EditBox")
	edit:SetLabel("")
	edit:DisableButton(true)
	edit:SetText(url)
	frame:AddChild(edit)
	edit:SetFocus()
	edit:HighlightText()
end

function Chat:CopyLines(cf)
	local lines, skipped = {}, 0
	for i = 1, cf:GetNumMessages() do
		local text = cf:GetMessageInfo(i)
		if issecretvalue(text) then
			skipped = skipped + 1
		elseif type(text) == "string" then
			lines[#lines + 1] = L.PlainText(text)
		end
	end
	return lines, skipped
end

function Chat:ShowCopy(cf)
	cf = cf or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
	local lines, skipped = self:CopyLines(cf)

	if not self.copyFrame then
		local frame = AceGUI:Create("Frame")
		frame:SetLayout("Fill")
		frame:SetCallback("OnClose", function(widget)
			AceGUI:Release(widget)
			self.copyFrame = nil
			self.copyEdit = nil
		end)
		local edit = AceGUI:Create("MultiLineEditBox")
		edit:SetLabel("")
		edit:DisableButton(true)
		frame:AddChild(edit)
		self.copyFrame, self.copyEdit = frame, edit
	end

	local status = #lines .. " lines"
	if skipped > 0 then
		status = status .. ", " .. skipped .. " hidden (secret)"
	end
	self.copyFrame:SetTitle("Copy chat")
	self.copyFrame:SetStatusText(status)
	self.copyEdit:SetText(table.concat(lines, "\n"))
	self.copyEdit:SetFocus()
	self.copyEdit:HighlightText()
	self.copyFrame.frame:Raise()
	ns.Debug:Log("Chat", "copy", #lines, skipped)
end

function Chat:BindingToggleChat()
	if not self:IsEnabled() then
		ns.addon:Print("Chat module is off")
		return
	end
	local hide = false
	for _, skin in pairs(self.skins) do
		if not skin.hidden then
			hide = true
			break
		end
	end
	for _, skin in pairs(self.skins) do
		self:ApplyHiddenState(skin, hide, false)
		skin.idle = 0
	end
end

function Chat:GetOptions()
	local chat = self
	local function get(key)
		return function()
			return chat.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			chat.db.profile[key] = value
			chat:Refresh()
		end
	end
	local function toggle(key, name, order, desc)
		return { type = "toggle", name = name, desc = desc, order = order, get = get(key), set = set(key) }
	end
	local function range(key, name, order)
		return {
			type = "range",
			name = name,
			order = order,
			min = 0,
			max = 100,
			step = 5,
			get = get(key),
			set = set(key),
		}
	end

	local fadeOpacity = range("fadeOpacity", "Idle background opacity", 5)
	fadeOpacity.disabled = function()
		return not chat.db.profile.fade
	end

	local autoHideValues =
		{ [0] = "Never", [10] = "10 seconds", [20] = "20 seconds", [30] = "30 seconds", [60] = "1 minute" }

	return {
		type = "group",
		name = "Chat",
		args = {
			enabled = toggle("enabled", "Enabled", 1, "Turning it off needs /reload to restore Blizzard's chat style"),
			font = {
				type = "select",
				name = "Font",
				order = 2,
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", chat.db.profile.font)
				end,
				get = get("font"),
				set = set("font"),
			},
			fontSize = {
				type = "range",
				name = "Font size",
				desc = "0 uses Blizzard's per-window size",
				order = 3,
				min = 0,
				max = 24,
				step = 1,
				get = get("fontSize"),
				set = function(_, value)
					chat.db.profile.fontSize = L.ClampFontSize(value)
					chat:Refresh()
				end,
			},
			bgOpacity = range("bgOpacity", "Background opacity", 4),
			fade = toggle(
				"fade",
				"Fade when idle",
				5,
				"Fades the background and copy button while the mouse is away and you are not typing"
			),
			fadeOpacity = fadeOpacity,
			urls = toggle("urls", "Clickable links", 6, "Turns web addresses in chat into links you can copy"),
			copyButton = toggle("copyButton", "Copy button", 7, "Also available as /mui copy"),
			hideButton = toggle("hideButton", "Hide button", 8, "Button beside copy to hide or show chat"),
			autoHide = {
				type = "select",
				name = "Hide chat after",
				order = 9,
				values = autoHideValues,
				get = get("autoHide"),
				set = set("autoHide"),
			},
			history = toggle("history", "Edit history", 10, "Arrow keys cycle your recent chat inputs"),
			timestamps = {
				type = "select",
				name = "Timestamps",
				desc = "Time shown before each new chat line. Game setting leaves Blizzard's own choice alone; "
					.. "turning Chat off keeps the last format.",
				order = 11,
				values = L.TimestampValues(),
				get = get("timestamps"),
				set = set("timestamps"),
			},
		},
	}
end

function Chat:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, v in pairs({
					["ChatFrameUtil.AddMessageEventFilter"] = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter,
					["ChatFrameUtil.RemoveMessageEventFilter"] = ChatFrameUtil
						and ChatFrameUtil.RemoveMessageEventFilter,
					["EventRegistry.RegisterCallback"] = EventRegistry and EventRegistry.RegisterCallback,
					UIParent = UIParent,
					CHAT_FRAMES = CHAT_FRAMES,
					CHAT_FRAME_TEXTURES = CHAT_FRAME_TEXTURES,
				}) do
					if v == nil then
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
			name = "frames",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local count = 0
				for _ in pairs(self.skins) do
					count = count + 1
				end
				return (count == #CHAT_FRAMES) and "PASS" or "FAIL", count, #CHAT_FRAMES
			end,
		},
		{
			name = "blizzard art",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local shown = {}
				for cf in pairs(self.skins) do
					local name = cf:GetName()
					for _, key in ipairs(CHAT_FRAME_TEXTURES) do
						local region = _G[name .. key]
						if region and region:IsShown() then
							shown[#shown + 1] = name .. key
						end
					end
				end
				table.sort(shown)
				if #shown > 0 then
					return "FAIL", #shown, shown[1]
				end
				return "PASS"
			end,
		},
		{
			name = "panel",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local skin = self.skins[DEFAULT_CHAT_FRAME]
				if not skin then
					return "FAIL", "not skinned"
				end
				local width, height = skin.panel.bg:GetSize()
				local ok = width > 0 and height > 0
				return ok and "PASS" or "FAIL", width, height, skin.alpha, skin.idle
			end,
		},
		{
			name = "font",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local expected = ns.Media:FontPath(self.db.profile.font)
				local path, size = DEFAULT_CHAT_FRAME:GetFont()
				local ebPath = DEFAULT_CHAT_FRAME.editBox and DEFAULT_CHAT_FRAME.editBox:GetFont()
				local ok = path == expected and ebPath == expected
				return ok and "PASS" or "FAIL", path, size, ebPath, ns.Media:Resolve("font", self.db.profile.font)
			end,
		},
		{
			name = "edit box",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local eb = DEFAULT_CHAT_FRAME.editBox
				if not eb then
					return "INFO", "missing"
				end
				local visible = {}
				for _, suffix in ipairs(EDIT_ART) do
					local region = _G[eb:GetName() .. suffix]
					if region and region:GetAlpha() > 0 then
						visible[#visible + 1] = suffix
					end
				end
				for _, key in ipairs(EDIT_FOCUS_ART) do
					if eb[key] and eb[key]:GetAlpha() > 0 then
						visible[#visible + 1] = key
					end
				end
				return (#visible == 0) and "PASS" or "FAIL", eb:IsShown(), unpack(visible)
			end,
		},
		{
			name = "url filter",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local _, count = L.WrapURLs("see https://example.com", URL_HEX)
				local ok = self.urlFilterOn == (self.db.profile.urls == true) and count == 1
				return ok and "PASS" or "FAIL", self.urlFilterOn, count, self.urlLinks
			end,
		},
		{
			name = "copy",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local lines, skipped = self:CopyLines(DEFAULT_CHAT_FRAME)
				return "INFO", #lines, skipped, DEFAULT_CHAT_FRAME:GetNumMessages()
			end,
		},
		{
			name = "timestamps",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local choice = self.db.profile.timestamps
				local cvar = C_CVar.GetCVar("showTimestamps")
				if issecretvalue(cvar) then
					cvar = nil
				end
				local ok = choice == L.TIMESTAMP_GAME or choice == cvar
				local chatFormat = "missing"
				if type(GetChatTimestampFormat) == "function" then
					chatFormat = GetChatTimestampFormat()
					if issecretvalue(chatFormat) then
						chatFormat = "secret"
					elseif cvar ~= nil then
						ok = ok and chatFormat == (cvar ~= "none" and cvar or nil)
					end
				end
				local status = ok and "PASS" or "FAIL"
				if type(cvar) == "string" and cvar ~= "none" then
					return status, choice, cvar, chatFormat, date(cvar)
				end
				return status, choice, cvar, chatFormat
			end,
		},
	}
end
