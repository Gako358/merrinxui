local addonName, ns = ...

local RaidFrameLogic = {}
ns.RaidFrameLogic = RaidFrameLogic

local L = RaidFrameLogic

L.LAYOUTS = { "party", "raid20", "raid40", "mainTank" }
L.GROUP_LAYOUTS = { "party", "raid20", "raid40" }
L.MAX_UNITS = { party = 5, raid20 = 20, raid40 = 40, mainTank = 8 }
L.LABELS = { party = "Party", raid20 = "Raid 20", raid40 = "Raid 40", mainTank = "Main Tanks" }
L.VISIBILITY = {
	party = "[@raid6,exists] hide; [group] show; hide",
	raid20 = "[@raid21,exists] hide; [@raid6,exists] show; hide",
	raid40 = "[@raid21,exists] show; hide",
	mainTank = "[group:raid] show; hide",
	solo = "[group] hide; show",
}
L.ATTRIBUTE_ORDER = {
	"mui-width",
	"mui-height",
	"showParty",
	"showRaid",
	"showPlayer",
	"showSolo",
	"groupFilter",
	"groupBy",
	"groupingOrder",
	"sortMethod",
	"sortDir",
	"point",
	"xOffset",
	"yOffset",
	"columnAnchorPoint",
	"columnSpacing",
	"maxColumns",
	"unitsPerColumn",
}
L.CLASS_ORDER = {
	"WARRIOR",
	"PALADIN",
	"SHAMAN",
	"DRUID",
	"PRIEST",
	"MAGE",
	"WARLOCK",
	"ROGUE",
	"HUNTER",
	"DEATHKNIGHT",
	"MONK",
	"DEMONHUNTER",
	"EVOKER",
}
L.FILTERS = {
	buffsMine = "HELPFUL|PLAYER",
	buffsAny = "HELPFUL",
	center = "HARMFUL|IMPORTANT",
	dispelMine = "HARMFUL|RAID",
	dispelAny = "HARMFUL|RAID_PLAYER_DISPELLABLE",
	important = "HARMFUL|IMPORTANT",
	allDebuffs = "HARMFUL",
	allBuffs = "HELPFUL",
	buffsRaid = "HELPFUL|RAID_IN_COMBAT",
}
L.DEBUFF_SCOPES = { all = "HARMFUL", raid = "HARMFUL|RAID_IN_COMBAT", dispellable = "HARMFUL|RAID" }
L.FILTER_TOKENS = {
	"HARMFUL",
	"HELPFUL",
	"HELPFUL|PLAYER",
	"HARMFUL|RAID",
	"HARMFUL|RAID_PLAYER_DISPELLABLE",
	"HARMFUL|RAID_IN_COMBAT",
	"HARMFUL|IMPORTANT",
	"HELPFUL|RAID_IN_COMBAT",
}
L.DISPEL_COLORS = { Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 } }
L.DEFAULT_HEALTH = { 0.2, 0.75, 0.3 }
L.STATUS_COLOR = { 0.35, 0.35, 0.35 }
L.ROLE_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
L.READY_TEXTURES = {
	ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
	notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
	waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
L.REZ_TEXTURE = "Interface\\RaidFrame\\Raid-Icon-Rez"
L.LEADER_TEXTURE = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
L.ASSIST_TEXTURE = "Interface\\GroupFrame\\UI-Group-AssistantIcon"
L.SAMPLE_ICONS = {
	renew = "Interface\\Icons\\Spell_Holy_Renew",
	swp = "Interface\\Icons\\Spell_Shadow_ShadowWordPain",
	poison = "Interface\\Icons\\Spell_Nature_CorrosiveBreath",
	curse = "Interface\\Icons\\Spell_Shadow_CurseOfSargeras",
	boss = "Interface\\Icons\\Spell_Shadow_DeathScream",
	shield = "Interface\\Icons\\Spell_Holy_PowerWordShield",
	shieldWall = "Interface\\Icons\\Ability_Warrior_ShieldWall",
}
L.BORDER, L.DISPEL_THICKNESS, L.AURA_INSET, L.AURA_SPACING = 1, 2, 2, 1
L.DISPEL_STYLE_CUSTOM = 4
L.GROW_VALUES = { vertical = "Vertical", horizontal = "Horizontal" }
L.SORT_VALUES = { group = "Group", role = "Role", class = "Class", name = "Name" }
L.ANCHOR_VALUES = {
	TOPLEFT = "Top left",
	TOP = "Top",
	TOPRIGHT = "Top right",
	LEFT = "Left",
	CENTER = "Center",
	RIGHT = "Right",
	BOTTOMLEFT = "Bottom left",
	BOTTOM = "Bottom",
	BOTTOMRIGHT = "Bottom right",
}
L.GROWTH_VALUES = { AUTO = "Automatic", RIGHT = "Right", LEFT = "Left", UP = "Up", DOWN = "Down" }
L.DISPEL_TYPES = { "Magic", "Curse", "Disease", "Poison" }
L.DISPEL_STYLE_VALUES = { border = "Border", tint = "Health tint", both = "Border and tint" }
L.SCOPE_VALUES = { all = "All debuffs", raid = "Raid debuffs", dispellable = "Dispellable by me" }

-- Matched by exact ID: list every rank and the aura ID each buff lands under.
L.HEALER_BUFFS = {
	139,
	6074,
	6075,
	6076,
	6077,
	6078,
	10927,
	10928,
	10929,
	25315,
	425268,
	425269,
	425270,
	425271,
	425272,
	425273,
	425274,
	425275,
	425276,
	425277,
	17,
	592,
	600,
	3747,
	6065,
	6066,
	10898,
	10899,
	10900,
	10901,
	401859,
	1240826,
	1240827,
	401877,
	1240848,
	1240849,
	774,
	1058,
	1430,
	2090,
	2091,
	3627,
	8910,
	9839,
	9840,
	9841,
	25299,
	8936,
	8938,
	8939,
	8940,
	8941,
	9750,
	9856,
	9857,
	9858,
	408120,
	1238214,
	1238215,
	408521,
	1239242,
	1239243,
	1310909,
	1311593,
	1311597,
	1328548,
	10060,
	29166,
	6346,
	1044,
	2893,
	552,
	7001,
	27873,
	27874,
	14893,
	15357,
	15359,
	16177,
	16236,
	16237,
}
L.DEFENSIVE_BUFFS = {
	871,
	12975,
	12976,
	20230,
	5277,
	19263,
	22812,
	11958,
	22842,
	22895,
	22896,
	642,
	1020,
	498,
	5573,
	1022,
	5599,
	10278,
	6940,
	20729,
}

L.AGGRO_STYLE_VALUES = {
	border = "Border",
	tint = "Health tint",
	glow = "Glow",
	borderTint = "Border and tint",
	borderGlow = "Border and glow",
	tintGlow = "Tint and glow",
	all = "Border, tint and glow",
}
L.AGGRO_LEVEL_VALUES = { [1] = "Any threat", [2] = "Has aggro", [3] = "Tanking only" }
L.AGGRO_COLOR_KEYS = { "threat", "aggro", "tanking" }
-- Half strips of the radial glow, bright end on the frame edge; order matches createEdges: top, bottom, left, right.
L.AGGRO_GLOW_COORDS = {
	{ 0.49, 0.51, 0.5, 1 },
	{ 0.49, 0.51, 0, 0.5 },
	{ 0.5, 1, 0.49, 0.51 },
	{ 0, 0.5, 0.49, 0.51 },
}

local function entryIds(e, families)
	if e.builtin == true then
		return e.id and { e.id } or {}
	end

	local byName = type(families) == "table" and families.byName or nil
	local nameById = type(families) == "table" and families.nameById or nil
	local out = {}
	local seen = {}

	local function add(id)
		if id and not seen[id] then
			seen[id] = true
			out[#out + 1] = id
		end
	end

	if e.id then
		add(e.id)
		local lowerName = nameById and nameById[e.id]
		local family = lowerName and byName and byName[lowerName]
		if family then
			for _, fid in ipairs(family) do
				add(fid)
			end
		end
	end

	if type(e.name) == "string" then
		local family = byName and byName[e.name:lower()]
		if family then
			for _, fid in ipairs(family) do
				add(fid)
			end
		end
	end

	return out
end

function L.LayoutForCount(n)
	n = tonumber(n) or 0
	if n <= 0 then
		return "solo"
	elseif n <= 5 then
		return "party"
	elseif n <= 20 then
		return "raid20"
	end
	return "raid40"
end

function L.SortAttributes(sort)
	if sort == "role" then
		return { "ASSIGNEDROLE", "TANK,HEALER,DAMAGER,NONE", "INDEX" }
	elseif sort == "class" then
		return { "CLASS", table.concat(L.CLASS_ORDER, ","), "INDEX" }
	elseif sort == "name" then
		return { false, false, "NAME" }
	end
	return { "GROUP", "1,2,3,4,5,6,7,8", "INDEX" }
end

function L.GrowAttributes(grow, spacing)
	local s = tonumber(spacing) or 0
	if grow == "horizontal" then
		return { point = "LEFT", xOffset = s, yOffset = 0, columnAnchorPoint = "TOP", columnSpacing = s }
	end
	return { point = "TOP", xOffset = 0, yOffset = -s, columnAnchorPoint = "LEFT", columnSpacing = s }
end

function L.HeaderAttributes(key, cfg)
	cfg = cfg or {}
	local max = L.MAX_UNITS[key] or 1
	local unitsPerColumn = math.max(1, math.min(max, math.floor(tonumber(cfg.unitsPerColumn) or max)))
	local maxColumns = math.ceil(max / unitsPerColumn)
	local grow = L.GrowAttributes(cfg.grow, cfg.spacing)

	local attrs = {
		["mui-width"] = cfg.width,
		["mui-height"] = cfg.height,
		showParty = key == "party",
		showRaid = true,
		showPlayer = key == "mainTank" or cfg.showPlayer,
		showSolo = false,
		groupFilter = key == "mainTank" and "MAINTANK,MAINASSIST" or "1,2,3,4,5,6,7,8",
		sortDir = "ASC",
		point = grow.point,
		xOffset = grow.xOffset,
		yOffset = grow.yOffset,
		columnAnchorPoint = grow.columnAnchorPoint,
		columnSpacing = grow.columnSpacing,
		maxColumns = maxColumns,
		unitsPerColumn = unitsPerColumn,
	}

	if key == "mainTank" then
		attrs.groupBy = "ROLE"
		attrs.groupingOrder = "MAINTANK,MAINASSIST"
		attrs.sortMethod = "INDEX"
	else
		local sort = L.SortAttributes(cfg.sort)
		attrs.groupBy = sort[1]
		attrs.groupingOrder = sort[2]
		attrs.sortMethod = sort[3]
	end

	return attrs
end

function L.Bounds(key, cfg)
	cfg = cfg or {}
	local header = L.HeaderAttributes(key, cfg)
	local spacing = tonumber(cfg.spacing) or 0
	local w, h = cfg.width, cfg.height

	local rows, cols
	if cfg.grow == "horizontal" then
		rows, cols = header.maxColumns, header.unitsPerColumn
	else
		rows, cols = header.unitsPerColumn, header.maxColumns
	end

	local width = cols * w + (cols - 1) * spacing
	local height = rows * h + (rows - 1) * spacing
	return width, height
end

function L.GridPositions(key, cfg, count)
	cfg = cfg or {}
	local header = L.HeaderAttributes(key, cfg)
	local u = header.unitsPerColumn
	local spacing = tonumber(cfg.spacing) or 0
	local w, h = cfg.width, cfg.height
	local horizontal = cfg.grow == "horizontal"

	local out = {}
	for i = 1, tonumber(count) or 0 do
		local col = math.floor((i - 1) / u)
		local row = (i - 1) % u
		local x, y
		if horizontal then
			x = row * (w + spacing)
			y = -col * (h + spacing)
		else
			x = col * (w + spacing)
			y = -row * (h + spacing)
		end
		out[i] = { x = x, y = y }
	end
	return out
end

function L.BarHeights(height, power, powerHeight)
	local inner = (tonumber(height) or 0) - 2
	if not power or not powerHeight or powerHeight <= 0 then
		return inner, 0
	end
	local p = math.min(powerHeight, math.floor(inner / 2))
	return inner - p - 1, p
end

function L.AuraPoint(anchor, inset, x, y)
	local i = tonumber(inset) or 0
	local point, relPoint, ox, oy
	if anchor == "TOPRIGHT" then
		point, relPoint, ox, oy = "TOPRIGHT", "TOPRIGHT", -i, -i
	elseif anchor == "TOPLEFT" then
		point, relPoint, ox, oy = "TOPLEFT", "TOPLEFT", i, -i
	elseif anchor == "BOTTOMRIGHT" then
		point, relPoint, ox, oy = "BOTTOMRIGHT", "BOTTOMRIGHT", -i, i
	elseif anchor == "TOP" then
		point, relPoint, ox, oy = "TOP", "TOP", 0, -i
	elseif anchor == "BOTTOM" then
		point, relPoint, ox, oy = "BOTTOM", "BOTTOM", 0, i
	elseif anchor == "LEFT" then
		point, relPoint, ox, oy = "LEFT", "LEFT", i, 0
	elseif anchor == "RIGHT" then
		point, relPoint, ox, oy = "RIGHT", "RIGHT", -i, 0
	elseif anchor == "CENTER" then
		point, relPoint, ox, oy = "CENTER", "CENTER", 0, 0
	else
		point, relPoint, ox, oy = "BOTTOMLEFT", "BOTTOMLEFT", i, i
	end
	return point, relPoint, ox + (tonumber(x) or 0), oy + (tonumber(y) or 0)
end

function L.AuraGrowth(anchor)
	if anchor == "TOPRIGHT" or anchor == "RIGHT" or anchor == "BOTTOMRIGHT" then
		return "LEFT"
	end
	return "RIGHT"
end

function L.ResolveGrowth(anchor, growth)
	if growth == "RIGHT" or growth == "LEFT" or growth == "UP" or growth == "DOWN" then
		return growth
	end
	return L.AuraGrowth(anchor)
end

local function flowFactorX(point)
	if point:find("LEFT") then
		return -0.5
	elseif point:find("RIGHT") then
		return 0.5
	end
	return 0
end

local function flowFactorY(point)
	if point:find("TOP") then
		return 0.5
	elseif point:find("BOTTOM") then
		return -0.5
	end
	return 0
end

function L.AuraFlow(anchor, growth, inset, x, y, size)
	local dir = L.ResolveGrowth(anchor, growth)
	local p0, relPoint, ax, ay = L.AuraPoint(anchor, inset, x, y)
	if p0 == "TOP" or p0 == "BOTTOM" or p0 == "CENTER" then
		return nil
	end

	local axis, growX, growY
	if dir == "LEFT" or dir == "RIGHT" then
		axis = "HORIZONTAL"
		growX = dir
		growY = p0:match("^BOTTOM") and "UP" or "DOWN"
	else
		axis = "VERTICAL"
		growY = dir
		growX = p0:match("RIGHT$") and "LEFT" or "RIGHT"
	end

	local point = (growY == "UP" and "BOTTOM" or "TOP") .. (growX == "LEFT" and "RIGHT" or "LEFT")
	local s = tonumber(size) or 0

	return {
		point = point,
		relPoint = relPoint,
		x = ax + (flowFactorX(point) - flowFactorX(p0)) * s,
		y = ay + (flowFactorY(point) - flowFactorY(p0)) * s,
		axis = axis,
		growX = growX,
		growY = growY,
	}
end

function L.GrowthOffset(growth, i, size, spacing)
	local idx = (tonumber(i) or 1) - 1
	local s = idx * ((tonumber(size) or 0) + (tonumber(spacing) or 0))
	if growth == "LEFT" then
		return -s, 0
	elseif growth == "UP" then
		return 0, s
	elseif growth == "DOWN" then
		return 0, -s
	end
	return s, 0
end

function L.StatusText(connected, dead, ghost)
	if connected == false then
		return "Offline"
	end
	if dead == true and ghost == true then
		return "Ghost"
	end
	if dead == true and ghost ~= true then
		return "Dead"
	end
	return nil
end

function L.HealthColor(classFile, classColor, status, classColors)
	if status then
		return L.STATUS_COLOR[1], L.STATUS_COLOR[2], L.STATUS_COLOR[3]
	end
	if classColor and type(classColors) == "table" and classColors[classFile] then
		local c = classColors[classFile]
		return c.r, c.g, c.b
	end
	return L.DEFAULT_HEALTH[1], L.DEFAULT_HEALTH[2], L.DEFAULT_HEALTH[3]
end

function L.ThreatColor(status)
	if status == 3 then
		return 1, 0, 0
	elseif status == 2 then
		return 1, 0.5, 0
	elseif status == 1 then
		return 1, 1, 0.47
	end
	return nil
end

function L.AggroColor(status, minLevel, colors)
	if type(status) ~= "number" or not L.AGGRO_COLOR_KEYS[status] then
		return nil
	end
	local min = math.max(1, math.min(3, tonumber(minLevel) or 2))
	if status < min then
		return nil
	end
	local key = L.AGGRO_COLOR_KEYS[status]
	local c = type(colors) == "table" and colors[key] or nil
	if type(c) == "table" and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
		return c.r, c.g, c.b
	end
	return L.ThreatColor(status)
end

function L.AggroStyleFlags(style)
	local border = style == "border" or style == "borderTint" or style == "borderGlow" or style == "all"
	local tint = style == "tint" or style == "borderTint" or style == "tintGlow" or style == "all"
	local glow = style == "glow" or style == "borderGlow" or style == "tintGlow" or style == "all"
	if not border and not tint and not glow then
		return true, false, false
	end
	return border, tint, glow
end

function L.AggroColorMap(custom)
	local out = {}
	for i, key in ipairs(L.AGGRO_COLOR_KEYS) do
		local r, g, b = L.AggroColor(i, 1, custom)
		out[key] = { r = r, g = g, b = b }
	end
	return out
end

function L.RangeAlpha(inRange, checked, enabled, alpha)
	if not enabled or not checked then
		return 1
	end
	if inRange then
		return 1
	end
	return alpha
end

function L.ReadyCheckTexture(status)
	return L.READY_TEXTURES[status]
end

function L.RoleCoords(role)
	if role == "TANK" then
		return 0, 19 / 64, 22 / 64, 41 / 64
	elseif role == "HEALER" then
		return 20 / 64, 39 / 64, 1 / 64, 20 / 64
	elseif role == "DAMAGER" then
		return 20 / 64, 39 / 64, 22 / 64, 41 / 64
	end
	return nil
end

function L.LeaderTexture(isLeader, isAssist, inRaid)
	if isLeader then
		return L.LEADER_TEXTURE
	end
	if isAssist and inRaid then
		return L.ASSIST_TEXTURE
	end
	return nil
end

function L.DebuffFilter(scope)
	return L.DEBUFF_SCOPES[scope] or "HARMFUL"
end

function L.DispelFilter(onlyDispellable)
	if onlyDispellable then
		return L.FILTERS.dispelMine
	end
	return L.FILTERS.dispelAny
end

function L.DispelColor(name, custom)
	local c = L.DISPEL_COLORS[name]
	if not c then
		return nil
	end
	local override = type(custom) == "table" and custom[name] or nil
	if
		type(override) == "table"
		and type(override.r) == "number"
		and type(override.g) == "number"
		and type(override.b) == "number"
	then
		return override.r, override.g, override.b
	end
	return c[1], c[2], c[3]
end

function L.DispelColorMap(custom)
	local out = {}
	for _, name in ipairs(L.DISPEL_TYPES) do
		local r, g, b = L.DispelColor(name, custom)
		out[name] = { r = r, g = g, b = b }
	end
	return out
end

function L.PlainAura(aura, isSecret)
	if aura == nil or isSecret(aura.spellId) or isSecret(aura.auraInstanceID) then
		return nil
	end

	local function field(v)
		if isSecret(v) then
			return nil
		end
		return v
	end

	local function flag(v)
		if isSecret(v) then
			return false
		end
		return v
	end

	return {
		auraInstanceID = aura.auraInstanceID,
		spellId = aura.spellId,
		name = field(aura.name),
		icon = field(aura.icon),
		applications = field(aura.applications),
		duration = field(aura.duration),
		expirationTime = field(aura.expirationTime),
		dispelName = field(aura.dispelName),
		isBossAura = flag(aura.isBossAura),
		isFromPlayerOrPlayerPet = flag(aura.isFromPlayerOrPlayerPet),
		category = false,
		important = false,
	}
end

function L.ParseSpellInput(text)
	if type(text) ~= "string" then
		return nil, "empty"
	end
	local trimmed = text:match("^%s*(.-)%s*$")
	if trimmed == "" then
		return nil, "empty"
	end
	if #trimmed > 100 then
		return nil, "too long"
	end
	if trimmed:match("^%-?%d+$") then
		local id = tonumber(trimmed)
		if id and id > 0 then
			return { id = id }
		end
		return nil, "invalid ID"
	end
	return { name = trimmed }
end

function L.EntryKey(e)
	if type(e) ~= "table" then
		return nil
	end
	if e.id then
		return "id:" .. tostring(e.id)
	end
	if type(e.name) == "string" and e.name ~= "" then
		return "name:" .. e.name:lower()
	end
	return nil
end

function L.FindEntry(list, key)
	if type(list) ~= "table" then
		return nil
	end
	for i, entry in ipairs(list) do
		if L.EntryKey(entry) == key then
			return entry, i
		end
	end
	return nil
end

function L.AddEntry(list, e, isBuff)
	if type(list) ~= "table" then
		return false, "invalid"
	end
	local key = L.EntryKey(e)
	if not key then
		return false, "invalid"
	end
	if L.FindEntry(list, key) then
		return false, "duplicate"
	end
	local copy = { id = e.id, name = e.name }
	if isBuff then
		copy.mineOnly = e.mineOnly == true
	end
	list[#list + 1] = copy
	return true
end

function L.RemoveEntry(list, key)
	local entry, index = L.FindEntry(list, key)
	if not entry then
		return false
	end
	table.remove(list, index)
	return true
end

function L.EntryLabel(e, nameOf)
	local label
	if e.id then
		local name = type(nameOf) == "function" and nameOf(e.id) or nil
		if type(name) == "string" and name ~= "" then
			label = name .. " (" .. tostring(e.id) .. ")"
		else
			label = tostring(e.id)
		end
	elseif type(e.name) == "string" then
		label = e.name
	else
		label = ""
	end
	if e.mineOnly then
		label = label .. " (mine)"
	end
	return label
end

function L.EntryValues(list, nameOf)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for _, e in ipairs(list) do
		local key = L.EntryKey(e)
		if key then
			out[key] = L.EntryLabel(e, nameOf)
		end
	end
	return out
end

function L.BuffList(builtinIds, userList, nameOf)
	local out = {}
	local seen = {}

	local function add(entry)
		local key = L.EntryKey(entry)
		if key and not seen[key] then
			seen[key] = true
			out[#out + 1] = entry
		end
	end

	if type(userList) == "table" then
		for _, e in ipairs(userList) do
			add({ id = e.id, name = e.name, mineOnly = e.mineOnly })
		end
	end

	if type(builtinIds) == "table" then
		for _, id in ipairs(builtinIds) do
			add({ id = id, name = type(nameOf) == "function" and nameOf(id) or nil, builtin = true })
		end
	end

	return out
end

function L.Index(list, families)
	local ids, names = {}, {}
	local count = type(list) == "table" and #list or 0

	if type(list) == "table" then
		for _, e in ipairs(list) do
			for _, id in ipairs(entryIds(e, families)) do
				ids[id] = ids[id] or e
			end
			if e.builtin ~= true and type(e.name) == "string" then
				local lower = e.name:lower()
				names[lower] = names[lower] or e
			end
		end
	end

	return { ids = ids, names = names, count = count }
end

function L.Match(index, spellId, name)
	if type(index) ~= "table" then
		return nil
	end
	if spellId and index.ids[spellId] then
		return index.ids[spellId]
	end
	if type(name) == "string" then
		return index.names[name:lower()]
	end
	return nil
end

function L.ListIds(list, families)
	local mine, any, unresolved = {}, {}, {}
	local mineEntries, anyEntries = 0, 0

	if type(list) == "table" then
		for _, e in ipairs(list) do
			local ids = entryIds(e, families)
			if #ids > 0 then
				local target = e.mineOnly == true and mine or any
				for _, id in ipairs(ids) do
					target[id] = true
				end
				if e.mineOnly == true then
					mineEntries = mineEntries + 1
				else
					anyEntries = anyEntries + 1
				end
			else
				local key = L.EntryKey(e)
				if key then
					unresolved[#unresolved + 1] = key
				end
			end
		end
	end

	return mine, any, unresolved, mineEntries, anyEntries
end

function L.SplitMax(max, mineCount, anyCount)
	local reserve = (anyCount > 0 and max > 1) and 1 or 0
	local mine = math.min(mineCount, max - reserve)
	local any = math.min(anyCount, max - mine)
	return mine, any
end

function L.BuffGroups(list, families, max, ownOnly, hiddenIds)
	local mine, any, _, mineEntries, anyEntries = L.ListIds(list, families)

	if ownOnly == true then
		for id in pairs(any) do
			mine[id] = true
		end
		any = {}
		mineEntries = mineEntries + anyEntries
		anyEntries = 0
	end

	if type(hiddenIds) == "table" then
		for id in pairs(hiddenIds) do
			mine[id] = nil
			any[id] = nil
		end
	end

	local hasMine = next(mine) ~= nil
	local hasAny = next(any) ~= nil
	local m = tonumber(max) or 1
	local mineMax, anyMax = L.SplitMax(m, hasMine and mineEntries or 0, hasAny and anyEntries or 0)

	return {
		listMine = { enabled = hasMine and mineMax > 0, max = math.max(1, mineMax), ids = mine },
		listAny = { enabled = hasAny and anyMax > 0, max = math.max(1, anyMax), ids = any },
	}
end

function L.SelectDebuffs(auras, ctx)
	ctx = ctx or {}
	local max = ctx.max
	local out = {}

	if type(auras) ~= "table" then
		return out
	end

	local ranked = {}
	for i, aura in ipairs(auras) do
		local hidden = L.Match(ctx.blacklist, aura.spellId, aura.name) ~= nil
		local excluded = ctx.exclude ~= nil and aura.auraInstanceID == ctx.exclude
		if not hidden and not excluded then
			local listed = L.Match(ctx.list, aura.spellId, aura.name) ~= nil
			local boss = aura.isBossAura == true
			local typed = aura.dispelName ~= nil and aura.dispelName ~= ""
			local category = aura.category == true
			if listed or category or typed or boss then
				local rank
				if listed then
					rank = 1
				elseif boss then
					rank = 2
				elseif typed then
					rank = 3
				else
					rank = 4
				end
				ranked[#ranked + 1] = { aura = aura, rank = rank, index = i }
			end
		end
	end

	table.sort(ranked, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.index < b.index
	end)

	for i, item in ipairs(ranked) do
		if max and i > max then
			break
		end
		out[#out + 1] = item.aura
	end

	return out
end

function L.SelectBuffs(auras, ctx)
	ctx = ctx or {}
	local max = ctx.max
	local out = {}

	if type(auras) ~= "table" then
		return out
	end

	for _, aura in ipairs(auras) do
		local hidden = L.Match(ctx.blacklist, aura.spellId, aura.name) ~= nil
		local matched = not hidden and L.Match(ctx.list, aura.spellId, aura.name) or nil
		local keep = matched ~= nil
			and (matched.mineOnly ~= true or aura.isFromPlayerOrPlayerPet == true)
			and (ctx.ownOnly ~= true or aura.isFromPlayerOrPlayerPet == true)
		if keep then
			out[#out + 1] = aura
			if max and #out >= max then
				break
			end
		end
	end

	return out
end

function L.PickCenter(auras, ctx)
	ctx = ctx or {}
	if type(auras) ~= "table" then
		return nil
	end

	local boss, important
	for _, aura in ipairs(auras) do
		local hidden = L.Match(ctx.blacklist, aura.spellId, aura.name) ~= nil
		if not hidden then
			if not boss and aura.isBossAura == true then
				boss = aura
			end
			if not important and aura.important == true then
				important = aura
			end
		end
	end

	return boss or important
end

function L.DispelAura(auras, onlyIds)
	if type(auras) ~= "table" then
		return nil
	end
	for _, aura in ipairs(auras) do
		if onlyIds == nil or onlyIds[aura.auraInstanceID] then
			if L.DispelColor(aura.dispelName) ~= nil then
				return aura.dispelName
			end
		end
	end
	return nil
end

function L.ParseSlash(arg)
	local text = type(arg) == "string" and arg or ""
	text = text:lower():match("^%s*(.-)%s*$")

	if text == "" then
		return { action = "options" }
	end
	if text == "off" or text == "test off" then
		return { action = "off" }
	end
	if text == "test" then
		return { action = "test" }
	end
	if text == "test party" or text == "test 5" then
		return { action = "test", layout = "party" }
	end
	if text == "test 20" or text == "test raid20" then
		return { action = "test", layout = "raid20" }
	end
	if text == "test 40" or text == "test raid40" then
		return { action = "test", layout = "raid40" }
	end
	return { action = "usage" }
end

function L.SampleUnits(key, count)
	local out = {}
	for i = 1, tonumber(count) or 0 do
		local role
		if key == "mainTank" or i == 1 then
			role = "TANK"
		elseif i == 2 then
			role = "HEALER"
		else
			role = "DAMAGER"
		end

		local status
		if i % 9 == 0 then
			status = "Dead"
		elseif i % 13 == 0 then
			status = "Offline"
		end

		local marker
		if i == 1 then
			marker = 8
		elseif i == 3 then
			marker = 1
		end

		local dispel
		local m5 = i % 5
		if m5 == 3 then
			dispel = "Magic"
		elseif m5 == 4 then
			dispel = "Poison"
		end

		out[i] = {
			name = "Sample " .. i,
			class = L.CLASS_ORDER[((i - 1) % 9) + 1],
			role = role,
			health = 1 - (i * 37) % 70 / 100,
			power = 0.5 + (i * 13) % 50 / 100,
			status = status,
			leader = i == 1,
			assist = i == 2,
			marker = marker,
			threat = (i == 1 and 3) or (i == 3 and 2) or (i == 4 and 1) or nil,
			dispel = dispel,
			ready = nil,
		}
	end
	return out
end

function L.SampleAuras(i)
	local buffs = {
		{ icon = L.SAMPLE_ICONS.renew, duration = 15, remaining = 9, applications = 0 },
		{ icon = L.SAMPLE_ICONS.shield, duration = 30, remaining = 20, applications = 0 },
	}

	local debuffs
	local mod = i % 3
	if mod == 1 then
		debuffs = {
			{ icon = L.SAMPLE_ICONS.swp, duration = 18, remaining = 12, applications = 0, dispelName = "Magic" },
		}
	elseif mod == 2 then
		debuffs = {
			{ icon = L.SAMPLE_ICONS.poison, duration = 30, remaining = 20, applications = 3, dispelName = "Poison" },
			{ icon = L.SAMPLE_ICONS.curse, duration = 60, remaining = 40, applications = 0, dispelName = "Curse" },
		}
	else
		debuffs = {}
	end

	local center
	if i == 2 then
		center = { icon = L.SAMPLE_ICONS.boss, duration = 10, remaining = 6, applications = 0, isBossAura = true }
	end

	local defensives
	if i == 1 then
		defensives = { { icon = L.SAMPLE_ICONS.shieldWall, duration = 10, remaining = 7, applications = 0 } }
	else
		defensives = {}
	end

	return { debuffs = debuffs, buffs = buffs, center = center, defensives = defensives }
end
