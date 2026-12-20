local addonName, ns = ...

local CooldownManagerLogic = {}
ns.CooldownManagerLogic = CooldownManagerLogic

local L = CooldownManagerLogic

L.FIXED_BARS = { "cooldowns", "utility", "buffs", "customBuffs" }
L.NO_SOUND = "None"
L.MAX_CUSTOM_BARS = 5
L.CUSTOM_KEYS = { "custom1", "custom2", "custom3", "custom4", "custom5" }
L.KINDS = { cooldown = "Cooldowns (spells, items, trinkets)", buff = "Buffs" }
L.VISIBILITY = { always = "Always", combat = "In combat", noCombat = "Out of combat", onCooldown = "On cooldown" }
L.ORIENTATIONS = { HORIZONTAL = "Horizontal", VERTICAL = "Vertical" }
L.GROW_X = { RIGHT = "Right", LEFT = "Left" }
L.GROW_Y = { DOWN = "Down", UP = "Up" }
L.RANGES = {
	iconSize = { min = 16, max = 64, step = 1 },
	spacing = { min = 0, max = 20, step = 1 },
	perRow = { min = 1, max = 20, step = 1 },
	maxIcons = { min = 1, max = 40, step = 1 },
	fontSize = { min = 6, max = 24, step = 1 },
	duration = { min = 1, max = 3600 },
}
L.BAR_FIELDS = {
	enabled = true,
	visibility = true,
	iconSize = true,
	spacing = true,
	perRow = true,
	orientation = true,
	growX = true,
	growY = true,
	showCountdown = true,
	showGCD = true,
	desaturate = true,
	procGlow = true,
	rangeTint = true,
	maxIcons = true,
	onlyMine = true,
}
L.TRINKET_SLOTS = { 13, 14 }
L.ENCHANT_SLOTS = {
	{ key = "mainHand", invSlot = 16, enumName = "MainHand", label = "Main hand" },
	{ key = "offHand", invSlot = 17, enumName = "OffHand", label = "Off hand" },
	{ key = "ranged", invSlot = 18, enumName = "Ranged", label = "Ranged" },
}
L.SEED_UTILITY_MS = 60000
L.BUFF_GROUP = "tracked"
L.DEFAULT_ENTRIES = { utility = { { type = "slot", slot = 13 }, { type = "slot", slot = 14 } } }

L.DEFAULT_BARS = {
	cooldowns = {
		kind = "cooldown",
		name = "Cooldowns",
		enabled = true,
		visibility = "always",
		iconSize = 40,
		spacing = 2,
		perRow = 8,
		orientation = "HORIZONTAL",
		growX = "RIGHT",
		growY = "DOWN",
		showCountdown = true,
		showGCD = false,
		desaturate = true,
		procGlow = true,
		rangeTint = true,
		maxIcons = 8,
		onlyMine = false,
		position = { point = "CENTER", x = 0, y = -200 },
	},
	utility = {
		kind = "cooldown",
		name = "Utility",
		enabled = true,
		visibility = "always",
		iconSize = 32,
		spacing = 2,
		perRow = 10,
		orientation = "HORIZONTAL",
		growX = "RIGHT",
		growY = "DOWN",
		showCountdown = true,
		showGCD = false,
		desaturate = true,
		procGlow = true,
		rangeTint = true,
		maxIcons = 8,
		onlyMine = false,
		position = { point = "CENTER", x = 0, y = -248 },
	},
	buffs = {
		kind = "buff",
		name = "Buffs",
		enabled = true,
		visibility = "always",
		iconSize = 32,
		spacing = 2,
		perRow = 8,
		orientation = "HORIZONTAL",
		growX = "RIGHT",
		growY = "DOWN",
		showCountdown = true,
		showGCD = false,
		desaturate = true,
		procGlow = true,
		rangeTint = true,
		maxIcons = 8,
		onlyMine = false,
		position = { point = "CENTER", x = 0, y = -150 },
	},
	customBuffs = {
		kind = "timer",
		name = "Custom Buffs",
		enabled = true,
		visibility = "always",
		iconSize = 32,
		spacing = 2,
		perRow = 8,
		orientation = "HORIZONTAL",
		growX = "RIGHT",
		growY = "DOWN",
		showCountdown = true,
		showGCD = false,
		desaturate = true,
		procGlow = true,
		rangeTint = true,
		maxIcons = 8,
		onlyMine = false,
		position = { point = "CENTER", x = 0, y = -100 },
	},
}

local FIXED_SET = {}
for _, key in ipairs(L.FIXED_BARS) do
	FIXED_SET[key] = true
end

local TRINKET_SLOT_SET = {}
for _, slot in ipairs(L.TRINKET_SLOTS) do
	TRINKET_SLOT_SET[slot] = true
end

local function trim(value)
	if type(value) ~= "string" then
		return nil
	end
	local out = value:match("^%s*(.-)%s*$")
	if out == "" then
		return nil
	end
	return out
end

local function positiveInteger(value)
	if type(value) ~= "number" or value <= 0 or value % 1 ~= 0 then
		return nil
	end
	return value
end

local function parseCustomIndex(key)
	if type(key) ~= "string" then
		return nil
	end
	local n = tonumber(key:match("^custom(%d+)$"))
	if n and n >= 1 and n <= L.MAX_CUSTOM_BARS then
		return n
	end
	return nil
end

local function copyBar(bar)
	local out = {}
	for k, v in pairs(bar) do
		if k == "position" and type(v) == "table" then
			out.position = {
				point = v.point,
				x = v.x,
				y = v.y,
				relativePoint = (v.relativePoint == "CENTER") and "CENTER" or nil,
			}
		else
			out[k] = v
		end
	end
	return out
end

local function defaultPosition(index)
	return { point = "CENTER", x = 0, y = 40 * index }
end

local function roundedClamped(value, range, fallback)
	if type(value) ~= "number" then
		return fallback
	end
	local n = math.floor(value + 0.5)
	if n < range.min then
		return range.min
	end
	if n > range.max then
		return range.max
	end
	return n
end

local function sanitizeName(value, fallback)
	local name = trim(value)
	if not name then
		return fallback
	end
	return name
end

local function sanitizePosition(value, fallback)
	if type(value) ~= "table" then
		return { point = fallback.point, x = fallback.x, y = fallback.y, relativePoint = fallback.relativePoint }
	end
	if type(value.point) ~= "string" or type(value.x) ~= "number" or type(value.y) ~= "number" then
		return { point = fallback.point, x = fallback.x, y = fallback.y, relativePoint = fallback.relativePoint }
	end
	return {
		point = value.point,
		x = value.x,
		y = value.y,
		relativePoint = (value.relativePoint == "CENTER") and "CENTER" or nil,
	}
end

local function boolOr(value, fallback)
	if type(value) == "boolean" then
		return value
	end
	return fallback
end

local function enumOr(value, choices, fallback)
	if type(value) == "string" and choices[value] then
		return value
	end
	return fallback
end

local function cleanSound(sound)
	if type(sound) ~= "string" or sound == "" or sound == L.NO_SOUND then
		return nil
	end
	return sound
end

local function copyEntry(entry)
	if type(entry) ~= "table" then
		return nil
	end
	if entry.type == "spell" then
		return { type = "spell", id = entry.id, name = entry.name }
	elseif entry.type == "buff" then
		return {
			type = "buff",
			id = entry.id,
			name = entry.name,
			sound = cleanSound(entry.sound),
			warnMissing = entry.warnMissing == true or nil,
		}
	elseif entry.type == "timer" then
		return {
			type = "timer",
			id = entry.id,
			name = entry.name,
			duration = entry.duration,
			sound = cleanSound(entry.sound),
		}
	elseif entry.type == "item" then
		return { type = "item", id = entry.id }
	elseif entry.type == "slot" then
		return { type = "slot", slot = entry.slot }
	end
	return nil
end

local function isSecretValue(isSecret, value)
	if type(isSecret) ~= "function" then
		return false
	end
	return isSecret(value) == true
end

function L.IsFixed(key)
	return FIXED_SET[key] == true
end

function L.IsCustomKey(key)
	return parseCustomIndex(key) ~= nil
end

function L.DefaultBar(kind, name, index)
	if kind ~= "cooldown" and kind ~= "buff" then
		return nil
	end
	local idx = tonumber(index) or 1
	idx = math.max(1, math.floor(idx + 0.5))
	local fallbackName = "Bar " .. tostring(idx)
	return {
		kind = kind,
		name = sanitizeName(name, fallbackName),
		enabled = true,
		visibility = "always",
		iconSize = 36,
		spacing = 2,
		perRow = 8,
		orientation = "HORIZONTAL",
		growX = "RIGHT",
		growY = "DOWN",
		showCountdown = true,
		showGCD = false,
		desaturate = true,
		procGlow = true,
		rangeTint = true,
		maxIcons = 8,
		onlyMine = false,
		position = defaultPosition(idx),
	}
end

function L.VisibilityValues(kind)
	local out = {}
	for value, label in pairs(L.VISIBILITY) do
		if value ~= "onCooldown" or kind == "cooldown" then
			out[value] = label
		end
	end
	return out
end

function L.SanitizeBar(key, bar)
	local fixed = L.IsFixed(key)
	if fixed then
		if type(bar) ~= "table" then
			return copyBar(L.DEFAULT_BARS[key])
		end
	else
		if not L.IsCustomKey(key) then
			return nil
		end
		if type(bar) ~= "table" then
			return nil
		end
	end

	local defaults
	if fixed then
		defaults = copyBar(L.DEFAULT_BARS[key])
	else
		defaults = L.DefaultBar(bar.kind, bar.name, parseCustomIndex(key))
		if defaults == nil then
			return nil
		end
	end

	bar.kind = fixed and defaults.kind or defaults.kind
	bar.name = sanitizeName(bar.name, defaults.name)
	bar.enabled = boolOr(bar.enabled, defaults.enabled)
	bar.visibility = enumOr(bar.visibility, L.VisibilityValues(defaults.kind), defaults.visibility)
	bar.iconSize = roundedClamped(bar.iconSize, L.RANGES.iconSize, defaults.iconSize)
	bar.spacing = roundedClamped(bar.spacing, L.RANGES.spacing, defaults.spacing)
	bar.perRow = roundedClamped(bar.perRow, L.RANGES.perRow, defaults.perRow)
	bar.orientation = enumOr(bar.orientation, L.ORIENTATIONS, defaults.orientation)
	bar.growX = enumOr(bar.growX, L.GROW_X, defaults.growX)
	bar.growY = enumOr(bar.growY, L.GROW_Y, defaults.growY)
	bar.showCountdown = boolOr(bar.showCountdown, defaults.showCountdown)
	bar.showGCD = boolOr(bar.showGCD, defaults.showGCD)
	bar.desaturate = boolOr(bar.desaturate, defaults.desaturate)
	bar.procGlow = boolOr(bar.procGlow, defaults.procGlow)
	bar.rangeTint = boolOr(bar.rangeTint, defaults.rangeTint)
	bar.maxIcons = roundedClamped(bar.maxIcons, L.RANGES.maxIcons, defaults.maxIcons)
	bar.onlyMine = boolOr(bar.onlyMine, defaults.onlyMine)
	bar.position = sanitizePosition(bar.position, defaults.position)

	return bar
end

function L.BarKeys(bars)
	local out = {}
	if type(bars) ~= "table" then
		return out
	end

	for _, key in ipairs(L.FIXED_BARS) do
		if bars[key] ~= nil then
			table.insert(out, key)
		end
	end

	local custom = {}
	for key in pairs(bars) do
		local idx = parseCustomIndex(key)
		if idx then
			table.insert(custom, { key = key, index = idx })
		end
	end
	table.sort(custom, function(a, b)
		return a.index < b.index
	end)
	for _, item in ipairs(custom) do
		table.insert(out, item.key)
	end

	return out
end

function L.NextCustomKey(bars)
	if type(bars) ~= "table" then
		return "custom1"
	end
	for i = 1, L.MAX_CUSTOM_BARS do
		local key = "custom" .. i
		if bars[key] == nil then
			return key
		end
	end
	return nil
end

function L.AddBar(profile, kind, name)
	if kind ~= "cooldown" and kind ~= "buff" then
		return nil, "kind"
	end
	if type(profile) ~= "table" then
		return nil, "limit"
	end
	profile.bars = type(profile.bars) == "table" and profile.bars or {}
	local key = L.NextCustomKey(profile.bars)
	if key == nil then
		return nil, "limit"
	end
	profile.bars[key] = L.DefaultBar(kind, name, parseCustomIndex(key))
	return key
end

function L.RemoveBar(profile, key)
	if L.IsFixed(key) then
		return false, "fixed"
	end
	if type(profile) ~= "table" or type(profile.bars) ~= "table" or profile.bars[key] == nil then
		return false, "missing"
	end

	profile.bars[key] = nil
	if type(profile.classes) == "table" then
		for _, state in pairs(profile.classes) do
			if type(state) == "table" then
				if type(state.lists) == "table" then
					state.lists[key] = nil
				end
				if type(state.enchants) == "table" then
					state.enchants[key] = nil
				end
			end
		end
	end

	return true
end

function L.EnsureClass(profile, class)
	if type(profile) ~= "table" then
		profile = {}
	end
	profile.classes = type(profile.classes) == "table" and profile.classes or {}
	local state = profile.classes[class]
	if type(state) ~= "table" then
		state = {}
		profile.classes[class] = state
	end
	state.seeded = state.seeded == true
	state.lists = type(state.lists) == "table" and state.lists or {}
	state.enchants = type(state.enchants) == "table" and state.enchants or {}
	state.dismissedProcs = type(state.dismissedProcs) == "table" and state.dismissedProcs or {}
	return state
end

function L.List(state, key)
	if type(state) ~= "table" then
		state = {}
	end
	state.lists = type(state.lists) == "table" and state.lists or {}
	if type(state.lists[key]) ~= "table" then
		state.lists[key] = {}
	end
	return state.lists[key]
end

local function sanitizeFilter(filter)
	if type(filter) ~= "table" then
		return nil
	end
	local id = positiveInteger(filter.id)
	if not id then
		return nil
	end
	local label = trim(filter.label) or ""
	return { id = id, label = label }
end

local function sanitizeSlot(slotCfg, enabledDefault)
	local out = {}
	if type(slotCfg) ~= "table" then
		slotCfg = {}
	end
	out.enabled = type(slotCfg.enabled) == "boolean" and slotCfg.enabled or enabledDefault
	out.filters = {}
	if type(slotCfg.filters) == "table" then
		for _, filter in ipairs(slotCfg.filters) do
			local clean = sanitizeFilter(filter)
			if clean then
				table.insert(out.filters, clean)
			end
		end
	end
	return out
end

function L.EnchantConfig(state, key)
	if type(state) ~= "table" then
		state = {}
	end
	state.enchants = type(state.enchants) == "table" and state.enchants or {}
	local cfg = state.enchants[key]
	if type(cfg) ~= "table" then
		cfg = {}
		state.enchants[key] = cfg
	end

	local defaults = {
		mainHand = key == "buffs",
		offHand = key == "buffs",
		ranged = false,
	}

	cfg.mainHand = sanitizeSlot(cfg.mainHand, defaults.mainHand)
	cfg.offHand = sanitizeSlot(cfg.offHand, defaults.offHand)
	cfg.ranged = sanitizeSlot(cfg.ranged, defaults.ranged)
	return cfg
end

function L.Lower(name)
	local clean = trim(name)
	if not clean then
		return nil
	end
	return string.lower(clean)
end

function L.EntryKey(entry)
	if type(entry) ~= "table" then
		return nil
	end

	if entry.type == "spell" or entry.type == "buff" or entry.type == "timer" then
		local lower = L.Lower(entry.name)
		if lower then
			return entry.type .. ":" .. lower
		end
		local id = positiveInteger(entry.id)
		if id then
			return entry.type .. ":#" .. id
		end
		return nil
	end

	if entry.type == "item" then
		local id = positiveInteger(entry.id)
		if not id then
			return nil
		end
		return "item:" .. id
	end

	if entry.type == "slot" then
		local slot = positiveInteger(entry.slot)
		if not slot or not TRINKET_SLOT_SET[slot] then
			return nil
		end
		return "slot:" .. slot
	end

	return nil
end

function L.ValidEntry(entry, kind)
	if type(entry) ~= "table" then
		return false, "invalid"
	end

	local t = entry.type
	if t == "spell" or t == "buff" then
		local id = positiveInteger(entry.id)
		local name = L.Lower(entry.name)
		if not id and not name then
			return false, "invalid"
		end
	elseif t == "timer" then
		local id = positiveInteger(entry.id)
		local name = L.Lower(entry.name)
		if not id and not name then
			return false, "invalid"
		end
		local duration = entry.duration
		if
			type(duration) ~= "number"
			or duration ~= duration
			or duration < L.RANGES.duration.min
			or duration > L.RANGES.duration.max
		then
			return false, "invalid"
		end
	elseif t == "item" then
		if not positiveInteger(entry.id) then
			return false, "invalid"
		end
	elseif t == "slot" then
		local slot = positiveInteger(entry.slot)
		if not slot or not TRINKET_SLOT_SET[slot] then
			return false, "invalid"
		end
	else
		return false, "invalid"
	end

	if kind == "cooldown" then
		if t == "buff" or t == "timer" then
			return false, "wrong kind"
		end
	elseif kind == "buff" then
		if t ~= "buff" then
			return false, "wrong kind"
		end
	elseif kind == "timer" then
		if t ~= "timer" then
			return false, "wrong kind"
		end
	end

	return true
end

local function validAnyEntry(entry)
	if type(entry) ~= "table" then
		return false
	end
	if entry.type == "buff" then
		return L.ValidEntry(entry, "buff")
	elseif entry.type == "timer" then
		return L.ValidEntry(entry, "timer")
	end
	return L.ValidEntry(entry, "cooldown")
end

function L.FindEntry(list, key)
	if type(list) ~= "table" then
		return nil
	end
	for i, entry in ipairs(list) do
		if L.EntryKey(entry) == key then
			return i, entry
		end
	end
	return nil
end

function L.AddEntry(list, entry)
	if type(list) ~= "table" then
		return nil, "invalid"
	end
	local ok = validAnyEntry(entry)
	if not ok then
		return nil, "invalid"
	end
	local key = L.EntryKey(entry)
	if not key then
		return nil, "invalid"
	end
	if L.FindEntry(list, key) then
		return nil, "duplicate"
	end

	local clean = copyEntry(entry)
	if clean == nil then
		return nil, "invalid"
	end
	if clean.type == "spell" or clean.type == "buff" or clean.type == "timer" then
		clean.name = trim(clean.name)
	end
	list[#list + 1] = clean
	return #list
end

function L.RemoveEntry(list, key)
	if type(list) ~= "table" then
		return false
	end
	local index = L.FindEntry(list, key)
	if not index then
		return false
	end
	table.remove(list, index)
	return true
end

function L.MoveEntry(list, key, delta)
	if type(list) ~= "table" then
		return nil
	end
	local index = L.FindEntry(list, key)
	if not index then
		return nil
	end
	local d = type(delta) == "number" and math.floor(delta) or 0
	local target = index + d
	if target < 1 then
		target = 1
	elseif target > #list then
		target = #list
	end
	if target ~= index then
		local entry = table.remove(list, index)
		table.insert(list, target, entry)
	end
	return target
end

function L.SetEntrySound(list, key, sound)
	local _, entry = L.FindEntry(list, key)
	if type(entry) ~= "table" then
		return false
	end
	if entry.type ~= "buff" and entry.type ~= "timer" then
		return false
	end
	entry.sound = cleanSound(sound)
	return true
end

function L.SetEntryWarnMissing(list, key, value)
	local _, entry = L.FindEntry(list, key)
	if type(entry) ~= "table" then
		return false
	end
	if entry.type ~= "buff" then
		return false
	end
	entry.warnMissing = (value == true) or nil
	return true
end

local function parsePositiveId(value)
	if not value:match("^%d+$") then
		return nil
	end
	local id = tonumber(value)
	if not id or id <= 0 then
		return nil
	end
	return id
end

local function parseSlot(value)
	local slot = parsePositiveId(value)
	if slot ~= 13 and slot ~= 14 then
		return nil
	end
	return slot
end

local function parseTimerToken(token)
	local head, durText = token:match("^(.-)%s*=%s*([%d%.]+)$")
	if not head then
		head, durText = token:match("^(.-)%s+([%d%.]+)$")
	end
	if not head or head == "" then
		return nil, "timer needs a duration, e.g. 12345 15 or Name=15"
	end

	local duration = tonumber(durText)
	if not duration or duration < L.RANGES.duration.min or duration > L.RANGES.duration.max then
		return nil, "duration must be 1-3600 seconds"
	end

	head = trim(head) or ""
	local prefix, rest = head:match("^([%a]+)%s*:%s*(.-)%s*$")
	if prefix and string.lower(prefix) == "spell" then
		head = rest
	end
	if head == "" then
		return nil, "timer needs a duration, e.g. 12345 15 or Name=15"
	end

	if head:match("^%d+$") then
		local id = tonumber(head)
		if not id or id <= 0 then
			return nil, "invalid ID"
		end
		return { type = "timer", id = id, duration = duration }
	end

	return { type = "timer", name = head, duration = duration }
end

function L.ParseToken(text, kind)
	local token = trim(text)
	if not token then
		return nil, "empty"
	end

	if kind == "timer" then
		return parseTimerToken(token)
	end

	local tokenLower = string.lower(token)
	local function rejectBuffOnly()
		if kind == "buff" then
			return nil, "buff bars track spell IDs or names"
		end
	end

	if tokenLower == "trinket1" or tokenLower == "trinket 1" then
		local reject, err = rejectBuffOnly()
		if reject == nil and err then
			return nil, err
		end
		return { type = "slot", slot = 13 }
	end
	if tokenLower == "trinket2" or tokenLower == "trinket 2" then
		local reject, err = rejectBuffOnly()
		if reject == nil and err then
			return nil, err
		end
		return { type = "slot", slot = 14 }
	end

	local prefix, rest = token:match("^([%a]+)%s*:%s*(.-)%s*$")
	if prefix then
		local p = string.lower(prefix)
		if p == "slot" then
			if kind == "buff" then
				return nil, "buff bars track spell IDs or names"
			end
			local slot = parseSlot(rest)
			if not slot then
				return nil, "slot must be 13 or 14"
			end
			return { type = "slot", slot = slot }
		elseif p == "item" or p == "i" then
			if kind == "buff" then
				return nil, "buff bars track spell IDs or names"
			end
			if rest == "" then
				return nil, "empty"
			end
			local id = parsePositiveId(rest)
			if id then
				return { type = "item", id = id }
			end
			if rest:match("^%d+$") then
				return nil, "invalid ID"
			end
			return { type = "item", name = rest }
		elseif p == "spell" or p == "buff" then
			if rest == "" then
				return nil, "empty"
			end
			if kind == "cooldown" and p == "buff" then
				return nil, "cooldown bars track spells, items and trinkets"
			end
			local id = parsePositiveId(rest)
			if id then
				if kind == "buff" then
					return { type = "buff", id = id }
				end
				return { type = "spell", id = id }
			end
			if rest:match("^%d+$") then
				return nil, "invalid ID"
			end
			if kind == "buff" then
				return { type = "buff", name = rest }
			end
			return { type = "spell", name = rest }
		end
	end

	local id = parsePositiveId(token)
	if id then
		if kind == "buff" then
			return { type = "buff", id = id }
		end
		return { type = "spell", id = id }
	end
	if token:match("^%d+$") then
		return nil, "invalid ID"
	end

	if kind == "buff" then
		return { type = "buff", name = token }
	end
	return { type = "spell", name = token }
end

function L.ParseTokens(text, kind)
	local entries = {}
	local errors = {}
	if type(text) ~= "string" then
		return entries, errors
	end

	for piece in (text .. ","):gmatch("([^,]*),") do
		local token = trim(piece)
		if token then
			local entry, err = L.ParseToken(token, kind)
			if entry then
				table.insert(entries, entry)
			else
				table.insert(errors, { token = token, message = err })
			end
		end
	end

	return entries, errors
end

function L.EntryLabel(entry, displayName)
	if type(entry) ~= "table" then
		return ""
	end

	local label = trim(displayName)
	if entry.type == "slot" then
		local slotName = entry.slot == 13 and "Trinket 1" or "Trinket 2"
		if label then
			return slotName .. ": " .. label
		end
		return slotName
	elseif entry.type == "item" then
		if label then
			return label
		end
		return "Item " .. tostring(entry.id)
	elseif entry.type == "spell" then
		if label then
			return label
		end
		if trim(entry.name) then
			return trim(entry.name)
		end
		return "Spell " .. tostring(entry.id)
	elseif entry.type == "buff" then
		if label then
			return label
		end
		if trim(entry.name) then
			return trim(entry.name)
		end
		return "Buff " .. tostring(entry.id)
	elseif entry.type == "timer" then
		local base
		if label then
			base = label
		elseif trim(entry.name) then
			base = trim(entry.name)
		else
			base = "Spell " .. tostring(entry.id)
		end
		local duration = entry.duration
		local durationText
		if type(duration) == "number" and duration % 1 == 0 then
			durationText = string.format("%d", duration)
		else
			durationText = string.format("%.1f", duration)
		end
		return base .. " (" .. durationText .. "s)"
	end
	return ""
end

function L.ParseEnchantFilter(text)
	if type(text) ~= "string" then
		return nil, "enchant ID must be a number"
	end
	local idText, label = text:match("^%s*(%d+)%s*[=:]?%s*(.-)%s*$")
	local id = idText and tonumber(idText) or nil
	if not id or id <= 0 then
		return nil, "enchant ID must be a number"
	end
	return { id = id, label = trim(label) or "" }
end

function L.AddEnchantFilter(filters, filter)
	if type(filters) ~= "table" then
		return nil, "invalid"
	end
	local clean = sanitizeFilter(filter)
	if not clean then
		return nil, "invalid"
	end
	for _, existing in ipairs(filters) do
		if existing.id == clean.id then
			return nil, "duplicate"
		end
	end
	filters[#filters + 1] = clean
	return #filters
end

function L.RemoveEnchantFilter(filters, id)
	if type(filters) ~= "table" then
		return false
	end
	for i, filter in ipairs(filters) do
		if filter.id == id then
			table.remove(filters, i)
			return true
		end
	end
	return false
end

function L.EnchantSlotShown(slotCfg, info, isSecret)
	if type(slotCfg) ~= "table" or slotCfg.enabled ~= true then
		return false
	end
	local filters = type(slotCfg.filters) == "table" and slotCfg.filters or {}
	if info == nil then
		return #filters == 0
	end
	local enchantID = type(info) == "table" and info.enchantID or nil
	if isSecretValue(isSecret, enchantID) then
		return nil
	end
	if #filters == 0 then
		return true
	end
	if type(enchantID) ~= "number" then
		return false
	end
	for _, filter in ipairs(filters) do
		if filter.id == enchantID then
			return true
		end
	end
	return false
end

function L.EnchantLabel(slotCfg, enchantID, isSecret)
	if type(slotCfg) ~= "table" or type(slotCfg.filters) ~= "table" then
		return ""
	end
	if enchantID == nil or isSecretValue(isSecret, enchantID) then
		return ""
	end
	for _, filter in ipairs(slotCfg.filters) do
		if filter.id == enchantID then
			return filter.label or ""
		end
	end
	return ""
end

function L.AnchorPoint(growX, growY)
	if growX == "LEFT" and growY == "UP" then
		return "BOTTOMRIGHT"
	elseif growX == "LEFT" and growY == "DOWN" then
		return "TOPRIGHT"
	elseif growX == "RIGHT" and growY == "UP" then
		return "BOTTOMLEFT"
	end
	return "TOPLEFT"
end

function L.IconOffset(index, bar)
	local size = bar.iconSize
	local spacing = bar.spacing
	local perRow = bar.perRow
	local i = math.max(1, math.floor((tonumber(index) or 1) + 0.5))
	local step = size + spacing

	local row, col
	if bar.orientation == "VERTICAL" then
		row = (i - 1) % perRow
		col = math.floor((i - 1) / perRow)
	else
		col = (i - 1) % perRow
		row = math.floor((i - 1) / perRow)
	end

	local x = col * step
	local y = row * step
	if bar.growX == "LEFT" then
		x = -x
	end
	if bar.growY == "DOWN" then
		y = -y
	end
	return x, y
end

function L.BarSize(count, bar)
	local n = math.max(1, math.floor(tonumber(count) or 0))
	local perRow = bar.perRow
	local size = bar.iconSize
	local spacing = bar.spacing

	local primary = math.min(perRow, n)
	local secondary = math.ceil(n / perRow)
	if bar.orientation == "VERTICAL" then
		primary, secondary = secondary, primary
	end

	local width = primary * size + (primary - 1) * spacing
	local height = secondary * size + (secondary - 1) * spacing
	return width, height
end

function L.FlowConfig(bar)
	return {
		anchorPoint = L.AnchorPoint(bar.growX, bar.growY),
		growX = bar.growX,
		growY = bar.growY,
		axis = bar.orientation,
		lineSize = bar.perRow * bar.iconSize + (bar.perRow - 1) * bar.spacing,
		size = bar.iconSize,
		spacing = bar.spacing,
		maxIcons = bar.maxIcons,
	}
end

function L.BuffFilter(bar)
	if bar and bar.onlyMine == true then
		return "HELPFUL|PLAYER"
	end
	return "HELPFUL"
end

function L.ShouldShow(bar, inCombat, unlocked)
	if type(bar) ~= "table" or bar.enabled ~= true then
		return false
	end
	if unlocked then
		return true
	end
	if bar.visibility == "combat" then
		return inCombat == true
	elseif bar.visibility == "noCombat" then
		return inCombat ~= true
	end
	return true
end

function L.HidesWhenReady(bar, unlocked)
	return type(bar) == "table" and bar.kind == "cooldown" and bar.visibility == "onCooldown" and not unlocked
end

function L.VisibilityDriver(bar, unlocked)
	if type(bar) ~= "table" or bar.enabled ~= true then
		return "hide"
	end
	if unlocked then
		return "show"
	end
	if bar.visibility == "combat" then
		return "[combat] show; hide"
	elseif bar.visibility == "noCombat" then
		return "[combat] hide; show"
	end
	return "show"
end

local function collectId(set, value)
	local id = positiveInteger(value)
	if id then
		set[id] = true
	end
end

function L.CollectIds(trainingData, buffs, classSpells, extraIds)
	local set = {}

	if type(trainingData) == "table" then
		for _, classData in pairs(trainingData) do
			if type(classData) == "table" and type(classData.spellsByLevel) == "table" then
				for _, entries in pairs(classData.spellsByLevel) do
					if type(entries) == "table" then
						for _, spell in ipairs(entries) do
							if type(spell) == "number" then
								collectId(set, spell)
							elseif type(spell) == "table" then
								collectId(set, spell.id)
								if type(spell.requiredIds) == "table" then
									for _, reqId in ipairs(spell.requiredIds) do
										collectId(set, reqId)
									end
								end
							end
						end
					end
				end
			end
		end
	end

	if type(buffs) == "table" then
		for _, classBuffs in pairs(buffs) do
			if type(classBuffs) == "table" then
				for _, buff in ipairs(classBuffs) do
					if type(buff) == "table" and type(buff.lines) == "table" then
						for _, line in ipairs(buff.lines) do
							if type(line) == "table" then
								for _, rank in ipairs(line) do
									if type(rank) == "number" then
										collectId(set, rank)
									elseif type(rank) == "table" then
										collectId(set, rank.id)
									end
								end
							elseif type(line) == "number" then
								collectId(set, line)
							end
						end
					end
				end
			end
		end
	end

	if type(classSpells) == "table" then
		for _, ids in pairs(classSpells) do
			if type(ids) == "table" then
				for _, id in ipairs(ids) do
					if type(id) == "number" then
						collectId(set, id)
					elseif type(id) == "table" then
						collectId(set, id.id)
					end
				end
			end
		end
	end

	if type(extraIds) == "table" then
		for _, id in ipairs(extraIds) do
			collectId(set, id)
		end
	end

	local out = {}
	for id in pairs(set) do
		out[#out + 1] = id
	end
	table.sort(out)
	return out
end

function L.BuildFamilies(ids, nameOf)
	local byName = {}
	local nameById = {}
	if type(ids) == "table" and type(nameOf) == "function" then
		for _, id in ipairs(ids) do
			if positiveInteger(id) then
				local name = nameOf(id)
				local lower = L.Lower(name)
				if lower then
					byName[lower] = byName[lower] or {}
					byName[lower][id] = true
					nameById[id] = lower
				end
			end
		end
	end

	local families = { byName = {}, nameById = nameById, count = 0 }
	for lower, set in pairs(byName) do
		local list = {}
		for id in pairs(set) do
			list[#list + 1] = id
		end
		table.sort(list)
		families.byName[lower] = list
		families.count = families.count + 1
	end

	return families
end

function L.BuffSpellIds(entries, families)
	local spellIds = {}
	local unresolved = {}
	local unresolvedSet = {}

	local byName = type(families) == "table" and families.byName or {}
	local nameById = type(families) == "table" and families.nameById or {}

	if type(entries) == "table" then
		for _, entry in ipairs(entries) do
			local valid = L.ValidEntry(entry, "buff")
			if valid then
				local key = L.EntryKey(entry)
				local hadFamily = false
				local id = positiveInteger(entry.id)
				if id then
					local familyName = nameById[id]
					local family = familyName and byName[familyName] or nil
					if family then
						hadFamily = true
						for _, familyId in ipairs(family) do
							spellIds[familyId] = true
						end
					else
						spellIds[id] = true
					end
				end

				local lower = L.Lower(entry.name)
				if lower and byName[lower] then
					hadFamily = true
					for _, familyId in ipairs(byName[lower]) do
						spellIds[familyId] = true
					end
				elseif lower and not id and key and not unresolvedSet[key] then
					unresolvedSet[key] = true
					unresolved[#unresolved + 1] = key
				end

				if not hadFamily and not id and lower == nil and key and not unresolvedSet[key] then
					unresolvedSet[key] = true
					unresolved[#unresolved + 1] = key
				end
			end
		end
	end

	local count = 0
	for _ in pairs(spellIds) do
		count = count + 1
	end

	return spellIds, unresolved, count
end

function L.EntrySpellIds(entry, families)
	if type(entry) ~= "table" or entry.type ~= "buff" then
		return {}
	end
	local spellIds = L.BuffSpellIds({ entry }, families)
	local out = {}
	for id in pairs(spellIds) do
		out[#out + 1] = id
	end
	table.sort(out)
	return out
end

function L.MissingEntries(entries, families, hasAny)
	local out = {}
	if type(entries) ~= "table" then
		return out
	end
	for _, entry in ipairs(entries) do
		if type(entry) == "table" and entry.type == "buff" and entry.warnMissing == true then
			local ids = L.EntrySpellIds(entry, families)
			if #ids > 0 then
				local has = hasAny(ids)
				if has == nil then
					return nil
				elseif has == false then
					out[#out + 1] = { entry = entry, spellID = positiveInteger(entry.id) or ids[1] }
				end
			end
		end
	end
	return out
end

function L.SoundMap(lists, families)
	local bySpell = {}
	local byName = {}

	local familyByName = type(families) == "table" and families.byName or {}
	local nameById = type(families) == "table" and families.nameById or {}

	if type(lists) == "table" then
		for _, group in ipairs(lists) do
			local entries = type(group) == "table" and group.entries or nil
			local onlyMine = type(group) == "table" and group.onlyMine == true
			if type(entries) == "table" then
				for _, entry in ipairs(entries) do
					if entry.type == "buff" and type(entry.sound) == "string" then
						local mapping = { sound = entry.sound, onlyMine = onlyMine }
						local id = positiveInteger(entry.id)
						if id then
							local familyName = nameById[id]
							local family = familyName and familyByName[familyName] or nil
							if family then
								for _, familyId in ipairs(family) do
									if bySpell[familyId] == nil then
										bySpell[familyId] = mapping
									end
								end
							elseif bySpell[id] == nil then
								bySpell[id] = mapping
							end
						end

						local lower = L.Lower(entry.name)
						if lower and familyByName[lower] then
							for _, familyId in ipairs(familyByName[lower]) do
								if bySpell[familyId] == nil then
									bySpell[familyId] = mapping
								end
							end
						elseif lower and not id and byName[lower] == nil then
							byName[lower] = mapping
						end
					end
				end
			end
		end
	end

	return { bySpell = bySpell, byName = byName }
end

function L.AddedSounds(auras, map)
	local out = {}
	if type(auras) ~= "table" or type(map) ~= "table" then
		return out
	end

	local bySpell = type(map.bySpell) == "table" and map.bySpell or {}
	local byName = type(map.byName) == "table" and map.byName or {}
	local seenSpell = {}
	local seenSound = {}

	for _, aura in ipairs(auras) do
		local spellId = positiveInteger(aura.spellId)
		if not spellId or not seenSpell[spellId] then
			local mapping = spellId and bySpell[spellId] or nil
			if not mapping then
				local lower = L.Lower(aura.name)
				mapping = lower and byName[lower] or nil
			end
			if mapping and (mapping.onlyMine ~= true or aura.fromPlayer == true) then
				if not seenSound[mapping.sound] then
					seenSound[mapping.sound] = true
					out[#out + 1] = mapping.sound
				end
			end
			if spellId then
				seenSpell[spellId] = true
			end
		end
	end

	return out
end

function L.SeedEntries(classSpells, nameOf, baseCooldownMs)
	local cooldowns = {}
	local utility = {}
	if type(classSpells) ~= "table" then
		return cooldowns, utility
	end

	for _, id in ipairs(classSpells) do
		if positiveInteger(id) then
			local name = type(nameOf) == "function" and trim(nameOf(id)) or nil
			if name then
				local entry = { type = "spell", id = id, name = name }
				local base = type(baseCooldownMs) == "function" and baseCooldownMs(id) or nil
				if type(base) == "number" and base >= L.SEED_UTILITY_MS then
					L.AddEntry(utility, entry)
				else
					L.AddEntry(cooldowns, entry)
				end
			end
		end
	end

	return cooldowns, utility
end

function L.Seed(state, classSpells, nameOf, baseCooldownMs, force)
	if type(state) ~= "table" then
		return 0
	end
	state.seeded = state.seeded == true
	state.lists = type(state.lists) == "table" and state.lists or {}
	if state.seeded and not force then
		return 0
	end

	local added = 0
	local cooldowns, utility = L.SeedEntries(classSpells, nameOf, baseCooldownMs)
	local cooldownList = L.List(state, "cooldowns")
	local utilityList = L.List(state, "utility")

	for _, entry in ipairs(cooldowns) do
		if L.AddEntry(cooldownList, entry) then
			added = added + 1
		end
	end
	for _, entry in ipairs(utility) do
		if L.AddEntry(utilityList, entry) then
			added = added + 1
		end
	end
	for _, entry in ipairs(L.DEFAULT_ENTRIES.utility) do
		if L.AddEntry(utilityList, entry) then
			added = added + 1
		end
	end

	state.seeded = true
	return added
end

function L.CooldownState(info, isSecret)
	if type(info) ~= "table" then
		return "unknown"
	end
	if isSecretValue(isSecret, info.isActive) or isSecretValue(isSecret, info.isOnGCD) then
		return "unknown"
	end
	if type(info.isActive) ~= "boolean" then
		return "unknown"
	end
	if not info.isActive then
		return "ready"
	end
	if info.isOnGCD == true then
		return "gcd"
	elseif info.isOnGCD == false then
		return "cooling"
	end
	return "unknown"
end

function L.RangeState(mouseover, target, isSecret)
	local r = target
	if type(mouseover) ~= "nil" then
		r = mouseover
	end
	if type(r) == "nil" then
		return "none", nil
	end
	if isSecretValue(isSecret, r) then
		return "secret", r
	end
	if r == true then
		return "in", r
	end
	if r == false then
		return "out", r
	end
	return "none", r
end

function L.ItemCooldownState(start, duration, enable, isSecret)
	if isSecretValue(isSecret, start) or isSecretValue(isSecret, duration) or isSecretValue(isSecret, enable) then
		return "unknown"
	end
	if type(start) ~= "number" or type(duration) ~= "number" then
		return "unknown"
	end
	if start > 0 and duration > 1.5 then
		return "cooling"
	end
	if start > 0 and duration > 0 then
		return "gcd"
	end
	if not enable and duration > 0 then
		return "cooling"
	end
	return "ready"
end

function L.ItemCooldownAlpha(state)
	if state == "ready" or state == "gcd" then
		return 0
	end
	return 1
end

function L.CountText(count, isSecret)
	if isSecretValue(isSecret, count) or type(count) ~= "number" then
		return ""
	end
	if count == 1 then
		return ""
	end
	return tostring(count)
end

function L.SanitizeProfile(profile)
	if type(profile) ~= "table" then
		profile = {}
	end

	profile.font = type(profile.font) == "string" and profile.font or "GLOBAL"
	profile.fontSize = roundedClamped(profile.fontSize, L.RANGES.fontSize, 12)
	profile.tooltips = boolOr(profile.tooltips, true)
	profile.hideBlizzard = boolOr(profile.hideBlizzard, true)

	local sourceBars = type(profile.bars) == "table" and profile.bars or {}
	local bars = {}
	for _, key in ipairs(L.FIXED_BARS) do
		local source = sourceBars[key]
		bars[key] = L.SanitizeBar(key, type(source) == "table" and copyBar(source) or source)
	end
	for key, bar in pairs(sourceBars) do
		if L.IsCustomKey(key) then
			local source = type(bar) == "table" and copyBar(bar) or bar
			local sanitized = L.SanitizeBar(key, source)
			if sanitized then
				bars[key] = sanitized
			end
		end
	end
	profile.bars = bars

	local classes = {}
	if type(profile.classes) == "table" then
		for class, state in pairs(profile.classes) do
			if type(state) == "table" then
				local out = { seeded = state.seeded == true, lists = {}, enchants = {}, dismissedProcs = {} }
				if type(state.dismissedProcs) == "table" then
					for key, value in pairs(state.dismissedProcs) do
						if type(key) == "string" and value == true then
							out.dismissedProcs[key] = true
						end
					end
				end
				if type(state.lists) == "table" then
					for barKey, list in pairs(state.lists) do
						local bar = bars[barKey]
						if bar and type(list) == "table" then
							local clean = {}
							for _, entry in ipairs(list) do
								local ok = L.ValidEntry(entry, bar.kind)
								if ok then
									L.AddEntry(clean, entry)
								end
							end
							out.lists[barKey] = clean
						end
					end
				end

				local incomingEnchants = type(state.enchants) == "table" and state.enchants or {}
				for barKey, bar in pairs(bars) do
					if bar.kind == "buff" then
						out.enchants[barKey] = sanitizeSlot({}, false)
						if type(incomingEnchants[barKey]) == "table" then
							out.enchants[barKey] = incomingEnchants[barKey]
						end
						out.enchants[barKey] = L.EnchantConfig(out, barKey)
					end
				end

				classes[class] = out
			end
		end
	end
	profile.classes = classes

	return profile
end
