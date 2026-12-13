local addonName, ns = ...

local L = ns.CooldownManagerLogic
local TL = ns.CooldownManagerTimerLogic
local Icons = ns.CooldownManagerIcons

local FALLBACK_TEXTURE = 134400

local Timers = {
	stats = {
		casts = 0,
	},
}
ns.CooldownManagerTimers = Timers

local configs = {}
local active = {}
local icons = {}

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

local function ensureIcon(key, i, root)
	icons[key] = icons[key] or {}
	local icon = icons[key][i]
	if icon then
		return icon
	end
	icon = Icons.Create(root)
	icons[key][i] = icon
	return icon
end

function Timers.Configure(key, root, bar, entriesFn, style)
	configs[key] = { root = root, bar = bar, entriesFn = entriesFn, style = style }
	active[key] = active[key] or {}
	Timers.Render(key)
end

function Timers.Render(key)
	local cfg = configs[key]
	if not cfg then
		return
	end

	local bar = cfg.bar
	local entries = type(cfg.entriesFn) == "function" and cfg.entriesFn() or {}
	local now = GetTime()
	local visible = TL.Visible(active[key] or {}, entries, now, L.EntryKey)
	local rendered = math.min(#visible, bar.maxIcons)

	for i = 1, rendered do
		local item = visible[i]
		local icon = ensureIcon(key, i, cfg.root)
		Icons.Style(icon, bar.iconSize, cfg.style)
		local anchor = L.AnchorPoint(bar.growX, bar.growY)
		local x, y = L.IconOffset(i, bar)
		icon:ClearAllPoints()
		icon:SetPoint(anchor, cfg.root, anchor, x, y)
		icon.texture:SetTexture(item.texture or FALLBACK_TEXTURE)
		icon.cooldown:SetCooldown(item.start, item.duration)
		icon.tooltipSpellID = type(item.entry.id) == "number" and item.entry.id or nil
		icon:Show()
	end

	for i = rendered + 1, #(icons[key] or {}) do
		icons[key][i]:Hide()
	end

	local w, h = L.BarSize(rendered, bar)
	cfg.root:SetSize(w, h)
end

function Timers.OnCast(key, spellID)
	local cfg = configs[key]
	if not cfg or type(spellID) ~= "number" or issecretvalue(spellID) then
		return
	end

	local entries = type(cfg.entriesFn) == "function" and cfg.entriesFn() or {}
	local matches = TL.Match(entries, spellID, spellName)
	if #matches == 0 then
		return
	end

	local now = GetTime()
	local texture = C_Spell.GetSpellTexture(spellID)
	if issecretvalue(texture) then
		texture = nil
	end
	active[key] = active[key] or {}

	for _, idx in ipairs(matches) do
		local entry = entries[idx]
		local entryKey = L.EntryKey(entry)
		if entryKey then
			TL.Start(active[key], entryKey, now, entry.duration, texture)
			Timers.stats.casts = Timers.stats.casts + 1
			if entry.sound then
				ns.Media:PlaySound(entry.sound)
			end
			if type(entry.duration) == "number" then
				C_Timer.After(entry.duration + 0.05, function()
					Timers.Render(key)
				end)
			end
		end
	end

	Timers.Render(key)
end

function Timers.Clear(key)
	configs[key] = nil
	active[key] = nil
	if icons[key] then
		for _, icon in ipairs(icons[key]) do
			icon:Hide()
		end
	end
	icons[key] = nil
end

function Timers.ClearAll()
	local keys = {}
	for key in pairs(configs) do
		keys[key] = true
	end
	for key in pairs(active) do
		keys[key] = true
	end
	for key in pairs(icons) do
		keys[key] = true
	end
	for key in pairs(keys) do
		Timers.Clear(key)
	end
end

ns.Debug:RegisterChecks("CooldownManager", function()
	return {
		{
			name = "timers active",
			run = function()
				local count = 0
				for _, list in pairs(active) do
					for _ in pairs(list) do
						count = count + 1
					end
				end
				return "INFO", count
			end,
		},
		{
			name = "timers casts",
			run = function()
				return "PASS", Timers.stats.casts
			end,
		},
		{
			name = "timers root protected",
			run = function()
				local protectedKeys = {}
				for key, cfg in pairs(configs) do
					if cfg.root and type(cfg.root.IsProtected) == "function" and cfg.root:IsProtected() then
						protectedKeys[#protectedKeys + 1] = key
					end
				end
				if #protectedKeys > 0 then
					return "FAIL", unpack(protectedKeys, 1, #protectedKeys)
				end
				return "PASS"
			end,
		},
	}
end)
