local addonName, ns = ...
local L = ns.CooldownManagerLogic

local FALLBACK_TEXTURE = 134400

local Icons = {
	stats = {
		created = 0,
		updates = 0,
		secretReads = 0,
	},
}

ns.CooldownManagerIcons = Icons

local slotItems = {}
local chargeMax = {} -- spellID -> boolean

local function markSecretRead()
	Icons.stats.secretReads = Icons.stats.secretReads + 1
end

local function isKnown(id)
	if type(C_SpellBook) ~= "table" then
		return false
	end
	if type(C_SpellBook.IsSpellKnown) == "function" and C_SpellBook.IsSpellKnown(id) == true then
		return true
	end
	return type(C_SpellBook.IsSpellInSpellBook) == "function"
		and type(Enum.SpellBookSpellBank) == "table"
		and C_SpellBook.IsSpellInSpellBook(id, Enum.SpellBookSpellBank.Player, false) == true
end

local function spellName(id)
	if type(id) ~= "number" then
		return nil
	end
	local name = C_Spell.GetSpellName(id)
	if type(name) ~= "string" or issecretvalue(name) then
		return nil
	end
	return name
end

local function setTooltipMotion(icon, enabled)
	if type(icon.SetMouseMotionEnabled) == "function" then
		icon:SetMouseMotionEnabled(enabled)
	elseif type(icon.EnableMouse) == "function" then
		icon:EnableMouse(enabled)
	end
end

local function applyTooltip(icon)
	setTooltipMotion(icon, icon.tooltips == true)
end

local function showTooltip(icon)
	if icon.tooltips ~= true then
		return
	end
	if icon.tooltipSpellID then
		GameTooltip:SetOwner(icon, "ANCHOR_TOP")
		GameTooltip:SetSpellByID(icon.tooltipSpellID)
		GameTooltip:Show()
		return
	end
	if icon.tooltipSlot then
		GameTooltip:SetOwner(icon, "ANCHOR_TOP")
		GameTooltip:SetInventoryItem("player", icon.tooltipSlot)
		GameTooltip:Show()
		return
	end
	if icon.tooltipItemID then
		GameTooltip:SetOwner(icon, "ANCHOR_TOP")
		if type(GameTooltip.SetItemByID) == "function" then
			GameTooltip:SetItemByID(icon.tooltipItemID)
			GameTooltip:Show()
			return
		end
		GameTooltip:SetHyperlink("item:" .. icon.tooltipItemID)
		GameTooltip:Show()
	end
end

local function hideTooltip()
	GameTooltip:Hide()
end

function Icons.SetGlow(icon, on)
	if not icon or not icon.glow then
		return
	end

	if on then
		icon.glow:Show()
		if icon.glowAnim and not icon.glowAnim:IsPlaying() then
			icon.glowAnim:Play()
		end
		return
	end

	if icon.glowAnim and icon.glowAnim:IsPlaying() then
		icon.glowAnim:Stop()
	end
	icon.glow:SetAlpha(0)
	icon.glow:Hide()
end

local applyReadyAlpha

local function onCooldownDone(self)
	local icon = self:GetParent()
	if icon.hideWhenReady then
		applyReadyAlpha(icon)
	end
end

function Icons.Create(parent)
	local icon = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	icon:SetBackdrop({
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	icon:SetBackdropBorderColor(0, 0, 0, 1)

	local texture = icon:CreateTexture(nil, "ARTWORK")
	texture:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	texture:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon.texture = texture

	local rangeTint = icon:CreateTexture(nil, "ARTWORK", nil, 1)
	rangeTint:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	rangeTint:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	rangeTint:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	rangeTint:SetVertexColor(0.8, 0.1, 0.1)
	rangeTint:SetAlpha(0)
	icon.rangeTint = rangeTint

	local cooldown = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
	cooldown:SetAllPoints(icon)
	cooldown:SetDrawEdge(false)
	icon.cooldown = cooldown

	local chargeCooldown = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
	chargeCooldown:SetAllPoints(icon)
	chargeCooldown:SetDrawSwipe(false)
	chargeCooldown:SetDrawEdge(true)
	chargeCooldown:SetHideCountdownNumbers(true)
	icon.chargeCooldown = chargeCooldown

	cooldown:HookScript("OnCooldownDone", onCooldownDone)
	chargeCooldown:HookScript("OnCooldownDone", onCooldownDone)

	local overlay = CreateFrame("Frame", nil, icon)
	overlay:SetAllPoints(icon)
	overlay:SetFrameLevel(chargeCooldown:GetFrameLevel() + 1)
	icon.overlay = overlay

	local count = overlay:CreateFontString(nil, "OVERLAY")
	count:SetPoint("BOTTOMRIGHT", icon)
	icon.count = count

	local glow = icon:CreateTexture(nil, "OVERLAY")
	glow:SetBlendMode("ADD")
	glow:SetTexture(ns.Media:Icon("glow"))
	glow:SetPoint("CENTER", icon, "CENTER")
	glow:SetAlpha(0)
	icon.glow = glow

	local glowAnim = glow:CreateAnimationGroup()
	glowAnim:SetLooping("REPEAT")
	local up = glowAnim:CreateAnimation("Alpha")
	up:SetDuration(0.6)
	up:SetSmoothing("IN_OUT")
	up:SetFromAlpha(0.2)
	up:SetToAlpha(0.9)
	local down = glowAnim:CreateAnimation("Alpha")
	down:SetDuration(0.6)
	down:SetSmoothing("IN_OUT")
	down:SetFromAlpha(0.9)
	down:SetToAlpha(0.2)
	icon.glowAnim = glowAnim
	glow:Hide()

	if type(icon.SetMouseClickEnabled) == "function" then
		icon:SetMouseClickEnabled(false)
	end
	icon:EnableMouse(false)
	icon:SetScript("OnEnter", showTooltip)
	icon:SetScript("OnLeave", hideTooltip)

	Icons.stats.created = Icons.stats.created + 1
	return icon
end

function Icons.Style(icon, size, style)
	if not icon then
		return
	end

	icon:SetSize(size, size)
	if icon.glow then
		local glowSize = size * 1.6
		icon.glow:SetSize(glowSize, glowSize)
	end

	if style then
		ns.Media:SetFont(icon.count, style.font, style.fontSize, "OUTLINE")
		local timer = icon.cooldown and icon.cooldown:GetCountdownFontString()
		if timer then
			ns.Media:SetFont(timer, style.font, style.fontSize, "OUTLINE")
		end
		if icon.cooldown then
			icon.cooldown:SetHideCountdownNumbers(not style.showCountdown)
		end
		icon.tooltips = style.tooltips == true
		applyTooltip(icon)
	end

	if icon.chargeCooldown then
		icon.chargeCooldown:SetHideCountdownNumbers(true)
	end
end

function Icons.Resolve(entry)
	local resolved = {
		type = entry and entry.type,
		known = false,
	}

	if type(entry) ~= "table" then
		return resolved
	end

	if entry.type == "spell" then
		local name = entry.name or spellName(entry.id)
		local info = type(name) == "string" and C_Spell.GetSpellInfo(name)
		if type(info) == "table" then
			local spellID = info.spellID
			if issecretvalue(spellID) then
				spellID = nil
			end
			local infoName = info.name
			if issecretvalue(infoName) then
				infoName = nil
			end
			resolved.spellID = spellID or entry.id
			resolved.name = infoName or name
		else
			resolved.spellID = entry.id
			resolved.name = name
		end

		if type(resolved.spellID) == "number" then
			resolved.known = isKnown(resolved.spellID)
			resolved.texture = C_Spell.GetSpellTexture(resolved.spellID)

			local id = resolved.spellID
			local chargeInfo = C_Spell.GetSpellCharges(id)
			local max = type(chargeInfo) == "table" and chargeInfo.maxCharges
			if type(max) == "number" and not issecretvalue(max) then
				chargeMax[id] = max > 1
			end
			resolved.hasCharges = chargeMax[id] == true
		end
		resolved.lowerName = L.Lower(resolved.name)
		return resolved
	end

	if entry.type == "item" then
		resolved.itemID = entry.id
		resolved.texture = C_Item.GetItemIconByID(entry.id)
		resolved.name = C_Item.GetItemNameByID(entry.id)
		resolved.known = true
		return resolved
	end

	if entry.type == "slot" then
		resolved.slot = entry.slot
		local itemID = GetInventoryItemID("player", entry.slot)
		if issecretvalue(itemID) then
			itemID = slotItems[entry.slot]
		else
			slotItems[entry.slot] = itemID
		end
		resolved.itemID = itemID
		resolved.texture = itemID and C_Item.GetItemIconByID(itemID) or nil
		resolved.name = itemID and C_Item.GetItemNameByID(itemID) or nil
		resolved.known = itemID ~= nil and C_Item.GetItemSpell(itemID) ~= nil
		return resolved
	end

	return resolved
end

function Icons.Bind(icon, entry, resolved)
	icon.entry = entry
	icon.resolved = resolved
	icon.tooltipSpellID = nil
	icon.tooltipItemID = nil
	icon.tooltipSlot = nil

	icon.texture:SetTexture((resolved and resolved.texture) or FALLBACK_TEXTURE)
	icon.texture:SetDesaturated(false)
	icon.texture:SetVertexColor(1, 1, 1)
	icon.rangeTint:SetTexture((resolved and resolved.texture) or FALLBACK_TEXTURE)
	icon.rangeTint:SetAlpha(0)
	icon.count:SetText("")

	icon.cooldown:Clear()
	icon.chargeCooldown:Clear()
	Icons.SetGlow(icon, false)

	if resolved then
		if resolved.type == "spell" and type(resolved.spellID) == "number" then
			icon.tooltipSpellID = resolved.spellID
		elseif (resolved.type == "item" or resolved.type == "slot") and type(resolved.itemID) == "number" then
			icon.tooltipItemID = resolved.itemID
			if resolved.type == "slot" then
				icon.tooltipSlot = resolved.slot
			end
		end
	end

	applyTooltip(icon)
end

function applyReadyAlpha(icon)
	local resolved = icon.resolved or {}

	if resolved.type == "spell" and type(resolved.spellID) == "number" then
		local id = resolved.spellID
		local duration = resolved.hasCharges and C_Spell.GetSpellChargeDuration(id) or nil
		duration = duration or C_Spell.GetSpellCooldownDuration(id, true)
		if duration then
			icon:SetAlphaFromBoolean(duration:IsZero(), 0, 1)
		else
			icon:SetAlpha(1)
		end
		return
	end

	if (resolved.type == "item" or resolved.type == "slot") and type(resolved.itemID) == "number" then
		local start, duration, enable = C_Item.GetItemCooldown(resolved.itemID)
		icon:SetAlpha(L.ItemCooldownAlpha(L.ItemCooldownState(start, duration, enable, issecretvalue)))
		return
	end

	icon:SetAlpha(1)
end

function Icons.ApplyCooldownAlpha(icon, bar, unlocked)
	icon.hideWhenReady = L.HidesWhenReady(bar, unlocked)
	if icon.hideWhenReady then
		applyReadyAlpha(icon)
	else
		icon:SetAlpha(1)
	end
end

function Icons.BindMissing(icon, spellID)
	local t = type(spellID) == "number" and C_Spell.GetSpellTexture(spellID)
	if issecretvalue(t) or not t then
		t = FALLBACK_TEXTURE
	end

	icon.entry = nil
	icon.resolved = nil
	icon.tooltipItemID = nil
	icon.tooltipSlot = nil
	icon.tooltipSpellID = type(spellID) == "number" and spellID or nil

	icon.texture:SetTexture(t)
	icon.texture:SetDesaturated(true)
	icon.texture:SetVertexColor(1, 1, 1)
	icon.rangeTint:SetTexture(t)
	icon.rangeTint:SetAlpha(0.4)
	icon:SetBackdropBorderColor(1, 0, 0, 1)
	icon.count:SetText("")
	icon.cooldown:Clear()
	icon.chargeCooldown:Clear()
	Icons.SetGlow(icon, true)
	applyTooltip(icon)
end

local function applyUsableTint(icon, usable, insufficient)
	if issecretvalue(usable) or issecretvalue(insufficient) then
		return
	end

	if usable == false then
		icon.texture:SetVertexColor(0.4, 0.4, 0.4)
	elseif insufficient == true then
		icon.texture:SetVertexColor(0.5, 0.5, 1.0)
	else
		icon.texture:SetVertexColor(1, 1, 1)
	end
end

local function updateSpell(icon, bar)
	local resolved = icon.resolved or {}
	local spellID = resolved.spellID
	if type(spellID) ~= "number" then
		icon.count:SetText("")
		icon.cooldown:Clear()
		icon.chargeCooldown:Clear()
		return "unknown"
	end

	local duration = C_Spell.GetSpellCooldownDuration(spellID, not bar.showGCD)
	if duration then
		icon.cooldown:SetCooldownFromDurationObject(duration, true)
	else
		icon.cooldown:Clear()
	end

	local chargeDuration = C_Spell.GetSpellChargeDuration(spellID)
	if chargeDuration then
		icon.chargeCooldown:SetCooldownFromDurationObject(chargeDuration, true)
	else
		icon.chargeCooldown:Clear()
	end

	local count = C_Spell.GetSpellDisplayCount(spellID, 99, "*")
	if issecretvalue(count) then
		local ok = pcall(icon.count.SetText, icon.count, count)
		if not ok then
			icon.count:SetText("")
			markSecretRead()
		end
	elseif count == nil then
		icon.count:SetText("")
	else
		local ok = pcall(icon.count.SetText, icon.count, count)
		if not ok then
			icon.count:SetText("")
			markSecretRead()
		end
	end

	local state = L.CooldownState(C_Spell.GetSpellCooldown(spellID), issecretvalue)
	if bar.desaturate and state == "cooling" then
		icon.texture:SetDesaturated(true)
	elseif state == "ready" or state == "gcd" then
		icon.texture:SetDesaturated(false)
	end

	local usable, insufficient = C_Spell.IsSpellUsable(spellID)
	applyUsableTint(icon, usable, insufficient)
	return state
end

local function updateItem(icon, bar)
	local resolved = icon.resolved or {}
	local itemID = resolved.itemID
	if type(itemID) ~= "number" then
		icon.count:SetText("")
		icon.cooldown:Clear()
		return "unknown"
	end

	local start, duration, enable = C_Item.GetItemCooldown(itemID)
	local state = L.ItemCooldownState(start, duration, enable, issecretvalue)
	if issecretvalue(start) or issecretvalue(duration) or issecretvalue(enable) then
		markSecretRead()
	elseif start == nil or duration == nil then
		icon.cooldown:Clear()
	else
		if duration > 0 then
			icon.cooldown:SetCooldown(start, duration)
		else
			icon.cooldown:Clear()
		end
	end
	icon.chargeCooldown:Clear()

	local count = C_Item.GetItemCount(itemID)
	icon.count:SetText(L.CountText(count, issecretvalue))

	if state == "cooling" and bar.desaturate then
		icon.texture:SetDesaturated(true)
	elseif type(count) == "number" and not issecretvalue(count) then
		icon.texture:SetDesaturated(count == 0)
	elseif state == "ready" or state == "gcd" then
		icon.texture:SetDesaturated(false)
	end

	local usable, insufficient = C_Item.IsUsableItem(itemID)
	applyUsableTint(icon, usable, insufficient)
	return state
end

function Icons.Update(icon, bar)
	Icons.stats.updates = Icons.stats.updates + 1
	if type(icon) ~= "table" or type(bar) ~= "table" then
		return "unknown"
	end

	if icon.resolved and icon.resolved.type == "spell" then
		return updateSpell(icon, bar)
	end

	if icon.resolved and (icon.resolved.type == "item" or icon.resolved.type == "slot") then
		return updateItem(icon, bar)
	end

	return "unknown"
end

function Icons.UpdateRange(icon, bar)
	local resolved = icon.resolved
	if bar.rangeTint ~= true or type(resolved) ~= "table" or resolved.type ~= "spell" then
		icon.rangeTint:SetAlpha(0)
		return "off"
	end

	local token = resolved.name
	if type(token) ~= "string" then
		token = resolved.spellID
	end
	if type(token) ~= "string" and type(token) ~= "number" then
		icon.rangeTint:SetAlpha(0)
		return "off"
	end

	local moOk, mo = pcall(C_Spell.IsSpellInRange, token, "mouseover")
	if not moOk then
		mo = nil
	end
	local tgOk, tg = pcall(C_Spell.IsSpellInRange, token, "target")
	if not tgOk then
		tg = nil
	end

	local state, value = L.RangeState(mo, tg, issecretvalue)
	if state == "secret" then
		icon.rangeTint:SetAlphaFromBoolean(value, 0, 1)
	elseif state == "out" then
		icon.rangeTint:SetAlpha(1)
	else
		icon.rangeTint:SetAlpha(0)
	end
	return state
end

function Icons.MatchesSpell(resolved, spellID)
	if type(resolved) ~= "table" or type(spellID) ~= "number" or issecretvalue(spellID) then
		return false
	end

	if type(resolved.spellID) == "number" and resolved.spellID == spellID then
		return true
	end

	if type(resolved.lowerName) ~= "string" then
		return false
	end

	local name = C_Spell.GetSpellName(spellID)
	if type(name) ~= "string" or issecretvalue(name) then
		return false
	end
	return L.Lower(name) == resolved.lowerName
end

function Icons.IsOverlayed(resolved)
	if type(resolved) ~= "table" or type(resolved.spellID) ~= "number" then
		return false
	end
	if type(C_SpellActivationOverlay) ~= "table" or type(C_SpellActivationOverlay.IsSpellOverlayed) ~= "function" then
		return false
	end
	local active = C_SpellActivationOverlay.IsSpellOverlayed(resolved.spellID)
	if issecretvalue(active) then
		return false
	end
	return active == true
end

ns.Debug:RegisterChecks("CooldownManager", function()
	return {
		{
			name = "icons created",
			run = function()
				return "PASS", Icons.stats.created
			end,
		},
		{
			name = "icons secret reads",
			run = function()
				return "PASS", Icons.stats.secretReads, Icons.stats.updates
			end,
		},
		{
			name = "icons cooldown apis",
			run = function()
				local missing = {}
				if type(C_Spell) ~= "table" or type(C_Spell.GetSpellCooldownDuration) ~= "function" then
					table.insert(missing, "C_Spell.GetSpellCooldownDuration")
				end
				if type(C_Spell) ~= "table" or type(C_Spell.GetSpellChargeDuration) ~= "function" then
					table.insert(missing, "C_Spell.GetSpellChargeDuration")
				end
				if type(C_Item) ~= "table" or type(C_Item.GetItemCooldown) ~= "function" then
					table.insert(missing, "C_Item.GetItemCooldown")
				end
				if type(C_Spell) ~= "table" or type(C_Spell.IsSpellInRange) ~= "function" then
					table.insert(missing, "C_Spell.IsSpellInRange")
				end
				local probe = Icons.Create(UIParent)
				local hasDurationObject = type(probe.cooldown.SetCooldownFromDurationObject) == "function"
				local hasAlphaFromBoolean = type(probe.rangeTint.SetAlphaFromBoolean) == "function"
				probe:Hide()
				if not hasDurationObject then
					table.insert(missing, "Cooldown.SetCooldownFromDurationObject")
				end
				if not hasAlphaFromBoolean then
					table.insert(missing, "Texture.SetAlphaFromBoolean")
				end
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
	}
end)
